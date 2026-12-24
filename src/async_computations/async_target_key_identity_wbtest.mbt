// The engine compares targets by their keys (`source_key` of the definition's
// target against `canonical_key` of the schema's bindings), and derives the
// task table name and the `ByComputationGlobal` freshness key from the target
// itself. A definition's target is application data: its record and columns
// are any strings, not only the identifiers a schema accepts. So a definition
// that is admitted uses the declared task table and freshness key only if
// equal keys mean equal targets. That is checked here over generated targets
// (mulberry32, fixed seed), because no list of examples shows it: the
// separators of the key, the escape character, empty names, repeated and
// reordered columns and names a database truncates are all among the pieces
// the targets are made of.

///|
let tki_seed : UInt32 = 48

///|
fn tki_next(state : Ref[UInt32]) -> UInt32 {
  state.val = state.val + 0x6D2B79F5U
  let mut t = state.val
  t = (t ^ (t >> 15)) * (t | 1U)
  t = t ^ (t + (t ^ (t >> 7)) * (t | 61U))
  t ^ (t >> 14)
}

///|
fn tki_below(state : Ref[UInt32], n : Int32) -> Int32 {
  (tki_next(state) % n.reinterpret_as_uint()).reinterpret_as_int()
}

///|
fn[T] tki_pick(state : Ref[UInt32], from : Array[T]) -> T {
  from[tki_below(state, from.length())]
}

///|
/// What a target is, as a value: its kind, its record (or name), its property
/// and the set of its columns. Written without the kernel's key or its
/// canonical column list, and compared with `==`, never as a string.
#derive(Eq, Hash)
priv struct TkiIdentity {
  kind : String
  record : String
  property : String
  columns : Array[String]
}

///|
fn tki_identity(target : @runtime.ComputationTarget) -> TkiIdentity {
  let plain = fn(kind : String, name : String) -> TkiIdentity {
    { kind, record: name, property: "", columns: [], }
  }
  match target {
    Global(name) => plain("Global", name)
    Entity(name) => plain("Entity", name)
    Relation(name) => plain("Relation", name)
    Property(entity~, property~) =>
      { kind: "Property", record: entity, property, columns: [], }
    Properties(record~, properties~) => {
      let columns : Array[String] = []
      for p in properties {
        if !columns.contains(p) {
          columns.push(p)
        }
      }
      columns.sort()
      { kind: "Properties", record, property: "", columns, }
    }
  }
}

///|
/// `target` for a failure message, each name between angle brackets.
fn tki_show(target : @runtime.ComputationTarget) -> String {
  match target {
    Global(name) => "Global(<\{name}>)"
    Entity(name) => "Entity(<\{name}>)"
    Relation(name) => "Relation(<\{name}>)"
    Property(entity~, property~) => "Property(<\{entity}>, <\{property}>)"
    Properties(record~, properties~) => {
      let columns = properties.map(p => "<\{p}>").join(", ")
      "Properties(<\{record}>, [\{columns}])"
    }
  }
}

///|
/// The declared column lists. The second is not in lexical order and its names
/// differ in length.
let tki_declared : Array[Array[String]] = [
  ["name", "note"],
  ["nc", "nbx"],
  ["a", "b", "c"],
]

///|
let tki_config : @core.AsyncConfig = @core.AsyncConfig::new(
  freshness_strategy=@core.AsyncFreshnessStrategy::ByComputationGlobal,
)

///|
/// `Acct` with one asynchronous Custom computation on each of `tki_declared`
/// and one on the single property `x`, all with `tki_config`.
fn tki_schema() -> @core.Schema raise @core.SchemaError {
  let binding = fn(id : String, target : @core.BindingTarget) {
    @core.ComputationBinding::new(
      id=Some(id),
      target~,
      spec=@core.ComputationSpec::Custom(
        @core.CustomComputationSpec::new(name=id, async_config=Some(tki_config)),
      ),
    )
  }
  let properties = [@core.Property::string("x", nullable=true)]
  let bindings = [
    binding("on_x", @core.BindingTarget::Property(record="Acct", property="x")),
  ]
  for i, columns in tki_declared {
    for name in columns {
      properties.push(@core.Property::string(name, nullable=true))
    }
    bindings.push(
      binding(
        "on_list_\{i}",
        @core.BindingTarget::Properties(
          record="Acct",
          properties=ReadOnlyArray::from_array(columns),
        ),
      ),
    )
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "async_target_key_identity",
      entities=[@core.Entity::new("Acct", properties~)],
      computation_bindings=bindings,
    ),
  ])
}

