// The authorization rule against the write methods of a computation context:
// for every declared target and every request made of one method, one record and
// the columns of that record, the rule decides what a table written by hand
// from the schema below says, and the rows the method changes in the database
// are within that table.

///|
/// `Out` and its three relations have every kind of column a computation of the
/// whole record must leave alone. `Host` is created by grouped aggregates,
/// `In1` and `In2` share the column `p` of a merged entity, `Doc` has two
/// columns bound together.
fn wa_schema() -> @core.Schema raise Error {
  let trig = fn(name : String) {
    @core.ComputationSpec::Custom(
      @core.CustomComputationSpec::new(name~, event_deps=[
        @core.EventDepSpec::new(name + "_trig", "Trig"),
      ]),
    )
  }
  let bind = fn(id : String, target : @core.BindingTarget) {
    @core.ComputationBinding::new(id=Some(id), target~, spec=trig(id))
  }
  let relation = fn(
    name : String,
    source_property : String,
    cardinality : @core.Cardinality,
    properties : Array[@core.Property],
  ) {
    @core.Relation::new(
      name=Some(name),
      source="Out",
      source_property~,
      target="Peer",
      target_property=source_property + "_of",
      cardinality~,
      properties~,
    )
  }
  let by_code = Some(
    @core.JoinKeySpec::equi_join([
      @core.KeyEquiJoinPair::new(host_property="code", source_property="mode"),
    ]),
  )
  let host = fn(property : String) {
    @core.BindingTarget::Property(record="Host", property~)
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "write_authorization",
      entities=[
        @core.Entity::new("Trig", properties=[
          @core.Property::string("mode"),
          @core.Property::int("size", nullable=true),
        ]),
        @core.Entity::new("Peer", properties=[@core.Property::string("label")]),
        @core.Entity::new(
          "Out",
          properties=[
            @core.Property::string("code"),
            @core.Property::string("note", nullable=true),
            @core.Property::string("tagged", nullable=true),
            @core.Property::int("serial", nullable=true),
            @core.Property::int("ticket", nullable=true),
            @core.Property::int("attempt", nullable=true),
            @core.Property::string("due_note", nullable=true),
            @core.Property::int("due_at", nullable=true),
          ],
          constraints=[@core.UniqueConstraint::new("out_code", ["code"])],
        ),
        @core.Entity::new(
          "Host",
          properties=[
            @core.Property::string("code"),
            @core.Property::string("extra", nullable=true),
            @core.Property::int("total", nullable=true),
            @core.Property::int("low", nullable=true),
            @core.Property::int("high", nullable=true),
            @core.Property::int("top", nullable=true),
            @core.Property::int("last", nullable=true),
          ],
          constraints=[@core.UniqueConstraint::new("host_code", ["code"])],
        ),
        @core.Entity::new(
          "In1",
          properties=[
            @core.Property::string("code"),
            @core.Property::string("p", nullable=true),
          ],
          constraints=[@core.UniqueConstraint::new("in1_code", ["code"])],
        ),
        @core.Entity::new("In2", properties=[
          @core.Property::string("p", nullable=true),
        ]),
        @core.Entity::merged("Both", input_entities=["In1", "In2"], common_properties=[
          @core.Property::string("p", nullable=true),
        ]),
        @core.Entity::new("Doc", properties=[
          @core.Property::int("a", nullable=true),
          @core.Property::int("b", nullable=true),
          @core.Property::int("c", nullable=true),
        ]),
      ],
      relations=[
        relation("OutPlain", "plain", @core.Cardinality::ManyToOne, []),
        relation("OutLinked", "linked", @core.Cardinality::ManyToOne, []),
        relation("OutPeer", "peers", @core.Cardinality::ManyToMany, [
          @core.Property::int("weight", nullable=true),
          @core.Property::int("rank", nullable=true),
        ]),
      ],
      dictionaries=[
        @core.RealDictionary::new("own", @core.ScalarType::Int),
        @core.RealDictionary::new("other", @core.ScalarType::Int),
      ],
      external_processes=[
        @core.ExternalProcessSpec::new(
          name="out_process",
          host_entity="Out",
          attempt_fence_property="attempt",
          outbox_topic="out.process",
        ),
      ],
      scheduled_triggers=[
        @core.ScheduledTriggerSpec::new(
          name="out_due",
          host_entity="Out",
          due_at_property="due_at",
          on_due_patches=[
            @core.FieldPatchSpec::new(
              property="due_note",
              expr=@core.FieldPatchExpr::literal(Json::string("due")),
            ),
          ],
        ),
      ],
      computation_bindings=[
        bind("out", @core.BindingTarget::Entity("Out")),
        bind(
          "tagged",
          @core.BindingTarget::Property(record="Out", property="tagged"),
        ),
        ..["serial", "ticket"].map(fn(property) {
          @core.ComputationBinding::new(
            id=Some(property),
            target=@core.BindingTarget::Property(record="Out", property~),
            spec=@core.ComputationSpec::ScopedSequence(
              @core.ScopedSequenceSpec::new(
                name=property,
                scope=[
                  @core.ScopedSequenceScopeItem::ScalarScope(
                    name="code",
                    scalar_type=@core.ScalarType::String,
                    path="code",
                  ),
                ],
                allow_manual_value=property == "serial",
              ),
            ),
          )
        }),
        bind("linked", @core.BindingTarget::Relation("OutLinked")),
        bind("peer", @core.BindingTarget::Relation("OutPeer")),
        bind(
          "rank",
          @core.BindingTarget::Property(record="OutPeer", property="rank"),
        ),
        @core.ComputationBinding::new(
          id=Some("total"),
          target=host("total"),
          spec=@core.ComputationSpec::Count(
            @core.CountSpec::new(record_name="Trig"),
          ),
          join_key=by_code,
          auto_create_host=true,
        ),
        @core.ComputationBinding::new(
          id=Some("low"),
          target=host("low"),
          spec=@core.ComputationSpec::Min(
            @core.MinSpec::new(
              record_name="Trig",
              value_field="size",
              join_key=by_code,
            ),
          ),
          auto_create_host=true,
        ),
        @core.ComputationBinding::new(
          id=Some("high"),
          target=host("high"),
          spec=@core.ComputationSpec::Max(
            @core.MaxSpec::new(record_name="Trig", value_field="size"),
          ),
          join_key=by_code,
        ),
        @core.ComputationBinding::new(
          id=Some("top"),
          target=host("top"),
          spec=@core.ComputationSpec::Max(
            @core.MaxSpec::new(
              record_name="Trig",
              value_field="size",
              join_key=by_code,
            ),
          ),
          auto_create_host=true,
        ),
        @core.ComputationBinding::new(
          id=Some("last"),
          target=host("last"),
          spec=@core.ComputationSpec::LatestBy(
            @core.LatestBySpec::new(
              record_name="Trig",
              order_field="size",
              value_field="size",
              join_key=by_code,
            ),
          ),
          auto_create_host=true,
        ),
        bind("in1", @core.BindingTarget::Entity("In1")),
        bind("both", @core.BindingTarget::Property(record="Both", property="p")),
        bind(
          "doc",
          @core.BindingTarget::Properties(record="Doc", properties=["a", "b"]),
        ),
        bind("own", @core.BindingTarget::Global("own")),
      ],
    ),
  ])
}

