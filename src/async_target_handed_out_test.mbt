///|
/// The target of an asynchronous computation of several columns lists them.
/// The application can ask the engine's handle for its target: it keeps the
/// computation registry it gave the controller. What it does to a copy of the
/// list it gets decides neither which columns the computation may write nor whether its
/// definition is still the one the schema declares.
///
/// `parts` is a computation of `Acct.name`. `Acct.note` is no computation's.

///|
fn ath_text(s : String) -> @driver.SqlValue {
  @driver.SqlValue::Text(s)
}

///|
/// The application's clock, which does what it was told while it is asked.
priv struct AthClock {
  mut asked : () -> Unit
}

///|
impl @runtime.Clock for AthClock with fn now_ms(self) {
  (self.asked)()
  1000L
}

///|
/// How the computation comes to write: in `async_return` when a result is
/// delivered, in `compute`, or in `async_return` called on the spot with a
/// result `compute` had at hand.
let ath_ways : Array[String] = ["delivery", "compute", "resolved"]

///|
/// When the application adds `note` to its copy: not at all, right before the
/// operation, or while the operation runs, when it asks for the time.
let ath_moments : Array[String] = ["never", "before", "during"]

///|
async fn ath_told(call : async () -> Unit) -> String {
  try call() catch {
    err => {
      let text = ath_error(err)
      if text.contains("DerivedFieldWriteForbidden") &&
        text.contains("Acct") &&
        text.contains("note") {
        "refused note"
      } else {
        text
      }
    }
  } noraise {
    _ => "went through"
  }
}

///|
fn ath_error(err : Error) -> String {
  Debug::to_repr(err)
  .to_string()
  .split("\n")
  .map(l => l.trim().to_owned())
  .to_array()
  .join(" ")
}

///|
/// `parts` writes `note`, which it may not, and then `name`, which it may.
async fn ath_cell(
  db : &@driver.DatabaseDriver,
  way : String,
  moment : String,
) -> String {
  let config = @core.AsyncConfig::new()
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "ath",
      entities=[
        @core.Entity::new(
          "Acct",
          properties=["how", "name", "note"].map(p => {
            @core.Property::string(p, nullable=true)
          }),
        ),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("parts"),
          target=@core.BindingTarget::Properties(record="Acct", properties=[
            "name",
          ]),
          spec=@core.ComputationSpec::Custom(
            @core.CustomComputationSpec::new(
              name="parts",
              async_config=Some(config),
            ),
          ),
        ),
      ],
    ),
  ])
  let clock : AthClock = { asked: () => (), }
  let registry = @runtime.ComputationRegistry::new()
  let ctrl = @runtime.Controller::new(
    schema,
    db,
    @kernel.Cap::mint(),
    clock~,
    registry~,
  )
  let column = Ref("note")
  let write = async fn(ctx : @runtime.ComputationContext, host_id : String?) {
    ctx.update_owned_property(
      "Acct",
      host_id.unwrap_or("-"),
      column.val,
      ath_text("of parts"),
      [],
    )
  }
  let engine = @async_computations.AsyncComputationEngine::new()
  engine.register(
    @async_computations.AsyncComputationDef::new(
      "parts",
      Properties(record="Acct", properties=["name"]),
      config~,
      data_dep_sources=["Acct.how"],
      watched_properties=Map([("Acct", ["how"])]),
      resolve_target_ids=Some((_ctx, event) => [event.record_id]),
      compute=async fn(ctx, host_id) {
        match way {
          "delivery" => Async(args=Json::null(), freshness_key=None)
          "compute" => {
            write(ctx, host_id)
            SyncMutations
          }
          _ => Resolved(result=Json::null(), args=Json::null())
        }
      },
      async_return=async fn(rctx, _result, _args) {
        write(rctx.comp_ctx, rctx.host_id)
        Mutations
      },
    ),
  )
  engine.attach(ctrl)
  ctrl.setup()
  let writer = ctrl.test_writer(@test_support.TestCap::mint())
  // Applies the result of every task that has one.
  let deliver = async fn() {
    for task in engine.list_tasks(db, "parts") {
      if task.status is Success {
        ignore(engine.handle_async_return(ctrl, "parts", task.id))
      }
    }
  }
  // A new account, which `compute` runs for; its task then gets a result.
  let make = async fn(id : String) {
    ignore(writer.create_fact("Acct", Map([("id", ath_text(id))])))
    if way == "delivery" {
      for task in engine.list_tasks(db, "parts") {
        if task.status is Pending {
          ignore(
            engine.complete_task_as_worker(db, "parts", task.id, Json::null()),
          )
        }
      }
    }
  }
  if way == "delivery" {
    make("a1")
  }
  let widen = () => {
    for handle in registry.registered_handles() {
      if handle.target() is Properties(properties~, ..) &&
        !properties.contains("note") {
        let own = ath_own(properties)
        own.push("note")
      }
    }
  }
  match moment {
    "before" => widen()
    "during" => clock.asked = widen
    _ => ()
  }
  let first = ath_told(async fn() {
    if way == "delivery" {
      deliver()
    } else {
      make("a1")
    }
  })
  clock.asked = () => ()
  column.val = "name"
  let then = ath_told(async fn() {
    make("a2")
    if way == "delivery" {
      deliver()
    }
  })
  let rows = ctrl
    .find_records("Acct")
    .map(row => {
      ["id", "name", "note"]
      .map(p => row.get(p).bind(@driver.SqlValue::as_text).unwrap_or("-"))
      .join(" ")
    })
  rows.sort()
  "\{first}, then \{then}: " + rows.join("; ")
}

