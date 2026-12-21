///|
fn rec_ids(recs : Array[@storage.Record]) -> Array[String] {
  recs.map(fn(r) { r.id().unwrap() })
}

///|
fn build_q1_3vl_schema() -> @core.Schema raise @core.SchemaError {
  let item = @core.Entity::new("Item", properties=[
    @core.Property::string("code", nullable=true),
    @core.Property::int("a", nullable=true),
    @core.Property::int("b", nullable=true),
    @core.Property::boolean("flag", nullable=true),
  ])
  @core.Schema::new(entities=[item], relations=[])
}

///|
async fn verify_q1_match_exp_and_3vl(driver : &@driver.DatabaseDriver) -> Unit {
  let schema = build_q1_3vl_schema()
  let storage = @storage.ERStorage::new(schema, driver.dialect())
  storage.setup(driver)
  let events : Array[@storage.RecordMutationEvent] = []

  // Seed 6 rows covering scalar values, equal/less/greater pairs, case variants, wildcards, and NULLs
  let rows_data : Array[Map[String, @driver.SqlValue]] = [
    Map([
      ("id", @driver.SqlValue::Text("i1")),
      ("code", @driver.SqlValue::Text("Alpha")),
      ("a", @driver.SqlValue::Int(10L)),
      ("b", @driver.SqlValue::Int(10L)),
      ("flag", @driver.SqlValue::Bool(true)),
    ]),
    Map([
      ("id", @driver.SqlValue::Text("i2")),
      ("code", @driver.SqlValue::Text("alpha")),
      ("a", @driver.SqlValue::Int(10L)),
      ("b", @driver.SqlValue::Int(20L)),
      ("flag", @driver.SqlValue::Bool(false)),
    ]),
    Map([
      ("id", @driver.SqlValue::Text("i3")),
      ("code", @driver.SqlValue::Text("100%_val\\end%")),
      ("a", @driver.SqlValue::Int(20L)),
      ("b", @driver.SqlValue::Int(10L)),
      ("flag", @driver.SqlValue::Bool(true)),
    ]),
    Map([
      ("id", @driver.SqlValue::Text("i4")),
      ("code", @driver.SqlValue::Text("100axval\\endx")),
      ("a", @driver.SqlValue::Int(30L)),
      ("b", @driver.SqlValue::Null),
      ("flag", @driver.SqlValue::Null),
    ]),
    Map([
      ("id", @driver.SqlValue::Text("i5")),
      ("code", @driver.SqlValue::Text("mid_50%_\\x_tail")),
      ("a", @driver.SqlValue::Null),
      ("b", @driver.SqlValue::Int(10L)),
      ("flag", @driver.SqlValue::Bool(false)),
    ]),
    Map([
      ("id", @driver.SqlValue::Text("i6")),
      ("code", @driver.SqlValue::Null),
      ("a", @driver.SqlValue::Null),
      ("b", @driver.SqlValue::Null),
      ("flag", @driver.SqlValue::Null),
    ]),
  ]
  for row in rows_data {
    let _ = storage.create(@kernel.Cap::mint(), driver, "Item", row, events)
  }

  // 1. Eq / Ne with NULL (IS NULL / IS NOT NULL) vs non-NULL (3VL UNKNOWN on NULL rows)
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Item",
        match_exp=@storage.MatchExp::Eq("a", @driver.SqlValue::Null),
      ),
    ),
    ["i5", "i6"],
  )
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Item",
        match_exp=@storage.MatchExp::Ne("a", @driver.SqlValue::Null),
      ),
    ),
    ["i1", "i2", "i3", "i4"],
  )
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Item",
        match_exp=@storage.MatchExp::Not(
          @storage.MatchExp::Eq("a", @driver.SqlValue::Null),
        ),
      ),
    ),
    ["i1", "i2", "i3", "i4"],
  )
  assert_eq(
    rec_ids(
      storage.find(driver, "Item", match_exp=@storage.MatchExp::IsNull("a")),
    ),
    ["i5", "i6"],
  )
  assert_eq(
    rec_ids(
      storage.find(driver, "Item", match_exp=@storage.MatchExp::IsNotNull("a")),
    ),
    ["i1", "i2", "i3", "i4"],
  )
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Item",
        match_exp=@storage.MatchExp::Eq("a", @driver.SqlValue::Int(10L)),
      ),
    ),
    ["i1", "i2"],
  )
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Item",
        match_exp=@storage.MatchExp::Ne("a", @driver.SqlValue::Int(10L)),
      ),
    ),
    ["i3", "i4"],
  )
  // NOT (a = 10) excludes NULL rows (i5, i6)
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Item",
        match_exp=@storage.MatchExp::Not(
          @storage.MatchExp::Eq("a", @driver.SqlValue::Int(10L)),
        ),
      ),
    ),
    ["i3", "i4"],
  )
  // NOT (a <> 10) excludes NULL rows (i5, i6)
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Item",
        match_exp=@storage.MatchExp::Not(
          @storage.MatchExp::Ne("a", @driver.SqlValue::Int(10L)),
        ),
      ),
    ),
    ["i1", "i2"],
  )

  // 2. Ordering comparisons Gt / Gte / Lt / Lte + NOT under 3VL + Null RHS rejection
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Item",
        match_exp=@storage.MatchExp::Gt("a", @driver.SqlValue::Int(10L)),
      ),
    ),
    ["i3", "i4"],
  )
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Item",
        match_exp=@storage.MatchExp::Gte("a", @driver.SqlValue::Int(20L)),
      ),
    ),
    ["i3", "i4"],
  )
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Item",
        match_exp=@storage.MatchExp::Lt("a", @driver.SqlValue::Int(20L)),
      ),
    ),
    ["i1", "i2"],
  )
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Item",
        match_exp=@storage.MatchExp::Lte("a", @driver.SqlValue::Int(20L)),
      ),
    ),
    ["i1", "i2", "i3"],
  )
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Item",
        match_exp=@storage.MatchExp::Not(
          @storage.MatchExp::Gt("a", @driver.SqlValue::Int(10L)),
        ),
      ),
    ),
    ["i1", "i2"],
  )
  let mut saw_gt_null = false
  try {
    let _ = storage.find(
      driver,
      "Item",
      match_exp=@storage.MatchExp::Gt("a", @driver.SqlValue::Null),
    )
  } catch {
    @storage.StorageError::InvalidQuery(_) => saw_gt_null = true
    _ => ()
  }
  assert_true(saw_gt_null)

  // 3. Strict Kleene 3VL for In / NotIn (empty, non-null, mixed with NULL, all-NULL)
  assert_eq(
    rec_ids(
      storage.find(driver, "Item", match_exp=@storage.MatchExp::In("a", [])),
    ),
    [],
  )
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Item",
        match_exp=@storage.MatchExp::Not(@storage.MatchExp::In("a", [])),
      ),
    ),
    ["i1", "i2", "i3", "i4", "i5", "i6"],
  )
  assert_eq(
    rec_ids(
      storage.find(driver, "Item", match_exp=@storage.MatchExp::NotIn("a", [])),
    ),
    ["i1", "i2", "i3", "i4", "i5", "i6"],
  )
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Item",
        match_exp=@storage.MatchExp::Not(@storage.MatchExp::NotIn("a", [])),
      ),
    ),
    [],
  )
  // Non-null list
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Item",
        match_exp=@storage.MatchExp::In("a", [@driver.SqlValue::Int(10L)]),
      ),
    ),
    ["i1", "i2"],
  )
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Item",
        match_exp=@storage.MatchExp::NotIn("a", [@driver.SqlValue::Int(10L)]),
      ),
    ),
    ["i3", "i4"],
  )
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Item",
        match_exp=@storage.MatchExp::Not(
          @storage.MatchExp::NotIn("a", [@driver.SqlValue::Int(10L)]),
        ),
      ),
    ),
    ["i1", "i2"],
  )
  // Mixed with NULL: IN (10, NULL) => i1, i2 (others UNKNOWN); NOT IN (10, NULL) => []
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Item",
        match_exp=@storage.MatchExp::In("a", [
          @driver.SqlValue::Int(10L),
          @driver.SqlValue::Null,
        ]),
      ),
    ),
    ["i1", "i2"],
  )
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Item",
        match_exp=@storage.MatchExp::Not(
          @storage.MatchExp::In("a", [
            @driver.SqlValue::Int(10L),
            @driver.SqlValue::Null,
          ]),
        ),
      ),
    ),
    [],
  )
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Item",
        match_exp=@storage.MatchExp::NotIn("a", [
          @driver.SqlValue::Int(10L),
          @driver.SqlValue::Null,
        ]),
      ),
    ),
    [],
  )
  // NOT (a NOT IN (10, NULL)): 10 -> NOT FALSE = TRUE (i1, i2); 20/30/NULL -> NOT UNKNOWN = UNKNOWN
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Item",
        match_exp=@storage.MatchExp::Not(
          @storage.MatchExp::NotIn("a", [
            @driver.SqlValue::Int(10L),
            @driver.SqlValue::Null,
          ]),
        ),
      ),
    ),
    ["i1", "i2"],
  )
  // All-NULL list: always UNKNOWN regardless of NOT
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Item",
        match_exp=@storage.MatchExp::In("a", [@driver.SqlValue::Null]),
      ),
    ),
    [],
  )
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Item",
        match_exp=@storage.MatchExp::NotIn("a", [@driver.SqlValue::Null]),
      ),
    ),
    [],
  )
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Item",
        match_exp=@storage.MatchExp::Not(
          @storage.MatchExp::In("a", [@driver.SqlValue::Null]),
        ),
      ),
    ),
    [],
  )
  // Kleene absorption: UNKNOWN OR TRUE == TRUE; NOT (UNKNOWN AND FALSE) == TRUE
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Item",
        match_exp=@storage.MatchExp::Or(
          @storage.MatchExp::In("a", [@driver.SqlValue::Null]),
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text("i6")),
        ),
      ),
    ),
    ["i6"],
  )
  // Boolean column In / NotIn with NULL list element under 3VL
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Item",
        match_exp=@storage.MatchExp::In("flag", [
          @driver.SqlValue::Bool(true),
          @driver.SqlValue::Null,
        ]),
      ),
    ),
    ["i1", "i3"],
  )
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Item",
        match_exp=@storage.MatchExp::NotIn("flag", [
          @driver.SqlValue::Bool(true),
          @driver.SqlValue::Null,
        ]),
      ),
    ),
    [],
  )
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Item",
        match_exp=@storage.MatchExp::Not(
          @storage.MatchExp::And(
            @storage.MatchExp::In("a", [@driver.SqlValue::Null]),
            @storage.MatchExp::Eq("id", @driver.SqlValue::Text("no_such_id")),
          ),
        ),
      ),
    ),
    ["i1", "i2", "i3", "i4", "i5", "i6"],
  )

  // 4. Between & NOT Between under 3VL + Null-bound fail-fast
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Item",
        match_exp=@storage.MatchExp::Between(
          "a",
          @driver.SqlValue::Int(10L),
          @driver.SqlValue::Int(20L),
        ),
      ),
    ),
    ["i1", "i2", "i3"],
  )
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Item",
        match_exp=@storage.MatchExp::Not(
          @storage.MatchExp::Between(
            "a",
            @driver.SqlValue::Int(10L),
            @driver.SqlValue::Int(20L),
          ),
        ),
      ),
    ),
    ["i4"],
  )
  let mut saw_between_lo_null = false
  try {
    let _ = storage.find(
      driver,
      "Item",
      match_exp=@storage.MatchExp::Between(
        "a",
        @driver.SqlValue::Null,
        @driver.SqlValue::Int(20L),
      ),
    )
  } catch {
    @storage.StorageError::InvalidQuery(_) => saw_between_lo_null = true
    _ => ()
  }
  assert_true(saw_between_lo_null)
  let mut saw_between_hi_null = false
  try {
    let _ = storage.find(
      driver,
      "Item",
      match_exp=@storage.MatchExp::Between(
        "a",
        @driver.SqlValue::Int(10L),
        @driver.SqlValue::Null,
      ),
    )
  } catch {
    @storage.StorageError::InvalidQuery(_) => saw_between_hi_null = true
    _ => ()
  }
  assert_true(saw_between_hi_null)

  // 5. Case-sensitive Like / NotLike and literal-escaped Contains / StartsWith / EndsWith under 3VL
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Item",
        match_exp=@storage.MatchExp::Like("code", "Alp%"),
      ),
    ),
    ["i1"],
  )
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Item",
        match_exp=@storage.MatchExp::Like("code", "alp%"),
      ),
    ),
    ["i2"],
  )
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Item",
        match_exp=@storage.MatchExp::NotLike("code", "%lpha"),
      ),
    ),
    ["i3", "i4", "i5"],
  )
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Item",
        match_exp=@storage.MatchExp::Not(
          @storage.MatchExp::Like("code", "%lpha"),
        ),
      ),
    ),
    ["i3", "i4", "i5"],
  )
  // Literal wildcard escaping (must match i3/i5 literally, NOT i4!)
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Item",
        match_exp=@storage.MatchExp::StartsWith("code", "100%_"),
      ),
    ),
    ["i3"],
  )
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Item",
        match_exp=@storage.MatchExp::EndsWith("code", "\\end%"),
      ),
    ),
    ["i3"],
  )
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Item",
        match_exp=@storage.MatchExp::Contains("code", "50%_\\x"),
      ),
    ),
    ["i5"],
  )
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Item",
        match_exp=@storage.MatchExp::Not(
          @storage.MatchExp::Contains("code", "50%_\\x"),
        ),
      ),
    ),
    ["i1", "i2", "i3", "i4"],
  )

  // 6. FieldRef column-to-column comparisons (NULL op NULL is UNKNOWN, never TRUE!)
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Item",
        match_exp=@storage.MatchExp::FieldRef("a", @storage.FieldRefOp::Eq, "b"),
      ),
    ),
    ["i1"],
  )
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Item",
        match_exp=@storage.MatchExp::FieldRef("a", @storage.FieldRefOp::Ne, "b"),
      ),
    ),
    ["i2", "i3"],
  )
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Item",
        match_exp=@storage.MatchExp::FieldRef("a", @storage.FieldRefOp::Gt, "b"),
      ),
    ),
    ["i3"],
  )
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Item",
        match_exp=@storage.MatchExp::FieldRef(
          "a",
          @storage.FieldRefOp::Gte,
          "b",
        ),
      ),
    ),
    ["i1", "i3"],
  )
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Item",
        match_exp=@storage.MatchExp::FieldRef("a", @storage.FieldRefOp::Lt, "b"),
      ),
    ),
    ["i2"],
  )
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Item",
        match_exp=@storage.MatchExp::FieldRef(
          "a",
          @storage.FieldRefOp::Lte,
          "b",
        ),
      ),
    ),
    ["i1", "i2"],
  )
  // NOT (a = b) still excludes rows where either a or b is NULL (i4, i5, i6)
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Item",
        match_exp=@storage.MatchExp::Not(
          @storage.MatchExp::FieldRef("a", @storage.FieldRefOp::Eq, "b"),
        ),
      ),
    ),
    ["i2", "i3"],
  )
}

