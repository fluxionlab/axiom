///|
fn capture_calendar_error(f : () -> Unit raise CalendarError) -> String {
  try f() catch {
    CalendarError(msg) => msg
  } noraise {
    _ => "no error"
  }
}

///|
let out_of_range_msg : String = "epoch day is out of valid range"

///|
test "civil date round-trip and invalid date rejection" {
  assert_eq(epoch_day_from_civil(1970, 1, 1), Some(0L))
  assert_eq(epoch_day_from_civil(2000, 2, 29), Some(11016L))
  assert_eq(epoch_day_from_civil(1969, 12, 31), Some(-1L))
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
    assert_eq(epoch_day_from_civil(x.0, x.1, x.2), None)
  }
  // Verify monotonic round-trip across >400 years covering full Gregorian leap cycle.
  let mut prev = (1599, 12, 31)
  for day in -135_140L..<11_000L {
    let cur = civil_date_from_epoch_day(day)
    assert_true(cur > prev)
    assert_eq(epoch_day_from_civil(cur.0, cur.1, cur.2), Some(day))
    prev = cur
  }
}

///|
test "ISO-8601 epoch day formatting including extended years" {
  let fmt = (y : Int32, m : Int32, d : Int32) => {
    epoch_day_from_civil(y, m, d).map(format_epoch_day)
  }
  assert_eq(fmt(2026, 3, 8), Some("2026-03-08"))
  assert_eq(fmt(33, 12, 25), Some("0033-12-25"))
  assert_eq(fmt(0, 1, 1), Some("0000-01-01"))
  assert_eq(fmt(-44, 3, 15), Some("-0044-03-15"))
  assert_eq(fmt(12026, 1, 1), Some("+12026-01-01"))
}

///|
test "epoch day arithmetic enforces representable bounds" {
  assert_eq(add_days(0L, 365L), 365L)
  assert_eq(add_days(0L, -1L), -1L)
  assert_eq(add_days(MIN_EPOCH_DAY, 0L), MIN_EPOCH_DAY)
  assert_eq(add_days(MAX_EPOCH_DAY - 1L, 1L), MAX_EPOCH_DAY)
  assert_eq(
    capture_calendar_error(() => ignore(add_days(MIN_EPOCH_DAY, -1L))),
    out_of_range_msg,
  )
  assert_eq(
    capture_calendar_error(() => ignore(add_days(MAX_EPOCH_DAY - 1L, 2L))),
    out_of_range_msg,
  )
  assert_eq(
    capture_calendar_error(() => ignore(add_days(1L, MAX_TIMESTAMP_MS))),
    out_of_range_msg,
  )
  assert_eq(
    capture_calendar_error(() => ignore(add_days(-1L, -MAX_TIMESTAMP_MS - 1L))),
    out_of_range_msg,
  )
  assert_eq(
    capture_calendar_error(() => {
      ignore(timestamp_ms_at(MAX_EPOCH_DAY + 1L, 0L, "UTC"))
    }),
    out_of_range_msg,
  )
  assert_eq(
    capture_calendar_error(() => ignore(weekday(MIN_EPOCH_DAY - 1L))),
    out_of_range_msg,
  )
}

///|
test "unbounded upper sentinel MAX_TIMESTAMP_MS and MAX_EPOCH_DAY semantics" {
  for zone in ["UTC", "Pacific/Kiritimati", "Etc/GMT+12", "America/New_York"] {
    let day = epoch_day_at(MAX_TIMESTAMP_MS, zone)
    assert_eq(day, MAX_EPOCH_DAY)
    for n in [1L, -1L, 1_000_000L, MAX_TIMESTAMP_MS, -MAX_TIMESTAMP_MS - 1L] {
      assert_eq(add_days(day, n), MAX_EPOCH_DAY)
    }
    assert_eq(timestamp_ms_at(day, 0L, zone), MAX_TIMESTAMP_MS)
    assert_eq(timestamp_ms_at(day, 1439L, zone), MAX_TIMESTAMP_MS)
    assert_eq(
      capture_calendar_error(() => ignore(weekday_at(MAX_TIMESTAMP_MS, zone))),
      "unbounded timestamp has no day of week",
    )
    assert_eq(
      capture_calendar_error(() => ignore(minute_of_day(MAX_TIMESTAMP_MS, zone))),
      "unbounded timestamp has no time of day",
    )
  }
  assert_eq(
    capture_calendar_error(() => ignore(weekday(MAX_EPOCH_DAY))),
    "unbounded timestamp has no day of week",
  )
  assert_eq(
    capture_calendar_error(() => {
      ignore(civil_date_from_epoch_day(MAX_EPOCH_DAY))
    }),
    "unbounded timestamp has no civil date",
  )
  assert_eq(format_epoch_day(MAX_EPOCH_DAY), "infinity")
}

