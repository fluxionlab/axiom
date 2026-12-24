///|
/// The application catches the error of a statement and goes on. In PostgreSQL the transaction
/// is lost with that statement, and `COMMIT` rolls it back without an error. Nothing of it is
/// then told as committed: no result, no post-commit phase, no replay under its key.

///|
fn lost_schema() -> @core.Schema raise @core.SchemaError {
  let payload = @core.Payload::new([
    @core.PayloadItem::new(
      "key",
      @core.PayloadItemType::Scalar(@core.ScalarType::String),
    ),
  ])
  let interaction = fn(name : String) {
    @core.Interaction::public(
      name~,
      action=@core.Action::new(name, kind=@core.ActionKind::Create),
      payload=Some(payload),
      idempotency=Some(
        @core.IdempotencySpec::new("payload.key", scope=InteractionScope),
      ),
    )
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "lost_commit",
      entities=[
        @core.Entity::new("LostBox", properties=[
          @core.Property::string("name"),
          @core.Property::int("size"),
        ]),
      ],
      interactions=[interaction("Put"), interaction("PutThenRead")],
    ),
  ])
}

///|
/// Hears of every transaction that committed or was rolled back.
priv struct LostHook {
  told : Array[String]
}

///|
impl @runtime.RuntimeHook for LostHook with fn on_setup(
  _self,
  _storage,
  _driver,
) {
  ()
}

///|
impl @runtime.RuntimeHook for LostHook with fn after_propagation_before_finalize(
  _self,
  _ctx,
  _events,
) {
  []
}

///|
impl @runtime.RuntimeHook for LostHook with fn before_commit(
  _self,
  _tx,
  _events,
) {
  ()
}

///|
impl @runtime.RuntimeHook for LostHook with fn after_commit(self, _id, _events) {
  self.told.push("after_commit")
}

///|
impl @runtime.RuntimeHook for LostHook with fn on_rollback(self, _tx_id) {
  self.told.push("on_rollback")
}

///|
impl @runtime.RuntimeHook for LostHook with fn on_async_scheduled(
  _self,
  _ctx,
  _comp_id,
  _target,
  _host_id,
  _payload,
) {
  ()
}

///|
/// Matches no row: a comparison PostgreSQL refuses, and SQLite answers.
let lost_match : @storage.MatchExp = Eq("size", Text("not a number"))

///|
/// `Put` writes a row; `PutThenRead` does, and then catches the error of a read.
async fn lost_controller(
  db : &@driver.DatabaseDriver,
  told : Array[String],
) -> @runtime.Controller {
  let ctrl = @runtime.Controller::new(lost_schema(), db, @kernel.Cap::mint())
  for name in ["Put", "PutThenRead"] {
    ctrl.register_action(name, async fn(write, _ctx) {
      let _ = write.create_fact(
        "LostBox",
        Map([
          ("name", @driver.SqlValue::Text(name)),
          ("size", @driver.SqlValue::Int(1L)),
        ]),
      )
      if name == "PutThenRead" {
        let _ = write.find_records("LostBox", match_exp=lost_match) catch {
          _ => []
        }
      }
    })
    ctrl.register_post_commit(name, fn(_ctx) {
      told.push("post_commit")
      None
    })
  }
  let hook : LostHook = { told, }
  ctrl.register_hook(hook)
  ctrl.setup()
  told.clear()
  ctrl
}

///|
fn lost_key(key : String) -> @runtime.InteractionContext {
  @runtime.InteractionContext::new(
    payload=Map([("key", @driver.SqlValue::Text(key))]),
  )
}

///|
async fn lost_said(f : async () -> String) -> String {
  f() catch {
    @runtime.RuntimeError::Driver(RetryableConflict(..)) => "a conflict"
    _ => "refused"
  }
}

///|
fn lost_results(results : Array[@runtime.DispatchResult]) -> String {
  results
  .map(r => {
    r.interaction_name +
    (if r.outcome == Some(Replayed) { " replayed" } else { " applied" })
  })
  .join(",")
}

