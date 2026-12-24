// Views, merged entities and their inputs are names of one table, and storage finds a relation under
// each of them, whichever it is declared on. A payload may name any of them. What storage finds under a
// name is asked of storage here, so that the two cannot come apart.

///|
let snt_names : Array[String] = [
  "Card", "OpenCard", "OtherCard", "FirstCard", "X", "OpenX", "Y", "OpenY", "XY",
  "OpenXY", "Z", "All",
]

///|
fn snt_entities(of_card : Array[@core.Property]) -> Array[@core.Entity] {
  let open = @core.Property::string("open", nullable=true)
  let entity = (name : String) => @core.Entity::new(name, properties=[open])
  let view = (name : String, base_entity : String) => {
    @core.Entity::filtered(
      name,
      base_entity~,
      match_exp=@core.BoolExp::atom(
        "open",
        @core.MatchOp::eq(Json::string("y")),
      ),
    )
  }
  let merged = (name : String, input_entities : Array[String]) => {
    @core.Entity::merged(name, input_entities~, common_properties=[open])
  }
  [
    @core.Entity::new("Card", properties=[open, ..of_card]),
    view("OpenCard", "Card"),
    view("OtherCard", "Card"),
    view("FirstCard", "OpenCard"),
    entity("X"),
    view("OpenX", "X"),
    entity("Y"),
    view("OpenY", "Y"),
    // One input is a view, and one merged entity is an input of another.
    merged("XY", ["X", "OpenY"]),
    view("OpenXY", "XY"),
    entity("Z"),
    merged("All", ["XY", "Z"]),
    @core.Entity::new("Vault", properties=[
      open,
      @core.Property::string("pin", nullable=true, sensitivity=Secret),
    ]),
    view("OpenVault", "Vault"),
  ]
}

///|
/// A relation from each of the names, half of them with a table of their own and a secret in it.
fn snt_relations() -> Array[@core.Relation] {
  snt_names.mapi((i, name) => {
    @core.Relation::new(
      name=Some("Of\{name}"),
      source=name,
      source_property="to_\{name}",
      target=if i % 3 == 0 { "OpenVault" } else { "Vault" },
      target_property="from_\{name}",
      cardinality=ManyToOne,
      properties=if i % 2 == 0 {
        [@core.Property::string("key", nullable=true, sensitivity=Secret)]
      } else {
        []
      },
    )
  })
}

///|
fn snt_schema(
  relations~ : Array[@core.Relation] = snt_relations(),
  of_card~ : Array[@core.Property] = [],
  reads? : String,
) -> @core.Schema raise {
  let items = [..snt_names, "Vault", "OpenVault"].map(name => {
    @core.PayloadItem::new(name, EntityRef(name), required=false)
  })
  let interaction = (name : String, persistence : @core.EventPersistence) => {
    @core.Interaction::internal(
      name~,
      action=@core.Action::new(name, kind=Custom(name)),
      payload=Some(@core.Payload::new(items)),
      persistence~,
      idempotency=Some(srp_idempotency),
    )
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "snt",
      entities=snt_entities(of_card),
      relations~,
      interactions=[
        interaction(
          "Send",
          TransactionalAudit(capture_result_ids=false, retention_ttl_ms=None),
        ),
        interaction("Tell", TelemetryStream),
      ],
      event_sources=[
        @core.EventSource::new(
          "Send",
          @core.interaction_event_entity_name,
          idempotency=Some(srp_idempotency),
        ),
        @core.EventSource::new(
          "Tell",
          @core.interaction_event_entity_name,
          persistence=TelemetryStream,
        ),
      ],
      outboxes=match reads {
        Some(path) =>
          [
            @core.OutboxSpec::new(
              name="reads",
              topic="reads",
              source_record=@core.interaction_event_entity_name,
              interaction_names=["Send"],
              payload_fields=[path],
            ),
          ]
        None => []
      },
    ),
  ])
}

///|
/// Whether storage finds the relation `property` under the name `entity`.
async fn snt_found(
  ctrl : @runtime.Controller,
  entity : String,
  property : String,
) -> Bool {
  try
    ctrl.find_records(
      entity,
      query=Tree(fields=["id"], relations=[
        @storage.RelationQuery::new(property, fields=["pin"]),
      ]),
    )
  catch {
    _ => false
  } noraise {
    _ => true
  }
}

