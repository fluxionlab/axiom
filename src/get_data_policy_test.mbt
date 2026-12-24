// A `Get` returns what its `DataPolicy` and the query of the caller leave, by
// one rule for an entity, a relation and a view of either.

///|
fn grp_text(value : String) -> @driver.SqlValue {
  @driver.SqlValue::Text(value)
}

///|
/// What a `Get` is declared to read, what its caller asks for, and what it is
/// to answer: the rows, and the links the audit row of the same query names.
priv struct GrpCase {
  name : String
  record : String
  policy : @core.DataPolicy?
  query : @runtime.GetQueryOptions?
  answer : String
}

///|
fn grp_case(
  name : String,
  record : String,
  answer : String,
  policy~ : @core.DataPolicy? = None,
  query~ : @runtime.GetQueryOptions? = None,
) -> GrpCase {
  { name, record, policy, query, answer, }
}

///|
fn grp_is(key : String, value : String) -> @core.BoolExp {
  @core.BoolExp::atom(key, @core.MatchOp::eq(Json::string(value)))
}

///|
fn grp_policy(
  match_exp~ : @core.BoolExp? = None,
  columns~ : Array[String] = [],
  order_by~ : (String, String)? = None,
  limit~ : Int32? = None,
) -> @core.DataPolicy? {
  let modifier : Map[String, Json] = Map([])
  if order_by is Some((column, direction)) {
    modifier["orderBy"] = Json::array([
      Json::array([Json::string(column), Json::string(direction)]),
    ])
  }
  if limit is Some(limit) {
    modifier["limit"] = Json::number(limit.to_double())
  }
  Some(
    @core.DataPolicy::new(
      match_exp~,
      attribute_query=columns,
      modifier=if modifier.is_empty() {
        None
      } else {
        Some(Json::object(modifier))
      },
    ),
  )
}

///|
fn grp_asks(
  match_exp~ : @storage.MatchExp? = None,
  attribute_query~ : @storage.AttributeQuery? = None,
  order_by~ : Array[@storage.OrderBy] = [],
  limit~ : Int32? = None,
  offset~ : Int32? = None,
) -> @runtime.GetQueryOptions? {
  Some(
    @runtime.GetQueryOptions::new(
      match_exp~,
      attribute_query~,
      modifier=Some(@storage.Modifier::new(order_by~, limit~, offset~)),
    ),
  )
}

///|
/// `Share`, `Peer` and `AnyLike` are tables of their own; `Author` is a foreign
/// key of its source, `Shelf` one of its target. The key of `Held` is the column
/// that `Note`, another input of the same merged entity, has its secret in.
fn grp_relations() -> Array[@core.Relation] {
  let secret = @core.FieldSensitivity::Secret
  let mood = @core.Property::string("mood")
  let relation = fn(
    name : String,
    ends : (String, String, String, String),
    cardinality : @core.Cardinality,
    properties : Array[@core.Property],
  ) {
    let (source, source_property, target, target_property) = ends
    @core.Relation::new(
      name=Some(name),
      source~,
      source_property~,
      target~,
      target_property~,
      cardinality~,
      properties~,
    )
  }
  [
    relation("Share", ("Person", "shared", "Doc", "readers"), ManyToMany, [
      @core.Property::string("role"),
      @core.Property::int("weight"),
      @core.Property::string("code", sensitivity=secret),
    ]),
    @core.Relation::filtered(
      name="EditorShare",
      base_relation="Share",
      source="Person",
      source_property="edited",
      target="Doc",
      target_property="editors",
      cardinality=ManyToMany,
      match_exp=grp_is("role", "editor"),
    ),
    relation("Author", ("Doc", "author", "Person", "written"), ManyToOne, []),
    @core.Relation::filtered(
      name="LateAuthor",
      base_relation="Author",
      source="Doc",
      source_property="late_author",
      target="Person",
      target_property="written_late",
      cardinality=ManyToOne,
      match_exp=@core.BoolExp::atom(
        "source.level",
        @core.MatchOp::gte(Json::number(2)),
      ),
    ),
    relation("Shelf", ("Person", "shelf", "Doc", "keeper"), OneToMany, []),
    relation("Held", ("Card", "holder", "Person", "cards"), ManyToOne, []),
    @core.Relation::new(
      name=Some("Peer"),
      source="Person",
      source_property="peers",
      target="Person",
      target_property="peers",
      is_symmetric=true,
      cardinality=ManyToMany,
      properties=[@core.Property::int("since")],
    ),
    relation("LikeA", ("Person", "like_a", "Doc", "liked_a"), ManyToMany, [
      mood,
      @core.Property::string("hush", sensitivity=secret),
    ]),
    relation("LikeB", ("Person", "like_b", "Doc", "liked_b"), ManyToMany, [mood]),
    @core.Relation::new(
      name=Some("AnyLike"),
      source="Person",
      source_property="likes",
      target="Doc",
      target_property="liked",
      cardinality=ManyToMany,
      merged=Some(
        @core.MergedRelationSpec::new(input_relations=["LikeA", "LikeB"], common_properties=[
          mood,
        ]),
      ),
    ),
  ]
}

