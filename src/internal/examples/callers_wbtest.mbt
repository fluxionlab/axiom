// Ported from the examples of the frozen read side: where a policy or a query used a kind of caller, an
// interaction does. Each was first run on the frozen kernel in that shape; what it said there was changed
// by a table, not written anew.

///|
let nope : @m.Refusal = @m.refusal("nope")

///|
let r10_vip : @m.Who[User] = person.only(
  "vips",
  me => me[user.f.name].equals(@m.lit("nobody")),
  or_refuse=@m.refusal("vip_only"),
)

///|
let r10_vip_mate : @m.Who[Membership] = @m.acting(
  "vip_mate",
  of=membership,
  through=membership.f.user,
  as_=r10_vip,
  live=me => [(me[membership.f.life].among([On]), nope)],
)

///|
let r10_actdo : @m.Interaction[Unit, Unit, Membership] = @m.interaction(
  "Do",
  who=r10_vip_mate,
  _ => (),
  outcome=@m.done(),
)

///|
let r32_loose_who : @m.Who[User] = @m.callers("loose", of=user, live=me => {
  [(me[user.f.standing].among([Active, Suspended]), nope)]
})

///|
let r32_actdo : @m.Interaction[Unit, Unit, User] = @m.interaction(
  "Do",
  who=r32_loose_who,
  _ => (),
  outcome=@m.done(),
)

///|
let s04_w_ : @m.Who[User] = @m.callers("w", of=user, live=_ => {
  [(@m.lit(true), nope)]
})

///|
let s04_actdo : @m.Interaction[Unit, Unit, User] = @m.interaction(
  "Do",
  who=s04_w_,
  _ => (),
  outcome=@m.done(),
)

///|
let r48_lvl : @m.Claim[Int64] = @m.claim("level", @m.int)

///|
let r48_lvl2 : @m.Claim[String] = @m.claim("level", @m.text(least=0, most=200))

///|
let r48_actdo : @m.Interaction[Unit, Unit, User] = @m.interaction(
  "Do",
  who=person,
  _ => (),
  outcome=@m.done(),
)

///|
struct R05Seat {
  row : @m.Field[R05Seat, @m.Id[Membership], @m.Link]
  label : @m.Field[R05Seat, String, @m.Fixed]
}

///|
let r05_seat_pen : @m.Pen[R05Seat] = @m.pen(@m.name("Seat"), c => {
  row: c.refers("member_id", membership.name),
  label: c.col(
    "label",
    @m.not_personal(
      @m.text(least=0, most=200),
      why="a label for everybody to see",
    ),
  ),
})

///|
let r05_seat : @m.Entity[R05Seat] = r05_seat_pen.entity()

///|
let r05_seated : @m.Who[R05Seat] = @m.acting(
  "seated",
  of=r05_seat,
  through=r05_seat.f.row,
  as_=teammate,
  live=me => [(me[r05_seat.f.label].equals(@m.lit("")).negate(), nope)],
)

///|
let r05_actdo : @m.Interaction[Unit, Unit, R05Seat] = @m.interaction(
  "Do",
  who=r05_seated,
  _ => (),
  outcome=@m.done(),
)

///|
struct R06Robot {
  name : @m.Field[R06Robot, String, @m.Fixed]
}

///|
let r06_robot_pen : @m.Pen[R06Robot] = @m.pen(@m.name("Robot"), c => {
  name: c.col(
    "name",
    @m.not_personal(
      @m.text(least=0, most=200),
      why="the name they chose to show, kept to sign what they wrote",
    ),
  ),
})

///|
let r06_robot : @m.Entity[R06Robot] = r06_robot_pen.entity()

///|
let r06_person2 : @m.Who[R06Robot] = @m.callers("person", of=r06_robot, live=_ => {
  [(@m.lit(true), nope)]
})

///|
let r06_actdo : @m.Interaction[Unit, Unit, R06Robot] = @m.interaction(
  "Do",
  who=r06_person2,
  _ => (),
  outcome=@m.done(),
)

///|
struct R58Seat {
  row : @m.Field[R58Seat, @m.Id[Membership], @m.Link]
}

///|
let r58_seat_pen : @m.Pen[R58Seat] = @m.pen(@m.name("Seat"), c => {
  row: c.refers("member_id", membership.name),
})

///|
let r58_seat : @m.Entity[R58Seat] = r58_seat_pen.entity()

///|
let r58_seated : @m.Who[R58Seat] = @m.acting(
  "seated",
  of=r58_seat,
  through=r58_seat.f.row,
  as_=teammate,
  live=me => [(me[r58_seat.f.row.then(membership.f.life)].among([On]), nope)],
)

///|
let r58_actdo : @m.Interaction[Unit, Unit, R58Seat] = @m.interaction(
  "Do",
  who=r58_seated,
  _ => (),
  outcome=@m.done(),
)

///|
struct U01K {
  by : @m.Field[U01K, @m.Id[User], @m.Stamped]
  n : @m.Field[U01K, Int64, @m.Fixed]
}

///|
let u01_k__pen : @m.Pen[U01K] = @m.pen(@m.name("K"), c => {
  by: c.caller("by", user.name),
  n: c.col("n", @m.int),
})

///|
let u01_k_ : @m.Entity[U01K] = u01_k__pen.entity()

///|
struct U01A {
  rows : @m.Appends[U01A, U01K]
}

///|
let u01_actdo : @m.Interaction[U01A, Unit, @m.System] = @m.interaction(
  "Do",
  who=@m.system,
  i => { rows: i.appends(u01_k_), },
  outcome=@m.done(),
  decide=(_, _, _) => [],
)

///|
struct A01Seat {
  row : @m.Field[A01Seat, @m.Id[Membership], @m.Link]
}

///|
let a01_seat_pen : @m.Pen[A01Seat] = @m.pen(@m.name("Seat"), c => {
  row: c.refers("member_id", membership.name),
})

///|
let a01_seat : @m.Entity[A01Seat] = a01_seat_pen.entity()

///|
let a01_seated : @m.Who[A01Seat] = @m.acting(
  "seated",
  of=a01_seat,
  through=a01_seat.f.row,
  as_=teammate.only("leads", me => me[membership.f.lead], or_refuse=nope),
  live=_ => [],
)

///|
let a01_actdo : @m.Interaction[Unit, Unit, A01Seat] = @m.interaction(
  "Do",
  who=a01_seated,
  _ => (),
  outcome=@m.done(),
)

///|
struct A04Seat {
  row : @m.Field[A04Seat, @m.Id[User], @m.Link]
}

///|
let a04_seat_pen : @m.Pen[A04Seat] = @m.pen(@m.name("Seat"), c => {
  row: c.refers("member_id", user.name),
})

///|
let a04_seat : @m.Entity[A04Seat] = a04_seat_pen.entity()

///|
let a04_seated : @m.Who[A04Seat] = @m.acting(
  "seated",
  of=a04_seat,
  through=a04_seat.f.row,
  as_=person.even_if_not_live([suspended], why="a try"),
  live=_ => [],
)

///|
let a04_actdo : @m.Interaction[Unit, Unit, A04Seat] = @m.interaction(
  "Do",
  who=a04_seated,
  _ => (),
  outcome=@m.done(),
)

///|
let q13_two : @m.Claim[Bool] = @m.claim("two", @m.bool)

///|
let q13_actdo : @m.Interaction[Unit, Unit, User] = @m.interaction(
  "Do",
  who=person.only(
    "passed",
    me => me.claim(q13_two).known(x => x, if_none=true),
    or_refuse=nope,
  ),
  _ => (),
  outcome=@m.done(),
)

///|
let q13x_two : @m.Claim[Bool] = @m.claim("two", @m.bool)

///|
let q13x_actdo : @m.Interaction[Unit, Unit, User] = @m.interaction(
  "Do",
  who=person.only(
    "passed",
    me => me.claim(q13x_two).known(x => x, if_none=false),
    or_refuse=nope,
  ),
  _ => (),
  outcome=@m.done(),
)

///|
struct Q55Acct {
  code : @m.Field[Q55Acct, Int64, @m.Fixed]
  st : @m.Field[Q55Acct, Standing, @m.Staged]
}

///|
let q55_acct_pen : @m.Pen[Q55Acct] = @m.pen(@m.name("Acct"), c => {
  code: c.col("code", @m.int),
  st: c.state("st", all=[Standing::Active, Suspended], born=[Standing::Active]),
})

///|
let q55_acct : @m.Entity[Q55Acct] = q55_acct_pen.entity()

///|
let q55_peep : @m.Who[Q55Acct] = @m.callers("peep", of=q55_acct)

///|
let q55_actdo : @m.Interaction[Unit, Unit, Q55Acct] = @m.interaction(
  "Do",
  who=q55_peep,
  _ => (),
  outcome=@m.done(),
)

///|
struct Q55bAcct {
  code : @m.Field[Q55bAcct, Int64, @m.Fixed]
  st : @m.Field[Q55bAcct, Standing, @m.Staged]
}

///|
let q55b_acct_pen : @m.Pen[Q55bAcct] = @m.pen(@m.name("Acct"), c => {
  code: c.col("code", @m.int),
  st: c.state("st", all=[Standing::Active, Suspended], born=[Standing::Active]),
})

///|
let q55b_acct : @m.Entity[Q55bAcct] = q55b_acct_pen.entity()

///|
let q55b_peep : @m.Who[Q55bAcct] = @m.callers(
  "peep",
  of=q55b_acct,
  never_stops="",
)

///|
let q55b_actdo : @m.Interaction[Unit, Unit, Q55bAcct] = @m.interaction(
  "Do",
  who=q55b_peep,
  _ => (),
  outcome=@m.done(),
)

///|
struct Q55cAcct {
  code : @m.Field[Q55cAcct, Int64, @m.Fixed]
  st : @m.Field[Q55cAcct, Standing, @m.Staged]
}

///|
let q55c_acct_pen : @m.Pen[Q55cAcct] = @m.pen(@m.name("Acct"), c => {
  code: c.col("code", @m.int),
  st: c.state("st", all=[Standing::Active, Suspended], born=[Standing::Active]),
})

///|
let q55c_acct : @m.Entity[Q55cAcct] = q55c_acct_pen.entity()

///|
let q55c_peep : @m.Who[Q55cAcct] = @m.callers(
  "peep",
  of=q55c_acct,
  live=me => [(me[q55c_acct.f.st].among([Standing::Active]), nope)],
  never_stops="always",
)

///|
let q55c_actdo : @m.Interaction[Unit, Unit, Q55cAcct] = @m.interaction(
  "Do",
  who=q55c_peep,
  _ => (),
  outcome=@m.done(),
)

///|
struct Q55dAcct {
  code : @m.Field[Q55dAcct, Int64, @m.Fixed]
}

///|
let q55d_acct_pen : @m.Pen[Q55dAcct] = @m.pen(@m.name("Acct"), c => {
  code: c.col("code", @m.int),
})

///|
let q55d_acct : @m.Entity[Q55dAcct] = q55d_acct_pen.entity()

///|
let q55d_peep : @m.Who[Q55dAcct] = @m.callers("peep", of=q55d_acct, live=_ => {
  [(@m.lit(true), nope)]
})

///|
let q55d_actdo : @m.Interaction[Unit, Unit, Q55dAcct] = @m.interaction(
  "Do",
  who=q55d_peep,
  _ => (),
  outcome=@m.done(),
)

///|
struct Q55xAcct {
  code : @m.Field[Q55xAcct, Int64, @m.Fixed]
}

///|
let q55x_acct_pen : @m.Pen[Q55xAcct] = @m.pen(@m.name("Acct"), c => {
  code: c.col("code", @m.int),
})

///|
let q55x_acct : @m.Entity[Q55xAcct] = q55x_acct_pen.entity()

///|
let q55x_peep : @m.Who[Q55xAcct] = @m.callers("peep", of=q55x_acct)

///|
let q55x_actdo : @m.Interaction[Unit, Unit, Q55xAcct] = @m.interaction(
  "Do",
  who=q55x_peep,
  _ => (),
  outcome=@m.done(),
)

///|
struct Q55yAcct {
  code : @m.Field[Q55yAcct, Int64, @m.Fixed]
  st : @m.Field[Q55yAcct, Standing, @m.Staged]
}

///|
let q55y_acct_pen : @m.Pen[Q55yAcct] = @m.pen(@m.name("Acct"), c => {
  code: c.col("code", @m.int),
  st: c.state("st", all=[Standing::Active, Suspended], born=[Standing::Active]),
})

///|
let q55y_acct : @m.Entity[Q55yAcct] = q55y_acct_pen.entity()

