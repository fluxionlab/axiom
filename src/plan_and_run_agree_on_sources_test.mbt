// A computation that has to run at `Serializable` is not run for the event row of an interaction
// the plan does not have reach it. That must not show in what it computes: the same schema and the
// same operations give the same values whether its computations are declared so or not.

///|
priv struct SvpRandom {
  mut s : UInt64
}

///|
fn SvpRandom::n(self : SvpRandom, k : Int32) -> Int32 {
  self.s = self.s * 6364136223846793005UL + 1442695040888963407UL
  ((self.s >> 33) % k.to_int64().reinterpret_as_uint64()).to_int()
}

///|
fn[T] SvpRandom::pick(self : SvpRandom, a : Array[T]) -> T {
  a[self.n(a.length())]
}

///|
fn SvpRandom::p(self : SvpRandom, pct : Int32) -> Bool {
  self.n(100) < pct
}

///|
let svp_ie : String = "_InteractionEvent_"

///|
fn svp_atom(r : SvpRandom) -> @core.BoolExp {
  let names = ["a", "b", "c", "d", "e", "src", "zz"]
  let j = fn(s : String) { Json::string(s) }
  match r.n(10) {
    0 | 1 | 2 | 3 =>
      @core.BoolExp::atom(
        "interaction_name",
        @core.MatchOp::eq(j(r.pick(names))),
      )
    4 | 5 => {
      let x = r.pick(names)
      let y = r.pick(names)
      @core.BoolExp::atom("interaction_name", @core.MatchOp::in_([j(x), j(y)]))
    }
    6 =>
      @core.BoolExp::atom(
        "interaction_name",
        @core.MatchOp::ne(j(r.pick(names))),
      )
    7 => {
      let x = r.pick(names)
      @core.BoolExp::atom("interaction_name", @core.MatchOp::not_in([j(x)]))
    }
    _ =>
      @core.BoolExp::atom("user_id", @core.MatchOp::eq(j(r.pick(["u1", "u2"]))))
  }
}

///|
fn svp_cond(r : SvpRandom, depth : Int32) -> @core.BoolExp {
  if depth == 0 || r.p(50) {
    return svp_atom(r)
  }
  match r.n(3) {
    0 => {
      let a = svp_cond(r, depth - 1)
      let b = svp_cond(r, depth - 1)
      @core.BoolExp::and_(a, b)
    }
    1 => {
      let a = svp_cond(r, depth - 1)
      let b = svp_cond(r, depth - 1)
      @core.BoolExp::or_(a, b)
    }
    _ => @core.BoolExp::not_(svp_cond(r, depth - 1))
  }
}

///|
/// a record that can be depended on, and whether it has the columns of an event
fn svp_rec(r : SvpRandom) -> (String, Bool) {
  r.pick([
    (svp_ie, true),
    (svp_ie, true),
    ("Ev", true),
    ("Ev", true),
    ("Ev2", true),
    ("F", true),
    ("FF", true),
    ("M", true),
    ("FM", true),
    ("Item", false),
    ("V", false),
    ("Host", false),
  ])
}

///|
/// What the dependencies of a computation are drawn from.
priv struct SvpWays {
  /// Properties, most of them of a record they name.
  properties : Bool
  /// Paths that lead over a relation, from its own rows or from those of its ends.
  relations : Bool
  /// Columns of the event rows are computed too.
  events : Bool
}

///|
/// A dependency over a relation. `owner` is the record computed for.
fn svp_over_relation(
  r : SvpRandom,
  owner : String?,
  desc : StringBuilder,
) -> @core.DataDepKind {
  let paths = [
    "HostEv.target.user_id", "HostEv.source.name", "HostEv.target.interaction_name",
    "HostItem.target.code", "HostItem.source.name", "Ev.hosts.name", "Host.evs.user_id",
    "Item.host.name", "Host.items.code",
  ]
  match owner {
    Some("Host") => paths.append(["evs.user_id", "items.code", "evs.&.id"])
    Some("Item") => paths.append(["host.name", "host.evs.user_id"])
    _ => ()
  }
  if r.p(60) {
    let path = r.pick(paths)
    desc.write_string(" prop \{path}")
    return PropertyDep(property_path=path)
  }
  let (record, query, on) = r.pick([
    ("HostEv", ["target.user_id"], "target.interaction_name"),
    ("HostEv", ["source.name"], "target.user_id"),
    ("HostItem", ["target.code"], "source.name"),
    ("Host", ["evs.user_id"], "name"),
  ])
  let match_exp = if r.p(60) {
    let value = r.pick(["c", "d", "u1", "h1"])
    Some(@core.BoolExp::atom(on, @core.MatchOp::eq(Json::string(value))))
  } else {
    None
  }
  desc.write_string(
    " rec \{record}[\{query.join(",")}] if \{@debug.to_string(match_exp)}",
  )
  RecordDep(
    record_name=record,
    attribute_query=ReadOnlyArray::from_array(query),
    match_exp~,
  )
}

