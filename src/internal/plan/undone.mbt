///|
/// What was declared and this version of the framework does not do yet: where, and what it is. An
/// application with any of it cannot be opened, for it would start and leave that undone.
pub fn Program::undone(self : Program) -> Array[(String, String)] {
  let out : Array[(String, String)] = []
  self.expressions(x => {
    x.walk(part => {
      let what = match part {
        Apply(DateOf, _) => "the date of a moment (date_of)"
        Apply(WeekdayOf, _) => "the day of the week (weekday_of)"
        Apply(MinuteOfDay, _) => "the minute of the day (minute_of_day)"
        Apply(MomentOf, _) => "the moment of a day and a minute (moment_of)"
        _ => return
      }
      if !out.contains(("the calendar", what)) {
        out.push(("the calendar", what))
      }
    })
  })
  out
}
