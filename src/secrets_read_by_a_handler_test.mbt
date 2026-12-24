// What a function of the application reads of a secret through the context it is given is not told
// in an error it raises, whichever function it is, whichever read and whoever is told. The secrets
// are in rows that the dispatch neither writes nor gets, so nothing but the read knows of them.

///|
let srh_reads : Array[String] = [
  "rows", "one", "page", "cursor", "cursor by a path", "relations", "related", "highest",
  "group", "content elsewhere", "bytes elsewhere",
]

///|
/// `read_external_blob` of the context.
priv struct SrhContent {
  read : async (@storage.ExternalBlobDescriptor) -> Bytes raise @storage.ExternalBlobReadError
}

///|
/// The text that the column of the vault keeps elsewhere.
async fn SrhContent::text(
  self : SrhContent,
  vault : @storage.Record?,
  column : String,
) -> String raise Error {
  let kept = match vault.unwrap().get(column) {
    Some(Text(text)) => text
    Some(Bytes(bytes)) => @utf8.decode(bytes)
    _ => fail("nothing in \{column}")
  }
  guard @storage.ExternalBlobDescriptor::parse(kept) is Some(descriptor) else {
    fail("\{column} is not kept elsewhere")
  }
  @utf8.decode((self.read)(descriptor))
}

///|
/// What the read gives, as a text. Each text has one of the two secrets.
async fn srh_read(
  reader : &@runtime.RecordReader,
  content : SrhContent,
  how : String,
) -> String raise Error {
  let related = @storage.AttributeQuery::Tree(fields=["id"], relations=[
    @storage.RelationQuery::new("vaults"),
  ])
  let page = (query, order_by, page) => {
    reader.find_page(
      "Vault",
      match_exp=All,
      query~,
      order_by~,
      page~,
      include_total=false,
    )
  }
  let grouped = async fn(request) {
    @debug.to_string(reader.aggregate("Vault", request))
  }
  match how {
    "rows" =>
      @debug.to_string(reader.find_records("Vault", match_exp=All, query=All))
    "one" => @debug.to_string(reader.find_one("Vault", All, query=All))
    "page" => @debug.to_string(page(All, [], Offset(limit=5, offset=0)).items)
    // The rows of the page are without the column they are ordered by.
    "cursor" =>
      @debug.to_string(
        page(
          Fields(["id"]),
          [@storage.OrderBy::desc("open"), @storage.OrderBy::asc("pin")],
          Keyset(limit=1, cursor=None),
        ),
      )
    "relations" =>
      @debug.to_string(
        reader.find_relations("Keeps", source_id=None, target_id=None),
      )
    "related" =>
      @debug.to_string(
        reader.find_records("Owner", match_exp=All, query=related),
      )
    // As above, by a column of the row that a relation leads to.
    "cursor by a path" =>
      @debug.to_string(
        reader.find_page(
          "Owner",
          match_exp=All,
          query=Fields(["id"]),
          order_by=[@storage.OrderBy::asc("first.pin")],
          page=Keyset(limit=1, cursor=None),
          include_total=false,
        ),
      )
    "content elsewhere" =>
      content.text(reader.find_one("Vault", All, query=All), "paper")
    "bytes elsewhere" =>
      content.text(reader.find_one("Vault", All, query=All), "scan")
    "highest" =>
      grouped(
        @storage.AggregateRequest::new(metrics=[
          @storage.AggregateMetric::max("top", "pin"),
        ]),
      )
    _ =>
      grouped(
        @storage.AggregateRequest::new(group_by=["pin"], metrics=[
          @storage.AggregateMetric::count_all(),
        ]),
      )
  }
}

///|
/// Which function reads and fails, by which read, with what; and whether the read had a secret.
priv struct SrhAsked {
  mut at : String
  mut how : String
  mut raises : (String) -> Unit raise
  mut had : Bool
}

///|
async fn SrhAsked::here(
  self : SrhAsked,
  place : String,
  reader : &@runtime.RecordReader,
  content : SrhContent,
) -> Unit raise Error {
  if self.at == place {
    let text = srh_read(reader, content, self.how)
    self.had = srh_tells(text)
    (self.raises)(text)
  }
}

///|
fn srh_tells(text : String) -> Bool {
  ["PIN-7319", "CODE-4242", "PAPER-5151", "SCAN-6262"].any(secret => {
    text.contains(secret)
  })
}

