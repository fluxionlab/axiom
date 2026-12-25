/// A declaration that nothing can carry out, or that nothing goes by, is refused by
/// `Schema::compile`, and the error says which declaration it is and what of it.
///
/// Up to cb308808 every schema below that is refused here compiled. Some failed when the tables
/// were made, some at the first write, some did nothing without a word (docs/escaped-defects).

///|
fn dwe_action(
  name : String,
  event_entity~ : String = @core.interaction_event_entity_name,
) -> @core.Interaction {
  @core.Interaction::public(
    name~,
    action=@core.Action::new("act", kind=@core.ActionKind::Create),
    event_entity_name=event_entity,
  )
}

///|
fn dwe_is(column : String, value : String) -> @core.BoolExp {
  @core.BoolExp::atom(column, @core.MatchOp::eq(Json::string(value)))
}

///|
fn dwe_module(
  entities : Array[@core.Entity],
  relations~ : Array[@core.Relation] = [],
  bindings~ : Array[@core.ComputationBinding] = [],
  dictionaries~ : Array[@core.RealDictionary] = [],
  interactions~ : Array[@core.Interaction] = [dwe_action("Go")],
  event_sources~ : Array[@core.EventSource] = [],
  triggers~ : Array[@core.ScheduledTriggerSpec] = [],
  processes~ : Array[@core.ExternalProcessSpec] = [],
) -> @core.SchemaModule {
  @core.SchemaModule::new(
    "dwe",
    entities~,
    relations~,
    dictionaries~,
    interactions~,
    event_sources~,
    computation_bindings=bindings,
    scheduled_triggers=triggers,
    external_processes=processes,
  )
}

///|
/// The declaration the error is about, and what it says of it.
fn dwe_text(err : @core.SchemaError) -> String {
  match err {
    ConflictingDeclaration(kind~, name~, detail~) =>
      "\{kind} \{name}: \{detail}"
    InvalidComputation(owner~, detail~) => "computation on \{owner}: \{detail}"
    InvalidScheduledTrigger(trigger~, detail~) =>
      "trigger \{trigger}: \{detail}"
    InvalidInteraction(interaction~, detail~) =>
      "interaction \{interaction}: \{detail}"
    InvalidEventSource(event_source~, detail~) =>
      "event source \{event_source}: \{detail}"
    UnknownReference(owner_kind~, owner_name~, ref_kind~, ref_name~) =>
      "\{owner_kind} \{owner_name}: no \{ref_kind} \{ref_name}"
    DuplicateDerivedOwner(target~, first_owner~, second_owner~) =>
      "\{target} has the owners \{first_owner} and \{second_owner}"
    InvalidExternalProcess(process~, detail~) =>
      "InvalidExternalProcess \{process} \{detail}"
    _ => "an error these tests do not look for"
  }
}

///|
/// What `Schema::compile` says to the module, or that it compiles.
fn dwe_answer(m : @core.SchemaModule) -> String {
  try {
    let _ = @core.Schema::compile([m])
    "compiles"
  } catch {
    err => dwe_text(err)
  }
}

///|
/// Collects the cases that do not go as they should, so that one run names them all.
priv struct DweCases {
  wrong : Array[String]
}

///|
fn DweCases::new() -> DweCases {
  { wrong: [], }
}

///|
/// The module is refused, and the error has every one of `names` in it.
fn DweCases::refused(
  self : DweCases,
  label : String,
  m : @core.SchemaModule,
  names : Array[String],
) -> Unit {
  let answer = dwe_answer(m)
  if answer == "compiles" || names.iter().any(n => !answer.contains(n)) {
    self.wrong.push(
      "\{label}: wanted a refusal with \{names.join(", ")}, got: \{answer}",
    )
  }
}

///|
fn DweCases::compiles(
  self : DweCases,
  label : String,
  m : @core.SchemaModule,
) -> Unit {
  let answer = dwe_answer(m)
  if answer != "compiles" {
    self.wrong.push("\{label}: \{answer}")
  }
}

///|
fn DweCases::done(self : DweCases) -> Unit raise {
  assert_true(self.wrong.is_empty(), msg="\n" + self.wrong.join("\n"))
}

///|
fn dwe_a() -> @core.Entity {
  @core.Entity::new("A", properties=[
    @core.Property::string("x"),
    @core.Property::int("n", nullable=true),
    @core.Property::string("status", nullable=true),
  ])
}

///|
fn dwe_b() -> @core.Entity {
  @core.Entity::new("B", properties=[
    @core.Property::string("x"),
    @core.Property::int("n", nullable=true),
  ])
}

///|
fn dwe_view(
  name : String,
  base : String,
  properties : Array[@core.Property],
) -> @core.Entity {
  @core.Entity::new(
    name,
    properties~,
    filtered=Some(
      @core.FilteredEntitySpec::new(
        base_entity=base,
        match_exp=dwe_is("x", "1"),
      ),
    ),
  )
}

///|
fn dwe_relation(
  name : String,
  source : String,
  target : String,
  properties~ : Array[@core.Property] = [],
  filtered~ : @core.FilteredRelationSpec? = None,
  merged~ : @core.MergedRelationSpec? = None,
) -> @core.Relation {
  @core.Relation::new(
    name=Some(name),
    source~,
    source_property="\{name}_out",
    target~,
    target_property="\{name}_in",
    cardinality=@core.Cardinality::ManyToMany,
    properties~,
    filtered~,
    merged~,
  )
}

///|
fn dwe_binding(
  target : @core.BindingTarget,
  spec : @core.ComputationSpec,
) -> @core.ComputationBinding {
  @core.ComputationBinding::new(id=Some("the_binding"), target~, spec~)
}

