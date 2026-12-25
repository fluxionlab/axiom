///|
/// Generative migration fuzz test suite.
///
/// Explores randomized multi-entity / multi-relation (`1:1`, `n:1`, `n:n` with link props)
/// v1 schemas + live random data ops + randomized additive/structural/computation/constraint
/// mutations + two-phase `generate_migration_diff` -> `approve_migration_diff` -> `migrate`
/// + even-seed fault-injected kill-resume across fresh `Controller`/driver instances,
/// reconciled against independent naive oracles and live constraint/incremental smoke checks
/// on both SQLite and real PostgreSQL (`127.0.0.1:55439`).

///|
#derive(Eq)
priv enum GenFuzzBadTruth {
  NoFault
  MissingDefaultBackfill
  AggregateCountDrift
  DataFidelityMutation
  KillResumeIncompleteConvergence
}

///|
#derive(Eq)
priv enum GenUniqueState {
  UniqNone
  UniqFull
  UniqPair
  UniqPartial
  UniqRenamed
}

///|
priv struct GenConstraintState {
  unique : GenUniqueState
  non_null : Bool
}

///|
priv struct GenConstraintCase {
  entity_name : String
  v1 : GenConstraintState
  v2 : GenConstraintState
}

///|
priv struct GenRelDecision {
  name : String
  cardinality : @core.Cardinality
  source : String
  target : String
  source_property : String
  target_property : String
  has_weight : Bool
}

///|
priv enum GenDefaultKind {
  DefLiteral
  DefNowMs
  DefNamedGen
}

///|
priv enum GenMutation {
  AddProperty(
    entity_name~ : String,
    property_name~ : String,
    default_kind~ : GenDefaultKind,
  )
  AddEntity(entity_name~ : String)
  AddRelation(
    relation_name~ : String,
    source~ : String,
    target~ : String,
    source_property~ : String,
    target_property~ : String,
    has_weight~ : Bool,
  )
  AddGlobalCount(dict_name~ : String, source_entity~ : String)
  AddGlobalSummation(dict_name~ : String, source_entity~ : String)
  AddPropertyCount(
    host_entity~ : String,
    property_name~ : String,
    relation_name~ : String,
    relation_property~ : String,
    target_entity~ : String,
  )
}

///|
priv struct GenFuzzPlan {
  base_entities : Array[String]
  rel_decisions : Array[GenRelDecision]
  mutations : Array[GenMutation]
  constraint_case : GenConstraintCase
  v1_schema : @core.Schema
  v2_schema : @core.Schema
}

///|
fn gen_fuzz_draw_unique(rng : MigFuzzRng) -> GenUniqueState {
  match rng.next_int(5) {
    0 => GenUniqueState::UniqNone
    1 => GenUniqueState::UniqFull
    2 => GenUniqueState::UniqPair
    3 => GenUniqueState::UniqPartial
    _ => GenUniqueState::UniqRenamed
  }
}

///|
fn gen_fuzz_build_constraints(
  tag : String,
  st : GenConstraintState,
) -> (Array[@core.UniqueConstraint], Array[@core.NonNullConstraint]) {
  let uqs : Array[@core.UniqueConstraint] = []
  match st.unique {
    GenUniqueState::UniqNone => ()
    GenUniqueState::UniqFull =>
      uqs.push(@core.UniqueConstraint::new(tag + "_ck", ["ckey"]))
    GenUniqueState::UniqPair =>
      uqs.push(@core.UniqueConstraint::new(tag + "_ck", ["ckey", "label"]))
    GenUniqueState::UniqPartial =>
      uqs.push(
        @core.UniqueConstraint::new(
          tag + "_ck",
          ["ckey"],
          where_clause=Some(
            @core.BoolExp::atom("cflag", @core.MatchOp::eq(Json::string("x"))),
          ),
        ),
      )
    GenUniqueState::UniqRenamed =>
      uqs.push(@core.UniqueConstraint::new(tag + "_ck2", ["ckey"]))
  }
  let nns : Array[@core.NonNullConstraint] = []
  if st.non_null {
    nns.push(@core.NonNullConstraint::new(tag + "_cf", "cflag"))
  }
  (uqs, nns)
}

///|
fn gen_fuzz_make_plan(
  rng : MigFuzzRng,
  seed : Int32,
  is_pg : Bool,
  bad_truth : GenFuzzBadTruth,
) -> GenFuzzPlan raise {
  let tag = "s" + seed.to_string()
  let base_entities = ["MgA", "MgB", "MgC"]
  let rel_count = 2 + rng.next_int(2)
  let rel_decisions : Array[GenRelDecision] = []
  for i = 0; i < rel_count; i = i + 1 {
    let card = match rng.next_int(3) {
      0 => @core.Cardinality::OneToOne
      1 => @core.Cardinality::ManyToOne
      _ => @core.Cardinality::ManyToMany
    }
    let src_idx = rng.next_int(base_entities.length())
    let raw_tgt = rng.next_int(base_entities.length())
    let tgt_idx = if raw_tgt == src_idx {
      (src_idx + 1) % base_entities.length()
    } else {
      raw_tgt
    }
    let has_weight = match card {
      @core.Cardinality::ManyToMany => rng.chance(1, 2)
      _ => false
    }
    rel_decisions.push({
      name: "MgRel" + i.to_string(),
      cardinality: card,
      source: base_entities[src_idx],
      target: base_entities[tgt_idx],
      source_property: "out" + i.to_string(),
      target_property: "in" + i.to_string(),
      has_weight,
    })
  }

  let mut_count = 1 + rng.next_int(3)
  let mutations : Array[GenMutation] = []
  // When qualifying a specific bad-truth class, ensure the corresponding mutation is present.
  let forced_first : Int32? = match bad_truth {
    GenFuzzBadTruth::MissingDefaultBackfill => Some(0)
    GenFuzzBadTruth::AggregateCountDrift => Some(3)
    _ => None
  }
  for i = 0; i < mut_count; i = i + 1 {
    let kind = match (i, forced_first) {
      (0, Some(k)) => k
      _ => rng.next_int(6)
    }
    let ent_idx = rng.next_int(base_entities.length())
    let ent_name = base_entities[ent_idx]
    let rel_pick = rel_decisions[rng.next_int(rel_decisions.length())]
    match kind {
      0 => {
        let def_kind = match rng.next_int(3) {
          0 => GenDefaultKind::DefLiteral
          1 => GenDefaultKind::DefNowMs
          _ => GenDefaultKind::DefNamedGen
        }
        mutations.push(
          GenMutation::AddProperty(
            entity_name=ent_name,
            property_name="extra" + i.to_string(),
            default_kind=def_kind,
          ),
        )
      }
      1 =>
        mutations.push(
          GenMutation::AddEntity(entity_name="MgNew" + i.to_string()),
        )
      2 => {
        let tgt_name = base_entities[(ent_idx + 1) % base_entities.length()]
        mutations.push(
          GenMutation::AddRelation(
            relation_name="MgMutRel" + i.to_string(),
            source=ent_name,
            target=tgt_name,
            source_property="mout" + i.to_string(),
            target_property="min" + i.to_string(),
            has_weight=rng.chance(1, 2),
          ),
        )
      }
      3 =>
        mutations.push(
          GenMutation::AddGlobalCount(
            dict_name="mg_cnt_" + i.to_string(),
            source_entity=ent_name,
          ),
        )
      4 =>
        mutations.push(
          GenMutation::AddGlobalSummation(
            dict_name="mg_sum_" + i.to_string(),
            source_entity=ent_name,
          ),
        )
      _ =>
        mutations.push(
          GenMutation::AddPropertyCount(
            host_entity=rel_pick.source,
            property_name="pcnt" + i.to_string(),
            relation_name=rel_pick.name,
            relation_property=rel_pick.source_property,
            target_entity=rel_pick.target,
          ),
        )
    }
  }

  // Independent constraint sub-RNG so constraint changes do not perturb schema/op RNG
  let c_rng = MigFuzzRng::new(seed * 7919 + 17)
  let c_ent = base_entities[c_rng.next_int(base_entities.length())]
  let v1_uq = gen_fuzz_draw_unique(c_rng)
  let v1_nn = c_rng.chance(2, 5)
  let v2_uq = gen_fuzz_draw_unique(c_rng)
  // SQLite existing tables do not support in-place ALTER TABLE ADD/DROP CHECK constraint,
  // so keep existing-table NonNull unchanged on SQLite while freely mutating it on PostgreSQL.
  let v2_nn = if is_pg { c_rng.chance(2, 5) } else { v1_nn }
  let constraint_case : GenConstraintCase = {
    entity_name: c_ent,
    v1: { unique: v1_uq, non_null: v1_nn, },
    v2: { unique: v2_uq, non_null: v2_nn, },
  }

  let build_schema = fn(is_v2 : Bool) -> @core.Schema raise {
    let entities : Array[@core.Entity] = []
    let relations : Array[@core.Relation] = []
    let dictionaries : Array[@core.RealDictionary] = []
    let cst = if is_v2 { constraint_case.v2 } else { constraint_case.v1 }

    for ename in base_entities {
      let props : Array[@core.Property] = [
        @core.Property::string("label", nullable=false),
        @core.Property::int(
          "score",
          nullable=false,
          default_value=Some(@core.DefaultValueSpec::literal(Json::number(7.0))),
        ),
        @core.Property::string("ckey", nullable=true),
        @core.Property::string(
          "cflag",
          nullable=true,
          default_value=Some(@core.DefaultValueSpec::literal(Json::string("x"))),
        ),
      ]
      if is_v2 {
        for m in mutations {
          match m {
            GenMutation::AddProperty(
              entity_name~,
              property_name~,
              default_kind~,
            ) =>
              if entity_name == ename {
                match default_kind {
                  GenDefaultKind::DefLiteral =>
                    props.push(
                      @core.Property::int(
                        property_name,
                        default_value=Some(
                          @core.DefaultValueSpec::literal(Json::number(5.0)),
                        ),
                      ),
                    )
                  GenDefaultKind::DefNowMs =>
                    props.push(
                      @core.Property::timestamp(
                        property_name,
                        default_value=Some(@core.DefaultValueSpec::NowMs),
                      ),
                    )
                  GenDefaultKind::DefNamedGen =>
                    props.push(
                      @core.Property::string(property_name).backfilled_by(
                        "gen_extra",
                      ),
                    )
                }
              }
            GenMutation::AddPropertyCount(
              host_entity~,
              property_name~,
              relation_name~,
              relation_property~,
              ..
            ) =>
              if host_entity == ename {
                props.push(
                  @core.Property::int(
                    property_name,
                    computation=Some(
                      @core.ComputationSpec::Count(
                        @core.CountSpec::new(
                          record_name=relation_name,
                          property_name=Some(relation_property),
                        ),
                      ),
                    ),
                  ),
                )
              }
            _ => ()
          }
        }
      }
      let (uqs, nns) = if ename == constraint_case.entity_name {
        gen_fuzz_build_constraints(tag, cst)
      } else {
        ([], [])
      }
      entities.push(
        @core.Entity::new(
          ename,
          properties=props,
          constraints=uqs,
          non_null_constraints=nns,
        ),
      )
    }

    for rd in rel_decisions {
      let rprops : Array[@core.Property] = if rd.has_weight {
        [
          @core.Property::int(
            "weight",
            default_value=Some(
              @core.DefaultValueSpec::literal(Json::number(1.0)),
            ),
          ),
        ]
      } else {
        []
      }
      relations.push(
        @core.Relation::new(
          name=Some(rd.name),
          source=rd.source,
          source_property=rd.source_property,
          target=rd.target,
          target_property=rd.target_property,
          cardinality=rd.cardinality,
          properties=rprops,
        ),
      )
    }

    if is_v2 {
      for m in mutations {
        match m {
          GenMutation::AddEntity(entity_name~) =>
            entities.push(
              @core.Entity::new(
                entity_name,
                properties=[
                  @core.Property::string("label", nullable=false),
                  @core.Property::int(
                    "score",
                    nullable=false,
                    default_value=Some(
                      @core.DefaultValueSpec::literal(Json::number(7.0)),
                    ),
                  ),
                ],
                non_null_constraints=[
                  @core.NonNullConstraint::new(
                    tag + "_" + entity_name + "_lbl_nn",
                    "label",
                  ),
                ],
              ),
            )
          GenMutation::AddRelation(
            relation_name~,
            source~,
            target~,
            source_property~,
            target_property~,
            has_weight~,
          ) => {
            let rprops : Array[@core.Property] = if has_weight {
              [
                @core.Property::int(
                  "weight",
                  default_value=Some(
                    @core.DefaultValueSpec::literal(Json::number(2.0)),
                  ),
                ),
              ]
            } else {
              []
            }
            relations.push(
              @core.Relation::new(
                name=Some(relation_name),
                source~,
                source_property~,
                target~,
                target_property~,
                cardinality=@core.Cardinality::ManyToMany,
                properties=rprops,
              ),
            )
          }
          GenMutation::AddGlobalCount(dict_name~, source_entity~) =>
            dictionaries.push(
              @core.RealDictionary::new(
                dict_name,
                @core.ScalarType::Int,
                computation=Some(
                  @core.ComputationSpec::Count(
                    @core.CountSpec::new(record_name=source_entity),
                  ),
                ),
              ),
            )
          GenMutation::AddGlobalSummation(dict_name~, source_entity~) =>
            dictionaries.push(
              @core.RealDictionary::new(
                dict_name,
                @core.ScalarType::Float,
                computation=Some(
                  @core.ComputationSpec::Summation({
                    record_name: source_entity,
                    property_name: None,
                    value_field: "score",
                    match_exp: None,
                    attribute_query: ["score"],
                    callback_name: None,
                  }),
                ),
              ),
            )
          _ => ()
        }
      }
    }

    @core.Schema::new(entities~, relations~, dictionaries~)
  }

  let v1_schema = build_schema(false)
  let v2_schema = build_schema(true)
  {
    base_entities,
    rel_decisions,
    mutations,
    constraint_case,
    v1_schema,
    v2_schema,
  }
}

///|
fn gen_fuzz_make_handlers() -> MigrationHandlers {
  let gens : Map[
    String,
    (String, String, @storage.Record, Int64) -> @driver.SqlValue raise MigrationError,
  ] = Map([
    (
      "gen_extra",
      fn(_ent, _prop, rec, _now_ms) {
        let lbl = mig_fuzz_sql_text(rec.get("label"))
        @driver.SqlValue::Text("gen:" + lbl)
      },
    ),
  ])
  MigrationHandlers::new(default_generators=gens)
}

///|
fn gen_fuzz_build_controller(
  schema : @core.Schema,
  driver : &@driver.DatabaseDriver,
  clock : @runtime.ManualClock,
) -> @runtime.Controller {
  let ctrl = @computations.new_controller(schema, driver, clock~)
  ctrl
}