///|
async fn srh_app(
  db : &@driver.DatabaseDriver,
  asked : SrhAsked,
) -> @axiom.ManagedRuntime raise Error {
  let secret = name => {
    @core.Property::string(name, nullable=true, sensitivity=Secret)
  }
  let conditions = Some(
    @core.Conditions::single(
      @core.Condition::new("may", handler_name=Some("may")),
    ),
  )
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "srh",
      entities=[
        @core.Entity::new("Job", properties=[
          @core.Property::int("due_at", nullable=true),
        ]),
        @core.Entity::new("Owner", properties=[@core.Property::string("name")]),
        @core.Entity::new("Vault", properties=[
          secret("pin"),
          @core.Property::string(
            "paper",
            nullable=true,
            sensitivity=Secret,
            storage_mode=ExternalBlobRef(max_inline_bytes=8),
          ),
          @core.Property::bytes(
            "scan",
            nullable=true,
            sensitivity=Secret,
            storage_mode=ExternalBlobRef(max_inline_bytes=8),
          ),
          @core.Property::int("open", nullable=true),
        ]),
        @core.Entity::new("Note", properties=[@core.Property::string("text")]),
      ],
      relations=[
        @core.Relation::new(
          name=Some("Keeps"),
          source="Owner",
          source_property="vaults",
          target="Vault",
          target_property="owners",
          cardinality=ManyToMany,
          properties=[secret("code")],
        ),
        @core.Relation::new(
          name=Some("KeepsFirst"),
          source="Owner",
          source_property="first",
          target="Vault",
          target_property="first_of",
          cardinality=ManyToOne,
        ),
      ],
      interactions=[
        @core.Interaction::new(
          name="Put",
          visibility=Public,
          action=@core.Action::new("Put"),
          conditions~,
          persistence=TransactionalAudit(
            capture_result_ids=true,
            retention_ttl_ms=None,
          ),
        ),
        @core.Interaction::new(
          name="Look",
          visibility=Public,
          action=@core.Action::new("Look", kind=Get),
          data=Some(@core.Data::new("Note")),
          conditions~,
        ),
      ],
      event_sources=[@core.EventSource::new("Tell", "Note")],
      side_effects=[
        @core.RecordMutationSideEffect::new(
          name="effect",
          record_name="Note",
          handler_name="effect",
        ),
      ],
      scheduled_triggers=[
        @core.ScheduledTriggerSpec::new(
          name="due",
          host_entity="Job",
          due_at_property="due_at",
          target_interaction=Some("Put"),
        ),
      ],
    ),
  ])
  let managed = @axiom.new_managed_controller(
    schema,
    db,
    clock=@runtime.ManualClock::new(initial_ms=1000L),
    blob_store=Some(@storage.InMemoryBlobStore::new()),
  )
  let ctrl = managed.controller
  ctrl.register_condition("may", async fn(ctx) {
    asked.here("condition", ctx, { read: d => ctx.read_external_blob(d), })
    true
  })
  ctrl.register_action("Put", async fn(ctx, _given) {
    asked.here("action", ctx, { read: d => ctx.read_external_blob(d), })
    ignore(ctx.create_fact("Note", Map([("text", css_text("n"))])))
  })
  for name in ["Put", "Look", "Tell"] {
    ctrl.register_after_dispatch(name, async fn(ctx) {
      asked.here("after_dispatch", ctx, {
        read: d => ctx.read_external_blob(d),
      })
      Map([])
    })
  }
  ctrl.register_transactional_audit_callback(async fn(ctx) {
    asked.here("audit", ctx, { read: d => ctx.read_external_blob(d), })
  })
  ctrl.register_post_commit("Put", async fn(ctx) {
    asked.here("post_commit", ctx, { read: d => ctx.read_external_blob(d), })
    None
  })
  ctrl.register_side_effect_handler("effect", async fn(ctx, _event) {
    asked.here("side effect", ctx, { read: d => ctx.read_external_blob(d), })
    None
  })
  managed.setup()
  let writer = ctrl.test_writer(@test_support.TestCap::mint())
  for i in [0L, 1L] {
    let owner = writer.create_fact("Owner", Map([("name", css_text("o"))]))
    let vault = writer.create_fact(
      "Vault",
      Map([
        ("pin", css_text("PIN-7319")),
        ("open", css_int(i)),
        ("paper", css_text("a paper, PAPER-5151")),
        ("scan", Bytes(b"a scan, SCAN-6262")),
      ]),
    )
    let ends = (owner.id().unwrap(), vault.id().unwrap())
    ignore(
      writer.create_relation(
        "Keeps",
        ends.0,
        ends.1,
        properties=Map([("code", css_text("CODE-4242"))]),
      ),
    )
    ignore(writer.create_relation("KeepsFirst", ends.0, ends.1))
  }
  managed
}

