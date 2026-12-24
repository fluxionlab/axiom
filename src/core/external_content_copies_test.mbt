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
  /// What a transition that the event of an interaction sets off, if it meets the condition, gives
  /// `copy`: the `text` of its payload.
  Told(@core.BoolExp)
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
  let (copy, trigger_match) = match copy {
    Told(condition) =>
      (
        EccCopy::Moved(ecc_event, EventPath("record.payload.text")),
        Some(condition),
      )
    _ => (copy, None)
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
                  trigger_match~,
                  patch_fields=patch(expr),
                ),
              ],
            ),
          ),
        ),
      ]
    Due(_) | Settled(_) | Told(_) => []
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
            name=Some("Known"),
            source="Host",
            source_property="known",
            target="Source",
            target_property="known_by",
            cardinality=ManyToMany,
            properties=[@core.Property::int("at", nullable=true)],
          ),
          @core.Relation::new(
            name=Some("Next"),
            source="Source",
            source_property="next",
            target="Source",
            target_property="before",
            cardinality=ManyToOne,
            properties=[
              @core.Property::int("at", nullable=true),
              @core.Property::string("key", nullable=true),
            ],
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
          @core.Interaction::internal(
            name="Whisper",
            action=@core.Action::new("Whisper", kind=Custom("Whisper")),
            payload=Some(
              @core.Payload::new([
                @core.PayloadItem::new("text", Scalar(String)),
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
    ("latest of links", Of(ecc_last("target.text", record="Next"))),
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
      #|latest of links: LatestBy copies 'Next.target.text', which is declared ExternalBlobRef, into 'Host.copy', which is not / compiles
      #|min: Min copies 'Source.text', which is declared ExternalBlobRef, into 'Host.copy', which is not / compiles
      #|max: Max copies 'Source.text', which is declared ExternalBlobRef, into 'Host.copy', which is not / compiles
      #|transition, host: RecordStateMachine copies 'Host.text', which is declared ExternalBlobRef, into 'Host.copy', which is not / compiles
      #|transition, one of several: RecordStateMachine copies 'Host.text', which is declared ExternalBlobRef, into 'Host.copy', which is not / compiles
      #|transition, event: RecordStateMachine copies 'Source.text', which is declared ExternalBlobRef, into 'Host.copy', which is not / compiles
      #|transition, payload: RecordStateMachine copies '_InteractionEvent_.payload.text', which is declared ExternalBlobRef by the interaction 'Say', into 'Host.copy', which is not: if it is not to be copied from that one, say so of "interaction_name" in the condition / compiles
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

///|
/// `Say` declares its `text` ExternalBlobRef, and `Whisper` does not. Whatever way the condition says
/// which of them it is about, only what may copy the text of `Say` is refused.
test "a condition on the name of the interaction says whose payload is copied" {
  let named = (op : @core.MatchOp) => {
    @core.BoolExp::atom("record.interaction_name", op)
  }
  let say = named(@core.MatchOp::eq("Say"))
  let whisper = named(@core.MatchOp::eq("Whisper"))
  let other = @core.BoolExp::atom("record.user_id", @core.MatchOp::eq("u"))
  let cases : Array[(String, @core.BoolExp)] = [
    ("= Whisper", whisper),
    ("not (= Say)", Not(say)),
    ("<> Say", named(@core.MatchOp::ne("Say"))),
    ("not in [Say]", named(NotIn([@core.JsonLiteral::new("Say")]))),
    ("not in [Say], and another", And(Not(say), other)),
    ("not (= Say or another)", Not(Or(say, other))),
    ("not (not (= Whisper))", Not(Not(whisper))),
    ("= Say", say),
    ("not (= Whisper)", Not(whisper)),
    ("<> Whisper", named(@core.MatchOp::ne("Whisper"))),
    ("another", other),
    ("not another", Not(other)),
    ("not (= Say and another)", Not(And(say, other))),
    ("not in [null]", named(NotIn([@core.JsonLiteral::new(Json::null())]))),
  ]
  inspect(
    cases
    .map(one => {
      let (name, condition) = one
      let told = ecc_told(Told(condition), kept=false)
      "\{name}: \{if told.contains("'Say'") { "refused" } else { told }}"
    })
    .join("\n"),
    content=(
      #|= Whisper: compiles
      #|not (= Say): compiles
      #|<> Say: compiles
      #|not in [Say]: compiles
      #|not in [Say], and another: compiles
      #|not (= Say or another): compiles
      #|not (not (= Whisper)): compiles
      #|= Say: refused
      #|not (= Whisper): refused
      #|<> Whisper: refused
      #|another: refused
      #|not another: refused
      #|not (= Say and another): refused
      #|not in [null]: refused
    ),
  )
}
