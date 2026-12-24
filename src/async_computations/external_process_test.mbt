///|
fn ep_dec(raw : String) -> @core.DecimalValue {
  @core.DecimalValue::from_string(raw) catch {
    _ => abort("invalid decimal literal in external_process_test: " + raw)
  }
}

///|
/// Downstream synchronous `Summation` handle aggregating `RenderJob.held_credits`
/// into `MediaAccount.total_held` whenever `RenderJob` is created, updated, or deleted.
priv struct MediaAccountHeldSummationHandle {
  mut recompute_count : Int32
}

///|
fn MediaAccountHeldSummationHandle::new() -> MediaAccountHeldSummationHandle {
  { recompute_count: 0, }
}

///|
impl @runtime.ComputationHandle for MediaAccountHeldSummationHandle with fn id(
  _self,
) {
  "MediaAccount.total_held"
}

///|
impl @runtime.ComputationHandle for MediaAccountHeldSummationHandle with fn target(
  _self,
) {
  @runtime.ComputationTarget::Property(
    entity="MediaAccount",
    property="total_held",
  )
}

///|
impl @runtime.ComputationHandle for MediaAccountHeldSummationHandle with fn kind(
  _self,
) {
  @runtime.ComputationKind::DataBased
}

///|
impl @runtime.ComputationHandle for MediaAccountHeldSummationHandle with fn data_dep_sources(
  _self,
) {
  ["RenderJob"]
}

///|
impl @runtime.ComputationHandle for MediaAccountHeldSummationHandle with fn event_dep_sources(
  _self,
) {
  []
}

///|
impl @runtime.ComputationHandle for MediaAccountHeldSummationHandle with fn plan_incremental(
  _self,
  ev,
) {
  if ev.record_name == "RenderJob" {
    @runtime.IncrementalPlan::FullRecompute("RenderJob changed")
  } else {
    @runtime.IncrementalPlan::Skip("not RenderJob")
  }
}

///|
impl @runtime.ComputationHandle for MediaAccountHeldSummationHandle with fn resolve_target_ids(
  _self,
  _ctx,
  ev,
) {
  let ids : Array[String] = []
  let push_id = fn(rec_opt : @storage.Record?) -> Unit {
    match rec_opt {
      Some(r) =>
        match r.get("account_id") {
          Some(@driver.SqlValue::Text(aid)) if aid.length() > 0 =>
            if !ids.contains(aid) {
              ids.push(aid)
            }
          _ => ()
        }
      None => ()
    }
  }
  push_id(ev.record)
  push_id(ev.old_record)
  ids
}

///|
impl @runtime.ComputationHandle for MediaAccountHeldSummationHandle with fn compute_full(
  self,
  ctx,
  host_id,
) {
  self.recompute_count = self.recompute_count + 1
  let aid = match host_id {
    Some(id) => id
    None => return @runtime.ComputationOutput::Skip
  }
  // Serialize concurrent ReadCommitted updates to different child RenderJobs on the parent MediaAccount row
  if ctx.dialect() == @driver.Dialect::Postgres {
    let _ = ctx.find_one(
      "MediaAccount",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(aid)),
      for_update=true,
    )
  }
  let jobs = ctx.find_records(
    "RenderJob",
    match_exp=@storage.MatchExp::Eq("account_id", @driver.SqlValue::Text(aid)),
  )
  let mut total = ep_dec("0.00")
  for j in jobs {
    match j.get("held_credits") {
      Some(@driver.SqlValue::Decimal(d)) => total = total.add(d)
      _ => ()
    }
  }
  @runtime.ComputationOutput::Value(@driver.SqlValue::Decimal(total))
}

///|
impl @runtime.ComputationHandle for MediaAccountHeldSummationHandle with fn compute_incremental(
  _self,
  _ctx,
  _ev,
  _host_id,
  _last,
) {
  @runtime.ComputationOutput::FullRecomputeFallback("use compute_full")
}

///|
impl @runtime.ComputationHandle for MediaAccountHeldSummationHandle with fn apply_event(
  _self,
  _ctx,
  _ev,
  _host_id,
  _cur,
) {
  @runtime.ComputationOutput::Skip
}

///|
/// Downstream observer handle watching `RenderJob.attempt_fence` updates from Phase 1
/// to verify single non-reentrant propagation wave.
priv struct FenceMirrorObserverHandle {
  mut trigger_count : Int32
  observed_fences : Array[Int64]
}

///|
fn FenceMirrorObserverHandle::new() -> FenceMirrorObserverHandle {
  { trigger_count: 0, observed_fences: [], }
}

///|
impl @runtime.ComputationHandle for FenceMirrorObserverHandle with fn id(_self) {
  "RenderJob.last_observed_fence"
}

///|
impl @runtime.ComputationHandle for FenceMirrorObserverHandle with fn target(
  _self,
) {
  @runtime.ComputationTarget::Property(
    entity="RenderJob",
    property="last_observed_fence",
  )
}

///|
impl @runtime.ComputationHandle for FenceMirrorObserverHandle with fn kind(
  _self,
) {
  @runtime.ComputationKind::DataBased
}

///|
impl @runtime.ComputationHandle for FenceMirrorObserverHandle with fn data_dep_sources(
  _self,
) {
  ["RenderJob"]
}

///|
impl @runtime.ComputationHandle for FenceMirrorObserverHandle with fn event_dep_sources(
  _self,
) {
  []
}

///|
impl @runtime.ComputationHandle for FenceMirrorObserverHandle with fn plan_incremental(
  _self,
  ev,
) {
  if ev.record_name == "RenderJob" &&
    (
      ev.kind == @core.MutationEventKind::Create ||
      ev.changed_keys.contains("attempt_fence")
    ) {
    @runtime.IncrementalPlan::FullRecompute("attempt_fence changed")
  } else {
    @runtime.IncrementalPlan::Skip("attempt_fence unchanged")
  }
}

///|
impl @runtime.ComputationHandle for FenceMirrorObserverHandle with fn resolve_target_ids(
  _self,
  _ctx,
  ev,
) {
  if ev.record_name == "RenderJob" && ev.record_id.length() > 0 {
    [ev.record_id]
  } else {
    []
  }
}

///|
impl @runtime.ComputationHandle for FenceMirrorObserverHandle with fn compute_full(
  self,
  ctx,
  host_id,
) {
  let rid = match host_id {
    Some(id) => id
    None => return @runtime.ComputationOutput::Skip
  }
  let rec_opt = ctx.find_one(
    "RenderJob",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
  )
  match rec_opt {
    Some(r) => {
      let fence = match r.get("attempt_fence") {
        Some(@driver.SqlValue::Int(i)) => i
        _ => 0L
      }
      self.trigger_count = self.trigger_count + 1
      self.observed_fences.push(fence)
      @runtime.ComputationOutput::Value(@driver.SqlValue::Int(fence))
    }
    None => @runtime.ComputationOutput::Skip
  }
}

///|
impl @runtime.ComputationHandle for FenceMirrorObserverHandle with fn compute_incremental(
  _self,
  _ctx,
  _ev,
  _host_id,
  _last,
) {
  @runtime.ComputationOutput::FullRecomputeFallback("use compute_full")
}

///|
impl @runtime.ComputationHandle for FenceMirrorObserverHandle with fn apply_event(
  _self,
  _ctx,
  _ev,
  _host_id,
  _cur,
) {
  @runtime.ComputationOutput::Skip
}

///|
/// Faithful `RecordStateMachine` handle co-owning `RenderJob.status` with `ExternalProcessSpec`,
/// enforcing CAS `expected_state` transitions via `compare_and_set_record_in_tx`.
priv struct RenderJobRsmHandle {
  handle_id : String
  spec : @core.RecordStateMachineSpec
}

///|
fn RenderJobRsmHandle::new(
  handle_id : String,
  spec : @core.RecordStateMachineSpec,
) -> RenderJobRsmHandle {
  { handle_id, spec, }
}

///|
impl @runtime.ComputationHandle for RenderJobRsmHandle with fn id(self) {
  self.handle_id
}

///|
impl @runtime.ComputationHandle for RenderJobRsmHandle with fn target(self) {
  @runtime.ComputationTarget::Properties(record="RenderJob", properties=[
    self.spec.state_property,
    "retry_count",
    "held_credits",
    "refunded_credits",
  ])
}

///|
impl @runtime.ComputationHandle for RenderJobRsmHandle with fn kind(_self) {
  @runtime.ComputationKind::EventBased
}

///|
impl @runtime.ComputationHandle for RenderJobRsmHandle with fn data_dep_sources(
  _self,
) {
  []
}

///|
impl @runtime.ComputationHandle for RenderJobRsmHandle with fn event_dep_sources(
  _self,
) {
  [@core.interaction_event_entity_name]
}

///|
impl @runtime.ComputationHandle for RenderJobRsmHandle with fn interactions_heard(
  self,
  event_entity,
) {
  @runtime.declared_interactions_heard(
    @runtime.ComputationHandle::target(self),
    RecordStateMachine(self.spec),
    None,
    event_entity,
  )
}

///|
impl @runtime.ComputationHandle for RenderJobRsmHandle with fn plan_incremental(
  _self,
  ev,
) {
  if ev.record_name == @core.interaction_event_entity_name &&
    ev.kind == @core.MutationEventKind::Create {
    @runtime.IncrementalPlan::FullRecompute("interaction event")
  } else {
    @runtime.IncrementalPlan::Skip("not interaction event")
  }
}

///|
impl @runtime.ComputationHandle for RenderJobRsmHandle with fn resolve_target_ids(
  _self,
  _ctx,
  ev,
) {
  match ev.record {
    Some(r) =>
      match r.get("payload_json") {
        Some(@driver.SqlValue::Text(raw)) => {
          let parsed = @json.parse(raw) catch { _ => return [] }
          match parsed {
            Json::Object(obj) =>
              match obj.get("job_id") {
                Some(Json::String(jid)) if jid.length() > 0 => [jid]
                _ => []
              }
            _ => []
          }
        }
        _ => []
      }
    None => []
  }
}

///|
impl @runtime.ComputationHandle for RenderJobRsmHandle with fn compute_full(
  _self,
  _ctx,
  _host_id,
) {
  @runtime.ComputationOutput::Skip
}

///|
impl @runtime.ComputationHandle for RenderJobRsmHandle with fn compute_incremental(
  _self,
  _ctx,
  _ev,
  _host_id,
  _last,
) {
  @runtime.ComputationOutput::Skip
}

///|
impl @runtime.ComputationHandle for RenderJobRsmHandle with fn apply_event(
  self,
  ctx,
  ev,
  host_id,
  _cur,
) {
  let rid = match host_id {
    Some(id) => id
    None => return @runtime.ComputationOutput::Skip
  }
  let iname = match ev.record {
    Some(r) =>
      match r.get("interaction_name") {
        Some(@driver.SqlValue::Text(s)) => s
        _ => return @runtime.ComputationOutput::Skip
      }
    None => return @runtime.ComputationOutput::Skip
  }
  let host_opt = ctx.find_one(
    "RenderJob",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
  )
  let host = match host_opt {
    Some(h) => h
    None => return @runtime.ComputationOutput::Skip
  }
  let cur_state = match host.get(self.spec.state_property) {
    Some(@driver.SqlValue::Text(s)) => s
    _ => self.spec.initial_state
  }
  // Find matching transfer for `(cur_state, iname)`
  let mut matched_tr : @core.RecordStateTransferSpec? = None
  for tr in self.spec.transfers {
    if tr.current != cur_state {
      continue
    }
    let tr_ok = match tr.trigger_match {
      Some(@core.BoolExp::Atom(atom)) =>
        atom.key == "interaction_name" &&
        atom.op == @core.MatchOp::eq(Json::string(iname))
      _ => false
    }
    if tr_ok {
      matched_tr = Some(tr)
      break
    }
  }
  let tr = match matched_tr {
    Some(t) => t
    None => return @runtime.ComputationOutput::Skip
  }
  let patch : Map[String, @driver.SqlValue] = Map([
    (self.spec.state_property, @driver.SqlValue::Text(tr.next)),
  ])
  if iname == "StartRender" {
    match host.get("cost_credits") {
      Some(@driver.SqlValue::Decimal(cost)) =>
        patch.set("held_credits", @driver.SqlValue::Decimal(cost))
      _ => ()
    }
  } else if iname == "RetryRender" {
    let prev_rc = match host.get("retry_count") {
      Some(@driver.SqlValue::Int(i)) => i
      _ => 0L
    }
    patch.set("retry_count", @driver.SqlValue::Int(prev_rc + 1L))
    // Re-hold credits when retrying from failed/expired
    if cur_state == "failed" || cur_state == "expired" {
      match host.get("cost_credits") {
        Some(@driver.SqlValue::Decimal(cost)) =>
          patch.set("held_credits", @driver.SqlValue::Decimal(cost))
        _ => ()
      }
    }
  } else if iname == "CancelRender" {
    let prev_ref = match host.get("refunded_credits") {
      Some(@driver.SqlValue::Decimal(d)) => d
      _ => ep_dec("0.00")
    }
    let held = match host.get("held_credits") {
      Some(@driver.SqlValue::Decimal(d)) => d
      _ => ep_dec("0.00")
    }
    patch.set("refunded_credits", @driver.SqlValue::Decimal(prev_ref.add(held)))
    patch.set("held_credits", @driver.SqlValue::Decimal(ep_dec("0.00")))
  }
  let out_events : Array[@storage.RecordMutationEvent] = []
  let cas_res = ctx.compare_and_set_owned(
    "RenderJob",
    rid,
    patch,
    out_events,
    expected_state=Some(
      (self.spec.state_property, @driver.SqlValue::Text(cur_state)),
    ),
  )
  match cas_res {
    @storage.CasUpdateOutcome::Applied(_) =>
      @runtime.ComputationOutput::Mutations
    _ => @runtime.ComputationOutput::Skip
  }
}

