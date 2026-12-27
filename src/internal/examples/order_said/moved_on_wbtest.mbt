// The moment at which a request came in, and the same moved on.

///|
priv struct Berth {
  at : @m.Field[Berth, @m.Time, @m.Fixed]
  n : @m.Field[Berth, Int64, @m.Mutable]
}

///|
let berth_pen : @m.Pen[Berth] = @m.pen(
  @m.name("Berth"),
  c => { at: c.col("at", @m.time), n: c.mutable("n", @m.int), },
  keys=c => [@m.key([c.at.col()], or_refuse=no_kiosk)],
)

///|
let berth : @m.Entity[Berth] = berth_pen.entity()

///|
priv struct Calls_at {
  at : @m.Field[Calls_at, @m.Time, @m.Told]
}

///|
let calls_at : @m.Interaction[Calls_at, Unit, @m.System] = @m.interaction(
  "CallsAt",
  who=@m.system,
  outcome=@m.done(),
  i => { at: i.arg("at", @m.time), },
)

///|
/// Two rules of one request, each of which makes sure of the berth of its own moment.
fn by_moments(
  one : (@m.Event[Berth, Calls_at]) -> @m.Expr[Berth, Calls_at, @m.Time],
  other : (@m.Event[Berth, Calls_at]) -> @m.Expr[Berth, Calls_at, @m.Time],
) -> String raise {
  let f = berth.f
  let sure = (
    at : (@m.Event[Berth, Calls_at]) -> @m.Expr[Berth, Calls_at, @m.Time],
    n : Int64,
  ) => {
    @m.at(
      berth,
      (e : @m.Event[Berth, Calls_at]) => {
        berth_pen.or_born([f.at.matches(at(e))], [f.n.from(@m.lit(n))])
      },
      (_, _) => @m.always(@m.skip(why="there is one")),
    )
  }
  let m = @m.module_("berths", [berth.part(), calls_at.part()], wires=w => {
    w.when_asked(calls_at, (_, _) => [sure(one, 1L), sure(other, 2L)])
  })
  let all = Rules::of(@check.program([m.plan(@kernel.Cap::mint())]))
  guard all.iter().find_first(r => r.root().contains("CallsAt")) is Some(rules) &&
    rules.layers() is [[i, j], ..] else {
    fail("no two rules of the request")
  }
  tells(rules.pair(i, j))
}

///|
/// A moment later than any other stays what it is, however much is added to it. The clock never shows that one; of
/// a moment that somebody has told nothing says that it is not.
test "the moment a request came in is another than the same moved on" {
  let now = (e : @m.Event[Berth, Calls_at]) => e.received()
  let on = (n : Int64) => {
    (e : @m.Event[Berth, Calls_at]) => e.received().plus(@m.lit(@m.days(n)))
  }
  let told = (e : @m.Event[Berth, Calls_at]) => e[calls_at.f.at]
  let told_on = (e : @m.Event[Berth, Calls_at]) => {
    e[calls_at.f.at].plus(@m.lit(@m.days(1L)))
  }
  inspect(
    [
      by_moments(now, on(1L)),
      by_moments(on(1L), now),
      by_moments(on(1L), on(2L)),
      // It may be that one.
      by_moments(now, now),
      by_moments(now, on(0L)),
      by_moments(on(1L), on(1L)),
      by_moments(told, told_on),
      by_moments(now, told),
      by_moments(on(1L), told),
    ].join("\n"),
    content=(
      #|say which is first: which Berth there are
      #|say which is first: which Berth there are
      #|say which is first: which Berth there are
      #|say which is first: which Berth there are
      #|say which is first: which Berth there are
      #|say which is first: which Berth there are
      #|say which is first: which Berth there are
      #|say which is first: which Berth there are
      #|say which is first: which Berth there are
    ),
  )
}
