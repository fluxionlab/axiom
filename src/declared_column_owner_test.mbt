// `Schema::compile` accepts a set of declarations only when every column has one
// declaration that owns it, whatever record the declarations name it on, and
// when the columns a declaration names to be written are ones it can write.
//
// The first half compiles pairs of declarations on one column and, where they
// are accepted, checks the value the column ends with. The second half compiles
// each way of naming a key column and, where it is accepted, makes the write.
// Every accepted case runs on SQLite and on PostgreSQL.

///|
fn dco_text(s : String) -> @driver.SqlValue {
  @driver.SqlValue::Text(s)
}

///|
fn dco_int(n : Int64) -> @driver.SqlValue {
  @driver.SqlValue::Int(n)
}

///|
fn dco_schema_error(err : @core.SchemaError) -> String {
  match err {
    DuplicateDerivedOwner(target~, ..) => "two owners(" + target + ")"
    InvalidComputation(detail~, ..) => "refused(" + detail + ")"
    other => "other(" + @debug.to_string(other) + ")"
  }
}

///|
async fn dco_on_both(
  label : String,
  run : async (&@driver.DatabaseDriver) -> String raise Error,
) -> String raise Error {
  let sqlite : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let on_sqlite = run(sqlite)
  sqlite.close()
  let on_postgres = @driver.with_isolated_pg_db("dco_" + label, async fn(pg) {
    let db : &@driver.DatabaseDriver = pg
    run(db)
  })
  if on_sqlite == on_postgres {
    on_sqlite
  } else {
    "sqlite: " + on_sqlite + "; postgres: " + on_postgres
  }
}

// Two declarations on one column.

///|
/// `Property(record, "p")` is the greatest (or, with `least`, the least) `v` of
/// the `Fact` rows with the `k` of the row.
fn dco_extremum(
  id : String,
  record : String,
  least~ : Bool = false,
) -> @core.ComputationBinding {
  @core.ComputationBinding::new(
    id=Some(id),
    target=@core.BindingTarget::Property(record~, property="p"),
    spec=if least {
      @core.ComputationSpec::Min(
        @core.MinSpec::new(record_name="Fact", value_field="v"),
      )
    } else {
      @core.ComputationSpec::Max(
        @core.MaxSpec::new(record_name="Fact", value_field="v"),
      )
    },
    join_key=Some(
      @core.JoinKeySpec::KeyEquiJoin(pairs=[
        @core.KeyEquiJoinPair::new(host_property="k", source_property="k"),
      ]),
    ),
  )
}

///|
/// `In1` and `In2` are merged into `Both`, and `Both` and `In3` into `Top`.
/// `Va` and `Va2` are the rows of `Base` of kind `a`, `Vb` those of kind `b`,
/// and `Vv` is a view on `Va`. `Linked` is a view on the relation `Link`.
fn dco_schema(
  bindings : Array[@core.ComputationBinding],
  external_processes~ : Array[@core.ExternalProcessSpec] = [],
  scheduled_triggers~ : Array[@core.ScheduledTriggerSpec] = [],
) -> @core.Schema raise @core.SchemaError {
  let properties = fn() {
    [
      @core.Property::string("k", nullable=true),
      @core.Property::string("kind", nullable=true),
      @core.Property::int("p", nullable=true),
      @core.Property::string("s", nullable=true),
      @core.Property::int("fence", nullable=true),
      @core.Property::timestamp("due", nullable=true),
    ]
  }
  let view = fn(name : String, base : String, kind : String) {
    @core.Entity::filtered(
      name,
      base_entity=base,
      match_exp=@core.BoolExp::atom(
        "kind",
        @core.MatchOp::eq(Json::string(kind)),
      ),
      properties=properties(),
    )
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "dco",
      entities=[
        @core.Entity::new("Fact", properties=[
          @core.Property::string("k"),
          @core.Property::int("v"),
        ]),
        @core.Entity::new("In1", properties=properties()),
        @core.Entity::new("In2", properties=properties()),
        @core.Entity::merged(
          "Both",
          input_entities=["In1", "In2"],
          common_properties=properties(),
        ),
        @core.Entity::new("In3", properties=properties()),
        @core.Entity::merged(
          "Top",
          input_entities=["Both", "In3"],
          common_properties=properties(),
        ),
        @core.Entity::new("Base", properties=properties()),
        view("Va", "Base", "a"),
        view("Va2", "Base", "a"),
        view("Vb", "Base", "b"),
        view("Vv", "Va", "a"),
      ],
      relations=[
        @core.Relation::new(
          name=Some("Link"),
          source="Base",
          source_property="ins",
          target="In3",
          target_property="bases",
          cardinality=@core.Cardinality::ManyToMany,
          properties=properties(),
        ),
        @core.Relation::new(
          name=Some("Linked"),
          source="Base",
          source_property="linked_ins",
          target="In3",
          target_property="linked_bases",
          cardinality=@core.Cardinality::ManyToMany,
          properties=properties(),
          filtered=Some(
            @core.FilteredRelationSpec::new(
              base_relation="Link",
              match_exp=@core.BoolExp::atom(
                "kind",
                @core.MatchOp::eq(Json::string("a")),
              ),
            ),
          ),
        ),
      ],
      computation_bindings=bindings,
      external_processes~,
      scheduled_triggers~,
    ),
  ])
}

