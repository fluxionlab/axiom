// Two external processes that start from the same state of one row: a result of the one that moves
// the state makes the other count as over before its handler is called. `Schema::compile` refuses
// them where the declarations show it (docs/escaped-defects).

///|
fn pot_columns() -> Array[@core.Property] {
  [
    @core.Property::string("st", nullable=true),
    @core.Property::string("other_st", nullable=true),
    @core.Property::string("kind", nullable=true),
    @core.Property::int("n", nullable=true),
    @core.Property::boolean("ok", nullable=true),
    @core.Property::new(
      "price",
      Scalar(Decimal(precision=10, scale=2)),
      nullable=true,
    ),
    @core.Property::string("note", nullable=true),
    @core.Property::int("f1", nullable=true),
    @core.Property::int("f2", nullable=true),
    @core.Property::int("f3", nullable=true),
  ]
}

///|
fn pot_set(value : Json, column~ : String = "st") -> @core.FieldPatchSpec {
  @core.FieldPatchSpec::new(property=column, expr=Literal(pot_json(value)))
}

///|
fn pot_is(column : String, op : @core.MatchOp) -> @core.BoolExp {
  @core.BoolExp::atom(column, op)
}

///|
fn pot_kind(values : Array[String]) -> @core.BoolExp {
  pot_is(
    "kind",
    In(ReadOnlyArray::from_array(values.map(it => pot_json(Json::string(it))))),
  )
}

///|
fn pot_json(value : Json) -> @core.JsonLiteral {
  @core.JsonLiteral::new(value)
}

///|
/// Two processes on the rows of `Job`: `OpenJob` and `ClosedJob` are views of it by `kind`, `ManyJob`
/// is one by `n`, and `Work` merges it with `Task`.
fn pot_two(
  first : @core.ExternalProcessSpec,
  second : @core.ExternalProcessSpec,
  checks~ : Array[@core.ScalarExpr] = [],
  required~ : Array[String] = [],
  many~ : @core.BoolExp = pot_is("n", Gt(pot_json(Json::number(9)))),
  third? : @core.ExternalProcessSpec,
  computed~ : Array[(String, @core.ComputationSpec)] = [],
  triggers~ : Array[@core.ScheduledTriggerSpec] = [],
) -> @core.SchemaModule {
  let view = fn(name : String, match_exp : @core.BoolExp) {
    @core.Entity::new(
      name,
      properties=pot_columns(),
      filtered=Some(
        @core.FilteredEntitySpec::new(base_entity="Job", match_exp~),
      ),
    )
  }
  let first = { ..first, name: "first", attempt_fence_property: "f1", }
  let second = { ..second, name: "second", attempt_fence_property: "f2", }
  let processes = [first, second]
  if third is Some(third) {
    processes.push({ ..third, name: "third", attempt_fence_property: "f3", })
  }
  @core.SchemaModule::new(
    "pot",
    entities=[
      @core.Entity::new(
        "Job",
        properties=pot_columns(),
        check_constraints=checks.mapi((i, expr) => {
          @core.CheckConstraint::new("check_\{i}", expr)
        }),
        non_null_constraints=required.map(column => {
          @core.NonNullConstraint::new("\{column}_there", column)
        }),
      ),
      @core.Entity::new("Task", properties=pot_columns()),
      @core.Entity::new("Owner", properties=[@core.Property::string("kind")]),
      view("OpenJob", pot_kind(["open"])),
      view("ClosedJob", pot_kind(["closed"])),
      view("ManyJob", many),
      @core.Entity::new(
        "Work",
        merged=Some(
          @core.MergedEntitySpec::new(
            input_entities=["Job", "Task"],
            common_properties=pot_columns(),
          ),
        ),
      ),
    ],
    relations=[
      @core.Relation::new(
        name=Some("Owns"),
        source="Job",
        source_property="owner",
        target="Owner",
        target_property="jobs",
        cardinality=ManyToOne,
      ),
    ],
    interactions=["Go", "Come"].map(name => {
      @core.Interaction::public(name~, action=@core.Action::new(name))
    }),
    external_processes=processes,
    scheduled_triggers=triggers,
    computation_bindings=computed.map(it => {
      @core.ComputationBinding::new(
        id=Some(it.0),
        target=Property(record="Job", property=it.0),
        spec=it.1,
      )
    }),
  )
}

