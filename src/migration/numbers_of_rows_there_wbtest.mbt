// A sequence comes to rows that are there already: some have a number of their
// own, some have none. Whichever way it comes, by `setup` or by a migration, in
// one transaction or in batches, every number it gives is beyond all there are in
// the scope, and no row it counts is left without one.
//
// Every scenario runs on SQLite and on PostgreSQL.

///|
/// Where the numbers are: on rows or on links a Transform makes of `Src`, or on
/// facts.
priv enum NrtHost {
  Rows
  Links
  Facts
}

///|
fn NrtHost::name(self : NrtHost) -> String {
  match self {
    Rows => "Out"
    Facts => "Fact"
    Links => "Link"
  }
}

///|
/// `no` counts from 1, `counted` from 10 in steps of 5 and only what is open.
/// `stage` 0: neither sequence nor Transform. 1: both; of a late source nothing
/// is made. 2: of a late source as well.
fn nrt_controller(
  driver : &@driver.DatabaseDriver,
  host : NrtHost,
  stage : Int32,
  sequences_first : Bool,
) -> @runtime.Controller raise Error {
  let properties = () => {
    [
      @core.Property::string("name", nullable=true),
      @core.Property::string("book", nullable=true),
      @core.Property::boolean("open", nullable=true),
      @core.Property::boolean("late", nullable=true),
      @core.Property::int("no", nullable=true),
      @core.Property::float("counted", nullable=true),
    ]
  }
  let sequence = fn(
    property : String,
    initial_value : Int64,
    step : Int64,
    match_exp : @core.BoolExp?,
  ) {
    @core.ComputationBinding::new(
      id=Some(property),
      target=Property(record=host.name(), property~),
      spec=ScopedSequence(
        @core.ScopedSequenceSpec::new(
          name=property,
          scope=if host is Facts && property == "no" {
            [RefScope(name="shelf", base_entity="Shelf", path="shelf.id")]
          } else {
            [ScalarScope(name="book", scalar_type=String, path="book")]
          },
          match_exp~,
          initial_value~,
          step~,
          allow_manual_value=true,
          // The rows of a Transform are not there when the diff is made.
          initialize_from=if !(host is Facts) {
            None
          } else {
            Some(
              @core.ScopedSequenceInitializer::new(
                record_name=host.name(),
                value_path=property,
                match_exp~,
              ),
            )
          },
        ),
      ),
    )
  }
  let bindings = []
  if stage > 0 {
    bindings.append([
      sequence("no", 1L, 1L, None),
      sequence(
        "counted",
        10L,
        5L,
        Some(@core.BoolExp::atom("open", @core.MatchOp::eq(true))),
      ),
      // It reads the numbers.
      @core.ComputationBinding::new(
        id=Some("total"),
        target=Global("total"),
        spec=Summation(
          @core.SummationSpec::new(record_name=host.name(), value_field="no"),
        ),
      ),
    ])
    if !(host is Facts) {
      let made = @core.ComputationBinding::new(
        id=Some("made"),
        target=if host is Rows { Entity("Out") } else { Relation("Link") },
        version=Some("\{stage}"),
        spec=Transform(
          @core.TransformSpec::new(
            track=DataTrack(record_name="Src", attribute_query=[
              "name", "book", "open", "late", "no", "counted",
            ]),
            callback_name="made",
          ),
        ),
      )
      if sequences_first {
        bindings.push(made)
      } else {
        bindings.insert(0, made)
      }
    }
  }
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "nrt",
      entities=[
        @core.Entity::new("Src", properties=properties()),
        @core.Entity::new("Out", properties=properties()),
        @core.Entity::new("Fact", properties=properties()),
        @core.Entity::new("Shelf", properties=[@core.Property::string("name")]),
      ],
      relations=[
        @core.Relation::new(
          name=Some("OnShelf"),
          source="Fact",
          source_property="shelf",
          target="Shelf",
          target_property="facts",
          cardinality=ManyToOne,
        ),
        @core.Relation::new(
          name=Some("Link"),
          source="Src",
          source_property="to",
          target="Shelf",
          target_property="from",
          cardinality=ManyToMany,
          properties=properties(),
        ),
      ],
      dictionaries=[@core.RealDictionary::new("total", @core.ScalarType::Float)],
      computation_bindings=bindings,
    ),
  ])
  let callbacks = @computations.ComputationCallbacks::new()
  callbacks.register_transform_data("made", fn(_ctx, src) {
    if stage == 1 && src.get("late") is Some(Bool(true)) {
      return []
    }
    let row : Map[String, @driver.SqlValue] = Map([])
    for name in ["name", "book", "open", "no", "counted"] {
      if src.get(name) is Some(value) && !value.is_null() {
        row[name] = value
      }
    }
    guard host is Links else { return [EntityRow(row)] }
    guard (src.id(), src.get("book")) is (Some(from), Some(Text(to))) else {
      return []
    }
    [RelationLink(source_id=from, target_id=to, properties=row)]
  })
  @runtime.Controller::new(
    schema,
    driver,
    registry=@computations.builtin_computation_registry(
      schema,
      callbacks=Some(callbacks),
    ),
  )
}