///|
async fn run_generative_fuzz_seed(
  backend_label : String,
  sqlite_path : String?,
  pg_url : String?,
  seed : Int32,
  bad_truth~ : GenFuzzBadTruth = GenFuzzBadTruth::NoFault,
) -> Unit {
  let is_pg = pg_url is Some(_)
  let rng = MigFuzzRng::new(seed)
  let plan = gen_fuzz_make_plan(rng, seed, is_pg, bad_truth)
  let inject_fault = seed % 2 == 0
  let clock = @runtime.ManualClock::new(
    initial_ms=1700000000000L + seed.to_int64() * 1000L,
  )
  let engine = MigrationEngine::new()
  let handlers = gen_fuzz_make_handlers()

  let fail_ctx = fn(step : String, msg : String) -> String {
    "[mig-gen-fuzz backend=" +
    backend_label +
    " seed=" +
    seed.to_string() +
    " step=" +
    step +
    (if inject_fault { " kill-resume" } else { "" }) +
    "] " +
    msg
  }

  let reset_backend = async fn() -> Unit {
    match (sqlite_path, pg_url) {
      (Some(p), None) => mig_fuzz_reset_sqlite_file(p)
      (None, Some(u)) => mig_fuzz_reset_pg(u)
      _ => fail(fail_ctx("init", "invalid backend config"))
    }
  }
  let open_driver = async fn() -> &@driver.DatabaseDriver {
    match (sqlite_path, pg_url) {
      (Some(p), None) => mig_fuzz_open_sqlite_file(p)
      (None, Some(u)) => @driver.PostgresDriver::open(u)
      _ => fail(fail_ctx("open", "invalid backend config"))
    }
  }

  reset_backend()

  // ---- Phase 1: v1 install + live random data ops ----
  let drv_v1 = open_driver()
  let ctrl_v1 = gen_fuzz_build_controller(plan.v1_schema, drv_v1, clock)
  let _ = engine.setup(ctrl_v1, options=SetupMigrationOptions::install())

  let ops_count = 10 + rng.next_int(6)
  // Seed at least 1 base row per entity so backfills & computations always have live rows
  for ename in plan.base_entities {
    let sc = (10 + rng.next_int(80)).to_int64()
    let _ = ctrl_v1
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        ename,
        Map([
          ("label", @driver.SqlValue::Text("seed_" + ename + "_0")),
          ("score", @driver.SqlValue::Int(sc)),
          ("cflag", @driver.SqlValue::Text("x")),
        ]),
      )
  }

  for op_i = 0; op_i < ops_count; op_i = op_i + 1 {
    let step_tag = "v1-op-" + op_i.to_string()
    let action = rng.next_int(5)
    match action {
      0 => {
        // create_fact
        let ename = rng.pick(plan.base_entities)
        let sc = (1 + rng.next_int(99)).to_int64()
        let _ = ctrl_v1
          .test_writer(@test_support.TestCap::mint())
          .create_fact(
            ename,
            Map([
              (
                "label",
                @driver.SqlValue::Text(
                  "l_" + seed.to_string() + "_" + op_i.to_string(),
                ),
              ),
              ("score", @driver.SqlValue::Int(sc)),
              ("cflag", @driver.SqlValue::Text("x")),
            ]),
          )
      }
      1 => {
        // update_fact
        let ename = rng.pick(plan.base_entities)
        let rows = ctrl_v1.find_records(ename)
        if rows.length() > 0 {
          let chosen = rows[rng.next_int(rows.length())]
          let cid = chosen.id().unwrap_or("")
          let new_sc = (1 + rng.next_int(99)).to_int64()
          let _ = ctrl_v1
            .test_writer(@test_support.TestCap::mint())
            .update_fact(
              ename,
              @storage.MatchExp::Eq("id", @driver.SqlValue::Text(cid)),
              Map([
                ("score", @driver.SqlValue::Int(new_sc)),
                ("label", @driver.SqlValue::Text("upd_" + op_i.to_string())),
              ]),
            )
        }
      }
      2 => {
        // delete_fact (keep >= 1 row per entity so backfill/computations stay non-empty)
        let ename = rng.pick(plan.base_entities)
        let rows = ctrl_v1.find_records(ename)
        if rows.length() > 1 {
          let chosen = rows[rng.next_int(rows.length())]
          let cid = chosen.id().unwrap_or("")
          try {
            let _ = ctrl_v1
              .test_writer(@test_support.TestCap::mint())
              .delete_fact(
                ename,
                @storage.MatchExp::Eq("id", @driver.SqlValue::Text(cid)),
              )
          } catch {
            // Expected FK rejection if referenced by an inline FK
            _ => ()
          }
        }
      }
      3 => {
        // create_relation
        let rd = rng.pick(plan.rel_decisions)
        let srows = ctrl_v1.find_records(rd.source)
        let trows = ctrl_v1.find_records(rd.target)
        if srows.length() > 0 && trows.length() > 0 {
          let sid = srows[rng.next_int(srows.length())].id().unwrap_or("")
          let tid = trows[rng.next_int(trows.length())].id().unwrap_or("")
          let rprops : Map[String, @driver.SqlValue] = if rd.has_weight {
            Map([
              (
                "weight",
                @driver.SqlValue::Int((1 + rng.next_int(10)).to_int64()),
              ),
            ])
          } else {
            Map([])
          }
          try {
            let _ = ctrl_v1
              .test_writer(@test_support.TestCap::mint())
              .create_relation(rd.name, sid, tid, properties=rprops)
          } catch {
            // Expected duplicate link / unique 1:1 constraint rejection
            _ => ()
          }
        }
      }
      _ => {
        // delete_relation
        let rd = rng.pick(plan.rel_decisions)
        let links = ctrl_v1.find_relations(rd.name)
        if links.length() > 0 {
          let chosen = links[rng.next_int(links.length())]
          let sid = mig_fuzz_sql_text(chosen.get("source_id"))
          let tid = mig_fuzz_sql_text(chosen.get("target_id"))
          try {
            let _ = ctrl_v1
              .test_writer(@test_support.TestCap::mint())
              .delete_relation(rd.name, sid, tid)
          } catch {
            _ => ()
          }
        }
      }
    }
    let _ = step_tag
  }

  let v1_rel_names = plan.rel_decisions.map(fn(r) { r.name })
  let before_snap = mig_fuzz_take_snapshot(
    ctrl_v1,
    plan.base_entities,
    v1_rel_names,
    Map([]),
  )
  drv_v1.close()

  // ---- Phase 2: v2 two-phase migration (with even-seed kill-resume) ----
  let all_fault_points = all_migration_fault_points()
  let mut migrated_ok = false
  if inject_fault {
    let use_driver_fault = seed % 4 == 0
    let drv_try1 = open_driver()
    let fail_call = 2 + rng.next_int(18)
    let picked_pt = all_fault_points[1 +
      rng.next_int(all_fault_points.length() - 1)]
    let (drv_for_try1, fault_drv_opt, phase_inj_opt) : (
      &@driver.DatabaseDriver,
      FaultInjectingDriver?,
      MigrationFaultInjector?,
    ) = if use_driver_fault {
      let fd = FaultInjectingDriver::wrap(
        drv_try1,
        fail_on_call=fail_call,
        armed=false,
      )
      ((fd : &@driver.DatabaseDriver), Some(fd), None)
    } else {
      (drv_try1, None, Some(MigrationFaultInjector::at_point(picked_pt)))
    }

    let ctrl_try1 = gen_fuzz_build_controller(
      plan.v2_schema,
      drv_for_try1,
      clock,
    )
    let diff1 = engine.generate_migration_diff(ctrl_try1, handlers~)
    let approved1 = approve_migration_diff(
      diff1,
      mig_fuzz_build_decisions(diff1),
    )
    match fault_drv_opt {
      Some(fd) => fd.arm(fail_call)
      None => ()
    }
    let mut crashed = false
    try {
      let _ = engine.migrate(
        ctrl_try1,
        options=MigrationOptions::new(
          approved_diff=Some(approved1),
          handlers~,
          fault_injector=phase_inj_opt,
        ),
      )
      migrated_ok = true
    } catch {
      MigrationError::FaultInjected(..) => crashed = true
      err => {
        drv_try1.close()
        fail(
          fail_ctx(
            "kill-resume-first",
            "unexpected non-fault error during first migrate: " + err.message(),
          ),
        )
      }
    }
    drv_try1.close()

    if crashed {
      if bad_truth == GenFuzzBadTruth::KillResumeIncompleteConvergence {
        // Bad-truth injection: skip resume after crash so oracle must detect unconverged state!
        ()
      } else {
        // Resume on a brand-new driver + brand-new Controller
        let drv_res = open_driver()
        let ctrl_res = gen_fuzz_build_controller(plan.v2_schema, drv_res, clock)
        // Alternate Path A (reuse original approved_diff) and Path B (re-generate diff if manifest still v1)
        let cur_manifest = load_migration_manifest(drv_res)
        let v2_hash = engine.build_manifest(plan.v2_schema).model_hash
        let resume_approved = match cur_manifest {
          Some(m) =>
            if m.model_hash == v2_hash || seed % 8 == 0 {
              approved1
            } else {
              let diff_r = engine.generate_migration_diff(ctrl_res, handlers~)
              approve_migration_diff(diff_r, mig_fuzz_build_decisions(diff_r))
            }
          None => approved1
        }
        try {
          let _ = engine.migrate(
            ctrl_res,
            options=MigrationOptions::new(
              approved_diff=Some(resume_approved),
              handlers~,
            ),
          )
          migrated_ok = true
        } catch {
          err => {
            drv_res.close()
            fail(
              fail_ctx(
                "kill-resume-second",
                "resume migrate failed to converge: " + err.message(),
              ),
            )
          }
        }
        drv_res.close()
      }
    }
  } else {
    let drv_mig = open_driver()
    let ctrl_mig = gen_fuzz_build_controller(plan.v2_schema, drv_mig, clock)
    let diff = engine.generate_migration_diff(ctrl_mig, handlers~)
    let approved = approve_migration_diff(diff, mig_fuzz_build_decisions(diff))
    try {
      let _ = engine.migrate(
        ctrl_mig,
        options=MigrationOptions::new(approved_diff=Some(approved), handlers~),
      )
      migrated_ok = true
    } catch {
      err => {
        drv_mig.close()
        fail(fail_ctx("migrate", "migrate failed: " + err.message()))
      }
    }
    drv_mig.close()
  }

  // ---- Phase 3: Open fresh v2 Controller and verify all oracles ----
  let drv_v2 = open_driver()
  // Check convergence run-state & manifest first (catches KillResumeIncompleteConvergence!)
  let latest_run = load_latest_migration_run(drv_v2)
  match latest_run {
    Some(run) =>
      if run.status != MigrationRunStatus::Succeeded || !migrated_ok {
        drv_v2.close()
        fail(
          fail_ctx(
            "oracle-run-state",
            "migration run did not converge to Succeeded (status=" +
            run.status.as_str() +
            ", phase=" +
            run.phase.as_str() +
            ")",
          ),
        )
      }
    None => {
      drv_v2.close()
      fail(
        fail_ctx(
          "oracle-run-state", "missing _MigrationRunState_ after migrate",
        ),
      )
    }
  }

  let ctrl_v2 = gen_fuzz_build_controller(plan.v2_schema, drv_v2, clock)
  let attach_out = engine.setup(
    ctrl_v2,
    options=SetupMigrationOptions::attach(),
  )
  let catalog_superset_viols = find_catalog_superset_violations(
    ctrl_v2.storage(@kernel.Cap::mint()),
    drv_v2,
    engine.build_manifest(plan.v2_schema),
  )
  if attach_out.mode != Some(SetupManifestMode::Exact) ||
    catalog_superset_viols.length() > 0 {
    drv_v2.close()
    fail(
      fail_ctx(
        "oracle-attach",
        "post-migration setup(Attach) was not Exact with zero violations: " +
        @debug.to_string(catalog_superset_viols),
      ),
    )
  }

  // Optional bad-truth fault injections right before oracle evaluation (for bad-truth sensitivity qualification)
  match bad_truth {
    GenFuzzBadTruth::DataFidelityMutation => {
      let rows = ctrl_v2.find_records("MgA")
      if rows.length() > 0 {
        let id0 = rows[0].id().unwrap_or("")
        let _ = ctrl_v2
          .test_writer(@test_support.TestCap::mint())
          .update_fact(
            "MgA",
            @storage.MatchExp::Eq("id", @driver.SqlValue::Text(id0)),
            Map([("label", @driver.SqlValue::Text("__corrupted_label__"))]),
          )
      }
    }
    GenFuzzBadTruth::MissingDefaultBackfill =>
      for m in plan.mutations {
        match m {
          GenMutation::AddProperty(entity_name~, property_name~, ..) => {
            let rows = ctrl_v2.find_records(entity_name)
            if rows.length() > 0 {
              let id0 = rows[0].id().unwrap_or("")
              let _ = ctrl_v2
                .test_writer(@test_support.TestCap::mint())
                .update_fact(
                  entity_name,
                  @storage.MatchExp::Eq("id", @driver.SqlValue::Text(id0)),
                  Map([(property_name, @driver.SqlValue::Null)]),
                )
              break
            }
          }
          _ => ()
        }
      }
    GenFuzzBadTruth::AggregateCountDrift =>
      for m in plan.mutations {
        match m {
          GenMutation::AddGlobalCount(dict_name~, ..) => {
            ctrl_v2
            .storage(@kernel.Cap::mint())
            .set_global_value(
              @kernel.Cap::mint(),
              drv_v2,
              dict_name,
              @driver.SqlValue::Int(99999L),
            )
            break
          }
          _ => ()
        }
      }
    _ => ()
  }

  // Oracle 1: Data fidelity (all v1 entity rows & v1 relation links preserved field-for-field)
  let ignore_v2_added : Map[String, Bool] = Map([])
  for m in plan.mutations {
    match m {
      GenMutation::AddProperty(property_name~, ..) =>
        ignore_v2_added.set(property_name, true)
      GenMutation::AddPropertyCount(property_name~, ..) =>
        ignore_v2_added.set(property_name, true)
      _ => ()
    }
  }
  let after_snap = mig_fuzz_take_snapshot(
    ctrl_v2,
    plan.base_entities,
    v1_rel_names,
    ignore_v2_added,
  )
  {
    errdefer @async.protect_from_cancel(async fn() { drv_v2.close() })
    mig_fuzz_assert_snapshot_equal(
      before_snap,
      after_snap,
      Map([]),
      Map([]),
      fail_ctx("oracle-1-fidelity", "v1 snapshot mismatch"),
    )
  }

  // Oracle 2 & 3: Default backfill + new computation backfill vs independent naive oracle
  for mi = 0; mi < plan.mutations.length(); mi = mi + 1 {
    let step_lbl = "oracle-mut-" + mi.to_string()
    match plan.mutations[mi] {
      GenMutation::AddProperty(entity_name~, property_name~, default_kind~) => {
        let rows = ctrl_v2.find_records(entity_name)
        for r in rows {
          let actual = r.get(property_name)
          let expected : @driver.SqlValue = match default_kind {
            GenDefaultKind::DefLiteral => @driver.SqlValue::Int(5L)
            GenDefaultKind::DefNowMs => @driver.SqlValue::Int(ctrl_v2.now_ms())
            GenDefaultKind::DefNamedGen =>
              @driver.SqlValue::Text("gen:" + mig_fuzz_sql_text(r.get("label")))
          }
          if !mig_fuzz_sql_eq(actual, Some(expected)) {
            drv_v2.close()
            fail(
              fail_ctx(
                step_lbl,
                "default backfill mismatch on " +
                entity_name +
                "#" +
                r.id().unwrap_or("") +
                "." +
                property_name +
                ": actual=" +
                mig_fuzz_sql_fmt(actual) +
                " expected=" +
                mig_fuzz_sql_fmt(Some(expected)),
              ),
            )
          }
        }
      }
      GenMutation::AddGlobalCount(dict_name~, source_entity~) => {
        let actual = ctrl_v2.get_global_value(dict_name)
        let rows = ctrl_v2.find_records(source_entity)
        let expected = @driver.SqlValue::Int(rows.length().to_int64())
        if !mig_fuzz_sql_eq(actual, Some(expected)) {
          drv_v2.close()
          fail(
            fail_ctx(
              step_lbl,
              "global Count backfill mismatch on " +
              dict_name +
              ": actual=" +
              mig_fuzz_sql_fmt(actual) +
              " naive=" +
              mig_fuzz_sql_fmt(Some(expected)),
            ),
          )
        }
      }
      GenMutation::AddGlobalSummation(dict_name~, source_entity~) => {
        let actual = ctrl_v2.get_global_value(dict_name)
        let rows = ctrl_v2.find_records(source_entity)
        let mut sum = 0.0
        for r in rows {
          sum = sum + mig_fuzz_sql_double(r.get("score")).unwrap_or(0.0)
        }
        if !mig_fuzz_sql_eq(actual, Some(@driver.SqlValue::Float(sum))) {
          drv_v2.close()
          fail(
            fail_ctx(
              step_lbl,
              "global Summation backfill mismatch on " +
              dict_name +
              ": actual=" +
              mig_fuzz_sql_fmt(actual) +
              " naive=" +
              sum.to_string(),
            ),
          )
        }
      }
      GenMutation::AddPropertyCount(
        host_entity~,
        property_name~,
        relation_name~,
        ..
      ) => {
        let hosts = ctrl_v2.find_records(host_entity)
        let links = ctrl_v2.find_relations(relation_name)
        let counts : Map[String, Int64] = Map([])
        for l in links {
          let sid = mig_fuzz_sql_text(l.get("source_id"))
          counts.set(sid, counts.get(sid).unwrap_or(0L) + 1L)
        }
        for h in hosts {
          let hid = h.id().unwrap_or("")
          let expected = counts.get(hid).unwrap_or(0L)
          let actual = h.get(property_name)
          if !mig_fuzz_sql_eq(actual, Some(@driver.SqlValue::Int(expected))) {
            drv_v2.close()
            fail(
              fail_ctx(
                step_lbl,
                "property Count backfill mismatch on " +
                host_entity +
                "#" +
                hid +
                "." +
                property_name +
                ": actual=" +
                mig_fuzz_sql_fmt(actual) +
                " naive=" +
                expected.to_string(),
              ),
            )
          }
        }
      }
      GenMutation::AddEntity(entity_name~) => {
        let rows = ctrl_v2.find_records(entity_name)
        if rows.length() != 0 {
          drv_v2.close()
          fail(
            fail_ctx(
              step_lbl,
              "new entity " +
              entity_name +
              " expected empty, found " +
              rows.length().to_string(),
            ),
          )
        }
      }
      GenMutation::AddRelation(relation_name~, ..) => {
        let links = ctrl_v2.find_relations(relation_name)
        if links.length() != 0 {
          drv_v2.close()
          fail(
            fail_ctx(
              step_lbl,
              "new relation " +
              relation_name +
              " expected empty, found " +
              links.length().to_string(),
            ),
          )
        }
      }
    }
  }

  // Oracle 4: Post-migration live incremental write smoke (create / update / delete + relation link/unlink)
  let all_v2_entities = plan.base_entities.copy()
  for m in plan.mutations {
    match m {
      GenMutation::AddEntity(entity_name~) => all_v2_entities.push(entity_name)
      _ => ()
    }
  }
  for ename in all_v2_entities {
    let created = ctrl_v2
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        ename,
        Map([
          ("label", @driver.SqlValue::Text("smoke_" + ename)),
          ("score", @driver.SqlValue::Int(25L)),
        ]),
      )
    let cid = created.id().unwrap_or("")
    if cid.length() == 0 {
      drv_v2.close()
      fail(
        fail_ctx("oracle-4-smoke", "create_fact returned empty id on " + ename),
      )
    }
    let _ = ctrl_v2
      .test_writer(@test_support.TestCap::mint())
      .update_fact(
        ename,
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(cid)),
        Map([("score", @driver.SqlValue::Int(40L))]),
      )
    // Verify global computations updated incrementally
    for m in plan.mutations {
      match m {
        GenMutation::AddGlobalCount(dict_name~, source_entity~) =>
          if source_entity == ename {
            let actual = ctrl_v2.get_global_value(dict_name)
            let expected = ctrl_v2.find_records(ename).length().to_int64()
            if !mig_fuzz_sql_eq(actual, Some(@driver.SqlValue::Int(expected))) {
              drv_v2.close()
              fail(
                fail_ctx(
                  "oracle-4-inc-count",
                  "post-migration global Count " +
                  dict_name +
                  " did not track create_fact: actual=" +
                  mig_fuzz_sql_fmt(actual) +
                  " expected=" +
                  expected.to_string(),
                ),
              )
            }
          }
        GenMutation::AddGlobalSummation(dict_name~, source_entity~) =>
          if source_entity == ename {
            let actual = ctrl_v2.get_global_value(dict_name)
            let mut sum = 0.0
            for r in ctrl_v2.find_records(ename) {
              sum = sum + mig_fuzz_sql_double(r.get("score")).unwrap_or(0.0)
            }
            if !mig_fuzz_sql_eq(actual, Some(@driver.SqlValue::Float(sum))) {
              drv_v2.close()
              fail(
                fail_ctx(
                  "oracle-4-inc-sum",
                  "post-migration global Summation " +
                  dict_name +
                  " did not track update_fact: actual=" +
                  mig_fuzz_sql_fmt(actual) +
                  " expected=" +
                  sum.to_string(),
                ),
              )
            }
          }
        _ => ()
      }
    }
    let _ = ctrl_v2
      .test_writer(@test_support.TestCap::mint())
      .delete_fact(
        ename,
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(cid)),
      )
  }

  // Incremental smoke for AddPropertyCount (fresh source + fresh target -> link -> verify +1 -> unlink -> verify 0)
  for m in plan.mutations {
    match m {
      GenMutation::AddPropertyCount(
        host_entity~,
        property_name~,
        relation_name~,
        target_entity~,
        ..
      ) => {
        let srec = ctrl_v2
          .test_writer(@test_support.TestCap::mint())
          .create_fact(
            host_entity,
            Map([
              ("label", @driver.SqlValue::Text("psmoke_s")),
              ("score", @driver.SqlValue::Int(10L)),
            ]),
          )
        let trec = ctrl_v2
          .test_writer(@test_support.TestCap::mint())
          .create_fact(
            target_entity,
            Map([
              ("label", @driver.SqlValue::Text("psmoke_t")),
              ("score", @driver.SqlValue::Int(10L)),
            ]),
          )
        let sid = srec.id().unwrap_or("")
        let tid = trec.id().unwrap_or("")
        let _ = ctrl_v2
          .test_writer(@test_support.TestCap::mint())
          .create_relation(relation_name, sid, tid)
        let after_link = ctrl_v2
          .find_one(
            host_entity,
            @storage.MatchExp::Eq("id", @driver.SqlValue::Text(sid)),
          )
          .unwrap()
        if !mig_fuzz_sql_eq(
            after_link.get(property_name),
            Some(@driver.SqlValue::Int(1L)),
          ) {
          drv_v2.close()
          fail(
            fail_ctx(
              "oracle-4-prop-count-link",
              "post-migration property Count " +
              host_entity +
              "." +
              property_name +
              " expected 1 after link, got " +
              mig_fuzz_sql_fmt(after_link.get(property_name)),
            ),
          )
        }
        let _ = ctrl_v2
          .test_writer(@test_support.TestCap::mint())
          .delete_relation(relation_name, sid, tid)
        let after_unlink = ctrl_v2
          .find_one(
            host_entity,
            @storage.MatchExp::Eq("id", @driver.SqlValue::Text(sid)),
          )
          .unwrap()
        if !mig_fuzz_sql_eq(
            after_unlink.get(property_name),
            Some(@driver.SqlValue::Int(0L)),
          ) {
          drv_v2.close()
          fail(
            fail_ctx(
              "oracle-4-prop-count-unlink",
              "post-migration property Count " +
              host_entity +
              "." +
              property_name +
              " expected 0 after unlink, got " +
              mig_fuzz_sql_fmt(after_unlink.get(property_name)),
            ),
          )
        }
        let _ = ctrl_v2
          .test_writer(@test_support.TestCap::mint())
          .delete_fact(
            host_entity,
            @storage.MatchExp::Eq("id", @driver.SqlValue::Text(sid)),
          )
        let _ = ctrl_v2
          .test_writer(@test_support.TestCap::mint())
          .delete_fact(
            target_entity,
            @storage.MatchExp::Eq("id", @driver.SqlValue::Text(tid)),
          )
      }
      _ => ()
    }
  }

  // Oracle 5: Managed constraint catalog reconciliation + fresh-install twin equivalence + live behavior probes
  let migrated_catalog = introspect_database_catalog(drv_v2)
  let c_violations = find_constraint_reconciliation_violations(
    ctrl_v2.storage(@kernel.Cap::mint()),
    migrated_catalog,
  )
  if c_violations.length() > 0 {
    drv_v2.close()
    fail(
      fail_ctx(
        "oracle-5-catalog-reconcile",
        "constraint reconciliation violations after migrate: " +
        @debug.to_string(c_violations),
      ),
    )
  }
  let idx_violations = find_managed_index_reconciliation_violations(
    ctrl_v2.storage(@kernel.Cap::mint()),
    migrated_catalog,
  )
  if idx_violations.length() > 0 {
    drv_v2.close()
    fail(
      fail_ctx(
        "oracle-5-index-reconcile",
        "managed index reconciliation violations after migrate: " +
        @debug.to_string(idx_violations),
      ),
    )
  }
  if !is_pg {
    // Compare migrated SQLite catalog signature directly against a fresh-install v2 twin
    let table_names : Array[String] = []
    for
      _, emap in ctrl_v2
      .storage(@kernel.Cap::mint())
      .table_map(@kernel.Cap::mint()).entities {
      table_names.push(emap.table_name)
    }
    let mig_sig = mig_fuzz_constraint_catalog_signature(
      migrated_catalog, table_names,
    )
    let twin_drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open(
      ":memory:",
    )
    let twin_ctrl = gen_fuzz_build_controller(plan.v2_schema, twin_drv, clock)
    let _ = engine.setup(twin_ctrl, options=SetupMigrationOptions::install())
    let twin_catalog = introspect_database_catalog(twin_drv)
    let twin_sig = mig_fuzz_constraint_catalog_signature(
      twin_catalog, table_names,
    )
    twin_drv.close()
    if mig_sig != twin_sig {
      drv_v2.close()
      fail(
        fail_ctx(
          "oracle-5-twin-catalog",
          "migrated constraint catalog differs from fresh install twin: migrated=" +
          @debug.to_string(mig_sig) +
          " twin=" +
          @debug.to_string(twin_sig),
        ),
      )
    }
  }

  // Live constraint behavior probes derived independently from v2 declaration
  let probe_accepts = async fn(data : Map[String, @driver.SqlValue]) -> Bool {
    try {
      let _ = ctrl_v2
        .test_writer(@test_support.TestCap::mint())
        .create_fact(plan.constraint_case.entity_name, data)
      true
    } catch {
      _ => false
    }
  }
  let expect_probe = async fn(
    label : String,
    data : Map[String, @driver.SqlValue],
    expected : Bool,
  ) -> Unit {
    let actual = probe_accepts(data)
    if actual != expected {
      drv_v2.close()
      fail(
        fail_ctx(
          "oracle-5-probe-" + label,
          "constraint behavior mismatch (" +
          label +
          "): actual_accepted=" +
          actual.to_string() +
          " expected=" +
          expected.to_string(),
        ),
      )
    }
  }
  let uq = plan.constraint_case.v2.unique
  expect_probe(
    "first-key",
    Map([
      ("label", @driver.SqlValue::Text("probe-a")),
      ("score", @driver.SqlValue::Int(1L)),
      ("ckey", @driver.SqlValue::Text("k1")),
      ("cflag", @driver.SqlValue::Text("x")),
    ]),
    true,
  )
  expect_probe(
    "dup-key-and-label",
    Map([
      ("label", @driver.SqlValue::Text("probe-a")),
      ("score", @driver.SqlValue::Int(1L)),
      ("ckey", @driver.SqlValue::Text("k1")),
      ("cflag", @driver.SqlValue::Text("x")),
    ]),
    uq == GenUniqueState::UniqNone,
  )
  expect_probe(
    "dup-key-other-label",
    Map([
      ("label", @driver.SqlValue::Text("probe-b")),
      ("score", @driver.SqlValue::Int(1L)),
      ("ckey", @driver.SqlValue::Text("k1")),
      ("cflag", @driver.SqlValue::Text("x")),
    ]),
    uq == GenUniqueState::UniqNone || uq == GenUniqueState::UniqPair,
  )
  expect_probe(
    "outside-partial-first",
    Map([
      ("label", @driver.SqlValue::Text("probe-c")),
      ("score", @driver.SqlValue::Int(1L)),
      ("ckey", @driver.SqlValue::Text("k2")),
      ("cflag", @driver.SqlValue::Text("y")),
    ]),
    true,
  )
  expect_probe(
    "outside-partial-dup",
    Map([
      ("label", @driver.SqlValue::Text("probe-c")),
      ("score", @driver.SqlValue::Int(1L)),
      ("ckey", @driver.SqlValue::Text("k2")),
      ("cflag", @driver.SqlValue::Text("y")),
    ]),
    uq == GenUniqueState::UniqNone || uq == GenUniqueState::UniqPartial,
  )
  expect_probe(
    "null-cflag",
    Map([
      ("label", @driver.SqlValue::Text("probe-d")),
      ("score", @driver.SqlValue::Int(1L)),
      ("ckey", @driver.SqlValue::Text("k3")),
      ("cflag", @driver.SqlValue::Null),
    ]),
    !plan.constraint_case.v2.non_null,
  )

  drv_v2.close()
}