///|
/// The values `p` of one row of `table` goes through as facts 5, 3 and 9 are
/// added, or why the declarations are refused.
async fn dco_values(
  driver : &@driver.DatabaseDriver,
  table : String,
  kind : String,
  bindings : Array[@core.ComputationBinding],
) -> String raise Error {
  let schema = dco_schema(bindings) catch {
    err => return dco_schema_error(err)
  }
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    registry=@computations.builtin_computation_registry(schema),
  )
  ctrl.setup()
  let tw = ctrl.test_writer(@test_support.TestCap::mint())
  let id = tw
    .create_fact(table, Map([("k", dco_text("x")), ("kind", dco_text(kind))]))
    .id()
    .unwrap_or("")
  let seen : Array[String] = []
  for v in [5L, 3L, 9L] {
    let _ = tw.create_fact(
      "Fact",
      Map([("k", dco_text("x")), ("v", dco_int(v))]),
    )
    let row = ctrl.find_records(
        table,
        match_exp=@storage.MatchExp::Eq("id", dco_text(id)),
      )[0]
    seen.push(
      match row.get("p") {
        Some(Int(n)) => n.to_string()
        _ => "-"
      },
    )
  }
  seen.join(" ")
}

///|
async test "declared column owner: a column that two computations own through different records is refused" {
  let cases : Array[
    (String, String, String, Array[@core.ComputationBinding], String),
  ] = [
    (
      "merged_then_input",
      "In1",
      "a",
      [dco_extremum("x", "Both"), dco_extremum("n", "In1", least=true)],
      "two owners(property:In1.p)",
    ),
    (
      "input_then_merged",
      "In1",
      "a",
      [dco_extremum("n", "In1", least=true), dco_extremum("x", "Both")],
      "two owners(property:In1.p)",
    ),
    (
      "nested_merged",
      "In1",
      "a",
      [dco_extremum("x", "Top"), dco_extremum("n", "In1", least=true)],
      "two owners(property:In1.p)",
    ),
    (
      "view_then_base",
      "Base",
      "a",
      [dco_extremum("x", "Va"), dco_extremum("n", "Base", least=true)],
      "two owners(property:Base.p)",
    ),
    (
      "base_then_view",
      "Base",
      "a",
      [dco_extremum("n", "Base", least=true), dco_extremum("x", "Va")],
      "two owners(property:Base.p)",
    ),
    (
      "nested_view",
      "Base",
      "a",
      [dco_extremum("x", "Vv"), dco_extremum("n", "Base", least=true)],
      "two owners(property:Base.p)",
    ),
    (
      "overlapping_views",
      "Base",
      "a",
      [dco_extremum("x", "Va"), dco_extremum("n", "Va2", least=true)],
      "two owners(property:Base.p)",
    ),
    (
      "disjoint_views",
      "Base",
      "a",
      [dco_extremum("x", "Va"), dco_extremum("n", "Vb", least=true)],
      "two owners(property:Base.p)",
    ),
    // One owner, however the column is named, and columns of different tables
    // or of different inputs, are accepted.
    ("one_owner", "In1", "a", [dco_extremum("x", "In1")], "5 5 9"),
    ("one_on_merged", "In1", "a", [dco_extremum("x", "Both")], "5 5 9"),
    ("one_on_view", "Base", "a", [dco_extremum("x", "Va")], "5 5 9"),
    (
      "two_inputs",
      "In2",
      "a",
      [dco_extremum("x", "In1"), dco_extremum("n", "In2", least=true)],
      "5 3 3",
    ),
  ]
  let actual : Array[String] = []
  let expected : Array[String] = []
  for c in cases {
    let (label, table, kind, bindings, outcome) = c
    actual.push(
      label +
      ": " +
      dco_on_both(label, async fn(driver) {
        dco_values(driver, table, kind, bindings)
      }),
    )
    expected.push(label + ": " + outcome)
  }
  assert_eq(actual.join("\n"), expected.join("\n"))
}

