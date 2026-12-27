// Vines with grapes on them, and what is done to them when they are pruned.

///|
struct Vine {
  no : @m.Field[Vine, Int64, @m.Fixed]
  cap : @m.Field[Vine, Int64, @m.Mutable]
  load : @m.Field[Vine, Int64, @m.Derived]
  many : @m.Field[Vine, Int64, @m.Derived]
  asked : @m.Field[Vine, Int64, @m.Derived]
  picks : @m.Field[Vine, Int64, @m.Derived]
  pick : @m.Field[Vine, @m.Points[Cask], @m.Mutable]
}

///|
let vine_pen : @m.Pen[Vine] = @m.pen(
  @m.name("Vine"),
  c => {
    no: c.col("no", @m.int),
    cap: c.mutable("cap", @m.int),
    load: c.derived("load", @m.int),
    many: c.derived("many", @m.int),
    asked: c.derived("asked", @m.int),
    picks: c.derived("picks", @m.int),
    pick: c.mutable("pick", @m.points_to(cask.name, why="a try")),
  },
  keys=c => [@m.key([c.no.col()], or_refuse=no)],
)

///|
let vine : @m.Entity[Vine] = vine_pen.entity()

///|
struct Cask {
  no : @m.Field[Cask, Int64, @m.Fixed]
  n : @m.Field[Cask, Int64, @m.Mutable]
}

///|
let cask_pen : @m.Pen[Cask] = @m.pen(@m.name("Cask"), c => {
  no: c.col("no", @m.int),
  n: c.mutable("n", @m.int),
})

///|
let cask : @m.Entity[Cask] = cask_pen.entity()

///|
enum Ripe {
  Green
  Soft
  Picked
  Fallen
}

///|
impl @m.Choice for Ripe with fn text(self) {
  match self {
    Green => "g"
    Soft => "s"
    Picked => "p"
    Fallen => "f"
  }
}

///|
impl @m.State for Ripe with fn next(self) {
  match self {
    Green => [Soft, Picked, Fallen]
    Soft | Fallen => [Picked]
    Picked => []
  }
}

///|
struct Grape {
  vine : @m.Field[Grape, @m.Id[Vine], @m.Link]
  cask : @m.Field[Grape, @m.Id[Cask], @m.Link]
  k : @m.Field[Grape, Int64, @m.Fixed]
  w : @m.Field[Grape, Int64, @m.Mutable]
  st : @m.Field[Grape, Ripe, @m.Staged]
}

///|
let grape_pen : @m.Pen[Grape] = @m.pen(
  @m.name("Grape"),
  c => {
    vine: c.refers("vine_id", vine.name),
    cask: c.refers("cask_id", cask.name),
    k: c.col("k", @m.int),
    w: c.mutable("w", @m.int),
    st: c.state("st", all=[Green, Soft, Picked, Fallen], born=[Green]),
  },
  keys=c => [@m.key([c.vine.col(), c.k.col()], or_refuse=no)],
)

///|
let grape : @m.Entity[Grape] = grape_pen.entity()

///|
struct Prune {
  vine : @m.Field[Prune, @m.Id[Vine], @m.Link]
  other : @m.Field[Prune, @m.Id[Vine], @m.Link]
  grape : @m.Field[Prune, @m.Id[Grape], @m.Link]
  next : @m.Field[Prune, @m.Id[Grape], @m.Link]
  last : @m.Field[Prune, @m.Id[Grape], @m.Link]
  cask : @m.Field[Prune, @m.Id[Cask], @m.Link]
  by : @m.Field[Prune, Int64, @m.Fixed]
}

///|
let prune_pen : @m.Pen[Prune] = @m.pen(@m.name("Prune"), c => {
  vine: c.refers("vine_id", vine.name),
  other: c.refers("other_id", vine.name),
  grape: c.refers("grape_id", grape.name),
  next: c.refers("next_id", grape.name),
  last: c.refers("last_id", grape.name),
  cask: c.refers("cask_id", cask.name),
  by: c.col("by", @m.int),
})

///|
let prune : @m.Entity[Prune] = prune_pen.entity()

///|
struct PruneAll {
  vine : @m.Field[PruneAll, @m.Id[Vine], @m.Told]
  other : @m.Field[PruneAll, @m.Id[Vine], @m.Told]
  grape : @m.Field[PruneAll, @m.Id[Grape], @m.Told]
  next : @m.Field[PruneAll, @m.Id[Grape], @m.Told]
  last : @m.Field[PruneAll, @m.Id[Grape], @m.Told]
  cask : @m.Field[PruneAll, @m.Id[Cask], @m.Told]
  by : @m.Field[PruneAll, Int64, @m.Told]
  rows : @m.Appends[PruneAll, Prune]
}