///|
/// Each who is told of a failure: where the function that fails is, and the text of what is told.
fn srh_told(
  managed : @axiom.ManagedRuntime,
  db : &@driver.DatabaseDriver,
  asked : SrhAsked,
) -> Array[(String, String, async () -> String raise Error)] {
  let ctrl = managed.controller
  let ctx = @runtime.InteractionContext::new()
  let options = (
    on_dispatch_error : @runtime.BusinessTransactionOnDispatchError,
  ) => @runtime.BusinessTransactionOptions::new(on_dispatch_error~)
  let raised = async fn(run : async () -> Unit raise Error) -> String {
    run() catch {
      err => return @debug.to_string(err)
    }
    "nothing raised"
  }
  let put = async fn() {
    raised(async fn() { ignore(ctrl.dispatch("Put", ctx)) })
  }
  let committed = async fn() {
    let result = ctrl.dispatch("Put", ctx)
    @debug.to_string((result.post_commit_phase, result.side_effect_results))
  }
  let transaction = async fn() {
    raised(async fn() {
      ignore(
        ctrl.run_in_business_transaction(options(Abort), async fn(scope) {
          ignore(scope.dispatch("Put", ctx))
        }),
      )
    })
  }
  let going_on = async fn() {
    let said = Ref("")
    ignore(
      ctrl.run_in_business_transaction(options(Continue), async fn(scope) {
        said.val = @debug.to_string(scope.dispatch("Put", ctx).error)
      }),
    )
    said.val
  }
  let body = async fn() {
    raised(async fn() {
      ignore(
        ctrl.run_in_business_transaction(options(Abort), async fn(scope) {
          asked.here("body", scope, { read: d => scope.read_external_blob(d), })
        }),
      )
    })
  }
  let get = async fn() {
    raised(async fn() { ignore(ctrl.dispatch("Look", ctx)) })
  }
  let source = async fn() {
    raised(async fn() { ignore(ctrl.dispatch_event_source("Tell", ctx)) })
  }
  let trigger = async fn() {
    let writer = ctrl.test_writer(@test_support.TestCap::mint())
    ignore(writer.delete_fact("Job", All))
    ignore(writer.create_fact("Job", Map([("due_at", css_int(500L))])))
    let drained = managed.drain_due_triggers(now_ms=Some(1000L))
    let kept = db
      .query(
        "SELECT \"last_error\" FROM \"_ScheduledTrigger_\" WHERE \"last_error\" IS NOT NULL",
        [],
      )
      .map(row => row.values)
    if kept.is_empty() {
      return "no last_error"
    }
    let failed = drained.map(one => {
      match one {
        FailedRetry(error~, ..) => error
        _ => "not failed"
      }
    })
    @debug.to_string((failed, kept))
  }
  [
    ("condition", "dispatch", put),
    ("condition", "Get", get),
    ("condition", "trigger", trigger),
    ("action", "dispatch", put),
    ("action", "trigger", trigger),
    ("after_dispatch", "dispatch", put),
    ("after_dispatch", "Get", get),
    ("after_dispatch", "event source", source),
    ("after_dispatch", "business transaction", transaction),
    ("after_dispatch", "business transaction that goes on", going_on),
    ("after_dispatch", "trigger", trigger),
    ("audit", "dispatch", put),
    ("audit", "business transaction", transaction),
    ("audit", "trigger", trigger),
    ("body", "business transaction", body),
    ("post_commit", "report", committed),
    ("side effect", "report", committed),
  ]
}

///|
/// One line for each who is told: what of `cells` it is told with the secret.
async fn srh_table(
  db : &@driver.DatabaseDriver,
  cells : Array[(String, String, (String) -> Unit raise)],
) -> String raise Error {
  let asked : SrhAsked = { at: "", how: "", raises: _ => (), had: false, }
  let managed = srh_app(db, asked)
  let lines = []
  for one in srh_told(managed, db, asked) {
    let (place, told, run) = one
    let with_it = []
    for cell in cells {
      let (name, how, raises) = cell
      asked.at = place
      asked.how = how
      asked.raises = raises
      asked.had = false
      let text = run()
      asked.at = ""
      if !asked.had {
        with_it.push("\{name} (read nothing: \{text})")
      } else if srh_tells(text) {
        with_it.push(name)
      } else if !text.contains("[REDACTED]") {
        with_it.push("\{name} (not the text)")
      }
    }
    let with_it = if with_it.is_empty() {
      "nothing"
    } else {
      with_it.join(", ")
    }
    lines.push("\{place}, \{told}: \{with_it}")
  }
  "\n" + lines.join("\n")
}

