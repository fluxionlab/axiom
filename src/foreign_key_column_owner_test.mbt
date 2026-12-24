// A relation stored as a foreign key has a column in the table of the entity at
// its end, named after that end. A property of the same name, declared on
// another record of the table, is the same column. `Schema::compile` accepts the
// two together only when no declaration owns either.
//
// The first test compiles a relation and a property on every two records of a
// table. The second makes the writes: whatever is accepted, a link leaves the
// property as it was. It runs on SQLite and on PostgreSQL.

///|
/// The records with rows of their own whose rows `record` has. `V` and `W` are
/// views on `Base` and `VV` one on `V`; `In1` and `In2` are merged into `M`,
/// and `M` and `In3` into `MM`.
fn fko_tables(record : String) -> Array[String] {
  match record {
    "Base" | "V" | "W" | "VV" => ["Base"]
    "M" => ["In1", "In2"]
    "MM" => ["In1", "In2", "In3"]
    other => [other]
  }
}

///|
/// `record` is what the view `view` is on, itself or through another view.
fn fko_on_base_of(record : String, view : String) -> Bool {
  match view {
    "V" | "W" => record == "Base"
    "VV" => record == "Base" || record == "V"
    _ => false
  }
}

///|
/// The relation `Lk` with `Peer`, whose foreign key is the column `p` of
/// `relation_on`, and the property `p` of `property_on`.
///
/// `owner` is what writes the property: `none`; `computation`, `machine`,
/// `process` or `trigger`, declared on `property_on`; `fence`, a process on it
/// whose attempt fence the property is; or `rows`, a computation that makes the
/// rows of the first record of `fko_tables(property_on)`.
/// `computed` says that a computation makes the links.
fn fko_schema(
  relation_on : String,
  property_on : String,
  owner : String,
  computed~ : Bool,
  at_target~ : Bool,
) -> @core.Schema raise @core.SchemaError {
  let properties = fn(record : String) {
    let out = [
      @core.Property::string("kind", nullable=true),
      @core.Property::int("fence", nullable=true),
      @core.Property::timestamp("due", nullable=true),
    ]
    // A view names a column of its base, so the base has it too.
    if record == property_on || fko_on_base_of(record, property_on) {
      out.push(
        if owner == "fence" {
          @core.Property::int("p", nullable=true)
        } else {
          @core.Property::string("p", nullable=true)
        },
      )
    }
    out
  }
  let own = fn(name : String) {
    @core.Entity::new(name, properties=properties(name))
  }
  let view = fn(name : String, base : String) {
    @core.Entity::filtered(
      name,
      base_entity=base,
      match_exp=@core.BoolExp::atom(
        "kind",
        @core.MatchOp::eq(Json::string("a")),
      ),
      properties=properties(name),
    )
  }
  let merged = fn(name : String, inputs : Array[String]) {
    @core.Entity::merged(
      name,
      input_entities=inputs,
      common_properties=properties(name),
    )
  }
  let custom = fn(id : String, target : @core.BindingTarget) {
    @core.ComputationBinding::new(
      id=Some(id),
      target~,
      spec=@core.ComputationSpec::Custom(
        @core.CustomComputationSpec::new(name=id, event_deps=[
          @core.EventDepSpec::new(
            id + "_on_step",
            "Step",
            mutation_type=@core.MutationEventKind::Create,
          ),
        ]),
      ),
    )
  }
  let bindings : Array[@core.ComputationBinding] = []
  if computed {
    bindings.push(custom("links", @core.BindingTarget::Relation("Lk")))
  }
  let property = @core.BindingTarget::Property(record=property_on, property="p")
  match owner {
    "computation" => bindings.push(custom("value", property))
    "rows" =>
      bindings.push(
        custom("rows", @core.BindingTarget::Entity(fko_tables(property_on)[0])),
      )
    "machine" =>
      bindings.push(
        @core.ComputationBinding::new(
          id=Some("machine"),
          target=property,
          spec=@core.ComputationSpec::RecordStateMachine(
            @core.RecordStateMachineSpec::new(
              state_property="p",
              initial_state="new",
              states=[@core.StateNodeSpec::new("new")],
              transfers=[],
            ),
          ),
        ),
      )
    _ => ()
  }
  let patch = [
    @core.FieldPatchSpec::new(
      property="p",
      expr=@core.FieldPatchExpr::literal(Json::string("done")),
    ),
  ]
  let relation = if at_target {
    @core.Relation::new(
      name=Some("Lk"),
      source="Peer",
      source_property="hosts",
      target=relation_on,
      target_property="p",
      cardinality=@core.Cardinality::OneToMany,
    )
  } else {
    @core.Relation::new(
      name=Some("Lk"),
      source=relation_on,
      source_property="p",
      target="Peer",
      target_property="hosts",
      cardinality=@core.Cardinality::ManyToOne,
    )
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "fko",
      entities=[
        @core.Entity::new("Step", properties=[
          @core.Property::string("does"),
          @core.Property::string("host"),
          @core.Property::string("peer"),
        ]),
        @core.Entity::new("Peer", properties=[
          @core.Property::string("label", nullable=true),
        ]),
        own("Base"),
        view("V", "Base"),
        view("W", "Base"),
        view("VV", "V"),
        own("In1"),
        own("In2"),
        own("In3"),
        merged("M", ["In1", "In2"]),
        merged("MM", ["M", "In3"]),
      ],
      relations=[relation],
      computation_bindings=bindings,
      external_processes=if owner == "process" {
        [
          @core.ExternalProcessSpec::new(
            name="proc",
            host_entity=property_on,
            attempt_fence_property="fence",
            outbox_topic="proc",
            on_completed=patch,
          ),
        ]
      } else if owner == "fence" {
        [
          @core.ExternalProcessSpec::new(
            name="proc",
            host_entity=property_on,
            attempt_fence_property="p",
            outbox_topic="proc",
          ),
        ]
      } else {
        []
      },
      scheduled_triggers=if owner == "trigger" {
        [
          @core.ScheduledTriggerSpec::new(
            name="due",
            host_entity=property_on,
            due_at_property="due",
            on_due_patches=patch,
          ),
        ]
      } else {
        []
      },
    ),
  ])
}