///|
fn tki_def(
  id : String,
  target : @runtime.ComputationTarget,
) -> AsyncComputationDef {
  AsyncComputationDef::new(
    id,
    target,
    config=tki_config,
    skip_setup_init=Some(true),
    compute=fn(_ctx, _id) { AsyncComputeOutcome::Skip },
    async_return=fn(_rc, _args, _result) { AsyncReturnApplyResult::NoOp },
  )
}

///|
/// The names the generated targets are made of.
let tki_names : Array[String] = [
  "name", "note", "nbx", "nc", "a", "b", "c", "x", // the declared columns
   "name,note", "a,b", "b,c", "a,b,c", "nbx,nc", "name_note", // several in one
   "Name", "NOTE", // another case
   "", ",", ".", "[", "]", "\\", ".[", "],[", "\\,", "\\.", "\\\\", // the key's own characters
   "name]", "[name", "note\\", "\\name", "e", "\\e", "name,\\e", // next to a name, and the escape of the empty name
   "a_long_column_name_that_runs_past_sixty_three_bytes_of_identifier_text_x", "a_long_column_name_that_runs_past_sixty_three_bytes_of_identifier_text_y",
]

///|
let tki_records : Array[String] = [
  "Acct", "acct", "Acct.", "Acct.[name", "Acct.x", "Acct_name", "Acct\\", "Acct\\.",
  "",
]

///|
/// The spellings earlier defects were found with, then `count` generated
/// targets: four in ten are a declared column list after up to three changes
/// (two columns exchanged, one repeated, one replaced by any name, two
/// neighbours written as one with a separator between them), three in four of
/// those on the declared record; the others are any `Property`, any `Global`,
/// `Entity` or `Relation`, and any `Properties` of zero to four columns.
fn tki_targets(
  state : Ref[UInt32],
  count : Int32,
) -> Array[@runtime.ComputationTarget] {
  let on_acct = fn(properties : Array[String]) -> @runtime.ComputationTarget {
    Properties(record="Acct", properties=ReadOnlyArray::from_array(properties))
  }
  let targets : Array[@runtime.ComputationTarget] = [
    // The declared columns, in another order or repeated.
    on_acct(["note", "name"]),
    on_acct(["name", "note", "name"]),
    on_acct(["c", "b", "a", "a"]),
    // Declared columns joined into one.
    on_acct(["name,note"]),
    on_acct(["a,b", "c"]),
    on_acct(["a", "b,c"]),
    on_acct(["a,b,c"]),
    on_acct(["nbx,nc"]),
    // No column, and one empty column.
    on_acct([]),
    on_acct([""]),
    // The separator between record and property inside either of them.
    Property(entity="Acct", property="x"),
    Property(entity="Acct.x", property=""),
    Property(entity="Acct", property="x."),
    Property(entity="Acct.x", property="y"),
    Property(entity="Acct", property="x.y"),
    // The separator inside a column or property, and a record that ends in the
    // escape character: one key if the record is not escaped as well.
    Property(entity="Acct.x\\", property="y"),
    on_acct(["name.[note"]),
    Properties(record="Acct.[name\\", properties=["note"]),
  ]
  for _ in 0..<count {
    let roll = tki_below(state, 10)
    if roll < 4 {
      let columns = tki_pick(state, tki_declared).copy()
      for _ in 0..<tki_below(state, 4) {
        match tki_below(state, 4) {
          0 => {
            let i = tki_below(state, columns.length())
            let j = tki_below(state, columns.length())
            let held = columns[i]
            columns[i] = columns[j]
            columns[j] = held
          }
          1 => columns.push(tki_pick(state, columns))
          2 =>
            columns[tki_below(state, columns.length())] = tki_pick(
              state, tki_names,
            )
          _ =>
            if columns.length() >= 2 {
              let at = tki_below(state, columns.length() - 1)
              let separator = tki_pick(state, [",", ".", "_", "]", "\\"])
              let second = columns.remove(at + 1)
              columns[at] = columns[at] + separator + second
            }
        }
      }
      let record = if tki_below(state, 4) == 0 {
        tki_pick(state, tki_records)
      } else {
        "Acct"
      }
      targets.push(
        Properties(record~, properties=ReadOnlyArray::from_array(columns)),
      )
    } else if roll < 6 {
      targets.push(
        Property(
          entity=tki_pick(state, tki_records),
          property=tki_pick(state, tki_names),
        ),
      )
    } else if roll < 7 {
      let name = tki_pick(state, tki_names)
      targets.push(
        match tki_below(state, 3) {
          0 => Global(name)
          1 => Entity(name)
          _ => Relation(name)
        },
      )
    } else {
      let columns : Array[String] = []
      for _ in 0..<tki_below(state, 5) {
        columns.push(tki_pick(state, tki_names))
      }
      targets.push(
        Properties(
          record=tki_pick(state, tki_records),
          properties=ReadOnlyArray::from_array(columns),
        ),
      )
    }
  }
  targets
}

