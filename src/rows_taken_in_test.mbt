// A computation the application wrote is given the rows of its target that have a value already.
// They are its own: what it does to them changes neither what a dispatch tells nor what is written.

///|
/// Numbers pages. It writes on every row it is given, and takes the number away.
priv struct RtiPages {
  name : String
  aim : @runtime.ComputationTarget
  taken : Array[String]
}

///|
fn RtiPages::deface(self : RtiPages, row : @storage.Record) -> Unit {
  self.taken.push(@debug.to_string(row.get("book")))
  row.fields["book"] = Text("defaced")
  row.fields["no"] = Null
}

///|
impl @runtime.ComputationHandle for RtiPages with fn id(self) {
  self.name
}

///|
impl @runtime.ComputationHandle for RtiPages with fn target(self) {
  self.aim
}

///|
impl @runtime.ComputationHandle for RtiPages with fn kind(_self) {
  EventBased
}

///|
impl @runtime.ComputationHandle for RtiPages with fn data_dep_sources(_self) {
  []
}

///|
impl @runtime.ComputationHandle for RtiPages with fn event_dep_sources(_self) {
  ["Page"]
}

///|
impl @runtime.ComputationHandle for RtiPages with fn plan_incremental(
  _self,
  _event,
) {
  Skip("")
}

///|
impl @runtime.ComputationHandle for RtiPages with fn resolve_target_ids(
  _self,
  _ctx,
  event,
) {
  [event.record_id]
}

///|
impl @runtime.ComputationHandle for RtiPages with fn compute_full(
  _self,
  _ctx,
  _id,
) {
  Value(Int(77L))
}

///|
impl @runtime.ComputationHandle for RtiPages with fn compute_incremental(
  _self,
  _ctx,
  _event,
  _id,
  _last,
) {
  Skip
}

///|
impl @runtime.ComputationHandle for RtiPages with fn apply_event(
  self,
  _ctx,
  event,
  _id,
  _last,
) {
  if event.record is Some(row) {
    self.deface(row)
  }
  Skip
}

///|
impl @runtime.ComputationHandle for RtiPages with fn applies_creations_first(
  _self,
) {
  true
}

///|
impl @runtime.ComputationHandle for RtiPages with fn take_in_rows(
  self,
  _ctx,
  rows,
) {
  for row in rows {
    self.deface(row)
  }
}

///|
/// A page is made for the first word of each book. Where pages are `numbered`, by a computation
/// declared before the one that makes them or after it, each has the number 5 from the start.
async fn rti_runtime(
  db : &@driver.DatabaseDriver,
  numbered : String,
  taken : Array[String],
) -> @axiom.ManagedRuntime raise Error {
  let five = @core.DefaultValueSpec::literal(Json::number(5))
  let words = @core.ComputationBinding::new(
    target=Property(record="Page", property="words"),
    spec=Count(@core.CountSpec::new(record_name="Word")),
    join_key=Some(
      KeyEquiJoin(pairs=[
        @core.KeyEquiJoinPair::new(host_property="book", source_property="book"),
      ]),
    ),
    auto_create_host=true,
  )
  let pages = @core.ComputationBinding::new(
    id=Some("pages"),
    target=Property(record="Page", property="no"),
    spec=Custom(
      @core.CustomComputationSpec::new(name="pages", event_deps=[
        @core.EventDepSpec::new("page", "Page"),
      ]),
    ),
  )
  let bindings = match numbered {
    "before" => [pages, words]
    "after" => [words, pages]
    _ => [words]
  }
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "rti",
      entities=[
        @core.Entity::new("Word", properties=[@core.Property::string("book")]),
        @core.Entity::new(
          "Page",
          properties=[
            @core.Property::string("book"),
            @core.Property::int("no", nullable=true, default_value=Some(five)),
            @core.Property::int("words", nullable=true),
          ],
          constraints=[@core.UniqueConstraint::new("page_of", ["book"])],
        ),
      ],
      interactions=[
        @core.Interaction::public(
          name="Write",
          action=@core.Action::new("Write", kind=Custom("Write")),
        ),
      ],
      computation_bindings=bindings,
    ),
  ])
  let rt = @axiom.new_managed_controller(schema, db)
  if numbered != "no" {
    rt.controller.register_custom_computation_binding_factory("pages", (
      id,
      target,
      _binding,
    ) => RtiPages::{ name: id, aim: target, taken, })
  }
  rt.setup()
  rt.controller.register_action("Write", async fn(w, _ctx) {
    ignore(w.create_fact("Word", Map([("book", Text("a"))])))
  })
  rt
}

///|
async fn rti_stored(rt : @axiom.ManagedRuntime) -> Array[String] raise Error {
  rt.controller
  .find_records("Page")
  .map(row => {
    @debug.to_string((row.get("book"), row.get("no"), row.get("words")))
  })
}

///|
let rti_page : String = @debug.to_string(
  (
    Some(@driver.SqlValue::Text("a")),
    Some(@driver.SqlValue::Int(5L)),
    Some(@driver.SqlValue::Int(1L)),
  ),
)

///|
async test "rows taken in: what a dispatch tells of a row is what is stored" {
  wtw_on_both("rti_told", async fn(db, on) {
    let taken = []
    let rt = rti_runtime(db, "before", taken)
    let told = rt.dispatch("Write", @runtime.InteractionContext::new())
    assert_eq((on, taken.length() > 0), (on, true))
    rti_check(rt, told, on)
  })
}

///|
async test "rows taken in: an event that is applied is its own as well" {
  wtw_on_both("rti_applied", async fn(db, on) {
    let taken = []
    let rt = rti_runtime(db, "after", taken)
    let told = rt.dispatch("Write", @runtime.InteractionContext::new())
    assert_eq((on, taken.length() > 0), (on, true))
    rti_check(rt, told, on)
  })
}

///|
async fn rti_check(
  rt : @axiom.ManagedRuntime,
  told : @runtime.DispatchResult,
  what : String,
) -> Unit raise Error {
  let books = []
  for event in told.mutations {
    if event.record_name == "Page" && event.record is Some(row) {
      books.push(row.get("book"))
    }
  }
  assert_eq((what, books.length() > 0), (what, true))
  for book in books {
    assert_eq((what, book), (what, Some(Text("a"))))
  }
  assert_eq((what, rti_stored(rt)), (what, [rti_page]))
}

///|
async test "rows taken in: a row that has a value at setup is not given another" {
  wtw_on_both("rti_setup", async fn(db, on) {
    let taken = []
    let before = rti_runtime(db, "no", taken)
    ignore(before.dispatch("Write", @runtime.InteractionContext::new()))
    let rt = rti_runtime(db, "before", taken)
    assert_eq((on, taken.length()), (on, 1))
    assert_eq((on, rti_stored(rt)), (on, [rti_page]))
  })
}
