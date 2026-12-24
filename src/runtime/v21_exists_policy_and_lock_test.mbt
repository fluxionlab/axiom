///|
/// Axiom v2.1 runtime `BoolExp::Exists` / `BoolExp::NotExists` end-to-end tests:
/// - `DataPolicy.match_exp` on `Get` interaction (zero-write `ReadOnlyQuery`, SQL count = 1,
///   with nested `HierarchyMatch` + caller `MatchExp` conjunction)
/// - `AdmissionSnapshot.MatchLock` with `BoolExp::Exists` / `BoolExp::NotExists` (including
///   PostgreSQL `FOR UPDATE` locking + locked snapshot inspection inside condition handler)
/// - Verified identically on SQLite and real PostgreSQL (`127.0.0.1:55439`) across `native` and `js`.

///|
priv struct RtExistsCounter {
  mut queries : Int32
  mut executes : Int32
  mut tx_count : Int32
}

///|
fn RtExistsCounter::new() -> RtExistsCounter {
  { queries: 0, executes: 0, tx_count: 0, }
}

///|
fn RtExistsCounter::reset(self : RtExistsCounter) -> Unit {
  self.queries = 0
  self.executes = 0
  self.tx_count = 0
}

///|
fn RtExistsCounter::total(self : RtExistsCounter) -> Int32 {
  self.queries + self.executes
}

///|
priv struct RtExistsCountingDriver {
  inner : &@driver.DatabaseDriver
  counter : RtExistsCounter
}

///|
fn RtExistsCountingDriver::wrap(
  inner : &@driver.DatabaseDriver,
) -> RtExistsCountingDriver {
  { inner, counter: RtExistsCounter::new(), }
}

///|
impl @driver.DatabaseDriver for RtExistsCountingDriver with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.DatabaseDriver for RtExistsCountingDriver with fn capabilities(
  self,
) {
  self.inner.capabilities()
}

///|
impl @driver.DatabaseDriver for RtExistsCountingDriver with fn query(
  self,
  sql,
  params,
) {
  self.counter.queries = self.counter.queries + 1
  self.inner.query(sql, params)
}

///|
impl @driver.DatabaseDriver for RtExistsCountingDriver with fn execute(
  self,
  sql,
  params,
) {
  self.counter.executes = self.counter.executes + 1
  self.inner.execute(sql, params)
}

///|
impl @driver.DatabaseDriver for RtExistsCountingDriver with fn begin_transaction(
  self,
  isolation,
) {
  self.counter.tx_count = self.counter.tx_count + 1
  self.inner.begin_transaction(isolation)
}

///|
impl @driver.DatabaseDriver for RtExistsCountingDriver with fn commit(self, tx) {
  self.inner.commit(tx)
}

///|
impl @driver.DatabaseDriver for RtExistsCountingDriver with fn rollback(
  self,
  tx,
) {
  self.inner.rollback(tx)
}

///|
impl @driver.DatabaseDriver for RtExistsCountingDriver with fn close(self) {
  self.inner.close()
}

///|
impl @driver.DatabaseDriver for RtExistsCountingDriver with fn try_acquire_advisory_lock(
  self,
  lock_key,
) {
  self.inner.try_acquire_advisory_lock(lock_key)
}

