///|
fn why(ask : () -> Unit raise NoAnswer) -> String {
  try ask() catch {
    NoAnswer(why) => why
  } noraise {
    _ => "there is an answer"
  }
}

///|
let beyond : String = "the day is beyond the first or the last there is"

///|
test "days and dates go both ways, and what is no day is none" {
  assert_eq(day_of_civil(1970, 1, 1), Some(0L))
  assert_eq(day_of_civil(2000, 2, 29), Some(11016L))
  assert_eq(day_of_civil(1969, 12, 31), Some(-1L))
  for
    x in [
      (2026, 2, 30),
      (2027, 2, 29),
      (1900, 2, 29),
      (2026, 13, 1),
      (2026, 0, 1),
      (2026, 1, 0),
      (2026, 4, 31),
      (2026, 1, 32),
      (292_278_995, 1, 1),
      (-292_275_056, 1, 1),
      (2_147_483_647, 1, 1),
      (-2_147_483_648, 1, 1),
    ] {
    assert_eq(day_of_civil(x.0, x.1, x.2), None)
  }
  // Four hundred years and more, day by day.
  let mut before = (1599, 12, 31)
  for day in -135_140L..<11_000L {
    let now = parts(day)
    assert_true(now > before)
    assert_eq(day_of_civil(now.0, now.1, now.2), Some(day))
    before = now
  }
}

///|
test "a day is written with its year first" {
  let text = (y : Int32, m : Int32, d : Int32) => {
    day_of_civil(y, m, d).map(day_text)
  }
  assert_eq(text(2026, 3, 8), Some("2026-03-08"))
  assert_eq(text(33, 12, 25), Some("0033-12-25"))
  assert_eq(text(0, 1, 1), Some("0000-01-01"))
  assert_eq(text(-44, 3, 15), Some("-0044-03-15"))
  assert_eq(text(12026, 1, 1), Some("+12026-01-01"))
}

///|
test "days go up to the first and the last there is and no further" {
  assert_eq(plus_days(0L, 365L), 365L)
  assert_eq(plus_days(0L, -1L), -1L)
  assert_eq(plus_days(FIRST, 0L), FIRST)
  assert_eq(plus_days(LAST - 1L, 1L), LAST)
  assert_eq(why(() => ignore(plus_days(FIRST, -1L))), beyond)
  assert_eq(why(() => ignore(plus_days(LAST - 1L, 2L))), beyond)
  assert_eq(why(() => ignore(plus_days(1L, FOREVER))), beyond)
  assert_eq(why(() => ignore(plus_days(-1L, -FOREVER - 1L))), beyond)
  assert_eq(why(() => ignore(moment(LAST + 1L, 0L, "UTC"))), beyond)
  assert_eq(why(() => ignore(weekday(FIRST - 1L))), beyond)
}

///|
test "the day of forever stays, and has no day of the week, no time and no date" {
  for zone in ["UTC", "Pacific/Kiritimati", "Etc/GMT+12", "America/New_York"] {
    let day = date(FOREVER, zone)
    assert_eq(day, LAST)
    for n in [1L, -1L, 1_000_000L, FOREVER, -FOREVER - 1L] {
      assert_eq(plus_days(day, n), LAST)
    }
    assert_eq(moment(day, 0L, zone), FOREVER)
    assert_eq(moment(day, 1439L, zone), FOREVER)
    assert_eq(
      why(() => ignore(weekday_at(FOREVER, zone))),
      "forever has no day of the week",
    )
    assert_eq(
      why(() => ignore(minute_of_day(FOREVER, zone))),
      "forever has no time of day",
    )
  }
  assert_eq(why(() => ignore(weekday(LAST))), "forever has no day of the week")
  assert_eq(
    why(() => ignore(parts(LAST))),
    "forever has no year, month and day",
  )
  assert_eq(day_text(LAST), "forever")
}

///|
test "at the ends of time nothing wraps" {
  let first = -FOREVER - 1L
  assert_eq(date(first, "UTC"), FIRST)
  assert_eq(date(first, "Etc/GMT+12"), FIRST)
  assert_eq(
    why(() => ignore(moment(FIRST, 0L, "UTC"))),
    "the moment is before the first there is",
  )
  assert_true(moment(FIRST, 1439L, "UTC") < moment(FIRST + 1L, 0L, "UTC"))
  // There the last day but one ends after the last moment.
  assert_eq(moment(LAST - 1L, 1439L, "Etc/GMT+12"), FOREVER)
}

///|
test "a minute of a day is 0 to 1439" {
  let end = "a minute of a day is 0 to 1439: for the end of a day take minute 0 of the next one"
  assert_eq(why(() => ignore(moment(0L, 1440L, "UTC"))), end)
  assert_eq(why(() => ignore(moment(0L, -1L, "UTC"))), end)
  assert_eq(why(() => ignore(moment(LAST, 1440L, "UTC"))), end)
  assert_eq(moment(0L, 1439L, "UTC"), 86_340_000L)
}

///|
test "a zone goes by its name or another name, and one that is not there is told without repeating it" {
  assert_true(is_zone("Asia/Kolkata"))
  assert_true(is_zone("Asia/Calcutta"))
  assert_eq(other_name_of("Asia/Calcutta"), Some("Asia/Kolkata"))
  assert_eq(other_name_of("Asia/Kolkata"), None)
  assert_eq(date(0L, "Asia/Calcutta"), date(0L, "Asia/Kolkata"))
  let none = "there is no time zone of this name"
  for name in ["Asia/Tokio", "asia/tokyo", "", "posixrules", "+09:00"] {
    assert_false(is_zone(name))
    assert_eq(why(() => ignore(date(0L, name))), none)
    assert_eq(why(() => ignore(minute_of_day(0L, name))), none)
    // Forever is no way round it.
    assert_eq(why(() => ignore(date(FOREVER, name))), none)
    assert_eq(why(() => ignore(moment(LAST, 0L, name))), none)
  }
}

///|
test "every other name leads to a zone, and every zone can be read" {
  for _, zone in links {
    assert_true(zones.contains(zone))
  }
  assert_true(zones.length() + links.length() > 590)
  for _, zone in zones {
    assert_eq(zone.changes.length() % WIDTH, 0)
    let mut before = -BIAS - 1L
    for i in 0..<(zone.changes.length() / WIDTH) {
      let (second, _) = zone.change(i)
      assert_true(second > before)
      before = second
    }
  }
}

///|
test "the rule of today does not reach back before the last change that is written out" {
  let noon = (year : Int32, month : Int32) => {
    match day_of_civil(year, month, 1) {
      Some(day) =>
        minute_of_day(day * 86_400_000L + 43_200_000L, "Africa/Cairo")
      None => fail("no such day")
    }
  }
  // Egypt had no summer time from 2015 to 2022, and has had it since.
  assert_eq(noon(2022, 7), 14L * 60L)
  assert_eq(noon(2023, 7), 15L * 60L)
  assert_eq(noon(2060, 7), 15L * 60L)
  assert_eq(noon(2060, 12), 14L * 60L)
  // Here the clocks went two hours forward, from another time zone, at 08:00 UTC: an hour after the
  // rule would have it.
  guard day_of_civil(2007, 3, 11) is Some(day) else { fail("no such day") }
  assert_eq(
    moment(day, 180L, "America/Indiana/Winamac"),
    day * 86_400_000L + 8L * 3_600_000L,
  )
}
