///|
/// Axiom v2 Modular Migration Contracts across SQLite and PostgreSQL.
/// Exercises the full `src/core` structural population:
/// - All 18 `ComputationSpec` variants & all 5 `BindingTarget` variants via `resolved_bindings()`;
/// - `PolicyBinding`, `CheckConstraint`, explicit/Pass 5 inferred/`KeyedProjection` `ManagedIndexSpec`,
///   `Decimal(p,s)`, `OutboxSpec`, `ScheduledTriggerSpec`, `ExternalProcessSpec`;
/// - Module-move AST signature invariance & explicit semantic `version` sensitivity;
/// - PostgreSQL 18.4 `NUMERIC(p,s)` precision introspection, `GIN`/`HNSW`/Partial index & `_Outbox_`/`_ScheduledTrigger_` DDL reuse;
/// - N-1 rolling update compatibility allow/block contracts;
/// - `MigrationDependencyGraph` v2 channels (`KeyEquiJoin`, `Lookup`, `KeyedProjection`, `Min`/`Max`/`LatestBy`,
///   `RecordStateMachine`, `Properties`) & internal cache cleanup (`__axiom_ext__`, `__axiom_kp_key__`, `__axiom_kp_src__`).

///|
fn v2_c01_decimal(raw : String) -> @core.DecimalValue {
  @core.DecimalValue::from_string(raw) catch {
    _ => abort("invalid decimal literal in test: " + raw)
  }
}

///|
fn v2_c01_default_decisions(diff : MigrationDiff) -> Array[MigrationDecision] {
  let out : Array[MigrationDecision] = []
  for req in diff.required_decisions {
    match req {
      MigrationDecisionRequirement::Computation(
        id~,
        data_context~,
        recommended_decision~,
        ..
      ) =>
        out.push(
          MigrationDecision::Computation(
            id~,
            data_context~,
            decision=recommended_decision,
            reason="approved in v2 contract test",
          ),
        )
      MigrationDecisionRequirement::ConstraintRemoval(
        table_name~,
        physical_name~,
        constraint_kind~,
        previous_definition~,
        record_name~,
        constraint_name~,
        ..
      ) =>
        out.push(
          MigrationDecision::ConstraintRemoval(
            table_name~,
            physical_name~,
            constraint_kind~,
            previous_definition~,
            record_name~,
            constraint_name~,
            reason="approved constraint removal in v2 contract test",
          ),
        )
      _ => ()
    }
  }
  out
}

///|
fn build_c01_all_18_specs_schema(
  mutate_kind~ : String = "none",
) -> @core.Schema raise @core.SchemaError {
  let acct = @core.Entity::new("Account", properties=[
    @core.Property::string("code", nullable=false),
    @core.Property::decimal("credit_limit", precision=18, scale=6),
    @core.Property::int("order_count", nullable=true),
    @core.Property::decimal("order_sum", precision=18, scale=6, nullable=true),
    @core.Property::float("weighted_total", nullable=true),
    @core.Property::float("avg_amount", nullable=true),
    @core.Property::boolean("all_paid", nullable=true),
    @core.Property::boolean("any_urgent", nullable=true),
    @core.Property::decimal("min_amount", precision=18, scale=6, nullable=true),
    @core.Property::decimal("max_amount", precision=18, scale=6, nullable=true),
    @core.Property::decimal(
      "latest_amount",
      precision=18,
      scale=6,
      nullable=true,
    ),
    @core.Property::string("tier_state", nullable=true),
    @core.Property::int("rt_score", nullable=true),
    @core.Property::int("seq_no", nullable=true),
    @core.Property::string("custom_tag", nullable=true),
    @core.Property::string("primary_doc_id", nullable=true),
    @core.Property::string("doc_title_proj", nullable=true),
    @core.Property::int("doc_size_proj", nullable=true),
    @core.Property::string("job_state", nullable=true),
    @core.Property::int("job_version", nullable=true),
    @core.Property::int("job_fence", nullable=true),
  ])
  let doc_version = @core.Entity::new("DocVersion", properties=[
    @core.Property::string("title", nullable=false),
    @core.Property::int("size_bytes", nullable=false),
    @core.Property::string("checksum", nullable=true),
  ])
  let order = @core.Entity::new("Order", properties=[
    @core.Property::string("account_code", nullable=false),
    @core.Property::decimal(
      "amount",
      precision=18,
      scale=if mutate_kind == "decimal_scale" { 4 } else { 6 },
      nullable=false,
    ),
    @core.Property::int("weight", nullable=false),
    @core.Property::boolean("paid", nullable=false),
    @core.Property::boolean("urgent", nullable=false),
    @core.Property::int("created_at", nullable=false),
    @core.Property::int("tie_seq", nullable=false),
  ])
  let order_event = @core.Entity::new("OrderEvent", properties=[
    @core.Property::string("account_id", nullable=false),
    @core.Property::string("kind", nullable=false),
  ])
  let order_mirror = @core.Entity::new("OrderMirror", properties=[
    @core.Property::string("ref_code", nullable=false),
  ])
  let account_summary = @core.Entity::new("AccountSummary", properties=[
    @core.Property::string("account_code", nullable=false),
    @core.Property::decimal("total_amt", precision=18, scale=6, nullable=true),
  ])
  let acct_orders_rel = @core.Relation::new(
    name=Some("AccountOrders"),
    source="Account",
    source_property="orders",
    target="Order",
    target_property="account",
    cardinality=@core.Cardinality::OneToMany,
  )
  let derived_rel = @core.Relation::new(
    name=Some("AccountMirrors"),
    source="Account",
    source_property="mirrors",
    target="OrderMirror",
    target_property="owner",
    cardinality=@core.Cardinality::ManyToMany,
  )
  let global_total = @core.RealDictionary::new(
    "globalOrderCount",
    @core.ScalarType::Int,
  )
  let global_meta = @core.RealDictionary::new(
    "globalMeta",
    @core.ScalarType::String,
  )

  let join_key = @core.JoinKeySpec::equi_join([
    @core.KeyEquiJoinPair::new(
      host_property="code",
      source_property=if mutate_kind == "join_key" {
        "alt_account_code"
      } else {
        "account_code"
      },
    ),
  ])
  let order_with_alt = if mutate_kind == "join_key" {
    @core.Entity::new(
      "Order",
      properties=[
        ..order.properties,
        @core.Property::string("alt_account_code", nullable=true),
      ],
    )
  } else {
    order
  }

  let vocab_mod = @core.SchemaModule::new(
    "c01_vocab",
    entities=[
      acct, doc_version, order_with_alt, order_event, order_mirror, account_summary,
    ],
    relations=[acct_orders_rel, derived_rel],
    dictionaries=[global_total, global_meta],
  )

  let lookup_projs = if mutate_kind == "lookup_proj" {
    [
      @core.LookupProjectionField::new(
        host_property="doc_title_proj",
        target_property="checksum",
      ),
      @core.LookupProjectionField::new(
        host_property="doc_size_proj",
        target_property="size_bytes",
      ),
    ]
  } else {
    [
      @core.LookupProjectionField::new(
        host_property="doc_title_proj",
        target_property="title",
      ),
      @core.LookupProjectionField::new(
        host_property="doc_size_proj",
        target_property="size_bytes",
      ),
    ]
  }

  let kp_sources = if mutate_kind == "kp_sources" {
    [
      @core.KeyedProjectionSourceSpec::new(
        alias_name="orders",
        record_name="Order",
        attribute_query=["account_code", "amount", "paid"],
      ),
    ]
  } else {
    [
      @core.KeyedProjectionSourceSpec::new(
        alias_name="orders",
        record_name="Order",
        attribute_query=["account_code", "amount"],
      ),
    ]
  }

  let rsm_spec = @core.RecordStateMachineSpec::new(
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
        trigger_record="OrderEvent",
        target_id_path="account_id",
        patch_fields=[
          @core.FieldPatchSpec::new(
            property="job_version",
            expr=@core.FieldPatchExpr::IncrementInt(
              field="job_version",
              delta=if mutate_kind == "rsm_patch" { 2L } else { 1L },
            ),
          ),
        ],
      ),
    ],
    version_property=Some("job_version"),
    fence_property=if mutate_kind == "rsm_fence" {
      None
    } else {
      Some("job_fence")
    },
  )

  let rules_mod = @core.SchemaModule::new("c01_rules", computation_bindings=[
    // 1. Global target + Count
    @core.ComputationBinding::new(
      target=@core.BindingTarget::Global("globalOrderCount"),
      spec=@core.ComputationSpec::Count(
        @core.CountSpec::new(record_name="Order"),
      ),
    ),
    // 2. Global target + RealDictionary
    @core.ComputationBinding::new(
      target=@core.BindingTarget::Global("globalMeta"),
      spec=@core.ComputationSpec::RealDictionary(
        @core.DictionaryComputationSpec::new(
          dictionary_name="globalMeta",
          callback_name="compute_global_meta",
          data_deps=[
            @core.DataDepSpec::new(
              "orders",
              @core.DataDepKind::RecordDep(
                record_name="Order",
                attribute_query=["account_code"],
                match_exp=None,
              ),
            ),
          ],
        ),
      ),
    ),
    // 3. Entity target + Transform
    @core.ComputationBinding::new(
      target=@core.BindingTarget::Entity("OrderMirror"),
      spec=@core.ComputationSpec::Transform(
        @core.TransformSpec::new(
          track=@core.TransformTrack::DataTrack(record_name="Order", attribute_query=[
            "account_code",
          ]),
          callback_name="mirror_order",
        ),
      ),
    ),
    // 4. Entity target + KeyedProjection
    @core.ComputationBinding::new(
      target=@core.BindingTarget::Entity("AccountSummary"),
      spec=@core.ComputationSpec::KeyedProjection(
        @core.KeyedProjectionSpec::new(
          sources=kp_sources,
          key_properties=["account_code"],
          callback_name="project_account_summary",
        ),
      ),
      id=Some("kp_account_summary"),
    ),
    // 5. Relation target + Transform
    @core.ComputationBinding::new(
      target=@core.BindingTarget::Relation("AccountMirrors"),
      spec=@core.ComputationSpec::Transform(
        @core.TransformSpec::new(
          track=@core.TransformTrack::DataTrack(record_name="OrderMirror", attribute_query=[
            "ref_code",
          ]),
          callback_name="link_mirror",
        ),
      ),
    ),
    // 6. Property + Count (KeyEquiJoin)
    @core.ComputationBinding::new(
      target=@core.BindingTarget::Property(
        record="Account",
        property="order_count",
      ),
      spec=@core.ComputationSpec::Count(
        @core.CountSpec::new(record_name="Order"),
      ),
      join_key=Some(join_key),
    ),
    // 7. Property + Summation (KeyEquiJoin)
    @core.ComputationBinding::new(
      target=@core.BindingTarget::Property(
        record="Account",
        property="order_sum",
      ),
      spec=@core.ComputationSpec::Summation(
        @core.SummationSpec::new(record_name="Order", value_field="amount"),
      ),
      join_key=Some(join_key),
    ),
    // 8. Property + WeightedSummation
    @core.ComputationBinding::new(
      target=@core.BindingTarget::Property(
        record="Account",
        property="weighted_total",
      ),
      spec=@core.ComputationSpec::WeightedSummation(
        @core.WeightedSummationSpec::new(
          record_name="Order",
          property_name=Some("orders"),
          weight_field="weight",
          value_field="amount",
        ),
      ),
    ),
    // 9. Property + Average
    @core.ComputationBinding::new(
      target=@core.BindingTarget::Property(
        record="Account",
        property="avg_amount",
      ),
      spec=@core.ComputationSpec::Average(
        @core.AverageSpec::new(
          record_name="Order",
          property_name=Some("orders"),
          value_field="amount",
        ),
      ),
    ),
    // 10. Property + Every
    @core.ComputationBinding::new(
      target=@core.BindingTarget::Property(
        record="Account",
        property="all_paid",
      ),
      spec=@core.ComputationSpec::Every(
        @core.EverySpec::new(
          record_name="Order",
          property_name=Some("orders"),
          match_exp=Some(
            @core.BoolExp::atom("paid", @core.MatchOp::eq(Json::boolean(true))),
          ),
          not_empty=true,
        ),
      ),
    ),
    // 11. Property + Any
    @core.ComputationBinding::new(
      target=@core.BindingTarget::Property(
        record="Account",
        property="any_urgent",
      ),
      spec=@core.ComputationSpec::Any(
        @core.AnySpec::new(
          record_name="Order",
          property_name=Some("orders"),
          match_exp=Some(
            @core.BoolExp::atom(
              "urgent",
              @core.MatchOp::eq(Json::boolean(true)),
            ),
          ),
        ),
      ),
    ),
    // 12. Property + Min (KeyEquiJoin)
    @core.ComputationBinding::new(
      target=@core.BindingTarget::Property(
        record="Account",
        property="min_amount",
      ),
      spec=@core.ComputationSpec::Min(
        @core.MinSpec::new(
          record_name="Order",
          value_field="amount",
          join_key=Some(join_key),
        ),
      ),
    ),
    // 13. Property + Max (RelationPath)
    @core.ComputationBinding::new(
      target=@core.BindingTarget::Property(
        record="Account",
        property="max_amount",
      ),
      spec=@core.ComputationSpec::Max(
        @core.MaxSpec::new(
          record_name="Order",
          value_field="amount",
          join_key=Some(@core.JoinKeySpec::relation_path("AccountOrders")),
        ),
      ),
    ),
    // 14. Property + LatestBy (tie_breaker_field)
    @core.ComputationBinding::new(
      target=@core.BindingTarget::Property(
        record="Account",
        property="latest_amount",
      ),
      spec=@core.ComputationSpec::LatestBy(
        @core.LatestBySpec::new(
          record_name="Order",
          order_field="created_at",
          value_field="amount",
          join_key=Some(join_key),
          tie_breaker_field=if mutate_kind == "latest_tie" {
            None
          } else {
            Some("tie_seq")
          },
        ),
      ),
    ),
    // 15. Property + StateMachine
    @core.ComputationBinding::new(
      target=@core.BindingTarget::Property(
        record="Account",
        property="tier_state",
      ),
      spec=@core.ComputationSpec::StateMachine(
        @core.StateMachineSpec::new(
          states=[
            @core.StateNodeSpec::new("standard"),
            @core.StateNodeSpec::new("vip"),
          ],
          initial_state="standard",
          transfers=[
            @core.StateTransferSpec::new(
              current="standard",
              next="vip",
              trigger_record="OrderEvent",
              target_id_path="account_id",
            ),
          ],
        ),
      ),
    ),
    // 16. Property + RealTime
    @core.ComputationBinding::new(
      target=@core.BindingTarget::Property(
        record="Account",
        property="rt_score",
      ),
      spec=@core.ComputationSpec::RealTime(
        @core.RealTimeSpec::new(callback_name="compute_rt_score"),
      ),
    ),
    // 17. Property + ScopedSequence
    @core.ComputationBinding::new(
      target=@core.BindingTarget::Property(record="Account", property="seq_no"),
      spec=@core.ComputationSpec::ScopedSequence(
        @core.ScopedSequenceSpec::new(name="acct_seq", scope=[
          @core.ScopedSequenceScopeItem::ScalarScope(
            name="code",
            scalar_type=@core.ScalarType::String,
            path="code",
          ),
        ]),
      ),
    ),
    // 18. Property + Custom
    @core.ComputationBinding::new(
      target=@core.BindingTarget::Property(
        record="Account",
        property="custom_tag",
      ),
      spec=@core.ComputationSpec::Custom(
        @core.CustomComputationSpec::new(name="custom_acct_tag", data_deps=[
          @core.DataDepSpec::new(
            "code",
            @core.DataDepKind::PropertyDep(property_path="code"),
          ),
        ]),
      ),
    ),
    // 19. Properties multi-column target + Lookup
    @core.ComputationBinding::new(
      target=@core.BindingTarget::Properties(record="Account", properties=[
        "doc_title_proj", "doc_size_proj",
      ]),
      spec=@core.ComputationSpec::Lookup(
        @core.LookupSpec::new(
          pointer_property="primary_doc_id",
          target_entity="DocVersion",
          projections=lookup_projs,
        ),
      ),
      id=Some("lookup_acct_doc"),
    ),
    // 20. Properties multi-column target + RecordStateMachine
    @core.ComputationBinding::new(
      target=@core.BindingTarget::Properties(record="Account", properties=[
        "job_version", "job_state",
      ]),
      spec=@core.ComputationSpec::RecordStateMachine(rsm_spec),
      id=Some("rsm_acct_job"),
    ),
  ])

  // The machine only reads its fence; the attempts of this process advance it.
  let attempts_mod = @core.SchemaModule::new("c01_attempts", external_processes=[
    @core.ExternalProcessSpec::new(
      name="acct_job_attempts",
      host_entity="Account",
      attempt_fence_property="job_fence",
      outbox_topic="acct_job_attempts",
    ),
  ])

  @core.Schema::compile([vocab_mod, rules_mod, attempts_mod])
}

