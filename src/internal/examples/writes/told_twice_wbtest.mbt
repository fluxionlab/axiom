// What another system tells of somebody: told once more after it was done, and refused and then left over
// when he is erased.

///|
enum Presence {
  Here
  Left
}

///|
impl @m.Choice for Presence with fn text(self) {
  match self {
    Here => "here"
    Left => "left"
  }
}

///|
impl @m.State for Presence with fn next(self) {
  match self {
    Here => [Left]
    Left => []
  }
}

///|
struct Guest {
  name : @m.Field[Guest, @m.Personal[String?], @m.Mutable]
  presence : @m.Field[Guest, Presence, @m.Staged]
}

///|
let guest__pen : @m.Pen[Guest] = @m.pen(@m.name("Guest"), c => {
  name: c.held_by_itself(
    c.mutable("name", @m.personal(@m.opt(@m.text(least=1, most=50)))),
  ),
  presence: c.erases(c.state("presence", all=[Here, Left], born=[Here]), on=[
    Left,
  ]),
})

///|
let guest_ : @m.Entity[Guest] = guest__pen.entity()

///|
let has_left : @m.Refusal = @m.refusal("has_left")

///|
let too_early : @m.Refusal = @m.refusal("too_early")

///|
struct Named {
  digests : @m.Digests[Named]
  letter : @m.Field[Named, Int64, @m.Told]
  guest_id : @m.Field[Named, @m.Id[Guest], @m.Told]
  name : @m.Field[Named, @m.Personal[String?], @m.Told]
  early : @m.Field[Named, Bool, @m.Told]
}

///|
let named_ : @m.Interaction[Named, Unit, @m.System] = @m.interaction(
  "Named",
  who=@m.system,
  outcome=@m.done(),
  i => {
    let guest_id = i.arg_id("guest_id", guest_.name, @m.anyones())
    let name = i.arg("name", @m.personal(@m.opt(@m.text(least=1, most=50))))
    {
      digests: i.digests(@m.digest_key("told")),
      letter: i.arg("letter", @m.int),
      guest_id,
      name: i.held_by(name, guest_id),
      early: i.arg("early", @m.bool),
    }
  },
  once=@m.reported(i => [i.letter.col()]),
)

///|
fn named__rules(
  i : Named,
  _ : @m.Me[Named, @m.System],
) -> Array[@m.Step[Named]] {
  [
    @m.at(guest_, e => @m.by_id(e[i.guest_id], missing=@m.refuse(has_left)), (
      g,
      e,
    ) => {
      @m.when(e[i.early], @m.refuse(too_early)).otherwise(
        guest__pen.apply(g.set(guest_.f.name, e[i.name])),
      )
    }),
  ]
}

///|
struct GoAway {
  guest_id : @m.Field[GoAway, @m.Id[Guest], @m.Told]
}

///|
let go_away : @m.Interaction[GoAway, Unit, @m.System] = @m.interaction(
  "GoAway",
  who=@m.system,
  outcome=@m.done(),
  i => { guest_id: i.arg_id("guest_id", guest_.name, @m.anyones()), },
)

///|
fn go_away_rules(
  i : GoAway,
  _ : @m.Me[GoAway, @m.System],
) -> Array[@m.Step[GoAway]] {
  [
    @m.at(guest_, e => @m.by_id(e[i.guest_id], missing=@m.refuse(has_left)), (
      g,
      _,
    ) => {
      @m.always(
        guest__pen.apply(
          g.moves(guest_.f.presence, from=[Here], to=Left, or_refuse=has_left),
        ),
      )
    }),
  ]
}

///|
let told_twice : Array[@m.Module] = [
  @m.module_(
    "guests",
    [
      guest_.part(),
      named_.part(),
      go_away.part(),
      @m.unfinished_goes_to(@m.system).part(),
    ],
    wires=w => {
      w.when_asked(go_away, go_away_rules)
      w.when_asked(named_, named__rules)
    },
  ),
]

///|
async fn on_both(
  name : String,
  run : async (@trial.Trial, @m.By[@m.System], @m.Id[Guest]) -> Unit,
) -> Unit {
  let on = async fn(store : @app.Store) {
    let trial = @trial.Trial::open(told_twice, store~, starts_at=start)
    let system = trial.door().system("the desk")
    let one = trial.seed(guest_, [
      @trial.holds(guest_.f.name, @m.Personal::of(Some("ANN"))),
      @trial.holds(guest_.f.presence, Here),
    ])
    run(trial, system, one)
    trial.close()
  }
  on(@app.sqlite(":memory:"))
  @bench.on_postgres(name, async fn(url) { on(@app.postgres(url)) })
}

///|
async test "told once more after it was done, it is known again, whoever was erased meanwhile" {
  on_both("told", async fn(trial, system, one) {
    let tell = async fn() {
      trial
      .app()
      .dispatch(named_, by=system, [
        named_.f.letter.to(1L),
        named_.f.guest_id.to(one),
        named_.f.name.to(@m.Personal::of(Some("BEA"))),
        named_.f.early.to(false),
      ]).replayed catch {
        error => fail(told_of(error))
      }
    }
    assert_false(tell())
    assert_true(tell())
    ignore(
      trial.app().dispatch(go_away, by=system, [go_away.f.guest_id.to(one)]),
    )
    assert_true(tell())
  })
}

///|
async test "refused and left over, it says which personal data in it is of nobody known, until it is closed" {
  on_both("left", async fn(trial, system, one) {
    let tell = async fn(letter : Int64, of : @m.Id[Guest], name : String) {
      try {
        ignore(
          trial
          .app()
          .dispatch(named_, by=system, [
            named_.f.letter.to(letter),
            named_.f.guest_id.to(of),
            named_.f.name.to(@m.Personal::of(Some(name))),
            named_.f.early.to(true),
          ]),
        )
        "done"
      } catch {
        @m.Refused(code~, ..) => code
        error => raise error
      }
    }
    let kept = async fn(name : String) {
      trial.under().env.driver
      .query(
        "SELECT 1 FROM \{@names.kernel_table(Personal)} WHERE \"value\" LIKE '%\{name}%'",
        [],
      )
      .length()
    }
    let left = async fn() {
      let left = trial
        .app()
        .unfinished(by=system)
        .map(one => (one.why, one.personal))
      left.sort()
      left
    }
    assert_eq(tell(1L, one, "BEA"), "too_early")
    assert_eq(tell(2L, @m.Id::parse("nobody"), "CARL"), "has_left")
    assert_eq(left(), [("has_left", ["name"]), ("too_early", [])])
    assert_eq((kept("BEA"), kept("CARL")), (1, 1))
    ignore(
      trial.app().dispatch(go_away, by=system, [go_away.f.guest_id.to(one)]),
    )
    // What is of somebody goes with him, and what is of nobody known does not.
    assert_eq(left(), [("has_left", ["name"]), ("too_early", [])])
    assert_eq((kept("BEA"), kept("CARL")), (0, 1))
    for one in trial.app().unfinished(by=system) {
      trial.app().close_leftover(by=system, one, why="he has left")
    }
    assert_eq(left(), [])
    assert_eq(kept("CARL"), 0)
  })
}