///|
/// What each target may change, written by hand: `Record.column`, `Record.*`
/// for creating and deleting rows or links, `Record.+column` for creating a
/// host with that column. A runtime hook has the fence method only, which the
/// next test covers.
fn wa_allowed(target : ComputationTarget?) -> Array[String] {
  match target.map(fn(t) { t.source_key() }) {
    Some("entity:Out") =>
      ["Out.*", "Out.id", "Out.code", "Out.note", "Out.serial", "Out.due_at"]
    Some("property:Out.tagged") => ["Out.tagged"]
    Some("property:Out.serial") => ["Out.serial"]
    Some("property:Out.ticket") => ["Out.ticket"]
    Some("relation:OutLinked") => ["OutLinked.*"]
    Some("relation:OutPeer") => ["OutPeer.*", "OutPeer.weight"]
    Some("property:OutPeer.rank") => ["OutPeer.rank"]
    Some("property:Host.total") => ["Host.total", "Host.+code"]
    Some("property:Host.low") => ["Host.low", "Host.+code"]
    Some("property:Host.high") => ["Host.high"]
    Some("property:Host.top") => ["Host.top", "Host.+code"]
    Some("property:Host.last") => ["Host.last", "Host.+code"]
    Some("entity:In1") => ["In1.*", "In1.id", "In1.code"]
    Some("property:Both.p") => ["Both.p"]
    Some("properties:Doc.[a,b]") => ["Doc.a", "Doc.b"]
    Some("global:own") => ["_RealDictionary_.own"]
    None => []
    Some(other) => abort("no table for " + other)
  }
}

///|
/// The computation the schema declares on `target`, or one it does not declare.
fn wa_owner(
  schema : @core.Schema,
  target : ComputationTarget,
) -> ComputationOwner {
  for binding in schema.resolved_bindings() {
    if binding.target.canonical_key() == target.source_key() {
      return { ..ComputationOwner::of_binding(binding), target, }
    }
  }
  { id: "undeclared", target, }
}

///|
/// Every column of the database as `Record/row/column`, with the names of the
/// logical schema: the foreign key of a relation is the existence of its link.
async fn wa_snapshot(
  storage : @storage.ERStorage,
  tx : &@driver.TransactionConn,
) -> Map[String, String] raise Error {
  let out : Map[String, String] = Map([])
  let read = async fn(
    record : String,
    table : String,
    columns : Array[@storage.ColumnMapping],
    is_link : Bool,
  ) -> Unit raise Error {
    let dialect = tx.dialect()
    for row in tx.query("SELECT * FROM " + dialect.quote_identifier(table), []) {
      let id = @debug.to_string(row.get("id"))
      let logical = match row.get(@storage.merged_type_column_name) {
        Some(@driver.SqlValue::Text(input)) => input
        _ => record
      }
      out.set(logical + "/" + id + "/*", "row")
      for i, name in row.columns {
        let value = row.values[i]
        if value == @driver.SqlValue::Null {
          continue
        }
        let property = match columns.search_by(c => c.column_name == name) {
          Some(at) => columns[at].property_name
          None => name
        }
        let label = match property {
          "plain" => "OutPlain/" + id + "/*"
          "linked" => "OutLinked/" + id + "/*"
          // Its ends and its id come with a link, the discriminator with a row.
          "id" | "source_id" | "target_id" if is_link =>
            logical + "/" + id + "/*"
          _ if name == @storage.merged_type_column_name =>
            logical + "/" + id + "/*"
          _ => logical + "/" + id + "/" + property
        }
        out.update(label, old => {
          Some(old.unwrap_or("") + "|" + @debug.to_string(value))
        })
      }
    }
  }
  for name, mapping in storage.table_map(@kernel.Cap::mint()).entities {
    read(name, mapping.table_name, mapping.columns, false)
  }
  for name, mapping in storage.table_map(@kernel.Cap::mint()).relations {
    if mapping.layout is @storage.RelationLayout::JoinTable(table_name~, ..) {
      read(name, table_name, mapping.columns, true)
    }
  }
  for key in ["own", "other"] {
    match storage.get_global_value_in_tx(tx, key) {
      Some(value) =>
        out.set(
          real_dictionary_table_name + "/x/" + key,
          @debug.to_string(value),
        )
      None => ()
    }
  }
  out
}

///|
/// The differences of two snapshots as `Record.column`, each once.
fn wa_changes(
  before : Map[String, String],
  after : Map[String, String],
) -> Array[String] {
  let out : Array[String] = []
  let add = fn(key : String) {
    let parts = key.split("/").map(fn(p) { p.to_owned() }).collect()
    let change = parts[0] + "." + parts[parts.length() - 1]
    if !out.contains(change) {
      out.push(change)
    }
  }
  for key, value in after {
    if before.get(key) != Some(value) {
      add(key)
    }
  }
  for key, _ in before {
    if !after.contains(key) {
      add(key)
    }
  }
  out.sort()
  out
}

///|
fn wa_value(column : String) -> @driver.SqlValue {
  match column {
    "plain" | "linked" => @driver.SqlValue::Text("p2")
    "serial"
    | "ticket"
    | "attempt"
    | "due_at"
    | "weight"
    | "rank"
    | "total"
    | "low"
    | "high"
    | "top"
    | "last"
    | "a"
    | "b"
    | "c" => @driver.SqlValue::Int(5L)
    _ => @driver.SqlValue::Text("new")
  }
}