///|
test "Open Schema resolved_bindings() covers all 18 ComputationSpec & 5 BindingTarget variants in manifest" {
  let schema = build_c01_all_18_specs_schema()
  let manifest = build_migration_manifest(schema)

  // 1. Verify ALL 18 ComputationSpec variants and ALL 5 BindingTarget kinds are present
  let comp_types : Map[String, Bool] = Map([])
  let target_kinds : Map[String, Bool] = Map([])
  let comp_by_id : Map[String, ComputationManifest] = Map([])
  for c in manifest.computations {
    comp_types.set(c.computation_type, true)
    target_kinds.set(c.target_kind, true)
    comp_by_id.set(c.id, c)
  }
  assert_eq(comp_types.length(), 18)
  assert_eq(target_kinds.length(), 5)
  assert_true(target_kinds.contains("global"))
  assert_true(target_kinds.contains("entity"))
  assert_true(target_kinds.contains("relation"))
  assert_true(target_kinds.contains("property"))
  assert_true(target_kinds.contains("properties"))

  // 2. Verify canonical ID normalization matches src/runtime/protocol.mbt:680-722
  assert_true(comp_by_id.contains("global:globalOrderCount"))
  assert_true(comp_by_id.contains("entity:OrderMirror"))
  assert_true(comp_by_id.contains("relation:AccountMirrors"))
  assert_true(comp_by_id.contains("Account.order_count"))
  assert_true(comp_by_id.contains("kp_account_summary"))
  assert_true(comp_by_id.contains("lookup_acct_doc"))
  assert_true(comp_by_id.contains("rsm_acct_job"))

  // 3. Verify Properties multi-column target canonical representation
  let lookup_cm = comp_by_id.get("lookup_acct_doc").unwrap()
  assert_eq(lookup_cm.target_kind, "properties")
  assert_eq(lookup_cm.target_record, "Account")
  assert_eq(lookup_cm.target_property, None)
  assert_eq(lookup_cm.target_properties, ["doc_size_proj", "doc_title_proj"])
  assert_eq(
    lookup_cm.data_context,
    "properties:Account:doc_size_proj,doc_title_proj",
  )

  let rsm_cm = comp_by_id.get("rsm_acct_job").unwrap()
  assert_eq(rsm_cm.target_kind, "properties")
  assert_eq(rsm_cm.target_properties, ["job_state", "job_version"])
  assert_true(rsm_cm.is_event_based)
  assert_eq(
    rsm_cm.state_graph,
    Some({
      node_names: ["done", "idle", "running"],
      initial_state_name: "idle",
    }),
  )

  // 4. Verify external bindings propagate to Entity/Relation/Dictionary/Property/StorageAttribute derived flags
  let mut saw_mirror_derived = false
  let mut saw_summary_derived = false
  let mut saw_acct_props_computed = 0
  for e in manifest.entities {
    if e.name == "OrderMirror" {
      saw_mirror_derived = e.is_derived
    }
    if e.name == "AccountSummary" {
      saw_summary_derived = e.is_derived
    }
    if e.name == "Account" {
      for p in e.properties {
        if p.name == "order_count" ||
          p.name == "doc_title_proj" ||
          p.name == "job_state" ||
          p.name == "job_fence" ||
          p.name == "min_amount" {
          assert_true(p.computed)
          saw_acct_props_computed = saw_acct_props_computed + 1
        } else if p.name == "code" {
          assert_false(p.computed)
        }
      }
    }
  }
  assert_true(saw_mirror_derived)
  assert_true(saw_summary_derived)
  assert_eq(saw_acct_props_computed, 5)

  let mut saw_rel_derived = false
  for r in manifest.relations {
    if r.name == "AccountMirrors" {
      saw_rel_derived = r.is_derived
    }
  }
  assert_true(saw_rel_derived)

  let mut saw_dict_computed = false
  for d in manifest.dictionaries {
    if d.name == "globalOrderCount" {
      saw_dict_computed = d.computed
    }
  }
  assert_true(saw_dict_computed)

  let mut saw_storage_attr_computed = false
  for sr in manifest.storage.records {
    if sr.record_name == "Account" {
      for attr in sr.attributes {
        if attr.name == "doc_title_proj" {
          saw_storage_attr_computed = attr.computed
        }
      }
    }
  }
  assert_true(saw_storage_attr_computed)

  // 5. Full JSON round-trip & legacy v1 JSON backward-compatibility
  let rt = migration_manifest_from_json_string(
    manifest.to_canonical_json_string(),
  )
  assert_eq(rt, manifest)

  // Strip newly added v2 optional arrays from serialized JSON to simulate a persisted v1 manifest
  let raw_json = manifest.to_json()
  let stripped_json = match raw_json {
    Object(m) => {
      let copy : Map[String, Json] = Map([])
      m.each(fn(k, v) {
        if k != "policy_bindings" &&
          k != "outboxes" &&
          k != "scheduled_triggers" &&
          k != "external_processes" {
          copy.set(k, v)
        }
      })
      Json::object(copy)
    }
    _ => fail("expected Json object")
  }
  let parsed_legacy = migration_manifest_from_json(stripped_json)
  assert_eq(parsed_legacy.policy_bindings, [])
  assert_eq(parsed_legacy.outboxes, [])
  assert_eq(parsed_legacy.scheduled_triggers, [])
  assert_eq(parsed_legacy.external_processes, [])

  // 6. Negative controls: mutating ANY v2 AST dimension MUST change model_hash
  for
    mut_kind in [
      "decimal_scale", "join_key", "lookup_proj", "kp_sources", "latest_tie", "rsm_patch",
      "rsm_fence",
    ] {
    let m_mut = build_migration_manifest(
      build_c01_all_18_specs_schema(mutate_kind=mut_kind),
    )
    assert_true(m_mut.model_hash != manifest.model_hash)
  }
}