///|
fn pot_process(
  host~ : String = "Job",
  state_property~ : String? = Some("st"),
  trigger_state~ : String? = Some("queued"),
  trigger_match~ : @core.BoolExp? = None,
  trigger_interaction_names~ : Array[String] = [],
  on_started~ : Array[@core.FieldPatchSpec] = [],
  on_completed~ : Array[@core.FieldPatchSpec] = [],
  on_failed~ : Array[@core.FieldPatchSpec] = [],
  on_cancelled~ : Array[@core.FieldPatchSpec] = [],
  on_expired~ : Array[@core.FieldPatchSpec] = [],
) -> @core.ExternalProcessSpec {
  @core.ExternalProcessSpec::new(
    name="-",
    host_entity=host,
    attempt_fence_property="f1",
    outbox_topic="work",
    state_property~,
    trigger_state~,
    trigger_match~,
    trigger_interaction_names~,
    on_started~,
    on_completed~,
    on_failed~,
    on_cancelled~,
    on_expired~,
  )
}

///|
test "a result that moves the state makes another process of that state over" {
  let cases = DweCases::new()
  let done = pot_set(Json::string("done"))
  let refused = fn(
    name : String,
    first : @core.ExternalProcessSpec,
    second : @core.ExternalProcessSpec,
    also : Array[String],
  ) {
    cases.refused(
      name,
      pot_two(first, second),
      ["InvalidExternalProcess", "first", "second", "queued", ..also],
    )
  }
  let quiet = pot_process()
  let ending = pot_process(on_completed=[done])
  refused("both end", ending, ending, ["st", "on_completed", "done"])
  refused("the first ends", ending, quiet, ["on_completed"])
  refused("the second ends", quiet, ending, ["on_completed"])
  for
    one in [
      ("on_started", pot_process(on_started=[done])),
      ("on_completed", pot_process(on_failed=[done], on_completed=[done])),
    ] {
    refused(one.0, one.1, quiet, [one.0])
  }
  refused(
    "to nothing",
    pot_process(on_completed=[pot_set(Json::null())]),
    quiet,
    ["on_completed"],
  )
  refused(
    "in one of two cases",
    pot_process(on_completed=[
      @core.FieldPatchSpec::new(
        property="st",
        expr=If(
          cond=IsNull(Column("note")),
          then_expr=Literal(pot_json(Json::string("queued"))),
          else_expr=Literal(pot_json(Json::string("done"))),
        ),
      ),
    ]),
    quiet,
    ["on_completed", "done"],
  )
  // The state is that of the trigger, wherever it is said.
  refused(
    "the state in trigger_match",
    pot_process(
      state_property=None,
      trigger_state=None,
      trigger_match=Some(
        pot_is("st", @core.MatchOp::eq(Json::string("queued"))),
      ),
      on_completed=[done],
    ),
    quiet,
    ["st"],
  )
  // Other names of the same row.
  for
    hosts in [
      ("Job", "OpenJob"),
      ("OpenJob", "Job"),
      ("OpenJob", "OpenJob"),
      ("OpenJob", "ManyJob"),
      ("Work", "Job"),
      ("Work", "OpenJob"),
      ("Work", "Work"),
    ] {
    refused(
      "\{hosts.0} and \{hosts.1}",
      pot_process(host=hosts.0, on_completed=[done]),
      pot_process(host=hosts.1, on_completed=[done]),
      [],
    )
  }
  // Entering the state starts both, whatever the interaction.
  refused(
    "each names an interaction",
    pot_process(trigger_interaction_names=["Go"], on_completed=[done]),
    pot_process(trigger_interaction_names=["Come"], on_completed=[done]),
    [],
  )
  // Conditions that can hold together, or of which it is not known.
  for
    one in [
      ("one condition", pot_kind(["a"]), @core.BoolExp::True),
      ("a kind of both", pot_kind(["a", "b"]), pot_kind(["b", "c"])),
      (
        "two columns",
        pot_kind(["a"]),
        pot_is("n", Gt(pot_json(Json::number(1)))),
      ),
      (
        "the bounds meet",
        pot_is("n", Lte(pot_json(Json::number(5)))),
        pot_is("n", Gte(pot_json(Json::number(5)))),
      ),
      (
        "neither of two kinds",
        pot_is("kind", @core.MatchOp::ne(Json::string("a"))),
        pot_is("kind", @core.MatchOp::ne(Json::string("b"))),
      ),
      (
        "one side of an or",
        Or(pot_kind(["a"]), pot_kind(["b"])),
        pot_kind(["b"]),
      ),
      ("a part of a text", pot_kind(["ab"]), pot_is("kind", Contains("a"))),
      // One number on the scale of the column, however it is written.
      (
        "two ways to write a decimal",
        pot_is("price", @core.MatchOp::eq(Json::string("1.0"))),
        pot_is("price", @core.MatchOp::eq(Json::string("1.00"))),
      ),
      (
        "a whole number between",
        pot_is("n", Gt(pot_json(Json::number(1)))),
        pot_is("n", Lt(pot_json(Json::number(3)))),
      ),
      (
        "a price between",
        pot_is("price", Gt(pot_json(Json::number(1)))),
        pot_is("price", Lt(pot_json(Json::string("1.02")))),
      ),
      ("no value", pot_is("note", IsNull), pot_is("note", IsNull)),
      (
        "a relation or a column",
        Or(
          pot_is("owner.kind", @core.MatchOp::eq(Json::string("a"))),
          pot_kind(["a"]),
        ),
        pot_kind(["a"]),
      ),
      (
        "nothing said of rows without a value",
        Not(pot_kind(["a"])),
        Not(pot_kind(["b"])),
      ),
    ] {
    refused(
      one.0,
      pot_process(trigger_match=Some(one.1), on_completed=[done]),
      pot_process(trigger_match=Some(one.2), on_completed=[done]),
      [],
    )
  }
  cases.done()
}

