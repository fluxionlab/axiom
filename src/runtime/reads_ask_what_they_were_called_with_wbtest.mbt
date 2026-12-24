// A read answers what it was asked when it was called. In one transaction the operations of an
// action, or of a computation, take turns: a read that is called while another is at work waits,
// and whoever called it may change the arrays it was asked with meanwhile.
//
// Every read that is given an array, on SQLite and on PostgreSQL.

///|
/// Gives way to the other tasks before each statement.
priv struct RawTx {
  inner : &@driver.TransactionConn
}

///|
impl @driver.TransactionConn for RawTx with fn tx_id(self) {
  self.inner.tx_id()
}

///|
impl @driver.TransactionConn for RawTx with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.TransactionConn for RawTx with fn isolation(self) {
  self.inner.isolation()
}

///|
impl @driver.TransactionConn for RawTx with fn query(self, sql, params) {
  @async.pause()
  self.inner.query(sql, params)
}

///|
impl @driver.TransactionConn for RawTx with fn execute(self, sql, params) {
  @async.pause()
  self.inner.execute(sql, params)
}

///|
impl @driver.TransactionConn for RawTx with fn savepoint(self, name) {
  self.inner.savepoint(name)
}

///|
impl @driver.TransactionConn for RawTx with fn release_savepoint(self, name) {
  self.inner.release_savepoint(name)
}

///|
impl @driver.TransactionConn for RawTx with fn rollback_to_savepoint(self, name) {
  self.inner.rollback_to_savepoint(name)
}

///|
priv struct RawDriver {
  inner : &@driver.DatabaseDriver
}

///|
impl @driver.DatabaseDriver for RawDriver with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.DatabaseDriver for RawDriver with fn capabilities(self) {
  self.inner.capabilities()
}

///|
impl @driver.DatabaseDriver for RawDriver with fn query(self, sql, params) {
  self.inner.query(sql, params)
}

///|
impl @driver.DatabaseDriver for RawDriver with fn execute(self, sql, params) {
  self.inner.execute(sql, params)
}

///|
impl @driver.DatabaseDriver for RawDriver with fn begin_transaction(
  self,
  isolation,
) {
  RawTx::{ inner: self.inner.begin_transaction(isolation), }
}

///|
impl @driver.DatabaseDriver for RawDriver with fn commit(self, tx) {
  self.inner.commit(tx)
}

///|
impl @driver.DatabaseDriver for RawDriver with fn rollback(self, tx) {
  self.inner.rollback(tx)
}

///|
impl @driver.DatabaseDriver for RawDriver with fn close(self) {
  self.inner.close()
}

///|
fn raw_text(text : String) -> @driver.SqlValue {
  Text(text)
}

///|
/// Members `a`, `b` and `c`, of the team `t`, whom `a` and `b` know as `one` and `two`. `asked` runs
/// where the condition of the `Get` is asked.
async fn raw_app(
  db : &@driver.DatabaseDriver,
  asked~ : () -> Unit = () => (),
) -> Controller raise Error {
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "raw",
      entities=[
        @core.Entity::new("Member", properties=[
          @core.Property::string("n"),
          @core.Property::string("team"),
        ]),
        @core.Entity::new("Team", properties=[@core.Property::string("n")]),
      ],
      relations=[
        @core.Relation::new(
          name=Some("Knows"),
          source="Member",
          source_property="knows",
          target="Team",
          target_property="known_by",
          cardinality=ManyToMany,
          properties=[@core.Property::string("as_what")],
        ),
      ],
      interactions=[
        @core.Interaction::public(name="Go", action=@core.Action::new("go")),
        @core.Interaction::public(
          name="List",
          action=@core.Action::new("list", kind=Get),
          data=Some(@core.Data::new("Member")),
          conditions=Some(
            @core.Conditions::single(
              @core.Condition::new("asked", handler_name=Some("asked")),
            ),
          ),
        ),
      ],
    ),
  ])
  let ctrl = Controller::new(
    schema,
    RawDriver::{ inner: db, },
    @kernel.Cap::mint(),
  )
  ctrl.register_condition("asked", _c => {
    asked()
    true
  })
  ctrl.setup()
  let writer = ctrl.test_writer(@test_support.TestCap::mint())
  let _ = writer.create_fact(
    "Team",
    Map([("id", raw_text("t")), ("n", raw_text("t"))]),
  )
  for id in ["a", "b", "c"] {
    let _ = writer.create_fact(
      "Member",
      Map([("id", raw_text(id)), ("n", raw_text(id)), ("team", raw_text("t"))]),
    )
  }
  for link in [("a", "one"), ("b", "two")] {
    let _ = writer.create_relation(
      "Knows",
      link.0,
      "t",
      properties=Map([("as_what", raw_text(link.1))]),
    )
  }
  ctrl
}