///|
fn build_c01_02_v2_primitives_schema(
  mutate~ : String = "none",
  reverse_order~ : Bool = false,
) -> @core.Schema raise @core.SchemaError {
  let wallet = @core.Entity::new(
    "Wallet",
    properties=[
      @core.Property::string("owner_id", nullable=false),
      @core.Property::decimal("balance", precision=18, scale=6, nullable=false),
      @core.Property::string("status", nullable=false),
      @core.Property::int("expires_at", nullable=true),
      @core.Property::int("attempt_fence", nullable=false),
      @core.Property::json("meta_tags", nullable=true),
      @core.Property::string("embedding", nullable=true),
    ],
    check_constraints=[
      @core.CheckConstraint::new(
        "balance_non_neg",
        @core.ScalarExpr::gte(
          @core.ScalarExpr::col("balance"),
          @core.ScalarExpr::decimal(
            v2_c01_decimal(
              if mutate == "check_expr" {
                "1.000000"
              } else {
                "0.000000"
              },
            ),
          ),
        ),
        violation_code=Some("NEG_BALANCE"),
      ),
    ],
    indexes=[
      @core.IndexSpec::new("by_owner_status", ["owner_id", "status"]),
      @core.IndexSpec::new(
        "active_owner_partial",
        ["owner_id"],
        unique=true,
        where_clause=Some(
          @core.BoolExp::atom(
            "status",
            @core.MatchOp::eq(
              Json::string(
                if mutate == "idx_where" {
                  "pending"
                } else {
                  "active"
                },
              ),
            ),
          ),
        ),
      ),
      @core.IndexSpec::new(
        "meta_tags_gin",
        ["meta_tags"],
        index_method=@core.IndexMethod::Gin,
      ),
      @core.IndexSpec::new(
        "embedding_hnsw",
        ["embedding"],
        index_method=@core.IndexMethod::Hnsw(
          metric=@core.VectorMetric::Cosine,
          m=16,
          ef_construction=64,
        ),
      ),
    ],
  )
  let active_wallet = @core.Entity::filtered(
    "ActiveWallet",
    base_entity="Wallet",
    match_exp=@core.BoolExp::atom(
      "status",
      @core.MatchOp::eq(Json::string("active")),
    ),
  )
  let wallet_summary = @core.Entity::new("WalletSummary", properties=[
    @core.Property::string("owner_id", nullable=false),
    @core.Property::decimal("total_bal", precision=18, scale=6, nullable=true),
  ])
  let tag = @core.Entity::new("Tag", properties=[
    @core.Property::string("label", nullable=false),
  ])
  let wallet_tags = @core.Relation::new(
    name=Some("WalletTags"),
    source="Wallet",
    source_property="tags",
    target="Tag",
    target_property="wallets",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[@core.Property::int("priority", nullable=false)],
    check_constraints=[
      @core.CheckConstraint::new(
        "priority_pos",
        @core.ScalarExpr::gt(
          @core.ScalarExpr::col("priority"),
          @core.ScalarExpr::int(0L),
        ),
      ),
    ],
  )
  let create_wallet = @core.Interaction::new(
    name="CreateWallet",
    action=@core.Action::new("create", kind=@core.ActionKind::Create),
    data=Some(@core.Data::new("Wallet")),
    visibility=@core.InteractionVisibility::Protected,
  )
  let policy = @core.PolicyBinding::new(
    interaction_name="CreateWallet",
    conditions=@core.Conditions::single(
      @core.Condition::new(
        if mutate == "policy" {
          "admin_only_v2"
        } else {
          "tenant_guard"
        },
        predicate=Some(
          @core.BoolExp::atom(
            "status",
            @core.MatchOp::eq(Json::string("active")),
          ),
        ),
      ),
    ),
  )
  let outbox = @core.OutboxSpec::new(
    name="wallet_events",
    topic=if mutate == "outbox_topic" { "wallets.v2" } else { "wallets.v1" },
    source_record="Wallet",
    mutation_types=[@core.MutationEventKind::Create],
    payload_fields=["owner_id", "balance"],
    include_old_record=true,
  )
  let trigger = @core.ScheduledTriggerSpec::new(
    name="wallet_expiry",
    host_entity="Wallet",
    due_at_property=if mutate == "trigger_prop" {
      "attempt_fence"
    } else {
      "expires_at"
    },
    fence_property=Some("attempt_fence"),
    on_due_patches=[
      @core.FieldPatchSpec::new(
        property="status",
        expr=@core.FieldPatchExpr::literal(Json::string("expired")),
      ),
    ],
  )
  let ext_proc = @core.ExternalProcessSpec::new(
    name="kyc_check",
    host_entity="Wallet",
    state_property=Some("status"),
    trigger_state=Some("pending"),
    attempt_fence_property="attempt_fence",
    outbox_topic="kyc.requests",
    input_projection=["owner_id", "balance"],
    timeout_ms=Some(if mutate == "ep_timeout" { 60000L } else { 30000L }),
    on_completed=[
      @core.FieldPatchSpec::new(
        property="status",
        expr=@core.FieldPatchExpr::literal(Json::string("active")),
      ),
    ],
  )
  let kp_binding = @core.ComputationBinding::new(
    target=@core.BindingTarget::Entity("WalletSummary"),
    spec=@core.ComputationSpec::KeyedProjection(
      @core.KeyedProjectionSpec::single_source(
        record_name="Wallet",
        key_properties=["owner_id"],
        callback_name="summarize_wallet",
        attribute_query=["owner_id", "balance"],
      ),
    ),
    id=Some("kp_wallet_summary"),
  )

  let m_vocab = @core.SchemaModule::new(
    "v2_vocab",
    entities=if reverse_order {
      [tag, wallet_summary, active_wallet, wallet]
    } else {
      [wallet, active_wallet, wallet_summary, tag]
    },
    relations=[wallet_tags],
    interactions=[create_wallet],
  )
  let m_ext = @core.SchemaModule::new(
    "v2_ext",
    computation_bindings=[kp_binding],
    policy_bindings=[policy],
    outboxes=[outbox],
    scheduled_triggers=[trigger],
    external_processes=[ext_proc],
  )
  if reverse_order {
    @core.Schema::compile([m_vocab, m_ext])
  } else {
    @core.Schema::compile([m_vocab, m_ext])
  }
}

///|
test "v2 PolicyBinding, CheckConstraint, ManagedIndexSpec, Decimal, Outbox, ScheduledTrigger & ExternalProcess in manifest" {
  let s_base = build_c01_02_v2_primitives_schema()
  let s_rev = build_c01_02_v2_primitives_schema(reverse_order=true)
  let m_base = build_migration_manifest(s_base)
  let m_rev = build_migration_manifest(s_rev)

  // Order invariance & full JSON round-trip
  assert_eq(m_base.model_hash, m_rev.model_hash)
  assert_eq(m_base.to_canonical_json_string(), m_rev.to_canonical_json_string())
  assert_eq(
    migration_manifest_from_json_string(m_base.to_canonical_json_string()),
    m_base,
  )

  // Verify every v2 manifest section is populated
  assert_eq(m_base.policy_bindings.length(), 1)
  assert_eq(m_base.policy_bindings[0].interaction_name, "CreateWallet")
  assert_eq(m_base.outboxes.length(), 1)
  assert_eq(m_base.outboxes[0].name, "wallet_events")
  assert_eq(m_base.outboxes[0].topic, "wallets.v1")
  assert_eq(m_base.scheduled_triggers.length(), 1)
  assert_eq(m_base.scheduled_triggers[0].name, "wallet_expiry")
  assert_eq(m_base.external_processes.length(), 1)
  assert_eq(m_base.external_processes[0].name, "kyc_check")

  // Entity & Relation check_constraints_json populated
  let mut saw_wallet_chk = false
  for e in m_base.entities {
    if e.name == "Wallet" {
      saw_wallet_chk = e.check_constraints_json.length() == 1
    }
  }
  assert_true(saw_wallet_chk)
  let mut saw_rel_chk = false
  for r in m_base.relations {
    if r.name == "WalletTags" {
      saw_rel_chk = r.check_constraints_json.length() == 1
    }
  }
  assert_true(saw_rel_chk)

  // Storage managed_indexes contains Explicit (BTree, Unique Partial, Gin, Hnsw), Inferred (Pass 5), and KeyedProjection
  let mut saw_btree = false
  let mut saw_gin = false
  let mut saw_hnsw = false
  let mut saw_inferred = false
  let mut saw_kp = false
  for mi in m_base.storage.managed_indexes {
    match mi.index_method_json {
      Object(o) =>
        match o.get("tag") {
          Some(String("BTree")) => saw_btree = true
          Some(String("Gin")) => saw_gin = true
          Some(String("Hnsw")) => saw_hnsw = true
          _ => ()
        }
      _ => ()
    }
    match mi.source_json {
      Object(o) =>
        match o.get("tag") {
          Some(String("Inferred")) => saw_inferred = true
          Some(String("KeyedProjection")) => saw_kp = true
          _ => ()
        }
      _ => ()
    }
  }
  assert_true(saw_btree)
  assert_true(saw_gin)
  assert_true(saw_hnsw)
  assert_true(saw_inferred)
  assert_true(saw_kp)

  // Negative controls: mutating each v2 primitive MUST change model_hash
  for
    mut_case in [
      "check_expr", "idx_where", "policy", "outbox_topic", "trigger_prop", "ep_timeout",
    ] {
    let m_mut = build_migration_manifest(
      build_c01_02_v2_primitives_schema(mutate=mut_case),
    )
    assert_true(m_mut.model_hash != m_base.model_hash)
  }
}

