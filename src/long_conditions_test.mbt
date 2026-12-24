// Conditions that are long, and conditions that are nested. A list of a hundred,
// each joined to those before, ended the process on js when it was gone into by
// a call for each. A caller sends such a list with a `Get`. Now a list may have any
// length, and what is really nested has a limit that is told.

///|
/// `terms` joined in the shape `shape`: each to those before it, each to those
/// after it, by halves, or by turns.
fn[T] lc_joined(terms : Array[T], shape : String, join : (T, T) -> T) -> T {
  match shape {
    "left" => {
      let mut whole = terms[0]
      for term in terms[1:] {
        whole = join(whole, term)
      }
      whole
    }
    "right" => {
      let mut whole = terms[terms.length() - 1]
      for i = terms.length() - 2; i >= 0; i = i - 1 {
        whole = join(terms[i], whole)
      }
      whole
    }
    "halves" => {
      let mut level = terms
      while level.length() > 1 {
        let next = []
        for i = 0; i < level.length(); i = i + 2 {
          next.push(
            if i + 1 < level.length() {
              join(level[i], level[i + 1])
            } else {
              level[i]
            },
          )
        }
        level = next
      }
      level[0]
    }
    _ => {
      // The middle one first, then one from the right and one from the left.
      let middle = terms.length() / 2
      let mut whole = terms[middle]
      for i in 1..<=terms.length() {
        if middle + i < terms.length() {
          whole = join(whole, terms[middle + i])
        }
        if middle - i >= 0 {
          whole = join(terms[middle - i], whole)
        }
      }
      whole
    }
  }
}

///|
let lc_shapes : Array[String] = ["left", "right", "halves", "turns"]

///|
/// The numbers a list of `count` has: every third.
fn lc_thirds(count : Int32) -> Array[Int32] {
  Array::makei(count, i => 3 * i)
}

///|
fn lc_match(count : Int32, shape : String, any : Bool) -> @storage.MatchExp {
  let terms = lc_thirds(count).map(n => {
    let n = @driver.SqlValue::Int(n.to_int64())
    if any {
      @storage.MatchExp::Eq("n", n)
    } else {
      Ne("n", n)
    }
  })
  lc_joined(terms, shape, (left, right) => {
    if any {
      Or(left, right)
    } else {
      And(left, right)
    }
  })
}

///|
fn lc_bool(
  count : Int32,
  shape : String,
  any : Bool,
  key~ : String = "n",
) -> @core.BoolExp {
  let terms = lc_thirds(count).map(n => {
    let n = Json::number(n.to_double())
    @core.BoolExp::atom(
      key,
      if any {
        @core.MatchOp::eq(n)
      } else {
        @core.MatchOp::ne(n)
      },
    )
  })
  lc_joined(terms, shape, (left, right) => {
    if any {
      left.or_(right)
    } else {
      left.and_(right)
    }
  })
}

///|
/// The numbers of the rows there are.
let lc_rows : Array[Int32] = [
  0, 1, 2, 3, 5, 6, 188, 189, 190, 192, 195, 297, 300, 597, 600, 1797, 1800, 2997,
  14997, 15000, 15001,
]

///|
/// Which of `lc_rows` a list of `count` lets through, told one by one.
fn lc_expected(count : Int32, any : Bool) -> Array[Int32] {
  lc_rows.filter(n => (n % 3 == 0 && n / 3 < count) == any)
}

///|
fn lc_numbers(records : ArrayView[@storage.Record]) -> Array[Int32] raise {
  let numbers = []
  for record in records {
    guard record.get("n") is Some(Int(n)) else { fail("no number") }
    numbers.push(n.to_int())
  }
  numbers.sort()
  numbers
}

///|
fn lc_get(
  name : String,
  record : String,
  policy~ : @core.DataPolicy? = None,
  conditions~ : @core.Conditions? = None,
) -> @core.Interaction {
  @core.Interaction::public(
    name~,
    action=@core.Action::new(name, kind=Get),
    data=Some(@core.Data::new(record, policy~)),
    conditions~,
  )
}

///|
fn lc_act(
  name : String,
  conditions~ : @core.Conditions? = None,
) -> @core.Interaction {
  @core.Interaction::public(
    name~,
    action=@core.Action::new(name, kind=Custom(name)),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new("n", Scalar(Int), required=false),
      ]),
    ),
    conditions~,
  )
}

///|
fn lc_n() -> Array[@core.Property] {
  [@core.Property::int("n")]
}

///|
fn lc_id(n : Int32) -> @driver.SqlValue {
  Text("i\{n}")
}

///|
async fn lc_fill(rt : @axiom.ManagedRuntime) -> Unit raise Error {
  rt.controller.register_action("Fill", async fn(w, _ctx) {
    ignore(w.create_fact("Box", Map([("id", Text("b")), ("n", Int(0L))])))
    for n in lc_rows {
      let link : Map[String, @driver.SqlValue] = Map([("n", Int(n.to_int64()))])
      ignore(
        w.create_fact(
          "Item",
          Map([("id", lc_id(n)), ("n", Int(n.to_int64())), ("due", Int(1500L))]),
        ),
      )
      ignore(w.create_relation("BoxItems", "b", "i\{n}", properties=link))
    }
  })
  ignore(rt.dispatch("Fill", @runtime.InteractionContext::new()))
}

///|
/// What `run` raises, or `taken`.
async fn lc_told(run : async () -> Unit raise Error) -> String {
  let told = try {
    run()
    "taken"
  } catch {
    err => @debug.to_string(err)
  }
  // Without what follows: it may be long.
  told[:if told.length() < 400 { told.length() } else { 400 }].to_owned()
}

///|
fn lc_query(
  match_exp~ : @storage.MatchExp? = None,
  attribute_query~ : @storage.AttributeQuery? = None,
) -> @runtime.DispatchOptions {
  @runtime.DispatchOptions::new(
    query=Some(@runtime.GetQueryOptions::new(match_exp~, attribute_query~)),
  )
}

