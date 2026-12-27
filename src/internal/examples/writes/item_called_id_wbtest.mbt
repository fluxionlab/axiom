// An item of a payload, of a record in it or of an answer may well be called `id`. A row has an id of its own,
// which nobody declares; what was told is no row, and by that name its item is meant. So whatever is done with
// an item of another name comes to the same with one that is called so.

///|
struct Pail {
  no : @m.Field[Pail, Int64, @m.Fixed]
  n : @m.Field[Pail, Int64, @m.Mutable]
  saw : @m.Field[Pail, Int64, @m.Mutable]
  going : @m.Field[Pail, Going, @m.Staged]
}

///|
let pail_pen : @m.Pen[Pail] = @m.pen(@m.name("Pail"), c => {
  no: c.col("no", @m.int),
  n: c.mutable("n", @m.int),
  saw: c.mutable("saw", @m.int),
  going: c.state("going", all=[Going::Asked, Unclear_, Went, Stayed], born=[
    Asked,
  ]),
})

///|
let pail : @m.Entity[Pail] = pail_pen.entity()

///|
struct SetsPail {
  pails : @m.Appends[SetsPail, Pail]
}

///|
let sets_pail : @m.Interaction[SetsPail, Unit, @m.System] = @m.interaction(
  "SetsPail",
  who=@m.system,
  outcome=@m.done(),
  i => { pails: i.appends(pail), },
  decide=(_, _, i) => {
    [
      pail_pen.row(i.pails, [
        pail.f.no.to(7L),
        pail.f.n.to(0L),
        pail.f.saw.to(0L),
        pail.f.going.born(Going::Asked),
      ]),
    ]
  },
)

///|
struct FillsPail {
  digests : @m.Digests[FillsPail]
  letter : @m.Field[FillsPail, Int64, @m.Told]
  pail : @m.Field[FillsPail, @m.Id[Pail], @m.Found]
  by : @m.Field[FillsPail, @m.Id[Guest], @m.Told]
  words : @m.Field[FillsPail, @m.Personal[String], @m.Told]
}

///|
/// What the row, the guest and the letter are called in it. `once`: it is a report, and is written down before anything
/// is done.
fn fills_pail(
  pail_~ : String = "pail_id",
  by~ : String = "by_id",
  letter~ : String = "letter",
  once~ : Bool = false,
) -> @m.Interaction[FillsPail, Unit, @m.System] {
  let items = (i : @m.Asks[FillsPail, @m.System]) => {
    let who = i.arg_id(by, guest_.name, @m.anyones())
    FillsPail::{
      digests: i.digests(@m.digest_key("told")),
      letter: i.arg(letter, @m.int),
      pail: i.arg_row(pail_, pail.name, missing=no_visit),
      by: who,
      words: i.held_by(
        i.arg("words", @m.personal(@m.text(least=1, most=50))),
        who,
      ),
    }
  }
  let checks = (i : FillsPail) => {
    [@m.check(x => x[i.letter].at_least(@m.lit(1L)), or_refuse=too_early)]
  }
  if once {
    @m.interaction(
      "FillsPail",
      who=@m.system,
      outcome=@m.done(),
      items,
      checks~,
      once=@m.reported(i => [i.letter.col()]),
    )
  } else {
    @m.interaction(
      "FillsPail",
      who=@m.system,
      outcome=@m.done(),
      items,
      checks~,
    )
  }
}

///|
fn fills_pail_rules(
  i : FillsPail,
  _ : @m.Me[FillsPail, @m.System],
) -> Array[@m.Step[FillsPail]] {
  [
    // Where there is none it does nothing, and says nothing of it.
    @m.at(pail, e => @m.by_id(e[i.pail], missing=@m.skip(why="none")), (x, e) => {
      @m.when(e[i.letter].at_least(@m.lit(100L)), @m.refuse(too_early)).otherwise(
        pail_pen.apply(x.set(pail.f.n, x[pail.f.n] + @m.lit(1L)), more=[
          x.set(pail.f.saw, e[i.pail.then(pail.f.no)]),
        ]),
      )
    }),
  ]
}

///|
struct PailWeighed {
  no : @m.Field[PailWeighed, Int64, @m.Fixed]
  by : @m.Field[PailWeighed, @m.Id[Guest], @m.Link]
  words : @m.Field[PailWeighed, @m.Personal[String], @m.Fixed]
}