///|
/// Each case is an interaction, and a second one that is audited.
fn grp_schema(cases : Array[GrpCase]) -> @core.Schema raise Error {
  let secret = @core.FieldSensitivity::Secret
  let interactions : Array[@core.Interaction] = []
  for c in cases {
    let data = Some(@core.Data::new(c.record, policy=c.policy))
    let action = @core.Action::new(c.name, kind=Get)
    interactions.push(
      @core.Interaction::new(name=c.name, action~, data~, visibility=Public),
    )
    interactions.push(
      @core.Interaction::new(
        name=c.name + "_audited",
        action~,
        data~,
        visibility=Public,
        persistence=TransactionalAudit(
          capture_result_ids=true,
          retention_ttl_ms=None,
        ),
      ),
    )
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "grp",
      entities=[
        @core.Entity::new("Person", properties=[
          @core.Property::string("team"),
          @core.Property::string("token", sensitivity=secret),
        ]),
        @core.Entity::new("Doc", properties=[
          @core.Property::int("level"),
          @core.Property::string("key", sensitivity=secret),
          @core.Property::string("parent", nullable=true),
        ]),
        @core.Entity::new("Card", properties=[@core.Property::string("face")]),
        @core.Entity::new("Note", properties=[
          @core.Property::string("holder", sensitivity=secret),
        ]),
        @core.Entity::new(
          "Paper",
          merged=Some(
            @core.MergedEntitySpec::new(input_entities=["Card", "Note"]),
          ),
        ),
      ],
      relations=grp_relations(),
      interactions~,
    ),
  ])
}

///|
/// `ann` and `cid` are of the red team, `bob` of the blue one.
async fn grp_seed(ctrl : @runtime.Controller) -> Unit {
  let writer = ctrl.test_writer(@test_support.TestCap::mint())
  for row in [("ann", "red", "t1"), ("bob", "blue", "t2"), ("cid", "red", "t3")] {
    let (id, team, token) = row
    let _ = writer.create_fact(
      "Person",
      Map([
        ("id", grp_text(id)),
        ("team", grp_text(team)),
        ("token", grp_text(token)),
      ]),
    )
  }
  for row in [("d1", 1L, "ann"), ("d2", 2L, "bob"), ("d3", 3L, "cid")] {
    let (id, level, person) = row
    let _ = writer.create_fact(
      "Doc",
      Map([
        ("id", grp_text(id)),
        ("level", @driver.SqlValue::Int(level)),
        ("key", grp_text("k-" + id)),
        ("parent", if id == "d2" { grp_text("d1") } else { Null }),
      ]),
    )
    let _ = writer.create_relation("Author", id, person)
    let _ = writer.create_relation("Shelf", person, id)
  }
  let _ = writer.create_fact(
    "Card",
    Map([("id", grp_text("c1")), ("face", grp_text("ace"))]),
  )
  let _ = writer.create_relation("Held", "c1", "ann")
  let _ = writer.create_fact(
    "Note",
    Map([("id", grp_text("n1")), ("holder", grp_text("hidden"))]),
  )
  for
    row in [
      ("ann", "d1", "owner", 1L, "s1"),
      ("ann", "d2", "editor", 5L, "s2"),
      ("bob", "d2", "editor", 3L, "s3"),
      ("cid", "d3", "viewer", 4L, "s4"),
    ] {
    let (source, target, role, weight, code) = row
    let _ = writer.create_relation(
      "Share",
      source,
      target,
      properties=Map([
        ("role", grp_text(role)),
        ("weight", @driver.SqlValue::Int(weight)),
        ("code", grp_text(code)),
      ]),
    )
  }
  for row in [("ann", "bob", 7L), ("bob", "cid", 8L)] {
    let (one, other, since) = row
    let _ = writer.create_relation(
      "Peer",
      one,
      other,
      properties=Map([("since", @driver.SqlValue::Int(since))]),
    )
  }
  let _ = writer.create_relation(
    "LikeA",
    "bob",
    "d1",
    properties=Map([("mood", grp_text("glad")), ("hush", grp_text("h"))]),
  )
  let _ = writer.create_relation(
    "LikeB",
    "ann",
    "d1",
    properties=Map([("mood", grp_text("calm"))]),
  )
}

