// The inputs of a merged entity share a table, and a relation of the merged
// entity has one foreign key for the rows of all of them. Removing a link, or
// the record at its other end, changes the row that is linked to it only. What
// another row has in a column of its own stays too, also if it is the id of the
// same record.
//
// Every case runs on SQLite and on PostgreSQL.

///|
/// What the other row has: a column `q` of its own, or the same foreign key.
priv enum FkhOther {
  /// A property that applications write.
  Fact
  /// A property that a computation writes.
  Computed
  /// The relation `Rk` with `Peer`.
  Related
  /// A link of the same `Lk`, to a peer of its own.
  Shared
}

///|
priv struct FkhCase {
  label : String
  /// The entity `Lk` is on: `In2`, a view on it, a view on that view, or the
  /// merged `M`.
  relation_on : String
  /// The entity of the row that is linked by `Lk`.
  own : String
  /// The entity of the row that has the other column: `In1` or `In3`.
  other : String
  holds : FkhOther
  /// Whether a computation makes the links of `Lk`.
  computed : Bool
  /// The peer has the links of `Lk` (1:n); else the host has one (1:1).
  one_to_many : Bool
  /// The target of `Lk` lives and dies with the source.
  reliance : Bool
}

///|
fn fkh_schema(c : FkhCase) -> @core.Schema raise @core.SchemaError {
  let kind = fn() { @core.Property::string("kind", nullable=true) }
  let input = fn(name : String) {
    @core.Entity::new(
      name,
      properties=if name == c.other && c.holds is (Fact | Computed) {
        [kind(), @core.Property::string("q", nullable=true)]
      } else {
        [kind()]
      },
    )
  }
  let custom = fn(id : String, target : @core.BindingTarget) {
    @core.ComputationBinding::new(
      id=Some(id),
      target~,
      spec=@core.ComputationSpec::Custom(
        @core.CustomComputationSpec::new(name=id, event_deps=[
          @core.EventDepSpec::new(
            id + "_on_step",
            "Step",
            mutation_type=@core.MutationEventKind::Create,
          ),
        ]),
      ),
    )
  }
  let view = fn(name : String, base : String) {
    @core.Entity::filtered(
      name,
      base_entity=base,
      match_exp=@core.BoolExp::atom(
        "kind",
        @core.MatchOp::eq(Json::string("a")),
      ),
    )
  }
  let relations = [
    if c.one_to_many {
      @core.Relation::new(
        name=Some("Lk"),
        source="Peer",
        source_property="hosts",
        target=c.relation_on,
        target_property="p",
        cardinality=@core.Cardinality::OneToMany,
        is_target_reliance=c.reliance,
      )
    } else {
      @core.Relation::new(
        name=Some("Lk"),
        source=c.relation_on,
        source_property="p",
        target="Peer",
        target_property="host",
        cardinality=@core.Cardinality::OneToOne,
        is_target_reliance=c.reliance,
      )
    },
  ]
  let bindings = []
  if c.computed {
    bindings.push(custom("links", @core.BindingTarget::Relation("Lk")))
  }
  match c.holds {
    Fact | Shared => ()
    Computed =>
      bindings.push(
        custom(
          "value",
          @core.BindingTarget::Property(record=c.other, property="q"),
        ),
      )
    Related =>
      relations.push(
        @core.Relation::new(
          name=Some("Rk"),
          source=c.other,
          source_property="q",
          target="Peer",
          target_property="others",
          cardinality=@core.Cardinality::ManyToOne,
        ),
      )
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "fkh",
      entities=[
        @core.Entity::new("Step", properties=[
          @core.Property::string("does"),
          @core.Property::string("host"),
          @core.Property::string("peer"),
        ]),
        @core.Entity::new("Peer", properties=[
          @core.Property::string("label", nullable=true),
        ]),
        input("In1"),
        input("In2"),
        input("In3"),
        view("V2", "In2"),
        view("VV2", "V2"),
        @core.Entity::merged("M", input_entities=["In1", "In2"], common_properties=[
          kind(),
        ]),
        @core.Entity::merged("MM", input_entities=["M", "In3"], common_properties=[
          kind(),
        ]),
      ],
      relations~,
      computation_bindings=bindings,
    ),
  ])
}