///|
let fko_groups : Array[Array[String]] = [
  ["Base", "V", "W", "VV"],
  ["In1", "In2", "In3", "M", "MM"],
]

///|
test "foreign key column owner: a relation and a property that are one column are refused when a declaration owns either" {
  let wrong : Array[String] = []
  let counts = Map([("accepted", 0), ("two owners", 0), ("one record", 0)])
  for group in fko_groups {
    for relation_on in group {
      for property_on in group {
        for
          owner in [
            "none", "computation", "machine", "process", "fence", "trigger", "rows",
          ] {
          for computed in [false, true] {
            for at_target in [false, true] {
              let shared = fko_tables(relation_on).filter(table => {
                fko_tables(property_on).contains(table)
              })
              let owned = match owner {
                "none" => false
                "rows" => shared.contains(fko_tables(property_on)[0])
                _ => true
              }
              let expected = if (
                  relation_on == property_on ||
                  fko_on_base_of(relation_on, property_on)
                ) &&
                !["M", "MM"].contains(relation_on) {
                "one record"
              } else if !shared.is_empty() && (computed || owned) {
                "two owners"
              } else {
                "accepted"
              }
              counts[expected] = counts[expected] + 1
              let actual = try {
                ignore(
                  fko_schema(
                    relation_on,
                    property_on,
                    owner,
                    computed~,
                    at_target~,
                  ),
                )
                "accepted"
              } catch {
                DuplicateDerivedOwner(target~, ..) if target.has_suffix(".p") =>
                  "two owners"
                ConflictingDeclaration(kind="Relation", name="Lk", ..) =>
                  "one record"
                err => @debug.to_string(err)
              }
              if actual != expected {
                wrong.push(
                  "relation on \{relation_on}, property on \{property_on}, owner \{owner}, computed \{computed}, at target \{at_target}: \{actual}, not \{expected}",
                )
              }
            }
          }
        }
      }
    }
  }
  assert_eq(wrong, [])
  assert_eq(
    counts,
    Map([("accepted", 274), ("two owners", 566), ("one record", 308)]),
  )
}

