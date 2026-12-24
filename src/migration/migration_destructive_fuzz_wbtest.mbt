///|
/// Destructive & change migration fuzz test suite.
///
/// Explores randomized live data on a multi-entity + reliance-cascade + `Transform` ->
/// `FilteredEntity` -> `Summation` + `Count` topology across all 11 destructive/change
/// mutation variants:
///   1. `TransformShrink` (derived row shrink + destructive-scope + filtered-chain convergence)
///   2. `TransformValueChange` (row set unchanged, value changed -> FilteredEntity exit/retain -> Summation)
///   3. `HardDeletion` (existing host `_isDeleted_` + `is_target_reliance` child cascade + n:n link cascade + downstream Counts)
///   4. `HardDeletionNewHost` (newly created host populated by Transform + `_isDeleted_` -> ZERO destructive-scope approval)
///   5. `HardDeletionStateOnly` (`Omit` & `Empty` approval forms -> zero deletions + live post-migration deletion)
///   6. `RemoveEmptyEntity` (approved empty fact entity DROP TABLE)
///   7. `CountChange` (`Changed` recompute vs `Unchanged` frozen pre-migration value + live new predicate)
///   8. `ComputationTypeChange` (`Count` -> `Summation` kind replacement)
///   9. `Takeover` (fact property -> computed `ComputationTakeover` discard-and-rebuild)
///  10. `BlockedRemoveNonEmptyEntity` (fail-closed `PhysicalLayoutChange` with 100% lossless v1 state)
///  11. `BlockedTypeChange` (fail-closed `PhysicalLayoutChange` with 100% lossless v1 state)
///
/// Verifies approval necessity invariant (every `DestructiveScope` must name a v1 existing record
/// and list deduplicated pre-migration row IDs), even-seed fault-injected kill-resume across fresh
/// `Controller`/driver instances, independent naive oracles, and post-migration incremental write smoke
/// on both SQLite and real PostgreSQL (`127.0.0.1:55439`).

///|
#derive(Eq)
priv enum DestrFuzzBadTruth {
  NoFault
  StaleTransformRowLeftBehind
  FilteredExitMissedDownstream
  SpuriousApprovalForNewHost
  StateOnlyUnexpectedDeletion
  LossyNarrowingFailOpen
  TakeoverOrAtomicGuardViolation
}

///|
#derive(Eq)
priv enum DestrMutation {
  TransformShrink
  TransformValueChange
  HardDeletion
  HardDeletionNewHost
  HardDeletionStateOnly(omit_scope~ : Bool)
  RemoveEmptyEntity
  CountChange(decision_changed~ : Bool)
  ComputationTypeChange
  Takeover
  BlockedRemoveNonEmptyEntity
  BlockedTypeChange
  BlockedLossyNarrowing
  InvalidPreserveTakeoverNull
  InvalidPreserveTakeoverState
  InvalidPreserveTakeoverCheck
  N1IncompatibleRejected
  BatchedAtomicGuardIsDeleted
  BatchedAtomicGuardConstraintTighten
}

///|
fn destr_mutation_label(m : DestrMutation) -> String {
  match m {
    DestrMutation::TransformShrink => "transformShrink"
    DestrMutation::TransformValueChange => "transformValueChange"
    DestrMutation::HardDeletion => "hardDeletion"
    DestrMutation::HardDeletionNewHost => "hardDeletionNewHost"
    DestrMutation::HardDeletionStateOnly(omit_scope~) =>
      if omit_scope {
        "hardDeletionStateOnly(omit)"
      } else {
        "hardDeletionStateOnly(empty)"
      }
    DestrMutation::RemoveEmptyEntity => "removeEmptyEntity"
    DestrMutation::CountChange(decision_changed~) =>
      if decision_changed {
        "countChange(changed)"
      } else {
        "countChange(unchanged)"
      }
    DestrMutation::ComputationTypeChange => "computationTypeChange"
    DestrMutation::Takeover => "takeover"
    DestrMutation::BlockedRemoveNonEmptyEntity => "blockedRemoveNonEmptyEntity"
    DestrMutation::BlockedTypeChange => "blockedTypeChange"
    DestrMutation::BlockedLossyNarrowing => "blockedLossyNarrowing"
    DestrMutation::InvalidPreserveTakeoverNull => "invalidPreserveTakeoverNull"
    DestrMutation::InvalidPreserveTakeoverState =>
      "invalidPreserveTakeoverState"
    DestrMutation::InvalidPreserveTakeoverCheck =>
      "invalidPreserveTakeoverCheck"
    DestrMutation::N1IncompatibleRejected => "n1IncompatibleRejected"
    DestrMutation::BatchedAtomicGuardIsDeleted => "batchedAtomicGuardIsDeleted"
    DestrMutation::BatchedAtomicGuardConstraintTighten =>
      "batchedAtomicGuardConstraintTighten"
  }
}

///|
fn destr_is_v2_variant(m : DestrMutation) -> Bool {
  match m {
    DestrMutation::BlockedLossyNarrowing
    | DestrMutation::InvalidPreserveTakeoverNull
    | DestrMutation::InvalidPreserveTakeoverState
    | DestrMutation::InvalidPreserveTakeoverCheck
    | DestrMutation::N1IncompatibleRejected
    | DestrMutation::BatchedAtomicGuardIsDeleted
    | DestrMutation::BatchedAtomicGuardConstraintTighten => true
    _ => false
  }
}

///|
fn destr_is_blocked(m : DestrMutation) -> Bool {
  match m {
    DestrMutation::BlockedRemoveNonEmptyEntity
    | DestrMutation::BlockedTypeChange => true
    _ => false
  }
}

///|
fn destr_all_variants() -> Array[DestrMutation] {
  [
    DestrMutation::TransformShrink,
    DestrMutation::TransformValueChange,
    DestrMutation::HardDeletion,
    DestrMutation::HardDeletionNewHost,
    DestrMutation::HardDeletionStateOnly(omit_scope=true),
    DestrMutation::HardDeletionStateOnly(omit_scope=false),
    DestrMutation::RemoveEmptyEntity,
    DestrMutation::CountChange(decision_changed=true),
    DestrMutation::CountChange(decision_changed=false),
    DestrMutation::ComputationTypeChange,
    DestrMutation::Takeover,
    DestrMutation::BlockedRemoveNonEmptyEntity,
    DestrMutation::BlockedTypeChange,
    DestrMutation::BlockedLossyNarrowing,
    DestrMutation::InvalidPreserveTakeoverNull,
    DestrMutation::InvalidPreserveTakeoverState,
    DestrMutation::InvalidPreserveTakeoverCheck,
    DestrMutation::N1IncompatibleRejected,
    DestrMutation::BatchedAtomicGuardIsDeleted,
    DestrMutation::BatchedAtomicGuardConstraintTighten,
  ]
}

///|
fn destr_pick_mutation(
  seed : Int32,
  rng : MigFuzzRng,
  bad_truth : DestrFuzzBadTruth,
) -> DestrMutation {
  match bad_truth {
    DestrFuzzBadTruth::StaleTransformRowLeftBehind =>
      return DestrMutation::TransformShrink
    DestrFuzzBadTruth::FilteredExitMissedDownstream =>
      return DestrMutation::TransformValueChange
    DestrFuzzBadTruth::SpuriousApprovalForNewHost =>
      return DestrMutation::HardDeletionNewHost
    DestrFuzzBadTruth::StateOnlyUnexpectedDeletion =>
      return DestrMutation::HardDeletionStateOnly(omit_scope=true)
    DestrFuzzBadTruth::LossyNarrowingFailOpen =>
      return DestrMutation::BlockedLossyNarrowing
    DestrFuzzBadTruth::TakeoverOrAtomicGuardViolation =>
      return DestrMutation::BatchedAtomicGuardIsDeleted
    DestrFuzzBadTruth::NoFault => ()
  }
  let all = destr_all_variants()
  // Seeds 1..40 guarantee every one of the 20 variants (13 v1 + 7 v2) runs on BOTH
  // an odd (clean) AND even (kill-resume / alternate sub-case) seed.
  // Seeds 41..N draw freely from mulberry32(seed).
  if seed >= 1 && seed <= all.length() * 2 {
    all[(seed - 1) / 2]
  } else {
    rng.pick(all)
  }
}

///|
fn destr_make_callbacks() -> @computations.ComputationCallbacks {
  let cbs = @computations.ComputationCallbacks::new()
  // v1 Transform: score > 0 -> { src_id, tag: "d:" + label, value: score }
  cbs.register_transform_data("migd_drv_v1", fn(_ctx, rec) {
    let sc = mig_fuzz_sql_int(rec.get("score")).unwrap_or(0L)
    if sc <= 0L {
      return []
    }
    let src_id = rec.id().unwrap_or("")
    let lbl = mig_fuzz_sql_text(rec.get("label"))
    [
      @computations.TransformRowOutput::entity(
        Map([
          ("src_id", @driver.SqlValue::Text(src_id)),
          ("tag", @driver.SqlValue::Text("d:" + lbl)),
          ("value", @driver.SqlValue::Float(sc.to_double())),
        ]),
      ),
    ]
  })
  // v2 TransformShrink: score > 50 -> { src_id, tag: "d:" + label, value: score }
  cbs.register_transform_data("migd_drv_shrink", fn(_ctx, rec) {
    let sc = mig_fuzz_sql_int(rec.get("score")).unwrap_or(0L)
    if sc <= 50L {
      return []
    }
    let src_id = rec.id().unwrap_or("")
    let lbl = mig_fuzz_sql_text(rec.get("label"))
    [
      @computations.TransformRowOutput::entity(
        Map([
          ("src_id", @driver.SqlValue::Text(src_id)),
          ("tag", @driver.SqlValue::Text("d:" + lbl)),
          ("value", @driver.SqlValue::Float(sc.to_double())),
        ]),
      ),
    ]
  })
  // v2 TransformValueChange: score > 0 -> value = score * 0.7 (row set unchanged, FilteredEntity exits for 50 < score <= 71)
  cbs.register_transform_data("migd_drv_val", fn(_ctx, rec) {
    let sc = mig_fuzz_sql_int(rec.get("score")).unwrap_or(0L)
    if sc <= 0L {
      return []
    }
    let src_id = rec.id().unwrap_or("")
    let lbl = mig_fuzz_sql_text(rec.get("label"))
    [
      @computations.TransformRowOutput::entity(
        Map([
          ("src_id", @driver.SqlValue::Text(src_id)),
          ("tag", @driver.SqlValue::Text("d:" + lbl)),
          ("value", @driver.SqlValue::Float(sc.to_double() * 0.7)),
        ]),
      ),
    ]
  })
  // B._isDeleted_: label == "gone"
  cbs.register_transform_property("migd_b_gone", fn(_ctx, rec_opt) {
    match rec_opt {
      Some(r) =>
        Some(
          @driver.SqlValue::Bool(mig_fuzz_sql_text(r.get("label")) == "gone"),
        )
      None => Some(@driver.SqlValue::Bool(false))
    }
  })
  // Mir: Transform from A copying label & score
  cbs.register_transform_data("migd_mir_copy", fn(_ctx, rec) {
    let lbl = mig_fuzz_sql_text(rec.get("label"))
    let sc = mig_fuzz_sql_int(rec.get("score")).unwrap_or(0L)
    [
      @computations.TransformRowOutput::entity(
        Map([
          ("label", @driver.SqlValue::Text(lbl)),
          ("score", @driver.SqlValue::Int(sc)),
        ]),
      ),
    ]
  })
  // Mir._isDeleted_: score < 50
  cbs.register_transform_property("migd_mir_low", fn(_ctx, rec_opt) {
    match rec_opt {
      Some(r) => {
        let sc = mig_fuzz_sql_int(r.get("score")).unwrap_or(0L)
        Some(@driver.SqlValue::Bool(sc < 50L))
      }
      None => Some(@driver.SqlValue::Bool(false))
    }
  })
  // CountChange v2 predicate: score > 50
  cbs.register_count_predicate("migd_cnta_gt50", fn(rec) {
    mig_fuzz_sql_int(rec.get("score")).unwrap_or(0L) > 50L
  })
  // Takeover property: "t:" + label
  cbs.register_transform_property("migd_tag_takeover", fn(_ctx, rec_opt) {
    match rec_opt {
      Some(r) =>
        Some(@driver.SqlValue::Text("t:" + mig_fuzz_sql_text(r.get("label"))))
      None => Some(@driver.SqlValue::Text("t:"))
    }
  })
  cbs
}

