// Two rules of which nothing says who is first need no order where it can be told that a condition does not hold.
// What may tell it is what is so whatever numbers there are: what never changes, what is written out, and a state.
// What stands in any other column may not, though nobody changes it in this dispatch: with other numbers the very
// same rules would need an order. Here a rule about one tin does something only on a condition, and by that alone
// it meets the other rule.

///|
struct Cellar {
  number : @m.Field[Cellar, Int64, @m.Mutable]
  firm : @m.Field[Cellar, Int64, @m.Fixed]
  holds : @m.Field[Cellar, Int64, @m.Derived]
}

///|
let cellar_pen : @m.Pen[Cellar] = @m.pen(@m.name("Cellar"), c => {
  number: c.mutable("number", @m.int),
  firm: c.col("firm", @m.int),
  holds: c.derived("holds", @m.int),
})

///|
let cellar : @m.Entity[Cellar] = cellar_pen.entity()

///|
struct Tin {
  cellar : @m.Field[Tin, @m.Id[Cellar], @m.Link]
  k : @m.Field[Tin, Int64, @m.Fixed]
  n : @m.Field[Tin, Int64, @m.Mutable]
  m : @m.Field[Tin, Int64, @m.Mutable]
  near : @m.Field[Tin, @m.Points[Cellar]?, @m.Mutable]
  st : @m.Field[Tin, St, @m.Staged]
}

///|
let tin_pen : @m.Pen[Tin] = @m.pen(
  @m.name("Tin"),
  c => {
    cellar: c.refers("cellar_id", cellar.name),
    k: c.col("k", @m.int),
    n: c.mutable("n", @m.int),
    m: c.mutable("m", @m.int),
    near: c.mutable(
      "near",
      @m.opt(@m.points_to(cellar.name, why="for this example")),
    ),
    st: c.state("st", all=all_st, born=[P, H]),
  },
  keys=c => [@m.key([c.cellar.col(), c.k.col()], or_refuse=no)],
)

///|
let tin : @m.Entity[Tin] = tin_pen.entity()

///|
struct Store_tin {
  cellar : @m.Field[Store_tin, @m.Id[Cellar], @m.Found]
  tin : @m.Field[Store_tin, @m.Id[Tin], @m.Found]
  told : @m.Field[Store_tin, Int64, @m.Told]
}

///|
/// Where the number comes from that a new tin is given.
#derive(Eq, Debug)
priv enum GivenBy {
  WrittenOut
  /// By a column of the cellar that never changes.
  WhatStays
  /// By a column of the cellar that may be changed, and by nobody here.
  WhatMayChange
  ThePayload
}

///|
/// What the condition goes by.
#derive(Eq, Debug)
priv enum GoesBy {
  /// The rule makes a new tin and goes on with it if its number is less than one. The other makes a tin as well,
  /// and the first writes down how many there are.
  NewNumber(GivenBy)
  /// The rule makes a new tin, and the other goes through all of the cellar whose number is less than one.
  NewInTheSet(GivenBy)
  /// The rule is about a tin that is there, and both write into it.
  ItsNumber
  ItsKey
  ItsState
  /// Whether it is near no cellar, or whether it is near one.
  NearNone
  NearOne
}

///|
/// Whether it may be gone by.
fn GoesBy::is_firm(self : GoesBy) -> Bool {
  match self {
    NewNumber(by) | NewInTheSet(by) => by is (WrittenOut | WhatStays)
    ItsKey | ItsState => true
    ItsNumber | NearNone | NearOne => false
  }
}

