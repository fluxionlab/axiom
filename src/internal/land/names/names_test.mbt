///|
fn key(columns : Array[String], pair~ : Bool = false) -> @plan.KeyPlan {
  {
    columns,
    while_: None,
    or_refuse: { code: "taken", status: 409, },
    replays: false,
    gives_back: [],
    pair,
    itself: None,
  }
}

///|
test "names stand in quotes, and those of the kernel are none an application can give" {
  inspect(@names.table("Order"), content="\"Order\"")
  inspect(@names.column("door_code"), content="\"door_code\"")
  inspect(@names.erased_mark("door_code"), content="\"door_code.erased\"")
  inspect(@names.reference("Order", "guest"), content="\"Order.guest\"")
  inspect(@names.key_index("Order", 1), content="\"Order.key.1\"")
  inspect(@names.own(Aside), content="\"_aside\"")
  inspect(@names.kernel_table(Event), content="\"_Event_\"")
}

///|
test "a name that is too long is cut the same way each time, and no two become one" {
  let long = "a".repeat(63)
  assert_eq(@names.column(long), "\"\{long}\"")
  let cut = [
    @names.erased_mark(long),
    @names.erased_mark("a".repeat(62) + "b"),
    @names.reference("Order", long),
    @names.reference("Order", "a".repeat(62) + "b"),
    @names.erased_check("Order", long),
    @names.key_index(long, 0),
    @names.key_index(long, 1),
    @names.primary_key(long),
    @names.table(long + "a"),
  ]
  for i, name in cut {
    assert_eq(name.length(), 65)
    assert_true(name.contains("."))
    assert_eq(cut.search(name), Some(i))
  }
  inspect(
    @names.erased_mark(long),
    content=(
      #|"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.6d8e9d29e2fd"
    ),
  )
}

///|
test "a key is locked by its values, and does not tell them" {
  let phone = key(["phone"])
  let lock = (cells : @plan.Cells) => @names.key_lock("User", 0, phone, cells)
  assert_eq(
    lock({ "phone": Text("13800001111") }),
    lock({ "phone": Text("13800001111"), "name": Text("x") }),
  )
  assert_true(
    lock({ "phone": Text("13800001111") }) !=
    lock({ "phone": Text("13800001112") }),
  )
  assert_false(lock({ "phone": Text("13800001111") }).unwrap().contains("138"))
  // Such a row has no key.
  assert_eq(lock({ "phone": Null }), None)
  assert_eq(lock({ "phone": Gone }), None)
  // Of another entity, or at another place, it is another key.
  let cells : @plan.Cells = { "phone": Text("1") }
  assert_true(
    @names.key_lock("User", 0, phone, cells) !=
    @names.key_lock("User", 1, phone, cells),
  )
  assert_true(
    @names.key_lock("User", 0, phone, cells) !=
    @names.key_lock("Guest", 0, phone, cells),
  )
  // Where one value ends and the next begins is told.
  let two = key(["a", "b"])
  let of = (a : @plan.Value, b : @plan.Value) => {
    @names.key_lock("User", 0, two, { "a": a, "b": b })
  }
  assert_true(of(Text("x"), Text("yz")) != of(Text("xy"), Text("z")))
  assert_true(of(Text("1"), Int(1L)) != of(Int(1L), Text("1")))
}

///|
test "a pair is one key whichever comes first" {
  let of = (pair : Bool, a : String, b : String) => {
    let plan = key(["a", "b"], pair~)
    @names.key_lock("Friends", 0, plan, { "a": Text(a), "b": Text(b) })
  }
  assert_eq(of(true, "ann", "bo"), of(true, "bo", "ann"))
  assert_true(of(true, "ann", "bo") != of(true, "ann", "cy"))
  assert_true(of(false, "ann", "bo") != of(false, "bo", "ann"))
}