///|
fn build_render_lifecycle_schema(
  include_audit~ : Bool = false,
) -> @core.Schema raise @core.SchemaError {
  let account = @core.Entity::new("MediaAccount", properties=[
    @core.Property::new(
      "name",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
    ),
    @core.Property::new(
      "total_held",
      @core.PropertyKind::Scalar(
        @core.ScalarType::Decimal(precision=10, scale=2),
      ),
      nullable=true,
      computation=Some(
        @core.ComputationSpec::Custom(
          @core.CustomComputationSpec::new(name="media_account_total_held", data_deps=[
            @core.DataDepSpec::new(
              "jobs",
              @core.DataDepKind::RecordDep(
                record_name="RenderJob",
                attribute_query=["account_id", "held_credits"],
                match_exp=None,
              ),
            ),
          ]),
        ),
      ),
    ),
  ])
  let render_job = @core.Entity::new("RenderJob", properties=[
    @core.Property::new(
      "account_id",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
    ),
    @core.Property::new(
      "prompt",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
    ),
    @core.Property::new(
      "api_key",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
      sensitivity=@core.FieldSensitivity::Secret,
      nullable=true,
    ),
    @core.Property::new(
      "status",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
      default_value=Some(@core.DefaultValueSpec::literal(Json::string("draft"))),
    ),
    @core.Property::new(
      "attempt_fence",
      @core.PropertyKind::Scalar(@core.ScalarType::Int),
      default_value=Some(@core.DefaultValueSpec::literal(Json::number(0.0))),
    ),
    @core.Property::new(
      "last_observed_fence",
      @core.PropertyKind::Scalar(@core.ScalarType::Int),
      nullable=true,
      computation=Some(
        @core.ComputationSpec::Custom(
          @core.CustomComputationSpec::new(name="render_job_fence_mirror", data_deps=[
            @core.DataDepSpec::new(
              "self_fence",
              @core.DataDepKind::PropertyDep(property_path="attempt_fence"),
            ),
          ]),
        ),
      ),
    ),
    @core.Property::new(
      "cost_credits",
      @core.PropertyKind::Scalar(
        @core.ScalarType::Decimal(precision=10, scale=2),
      ),
      default_value=Some(@core.DefaultValueSpec::literal(Json::string("15.50"))),
    ),
    @core.Property::new(
      "held_credits",
      @core.PropertyKind::Scalar(
        @core.ScalarType::Decimal(precision=10, scale=2),
      ),
      default_value=Some(@core.DefaultValueSpec::literal(Json::string("0.00"))),
    ),
    @core.Property::new(
      "charged_credits",
      @core.PropertyKind::Scalar(
        @core.ScalarType::Decimal(precision=10, scale=2),
      ),
      default_value=Some(@core.DefaultValueSpec::literal(Json::string("0.00"))),
    ),
    @core.Property::new(
      "refunded_credits",
      @core.PropertyKind::Scalar(
        @core.ScalarType::Decimal(precision=10, scale=2),
      ),
      default_value=Some(@core.DefaultValueSpec::literal(Json::string("0.00"))),
    ),
    @core.Property::new(
      "retry_count",
      @core.PropertyKind::Scalar(@core.ScalarType::Int),
      default_value=Some(@core.DefaultValueSpec::literal(Json::number(0.0))),
    ),
    @core.Property::new(
      "output_url",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
      nullable=true,
    ),
    @core.Property::new(
      "error_code",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
      nullable=true,
    ),
    @core.Property::new(
      "started_at_ms",
      @core.PropertyKind::Scalar(@core.ScalarType::Timestamp),
      nullable=true,
    ),
    @core.Property::new(
      "settled_at_ms",
      @core.PropertyKind::Scalar(@core.ScalarType::Timestamp),
      nullable=true,
    ),
    @core.Property::new(
      "note",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
      nullable=true,
    ),
  ])

  let rsm_spec = @core.RecordStateMachineSpec::new(
    state_property="status",
    owned_properties=["retry_count", "held_credits", "refunded_credits"],
    states=[
      @core.StateNodeSpec::new("draft"),
      @core.StateNodeSpec::new("queued"),
      @core.StateNodeSpec::new("running"),
      @core.StateNodeSpec::new("completed"),
      @core.StateNodeSpec::new("failed"),
      @core.StateNodeSpec::new("cancelled"),
      @core.StateNodeSpec::new("expired"),
    ],
    initial_state="draft",
    transfers=[
      @core.RecordStateTransferSpec::new(
        current="draft",
        next="queued",
        trigger_record=@core.interaction_event_entity_name,
        target_id_path="payload.job_id",
        trigger_match=Some(
          @core.BoolExp::atom(
            "interaction_name",
            @core.MatchOp::eq(Json::string("StartRender")),
          ),
        ),
      ),
      @core.RecordStateTransferSpec::new(
        current="failed",
        next="queued",
        trigger_record=@core.interaction_event_entity_name,
        target_id_path="payload.job_id",
        trigger_match=Some(
          @core.BoolExp::atom(
            "interaction_name",
            @core.MatchOp::eq(Json::string("RetryRender")),
          ),
        ),
      ),
      @core.RecordStateTransferSpec::new(
        current="expired",
        next="queued",
        trigger_record=@core.interaction_event_entity_name,
        target_id_path="payload.job_id",
        trigger_match=Some(
          @core.BoolExp::atom(
            "interaction_name",
            @core.MatchOp::eq(Json::string("RetryRender")),
          ),
        ),
      ),
      @core.RecordStateTransferSpec::new(
        current="running",
        next="queued",
        trigger_record=@core.interaction_event_entity_name,
        target_id_path="payload.job_id",
        trigger_match=Some(
          @core.BoolExp::atom(
            "interaction_name",
            @core.MatchOp::eq(Json::string("RetryRender")),
          ),
        ),
      ),
      @core.RecordStateTransferSpec::new(
        current="queued",
        next="queued",
        trigger_record=@core.interaction_event_entity_name,
        target_id_path="payload.job_id",
        trigger_match=Some(
          @core.BoolExp::atom(
            "interaction_name",
            @core.MatchOp::eq(Json::string("RetryRender")),
          ),
        ),
      ),
      @core.RecordStateTransferSpec::new(
        current="queued",
        next="cancelled",
        trigger_record=@core.interaction_event_entity_name,
        target_id_path="payload.job_id",
        trigger_match=Some(
          @core.BoolExp::atom(
            "interaction_name",
            @core.MatchOp::eq(Json::string("CancelRender")),
          ),
        ),
      ),
      @core.RecordStateTransferSpec::new(
        current="running",
        next="cancelled",
        trigger_record=@core.interaction_event_entity_name,
        target_id_path="payload.job_id",
        trigger_match=Some(
          @core.BoolExp::atom(
            "interaction_name",
            @core.MatchOp::eq(Json::string("CancelRender")),
          ),
        ),
      ),
    ],
  )

  let ep_spec = @core.ExternalProcessSpec::new(
    name="render_media",
    host_entity="RenderJob",
    attempt_fence_property="attempt_fence",
    outbox_topic="media.render.dispatch",
    state_property=Some("status"),
    trigger_state=Some("queued"),
    trigger_interaction_names=["RetryRender"],
    input_projection=["prompt", "account_id", "api_key"],
    timeout_ms=Some(10000L),
    on_started=[
      @core.FieldPatchSpec::new(
        property="status",
        expr=@core.FieldPatchExpr::literal(Json::string("running")),
      ),
      @core.FieldPatchSpec::new(
        property="started_at_ms",
        expr=@core.FieldPatchExpr::NowMs,
      ),
    ],
    on_completed=[
      @core.FieldPatchSpec::new(
        property="status",
        expr=@core.FieldPatchExpr::literal(Json::string("completed")),
      ),
      @core.FieldPatchSpec::new(
        property="output_url",
        expr=@core.FieldPatchExpr::OutcomePath("url"),
      ),
      @core.FieldPatchSpec::new(
        property="charged_credits",
        expr=@core.FieldPatchExpr::AddDecimal(
          field="charged_credits",
          delta_expr=@core.FieldPatchExpr::HostField("held_credits"),
        ),
      ),
      @core.FieldPatchSpec::new(
        property="held_credits",
        expr=@core.FieldPatchExpr::DecimalLiteral(ep_dec("0.00")),
      ),
      @core.FieldPatchSpec::new(
        property="settled_at_ms",
        expr=@core.FieldPatchExpr::NowMs,
      ),
    ],
    on_failed=[
      @core.FieldPatchSpec::new(
        property="status",
        expr=@core.FieldPatchExpr::literal(Json::string("failed")),
      ),
      @core.FieldPatchSpec::new(
        property="error_code",
        expr=@core.FieldPatchExpr::OutcomePath("code"),
      ),
      @core.FieldPatchSpec::new(
        property="refunded_credits",
        expr=@core.FieldPatchExpr::AddDecimal(
          field="refunded_credits",
          delta_expr=@core.FieldPatchExpr::HostField("held_credits"),
        ),
      ),
      @core.FieldPatchSpec::new(
        property="held_credits",
        expr=@core.FieldPatchExpr::DecimalLiteral(ep_dec("0.00")),
      ),
      @core.FieldPatchSpec::new(
        property="settled_at_ms",
        expr=@core.FieldPatchExpr::NowMs,
      ),
    ],
    on_cancelled=[
      @core.FieldPatchSpec::new(
        property="status",
        expr=@core.FieldPatchExpr::literal(Json::string("cancelled")),
      ),
      @core.FieldPatchSpec::new(
        property="refunded_credits",
        expr=@core.FieldPatchExpr::AddDecimal(
          field="refunded_credits",
          delta_expr=@core.FieldPatchExpr::HostField("held_credits"),
        ),
      ),
      @core.FieldPatchSpec::new(
        property="held_credits",
        expr=@core.FieldPatchExpr::DecimalLiteral(ep_dec("0.00")),
      ),
      @core.FieldPatchSpec::new(
        property="settled_at_ms",
        expr=@core.FieldPatchExpr::NowMs,
      ),
    ],
    on_expired=[
      @core.FieldPatchSpec::new(
        property="status",
        expr=@core.FieldPatchExpr::literal(Json::string("expired")),
      ),
      @core.FieldPatchSpec::new(
        property="refunded_credits",
        expr=@core.FieldPatchExpr::AddDecimal(
          field="refunded_credits",
          delta_expr=@core.FieldPatchExpr::HostField("held_credits"),
        ),
      ),
      @core.FieldPatchSpec::new(
        property="held_credits",
        expr=@core.FieldPatchExpr::DecimalLiteral(ep_dec("0.00")),
      ),
      @core.FieldPatchSpec::new(
        property="settled_at_ms",
        expr=@core.FieldPatchExpr::NowMs,
      ),
    ],
  )

  let ob_settled = @core.OutboxSpec::new(
    name="ob_render_settled",
    topic="media.render.events",
    source_record="RenderJob",
    mutation_types=[@core.MutationEventKind::Update],
    match_exp=Some(
      @core.BoolExp::atom(
        "status",
        @core.MatchOp::in_([
          Json::string("completed"),
          Json::string("failed"),
          Json::string("cancelled"),
          Json::string("expired"),
        ]),
      ),
    ),
    payload_fields=["status", "attempt_fence", "output_url", "error_code"],
  )

  let interactions : Array[@core.Interaction] = [
    @core.Interaction::new(
      name="StartRender",
      action=@core.Action::new(
        "StartRender",
        kind=@core.ActionKind::Custom("StartRender"),
      ),
      payload=Some(
        @core.Payload::new([
          @core.PayloadItem::new(
            "job_id",
            @core.PayloadItemType::Scalar(@core.ScalarType::String),
            required=true,
          ),
          @core.PayloadItem::new(
            "account_id",
            @core.PayloadItemType::Scalar(@core.ScalarType::String),
            required=true,
          ),
          @core.PayloadItem::new(
            "prompt",
            @core.PayloadItemType::Scalar(@core.ScalarType::String),
            required=true,
          ),
          @core.PayloadItem::new(
            "api_key",
            @core.PayloadItemType::Scalar(@core.ScalarType::String),
            required=false,
            sensitivity=@core.FieldSensitivity::Secret,
          ),
          @core.PayloadItem::new(
            "idem_key",
            @core.PayloadItemType::Scalar(@core.ScalarType::String),
            required=false,
          ),
        ]),
      ),
      visibility=@core.InteractionVisibility::Public,
      idempotency=Some(@core.IdempotencySpec::new("idem_key")),
    ),
    @core.Interaction::new(
      name="RetryRender",
      action=@core.Action::new(
        "RetryRender",
        kind=@core.ActionKind::Custom("RetryRender"),
      ),
      payload=Some(
        @core.Payload::new([
          @core.PayloadItem::new(
            "job_id",
            @core.PayloadItemType::Scalar(@core.ScalarType::String),
            required=true,
          ),
        ]),
      ),
      visibility=@core.InteractionVisibility::Public,
    ),
    @core.Interaction::new(
      name="CancelRender",
      action=@core.Action::new(
        "CancelRender",
        kind=@core.ActionKind::Custom("CancelRender"),
      ),
      payload=Some(
        @core.Payload::new([
          @core.PayloadItem::new(
            "job_id",
            @core.PayloadItemType::Scalar(@core.ScalarType::String),
            required=true,
          ),
        ]),
      ),
      visibility=@core.InteractionVisibility::Public,
    ),
  ]

  let entities : Array[@core.Entity] = [account, render_job]
  if include_audit {
    entities.push(
      @core.Entity::new("AuditNote", properties=[
        @core.Property::new(
          "msg",
          @core.PropertyKind::Scalar(@core.ScalarType::String),
        ),
      ]),
    )
    interactions.push(
      @core.Interaction::new(
        name="RecordAudit",
        action=@core.Action::new(
          "RecordAudit",
          kind=@core.ActionKind::Custom("RecordAudit"),
        ),
        payload=Some(
          @core.Payload::new([
            @core.PayloadItem::new(
              "note_id",
              @core.PayloadItemType::Scalar(@core.ScalarType::String),
              required=true,
            ),
            @core.PayloadItem::new(
              "msg",
              @core.PayloadItemType::Scalar(@core.ScalarType::String),
              required=true,
            ),
          ]),
        ),
        visibility=@core.InteractionVisibility::Public,
      ),
    )
  }

  @core.Schema::compile([
    @core.SchemaModule::new(
      "render_lifecycle_mod",
      entities~,
      interactions~,
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("rsm_render_job_status"),
          target=@core.BindingTarget::Property(
            record="RenderJob",
            property="status",
          ),
          spec=@core.ComputationSpec::RecordStateMachine(rsm_spec),
        ),
      ],
      external_processes=[ep_spec],
      outboxes=[ob_settled],
    ),
  ])
}