///|
async test "SQLite MatchExp full operator matrix and Kleene 3-valued NULL semantics" {
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  verify_q1_match_exp_and_3vl(driver)
  driver.close()
}

///|
async test "PostgreSQL MatchExp full operator matrix and Kleene 3-valued NULL semantics" {
  @driver.with_isolated_pg_db("q03_c1_q1", async fn(pg) {
    let driver : &@driver.DatabaseDriver = pg
    verify_q1_match_exp_and_3vl(driver)
  })
}

///|
fn build_org_graph_schema() -> @core.Schema raise @core.SchemaError {
  let company = @core.Entity::new("Company", properties=[
    @core.Property::string("name"),
    @core.Property::string("country", nullable=true),
  ])
  let dept = @core.Entity::new("Dept", properties=[
    @core.Property::string("name"),
    @core.Property::string("region", nullable=true),
    @core.Property::int("budget", nullable=true),
  ])
  let employee = @core.Entity::new("Employee", properties=[
    @core.Property::string("name"),
    @core.Property::int("tier", nullable=true),
    @core.Property::int("score", nullable=true),
  ])
  let locker = @core.Entity::new("Locker", properties=[
    @core.Property::string("code"),
  ])
  let team = @core.Entity::new("Team", properties=[
    @core.Property::string("kind"),
  ])
  let skill = @core.Entity::new("Skill", properties=[
    @core.Property::string("label"),
    @core.Property::boolean("core", nullable=true),
  ])

  let dept_company = @core.Relation::new(
    name=Some("DeptCompany"),
    source="Dept",
    source_property="company",
    target="Company",
    target_property="depts",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let emp_dept = @core.Relation::new(
    name=Some("EmpDept"),
    source="Employee",
    source_property="dept",
    target="Dept",
    target_property="employees",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let emp_manager = @core.Relation::new(
    name=Some("EmpManager"),
    source="Employee",
    source_property="manager",
    target="Employee",
    target_property="reports",
    cardinality=@core.Cardinality::ManyToOne,
  )
  // 1:1 with attached properties -> JoinTable with exclusive unique indexes
  let emp_locker = @core.Relation::new(
    name=Some("EmpLocker"),
    source="Employee",
    source_property="locker",
    target="Locker",
    target_property="holder",
    cardinality=@core.Cardinality::OneToOne,
    properties=[@core.Property::string("pin", nullable=true)],
  )
  // n:n Employee <-> Team with attached property
  let emp_teams = @core.Relation::new(
    name=Some("EmpTeams"),
    source="Employee",
    source_property="teams",
    target="Team",
    target_property="members",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[@core.Property::string("role", nullable=true)],
  )
  // n:n Team <-> Skill with attached property
  let team_skills = @core.Relation::new(
    name=Some("TeamSkills"),
    source="Team",
    source_property="skills",
    target="Skill",
    target_property="teams",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[@core.Property::int("weight", nullable=true)],
  )
  // Symmetric self-relation Employee <-> Employee with attached property
  let emp_friends = @core.Relation::new(
    name=Some("EmpFriends"),
    source="Employee",
    source_property="friends",
    target="Employee",
    target_property="friends",
    cardinality=@core.Cardinality::ManyToMany,
    is_symmetric=true,
    properties=[@core.Property::int("since", nullable=true)],
  )

  @core.Schema::new(entities=[company, dept, employee, locker, team, skill], relations=[
    dept_company, emp_dept, emp_manager, emp_locker, emp_teams, team_skills, emp_friends,
  ])
}

///|
async fn seed_org_graph(
  storage : @storage.ERStorage,
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let events : Array[@storage.RecordMutationEvent] = []
  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Company",
    Map([
      ("id", @driver.SqlValue::Text("c1")),
      ("name", @driver.SqlValue::Text("Acme")),
      ("country", @driver.SqlValue::Text("US")),
    ]),
    events,
  )
  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Company",
    Map([
      ("id", @driver.SqlValue::Text("c2")),
      ("name", @driver.SqlValue::Text("BetaCorp")),
      ("country", @driver.SqlValue::Text("JP")),
    ]),
    events,
  )
  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Company",
    Map([
      ("id", @driver.SqlValue::Text("c3")),
      ("name", @driver.SqlValue::Text("NoCountryCo")),
      ("country", @driver.SqlValue::Null),
    ]),
    events,
  )

  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Dept",
    Map([
      ("id", @driver.SqlValue::Text("d1")),
      ("name", @driver.SqlValue::Text("Core")),
      ("region", @driver.SqlValue::Text("east")),
      ("budget", @driver.SqlValue::Int(100L)),
      ("company", @driver.SqlValue::Text("c1")),
    ]),
    events,
  )
  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Dept",
    Map([
      ("id", @driver.SqlValue::Text("d2")),
      ("name", @driver.SqlValue::Text("Lab")),
      ("region", @driver.SqlValue::Text("west")),
      ("budget", @driver.SqlValue::Int(50L)),
      ("company", @driver.SqlValue::Text("c2")),
    ]),
    events,
  )
  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Dept",
    Map([
      ("id", @driver.SqlValue::Text("d3")),
      ("name", @driver.SqlValue::Text("Ghost")),
      ("region", @driver.SqlValue::Null),
      ("budget", @driver.SqlValue::Null),
      ("company", @driver.SqlValue::Text("c3")),
    ]),
    events,
  )
  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Dept",
    Map([
      ("id", @driver.SqlValue::Text("d4")),
      ("name", @driver.SqlValue::Text("OrphanDept")),
      ("region", @driver.SqlValue::Text("north")),
      ("budget", @driver.SqlValue::Int(75L)),
    ]),
    events,
  )

  // e1: d1 -> c1(US), score 120, tier 1, no manager
  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Employee",
    Map([
      ("id", @driver.SqlValue::Text("e1")),
      ("name", @driver.SqlValue::Text("Alice")),
      ("tier", @driver.SqlValue::Int(1L)),
      ("score", @driver.SqlValue::Int(120L)),
      ("dept", @driver.SqlValue::Text("d1")),
    ]),
    events,
  )
  // e2: d2 -> c2(JP), manager e1, score 80, tier 1
  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Employee",
    Map([
      ("id", @driver.SqlValue::Text("e2")),
      ("name", @driver.SqlValue::Text("Bob")),
      ("tier", @driver.SqlValue::Int(1L)),
      ("score", @driver.SqlValue::Int(80L)),
      ("dept", @driver.SqlValue::Text("d2")),
      ("manager", @driver.SqlValue::Text("e1")),
    ]),
    events,
  )
  // e3: d3 -> c3(NULL country), manager e2, score NULL, tier 2
  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Employee",
    Map([
      ("id", @driver.SqlValue::Text("e3")),
      ("name", @driver.SqlValue::Text("Carol")),
      ("tier", @driver.SqlValue::Int(2L)),
      ("score", @driver.SqlValue::Null),
      ("dept", @driver.SqlValue::Text("d3")),
      ("manager", @driver.SqlValue::Text("e2")),
    ]),
    events,
  )
  // e4: d4 (no company), score 80, tier NULL
  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Employee",
    Map([
      ("id", @driver.SqlValue::Text("e4")),
      ("name", @driver.SqlValue::Text("Dave")),
      ("tier", @driver.SqlValue::Null),
      ("score", @driver.SqlValue::Int(80L)),
      ("dept", @driver.SqlValue::Text("d4")),
    ]),
    events,
  )
  // e5: no dept at all, score 200, tier 2
  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Employee",
    Map([
      ("id", @driver.SqlValue::Text("e5")),
      ("name", @driver.SqlValue::Text("Eve")),
      ("tier", @driver.SqlValue::Int(2L)),
      ("score", @driver.SqlValue::Int(200L)),
    ]),
    events,
  )

  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Locker",
    Map([
      ("id", @driver.SqlValue::Text("l1")),
      ("code", @driver.SqlValue::Text("L-101")),
    ]),
    events,
  )
  let _ = storage.create_relation(
    @kernel.Cap::mint(),
    driver,
    "EmpLocker",
    "e1",
    "l1",
    events,
    properties=Map([("pin", @driver.SqlValue::Text("9999"))]),
  )

  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Team",
    Map([
      ("id", @driver.SqlValue::Text("tm1")),
      ("kind", @driver.SqlValue::Text("infra")),
    ]),
    events,
  )
  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Team",
    Map([
      ("id", @driver.SqlValue::Text("tm2")),
      ("kind", @driver.SqlValue::Text("product")),
    ]),
    events,
  )
  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Team",
    Map([
      ("id", @driver.SqlValue::Text("tm3")),
      ("kind", @driver.SqlValue::Text("empty_team")),
    ]),
    events,
  )

  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Skill",
    Map([
      ("id", @driver.SqlValue::Text("sk1")),
      ("label", @driver.SqlValue::Text("moonbit")),
      ("core", @driver.SqlValue::Bool(true)),
    ]),
    events,
  )
  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Skill",
    Map([
      ("id", @driver.SqlValue::Text("sk2")),
      ("label", @driver.SqlValue::Text("postgres")),
      ("core", @driver.SqlValue::Bool(true)),
    ]),
    events,
  )
  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Skill",
    Map([
      ("id", @driver.SqlValue::Text("sk3")),
      ("label", @driver.SqlValue::Text("css")),
      ("core", @driver.SqlValue::Bool(false)),
    ]),
    events,
  )

  // e1 is in BOTH tm1 and tm2 (triggers fan-out if query isn't duplicate-free!)
  let _ = storage.create_relation(
    @kernel.Cap::mint(),
    driver,
    "EmpTeams",
    "e1",
    "tm1",
    events,
    properties=Map([("role", @driver.SqlValue::Text("lead"))]),
  )
  let _ = storage.create_relation(
    @kernel.Cap::mint(),
    driver,
    "EmpTeams",
    "e1",
    "tm2",
    events,
    properties=Map([("role", @driver.SqlValue::Text("member"))]),
  )
  let _ = storage.create_relation(
    @kernel.Cap::mint(),
    driver,
    "EmpTeams",
    "e2",
    "tm2",
    events,
    properties=Map([("role", @driver.SqlValue::Text("lead"))]),
  )
  let _ = storage.create_relation(
    @kernel.Cap::mint(),
    driver,
    "EmpTeams",
    "e3",
    "tm3",
    events,
    properties=Map([("role", @driver.SqlValue::Text("observer"))]),
  )

  // tm1 has sk1 (w=100) and sk2 (w=80); tm2 has sk2 (w=40) and sk3 (w=10); tm3 has no skills
  let _ = storage.create_relation(
    @kernel.Cap::mint(),
    driver,
    "TeamSkills",
    "tm1",
    "sk1",
    events,
    properties=Map([("weight", @driver.SqlValue::Int(100L))]),
  )
  let _ = storage.create_relation(
    @kernel.Cap::mint(),
    driver,
    "TeamSkills",
    "tm1",
    "sk2",
    events,
    properties=Map([("weight", @driver.SqlValue::Int(80L))]),
  )
  let _ = storage.create_relation(
    @kernel.Cap::mint(),
    driver,
    "TeamSkills",
    "tm2",
    "sk2",
    events,
    properties=Map([("weight", @driver.SqlValue::Int(40L))]),
  )
  let _ = storage.create_relation(
    @kernel.Cap::mint(),
    driver,
    "TeamSkills",
    "tm2",
    "sk3",
    events,
    properties=Map([("weight", @driver.SqlValue::Int(10L))]),
  )

  // Symmetric friends: (e1, e2, since=2020), (e2, e5, since=2024)
  let _ = storage.create_relation(
    @kernel.Cap::mint(),
    driver,
    "EmpFriends",
    "e1",
    "e2",
    events,
    properties=Map([("since", @driver.SqlValue::Int(2020L))]),
  )
  let _ = storage.create_relation(
    @kernel.Cap::mint(),
    driver,
    "EmpFriends",
    "e2",
    "e5",
    events,
    properties=Map([("since", @driver.SqlValue::Int(2024L))]),
  )
}