///|
test "processes of one state that leave each other be are accepted" {
  let cases = DweCases::new()
  let done = pot_set(Json::string("done"))
  let ending = pot_process(on_completed=[done], on_failed=[done])
  let compiles = fn(
    name : String,
    first : @core.ExternalProcessSpec,
    second : @core.ExternalProcessSpec,
  ) {
    cases.compiles(name, pot_two(first, second))
    cases.compiles(name + ", the other first", pot_two(second, first))
  }
  let noting = pot_process(on_completed=[
    pot_set(Json::string("yes"), column="note"),
  ])
  compiles("neither moves the state", noting, noting)
  let staying = pot_process(on_completed=[pot_set(Json::string("queued"))])
  compiles("the state stays", staying, noting)
  let running = pot_set(Json::string("running"))
  compiles(
    "to what the other starts with",
    pot_process(on_started=[running]),
    pot_process(on_started=[running]),
  )
  compiles(
    "one after the other",
    ending,
    pot_process(trigger_state=Some("done"), on_completed=[
      pot_set(Json::string("sent")),
    ]),
  )
  compiles(
    "a state of its own",
    ending,
    pot_process(state_property=Some("other_st"), on_completed=[
      pot_set(Json::string("done"), column="other_st"),
    ]),
  )
  compiles(
    "without a state there is none to leave",
    ending,
    pot_process(state_property=None, trigger_state=None),
  )
  // As long as all goes well both are done.
  for
    one in [
      ("on_failed", pot_process(on_failed=[done])),
      ("on_cancelled", pot_process(on_cancelled=[done])),
      ("on_expired", pot_process(on_expired=[done])),
    ] {
    compiles("\{one.0} of one", one.1, noting)
    compiles("\{one.0} of both", one.1, one.1)
  }
  // What is answered decides the state: it may be the same.
  compiles(
    "the state is answered",
    pot_process(on_completed=[
      @core.FieldPatchSpec::new(property="st", expr=OutcomePath("state")),
    ]),
    noting,
  )
  for hosts in [("Job", "Task"), ("OpenJob", "ClosedJob"), ("OpenJob", "Task")] {
    compiles(
      "\{hosts.0} and \{hosts.1}",
      pot_process(host=hosts.0, on_completed=[done]),
      pot_process(host=hosts.1, on_completed=[done]),
    )
  }
  let number = value => pot_json(Json::number(value))
  for
    one in [
      ("two kinds", pot_kind(["a"]), pot_kind(["b"])),
      (
        "a kind and another",
        pot_is("kind", @core.MatchOp::eq(Json::string("a"))),
        pot_is("kind", @core.MatchOp::ne(Json::string("a"))),
      ),
      ("a condition and its opposite", pot_kind(["a"]), Not(pot_kind(["a"]))),
      ("numbers", pot_is("n", Lt(number(5))), pot_is("n", Gte(number(5)))),
      (
        "prices",
        pot_is("price", Lt(number(9.99))),
        pot_is("price", Gte(number(9.99))),
      ),
      (
        "a number out of the bounds",
        pot_is("n", @core.MatchOp::eq(Json::number(3))),
        Not(pot_is("n", Lte(number(3)))),
      ),
      ("a value or none", pot_is("note", IsNull), pot_is("note", IsNotNull)),
      ("none and a kind", pot_is("kind", IsNull), pot_kind(["a"])),
      (
        "yes and no",
        pot_is("ok", @core.MatchOp::eq(Json::boolean(true))),
        pot_is("ok", @core.MatchOp::eq(Json::boolean(false))),
      ),
      (
        "every side of an or",
        And(Or(pot_kind(["a"]), pot_kind(["b"])), pot_is("n", IsNotNull)),
        pot_kind(["c", "d"]),
      ),
      // What the declarations do not show.
      (
        "one relation, two values",
        pot_is("owner.kind", @core.MatchOp::eq(Json::string("a"))),
        pot_is("owner.kind", @core.MatchOp::eq(Json::string("b"))),
      ),
      (
        "a relation on one side",
        pot_is("owner.kind", @core.MatchOp::eq(Json::string("a"))),
        True,
      ),
      (
        "a relation beside a column",
        And(
          pot_is("owner.kind", @core.MatchOp::eq(Json::string("a"))),
          pot_kind(["a"]),
        ),
        pot_kind(["a"]),
      ),
      (
        "texts in the order of the database",
        pot_is("kind", @core.MatchOp::gt(Json::string("a"))),
        pot_is("kind", @core.MatchOp::lt(Json::string("c"))),
      ),
      (
        "two columns compared",
        FieldRef(lhs="n", op=Gt, rhs="f1"),
        FieldRef(lhs="n", op=Gt, rhs="f2"),
      ),
      (
        "no whole number between",
        pot_is("n", Gt(number(1))),
        pot_is("n", Lt(number(2))),
      ),
      (
        "texts told apart by the same words",
        pot_is("note", Contains("x")),
        And(pot_kind(["a"]), Not(pot_is("note", Contains("x")))),
      ),
    ] {
    compiles(
      one.0,
      pot_process(trigger_match=Some(one.1), on_completed=[done]),
      pot_process(trigger_match=Some(one.2), on_completed=[done]),
    )
  }
  cases.done()
}