///|
/// Links the row `own` by `Lk` to a peer, gives the row `other` the same value
/// in its column `q`, does `act`, and returns what is left of the two rows and
/// of the peers. If `Lk` is what the other row has, or one of two relations is
/// 1:1, `other` has a peer of its own.
async fn fkh_run(
  driver : &@driver.DatabaseDriver,
  c : FkhCase,
  act : String,
) -> String raise Error {
  let schema = fkh_schema(c)
  let get = fn(event : @storage.RecordMutationEvent, name : String) {
    event.record
    .bind(r => r.get(name))
    .bind(@driver.SqlValue::as_text)
    .unwrap_or("")
  }
  let ends = fn(host : String, peer : String) {
    if c.one_to_many {
      (peer, host)
    } else {
      (host, peer)
    }
  }
  let end = fn(link : @storage.Record, name : String) {
    link.get(name).bind(@driver.SqlValue::as_text).unwrap_or("")
  }
  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_custom_handlers(
    "links",
    @computations.CustomComputationHandlers::new(
      compute_full=Some(fn(_ctx, _hid, _deps) {
        @runtime.ComputationOutput::Skip
      }),
      apply_event=Some(async fn(
        ctx,
        event,
        _hid,
        _current,
      ) -> @runtime.ComputationOutput raise @runtime.RuntimeError {
        let (source, target) = ends(get(event, "host"), get(event, "peer"))
        match get(event, "does") {
          "link" => {
            let _ = ctx.create_owned_relation("Lk", source, target, [])
          }
          "unlink" => {
            let _ = ctx.delete_owned_relation("Lk", source, target, [])
          }
          "unlink all" =>
            for link in ctx.find_relations("Lk") {
              let _ = ctx.delete_owned_relation(
                "Lk",
                end(link, "source_id"),
                end(link, "target_id"),
                [],
              )
            }
          _ => ()
        }
        @runtime.ComputationOutput::Skip
      }),
    ),
  )
  cbs.register_custom_handlers(
    "value",
    @computations.CustomComputationHandlers::new(
      compute_full=Some(fn(_ctx, _hid, _deps) {
        @runtime.ComputationOutput::Skip
      }),
      resolve_target_ids=Some(fn(_ctx, event) { [get(event, "host")] }),
      apply_event=Some(fn(_ctx, event, _hid, _current) {
        if get(event, "does") == "value" {
          @runtime.ComputationOutput::Value(
            @driver.SqlValue::Text(get(event, "peer")),
          )
        } else {
          @runtime.ComputationOutput::Skip
        }
      }),
    ),
  )
  let ctrl = @computations.new_controller(schema, driver, callbacks=Some(cbs))
  ctrl.setup()
  let tw = ctrl.test_writer(@test_support.TestCap::mint())
  let by_id = fn(id : String) {
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text(id))
  }
  let create = async fn(record : String) raise Error {
    let fields = if record == "Peer" {
      Map([])
    } else {
      Map([("kind", @driver.SqlValue::Text("a"))])
    }
    tw.create_fact(record, fields).id().unwrap_or("")
  }
  let step = async fn(does : String, host : String, peer : String) raise Error {
    let _ = tw.create_fact(
      "Step",
      Map([
        ("does", @driver.SqlValue::Text(does)),
        ("host", @driver.SqlValue::Text(host)),
        ("peer", @driver.SqlValue::Text(peer)),
      ]),
    )
  }
  let peer = create("Peer")
  let own = create(c.own)
  let other = create(c.other)
  let (source, target) = ends(own, peer)
  if c.computed {
    step("link", own, peer)
  } else {
    let _ = tw.create_relation("Lk", source, target)
  }
  let related = if c.holds is Shared || (c.holds is Related && !c.one_to_many) {
    create("Peer")
  } else {
    peer
  }
  match c.holds {
    Fact => {
      let _ = tw.update_fact(
        c.other,
        by_id(other),
        Map([("q", @driver.SqlValue::Text(peer))]),
      )
    }
    Computed => step("value", other, peer)
    Related => {
      let _ = tw.create_relation("Rk", other, related)
    }
    Shared =>
      if c.computed {
        step("link", other, related)
      } else {
        let (source, target) = ends(other, related)
        let _ = tw.create_relation("Lk", source, target)
      }
  }
  if act.has_prefix("leave the view") {
    let _ = tw.update_fact(
      c.own,
      by_id(own),
      Map([("kind", @driver.SqlValue::Text("b"))]),
    )
  }
  match act {
    "delete the peer" | "leave the view, delete the peer" => {
      let _ = tw.delete_fact("Peer", by_id(peer))
    }
    "delete the other row" => {
      let _ = tw.delete_fact(c.other, by_id(other))
    }
    "delete the own row" => {
      let _ = tw.delete_fact(c.own, by_id(own))
    }
    "unlink the own row" | "unlink the other row" => {
      let row = if act == "unlink the own row" { own } else { other }
      if c.computed {
        step("unlink", row, peer)
      } else {
        let (source, target) = ends(row, peer)
        let _ = tw.delete_relation("Lk", source, target)
      }
    }
    _ =>
      if c.computed {
        step("unlink all", "", "")
      } else {
        for link in ctrl.find_relations("Lk") {
          let _ = tw.delete_relation(
            "Lk",
            end(link, "source_id"),
            end(link, "target_id"),
          )
        }
      }
  }
  let row = async fn(
    record : String,
    id : String,
    column : String,
  ) raise Error {
    let rows = ctrl.find_records(record, match_exp=by_id(id))
    if rows.is_empty() {
      "gone"
    } else {
      match rows[0].get(column) {
        Some(Text(s)) =>
          if s == peer {
            "the peer"
          } else if s == related {
            "its peer"
          } else {
            s
          }
        _ => "nothing"
      }
    }
  }
  let peers = ctrl.find_records("Peer").length()
  let of_other = if c.holds is Shared { "p" } else { "q" }
  "own \{row(c.own, own, "p")}, other \{row(c.other, other, of_other)}, \{peers} peer"
}

