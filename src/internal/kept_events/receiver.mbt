///|
/// A function of the application that is told of what was committed. `Told` is what it is given of
/// it: the events, or one event.
///
/// Whoever registers the function puts it in here, and cannot take it out again: it is called only
/// by `tell` and `tell_one`, which take the events as they are kept and give the function its own.
/// So an array of events that somebody has at hand cannot be handed to it.
pub struct Receiver[Context, Told, Answer] {
  priv receive : async (Context, Told) -> Answer
}

///|
pub fn[Context, Told, Answer] Receiver::new(
  receive : async (Context, Told) -> Answer,
) -> Receiver[Context, Told, Answer] {
  { receive, }
}

///|
/// `clean` is as for `KeptEvents::for_application`.
pub async fn[Context, Answer] Receiver::tell(
  self : Receiver[Context, Array[@storage.RecordMutationEvent], Answer],
  context : Context,
  events : KeptEvents,
  clean : (String, @storage.Record) -> @storage.Record,
) -> Answer {
  (self.receive)(context, events.for_application(clean))
}

///|
/// `clean` is as for `KeptEvents::for_application`.
pub async fn[Context, Answer] Receiver::tell_one(
  self : Receiver[Context, @storage.RecordMutationEvent, Answer],
  context : Context,
  event : KeptEvent,
  clean : (String, @storage.Record) -> @storage.Record,
) -> Answer {
  (self.receive)(context, copy_for_application(event.event, clean))
}