///|
fn dwe_count() -> @core.ComputationSpec {
  @core.ComputationSpec::Count(@core.CountSpec::new(record_name="B"))
}

///|
test "a relation is not an end of another relation" {
  let cases = DweCases::new()
  let ab = dwe_relation("AB", "A", "B")
  let view = dwe_relation(
    "ABx",
    "A",
    "B",
    filtered=Some(
      @core.FilteredRelationSpec::new(
        base_relation="AB",
        match_exp=dwe_is("source.x", "1"),
      ),
    ),
  )
  for end in ["AB", "ABx"] {
    cases.refused(
      "source \{end}",
      dwe_module([dwe_a(), dwe_b()], relations=[
        ab,
        view,
        dwe_relation("Of", end, "B"),
      ]),
      ["Of", "source '\{end}'"],
    )
    cases.refused(
      "target \{end}",
      dwe_module([dwe_a(), dwe_b()], relations=[
        ab,
        view,
        dwe_relation("Of", "B", end),
      ]),
      ["Of", "target '\{end}'"],
    )
  }
  cases.compiles(
    "between entities",
    dwe_module([dwe_a(), dwe_b()], relations=[ab, view]),
  )
  cases.done()
}

///|
fn dwe_machine(
  owned~ : Array[String] = [],
  patched~ : Array[String] = [],
  version? : String,
  fence? : String,
) -> @core.RecordStateMachineSpec {
  @core.RecordStateMachineSpec::new(
    state_property="status",
    states=[@core.StateNodeSpec::new("s"), @core.StateNodeSpec::new("u")],
    initial_state="s",
    owned_properties=owned,
    version_property=version,
    fence_property=fence,
    transfers=[
      @core.RecordStateTransferSpec::new(
        current="s",
        next="u",
        trigger_record=@core.interaction_event_entity_name,
        target_id_path="payload.id",
        trigger_match=Some(dwe_is("interaction_name", "Go")),
        patch_fields=patched.map(property => {
          @core.FieldPatchSpec::new(
            property~,
            expr=@core.FieldPatchExpr::literal(Json::number(7.0)),
          )
        }),
      ),
    ],
  )
}

///|
/// The columns a state machine can be about, on an entity and on a relation.
fn dwe_job_columns() -> Array[@core.Property] {
  [
    @core.Property::string("status", nullable=true),
    @core.Property::int("n", nullable=true),
    @core.Property::int("v", nullable=true),
    @core.Property::int("f", nullable=true),
    @core.Property::timestamp("due", nullable=true),
  ]
}

///|
fn dwe_machine_on(
  record : String,
  target : Array[String],
  machine : @core.RecordStateMachineSpec,
) -> @core.SchemaModule {
  let on = if target is [only] {
    @core.BindingTarget::Property(record~, property=only)
  } else {
    @core.BindingTarget::Properties(
      record~,
      properties=ReadOnlyArray::from_array(target),
    )
  }
  dwe_module(
    [@core.Entity::new("J", properties=dwe_job_columns()), dwe_a(), dwe_b()],
    relations=[dwe_relation("L", "A", "B", properties=dwe_job_columns())],
    bindings=[dwe_binding(on, RecordStateMachine(machine))],
  )
}

///|
test "the target of a state machine has every column the machine writes" {
  let cases = DweCases::new()
  for record in ["J", "L"] {
    cases.refused(
      "\{record}: state",
      dwe_machine_on(record, ["n"], dwe_machine(owned=["n"])),
      ["the_binding", "state_property 'status'", record],
    )
    cases.refused(
      "\{record}: patched column",
      dwe_machine_on(
        record,
        ["status"],
        dwe_machine(owned=["n"], patched=["n"]),
      ),
      ["the_binding", "'n'", record],
    )
    cases.refused(
      "\{record}: owned column nothing writes",
      dwe_machine_on(record, ["status"], dwe_machine(owned=["n"])),
      ["the_binding", "'n'", record],
    )
    cases.refused(
      "\{record}: version",
      dwe_machine_on(record, ["status"], dwe_machine(version="v")),
      ["the_binding", "version_property 'v'", record],
    )
    cases.compiles(
      "\{record}: all of them",
      dwe_machine_on(
        record,
        ["status", "n", "v"],
        dwe_machine(owned=["n"], patched=["n"], version="v"),
      ),
    )
  }
  cases.refused(
    "inline, with a version",
    dwe_module([
      @core.Entity::new("J", properties=[
        @core.Property::string(
          "status",
          nullable=true,
          computation=Some(RecordStateMachine(dwe_machine(version="v"))),
        ),
        @core.Property::int("v", nullable=true),
      ]),
    ]),
    ["J.status", "version_property 'v'"],
  )
  cases.compiles(
    "inline, the state alone",
    dwe_module([
      @core.Entity::new("J", properties=[
        @core.Property::string(
          "status",
          nullable=true,
          computation=Some(RecordStateMachine(dwe_machine())),
        ),
      ]),
    ]),
  )
  cases.done()
}

///|
test "a state machine does not have its own fence among the columns it writes" {
  let cases = DweCases::new()
  cases.refused(
    "patched",
    dwe_machine_on(
      "J",
      ["status", "f"],
      dwe_machine(owned=["f"], patched=["f"], fence="f"),
    ),
    ["the_binding", "fence_property 'f'"],
  )
  cases.refused(
    "version",
    dwe_machine_on("J", ["status", "f"], dwe_machine(version="f", fence="f")),
    ["the_binding", "fence_property 'f'"],
  )
  cases.done()
}