///|
/// `no` and `by` are what these two items of its answer are called.
fn weighs_pail(
  no~ : String = "no",
  by~ : String = "by_id",
) -> @m.Process[Pail, PailWeighed] {
  pail_pen.process(
    "Weighs",
    state=x => x.going,
    starts=[Asked],
    sends=x => [x[pail.f.no].sent("no")],
    retry=@m.retry(times=2, within=@m.minutes(1)),
    receipt=c => {
      let who = c.refers(by, guest_.name)
      {
        no: c.col(no, @m.int),
        by: who,
        words: c.held_by(
          c.col("words", @m.personal(@m.text(least=1, most=50))),
          who,
        ),
      }
    },
    completed=(r, x, e) => {
      @m.when(e.answer(r.no).at_least(@m.lit(100L)), @m.refuse(too_early)).otherwise(
        pail_pen.apply(
          x.moves(
            pail.f.going,
            from=[Asked, Unclear_],
            to=Went,
            or_refuse=too_early,
          ),
          more=[x.set(pail.f.n, e.answer(r.no))],
        ),
      )
    },
    failed=(x, _) => {
      @m.always(
        pail_pen.apply(
          x.moves(
            pail.f.going,
            from=[Asked, Unclear_],
            to=Stayed,
            or_refuse=too_early,
          ),
        ),
      )
    },
    unknown=Unclear_,
    look_up=@m.never_look_up(why="for this example"),
    turned=@m.turned_only_recorded(why="for this example"),
  )
}

///|
async fn on_either(name : String, run : async (@app.Store) -> Unit) -> Unit {
  run(@app.sqlite(":memory:"))
  @bench.on_postgres(name, async fn(url) { run(@app.postgres(url)) })
}

///|
/// Whom what was said is kept for: those of `guest`, and all.
async fn kept_for(t : @trial.Trial, guest : @m.Id[Guest]) -> (Int32, Int32) {
  let all = t.under().env.driver.query(
    "SELECT \"who\", \"id\" FROM \{@names.kernel_table(Personal)} WHERE \"item\" = 'words'",
    [],
  )
  let id = guest.text(@kernel.Cap::mint())
  (
    all
    .iter()
    .filter(r => {
      r.get_at(0) == Some(Text("Guest")) && r.get_at(1) == Some(Text(id))
    })
    .count(),
    all.length(),
  )
}

///|
priv struct Pails {
  t : @trial.Trial
  guest : @m.Id[Guest]
  pail : @m.Id[Pail]
}

///|
async fn pails(
  store : @app.Store,
  fills : @m.Interaction[FillsPail, Unit, @m.System],
  weighed : @m.Process[Pail, PailWeighed],
) -> Pails {
  let t = @trial.Trial::open(
    [
      @m.module_(
        "pails",
        [
          guest_.part(),
          pail.part(),
          sets_pail.part(),
          fills.part(),
          weighed.part(),
          go_away.part(),
          @m.unfinished_goes_to(@m.system).part(),
        ],
        wires=w => {
          w.when_asked(fills, fills_pail_rules)
          w.when_asked(go_away, go_away_rules)
        },
      ),
    ],
    store~,
    starts_at=start,
  )
  let guest = t.seed(guest_, [
    @trial.holds(guest_.f.name, @m.Personal::of(Some("ANN"))),
    @trial.holds(guest_.f.presence, Here),
  ])
  let set = t.app().dispatch(sets_pail, by=t.door().system("the desk"), [])
  { t, guest, pail: set.born(pail)[0], }
}

///|
async fn Pails::filled(
  self : Pails,
  fills : @m.Interaction[FillsPail, Unit, @m.System],
  letter~ : Int64 = 1L,
) -> Unit {
  ignore(
    self.t
    .app()
    .dispatch(fills, by=self.t.door().system("the desk"), [
      fills.f.letter.to(letter),
      fills.f.pail.to(self.pail),
      fills.f.by.to(self.guest),
      fills.f.words.to(@m.Personal::of("BEA")),
    ]),
  )
}

///|
/// What was said is kept for the guest and for nobody else, and goes when he is erased.
async fn Pails::goes_with_him(self : Pails, what : String) -> Unit {
  assert_eq((what, kept_for(self.t, self.guest)), (what, (1, 1)))
  leaves_us(self.t, self.guest)
  assert_eq((what, kept_for(self.t, self.guest)), (what, (0, 0)))
}

///|
async test "what is asked of an item that is called id is asked of the item" {
  for name in ["pail_id", "id"] {
    on_either("item_id_read", async fn(store) {
      let fills = fills_pail(pail_=name)
      let all = pails(store, fills, weighs_pail())
      all.filled(fills)
      let row = all.t.row(pail, all.pail).unwrap()
      assert_eq((name, row[pail.f.n], row[pail.f.saw]), (name, 1L, 7L))
      all.t.close()
    })
  }
  for name in ["letter", "id"] {
    on_either("item_id_checked", async fn(store) {
      let fills = fills_pail(letter=name)
      let all = pails(store, fills, weighs_pail())
      all.filled(fills)
      assert_eq(
        (name, all.t.row(pail, all.pail).unwrap()[pail.f.n]),
        (name, 1L),
      )
      all.t.close()
    })
  }
}