///|
fn destr_build_schema(
  version : Int32,
  mutation : DestrMutation,
) -> @core.Schema raise {
  let is_v2 = version == 2
  let a_props : Array[@core.Property] = [
    @core.Property::string("label", nullable=false),
    @core.Property::int(
      "score",
      nullable=false,
      default_value=Some(@core.DefaultValueSpec::literal(Json::number(7.0))),
    ),
  ]
  if mutation == DestrMutation::Takeover {
    if !is_v2 {
      a_props.push(@core.Property::string("tag", nullable=true))
    } else {
      a_props.push(
        @core.Property::string(
          "tag",
          nullable=true,
          computation=Some(
            @core.ComputationSpec::Transform({
              track: @core.TransformTrack::DataTrack(record_name="MigA", attribute_query=[
                "label",
              ]),
              callback_name: "migd_tag_takeover",
              async_config: None,
            }),
          ),
        ),
      )
    }
  }
  let ent_a = @core.Entity::new("MigA", properties=a_props)

  let b_props : Array[@core.Property] = if is_v2 &&
    mutation == DestrMutation::BlockedTypeChange {
    [
      @core.Property::int("label", nullable=false),
      @core.Property::int(
        "score",
        nullable=false,
        default_value=Some(@core.DefaultValueSpec::literal(Json::number(7.0))),
      ),
    ]
  } else {
    [
      @core.Property::string("label", nullable=false),
      @core.Property::int(
        "score",
        nullable=false,
        default_value=Some(@core.DefaultValueSpec::literal(Json::number(7.0))),
      ),
    ]
  }
  let add_b_is_deleted = is_v2 &&
    (match mutation {
      DestrMutation::HardDeletion | DestrMutation::HardDeletionStateOnly(..) =>
        true
      _ => false
    })
  if add_b_is_deleted {
    b_props.push(
      @core.Property::boolean(
        @core.hard_deletion_property_name,
        nullable=true,
        computation=Some(
          @core.ComputationSpec::Transform({
            track: @core.TransformTrack::DataTrack(record_name="MigB", attribute_query=[
              "label",
            ]),
            callback_name: "migd_b_gone",
            async_config: None,
          }),
        ),
      ),
    )
  }
  let ent_b = @core.Entity::new("MigB", properties=b_props)
  let ent_bchild = @core.Entity::new("MigBChild", properties=[
    @core.Property::string("note", nullable=false),
  ])

  let drv_cb = if is_v2 && mutation == DestrMutation::TransformShrink {
    "migd_drv_shrink"
  } else if is_v2 && mutation == DestrMutation::TransformValueChange {
    "migd_drv_val"
  } else {
    "migd_drv_v1"
  }
  let ent_drv = @core.Entity::new(
    "MigDrv",
    properties=[
      @core.Property::string("src_id", nullable=false),
      @core.Property::string("tag", nullable=false),
      @core.Property::float("value", nullable=false),
    ],
    computation=Some(
      @core.ComputationSpec::Transform({
        track: @core.TransformTrack::DataTrack(record_name="MigA", attribute_query=[
          "label", "score",
        ]),
        callback_name: drv_cb,
        async_config: None,
      }),
    ),
  )
  let ent_big = @core.Entity::filtered(
    "MigBig",
    base_entity="MigDrv",
    match_exp=@core.BoolExp::atom(
      "value",
      @core.MatchOp::gt(Json::number(50.0)),
    ),
  )

  let remove_b = is_v2 && mutation == DestrMutation::BlockedRemoveNonEmptyEntity
  let entities : Array[@core.Entity] = [ent_a, ent_drv, ent_big]
  if !remove_b {
    entities.push(ent_b)
    entities.push(ent_bchild)
  }
  if !is_v2 && mutation == DestrMutation::RemoveEmptyEntity {
    entities.push(
      @core.Entity::new("MigRetired", properties=[
        @core.Property::string("note", nullable=true),
      ]),
    )
  }
  if is_v2 && mutation == DestrMutation::HardDeletionNewHost {
    entities.push(
      @core.Entity::new(
        "MigMir",
        properties=[
          @core.Property::string("label", nullable=false),
          @core.Property::int("score", nullable=false),
          @core.Property::boolean(
            @core.hard_deletion_property_name,
            nullable=true,
            computation=Some(
              @core.ComputationSpec::Transform({
                track: @core.TransformTrack::DataTrack(record_name="MigMir", attribute_query=[
                  "score",
                ]),
                callback_name: "migd_mir_low",
                async_config: None,
              }),
            ),
          ),
        ],
        computation=Some(
          @core.ComputationSpec::Transform({
            track: @core.TransformTrack::DataTrack(record_name="MigA", attribute_query=[
              "label", "score",
            ]),
            callback_name: "migd_mir_copy",
            async_config: None,
          }),
        ),
      ),
    )
  }

  let relations : Array[@core.Relation] = []
  if !remove_b {
    relations.push(
      @core.Relation::new(
        name=Some("MigRelAB"),
        source="MigA",
        source_property="bs",
        target="MigB",
        target_property="as_rel",
        cardinality=@core.Cardinality::ManyToMany,
      ),
    )
    relations.push(
      @core.Relation::new(
        name=Some("MigBChildren"),
        source="MigB",
        source_property="children",
        target="MigBChild",
        target_property="parent_b",
        cardinality=@core.Cardinality::OneToMany,
        is_target_reliance=true,
      ),
    )
  }

  let cnt_a_spec = if is_v2 {
    match mutation {
      DestrMutation::CountChange(..) =>
        @core.ComputationSpec::Count(
          @core.CountSpec::new(
            record_name="MigA",
            attribute_query=["score"],
            callback_name=Some("migd_cnta_gt50"),
          ),
        )
      DestrMutation::ComputationTypeChange =>
        @core.ComputationSpec::Summation({
          record_name: "MigA",
          property_name: None,
          value_field: "score",
          match_exp: None,
          attribute_query: ["score"],
          callback_name: None,
        })
      _ =>
        @core.ComputationSpec::Count(@core.CountSpec::new(record_name="MigA"))
    }
  } else {
    @core.ComputationSpec::Count(@core.CountSpec::new(record_name="MigA"))
  }

  let dictionaries : Array[@core.RealDictionary] = [
    @core.RealDictionary::new(
      "migd_cnt_a",
      @core.ScalarType::Float,
      computation=Some(cnt_a_spec),
    ),
    @core.RealDictionary::new(
      "migd_big_sum",
      @core.ScalarType::Float,
      computation=Some(
        @core.ComputationSpec::Summation({
          record_name: "MigBig",
          property_name: None,
          value_field: "value",
          match_exp: None,
          attribute_query: ["value"],
          callback_name: None,
        }),
      ),
    ),
  ]
  if !remove_b {
    dictionaries.push(
      @core.RealDictionary::new(
        "migd_cnt_b",
        @core.ScalarType::Int,
        computation=Some(
          @core.ComputationSpec::Count(@core.CountSpec::new(record_name="MigB")),
        ),
      ),
    )
    dictionaries.push(
      @core.RealDictionary::new(
        "migd_cnt_bchild",
        @core.ScalarType::Int,
        computation=Some(
          @core.ComputationSpec::Count(
            @core.CountSpec::new(record_name="MigBChild"),
          ),
        ),
      ),
    )
  }

  @core.Schema::new(entities~, relations~, dictionaries~)
}

///|
fn destr_build_controller(
  schema : @core.Schema,
  driver : &@driver.DatabaseDriver,
  clock : @runtime.ManualClock,
) -> @runtime.Controller {
  let ctrl = @runtime.Controller::new(schema, driver, clock~)
  @computations.register_builtin_computations_on_controller(
    ctrl,
    callbacks=Some(destr_make_callbacks()),
  )
  ctrl
}

///|
fn destr_naive_derived_values(
  a_rows : Array[@storage.Record],
  mutation : DestrMutation,
) -> Array[Double] {
  let out : Array[Double] = []
  for r in a_rows {
    let sc = mig_fuzz_sql_int(r.get("score")).unwrap_or(0L)
    match mutation {
      DestrMutation::TransformShrink => if sc > 50L { out.push(sc.to_double()) }
      DestrMutation::TransformValueChange =>
        if sc > 0L {
          out.push(sc.to_double() * 0.7)
        }
      _ => if sc > 0L { out.push(sc.to_double()) }
    }
  }
  out.sort()
  out
}

