// The inputs of what is merged are rows of one table, so a mark on a column of
// it, `Secret`, `Pii` or `ExternalBlobRef`, holds for the rows of every input,
// whether it is declared on what merges them or on an input, and whether an
// input is a view or not.
//
// Every case runs on SQLite and on PostgreSQL.

///|
/// Where the columns are marked.
priv enum McmMarks {
  /// With the properties the inputs are said to have in common.
  Common
  /// With the own properties of what merges them.
  Merging
  /// On the input that rows are read of, `One`.
  Input
}

///|
fn mcm_text(name : String) -> @core.Property {
  @core.Property::string(name, nullable=true)
}

///|
/// `One` and `Two`, or the view `OneSeen` and `Two`, are merged into `Any`: two
/// entities, or two relations from `Person` to `Person`.
fn mcm_schema(
  marks : McmMarks,
  relations~ : Bool,
  with_view~ : Bool,
  more~ : Array[@core.Interaction] = [],
) -> @core.Schema raise Error {
  let marked = [
    @core.Property::string("who", nullable=true),
    @core.Property::string("token", nullable=true, sensitivity=Secret),
    @core.Property::string(
      "mail",
      nullable=true,
      sensitivity=Pii(subject_kind="User", subject_key_path="who"),
    ),
    @core.Property::string(
      "body",
      nullable=true,
      storage_mode=ExternalBlobRef(max_inline_bytes=4),
    ),
  ]
  let plain = marked.map(property => mcm_text(property.name))
  let one = if marks is Input { marked } else { plain }
  let own = if marks is Merging { marked } else { [] }
  let common = if marks is Common { marked } else { [mcm_text("who")] }
  let inputs = [if with_view { "OneSeen" } else { "One" }, "Two"]
  let seen = @core.BoolExp::atom("who", IsNotNull)
  let get = fn(name : String) {
    @core.Interaction::new(
      name="Get" + name,
      action=@core.Action::new("Get" + name, kind=Get),
      data=Some(@core.Data::new(name)),
      visibility=Public,
    )
  }
  let entities = [@core.Entity::new("Person", properties=[mcm_text("name")])]
  let links : Array[@core.Relation] = []
  if relations {
    let link = fn(
      name : String,
      properties : Array[@core.Property],
      merged : @core.MergedRelationSpec?,
    ) {
      @core.Relation::new(
        name=Some(name),
        source="Person",
        source_property="to_" + name.to_lower(),
        target="Person",
        target_property="from_" + name.to_lower(),
        cardinality=ManyToMany,
        properties~,
        merged~,
      )
    }
    links.push(link("One", one, None))
    links.push(link("Two", plain, None))
    links.push(
      @core.Relation::filtered(
        name="OneSeen",
        base_relation="One",
        source="Person",
        source_property="to_seen",
        target="Person",
        target_property="from_seen",
        cardinality=ManyToMany,
        match_exp=seen,
      ),
    )
    links.push(
      link(
        "Any",
        own,
        Some(
          @core.MergedRelationSpec::new(
            input_relations=inputs,
            common_properties=common,
          ),
        ),
      ),
    )
  } else {
    entities.push(@core.Entity::new("One", properties=one))
    entities.push(@core.Entity::new("Two", properties=plain))
    entities.push(
      @core.Entity::filtered("OneSeen", base_entity="One", match_exp=seen),
    )
    entities.push(
      @core.Entity::new(
        "Any",
        properties=own,
        merged=Some(
          @core.MergedEntitySpec::new(
            input_entities=inputs,
            common_properties=common,
          ),
        ),
      ),
    )
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "mcm",
      entities~,
      relations=links,
      interactions=[..["One", "OneSeen", "Two", "Any"].map(get), ..more],
      outboxes=[
        @core.OutboxSpec::new(name="tell", topic="t", source_record="One"),
      ],
    ),
  ])
}

///|
/// Makes the database refuse a row of `One` and `Two` whose `who` is `bad`, and say its `token`.
async fn mcm_refuse_bad(driver : &@driver.DatabaseDriver) -> Unit {
  let on_pg = driver.dialect() is Postgres
  let tables = driver.query(
    if on_pg {
      "SELECT table_name FROM information_schema.columns WHERE table_schema = 'public' AND column_name = 'token'"
    } else {
      "SELECT m.name FROM sqlite_master m, pragma_table_info(m.name) c WHERE m.type = 'table' AND c.name = 'token'"
    },
    [],
  )
  guard tables is [row] && row.get_at(0) is Some(Text(table)) else {
    fail("not one table with a token")
  }
  let statements = if on_pg {
    [
      "CREATE FUNCTION refuse_bad() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'refused %', NEW.token; END $$",
      "CREATE TRIGGER refuse_bad BEFORE INSERT ON \"\{table}\" FOR EACH ROW WHEN (NEW.who = 'bad') EXECUTE FUNCTION refuse_bad()",
    ]
  } else {
    [
      "CREATE TRIGGER refuse_bad BEFORE INSERT ON \"\{table}\" WHEN NEW.who = 'bad' BEGIN SELECT RAISE(ABORT, 'refused ' || NEW.token); END",
    ]
  }
  for sql in statements {
    let _ = driver.execute(sql, [])
  }
}

