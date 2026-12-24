// A relation may be declared on a merged entity, or on a view of one. The rows
// are written as those of an input, and the foreign key is with them: a row
// that leaves the view that is counted takes its link along, one that comes
// back brings it once, whatever the aggregation.
//
// No view here is filtered by a reference, and each aggregation is alone in its
// schema: both would have the whole row read before each write, which hides what
// the plan has left out.
//
// Every case runs on SQLite, the counts on PostgreSQL too.

///|
/// Where the relation is declared, and the view that is aggregated.
let lme_places : ReadOnlyArray[(String, String)] = [
  ("Paper", "OpenPaper"),
  ("Paper", "OpenDoc"),
  ("OpenPaper", "OpenPaper"),
  ("OpenPaper", "OpenDoc"),
  ("Item", "OpenItem"),
  ("Item", "OpenDoc"),
  ("OpenItem", "OpenItem"),
  ("OpenDoc", "OpenDoc"),
]

///|
let lme_kinds : ReadOnlyArray[String] = [
  "count", "count of some", "sum", "weighted sum", "average", "min", "max", "latest",
  "any", "every",
]

///|
fn lme_value(kind : String, record_name : String) -> @core.Property {
  let property_name = Some("docs")
  let over = (n : Int32) => {
    Some(
      @core.BoolExp::atom(
        "size",
        @core.MatchOp::Gt(@core.JsonLiteral::new(Json::number(n.to_double()))),
      ),
    )
  }
  let int = (computation : @core.ComputationSpec) => {
    @core.Property::int("value", nullable=true, computation=Some(computation))
  }
  let bool = (computation : @core.ComputationSpec) => {
    @core.Property::boolean(
      "value",
      nullable=true,
      computation=Some(computation),
    )
  }
  let value_field = "size"
  match kind {
    "count" => int(Count(@core.CountSpec::new(record_name~, property_name~)))
    "count of some" =>
      int(
        Count(
          @core.CountSpec::new(record_name~, property_name~, match_exp=over(4)),
        ),
      )
    "sum" =>
      int(
        Summation(
          @core.SummationSpec::new(record_name~, property_name~, value_field~),
        ),
      )
    "weighted sum" =>
      int(
        WeightedSummation(
          @core.WeightedSummationSpec::new(
            record_name~,
            property_name~,
            value_field~,
            weight_field="weight",
          ),
        ),
      )
    "average" =>
      @core.Property::float(
        "value",
        nullable=true,
        computation=Some(
          Average(
            @core.AverageSpec::new(record_name~, property_name~, value_field~),
          ),
        ),
      )
    "min" =>
      int(Min(@core.MinSpec::new(record_name~, property_name~, value_field~)))
    "max" =>
      int(Max(@core.MaxSpec::new(record_name~, property_name~, value_field~)))
    "latest" =>
      int(
        LatestBy(
          @core.LatestBySpec::new(
            record_name~,
            property_name~,
            order_field="size",
            value_field="weight",
          ),
        ),
      )
    "any" =>
      bool(
        Any(@core.AnySpec::new(record_name~, property_name~, match_exp=over(4))),
      )
    _ =>
      bool(
        Every(
          @core.EverySpec::new(record_name~, property_name~, match_exp=over(9)),
        ),
      )
  }
}

///|
/// `Doc` and `Note` are merged into `Paper`, which `Item` merges with `Memo`.
/// With `from_shelf`, the shelf is the source of the relation.
fn lme_schema(
  kind : String,
  place : (String, String),
  cardinality : @core.Cardinality,
  from_shelf~ : Bool,
) -> @core.Schema raise Error {
  let properties = () => {
    [
      @core.Property::string("state", nullable=true),
      @core.Property::int("size", nullable=true),
      @core.Property::int("weight", nullable=true),
    ]
  }
  let view = (name : String, base_entity : String) => {
    @core.Entity::filtered(
      name,
      base_entity~,
      match_exp=@core.BoolExp::atom(
        "state",
        @core.MatchOp::eq(Json::string("open")),
      ),
    )
  }
  let (on, counted) = place
  @core.Schema::compile([
    @core.SchemaModule::new(
      "lme",
      entities=[
        @core.Entity::new("Doc", properties=properties()),
        @core.Entity::new("Note", properties=properties()),
        @core.Entity::new("Memo", properties=properties()),
        @core.Entity::merged(
          "Paper",
          input_entities=["Doc", "Note"],
          common_properties=properties(),
        ),
        @core.Entity::merged(
          "Item",
          input_entities=["Paper", "Memo"],
          common_properties=properties(),
        ),
        view("OpenDoc", "Doc"),
        view("OpenPaper", "Paper"),
        view("OpenItem", "Item"),
        @core.Entity::new("Shelf", properties=[lme_value(kind, counted)]),
      ],
      relations=[
        if from_shelf {
          @core.Relation::new(
            name=Some("Placed"),
            source="Shelf",
            source_property="docs",
            target=on,
            target_property="shelf",
            cardinality=match cardinality {
              ManyToOne => OneToMany
              OneToMany => ManyToOne
              other => other
            },
          )
        } else {
          @core.Relation::new(
            name=Some("Placed"),
            source=on,
            source_property="shelf",
            target="Shelf",
            target_property="docs",
            cardinality~,
          )
        },
      ],
    ),
  ])
}

