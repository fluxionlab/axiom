// The id an application gives a definition names it to the engine that holds it.
// What the runtime and the engines do for a computation goes by the target of
// the definition and the id the schema declares there, so a definition may be
// called like another one, or like another computation.
//
// Every scenario runs on SQLite and on PostgreSQL.

///|
fn adn_config() -> @core.AsyncConfig {
  @core.AsyncConfig::new(
    orphan_policy=@core.OrphanTaskPolicy::DeleteOnHostDelete,
  )
}

///|
/// `Adn.a`, `Adn.b` and `Adn.d` are asynchronous, `Adn.c` is not; each is
/// computed anew when the `x` column named after it changes.
fn adn_schema() -> @core.Schema raise @core.SchemaError {
  let properties : Array[@core.Property] = []
  let bindings : Array[@core.ComputationBinding] = []
  for name in ["a", "b", "c", "d"] {
    properties.push(@core.Property::string("x" + name, nullable=true))
    properties.push(@core.Property::string(name, nullable=true))
    bindings.push(
      @core.ComputationBinding::new(
        id=Some("job_" + name),
        target=@core.BindingTarget::Property(record="Adn", property=name),
        spec=@core.ComputationSpec::Custom(
          @core.CustomComputationSpec::new(
            name="adn_" + name,
            attribute_query=["x" + name],
            async_config=if name == "c" { None } else { Some(adn_config()) },
          ),
        ),
      ),
    )
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "adn",
      entities=[@core.Entity::new("Adn", properties~)],
      computation_bindings=bindings,
    ),
  ])
}

///|
/// The definition called `name` of the computation on `Adn.<property>`. It
/// queues a task, or gives a value while `now` names the property.
fn adn_def(
  name : String,
  property : String,
  now : Ref[String],
) -> @axiom.AsyncComputationDef {
  @axiom.AsyncComputationDef::new(
    name,
    @runtime.ComputationTarget::Property(entity="Adn", property~),
    config=adn_config(),
    data_dep_sources=["Adn.x" + property],
    watched_properties=Map([("Adn", ["x" + property])]),
    skip_setup_init=Some(true),
    compute=fn(_ctx, _host) {
      if now.val == property {
        @axiom.AsyncComputeOutcome::SyncValue(css_text(property + " now"))
      } else {
        @axiom.AsyncComputeOutcome::Async(
          args=Json::object(Map([])),
          freshness_key=None,
        )
      }
    },
    async_return=fn(_ctx, result, _args) raise Error {
      if result is Some(String("fail")) {
        fail("the callback of " + property)
      }
      @axiom.AsyncReturnApplyResult::Value(css_text(property + " later"))
    },
  )
}