///|
test "timestamp boundary clamping prevents Int64 wraparound" {
  let min_ts = -MAX_TIMESTAMP_MS - 1L
  assert_eq(epoch_day_at(min_ts, "UTC"), MIN_EPOCH_DAY)
  assert_eq(epoch_day_at(min_ts, "Etc/GMT+12"), MIN_EPOCH_DAY)
  assert_eq(
    capture_calendar_error(() => {
      ignore(timestamp_ms_at(MIN_EPOCH_DAY, 0L, "UTC"))
    }),
    "timestamp is before minimum representable instant",
  )
  assert_true(
    timestamp_ms_at(MIN_EPOCH_DAY, 1439L, "UTC") <
    timestamp_ms_at(MIN_EPOCH_DAY + 1L, 0L, "UTC"),
  )
  assert_eq(
    timestamp_ms_at(MAX_EPOCH_DAY - 1L, 1439L, "Etc/GMT+12"),
    MAX_TIMESTAMP_MS,
  )
}

///|
test "minute_of_day bounds validation" {
  let msg = "minute of day must be in range 0..1439; use minute 0 of the next day for midnight"
  assert_eq(
    capture_calendar_error(() => ignore(timestamp_ms_at(0L, 1440L, "UTC"))),
    msg,
  )
  assert_eq(
    capture_calendar_error(() => ignore(timestamp_ms_at(0L, -1L, "UTC"))),
    msg,
  )
  assert_eq(
    capture_calendar_error(() => {
      ignore(timestamp_ms_at(MAX_EPOCH_DAY, 1440L, "UTC"))
    }),
    msg,
  )
  assert_eq(timestamp_ms_at(0L, 1439L, "UTC"), 86_340_000L)
}

///|
test "IANA zone lookup, alias resolution, and non-echoing unknown zone errors" {
  assert_true(is_valid_zone("Asia/Kolkata"))
  assert_true(is_valid_zone("Asia/Calcutta"))
  assert_eq(canonical_zone_of("Asia/Calcutta"), Some("Asia/Kolkata"))
  assert_eq(canonical_zone_of("Asia/Kolkata"), None)
  assert_eq(epoch_day_at(0L, "Asia/Calcutta"), epoch_day_at(0L, "Asia/Kolkata"))
  let unknown = "unknown IANA time zone"
  for name in ["Asia/Tokio", "asia/tokyo", "", "posixrules", "+09:00"] {
    assert_false(is_valid_zone(name))
    assert_eq(
      capture_calendar_error(() => ignore(epoch_day_at(0L, name))),
      unknown,
    )
    assert_eq(
      capture_calendar_error(() => ignore(minute_of_day(0L, name))),
      unknown,
    )
    assert_eq(
      capture_calendar_error(() => ignore(epoch_day_at(MAX_TIMESTAMP_MS, name))),
      unknown,
    )
    assert_eq(
      capture_calendar_error(() => {
        ignore(timestamp_ms_at(MAX_EPOCH_DAY, 0L, name))
      }),
      unknown,
    )
  }
}

///|
test "embedded TZDB alias integrity and transition table ordering" {
  for _, canonical in tzdb_aliases {
    assert_true(tzdb_zones.contains(canonical))
  }
  assert_true(tzdb_zones.length() + tzdb_aliases.length() > 590)
  for _, tz in tzdb_zones {
    assert_eq(tz.transitions.length() % TRANSITION_RECORD_WIDTH, 0)
    let mut prev = -TRANSITION_BIAS - 1L
    for i in 0..<(tz.transitions.length() / TRANSITION_RECORD_WIDTH) {
      let (second, _) = tz.transition_at(i)
      assert_true(second > prev)
      prev = second
    }
  }
}

///|
test "POSIX tail rule applies only after final explicit TZif transition" {
  let noon_minute = (year : Int32, month : Int32) => {
    match epoch_day_from_civil(year, month, 1) {
      Some(day) =>
        minute_of_day(day * 86_400_000L + 43_200_000L, "Africa/Cairo")
      None => fail("invalid test date")
    }
  }
  // Egypt suspended DST from 2015 to 2022 and resumed in 2023.
  assert_eq(noon_minute(2022, 7), 14L * 60L)
  assert_eq(noon_minute(2023, 7), 15L * 60L)
  assert_eq(noon_minute(2060, 7), 15L * 60L)
  assert_eq(noon_minute(2060, 12), 14L * 60L)
  // Historical 2007-03-11 timezone shift in America/Indiana/Winamac (+2h jump at 08:00 UTC).
  guard epoch_day_from_civil(2007, 3, 11) is Some(day) else {
    fail("invalid test date")
  }
  assert_eq(
    timestamp_ms_at(day, 180L, "America/Indiana/Winamac"),
    day * 86_400_000L + 8L * 3_600_000L,
  )
}