///|
/// Fails with the seed, the number of failures and the first of them.
fn tki_report(failures : Array[String]) -> Unit raise {
  if !failures.is_empty() {
    fail(
      "seed \{tki_seed}: \{failures.length()} failures, first:\n" +
      failures.iter().take(8).to_array().join("\n"),
    )
  }
}

///|
/// Every generated definition is registered with an engine of its own and put
/// to `admission_refusal`, the check every statement on a task table goes
/// through, against the schema's declarations.
/// 1. An admitted definition's target is, as a value, the target of exactly
///    one asynchronous binding; a refused one's is the target of none.
/// 2. The task table name the engine holds for an admitted definition, and its
///    freshness key, are those of that binding (the migration takes the
///    binding's name from the same function).
async test "async target key: a definition is admitted exactly on a declared target, and then names that binding's task table and freshness key" {
  let schema = tki_schema()
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let declared = controller_tables(
    @runtime.Controller::new(schema, driver, @kernel.Cap::mint()),
  )
  driver.close()
  let bound = schema
    .resolved_bindings()
    .filter(b => b.spec.async_config() is Some(_))
    .map(b => @runtime.ComputationTarget::of_binding_target(b.target))
  assert_eq(bound.length(), 4)
  let freshness = fn(
    target : @runtime.ComputationTarget,
    config : @core.AsyncConfig,
  ) {
    resolve_freshness_key(target, config, None, Json::null(), None)
  }
  let failures : Array[String] = []
  let mut admitted = 0
  for i, target in tki_targets(Ref(tki_seed), 20000) {
    let id = "d\{i}"
    let engine = AsyncComputationEngine::new()
    engine.register(tki_def(id, target))
    let entry = engine.entries[0]
    let same = bound.filter(b => tki_identity(b) == tki_identity(target))
    let shown = tki_show(target)
    match (admission_refusal(entry, declared), same) {
      (None, [binding]) => {
        admitted = admitted + 1
        let used = (
          engine.task_table_name(id),
          freshness(entry.def.target, entry.def.config),
        )
        let of_binding = (
          resolve_task_table_name(binding, tki_config),
          freshness(binding, tki_config),
        )
        if used != of_binding {
          failures.push(
            "\{shown} is admitted and uses \{used.0} with \{used.1}, its binding \{of_binding.0} with \{of_binding.1}",
          )
        }
      }
      (None, _) => {
        admitted = admitted + 1
        failures.push(
          "\{shown} is admitted on \{same.length()} declared targets",
        )
      }
      (Some(_), []) => ()
      (Some(why), _) =>
        failures.push("\{shown} is declared and refused: \{why}")
    }
  }
  tki_report(failures)
  // The check says something only about the definitions it saw admitted.
  assert_true(admitted >= 1000)
}

///|
/// 3. Over the same targets and the declared ones: one key exactly when one
/// target, for `source_key`, and `canonical_key` of the binding target written
/// with the same strings is that key.
async test "async target key: two targets have one key exactly when they are one target" {
  let targets = tki_targets(Ref(tki_seed), 20000)
  for columns in tki_declared {
    targets.push(
      Properties(record="Acct", properties=ReadOnlyArray::from_array(columns)),
    )
  }
  let failures : Array[String] = []
  let target_of_key : Map[String, @runtime.ComputationTarget] = Map([])
  let key_of_target : Map[TkiIdentity, String] = Map([])
  for target in targets {
    let key = target.source_key()
    let identity = tki_identity(target)
    let shown = tki_show(target)
    let binding_key = tki_binding_target(target).canonical_key()
    if binding_key != key {
      failures.push(
        "\{shown} has the key \{key}, as a binding target \{binding_key}",
      )
    }
    match target_of_key.get(key) {
      Some(other) =>
        if tki_identity(other) != identity {
          failures.push(
            "\{shown} has the key \{key} of another target, \{tki_show(other)}",
          )
        }
      None => target_of_key.set(key, target)
    }
    match key_of_target.get(identity) {
      Some(other) =>
        if other != key {
          failures.push("\{shown} has two keys, \{other} and \{key}")
        }
      None => key_of_target.set(identity, key)
    }
  }
  tki_report(failures)
  assert_true(target_of_key.length() >= 1000)
}

///|
fn tki_binding_target(
  target : @runtime.ComputationTarget,
) -> @core.BindingTarget {
  match target {
    Global(name) => Global(name)
    Entity(name) => Entity(name)
    Relation(name) => Relation(name)
    Property(entity~, property~) => Property(record=entity, property~)
    Properties(record~, properties~) => Properties(record~, properties~)
  }
}