///|
/// `J` with a fence the trigger or the machine under test goes by, and what advances it.
fn dwe_fenced(
  owner : String,
  trigger_fence? : String,
  machine_fence? : String,
) -> @core.SchemaModule {
  let bindings = []
  let processes = []
  let triggers = [
    @core.ScheduledTriggerSpec::new(
      name="the_trigger",
      host_entity="J",
      due_at_property="due",
      fence_property=trigger_fence,
      target_interaction=Some("Go"),
    ),
  ]
  let bump = @core.FieldPatchSpec::new(
    property="f",
    expr=@core.FieldPatchExpr::IncrementInt(field="f", delta=1L),
  )
  match owner {
    "machine" =>
      bindings.push(
        dwe_binding(
          Properties(record="J", properties=["status", "f"]),
          RecordStateMachine(dwe_machine(owned=["f"], patched=["f"])),
        ),
      )
    "machine version" =>
      bindings.push(
        dwe_binding(
          Properties(record="J", properties=["status", "f"]),
          RecordStateMachine(dwe_machine(version="f")),
        ),
      )
    "process" =>
      processes.push(
        @core.ExternalProcessSpec::new(
          name="p",
          host_entity="J",
          attempt_fence_property="f",
          outbox_topic="topic",
          trigger_interaction_names=["Go"],
        ),
      )
    "trigger" =>
      triggers.push(
        @core.ScheduledTriggerSpec::new(
          name="other_trigger",
          host_entity="J",
          due_at_property="due",
          on_due_patches=[bump],
        ),
      )
    _ => ()
  }
  if machine_fence is Some(fence) {
    bindings.push(
      @core.ComputationBinding::new(
        id=Some("the_machine"),
        target=Property(record="J", property="status"),
        spec=RecordStateMachine(dwe_machine(fence~)),
      ),
    )
  }
  dwe_module(
    [@core.Entity::new("J", properties=dwe_job_columns())],
    bindings~,
    triggers~,
    processes~,
  )
}

///|
test "a fence is a column a declaration advances" {
  let cases = DweCases::new()
  cases.refused("trigger", dwe_fenced("the action", trigger_fence="f"), [
    "the_trigger", "fence_property 'f'", "J",
  ])
  cases.refused("machine", dwe_fenced("the action", machine_fence="f"), [
    "the_machine", "fence_property 'f'", "J",
  ])
  for owner in ["machine", "machine version", "process", "trigger"] {
    cases.compiles("trigger, by \{owner}", dwe_fenced(owner, trigger_fence="f"))
  }
  for owner in ["process", "trigger"] {
    cases.compiles("machine, by \{owner}", dwe_fenced(owner, machine_fence="f"))
  }
  cases.compiles("no fence", dwe_fenced("the action"))
  cases.done()
}

///|
/// `Doc` and `Memo` are merged in `Paper`; `OpenDoc` is a view of `Doc`, `OpenBig` one of that, and
/// `OpenPaper` one of `Paper`. The declaration under test, on `host`, goes by the fence `f`, which
/// a declaration on each of `owners` advances.
fn dwe_fence_named(
  host : String,
  owners : Array[String],
  by~ : String,
) -> @core.SchemaModule {
  let columns = dwe_job_columns()
  let view = fn(name : String, base : String) {
    @core.Entity::new(
      name,
      properties=columns,
      filtered=Some(
        @core.FilteredEntitySpec::new(
          base_entity=base,
          match_exp=dwe_is("status", "s"),
        ),
      ),
    )
  }
  let triggers = owners.map(owner => {
    @core.ScheduledTriggerSpec::new(
      name="owner_\{owner}",
      host_entity=owner,
      due_at_property="due",
      on_due_patches=[
        @core.FieldPatchSpec::new(
          property="f",
          expr=@core.FieldPatchExpr::IncrementInt(field="f", delta=1L),
        ),
      ],
    )
  })
  let bindings = []
  if by == "machine" {
    bindings.push(
      @core.ComputationBinding::new(
        id=Some("the_machine"),
        target=Property(record=host, property="status"),
        spec=RecordStateMachine(dwe_machine(fence="f")),
      ),
    )
  } else {
    triggers.push(
      @core.ScheduledTriggerSpec::new(
        name="the_trigger",
        host_entity=host,
        due_at_property="due",
        fence_property=Some("f"),
        target_interaction=Some("Go"),
      ),
    )
  }
  dwe_module(
    [
      @core.Entity::new("Doc", properties=columns),
      @core.Entity::new("Memo", properties=columns),
      view("OpenDoc", "Doc"),
      view("OpenBig", "OpenDoc"),
      @core.Entity::new(
        "Paper",
        merged=Some(
          @core.MergedEntitySpec::new(
            input_entities=["Doc", "Memo"],
            common_properties=columns,
          ),
        ),
      ),
      view("OpenPaper", "Paper"),
    ],
    bindings~,
    triggers~,
  )
}