///|
/// Writes one row, or the source of one.
async fn nrt_write(
  ctrl : @runtime.Controller,
  host : NrtHost,
  row : Map[String, @driver.SqlValue],
) -> Unit raise Error {
  let w = ctrl.test_writer(@test_support.TestCap::mint())
  guard host is Facts else {
    ignore(w.create_fact("Src", row))
    return
  }
  let row = row.copy()
  row["shelf"] = row["book"]
  ignore(w.create_fact("Fact", row))
}

///|
/// The numbers of the rows there, by the name of the row.
async fn nrt_numbers(
  ctrl : @runtime.Controller,
  host : NrtHost,
  property : String,
) -> Map[String, Int64?] raise Error {
  let rows = if host is Links {
    ctrl.find_relations("Link")
  } else {
    ctrl.find_records(host.name())
  }
  let numbers : Map[String, Int64?] = Map([])
  for row in rows {
    guard row.get("name") is Some(Text(name)) else { fail("no name") }
    numbers[name] = match row.get(property) {
      Some(Int(n)) => Some(n)
      Some(Float(n)) => Some(n.to_int64())
      _ => None
    }
  }
  numbers
}

///|
/// What a sequence should have given: the counters by book, and for each row the
/// book, whether the sequence counts it, and its number.
priv struct NrtModel {
  property : String
  first : Int64
  step : Int64
  counters : Map[String, Int64]
  rows : Map[String, (String, Bool, Int64?)]
}

///|
/// The rows come: the numbers they have are taken in, then those without get
/// theirs. Which of them gets which of these numbers is not said, so `there`,
/// what is stored, is held against the set. The first complaint, if any.
fn NrtModel::come(self : NrtModel, there : Map[String, Int64?]) -> String? {
  let empty : Map[String, Int32] = Map([])
  for name, row in self.rows {
    let (book, counts, number) = row
    guard there.get(name) is Some(stored) else {
      return Some("\{self.property}: \{name} is gone")
    }
    match number {
      Some(number) => {
        if stored != Some(number) {
          return Some(
            "\{self.property}: \{name} had \{number}, has \{@debug.to_string(stored)}",
          )
        }
        if counts && number > self.counter(book) {
          self.counters[book] = number
        }
      }
      None if counts => empty[book] = empty.get_or_default(book, 0) + 1
      None =>
        if stored is Some(n) {
          return Some("\{self.property}: \{name} does not count and has \{n}")
        }
    }
  }
  for book, count in empty {
    let expected = []
    for _ in 0..<count {
      let next = self.counter(book) + self.step
      self.counters[book] = next
      expected.push(next)
    }
    let given = []
    for name, row in self.rows {
      if row is (of, true, None) && of == book {
        guard there.get(name) is Some(Some(number)) else {
          return Some("\{self.property}: \{name} is left without a number")
        }
        given.push(number)
        self.rows[name] = (book, true, Some(number))
      }
    }
    given.sort()
    if given != expected {
      return Some(
        "\{self.property}, book \{book}: gave \{@debug.to_string(given)}, not \{@debug.to_string(expected)}",
      )
    }
  }
  if there.length() != self.rows.length() {
    return Some("\{self.property}: other rows are there")
  }
  None
}