///|
let prune_all : @m.Interaction[PruneAll, Unit, @m.System] = @m.interaction(
  "PruneAll",
  who=@m.system,
  outcome=@m.done(),
  i => {
    vine: i.arg_id("vine_id", vine.name, @m.anyones().on_its_own(why="a try")),
    other: i.arg_id("other_id", vine.name, @m.anyones().on_its_own(why="a try")),
    grape: i.arg_id(
      "grape_id",
      grape.name,
      @m.anyones().on_its_own(why="a try"),
    ),
    next: i.arg_id("next_id", grape.name, @m.anyones().on_its_own(why="a try")),
    last: i.arg_id("last_id", grape.name, @m.anyones().on_its_own(why="a try")),
    cask: i.arg_id("cask_id", cask.name, @m.anyones().on_its_own(why="a try")),
    by: i.arg("by", @m.int),
    rows: i.appends_one(prune),
  },
  decide=(_, args, i) => {
    let f = prune.f
    [
      prune_pen.row(i.rows, [
        f.vine.to(args[i.vine]),
        f.other.to(args[i.other]),
        f.grape.to(args[i.grape]),
        f.next.to(args[i.next]),
        f.last.to(args[i.last]),
        f.cask.to(args[i.cask]),
        f.by.to(args[i.by]),
      ]),
    ]
  },
)

///|
struct AddTo {
  grape : @m.Field[AddTo, @m.Id[Grape], @m.Told]
}

///|
/// Whoever comes in between.
let heaps : @m.Interaction[AddTo, Unit, @m.System] = @m.interaction(
  "Heaps",
  who=@m.system,
  outcome=@m.done(),
  i => {
    grape: i.arg_id(
      "grape_id",
      grape.name,
      @m.anyones().on_its_own(why="a try"),
    ),
  },
)

///|
struct CapOf {
  vine : @m.Field[CapOf, @m.Id[Vine], @m.Told]
}

///|
let caps : @m.Interaction[CapOf, Unit, @m.System] = @m.interaction(
  "Caps",
  who=@m.system,
  outcome=@m.done(),
  i => {
    vine: i.arg_id("vine_id", vine.name, @m.anyones().on_its_own(why="a try")),
  },
)

///|
type Pruned = @m.Event[Grape, Prune]

///|
/// Twice as much and one more. Who does not know that another has added something comes to something else.
fn grown(x : @m.Host[Grape, Prune]) -> @m.Effect[Grape, Prune] {
  x.set(grape.f.w, x[grape.f.w] + x[grape.f.w] + @m.lit(1L))
}

///|
/// The grape is picked, and then its cask gets twice as much and one more.
fn[V] picked(x : @m.Host[Grape, V]) -> @m.Effect[Grape, V] {
  x.moves(grape.f.st, from=[Green, Soft, Fallen], to=Picked, or_refuse=no)
}

///|
/// Its place, where one is given: by whoever owns what two of these may meet in.
fn[H, V] of_the_vines(place : Int32?, cases : @m.Cases[H, V]) -> @m.Cases[H, V] {
  match place {
    Some(place) => vine_pen.in_turn(place~, grape_pen.in_turn(place~, cases))
    None => cases
  }
}