///|
/// What a payload has at the property of a relation, with a secret that says where it stands.
fn snt_vault(at : String) -> Json {
  {
    "pin": "<pin \{at}>",
    "&": { "key": "<key \{at}>" },
    "key": "<its key \{at}>",
  }
}

///|
/// The secrets of `snt_vault` in `text`, which has them in no other place.
fn snt_told(text : String) -> Array[String] {
  let told : Array[String] = []
  for i, part in text.split("<").to_array() {
    if i > 0 && part.find(">") is Some(end) {
      let secret = part[:end].to_owned()
      if !told.contains(secret) {
        told.push(secret)
      }
    }
  }
  told.sort()
  told
}

///|
/// The payloads by the item, each with every relation of the schema, and the secrets in it that are
/// none, as storage finds no relation of the name there.
async fn snt_payloads(
  ctrl : @runtime.Controller,
) -> Array[(String, Json, Array[String])] {
  let payloads = []
  let record = (at : String, stands_for : String) => {
    let fields : Map[String, Json] = { "open": "OPEN" }
    let kept : Array[String] = []
    for i, end in snt_names {
      let to = "\{at}to_\{end}"
      fields["to_\{end}"] = snt_vault(to)
      if !snt_found(ctrl, stands_for, "to_\{end}") {
        kept.append(["pin \{to}", "key \{to}", "its key \{to}"])
      } else if i % 2 == 1 {
        // The relation has no column of this name, so nobody has declared it.
        kept.append(["key \{to}", "its key \{to}"])
      }
    }
    (Json::object(fields), kept)
  }
  for name in snt_names {
    let (fields, kept) = record("", name)
    payloads.push((name, fields, kept))
  }
  // By way of a relation that is declared on another name
  for name in ["Vault", "OpenVault"] {
    let fields : Map[String, Json] = { "open": "OPEN" }
    let kept : Array[String] = []
    for end in snt_names {
      let (inner, inner_kept) = record("from_\{end}.", end)
      fields["from_\{end}"] = [inner]
      kept.append(inner_kept)
    }
    payloads.push((name, Json::object(fields), kept))
  }
  for payload in payloads {
    payload.2.sort()
  }
  payloads
}

///|
async test "a secret behind a relation is told under no name of the table" {
  let actual = rcl_on_both("snt_told", async fn(db) {
    let app = SrpApp::new(db, schema=snt_schema())
    let wrong : Array[String] = []
    let mut found = 0
    for payload in snt_payloads(app.ctrl) {
      let (item, fields, kept) = payload
      found += snt_told(fields.stringify()).length() - kept.length()
      let ctx = @runtime.InteractionContext::new(
        payload=Map([(item, rcl_text(fields.stringify()))]),
      )
      let check = (where_ : String, texts : Array[String]) => {
        if texts.is_empty() {
          wrong.push("\{item}, \{where_}: nothing")
        }
        for text in texts {
          let told = snt_told(text)
          if told != kept {
            let more = told.filter(one => !kept.contains(one))
            let less = kept.filter(one => !told.contains(one))
            wrong.push(
              "\{item}, \{where_}: told \{more.length()} \{more.join(", ")}; missing \{less.join(", ")}",
            )
          }
        }
      }
      for way in app.ways("Send") {
        let (name, dispatch) = way
        app.handed.clear()
        app.failing = ""
        let _ = db.execute("DELETE FROM \"_InteractionEvent_\"", [])
        let _ = dispatch(ctx)
        check(
          "\{name}, stored",
          db
          .query("SELECT \"payload_json\" FROM \"_InteractionEvent_\"", [])
          .map(row => if row.get_at(0) is Some(Text(text)) { text } else { "" }),
        )
        check("\{name}, handed", app.handed.map(one => one.1))
        app.failing = "handler"
        app.said = srp_text(ctx)
        check(
          "\{name}, failed",
          dispatch(ctx).post_commit_phase.failures.map(one => {
            @debug.to_string(one)
          }),
        )
        if name != "event source" {
          app.failing = "action"
          let told = try dispatch(ctx) catch {
            err => @debug.to_string(err)
          } noraise {
            _ => ""
          }
          check("\{name}, refused", [told])
        }
      }
      app.failing = ""
      app.sink.clear()
      for way in app.ways("Tell") {
        let _ = (way.1)(ctx)
      }
      check("telemetry", app.sink.events().map(event => event.payload_json))
    }
    "\{found} secrets\n\{wrong.join("\n")}"
  })
  inspect(actual, content="480 secrets\n")
}

