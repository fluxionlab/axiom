// What `migrate`, `validate_approved_diff` and `save_migration_manifest` are
// given is settled when it is handed over. The application may keep the diff it
// approved, the handlers and the manifest and change them while the migration
// is running; what is approved, run and recorded is what was given.
//
// The driver of the test makes the change right before a statement it names, so
// that no case depends on timing.
// Every case runs on SQLite and on PostgreSQL.

///|
/// Makes `change`, once, right before the first statement `at` says yes to; it
/// is told whether the statement runs in a transaction.
priv struct GclLater {
  mut at : (String, Bool) -> Bool
  mut change : (() -> Unit)?
}

///|
fn GclLater::new() -> GclLater {
  { at: (_, _) => true, change: None, }
}

///|
fn GclLater::fire(self : GclLater, sql : String, in_tx : Bool) -> Unit {
  if self.change is Some(change) && (self.at)(sql, in_tx) {
    self.change = None
    change()
  }
}

///|
priv struct GclTx {
  inner : &@driver.TransactionConn
  later : GclLater
}

///|
impl @driver.TransactionConn for GclTx with fn tx_id(self) {
  self.inner.tx_id()
}

///|
impl @driver.TransactionConn for GclTx with fn isolation(self) {
  self.inner.isolation()
}

///|
impl @driver.TransactionConn for GclTx with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.TransactionConn for GclTx with fn query(self, sql, params) {
  self.later.fire(sql, true)
  self.inner.query(sql, params)
}

///|
impl @driver.TransactionConn for GclTx with fn execute(self, sql, params) {
  self.later.fire(sql, true)
  self.inner.execute(sql, params)
}

///|
impl @driver.TransactionConn for GclTx with fn savepoint(self, name) {
  self.inner.savepoint(name)
}

///|
impl @driver.TransactionConn for GclTx with fn release_savepoint(self, name) {
  self.inner.release_savepoint(name)
}

///|
impl @driver.TransactionConn for GclTx with fn rollback_to_savepoint(self, name) {
  self.inner.rollback_to_savepoint(name)
}

///|
priv struct GclDriver {
  inner : &@driver.DatabaseDriver
  later : GclLater
}

///|
impl @driver.DatabaseDriver for GclDriver with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.DatabaseDriver for GclDriver with fn capabilities(self) {
  self.inner.capabilities()
}

///|
impl @driver.DatabaseDriver for GclDriver with fn query(self, sql, params) {
  self.later.fire(sql, false)
  self.inner.query(sql, params)
}

///|
impl @driver.DatabaseDriver for GclDriver with fn execute(self, sql, params) {
  self.later.fire(sql, false)
  self.inner.execute(sql, params)
}

///|
impl @driver.DatabaseDriver for GclDriver with fn begin_transaction(
  self,
  isolation,
) {
  let tx : GclTx = {
    inner: self.inner.begin_transaction(isolation),
    later: self.later,
  }
  tx
}

///|
impl @driver.DatabaseDriver for GclDriver with fn commit(self, tx) {
  self.inner.commit(tx)
}

///|
impl @driver.DatabaseDriver for GclDriver with fn rollback(self, tx) {
  self.inner.rollback(tx)
}

///|
impl @driver.DatabaseDriver for GclDriver with fn close(self) {
  self.inner.close()
}

///|
impl @driver.DatabaseDriver for GclDriver with fn try_acquire_advisory_lock(
  self,
  key,
) {
  self.inner.try_acquire_advisory_lock(key)
}