///|
async test "migration_generative_fuzz (mulberry32, AXIOM_MIGRATION_FUZZ_SEEDS, multi-entity/relation additive & constraint mutations, kill-resume, naive oracle & incremental smoke) on SQLite and real PostgreSQL" {
  let seed_count = mig_fuzz_seed_count()
  let sqlite_path = "/tmp/axiom_q07_f1_" + @driver.test_pg_wt_hash() + ".db"

  // 1. SQLite (real file-backed DB with cross-instance reopen on kill-resume)
  for seed = 1; seed <= seed_count; seed = seed + 1 {
    run_generative_fuzz_seed("sqlite", Some(sqlite_path), None, seed)
  }
  mig_fuzz_reset_sqlite_file(sqlite_path)

  // 2. Real isolated PostgreSQL (127.0.0.1:55439, single DB reset via DROP SCHEMA public CASCADE)
  @driver.with_isolated_pg_db("q07_f1", async fn(pg_driver) {
    let url = pg_driver.url()
    for seed = 1; seed <= seed_count; seed = seed + 1 {
      run_generative_fuzz_seed("postgres", None, Some(url), seed)
    }
  })
}

///|
/// Axiom v2 Modular Online Evolution Generative Fuzz Engine.
///
/// Exercises Open Schema cross-module `ComputationBinding` / `PolicyBinding` add/remove &
/// module relocation AST signature invariance, explicit + Pass 5 inferred `ManagedIndexSpec`
/// (incl. Partial `WHERE`), lossless column promotions (`Int -> Float`, `Int -> Decimal(18,4)`,
/// `Decimal(10,2) -> Decimal(18,4)`, + `CheckConstraint`), audited `ComputationTakeover` dual
/// strategies (`TakeoverWithBackfill` / `TakeoverPreserveExisting`) across `Lookup`, `Keyed GroupBy`,
/// and multi-column `RecordStateMachine` (`BindingTarget::Properties`), set-based parameterized SQL
/// backfill (`Literal` int/decimal, `NowMs`, `Lookup`, `Keyed GroupBy` `Count`/`Summation`,
/// `Min`/`Max`/`LatestBy`), small `batch_size` Keyset cursor batched short-tx (`batch_size` in
/// `{7, 11, 17}`) with `_MigrationRunState_.checkpoint_json` mid-batch `at_recompute_batch`
/// kill-resume, independent naive mathematical oracles, live post-migration incremental convergence,
/// and fresh-install twin DB field-for-field & full-catalog reconciliation on SQLite + PG 18.4.
#derive(Eq)
priv enum GenV2BadTruth {
  NoFault
  CrossModuleSignatureDrift
  MissingManagedIndex
  ColumnPromotionScaleDrift
  KeysetBatchResumeRowOmitted
}