///|
async test "AST + explicit semantic version stability across inline <-> external SchemaModule refactoring" {
  // Schema A: single monolith module with inline Property/Entity/Dictionary computations & inline version
  let item_a = @core.Entity::new("Item", properties=[
    @core.Property::string("group_key", nullable=false),
    @core.Property::int("price", nullable=false),
  ])
  let group_a = @core.Entity::new("Group", properties=[
    @core.Property::string("key", nullable=false),
    @core.Property::new(
      "min_price",
      @core.PropertyKind::Scalar(@core.ScalarType::Int),
      nullable=true,
      computation=Some(
        @core.ComputationSpec::Min(
          @core.MinSpec::new(
            record_name="Item",
            value_field="price",
            version=Some("v1"),
          ),
        ),
      ),
      join_key=Some(
        @core.JoinKeySpec::equi_join([
          @core.KeyEquiJoinPair::new(
            host_property="key",
            source_property="group_key",
          ),
        ]),
      ),
      computation_version=Some("v1"),
    ),
  ])
  let dict_a = @core.RealDictionary::new(
    "itemCount",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(@core.CountSpec::new(record_name="Item")),
    ),
    computation_version=Some("v1"),
  )
  let create_item = @core.Interaction::new(
    name="CreateItem",
    action=@core.Action::new("create", kind=@core.ActionKind::Create),
    data=Some(@core.Data::new("Item")),
    visibility=@core.InteractionVisibility::Protected,
  )
  let pol = @core.PolicyBinding::new(
    interaction_name="CreateItem",
    conditions=@core.Conditions::single(
      @core.Condition::new(
        "allow_active",
        predicate=Some(
          @core.BoolExp::atom("price", @core.MatchOp::gte(Json::number(0.0))),
        ),
      ),
    ),
  )

  let schema_a = @core.Schema::compile([
    @core.SchemaModule::new(
      "monolith_v1",
      entities=[item_a, group_a],
      dictionaries=[dict_a],
      interactions=[create_item],
      policy_bindings=[pol],
    ),
  ])

  // Schema B: split across 3 differently-named modules; move computations to external ComputationBindings
  let group_b = @core.Entity::new("Group", properties=[
    @core.Property::string("key", nullable=false),
    @core.Property::int("min_price", nullable=true),
  ])
  let dict_b = @core.RealDictionary::new("itemCount", @core.ScalarType::Int)
  let schema_b = @core.Schema::compile([
    @core.SchemaModule::new(
      "vocab_split",
      entities=[group_b, item_a],
      dictionaries=[dict_b],
      interactions=[create_item],
    ),
    @core.SchemaModule::new("derived_rules_split", computation_bindings=[
      @core.ComputationBinding::new(
        target=@core.BindingTarget::Property(
          record="Group",
          property="min_price",
        ),
        spec=@core.ComputationSpec::Min(
          @core.MinSpec::new(record_name="Item", value_field="price"),
        ),
        join_key=Some(
          @core.JoinKeySpec::equi_join([
            @core.KeyEquiJoinPair::new(
              host_property="key",
              source_property="group_key",
            ),
          ]),
        ),
        version=Some("v1"),
        module_name=Some("explicit_other_module"),
      ),
      @core.ComputationBinding::new(
        target=@core.BindingTarget::Global("itemCount"),
        spec=@core.ComputationSpec::Count(
          @core.CountSpec::new(record_name="Item"),
        ),
        version=Some("v1"),
      ),
    ]),
    @core.SchemaModule::new("security_policies_split", policy_bindings=[pol]),
  ])

  let m_a = build_migration_manifest(schema_a)
  let m_b = build_migration_manifest(schema_b)
  // Positive control: zero model_hash or computation signature drift across module refactoring
  assert_eq(m_a.model_hash, m_b.model_hash)
  assert_eq(m_a.to_canonical_json_string(), m_b.to_canonical_json_string())

  // Live diff between Schema A (installed) and Schema B (refactored) must have 0 changes & 0 decisions
  let drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let engine = MigrationEngine::new()
  let ctrl_a = @computations.new_controller(schema_a, drv)
  let _ = engine.setup(ctrl_a, options=SetupMigrationOptions::install())

  let ctrl_b = @computations.new_controller(schema_b, drv)
  let diff_ab = engine.generate_migration_diff(ctrl_b)
  assert_eq(diff_ab.from_model_hash, diff_ab.to_model_hash)
  for ch in diff_ab.changes {
    match ch {
      MigrationChange::Computation(
        change_type=ComputationChangeType::Unchanged,
        recommendation=ComputationRecommendation::Ignore,
        ..
      ) => ()
      other =>
        fail(
          "expected only Unchanged computation entries across module move, got: " +
          @debug.to_string(other),
        )
    }
  }
  assert_eq(diff_ab.required_decisions.length(), 0)
  assert_true(diff_ab.compatibility.compatible)

  // Negative control: bumping explicit semantic `version` ("v1" -> "v2") MUST trigger PossiblyChanged
  let schema_c = @core.Schema::compile([
    @core.SchemaModule::new(
      "vocab_split",
      entities=[group_b, item_a],
      dictionaries=[dict_b],
      interactions=[create_item],
    ),
    @core.SchemaModule::new("derived_rules_split", computation_bindings=[
      @core.ComputationBinding::new(
        target=@core.BindingTarget::Property(
          record="Group",
          property="min_price",
        ),
        spec=@core.ComputationSpec::Min(
          @core.MinSpec::new(record_name="Item", value_field="price"),
        ),
        join_key=Some(
          @core.JoinKeySpec::equi_join([
            @core.KeyEquiJoinPair::new(
              host_property="key",
              source_property="group_key",
            ),
          ]),
        ),
        version=Some("v2"),
      ),
      @core.ComputationBinding::new(
        target=@core.BindingTarget::Global("itemCount"),
        spec=@core.ComputationSpec::Count(
          @core.CountSpec::new(record_name="Item"),
        ),
        version=Some("v1"),
      ),
    ]),
    @core.SchemaModule::new("security_policies_split", policy_bindings=[pol]),
  ])
  let m_c = build_migration_manifest(schema_c)
  assert_true(m_c.model_hash != m_a.model_hash)

  let ctrl_c = @computations.new_controller(schema_c, drv)
  let diff_ac = engine.generate_migration_diff(ctrl_c)
  let mut saw_version_bump = false
  for ch in diff_ac.changes {
    match ch {
      MigrationChange::Computation(id~, change_type~, detected~, ..) if id ==
        "Group.min_price" => {
        assert_eq(change_type, ComputationChangeType::PossiblyChanged)
        assert_true(detected.function_signature_changed)
        assert_false(detected.data_deps_changed)
        assert_false(detected.args_changed)
        saw_version_bump = true
      }
      _ => ()
    }
  }
  assert_true(saw_version_bump)
  assert_true(diff_ac.required_decisions.length() >= 1)
  drv.close()
}

///|
fn build_c01_04_ledger_schema(
  scale~ : Int32 = 6,
  precision~ : Int32 = 18,
  include_ports~ : Bool = true,
  include_extra_idx~ : Bool = false,
  include_gin~ : Bool = false,
) -> @core.Schema raise @core.SchemaError {
  let idxs : Array[@core.IndexSpec] = [
    @core.IndexSpec::new("by_owner", ["owner_id"]),
    @core.IndexSpec::new(
      "active_owner_partial",
      ["owner_id"],
      unique=true,
      where_clause=Some(
        @core.BoolExp::atom("status", @core.MatchOp::eq(Json::string("active"))),
      ),
    ),
  ]
  if include_extra_idx {
    idxs.push(@core.IndexSpec::new("by_status_due", ["status", "due_at"]))
  }
  if include_gin {
    idxs.push(
      @core.IndexSpec::new(
        "tags_gin",
        ["tags"],
        index_method=@core.IndexMethod::Gin,
      ),
    )
  }
  let ledger = @core.Entity::new(
    "Ledger",
    properties=[
      @core.Property::string("owner_id", nullable=false),
      @core.Property::decimal("amount", precision~, scale~, nullable=false),
      @core.Property::string("status", nullable=false),
      @core.Property::int("due_at", nullable=true),
      @core.Property::json("tags", nullable=true),
    ],
    check_constraints=[
      @core.CheckConstraint::new(
        "amt_non_neg",
        @core.ScalarExpr::gte(
          @core.ScalarExpr::col("amount"),
          @core.ScalarExpr::decimal(v2_c01_decimal("0")),
        ),
      ),
    ],
    indexes=idxs,
  )
  let outboxes : Array[@core.OutboxSpec] = if include_ports {
    [
      @core.OutboxSpec::new(
        name="ledger_outbox",
        topic="ledger.events",
        source_record="Ledger",
      ),
    ]
  } else {
    []
  }
  let triggers : Array[@core.ScheduledTriggerSpec] = if include_ports {
    [
      @core.ScheduledTriggerSpec::new(
        name="ledger_due",
        host_entity="Ledger",
        due_at_property="due_at",
      ),
    ]
  } else {
    []
  }
  @core.Schema::compile([
    @core.SchemaModule::new(
      "ledger_mod",
      entities=[ledger],
      outboxes~,
      scheduled_triggers=triggers,
    ),
  ])
}

