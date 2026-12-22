///|
/// Default binding ids are canonical keys and are persisted, so the key of a
/// target made of identifiers is fixed to the character.
test "binding target key: a target made of identifiers has the plain key, which is its binding's default id" {
  let keys : Array[(@core.BindingTarget, String)] = [
    (Global("total"), "global:total"),
    (Entity("Acct"), "entity:Acct"),
    (Relation("AcctOwner"), "relation:AcctOwner"),
    (Property(record="Acct", property="_name2"), "property:Acct._name2"),
    (
      Properties(record="Acct", properties=["note", "name"]),
      "properties:Acct.[name,note]",
    ),
    (
      Properties(record="Acct", properties=["name", "nb"]),
      "properties:Acct.[name,nb]",
    ),
  ]
  for pair in keys {
    let (target, key) = pair
    assert_eq(target.canonical_key(), key)
    let binding = @core.ComputationBinding::new(
      target~,
      spec=@core.ComputationSpec::Custom(
        @core.CustomComputationSpec::new(name="any"),
      ),
    )
    assert_eq(binding.id, key)
  }
}

///|
/// A column listed twice is the same set of columns.
test "binding target key: a repeated column does not change the key" {
  let target : @core.BindingTarget = Properties(record="Acct", properties=[
    "name", "note", "name",
  ])
  assert_eq(target.canonical_key(), "properties:Acct.[name,note]")
}

///|
/// Names that contain what the key separates its parts with. In each group the
/// targets are different and their parts joined without an escape are one
/// string.
test "binding target key: targets whose names contain the key's separators have keys of their own" {
  let groups : Array[Array[(@core.BindingTarget, String)]] = [
    [
      (
        Properties(record="Acct", properties=["name", "note"]),
        "properties:Acct.[name,note]",
      ),
      (
        Properties(record="Acct", properties=["name,note"]),
        "properties:Acct.[name\\,note]",
      ),
    ],
    [
      (
        Properties(record="Acct", properties=["a\\", "b"]),
        "properties:Acct.[a\\\\,b]",
      ),
      (
        Properties(record="Acct", properties=["a\\,b"]),
        "properties:Acct.[a\\\\\\,b]",
      ),
    ],
    [
      (Properties(record="Acct", properties=[]), "properties:Acct.[]"),
      (Properties(record="Acct", properties=[""]), "properties:Acct.[\\e]"),
      (Properties(record="Acct", properties=["\\e"]), "properties:Acct.[\\\\e]"),
    ],
    [
      (Property(record="A.b", property="c"), "property:A\\.b.c"),
      (Property(record="A", property="b.c"), "property:A.b\\.c"),
    ],
    [
      (Properties(record="A.[b", properties=["c"]), "properties:A\\.[b.[c]"),
      (Properties(record="A", properties=["b.[c"]), "properties:A.[b\\.[c]"),
    ],
  ]
  for group in groups {
    assert_eq(
      group.map(pair => pair.0.canonical_key()),
      group.map(pair => pair.1),
    )
  }
}