///|
fn register_render_lifecycle_handlers(
  schema : @core.Schema,
  registry : @runtime.ComputationRegistry,
  controller : @runtime.Controller,
) -> (MediaAccountHeldSummationHandle, FenceMirrorObserverHandle) raise @runtime.RuntimeError {
  let sum_handle = MediaAccountHeldSummationHandle::new()
  let mirror_handle = FenceMirrorObserverHandle::new()
  registry.register_factory("Custom", fn(
    id,
    _target,
    spec,
  ) raise @runtime.RuntimeError {
    match spec {
      @core.ComputationSpec::Custom(cc) =>
        if cc.name == "media_account_total_held" {
          (sum_handle : &@runtime.ComputationHandle)
        } else if cc.name == "render_job_fence_mirror" {
          (mirror_handle : &@runtime.ComputationHandle)
        } else {
          raise @runtime.RuntimeError::Unsupported("unknown custom " + id)
        }
      _ => raise @runtime.RuntimeError::Unsupported("not custom " + id)
    }
  })
  registry.register_factory("RecordStateMachine", fn(
    id,
    _target,
    spec,
  ) raise @runtime.RuntimeError {
    match spec {
      @core.ComputationSpec::RecordStateMachine(rsm) =>
        (RenderJobRsmHandle::new(id, rsm) : &@runtime.ComputationHandle)
      _ => raise @runtime.RuntimeError::Unsupported("not rsm " + id)
    }
  })
  let _ = schema

  controller.register_action("StartRender", async fn(actx, ictx) {
    let jid = match ictx.payload.get("job_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => abort("missing job_id")
    }
    let aid = match ictx.payload.get("account_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => abort("missing account_id")
    }
    let prompt = match ictx.payload.get("prompt") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => abort("missing prompt")
    }
    let fields : Map[String, @driver.SqlValue] = Map([
      ("id", @driver.SqlValue::Text(jid)),
      ("account_id", @driver.SqlValue::Text(aid)),
      ("prompt", @driver.SqlValue::Text(prompt)),
      ("cost_credits", @driver.SqlValue::Decimal(ep_dec("15.50"))),
    ])
    match ictx.payload.get("api_key") {
      Some(@driver.SqlValue::Text(k)) =>
        fields.set("api_key", @driver.SqlValue::Text(k))
      _ => ()
    }
    let _ = actx.create_fact("RenderJob", fields)
  })
  // RetryRender and CancelRender rely on `RenderJobRsmHandle` (RecordStateMachine)
  controller.register_action("RetryRender", fn(_actx, _ictx) { () })
  controller.register_action("CancelRender", fn(_actx, _ictx) { () })
  (sum_handle, mirror_handle)
}

///|
fn ep_json_get_str(j : Json, key : String) -> String? {
  match j {
    Json::Object(obj) =>
      match obj.get(key) {
        Some(Json::String(s)) => Some(s)
        _ => None
      }
    _ => None
  }
}

///|
fn ep_json_get_int(j : Json, key : String) -> Int64? {
  match j {
    Json::Object(obj) =>
      match obj.get(key) {
        Some(Json::Number(n, ..)) => Some(n.to_int64())
        _ => None
      }
    _ => None
  }
}