///|
/// Version 2 asks for a handler of each sort for `Row`: `tag` is new and gets
/// its value from a generator, `told` and `answer` are computed otherwise, the
/// state `old` of `phase` is gone. It also filters `Named` otherwise, and the
/// rows of `Made` go from `t1` to `t2`.
fn gcl_controller(
  driver : &@driver.DatabaseDriver,
  later : Bool,
) -> @runtime.Controller raise Error {
  let text = fn(name : String) { @core.Property::string(name, nullable=true) }
  let own = fn(property : String, spec : @core.CustomComputationSpec) {
    @core.ComputationBinding::new(
      id=Some(property),
      version=Some(if later { "2" } else { "1" }),
      target=Property(record="Row", property~),
      spec=Custom(spec),
    )
  }
  let states = [
    @core.StateNodeSpec::new("kept", compute_value_name=Some("kept")),
    @core.StateNodeSpec::new("other", compute_value_name=Some("other")),
  ]
  if !later {
    states.insert(0, @core.StateNodeSpec::new("old"))
  }
  let columns = [
    @core.Property::string("name"),
    text("told"),
    text("answer"),
    @core.Property::string(
      "phase",
      nullable=true,
      computation=Some(
        StateMachine(
          @core.StateMachineSpec::new(states~, initial_state=states[0].name, transfers=[
            @core.StateTransferSpec::new(
              current="kept",
              next="other",
              trigger_record="Go",
              trigger_mutation=Create,
              target_id_path="record.item",
            ),
          ]),
        ),
      ),
    ),
  ]
  if later {
    columns.push(
      @core.Property::string(
        "tag",
        nullable=true,
        default_value=Some(NamedGenerator("tag")),
      ),
    )
  }
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "gcl",
      entities=[
        @core.Entity::new("Src", properties=[
          @core.Property::float("v", nullable=true),
        ]),
        @core.Entity::new("Go", properties=[@core.Property::string("item")]),
        @core.Entity::new("Row", properties=columns),
        @core.Entity::filtered(
          "Named",
          base_entity="Row",
          match_exp=@core.BoolExp::all([
            @core.BoolExp::atom(
              "name",
              @core.MatchOp::in_([Json::string(if later { "b" } else { "a" })]),
            ),
            @core.BoolExp::exists(target_entity="Src", join_pairs=[
              @core.KeyEquiJoinPair::new(
                host_property="name",
                source_property="id",
              ),
            ]),
          ]),
        ),
        @core.Entity::new("Made", properties=[text("name")]),
      ],
      computation_bindings=[
        own(
          "told",
          @core.CustomComputationSpec::new(name="own", event_deps=[
            @core.EventDepSpec::new("e", "Src", mutation_type=Create),
          ]),
        ),
        own(
          "answer",
          @core.CustomComputationSpec::new(
            name="own",
            data_deps=[
              @core.DataDepSpec::new(
                "src",
                RecordDep(
                  record_name="Src",
                  attribute_query=["v"],
                  match_exp=None,
                ),
              ),
            ],
            async_config=Some(
              @core.AsyncConfig::new(task_record_name="AnswerTasks"),
            ),
          ),
        ),
        crp_bind(
          if later {
            "t2"
          } else {
            "t1"
          },
          Entity("Made"),
          crp_rows_of_src(),
        ),
      ],
    ),
  ])
  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_transform_data("rows", (_ctx, _row) => {
    [EntityRow(Map([("name", @driver.SqlValue::Text("made"))]))]
  })
  cbs.register_custom_handlers(
    "own",
    @computations.CustomComputationHandlers::new(
      compute_full=Some((_ctx, _host, _deps) => Skip),
      apply_event=Some((_ctx, _event, _host, _current) => Skip),
    ),
  )
  for state in ["kept", "other"] {
    cbs.register_state_value(state, (_previous, _event) => {
      @driver.SqlValue::Text(state)
    })
  }
  @runtime.Controller::new(
    schema,
    driver,
    registry=@computations.builtin_computation_registry(
      schema,
      callbacks=Some(cbs),
    ),
    clock=@runtime.ManualClock::new(initial_ms=1_700_000_000_000L),
  )
}

///|
/// Handlers under every name the migration looks for, that all give `value`.
fn gcl_handlers(value : String, contexts : Array[String]) -> MigrationHandlers {
  let text = @driver.SqlValue::Text(value)
  let rebuilt : EventRebuildHandlerFn = ctx => ctx.record.map(_ => text)
  let completed : AsyncCompletionHandlerFn = _ctx => Some(text)
  let generated : DefaultGeneratorFn = (_, _, _, _) => text
  let state : StateValueMigrationFn = (_, _) => text
  let handlers = MigrationHandlers::new(
    event_rebuild=Map([("default_event_handler", rebuilt)]),
    async_completion=Map([("default_async_handler", completed)]),
    default_generators=Map([("tag", generated)]),
    state_values=Map([("kept", state), ("other", state)]),
  )
  for context in contexts {
    handlers.event_rebuild[context] = rebuilt
    handlers.async_completion[context] = completed
  }
  handlers
}