///|
async fn verify_q2_dotted_paths_and_nested_relation_match(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let schema = build_org_graph_schema()
  let storage = @storage.ERStorage::new(schema, driver.dialect())
  storage.setup(driver)
  seed_org_graph(storage, driver)

  // 1. Multi-hop x:1 dotted paths (1, 2, 3 hops + 1:1 JoinTable) & 3VL NULL on missing hops
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Employee",
        match_exp=@storage.MatchExp::Eq(
          "dept.company.country",
          @driver.SqlValue::Text("US"),
        ),
      ),
    ),
    ["e1"],
  )
  // NOT (dept.company.country = 'US'): only e2 (JP) is FALSE -> NOT FALSE = TRUE;
  // e3 (country=NULL), e4 (no company), e5 (no dept) are UNKNOWN -> excluded!
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Employee",
        match_exp=@storage.MatchExp::Not(
          @storage.MatchExp::Eq(
            "dept.company.country",
            @driver.SqlValue::Text("US"),
          ),
        ),
      ),
    ),
    ["e2"],
  )
  // IS NULL on 2-hop x:1 path includes missing intermediate hops AND NULL leaf
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Employee",
        match_exp=@storage.MatchExp::IsNull("dept.company.country"),
      ),
    ),
    ["e3", "e4", "e5"],
  )
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Employee",
        match_exp=@storage.MatchExp::IsNotNull("dept.company.country"),
      ),
    ),
    ["e1", "e2"],
  )
  // 3-hop x:1: manager -> dept -> company -> country
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Employee",
        match_exp=@storage.MatchExp::Eq(
          "manager.dept.company.country",
          @driver.SqlValue::Text("US"),
        ),
      ),
    ),
    ["e2"],
  )
  // 3-hop through 1:1 JoinTable (Locker -> holder -> dept -> company.country)
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Locker",
        match_exp=@storage.MatchExp::Eq(
          "holder.dept.company.country",
          @driver.SqlValue::Text("US"),
        ),
      ),
    ),
    ["l1"],
  )
  // Cross-relation FieldRef (score > dept.budget): e1 (120 > 100), e2 (80 > 50), e4 (80 > 75);
  // e3 (NULL/NULL) and e5 (no dept -> NULL) are UNKNOWN
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Employee",
        match_exp=@storage.MatchExp::FieldRef(
          "score",
          @storage.FieldRefOp::Gt,
          "dept.budget",
        ),
      ),
    ),
    ["e1", "e2", "e4"],
  )
  // Dotted-to-dotted FieldRef (dept.budget < manager.dept.budget): e2 (d2=50 < d1=100)
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Employee",
        match_exp=@storage.MatchExp::FieldRef(
          "dept.budget",
          @storage.FieldRefOp::Lt,
          "manager.dept.budget",
        ),
      ),
    ),
    ["e2"],
  )

  // 2. Existential NOT RelationMatch (2-valued!) vs dotted x:1 NOT Eq (3-valued!)
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Employee",
        match_exp=@storage.MatchExp::Not(
          @storage.MatchExp::RelationMatch(
            "dept.company",
            @storage.MatchExp::Eq("country", @driver.SqlValue::Text("US")),
          ),
        ),
      ),
    ),
    ["e2", "e3", "e4", "e5"],
  )

  // 3. Multi-hop x:n dotted path + nested RelationMatch + ZERO duplicate root IDs under fan-out
  // e1 has two teams (tm1, tm2) BOTH having core skills -> must still appear EXACTLY ONCE!
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Employee",
        match_exp=@storage.MatchExp::Eq(
          "teams.skills.core",
          @driver.SqlValue::Bool(true),
        ),
      ),
    ),
    ["e1", "e2"],
  )
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Employee",
        match_exp=@storage.MatchExp::Or(
          @storage.MatchExp::RelationMatch(
            "teams.skills",
            @storage.MatchExp::Eq("label", @driver.SqlValue::Text("postgres")),
          ),
          @storage.MatchExp::RelationMatch(
            "teams",
            @storage.MatchExp::RelationMatch(
              "skills",
              @storage.MatchExp::Eq("label", @driver.SqlValue::Text("moonbit")),
            ),
          ),
        ),
      ),
    ),
    ["e1", "e2"],
  )
  // NOT nested RelationMatch includes employees with empty teams (e3) and no teams (e4, e5)
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Employee",
        match_exp=@storage.MatchExp::Not(
          @storage.MatchExp::RelationMatch(
            "teams.skills",
            @storage.MatchExp::Eq("core", @driver.SqlValue::Bool(true)),
          ),
        ),
      ),
    ),
    ["e3", "e4", "e5"],
  )

  // 4. RelationLinkMatch (filter on relation attached properties + target properties)
  // Employees who are "lead" of a team that has a skill with weight >= 40 and core = true
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Employee",
        match_exp=@storage.MatchExp::RelationLinkMatch(
          "teams",
          @storage.MatchExp::Eq("role", @driver.SqlValue::Text("lead")),
          @storage.MatchExp::RelationLinkMatch(
            "skills",
            @storage.MatchExp::Gte("weight", @driver.SqlValue::Int(40L)),
            @storage.MatchExp::Eq("core", @driver.SqlValue::Bool(true)),
          ),
        ),
      ),
    ),
    ["e1", "e2"],
  )
  // Multi-hop dotted RelationLinkMatch ("teams.skills" with weight >= 80)
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Employee",
        match_exp=@storage.MatchExp::RelationLinkMatch(
          "teams.skills",
          @storage.MatchExp::Gte("weight", @driver.SqlValue::Int(80L)),
          @storage.MatchExp::Eq("core", @driver.SqlValue::Bool(true)),
        ),
      ),
    ),
    ["e1"],
  )
  // RelationLinkMatch on 1:1 JoinTable (EmpLocker pin)
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Employee",
        match_exp=@storage.MatchExp::RelationLinkMatch(
          "locker",
          @storage.MatchExp::Eq("pin", @driver.SqlValue::Text("9999")),
          @storage.MatchExp::Eq("code", @driver.SqlValue::Text("L-101")),
        ),
      ),
    ),
    ["e1"],
  )

  // 5. Symmetric self-relation bidirectional RelationMatch, Not(RelationMatch), and RelationLinkMatch
  // (e1, e2, since=2020) and (e2, e5, since=2024)
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Employee",
        match_exp=@storage.MatchExp::RelationMatch(
          "friends",
          @storage.MatchExp::Eq("name", @driver.SqlValue::Text("Bob")),
        ),
      ),
    ),
    ["e1", "e5"],
  )
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Employee",
        match_exp=@storage.MatchExp::RelationLinkMatch(
          "friends",
          @storage.MatchExp::Gte("since", @driver.SqlValue::Int(2024L)),
          @storage.MatchExp::All,
        ),
      ),
    ),
    ["e2", "e5"],
  )
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Employee",
        match_exp=@storage.MatchExp::Not(
          @storage.MatchExp::RelationMatch("friends", @storage.MatchExp::All),
        ),
      ),
    ),
    ["e3", "e4"],
  )

  // 6. Compile-time fail-fast checks
  let mut saw_unknown_seg = false
  try {
    let _ = storage.find(
      driver,
      "Employee",
      match_exp=@storage.MatchExp::Eq(
        "no_such_rel.name",
        @driver.SqlValue::Text("x"),
      ),
    )
  } catch {
    @storage.StorageError::UnknownRelation(owner~, relation~) =>
      saw_unknown_seg = owner == "Employee" && relation == "no_such_rel"
    _ => ()
  }
  assert_true(saw_unknown_seg)

  let mut saw_unknown_leaf = false
  try {
    let _ = storage.find(
      driver,
      "Employee",
      match_exp=@storage.MatchExp::Eq(
        "dept.no_such_prop",
        @driver.SqlValue::Text("x"),
      ),
    )
  } catch {
    @storage.StorageError::UnknownProperty(entity~, property~) =>
      saw_unknown_leaf = entity == "Dept" && property == "no_such_prop"
    _ => ()
  }
  assert_true(saw_unknown_leaf)

  let mut saw_empty_seg = false
  try {
    let _ = storage.find(
      driver,
      "Employee",
      match_exp=@storage.MatchExp::Eq("dept..name", @driver.SqlValue::Text("x")),
    )
  } catch {
    @storage.StorageError::InvalidQuery(_) => saw_empty_seg = true
    _ => ()
  }
  assert_true(saw_empty_seg)

  let mut saw_to_many_fieldref = false
  try {
    let _ = storage.find(
      driver,
      "Employee",
      match_exp=@storage.MatchExp::FieldRef(
        "score",
        @storage.FieldRefOp::Gt,
        "teams.kind",
      ),
    )
  } catch {
    @storage.StorageError::InvalidQuery(_) => saw_to_many_fieldref = true
    _ => ()
  }
  assert_true(saw_to_many_fieldref)

  // InlineForeignKey RelationLinkMatch with All succeeds, with property fails fast
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Employee",
        match_exp=@storage.MatchExp::RelationLinkMatch(
          "dept",
          @storage.MatchExp::All,
          @storage.MatchExp::Eq("region", @driver.SqlValue::Text("east")),
        ),
      ),
    ),
    ["e1"],
  )
  let mut saw_inline_link_prop = false
  try {
    let _ = storage.find(
      driver,
      "Employee",
      match_exp=@storage.MatchExp::RelationLinkMatch(
        "dept",
        @storage.MatchExp::Eq("weight", @driver.SqlValue::Int(1L)),
        @storage.MatchExp::All,
      ),
    )
  } catch {
    @storage.StorageError::UnknownProperty(entity~, property~) =>
      saw_inline_link_prop = entity == "EmpDept" && property == "weight"
    _ => ()
  }
  assert_true(saw_inline_link_prop)
}

