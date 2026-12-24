// Long conditions in the manifest, and in what a catalog tells. The manifest had
// each term one object deeper than the one before, so that a condition of 600
// could not be read again.

///|
/// `n` is one of the first `count` multiples of 3, each joined to those before,
/// or to those after it.
fn lcm_thirds(count : Int32, from_left : Bool) -> @core.BoolExp {
  let term = i => {
    @core.BoolExp::atom(
      "n",
      @core.MatchOp::eq(Json::number((3 * i).to_double())),
    )
  }
  if from_left {
    let mut exp = term(0)
    for i in 1..<count {
      exp = exp.or_(term(i))
    }
    exp
  } else {
    let mut exp = term(count - 1)
    for i = count - 2; i >= 0; i = i - 1 {
      exp = term(i).or_(exp)
    }
    exp
  }
}

///|
/// The JSON of `exp` as it always was: with both sides, one in the other.
fn lcm_before(exp : @core.BoolExp) -> Json {
  exp.fold_terms(encode_bool_exp, (left, right) => {
    "tag": "Or",
    "left": left,
    "right": right,
  })
}

///|
test "long conditions: a manifest has them flat and signs them as before" {
  for count in [2, 5, 6, 65, 600, 3000] {
    for from_left in [true, false] {
      let what = (count, from_left)
      let exp = lcm_thirds(count, from_left)
      let before = lcm_before(exp)
      let now = encode_bool_exp(exp)
      let text = canonical_json_stringify(now)
      if count <= 5 {
        assert_true(text == canonical_json_stringify(before))
      }
      assert_true(signed_text(now) == canonical_json_stringify(before))
      assert_true(!@text.json_is_too_deep(now, limit=16))
      // One that is there from before is read as one that is written now.
      assert_true(canonical_json_stringify(flat_where_deep(before)) == text)
      assert_true(canonical_json_stringify(flat_where_deep(now)) == text)
      assert_eq((what, is_nested_too_deep(before)), (what, false))
      // What is read is what was declared.
      let read = decode_bool_exp_json(now)
      assert_true(canonical_json_stringify(encode_bool_exp(read)) == text)
      let keys : Array[String] = []
      extract_bool_exp_atom_keys(now, keys)
      keys.dedup()
      assert_eq((what, keys), (what, ["n"]))
    }
  }
}

///|
test "long conditions: a flat one that is not whole is refused" {
  let term : Json = { "tag": "True" }
  for
    shape in [
      "", "t", "tt", "ttj", "tttjjj", "jtttj", "tttj", "ttt jj", "tttjjt",
    ] {
    let json : Json = {
      "tag": "Or",
      "$terms": [term, term, term],
      "$shape": shape,
    }
    let told = try {
      ignore(decode_bool_exp_json(json))
      "taken"
    } catch {
      ManifestCorrupted(_) => "refused"
      _ => "another"
    }
    assert_eq((shape, told), (shape, "refused"))
  }
}

///|
/// JSON of the application that looks like conditions, as deep as it is taken.
test "long conditions: JSON that looks like them is kept as it is" {
  let mut given : Json = { "n": 1 }
  for _ in 0..<200 {
    given = { "tag": "Or", "left": given, "right": 2 }
  }
  let flat : Json = { "tag": "And", "$terms": [1, 2], "$shape": "ttj" }
  for value in [given, flat] {
    let schema = @core.Schema::compile([
      @core.SchemaModule::new("lcm", entities=[
        @core.Entity::new("Item", properties=[
          @core.Property::json(
            "doc",
            default_value=Some(@core.DefaultValueSpec::literal(value)),
          ),
        ]),
      ]),
    ])
    let manifest = build_migration_manifest(schema)
    let read = migration_manifest_from_json_string(
      manifest_text_to_save(manifest),
    )
    assert_true(read == manifest)
    let property = read.entities[0].properties
      .iter()
      .find_first(property => property.name == "doc")
      .unwrap()
    guard property.default_value_json is Some({ "value": kept, .. }) else {
      fail("no default")
    }
    assert_true(kept == value)
  }
}

