// Proleptic Gregorian civil calendar and IANA TZif v2 local-time conversion.
//
// Timestamps are Unix epoch milliseconds (`Int64`), and calendar dates are
// Unix epoch days (`Int64`, with 1970-01-01 = 0).
//
// `MAX_TIMESTAMP_MS` (`Int64::max_value`, epoch day `MAX_EPOCH_DAY`) is the
// unbounded upper sentinel: adding days preserves `MAX_EPOCH_DAY`, converting
// it back to milliseconds yields `MAX_TIMESTAMP_MS`, and it has no civil date,
// day of week, or time of day.

///|
/// Structured error raised when a calendar or time-zone query has no valid result.
/// Messages never echo raw caller input (which may contain personal data).
pub(all) suberror CalendarError {
  CalendarError(String)
}

///|
/// Unbounded upper-bound sentinel timestamp in epoch milliseconds.
pub const MAX_TIMESTAMP_MS : Int64 = 9223372036854775807L

///|
/// Epoch day corresponding to `MAX_TIMESTAMP_MS` (unbounded upper sentinel).
pub const MAX_EPOCH_DAY : Int64 = 106751991167L

///|
/// Epoch day corresponding to the earliest representable `Int64` millisecond timestamp.
const MIN_EPOCH_DAY : Int64 = -106751991168L

///|
const SECONDS_PER_DAY : Int64 = 86_400L

///|
/// Canonical lowercase weekday names indexed from Monday (`0`) to Sunday (`6`).
pub let weekdays : ReadOnlyArray[String] = [
  "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday",
]

///|
/// Euclidean floor division rounding toward negative infinity.
fn floor_div(a : Int64, by : Int64) -> Int64 {
  let q = a / by
  if a % by < 0L {
    q - 1L
  } else {
    q
  }
}

///|
/// Returns whether `epoch_day` lies within the representable `[MIN_EPOCH_DAY, MAX_EPOCH_DAY]` range.
pub fn is_valid_epoch_day(epoch_day : Int64) -> Bool {
  epoch_day is (MIN_EPOCH_DAY..<=MAX_EPOCH_DAY)
}

///|
fn require_epoch_day(epoch_day : Int64) -> Int64 raise CalendarError {
  guard is_valid_epoch_day(epoch_day) else {
    raise CalendarError("epoch day is out of valid range")
  }
  epoch_day
}

///|
/// Adds `delta_days` to `epoch_day`. Preserves `MAX_EPOCH_DAY` as an absorbing upper sentinel.
pub fn add_days(
  epoch_day : Int64,
  delta_days : Int64,
) -> Int64 raise CalendarError {
  if epoch_day == MAX_EPOCH_DAY {
    return MAX_EPOCH_DAY
  }
  guard delta_days >= MIN_EPOCH_DAY - epoch_day &&
    delta_days <= MAX_EPOCH_DAY - epoch_day else {
    raise CalendarError("epoch day is out of valid range")
  }
  epoch_day + delta_days
}

///|
/// Returns the zero-based weekday index (`0 = monday .. 6 = sunday`) for `epoch_day`.
pub fn weekday(epoch_day : Int64) -> Int32 raise CalendarError {
  guard require_epoch_day(epoch_day) < MAX_EPOCH_DAY else {
    raise CalendarError("unbounded timestamp has no day of week")
  }
  // 1970-01-01 was Thursday (index 3).
  let i = (epoch_day + 3L) % 7L
  (if i < 0L { i + 7L } else { i }).to_int()
}

///|
/// Converts `epoch_day` into proleptic Gregorian `(year, month, day)`.
pub fn civil_date_from_epoch_day(
  epoch_day : Int64,
) -> (Int32, Int32, Int32) raise CalendarError {
  guard require_epoch_day(epoch_day) < MAX_EPOCH_DAY else {
    raise CalendarError("unbounded timestamp has no civil date")
  }
  epoch_day_to_civil(epoch_day)
}

///|
/// Howard Hinnant's civil-from-days algorithm using March-anchored 400-year eras.
fn epoch_day_to_civil(epoch_day : Int64) -> (Int32, Int32, Int32) {
  let z = epoch_day + 719468L
  let era = floor_div(z, 146097L)
  let doe = z - era * 146097L
  let yoe = (doe - doe / 1460L + doe / 36524L - doe / 146096L) / 365L
  let doy = doe - (365L * yoe + yoe / 4L - yoe / 100L)
  let mp = (5L * doy + 2L) / 153L
  let month = if mp < 10L { mp + 3L } else { mp - 9L }
  let year = yoe + era * 400L + (if month <= 2L { 1L } else { 0L })
  (year.to_int(), month.to_int(), (doy - (153L * mp + 2L) / 5L + 1L).to_int())
}