///|
async test "async target: a column added to the target the engine's handle gave out is not the computation's" {
  let wrong : Array[String] = []
  let on = async fn(name : String, db : &@driver.DatabaseDriver, way, moment) {
    let expected = if way == "delivery" {
      // The refused delivery leaves its task, which the next one applies.
      "refused note, then went through: a1 of parts -; a2 of parts -"
    } else {
      "refused note, then went through: a2 of parts -"
    }
    let got = ath_cell(db, way, moment)
    if got != expected {
      wrong.push("\{name}, \{way}, \{moment}: \{got}")
    }
  }
  for way in ath_ways {
    for moment in ath_moments {
      let lite = @driver.SqliteDriver::open_memory()
      on("sqlite", lite, way, moment)
      @driver.DatabaseDriver::close(lite)
      @driver.with_isolated_pg_db("ath_target", async fn(pg) {
        on("pg", pg, way, moment)
      })
    }
  }
  if !wrong.is_empty() {
    fail("\n  " + wrong.join("\n  "))
  }
}

///|
/// What a target lists is read-only: who asks a handle can change only a copy of it.
fn ath_own(given : ReadOnlyArray[String]) -> Array[String] {
  [..given]
}

///|
/// A handle shares the array neither with who made it nor with who asks it.
async test "async target: a handle keeps its target to itself" {
  let columns = ["name"]
  let handle = @async_computations.AsyncComputationHandle::new(
    @async_computations.AsyncComputationDef::new(
      "parts",
      Properties(record="Acct", properties=ReadOnlyArray::from_array(columns)),
      compute=(_ctx, _host_id) => Skip,
      async_return=(_rctx, _result, _args) => NoOp,
    ),
    @core.Schema::compile([]),
  )
  let wrong : Array[String] = []
  let look = (after : String) => {
    let key = @runtime.ComputationHandle::target(handle).source_key()
    let expected = @runtime.ComputationTarget::Properties(record="Acct", properties=[
      "name",
    ]).source_key()
    if key != expected {
      wrong.push("\{after}: \{key}")
    }
  }
  if @runtime.ComputationHandle::target(handle) is Properties(properties~, ..) {
    let own = ath_own(properties)
    own.push("of the reader")
  }
  look("changed by who asked")
  columns.push("of the maker")
  look("changed by who made it")
  if !wrong.is_empty() {
    fail("\n  " + wrong.join("\n  "))
  }
}
