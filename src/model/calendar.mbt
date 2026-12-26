// Days, and what the clocks show somewhere. A time zone is always named: the same moment is two days in
// two places. The rules of the zones come with the framework, so every machine answers the same.
//
// Where the clocks are put forward and a time of day is left out, the first moment after it counts;
// where they are put back and show one twice, the first of the two. The day of `forever()` is the last
// one: days added to it or taken away leave it as it is, any time of it is forever again, and what else is
// asked of it has no answer.

///|
/// A time zone by its IANA name, as `Asia/Tokyo`.
#derive(Eq, Debug)
pub struct Zone {
  priv name : String
}

///|
/// Whether there is such a zone is asked where it is used: when the application is opened of one that is
/// written into a declaration, and in a decision when it gets there.
pub fn zone(name : String) -> Zone {
  { name, }
}

///|
/// A column with the name of a time zone, as each shop has its own.
pub let time_zone : Type[Zone] = {
  plan: Zone,
  enc: z => Text(a_zone(z.name)),
  dec: v => {
    guard v is Text(name) else { raise BadValue(zone_wanted) }
    { name: a_zone(name), }
  },
}

///|
let zone_wanted : String = "the IANA name of a time zone, as Asia/Tokyo"

///|
fn a_zone(name : String) -> String raise BadValue {
  if !@calendar.is_zone(name) {
    raise BadValue(zone_wanted)
  }
  name
}

///|
/// A day of the calendar, without a time of day and without a place.
#derive(Eq, Compare, Debug)
pub struct Date {
  /// The days since the first of 1970.
  priv days : Int64
}

///|
pub let date : Type[Date] = {
  plan: Date,
  enc: d => Int(d.days),
  dec: v => {
    if v is Int(days) && @calendar.is_day(days) {
      { days, }
    } else {
      raise BadValue("a day")
    }
  },
}

///|
/// 2026-03-08.
pub impl Show for Date with fn output(self, logger) {
  logger.write_string(@calendar.day_text(self.days))
}

///|
#derive(Eq, Debug)
pub(all) enum Weekday {
  Monday
  Tuesday
  Wednesday
  Thursday
  Friday
  Saturday
  Sunday
}

///|
let weekdays : ReadOnlyArray[Weekday] = [
  Monday,
  Tuesday,
  Wednesday,
  Thursday,
  Friday,
  Saturday,
  Sunday,
]

///|
pub impl Choice for Weekday with fn text(self) {
  let place = match self {
    Monday => 0
    Tuesday => 1
    Wednesday => 2
    Thursday => 3
    Friday => 4
    Saturday => 5
    Sunday => 6
  }
  @calendar.weekdays[place]
}

///|
/// What has no answer ends the dispatch, as a number that is too large does.
fn[T] or_misused(answer : () -> T raise @calendar.NoAnswer) -> T raise {
  answer() catch {
    NoAnswer(why) => raise @code.Misused(why)
  }
}

///|
/// Year, month and day of the month. None where there is no such day, as the thirtieth of February.
pub fn Date::of(year : Int32, month : Int32, day : Int32) -> Date? {
  @calendar.day_of_civil(year, month, day).map(days => { days, })
}

///|
/// Year, month and day of the month.
pub fn Date::parts(self : Date) -> (Int32, Int32, Int32) raise {
  or_misused(() => @calendar.parts(self.days))
}

///|
pub fn Date::weekday(self : Date) -> Weekday raise {
  or_misused(() => weekdays[@calendar.weekday(self.days)])
}

///|
/// The day `n` days later, or earlier where `n` is below zero.
pub fn Date::plus_days(self : Date, n : Int64) -> Date raise {
  or_misused(() => { days: @calendar.plus_days(self.days, n), })
}

///|
/// The moment the clocks there show this minute of the day, 0 to 1439. The end of a day is minute 0 of
/// the next one: a day is not 24 hours long everywhere.
pub fn Date::at(self : Date, minute : Int64, zone : Zone) -> Time raise {
  or_misused(() => { ms: @calendar.moment(self.days, minute, zone.name), })
}

///|
/// The days since the first of 1970.
pub fn Date::number(self : Date) -> Int64 {
  self.days
}

///|
/// The day so many days after the first of 1970.
pub fn day_number(n : Int64) -> Date raise {
  or_misused(() => { days: @calendar.plus_days(0L, n), })
}

///|
/// The day it is there at this moment.
pub fn Time::date(self : Time, zone : Zone) -> Date raise {
  or_misused(() => { days: @calendar.date(self.ms, zone.name), })
}

///|
/// How many minutes of the day the clocks there show: 0 to 1439.
pub fn Time::minute_of_day(self : Time, zone : Zone) -> Int64 raise {
  or_misused(() => @calendar.minute_of_day(self.ms, zone.name))
}

///|
pub fn Time::weekday(self : Time, zone : Zone) -> Weekday raise {
  or_misused(() => weekdays[@calendar.weekday_at(self.ms, zone.name)])
}

///|
pub impl Literal for Zone with fn literal(self) {
  Of(Zone, Text(self.name))
}

///|
pub impl Literal for Date with fn literal(self) {
  Of(Date, Int(self.days))
}

///|
pub impl Ordered for Date

///|
pub impl Same for Date

///|
/// In a rule: the day it is there at this moment.
pub fn[H, V] Expr::date(
  self : Expr[H, V, Time],
  zone : Expr[H, V, Zone],
) -> Expr[H, V, Date] {
  two(DateOf, self, zone)
}

///|
pub fn[H, V] Expr::weekday(
  self : Expr[H, V, Time],
  zone : Expr[H, V, Zone],
) -> Expr[H, V, Weekday] {
  two(WeekdayOf, self, zone)
}

///|
/// How many minutes of the day the clocks there show: 0 to 1439.
pub fn[H, V] Expr::minute_of_day(
  self : Expr[H, V, Time],
  zone : Expr[H, V, Zone],
) -> Expr[H, V, Int64] {
  two(MinuteOfDay, self, zone)
}

///|
pub fn[H, V] Expr::plus_days(
  self : Expr[H, V, Date],
  n : Expr[H, V, Int64],
) -> Expr[H, V, Date] {
  two(DaysAfter, self, n)
}

///|
/// The moment the clocks there show this minute of the day, as `Date::at`.
pub fn[H, V] Expr::at(
  self : Expr[H, V, Date],
  minute : Expr[H, V, Int64],
  zone : Expr[H, V, Zone],
) -> Expr[H, V, Time] {
  { ast: Apply(MomentOf, [self.ast, minute.ast, zone.ast]), }
}