///|
/// Whoever reads what is kept of a payload could try all the values of a short secret if it were in it.
async test "a secret behind a relation makes no payload another one, under no name of the table" {
  let actual = rcl_on_both("snt_again", async fn(db) {
    let app = SrpApp::new(db, schema=snt_schema())
    let wrong : Array[String] = []
    for payload in snt_payloads(app.ctrl) {
      let (item, fields, kept) = payload
      let first = fields.stringify()
      let mut another_secret = first
      for secret in snt_told(first) {
        if !kept.contains(secret) {
          another_secret = another_secret.replace_all(
            old="<\{secret}>",
            new="<another>",
          )
        }
      }
      for way in app.ways("Send") {
        let (name, dispatch) = way
        for
          it in [
            ("a secret", another_secret, "Applied, Replayed"),
            (
              "another field",
              first.replace_all(old="OPEN", new="CLOSED"),
              "Applied, PayloadMismatch",
            ),
          ] {
          let (what, second, expected) = it
          let told = srp_again(
            dispatch,
            "\{name} \{item} \{what}",
            Map([(item, rcl_text(first))]),
            Map([(item, rcl_text(second))]),
          )
          if told != expected {
            wrong.push("\{item}, \{name}, \{what}: \{told}")
          }
        }
      }
    }
    wrong.join("\n")
  })
  assert_eq(actual, "")
}

///|
async test "a secret behind a relation is read in an event under no name of the table" {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let ctrl = SrpApp::new(db, schema=snt_schema()).ctrl
  let wrong : Array[String] = []
  let mut refused = 0
  for name in snt_names {
    for end in snt_names {
      let path = "payload.\{name}.to_\{end}.pin"
      let told = try snt_schema(reads=path) catch {
        err => @debug.to_string(err).contains("is secret")
      } noraise {
        _ => false
      }
      if told {
        refused += 1
      }
      if told != snt_found(ctrl, name, "to_\{end}") {
        wrong.push("\{path}: \{told}")
      }
    }
  }
  db.close()
  inspect("\{refused} refused\n\{wrong.join("\n")}", content="80 refused\n")
}

///|
fn snt_relation(
  name : String,
  source : (String, String),
  target : (String, String),
) -> @core.Relation {
  @core.Relation::new(
    name=Some(name),
    source=source.0,
    source_property=source.1,
    target=target.0,
    target_property=target.1,
    cardinality=ManyToOne,
    properties=[
      @core.Property::string("key", nullable=true, sensitivity=Secret),
    ],
  )
}

///|
/// Names of one table may not each have a relation of the same property, so what is sent there is of
/// one relation. The first four names are of one table, the others of another.
test "no two relations of a table with one property compile" {
  let wrong : Array[String] = []
  for i, one in snt_names {
    for j, other in snt_names {
      let same_table = (i < 4) == (j < 4)
      for
        given in [
          (
            "two relations",
            [
              snt_relation("A", (one, "kept_in"), ("Vault", "a")),
              snt_relation("B", (other, "kept_in"), ("Vault", "b")),
            ],
            same_table,
          ),
          (
            "the end of one and the source of another",
            [
              snt_relation("A", ("Vault", "a"), (one, "kept_in")),
              snt_relation("B", (other, "kept_in"), ("Vault", "b")),
            ],
            same_table,
          ),
          // Of one name twice the relation is symmetric, and that is one end.
          (
            "both ends of one",
            [snt_relation("A", (one, "kept_in"), (other, "kept_in"))],
            same_table,
          ),
        ] {
        let (what, relations, refused) = given
        let told = try snt_schema(relations~) catch {
          @core.SchemaError::ConflictingDeclaration(detail~, ..) =>
            detail.contains("their rows are in one table")
          @core.SchemaError::DuplicateName(..)
          | @core.SchemaError::InvalidCardinality(..) => i == j
          err => raise err
        } noraise {
          _ => false
        }
        if told != refused {
          wrong.push("\{what}, \{one} and \{other}: refused \{told}")
        }
      }
    }
  }
  assert_eq(wrong, [])
}

