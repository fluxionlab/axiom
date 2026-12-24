// A number of a declaration that may be another one than its author wrote, or that a column of
// integers holds no value of, does not compile: wherever a column gets it or is compared with it.

///|
/// One entity `Row` with `properties`, and what `more` puts next to it.
fn dnt_answer(
  properties : Array[@core.Property],
  where_~ : @core.BoolExp? = None,
  entities~ : Array[@core.Entity] = [],
  interactions~ : Array[@core.Interaction] = [],
  policies~ : Array[@core.PolicyBinding] = [],
  timers~ : Array[@core.ScheduledTriggerSpec] = [],
  processes~ : Array[@core.ExternalProcessSpec] = [],
) -> String {
  let module_ = @core.SchemaModule::new(
    "dnt",
    entities=[
      @core.Entity::new(
        "Row",
        properties~,
        constraints=if where_ is Some(_) {
          [@core.UniqueConstraint::new("one", ["k"], where_clause=where_)]
        } else {
          []
        },
      ),
      ..entities,
    ],
    interactions~,
    policy_bindings=policies,
    scheduled_triggers=timers,
    external_processes=processes,
  )
  try {
    let _ = @core.Schema::compile([module_])
    "compiles"
  } catch {
    error => Debug::to_repr(error).to_string()
  }
}

///|
fn dnt_columns() -> Array[@core.Property] {
  [
    @core.Property::string("k"),
    @core.Property::int("n"),
    @core.Property::int("fence"),
    @core.Property::timestamp("due"),
    @core.Property::decimal("d", precision=18, scale=2),
    @core.Property::float("f"),
    @core.Property::json("j"),
  ]
}

///|
/// 2^53 + 1 as a literal of the source text: the `Json` holds 2^53, and no text.
let dnt_lost : Json = 9007199254740993

///|
let dnt_kept : Json = Json::number(9007199254740992.0, repr="9007199254740993")

///|
/// Whether it does not compile for a number whose text is missing.
fn dnt_is_lost(answer : String) -> Bool {
  answer.contains("9007199254740992 may be another number")
}

///|
test "a default that may be another number than the one written does not compile" {
  let with_default = (
    column : (@core.DefaultValueSpec?) -> @core.Property,
    json : Json,
  ) => dnt_answer([column(Some(@core.DefaultValueSpec::literal(json)))])
  let int = d => @core.Property::int("c", default_value=d)
  let time = d => @core.Property::timestamp("c", default_value=d)
  let decimal = d => @core.Property::decimal("c", default_value=d)
  let text = d => @core.Property::string("c", default_value=d)
  for column in [int, time, decimal, text] {
    assert_true(dnt_is_lost(with_default(column, dnt_lost)))
    assert_eq(with_default(column, dnt_kept), "compiles")
    assert_eq(with_default(column, 9007199254740991), "compiles")
  }
  let float = d => @core.Property::float("c", default_value=d)
  let json = d => @core.Property::json("c", default_value=d)
  assert_eq(with_default(float, Json::number(1.0e18)), "compiles")
  // A number in JSON may be an integer, wherever it is.
  for around in [(n : Json) => n, n => [1, n], n => { "a": { "b": [n] } }] {
    assert_true(dnt_is_lost(with_default(json, around(dnt_lost))))
    assert_eq(with_default(json, around(dnt_kept)), "compiles")
    assert_eq(with_default(json, around(1.5)), "compiles")
  }
  // No integer, or none of 64 bits
  for column in [int, time] {
    for text in ["1.5", "9223372036854775808", "1e19", "9007199254740992.5"] {
      let answer = with_default(
        column,
        @json.parse(text, preserve_number_repr=true),
      )
      assert_true(answer.contains("is no integer of 64 bits"))
    }
    for text in ["-9223372036854775808", "1e18", "7.0", "10e-1"] {
      assert_eq(
        with_default(column, @json.parse(text, preserve_number_repr=true)),
        "compiles",
      )
    }
  }
  assert_eq(with_default(decimal, 1.5), "compiles")
  // Whatever its text is, no column holds it: that is all there is to say.
  for column in [int, time] {
    for n in [1.0e20, -1.0e20, 9223372036854777856.0] {
      let answer = with_default(column, Json::number(n))
      assert_true(answer.contains("is no integer of 64 bits"))
      assert_false(answer.contains("needs its text"))
    }
    // The largest integer of 64 bits is read as this one, which is none.
    let answer = with_default(column, Json::number(9223372036854775808.0))
    assert_true(answer.contains("is no integer of 64 bits"))
    assert_true(answer.contains("needs its text"))
  }
}