///|
fn grp_shown(value : @driver.SqlValue?) -> String {
  match value {
    Some(Text(text)) => text
    Some(Int(number)) => number.to_string()
    other => @debug.to_string(other)
  }
}

///|
fn grp_link(row : @storage.Record) -> String {
  grp_shown(row.get("source_id")) + "->" + grp_shown(row.get("target_id"))
}

///|
/// The ends of a link, if both are there, then its other columns by name. The
/// id of a link is made by the store, so only its presence is shown.
fn grp_row(row : @storage.Record) -> String {
  let columns : Array[String] = []
  let ends = row.get("source_id") is Some(_) && row.get("target_id") is Some(_)
  let names = [
    "id", "source_id", "target_id", "role", "weight", "since", "mood", "level",
  ]
  for column in names {
    if !(ends && column.has_suffix("id")) && row.get(column) is Some(value) {
      columns.push(column + "=" + grp_shown(Some(value)))
    }
  }
  for secret in ["code", "hush", "token", "key"] {
    if row.get(secret) is Some(_) {
      columns.push("SECRET " + secret)
    }
  }
  (if ends { [grp_link(row), ..columns] } else { columns }).join(" ")
}

///|
fn grp_refusal(err : Error) -> String {
  match err {
    @runtime.RuntimeError::AdmissionDenied(condition~, ..) =>
      "denied by \{condition}"
    @runtime.RuntimeError::Storage(InvalidQuery(_)) => "invalid query"
    @runtime.RuntimeError::Storage(UnknownProperty(..)) => "unknown property"
    @runtime.RuntimeError::Storage(UnknownRelation(..)) => "unknown relation"
    other => "failed: " + @debug.to_string(other)
  }
}