///|
async fn fkh_check(
  cases : Array[(FkhCase, Array[(String, String)])],
) -> Unit raise Error {
  let actual : Array[String] = []
  let expected : Array[String] = []
  for on_sqlite in [true, false] {
    let on = if on_sqlite { "sqlite" } else { "postgres" }
    for entry in cases {
      let (c, acts) = entry
      for pair in acts {
        let (act, outcome) = pair
        let run = async fn(driver : &@driver.DatabaseDriver) {
          fkh_run(driver, c, act) catch {
            err =>
              "failed: " +
              @debug.to_string(err)
              .split("\n")
              .map(line => line.trim().to_owned())
              .join(" ")
          }
        }
        let got = if on_sqlite {
          let sqlite : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
          let got = run(sqlite)
          sqlite.close()
          got
        } else {
          @driver.with_isolated_pg_db("fkh", async fn(pg) { run(pg) })
        }
        actual.push("\{c.label}, \{act}, \{on}: " + got)
        expected.push("\{c.label}, \{act}, \{on}: " + outcome)
      }
    }
    assert_eq(actual.join("\n"), expected.join("\n"))
  }
}

///|
fn fkh_case(
  label : String,
  holds : FkhOther,
  relation_on~ : String = "In2",
  own~ : String = "In2",
  other~ : String = "In1",
  computed~ : Bool = false,
  one_to_many~ : Bool = true,
  reliance~ : Bool = false,
) -> FkhCase {
  { label, relation_on, own, other, holds, computed, one_to_many, reliance, }
}

///|
async test "foreign key host rows: removing a link leaves the rows of the other inputs" {
  let acts = [
    ("unlink the other row", "own the peer, other the peer, 1 peer"),
    ("unlink all", "own nothing, other the peer, 1 peer"),
  ]
  fkh_check([
    (fkh_case("computed links, fact", Fact, computed=true), acts),
    (fkh_case("plain links, computed value", Computed), acts),
    (fkh_case("computed links, relation", Related, computed=true), acts),
    (
      fkh_case(
        "computed 1:1 links, fact",
        Fact,
        computed=true,
        one_to_many=false,
      ),
      acts,
    ),
    (
      fkh_case("on a view, fact", Fact, relation_on="V2", computed=true),
      [
        ..acts,
        ("leave the view, unlink all", "own nothing, other the peer, 1 peer"),
      ],
    ),
    (
      fkh_case(
        "on a view of a view, fact",
        Fact,
        relation_on="VV2",
        computed=true,
      ),
      acts,
    ),
    (
      fkh_case(
        "on a merged input, fact",
        Fact,
        relation_on="M",
        own="In1",
        other="In3",
        computed=true,
      ),
      acts,
    ),
  ])
}

