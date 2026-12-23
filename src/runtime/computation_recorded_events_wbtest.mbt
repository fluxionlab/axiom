// The events a computation context records for its writes: they share nothing
// with the events and records the write methods hand out, contexts scoped from
// one another record into one list, and taking the list empties it.

///|
fn cre_related(id : String) -> @storage.RelatedRecord {
  @storage.RelatedRecord::new(
    fields=Map([("id", @driver.SqlValue::Text(id))]),
    nested_nodes=[
      @storage.HydratedNode::new(
        fields=Map([("id", @driver.SqlValue::Text(id + "-child"))]),
        links=Map([("deeper", @storage.HydratedNodeLinks::Many([0]))]),
      ),
    ],
    nested_links=Map([("children", @storage.HydratedNodeLinks::Many([0]))]),
  )
}

///|
fn cre_record(id : String) -> @storage.Record {
  @storage.Record::new(
    fields=Map([("id", @driver.SqlValue::Text(id))]),
    relations=Map([
      ("one", @storage.HydratedRelation::One(Some(cre_related(id + "-one")))),
      ("many", @storage.HydratedRelation::Many([cre_related(id + "-many")])),
    ]),
  )
}

///|
fn cre_tamper_related(rel : @storage.RelatedRecord) -> Unit {
  rel.fields.set("id", @driver.SqlValue::Text("tampered"))
  for node in rel.nested_nodes {
    node.fields.set("id", @driver.SqlValue::Text("tampered"))
    match node.links.get("deeper") {
      Some(@storage.HydratedNodeLinks::Many(items)) => items.push(9)
      _ => ()
    }
    node.links.clear()
  }
  match rel.nested_links.get("children") {
    Some(@storage.HydratedNodeLinks::Many(items)) => items.push(9)
    _ => ()
  }
  rel.nested_links.clear()
  rel.nested_nodes.clear()
}

///|
fn cre_tamper(rec : @storage.Record?) -> Unit {
  guard rec is Some(r) else { return }
  r.fields.set("id", @driver.SqlValue::Text("tampered"))
  match r.relations.get("one") {
    Some(@storage.HydratedRelation::One(Some(rel))) => cre_tamper_related(rel)
    _ => ()
  }
  match r.relations.get("many") {
    Some(@storage.HydratedRelation::Many(rels)) => {
      for rel in rels {
        cre_tamper_related(rel)
      }
      rels.clear()
    }
    _ => ()
  }
  r.relations.clear()
}

///|
test "computation recorded events: a detached event shares no part of its records, relations or keys" {
  let build = fn() {
    @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Update,
      record_name="Doc",
      record_id="d1",
      record=Some(cre_record("new")),
      old_record=Some(cre_record("old")),
      changed_keys=["a", "b"],
    )
  }
  let original = build()
  let detached = detached_event(original)
  assert_eq(detached, build())
  cre_tamper(original.record)
  cre_tamper(original.old_record)
  original.changed_keys.clear()
  assert_eq(detached, build())
  // And the other way round.
  let source = build()
  let handed_out = detached_event(source)
  cre_tamper(handed_out.record)
  cre_tamper(handed_out.old_record)
  handed_out.changed_keys.push("c")
  assert_eq(source, build())
}

///|
async test "computation recorded events: scoped contexts share one list, taking empties it, a hook context records nothing" {
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "recorded_events",
      entities=[
        @core.Entity::new("Doc", properties=[@core.Property::string("code")]),
        @core.Entity::new("Job", properties=[
          @core.Property::string("label"),
          @core.Property::int("fence", nullable=true),
        ]),
      ],
      external_processes=[
        @core.ExternalProcessSpec::new(
          name="job_ep",
          host_entity="Job",
          attempt_fence_property="fence",
          outbox_topic="job.ep",
        ),
      ],
    ),
  ])
  let drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let storage = @storage.ERStorage::new(schema, drv.dialect())
  storage.setup(drv)
  let cap = @kernel.Cap::mint()
  let codes = fn(events : Array[@storage.RecordMutationEvent]) -> String {
    events
    .map(fn(ev) {
      ev.record
      .bind(fn(r) { r.get("code") })
      .bind(@driver.SqlValue::as_text)
      .unwrap_or("?")
    })
    .join(",")
  }
  @driver.with_transaction(cap, drv, async fn(tx) {
    let ctx = ComputationContext::new(cap, storage~, tx~, now_ms=0L)
    let doc_calc = ComputationOwner::{
      id: "doc_calc",
      target: ComputationTarget::Entity("Doc"),
    }
    let first = ctx.with_owner_scope(Some(doc_calc))
    let second = first.with_owner_scope(Some(doc_calc))
    let mine : Array[@storage.RecordMutationEvent] = []
    for step in [(first, "a"), (second, "b"), (first, "c")] {
      let _ = step.0.create_owned_entity(
        "Doc",
        Map([("code", @driver.SqlValue::Text(step.1))]),
        mine,
      )
    }
    assert_eq(codes(mine), "a,b,c")
    assert_eq(codes(ctx.take_recorded_events(cap)), "a,b,c")
    assert_eq(second.take_recorded_events(cap).length(), 0)
    let _ = second.delete_owned_entity("Doc", @storage.MatchExp::All, mine)
    let deleted = first.take_recorded_events(cap)
    assert_eq(deleted.map(fn(ev) { ev.kind }), [
      @core.MutationEventKind::Delete,
      @core.MutationEventKind::Delete,
      @core.MutationEventKind::Delete,
    ])
    // The context of a first-phase hook: the hook returns its events itself.
    let job = insert_entity_row_in_tx(
      storage,
      tx,
      "Job",
      Map([("label", @driver.SqlValue::Text("j"))]),
      [],
      0L,
    )
    let hook_ctx = ComputationContext::for_runtime_hook(
      storage~,
      tx~,
      now_ms=0L,
      hooks=RuntimeHooks::of_application([]),
    )
    let returned : Array[@storage.RecordMutationEvent] = []
    let _ = hook_ctx.advance_external_process_fence(
      @kernel.Cap::mint(),
      "job_ep",
      job.id().unwrap_or(""),
      1L,
      returned,
    )
    assert_eq(returned.length(), 1)
    assert_eq(hook_ctx.take_recorded_events(cap).length(), 0)
  })
  drv.close()
}