///|
/// Its codec is given an `Int64` or a `Double`, whatever the column is.
test "a default of a custom type is one that its codec can be given" {
  let answer = (text : String) => {
    dnt_answer([
      @core.Property::custom(
        "c",
        @core.CustomPropertyTypeDesc::new(
          "amount",
          sqlite_type="REAL",
          postgres_type="NUMERIC(40, 20)",
        ),
        default_value=Some(
          @core.DefaultValueSpec::literal(
            @json.parse(text, preserve_number_repr=true),
          ),
        ),
      ),
    ])
  }
  for text in ["0.1", "1.50", "1e30", "9223372036854775807", "-7"] {
    assert_eq((text, answer(text)), (text, "compiles"))
  }
  for text in ["0.12345678901234567890", "9223372036854775809", "1e400"] {
    assert_true(answer(text).contains("write it as a string"))
  }
}

///|
/// The columns that an entity gets by being merged have defaults too.
test "a default of a common column is looked at" {
  let answer = (json : Json) => {
    dnt_answer(dnt_columns(), entities=[
      @core.Entity::merged("Whole", input_entities=["Row"], common_properties=[
        @core.Property::int(
          "c",
          nullable=true,
          default_value=Some(@core.DefaultValueSpec::literal(json)),
        ),
      ]),
    ])
  }
  assert_true(dnt_is_lost(answer(dnt_lost)))
  assert_eq(answer(dnt_kept), "compiles")
}

///|
/// The places where a condition on `Row` is declared.
fn dnt_places() -> Array[(String, (@core.BoolExp) -> String)] {
  let interaction = (
    data : @core.Data?,
    lock : @core.AdmissionSnapshot?,
    conditions : @core.Conditions?,
  ) => {
    @core.Interaction::public(
      name="Ask",
      action=@core.Action::new("ask"),
      data~,
      admission_snapshot=lock,
      conditions~,
    )
  }
  let locks = (exp : @core.BoolExp) => {
    Some(
      @core.AdmissionSnapshot::new([
        MatchLock(record_name="Row", match_exp=exp, attribute_query=["n"]),
      ]),
    )
  }
  let locked_condition = (exp : @core.BoolExp) => {
    @core.Conditions::single(
      @core.Condition::new(
        "c",
        handler_name=Some("c"),
        admission_snapshot=locks(exp),
      ),
    )
  }
  [
    ("unique", exp => dnt_answer(dnt_columns(), where_=Some(exp))),
    (
      "view",
      exp => {
        dnt_answer(dnt_columns(), entities=[
          @core.Entity::filtered("Some", base_entity="Row", match_exp=exp),
        ])
      },
    ),
    (
      "policy",
      exp => {
        dnt_answer(dnt_columns(), interactions=[
          @core.Interaction::public(
            name="Ask",
            action=@core.Action::new("ask", kind=Get),
            data=Some(
              @core.Data::new(
                "Row",
                policy=Some(@core.DataPolicy::new(match_exp=Some(exp))),
              ),
            ),
          ),
        ])
      },
    ),
    (
      "lock",
      exp => {
        dnt_answer(dnt_columns(), interactions=[
          interaction(None, locks(exp), None),
        ])
      },
    ),
    (
      "lock of a condition",
      exp => {
        dnt_answer(dnt_columns(), interactions=[
          interaction(None, None, Some(locked_condition(exp))),
        ])
      },
    ),
    (
      "lock of a policy",
      exp => {
        dnt_answer(
          dnt_columns(),
          interactions=[interaction(None, None, None)],
          policies=[
            @core.PolicyBinding::new(
              interaction_name="Ask",
              conditions=locked_condition(exp),
            ),
          ],
        )
      },
    ),
    (
      "timer",
      exp => {
        dnt_answer(
          dnt_columns(),
          interactions=[
            @core.Interaction::internal(
              name="Ring",
              action=@core.Action::new("ring"),
            ),
          ],
          timers=[
            @core.ScheduledTriggerSpec::new(
              name="t",
              host_entity="Row",
              due_at_property="due",
              match_exp=Some(exp),
              target_interaction=Some("Ring"),
            ),
          ],
        )
      },
    ),
    (
      "process",
      exp => {
        dnt_answer(dnt_columns(), processes=[
          @core.ExternalProcessSpec::new(
            name="p",
            host_entity="Row",
            attempt_fence_property="fence",
            outbox_topic="p",
            trigger_match=Some(exp),
          ),
        ])
      },
    ),
  ]
}

