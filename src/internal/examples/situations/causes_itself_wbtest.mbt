// A rule that makes the next row of the very kind that causes it, as long as there is one more to come. What it
// writes is held before anything is done, and how often it comes back to itself nobody can tell from the rules:
// it is followed until it has come back once, and stops the dispatch where it does so again.

///|
struct Tread {
  nr : @m.Field[Tread, Int64, @m.Fixed]
  most : @m.Field[Tread, Int64, @m.Fixed]
}

///|
let tread_pen : @m.Pen[Tread] = @m.pen(
  @m.name("Tread"),
  c => { nr: c.col("nr", @m.int), most: c.col("most", @m.int), },
  keys=c => [@m.key([c.most.col(), c.nr.col()], or_refuse=no)],
)

///|
let tread : @m.Entity[Tread] = tread_pen.entity()

///|
struct GoUp {
  most : @m.Field[GoUp, Int64, @m.Told]
}

///|
let go_up : @m.Interaction[GoUp, Unit, @m.System] = @m.interaction(
  "GoUp",
  who=@m.system,
  outcome=@m.done(),
  i => { most: i.arg("most", @m.int), },
)

///|
fn go_up_rules(i : GoUp, _ : @m.Me[GoUp, @m.System]) -> Array[@m.Step[GoUp]] {
  [
    @m.at(
      tread,
      (e : @m.Event[Tread, GoUp]) => {
        tread_pen.or_born(
          [tread.f.most.matches(e[i.most]), tread.f.nr.matches(@m.lit(1L))],
          [],
        )
      },
      (_, _) => @m.always(@m.skip(why="there is one")),
    ),
  ]
}

///|
async test "a rule that makes the next one of its own kind stops where it comes back once more" {
  let f = tread.f
  let m = @m.module_("treads", [tread.part(), go_up.part()], wires=w => {
    w.when_asked(go_up, go_up_rules)
    w.on(tread.born(), [
      @m.at(tread, e => @m.by_id(e.id()), (x, _) => {
        @m.when(
          x[f.nr].less(x[f.most]),
          tread_pen.births(_ => {
            [f.nr.from(x[f.nr] + @m.lit(1L)), f.most.from(x[f.most])]
          }),
        ).otherwise(@m.skip(why="it is the last"))
      }),
    ])
  })
  // It is opened, for how often it goes round is told by what is stored; whoever looks at the listing is told of it.
  let told = "treads: Tread born#1 > treads: Tread born#1"
  assert_true(@app.listing([m]).contains("\{told}: when GoUp is asked"))
  for one in [(1L, "1"), (2L, "2"), (3L, "it stops and says why")] {
    let (most, expect) = one
    on_both("up to \{most}", expect, async fn(store) {
      let trial = @trial.Trial::open([m], store~, starts_at=start)
      let got = outcome(
        trial,
        () => {
          ignore(
            trial
            .app()
            .dispatch(go_up, by=trial.door().system("c"), [
              go_up.f.most.to(most),
            ]),
          )
        },
        () => found(trial, "SELECT COUNT(*) FROM \{@names.table("Tread")}"),
      )
      if got.contains(
          "treads: Tread born#1 has something to do once more, and it is itself that has caused it: GoUp#1 > \{told}. ",
        ) {
        "it stops and says why"
      } else {
        got
      }
    })
  }
}