///|
/// What each case answers. A query that only reads, one in a business
/// transaction and an audited one are to return the same rows; where they do
/// not, all three are shown.
async fn grp_answers(
  driver : &@driver.DatabaseDriver,
  cases : Array[GrpCase],
) -> Array[String] {
  let ctrl = @computations.new_controller(grp_schema(cases), driver)
  ctrl.setup()
  grp_seed(ctrl)
  let answers : Array[String] = []
  for c in cases {
    let options = @runtime.DispatchOptions::new(query=c.query)
    let ctx = () => @runtime.InteractionContext::new()
    let links : Map[String, String] = Map([])
    if !["Doc", "Paper"].contains(c.record) {
      for row in ctrl.find_relations(c.record) {
        if row.id() is Some(id) {
          links[id] = grp_link(row)
        }
      }
    }
    let ask = async fn(read : async () -> @runtime.DispatchResult) -> String {
      read().data.map(grp_row).join("; ") catch {
        err => grp_refusal(err)
      }
    }
    let read = ask(async fn() { ctrl.dispatch(c.name, ctx(), options~) })
    let within = ask(async fn() {
      ctrl.run_in_business_transaction(
        @runtime.BusinessTransactionOptions::new(name="bt"),
        async fn(bt) { bt.dispatch(c.name, ctx(), query=c.query) },
      ).value
    })
    let mut named = ""
    let audited = ask(async fn() {
      let result = ctrl.dispatch(c.name + "_audited", ctx(), options~)
      let kept = ctrl
        .find_one(
          @core.interaction_event_entity_name,
          Eq("id", grp_text(result.event_id)),
        )
        .unwrap()
        .get("result_ids_json")
      guard kept is Some(Text(json)) && @json.parse(json) is Array(ids) else {
        fail("no ids are kept")
      }
      named = " | audited " +
        ids
        .map(id => {
          match id {
            String(id) => links.get(id).unwrap_or(id)
            other => other.stringify()
          }
        })
        .join(", ")
      result
    })
    let rows = if within == read && audited == read {
      read
    } else {
      "\{read} / in a transaction \{within} / audited \{audited}"
    }
    answers.push(c.name + ": " + rows + named)
  }
  answers
}

///|
async fn grp_check(
  driver : &@driver.DatabaseDriver,
  cases : Array[GrpCase],
) -> Unit {
  let answers = grp_answers(driver, cases)
  let wrong : Array[String] = []
  for i, c in cases {
    let expected = c.name + ": " + c.answer
    if answers[i] != expected {
      wrong.push("\{expected}\n   got \{answers[i]}")
    }
  }
  guard wrong.is_empty() else { fail(wrong.join("\n")) }
}