///|
fn wa_fields(columns : Array[String]) -> Map[String, @driver.SqlValue] {
  let out : Map[String, @driver.SqlValue] = Map([])
  for column in columns {
    out.set(column, wa_value(column))
  }
  out
}

///|
suberror WaRollback

///|
/// The write methods of a context; `write` makes the request of one method for
/// `record` and `columns`. `needs` is the part of the table of
/// `wa_allowed` the request needs besides its columns.
priv struct WaMethod {
  name : String
  needs : String
  write : async (
    ComputationContext,
    String,
    Array[String],
    Array[@storage.RecordMutationEvent],
  ) -> Unit raise Error
}

///|
fn wa_methods(link_id : String) -> Array[WaMethod] {
  let row = fn(record : String) -> String {
    match record {
      "OutPeer" => link_id
      "OutLinked" | "OutPlain" => "o1"
      _ => record.to_lower()[:1].to_owned() + "1"
    }
  }
  [
    {
      name: "create_owned_entity",
      needs: "*",
      write: async fn(ctx, record, columns, emitted) {
        ignore(ctx.create_owned_entity(record, wa_fields(columns), emitted))
      },
    },
    {
      name: "update_owned_entity",
      needs: "*",
      write: async fn(ctx, record, columns, emitted) {
        ignore(
          ctx.update_owned_entity(
            record,
            @storage.MatchExp::All,
            wa_fields(columns),
            emitted,
          ),
        )
      },
    },
    {
      name: "upsert_owned_entity_by_key",
      needs: "*",
      write: async fn(ctx, record, columns, emitted) {
        ignore(
          ctx.upsert_owned_entity_by_key(
            record,
            ["code"],
            wa_fields(columns),
            emitted,
          ),
        )
      },
    },
    {
      // The columns are the key: the fields are only the code.
      name: "upsert_owned_entity_by_key, by these columns",
      needs: "*",
      write: async fn(ctx, record, columns, emitted) {
        ignore(
          ctx.upsert_owned_entity_by_key(
            record,
            columns,
            wa_fields(["code"]),
            emitted,
          ),
        )
      },
    },
    {
      name: "delete_owned_entity",
      needs: "*",
      write: async fn(ctx, record, _columns, emitted) {
        ignore(ctx.delete_owned_entity(record, @storage.MatchExp::All, emitted))
      },
    },
    {
      name: "create_owned_relation",
      needs: "*",
      write: async fn(ctx, record, columns, emitted) {
        ignore(
          ctx.create_owned_relation(
            record,
            "o1",
            "p2",
            emitted,
            properties=wa_fields(columns),
          ),
        )
      },
    },
    {
      name: "update_owned_relation_by_id",
      needs: "*",
      write: async fn(ctx, record, columns, emitted) {
        ignore(
          ctx.update_owned_relation_by_id(
            record,
            row(record),
            wa_fields(columns),
            emitted,
          ),
        )
      },
    },
    {
      name: "delete_owned_relation",
      needs: "*",
      write: async fn(ctx, record, _columns, emitted) {
        ignore(ctx.delete_owned_relation(record, "o1", "p1", emitted))
      },
    },
    {
      name: "ensure_group_host_by_key",
      needs: "+",
      write: async fn(ctx, record, columns, _emitted) {
        ignore(
          ctx.ensure_group_host_by_key(
            @kernel.Cap::mint(),
            record,
            columns,
            wa_fields(columns),
          ),
        )
      },
    },
    {
      name: "update_owned_property",
      needs: "",
      write: async fn(ctx, record, columns, emitted) {
        ctx.update_owned_property(
          record,
          row(record),
          columns[0],
          wa_value(columns[0]),
          emitted,
        )
      },
    },
    {
      name: "atomic_delta_owned",
      needs: "",
      write: async fn(ctx, record, columns, emitted) {
        ignore(
          ctx.atomic_delta_owned(
            record,
            row(record),
            wa_fields(columns),
            emitted,
          ),
        )
      },
    },
    {
      name: "compare_and_set_owned",
      needs: "",
      write: async fn(ctx, record, columns, emitted) {
        ignore(
          ctx.compare_and_set_owned(
            record,
            row(record),
            wa_fields(columns),
            emitted,
          ),
        )
      },
    },
    {
      name: "compare_and_set_relation_owned",
      needs: "",
      write: async fn(ctx, record, columns, emitted) {
        ignore(
          ctx.compare_and_set_relation_owned(
            record,
            row(record),
            wa_fields(columns),
            emitted,
          ),
        )
      },
    },
  ]
}

///|
/// Runs one request in a transaction that is rolled back; returns how it ended
/// (`written`, `refused`, or the storage layer's error) and what it changed.
async fn wa_try(
  storage : @storage.ERStorage,
  db : &@driver.DatabaseDriver,
  owner : ComputationTarget?,
  write : async (ComputationContext, Array[@storage.RecordMutationEvent]) -> Unit raise Error,
) -> (String, Array[String]) raise Error {
  let cap = @kernel.Cap::mint()
  let result : Ref[(String, Array[String])] = Ref(("", []))
  @driver.with_transaction(cap, db, async fn(tx) {
    let before = wa_snapshot(storage, tx)
    let ctx = match owner {
      Some(_) =>
        ComputationContext::new(
          cap,
          storage~,
          tx~,
          now_ms=0L,
          active_owner=owner.map(t => wa_owner(storage.schema, t)),
        )
      None =>
        ComputationContext::for_runtime_hook(
          storage~,
          tx~,
          now_ms=0L,
          hooks=RuntimeHooks::of_application([]),
        )
    }
    let emitted : Array[@storage.RecordMutationEvent] = []
    let outcome = try {
      write(ctx, emitted)
      "written"
    } catch {
      RuntimeError::DerivedFieldWriteForbidden(..)
      | RuntimeError::Storage(@storage.StorageError::UnknownProperty(..)) =>
        "refused"
      err => @debug.to_string(err)
    }
    if outcome == "refused" {
      assert_eq(emitted.length(), 0)
      assert_eq(ctx.take_recorded_events(cap).length(), 0)
    }
    result.val = (outcome, wa_changes(before, wa_snapshot(storage, tx)))
    raise WaRollback
  }) catch {
    WaRollback => ()
    err => raise err
  }
  result.val
}