///|
/// The rows of a record are those of the entities it is of. A fence is advanced when a declaration
/// owns the column of each of them, by whichever name it says so.
test "a fence is the same column by every name of the record" {
  let cases = DweCases::new()
  let of_doc = ["Doc", "OpenDoc", "OpenBig"]
  let of_both = ["Paper", "OpenPaper"]
  for by in ["trigger", "machine"] {
    let the = "the_\{by}"
    for host in [..of_doc, ..of_both] {
      for owner in of_both {
        cases.compiles(
          "\{by} on \{host}, by \{owner}",
          dwe_fence_named(host, [owner], by~),
        )
      }
      cases.compiles(
        "\{by} on \{host}, by each input",
        dwe_fence_named(host, ["OpenDoc", "Memo"], by~),
      )
      cases.refused(
        "\{by} on \{host}, by nobody",
        dwe_fence_named(host, [], by~),
        [the, "fence_property 'f'"],
      )
    }
    for host in of_doc {
      for owner in of_doc {
        cases.compiles(
          "\{by} on \{host}, by \{owner}",
          dwe_fence_named(host, [owner], by~),
        )
      }
      cases.refused(
        "\{by} on \{host}, by Memo",
        dwe_fence_named(host, ["Memo"], by~),
        [the, "fence_property 'f'", "'Doc'"],
      )
    }
    // The column of the other input is one actions write.
    for host in of_both {
      for owner in of_doc {
        cases.refused(
          "\{by} on \{host}, by \{owner}",
          dwe_fence_named(host, [owner], by~),
          [the, "fence_property 'f'", "'Memo'"],
        )
      }
    }
  }
  cases.done()
}

///|
test "a view declares no column its base does not have as it says" {
  let cases = DweCases::new()
  let own = @core.Property::int("extra", nullable=true)
  let merged = @core.Entity::new(
    "M",
    merged=Some(
      @core.MergedEntitySpec::new(input_entities=["A", "B"], common_properties=[
        @core.Property::string("common", nullable=true),
      ]),
    ),
  )
  cases.refused(
    "a column of its own",
    dwe_module([dwe_a(), dwe_view("V", "A", [own])]),
    ["V", "'extra'", "'A'"],
  )
  cases.refused(
    "a column of its own, counted",
    dwe_module([dwe_a(), dwe_b(), dwe_view("V", "A", [own])], bindings=[
      dwe_binding(Property(record="V", property="extra"), dwe_count()),
    ]),
    ["V", "'extra'", "'A'"],
  )
  cases.refused(
    "a column of its own, computed where it is declared",
    dwe_module([
      dwe_a(),
      dwe_b(),
      dwe_view("V", "A", [
        @core.Property::int(
          "extra",
          nullable=true,
          computation=Some(dwe_count()),
        ),
      ]),
    ]),
    ["V", "'extra'", "'A'"],
  )
  cases.refused(
    "a view of a view",
    dwe_module([dwe_a(), dwe_view("V", "A", []), dwe_view("W", "V", [own])]),
    ["W", "'extra'"],
  )
  cases.refused(
    "a view of a merged entity",
    dwe_module([dwe_a(), dwe_b(), merged, dwe_view("V", "M", [own])]),
    ["V", "'extra'", "'M'"],
  )
  cases.refused(
    "another type than the base",
    dwe_module([
      dwe_a(),
      dwe_view("V", "A", [@core.Property::string("n", nullable=true)]),
    ]),
    ["V", "'n'", "'A'"],
  )
  cases.refused(
    "a default the base does not have",
    dwe_module([
      dwe_a(),
      dwe_view("V", "A", [
        @core.Property::int(
          "n",
          nullable=true,
          default_value=Some(@core.DefaultValueSpec::literal(Json::number(1.0))),
        ),
      ]),
    ]),
    ["V", "'n'", "'A'"],
  )
  let with_default = (repr : String) => {
    @core.Property::int(
      "big",
      default_value=Some(
        @core.DefaultValueSpec::literal(Json::number(9007199254740992.0, repr~)),
      ),
    )
  }
  let base = @core.Entity::new("Big", properties=[
    @core.Property::string("x"),
    with_default("9007199254740992"),
  ])
  cases.refused(
    "a default that is another integer and the same float",
    dwe_module([base, dwe_view("V", "Big", [with_default("9007199254740993")])]),
    ["V", "'big'", "'Big'"],
  )
  cases.compiles(
    "the default of the base, written in another way",
    dwe_module([
      base,
      dwe_view("V", "Big", [with_default("9007199254740992.0")]),
    ]),
  )
  cases.refused(
    "a relation",
    dwe_module([dwe_a(), dwe_b()], relations=[
      dwe_relation("AB", "A", "B"),
      dwe_relation(
        "ABx",
        "A",
        "B",
        properties=[own],
        filtered=Some(
          @core.FilteredRelationSpec::new(
            base_relation="AB",
            match_exp=dwe_is("source.x", "1"),
          ),
        ),
      ),
    ]),
    ["ABx", "'extra'", "'AB'"],
  )
  let same = @core.Property::int("n", nullable=true)
  cases.compiles(
    "a column of the base, counted for the rows of the view",
    dwe_module([dwe_a(), dwe_b(), dwe_view("V", "A", [same])], bindings=[
      dwe_binding(Property(record="V", property="n"), dwe_count()),
    ]),
  )
  cases.compiles(
    "the same, computed where it is declared",
    dwe_module([
      dwe_a(),
      dwe_b(),
      dwe_view("V", "A", [
        @core.Property::int("n", nullable=true, computation=Some(dwe_count())),
      ]),
    ]),
  )
  cases.compiles(
    "through a view",
    dwe_module([dwe_a(), dwe_view("V", "A", []), dwe_view("W", "V", [same])]),
  )
  cases.compiles(
    "the common property of a merged entity",
    dwe_module([
      dwe_a(),
      dwe_b(),
      merged,
      dwe_view("V", "M", [@core.Property::string("common", nullable=true)]),
    ]),
  )
  cases.done()
}

///|
fn dwe_event_columns() -> Array[@core.Property] {
  [
    @core.Property::string("interaction_name"),
    @core.Property::string("user_id", nullable=true),
    @core.Property::string("payload_json"),
    @core.Property::int("created_at"),
  ]
}