///|
/// Under `link` stands the relation that leads to a record. No relation is called so, whichever name
/// it is declared on, at either end, and be it a view of one or a merge.
test "no end of a relation is called link" {
  let wrong : Array[String] = []
  for name in snt_names {
    let base = snt_relation("Base", (name, "kept_in"), ("Vault", "keeps"))
    let view = (source_property : String, target_property : String) => {
      @core.Relation::filtered(
        name="Linked",
        base_relation="Base",
        source=name,
        source_property~,
        target="Vault",
        target_property~,
        cardinality=ManyToOne,
        match_exp=@core.BoolExp::atom("key", IsNotNull),
      )
    }
    let merge = (source_property : String, target_property : String) => {
      @core.Relation::new(
        name=Some("Linked"),
        source=name,
        source_property~,
        target="Vault",
        target_property~,
        cardinality=ManyToOne,
        merged=Some(@core.MergedRelationSpec::new(input_relations=["Base"])),
      )
    }
    for
      given in [
        (
          "source_property",
          [snt_relation("Linked", (name, "link"), ("Vault", "a"))],
        ),
        (
          "target_property",
          [snt_relation("Linked", ("Vault", "a"), (name, "link"))],
        ),
        ("source_property", [base, view("link", "a")]),
        ("target_property", [base, view("a", "link")]),
        ("source_property", [base, merge("link", "a")]),
        ("target_property", [base, merge("a", "link")]),
      ] {
      let (end, relations) = given
      let told = try snt_schema(relations~) catch {
        @core.SchemaError::InvalidIdentifier(name="link", detail~, ..) => detail
        err => @debug.to_string(err)
      } noraise {
        _ => "compiles"
      }
      if !told.has_prefix(
          "the \{end} of the relation 'Linked' cannot be 'link'",
        ) {
        wrong.push("\{name}, \{end}: \{told}")
      }
    }
    // The other word for it is no name at all.
    let other = snt_relation("Linked", (name, "&"), ("Vault", "a"))
    let _ = snt_schema(relations=[other]) catch {
      @core.SchemaError::InvalidIdentifier(name="&", ..) => continue
      err => raise err
    }
    wrong.push("\{name}: & compiles")
  }
  assert_eq(wrong, [])
}

///|
/// A column that is called `link` is a column like others, stored and sent as it is, whatever is in
/// it. The columns of the relation are under `&` then.
async test "a column called link is what it is of the entity" {
  let told : Array[String] = []
  for name in ["Card", "OpenCard", "FirstCard"] {
    let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
    let app = SrpApp::new(
      db,
      schema=snt_schema(
        relations=[snt_relation("Kept", ("Vault", "keeps"), (name, "kept_in"))],
        of_card=[@core.Property::json("link", nullable=true)],
      ),
    )
    let column = "{\"key\":\"<column>\"}"
    let _ = app.ctrl.dispatch_event_source(
      "Send",
      @runtime.InteractionContext::new(
        payload=Map([
          (
            "Vault",
            rcl_text(
              "{\"keeps\":{\"link\":\{column},\"&\":{\"key\":\"<hidden>\",\"open\":\"<open>\"}}}",
            ),
          ),
        ]),
      ),
    )
    let _ = app.ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "Card",
        Map([("open", rcl_text("y")), ("link", rcl_text(column))]),
      )
    let read = app.ctrl
      .find_records(name)
      .map(row => {
        if row.get("link") is Some(Text(text)) {
          snt_told(text).join(", ")
        } else {
          "nothing"
        }
      })
    told.push(
      "\{name}: sent \{snt_told(app.handed[0].1).join(", ")}; read \{read.join(", ")}",
    )
    db.close()
  }
  assert_eq(told, [
    "Card: sent open, column; read column", "OpenCard: sent open, column; read column",
    "FirstCard: sent open, column; read column",
  ])
}