///|
fn lc_plain_schema() -> @core.Schema raise Error {
  @core.Schema::compile([
    @core.SchemaModule::new(
      "lc",
      entities=[
        @core.Entity::new("Box", properties=lc_n()),
        @core.Entity::new(
          "Item",
          properties=[..lc_n(), @core.Property::int("due", nullable=true)],
        ),
      ],
      relations=[
        @core.Relation::new(
          name=Some("BoxItems"),
          source="Box",
          source_property="items",
          target="Item",
          target_property="boxes",
          cardinality=ManyToMany,
          properties=lc_n(),
        ),
      ],
      interactions=[lc_act("Fill"), lc_act("Act"), lc_get("Items", "Item")],
    ),
  ])
}

///|
/// Nothing short is asked before: js needs less of the stack for what it has run
/// many times.
async test "long conditions: the first that is asked for is long" {
  wtw_on_both("lc_first", async fn(db, on) {
    let rt = @axiom.new_managed_controller(lc_plain_schema(), db)
    rt.setup()
    lc_fill(rt)
    let exp = lc_match(5000, "left", true)
    assert_eq(
      (on, lc_numbers(rt.controller.find_records("Item", match_exp=exp))),
      (on, lc_expected(5000, true)),
    )
  })
}

///|
async test "long conditions: what is asked for is what each term by itself lets through" {
  wtw_on_both("lc_asked", async fn(db, on) {
    let rt = @axiom.new_managed_controller(lc_plain_schema(), db)
    rt.setup()
    lc_fill(rt)
    let c = rt.controller
    // The one box and the item with the number 0, which is in every list.
    let same_n = [
      @core.KeyEquiJoinPair::new(source_property="n", host_property="n"),
    ]
    for count in [1, 2, 63, 64, 65, 66, 100, 200, 600, 1000, 5000] {
      for shape in lc_shapes {
        for any in [true, false] {
          let what = (on, count, shape, any)
          let expected = lc_expected(count, any)
          let exp = lc_match(count, shape, any)
          assert_eq(
            (what, lc_numbers(c.find_records("Item", match_exp=exp))),
            (what, expected),
          )
          let got = rt.dispatch(
            "Items",
            @runtime.InteractionContext::new(),
            options=lc_query(match_exp=Some(exp)),
          )
          assert_eq((what, lc_numbers(got.data)), (what, expected))
          if count < 100 || count > 600 {
            continue
          }
          assert_eq(
            (what, c.count("Item", match_exp=exp)),
            (what, expected.length().to_int64()),
          )
          // Of the other end of a link, of the link, of rows behind an `Exists`,
          // and under a `Not`.
          let inside : Array[(String, @storage.MatchExp, Bool)] = [
            ("relation", RelationMatch("items", exp), true),
            ("link", RelationLinkMatch("items", exp, All), true),
            (
              "exists",
              Exists(target_entity="Item", join_pairs=same_n, filter=exp),
              any,
            ),
            (
              "not exists",
              NotExists(target_entity="Item", join_pairs=same_n, filter=exp),
              !any,
            ),
            ("not", Not(RelationMatch("items", exp)), false),
          ]
          for case in inside {
            let (name, exp, found) = case
            assert_eq(
              (what, name, c.count("Box", match_exp=exp) == 1L),
              (what, name, found),
            )
          }
          let nested = rt.dispatch(
            "Items",
            @runtime.InteractionContext::new(),
            options=lc_query(
              match_exp=Some(Not(exp)),
              attribute_query=Some(
                Tree(fields=["n"], relations=[
                  @storage.RelationQuery::new("boxes", match_exp=exp),
                ]),
              ),
            ),
          )
          assert_eq(
            (what, nested.data.length()),
            (what, lc_rows.length() - expected.length()),
          )
          // Changed and deleted, as many as there are.
          rt.controller.register_action("Act", async fn(w, _ctx) {
            let changed = w.update_fact("Item", exp, Map([("due", Int(1L))]))
            assert_eq((what, changed.length()), (what, expected.length()))
          })
          ignore(rt.dispatch("Act", @runtime.InteractionContext::new()))
        }
      }
    }
    // Groups.
    let having = lc_joined(
      Array::makei(600, i => {
        @storage.HavingExp::Eq("n", Int((3 * i).to_int64()))
      }),
      "left",
      (left, right) => Or(left, right),
    )
    let groups = c.aggregate(
      "Item",
      @storage.AggregateRequest::new(
        group_by=["n"],
        metrics=[@storage.AggregateMetric::count_all()],
        having=Some(having),
      ),
    )
    assert_eq((on, groups.length()), (on, lc_expected(600, true).length()))
  })
}

///|
fn lc_scalar(count : Int32, shape : String) -> @core.ScalarExpr {
  let terms = lc_thirds(count).map(n => {
    @core.ScalarExpr::col("n").eq(@core.ScalarExpr::int(n.to_int64()))
  })
  lc_joined(terms, shape, (left, right) => left.or_(right))
}