///|
fn grp_policy_cases() -> Array[GrpCase] {
  let asc = fn(column : String) { @storage.OrderBy::asc(column) }
  [
    grp_case(
      "OwnColumn",
      "Share",
      policy=grp_policy(
        match_exp=Some(grp_is("role", "editor")),
        order_by=Some(("weight", "asc")),
      ),
      "bob->d2 role=editor weight=3; ann->d2 role=editor weight=5 | audited bob->d2, ann->d2",
    ),
    grp_case(
      "BothEnds",
      "Share",
      policy=grp_policy(
        match_exp=Some(
          @core.BoolExp::and_(
            grp_is("source.team", "red"),
            @core.BoolExp::atom(
              "target.level",
              @core.MatchOp::gte(Json::number(2)),
            ),
          ),
        ),
        columns=["source_id", "target_id"],
        order_by=Some(("target.level", "desc")),
      ),
      "cid->d3; ann->d2 | audited cid->d3, ann->d2",
    ),
    grp_case(
      "BeyondAnEnd",
      "Share",
      policy=grp_policy(
        match_exp=Some(grp_is("target.author.team", "red")),
        columns=["source_id", "target_id"],
        order_by=Some(("weight", "asc")),
      ),
      "ann->d1; cid->d3 | audited ann->d1, cid->d3",
    ),
    grp_case(
      "ManyBeyondAnEnd",
      "Share",
      policy=grp_policy(match_exp=Some(grp_is("source.written.id", "d2")), columns=[
        "source_id", "target_id",
      ]),
      "bob->d2 | audited bob->d2",
    ),
    grp_case(
      "Nothing",
      "Share",
      policy=grp_policy(match_exp=Some(@core.BoolExp::False)),
      " | audited ",
    ),
    grp_case(
      "Columns",
      "Share",
      policy=grp_policy(columns=["role"], order_by=Some(("weight", "desc"))),
      "role=editor; role=viewer; role=editor; role=owner | audited ann->d2, cid->d3, bob->d2, ann->d1",
    ),
    grp_case(
      "FewerColumns",
      "Share",
      policy=grp_policy(columns=["role", "source_id"]),
      query=grp_asks(
        attribute_query=Some(Fields(["role", "weight"])),
        order_by=[asc("weight")],
        limit=Some(1),
      ),
      "role=owner | audited ann->d1",
    ),
    grp_case(
      "OtherColumns",
      "Share",
      policy=grp_policy(columns=["role"]),
      query=grp_asks(attribute_query=Some(Fields(["weight"]))),
      "denied by DataPolicy.attribute_query",
    ),
    grp_case(
      "Limit",
      "Share",
      policy=grp_policy(limit=Some(2), columns=["weight"]),
      query=grp_asks(order_by=[asc("weight")], limit=Some(10), offset=Some(1)),
      "weight=3; weight=4 | audited bob->d2, cid->d3",
    ),
    grp_case(
      "CallerNarrows",
      "Share",
      policy=grp_policy(match_exp=Some(grp_is("source.team", "red"))),
      query=grp_asks(
        match_exp=Some(
          Or(Eq("role", grp_text("editor")), Eq("role", grp_text("none"))),
        ),
      ),
      "ann->d2 role=editor weight=5 | audited ann->d2",
    ),
    grp_case(
      "CallerAlone",
      "Share",
      query=grp_asks(
        match_exp=Some(RelationMatch("target", Eq("level", Int(2L)))),
        order_by=[@storage.OrderBy::desc("source.team")],
      ),
      "ann->d2 role=editor weight=5; bob->d2 role=editor weight=3 | audited ann->d2, bob->d2",
    ),
    grp_case(
      "View",
      "EditorShare",
      policy=grp_policy(match_exp=Some(grp_is("source.team", "red"))),
      "ann->d2 role=editor weight=5 | audited ann->d2",
    ),
    grp_case(
      "KeyOfSource",
      "Author",
      policy=grp_policy(
        match_exp=Some(grp_is("target.team", "red")),
        order_by=Some(("source.level", "desc")),
      ),
      "d3->cid; d1->ann | audited d3->cid, d1->ann",
    ),
    grp_case(
      "KeyOfTarget",
      "Shelf",
      policy=grp_policy(
        match_exp=Some(grp_is("source.team", "red")),
        order_by=Some(("target.level", "desc")),
        limit=Some(1),
      ),
      "cid->d3 | audited cid->d3",
    ),
    grp_case(
      "KeyColumns",
      "Author",
      policy=grp_policy(columns=["target_id"]),
      query=grp_asks(match_exp=Some(Eq("source_id", grp_text("d2")))),
      "target_id=bob | audited d2->bob",
    ),
    grp_case(
      "ViewOfKey",
      "LateAuthor",
      policy=grp_policy(match_exp=Some(grp_is("target.team", "red"))),
      "d3->cid | audited d3->cid",
    ),
    grp_case(
      "Under",
      "Share",
      policy=grp_policy(columns=["source_id", "target_id"]),
      query=grp_asks(
        match_exp=Some(
          @storage.MatchExp::hierarchy(
            parent_key="target.parent",
            root_id=grp_text("d1"),
          ),
        ),
        order_by=[asc("weight")],
      ),
      "ann->d1; bob->d2; ann->d2 | audited ann->d1, bob->d2, ann->d2",
    ),
    grp_case("SharedColumn", "Held", "c1->ann | audited c1->ann"),
    grp_case(
      "Merged",
      "AnyLike",
      policy=grp_policy(match_exp=Some(grp_is("source.team", "red"))),
      "ann->d1 mood=calm | audited ann->d1",
    ),
    grp_case(
      "MergedInput",
      "LikeA",
      policy=grp_policy(match_exp=Some(grp_is("mood", "calm"))),
      " | audited ",
    ),
    // As stored, which is how a filtered relation reads its ends too
    grp_case(
      "Symmetric",
      "Peer",
      policy=grp_policy(match_exp=Some(grp_is("source.team", "blue"))),
      "bob->cid since=8 | audited bob->cid",
    ),
  ]
}