///|
async fn wa_database() -> (@storage.ERStorage, &@driver.DatabaseDriver, String) raise Error {
  let schema = wa_schema()
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let storage = @storage.ERStorage::new(schema, db.dialect())
  storage.setup(db)
  let cap = @kernel.Cap::mint()
  let link_id : Ref[String] = Ref("")
  @driver.with_transaction(cap, db, async fn(tx) {
    let text = fn(s : String) { @driver.SqlValue::Text(s) }
    for
      row in [
        ("Peer", "p1", "label"),
        ("Peer", "p2", "label"),
        ("Out", "o1", "code"),
        ("Host", "h1", "code"),
        ("In1", "i1", "code"),
        ("In2", "i2", "p"),
        ("Doc", "d1", ""),
      ] {
      let fields = Map([("id", text(row.1))])
      if row.2 != "" {
        fields.set(row.2, text(row.1))
      }
      ignore(insert_entity_row_in_tx(storage, tx, row.0, fields, [], 0L))
    }
    for name in ["OutPlain", "OutLinked", "OutPeer"] {
      let link = insert_relation_link_in_tx(
        storage,
        tx,
        name,
        "o1",
        "p1",
        Map([]),
        [],
        0L,
      )
      link_id.val = link.id().unwrap_or("")
    }
  })
  (storage, db, link_id.val)
}

///|
async test "write authorization: every write method changes only what the table of its owner allows" {
  let (storage, db, link_id) = wa_database() catch {
    err => fail(@debug.to_string(err))
  }
  let schema = storage.schema
  let owners : Array[ComputationTarget?] = [
    for b in schema.resolved_bindings() => {
      Some(ComputationTarget::of_binding_target(b.target))
    }
  ]
  owners.push(None)
  let columns_of : Map[String, Array[String]] = Map([
    ("Trig", ["mode"]),
    ("Peer", ["label"]),
    (
      "Out",
      [
        "id", "code", "note", "tagged", "serial", "ticket", "attempt", "due_note",
        "due_at", "plain", "linked", "missing",
      ],
    ),
    ("Host", ["id", "code", "extra", "total", "low", "high", "top", "last"]),
    ("In1", ["id", "code", "p"]),
    ("In2", ["id", "p"]),
    ("Both", ["id", "p"]),
    ("Doc", ["a", "b", "c"]),
    ("OutPlain", ["id"]),
    ("OutLinked", ["id", "missing"]),
    ("OutPeer", ["id", "weight", "rank", "source_id", "missing"]),
  ])
  let wrong : Array[String] = []
  let effective : Map[String, Bool] = Map([])
  for owner in owners {
    let allowed = wa_allowed(owner)
    let mine = owner.map(fn(t) { t.source_key() }).unwrap_or("none")
    for meth in wa_methods(link_id) {
      for record, columns in columns_of {
        // Nothing, each column, and each column with one the owner may write.
        let lists : Array[Array[String]] = [[]]
        for column in columns {
          lists.push([column])
          if column != "code" && columns.contains("code") {
            lists.push(["code", column])
            lists.push([column, "code"])
          }
        }
        if record == "Doc" {
          lists.push(["a", "b"])
          lists.push(["b", "c"])
        }
        for list in lists {
          if meth.name == "update_owned_property" && list.length() != 1 {
            continue
          }
          let label = mine +
            " " +
            meth.name +
            " " +
            record +
            "[" +
            list.join(",") +
            "]"
          let (outcome, changes) = wa_try(storage, db, owner, async fn(
            ctx,
            emitted,
          ) {
            (meth.write)(ctx, record, list, emitted)
          })
          // What the request needs, from the table alone.
          let given = match meth.name {
            "delete_owned_entity" | "delete_owned_relation" => []
            "upsert_owned_entity_by_key"
            | "upsert_owned_entity_by_key, by these columns" => ["code", ..list]
            _ => list
          }
          // The id and the ends of a link in a join table are not columns to
          // give: the rule leaves refusing them to the storage layer.
          let columns_allowed = given.all(fn(c) {
            allowed.contains(record + "." + c) ||
            (
              allowed.contains(record + ".*") &&
              record == "OutPeer" &&
              (c == "id" || c == "source_id")
            )
          })
          let kind_matches = meth.name.contains("relation") ==
            (schema.find_relation(record) is Some(_))
          let expected = match meth.needs {
            "" =>
              !list.is_empty() &&
              columns_allowed &&
              !allowed.contains(record + ".*")
            "+" => allowed.contains(record + ".+" + given.join(","))
            _ =>
              allowed.contains(record + ".*") &&
              columns_allowed &&
              kind_matches &&
              // No sequence has numbered the rows here, so giving a number to
              // a row that exists would change it.
              !(meth.name == "update_owned_entity" && list.contains("serial"))
          }
          if (outcome != "refused") != expected {
            wrong.push(
              label +
              ": " +
              outcome +
              ", the table says " +
              expected.to_string(),
            )
          }
          for change in changes {
            let within = allowed.contains(change) ||
              // The links of deleted rows go with them.
              (meth.name == "delete_owned_entity" && record == "Out") ||
              (
                meth.needs == "+" &&
                ["Host.*", "Host.id", "Host.code"].contains(change)
              )
            if !within || outcome == "refused" {
              wrong.push(label + ": " + outcome + ", changed " + change)
            }
          }
          if !changes.is_empty() {
            effective.set(meth.name, true)
          }
        }
      }
    }
  }
  assert_eq(wrong, [])
  // Every method made writes the rule let through: the check is not vacuous.
  for meth in wa_methods(link_id) {
    assert_true(effective.contains(meth.name))
  }
  db.close()
}