///|
/// Returns the epoch day of the first day of `(year, month)` (`month` in `1..=12`).
fn first_day_of_month(year : Int64, month : Int32) -> Int64 {
  let y = if month <= 2 { year - 1L } else { year }
  let era = floor_div(y, 400L)
  let yoe = y - era * 400L
  let mp = (if month > 2 { month - 3 } else { month + 9 }).to_int64()
  let doy = (153L * mp + 2L) / 5L
  era * 146097L + yoe * 365L + yoe / 4L - yoe / 100L + doy - 719468L
}

///|
/// Converts a proleptic Gregorian `(year, month, day)` to its Unix epoch day,
/// or returns `None` for nonexistent dates (e.g., February 30) or out-of-range years.
pub fn epoch_day_from_civil(year : Int32, month : Int32, day : Int32) -> Int64? {
  guard month is (1..<=12) && day is (1..<=31) else { return None }
  let at = first_day_of_month(year.to_int64(), month) + day.to_int64() - 1L
  if is_valid_epoch_day(at) && epoch_day_to_civil(at) == (year, month, day) {
    Some(at)
  } else {
    None
  }
}

///|
/// Formats `epoch_day` as ISO-8601 `YYYY-MM-DD` (extended sign for years `< 0` or `> 9999`),
/// or `"infinity"` for `MAX_EPOCH_DAY`.
pub fn format_epoch_day(epoch_day : Int64) -> String {
  if epoch_day == MAX_EPOCH_DAY {
    return "infinity"
  }
  let (year, month, date) = epoch_day_to_civil(epoch_day)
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
/// Returns the local Unix epoch day observed at `timestamp_ms` in IANA time zone `zone`.
pub fn epoch_day_at(
  timestamp_ms : Int64,
  zone : String,
) -> Int64 raise CalendarError {
  let local_sec = local_epoch_seconds(timestamp_ms, zone)
  if timestamp_ms == MAX_TIMESTAMP_MS {
    MAX_EPOCH_DAY
  } else {
    floor_div(local_sec, SECONDS_PER_DAY)
  }
}

///|
/// Returns the local weekday index (`0 = monday .. 6 = sunday`) at `timestamp_ms` in `zone`.
pub fn weekday_at(
  timestamp_ms : Int64,
  zone : String,
) -> Int32 raise CalendarError {
  weekday(epoch_day_at(timestamp_ms, zone))
}

///|
/// Returns the local minute of day (`0..1439`) at `timestamp_ms` in `zone`.
pub fn minute_of_day(
  timestamp_ms : Int64,
  zone : String,
) -> Int64 raise CalendarError {
  let local_sec = local_epoch_seconds(timestamp_ms, zone)
  guard timestamp_ms != MAX_TIMESTAMP_MS else {
    raise CalendarError("unbounded timestamp has no time of day")
  }
  (local_sec - floor_div(local_sec, SECONDS_PER_DAY) * SECONDS_PER_DAY) / 60L
}

///|
/// Resolves local `(epoch_day, minute)` in `zone` to UTC epoch milliseconds.
/// Across a spring-forward DST gap, returns the first valid instant after the gap;
/// across a fall-back DST overlap, returns the earlier occurrence.
pub fn timestamp_ms_at(
  epoch_day : Int64,
  minute : Int64,
  zone : String,
) -> Int64 raise CalendarError {
  let tz = TimeZone::lookup(zone)
  guard minute is (0L..<1440L) else {
    raise CalendarError(
      "minute of day must be in range 0..1439; use minute 0 of the next day for midnight",
    )
  }
  if require_epoch_day(epoch_day) == MAX_EPOCH_DAY {
    return MAX_TIMESTAMP_MS
  }
  let second = tz.resolve_local_second(
    epoch_day * SECONDS_PER_DAY + minute * 60L,
  )
  guard second >= floor_div(-MAX_TIMESTAMP_MS - 1L, 1000L) + 1L else {
    raise CalendarError("timestamp is before minimum representable instant")
  }
  if second > MAX_TIMESTAMP_MS / 1000L {
    MAX_TIMESTAMP_MS
  } else {
    second * 1000L
  }
}

///|
/// Converts UTC epoch milliseconds to local wall-clock seconds since 1970-01-01T00:00:00.
fn local_epoch_seconds(
  timestamp_ms : Int64,
  zone : String,
) -> Int64 raise CalendarError {
  let second = floor_div(timestamp_ms, 1000L)
  second + TimeZone::lookup(zone).transitions_between(second, second)[0].1
}
