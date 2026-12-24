// A view defined by `HierarchyMatch` holds the rows under its root, whether it
// is a view of an entity or of a relation, and says so when a row comes in or
// goes out.

///|
fn vhy_under(parent_key : String) -> @core.BoolExp {
  @core.BoolExp::hierarchy_match(parent_key~, root_id=Json::string("a"))
}

///|
/// `Pin` is a table of its own, `Home` a foreign key of its source. The view of
/// each is of the links whose folder is under `a`.
fn vhy_schema() -> @core.Schema raise @core.SchemaError {
  let relation = fn(name : String, cardinality : @core.Cardinality) {
    @core.Relation::new(
      name=Some(name),
      source="Note",
      source_property=name.to_lower(),
      target="Folder",
      target_property=name.to_lower() + "_notes",
      cardinality~,
    )
  }
  let view = fn(name : String, base : String, cardinality : @core.Cardinality) {
    @core.Relation::filtered(
      name~,
      base_relation=base,
      source="Note",
      source_property=name.to_lower(),
      target="Folder",
      target_property=name.to_lower() + "_notes",
      cardinality~,
      match_exp=vhy_under("target.parent"),
    )
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "vhy",
      entities=[
        @core.Entity::new("Note", properties=[@core.Property::string("text")]),
        @core.Entity::new("Folder", properties=[
          @core.Property::string("parent", nullable=true),
        ]),
        @core.Entity::filtered(
          "FolderUnder",
          base_entity="Folder",
          match_exp=vhy_under("parent"),
        ),
      ],
      relations=[
        relation("Pin", ManyToMany),
        view("PinUnder", "Pin", ManyToMany),
        relation("Home", ManyToOne),
        view("HomeUnder", "Home", ManyToOne),
      ],
    ),
  ])
}

///|
fn vhy_text(value : String) -> @driver.SqlValue {
  @driver.SqlValue::Text(value)
}

///|
/// Folders `a` over `b` over `c`, and `x` apart. Note `n` is pinned to `c` and
/// `x`, note `m` to `x`; `n` has its home in `c`, `m` in `x`.
async fn vhy_check(driver : &@driver.DatabaseDriver) -> Unit {
  let cap = @kernel.Cap::mint()
  let storage = @storage.ERStorage::new(vhy_schema(), driver.dialect())
  storage.setup(driver)
  let lines : Array[String] = []
  let events : Array[@storage.RecordMutationEvent] = []
  let show = async fn(step : String) {
    let links = async fn(name : String) {
      storage
      .find_relations(driver, name)
      .map(link => {
        guard (link.get("source_id"), link.get("target_id"))
          is (Some(Text(source)), Some(Text(target))) else {
          "?"
        }
        source + target
      })
      .join(" ")
    }
    let folders = storage
      .find(driver, "FolderUnder")
      .map(folder => folder.id().unwrap())
      .join(" ")
    let told = events
      .filter(event => event.record_name.has_suffix("Under"))
      .map(event => {
        let sign = if event.kind is Create { "+" } else { "-" }
        sign + event.record_name
      })
    told.sort()
    lines.push(
      "\{step}: folders \{folders} | pins \{links("PinUnder")} | homes \{links("HomeUnder")} | " +
      told.join(" "),
    )
    events.clear()
  }
  for
    folder in [
      ("a", @driver.SqlValue::Null),
      ("b", vhy_text("a")),
      ("c", vhy_text("b")),
      ("x", @driver.SqlValue::Null),
    ] {
    let _ = storage.create(
      cap,
      driver,
      "Folder",
      Map([("id", vhy_text(folder.0)), ("parent", folder.1)]),
      events,
    )
  }
  show("folders")
  for note in ["n", "m"] {
    let _ = storage.create(
      cap,
      driver,
      "Note",
      Map([("id", vhy_text(note)), ("text", vhy_text(note))]),
      events,
    )
  }
  for
    link in [
      ("Pin", "n", "c"),
      ("Pin", "n", "x"),
      ("Pin", "m", "x"),
      ("Home", "n", "c"),
      ("Home", "m", "x"),
    ] {
    let _ = storage.create_relation(cap, driver, link.0, link.1, link.2, events)
  }
  show("linked")
  let move_ = async fn(folder : String, parent : @driver.SqlValue) {
    let _ = storage.update(
      cap,
      driver,
      "Folder",
      Eq("id", vhy_text(folder)),
      Map([("parent", parent)]),
      events,
    )
  }
  move_("c", Null)
  show("c out")
  move_("c", vhy_text("b"))
  show("c in")
  move_("b", Null)
  // Not every row that goes out with a folder above it is announced
  events.clear()
  show("b out")
  assert_eq(
    lines.join("\n"),
    (
      #|folders: folders a b c | pins  | homes  | +FolderUnder +FolderUnder +FolderUnder
      #|linked: folders a b c | pins nc | homes nc | +PinUnder +HomeUnder
      #|c out: folders a b | pins  | homes  | -PinUnder -HomeUnder -FolderUnder
      #|c in: folders a b c | pins nc | homes nc | +PinUnder +HomeUnder +FolderUnder
      #|b out: folders a | pins  | homes  | 
    ),
  )
}

///|
async test "a view of a hierarchy holds the rows under its root (SQLite)" {
  vhy_check(@driver.SqliteDriver::open_memory())
}

///|
async test "a view of a hierarchy holds the rows under its root (PostgreSQL)" {
  @driver.with_isolated_pg_db("vhy", async fn(pg) { vhy_check(pg) })
}