///|
async fn run_c01_04_ddl_and_catalog_suite(
  driver : &@driver.DatabaseDriver,
  is_pg : Bool,
) -> Unit {
  let engine = MigrationEngine::new()

  // 1. Online migration adding _Outbox_, _ScheduledTrigger_, and explicit secondary index
  let s_v1 = build_c01_04_ledger_schema(
    include_ports=false,
    include_extra_idx=false,
    include_gin=false,
  )
  let c1 = @computations.new_controller(s_v1, driver)
  let _ = engine.setup(c1, options=SetupMigrationOptions::install())
  let cat_v1 = introspect_database_catalog(driver)
  assert_false(cat_v1.tables.contains(@async_computations.outbox_table_name))
  assert_false(
    cat_v1.tables.contains(@async_computations.scheduled_trigger_table_name),
  )

  let s_v2 = build_c01_04_ledger_schema(
    include_ports=true,
    include_extra_idx=true,
    include_gin=is_pg,
  )
  let c2 = @computations.new_controller(s_v2, driver)
  let diff_12 = engine.generate_migration_diff(c2)
  assert_true(diff_12.compatibility.compatible)
  let approved_12 = approve_migration_diff(
    diff_12,
    v2_c01_default_decisions(diff_12),
  )
  let _ = engine.migrate(
    c2,
    options=MigrationOptions::new(approved_diff=Some(approved_12)),
  )

  let cat_v2 = introspect_database_catalog(driver)
  assert_true(cat_v2.tables.contains(@async_computations.outbox_table_name))
  assert_true(
    cat_v2.tables.contains(@async_computations.scheduled_trigger_table_name),
  )
  let extra_idx_phys = @storage.managed_index_name("Ledger", "by_status_due")
  assert_true(
    cat_v2.tables.get("Ledger").unwrap().indexes.contains(extra_idx_phys),
  )
  if is_pg {
    let gin_phys = @storage.managed_index_name("Ledger", "tags_gin")
    let gin_cat = cat_v2.tables.get("Ledger").unwrap().indexes
      .get(gin_phys)
      .unwrap()
    assert_eq(parse_index_method(gin_cat.definition, Postgres), "gin")
  }

  // Zero drift on full catalog superset check
  let m_v2 = build_migration_manifest(s_v2)
  let viols_v2 = find_catalog_superset_violations(
    c2.storage(@kernel.Cap::mint()),
    driver,
    m_v2,
  )
  assert_eq(viols_v2, [])

  // 2. PG NUMERIC(p,s) precision exact introspection & mismatch negative control
  if is_pg {
    let amt_col = cat_v2.tables.get("Ledger").unwrap().columns
      .get("amount")
      .unwrap()
    assert_eq(amt_col.normalized_type, "numeric(18,6)")

    let s_narrow = build_c01_04_ledger_schema(
      precision=10,
      scale=2,
      include_ports=true,
      include_extra_idx=true,
      include_gin=true,
    )
    let st_narrow = @storage.ERStorage::new(s_narrow, driver.dialect())
    let m_narrow = build_migration_manifest(s_narrow)
    let viols_narrow = find_catalog_superset_violations(
      st_narrow, driver, m_narrow,
    )
    let mut saw_numeric_mismatch = false
    for v in viols_narrow {
      if v.kind == SchemaSupersetViolationKind::IncompatibleColumnType &&
        v.column_name == Some("amount") &&
        v.expected_type == Some("numeric(10,2)") &&
        v.actual_type == Some("numeric(18,6)") {
        saw_numeric_mismatch = true
      }
    }
    assert_true(saw_numeric_mismatch)
  } else {
    // SQLite negative control: attempting to migrate with a GIN index raises DialectCapability
    let s_gin_sq = build_c01_04_ledger_schema(
      include_ports=true,
      include_extra_idx=true,
      include_gin=true,
    )
    let c_gin_sq = @computations.new_controller(s_gin_sq, driver)
    let diff_gin = engine.generate_migration_diff(c_gin_sq)
    let approved_gin = approve_migration_diff(
      diff_gin,
      v2_c01_default_decisions(diff_gin),
    )
    let mut saw_dialect_cap = false
    let _ = engine.migrate(
      c_gin_sq,
      options=MigrationOptions::new(approved_diff=Some(approved_gin)),
    ) catch {
      MigrationError::DialectCapability(
        dialect=@driver.Dialect::Sqlite,
        operation="create-managed-index",
        ..
      ) => {
        saw_dialect_cap = true
        abort_unreachable_plan()
      }
      other =>
        fail(
          "expected DialectCapability for SQLite GIN, got: " + other.message(),
        )
    }
    assert_true(saw_dialect_cap)
  }
}

///|
fn abort_unreachable_plan() -> MigrationPlan {
  {
    dry_run: true,
    from_model_hash: "",
    to_model_hash: "",
    approved_diff_hash: "",
    schema_plan: {
      pre_recompute_ddl: [],
      text_collations: [],
      column_promotions: [],
      constraint_changes: [],
      relation_index_changes: [],
      blocking_changes: [],
      fact_property_backfills: [],
    },
    rebuild_plan: [],
    fact_property_backfills: [],
    compatibility: { from_model_hash: "", compatible: false, reasons: [], },
    deletion_scope: [],
    dropped_empty_tables: [],
    invalidated_async_task_count: 0L,
    seeded_sequence_scopes: 0,
    unfinished_work: [],
    unclaimed_links: [],
    execution_stats: MigrationExecutionStats::empty(),
  }
}

///|
async test "PG NUMERIC(p,s) precision, GIN/HNSW/Partial secondary index & Outbox/ScheduledTrigger DDL reuse (SQLite + PG)" {
  // 1. Fresh install on SQLite with ports (without attaching OutboxEngine/ScheduledTriggerEngine hooks)
  let sq_fresh : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let s_ports = build_c01_04_ledger_schema(include_ports=true)
  let c_fresh = @computations.new_controller(s_ports, sq_fresh)
  let engine = MigrationEngine::new()
  let _ = engine.setup(c_fresh, options=SetupMigrationOptions::install())
  let cat_fresh = introspect_database_catalog(sq_fresh)
  assert_true(cat_fresh.tables.contains(@async_computations.outbox_table_name))
  assert_true(
    cat_fresh.tables.contains(@async_computations.scheduled_trigger_table_name),
  )
  assert_eq(
    find_catalog_superset_violations(
      c_fresh.storage(@kernel.Cap::mint()),
      sq_fresh,
      build_migration_manifest(s_ports),
    ),
    [],
  )
  sq_fresh.close()

  // 2. HNSW DDL compilation & catalog matcher verification
  let hnsw_spec : @storage.ManagedIndexSpec = {
    record_name: "EmbeddingDoc",
    table_name: "EmbeddingDoc",
    index_name: "emb_hnsw",
    physical_name: @storage.managed_index_name("EmbeddingDoc", "emb_hnsw"),
    properties: ["embedding"],
    columns: ["embedding"],
    unique: false,
    where_clause: None,
    index_method: @core.IndexMethod::Hnsw(
      metric=@core.VectorMetric::Cosine,
      m=16,
      ef_construction=64,
    ),
    source: @storage.ManagedIndexSource::Explicit,
    skip_if_unsupported: false,
  }
  let pg_sd = @storage.SchemaDialect::postgres()
  let hnsw_ddl = compile_migration_managed_index_ddl(pg_sd, hnsw_spec, Map([]))
  assert_true(hnsw_ddl.contains("USING hnsw (\"embedding\" vector_cosine_ops)"))
  assert_true(hnsw_ddl.contains("WITH (m = 16, ef_construction = 64)"))
  let pg_hnsw_cat : CatalogIndex = {
    name: hnsw_spec.physical_name,
    table_name: "EmbeddingDoc",
    definition: "CREATE INDEX \"" +
    hnsw_spec.physical_name +
    "\" ON public.\"EmbeddingDoc\" USING hnsw (embedding vector_cosine_ops) WITH (m='16', ef_construction='64')",
    is_unique: false,
  }
  assert_true(
    catalog_secondary_index_matches_spec(pg_sd, hnsw_spec, Map([]), pg_hnsw_cat),
  )
  // Negative control: SQLite rejects HNSW index with DialectCapability
  let sq_sd = @storage.SchemaDialect::sqlite()
  let mut saw_sq_hnsw_cap = false
  let _ = compile_migration_managed_index_ddl(sq_sd, hnsw_spec, Map([])) catch {
    MigrationError::DialectCapability(
      dialect=@driver.Dialect::Sqlite,
      operation="create-managed-index",
      ..
    ) => {
      saw_sq_hnsw_cap = true
      ""
    }
    other =>
      fail(
        "expected DialectCapability for SQLite HNSW, got: " + other.message(),
      )
  }
  assert_true(saw_sq_hnsw_cap)

  // 3. Full SQLite migration & catalog suite
  let sq : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  run_c01_04_ddl_and_catalog_suite(sq, false)
  sq.close()

  // 4. Full real PostgreSQL 18.4 suite (NUMERIC(18,6) vs NUMERIC(10,2), live GIN, HNSW extension check, _Outbox_, _ScheduledTrigger_)
  let _ : Unit = @driver.with_isolated_pg_db("c01_04_pg", max_connections=4, async fn(
    pg,
  ) {
    let pg_drv : &@driver.DatabaseDriver = pg
    run_c01_04_ddl_and_catalog_suite(pg_drv, true)
    // Verify real PG 18.4 HNSW behavior when pgvector extension is absent (clean SQLSTATE 42704 / undefined_object)
    let _ = pg_drv.execute(
      "CREATE TABLE IF NOT EXISTS \"EmbeddingDoc\" (\"id\" TEXT PRIMARY KEY, \"embedding\" TEXT)",
      [],
    )
    let mut saw_hnsw_pg_outcome = false
    try {
      let _ = pg_drv.execute(hnsw_ddl, [])
      saw_hnsw_pg_outcome = true
    } catch {
      @driver.DriverError::QueryFailed(sqlstate=Some("42704"), ..) =>
        saw_hnsw_pg_outcome = true
      @driver.DriverError::QueryFailed(message~, ..) if message.contains("hnsw") =>
        saw_hnsw_pg_outcome = true
      other => fail("unexpected PG HNSW error: " + @debug.to_string(other))
    }
    assert_true(saw_hnsw_pg_outcome)
  })
}

