// A rule about secrets reads what the application handed over once: what the
// framework then takes out, or refuses, is settled by that reading. The
// application may change the array it handed over while the framework waits for
// a statement; no secret comes out because of it.
//
// The change is made by the driver of the test right before a statement, so
// that no case depends on timing.

///|
/// `Host.vault` holds the id of a row of `Vault`. `Plain` has the columns of
/// `Vault`, none of them secret.
fn scl_schema() -> @core.Schema raise Error {
  @core.Schema::compile([
    @core.SchemaModule::new(
      "scl",
      entities=[
        @core.Entity::new("Host", properties=[@core.Property::string("vault")]),
        @core.Entity::new("Vault", properties=[
          @core.Property::string("code"),
          @core.Property::string(
            "token",
            sensitivity=@core.FieldSensitivity::Secret,
          ),
        ]),
        @core.Entity::new("Plain", properties=[
          @core.Property::string("code"),
          @core.Property::string("token"),
        ]),
      ],
      interactions=[
        @core.Interaction::public(
          name="Act",
          action=@core.Action::new("Act", kind=Custom("Act")),
          idempotency=Some(@core.IdempotencySpec::new("key")),
        ),
      ],
    ),
  ])
}

///|
fn scl_lookup(target : String) -> @storage.EquiJoinLookupSpec {
  @storage.EquiJoinLookupSpec::new(
    alias_name="v",
    target_entity=target,
    join_pairs=[
      @core.KeyEquiJoinPair::new(host_property="vault", source_property="id"),
    ],
    fields=["code", "token"],
  )
}

///|
/// An action looks a row with a secret up and hands what it read to its
/// `after_dispatch` handler, which returns it. While the row is being read, the
/// application takes the lookup out of its array, or puts one there that names
/// a record without secrets. Shown are the columns the action read and what is
/// kept with the idempotency key.
async test "lookups an action changes after handing them over do not bring a secret out" {
  let changes : Array[(String, (Array[@storage.EquiJoinLookupSpec]) -> Unit)] = [
    ("as given", _lookups => ()),
    ("cleared", lookups => lookups.clear()),
    ("replaced", lookups => lookups[0] = scl_lookup("Plain")),
  ]
  let actual : Array[String] = []
  for given in changes {
    let (name, change) = given
    actual.push(
      name +
      ": " +
      rcl_on_both("scl_lookups", async fn(inner) {
        let later : RclLater = { change: None, }
        let driver : RclDriver = { inner, later, }
        let ctrl = @computations.new_controller(scl_schema(), driver)
        ctrl.setup()
        let tw = ctrl.test_writer(@test_support.TestCap::mint())
        let _ = tw.create_fact(
          "Vault",
          Map([
            ("id", rcl_text("v1")),
            ("code", rcl_text("c1")),
            ("token", rcl_text("TOKEN-1")),
          ]),
        )
        let _ = tw.create_fact("Host", Map([("vault", rcl_text("v1"))]))
        let read : Ref[String] = { val: "-", }
        ctrl.register_action("Act", async fn(w, _ctx) {
          let hosts = w.find_records("Host")
          let lookups = [scl_lookup("Vault")]
          later.change = Some(() => change(lookups))
          let found = w.hydrate_lookups(hosts, lookups)
          read.val = match found[0].relations.get("v") {
            Some(One(Some(row))) =>
              ["code", "token"]
              .map(c => {
                row.fields.get(c).bind(@driver.SqlValue::as_text).unwrap_or("-")
              })
              .join("/")
            _ => "no row"
          }
        })
        ctrl.register_after_dispatch("Act", _ctx => {
          Map([("read", Json::string(read.val))])
        })
        let _ = ctrl.dispatch(
          "Act",
          @runtime.InteractionContext::new(
            payload=Map([("key", rcl_text("k"))]),
          ),
        )
        let changed = if later.change is None { "" } else { "NOT CHANGED " }
        let kept = inner
          .query(
            "SELECT \"context_json\" FROM \"" +
            @storage.dispatch_idempotency_table_name +
            "\"",
            [],
          )
          .map(r => {
            r.get("context_json").bind(@driver.SqlValue::as_text).unwrap_or("-")
          })
        "\{changed}read \{read.val}, kept \{kept.join(" ")}"
      }),
    )
  }
  let as_given = "read c1/-, kept {\"read\":\"c1/-\"}"
  assert_eq(
    actual.join("\n"),
    changes.map(given => given.0 + ": " + as_given).join("\n"),
  )
}