///|
async test "SQLite multi-hop dotted paths, nested RelationMatch/RelationLinkMatch, symmetric exist, and fail-fast" {
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  verify_q2_dotted_paths_and_nested_relation_match(driver)
  driver.close()
}

///|
async test "PostgreSQL multi-hop dotted paths, nested RelationMatch/RelationLinkMatch, symmetric exist, and fail-fast" {
  @driver.with_isolated_pg_db("q03_c1_q2", async fn(pg) {
    let driver : &@driver.DatabaseDriver = pg
    verify_q2_dotted_paths_and_nested_relation_match(driver)
  })
}

///|
async fn verify_q3_arena_attribute_query_and_modifier(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let schema = build_org_graph_schema()
  let storage = @storage.ERStorage::new(schema, driver.dialect())
  storage.setup(driver)
  seed_org_graph(storage, driver)

  // 1. Multi-column OrderBy with explicit cross-dialect NULLS ordering & deterministic id ASC tie-breaker
  // Default: Asc -> NULLS LAST, Desc -> NULLS FIRST
  // tiers: e1(1,120), e2(1,80), e3(2,NULL), e4(NULL,80), e5(2,200)
  // OrderBy [tier ASC (NULLS LAST), score DESC (NULLS FIRST)]:
  // tier=1: e1(120), e2(80); tier=2: e3(NULL first!), e5(200); tier=NULL: e4(80)
  let ord_default = storage.find(
    driver,
    "Employee",
    modifier=Some(
      @storage.Modifier::new(order_by=[
        @storage.OrderBy::asc("tier"),
        @storage.OrderBy::desc("score"),
      ]),
    ),
  )
  assert_eq(rec_ids(ord_default), ["e1", "e2", "e3", "e5", "e4"])

  // Explicit NULLS FIRST on Asc and NULLS LAST on Desc
  let ord_explicit = storage.find(
    driver,
    "Employee",
    modifier=Some(
      @storage.Modifier::new(order_by=[
        @storage.OrderBy::asc(
          "tier",
          nulls=Some(@storage.NullsOrder::NullsFirst),
        ),
        @storage.OrderBy::desc(
          "score",
          nulls=Some(@storage.NullsOrder::NullsLast),
        ),
      ]),
    ),
  )
  assert_eq(rec_ids(ord_explicit), ["e4", "e1", "e2", "e5", "e3"])

  // Deterministic tie-breaker id ASC when score ties (e2=80, e4=80)
  let ord_tie = storage.find(
    driver,
    "Employee",
    modifier=Some(
      @storage.Modifier::new(order_by=[
        @storage.OrderBy::asc(
          "score",
          nulls=Some(@storage.NullsOrder::NullsLast),
        ),
      ]),
    ),
  )
  assert_eq(rec_ids(ord_tie), ["e2", "e4", "e1", "e5", "e3"])

  // Dotted x:1 OrderBy (dept.budget DESC NULLS LAST): d1=100(e1), d4=75(e4), d2=50(e2), NULLs: e3, e5
  let ord_dotted = storage.find(
    driver,
    "Employee",
    modifier=Some(
      @storage.Modifier::new(order_by=[
        @storage.OrderBy::desc(
          "dept.budget",
          nulls=Some(@storage.NullsOrder::NullsLast),
        ),
      ]),
    ),
  )
  assert_eq(rec_ids(ord_dotted), ["e1", "e4", "e2", "e3", "e5"])

  // Offset WITHOUT limit (tests SQLite `LIMIT -1 OFFSET n` vs PG `OFFSET n`)
  let offset_only = storage.find(
    driver,
    "Employee",
    modifier=Some(
      @storage.Modifier::new(
        order_by=[@storage.OrderBy::asc("tier")],
        offset=Some(2),
      ),
    ),
  )
  assert_eq(rec_ids(offset_only), ["e3", "e5", "e4"])

  // Limit = 0 and offset > count
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Employee",
        modifier=Some(@storage.Modifier::new(limit=Some(0))),
      ),
    ),
    [],
  )
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Employee",
        modifier=Some(@storage.Modifier::new(offset=Some(99))),
      ),
    ),
    [],
  )

  // 2. 3-hop Arena AttributeQuery hydration + per-parent nested Modifier + paginated root hydration
  // Employee -> dept -> company (2-hop x:1)
  // Employee -> teams (ordered by kind DESC, limit=1) -> skills (ordered by label ASC, limit=1) (2-hop x:n -> x:n)
  // Employee -> friends (symmetric, ordered by score DESC NULLS LAST, limit=1) -> dept -> company (3-hop!)
  let rq_dept = @storage.RelationQuery::new("dept", fields=["id", "name"])
  let _ = rq_dept.add_child(
    @storage.NestedRelationQueryNode::new("company", fields=[
      "id", "name", "country",
    ]),
  )

  let rq_teams = @storage.RelationQuery::new(
    "teams",
    fields=["id", "kind"],
    modifier=Some(
      @storage.Modifier::new(
        order_by=[@storage.OrderBy::desc("kind")],
        limit=Some(2),
      ),
    ),
  )
  let _ = rq_teams.add_child(
    @storage.NestedRelationQueryNode::new(
      "skills",
      fields=["id", "label"],
      modifier=Some(
        @storage.Modifier::new(
          order_by=[@storage.OrderBy::asc("label")],
          limit=Some(1),
        ),
      ),
    ),
  )

  let rq_friends = @storage.RelationQuery::new(
    "friends",
    fields=["id", "name", "score"],
    modifier=Some(
      @storage.Modifier::new(
        order_by=[
          @storage.OrderBy::desc(
            "score",
            nulls=Some(@storage.NullsOrder::NullsLast),
          ),
        ],
        limit=Some(1),
      ),
    ),
  )
  let f_dept_idx = rq_friends.add_child(
    @storage.NestedRelationQueryNode::new("dept", fields=["id", "name"]),
  )
  let _ = rq_friends.add_nested_child(
    f_dept_idx,
    @storage.NestedRelationQueryNode::new("company", fields=["id", "name"]),
  )

  let tree_query = @storage.AttributeQuery::Tree(fields=["id", "name"], relations=[
    rq_dept, rq_teams, rq_friends,
  ])

  // Page 1: limit=2, offset=0 -> [e1, e2]
  let page1 = storage.find(
    driver,
    "Employee",
    query=tree_query,
    modifier=Some(@storage.Modifier::new(limit=Some(2), offset=Some(0))),
  )
  assert_eq(rec_ids(page1), ["e1", "e2"])

  // Verify e1 hydration
  let e1 = page1[0]
  let e1_dept = e1.get_related_one("dept").unwrap()
  assert_eq(e1_dept.id(), Some("d1"))
  let e1_company = e1_dept.get_nested_one("company").unwrap()
  assert_eq(e1_company.get("name"), Some(@driver.SqlValue::Text("Acme")))
  // e1 teams sorted by kind DESC: tm2("product"), tm1("infra")
  let e1_teams = e1.get_related_many("teams").unwrap()
  assert_eq(e1_teams.map(fn(t) { t.id().unwrap() }), ["tm2", "tm1"])
  // tm2 skills sorted by label ASC, limit=1 -> ["sk3"("css")]
  let tm2_skills = e1_teams[0].get_nested_many("skills").unwrap()
  assert_eq(tm2_skills.map(fn(s) { s.id().unwrap() }), ["sk3"])
  // tm1 skills sorted by label ASC, limit=1 -> ["sk1"("moonbit")]
  let tm1_skills = e1_teams[1].get_nested_many("skills").unwrap()
  assert_eq(tm1_skills.map(fn(s) { s.id().unwrap() }), ["sk1"])
  // e1 friends: e2 (score 80) -> dept d2 -> company c2("BetaCorp")
  let e1_friends = e1.get_related_many("friends").unwrap()
  assert_eq(e1_friends.map(fn(f) { f.id().unwrap() }), ["e2"])
  let f_dept = e1_friends[0].get_nested_one("dept").unwrap()
  assert_eq(f_dept.id(), Some("d2"))
  let f_company = e1_friends[0].get_child_one(f_dept, "company").unwrap()
  assert_eq(f_company.get("name"), Some(@driver.SqlValue::Text("BetaCorp")))

  // Verify e2 hydration: e2 friends are e1(120) and e5(200) -> score DESC limit 1 selects ONLY e5(200)!
  let e2 = page1[1]
  let e2_friends = e2.get_related_many("friends").unwrap()
  assert_eq(e2_friends.map(fn(f) { f.id().unwrap() }), ["e5"])
  // e5 has no dept -> nested_one("dept") is None
  assert_eq(e2_friends[0].get_nested_one("dept"), None)

  // Page 2: limit=2, offset=2 -> [e3, e4] (verify paginated hydration matches page 2 accurately)
  let page2 = storage.find(
    driver,
    "Employee",
    query=tree_query,
    modifier=Some(@storage.Modifier::new(limit=Some(2), offset=Some(2))),
  )
  assert_eq(rec_ids(page2), ["e3", "e4"])
  let e3 = page2[0]
  let e3_teams = e3.get_related_many("teams").unwrap()
  assert_eq(e3_teams.map(fn(t) { t.id().unwrap() }), ["tm3"])
  // tm3 has 0 skills -> empty array
  assert_eq(e3_teams[0].get_nested_many("skills"), Some([]))
  let e4 = page2[1]
  let e4_dept = e4.get_related_one("dept").unwrap()
  assert_eq(e4_dept.id(), Some("d4"))
  // d4 has no company
  assert_eq(e4_dept.get_nested_one("company"), None)
  assert_eq(e4.get_related_many("friends"), Some([]))

  // Page 3: limit=2, offset=4 -> [e5]
  let page3 = storage.find(
    driver,
    "Employee",
    query=tree_query,
    modifier=Some(@storage.Modifier::new(limit=Some(2), offset=Some(4))),
  )
  assert_eq(rec_ids(page3), ["e5"])
  assert_eq(page3[0].get_related_one("dept"), None)
  let e5_friends = page3[0].get_related_many("friends").unwrap()
  assert_eq(e5_friends.map(fn(f) { f.id().unwrap() }), ["e2"])

  // Per-parent offset on to-many InlineFK (Company -> depts) and to-one InlineFK (offset=1 -> None)
  let top_emp = storage
    .find_one(
      driver,
      "Employee",
      @storage.MatchExp::All,
      modifier=Some(
        @storage.Modifier::new(order_by=[
          @storage.OrderBy::desc(
            "score",
            nulls=Some(@storage.NullsOrder::NullsLast),
          ),
        ]),
      ),
    )
    .unwrap()
  assert_eq(top_emp.id(), Some("e5"))

  let e1_skip_dept = storage
    .find_one(
      driver,
      "Employee",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("e1")),
      query=@storage.AttributeQuery::Tree(fields=["id"], relations=[
        @storage.RelationQuery::new(
          "dept",
          fields=["id"],
          modifier=Some(@storage.Modifier::new(offset=Some(1))),
        ),
      ]),
    )
    .unwrap()
  assert_eq(e1_skip_dept.get_related_one("dept"), None)

  // Shared target Arena isolation: add e6 in same dept d1 as e1 and verify independent 2-hop hydration
  let extra_events : Array[@storage.RecordMutationEvent] = []
  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Employee",
    Map([
      ("id", @driver.SqlValue::Text("e6")),
      ("name", @driver.SqlValue::Text("Frank")),
      ("dept", @driver.SqlValue::Text("d1")),
    ]),
    extra_events,
  )
  let d1_emps = storage.find(
    driver,
    "Employee",
    match_exp=@storage.MatchExp::Eq("dept", @driver.SqlValue::Text("d1")),
    query=@storage.AttributeQuery::Tree(fields=["id"], relations=[rq_dept]),
  )
  assert_eq(rec_ids(d1_emps), ["e1", "e6"])
  assert_eq(
    d1_emps[0]
    .get_related_one("dept")
    .unwrap()
    .get_nested_one("company")
    .unwrap()
    .id(),
    Some("c1"),
  )
  assert_eq(
    d1_emps[1]
    .get_related_one("dept")
    .unwrap()
    .get_nested_one("company")
    .unwrap()
    .id(),
    Some("c1"),
  )
  // 1:n InlineFK hydration with per-parent offset=1 & limit=1 (Dept d1 has employees e1, e6)
  let d1_hydrated = storage
    .find_one(
      driver,
      "Dept",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("d1")),
      query=@storage.AttributeQuery::Tree(fields=["id"], relations=[
        @storage.RelationQuery::new(
          "employees",
          fields=["id", "name"],
          modifier=Some(
            @storage.Modifier::new(
              order_by=[@storage.OrderBy::asc("id")],
              offset=Some(1),
              limit=Some(1),
            ),
          ),
        ),
      ]),
    )
    .unwrap()
  assert_eq(
    d1_hydrated
    .get_related_many("employees")
    .unwrap()
    .map(fn(e) { e.id().unwrap() }),
    ["e6"],
  )

  // 3. Up-front fail-fast validation even on 0 matching root rows
  let mut saw_neg_offset = false
  try {
    let _ = storage.find(
      driver,
      "Employee",
      match_exp=@storage.MatchExp::Eq("id", @driver.SqlValue::Text("none")),
      modifier=Some(@storage.Modifier::new(offset=Some(-1))),
    )
  } catch {
    @storage.StorageError::InvalidQuery(_) => saw_neg_offset = true
    _ => ()
  }
  assert_true(saw_neg_offset)

  let mut saw_bad_child_idx = false
  try {
    let bad_rq = @storage.RelationQuery::new("dept", child_indices=[99])
    let _ = storage.find(
      driver,
      "Employee",
      match_exp=@storage.MatchExp::Eq("id", @driver.SqlValue::Text("none")),
      query=@storage.AttributeQuery::Tree(fields=["id"], relations=[bad_rq]),
    )
  } catch {
    @storage.StorageError::InvalidQuery(_) => saw_bad_child_idx = true
    _ => ()
  }
  assert_true(saw_bad_child_idx)

  let mut saw_cycle_subnodes = false
  try {
    let cyc_node = @storage.NestedRelationQueryNode::new(
      "manager",
      fields=["id"],
      child_indices=[0],
    )
    let cyc_rq = @storage.RelationQuery::new(
      "manager",
      fields=["id"],
      sub_nodes=[cyc_node],
      child_indices=[0],
    )
    let _ = storage.find(
      driver,
      "Employee",
      match_exp=@storage.MatchExp::Eq("id", @driver.SqlValue::Text("none")),
      query=@storage.AttributeQuery::Tree(fields=["id"], relations=[cyc_rq]),
    )
  } catch {
    @storage.StorageError::InvalidQuery(_) => saw_cycle_subnodes = true
    _ => ()
  }
  assert_true(saw_cycle_subnodes)
}