///|
async fn run_c01_07_08_rolling_compat_suite(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let engine = MigrationEngine::new()

  // Base v1 schema
  let order_v1 = @core.Entity::new("Order", properties=[
    @core.Property::string("code", nullable=false),
    @core.Property::string("status", nullable=true),
    @core.Property::decimal("total", precision=18, scale=6, nullable=false),
    @core.Property::int("due_at", nullable=true),
    @core.Property::int("attempt_fence", nullable=true),
  ])
  let create_order = @core.Interaction::new(
    name="CreateOrder",
    action=@core.Action::new("create", kind=@core.ActionKind::Create),
    data=Some(@core.Data::new("Order")),
    visibility=@core.InteractionVisibility::Protected,
    conditions=Some(
      @core.Conditions::single(
        @core.Condition::new(
          "valid_code",
          predicate=Some(@core.BoolExp::atom("code", @core.MatchOp::IsNotNull)),
        ),
      ),
    ),
  )
  let s_v1 = @core.Schema::compile([
    @core.SchemaModule::new("orders_v1", entities=[order_v1], interactions=[
      create_order,
    ]),
  ])
  let c_v1 = @computations.new_controller(s_v1, driver)
  let install_out = engine.setup(c_v1, options=SetupMigrationOptions::install())
  let v1_hash = install_out.model_hash
  let _ = c_v1
    .storage(@kernel.Cap::mint())
    .create(
      @kernel.Cap::mint(),
      driver,
      "Order",
      Map([
        ("code", @driver.SqlValue::Text("ORD-1")),
        ("status", @driver.SqlValue::Text("open")),
        ("total", @driver.SqlValue::Decimal(v2_c01_decimal("12.500000"))),
        ("attempt_fence", @driver.SqlValue::Int(0L)),
      ]),
      [],
    )

  // Additive N-1 compatible evolution (nullable col, non-unique explicit + Pass 5 inferred index,
  // OutboxSpec, ScheduledTriggerSpec, ExternalProcessSpec, PolicyBinding, brand-new table).
  // The process takes columns that may be null; one that may not is no longer what the old
  // replica takes it for (`column_given_to_a_declaration_test.mbt`).
  let order_v2_compat = @core.Entity::new(
    "Order",
    properties=[
      ..order_v1.properties,
      @core.Property::string("notes", nullable=true),
    ],
    indexes=[@core.IndexSpec::new("by_status", ["status"])],
  )
  let open_orders_view = @core.Entity::filtered(
    "OpenOrder",
    base_entity="Order",
    match_exp=@core.BoolExp::atom(
      "status",
      @core.MatchOp::eq(Json::string("open")),
    ),
  )
  let audit_v2 = @core.Entity::new(
    "OrderAudit",
    properties=[@core.Property::string("msg", nullable=false)],
    check_constraints=[
      @core.CheckConstraint::new(
        "msg_non_null",
        @core.ScalarExpr::IsNotNull(@core.ScalarExpr::col("msg")),
      ),
    ],
  )
  let s_v2_compat = @core.Schema::compile([
    @core.SchemaModule::new(
      "orders_v2",
      entities=[order_v2_compat, open_orders_view, audit_v2],
      interactions=[create_order],
      policy_bindings=[
        @core.PolicyBinding::new(
          interaction_name="CreateOrder",
          conditions=@core.Conditions::single(
            @core.Condition::new(
              "extra_policy",
              predicate=Some(
                @core.BoolExp::atom("status", @core.MatchOp::IsNotNull),
              ),
            ),
          ),
        ),
      ],
      outboxes=[
        @core.OutboxSpec::new(
          name="order_outbox",
          topic="orders.created",
          source_record="Order",
        ),
      ],
      scheduled_triggers=[
        @core.ScheduledTriggerSpec::new(
          name="order_due",
          host_entity="Order",
          due_at_property="due_at",
        ),
      ],
      external_processes=[
        @core.ExternalProcessSpec::new(
          name="fulfill_order",
          host_entity="Order",
          state_property=Some("status"),
          trigger_state=Some("open"),
          attempt_fence_property="attempt_fence",
          outbox_topic="orders.fulfill",
        ),
      ],
    ),
  ])
  let c_v2 = @computations.new_controller(s_v2_compat, driver)
  let diff_compat = engine.generate_migration_diff(c_v2)
  assert_true(diff_compat.compatibility.compatible)
  assert_eq(diff_compat.compatibility.reasons, [])
  let approved_compat = approve_migration_diff(
    diff_compat,
    v2_c01_default_decisions(diff_compat),
  )
  let plan_compat = engine.migrate(
    c_v2,
    options=MigrationOptions::new(approved_diff=Some(approved_compat)),
  )
  assert_true(plan_compat.compatibility.compatible)

  let stored_v2 = load_migration_manifest(driver).unwrap()
  assert_eq(stored_v2.compatible_from, Some([v1_hash]))

  // Real N-1 old replica running v1 attaches cleanly to v2 DB in DeclaredCompatible mode!
  let c_v1_replica = @computations.new_controller(s_v1, driver)
  let attach_out = engine.setup(
    c_v1_replica,
    options=SetupMigrationOptions::attach(),
  )
  assert_eq(attach_out.mode, Some(SetupManifestMode::DeclaredCompatible))
  let created_by_v1 = c_v1_replica
    .storage(@kernel.Cap::mint())
    .create(
      @kernel.Cap::mint(),
      driver,
      "Order",
      Map([
        ("code", @driver.SqlValue::Text("ORD-2")),
        ("status", @driver.SqlValue::Text("open")),
        ("total", @driver.SqlValue::Decimal(v2_c01_decimal("25.000000"))),
        ("attempt_fence", @driver.SqlValue::Int(0L)),
      ]),
      [],
    )
  assert_true(created_by_v1.id() is Some(_))

  // Verify all incompatible evolution categories are classified compatible == false
  let m_v2 = build_migration_manifest(s_v2_compat)

  // (a) Column removal
  let s_drop_col = @core.Schema::compile([
    @core.SchemaModule::new("orders_drop", entities=[
      @core.Entity::new("Order", properties=[
        @core.Property::string("code", nullable=false),
        @core.Property::string("status", nullable=true),
        @core.Property::decimal("total", precision=18, scale=6, nullable=false),
        @core.Property::int("attempt_fence", nullable=true),
      ]),
    ]),
  ])
  let diff_drop = engine.generate_migration_diff(
    @computations.new_controller(s_drop_col, driver),
  )
  assert_false(diff_drop.compatibility.compatible)

  // (b) Decimal narrowing Decimal(18,6) -> Decimal(10,2)
  let s_narrow = @core.Schema::compile([
    @core.SchemaModule::new("orders_narrow", entities=[
      @core.Entity::new("Order", properties=[
        @core.Property::string("code", nullable=false),
        @core.Property::string("status", nullable=true),
        @core.Property::decimal("total", precision=10, scale=2, nullable=false),
        @core.Property::int("due_at", nullable=true),
        @core.Property::int("attempt_fence", nullable=true),
        @core.Property::string("notes", nullable=true),
      ]),
      open_orders_view,
      audit_v2,
    ]),
  ])
  let diff_narrow = engine.generate_migration_diff(
    @computations.new_controller(s_narrow, driver),
  )
  assert_false(diff_narrow.compatibility.compatible)

  // (c) Adding new non-nullable fact column on existing table
  let s_not_null = @core.Schema::compile([
    @core.SchemaModule::new("orders_nn_col", entities=[
      @core.Entity::new(
        "Order",
        properties=[
          ..order_v2_compat.properties,
          @core.Property::string("mandatory_tag", nullable=false),
        ],
        indexes=order_v2_compat.indexes,
      ),
      open_orders_view,
      audit_v2,
    ]),
  ])
  let diff_nn = engine.generate_migration_diff(
    @computations.new_controller(s_not_null, driver),
  )
  assert_false(diff_nn.compatibility.compatible)

  // (d) Adding CheckConstraint on existing table
  let s_add_chk = @core.Schema::compile([
    @core.SchemaModule::new("orders_chk", entities=[
      @core.Entity::new(
        "Order",
        properties=order_v2_compat.properties,
        indexes=order_v2_compat.indexes,
        check_constraints=[
          @core.CheckConstraint::new(
            "total_pos",
            @core.ScalarExpr::gte(
              @core.ScalarExpr::col("total"),
              @core.ScalarExpr::decimal(v2_c01_decimal("0")),
            ),
          ),
        ],
      ),
      open_orders_view,
      audit_v2,
    ]),
  ])
  let diff_chk = engine.generate_migration_diff(
    @computations.new_controller(s_add_chk, driver),
  )
  assert_false(diff_chk.compatibility.compatible)

  // (d2) Fact-to-computation takeover on existing column -> incompatible
  let s_takeover = @core.Schema::compile([
    @core.SchemaModule::new(
      "orders_takeover",
      entities=[order_v2_compat, open_orders_view, audit_v2],
      computation_bindings=[
        @core.ComputationBinding::new(
          target=@core.BindingTarget::Property(record="Order", property="notes"),
          spec=@core.ComputationSpec::Custom(
            @core.CustomComputationSpec::new(name="derive_notes"),
          ),
        ),
      ],
    ),
  ])
  let diff_takeover = engine.generate_migration_diff(
    @computations.new_controller(s_takeover, driver),
  )
  assert_false(diff_takeover.compatibility.compatible)

  // (d3) Pure manifest-level physical layout move (InlineForeignKey -> JoinTable) -> incompatible
  let m_rel_fk = build_migration_manifest(
    @core.Schema::new(
      entities=[
        @core.Entity::new("A", properties=[@core.Property::string("k")]),
        @core.Entity::new("B", properties=[@core.Property::string("k")]),
      ],
      relations=[
        @core.Relation::new(
          name=Some("AB"),
          source="A",
          source_property="bs",
          target="B",
          target_property="a",
          cardinality=@core.Cardinality::OneToMany,
        ),
      ],
    ),
  )
  let m_rel_jt = build_migration_manifest(
    @core.Schema::new(
      entities=[
        @core.Entity::new("A", properties=[@core.Property::string("k")]),
        @core.Entity::new("B", properties=[@core.Property::string("k")]),
      ],
      relations=[
        @core.Relation::new(
          name=Some("AB"),
          source="A",
          source_property="bs",
          target="B",
          target_property="a",
          cardinality=@core.Cardinality::ManyToMany,
        ),
      ],
    ),
  )
  let compat_layout_move = classify_migration_compatibility(
    m_rel_fk,
    m_rel_jt,
    [],
    [],
    None,
    [],
  )
  assert_false(compat_layout_move.compatible)

  // (e) Adding UNIQUE secondary index on existing table -> incompatible AND actually migrate + verify old replica blocked!
  let s_add_uniq_idx = @core.Schema::compile([
    @core.SchemaModule::new("orders_v3_uniq_idx", entities=[
      @core.Entity::new("Order", properties=order_v2_compat.properties, indexes=[
        @core.IndexSpec::new("by_status", ["status"]),
        @core.IndexSpec::new("code_uniq_idx", ["code"], unique=true),
      ]),
      open_orders_view,
      audit_v2,
    ]),
  ])
  let c_v3 = @computations.new_controller(s_add_uniq_idx, driver)
  let diff_v3 = engine.generate_migration_diff(c_v3)
  assert_false(diff_v3.compatibility.compatible)
  let approved_v3 = approve_migration_diff(
    diff_v3,
    v2_c01_default_decisions(diff_v3),
  )
  let plan_v3 = engine.migrate(
    c_v3,
    options=MigrationOptions::new(approved_diff=Some(approved_v3)),
  )
  assert_false(plan_v3.compatibility.compatible)

  let stored_v3 = load_migration_manifest(driver).unwrap()
  assert_eq(stored_v3.compatible_from, Some([]))

  // Old v2 replica default attach must be rejected with ManifestMismatch
  let mut saw_mismatch = false
  let _ = engine.setup(
    @computations.new_controller(s_v2_compat, driver),
    options=SetupMigrationOptions::attach(),
  ) catch {
    MigrationError::ManifestMismatch(..) => {
      saw_mismatch = true
      { mode: None, installed: false, model_hash: "", database_model_hash: "", }
    }
    other => fail("expected ManifestMismatch, got: " + other.message())
  }
  assert_true(saw_mismatch)

  // Even forced accept_model_hashes=[v3_hash] must be rejected with SchemaSuperset due to extra UNIQUE secondary index
  let mut saw_superset = false
  let _ = engine.setup(
    @computations.new_controller(s_v2_compat, driver),
    options=SetupMigrationOptions::attach(accept_model_hashes=[
      stored_v3.model_hash,
    ]),
  ) catch {
    MigrationError::SchemaSuperset(violations~, ..) => {
      let mut has_extra_uniq = false
      for v in violations {
        if v.change_kind == Some("extra-unique-managed-index") {
          has_extra_uniq = true
        }
      }
      assert_true(has_extra_uniq)
      saw_superset = true
      { mode: None, installed: false, model_hash: "", database_model_hash: "", }
    }
    other => fail("expected SchemaSuperset, got: " + other.message())
  }
  assert_true(saw_superset)
  let _ = m_v2
}