///|
/// Creates a row of `value_on` and one of `link_on`, writes the property of the
/// first and then links the second, each by the declaration that owns it or, if
/// none does, as an application. Returns the property after each of the two and
/// what the second row is linked to, or why the declarations are refused.
async fn fko_run(
  driver : &@driver.DatabaseDriver,
  relation_on : String,
  property_on : String,
  owner : String,
  computed : Bool,
  at_target : Bool,
  value_on : String,
  link_on : String,
) -> String raise Error {
  let schema = fko_schema(
    relation_on,
    property_on,
    owner,
    computed~,
    at_target~,
  ) catch {
    DuplicateDerivedOwner(target~, ..) => return "two owners(" + target + ")"
    err => raise err
  }
  let get = fn(event : @storage.RecordMutationEvent, name : String) {
    event.record
    .bind(r => r.get(name))
    .bind(@driver.SqlValue::as_text)
    .unwrap_or("")
  }
  let ends = fn(host : String, peer : String) {
    if at_target {
      (peer, host)
    } else {
      (host, peer)
    }
  }
  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_custom_handlers(
    "links",
    @computations.CustomComputationHandlers::new(
      compute_full=Some(fn(_ctx, _hid, _deps) {
        @runtime.ComputationOutput::Skip
      }),
      apply_event=Some(async fn(
        ctx,
        event,
        _hid,
        _current,
      ) -> @runtime.ComputationOutput raise @runtime.RuntimeError {
        if get(event, "does") == "link" {
          let (source, target) = ends(get(event, "host"), get(event, "peer"))
          let _ = ctx.create_owned_relation("Lk", source, target, [])
        }
        @runtime.ComputationOutput::Skip
      }),
    ),
  )
  cbs.register_custom_handlers(
    "value",
    @computations.CustomComputationHandlers::new(
      compute_full=Some(fn(_ctx, _hid, _deps) {
        @runtime.ComputationOutput::Skip
      }),
      resolve_target_ids=Some(fn(_ctx, event) { [get(event, "host")] }),
      apply_event=Some(fn(_ctx, event, _hid, _current) {
        if get(event, "does") == "value" {
          @runtime.ComputationOutput::Value(@driver.SqlValue::Text("set"))
        } else {
          @runtime.ComputationOutput::Skip
        }
      }),
    ),
  )
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    registry=@computations.builtin_computation_registry(callbacks=Some(cbs)),
  )
  ctrl.setup()
  let tw = ctrl.test_writer(@test_support.TestCap::mint())
  let create = async fn(record : String) raise Error {
    let fields = if record == "Peer" {
      Map([])
    } else {
      Map([("kind", @driver.SqlValue::Text("a"))])
    }
    tw.create_fact(record, fields).id().unwrap_or("")
  }
  let peer = create("Peer")
  let host = create(value_on)
  let linked = if link_on == value_on { host } else { create(link_on) }
  let step = async fn(does : String, host : String) raise Error {
    let _ = tw.create_fact(
      "Step",
      Map([
        ("does", @driver.SqlValue::Text(does)),
        ("host", @driver.SqlValue::Text(host)),
        ("peer", @driver.SqlValue::Text(peer)),
      ]),
    )
  }
  let by_id = fn(id : String) {
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text(id))
  }
  // The column `p` of a row, of which `record` has it as a property or as the
  // end of the relation.
  let column = async fn(record : String, id : String) raise Error {
    match ctrl.find_records(record, match_exp=by_id(id))[0].get("p") {
      Some(Text(s)) => if s == peer { "the peer" } else { s }
      _ => "nothing"
    }
  }
  if owner == "computation" {
    step("value", host)
  } else {
    let _ = tw.update_fact(
      value_on,
      by_id(host),
      Map([("p", @driver.SqlValue::Text("set"))]),
    )
  }
  let before = column(value_on, host)
  if computed {
    step("link", linked)
  } else {
    let (source, target) = ends(linked, peer)
    let _ = tw.create_relation("Lk", source, target)
  }
  "\{before}; linked \{column(link_on, linked)}: \{column(value_on, host)}"
}

///|
async test "foreign key column owner: a link leaves the property of another declaration as it was" {
  let cases : Array[
    (String, String, String, String, Bool, String, String, String),
  ] = [
    // The declarations are of one column.
    ("view_facts", "V", "Base", "none", true, "Base", "Base", "Base"),
    ("view_two", "V", "Base", "computation", true, "Base", "Base", "Base"),
    ("view_plain", "V", "Base", "computation", false, "Base", "Base", "Base"),
    ("nested", "VV", "Base", "none", true, "Base", "Base", "Base"),
    ("merged_facts", "M", "In1", "none", true, "In1", "In1", "In1"),
    ("merged_two", "M", "In1", "computation", true, "In1", "In1", "In1"),
    ("merged_plain", "M", "In1", "computation", false, "In1", "In1", "In1"),
    ("nested_merged", "MM", "In2", "none", true, "In2", "In2", "In2"),
    ("input", "In1", "M", "none", true, "In1", "In1", "In1"),
    ("same_merged", "M", "M", "computation", false, "In2", "In2", "M"),
    // The rows of one are not rows of the other.
    ("inputs_facts", "In2", "In1", "none", true, "In1", "In2", ""),
    ("inputs_two", "In2", "In1", "computation", true, "In1", "In2", ""),
    ("inputs_plain", "In2", "In1", "computation", false, "In1", "In2", ""),
    ("other_level", "M", "In3", "computation", true, "In3", "In1", ""),
  ]
  let actual : Array[String] = []
  let expected : Array[String] = []
  for c in cases {
    let (
      label,
      relation_on,
      property_on,
      owner,
      computed,
      value_on,
      link_on,
      column,
    ) = c
    for at_target in [false, true] {
      let run = async fn(driver : &@driver.DatabaseDriver) {
        fko_run(
          driver, relation_on, property_on, owner, computed, at_target, value_on,
          link_on,
        ) catch {
          err => "failed: " + @debug.to_string(err)
        }
      }
      let sqlite : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
      actual.push("\{label} \{at_target} sqlite: " + run(sqlite))
      sqlite.close()
      actual.push(
        "\{label} \{at_target} postgres: " +
        @driver.with_isolated_pg_db("fko_" + label, async fn(pg) { run(pg) }),
      )
      let outcome = if column == "" {
        "set; linked the peer: set"
      } else {
        "two owners(property:\{column}.p)"
      }
      expected.push("\{label} \{at_target} sqlite: " + outcome)
      expected.push("\{label} \{at_target} postgres: " + outcome)
    }
  }
  assert_eq(actual.join("\n"), expected.join("\n"))
}