///|
#derive(Eq)
priv enum GenV2PromoKind {
  PromoNone
  PromoIntToFloat
  PromoIntToDecimal
  PromoDecimalWidening
  PromoCombinedWithCheck
}

///|
priv enum GenV2TakeoverKind {
  TakeoverNone
  TakeoverLookupBackfill
  TakeoverLookupPreserve
  TakeoverGroupByBackfill
  TakeoverGroupByPreserve
  TakeoverRsmBackfill
  TakeoverRsmPreserve
}

///|
priv struct GenV2SeedConfig {
  promo : GenV2PromoKind
  takeover : GenV2TakeoverKind
  remove_legacy_global : Bool
  add_outbox_and_trigger : Bool
  add_extremum_ops : Bool
  add_partial_index : Bool
  add_policy_v2 : Bool
  batch_size : Int32
  acct_count : Int32
  inject_batch_fault : Bool
  fault_batch_index : Int32
}

///|
fn gen_v2_promo_label(p : GenV2PromoKind) -> String {
  match p {
    GenV2PromoKind::PromoNone => "promoNone"
    GenV2PromoKind::PromoIntToFloat => "promoIntToFloat"
    GenV2PromoKind::PromoIntToDecimal => "promoIntToDecimal"
    GenV2PromoKind::PromoDecimalWidening => "promoDecimalWidening"
    GenV2PromoKind::PromoCombinedWithCheck => "promoCombinedWithCheck"
  }
}

///|
fn gen_v2_takeover_label(t : GenV2TakeoverKind) -> String {
  match t {
    GenV2TakeoverKind::TakeoverNone => "takeoverNone"
    GenV2TakeoverKind::TakeoverLookupBackfill => "takeoverLookupBackfill"
    GenV2TakeoverKind::TakeoverLookupPreserve => "takeoverLookupPreserve"
    GenV2TakeoverKind::TakeoverGroupByBackfill => "takeoverGroupByBackfill"
    GenV2TakeoverKind::TakeoverGroupByPreserve => "takeoverGroupByPreserve"
    GenV2TakeoverKind::TakeoverRsmBackfill => "takeoverRsmBackfill"
    GenV2TakeoverKind::TakeoverRsmPreserve => "takeoverRsmPreserve"
  }
}

///|
/// Whether the migration changes the type of a column, or lets it be null, which it
/// does in the one transaction with all the rest.
fn gen_v2_one_transaction(
  promo : GenV2PromoKind,
  takeover : GenV2TakeoverKind,
) -> Bool {
  !(promo is PromoNone) ||
  takeover is (TakeoverGroupByBackfill | TakeoverGroupByPreserve)
}

///|
fn gen_v2_pick_config(
  seed : Int32,
  rng : MigFuzzRng,
  bad_truth : GenV2BadTruth,
) -> GenV2SeedConfig {
  let promos : Array[GenV2PromoKind] = [
    GenV2PromoKind::PromoNone,
    GenV2PromoKind::PromoIntToFloat,
    GenV2PromoKind::PromoIntToDecimal,
    GenV2PromoKind::PromoDecimalWidening,
    GenV2PromoKind::PromoCombinedWithCheck,
  ]
  let takeovers : Array[GenV2TakeoverKind] = [
    GenV2TakeoverKind::TakeoverNone,
    GenV2TakeoverKind::TakeoverLookupBackfill,
    GenV2TakeoverKind::TakeoverLookupPreserve,
    GenV2TakeoverKind::TakeoverGroupByBackfill,
    GenV2TakeoverKind::TakeoverGroupByPreserve,
    GenV2TakeoverKind::TakeoverRsmBackfill,
    GenV2TakeoverKind::TakeoverRsmPreserve,
  ]
  // Every other one is a migration in batches, stopped between two of them.
  let in_batches = seed % 2 == 0
  let base_promo = if in_batches {
    GenV2PromoKind::PromoNone
  } else if seed >= 1 && seed <= 15 {
    promos[(seed - 1) % promos.length()]
  } else {
    rng.pick(promos)
  }
  let base_takeover = if seed >= 1 && seed <= 21 {
    takeovers[(seed - 1) % takeovers.length()]
  } else {
    rng.pick(takeovers)
  }
  let promo = match bad_truth {
    GenV2BadTruth::ColumnPromotionScaleDrift =>
      GenV2PromoKind::PromoIntToDecimal
    GenV2BadTruth::KeysetBatchResumeRowOmitted => GenV2PromoKind::PromoNone
    _ => base_promo
  }
  let takeover = match bad_truth {
    GenV2BadTruth::KeysetBatchResumeRowOmitted =>
      GenV2TakeoverKind::TakeoverNone
    _ =>
      if in_batches && gen_v2_one_transaction(promo, base_takeover) {
        GenV2TakeoverKind::TakeoverNone
      } else {
        base_takeover
      }
  }
  let use_bs17 = seed % 5 == 0 && bad_truth == GenV2BadTruth::NoFault
  let batch_size : Int32 = if use_bs17 {
    17
  } else if rng.chance(1, 2) {
    7
  } else {
    11
  }
  let acct_count : Int32 = if use_bs17 {
    40
  } else {
    batch_size * 2 + 4 + rng.next_int(5)
  }
  let atomic_coupled = gen_v2_one_transaction(promo, takeover)
  let inject_batch_fault = match bad_truth {
    GenV2BadTruth::KeysetBatchResumeRowOmitted => true
    _ => in_batches && !atomic_coupled
  }
  let fault_batch_index : Int32 = if inject_batch_fault {
    1 + rng.next_int(2)
  } else {
    1
  }
  {
    promo,
    takeover,
    remove_legacy_global: rng.chance(1, 2),
    add_outbox_and_trigger: rng.chance(1, 2),
    add_extremum_ops: bad_truth == GenV2BadTruth::MissingManagedIndex ||
    rng.chance(3, 4),
    add_partial_index: bad_truth == GenV2BadTruth::MissingManagedIndex ||
    rng.chance(3, 4),
    add_policy_v2: rng.chance(1, 2),
    batch_size,
    acct_count,
    inject_batch_fault,
    fault_batch_index,
  }
}

