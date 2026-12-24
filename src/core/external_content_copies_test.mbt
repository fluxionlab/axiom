// A declaration that copies what is declared `ExternalBlobRef` copies the reference to it. A place
// that is not declared for one is not looked at before the content is deleted, so the schema does
// not compile.

///|
let ecc_event : String = @core.interaction_event_entity_name

///|
fn ecc_long(name : String, kept~ : Bool = true) -> @core.Property {
  @core.Property::string(
    name,
    nullable=true,
    storage_mode=if kept { ExternalBlobRef(max_inline_bytes=8) } else { Inline },
  )
}

///|
priv enum EccCopy {
  /// The computation of `Host.copy`.
  Of(@core.ComputationSpec)
  /// The computation of an entry of the dictionary.
  Global(@core.ComputationSpec)
  /// What a transition of `Host` that the event of the record named first sets off gives `copy`.
  Moved(String, @core.FieldPatchExpr)
  /// What a timer that keeps `text` gives `copy`.
  Due(@core.FieldPatchExpr)
  /// What an external process gives `copy` when it is done.
  Settled(@core.FieldPatchExpr)
}

///|
/// The error of compiling `copy`, or "compiles". `Host.copy` is declared for references if `kept`.
fn ecc_told(copy : EccCopy, kept~ : Bool) -> String {
  let patch = (expr : @core.FieldPatchExpr) => {
    [@core.FieldPatchSpec::new(property="copy", expr~)]
  }
  let computed = match copy {
    Of(spec) =>
      [
        @core.ComputationBinding::new(
          target=Property(record="Host", property="copy"),
          spec~,
        ),
      ]
    Global(spec) =>
      [@core.ComputationBinding::new(target=Global("last"), spec~)]
    Moved(record, expr) =>
      [
        @core.ComputationBinding::new(
          target=Properties(record="Host", properties=["state", "copy"]),
          spec=RecordStateMachine(
            @core.RecordStateMachineSpec::new(
              state_property="state",
              owned_properties=["state", "copy"],
              states=[
                @core.StateNodeSpec::new("new"),
                @core.StateNodeSpec::new("moved"),
              ],
              initial_state="new",
              transfers=[
                @core.RecordStateTransferSpec::new(
                  current="new",
                  next="moved",
                  trigger_record=record,
                  target_id_path="record.id",
                  patch_fields=patch(expr),
                ),
              ],
            ),
          ),
        ),
      ]
    Due(_) | Settled(_) => []
  }
  try
    @core.Schema::compile([
      @core.SchemaModule::new(
        "ecc",
        entities=[
          @core.Entity::new("Source", properties=[
            @core.Property::string("key", nullable=true),
            @core.Property::int("at", nullable=true),
            @core.Property::string("short", nullable=true),
            ecc_long("text"),
          ]),
          @core.Entity::filtered(
            "Recent",
            base_entity="Source",
            match_exp=@core.BoolExp::atom("at", @core.MatchOp::gt(1)),
          ),
          @core.Entity::new("Host", properties=[
            @core.Property::string("key", nullable=true),
            @core.Property::string("state", nullable=true),
            @core.Property::int("due_at", nullable=true),
            @core.Property::int("fence", nullable=true),
            @core.Property::string("short", nullable=true),
            ecc_long("text"),
            ecc_long("copy", kept~),
          ]),
        ],
        relations=[
          @core.Relation::new(
            name=Some("Next"),
            source="Source",
            source_property="next",
            target="Source",
            target_property="before",
            cardinality=ManyToOne,
          ),
        ],
        dictionaries=[@core.RealDictionary::new("last", String)],
        interactions=[
          @core.Interaction::internal(
            name="Say",
            action=@core.Action::new("Say", kind=Custom("Say")),
            payload=Some(
              @core.Payload::new([
                @core.PayloadItem::new("short", Scalar(String)),
                @core.PayloadItem::new(
                  "text",
                  Scalar(String),
                  storage_mode=ExternalBlobRef(max_inline_bytes=8),
                ),
              ]),
            ),
          ),
        ],
        scheduled_triggers=match copy {
          Due(expr) =>
            [
              @core.ScheduledTriggerSpec::new(
                name="due",
                host_entity="Host",
                due_at_property="due_at",
                on_due_patches=patch(expr),
                payload_fields=["text", "short"],
              ),
            ]
          _ => []
        },
        external_processes=match copy {
          Settled(expr) =>
            [
              @core.ExternalProcessSpec::new(
                name="process",
                host_entity="Host",
                attempt_fence_property="fence",
                outbox_topic="process",
                on_completed=patch(expr),
                co_owned_properties=["copy"],
              ),
            ]
          _ => []
        },
        computation_bindings=computed,
      ),
    ])
  catch {
    InvalidComputation(detail~, ..)
    | InvalidScheduledTrigger(detail~, ..)
    | InvalidExternalProcess(detail~, ..) => detail
    UnknownReference(owner_kind~, ref_name~, ..) =>
      "\{owner_kind} knows no \{ref_name}"
    _ => "another error"
  } noraise {
    _ => "compiles"
  }
}