///|
async fn run_destructive_fuzz_seed(
  backend_label : String,
  sqlite_path : String?,
  pg_url : String?,
  seed : Int32,
  bad_truth~ : DestrFuzzBadTruth = DestrFuzzBadTruth::NoFault,
) -> Unit {
  let rng = MigFuzzRng::new(seed)
  let mutation = destr_pick_mutation(seed, rng, bad_truth)
  let blocked = destr_is_blocked(mutation)
  let inject_fault = !blocked && seed % 2 == 0
  let clock = @runtime.ManualClock::new(
    initial_ms=1710000000000L + seed.to_int64() * 1000L,
  )
  let engine = MigrationEngine::new()

  let fail_ctx = fn(step : String, msg : String) -> String {
    "[mig-destr-fuzz backend=" +
    backend_label +
    " seed=" +
    seed.to_string() +
    " step=" +
    step +
    " mutation=" +
    destr_mutation_label(mutation) +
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

  if destr_is_v2_variant(mutation) {
    run_v2_destructive_variant(
      sqlite_path, pg_url, seed, rng, mutation, bad_truth, clock, engine, fail_ctx,
    )
    return
  }

  let v1_schema = destr_build_schema(1, mutation)
  let v2_schema = destr_build_schema(2, mutation)

  // ---- Phase 1: v1 install + random live data + deterministic hit surface ----
  let drv_v1 = open_driver()
  let ctrl_v1 = destr_build_controller(v1_schema, drv_v1, clock)
  let _ = engine.setup(ctrl_v1, options=SetupMigrationOptions::install())

  let ops_count = 8 + rng.next_int(6)
  for op_i = 0; op_i < ops_count; op_i = op_i + 1 {
    match rng.next_int(5) {
      0 => {
        // create A
        let sc = rng.next_int(100).to_int64()
        let fields : Map[String, @driver.SqlValue] = Map([
          ("label", @driver.SqlValue::Text("a_" + op_i.to_string())),
          ("score", @driver.SqlValue::Int(sc)),
        ])
        if mutation == DestrMutation::Takeover {
          fields.set(
            "tag",
            @driver.SqlValue::Text("manual_" + op_i.to_string()),
          )
        }
        let _ = ctrl_v1
          .test_writer(@test_support.TestCap::mint())
          .create_fact("MigA", fields)
      }
      1 => {
        // create B (+ optional reliance child)
        let lbl = if rng.chance(1, 3) {
          "gone"
        } else {
          "keep_" + op_i.to_string()
        }
        let sc = rng.next_int(100).to_int64()
        let brec = ctrl_v1
          .test_writer(@test_support.TestCap::mint())
          .create_fact(
            "MigB",
            Map([
              ("label", @driver.SqlValue::Text(lbl)),
              ("score", @driver.SqlValue::Int(sc)),
            ]),
          )
        if rng.chance(1, 2) {
          let crec = ctrl_v1
            .test_writer(@test_support.TestCap::mint())
            .create_fact(
              "MigBChild",
              Map([("note", @driver.SqlValue::Text("ch_" + op_i.to_string()))]),
            )
          let _ = ctrl_v1
            .test_writer(@test_support.TestCap::mint())
            .create_relation(
              "MigBChildren",
              brec.id().unwrap_or(""),
              crec.id().unwrap_or(""),
            )
        }
      }
      2 => {
        // update A score
        let arows = ctrl_v1.find_records("MigA")
        if arows.length() > 0 {
          let pick_a = arows[rng.next_int(arows.length())]
          let aid = pick_a.id().unwrap_or("")
          let _ = ctrl_v1
            .test_writer(@test_support.TestCap::mint())
            .update_fact(
              "MigA",
              @storage.MatchExp::Eq("id", @driver.SqlValue::Text(aid)),
              Map([
                ("score", @driver.SqlValue::Int(rng.next_int(100).to_int64())),
              ]),
            )
        }
      }
      3 => {
        // link A <-> B
        let arows = ctrl_v1.find_records("MigA")
        let brows = ctrl_v1.find_records("MigB")
        if arows.length() > 0 && brows.length() > 0 {
          let aid = arows[rng.next_int(arows.length())].id().unwrap_or("")
          let bid = brows[rng.next_int(brows.length())].id().unwrap_or("")
          try {
            let _ = ctrl_v1
              .test_writer(@test_support.TestCap::mint())
              .create_relation("MigRelAB", aid, bid)
          } catch {
            _ => ()
          }
        }
      }
      _ => {
        // delete a random A or unlink A-B
        let links = ctrl_v1.find_relations("MigRelAB")
        if links.length() > 1 {
          let l = links[rng.next_int(links.length())]
          try {
            let _ = ctrl_v1
              .test_writer(@test_support.TestCap::mint())
              .delete_relation(
                "MigRelAB",
                mig_fuzz_sql_text(l.get("source_id")),
                mig_fuzz_sql_text(l.get("target_id")),
              )
          } catch {
            _ => ()
          }
        }
      }
    }
  }

  // Deterministic coverage rows so every mutation hits a non-empty surface:
  // - B(gone) with reliance child + link from A
  // - B(keep) with reliance child
  // - A(low=10), A(mid=60 -> exits MigBig under 0.7x!), A(high=80 -> stays in MigBig under 0.7x!)
  let b_gone = ctrl_v1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "MigB",
      Map([
        ("label", @driver.SqlValue::Text("gone")),
        ("score", @driver.SqlValue::Int(rng.next_int(100).to_int64())),
      ]),
    )
  let b_gone_child = ctrl_v1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "MigBChild",
      Map([("note", @driver.SqlValue::Text("child_of_gone"))]),
    )
  let _ = ctrl_v1
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "MigBChildren",
      b_gone.id().unwrap_or(""),
      b_gone_child.id().unwrap_or(""),
    )
  let b_keep = ctrl_v1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "MigB",
      Map([
        ("label", @driver.SqlValue::Text("keep")),
        ("score", @driver.SqlValue::Int(rng.next_int(100).to_int64())),
      ]),
    )
  let b_keep_child = ctrl_v1
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "MigBChild",
      Map([("note", @driver.SqlValue::Text("child_of_keep"))]),
    )
  let _ = ctrl_v1
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "MigBChildren",
      b_keep.id().unwrap_or(""),
      b_keep_child.id().unwrap_or(""),
    )
  let mk_a = fn(
    lbl : String,
    sc : Int64,
    manual_tag : String,
  ) -> Map[String, @driver.SqlValue] {
    let m : Map[String, @driver.SqlValue] = Map([
      ("label", @driver.SqlValue::Text(lbl)),
      ("score", @driver.SqlValue::Int(sc)),
    ])
    if mutation == DestrMutation::Takeover {
      m.set("tag", @driver.SqlValue::Text(manual_tag))
    }
    m
  }
  let a_low = ctrl_v1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("MigA", mk_a("low", 10L, "manual-low"))
  let _ = ctrl_v1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("MigA", mk_a("mid", 60L, "manual-mid"))
  let _ = ctrl_v1
    .test_writer(@test_support.TestCap::mint())
    .create_fact("MigA", mk_a("high", 80L, "manual-high"))
  try {
    let _ = ctrl_v1
      .test_writer(@test_support.TestCap::mint())
      .create_relation(
        "MigRelAB",
        a_low.id().unwrap_or(""),
        b_gone.id().unwrap_or(""),
      )
  } catch {
    _ => ()
  }

  // Snapshot pre-migration state & ground truth IDs per record
  let ignore_fields : Map[String, Bool] = Map([])
  ignore_fields.set(@core.hard_deletion_property_name, true)
  if mutation == DestrMutation::Takeover {
    ignore_fields.set("tag", true)
  }
  let before_snap = mig_fuzz_take_snapshot(
    ctrl_v1,
    ["MigA", "MigB", "MigBChild"],
    ["MigRelAB", "MigBChildren"],
    ignore_fields,
  )
  let before_cnt_a = ctrl_v1.get_global_value("migd_cnt_a")

  // Collect exact pre-migration row IDs for all v1 records (for approval-necessity oracle 0 & 0b)
  let v1_record_names : Map[String, Bool] = Map([])
  let v1_existing_ids : Map[String, Map[String, Bool]] = Map([])
  for e in v1_schema.entities {
    v1_record_names.set(e.name, true)
    let id_map : Map[String, Bool] = Map([])
    if e.filtered is None {
      for r in ctrl_v1.find_records(e.name) {
        id_map.set(r.id().unwrap_or(""), true)
      }
    }
    v1_existing_ids.set(e.name, id_map)
  }
  for r in v1_schema.relations {
    v1_record_names.set(r.name, true)
    let id_map : Map[String, Bool] = Map([])
    for l in ctrl_v1.find_relations(r.name) {
      match l.id() {
        Some(lid) => id_map.set(lid, true)
        None => ()
      }
    }
    v1_existing_ids.set(r.name, id_map)
  }

  // Compute pre-migration gone B IDs and their reliance child IDs independently
  let gone_b_ids : Map[String, Bool] = Map([])
  match before_snap.entities.get("MigB") {
    Some(bmap) =>
      for id, row in bmap {
        if mig_fuzz_sql_text(row.get("label")) == "gone" {
          gone_b_ids.set(id, true)
        }
      }
    None => ()
  }
  let gone_bchild_ids : Map[String, Bool] = Map([])
  match before_snap.relations.get("MigBChildren") {
    Some(links) =>
      for _, row in links {
        let sid = mig_fuzz_sql_text(row.get("source_id"))
        let tid = mig_fuzz_sql_text(row.get("target_id"))
        if gone_b_ids.get(sid).unwrap_or(false) {
          gone_bchild_ids.set(tid, true)
        }
      }
    None => ()
  }
  drv_v1.close()

  // Approval necessity oracle (Oracle 0b & Oracle 0):
  // - Every DestructiveScope requirement/safety entry MUST name a v1 existing record type.
  // - Every DestructiveScope decision MUST carry deduplicated IDs that are a subset of pre-migration rows.
  let assert_approval_necessity = fn(
    diff : MigrationDiff,
    approved : MigrationDiff,
  ) -> Unit raise Error {
    for req in diff.required_decisions {
      match req {
        MigrationDecisionRequirement::DestructiveScope(
          data_context~,
          record_name~,
          ..
        ) =>
          match record_name {
            Some(rn) =>
              if !v1_record_names.get(rn).unwrap_or(false) {
                fail(
                  fail_ctx(
                    "oracle-0b-scope-necessity",
                    "destructive-scope requirement " +
                    data_context +
                    " names non-v1 record '" +
                    rn +
                    "'",
                  ),
                )
              }
            None =>
              fail(
                fail_ctx(
                  "oracle-0b-scope-necessity",
                  "destructive-scope requirement " +
                  data_context +
                  " has missing record_name",
                ),
              )
          }
        _ => ()
      }
    }
    for sc in diff.safety.destructive_scopes {
      match sc.record_name {
        Some(rn) =>
          if !v1_record_names.get(rn).unwrap_or(false) {
            fail(
              fail_ctx(
                "oracle-0b-safety-scope",
                "safety destructive_scope " +
                sc.data_context +
                " names non-v1 record '" +
                rn +
                "'",
              ),
            )
          }
        None =>
          fail(
            fail_ctx(
              "oracle-0b-safety-scope",
              "safety destructive_scope " +
              sc.data_context +
              " has missing record_name",
            ),
          )
      }
    }
    for dec in approved.decisions {
      match dec {
        MigrationDecision::DestructiveScope(
          data_context~,
          record_name~,
          ids~,
          ..
        ) => {
          let seen : Map[String, Bool] = Map([])
          for id in ids {
            if seen.get(id).unwrap_or(false) {
              fail(
                fail_ctx(
                  "oracle-0-dup-scope-id",
                  "destructive-scope " +
                  data_context +
                  " contains duplicate id '" +
                  id +
                  "'",
                ),
              )
            }
            seen.set(id, true)
          }
          match record_name {
            Some(rn) => {
              let existing = v1_existing_ids.get(rn).unwrap_or(Map([]))
              for id in ids {
                if !existing.get(id).unwrap_or(false) {
                  fail(
                    fail_ctx(
                      "oracle-0-foreign-scope-id",
                      "destructive-scope " +
                      data_context +
                      " (" +
                      rn +
                      ") lists id '" +
                      id +
                      "' not present in pre-migration rows",
                    ),
                  )
                }
              }
            }
            None => ()
          }
        }
        _ => ()
      }
    }
  }

  let build_approved = async fn(
    ctrl : @runtime.Controller,
  ) -> (MigrationDiff, MigrationDiff) {
    let raw_diff = engine.generate_migration_diff(ctrl)
    // Optional bad-truth injection for SpuriousApprovalForNewHost
    let diff = if bad_truth == DestrFuzzBadTruth::SpuriousApprovalForNewHost {
      let reqs = raw_diff.required_decisions.copy()
      reqs.push(
        MigrationDecisionRequirement::DestructiveScope(
          data_context="MigMir._isDeleted_",
          record_name=Some("MigMir"),
          ids=[],
          reason="injected spurious new-host approval",
        ),
      )
      { ..raw_diff, required_decisions: reqs, }
    } else {
      raw_diff
    }

    let comp_overrides : Map[String, ComputationDecisionKind] = Map([])
    let omit_scopes : Map[String, Bool] = Map([])
    let empty_scopes : Map[String, Bool] = Map([])
    let b_is_del_ctx = "MigB." + @core.hard_deletion_property_name
    match mutation {
      DestrMutation::CountChange(decision_changed~) =>
        if !decision_changed {
          comp_overrides.set(
            "global:migd_cnt_a",
            ComputationDecisionKind::Unchanged,
          )
        }
      DestrMutation::HardDeletionStateOnly(omit_scope~) => {
        comp_overrides.set(b_is_del_ctx, ComputationDecisionKind::StateOnly)
        if omit_scope {
          omit_scopes.set(b_is_del_ctx, true)
        } else {
          empty_scopes.set(b_is_del_ctx, true)
        }
      }
      _ => ()
    }
    let decs = mig_fuzz_build_decisions(
      diff,
      comp_overrides~,
      omit_scope_contexts=omit_scopes,
      empty_scope_contexts=empty_scopes,
    )
    let approved = approve_migration_diff(diff, decs)
    (diff, approved)
  }

  // ---- Phase 2A: Blocked destructive mutations must fail closed with lossless v1 state ----
  if blocked {
    let drv_blk = open_driver()
    let ctrl_blk = destr_build_controller(v2_schema, drv_blk, clock)
    let (diff_blk, approved_blk) = build_approved(ctrl_blk)
    if diff_blk.safety.blocking_changes.length() == 0 {
      drv_blk.close()
      fail(
        fail_ctx(
          "blocked-diff", "blocked mutation produced ZERO blocking_changes",
        ),
      )
    }
    let mut blocked_rejected = false
    try {
      let _ = engine.migrate(
        ctrl_blk,
        options=MigrationOptions::new(approved_diff=Some(approved_blk)),
      )
    } catch {
      MigrationError::PhysicalLayoutChange(..) => blocked_rejected = true
      err => {
        drv_blk.close()
        fail(
          fail_ctx(
            "blocked-migrate",
            "expected PhysicalLayoutChange for blocked mutation, got: " +
            err.message(),
          ),
        )
      }
    }
    if !blocked_rejected {
      drv_blk.close()
      fail(
        fail_ctx(
          "blocked-migrate", "blocked destructive mutation was silently migrated (fail-open)",
        ),
      )
    }
    drv_blk.close()

    // Re-attach v1 Controller and assert 100% lossless snapshot
    let drv_probe = open_driver()
    let ctrl_probe = destr_build_controller(v1_schema, drv_probe, clock)
    let att = engine.setup(ctrl_probe, options=SetupMigrationOptions::attach())
    if att.mode != Some(SetupManifestMode::Exact) {
      drv_probe.close()
      fail(
        fail_ctx(
          "blocked-lossless", "v1 attach after blocked migration was not Exact",
        ),
      )
    }
    let after_blk = mig_fuzz_take_snapshot(
      ctrl_probe,
      ["MigA", "MigB", "MigBChild"],
      ["MigRelAB", "MigBChildren"],
      ignore_fields,
    )
    {
      errdefer @async.protect_from_cancel(async fn() { drv_probe.close() })
      mig_fuzz_assert_snapshot_equal(
        before_snap,
        after_blk,
        Map([]),
        Map([]),
        fail_ctx("blocked-lossless", "blocked migration mutated v1 data"),
      )
    }
    drv_probe.close()
    return
  }

  // ---- Phase 2B: Allowed destructive/change migration (with even-seed kill-resume) ----
  let all_fault_points = all_migration_fault_points()
  if inject_fault {
    let use_driver_fault = seed % 4 == 0
    let drv_try1 = open_driver()
    let fail_call = 2 + rng.next_int(22)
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
    let ctrl_try1 = destr_build_controller(v2_schema, drv_for_try1, clock)
    let (diff1, approved1) = build_approved(ctrl_try1)
    {
      errdefer @async.protect_from_cancel(async fn() { drv_try1.close() })
      assert_approval_necessity(diff1, approved1)
    }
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
          fault_injector=phase_inj_opt,
        ),
      )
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
      let drv_res = open_driver()
      let ctrl_res = destr_build_controller(v2_schema, drv_res, clock)
      let cur_manifest = load_migration_manifest(drv_res)
      let v2_hash = engine.build_manifest(v2_schema).model_hash
      let resume_approved = match cur_manifest {
        Some(m) =>
          if m.model_hash == v2_hash || seed % 8 == 0 {
            approved1
          } else {
            let (dr, ar) = build_approved(ctrl_res)
            assert_approval_necessity(dr, ar)
            ar
          }
        None => approved1
      }
      try {
        let _ = engine.migrate(
          ctrl_res,
          options=MigrationOptions::new(approved_diff=Some(resume_approved)),
        )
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
  } else {
    let drv_mig = open_driver()
    let ctrl_mig = destr_build_controller(v2_schema, drv_mig, clock)
    let (diff, approved) = build_approved(ctrl_mig)
    {
      errdefer @async.protect_from_cancel(async fn() { drv_mig.close() })
      assert_approval_necessity(diff, approved)
    }
    try {
      let _ = engine.migrate(
        ctrl_mig,
        options=MigrationOptions::new(approved_diff=Some(approved)),
      )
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
  let ctrl_v2 = destr_build_controller(v2_schema, drv_v2, clock)
  let att_v2 = engine.setup(ctrl_v2, options=SetupMigrationOptions::attach())
  if att_v2.mode != Some(SetupManifestMode::Exact) {
    drv_v2.close()
    fail(fail_ctx("oracle-attach", "post-migration attach was not Exact"))
  }

  // Optional bad-truth injections right before oracle evaluation (for bad-truth sensitivity qualification)
  match bad_truth {
    DestrFuzzBadTruth::StaleTransformRowLeftBehind => {
      // Simulate TransformShrink failing to delete a stale derived row
      let _ = ctrl_v2
        .storage(@kernel.Cap::mint())
        .create(
          @kernel.Cap::mint(),
          drv_v2,
          "MigDrv",
          Map([
            ("src_id", @driver.SqlValue::Text("stale_src")),
            ("tag", @driver.SqlValue::Text("d:stale_low")),
            ("value", @driver.SqlValue::Float(10.0)),
          ]),
          [],
        )
    }
    DestrFuzzBadTruth::FilteredExitMissedDownstream =>
      // Simulate FilteredEntity exit not propagating to downstream bigSum
      ctrl_v2
      .storage(@kernel.Cap::mint())
      .set_global_value(
        @kernel.Cap::mint(),
        drv_v2,
        "migd_big_sum",
        @driver.SqlValue::Float(999999.0),
      )
    DestrFuzzBadTruth::StateOnlyUnexpectedDeletion =>
      // Simulate HardDeletionStateOnly mistakenly deleting a 'gone' B row
      for gid, _ in gone_b_ids {
        let _ = ctrl_v2
          .test_writer(@test_support.TestCap::mint())
          .delete_fact(
            "MigB",
            @storage.MatchExp::Eq("id", @driver.SqlValue::Text(gid)),
          )
        break
      }
    _ => ()
  }

  // Oracle 1: Unrelated surface data fidelity + exact deletion expectation
  let after_snap = mig_fuzz_take_snapshot(
    ctrl_v2,
    ["MigA", "MigB", "MigBChild"],
    ["MigRelAB", "MigBChildren"],
    ignore_fields,
  )
  let expect_del_entities : Map[String, Map[String, Bool]] = Map([])
  let expect_del_endpoints : Map[String, Bool] = Map([])
  if mutation == DestrMutation::HardDeletion {
    expect_del_entities.set("MigB", gone_b_ids)
    expect_del_entities.set("MigBChild", gone_bchild_ids)
    for id, _ in gone_b_ids {
      expect_del_endpoints.set(id, true)
    }
    for id, _ in gone_bchild_ids {
      expect_del_endpoints.set(id, true)
    }
  }
  {
    errdefer @async.protect_from_cancel(async fn() { drv_v2.close() })
    mig_fuzz_assert_snapshot_equal(
      before_snap,
      after_snap,
      expect_del_entities,
      expect_del_endpoints,
      fail_ctx("oracle-1-fidelity", "post-migration snapshot mismatch"),
    )
  }

  // Oracle 2: Mutation-specific independent naive recomputation oracle
  let a_rows = ctrl_v2.find_records("MigA")
  match mutation {
    DestrMutation::TransformShrink => {
      let drv_rows = ctrl_v2.find_records("MigDrv")
      let actual_tags = mig_fuzz_sort_strings(
        drv_rows.map(fn(r) { mig_fuzz_sql_text(r.get("tag")) }),
      )
      let expected_tags_raw : Array[String] = []
      for r in a_rows {
        if mig_fuzz_sql_int(r.get("score")).unwrap_or(0L) > 50L {
          expected_tags_raw.push("d:" + mig_fuzz_sql_text(r.get("label")))
        }
      }
      let expected_tags = mig_fuzz_sort_strings(expected_tags_raw)
      if actual_tags != expected_tags {
        drv_v2.close()
        fail(
          fail_ctx(
            "oracle-2-transform-shrink",
            "derived rows diverge from naive recompute: actual=" +
            @debug.to_string(actual_tags) +
            " expected=" +
            @debug.to_string(expected_tags),
          ),
        )
      }
    }
    DestrMutation::TransformValueChange => {
      let drv_rows = ctrl_v2.find_records("MigDrv")
      let actual_vals : Array[Double] = drv_rows.map(fn(r) {
        mig_fuzz_sql_double(r.get("value")).unwrap_or(0.0)
      })
      actual_vals.sort()
      let expected_vals = destr_naive_derived_values(a_rows, mutation)
      if actual_vals.length() != expected_vals.length() {
        drv_v2.close()
        fail(
          fail_ctx(
            "oracle-2-transform-val-len",
            "derived row count mismatch: actual=" +
            actual_vals.length().to_string() +
            " expected=" +
            expected_vals.length().to_string(),
          ),
        )
      }
      for i = 0; i < actual_vals.length(); i = i + 1 {
        if !mig_fuzz_approx_eq(actual_vals[i], expected_vals[i]) {
          drv_v2.close()
          fail(
            fail_ctx(
              "oracle-2-transform-val",
              "derived value mismatch at idx " +
              i.to_string() +
              ": actual=" +
              actual_vals[i].to_string() +
              " expected=" +
              expected_vals[i].to_string(),
            ),
          )
        }
      }
    }
    DestrMutation::HardDeletion => {
      let b_rows = ctrl_v2.find_records("MigB")
      for r in b_rows {
        if mig_fuzz_sql_text(r.get("label")) == "gone" {
          drv_v2.close()
          fail(
            fail_ctx(
              "oracle-2-hard-del", "'gone' MigB row survived _isDeleted_ recompute",
            ),
          )
        }
      }
      let cnt_b = ctrl_v2.get_global_value("migd_cnt_b")
      if !mig_fuzz_sql_eq(
          cnt_b,
          Some(@driver.SqlValue::Int(b_rows.length().to_int64())),
        ) {
        drv_v2.close()
        fail(
          fail_ctx(
            "oracle-2-hard-del-cntb",
            "migd_cnt_b=" +
            mig_fuzz_sql_fmt(cnt_b) +
            " expected=" +
            b_rows.length().to_string(),
          ),
        )
      }
      let bchild_rows = ctrl_v2.find_records("MigBChild")
      let cnt_bc = ctrl_v2.get_global_value("migd_cnt_bchild")
      if !mig_fuzz_sql_eq(
          cnt_bc,
          Some(@driver.SqlValue::Int(bchild_rows.length().to_int64())),
        ) {
        drv_v2.close()
        fail(
          fail_ctx(
            "oracle-2-hard-del-cntbchild",
            "migd_cnt_bchild=" +
            mig_fuzz_sql_fmt(cnt_bc) +
            " expected=" +
            bchild_rows.length().to_string(),
          ),
        )
      }
    }
    DestrMutation::HardDeletionStateOnly(..) => {
      let b_rows = ctrl_v2.find_records("MigB")
      let cnt_b = ctrl_v2.get_global_value("migd_cnt_b")
      if !mig_fuzz_sql_eq(
          cnt_b,
          Some(@driver.SqlValue::Int(b_rows.length().to_int64())),
        ) {
        drv_v2.close()
        fail(
          fail_ctx(
            "oracle-2-state-only-cntb",
            "migd_cnt_b=" +
            mig_fuzz_sql_fmt(cnt_b) +
            " expected=" +
            b_rows.length().to_string(),
          ),
        )
      }
    }
    DestrMutation::HardDeletionNewHost => {
      let mir_rows = ctrl_v2.find_records("MigMir")
      let actual_mir = mig_fuzz_sort_strings(
        mir_rows.map(fn(r) {
          mig_fuzz_sql_text(r.get("label")) +
          "|" +
          mig_fuzz_sql_int(r.get("score")).unwrap_or(0L).to_string()
        }),
      )
      let expected_mir_raw : Array[String] = []
      for r in a_rows {
        let sc = mig_fuzz_sql_int(r.get("score")).unwrap_or(0L)
        if sc >= 50L {
          expected_mir_raw.push(
            mig_fuzz_sql_text(r.get("label")) + "|" + sc.to_string(),
          )
        }
      }
      let expected_mir = mig_fuzz_sort_strings(expected_mir_raw)
      if actual_mir != expected_mir {
        drv_v2.close()
        fail(
          fail_ctx(
            "oracle-2-new-host",
            "MigMir rows diverge from naive A(score>=50): actual=" +
            @debug.to_string(actual_mir) +
            " expected=" +
            @debug.to_string(expected_mir),
          ),
        )
      }
    }
    DestrMutation::RemoveEmptyEntity => {
      let cat = introspect_database_catalog(drv_v2)
      if cat.tables.get("MigRetired") is Some(_) {
        drv_v2.close()
        fail(
          fail_ctx(
            "oracle-2-remove-empty", "MigRetired table still exists in catalog after approved EmptyFactRecordRemoval",
          ),
        )
      }
    }
    DestrMutation::CountChange(decision_changed~) => {
      let cnt_a = ctrl_v2.get_global_value("migd_cnt_a")
      if decision_changed {
        let mut expected = 0L
        for r in a_rows {
          if mig_fuzz_sql_int(r.get("score")).unwrap_or(0L) > 50L {
            expected = expected + 1L
          }
        }
        if !mig_fuzz_sql_eq(cnt_a, Some(@driver.SqlValue::Int(expected))) {
          drv_v2.close()
          fail(
            fail_ctx(
              "oracle-2-count-changed",
              "migd_cnt_a=" +
              mig_fuzz_sql_fmt(cnt_a) +
              " expected=" +
              expected.to_string(),
            ),
          )
        }
      } else if !mig_fuzz_sql_eq(cnt_a, before_cnt_a) {
        drv_v2.close()
        fail(
          fail_ctx(
            "oracle-2-count-unchanged",
            "migd_cnt_a=" +
            mig_fuzz_sql_fmt(cnt_a) +
            " expected frozen pre-migration=" +
            mig_fuzz_sql_fmt(before_cnt_a),
          ),
        )
      }
    }
    DestrMutation::ComputationTypeChange => {
      let cnt_a = ctrl_v2.get_global_value("migd_cnt_a")
      let mut expected_sum = 0.0
      for r in a_rows {
        expected_sum = expected_sum +
          mig_fuzz_sql_double(r.get("score")).unwrap_or(0.0)
      }
      if !mig_fuzz_sql_eq(cnt_a, Some(@driver.SqlValue::Float(expected_sum))) {
        drv_v2.close()
        fail(
          fail_ctx(
            "oracle-2-type-change",
            "migd_cnt_a=" +
            mig_fuzz_sql_fmt(cnt_a) +
            " expected Summation=" +
            expected_sum.to_string(),
          ),
        )
      }
    }
    DestrMutation::Takeover =>
      for r in a_rows {
        let expected_tag = "t:" + mig_fuzz_sql_text(r.get("label"))
        let actual_tag = mig_fuzz_sql_text(r.get("tag"))
        if actual_tag != expected_tag {
          drv_v2.close()
          fail(
            fail_ctx(
              "oracle-2-takeover",
              "MigA#" +
              r.id().unwrap_or("") +
              ".tag='" +
              actual_tag +
              "' expected='" +
              expected_tag +
              "'",
            ),
          )
        }
      }
    _ => ()
  }

  // Oracle 2b: Shared filtered-chain naive oracle (MigDrv -> MigBig(value>50) -> migd_big_sum)
  let naive_vals = destr_naive_derived_values(a_rows, mutation)
  let mut expected_big_sum = 0.0
  for v in naive_vals {
    if v > 50.0 {
      expected_big_sum = expected_big_sum + v
    }
  }
  let actual_big_sum = mig_fuzz_sql_double(
    ctrl_v2.get_global_value("migd_big_sum"),
  ).unwrap_or(-1.0)
  if !mig_fuzz_approx_eq(actual_big_sum, expected_big_sum) {
    drv_v2.close()
    fail(
      fail_ctx(
        "oracle-2b-filtered-chain",
        "migd_big_sum=" +
        actual_big_sum.to_string() +
        " naive_filtered_sum=" +
        expected_big_sum.to_string(),
      ),
    )
  }

  // Oracle 3: Post-migration live incremental write smoke
  let cnt_a_before = mig_fuzz_sql_double(ctrl_v2.get_global_value("migd_cnt_a")).unwrap_or(
    0.0,
  )
  let drv_before = ctrl_v2.find_records("MigDrv").length()
  let smoke_a = ctrl_v2
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "MigA",
      Map([
        ("label", @driver.SqlValue::Text("post")),
        ("score", @driver.SqlValue::Int(80L)),
      ]),
    )
  let cnt_a_after = mig_fuzz_sql_double(ctrl_v2.get_global_value("migd_cnt_a")).unwrap_or(
    0.0,
  )
  let expected_inc = if mutation == DestrMutation::ComputationTypeChange {
    80.0
  } else {
    1.0
  }
  if !mig_fuzz_approx_eq(cnt_a_after, cnt_a_before + expected_inc) {
    drv_v2.close()
    fail(
      fail_ctx(
        "oracle-3-smoke-cnta",
        "migd_cnt_a " +
        cnt_a_before.to_string() +
        " -> " +
        cnt_a_after.to_string() +
        ", expected +" +
        expected_inc.to_string(),
      ),
    )
  }
  if mutation == DestrMutation::Takeover {
    let read_a = ctrl_v2
      .find_one(
        "MigA",
        @storage.MatchExp::Eq(
          "id",
          @driver.SqlValue::Text(smoke_a.id().unwrap_or("")),
        ),
      )
      .unwrap()
    if mig_fuzz_sql_text(read_a.get("tag")) != "t:post" {
      drv_v2.close()
      fail(
        fail_ctx(
          "oracle-3-smoke-takeover",
          "new MigA row tag='" +
          mig_fuzz_sql_text(read_a.get("tag")) +
          "' expected 't:post'",
        ),
      )
    }
  }
  let drv_after = ctrl_v2.find_records("MigDrv").length()
  if drv_after != drv_before + 1 {
    drv_v2.close()
    fail(
      fail_ctx(
        "oracle-3-smoke-drv",
        "MigDrv count " +
        drv_before.to_string() +
        " -> " +
        drv_after.to_string() +
        ", expected +1",
      ),
    )
  }
  let smoke_drv_val = if mutation == DestrMutation::TransformValueChange {
    56.0
  } else {
    80.0
  }
  let big_sum_after = mig_fuzz_sql_double(
    ctrl_v2.get_global_value("migd_big_sum"),
  ).unwrap_or(0.0)
  if !mig_fuzz_approx_eq(big_sum_after, actual_big_sum + smoke_drv_val) {
    drv_v2.close()
    fail(
      fail_ctx(
        "oracle-3-smoke-bigsum",
        "migd_big_sum " +
        actual_big_sum.to_string() +
        " -> " +
        big_sum_after.to_string() +
        ", expected +" +
        smoke_drv_val.to_string(),
      ),
    )
  }
  // For CountChange(Unchanged): verify live predicate (score > 50) applies to new low-score row (+0)
  match mutation {
    DestrMutation::CountChange(decision_changed=false) => {
      let _ = ctrl_v2
        .test_writer(@test_support.TestCap::mint())
        .create_fact(
          "MigA",
          Map([
            ("label", @driver.SqlValue::Text("post-low-cnt")),
            ("score", @driver.SqlValue::Int(10L)),
          ]),
        )
      let cnt_after_low = mig_fuzz_sql_double(
        ctrl_v2.get_global_value("migd_cnt_a"),
      ).unwrap_or(0.0)
      if !mig_fuzz_approx_eq(cnt_after_low, cnt_a_after) {
        drv_v2.close()
        fail(
          fail_ctx(
            "oracle-3-smoke-unchanged-pred",
            "CountChange(unchanged) live predicate failed on score=10: " +
            cnt_a_after.to_string() +
            " -> " +
            cnt_after_low.to_string(),
          ),
        )
      }
    }
    DestrMutation::HardDeletionNewHost => {
      let mir_after_high = ctrl_v2.find_records("MigMir").length()
      let _ = ctrl_v2
        .test_writer(@test_support.TestCap::mint())
        .create_fact(
          "MigA",
          Map([
            ("label", @driver.SqlValue::Text("post-low-mir")),
            ("score", @driver.SqlValue::Int(10L)),
          ]),
        )
      let mir_after_low = ctrl_v2.find_records("MigMir").length()
      if mir_after_low != mir_after_high {
        drv_v2.close()
        fail(
          fail_ctx(
            "oracle-3-smoke-newhost", "new host MigMir failed to hard-delete mirrored score=10 row live",
          ),
        )
      }
    }
    DestrMutation::HardDeletionStateOnly(..) => {
      let created_gone = ctrl_v2
        .test_writer(@test_support.TestCap::mint())
        .create_fact(
          "MigB",
          Map([
            ("label", @driver.SqlValue::Text("gone")),
            ("score", @driver.SqlValue::Int(1L)),
          ]),
        )
      let found = ctrl_v2.find_one(
        "MigB",
        @storage.MatchExp::Eq(
          "id",
          @driver.SqlValue::Text(created_gone.id().unwrap_or("")),
        ),
      )
      if found is Some(_) {
        drv_v2.close()
        fail(
          fail_ctx(
            "oracle-3-smoke-state-only", "post-migration 'gone' MigB row survived after StateOnly migration",
          ),
        )
      }
    }
    _ => ()
  }

  drv_v2.close()
}