///|
async fn run_runtime_exists_policy_and_lock_suite(
  raw_driver : &@driver.DatabaseDriver,
) -> Unit {
  let folder = @core.Entity::new("RtExFolder", properties=[
    @core.Property::string("parent_id", nullable=true),
    @core.Property::string("title"),
  ])
  let doc = @core.Entity::new("RtExDoc", properties=[
    @core.Property::string("folder_id"),
    @core.Property::string("title"),
    @core.Property::string("status"),
  ])
  let acl = @core.Entity::new("RtExAcl", properties=[
    @core.Property::string("folder_id"),
    @core.Property::string("role"),
    @core.Property::boolean("active"),
  ])
  let active_acl = @core.Entity::filtered(
    "RtExActiveAcl",
    base_entity="RtExAcl",
    match_exp=@core.BoolExp::atom(
      "active",
      @core.MatchOp::eq(Json::boolean(true)),
    ),
  )

  let get_accessible_docs = @core.Interaction::new(
    name="get_rt_ex_docs",
    action=@core.Action::new("get_rt_ex_docs", kind=@core.ActionKind::Get),
    visibility=@core.InteractionVisibility::Public,
    data=Some(
      @core.Data::new(
        "RtExDoc",
        policy=Some(
          @core.DataPolicy::new(
            match_exp=Some(
              @core.BoolExp::exists(
                target_entity="RtExActiveAcl",
                join_pairs=[
                  @core.KeyEquiJoinPair::new(
                    host_property="folder_id",
                    source_property="folder_id",
                  ),
                ],
                filter=@core.BoolExp::and_(
                  @core.BoolExp::atom(
                    "role",
                    @core.MatchOp::eq(Json::string("reader")),
                  ),
                  @core.BoolExp::exists(
                    target_entity="RtExFolder",
                    join_pairs=[
                      @core.KeyEquiJoinPair::new(
                        host_property="folder_id",
                        source_property="id",
                      ),
                    ],
                    filter=@core.BoolExp::hierarchy_match(
                      parent_key="parent_id",
                      root_id=Json::string("rf-root"),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  )

  let lock_ungranted_docs = @core.Interaction::new(
    name="archive_ungranted_docs",
    action=@core.Action::new(
      "archive_ungranted_docs",
      kind=@core.ActionKind::Custom("archive_ungranted_docs"),
    ),
    visibility=@core.InteractionVisibility::Protected,
    conditions=Some(
      @core.Conditions::Single(
        @core.Condition::new(
          "has_ungranted_docs",
          handler_name=Some("check_ungranted_snapshot"),
        ),
      ),
    ),
    admission_snapshot=Some(
      @core.AdmissionSnapshot::new([
        @core.AdmissionLockMode::MatchLock(
          record_name="RtExDoc",
          match_exp=@core.BoolExp::not_exists(target_entity="RtExActiveAcl", join_pairs=[
            @core.KeyEquiJoinPair::new(
              host_property="folder_id",
              source_property="folder_id",
            ),
          ]),
          attribute_query=["*"],
        ),
      ]),
    ),
  )

  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "rt_ex_mod",
      entities=[folder, doc, acl, active_acl],
      interactions=[get_accessible_docs, lock_ungranted_docs],
    ),
  ])

  let counting = RtExistsCountingDriver::wrap(raw_driver)
  let ctrl = @runtime.Controller::new(schema, counting, @kernel.Cap::mint())

  let locked_ids_seen : Array[String] = []
  ctrl.register_policy_condition("check_ungranted_snapshot", fn(cctx) {
    locked_ids_seen.clear()
    for rec in cctx.get_locked_records("RtExDoc") {
      match rec.id() {
        Some(id) => locked_ids_seen.push(id)
        None => ()
      }
    }
    locked_ids_seen.sort()
    if locked_ids_seen.length() > 0 {
      @runtime.PolicyDecision::Allow
    } else {
      @runtime.PolicyDecision::deny(code="no_ungranted_docs")
    }
  })

  ctrl.register_action("archive_ungranted_docs", async fn(wctx, _ctx) {
    let _ = wctx.update_fact(
      "RtExDoc",
      @storage.MatchExp::not_exists(target_entity="RtExActiveAcl", join_pairs=[
        @core.KeyEquiJoinPair::new(
          host_property="folder_id",
          source_property="folder_id",
        ),
      ]),
      Map([("status", @driver.SqlValue::Text("archived"))]),
    )
  })
  ctrl.setup()

  // Seed folders, docs, and ACLs via ERStorage directly on raw_driver
  let evs : Array[@storage.RecordMutationEvent] = []
  let _ = ctrl
    .storage(@kernel.Cap::mint())
    .create(
      @kernel.Cap::mint(),
      raw_driver,
      "RtExFolder",
      Map([
        ("id", @driver.SqlValue::Text("rf-root")),
        ("parent_id", @driver.SqlValue::Null),
        ("title", @driver.SqlValue::Text("Root")),
      ]),
      evs,
    )
  let _ = ctrl
    .storage(@kernel.Cap::mint())
    .create(
      @kernel.Cap::mint(),
      raw_driver,
      "RtExFolder",
      Map([
        ("id", @driver.SqlValue::Text("rf-sub")),
        ("parent_id", @driver.SqlValue::Text("rf-root")),
        ("title", @driver.SqlValue::Text("Sub")),
      ]),
      evs,
    )
  let _ = ctrl
    .storage(@kernel.Cap::mint())
    .create(
      @kernel.Cap::mint(),
      raw_driver,
      "RtExFolder",
      Map([
        ("id", @driver.SqlValue::Text("rf-outside")),
        ("parent_id", @driver.SqlValue::Null),
        ("title", @driver.SqlValue::Text("Outside")),
      ]),
      evs,
    )

  let _ = ctrl
    .storage(@kernel.Cap::mint())
    .create(
      @kernel.Cap::mint(),
      raw_driver,
      "RtExDoc",
      Map([
        ("id", @driver.SqlValue::Text("rd-1")),
        ("folder_id", @driver.SqlValue::Text("rf-sub")),
        ("title", @driver.SqlValue::Text("Allowed Spec")),
        ("status", @driver.SqlValue::Text("active")),
      ]),
      evs,
    )
  let _ = ctrl
    .storage(@kernel.Cap::mint())
    .create(
      @kernel.Cap::mint(),
      raw_driver,
      "RtExDoc",
      Map([
        ("id", @driver.SqlValue::Text("rd-2")),
        ("folder_id", @driver.SqlValue::Text("rf-outside")),
        ("title", @driver.SqlValue::Text("Outside Grant Doc")),
        ("status", @driver.SqlValue::Text("active")),
      ]),
      evs,
    )
  let _ = ctrl
    .storage(@kernel.Cap::mint())
    .create(
      @kernel.Cap::mint(),
      raw_driver,
      "RtExDoc",
      Map([
        ("id", @driver.SqlValue::Text("rd-3")),
        ("folder_id", @driver.SqlValue::Text("rf-root")),
        ("title", @driver.SqlValue::Text("Ungranted Doc")),
        ("status", @driver.SqlValue::Text("active")),
      ]),
      evs,
    )

  let _ = ctrl
    .storage(@kernel.Cap::mint())
    .create(
      @kernel.Cap::mint(),
      raw_driver,
      "RtExAcl",
      Map([
        ("id", @driver.SqlValue::Text("ra-1")),
        ("folder_id", @driver.SqlValue::Text("rf-sub")),
        ("role", @driver.SqlValue::Text("reader")),
        ("active", @driver.SqlValue::Bool(true)),
      ]),
      evs,
    )
  let _ = ctrl
    .storage(@kernel.Cap::mint())
    .create(
      @kernel.Cap::mint(),
      raw_driver,
      "RtExAcl",
      Map([
        ("id", @driver.SqlValue::Text("ra-2")),
        ("folder_id", @driver.SqlValue::Text("rf-outside")),
        ("role", @driver.SqlValue::Text("reader")),
        ("active", @driver.SqlValue::Bool(true)),
      ]),
      evs,
    )
  // Inactive ACL on rf-root -> rd-3 has NO active ACL
  let _ = ctrl
    .storage(@kernel.Cap::mint())
    .create(
      @kernel.Cap::mint(),
      raw_driver,
      "RtExAcl",
      Map([
        ("id", @driver.SqlValue::Text("ra-3")),
        ("folder_id", @driver.SqlValue::Text("rf-root")),
        ("role", @driver.SqlValue::Text("reader")),
        ("active", @driver.SqlValue::Bool(false)),
      ]),
      evs,
    )

  // 1. Get interaction with DataPolicy(Exists + nested HierarchyMatch):
  //    Zero-write ReadOnlyQuery executes strictly 1 SQL query and returns ONLY rd-1
  counting.counter.reset()
  let res_get = ctrl.dispatch(
    "get_rt_ex_docs",
    @runtime.InteractionContext::new(),
    options=@runtime.DispatchOptions::new(
      query=Some(
        @runtime.GetQueryOptions::new(
          match_exp=Some(
            @storage.MatchExp::Eq("status", @driver.SqlValue::Text("active")),
          ),
        ),
      ),
    ),
  )
  assert_eq(counting.counter.total(), 1)
  assert_eq(counting.counter.executes, 0)
  assert_eq(counting.counter.tx_count, 0)
  let returned_ids : Array[String] = []
  for r in res_get.data {
    returned_ids.push(r.id().unwrap())
  }
  assert_eq(returned_ids, ["rd-1"])

  // 2. Write interaction with AdmissionSnapshot.MatchLock(NotExists):
  //    Locks rd-3 (FOR UPDATE on PG), condition inspects snapshot, action archives rd-3
  let res_write = ctrl.dispatch(
    "archive_ungranted_docs",
    @runtime.InteractionContext::new(),
  )
  assert_eq(res_write.interaction_name, "archive_ungranted_docs")
  assert_eq(locked_ids_seen, ["rd-3"])

  let archived = ctrl.find_records(
    "RtExDoc",
    match_exp=@storage.MatchExp::Eq(
      "status",
      @driver.SqlValue::Text("archived"),
    ),
  )
  assert_eq(archived.length(), 1)
  assert_eq(archived[0].id(), Some("rd-3"))
}

///|
async test "runtime: Exists/NotExists in DataPolicy (1-SQL ReadOnlyQuery) and AdmissionSnapshot.MatchLock on SQLite and PostgreSQL" {
  let sqlite = @driver.SqliteDriver::open_memory()
  run_runtime_exists_policy_and_lock_suite(sqlite)
  @driver.DatabaseDriver::close(sqlite)

  @driver.with_isolated_pg_db("v21_exists_runtime_policy_lock", async fn(pg) {
    run_runtime_exists_policy_and_lock_suite(pg)
  })
}