///|
/// What the reads are asked with, for the members `a` and `b` in descending order.
priv struct RawAsked {
  ids : Array[@driver.SqlValue]
  fields : Array[String]
  order : Array[@storage.OrderBy]
  group : Array[String]
  metrics : Array[@storage.AggregateMetric]
  rows : Array[@storage.Record]
  lookups : Array[@storage.EquiJoinLookupSpec]
  lookup_fields : Array[String]
  locks : Array[LockRecordTarget]
  link : Array[(String, @driver.SqlValue)]
}

///|
fn RawAsked::new() -> RawAsked {
  let lookup_fields = ["n"]
  {
    ids: [raw_text("a"), raw_text("b")],
    fields: ["id", "n"],
    order: [@storage.OrderBy::desc("n")],
    group: ["n"],
    metrics: [@storage.AggregateMetric::count_all(alias_name="many")],
    rows: [
      @storage.Record::new(
        fields=Map([("id", raw_text("a")), ("team", raw_text("t"))]),
      ),
    ],
    lookups: [
      @storage.EquiJoinLookupSpec::new(
        alias_name="of",
        target_entity="Team",
        join_pairs=[
          @core.KeyEquiJoinPair::new(host_property="team", source_property="id"),
        ],
        fields=lookup_fields,
      ),
    ],
    lookup_fields,
    locks: [LockRecordTarget::new("Member", "a")],
    link: [("as_what", raw_text("one"))],
  }
}

///|
fn RawAsked::change(self : RawAsked) -> Unit {
  self.ids.clear()
  self.ids.push(raw_text("c"))
  self.fields.clear()
  self.fields.push("id")
  self.order.clear()
  self.order.push(@storage.OrderBy::asc("n"))
  self.group.clear()
  self.group.push("team")
  self.metrics.clear()
  self.metrics.push(@storage.AggregateMetric::max("last", "n"))
  self.rows[0].fields.set("team", raw_text("nobody"))
  self.rows.push(@storage.Record::new())
  self.lookup_fields.clear()
  self.lookup_fields.push("id")
  self.lookups.clear()
  self.locks.clear()
  self.locks.push(LockRecordTarget::new("Member", "b"))
  self.link.clear()
  self.link.push(("as_what", raw_text("two")))
}

///|
fn RawAsked::those(self : RawAsked) -> @storage.MatchExp {
  In("id", self.ids)
}

///|
fn RawAsked::aggregate(self : RawAsked) -> @storage.AggregateRequest {
  @storage.AggregateRequest::new(
    match_exp=self.those(),
    group_by=self.group,
    metrics=self.metrics,
    order_by=self.order,
  )
}

///|
fn raw_fields(fields : Map[String, @driver.SqlValue]) -> String {
  let parts = fields
    .iter()
    .map(field => {
      match field.1 {
        Text(text) => "\{field.0}=\{text}"
        Int(number) => "\{field.0}=\{number}"
        other => "\{field.0}=\{@debug.to_string(other)}"
      }
    })
    .to_array()
  parts.sort_by((a, b) => a.lexical_compare(b))
  parts.join(" ")
}