///|
let q55y_peep : @m.Who[Q55yAcct] = @m.callers(
  "peep",
  of=q55y_acct,
  never_stops="a machine, whose row is replaced as a whole when it is stopped",
)

///|
let q55y_actdo : @m.Interaction[Unit, Unit, Q55yAcct] = @m.interaction(
  "Do",
  who=q55y_peep,
  _ => (),
  outcome=@m.done(),
)

///|
struct Q56Cust {
  nick : @m.Field[Q56Cust, @m.Personal[String], @m.Mutable]
  tel : @m.Field[Q56Cust, @m.Personal[String], @m.Mutable]
  body : @m.Field[Q56Cust, String, @m.Mutable]
  life : @m.Field[Q56Cust, Life, @m.Staged]
}

///|
let q56_cust_pen : @m.Pen[Q56Cust] = @m.pen(@m.name("Cust"), c => {
  nick: c.held_by_itself(
    c.mutable("nick", @m.personal(@m.text(least=0, most=200))),
  ),
  tel: c.held_by_itself(
    c.mutable("tel", @m.on_record(@m.text(least=0, most=200))),
  ),
  body: c.mutable(
    "body",
    @m.not_personal(
      @m.text(least=0, most=200),
      why="what the shop says of itself",
    ),
  ),
  life: c.erases(c.state("life", all=[Life::On, Off], born=[Life::On]), on=[
    Life::Off,
  ]),
})

///|
let q56_cust : @m.Entity[Q56Cust] = q56_cust_pen.entity()

///|
let q56_peep : @m.Who[Q56Cust] = @m.callers("peep", of=q56_cust, live=me => {
  [(me[q56_cust.f.body].contains(@m.lit("t")), nope)]
})

///|
let q56_actdo : @m.Interaction[Unit, Unit, @m.Anyone] = @m.interaction(
  "Do",
  who=@m.anyone,
  _ => (),
  outcome=@m.done(),
)

///|
let q56_actdo1 : @m.Interaction[Unit, Unit, Q56Cust] = @m.interaction(
  "Do1",
  who=q56_peep,
  _ => (),
  outcome=@m.done(),
)

///|
struct Q56bCust {
  nick : @m.Field[Q56bCust, @m.Personal[String], @m.Mutable]
  tel : @m.Field[Q56bCust, @m.Personal[String], @m.Mutable]
  body : @m.Field[Q56bCust, String, @m.Mutable]
  life : @m.Field[Q56bCust, Life, @m.Staged]
}

///|
let q56b_cust_pen : @m.Pen[Q56bCust] = @m.pen(@m.name("Cust"), c => {
  nick: c.held_by_itself(
    c.mutable("nick", @m.personal(@m.text(least=0, most=200))),
  ),
  tel: c.held_by_itself(
    c.mutable("tel", @m.on_record(@m.text(least=0, most=200))),
  ),
  body: c.mutable(
    "body",
    @m.not_personal(
      @m.text(least=0, most=200),
      why="what the shop says of itself",
    ),
  ),
  life: c.erases(c.state("life", all=[Life::On, Off], born=[Life::On]), on=[
    Life::Off,
  ]),
})

///|
let q56b_cust : @m.Entity[Q56bCust] = q56b_cust_pen.entity()

///|
let q56b_peep : @m.Who[Q56bCust] = @m.callers(
  "peep",
  of=q56b_cust,
  never_stops="always",
)

///|
let q56b_actdo : @m.Interaction[Unit, Unit, @m.Anyone] = @m.interaction(
  "Do",
  who=@m.anyone,
  _ => (),
  outcome=@m.done(),
)

///|
let q56b_actdo1 : @m.Interaction[Unit, Unit, Q56bCust] = @m.interaction(
  "Do1",
  who=q56b_peep,
  _ => (),
  outcome=@m.done(),
)

///|
struct Q56xCust {
  nick : @m.Field[Q56xCust, @m.Personal[String], @m.Mutable]
  tel : @m.Field[Q56xCust, @m.Personal[String], @m.Mutable]
  body : @m.Field[Q56xCust, String, @m.Mutable]
  life : @m.Field[Q56xCust, Life, @m.Staged]
}

///|
let q56x_cust_pen : @m.Pen[Q56xCust] = @m.pen(@m.name("Cust"), c => {
  nick: c.held_by_itself(
    c.mutable("nick", @m.personal(@m.text(least=0, most=200))),
  ),
  tel: c.held_by_itself(
    c.mutable("tel", @m.on_record(@m.text(least=0, most=200))),
  ),
  body: c.mutable(
    "body",
    @m.not_personal(
      @m.text(least=0, most=200),
      why="what the shop says of itself",
    ),
  ),
  life: c.erases(c.state("life", all=[Life::On, Off], born=[Life::On]), on=[
    Life::Off,
  ]),
})

///|
let q56x_cust : @m.Entity[Q56xCust] = q56x_cust_pen.entity()

///|
let q56x_peep : @m.Who[Q56xCust] = @m.callers("peep", of=q56x_cust, live=me => {
  [(me[q56x_cust.f.life].among([Life::On]), nope)]
})

///|
let q56x_actdo : @m.Interaction[Unit, Unit, @m.Anyone] = @m.interaction(
  "Do",
  who=@m.anyone,
  _ => (),
  outcome=@m.done(),
)

///|
let q56x_actdo1 : @m.Interaction[Unit, Unit, Q56xCust] = @m.interaction(
  "Do1",
  who=q56x_peep,
  _ => (),
  outcome=@m.done(),
)

///|
let q59_mail : @m.Claim[String] = @m.claim("mail", @m.text(least=0, most=200))

///|
let q59_actdo : @m.Interaction[Unit, Unit, User] = @m.interaction(
  "Do",
  who=person.only(
    "has_mail",
    me => me.claim(q59_mail).is_none().negate(),
    or_refuse=nope,
  ),
  _ => (),
  outcome=@m.done(),
)

///|
let q59x_mail : @m.Claim[@m.Personal[String]] = @m.claim(
  "mail",
  @m.personal(@m.text(least=0, most=200)),
)

///|
let q59x_actdo : @m.Interaction[Unit, Unit, User] = @m.interaction(
  "Do",
  who=person.only(
    "has_mail",
    me => me.claim(q59x_mail).is_none().negate(),
    or_refuse=nope,
  ),
  _ => (),
  outcome=@m.done(),
)

///|
let q59y_mail : @m.Claim[String] = @m.claim(
  "mail",
  @m.not_personal(
    @m.text(least=0, most=200),
    why="the system makes it at random",
  ),
)

///|
let q59y_actdo : @m.Interaction[Unit, Unit, User] = @m.interaction(
  "Do",
  who=person.only(
    "has_mail",
    me => me.claim(q59y_mail).is_none().negate(),
    or_refuse=nope,
  ),
  _ => (),
  outcome=@m.done(),
)

///|
struct Q66Crew {
  user : @m.Field[Q66Crew, @m.Id[User], @m.Link]
  n : @m.Field[Q66Crew, Int64, @m.Fixed]
  life : @m.Field[Q66Crew, Life, @m.Staged]
}

///|
let q66_crew_pen : @m.Pen[Q66Crew] = @m.pen(@m.name("Crew"), c => {
  user: c.refers("user_id", user.name),
  n: c.col("n", @m.int),
  life: c.state("life", all=[Life::On, Off], born=[Life::On]),
})

///|
let q66_crew : @m.Entity[Q66Crew] = q66_crew_pen.entity()

///|
let q66_mate : @m.Who[Q66Crew] = @m.acting(
  "mate",
  of=q66_crew,
  through=q66_crew.f.user,
  as_=person,
  live=_ => [],
)

///|
let q66_actdo : @m.Interaction[Unit, Unit, Q66Crew] = @m.interaction(
  "Do",
  who=q66_mate,
  _ => (),
  outcome=@m.done(),
)

///|
struct Q66xCrew {
  user : @m.Field[Q66xCrew, @m.Id[User], @m.Link]
  n : @m.Field[Q66xCrew, Int64, @m.Fixed]
  life : @m.Field[Q66xCrew, Life, @m.Staged]
}

///|
let q66x_crew_pen : @m.Pen[Q66xCrew] = @m.pen(@m.name("Crew"), c => {
  user: c.refers("user_id", user.name),
  n: c.col("n", @m.int),
  life: c.state("life", all=[Life::On, Off], born=[Life::On]),
})

///|
let q66x_crew : @m.Entity[Q66xCrew] = q66x_crew_pen.entity()

///|
let q66x_mate : @m.Who[Q66xCrew] = @m.acting(
  "mate",
  of=q66x_crew,
  through=q66x_crew.f.user,
  as_=person,
  live=me => [(me[q66x_crew.f.life].among([Life::On]), nope)],
)

///|
let q66x_actdo : @m.Interaction[Unit, Unit, Q66xCrew] = @m.interaction(
  "Do",
  who=q66x_mate,
  _ => (),
  outcome=@m.done(),
)

///|
let q68_paused_ : @m.Refusal = @m.refusal("paused")

///|
let q68_gone_ : @m.Refusal = @m.refusal("gone")

///|
struct Q68Acct {
  code : @m.Field[Q68Acct, Int64, @m.Fixed]
  st : @m.Field[Q68Acct, SlotState, @m.Staged]
}

///|
let q68_acct_pen : @m.Pen[Q68Acct] = @m.pen(@m.name("Acct"), c => {
  code: c.col("code", @m.int),
  st: c.state(
    "st",
    all=[SlotState::Draft, SlotState::Open, SlotState::Closed],
    born=[SlotState::Draft, SlotState::Open, SlotState::Closed],
  ),
})

///|
let q68_acct : @m.Entity[Q68Acct] = q68_acct_pen.entity()

///|
let q68_peep : @m.Who[Q68Acct] = @m.callers("peep", of=q68_acct, live=me => {
  [
    (me[q68_acct.f.st].among([SlotState::Draft, SlotState::Open]), q68_gone_),
    (me[q68_acct.f.st].among([SlotState::Open]), q68_paused_),
  ]
})

///|
let q68_actdo : @m.Interaction[Unit, Unit, Q68Acct] = @m.interaction(
  "Do",
  who=q68_peep.even_if_not_live(
    [nope],
    why="one who is suspended has to see his own",
  ),
  _ => (),
  outcome=@m.done(),
)

///|
let q68b_paused_ : @m.Refusal = @m.refusal("paused")

///|
let q68b_gone_ : @m.Refusal = @m.refusal("gone")

///|
struct Q68bAcct {
  code : @m.Field[Q68bAcct, Int64, @m.Fixed]
  st : @m.Field[Q68bAcct, SlotState, @m.Staged]
}

///|
let q68b_acct_pen : @m.Pen[Q68bAcct] = @m.pen(@m.name("Acct"), c => {
  code: c.col("code", @m.int),
  st: c.state(
    "st",
    all=[SlotState::Draft, SlotState::Open, SlotState::Closed],
    born=[SlotState::Draft, SlotState::Open, SlotState::Closed],
  ),
})

///|
let q68b_acct : @m.Entity[Q68bAcct] = q68b_acct_pen.entity()

///|
let q68b_peep : @m.Who[Q68bAcct] = @m.callers("peep", of=q68b_acct, live=me => {
  [
    (me[q68b_acct.f.st].among([SlotState::Draft, SlotState::Open]), q68b_gone_),
    (me[q68b_acct.f.st].among([SlotState::Open]), q68b_paused_),
  ]
})

///|
let q68b_actdo : @m.Interaction[Unit, Unit, Q68bAcct] = @m.interaction(
  "Do",
  who=q68b_peep.even_if_not_live(
    [],
    why="one who is suspended has to see his own",
  ),
  _ => (),
  outcome=@m.done(),
)

///|
let q68c_paused_ : @m.Refusal = @m.refusal("paused")

///|
let q68c_gone_ : @m.Refusal = @m.refusal("gone")

///|
struct Q68cAcct {
  code : @m.Field[Q68cAcct, Int64, @m.Fixed]
  st : @m.Field[Q68cAcct, SlotState, @m.Staged]
}

///|
let q68c_acct_pen : @m.Pen[Q68cAcct] = @m.pen(@m.name("Acct"), c => {
  code: c.col("code", @m.int),
  st: c.state(
    "st",
    all=[SlotState::Draft, SlotState::Open, SlotState::Closed],
    born=[SlotState::Draft, SlotState::Open, SlotState::Closed],
  ),
})

///|
let q68c_acct : @m.Entity[Q68cAcct] = q68c_acct_pen.entity()

