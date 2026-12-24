// An atomic write of an action is a change of a fact like any other: it has the
// events `update_fact` has for the same change, and what is computed from the
// column or the dictionary entry follows it in the same dispatch.
//
// Every case runs on SQLite and on PostgreSQL.

///|
/// `total` is the sum of `Acct.hits`, `worth` that of `Acct.money`, `hot` the
/// number of rows of the view `HotAcct`, `Team.size` the number of accounts of
/// a team, and `mirror` what `base` is.
fn aae_schema(serializable : Bool) -> @core.Schema raise Error {
  let zero = Some(@core.DefaultValueSpec::literal(Json::number(0.0)))
  let of_all = fn(name : String, spec : @core.ComputationSpec) {
    @core.ComputationBinding::new(
      id=Some(name),
      target=Global(name),
      spec~,
      requires_serializable=serializable,
    )
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "aae",
      entities=[
        @core.Entity::new("Team", properties=[
          @core.Property::int(
            "size",
            nullable=true,
            computation=Some(
              Count(
                @core.CountSpec::new(
                  record_name="AcctTeam",
                  property_name=Some("members"),
                ),
              ),
            ),
          ),
        ]),
        @core.Entity::new(
          "Acct",
          properties=[
            @core.Property::string("name"),
            @core.Property::int("hits", default_value=zero),
            @core.Property::decimal("money", precision=12, scale=2),
            @core.Property::float("ratio", nullable=true),
            @core.Property::string("token", nullable=true, sensitivity=Secret),
          ],
          check_constraints=[
            @core.CheckConstraint::new(
              "acct_hits_at_most",
              @core.ScalarExpr::lte(
                @core.ScalarExpr::col("hits"),
                @core.ScalarExpr::int(100L),
              ),
            ),
          ],
        ),
        @core.Entity::filtered(
          "HotAcct",
          base_entity="Acct",
          match_exp=@core.BoolExp::atom(
            "hits",
            @core.MatchOp::gte(Json::number(10.0)),
          ),
        ),
      ],
      relations=[
        @core.Relation::new(
          name=Some("AcctTeam"),
          source="Acct",
          source_property="team",
          target="Team",
          target_property="members",
          cardinality=ManyToOne,
        ),
      ],
      dictionaries=[
        @core.RealDictionary::new("total", Int),
        @core.RealDictionary::new("worth", Float),
        @core.RealDictionary::new("hot", Int),
        @core.RealDictionary::new("base", Int),
        @core.RealDictionary::new("mirror", Int),
      ],
      interactions=[
        @core.Interaction::public(
          name="Act",
          action=@core.Action::new("Act", kind=Custom("Act")),
          payload=Some(
            @core.Payload::new([@core.PayloadItem::new("which", Scalar(Int))]),
          ),
        ),
      ],
      computation_bindings=[
        of_all(
          "total",
          Summation(
            @core.SummationSpec::new(record_name="Acct", value_field="hits"),
          ),
        ),
        of_all(
          "worth",
          Summation(
            @core.SummationSpec::new(record_name="Acct", value_field="money"),
          ),
        ),
        of_all("hot", Count(@core.CountSpec::new(record_name="HotAcct"))),
        of_all(
          "mirror",
          RealDictionary(
            @core.DictionaryComputationSpec::new(
              dictionary_name="mirror",
              callback_name="mirror",
              data_deps=[
                @core.DataDepSpec::new(
                  "base",
                  DictionaryDep(dictionary_name="base"),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  ])
}

///|
fn aae_money(text : String) -> @driver.SqlValue raise Error {
  Decimal(@core.DecimalValue::from_string(text))
}

///|
fn aae_acct(
  id : String,
  hits : Int64,
) -> Map[String, @driver.SqlValue] raise Error {
  Map([
    ("id", rcl_text(id)),
    ("name", rcl_text(id)),
    ("hits", Int(hits)),
    ("money", aae_money("1.25")),
    ("token", rcl_text("token-of-" + id)),
    ("team", rcl_text("t1")),
  ])
}

///|
/// There are the teams `t1` and `t2`, and the accounts `a` with 3 hits and `b`
/// with 20, both of `t1`.
async fn aae_controller(
  driver : &@driver.DatabaseDriver,
  serializable~ : Bool = false,
) -> @runtime.Controller raise Error {
  let schema = aae_schema(serializable)
  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_dictionary_compute("mirror", (_ctx, deps) => {
    deps.get_value("base").unwrap_or(Null)
  })
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    registry=@computations.builtin_computation_registry(
      schema,
      callbacks=Some(cbs),
    ),
  )
  ctrl.setup()
  let tw = ctrl.test_writer(@test_support.TestCap::mint())
  for id in ["t1", "t2"] {
    ignore(tw.create_fact("Team", Map([("id", rcl_text(id))])))
  }
  ignore(tw.create_fact("Acct", aae_acct("a", 3L)))
  ignore(tw.create_fact("Acct", aae_acct("b", 20L)))
  ctrl
}

///|
async fn aae_act(
  ctrl : @runtime.Controller,
  write : async (@runtime.ActionWriteContext) -> Unit raise Error,
) -> @runtime.DispatchResult raise Error {
  ctrl.register_action("Act", async fn(w, _ctx) { write(w) })
  ctrl.dispatch("Act", @runtime.InteractionContext::new())
}

///|
fn aae_value(v : @driver.SqlValue?) -> String {
  match v {
    None => "none"
    Some(Null) => "null"
    Some(Int(n)) => n.to_string()
    Some(Float(f)) => f.to_string()
    Some(Decimal(d)) => d.to_string()
    Some(Text(s)) => s
    other => @debug.to_string(other)
  }
}

///|
/// What is stored, and what is computed beside what it would be if it were
/// computed now.
async fn aae_state(ctrl : @runtime.Controller) -> String raise Error {
  let accounts = ctrl.find_records("Acct")
  accounts.sort_by((x, y) => {
    aae_value(x.get("id")).lexical_compare(aae_value(y.get("id")))
  })
  let show = (name : String) => {
    accounts.map(r => aae_value(r.get(name))).join(",")
  }
  let mut total = 0L
  let mut hot = 0L
  for r in accounts {
    if r.get("hits") is Some(Int(n)) {
      total = total + n
      if n >= 10L {
        hot = hot + 1L
      }
    }
  }
  let sizes = []
  for id in ["t1", "t2"] {
    let team = ctrl.find_one("Team", Eq("id", rcl_text(id))).unwrap()
    let members = accounts.filter(r => r.get("team") == Some(rcl_text(id)))
    sizes.push("\{aae_value(team.get("size"))}(\{members.length()})")
  }
  let global = async fn(key : String) { aae_value(ctrl.get_global_value(key)) }
  [
    "hits \{show("hits")}",
    "total \{global("total")}(\{total})",
    "hot \{global("hot")}(\{hot})",
    "sizes " + sizes.join(","),
    "base \{global("base")}",
    "mirror \{global("mirror")}",
  ].join("; ")
}

///|
/// The events of a dispatch but that of the interaction itself.
fn aae_events(
  result : @runtime.DispatchResult,
) -> Array[@storage.RecordMutationEvent] {
  result.mutations.filter(ev => {
    ev.record_name != @core.interaction_event_entity_name
  })
}

///|
fn aae_column(property : String) -> @storage.AtomicTarget {
  RecordField(entity="Acct", record_id="a", property~)
}

///|
let aae_a : @storage.MatchExp = @storage.MatchExp::Eq(
  "id",
  @driver.SqlValue::Text("a"),
)

///|
/// `events` with the rows before the change cut to `columns`, and whether there
/// was more of them.
fn aae_cut(
  events : Array[@storage.RecordMutationEvent],
  columns : Array[String],
) -> (Array[@storage.RecordMutationEvent], Bool) {
  let mut more = false
  let cut = events.map(ev => {
    guard ev.old_record is Some(old) && ev.record_name == "Acct" else {
      return ev
    }
    let kept : Map[String, @driver.SqlValue] = Map([])
    for name in columns {
      if old.get(name) is Some(value) {
        kept[name] = value
      }
    }
    more = more || kept.length() < old.fields.length()
    @storage.RecordMutationEvent::new(
      kind=ev.kind,
      record_name=ev.record_name,
      record_id=ev.record_id,
      record=ev.record,
      old_record=Some(@storage.Record::new(fields=kept)),
      changed_keys=ev.changed_keys,
    )
  })
  (cut, more)
}

///|
/// Each change is made in three ways, each in a database of its own. All the
/// events are compared, those of the view, of the relation and of what is
/// computed among them. Of the row before, `update_fact` has the columns the
/// schema has a use for, and so has a compare-and-set; an increment has the
/// whole row, so there it is those columns that are compared.
async test "an atomic write of an action has the events update_fact has for the same change, and what is computed follows" {
  let changes : Array[
    (
      String,
      String,
      @driver.SqlValue,
      @driver.SqlValue,
      @driver.SqlValue?,
      String,
    ),
  ] = [
    (
      "a number",
      "hits",
      Int(3L),
      Int(8L),
      Some(Int(5L)),
      "hits 8,20; total 28(28); hot 1(1); sizes 2(2),0(0); base none; mirror null",
    ),
    (
      "into a view",
      "hits",
      Int(3L),
      Int(12L),
      Some(Int(9L)),
      "hits 12,20; total 32(32); hot 2(2); sizes 2(2),0(0); base none; mirror null",
    ),
    (
      "to what it is",
      "hits",
      Int(3L),
      Int(3L),
      Some(Int(0L)),
      "hits 3,20; total 23(23); hot 1(1); sizes 2(2),0(0); base none; mirror null",
    ),
    (
      "a decimal",
      "money",
      aae_money("1.25"),
      aae_money("3.75"),
      Some(aae_money("2.50")),
      "hits 3,20; total 23(23); hot 1(1); sizes 2(2),0(0); base none; mirror null",
    ),
    (
      "from null",
      "ratio",
      Null,
      Float(1.5),
      Some(Float(1.5)),
      "hits 3,20; total 23(23); hot 1(1); sizes 2(2),0(0); base none; mirror null",
    ),
    (
      "a link",
      "team",
      rcl_text("t1"),
      rcl_text("t2"),
      None,
      "hits 3,20; total 23(23); hot 1(1); sizes 1(1),1(1); base none; mirror null",
    ),
    (
      "a secret",
      "token",
      rcl_text("token-of-a"),
      rcl_text("another"),
      None,
      "hits 3,20; total 23(23); hot 1(1); sizes 2(2),0(0); base none; mirror null",
    ),
  ]
  for change in changes {
    let (name, property, from, to, delta, state) = change
    let run = async fn(
      whole_row_before : Bool,
      write : async (@runtime.ActionWriteContext) -> Unit raise Error,
    ) {
      rcl_on_both("aae_shape", async fn(driver) {
        let ctrl = aae_controller(driver)
        let mut events = aae_events(aae_act(ctrl, write))
        if whole_row_before {
          let used = ["id", property, "hits", "money", "team"]
          let (cut, more) = aae_cut(events, used)
          assert_true(more)
          events = cut
        }
        aae_state(ctrl) + "\n" + @debug.to_string(events)
      })
    }
    let ordinary = run(false, async fn(w) {
      ignore(w.update_fact("Acct", aae_a, Map([(property, to)])))
    })
    assert_eq(
      (name, ordinary.split("\n").to_array()[0].to_owned()),
      (name, state),
    )
    let compared = run(false, async fn(w) {
      assert_true(w.atomic_compare_and_set(aae_column(property), from, to))
    })
    assert_eq((name, compared), (name, ordinary))
    if delta is Some(delta) {
      let added = run(true, async fn(w) {
        assert_eq(w.atomic_increment(aae_column(property), delta), to)
      })
      assert_eq((name, added), (name, ordinary))
    }
  }
}

///|
/// Shown are the changes of the dictionary, then what is stored and computed.
async test "an atomic write of an action to a dictionary entry has the event of its change, and what reads the entry follows" {
  let actual = rcl_on_both("aae_entry", async fn(driver) {
    let ctrl = aae_controller(driver)
    let base = @storage.AtomicTarget::GlobalKey("base")
    let writes : Array[async (@runtime.ActionWriteContext) -> Unit raise Error] = [
      async fn(w) { ignore(w.atomic_increment(base, Int(5L))) },
      async fn(w) { ignore(w.atomic_increment(base, Int(2L))) },
      async fn(w) {
        assert_true(w.atomic_compare_and_set(base, Int(7L), Int(1L)))
      },
      async fn(w) { ignore(w.atomic_increment(base, Int(0L))) },
      async fn(w) {
        assert_true(w.atomic_compare_and_set(base, Int(1L), Int(1L)))
      },
      async fn(w) {
        ignore(w.atomic_increment(base, Int(10L)))
        assert_true(w.atomic_compare_and_set(base, Int(11L), Int(4L)))
      },
    ]
    let lines = []
    for write in writes {
      let result = aae_act(ctrl, write)
      let changes = aae_events(result).map(ev => {
        let value = (r : @storage.Record?) => {
          aae_value(r.bind(r => r.get("value")))
        }
        "\{@debug.to_string(ev.kind)} \{ev.record_id} \{value(ev.old_record)}->\{value(ev.record)}"
      })
      lines.push(
        changes.join(", ") +
        " | " +
        aae_value(ctrl.get_global_value("base")) +
        " " +
        aae_value(ctrl.get_global_value("mirror")),
      )
    }
    lines.join("\n")
  })
  assert_eq(
    actual,
    [
      "Create base none->5, Update mirror null->5 | 5 5", "Update base 5->7, Update mirror 5->7 | 7 7",
      "Update base 7->1, Update mirror 7->1 | 1 1", " | 1 1", " | 1 1", "Update base 1->11, Update base 11->4, Update mirror 1->4 | 4 4",
    ].join("\n"),
  )
  let first = rcl_on_both("aae_first", async fn(driver) {
    let ctrl = aae_controller(driver)
    let result = aae_act(ctrl, async fn(w) {
      let set = w.atomic_compare_and_set(
        GlobalKey("base"),
        Int(0L),
        Int(6L),
        default_value=Some(Int(0L)),
      )
      assert_true(set)
    })
    aae_events(result)
    .map(ev => "\{@debug.to_string(ev.kind)} \{ev.record_id}")
    .join(", ") +
    " | " +
    aae_state(ctrl)
  })
  assert_eq(
    first, "Create base, Update mirror | hits 3,20; total 23(23); hot 1(1); sizes 2(2),0(0); base 6; mirror 6",
  )
}

///|
/// A dictionary entry holds a value of any type. A number keeps what it has
/// when another kind of number is added; what is no number the database can add
/// to stays as it is.
async test "an atomic write of an action adds to the number a dictionary entry holds, or is refused" {
  let actual = rcl_on_both("aae_numbers", async fn(driver) {
    let ctrl = aae_controller(driver)
    let base = @storage.AtomicTarget::GlobalKey("base")
    let held : Array[@driver.SqlValue?] = [
      None,
      Some(Null),
      Some(Int(4L)),
      Some(Float(4.5)),
      Some(aae_money("4.50")),
      Some(rcl_text("4")),
      Some(Bool(true)),
      Some(Bytes(b"4")),
    ]
    let lines = []
    for value in held {
      for delta in ([Int(4L), Float(0.25)] : Array[@driver.SqlValue]) {
        ignore(
          driver.execute(
            "DELETE FROM \"_RealDictionary_\" WHERE \"key\" = 'base'",
            [],
          ),
        )
        if value is Some(value) {
          ignore(
            aae_act(ctrl, async fn(w) {
              assert_true(w.atomic_compare_and_set(base, Null, value))
            }),
          )
        }
        let told = Ref("")
        let result = aae_act(ctrl, async fn(w) {
          told.val = aae_value(Some(w.atomic_increment(base, delta))) catch {
            @runtime.RuntimeError::Storage(
              @storage.StorageError::InvalidRecord(message),
            ) => "refused \{message.contains("holds")}"
            err => @debug.to_string(err)
          }
        })
        let shown = (r : @storage.Record?) => {
          r.bind(r => r.get("value")).map_or("none", v => @debug.to_string(v))
        }
        let changes = aae_events(result).filter(ev => ev.record_id == "base")
        let changes = changes.map(ev => {
          "\{shown(ev.old_record)} -> \{shown(ev.record)}"
        })
        let now = ctrl.get_global_value("base")
        lines.push("\{told.val} [\{changes.join(", ")}] \{now == value}")
      }
    }
    lines.join("\n")
  })
  let refused = "refused true [] true"
  assert_eq(
    actual,
    [
      "4 [none -> Int(4)] false", "0.25 [none -> Float(0.25)] false", "4 [Null -> Int(4)] false",
      "0.25 [Null -> Float(0.25)] false", "8 [Int(4) -> Int(8)] false", "4.25 [Int(4) -> Float(4.25)] false",
      "8.5 [Float(4.5) -> Float(8.5)] false", "4.75 [Float(4.5) -> Float(4.75)] false",
      refused, refused, refused, refused, refused, refused, refused, refused,
    ].join("\n"),
  )
}

///|
async test "an atomic write of an action that does not set has no event" {
  let none = @storage.AtomicTarget::RecordField(
    entity="Acct",
    record_id="none",
    property="hits",
  )
  let tries : Array[(@storage.AtomicTarget, @driver.SqlValue, @driver.SqlValue)] = [
    (aae_column("hits"), Int(4L), Int(9L)),
    (aae_column("team"), rcl_text("t2"), rcl_text("t1")),
    (none, Int(3L), Int(9L)),
    (GlobalKey("base"), Int(4L), Int(9L)),
  ]
  let actual = rcl_on_both("aae_missed", async fn(driver) {
    let ctrl = aae_controller(driver)
    let before = aae_state(ctrl)
    let seen = []
    for item in tries {
      let (target, expected, next) = item
      let result = aae_act(ctrl, async fn(w) {
        assert_false(w.atomic_compare_and_set(target, expected, next))
      })
      seen.push(aae_events(result).length().to_string())
    }
    assert_eq(aae_state(ctrl), before)
    seen.join(" ")
  })
  assert_eq(actual, "0 0 0 0")
}

///|
/// The sums are kept by differences, so that an event too many or too few, or
/// one that tells a wrong old value, leaves them wrong. The events of the row
/// also follow one another: each begins with the hits the one before it left.
async test "an atomic write of an action and an update_fact of the same row are each counted once, in every order" {
  let set = (w : @runtime.ActionWriteContext, property, value) => {
    ignore(w.update_fact("Acct", aae_a, Map([(property, value)])))
  }
  let sequences : Array[
    (String, async (@runtime.ActionWriteContext) -> Unit raise Error, Int64?),
  ] = [
    (
      "add, then set",
      async fn(w) {
        ignore(w.atomic_increment(aae_column("hits"), Int(5L)))
        set(w, "hits", @driver.SqlValue::Int(50L))
      },
      Some(50L),
    ),
    (
      "set, then add",
      async fn(w) {
        set(w, "hits", @driver.SqlValue::Int(50L))
        ignore(w.atomic_increment(aae_column("hits"), Int(5L)))
      },
      Some(55L),
    ),
    (
      "add, then set another column",
      async fn(w) {
        ignore(w.atomic_increment(aae_column("hits"), Int(9L)))
        set(w, "name", rcl_text("n"))
      },
      Some(12L),
    ),
    (
      "set another column, then add",
      async fn(w) {
        set(w, "name", rcl_text("n"))
        ignore(w.atomic_increment(aae_column("hits"), Int(9L)))
      },
      Some(12L),
    ),
    (
      "add twice",
      async fn(w) {
        ignore(w.atomic_increment(aae_column("hits"), Int(4L)))
        ignore(w.atomic_increment(aae_column("hits"), Int(5L)))
      },
      Some(12L),
    ),
    (
      "into the view and out of it",
      async fn(w) {
        ignore(w.atomic_increment(aae_column("hits"), Int(9L)))
        set(w, "name", rcl_text("n"))
        assert_true(
          w.atomic_compare_and_set(aae_column("hits"), Int(12L), Int(1L)),
        )
      },
      Some(1L),
    ),
    (
      "some that do not set between",
      async fn(w) {
        assert_true(
          w.atomic_compare_and_set(aae_column("hits"), Int(3L), Int(6L)),
        )
        assert_false(
          w.atomic_compare_and_set(aae_column("hits"), Int(3L), Int(60L)),
        )
        set(w, "hits", @driver.SqlValue::Int(7L))
        assert_false(
          w.atomic_compare_and_set(aae_column("hits"), Int(6L), Int(60L)),
        )
        ignore(w.atomic_increment(aae_column("hits"), Int(1L)))
      },
      Some(8L),
    ),
    (
      "add, then delete",
      async fn(w) {
        ignore(w.atomic_increment(aae_column("hits"), Int(9L)))
        ignore(w.delete_fact("Acct", aae_a))
      },
      None,
    ),
    (
      "add, delete, create again and add",
      async fn(w) {
        ignore(w.atomic_increment(aae_column("hits"), Int(9L)))
        ignore(w.delete_fact("Acct", aae_a))
        ignore(w.create_fact("Acct", aae_acct("a", 1L)))
        ignore(w.atomic_increment(aae_column("hits"), Int(1L)))
      },
      Some(2L),
    ),
  ]
  for sequence in sequences {
    let (name, writes, hits) = sequence
    let actual = rcl_on_both("aae_order", async fn(driver) {
      let ctrl = aae_controller(driver)
      let result = aae_act(ctrl, writes)
      let mut now = "3"
      let mut follows = true
      for ev in aae_events(result) {
        if ev.record_name == "Acct" && ev.record_id == "a" {
          let old = ev.old_record.map_or("", r => aae_value(r.get("hits")))
          follows = follows && (ev.kind is Delete || old == now)
          now = match ev.kind {
            Delete => ""
            _ => ev.record.map_or("", r => aae_value(r.get("hits")))
          }
        }
      }
      "\{follows} \{now}; " + aae_state(ctrl)
    })
    let of_a = hits.unwrap_or(0L)
    let total = of_a + 20L
    let hot = if of_a >= 10L { 2 } else { 1 }
    let (left, stored, size) = match hits {
      Some(n) => (n.to_string(), "\{n},20", 2)
      None => ("", "20", 1)
    }
    assert_eq(
      (name, actual),
      (
        name,
        "true \{left}; hits \{stored}; total \{total}(\{total}); hot \{hot}(\{hot}); sizes \{size}(\{size}),0(0); base none; mirror null",
      ),
    )
  }
}

///|
/// A write that fails is none, and an action that fails has made none.
async test "an atomic write of an action that is taken back has no event" {
  let actual = rcl_on_both("aae_back", async fn(driver) {
    let ctrl = aae_controller(driver)
    let before = aae_state(ctrl)
    let failed = try {
      ignore(
        aae_act(ctrl, async fn(w) {
          ignore(w.atomic_increment(aae_column("hits"), Int(9L)))
          ignore(w.atomic_increment(GlobalKey("base"), Int(9L)))
          w.reject(code="no", message="no")
        }),
      )
      "committed"
    } catch {
      @runtime.RuntimeError::ActionRejected(code~, ..) => code
      err => @debug.to_string(err)
    }
    assert_eq(aae_state(ctrl), before)
    let refused = []
    let result = aae_act(ctrl, async fn(w) {
      let writes : Array[async () -> Unit raise Error] = [
        async fn() {
          ignore(w.update_fact("Acct", aae_a, Map([("hits", Int(101L))])))
        },
        async fn() { ignore(w.atomic_increment(aae_column("hits"), Int(98L))) },
        async fn() {
          ignore(
            w.atomic_compare_and_set(aae_column("hits"), Int(3L), Int(101L)),
          )
        },
      ]
      for write in writes {
        write() catch {
          err => {
            let told = @debug.to_string(err)
            refused.push(
              if told.contains("acct_hits_at_most") {
                "too many"
              } else {
                told
              },
            )
          }
        }
      }
      ignore(w.atomic_increment(aae_column("hits"), Int(1L)))
    })
    let of_a = aae_events(result).filter(ev => ev.record_name == "Acct")
    [failed, ..refused, of_a.length().to_string(), aae_state(ctrl)].join(" | ")
  })
  assert_eq(
    actual, "no | too many | too many | too many | 1 | hits 4,20; total 24(24); hot 1(1); sizes 2(2),0(0); base none; mirror null",
  )
}

///|
/// The value that is replaced, the one that is compared with and the one that
/// is written are known to be secret as those of an `update_fact` are.
async test "the secret values of an atomic write of an action are taken out of what the dispatch tells" {
  let actual = rcl_on_both("aae_secret", async fn(driver) {
    let ctrl = aae_controller(driver)
    let seen = []
    let tell = async fn(
      write : async (@runtime.ActionWriteContext) -> Unit raise Error,
    ) {
      let told = try {
        ignore(
          aae_act(ctrl, async fn(w) {
            write(w)
            w.reject(code="told", message="token-of-a, guessed-one, new-one")
          }),
        )
        "committed"
      } catch {
        @runtime.RuntimeError::ActionRejected(message~, ..) => message
        err => @debug.to_string(err)
      }
      seen.push(told)
    }
    let token = aae_column("token")
    tell(async fn(w) {
      ignore(
        w.update_fact("Acct", aae_a, Map([("token", rcl_text("new-one"))])),
      )
    })
    tell(async fn(w) {
      let set = w.atomic_compare_and_set(
        token,
        rcl_text("token-of-a"),
        rcl_text("new-one"),
      )
      assert_true(set)
    })
    tell(async fn(w) {
      let set = w.atomic_compare_and_set(
        token,
        rcl_text("guessed-one"),
        rcl_text("new-one"),
        default_value=Some(rcl_text("guessed-one")),
      )
      assert_false(set)
    })
    let result = aae_act(ctrl, async fn(w) {
      ignore(
        w.atomic_compare_and_set(
          token,
          rcl_text("token-of-a"),
          rcl_text("new-one"),
        ),
      )
    })
    let shown = @debug.to_string(result.mutations)
    seen.push(
      "\{aae_events(result).length()} \{shown.contains("token-of-a")} \{shown.contains("new-one")}",
    )
    seen.join("\n")
  })
  assert_eq(
    actual,
    [
      "[REDACTED], guessed-one, [REDACTED]", "[REDACTED], guessed-one, [REDACTED]",
      "token-of-a, [REDACTED], [REDACTED]", "1 false false",
    ].join("\n"),
  )
}

///|
/// A computation that needs serializable execution needs it of whatever changes
/// what it reads. An action may write anything, so the dispatch does not wait
/// to see what: it begins at that level.
async test "a dispatch whose action makes an atomic write runs at the isolation the computations need" {
  for serializable in [false, true] {
    let actual = rcl_on_both("aae_isolation", async fn(driver) {
      let ctrl = aae_controller(driver, serializable~)
      let within = Ref("")
      let result = aae_act(ctrl, async fn(w) {
        within.val = @debug.to_string(w.current_isolation())
        ignore(w.atomic_increment(aae_column("hits"), Int(9L)))
        ignore(w.atomic_increment(GlobalKey("base"), Int(9L)))
      })
      "\{within.val} \{result.attempts}; " + aae_state(ctrl)
    })
    let level = if serializable { "Serializable" } else { "ReadCommitted" }
    assert_eq(
      actual,
      "\{level} 1; hits 12,20; total 32(32); hot 2(2); sizes 2(2),0(0); base 9; mirror 9",
    )
  }
}

///|
/// Runs an action for each of `writes`, all at the same time, each keeping its
/// transaction open for a while after its write. Gives how often what `shown`
/// tells of a record has changed, and what it was from `start` on: each event
/// has to have found what another has left.
async fn aae_together(
  ctrl : @runtime.Controller,
  writes : Array[async (@runtime.ActionWriteContext) -> Unit raise Error],
  start : String,
  shown : (String, @storage.Record?) -> String?,
) -> Array[String] raise Error {
  let steps : Map[String, String] = Map([])
  let mut changes = 0
  ctrl.register_action("Act", async fn(w, context) {
    guard context.payload.get("which") is Some(Int(which)) else {
      fail("which write")
    }
    writes[which.to_int()](w)
    @async.sleep(20)
  })
  @async.with_task_group(group => {
    for i in 0..<writes.length() {
      group.spawn_bg(async fn() {
        let result = ctrl.dispatch(
          "Act",
          @runtime.InteractionContext::new(
            payload=Map([("which", Int(i.to_int64()))]),
          ),
          options=@runtime.DispatchOptions::new(max_retries=50),
        )
        for ev in aae_events(result) {
          if shown(ev.record_name + "." + ev.record_id, ev.old_record)
            is Some(old) &&
            shown(ev.record_name + "." + ev.record_id, ev.record) is Some(new) {
            steps[old] = new
            changes += 1
          }
        }
      })
    }
  })
  let seen = [start]
  while steps.get(seen[seen.length() - 1]) is Some(next) &&
        seen.length() <= changes {
    seen.push(next)
  }
  [changes.to_string(), ..seen]
}

///|
/// No change is lost, and the events tell what happened. An event whose row or
/// entry before the change was read without a lock would name an older one.
async test "atomic writes of dispatches that run at the same time are all counted, and each event has what it changed (PostgreSQL)" {
  for serializable in [false, true] {
    @driver.with_isolated_pg_db("aae_together", max_connections=8, async fn(
      pg,
    ) {
      let ctrl = aae_controller(pg, serializable~)
      let add : async (@runtime.ActionWriteContext) -> Unit raise Error = async fn(
        w,
      ) {
        ignore(w.atomic_increment(aae_column("hits"), Int(2L)))
      }
      let set = (
        property : String,
        from : @driver.SqlValue,
        to : @driver.SqlValue,
      ) => {
        async fn(w : @runtime.ActionWriteContext) -> Unit raise Error {
          assert_true(w.atomic_compare_and_set(aae_column(property), from, to))
        }
      }
      let of_row = aae_together(
        ctrl,
        [
          add,
          set("team", rcl_text("t1"), rcl_text("t2")),
          add,
          set("money", aae_money("1.25"), aae_money("7.00")),
          add,
        ],
        "3 t1 1.25",
        (record, row) => {
          guard record == "Acct.a" && row is Some(row) else { return None }
          let show = (name : String) => aae_value(row.get(name))
          Some("\{show("hits")} \{show("team")} \{show("money")}")
        },
      )
      // Which of them came first is not said.
      assert_eq(
        (of_row[0], of_row.length(), of_row[of_row.length() - 1]),
        ("5", 7, "9 t2 7.00"),
      )
      let add : async (@runtime.ActionWriteContext) -> Unit raise Error = async fn(
        w,
      ) {
        ignore(w.atomic_increment(GlobalKey("base"), Int(1L)))
      }
      let of_entry = aae_together(
        ctrl,
        [add, add, add, add, add, add],
        "none",
        (record, entry) => {
          guard record == "\{@storage.real_dictionary_table_name}.base" else {
            return None
          }
          Some(entry.map_or("none", entry => aae_value(entry.get("value"))))
        },
      )
      assert_eq(of_entry, ["6", "none", "1", "2", "3", "4", "5", "6"])
      assert_eq(
        aae_state(ctrl),
        "hits 9,20; total 29(29); hot 1(1); sizes 1(1),1(1); base 6; mirror 6",
      )
    })
  }
}
