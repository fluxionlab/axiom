// What a computation reaches of the state computations keep and of the timers
// they set, against a table written by hand from the schema below: for every
// kind of target, every kind of state, every method of a context.
//
// Every scenario runs on SQLite and on PostgreSQL.

///|
/// One computation on every kind of target. The sequence `glob`, declared with
/// the id `seq`, is called like the computation `glob`.
fn sta_schema() -> @core.Schema raise Error {
  let bind = fn(id : String, target : @core.BindingTarget) {
    @core.ComputationBinding::new(
      id=Some(id),
      target~,
      spec=@core.ComputationSpec::Custom(
        @core.CustomComputationSpec::new(name="cb"),
      ),
    )
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "state_authorization",
      entities=[
        @core.Entity::new("Doc", properties=[
          @core.Property::string("tag"),
          @core.Property::int("no", nullable=true),
          @core.Property::int("a", nullable=true),
          @core.Property::int("b", nullable=true),
          @core.Property::int("c", nullable=true),
        ]),
        @core.Entity::new("Row", properties=[@core.Property::string("tag")]),
      ],
      relations=[
        @core.Relation::new(
          name=Some("Tie"),
          source="Doc",
          source_property="ties",
          target="Row",
          target_property="tied",
          cardinality=@core.Cardinality::ManyToMany,
        ),
      ],
      dictionaries=[@core.RealDictionary::new("total", @core.ScalarType::Int)],
      computation_bindings=[
        bind("glob", @core.BindingTarget::Global("total")),
        bind("glob:x", @core.BindingTarget::Entity("Row")),
        bind("tie", @core.BindingTarget::Relation("Tie")),
        bind("prop", @core.BindingTarget::Property(record="Doc", property="a")),
        bind(
          "props",
          @core.BindingTarget::Properties(record="Doc", properties=["b", "c"]),
        ),
        @core.ComputationBinding::new(
          id=Some("seq"),
          target=@core.BindingTarget::Property(record="Doc", property="no"),
          spec=@core.ComputationSpec::ScopedSequence(
            @core.ScopedSequenceSpec::new(name="glob", scope=[
              @core.ScopedSequenceScopeItem::ScalarScope(
                name="tag",
                scalar_type=@core.ScalarType::String,
                path="tag",
              ),
            ]),
          ),
        ),
      ],
    ),
  ])
}

///|
/// Who runs, whose counters it has, and whether a timer of it is for no row
/// and for a row.
fn sta_table() -> Array[(ComputationOwner?, String?, Bool, Bool)] {
  let own = fn(id : String, target : ComputationTarget) {
    Some(ComputationOwner::{ id, target, })
  }
  let doc = fn(property : String) {
    ComputationTarget::Property(entity="Doc", property~)
  }
  [
    (None, None, false, false),
    (own("glob", Global("total")), None, true, false),
    (own("glob:x", Entity("Row")), None, true, true),
    (own("tie", Relation("Tie")), None, true, true),
    (own("prop", doc("a")), None, false, true),
    (
      own("props", Properties(record="Doc", properties=["b", "c"])),
      None,
      false,
      true,
    ),
    (own("seq", doc("no")), Some("glob"), false, true),
    // Registered directly, on a target no binding declares.
    (own("undeclared", doc("tag")), None, false, true),
  ]
}

///|
/// One piece of state of every kind.
let sta_slots : Array[@storage.InternalStateSlot] = [
  JoinItem(host_id="h", link_id="l"),
  Sum(host_id=Some("h")),
  Average(host_id=Some("h")),
  BooleanCounters(host_id=Some("h")),
  Extremum(host_id=Some("h")),
  StateMachine(host_id=Some("h")),
  RealTime(part=LastTime, host_id=Some("h")),
  RealTime(part=NextTime, host_id=Some("h")),
  RealTime(part=Generation, host_id=Some("h")),
  ProjectionKey(canonical_key="h"),
  ProjectionSource(source_alias="s", source_id="h"),
  TransformSource(source_id="h"),
  TransformIndex,
  SequenceCounter(scope_json="h"),
  Application(name="h"),
]

