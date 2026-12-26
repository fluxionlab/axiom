// Rules that are given to an interaction where the module is put together, and not where it is declared.

///|
struct Bell {
  rung : @m.Field[Bell, Int64, @m.Kept]
}

///|
let bell_pen : @m.Pen[Bell] = @m.pen(@m.name("Bell"), c => {
  rung: c.kept("rung", @m.int, starts=0L),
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
let ring : @m.Interaction[Ring, Unit, @m.System] = ringing("times", _ => [])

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
let bells : @m.Module = @m.module_("bells", [bell.part(), ring.part()], wires=w => {
  w.when_asked(ring, (i, _) => [rings(i)])
})

///|
async test "an interaction is known by what it says itself, whatever rules it was given" {
  let on = async fn(store : @app.Store) {
    let t = @trial.Trial::open([bells], store~, starts_at=start)
    let system = t.door().system("the clock")
    let one = t.seed(bell, [@trial.holds(bell.f.rung, 0L)])
    let rung = async fn() { t.row(bell, one).map(b => b[bell.f.rung]) }
    let ring_it = (as_ : @m.Interaction[Ring, Unit, @m.System], times : Int64) => {
      code(async fn() {
        let args = [as_.f.bell.to(one), as_.f.times.to(times)]
        ignore(t.app().dispatch(as_, by=system, args))
      })
    }
    assert_eq(ring_it(ring, 3L), "done")
    assert_eq(rung(), Some(3L))
    let in_one = code(async fn() {
      t
      .app()
      .transaction(by=system, within=@m.minutes(1), async fn(tx) {
        ignore(tx.dispatch(ring, [ring.f.bell.to(one), ring.f.times.to(4L)]))
      })
    })
    assert_eq(in_one, "done")
    assert_eq(rung(), Some(4L))
    // Declared once more to the letter it is the same; one that says anything else is not, and neither is
    // one with a rule of its own that nobody has looked at.
    assert_eq(ring_it(ringing("times", _ => []), 5L), "done")
    assert_eq(rung(), Some(5L))
    let unknown = "broken: Ring is not among the interactions the application was opened with"
    assert_eq(ring_it(ringing("often", _ => []), 6L), unknown)
    assert_eq(ring_it(ringing("times", i => [silences(i)]), 6L), unknown)
    assert_eq(ring_it(ringing("times", i => [rings(i), rings(i)]), 6L), unknown)
    assert_eq(rung(), Some(5L))
    t.close()
  }
  on(@app.sqlite(":memory:")) catch {
    error => fail("on SQLite: \{told_of(error)}")
  }
  @bench.on_postgres("bells", async fn(url) { on(@app.postgres(url)) }) catch {
    error => fail("on PostgreSQL: \{told_of(error)}")
  }
}