///|
async test "SQLite multi-level Arena AttributeQuery tree hydration and cross-dialect Modifier pagination" {
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  verify_q3_arena_attribute_query_and_modifier(driver)
  driver.close()
}

///|
async test "PostgreSQL multi-level Arena AttributeQuery tree hydration and cross-dialect Modifier pagination" {
  @driver.with_isolated_pg_db("q03_c1_q3", async fn(pg) {
    let driver : &@driver.DatabaseDriver = pg
    verify_q3_arena_attribute_query_and_modifier(driver)
  })
}

///|
fn parse_money_cents(raw : String) -> Int64 raise @storage.StorageError {
  let trimmed = raw.trim().to_owned()
  let parts : Array[String] = []
  for seg in trimmed.split(".") {
    parts.push(seg.to_owned())
  }
  if parts.length() != 2 || parts[0].length() == 0 || parts[1].length() != 2 {
    raise @storage.StorageError::InvalidRecord(
      "invalid money_cents literal '" + raw + "' (expected '<dollars>.<cc>')",
    )
  }
  let parse_digits = fn(s : String) -> Int64 raise @storage.StorageError {
    let mut acc = 0L
    for ch in s {
      if ch < '0' || ch > '9' {
        raise @storage.StorageError::InvalidRecord(
          "invalid digit in money_cents '" + raw + "'",
        )
      }
      acc = acc * 10L + (ch.to_int() - '0'.to_int()).to_int64()
    }
    acc
  }
  let dollars = parse_digits(parts[0])
  let cents = parse_digits(parts[1])
  dollars * 100L + cents
}