///|
/// All of the examples: the vines have a cap of 5, and it becomes 10. On the first is grape 1 and grape 8, on the other
/// grape 3; each has the weight 1, and a cask of its own with 1 in it.
/// `soft`: what is done when one gets soft, instead of its going on.
fn vines(
  rules : Array[@m.Step[Prune]],
  soft? : Array[@m.Step[Grape]],
) -> @m.Module {
  @m.module_(
    "vines",
    [
      vine.part(),
      cask.part(),
      grape.part(),
      prune.part(),
      prune_all.part(),
      heaps.part(),
      caps.part(),
    ],
    wires=w => {
      w.compute(
        vine.f.load,
        @m.sum(grape, by=grape.f.vine, value=x => x[grape.f.w]),
      )
      w.compute(vine.f.many, @m.count(grape, by=grape.f.vine))
      w.compute(
        vine.f.picks,
        @m.count(grape, by=grape.f.vine, where_=x => {
          x[grape.f.st].among([Picked])
        }),
      )
      w.compute(vine.f.asked, @m.count(prune, by=prune.f.vine))
      w.when_asked(heaps, (i, _) => {
        [
          @m.at(grape, e => @m.by_id(e[i.grape], missing=@m.skip(why="gone")), (
            x,
            _,
          ) => {
            @m.always(
              grape_pen.apply(x.set(grape.f.w, x[grape.f.w] + @m.lit(10L))),
            )
          }),
        ]
      })
      w.when_asked(caps, (i, _) => {
        [
          @m.at(vine, e => @m.by_id(e[i.vine], missing=@m.skip(why="gone")), (
            x,
            _,
          ) => {
            @m.always(
              vine_pen.apply(x.set(vine.f.cap, x[vine.f.load] + @m.lit(1L))),
            )
          }),
        ]
      })
      w.on(prune.born(), rules)
      // A grape that is heavy goes on by itself: once it is soft, once it is there, and once it has fallen, where that
      // goes by what it was before it fell.
      let goes_on = (
        weighs : (@m.Event[Grape, Grape]) -> @m.Expr[Grape, Grape, Int64],
      ) => {
        @m.at(grape, e => @m.by_id(e.id()), (x, e) => {
          @m.when(weighs(e).less(@m.lit(8L)), @m.skip(why="light")).otherwise(
            grape_pen.apply(picked(x)),
          )
        })
      }
      w.on(
        grape.f.st.enters(Soft),
        soft.unwrap_or([goes_on(e => e[grape.f.w])]),
      )
      w.on(grape.born(), [goes_on(e => e[grape.f.w])])
      w.on(grape.f.st.enters(Fallen), [goes_on(e => e.was(grape.f.w))])
      w.on(grape.f.st.enters(Picked), [
        @m.at(cask, e => @m.by_id(e[grape.f.cask]), (x, e) => {
          cask_pen.in_turn(
            by=[e[grape.f.k].first_least()],
            @m.always(
              cask_pen.apply(
                x.set(cask.f.n, x[cask.f.n] + x[cask.f.n] + @m.lit(1L)),
              ),
            ),
          )
        }),
      ])
    },
  )
}

///|
priv struct Planted {
  vines : Array[@m.Id[Vine]]
  grapes : Array[@m.Id[Grape]]
  casks : Array[@m.Id[Cask]]
}

///|
async fn planted(t : @trial.Trial) -> Planted {
  for one in ["Prune", "Grape", "Vine", "Cask"] {
    ignore(t.under().env.driver.execute("DELETE FROM \{@names.table(one)}", []))
  }
  let casks = []
  for k in [1L, 8L, 3L] {
    casks.push(
      t.seed(cask, [@trial.holds(cask.f.no, k), @trial.holds(cask.f.n, 1L)]),
    )
  }
  let vines = []
  for no in [1L, 2L] {
    vines.push(
      t.seed(vine, [
        @trial.holds(vine.f.no, no),
        @trial.holds(vine.f.cap, 5L),
        @trial.holds(vine.f.pick, casks[0].pointer()),
      ]),
    )
  }
  let grapes = []
  for i, one in [(1L, 0), (8L, 0), (3L, 1)] {
    let (k, on) = one
    grapes.push(
      t.seed(grape, [
        @trial.holds(grape.f.vine, vines[on]),
        @trial.holds(grape.f.cask, casks[i]),
        @trial.holds(grape.f.k, k),
        @trial.holds(grape.f.w, 1L),
        @trial.holds(grape.f.st, Green),
      ]),
    )
  }
  { vines, grapes, casks, }
}

///|
/// What is there: the cap of each vine, the weight and the state of each grape, and what is in each cask.
async fn stands(t : @trial.Trial) -> String {
  [
    found(t, "SELECT \"cap\" FROM \{@names.table("Vine")} ORDER BY \"no\""),
    found(
      t,
      "SELECT \"k\", \"w\", \"st\" FROM \{@names.table("Grape")} ORDER BY 1",
    ),
    found(t, "SELECT \"n\" FROM \{@names.table("Cask")} ORDER BY \"no\""),
  ].join(" | ")
}

///|
/// Asked of the engine itself, so that somebody may stand beside it.
fn asked_for(name : String, cells : @plan.Cells) -> @run.Cause {
  Asked(
    interaction=name,
    by={
      kind: System,
      name: "system",
      id: "c",
      claims: [],
      layers: [],
      until: None,
    },
    cells~,
    seen=Map([]),
  )
}

///|
/// Whoever comes in between.
#derive(Debug)
priv enum Between {
  /// This grape gets heavier.
  Heaps(Int32)
  /// The cap of this vine becomes what is on it and one more.
  Caps(Int32)
}

///|
fn Between::cause(
  self : Between,
  there : Planted,
  cap : @kernel.Cap,
) -> @run.Cause {
  match self {
    Heaps(i) =>
      asked_for("Heaps", Map([("grape_id", Text(there.grapes[i].text(cap)))]))
    Caps(i) =>
      asked_for("Caps", Map([("vine_id", Text(there.vines[i].text(cap)))]))
  }
}

///|
type OfVine = @m.Field[Prune, @m.Id[Vine], @m.Link]

///|
type OfGrape = @m.Field[Prune, @m.Id[Grape], @m.Link]

