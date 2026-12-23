///|
/// Test-support writer: seeds fact and relation rows outside an interaction for
/// the tests of this module. It is obtained only through
/// `Controller::test_writer`, whose capability parameter can be minted only
/// inside this module (`internal/test_support`), so code outside the module
/// cannot obtain one. Each write enforces `DerivedFieldGuard`, runs in its own
/// hooked transaction on the controller's driver and propagates reactive
/// computations and the attached engine hooks.
struct TestWriter {
  controller : Controller
}

///|
/// Returns the test-support writer of this controller. The capability
/// parameter keeps the writer inside this module.
pub fn Controller::test_writer(
  self : Controller,
  _cap : @test_support.TestCap,
) -> TestWriter {
  { controller: self, }
}

///|
/// Creates a fact record outside an interaction inside a single transaction while
/// strictly enforcing `DerivedFieldGuard` and propagating reactive computations.
pub async fn TestWriter::create_fact(
  self : TestWriter,
  entity_name : String,
  data : Map[String, @driver.SqlValue],
) -> @storage.Record raise RuntimeError {
  let self = self.controller
  self.derived_guard.check_write(entity_name, data)
  let sched = self.ensure_scheduler()
  let now_ms = self.clock.now_ms()
  let dyn_full = self.compute_dynamic_full_old_record_entities()
  let (rec, events) : (@storage.Record, Array[@storage.RecordMutationEvent]) = self.with_hooked_transaction(async fn(
      tx,
    ) {
      let events : Array[@storage.RecordMutationEvent] = []
      let rec = insert_entity_row_in_tx(
        self.storage,
        tx,
        entity_name,
        data,
        events,
        now_ms,
      )
      sched.propagate_with_async_hooks(
        @kernel.Cap::mint(),
        self.storage,
        tx,
        now_ms,
        events,
        self.hooks,
        self.async_hooks,
        full_old_record_entities=Some(dyn_full),
      )
      self.run_phase1_hooks_and_propagate_once(sched, tx, now_ms, events)
      self.notify_before_commit_in_tx(@kernel.Cap::mint(), tx, events)
      (rec, events)
    },
  ) catch {
    err => {
      let secret_values = collect_secret_values_from_fields(
        self.schema.plan(),
        self.storage.table_map(@kernel.Cap::mint()),
        entity_name,
        data,
      )
      raise sanitize_runtime_error(
        lift_runtime_error("create_fact", err),
        secret_values,
      )
    }
  }
  let ev_id = match rec.id() {
    Some(id) => id
    None => ""
  }
  let redacted_events = self.redact_mutation_events(events)
  for hook in self.hooks {
    hook.after_commit(ev_id, redacted_events)
  }
  rec
}

///|
/// Inserts a batch of fact records outside an interaction inside a single atomic transaction
/// while enforcing `DerivedFieldGuard` on every row and executing a single unified reactive
/// propagation pass and two-phase pre-commit hook cycle (`Outbox`, `ExternalProcess`,
/// `ScheduledTrigger`).
pub async fn TestWriter::create_facts_batch(
  self : TestWriter,
  entity_name : String,
  rows : Array[Map[String, @driver.SqlValue]],
) -> Array[@storage.Record] raise RuntimeError {
  let self = self.controller
  for data in rows {
    self.derived_guard.check_write(entity_name, data)
  }
  if rows.length() == 0 {
    // Still validate entity target via storage without opening unnecessary hooks
    let empty_events : Array[@storage.RecordMutationEvent] = []
    return self.with_hooked_transaction(async fn(tx) {
      insert_entity_rows_in_tx(
        self.storage,
        tx,
        entity_name,
        [],
        empty_events,
        self.clock.now_ms(),
      )
    }) catch {
      err => raise lift_runtime_error("create_facts_batch", err)
    }
  }
  let sched = self.ensure_scheduler()
  let now_ms = self.clock.now_ms()
  let dyn_full = self.compute_dynamic_full_old_record_entities()
  let (recs, events) : (
    Array[@storage.Record],
    Array[@storage.RecordMutationEvent],
  ) = self.with_hooked_transaction(async fn(tx) {
    let events : Array[@storage.RecordMutationEvent] = []
    let recs = insert_entity_rows_in_tx(
      self.storage,
      tx,
      entity_name,
      rows,
      events,
      now_ms,
    )
    if events.length() > 0 {
      sched.propagate_with_async_hooks(
        @kernel.Cap::mint(),
        self.storage,
        tx,
        now_ms,
        events,
        self.hooks,
        self.async_hooks,
        full_old_record_entities=Some(dyn_full),
      )
      self.run_phase1_hooks_and_propagate_once(sched, tx, now_ms, events)
      self.notify_before_commit_in_tx(@kernel.Cap::mint(), tx, events)
    }
    (recs, events)
  }) catch {
    err => {
      let secret_values : Array[String] = []
      for data in rows {
        for
          sv in collect_secret_values_from_fields(
            self.schema.plan(),
            self.storage.table_map(@kernel.Cap::mint()),
            entity_name,
            data,
          ) {
          secret_values.push(sv)
        }
      }
      raise sanitize_runtime_error(
        lift_runtime_error("create_facts_batch", err),
        secret_values,
      )
    }
  }
  let ev_id = if recs.length() > 0 {
    match recs[0].id() {
      Some(id) => id
      None => ""
    }
  } else {
    ""
  }
  if events.length() > 0 {
    let redacted_events = self.redact_mutation_events(events)
    for hook in self.hooks {
      hook.after_commit(ev_id, redacted_events)
    }
  }
  recs
}