///|
/// `yes`: whether the condition holds with the numbers there are.
fn tins(goes_by : GoesBy, yes : Bool) -> @m.Module {
  let f = tin.f
  let n = if yes { 0L } else { 3L }
  let store : @m.Interaction[Store_tin, Unit, @m.System] = @m.interaction(
    "StoreTin",
    who=@m.system,
    outcome=@m.done(),
    i => {
      let why = "for this example"
      {
        cellar: i.arg_row("cellar", cellar.name, missing=no, on_its_own=why),
        tin: i.arg_row("tin", tin.name, missing=no, on_its_own=why),
        told: i.arg("told", @m.int),
      }
    },
  )
  @m.module_("tins", [cellar.part(), tin.part(), store.part()], wires=w => {
    w.when_asked(store, (i, _) => {
      let skip = @m.skip(why="it is another")
      let make = (k : Int64, e : @m.Event[Tin, Store_tin], by : GivenBy) => {
        let n = match by {
          WrittenOut => @m.lit(n)
          WhatStays => e[i.cellar.then(cellar.f.firm)]
          WhatMayChange => e[i.cellar.then(cellar.f.number)]
          ThePayload => e[i.told]
        }
        tin_pen.or_born(
          [f.cellar.matches(e[i.cellar]), f.k.matches(@m.lit(k))],
          [
            f.n.from(n),
            f.m.from(@m.lit(0L)),
            f.near.from(@m.none()),
            f.st.born(P),
          ],
        )
      }
      let makes_only = (k : Int64) => {
        @m.at(tin, e => make(k, e, WrittenOut), (x, _) => {
          @m.always(tin_pen.apply(x.set(f.near, @m.none())))
        })
      }
      let writes = (m : Int64) => {
        @m.at(tin, e => @m.by_id(e[i.tin]), (x, _) => {
          @m.always(tin_pen.apply(x.set(f.m, @m.lit(m))))
        })
      }
      let few = @m.lit(1L)
      match goes_by {
        NewNumber(by) =>
          [
            @m.at(tin, e => make(5L, e, by), (x, _) => {
              @m.when(
                x[f.n].less(few),
                tin_pen.apply(x.set(f.m, x[f.cellar.then(cellar.f.holds)])),
              ).otherwise(skip)
            }),
            makes_only(7L),
          ]
        NewInTheSet(by) =>
          [
            @m.at(tin, e => make(5L, e, by), (x, _) => {
              @m.always(tin_pen.apply(x.set(f.near, @m.none())))
            }),
            @m.each(
              tin,
              within=f.cellar,
              of=e => e[i.cellar],
              where_=(x, _) => x[f.n].less(few),
              through=tin_pen.rows_in_turn(by=[f.k.rising()]),
              rows=@m.WithNew,
              (x, _) => @m.always(tin_pen.apply(x.set(f.m, @m.lit(1L)))),
            ),
          ]
        _ =>
          [
            @m.at(tin, e => @m.by_id(e[i.tin]), (x, _) => {
              let cond = match goes_by {
                ItsKey => x[f.k].less(few)
                ItsState => x[f.st].among([P])
                NearNone => x[f.near].is_none()
                NearOne => x[f.near].is_none().negate()
                _ => x[f.n].less(few)
              }
              @m.when(cond, tin_pen.apply(x.set(f.m, @m.lit(1L)))).otherwise(
                skip,
              )
            }),
            writes(2L),
          ]
      }
    })
    w.compute(cellar.f.holds, @m.count(tin, by=f.cellar))
  })
}

///|
async fn tins_come_to(
  store : @app.Store,
  goes_by : GoesBy,
  yes : Bool,
) -> String {
  let trial = opened([tins(goes_by, yes)], store)
  let n = if yes { 0L } else { 3L }
  let at = trial.seed(cellar, [
    @trial.holds(cellar.f.number, n),
    @trial.holds(cellar.f.firm, n),
  ])
  let one = trial.seed(tin, [
    @trial.holds(tin.f.cellar, at),
    @trial.holds(tin.f.k, n),
    @trial.holds(tin.f.n, if goes_by is ItsNumber { n } else { 3L }),
    @trial.holds(tin.f.m, 0L),
    @trial.holds(
      tin.f.near,
      if yes == (goes_by is NearOne) {
        Some(at.pointer())
      } else {
        None
      },
    ),
    @trial.holds(tin.f.st, if yes { P } else { H }),
  ])
  let cap = trial.under().env.cap
  let got = outcome(
    trial,
    () => {
      ignore(
        @engine.dispatch(
          trial.under(),
          Asked(
            interaction="StoreTin",
            by={
              kind: System,
              name: "system",
              id: "the clerk",
              claims: [],
              layers: [],
              until: None,
            },
            cells={
              "cellar": Text(at.text(cap)),
              "tin": Text(one.text(cap)),
              "told": Int(n),
            },
            seen={},
          ),
        ),
      )
    },
    () => {
      found(
        trial,
        "SELECT \"k\", \"n\", \"m\" FROM \{@names.table("Tin")} ORDER BY 1",
      )
    },
  )
  let late = held_late(trial)
  trial.close()
  "\{got}\{late}"
}

///|
async test "whether an order has to be said does not hang on what stands in a column that may be changed" {
  let all = [GoesBy::ItsNumber, ItsKey, ItsState, NearNone, NearOne]
  for by in [GivenBy::WrittenOut, WhatStays, WhatMayChange, ThePayload] {
    all.push(NewNumber(by))
    all.push(NewInTheSet(by))
  }
  for goes_by in all {
    for yes in [true, false] {
      let expect = if yes || !goes_by.is_firm() {
        "needs an order"
      } else {
        match goes_by {
          NewNumber(WrittenOut) => "3 3 0, 5 3 0, 7 3 0"
          NewInTheSet(WrittenOut) => "3 3 0, 5 3 0"
          // What is written out is known at the start, and what stands in a column is not.
          NewNumber(_) => at_the_start("3 3 0, 5 3 0, 7 3 0")
          NewInTheSet(_) => at_the_start("3 3 0, 5 3 0")
          _ => at_the_start("3 3 2")
        }
      }
      on_both(
        "\{@debug.to_string(goes_by)}, and it \{if yes { "holds" } else { "does not hold" }}",
        expect,
        store => tins_come_to(store, goes_by, yes),
      )
    }
  }
}