///|
/// Every place of a declaration that has a condition has one of `count` terms,
/// which lets every third number through.
fn lc_declared_schema(
  count : Int32,
  shape : String,
) -> @core.Schema raise Error {
  let thirds = lc_bool(count, shape, true)
  let others = lc_bool(count, shape, false)
  let of_all = fn(name : String, spec : @core.ComputationSpec) {
    @core.ComputationBinding::new(id=Some(name), target=Global(name), spec~)
  }
  let zero = @core.DefaultValueSpec::literal(Json::number(0))
  let condition = fn(name : String, predicate : @core.BoolExp) {
    @core.Conditions::single(
      @core.Condition::new(name, predicate=Some(predicate)),
    )
  }
  let each_by_itself = lc_joined(
    lc_thirds(count).map(n => {
      condition(
        "is_\{n}",
        @core.BoolExp::atom(
          "payload.n",
          @core.MatchOp::eq(Json::number(n.to_double())),
        ),
      )
    }),
    shape,
    (left, right) => left.or_(right),
  )
  @core.Schema::compile([
    @core.SchemaModule::new(
      "lc",
      entities=[
        @core.Entity::new("Box", properties=lc_n()),
        @core.Entity::new(
          "Item",
          properties=[
            ..lc_n(),
            @core.Property::string("tag", nullable=true),
            @core.Property::int("due", nullable=true),
            @core.Property::int("fence", default_value=Some(zero)),
            @core.Property::string("rated", nullable=true),
            @core.Property::string("status", nullable=true),
            @core.Property::int("mark", nullable=true),
            @core.Property::int("no", nullable=true),
            @core.Property::string(
              "shelf",
              default_value=Some(
                @core.DefaultValueSpec::literal(Json::string("s")),
              ),
            ),
          ],
          constraints=[
            @core.UniqueConstraint::new(
              "one_tag",
              ["tag"],
              where_clause=Some(thirds),
            ),
          ],
          indexes=[
            @core.IndexSpec::new("by_due", ["due"], where_clause=Some(thirds)),
          ],
        ),
        @core.Entity::new("Checked", properties=lc_n(), check_constraints=[
          @core.CheckConstraint::new("third", lc_scalar(count, shape)),
        ]),
        @core.Entity::new(
          "Third",
          filtered=Some(
            @core.FilteredEntitySpec::new(base_entity="Item", match_exp=thirds),
          ),
        ),
      ],
      relations=[
        @core.Relation::new(
          name=Some("BoxItems"),
          source="Box",
          source_property="items",
          target="Item",
          target_property="boxes",
          cardinality=ManyToMany,
          properties=lc_n(),
        ),
        @core.Relation::new(
          name=Some("BoxThirds"),
          source="Box",
          source_property="thirds",
          target="Item",
          target_property="third_boxes",
          cardinality=ManyToMany,
          filtered=Some(
            @core.FilteredRelationSpec::new(
              base_relation="BoxItems",
              match_exp=thirds,
            ),
          ),
        ),
      ],
      dictionaries=[
        @core.RealDictionary::new("many", Int),
        @core.RealDictionary::new("other", Int),
        @core.RealDictionary::new("sum", Int),
        @core.RealDictionary::new("least", Int),
        @core.RealDictionary::new("most", Int),
      ],
      interactions=[
        lc_act("Fill"),
        lc_act("Act"),
        lc_act("Each", conditions=Some(each_by_itself)),
        lc_act(
          "Whole",
          conditions=Some(
            condition("third", lc_bool(count, shape, true, key="payload.n")),
          ),
        ),
        lc_get(
          "Items",
          "Item",
          policy=Some(@core.DataPolicy::new(match_exp=Some(thirds))),
        ),
        @core.Interaction::public(
          name="Move",
          action=@core.Action::new("Move", kind=Custom("Move")),
          payload=Some(
            @core.Payload::new([
              @core.PayloadItem::new("n", Scalar(Int)),
              @core.PayloadItem::new("id", Scalar(String)),
            ]),
          ),
        ),
      ],
      computation_bindings=[
        of_all(
          "many",
          Count(
            @core.CountSpec::new(record_name="Item", match_exp=Some(thirds)),
          ),
        ),
        of_all(
          "other",
          Count(
            @core.CountSpec::new(record_name="Item", match_exp=Some(others)),
          ),
        ),
        of_all(
          "sum",
          Summation(
            @core.SummationSpec::new(
              record_name="Item",
              value_field="n",
              match_exp=Some(others),
            ),
          ),
        ),
        of_all(
          "least",
          Min(
            @core.MinSpec::new(
              record_name="Item",
              value_field="n",
              match_exp=Some(others),
            ),
          ),
        ),
        of_all(
          "most",
          Max(
            @core.MaxSpec::new(
              record_name="Item",
              value_field="n",
              match_exp=Some(thirds),
            ),
          ),
        ),
        @core.ComputationBinding::new(
          target=Property(record="Item", property="no"),
          spec=ScopedSequence(
            @core.ScopedSequenceSpec::new(
              name="no",
              scope=[
                ScalarScope(name="shelf", scalar_type=String, path="shelf"),
              ],
              match_exp=Some(thirds),
            ),
          ),
        ),
        @core.ComputationBinding::new(
          target=Properties(record="Item", properties=["status", "mark"]),
          spec=RecordStateMachine(
            @core.RecordStateMachineSpec::new(
              state_property="status",
              owned_properties=["mark"],
              states=["plain", "third", "moved"].map(name => {
                @core.StateNodeSpec::new(name)
              }),
              initial_state="plain",
              initial_state_rules=[(thirds, "third")],
              transfers=["plain", "third"].map(current => {
                @core.RecordStateTransferSpec::new(
                  current~,
                  next="moved",
                  trigger_record=@core.interaction_event_entity_name,
                  target_id_path="payload.id",
                  trigger_match=Some(
                    @core.BoolExp::atom(
                      "interaction_name",
                      @core.MatchOp::eq(Json::string("Move")),
                    ).and_(lc_bool(count, shape, true, key="payload.n")),
                  ),
                  host_match=Some(thirds),
                  patch_fields=[
                    @core.FieldPatchSpec::new(
                      property="mark",
                      expr=Scalar(
                        @core.ScalarExpr::if_(
                          cond=lc_scalar(count, shape),
                          then_expr=@core.ScalarExpr::int(1L),
                          else_expr=@core.ScalarExpr::int(2L),
                        ),
                      ),
                    ),
                  ],
                )
              }),
            ),
          ),
        ),
      ],
      outboxes=[
        @core.OutboxSpec::new(
          name="told",
          topic="told",
          source_record="Item",
          mutation_types=[Create],
          match_exp=Some(thirds),
          payload_fields=["n"],
        ),
      ],
      scheduled_triggers=[
        @core.ScheduledTriggerSpec::new(
          name="due",
          host_entity="Item",
          due_at_property="due",
          match_exp=Some(thirds),
          target_interaction=Some("Act"),
          payload_fields=["n"],
        ),
      ],
      external_processes=[
        @core.ExternalProcessSpec::new(
          name="rate",
          host_entity="Item",
          attempt_fence_property="fence",
          outbox_topic="rate",
          trigger_match=Some(thirds),
          input_projection=["n"],
          on_completed=[
            @core.FieldPatchSpec::new(
              property="rated",
              expr=If(
                cond=lc_scalar(count, shape),
                then_expr=@core.FieldPatchExpr::literal(Json::string("third")),
                else_expr=@core.FieldPatchExpr::literal(Json::string("other")),
              ),
            ),
          ],
          co_owned_properties=["rated"],
        ),
      ],
    ),
  ])
}