///|
/// A migration from version 1 to version 2 that is ready to be run.
priv struct GclMigration {
  engine : MigrationEngine
  ctrl : @runtime.Controller
  contexts : Array[String]
  handlers : MigrationHandlers
}

///|
async fn gcl_ready(
  driver : &@driver.DatabaseDriver,
) -> GclMigration raise Error {
  let engine = MigrationEngine::new()
  let first = gcl_controller(driver, false)
  let _ = engine.setup(first, options=SetupMigrationOptions::install())
  let tw = first.test_writer(@test_support.TestCap::mint())
  let _ = tw.create_fact("Src", Map([("id", Text("s")), ("v", Float(1.0))]))
  for id in ["a", "b"] {
    let _ = tw.create_fact("Row", Map([("id", Text(id)), ("name", Text(id))]))
  }
  let ctrl = gcl_controller(driver, true)
  let contexts = engine.build_manifest(ctrl.schema).computations.map(c => {
    c.data_context
  })
  { engine, ctrl, contexts, handlers: gcl_handlers("approved", contexts), }
}

///|
/// The diff of the migration, approved; `old` turns into `kept`. Its JSON is
/// its own, as that of a diff read from a file: that of a generated diff is
/// partly that of the declared schema.
async fn GclMigration::approved(
  self : GclMigration,
) -> MigrationDiff raise Error {
  let own = fn(json : Json?) -> Json? raise Error {
    match json {
      Some(json) => Some(@json.parse(json.stringify()))
      None => None
    }
  }
  let generated = self.engine.generate_migration_diff(
    self.ctrl,
    handlers=self.handlers,
  )
  let changes : Array[MigrationChange] = []
  for change in generated.changes {
    changes.push(
      match change {
        FilteredPredicate(
          id~,
          record_name~,
          is_relation~,
          data_context~,
          previous_filter_json~,
          next_filter_json~,
          reason~,
        ) =>
          FilteredPredicate(
            id~,
            record_name~,
            is_relation~,
            data_context~,
            previous_filter_json=own(previous_filter_json),
            next_filter_json=own(next_filter_json),
            reason~,
          )
        _ => change
      },
    )
  }
  let diff = { ..generated, changes, }
  approve_migration_diff(
    diff,
    sm_test_build_decisions(
      diff,
      comp_overrides=Map([("Row.phase", ComputationDecisionKind::StateOnly)]),
      state_mappings=Map([("Row.phase", Map([("old", Some("kept"))]))]),
    ),
  )
}

///|
/// Changes every object and every array of `json` and adds, for each, where it
/// is to `found`.
fn gcl_change_json(
  json : Json,
  place : String,
  found : Map[String, Bool],
) -> Unit {
  match json {
    Object(fields) => {
      found["object in " + place] = true
      fields.each((_, inner) => gcl_change_json(inner, "object", found))
      fields["later"] = Json::string("later")
    }
    Array(items) => {
      found["array in " + place] = true
      items.each(inner => gcl_change_json(inner, "array", found))
      items.push(Json::string("later"))
    }
    _ => ()
  }
}

///|
/// Changes every array, map and JSON object that can be reached from `diff`,
/// from the inside out, and says what there was to change.
fn gcl_change(diff : MigrationDiff) -> String {
  let found : Map[String, Bool] = Map([])
  let more = fn(what : String, values : Array[String]) {
    found[what] = true
    values.push("later")
  }
  for change in diff.changes {
    if change is FilteredPredicate(previous_filter_json~, next_filter_json~, ..) {
      for json in [previous_filter_json, next_filter_json] {
        if json is Some(json) {
          gcl_change_json(json, "filter", found)
        }
      }
    }
  }
  for requirement in diff.required_decisions {
    match requirement {
      StateGraphMapping(
        removed_state_names~,
        added_state_names~,
        next_node_names~,
        ..
      ) => {
        more("states", removed_state_names)
        more("states", added_state_names)
        more("states", next_node_names)
      }
      DestructiveScope(ids~, ..) => more("required ids", ids)
      _ => ()
    }
  }
  for decision in diff.decisions {
    match decision {
      StateGraphMapping(mapping~, ..) => {
        found["mapping"] = true
        mapping["old"] = Some("other")
      }
      DestructiveScope(ids~, ..) => more("approved ids", ids)
      _ => ()
    }
  }
  for scope in diff.safety.destructive_scopes {
    more("scope ids", scope.ids)
  }
  more("reasons", diff.compatibility.reasons)
  diff.changes.clear()
  diff.required_decisions.clear()
  diff.decisions.clear()
  diff.safety.destructive_scopes.clear()
  diff.safety.blocking_changes.push({
    kind: PhysicalPathMove,
    logical_path: "later",
    computation_id: None,
    old_physical_path: None,
    new_physical_path: None,
    reason: "later",
  })
  diff.summary.computation_takeovers.push({
    data_context: "later",
    computation_id: "later",
    target_type: Entity,
    expected_existing_count: 0,
    expected_host_count: None,
  })
  let names = found.keys().collect()
  names.sort()
  names.join(", ")
}