///|
let srh_nothing : String =
  #|
  #|condition, dispatch: nothing
  #|condition, Get: nothing
  #|condition, trigger: nothing
  #|action, dispatch: nothing
  #|action, trigger: nothing
  #|after_dispatch, dispatch: nothing
  #|after_dispatch, Get: nothing
  #|after_dispatch, event source: nothing
  #|after_dispatch, business transaction: nothing
  #|after_dispatch, business transaction that goes on: nothing
  #|after_dispatch, trigger: nothing
  #|audit, dispatch: nothing
  #|audit, business transaction: nothing
  #|audit, trigger: nothing
  #|body, business transaction: nothing
  #|post_commit, report: nothing
  #|side effect, report: nothing

///|
async test "what a handler has read of a secret is not told, by whichever read" {
  css_on_both("srh_reads", async fn(db) {
    let cells = srh_reads.map(how => {
      let raises : (String) -> Unit raise = text => {
        raise @runtime.RuntimeError::ActionFailed(interaction="i", message=text)
      }
      (how, how, raises)
    })
    assert_eq(srh_table(db, cells), srh_nothing)
  })
}

///|
async test "what a handler has read of a secret is not told, in whichever error" {
  css_on_both("srh_errors", async fn(db) {
    let errors : Array[(String, (String) -> Unit raise)] = [
      (
        "of the kernel",
        text => {
          raise @runtime.RuntimeError::InvalidPayload(
            interaction="i",
            detail=text,
          )
        },
      ),
      (
        "of a driver",
        text => {
          raise @driver.DriverError::QueryFailed(sqlstate=None, message=text)
        },
      ),
      (
        "of an asynchronous computation",
        text => {
          raise @axiom.AsyncError::Driver(
            QueryFailed(sqlstate=None, message=text),
          )
        },
      ),
      (
        "of a store of blobs",
        text => raise @storage.ExternalBlobReadError::Store(InvalidQuery(text)),
      ),
    ]
    // What comes after the commit tells of these errors no more than which they are.
    let names_alone = errors.map(one => "\{one.0} (not the text)").join(", ")
    assert_eq(
      srh_table(db, errors.map(one => (one.0, "one", one.1))),
      srh_nothing.replace_all(
        old="report: nothing",
        new="report: \{names_alone}",
      ),
    )
  })
}

///|
/// The function told of deleted tasks has methods that read, beside the transaction itself.
async test "what a computation reads, and what is read as its tasks are deleted, is not told" {
  css_on_both("srh_tasks", async fn(db) {
    let config = @core.AsyncConfig::new()
    let elsewhere = @core.StorageMode::ExternalBlobRef(max_inline_bytes=8)
    let schema = @core.Schema::compile([
      @core.SchemaModule::new(
        "srt",
        entities=[
          @core.Entity::new("Vault", properties=[
            @core.Property::string("how", nullable=true),
            @core.Property::string("name", nullable=true),
            @core.Property::string("pin", nullable=true, sensitivity=Secret),
            @core.Property::string(
              "paper",
              nullable=true,
              sensitivity=Secret,
              storage_mode=elsewhere,
            ),
            @core.Property::string(
              "memo",
              nullable=true,
              storage_mode=elsewhere,
            ),
          ]),
        ],
        computation_bindings=[
          @core.ComputationBinding::new(
            id=Some("name"),
            target=Properties(record="Vault", properties=["name"]),
            spec=Custom(
              @core.CustomComputationSpec::new(
                name="name",
                async_config=Some(config),
              ),
            ),
          ),
        ],
      ),
    ])
    let ctrl = @runtime.Controller::new(
      schema,
      db,
      blob_store=Some(@storage.InMemoryBlobStore::new()),
    )
    let computing_fails = Ref(false)
    let engine = @async_computations.AsyncComputationEngine::new()
    engine.register(
      @async_computations.AsyncComputationDef::new(
        "name",
        Properties(record="Vault", properties=["name"]),
        config~,
        data_dep_sources=["Vault.how"],
        watched_properties=Map([("Vault", ["how"])]),
        resolve_target_ids=Some((_ctx, event) => [event.record_id]),
        compute=async fn(ctx, host_id) {
          if computing_fails.val {
            let vault = ctx.find_one("Vault", Eq("id", Text(host_id.unwrap())))
            let content : SrhContent = { read: d => ctx.read_external_blob(d), }
            fail(
              content.text(vault, "paper") + " " + content.text(vault, "memo"),
            )
          }
          Async(args=Json::null(), freshness_key=None)
        },
        async_return=(_ctx, _result, _args) => NoOp,
      ),
    )
    engine.attach(ctrl)
    ctrl.setup()
    let make = async fn() {
      ignore(
        ctrl
        .test_writer(@test_support.TestCap::mint())
        .create_fact(
          "Vault",
          Map([
            ("how", css_text("so")),
            ("pin", css_text("PIN-7319")),
            ("paper", css_text("a paper, PAPER-5151")),
            ("memo", css_text("a memo of no secret")),
          ]),
        ),
      )
    }
    make()
    computing_fails.val = true
    let of_a_computation = try {
      make()
      "none"
    } catch {
      err => @debug.to_string(err)
    }
    computing_fails.val = false
    assert_true(!srh_tells(of_a_computation))
    assert_true(of_a_computation.contains("[REDACTED] a memo of no secret"))
    let task = engine.list_tasks(db, "name")[0].id
    ignore(engine.complete_task_as_worker(db, "name", task, Json::null()))
    ignore(engine.handle_async_return(ctrl, "name", task))
    let raisers : Array[(String) -> Unit raise] = [
      text => {
        raise @driver.DriverError::QueryFailed(sqlstate=None, message=text)
      },
      text => fail(text),
    ]
    for raises in raisers {
      let failures = try {
        ignore(
          engine.cleanup_async_tasks(
            ctrl,
            on_tasks_deleted=Some(async fn(ctx) {
              let content : SrhContent = {
                read: d => ctx.read_external_blob(d),
              }
              let vault = ctx.find_one("Vault", All)
              let paper = content.text(vault, "paper")
              assert_eq(paper, "a paper, PAPER-5151")
              raises(
                "\{@debug.to_string(vault)} \{paper} \{content.text(vault, "memo")}",
              )
            }),
          ),
        )
        "none"
      } catch {
        err => @debug.to_string(err)
      }
      assert_true(!srh_tells(failures))
      assert_true(failures.contains("[REDACTED] a memo of no secret"))
    }
  })
}

