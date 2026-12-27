// What is written once, and two rules that would each write it while it is still empty.

///|
struct Tale {
  by : @m.Field[Tale, @m.Id[Hiker], @m.Link]
  to : @m.Field[Tale, @m.Points[Hiker]?, @m.Mutable]
  text : @m.Field[Tale, @m.Personal[String], @m.Fixed]
}

///|
let tale_pen : @m.Pen[Tale] = @m.pen(@m.name("Tale"), c => {
  let by = c.refers("by_id", hiker.name)
  let to = c.mutable("to", @m.opt(@m.points_to(hiker.name, why="told once")))
  let text = c.held_by(c.col("text", a_name), by)
  { by, to, text: c.shared_with(text, to.written_once()), }
})

///|
let tale : @m.Entity[Tale] = tale_pen.entity()

///|
struct Whispers {
  tale : @m.Field[Whispers, @m.Id[Tale], @m.Told]
  one : @m.Field[Whispers, @m.Id[Hiker], @m.Told]
  two : @m.Field[Whispers, @m.Id[Hiker], @m.Told]
}

///|
/// `places`: what the two say of which is first.
fn whispers(
  places : (Int32, Int32)?,
) -> @m.Interaction[Whispers, Unit, @m.System] {
  @m.interaction(
    "Whispers",
    who=@m.system,
    outcome=@m.done(),
    i => {
      tale: i.arg_id("tale_id", tale.name, @m.anyones().on_its_own(why="a try")),
      one: i.arg_id("one_id", hiker.name, @m.anyones().on_its_own(why="a try")),
      two: i.arg_id("two_id", hiker.name, @m.anyones().on_its_own(why="a try")),
    },
    does=(i, _) => {
      let tells = (to : @m.Field[Whispers, @m.Id[Hiker], @m.Told]) => {
        @m.at(tale, e => @m.by_id(e[i.tale]), (t, e) => {
          @m.when(
            t[tale.f.to].is_none(),
            tale_pen.apply(t.set(tale.f.to, @m.some(e[to].pointer()))),
          ).otherwise(@m.skip(why="somebody has been told"))
        })
      }
      match places {
        None => [tells(i.one), tells(i.two)]
        Some((a, b)) =>
          [
            tells(i.one).in_turn(place=a, by=(_ : @m.Event[Unit, Whispers]) => {
              []
            }),
            tells(i.two).in_turn(place=b, by=(_ : @m.Event[Unit, Whispers]) => {
              []
            }),
          ]
      }
    },
  )
}

///|
async test "of two rules that both ask whether it is still empty only the one said to be first writes what is written once" {
  let out = []
  for places in [None, Some((1, 1)), Some((1, 2)), Some((2, 1))] {
    let whispers = whispers(places)
    let modules = [
      @m.module_("tales", [hiker.part(), tale.part(), whispers.part()], wires=_ => {
        ()
      }),
    ]
    let told = []
    let asked = unsaid_of(modules) != ""
    on_new(
      "told_once_\{@debug.to_string(places).length()}",
      modules,
      unsaid=asked,
      async fn(t) {
        let said = []
        let here = [@trial.holds(hiker.f.presence, Here)]
        let who = [
          t.seed(hiker, here),
          t.seed(hiker, here),
          t.seed(hiker, here),
        ]
        let one = t.seed(tale, [
          @trial.holds(tale.f.by, who[0]),
          @trial.holds(tale.f.to, None),
          @trial.holds(tale.f.text, @m.Personal::of("Ann")),
        ])
        for _ in 0..<2 {
          let done = code(() => {
            ignore(
              t
              .app()
              .dispatch(whispers, by=t.door().system("the desk"), [
                whispers.f.tale.to(one),
                whispers.f.one.to(who[1]),
                whispers.f.two.to(who[2]),
              ]),
            )
          })
          let done = if done.contains("nothing says which of them is first") {
            "neither is said to be first"
          } else {
            done
          }
          let to = t.rows(tale)[0][tale.f.to]
          let named = ["Ann", "the one", "the other"]
            .iter()
            .zip(who.iter())
            .filter(w => Some(w.1.pointer()) == to)
            .map(w => w.0)
            .join("")
          said.push(
            "\{done}, and it names \{if named == "" { "nobody" } else { named }}",
          )
        }
        // It is the same whichever database it is.
        let said = said.join("; ")
        if !told.contains(said) {
          told.push(said)
        }
      },
    ) catch {
      error => told.push(told_of(error))
    }
    let asked = if asked { "it is asked at the start; " } else { "" }
    out.push("\{@debug.to_string(places)}: \{asked}\{told.join(" | ")}")
  }
  inspect(
    out.join("\n"),
    content=(
      #|None: it is asked at the start; neither is said to be first, and it names nobody; neither is said to be first, and it names nobody
      #|Some((1, 1)): it is asked at the start; neither is said to be first, and it names nobody; neither is said to be first, and it names nobody
      #|Some((1, 2)): done, and it names the one; done, and it names the one
      #|Some((2, 1)): done, and it names the other; done, and it names the other
    ),
  )
}