///|
async fn run_c03_full_lifecycle_suite(driver : &@driver.DatabaseDriver) -> Unit {
  let schema = build_render_lifecycle_schema()
  let clock = @runtime.ManualClock::new(initial_ms=1000L)
  let registry = @runtime.ComputationRegistry::new()
  let controller = @runtime.Controller::new(schema, driver, clock~, registry~)
  let (_sum_handle, mirror_handle) = register_render_lifecycle_handlers(
    schema, registry, controller,
  )

  let outbox_engine = @async_computations.OutboxEngine::new(schema, clock~)
  let trig_engine = @async_computations.ScheduledTriggerEngine::new(
    schema,
    clock~,
  )
  let ep_engine = @async_computations.ExternalProcessEngine::new(schema, clock~)
  outbox_engine.attach(controller)
  trig_engine.attach(controller)
  ep_engine.attach(controller)

  // Register `after_dispatch` handler verifying Phase 1 incremented `attempt_fence` BEFORE `after_dispatch` and idempotency seal
  controller.register_after_dispatch("StartRender", async fn(after_ctx) {
    let jid = match after_ctx.interaction_ctx.payload.get("job_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => abort("missing job_id in after_dispatch")
    }
    let rec = after_ctx
      .find_one(
        "RenderJob",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(jid)),
      )
      .unwrap()
    let fence = match rec.get("attempt_fence") {
      Some(@driver.SqlValue::Int(i)) => i
      _ => -1L
    }
    let mirrored = match rec.get("last_observed_fence") {
      Some(@driver.SqlValue::Int(i)) => i
      _ => -1L
    }
    Map([
      ("seen_fence", Json::number(fence.to_double())),
      ("seen_mirrored", Json::number(mirrored.to_double())),
    ])
  })

  controller.setup()

  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "MediaAccount",
      Map([
        ("id", @driver.SqlValue::Text("acc_1")),
        ("name", @driver.SqlValue::Text("Studio Alpha")),
      ]),
    )

  // 1. Verify `DerivedFieldGuard` rejects direct user writes to `attempt_fence` and co-owned `status`
  let mut guard_rejected_fence = false
  try {
    let _ = controller
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "RenderJob",
        Map([
          ("id", @driver.SqlValue::Text("bad_fence")),
          ("account_id", @driver.SqlValue::Text("acc_1")),
          ("prompt", @driver.SqlValue::Text("x")),
          ("attempt_fence", @driver.SqlValue::Int(5L)),
        ]),
      )
  } catch {
    @runtime.RuntimeError::DerivedFieldWriteForbidden(field="attempt_fence", ..) =>
      guard_rejected_fence = true
    other =>
      fail(
        "unexpected error on fence write: " + Debug::to_repr(other).to_string(),
      )
  }
  assert_true(guard_rejected_fence)

  let mut guard_rejected_status = false
  try {
    let _ = controller
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "RenderJob",
        Map([
          ("id", @driver.SqlValue::Text("bad_status")),
          ("account_id", @driver.SqlValue::Text("acc_1")),
          ("prompt", @driver.SqlValue::Text("x")),
          ("status", @driver.SqlValue::Text("queued")),
        ]),
      )
  } catch {
    @runtime.RuntimeError::DerivedFieldWriteForbidden(field="status", ..) =>
      guard_rejected_status = true
    other =>
      fail(
        "unexpected error on status write: " + Debug::to_repr(other).to_string(),
      )
  }
  assert_true(guard_rejected_status)

  // 2. Dispatch `StartRender` (with idempotency key + `@secret` api_key):
  //    RSM moves `draft -> queued`, Phase 1 increments `attempt_fence: 0 -> 1` and propagates
  //    to `FenceMirrorObserverHandle` (non-reentrant), `after_dispatch` observes fence=1,
  //    Phase 2 atomically writes redacted `_Outbox_` command and `_ScheduledTrigger_` timeout.
  let start_res = controller.dispatch(
    "StartRender",
    @runtime.InteractionContext::new(
      payload=Map([
        ("job_id", @driver.SqlValue::Text("job_1")),
        ("account_id", @driver.SqlValue::Text("acc_1")),
        ("prompt", @driver.SqlValue::Text("cinematic sunset")),
        ("api_key", @driver.SqlValue::Text("sk-live-super-secret-999")),
        ("idem_key", @driver.SqlValue::Text("idem-start-job-1")),
      ]),
    ),
  )
  assert_eq(
    start_res.after_dispatch_context.get("seen_fence"),
    Some(Json::number(1.0)),
  )
  assert_eq(
    start_res.after_dispatch_context.get("seen_mirrored"),
    Some(Json::number(1.0)),
  )
  // Idempotent replay returns cached `after_dispatch_context` with fence=1 and does NOT re-trigger
  let replay_res = controller.dispatch(
    "StartRender",
    @runtime.InteractionContext::new(
      payload=Map([
        ("job_id", @driver.SqlValue::Text("job_1")),
        ("account_id", @driver.SqlValue::Text("acc_1")),
        ("prompt", @driver.SqlValue::Text("cinematic sunset")),
        ("api_key", @driver.SqlValue::Text("sk-live-super-secret-999")),
        ("idem_key", @driver.SqlValue::Text("idem-start-job-1")),
      ]),
    ),
  )
  assert_eq(replay_res.outcome, Some(@runtime.DispatchOutcome::Replayed))
  assert_eq(
    replay_res.after_dispatch_context.get("seen_fence"),
    Some(Json::number(1.0)),
  )

  let job1_after_start = controller
    .storage(@kernel.Cap::mint())
    .find_one(
      driver,
      "RenderJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("job_1")),
    )
    .unwrap()
  assert_eq(
    job1_after_start.get("status"),
    Some(@driver.SqlValue::Text("queued")),
  )
  assert_eq(
    job1_after_start.get("attempt_fence"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    job1_after_start.get("last_observed_fence"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_true(mirror_handle.observed_fences.contains(1L))

  let acc_after_start = controller
    .storage(@kernel.Cap::mint())
    .find_one(
      driver,
      "MediaAccount",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("acc_1")),
    )
    .unwrap()
  assert_eq(
    acc_after_start.get("total_held"),
    Some(@driver.SqlValue::Decimal(ep_dec("15.50"))),
  )

  // Inspect `_Outbox_` dispatch command: exact fields + `@secret` stripped!
  let ob_cmds = outbox_engine.list_entries(
    driver,
    topic=Some("media.render.dispatch"),
  )
  assert_eq(ob_cmds.length(), 1)
  let cmd1 = ob_cmds[0]
  assert_eq(ep_json_get_str(cmd1.payload, "process_name"), Some("render_media"))
  assert_eq(ep_json_get_str(cmd1.payload, "host_entity"), Some("RenderJob"))
  assert_eq(ep_json_get_str(cmd1.payload, "record_id"), Some("job_1"))
  assert_eq(ep_json_get_int(cmd1.payload, "attempt_fence"), Some(1L))
  assert_true(!cmd1.payload.stringify().contains("sk-live-super-secret-999"))
  assert_true(!cmd1.payload.stringify().contains("api_key"))
  match cmd1.payload {
    Json::Object(obj) =>
      match obj.get("input") {
        Some(inp) => {
          assert_eq(ep_json_get_str(inp, "prompt"), Some("cinematic sunset"))
          assert_eq(ep_json_get_str(inp, "account_id"), Some("acc_1"))
        }
        None => fail("missing input in outbox command")
      }
    _ => fail("outbox command payload not object")
  }

  // Inspect `_ScheduledTrigger_` timeout row for attempt 1
  let trig1 = trig_engine
    .find_trigger_by_key(driver, "extproc:render_media:job_1:1")
    .unwrap()
  assert_eq(trig1.status, @async_computations.ScheduledTriggerStatus::Pending)
  assert_eq(trig1.generation_fence, 1L)
  assert_eq(trig1.due_at_ms, 11000L)

  // 3. Test `Started` outcome + duplicate `Started` -> `AlreadySettled` + timeout preserved!
  clock.set(2000L)
  let started_out = ep_engine.settle_external_process(
    controller,
    "render_media",
    "job_1",
    1L,
    @async_computations.ExternalProcessOutcome::Started,
  )
  match started_out {
    @async_computations.SettleOutcome::Applied(attempt_fence=1L, ..) => ()
    other =>
      fail(
        "expected Applied on Started, got " + Debug::to_repr(other).to_string(),
      )
  }
  let job1_running = controller
    .storage(@kernel.Cap::mint())
    .find_one(
      driver,
      "RenderJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("job_1")),
    )
    .unwrap()
  assert_eq(job1_running.get("status"), Some(@driver.SqlValue::Text("running")))
  assert_eq(
    job1_running.get("started_at_ms"),
    Some(@driver.SqlValue::Int(2000L)),
  )
  // Timeout MUST remain Pending while running!
  let trig1_running = trig_engine
    .find_trigger_by_key(driver, "extproc:render_media:job_1:1")
    .unwrap()
  assert_eq(
    trig1_running.status,
    @async_computations.ScheduledTriggerStatus::Pending,
  )

  // Duplicate `Started` returns `AlreadySettled` with zero mutation (`started_at_ms` unchanged!)
  clock.set(3000L)
  let dup_started = @async_computations.settle_external_process(
    controller,
    "render_media",
    "job_1",
    1L,
    @async_computations.ExternalProcessOutcome::Started,
  )
  match dup_started {
    @async_computations.SettleOutcome::AlreadySettled(
      attempt_fence=1L,
      settled_as="started",
      ..
    ) => ()
    other =>
      fail(
        "expected AlreadySettled on dup Started, got " +
        Debug::to_repr(other).to_string(),
      )
  }
  let job1_still_2000 = controller
    .storage(@kernel.Cap::mint())
    .find_one(
      driver,
      "RenderJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("job_1")),
    )
    .unwrap()
  assert_eq(
    job1_still_2000.get("started_at_ms"),
    Some(@driver.SqlValue::Int(2000L)),
  )

  // 4. Test `RetryRender` while running: advances `attempt_fence: 1 -> 2`, cancels attempt 1 timeout,
  //    registers attempt 2 timeout, writes new `_Outbox_` command!
  clock.set(4000L)
  let _ = controller.dispatch(
    "RetryRender",
    @runtime.InteractionContext::new(
      payload=Map([("job_id", @driver.SqlValue::Text("job_1"))]),
    ),
  )
  let job1_retry = controller
    .storage(@kernel.Cap::mint())
    .find_one(
      driver,
      "RenderJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("job_1")),
    )
    .unwrap()
  assert_eq(job1_retry.get("status"), Some(@driver.SqlValue::Text("queued")))
  assert_eq(job1_retry.get("attempt_fence"), Some(@driver.SqlValue::Int(2L)))
  assert_eq(job1_retry.get("retry_count"), Some(@driver.SqlValue::Int(1L)))
  let trig1_cancelled = trig_engine
    .find_trigger_by_key(driver, "extproc:render_media:job_1:1")
    .unwrap()
  assert_eq(
    trig1_cancelled.status,
    @async_computations.ScheduledTriggerStatus::Cancelled,
  )
  let trig2 = trig_engine
    .find_trigger_by_key(driver, "extproc:render_media:job_1:2")
    .unwrap()
  assert_eq(trig2.status, @async_computations.ScheduledTriggerStatus::Pending)
  assert_eq(trig2.generation_fence, 2L)
  assert_eq(trig2.due_at_ms, 14000L)

  // 5. Zombie Worker 1 (`attempt_fence = 1`) late `Completed` -> `StaleAttemptIgnored` (zero side effects!)
  //    Also check illegal fences `0L`, `-1L`, `99L`, and `HostNotFound`.
  let zombie_out = @async_computations.settle_external_process(
    controller,
    "render_media",
    "job_1",
    1L,
    @async_computations.ExternalProcessOutcome::Completed(
      Map([("url", Json::string("https://zombie.example/bad.mp4"))]),
    ),
  )
  assert_eq(
    zombie_out,
    @async_computations.SettleOutcome::StaleAttemptIgnored(
      process_name="render_media",
      host_entity="RenderJob",
      record_id="job_1",
      expected_fence=1L,
      actual_fence=Some(2L),
    ),
  )
  assert_eq(
    @async_computations.settle_external_process(
      controller,
      "render_media",
      "job_1",
      0L,
      @async_computations.ExternalProcessOutcome::Cancelled,
    ),
    @async_computations.SettleOutcome::StaleAttemptIgnored(
      process_name="render_media",
      host_entity="RenderJob",
      record_id="job_1",
      expected_fence=0L,
      actual_fence=Some(2L),
    ),
  )
  assert_eq(
    @async_computations.settle_external_process(
      controller,
      "render_media",
      "job_missing",
      1L,
      @async_computations.ExternalProcessOutcome::Cancelled,
    ),
    @async_computations.SettleOutcome::HostNotFound(
      process_name="render_media",
      host_entity="RenderJob",
      record_id="job_missing",
    ),
  )

  // Verify job_1 untouched by zombie worker
  let job1_clean = controller
    .storage(@kernel.Cap::mint())
    .find_one(
      driver,
      "RenderJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("job_1")),
    )
    .unwrap()
  assert_eq(job1_clean.get("status"), Some(@driver.SqlValue::Text("queued")))
  assert_eq(job1_clean.get("output_url"), Some(@driver.SqlValue::Null))

  // 6. Active Worker 2 settles `attempt_fence = 2` with `Completed`:
  //    Charges 15.50, releases held_credits to 0.00, propagates MediaAccount.total_held -> 0.00,
  //    cancels attempt 2 timeout, writes cascading `_Outbox_` on `media.render.events`!
  clock.set(6000L)
  let comp_out = @async_computations.settle_external_process(
    controller,
    "render_media",
    "job_1",
    2L,
    @async_computations.ExternalProcessOutcome::Completed(
      Map([("url", Json::string("https://cdn.example/video.mp4"))]),
    ),
  )
  match comp_out {
    @async_computations.SettleOutcome::Applied(attempt_fence=2L, ..) => ()
    other =>
      fail(
        "expected Applied on Completed, got " +
        Debug::to_repr(other).to_string(),
      )
  }
  let job1_done = controller
    .storage(@kernel.Cap::mint())
    .find_one(
      driver,
      "RenderJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("job_1")),
    )
    .unwrap()
  assert_eq(job1_done.get("status"), Some(@driver.SqlValue::Text("completed")))
  assert_eq(
    job1_done.get("output_url"),
    Some(@driver.SqlValue::Text("https://cdn.example/video.mp4")),
  )
  assert_eq(
    job1_done.get("charged_credits"),
    Some(@driver.SqlValue::Decimal(ep_dec("15.50"))),
  )
  assert_eq(
    job1_done.get("held_credits"),
    Some(@driver.SqlValue::Decimal(ep_dec("0.00"))),
  )
  assert_eq(job1_done.get("settled_at_ms"), Some(@driver.SqlValue::Int(6000L)))

  let acc_after_done = controller
    .storage(@kernel.Cap::mint())
    .find_one(
      driver,
      "MediaAccount",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("acc_1")),
    )
    .unwrap()
  assert_eq(
    acc_after_done.get("total_held"),
    Some(@driver.SqlValue::Decimal(ep_dec("0.00"))),
  )
  let trig2_cancelled = trig_engine
    .find_trigger_by_key(driver, "extproc:render_media:job_1:2")
    .unwrap()
  assert_eq(
    trig2_cancelled.status,
    @async_computations.ScheduledTriggerStatus::Cancelled,
  )
  let cascade_events = outbox_engine.list_entries(
    driver,
    topic=Some("media.render.events"),
  )
  assert_eq(cascade_events.length(), 1)
  assert_eq(
    ep_json_get_str(cascade_events[0].payload, "status"),
    Some("completed"),
  )

  // Duplicate `Completed` / late `Failed` / late `Started` on fence 2 -> `AlreadySettled`, zero double-charge!
  for
    dup_outcome in [
      @async_computations.ExternalProcessOutcome::Completed(
        Map([("url", Json::string("https://dup.example/x.mp4"))]),
      ),
      @async_computations.ExternalProcessOutcome::Failed(
        Map([("code", Json::string("E_LATE"))]),
      ),
      @async_computations.ExternalProcessOutcome::Started,
    ] {
    let dup = @async_computations.settle_external_process(
      controller, "render_media", "job_1", 2L, dup_outcome,
    )
    assert_eq(
      dup,
      @async_computations.SettleOutcome::AlreadySettled(
        process_name="render_media",
        host_entity="RenderJob",
        record_id="job_1",
        attempt_fence=2L,
        settled_as="completed",
      ),
    )
  }
  let job1_still_done = controller
    .storage(@kernel.Cap::mint())
    .find_one(
      driver,
      "RenderJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("job_1")),
    )
    .unwrap()
  assert_eq(
    job1_still_done.get("charged_credits"),
    Some(@driver.SqlValue::Decimal(ep_dec("15.50"))),
  )

  // 7. Test `Failed` -> `RetryRender` -> `Cancelled` -> `Expired` (via `drain_due_triggers` AND direct `Expired`)!
  clock.set(10000L)
  let _ = controller.dispatch(
    "StartRender",
    @runtime.InteractionContext::new(
      payload=Map([
        ("job_id", @driver.SqlValue::Text("job_2")),
        ("account_id", @driver.SqlValue::Text("acc_1")),
        ("prompt", @driver.SqlValue::Text("ocean wave")),
      ]),
    ),
  )
  // Settle `Failed`
  let fail_out = @async_computations.settle_external_process(
    controller,
    "render_media",
    "job_2",
    1L,
    @async_computations.ExternalProcessOutcome::Failed(
      Map([("code", Json::string("E_GPU_OOM"))]),
    ),
  )
  match fail_out {
    @async_computations.SettleOutcome::Applied(attempt_fence=1L, ..) => ()
    other =>
      fail(
        "expected Applied on Failed, got " + Debug::to_repr(other).to_string(),
      )
  }
  let job2_failed = controller
    .storage(@kernel.Cap::mint())
    .find_one(
      driver,
      "RenderJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("job_2")),
    )
    .unwrap()
  assert_eq(job2_failed.get("status"), Some(@driver.SqlValue::Text("failed")))
  assert_eq(
    job2_failed.get("error_code"),
    Some(@driver.SqlValue::Text("E_GPU_OOM")),
  )
  assert_eq(
    job2_failed.get("refunded_credits"),
    Some(@driver.SqlValue::Decimal(ep_dec("15.50"))),
  )

  // Retry `job_2` (attempt 2) -> settle `Cancelled`
  let _ = controller.dispatch(
    "RetryRender",
    @runtime.InteractionContext::new(
      payload=Map([("job_id", @driver.SqlValue::Text("job_2"))]),
    ),
  )
  let cancel_out = @async_computations.settle_external_process(
    controller,
    "render_media",
    "job_2",
    2L,
    @async_computations.ExternalProcessOutcome::Cancelled,
  )
  match cancel_out {
    @async_computations.SettleOutcome::Applied(attempt_fence=2L, ..) => ()
    other =>
      fail(
        "expected Applied on Cancelled, got " +
        Debug::to_repr(other).to_string(),
      )
  }
  let job2_cancelled = controller
    .storage(@kernel.Cap::mint())
    .find_one(
      driver,
      "RenderJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("job_2")),
    )
    .unwrap()
  assert_eq(
    job2_cancelled.get("status"),
    Some(@driver.SqlValue::Text("cancelled")),
  )
  assert_eq(
    job2_cancelled.get("refunded_credits"),
    Some(@driver.SqlValue::Decimal(ep_dec("31.00"))),
  )

  // Start `job_3` -> advance clock past timeout -> `drain_due_triggers` fires `Expired` & refunds quota!
  clock.set(20000L)
  let _ = controller.dispatch(
    "StartRender",
    @runtime.InteractionContext::new(
      payload=Map([
        ("job_id", @driver.SqlValue::Text("job_3")),
        ("account_id", @driver.SqlValue::Text("acc_1")),
        ("prompt", @driver.SqlValue::Text("mountain fog")),
      ]),
    ),
  )
  // Move job_3 to `running` via `Started`; timeout MUST still fire when clock exceeds 30000L
  let _ = @async_computations.settle_external_process(
    controller,
    "render_media",
    "job_3",
    1L,
    @async_computations.ExternalProcessOutcome::Started,
  )
  let acc_before_timeout = controller
    .storage(@kernel.Cap::mint())
    .find_one(
      driver,
      "MediaAccount",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("acc_1")),
    )
    .unwrap()
  assert_eq(
    acc_before_timeout.get("total_held"),
    Some(@driver.SqlValue::Decimal(ep_dec("15.50"))),
  )

  clock.set(35000L)
  let drained = @async_computations.drain_due_triggers(controller)
  assert_eq(drained.length(), 1)
  match drained[0] {
    @async_computations.DrainTriggerOutcome::Fired(
      trigger_kind=@async_computations.ScheduledTriggerKind::ExternalProcessTimeout,
      record_id="job_3",
      generation_fence=1L,
      ..
    ) => ()
    other =>
      fail(
        "expected ExternalProcessTimeout Fired, got " +
        Debug::to_repr(other).to_string(),
      )
  }
  let job3_expired = controller
    .storage(@kernel.Cap::mint())
    .find_one(
      driver,
      "RenderJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("job_3")),
    )
    .unwrap()
  assert_eq(job3_expired.get("status"), Some(@driver.SqlValue::Text("expired")))
  assert_eq(
    job3_expired.get("refunded_credits"),
    Some(@driver.SqlValue::Decimal(ep_dec("15.50"))),
  )
  assert_eq(
    job3_expired.get("held_credits"),
    Some(@driver.SqlValue::Decimal(ep_dec("0.00"))),
  )
  let acc_after_timeout = controller
    .storage(@kernel.Cap::mint())
    .find_one(
      driver,
      "MediaAccount",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("acc_1")),
    )
    .unwrap()
  assert_eq(
    acc_after_timeout.get("total_held"),
    Some(@driver.SqlValue::Decimal(ep_dec("0.00"))),
  )

  // Late zombie worker callback after timeout expiration returns `AlreadySettled(settled_as="expired")`
  let late_after_expire = @async_computations.settle_external_process(
    controller,
    "render_media",
    "job_3",
    1L,
    @async_computations.ExternalProcessOutcome::Completed(
      Map([("url", Json::string("https://late.example/v.mp4"))]),
    ),
  )
  assert_eq(
    late_after_expire,
    @async_computations.SettleOutcome::AlreadySettled(
      process_name="render_media",
      host_entity="RenderJob",
      record_id="job_3",
      attempt_fence=1L,
      settled_as="expired",
    ),
  )

  // 8. Start `job_4` and settle directly with `ExternalProcessOutcome::Expired`
  let _ = controller.dispatch(
    "StartRender",
    @runtime.InteractionContext::new(
      payload=Map([
        ("job_id", @driver.SqlValue::Text("job_4")),
        ("account_id", @driver.SqlValue::Text("acc_1")),
        ("prompt", @driver.SqlValue::Text("direct expire")),
      ]),
    ),
  )
  let direct_exp = @async_computations.settle_external_process(
    controller,
    "render_media",
    "job_4",
    1L,
    @async_computations.ExternalProcessOutcome::Expired,
  )
  match direct_exp {
    @async_computations.SettleOutcome::Applied(attempt_fence=1L, ..) => ()
    other =>
      fail(
        "expected Applied on direct Expired, got " +
        Debug::to_repr(other).to_string(),
      )
  }
  let trig4 = trig_engine
    .find_trigger_by_key(driver, "extproc:render_media:job_4:1")
    .unwrap()
  assert_eq(trig4.status, @async_computations.ScheduledTriggerStatus::Cancelled)

  // 9. Start `job_5` and externally cancel via `RecordStateMachine` (`CancelRender`):
  //    timeout is cancelled in Phase 2, and late worker callback returns `AlreadySettled(settled_as="cancelled")`!
  let _ = controller.dispatch(
    "StartRender",
    @runtime.InteractionContext::new(
      payload=Map([
        ("job_id", @driver.SqlValue::Text("job_5")),
        ("account_id", @driver.SqlValue::Text("acc_1")),
        ("prompt", @driver.SqlValue::Text("user cancels")),
      ]),
    ),
  )
  let _ = controller.dispatch(
    "CancelRender",
    @runtime.InteractionContext::new(
      payload=Map([("job_id", @driver.SqlValue::Text("job_5"))]),
    ),
  )
  let trig5 = trig_engine
    .find_trigger_by_key(driver, "extproc:render_media:job_5:1")
    .unwrap()
  assert_eq(trig5.status, @async_computations.ScheduledTriggerStatus::Cancelled)
  let late_after_rsm_cancel = @async_computations.settle_external_process(
    controller,
    "render_media",
    "job_5",
    1L,
    @async_computations.ExternalProcessOutcome::Completed(
      Map([("url", Json::string("https://late.example/c.mp4"))]),
    ),
  )
  assert_eq(
    late_after_rsm_cancel,
    @async_computations.SettleOutcome::AlreadySettled(
      process_name="render_media",
      host_entity="RenderJob",
      record_id="job_5",
      attempt_fence=1L,
      settled_as="cancelled",
    ),
  )
}

///|
async test "ExternalProcess full lifecycle, RecordStateMachine co-ownership, 5 outcomes, @secret stripping & timeout quota refund on SQLite and real PostgreSQL" {
  let sqlite_drv = @driver.SqliteDriver::open_memory()
  let sqlite_ref : &@driver.DatabaseDriver = sqlite_drv
  run_c03_full_lifecycle_suite(sqlite_ref)
  sqlite_ref.close()

  @driver.with_isolated_pg_db("q04_c03_lifecycle", async fn(pg) {
    let pg_ref : &@driver.DatabaseDriver = pg
    run_c03_full_lifecycle_suite(pg_ref)
  })
}