///|
fn NrtModel::counter(self : NrtModel, book : String) -> Int64 {
  self.counters.get(book).unwrap_or(self.first - self.step)
}

///|
/// The way the sequence comes to the rows.
priv enum NrtWay {
  Setup
  Migrate(Int32?)
  /// Stopped once the numbers are given, and run again.
  Resume(Int32?)
}

///|
/// One random history: rows are written, some deleted, the later version comes,
/// more rows are written.
async fn nrt_history(
  driver : &@driver.DatabaseDriver,
  host : NrtHost,
  from : Int32,
  way : NrtWay,
  seed : UInt32,
) -> String? raise Error {
  let mut state = seed * 2654435761U + 1U
  let below = fn(n : Int32) -> Int32 {
    state = state * 1664525U + 1013904223U
    ((state >> 8) % n.reinterpret_as_uint()).reinterpret_as_int()
  }
  let engine = MigrationEngine::new()
  let first = nrt_controller(driver, host, from, below(2) == 0)
  // A setup without the engine goes on with what one like it has made.
  if way is Setup {
    first.setup()
  } else {
    let _ = engine.setup(first, options=SetupMigrationOptions::install())
  }
  let w = first.test_writer(@test_support.TestCap::mint())
  for book in ["a", "b"] {
    ignore(
      w.create_fact("Shelf", Map([("id", Text(book)), ("name", Text(book))])),
    )
  }
  let models = [
    NrtModel::{
      property: "no",
      first: 1L,
      step: 1L,
      counters: Map([]),
      rows: Map([]),
    },
    {
      property: "counted",
      first: 10L,
      step: 5L,
      counters: Map([]),
      rows: Map([]),
    },
  ]
  let compare = async fn(ctrl : @runtime.Controller) -> String? raise Error {
    for model in models {
      if model.come(nrt_numbers(ctrl, host, model.property)) is Some(wrong) {
        return Some(wrong)
      }
    }
    None
  }
  let mut written = 0
  // Of facts the application gives no number once the sequence does.
  let mut may_have_numbers = true
  let row = fn(late : Bool) -> Map[String, @driver.SqlValue] {
    written += 1
    let row : Map[String, @driver.SqlValue] = Map([
      ("name", Text("r\{written}")),
      ("book", Text(if below(3) == 0 { "b" } else { "a" })),
      ("open", Bool(below(4) != 0)),
      ("late", Bool(late)),
    ])
    if may_have_numbers && below(2) == 0 {
      row["no"] = Int((below(9) + 1).to_int64())
    }
    if may_have_numbers && below(2) == 0 {
      row["counted"] = Float((below(40) + 1).to_double())
    }
    row
  }
  let expect = fn(row : Map[String, @driver.SqlValue]) {
    guard row
      is { "name": Text(name), "book": Text(book), "open": Bool(open), .. } else {
      return
    }
    for model in models {
      let number = match row.get(model.property) {
        Some(Int(n)) => Some(n)
        Some(Float(n)) => Some(n.to_int64())
        _ => None
      }
      model.rows[name] = (book, model.property == "no" || open, number)
    }
  }
  let waiting = []
  for _ in 0..<(below(7) + 2) {
    let late = below(2) == 0
    let next = row(late)
    nrt_write(first, host, next)
    if from == 0 || late {
      waiting.push(next)
    } else {
      expect(next)
      if compare(first) is Some(wrong) {
        return Some("before: " + wrong)
      }
    }
  }
  // The row is gone; what the counter passed stays passed.
  for name in ["r2", "r3"] {
    if below(3) == 0 {
      let record = if host is Facts { "Fact" } else { "Src" }
      ignore(w.delete_fact(record, Eq("name", Text(name))))
      waiting.retain(row => row.get("name") != Some(Text(name)))
      for model in models {
        model.rows.remove(name)
      }
    }
  }
  may_have_numbers = !(host is Facts)
  let later = nrt_controller(driver, host, 2, below(2) == 0)
  match way {
    Setup => later.setup()
    Migrate(batch_size) => {
      let outcome = crp_migrate(engine, later, batch_size?)
      if outcome != "ok" {
        return Some(outcome)
      }
    }
    Resume(_) => ()
  }
  if way is Resume(batch_size) {
    let diff = engine.generate_migration_diff(later)
    let approved_diff = Some(
      approve_migration_diff(diff, exec_test_build_decisions(diff)),
    )
    let fault_injector = Some(
      MigrationFaultInjector::at_point(BeforeComputationApplied),
    )
    let stopped = try {
      ignore(
        engine.migrate(
          later,
          options=MigrationOptions::new(
            approved_diff~,
            batch_size~,
            fault_injector~,
          ),
        ),
      )
      false
    } catch {
      MigrationError::FaultInjected(..) => true
      err => raise err
    }
    assert_true(stopped)
    ignore(
      engine.migrate(
        later,
        options=MigrationOptions::new(approved_diff~, batch_size~),
      ),
    )
  }
  for row in waiting {
    expect(row)
  }
  if compare(later) is Some(wrong) {
    return Some(wrong)
  }
  // `setup` leaves a total that is there as it is.
  if !(way is Setup) {
    let mut total = 0L
    for _, row in models[0].rows {
      total += row.2.unwrap_or(0L)
    }
    let kept = match later.get_global_value("total") {
      Some(Int(n)) => n
      Some(Float(n)) => n.to_int64()
      _ => 0L
    }
    if kept != total {
      return Some("what reads the numbers has \{kept}, not \{total}")
    }
  }
  for again in [false, true] {
    // Nothing is new to it.
    if again {
      later.setup()
      if compare(later) is Some(wrong) {
        return Some("setup again: " + wrong)
      }
    }
    for _ in 0..<3 {
      let next = row(false)
      nrt_write(later, host, next)
      expect(next)
      if compare(later) is Some(wrong) {
        return Some("after: " + wrong)
      }
    }
  }
  None
}