///|
async test "write authorization: a dictionary entry and an attempt fence are written only by their owner" {
  let (storage, db, _link_id) = wa_database()
  let owners : Array[ComputationTarget?] = [
    for b in storage.schema.resolved_bindings() => {
      Some(ComputationTarget::of_binding_target(b.target))
    }
  ]
  owners.push(None)
  for owner in owners {
    for key in ["own", "other"] {
      let (outcome, changes) = wa_try(storage, db, owner, async fn(
        ctx,
        _emitted,
      ) {
        ctx.set_owned_global_value(key, @driver.SqlValue::Int(5L))
      })
      if owner == Some(ComputationTarget::Global(key)) {
        assert_eq((outcome, changes), ("written", ["_RealDictionary_." + key]))
      } else {
        assert_eq((outcome, changes), ("refused", []))
      }
    }
    let (outcome, changes) = wa_try(storage, db, owner, async fn(ctx, emitted) {
      ignore(
        ctx.advance_external_process_fence(
          @kernel.Cap::mint(),
          "out_process",
          "o1",
          5L,
          emitted,
        ),
      )
    })
    if owner is None {
      assert_eq((outcome, changes), ("written", ["Out.attempt"]))
    } else {
      assert_eq((outcome, changes), ("refused", []))
    }
  }
  db.close()
}

///|
async test "write authorization: the owner of a context does not change with the value it was given" {
  let (storage, db, _link_id) = wa_database()
  let cap = @kernel.Cap::mint()
  @driver.with_transaction(cap, db, async fn(tx) {
    let columns = ["a"]
    let ctx = ComputationContext::new(
      cap,
      storage~,
      tx~,
      now_ms=0L,
      active_owner=Some(
        wa_owner(
          storage.schema,
          ComputationTarget::Properties(
            record="Doc",
            properties=ReadOnlyArray::from_array(columns),
          ),
        ),
      ),
    )
    columns.push("b")
    let emitted : Array[@storage.RecordMutationEvent] = []
    let write = async fn(column : String) {
      ctx.update_owned_property(
        "Doc",
        "d1",
        column,
        @driver.SqlValue::Int(1L),
        emitted,
      )
    }
    let refused = try {
      write("b")
      false
    } catch {
      RuntimeError::DerivedFieldWriteForbidden(entity="Doc", field="b") => true
      err => raise err
    }
    assert_true(refused)
    write("a")
    assert_eq(emitted.length(), 1)
  })
  db.close()
}

///|
/// The rule's answer for one request: `allowed`, or the record and the column
/// it refuses.
fn wa_decide(
  schema : @core.Schema,
  table_map : @storage.EntityToTableMap,
  owner : ComputationTarget?,
  request : ComputationWriteRequest,
) -> String {
  try {
    authorize_computation_write(
      @kernel.Cap::mint(),
      schema~,
      table_map~,
      owner=owner.map(t => wa_owner(schema, t)),
      request~,
    )
    "allowed"
  } catch {
    RuntimeError::DerivedFieldWriteForbidden(entity~, field~) =>
      entity + "." + field
    RuntimeError::Storage(
      @storage.StorageError::UnknownProperty(entity~, property~),
    ) => "unknown " + entity + "." + property
    err => @debug.to_string(err)
  }
}

///|
test "write authorization: a refusal names the record and the column that is not allowed" {
  let schema = wa_schema()
  let table_map = @storage.EntityToTableMap::from_schema(schema)
  let owner = fn(property : String) {
    Some(ComputationTarget::Property(entity="Host", property~))
  }
  let host = fn(
    entity : String,
    key_columns : Array[String],
    columns : Array[String],
  ) {
    ComputationWriteRequest::GroupHost(entity~, key_columns~, columns~)
  }
  let fence = fn(process : String, entity : String, columns : Array[String]) {
    ComputationWriteRequest::ProcessFence(process~, entity~, columns~)
  }
  let whole = Some(ComputationTarget::Entity("Out"))
  let pair = Some(
    ComputationTarget::Properties(record="Doc", properties=["a", "b"]),
  )
  let cases : Array[(ComputationTarget?, ComputationWriteRequest, String)] = [
    // The host row of a grouped aggregate.
    (owner("total"), host("Host", ["code"], ["code"]), "allowed"),
    // Its key declared by the operator and not by the binding.
    (owner("low"), host("Host", ["code"], ["code"]), "allowed"),
    (owner("total"), host("Host", ["code"], ["code", "extra"]), "Host.extra"),
    (owner("total"), host("Host", ["extra"], ["extra"]), "Host.extra"),
    (owner("total"), host("Host", ["code", "extra"], ["code"]), "Host.extra"),
    (owner("total"), host("Host", ["code"], []), "Host.code"),
    (owner("total"), host("Host", [], ["code"]), "Host.code"),
    (owner("total"), host("Out", ["code"], ["code"]), "Out.*"),
    (owner("high"), host("Host", ["code"], ["code"]), "Host.*"),
    (whole, host("Out", ["code"], ["code"]), "Out.*"),
    (None, host("Host", ["code"], ["code"]), "Host.*"),
    // The attempt fence of an external process.
    (None, fence("out_process", "Out", ["attempt"]), "allowed"),
    (None, fence("other", "Out", ["attempt"]), "other.attempt_fence"),
    (
      None,
      fence("out_process", "Host", ["attempt"]),
      "out_process.attempt_fence",
    ),
    (None, fence("out_process", "Out", ["note"]), "out_process.attempt_fence"),
    (
      None,
      fence("out_process", "Out", ["attempt", "note"]),
      "out_process.attempt_fence",
    ),
    (None, fence("out_process", "Out", []), "out_process.attempt_fence"),
    (
      whole,
      fence("out_process", "Out", ["attempt"]),
      "out_process.attempt_fence",
    ),
    // The rows of an owned record, and columns.
    (whole, EntityRows(entity="Out", columns=["code", "serial"]), "allowed"),
    (whole, EntityRows(entity="Out", columns=["code", "ticket"]), "Out.ticket"),
    (
      whole,
      EntityRows(entity="Out", columns=["missing"]),
      "unknown Out.missing",
    ),
    (whole, EntityRows(entity="Host", columns=[]), "Host.*"),
    (whole, RelationLinks(relation="Out", columns=[]), "Out.*"),
    (whole, RecordColumns(record="Out", columns=["note"]), "Out.note"),
    (owner("total"), RecordColumns(record="Host", columns=["total"]), "allowed"),
    (owner("total"), RecordColumns(record="Host", columns=[]), "Host.*"),
    (
      owner("total"),
      RecordColumns(record="Host", columns=["total", "low"]),
      "Host.low",
    ),
    (pair, RecordColumns(record="Doc", columns=["b", "a"]), "allowed"),
    (pair, RecordColumns(record="Out", columns=["a"]), "Out.a"),
    (None, GlobalValue(key="own"), "_RealDictionary_.own"),
  ]
  for i, c in cases {
    let (owner, request, expected) = c
    assert_eq((i, wa_decide(schema, table_map, owner, request)), (i, expected))
  }
}