///|
fn dwe_event(
  properties : Array[@core.Property],
  name~ : String = "E",
  required~ : Array[String] = [],
  more~ : Array[@core.Entity] = [],
  bindings~ : Array[@core.ComputationBinding] = [],
) -> @core.SchemaModule {
  dwe_module(
    [
      @core.Entity::new(
        name,
        properties~,
        non_null_constraints=required.map(p => {
          @core.NonNullConstraint::new("\{p}_there", p)
        }),
      ),
      dwe_b(),
    ] +
    more,
    interactions=[dwe_action("TheAction", event_entity=name)],
    bindings~,
  )
}

///|
test "the event entity of an interaction can take the event" {
  let cases = DweCases::new()
  let all = dwe_event_columns()
  let without = fn(name : String) { all.filter(p => p.name != name) }
  cases.compiles("all columns", dwe_event(all))
  for column in all {
    cases.refused("without \{column.name}", dwe_event(without(column.name)), [
      "TheAction",
      "'E'",
      "'\{column.name}'",
    ])
  }
  cases.refused(
    "the framework's event entity, declared without a column",
    dwe_event(without("payload_json"), name=@core.interaction_event_entity_name),
    [@core.interaction_event_entity_name, "'payload_json'"],
  )
  for
    kind, wrong in [
      @core.Property::int("interaction_name"),
      @core.Property::int("user_id", nullable=true),
      @core.Property::int("payload_json"),
      @core.Property::bytes("payload_json"),
      @core.Property::string("created_at"),
      @core.Property::float("created_at"),
      @core.Property::new(
        "interaction_name",
        @core.PropertyKind::Scalar(String),
        collection=true,
      ),
    ] {
    cases.refused(
      "\{wrong.name}, wrong declaration \{kind}",
      dwe_event([..without(wrong.name), wrong]),
      ["TheAction", "'E'", "'\{wrong.name}'"],
    )
  }
  cases.compiles(
    "created_at as a timestamp",
    dwe_event(
      [..without("created_at"), @core.Property::timestamp("created_at")],
    ),
  )
  cases.refused(
    "a column nobody fills",
    dwe_event([..all, @core.Property::string("title", nullable=false)]),
    ["TheAction", "'E'", "'title'"],
  )
  cases.refused(
    "a column nobody fills, by a constraint",
    dwe_event([..all, @core.Property::string("title", nullable=true)], required=[
      "title",
    ]),
    ["TheAction", "'E'", "'title'"],
  )
  cases.compiles(
    "columns that are filled",
    dwe_event(
      [
        ..all,
        @core.Property::string("title", nullable=true),
        @core.Property::int(
          "weight",
          nullable=false,
          default_value=Some(@core.DefaultValueSpec::literal(Json::number(1.0))),
        ),
        @core.Property::timestamp(
          "seen_at",
          nullable=false,
          default_value=Some(@core.DefaultValueSpec::NowMs),
        ),
      ],
    ),
  )
  cases.compiles(
    "the state of a machine",
    dwe_event([..all, @core.Property::string("status", nullable=false)], bindings=[
      dwe_binding(
        Property(record="E", property="status"),
        RecordStateMachine(dwe_machine()),
      ),
    ]),
  )
  cases.refused(
    "a column a computation has",
    dwe_event(all, bindings=[
      dwe_binding(Property(record="E", property="created_at"), dwe_count()),
    ]),
    ["TheAction", "'E'", "'created_at'"],
  )
  let e = @core.Entity::new("E", properties=all)
  let on = [dwe_action("TheAction", event_entity="Other")]
  cases.refused(
    "a view",
    dwe_module(
      [
        e,
        @core.Entity::new(
          "Other",
          filtered=Some(
            @core.FilteredEntitySpec::new(
              base_entity="E",
              match_exp=dwe_is("interaction_name", "TheAction"),
            ),
          ),
        ),
      ],
      interactions=on,
    ),
    ["TheAction", "'Other'"],
  )
  let e2 = @core.Entity::new("E2", properties=all)
  let both = @core.Entity::new(
    "Other",
    merged=Some(@core.MergedEntitySpec::new(input_entities=["E", "E2"])),
  )
  cases.refused("a merged entity", dwe_module([e, e2, both], interactions=on), [
    "TheAction", "'Other'",
  ])
  cases.compiles(
    "an input of a merged entity",
    dwe_module([e, e2, both], interactions=[
      dwe_action("TheAction", event_entity="E"),
    ]),
  )
  cases.refused(
    "an entity a computation makes",
    dwe_module(
      [e, dwe_b()],
      interactions=[dwe_action("TheAction", event_entity="E")],
      bindings=[
        dwe_binding(
          Entity("E"),
          Transform(
            @core.TransformSpec::new(
              track=EventTrack(event_deps=[@core.EventDepSpec::new("b", "B")]),
              callback_name="cb",
            ),
          ),
        ),
      ],
    ),
    ["TheAction", "'E'"],
  )
  cases.done()
}