///|
fn dco_custom(
  id : String,
  target : @core.BindingTarget,
) -> @core.ComputationBinding {
  @core.ComputationBinding::new(
    id=Some(id),
    target~,
    spec=@core.ComputationSpec::Custom(
      @core.CustomComputationSpec::new(name=id),
    ),
  )
}

///|
/// A state machine on `record.s` with the states `new` and `done`.
fn dco_machine(record : String) -> @core.ComputationBinding {
  @core.ComputationBinding::new(
    id=Some("machine"),
    target=@core.BindingTarget::Property(record~, property="s"),
    spec=@core.ComputationSpec::RecordStateMachine(
      @core.RecordStateMachineSpec::new(
        state_property="s",
        initial_state="new",
        states=[
          @core.StateNodeSpec::new("new"),
          @core.StateNodeSpec::new("done"),
        ],
        transfers=[],
      ),
    ),
  )
}

///|
/// A process on `host` with its fence in `fence` and, on completion, the
/// literal `value` in `column`.
fn dco_process(
  name : String,
  host : String,
  column : String,
  value : Json,
) -> @core.ExternalProcessSpec {
  @core.ExternalProcessSpec::new(
    name~,
    host_entity=host,
    attempt_fence_property="fence",
    outbox_topic=name,
    on_completed=[
      @core.FieldPatchSpec::new(
        property=column,
        expr=@core.FieldPatchExpr::literal(value),
      ),
    ],
  )
}

///|
/// A trigger on `host` that sets `column` to the literal `value` when due.
fn dco_trigger(
  host : String,
  column : String,
  value : Json,
) -> @core.ScheduledTriggerSpec {
  @core.ScheduledTriggerSpec::new(
    name="due",
    host_entity=host,
    due_at_property="due",
    on_due_patches=[
      @core.FieldPatchSpec::new(
        property=column,
        expr=@core.FieldPatchExpr::literal(value),
      ),
    ],
  )
}

///|
test "declared column owner: relations, external processes and scheduled triggers are held to one owner of a column too" {
  let property = fn(record : String, property : String) {
    @core.BindingTarget::Property(record~, property~)
  }
  let one = Json::number(1.0)
  let done = Json::string("done")
  let cases : Array[
    (
      String,
      Array[@core.ComputationBinding],
      Array[@core.ExternalProcessSpec],
      Array[@core.ScheduledTriggerSpec],
      String,
    ),
  ] = [
    (
      "a view of a relation and the relation",
      [
        dco_custom("a", property("Linked", "p")),
        dco_custom("b", property("Link", "p")),
      ],
      [],
      [],
      "two owners(property:Link.p)",
    ),
    (
      "the fence of a process on the base, a computation on a view",
      [dco_custom("a", property("Va", "fence"))],
      [dco_process("proc", "Base", "p", one)],
      [],
      "two owners(property:Base.fence)",
    ),
    (
      "a column a process on the base patches, a computation on a view",
      [dco_custom("a", property("Va", "p"))],
      [dco_process("proc", "Base", "p", one)],
      [],
      "two owners(property:Base.p)",
    ),
    (
      "a column a trigger on the base patches, a computation on a view",
      [dco_custom("a", property("Va", "p"))],
      [],
      [dco_trigger("Base", "p", one)],
      "two owners(property:Base.p)",
    ),
    (
      "a column a process on a view patches, a computation on the base",
      [dco_custom("a", property("Base", "p"))],
      [dco_process("proc", "Va", "p", one)],
      [],
      "two owners(property:Base.p)",
    ),
    (
      "the fence of a process on a view, a trigger on the base",
      [],
      [dco_process("proc", "Va", "p", one)],
      [dco_trigger("Base", "fence", one)],
      "two owners(property:Base.fence)",
    ),
    (
      "a column a trigger on a view patches, a computation on the base",
      [dco_custom("a", property("Base", "p"))],
      [],
      [dco_trigger("Va", "p", one)],
      "two owners(property:Base.p)",
    ),
    (
      "a state machine on the base, a process and a trigger on the base",
      [dco_machine("Base")],
      [dco_process("proc", "Base", "s", done)],
      [dco_trigger("Base", "s", done)],
      "accepted",
    ),
    (
      "a state machine on the base, a process on a view and a trigger on the base",
      [dco_machine("Base")],
      [dco_process("proc", "Va", "s", done)],
      [dco_trigger("Base", "s", done)],
      "accepted",
    ),
    (
      "a state machine on a view, a process and a trigger on the base",
      [dco_machine("Va")],
      [dco_process("proc", "Base", "s", done)],
      [dco_trigger("Base", "s", done)],
      "accepted",
    ),
  ]
  let actual : Array[String] = []
  let expected : Array[String] = []
  for c in cases {
    let (label, bindings, external_processes, scheduled_triggers, outcome) = c
    let result = try {
      ignore(dco_schema(bindings, external_processes~, scheduled_triggers~))
      "accepted"
    } catch {
      err => dco_schema_error(err)
    }
    actual.push(label + ": " + result)
    expected.push(label + ": " + outcome)
  }
  assert_eq(actual.join("\n"), expected.join("\n"))
}

