// A moment is told in milliseconds and a day in days, both since the first of 1970.
//
// Later than any moment is `FOREVER`, which stands for no end. The day of it is `LAST`, and it is no day
// among others: however many days are added to it or taken away it stays, any time of it is `FOREVER`
// again, and it has neither a day of the week nor a date to be told as.

///|
/// There is no answer.
pub(all) suberror NoAnswer {
  /// Why. It never repeats what was given: that may be personal data.
  NoAnswer(String)
}

///|
const FOREVER : Int64 = 9223372036854775807L

///|
/// The day `FOREVER` is on.
pub const LAST : Int64 = 106751991167L

///|
/// The day the first moment there is falls on.
const FIRST : Int64 = -106751991168L

///|
const SECONDS_OF_DAY : Int64 = 86_400L

///|
/// The names of the days of the week, as they are stored, Monday first.
pub let weekdays : ReadOnlyArray[String] = [
  "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday",
]

///|
/// Rounded towards the past.
fn floor(a : Int64, by : Int64) -> Int64 {
  let q = a / by
  if a % by < 0L {
    q - 1L
  } else {
    q
  }
}

///|
/// Whether there is such a day: some moment falls on it.
pub fn is_day(day : Int64) -> Bool {
  day is (FIRST..<=LAST)
}

///|
fn a_day(day : Int64) -> Int64 raise NoAnswer {
  guard is_day(day) else {
    raise NoAnswer("the day is beyond the first or the last there is")
  }
  day
}

///|
/// The day so many days after it.
pub fn plus_days(day : Int64, n : Int64) -> Int64 raise NoAnswer {
  if day == LAST {
    return LAST
  }
  // Neither side can wrap: a day is far from the ends of an `Int64`.
  guard n >= FIRST - day && n <= LAST - day else {
    raise NoAnswer("the day is beyond the first or the last there is")
  }
  day + n
}

///|
/// Which day of the week it is, by its place in `weekdays`.
pub fn weekday(day : Int64) -> Int32 raise NoAnswer {
  guard a_day(day) < LAST else {
    raise NoAnswer("forever has no day of the week")
  }
  // The first of 1970 was a Thursday.
  let i = (day + 3L) % 7L
  (if i < 0L { i + 7L } else { i }).to_int()
}

///|
/// Year, month and day of the month. The calendar of today is reckoned back to all times.
pub fn parts(day : Int64) -> (Int32, Int32, Int32) raise NoAnswer {
  guard a_day(day) < LAST else {
    raise NoAnswer("forever has no year, month and day")
  }
  civil(day)
}

///|
fn civil(day : Int64) -> (Int32, Int32, Int32) {
  // Years are counted from March on, so that the day that is there every four years comes last.
  let z = day + 719468L
  let era = floor(z, 146097L)
  let doe = z - era * 146097L
  let yoe = (doe - doe / 1460L + doe / 36524L - doe / 146096L) / 365L
  let doy = doe - (365L * yoe + yoe / 4L - yoe / 100L)
  let mp = (5L * doy + 2L) / 153L
  let month = if mp < 10L { mp + 3L } else { mp - 9L }
  let year = yoe + era * 400L + (if month <= 2L { 1L } else { 0L })
  (year.to_int(), month.to_int(), (doy - (153L * mp + 2L) / 5L + 1L).to_int())
}

///|
/// The first day of a month of a year, `month` from 1 to 12.
fn first_of(year : Int64, month : Int32) -> Int64 {
  let y = if month <= 2 { year - 1L } else { year }
  let era = floor(y, 400L)
  let yoe = y - era * 400L
  let mp = (if month > 2 { month - 3 } else { month + 9 }).to_int64()
  let doy = (153L * mp + 2L) / 5L
  era * 146097L + yoe * 365L + yoe / 4L - yoe / 100L + doy - 719468L
}

///|
/// None where there is no such day, as the thirtieth of February.
pub fn day_of_civil(year : Int32, month : Int32, day : Int32) -> Int64? {
  guard month is (1..<=12) && day is (1..<=31) else { return None }
  let at = first_of(year.to_int64(), month) + day.to_int64() - 1L
  if is_day(at) && civil(at) == (year, month, day) {
    Some(at)
  } else {
    None
  }
}

///|
/// As it is written: 2026-03-08. A year before 1 or after 9999 has a sign and as many digits as it needs.
pub fn day_text(day : Int64) -> String {
  if day == LAST {
    return "forever"
  }
  let (year, month, date) = civil(day)
  let digits = (n : Int32, width : Int32) => n.to_string().pad_start(width, '0')
  let y = if year > 9999 {
    "+\{year}"
  } else if year < 0 {
    "-\{digits(-year, 4)}"
  } else {
    digits(year, 4)
  }
  "\{y}-\{digits(month, 2)}-\{digits(date, 2)}"
}

///|
/// The day it is there at this moment.
pub fn date(ms : Int64, zone : String) -> Int64 raise NoAnswer {
  let there = clock(ms, zone)
  if ms == FOREVER {
    LAST
  } else {
    // The first moment and the last are far enough from midnight that no zone is on another day.
    floor(there, SECONDS_OF_DAY)
  }
}

///|
/// The day of the week it is there, by its place in `weekdays`.
pub fn weekday_at(ms : Int64, zone : String) -> Int32 raise NoAnswer {
  weekday(date(ms, zone))
}

///|
/// How many minutes of the day the clocks there show, 0 to 1439. Where they once were some seconds off,
/// the minute that has begun.
pub fn minute_of_day(ms : Int64, zone : String) -> Int64 raise NoAnswer {
  let there = clock(ms, zone)
  guard ms != FOREVER else { raise NoAnswer("forever has no time of day") }
  (there - floor(there, SECONDS_OF_DAY) * SECONDS_OF_DAY) / 60L
}

///|
/// The moment the clocks there show this minute of this day. Where they are put forward and never show
/// it, the first moment after the gap; where they are put back and show it twice, the first of the two.
pub fn moment(
  day : Int64,
  minute : Int64,
  zone : String,
) -> Int64 raise NoAnswer {
  let zone = Zone::named(zone)
  guard minute is (0L..<1440L) else {
    raise NoAnswer(
      "a minute of a day is 0 to 1439: for the end of a day take minute 0 of the next one",
    )
  }
  if a_day(day) == LAST {
    return FOREVER
  }
  let second = zone.first_at(day * SECONDS_OF_DAY + minute * 60L)
  guard second >= floor(-FOREVER - 1L, 1000L) + 1L else {
    raise NoAnswer("the moment is before the first there is")
  }
  if second > FOREVER / 1000L {
    FOREVER
  } else {
    second * 1000L
  }
}

///|
/// What the clocks there show, as the seconds since they showed the start of 1970.
fn clock(ms : Int64, zone : String) -> Int64 raise NoAnswer {
  let second = floor(ms, 1000L)
  second + Zone::named(zone).between(second, second)[0].1
}