///|
/// A constraint of the host may leave no row that starts both. What one says of a column is not
/// looked into, so a condition on that column shows nothing.
test "processes of one state that a constraint may keep apart are accepted" {
  let cases = DweCases::new()
  let on = fn(condition : @core.BoolExp?) {
    pot_process(trigger_match=condition, on_completed=[
      pot_set(Json::string("done")),
    ])
  }
  let col = (name : String) => @core.ScalarExpr::col(name)
  let one_of = fn(column : String, values : Array[String]) {
    values
    .iter()
    .fold(init=@core.ScalarExpr::bool_(false), (all, value) => {
      @core.ScalarExpr::or_(all, col(column).eq(@core.ScalarExpr::str(value)))
    })
  }
  let not_a = on(Some(pot_is("kind", @core.MatchOp::ne(Json::string("a")))))
  let not_b = on(Some(pot_is("kind", @core.MatchOp::ne(Json::string("b")))))
  let kinds = one_of("kind", ["a", "b"])
  let refused = [
    "InvalidExternalProcess", "first", "second", "on_completed", "queued",
  ]
  cases.compiles("two kinds there are", pot_two(not_a, not_b, checks=[kinds]))
  cases.compiles(
    "two kinds there are in the state",
    pot_two(not_a, not_b, checks=[
      @core.ScalarExpr::or_(
        col("st").ne(@core.ScalarExpr::str("queued")),
        kinds,
      ),
    ]),
  )
  cases.refused(
    "the states there are",
    pot_two(not_a, not_b, checks=[one_of("st", ["queued", "done"])]),
    refused,
  )
  cases.refused(
    "another column",
    pot_two(not_a, not_b, checks=[one_of("note", ["x"])]),
    refused,
  )
  cases.refused(
    "no condition",
    pot_two(on(None), on(None), checks=[kinds]),
    refused,
  )
  let none = on(Some(pot_is("note", IsNull)))
  cases.refused("a column may be empty", pot_two(none, none), refused)
  cases.compiles(
    "a column that is never empty",
    pot_two(none, none, required=["note"]),
  )
  cases.done()
}