///|
/// The descriptor is given to the function, which has read no row: the row is one that the dispatch
/// has written.
async test "the content of a row that the dispatch has written itself is not told" {
  css_on_both("srh_written", async fn(db) {
    let elsewhere = @core.StorageMode::ExternalBlobRef(max_inline_bytes=8)
    let schema = @core.Schema::compile([
      @core.SchemaModule::new(
        "srw",
        entities=[
          @core.Entity::new("Vault", properties=[
            @core.Property::string(
              "paper",
              nullable=true,
              sensitivity=Secret,
              storage_mode=elsewhere,
            ),
            @core.Property::string(
              "memo",
              nullable=true,
              storage_mode=elsewhere,
            ),
          ]),
        ],
        interactions=[
          @core.Interaction::new(
            name="Put",
            visibility=Public,
            action=@core.Action::new("Put"),
          ),
        ],
      ),
    ])
    let managed = @axiom.new_managed_controller(
      schema,
      db,
      blob_store=Some(@storage.InMemoryBlobStore::new()),
    )
    let ctrl = managed.controller
    let place = Ref("")
    ctrl.register_action("Put", async fn(ctx, _given) {
      let vault = ctx.create_fact(
        "Vault",
        Map([
          ("paper", css_text("a paper, PAPER-5151")),
          ("memo", css_text("a memo of no secret")),
        ]),
      )
      if place.val == "action" {
        let content : SrhContent = { read: d => ctx.read_external_blob(d), }
        let paper = content.text(Some(vault), "paper")
        fail("\{paper} \{content.text(Some(vault), "memo")}")
      }
    })
    ctrl.register_after_dispatch("Put", async fn(ctx) {
      if place.val == "after_dispatch" {
        let content : SrhContent = { read: d => ctx.read_external_blob(d), }
        let vault = ctx.mutations
          .iter()
          .find_first(event => event.record_name == "Vault")
        let paper = content.text(vault.unwrap().record, "paper")
        assert_eq(paper, "a paper, PAPER-5151")
        fail("\{paper} \{content.text(vault.unwrap().record, "memo")}")
      }
      Map([])
    })
    managed.setup()
    for at in ["action", "after_dispatch"] {
      place.val = at
      let told = try {
        ignore(ctrl.dispatch("Put", @runtime.InteractionContext::new()))
        "none"
      } catch {
        err => @debug.to_string(err)
      }
      assert_true(!srh_tells(told))
      assert_true(told.contains("[REDACTED] a memo of no secret"))
    }
  })
}