///|
/// Updates fact records outside an interaction inside a single transaction while
/// strictly enforcing `DerivedFieldGuard` and propagating reactive computations.
pub async fn TestWriter::update_fact(
  self : TestWriter,
  entity_name : String,
  match_exp : @storage.MatchExp,
  patch : Map[String, @driver.SqlValue],
) -> Array[@storage.Record] raise RuntimeError {
  let self = self.controller
  self.derived_guard.check_write(entity_name, patch)
  let sched = self.ensure_scheduler()
  let now_ms = self.clock.now_ms()
  let dyn_full = self.compute_dynamic_full_old_record_entities()
  let policy = resolve_runtime_update_policy(
    self.storage,
    self.hooks,
    Some(dyn_full),
    entity_name,
  )
  let (updated, events) : (
    Array[@storage.Record],
    Array[@storage.RecordMutationEvent],
  ) = self.with_hooked_transaction(async fn(tx) {
    let events : Array[@storage.RecordMutationEvent] = []
    let updated = self.storage.update_in_tx(
      @kernel.Cap::mint(),
      tx,
      entity_name,
      match_exp,
      patch,
      events,
      old_record_policy=policy,
    ) catch {
      err => raise RuntimeError::Storage(err)
    }
    sched.propagate_with_async_hooks(
      @kernel.Cap::mint(),
      self.storage,
      tx,
      now_ms,
      events,
      self.hooks,
      self.async_hooks,
      full_old_record_entities=Some(dyn_full),
    )
    self.run_phase1_hooks_and_propagate_once(sched, tx, now_ms, events)
    self.notify_before_commit_in_tx(@kernel.Cap::mint(), tx, events)
    (updated, events)
  }) catch {
    err => {
      let secret_values = collect_secret_values_from_fields(
        self.schema.plan(),
        self.storage.table_map(@kernel.Cap::mint()),
        entity_name,
        patch,
      )
      raise sanitize_runtime_error(
        lift_runtime_error("update_fact", err),
        secret_values,
      )
    }
  }
  let redacted_events = self.redact_mutation_events(events)
  for hook in self.hooks {
    hook.after_commit("update_fact", redacted_events)
  }
  updated
}

///|
/// Deletes fact records outside an interaction inside a single transaction while
/// strictly enforcing `DerivedFieldGuard` and propagating reactive computations.
pub async fn TestWriter::delete_fact(
  self : TestWriter,
  entity_name : String,
  match_exp : @storage.MatchExp,
) -> Array[@storage.Record] raise RuntimeError {
  let self = self.controller
  self.derived_guard.check_delete(entity_name)
  let sched = self.ensure_scheduler()
  let now_ms = self.clock.now_ms()
  let dyn_full = self.compute_dynamic_full_old_record_entities()
  let (deleted, events) : (
    Array[@storage.Record],
    Array[@storage.RecordMutationEvent],
  ) = self.with_hooked_transaction(async fn(tx) {
    let events : Array[@storage.RecordMutationEvent] = []
    let deleted = self.storage.delete_in_tx(
      @kernel.Cap::mint(),
      tx,
      entity_name,
      match_exp,
      events,
    ) catch {
      err => raise RuntimeError::Storage(err)
    }
    sched.propagate_with_async_hooks(
      @kernel.Cap::mint(),
      self.storage,
      tx,
      now_ms,
      events,
      self.hooks,
      self.async_hooks,
      full_old_record_entities=Some(dyn_full),
    )
    self.run_phase1_hooks_and_propagate_once(sched, tx, now_ms, events)
    self.notify_before_commit_in_tx(@kernel.Cap::mint(), tx, events)
    (deleted, events)
  }) catch {
    err => raise lift_runtime_error("delete_fact", err)
  }
  let redacted_events = self.redact_mutation_events(events)
  for hook in self.hooks {
    hook.after_commit("delete_fact", redacted_events)
  }
  deleted
}