///|
fn svp_deps(
  r : SvpRandom,
  upto : Int32,
  ways : SvpWays,
  owner : String?,
  desc : StringBuilder,
) -> Array[@core.DataDepSpec] {
  let out : Array[@core.DataDepSpec] = []
  let n = 1 + r.n(2)
  for i in 0..<n {
    if ways.relations && r.p(50) {
      out.push(
        @core.DataDepSpec::new("d\{i}", svp_over_relation(r, owner, desc)),
      )
      continue
    }
    let k = r.n(10)
    let dep : @core.DataDepKind = if k < 2 && upto > 0 {
      let j = r.n(upto)
      desc.write_string(" dict g\{j}")
      DictionaryDep(dictionary_name="g\{j}")
    } else if k < 4 && ways.properties {
      let (rec, ev) = svp_rec(r)
      let path = rec +
        (if ev {
          ".user_id"
        } else if rec == "Host" {
          ".name"
        } else {
          ".code"
        })
      desc.write_string(" prop \{path}")
      PropertyDep(property_path=path)
    } else {
      let (rec, ev) = svp_rec(r)
      let m = if ev && r.p(65) { Some(svp_cond(r, 2)) } else { None }
      let aq = if r.p(50) {
        []
      } else if ev {
        ["user_id"]
      } else if rec == "Host" {
        ["name"]
      } else {
        ["code"]
      }
      desc.write_string(
        " rec \{rec}[\{aq.join(",")}]" +
        (match m {
          Some(m) => " if \{@debug.to_string(m)}"
          None => ""
        }),
      )
      RecordDep(
        record_name=rec,
        attribute_query=ReadOnlyArray::from_array(aq),
        match_exp=m,
      )
    }
    out.push(@core.DataDepSpec::new("d\{i}", dep))
  }
  out
}

///|
/// Computes a column of the event rows of `Ev`.
fn svp_of_event_row(
  r : SvpRandom,
  ways : SvpWays,
  desc : StringBuilder,
) -> @core.ComputationSpec {
  let same_user = Some(
    @core.JoinKeySpec::KeyEquiJoin(pairs=[
      @core.KeyEquiJoinPair::new(
        host_property="user_id",
        source_property="user_id",
      ),
    ]),
  )
  match r.n(5) {
    0 => {
      let target = r.pick(["Item", "Ev2"])
      desc.write_string("lookup \{target}")
      Lookup(
        @core.LookupSpec::new(
          pointer_property="user_id",
          target_entity=target,
          target_key=if target == "Item" { "code" } else { "user_id" },
          projections=[
            @core.LookupProjectionField::new(
              host_property="out",
              target_property=if target == "Item" {
                "qty"
              } else {
                "created_at"
              },
            ),
          ],
        ),
      )
    }
    1 => {
      let m = if r.p(70) { Some(svp_cond(r, 2)) } else { None }
      let record = r.pick(["Ev", "Ev2"])
      desc.write_string("max \{record} \{@debug.to_string(m)}")
      Max(
        @core.MaxSpec::new(
          record_name=record,
          value_field="created_at",
          match_exp=m,
          join_key=same_user,
        ),
      )
    }
    2 => {
      desc.write_string("count hosts")
      Count(
        @core.CountSpec::new(record_name="Host", property_name=Some("hosts")),
      )
    }
    _ => {
      desc.write_string("custom")
      Custom(
        @core.CustomComputationSpec::new(
          name="cbev",
          data_deps=svp_deps(r, 0, ways, Some("Ev"), desc),
        ),
      )
    }
  }
}

///|
fn svp_sum(deps : @computations.ResolvedDataDeps) -> Int64 {
  let mut n = 0L
  for k in deps.keys() {
    match deps.get(k) {
      Some(Records(rs)) => n += rs.length().to_int64()
      Some(PropertyValues(values~, ..)) =>
        n += values.length().to_int64() * 100L
      Some(Value(Some(Int(v)))) => n += v * 3L
      _ => ()
    }
  }
  n
}