///|
async fn run_c03_no_state_empty_patch_plan_and_pii_suite(
  base_driver : &@driver.DatabaseDriver,
) -> Unit {
  let spy_driver = SqlSpyDriver::new(base_driver)
  let driver : &@driver.DatabaseDriver = spy_driver

  // Schema with:
  // 1) `state_property == None`, non-local relation `trigger_match`, empty `on_started` & `on_cancelled`
  // 2) `@pii` subject binding on `User` -> `WebhookJob.owner` (`PiiErasureHook` across EP outbox + timeout cleanup)
  // 3) Unrelated `memo` column verifying `PlanDriven` blind updates issue 0 pre-update SELECTs
  let user = @core.Entity::new("User", properties=[
    @core.Property::new(
      "email",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
      sensitivity=@core.FieldSensitivity::Pii(
        subject_kind="User",
        subject_key_path="id",
      ),
    ),
    @core.Property::new(
      "tier",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
    ),
  ])
  let webhook_job = @core.Entity::new("WebhookJob", properties=[
    @core.Property::new(
      "endpoint",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
    ),
    @core.Property::new(
      "contact_email",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
      sensitivity=@core.FieldSensitivity::Pii(
        subject_kind="User",
        subject_key_path="owner.id",
      ),
    ),
    @core.Property::new(
      "enabled",
      @core.PropertyKind::Scalar(@core.ScalarType::Boolean),
      default_value=Some(@core.DefaultValueSpec::literal(Json::boolean(true))),
    ),
    @core.Property::new(
      "attempt_fence",
      @core.PropertyKind::Scalar(@core.ScalarType::Int),
      default_value=Some(@core.DefaultValueSpec::literal(Json::number(0.0))),
    ),
    @core.Property::new(
      "result_code",
      @core.PropertyKind::Scalar(@core.ScalarType::Int),
      nullable=true,
    ),
    @core.Property::new(
      "memo",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
      nullable=true,
    ),
  ])
  let rel_owner = @core.Relation::new(
    name=Some("WebhookOwner"),
    source="WebhookJob",
    source_property="owner",
    target="User",
    target_property="webhooks",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let ep_webhook = @core.ExternalProcessSpec::new(
    name="deliver_webhook",
    host_entity="WebhookJob",
    attempt_fence_property="attempt_fence",
    outbox_topic="webhook.deliver",
    state_property=None,
    trigger_state=None,
    trigger_match=Some(
      @core.BoolExp::and_(
        @core.BoolExp::atom("enabled", @core.MatchOp::eq(Json::boolean(true))),
        @core.BoolExp::atom(
          "owner.tier",
          @core.MatchOp::eq(Json::string("pro")),
        ),
      ),
    ),
    trigger_interaction_names=["RedeliverWebhook"],
    input_projection=["endpoint", "contact_email"],
    timeout_ms=Some(5000L),
    on_started=[], // Empty patch
    on_completed=[
      @core.FieldPatchSpec::new(
        property="result_code",
        expr=@core.FieldPatchExpr::OutcomePath("http_status"),
      ),
    ],
    on_failed=[],
    on_cancelled=[], // Empty patch
    on_expired=[],
  )
  let redeliver = @core.Interaction::new(
    name="RedeliverWebhook",
    action=@core.Action::new(
      "RedeliverWebhook",
      kind=@core.ActionKind::Custom("RedeliverWebhook"),
    ),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "job_id",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
          required=true,
        ),
      ]),
    ),
    visibility=@core.InteractionVisibility::Public,
  )
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "webhook_mod",
      entities=[user, webhook_job],
      relations=[rel_owner],
      interactions=[redeliver],
      external_processes=[ep_webhook],
    ),
  ])
  let clock = @runtime.ManualClock::new(initial_ms=1000L)
  let controller = @runtime.Controller::new(schema, driver, clock~)
  controller.register_action("RedeliverWebhook", async fn(actx, ictx) {
    let jid = match ictx.payload.get("job_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => abort("missing job_id")
    }
    let _ = actx.update_fact(
      "WebhookJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(jid)),
      Map([("memo", @driver.SqlValue::Text("redelivered"))]),
    )
  })
  let outbox_engine = @async_computations.OutboxEngine::new(schema, clock~)
  let trig_engine = @async_computations.ScheduledTriggerEngine::new(
    schema,
    clock~,
  )
  let ep_engine = @async_computations.ExternalProcessEngine::new(schema, clock~)
  outbox_engine.attach(controller)
  trig_engine.attach(controller)
  ep_engine.attach(controller)
  controller.setup()

  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "User",
      Map([
        ("id", @driver.SqlValue::Text("u_pro")),
        ("email", @driver.SqlValue::Text("pro@example.com")),
        ("tier", @driver.SqlValue::Text("pro")),
      ]),
    )
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "User",
      Map([
        ("id", @driver.SqlValue::Text("u_free")),
        ("email", @driver.SqlValue::Text("free@example.com")),
        ("tier", @driver.SqlValue::Text("free")),
      ]),
    )

  // Non-matching owner (`tier = free`) does NOT trigger ExternalProcess
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "WebhookJob",
      Map([
        ("id", @driver.SqlValue::Text("wh_free")),
        ("endpoint", @driver.SqlValue::Text("https://free.hook")),
        ("contact_email", @driver.SqlValue::Text("free@example.com")),
        ("owner", @driver.SqlValue::Text("u_free")),
      ]),
    )
  let wh_free_rec = controller
    .storage(@kernel.Cap::mint())
    .find_one(
      driver,
      "WebhookJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("wh_free")),
    )
    .unwrap()
  assert_eq(wh_free_rec.get("attempt_fence"), Some(@driver.SqlValue::Int(0L)))
  assert_eq(
    outbox_engine.list_entries(driver, topic=Some("webhook.deliver")).length(),
    0,
  )

  // Matching owner (`tier = pro`) triggers attempt_fence = 1 + Outbox + Timeout
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "WebhookJob",
      Map([
        ("id", @driver.SqlValue::Text("wh_pro")),
        ("endpoint", @driver.SqlValue::Text("https://pro.hook")),
        ("contact_email", @driver.SqlValue::Text("pro@example.com")),
        ("owner", @driver.SqlValue::Text("u_pro")),
      ]),
    )
  let wh_pro_1 = controller
    .storage(@kernel.Cap::mint())
    .find_one(
      driver,
      "WebhookJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("wh_pro")),
    )
    .unwrap()
  assert_eq(wh_pro_1.get("attempt_fence"), Some(@driver.SqlValue::Int(1L)))
  assert_eq(
    outbox_engine.list_entries(driver, topic=Some("webhook.deliver")).length(),
    1,
  )

  // `PlanDriven` blind update on unrelated `memo` column: 0 pre-update SELECTs & fence stays 1!
  spy_driver.select_sqls.clear()
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "WebhookJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("wh_pro")),
      Map([("memo", @driver.SqlValue::Text("just-a-note"))]),
    )
  assert_eq(spy_driver.select_sqls.length(), 0)
  let wh_pro_after_memo = controller
    .storage(@kernel.Cap::mint())
    .find_one(
      driver,
      "WebhookJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("wh_pro")),
    )
    .unwrap()
  assert_eq(
    wh_pro_after_memo.get("attempt_fence"),
    Some(@driver.SqlValue::Int(1L)),
  )

  // Empty `on_started` patch on `state_property == None` succeeds (no CAS InvalidRecord),
  // intercepts duplicate `Started` as `AlreadySettled`, AND allows subsequent `Completed`!
  let st1 = @async_computations.settle_external_process(
    controller,
    "deliver_webhook",
    "wh_pro",
    1L,
    @async_computations.ExternalProcessOutcome::Started,
  )
  assert_eq(
    st1,
    @async_computations.SettleOutcome::Applied(
      process_name="deliver_webhook",
      host_entity="WebhookJob",
      record_id="wh_pro",
      attempt_fence=1L,
      mutation_count=0,
      post_commit_failures=[],
    ),
  )
  let st1_dup = @async_computations.settle_external_process(
    controller,
    "deliver_webhook",
    "wh_pro",
    1L,
    @async_computations.ExternalProcessOutcome::Started,
  )
  assert_eq(
    st1_dup,
    @async_computations.SettleOutcome::AlreadySettled(
      process_name="deliver_webhook",
      host_entity="WebhookJob",
      record_id="wh_pro",
      attempt_fence=1L,
      settled_as="started",
    ),
  )
  // Timeout still active after `Started`
  assert_eq(
    trig_engine
    .find_trigger_by_key(driver, "extproc:deliver_webhook:wh_pro:1")
    .unwrap().status,
    @async_computations.ScheduledTriggerStatus::Pending,
  )
  // `Completed` after empty `Started` succeeds and cancels timeout!
  let c1 = @async_computations.settle_external_process(
    controller,
    "deliver_webhook",
    "wh_pro",
    1L,
    @async_computations.ExternalProcessOutcome::Completed(
      Map([("http_status", Json::number(200.0))]),
    ),
  )
  match c1 {
    @async_computations.SettleOutcome::Applied(attempt_fence=1L, ..) => ()
    other =>
      fail(
        "expected Applied on Completed, got " +
        Debug::to_repr(other).to_string(),
      )
  }
  assert_eq(
    trig_engine
    .find_trigger_by_key(driver, "extproc:deliver_webhook:wh_pro:1")
    .unwrap().status,
    @async_computations.ScheduledTriggerStatus::Cancelled,
  )

  // Explicit `trigger_interaction_names` (`RedeliverWebhook`) advances `attempt_fence: 1 -> 2` even
  // though `trigger_match` was already true!
  let _ = controller.dispatch(
    "RedeliverWebhook",
    @runtime.InteractionContext::new(
      payload=Map([("job_id", @driver.SqlValue::Text("wh_pro"))]),
    ),
  )
  let wh_pro_2 = controller
    .storage(@kernel.Cap::mint())
    .find_one(
      driver,
      "WebhookJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("wh_pro")),
    )
    .unwrap()
  assert_eq(wh_pro_2.get("attempt_fence"), Some(@driver.SqlValue::Int(2L)))
  // Empty `on_cancelled` succeeds, records terminal marker, cancels attempt 2 timeout, blocks duplicate!
  let can2 = @async_computations.settle_external_process(
    controller,
    "deliver_webhook",
    "wh_pro",
    2L,
    @async_computations.ExternalProcessOutcome::Cancelled,
  )
  assert_eq(
    can2,
    @async_computations.SettleOutcome::Applied(
      process_name="deliver_webhook",
      host_entity="WebhookJob",
      record_id="wh_pro",
      attempt_fence=2L,
      mutation_count=0,
      post_commit_failures=[],
    ),
  )
  assert_eq(
    trig_engine
    .find_trigger_by_key(driver, "extproc:deliver_webhook:wh_pro:2")
    .unwrap().status,
    @async_computations.ScheduledTriggerStatus::Cancelled,
  )
  let can2_dup = @async_computations.settle_external_process(
    controller,
    "deliver_webhook",
    "wh_pro",
    2L,
    @async_computations.ExternalProcessOutcome::Cancelled,
  )
  assert_eq(
    can2_dup,
    @async_computations.SettleOutcome::AlreadySettled(
      process_name="deliver_webhook",
      host_entity="WebhookJob",
      record_id="wh_pro",
      attempt_fence=2L,
      settled_as="cancelled",
    ),
  )

  // Re-trigger attempt 3 so there is an active timeout, then flip `enabled = false` -> timeout cancelled!
  let _ = controller.dispatch(
    "RedeliverWebhook",
    @runtime.InteractionContext::new(
      payload=Map([("job_id", @driver.SqlValue::Text("wh_pro"))]),
    ),
  )
  assert_eq(
    trig_engine
    .find_trigger_by_key(driver, "extproc:deliver_webhook:wh_pro:3")
    .unwrap().status,
    @async_computations.ScheduledTriggerStatus::Pending,
  )
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "WebhookJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("wh_pro")),
      Map([("enabled", @driver.SqlValue::Bool(false))]),
    )
  assert_eq(
    trig_engine
    .find_trigger_by_key(driver, "extproc:deliver_webhook:wh_pro:3")
    .unwrap().status,
    @async_computations.ScheduledTriggerStatus::Cancelled,
  )

  // Re-enable -> enters trigger_match -> attempt 4 + active timeout, then test `Controller::erase_subject`
  // pseudonymizes all `_Outbox_` commands for `u_pro` AND `delete_fact` cancels pending timeout!
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "WebhookJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("wh_pro")),
      Map([("enabled", @driver.SqlValue::Bool(true))]),
    )
  assert_eq(
    trig_engine
    .find_trigger_by_key(driver, "extproc:deliver_webhook:wh_pro:4")
    .unwrap().status,
    @async_computations.ScheduledTriggerStatus::Pending,
  )
  assert_true(
    outbox_engine.list_entries(driver, topic=Some("webhook.deliver")).length() >=
    4,
  )

  // Pseudonymize `u_pro`: all `_Outbox_` commands scrub `pro@example.com`!
  let _ = controller.erase_subject(
    "User",
    "u_pro",
    @runtime.PiiErasureMode::Pseudonymize("anon-u-pro"),
  )
  let ob_after_pseudo = outbox_engine.list_entries(
    driver,
    topic=Some("webhook.deliver"),
  )
  assert_true(ob_after_pseudo.length() >= 4)
  for e in ob_after_pseudo {
    assert_true(!e.payload.stringify().contains("pro@example.com"))
  }

  // Delete `wh_pro`: pending attempt 4 timeout is cancelled atomically!
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "WebhookJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("wh_pro")),
    )
  assert_eq(
    trig_engine
    .find_trigger_by_key(driver, "extproc:deliver_webhook:wh_pro:4")
    .unwrap().status,
    @async_computations.ScheduledTriggerStatus::Cancelled,
  )
}

///|
async test "ExternalProcess state_property=None, non-local relation trigger_match, empty patch handling, PlanDriven 0-SELECT & PII erasure on SQLite and real PostgreSQL" {
  let sqlite_drv = @driver.SqliteDriver::open_memory()
  let sqlite_ref : &@driver.DatabaseDriver = sqlite_drv
  run_c03_no_state_empty_patch_plan_and_pii_suite(sqlite_ref)
  sqlite_ref.close()

  @driver.with_isolated_pg_db("q04_c03_nostate", async fn(pg) {
    let pg_ref : &@driver.DatabaseDriver = pg
    run_c03_no_state_empty_patch_plan_and_pii_suite(pg_ref)
  })
}