///|
async test "N-1 rolling update compatibility allows additive index/outbox/trigger and blocks destructive/narrowing/unique changes (SQLite + PG)" {
  let sq : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  run_c01_07_08_rolling_compat_suite(sq)
  sq.close()

  let _ : Unit = @driver.with_isolated_pg_db(
    "c01_07_08_pg",
    max_connections=4,
    async fn(pg) {
      let pg_drv : &@driver.DatabaseDriver = pg
      run_c01_07_08_rolling_compat_suite(pg_drv)
    },
  )
}

///|
async fn run_c01_09_cache_cleanup_suite(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let schema = @core.Schema::new(entities=[
    @core.Entity::new("Order", properties=[@core.Property::int("amount")]),
  ])
  let storage = @storage.ERStorage::new(schema, driver.dialect())
  storage.setup(driver)

  // Seed target v2 cache keys, prefix-collision trap keys (with `_`), and protected SM/Seq keys
  let seed_entries : Array[(String, String)] = [
    (
      @storage.internal_state_key("Order.min_amt", Extremum(host_id=Some("o1"))),
      "10",
    ),
    (
      @storage.internal_state_key("Order.min_amt", Extremum(host_id=Some("o2"))),
      "20",
    ),
    (
      @storage.internal_state_key("Order.min_amt", Sum(host_id=Some("o1"))),
      "30",
    ),
    (
      @storage.internal_state_key(
        "kp_summary",
        ProjectionKey(canonical_key="k1"),
      ),
      "[\"s1\"]",
    ),
    (
      @storage.internal_state_key(
        "kp_summary",
        ProjectionSource(source_alias="orders", source_id="s1"),
      ),
      "[\"k1\"]",
    ),
    // Prefix collision traps (must NOT be deleted!)
    (
      @storage.internal_state_key(
        "Order.min_amt_2",
        Extremum(host_id=Some("o1")),
      ),
      "999",
    ),
    (
      @storage.internal_state_key(
        "kp_summary_v2",
        ProjectionKey(canonical_key="k1"),
      ),
      "[\"keep\"]",
    ),
    (
      @storage.internal_state_key(
        "kp_summary_v2",
        ProjectionSource(source_alias="orders", source_id="s1"),
      ),
      "[\"keep\"]",
    ),
    // Protected state machine & sequence keys (must NOT be deleted!)
    (
      @storage.internal_state_key(
        "Order.min_amt",
        StateMachine(host_id=Some("o1")),
      ),
      "active",
    ),
    (
      @storage.internal_state_key(
        "Order.min_amt",
        SequenceCounter(scope_json="s1"),
      ),
      "42",
    ),
  ]
  for pair in seed_entries {
    storage.set_global_value(
      @kernel.Cap::mint(),
      driver,
      pair.0,
      @driver.SqlValue::Text(pair.1),
    )
  }

  let _ = @driver.with_transaction(@kernel.Cap::mint(), driver, async fn(tx) {
    for id in ["Order.min_amt", "kp_summary"] {
      clear_computation_internal_cache_in_tx(storage, tx, {
        id,
        target: Global(id),
      })
    }
  })

  // Target keys must be deleted
  assert_eq(
    storage.get_global_value(
      driver,
      @storage.internal_state_key("Order.min_amt", Extremum(host_id=Some("o1"))),
    ),
    None,
  )
  assert_eq(
    storage.get_global_value(
      driver,
      @storage.internal_state_key("Order.min_amt", Extremum(host_id=Some("o2"))),
    ),
    None,
  )
  assert_eq(
    storage.get_global_value(
      driver,
      @storage.internal_state_key("Order.min_amt", Sum(host_id=Some("o1"))),
    ),
    None,
  )
  assert_eq(
    storage.get_global_value(
      driver,
      @storage.internal_state_key(
        "kp_summary",
        ProjectionKey(canonical_key="k1"),
      ),
    ),
    None,
  )
  assert_eq(
    storage.get_global_value(
      driver,
      @storage.internal_state_key(
        "kp_summary",
        ProjectionSource(source_alias="orders", source_id="s1"),
      ),
    ),
    None,
  )

  // Prefix-trap & protected keys must remain intact
  assert_eq(
    storage.get_global_value(
      driver,
      @storage.internal_state_key(
        "Order.min_amt_2",
        Extremum(host_id=Some("o1")),
      ),
    ),
    Some(@driver.SqlValue::Text("999")),
  )
  assert_eq(
    storage.get_global_value(
      driver,
      @storage.internal_state_key(
        "kp_summary_v2",
        ProjectionKey(canonical_key="k1"),
      ),
    ),
    Some(@driver.SqlValue::Text("[\"keep\"]")),
  )
  assert_eq(
    storage.get_global_value(
      driver,
      @storage.internal_state_key(
        "kp_summary_v2",
        ProjectionSource(source_alias="orders", source_id="s1"),
      ),
    ),
    Some(@driver.SqlValue::Text("[\"keep\"]")),
  )
  assert_eq(
    storage.get_global_value(
      driver,
      @storage.internal_state_key(
        "Order.min_amt",
        StateMachine(host_id=Some("o1")),
      ),
    ),
    Some(@driver.SqlValue::Text("active")),
  )
  assert_eq(
    storage.get_global_value(
      driver,
      @storage.internal_state_key(
        "Order.min_amt",
        SequenceCounter(scope_json="s1"),
      ),
    ),
    Some(@driver.SqlValue::Text("42")),
  )
}