///|
fn gen_v2_build_schema(
  cfg : GenV2SeedConfig,
  is_v2 : Bool,
  relocate_modules : Bool,
) -> @core.Schema raise {
  let credit_prop = if is_v2 {
    match cfg.promo {
      GenV2PromoKind::PromoIntToFloat =>
        @core.Property::float("credit", nullable=false)
      GenV2PromoKind::PromoIntToDecimal
      | GenV2PromoKind::PromoCombinedWithCheck =>
        @core.Property::decimal("credit", precision=18, scale=4, nullable=false)
      _ => @core.Property::int("credit", nullable=false)
    }
  } else {
    @core.Property::int("credit", nullable=false)
  }
  let balance_prop = if is_v2 {
    match cfg.promo {
      GenV2PromoKind::PromoDecimalWidening
      | GenV2PromoKind::PromoCombinedWithCheck =>
        @core.Property::decimal(
          "balance",
          precision=18,
          scale=4,
          nullable=false,
        )
      _ =>
        @core.Property::decimal(
          "balance",
          precision=10,
          scale=2,
          nullable=false,
        )
    }
  } else {
    @core.Property::decimal("balance", precision=10, scale=2, nullable=false)
  }

  let acct_props : Array[@core.Property] = [
    @core.Property::string("code", nullable=false),
    @core.Property::string("label", nullable=false),
    credit_prop,
    balance_prop,
    @core.Property::boolean(
      "active",
      nullable=false,
      default_value=Some(@core.DefaultValueSpec::literal(Json::boolean(true))),
    ),
    @core.Property::string("primary_profile_id", nullable=true),
    @core.Property::string("job_state", nullable=false),
    @core.Property::int("job_version", nullable=false),
    @core.Property::int("manual_cnt", nullable=false),
    @core.Property::string("manual_profile_tag", nullable=true),
    @core.Property::timestamp("due_at", nullable=true),
    // The process takes it over, and it may be null from then on. Where the migration is to go in
    // batches it may be from the beginning: to let a column be null takes the one transaction.
    @core.Property::int(
      "trig_fence",
      nullable=cfg.inject_batch_fault,
      default_value=Some(@core.DefaultValueSpec::literal(Json::number(0.0))),
    ),
  ]

  if is_v2 {
    // New fact properties exercising both set-based SQL backfill (Literal Int/Decimal, NowMs)
    // and Keyset cursor batched callback backfill (backfill generator)
    acct_props.push(
      @core.Property::int(
        "added_lit",
        default_value=Some(@core.DefaultValueSpec::literal(Json::number(42.0))),
      ),
    )
    acct_props.push(
      @core.Property::decimal(
        "added_dec",
        precision=12,
        scale=2,
        default_value=Some(
          @core.DefaultValueSpec::literal(Json::string("12.50")),
        ),
      ),
    )
    acct_props.push(
      @core.Property::timestamp(
        "added_ts",
        default_value=Some(@core.DefaultValueSpec::NowMs),
      ),
    )
    acct_props.push(
      @core.Property::string("added_gen").backfilled_by("v2_gen_code"),
    )
    // New v2 derived properties bound via external SchemaModule
    acct_props.push(@core.Property::int("order_cnt", nullable=true))
    acct_props.push(
      @core.Property::decimal("order_sum", precision=18, scale=4, nullable=true),
    )
    acct_props.push(@core.Property::string("profile_tag", nullable=true))
    acct_props.push(@core.Property::int("profile_tier", nullable=true))
    if cfg.add_extremum_ops {
      acct_props.push(
        @core.Property::decimal(
          "order_min",
          precision=18,
          scale=4,
          nullable=true,
        ),
      )
      acct_props.push(
        @core.Property::decimal(
          "order_max",
          precision=18,
          scale=4,
          nullable=true,
        ),
      )
      acct_props.push(
        @core.Property::decimal(
          "latest_amt",
          precision=18,
          scale=4,
          nullable=true,
        ),
      )
    }
  }

  let acct_checks : Array[@core.CheckConstraint] = if is_v2 &&
    cfg.promo == GenV2PromoKind::PromoCombinedWithCheck {
    [
      @core.CheckConstraint::new(
        "chk_credit_nonneg",
        @core.ScalarExpr::gte(
          @core.ScalarExpr::col("credit"),
          @core.ScalarExpr::int(0L),
        ),
      ),
    ]
  } else {
    []
  }
  let acct_indexes : Array[@core.IndexSpec] = if is_v2 {
    [@core.IndexSpec::new("idx_acct_code", ["code"])]
  } else {
    []
  }

  let ent_acct = @core.Entity::new(
    "V2Account",
    properties=acct_props,
    check_constraints=acct_checks,
    indexes=acct_indexes,
  )
  let ent_profile = @core.Entity::new("V2Profile", properties=[
    @core.Property::string("tag", nullable=false),
    @core.Property::int("tier", nullable=false),
  ])
  let order_indexes : Array[@core.IndexSpec] = if is_v2 && cfg.add_partial_index {
    [
      @core.IndexSpec::new(
        "idx_order_paid_acct",
        ["acct_code"],
        where_clause=Some(
          @core.BoolExp::atom("status", @core.MatchOp::eq(Json::string("paid"))),
        ),
      ),
    ]
  } else {
    []
  }
  let ent_order = @core.Entity::new(
    "V2Order",
    properties=[
      @core.Property::string("acct_code", nullable=false),
      @core.Property::decimal("amount", precision=18, scale=4, nullable=false),
      @core.Property::int("seq_no", nullable=false),
      @core.Property::string("status", nullable=false),
    ],
    indexes=order_indexes,
  )
  let ent_job_event = @core.Entity::new("V2JobEvent", properties=[
    @core.Property::string("account_id", nullable=false),
    @core.Property::string("action", nullable=false),
  ])

  let dicts : Array[@core.RealDictionary] = []
  if !is_v2 || !cfg.remove_legacy_global {
    dicts.push(
      @core.RealDictionary::new("v2_legacy_order_cnt", @core.ScalarType::Int),
    )
  }
  if is_v2 {
    dicts.push(
      @core.RealDictionary::new("v2_active_acct_cnt", @core.ScalarType::Int),
    )
  }

  let create_order_interaction = @core.Interaction::new(
    name="CreateV2Order",
    action=@core.Action::new("create", kind=@core.ActionKind::Create),
    data=Some(@core.Data::new("V2Order")),
    visibility=@core.InteractionVisibility::Protected,
  )

  let mod_core = @core.SchemaModule::new(
    "v2_fuzz_core",
    entities=[ent_acct, ent_profile, ent_order, ent_job_event],
    dictionaries=dicts,
    interactions=[create_order_interaction],
  )

  let join_key = @core.JoinKeySpec::equi_join([
    @core.KeyEquiJoinPair::new(
      host_property="code",
      source_property="acct_code",
    ),
  ])

  let bindings : Array[@core.ComputationBinding] = []
  if !is_v2 || !cfg.remove_legacy_global {
    bindings.push(
      @core.ComputationBinding::new(
        target=@core.BindingTarget::Global("v2_legacy_order_cnt"),
        spec=@core.ComputationSpec::Count(
          @core.CountSpec::new(record_name="V2Order"),
        ),
        version=Some("v1"),
      ),
    )
  }
  if is_v2 {
    bindings.push(
      @core.ComputationBinding::new(
        target=@core.BindingTarget::Global("v2_active_acct_cnt"),
        spec=@core.ComputationSpec::Count(
          @core.CountSpec::new(
            record_name="V2Account",
            match_exp=Some(
              @core.BoolExp::atom(
                "active",
                @core.MatchOp::eq(Json::boolean(true)),
              ),
            ),
          ),
        ),
        version=Some("v2"),
      ),
    )
    bindings.push(
      @core.ComputationBinding::new(
        target=@core.BindingTarget::Property(
          record="V2Account",
          property="order_cnt",
        ),
        spec=@core.ComputationSpec::Count(
          @core.CountSpec::new(record_name="V2Order"),
        ),
        join_key=Some(join_key),
        version=Some("v2"),
      ),
    )
    bindings.push(
      @core.ComputationBinding::new(
        target=@core.BindingTarget::Property(
          record="V2Account",
          property="order_sum",
        ),
        spec=@core.ComputationSpec::Summation(
          @core.SummationSpec::new(record_name="V2Order", value_field="amount"),
        ),
        join_key=Some(join_key),
        version=Some("v2"),
      ),
    )
    bindings.push(
      @core.ComputationBinding::new(
        id=Some("v2_acct_profile_lookup"),
        target=@core.BindingTarget::Properties(record="V2Account", properties=[
          "profile_tag", "profile_tier",
        ]),
        spec=@core.ComputationSpec::Lookup(
          @core.LookupSpec::new(
            pointer_property="primary_profile_id",
            target_entity="V2Profile",
            projections=[
              @core.LookupProjectionField::new(
                host_property="profile_tag",
                target_property="tag",
              ),
              @core.LookupProjectionField::new(
                host_property="profile_tier",
                target_property="tier",
              ),
            ],
          ),
        ),
        version=Some("v2"),
      ),
    )
    if cfg.add_extremum_ops {
      bindings.push(
        @core.ComputationBinding::new(
          target=@core.BindingTarget::Property(
            record="V2Account",
            property="order_min",
          ),
          spec=@core.ComputationSpec::Min(
            @core.MinSpec::new(
              record_name="V2Order",
              value_field="amount",
              join_key=Some(join_key),
            ),
          ),
          join_key=Some(join_key),
          version=Some("v2"),
        ),
      )
      bindings.push(
        @core.ComputationBinding::new(
          target=@core.BindingTarget::Property(
            record="V2Account",
            property="order_max",
          ),
          spec=@core.ComputationSpec::Max(
            @core.MaxSpec::new(
              record_name="V2Order",
              value_field="amount",
              join_key=Some(join_key),
            ),
          ),
          join_key=Some(join_key),
          version=Some("v2"),
        ),
      )
      bindings.push(
        @core.ComputationBinding::new(
          target=@core.BindingTarget::Property(
            record="V2Account",
            property="latest_amt",
          ),
          spec=@core.ComputationSpec::LatestBy(
            @core.LatestBySpec::new(
              record_name="V2Order",
              order_field="seq_no",
              value_field="amount",
              join_key=Some(join_key),
            ),
          ),
          join_key=Some(join_key),
          version=Some("v2"),
        ),
      )
    }
    // Optional ComputationTakeover target (Lookup / Keyed GroupBy / RecordStateMachine Properties)
    match cfg.takeover {
      GenV2TakeoverKind::TakeoverLookupBackfill
      | GenV2TakeoverKind::TakeoverLookupPreserve =>
        bindings.push(
          @core.ComputationBinding::new(
            target=@core.BindingTarget::Property(
              record="V2Account",
              property="manual_profile_tag",
            ),
            spec=@core.ComputationSpec::Lookup(
              @core.LookupSpec::new(
                pointer_property="primary_profile_id",
                target_entity="V2Profile",
                projections=[
                  @core.LookupProjectionField::new(
                    host_property="manual_profile_tag",
                    target_property="tag",
                  ),
                ],
              ),
            ),
            version=Some("v2"),
          ),
        )
      GenV2TakeoverKind::TakeoverGroupByBackfill
      | GenV2TakeoverKind::TakeoverGroupByPreserve =>
        bindings.push(
          @core.ComputationBinding::new(
            target=@core.BindingTarget::Property(
              record="V2Account",
              property="manual_cnt",
            ),
            spec=@core.ComputationSpec::Count(
              @core.CountSpec::new(record_name="V2Order"),
            ),
            join_key=Some(join_key),
            version=Some("v2"),
          ),
        )
      GenV2TakeoverKind::TakeoverRsmBackfill
      | GenV2TakeoverKind::TakeoverRsmPreserve =>
        bindings.push(
          @core.ComputationBinding::new(
            id=Some("v2_acct_job_rsm"),
            target=@core.BindingTarget::Properties(record="V2Account", properties=[
              "job_state", "job_version",
            ]),
            spec=@core.ComputationSpec::RecordStateMachine(
              @core.RecordStateMachineSpec::new(
                state_property="job_state",
                owned_properties=["job_version"],
                states=[
                  @core.StateNodeSpec::new("idle"),
                  @core.StateNodeSpec::new("running"),
                  @core.StateNodeSpec::new("done"),
                ],
                initial_state="idle",
                transfers=[
                  @core.RecordStateTransferSpec::new(
                    current="idle",
                    next="running",
                    trigger_record="V2JobEvent",
                    target_id_path="account_id",
                    trigger_match=Some(
                      @core.BoolExp::atom(
                        "action",
                        @core.MatchOp::eq(Json::string("start")),
                      ),
                    ),
                    patch_fields=[
                      @core.FieldPatchSpec::new(
                        property="job_version",
                        expr=@core.FieldPatchExpr::IncrementInt(
                          field="job_version",
                          delta=1L,
                        ),
                      ),
                    ],
                  ),
                  @core.RecordStateTransferSpec::new(
                    current="running",
                    next="done",
                    trigger_record="V2JobEvent",
                    target_id_path="account_id",
                    trigger_match=Some(
                      @core.BoolExp::atom(
                        "action",
                        @core.MatchOp::eq(Json::string("finish")),
                      ),
                    ),
                    patch_fields=[
                      @core.FieldPatchSpec::new(
                        property="job_version",
                        expr=@core.FieldPatchExpr::IncrementInt(
                          field="job_version",
                          delta=1L,
                        ),
                      ),
                    ],
                  ),
                ],
                version_property=Some("job_version"),
              ),
            ),
            version=Some("v2"),
          ),
        )
      GenV2TakeoverKind::TakeoverNone => ()
    }
  }

  let policies : Array[@core.PolicyBinding] = [
    @core.PolicyBinding::new(
      interaction_name="CreateV2Order",
      conditions=@core.Conditions::single(
        @core.Condition::new(
          "order_v1_guard",
          predicate=Some(
            @core.BoolExp::atom(
              "status",
              @core.MatchOp::ne(Json::string("blocked")),
            ),
          ),
        ),
      ),
    ),
  ]
  if is_v2 && cfg.add_policy_v2 {
    policies.push(
      @core.PolicyBinding::new(
        interaction_name="CreateV2Order",
        conditions=@core.Conditions::single(
          @core.Condition::new(
            "order_v2_extra_guard",
            predicate=Some(
              @core.BoolExp::atom(
                "seq_no",
                @core.MatchOp::gt(Json::number(0.0)),
              ),
            ),
          ),
        ),
      ),
    )
  }

  let outboxes : Array[@core.OutboxSpec] = if is_v2 &&
    cfg.add_outbox_and_trigger {
    [
      @core.OutboxSpec::new(
        name="v2_order_events",
        topic="orders.created",
        source_record="V2Order",
      ),
    ]
  } else {
    []
  }
  let triggers : Array[@core.ScheduledTriggerSpec] = if is_v2 &&
    cfg.add_outbox_and_trigger {
    [
      @core.ScheduledTriggerSpec::new(
        name="v2_acct_due",
        host_entity="V2Account",
        due_at_property="due_at",
        fence_property=Some("trig_fence"),
      ),
    ]
  } else {
    []
  }
  // What advances the fence of the trigger: an application column in v1
  let processes : Array[@core.ExternalProcessSpec] = if is_v2 &&
    cfg.add_outbox_and_trigger {
    [
      @core.ExternalProcessSpec::new(
        name="v2_acct_attempts",
        host_entity="V2Account",
        attempt_fence_property="trig_fence",
        outbox_topic="accounts.attempts",
      ),
    ]
  } else {
    []
  }

  if relocate_modules {
    // Split bindings & policies across DIFFERENT module names to verify module-agnostic AST signatures
    let half = bindings.length() / 2
    let b1 : Array[@core.ComputationBinding] = []
    let b2 : Array[@core.ComputationBinding] = []
    for i = 0; i < bindings.length(); i = i + 1 {
      if i < half {
        b1.push(bindings[i])
      } else {
        b2.push(bindings[i])
      }
    }
    let mod_reloc_1 = @core.SchemaModule::new(
      "v2_fuzz_relocated_alpha",
      computation_bindings=b1,
      policy_bindings=policies,
      outboxes~,
    )
    let mod_reloc_2 = @core.SchemaModule::new(
      "v2_fuzz_relocated_beta",
      computation_bindings=b2,
      scheduled_triggers=triggers,
      external_processes=processes,
    )
    @core.Schema::compile([mod_core, mod_reloc_1, mod_reloc_2])
  } else {
    let mod_rules = @core.SchemaModule::new(
      "v2_fuzz_rules_main",
      computation_bindings=bindings,
      outboxes~,
      scheduled_triggers=triggers,
      external_processes=processes,
    )
    let mod_policies = @core.SchemaModule::new(
      "v2_fuzz_policies_main",
      policy_bindings=policies,
    )
    @core.Schema::compile([mod_core, mod_rules, mod_policies])
  }
}

///|
fn gen_v2_make_handlers() -> MigrationHandlers {
  let gens : Map[
    String,
    (String, String, @storage.Record, Int64) -> @driver.SqlValue raise MigrationError,
  ] = Map([
    (
      "v2_gen_code",
      fn(_ent, _prop, rec, _now_ms) {
        let code = mig_fuzz_sql_text(rec.get("code"))
        @driver.SqlValue::Text("gen:" + code)
      },
    ),
  ])
  let rsm_ctx = "properties:V2Account:job_state,job_version"
  let er : Map[String, EventRebuildHandlerFn] = Map([
    (
      rsm_ctx,
      async fn(hctx) raise MigrationError {
        let _ = hctx.controller.get_global_value("v2_active_acct_cnt") catch {
          err => raise MigrationError::Runtime(err)
        }
        let is_active = match hctx.record {
          Some(rec) =>
            match rec.get("active") {
              Some(@driver.SqlValue::Bool(b)) => b
              Some(@driver.SqlValue::Int(i)) => i != 0L
              _ => false
            }
          None => false
        }
        if is_active {
          Some(
            @driver.SqlValue::Text("{\"job_state\":\"idle\",\"job_version\":1}"),
          )
        } else {
          Some(
            @driver.SqlValue::Text("{\"job_state\":\"done\",\"job_version\":2}"),
          )
        }
      },
    ),
  ])
  MigrationHandlers::new(default_generators=gens, event_rebuild=er)
}

///|
fn gen_v2_build_decisions(
  diff : MigrationDiff,
  cfg : GenV2SeedConfig,
) -> Array[MigrationDecision] {
  let strat_ov : Map[String, String] = Map([])
  let er_ctxs : Map[String, Bool] = Map([])
  match cfg.takeover {
    GenV2TakeoverKind::TakeoverLookupBackfill =>
      strat_ov.set(
        "V2Account.manual_profile_tag",
        TakeoverStrategy::TakeoverWithBackfill.as_str(),
      )
    GenV2TakeoverKind::TakeoverLookupPreserve =>
      strat_ov.set(
        "V2Account.manual_profile_tag",
        TakeoverStrategy::TakeoverPreserveExisting.as_str(),
      )
    GenV2TakeoverKind::TakeoverGroupByBackfill =>
      strat_ov.set(
        "V2Account.manual_cnt",
        TakeoverStrategy::TakeoverWithBackfill.as_str(),
      )
    GenV2TakeoverKind::TakeoverGroupByPreserve =>
      strat_ov.set(
        "V2Account.manual_cnt",
        TakeoverStrategy::TakeoverPreserveExisting.as_str(),
      )
    GenV2TakeoverKind::TakeoverRsmBackfill => {
      let ctx = "properties:V2Account:job_state,job_version"
      strat_ov.set(ctx, TakeoverStrategy::TakeoverWithBackfill.as_str())
      er_ctxs.set(ctx, true)
    }
    GenV2TakeoverKind::TakeoverRsmPreserve =>
      strat_ov.set(
        "properties:V2Account:job_state,job_version",
        TakeoverStrategy::TakeoverPreserveExisting.as_str(),
      )
    GenV2TakeoverKind::TakeoverNone => ()
  }
  mig_fuzz_build_decisions(
    diff,
    takeover_strategy_overrides=strat_ov,
    event_rebuild_contexts=er_ctxs,
  )
}

///|
priv struct GenV2SeededAccount {
  code : String
  label : String
  credit : Int64
  balance_raw : String
  active : Bool
  profile_idx : Int32?
  job_state : String
  job_version : Int64
  manual_cnt : Int64
  manual_profile_tag : String?
}

///|
priv struct GenV2SeededOrder {
  acct_code : String
  amount_raw : String
  seq_no : Int64
  status : String
}

