///|
/// What a transaction wrote, as the framework keeps it once the transaction is over.
///
/// The framework goes on reading it: which side effects to run and how much was written. The
/// application is given copies. There is no way from here to the events themselves, only
/// `for_application`, so that they cannot be handed out by mistake: a function of the application
/// does not take a `KeptEvents`.
pub struct KeptEvents {
  priv events : Array[@storage.RecordMutationEvent]
}

///|
/// One event of `KeptEvents`.
pub struct KeptEvent {
  priv event : @storage.RecordMutationEvent
}

///|
/// `events` is kept as it is, not copied: whoever gives it away does not write to it any more.
pub fn KeptEvents::new(
  events : Array[@storage.RecordMutationEvent],
) -> KeptEvents {
  { events, }
}

///|
pub fn KeptEvents::length(self : KeptEvents) -> Int32 {
  self.events.length()
}

///|
pub fn KeptEvents::is_empty(self : KeptEvents) -> Bool {
  self.events.is_empty()
}

///|
pub fn KeptEvents::iter(self : KeptEvents) -> Iter[KeptEvent] {
  self.events.iter().map(event => { event, })
}

///|
/// Events of the receiver's own. `clean` is given the name of a record and a row of it, and makes
/// a new row without what the application is not told.
pub fn KeptEvents::for_application(
  self : KeptEvents,
  clean : (String, @storage.Record) -> @storage.Record,
) -> Array[@storage.RecordMutationEvent] {
  self.events.map(event => copy_for_application(event, clean))
}

///|
pub fn KeptEvent::kind(self : KeptEvent) -> @core.MutationEventKind {
  self.event.kind
}

///|
pub fn KeptEvent::record_name(self : KeptEvent) -> String {
  self.event.record_name
}

///|
pub fn KeptEvent::record_id(self : KeptEvent) -> String {
  self.event.record_id
}

///|
/// See `KeptEvents::for_application`.
pub fn KeptEvent::for_application(
  self : KeptEvent,
  clean : (String, @storage.Record) -> @storage.Record,
) -> @storage.RecordMutationEvent {
  copy_for_application(self.event, clean)
}

///|
fn copy_for_application(
  event : @storage.RecordMutationEvent,
  clean : (String, @storage.Record) -> @storage.Record,
) -> @storage.RecordMutationEvent {
  @storage.RecordMutationEvent::new(
    kind=event.kind,
    record_name=event.record_name,
    record_id=event.record_id,
    record=event.record.map(row => clean(event.record_name, row)),
    old_record=event.old_record.map(row => clean(event.record_name, row)),
    changed_keys=event.changed_keys.copy(),
  )
}