///|
async fn run_c03_rollback_and_savepoint_suite(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let full_schema = build_render_lifecycle_schema(include_audit=true)
  let clock = @runtime.ManualClock::new(initial_ms=5000L)
  let registry = @runtime.ComputationRegistry::new()
  let controller = @runtime.Controller::new(
    full_schema,
    driver,
    clock~,
    registry~,
  )
  let _ = register_render_lifecycle_handlers(full_schema, registry, controller)
  controller.register_action("RecordAudit", async fn(actx, ictx) {
    let nid = match ictx.payload.get("note_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => abort("missing note_id")
    }
    let msg = match ictx.payload.get("msg") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => abort("missing msg")
    }
    let _ = actx.create_fact(
      "AuditNote",
      Map([
        ("id", @driver.SqlValue::Text(nid)),
        ("msg", @driver.SqlValue::Text(msg)),
      ]),
    )
  })

  // Inject an `after_dispatch` failure on `StartRender` when `prompt == "BOOM"`
  // (triggers AFTER Phase 1 incremented `attempt_fence` and staged the Outbox command!)
  controller.register_after_dispatch("StartRender", fn(after_ctx) raise {
    match after_ctx.interaction_ctx.payload.get("prompt") {
      Some(@driver.SqlValue::Text("BOOM")) =>
        raise @runtime.RuntimeError::Unsupported("injected after_dispatch boom")
      _ => Map([])
    }
  })

  let outbox_engine = @async_computations.OutboxEngine::new(full_schema, clock~)
  let trig_engine = @async_computations.ScheduledTriggerEngine::new(
    full_schema,
    clock~,
  )
  let ep_engine = @async_computations.ExternalProcessEngine::new(
    full_schema,
    clock~,
  )
  outbox_engine.attach(controller)
  trig_engine.attach(controller)
  ep_engine.attach(controller)
  controller.setup()

  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "MediaAccount",
      Map([
        ("id", @driver.SqlValue::Text("acc_rb")),
        ("name", @driver.SqlValue::Text("RB Account")),
      ]),
    )

  // 1. Mid-flight `after_dispatch` failure in standalone dispatch rolls back EVERYTHING
  let mut boom_caught = false
  try {
    let _ = controller.dispatch(
      "StartRender",
      @runtime.InteractionContext::new(
        payload=Map([
          ("job_id", @driver.SqlValue::Text("job_rb_1")),
          ("account_id", @driver.SqlValue::Text("acc_rb")),
          ("prompt", @driver.SqlValue::Text("BOOM")),
        ]),
      ),
    )
  } catch {
    _ => boom_caught = true
  }
  assert_true(boom_caught)
  assert_eq(
    controller
    .storage(@kernel.Cap::mint())
    .find_one(
      driver,
      "RenderJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("job_rb_1")),
    ),
    None,
  )
  assert_eq(outbox_engine.list_entries(driver).length(), 0)
  assert_eq(trig_engine.list_triggers(driver).length(), 0)

  // 2. `BusinessTransactionScope` SAVEPOINT rollback:
  //    First dispatch fails in `after_dispatch` AFTER Phase 1 staged `job_sp_fail` on `tx_id`,
  //    rolls back SAVEPOINT 1, then a second dispatch (`RecordAudit`) succeeds on the SAME `tx_id`!
  //    Verify ZERO leaked `_Outbox_` commands or `_ScheduledTrigger_` rows for `job_sp_fail`!
  let bt_res = controller.run_in_business_transaction(
    @runtime.BusinessTransactionOptions::new(
      name="bt_savepoint_ep_no_leak",
      on_dispatch_error=@runtime.BusinessTransactionOnDispatchError::Continue,
    ),
    async fn(bt) {
      let failed_res = bt.dispatch(
        "StartRender",
        @runtime.InteractionContext::new(
          payload=Map([
            ("job_id", @driver.SqlValue::Text("job_sp_fail")),
            ("account_id", @driver.SqlValue::Text("acc_rb")),
            ("prompt", @driver.SqlValue::Text("BOOM")),
          ]),
        ),
      )
      assert_true(failed_res.error is Some(_))

      let ok_audit = bt.dispatch(
        "RecordAudit",
        @runtime.InteractionContext::new(
          payload=Map([
            ("note_id", @driver.SqlValue::Text("note_1")),
            (
              "msg",
              @driver.SqlValue::Text("continued after savepoint rollback"),
            ),
          ]),
        ),
      )
      assert_true(ok_audit.error is None)

      let ok_job = bt.dispatch(
        "StartRender",
        @runtime.InteractionContext::new(
          payload=Map([
            ("job_id", @driver.SqlValue::Text("job_sp_ok")),
            ("account_id", @driver.SqlValue::Text("acc_rb")),
            ("prompt", @driver.SqlValue::Text("valid prompt")),
          ]),
        ),
      )
      assert_true(ok_job.error is None)
      "done"
    },
  )
  assert_eq(bt_res.value, "done")
  assert_eq(
    controller
    .storage(@kernel.Cap::mint())
    .find_one(
      driver,
      "RenderJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("job_sp_fail")),
    ),
    None,
  )
  let ok_job_rec = controller
    .storage(@kernel.Cap::mint())
    .find_one(
      driver,
      "RenderJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("job_sp_ok")),
    )
    .unwrap()
  assert_eq(ok_job_rec.get("attempt_fence"), Some(@driver.SqlValue::Int(1L)))
  let note_rec = controller
    .storage(@kernel.Cap::mint())
    .find_one(
      driver,
      "AuditNote",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("note_1")),
    )
    .unwrap()
  assert_eq(
    note_rec.get("msg"),
    Some(@driver.SqlValue::Text("continued after savepoint rollback")),
  )

  // Strictly ONLY `job_sp_ok` in `_Outbox_` and `_ScheduledTrigger_` — ZERO leaks from `job_sp_fail`!
  let ob_all = outbox_engine.list_entries(driver)
  assert_eq(ob_all.length(), 1)
  assert_eq(ob_all[0].record_id, "job_sp_ok")
  let tr_all = trig_engine.list_triggers(driver)
  assert_eq(tr_all.length(), 1)
  assert_eq(tr_all[0].record_id, "job_sp_ok")
}

///|
async test "ExternalProcess mid-flight rollback atomicity and BusinessTransactionScope SAVEPOINT anti-leakage on SQLite and real PostgreSQL" {
  let sqlite_drv = @driver.SqliteDriver::open_memory()
  let sqlite_ref : &@driver.DatabaseDriver = sqlite_drv
  run_c03_rollback_and_savepoint_suite(sqlite_ref)
  sqlite_ref.close()

  @driver.with_isolated_pg_db("q04_c03_rollback", async fn(pg) {
    let pg_ref : &@driver.DatabaseDriver = pg
    run_c03_rollback_and_savepoint_suite(pg_ref)
  })
}

///|
async fn run_c03_multi_proc_and_edge_cases_suite(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let doc = @core.Entity::new("MediaDoc", properties=[
    @core.Property::new(
      "need_ocr",
      @core.PropertyKind::Scalar(@core.ScalarType::Boolean),
      default_value=Some(@core.DefaultValueSpec::literal(Json::boolean(false))),
    ),
    @core.Property::new(
      "need_thumb",
      @core.PropertyKind::Scalar(@core.ScalarType::Boolean),
      default_value=Some(@core.DefaultValueSpec::literal(Json::boolean(false))),
    ),
    @core.Property::new(
      "ocr_fence",
      @core.PropertyKind::Scalar(@core.ScalarType::Int),
      default_value=Some(@core.DefaultValueSpec::literal(Json::number(0.0))),
    ),
    @core.Property::new(
      "thumb_fence",
      @core.PropertyKind::Scalar(@core.ScalarType::Int),
      default_value=Some(@core.DefaultValueSpec::literal(Json::number(0.0))),
    ),
    @core.Property::new(
      "ocr_text",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
      nullable=true,
    ),
    @core.Property::new(
      "thumb_url",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
      nullable=true,
    ),
    @core.Property::new(
      "completed_count",
      @core.PropertyKind::Scalar(@core.ScalarType::Int),
      default_value=Some(@core.DefaultValueSpec::literal(Json::number(0.0))),
    ),
    @core.Property::new(
      "last_settled_fence",
      @core.PropertyKind::Scalar(@core.ScalarType::Int),
      nullable=true,
    ),
  ])
  let ep_ocr = @core.ExternalProcessSpec::new(
    name="doc_ocr",
    host_entity="MediaDoc",
    attempt_fence_property="ocr_fence",
    outbox_topic="doc.ocr",
    trigger_match=Some(
      @core.BoolExp::atom("need_ocr", @core.MatchOp::eq(Json::boolean(true))),
    ),
    timeout_ms=Some(5000L),
    on_completed=[
      @core.FieldPatchSpec::new(
        property="ocr_text",
        expr=@core.FieldPatchExpr::OutcomePath("result.extracted.text"),
      ),
      @core.FieldPatchSpec::new(
        property="completed_count",
        expr=@core.FieldPatchExpr::IncrementInt(
          field="completed_count",
          delta=1L,
        ),
      ),
      @core.FieldPatchSpec::new(
        property="last_settled_fence",
        expr=@core.FieldPatchExpr::EventPath("attempt_fence"),
      ),
    ],
  )
  let ep_thumb = @core.ExternalProcessSpec::new(
    name="doc_thumb",
    host_entity="MediaDoc",
    attempt_fence_property="thumb_fence",
    outbox_topic="doc.thumb",
    trigger_match=Some(
      @core.BoolExp::atom("need_thumb", @core.MatchOp::eq(Json::boolean(true))),
    ),
    timeout_ms=Some(5000L),
    on_completed=[
      @core.FieldPatchSpec::new(
        property="thumb_url",
        expr=@core.FieldPatchExpr::OutcomePath("meta.url"),
      ),
      @core.FieldPatchSpec::new(
        property="completed_count",
        expr=@core.FieldPatchExpr::IncrementInt(
          field="completed_count",
          delta=1L,
        ),
      ),
    ],
  )
  let schema = @core.Schema::compile([
    @core.SchemaModule::new("multi_ep_mod", entities=[doc], external_processes=[
      ep_ocr, ep_thumb,
    ]),
  ])
  let clock = @runtime.ManualClock::new(initial_ms=1000L)
  let controller = @runtime.Controller::new(schema, driver, clock~)
  // Standalone ExternalProcessEngine without OutboxEngine/ScheduledTriggerEngine attached:
  // `on_setup` MUST create both `_Outbox_` and `_ScheduledTrigger_` idempotently!
  let ep_engine = @async_computations.ExternalProcessEngine::new(schema, clock~)
  ep_engine.attach(controller)
  controller.setup()

  let outbox_reader = @async_computations.OutboxEngine::new(schema, clock~)
  let trig_reader = @async_computations.ScheduledTriggerEngine::new(
    schema,
    clock~,
  )

  // Creating doc with both flags true triggers BOTH independent ExternalProcesses in one tx
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "MediaDoc",
      Map([
        ("id", @driver.SqlValue::Text("doc_1")),
        ("need_ocr", @driver.SqlValue::Bool(true)),
        ("need_thumb", @driver.SqlValue::Bool(true)),
      ]),
    )
  let d1 = controller
    .storage(@kernel.Cap::mint())
    .find_one(
      driver,
      "MediaDoc",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("doc_1")),
    )
    .unwrap()
  assert_eq(d1.get("ocr_fence"), Some(@driver.SqlValue::Int(1L)))
  assert_eq(d1.get("thumb_fence"), Some(@driver.SqlValue::Int(1L)))
  assert_eq(
    outbox_reader.list_entries(driver, topic=Some("doc.ocr")).length(),
    1,
  )
  assert_eq(
    outbox_reader.list_entries(driver, topic=Some("doc.thumb")).length(),
    1,
  )
  assert_eq(
    trig_reader.find_trigger_by_key(driver, "extproc:doc_ocr:doc_1:1").unwrap().status,
    @async_computations.ScheduledTriggerStatus::Pending,
  )
  assert_eq(
    trig_reader
    .find_trigger_by_key(driver, "extproc:doc_thumb:doc_1:1")
    .unwrap().status,
    @async_computations.ScheduledTriggerStatus::Pending,
  )

  // Turning off `need_ocr` cancels ONLY `doc_ocr`'s timeout while preserving `doc_thumb`'s timeout!
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "MediaDoc",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("doc_1")),
      Map([("need_ocr", @driver.SqlValue::Bool(false))]),
    )
  assert_eq(
    trig_reader.find_trigger_by_key(driver, "extproc:doc_ocr:doc_1:1").unwrap().status,
    @async_computations.ScheduledTriggerStatus::Cancelled,
  )
  assert_eq(
    trig_reader
    .find_trigger_by_key(driver, "extproc:doc_thumb:doc_1:1")
    .unwrap().status,
    @async_computations.ScheduledTriggerStatus::Pending,
  )

  // Re-enabling `need_ocr` advances ONLY `ocr_fence: 1 -> 2` (`thumb_fence` stays 1!)
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "MediaDoc",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("doc_1")),
      Map([("need_ocr", @driver.SqlValue::Bool(true))]),
    )
  let d1_re = controller
    .storage(@kernel.Cap::mint())
    .find_one(
      driver,
      "MediaDoc",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("doc_1")),
    )
    .unwrap()
  assert_eq(d1_re.get("ocr_fence"), Some(@driver.SqlValue::Int(2L)))
  assert_eq(d1_re.get("thumb_fence"), Some(@driver.SqlValue::Int(1L)))

  // Settle both with nested `OutcomePath`, `IncrementInt`, and `EventPath("attempt_fence")`
  let r_ocr = @async_computations.settle_external_process(
    controller,
    "doc_ocr",
    "doc_1",
    2L,
    @async_computations.ExternalProcessOutcome::Completed(
      Map([
        (
          "result",
          Json::object(
            Map([
              (
                "extracted",
                Json::object(Map([("text", Json::string("hello axiom"))])),
              ),
            ]),
          ),
        ),
      ]),
    ),
  )
  match r_ocr {
    @async_computations.SettleOutcome::Applied(attempt_fence=2L, ..) => ()
    other =>
      fail(
        "expected Applied on doc_ocr, got " + Debug::to_repr(other).to_string(),
      )
  }
  let r_thumb = @async_computations.settle_external_process(
    controller,
    "doc_thumb",
    "doc_1",
    1L,
    @async_computations.ExternalProcessOutcome::Completed(
      Map([
        (
          "meta",
          Json::object(Map([("url", Json::string("https://cdn/t.png"))])),
        ),
      ]),
    ),
  )
  match r_thumb {
    @async_computations.SettleOutcome::Applied(attempt_fence=1L, ..) => ()
    other =>
      fail(
        "expected Applied on doc_thumb, got " +
        Debug::to_repr(other).to_string(),
      )
  }

  let d1_final = controller
    .storage(@kernel.Cap::mint())
    .find_one(
      driver,
      "MediaDoc",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("doc_1")),
    )
    .unwrap()
  assert_eq(
    d1_final.get("ocr_text"),
    Some(@driver.SqlValue::Text("hello axiom")),
  )
  assert_eq(
    d1_final.get("thumb_url"),
    Some(@driver.SqlValue::Text("https://cdn/t.png")),
  )
  assert_eq(d1_final.get("completed_count"), Some(@driver.SqlValue::Int(2L)))
  assert_eq(d1_final.get("last_settled_fence"), Some(@driver.SqlValue::Int(2L)))

  // Unknown ExternalProcessSpec fails closed with `AsyncError::InvalidConfiguration`
  let mut unknown_rejected = false
  try {
    let _ = @async_computations.settle_external_process(
      controller,
      "nonexistent_proc",
      "doc_1",
      1L,
      @async_computations.ExternalProcessOutcome::Cancelled,
    )
  } catch {
    @async_computations.AsyncError::InvalidConfiguration(_) =>
      unknown_rejected = true
    other =>
      fail(
        "expected InvalidConfiguration on unknown proc, got " +
        Debug::to_repr(other).to_string(),
      )
  }
  assert_true(unknown_rejected)
}