///|
/// A connection that runs `on_statement` before each statement, as another
/// task of the application may while a write waits for the database.
priv struct WaInterleaved {
  inner : &@driver.TransactionConn
  on_statement : () -> Unit
}

///|
impl @driver.TransactionConn for WaInterleaved with fn tx_id(self) {
  self.inner.tx_id()
}

///|
impl @driver.TransactionConn for WaInterleaved with fn isolation(self) {
  self.inner.isolation()
}

///|
impl @driver.TransactionConn for WaInterleaved with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.TransactionConn for WaInterleaved with fn query(self, sql, params) {
  (self.on_statement)()
  self.inner.query(sql, params)
}

///|
impl @driver.TransactionConn for WaInterleaved with fn execute(
  self,
  sql,
  params,
) {
  (self.on_statement)()
  self.inner.execute(sql, params)
}

///|
impl @driver.TransactionConn for WaInterleaved with fn savepoint(self, name) {
  self.inner.savepoint(name)
}

///|
impl @driver.TransactionConn for WaInterleaved with fn release_savepoint(
  self,
  name,
) {
  self.inner.release_savepoint(name)
}

///|
impl @driver.TransactionConn for WaInterleaved with fn rollback_to_savepoint(
  self,
  name,
) {
  self.inner.rollback_to_savepoint(name)
}

///|
/// Storage reads a request again after a statement in two places: a storage
/// that has allocated no id yet asks the database for the next one before it
/// builds the row, and an update that needs the old row reads it first. Each
/// case takes one of the two.
async test "write authorization: columns added to a request after it was authorized are not written" {
  let (seeded, db, link_id) = wa_database()
  let cap = @kernel.Cap::mint()
  let property = fn(entity : String, property : String) {
    ComputationTarget::Property(entity~, property~)
  }
  let out = ComputationTarget::Entity("Out")
  let peer = ComputationTarget::Relation("OutPeer")
  // The owner, the column given, the column added while the write runs, and
  // the write, given the fields and the key columns.
  let cases : Array[
    (
      String,
      ComputationTarget,
      String,
      String,
      async (ComputationContext, Map[String, @driver.SqlValue], Array[String]) -> Unit raise Error,
    ),
  ] = [
    (
      "create entity",
      out,
      "code",
      "tagged",
      async fn(ctx, fields, _keys) {
        ignore(ctx.create_owned_entity("Out", fields, []))
      },
    ),
    (
      "update entity",
      out,
      "note",
      "tagged",
      async fn(ctx, fields, _keys) {
        ignore(
          ctx.update_owned_entity(
            "Out",
            @storage.MatchExp::All,
            fields,
            [],
            old_record_policy=@storage.UpdateOldRecordPolicy::FullSnapshot,
          ),
        )
      },
    ),
    (
      "upsert entity",
      out,
      "code",
      "tagged",
      async fn(ctx, fields, keys) {
        ignore(ctx.upsert_owned_entity_by_key("Out", keys, fields, []))
      },
    ),
    (
      "create link",
      peer,
      "weight",
      "rank",
      async fn(ctx, fields, _keys) {
        ignore(
          ctx.create_owned_relation(
            "OutPeer",
            "o1",
            "p2",
            [],
            properties=fields,
          ),
        )
      },
    ),
    (
      "update link",
      peer,
      "weight",
      "rank",
      async fn(ctx, fields, _keys) {
        ignore(ctx.update_owned_relation_by_id("OutPeer", link_id, fields, []))
      },
    ),
    (
      "create host",
      property("Host", "total"),
      "code",
      "extra",
      async fn(ctx, fields, keys) {
        ignore(ctx.ensure_group_host_by_key(cap, "Host", keys, fields))
      },
    ),
    (
      "add",
      property("Out", "serial"),
      "serial",
      "attempt",
      async fn(ctx, fields, _keys) {
        ignore(ctx.atomic_delta_owned("Out", "o1", fields, []))
      },
    ),
    (
      "replace",
      property("Out", "tagged"),
      "tagged",
      "note",
      async fn(ctx, fields, _keys) {
        ignore(
          ctx.compare_and_set_owned(
            "Out",
            "o1",
            fields,
            [],
            old_record_policy=@storage.UpdateOldRecordPolicy::FullSnapshot,
          ),
        )
      },
    ),
    (
      "replace on link",
      property("OutPeer", "rank"),
      "rank",
      "weight",
      async fn(ctx, fields, _keys) {
        ignore(
          ctx.compare_and_set_relation_owned("OutPeer", link_id, fields, []),
        )
      },
    ),
  ]
  for c in cases {
    let (label, owner, given, added, write) = c
    let seen : Ref[Array[String]] = Ref([])
    // No id has been allocated by this storage.
    let storage = @storage.ERStorage::new(seeded.schema, db.dialect())
    @driver.with_transaction(cap, db, async fn(tx) {
      let before = wa_snapshot(storage, tx)
      let fields = wa_fields([given])
      let keys = [given]
      let interleaved : &@driver.TransactionConn = WaInterleaved::{
        inner: tx,
        on_statement: () => {
          fields.set(added, wa_value(added))
          if !keys.contains(added) {
            keys.push(added)
          }
        },
      }
      let ctx = ComputationContext::new(
        cap,
        storage~,
        tx=interleaved,
        now_ms=0L,
        active_owner=Some(wa_owner(storage.schema, owner)),
      )
      write(ctx, fields, keys)
      // The column was added while the write ran.
      assert_true(fields.contains(added))
      seen.val = wa_changes(before, wa_snapshot(storage, tx))
      raise WaRollback
    }) catch {
      WaRollback => ()
      err => fail(label + ": " + @debug.to_string(err))
    }
    assert_eq(
      (label, seen.val.filter(fn(change) { change.has_suffix("." + added) })),
      (label, []),
    )
    assert_true(seen.val.any(fn(change) { change.has_suffix("." + given) }))
  }
  db.close()
}