///|
/// An event nobody keeps makes no row, so its entity is not asked for anything. Whether it is kept
/// is not said by the annotation alone: with a consumer, telemetry and a `Get` keep theirs.
test "an entity that takes no event is refused where the event is kept" {
  let cases = DweCases::new()
  let module_ = fn(
    interaction : @core.Interaction?,
    source : @core.EventSource?,
    consumed : Bool,
  ) {
    @core.SchemaModule::new(
      "kept",
      entities=[
        dwe_a(),
        @core.Entity::new("Log", properties=[
          @core.Property::int("user_id", nullable=true),
        ]),
      ],
      interactions=if interaction is Some(it) { [it] } else { [] },
      event_sources=if source is Some(it) { [it] } else { [] },
      outboxes=if consumed {
        [
          @core.OutboxSpec::new(
            name="told",
            topic="told",
            source_record="Log",
            mutation_types=[Create],
          ),
        ]
      } else {
        []
      },
    )
  }
  let audit : @core.EventPersistence = TransactionalAudit(
    capture_result_ids=false,
    retention_ttl_ms=None,
  )
  for
    one in [
      ("auto", @core.EventPersistence::Auto, true),
      ("audit", audit, true),
      ("telemetry", TelemetryStream, false),
      ("ephemeral", Ephemeral, false),
    ] {
    let (name, persistence, kept) = one
    let act = Some(
      @core.Interaction::new(
        name="TheAction",
        action=@core.Action::new("act", kind=Custom("act")),
        visibility=Public,
        event_entity_name="Log",
        persistence~,
      ),
    )
    let get = Some(
      @core.Interaction::new(
        name="TheAction",
        action=@core.Action::new("get", kind=Get),
        visibility=Public,
        data=Some(@core.Data::new("A")),
        event_entity_name="Log",
        persistence~,
      ),
    )
    let source = Some(@core.EventSource::new("the_source", "Log", persistence~))
    let answers = fn(
      what : String,
      m : @core.SchemaModule,
      kept : Bool,
      who : String,
    ) {
      if kept {
        cases.refused("\{name}, \{what}", m, [who, "'Log'"])
      } else {
        cases.compiles("\{name}, \{what}", m)
      }
    }
    answers("an action", module_(act, None, false), kept, "TheAction")
    answers("a Get", module_(get, None, false), name == "audit", "TheAction")
    answers("an event source", module_(None, source, false), kept, "the_source")
    // The compiler refuses a consumer of what is ephemeral.
    if name != "ephemeral" {
      answers(
        "an action, consumed",
        module_(act, None, true),
        true,
        "TheAction",
      )
      answers("a Get, consumed", module_(get, None, true), true, "TheAction")
      answers(
        "an event source, consumed",
        module_(None, source, true),
        true,
        "the_source",
      )
    }
  }
  cases.done()
}

///|
test "the event entity of an event source can take the event" {
  let cases = DweCases::new()
  let source = fn(entities : Array[@core.Entity], entity_name : String) {
    dwe_module(entities, event_sources=[
      @core.EventSource::new("the_source", entity_name),
    ])
  }
  cases.compiles("any entity", source([dwe_a()], "A"))
  for
    kind, wrong in [
      @core.Property::int("interaction_name", nullable=true),
      @core.Property::int("event_source_name", nullable=true),
      @core.Property::int("user_id", nullable=true),
      @core.Property::int("payload_json", nullable=true),
      @core.Property::string("created_at", nullable=true),
    ] {
    cases.refused(
      "\{wrong.name}, wrong declaration \{kind}",
      source([@core.Entity::new("S", properties=[wrong])], "S"),
      ["the_source", "'S'", "'\{wrong.name}'"],
    )
  }
  cases.compiles(
    "columns that take it",
    source(
      [
        @core.Entity::new(
          "S",
          properties=[
            @core.Property::string("event_source_name"),
            @core.Property::string("needed", nullable=false),
            ..dwe_event_columns(),
          ],
        ),
      ],
      "S",
    ),
  )
  cases.refused("a view", source([dwe_a(), dwe_view("V", "A", [])], "V"), [
    "the_source", "'V'",
  ])
  cases.refused(
    "a merged entity",
    source(
      [
        dwe_a(),
        dwe_b(),
        @core.Entity::new(
          "M",
          merged=Some(@core.MergedEntitySpec::new(input_entities=["A", "B"])),
        ),
      ],
      "M",
    ),
    ["the_source", "'M'"],
  )
  cases.done()
}

///|
/// `E` takes the events of `TheAction` and of `the_source`, and a trigger on `J` comes to `target`.
fn dwe_user(
  user : @core.Property,
  target~ : String,
  required~ : Array[String] = [],
) -> @core.SchemaModule {
  dwe_module(
    [
      @core.Entity::new(
        "E",
        properties=[
          ..dwe_event_columns().filter(p => p.name != "user_id"),
          user,
        ],
        non_null_constraints=required.map(p => {
          @core.NonNullConstraint::new("\{p}_there", p)
        }),
      ),
      @core.Entity::new("J", properties=dwe_job_columns()),
    ],
    interactions=[dwe_action("TheAction", event_entity="E"), dwe_action("Go")],
    event_sources=[
      @core.EventSource::new("the_source", "E"),
      @core.EventSource::new("other_source", "J"),
    ],
    triggers=[
      @core.ScheduledTriggerSpec::new(
        name="the_trigger",
        host_entity="J",
        due_at_property="due",
        target_interaction=match target {
          "TheAction" | "Go" => Some(target)
          _ => None
        },
        target_event_source=match target {
          "the_source" | "other_source" => Some(target)
          _ => None
        },
      ),
    ],
  )
}

///|
/// A dispatch without a user is one the constraint stops. Only a trigger never has one.
test "an event entity may want a user, unless a trigger makes the event" {
  let cases = DweCases::new()
  let free = @core.Property::string("user_id", nullable=true)
  let wanted = @core.Property::string("user_id", nullable=false)
  for target in ["TheAction", "the_source", "Go", "other_source"] {
    cases.compiles("a user or none, \{target}", dwe_user(free, target~))
    let by_constraint = dwe_user(free, target~, required=["user_id"])
    if target is ("TheAction" | "the_source") {
      let names = [target, "'E'", "'user_id'", "'the_trigger'"]
      cases.refused("a user, \{target}", dwe_user(wanted, target~), names)
      cases.refused("a user by a constraint, \{target}", by_constraint, names)
    } else {
      cases.compiles("a user, \{target}", dwe_user(wanted, target~))
      cases.compiles("a user by a constraint, \{target}", by_constraint)
    }
  }
  cases.done()
}