///|
async fn nrt_histories(
  name : String,
  host : NrtHost,
  from : Array[Int32],
  way : NrtWay,
) -> Unit raise Error {
  let wrong : Array[String] = []
  let all = async fn(
    run : async (async (&@driver.DatabaseDriver) -> Unit raise Error) -> Unit raise Error,
  ) raise Error {
    for from in from {
      for seed in 0U..<8U {
        run(async fn(driver) {
          if nrt_history(driver, host, from, way, seed) is Some(what) {
            wrong.push(
              "\{@debug.to_string(driver.dialect())}, from \{from}, seed \{seed}: \{what}",
            )
          }
        })
      }
    }
    assert_eq(wrong, [])
  }
  all(async fn(body) {
    let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
    body(driver)
    driver.close()
  })
  all(async fn(body) {
    let _ : Unit = @driver.with_isolated_pg_db(name, async fn(pg) { body(pg) })
  })
}

///|
async test "numbers of rows there: setup, rows a Transform makes" {
  nrt_histories("nrt_setup_rows", Rows, [0, 1], Setup)
}

///|
async test "numbers of rows there: setup, links a Transform makes" {
  nrt_histories("nrt_setup_links", Links, [0, 1], Setup)
}

///|
async test "numbers of rows there: setup, facts" {
  nrt_histories("nrt_setup_facts", Facts, [0], Setup)
}

