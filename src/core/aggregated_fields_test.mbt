// An aggregation reads the rows it is of, and of links their ends. A field that
// leads on to another record had no value there: a sum of it was 0 for good. It
// is refused, and the message says of which entity a property has to keep it.

///|
/// What refuses the aggregation `kind` of `record_name` by `field`, or `None` if
/// it compiles.
fn agf_refusal(kind : String, record_name : String, field : String) -> String? {
  let of_doc = record_name == "Doc"
  let size = if of_doc { "size" } else { "source.size" }
  let attribute_query = [size, field]
  let callback_name = Some("asked")
  let spec : @core.ComputationSpec = match kind {
    "sum" =>
      Summation(@core.SummationSpec::new(record_name~, value_field=field))
    "sum by callback" =>
      Summation(
        @core.SummationSpec::new(
          record_name~,
          value_field=size,
          attribute_query~,
          callback_name~,
        ),
      )
    "average" =>
      Average(@core.AverageSpec::new(record_name~, value_field=field))
    "value of weighted sum" =>
      WeightedSummation(
        @core.WeightedSummationSpec::new(
          record_name~,
          value_field=field,
          weight_field=size,
        ),
      )
    "weight of weighted sum" =>
      WeightedSummation(
        @core.WeightedSummationSpec::new(
          record_name~,
          value_field=size,
          weight_field=field,
        ),
      )
    "min" => Min(@core.MinSpec::new(record_name~, value_field=field))
    "max" => Max(@core.MaxSpec::new(record_name~, value_field=field))
    "value of latest" =>
      LatestBy(
        @core.LatestBySpec::new(
          record_name~,
          order_field=size,
          value_field=field,
        ),
      )
    "order of latest" =>
      LatestBy(
        @core.LatestBySpec::new(
          record_name~,
          order_field=field,
          value_field=size,
        ),
      )
    "tie of latest" =>
      LatestBy(
        @core.LatestBySpec::new(
          record_name~,
          order_field=size,
          value_field=size,
          tie_breaker_field=Some(field),
        ),
      )
    "count by callback" =>
      Count(
        @core.CountSpec::new(record_name~, attribute_query~, callback_name~),
      )
    "any by callback" =>
      Any(@core.AnySpec::new(record_name~, attribute_query~, callback_name~))
    "every by callback" =>
      Every(
        @core.EverySpec::new(record_name~, attribute_query~, callback_name~),
      )
    _ =>
      // Nothing reads what it names
      Count(@core.CountSpec::new(record_name~, attribute_query~))
  }
  let relation = (
    name : String,
    source_property : String,
    target : String,
    cardinality : @core.Cardinality,
  ) => {
    @core.Relation::new(
      name=Some(name),
      source="Doc",
      source_property~,
      target~,
      target_property="docs_" + name.to_lower(),
      cardinality~,
      properties=if cardinality is ManyToMany {
        [
          @core.Property::int("rank", nullable=true),
          @core.Property::json("link", nullable=true),
        ]
      } else {
        []
      },
    )
  }
  try {
    let _ = @core.Schema::compile([
      @core.SchemaModule::new(
        "agf",
        entities=[
          @core.Entity::new("User", properties=[
            @core.Property::int("points", nullable=true),
          ]),
          @core.Entity::new("Shelf"),
          @core.Entity::new("Doc", properties=[
            @core.Property::int("size", nullable=true),
            @core.Property::json("meta", nullable=true),
            // Of the names that a path may begin with to say of whom it is
            @core.Property::json("source", nullable=true),
            @core.Property::json("target", nullable=true),
            @core.Property::json("record", nullable=true),
          ]),
        ],
        relations=[
          relation("Owner", "owner", "User", ManyToOne),
          relation("Friend", "friends", "User", ManyToMany),
          relation("Placed", "shelves", "Shelf", ManyToMany),
        ],
        dictionaries=[
          @core.RealDictionary::new(
            "found",
            if kind.contains("any") || kind.contains("every") {
              Boolean
            } else {
              Float
            },
            computation=Some(spec),
          ),
        ],
      ),
    ])
    None
  } catch {
    InvalidComputation(owner="found", detail~) => Some(detail)
    _ => Some("another error")
  }
}

///|
let agf_kinds : ReadOnlyArray[String] = [
  "sum", "average", "value of weighted sum", "weight of weighted sum", "min", "max",
  "value of latest", "order of latest", "tie of latest", "sum by callback", "count by callback",
  "any by callback", "every by callback",
]

///|
test "an aggregation of a column of another record is refused" {
  for kind in agf_kinds {
    for
      one in [
        ("Doc", "owner.points"),
        ("Doc", "friends.points"),
        ("Doc", "owner.id"),
        ("Doc", "record.owner.points"),
        ("Placed", "source.owner.points"),
        ("Owner", "source.friends.points"),
      ] {
      let (record_name, field) = one
      let told = agf_refusal(kind, record_name, field).unwrap_or("accepted")
      let role = if kind.contains("weight of") {
        "weight_field"
      } else if kind.contains("order of") {
        "order_field"
      } else if kind.contains("tie of") {
        "tie_breaker_field"
      } else if kind.contains("callback") {
        "attribute_query"
      } else {
        "value_field"
      }
      assert_eq(
        (
          kind,
          record_name,
          told,
          told.has_prefix(
            "the \{role} '\{field}' is a column of another record than 'Doc'",
          ),
        ),
        (kind, record_name, told, true),
      )
    }
  }
}

///|
test "the refusal of another record's id tells of the reference, which is in the row" {
  for kind in agf_kinds {
    let of_numbers = !kind.contains("callback") &&
      (kind.contains("sum") || kind == "average")
    for
      one in [
        ("Doc", "owner.id", Some("owner")),
        ("Placed", "source.owner.id", Some("source.owner")),
        // Not in the row, and not the id
        ("Doc", "friends.id", None),
        ("Doc", "owner.points", None),
      ] {
      let (record_name, field, reference) = one
      let told = agf_refusal(kind, record_name, field).unwrap_or("accepted")
      let wanted = if of_numbers { None } else { reference }
      let as_wanted = match wanted {
        Some(name) => told.has_suffix(". For the id alone, name '\{name}'")
        None => !told.contains("For the id alone")
      }
      assert_eq((kind, field, told, as_wanted), (kind, field, told, true))
      if reference is Some(name) {
        assert_eq(
          (kind, name, agf_refusal(kind, record_name, name)),
          (kind, name, None),
        )
      }
    }
  }
}

///|
test "an aggregation of a column of the row, or of an end of a link, is not refused" {
  for kind in agf_kinds {
    for
      one in [
        ("Doc", "size"),
        ("Doc", "meta.deep"),
        ("Doc", "source.owner.points"),
        ("Doc", "target.owner.points"),
        ("Doc", "record.source.owner.points"),
        ("Placed", "link.owner.points"),
        ("Doc", "id"),
        ("Placed", "rank"),
        ("Placed", "source.size"),
        ("Placed", "source.meta.deep"),
        ("Placed", "target.id"),
        ("Owner", "target.points"),
      ] {
      let (record_name, field) = one
      assert_eq(
        (kind, record_name, field, agf_refusal(kind, record_name, field)),
        (kind, record_name, field, None),
      )
    }
  }
  assert_eq(agf_refusal("count", "Doc", "owner.points"), None)
}