///|
fn dwe_sequence(name : String) -> @core.ComputationSpec {
  @core.ComputationSpec::ScopedSequence(
    @core.ScopedSequenceSpec::new(name~, scope=[
      @core.ScopedSequenceScopeItem::ScalarScope(
        name="x",
        scalar_type=@core.ScalarType::String,
        path="x",
      ),
    ]),
  )
}

///|
test "a computation has a target it can write" {
  let cases = DweCases::new()
  let on = fn(target : @core.BindingTarget, spec : @core.ComputationSpec) {
    dwe_module(
      [dwe_a(), dwe_b()],
      relations=[dwe_relation("AB", "A", "B")],
      dictionaries=[
        @core.RealDictionary::new("d", @core.ScalarType::Int),
        @core.RealDictionary::new("d2", @core.ScalarType::Int),
      ],
      bindings=[dwe_binding(target, spec)],
    )
  }
  let match_x = dwe_is("x", "1")
  let one_value : Array[(String, @core.ComputationSpec)] = [
    ("Count", dwe_count()),
    (
      "Summation",
      Summation(@core.SummationSpec::new(record_name="B", value_field="n")),
    ),
    (
      "Average",
      Average(@core.AverageSpec::new(record_name="B", value_field="n")),
    ),
    (
      "Every",
      Every(@core.EverySpec::new(record_name="B", match_exp=Some(match_x))),
    ),
    ("Any", Any(@core.AnySpec::new(record_name="B", match_exp=Some(match_x)))),
    ("Min", Min(@core.MinSpec::new(record_name="B", value_field="n"))),
    ("Max", Max(@core.MaxSpec::new(record_name="B", value_field="n"))),
    (
      "WeightedSummation",
      WeightedSummation(
        @core.WeightedSummationSpec::new(
          record_name="B",
          weight_field="n",
          value_field="n",
        ),
      ),
    ),
    (
      "LatestBy",
      LatestBy(
        @core.LatestBySpec::new(
          record_name="B",
          order_field="n",
          value_field="n",
        ),
      ),
    ),
    ("RealTime", RealTime(@core.RealTimeSpec::new(callback_name="cb"))),
  ]
  for spec in one_value {
    cases.refused("\{spec.0} on an entity", on(Entity("A"), spec.1), [
      "the_binding",
      spec.0,
      "A",
    ])
    cases.refused("\{spec.0} on a relation", on(Relation("AB"), spec.1), [
      "the_binding",
      spec.0,
      "AB",
    ])
    cases.compiles(
      "\{spec.0} on a column",
      on(Property(record="A", property="n"), spec.1),
    )
    cases.compiles("\{spec.0} on a dictionary", on(Global("d"), spec.1))
  }
  let dictionary = @core.ComputationSpec::RealDictionary(
    @core.DictionaryComputationSpec::new(
      dictionary_name="d",
      callback_name="cb",
    ),
  )
  cases.compiles(
    "RealDictionary on its dictionary",
    on(Global("d"), dictionary),
  )
  cases.refused(
    "RealDictionary on another dictionary",
    on(Global("d2"), dictionary),
    ["the_binding", "'d'", "d2"],
  )
  cases.refused(
    "RealDictionary on a column",
    on(Property(record="A", property="n"), dictionary),
    ["the_binding", "RealDictionary", "A.n"],
  )
  cases.refused("RealDictionary on an entity", on(Entity("A"), dictionary), [
    "the_binding", "RealDictionary", "A",
  ])
  cases.done()
}

///|
test "a sequence is not on a record rows come into and leave" {
  let cases = DweCases::new()
  let no = @core.Property::int("no", nullable=true)
  let numbered = fn(name : String) {
    @core.Entity::new(name, properties=[@core.Property::string("x"), no])
  }
  let merged = fn(name : String, inputs : Array[String]) {
    @core.Entity::new(
      name,
      merged=Some(
        @core.MergedEntitySpec::new(input_entities=inputs, common_properties=[
          no,
        ]),
      ),
    )
  }
  let link = fn(
    name : String,
    filtered : @core.FilteredRelationSpec?,
    merged : @core.MergedRelationSpec?,
  ) {
    dwe_relation(
      name,
      "P",
      "Q",
      properties=if merged is Some(_) {
        []
      } else {
        [@core.Property::string("x", nullable=true), no]
      },
      filtered~,
      merged~,
    )
  }
  let on = fn(record : String) {
    dwe_module(
      [
        numbered("P"),
        numbered("Q"),
        numbered("R"),
        dwe_view("V", "P", [no]),
        merged("Pure", ["Q", "R"]),
      ],
      relations=[
        link("L", None, None),
        link(
          "Lx",
          Some(
            @core.FilteredRelationSpec::new(
              base_relation="L",
              match_exp=dwe_is("x", "1"),
            ),
          ),
          None,
        ),
      ],
      bindings=[
        dwe_binding(Property(record~, property="no"), dwe_sequence("the_seq")),
      ],
    )
  }
  for record in ["V", "Lx"] {
    cases.refused("on the view \{record}", on(record), [
      "the_binding", "'the_seq'", record,
    ])
  }
  for record in ["P", "Q", "Pure", "L"] {
    cases.compiles("on \{record}", on(record))
  }
  // A merged entity one of whose inputs is a view, at any depth.
  for top in ["Mixed", "Above"] {
    cases.refused(
      "on \{top}",
      dwe_module(
        [
          numbered("P"),
          numbered("Q"),
          numbered("R"),
          dwe_view("V", "P", [no]),
          merged("Mixed", ["V", "Q"]),
          merged("Above", ["Mixed", "R"]),
        ],
        bindings=[
          dwe_binding(
            Property(record=top, property="no"),
            dwe_sequence("the_seq"),
          ),
        ],
      ),
      ["the_binding", "'the_seq'", top],
    )
  }
  cases.done()
}