///|
/// The value of the last `Source`, or of the greatest one.
fn ecc_last(
  field : String,
  record~ : String = "Source",
  global~ : Bool = false,
) -> @core.ComputationSpec {
  LatestBy(
    @core.LatestBySpec::new(
      record_name=record,
      order_field="at",
      value_field=field,
      join_key=if global {
        None
      } else {
        Some(
          @core.JoinKeySpec::equi_join([
            @core.KeyEquiJoinPair::new(
              host_property="key",
              source_property="key",
            ),
          ]),
        )
      },
    ),
  )
}

///|
test "what is declared ExternalBlobRef is copied by a declaration only into what is declared too" {
  let by_key = Some(
    @core.JoinKeySpec::equi_join([
      @core.KeyEquiJoinPair::new(host_property="key", source_property="key"),
    ]),
  )
  let looked_up = (target_entity : String) => {
    @core.ComputationSpec::Lookup(
      @core.LookupSpec::new(pointer_property="key", target_entity~, projections=[
        @core.LookupProjectionField::new(
          host_property="copy",
          target_property="text",
        ),
      ]),
    )
  }
  let cases : Array[(String, EccCopy)] = [
    ("lookup", Of(looked_up("Source"))),
    ("lookup in a view", Of(looked_up("Recent"))),
    ("latest", Of(ecc_last("text"))),
    ("latest of a view", Of(ecc_last("text", record="Recent"))),
    ("latest, over a relation", Of(ecc_last("next.text"))),
    (
      "min",
      Of(
        Min(
          @core.MinSpec::new(
            record_name="Source",
            value_field="text",
            join_key=by_key,
          ),
        ),
      ),
    ),
    (
      "max",
      Of(
        Max(
          @core.MaxSpec::new(
            record_name="Source",
            value_field="text",
            join_key=by_key,
          ),
        ),
      ),
    ),
    ("transition, host", Moved("Source", HostField("text"))),
    (
      "transition, one of several",
      Moved(
        "Source",
        If(
          cond=IsNull(Column("key")),
          then_expr=Null,
          else_expr=Scalar(Coalesce([Column("short"), Column("text")])),
        ),
      ),
    ),
    ("transition, event", Moved("Source", EventPath("record.text"))),
    ("transition, payload", Moved(ecc_event, EventPath("record.payload.text"))),
    ("timer, host", Due(HostField("text"))),
    ("timer, event", Due(EventPath("text"))),
    ("process, host", Settled(HostField("text"))),
  ]
  inspect(
    cases
    .map(one => {
      let (name, copy) = one
      "\{name}: \{ecc_told(copy, kept=false)} / \{ecc_told(copy, kept=true)}"
    })
    .join("\n"),
    content=(
      #|lookup: Lookup copies 'Source.text', which is declared ExternalBlobRef, into 'Host.copy', which is not / compiles
      #|lookup in a view: Lookup copies 'Recent.text', which is declared ExternalBlobRef, into 'Host.copy', which is not / compiles
      #|latest: LatestBy copies 'Source.text', which is declared ExternalBlobRef, into 'Host.copy', which is not / compiles
      #|latest of a view: LatestBy copies 'Recent.text', which is declared ExternalBlobRef, into 'Host.copy', which is not / compiles
      #|latest, over a relation: LatestBy copies 'Source.next.text', which is declared ExternalBlobRef, into 'Host.copy', which is not / compiles
      #|min: Min copies 'Source.text', which is declared ExternalBlobRef, into 'Host.copy', which is not / compiles
      #|max: Max copies 'Source.text', which is declared ExternalBlobRef, into 'Host.copy', which is not / compiles
      #|transition, host: RecordStateMachine copies 'Host.text', which is declared ExternalBlobRef, into 'Host.copy', which is not / compiles
      #|transition, one of several: RecordStateMachine copies 'Host.text', which is declared ExternalBlobRef, into 'Host.copy', which is not / compiles
      #|transition, event: RecordStateMachine copies 'Source.text', which is declared ExternalBlobRef, into 'Host.copy', which is not / compiles
      #|transition, payload: RecordStateMachine copies '_InteractionEvent_.payload.text', which is declared ExternalBlobRef, into 'Host.copy', which is not / compiles
      #|timer, host: on_due_patches copies 'Host.text', which is declared ExternalBlobRef, into 'Host.copy', which is not / compiles
      #|timer, event: on_due_patches copies 'Host.text', which is declared ExternalBlobRef, into 'Host.copy', which is not / compiles
      #|process, host: on_completed copies 'Host.text', which is declared ExternalBlobRef, into 'Host.copy', which is not / compiles
    ),
  )
  // No row is looked at for an entry of the dictionary, whatever it is declared.
  inspect(
    ecc_told(Global(ecc_last("text", global=true)), kept=true),
    content=(
      #|LatestBy copies 'Source.text', which is declared ExternalBlobRef, into 'last', which is not
    ),
  )
  let free : Array[EccCopy] = [
    Of(ecc_last("short")),
    Global(ecc_last("short", global=true)),
    Moved("Source", HostField("short")),
    Moved("Source", EventPath("record.short")),
    Moved(ecc_event, EventPath("record.payload.short")),
    // It tells whether there is one, and copies none.
    Moved(
      "Source",
      If(
        cond=IsNull(Column("text")),
        then_expr=Null,
        else_expr=HostField("short"),
      ),
    ),
    Due(EventPath("short")),
    Settled(OutcomePath("text")),
  ]
  for copy in free {
    inspect(ecc_told(copy, kept=false), content="compiles")
  }
}
