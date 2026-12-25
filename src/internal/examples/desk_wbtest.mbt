// The kinds of caller the examples of the frozen read side are told with, each used by one interaction.

///|
pub let suspended : @m.Refusal = @m.refusal("suspended", status=403)

///|
pub let person : @m.Who[User] = @m.callers("person", of=user, live=me => {
  [(me[user.f.standing].among([Active]), suspended)]
})

///|
pub let second_factor : @m.Claim[Bool] = @m.claim("second_factor", @m.bool)

///|
pub let staff : @m.Who[Staff] = @m.callers("staff", of=staff_row, live=me => {
  [
    (
      me[staff_row.f.on_duty].equals(@m.lit(true)) &
      me.claim(second_factor).known(x => x, if_none=false),
      @m.refusal("not_on_duty", status=403),
    ),
  ]
})

///|
pub let not_in_team : @m.Refusal = @m.refusal("not_in_team", status=403)

///|
pub let teammate : @m.Who[Membership] = @m.acting(
  "teammate",
  of=membership,
  through=membership.f.user,
  as_=person,
  live=me => {
    [
      (
        {
          let { team: in_team, life, .. } = membership.f
          me[life].among([On]) & me[in_team.then(team.f.life)].among([On])
        },
        not_in_team,
      ),
    ]
  },
)

///|
pub let as_person : @m.Interaction[Unit, Unit, User] = @m.interaction(
  "AsPerson",
  who=person,
  _ => (),
  outcome=@m.done(),
  does=(_, _) => [],
)

///|
pub let as_staff : @m.Interaction[Unit, Unit, Staff] = @m.interaction(
  "AsStaff",
  who=staff,
  _ => (),
  outcome=@m.done(),
  does=(_, _) => [],
)

///|
pub let as_teammate : @m.Interaction[Unit, Unit, Membership] = @m.interaction(
  "AsTeammate",
  who=teammate,
  _ => (),
  outcome=@m.done(),
  does=(_, _) => [],
)

///|
pub let as_anyone : @m.Interaction[Unit, Unit, @m.Anyone] = @m.interaction(
  "AsAnyone",
  who=@m.anyone,
  _ => (),
  outcome=@m.done(),
  does=(_, _) => [],
)

///|
pub let as_system : @m.Interaction[Unit, Unit, @m.System] = @m.interaction(
  "AsSystem",
  who=@m.system,
  _ => (),
  outcome=@m.done(),
  does=(_, _) => [],
)

///|
pub let as_bank : @m.Interaction[Unit, Unit, @m.Outside] = @m.interaction(
  "AsBank",
  who=@m.outside("bank"),
  _ => (),
  outcome=@m.done(),
  does=(_, _) => [],
)

///|
/// One interaction for each kind of caller, next to `bookings`.
pub let desk : @m.Module = @m.module_("desk", [
  as_person.part(),
  as_staff.part(),
  as_teammate.part(),
  as_anyone.part(),
  as_system.part(),
  as_bank.part(),
])