///|
fn format_money_cents(cents : Int64) -> String {
  let dollars = cents / 100L
  let rem = cents % 100L
  let rem_str = if rem < 10L { "0" + rem.to_string() } else { rem.to_string() }
  dollars.to_string() + "." + rem_str
}

///|
fn build_money_registry() -> @storage.PropertyTypeRegistry raise @storage.StorageError {
  let to_db = fn(
    v : @driver.SqlValue,
    _d : @driver.Dialect,
  ) -> @driver.SqlValue raise @storage.StorageError {
    match v {
      @driver.SqlValue::Text(s) => @driver.SqlValue::Int(parse_money_cents(s))
      _ =>
        raise @storage.StorageError::InvalidRecord(
          "money_cents requires Text value",
        )
    }
  }
  let from_db = fn(
    v : @driver.SqlValue,
    _d : @driver.Dialect,
  ) -> @driver.SqlValue raise @storage.StorageError {
    match v {
      @driver.SqlValue::Int(c) => @driver.SqlValue::Text(format_money_cents(c))
      _ =>
        raise @storage.StorageError::InvalidRecord(
          "money_cents DB column expected Int",
        )
    }
  }
  let eq_op = fn(
    ctx : @storage.PropertyTypeMatchContext,
  ) -> @storage.CompiledCustomMatch raise @storage.StorageError {
    let encoded = to_db(ctx.value, ctx.dialect)
    @storage.CompiledCustomMatch::new(
      ctx.column_sql + " = " + ctx.placeholder(0),
      params=[encoded],
    )
  }
  let gt_op = fn(
    ctx : @storage.PropertyTypeMatchContext,
  ) -> @storage.CompiledCustomMatch raise @storage.StorageError {
    let encoded = to_db(ctx.value, ctx.dialect)
    @storage.CompiledCustomMatch::new(
      ctx.column_sql + " > " + ctx.placeholder(0),
      params=[encoded],
    )
  }
  // Custom multi-parameter match op: value = "<target_money>:<tolerance_cents>"
  let within_op = fn(
    ctx : @storage.PropertyTypeMatchContext,
  ) -> @storage.CompiledCustomMatch raise @storage.StorageError {
    match ctx.value {
      @driver.SqlValue::Text(spec) => {
        let parts : Array[String] = []
        for seg in spec.split(":") {
          parts.push(seg.to_owned())
        }
        if parts.length() != 2 {
          raise @storage.StorageError::InvalidQuery(
            "within_cents expects '<money>:<tol_cents>'",
          )
        }
        let target = parse_money_cents(parts[0])
        let mut tol = 0L
        for ch in parts[1] {
          if ch < '0' || ch > '9' {
            raise @storage.StorageError::InvalidQuery("invalid tolerance")
          }
          tol = tol * 10L + (ch.to_int() - '0'.to_int()).to_int64()
        }
        let lo = target - tol
        let hi = target + tol
        @storage.CompiledCustomMatch::new(
          ctx.column_sql +
          " >= " +
          ctx.placeholder(0) +
          " AND " +
          ctx.column_sql +
          " <= " +
          ctx.placeholder(1),
          params=[@driver.SqlValue::Int(lo), @driver.SqlValue::Int(hi)],
        )
      }
      _ =>
        raise @storage.StorageError::InvalidQuery(
          "within_cents requires Text value",
        )
    }
  }
  let money_codec = @storage.PropertyTypeCodec::new(
    "money_cents",
    to_db=Some(to_db),
    from_db=Some(from_db),
    match_ops=Map([("=", eq_op), (">", gt_op), ("within_cents", within_op)]),
  )
  let opaque_codec = @storage.PropertyTypeCodec::new("opaque_token")
  @storage.PropertyTypeRegistry::empty()
  .register(money_codec)
  .register(opaque_codec)
}