///|
async test "lost commit: a business transaction whose body caught the error of a read" {
  for in_savepoint in [false, true] {
    on_both_dbs("lost_bt", async fn(db, on) {
      let told : Array[String] = []
      let ctrl = lost_controller(db, told)
      let run = async fn(reads : Bool) {
        lost_said(async fn() {
          let done = ctrl.run_in_business_transaction(
            @runtime.BusinessTransactionOptions::new(name="lost"),
            async fn(bt) {
              let body = async fn(scope : @runtime.BusinessTransactionScope) {
                let _ = scope.dispatch("Put", lost_key("one"))
                if reads {
                  let _ = scope.find_records("LostBox", match_exp=lost_match) catch {
                    _ => []
                  }
                }
              }
              if in_savepoint {
                bt.with_savepoint(body)
              } else {
                body(bt)
              }
            },
          )
          "committed " + lost_results(done.dispatch_results)
        })
      }
      let first = run(true)
      // A savepoint that is taken back tells the hooks so as well
      let first_told = told.filter(what => what != "on_rollback").join(",")
      assert_eq(told.contains("on_rollback"), on == "PostgreSQL")
      let first_rows = ctrl.count("LostBox")
      // Under the same key: applied where the first one was lost
      let second = run(false)
      let got = (
        on,
        in_savepoint,
        first,
        first_told,
        first_rows,
        second,
        ctrl.count("LostBox"),
      )
      if on == "SQLite" {
        // The read is answered there, and nothing is lost. A replay is no result of its own
        assert_eq(
          got,
          (
            on, in_savepoint, "committed Put applied", "post_commit,after_commit",
            1L, "committed ", 1L,
          ),
        )
      } else {
        assert_eq(
          got,
          (on, in_savepoint, "refused", "", 0L, "committed Put applied", 1L),
        )
      }
    })
  }
}

///|
async test "lost commit: a dispatch whose action caught the error of a read" {
  @driver.with_isolated_pg_db("lost_dispatch", async fn(pg) {
    let told : Array[String] = []
    let ctrl = lost_controller(pg, told)
    let said = lost_said(async fn() {
      lost_results([ctrl.dispatch("PutThenRead", lost_key("one"))])
    })
    assert_eq((said, ctrl.count("LostBox")), ("refused", 0L))
    assert_false(told.contains("after_commit") || told.contains("post_commit"))
  })
}

///|
/// A row this transaction has read is changed by another one, and it then asks to lock it. The
/// conflict it caught is what the caller gets, so that it can run the transaction again.
async test "lost commit: a conflict the body caught is a conflict" {
  @driver.with_isolated_pg_db("lost_conflict", async fn(pg) {
    let db : &@driver.DatabaseDriver = pg
    let told : Array[String] = []
    let ctrl = lost_controller(db, told)
    let _ = ctrl.dispatch("Put", lost_key("before"))
    let caught = Ref(0)
    let run = async fn() {
      lost_said(async fn() {
        let done = ctrl.run_in_business_transaction(
          @runtime.BusinessTransactionOptions::new(
            name="lost",
            isolation=Serializable,
          ),
          async fn(bt) {
            let _ = bt.dispatch("Put", lost_key("one"))
            let _ = bt.find_records("LostBox")
            if caught.val == 0 {
              let _ = db.execute("UPDATE \"LostBox\" SET \"size\" = 2", [])
            }
            let _ = bt.find_records("LostBox", for_update=true) catch {
              _ => {
                caught.val = caught.val + 1
                []
              }
            }
          },
        )
        "committed " + lost_results(done.dispatch_results)
      })
    }
    assert_eq((run(), caught.val, ctrl.count("LostBox")), ("a conflict", 1, 1L))
    assert_eq(
      (run(), caught.val, ctrl.count("LostBox")),
      ("committed Put applied", 1, 2L),
    )
  })
}