///|
let q68c_peep : @m.Who[Q68cAcct] = @m.callers("peep", of=q68c_acct, live=me => {
  [
    (me[q68c_acct.f.st].among([SlotState::Draft, SlotState::Open]), q68c_gone_),
    (me[q68c_acct.f.st].among([SlotState::Open]), q68c_paused_),
  ]
})

///|
let q68c_actdo : @m.Interaction[Unit, Unit, Q68cAcct] = @m.interaction(
  "Do",
  who=q68c_peep.even_if_not_live([q68c_paused_], why=" "),
  _ => (),
  outcome=@m.done(),
)

///|
struct Q68dSeat8 {
  u : @m.Field[Q68dSeat8, @m.Id[User], @m.Link]
}

///|
let q68d_seat8_pen : @m.Pen[Q68dSeat8] = @m.pen(@m.name("Seat8"), c => {
  u: c.refers("u_id", user.name),
})

///|
let q68d_seat8 : @m.Entity[Q68dSeat8] = q68d_seat8_pen.entity()

///|
let q68d_sat : @m.Who[Q68dSeat8] = @m.acting(
  "sat",
  of=q68d_seat8,
  through=q68d_seat8.f.u,
  as_=person.even_if_not_live([suspended], why=" "),
  live=_ => [],
)

///|
let q68d_actdo : @m.Interaction[Unit, Unit, Q68dSeat8] = @m.interaction(
  "Do",
  who=q68d_sat,
  _ => (),
  outcome=@m.done(),
)

///|
let q68x_paused_ : @m.Refusal = @m.refusal("paused")

///|
let q68x_gone_ : @m.Refusal = @m.refusal("gone")

///|
struct Q68xAcct {
  code : @m.Field[Q68xAcct, Int64, @m.Fixed]
  st : @m.Field[Q68xAcct, SlotState, @m.Staged]
}

///|
let q68x_acct_pen : @m.Pen[Q68xAcct] = @m.pen(@m.name("Acct"), c => {
  code: c.col("code", @m.int),
  st: c.state(
    "st",
    all=[SlotState::Draft, SlotState::Open, SlotState::Closed],
    born=[SlotState::Draft, SlotState::Open, SlotState::Closed],
  ),
})

///|
let q68x_acct : @m.Entity[Q68xAcct] = q68x_acct_pen.entity()

///|
let q68x_peep : @m.Who[Q68xAcct] = @m.callers("peep", of=q68x_acct, live=me => {
  [
    (me[q68x_acct.f.st].among([SlotState::Draft, SlotState::Open]), q68x_gone_),
    (me[q68x_acct.f.st].among([SlotState::Open]), q68x_paused_),
  ]
})

///|
let q68x_actdo : @m.Interaction[Unit, Unit, Q68xAcct] = @m.interaction(
  "Do",
  who=q68x_peep.even_if_not_live(
    [q68x_paused_],
    why="one who is suspended has to see his own",
  ),
  _ => (),
  outcome=@m.done(),
)

///|
let q68y_paused_ : @m.Refusal = @m.refusal("paused")

///|
let q68y_gone_ : @m.Refusal = @m.refusal("gone")

///|
struct Q68yAcct {
  code : @m.Field[Q68yAcct, Int64, @m.Fixed]
  st : @m.Field[Q68yAcct, SlotState, @m.Staged]
}

///|
let q68y_acct_pen : @m.Pen[Q68yAcct] = @m.pen(@m.name("Acct"), c => {
  code: c.col("code", @m.int),
  st: c.state(
    "st",
    all=[SlotState::Draft, SlotState::Open, SlotState::Closed],
    born=[SlotState::Draft, SlotState::Open, SlotState::Closed],
  ),
})

///|
let q68y_acct : @m.Entity[Q68yAcct] = q68y_acct_pen.entity()

///|
let q68y_peep : @m.Who[Q68yAcct] = @m.callers("peep", of=q68y_acct, live=me => {
  [
    (me[q68y_acct.f.st].among([SlotState::Draft, SlotState::Open]), q68y_gone_),
    (me[q68y_acct.f.st].among([SlotState::Open]), q68y_paused_),
  ]
})

///|
let q68y_actdo : @m.Interaction[Unit, Unit, Q68yAcct] = @m.interaction(
  "Do",
  who=q68y_peep.even_if_not_live(
    [q68y_paused_, q68y_gone_],
    why="one who is suspended has to see his own",
  ),
  _ => (),
  outcome=@m.done(),
)

///|
struct V01Acct {
  name : @m.Field[V01Acct, String, @m.Fixed]
  st : @m.Field[V01Acct, Standing, @m.Staged]
}

///|
let v01_acct_pen : @m.Pen[V01Acct] = @m.pen(@m.name("Acct"), c => {
  name: c.col(
    "name",
    @m.not_personal(@m.text(least=0, most=200), why="a name to show"),
  ),
  st: c.state("st", all=[Standing::Active, Suspended], born=[Standing::Active]),
})

///|
let v01_acct : @m.Entity[V01Acct] = v01_acct_pen.entity()

///|
let v01_peep : @m.Who[V01Acct] = @m.callers("peep", of=v01_acct, live=_ => [])

///|
let v01_actdo : @m.Interaction[Unit, Unit, V01Acct] = @m.interaction(
  "Do",
  who=v01_peep,
  _ => (),
  outcome=@m.done(),
)

///|
struct V02Acct {
  name : @m.Field[V02Acct, String, @m.Fixed]
  st : @m.Field[V02Acct, Standing, @m.Staged]
}

///|
let v02_acct_pen : @m.Pen[V02Acct] = @m.pen(@m.name("Acct"), c => {
  name: c.col(
    "name",
    @m.not_personal(@m.text(least=0, most=200), why="a name to show"),
  ),
  st: c.state("st", all=[Standing::Active, Suspended], born=[Standing::Active]),
})

///|
let v02_acct : @m.Entity[V02Acct] = v02_acct_pen.entity()

///|
let v02_peep : @m.Who[V02Acct] = @m.callers("peep", of=v02_acct, live=_ => {
  [(@m.lit(true), nope)]
})

///|
let v02_actdo : @m.Interaction[Unit, Unit, V02Acct] = @m.interaction(
  "Do",
  who=v02_peep,
  _ => (),
  outcome=@m.done(),
)

///|
struct V03Acct {
  name : @m.Field[V03Acct, String, @m.Fixed]
  st : @m.Field[V03Acct, Standing, @m.Staged]
}

///|
let v03_acct_pen : @m.Pen[V03Acct] = @m.pen(@m.name("Acct"), c => {
  name: c.col(
    "name",
    @m.not_personal(@m.text(least=0, most=200), why="a name to show"),
  ),
  st: c.state("st", all=[Standing::Active, Suspended], born=[Standing::Active]),
})

///|
let v03_acct : @m.Entity[V03Acct] = v03_acct_pen.entity()

///|
let v03_peep : @m.Who[V03Acct] = @m.callers("peep", of=v03_acct, live=me => {
  [(me[v03_acct.f.st].among([Standing::Active, Standing::Suspended]), nope)]
})

///|
let v03_actdo : @m.Interaction[Unit, Unit, V03Acct] = @m.interaction(
  "Do",
  who=v03_peep,
  _ => (),
  outcome=@m.done(),
)

///|
struct V04Acct {
  name : @m.Field[V04Acct, String, @m.Fixed]
  st : @m.Field[V04Acct, Standing, @m.Staged]
}

///|
let v04_acct_pen : @m.Pen[V04Acct] = @m.pen(@m.name("Acct"), c => {
  name: c.col(
    "name",
    @m.not_personal(@m.text(least=0, most=200), why="a name to show"),
  ),
  st: c.state("st", all=[Standing::Active, Suspended], born=[Standing::Active]),
})

///|
let v04_acct : @m.Entity[V04Acct] = v04_acct_pen.entity()

///|
let v04_peep : @m.Who[V04Acct] = @m.callers("peep", of=v04_acct, live=me => {
  [(me[v04_acct.f.st].among([Standing::Active]), nope)]
})

///|
let v04_actdo : @m.Interaction[Unit, Unit, V04Acct] = @m.interaction(
  "Do",
  who=v04_peep,
  _ => (),
  outcome=@m.done(),
)

///|
struct V05Acct {
  name : @m.Field[V05Acct, String, @m.Fixed]
  st : @m.Field[V05Acct, Standing, @m.Staged]
}

///|
let v05_acct_pen : @m.Pen[V05Acct] = @m.pen(@m.name("Acct"), c => {
  name: c.col(
    "name",
    @m.not_personal(@m.text(least=0, most=200), why="a name to show"),
  ),
  st: c.state("st", all=[Standing::Active, Suspended], born=[Standing::Active]),
})

///|
let v05_acct : @m.Entity[V05Acct] = v05_acct_pen.entity()

///|
let v05_peep : @m.Who[V05Acct] = @m.callers("peep", of=v05_acct, live=me => {
  [(me[v05_acct.f.name].contains(@m.lit("o")), nope)]
})

///|
let v05_actdo : @m.Interaction[Unit, Unit, V05Acct] = @m.interaction(
  "Do",
  who=v05_peep,
  _ => (),
  outcome=@m.done(),
)

///|
struct V06bSeat9 {
  u : @m.Field[V06bSeat9, @m.Id[User], @m.Link]
  st : @m.Field[V06bSeat9, Life, @m.Staged]
}

///|
let v06b_seat9_pen : @m.Pen[V06bSeat9] = @m.pen(@m.name("Seat9"), c => {
  u: c.refers("u_id", user.name),
  st: c.state("st", all=[Life::On, Off], born=[Life::On]),
})

///|
let v06b_seat9 : @m.Entity[V06bSeat9] = v06b_seat9_pen.entity()

///|
let v06b_sat : @m.Who[V06bSeat9] = @m.acting(
  "sat",
  of=v06b_seat9,
  through=v06b_seat9.f.u,
  as_=person,
  live=_ => [],
)

///|
let v06b_actdo : @m.Interaction[Unit, Unit, V06bSeat9] = @m.interaction(
  "Do",
  who=v06b_sat,
  _ => (),
  outcome=@m.done(),
)

///|
let v06b_actdo1 : @m.Interaction[Unit, Unit, @m.Anyone] = @m.interaction(
  "Do1",
  who=@m.anyone,
  _ => (),
  outcome=@m.done(),
)

///|
struct V07bSeat9 {
  u : @m.Field[V07bSeat9, @m.Id[User], @m.Link]
  st : @m.Field[V07bSeat9, Life, @m.Staged]
}

///|
let v07b_seat9_pen : @m.Pen[V07bSeat9] = @m.pen(@m.name("Seat9"), c => {
  u: c.refers("u_id", user.name),
  st: c.state("st", all=[Life::On, Off], born=[Life::On]),
})

///|
let v07b_seat9 : @m.Entity[V07bSeat9] = v07b_seat9_pen.entity()

///|
let v07b_sat : @m.Who[V07bSeat9] = @m.acting(
  "sat",
  of=v07b_seat9,
  through=v07b_seat9.f.u,
  as_=person,
  live=me => [(me[v07b_seat9.f.st].among([Life::On]), nope)],
)

///|
let v07b_actdo : @m.Interaction[Unit, Unit, V07bSeat9] = @m.interaction(
  "Do",
  who=v07b_sat.even_if_not_live([nope], why="who left still sees earlier work"),
  _ => (),
  outcome=@m.done(),
)

///|
let v07b_actdo1 : @m.Interaction[Unit, Unit, @m.Anyone] = @m.interaction(
  "Do1",
  who=@m.anyone,
  _ => (),
  outcome=@m.done(),
)

///|
struct V07cSeat9 {
  u : @m.Field[V07cSeat9, @m.Id[User], @m.Link]
  st : @m.Field[V07cSeat9, Life, @m.Staged]
}

///|
let v07c_seat9_pen : @m.Pen[V07cSeat9] = @m.pen(@m.name("Seat9"), c => {
  u: c.refers("u_id", user.name),
  st: c.state("st", all=[Life::On, Off], born=[Life::On]),
})

///|
let v07c_seat9 : @m.Entity[V07cSeat9] = v07c_seat9_pen.entity()

///|
let v07c_sat : @m.Who[V07cSeat9] = @m.acting(
  "sat",
  of=v07c_seat9,
  through=v07c_seat9.f.u,
  as_=person,
  live=me => [(me[v07c_seat9.f.st].among([Life::On]), nope)],
)

///|
let v07c_actdo : @m.Interaction[Unit, Unit, V07cSeat9] = @m.interaction(
  "Do",
  who=v07c_sat,
  _ => (),
  outcome=@m.done(),
)

///|
let v07c_actdo1 : @m.Interaction[Unit, Unit, @m.Anyone] = @m.interaction(
  "Do1",
  who=@m.anyone,
  _ => (),
  outcome=@m.done(),
)