///|
async test "numbers of rows there: a migration, rows a Transform makes" {
  nrt_histories("nrt_migrate_rows", Rows, [0, 1], Migrate(None))
}

///|
async test "numbers of rows there: a migration, links a Transform makes" {
  nrt_histories("nrt_migrate_links", Links, [0, 1], Migrate(None))
}

///|
async test "numbers of rows there: a migration, facts" {
  nrt_histories("nrt_migrate_facts", Facts, [0], Migrate(None))
}

///|
async test "numbers of rows there: a migration in batches of two, rows a Transform makes" {
  nrt_histories("nrt_batches_rows", Rows, [0, 1], Migrate(Some(2)))
}

///|
async test "numbers of rows there: a migration in batches of two, links a Transform makes" {
  nrt_histories("nrt_batches_links", Links, [0, 1], Migrate(Some(2)))
}

///|
async test "numbers of rows there: a migration in batches of two, facts" {
  nrt_histories("nrt_batches_facts", Facts, [0], Migrate(Some(2)))
}

///|
async test "numbers of rows there: a migration that stops and goes on, facts" {
  nrt_histories("nrt_resume_facts", Facts, [0], Resume(None))
  nrt_histories("nrt_resume_facts_2", Facts, [0], Resume(Some(2)))
}

///|
async test "numbers of rows there: a migration that stops and goes on, rows a Transform makes" {
  nrt_histories("nrt_resume_rows", Rows, [0, 1], Resume(Some(2)))
}

///|
async test "numbers of rows there: the last number there is" {
  iskm_on_both("nrt_last", async fn(driver) {
    let before = nrt_controller(driver, Facts, 0, false)
    let engine = MigrationEngine::new()
    before.setup()
    let w = before.test_writer(@test_support.TestCap::mint())
    ignore(
      w.create_fact("Shelf", Map([("id", Text("a")), ("name", Text("a"))])),
    )
    let last = 9223372036854775807L
    let row = fn(name : String) -> Map[String, @driver.SqlValue] {
      Map([("name", Text(name)), ("book", Text("a")), ("open", Bool(true))])
    }
    // No counter can pass `counted`, and none has to.
    let first = row("r1")
    first["no"] = Int(last)
    first["counted"] = Float(1.0e300)
    nrt_write(before, Facts, first)
    let second = row("r2")
    second["counted"] = Float(1.0)
    nrt_write(before, Facts, second)
    let after = nrt_controller(driver, Facts, 2, false)
    let exhausted = fn(err : Error) -> Bool {
      err
      is (@runtime.RuntimeError::SequenceExhausted(sequence="no", scope~)
      | MigrationError::Runtime(SequenceExhausted(sequence="no", scope~))) &&
      scope == "[[\"shelf\",\"ref\",\"Shelf\",\"a\"]]"
    }
    // The row without a number cannot have one.
    let refused = try {
      after.setup()
      false
    } catch {
      err => exhausted(err)
    }
    assert_true(refused)
    ensure_framework_tables(before.storage(@kernel.Cap::mint()), driver)
    let _ = engine.create_migration_baseline(before)
    let outcome = crp_migrate(engine, after)
    assert_true(outcome.contains("SequenceExhausted"))
    assert_true(outcome.contains("shelf"))
    // Without it, the sequence comes, and the next row cannot be written.
    ignore(w.delete_fact("Fact", Eq("name", Text("r2"))))
    assert_eq(crp_migrate(engine, after), "ok")
    let refused = try {
      nrt_write(after, Facts, row("r3"))
      false
    } catch {
      err => exhausted(err)
    }
    assert_true(refused)
    assert_eq(nrt_numbers(after, Facts, "no"), Map([("r1", Some(last))]))
  })
}

