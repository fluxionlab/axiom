// Two computations that share an id would share state and timers in any
// controller that builds only one of them, where nothing compares the two. Such
// a schema does not compile. With ids that differ, controllers that each build
// one of the computations keep them apart.
//
// Every scenario runs on SQLite and on PostgreSQL. A schema that does compile
// goes through the whole scenario, whatever its ids are.

///|
/// `average_id` averages `Item.v`. An asynchronous computation is declared on
/// the column `Acct.name` without an id.
fn cis_average_schema(
  average_id : String,
) -> @core.Schema raise @core.SchemaError {
  @core.Schema::compile([
    @core.SchemaModule::new(
      "cis_average",
      entities=[
        @core.Entity::new("Item", properties=[@core.Property::float("v")]),
        @core.Entity::new("Acct", properties=[
          @core.Property::string("name", nullable=true),
        ]),
      ],
      dictionaries=[@core.RealDictionary::new("avg", @core.ScalarType::Float)],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some(average_id),
          target=@core.BindingTarget::Global("avg"),
          spec=@core.ComputationSpec::Average(
            @core.AverageSpec::new(record_name="Item", value_field="v"),
          ),
        ),
        @core.ComputationBinding::new(
          target=@core.BindingTarget::Property(record="Acct", property="name"),
          spec=@core.ComputationSpec::Custom(
            @core.CustomComputationSpec::new(
              name="name_async",
              async_config=Some(
                @core.AsyncConfig::new(task_record_name="_AsyncTask_name"),
              ),
            ),
          ),
        ),
      ],
    ),
  ])
}

///|
/// The computation on `Acct.name`. What comes back from its task looks at the
/// average kept under its own id and replaces it if there is one; `seen` gets
/// what it found.
fn cis_engine(
  seen : Array[@driver.SqlValue?],
) -> @axiom.AsyncComputationEngine raise Error {
  let engine = @axiom.AsyncComputationEngine::new()
  engine.register(
    @axiom.AsyncComputationDef::new(
      "name_def",
      @runtime.ComputationTarget::Property(entity="Acct", property="name"),
      config=@core.AsyncConfig::new(task_record_name="_AsyncTask_name"),
      skip_setup_init=Some(true),
      compute=fn(_ctx, _id) {
        @axiom.AsyncComputeOutcome::Async(
          args=Json::object(Map([])),
          freshness_key=None,
        )
      },
      async_return=async fn(rc, _args, _result) {
        let slot = @storage.InternalStateSlot::Average(host_id=None)
        let now = rc.comp_ctx.get_internal_state(slot)
        seen.push(now)
        if now is Some(_) {
          css_overwrite(
            rc.comp_ctx,
            slot,
            css_text("{\"sum\":1000,\"count\":1}"),
          )
        }
        @axiom.AsyncReturnApplyResult::NoOp
      },
    ),
  )
  engine
}

///|
/// A task of the asynchronous computation returns through a controller that
/// builds the average only, between two facts the average is of. The average
/// after them, and what the return found; `None` when the schema does not
/// compile.
async fn cis_average_after_return(
  driver : &@driver.DatabaseDriver,
  average_id : String,
) -> (@driver.SqlValue?, Array[@driver.SqlValue?])? raise Error {
  let schema = cis_average_schema(average_id) catch {
    DuplicateName(kind="ComputationBinding", ..) => return None
    e => raise e
  }
  // The database and the task come from a schema whose ids are distinct.
  let first_schema = cis_average_schema("average")
  let first = @runtime.Controller::new(
    first_schema,
    driver,
    registry=@computations.builtin_computation_registry(first_schema),
  )
  let engine = cis_engine([])
  engine.attach(first)
  first.setup()
  let _ = first
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Acct", Map([]))
  guard engine.list_tasks(driver, "name_def") is [task] else {
    fail("one task was expected")
  }
  let average_only = @runtime.ComputationRegistry::new()
  average_only.register_binding_factory("Average", fn(id, target, binding) {
    guard binding.spec is @core.ComputationSpec::Average(spec) else {
      abort("not an average")
    }
    @computations.AverageHandle::new(id, target, spec, schema=Some(schema))
  })
  let second = @runtime.Controller::new(schema, driver, registry=average_only)
  let writer = second.test_writer(@test_support.TestCap::mint())
  let _ = writer.create_fact("Item", Map([("v", Float(4.0))]))
  let _ = engine.complete_task_as_worker(
    driver,
    "name_def",
    task.id,
    Json::string("r"),
  )
  let seen = []
  let _ = cis_engine(seen).handle_async_return(second, "name_def", task.id)
  let _ = writer.create_fact("Item", Map([("v", Float(6.0))]))
  Some((second.get_global_value("avg"), seen))
}