///|
test "long conditions: how a catalog puts them in parentheses does not count" {
  let term = i => "\"n\" = \{i}"
  for word in ["AND", "OR"] {
    let other = if word == "AND" { "OR" } else { "AND" }
    for count in [2, 3, 65, 1000] {
      let mut left = term(0)
      let mut right = term(count - 1)
      let plain = [term(0)]
      for i in 1..<count {
        left = "(\{left} \{word} \{term(i)})"
        right = "(\{term(count - 1 - i)} \{word} \{right})"
        plain.push(term(i))
      }
      let halves = @joined.by_halves(plain, (l, r) => "(\{l} \{word} \{r})")
      let normal = normalize_sql_predicate(left, dialect=Sqlite)
      for sql in [right, halves, plain.join(" \{word} "), "(\{left})"] {
        assert_true(normalize_sql_predicate(sql, dialect=Sqlite) == normal)
      }
      // The order, the terms and the word do.
      for
        sql in [
          plain.rev().join(" \{word} "),
          plain[1:].to_owned().join(" \{word} "),
          plain.join(" \{other} "),
          "NOT \{left}",
        ] {
        assert_true(normalize_sql_predicate(sql, dialect=Sqlite) != normal)
      }
    }
  }
  assert_true(
    normalize_sql_predicate("a = 1 OR (b = 2 AND c = 3)", dialect=Sqlite) !=
    normalize_sql_predicate("(a = 1 OR b = 2) AND c = 3", dialect=Sqlite),
  )
}

///|
/// Views, an index, a constraint and a count, of `count` terms each.
fn lcm_controller(
  driver : &@driver.DatabaseDriver,
  count : Int32,
) -> @runtime.Controller raise Error {
  let thirds = lcm_thirds(count, true)
  let mut check = @core.ScalarExpr::col("n").gte(@core.ScalarExpr::int(0L))
  for i in 1..<count {
    let i = i.to_int64()
    check = check.and_(
      @core.ScalarExpr::col("n").gte(@core.ScalarExpr::int(-i)),
    )
  }
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "lcm",
      entities=[
        @core.Entity::new(
          "Item",
          properties=[
            @core.Property::int("n"),
            @core.Property::string("tag", nullable=true),
          ],
          constraints=[
            @core.UniqueConstraint::new(
              "one_tag",
              ["tag"],
              where_clause=Some(thirds),
            ),
          ],
          check_constraints=[@core.CheckConstraint::new("small", check)],
          indexes=[
            @core.IndexSpec::new("by_n", ["n"], where_clause=Some(thirds)),
          ],
        ),
        @core.Entity::new(
          "Third",
          filtered=Some(
            @core.FilteredEntitySpec::new(base_entity="Item", match_exp=thirds),
          ),
        ),
      ],
      dictionaries=[@core.RealDictionary::new("many", Int)],
      computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("many"),
          target=Global("many"),
          spec=Count(
            @core.CountSpec::new(record_name="Item", match_exp=Some(thirds)),
          ),
        ),
      ],
    ),
  ])
  @runtime.Controller::new(
    schema,
    driver,
    registry=@computations.builtin_computation_registry(schema),
  )
}

///|
async fn lcm_taken_up(
  driver : &@driver.DatabaseDriver,
  count : Int32,
) -> Unit raise Error {
  let engine = MigrationEngine::new()
  let ctrl = lcm_controller(driver, count)
  let _ = engine.setup(ctrl, options=SetupMigrationOptions::install())
  let w = ctrl.test_writer(@test_support.TestCap::mint())
  for n in [0, 1, 3 * count - 3, 3 * count] {
    ignore(w.create_fact("Item", Map([("n", Int(n.to_int64()))])))
  }
  let exact = async fn(ctrl) raise Error {
    let outcome = engine.setup(ctrl)
    assert_true(@debug.to_string(outcome).contains("Exact"))
  }
  exact(ctrl)
  // As an earlier version wrote it: every list one in the other.
  let saved = load_migration_manifest(driver).unwrap()
  let before = canonical_json_stringify(as_signed(saved.to_json()))
  assert_eq(
    @text.json_is_too_deep(@json.parse(before), limit=520),
    count == 600,
  )
  let holder = driver.dialect().placeholder(1)
  ignore(
    driver.execute(
      "UPDATE \"_MigrationManifest_\" SET \"manifest_json\" = \{holder}",
      [Text(before)],
    ),
  )
  assert_true(load_migration_manifest(driver).unwrap() == saved)
  exact(lcm_controller(driver, count))
  assert_eq(ctrl.count("Third"), 2L)
  // One more is a change of all of them.
  let after = lcm_controller(driver, count + 1)
  assert_eq(crp_migrate(engine, after), "ok")
  exact(after)
  assert_eq(after.count("Third"), 3L)
  let many = after.get_global_value("many")
  assert_true(many is Some(Int(3L) | Float(3.0)))
}

///|
async test "long conditions: a database with them is taken up and migrated" {
  let counts = [3, 100, 600]
  for count in counts {
    let sqlite : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
    lcm_taken_up(sqlite, count)
    sqlite.close()
  }
  for count in counts {
    @driver.with_isolated_pg_db("lcm_taken_up", async fn(pg) {
      lcm_taken_up(pg, count)
    })
  }
}