///|
fn raw_rows(rows : Array[@storage.Record]) -> String {
  rows.map(row => raw_fields(row.fields)).join(", ")
}

///|
fn raw_groups(rows : Array[@storage.AggregateRow]) -> String {
  rows
  .map(row => raw_fields(row.group_keys) + " " + raw_fields(row.metrics))
  .join(", ")
}

///|
fn raw_hydrated(rows : Array[@storage.Record]) -> String {
  rows
  .map(row => {
    match row.relations.get("of") {
      Some(One(Some(team))) => "of " + raw_fields(team.fields)
      other => @debug.to_string(other)
    }
  })
  .join(", ")
}

///|
/// Calls each of `reads` while `write` is at work, and changes what they are asked with before it
/// has ended. Gives what they answer.
async fn raw_answers(
  asked : RawAsked,
  write : async () -> Unit,
  reads : Array[(String, async () -> String)],
) -> Array[String] {
  let answers = reads.map(read => read.0 + ": not answered")
  let mut written = false
  let mut changed_in_time = false
  @async.with_task_group(async fn(group) {
    group.spawn_bg(async fn() {
      write()
      written = true
    })
    for i, read in reads {
      group.spawn_bg(async fn() {
        let answer = (read.1)() catch {
          err => "failed " + @debug.to_string(err)
        }
        answers[i] = read.0 + ": " + answer
      })
    }
    // The write is at its first statement, and every read has been called.
    @async.pause()
    asked.change()
    changed_in_time = !written
  })
  assert_true(changed_in_time)
  answers
}

///|
async fn raw_on_both(
  label : String,
  run : async (&@driver.DatabaseDriver) -> Array[String],
  wanted : Array[String],
) -> Unit {
  let sqlite : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  assert_eq(("SQLite", run(sqlite)), ("SQLite", wanted))
  sqlite.close()
  @driver.with_isolated_pg_db("raw_" + label, async fn(pg) {
    assert_eq(("PostgreSQL", run(pg)), ("PostgreSQL", wanted))
  })
}

///|
let raw_new_rows : Array[Map[String, @driver.SqlValue]] = [
  Map([("id", Text("x")), ("n", Text("x")), ("team", Text("t"))]),
  Map([("id", Text("y")), ("n", Text("y")), ("team", Text("t"))]),
]

///|
async test "asked: a read of an action that waits for its turn" {
  raw_on_both(
    "action",
    async fn(db) {
      let ctrl = raw_app(db)
      let mut answers : Array[String] = []
      ctrl.register_action("Go", async fn(w, _c) {
        let asked = RawAsked::new()
        answers = raw_answers(
          asked,
          () => ignore(w.create_facts_batch("Member", raw_new_rows)),
          [
            (
              "find_records",
              () => {
                raw_rows(
                  w.find_records(
                    "Member",
                    match_exp=And(asked.those(), Eq("n", raw_text("a"))),
                    query=Fields(asked.fields),
                  ),
                )
              },
            ),
            (
              "find_one",
              () => {
                let row = w.find_one(
                  "Member",
                  And(asked.those(), Eq("n", raw_text("a"))),
                  query=Fields(asked.fields),
                )
                raw_rows(row.map(row => [row]).unwrap_or([]))
              },
            ),
            (
              "find_page",
              () => {
                raw_rows(
                  w.find_page(
                    "Member",
                    match_exp=asked.those(),
                    query=Fields(asked.fields),
                    order_by=asked.order,
                    page=Offset(limit=9, offset=0),
                  ).items,
                )
              },
            ),
            (
              "count",
              () => w.count("Member", match_exp=asked.those()).to_string(),
            ),
            (
              "aggregate",
              () => raw_groups(w.aggregate("Member", asked.aggregate())),
            ),
            (
              "lock_records",
              () => {
                w
                .lock_records(asked.locks)
                .map(row => row.id().unwrap_or(""))
                .join(",")
              },
            ),
            (
              "hydrate_lookups",
              () => raw_hydrated(w.hydrate_lookups(asked.rows, asked.lookups)),
            ),
          ],
        )
      })
      let _ = ctrl.dispatch("Go", InteractionContext::new())
      answers
    },
    [
      "find_records: id=a n=a", "find_one: id=a n=a", "find_page: id=b n=b, id=a n=a",
      "count: 2", "aggregate: n=b many=1, n=a many=1", "lock_records: a", "hydrate_lookups: of n=t",
    ],
  )
}