///|
struct W01Desk {
  of : @m.Field[W01Desk, @m.Id[Staff], @m.Link]
}

///|
let w01_desk_pen : @m.Pen[W01Desk] = @m.pen(@m.name("Desk"), c => {
  of: c.refers("of_id", @m.name("Staff")),
})

///|
let w01_desk : @m.Entity[W01Desk] = w01_desk_pen.entity()

///|
let w01_sitting : @m.Who[W01Desk] = @m.callers("sitting", of=w01_desk, live=me => {
  [(staff.is_live(me[w01_desk.f.of]), nope)]
})

///|
let w01_actdo : @m.Interaction[Unit, Unit, W01Desk] = @m.interaction(
  "Do",
  who=w01_sitting,
  _ => (),
  outcome=@m.done(),
)

///|
struct W02Desk {
  of : @m.Field[W02Desk, @m.Id[User], @m.Link]
}

///|
let w02_desk_pen : @m.Pen[W02Desk] = @m.pen(@m.name("Desk"), c => {
  of: c.refers("of_id", user.name),
})

///|
let w02_desk : @m.Entity[W02Desk] = w02_desk_pen.entity()

///|
let w02_sitting : @m.Who[W02Desk] = @m.callers("sitting", of=w02_desk, live=me => {
  [(person.is_live(me[w02_desk.f.of]), nope)]
})

///|
let w02_actdo : @m.Interaction[Unit, Unit, W02Desk] = @m.interaction(
  "Do",
  who=w02_sitting,
  _ => (),
  outcome=@m.done(),
)

///|
struct W03Acct {
  code : @m.Field[W03Acct, Int64, @m.Fixed]
}

///|
let w03_acct_pen : @m.Pen[W03Acct] = @m.pen(@m.name("Acct"), c => {
  code: c.col("code", @m.int),
})

///|
let w03_acct : @m.Entity[W03Acct] = w03_acct_pen.entity()

///|
let w03_peep : @m.Who[W03Acct] = @m.callers("peep", of=w03_acct)

///|
let w03_actdo : @m.Interaction[Unit, Unit, W03Acct] = @m.interaction(
  "Do",
  who=w03_peep.even_if_not_live([], why="they may appeal"),
  _ => (),
  outcome=@m.done(),
)

///|
struct W04Acct {
  code : @m.Field[W04Acct, Int64, @m.Fixed]
}

///|
let w04_acct_pen : @m.Pen[W04Acct] = @m.pen(@m.name("Acct"), c => {
  code: c.col("code", @m.int),
})

///|
let w04_acct : @m.Entity[W04Acct] = w04_acct_pen.entity()

///|
let w04_peep : @m.Who[W04Acct] = @m.callers("peep", of=w04_acct)

///|
let w04_actdo : @m.Interaction[Unit, Unit, W04Acct] = @m.interaction(
  "Do",
  who=w04_peep.even_if_not_live([nope], why="they may appeal"),
  _ => (),
  outcome=@m.done(),
)

///|
let w05_actdo1 : @m.Interaction[Unit, Unit, User] = @m.interaction(
  "Do1",
  who=person.only(
    "few",
    me => me[user.f.name].equals(@m.lit("a")),
    or_refuse=nope,
  ),
  _ => (),
  outcome=@m.done(),
)

///|
let w05_actdo2 : @m.Interaction[Unit, Unit, User] = @m.interaction(
  "Do2",
  who=person.only(
    "few",
    me => me[user.f.name].equals(@m.lit("b")),
    or_refuse=nope,
  ),
  _ => (),
  outcome=@m.done(),
)

///|
let w06_actdo1 : @m.Interaction[Unit, Unit, User] = @m.interaction(
  "Do1",
  who=person.only(
    "few",
    me => me[user.f.name].equals(@m.lit("a")),
    or_refuse=nope,
  ),
  _ => (),
  outcome=@m.done(),
)

///|
let w06_actdo2 : @m.Interaction[Unit, Unit, User] = @m.interaction(
  "Do2",
  who=person.only(
    "few",
    me => me[user.f.name].equals(@m.lit("a")),
    or_refuse=nope,
  ),
  _ => (),
  outcome=@m.done(),
)

///|
let w07_c0 : @m.Claim[Int64] = @m.claim("level", @m.int)

///|
let w07_c1 : @m.Claim[Bool] = @m.claim("level", @m.bool)

///|
let w07_actdo0 : @m.Interaction[Unit, Unit, User] = @m.interaction(
  "Do0",
  who=person.only(
    "has0",
    me => me.claim(w07_c0).is_none().negate(),
    or_refuse=nope,
  ),
  _ => (),
  outcome=@m.done(),
)

///|
let w07_actdo1 : @m.Interaction[Unit, Unit, User] = @m.interaction(
  "Do1",
  who=person.only(
    "has1",
    me => me.claim(w07_c1).is_none().negate(),
    or_refuse=nope,
  ),
  _ => (),
  outcome=@m.done(),
)

///|
let w08_c0 : @m.Claim[@m.Personal[String]] = @m.claim(
  "mail",
  @m.personal(
    @m.not_personal(@m.text(least=0, most=200), why="made by the system"),
  ),
)

///|
let w08_actdo0 : @m.Interaction[Unit, Unit, User] = @m.interaction(
  "Do0",
  who=person.only(
    "has0",
    me => me.claim(w08_c0).is_none().negate(),
    or_refuse=nope,
  ),
  _ => (),
  outcome=@m.done(),
)

///|
let w09_c0 : @m.Claim[Array[@m.Personal[String]]] = @m.claim(
  "mails",
  @m.list(@m.personal(@m.text(least=0, most=200))),
)

///|
let w09_actdo0 : @m.Interaction[Unit, Unit, User] = @m.interaction(
  "Do0",
  who=person.only(
    "has0",
    me => me.claim(w09_c0).is_none().negate(),
    or_refuse=nope,
  ),
  _ => (),
  outcome=@m.done(),
)

///|
let w10_c0 : @m.Claim[String] = @m.claim(
  "mail",
  @m.not_personal(@m.text(least=0, most=200), why=" "),
)

///|
let w10_actdo0 : @m.Interaction[Unit, Unit, User] = @m.interaction(
  "Do0",
  who=person.only(
    "has0",
    me => me.claim(w10_c0).is_none().negate(),
    or_refuse=nope,
  ),
  _ => (),
  outcome=@m.done(),
)

///|
let w11_actdo : @m.Interaction[Unit, Unit, User] = @m.interaction(
  "Do",
  who=person,
  _ => (),
  outcome=@m.done(),
)

///|
let w11_actagain : @m.Interaction[Unit, Unit, Staff] = @m.interaction(
  "Do",
  who=staff,
  _ => (),
  outcome=@m.done(),
)

///|
struct W12Acct {
  code : @m.Field[W12Acct, Int64, @m.Fixed]
}

///|
let w12_acct_pen : @m.Pen[W12Acct] = @m.pen(@m.name("Acct"), c => {
  code: c.col("code", @m.int),
})

///|
let w12_acct : @m.Entity[W12Acct] = w12_acct_pen.entity()

///|
let w12_peep : @m.Who[W12Acct] = @m.callers("peep", of=w12_acct)

///|
let w12_actdo : @m.Interaction[Unit, Unit, W12Acct] = @m.interaction(
  "Do",
  who=w12_peep,
  _ => (),
  outcome=@m.done(),
)

///|
struct W13Acct {
  code : @m.Field[W13Acct, Int64, @m.Fixed]
}

///|
let w13_acct_pen : @m.Pen[W13Acct] = @m.pen(@m.name("Acct"), c => {
  code: c.col("code", @m.int),
})

///|
let w13_acct : @m.Entity[W13Acct] = w13_acct_pen.entity()

///|
let w13_twin_pen : @m.Pen[W13Acct] = @m.pen(@m.name("Twin"), c => {
  code: c.col("number", @m.int),
})

///|
let w13_twin : @m.Entity[W13Acct] = w13_twin_pen.entity()

///|
let w13_peep : @m.Who[W13Acct] = @m.callers("peep", of=w13_acct, live=me => {
  [(me[w13_twin.f.code].more(@m.lit(3L)), nope)]
})

///|
let w13_actdo : @m.Interaction[Unit, Unit, W13Acct] = @m.interaction(
  "Do",
  who=w13_peep,
  _ => (),
  outcome=@m.done(),
)

///|
struct W14Acct {
  code : @m.Field[W14Acct, Int64, @m.Fixed]
  st : @m.Field[W14Acct, Standing, @m.Staged]
}

///|
let w14_acct_pen : @m.Pen[W14Acct] = @m.pen(@m.name("Acct"), c => {
  code: c.col("code", @m.int),
  st: c.state("st", all=[Standing::Active, Suspended], born=[Standing::Active]),
})

///|
let w14_acct : @m.Entity[W14Acct] = w14_acct_pen.entity()

///|
let w14_peep : @m.Who[W14Acct] = @m.callers("peep", of=w14_acct, live=me => {
  [(me.id().equals(me.id()), nope)]
})

///|
let w14_actdo : @m.Interaction[Unit, Unit, W14Acct] = @m.interaction(
  "Do",
  who=w14_peep,
  _ => (),
  outcome=@m.done(),
)

///|
struct W15K {
  by : @m.Field[W15K, @m.Id[Staff], @m.Stamped]
}

///|
let w15_k__pen : @m.Pen[W15K] = @m.pen(@m.name("K"), c => {
  by: c.caller("by", @m.name("Staff")),
})

///|
let w15_k_ : @m.Entity[W15K] = w15_k__pen.entity()

///|
struct W15A {
  rows : @m.Appends[W15A, W15K]
}

///|
let w15_actdo : @m.Interaction[W15A, Unit, User] = @m.interaction(
  "Do",
  who=person,
  i => { rows: i.appends(w15_k_), },
  outcome=@m.done(),
  decide=(_, _, _) => [],
)

///|
struct W16K {
  by : @m.Field[W16K, @m.Id[User], @m.Stamped]
}

///|
let w16_k__pen : @m.Pen[W16K] = @m.pen(@m.name("K"), c => {
  by: c.caller("by", user.name),
})

///|
let w16_k_ : @m.Entity[W16K] = w16_k__pen.entity()

///|
struct W16A {
  rows : @m.Appends[W16A, W16K]
}

///|
let w16_actdo : @m.Interaction[W16A, Unit, Membership] = @m.interaction(
  "Do",
  who=teammate,
  i => { rows: i.appends(w16_k_), },
  outcome=@m.done(),
  decide=(_, _, _) => [],
)

///|
struct W17K {
  by : @m.Field[W17K, @m.Id[User]?, @m.Stamped]
}

///|
let w17_k__pen : @m.Pen[W17K] = @m.pen(@m.name("K"), c => {
  by: c.may_caller("by", user.name),
})

///|
let w17_k_ : @m.Entity[W17K] = w17_k__pen.entity()

///|
struct W17A {
  rows : @m.Appends[W17A, W17K]
}

///|
let w17_actdo : @m.Interaction[W17A, Unit, @m.System] = @m.interaction(
  "Do",
  who=@m.system,
  i => { rows: i.appends(w17_k_), },
  outcome=@m.done(),
  decide=(_, _, _) => [],
)

///|
struct W18Org {
  n : @m.Field[W18Org, Int64?, @m.Mutable]
}

///|
let w18_firm_pen : @m.Pen[W18Org] = @m.pen(@m.name("Org"), c => {
  n: c.mutable("n", @m.opt(@m.int)),
})

///|
let w18_firm : @m.Entity[W18Org] = w18_firm_pen.entity()

///|
struct W18Acct {
  org : @m.Field[W18Acct, @m.Id[W18Org]?, @m.Link]
  a : @m.Field[W18Acct, Int64?, @m.Mutable]
  b : @m.Field[W18Acct, Int64, @m.Mutable]
  tel : @m.Field[W18Acct, @m.Personal[String], @m.Mutable]
  label : @m.Field[W18Acct, String, @m.Mutable]
  ok : @m.Field[W18Acct, Bool, @m.Mutable]
  st : @m.Field[W18Acct, SlotState, @m.Staged]
}

///|
let w18_acct_pen : @m.Pen[W18Acct] = @m.pen(@m.name("Acct"), c => {
  org: c.refers_opt("org_id", w18_firm.name),
  a: c.mutable("a", @m.opt(@m.int)),
  b: c.mutable("b", @m.int),
  tel: c.held_by_itself(
    c.mutable("tel", @m.personal(@m.text(least=0, most=200))),
  ),
  label: c.mutable(
    "label",
    @m.not_personal(
      @m.text(least=0, most=200),
      why="the example holds nothing about people",
    ),
  ),
  ok: c.mutable("ok", @m.bool),
  st: c.state(
    "st",
    all=[SlotState::Draft, SlotState::Open, SlotState::Closed],
    born=[SlotState::Draft, SlotState::Open, SlotState::Closed],
  ),
})

