///|
/// How far the clocks of a place are ahead of UTC, in seconds, at every time.
priv struct Zone {
  /// Every offset it has had, the one before the first change first.
  offsets : Array[Int32]
  /// The changes in the order of time, seven characters each: six are the second it happens, one is the
  /// place in `offsets` of what holds from then on.
  changes : String
  /// How it goes on after the last of these. None where nothing changes any more.
  rule : Rule?
}

///|
/// Two changes in every year.
priv struct Rule {
  standard : Int32
  summer : Int32
  start : DayOfYear
  end : DayOfYear
}

///|
/// Such a weekday of a month, the first to the fourth or the last (5), Sunday being 0, and a second of
/// it by the clocks as they were before the change. It may lie outside of that day.
priv struct DayOfYear {
  month : Int32
  week : Int32
  weekday : Int32
  second : Int32
}

///|
const WIDTH : Int32 = 7

///|
/// What is taken from a second as it is written, so that none is below zero.
const BIAS : Int64 = 0x8_0000_0000L

///|
/// Whether there is a time zone of this name. Capitals count.
pub fn is_zone(name : String) -> Bool {
  zones.contains(name) || links.contains(name)
}

///|
/// The zone this is only another name of.
pub fn other_name_of(name : String) -> String? {
  links.get(name)
}

///|
fn Zone::named(name : String) -> Zone raise NoAnswer {
  match zones.get(links.get(name).unwrap_or(name)) {
    Some(zone) => zone
    None => raise NoAnswer("there is no time zone of this name")
  }
}

///|
/// The digits follow one another from `0` on, but for the backslash.
fn Zone::digit(self : Zone, at : Int32) -> Int32 {
  let c = self.changes.code_unit_at(at).to_int()
  if c > 0x5C {
    c - 0x31
  } else {
    c - 0x30
  }
}

///|
/// The change at this place: the second, and the offset from then on.
fn Zone::change(self : Zone, i : Int32) -> (Int64, Int64) {
  let at = i * WIDTH
  let mut second = 0L
  for k in 0..<(WIDTH - 1) {
    second = second * 64L + self.digit(at + k).to_int64()
  }
  (second - BIAS, self.offsets[self.digit(at + WIDTH - 1)].to_int64())
}

///|
/// The offset at `from`, told with `from` itself, and the changes after it up to and with `to`.
fn Zone::between(
  self : Zone,
  from : Int64,
  to : Int64,
) -> Array[(Int64, Int64)] {
  let count = self.changes.length() / WIDTH
  // The first change after `from`.
  let mut low = 0
  let mut high = count
  while low < high {
    let middle = (low + high) / 2
    if self.change(middle).0 <= from {
      low = middle + 1
    } else {
      high = middle
    }
  }
  let out = [
    (
      from,
      if low == 0 {
        self.offsets[0].to_int64()
      } else {
        self.change(low - 1).1
      },
    ),
  ]
  let take = (x : (Int64, Int64)) => {
    if x.0 <= from {
      out[0] = (from, x.1)
    } else if x.0 <= to {
      out.push(x)
    }
  }
  for i in low..<count {
    let x = self.change(i)
    if x.0 > to {
      return out
    }
    take(x)
  }
  if self.rule is Some(rule) {
    let last = if count == 0 { from } else { self.change(count - 1).0 }
    // The change that holds at `from` may be of the year before.
    for year in (year_of(from) - 1L)..<=(year_of(to) + 1L) {
      for x in rule.of_year(year) {
        if count == 0 || x.0 > last {
          take(x)
        }
      }
    }
  }
  out
}

///|
fn year_of(second : Int64) -> Int64 {
  civil(floor(second, SECONDS_OF_DAY)).0.to_int64()
}

///|
/// The changes of a year in the order of time. South of the equator the summer ends first.
fn Rule::of_year(self : Rule, year : Int64) -> Array[(Int64, Int64)] {
  let start = (
    self.start.of_year(year) - self.standard.to_int64(),
    self.summer.to_int64(),
  )
  let end = (
    self.end.of_year(year) - self.summer.to_int64(),
    self.standard.to_int64(),
  )
  if start.0 < end.0 {
    [start, end]
  } else {
    [end, start]
  }
}

///|
/// In that year, as the clocks show it.
fn DayOfYear::of_year(self : DayOfYear, year : Int64) -> Int64 {
  let first = first_of(year, self.month)
  // The first of 1970 was a Thursday.
  let weekday = first + 4L - floor(first + 4L, 7L) * 7L
  let ahead = self.weekday.to_int64() - weekday
  let mut day = first +
    (if ahead < 0L { ahead + 7L } else { ahead }) +
    7L * (self.week - 1).to_int64()
  let next = if self.month == 12 {
    first_of(year + 1L, 1)
  } else {
    first_of(year, self.month + 1)
  }
  if day >= next {
    day -= 7L
  }
  day * SECONDS_OF_DAY + self.second.to_int64()
}

///|
/// The first second at which the clocks show this or, where they never do, more than this.
fn Zone::first_at(self : Zone, shown : Int64) -> Int64 {
  // No place is two days away from UTC.
  let parts = self.between(
    shown - 2L * SECONDS_OF_DAY,
    shown + 2L * SECONDS_OF_DAY,
  )
  for i, part in parts {
    let (from, offset) = part
    let at = shown - offset
    if i + 1 == parts.length() || at < parts[i + 1].0 {
      return if at < from { from } else { at }
    }
  }
  abort("a zone without an offset")
}