///|
/// What a caller cannot ask of a relation is refused, not left out.
fn grp_refused_cases() -> Array[GrpCase] {
  let secret = "denied by FieldSensitivity::Secret"
  let matches = fn(name, match_exp, answer) {
    grp_case(name, "Share", query=grp_asks(match_exp=Some(match_exp)), answer)
  }
  let orders = fn(name, column : String, answer) {
    grp_case(
      name,
      "Share",
      query=grp_asks(order_by=[@storage.OrderBy::asc(column)]),
      answer,
    )
  }
  [
    matches("NoColumn", Eq("nope", grp_text("x")), "unknown property"),
    matches(
      "NoRelation",
      RelationMatch("nope", Eq("id", grp_text("x"))),
      "unknown relation",
    ),
    matches(
      "Exists",
      @storage.MatchExp::exists(target_entity="Doc", join_pairs=[
        @core.KeyEquiJoinPair::new(
          host_property="target_id",
          source_property="id",
        ),
      ]),
      "invalid query",
    ),
    matches(
      "Hierarchy",
      @storage.MatchExp::hierarchy(parent_key="role", root_id=grp_text("x")),
      "invalid query",
    ),
    orders("NoOrder", "nope", "unknown property"),
    grp_case(
      "Tree",
      "Share",
      query=grp_asks(
        attribute_query=Some(
          Tree(fields=["role"], relations=[
            @storage.RelationQuery::new("source"),
          ]),
        ),
      ),
      "invalid query",
    ),
    grp_case(
      "Scan",
      "Share",
      query=Some(
        @runtime.GetQueryOptions::new(iterative_scan=Some(RelaxedOrder)),
      ),
      "invalid query",
    ),
    grp_case(
      "Distance",
      "Share",
      query=Some(@runtime.GetQueryOptions::new(include_distance_as=Some("far"))),
      "invalid query",
    ),
    matches("SecretColumn", StartsWith("code", "s"), secret),
    matches("SecretOfAnEnd", Eq("source.token", grp_text("t2")), secret),
    matches(
      "SecretWithin",
      Not(RelationMatch("target", Contains("author.token", "t"))),
      secret,
    ),
    matches("SecretCompared", FieldRef("role", Lt, "code"), secret),
    orders("SecretOrder", "code", secret),
    orders("SecretOrderOfAnEnd", "target.key", secret),
  ]
}

