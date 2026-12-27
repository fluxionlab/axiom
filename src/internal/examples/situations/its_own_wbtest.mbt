// A decision lets a crate through only where none of the dock is finished or heavy, and says how much some of them are
// to weigh: it hands over an answer for each, and the rule of that answer writes it down on the crate. What a crate
// comes to by that is what a rule has done, however much it is what the decision wanted. It has to be counted once more
// by something that refuses, or the dispatch stops. A crate that the decision hands over is its own as it hands it
// over, and what a rule makes of it is not.

///|
/// This crate is to weigh so much from now on.
struct Term {
  crate_ : @m.Field[Term, @m.Id[Crate], @m.Link]
  k : @m.Field[Term, Int64, @m.Fixed]
  weighs : @m.Field[Term, Int64, @m.Fixed]
}

///|
let term_pen : @m.Pen[Term] = @m.pen(@m.name("Term"), c => {
  crate_: c.refers("crate_id", crate_name),
  k: c.col("k", @m.int),
  weighs: c.col("weighs", @m.int),
})

///|
let term : @m.Entity[Term] = term_pen.entity()

///|
struct Amend {
  dock : @m.Field[Amend, @m.Id[Dock], @m.Told]
  crates : @m.Field[Amend, Array[@m.Id[Crate]], @m.Told]
  weighs : @m.Field[Amend, Int64, @m.Told]
  done : @m.ProtectsSet[Amend, Crate, Dock]
  terms : @m.Appends[Amend, Term]
  more : @m.Appends[Amend, Crate]
}

///|
/// Told of no crate, it hands over a third one that weighs as much.
let amend : @m.Interaction[Amend, Unit, @m.System] = @m.interaction(
  "Amend",
  who=@m.system,
  outcome=@m.done(),
  i => {
    dock: i.arg_id("dock_id", dock.name, @m.anyones()),
    crates: i.arg_ids(
      "crate_ids",
      crate_name,
      @m.anyones().on_its_own(why="an example"),
    ),
    weighs: i.arg("weighs", @m.int),
    done: i.protects_set(
      crate_,
      within=c => c.dock,
      where_=(c, _) => {
        c[crate_.f.st].among([D]) | c[crate_.f.n].at_least(@m.lit(100L))
      },
      c => [c.k.col()],
    ),
    terms: i.appends(term),
    more: i.appends(crate_),
  },
  decide=(ctx, args, i) => {
    guard ctx.all(i.done, args[i.dock]) is [] else {
      fail("one is finished or heavy")
    }
    if args[i.crates] is [] {
      let f = crate_.f
      return [
        crate__pen.row(i.more, [
          f.dock.to(args[i.dock]),
          f.on.to(None),
          f.k.to(3L),
          f.n.to(args[i.weighs]),
          f.st.born(P),
        ]),
      ]
    }
    args[i.crates].mapi((nth, one) => {
      term_pen.row(i.terms, [
        term.f.crate_.to(one),
        term.f.k.to(nth.to_int64() + 1L),
        term.f.weighs.to(args[i.weighs]),
      ])
    })
  },
)

///|
type Amended = (@m.Host[Crate, Term], @m.Event[Crate, Term]) -> @m.Cases[
  Crate,
  Term,
]

