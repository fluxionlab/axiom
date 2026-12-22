// The key under which a durable timer that a computation sets is stored. It
// names the computation, the timer and the host, and gives them back, so that
// no two timers share a key whatever characters the three contain.

///|
/// Marks a key of a timer set by a computation. No trigger the framework makes
/// for a declared trigger or an external process has a key that starts with it.
let computation_timer_marker : String = "computation_timer:"

///|
/// What names the timer of a computation. `name` tells the timers apart that a
/// computation keeps on one host; `None` is not the empty name. `host_id` is
/// `None` for a timer on no record.
#derive(Eq, Debug)
pub(all) struct ComputationTimer {
  computation_id : String
  name : String?
  host_id : String?
}

///|
/// Behind the marker come the computation, the name and the host, each present
/// or not (`1:` or `0:`), the first two behind their lengths.
pub fn ComputationTimer::key(self : ComputationTimer) -> String {
  let part = fn(text : String) {
    let text = escape_key_part(text)
    text.length().to_string() + ":" + text + ":"
  }
  computation_timer_marker +
  part(self.computation_id) +
  (match self.name {
    Some(name) => "1:" + part(name)
    None => "0:"
  }) +
  (match self.host_id {
    Some(host_id) => "1:" + escape_key_part(host_id)
    None => "0:"
  })
}

///|
/// The timer `key` was built from; `None` when `ComputationTimer::key` gives no
/// such key.
pub fn ComputationTimer::from_key(key : String) -> ComputationTimer? {
  guard key.has_prefix(computation_timer_marker) else { return None }
  guard read_key_part(key, computation_timer_marker.length())
    is Some((computation_id, after_id)) else {
    return None
  }
  let (name, after_name) : (String?, Int32) = match
    read_key_number(key, after_id) {
    Some((0, next)) => (None, next)
    Some((1, start)) =>
      match read_key_part(key, start) {
        Some((name, next)) => (Some(name), next)
        None => return None
      }
    _ => return None
  }
  let host_id : String? = match read_key_number(key, after_name) {
    Some((0, _)) => None
    Some((1, start)) =>
      match unescape_key_part(key.unsafe_substring(start~, end=key.length())) {
        Some(host_id) => Some(host_id)
        None => return None
      }
    _ => return None
  }
  // One spelling only, as for a key of computation state.
  let timer = ComputationTimer::{ computation_id, name, host_id, }
  if timer.key() == key {
    Some(timer)
  } else {
    None
  }
}

///|
/// SQL that holds for the rows whose text in `column_sql` begins like no key of
/// a computation's timer.
pub fn not_computation_timer_sql(column_sql : String) -> String {
  "substr(" +
  column_sql +
  ", 1, " +
  computation_timer_marker.length().to_string() +
  ") <> '" +
  computation_timer_marker +
  "'"
}
