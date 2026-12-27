// A row that somebody names has to fit another that he names with it: his token is for the ride he is at. One that is
// not his and one that is for another ride are both answered as if there were none.

///|
priv struct Rider {
  known_as : @m.Field[Rider, String, @m.Fixed]
}

///|
let rider_pen : @m.Pen[Rider] = @m.pen(@m.name("Rider"), c => {
  known_as: c.col("known_as", short),
})

///|
let rider : @m.Entity[Rider] = rider_pen.entity()

///|
let riders : @m.Who[Rider] = @m.callers("rider", of=rider, live=_ => [])

///|
priv struct Ride {
  sign : @m.Field[Ride, String, @m.Fixed]
}

///|
let ride_pen : @m.Pen[Ride] = @m.pen(@m.name("Ride"), c => {
  sign: c.col("sign", short),
})

///|
let ride : @m.Entity[Ride] = ride_pen.entity()

///|
priv struct Token {
  ride : @m.Field[Token, @m.Id[Ride], @m.Link]
  whose : @m.Field[Token, @m.Id[Rider], @m.Link]
}

///|
let token_pen : @m.Pen[Token] = @m.pen(@m.name("Token"), c => {
  ride: c.refers("ride_id", ride.name),
  whose: c.refers("rider_id", rider.name),
})

///|
let token : @m.Entity[Token] = token_pen.entity()

///|
priv struct Gets_on {
  ride : @m.Field[Gets_on, @m.Id[Ride], @m.Told]
  token : @m.Field[Gets_on, @m.Id[Token], @m.Told]
}

///|
let gets_on : @m.Interaction[Gets_on, Unit, Rider] = @m.interaction(
  "GetsOn",
  who=riders,
  outcome=@m.done(),
  i => {
    let ride = i.arg_id("ride_id", ride.name, @m.anyones())
    let token = i.arg_id(
      "token_id",
      token.name,
      @m.mine((t, me) => t[token.f.whose].equals(me.id())).fits(ride, (t, r) => {
        t[token.f.ride].equals(r.id())
      }),
    )
    { ride, token, }
  },
)

///|
priv struct Takes_all {
  ride : @m.Field[Takes_all, @m.Id[Ride], @m.Told]
  tokens : @m.Field[Takes_all, Array[@m.Id[Token]], @m.Told]
}

///|
/// Several of anybody's, each of which has to fit.
let takes_all : @m.Interaction[Takes_all, Unit, @m.System] = @m.interaction(
  "TakesAll",
  who=@m.system,
  outcome=@m.done(),
  i => {
    let ride = i.arg_id("ride_id", ride.name, @m.anyones())
    let tokens = i.arg_ids(
      "token_ids",
      token.name,
      @m.anyones().fits(ride, (t, r) => t[token.f.ride].equals(r.id())),
    )
    { ride, tokens, }
  },
)

///|
async fn a_fair(store : @app.Store) -> Unit {
  let modules = [
    @m.module_("fair", [
      rider.part(),
      ride.part(),
      token.part(),
      gets_on.part(),
      takes_all.part(),
    ]),
  ]
  @debug.assert_eq(@app.check_all(modules), [])
  let t = @trial.Trial::open(modules, store~, starts_at=@m.at_ms(0L))
  let a_rider = async fn(known_as : String) {
    t.seed(rider, [@trial.holds(rider.f.known_as, known_as)])
  }
  let a_ride = async fn(sign : String) {
    t.seed(ride, [@trial.holds(ride.f.sign, sign)])
  }
  let (ann, bob) = (a_rider("ann"), a_rider("bob"))
  let (wheel, swing) = (a_ride("wheel"), a_ride("swing"))
  let a_token = async fn(on : @m.Id[Ride], of_ : @m.Id[Rider]) {
    t.seed(token, [
      @trial.holds(token.f.ride, on),
      @trial.holds(token.f.whose, of_),
    ])
  }
  let anns = a_token(wheel, ann)
  let anns_other = a_token(swing, ann)
  let bobs = a_token(wheel, bob)
  let ann_gets_on = async fn(on : @m.Id[Ride], with_ : @m.Id[Token]) {
    refused_as(() => {
      ignore(
        t
        .app()
        .dispatch(
          gets_on,
          by=t.door().signed_in(riders, ann, until=@m.at_ms(1000L)),
          [gets_on.f.ride.to(on), gets_on.f.token.to(with_)],
        ),
      )
    })
  }
  @debug.assert_eq(
    [
      ("hers, for this one", ann_gets_on(wheel, anns)),
      ("hers, for the other", ann_gets_on(wheel, anns_other)),
      ("hers, for that other", ann_gets_on(swing, anns_other)),
      ("another's, for this one", ann_gets_on(wheel, bobs)),
      ("another's, for the other", ann_gets_on(swing, bobs)),
    ],
    [
      ("hers, for this one", "done"),
      ("hers, for the other", "not_found"),
      ("hers, for that other", "done"),
      ("another's, for this one", "not_found"),
      ("another's, for the other", "not_found"),
    ],
  )
  let all_are_taken = async fn(on : @m.Id[Ride], them : Array[@m.Id[Token]]) {
    refused_as(() => {
      ignore(
        t
        .app()
        .dispatch(takes_all, by=t.door().system("the gate"), [
          takes_all.f.ride.to(on),
          takes_all.f.tokens.to(them),
        ]),
      )
    })
  }
  @debug.assert_eq(
    [
      all_are_taken(wheel, [anns, bobs]),
      all_are_taken(wheel, [anns, anns_other, bobs]),
      all_are_taken(swing, [anns_other]),
      all_are_taken(swing, [bobs]),
    ],
    ["done", "not_found", "done", "not_found"],
  )
  t.close()
}

///|
async test "a token fits the ride that is named with it" {
  a_fair(@app.sqlite(":memory:"))
}

///|
async test "a token fits the ride that is named with it, on PostgreSQL" {
  @bench.on_postgres("tokens", async fn(url) { a_fair(@app.postgres(url)) })
}
