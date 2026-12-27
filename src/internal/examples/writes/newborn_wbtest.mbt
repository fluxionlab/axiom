// Whether a row was made in this dispatch is asked of the row a rule is about, however the rule came upon it.

///|
struct Egg {
  no : @m.Field[Egg, Int64, @m.Fixed]
  /// The number of the one that is looked up once this is there.
  finds : @m.Field[Egg, Int64, @m.Fixed]
  /// What the rule wired to its birth has seen, and what one that finds it by its number has.
  at_birth : @m.Field[Egg, String, @m.Mutable]
  found : @m.Field[Egg, String, @m.Mutable]
}

///|
let egg_pen : @m.Pen[Egg] = @m.pen(
  @m.name("Egg"),
  c => {
    no: c.col("no", @m.int),
    finds: c.col("finds", @m.int),
    at_birth: c.mutable("at_birth", short),
    found: c.mutable("found", short),
  },
  keys=e => {
    [@m.key([e.no.col()], or_refuse=@m.refusal("egg_twice", status=409))]
  },
)

///|
let egg : @m.Entity[Egg] = egg_pen.entity()

///|
struct Lays {
  lays : @m.Field[Lays, Int64, @m.Told]
  finds : @m.Field[Lays, Int64, @m.Told]
}

///|
/// Makes one where there is none of that number.
let lays : @m.Interaction[Lays, Unit, @m.System] = @m.interaction(
  "Lays",
  who=@m.system,
  outcome=@m.done(),
  i => { lays: i.arg("lays", @m.int), finds: i.arg("finds", @m.int), },
)

///|
fn lays_rules(i : Lays, _ : @m.Me[Lays, @m.System]) -> Array[@m.Step[Lays]] {
  [
    @m.at(
      egg,
      e => {
        egg_pen.or_born([egg.f.no.matches(e[i.lays])], [
          egg.f.finds.from(e[i.finds]),
          egg.f.at_birth.from(@m.lit("")),
          egg.f.found.from(@m.lit("")),
        ])
      },
      (_, _) => @m.always(@m.skip(why="it is only to be there")),
    ),
  ]
}

///|
async test "a row is new to every rule of the dispatch that has made it, and to none after" {
  let modules = [
    @m.module_("eggs", [egg.part(), lays.part()], wires=w => {
      w.when_asked(lays, lays_rules)
      let seen = (
        x : @m.Host[Egg, Egg],
        into : @m.Field[Egg, String, @m.Mutable],
      ) => {
        @m.always(
          egg_pen.apply(
            x.set(into, @m.choose(x.newborn(), @m.lit("new"), @m.lit("old"))),
          ),
        )
      }
      w.on(egg.born(), [
        @m.at(egg, _ => @m.own_row(), (x, _) => seen(x, egg.f.at_birth)),
        @m.at(
          egg,
          e => {
            @m.by_key(
              [egg.f.no.matches(e[egg.f.finds])],
              missing=@m.refuse(@m.refusal("no_egg", status=404)),
            )
          },
          (x, _) => seen(x, egg.f.found),
        ),
      ])
    }),
  ]
  let on = async fn(store : @app.Store) {
    let t = @trial.Trial::open(modules, store~, starts_at=start)
    let by = t.door().system("the clerk")
    let go = async fn(makes : Int64, finds : Int64) {
      ignore(
        t
        .app()
        .dispatch(lays, by~, [lays.f.lays.to(makes), lays.f.finds.to(finds)]),
      )
    }
    let seen = async fn(no : Int64) {
      let row = t.rows(egg).filter(e => e[egg.f.no] == no)[0]
      (row[egg.f.at_birth], row[egg.f.found])
    }
    // Wired to its birth, and found by another rule of the same dispatch.
    go(1L, 1L)
    assert_eq(seen(1L), ("new", "new"))
    // It was there before this one, that makes another.
    go(2L, 1L)
    assert_eq(seen(1L), ("new", "old"))
    assert_eq(seen(2L), ("new", ""))
    t.close()
  }
  on(@app.sqlite(":memory:")) catch {
    error => fail("on SQLite: \{told_of(error)}")
  }
  @bench.on_postgres("newborn_told", async fn(url) { on(@app.postgres(url)) }) catch {
    error => fail("on PostgreSQL: \{told_of(error)}")
  }
}
