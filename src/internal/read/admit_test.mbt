///|
/// The plan of a kind of caller, as an interaction or a policy has it.
fn[U] plan_of(who : @m.Who[U]) -> @plan.WhoPlan {
  @m.grant("any", of=booking, to=who, allows=(_, _) => @m.lit(true), shows=_ => {
    []
  }).plan(cap).who
}

///|
async fn[U, V] Halls::admits(
  self : Halls,
  by : @m.By[U],
  who : @m.Who[V],
) -> String {
  answer(() => {
    self.within(tx => {
      @read.admit(
        tx,
        self.env,
        self.tables,
        by.plan(cap),
        plan_of(who),
        now=(self.env.clock)(),
      )
    })
  })
}

///|
async fn who_may(h : Halls) -> Unit {
  let ann = signed_in("ann")
  inspect(h.admits(ann, someone), content="not refused")
  inspect(h.admits(ann, @m.anyone), content="not refused")
  inspect(h.admits(@m.not_signed_in, @m.anyone), content="not refused")
  inspect(h.admits(door.system("sweep"), @m.system), content="not refused")
  let bank = @m.outside("bank")
  inspect(h.admits(door.outside(bank), bank), content="not refused")
  // Another kind of caller is not this one, and who is not signed in is asked to do so.
  inspect(h.admits(@m.not_signed_in, someone), content="sign_in_required 401")
  inspect(h.admits(door.system("sweep"), someone), content="not_allowed 403")
  inspect(h.admits(ann, @m.system), content="not_allowed 403")
  inspect(
    h.admits(door.outside(@m.outside("post")), bank),
    content="not_allowed 403",
  )
  // Signed in, and there is no such row.
  inspect(h.admits(signed_in("nobody"), someone), content="suspended 403")
  inspect(
    h.admits(signed_in("ann", until=1_750_000_000_000L), someone),
    content="sign_in_expired 401",
  )
  h.set("Person", "ann", "standing", Text("suspended"))
  inspect(h.admits(ann, someone), content="suspended 403")
  // Where anybody may come he may still.
  inspect(h.admits(ann, @m.anyone), content="not refused")
  // Nobody comes as somebody who is not there, not even where anybody may.
  inspect(h.admits(signed_in("nobody"), @m.anyone), content="suspended 403")
}

///|
async fn who_acts_for_whom(h : Halls) -> Unit {
  let ben = member_as("ben", "m1")
  inspect(h.admits(ben, host), content="not refused")
  // He is also himself.
  inspect(h.admits(ben, someone), content="not refused")
  // As himself he acts for nobody.
  inspect(h.admits(signed_in("ben"), host), content="not_allowed 403")
  // Nobody signs in as one who acts for somebody.
  let alone = door.signed_in(
    host,
    @m.Id::parse("m1"),
    until=@m.at_ms(2_000_000_000_000L),
  )
  inspect(h.admits(alone, host), content="not_allowed 403")
  inspect(h.admits(alone, @m.anyone), content="not_allowed 403")
  // A row that is somebody else's, or nobody's.
  inspect(h.admits(member_as("ann", "m1"), host), content="not_a_member 403")
  inspect(h.admits(member_as("ben", "m9"), host), content="not_a_member 403")
  // It is asked of him even where it is not needed.
  inspect(h.admits(member_as("ann", "m1"), someone), content="not_a_member 403")
  inspect(
    h.admits(member_as("ann", "m1"), @m.anyone),
    content="not_a_member 403",
  )
  // Each layer has to count, the one below first.
  h.set("Member", "m1", "here", Bool(false))
  inspect(h.admits(ben, host), content="not_a_member 403")
  inspect(h.admits(ben, someone), content="not refused")
  h.set("Person", "ben", "standing", Text("suspended"))
  inspect(h.admits(ben, host), content="suspended 403")
  h.set("Member", "m1", "here", Bool(true))
  inspect(h.admits(ben, host), content="suspended 403")
}

///|
let of_old : @m.Who[Member] = host.only(
  "of_old",
  me => me[of_hall.f.hall.then(hall.f.name)].equals(@m.lit("the old hall")),
  or_refuse=@m.refusal("not_of_the_old_hall", status=403),
)

///|
let even_suspended : @m.Who[Person] = someone.even_if_not_live(
  [@m.refusal("suspended", status=403)],
  why="he appeals",
)

///|
async fn who_may_here(h : Halls) -> Unit {
  let ben = member_as("ben", "m1")
  let dan = member_as("dan", "m2")
  inspect(h.admits(ben, of_old), content="not refused")
  inspect(h.admits(dan, of_old), content="not_of_the_old_hall 403")
  inspect(h.admits(dan, host), content="not refused")
  // That he counts at all comes before what is asked here.
  h.set("Member", "m2", "here", Bool(false))
  inspect(h.admits(dan, of_old), content="not_a_member 403")
  h.set("Person", "ann", "standing", Text("suspended"))
  inspect(h.admits(signed_in("ann"), even_suspended), content="not refused")
  inspect(h.admits(signed_in("ann"), someone), content="suspended 403")
  inspect(
    h.admits(signed_in("nobody"), even_suspended),
    content="suspended 403",
  )
}

///|
async test "who may come, and what the others are told" {
  halls(who_may)
}

///|
async test "each layer is there, is his, and counts" {
  halls(who_acts_for_whom)
}

///|
async test "what one place asks of him besides, and whom it lets through" {
  halls(who_may_here)
}

///|
async test "who may come, on PostgreSQL" {
  halls_on_postgres("admit", who_may)
  halls_on_postgres("layers", who_acts_for_whom)
  halls_on_postgres("here", who_may_here)
}
