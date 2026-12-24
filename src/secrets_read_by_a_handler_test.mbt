// What a function of the application reads of a secret through the context it is given is not told
// in an error it raises, whichever function it is, whichever read and whoever is told. The secrets
// are in rows that the dispatch neither writes nor gets, so nothing but the read knows of them.

///|
let srh_reads : Array[String] = [
  "rows", "one", "page", "cursor", "cursor by a path", "relations", "related", "highest",
  "group",
]

///|
/// What the read gives, as a text. Each text has one of the two secrets.
async fn srh_read(
  reader : &@runtime.RecordReader,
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
) -> Unit raise Error {
  if self.at == place {
    let text = srh_read(reader, self.how)
    self.had = srh_tells(text)
    (self.raises)(text)
  }
}

///|
fn srh_tells(text : String) -> Bool {
  text.contains("PIN-7319") || text.contains("CODE-4242")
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
  )
  let ctrl = managed.controller
  ctrl.register_condition("may", async fn(ctx) {
    asked.here("condition", ctx)
    true
  })
  ctrl.register_action("Put", async fn(ctx, _given) {
    asked.here("action", ctx)
    ignore(ctx.create_fact("Note", Map([("text", css_text("n"))])))
  })
  for name in ["Put", "Look", "Tell"] {
    ctrl.register_after_dispatch(name, async fn(ctx) {
      asked.here("after_dispatch", ctx)
      Map([])
    })
  }
  ctrl.register_transactional_audit_callback(async fn(ctx) {
    asked.here("audit", ctx)
  })
  ctrl.register_post_commit("Put", async fn(ctx) {
    asked.here("post_commit", ctx)
    None
  })
  ctrl.register_side_effect_handler("effect", async fn(ctx, _event) {
    asked.here("side effect", ctx)
    None
  })
  managed.setup()
  let writer = ctrl.test_writer(@test_support.TestCap::mint())
  for i in [0L, 1L] {
    let owner = writer.create_fact("Owner", Map([("name", css_text("o"))]))
    let vault = writer.create_fact(
      "Vault",
      Map([("pin", css_text("PIN-7319")), ("open", css_int(i))]),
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
          asked.here("body", scope)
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