///|
/// Relations to `Peer` (n:1) that keep their foreign key under the name
/// `peer`: on `Out`, on `Va` and `Vb` (views on `Out`), on `Both` and on its
/// inputs `In1` and `In2`. Each is given as its name and its source.
fn dco_links_schema(
  links : Array[(String, String)],
  computed : Array[String],
) -> @core.Schema raise @core.SchemaError {
  let properties = fn() { [@core.Property::string("kind", nullable=true)] }
  let view = fn(name : String, kind : String) {
    @core.Entity::filtered(
      name,
      base_entity="Out",
      match_exp=@core.BoolExp::atom(
        "kind",
        @core.MatchOp::eq(Json::string(kind)),
      ),
    )
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "dco_links",
      entities=[
        @core.Entity::new("Peer", properties=properties()),
        @core.Entity::new("Out", properties=properties()),
        view("Va", "a"),
        view("Vb", "b"),
        @core.Entity::new("In1", properties=properties()),
        @core.Entity::new("In2", properties=properties()),
        @core.Entity::merged(
          "Both",
          input_entities=["In1", "In2"],
          common_properties=properties(),
        ),
      ],
      relations=links.map(link => {
        @core.Relation::new(
          name=Some(link.0),
          source=link.1,
          source_property="peer",
          target="Peer",
          target_property="ends_" + link.0,
          cardinality=@core.Cardinality::ManyToOne,
        )
      }),
      computation_bindings=computed.map(name => {
        dco_custom("links_" + name, @core.BindingTarget::Relation(name))
      }),
    ),
  ])
}

///|
test "declared column owner: two relations of one table have no foreign key of one name" {
  let cases : Array[(String, Array[(String, String)], Array[String], String)] = [
    (
      "a computed relation of the base, a plain one of a view",
      [("A", "Out"), ("B", "Va")],
      ["A"],
      "one table",
    ),
    (
      "a plain relation of the base, a computed one of a view",
      [("A", "Out"), ("B", "Va")],
      ["B"],
      "one table",
    ),
    (
      "computed relations of two views",
      [("A", "Va"), ("B", "Vb")],
      ["A", "B"],
      "one table",
    ),
    (
      "a computed relation of a merged entity, a plain one of an input",
      [("A", "Both"), ("B", "In1")],
      ["A"],
      "one table",
    ),
    (
      "computed relations of two inputs",
      [("A", "In1"), ("B", "In2")],
      ["A", "B"],
      "one table",
    ),
    (
      "plain relations of two inputs",
      [("A", "In1"), ("B", "In2")],
      [],
      "one table",
    ),
    (
      "a computed relation of a merged entity",
      [("A", "Both")],
      ["A"],
      "accepted",
    ),
    ("a computed relation of a view", [("A", "Va")], ["A"], "accepted"),
  ]
  let actual : Array[String] = []
  let expected : Array[String] = []
  for c in cases {
    let (label, links, computed, outcome) = c
    let result = try {
      ignore(dco_links_schema(links, computed))
      "accepted"
    } catch {
      ConflictingDeclaration(detail~, ..) if detail.contains("in one table") =>
        "one table"
      err => dco_schema_error(err)
    }
    actual.push(label + ": " + result)
    expected.push(label + ": " + outcome)
  }
  assert_eq(actual.join("\n"), expected.join("\n"))
}