///|
async test "MigrationDependencyGraph v2 channels & __axiom_ext__/__axiom_kp_* cache cleanup (SQLite + PG)" {
  // 1. Dependency graph precision & zero same-table false cycle verification
  let version = @core.Entity::new("Version", properties=[
    @core.Property::string("title", nullable=false),
    @core.Property::int("size_bytes", nullable=false),
  ])
  let file_node = @core.Entity::new("FileNode", properties=[
    @core.Property::string("folder_key", nullable=false),
    @core.Property::string("active_version_id", nullable=true),
    @core.Property::string("proj_title", nullable=true),
    @core.Property::int("proj_size", nullable=true),
    @core.Property::string("job_status", nullable=true),
    @core.Property::int("job_ver", nullable=true),
    @core.Property::int("sibling_count", nullable=true),
  ])
  let tag_item = @core.Entity::new("TagItem", properties=[
    @core.Property::string("folder_key", nullable=false),
    @core.Property::int("rank", nullable=false),
    @core.Property::int("ts", nullable=false),
    @core.Property::int("tie_id", nullable=false),
  ])
  let trigger_evt = @core.Entity::new("JobEvent", properties=[
    @core.Property::string("file_id", nullable=false),
  ])
  let folder_summary = @core.Entity::new("FolderSummary", properties=[
    @core.Property::string("folder_key", nullable=false),
    @core.Property::int("total_bytes", nullable=true),
  ])
  let tax_rate = @core.RealDictionary::new("taxRate", @core.ScalarType::Float)
  let active_job_count = @core.RealDictionary::new(
    "activeJobCount",
    @core.ScalarType::Int,
  )
  let unrelated_title_count = @core.RealDictionary::new(
    "unrelatedTitleCount",
    @core.ScalarType::Int,
  )

  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "dep_vocab",
      entities=[version, file_node, tag_item, trigger_evt, folder_summary],
      dictionaries=[tax_rate, active_job_count, unrelated_title_count],
    ),
    @core.SchemaModule::new("dep_rules", computation_bindings=[
      // RecordStateMachine owning [job_status, job_ver] on FileNode
      @core.ComputationBinding::new(
        target=@core.BindingTarget::Properties(record="FileNode", properties=[
          "job_status", "job_ver",
        ]),
        spec=@core.ComputationSpec::RecordStateMachine(
          @core.RecordStateMachineSpec::new(
            state_property="job_status",
            owned_properties=["job_ver"],
            states=[
              @core.StateNodeSpec::new("queued"),
              @core.StateNodeSpec::new("ready"),
            ],
            initial_state="queued",
            transfers=[
              @core.RecordStateTransferSpec::new(
                current="queued",
                next="ready",
                trigger_record="JobEvent",
                target_id_path="file_id",
              ),
            ],
            version_property=Some("job_ver"),
          ),
        ),
        id=Some("rsm_file_job"),
      ),
      // Lookup on FileNode owning [proj_title, proj_size] (disjoint from job_status & sibling_count!)
      @core.ComputationBinding::new(
        target=@core.BindingTarget::Properties(record="FileNode", properties=[
          "proj_title", "proj_size",
        ]),
        spec=@core.ComputationSpec::Lookup(
          @core.LookupSpec::new(
            pointer_property="active_version_id",
            target_entity="Version",
            projections=[
              @core.LookupProjectionField::new(
                host_property="proj_title",
                target_property="title",
              ),
              @core.LookupProjectionField::new(
                host_property="proj_size",
                target_property="size_bytes",
              ),
            ],
          ),
        ),
        id=Some("lookup_file_ver"),
      ),
      // KeyEquiJoin LatestBy on FileNode.sibling_count (disjoint from lookup & rsm!)
      @core.ComputationBinding::new(
        target=@core.BindingTarget::Property(
          record="FileNode",
          property="sibling_count",
        ),
        spec=@core.ComputationSpec::LatestBy(
          @core.LatestBySpec::new(
            record_name="TagItem",
            order_field="ts",
            value_field="rank",
            tie_breaker_field=Some("tie_id"),
            join_key=Some(
              @core.JoinKeySpec::equi_join([
                @core.KeyEquiJoinPair::new(
                  host_property="folder_key",
                  source_property="folder_key",
                ),
              ]),
            ),
          ),
        ),
      ),
      // KeyedProjection reading FileNode(proj_size) + TagItem(rank) + DictionaryDep(taxRate)
      @core.ComputationBinding::new(
        target=@core.BindingTarget::Entity("FolderSummary"),
        spec=@core.ComputationSpec::KeyedProjection(
          @core.KeyedProjectionSpec::new(
            sources=[
              @core.KeyedProjectionSourceSpec::new(
                alias_name="files",
                record_name="FileNode",
                attribute_query=["folder_key", "proj_size"],
              ),
              @core.KeyedProjectionSourceSpec::new(
                alias_name="tags",
                record_name="TagItem",
                attribute_query=["folder_key", "rank"],
              ),
            ],
            key_properties=["folder_key"],
            callback_name="summarize_folder",
            data_deps=[
              @core.DataDepSpec::new(
                "tax",
                @core.DataDepKind::DictionaryDep(dictionary_name="taxRate"),
              ),
            ],
          ),
        ),
        id=Some("kp_folder_summary"),
      ),
      // Downstream Count watching FileNode.job_status
      @core.ComputationBinding::new(
        target=@core.BindingTarget::Global("activeJobCount"),
        spec=@core.ComputationSpec::Count(
          @core.CountSpec::new(
            record_name="FileNode",
            match_exp=Some(
              @core.BoolExp::atom(
                "job_status",
                @core.MatchOp::eq(Json::string("ready")),
              ),
            ),
          ),
        ),
      ),
      // Unrelated Count watching FileNode.proj_title (NOT job_status!)
      @core.ComputationBinding::new(
        target=@core.BindingTarget::Global("unrelatedTitleCount"),
        spec=@core.ComputationSpec::Count(
          @core.CountSpec::new(
            record_name="FileNode",
            match_exp=Some(
              @core.BoolExp::atom("proj_title", @core.MatchOp::IsNotNull),
            ),
          ),
        ),
      ),
    ]),
  ])

  let manifest = build_migration_manifest(schema)
  let graph = MigrationDependencyGraph::from_manifest(manifest)

  // Verify KeyEquiJoin LatestBy consumption channels
  let lb_cons = graph.consumption_of("FileNode.sibling_count")
  assert_true(lb_cons.data_channels.contains("lifecycle:TagItem"))
  assert_true(lb_cons.data_channels.contains("prop:FileNode.folder_key"))
  assert_true(lb_cons.data_channels.contains("prop:TagItem.folder_key"))
  assert_true(lb_cons.data_channels.contains("prop:TagItem.rank"))
  assert_true(lb_cons.data_channels.contains("prop:TagItem.ts"))
  assert_true(lb_cons.data_channels.contains("prop:TagItem.tie_id"))

  // Verify Lookup consumption & zero false cycle with sibling properties on FileNode
  let lk_cons = graph.consumption_of("lookup_file_ver")
  assert_true(lk_cons.data_channels.contains("prop:FileNode.active_version_id"))
  assert_true(lk_cons.data_channels.contains("lifecycle:Version"))
  assert_true(lk_cons.data_channels.contains("prop:Version.title"))
  assert_true(lk_cons.data_channels.contains("prop:Version.size_bytes"))
  assert_false(lk_cons.data_channels.contains("prop:FileNode.proj_title"))
  assert_false(lk_cons.data_channels.contains("prop:FileNode.job_status"))

  // Verify KeyedProjection multi-source + DictionaryDep consumption
  let kp_cons = graph.consumption_of("kp_folder_summary")
  assert_true(kp_cons.data_channels.contains("lifecycle:FileNode"))
  assert_true(kp_cons.data_channels.contains("prop:FileNode.proj_size"))
  assert_true(kp_cons.data_channels.contains("lifecycle:TagItem"))
  assert_true(kp_cons.data_channels.contains("prop:TagItem.rank"))
  assert_true(kp_cons.data_channels.contains("dict:taxRate"))

  // Verify RecordStateMachine output closure dirties ONLY activeJobCount (NOT lookup, NOT sibling_count, NOT unrelatedTitleCount!)
  let mut rsm_cm : ComputationManifest? = None
  let mut lk_cm : ComputationManifest? = None
  let mut kp_cm : ComputationManifest? = None
  let mut active_cnt_cm : ComputationManifest? = None
  let mut unrelated_cnt_cm : ComputationManifest? = None
  let mut sib_cm : ComputationManifest? = None
  for c in manifest.computations {
    if c.id == "rsm_file_job" {
      rsm_cm = Some(c)
    } else if c.id == "lookup_file_ver" {
      lk_cm = Some(c)
    } else if c.id == "kp_folder_summary" {
      kp_cm = Some(c)
    } else if c.id == "global:activeJobCount" {
      active_cnt_cm = Some(c)
    } else if c.id == "global:unrelatedTitleCount" {
      unrelated_cnt_cm = Some(c)
    } else if c.id == "FileNode.sibling_count" {
      sib_cm = Some(c)
    }
  }
  let rsm_out = graph.computation_output_closure(rsm_cm.unwrap())
  assert_true(graph.is_computation_dirtied(active_cnt_cm.unwrap(), rsm_out))
  assert_false(graph.is_computation_dirtied(lk_cm.unwrap(), rsm_out))
  assert_false(graph.is_computation_dirtied(sib_cm.unwrap(), rsm_out))
  assert_false(graph.is_computation_dirtied(unrelated_cnt_cm.unwrap(), rsm_out))

  // Verify Lookup output closure dirties FolderSummary (via proj_size) & unrelatedTitleCount (via proj_title),
  // and does NOT dirty activeJobCount or sibling_count or RecordStateMachine!
  let lk_out = graph.computation_output_closure(lk_cm.unwrap())
  assert_true(graph.is_computation_dirtied(kp_cm.unwrap(), lk_out))
  assert_true(graph.is_computation_dirtied(unrelated_cnt_cm.unwrap(), lk_out))
  assert_false(graph.is_computation_dirtied(active_cnt_cm.unwrap(), lk_out))
  assert_false(graph.is_computation_dirtied(sib_cm.unwrap(), lk_out))
  assert_false(graph.is_computation_dirtied(rsm_cm.unwrap(), lk_out))

  // Verify topological sort orders Lookup BEFORE KeyedProjection & unrelatedTitleCount, and RSM BEFORE activeJobCount
  let rebuild_items : Array[ComputationRebuildItem] = manifest.computations.map(fn(
      c,
    ) {
      {
        computation_id: c.id,
        data_context: c.data_context,
        rebuild_state: true,
        rebuild_output: true,
        is_seed: true,
      }
    },
  )
  let comp_by_id : Map[String, ComputationManifest] = Map([])
  for c in manifest.computations {
    comp_by_id.set(c.id, c)
  }
  let sorted = sort_rebuild_plan_topologically(
    rebuild_items,
    manifest,
    comp_by_id,
    Map([]),
  )
  let pos : Map[String, Int32] = Map([])
  for i = 0; i < sorted.length(); i = i + 1 {
    pos.set(sorted[i].computation_id, i)
  }
  assert_true(
    pos.get("lookup_file_ver").unwrap() < pos.get("kp_folder_summary").unwrap(),
  )
  assert_true(
    pos.get("lookup_file_ver").unwrap() <
    pos.get("global:unrelatedTitleCount").unwrap(),
  )
  assert_true(
    pos.get("rsm_file_job").unwrap() < pos.get("global:activeJobCount").unwrap(),
  )

  // 2. Internal cache cleanup on SQLite and real PostgreSQL 18.4
  let sq : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  run_c01_09_cache_cleanup_suite(sq)
  sq.close()

  let _ : Unit = @driver.with_isolated_pg_db("c01_09_pg", max_connections=4, async fn(
    pg,
  ) {
    let pg_drv : &@driver.DatabaseDriver = pg
    run_c01_09_cache_cleanup_suite(pg_drv)
  })
}