///|
test "a computation follows records or events, not both" {
  let cases = DweCases::new()
  let custom = fn(data : Bool, events : Bool) {
    dwe_module([dwe_a(), dwe_b()], bindings=[
      dwe_binding(
        Property(record="A", property="n"),
        Custom(
          @core.CustomComputationSpec::new(
            name="mine",
            data_deps=if data {
              [
                @core.DataDepSpec::new(
                  "rows",
                  RecordDep(
                    record_name="B",
                    attribute_query=["x"],
                    match_exp=None,
                  ),
                ),
              ]
            } else {
              []
            },
            event_deps=if events {
              [@core.EventDepSpec::new("made", "B")]
            } else {
              []
            },
          ),
        ),
      ),
    ])
  }
  cases.refused("both", custom(true, true), [
    "the_binding", "'mine'", "data_deps", "event_deps",
  ])
  cases.compiles("records", custom(true, false))
  cases.compiles("events", custom(false, true))
  cases.done()
}

///|
/// A dictionary with a default, computed by `spec`.
fn dwe_default(
  scalar_type : @core.ScalarType,
  default_value : @core.DefaultValueSpec,
  spec : @core.ComputationSpec?,
  collection~ : Bool = false,
) -> @core.SchemaModule {
  dwe_module(
    [dwe_a(), dwe_b()],
    dictionaries=[
      @core.RealDictionary::new(
        "the_dict",
        scalar_type,
        collection~,
        default_value=Some(default_value),
      ),
    ],
    bindings=match spec {
      Some(spec) => [dwe_binding(Global("the_dict"), spec)]
      None => []
    },
  )
}

///|
test "the default of a dictionary is one something reads, and a value of its type" {
  let cases = DweCases::new()
  let zero = @core.DefaultValueSpec::literal(Json::number(0.0))
  let max = @core.ComputationSpec::Max(
    @core.MaxSpec::new(record_name="B", value_field="n"),
  )
  let named = ["the_dict", "default"]
  cases.compiles("nothing computes it", dwe_default(Int, zero, None))
  cases.compiles("a maximum of no rows", dwe_default(Int, zero, Some(max)))
  cases.refused("a count", dwe_default(Int, zero, Some(dwe_count())), named)
  for spec in [None, Some(max)] {
    cases.refused("a time", dwe_default(Timestamp, NowMs, spec), named)
  }
  let price = @core.ScalarType::Decimal(precision=5, scale=2)
  let fitting : Array[(@core.ScalarType, Json)] = [
    (String, "a"),
    (Id, "rec_1"),
    (Int, 7),
    (Timestamp, 7),
    (Float, 1.5),
    (Boolean, false),
    (Json, "a"),
    (Json, []),
    (price, "999.99"),
    (price, "1.500"),
    (price, 1.5),
  ]
  let unfitting : Array[(@core.ScalarType, Json)] = [
    (String, true),
    (String, 7),
    (String, {}),
    (Id, true),
    (Id, 7),
    (Int, "7"),
    (Int, 1.5),
    (Timestamp, 1.5),
    (Int, true),
    (Int, []),
    (Timestamp, "2026-01-01"),
    (Float, "1.5"),
    (Boolean, 0),
    (Boolean, "true"),
    (price, "abc"),
    (price, true),
    // It would be cut to 1.50, and 1000 is out of its range.
    (price, "1.505"),
    (price, 1.505),
    (price, "1000"),
    (Bytes, "AA=="),
  ]
  for one in fitting {
    let label = "\{one.0.as_str()} \{one.1.stringify()}"
    let literal = @core.DefaultValueSpec::literal
    cases.compiles(label, dwe_default(one.0, literal(one.1), None))
    cases.compiles(
      "\{label} in a list",
      dwe_default(one.0, literal([one.1]), None, collection=true),
    )
    cases.refused(
      "\{label} for a list",
      dwe_default(one.0, literal({ "a": one.1 }), None, collection=true),
      named,
    )
  }
  for one in unfitting {
    let label = "\{one.0.as_str()} \{one.1.stringify()}"
    let literal = @core.DefaultValueSpec::literal
    cases.refused(label, dwe_default(one.0, literal(one.1), None), named)
    cases.refused(
      "\{label}, computed",
      dwe_default(one.0, literal(one.1), Some(max)),
      named,
    )
    cases.refused(
      "\{label} in a list",
      dwe_default(one.0, literal([one.1]), None, collection=true),
      named,
    )
  }
  let types : Array[@core.ScalarType] = [
    String,
    Id,
    Int,
    Timestamp,
    Float,
    Boolean,
    Json,
    Bytes,
    price,
  ]
  for scalar_type in types {
    cases.refused(
      "\{scalar_type.as_str()} null",
      dwe_default(scalar_type, @core.DefaultValueSpec::literal(null), None),
      named,
    )
  }
  cases.done()
}