// Columns a declaration names to be written.

///|
/// The rows of `target`, keyed by `key`, one for each `Src` row.
fn dco_projection(
  target : @core.BindingTarget,
  key : String,
) -> @core.ComputationBinding {
  @core.ComputationBinding::new(
    id=Some("projection"),
    target~,
    spec=@core.ComputationSpec::KeyedProjection(
      @core.KeyedProjectionSpec::single_source(
        record_name="Src",
        key_properties=[key],
        callback_name="projection",
      ),
    ),
  )
}

///|
/// `record.n` counts the `Src` rows whose `source` is the `key` of the row, and
/// creates the row when there is none.
fn dco_count_with_host(
  record : String,
  key : String,
  source : String,
) -> @core.ComputationBinding {
  @core.ComputationBinding::new(
    id=Some("count"),
    target=@core.BindingTarget::Property(record~, property="n"),
    spec=@core.ComputationSpec::Count(@core.CountSpec::new(record_name="Src")),
    join_key=Some(
      @core.JoinKeySpec::KeyEquiJoin(pairs=[
        @core.KeyEquiJoinPair::new(host_property=key, source_property=source),
      ]),
    ),
    auto_create_host=true,
  )
}

///|
fn dco_sequence(allow_manual_value : Bool) -> @core.ComputationBinding {
  @core.ComputationBinding::new(
    id=Some("sequence"),
    target=@core.BindingTarget::Property(record="Out", property="no"),
    spec=@core.ComputationSpec::ScopedSequence(
      @core.ScopedSequenceSpec::new(
        name="out_no",
        scope=[
          @core.ScopedSequenceScopeItem::ScalarScope(
            name="g",
            scalar_type=@core.ScalarType::String,
            path="g",
          ),
        ],
        allow_manual_value~,
      ),
    ),
  )
}

