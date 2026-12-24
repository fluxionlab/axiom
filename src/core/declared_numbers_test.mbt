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
  for column in [float, json] {
    assert_eq(with_default(column, Json::number(1.0e18)), "compiles")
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
  for key in ["n", "payload.n"] {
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