///|
/// The value of a shelf: before a row is placed on it, then after the row is
/// placed, leaves the view, comes back, does both again, and is deleted.
async fn lme_steps(
  driver : &@driver.DatabaseDriver,
  schema : @core.Schema,
  from_shelf~ : Bool,
) -> Array[String] raise Error {
  let ctrl = @axiom.new_managed_controller(schema, driver).controller
  ctrl.setup()
  let writer = ctrl.test_writer(@test_support.TestCap::mint())
  let text = (value : String) => @driver.SqlValue::Text(value)
  let steps : Array[String] = []
  let look = async fn() {
    let value = ctrl.find_records("Shelf")[0].get("value")
    steps.push(
      match value {
        Some(Int(n)) => n.to_string()
        Some(Float(n)) => n.to_string()
        Some(Bool(b)) => b.to_string()
        None | Some(Null) => "null"
        other => @debug.to_string(other)
      },
    )
  }
  let _ = writer.create_fact("Shelf", Map([("id", text("s"))]))
  let _ = writer.create_fact(
    "Doc",
    Map([
      ("id", text("d")),
      ("state", text("open")),
      ("size", Int(5)),
      ("weight", Int(2)),
    ]),
  )
  look()
  let _ = if from_shelf {
    writer.create_relation("Placed", "s", "d")
  } else {
    writer.create_relation("Placed", "d", "s")
  }
  look()
  for state in ["shut", "open", "shut", "open"] {
    let _ = writer.update_fact(
      "Doc",
      Eq("id", text("d")),
      Map([("state", text(state))]),
    )
    look()
  }
  let _ = writer.delete_fact("Doc", Eq("id", text("d")))
  look()
  steps
}

///|
async fn lme_check(
  kinds : ReadOnlyArray[String],
  run : async (async (&@driver.DatabaseDriver) -> Unit) -> Unit,
) -> Unit {
  let wrong : Array[String] = []
  for kind in kinds {
    for place in lme_places {
      for
        cardinality in (
          [OneToOne, ManyToOne, OneToMany, ManyToMany] :
          Array[@core.Cardinality]) {
        for from_shelf in [false, true] {
          let schema = lme_schema(kind, place, cardinality, from_shelf~)
          run(async fn(driver) {
            let steps = lme_steps(driver, schema, from_shelf~)
            let (none, some) = (steps[0], steps[1])
            let wanted = [none, some, none, some, none, some, none]
            // An average or an answer of no row is told as null before there
            // was one, and as that of no row after
            let of_none = steps[6]
            let shown = steps.map(step => {
              if step == of_none {
                none
              } else {
                step
              }
            })
            if none == some || shown != wanted {
              wrong.push(
                "\{kind} of \{place.1}, on \{place.0}, \{@debug.to_string(cardinality)}, from the shelf \{from_shelf}: \{steps.join(" ")}",
              )
            }
          })
        }
      }
    }
  }
  assert_eq(wrong, [])
}

///|
async test "a row that leaves a view takes along its link by a relation of a merged entity (SQLite)" {
  lme_check(lme_kinds, async fn(run) {
    let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
    run(driver)
    driver.close()
  })
}

///|
async test "a row that leaves a view takes along its link by a relation of a merged entity (PostgreSQL)" {
  lme_check(["count"], async fn(run) {
    @driver.with_isolated_pg_db("links_of_merged", async fn(driver) {
      run(driver)
    })
  })
}