///|
fn build_custom_property_schema() -> @core.Schema raise @core.SchemaError {
  let money_desc = @core.CustomPropertyTypeDesc::new(
    "money_cents",
    sqlite_type="INTEGER",
    postgres_type="BIGINT",
  )
  let opaque_desc = @core.CustomPropertyTypeDesc::new(
    "opaque_token",
    sqlite_type="TEXT",
    postgres_type="TEXT",
  )
  let product = @core.Entity::new("Product", properties=[
    @core.Property::string("name"),
    @core.Property::custom(
      "price",
      money_desc,
      nullable=true,
      default_value=Some(@core.DefaultValueSpec::Literal(Json::string("5.00"))),
    ),
    @core.Property::custom("token", opaque_desc, nullable=true),
  ])
  let order = @core.Entity::new("Order", properties=[
    @core.Property::string("ref_no"),
  ])
  let order_primary = @core.Relation::new(
    name=Some("OrderPrimary"),
    source="Order",
    source_property="primary_product",
    target="Product",
    target_property="primary_orders",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let order_items = @core.Relation::new(
    name=Some("OrderItems"),
    source="Order",
    source_property="items",
    target="Product",
    target_property="orders",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[@core.Property::custom("unit_price", money_desc, nullable=true)],
  )
  @core.Schema::new(entities=[product, order], relations=[
    order_primary, order_items,
  ])
}

///|
async fn verify_p1_custom_property_type_registry(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  // 1. Half-wired, reserved-name, empty-name, and duplicate registration rejections
  let dummy_fn = fn(
    v : @driver.SqlValue,
    _d : @driver.Dialect,
  ) -> @driver.SqlValue raise @storage.StorageError {
    match v {
      @driver.SqlValue::Null =>
        raise @storage.StorageError::InvalidRecord("unexpected null")
      _ => v
    }
  }
  let mut saw_to_only = false
  try {
    let _ = @storage.PropertyTypeCodec::new("half_to", to_db=Some(dummy_fn))
  } catch {
    @storage.StorageError::InvalidRecord(_) => saw_to_only = true
    _ => ()
  }
  assert_true(saw_to_only)

  let mut saw_from_only = false
  try {
    let _ = @storage.PropertyTypeCodec::new("half_from", from_db=Some(dummy_fn))
  } catch {
    @storage.StorageError::InvalidRecord(_) => saw_from_only = true
    _ => ()
  }
  assert_true(saw_from_only)

  let mut saw_reserved = false
  try {
    let _ = @storage.PropertyTypeCodec::new("string")
  } catch {
    @storage.StorageError::InvalidRecord(_) => saw_reserved = true
    _ => ()
  }
  assert_true(saw_reserved)

  let mut saw_dup = false
  try {
    let c = @storage.PropertyTypeCodec::new("dup_type")
    let _ = @storage.PropertyTypeRegistry::empty().register(c).register(c)
  } catch {
    @storage.StorageError::InvalidRecord(_) => saw_dup = true
    _ => ()
  }
  assert_true(saw_dup)

  // 2. Per-instance registry injection & isolation (zero global state)
  let schema = build_custom_property_schema()
  let registry = build_money_registry()
  let storage = @storage.ERStorage::new(
    schema,
    driver.dialect(),
    property_types=Some(registry),
  )
  let storage_unregistered = @storage.ERStorage::new(schema, driver.dialect())
  storage.setup(driver)

  let events : Array[@storage.RecordMutationEvent] = []
  let p1 = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Product",
    Map([
      ("id", @driver.SqlValue::Text("p1")),
      ("name", @driver.SqlValue::Text("Widget")),
      ("price", @driver.SqlValue::Text("12.34")),
      ("token", @driver.SqlValue::Text("tok_raw_1")),
    ]),
    events,
  )
  // Default value "5.00" encoded on write and decoded in return + event
  let p2 = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Product",
    Map([
      ("id", @driver.SqlValue::Text("p2")),
      ("name", @driver.SqlValue::Text("Gadget")),
    ]),
    events,
  )
  // Explicit NULL custom property
  let p3 = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Product",
    Map([
      ("id", @driver.SqlValue::Text("p3")),
      ("name", @driver.SqlValue::Text("Freebie")),
      ("price", @driver.SqlValue::Null),
    ]),
    events,
  )
  assert_eq(p1.get("price"), Some(@driver.SqlValue::Text("12.34")))
  assert_eq(p1.get("token"), Some(@driver.SqlValue::Text("tok_raw_1")))
  assert_eq(p2.get("price"), Some(@driver.SqlValue::Text("5.00")))
  assert_eq(p3.get("price"), Some(@driver.SqlValue::Null))
  assert_eq(
    events[0].record.unwrap().get("price"),
    Some(@driver.SqlValue::Text("12.34")),
  )
  assert_eq(
    events[1].record.unwrap().get("price"),
    Some(@driver.SqlValue::Text("5.00")),
  )

  // Verify physical DB column actually stores INTEGER/BIGINT cents (1234, 500, NULL)!
  let raw_rows = driver.query(
    "SELECT \"id\", \"price\" FROM \"Product\" ORDER BY \"id\" ASC",
    [],
  )
  assert_eq(raw_rows.length(), 3)
  assert_eq(raw_rows[0].get("price"), Some(@driver.SqlValue::Int(1234L)))
  assert_eq(raw_rows[1].get("price"), Some(@driver.SqlValue::Int(500L)))
  assert_eq(raw_rows[2].get("price"), Some(@driver.SqlValue::Null))

  // Per-instance isolation check: storage_unregistered sees raw DB Int(1234) and rejects Eq("price", ...)
  let raw_view = storage_unregistered
    .find_one(
      driver,
      "Product",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("p1")),
    )
    .unwrap()
  assert_eq(raw_view.get("price"), Some(@driver.SqlValue::Int(1234L)))
  let mut saw_unreg_instance_reject = false
  try {
    let _ = storage_unregistered.find(
      driver,
      "Product",
      match_exp=@storage.MatchExp::Eq("price", @driver.SqlValue::Text("12.34")),
    )
  } catch {
    @storage.StorageError::InvalidQuery(_) => saw_unreg_instance_reject = true
    _ => ()
  }
  assert_true(saw_unreg_instance_reject)

  // 3. Registered match operators (=, >, CustomOp within_cents) + IsNull / IsNotNull
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Product",
        match_exp=@storage.MatchExp::Eq(
          "price",
          @driver.SqlValue::Text("12.34"),
        ),
      ),
    ),
    ["p1"],
  )
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Product",
        match_exp=@storage.MatchExp::Gt(
          "price",
          @driver.SqlValue::Text("10.00"),
        ),
      ),
    ),
    ["p1"],
  )
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Product",
        match_exp=@storage.MatchExp::CustomOp(
          "price",
          "within_cents",
          @driver.SqlValue::Text("12.30:10"),
        ),
      ),
    ),
    ["p1"],
  )
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Product",
        match_exp=@storage.MatchExp::IsNull("price"),
      ),
    ),
    ["p3"],
  )
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Product",
        match_exp=@storage.MatchExp::IsNotNull("price"),
      ),
    ),
    ["p1", "p2"],
  )

  // 4. Unregistered match operators fail fast at compile time (including on opaque_token and built-in CustomOp)
  let bad_queries : Array[@storage.MatchExp] = [
    @storage.MatchExp::Lt("price", @driver.SqlValue::Text("10.00")),
    @storage.MatchExp::Like("price", "%12%"),
    @storage.MatchExp::In("price", [@driver.SqlValue::Text("12.34")]),
    @storage.MatchExp::Between(
      "price",
      @driver.SqlValue::Text("1.00"),
      @driver.SqlValue::Text("20.00"),
    ),
    @storage.MatchExp::FieldRef("price", @storage.FieldRefOp::Eq, "price"),
    @storage.MatchExp::CustomOp(
      "price",
      "no_such_op",
      @driver.SqlValue::Text("12.34"),
    ),
    @storage.MatchExp::Eq("token", @driver.SqlValue::Text("tok_raw_1")),
    @storage.MatchExp::CustomOp(
      "name",
      "within_cents",
      @driver.SqlValue::Text("12.30:10"),
    ),
  ]
  for q in bad_queries {
    let mut rejected = false
    try {
      let _ = storage.find(driver, "Product", match_exp=q)
    } catch {
      @storage.StorageError::InvalidQuery(_) => rejected = true
      _ => ()
    }
    assert_true(rejected)
  }

  // 5. Hydration, dotted x:1 custom match, relation attached custom property, update & events roundtrip
  let _ = storage.create(
    @kernel.Cap::mint(),
    driver,
    "Order",
    Map([
      ("id", @driver.SqlValue::Text("o1")),
      ("ref_no", @driver.SqlValue::Text("ORD-1")),
      ("primary_product", @driver.SqlValue::Text("p1")),
    ]),
    events,
  )
  let link = storage.create_relation(
    @kernel.Cap::mint(),
    driver,
    "OrderItems",
    "o1",
    "p1",
    events,
    properties=Map([("unit_price", @driver.SqlValue::Text("15.50"))]),
  )
  assert_eq(link.get("unit_price"), Some(@driver.SqlValue::Text("15.50")))

  // Dotted x:1 match on custom column + RelationLinkMatch on custom relation property
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Order",
        match_exp=@storage.MatchExp::Gt(
          "primary_product.price",
          @driver.SqlValue::Text("10.00"),
        ),
      ),
    ),
    ["o1"],
  )
  assert_eq(
    rec_ids(
      storage.find(
        driver,
        "Order",
        match_exp=@storage.MatchExp::RelationLinkMatch(
          "items",
          @storage.MatchExp::Gt("unit_price", @driver.SqlValue::Text("15.00")),
          @storage.MatchExp::Eq("price", @driver.SqlValue::Text("12.34")),
        ),
      ),
    ),
    ["o1"],
  )

  // Hydrated AttributeQuery decodes custom property in RelatedRecord
  let hydrated_orders = storage.find(
    driver,
    "Order",
    query=@storage.AttributeQuery::Tree(fields=["id", "ref_no"], relations=[
      @storage.RelationQuery::new("primary_product", fields=[
        "id", "name", "price",
      ]),
    ]),
  )
  assert_eq(
    hydrated_orders[0].get_related_one("primary_product").unwrap().get("price"),
    Some(@driver.SqlValue::Text("12.34")),
  )

  // Relation update + no-op canonical update on Product
  let upd_rel_events : Array[@storage.RecordMutationEvent] = []
  let upd_links = storage.update_relation(
    @kernel.Cap::mint(),
    driver,
    "OrderItems",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text(link.id().unwrap())),
    Map([("unit_price", @driver.SqlValue::Text("19.99"))]),
    upd_rel_events,
  )
  assert_eq(
    upd_links[0].get("unit_price"),
    Some(@driver.SqlValue::Text("19.99")),
  )
  assert_eq(
    upd_rel_events[0].old_record.unwrap().get("unit_price"),
    Some(@driver.SqlValue::Text("15.50")),
  )
  assert_eq(
    upd_rel_events[0].record.unwrap().get("unit_price"),
    Some(@driver.SqlValue::Text("19.99")),
  )
  assert_eq(upd_rel_events[0].changed_keys, ["unit_price"])

  // No-op canonical update (" 12.34 " encodes to 1234 -> decodes to "12.34" == old) produces empty changed_keys
  let noop_events : Array[@storage.RecordMutationEvent] = []
  let _ = storage.update(
    @kernel.Cap::mint(),
    driver,
    "Product",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("p1")),
    Map([("price", @driver.SqlValue::Text(" 12.34 "))]),
    noop_events,
  )
  assert_eq(noop_events[0].changed_keys, [])

  // Real update + delete event logical snapshot roundtrip
  let upd_events : Array[@storage.RecordMutationEvent] = []
  let upd_p1 = storage.update(
    @kernel.Cap::mint(),
    driver,
    "Product",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("p1")),
    Map([("price", @driver.SqlValue::Text("25.00"))]),
    upd_events,
  )
  assert_eq(upd_p1[0].get("price"), Some(@driver.SqlValue::Text("25.00")))
  assert_eq(
    upd_events[0].old_record.unwrap().get("price"),
    Some(@driver.SqlValue::Text("12.34")),
  )
  assert_eq(
    upd_events[0].record.unwrap().get("price"),
    Some(@driver.SqlValue::Text("25.00")),
  )
  assert_eq(upd_events[0].changed_keys, ["price"])

  let del_events : Array[@storage.RecordMutationEvent] = []
  let del_p1 = storage.delete(
    @kernel.Cap::mint(),
    driver,
    "Product",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text("p1")),
    del_events,
  )
  assert_eq(del_p1[0].get("price"), Some(@driver.SqlValue::Text("25.00")))
  let p1_del_ev = del_events[del_events.length() - 1]
  assert_eq(p1_del_ev.record_name, "Product")
  assert_eq(
    p1_del_ev.old_record.unwrap().get("price"),
    Some(@driver.SqlValue::Text("25.00")),
  )
}

///|
async test "SQLite per-instance custom PropertyTypeRegistry codec, match operators, and roundtrip" {
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  verify_p1_custom_property_type_registry(driver)
  driver.close()
}

///|
async test "PostgreSQL per-instance custom PropertyTypeRegistry codec, match operators, and roundtrip" {
  @driver.with_isolated_pg_db("q03_c1_p1", async fn(pg) {
    let driver : &@driver.DatabaseDriver = pg
    verify_p1_custom_property_type_registry(driver)
  })
}