///|
/// The methods of a context that reach state. Each gives what it saw.
let sta_methods : Array[
  (
    String,
    async (ComputationContext, @storage.InternalStateSlot, @driver.SqlValue) -> @driver.SqlValue? raise Error,
  ),
] = [
  ("get", async fn(ctx, slot, _now) { ctx.get_internal_state(slot) }),
  ("lock", async fn(ctx, slot, _now) { ctx.lock_internal_state(slot) }),
  (
    "set",
    async fn(ctx, slot, _now) {
      ctx.set_internal_state(@kernel.Cap::mint(), slot, Int(-1L))
      None
    },
  ),
  (
    "compare and set",
    async fn(ctx, slot, now) {
      assert_true(
        ctx.atomic_compare_and_set_internal_state(slot, now, Int(-1L)),
      )
      None
    },
  ),
  (
    "increment",
    async fn(ctx, slot, _now) {
      Some(ctx.atomic_increment_internal_state(slot, Int(0L)))
    },
  ),
]

///|
async fn sta_on_both(
  name : String,
  body : async (&@driver.DatabaseDriver) -> Unit raise Error,
) -> Unit raise Error {
  let sqlite : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  body(sqlite)
  sqlite.close()
  let _ : Unit = @driver.with_isolated_pg_db(name, async fn(pg) { body(pg) })
}

///|
suberror StaRollback

///|
async test "state authorization: every method reaches the state of the computation that runs and no other" {
  sta_on_both("sta_state", async fn(driver) {
    let storage = @storage.ERStorage::new(sta_schema(), driver.dialect())
    storage.setup(driver)
    // Every kind of state under every name that occurs, each its own number.
    let seeds : Map[String, @driver.SqlValue] = Map([])
    for
      owner in [
        "glob", "glob:x", "tie", "prop", "props", "seq", "undeclared", "",
      ] {
      for slot in sta_slots {
        let key = @storage.internal_state_key(owner, slot)
        let value = @driver.SqlValue::Int(1000L + seeds.length().to_int64())
        seeds.set(key, value)
        storage.set_global_value(@kernel.Cap::mint(), driver, key, value)
      }
    }
    for row in sta_table() {
      let (owner, counters_of, _, _) = row
      for slot in sta_slots {
        // The table: state is under the id, counters under the declared name.
        let reached : String? = match (owner, slot) {
          (None, _) => None
          (Some(_), SequenceCounter(..)) => counters_of
          (Some(owner), _) => Some(owner.id)
        }
        for method_ in sta_methods {
          let (name, run) = method_
          let expected = match reached {
            None => ("refused", [])
            Some(reached) => {
              let key = @storage.internal_state_key(reached, slot)
              match name {
                "get" | "lock" | "increment" =>
                  ("saw " + Debug::to_repr(seeds.get(key)).to_string(), [])
                _ => ("saw None", [key])
              }
            }
          }
          let mut actual = ("", [])
          @driver.with_transaction(@kernel.Cap::mint(), driver, async fn(
            tx,
          ) raise Error {
            let ctx = ComputationContext::new(
              @kernel.Cap::mint(),
              storage~,
              tx~,
              now_ms=0L,
              active_owner=owner,
            )
            let now = match reached {
              Some(reached) =>
                seeds
                .get(@storage.internal_state_key(reached, slot))
                .unwrap_or(Null)
              None => Null
            }
            let outcome = try
              "saw " + Debug::to_repr(run(ctx, slot, now)).to_string()
            catch {
              RuntimeError::DerivedFieldWriteForbidden(..) => "refused"
              e => Debug::to_repr(e).to_string()
            }
            let changed = []
            let rows = tx.query(
              "SELECT \"key\", \"value_int\" FROM \"_RealDictionary_\" ORDER BY \"key\"",
              [],
            )
            assert_eq(rows.length(), seeds.length())
            for row in rows {
              let key = row.get("key").bind(@driver.SqlValue::as_text).unwrap()
              if row.get("value_int") != seeds.get(key) {
                changed.push(key)
              }
            }
            actual = (outcome, changed)
            raise StaRollback
          }) catch {
            StaRollback => ()
            e => raise e
          }
          assert_eq((owner, slot, name, actual), (owner, slot, name, expected))
        }
      }
    }
  })
}

///|
/// Keeps the timer requests it is handed.
priv struct StaTimers {
  requests : Array[TimerScheduleRequest]
}

///|
impl RuntimeHook for StaTimers with fn on_setup(_self, _storage, _driver) {
  ()
}

///|
impl RuntimeHook for StaTimers with fn before_commit(_self, _tx, _events) {
  ()
}

///|
impl RuntimeHook for StaTimers with fn after_commit(_self, _op, _events) {
  ()
}