///|
/// An application asks for the handlers after a commit to run again and hands
/// over an event of a row with a secret, and a context with a field called as the
/// secret and one that is not. The first
/// handler, which is the application's too, changes what was handed over. Shown
/// is what the second handler is given: the columns of the row, and the context.
async test "events handed over to run the handlers after a commit again stay as given and without secrets" {
  let actual = rcl_on_both("scl_rerun", async fn(db) {
    let ctrl = @computations.new_controller(scl_schema(), db)
    let row = @storage.Record::new(
      fields=Map([("code", rcl_text("c1")), ("token", rcl_text("TOKEN-1"))]),
    )
    let events = [
      @storage.RecordMutationEvent::new(
        kind=Create,
        record_name="Vault",
        record_id="v",
        record=Some(row),
        old_record=None,
        changed_keys=["code", "token"],
      ),
    ]
    let said : Map[String, Json] = Map([
      ("said", Json::string("TOKEN-1")),
      ("token", Json::string("TOKEN-1")),
    ])
    let seen : Array[String] = []
    ctrl.register_post_commit("Act", _ctx => {
      row.fields["code"] = rcl_text("changed")
      said["said"] = Json::string("changed")
      events.clear()
      None
    })
    ctrl.register_post_commit("Act", ctx => {
      for event in ctx.mutations {
        let columns = event.record.unwrap().fields
        seen.push(
          "\{columns.length()} column, code \{columns.get("code").bind(@driver.SqlValue::as_text).unwrap_or("-")}",
        )
      }
      seen.push(Json::object(ctx.after_dispatch_context).stringify())
      None
    })
    ctrl.setup()
    let _ = ctrl.rerun_post_commit(
      "Act",
      @runtime.InteractionContext::new(),
      mutations=events,
      after_dispatch_context=said,
    )
    seen.join(", ")
  })
  assert_eq(actual, "1 column, code c1, {\"said\":\"TOKEN-1\"}")
}

///|
/// A change the application makes before the statement after `left` others,
/// once. Opening a transaction counts as a statement.
priv struct SclLater {
  mut left : Int32
  mut change : (() -> Unit)?
}

///|
fn SclLater::fire(self : SclLater) -> Unit {
  if self.change is Some(change) {
    if self.left == 0 {
      self.change = None
      change()
    } else {
      self.left = self.left - 1
    }
  }
}

///|
priv struct SclTx {
  inner : &@driver.TransactionConn
  later : SclLater
}

///|
impl @driver.TransactionConn for SclTx with fn tx_id(self) {
  self.inner.tx_id()
}

///|
impl @driver.TransactionConn for SclTx with fn isolation(self) {
  self.inner.isolation()
}

///|
impl @driver.TransactionConn for SclTx with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.TransactionConn for SclTx with fn query(self, sql, params) {
  self.later.fire()
  self.inner.query(sql, params)
}

///|
impl @driver.TransactionConn for SclTx with fn execute(self, sql, params) {
  self.later.fire()
  self.inner.execute(sql, params)
}

///|
impl @driver.TransactionConn for SclTx with fn savepoint(self, name) {
  self.inner.savepoint(name)
}

///|
impl @driver.TransactionConn for SclTx with fn release_savepoint(self, name) {
  self.inner.release_savepoint(name)
}

///|
impl @driver.TransactionConn for SclTx with fn rollback_to_savepoint(self, name) {
  self.inner.rollback_to_savepoint(name)
}

///|
priv struct SclDriver {
  inner : &@driver.DatabaseDriver
  later : SclLater
}

///|
impl @driver.DatabaseDriver for SclDriver with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.DatabaseDriver for SclDriver with fn capabilities(self) {
  self.inner.capabilities()
}

///|
impl @driver.DatabaseDriver for SclDriver with fn query(self, sql, params) {
  self.later.fire()
  self.inner.query(sql, params)
}

///|
impl @driver.DatabaseDriver for SclDriver with fn execute(self, sql, params) {
  self.later.fire()
  self.inner.execute(sql, params)
}