///|
/// A column that a declaration writes has the values the declaration gives it: which of them stand
/// beside each other in a row is not looked into, so a condition on such a column shows nothing.
test "processes of one state with conditions on what declarations write are accepted" {
  let cases = DweCases::new()
  let done = pot_set(Json::string("done"))
  let there = (column : String) => pot_is(column, IsNotNull)
  let writes = (column : String, host : String) => {
    pot_process(host~, on_completed=[pot_set(Json::string("yes"), column~)])
  }
  let ends = (condition : @core.BoolExp, host : String) => {
    pot_process(host~, trigger_match=Some(condition), on_completed=[done])
  }
  let refused = ["InvalidExternalProcess", "first", "second", "queued"]
  // The one that ends the state waits for the results of the others.
  for
    hosts in [
      ("Job", "Job"),
      ("OpenJob", "Job"),
      ("Job", "OpenJob"),
      ("Work", "Job"),
      ("Job", "Work"),
    ] {
    let name = "\{hosts.0} and \{hosts.1}"
    let one = writes("note", hosts.0)
    let last = ends(there("note"), hosts.1)
    cases.compiles("\{name}: waits for one", pot_two(one, last))
    cases.compiles("\{name}: waits for one, said first", pot_two(last, one))
  }
  let last = ends(And(there("note"), there("kind")), "Job")
  let (note, kind) = (writes("note", "Job"), writes("kind", "Job"))
  cases.compiles("waits for two", pot_two(note, kind, third=last))
  cases.compiles("waits for two, said first", pot_two(last, note, third=kind))
  cases.compiles(
    "waits for what is answered",
    pot_two(
      pot_process(on_completed=[
        @core.FieldPatchSpec::new(property="note", expr=OutcomePath("note")),
      ]),
      ends(there("note"), "Job"),
    ),
  )
  cases.compiles(
    "waits for a failure",
    pot_two(
      pot_process(on_failed=[pot_set(Json::string("no"), column="note")]),
      ends(there("note"), "Job"),
    ),
  )
  cases.compiles(
    "waits for an attempt",
    pot_two(pot_process(), ends(there("f1"), "Job")),
  )
  // The conditions are on what is computed.
  let custom = (name : String) => {
    @core.ComputationSpec::Custom(
      @core.CustomComputationSpec::new(name~, data_deps=[
        @core.DataDepSpec::new(
          "tasks",
          RecordDep(record_name="Task", attribute_query=["n"], match_exp=None),
        ),
      ]),
    )
  }
  let some = pot_is("n", @core.MatchOp::gt(Json::number(0)))
  let no = pot_is("ok", @core.MatchOp::eq(Json::boolean(false)))
  cases.compiles(
    "two computed columns",
    pot_two(ends(some, "Job"), ends(no, "Job"), computed=[
      ("n", custom("n")),
      ("ok", custom("ok")),
    ]),
  )
  cases.compiles(
    "one computed column",
    pot_two(ends(some, "Job"), ends(no, "Job"), computed=[("n", custom("n"))]),
  )
  cases.compiles(
    "a column of a timer",
    pot_two(ends(there("note"), "Job"), ends(some, "Job"), triggers=[
      @core.ScheduledTriggerSpec::new(
        name="late",
        host_entity="Job",
        due_at_property="n",
        on_due_patches=[pot_set(Json::string("late"), column="note")],
      ),
    ]),
  )
  // The control: the same conditions on columns that actions write, and no condition.
  cases.refused(
    "columns of the actions",
    pot_two(ends(some, "Job"), ends(no, "Job")),
    refused,
  )
  cases.refused(
    "another column is computed",
    pot_two(ends(pot_kind(["a"]), "Job"), ends(no, "Job"), computed=[
      ("n", custom("n")),
    ]),
    refused,
  )
  cases.refused("does not wait", pot_two(note, ends(True, "Job")), refused)
  cases.refused(
    "does not wait, said first",
    pot_two(ends(True, "Job"), note),
    refused,
  )
  cases.done()
}