///|
/// Two crates that weigh 1. The rules are those of a term, about its crate, in this order; `given`: for how many
/// there is one. `on_birth`: a crate is finished as soon as it is there. What comes of it: number, n and state of
/// each; or which crate has come in and is not counted.
async fn amended(
  name : String,
  expect : String,
  given~ : Int32 = 1,
  weighs~ : Int64 = 7L,
  asks~ : Array[OfDock] = [],
  on_birth~ : Bool = false,
  rules : Array[Amended],
) -> Unit {
  let f = crate_.f
  let mod = @m.module_(
    "docks",
    [dock_(asks).entity().part(), crate_.part(), term.part(), amend.part()],
    wires=w => {
      let d = dock.f
      w.compute(
        d.done,
        @m.count(crate_, by=f.dock, where_=x => x[f.st].among([D])),
      )
      w.compute(d.weight, @m.sum(crate_, by=f.dock, value=f.n))
      w.compute(
        d.heavy,
        @m.count(crate_, by=f.dock, where_=x => x[f.n].at_least(@m.lit(100L))),
      )
      if on_birth {
        w.on(crate_.born(), [
          @m.at(crate_, _ => @m.own_row(), (x, _) => {
            @m.always(
              crate__pen.apply(x.moves(f.st, from=[P], to=D, or_refuse=no)),
            )
          }),
        ])
      }
      w.on(
        term.born(),
        rules.mapi((place, cases) => {
          @m.at(crate_, e => @m.by_id(e[term.f.crate_]), (x, e) => {
            crate__pen.in_turn(
              place~,
              by=[e[term.f.k].first_least()],
              cases(x, e),
            )
          })
        }),
      )
    },
  )
  on_both(name, expect, async fn(store) {
    let t = @trial.Trial::open([mod], store~, starts_at=start, numbered=true)
    let here = t.seed(dock, [@trial.holds(dock.f.n, 0L)])
    let ids : Array[@m.Id[Crate]] = []
    for k in 1L..<3L {
      ids.push(
        t.seed(crate_, [
          @trial.holds(f.dock, here),
          @trial.holds(f.on, None),
          @trial.holds(f.k, k),
          @trial.holds(f.n, 1L),
          @trial.holds(f.st, P),
        ]),
      )
    }
    let crates = "SELECT \"k\", \"n\", \"st\" FROM \{@names.table("Crate")} ORDER BY 1"
    let out = try {
      ignore(
        t
        .app()
        .dispatch(amend, by=t.door().system("c"), [
          amend.f.dock.to(here),
          amend.f.crates.to(ids[:given].to_owned()),
          amend.f.weighs.to(weighs),
        ]),
      )
      found(t, crates)
    } catch {
      @app.Broken(why) => {
        assert_eq(found(t, crates), "1 1 p, 2 1 p")
        guard why.find(" has added ") is Some(at) else { why }
        let from = at + 11
        let id = why[from:from + why[from:].find(";").unwrap()]
        let which = found(
          t,
          "SELECT \"k\" FROM \{@names.table("Crate")} WHERE \"id\" = '\{id}'",
        )
        "stops: \{if which == "" { "the new one" } else { "crate \{which}" }}"
      }
      @m.Refused(code~, ..) => "refused: \{code}"
      error => "\{error}"
    }
    t.close()
    "\{out}\{held_late(t)}"
  })
}

///|
fn first(
  x : @m.Host[Crate, Term],
  then : @m.Then[Crate, Term],
  otherwise~ : @m.Then[Crate, Term] = @m.skip(why="an example"),
) -> @m.Cases[Crate, Term] {
  @m.when(x[crate_.f.k].less(@m.lit(2L)), then).otherwise(otherwise)
}

///|
fn to_done(x : @m.Host[Crate, Term]) -> @m.Effect[Crate, Term] {
  x.moves(crate_.f.st, from=[P], to=D, or_refuse=no)
}

///|
fn writes(
  x : @m.Host[Crate, Term],
  e : @m.Event[Crate, Term],
  more~ : Array[@m.Effect[Crate, Term]] = [],
) -> @m.Then[Crate, Term] {
  crate__pen.apply(x.set(crate_.f.n, e[term.f.weighs]), more~)
}

///|
async test "an answer: a rule finishes the crate that it writes the answer on" {
  let only : Amended = (x, e) => @m.always(writes(x, e))
  let beside : Amended = (x, e) => @m.always(writes(x, e, more=[to_done(x)]))
  amended("it is only written down", "1 7 p, 2 1 p", [only])
  amended("in another rule", "stops: crate 1", [
    only,
    (x, _) => @m.always(crate__pen.apply(to_done(x))),
  ])
  amended("in the same rule", "stops: crate 1", [beside])
  let one = at_most(d => d.done, 1L)
  amended("and it is counted", "1 7 d, 2 1 p", asks=[one], [beside])
  let none = at_most(d => d.done, 0L)
  amended("and is one too many", "refused: NOT_FROM_THERE", asks=[none], [
    beside,
  ])
  // The first time it is written down, and the second time, as it weighs 7 by then, it is finished.
  let either : Amended = (x, e) => {
    @m.when(x[crate_.f.n].equals(@m.lit(1L)), writes(x, e)).otherwise(
      crate__pen.apply(to_done(x)),
    )
  }
  amended("in another branch of a rule that may write it", "stops: crate 1", [
    either, either,
  ])
}

