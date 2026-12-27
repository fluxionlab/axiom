///|
/// Somebody who has left how to reach him and has no account. He cannot sign in and never calls
/// anything; still, his personal data is his.
pub struct Contact[C] {
  priv plan : @plan.ContactPlan
  priv gathered : Gathered
}

///|
/// When he signs up later a row of `same_as` is made: `left` is the row he had left and `account` who he
/// turned out to be. Erasing the account finds by it what he had left. `while_`: only in these states
/// does it count. `on_behalf`: it is not he himself who says so, and why that will do.
pub fn[C, J, U, K : Anchor + Own] contact(
  entity : Entity[C],
  same_as~ : Entity[J],
  left~ : (J) -> Field[J, Id[C], Link],
  account~ : (J) -> Field[J, Id[U], K],
  while_? : (J) -> InStates[J],
  on_behalf? : String,
) -> Contact[C] {
  let name = entity.plan.name
  let gathered = Gathered::new()
  gathered.used.push((name, entity.plan))
  gathered.used.push((name, same_as.plan))
  {
    plan: {
      entity: name,
      same_as: same_as.plan.name,
      contact: left(same_as.f).name,
      account: account(same_as.f).name,
      while_: while_.map(w => w(same_as.f).plan()),
      on_behalf,
      never: None,
    },
    gathered,
  }
}

///|
/// Nobody signs up here, so he never turns out to be anybody, and why.
pub fn[C] contact_without_accounts(
  entity : Entity[C],
  why~ : String = "",
) -> Contact[C] {
  let name = entity.plan.name
  let gathered = Gathered::new()
  gathered.used.push((name, entity.plan))
  {
    plan: {
      entity: name,
      same_as: "",
      contact: "",
      account: "",
      while_: None,
      on_behalf: None,
      never: Some(why),
    },
    gathered,
  }
}

///|
pub fn[C] Contact::part(self : Contact[C]) -> Part {
  Part::of(Contact(self.plan), self.gathered)
}