///|
test "a condition with a number that may be another one does not compile" {
  let ops : Array[(Json) -> @core.MatchOp] = [
    j => @core.MatchOp::eq(j),
    j => @core.MatchOp::ne(j),
    j => @core.MatchOp::gt(j),
    j => @core.MatchOp::gte(j),
    j => @core.MatchOp::lt(j),
    j => @core.MatchOp::lte(j),
    j => @core.MatchOp::in_([7, j]),
    j => @core.MatchOp::not_in([7, j]),
  ]
  for place in dnt_places() {
    for op in ops {
      let ask = (column : String, json : Json) => {
        let on = @core.BoolExp::atom(column, op(json))
        (place.1)(
          @core.BoolExp::and_(
            @core.BoolExp::atom("k", IsNotNull),
            @core.BoolExp::not_(@core.BoolExp::or_(on, on)),
          ),
        )
      }
      for column in ["n", "due", "d"] {
        assert_true(dnt_is_lost(ask(column, dnt_lost)))
        assert_eq((place.0, ask(column, dnt_kept)), (place.0, "compiles"))
      }
      assert_true(ask("n", 1.5).contains("is no integer of 64 bits"))
      assert_eq(
        (place.0, ask("f", Json::number(1.0e18))),
        (place.0, "compiles"),
      )
      assert_eq((place.0, ask("d", 1.5)), (place.0, "compiles"))
    }
  }
}

///|
test "the root of a hierarchy is the row that is written" {
  for place in dnt_places() {
    if place.0 is ("view" | "policy" | "lock") {
      let ask = (root : Json) => {
        (place.1)(@core.BoolExp::hierarchy_match(parent_key="k", root_id=root))
      }
      assert_true(dnt_is_lost(ask(dnt_lost)))
      assert_eq((place.0, ask(dnt_kept)), (place.0, "compiles"))
    }
  }
}

///|
test "a condition of a payload keeps the numbers it writes" {
  let answer = (key : String, json : Json) => {
    dnt_answer(dnt_columns(), interactions=[
      @core.Interaction::public(
        name="Ask",
        action=@core.Action::new("ask"),
        payload=Some(
          @core.Payload::new([
            @core.PayloadItem::new("n", Scalar(Int)),
            @core.PayloadItem::new("f", Scalar(Float)),
            @core.PayloadItem::new("doc", Scalar(Json)),
          ]),
        ),
        conditions=Some(
          @core.Conditions::single(
            @core.Condition::new(
              "c",
              predicate=Some(@core.BoolExp::atom(key, @core.MatchOp::gt(json))),
            ),
          ),
        ),
      ),
    ])
  }
  for key in ["n", "payload.n", "doc", "doc.n", "payload.doc.n"] {
    assert_true(dnt_is_lost(answer(key, dnt_lost)))
    assert_eq(answer(key, dnt_kept), "compiles")
    assert_eq(answer(key, 1.5), "compiles")
  }
  assert_eq(answer("f", dnt_lost), "compiles")
}

