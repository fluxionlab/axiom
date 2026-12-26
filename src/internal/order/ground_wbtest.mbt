// Where two rules meet, over rows of which it is only told what they are called.

///|
/// `same`: what is known of two names that are not alike.
priv struct Named {
  same : Bool?
  facts : Facts
}

///|
fn Named::new(same : Bool?) -> Named {
  { same, facts: Facts::new(@plan.Program::empty()), }
}

///|
impl Ground for Named with fn same(self, a, b) {
  if a == b && !is_any(a) {
    Some(true)
  } else if is_any(a) || is_any(b) {
    None
  } else {
    self.same
  }
}

///|
impl Ground for Named with fn told_apart(self) {
  self.same == Some(false)
}

///|
impl Ground for Named with fn facts(self) {
  self.facts
}

///|
impl Ground for Named with fn every_row(_) {
  true
}

///|
impl Ground for Named with fn callers(_) {
  []
}

///|
impl Ground for Named with fn key(_, entity, id) {
  { entity, id, }
}

///|
impl Ground for Named with fn there(_, _) {
  None
}

///|
impl Ground for Named with fn members(_, _, _, _) {
  []
}

///|
impl Ground for Named with fn is_none(_, value) {
  Some(value is Null)
}

///|
impl Ground for Named with fn new_row(_, name) {
  "new \{name}"
}

///|
impl Ground for Named with fn new_with_key(_, _, key, name) {
  "key \{key} \{name}"
}

///|
impl Ground for Named with fn row(_, _) {
  None
}

///|
impl Ground for Named with fn children(_, _, _, _) {
  []
}

///|
impl Ground for Named with fn with_key(_, _, _, _, _) {
  ([], false)
}

///|
impl Ground for Named with fn newborn(_, _) {
  None
}

///|
impl Ground for Named with fn value(_, _, _) {
  Null
}

///|
impl Ground for Named with fn cell(_, _, _, _, _) {
  Null
}

///|
impl Ground for Named with fn key_name(_, _, _, _, _) {
  None
}

///|
impl Ground for Named with fn group_name(_, _, _) {
  ANY
}

///|
fn rule(name : String) -> Rule {
  {
    step: {
      name,
      entity: "Box",
      host: At(OwnRow),
      arms: [],
      after_above: false,
      counts_all: None,
      line: None,
    },
    payload: false,
  }
}

///|
fn n_of(id : String) -> Place {
  Cell({ entity: "Box", id, }, "n")
}

///|
/// One that writes into the column `n` of this box, and goes by nothing.
fn writes_into(id : String, act : Act) -> May {
  let out = May::new()
  out.does_(n_of(id), { act, row: Some({ entity: "Box", id, }), arm: [], })
  out
}

///|
/// One that goes by the column `n` of this box.
fn goes_by_that_of(id : String) -> May {
  let out = May::new()
  out.purpose = Working
  out.ask(n_of(id))
  out
}

///|
fn meet(same : Bool?, x : May, y : May) -> String {
  let (hits, together) = between(Named::new(same), rule("a"), rule("b"), x, y)
  "\{hits.map(p => p.text()).join(", ")}\{if together { " (one row)" } else { "" }}"
}

///|
test "two that are called otherwise meet unless it is known that they are two" {
  let tell = (x : May, y : May) => {
    [Some(false), None, Some(true)].map(same => meet(same, x, y)).join(" | ")
  }
  // Both write.
  inspect(
    tell(writes_into("a", Sets), writes_into("b", Sets)),
    content=" | Box a.n | Box a.n",
  )
  // To add to it one after the other comes to the same, whichever boxes they are,
  inspect(
    tell(writes_into("a", Adds), writes_into("b", Adds)),
    content=" |  | ",
  )
  // unless one of them goes by it as well.
  let looks = writes_into("b", Adds)
  looks.with_(goes_by_that_of("b"))
  inspect(tell(writes_into("a", Adds), looks), content=" | Box a.n | Box a.n")
  inspect(tell(looks, writes_into("a", Adds)), content=" | Box b.n | Box b.n")
  // Who only goes by it finds what was there when the layer began, whoever writes.
  inspect(tell(writes_into("a", Sets), goes_by_that_of("b")), content=" |  | ")
  // One of which nothing has been told may be any.
  inspect(
    tell(writes_into("a", Sets), writes_into(ANY, Sets)),
    content="Box a.n | Box a.n | Box a.n",
  )
  // Alike, it is one box, whatever is known of others.
  inspect(
    tell(writes_into("a", Sets), writes_into("a", Sets)),
    content="Box a.n | Box a.n | Box a.n",
  )
}

///|
test "two columns, two entities and two keys are never one place" {
  let ground = Named::new(None)
  let box : @plan.RowKey = { entity: "Box", id: "a", }
  let places : Array[Place] = [
    There(box),
    There({ ..box, entity: "Lid", }),
    Cell(box, "n"),
    Cell(box, "m"),
    Key("Box", 0, "a"),
    Key("Box", 1, "a"),
    Next("Box", "no", "a"),
    Next("Box", "nr", "a"),
  ]
  for i, one in places {
    for j, other in places {
      assert_eq(may_be_one(ground, one, other), i == j)
      assert_eq(are_one(ground, one, other), i == j)
    }
  }
}