///|
/// A connection on which `other` runs once, before the statement numbered
/// `at`: a transaction that commits while the one here is between statements.
priv struct WaOvertaken {
  inner : &@driver.TransactionConn
  mut at : Int32
  other : async (&@driver.TransactionConn) -> Unit raise Error
}

///|
async fn WaOvertaken::step(self : WaOvertaken) -> Unit noraise {
  self.at -= 1
  if self.at == 0 {
    (self.other)(self.inner) catch {
      err => abort("the other transaction failed: " + @debug.to_string(err))
    }
  }
}

///|
impl @driver.TransactionConn for WaOvertaken with fn tx_id(self) {
  self.inner.tx_id()
}

///|
impl @driver.TransactionConn for WaOvertaken with fn isolation(self) {
  self.inner.isolation()
}

///|
impl @driver.TransactionConn for WaOvertaken with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.TransactionConn for WaOvertaken with fn query(self, sql, params) {
  self.step()
  self.inner.query(sql, params)
}

///|
impl @driver.TransactionConn for WaOvertaken with fn execute(self, sql, params) {
  self.step()
  self.inner.execute(sql, params)
}

///|
impl @driver.TransactionConn for WaOvertaken with fn savepoint(self, name) {
  self.inner.savepoint(name)
}

///|
impl @driver.TransactionConn for WaOvertaken with fn release_savepoint(
  self,
  name,
) {
  self.inner.release_savepoint(name)
}

///|
impl @driver.TransactionConn for WaOvertaken with fn rollback_to_savepoint(
  self,
  name,
) {
  self.inner.rollback_to_savepoint(name)
}

///|
/// The rows are compared before the write. A row that comes to match between
/// the two is compared afterwards.
async test "write authorization: a row that appears after the numbers were compared keeps its number" {
  let (storage, db, _link_id) = wa_database()
  let cap = @kernel.Cap::mint()
  let text = fn(s : String) { @driver.SqlValue::Text(s) }
  let update = async fn(ctx : ComputationContext, serial : Int64) raise Error {
    ignore(
      ctx.update_owned_entity(
        "Out",
        @storage.MatchExp::Eq("code", text("late")),
        Map([("note", text("n")), ("serial", @driver.SqlValue::Int(serial))]),
        [],
      ),
    )
  }
  let upsert = async fn(ctx : ComputationContext, serial : Int64) raise Error {
    ignore(
      ctx.upsert_owned_entity_by_key(
        "Out",
        ["code"],
        Map([
          ("code", text("late")),
          ("note", text("n")),
          ("serial", @driver.SqlValue::Int(serial)),
        ]),
        [],
      ),
    )
  }
  for
    c in [
      ("update", update, 5L, "refused"),
      ("update", update, 6L, "Int(6)"),
      ("upsert", upsert, 5L, "refused"),
      ("upsert", upsert, 6L, "Int(6)"),
    ] {
    let (label, write, serial, expected) = c
    let seen : Ref[String] = Ref("")
    @driver.with_transaction(cap, db, async fn(tx) {
      let conn = WaOvertaken::{
        inner: tx,
        at: 2,
        other: async fn(inner) {
          ignore(
            insert_entity_row_in_tx(
              storage,
              inner,
              "Out",
              Map([
                ("id", text("late")),
                ("code", text("late")),
                ("serial", @driver.SqlValue::Int(6L)),
              ]),
              [],
              0L,
            ),
          )
        },
      }
      let ctx = ComputationContext::new(
        cap,
        storage~,
        tx=conn,
        now_ms=0L,
        active_owner=Some(
          wa_owner(storage.schema, ComputationTarget::Entity("Out")),
        ),
      )
      seen.val = try {
        write(ctx, serial)
        let row = storage.find_in_tx(
            tx,
            "Out",
            match_exp=@storage.MatchExp::Eq("code", text("late")),
          )[0]
        // The write reached the row it was overtaken by.
        assert_eq(row.get("note"), Some(text("n")))
        @debug.to_string(row.get("serial").unwrap_or(@driver.SqlValue::Null))
      } catch {
        RuntimeError::DerivedFieldWriteForbidden(entity="Out", field="serial") =>
          "refused"
        err => raise err
      }
      raise WaRollback
    }) catch {
      WaRollback => ()
      err => fail(label + ": " + @debug.to_string(err))
    }
    assert_eq((label, serial, seen.val), (label, serial, expected))
  }
  db.close()
}

///|
/// The scheduler reads the row a patch is for before it writes the patch.
async test "write authorization: columns added to a returned patch after it was authorized are not written" {
  let (storage, db, link_id) = wa_database()
  let cap = @kernel.Cap::mint()
  // The target, the row, the column returned and the column added.
  let cases = [
    (
      ComputationTarget::Properties(record="Doc", properties=["a"]),
      "Doc",
      "d1",
      "a",
      "b",
    ),
    (
      ComputationTarget::Property(entity="OutPeer", property="rank"),
      "OutPeer",
      link_id,
      "rank",
      "weight",
    ),
  ]
  for c in cases {
    let (owner, record, id, given, added) = c
    let seen : Ref[Array[String]] = Ref([])
    @driver.with_transaction(cap, db, async fn(tx) {
      let before = wa_snapshot(storage, tx)
      let patch = wa_fields([given])
      let interleaved : &@driver.TransactionConn = WaInterleaved::{
        inner: tx,
        on_statement: () => patch.set(added, wa_value(added)),
      }
      let ctx = ComputationContext::new(
        cap,
        storage~,
        tx=interleaved,
        now_ms=0L,
        active_owner=Some(wa_owner(storage.schema, owner)),
      )
      apply_record_patch_in_tx("probe", ctx, record, Some(id), patch, [])
      // The column was added while the patch was applied.
      assert_true(patch.contains(added))
      seen.val = wa_changes(before, wa_snapshot(storage, tx))
      raise WaRollback
    }) catch {
      WaRollback => ()
      err => fail(record + ": " + @debug.to_string(err))
    }
    assert_eq((record, seen.val), (record, [record + "." + given]))
  }
  db.close()
}