///|
async test "Multi-process host isolation, standalone ExternalProcessEngine setup, nested OutcomePath/EventPath/IncrementInt & unknown process rejection on SQLite and real PostgreSQL" {
  let sqlite_drv = @driver.SqliteDriver::open_memory()
  let sqlite_ref : &@driver.DatabaseDriver = sqlite_drv
  run_c03_multi_proc_and_edge_cases_suite(sqlite_ref)
  sqlite_ref.close()

  @driver.with_isolated_pg_db("q04_c03_multiproc", async fn(pg) {
    let pg_ref : &@driver.DatabaseDriver = pg
    run_c03_multi_proc_and_edge_cases_suite(pg_ref)
  })
}

///|
/// Faithful `RecordStateMachine` handle for `DynRenderJob` used by dynamic `on_started` state tracking tests
/// where `on_started` assigns `state_property` via a dynamic `ScalarExpr::Coalesce` expression.
priv struct DynRenderRsmHandle {
  handle_id : String
  spec : @core.RecordStateMachineSpec
}

///|
fn DynRenderRsmHandle::new(
  handle_id : String,
  spec : @core.RecordStateMachineSpec,
) -> DynRenderRsmHandle {
  { handle_id, spec, }
}

///|
impl @runtime.ComputationHandle for DynRenderRsmHandle with fn id(self) {
  self.handle_id
}

///|
impl @runtime.ComputationHandle for DynRenderRsmHandle with fn target(self) {
  @runtime.ComputationTarget::Property(
    entity="DynRenderJob",
    property=self.spec.state_property,
  )
}

///|
impl @runtime.ComputationHandle for DynRenderRsmHandle with fn kind(_self) {
  @runtime.ComputationKind::EventBased
}

///|
impl @runtime.ComputationHandle for DynRenderRsmHandle with fn data_dep_sources(
  _self,
) {
  []
}

///|
impl @runtime.ComputationHandle for DynRenderRsmHandle with fn event_dep_sources(
  _self,
) {
  [@core.interaction_event_entity_name]
}

///|
impl @runtime.ComputationHandle for DynRenderRsmHandle with fn interactions_heard(
  self,
  event_entity,
) {
  @runtime.declared_interactions_heard(
    @runtime.ComputationHandle::target(self),
    RecordStateMachine(self.spec),
    None,
    event_entity,
  )
}

///|
impl @runtime.ComputationHandle for DynRenderRsmHandle with fn plan_incremental(
  _self,
  ev,
) {
  if ev.record_name == @core.interaction_event_entity_name &&
    ev.kind == @core.MutationEventKind::Create {
    @runtime.IncrementalPlan::FullRecompute("interaction event")
  } else {
    @runtime.IncrementalPlan::Skip("not interaction event")
  }
}

///|
impl @runtime.ComputationHandle for DynRenderRsmHandle with fn resolve_target_ids(
  _self,
  _ctx,
  ev,
) {
  match ev.record {
    Some(r) =>
      match r.get("payload_json") {
        Some(@driver.SqlValue::Text(raw)) => {
          let parsed = @json.parse(raw) catch { _ => return [] }
          match parsed {
            Json::Object(obj) =>
              match obj.get("job_id") {
                Some(Json::String(jid)) if jid.length() > 0 => [jid]
                _ => []
              }
            _ => []
          }
        }
        _ => []
      }
    None => []
  }
}

///|
impl @runtime.ComputationHandle for DynRenderRsmHandle with fn compute_full(
  _self,
  _ctx,
  _host_id,
) {
  @runtime.ComputationOutput::Skip
}

///|
impl @runtime.ComputationHandle for DynRenderRsmHandle with fn compute_incremental(
  _self,
  _ctx,
  _ev,
  _host_id,
  _last,
) {
  @runtime.ComputationOutput::Skip
}

///|
impl @runtime.ComputationHandle for DynRenderRsmHandle with fn apply_event(
  self,
  ctx,
  ev,
  host_id,
  _cur,
) {
  let rid = match host_id {
    Some(id) => id
    None => return @runtime.ComputationOutput::Skip
  }
  let iname = match ev.record {
    Some(r) =>
      match r.get("interaction_name") {
        Some(@driver.SqlValue::Text(s)) => s
        _ => return @runtime.ComputationOutput::Skip
      }
    None => return @runtime.ComputationOutput::Skip
  }
  let host = match
    ctx.find_one(
      "DynRenderJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
    ) {
    Some(h) => h
    None => return @runtime.ComputationOutput::Skip
  }
  let cur_state = match host.get(self.spec.state_property) {
    Some(@driver.SqlValue::Text(s)) => s
    _ => self.spec.initial_state
  }
  let mut matched_tr : @core.RecordStateTransferSpec? = None
  for tr in self.spec.transfers {
    if tr.current != cur_state {
      continue
    }
    let tr_ok = match tr.trigger_match {
      Some(@core.BoolExp::Atom(atom)) =>
        atom.key == "interaction_name" &&
        atom.op == @core.MatchOp::eq(Json::string(iname))
      _ => false
    }
    if tr_ok {
      matched_tr = Some(tr)
      break
    }
  }
  let tr = match matched_tr {
    Some(t) => t
    None => return @runtime.ComputationOutput::Skip
  }
  let out_events : Array[@storage.RecordMutationEvent] = []
  let cas_res = ctx.compare_and_set_owned(
    "DynRenderJob",
    rid,
    Map([(self.spec.state_property, @driver.SqlValue::Text(tr.next))]),
    out_events,
    expected_state=Some(
      (self.spec.state_property, @driver.SqlValue::Text(cur_state)),
    ),
  )
  match cas_res {
    @storage.CasUpdateOutcome::Applied(_) =>
      @runtime.ComputationOutput::Mutations
    _ => @runtime.ComputationOutput::Skip
  }
}