///|
/// A sequence of the application, in place of the one there is. It empties every
/// row it is given.
priv struct NrtRough {
  name : String
  aim : @runtime.ComputationTarget
  taken : Array[String]
}

///|
impl @runtime.ComputationHandle for NrtRough with fn id(self) {
  self.name
}

///|
impl @runtime.ComputationHandle for NrtRough with fn target(self) {
  self.aim
}

///|
impl @runtime.ComputationHandle for NrtRough with fn kind(_self) {
  EventBased
}

///|
impl @runtime.ComputationHandle for NrtRough with fn data_dep_sources(_self) {
  []
}

///|
impl @runtime.ComputationHandle for NrtRough with fn event_dep_sources(_self) {
  ["Fact"]
}

///|
impl @runtime.ComputationHandle for NrtRough with fn plan_incremental(
  _self,
  _event,
) {
  Skip("")
}

///|
impl @runtime.ComputationHandle for NrtRough with fn resolve_target_ids(
  _self,
  _ctx,
  event,
) {
  [event.record_id]
}

///|
impl @runtime.ComputationHandle for NrtRough with fn compute_full(
  _self,
  _ctx,
  _id,
) {
  Value(Int(77L))
}

///|
impl @runtime.ComputationHandle for NrtRough with fn compute_incremental(
  _self,
  _ctx,
  _event,
  _id,
  _last,
) {
  Skip
}

///|
impl @runtime.ComputationHandle for NrtRough with fn apply_event(
  _self,
  _ctx,
  _event,
  _id,
  _last,
) {
  Skip
}

///|
impl @runtime.ComputationHandle for NrtRough with fn applies_creations_first(
  _self,
) {
  true
}

///|
impl @runtime.ComputationHandle for NrtRough with fn take_in_rows(
  self,
  _ctx,
  rows,
) {
  for row in rows {
    if self.name == "no" {
      self.taken.push(row.id().unwrap_or(""))
    }
    row.fields.clear()
  }
}

///|
async test "numbers of rows there: a migration tells of every row, whatever is done to those it told of" {
  iskm_on_both("nrt_rough", async fn(driver) {
    let before = nrt_controller(driver, Facts, 0, false)
    let engine = MigrationEngine::new()
    let _ = engine.setup(before, options=SetupMigrationOptions::install())
    let w = before.test_writer(@test_support.TestCap::mint())
    ignore(
      w.create_fact("Shelf", Map([("id", Text("a")), ("name", Text("a"))])),
    )
    let ids = ["r1", "r2", "r3", "r4", "r5"]
    for i, id in ids {
      nrt_write(
        before,
        Facts,
        Map([
          ("id", Text(id)),
          ("name", Text(id)),
          ("book", Text("a")),
          ("no", Int(i.to_int64() + 1L)),
        ]),
      )
    }
    let after = nrt_controller(driver, Facts, 2, false)
    let taken = []
    after.register_computation_binding_factory("ScopedSequence", (
      id,
      target,
      _binding,
    ) => NrtRough::{ name: id, aim: target, taken, })
    assert_eq(crp_migrate(engine, after, batch_size=2), "ok")
    taken.sort()
    assert_eq(taken, ids)
  })
}

///|
async test "numbers of rows there: which row it is that a migration finds in no scope" {
  iskm_on_both("nrt_no_scope", async fn(driver) {
    let before = nrt_controller(driver, Facts, 0, false)
    let engine = MigrationEngine::new()
    let _ = engine.setup(before, options=SetupMigrationOptions::install())
    let w = before.test_writer(@test_support.TestCap::mint())
    ignore(
      w.create_fact("Fact", Map([("id", Text("stray")), ("name", Text("s"))])),
    )
    let outcome = crp_migrate(engine, nrt_controller(driver, Facts, 2, false))
    if !outcome.contains("in the row 'stray' of 'Fact'") {
      fail(outcome)
    }
  })
}