///|
/// The errors of `f` are told in full, with the case.
async fn lc_case(what : String, f : async () -> Unit raise Error) -> Unit {
  f() catch {
    err => fail("\{what}: \{@debug.to_string(err)}")
  }
}

///|
async fn lc_declared(
  db : &@driver.DatabaseDriver,
  on : String,
  count : Int32,
  shape : String,
) -> Unit raise Error {
  let what = (on, count, shape)
  let rt = @axiom.new_managed_controller(
    lc_declared_schema(count, shape),
    db,
    clock=@runtime.ManualClock::new(initial_ms=1000L),
  )
  rt.setup()
  lc_fill(rt)
  let c = rt.controller
  let thirds = lc_expected(count, true)
  let others = lc_expected(count, false)
  assert_eq((what, lc_numbers(c.find_records("Third"))), (what, thirds))
  let of_box = c.find_records(
      "Box",
      query=Tree(fields=["n"], relations=[
        @storage.RelationQuery::new("thirds", fields=["n"]),
      ]),
    )[0]
    .get_related_many("thirds")
    .unwrap()
  assert_eq((what, of_box.length()), (what, thirds.length()))
  let got = rt.dispatch("Items", @runtime.InteractionContext::new())
  assert_eq((what, lc_numbers(got.data)), (what, thirds))
  let number = async fn(name : String) {
    match rt.get_global_value(name) {
      Some(Int(n)) => n.to_int()
      Some(Float(n)) => n.to_int()
      Some(value) => fail("\{name}: \{@debug.to_string(value)}")
      None => -1
    }
  }
  assert_eq(
    (
      what,
      [
        number("many"),
        number("other"),
        number("sum"),
        number("least"),
        number("most"),
      ],
    ),
    (
      what,
      [
        thirds.length(),
        others.length(),
        others.fold(init=0, (sum, n) => sum + n),
        others[0],
        thirds[thirds.length() - 1],
      ],
    ),
  )
  // The state a row is made with, and the number it is given.
  for item in c.find_records("Item") {
    guard item.get("n") is Some(Int(n)) else { fail("no number") }
    let third = thirds.contains(n.to_int())
    assert_eq(
      (what, n, item.get("status"), item.get("no") is Some(Int(_))),
      (what, n, Some(Text(if third { "third" } else { "plain" })), third),
    )
  }
  // One tag for each of the rows the constraint is about.
  rt.controller.register_action("Act", async fn(w, ctx) {
    guard ctx.payload.get("n") is Some(Int(n)) else { fail("no number") }
    ignore(w.create_fact("Item", Map([("n", Int(n)), ("tag", Text("x"))])))
  })
  let act = async fn(name : String, n : Int64, id : String) {
    let payload : Map[String, @driver.SqlValue] = Map([("n", Int(n))])
    if id != "" {
      payload["id"] = Text(id)
    }
    lc_told(() => {
      ignore(rt.dispatch(name, @runtime.InteractionContext::new(payload~)))
    })
  }
  for n in [1L, 1L, 0L] {
    assert_eq((what, n, act("Act", n, "")), (what, n, "taken"))
  }
  assert_true(act("Act", 3L, "").contains("one_tag"))
  rt.controller.register_action("Each", (_w, _ctx) => ())
  rt.controller.register_action("Whole", (_w, _ctx) => ())
  for n in lc_rows {
    for name in ["Each", "Whole"] {
      assert_eq(
        (what, name, n, act(name, n.to_int64(), "") == "taken"),
        (what, name, n, thirds.contains(n)),
      )
    }
  }
  // Moved are those that the event and the row both let through.
  rt.controller.register_action("Move", (_w, _ctx) => ())
  for move_ in [(0L, "i3"), (1L, "i0"), (0L, "i1")] {
    assert_eq((what, act("Move", move_.0, move_.1)), (what, "taken"))
  }
  let state = async fn(id : String) {
    let item = c.find_one("Item", Eq("id", Text(id))).unwrap()
    (item.get("status"), item.get("mark"))
  }
  assert_eq((what, state("i3")), (what, (Some(Text("moved")), Some(Int(1L)))))
  assert_eq((what, state("i0").0), (what, Some(Text("third"))))
  assert_eq((what, state("i1").0), (what, Some(Text("plain"))))
  // A check.
  rt.controller.register_action("Act", async fn(w, ctx) {
    guard ctx.payload.get("n") is Some(n) else { fail("no number") }
    ignore(w.create_fact("Checked", Map([("n", n)])))
  })
  assert_eq((what, act("Act", 3L, "")), (what, "taken"))
  assert_true(act("Act", 1L, "").contains("CheckConstraintViolation"))
  // What is told, started and due.
  let seen : Array[String] = []
  let worker = rt.new_worker(
    config=@async_computations.ManagedWorkerConfig::new(worker_id="w"),
  )
  worker.register_outbox_handler("told", entry => {
    seen.push("told")
    ignore(entry)
  })
  worker.register_external_process_handler("rate", _command => {
    seen.push("rate")
    Completed(Map([]))
  })
  rt.controller.register_action("Act", (_w, _ctx) => seen.push("due"))
  for _ in 0..<4 {
    ignore(worker.poll_outbox_once(now_ms=Some(1200L)))
  }
  for _ in 0..<4 {
    ignore(worker.poll_triggers_once(now_ms=Some(2000L)))
  }
  let times = name => seen.filter(one => one == name).length()
  // One was made with a tag too, which has no time it is due.
  assert_eq(
    (what, times("told"), times("rate"), times("due")),
    (what, thirds.length() + 1, thirds.length() + 1, thirds.length()),
  )
  let rated = c.count("Item", match_exp=Eq("rated", Text("third")))
  assert_eq((what, rated), (what, thirds.length().to_int64() + 1L))
}