///|
test "a decimal is told from another by all its digits" {
  let ask = (text : String) => {
    let json = @json.parse(text, preserve_number_repr=true)
    dnt_answer(dnt_columns(), entities=[
      @core.Entity::filtered(
        "Some",
        base_entity="Row",
        match_exp=@core.BoolExp::atom("d", @core.MatchOp::eq(json)),
      ),
    ])
  }
  assert_eq(ask("1234567890123456.78"), "compiles")
  assert_eq(ask("1.23e2"), "compiles")
  assert_true(ask("1234567890123456.785").contains("not a Decimal"))
}

///|
fn dnt_row(
  more : Array[@core.Property],
  constraints : Array[@core.UniqueConstraint],
  indexes : Array[@core.IndexSpec],
) -> @core.Entity {
  @core.Entity::new(
    "Row",
    properties=[
      @core.Property::string("state"),
      ..dnt_columns(),
      @core.Property::int("m", nullable=true),
      ..more,
    ],
    constraints~,
    indexes~,
  )
}

///|
fn dnt_other() -> @core.Entity {
  @core.Entity::new("Other", properties=[
    @core.Property::int("n", nullable=true),
    @core.Property::string("row_id", nullable=true),
  ])
}

///|
fn dnt_link(
  properties : Array[@core.Property],
  constraints : Array[@core.UniqueConstraint],
  indexes : Array[@core.IndexSpec],
) -> @core.Relation {
  @core.Relation::new(
    name=Some("Link"),
    source="Row",
    source_property="others",
    target="Other",
    target_property="rows",
    cardinality=ManyToMany,
    properties=[@core.Property::int("n", nullable=true), ..properties],
    constraints~,
    indexes~,
  )
}

///|
fn dnt_module(
  entities~ : Array[@core.Entity] = [dnt_row([], [], []), dnt_other()],
  relations~ : Array[@core.Relation] = [dnt_link([], [], [])],
  dictionaries~ : Array[@core.RealDictionary] = [],
  interactions~ : Array[@core.Interaction] = [],
  bindings~ : Array[@core.ComputationBinding] = [],
  policies~ : Array[@core.PolicyBinding] = [],
  outboxes~ : Array[@core.OutboxSpec] = [],
  timers~ : Array[@core.ScheduledTriggerSpec] = [],
  processes~ : Array[@core.ExternalProcessSpec] = [],
) -> @core.SchemaModule {
  @core.SchemaModule::new(
    "dnt",
    entities~,
    relations~,
    dictionaries~,
    interactions~,
    computation_bindings=bindings,
    policy_bindings=policies,
    outboxes~,
    scheduled_triggers=timers,
    external_processes=processes,
  )
}

///|
fn dnt_process(
  trigger_match~ : @core.BoolExp? = None,
  settle_host_match~ : @core.BoolExp? = None,
  on_started~ : Array[@core.FieldPatchSpec] = [],
  on_completed~ : Array[@core.FieldPatchSpec] = [],
  on_failed~ : Array[@core.FieldPatchSpec] = [],
  on_cancelled~ : Array[@core.FieldPatchSpec] = [],
  on_expired~ : Array[@core.FieldPatchSpec] = [],
) -> @core.ExternalProcessSpec {
  @core.ExternalProcessSpec::new(
    name="p",
    host_entity="Row",
    attempt_fence_property="fence",
    outbox_topic="p",
    timeout_ms=Some(1000L),
    trigger_match~,
    settle_host_match~,
    on_started~,
    on_completed~,
    on_failed~,
    on_cancelled~,
    on_expired~,
  )
}

///|
fn dnt_states() -> Array[@core.StateNodeSpec] {
  [@core.StateNodeSpec::new("on"), @core.StateNodeSpec::new("off")]
}