///|
async test "foreign key host rows: deleting a record leaves the rows of the other inputs" {
  fkh_check([
    (
      fkh_case("reliance, relation", Related, reliance=true),
      [("delete the peer", "own gone, other nothing, 0 peer")],
    ),
    (
      fkh_case("reliance, fact", Fact, reliance=true),
      [("delete the peer", "own gone, other the peer, 0 peer")],
    ),
    (
      fkh_case("reliance, computed value", Computed, reliance=true),
      [("delete the peer", "own gone, other the peer, 0 peer")],
    ),
    (
      fkh_case("no reliance, relation", Related),
      [("delete the peer", "own nothing, other nothing, 0 peer")],
    ),
    (
      fkh_case("no reliance, fact", Fact),
      [("delete the peer", "own nothing, other the peer, 0 peer")],
    ),
    (
      fkh_case("no reliance, computed value", Computed),
      [("delete the peer", "own nothing, other the peer, 0 peer")],
    ),
    (
      fkh_case(
        "1:1 reliance, relation",
        Related,
        one_to_many=false,
        reliance=true,
      ),
      [
        ("delete the other row", "own the peer, other gone, 2 peer"),
        ("delete the own row", "own gone, other its peer, 1 peer"),
      ],
    ),
    (
      fkh_case("1:1 reliance, fact", Fact, one_to_many=false, reliance=true),
      [
        ("delete the other row", "own the peer, other gone, 1 peer"),
        ("delete the own row", "own gone, other the peer, 0 peer"),
      ],
    ),
    (
      fkh_case("on a view, fact", Fact, relation_on="V2"),
      [
        (
          "leave the view, delete the peer", "own nothing, other the peer, 0 peer",
        ),
      ],
    ),
    (
      fkh_case(
        "reliance on a view of a view, fact",
        Fact,
        relation_on="VV2",
        reliance=true,
      ),
      [("delete the peer", "own gone, other the peer, 0 peer")],
    ),
    (
      fkh_case(
        "reliance on a merged input, fact",
        Fact,
        relation_on="M",
        own="In1",
        other="In3",
        reliance=true,
      ),
      [("delete the peer", "own gone, other the peer, 0 peer")],
    ),
  ])
}

///|
/// Replaces the hosts `Peer` has by `Lk`, in which it names none or the row of
/// `In2`, through the storage alone: no runtime entry point does.
async test "foreign key host rows: replacing the links of a record leaves the rows of the other inputs" {
  for one_to_many in [true, false] {
    let schema = fkh_schema(
      fkh_case("replace", Fact, one_to_many~, computed=false),
    )
    let run = async fn(driver : &@driver.DatabaseDriver) raise Error {
      let storage = @storage.ERStorage::new(schema, driver.dialect())
      storage.setup(driver)
      let create = async fn(
        entity : String,
        fields : Map[String, @driver.SqlValue],
      ) raise Error {
        storage
        .create(@kernel.Cap::mint(), driver, entity, fields, [])
        .id()
        .unwrap_or("")
      }
      let peer = create("Peer", Map([]))
      let own = create("In2", Map([]))
      let other = create("In1", Map([("q", @driver.SqlValue::Text(peer))]))
      let ops = if one_to_many {
        [("hosts", @storage.RelationWriteOp::Unlink)]
      } else {
        [("host", @storage.RelationWriteOp::LinkId(id=own, properties=Map([])))]
      }
      let _ = storage.update_with_relations(
        @kernel.Cap::mint(),
        driver,
        "Peer",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(peer)),
        @storage.WriteWithRelations::new(relations=Map(ops)),
        [],
      )
      let rows = storage.find(
        driver,
        "In1",
        match_exp=@storage.MatchExp::Eq("id", @driver.SqlValue::Text(other)),
      )
      rows[0].get("q") == Some(@driver.SqlValue::Text(peer))
    }
    let sqlite : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
    assert_true(run(sqlite))
    sqlite.close()
    assert_true(@driver.with_isolated_pg_db("fkh", async fn(pg) { run(pg) }))
  }
}

///|
/// The two rows are of two inputs and have one foreign key: a relation of what
/// both are merged into.
async test "foreign key host rows: a link of one input leaves the links of the others" {
  let cases = []
  for on in [("M", "In1"), ("MM", "In3")] {
    for one_to_many in [true, false] {
      for computed in [false, true] {
        for reliance in [false, true] {
          let peer_gone = if reliance && one_to_many {
            "gone"
          } else {
            "nothing"
          }
          let peers = if reliance && !one_to_many { 1 } else { 2 }
          let acts = [
            // It is linked to another peer
            ("unlink the other row", "own the peer, other its peer, 2 peer"),
            ("unlink the own row", "own nothing, other its peer, 2 peer"),
            ("delete the peer", "own \{peer_gone}, other its peer, 1 peer"),
            ("delete the own row", "own gone, other its peer, \{peers} peer"),
          ]
          cases.push(
            (
              fkh_case(
                "on \{on.0}, 1:n \{one_to_many}, computed \{computed}, reliance \{reliance}",
                Shared,
                relation_on=on.0,
                other=on.1,
                one_to_many~,
                computed~,
                reliance~,
              ),
              acts,
            ),
          )
        }
      }
    }
  }
  fkh_check(cases)
}
