// Rules that are given to an interaction where the module is put together, and not where it is declared.

///|
struct Bell {
  rung : @m.Field[Bell, Int64, @m.Kept]
  noted : @m.Field[Bell, Int64, @m.Kept]
}

///|
let bell_pen : @m.Pen[Bell] = @m.pen(@m.name("Bell"), c => {
  rung: c.kept("rung", @m.int, starts=0L),
  noted: c.kept("noted", @m.int, starts=0L),
})

///|
let bell : @m.Entity[Bell] = bell_pen.entity()

///|
let no_bell : @m.Refusal = @m.refusal("no_bell", status=404)

///|
struct Ring {
  bell : @m.Field[Ring, @m.Id[Bell], @m.Told]
  times : @m.Field[Ring, Int64, @m.Told]
}

///|
/// Everybody can declare one by this name: `times` and `own` are what it says of itself.
fn ringing(
  times : String,
  own : (Ring) -> Array[@m.Step[Ring]],
) -> @m.Interaction[Ring, Unit, @m.System] {
  @m.interaction(
    "Ring",
    who=@m.system,
    outcome=@m.done(),
    i => {
      bell: i.arg_id("bell_id", bell.name, @m.anyones()),
      times: i.arg(times, @m.int),
    },
    does=(i, _) => own(i),
  )
}

///|
/// What becomes of the bell is told by the bell.
fn rings(i : Ring) -> @m.Step[Ring] {
  @m.at(bell, e => @m.by_id(e[i.bell], missing=@m.refuse(no_bell)), (b, e) => {
    @m.always(bell_pen.apply(b.set(bell.f.rung, e[i.times])))
  })
}

///|
fn silences(i : Ring) -> @m.Step[Ring] {
  @m.at(bell, e => @m.by_id(e[i.bell], missing=@m.refuse(no_bell)), (b, _) => {
    @m.always(bell_pen.apply(b.set(bell.f.rung, @m.lit(0L))))
  })
}

///|
fn notes(i : Ring) -> @m.Step[Ring] {
  @m.at(bell, e => @m.by_id(e[i.bell], missing=@m.refuse(no_bell)), (b, e) => {
    @m.always(bell_pen.apply(b.set(bell.f.noted, e[i.times])))
  })
}

///|
/// Opens an application whose `Ring` says `own` itself and is given `bound` where the module is put
/// together. `f` is handed what a dispatch of another `Ring` comes to, alone and in a transaction of the
/// application, and what the bell says after it.
async fn ring_opened(
  store : @app.Store,
  own : (Ring) -> Array[@m.Step[Ring]],
  bound : (Ring) -> Array[@m.Step[Ring]],
  f : async (
    async (@m.Interaction[Ring, Unit, @m.System], Int64) -> (String, String),
    async () -> (Int64, Int64),
  ) -> Unit,
) -> Unit {
  let opened = ringing("times", own)
  let bells = @m.module_("bells", [bell.part(), opened.part()], wires=w => {
    w.when_asked(opened, (i, _) => bound(i))
  })
  let t = @trial.Trial::open([bells], store~, starts_at=start)
  let system = t.door().system("the clock")
  let one = t.seed(bell, [
    @trial.holds(bell.f.rung, 0L),
    @trial.holds(bell.f.noted, 0L),
  ])
  f(
    (as_, times) => {
      let args = [as_.f.bell.to(one), as_.f.times.to(times)]
      let alone = code(async fn() {
        ignore(t.app().dispatch(as_, by=system, args))
      })
      let in_one = code(async fn() {
        t
        .app()
        .transaction(by=system, within=@m.minutes(1), async fn(tx) {
          ignore(tx.dispatch(as_, args))
        })
      })
      (alone, in_one)
    },
    () => {
      let b = t.row(bell, one).unwrap()
      (b[bell.f.rung], b[bell.f.noted])
    },
  )
  t.close()
}

///|
async test "an interaction is known by all that it says itself, whatever rules it was given" {
  let unknown = "broken: Ring is not among the interactions the application was opened with"
  let none = (_ : Ring) => []
  // What it says itself, what it is given, what the bell says when it was rung with 3; and those that say
  // something else: a rule less, one more, another one, them in another order.
  let ways : Array[
    (
      (Ring) -> Array[@m.Step[Ring]],
      (Ring) -> Array[@m.Step[Ring]],
      (Int64, Int64),
      Array[(Ring) -> Array[@m.Step[Ring]]],
    ),
  ] = [
    (
      none,
      i => [rings(i)],
      (3L, 0L),
      [i => [rings(i)], i => [silences(i)], i => [rings(i), rings(i)]],
    ),
    (
      i => [rings(i)],
      none,
      (3L, 0L),
      [none, i => [silences(i)], i => [rings(i), notes(i)]],
    ),
    (
      i => [rings(i)],
      i => [notes(i)],
      (3L, 3L),
      [none, i => [notes(i)], i => [rings(i), notes(i)]],
    ),
    (
      i => [rings(i), notes(i)],
      none,
      (3L, 3L),
      [
        none,
        i => [rings(i)],
        i => [notes(i)],
        i => [notes(i), rings(i)],
        i => [rings(i), silences(i)],
      ],
    ),
  ]
  let on = async fn(store : @app.Store, n : Int32) {
    let (own, bound, says, others) = ways[n]
    ring_opened(store, own, bound, async fn(dispatched, bell_says) {
      // Declared once more to the letter it is the same.
      assert_eq(dispatched(ringing("times", own), 3L), ("done", "done"))
      assert_eq(bell_says(), says)
      for i, other in others {
        let said = dispatched(ringing("times", other), 6L)
        assert_eq((n, i, said), (n, i, (unknown, unknown)))
        assert_eq(bell_says(), says)
      }
      assert_eq(dispatched(ringing("often", own), 6L), (unknown, unknown))
      assert_eq(bell_says(), says)
    })
  }
  for n in 0..<ways.length() {
    on(@app.sqlite(":memory:"), n) catch {
      error => fail("on SQLite: \{told_of(error)}")
    }
    @bench.on_postgres("bells_\{n}", async fn(url) { on(@app.postgres(url), n) }) catch {
      error => fail("on PostgreSQL: \{told_of(error)}")
    }
  }
}
