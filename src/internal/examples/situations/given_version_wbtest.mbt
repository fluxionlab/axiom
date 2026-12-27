// A decision lets a crate through only where none of the dock is finished or heavy, and says anew how much some of
// them weigh. A rule writes that down. What a crate comes to by its new weight alone the decision knows; whatever a
// rule makes of it besides, be it in the same rule or in another branch of it, has to be counted once more by
// something that refuses, or the dispatch stops.

///|
struct Amend {
  dock : @m.Field[Amend, @m.Id[Dock], @m.Told]
  crates : @m.Field[Amend, Array[@m.Id[Crate]], @m.Told]
  weighs : @m.Field[Amend, Int64, @m.Told]
  done : @m.ProtectsSet[Amend, Crate, Dock]
  terms : @m.Rewrites[Amend, Crate]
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
    terms: i.rewrites(crate_, c => [c.n.col()], blind="an example"),
    more: i.appends(crate_),
  },
  decide=(ctx, args, i) => {
    guard ctx.all(i.done, args[i.dock]) is [] else {
      fail("one is finished or heavy")
    }
    if args[i.crates] is [] {
      let f = crate_.f
      return [
        i.more.row([
          f.dock.to(args[i.dock]),
          f.on.to(None),
          f.k.to(3L),
          f.n.to(args[i.weighs]),
          f.st.born(P),
        ]),
      ]
    }
    let out = []
    for one in args[i.crates] {
      guard ctx.old(i.terms, one) is Some(old) else { fail("no such crate") }
      out.push(i.terms.version(old, [crate_.f.n.becomes(args[i.weighs])]))
    }
    out
  },
  does=(_, _) => [],
)

///|
type Amended = (@m.Host[Crate, Amend], Amend) -> @m.Cases[Crate, Amend]

///|
/// Two crates that weigh 1. The rules go through all crates of the dock, in this order; `given`: of how many there
/// is a new version. `on_birth`: a crate is finished as soon as it is there. What comes of it: number, n and state of each; or which crate has come in and is not counted.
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
    [dock_(asks).part(), crate_.part(), amend.part()],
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
            @m.always(@m.apply(x.moves(f.st, from=[P], to=D, or_refuse=no)))
          }),
        ])
      }
      w.when_asked(amend, (i, _) => {
        rules.mapi((place, cases) => {
          at_place(
            @m.each(
              crate_,
              within=f.dock,
              of=e => e[i.dock],
              where_=(_, _) => @m.lit(true),
              (x, _) => cases(x, i),
            ),
            Some(place),
            crate_,
          )
        })
      })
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
  x : @m.Host[Crate, Amend],
  then : @m.Then[Crate, Amend],
  otherwise~ : @m.Then[Crate, Amend] = @m.skip(why="an example"),
) -> @m.Cases[Crate, Amend] {
  @m.when(x[crate_.f.k].less(@m.lit(2L)), then).otherwise(otherwise)
}

///|
fn to_done(x : @m.Host[Crate, Amend]) -> @m.Effect[Crate, Amend] {
  x.moves(crate_.f.st, from=[P], to=D, or_refuse=no)
}

///|
async test "a version: a rule finishes the crate that it writes the version of" {
  let writes : Amended = (x, i) => first(x, @m.apply(x.rewrite(i.terms)))
  let beside : Amended = (x, i) => {
    first(x, @m.apply(x.rewrite(i.terms), more=[to_done(x)]))
  }
  amended("it is only written down", "1 7 p, 2 1 p", [writes])
  amended("in another rule", "stops: crate 1", [
    writes,
    (x, _) => first(x, @m.apply(to_done(x))),
  ])
  amended("in the same rule", "stops: crate 1", [beside])
  let one = at_most(d => d.done, 1L)
  amended("and it is counted", "1 7 d, 2 1 p", asks=[one], [beside])
  let none = at_most(d => d.done, 0L)
  amended("and is one too many", "refused: NOT_FROM_THERE", asks=[none], [
    beside,
  ])
  // The first time it is written down, and the second time, as it weighs 7 by then, it is finished.
  let either : Amended = (x, i) => {
    @m.when(
      x[crate_.f.k].at_least(@m.lit(2L)),
      @m.skip(why="it is not to be done"),
    )
    .when(x[crate_.f.n].equals(@m.lit(1L)), @m.apply(x.rewrite(i.terms)))
    .otherwise(@m.apply(to_done(x)))
  }
  amended("in another branch of a rule that may write it", "stops: crate 1", [
    either, either,
  ])
}

///|
async test "a version: the decision itself makes the crate one of those" {
  let all : Amended = (x, i) => @m.always(@m.apply(x.rewrite(i.terms)))
  amended("one", "1 100 p, 2 1 p", weighs=100L, [
    (x, i) => first(x, @m.apply(x.rewrite(i.terms))),
  ])
  amended("both", "1 100 p, 2 100 p", given=2, weighs=100L, [all])
  // The rule finishes it as well, and it is one of those all the same.
  amended("one, and it is finished too", "1 100 d, 2 1 p", weighs=100L, [
    (x, i) => first(x, @m.apply(x.rewrite(i.terms), more=[to_done(x)])),
  ])
}

///|
async test "a version: of two, the rule finishes one" {
  let one : Amended = (x, i) => {
    first(
      x,
      @m.apply(x.rewrite(i.terms)),
      otherwise=@m.apply(x.rewrite(i.terms), more=[to_done(x)]),
    )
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
let writer : @m.Entity[Writer] = @m.entity(@m.name("Writer"), c => {
  st: c.erases(c.state("st", all=[D, Z], born=[D]), on=[Z]),
})

///|
struct Verse {
  dock : @m.Field[Verse, @m.Id[Dock], @m.Link]
  of : @m.Field[Verse, @m.Id[Writer], @m.Link]
  text : @m.Field[Verse, @m.Personal[String], @m.Mutable]
}

///|
let verse : @m.Entity[Verse] = @m.entity(@m.name("Verse"), c => {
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
          i.verses.row([
            verse.f.dock.to(args[i.dock]),
            verse.f.of.to(args[i.writer]),
            verse.f.text.to(@m.Personal::of("one more")),
          ]),
        )
      }
      out
    },
    does=(_, _) => [],
  )
  let goes = async fn(
    name : String,
    expect : String,
    asks : Array[OfDock],
    before : Bool,
  ) {
    let mod = @m.module_(
      "verses",
      [dock_(asks).part(), writer.part(), verse.part(), departs.part()],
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
                @m.apply(x.moves(writer.f.st, from=[D], to=Z, or_refuse=no)),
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