///|
async test "asked: a read of a computation that waits for its turn" {
  raw_on_both(
    "computation",
    async fn(db) {
      let ctrl = raw_app(db)
      let mut answers : Array[String] = []
      @driver.with_transaction(@kernel.Cap::mint(), ctrl.driver, async fn(tx) {
        let c = ComputationContext::new(
          @kernel.Cap::mint(),
          storage=ctrl.storage,
          tx~,
          now_ms=1L,
        )
        let asked = RawAsked::new()
        let modifier = @storage.Modifier::new(order_by=asked.order)
        answers = raw_answers(
          asked,
          // What is at work before them is another read: what a computation may write is not asked.
          () => ignore(c.find_records("Team")),
          [
            (
              "find_records",
              () => {
                raw_rows(
                  c.find_records(
                    "Member",
                    match_exp=asked.those(),
                    query=Fields(asked.fields),
                    modifier=Some(modifier),
                  ),
                )
              },
            ),
            (
              "find_one",
              () => {
                let row = c.find_one(
                  "Member",
                  asked.those(),
                  query=Fields(asked.fields),
                  modifier=Some(modifier),
                )
                raw_rows(row.map(row => [row]).unwrap_or([]))
              },
            ),
            (
              "find_page",
              () => {
                raw_rows(
                  c.find_page(
                    "Member",
                    match_exp=asked.those(),
                    query=Fields(asked.fields),
                    order_by=asked.order,
                    page=Offset(limit=9, offset=0),
                  ).items,
                )
              },
            ),
            (
              "count",
              () => c.count("Member", match_exp=asked.those()).to_string(),
            ),
            (
              "aggregate",
              () => raw_groups(c.aggregate("Member", asked.aggregate())),
            ),
            (
              "find_first_relation_by_fields_for_update",
              () => {
                match
                  c.find_first_relation_by_fields_for_update(
                    "Knows",
                    asked.link,
                  ) {
                  Some(link) => @debug.to_string(link.get("as_what"))
                  None => "none"
                }
              },
            ),
          ],
        )
      })
      answers
    },
    [
      "find_records: id=b n=b, id=a n=a", "find_one: id=b n=b", "find_page: id=b n=b, id=a n=a",
      "count: 2", "aggregate: n=b many=1, n=a many=1", "find_first_relation_by_fields_for_update: Some(Text(\"one\"))",
    ],
  )
}

///|
/// The condition of the `Get` changes what the caller asked with, as it could where both are of
/// one module.
async test "asked: a Get answers what it was dispatched with" {
  raw_on_both(
    "get",
    async fn(db) {
      let mut asked = RawAsked::new()
      let ctrl = raw_app(db, asked=() => asked.change())
      let query = () => {
        Some(
          GetQueryOptions::new(
            match_exp=Some(asked.those()),
            attribute_query=Some(Fields(asked.fields)),
            modifier=Some(@storage.Modifier::new(order_by=asked.order)),
          ),
        )
      }
      let alone = ctrl.dispatch(
        "List",
        InteractionContext::new(),
        options=DispatchOptions::new(query=query()),
      )
      asked = RawAsked::new()
      let within = ctrl.run_in_business_transaction(
        BusinessTransactionOptions::new(),
        bt => bt.dispatch("List", InteractionContext::new(), query=query()).data,
      )
      [raw_rows(alone.data), raw_rows(within.value)]
    },
    ["id=b n=b, id=a n=a", "id=b n=b, id=a n=a"],
  )
}