///|
fn dnt_machine(
  rules~ : Array[(@core.BoolExp, String)] = [],
  trigger_match~ : @core.BoolExp? = None,
  host_match~ : @core.BoolExp? = None,
  patch_fields~ : Array[@core.FieldPatchSpec] = [],
) -> Array[@core.ComputationBinding] {
  [
    @core.ComputationBinding::new(
      target=Properties(record="Row", properties=["state", "m"]),
      spec=RecordStateMachine(
        @core.RecordStateMachineSpec::new(
          state_property="state",
          states=dnt_states(),
          initial_state="on",
          initial_state_rules=rules,
          owned_properties=["m"],
          transfers=[
            @core.RecordStateTransferSpec::new(
              current="on",
              next="off",
              trigger_record="Other",
              target_id_path="row_id",
              trigger_match~,
              host_match~,
              patch_fields~,
            ),
          ],
        ),
      ),
    ),
  ]
}

///|
/// Every place of a schema that can write a number of `Json` for a column: a module that writes
/// `json` there, and is otherwise one that compiles.
fn dnt_everywhere(json : Json) -> Array[(String, @core.SchemaModule)] {
  let out : Array[(String, @core.SchemaModule)] = []
  let asked = @core.BoolExp::atom("n", @core.MatchOp::eq(json))
  let exp = Some(asked)
  let default = Some(@core.DefaultValueSpec::literal(json))
  let row = dnt_row
  let link = dnt_link
  let plain = row([], [], [])
  let other = dnt_other()
  let plain_link = link([], [], [])
  let unique = @core.UniqueConstraint::new("one", ["n"], where_clause=exp)
  let index = @core.IndexSpec::new("some", ["n"], where_clause=exp)
  let given = Some(
    @core.Property::int("c", nullable=true, default_value=default),
  )
  let add = (name : String, module_ : @core.SchemaModule) => {
    out.push((name, module_))
  }
  // Defaults
  let given = given.unwrap()
  add(
    "default of an entity",
    dnt_module(entities=[row([given], [], []), other]),
  )
  add("default of a relation", dnt_module(relations=[link([given], [], [])]))
  add(
    "default of a custom type",
    dnt_module(entities=[
      row(
        [
          @core.Property::custom(
            "c",
            @core.CustomPropertyTypeDesc::new(
              "counter",
              sqlite_type="INTEGER",
              postgres_type="BIGINT",
            ),
            default_value=default,
          ),
        ],
        [],
        [],
      ),
      other,
    ]),
  )
  add(
    "default of a merged entity",
    dnt_module(entities=[
      plain,
      other,
      @core.Entity::merged("Whole", input_entities=["Row"], common_properties=[
        given,
      ]),
    ]),
  )
  add(
    "default of a merged relation",
    dnt_module(relations=[
      plain_link,
      @core.Relation::merged(
        name="Links",
        input_relations=["Link"],
        source="Row",
        source_property="all_others",
        target="Other",
        target_property="all_rows",
        cardinality=ManyToMany,
        common_properties=[given],
      ),
    ]),
  )
  add(
    "default of a dictionary",
    dnt_module(
      dictionaries=[
        @core.RealDictionary::new("total", Int, default_value=default),
      ],
      // It reads the default when there is no row; one that nothing reads is refused.
      bindings=[
        @core.ComputationBinding::new(
          target=Global("total"),
          spec=Max(@core.MaxSpec::new(record_name="Row", value_field="n")),
        ),
      ],
    ),
  )
  add(
    "default of a lookup",
    dnt_module(
      entities=[
        plain,
        @core.Entity::new("Other", properties=[
          @core.Property::string("row_id", nullable=true),
          @core.Property::int("n", nullable=true),
        ]),
      ],
      bindings=[
        @core.ComputationBinding::new(
          target=Properties(record="Other", properties=["n"]),
          spec=Lookup(
            @core.LookupSpec::new(
              pointer_property="row_id",
              target_entity="Row",
              projections=[
                @core.LookupProjectionField::new(
                  host_property="n",
                  target_property="n",
                  default_value=Some(json),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  )
  // Conditions on the rows of a table
  add(
    "unique constraint of an entity",
    dnt_module(entities=[row([], [unique], []), other]),
  )
  add("index of an entity", dnt_module(entities=[row([], [], [index]), other]))
  add(
    "unique constraint of a relation",
    dnt_module(relations=[link([], [unique], [])]),
  )
  add("index of a relation", dnt_module(relations=[link([], [], [index])]))
  add(
    "filtered entity",
    dnt_module(entities=[
      plain,
      other,
      @core.Entity::filtered("Some", base_entity="Row", match_exp=asked),
    ]),
  )
  add(
    "filtered relation",
    dnt_module(relations=[
      plain_link,
      @core.Relation::filtered(
        name="SomeLink",
        base_relation="Link",
        source="Row",
        source_property="some_others",
        target="Other",
        target_property="some_rows",
        cardinality=ManyToMany,
        match_exp=asked,
      ),
    ]),
  )
  // Interactions
  let lock = Some(
    @core.AdmissionSnapshot::new([
      MatchLock(record_name="Row", match_exp=asked, attribute_query=["n"]),
    ]),
  )
  let payload = Some(
    @core.Payload::new([@core.PayloadItem::new("n", Scalar(Int))]),
  )
  let asks = @core.Conditions::and_(
    @core.Conditions::single(@core.Condition::new("a", handler_name=Some("a"))),
    @core.Conditions::not_(
      @core.Conditions::single(@core.Condition::new("b", predicate=exp)),
    ),
  )
  let locks = @core.Conditions::single(
    @core.Condition::new("c", handler_name=Some("c"), admission_snapshot=lock),
  )
  let ask = (
    conditions : @core.Conditions?,
    admission_snapshot : @core.AdmissionSnapshot?,
  ) => {
    @core.Interaction::public(
      name="Ask",
      action=@core.Action::new("ask"),
      payload~,
      conditions~,
      admission_snapshot~,
    )
  }
  let bind = (conditions : @core.Conditions) => {
    @core.PolicyBinding::new(interaction_name="Ask", conditions~)
  }
  add(
    "policy of a read",
    dnt_module(interactions=[
      @core.Interaction::public(
        name="Ask",
        action=@core.Action::new("ask", kind=Get),
        data=Some(
          @core.Data::new(
            "Row",
            policy=Some(@core.DataPolicy::new(match_exp=exp)),
          ),
        ),
      ),
    ]),
  )
  add("lock", dnt_module(interactions=[ask(None, lock)]))
  add("condition", dnt_module(interactions=[ask(Some(asks), None)]))
  add("lock of a condition", dnt_module(interactions=[ask(Some(locks), None)]))
  add(
    "condition of a policy",
    dnt_module(interactions=[ask(None, None)], policies=[bind(asks)]),
  )
  add(
    "lock of a policy",
    dnt_module(interactions=[ask(None, None)], policies=[bind(locks)]),
  )
  // Ports
  add(
    "outbox",
    dnt_module(outboxes=[
      @core.OutboxSpec::new(
        name="o",
        topic="o",
        source_record="Row",
        match_exp=exp,
      ),
    ]),
  )
  let ring = @core.Interaction::internal(
    name="Ring",
    action=@core.Action::new("ring"),
  )
  let timer = (
    match_exp : @core.BoolExp?,
    on_due_patches : Array[@core.FieldPatchSpec],
  ) => {
    @core.ScheduledTriggerSpec::new(
      name="t",
      host_entity="Row",
      due_at_property="due",
      match_exp~,
      target_interaction=Some("Ring"),
      on_due_patches~,
    )
  }
  add("timer", dnt_module(interactions=[ring], timers=[timer(exp, [])]))
  let literal = @core.FieldPatchExpr::literal(json)
  let never = @core.ScalarExpr::BoolLit(false)
  let patches : Array[(String, @core.FieldPatchSpec)] = [
    ("value", @core.FieldPatchSpec::new(property="m", expr=literal)),
    (
      "sum",
      @core.FieldPatchSpec::new(
        property="m",
        expr=AddInt(field="m", delta_expr=literal),
      ),
    ),
    (
      "difference",
      @core.FieldPatchSpec::new(
        property="m",
        expr=SubInt(field="m", delta_expr=literal),
      ),
    ),
    (
      "sum of decimals",
      @core.FieldPatchSpec::new(
        property="d",
        expr=AddDecimal(field="d", delta_expr=literal),
      ),
    ),
    (
      "difference of decimals",
      @core.FieldPatchSpec::new(
        property="d",
        expr=SubDecimal(field="d", delta_expr=literal),
      ),
    ),
    (
      "first of two",
      @core.FieldPatchSpec::new(
        property="m",
        expr=If(cond=never, then_expr=literal, else_expr=Null),
      ),
    ),
    (
      "second of two",
      @core.FieldPatchSpec::new(
        property="m",
        expr=If(cond=never, then_expr=Null, else_expr=literal),
      ),
    ),
  ]
  for patch in patches {
    add(
      "patch of a timer: \{patch.0}",
      dnt_module(interactions=[ring], timers=[timer(None, [patch.1])]),
    )
  }
  let patch = [patches[0].1]
  add(
    "process: trigger_match",
    dnt_module(processes=[dnt_process(trigger_match=exp)]),
  )
  add(
    "process: settle_host_match",
    dnt_module(processes=[dnt_process(settle_host_match=exp)]),
  )
  add(
    "process: on_started",
    dnt_module(processes=[dnt_process(on_started=patch)]),
  )
  add(
    "process: on_completed",
    dnt_module(processes=[dnt_process(on_completed=patch)]),
  )
  add(
    "process: on_failed",
    dnt_module(processes=[dnt_process(on_failed=patch)]),
  )
  add(
    "process: on_cancelled",
    dnt_module(processes=[dnt_process(on_cancelled=patch)]),
  )
  add(
    "process: on_expired",
    dnt_module(processes=[dnt_process(on_expired=patch)]),
  )
  // Computations
  let deps = [
    @core.DataDepSpec::new(
      "rows",
      RecordDep(record_name="Row", attribute_query=["n"], match_exp=exp),
    ),
  ]
  let inside = Some(@core.BoolExp::atom("j.n", @core.MatchOp::eq(json)))
  let totals : Array[(String, @core.ComputationSpec)] = [
    (
      "Count, by JSON of the row",
      Count(@core.CountSpec::new(record_name="Row", match_exp=inside)),
    ),
    ("Count", Count(@core.CountSpec::new(record_name="Row", match_exp=exp))),
    (
      "Summation",
      Summation(
        @core.SummationSpec::new(
          record_name="Row",
          value_field="n",
          match_exp=exp,
        ),
      ),
    ),
    (
      "WeightedSummation",
      WeightedSummation(
        @core.WeightedSummationSpec::new(
          record_name="Row",
          weight_field="n",
          value_field="n",
          match_exp=exp,
        ),
      ),
    ),
    (
      "Average",
      Average(
        @core.AverageSpec::new(
          record_name="Row",
          value_field="n",
          match_exp=exp,
        ),
      ),
    ),
    ("Every", Every(@core.EverySpec::new(record_name="Row", match_exp=exp))),
    ("Any", Any(@core.AnySpec::new(record_name="Row", match_exp=exp))),
    (
      "Min",
      Min(@core.MinSpec::new(record_name="Row", value_field="n", match_exp=exp)),
    ),
    (
      "Max",
      Max(@core.MaxSpec::new(record_name="Row", value_field="n", match_exp=exp)),
    ),
    (
      "LatestBy",
      LatestBy(
        @core.LatestBySpec::new(
          record_name="Row",
          order_field="due",
          value_field="n",
          match_exp=exp,
        ),
      ),
    ),
    (
      "RealTime",
      RealTime(@core.RealTimeSpec::new(callback_name="f", data_deps=deps)),
    ),
    (
      "RealDictionary",
      RealDictionary(
        @core.DictionaryComputationSpec::new(
          dictionary_name="total",
          callback_name="f",
          data_deps=deps,
        ),
      ),
    ),
    (
      "Custom",
      Custom(@core.CustomComputationSpec::new(name="f", data_deps=deps)),
    ),
  ]
  for total in totals {
    let scalar : @core.ScalarType = match total.0 {
      "Every" | "Any" => Boolean
      "Count" | "Min" | "Max" | "LatestBy" => Int
      _ => Float
    }
    add(
      "computation: \{total.0}",
      dnt_module(dictionaries=[
        @core.RealDictionary::new("total", scalar, computation=Some(total.1)),
      ]),
    )
  }
  let sequence = (
    match_exp : @core.BoolExp?,
    initialize_from : @core.ScopedSequenceInitializer?,
  ) => {
    [
      @core.ComputationBinding::new(
        target=Property(record="Row", property="m"),
        spec=ScopedSequence(
          @core.ScopedSequenceSpec::new(
            name="s",
            scope=[ScalarScope(name="k", scalar_type=String, path="k")],
            match_exp~,
            initialize_from~,
          ),
        ),
      ),
    ]
  }
  add("computation: ScopedSequence", dnt_module(bindings=sequence(exp, None)))
  add(
    "computation: where a ScopedSequence begins",
    dnt_module(
      bindings=sequence(
        None,
        Some(
          @core.ScopedSequenceInitializer::new(
            record_name="Row",
            value_path="n",
            scope_paths=[("k", "k")],
            match_exp=exp,
          ),
        ),
      ),
    ),
  )
  let projection = (
    match_exp : @core.BoolExp?,
    data_deps : Array[@core.DataDepSpec],
  ) => {
    [
      @core.ComputationBinding::new(
        target=Entity("Other"),
        spec=KeyedProjection(
          @core.KeyedProjectionSpec::single_source(
            record_name="Row",
            key_properties=["row_id"],
            callback_name="f",
            match_exp~,
            data_deps~,
          ),
        ),
      ),
    ]
  }
  add(
    "computation: source of a KeyedProjection",
    dnt_module(relations=[], bindings=projection(exp, [])),
  )
  add(
    "computation: KeyedProjection",
    dnt_module(relations=[], bindings=projection(None, deps)),
  )
  add(
    "computation: StateMachine",
    dnt_module(bindings=[
      @core.ComputationBinding::new(
        target=Property(record="Row", property="state"),
        spec=StateMachine(
          @core.StateMachineSpec::new(states=dnt_states(), initial_state="on", transfers=[
            @core.StateTransferSpec::new(
              current="on",
              next="off",
              trigger_record="Other",
              target_id_path="row_id",
              trigger_match=exp,
            ),
          ]),
        ),
      ),
    ]),
  )
  add(
    "computation: initial_state_rules",
    dnt_module(bindings=dnt_machine(rules=[(asked, "off")])),
  )
  add(
    "computation: trigger_match",
    dnt_module(bindings=dnt_machine(trigger_match=exp)),
  )
  add(
    "computation: host_match",
    dnt_module(bindings=dnt_machine(host_match=exp)),
  )
  add(
    "computation: patch_fields",
    dnt_module(bindings=dnt_machine(patch_fields=patch)),
  )
  out
}

///|
test "no place of a schema takes a number that may be another one than was written" {
  let answer = (module_ : @core.SchemaModule) => {
    try {
      let _ = @core.Schema::compile([module_])
      "compiles"
    } catch {
      error => Debug::to_repr(error).to_string()
    }
  }
  let wrong : Array[String] = []
  for place in dnt_everywhere(dnt_lost) {
    let answer = answer(place.1)
    if !dnt_is_lost(answer) {
      wrong.push("\{place.0}: \{answer}")
    }
  }
  for json in [dnt_kept, 7] {
    for place in dnt_everywhere(json) {
      let answer = answer(place.1)
      if answer != "compiles" {
        wrong.push("\{place.0}, a number that is known: \{answer}")
      }
    }
  }
  assert_eq(wrong, [])
}