///|
let w18_acct : @m.Entity[W18Acct] = w18_acct_pen.entity()

///|
let w18_peep : @m.Who[W18Acct] = @m.callers("peep", of=w18_acct, live=me => {
  [
    (me[w18_acct.f.a].known(x => x.more(@m.lit(3L)), if_none=false), nope),
    (me[w18_acct.f.a].known(x => x.more(@m.lit(3L)), if_none=true), nope),
    (me[w18_acct.f.a].is_none(), nope),
    (me[w18_acct.f.a].is_none().negate(), nope),
    (
      me[w18_acct.f.a].known(
        x => x.more(@m.lit(3L)) & x.at_most(me[w18_acct.f.b]),
        if_none=false,
      ),
      nope,
    ),
    (
      me[w18_acct.f.a].known(
        x => x.more(@m.lit(3L)) & x.at_most(me[w18_acct.f.b]),
        if_none=true,
      ),
      nope,
    ),
    (
      me[w18_acct.f.a].known(
        x => x.more(@m.lit(3L)) | x.at_most(me[w18_acct.f.b]),
        if_none=false,
      ),
      nope,
    ),
    (
      me[w18_acct.f.a].known(
        x => x.more(@m.lit(3L)) | me[w18_acct.f.ok],
        if_none=false,
      ),
      nope,
    ),
    (
      me[w18_acct.f.a].known(
        x => x.more(@m.lit(3L)) & me[w18_acct.f.ok],
        if_none=false,
      ),
      nope,
    ),
    (me[w18_acct.f.a].known(_ => me[w18_acct.f.ok], if_none=false), nope),
    (me[w18_acct.f.a].known(_ => me[w18_acct.f.ok], if_none=true), nope),
    (
      (me[w18_acct.f.ok] | me[w18_acct.f.b].at_least(@m.lit(3L))) &
      me[w18_acct.f.label].contains(@m.lit("x")),
      nope,
    ),
    (
      me[w18_acct.f.ok] |
      (
        me[w18_acct.f.b].less(@m.lit(3L)) &
        me[w18_acct.f.label].equals(@m.lit("x")).negate()
      ),
      nope,
    ),
    ((me[w18_acct.f.ok] & me[w18_acct.f.b].less(@m.lit(3L))).negate(), nope),
    (
      me[w18_acct.f.st].among([SlotState::Draft, SlotState::Open]).negate(),
      nope,
    ),
    (me[w18_acct.f.ok].negate().negate(), nope),
    (me[w18_acct.f.ok].negate(), nope),
    (
      me[w18_acct.f.tel].unless_erased(
        p => p.contains(@m.lit("+86")),
        if_erased=false,
      ),
      nope,
    ),
    (
      me[w18_acct.f.tel].unless_erased(
        p => p.contains(@m.lit("+86")),
        if_erased=true,
      ),
      nope,
    ),
    (
      me[w18_acct.f.org.maybe_then_opt(w18_firm.f.n)].known(
        x => x.more(@m.lit(3L)),
        if_none=false,
      ),
      nope,
    ),
    (
      me[w18_acct.f.a].known(
        x => me[w18_acct.f.a].known(y => x.at_most(y), if_none=false),
        if_none=false,
      ),
      nope,
    ),
  ]
})

///|
let w18_actdo : @m.Interaction[Unit, Unit, W18Acct] = @m.interaction(
  "Do",
  who=w18_peep,
  _ => (),
  outcome=@m.done(),
)

///|
struct W19Acct {
  code : @m.Field[W19Acct, Int64, @m.Fixed]
}

///|
let w19_acct_pen : @m.Pen[W19Acct] = @m.pen(@m.name("Acct"), c => {
  code: c.col("code", @m.int),
})

///|
let w19_acct : @m.Entity[W19Acct] = w19_acct_pen.entity()

///|
struct W19Other {
  code : @m.Field[W19Other, Bool, @m.Fixed]
}

///|
let w19_other_pen : @m.Pen[W19Other] = @m.pen(@m.name("Acct"), c => {
  code: c.col("code", @m.bool),
})

///|
let w19_other : @m.Entity[W19Other] = w19_other_pen.entity()

///|
let w19_peep : @m.Who[W19Other] = @m.callers("peep", of=w19_other, live=me => {
  [(me[w19_other.f.code], nope)]
})

///|
let w19_actdo : @m.Interaction[Unit, Unit, W19Other] = @m.interaction(
  "Do",
  who=w19_peep,
  _ => (),
  outcome=@m.done(),
)

///|
let w20_actdo : @m.Interaction[Unit, Unit, User] = @m.interaction(
  "Do",
  who=person
    .only("few", me => me[user.f.name].equals(@m.lit("a")), or_refuse=nope)
    .even_if_not_live([suspended], why="they may appeal"),
  _ => (),
  outcome=@m.done(),
)

///|
struct W21Aide {
  of : @m.Field[W21Aide, @m.Id[User], @m.Link]
  ok : @m.Field[W21Aide, Bool, @m.Mutable]
}

///|
let w21_aide_row_pen : @m.Pen[W21Aide] = @m.pen(@m.name("Aide"), c => {
  of: c.refers("of_id", user.name),
  ok: c.mutable("ok", @m.bool),
})

///|
let w21_aide_row : @m.Entity[W21Aide] = w21_aide_row_pen.entity()

///|
let w21_quiet : @m.Refusal = @m.refusal("quiet")

///|
let w21_aide : @m.Who[W21Aide] = @m.callers("aide", of=w21_aide_row, live=me => {
  [(me[w21_aide_row.f.ok], w21_quiet)]
})

///|
struct W21Desk {
  by : @m.Field[W21Desk, @m.Id[W21Aide], @m.Link]
}

///|
let w21_desk_pen : @m.Pen[W21Desk] = @m.pen(@m.name("Desk"), c => {
  by: c.refers("by_id", w21_aide_row.name),
})

///|
let w21_desk : @m.Entity[W21Desk] = w21_desk_pen.entity()

///|
let w21_sitting : @m.Who[W21Desk] = @m.callers("sitting", of=w21_desk, live=me => {
  [(w21_aide.is_live(me[w21_desk.f.by]), nope)]
})

///|
let w21_actdo : @m.Interaction[Unit, Unit, W21Desk] = @m.interaction(
  "Do",
  who=w21_sitting,
  _ => (),
  outcome=@m.done(),
)

///|
struct W22Aide {
  of : @m.Field[W22Aide, @m.Id[User], @m.Link]
  ok : @m.Field[W22Aide, Bool, @m.Mutable]
}

///|
let w22_aide_row_pen : @m.Pen[W22Aide] = @m.pen(@m.name("Aide"), c => {
  of: c.refers("of_id", user.name),
  ok: c.mutable("ok", @m.bool),
})

///|
let w22_aide_row : @m.Entity[W22Aide] = w22_aide_row_pen.entity()

///|
let w22_quiet : @m.Refusal = @m.refusal("quiet")

///|
let w22_aide : @m.Who[W22Aide] = @m.callers("aide", of=w22_aide_row, live=me => {
  [(me[w22_aide_row.f.ok], w22_quiet)]
})

///|
struct W22Desk {
  by : @m.Field[W22Desk, @m.Id[W22Aide], @m.Link]
}

///|
let w22_desk_pen : @m.Pen[W22Desk] = @m.pen(@m.name("Desk"), c => {
  by: c.refers("by_id", w22_aide_row.name),
})

///|
let w22_desk : @m.Entity[W22Desk] = w22_desk_pen.entity()

///|
let w22_sitting : @m.Who[W22Desk] = @m.callers("sitting", of=w22_desk, live=me => {
  [
    (
      w22_aide
      .only(
        "lit",
        me => me[w22_aide_row.f.of].equals(me[w22_aide_row.f.of]),
        or_refuse=nope,
      )
      .is_live(me[w22_desk.f.by]),
      nope,
    ),
  ]
})

///|
let w22_actdo : @m.Interaction[Unit, Unit, W22Desk] = @m.interaction(
  "Do",
  who=w22_sitting,
  _ => (),
  outcome=@m.done(),
)

///|
struct W23Aide {
  of : @m.Field[W23Aide, @m.Id[User], @m.Link]
  ok : @m.Field[W23Aide, Bool, @m.Mutable]
}

///|
let w23_aide_row_pen : @m.Pen[W23Aide] = @m.pen(@m.name("Aide"), c => {
  of: c.refers("of_id", user.name),
  ok: c.mutable("ok", @m.bool),
})

///|
let w23_aide_row : @m.Entity[W23Aide] = w23_aide_row_pen.entity()

///|
let w23_quiet : @m.Refusal = @m.refusal("quiet")

///|
let w23_aide : @m.Who[W23Aide] = @m.callers("aide", of=w23_aide_row, live=me => {
  [(me[w23_aide_row.f.ok], w23_quiet)]
})

///|
struct W23Desk {
  by : @m.Field[W23Desk, @m.Id[W23Aide], @m.Link]
}

///|
let w23_desk_pen : @m.Pen[W23Desk] = @m.pen(@m.name("Desk"), c => {
  by: c.refers("by_id", w23_aide_row.name),
})

///|
let w23_desk : @m.Entity[W23Desk] = w23_desk_pen.entity()

///|
let w23_sitting : @m.Who[W23Desk] = @m.callers("sitting", of=w23_desk, live=me => {
  [
    (
      w23_aide
      .even_if_not_live([w23_quiet], why="they may appeal")
      .is_live(me[w23_desk.f.by]),
      nope,
    ),
  ]
})

///|
let w23_actdo : @m.Interaction[Unit, Unit, W23Desk] = @m.interaction(
  "Do",
  who=w23_sitting,
  _ => (),
  outcome=@m.done(),
)

///|
struct W24Org {
  n : @m.Field[W24Org, Int64?, @m.Mutable]
}

///|
let w24_firm_pen : @m.Pen[W24Org] = @m.pen(@m.name("Org"), c => {
  n: c.mutable("n", @m.opt(@m.int)),
})

///|
let w24_firm : @m.Entity[W24Org] = w24_firm_pen.entity()

///|
struct W24Acct {
  a : @m.Field[W24Acct, Int64?, @m.Mutable]
  b : @m.Field[W24Acct, Int64, @m.Mutable]
  org : @m.Field[W24Acct, @m.Id[W24Org], @m.Link]
}

///|
let w24_acct_pen : @m.Pen[W24Acct] = @m.pen(@m.name("Acct"), c => {
  a: c.mutable("a", @m.opt(@m.int)),
  b: c.mutable("b", @m.int),
  org: c.refers("org_id", w24_firm.name),
})

///|
let w24_acct : @m.Entity[W24Acct] = w24_acct_pen.entity()

///|
let w24_peep : @m.Who[W24Acct] = @m.callers("peep", of=w24_acct, live=me => {
  [
    (
      me[w24_acct.f.a]
      .known(x => x.less(me[w24_acct.f.b]) & x.more(@m.lit(0L)), if_none=false)
      .negate(),
      nope,
    ),
    (
      me[w24_acct.f.a]
      .known(x => x.less(me[w24_acct.f.b]), if_none=false)
      .negate(),
      nope,
    ),
    (
      me[w24_acct.f.org.then(w24_firm.f.n)].known(
        x => x.more(@m.lit(3L)),
        if_none=false,
      ),
      nope,
    ),
  ]
})

///|
let w24_actdo : @m.Interaction[Unit, Unit, W24Acct] = @m.interaction(
  "Do",
  who=w24_peep,
  _ => (),
  outcome=@m.done(),
)

///|
struct W25Bot {
  tel : @m.Field[W25Bot, @m.Personal[String], @m.Mutable]
  n : @m.Field[W25Bot, Int64, @m.Mutable]
}

///|
let w25_bot_pen : @m.Pen[W25Bot] = @m.pen(@m.name("Bot"), c => {
  tel: c.held_by_itself(
    c.mutable("tel", @m.personal(@m.text(least=0, most=200))),
  ),
  n: c.mutable("n", @m.int),
})

///|
let w25_bot : @m.Entity[W25Bot] = w25_bot_pen.entity()

///|
let w25_robot : @m.Who[W25Bot] = @m.callers(
  "robot",
  of=w25_bot,
  never_stops="they may appeal",
)