///|
impl @driver.DatabaseDriver for SclDriver with fn begin_transaction(
  self,
  isolation,
) {
  self.later.fire()
  let tx : SclTx = {
    inner: self.inner.begin_transaction(isolation),
    later: self.later,
  }
  tx
}

///|
impl @driver.DatabaseDriver for SclDriver with fn commit(self, tx) {
  self.inner.commit(tx)
}

///|
impl @driver.DatabaseDriver for SclDriver with fn rollback(self, tx) {
  self.inner.rollback(tx)
}

///|
impl @driver.DatabaseDriver for SclDriver with fn close(self) {
  self.inner.close()
}

///|
impl @driver.DatabaseDriver for SclDriver with fn try_acquire_advisory_lock(
  self,
  key,
) {
  self.inner.try_acquire_advisory_lock(key)
}

///|
/// A `Get` query ordered by the distance to a vector that is not secret and
/// returning that distance. Before each statement of the dispatch in turn the
/// application orders it by the distance to a secret vector instead, which the
/// query would refuse from the start. The row has distance 0 to the vector that
/// is not secret and 1 to the secret one. The policy of the data has no
/// modifier, or one that is merged with that of the query.
/// SQLite has no distances, so this runs on PostgreSQL alone.
async test "an order a Get query changes after handing it over does not return the distance to a secret vector" {
  let actual : Array[String] = []
  let modifiers : Array[Json?] = [
    None,
    Some(Json::object(Map([("limit", Json::number(5))]))),
  ]
  for modifier in modifiers {
    actual.push(
      @driver.with_isolated_pg_db("scl_order", async fn(pg) {
        let inner : &@driver.DatabaseDriver = pg
        let _ = inner.execute("CREATE EXTENSION IF NOT EXISTS vector", [])
        let later : SclLater = { left: 0, change: None, }
        let driver : SclDriver = { inner, later, }
        let vec3 = @core.CustomPropertyTypeDesc::new(
          "scl_vec3",
          sqlite_type="TEXT",
          postgres_type="vector(3)",
        )
        let schema = @core.Schema::new(
          entities=[
            @core.Entity::new("Doc", properties=[
              @core.Property::custom("open", vec3),
              @core.Property::custom(
                "hidden",
                vec3,
                sensitivity=@core.FieldSensitivity::Secret,
              ),
            ]),
          ],
          interactions=[
            @core.Interaction::new(
              name="List",
              action=@core.Action::new("List", kind=Get),
              data=Some(
                @core.Data::new(
                  "Doc",
                  policy=Some(@core.DataPolicy::new(modifier~)),
                ),
              ),
              visibility=Public,
            ),
          ],
          custom_property_types=[vec3],
        )
        let ctrl = @computations.new_controller(schema, driver)
        ctrl.setup()
        let _ = ctrl
          .test_writer(@test_support.TestCap::mint())
          .create_fact(
            "Doc",
            Map([("open", rcl_text("[1,0,0]")), ("hidden", rcl_text("[0,1,0]"))]),
          )
        let seen : Array[String] = []
        let mut changed = true
        while changed {
          let by = fn(property : String) {
            @storage.OrderBy::distance(property, [1.0, 0.0, 0.0])
          }
          let order_by = [by("open")]
          later.left = seen.length()
          later.change = Some(() => order_by[0] = by("hidden"))
          let result = ctrl.dispatch(
            "List",
            @runtime.InteractionContext::new(),
            options=@runtime.DispatchOptions::new(
              query=Some(
                @runtime.GetQueryOptions::new(
                  modifier=Some(@storage.Modifier::new(order_by~)),
                  include_distance_as=Some("distance"),
                  iterative_scan=Some(RelaxedOrder),
                ),
              ),
            ),
          )
          changed = later.change is None
          later.change = None
          if changed {
            seen.push(@debug.to_string(result.data[0].get("distance")))
          }
        }
        // The transaction, the setting for the scan and the query.
        "\{seen.length()} statements: " + seen.join(", ")
      }),
    )
  }
  let as_given = "3 statements: Some(Float(0)), Some(Float(0)), Some(Float(0))"
  assert_eq(actual.join("\n"), "\{as_given}\n\{as_given}")
}