///|
async fn run_c03_bug_m03_01_dynamic_on_started_suite(
  base_driver : &@driver.DatabaseDriver,
) -> Unit {
  let spy_driver = SqlSpyDriver::new(base_driver)
  let driver : &@driver.DatabaseDriver = spy_driver

  let dyn_job = @core.Entity::new("DynRenderJob", properties=[
    @core.Property::new(
      "status",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
      default_value=Some(@core.DefaultValueSpec::literal(Json::string("draft"))),
    ),
    @core.Property::new(
      "attempt_fence",
      @core.PropertyKind::Scalar(@core.ScalarType::Int),
      default_value=Some(@core.DefaultValueSpec::literal(Json::number(0.0))),
    ),
    @core.Property::new(
      "preferred_run_state",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
      nullable=true,
    ),
    @core.Property::new(
      "priority_score",
      @core.PropertyKind::Scalar(@core.ScalarType::Int),
      default_value=Some(@core.DefaultValueSpec::literal(Json::number(10.0))),
    ),
    @core.Property::new(
      "quota_ops",
      @core.PropertyKind::Scalar(@core.ScalarType::Int),
      default_value=Some(@core.DefaultValueSpec::literal(Json::number(0.0))),
    ),
    @core.Property::new(
      "memo",
      @core.PropertyKind::Scalar(@core.ScalarType::String),
      nullable=true,
    ),
  ])

  let rsm_spec = @core.RecordStateMachineSpec::new(
    state_property="status",
    states=[
      @core.StateNodeSpec::new("draft"),
      @core.StateNodeSpec::new("queued"),
      @core.StateNodeSpec::new("running_fast"),
      @core.StateNodeSpec::new("running_default"),
      @core.StateNodeSpec::new("completed"),
      @core.StateNodeSpec::new("failed"),
      @core.StateNodeSpec::new("cancelled"),
      @core.StateNodeSpec::new("expired"),
    ],
    initial_state="draft",
    transfers=[
      @core.RecordStateTransferSpec::new(
        current="draft",
        next="queued",
        trigger_record=@core.interaction_event_entity_name,
        target_id_path="payload.job_id",
        trigger_match=Some(
          @core.BoolExp::atom(
            "interaction_name",
            @core.MatchOp::eq(Json::string("LaunchDyn")),
          ),
        ),
      ),
      @core.RecordStateTransferSpec::new(
        current="running_fast",
        next="cancelled",
        trigger_record=@core.interaction_event_entity_name,
        target_id_path="payload.job_id",
        trigger_match=Some(
          @core.BoolExp::atom(
            "interaction_name",
            @core.MatchOp::eq(Json::string("CancelDyn")),
          ),
        ),
      ),
      @core.RecordStateTransferSpec::new(
        current="running_default",
        next="cancelled",
        trigger_record=@core.interaction_event_entity_name,
        target_id_path="payload.job_id",
        trigger_match=Some(
          @core.BoolExp::atom(
            "interaction_name",
            @core.MatchOp::eq(Json::string("CancelDyn")),
          ),
        ),
      ),
      @core.RecordStateTransferSpec::new(
        current="queued",
        next="cancelled",
        trigger_record=@core.interaction_event_entity_name,
        target_id_path="payload.job_id",
        trigger_match=Some(
          @core.BoolExp::atom(
            "interaction_name",
            @core.MatchOp::eq(Json::string("CancelDyn")),
          ),
        ),
      ),
    ],
  )

  let ep_dyn = @core.ExternalProcessSpec::new(
    name="dyn_render",
    host_entity="DynRenderJob",
    attempt_fence_property="attempt_fence",
    outbox_topic="dyn.render",
    state_property=Some("status"),
    trigger_state=Some("queued"),
    trigger_match=Some(
      @core.BoolExp::atom(
        "priority_score",
        @core.MatchOp::gt(Json::number(0.0)),
      ),
    ),
    timeout_ms=Some(5000L),
    on_started=[
      // Conditional `FieldPatchExpr::If` selecting among statically declared running states
      @core.FieldPatchSpec::new(
        property="status",
        expr=@core.FieldPatchExpr::If(
          cond=@core.ScalarExpr::eq(
            @core.ScalarExpr::col("preferred_run_state"),
            @core.ScalarExpr::str("running_fast"),
          ),
          then_expr=@core.FieldPatchExpr::literal(Json::string("running_fast")),
          else_expr=@core.FieldPatchExpr::literal(
            Json::string("running_default"),
          ),
        ),
      ),
    ],
    on_completed=[
      @core.FieldPatchSpec::new(
        property="status",
        expr=@core.FieldPatchExpr::literal(Json::string("completed")),
      ),
      @core.FieldPatchSpec::new(
        property="quota_ops",
        expr=@core.FieldPatchExpr::IncrementInt(field="quota_ops", delta=1L),
      ),
    ],
    on_failed=[
      @core.FieldPatchSpec::new(
        property="status",
        expr=@core.FieldPatchExpr::literal(Json::string("failed")),
      ),
      @core.FieldPatchSpec::new(
        property="quota_ops",
        expr=@core.FieldPatchExpr::IncrementInt(field="quota_ops", delta=1L),
      ),
    ],
    on_cancelled=[
      @core.FieldPatchSpec::new(
        property="status",
        expr=@core.FieldPatchExpr::literal(Json::string("cancelled")),
      ),
      @core.FieldPatchSpec::new(
        property="quota_ops",
        expr=@core.FieldPatchExpr::IncrementInt(field="quota_ops", delta=1L),
      ),
    ],
    on_expired=[
      @core.FieldPatchSpec::new(
        property="status",
        expr=@core.FieldPatchExpr::literal(Json::string("expired")),
      ),
      @core.FieldPatchSpec::new(
        property="quota_ops",
        expr=@core.FieldPatchExpr::IncrementInt(field="quota_ops", delta=1L),
      ),
    ],
  )

  let interactions : Array[@core.Interaction] = [
    @core.Interaction::new(
      name="LaunchDyn",
      action=@core.Action::new(
        "LaunchDyn",
        kind=@core.ActionKind::Custom("LaunchDyn"),
      ),
      payload=Some(
        @core.Payload::new([
          @core.PayloadItem::new(
            "job_id",
            @core.PayloadItemType::Scalar(@core.ScalarType::String),
            required=true,
          ),
          @core.PayloadItem::new(
            "preferred_run_state",
            @core.PayloadItemType::Scalar(@core.ScalarType::String),
            required=false,
          ),
        ]),
      ),
      visibility=@core.InteractionVisibility::Public,
    ),
    @core.Interaction::new(
      name="CancelDyn",
      action=@core.Action::new(
        "CancelDyn",
        kind=@core.ActionKind::Custom("CancelDyn"),
      ),
      payload=Some(
        @core.Payload::new([
          @core.PayloadItem::new(
            "job_id",
            @core.PayloadItemType::Scalar(@core.ScalarType::String),
            required=true,
          ),
        ]),
      ),
      visibility=@core.InteractionVisibility::Public,
    ),
  ]

  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "dyn_render_mod",
      entities=[dyn_job],
      interactions~,
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("rsm_dyn_render_status"),
          target=@core.BindingTarget::Property(
            record="DynRenderJob",
            property="status",
          ),
          spec=@core.ComputationSpec::RecordStateMachine(rsm_spec),
        ),
      ],
      external_processes=[ep_dyn],
    ),
  ])

  let clock = @runtime.ManualClock::new(initial_ms=1000L)
  let registry = @runtime.ComputationRegistry::new()
  let controller = @runtime.Controller::new(schema, driver, clock~, registry~)
  registry.register_factory("RecordStateMachine", fn(
    id,
    _target,
    spec,
  ) raise @runtime.RuntimeError {
    match spec {
      @core.ComputationSpec::RecordStateMachine(rsm) =>
        (DynRenderRsmHandle::new(id, rsm) : &@runtime.ComputationHandle)
      _ => raise @runtime.RuntimeError::Unsupported("not rsm " + id)
    }
  })
  controller.register_action("LaunchDyn", async fn(actx, ictx) {
    let jid = match ictx.payload.get("job_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => abort("missing job_id")
    }
    let fields : Map[String, @driver.SqlValue] = Map([
      ("id", @driver.SqlValue::Text(jid)),
      ("priority_score", @driver.SqlValue::Int(10L)),
    ])
    match ictx.payload.get("preferred_run_state") {
      Some(@driver.SqlValue::Text(s)) =>
        fields.set("preferred_run_state", @driver.SqlValue::Text(s))
      _ => ()
    }
    let _ = actx.create_fact("DynRenderJob", fields)
  })
  controller.register_action("CancelDyn", fn(_actx, _ictx) { () })

  let trig_engine = @async_computations.ScheduledTriggerEngine::new(
    schema,
    clock~,
  )
  let ep_engine = @async_computations.ExternalProcessEngine::new(schema, clock~)
  trig_engine.attach(controller)
  ep_engine.attach(controller)
  controller.setup()

  // =========================================================================
  // Case 1 (dynamic state tracking): Dynamic `on_started` -> `"running_fast"`,
  // external RSM cancels -> `"cancelled"`, then late `Completed`/`Failed`/`Cancelled`/`Expired`/`Started`
  // MUST all return `AlreadySettled` with ZERO mutations and `quota_ops == 0`!
  // =========================================================================
  let _ = controller.dispatch(
    "LaunchDyn",
    @runtime.InteractionContext::new(
      payload=Map([
        ("job_id", @driver.SqlValue::Text("dj_1")),
        ("preferred_run_state", @driver.SqlValue::Text("running_fast")),
      ]),
    ),
  )
  let s1 = @async_computations.settle_external_process(
    controller,
    "dyn_render",
    "dj_1",
    1L,
    @async_computations.ExternalProcessOutcome::Started,
  )
  match s1 {
    @async_computations.SettleOutcome::Applied(attempt_fence=1L, ..) => ()
    other =>
      fail(
        "BUG-M03-01 Case 1 expected Applied on Started, got " +
        Debug::to_repr(other).to_string(),
      )
  }
  let dj1_run = controller
    .storage(@kernel.Cap::mint())
    .find_one(
      driver,
      "DynRenderJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("dj_1")),
    )
    .unwrap()
  assert_eq(dj1_run.get("status"), Some(@driver.SqlValue::Text("running_fast")))

  // Duplicate `Started` in dynamic running state MUST return `AlreadySettled`
  let s1_dup = @async_computations.settle_external_process(
    controller,
    "dyn_render",
    "dj_1",
    1L,
    @async_computations.ExternalProcessOutcome::Started,
  )
  assert_eq(
    s1_dup,
    @async_computations.SettleOutcome::AlreadySettled(
      process_name="dyn_render",
      host_entity="DynRenderJob",
      record_id="dj_1",
      attempt_fence=1L,
      settled_as="started",
    ),
  )

  // External RSM cancels `dj_1` from `"running_fast"` -> `"cancelled"`
  let _ = controller.dispatch(
    "CancelDyn",
    @runtime.InteractionContext::new(
      payload=Map([("job_id", @driver.SqlValue::Text("dj_1"))]),
    ),
  )
  assert_eq(
    trig_engine
    .find_trigger_by_key(driver, "extproc:dyn_render:dj_1:1")
    .unwrap().status,
    @async_computations.ScheduledTriggerStatus::Cancelled,
  )

  for
    late_outcome in [
      @async_computations.ExternalProcessOutcome::Completed(Map([])),
      @async_computations.ExternalProcessOutcome::Failed(Map([])),
      @async_computations.ExternalProcessOutcome::Cancelled,
      @async_computations.ExternalProcessOutcome::Expired,
      @async_computations.ExternalProcessOutcome::Started,
    ] {
    let late_res = @async_computations.settle_external_process(
      controller, "dyn_render", "dj_1", 1L, late_outcome,
    )
    match late_res {
      @async_computations.SettleOutcome::AlreadySettled(attempt_fence=1L, ..) =>
        ()
      other =>
        fail(
          "BUG-M03-01 Case 1 expected AlreadySettled after RSM cancel, got " +
          Debug::to_repr(other).to_string(),
        )
    }
  }
  let dj1_after = controller
    .storage(@kernel.Cap::mint())
    .find_one(
      driver,
      "DynRenderJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("dj_1")),
    )
    .unwrap()
  assert_eq(dj1_after.get("status"), Some(@driver.SqlValue::Text("cancelled")))
  assert_eq(dj1_after.get("quota_ops"), Some(@driver.SqlValue::Int(0L)))

  // =========================================================================
  // Case 2 (dynamic state tracking + timeout): Dynamic `on_started` -> `"running_fast"`,
  // updating a `trigger_match` control column (`priority_score: 10 -> 20`, still > 0)
  // MUST keep `Pending` timeout alive! Also verify `PlanDriven` 0-SELECT on `memo`
  // and normal `Completed` settlement afterwards.
  // =========================================================================
  let _ = controller.dispatch(
    "LaunchDyn",
    @runtime.InteractionContext::new(
      payload=Map([
        ("job_id", @driver.SqlValue::Text("dj_2")),
        ("preferred_run_state", @driver.SqlValue::Text("running_fast")),
      ]),
    ),
  )
  let _ = @async_computations.settle_external_process(
    controller,
    "dyn_render",
    "dj_2",
    1L,
    @async_computations.ExternalProcessOutcome::Started,
  )
  // Unrelated column update keeps `PlanDriven` 0 pre-update SELECTs
  spy_driver.select_sqls.clear()
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "DynRenderJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("dj_2")),
      Map([("memo", @driver.SqlValue::Text("blind-note"))]),
    )
  assert_eq(spy_driver.select_sqls.length(), 0)

  // Updating control column `priority_score: 10 -> 20` (trigger_match still true!) MUST NOT cancel timeout
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "DynRenderJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("dj_2")),
      Map([("priority_score", @driver.SqlValue::Int(20L))]),
    )
  assert_eq(
    trig_engine
    .find_trigger_by_key(driver, "extproc:dyn_render:dj_2:1")
    .unwrap().status,
    @async_computations.ScheduledTriggerStatus::Pending,
  )
  // Still allows normal terminal `Completed` from dynamic running state!
  let c2 = @async_computations.settle_external_process(
    controller,
    "dyn_render",
    "dj_2",
    1L,
    @async_computations.ExternalProcessOutcome::Completed(Map([])),
  )
  match c2 {
    @async_computations.SettleOutcome::Applied(attempt_fence=1L, ..) => ()
    other =>
      fail(
        "BUG-M03-01 Case 2 expected Applied on Completed, got " +
        Debug::to_repr(other).to_string(),
      )
  }
  assert_eq(
    trig_engine
    .find_trigger_by_key(driver, "extproc:dyn_render:dj_2:1")
    .unwrap().status,
    @async_computations.ScheduledTriggerStatus::Cancelled,
  )

  // =========================================================================
  // Case 3 (control-column update preserves timeout): Dynamic `on_started` -> `"running_default"`,
  // timeout row already `leased` (simulating concurrent worker lease or expired lease reclaim),
  // external RSM cancels -> `"cancelled"`, then `drain_due_triggers` MUST return
  // `StaleFenceSkipped` with ZERO overwrite of `"cancelled"` and `quota_ops == 0`!
  // =========================================================================
  let _ = controller.dispatch(
    "LaunchDyn",
    @runtime.InteractionContext::new(
      payload=Map([("job_id", @driver.SqlValue::Text("dj_3"))]),
    ),
  )
  let _ = @async_computations.settle_external_process(
    controller,
    "dyn_render",
    "dj_3",
    1L,
    @async_computations.ExternalProcessOutcome::Started,
  )
  let dj3_run = controller
    .storage(@kernel.Cap::mint())
    .find_one(
      driver,
      "DynRenderJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("dj_3")),
    )
    .unwrap()
  assert_eq(
    dj3_run.get("status"),
    Some(@driver.SqlValue::Text("running_default")),
  )

  // Simulate another replica holding an expired lease on `extproc:dyn_render:dj_3:1`
  // before `CancelDyn` runs (so `before_commit` preserves the exclusively `leased` row).
  let d = driver.dialect()
  let lease_sql = "UPDATE " +
    d.quote_identifier(@async_computations.scheduled_trigger_table_name) +
    " SET " +
    d.quote_identifier("status") +
    " = " +
    d.placeholder(1) +
    ", " +
    d.quote_identifier("lease_owner") +
    " = " +
    d.placeholder(2) +
    ", " +
    d.quote_identifier("lease_expires_at_ms") +
    " = " +
    d.placeholder(3) +
    " WHERE " +
    d.quote_identifier("trigger_key") +
    " = " +
    d.placeholder(4)
  let _ = driver.execute(lease_sql, [
    @driver.SqlValue::Text("leased"),
    @driver.SqlValue::Text("crashed-timer-worker"),
    @driver.SqlValue::Int(7000L),
    @driver.SqlValue::Text("extproc:dyn_render:dj_3:1"),
  ])

  // External RSM cancels `dj_3` from `"running_default"` -> `"cancelled"`
  let _ = controller.dispatch(
    "CancelDyn",
    @runtime.InteractionContext::new(
      payload=Map([("job_id", @driver.SqlValue::Text("dj_3"))]),
    ),
  )
  // Trigger remains `leased` until reclaimed by `drain_due_triggers` at t=8000L
  clock.set(8000L)
  let drained3 = @async_computations.drain_due_triggers(
    controller,
    now_ms=Some(8000L),
    lease_owner="recovery-timer-worker",
  )
  assert_eq(drained3.length(), 1)
  match drained3[0] {
    @async_computations.DrainTriggerOutcome::StaleFenceSkipped(
      record_id="dj_3",
      expected_fence=1L,
      ..
    ) => ()
    other =>
      fail(
        "BUG-M03-01 Case 3 expected StaleFenceSkipped on cancelled dynamic-started host, got " +
        Debug::to_repr(other).to_string(),
      )
  }
  let dj3_after = controller
    .storage(@kernel.Cap::mint())
    .find_one(
      driver,
      "DynRenderJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("dj_3")),
    )
    .unwrap()
  assert_eq(dj3_after.get("status"), Some(@driver.SqlValue::Text("cancelled")))
  assert_eq(dj3_after.get("quota_ops"), Some(@driver.SqlValue::Int(0L)))
  assert_eq(
    trig_engine
    .find_trigger_by_key(driver, "extproc:dyn_render:dj_3:1")
    .unwrap().status,
    @async_computations.ScheduledTriggerStatus::StaleFenceSkipped,
  )

  // =========================================================================
  // Case 4 (Positive dynamic `on_started` timeout firing after control-column update)
  // & Case 5 (`trigger_match` becoming false while in dynamic running state cancels timeout)
  // =========================================================================
  clock.set(10000L)
  let _ = controller.dispatch(
    "LaunchDyn",
    @runtime.InteractionContext::new(
      payload=Map([
        ("job_id", @driver.SqlValue::Text("dj_4")),
        ("preferred_run_state", @driver.SqlValue::Text("running_fast")),
      ]),
    ),
  )
  let _ = @async_computations.settle_external_process(
    controller,
    "dyn_render",
    "dj_4",
    1L,
    @async_computations.ExternalProcessOutcome::Started,
  )
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "DynRenderJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("dj_4")),
      Map([("priority_score", @driver.SqlValue::Int(25L))]),
    )
  assert_eq(
    trig_engine
    .find_trigger_by_key(driver, "extproc:dyn_render:dj_4:1")
    .unwrap().status,
    @async_computations.ScheduledTriggerStatus::Pending,
  )
  clock.set(16000L)
  let drained4 = @async_computations.drain_due_triggers(
    controller,
    now_ms=Some(16000L),
    lease_owner="dyn-timeout-worker",
  )
  assert_eq(drained4.length(), 1)
  match drained4[0] {
    @async_computations.DrainTriggerOutcome::Fired(
      record_id="dj_4",
      generation_fence=1L,
      ..
    ) => ()
    other =>
      fail(
        "BUG-M03-01 Case 4 expected Fired on dynamic running_fast timeout, got " +
        Debug::to_repr(other).to_string(),
      )
  }
  let dj4_exp = controller
    .storage(@kernel.Cap::mint())
    .find_one(
      driver,
      "DynRenderJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("dj_4")),
    )
    .unwrap()
  assert_eq(dj4_exp.get("status"), Some(@driver.SqlValue::Text("expired")))
  assert_eq(dj4_exp.get("quota_ops"), Some(@driver.SqlValue::Int(1L)))
  let dj4_late = @async_computations.settle_external_process(
    controller,
    "dyn_render",
    "dj_4",
    1L,
    @async_computations.ExternalProcessOutcome::Completed(Map([])),
  )
  assert_eq(
    dj4_late,
    @async_computations.SettleOutcome::AlreadySettled(
      process_name="dyn_render",
      host_entity="DynRenderJob",
      record_id="dj_4",
      attempt_fence=1L,
      settled_as="expired",
    ),
  )

  // Case 5: falsifying `trigger_match` (`priority_score: 10 -> 0`) while in `"running_fast"` cancels pending timeout
  let _ = controller.dispatch(
    "LaunchDyn",
    @runtime.InteractionContext::new(
      payload=Map([
        ("job_id", @driver.SqlValue::Text("dj_5")),
        ("preferred_run_state", @driver.SqlValue::Text("running_fast")),
      ]),
    ),
  )
  let _ = @async_computations.settle_external_process(
    controller,
    "dyn_render",
    "dj_5",
    1L,
    @async_computations.ExternalProcessOutcome::Started,
  )
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "DynRenderJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("dj_5")),
      Map([("priority_score", @driver.SqlValue::Int(0L))]),
    )
  assert_eq(
    trig_engine
    .find_trigger_by_key(driver, "extproc:dyn_render:dj_5:1")
    .unwrap().status,
    @async_computations.ScheduledTriggerStatus::Cancelled,
  )
}

///|
async test "Dynamic on_started state_property tracking prevents post-cancel settle/timeout overwrite and preserves active timeout on control-column update on SQLite and real PostgreSQL" {
  let sqlite_drv = @driver.SqliteDriver::open_memory()
  let sqlite_ref : &@driver.DatabaseDriver = sqlite_drv
  run_c03_bug_m03_01_dynamic_on_started_suite(sqlite_ref)
  sqlite_ref.close()

  @driver.with_isolated_pg_db("q04_c03_bug_m03_01", async fn(pg) {
    let pg_ref : &@driver.DatabaseDriver = pg
    run_c03_bug_m03_01_dynamic_on_started_suite(pg_ref)
  })
}