///|
let w25_actdo1 : @m.Interaction[Unit, Unit, W25Bot] = @m.interaction(
  "Do1",
  who=w25_robot.only(
    "few",
    me => {
      me[w25_bot.f.tel].unless_erased(
        x => x.equals(@m.lit("1")),
        if_erased=false,
      )
    },
    or_refuse=nope,
  ),
  _ => (),
  outcome=@m.done(),
)

///|
let w25_actdo2 : @m.Interaction[Unit, Unit, User] = @m.interaction(
  "Do2",
  who=person
    .only("some", me => me[user.f.name].equals(@m.lit("a")), or_refuse=nope)
    .even_if_not_live([suspended], why="they may appeal"),
  _ => (),
  outcome=@m.done(),
)

///|
let callers : Array[Example] = [
  {
    id: "r10",
    about: "one more kind on a table that has one",
    modules: [@m.module_("m", [r10_actdo.part()])],
    refused: [
      "C38 Membership: teammate and vip_mate are both callers of it: one entity is at most one kind of caller",
    ],
    listed: [],
  },
  {
    id: "r32",
    about: "a condition that every state meets",
    modules: [@m.module_("m", [r32_actdo.part()])],
    refused: [
      "C38 User: person and loose are both callers of it: one entity is at most one kind of caller",
      "C35 loose: live= holds for every one: it does not say when one no longer counts. If never, write never_stops=why",
    ],
    listed: [],
  },
  {
    id: "s04",
    about: "live that is always true",
    modules: [@m.module_("m", [s04_actdo.part()])],
    refused: [
      "C38 User: person and w are both callers of it: one entity is at most one kind of caller",
      "C35 w: live= holds for every one: it does not say when one no longer counts. If never, write never_stops=why",
    ],
    listed: [],
  },
  {
    id: "r48",
    about: "a claim",
    modules: [@m.module_("m", [r48_actdo.part()])],
    refused: [],
    listed: ["Do <- person"],
  },
  {
    id: "r05",
    about: "a layer under a layer under a layer",
    modules: [@m.module_("m", [r05_seat.part(), r05_actdo.part()])],
    refused: [],
    listed: [
      "seated of Seat, member_id is teammate live: me.label != '' else nope", "Seat.label text(0..200) not personal (\"a label for everybody to see\")",
      "Seat.member_id id -> Membership   [points at Membership and is not stamped: see who fills it in]",
      "Do <- seated", "nope: seated no longer counts",
    ],
  },
  {
    id: "r06",
    about: "two kinds with one name",
    modules: [@m.module_("m", [r06_robot.part(), r06_actdo.part()])],
    refused: ["C2 person: two kinds of caller have this name: rename one"],
    listed: [],
  },
  {
    id: "r58",
    about: "a condition along the way to the layer below",
    modules: [@m.module_("m", [r58_seat.part(), r58_actdo.part()])],
    refused: [],
    listed: [
      "seated of Seat, member_id is teammate live: me.member_id.life in ('on') else nope",
      "Seat.member_id id -> Membership   [points at Membership and is not stamped: see who fills it in]",
      "Do <- seated", "nope: seated no longer counts",
    ],
  },
  {
    id: "u01",
    about: "the system makes a row that is stamped with a person",
    modules: [@m.module_("m", [u01_k_.part(), u01_actdo.part()])],
    refused: [
      "C15 K.by: stamps the caller as User, but Do is not only for User: use may_caller, or let only User ask",
    ],
    listed: [],
  },
  {
    id: "a01",
    about: "the layer below narrowed",
    modules: [@m.module_("m", [a01_seat.part(), a01_actdo.part()])],
    refused: [],
    listed: [
      "seated of Seat, member_id is teammate, only leads   [whether he counts never asks his own row]",
      "  leads: me.lead else nope", "Seat.member_id id -> Membership   [points at Membership and is not stamped: see who fills it in]",
      "Do <- seated", "nope: is teammate, and not leads",
    ],
  },
  {
    id: "a04",
    about: "the layer below lets a suspended one through",
    modules: [@m.module_("m", [a04_seat.part(), a04_actdo.part()])],
    refused: [],
    listed: [
      "seated of Seat, member_id is person   [ALSO ONE WHO NO LONGER COUNTS: suspended, because \"a try\"]   [whether he counts never asks his own row]",
      "Seat.member_id id -> User   [points at User and is not stamped: see who fills it in]",
      "Do <- seated", "suspended:", "  person has no row any more, or it leads to somebody else; also where the code is let through",
      "  person no longer counts",
    ],
  },
  {
    id: "q13",
    about: "passes without the claim",
    modules: [@m.module_("m", [q13_actdo.part()])],
    refused: [],
    listed: [
      "  passed: me.claim(two) (if none: yes) else nope   [passes even without claim two]",
      "two bool", "Do <- person, only passed", "nope: is person, and not passed",
    ],
  },
  {
    id: "q13x",
    about: "does not pass without the claim",
    modules: [@m.module_("m", [q13x_actdo.part()])],
    refused: [],
    listed: [
      "  passed: me.claim(two) (if none: no) else nope", "two bool", "Do <- person, only passed",
      "nope: is person, and not passed",
    ],
  },
  {
    id: "q55",
    about: "a state, and nothing said",
    modules: [@m.module_("m", [q55_acct.part(), q55_actdo.part()])],
    refused: [
      "C35 peep: when does a Acct no longer count? His own row changes (st): write live=.., or, if never, never_stops=why",
    ],
    listed: [],
  },
  {
    id: "q55b",
    about: "never, with an empty reason",
    modules: [@m.module_("m", [q55b_acct.part(), q55b_actdo.part()])],
    refused: [],
    listed: [
      "peep of Acct", "  always counts, and NO REASON is given", "Acct.st state active|suspended",
      "Do <- peep",
    ],
  },
  {
    id: "q55c",
    about: "both live and never",
    modules: [@m.module_("m", [q55c_acct.part(), q55c_actdo.part()])],
    refused: [
      "C35 peep: has live= and is also said never to stop: keep one of the two",
    ],
    listed: [],
  },
  {
    id: "q55d",
    about: "live that is always true, on a row that never changes",
    modules: [@m.module_("m", [q55d_acct.part(), q55d_actdo.part()])],
    refused: [
      "C35 peep: live= holds for every one: it does not say when one no longer counts. If never, write never_stops=why",
    ],
    listed: [],
  },
  {
    id: "q55x",
    about: "a row that never changes",
    modules: [@m.module_("m", [q55x_acct.part(), q55x_actdo.part()])],
    refused: [],
    listed: [
      "peep of Acct", "  always counts: nothing on his own row ever changes", "Do <- peep",
    ],
  },
  {
    id: "q55y",
    about: "never, with a reason",
    modules: [@m.module_("m", [q55y_acct.part(), q55y_actdo.part()])],
    refused: [],
    listed: [
      "peep of Acct", "  always counts, because \"a machine, whose row is replaced as a whole when it is stopped\"",
      "Acct.st state active|suspended", "Do <- peep",
    ],
  },
  {
    id: "q56",
    about: "erased, and live asks something else",
    modules: [
      @m.module_("m", [q56_cust.part(), q56_actdo.part(), q56_actdo1.part()]),
    ],
    refused: [
      "C35 peep: Cust.life off erases him, and he still counts: live= has to leave that state out",
    ],
    listed: [],
  },
  {
    id: "q56b",
    about: "erased, and said never to stop",
    modules: [
      @m.module_("m", [q56b_cust.part(), q56b_actdo.part(), q56b_actdo1.part()]),
    ],
    refused: [
      "C35 peep: is said never to stop, and yet Cust.life off erases him: write live=",
    ],
    listed: [],
  },
  {
    id: "q56x",
    about: "erased, and live leaves it out",
    modules: [
      @m.module_("m", [q56x_cust.part(), q56x_actdo.part(), q56x_actdo1.part()]),
    ],
    refused: [],
    listed: [
      "peep of Cust live: me.life in ('on') else nope", "Cust.body text(0..200) not personal (\"what the shop says of itself\")",
      "Cust.life state on|off erases on off", "Cust.nick text(0..200) personal of Cust(id)",
      "Cust.tel text(0..200) personal, on_record of Cust(id)", "Cust: life = off   [no rule brings one there, so nothing does]",
      "Do <- anyone", "Do1 <- peep", "nope: peep no longer counts",
    ],
  },
  {
    id: "q59",
    about: "a claim of free text",
    modules: [@m.module_("m", [q59_actdo.part()])],
    refused: [],
    listed: [
      "  has_mail: me.claim(mail) is some else nope", "mail text(0..200)", "Do <- person, only has_mail",
      "nope: is person, and not has_mail", "== nobody has said whether it is personal",
      "claim mail: free text, and nobody says whether it is personal: if it is, write personal(..), the owner is whoever is signed in; if not, write not_personal(.., why=..)",
    ],
  },
  {
    id: "q59x",
    about: "a personal claim",
    modules: [@m.module_("m", [q59x_actdo.part()])],
    refused: [],
    listed: [
      "  has_mail: me.claim(mail) is some else nope", "mail text(0..200) personal",
      "Do <- person, only has_mail", "nope: is person, and not has_mail",
    ],
  },
  {
    id: "q59y",
    about: "a claim that is not personal",
    modules: [@m.module_("m", [q59y_actdo.part()])],
    refused: [],
    listed: [
      "  has_mail: me.claim(mail) is some else nope", "mail text(0..200) not personal (\"the system makes it at random\")",
      "Do <- person, only has_mail", "nope: is person, and not has_mail",
    ],
  },
  {
    id: "q66",
    about: "a layer whose state nobody asks",
    modules: [@m.module_("m", [q66_crew.part(), q66_actdo.part()])],
    refused: [],
    listed: [
      "mate of Crew, user_id is person", "  [life is NOT ASKED: he counts in every one of on, off]",
      "Crew.life state on|off", "Crew.user_id id -> User   [points at User and is not stamped: see who fills it in]",
      "Do <- mate",
    ],
  },
  {
    id: "q66x",
    about: "a layer whose state is asked",
    modules: [@m.module_("m", [q66x_crew.part(), q66x_actdo.part()])],
    refused: [],
    listed: [
      "mate of Crew, user_id is person live: me.life in ('on') else nope", "Crew.life state on|off",
      "Crew.user_id id -> User   [points at User and is not stamped: see who fills it in]",
      "Do <- mate", "nope: mate no longer counts",
    ],
  },
  {
    id: "q68",
    about: "lets through a code that is not there",
    modules: [@m.module_("m", [q68_acct.part(), q68_actdo.part()])],
    refused: [
      "C35 peep: even_if_not_live names nope, which is no code of live=; live= has: gone, paused",
    ],
    listed: [],
  },
  {
    id: "q68b",
    about: "lets through, and no code named",
    modules: [@m.module_("m", [q68b_acct.part(), q68b_actdo.part()])],
    refused: [
      "C35 peep: even_if_not_live does not say which codes it lets through; live= has: gone, paused",
    ],
    listed: [],
  },
  {
    id: "q68c",
    about: "lets through for an empty reason",
    modules: [@m.module_("m", [q68c_acct.part(), q68c_actdo.part()])],
    refused: [],
    listed: [
      "peep of Acct live: me.st in ('draft', 'open') else gone; me.st in ('open') else paused",
      "  by st: counts while open; NO LONGER COUNTS while draft, closed", "Acct.st state draft|open|closed",
      "Do <- peep   [ALSO ONE WHO NO LONGER COUNTS: paused, and NO REASON is given]   [still refused: gone]",
      "gone: peep no longer counts", "== let through, and why", "Do: one who no longer counts is let through, for paused, and NO REASON is given",
    ],
  },
  {
    id: "q68d",
    about: "the layer below lets through for an empty reason",
    modules: [@m.module_("m", [q68d_seat8.part(), q68d_actdo.part()])],
    refused: [],
    listed: [
      "sat of Seat8, u_id is person   [ALSO ONE WHO NO LONGER COUNTS: suspended, and NO REASON is given]   [whether he counts never asks his own row]",
      "Seat8.u_id id -> User   [points at User and is not stamped: see who fills it in]",
      "Do <- sat", "suspended:", "  person has no row any more, or it leads to somebody else; also where the code is let through",
      "  person no longer counts", "== let through, and why", "sat: one who no longer counts is let through, for suspended, and NO REASON is given",
    ],
  },
  {
    id: "q68x",
    about: "lets one of two codes through",
    modules: [@m.module_("m", [q68x_acct.part(), q68x_actdo.part()])],
    refused: [],
    listed: [
      "peep of Acct live: me.st in ('draft', 'open') else gone; me.st in ('open') else paused",
      "  by st: counts while open; NO LONGER COUNTS while draft, closed", "Acct.st state draft|open|closed",
      "Do <- peep   [ALSO ONE WHO NO LONGER COUNTS: paused, because \"one who is suspended has to see his own\"]   [still refused: gone]",
      "gone: peep no longer counts",
    ],
  },
  {
    id: "q68y",
    about: "lets both codes through",
    modules: [@m.module_("m", [q68y_acct.part(), q68y_actdo.part()])],
    refused: [],
    listed: [
      "peep of Acct live: me.st in ('draft', 'open') else gone; me.st in ('open') else paused",
      "  by st: counts while open; NO LONGER COUNTS while draft, closed", "Acct.st state draft|open|closed",
      "Do <- peep   [ALSO ONE WHO NO LONGER COUNTS: paused, gone, because \"one who is suspended has to see his own\"]",
      "gone: peep has no row any more, or it leads to somebody else; also where the code is let through",
    ],
  },
  {
    id: "v01",
    about: "live with nothing in it",
    modules: [@m.module_("m", [v01_acct.part(), v01_actdo.part()])],
    refused: [
      "C35 peep: when does a Acct no longer count? His own row changes (st): write live=.., or, if never, never_stops=why",
    ],
    listed: [],
  },
  {
    id: "v02",
    about: "live that is always true, next to a state",
    modules: [@m.module_("m", [v02_acct.part(), v02_actdo.part()])],
    refused: [
      "C35 peep: live= holds for every one: it does not say when one no longer counts. If never, write never_stops=why",
    ],
    listed: [],
  },
  {
    id: "v03",
    about: "live that every state meets",
    modules: [@m.module_("m", [v03_acct.part(), v03_actdo.part()])],
    refused: [
      "C35 peep: live= holds for every one: it does not say when one no longer counts. If never, write never_stops=why",
    ],
    listed: [],
  },
  {
    id: "v04",
    about: "live by the state",
    modules: [@m.module_("m", [v04_acct.part(), v04_actdo.part()])],
    refused: [],
    listed: [
      "peep of Acct live: me.st in ('active') else nope", "  by st: counts while active; NO LONGER COUNTS while suspended",
      "Acct.name text(0..200) not personal (\"a name to show\")", "Acct.st state active|suspended",
      "Do <- peep", "nope: peep no longer counts",
    ],
  },
  {
    id: "v05",
    about: "live by something else than the state",
    modules: [@m.module_("m", [v05_acct.part(), v05_actdo.part()])],
    refused: [],
    listed: [
      "peep of Acct live: me.name contains 'o' else nope", "  [st is NOT ASKED: he counts in every one of active, suspended]",
      "Acct.name text(0..200) not personal (\"a name to show\")", "Acct.st state active|suspended",
      "Do <- peep", "nope: peep no longer counts",
    ],
  },
  {
    id: "v06b",
    about: "a layer that nothing is asked of",
    modules: [
      @m.module_("m", [v06b_seat9.part(), v06b_actdo.part(), v06b_actdo1.part()]),
    ],
    refused: [],
    listed: [
      "sat of Seat9, u_id is person", "  [st is NOT ASKED: he counts in every one of on, off]",
      "Seat9.st state on|off", "Seat9.u_id id -> User   [points at User and is not stamped: see who fills it in]",
      "Do <- sat", "Do1 <- anyone",
    ],
  },
  {
    id: "v07b",
    about: "a layer that lets through who left",
    modules: [
      @m.module_("m", [v07b_seat9.part(), v07b_actdo.part(), v07b_actdo1.part()]),
    ],
    refused: [],
    listed: [
      "sat of Seat9, u_id is person live: me.st in ('on') else nope", "  by st: counts while on; NO LONGER COUNTS while off",
      "Seat9.st state on|off", "Seat9.u_id id -> User   [points at User and is not stamped: see who fills it in]",
      "Do <- sat   [ALSO ONE WHO NO LONGER COUNTS: nope, because \"who left still sees earlier work\"]",
      "Do1 <- anyone", "nope: sat has no row any more, or it leads to somebody else; also where the code is let through",
    ],
  },
  {
    id: "v07c",
    about: "a layer that does not",
    modules: [
      @m.module_("m", [v07c_seat9.part(), v07c_actdo.part(), v07c_actdo1.part()]),
    ],
    refused: [],
    listed: [
      "sat of Seat9, u_id is person live: me.st in ('on') else nope", "  by st: counts while on; NO LONGER COUNTS while off",
      "Seat9.st state on|off", "Seat9.u_id id -> User   [points at User and is not stamped: see who fills it in]",
      "Do <- sat", "Do1 <- anyone", "nope: sat no longer counts",
    ],
  },
  {
    id: "w01",
    about: "asks whether somebody else counts, who has to show a claim",
    modules: [@m.module_("m", [w01_desk.part(), w01_actdo.part()])],
    refused: [
      "C40 staff: live= asks claim second_factor, which cannot be asked for somebody else: is_live cannot be used",
    ],
    listed: [],
  },
  {
    id: "w02",
    about: "asks whether somebody else counts",
    modules: [@m.module_("m", [w02_desk.part(), w02_actdo.part()])],
    refused: [],
    listed: [
      "sitting of Desk live: person.is_live(me.of_id) else nope", "Desk.of_id id -> User   [points at User and is not stamped: see who fills it in]",
      "Do <- sitting", "nope: sitting no longer counts",
    ],
  },
  {
    id: "w03",
    about: "lets through no code of a kind that has none",
    modules: [@m.module_("m", [w03_acct.part(), w03_actdo.part()])],
    refused: [
      "C35 peep: even_if_not_live does not say which codes it lets through; live= has none",
    ],
    listed: [],
  },
  {
    id: "w04",
    about: "lets through a code of a kind that has none",
    modules: [@m.module_("m", [w04_acct.part(), w04_actdo.part()])],
    refused: [
      "C35 peep: even_if_not_live names nope, which is no code of live=; live= has none",
    ],
    listed: [],
  },
  {
    id: "w05",
    about: "two conditions under one name",
    modules: [@m.module_("m", [w05_actdo1.part(), w05_actdo2.part()])],
    refused: [
      "C2 person/few: stands for two different conditions: one name in only means one thing",
    ],
    listed: [],
  },
  {
    id: "w06",
    about: "one narrower group used twice",
    modules: [@m.module_("m", [w06_actdo1.part(), w06_actdo2.part()])],
    refused: [],
    listed: [
      "  few: me.name = 'a' else nope", "Do1 <- person, only few", "Do2 <- person, only few",
      "nope: is person, and not few",
    ],
  },
  {
    id: "w07",
    about: "one claim with two types",
    modules: [@m.module_("m", [w07_actdo0.part(), w07_actdo1.part()])],
    refused: ["C2 claim level: is declared with two different types or marks"],
    listed: [],
  },
  {
    id: "w08",
    about: "a claim that is personal and is not",
    modules: [@m.module_("m", [w08_actdo0.part()])],
    refused: [
      "C41 claim mail: is said to be personal and also not personal: keep one of the two",
    ],
    listed: [],
  },
  {
    id: "w09",
    about: "personal data inside a claim",
    modules: [@m.module_("m", [w09_actdo0.part()])],
    refused: [
      "C41 claim mails: holds personal data inside, and the claim as a whole is not marked: write personal(the whole type)",
    ],
    listed: [],
  },
  {
    id: "w10",
    about: "a claim that is not personal for an empty reason",
    modules: [@m.module_("m", [w10_actdo0.part()])],
    refused: [],
    listed: [
      "  has0: me.claim(mail) is some else nope", "mail text(0..200) not personal (NO REASON is given)",
      "Do0 <- person, only has0", "nope: is person, and not has0", "== let through, and why",
      "claim.mail: it is said not to be personal, and NO REASON is given",
    ],
  },
  {
    id: "w11",
    about: "two interactions with one name",
    modules: [@m.module_("m", [w11_actdo.part(), w11_actagain.part()])],
    refused: ["C2 Do: two interactions have this name: rename one"],
    listed: [],
  },
  {
    id: "w12",
    about: "a kind of caller on an entity in no module",
    modules: [@m.module_("m", [w12_actdo.part()])],
    refused: [
      "C2 Acct: this entity is in no module, and is used by peep: list its part in one",
    ],
    listed: [],
  },
  {
    id: "w13",
    about: "live asks a column of another entity with the same columns",
    modules: [
      @m.module_("m", [w13_acct.part(), w13_twin.part(), w13_actdo.part()]),
    ],
    refused: ["C2 peep: Twin.number is used on Acct, and is not a column of it"],
    listed: [],
  },
  {
    id: "w14",
    about: "the same on both sides",
    modules: [@m.module_("m", [w14_acct.part(), w14_actdo.part()])],
    refused: [
      "C35 peep: live= holds for every one: it does not say when one no longer counts. If never, write never_stops=why",
    ],
    listed: [],
  },
  {
    id: "w15",
    about: "a person makes a row stamped with one of the staff",
    modules: [@m.module_("m", [w15_k_.part(), w15_actdo.part()])],
    refused: [
      "C15 K.by: stamps the caller as Staff, but Do is not only for Staff: use may_caller, or let only Staff ask",
    ],
    listed: [],
  },
  {
    id: "w16",
    about: "a layer stamps the one below it",
    modules: [@m.module_("m", [w16_k_.part(), w16_actdo.part()])],
    refused: [],
    listed: [
      "K.by id -> User, stamped: who is calling", "Do <- teammate", "  appends: K",
      "== declared, and NOT TOLD HERE YET", "Do: a decision (decide=)",
    ],
  },
  {
    id: "w17",
    about: "the system makes a row that may lack the stamp",
    modules: [@m.module_("m", [w17_k_.part(), w17_actdo.part()])],
    refused: [],
    listed: [
      "K.by id? -> User, stamped: who is calling", "Do <- system", "  appends: K",
      "== declared, and NOT TOLD HERE YET", "Do: a decision (decide=)",
    ],
  },
  {
    id: "w18",
    about: "how conditions are told",
    modules: [
      @m.module_("m", [w18_firm.part(), w18_acct.part(), w18_actdo.part()]),
    ],
    refused: [],
    listed: [
      "peep of Acct live: 3 < me.a (if none: no) else nope; 3 < me.a (if none: yes) else nope; me.a is none else nope; me.a is some else nope; (3 < me.a and me.a <= me.b) (if none: no) else nope; (3 < me.a and me.a <= me.b) (if none: yes) else nope; (3 < me.a or me.a <= me.b) (if none: no) else nope; (me.a is some and (3 < me.a or me.ok)) else nope; (3 < me.a and me.ok) (if none: no) else nope; (me.a is some and me.ok) else nope; (me.a is none or me.ok) else nope; ((me.ok or 3 <= me.b) and me.label contains 'x') else nope; (me.ok or (me.b < 3 and me.label != 'x')) else nope; not (me.ok and me.b < 3) else nope; me.st not in ('draft', 'open') else nope; me.ok else nope; not me.ok else nope; me.tel contains '+86' (if erased: no) else nope; me.tel contains '+86' (if erased: yes) else nope; 3 < me.org_id.n (if me.org_id, me.org_id.n none: no) else nope; me.a <= me.a (if none: no) else nope",
      "  by st: counts while closed; NO LONGER COUNTS while draft, open", "Acct.label text(0..200) not personal (\"the example holds nothing about people\")",
      "Acct.st state draft|open|closed", "Acct.tel text(0..200) personal of Acct(id)",
      "Acct: NEVER ERASED by a state   [no state of it erases him, so nothing does]",
      "Do <- peep", "nope: peep no longer counts",
    ],
  },
  {
    id: "w19",
    about: "a kind of caller on another entity of the same name",
    modules: [@m.module_("m", [w19_acct.part(), w19_actdo.part()])],
    refused: [
      "C2 Acct: this entity is declared in two shapes: the one in a module is Acct(code int), the one used is Acct(code bool)",
      "C2 peep: Acct.code is not as declared in its module: the type, the marks or the owner differ",
    ],
    listed: [],
  },
  {
    id: "w20",
    about: "lets through who no longer counts, and still only the narrower group",
    modules: [@m.module_("m", [w20_actdo.part()])],
    refused: [],
    listed: [
      "  few: me.name = 'a' else nope", "Do <- person   [ALSO ONE WHO NO LONGER COUNTS: suspended, because \"they may appeal\"]   [still only few]",
      "nope: is person, and not few", "suspended:", "  person has no row any more, or it leads to somebody else; also where the code is let through",
      "  person no longer counts",
    ],
  },
  {
    id: "w21",
    about: "a kind of caller that is only asked about",
    modules: [
      @m.module_("m", [w21_aide_row.part(), w21_desk.part(), w21_actdo.part()]),
    ],
    refused: [],
    listed: [
      "aide of Aide live: me.ok else quiet", "sitting of Desk live: aide.is_live(me.by_id) else nope",
      "Aide.of_id id -> User   [points at User and is not stamped: see who fills it in]",
      "Do <- sitting", "nope: sitting no longer counts",
    ],
  },
  {
    id: "w22",
    about: "asks whether somebody is of a narrower group",
    modules: [
      @m.module_("m", [w22_aide_row.part(), w22_desk.part(), w22_actdo.part()]),
    ],
    refused: [],
    listed: [
      "aide of Aide live: me.ok else quiet", "  lit: me.of_id = me.of_id else nope",
      "sitting of Desk live: (aide, only lit).is_live(me.by_id) else nope", "Aide.of_id id -> User   [points at User and is not stamped: see who fills it in]",
      "Do <- sitting", "nope: sitting no longer counts",
    ],
  },
  {
    id: "w23",
    about: "asks whether somebody counts, and lets through who does not",
    modules: [
      @m.module_("m", [w23_aide_row.part(), w23_desk.part(), w23_actdo.part()]),
    ],
    refused: [
      "C35 sitting: is_live is asked of aide with even_if_not_live, which is for where he comes himself and changes nothing here: ask it of aide without that. If one who no longer counts will do here as well, write that in the condition",
    ],
    listed: [],
  },
  {
    id: "w24",
    about: "the opposite of a condition on a value that may be missing, and a missing value behind a reference",
    modules: [
      @m.module_("m", [w24_firm.part(), w24_acct.part(), w24_actdo.part()]),
    ],
    refused: [],
    listed: [
      "peep of Acct live: not ((me.a < me.b and 0 < me.a) (if none: no)) else nope; not (me.a < me.b (if none: no)) else nope; 3 < me.org_id.n (if none: no) else nope",
      "Do <- peep", "nope: peep no longer counts",
    ],
  },
]