///|
/// Creates a relation link outside an interaction while enforcing `DerivedFieldGuard`.
pub async fn TestWriter::create_relation(
  self : TestWriter,
  relation_name : String,
  source_id : String,
  target_id : String,
  properties~ : Map[String, @driver.SqlValue] = Map([]),
) -> @storage.Record raise RuntimeError {
  let self = self.controller
  self.derived_guard.check_relation_write(relation_name, properties)
  let sched = self.ensure_scheduler()
  let now_ms = self.clock.now_ms()
  let (rec, events) : (@storage.Record, Array[@storage.RecordMutationEvent]) = self.with_hooked_transaction(async fn(
      tx,
    ) {
      let events : Array[@storage.RecordMutationEvent] = []
      let rec = insert_relation_link_in_tx(
        self.storage,
        tx,
        relation_name,
        source_id,
        target_id,
        properties,
        events,
        now_ms,
      )
      sched.propagate_with_async_hooks(
        @kernel.Cap::mint(),
        self.storage,
        tx,
        now_ms,
        events,
        self.hooks,
        self.async_hooks,
      )
      self.run_phase1_hooks_and_propagate_once(sched, tx, now_ms, events)
      self.notify_before_commit_in_tx(@kernel.Cap::mint(), tx, events)
      (rec, events)
    },
  ) catch {
    err => {
      let secret_values = collect_secret_values_from_fields(
        self.schema.plan(),
        self.storage.table_map(@kernel.Cap::mint()),
        relation_name,
        properties,
      )
      raise sanitize_runtime_error(
        lift_runtime_error("create_relation", err),
        secret_values,
      )
    }
  }
  let ev_id = match rec.id() {
    Some(id) => id
    None => ""
  }
  let redacted_events = self.redact_mutation_events(events)
  for hook in self.hooks {
    hook.after_commit(ev_id, redacted_events)
  }
  rec
}

///|
/// Updates attached properties on a relation link outside an interaction inside a single
/// transaction while strictly enforcing `DerivedFieldGuard` and propagating reactive computations.
pub async fn TestWriter::update_relation(
  self : TestWriter,
  relation_name : String,
  link_id : String,
  properties : Map[String, @driver.SqlValue],
) -> @storage.Record raise RuntimeError {
  let self = self.controller
  self.derived_guard.check_relation_write(relation_name, properties)
  let sched = self.ensure_scheduler()
  let now_ms = self.clock.now_ms()
  let (rec, events) : (@storage.Record, Array[@storage.RecordMutationEvent]) = self.with_hooked_transaction(async fn(
      tx,
    ) {
      let events : Array[@storage.RecordMutationEvent] = []
      let rec = self.storage.update_relation_by_id_in_tx(
        @kernel.Cap::mint(),
        tx,
        relation_name,
        link_id,
        properties,
        events,
      ) catch {
        err => raise RuntimeError::Storage(err)
      }
      sched.propagate_with_async_hooks(
        @kernel.Cap::mint(),
        self.storage,
        tx,
        now_ms,
        events,
        self.hooks,
        self.async_hooks,
      )
      self.run_phase1_hooks_and_propagate_once(sched, tx, now_ms, events)
      self.notify_before_commit_in_tx(@kernel.Cap::mint(), tx, events)
      (rec, events)
    },
  ) catch {
    err => {
      let secret_values = collect_secret_values_from_fields(
        self.schema.plan(),
        self.storage.table_map(@kernel.Cap::mint()),
        relation_name,
        properties,
      )
      raise sanitize_runtime_error(
        lift_runtime_error("update_relation", err),
        secret_values,
      )
    }
  }
  let ev_id = match rec.id() {
    Some(id) => id
    None => ""
  }
  let redacted_events = self.redact_mutation_events(events)
  for hook in self.hooks {
    hook.after_commit(ev_id, redacted_events)
  }
  rec
}

///|
/// Deletes a relation link outside an interaction while enforcing `DerivedFieldGuard`.
pub async fn TestWriter::delete_relation(
  self : TestWriter,
  relation_name : String,
  source_id : String,
  target_id : String,
) -> Array[@storage.Record] raise RuntimeError {
  let self = self.controller
  self.derived_guard.check_relation_delete(relation_name)
  let sched = self.ensure_scheduler()
  let now_ms = self.clock.now_ms()
  let (deleted, events) : (
    Array[@storage.Record],
    Array[@storage.RecordMutationEvent],
  ) = self.with_hooked_transaction(async fn(tx) {
    let events : Array[@storage.RecordMutationEvent] = []
    let deleted = self.storage.delete_relation_in_tx(
      @kernel.Cap::mint(),
      tx,
      relation_name,
      source_id,
      target_id,
      events,
    ) catch {
      err => raise RuntimeError::Storage(err)
    }
    sched.propagate_with_async_hooks(
      @kernel.Cap::mint(),
      self.storage,
      tx,
      now_ms,
      events,
      self.hooks,
      self.async_hooks,
    )
    self.run_phase1_hooks_and_propagate_once(sched, tx, now_ms, events)
    self.notify_before_commit_in_tx(@kernel.Cap::mint(), tx, events)
    (deleted, events)
  }) catch {
    err => raise lift_runtime_error("delete_relation", err)
  }
  let redacted_events = self.redact_mutation_events(events)
  for hook in self.hooks {
    hook.after_commit("delete_relation", redacted_events)
  }
  deleted
}