///|
test "long conditions: a declaration of twenty thousand terms is compiled and compared" {
  let count = 20000
  for shape in lc_shapes {
    let schema = lc_declared_schema(count, shape)
    let again = lc_declared_schema(count, shape)
    let other = lc_declared_schema(count - 1, shape)
    guard schema.entities.iter().find_first(e => e.name == "Third")
      is Some({ filtered: Some(view), .. }) &&
      again.entities.iter().find_first(e => e.name == "Third")
      is Some({ filtered: Some(same_view), .. }) &&
      other.entities.iter().find_first(e => e.name == "Third")
      is Some({ filtered: Some(other_view), .. }) else {
      fail("no view")
    }
    assert_true(view == same_view)
    assert_false(view == other_view)
    assert_true(schema.interactions == again.interactions)
    assert_false(schema.interactions == other.interactions)
    assert_true(schema.entities == again.entities)
    assert_false(schema.entities == other.entities)
    assert_true(lc_match(count, shape, true) == lc_match(count, shape, true))
    assert_false(lc_match(count, shape, true) == lc_match(count, shape, false))
  }
}

///|
/// Each length in each shape, all on SQLite and then all on PostgreSQL.
async fn lc_on_both(
  name : String,
  counts : Array[Int32],
  f : async (&@driver.DatabaseDriver, String, Int32, String) -> Unit raise Error,
) -> Unit {
  for count in counts {
    for shape in lc_shapes {
      let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
      lc_case("SQLite, \{count}, \{shape}", () => f(db, "SQLite", count, shape))
      db.close()
    }
  }
  for count in counts {
    for shape in lc_shapes {
      @driver.with_isolated_pg_db(name, async fn(pg) {
        lc_case("PostgreSQL, \{count}, \{shape}", () => {
          f(pg, "PostgreSQL", count, shape)
        })
      })
    }
  }
}

///|
async test "long conditions: what a declaration has of them" {
  lc_on_both("lc_declared", [2, 65, 200, 600], lc_declared)
}

///|
/// `depth` conditions in one another, by turns those that a caller can nest. No
/// row is let through.
fn lc_nested(depth : Int32, with_hops : Bool) -> @storage.MatchExp {
  let mut exp = @storage.MatchExp::Eq("n", Int(0L))
  // The last one put around is of the record asked for, an `Item`.
  for i = depth - 1; i >= 0; i = i - 1 {
    let n = @storage.MatchExp::Gte("n", Int(0L))
    exp = match i % 4 {
      _ if i == 0 => And(Eq("id", Text("none")), exp)
      0 => And(n, exp)
      1 => Not(exp)
      2 => Or(Not(n), exp)
      _ if with_hops && i % 8 == 3 =>
        Exists(
          target_entity="Item",
          join_pairs=[
            @core.KeyEquiJoinPair::new(source_property="n", host_property="n"),
          ],
          filter=exp,
        )
      _ => Not(exp)
    }
  }
  exp
}

///|
fn lc_nested_bool(depth : Int32) -> @core.BoolExp {
  let n = @core.BoolExp::atom("n", @core.MatchOp::eq(Json::number(0)))
  let mut exp = n
  for i in 0..<depth {
    exp = match i % 3 {
      0 => exp.not_()
      1 => n.or_(exp)
      _ => n.and_(exp)
    }
  }
  exp
}

///|
fn lc_nested_scalar(depth : Int32) -> @core.ScalarExpr {
  let mut exp = @core.ScalarExpr::col("n")
  for i in 0..<depth {
    exp = if i % 2 == 0 {
      exp.add(@core.ScalarExpr::int(1L))
    } else {
      @core.ScalarExpr::if_(
        cond=@core.ScalarExpr::col("n").eq(@core.ScalarExpr::int(i.to_int64())),
        then_expr=@core.ScalarExpr::int(0L),
        else_expr=exp,
      )
    }
  }
  exp
}

///|
async test "nested conditions: too many in a query are refused, and end nothing" {
  wtw_on_both("lc_nested", async fn(db, on) {
    let rt = @axiom.new_managed_controller(lc_plain_schema(), db)
    rt.setup()
    lc_fill(rt)
    rt.controller.register_action("Act", (_w, _ctx) => ())
    let c = rt.controller
    let in_action = async fn(
      act : async (@runtime.ActionWriteContext) -> Unit raise Error,
    ) {
      rt.controller.register_action("Act", async fn(w, _ctx) { act(w) })
      ignore(rt.dispatch("Act", @runtime.InteractionContext::new()))
    }
    let get = async fn(options : @runtime.DispatchOptions) {
      ignore(rt.dispatch("Items", @runtime.InteractionContext::new(), options~))
    }
    let of_relation = exp => {
      lc_query(
        attribute_query=Some(
          Tree(fields=["n"], relations=[
            @storage.RelationQuery::new("boxes", match_exp=exp),
          ]),
        ),
      )
    }
    let entries : Array[
      (String, async (@storage.MatchExp) -> Unit raise Error, String),
    ] = [
      ("Get", exp => get(lc_query(match_exp=Some(exp))), "InvalidPayload"),
      ("Get, relation", exp => get(of_relation(exp)), "InvalidPayload"),
      (
        "find_records",
        exp => ignore(c.find_records("Item", match_exp=exp)),
        "InvalidQuery",
      ),
      ("count", exp => ignore(c.count("Item", match_exp=exp)), "InvalidQuery"),
      (
        "aggregate",
        exp => {
          let request = @storage.AggregateRequest::new(match_exp=exp, metrics=[
            @storage.AggregateMetric::count_all(),
          ])
          ignore(c.aggregate("Item", request))
        },
        "InvalidQuery",
      ),
      (
        "update_fact",
        exp => {
          in_action(w => {
            ignore(w.update_fact("Item", exp, Map([("due", Int(1L))])))
          })
        },
        "InvalidQuery",
      ),
      (
        "delete_fact",
        exp => in_action(w => ignore(w.delete_fact("Item", exp))),
        "InvalidQuery",
      ),
    ]
    for entry in entries {
      let (name, ask, refused) = entry
      for depth in [1, 8, 31, 32] {
        for with_hops in [false, true] {
          assert_eq(
            (on, name, depth, lc_told(() => ask(lc_nested(depth, with_hops)))),
            (on, name, depth, "taken"),
          )
        }
      }
      for depth in [65, 200, 1000, 100000] {
        let told = lc_told(() => ask(lc_nested(depth, true)))
        if !told.contains(refused) || !told.contains("nested") {
          fail("\{on}, \{name}, \{depth}: \{told}")
        }
      }
      // More than a caller may, fewer than are compiled.
      let told = lc_told(() => ask(lc_nested(33, false)))
      assert_eq(
        (on, name, told == "taken"),
        (on, name, !name.has_prefix("Get")),
      )
    }
    // Conditions of a group.
    let having = async fn(depth : Int32) {
      let mut exp = @storage.HavingExp::Eq("n", Int(0L))
      for _ in 0..<depth {
        exp = Not(exp)
      }
      lc_told(() => {
        let request = @storage.AggregateRequest::new(
          group_by=["n"],
          metrics=[@storage.AggregateMetric::count_all()],
          having=Some(exp),
        )
        ignore(c.aggregate("Item", request))
      })
    }
    assert_eq((on, having(32)), (on, "taken"))
    for depth in [33, 100000] {
      assert_true(having(depth).contains("InvalidQuery"))
    }
    // Relations in one another.
    let hydrated = async fn(depth : Int32) {
      let query = @storage.RelationQuery::new("boxes", fields=["n"])
      let mut parent = -1
      for i in 1..<depth {
        let node = @storage.NestedRelationQueryNode::new(
          if i % 2 == 1 {
            "items"
          } else {
            "boxes"
          },
          fields=["n"],
          modifier=Some(@storage.Modifier::new(limit=Some(1))),
        )
        parent = if parent < 0 {
          query.add_child(node)
        } else {
          query.add_nested_child(parent, node)
        }
      }
      lc_told(() => {
        get(
          lc_query(
            match_exp=Some(Eq("n", Int(0L))),
            attribute_query=Some(Tree(fields=["n"], relations=[query])),
          ),
        )
      })
    }
    assert_eq((on, hydrated(33)), (on, "taken"))
    for depth in [34, 20000] {
      assert_true(hydrated(depth).contains("InvalidQuery"))
    }
    assert_eq((on, c.count("Item")), (on, lc_rows.length().to_int64()))
  })
}

