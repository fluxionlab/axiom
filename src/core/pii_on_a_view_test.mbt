// The rows of a view are erased as rows of what it is a view of, so `Pii` on a
// property of the view alone would erase none, and say nothing. It is refused,
// and the message names where to put it.

///|
/// `Seen` is a view of `One`, `Deep` of `Seen` and `Both` of `Any`, that merges
/// `One` and `Two`, or the same of relations. `marks` are the marks on `mail`.
fn pov_schema(
  marks : Map[String, @core.FieldSensitivity],
  relations~ : Bool,
) -> @core.Schema raise @core.SchemaError {
  let own = (name : String) => {
    [
      @core.Property::string("who", nullable=true),
      @core.Property::string(
        "mail",
        nullable=true,
        sensitivity=marks.get_or_default(name, Public),
      ),
    ]
  }
  let of_view = (name : String) => {
    if marks.contains(name) {
      own(name)
    } else {
      []
    }
  }
  let match_exp = @core.BoolExp::atom("who", IsNotNull)
  let entities = [@core.Entity::new("Person")]
  let links : Array[@core.Relation] = []
  if relations {
    let link = (name : String, merged : @core.MergedRelationSpec?) => {
      @core.Relation::new(
        name=Some(name),
        source="Person",
        source_property="to_" + name.to_lower(),
        target="Person",
        target_property="from_" + name.to_lower(),
        cardinality=ManyToMany,
        properties=own(name),
        merged~,
      )
    }
    let view = (name : String, base_relation : String) => {
      @core.Relation::new(
        name=Some(name),
        source="Person",
        source_property="to_" + name.to_lower(),
        target="Person",
        target_property="from_" + name.to_lower(),
        cardinality=ManyToMany,
        properties=of_view(name),
        filtered=Some(
          @core.FilteredRelationSpec::new(base_relation~, match_exp~),
        ),
      )
    }
    links.push(link("One", None))
    links.push(link("Two", None))
    links.push(
      link(
        "Any",
        Some(
          @core.MergedRelationSpec::new(input_relations=["One", "Two"], common_properties=[
            @core.Property::string("who", nullable=true),
          ]),
        ),
      ),
    )
    links.push(view("Seen", "One"))
    links.push(view("Deep", "Seen"))
    links.push(view("Both", "Any"))
  } else {
    let view = (name : String, base_entity : String) => {
      @core.Entity::filtered(
        name,
        base_entity~,
        match_exp~,
        properties=of_view(name),
      )
    }
    entities.push(@core.Entity::new("One", properties=own("One")))
    entities.push(@core.Entity::new("Two", properties=own("Two")))
    entities.push(
      @core.Entity::merged(
        "Any",
        input_entities=["One", "Two"],
        common_properties=own("Any"),
      ),
    )
    entities.push(view("Seen", "One"))
    entities.push(view("Deep", "Seen"))
    entities.push(view("Both", "Any"))
  }
  @core.Schema::compile([
    @core.SchemaModule::new("pov", entities~, relations=links),
  ])
}

///|
test "a mark of whose a column is, on a column that the base does not have, is refused for the column" {
  let told = try {
    let _ = @core.Schema::compile([
      @core.SchemaModule::new("pov", entities=[
        @core.Entity::new("One", properties=[
          @core.Property::string("who", nullable=true),
        ]),
        @core.Entity::filtered(
          "Seen",
          base_entity="One",
          match_exp=@core.BoolExp::atom("who", IsNotNull),
          properties=[
            @core.Property::string(
              "mail",
              nullable=true,
              sensitivity=Pii(subject_kind="User", subject_key_path="who"),
            ),
          ],
        ),
      ]),
    ])
    "accepted"
  } catch {
    ConflictingDeclaration(kind="Entity", name="Seen", detail~) => detail
    _ => "another error"
  }
  assert_eq(
    told, "property 'mail' is not one of the base 'One'; a view has no columns of its own, declare it on the base",
  )
}

///|
test "a mark of whose a column is, on a view alone, is refused and told where to be put" {
  let mail : @core.FieldSensitivity = Pii(
    subject_kind="User",
    subject_key_path="who",
  )
  let other : @core.FieldSensitivity = Pii(
    subject_kind="User",
    subject_key_path="id",
  )
  let secret : @core.FieldSensitivity = SecretPii(
    subject_kind="User",
    subject_key_path="who",
  )
  let mail_told = "marked Pii of 'User' by 'who'"
  let other_told = "marked Pii of 'User' by 'id'"
  let secret_told = "marked SecretPii of 'User' by 'who'"
  let on_one = (view : String, mark : String, base : String) => {
    Some(
      "'mail' is \{mark} on the view '\{view}', while on 'One' it is \{base}. ",
    )
  }
  let on_any = (any : String, one : String, two : String) => {
    Some(
      "'mail' is \{mail_told} on the view 'Both', while on 'Any' it is \{any}, on its input 'One' it is \{one}, on its input 'Two' it is \{two}. ",
    )
  }
  let differs = Some(
    "property 'mail' is declared otherwise than on the base 'One'",
  )
  // How the refusal begins
  let cases : Array[(Map[String, @core.FieldSensitivity], String?)] = [
    (Map([("Seen", mail)]), on_one("Seen", mail_told, "not marked")),
    (Map([("Seen", secret)]), on_one("Seen", secret_told, "not marked")),
    (Map([("Deep", mail)]), on_one("Deep", mail_told, "not marked")),
    (Map([("Both", mail)]), on_any("not marked", "not marked", "not marked")),
    // Marked on the base, but as another's, or otherwise
    (
      Map([("One", other), ("Seen", mail)]),
      on_one("Seen", mail_told, other_told),
    ),
    (
      Map([("One", secret), ("Seen", mail)]),
      on_one("Seen", mail_told, secret_told),
    ),
    (
      Map([("One", mail), ("Seen", secret)]),
      on_one("Seen", secret_told, mail_told),
    ),
    (
      Map([("One", Secret), ("Seen", mail)]),
      on_one("Seen", mail_told, "marked Secret"),
    ),
    (
      Map([("Any", secret), ("Both", mail)]),
      on_any(secret_told, "not marked", "not marked"),
    ),
    // Marked on the inputs, or on one
    (
      Map([("One", mail), ("Two", mail), ("Both", mail)]),
      on_any("not marked", mail_told, mail_told),
    ),
    (
      Map([("One", mail), ("Both", mail)]),
      on_any("not marked", mail_told, "not marked"),
    ),
    // The mark of the base, and the same again
    (Map([("One", mail)]), None),
    (Map([("One", mail), ("Seen", mail), ("Deep", mail)]), None),
    (Map([("Any", mail), ("Both", mail)]), None),
    (Map([("One", mail), ("Two", mail), ("Both", Public)]), None),
    // Other differences are told as such
    (Map([("One", mail), ("Seen", Public)]), differs),
    (Map([("Seen", Secret)]), differs),
  ]
  for relations in [false, true] {
    for one in cases {
      let (marks, wanted) = one
      let told = try {
        let _ = pov_schema(marks, relations~)
        None
      } catch {
        ConflictingDeclaration(
          kind="FieldSensitivity"
          | "Entity"
          | "Relation",
          detail~,
          ..
        ) => Some(detail)
        _ => Some("another error")
      }
      let as_wanted = match (told, wanted) {
        (None, None) => true
        (Some(told), Some(wanted)) => told.has_prefix(wanted)
        _ => false
      }
      assert_eq(
        (relations, marks, told, as_wanted),
        (relations, marks, told, true),
      )
    }
  }
}
