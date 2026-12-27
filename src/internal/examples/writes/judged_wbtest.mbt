// What an application judges itself goes by the two values it is given and by nothing else. It may be asked for the same
// two more than once: beforehand, for what comes after hangs on it, and again when it is the turn of the rule. One that
// then says something else would have some of it done by the one answer and some by the other.

///|
priv struct Pan {
  n : @m.Field[Pan, Int64, @m.Mutable]
}

///|
priv struct Pebble {
  pan : @m.Field[Pebble, @m.Id[Pan], @m.Link]
  nr : @m.Field[Pebble, Int64, @m.Fixed]
}

///|
priv struct PutsTwo {
  pan : @m.Field[PutsTwo, @m.Id[Pan], @m.Told]
  pebbles : @m.Appends[PutsTwo, Pebble]
}

///|
let pan_pen : @m.Pen[Pan] = @m.pen(@m.name("Pan"), c => {
  n: c.mutable("n", @m.int),
})

///|
let pan : @m.Entity[Pan] = pan_pen.entity()

///|
let pebble_pen : @m.Pen[Pebble] = @m.pen(@m.name("Pebble"), c => {
  pan: c.refers("pan_id", pan.name),
  nr: c.col("nr", @m.int),
})

///|
let pebble : @m.Entity[Pebble] = pebble_pen.entity()

///|
let puts_two : @m.Interaction[PutsTwo, Unit, @m.System] = @m.interaction(
  "PutsTwo",
  who=@m.system,
  outcome=@m.done(),
  i => {
    pan: i.arg_id("pan_id", pan.name, @m.anyones()),
    pebbles: i.appends(pebble),
  },
  decide=(_, args, i) => {
    [1L, 2L].map(nr => {
      pebble_pen.row(i.pebbles, [
        pebble.f.pan.to(args[i.pan]),
        pebble.f.nr.to(nr),
      ])
    })
  },
)

///|
/// Each pebble is counted by its pan as long as the application says that there is room.
fn pans(room : (Int64, Int64) -> Bool) -> @m.Module {
  let gone = @m.refusal("no_such_pan")
  @m.module_("pans", [pan.part(), pebble.part(), puts_two.part()], wires=w => {
    w.on(pebble.born(), [
      @m.at(pan, e => @m.by_id(e.at(pebble.f.pan), missing=@m.refuse(gone)), (
        x,
        e,
      ) => {
        pan_pen.in_turn(
          by=[e.at(pebble.f.nr).first_least()],
          @m.when_judged(
            "room",
            pan.f.n,
            pebble.f.nr,
            room,
            pan_pen.apply(x.set(pan.f.n, x[pan.f.n] + @m.lit(1L))),
          ).otherwise(@m.skip()),
        )
      }),
    ])
  })
}

///|
/// How the dispatch ends, how many its pan has counted after it, and how many pebbles there are.
async fn two_put(
  store : @app.Store,
  room : (Int64, Int64) -> Bool,
) -> (String, Int64, Int32) {
  let t = @trial.Trial::open([pans(room)], store~, starts_at=start)
  let on = t.seed(pan, [@trial.holds(pan.f.n, 0L)])
  let end = try {
    ignore(
      t
      .app()
      .dispatch(puts_two, by=t.door().system("the hand"), [
        puts_two.f.pan.to(on),
      ]),
    )
    "done"
  } catch {
    error => @debug.to_string(error)
  }
  let out = (end, t.rows(pan)[0][pan.f.n], t.rows(pebble).length())
  t.close()
  out
}

///|
async fn is_done(store : @app.Store) -> Unit {
  let (end, n, there) = two_put(store, (n, _) => n < 1L)
  @debug.assert_eq((end, n, there), ("done", 1L, 2))
}

///|
/// It says yes when it is given two values for the first time, and no when it is given them again.
async fn is_broken_off(store : @app.Store) -> Unit {
  let been : Map[(Int64, Int64), Unit] = Map([])
  let (end, n, there) = two_put(store, (n, nr) => {
    let first = !been.contains((n, nr))
    been[(n, nr)] = ()
    first
  })
  assert_true(
    end.contains("one thing and then another of the same two values"),
    msg=end,
  )
  @debug.assert_eq((n, there), (0L, 0))
}

///|
async test "a judgement that says one thing and then another breaks off the whole dispatch" {
  is_done(@app.sqlite(":memory:"))
  is_broken_off(@app.sqlite(":memory:"))
  @bench.on_postgres("judged", async fn(url) { is_done(@app.postgres(url)) })
  @bench.on_postgres("judged_twice", async fn(url) {
    is_broken_off(@app.postgres(url))
  })
}