///|
/// Axiom v2 Destructive, Lossy-Narrowing, Illegal Preserve-Takeover, N-1 Compatibility,
/// and Explicit-`batch_size` Atomic Rollback Guard fuzz runner.
async fn run_v2_destructive_variant(
  sqlite_path : String?,
  pg_url : String?,
  seed : Int32,
  rng : MigFuzzRng,
  mutation : DestrMutation,
  bad_truth : DestrFuzzBadTruth,
  clock : @runtime.ManualClock,
  engine : MigrationEngine,
  fail_ctx : (String, String) -> String,
) -> Unit {
  let open_driver = async fn() -> &@driver.DatabaseDriver {
    match (sqlite_path, pg_url) {
      (Some(p), None) => mig_fuzz_open_sqlite_file(p)
      (None, Some(u)) => @driver.PostgresDriver::open(u)
      _ => fail(fail_ctx("v2-destr-open", "invalid backend config"))
    }
  }
  let make_ctrl = fn(
    schema : @core.Schema,
    drv : &@driver.DatabaseDriver,
    cbs : @computations.ComputationCallbacks?,
  ) -> @runtime.Controller {
    let c = @runtime.Controller::new(schema, drv, clock~)
    @computations.register_builtin_computations_on_controller(c, callbacks=cbs)
    c
  }

  match mutation {
    DestrMutation::BlockedLossyNarrowing => {
      let narrow_kind = rng.next_int(3)
      let s1 = @core.Schema::compile([
        @core.SchemaModule::new("v2_lossy_v1", entities=[
          @core.Entity::new("V2LossyLedger", properties=[
            @core.Property::string("code", nullable=false),
            @core.Property::decimal(
              "dec_val",
              precision=18,
              scale=6,
              nullable=false,
            ),
            @core.Property::float("flt_val", nullable=false),
          ]),
        ]),
      ])
      let v2_props : Array[@core.Property] = match narrow_kind {
        0 =>
          [
            @core.Property::string("code", nullable=false),
            @core.Property::decimal(
              "dec_val",
              precision=10,
              scale=2,
              nullable=false,
            ),
            @core.Property::float("flt_val", nullable=false),
          ]
        1 =>
          [
            @core.Property::string("code", nullable=false),
            @core.Property::decimal(
              "dec_val",
              precision=18,
              scale=6,
              nullable=false,
            ),
            @core.Property::int("flt_val", nullable=false),
          ]
        _ =>
          [
            @core.Property::string("code", nullable=false),
            @core.Property::int("dec_val", nullable=false),
            @core.Property::float("flt_val", nullable=false),
          ]
      }
      let s2 = @core.Schema::compile([
        @core.SchemaModule::new("v2_lossy_v2", entities=[
          @core.Entity::new("V2LossyLedger", properties=v2_props),
        ]),
      ])
      let drv1 = open_driver()
      let c1 = make_ctrl(s1, drv1, None)
      let _ = engine.setup(c1, options=SetupMigrationOptions::install())
      let n = 4 + rng.next_int(5)
      for i = 0; i < n; i = i + 1 {
        let _ = c1
          .test_writer(@test_support.TestCap::mint())
          .create_fact(
            "V2LossyLedger",
            Map([
              ("code", @driver.SqlValue::Text("l_" + i.to_string())),
              (
                "dec_val",
                @driver.SqlValue::Decimal(
                  mig_fuzz_decimal((10 + i).to_string() + ".123456"),
                ),
              ),
              ("flt_val", @driver.SqlValue::Float(1.5 + i.to_double())),
            ]),
          )
      }
      let before_snap = mig_fuzz_take_snapshot(
        c1,
        ["V2LossyLedger"],
        [],
        Map([]),
      )
      drv1.close()

      let drv2 = open_driver()
      let c2 = make_ctrl(s2, drv2, None)
      let raw_diff = engine.generate_migration_diff(c2)
      let diff = if bad_truth == DestrFuzzBadTruth::LossyNarrowingFailOpen {
        { ..raw_diff, safety: { ..raw_diff.safety, blocking_changes: [], }, }
      } else {
        raw_diff
      }
      let mut has_unsup = false
      for bc in diff.safety.blocking_changes {
        if bc.kind == BlockingChangeKind::UnsupportedDestructiveSchemaChange {
          has_unsup = true
        }
      }
      if !has_unsup {
        drv2.close()
        fail(
          fail_ctx(
            "v2-lossy-diff", "lossy narrowing failed to produce UnsupportedDestructiveSchemaChange blocking_change",
          ),
        )
      }
      if diff.compatibility.compatible {
        drv2.close()
        fail(
          fail_ctx(
            "v2-lossy-compat", "lossy narrowing was mistakenly classified as N-1 compatible",
          ),
        )
      }
      let approved = approve_migration_diff(
        diff,
        mig_fuzz_build_decisions(diff),
      )
      let mut rejected = false
      try {
        let _ = engine.migrate(
          c2,
          options=MigrationOptions::new(approved_diff=Some(approved)),
        )
      } catch {
        MigrationError::PhysicalLayoutChange(..) => rejected = true
        err => {
          drv2.close()
          fail(
            fail_ctx(
              "v2-lossy-migrate",
              "expected PhysicalLayoutChange for lossy narrowing, got: " +
              err.message(),
            ),
          )
        }
      }
      if !rejected {
        drv2.close()
        fail(
          fail_ctx(
            "v2-lossy-migrate", "lossy narrowing migrated silently (fail-open)",
          ),
        )
      }
      drv2.close()

      let drv3 = open_driver()
      let c3 = make_ctrl(s1, drv3, None)
      let att = engine.setup(c3, options=SetupMigrationOptions::attach())
      if att.mode != Some(SetupManifestMode::Exact) {
        drv3.close()
        fail(
          fail_ctx("v2-lossy-lossless", "v1 attach after lossy block not Exact"),
        )
      }
      let after_snap = mig_fuzz_take_snapshot(
        c3,
        ["V2LossyLedger"],
        [],
        Map([]),
      )
      {
        errdefer @async.protect_from_cancel(async fn() { drv3.close() })
        mig_fuzz_assert_snapshot_equal(
          before_snap,
          after_snap,
          Map([]),
          Map([]),
          fail_ctx(
            "v2-lossy-lossless", "v1 snapshot drifted after blocked lossy narrowing",
          ),
        )
      }
      drv3.close()
    }
    DestrMutation::InvalidPreserveTakeoverNull => {
      let s1 = @core.Schema::compile([
        @core.SchemaModule::new("v2_tk_nn_v1", entities=[
          @core.Entity::new("V2TkNnHost", properties=[
            @core.Property::string("code", nullable=false),
            @core.Property::int("cnt", nullable=true),
          ]),
          @core.Entity::new("V2TkNnItem", properties=[
            @core.Property::string("host_code", nullable=false),
          ]),
        ]),
      ])
      let s2 = @core.Schema::compile([
        @core.SchemaModule::new(
          "v2_tk_nn_v2",
          entities=[
            @core.Entity::new("V2TkNnHost", properties=[
              @core.Property::string("code", nullable=false),
              @core.Property::int("cnt", nullable=false),
            ]),
            @core.Entity::new("V2TkNnItem", properties=[
              @core.Property::string("host_code", nullable=false),
            ]),
          ],
          computation_bindings=[
            @core.ComputationBinding::new(
              target=@core.BindingTarget::Property(
                record="V2TkNnHost",
                property="cnt",
              ),
              spec=@core.ComputationSpec::Count(
                @core.CountSpec::new(record_name="V2TkNnItem"),
              ),
              join_key=Some(
                @core.JoinKeySpec::equi_join([
                  @core.KeyEquiJoinPair::new(
                    host_property="code",
                    source_property="host_code",
                  ),
                ]),
              ),
            ),
          ],
        ),
      ])
      let drv1 = open_driver()
      let c1 = make_ctrl(s1, drv1, None)
      let _ = engine.setup(c1, options=SetupMigrationOptions::install())
      let n = 4 + rng.next_int(4)
      for i = 0; i < n; i = i + 1 {
        let fields : Map[String, @driver.SqlValue] = Map([
          ("code", @driver.SqlValue::Text("h_" + i.to_string())),
        ])
        if i != n - 1 {
          fields.set("cnt", @driver.SqlValue::Int((i + 1).to_int64()))
        }
        let _ = c1
          .test_writer(@test_support.TestCap::mint())
          .create_fact("V2TkNnHost", fields)
      }
      let before_snap = mig_fuzz_take_snapshot(
        c1,
        ["V2TkNnHost", "V2TkNnItem"],
        [],
        Map([]),
      )
      drv1.close()

      let drv2 = open_driver()
      let c2 = make_ctrl(s2, drv2, None)
      let diff = engine.generate_migration_diff(c2)
      let approved = approve_migration_diff(
        diff,
        mig_fuzz_build_decisions(
          diff,
          takeover_strategy_overrides=Map([
            (
              "V2TkNnHost.cnt",
              TakeoverStrategy::TakeoverPreserveExisting.as_str(),
            ),
          ]),
        ),
      )
      let mut rejected = false
      try {
        let _ = engine.migrate(
          c2,
          options=MigrationOptions::new(approved_diff=Some(approved)),
        )
      } catch {
        MigrationError::InvalidApprovedDiff(..) => rejected = true
        err => {
          drv2.close()
          fail(
            fail_ctx(
              "v2-preserve-null",
              "expected InvalidApprovedDiff for NULL in preserve takeover, got: " +
              err.message(),
            ),
          )
        }
      }
      if !rejected {
        drv2.close()
        fail(
          fail_ctx(
            "v2-preserve-null", "TakeoverPreserveExisting silently accepted NULL in non-null column",
          ),
        )
      }
      drv2.close()

      let drv3 = open_driver()
      let c3 = make_ctrl(s1, drv3, None)
      let att = engine.setup(c3, options=SetupMigrationOptions::attach())
      if att.mode != Some(SetupManifestMode::Exact) {
        drv3.close()
        fail(
          fail_ctx(
            "v2-preserve-null-rollback", "v1 attach not Exact after rollback",
          ),
        )
      }
      let after_snap = mig_fuzz_take_snapshot(
        c3,
        ["V2TkNnHost", "V2TkNnItem"],
        [],
        Map([]),
      )
      {
        errdefer @async.protect_from_cancel(async fn() { drv3.close() })
        mig_fuzz_assert_snapshot_equal(
          before_snap,
          after_snap,
          Map([]),
          Map([]),
          fail_ctx(
            "v2-preserve-null-rollback", "v1 data drifted after preserve-null rollback",
          ),
        )
      }
      drv3.close()
    }
    DestrMutation::InvalidPreserveTakeoverState => {
      let s1 = @core.Schema::compile([
        @core.SchemaModule::new("v2_tk_st_v1", entities=[
          @core.Entity::new("V2TkStHost", properties=[
            @core.Property::string("code", nullable=false),
            @core.Property::string("status", nullable=false),
            @core.Property::int("ver", nullable=false),
          ]),
          @core.Entity::new("V2TkStEv", properties=[
            @core.Property::string("host_id", nullable=false),
          ]),
        ]),
      ])
      let s2 = @core.Schema::compile([
        @core.SchemaModule::new(
          "v2_tk_st_v2",
          entities=[
            @core.Entity::new("V2TkStHost", properties=[
              @core.Property::string("code", nullable=false),
              @core.Property::string("status", nullable=false),
              @core.Property::int("ver", nullable=false),
            ]),
            @core.Entity::new("V2TkStEv", properties=[
              @core.Property::string("host_id", nullable=false),
            ]),
          ],
          computation_bindings=[
            @core.ComputationBinding::new(
              id=Some("v2_tk_st_rsm"),
              target=@core.BindingTarget::Properties(record="V2TkStHost", properties=[
                "status", "ver",
              ]),
              spec=@core.ComputationSpec::RecordStateMachine(
                @core.RecordStateMachineSpec::new(
                  state_property="status",
                  owned_properties=["ver"],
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
                      trigger_record="V2TkStEv",
                      target_id_path="host_id",
                      patch_fields=[
                        @core.FieldPatchSpec::new(
                          property="ver",
                          expr=@core.FieldPatchExpr::IncrementInt(
                            field="ver",
                            delta=1L,
                          ),
                        ),
                      ],
                    ),
                  ],
                  version_property=Some("ver"),
                ),
              ),
            ),
          ],
        ),
      ])
      let drv1 = open_driver()
      let c1 = make_ctrl(s1, drv1, None)
      let _ = engine.setup(c1, options=SetupMigrationOptions::install())
      let n = 4 + rng.next_int(4)
      for i = 0; i < n; i = i + 1 {
        let st = if i == n - 1 { "corrupted_illegal_state" } else { "idle" }
        let _ = c1
          .test_writer(@test_support.TestCap::mint())
          .create_fact(
            "V2TkStHost",
            Map([
              ("code", @driver.SqlValue::Text("s_" + i.to_string())),
              ("status", @driver.SqlValue::Text(st)),
              ("ver", @driver.SqlValue::Int(i.to_int64())),
            ]),
          )
      }
      let before_snap = mig_fuzz_take_snapshot(
        c1,
        ["V2TkStHost", "V2TkStEv"],
        [],
        Map([]),
      )
      drv1.close()

      let drv2 = open_driver()
      let c2 = make_ctrl(s2, drv2, None)
      let diff = engine.generate_migration_diff(c2)
      let approved = approve_migration_diff(
        diff,
        mig_fuzz_build_decisions(
          diff,
          takeover_strategy_overrides=Map([
            (
              "v2_tk_st_rsm",
              TakeoverStrategy::TakeoverPreserveExisting.as_str(),
            ),
          ]),
        ),
      )
      let mut rejected = false
      try {
        let _ = engine.migrate(
          c2,
          options=MigrationOptions::new(approved_diff=Some(approved)),
        )
      } catch {
        MigrationError::InvalidPersistedState(..) => rejected = true
        err => {
          drv2.close()
          fail(
            fail_ctx(
              "v2-preserve-state",
              "expected InvalidPersistedState for illegal RSM state, got: " +
              err.message(),
            ),
          )
        }
      }
      if !rejected {
        drv2.close()
        fail(
          fail_ctx(
            "v2-preserve-state", "TakeoverPreserveExisting silently accepted illegal RSM state",
          ),
        )
      }
      drv2.close()

      let drv3 = open_driver()
      let c3 = make_ctrl(s1, drv3, None)
      let att = engine.setup(c3, options=SetupMigrationOptions::attach())
      if att.mode != Some(SetupManifestMode::Exact) {
        drv3.close()
        fail(
          fail_ctx(
            "v2-preserve-state-rollback", "v1 attach not Exact after rollback",
          ),
        )
      }
      let after_snap = mig_fuzz_take_snapshot(
        c3,
        ["V2TkStHost", "V2TkStEv"],
        [],
        Map([]),
      )
      {
        errdefer @async.protect_from_cancel(async fn() { drv3.close() })
        mig_fuzz_assert_snapshot_equal(
          before_snap,
          after_snap,
          Map([]),
          Map([]),
          fail_ctx(
            "v2-preserve-state-rollback", "v1 data drifted after preserve-state rollback",
          ),
        )
      }
      drv3.close()
    }
    DestrMutation::InvalidPreserveTakeoverCheck => {
      let s1 = @core.Schema::compile([
        @core.SchemaModule::new("v2_tk_chk_v1", entities=[
          @core.Entity::new("V2TkChkHost", properties=[
            @core.Property::string("code", nullable=false),
            @core.Property::int("total", nullable=false),
          ]),
          @core.Entity::new("V2TkChkItem", properties=[
            @core.Property::string("host_code", nullable=false),
          ]),
        ]),
      ])
      let s2 = @core.Schema::compile([
        @core.SchemaModule::new(
          "v2_tk_chk_v2",
          entities=[
            @core.Entity::new(
              "V2TkChkHost",
              properties=[
                @core.Property::string("code", nullable=false),
                @core.Property::int("total", nullable=false),
              ],
              check_constraints=[
                @core.CheckConstraint::new(
                  "chk_total_nonneg",
                  @core.ScalarExpr::gte(
                    @core.ScalarExpr::col("total"),
                    @core.ScalarExpr::int(0L),
                  ),
                ),
              ],
            ),
            @core.Entity::new("V2TkChkItem", properties=[
              @core.Property::string("host_code", nullable=false),
            ]),
          ],
          computation_bindings=[
            @core.ComputationBinding::new(
              target=@core.BindingTarget::Property(
                record="V2TkChkHost",
                property="total",
              ),
              spec=@core.ComputationSpec::Count(
                @core.CountSpec::new(record_name="V2TkChkItem"),
              ),
              join_key=Some(
                @core.JoinKeySpec::equi_join([
                  @core.KeyEquiJoinPair::new(
                    host_property="code",
                    source_property="host_code",
                  ),
                ]),
              ),
            ),
          ],
        ),
      ])
      let drv1 = open_driver()
      let c1 = make_ctrl(s1, drv1, None)
      let _ = engine.setup(c1, options=SetupMigrationOptions::install())
      let n = 4 + rng.next_int(4)
      for i = 0; i < n; i = i + 1 {
        let tot : Int64 = if i == n - 1 { -5L } else { (i + 1).to_int64() }
        let _ = c1
          .test_writer(@test_support.TestCap::mint())
          .create_fact(
            "V2TkChkHost",
            Map([
              ("code", @driver.SqlValue::Text("c_" + i.to_string())),
              ("total", @driver.SqlValue::Int(tot)),
            ]),
          )
      }
      let before_snap = mig_fuzz_take_snapshot(
        c1,
        ["V2TkChkHost", "V2TkChkItem"],
        [],
        Map([]),
      )
      drv1.close()

      let drv2 = open_driver()
      let c2 = make_ctrl(s2, drv2, None)
      let diff = engine.generate_migration_diff(c2)
      let approved = approve_migration_diff(
        diff,
        mig_fuzz_build_decisions(
          diff,
          takeover_strategy_overrides=Map([
            (
              "V2TkChkHost.total",
              TakeoverStrategy::TakeoverPreserveExisting.as_str(),
            ),
          ]),
        ),
      )
      let mut rejected = false
      try {
        let _ = engine.migrate(
          c2,
          options=MigrationOptions::new(approved_diff=Some(approved)),
        )
      } catch {
        MigrationError::InvalidApprovedDiff(..)
        | MigrationError::Driver(_)
        | MigrationError::Storage(_) => rejected = true
        err => {
          drv2.close()
          fail(
            fail_ctx(
              "v2-preserve-check",
              "unexpected error for CheckConstraint violation in preserve takeover: " +
              err.message(),
            ),
          )
        }
      }
      if !rejected {
        drv2.close()
        fail(
          fail_ctx(
            "v2-preserve-check", "TakeoverPreserveExisting silently bypassed CheckConstraint violation",
          ),
        )
      }
      drv2.close()

      let drv3 = open_driver()
      let c3 = make_ctrl(s1, drv3, None)
      let att = engine.setup(c3, options=SetupMigrationOptions::attach())
      if att.mode != Some(SetupManifestMode::Exact) {
        drv3.close()
        fail(
          fail_ctx(
            "v2-preserve-check-rollback", "v1 attach not Exact after rollback",
          ),
        )
      }
      let after_snap = mig_fuzz_take_snapshot(
        c3,
        ["V2TkChkHost", "V2TkChkItem"],
        [],
        Map([]),
      )
      {
        errdefer @async.protect_from_cancel(async fn() { drv3.close() })
        mig_fuzz_assert_snapshot_equal(
          before_snap,
          after_snap,
          Map([]),
          Map([]),
          fail_ctx(
            "v2-preserve-check-rollback", "v1 data drifted after preserve-check rollback",
          ),
        )
      }
      drv3.close()
    }
    DestrMutation::N1IncompatibleRejected => {
      let incomp_kind = rng.next_int(3)
      let s1 = @core.Schema::compile([
        @core.SchemaModule::new(
          "v2_n1_v1",
          entities=[
            @core.Entity::new("V2N1Item", properties=[
              @core.Property::string("code", nullable=false),
              @core.Property::int("score", nullable=false),
            ]),
          ],
          dictionaries=[
            @core.RealDictionary::new("v2_n1_cnt", @core.ScalarType::Int),
          ],
          computation_bindings=[
            @core.ComputationBinding::new(
              target=@core.BindingTarget::Global("v2_n1_cnt"),
              spec=@core.ComputationSpec::Count(
                @core.CountSpec::new(record_name="V2N1Item"),
              ),
              version=Some("v1"),
            ),
          ],
        ),
      ])
      // v2: N-1 COMPATIBLE evolution (add nullable col + non-unique index + OutboxSpec)
      let s2_compat = @core.Schema::compile([
        @core.SchemaModule::new(
          "v2_n1_v2",
          entities=[
            @core.Entity::new(
              "V2N1Item",
              properties=[
                @core.Property::string("code", nullable=false),
                @core.Property::int("score", nullable=false),
                @core.Property::string("extra_note", nullable=true),
              ],
              indexes=[@core.IndexSpec::new("idx_n1_code", ["code"])],
            ),
          ],
          dictionaries=[
            @core.RealDictionary::new("v2_n1_cnt", @core.ScalarType::Int),
          ],
          computation_bindings=[
            @core.ComputationBinding::new(
              target=@core.BindingTarget::Global("v2_n1_cnt"),
              spec=@core.ComputationSpec::Count(
                @core.CountSpec::new(record_name="V2N1Item"),
              ),
              version=Some("v1"),
            ),
          ],
          outboxes=[
            @core.OutboxSpec::new(
              name="n1_item_outbox",
              topic="n1.item",
              source_record="V2N1Item",
            ),
          ],
        ),
      ])
      // v3: N-1 INCOMPATIBLE evolution (0: new UniqueConstraint, 1: new CheckConstraint, 2: computation semantic version change)
      let s3_incompat = match incomp_kind {
        0 =>
          @core.Schema::compile([
            @core.SchemaModule::new(
              "v2_n1_v3",
              entities=[
                @core.Entity::new(
                  "V2N1Item",
                  properties=[
                    @core.Property::string("code", nullable=false),
                    @core.Property::int("score", nullable=false),
                    @core.Property::string("extra_note", nullable=true),
                  ],
                  constraints=[
                    @core.UniqueConstraint::new("uq_n1_code", ["code"]),
                  ],
                  indexes=[@core.IndexSpec::new("idx_n1_code", ["code"])],
                ),
              ],
              dictionaries=[
                @core.RealDictionary::new("v2_n1_cnt", @core.ScalarType::Int),
              ],
              computation_bindings=[
                @core.ComputationBinding::new(
                  target=@core.BindingTarget::Global("v2_n1_cnt"),
                  spec=@core.ComputationSpec::Count(
                    @core.CountSpec::new(record_name="V2N1Item"),
                  ),
                  version=Some("v1"),
                ),
              ],
              outboxes=[
                @core.OutboxSpec::new(
                  name="n1_item_outbox",
                  topic="n1.item",
                  source_record="V2N1Item",
                ),
              ],
            ),
          ])
        1 =>
          @core.Schema::compile([
            @core.SchemaModule::new(
              "v2_n1_v3",
              entities=[
                @core.Entity::new(
                  "V2N1Item",
                  properties=[
                    @core.Property::string("code", nullable=false),
                    @core.Property::int("score", nullable=false),
                    @core.Property::string("extra_note", nullable=true),
                  ],
                  check_constraints=[
                    @core.CheckConstraint::new(
                      "chk_n1_score_pos",
                      @core.ScalarExpr::gte(
                        @core.ScalarExpr::col("score"),
                        @core.ScalarExpr::int(0L),
                      ),
                    ),
                  ],
                  indexes=[@core.IndexSpec::new("idx_n1_code", ["code"])],
                ),
              ],
              dictionaries=[
                @core.RealDictionary::new("v2_n1_cnt", @core.ScalarType::Int),
              ],
              computation_bindings=[
                @core.ComputationBinding::new(
                  target=@core.BindingTarget::Global("v2_n1_cnt"),
                  spec=@core.ComputationSpec::Count(
                    @core.CountSpec::new(record_name="V2N1Item"),
                  ),
                  version=Some("v1"),
                ),
              ],
              outboxes=[
                @core.OutboxSpec::new(
                  name="n1_item_outbox",
                  topic="n1.item",
                  source_record="V2N1Item",
                ),
              ],
            ),
          ])
        _ =>
          @core.Schema::compile([
            @core.SchemaModule::new(
              "v2_n1_v3",
              entities=[
                @core.Entity::new(
                  "V2N1Item",
                  properties=[
                    @core.Property::string("code", nullable=false),
                    @core.Property::int("score", nullable=false),
                    @core.Property::string("extra_note", nullable=true),
                  ],
                  indexes=[@core.IndexSpec::new("idx_n1_code", ["code"])],
                ),
              ],
              dictionaries=[
                @core.RealDictionary::new("v2_n1_cnt", @core.ScalarType::Int),
              ],
              computation_bindings=[
                @core.ComputationBinding::new(
                  target=@core.BindingTarget::Global("v2_n1_cnt"),
                  spec=@core.ComputationSpec::Count(
                    @core.CountSpec::new(
                      record_name="V2N1Item",
                      match_exp=Some(
                        @core.BoolExp::atom(
                          "score",
                          @core.MatchOp::gt(Json::number(10.0)),
                        ),
                      ),
                    ),
                  ),
                  version=Some("v2"),
                ),
              ],
              outboxes=[
                @core.OutboxSpec::new(
                  name="n1_item_outbox",
                  topic="n1.item",
                  source_record="V2N1Item",
                ),
              ],
            ),
          ])
      }

      // Install v1 + seed rows
      let drv1 = open_driver()
      let c1 = make_ctrl(s1, drv1, None)
      let _ = engine.setup(c1, options=SetupMigrationOptions::install())
      for i = 0; i < 4; i = i + 1 {
        let _ = c1
          .test_writer(@test_support.TestCap::mint())
          .create_fact(
            "V2N1Item",
            Map([
              ("code", @driver.SqlValue::Text("u_" + i.to_string())),
              ("score", @driver.SqlValue::Int((20 + i * 5).to_int64())),
            ]),
          )
      }
      drv1.close()

      // Migrate v1 -> v2 (MUST be N-1 compatible and allow old v1 replica DeclaredCompatible attach!)
      let drv2 = open_driver()
      let c2 = make_ctrl(s2_compat, drv2, None)
      let diff2 = engine.generate_migration_diff(c2)
      if !diff2.compatibility.compatible {
        drv2.close()
        fail(
          fail_ctx(
            "v2-n1-compat-allow",
            "expected nullable col + non-unique index + OutboxSpec to be N-1 compatible, reasons=" +
            @debug.to_string(diff2.compatibility.reasons),
          ),
        )
      }
      let appr2 = approve_migration_diff(diff2, mig_fuzz_build_decisions(diff2))
      let _ = engine.migrate(
        c2,
        options=MigrationOptions::new(approved_diff=Some(appr2)),
      )
      // Old v1 replica attaches cleanly as DeclaredCompatible!
      let c1_old = make_ctrl(s1, drv2, None)
      let att_old = engine.setup(
        c1_old,
        options=SetupMigrationOptions::attach(),
      )
      if att_old.mode != Some(SetupManifestMode::DeclaredCompatible) {
        drv2.close()
        fail(
          fail_ctx(
            "v2-n1-compat-attach", "old v1 replica failed DeclaredCompatible attach after compatible v2 migrate",
          ),
        )
      }
      drv2.close()

      // Migrate v2 -> v3 (MUST be N-1 INCOMPATIBLE and reject old v2 replica attach!)
      let drv3 = open_driver()
      let c3 = make_ctrl(s3_incompat, drv3, None)
      let diff3 = engine.generate_migration_diff(c3)
      if diff3.compatibility.compatible {
        drv3.close()
        fail(
          fail_ctx(
            "v2-n1-incompat-detect",
            "expected N-1 incompatible evolution (kind=" +
            incomp_kind.to_string() +
            ") to have compatible=false",
          ),
        )
      }
      let appr3 = approve_migration_diff(diff3, mig_fuzz_build_decisions(diff3))
      let _ = engine.migrate(
        c3,
        options=MigrationOptions::new(approved_diff=Some(appr3)),
      )
      let c2_old = make_ctrl(s2_compat, drv3, None)
      let mut old_rejected = false
      try {
        let _ = engine.setup(c2_old, options=SetupMigrationOptions::attach())
      } catch {
        MigrationError::ManifestMismatch(..)
        | MigrationError::SchemaSuperset(..) => old_rejected = true
        err => {
          drv3.close()
          fail(
            fail_ctx(
              "v2-n1-incompat-attach",
              "expected ManifestMismatch/SchemaSuperset for stale N-1 replica, got: " +
              err.message(),
            ),
          )
        }
      }
      if !old_rejected {
        drv3.close()
        fail(
          fail_ctx(
            "v2-n1-incompat-attach", "stale N-1 replica attached silently across incompatible v3 migration",
          ),
        )
      }
      drv3.close()
    }
    DestrMutation::BatchedAtomicGuardIsDeleted => {
      let cbs = @computations.ComputationCallbacks::new()
      cbs.register_transform_property("v2_guard_low_score", fn(_ctx, rec_opt) {
        match rec_opt {
          Some(r) =>
            Some(
              @driver.SqlValue::Bool(
                mig_fuzz_sql_int(r.get("score")).unwrap_or(100L) < 20L,
              ),
            )
          None => Some(@driver.SqlValue::Bool(false))
        }
      })
      let s1 = @core.Schema::compile([
        @core.SchemaModule::new("v2_guard_del_v1", entities=[
          @core.Entity::new("V2GuardDoc", properties=[
            @core.Property::string("label", nullable=false),
            @core.Property::int("score", nullable=false),
          ]),
        ]),
      ])
      let s2 = @core.Schema::compile([
        @core.SchemaModule::new("v2_guard_del_v2", entities=[
          @core.Entity::new("V2GuardDoc", properties=[
            @core.Property::string("label", nullable=false),
            @core.Property::int("score", nullable=false),
            @core.Property::string(
              "tag",
              default_value=Some(
                @core.DefaultValueSpec::literal(Json::string("migrated")),
              ),
            ),
            @core.Property::boolean(
              @core.hard_deletion_property_name,
              nullable=true,
              computation=Some(
                @core.ComputationSpec::Transform({
                  track: @core.TransformTrack::DataTrack(
                    record_name="V2GuardDoc",
                    attribute_query=["score"],
                  ),
                  callback_name: "v2_guard_low_score",
                  async_config: None,
                }),
              ),
            ),
          ]),
        ]),
      ])
      let drv1 = open_driver()
      let c1 = make_ctrl(s1, drv1, Some(cbs))
      let _ = engine.setup(c1, options=SetupMigrationOptions::install())
      let n = 14 + rng.next_int(5)
      for i = 0; i < n; i = i + 1 {
        let sc : Int64 = if i < 4 {
          5L + i.to_int64()
        } else {
          50L + i.to_int64()
        }
        let _ = c1
          .test_writer(@test_support.TestCap::mint())
          .create_fact(
            "V2GuardDoc",
            Map([
              ("label", @driver.SqlValue::Text("doc_" + i.to_string())),
              ("score", @driver.SqlValue::Int(sc)),
            ]),
          )
      }
      drv1.close()

      // Generate & approve diff on pre-TOCTOU rows
      let drv2 = open_driver()
      let c2 = make_ctrl(s2, drv2, Some(cbs))
      let diff = engine.generate_migration_diff(c2)
      let approved = approve_migration_diff(
        diff,
        mig_fuzz_build_decisions(diff),
      )
      // Inject TOCTOU extra low-score row after approval
      let c1_toctou = make_ctrl(s1, drv2, Some(cbs))
      let _ = c1_toctou
        .test_writer(@test_support.TestCap::mint())
        .create_fact(
          "V2GuardDoc",
          Map([
            ("label", @driver.SqlValue::Text("toctou_doc")),
            ("score", @driver.SqlValue::Int(1L)),
          ]),
        )
      let before_snap = mig_fuzz_take_snapshot(
        c1_toctou,
        ["V2GuardDoc"],
        [],
        Map([(@core.hard_deletion_property_name, true), ("tag", true)]),
      )
      let mut rejected = false
      try {
        let _ = engine.migrate(
          c2,
          options=MigrationOptions::new(
            approved_diff=Some(approved),
            batch_size=Some(5),
          ),
        )
      } catch {
        MigrationError::DestructiveComputedOutput(..) => rejected = true
        err => {
          drv2.close()
          fail(
            fail_ctx(
              "v2-guard-isdeleted",
              "expected DestructiveComputedOutput on TOCTOU with batch_size=5, got: " +
              err.message(),
            ),
          )
        }
      }
      if !rejected {
        drv2.close()
        fail(
          fail_ctx(
            "v2-guard-isdeleted", "TOCTOU _isDeleted_ with batch_size=5 did not reject",
          ),
        )
      }
      // Verify checkpoint_json is None (never entered batched short-tx mode!)
      let run_after = load_latest_migration_run(drv2)
      let cp_opt = if bad_truth ==
        DestrFuzzBadTruth::TakeoverOrAtomicGuardViolation {
        Some("{\"stage\":\"leaked-batch-checkpoint\"}")
      } else {
        match run_after {
          Some(r) => r.checkpoint_json
          None => None
        }
      }
      if cp_opt is Some(cp_raw) {
        drv2.close()
        fail(
          fail_ctx(
            "v2-guard-isdeleted-cp",
            "expected checkpoint_json == None on guarded atomic rollback, got: " +
            cp_raw,
          ),
        )
      }
      drv2.close()

      // Verify zero rows deleted and zero partial writes leaked
      let drv3 = open_driver()
      let c3 = make_ctrl(s1, drv3, Some(cbs))
      let after_snap = mig_fuzz_take_snapshot(
        c3,
        ["V2GuardDoc"],
        [],
        Map([(@core.hard_deletion_property_name, true), ("tag", true)]),
      )
      {
        errdefer @async.protect_from_cancel(async fn() { drv3.close() })
        mig_fuzz_assert_snapshot_equal(
          before_snap,
          after_snap,
          Map([]),
          Map([]),
          fail_ctx(
            "v2-guard-isdeleted-rollback", "partial deletions leaked on guarded batch_size=5 rollback",
          ),
        )
      }
      drv3.close()
    }
    DestrMutation::BatchedAtomicGuardConstraintTighten => {
      let mode = seed % 3
      let use_check = mode == 1
      let use_unique_idx = mode == 2
      let s1 = @core.Schema::compile([
        @core.SchemaModule::new("v2_guard_cst_v1", entities=[
          @core.Entity::new("V2GuardUser", properties=[
            @core.Property::string("code", nullable=false),
            @core.Property::int("score", nullable=false),
          ]),
        ]),
      ])
      let uqs : Array[@core.UniqueConstraint] = if mode == 0 {
        // Every row gets the same: known only when they have been written.
        [@core.UniqueConstraint::new("uq_guard_extra", ["extra"])]
      } else {
        []
      }
      let chks : Array[@core.CheckConstraint] = if use_check {
        [
          @core.CheckConstraint::new(
            "chk_guard_score_pos",
            @core.ScalarExpr::gt(
              @core.ScalarExpr::col("score"),
              @core.ScalarExpr::int(0L),
            ),
          ),
        ]
      } else {
        []
      }
      let idxs : Array[@core.IndexSpec] = if use_unique_idx {
        [@core.IndexSpec::new("idx_guard_code_uniq", ["code"], unique=true)]
      } else {
        []
      }
      let s2 = @core.Schema::compile([
        @core.SchemaModule::new("v2_guard_cst_v2", entities=[
          @core.Entity::new(
            "V2GuardUser",
            properties=[
              @core.Property::string("code", nullable=false),
              @core.Property::int("score", nullable=false),
              @core.Property::string(
                "extra",
                default_value=Some(
                  @core.DefaultValueSpec::literal(Json::string("backfilled")),
                ),
              ),
            ],
            constraints=uqs,
            check_constraints=chks,
            indexes=idxs,
          ),
        ]),
      ])
      let drv1 = open_driver()
      let c1 = make_ctrl(s1, drv1, None)
      let _ = engine.setup(c1, options=SetupMigrationOptions::install())
      let n = 14 + rng.next_int(5)
      for i = 0; i < n; i = i + 1 {
        let code = if !use_check && i == n - 1 {
          "u_0"
        } else {
          "u_" + i.to_string()
        }
        let sc : Int64 = if use_check && i == n - 1 {
          -10L
        } else {
          (10 + i).to_int64()
        }
        let _ = c1
          .test_writer(@test_support.TestCap::mint())
          .create_fact(
            "V2GuardUser",
            Map([
              ("code", @driver.SqlValue::Text(code)),
              ("score", @driver.SqlValue::Int(sc)),
            ]),
          )
      }
      let before_snap = mig_fuzz_take_snapshot(
        c1,
        ["V2GuardUser"],
        [],
        Map([("extra", true)]),
      )
      drv1.close()

      let drv2 = open_driver()
      let c2 = make_ctrl(s2, drv2, None)
      let mut rejected = false
      try {
        let diff = engine.generate_migration_diff(c2)
        let approved = approve_migration_diff(
          diff,
          mig_fuzz_build_decisions(diff),
        )
        let _ = engine.migrate(
          c2,
          options=MigrationOptions::new(
            approved_diff=Some(approved),
            batch_size=Some(5),
          ),
        )
      } catch {
        MigrationError::Driver(_)
        | MigrationError::Storage(_)
        | MigrationError::RowsAgainstSchema(..)
        | MigrationError::InvalidApprovedDiff(..) => rejected = true
        err => {
          drv2.close()
          fail(
            fail_ctx(
              "v2-guard-constraint",
              "unexpected error on guarded constraint tighten with batch_size=5: " +
              err.message(),
            ),
          )
        }
      }
      if !rejected {
        drv2.close()
        fail(
          fail_ctx(
            "v2-guard-constraint", "constraint tighten violation with batch_size=5 did not reject",
          ),
        )
      }
      let run_after = load_latest_migration_run(drv2)
      match run_after {
        Some(r) =>
          if r.checkpoint_json is Some(cp_raw) {
            drv2.close()
            fail(
              fail_ctx(
                "v2-guard-constraint-cp",
                "expected checkpoint_json == None on guarded constraint rollback, got: " +
                cp_raw,
              ),
            )
          }
        None => ()
      }
      // Verify zero backfilled values leaked onto existing rows!
      let q_tbl = drv2.dialect().quote_identifier("V2GuardUser")
      // SQLite takes the name of a column that is not there for a text.
      let has_extra = introspect_database_catalog(drv2).tables
      .get("V2GuardUser")
      .unwrap().columns.contains("extra")
      let check_extra = if has_extra {
        drv2.query(
          "SELECT COUNT(*) FROM " + q_tbl + " WHERE \"extra\" IS NOT NULL",
          [],
        )
      } else {
        []
      }
      if check_extra.length() > 0 {
        let leaked = match check_extra[0].get_at(0) {
          Some(v) => sql_value_to_int64(v)
          None => 0L
        }
        if leaked > 0L {
          drv2.close()
          fail(
            fail_ctx(
              "v2-guard-constraint-leak",
              "batched backfill leaked " +
              leaked.to_string() +
              " non-null rows after guarded constraint rollback",
            ),
          )
        }
      }
      drv2.close()

      let drv3 = open_driver()
      let c3 = make_ctrl(s1, drv3, None)
      let after_snap = mig_fuzz_take_snapshot(
        c3,
        ["V2GuardUser"],
        [],
        Map([("extra", true)]),
      )
      {
        errdefer @async.protect_from_cancel(async fn() { drv3.close() })
        mig_fuzz_assert_snapshot_equal(
          before_snap,
          after_snap,
          Map([]),
          Map([]),
          fail_ctx(
            "v2-guard-constraint-rollback", "v1 snapshot drifted after guarded constraint rollback",
          ),
        )
      }
      drv3.close()
    }
    _ => fail(fail_ctx("v2-destr-dispatch", "unexpected non-v2 mutation"))
  }
}

///|
async test "migration_destructive_fuzz (mulberry32, AXIOM_MIGRATION_FUZZ_SEEDS, all 20 v1+v2 destructive/lossy/preserve-takeover/N-1/atomic-guard variants, approval necessity invariant, kill-resume & naive oracle) on SQLite and real PostgreSQL" {
  let seed_count = mig_fuzz_seed_count()
  let sqlite_path = "/tmp/axiom_q07_f2_" + @driver.test_pg_wt_hash() + ".db"

  // 1. SQLite
  for seed = 1; seed <= seed_count; seed = seed + 1 {
    run_destructive_fuzz_seed("sqlite", Some(sqlite_path), None, seed)
  }
  mig_fuzz_reset_sqlite_file(sqlite_path)

  // 2. Real isolated PostgreSQL (127.0.0.1:55439, single DB reset via DROP SCHEMA public CASCADE)
  @driver.with_isolated_pg_db("q07_f2", async fn(pg_driver) {
    let url = pg_driver.url()
    for seed = 1; seed <= seed_count; seed = seed + 1 {
      run_destructive_fuzz_seed("postgres", None, Some(url), seed)
    }
  })
}