///|
async test "long conditions: more values than the database takes are refused by name" {
  wtw_on_both("lc_values", async fn(db, on) {
    let rt = @axiom.new_managed_controller(lc_plain_schema(), db)
    rt.setup()
    lc_fill(rt)
    let c = rt.controller
    // Both ways to give a list; the longest that every database takes.
    let list = count => {
      @storage.MatchExp::In(
        "n",
        lc_thirds(count).map(n => @driver.SqlValue::Int(n.to_int64())),
      )
    }
    for count in [30000, 100000, 1000000] {
      for exp in [list(count), lc_match(count, "left", true)] {
        let told = lc_told(() => {
          assert_eq(
            lc_numbers(c.find_records("Item", match_exp=exp)),
            lc_expected(count, true),
          )
        })
        // SQLite as it comes with the system takes more than that of Node.js.
        let refused = told.contains("QueryFailed") &&
          (told.contains("too many SQL variables") || told.contains("54023"))
        if !(refused || told == "taken") ||
          (
            (told == "taken") != (count == 30000) &&
            !(on == "SQLite" && count == 100000)
          ) {
          fail("\{on}, \{count}: \{told}")
        }
      }
      // The connection is as it was.
      assert_eq((on, c.count("Item")), (on, lc_rows.length().to_int64()))
    }
  })
}