///|
/// Compiles `bindings` and, if they are accepted, creates the row
/// `Src(code="c", num=7, peer=<a Peer>, item=<an Item>)`. Returns why the
/// declarations are refused, or what became of the write and the number of
/// rows of `table` it made.
///
/// Relations with an end on `Out`: `OwnsPeer` (1:1, its foreign key `peer` on
/// `Out`), `ItemOuts` (1:n from `Item`, its foreign key `item` on `Out`),
/// `Pals` (n:n, `pals`), and `Marks` (1:n from `Out`, its foreign key on
/// `Mark`). `Boxed` and `Shelved` (1:1, `box` and `shelf`) are merged into
/// `Stored`, whose table holds their links. `Wide` (n:n) has a column `w`.
async fn dco_named_column(
  driver : &@driver.DatabaseDriver,
  table : String,
  key : String,
  bindings : Array[@core.ComputationBinding],
  with_process : Bool,
) -> String raise Error {
  let relation = fn(
    name : String,
    source : (String, String),
    target : (String, String),
    cardinality : @core.Cardinality,
    properties : Array[@core.Property],
  ) {
    @core.Relation::new(
      name=Some(name),
      source=source.0,
      source_property=source.1,
      target=target.0,
      target_property=target.1,
      cardinality~,
      properties~,
    )
  }
  let unique_key = bindings[0].auto_create_host && key != "id"
  let index = fn(record : String) {
    if unique_key && record == table {
      [@core.IndexSpec::new("by_key", [key], unique=true)]
    } else {
      []
    }
  }
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "dco_named",
      entities=[
        @core.Entity::new("Src", properties=[
          @core.Property::string("code"),
          @core.Property::int("num"),
          @core.Property::string("peer"),
          @core.Property::string("item"),
        ]),
        @core.Entity::new(
          "Peer",
          properties=[@core.Property::int("n", nullable=true)],
          indexes=index("Peer"),
        ),
        @core.Entity::new("Item", properties=[
          @core.Property::string("label", nullable=true),
        ]),
        @core.Entity::new("Mark", properties=[
          @core.Property::string("label", nullable=true),
        ]),
        @core.Entity::new(
          "Out",
          properties=[
            @core.Property::string("code", nullable=true),
            @core.Property::string("g", nullable=true),
            @core.Property::string("tagged", nullable=true),
            @core.Property::int("fence", nullable=true),
            @core.Property::int("no", nullable=true),
            @core.Property::int("n", nullable=true),
          ],
          indexes=index("Out"),
        ),
      ],
      relations=[
        relation("OwnsPeer", ("Out", "peer"), ("Peer", "outs"), OneToOne, []),
        relation("ItemOuts", ("Item", "outs"), ("Out", "item"), OneToMany, []),
        relation("Pals", ("Out", "pals"), ("Peer", "pal_outs"), ManyToMany, []),
        relation("Marks", ("Out", "marks"), ("Mark", "out"), OneToMany, []),
        relation("Boxed", ("Out", "box"), ("Item", "in_box"), OneToOne, []),
        relation("Shelved", ("Out", "shelf"), ("Item", "on"), OneToOne, []),
        @core.Relation::merged(
          name="Stored",
          input_relations=["Boxed", "Shelved"],
          source="Out",
          source_property="stores",
          target="Item",
          target_property="stored_in",
          cardinality=@core.Cardinality::OneToOne,
        ),
        relation(
          "Wide",
          ("Item", "wides"),
          ("Peer", "wide_items"),
          ManyToMany,
          [@core.Property::string("w", nullable=true)],
        ),
      ],
      external_processes=if with_process {
        [
          @core.ExternalProcessSpec::new(
            name="proc",
            host_entity="Out",
            attempt_fence_property="fence",
            outbox_topic="proc",
          ),
        ]
      } else {
        []
      },
      computation_bindings=bindings,
    ),
  ]) catch {
    err => return dco_schema_error(err)
  }
  let cbs = @computations.ComputationCallbacks::new()
  let idle = @computations.CustomComputationHandlers::new(
    compute_full=Some(fn(_ctx, _hid, _deps) { @runtime.ComputationOutput::Skip }),
  )
  cbs.register_custom_handlers("tag", idle)
  cbs.register_custom_handlers("links", idle)
  cbs.register_keyed_projection("projection", fn(_ctx, _alias, src, _deps) {
    let value = fn(name : String) {
      src.get(name).unwrap_or(@driver.SqlValue::Null)
    }
    if table == "Wide" {
      let id = fn(name : String) { value(name).as_text().unwrap_or("") }
      return [
        @computations.TransformRowOutput::relation(
          source_id=id("item"),
          target_id=id("peer"),
          properties=if key == "w" || key == "id" {
            Map([(key, value("code"))])
          } else {
            Map([])
          },
        ),
      ]
    }
    let fields : Map[String, @driver.SqlValue] = Map([("g", dco_text("g"))])
    fields[key] = match key {
      "no" | "fence" => value("num")
      "peer" | "item" => value(key)
      _ => value("code")
    }
    [@computations.TransformRowOutput::entity(fields)]
  })
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    registry=@computations.builtin_computation_registry(
      schema,
      callbacks=Some(cbs),
    ),
  )
  ctrl.setup()
  let tw = ctrl.test_writer(@test_support.TestCap::mint())
  let id_of = async fn(record : String) raise Error {
    tw.create_fact(record, Map([])).id().unwrap_or("")
  }
  let peer = id_of("Peer")
  let item = id_of("Item")
  let rows = async fn() raise Error {
    if table == "Wide" {
      ctrl.find_relations("Wide").length()
    } else {
      ctrl.find_records(table).length()
    }
  }
  let before = rows()
  let outcome = try {
    let _ = tw.create_fact(
      "Src",
      Map([
        ("code", dco_text("c")),
        ("num", dco_int(7L)),
        ("peer", dco_text(peer)),
        ("item", dco_text(item)),
      ]),
    )
    "written"
  } catch {
    err => "write failed(" + @debug.to_string(err) + ")"
  }
  outcome + " " + (rows() - before).to_string()
}