///|
/// What is wrong with how the rows of `One` and `Two` are treated.
async fn mcm_faults(
  driver : &@driver.DatabaseDriver,
  marks : McmMarks,
  relations~ : Bool,
  with_view~ : Bool,
) -> Array[String] {
  let faults : Array[String] = []
  let blobs = @storage.InMemoryBlobStore::new()
  let ctrl = @axiom.new_managed_controller(
      mcm_schema(marks, relations~, with_view~),
      driver,
      blob_store=Some(blobs),
    ).controller
  ctrl.setup()
  let writer = ctrl.test_writer(@test_support.TestCap::mint())
  let text = fn(value : String) { @driver.SqlValue::Text(value) }
  for name in ["a", "b"] {
    let _ = writer.create_fact("Person", Map([("id", text(name))]))
  }
  for name in ["One", "Two"] {
    let row = Map([
      ("who", text("u1")),
      ("token", text("hushhush")),
      ("mail", text("u1@mail")),
      ("body", text("a long text")),
    ])
    if relations {
      let _ = writer.create_relation(name, "a", "b", properties=row)
    } else {
      let _ = writer.create_fact(name, row)
    }
  }
  mcm_refuse_bad(driver)
  for name in ["One", "Two"] {
    // The error of the database tells what was to be written
    let row = Map([("who", text("bad")), ("token", text("hushhush"))])
    let told = try {
      if relations {
        let _ = writer.create_relation(name, "b", "a", properties=row)
      } else {
        let _ = writer.create_fact(name, row)
      }
      "no error"
    } catch {
      err => @debug.to_string(err)
    }
    if told.contains("hushhush") {
      faults.push("the error of a write of \{name} tells the secret")
    } else if !told.contains("refused [REDACTED]") {
      fail("\{name}: \{told}")
    }
  }
  for name in ["One", "OneSeen", "Two", "Any"] {
    // The error tells what was read of a row
    let told = try {
      let _ : @runtime.BusinessTransactionResult[Unit] = ctrl.run_in_business_transaction(
        @runtime.BusinessTransactionOptions::new(name="mcm"),
        async fn(scope) -> Unit {
          let rows = if relations {
            scope.find_relations(name)
          } else {
            scope.find_records(name)
          }
          guard rows is [row, ..] && row.get("token") is Some(Text(token)) else {
            fail("no row of \{name}")
          }
          raise @runtime.RuntimeError::ActionFailed(
            interaction="mcm",
            message="read \{token}",
          )
        },
      )
      "no error"
    } catch {
      @runtime.RuntimeError::ActionFailed(message~, ..) => message
      err => raise err
    }
    if told.contains("hushhush") {
      faults.push("the error after a read of \{name} tells the secret")
    } else if told != "read [REDACTED]" {
      fail("\{name}: \{told}")
    }
  }
  if blobs.put_count() != 2 {
    faults.push("\{blobs.put_count()} texts of 2 are kept outside")
  }
  for name in ["One", "OneSeen", "Two", "Any"] {
    let read = ctrl.dispatch("Get" + name, @runtime.InteractionContext::new())
    if @debug.to_string(read.data).contains("hushhush") {
      faults.push("a Get of \{name} shows the secret")
    }
    let asked = try {
      let _ = ctrl.dispatch(
        "Get" + name,
        @runtime.InteractionContext::new(),
        options=@runtime.DispatchOptions::new(
          query=Some(
            @runtime.GetQueryOptions::new(
              match_exp=Some(StartsWith("token", "h")),
            ),
          ),
        ),
      )
      true
    } catch {
      @runtime.RuntimeError::AdmissionDenied(..) => false
      err => raise err
    }
    if asked {
      faults.push("a Get of \{name} may ask for the secret")
    }
  }
  let told = driver.query("SELECT \"payload_json\" FROM \"_Outbox_\"", [])
  assert_eq(told.length(), 1)
  if @debug.to_string(told).contains("hushhush") {
    faults.push("the outbox tells the secret")
  }
  let _ = ctrl.erase_subject("User", "u1", Pseudonymize("gone"))
  let names = if marks is Input { ["One"] } else { ["One", "Two"] }
  for name in names {
    let rows = if relations {
      ctrl.find_relations(name)
    } else {
      ctrl.find_records(name)
    }
    assert_eq(rows.length(), 1)
    if rows[0].get("mail") is Some(Text("u1@mail")) {
      faults.push("the erasure of the subject leaves the row of \{name}")
    }
  }
  faults
}

///|
async fn mcm_check(
  relations~ : Bool,
  run : async (async (&@driver.DatabaseDriver) -> Unit) -> Unit,
) -> Unit {
  let found : Array[String] = []
  for
    marks in [
      (Common, "in common"),
      (Merging, "on what merges"),
      (Input, "on an input"),
    ] {
    for with_view in [false, true] {
      run(async fn(driver) {
        for fault in mcm_faults(driver, marks.0, relations~, with_view~) {
          found.push("marked \{marks.1}, with a view \{with_view}: \{fault}")
        }
      })
    }
  }
  assert_eq(found, [])
}

///|
async test "a mark on a column of merged entities holds for every input (SQLite)" {
  mcm_check(relations=false, async fn(run) {
    run(@driver.SqliteDriver::open_memory())
  })
}

///|
async test "a mark on a column of merged entities holds for every input (PostgreSQL)" {
  mcm_check(relations=false, async fn(run) {
    @driver.with_isolated_pg_db("merged_marks", async fn(driver) { run(driver) })
  })
}

///|
async test "a mark on a column of merged relations holds for every input (SQLite)" {
  mcm_check(relations=true, async fn(run) {
    run(@driver.SqliteDriver::open_memory())
  })
}

///|
async test "a mark on a column of merged relations holds for every input (PostgreSQL)" {
  mcm_check(relations=true, async fn(run) {
    @driver.with_isolated_pg_db("merged_marks", async fn(driver) { run(driver) })
  })
}
