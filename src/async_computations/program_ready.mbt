// What a program lacks is told by the call that would need it, before it claims a row. Should a
// row be claimed all the same, it is given back as it was: the program failed, not the row.

///|
/// What firing the timers `schema` can set runs of what it leaves to the application, or `None`
/// when it sets none.
fn work_of_timers(schema : @core.Schema) -> @runtime.HandledWork? {
  let dispatches = schema.scheduled_triggers
    .iter()
    .any(spec => {
      spec.target_interaction is Some(_) || spec.target_event_source is Some(_)
    })
  if dispatches {
    return Some(Dispatch)
  }
  let sets_timers = !schema.scheduled_triggers.is_empty() ||
    !schema.external_processes.is_empty() ||
    schema
    .resolved_bindings()
    .iter()
    .any(binding => binding.spec is (RealTime(_) | Custom(_)))
  if sets_timers {
    Some(Compute)
  } else {
    None
  }
}

///|
/// The handlers this worker needs to deliver what it polls, or has to (`require_topic_closure`),
/// and has not. `true` with them when it settles external processes, which computes.
fn ManagedWorker::missing_deliverers(
  self : ManagedWorker,
) -> (Array[@runtime.MissingHandler], Bool) {
  let schema = self.controller.schema
  let missing : Array[@runtime.MissingHandler] = []
  let topics = self.outbox_handlers.keys().collect()
  for outbox in schema.outboxes {
    let topic = outbox.topic
    if self.config.require_topic_closure &&
      !self.outbox_handlers.contains(topic) &&
      !self.ignored_topics.contains(topic) &&
      !missing.iter().any(it => it.name == topic) {
      missing.push(
        @runtime.MissingHandler::new(
          OutboxTopic,
          topic,
          declared_by=outbox.name,
          similar=@text.similar_names(topic, topics),
        ),
      )
    }
  }
  let processes = self.ep_handlers.keys().collect()
  let mut settles = false
  for process in schema.external_processes {
    let topic = process.outbox_topic
    // Two processes can share a topic. Whoever polls it claims the entries of both.
    let polled = self.ep_topics.contains(topic)
    if self.outbox_handlers.contains(topic) ||
      (
        !polled &&
        (
          !self.config.require_topic_closure ||
          self.ignored_topics.contains(topic)
        )
      ) {
      continue
    }
    settles = true
    if !self.ep_handlers.contains(process.name) {
      missing.push(
        @runtime.MissingHandler::new(
          ExternalProcess,
          process.name,
          declared_by=process.name,
          similar=@text.similar_names(process.name, processes),
        ),
      )
    }
  }
  (missing, settles)
}

///|
/// Refuses a poll that would claim what this program cannot carry out
/// (`Controller::require_ready`), with all that is missing for it.
fn ManagedWorker::require_ready(
  self : ManagedWorker,
  needed_by : String,
  delivers~ : Bool,
  fires~ : Bool,
) -> Unit raise AsyncError {
  let (missing, settles) = if delivers {
    self.missing_deliverers()
  } else {
    ([], false)
  }
  let work : @runtime.HandledWork? = match
    (if fires { work_of_timers(self.controller.schema) } else { None }) {
    Some(work) => Some(work)
    None if settles => Some(Compute)
    None => None
  }
  match work {
    Some(work) =>
      self.controller.require_ready(
        @kernel.Cap::mint(),
        needed_by,
        work,
        also_missing=missing,
      ) catch {
        err => raise AsyncError::Runtime(err)
      }
    None =>
      if !missing.is_empty() {
        raise AsyncError::Runtime(HandlersMissing(needed_by~, missing~))
      }
  }
}

///|
/// What to raise where `err` tells of the program, not of the row it was at: it lacks something
/// that is registered, and lacks it for every other row too.
fn program_incomplete(err : Error) -> AsyncError? {
  match err {
    AsyncError::Runtime(err) => program_incomplete(err)
    @runtime.RuntimeError::HandlersMissing(needed_by~, missing~) =>
      Some(Runtime(HandlersMissing(needed_by~, missing~)))
    @runtime.RuntimeError::UnknownHandlerName(kind~, name~, similar~) =>
      Some(Runtime(UnknownHandlerName(kind~, name~, similar~)))
    @runtime.RuntimeError::KeeperMissing(computation~, work~) =>
      Some(Runtime(KeeperMissing(computation~, work~)))
    _ => None
  }
}

///|
/// Gives back the rows `lease_owner` claimed and has not been through with, as they were: due as
/// before, with the attempts and the progress they had. A row whose lease is another's by now is
/// left alone, and one that cannot be given back is claimed again once its lease has expired.
async fn release_leases(
  driver : &@driver.DatabaseDriver,
  table : String,
  leases : Array[(Int64, Int64?)],
  lease_owner : String,
  now_ms : Int64,
) -> Unit noraise {
  let d = driver.dialect()
  let column = name => d.quote_identifier(name)
  let sql = "UPDATE \{d.quote_identifier(table)} SET " +
    "\{column("status")} = \{d.placeholder(1)}, " +
    "\{column("lease_owner")} = NULL, " +
    "\{column("lease_expires_at_ms")} = NULL, " +
    "\{column("updated_at_ms")} = \{d.placeholder(2)} " +
    "WHERE \{column("id")} = \{d.placeholder(3)} " +
    "AND \{column("status")} = \{d.placeholder(4)} " +
    "AND \{column("lease_owner")} = \{d.placeholder(5)} " +
    "AND \{column("lease_expires_at_ms")} = \{d.placeholder(6)}"
  for lease in leases {
    guard lease is (id, Some(expires_at_ms)) else { continue }
    let _ = driver.execute(sql, [
      Text(OutboxStatus::Pending.to_db_string()),
      Int(now_ms),
      Int(id),
      Text(OutboxStatus::Leased.to_db_string()),
      Text(lease_owner),
      Int(expires_at_ms),
    ]) catch {
      _ => continue
    }
  }
}
