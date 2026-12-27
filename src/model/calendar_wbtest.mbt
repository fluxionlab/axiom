///|
fn misused(ask : () -> Unit raise) -> String {
  try ask() catch {
    @code.Misused(why) => why
    _ => "another error"
  } noraise {
    _ => "there is an answer"
  }
}

///|
fn on(year : Int32, month : Int32, day : Int32) -> Date {
  match Date::of(year, month, day) {
    Some(d) => d
    None => abort("no such day")
  }
}

///|
test "the end of the day where he is, on a day the clocks change too" {
  let new_york = zone("America/New_York")
  // 23:30 in New York on the day before the clocks go forward, and that is the next day in UTC.
  let ordered = at_ms(1_772_944_200_000L)
  assert_eq(ordered.date(new_york), on(2026, 3, 7))
  assert_eq(ordered.date(zone("UTC")), on(2026, 3, 8))
  assert_eq(ordered.minute_of_day(new_york), 23L * 60L + 30L)
  assert_eq(ordered.weekday(new_york), Saturday)
  let start = ordered.date(new_york).plus_days(1L).at(0L, new_york)
  let end = ordered.date(new_york).plus_days(2L).at(0L, new_york)
  assert_eq(end.since(start), hours(23L))
}

///|
test "a time the clocks leave out is the first one after it, one they show twice the first of the two" {
  let new_york = zone("America/New_York")
  assert_eq(
    on(2026, 3, 8).at(2L * 60L + 30L, new_york).ms(),
    1_772_953_200_000L,
  )
  assert_eq(
    on(2026, 11, 1).at(1L * 60L + 30L, new_york).ms(),
    1_793_511_000_000L,
  )
  // A whole day was left out here.
  let apia = zone("Pacific/Apia")
  assert_eq(on(2011, 12, 30).at(720L, apia), on(2011, 12, 31).at(0L, apia))
}

///|
test "without an end there is none by the calendar either" {
  let tokyo = zone("Asia/Tokyo")
  let never = at_ms(9_223_372_036_854_775_807L)
  let day = never.date(tokyo)
  assert_eq(day.plus_days(1L).at(0L, tokyo), never)
  assert_eq(day.plus_days(-1L), day)
  assert_eq("\{day}", "forever")
  assert_true(on(9999, 12, 31) < day)
  assert_eq(on(1970, 1, 1).plus_days(day.number()), day)
  assert_eq(
    misused(() => ignore(day.weekday())),
    "forever has no day of the week",
  )
  assert_eq(
    misused(() => ignore(day.parts())),
    "forever has no year, month and day",
  )
  assert_eq(
    misused(() => ignore(never.minute_of_day(tokyo))),
    "forever has no time of day",
  )
  assert_eq(
    misused(() => ignore(never.weekday(tokyo))),
    "forever has no day of the week",
  )
}

///|
test "what has no answer in a decision ends it, and the zone is not repeated" {
  let lost = zone("Asia/Tokio")
  let none = "there is no time zone of this name"
  assert_eq(misused(() => ignore(at_ms(0L).date(lost))), none)
  assert_eq(misused(() => ignore(at_ms(0L).weekday(lost))), none)
  assert_eq(misused(() => ignore(at_ms(0L).minute_of_day(lost))), none)
  assert_eq(misused(() => ignore(on(2026, 1, 1).at(0L, lost))), none)
  let far = "the day is beyond the first or the last there is"
  let most = 9_223_372_036_854_775_807L
  assert_eq(misused(() => ignore(on(2026, 1, 1).plus_days(most))), far)
  assert_eq(misused(() => ignore(on(1970, 1, 1).plus_days(most))), far)
}

///|
test "a day and its parts" {
  let d = on(2026, 12, 25)
  assert_eq(d.parts(), (2026, 12, 25))
  assert_eq(d.weekday(), Friday)
  assert_eq(d.number(), 20_812L)
  assert_eq(on(1970, 1, 1).plus_days(20_812L), d)
  assert_eq("\{d}", "2026-12-25")
  assert_eq(Date::of(2026, 2, 30), None)
}

///|
test "a rule asks the same, and its plan tells what it comes to" {
  let host : Host[Plain, Plain] = { unit: (), }
  let there : Expr[Plain, Plain, Zone] = lit(zone("Asia/Tokyo"))
  let place : @plan.Ast = Lit(Of(Zone, Text("Asia/Tokyo")))
  let ty = (x : @plan.Ast) => x.type_of(_ => "")
  let day = host.now().date(there)
  assert_eq(day.ast, Apply(DateOf, [Now, place]))
  assert_eq(ty(day.ast), Some(Date))
  let weekday = host.now().weekday(there)
  assert_eq(weekday.ast, Apply(WeekdayOf, [Now, place]))
  let all : Array[Weekday] = [
    Monday,
    Tuesday,
    Wednesday,
    Thursday,
    Friday,
    Saturday,
    Sunday,
  ]
  assert_eq(ty(weekday.ast), Some(OneOf(all.map(w => Choice::text(w)))))
  let minute = host.now().minute_of_day(there)
  assert_eq(minute.ast, Apply(MinuteOfDay, [Now, place]))
  assert_eq(ty(minute.ast), Some(Int))
  let next = day.plus_days(lit(1L))
  assert_eq(next.ast, Apply(DaysAfter, [day.ast, Lit(Int(1L))]))
  assert_eq(ty(next.ast), Some(Date))
  let end = next.at(lit(0L), there)
  assert_eq(end.ast, Apply(MomentOf, [next.ast, Lit(Int(0L)), place]))
  assert_eq(ty(end.ast), Some(Time))
  // Days are earlier and later than one another, and the same or not.
  let first : Expr[Plain, Plain, Date] = lit(on(1970, 1, 2))
  assert_eq(first.ast, Lit(Of(Date, Int(1L))))
  ignore(day.less(first) & day.equals(first) & weekday.among([Monday]))
}

///|
test "a column takes a zone there is and a day there is" {
  assert_eq(there_and_back(date, on(1970, 1, 2)), "Int(1)")
  assert_eq(
    there_and_back(date, at_ms(@int64.MAX_VALUE).date(zone("UTC"))),
    "Int(106751991167)",
  )
  assert_eq(reads(date, Int(@int64.MAX_VALUE)), "no: a day")
  assert_eq(reads(date, Text("2026-01-01")), "no: a day")
  assert_eq(
    there_and_back(time_zone, zone("Asia/Tokyo")),
    "Text(\"Asia/Tokyo\")",
  )
  let wanted = "no: the IANA name of a time zone, as Asia/Tokyo"
  assert_true(time_zone.told(zone("Asia/Tokio")) is Err(_))
  assert_eq(reads(time_zone, Text("Asia/Tokio")), wanted)
  assert_eq(reads(time_zone, Int(1L)), wanted)
}