///|
async test "an answer: the crate is one of those by the answer itself" {
  let only : Amended = (x, e) => @m.always(writes(x, e))
  let heavy = (most : Int64) => at_most(d => d.heavy, most)
  amended("one", "stops: crate 1", weighs=100L, [only])
  amended(
    "one, and it is counted",
    "1 100 p, 2 1 p",
    weighs=100L,
    asks=[heavy(1L)],
    [only],
  )
  amended(
    "both, and they are counted",
    "1 100 p, 2 100 p",
    given=2,
    weighs=100L,
    asks=[heavy(2L)],
    [only],
  )
  amended(
    "both, and that is one too many",
    "refused: NOT_FROM_THERE",
    given=2,
    weighs=100L,
    asks=[heavy(1L)],
    [only],
  )
}

///|
async test "an answer: of two, the rule finishes one" {
  let one : Amended = (x, e) => {
    first(x, writes(x, e), otherwise=writes(x, e, more=[to_done(x)]))
  }
  amended("the second", "stops: crate 2", given=2, [one])
  amended(
    "the second, and it is counted",
    "1 7 p, 2 7 d",
    given=2,
    asks=[at_most(d => d.done, 1L)],
    [one],
  )
}

///|
/// A crate the decision hands over is its own as it hands it over. The rule of its birth makes it one of those.
async test "a new crate: a rule finishes it as soon as it is there" {
  amended("nothing is done to it", "1 1 p, 2 1 p, 3 7 p", given=0, [])
  amended("nothing counts it", "stops: the new one", given=0, on_birth=true, [])
  amended(
    "it is counted",
    "1 1 p, 2 1 p, 3 7 d",
    given=0,
    on_birth=true,
    asks=[at_most(d => d.done, 1L)],
    [],
  )
  amended(
    "it is heavy as it is handed over",
    "1 1 p, 2 1 p, 3 100 d",
    given=0,
    weighs=100L,
    on_birth=true,
    [],
  )
}

///|
struct Writer {
  st : @m.Field[Writer, St, @m.Staged]
}

///|
let writer_pen : @m.Pen[Writer] = @m.pen(@m.name("Writer"), c => {
  st: c.erases(c.state("st", all=[D, Z], born=[D]), on=[Z]),
})

///|
let writer : @m.Entity[Writer] = writer_pen.entity()

///|
struct Verse {
  dock : @m.Field[Verse, @m.Id[Dock], @m.Link]
  of : @m.Field[Verse, @m.Id[Writer], @m.Link]
  text : @m.Field[Verse, @m.Personal[String], @m.Mutable]
}

///|
let verse_pen : @m.Pen[Verse] = @m.pen(@m.name("Verse"), c => {
  let of = c.refers("of_id", writer.name)
  {
    dock: c.refers("dock_id", dock.name),
    of,
    text: c.held_by(
      c.mutable("text", @m.personal(@m.text(least=0, most=20))),
      of,
    ),
  }
})

///|
let verse : @m.Entity[Verse] = verse_pen.entity()

///|
/// Nothing is left of what stood there.
fn[H, V] is_blank(
  text : @m.Expr[H, V, @m.Personal[String]],
) -> @m.Expr[H, V, Bool] {
  text.unless_erased(_ => @m.lit(false), if_erased=true)
}

///|
struct Departs {
  dock : @m.Field[Departs, @m.Id[Dock], @m.Told]
  writer : @m.Field[Departs, @m.Id[Writer], @m.Found]
  adds : @m.Field[Departs, Int64, @m.Told]
  blank : @m.ProtectsSet[Departs, Verse, Dock]
  verses : @m.Appends[Departs, Verse]
}