///|
/// No way a caller has to filter or order by a secret column is let through;
/// what the declaration itself says about one is.
fn grp_entity_cases() -> Array[GrpCase] {
  let secret = "denied by FieldSensitivity::Secret"
  let doc = fn(name, match_exp : @storage.MatchExp, answer) {
    grp_case(name, "Doc", query=grp_asks(match_exp=Some(match_exp)), answer)
  }
  let tree = fn(name, relation : @storage.RelationQuery) {
    grp_case(
      name,
      "Doc",
      query=grp_asks(
        attribute_query=Some(Tree(fields=["id"], relations=[relation])),
      ),
      secret,
    )
  }
  let pair = fn(host_property : String, source_property : String) {
    @core.KeyEquiJoinPair::new(host_property~, source_property~)
  }
  let token : @storage.MatchExp = StartsWith("token", "t")
  let by_token = Some(
    @storage.Modifier::new(order_by=[@storage.OrderBy::asc("token")]),
  )
  let author = pair("author", "id")
  [
    grp_case(
      "PolicyOnSecret",
      "Doc",
      policy=grp_policy(match_exp=Some(grp_is("key", "k-d2"))),
      "id=d2 level=2 | audited d2",
    ),
    doc(
      "Open",
      And(Eq("author.team", grp_text("red")), Gt("level", Int(1L))),
      "id=d3 level=3 | audited d3",
    ),
    grp_case(
      "HiddenColumn",
      "Doc",
      policy=grp_policy(columns=["id"]),
      query=grp_asks(match_exp=Some(Eq("level", Int(1L)))),
      "id=d1 | audited d1",
    ),
    doc("Equal", Eq("key", grp_text("k-d2")), secret),
    doc("OneOf", Or(All, In("key", [grp_text("k-d2")])), secret),
    doc("Absent", Not(IsNull("key")), secret),
    doc("Range", Between("key", grp_text("a"), grp_text("z")), secret),
    doc("Compared", FieldRef("id", Lt, "key"), secret),
    doc("Own", CustomOp("key", "near", grp_text("k")), secret),
    doc(
      "Parent",
      @storage.MatchExp::hierarchy(parent_key="key", root_id=grp_text("k")),
      secret,
    ),
    doc("OneHop", Eq("author.token", grp_text("t2")), secret),
    doc("ManyHops", Eq("readers.written.key", grp_text("k-d2")), secret),
    doc("Within", RelationMatch("readers", token), secret),
    doc("WithinPath", RelationMatch("readers.written", IsNull("key")), secret),
    doc("OnLink", RelationLinkMatch("readers", Like("code", "s%"), All), secret),
    doc("BesideLink", RelationLinkMatch("readers", All, token), secret),
    doc(
      "ExistsFilter",
      @storage.MatchExp::exists(
        target_entity="Person",
        join_pairs=[author],
        filter=token,
      ),
      secret,
    ),
    doc(
      "ExistsHost",
      @storage.MatchExp::exists(target_entity="Person", join_pairs=[
        author,
        pair("key", "team"),
      ]),
      secret,
    ),
    doc(
      "ExistsSource",
      @storage.MatchExp::not_exists(target_entity="Person", join_pairs=[
        pair("id", "token"),
      ]),
      secret,
    ),
    grp_case(
      "Order",
      "Doc",
      query=grp_asks(order_by=[
        @storage.OrderBy::asc("level"),
        @storage.OrderBy::desc("key"),
      ]),
      secret,
    ),
    grp_case(
      "OrderOneHop",
      "Doc",
      query=grp_asks(order_by=[@storage.OrderBy::desc("author.token")]),
      secret,
    ),
    tree("Subtree", @storage.RelationQuery::new("readers", match_exp=token)),
    tree(
      "SubtreeOrder",
      @storage.RelationQuery::new("readers", modifier=by_token),
    ),
    tree(
      "DeepSubtree",
      @storage.RelationQuery::new(
        "readers",
        sub_nodes=[
          @storage.NestedRelationQueryNode::new("written", child_indices=[1]),
          @storage.NestedRelationQueryNode::new("author", match_exp=token),
        ],
        child_indices=[0],
      ),
    ),
    // `holder` is a secret of the input `Note`
    grp_case(
      "MergedSecret",
      "Paper",
      query=grp_asks(match_exp=Some(StartsWith("holder", "hid"))),
      secret,
    ),
    grp_case(
      "MergedSecretOrder",
      "Paper",
      query=grp_asks(order_by=[@storage.OrderBy::asc("holder")]),
      secret,
    ),
    grp_case(
      "OtherInput",
      "LikeB",
      query=grp_asks(match_exp=Some(IsNull("hush"))),
      secret,
    ),
    grp_case(
      "AnyInput",
      "AnyLike",
      query=grp_asks(match_exp=Some(IsNull("hush"))),
      secret,
    ),
  ]
}

///|
async fn grp_on_sqlite(cases : Array[GrpCase]) -> Unit {
  grp_check(@driver.SqliteDriver::open_memory(), cases)
}

///|
async fn grp_on_postgres(cases : Array[GrpCase]) -> Unit {
  @driver.with_isolated_pg_db("grp", async fn(pg) { grp_check(pg, cases) })
}

///|
async test "a Get of a relation returns what its policy and its caller leave (SQLite)" {
  grp_on_sqlite(grp_policy_cases())
}

///|
async test "a Get of a relation returns what its policy and its caller leave (PostgreSQL)" {
  grp_on_postgres(grp_policy_cases())
}

///|
async test "a Get of a relation refuses what it cannot apply (SQLite)" {
  grp_on_sqlite(grp_refused_cases())
}

///|
async test "a Get of a relation refuses what it cannot apply (PostgreSQL)" {
  grp_on_postgres(grp_refused_cases())
}

///|
async test "a caller of a Get cannot filter or order by a secret column (SQLite)" {
  grp_on_sqlite(grp_entity_cases())
}

///|
async test "a caller of a Get cannot filter or order by a secret column (PostgreSQL)" {
  grp_on_postgres(grp_entity_cases())
}