///|
/// Every place of a declaration that has a condition, with `exp` there alone;
/// and those that have an expression, with `scalar`.
fn lc_places(
  exp : @core.BoolExp,
  scalar : @core.ScalarExpr,
) -> Array[(String, @core.SchemaModule)] {
  let item = fn(
    constraints : Array[@core.UniqueConstraint],
    checks : Array[@core.CheckConstraint],
    indexes : Array[@core.IndexSpec],
  ) {
    @core.Entity::new(
      "Item",
      properties=[
        ..lc_n(),
        @core.Property::int("m", nullable=true),
        @core.Property::string("status", nullable=true),
        @core.Property::int("fence", nullable=true),
      ],
      constraints~,
      check_constraints=checks,
      indexes~,
    )
  }
  let plain = item([], [], [])
  let with_ = fn(
    interactions : Array[@core.Interaction],
    bindings : Array[@core.ComputationBinding],
  ) {
    @core.SchemaModule::new(
      "lc",
      entities=[plain],
      dictionaries=[@core.RealDictionary::new("many", Int)],
      interactions~,
      computation_bindings=bindings,
    )
  }
  let condition = @core.Conditions::single(
    @core.Condition::new("c", predicate=Some(exp)),
  )
  let computed = spec => {
    with_([], [@core.ComputationBinding::new(target=Global("many"), spec~)])
  }
  let machine = fn(
    rules : Array[(@core.BoolExp, String)],
    trigger_match : @core.BoolExp?,
    host_match : @core.BoolExp?,
    patch_fields : Array[@core.FieldPatchSpec],
  ) {
    with_([lc_act("Act")], [
      @core.ComputationBinding::new(
        target=Properties(record="Item", properties=["status", "m"]),
        spec=RecordStateMachine(
          @core.RecordStateMachineSpec::new(
            state_property="status",
            owned_properties=["m"],
            states=[@core.StateNodeSpec::new("a")],
            initial_state="a",
            initial_state_rules=rules,
            transfers=[
              @core.RecordStateTransferSpec::new(
                current="a",
                next="a",
                trigger_record=@core.interaction_event_entity_name,
                target_id_path="payload.n",
                trigger_match~,
                host_match~,
                patch_fields~,
              ),
            ],
          ),
        ),
      ),
    ])
  }
  let patch = @core.FieldPatchSpec::new(property="m", expr=Scalar(scalar))
  let deps = [
    @core.DataDepSpec::new(
      "items",
      RecordDep(record_name="Item", attribute_query=["n"], match_exp=Some(exp)),
    ),
  ]
  let process = fn(
    trigger_match : @core.BoolExp?,
    settle_host_match : @core.BoolExp?,
    on_completed : Array[@core.FieldPatchSpec],
  ) {
    @core.SchemaModule::new("lc", entities=[plain], external_processes=[
      @core.ExternalProcessSpec::new(
        name="p",
        host_entity="Item",
        attempt_fence_property="fence",
        outbox_topic="p",
        trigger_match~,
        settle_host_match~,
        on_completed~,
      ),
    ])
  }
  [
    (
      "unique",
      @core.SchemaModule::new("lc", entities=[
        item(
          [@core.UniqueConstraint::new("u", ["n"], where_clause=Some(exp))],
          [],
          [],
        ),
      ]),
    ),
    (
      "index",
      @core.SchemaModule::new("lc", entities=[
        item([], [], [@core.IndexSpec::new("i", ["n"], where_clause=Some(exp))]),
      ]),
    ),
    (
      "view",
      @core.SchemaModule::new("lc", entities=[
        plain,
        @core.Entity::new(
          "View",
          filtered=Some(
            @core.FilteredEntitySpec::new(base_entity="Item", match_exp=exp),
          ),
        ),
      ]),
    ),
    (
      "view of links",
      @core.SchemaModule::new("lc", entities=[plain], relations=[
        @core.Relation::new(
          name=Some("Next"),
          source="Item",
          source_property="next",
          target="Item",
          target_property="before",
          cardinality=ManyToMany,
          properties=lc_n(),
        ),
        @core.Relation::new(
          name=Some("NextView"),
          source="Item",
          source_property="next_view",
          target="Item",
          target_property="before_view",
          cardinality=ManyToMany,
          filtered=Some(
            @core.FilteredRelationSpec::new(base_relation="Next", match_exp=exp),
          ),
        ),
      ]),
    ),
    ("condition", with_([lc_act("Act", conditions=Some(condition))], [])),
    (
      "conditions",
      with_(
        [
          lc_act(
            "Act",
            conditions=Some(
              {
                let mut conds = @core.Conditions::single(
                  @core.Condition::new("c", predicate=Some(@core.BoolExp::True)),
                )
                for _ in 0..<lc_levels(exp) {
                  conds = conds.not_()
                }
                conds
              },
            ),
          ),
        ],
        [],
      ),
    ),
    (
      "policy",
      with_(
        [
          lc_get(
            "Items",
            "Item",
            policy=Some(@core.DataPolicy::new(match_exp=Some(exp))),
          ),
        ],
        [],
      ),
    ),
    (
      "lock",
      with_(
        [
          lc_act(
            "Act",
            conditions=Some(
              @core.Conditions::single(
                @core.Condition::new(
                  "c",
                  predicate=Some(@core.BoolExp::True),
                  admission_snapshot=Some(
                    @core.AdmissionSnapshot::new([
                      @core.AdmissionLockMode::MatchLock(
                        record_name="Item",
                        match_exp=exp,
                        attribute_query=[],
                      ),
                    ]),
                  ),
                ),
              ),
            ),
          ),
        ],
        [],
      ),
    ),
    (
      "count",
      computed(
        Count(@core.CountSpec::new(record_name="Item", match_exp=Some(exp))),
      ),
    ),
    (
      "custom",
      computed(
        Custom(@core.CustomComputationSpec::new(name="c", data_deps=deps)),
      ),
    ),
    (
      "dictionary",
      computed(
        RealDictionary(
          @core.DictionaryComputationSpec::new(
            dictionary_name="many",
            callback_name="c",
            data_deps=deps,
          ),
        ),
      ),
    ),
    ("initial state", machine([(exp, "a")], None, None, [])),
    ("trigger", machine([], Some(exp), None, [])),
    ("host", machine([], None, Some(exp), [])),
    (
      "outbox",
      @core.SchemaModule::new("lc", entities=[plain], outboxes=[
        @core.OutboxSpec::new(
          name="o",
          topic="o",
          source_record="Item",
          match_exp=Some(exp),
        ),
      ]),
    ),
    (
      "due",
      @core.SchemaModule::new(
        "lc",
        entities=[plain],
        interactions=[lc_act("Act")],
        scheduled_triggers=[
          @core.ScheduledTriggerSpec::new(
            name="d",
            host_entity="Item",
            due_at_property="n",
            target_interaction=Some("Act"),
            match_exp=Some(exp),
          ),
        ],
      ),
    ),
    ("process", process(Some(exp), None, [])),
    ("settled", process(None, Some(exp), [])),
    (
      "check, expression",
      @core.SchemaModule::new("lc", entities=[
        item([], [@core.CheckConstraint::new("k", scalar.gte(scalar))], []),
      ]),
    ),
    ("patch, expression", machine([], None, None, [patch])),
  ]
}

///|
/// How many conditions `lc_nested_bool` has in one another.
fn lc_levels(exp : @core.BoolExp) -> Int32 {
  for exp = exp, levels = 0 {
    match exp {
      Not(inner) | And(_, inner) | Or(_, inner) => continue inner, levels + 1
      _ => break levels
    }
  }
}

///|
test "nested conditions: too many in a declaration are refused by the compiler" {
  let told = fn(module_ : @core.SchemaModule) {
    try {
      ignore(@core.Schema::compile([module_]))
      "taken"
    } catch {
      err => {
        let text = @debug.to_string(err)
        text[:if text.length() < 300 { text.length() } else { 300 }].to_owned()
      }
    }
  }
  // One is for the comparison that a check is.
  for place in lc_places(lc_nested_bool(32), lc_nested_scalar(98)) {
    assert_eq((place.0, told(place.1)), (place.0, "taken"))
  }
  for depth in [33, 100, 5000, 100000] {
    for place in lc_places(lc_nested_bool(depth), lc_nested_scalar(depth + 68)) {
      let (name, module_) = place
      let limit = if name.has_suffix("expression") { 100 } else { 32 }
      let told = told(module_)
      guard (told.contains("NestedTooDeep") && told.contains("limit=\{limit}")) ||
        (told.contains("NestedTooDeep") && told.contains("limit: \{limit}")) else {
        fail("\{depth} \{name}: \{told}")
      }
    }
  }
}

