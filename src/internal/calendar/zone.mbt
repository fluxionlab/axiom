///|
/// Compact TZif v2 representation of a single IANA time zone.
priv struct TimeZone {
  /// Distinct UTC offsets in seconds; index 0 applies prior to the first transition.
  offsets : Array[Int32]
  /// Packed transition table: 7 base-64-encoded bytes per transition (6 bytes timestamp + 1 byte offset index).
  transitions : String
  /// POSIX TZ rule governing annual DST transitions after the final explicit transition.
  dst_rule : DstRule?
}

///|
/// Annual POSIX M-format daylight saving time rule.
priv struct DstRule {
  standard : Int32
  daylight : Int32
  start : MonthlyRuleDate
  end : MonthlyRuleDate
}

///|
/// POSIX `Mm.w.d/t` rule descriptor: week `1..4` or last (`5`), weekday `0` (Sunday) to `6` (Saturday),
/// and transition time in local pre-transition seconds.
priv struct MonthlyRuleDate {
  month : Int32
  week : Int32
  weekday : Int32
  second : Int32
}

///|
const TRANSITION_RECORD_WIDTH : Int32 = 7

///|
/// Bias added to transition epoch seconds so packed 36-bit unsigned timestamps are non-negative.
const TRANSITION_BIAS : Int64 = 0x8_0000_0000L

///|
/// Returns whether `name` is a known canonical IANA time zone or alias (case-sensitive).
pub fn is_valid_zone(name : String) -> Bool {
  tzdb_zones.contains(name) || tzdb_aliases.contains(name)
}

///|
/// Returns the canonical IANA zone name if `name` is a zone alias, or `None` otherwise.
pub fn canonical_zone_of(name : String) -> String? {
  tzdb_aliases.get(name)
}

///|
fn TimeZone::lookup(name : String) -> TimeZone raise CalendarError {
  match tzdb_zones.get(tzdb_aliases.get(name).unwrap_or(name)) {
    Some(tz) => tz
    None => raise CalendarError("unknown IANA time zone")
  }
}

///|
/// Decodes one 6-bit digit from the packed ASCII alphabet starting at `'0'` (skipping `'\\'`).
fn TimeZone::decode_digit(self : TimeZone, at : Int32) -> Int32 {
  let c = self.transitions.code_unit_at(at).to_int()
  if c > 0x5C {
    c - 0x31
  } else {
    c - 0x30
  }
}

///|
/// Decodes transition entry `i` into `(utc_epoch_second, new_utc_offset_seconds)`.
fn TimeZone::transition_at(self : TimeZone, i : Int32) -> (Int64, Int64) {
  let at = i * TRANSITION_RECORD_WIDTH
  let mut second = 0L
  for k in 0..<(TRANSITION_RECORD_WIDTH - 1) {
    second = second * 64L + self.decode_digit(at + k).to_int64()
  }
  (
    second - TRANSITION_BIAS,
    self.offsets[self.decode_digit(at + TRANSITION_RECORD_WIDTH - 1)].to_int64(),
  )
}

///|
/// Returns the active UTC offset at `from_sec` followed by all transitions in `(from_sec, to_sec]`.
fn TimeZone::transitions_between(
  self : TimeZone,
  from_sec : Int64,
  to_sec : Int64,
) -> Array[(Int64, Int64)] {
  let count = self.transitions.length() / TRANSITION_RECORD_WIDTH
  let mut low = 0
  let mut high = count
  while low < high {
    let middle = (low + high) / 2
    if self.transition_at(middle).0 <= from_sec {
      low = middle + 1
    } else {
      high = middle
    }
  }
  let out = [
    (
      from_sec,
      if low == 0 {
        self.offsets[0].to_int64()
      } else {
        self.transition_at(low - 1).1
      },
    ),
  ]
  let apply = (entry : (Int64, Int64)) => {
    if entry.0 <= from_sec {
      out[0] = (from_sec, entry.1)
    } else if entry.0 <= to_sec {
      out.push(entry)
    }
  }
  for i in low..<count {
    let entry = self.transition_at(i)
    if entry.0 > to_sec {
      return out
    }
    apply(entry)
  }
  if self.dst_rule is Some(rule) {
    let last_explicit = if count == 0 {
      from_sec
    } else {
      self.transition_at(count - 1).0
    }
    for
      year in (year_of_epoch_second(from_sec) - 1L)..<=(year_of_epoch_second(
        to_sec,
      ) +
      1L) {
      for entry in rule.transitions_for_year(year) {
        if count == 0 || entry.0 > last_explicit {
          apply(entry)
        }
      }
    }
  }
  out
}

///|
fn year_of_epoch_second(second : Int64) -> Int64 {
  epoch_day_to_civil(floor_div(second, SECONDS_PER_DAY)).0.to_int64()
}

///|
/// Computes the two chronological UTC transition timestamps for `year`.
fn DstRule::transitions_for_year(
  self : DstRule,
  year : Int64,
) -> Array[(Int64, Int64)] {
  let start = (
    self.start.local_second_in_year(year) - self.standard.to_int64(),
    self.daylight.to_int64(),
  )
  let end = (
    self.end.local_second_in_year(year) - self.daylight.to_int64(),
    self.standard.to_int64(),
  )
  if start.0 < end.0 {
    [start, end]
  } else {
    [end, start]
  }
}

///|
/// Computes the local pre-transition wall-clock epoch second for `year`.
fn MonthlyRuleDate::local_second_in_year(
  self : MonthlyRuleDate,
  year : Int64,
) -> Int64 {
  let first = first_day_of_month(year, self.month)
  // 1970-01-01 was Thursday (weekday 4 with Sunday = 0).
  let weekday = first + 4L - floor_div(first + 4L, 7L) * 7L
  let ahead = self.weekday.to_int64() - weekday
  let mut day = first +
    (if ahead < 0L { ahead + 7L } else { ahead }) +
    7L * (self.week - 1).to_int64()
  let next_month = if self.month == 12 {
    first_day_of_month(year + 1L, 1)
  } else {
    first_day_of_month(year, self.month + 1)
  }
  if day >= next_month {
    day -= 7L
  }
  day * SECONDS_PER_DAY + self.second.to_int64()
}

///|
/// Resolves a local wall-clock epoch second to the earliest matching UTC second
/// (or the first UTC second immediately following a spring-forward gap).
fn TimeZone::resolve_local_second(self : TimeZone, local_sec : Int64) -> Int64 {
  let intervals = self.transitions_between(
    local_sec - 2L * SECONDS_PER_DAY,
    local_sec + 2L * SECONDS_PER_DAY,
  )
  for i, interval in intervals {
    let (start_utc, offset) = interval
    let candidate_utc = local_sec - offset
    if i + 1 == intervals.length() || candidate_utc < intervals[i + 1].0 {
      return if candidate_utc < start_utc { start_utc } else { candidate_utc }
    }
  }
  abort("time zone interval table is unexpectedly empty")
}