///|
async fn run_v2_modular_generative_fuzz_seed(
  backend_label : String,
  sqlite_path : String?,
  pg_url : String?,
  seed : Int32,
  bad_truth~ : GenV2BadTruth = GenV2BadTruth::NoFault,
) -> Unit {
  let is_pg = pg_url is Some(_)
  let rng = MigFuzzRng::new(seed * 31337 + 97)
  let cfg = gen_v2_pick_config(seed, rng, bad_truth)
  let clock = @runtime.ManualClock::new(
    initial_ms=1750000000000L + seed.to_int64() * 1000L,
  )
  let engine = MigrationEngine::new()
  let handlers = gen_v2_make_handlers()

  let fail_ctx = fn(step : String, msg : String) -> String {
    "[mig-v2-gen-fuzz backend=" +
    backend_label +
    " seed=" +
    seed.to_string() +
    " step=" +
    step +
    " promo=" +
    gen_v2_promo_label(cfg.promo) +
    " takeover=" +
    gen_v2_takeover_label(cfg.takeover) +
    " bs=" +
    cfg.batch_size.to_string() +
    (if cfg.inject_batch_fault { " batch-kill-resume" } else { "" }) +
    "] " +
    msg
  }

  let reset_backend = async fn() -> Unit {
    match (sqlite_path, pg_url) {
      (Some(p), None) => mig_fuzz_reset_sqlite_file(p)
      (None, Some(u)) => mig_fuzz_reset_pg(u)
      _ => fail(fail_ctx("init", "invalid backend config"))
    }
  }
  let open_driver = async fn() -> &@driver.DatabaseDriver {
    match (sqlite_path, pg_url) {
      (Some(p), None) => mig_fuzz_open_sqlite_file(p)
      (None, Some(u)) => @driver.PostgresDriver::open(u)
      _ => fail(fail_ctx("open", "invalid backend config"))
    }
  }

  let v1_schema = gen_v2_build_schema(cfg, false, false)
  let v2_schema = gen_v2_build_schema(cfg, true, false)
  let v2_schema_relocated = gen_v2_build_schema(cfg, true, true)

  // ---- Oracle 0: Cross-module relocation AST/version signature stability ----
  let m_v2 = engine.build_manifest(v2_schema)
  let m_reloc_raw = engine.build_manifest(v2_schema_relocated)
  let m_reloc = if bad_truth == GenV2BadTruth::CrossModuleSignatureDrift {
    { ..m_reloc_raw, model_hash: m_reloc_raw.model_hash + ":mod_drift", }
  } else {
    m_reloc_raw
  }
  if m_v2.model_hash != m_reloc.model_hash {
    fail(
      fail_ctx(
        "oracle-v2-cross-module-sig",
        "module relocation drifted model_hash: main=" +
        m_v2.model_hash +
        " relocated=" +
        m_reloc.model_hash,
      ),
    )
  }
  if m_v2.computations.length() != m_reloc.computations.length() {
    fail(
      fail_ctx(
        "oracle-v2-cross-module-sig", "module relocation changed computation count",
      ),
    )
  }
  for i = 0; i < m_v2.computations.length(); i = i + 1 {
    if m_v2.computations[i].signature != m_reloc.computations[i].signature ||
      m_v2.computations[i].id != m_reloc.computations[i].id {
      fail(
        fail_ctx(
          "oracle-v2-cross-module-sig",
          "computation signature drifted across module relocation for " +
          m_v2.computations[i].id,
        ),
      )
    }
  }

  reset_backend()

  // ---- Phase 1: Install v1 + seed multi-batch live data ----
  let drv_v1 = open_driver()
  let ctrl_v1 = gen_fuzz_build_controller(v1_schema, drv_v1, clock)
  let _ = engine.setup(ctrl_v1, options=SetupMigrationOptions::install())

  let profile_specs : Array[(String, Int64)] = [
    ("gold_" + seed.to_string(), 3L),
    ("silver_" + seed.to_string(), 2L),
    ("bronze_" + seed.to_string(), 1L),
  ]
  let profile_ids : Array[String] = []
  for ps in profile_specs {
    let p = ctrl_v1
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "V2Profile",
        Map([
          ("tag", @driver.SqlValue::Text(ps.0)),
          ("tier", @driver.SqlValue::Int(ps.1)),
        ]),
      )
    profile_ids.push(p.id().unwrap_or(""))
  }

  let seeded_accts : Array[GenV2SeededAccount] = []
  let states_pool = ["idle", "running", "done"]
  for i = 0; i < cfg.acct_count; i = i + 1 {
    let code = "ac_" +
      (if i < 10 { "0" + i.to_string() } else { i.to_string() })
    let label = "lbl_" + seed.to_string() + "_" + i.to_string()
    let credit = (10 + rng.next_int(500)).to_int64()
    let cents = 100 + rng.next_int(99999)
    let balance_raw = (cents / 100).to_string() +
      "." +
      (if cents % 100 < 10 {
        "0" + (cents % 100).to_string()
      } else {
        (cents % 100).to_string()
      })
    let active = rng.chance(3, 4)
    let profile_idx : Int32? = if i % 4 == 0 {
      None
    } else {
      Some(rng.next_int(profile_ids.length()))
    }
    let job_state = states_pool[rng.next_int(states_pool.length())]
    let job_version = rng.next_int(5).to_int64()
    let manual_cnt = rng.next_int(9).to_int64()
    let manual_profile_tag : String? = if i % 3 == 0 {
      None
    } else {
      Some("hist_tag_" + i.to_string())
    }
    let fields : Map[String, @driver.SqlValue] = Map([
      ("code", @driver.SqlValue::Text(code)),
      ("label", @driver.SqlValue::Text(label)),
      ("credit", @driver.SqlValue::Int(credit)),
      ("balance", @driver.SqlValue::Decimal(mig_fuzz_decimal(balance_raw))),
      ("active", @driver.SqlValue::Bool(active)),
      ("job_state", @driver.SqlValue::Text(job_state)),
      ("job_version", @driver.SqlValue::Int(job_version)),
      ("manual_cnt", @driver.SqlValue::Int(manual_cnt)),
      ("trig_fence", @driver.SqlValue::Int(0L)),
    ])
    match profile_idx {
      Some(pi) =>
        fields.set(
          "primary_profile_id",
          @driver.SqlValue::Text(profile_ids[pi]),
        )
      None => fields.set("primary_profile_id", @driver.SqlValue::Null)
    }
    match manual_profile_tag {
      Some(mt) => fields.set("manual_profile_tag", @driver.SqlValue::Text(mt))
      None => fields.set("manual_profile_tag", @driver.SqlValue::Null)
    }
    let _ = ctrl_v1
      .test_writer(@test_support.TestCap::mint())
      .create_fact("V2Account", fields)
    seeded_accts.push({
      code,
      label,
      credit,
      balance_raw,
      active,
      profile_idx,
      job_state,
      job_version,
      manual_cnt,
      manual_profile_tag,
    })
  }

  let seeded_orders : Array[GenV2SeededOrder] = []
  let order_count = cfg.acct_count + 12
  for oi = 0; oi < order_count; oi = oi + 1 {
    // Keep last 2 accounts with 0 orders to always exercise empty-group semantics!
    let target_acct_idx = rng.next_int(cfg.acct_count - 2)
    let acct_code = seeded_accts[target_acct_idx].code
    let whole = 1 + rng.next_int(400)
    let frac = rng.next_int(10000)
    let frac_s = if frac < 10 {
      "000" + frac.to_string()
    } else if frac < 100 {
      "00" + frac.to_string()
    } else if frac < 1000 {
      "0" + frac.to_string()
    } else {
      frac.to_string()
    }
    let amount_raw = whole.to_string() + "." + frac_s
    let seq_no = (oi + 1).to_int64()
    let status = if rng.chance(1, 2) { "paid" } else { "open" }
    let _ = ctrl_v1
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "V2Order",
        Map([
          ("acct_code", @driver.SqlValue::Text(acct_code)),
          ("amount", @driver.SqlValue::Decimal(mig_fuzz_decimal(amount_raw))),
          ("seq_no", @driver.SqlValue::Int(seq_no)),
          ("status", @driver.SqlValue::Text(status)),
        ]),
      )
    seeded_orders.push({ acct_code, amount_raw, seq_no, status, })
  }
  drv_v1.close()

  // ---- Phase 2: Migrate v1 -> v2 (small batch_size Keyset short-tx + mid-batch kill-resume) ----
  let mut final_plan : MigrationPlan? = None
  let mut resumed_batches : Int32 = 0
  if cfg.inject_batch_fault {
    let drv_try1 = open_driver()
    let ctrl_try1 = gen_fuzz_build_controller(v2_schema, drv_try1, clock)
    let diff1 = engine.generate_migration_diff(ctrl_try1, handlers~)
    let approved1 = approve_migration_diff(
      diff1,
      gen_v2_build_decisions(diff1, cfg),
    )
    let batch_inj = MigrationFaultInjector::at_recompute_batch(
      batch_index=cfg.fault_batch_index,
    )
    let mut crashed = false
    try {
      let plan1 = engine.migrate(
        ctrl_try1,
        options=MigrationOptions::new(
          approved_diff=Some(approved1),
          handlers~,
          fault_injector=Some(batch_inj),
          batch_size=Some(cfg.batch_size),
        ),
      )
      final_plan = Some(plan1)
    } catch {
      MigrationError::FaultInjected(phase~, ..) =>
        if phase == "recompute-batch" {
          crashed = true
        } else {
          drv_try1.close()
          fail(
            fail_ctx(
              "v2-batch-fault",
              "expected recompute-batch fault, got phase=" + phase,
            ),
          )
        }
      err => {
        drv_try1.close()
        fail(
          fail_ctx(
            "v2-batch-fault",
            "unexpected non-fault error on first migrate: " + err.message(),
          ),
        )
      }
    }
    if !crashed {
      drv_try1.close()
      fail(
        fail_ctx(
          "v2-batch-fault",
          "expected at_recompute_batch(" +
          cfg.fault_batch_index.to_string() +
          ") to trigger on " +
          cfg.acct_count.to_string() +
          " rows with batch_size=" +
          cfg.batch_size.to_string(),
        ),
      )
    }
    // Verify durable checkpoint_json persisted in _MigrationRunState_
    let mid_run = load_latest_migration_run(drv_try1)
    match mid_run {
      Some(r) =>
        if r.checkpoint_json is None {
          drv_try1.close()
          fail(
            fail_ctx(
              "v2-batch-checkpoint", "expected persisted checkpoint_json in _MigrationRunState_ after batch fault",
            ),
          )
        }
      None => {
        drv_try1.close()
        fail(
          fail_ctx(
            "v2-batch-checkpoint", "missing _MigrationRunState_ after batch fault",
          ),
        )
      }
    }
    drv_try1.close()

    // Resume on brand-new driver + brand-new Controller (alternate relocated schema too!)
    let drv_res = open_driver()
    let resume_schema = if seed % 4 == 0 {
      v2_schema_relocated
    } else {
      v2_schema
    }
    let ctrl_res = gen_fuzz_build_controller(resume_schema, drv_res, clock)
    try {
      let plan2 = engine.migrate(
        ctrl_res,
        options=MigrationOptions::new(
          approved_diff=Some(approved1),
          handlers~,
          batch_size=Some(cfg.batch_size),
        ),
      )
      resumed_batches = plan2.execution_stats.keyset_batches_executed
      final_plan = Some(plan2)
    } catch {
      err => {
        drv_res.close()
        fail(
          fail_ctx(
            "v2-batch-resume",
            "batch kill-resume failed to converge: " + err.message(),
          ),
        )
      }
    }
    drv_res.close()
  } else {
    let drv_mig = open_driver()
    let ctrl_mig = gen_fuzz_build_controller(v2_schema, drv_mig, clock)
    let diff = engine.generate_migration_diff(ctrl_mig, handlers~)
    let approved = approve_migration_diff(
      diff,
      gen_v2_build_decisions(diff, cfg),
    )
    try {
      let plan = engine.migrate(
        ctrl_mig,
        options=MigrationOptions::new(
          approved_diff=Some(approved),
          handlers~,
          batch_size=Some(cfg.batch_size),
        ),
      )
      final_plan = Some(plan)
    } catch {
      err => {
        drv_mig.close()
        fail(fail_ctx("v2-migrate", "v2 migrate failed: " + err.message()))
      }
    }
    drv_mig.close()
  }

  // ---- Oracle 1: White-box MigrationExecutionStats ----
  match final_plan {
    Some(p) => {
      let atomic_coupled = (
          cfg.add_outbox_and_trigger && !cfg.inject_batch_fault
        ) ||
        gen_v2_one_transaction(cfg.promo, cfg.takeover)
      if p.execution_stats.used_batched_short_tx != !atomic_coupled {
        fail(
          fail_ctx(
            "oracle-v2-exec-stats",
            "used_batched_short_tx=" +
            p.execution_stats.used_batched_short_tx.to_string() +
            " expected=" +
            (!atomic_coupled).to_string(),
          ),
        )
      }
      if p.execution_stats.max_batch_rows_read > cfg.batch_size {
        fail(
          fail_ctx(
            "oracle-v2-exec-stats",
            "max_batch_rows_read=" +
            p.execution_stats.max_batch_rows_read.to_string() +
            " exceeded batch_size=" +
            cfg.batch_size.to_string(),
          ),
        )
      }
      if !cfg.inject_batch_fault &&
        p.execution_stats.set_based_sql_backfills < 1 {
        fail(
          fail_ctx(
            "oracle-v2-exec-stats",
            "expected set_based_sql_backfills >= 1, got " +
            p.execution_stats.set_based_sql_backfills.to_string(),
          ),
        )
      }
      if cfg.inject_batch_fault && resumed_batches < 1 {
        fail(
          fail_ctx(
            "oracle-v2-exec-stats",
            "expected resumed keyset_batches_executed >= 1, got " +
            resumed_batches.to_string(),
          ),
        )
      }
    }
    None =>
      fail(fail_ctx("oracle-v2-exec-stats", "missing final MigrationPlan"))
  }

  // ---- Phase 3: Open fresh v2 Controller & inject optional v2 bad-truths ----
  let drv_v2 = open_driver()
  if !is_pg {
    // On SQLite verify PRAGMA foreign_keys == 1 and PRAGMA foreign_key_check empty
    let fk_rows = drv_v2.query("PRAGMA foreign_keys", [])
    let fk_on = match fk_rows.get(0) {
      Some(r) =>
        match r.get_at(0) {
          Some(v) => sql_value_to_int64(v)
          None => 0L
        }
      None => 0L
    }
    if fk_on != 1L {
      drv_v2.close()
      fail(
        fail_ctx(
          "oracle-v2-sqlite-fk", "PRAGMA foreign_keys was not restored to 1",
        ),
      )
    }
    let fk_check = drv_v2.query("PRAGMA foreign_key_check", [])
    if fk_check.length() > 0 {
      drv_v2.close()
      fail(
        fail_ctx(
          "oracle-v2-sqlite-fk",
          "PRAGMA foreign_key_check reported " +
          fk_check.length().to_string() +
          " violations",
        ),
      )
    }
  }
  let ctrl_v2 = gen_fuzz_build_controller(v2_schema, drv_v2, clock)
  let attach_out = engine.setup(
    ctrl_v2,
    options=SetupMigrationOptions::attach(),
  )
  let superset_viols = find_catalog_superset_violations(
    ctrl_v2.storage(@kernel.Cap::mint()),
    drv_v2,
    m_v2,
  )
  if attach_out.mode != Some(SetupManifestMode::Exact) ||
    superset_viols.length() > 0 {
    drv_v2.close()
    fail(
      fail_ctx(
        "oracle-v2-attach",
        "v2 attach not Exact or superset violations: " +
        @debug.to_string(superset_viols),
      ),
    )
  }

  // Optional v2 bad-truth injections right before oracle evaluation (for v2 bad-truth sensitivity qualification)
  match bad_truth {
    GenV2BadTruth::MissingManagedIndex => {
      let managed_idxs = ctrl_v2
        .storage(@kernel.Cap::mint())
        .table_map(@kernel.Cap::mint())
        .managed_indexes()
      if managed_idxs.length() == 0 {
        drv_v2.close()
        fail(
          fail_ctx(
            "bad-truth-setup", "expected at least one managed secondary index for MissingManagedIndex",
          ),
        )
      }
      let target_idx = managed_idxs[0].physical_name
      let q_idx = drv_v2.dialect().quote_identifier(target_idx)
      let _ = drv_v2.execute("DROP INDEX " + q_idx, [])
    }
    GenV2BadTruth::ColumnPromotionScaleDrift => {
      // Corrupt one promoted Decimal row's scale/value right before promotion oracle
      let rows = ctrl_v2.find_records("V2Account")
      if rows.length() > 0 {
        let id0 = rows[0].id().unwrap_or("")
        let q_tbl = drv_v2.dialect().quote_identifier("V2Account")
        if is_pg {
          let _ = drv_v2.execute(
            "UPDATE " + q_tbl + " SET \"credit\" = 0.0123 WHERE \"id\" = $1",
            [@driver.SqlValue::Text(id0)],
          )
        } else {
          let _ = drv_v2.execute(
            "UPDATE " + q_tbl + " SET \"credit\" = 123 WHERE \"id\" = ?",
            [@driver.SqlValue::Text(id0)],
          )
        }
      }
    }
    GenV2BadTruth::KeysetBatchResumeRowOmitted => {
      // Simulate a later Keyset cursor batch omitting the last account's backfill
      let rows = ctrl_v2.find_records("V2Account")
      if rows.length() > 0 {
        let last_id = rows[rows.length() - 1].id().unwrap_or("")
        let q_tbl = drv_v2.dialect().quote_identifier("V2Account")
        if is_pg {
          let _ = drv_v2.execute(
            "UPDATE " +
            q_tbl +
            " SET \"added_gen\" = '__omitted_batch_row__' WHERE \"id\" = $1",
            [@driver.SqlValue::Text(last_id)],
          )
        } else {
          let _ = drv_v2.execute(
            "UPDATE " +
            q_tbl +
            " SET \"added_gen\" = '__omitted_batch_row__' WHERE \"id\" = ?",
            [@driver.SqlValue::Text(last_id)],
          )
        }
      }
    }
    _ => ()
  }

  // ---- Oracle 2: Catalog, constraint, managed index & system table reconciliation ----
  let mig_catalog = introspect_database_catalog(drv_v2)
  let c_viols = find_constraint_reconciliation_violations(
    ctrl_v2.storage(@kernel.Cap::mint()),
    mig_catalog,
  )
  if c_viols.length() > 0 {
    drv_v2.close()
    fail(
      fail_ctx(
        "oracle-v2-constraints",
        "constraint reconciliation violations: " + @debug.to_string(c_viols),
      ),
    )
  }
  let idx_viols = find_managed_index_reconciliation_violations(
    ctrl_v2.storage(@kernel.Cap::mint()),
    mig_catalog,
  )
  if idx_viols.length() > 0 {
    drv_v2.close()
    fail(
      fail_ctx(
        "oracle-v2-managed-index",
        "managed index reconciliation violations: " +
        @debug.to_string(idx_viols),
      ),
    )
  }
  if cfg.add_outbox_and_trigger {
    let ob_tbl = @async_computations.outbox_table_name
    let tr_tbl = @async_computations.scheduled_trigger_table_name
    if mig_catalog.tables.get(ob_tbl) is None ||
      mig_catalog.tables.get(tr_tbl) is None {
      drv_v2.close()
      fail(
        fail_ctx(
          "oracle-v2-system-tables", "expected _Outbox_ and _ScheduledTrigger_ tables in catalog after v2 migrate",
        ),
      )
    }
  }

  // ---- Oracle 3: Independent naive mathematical oracle for all v2 rows & operators ----
  let mig_acct_rows = ctrl_v2.find_records("V2Account")
  if mig_acct_rows.length() != seeded_accts.length() {
    drv_v2.close()
    fail(
      fail_ctx(
        "oracle-v2-row-count",
        "V2Account row count mismatch: actual=" +
        mig_acct_rows.length().to_string() +
        " expected=" +
        seeded_accts.length().to_string(),
      ),
    )
  }
  let mig_by_code : Map[String, @storage.Record] = Map([])
  for r in mig_acct_rows {
    mig_by_code.set(mig_fuzz_sql_text(r.get("code")), r)
  }
  let mig_active_cnt = ctrl_v2.get_global_value("v2_active_acct_cnt")
  let mut expected_active_cnt = 0L
  for sa in seeded_accts {
    if sa.active {
      expected_active_cnt = expected_active_cnt + 1L
    }
  }
  if !mig_fuzz_sql_eq(
      mig_active_cnt,
      Some(@driver.SqlValue::Int(expected_active_cnt)),
    ) {
    drv_v2.close()
    fail(
      fail_ctx(
        "oracle-v2-global-active",
        "v2_active_acct_cnt=" +
        mig_fuzz_sql_fmt(mig_active_cnt) +
        " expected=" +
        expected_active_cnt.to_string(),
      ),
    )
  }

  // Precompute per-account order aggregates independently
  let exp_order_cnt : Map[String, Int64] = Map([])
  let exp_order_sum : Map[String, @core.DecimalValue] = Map([])
  let exp_order_min : Map[String, @core.DecimalValue] = Map([])
  let exp_order_max : Map[String, @core.DecimalValue] = Map([])
  let exp_latest_seq : Map[String, Int64] = Map([])
  let exp_latest_amt : Map[String, @core.DecimalValue] = Map([])
  for o in seeded_orders {
    let dec = mig_fuzz_decimal(o.amount_raw)
    exp_order_cnt.set(
      o.acct_code,
      exp_order_cnt.get(o.acct_code).unwrap_or(0L) + 1L,
    )
    match exp_order_sum.get(o.acct_code) {
      Some(s) => exp_order_sum.set(o.acct_code, s.add(dec))
      None => exp_order_sum.set(o.acct_code, dec)
    }
    match exp_order_min.get(o.acct_code) {
      Some(mn) => if dec.compare(mn) < 0 { exp_order_min.set(o.acct_code, dec) }
      None => exp_order_min.set(o.acct_code, dec)
    }
    match exp_order_max.get(o.acct_code) {
      Some(mx) => if dec.compare(mx) > 0 { exp_order_max.set(o.acct_code, dec) }
      None => exp_order_max.set(o.acct_code, dec)
    }
    let prev_seq = exp_latest_seq.get(o.acct_code).unwrap_or(-1L)
    if o.seq_no > prev_seq {
      exp_latest_seq.set(o.acct_code, o.seq_no)
      exp_latest_amt.set(o.acct_code, dec)
    }
  }

  let zero_dec4 = mig_fuzz_decimal("0.0000")
  let added_dec_expected = mig_fuzz_decimal("12.50")
  for sa in seeded_accts {
    let rec = match mig_by_code.get(sa.code) {
      Some(r) => r
      None => {
        drv_v2.close()
        fail(fail_ctx("oracle-v2-missing-row", "missing V2Account " + sa.code))
      }
    }
    // Check promoted credit column exact value & scale
    let exp_credit : @driver.SqlValue = match cfg.promo {
      GenV2PromoKind::PromoIntToFloat =>
        @driver.SqlValue::Float(sa.credit.to_double())
      GenV2PromoKind::PromoIntToDecimal
      | GenV2PromoKind::PromoCombinedWithCheck =>
        @driver.SqlValue::Decimal(
          mig_fuzz_decimal(sa.credit.to_string() + ".0000"),
        )
      _ => @driver.SqlValue::Int(sa.credit)
    }
    if !mig_fuzz_sql_eq(rec.get("credit"), Some(exp_credit)) {
      drv_v2.close()
      fail(
        fail_ctx(
          "oracle-v2-promotion",
          sa.code +
          ".credit mismatch: actual=" +
          mig_fuzz_sql_fmt(rec.get("credit")) +
          " expected=" +
          mig_fuzz_sql_fmt(Some(exp_credit)),
        ),
      )
    }
    // Check promoted balance column exact value & scale
    let exp_balance_str = match cfg.promo {
      GenV2PromoKind::PromoDecimalWidening
      | GenV2PromoKind::PromoCombinedWithCheck => sa.balance_raw + "00"
      _ => sa.balance_raw
    }
    let exp_balance = @driver.SqlValue::Decimal(
      mig_fuzz_decimal(exp_balance_str),
    )
    if !mig_fuzz_sql_eq(rec.get("balance"), Some(exp_balance)) {
      drv_v2.close()
      fail(
        fail_ctx(
          "oracle-v2-promotion",
          sa.code +
          ".balance mismatch: actual=" +
          mig_fuzz_sql_fmt(rec.get("balance")) +
          " expected=" +
          mig_fuzz_sql_fmt(Some(exp_balance)),
        ),
      )
    }
    // Check default backfills (set-based Literal int/decimal, NowMs, Keyset backfill generator)
    if !mig_fuzz_sql_eq(rec.get("added_lit"), Some(@driver.SqlValue::Int(42L))) {
      drv_v2.close()
      fail(
        fail_ctx(
          "oracle-v2-default",
          sa.code +
          ".added_lit mismatch: " +
          mig_fuzz_sql_fmt(rec.get("added_lit")),
        ),
      )
    }
    if !mig_fuzz_sql_eq(
        rec.get("added_dec"),
        Some(@driver.SqlValue::Decimal(added_dec_expected)),
      ) {
      drv_v2.close()
      fail(
        fail_ctx(
          "oracle-v2-default",
          sa.code +
          ".added_dec mismatch: " +
          mig_fuzz_sql_fmt(rec.get("added_dec")),
        ),
      )
    }
    if !mig_fuzz_sql_eq(
        rec.get("added_ts"),
        Some(@driver.SqlValue::Int(ctrl_v2.now_ms())),
      ) {
      drv_v2.close()
      fail(
        fail_ctx(
          "oracle-v2-default",
          sa.code +
          ".added_ts mismatch: " +
          mig_fuzz_sql_fmt(rec.get("added_ts")),
        ),
      )
    }
    if !mig_fuzz_sql_eq(
        rec.get("added_gen"),
        Some(@driver.SqlValue::Text("gen:" + sa.code)),
      ) {
      drv_v2.close()
      fail(
        fail_ctx(
          "oracle-v2-keyset-batch",
          sa.code +
          ".added_gen mismatch: actual=" +
          mig_fuzz_sql_fmt(rec.get("added_gen")) +
          " expected=gen:" +
          sa.code,
        ),
      )
    }
    // Check Keyed GroupBy Count & Summation
    let oc = exp_order_cnt.get(sa.code).unwrap_or(0L)
    if !mig_fuzz_sql_eq(rec.get("order_cnt"), Some(@driver.SqlValue::Int(oc))) {
      drv_v2.close()
      fail(
        fail_ctx(
          "oracle-v2-groupby",
          sa.code +
          ".order_cnt mismatch: actual=" +
          mig_fuzz_sql_fmt(rec.get("order_cnt")) +
          " expected=" +
          oc.to_string(),
        ),
      )
    }
    let osum = exp_order_sum.get(sa.code).unwrap_or(zero_dec4)
    if !mig_fuzz_sql_eq(
        rec.get("order_sum"),
        Some(@driver.SqlValue::Decimal(osum)),
      ) {
      drv_v2.close()
      fail(
        fail_ctx(
          "oracle-v2-groupby",
          sa.code +
          ".order_sum mismatch: actual=" +
          mig_fuzz_sql_fmt(rec.get("order_sum")) +
          " expected=" +
          osum.to_string(),
        ),
      )
    }
    // Check multi-column Lookup Properties(["profile_tag", "profile_tier"])
    let (exp_ptag, exp_ptier) : (@driver.SqlValue?, @driver.SqlValue?) = match
      sa.profile_idx {
      Some(pi) =>
        (
          Some(@driver.SqlValue::Text(profile_specs[pi].0)),
          Some(@driver.SqlValue::Int(profile_specs[pi].1)),
        )
      None => (Some(@driver.SqlValue::Null), Some(@driver.SqlValue::Null))
    }
    if !mig_fuzz_sql_eq(rec.get("profile_tag"), exp_ptag) ||
      !mig_fuzz_sql_eq(rec.get("profile_tier"), exp_ptier) {
      drv_v2.close()
      fail(
        fail_ctx(
          "oracle-v2-lookup",
          sa.code +
          " Lookup mismatch: tag=" +
          mig_fuzz_sql_fmt(rec.get("profile_tag")) +
          " tier=" +
          mig_fuzz_sql_fmt(rec.get("profile_tier")),
        ),
      )
    }
    // Check Min / Max / LatestBy
    if cfg.add_extremum_ops {
      let exp_mn = match exp_order_min.get(sa.code) {
        Some(d) => Some(@driver.SqlValue::Decimal(d))
        None => Some(@driver.SqlValue::Null)
      }
      let exp_mx = match exp_order_max.get(sa.code) {
        Some(d) => Some(@driver.SqlValue::Decimal(d))
        None => Some(@driver.SqlValue::Null)
      }
      let exp_lt = match exp_latest_amt.get(sa.code) {
        Some(d) => Some(@driver.SqlValue::Decimal(d))
        None => Some(@driver.SqlValue::Null)
      }
      if !mig_fuzz_sql_eq(rec.get("order_min"), exp_mn) ||
        !mig_fuzz_sql_eq(rec.get("order_max"), exp_mx) ||
        !mig_fuzz_sql_eq(rec.get("latest_amt"), exp_lt) {
        drv_v2.close()
        fail(
          fail_ctx(
            "oracle-v2-extremum",
            sa.code +
            " extremum mismatch: min=" +
            mig_fuzz_sql_fmt(rec.get("order_min")) +
            " max=" +
            mig_fuzz_sql_fmt(rec.get("order_max")) +
            " latest=" +
            mig_fuzz_sql_fmt(rec.get("latest_amt")),
          ),
        )
      }
    }
    // Check Takeover dual strategies
    match cfg.takeover {
      GenV2TakeoverKind::TakeoverLookupBackfill =>
        if !mig_fuzz_sql_eq(rec.get("manual_profile_tag"), exp_ptag) {
          drv_v2.close()
          fail(
            fail_ctx(
              "oracle-v2-takeover",
              sa.code +
              ".manual_profile_tag (backfill) mismatch: actual=" +
              mig_fuzz_sql_fmt(rec.get("manual_profile_tag")) +
              " expected=" +
              mig_fuzz_sql_fmt(exp_ptag),
            ),
          )
        }
      GenV2TakeoverKind::TakeoverLookupPreserve => {
        let exp_hist = match sa.manual_profile_tag {
          Some(s) => Some(@driver.SqlValue::Text(s))
          None => Some(@driver.SqlValue::Null)
        }
        if !mig_fuzz_sql_eq(rec.get("manual_profile_tag"), exp_hist) {
          drv_v2.close()
          fail(
            fail_ctx(
              "oracle-v2-takeover",
              sa.code +
              ".manual_profile_tag (preserve) drifted: actual=" +
              mig_fuzz_sql_fmt(rec.get("manual_profile_tag")) +
              " expected=" +
              mig_fuzz_sql_fmt(exp_hist),
            ),
          )
        }
      }
      GenV2TakeoverKind::TakeoverGroupByBackfill =>
        if !mig_fuzz_sql_eq(
            rec.get("manual_cnt"),
            Some(@driver.SqlValue::Int(oc)),
          ) {
          drv_v2.close()
          fail(
            fail_ctx(
              "oracle-v2-takeover",
              sa.code +
              ".manual_cnt (backfill) mismatch: actual=" +
              mig_fuzz_sql_fmt(rec.get("manual_cnt")) +
              " expected=" +
              oc.to_string(),
            ),
          )
        }
      GenV2TakeoverKind::TakeoverGroupByPreserve =>
        if !mig_fuzz_sql_eq(
            rec.get("manual_cnt"),
            Some(@driver.SqlValue::Int(sa.manual_cnt)),
          ) {
          drv_v2.close()
          fail(
            fail_ctx(
              "oracle-v2-takeover",
              sa.code +
              ".manual_cnt (preserve) drifted: actual=" +
              mig_fuzz_sql_fmt(rec.get("manual_cnt")) +
              " expected=" +
              sa.manual_cnt.to_string(),
            ),
          )
        }
      GenV2TakeoverKind::TakeoverRsmBackfill => {
        let (exp_st, exp_ver) = if sa.active {
          ("idle", 1L)
        } else {
          ("done", 2L)
        }
        if !mig_fuzz_sql_eq(
            rec.get("job_state"),
            Some(@driver.SqlValue::Text(exp_st)),
          ) ||
          !mig_fuzz_sql_eq(
            rec.get("job_version"),
            Some(@driver.SqlValue::Int(exp_ver)),
          ) {
          drv_v2.close()
          fail(
            fail_ctx(
              "oracle-v2-takeover",
              sa.code +
              " RSM (backfill) mismatch: state=" +
              mig_fuzz_sql_fmt(rec.get("job_state")) +
              " ver=" +
              mig_fuzz_sql_fmt(rec.get("job_version")),
            ),
          )
        }
      }
      GenV2TakeoverKind::TakeoverRsmPreserve =>
        if !mig_fuzz_sql_eq(
            rec.get("job_state"),
            Some(@driver.SqlValue::Text(sa.job_state)),
          ) ||
          !mig_fuzz_sql_eq(
            rec.get("job_version"),
            Some(@driver.SqlValue::Int(sa.job_version)),
          ) {
          drv_v2.close()
          fail(
            fail_ctx(
              "oracle-v2-takeover",
              sa.code +
              " RSM (preserve) drifted: state=" +
              mig_fuzz_sql_fmt(rec.get("job_state")) +
              " ver=" +
              mig_fuzz_sql_fmt(rec.get("job_version")),
            ),
          )
        }
      GenV2TakeoverKind::TakeoverNone => ()
    }
  }

  // Snapshot migrated catalog & records before live post-migration smoke so we can compare against a fresh-install twin!
  let v2_table_names = ["V2Account", "V2Profile", "V2Order", "V2JobEvent"]
  let mig_cat_sig = mig_fuzz_v2_catalog_signature(mig_catalog, v2_table_names)
  let mig_rows_by_code : Map[String, Map[String, @driver.SqlValue]] = Map([])
  for r in mig_acct_rows {
    let code = mig_fuzz_sql_text(r.get("code"))
    mig_rows_by_code.set(code, r.fields.copy())
  }

  // ---- Oracle 4: Live post-migration incremental write convergence ----
  let target_acct = mig_by_code.get(seeded_accts[0].code).unwrap()
  let target_acct_id = target_acct.id().unwrap_or("")
  let before_oc = mig_fuzz_sql_int(target_acct.get("order_cnt")).unwrap_or(0L)
  let before_manual_cnt = mig_fuzz_sql_int(target_acct.get("manual_cnt")).unwrap_or(
    0L,
  )
  let _ = ctrl_v2
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "V2Order",
      Map([
        ("acct_code", @driver.SqlValue::Text(seeded_accts[0].code)),
        ("amount", @driver.SqlValue::Decimal(mig_fuzz_decimal("999.9900"))),
        ("seq_no", @driver.SqlValue::Int(99999L)),
        ("status", @driver.SqlValue::Text("paid")),
      ]),
    )
  let after_order_acct = ctrl_v2
    .find_one(
      "V2Account",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(target_acct_id)),
    )
    .unwrap()
  if !mig_fuzz_sql_eq(
      after_order_acct.get("order_cnt"),
      Some(@driver.SqlValue::Int(before_oc + 1L)),
    ) {
    drv_v2.close()
    fail(
      fail_ctx(
        "oracle-v2-live-inc", "post-migration V2Order insert did not increment order_cnt",
      ),
    )
  }
  if cfg.add_extremum_ops {
    if !mig_fuzz_sql_eq(
        after_order_acct.get("order_max"),
        Some(@driver.SqlValue::Decimal(mig_fuzz_decimal("999.9900"))),
      ) ||
      !mig_fuzz_sql_eq(
        after_order_acct.get("latest_amt"),
        Some(@driver.SqlValue::Decimal(mig_fuzz_decimal("999.9900"))),
      ) {
      drv_v2.close()
      fail(
        fail_ctx(
          "oracle-v2-live-inc", "post-migration V2Order insert did not update order_max/latest_amt",
        ),
      )
    }
  }
  match cfg.takeover {
    GenV2TakeoverKind::TakeoverGroupByBackfill
    | GenV2TakeoverKind::TakeoverGroupByPreserve =>
      if !mig_fuzz_sql_eq(
          after_order_acct.get("manual_cnt"),
          Some(@driver.SqlValue::Int(before_manual_cnt + 1L)),
        ) {
        drv_v2.close()
        fail(
          fail_ctx(
            "oracle-v2-live-inc-takeover", "post-migration V2Order insert did not increment taken-over manual_cnt",
          ),
        )
      }
    GenV2TakeoverKind::TakeoverLookupBackfill
    | GenV2TakeoverKind::TakeoverLookupPreserve => {
      // Point target account at profile_ids[0] and verify live Lookup update
      let _ = ctrl_v2
        .test_writer(@test_support.TestCap::mint())
        .update_fact(
          "V2Account",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(target_acct_id)),
          Map([("primary_profile_id", @driver.SqlValue::Text(profile_ids[0]))]),
        )
      let after_ptr = ctrl_v2
        .find_one(
          "V2Account",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(target_acct_id)),
        )
        .unwrap()
      if !mig_fuzz_sql_eq(
          after_ptr.get("manual_profile_tag"),
          Some(@driver.SqlValue::Text(profile_specs[0].0)),
        ) {
        drv_v2.close()
        fail(
          fail_ctx(
            "oracle-v2-live-inc-takeover", "post-migration pointer switch did not update taken-over manual_profile_tag",
          ),
        )
      }
    }
    GenV2TakeoverKind::TakeoverRsmBackfill
    | GenV2TakeoverKind::TakeoverRsmPreserve => {
      // Find an account currently in 'idle' state and fire V2JobEvent(start) -> 'running' + version+1
      let mut idle_acct : @storage.Record? = None
      for r in ctrl_v2.find_records("V2Account") {
        if mig_fuzz_sql_text(r.get("job_state")) == "idle" {
          idle_acct = Some(r)
          break
        }
      }
      match idle_acct {
        Some(ia) => {
          let ia_id = ia.id().unwrap_or("")
          let prev_ver = mig_fuzz_sql_int(ia.get("job_version")).unwrap_or(0L)
          let _ = ctrl_v2
            .test_writer(@test_support.TestCap::mint())
            .create_fact(
              "V2JobEvent",
              Map([
                ("account_id", @driver.SqlValue::Text(ia_id)),
                ("action", @driver.SqlValue::Text("start")),
              ]),
            )
          let after_ev = ctrl_v2
            .find_one(
              "V2Account",
              @storage.MatchExp::Eq("id", @driver.SqlValue::Text(ia_id)),
            )
            .unwrap()
          if !mig_fuzz_sql_eq(
              after_ev.get("job_state"),
              Some(@driver.SqlValue::Text("running")),
            ) ||
            !mig_fuzz_sql_eq(
              after_ev.get("job_version"),
              Some(@driver.SqlValue::Int(prev_ver + 1L)),
            ) {
            drv_v2.close()
            fail(
              fail_ctx(
                "oracle-v2-live-inc-rsm", "post-migration V2JobEvent(start) did not transition idle->running & bump job_version",
              ),
            )
          }
        }
        None => ()
      }
    }
    GenV2TakeoverKind::TakeoverNone => ()
  }
  drv_v2.close()

  // ---- Oracle 5: Fresh-install twin DB field-for-field & full-catalog reconciliation ----
  // Run fresh-install twin on SQLite for every seed, and on PG for every seed with full catalog + row parity
  let run_fresh_twin = !is_pg ||
    seed <= 21 ||
    seed % 4 == 0 ||
    bad_truth != GenV2BadTruth::NoFault
  if run_fresh_twin {
    let twin_drv : &@driver.DatabaseDriver = if is_pg {
      reset_backend()
      open_driver()
    } else {
      @driver.SqliteDriver::open(":memory:")
    }
    let twin_ctrl = gen_fuzz_build_controller(v2_schema, twin_drv, clock)
    let _ = engine.setup(twin_ctrl, options=SetupMigrationOptions::install())
    let twin_catalog = introspect_database_catalog(twin_drv)
    let twin_cat_sig = mig_fuzz_v2_catalog_signature(
      twin_catalog, v2_table_names,
    )
    if mig_cat_sig != twin_cat_sig {
      twin_drv.close()
      fail(
        fail_ctx(
          "oracle-v2-twin-catalog",
          "migrated v2 catalog differs from fresh install twin: migrated=" +
          @debug.to_string(mig_cat_sig) +
          " twin=" +
          @debug.to_string(twin_cat_sig),
        ),
      )
    }
    // Replay exact base facts onto fresh twin and compare every non-preserved column field-for-field
    let twin_profile_ids : Array[String] = []
    for ps in profile_specs {
      let p = twin_ctrl
        .test_writer(@test_support.TestCap::mint())
        .create_fact(
          "V2Profile",
          Map([
            ("tag", @driver.SqlValue::Text(ps.0)),
            ("tier", @driver.SqlValue::Int(ps.1)),
          ]),
        )
      twin_profile_ids.push(p.id().unwrap_or(""))
    }
    for sa in seeded_accts {
      let credit_val : @driver.SqlValue = match cfg.promo {
        GenV2PromoKind::PromoIntToFloat =>
          @driver.SqlValue::Float(sa.credit.to_double())
        GenV2PromoKind::PromoIntToDecimal
        | GenV2PromoKind::PromoCombinedWithCheck =>
          @driver.SqlValue::Decimal(
            mig_fuzz_decimal(sa.credit.to_string() + ".0000"),
          )
        _ => @driver.SqlValue::Int(sa.credit)
      }
      let bal_str = match cfg.promo {
        GenV2PromoKind::PromoDecimalWidening
        | GenV2PromoKind::PromoCombinedWithCheck => sa.balance_raw + "00"
        _ => sa.balance_raw
      }
      let f : Map[String, @driver.SqlValue] = Map([
        ("code", @driver.SqlValue::Text(sa.code)),
        ("label", @driver.SqlValue::Text(sa.label)),
        ("credit", credit_val),
        ("balance", @driver.SqlValue::Decimal(mig_fuzz_decimal(bal_str))),
        ("active", @driver.SqlValue::Bool(sa.active)),
        ("added_lit", @driver.SqlValue::Int(42L)),
        ("added_dec", @driver.SqlValue::Decimal(mig_fuzz_decimal("12.50"))),
        ("added_ts", @driver.SqlValue::Int(twin_ctrl.now_ms())),
        ("added_gen", @driver.SqlValue::Text("gen:" + sa.code)),
      ])
      match sa.profile_idx {
        Some(pi) =>
          f.set(
            "primary_profile_id",
            @driver.SqlValue::Text(twin_profile_ids[pi]),
          )
        None => f.set("primary_profile_id", @driver.SqlValue::Null)
      }
      // Only pass non-computed fact columns on fresh v2 install; `trig_fence` is left
      // to its default, as a process may own it
      match cfg.takeover {
        GenV2TakeoverKind::TakeoverRsmBackfill
        | GenV2TakeoverKind::TakeoverRsmPreserve => ()
        _ => {
          f.set("job_state", @driver.SqlValue::Text(sa.job_state))
          f.set("job_version", @driver.SqlValue::Int(sa.job_version))
        }
      }
      match cfg.takeover {
        GenV2TakeoverKind::TakeoverGroupByBackfill
        | GenV2TakeoverKind::TakeoverGroupByPreserve => ()
        _ => f.set("manual_cnt", @driver.SqlValue::Int(sa.manual_cnt))
      }
      match cfg.takeover {
        GenV2TakeoverKind::TakeoverLookupBackfill
        | GenV2TakeoverKind::TakeoverLookupPreserve => ()
        _ =>
          match sa.manual_profile_tag {
            Some(mt) => f.set("manual_profile_tag", @driver.SqlValue::Text(mt))
            None => f.set("manual_profile_tag", @driver.SqlValue::Null)
          }
      }
      let _ = twin_ctrl
        .test_writer(@test_support.TestCap::mint())
        .create_fact("V2Account", f)
    }
    for o in seeded_orders {
      let _ = twin_ctrl
        .test_writer(@test_support.TestCap::mint())
        .create_fact(
          "V2Order",
          Map([
            ("acct_code", @driver.SqlValue::Text(o.acct_code)),
            (
              "amount",
              @driver.SqlValue::Decimal(mig_fuzz_decimal(o.amount_raw)),
            ),
            ("seq_no", @driver.SqlValue::Int(o.seq_no)),
            ("status", @driver.SqlValue::Text(o.status)),
          ]),
        )
    }

    let twin_skip : Map[String, Bool] = Map([
      ("id", true),
      ("primary_profile_id", true),
    ])
    match cfg.takeover {
      GenV2TakeoverKind::TakeoverLookupPreserve =>
        twin_skip.set("manual_profile_tag", true)
      GenV2TakeoverKind::TakeoverGroupByPreserve =>
        twin_skip.set("manual_cnt", true)
      GenV2TakeoverKind::TakeoverRsmBackfill
      | GenV2TakeoverKind::TakeoverRsmPreserve => {
        twin_skip.set("job_state", true)
        twin_skip.set("job_version", true)
      }
      _ => ()
    }
    let twin_rows = twin_ctrl.find_records("V2Account")
    if twin_rows.length() != mig_rows_by_code.length() {
      twin_drv.close()
      fail(fail_ctx("oracle-v2-twin-rows", "twin V2Account row count mismatch"))
    }
    for tr in twin_rows {
      let code = mig_fuzz_sql_text(tr.get("code"))
      let mfields = mig_rows_by_code.get(code).unwrap()
      for k, tv in tr.fields {
        if twin_skip.get(k).unwrap_or(false) {
          continue
        }
        let mv = mfields.get(k)
        if !mig_fuzz_sql_eq(mv, Some(tv)) {
          twin_drv.close()
          fail(
            fail_ctx(
              "oracle-v2-twin-field",
              "V2Account(" +
              code +
              ")." +
              k +
              " migrated=" +
              mig_fuzz_sql_fmt(mv) +
              " != fresh_twin=" +
              mig_fuzz_sql_fmt(Some(tv)),
            ),
          )
        }
      }
    }
    twin_drv.close()
  }
}

///|
async test "migration_v2_modular_generative_fuzz (mulberry32, AXIOM_MIGRATION_FUZZ_SEEDS, cross-module bindings/relocation, managed indexes, column promotions, dual takeover, set-based SQL & small batch_size Keyset kill-resume, fresh-twin parity) on SQLite and real PostgreSQL" {
  let seed_count = mig_fuzz_seed_count()
  let sqlite_path = "/tmp/axiom_v2_gen_fuzz_" +
    @driver.test_pg_wt_hash() +
    ".db"

  // 1. SQLite
  for seed = 1; seed <= seed_count; seed = seed + 1 {
    run_v2_modular_generative_fuzz_seed("sqlite", Some(sqlite_path), None, seed)
  }
  mig_fuzz_reset_sqlite_file(sqlite_path)

  // 2. Real isolated PostgreSQL (127.0.0.1:55439)
  @driver.with_isolated_pg_db("v2_gen_f1", async fn(pg_driver) {
    let url = pg_driver.url()
    for seed = 1; seed <= seed_count; seed = seed + 1 {
      run_v2_modular_generative_fuzz_seed("postgres", None, Some(url), seed)
    }
  })
}