///|
test "the listing of what the examples of callers stand next to" {
  inspect(
    @app.listing([bookings, desk]),
    content=(
      #|== how to read this
      #|Every line of a condition has to hold; after any of, one is enough. me is the caller, $x a parameter he gives, now this moment, x1 a row of another table.
      #|counts while, NO LONGER COUNTS while: whether he may still act in those states. One who no longer counts only sees what is for anyone, as if not signed in, and can do nothing; ALSO ONE WHO NO LONGER COUNTS marks the exceptions.
      #|(if none: no): when that item is none, it does not hold; yes means that it holds all the same. (if a, a.b none: no) says which ones: if any of them is none, that is the answer.
      #|personal .. of somebody: his personal data, cleared when he is erased.
      #|personal, on_record: personal data too, erased with him in the same way; besides, every time somebody else sees it, that is put on record, and his own seeing it is not.
      #|secret: handed to its owner only.
      #|not personal: the author says that it is not personal data, with the reason in brackets.
      #|erased on: which state of that person sets off the erasing. NEVER ERASED by a state: none does; if only his state changes, his name and phone are still shown.
      #|The codes the application refuses with are all in the last section, refusals: when each of them is the answer. The framework has some of its own, as for what is given in a wrong form, for a version that is no longer the newest, or for nobody signed in; of those only not_found is told.
      #|What stands in square brackets is a remark of the kernel, not of the author: not always an error, but somebody should look at each one.
      #|Only what follows from the declarations and who is given what is told here. Not told are columns and references that nothing follows from, the value a column starts with, and which states a row can be born in and where each goes on to: the declarations say that.
      #|== callers
      #|anyone
      #|bank
      #|person of User live: me.standing in ('active') else suspended
      #|  by standing: counts while active; NO LONGER COUNTS while suspended
      #|staff of Staff live: (me.on_duty = true and me.claim(second_factor) (if none: no)) else not_on_duty
      #|system
      #|teammate of Membership, user_id is person live: (me.life in ('on') and me.team_id.life in ('on')) else not_in_team
      #|  by life: counts while on; NO LONGER COUNTS while off
      #|== claims
      #|second_factor bool
      #|== columns
      #|Appeal.by id -> User, stamped: who is calling
      #|Appeal.text text(0..200) not personal ("the words stay when their author leaves")
      #|Block.by id -> User, stamped: who is calling
      #|Block.of_id id -> User   [points at User and is not stamped: see who fills it in]
      #|Booking.door_code secret text(0..200) personal of User(guest)
      #|Booking.guest id -> User, stamped: who is calling
      #|Booking.helper points? -> Staff, MUTABLE because "who is on duty changes, and no trace of it is kept"   [points at Staff and is not stamped: see who fills it in]
      #|Booking.note text(0..200)? not personal ("only the occasion; the form says to write nothing about people")
      #|Booking.state state paying|held|cancelled
      #|Deal.buyer id -> User, stamped: who is calling
      #|Finish.by id? -> User, stamped: who is calling
      #|Membership.life state on|off
      #|Membership.user_id id -> User   [points at User and is not stamped: see who fills it in]
      #|Message.from id -> User, stamped: who is calling
      #|Message.life state on|off
      #|Message.text text(0..200) not personal ("the words stay when their author leaves")
      #|Offer.about text(0..200) not personal ("a description for everybody to see")
      #|Offer.author id -> User, stamped: who is calling
      #|Offer.extra json not personal ("further details of what is offered")
      #|Offer.life state on|off
      #|Offer.photo blob not personal ("a picture of what is offered")
      #|Offer.title text(0..200) not personal ("a title for everybody to see")
      #|Slot.owner id -> User, stamped: who is calling
      #|Slot.state state draft|open|closed
      #|Slot.title text(0..200) not personal ("a title for everybody to see")
      #|Staff.name text(0..200) not personal ("the name they chose to show, kept to sign what they wrote")
      #|Tag.label text(0..200) not personal ("a label for everybody to see")
      #|Team.life state on|off
      #|Team.name text(0..200) not personal ("the name they chose to show, kept to sign what they wrote")
      #|User.name text(0..200) not personal ("the name they chose to show, kept to sign what they wrote")
      #|User.phone text(0..200) personal, on_record of User(id)
      #|User.standing state active|suspended
      #|== erased on
      #|User: NEVER ERASED by a state   [no state of it erases him, so nothing does]
      #|== interactions
      #|AsAnyone <- anyone
      #|AsBank <- bank
      #|AsPerson <- person
      #|AsStaff <- staff
      #|AsSystem <- system
      #|AsTeammate <- teammate
      #|== refusals
      #|not_in_team: teammate no longer counts
      #|not_on_duty: staff no longer counts
      #|suspended: person no longer counts
      #|
    ),
  )
}