///|
/// What the values are after each step. Without `declared`, no computation is declared to need
/// `Serializable`; what is drawn is the same.
async fn svp_run(
  seed : Int32,
  ways : SvpWays,
  declared : Bool,
) -> (String, Array[String]) {
  let steps : Array[String] = []
  let r : SvpRandom = {
    s: seed.to_int64().reinterpret_as_uint64() * 11400714819323198485UL + 7UL,
  }
  let _ = r.n(3)
  let desc = StringBuilder()
  try {
    let evcols = fn() {
      [
        @core.Property::string("interaction_name"),
        @core.Property::string("user_id", nullable=true),
        @core.Property::string("payload_json", nullable=true),
        @core.Property::int("created_at", nullable=true),
      ]
    }
    let fcond = svp_cond(r, 1)
    let ffcond = svp_cond(r, 1)
    let fmcond = svp_cond(r, 1)
    let fbase = r.pick(["Ev", "Ev2", "Ev"])
    desc.write_string(
      "F(\{fbase}) if \{@debug.to_string(fcond)}; FF if \{@debug.to_string(ffcond)}; FM if \{@debug.to_string(fmcond)}",
    )
    let entities = [
      @core.Entity::new("Note", properties=[
        @core.Property::string("text", nullable=true),
      ]),
      @core.Entity::new("Item", properties=[
        @core.Property::string("code", nullable=true),
        @core.Property::int("qty", nullable=true),
        @core.Property::int("out", nullable=true),
      ]),
      @core.Entity::new("Host", properties=[
        @core.Property::string("name", nullable=true),
        @core.Property::int("p0", nullable=true),
        @core.Property::int("p1", nullable=true),
      ]),
      @core.Entity::new("D", properties=[
        @core.Property::string("k", nullable=true),
      ]),
      @core.Entity::new("K", properties=[
        @core.Property::string("k"),
        @core.Property::int("n", nullable=true),
      ]),
      @core.Entity::new(
        "Ev",
        properties=[
          ..evcols(),
          ..if ways.events {
            [@core.Property::int("out", nullable=true)]
          } else {
            []
          },
        ],
      ),
      @core.Entity::new("Ev2", properties=evcols()),
      @core.Entity::filtered("F", base_entity=fbase, match_exp=fcond),
      @core.Entity::filtered("FF", base_entity="F", match_exp=ffcond),
      @core.Entity::filtered(
        "V",
        base_entity="Item",
        match_exp=@core.BoolExp::atom(
          "qty",
          @core.MatchOp::gt(Json::number(1.0)),
        ),
      ),
      @core.Entity::merged("M", input_entities=["Ev", "Ev2"], common_properties=[
        @core.Property::string("interaction_name"),
        @core.Property::string("user_id", nullable=true),
      ]),
      @core.Entity::filtered("FM", base_entity="M", match_exp=fmcond),
    ]
    let evof : Map[String, String] = Map([
      ("a", svp_ie),
      ("b", svp_ie),
      ("c", "Ev"),
      ("d", "Ev"),
      ("e", "Ev2"),
    ])
    let handler : Map[String, Int32] = Map([])
    let interactions : Array[@core.Interaction] = []
    for name in ["a", "b", "c", "d", "e"] {
      let h = r.n(6)
      handler[name] = h
      let data = match r.n(4) {
        0 => Some("Note")
        1 => Some("Item")
        2 => Some("Host")
        _ => None
      }
      desc.write_string("; \{name}: h\{h} data \{@debug.to_string(data)}")
      interactions.push(
        @core.Interaction::public(
          name~,
          action=@core.Action::new(name, kind=Create),
          event_entity_name=evof[name],
          data=data.map(d => @core.Data::new(d)),
        ),
      )
    }
    let bindings : Array[@core.ComputationBinding] = []
    let add = fn(
      id : String,
      target : @core.BindingTarget,
      spec : @core.ComputationSpec,
      rs : Bool,
    ) {
      bindings.push(
        @core.ComputationBinding::new(
          id=Some(id),
          target~,
          spec~,
          requires_serializable=rs && declared,
        ),
      )
    }
    let ng = 1 + r.n(4)
    for i in 0..<ng {
      let rs = r.p(85)
      desc.write_string("\n    g\{i} rs=\{rs}")
      let (rec, ev) = svp_rec(r)
      let target = @core.BindingTarget::Global("g\{i}")
      let spec : @core.ComputationSpec = match r.n(6) {
        0 => {
          let m = if ev && r.p(70) { Some(svp_cond(r, 2)) } else { None }
          desc.write_string(" count \{rec} \{@debug.to_string(m)}")
          Count(@core.CountSpec::new(record_name=rec, match_exp=m))
        }
        1 => {
          desc.write_string(" realtime")
          RealTime(
            @core.RealTimeSpec::new(
              callback_name="cb\{i}",
              data_deps=svp_deps(r, i, ways, None, desc),
            ),
          )
        }
        2 | 3 => {
          desc.write_string(" custom")
          Custom(
            @core.CustomComputationSpec::new(
              name="cb\{i}",
              data_deps=svp_deps(r, i, ways, None, desc),
            ),
          )
        }
        _ => {
          desc.write_string(" dict")
          RealDictionary(
            @core.DictionaryComputationSpec::new(
              dictionary_name="g\{i}",
              callback_name="cb\{i}",
              data_deps=svp_deps(r, i, ways, None, desc),
            ),
          )
        }
      }
      add("g\{i}", target, spec, rs)
    }
    if r.p(50) {
      desc.write_string("\n    p0 custom")
      add(
        "p0",
        Property(record="Host", property="p0"),
        Custom(
          @core.CustomComputationSpec::new(
            name="cbp0",
            data_deps=svp_deps(r, ng, ways, Some("Host"), desc),
          ),
        ),
        true,
      )
    }
    if r.p(50) {
      let m = if r.p(70) { Some(svp_cond(r, 2)) } else { None }
      desc.write_string("\n    p1 count evs \{@debug.to_string(m)}")
      add(
        "p1",
        Property(record="Host", property="p1"),
        Count(
          @core.CountSpec::new(
            record_name="Ev",
            property_name=Some("evs"),
            match_exp=m,
          ),
        ),
        true,
      )
    }
    if r.p(40) {
      desc.write_string("\n    out custom")
      add(
        "out",
        Property(record="Item", property="out"),
        Custom(
          @core.CustomComputationSpec::new(
            name="cbout",
            data_deps=svp_deps(r, 0, ways, Some("Item"), desc),
          ),
        ),
        true,
      )
    }
    if ways.relations && r.p(50) {
      let (record, _) = svp_rec(r)
      desc.write_string("\n    K projection \{record}")
      add(
        "K",
        Entity("K"),
        KeyedProjection(
          @core.KeyedProjectionSpec::single_source(
            record_name=record,
            key_properties=["k"],
            callback_name="cbk",
            data_deps=svp_deps(r, 0, ways, None, desc),
          ),
        ),
        true,
      )
    }
    if ways.events {
      desc.write_string("\n    ev ")
      add(
        "ev",
        Property(record="Ev", property="out"),
        svp_of_event_row(r, ways, desc),
        true,
      )
    }
    let dkind = r.n(3)
    let (drec, _) = svp_rec(r)
    if dkind == 1 {
      desc.write_string("\n    D transform data \{drec}")
      add(
        "D",
        Entity("D"),
        Transform(
          @core.TransformSpec::new(
            track=DataTrack(record_name=drec, attribute_query=[]),
            callback_name="cbd",
          ),
        ),
        false,
      )
    } else if dkind == 2 {
      let e = r.pick([(svp_ie, "a"), (svp_ie, "b"), ("Ev", "c"), ("Ev", "d")])
      let named = r.p(70)
      desc.write_string("\n    D transform event \{e.0} \{e.1} \{named}")
      add(
        "D",
        Entity("D"),
        Transform(
          @core.TransformSpec::new(
            track=EventTrack(event_deps=[
              @core.EventDepSpec::new(
                "x",
                e.0,
                interaction_names=if named { [e.1] } else { [] },
              ),
            ]),
            callback_name="cbd",
          ),
        ),
        true,
      )
    }
    if dkind > 0 {
      add(
        "gd",
        Global("gd"),
        Count(@core.CountSpec::new(record_name="D")),
        true,
      )
    }
    let schema = @core.Schema::compile([
      @core.SchemaModule::new(
        "rz",
        entities~,
        interactions~,
        relations=[
          @core.Relation::new(
            source="Host",
            source_property="evs",
            target="Ev",
            target_property="hosts",
            cardinality=ManyToMany,
            name=Some("HostEv"),
          ),
          @core.Relation::new(
            source="Host",
            source_property="items",
            target="Item",
            target_property="host",
            cardinality=OneToMany,
            name=Some("HostItem"),
          ),
        ],
        dictionaries=[
          @core.RealDictionary::new("g0", @core.ScalarType::Int),
          @core.RealDictionary::new("g1", @core.ScalarType::Int),
          @core.RealDictionary::new("g2", @core.ScalarType::Int),
          @core.RealDictionary::new("g3", @core.ScalarType::Int),
          @core.RealDictionary::new("gd", @core.ScalarType::Int),
        ],
        event_sources=[@core.EventSource::new("src", "Ev")],
        computation_bindings=bindings,
      ),
    ])
    let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
    defer @async.protect_from_cancel(async fn() { db.close() })
    let ctrl = @runtime.Controller::new(
      schema,
      db,
      clock=@runtime.ManualClock::new(initial_ms=1000L),
    )
    let cbs = @computations.ComputationCallbacks::new()
    for i in 0..<4 {
      cbs.register_custom_handlers(
        "cb\{i}",
        @computations.CustomComputationHandlers::new(
          compute_full=Some((_c, _h, d) => Value(Int(svp_sum(d)))),
        ),
      )
      cbs.register_dictionary_compute("cb\{i}", (_c, d) => Int(svp_sum(d)))
      cbs.register_realtime_value("cb\{i}", (_c, _n, d) => Int(svp_sum(d)))
    }
    for k in ["cbp0", "cbout", "cbev"] {
      cbs.register_custom_handlers(
        k,
        @computations.CustomComputationHandlers::new(
          compute_full=Some((_c, _h, d) => Value(Int(svp_sum(d)))),
        ),
      )
    }
    cbs.register_keyed_projection("cbk", (_c, _alias, _row, d) => {
      [
        @computations.TransformRowOutput::entity(
          Map([("k", Text("all")), ("n", Int(svp_sum(d)))]),
        ),
      ]
    })
    cbs.register_transform_data("cbd", (_c, rec) => {
      [
        @computations.TransformRowOutput::entity(
          Map([("k", rec.get("id").unwrap_or(Text("?")))]),
        ),
      ]
    })
    cbs.register_transform_event("cbd", (_c, ev) => {
      [
        @computations.TransformRowOutput::entity(
          Map([("k", Text(ev.record_name))]),
        ),
      ]
    })
    @computations.register_builtin_computations_on_controller(
      ctrl,
      callbacks=Some(cbs),
    )
    let cnt = Ref(0)
    for name, h in handler {
      ctrl.register_action(name, async fn(w, _ctx) {
        cnt.val += 1
        match h {
          0 => {
            let _ = w.create_fact(
              "Item",
              Map([
                ("id", Text("ih\{cnt.val}")),
                ("code", Text("u1")),
                ("qty", Int(cnt.val.to_int64() % 4L)),
              ]),
            )
          }
          1 => {
            let _ = w.update_fact(
              "Item",
              @storage.MatchExp::All,
              Map([("qty", Int(cnt.val.to_int64() % 3L))]),
            )
          }
          2 => {
            let _ = w.create_fact(
              "Ev",
              Map([
                ("id", Text("eh\{cnt.val}")),
                ("interaction_name", Text("d")),
                ("user_id", Text("u2")),
              ]),
            )
          }
          3 => {
            let evs = w.find_records("Ev")
            if evs.length() > 0 {
              let e = evs[evs.length() - 1].id().unwrap()
              if w
                .find_relations(
                  "HostEv",
                  source_id=Some("h1"),
                  target_id=Some(e),
                )
                .length() ==
                0 {
                let _ = w.create_relation("HostEv", "h1", e)
              }
            }
          }
          4 => {
            let _ = w.create_fact(
              svp_ie,
              Map([
                ("id", Text("xh\{cnt.val}")),
                ("interaction_name", Text("b")),
                ("payload_json", Text("{}")),
                ("created_at", Int(1L)),
              ]),
            )
          }
          _ => ()
        }
      })
    }
    ctrl.setup()
    let w = ctrl.test_writer(@test_support.TestCap::mint())
    let _ = w.create_fact(
      "Host",
      Map([("id", Text("h1")), ("name", Text("h1"))]),
    )
    let _ = w.create_fact(
      "Item",
      Map([("id", Text("i1")), ("code", Text("u1")), ("qty", Int(2L))]),
    )
    for step in 0..<12 {
      let what = match r.n(9) {
        0 | 1 | 2 | 3 | 4 | 5 => {
          let name = r.pick(["a", "b", "c", "d", "e"])
          let u = r.pick(["u1", "u2"])
          let res = ctrl.dispatch(
            name,
            @runtime.InteractionContext::new(
              user_id=Some(u),
              payload=Map([("text", Text("t"))]),
            ),
          )
          name +
          ":" +
          u +
          (match res.error {
            Some(e) => " ERR " + (e : Error).to_string()
            None => ""
          })
        }
        6 => {
          let _ = ctrl.dispatch_event_source(
            "src",
            @runtime.InteractionContext::new(
              payload=Map([
                ("user_id", Text("u1")),
                ("payload_json", Text("{}")),
              ]),
            ),
          )
          "src"
        }
        7 => {
          let _ = w.create_fact(
            r.pick(["Ev", "Ev2"]),
            Map([
              ("interaction_name", Text(r.pick(["c", "d", "e"]))),
              ("user_id", Text("u1")),
            ]),
          )
          "tw"
        }
        _ => {
          let _ = w.delete_fact(
            "Ev",
            @storage.MatchExp::Eq("interaction_name", Text(r.pick(["c", "d"]))),
          )
          "del"
        }
      }
      let vals : Array[String] = []
      for k in ["g0", "g1", "g2", "g3", "gd"] {
        vals.push(
          "\{k}=" +
          (match ctrl.get_global_value(k) {
            Some(Int(n)) => n.to_string()
            None => "-"
            v => @debug.to_string(v)
          }),
        )
      }
      for h in ctrl.find_records("Host") {
        if h.id() is Some("h1") {
          vals.push(
            "p0=" +
            (match h.get("p0") {
              Some(Int(n)) => n.to_string()
              _ => "-"
            }),
          )
          vals.push(
            "p1=" +
            (match h.get("p1") {
              Some(Int(n)) => n.to_string()
              _ => "-"
            }),
          )
        }
      }
      for h in ctrl.find_records("Item") {
        if h.id() is Some("i1") {
          vals.push(
            "out=" +
            (match h.get("out") {
              Some(Int(n)) => n.to_string()
              _ => "-"
            }),
          )
        }
      }
      if ways.events {
        for row in ctrl.find_records("Ev") {
          vals.push("ev=\{@debug.to_string(row.get("out"))}")
        }
      }
      vals.push("D=\{ctrl.find_records("D").length()}")
      if ways.relations {
        for row in ctrl.find_records("K") {
          vals.push("K=\{@debug.to_string(row.get("n"))}")
        }
      }
      steps.push("\{step} \{what}| " + vals.join(" "))
    }
  } catch {
    @core.SchemaError::_ as e => steps.push("refused: \{@debug.to_string(e)}")
    e => steps.push("failed: \{e}")
  }
  (desc.to_string(), steps)
}