///|
/// Records that share a table: `In1` and `In2` are merged into `Both`, the
/// relations `LinkA` and `LinkB` into `LinkBoth`. `In1` is counted by the
/// foreign key of `In1Plain`, which has no computation; `In1Agent` has one.
/// `Other` has relations of the same two properties, with a computation on the
/// other one.
fn wa_merged_schema() -> @core.Schema raise Error {
  let bind = fn(id : String, target : @core.BindingTarget) {
    @core.ComputationBinding::new(
      id=Some(id),
      target~,
      spec=@core.ComputationSpec::Custom(
        @core.CustomComputationSpec::new(name=id),
      ),
    )
  }
  let link = fn(name : String, property : String) {
    @core.Relation::new(
      name=Some(name),
      source="In1",
      source_property=property,
      target="Peer",
      target_property=property + "_of",
      cardinality=@core.Cardinality::ManyToMany,
      properties=[
        @core.Property::string("p", nullable=true),
        @core.Property::string("q", nullable=true),
      ],
    )
  }
  let one = fn(name : String, source : String, property : String) {
    @core.Relation::new(
      name=Some(name),
      source~,
      source_property=property,
      target="Peer",
      target_property=name + "_of",
      cardinality=@core.Cardinality::OneToOne,
    )
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "write_authorization_merged",
      entities=[
        @core.Entity::new("Src", properties=[@core.Property::string("peer")]),
        @core.Entity::new("Peer", properties=[@core.Property::string("label")]),
        @core.Entity::new(
          "In1",
          properties=[
            @core.Property::string("code", nullable=true),
            @core.Property::int("total", nullable=true),
          ],
          indexes=[
            @core.IndexSpec::new("in1_plain", ["plain"], unique=true),
            @core.IndexSpec::new("in1_agent", ["agent"], unique=true),
          ],
        ),
        @core.Entity::new("In2", properties=[
          @core.Property::string("note", nullable=true),
        ]),
        @core.Entity::merged("Both", input_entities=["In1", "In2"]),
        @core.Entity::new("Other", properties=[@core.Property::string("code")]),
      ],
      relations=[
        one("In1Plain", "In1", "plain"),
        one("In1Agent", "In1", "agent"),
        one("OtherPlain", "Other", "plain"),
        one("OtherAgent", "Other", "agent"),
        link("LinkA", "a"),
        link("LinkB", "b"),
        @core.Relation::merged(
          name="LinkBoth",
          input_relations=["LinkA", "LinkB"],
          source="In1",
          source_property="both",
          target="Peer",
          target_property="both_of",
          cardinality=@core.Cardinality::ManyToMany,
          common_properties=[@core.Property::string("p", nullable=true)],
        ),
      ],
      computation_bindings=[
        bind("agent", @core.BindingTarget::Relation("In1Agent")),
        bind("other", @core.BindingTarget::Relation("OtherPlain")),
        bind("in2", @core.BindingTarget::Entity("In2")),
        bind("link", @core.BindingTarget::Relation("LinkA")),
        bind(
          "p",
          @core.BindingTarget::Property(record="LinkBoth", property="p"),
        ),
        @core.ComputationBinding::new(
          id=Some("total"),
          target=@core.BindingTarget::Property(record="In1", property="total"),
          spec=@core.ComputationSpec::Count(
            @core.CountSpec::new(record_name="Src"),
          ),
          join_key=Some(
            @core.JoinKeySpec::equi_join([
              @core.KeyEquiJoinPair::new(
                host_property="plain",
                source_property="peer",
              ),
            ]),
          ),
          auto_create_host=true,
        ),
      ],
    ),
  ])
}

///|
test "write authorization: records that share a table with others are decided by their own declarations" {
  let schema = wa_merged_schema()
  let table_map = @storage.EntityToTableMap::from_schema(schema)
  let ask = fn(owner : ComputationTarget, request : ComputationWriteRequest) {
    wa_decide(schema, table_map, Some(owner), request)
  }
  assert_eq(
    ask(
      ComputationTarget::Property(entity="In1", property="total"),
      GroupHost(entity="In1", key_columns=["plain"], columns=["plain"]),
    ),
    "allowed",
  )
  let rows = ComputationTarget::Entity("In2")
  assert_eq(ask(rows, EntityRows(entity="In2", columns=["note"])), "allowed")
  assert_eq(
    ask(rows, EntityRows(entity="In2", columns=["code"])),
    "unknown In2.code",
  )
  let link = ComputationTarget::Relation("LinkA")
  assert_eq(
    ask(link, RelationLinks(relation="LinkA", columns=["q"])),
    "allowed",
  )
  assert_eq(
    ask(link, RelationLinks(relation="LinkA", columns=["p"])),
    "LinkA.p",
  )
  assert_eq(
    ask(link, RelationLinks(relation="LinkA", columns=["r"])),
    "unknown LinkA.r",
  )
  assert_eq(
    ask(link, RelationLinks(relation="LinkB", columns=["q"])),
    "LinkB.*",
  )
}

///|
async test "write authorization: a group host is created with its key and nothing beside it" {
  let (storage, driver, _) = wa_database()
  let owner = Some(
    wa_owner(
      storage.schema,
      ComputationTarget::Property(entity="Host", property="total"),
    ),
  )
  let create = async fn(given : Array[String]) raise Error {
    let outcome = @driver.with_transaction(@kernel.Cap::mint(), driver, async fn(
      tx,
    ) raise Error {
      let ctx = ComputationContext::new(
        @kernel.Cap::mint(),
        storage~,
        tx~,
        now_ms=0L,
        active_owner=owner,
      )
      let (_, created) = ctx.ensure_group_host_by_key(
        @kernel.Cap::mint(),
        "Host",
        ["code"],
        wa_fields(given),
      )
      "created: " + created.to_string()
    }) catch {
      RuntimeError::DerivedFieldWriteForbidden(entity~, field~) =>
        "refused " + entity + "." + field
      e => Debug::to_repr(e).to_string()
    }
    (outcome, driver.query("SELECT \"id\" FROM \"Host\"", []).length())
  }
  let before = driver.query("SELECT \"id\" FROM \"Host\"", []).length()
  // A plain column, one of another computation, its own.
  for column in ["extra", "low", "total"] {
    assert_eq(create(["code", column]), ("refused Host." + column, before))
  }
  assert_eq(create(["code"]), ("created: true", before + 1))
  driver.close()
}