///|
async test "definitions are kept apart by their targets, whatever they are called" {
  css_on_both("adn", async fn(driver) {
    let schema = adn_schema()
    let now = Ref("")
    let cbs = @computations.ComputationCallbacks::new()
    cbs.register_custom_handlers(
      "adn_c",
      @computations.CustomComputationHandlers::new(
        compute_full=Some(fn(_ctx, _host, _deps) {
          @runtime.ComputationOutput::Value(css_text("c now"))
        }),
      ),
    )
    let ctrl = @runtime.Controller::new(
      schema,
      driver,
      registry=@computations.builtin_computation_registry(
        schema,
        callbacks=Some(cbs),
      ),
    )
    // Two definitions called `job_b`, one of them on another computation than
    // the one with that id, and one called like the computation of `Adn.c`.
    let one = @axiom.AsyncComputationEngine::new()
    one.register(adn_def("job_b", "a", now))
    one.register(adn_def("job_c", "d", now))
    let two = @axiom.AsyncComputationEngine::new()
    two.register(adn_def("job_b", "b", now))
    one.attach(ctrl)
    two.attach(ctrl)
    ctrl.setup()
    let defs = [("a", one, "job_b"), ("b", two, "job_b"), ("d", one, "job_c")]
    let tasks = async fn() raise Error {
      let out = []
      for def in defs {
        out.push(
          (
            def.0,
            def.1.task_table_name(def.2),
            def.1
            .list_tasks(driver, def.2)
            .map(task => (task.id, task.status.to_db_string())),
          ),
        )
      }
      out
    }
    let row = async fn() raise Error {
      let record = ctrl
        .find_one("Adn", @storage.MatchExp::Eq("id", css_text("h")))
        .unwrap()
      ["a", "b", "c", "d"].map(name => {
        record.get(name).bind(@driver.SqlValue::as_text).unwrap_or("-")
      })
    }
    let tw = ctrl.test_writer(@test_support.TestCap::mint())
    let touch = async fn(column : String, value : String) raise Error {
      let _ = tw.update_fact(
        "Adn",
        @storage.MatchExp::Eq("id", css_text("h")),
        Map([(column, css_text(value))]),
      )
    }
    let _ = tw.create_fact("Adn", Map([("id", css_text("h"))]))
    let table = fn(name : String) { "_AsyncTask_Adn_" + name }
    // One task for each, in the table of its own target.
    let one_each = [
      ("a", table("a"), [(1L, "pending")]),
      ("b", table("b"), [(1L, "pending")]),
      ("d", table("d"), [(1L, "pending")]),
    ]
    assert_eq((tasks(), row()), (one_each, ["-", "-", "c now", "-"]))
    // A value of `job_c` makes no task of the definition called so stale.
    touch("xc", "1")
    assert_eq(tasks(), one_each)
    // A value of `job_b` makes only the tasks on its target stale.
    now.val = "b"
    touch("xb", "1")
    assert_eq(
      (tasks(), row()),
      (
        [
          ("a", table("a"), [(1L, "pending")]),
          ("b", table("b"), []),
          ("d", table("d"), [(1L, "pending")]),
        ],
        ["-", "b now", "c now", "-"],
      ),
    )
    // Making the tasks of a definition stale by hand takes its name.
    let _ = one.invalidate_unapplied_tasks(
      ctrl,
      "job_b",
      @axiom.AsyncInvalidationScope::All,
    )
    assert_eq(tasks().map(entry => entry.2.length()), [0, 0, 1])
    // A result goes to the target of the definition it is given for.
    touch("xa", "1")
    let id = one.list_tasks(driver, "job_b")[0].id
    let _ = one.complete_task_as_worker(
      driver,
      "job_b",
      id,
      Json::string("done"),
    )
    assert_true(
      one.handle_async_return(ctrl, "job_b", id)
      is @axiom.AsyncReturnOutcome::Applied(post_commit_failures=[]),
    )
    assert_eq(row(), ["a later", "b now", "c now", "-"])
    // What fails is named as the schema does.
    let _ = one.complete_task_as_worker(
      driver,
      "job_c",
      1L,
      Json::string("fail"),
    )
    let failed = css_outcome(async fn() raise Error {
      let _ = one.handle_async_return(ctrl, "job_c", 1L)
    })
    assert_true(failed.contains("the callback of d"))
    assert_true(failed.contains("computation=\"job_d\""))
    assert_true(!failed.contains("job_c"))
    let failed = css_outcome(async fn() raise Error {
      let _ = one.cleanup_async_tasks(
        ctrl,
        statuses=[@axiom.AsyncTaskStatus::Applied],
        on_tasks_deleted=Some(fn(_ctx) raise Error {
          fail("the callback of a cleanup")
        }),
      )
    })
    assert_true(failed.contains("ComputationFailed(job_a)"))
    // With the host go the tasks of all of them.
    touch("xb", "2")
    now.val = ""
    touch("xb", "3")
    assert_eq(tasks().map(entry => entry.2.length()), [1, 1, 1])
    let _ = tw.delete_fact("Adn", @storage.MatchExp::Eq("id", css_text("h")))
    assert_eq(
      tasks().map(entry => entry.2.filter(task => task.1 != "applied").length()),
      [0, 0, 0],
    )
  })
}