///|
/// The deepest that is taken, all of it at once: a view of a view, asked with a
/// query of its own, and expressions a check and a patch compute.
async test "nested conditions: what is taken is compiled and computed" {
  wtw_on_both("lc_taken", async fn(db, on) {
    let deep = lc_nested_bool(32)
    // What `lc_nested_scalar` gives for a number.
    let computed = fn(n : Int32, depth : Int32) {
      let mut value = n
      for i in 0..<depth {
        value = if i % 2 == 0 { value + 1 } else if n == i { 0 } else { value }
      }
      value
    }
    let view = fn(name : String, base : String, match_exp : @core.BoolExp) {
      @core.Entity::new(
        name,
        filtered=Some(
          @core.FilteredEntitySpec::new(base_entity=base, match_exp~),
        ),
      )
    }
    let schema = @core.Schema::compile([
      @core.SchemaModule::new(
        "lc",
        entities=[
          @core.Entity::new("Box", properties=lc_n()),
          @core.Entity::new(
            "Item",
            properties=[
              ..lc_n(),
              @core.Property::int("due", nullable=true),
              @core.Property::string("status", nullable=true),
              @core.Property::int("mark", nullable=true),
            ],
            check_constraints=[
              @core.CheckConstraint::new(
                "k",
                lc_nested_scalar(98).gte(@core.ScalarExpr::int(0L)),
              ),
            ],
          ),
          view("View", "Item", deep),
          view("Narrow", "View", deep),
          view("Narrower", "Narrow", deep),
        ],
        relations=[
          @core.Relation::new(
            name=Some("BoxItems"),
            source="Box",
            source_property="items",
            target="Item",
            target_property="boxes",
            cardinality=ManyToMany,
            properties=lc_n(),
          ),
        ],
        interactions=[
          lc_act("Fill"),
          @core.Interaction::public(
            name="Move",
            action=@core.Action::new("Move", kind=Custom("Move")),
            payload=Some(
              @core.Payload::new([@core.PayloadItem::new("id", Scalar(String))]),
            ),
          ),
        ],
        computation_bindings=[
          @core.ComputationBinding::new(
            target=Properties(record="Item", properties=["status", "mark"]),
            spec=RecordStateMachine(
              @core.RecordStateMachineSpec::new(
                state_property="status",
                owned_properties=["mark"],
                states=[@core.StateNodeSpec::new("a")],
                initial_state="a",
                transfers=[
                  @core.RecordStateTransferSpec::new(
                    current="a",
                    next="a",
                    trigger_record=@core.interaction_event_entity_name,
                    target_id_path="payload.id",
                    trigger_match=Some(
                      @core.BoolExp::atom(
                        "interaction_name",
                        @core.MatchOp::eq(Json::string("Move")),
                      ),
                    ),
                    patch_fields=[
                      @core.FieldPatchSpec::new(
                        property="mark",
                        expr=Scalar(lc_nested_scalar(100)),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    ])
    let rt = @axiom.new_managed_controller(schema, db)
    rt.setup()
    lc_fill(rt)
    rt.controller.register_action("Move", (_w, _ctx) => ())
    for n in [0, 1, 5, 188] {
      ignore(
        rt.dispatch(
          "Move",
          @runtime.InteractionContext::new(payload=Map([("id", lc_id(n))])),
        ),
      )
      let item = rt.controller.find_one("Item", Eq("id", lc_id(n))).unwrap()
      assert_eq(
        (on, n, item.get("mark")),
        (on, n, Some(Int(computed(n, 100).to_int64()))),
      )
    }
    let c = rt.controller
    let seen = lc_numbers(c.find_records("View"))
    let ask = lc_nested(30, false)
    assert_eq((on, c.count("View", match_exp=ask)), (on, 0L))
    assert_eq(
      (on, c.count("View", match_exp=Not(ask))),
      (on, seen.length().to_int64()),
    )
    // Those of a view and of what it is a view of are together what the
    // database goes into. More of them end nothing either.
    for name in ["Narrow", "Narrower"] {
      let told = lc_told(() => assert_eq(lc_numbers(c.find_records(name)), seen))
      assert_true(told == "taken" || told.contains("nested"))
    }
  })
}

///|
/// 16 from record to record is the most that is taken, whoever asks: an `EXISTS`
/// each for the database.
async test "nested conditions: how often from record to record" {
  wtw_on_both("lc_hops", async fn(db, on) {
    let rt = @axiom.new_managed_controller(lc_plain_schema(), db)
    rt.setup()
    lc_fill(rt)
    let same = [
      @core.KeyEquiJoinPair::new(source_property="n", host_property="n"),
    ]
    let ways : Array[(String, (@storage.MatchExp, Int32) -> @storage.MatchExp)] = [
      (
        "exists",
        (exp, _i) => {
          Exists(
            target_entity="Item",
            join_pairs=same,
            filter=And(Not(exp), Eq("n", Int(0L))),
          )
        },
      ),
      (
        "relation",
        (exp, i) => {
          RelationMatch(if i % 2 == 0 { "items" } else { "boxes" }, exp)
        },
      ),
      (
        "link",
        (exp, i) => {
          RelationLinkMatch(
            if i % 2 == 0 {
              "items"
            } else {
              "boxes"
            },
            Gte("n", Int(0L)),
            exp,
          )
        },
      ),
    ]
    for way in ways {
      let (name, around) = way
      for hops in [16, 17, 25] {
        let mut exp = @storage.MatchExp::Eq("n", Int(0L))
        for i in 0..<hops {
          exp = around(exp, i + hops + 1)
        }
        let told = lc_told(() => {
          ignore(rt.controller.count("Box", match_exp=exp))
        })
        if hops == 16 {
          assert_eq((on, name, hops, told), (on, name, hops, "taken"))
        } else {
          assert_true(told.contains("InvalidQuery"))
        }
      }
    }
  })
}

///|
async test "long conditions: a database with them is set up again" {
  lc_on_both("lc_again", [3, 100, 600], async fn(db, _on, count, shape) {
    let engine = @migration.MigrationEngine::new()
    let set_up = async fn(options) raise Error {
      let schema = lc_declared_schema(count, shape)
      let ctrl = @axiom.new_managed_controller(schema, db).controller
      @debug.to_string(engine.setup(ctrl, options~))
    }
    ignore(set_up(@migration.SetupMigrationOptions::install()))
    let again = set_up(@migration.SetupMigrationOptions::default())
    assert_true(again.contains("Exact"))
  })
}
