///|
/// Structured telemetry event delivered to `TelemetrySink` when an interaction or
/// event source compiles with `plan.emit_telemetry == true`
/// (`EventPersistence::TelemetryStream`, `D-06`, `C03-04`).
/// All `@secret` payload items are redacted prior to emission.
#derive(Eq, Debug)
pub(all) struct TelemetryEvent {
  interaction_name : String
  is_event_source : Bool
  event_id : String
  user_id : String?
  payload_json : String
  read_only : Bool
  result_count : Int32
  mutation_count : Int32
  occurred_at_ms : Int64
}

///|
/// Pluggable sink trait receiving `TelemetryEvent`s emitted by `EventPersistence::TelemetryStream`
/// interactions and event sources (`D-06`, `C03-04`).
/// Errors raised by `emit` are isolated by `Controller` and never roll back committed transactions.
pub(open) trait TelemetrySink {
  async fn emit(Self, TelemetryEvent) -> Unit
}

///|
/// Built-in zero-dependency in-memory `TelemetrySink` for testing, diagnostics, and local capture.
pub struct InMemoryTelemetrySink {
  priv events : Array[TelemetryEvent]
}

///|
pub fn InMemoryTelemetrySink::new() -> InMemoryTelemetrySink {
  { events: [], }
}

///|
pub fn InMemoryTelemetrySink::events(
  self : InMemoryTelemetrySink,
) -> Array[TelemetryEvent] {
  self.events.copy()
}

///|
pub fn InMemoryTelemetrySink::clear(self : InMemoryTelemetrySink) -> Unit {
  self.events.clear()
}

///|
pub impl TelemetrySink for InMemoryTelemetrySink with fn emit(self, event) {
  self.events.push(event)
}