///|
/// A tree is read with more than one statement. Before each of them in turn the
/// caller orders the people of a document, `ann` and `bob`, by their secret
/// instead, which is the other way around.
async test "an order a Get query changes after handing it over does not tell the order of a secret" {
  let inner : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let later : SclLater = { left: 0, change: None, }
  let ctrl = @computations.new_controller(
    grp_schema([grp_case("List", "Doc", "")]),
    SclDriver::{ inner, later, },
  )
  ctrl.setup()
  grp_seed(ctrl)
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Person",
      Eq("id", grp_text("ann")),
      Map([("token", grp_text("t9"))]),
    )
  let seen : Array[String] = []
  let mut changed = true
  while changed {
    let order_by = [@storage.OrderBy::asc("id")]
    later.left = seen.length()
    later.change = Some(() => order_by[0] = @storage.OrderBy::asc("token"))
    let readers = @storage.RelationQuery::new(
      "readers",
      modifier=Some(@storage.Modifier::new(order_by~)),
    )
    let result = ctrl.dispatch(
      "List",
      @runtime.InteractionContext::new(),
      options=@runtime.DispatchOptions::new(
        query=grp_asks(
          match_exp=Some(Eq("id", grp_text("d2"))),
          attribute_query=Some(Tree(fields=["id"], relations=[readers])),
        ),
      ),
    )
    changed = later.change is None
    later.change = None
    if changed {
      guard result.data[0].relations.get("readers") is Some(Many(people)) else {
        fail("the people are not read")
      }
      seen.push(
        people.map(person => grp_shown(person.fields.get("id"))).join(" "),
      )
    }
  }
  assert_eq(seen.join(", "), "ann bob, ann bob")
}

///|
/// SQLite has no distances, so this runs on PostgreSQL alone.
async test "a Get of a relation orders by the distance to a vector that is not secret" {
  let answers = @driver.with_isolated_pg_db("grp_vec", async fn(pg) {
    let driver : &@driver.DatabaseDriver = pg
    let _ = driver.execute("CREATE EXTENSION IF NOT EXISTS vector", [])
    let vec2 = @core.CustomPropertyTypeDesc::new(
      "grp_vec2",
      sqlite_type="TEXT",
      postgres_type="vector(2)",
    )
    let ctrl = @computations.new_controller(
      @core.Schema::new(
        entities=[@core.Entity::new("Doc")],
        relations=[
          @core.Relation::new(
            name=Some("Near"),
            source="Doc",
            source_property="near",
            target="Doc",
            target_property="near_of",
            cardinality=ManyToMany,
            properties=[
              @core.Property::custom("open", vec2),
              @core.Property::custom("hidden", vec2, sensitivity=Secret),
            ],
          ),
        ],
        interactions=[
          @core.Interaction::new(
            name="List",
            action=@core.Action::new("List", kind=Get),
            data=Some(@core.Data::new("Near")),
            visibility=Public,
          ),
        ],
        custom_property_types=[vec2],
      ),
      driver,
    )
    ctrl.setup()
    let writer = ctrl.test_writer(@test_support.TestCap::mint())
    for id in ["a", "b"] {
      let _ = writer.create_fact("Doc", Map([("id", grp_text(id))]))
    }
    for link in [("a", "b", "[0,1]"), ("b", "a", "[1,0]")] {
      let _ = writer.create_relation(
        "Near",
        link.0,
        link.1,
        properties=Map([
          ("open", grp_text(link.2)),
          ("hidden", grp_text(link.2)),
        ]),
      )
    }
    let by = async fn(property : String) {
      let order_by = [@storage.OrderBy::distance(property, [1.0, 0.0])]
      ctrl.dispatch(
        "List",
        @runtime.InteractionContext::new(),
        options=@runtime.DispatchOptions::new(query=grp_asks(order_by~)),
      ).data
      .map(grp_link)
      .join(" ") catch {
        err => grp_refusal(err)
      }
    }
    by("open") + ", " + by("hidden")
  })
  assert_eq(answers, "b->a a->b, denied by FieldSensitivity::Secret")
}
