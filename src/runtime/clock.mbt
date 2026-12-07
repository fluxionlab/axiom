///|
/// Injectable clock abstraction (Unix Epoch milliseconds) for deterministic runtime tests.
pub(open) trait Clock {
  fn now_ms(Self) -> Int64
}

///|
/// Deterministic manual clock for unit and integration testing.
pub struct ManualClock {
  priv mut current_ms : Int64
}

///|
pub fn ManualClock::new(initial_ms~ : Int64 = 0L) -> ManualClock {
  { current_ms: initial_ms, }
}

///|
pub fn ManualClock::advance(self : ManualClock, delta_ms : Int64) -> Unit {
  self.current_ms = self.current_ms + delta_ms
}

///|
pub fn ManualClock::set(self : ManualClock, ms : Int64) -> Unit {
  self.current_ms = ms
}

///|
pub impl Clock for ManualClock with fn now_ms(self) {
  self.current_ms
}

///|
/// Wall-clock implementation backed by the platform epoch clock in `@driver`.
pub struct SystemClock {
  priv _marker : Unit
}

///|
pub fn SystemClock::new() -> SystemClock {
  { _marker: (), }
}

///|
pub impl Clock for SystemClock with fn now_ms(_self) {
  @driver.current_time_ms()
}