///|
/// The vine gets another cap.
fn capped(which : OfVine, place : Int32?) -> @m.Step[Prune] {
  @m.at(vine, e => @m.by_id(e[which]), (x, e) => {
    of_the_vines(
      place,
      @m.always(vine_pen.apply(x.set(vine.f.cap, e[prune.f.by]))),
    )
  })
}

///|
/// The grape gets heavy.
fn heavy(which : OfGrape, place : Int32?) -> @m.Step[Prune] {
  @m.at(grape, e => @m.by_id(e[which]), (x, e) => {
    of_the_vines(
      place,
      @m.always(grape_pen.apply(x.set(grape.f.w, e[prune.f.by] + @m.lit(1L)))),
    )
  })
}

///|
/// The grapes of the vine that are under its cap, all of them or the first few, the greatest first.
fn under_the_cap(take : Int32?, place : Int32?) -> @m.Step[Prune] {
  let through = match take {
    Some(take) => @m.only_first(take, by=grape.f.k.falling())
    None => @m.any_order(why="each on its own")
  }
  @m.each(
    grape,
    within=grape.f.vine,
    of=e => e[prune.f.vine],
    if_none=None,
    where_=(d, e) => d[grape.f.k].less(e[prune.f.vine.then(vine.f.cap)]),
    through~,
    (x, _) => of_the_vines(place, @m.always(grape_pen.apply(grown(x)))),
  )
}

///|
/// This grape gets heavier, or is picked where that does not hold.
fn or_picked(
  which : OfGrape,
  holds : (@m.Host[Grape, Prune], Pruned) -> @m.Expr[Grape, Prune, Bool],
  place : Int32?,
) -> @m.Step[Prune] {
  @m.at(grape, e => @m.by_id(e[which]), (x, e) => {
    of_the_vines(
      place,
      @m.when(holds(x, e), grape_pen.apply(grown(x))).otherwise(
        grape_pen.apply(picked(x)),
      ),
    )
  })
}

///|
/// What the rule goes by is the cap of its vine, asked of what has caused it.
fn low(_x : @m.Host[Grape, Prune], e : Pruned) -> @m.Expr[Grape, Prune, Bool] {
  e[prune.f.vine.then(vine.f.cap)].less(@m.lit(8L))
}

///|
fn low_(e : Pruned) -> @m.Expr[Grape, Prune, Bool] {
  e[prune.f.vine.then(vine.f.cap)].less(@m.lit(8L))
}

///|
/// What is computed for the vine the grape is on.
fn below(
  column : @m.Field[Vine, Int64, @m.Derived],
  most : Int64,
) -> (@m.Host[Grape, Prune], Pruned) -> @m.Expr[Grape, Prune, Bool] {
  (x, _) => x[grape.f.vine.then(column)].less(@m.lit(most))
}

///|
/// Or the weight of a grape.
fn light(
  which : OfGrape,
) -> (@m.Host[Grape, Prune], Pruned) -> @m.Expr[Grape, Prune, Bool] {
  (_, e) => e[which.then(grape.f.w)].less(@m.lit(8L))
}

///|
/// One more grape, on this vine.
fn new_grape(
  on : (@m.Host[Grape, Prune], Pruned) -> @m.Expr[Grape, Prune, @m.Id[Vine]],
  place : Int32?,
) -> @m.Step[Prune] {
  @m.at(grape, e => @m.by_id(e[prune.f.grape]), (x, e) => {
    of_the_vines(
      place,
      @m.always(
        grape_pen.apply(
          grape_pen.born(_ => {
            [
              grape.f.vine.from(on(x, e)),
              grape.f.cask.from(e[prune.f.cask]),
              grape.f.k.from(@m.lit(20L)),
              grape.f.w.from(@m.lit(1L)),
              grape.f.st.born(Green),
            ]
          }),
        ),
      ),
    )
  })
}

///|
/// Prunes there, with somebody beside it.
async fn pruned(
  t : @trial.Trial,
  cap : @kernel.Cap,
  there : Planted,
  probe : @run.Probe,
) -> Unit {
  let id = (id : String) => @plan.Value::Text(id)
  ignore(
    @engine.dispatch(
      t.under().probed(probe),
      asked_for(
        "PruneAll",
        Map([
          ("vine_id", id(there.vines[0].text(cap))),
          ("other_id", id(there.vines[1].text(cap))),
          ("grape_id", id(there.grapes[0].text(cap))),
          ("next_id", id(there.grapes[2].text(cap))),
          ("cask_id", id(there.casks[1].text(cap))),
          ("last_id", id(there.grapes[1].text(cap))),
          ("by", Int(10L)),
        ]),
      ),
    ),
  )
}