///|
async fn svp_compare(first : Int32, last : Int32, ways : SvpWays) -> Unit {
  let wrong : Array[String] = []
  let mut ran = 0
  for seed in first..<=last {
    let (schema, declared) = svp_run(seed, ways, true)
    let (_, plain) = svp_run(seed, ways, false)
    if plain.length() > 1 {
      ran += 1
    }
    let undeclared = plain
      .iter()
      .any(step => step.contains("UndeclaredComputationSource"))
    if declared != plain || undeclared {
      let mut i = 0
      while i < declared.length() &&
            i < plain.length() &&
            declared[i] == plain[i] {
        i += 1
      }
      if undeclared {
        i = 0
      }
      wrong.push(
        "seed \{seed}: \{schema}\n  declared \{@debug.to_string(declared.get(i))}\n  plain    \{@debug.to_string(plain.get(i))}",
      )
    }
  }
  if wrong.length() > 0 {
    fail("\{wrong.length()} of \{last - first + 1} differ\n" + wrong[0])
  }
  // Most of what is drawn has to be a schema that runs.
  assert_true(ran * 10 >= (last - first + 1) * 8)
}

///|
async test "what a computation is not run for does not show, by record and by dictionary" {
  svp_compare(1, 150, { properties: false, relations: false, events: false, })
}

///|
async test "what a computation is not run for does not show, by property too" {
  svp_compare(1001, 1250, { properties: true, relations: false, events: false, })
}

///|
async test "what a computation is not run for does not show, over relations" {
  svp_compare(2001, 2150, { properties: true, relations: true, events: false, })
}

///|
async test "what a computation is not run for does not show, in the event rows" {
  svp_compare(3001, 3200, { properties: true, relations: false, events: true, })
}