///|
let gcl_all_changed : String = "states, mapping, reasons, scope ids, approved ids, required ids, array in object, object in array, object in filter, object in object"

///|
/// The columns of `Row` a handler gave.
async fn gcl_rows(driver : &@driver.DatabaseDriver) -> String raise Error {
  driver
  .query(
    "SELECT \"tag\", \"told\", \"answer\", \"phase\" FROM \"Row\" ORDER BY \"id\"",
    [],
  )
  .map(r => {
    ["tag", "told", "answer", "phase"]
    .map(c => r.get(c).bind(@driver.SqlValue::as_text).unwrap_or("-"))
    .join("/")
  })
  .join(" ")
}

///|
async test "a diff changed while it is validated is validated as it was given" {
  iskm_on_both("gcl_validated", async fn(inner) {
    let later = GclLater::new()
    let migration = gcl_ready(({ inner, later, } : GclDriver))
    let given = migration.approved()
    let same = migration.approved()
    assert_eq(given, same)
    let changed : Ref[String] = { val: "", }
    later.change = Some(() => changed.val = gcl_change(given))
    let validated = migration.engine.validate_approved_diff(
        migration.ctrl,
        Some(given),
        handlers=migration.handlers,
      ).diff catch {
        err => fail(@debug.to_string(err))
      }
    assert_eq(changed.val, gcl_all_changed)
    assert_eq(validated, same)
  })
}

///|
/// The change is made after the diff was compared with the one the migration
/// works out itself, before the record of the run is written: while the
/// migration looks up which rows `t1` made. It does so a first time in the
/// comparison.
async test "a migration records the hash of the diff that was approved" {
  let wrong : Array[String] = []
  for batch_size in rwa_batch_sizes {
    iskm_on_both("gcl_hash", async fn(inner) {
      let later = GclLater::new()
      let migration = gcl_ready(({ inner, later, } : GclDriver))
      let given = migration.approved()
      let hash = given.diff_hash
      let changed : Ref[String] = { val: "", }
      let reads : Ref[Int32] = { val: 0, }
      later.at = (sql, in_tx) => {
        if in_tx && sql.contains("SELECT \"value_text\"") {
          reads.val += 1
        }
        reads.val == 2
      }
      later.change = Some(() => changed.val = gcl_change(given))
      let returned = migration.engine.migrate(
          migration.ctrl,
          options=MigrationOptions::new(
            approved_diff=Some(given),
            handlers=migration.handlers,
            batch_size~,
          ),
        ).approved_diff_hash
      assert_eq(changed.val, gcl_all_changed)
      let kept = inner
        .query("SELECT \"approved_diff_hash\" FROM \"_MigrationRunState_\"", [])
        .map(r => r.get("approved_diff_hash").unwrap_or(Null))
      let rows = gcl_rows(inner)
      if returned != hash ||
        kept != [Text(hash)] ||
        rows !=
        "approved/approved/approved/approved approved/approved/approved/approved" {
        wrong.push(
          "\{@debug.to_string(inner.dialect())}, batch \{@debug.to_string(batch_size)}: returned \{returned == hash}, kept \{kept == [Text(hash)]}, \{rows}",
        )
      }
    })
  }
  assert_eq(wrong.join("\n"), "")
}

