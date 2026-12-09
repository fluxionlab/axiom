///|
/// Generative migration fuzz test suite (`[Q07-C3-F1]`, `REQ-07`, `REQ-09`).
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
            @core.BoolExp::atom("cflag", @core.MatchOp::Eq(Json::string("x"))),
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
  // SQLite existing tables do not support in-place ALTER TABLE ADD/DROP CHECK constraint (D-05),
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
          default_value=Some(@core.DefaultValueSpec::Literal(Json::number(7.0))),
        ),
        @core.Property::string("ckey", nullable=true),
        @core.Property::string(
          "cflag",
          nullable=true,
          default_value=Some(@core.DefaultValueSpec::Literal(Json::string("x"))),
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
                          @core.DefaultValueSpec::Literal(Json::number(5.0)),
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
                      @core.Property::string(
                        property_name,
                        default_value=Some(
                          @core.DefaultValueSpec::NamedGenerator("gen_extra"),
                        ),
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
              @core.DefaultValueSpec::Literal(Json::number(1.0)),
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
                      @core.DefaultValueSpec::Literal(Json::number(7.0)),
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
                    @core.DefaultValueSpec::Literal(Json::number(2.0)),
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
fn gen_fuzz_make_handlers() -> @migration.MigrationHandlers {
  let gens : Map[
    String,
    (String, String, @storage.Record, Int64) -> @driver.SqlValue raise @migration.MigrationError,
  ] = Map([
    (
      "gen_extra",
      fn(_ent, _prop, rec, _now_ms) {
        let lbl = mig_fuzz_sql_text(rec.get("label"))
        @driver.SqlValue::Text("gen:" + lbl)
      },
    ),
  ])
  @migration.MigrationHandlers::new(default_generators=gens)
}

///|
fn gen_fuzz_build_controller(
  schema : @core.Schema,
  driver : &@driver.DatabaseDriver,
  clock : @runtime.ManualClock,
) -> @runtime.Controller {
  let ctrl = @runtime.Controller::new(schema, driver, clock~)
  @computations.register_builtin_computations_on_controller(ctrl)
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
  let engine = @migration.MigrationEngine::new()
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
  let _ = engine.setup(
    ctrl_v1,
    options=@migration.SetupMigrationOptions::install(),
  )

  let ops_count = 10 + rng.next_int(6)
  // Seed at least 1 base row per entity so backfills & computations always have live rows
  for ename in plan.base_entities {
    let sc = (10 + rng.next_int(80)).to_int64()
    let _ = ctrl_v1.create_fact(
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
        let _ = ctrl_v1.create_fact(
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
          let _ = ctrl_v1.update_fact(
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
            let _ = ctrl_v1.delete_fact(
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
            let _ = ctrl_v1.create_relation(
              rd.name,
              sid,
              tid,
              properties=rprops,
            )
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
            let _ = ctrl_v1.delete_relation(rd.name, sid, tid)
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
  let all_fault_points = @migration.all_migration_fault_points()
  let mut migrated_ok = false
  if inject_fault {
    let use_driver_fault = seed % 4 == 0
    let drv_try1 = open_driver()
    let fail_call = 2 + rng.next_int(18)
    let picked_pt = all_fault_points[1 +
      rng.next_int(all_fault_points.length() - 1)]
    let (drv_for_try1, fault_drv_opt, phase_inj_opt) : (
      &@driver.DatabaseDriver,
      @migration.FaultInjectingDriver?,
      @migration.MigrationFaultInjector?,
    ) = if use_driver_fault {
      let fd = @migration.FaultInjectingDriver::wrap(
        drv_try1,
        fail_on_call=fail_call,
        armed=false,
      )
      ((fd : &@driver.DatabaseDriver), Some(fd), None)
    } else {
      (
        drv_try1,
        None,
        Some(@migration.MigrationFaultInjector::at_point(picked_pt)),
      )
    }

    let ctrl_try1 = gen_fuzz_build_controller(
      plan.v2_schema,
      drv_for_try1,
      clock,
    )
    let diff1 = engine.generate_migration_diff(ctrl_try1, handlers~)
    let approved1 = @migration.approve_migration_diff(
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
        options=@migration.MigrationOptions::new(
          approved_diff=Some(approved1),
          handlers~,
          fault_injector=phase_inj_opt,
        ),
      )
      migrated_ok = true
    } catch {
      @migration.MigrationError::FaultInjected(..) => crashed = true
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
        let cur_manifest = @migration.load_migration_manifest(drv_res)
        let v2_hash = engine.build_manifest(plan.v2_schema).model_hash
        let resume_approved = match cur_manifest {
          Some(m) =>
            if m.model_hash == v2_hash || seed % 8 == 0 {
              approved1
            } else {
              let diff_r = engine.generate_migration_diff(ctrl_res, handlers~)
              @migration.approve_migration_diff(
                diff_r,
                mig_fuzz_build_decisions(diff_r),
              )
            }
          None => approved1
        }
        try {
          let _ = engine.migrate(
            ctrl_res,
            options=@migration.MigrationOptions::new(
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
    let approved = @migration.approve_migration_diff(
      diff,
      mig_fuzz_build_decisions(diff),
    )
    try {
      let _ = engine.migrate(
        ctrl_mig,
        options=@migration.MigrationOptions::new(
          approved_diff=Some(approved),
          handlers~,
        ),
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
  let latest_run = @migration.load_latest_migration_run(drv_v2)
  match latest_run {
    Some(run) =>
      if run.status != @migration.MigrationRunStatus::Succeeded || !migrated_ok {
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
    options=@migration.SetupMigrationOptions::attach(),
  )
  let catalog_superset_viols = @migration.find_catalog_superset_violations(
    ctrl_v2.storage,
    drv_v2,
    engine.build_manifest(plan.v2_schema),
  )
  if attach_out.mode != Some(@migration.SetupManifestMode::Exact) ||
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

  // Optional bad-truth fault injections right before oracle evaluation (for [Q07-C3-Q1])
  match bad_truth {
    GenFuzzBadTruth::DataFidelityMutation => {
      let rows = ctrl_v2.find_records("MgA")
      if rows.length() > 0 {
        let id0 = rows[0].id().unwrap_or("")
        let _ = ctrl_v2.update_fact(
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
              let _ = ctrl_v2.update_fact(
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
            ctrl_v2.storage.set_global_value(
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
    let created = ctrl_v2.create_fact(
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
    let _ = ctrl_v2.update_fact(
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
    let _ = ctrl_v2.delete_fact(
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
        let srec = ctrl_v2.create_fact(
          host_entity,
          Map([
            ("label", @driver.SqlValue::Text("psmoke_s")),
            ("score", @driver.SqlValue::Int(10L)),
          ]),
        )
        let trec = ctrl_v2.create_fact(
          target_entity,
          Map([
            ("label", @driver.SqlValue::Text("psmoke_t")),
            ("score", @driver.SqlValue::Int(10L)),
          ]),
        )
        let sid = srec.id().unwrap_or("")
        let tid = trec.id().unwrap_or("")
        let _ = ctrl_v2.create_relation(relation_name, sid, tid)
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
        let _ = ctrl_v2.delete_relation(relation_name, sid, tid)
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
        let _ = ctrl_v2.delete_fact(
          host_entity,
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(sid)),
        )
        let _ = ctrl_v2.delete_fact(
          target_entity,
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(tid)),
        )
      }
      _ => ()
    }
  }

  // Oracle 5: Managed constraint catalog reconciliation + fresh-install twin equivalence + live behavior probes
  let migrated_catalog = @migration.introspect_database_catalog(drv_v2)
  let c_violations = @migration.find_constraint_reconciliation_violations(
    ctrl_v2.storage,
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
  if !is_pg {
    // Compare migrated SQLite catalog signature directly against a fresh-install v2 twin
    let table_names : Array[String] = []
    for _, emap in ctrl_v2.storage.table_map.entities {
      table_names.push(emap.table_name)
    }
    let mig_sig = mig_fuzz_constraint_catalog_signature(
      migrated_catalog, table_names,
    )
    let twin_drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open(
      ":memory:",
    )
    let twin_ctrl = gen_fuzz_build_controller(plan.v2_schema, twin_drv, clock)
    let _ = engine.setup(
      twin_ctrl,
      options=@migration.SetupMigrationOptions::install(),
    )
    let twin_catalog = @migration.introspect_database_catalog(twin_drv)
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
      let _ = ctrl_v2.create_fact(plan.constraint_case.entity_name, data)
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
async test "[Q07-C3-F1] migration_generative_fuzz (mulberry32, AXIOM_MIGRATION_FUZZ_SEEDS, multi-entity/relation additive & constraint mutations, kill-resume, naive oracle & incremental smoke) on SQLite and real PostgreSQL" {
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