///|
async test "an asynchronous return reaches no state of another computation, whichever controller takes it" {
  css_on_both("cis_average", async fn(driver) {
    assert_eq(
      cis_average_after_return(driver, "average"),
      Some((Some(Float(5.0)), [None])),
    )
  })
  css_on_both("cis_average_same", async fn(driver) {
    assert_eq(cis_average_after_return(driver, "Acct.name"), None)
  })
}

///|
/// `made_id` is the id of a computation on the entity `Made`; one without an id
/// is on the column `Acct.name`.
fn cis_timer_schema(made_id : String) -> @core.Schema raise @core.SchemaError {
  let binding = fn(id : String?, target : @core.BindingTarget, name : String) {
    @core.ComputationBinding::new(
      id~,
      target~,
      spec=@core.ComputationSpec::Custom(
        @core.CustomComputationSpec::new(name~, event_deps=[
          @core.EventDepSpec::new(
            "cmd",
            "CtCmd",
            mutation_type=@core.MutationEventKind::Create,
          ),
        ]),
      ),
    )
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "cis_timer",
      entities=[
        @core.Entity::new("CtCmd", properties=[
          @core.Property::string("mode"),
          @core.Property::string("host"),
        ]),
        @core.Entity::new("Acct", properties=[
          @core.Property::string("name", nullable=true),
        ]),
        @core.Entity::new("Made", properties=[
          @core.Property::string("p", nullable=true),
        ]),
      ],
      computation_bindings=[
        binding(Some(made_id), Entity("Made"), "made"),
        binding(None, Property(record="Acct", property="name"), "name"),
      ],
    ),
  ])
}

///|
/// Two controllers on one database, each building one of the two computations.
/// Each computation counts a command and sets a timer of the same name on the
/// same host. The counts, and the owner and due time of the timers that wait;
/// `None` when the schema does not compile.
async fn cis_counts_and_timers(
  driver : &@driver.DatabaseDriver,
  made_id : String,
) -> (Array[@driver.SqlValue], Array[(String, Int64)])? raise Error {
  let schema = cis_timer_schema(made_id) catch {
    DuplicateName(kind="ComputationBinding", ..) => return None
    e => raise e
  }
  let counts = []
  let engines = []
  for item in [("made", 1000L), ("name", 2000L)] {
    let (which, due_at_ms) = item
    let clock = @runtime.ManualClock::new(initial_ms=100L)
    let ctrl = @runtime.Controller::new(schema, driver, clock~)
    ctrl.register_custom_computation_binding_factory(which, fn(
      _id,
      target,
      _binding,
    ) {
      CtHandle::{
        target,
        on_command: async fn(
          ctx,
          _mode,
          host,
        ) -> Unit raise @runtime.RuntimeError {
          ctx.schedule_timer(host_id=Some(host), due_at_ms~, name=Some("t"))
          counts.push(
            ctx.atomic_increment_internal_state(
              Application(name="n"),
              css_int(1L),
            ),
          )
        },
        on_timer: fn(_ctx, _timer, _current) {
          @runtime.ComputationOutput::Skip
        },
        other_ticks: Ref(0),
      }
    })
    let engine = @axiom.ScheduledTriggerEngine::new(schema, clock~)
    engine.attach(ctrl)
    ctrl.setup()
    ct_command(ctrl, "m", "h")
    engines.push(engine)
  }
  let waiting = engines[0]
    .list_triggers(driver)
    .map(t => {
      (
        @storage.ComputationTimer::from_key(t.trigger_key).unwrap().computation_id,
        t.due_at_ms,
      )
    })
  waiting.sort_by_key(t => t.1)
  Some((counts, waiting))
}

///|
async test "computations of two controllers share no state and no timer" {
  css_on_both("cis_timer", async fn(driver) {
    assert_eq(
      cis_counts_and_timers(driver, "made"),
      Some(
        ([css_int(1L), css_int(1L)], [("made", 1000L), ("Acct.name", 2000L)]),
      ),
    )
  })
  css_on_both("cis_timer_same", async fn(driver) {
    assert_eq(cis_counts_and_timers(driver, "Acct.name"), None)
  })
}