///|
/// A list of conditions may have any length: it is gone over, not gone into by a call for each.
test "processes of one state with long conditions are looked at to the end" {
  let cases = DweCases::new()
  let on = fn(condition : @core.BoolExp, host : String) {
    pot_process(host~, trigger_match=Some(condition), on_completed=[
      pot_set(Json::string("done")),
    ])
  }
  let refused = ["InvalidExternalProcess", "first", "second", "queued"]
  let is_ = (n : Int32) => {
    pot_is("n", @core.MatchOp::eq(Json::number(n.to_double())))
  }
  let is_not = (n : Int32) => {
    pot_is("n", @core.MatchOp::ne(Json::number(n.to_double())))
  }
  for each_to_those_before in [true, false] {
    let joined = fn(
      terms : Array[@core.BoolExp],
      join : (@core.BoolExp, @core.BoolExp) -> @core.BoolExp,
    ) {
      if each_to_those_before {
        terms[1:].iter().fold(init=terms[0], join)
      } else {
        terms
        .rev_iter()
        .fold(init=@core.BoolExp::False, (all, term) => {
          if all is False {
            term
          } else {
            join(term, all)
          }
        })
      }
    }
    let all = terms => joined(terms, (a, b) => And(a, b))
    let any = terms => joined(terms, (a, b) => Or(a, b))
    let name = if each_to_those_before { "left" } else { "right" }
    let none = all(Array::makei(20000, n => is_not(3 * n)))
    let one = any(Array::makei(5000, n => is_(3 * n)))
    let first = on(True, "ManyJob")
    cases.refused(
      "\{name}: none of many, twice",
      pot_two(on(none, "Job"), on(none, "Job")),
      refused,
    )
    cases.refused(
      "\{name}: the view has none of many",
      pot_two(first, on(is_(1), "Job"), many=none),
      refused,
    )
    cases.refused(
      "\{name}: the last of many",
      pot_two(on(one, "Job"), on(is_(14997), "Job")),
      refused,
    )
    cases.refused(
      "\{name}: the view has the last of many",
      pot_two(on(is_(14997), "Job"), first, many=one),
      refused,
    )
    cases.compiles(
      "\{name}: not one of many",
      pot_two(on(one, "Job"), on(is_(1), "Job")),
    )
    let choices = fn(count : Int32) {
      let each = Array::makei(count, n => {
        @core.BoolExp::Or(is_(3 * n), is_not(3 * n))
      })
      pot_two(on(all(each), "Job"), on(True, "Job"))
    }
    cases.refused("\{name}: many choices", choices(300), refused)
    // More work than is done for it, which shows nothing.
    cases.compiles("\{name}: too many choices", choices(5000))
  }
  cases.done()
}