///|
impl RuntimeHook for StaTimers with fn on_async_scheduled(
  _self,
  _ctx,
  _id,
  _target,
  _host_id,
  _payload,
) {
  ()
}

///|
impl RuntimeHook for StaTimers with fn keeps_timers(_self) {
  true
}

///|
impl RuntimeHook for StaTimers with fn on_schedule_timer(
  self,
  _tx,
  _ctx,
  request,
) {
  self.requests.push(request)
}

///|
async test "state authorization: a timer is of the computation that runs, on a row of the record it is on" {
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let storage = @storage.ERStorage::new(sta_schema(), driver.dialect())
  let own_names : Array[String?] = [None, Some(""), Some("b:1:h")]
  for row in sta_table() {
    let (owner, _, without_row, with_row) = row
    for host_id in [None, Some("h"), Some("")] {
      for name in own_names {
        for cancel in [false, true] {
          let timers = StaTimers::{ requests: [], }
          let outcome = @driver.with_transaction(@kernel.Cap::mint(), driver, async fn(
            tx,
          ) raise Error {
            let ctx = ComputationContext::new(
              @kernel.Cap::mint(),
              storage~,
              tx~,
              now_ms=0L,
              hooks=[timers],
              active_owner=owner,
            )
            ctx.schedule_timer(host_id~, due_at_ms=5L, name~, cancel~)
            // What it asked for is what a hook takes from it, and it knows
            // the timer again.
            for request in timers.requests {
              ctx.require_own_timer(request)
              assert_eq(
                ctx.own_timer(request.trigger_key),
                Some({ computation_id: owner.unwrap().id, name, host_id, }),
              )
            }
            "accepted"
          }) catch {
            RuntimeError::DerivedFieldWriteForbidden(entity~, ..) =>
              "refused on " + entity
            e => Debug::to_repr(e).to_string()
          }
          let allowed = if host_id is None { without_row } else { with_row }
          assert_eq(
            (owner, host_id, outcome),
            (
              owner,
              host_id,
              if allowed {
                "accepted"
              } else {
                "refused on _ScheduledTrigger_"
              },
            ),
          )
          assert_eq(timers.requests.length(), if allowed { 1 } else { 0 })
          for request in timers.requests {
            let owner = owner.unwrap()
            let record = match owner.target {
              Global(name) | Entity(name) | Relation(name) => name
              Property(entity~, ..) => entity
              Properties(record~, ..) => record
            }
            assert_eq(
              (
                request.computation_id,
                request.record_name,
                request.record_id,
                request.cancel,
              ),
              (owner.id, record, host_id.unwrap_or("__global__"), cancel),
            )
          }
        }
      }
    }
  }
  driver.close()
}

///|
async test "state authorization: the tables that hold state and timers are no records of a computation" {
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let storage = @storage.ERStorage::new(sta_schema(), driver.dialect())
  storage.setup(driver)
  let key = @storage.internal_state_key("tie", Application(name="h"))
  storage.set_global_value(@kernel.Cap::mint(), driver, key, Int(5L))
  let _ : Unit = @driver.with_transaction(@kernel.Cap::mint(), driver, async fn(
    tx,
  ) raise Error {
    let ctx = ComputationContext::new(
      @kernel.Cap::mint(),
      storage~,
      tx~,
      now_ms=0L,
      active_owner=Some({ id: "glob", target: Global("total"), }),
    )
    let refused = async fn(read : async () -> Unit raise Error) {
      try {
        read()
        false
      } catch {
        _ => true
      }
    }
    for table in ["_RealDictionary_", "_ScheduledTrigger_", "_Outbox_"] {
      assert_true(refused(async fn() { let _ = ctx.find_records(table) }))
      assert_true(
        refused(async fn() {
          let _ = ctx.find_one(table, @storage.MatchExp::All, for_update=true)
        }),
      )
      assert_true(refused(async fn() { let _ = ctx.find_relations(table) }))
      assert_true(
        refused(async fn() { let _ = ctx.find_relation_by_id(table, key) }),
      )
    }
    // Nor does the reader of dictionary entries give any of it.
    for
      key in [
        key, "__axiom_avg__:tie:h", "__axiom_ep_settled__:p:h", "__axiom_",
      ] {
      assert_true(refused(async fn() { let _ = ctx.get_global_value(key) }))
    }
    assert_eq(ctx.get_global_value("total"), None)
  })
  driver.close()
}
