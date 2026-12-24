///|
/// Structured telemetry event delivered to `TelemetrySink` when an interaction or
/// event source compiles with `plan.emit_telemetry == true`
/// (`EventPersistence::TelemetryStream`).
/// All `@secret` payload items are redacted prior to emission. An item that cannot be
/// written as it would be stored is `{"__axiom_payload_omitted__":true}` in `payload_json`.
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
/// interactions and event sources.
/// Errors raised by `emit` are isolated by `Controller` and never roll back committed transactions.
/// They are told in `DispatchResult.post_commit_phase.failures`, under the name `telemetry`; one of
/// a read in a business transaction is not, as its result has nothing of a read.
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