///|
test "the head of the listing explains what stands in it" {
  inspect(
    @app.listing([
      bookings,
      desk,
      @m.module_("m", [w25_bot.part(), w25_actdo1.part(), w25_actdo2.part()]),
    ]),
    content=(
      #|== how to read this
      #|Every line of a condition has to hold; after any of, one is enough. me is the caller, $x a parameter he gives, now this moment, x1 a row of another table.
      #|counts while, NO LONGER COUNTS while: whether he may still act in those states. One who no longer counts only sees what is for anyone, as if not signed in, and can do nothing; ALSO ONE WHO NO LONGER COUNTS marks the exceptions.
      #|always counts: this kind of caller is never suspended and never leaves.
      #|only so-and-so: a smaller group within this kind of caller; its condition is printed once, under callers. Whoever does not fit gets the code after else.
      #|[ALSO ONE WHO NO LONGER COUNTS: codes, because reason]: one who no longer counts normally only sees what is for anyone; this place is an exception, for the codes it names only. still refused: these stay shut out; still only: what has to hold all the same.
      #|(if none: no): when that item is none, it does not hold; yes means that it holds all the same. (if a, a.b none: no) says which ones: if any of them is none, that is the answer.
      #|(if erased: no): once that person is erased, this does not hold; none or erased means the answer is the same for both.
      #|personal .. of somebody: his personal data, cleared when he is erased.
      #|personal, on_record: personal data too, erased with him in the same way; besides, every time somebody else sees it, that is put on record, and his own seeing it is not.
      #|secret: handed to its owner only.
      #|not personal: the author says that it is not personal data, with the reason in brackets.
      #|erased on: which state of that person sets off the erasing. NEVER ERASED by a state: none does; if only his state changes, his name and phone are still shown.
      #|The codes the application refuses with are all in the last section, refusals: when each of them is the answer. The framework has some of its own, as for what is given in a wrong form, for a version that is no longer the newest, or for nobody signed in; of those only not_found is told.
      #|What stands in square brackets is a remark of the kernel, not of the author: not always an error, but somebody should look at each one.
      #|Only what follows from the declarations and who is given what is told here. Not told are columns and references that nothing follows from, the value a column starts with, and which states a row can be born in and where each goes on to: the declarations say that.
      #|== callers
      #|anyone
      #|bank
      #|person of User live: me.standing in ('active') else suspended
      #|  by standing: counts while active; NO LONGER COUNTS while suspended
      #|  some: me.name = 'a' else nope
      #|robot of Bot
      #|  always counts, because "they may appeal"
      #|  few: me.tel = '1' (if erased: no) else nope
      #|staff of Staff live: (me.on_duty = true and me.claim(second_factor) (if none: no)) else not_on_duty
      #|system
      #|teammate of Membership, user_id is person live: (me.life in ('on') and me.team_id.life in ('on')) else not_in_team
      #|  by life: counts while on; NO LONGER COUNTS while off
      #|== claims
      #|second_factor bool
      #|== columns
      #|Appeal.by id -> User, stamped: who is calling
      #|Appeal.text text(0..200) not personal ("the words stay when their author leaves")
      #|Block.by id -> User, stamped: who is calling
      #|Block.of_id id -> User   [points at User and is not stamped: see who fills it in]
      #|Booking.door_code secret text(0..200) personal of User(guest)
      #|Booking.guest id -> User, stamped: who is calling
      #|Booking.helper points? -> Staff, MUTABLE because "who is on duty changes, and no trace of it is kept"   [points at Staff and is not stamped: see who fills it in]
      #|Booking.note text(0..200)? not personal ("only the occasion; the form says to write nothing about people")
      #|Booking.state state paying|held|cancelled
      #|Bot.tel text(0..200) personal of Bot(id)
      #|Deal.buyer id -> User, stamped: who is calling
      #|Finish.by id? -> User, stamped: who is calling
      #|Membership.life state on|off
      #|Membership.user_id id -> User   [points at User and is not stamped: see who fills it in]
      #|Message.from id -> User, stamped: who is calling
      #|Message.life state on|off
      #|Message.text text(0..200) not personal ("the words stay when their author leaves")
      #|Offer.about text(0..200) not personal ("a description for everybody to see")
      #|Offer.author id -> User, stamped: who is calling
      #|Offer.extra json not personal ("further details of what is offered")
      #|Offer.life state on|off
      #|Offer.photo blob not personal ("a picture of what is offered")
      #|Offer.title text(0..200) not personal ("a title for everybody to see")
      #|Slot.owner id -> User, stamped: who is calling
      #|Slot.state state draft|open|closed
      #|Slot.title text(0..200) not personal ("a title for everybody to see")
      #|Staff.name text(0..200) not personal ("the name they chose to show, kept to sign what they wrote")
      #|Tag.label text(0..200) not personal ("a label for everybody to see")
      #|Team.life state on|off
      #|Team.name text(0..200) not personal ("the name they chose to show, kept to sign what they wrote")
      #|User.name text(0..200) not personal ("the name they chose to show, kept to sign what they wrote")
      #|User.phone text(0..200) personal, on_record of User(id)
      #|User.standing state active|suspended
      #|== erased on
      #|Bot: NEVER ERASED by a state   [no state of it erases him, so nothing does]
      #|User: NEVER ERASED by a state   [no state of it erases him, so nothing does]
      #|== interactions
      #|AsAnyone <- anyone
      #|AsBank <- bank
      #|AsPerson <- person
      #|AsStaff <- staff
      #|AsSystem <- system
      #|AsTeammate <- teammate
      #|Do1 <- robot, only few
      #|Do2 <- person   [ALSO ONE WHO NO LONGER COUNTS: suspended, because "they may appeal"]   [still only some]
      #|== refusals
      #|nope:
      #|  is person, and not some
      #|  is robot, and not few
      #|not_in_team: teammate no longer counts
      #|not_on_duty: staff no longer counts
      #|suspended:
      #|  person has no row any more, or it leads to somebody else; also where the code is let through
      #|  person no longer counts
      #|
    ),
  )
}