///|
/// It goes by there being no verse of the dock that has been erased. Then the writer departs, which erases his; or
/// one more is handed over of a writer who has departed before, and nothing is kept of it.
async test "one more: a row comes in because somebody is erased" {
  let departs : @m.Interaction[Departs, Unit, @m.System] = @m.interaction(
    "Departs",
    who=@m.system,
    outcome=@m.done(),
    i => {
      dock: i.arg_id("dock_id", dock.name, @m.anyones()),
      writer: i.arg_row(
        "writer",
        writer.name,
        missing=no,
        on_its_own="an example",
      ),
      adds: i.arg("adds", @m.int),
      blank: i.protects_set(
        verse,
        within=l => l.dock,
        where_=(l, _) => is_blank(l[verse.f.text]),
        l => [l.of.col()],
      ),
      verses: i.appends(verse),
    },
    decide=(ctx, args, i) => {
      guard ctx.all(i.blank, args[i.dock]) is [] else { fail("one is blank") }
      let out = []
      for _ in 0L..<args[i.adds] {
        out.push(
          verse_pen.row(i.verses, [
            verse.f.dock.to(args[i.dock]),
            verse.f.of.to(args[i.writer]),
            verse.f.text.to(@m.Personal::of("one more")),
          ]),
        )
      }
      out
    },
  )
  let goes = async fn(
    name : String,
    expect : String,
    asks : Array[OfDock],
    before : Bool,
  ) {
    let mod = @m.module_(
      "verses",
      [dock_(asks).entity().part(), writer.part(), verse.part(), departs.part()],
      wires=w => {
        let d = dock.f
        w.compute(
          d.done,
          @m.count(verse, by=verse.f.dock, where_=x => is_blank(x[verse.f.text])),
        )
        w.compute(d.weight, @m.count(verse, by=verse.f.dock))
        w.compute(d.heavy, @m.count(verse, by=verse.f.dock))
        w.when_asked(departs, (i, _) => {
          [
            @m.at(writer, e => @m.by_id(e[i.writer]), (x, _) => {
              @m.when(
                x[writer.f.st].among([D]),
                writer_pen.apply(
                  x.moves(writer.f.st, from=[D], to=Z, or_refuse=no),
                ),
              ).otherwise(@m.skip(why="departed before"))
            }),
          ]
        })
      },
    )
    on_both(name, expect, async fn(store) {
      let t = @trial.Trial::open([mod], store~, starts_at=start, numbered=true) catch {
        @app.Rejected(found) =>
          return "not opened: \{found.map(f => "\{f}").join("; ")}"
      }
      let here = t.seed(dock, [@trial.holds(dock.f.n, 0L)])
      let he = t.seed(writer, [@trial.holds(writer.f.st, D)])
      let departs_ = async fn(adds : Int64) {
        ignore(
          t
          .app()
          .dispatch(departs, by=t.door().system("c"), [
            departs.f.dock.to(here),
            departs.f.writer.to(he),
            departs.f.adds.to(adds),
          ]),
        )
      }
      if before {
        departs_(0L)
      } else {
        ignore(
          t.seed(verse, [
            @trial.holds(verse.f.dock, here),
            @trial.holds(verse.f.of, he),
            @trial.holds(verse.f.text, @m.Personal::of("his")),
          ]),
        )
      }
      let out = try {
        departs_(if before { 1L } else { 0L })
        found(t, "SELECT \"done\" FROM \{@names.table("Dock")}")
      } catch {
        @app.Broken(why) =>
          if why.contains("and then the erasing has added") {
            "stops"
          } else {
            why
          }
        error => "\{error}"
      }
      t.close()
      out
    })
  }
  for before in [false, true] {
    let one = if before { "before that" } else { "by that" }
    goes("erased \{one}, and nothing counts it", "stops", [], before)
    goes(
      "erased \{one}, and it is counted",
      "1",
      [at_most(d => d.done, 1L)],
      before,
    )
  }
}
