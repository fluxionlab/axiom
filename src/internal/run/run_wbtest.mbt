///|
priv struct Still {}

///|
impl Clock for Still with fn now(_self) {
  0L
}

///|
impl Clock for Still with fn sleep(_self, _ms) {

}

///|
fn opened(
  settings : Map[String, @plan.Value],
  keys : Map[String, Bytes],
  in_test~ : Bool = true,
) -> Env raise {
  Env::new(
    @kernel.Cap::mint(),
    @driver.SqliteDriver::open_memory(),
    {
      ..@plan.Program::empty(),
      settings: [
        { name: "most", ty: Int, starts: None, },
        { name: "least", ty: Int, starts: Some(Int(1L)), },
      ],
      digest_keys: ["phones"],
    },
    clock=Still::{ },
    blobs=None,
    settings~,
    digest_keys=keys,
    in_test~,
  )
}

///|
fn why(
  settings : Map[String, @plan.Value],
  keys : Map[String, Bytes],
) -> String raise {
  try opened(settings, keys) catch {
    Stop::Broken(why) => why
    e => raise e
  } noraise {
    _ => "opened"
  }
}

///|
test "everything declared is given, and nothing else" {
  let most : Map[String, @plan.Value] = Map([("most", Int(9L))])
  let keys = Map([("phones", b"secret")])
  assert_eq(why(most, keys), "opened")
  let env = opened(most, keys)
  @debug.assert_eq(env.settings.get("least"), Some(Int(1L)))
  @debug.assert_eq(env.settings.get("most"), Some(Int(9L)))
  assert_eq(why(Map([]), keys), "not given: setting most")
  assert_eq(why(most, Map([])), "not given: digest key phones")
  assert_eq(
    why(most, Map([("phones", b"")])),
    "not given: digest key phones, which is empty",
  )
  assert_eq(
    why(Map([("most", Int(9L)), ("mots", Int(9L))]), keys),
    "no such setting: mots",
  )
  assert_eq(
    why(most, Map([("phones", b"secret"), ("other", b"x")])),
    "no such digest key: other",
  )
}

///|
test "a digest is made with the key of its name" {
  let env = opened(Map([("most", Int(9L))]), Map([("phones", b"secret")]))
  assert_eq(
    env.digest("phones", "555"),
    @digest.hmac_sha256_hex(b"secret", "555"),
  )
  let other : Result[String, Error] = Ok(env.digest("other", "555")) catch {
    e => Err(e)
  }
  assert_true(other is Err(Stop::Broken("there is no digest key other")))
}

///|
test "only an application opened for a test can be probed" {
  let probe : Probe = { at: _ => (), leaves_out: _ => false, unchecked: false, }
  let go = (in_test : Bool) => {
    let env = opened(
      Map([("most", Int(9L))]),
      Map([("phones", b"secret")]),
      in_test~,
    )
    try env.probed(probe) catch {
      Broken(_) => false
      _ => false
    } noraise {
      env => env.probe is Some(_)
    }
  }
  assert_true(go(true))
  assert_false(go(false))
}

///|
test "what an error of the database means, and that its text goes no further" {
  let secret = "Key (phone)=(555) already exists"
  let again : Array[@driver.DriverError] = [
    RetryableConflict(sqlstate=Some("40P01"), message=secret),
    ConnectionFailed(secret),
    ConnectionBusy(secret),
    QueryFailed(sqlstate=Some("57P01"), message=secret),
    QueryFailed(sqlstate=Some("08006"), message=secret),
  ]
  for error in again {
    guard stop_of(error) is Again(why) else { fail("not again") }
    assert_false(why.contains("555"))
  }
  let broken : Array[@driver.DriverError] = [
    QueryFailed(sqlstate=Some("42P01"), message=secret),
    QueryFailed(sqlstate=None, message=secret),
    UniqueViolation(constraint=Some("a"), message=secret),
    CheckViolation(constraint=None, message=secret),
    ForeignKeyViolation(message=secret),
    NotNullViolation(column=Some("phone"), message=secret),
    Closed,
  ]
  for error in broken {
    guard stop_of(error) is Broken(why) else { fail("not broken") }
    assert_false(why.contains("555"))
  }
  guard Stop::from(Failure(secret), at="a function") is Broken(why) else {
    fail("not broken")
  }
  assert_eq(why, "an error was raised by a function")
  assert_true(Stop::from(Stop::Again("x"), at="a function") is Again("x"))
}