///|
/// A column of `Decimal` tells apart more numbers than a float does, so two conditions on it are
/// compared by the amounts that are written.
test "processes of one state are kept apart by two decimals that are one float" {
  let number = (text : String, near : Double) => {
    pot_json(Json::number(near, repr=text))
  }
  let compiles = fn(
    type_ : @core.ScalarType,
    first : @core.MatchOp,
    second : @core.MatchOp,
  ) -> Bool raise {
    let process = (
      name : String,
      op : @core.MatchOp,
      on_completed : Array[@core.FieldPatchSpec],
    ) => {
      ..pot_process(trigger_match=Some(pot_is("amount", op)), on_completed~),
      name,
      attempt_fence_property: "\{name}_fence",
    }
    let _ = @core.Schema::compile([
      @core.SchemaModule::new(
        "pot",
        entities=[
          @core.Entity::new("Job", properties=[
            @core.Property::string("st", nullable=true),
            @core.Property::new("amount", Scalar(type_), nullable=true),
            @core.Property::int("first_fence", nullable=true),
            @core.Property::int("second_fence", nullable=true),
          ]),
        ],
        external_processes=[
          process("first", first, [pot_set(Json::string("done"))]),
          process("second", second, []),
        ],
      ),
    ]) catch {
      InvalidExternalProcess(process="second", ..) => return false
      error => raise error
    }
    true
  }
  let whole = @core.ScalarType::Decimal(precision=20, scale=0)
  let parts = @core.ScalarType::Decimal(precision=30, scale=20)
  let even = number("9007199254740992", 9007199254740992.0)
  let odd = number("9007199254740993", 9007199254740992.0)
  let odd_again = number("9007199254740993.0", 9007199254740992.0)
  let tenth = number("0.1", 0.1)
  let more = number("0.10000000000000000001", 0.1)
  let answers = [
    // No row meets both.
    ("two integers", compiles(whole, Eq(even), Eq(odd)), true),
    ("beyond the odd one", compiles(whole, Eq(odd), Gt(odd)), true),
    ("two fractions", compiles(parts, Eq(tenth), Eq(more)), true),
    // One row does.
    ("the same integer", compiles(whole, Eq(odd), Eq(odd_again)), false),
    ("from the odd one on", compiles(whole, Eq(odd), Gte(odd)), false),
    ("beyond the even one", compiles(whole, Gt(even), Eq(odd)), false),
    ("the same fraction", compiles(parts, Eq(more), Eq(more)), false),
    (
      "a small one, written in two ways",
      compiles(
        parts,
        Eq(number("1e-7", 0.0000001)),
        Eq(number("0.0000001", 0.0000001)),
      ),
      false,
    ),
    // To a column of floats these are one number.
    ("floats", compiles(Float, Eq(tenth), Eq(more)), false),
  ]
  for answer in answers {
    assert_eq(answer.1, answer.2, msg=answer.0)
  }
}