///|
/// Every kind of column a `KeyedProjection` can name as its key, and an
/// `auto_create_host` as a host column of its join key. A declaration that is
/// accepted can make its write.
async test "declared column owner: a key column the declaration could never write is refused" {
  let out = @core.BindingTarget::Entity("Out")
  let wide = @core.BindingTarget::Relation("Wide")
  let tagged = fn(record : String, property : String) {
    dco_custom("tag", @core.BindingTarget::Property(record~, property~))
  }
  let links = fn(relation : String) {
    dco_custom("links", @core.BindingTarget::Relation(relation))
  }
  let refused = fn(id : String, column : String) {
    "refused(key column '" +
    column +
    "' is not one computation '" +
    id +
    "' can write)"
  }
  let projected = fn(column : String) { refused("projection", column) }
  let counted = fn(column : String) { refused("count", column) }
  let cases : Array[
    (String, String, String, Array[@core.ComputationBinding], Bool, String),
  ] = [
    ("p_own", "Out", "code", [dco_projection(out, "code")], false, "written 1"),
    ("p_id", "Out", "id", [dco_projection(out, "id")], false, "written 1"),
    (
      "p_foreign_key",
      "Out",
      "peer",
      [dco_projection(out, "peer")],
      false,
      projected("Out.peer"),
    ),
    (
      "p_foreign_key_n",
      "Out",
      "item",
      [dco_projection(out, "item")],
      false,
      projected("Out.item"),
    ),
    (
      "p_join_table",
      "Out",
      "pals",
      [dco_projection(out, "pals")],
      false,
      projected("Out.pals"),
    ),
    (
      "p_other_side",
      "Out",
      "marks",
      [dco_projection(out, "marks")],
      false,
      projected("Out.marks"),
    ),
    (
      "p_computed",
      "Out",
      "tagged",
      [dco_projection(out, "tagged"), tagged("Out", "tagged")],
      false,
      projected("Out.tagged"),
    ),
    (
      "p_fence",
      "Out",
      "fence",
      [dco_projection(out, "fence")],
      true,
      projected("Out.fence"),
    ),
    (
      "p_sequence_manual",
      "Out",
      "no",
      [dco_projection(out, "no"), dco_sequence(true)],
      false,
      "written 1",
    ),
    (
      "p_sequence",
      "Out",
      "no",
      [dco_projection(out, "no"), dco_sequence(false)],
      false,
      projected("Out.no"),
    ),
    ("r_own", "Wide", "w", [dco_projection(wide, "w")], false, "written 1"),
    (
      "r_endpoint",
      "Wide",
      "source",
      [dco_projection(wide, "source")],
      false,
      "written 1",
    ),
    (
      "r_id",
      "Wide",
      "id",
      [dco_projection(wide, "id")],
      false,
      projected("Wide.id"),
    ),
    (
      "r_computed",
      "Wide",
      "w",
      [dco_projection(wide, "w"), tagged("Wide", "w")],
      false,
      projected("Wide.w"),
    ),
    (
      "h_own",
      "Out",
      "code",
      [dco_count_with_host("Out", "code", "code")],
      false,
      "written 1",
    ),
    (
      "h_id",
      "Out",
      "id",
      [dco_count_with_host("Out", "id", "code")],
      false,
      "written 1",
    ),
    (
      "h_foreign_key",
      "Out",
      "peer",
      [dco_count_with_host("Out", "peer", "peer")],
      false,
      "written 1",
    ),
    (
      "h_foreign_key_n",
      "Out",
      "item",
      [dco_count_with_host("Out", "item", "item")],
      false,
      "written 1",
    ),
    (
      "h_foreign_key_computed",
      "Out",
      "peer",
      [dco_count_with_host("Out", "peer", "peer"), links("OwnsPeer")],
      false,
      counted("Out.peer"),
    ),
    (
      "h_foreign_key_n_computed",
      "Out",
      "item",
      [dco_count_with_host("Out", "item", "item"), links("ItemOuts")],
      false,
      counted("Out.item"),
    ),
    (
      "h_join_table",
      "Out",
      "pals",
      [dco_count_with_host("Out", "pals", "peer")],
      false,
      counted("Out.pals"),
    ),
    (
      "h_other_side",
      "Out",
      "marks",
      [dco_count_with_host("Out", "marks", "peer")],
      false,
      counted("Out.marks"),
    ),
    (
      "h_other_side_one",
      "Peer",
      "outs",
      [dco_count_with_host("Peer", "outs", "peer")],
      false,
      counted("Peer.outs"),
    ),
    (
      "h_merged_relation",
      "Out",
      "box",
      [dco_count_with_host("Out", "box", "item")],
      false,
      counted("Out.box"),
    ),
    (
      "h_computed",
      "Out",
      "tagged",
      [dco_count_with_host("Out", "tagged", "code"), tagged("Out", "tagged")],
      false,
      counted("Out.tagged"),
    ),
    (
      "h_fence",
      "Out",
      "fence",
      [dco_count_with_host("Out", "fence", "num")],
      true,
      counted("Out.fence"),
    ),
    (
      "h_sequence",
      "Out",
      "no",
      [dco_count_with_host("Out", "no", "num"), dco_sequence(false)],
      false,
      counted("Out.no"),
    ),
  ]
  let actual : Array[String] = []
  let expected : Array[String] = []
  for c in cases {
    let (label, table, key, bindings, with_process, outcome) = c
    actual.push(
      label +
      ": " +
      dco_on_both(label, async fn(driver) {
        dco_named_column(driver, table, key, bindings, with_process)
      }),
    )
    expected.push(label + ": " + outcome)
  }
  assert_eq(actual.join("\n"), expected.join("\n"))
}