///|
/// The first statement of `migrate` comes before anything of the diff is read.
async test "a deletion added to the approved ones while the migration starts is refused" {
  let wrong : Array[String] = []
  for batch_size in rwa_batch_sizes {
    iskm_on_both("gcl_approved", async fn(inner) {
      let later = GclLater::new()
      let driver : GclDriver = { inner, later, }
      let target = ["_isDeleted_"]
      let engine = MigrationEngine::new()
      hdo_install(engine, driver, target)
      let more : Ref[Bool] = { val: false, }
      let ctrl = rwa_controller(
        driver,
        "2",
        target,
        hdo_output(target, host => host == "x1" || (more.val && host == "y1")),
      )
      let diff = engine.generate_migration_diff(ctrl)
      let decisions = sm_test_build_decisions(diff)
      later.change = Some(() => {
        more.val = true
        for decision in decisions {
          if decision is DestructiveScope(ids~, ..) {
            ids.push("y1")
          }
        }
      })
      let outcome = match gcl_run(engine, ctrl, diff, decisions, batch_size) {
        None => "migrated"
        Some(DestructiveComputedOutput(..)) => "refused"
        Some(err) => @debug.to_string(err)
      }
      let left = hdo_ids(inner)
      if outcome != "refused" || !left.contains("y1") {
        wrong.push(
          "\{@debug.to_string(inner.dialect())}, batch \{@debug.to_string(batch_size)}: \{outcome}, left \{left.join(",")}",
        )
      }
    })
  }
  assert_eq(wrong.join("\n"), "")
}

///|
async fn gcl_run(
  engine : MigrationEngine,
  ctrl : @runtime.Controller,
  diff : MigrationDiff,
  decisions : Array[MigrationDecision],
  batch_size : Int32?,
) -> MigrationError? {
  try {
    let _ = engine.migrate(
      ctrl,
      options=MigrationOptions::new(
        approved_diff=Some(approve_migration_diff(diff, decisions)),
        batch_size~,
      ),
    )
    None
  } catch {
    err => Some(err)
  }
}

///|
/// The application gives every name another function while the migration runs.
async test "a migration runs the handlers it was given" {
  let wrong : Array[String] = []
  for batch_size in rwa_batch_sizes {
    iskm_on_both("gcl_handlers", async fn(inner) {
      let later = GclLater::new()
      let migration = gcl_ready(({ inner, later, } : GclDriver))
      let given = migration.approved()
      later.change = Some(() => {
        let handlers = migration.handlers
        let others = gcl_handlers("later", migration.contexts)
        others.event_rebuild.each((k, v) => handlers.event_rebuild[k] = v)
        others.async_completion.each((k, v) => handlers.async_completion[k] = v)
        others.default_generators.each((k, v) => {
          handlers.default_generators[k] = v
        })
        others.state_values.each((k, v) => handlers.state_values[k] = v)
      })
      let _ = migration.engine.migrate(
        migration.ctrl,
        options=MigrationOptions::new(
          approved_diff=Some(given),
          handlers=migration.handlers,
          batch_size~,
        ),
      )
      let changed = if later.change is None { "" } else { "NOT CHANGED " }
      let rows = changed + gcl_rows(inner)
      if rows !=
        "approved/approved/approved/approved approved/approved/approved/approved" {
        wrong.push(
          "\{@debug.to_string(inner.dialect())}, batch \{@debug.to_string(batch_size)}: \{rows}",
        )
      }
    })
  }
  assert_eq(wrong.join("\n"), "")
}

///|
/// The table of the manifest is created first, by a statement of its own.
async test "a manifest changed while it is saved is stored with the content of its hash" {
  iskm_on_both("gcl_manifest", async fn(inner) {
    let later = GclLater::new()
    let driver : GclDriver = { inner, later, }
    let schema = gcl_controller(driver, false).schema
    let given = MigrationEngine::new().build_manifest(schema)
    let content = given.to_canonical_json_string()
    later.change = Some(() => given.computations.clear())
    save_migration_manifest(driver, given, 1L)
    assert_true(later.change is None)
    let stored = load_migration_manifest(inner).unwrap()
    assert_eq(stored.computations.map(c => c.id), [
      "t1", "told", "answer", "Row.phase",
    ])
    assert_true(stored.to_canonical_json_string() == content)
  })
}