///|
struct Bung {
  no : @m.Field[Bung, Int64, @m.Told]
}

///|
struct Bungs {
  all : @m.Field[Bungs, Array[@m.Args[Bung]], @m.Told]
}

///|
async test "what is asked of an item of a record that is called id is asked of the item" {
  for name in ["no", "id"] {
    let bung = @m.record(@m.anyone, i => Bung::{ no: i.arg(name, @m.int), }, checks=b => {
      [@m.check(x => x[b.no].at_least(@m.lit(1L)), or_refuse=too_early)]
    })
    let bungs : @m.Interaction[Bungs, Unit, @m.System] = @m.interaction(
      "Bungs",
      who=@m.system,
      outcome=@m.done(),
      i => { all: i.arg("all", @m.list(bung.ty)), },
    )
    on_either("record_id", async fn(store) {
      let t = @trial.Trial::open(
        [@m.module_("bungs", [bungs.part()])],
        store~,
        starts_at=start,
      )
      for one in [(1L, "done"), (0L, "too_early")] {
        let told = said_by(() => {
          ignore(
            t
            .app()
            .dispatch(bungs, by=t.door().system("the desk"), [
              bungs.f.all.to([bung.of([bung.f.no.to(one.0)])]),
            ]),
          )
        })
        assert_eq((name, told), (name, one.1))
      }
      t.close()
    })
  }
}

///|
async test "what is personal in a payload is his whom an item called id names" {
  for name in ["by_id", "id"] {
    // What is done keeps it, and so does what is left for somebody.
    for how in [(false, 1L), (true, 1L), (true, 100L)] {
      on_either("item_id_owner", async fn(store) {
        let (once, letter) = how
        let fills = fills_pail(by=name, once~)
        let all = pails(store, fills, weighs_pail())
        assert_eq(
          said_by(() => all.filled(fills, letter~)),
          if letter == 1L {
            "done"
          } else {
            "too_early"
          },
        )
        all.goes_with_him("\{name}, \{once}, \{letter}")
        all.t.close()
      })
    }
  }
}

///|
async test "an item of an answer may be called id, and names whose the rest of it is" {
  for names in [("no", "by_id"), ("id", "by_id"), ("no", "id")] {
    for no in [5L, 100L] {
      on_either("answer_id", async fn(store) {
        let weighed = weighs_pail(no=names.0, by=names.1)
        let all = pails(store, fills_pail(), weighed)
        let told = said_by(() => {
          all.t.answers(
            weighed,
            all.pail,
            Completed([
              weighed.f.no.to(no),
              weighed.f.by.to(all.guest),
              weighed.f.words.to(@m.Personal::of("BEA")),
            ]),
          )
        })
        let n = all.t.row(pail, all.pail).unwrap()[pail.f.n]
        if no == 5L {
          assert_eq((names, told, n), (names, "done", 5L))
        } else {
          // It is left for somebody, and all of it is kept until then.
          assert_eq((names, told, n), (names, "too_early", 0L))
          all.goes_with_him("\{names.0}, \{names.1}")
        }
        all.t.close()
      })
    }
  }
}

///|
struct Looked {
  least : @m.Field[Looked, Int64, @m.Given]
  no : @m.Field[Looked, Int64, @m.Shown]
}

///|
/// What is asked with and what is shown may both be called so.
async test "what is asked of an item of a query that is called id is asked of the item" {
  let all = @m.grant(
    "all",
    of=pail,
    to=@m.anyone,
    allows=(_, _) => @m.lit(true),
    shows=_ => [pail.f.no.see()],
  )
  for names in [("least", "no"), ("id", "no"), ("least", "id")] {
    let look : @m.Query[Looked] = @m.query(
      "Look",
      of=pail,
      under=[all],
      at_most=9,
      q => { least: q.arg(names.0, @m.int), no: q.shows(names.1, pail.f.no), },
      where_=(x, a, q) => x[pail.f.no].at_least(a[q.least]),
    )
    on_either("query_id", async fn(store) {
      let t = @trial.Trial::open(
        [@m.module_("looked", [pail.part(), sets_pail.part(), look.part()])],
        store~,
        starts_at=start,
      )
      ignore(t.app().dispatch(sets_pail, by=t.door().system("the desk"), []))
      let seen = []
      for least in [7L, 8L] {
        let rows = t
          .app()
          .ask(look, by=@m.not_signed_in, [look.f.least.to(least)]).rows
        seen.push(rows.map(r => r[look.f.no]))
      }
      t.close()
      assert_eq((names, seen), (names, [[7L], []]))
    })
  }
}