///|
/// Compiles `spec`, whose host is found by `Host.<key>` and created when there
/// is none. `Host.own` has no other declaration, `Host.taken` is a computed
/// property, and `Host.peer` is the end of a 1:1 relation with the columns
/// `link_columns`.
fn dco_host_key(
  key : String,
  spec : (@core.JoinKeySpec) -> @core.ComputationSpec,
  link_columns~ : Array[@core.Property] = [],
) -> String {
  let join_key = @core.JoinKeySpec::equi_join([
    @core.KeyEquiJoinPair::new(host_property=key, source_property="code"),
  ])
  try {
    let _ = @core.Schema::compile([
      @core.SchemaModule::new(
        "dco_host_key",
        entities=[
          @core.Entity::new("Src", properties=[
            @core.Property::string("code"),
            @core.Property::int("num"),
          ]),
          @core.Entity::new("Peer", properties=[
            @core.Property::string("label", nullable=true),
          ]),
          @core.Entity::new(
            "Host",
            properties=[
              @core.Property::string("own", nullable=true),
              @core.Property::string("taken", nullable=true),
              @core.Property::int("n", nullable=true),
            ],
            indexes=[@core.IndexSpec::new("by_key", [key], unique=true)],
          ),
        ],
        relations=[
          @core.Relation::new(
            name=Some("Link"),
            source="Host",
            source_property="peer",
            target="Peer",
            target_property="host",
            cardinality=@core.Cardinality::OneToOne,
            properties=link_columns,
          ),
        ],
        computation_bindings=[
          @core.ComputationBinding::new(
            id=Some("found"),
            target=@core.BindingTarget::Property(record="Host", property="n"),
            spec=spec(join_key),
            auto_create_host=true,
          ),
          dco_custom(
            "taken",
            @core.BindingTarget::Property(record="Host", property="taken"),
          ),
        ],
      ),
    ])
    "accepted"
  } catch {
    err => dco_schema_error(err)
  }
}

///|
/// `Min`, `Max` and `LatestBy` may have the join key in their own specification
/// instead of in the binding.
test "declared column owner: a key column written in the specification is held to the same rule" {
  let min = fn(key) {
    @core.ComputationSpec::Min(
      @core.MinSpec::new(
        record_name="Src",
        value_field="num",
        join_key=Some(key),
      ),
    )
  }
  let max = fn(key) {
    @core.ComputationSpec::Max(
      @core.MaxSpec::new(
        record_name="Src",
        value_field="num",
        join_key=Some(key),
      ),
    )
  }
  let latest = fn(key) {
    @core.ComputationSpec::LatestBy(
      @core.LatestBySpec::new(
        record_name="Src",
        order_field="num",
        value_field="num",
        join_key=Some(key),
      ),
    )
  }
  for spec in [min, max, latest] {
    assert_eq(dco_host_key("own", spec), "accepted")
    assert_eq(
      dco_host_key("taken", spec),
      "refused(key column 'Host.taken' is not one computation 'found' can write)",
    )
  }
  // With a column of its own the relation is a table, and `Host` has no foreign
  // key to be found by.
  assert_eq(dco_host_key("peer", min), "accepted")
  assert_eq(
    dco_host_key("peer", min, link_columns=[
      @core.Property::string("w", nullable=true),
    ]),
    "refused(key column 'Host.peer' is not one computation 'found' can write)",
  )
}
