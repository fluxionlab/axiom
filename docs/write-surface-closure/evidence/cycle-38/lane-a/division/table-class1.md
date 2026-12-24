| # | 文件 | 单元 | 基线行 | `296daad` 行 | 调用处 |
|---|---|---|---|---|---|
| C1-001 | `src/async_computations/async_cleanup_test.mbt` | `run_c2_r1_retention_contract_on_driver` | 302–1136 | 302–1138 | 14 |
| C1-002 | `src/async_computations/async_cleanup_test.mbt` | `cleanup_async_tasks terminal-only cleanup, active-state fail-fast, anti-stale-resurrection partition protection, and post-delivery cleanup across all 4 scopes on SQLite & real PostgreSQL` | 1138–1271 | 1140–1273 | 2 |
| C1-003 | `src/async_computations/async_cleanup_test.mbt` | `run_c2_r2_isolation_contract_on_driver` | 1311–1758 | 1313–1761 | 2 |
| C1-004 | `src/async_computations/async_concurrency_and_retry_test.mbt` | `run_c2_p2_retry_contract_on_driver` | 870–1321 | 870–1322 | 1 |
| C1-005 | `src/async_computations/async_concurrency_and_retry_test.mbt` | `handle_async_return retryable framework transaction (RequireSerializableRetry automatic SERIALIZABLE upgrade, conflict auto-retry & exhaustion, and genuine PG SSI 40001 concurrent retry convergence) on SQLite and PG` | 1323–1720 | 1324–1728 | 3 |
| C1-006 | `src/async_computations/async_freshness_and_orphan_test.mbt` | `run_c1_s4_freshness_and_invalidation_decoupling` | 1–1147 | 1–1147 | 33 |
| C1-007 | `src/async_computations/async_fuzz_test.mbt` | `run_async_fuzz_seed` | 849–1790 | 849–1790 | 3 |
| C1-008 | `src/async_computations/async_hygiene_compat_test.mbt` | `run_c3_z3_coexistence_contract` | 588–812 | 607–831 | 1 |
| C1-009 | `src/async_computations/async_hygiene_compat_test.mbt` | `run_c3_z3_multi_instance_isolation_and_guards` | 885–1082 | 904–1101 | 2 |
| C1-010 | `src/async_computations/async_lifecycle_test.mbt` | `run_c1_s1_property_lifecycle` | 459–931 | 459–931 | 16 |
| C1-011 | `src/async_computations/async_lifecycle_test.mbt` | `run_c1_s2_global_lifecycle` | 944–1220 | 944–1220 | 9 |
| C1-012 | `src/async_computations/async_lifecycle_test.mbt` | `run_c1_s3_entity_and_relation_lifecycle` | 1233–1778 | 1233–1778 | 16 |
| C1-013 | `src/async_computations/atomic_baseline_dispatch_in_business_transaction_test.mbt` | `run_atomic_baseline_dispatch_suite` | 新增 | 123–381 | 2 |
| C1-014 | `src/async_computations/external_process_rollback_wbtest.mbt` | `drain_due_triggers honors optional max_chain_depth parameter symmetrically with settle_external_process` | 432–535 | 432–535 | 1 |
| C1-015 | `src/async_computations/external_process_test.mbt` | `run_c03_no_state_empty_patch_plan_and_pii_suite` | 1833–2258 | 1847–2276 | 8 |
| C1-016 | `src/async_computations/external_process_test.mbt` | `run_c03_rollback_and_savepoint_suite` | 2273–2451 | 2291–2475 | 1 |
| C1-017 | `src/async_computations/external_process_test.mbt` | `run_c03_multi_proc_and_edge_cases_suite` | 2466–2741 | 2490–2768 | 3 |
| C1-018 | `src/async_computations/external_process_test.mbt` | `run_c03_bug_m03_01_dynamic_on_started_suite` | 2932–3587 | 2959–3619 | 4 |
| C1-019 | `src/async_computations/outbox_test.mbt` | `run_outbox_capture_and_rollback_suite` | 429–674 | 429–674 | 5 |
| C1-020 | `src/async_computations/outbox_test.mbt` | `OutboxEngine requires_full_old_record=false preserves PlanDriven blind set-updates (zero pre-SELECT) on SQLite and PostgreSQL` | 722–831 | 722–831 | 7 |
| C1-021 | `src/async_computations/outbox_test.mbt` | `run_outbox_consumer_lifecycle_suite` | 868–1161 | 868–1161 | 4 |
| C1-022 | `src/async_computations/outbox_test.mbt` | `Real PostgreSQL multi-connection FOR UPDATE SKIP LOCKED zero-duplicate claim and expired-lease race` | 1176–1347 | 1176–1347 | 2 |
| C1-023 | `src/async_computations/outbox_test.mbt` | `run_pii_erasure_and_pseudonymize_suite` | 1444–1661 | 1444–1661 | 8 |
| C1-024 | `src/async_computations/outbox_test.mbt` | `run_multihop_pii_outbox_suite` | 1771–1901 | 1771–1901 | 6 |
| C1-025 | `src/async_computations/scheduled_trigger_test.mbt` | `run_c02_01_ddl_status_and_plan_driven_suite` | 818–1008 | 828–1018 | 1 |
| C1-026 | `src/async_computations/scheduled_trigger_test.mbt` | `run_c02_02_tx_lifecycle_redaction_and_rollback_suite` | 1010–1253 | 1020–1263 | 4 |
| C1-027 | `src/async_computations/scheduled_trigger_test.mbt` | `run_c02_03_drain_patches_propagation_stale_fence_and_maintenance_suite` | 1255–1488 | 1265–1498 | 4 |
| C1-028 | `src/async_computations/scheduled_trigger_test.mbt` | `run_c02_04_target_interaction_and_event_source_suite` | 1490–1731 | 1500–1741 | 3 |
| C1-029 | `src/async_computations/scheduled_trigger_test.mbt` | `run_c02_05_realtime_dual_clock_paths_suite` | 1733–1965 | 1743–1975 | 4 |
| C1-030 | `src/async_computations/scheduled_trigger_test.mbt` | `run_c02_06_concurrent_drain_suite` | 1967–2209 | 1977–2219 | 3 |
| C1-031 | `src/async_computations/scheduled_trigger_test.mbt` | `run_c02_adversarial_recurring_and_edge_suite` | 2278–2505 | 2288–2515 | 3 |
| C1-032 | `src/async_computations/scheduled_trigger_test.mbt` | `run_c02_bug_m02_01_combined_dispatch_retry_suite` | 2520–2810 | 2530–2820 | 2 |
| C1-033 | `src/async_computations/scheduled_trigger_test.mbt` | `run_c02_bug_m02_03_relation_match_exp_suite` | 2812–2991 | 2822–3001 | 8 |
| C1-034 | `src/async_computations/scheduled_trigger_test.mbt` | `run_c02_bug_m02_04_related_entity_dispatch_suite` | 3341–3630 | 3363–3652 | 2 |
| C1-035 | `src/async_computations/scheduled_trigger_test.mbt` | `run_c02_bug_m02_05_external_cancel_no_resurrection_suite` | 3704–3980 | 3726–4002 | 7 |
| C1-036 | `src/async_computations/scheduled_trigger_test.mbt` | `run_c02_bug_m02_06_progress_isolation_suite` | 4072–4780 | 4094–4802 | 13 |
| C1-037 | `src/async_computations/v212_outbox_enter_match_test.mbt` | `run_v212_direct_composite_enter_match_suite` | 27–166 | 27–166 | 8 |
| C1-038 | `src/async_computations/v212_outbox_enter_match_test.mbt` | `run_v212_ep_settle_and_pii_pseudonymize_suite` | 168–384 | 168–384 | 3 |
| C1-039 | `src/async_computations/v21_bt_hooks_and_atomic_baseline_test.mbt` | `run_atomic_baseline_suite` | 646–1077 | 646–891 | 2 |
| C1-040 | `src/async_computations/v21_managed_worker_and_multi_topic_test.mbt` | `run_multi_topic_sql_interception_suite` | 415–606 | 415–608 | 2 |
| C1-041 | `src/async_computations/v21_managed_worker_and_multi_topic_test.mbt` | `run_managed_worker_closure_and_ep_suite` | 608–869 | 610–871 | 4 |
| C1-042 | `src/async_computations/v21_managed_worker_and_multi_topic_test.mbt` | `ManagedWorker poll_triggers_once deterministic mutex and error lock release (SQLite)` | 929–1053 | 931–1055 | 1 |
| C1-043 | `src/async_computations/v21_managed_worker_and_multi_topic_test.mbt` | `ManagedWorker poll_triggers_once PG Advisory Lock dual-pool deterministic mutex and error release` | 1055–1167 | 1057–1169 | 1 |
| C1-044 | `src/async_computations/v21_outbox_concurrency_test.mbt` | `end-to-end PG READ COMMITTED with attached _Outbox_: concurrent claim and delete have zero Lost Update` | 1–260 | 1–263 | 2 |
| C1-045 | `src/async_computations/v21_scheduled_trigger_defer_and_internal_test.mbt` | `run_v21_scheduled_trigger_defer_and_internal_suite` | 1–559 | 1–559 | 4 |
| C1-046 | `src/async_computations/v21_secret_pii_channels_test.mbt` | `run_secret_pii_outbox_and_trigger_channels_test` | 1–252 | 1–252 | 1 |
| C1-047 | `src/async_computations/v2_managed_effects_pg_concurrency_test.mbt` | `v2_managed_effects_pg_concurrency_test: zombie fence, duplicate settle, timeout vs settle, SKIP LOCKED claim & RSM cancel races on real PostgreSQL` | 1–638 | 1–646 | 5 |
| C1-048 | `src/chained_external_process_test.mbt` | `run_chained_external_process_in_same_tx_suite` | 4–375 | 4–375 | 4 |
| C1-049 | `src/chained_external_process_test.mbt` | `run_chained_external_process_depth_guard_suite` | 390–639 | 390–639 | 1 |
| C1-050 | `src/computations/agg_differential_oracle_test.mbt` | `run_c10_d_c8_01_and_n04_1_scenario` | 362–883 | 381–902 | 3 |
| C1-051 | `src/computations/agg_differential_oracle_test.mbt` | `run_c10_n04_2_local_json_scenario` | 2915–3279 | 2934–3298 | 9 |
| C1-052 | `src/computations/agg_differential_oracle_test.mbt` | `run_c10_d_c8_02_unbound_relations_scenario` | 3281–3862 | 3300–3881 | 18 |
| C1-053 | `src/computations/bool_agg_contract_test.mbt` | `run_c1_a4_core_scenario` | 354–1346 | 354–1371 | 30 |
| C1-054 | `src/computations/bool_agg_contract_test.mbt` | `run_c1_a4_advanced_scenario` | 1804–2549 | 1829–2609 | 27 |
| C1-055 | `src/computations/bool_agg_contract_test.mbt` | `run_c1_a4_d_c4_01_dual_update_scenario` | 2891–3911 | 2951–3981 | 14 |
| C1-056 | `src/computations/bool_agg_contract_test.mbt` | `run_c1_a4_d_c6_01_self_inline_host_scenario` | 4084–4598 | 4154–4670 | 18 |
| C1-057 | `src/computations/bool_agg_contract_test.mbt` | `run_c1_a4_d_c6_02_in_null_3vl_scenario` | 4600–5000 | 4672–5078 | 7 |
| C1-058 | `src/computations/bool_agg_contract_test.mbt` | `run_c1_a4_d_c7_01_nested_match_ops_scenario` | 5029–6400 | 5107–6515 | 30 |
| C1-059 | `src/computations/computation_generative_fuzz_test.mbt` | `run_data_fuzz_seed` | 2443–3039 | 2454–3054 | 18 |
| C1-060 | `src/computations/computations_test.mbt` | `Global Count auto-assembled via registry: unfiltered, 3VL filtered, skip, and rollback zero-drift` | 187–492 | 194–499 | 10 |
| C1-061 | `src/computations/computations_test.mbt` | `Property Count on ManyToOne and OneToMany inline FK relations: incremental CRUD, FK rebind, unlink, and rollback` | 494–890 | 501–897 | 11 |
| C1-062 | `src/computations/computations_test.mbt` | `Property Count on ManyToMany join-table relations: incremental links, target filter, symmetric friends, and cascade cleanup` | 892–1175 | 899–1182 | 12 |
| C1-063 | `src/computations/computations_test.mbt` | `Count nested relation filter and custom callback fall back to FullRecompute cleanly` | 1177–1300 | 1184–1307 | 5 |
| C1-064 | `src/computations/computations_test.mbt` | `StateMachine property lifecycle: initialization, multi-step flow, illegal transition rejection, no double-step, and rollback` | 1302–1839 | 1309–1846 | 1 |
| C1-065 | `src/computations/computations_test.mbt` | `StateMachine trigger_keys, compute_value, compute_target, and Global StateMachine` | 1841–2050 | 1848–2057 | 3 |
| C1-066 | `src/computations/computations_test.mbt` | `Same-transaction host+child creation avoids double counting and StateMachine routes distinct target_id_paths on one event` | 2052–2255 | 2059–2262 | 1 |
| C1-067 | `src/computations/computations_test.mbt` | `StateMachine declared before sibling derived Count builds topological edge and transitions` | 2257–2393 | 2264–2400 | 3 |
| C1-068 | `src/computations/computations_test.mbt` | `Global Count with ManyToMany nested filter tracks join-table link mutations` | 2395–2490 | 2402–2497 | 6 |
| C1-069 | `src/computations/computations_test.mbt` | `Global Count with OneToMany inverse nested filter tracks child FK bind and rebind` | 2492–2611 | 2499–2618 | 8 |
| C1-070 | `src/computations/computations_test.mbt` | `Self-referencing InlineFkHost Property Count and nested Global Count` | 2613–2778 | 2620–2785 | 3 |
| C1-071 | `src/computations/event_computation_generative_fuzz_test.mbt` | `run_event_fuzz_seed` | 1712–2142 | 1712–2142 | 8 |
| C1-072 | `src/computations/numeric_agg_contract_test.mbt` | `verify_q04_c1_a1_count_suite` | 312–816 | 312–831 | 17 |
| C1-073 | `src/computations/numeric_agg_contract_test.mbt` | `verify_q04_c1_a2_summation_suite` | 1052–1643 | 1067–1658 | 22 |
| C1-074 | `src/computations/numeric_agg_contract_test.mbt` | `verify_q04_c1_a3_average_suite` | 1783–2243 | 1798–2258 | 22 |
| C1-075 | `src/computations/numeric_agg_contract_test.mbt` | `verify_join_table_filter_regression` | 2597–3213 | 2612–3245 | 31 |
| C1-076 | `src/computations/numeric_agg_contract_test.mbt` | `verify_int_target_fractional_sum_regression` | 3215–3575 | 3247–3612 | 9 |
| C1-077 | `src/computations/numeric_agg_contract_test.mbt` | `verify_d_c2_01_colliding_view_fields` | 3867–4277 | 3904–4320 | 17 |
| C1-078 | `src/computations/realtime_dict_custom_contract_test.mbt` | `verify_q04_c1_r1_realtime_suite` | 60–590 | 60–591 | 8 |
| C1-079 | `src/computations/realtime_dict_custom_contract_test.mbt` | `verify_q04_c1_d1_dict_and_custom_suite` | 606–1689 | 607–1690 | 10 |
| C1-080 | `src/computations/realtime_dict_custom_contract_test.mbt` | `verify_d_c11_realtime_regressions` | 1705–2164 | 1706–2165 | 18 |
| C1-081 | `src/computations/realtime_dict_custom_contract_test.mbt` | `verify_d_c11_deps_and_custom_regressions` | 2180–3141 | 2181–3142 | 35 |
| C1-082 | `src/computations/realtime_dict_custom_contract_test.mbt` | `verify_d_c12_01_qualified_property_dep_lifecycle` | 3170–3834 | 3171–3835 | 26 |
| C1-083 | `src/computations/realtime_dict_custom_contract_test.mbt` | `verify_d_c12_01_qualified_property_dep_acyclicity` | 3836–4099 | 3837–4100 | 8 |
| C1-084 | `src/computations/scoped_sequence_contract_test.mbt` | `ScopedSequence real PostgreSQL multi-connection concurrency (brand-new/seeded/hot/rollback/multi-scope/SERIALIZABLE) + Custom EventBased & 12/12 registry on PostgreSQL` | 1904–2336 | 1964–2396 | 6 |
| C1-085 | `src/computations/scoped_sequence_contract_test.mbt` | `verify_scoped_sequence_and_custom_reference_sweep` | 2338–2539 | 2398–2625 | 2 |
| C1-086 | `src/computations/scoped_sequence_contract_test.mbt` | `verify_d_c14_02_custom_use_last_value_clamp` | 2555–3201 | 2641–3288 | 6 |
| C1-087 | `src/computations/scoped_sequence_host_boundary_test.mbt` | `verify_r1_allowed_host_reference_sweeper` | 2719–3258 | 2772–3330 | 4 |
| C1-088 | `src/computations/state_machine_4d_routing_test.mbt` | `200+ real StateMachineHandles achieve strict O(actual subscribers) interaction routing` | 1–247 | 1–247 | 1 |
| C1-089 | `src/computations/state_machine_4d_routing_test.mbt` | `200+ real StateMachineHandles field-level Update routing + mixed Create/Update trigger_keys` | 249–435 | 249–435 | 4 |
| C1-090 | `src/computations/state_machine_contract_test.mbt` | `verify_q04_c2_s1_state_machine_suite` | 6–1371 | 6–1389 | 17 |
| C1-091 | `src/computations/state_machine_contract_test.mbt` | `verify_q04_c2_s2_entity_relation_state_machine_suite` | 1387–2038 | 1405–2056 | 2 |
| C1-092 | `src/computations/state_machine_contract_test.mbt` | `verify_state_machine_reference_sweep` | 2054–2357 | 2072–2388 | 1 |
| C1-093 | `src/computations/state_machine_contract_test.mbt` | `verify_d_c14_01_relation_endpoint_trigger_match` | 2373–3090 | 2404–3124 | 14 |
| C1-094 | `src/computations/transform_contract_test.mbt` | `run_transform_data_track_reference_sweep` | 1107–1709 | 1116–1721 | 6 |
| C1-095 | `src/computations/transform_contract_test.mbt` | `verify_q04_c2_t2_event_track_suite` | 1725–2372 | 1737–2386 | 10 |
| C1-096 | `src/computations/transform_contract_test.mbt` | `verify_d_c11_transform_regressions` | 2388–3256 | 2402–3270 | 40 |
| C1-097 | `src/computations/v211_transfer_cas_guard_test.mbt` | `run_transfer_cas_guard_matrix` | 6–482 | 6–482 | 3 |
| C1-098 | `src/computations/v211_transfer_cas_guard_test.mbt` | `run_multi_edge_ambiguity_and_precedence_case` | 484–1015 | 484–1016 | 8 |
| C1-099 | `src/computations/v21_ivm_auto_host_and_rsm_cas_test.mbt` | `run_v21_def_init_case` | 19–341 | 19–341 | 5 |
| C1-100 | `src/computations/v21_ivm_auto_host_and_rsm_cas_test.mbt` | `run_v21_rsm_cas_guard_case` | 1109–1438 | 1109–1438 | 3 |
| C1-101 | `src/computations/v21_mealy_rsm_and_atomic_init_test.mbt` | `Postgres concurrent multi-source CAS & self-loop row lock (zero lost update)` | 477–657 | 477–657 | 5 |
| C1-102 | `src/computations/v21_mealy_rsm_and_atomic_init_test.mbt` | `run_field_ref_e2e_case` | 1142–1312 | 1144–1314 | 4 |
| C1-103 | `src/computations/v21_mealy_rsm_and_atomic_init_test.mbt` | `run_real_db_not_null_ddl_parity_case` | 1695–2103 | 1697–2109 | 9 |
| C1-104 | `src/computations/v2_bool_agg_dual_counter_test.mbt` | `run_bool_agg_witness_loss_probe` | 262–714 | 262–714 | 26 |
| C1-105 | `src/computations/v2_bool_agg_dual_counter_test.mbt` | `bool_agg persisted dual counters survive concurrent PostgreSQL ReadCommitted updates via FOR UPDATE` | 732–874 | 732–874 | 4 |
| C1-106 | `src/computations/v2_extremum_contract_test.mbt` | `run_v2_extremum_spy_suite` | 299–808 | 299–808 | 31 |
| C1-107 | `src/computations/v2_extremum_contract_test.mbt` | `run_v2_extremum_bindings_and_types_suite` | 826–1292 | 826–1308 | 14 |
| C1-108 | `src/computations/v2_extremum_contract_test.mbt` | `run_v2_extremum_oracle_seed` | 1497–1937 | 1513–1955 | 10 |
| C1-109 | `src/computations/v2_extremum_contract_test.mbt` | `v2 Extremum: bad-truth injection self-check (stale delete, spurious non-winner SELECT, Decimal Double truncation)` | 1960–2100 | 1978–2118 | 4 |
| C1-110 | `src/computations/v2_keyed_groupby_contract_test.mbt` | `run_v2_leaf_pushdown_and_r03_suite` | 375–601 | 375–605 | 9 |
| C1-111 | `src/computations/v2_keyed_groupby_contract_test.mbt` | `run_v2_r03_dynamic_downstream_suite` | 603–657 | 607–661 | 5 |
| C1-112 | `src/computations/v2_keyed_groupby_contract_test.mbt` | `run_v2_keyed_groupby_all_six_and_oracle_suite` | 659–1235 | 663–1241 | 14 |
| C1-113 | `src/computations/v2_keyed_groupby_contract_test.mbt` | `v2: binding-aware factory, JoinKeySpec::RelationPath (FromSource & FromTarget), and legacy compatibility` | 1237–1395 | 1243–1401 | 5 |
| C1-114 | `src/computations/v2_keyed_groupby_contract_test.mbt` | `v2: bad-truth injection self-check (oracle & SQL spy discrimination)` | 1427–1586 | 1433–1592 | 8 |
| C1-115 | `src/computations/v2_keyed_groupby_contract_test.mbt` | `v2: adversarial edge cases (inline join_key, fine-scale decimal shadow, decimal BoolExp filter, self-equijoin)` | 1588–1806 | 1594–1812 | 11 |
| C1-116 | `src/computations/v2_keyed_projection_contract_test.mbt` | `run_v2_kp_entity_spy_contract` | 609–915 | 620–928 | 14 |
| C1-117 | `src/computations/v2_keyed_projection_contract_test.mbt` | `run_v2_kp_relation_deps_and_cascade_contract` | 1188–1493 | 1201–1525 | 9 |
| C1-118 | `src/computations/v2_keyed_projection_contract_test.mbt` | `run_v2_kp_oracle_seed` | 1926–2235 | 1958–2276 | 7 |
| C1-119 | `src/computations/v2_keyed_projection_contract_test.mbt` | `v2 KeyedProjection: bad-truth injection self-check (multiplicity drop, PK id change, Decimal Double truncation)` | 2259–2388 | 2300–2429 | 3 |
| C1-120 | `src/computations/v2_keyed_projection_contract_test.mbt` | `run_v2_kp_adversarial_edge_cases` | 2390–2781 | 2431–2826 | 12 |
| C1-121 | `src/computations/v2_lookup_contract_test.mbt` | `run_v2_lookup_spy_suite` | 283–856 | 283–856 | 26 |
| C1-122 | `src/computations/v2_lookup_contract_test.mbt` | `run_v2_lookup_topology_matrix` | 1174–1647 | 1174–1647 | 36 |
| C1-123 | `src/computations/v2_lookup_contract_test.mbt` | `run_v2_lookup_cascade_suite` | 1789–1906 | 1789–1906 | 8 |
| C1-124 | `src/computations/v2_lookup_contract_test.mbt` | `run_v2_lookup_oracle_seed` | 2450–2725 | 2450–2728 | 12 |
| C1-125 | `src/computations/v2_lookup_contract_test.mbt` | `v2 Lookup: bad-truth injection self-check (stale field bleed, historical target spurious UPDATE, Decimal Double truncation)` | 2748–2891 | 2751–2894 | 4 |
| C1-126 | `src/computations/v2_lookup_contract_test.mbt` | `v2 Lookup: Controller::dispatch consolidated single RecordPatch event, Pass 5 host(ptr_key) index & Pass 6 ReadCommitted (SQLite & Postgres)` | 2893–3065 | 2896–3068 | 3 |
| C1-127 | `src/computations/v2_pg_concurrency_stress_test.mbt` | `v2 PG READ COMMITTED dual-connection concurrency [1/5]: Lookup pointer-switch vs target-update cross-contention` | 31–420 | 31–420 | 4 |
| C1-128 | `src/computations/v2_pg_concurrency_stress_test.mbt` | `v2 PG READ COMMITTED dual-connection concurrency [2/5]: Max extremum-delete vs new-extremum-insert cross-contention` | 422–688 | 422–688 | 3 |
| C1-129 | `src/computations/v2_pg_concurrency_stress_test.mbt` | `v2 PG READ COMMITTED dual-connection concurrency [3/5]: KeyedProjection same-natural-key confluence, multiplicity safety & delete-vs-insert race` | 690–1098 | 690–1098 | 3 |
| C1-130 | `src/computations/v2_pg_concurrency_stress_test.mbt` | `v2 PG READ COMMITTED dual-connection concurrency [4/5]: RecordStateMachine CAS / version / fence contention` | 1100–1610 | 1100–1610 | 4 |
| C1-131 | `src/computations/v2_pg_concurrency_stress_test.mbt` | `v2 PG READ COMMITTED dual-connection concurrency [5/5]: reserve_sequence_range multi-task zero-overlap & seamless union` | 1612–1762 | 1612–1762 | 1 |
| C1-132 | `src/computations/v2_pg_concurrency_stress_test.mbt` | `v2 PG READ COMMITTED dual-connection concurrency [7/7]: Global & Relation-host Every/Any/Average dual-counter lock zero drift` | 2079–2542 | 2082–2548 | 17 |
| C1-133 | `src/computations/v2_record_state_machine_contract_test.mbt` | `v2 RecordStateMachine: factory registration, Properties + single Property mounts, and legacy StateMachine compatibility (SQLite + PG)` | 38–312 | 38–312 | 3 |
| C1-134 | `src/computations/v2_record_state_machine_contract_test.mbt` | `v2 RecordStateMachine: all FieldPatchExpr & ScalarExpr variants + exact 18-digit Decimal(18, 6) + NowMs (SQLite + PG)` | 314–688 | 314–688 | 3 |
| C1-135 | `src/computations/v2_record_state_machine_contract_test.mbt` | `v2 RecordStateMachine: single target resolution, compute_patch_name, and strict allowed_properties / read-only fence_property guards (SQLite + PG)` | 690–988 | 690–988 | 3 |
| C1-136 | `src/computations/v2_record_state_machine_contract_test.mbt` | `v2 RecordStateMachine: conflict classification matrix, FailWithConflict vs IgnoreStale, rollback, and ambiguity (SQLite + PG)` | 990–1374 | 990–1383 | 2 |
| C1-137 | `src/computations/v2_record_state_machine_contract_test.mbt` | `v2 RecordStateMachine: Relation host JoinTable multi-column CAS & conflict classification (SQLite + PG)` | 1376–1640 | 1385–1651 | 3 |
| C1-138 | `src/computations/v2_record_state_machine_contract_test.mbt` | `v2 RecordStateMachine: CompSqlSpyDriver single UPDATE, single Update event, zero Torn Rows, downstream cascade, and 4D routing (SQLite + PG)` | 1642–1958 | 1653–1969 | 3 |
| C1-139 | `src/computations/v2_record_state_machine_contract_test.mbt` | `v2 RecordStateMachine: independent reference state machine oracle + 3-fault bad-truth injection self-check (SQLite + PG)` | 2050–2439 | 2061–2459 | 4 |
| C1-140 | `src/computations/v2_record_state_machine_contract_test.mbt` | `v2 RecordStateMachine: domain Update trigger_keys, Delete old_record.*, and upstream Lookup DAG ordering (SQLite + PG)` | 2441–2679 | 2461–2699 | 7 |
| C1-141 | `src/computations/v2_record_state_machine_fuzz_test.mbt` | `run_v2_rsm_fuzz_seed` | 953–1486 | 953–1486 | 5 |
| C1-142 | `src/computations/v2_relational_ivm_generative_fuzz_test.mbt` | `run_v2_ivm_fuzz_seed` | 1625–2074 | 1629–2078 | 18 |
| C1-143 | `src/computations/v2_routing_and_realtime_perf_test.mbt` | `realtime_broadcast_recompute_scans_due_hosts` | 264–402 | 264–402 | 3 |
| C1-144 | `src/computations/v2_sequence_range_and_realtime_timer_test.mbt` | `verify_m032_scoped_sequence_range_suite` | 291–1029 | 295–1041 | 16 |
| C1-145 | `src/computations/v2_sequence_range_and_realtime_timer_test.mbt` | `ScopedSequence reserve_sequence_range PG READ COMMITTED dual-connection concurrent zero-overlap` | 1044–1149 | 1056–1161 | 1 |
| C1-146 | `src/computations/v2_sequence_range_and_realtime_timer_test.mbt` | `verify_m032_realtime_schedule_timer_suite` | 1151–1665 | 1163–1678 | 9 |
| C1-147 | `src/computations/v2_sequence_range_and_realtime_timer_test.mbt` | `verify_m032_realtime_no_hook_compat` | 1667–1746 | 1680–1759 | 1 |
| C1-148 | `src/dedicated_event_entity_erase_test.mbt` | `dee_run` | 75–107 | 75–107 | 1 |
| C1-149 | `src/dedicated_event_entity_erase_test.mbt` | `dee_tail_run` | 161–196 | 161–196 | 1 |
| C1-150 | `src/dedicated_event_entity_erase_test.mbt` | `dee_pii_seed` | 293–309 | 293–309 | 1 |
| C1-151 | `src/event_folded_erase_test.mbt` | `efe_seed` | 476–490 | 476–490 | 2 |
| C1-152 | `src/event_folded_erase_test.mbt` | `efe_view_run` | 938–1017 | 938–1017 | 1 |
| C1-153 | `src/explicit_record_id_facade_test.mbt` | `run_explicit_record_id_e2e` | 180–372 | 180–372 | 5 |
| C1-154 | `src/external_process_coownership_facade_test.mbt` | `run_external_process_coownership_facade_case` | 6–289 | 6–289 | 1 |
| C1-155 | `src/facade_test.mbt` | `top-level @axiom facade exercises all 7 subpackages end-to-end` | 1–907 | 1–911 | 4 |
| C1-156 | `src/facade_test.mbt` | `@axiom root facade re-exports complete v2 Open Schema, CompiledSchemaPlan, and runtime contracts` | 926–1184 | 930–1189 | 1 |
| C1-157 | `src/facade_test.mbt` | `top-level @axiom facade re-exports v2 physical-layer, pushdown, and compliance contracts` | 1186–1328 | 1191–1340 | 1 |
| C1-158 | `src/facade_test.mbt` | `top-level ManagedRuntime factory, DistanceMetric alias, Property::bytes, and ScopedSequenceInitializer::new ergonomics` | 1330–1549 | 1342–1561 | 3 |
| C1-159 | `src/facade_test.mbt` | `top-level @axiom facade covers TransferCasGuard compilation, runtime CAS, and manifest` | 2059–2505 | 2075–2521 | 1 |
| C1-160 | `src/filtered_views_cascade_test.mbt` | `verify_f3_defect_c3_04_count_all_bindings` | 1136–1330 | 1136–1330 | 10 |
| C1-161 | `src/full_stack_parity_e2e_test.mbt` | `run_fulfillment_parity_scenario` | 948–2237 | 948–2237 | 11 |
| C1-162 | `src/handler_closure_facade_test.mbt` | `run_handler_closure_facade_e2e` | 1–98 | 1–98 | 1 |
| C1-163 | `src/interaction_event_row_erasure_effects_test.mbt` | `iee_seed_events` | 365–380 | 365–380 | 1 |
| C1-164 | `src/interaction_event_row_erasure_effects_test.mbt` | `iee_seed_fact_twins` | 382–400 | 382–400 | 1 |
| C1-165 | `src/interaction_event_row_erasure_effects_test.mbt` | `iee_unmatched_run` | 698–822 | 698–822 | 1 |
| C1-166 | `src/merged_and_downstream_freeze_test.mbt` | `verify_c6_view_reentry_regressions_suite` | 1829–2208 | 1843–2224 | 16 |
| C1-167 | `src/merged_default_precedence_test.mbt` | `mdp_entity_case` | 38–75 | 38–75 | 2 |
| C1-168 | `src/merged_default_precedence_test.mbt` | `mdp_relation_case` | 77–155 | 77–155 | 3 |
| C1-169 | `src/mesh_reference_archetype_test.mbt` | `Mesh 6-module archetype Loops 1-2 + PG dual-connection subtree lock & RecordStateMachine CAS` | 2952–3282 | 2954–3288 | 3 |
| C1-170 | `src/migration/diff_contract_wbtest.mbt` | `run_c1_d1_suite` | 264–2212 | 264–2216 | 9 |
| C1-171 | `src/migration/diff_contract_wbtest.mbt` | `run_c1_d2_suite` | 2214–3416 | 2218–3420 | 11 |
| C1-172 | `src/migration/execution_contract_wbtest.mbt` | `run_e1_drop_empty_table_with_non_null_on_driver` | 1034–1093 | 1048–1110 | 1 |
| C1-173 | `src/migration/execution_contract_wbtest.mbt` | `run_e1_entity_identity_on_conflict_recompute_on_driver` | 1095–1344 | 1112–1364 | 4 |
| C1-174 | `src/migration/execution_contract_wbtest.mbt` | `dual-dialect structural DDL, managed constraint reconciliation, SQLite NonNull DialectCapability & twin equivalence on SQLite and real PostgreSQL` | 1346–1533 | 1366–1556 | 3 |
| C1-175 | `src/migration/execution_contract_wbtest.mbt` | `run_e2_backfill_and_filtered_on_driver` | 2300–2585 | 2323–2614 | 10 |
| C1-176 | `src/migration/execution_contract_wbtest.mbt` | `run_e2_transform_and_takeover_on_driver` | 2587–2846 | 2616–2875 | 8 |
| C1-177 | `src/migration/execution_contract_wbtest.mbt` | `run_e2_scoped_sequence_on_driver` | 2848–3093 | 2877–3125 | 13 |
| C1-178 | `src/migration/execution_contract_wbtest.mbt` | `run_e2_async_invalidation_on_driver` | 3095–3282 | 3127–3314 | 2 |
| C1-179 | `src/migration/execution_contract_wbtest.mbt` | `run_e2_like_wildcard_cache_isolation_on_driver` | 3284–3410 | 3316–3442 | 4 |
| C1-180 | `src/migration/execution_contract_wbtest.mbt` | `run_e2_async_lifecycle_transitions_on_driver` | 3412–3742 | 3444–3774 | 4 |
| C1-181 | `src/migration/kill_resume_contract_wbtest.mbt` | `k1_seed_v1_database` | 697–806 | 697–806 | 8 |
| C1-182 | `src/migration/kill_resume_contract_wbtest.mbt` | `k1_verify_post_resume_attach_and_live_writes` | 1106–1212 | 1107–1213 | 6 |
| C1-183 | `src/migration/kill_resume_contract_wbtest.mbt` | `k1_build_fresh_install_v2_twin_snapshot` | 1214–1324 | 1215–1325 | 8 |
| C1-184 | `src/migration/kill_resume_contract_wbtest.mbt` | `run_k1_suite_on_backend` | 1326–2091 | 1327–2092 | 1 |
| C1-185 | `src/migration/migration_destructive_fuzz_wbtest.mbt` | `run_v2_destructive_variant` | 1730–3043 | 1736–3049 | 8 |
| C1-186 | `src/migration/migration_generative_fuzz_wbtest.mbt` | `run_v2_modular_generative_fuzz_seed` | 2308–3587 | 2311–3590 | 9 |
| C1-187 | `src/migration/migration_qualification_wbtest.mbt` | `q1_run_qualification_on_backend` | 46–300 | 46–300 | 1 |
| C1-188 | `src/migration/public_api_test.mbt` | `migration public API black-box lifecycle (V1->V2)` | 1–126 | 1–126 | 1 |
| C1-189 | `src/migration/setup_acceptance_contract_wbtest.mbt` | `run_setup_acceptance_suite` | 178–986 | 178–986 | 1 |
| C1-190 | `src/migration/state_machine_and_audit_contract_wbtest.mbt` | `run_c2_e3_suite` | 421–1280 | 421–1280 | 23 |
| C1-191 | `src/migration/state_machine_and_audit_contract_wbtest.mbt` | `run_c2_e3_def_c7_02_regressions` | 1282–2145 | 1282–2145 | 17 |
| C1-192 | `src/migration/state_machine_and_audit_contract_wbtest.mbt` | `run_c2_e4_suite` | 2192–3518 | 2192–3518 | 27 |
| C1-193 | `src/migration/state_machine_and_audit_contract_wbtest.mbt` | `run_c2_e4_def_c7_01_regressions` | 3520–4116 | 3520–4116 | 18 |
| C1-194 | `src/migration/state_machine_and_audit_contract_wbtest.mbt` | `run_c2_e3_def_c8_01_regressions` | 4118–4790 | 4118–4790 | 15 |
| C1-195 | `src/migration/state_machine_and_audit_contract_wbtest.mbt` | `run_c2_e4_def_c8_02_regressions` | 4792–5526 | 4792–5526 | 32 |
| C1-196 | `src/migration/state_machine_and_audit_contract_wbtest.mbt` | `run_c2_e4_def_c10_01_regressions` | 5528–6207 | 5528–6207 | 22 |
| C1-197 | `src/migration/v2_bool_agg_backfill_wbtest.mbt` | `run_bool_agg_migration_takeover_and_incremental` | 21–334 | 21–360 | 6 |
| C1-198 | `src/migration/v2_column_promotion_and_takeover_wbtest.mbt` | `PG native ALTER COLUMN TYPE lossless promotions, nullability & CheckConstraint evolution + rollback controls (real PG 18.4)` | 287–698 | 287–707 | 8 |
| C1-199 | `src/migration/v2_column_promotion_and_takeover_wbtest.mbt` | `SQLite exact fixed-point shadow table rebuild (memory + file DB), Int64::min overflow pre-check & fault-injected kill-resume` | 1221–1469 | 1235–1483 | 4 |
| C1-200 | `src/migration/v2_column_promotion_and_takeover_wbtest.mbt` | `run_c02_03_lossy_blocking_matrix` | 1471–1597 | 1485–1611 | 1 |
| C1-201 | `src/migration/v2_column_promotion_and_takeover_wbtest.mbt` | `Lossy narrowing fail-closed blocking & SQLite NonNullConstraint DialectCapability vs CheckConstraint boundary (SQLite + PG)` | 1599–1759 | 1613–1773 | 1 |
| C1-202 | `src/migration/v2_column_promotion_and_takeover_wbtest.mbt` | `run_c02_04_takeover_with_backfill_on_driver` | 2868–3508 | 2884–3524 | 35 |
| C1-203 | `src/migration/v2_column_promotion_and_takeover_wbtest.mbt` | `run_c02_05_takeover_preserve_existing_on_driver` | 3510–3893 | 3526–3915 | 17 |
| C1-204 | `src/migration/v2_column_promotion_and_takeover_wbtest.mbt` | `run_c02_06_takeover_negative_guards_on_driver` | 3895–4553 | 3917–4575 | 10 |
| C1-205 | `src/migration/v2_column_promotion_and_takeover_wbtest.mbt` | `run_def02_single_property_rsm_on_driver` | 4555–5043 | 4577–5065 | 11 |
| C1-206 | `src/migration/v2_migration_lock_contract_wbtest.mbt` | `PostgreSQL 18.4 session-pinned Advisory Lock concurrency, dry_run bypass, abnormal-exit release, disconnect auto-release & unrelated-key negative control` | 197–423 | 197–423 | 2 |
| C1-207 | `src/migration/v2_migration_lock_contract_wbtest.mbt` | `SQLite dual-layer mutex & _MigrationLock_ TTL lease: contention, heartbeat, expiry takeover, fenced owner_id release, abnormal exit & cross-dialect run.updated_at parity` | 425–887 | 425–887 | 4 |
| C1-208 | `src/migration/v2_rsm_hierarchy_and_lock_regression_wbtest.mbt` | `run_rsm_state_graph_mapping_suite` | 386–698 | 386–706 | 13 |
| C1-209 | `src/migration/v2_rsm_hierarchy_and_lock_regression_wbtest.mbt` | `run_rsm_relation_state_graph_mapping_suite` | 789–852 | 797–866 | 6 |
| C1-210 | `src/migration/v2_rsm_hierarchy_and_lock_regression_wbtest.mbt` | `run_hierarchy_match_migration_suite` | 936–1032 | 950–1046 | 6 |
| C1-211 | `src/migration/v2_rsm_hierarchy_and_lock_regression_wbtest.mbt` | `pg_max_connections_1_migration_advisory_lock avoids pool starvation and leaks zero backend connections` | 1249–1383 | 1263–1399 | 1 |
| C1-212 | `src/migration/v2_set_backfill_and_keyset_resume_wbtest.mbt` | `run_c02_07_fact_defaults_on_driver` | 481–682 | 481–682 | 11 |
| C1-213 | `src/migration/v2_set_backfill_and_keyset_resume_wbtest.mbt` | `c0207_seed_whitebox_matrix_data` | 1258–1510 | 1258–1510 | 17 |
| C1-214 | `src/migration/v2_set_backfill_and_keyset_resume_wbtest.mbt` | `run_c02_07_whitebox_matrix_on_driver` | 1512–1729 | 1512–1729 | 5 |
| C1-215 | `src/migration/v2_set_backfill_and_keyset_resume_wbtest.mbt` | `run_c02_07_fallback_safety_on_driver` | 1887–2082 | 1887–2082 | 20 |
| C1-216 | `src/migration/v2_set_backfill_and_keyset_resume_wbtest.mbt` | `run_c02_07_m2m_and_takeover_on_driver` | 2258–2446 | 2258–2446 | 13 |
| C1-217 | `src/migration/v2_set_backfill_and_keyset_resume_wbtest.mbt` | `run_c02_07_def03_large_dec_avg_on_driver` | 2500–2712 | 2500–2712 | 8 |
| C1-218 | `src/migration/v2_set_backfill_and_keyset_resume_wbtest.mbt` | `PG Average Decimal exact div_trunc on large Decimal(18,4) & high-scale Decimal(24,20)/(28,22)/(10,0) (SQLite + PG)` | 2714–3012 | 2714–3012 | 8 |
| C1-219 | `src/migration/v2_set_backfill_and_keyset_resume_wbtest.mbt` | `SQLite Decimal(hp,hs) precision overflow guard across Average, Lookup, Min, Max & LatestBy` | 3014–3409 | 3014–3409 | 8 |
| C1-220 | `src/migration/v2_set_backfill_and_keyset_resume_wbtest.mbt` | `run_c02_07_def05_lookup_jt_filtered_on_driver` | 3411–3590 | 3411–3590 | 7 |
| C1-221 | `src/migration/v2_set_backfill_and_keyset_resume_wbtest.mbt` | `c0208_seed_data` | 3853–3920 | 3853–3920 | 5 |
| C1-222 | `src/migration/v2_set_backfill_and_keyset_resume_wbtest.mbt` | `c0209_seed_jobs` | 4345–4389 | 4349–4393 | 3 |
| C1-223 | `src/migration/v2_set_backfill_and_keyset_resume_wbtest.mbt` | `run_c02_09_batched_kill_resume` | 4391–4625 | 4395–4629 | 2 |
| C1-224 | `src/migration/v2_set_backfill_and_keyset_resume_wbtest.mbt` | `run_c02_09_exact_multiple_takeover_resume` | 4726–4981 | 4730–4985 | 2 |
| C1-225 | `src/migration/v2_set_backfill_and_keyset_resume_wbtest.mbt` | `run_c02_10_atomic_guards_on_driver` | 5019–5487 | 5023–5505 | 3 |
| C1-226 | `src/now_ms_migration_rebuild_test.mbt` | `nmr_run` | 84–175 | 84–175 | 1 |
| C1-227 | `src/perceus_stress_test.mbt` | `run_perceus_v2_lifecycle_iteration` | 291–584 | 291–587 | 2 |
| C1-228 | `src/pg_retention_and_atomic_test.mbt` | `run_retention_suite_on_driver` | 241–698 | 241–698 | 17 |
| C1-229 | `src/pg_retention_and_atomic_test.mbt` | `run_real_dict_interop_on_driver` | 716–806 | 716–849 | 1 |
| C1-230 | `src/runtime/pg_business_tx_and_post_commit_test.mbt` | `run_q02_c3_r6_suite` | 1335–1698 | 1335–1698 | 1 |
| C1-231 | `src/runtime/pg_transaction_protocol_test.mbt` | `Controller.dispatch configurable isolation, conflict auto-retry with zero leaked writes/events, TransactionRetryExhausted, and real PG SERIALIZABLE write-skew convergence (>=5 rounds)` | 519–679 | 519–679 | 2 |
| C1-232 | `src/runtime/pg_transaction_protocol_test.mbt` | `AdmissionSnapshot RecordLock & MatchLock (PostgreSQL FOR UPDATE) stabilizing admission reads before conditions on SQLite & PostgreSQL` | 901–1099 | 901–1099 | 4 |
| C1-233 | `src/runtime/runtime_test.mbt` | `ComputationSourceMap Kahn sort detects cycles and executes multi-hop DAG propagation in order` | 1169–1478 | 1170–1479 | 1 |
| C1-234 | `src/runtime/runtime_test.mbt` | `Entity and Relation computation handles propagate Mutations downstream, initialize derived properties, and roll back atomically` | 2572–2799 | 2573–2800 | 1 |
| C1-235 | `src/runtime/setup_hook_and_hard_delete_test.mbt` | `SetupAcceptanceHook, SetupMode, and narrow migration accessors work backward-compatibly` | 250–334 | 250–337 | 1 |
| C1-236 | `src/runtime/setup_hook_and_hard_delete_test.mbt` | `_isDeleted_ hard-deletes entity, relation, reliance cascade, and propagates to filtered/merged views regardless of declaration order` | 336–565 | 339–568 | 9 |
| C1-237 | `src/runtime/v21_erase_subject_compliance_test.mbt` | `verify_multi_subject_bucketing_isolation` | 93–433 | 93–437 | 8 |
| C1-238 | `src/runtime/v21_erase_subject_compliance_test.mbt` | `verify_pseudonymize_rsm_and_external_process_columns` | 435–646 | 439–655 | 1 |
| C1-239 | `src/runtime/v21_erase_subject_compliance_test.mbt` | `verify_external_blob_and_context_hook_contract` | 648–978 | 657–990 | 4 |
| C1-240 | `src/runtime/v21_erase_subject_compliance_test.mbt` | `verify_external_blob_delete_error_propagates` | 980–1045 | 992–1057 | 2 |
| C1-241 | `src/runtime/v21_erase_subject_compliance_test.mbt` | `verify_action_relation_write_secret_sanitization` | 1047–1131 | 1059–1143 | 2 |
| C1-242 | `src/runtime/v21_post_commit_auto_erase_internal_test.mbt` | `run_post_commit_borrow_suite` | 114–304 | 114–304 | 1 |
| C1-243 | `src/runtime/v21_post_commit_auto_erase_internal_test.mbt` | `run_same_tx_auto_erase_and_blob_lifecycle_suite` | 306–800 | 306–801 | 1 |
| C1-244 | `src/runtime/v21_post_commit_auto_erase_internal_test.mbt` | `run_internal_visibility_suite` | 802–1095 | 803–1096 | 1 |
| C1-245 | `src/runtime/v21_schema_codec_test.mbt` | `run_runtime_codec_e2e` | 252–394 | 252–394 | 1 |
| C1-246 | `src/runtime/v21_schema_codec_test.mbt` | `run_runtime_merged_codec_dispatch_e2e` | 689–769 | 689–769 | 1 |
| C1-247 | `src/runtime/v21_vector_and_lookup_hydration_test.mbt` | `v2.1 runtime vector distance: real PG GetQueryOptions include_distance_as + DataPolicy.attribute_query + TransactionalAudit + @secret vector guard + SQLite contract` | 182–511 | 182–511 | 4 |
| C1-248 | `src/runtime/v21_vector_and_lookup_hydration_test.mbt` | `run_rt_hydrate_suite` | 592–834 | 592–834 | 4 |
| C1-249 | `src/runtime/v2_compliance_secret_pii_test.mbt` | `verify_secret_full_channel_redaction` | 478–1182 | 478–1185 | 1 |
| C1-250 | `src/runtime/v2_compliance_secret_pii_test.mbt` | `verify_erase_subject_end_to_end` | 1655–2233 | 1658–2236 | 1 |
| C1-251 | `src/runtime/v2_hierarchy_retention_audit_test.mbt` | `AdmissionSnapshot HierarchyMatch subtree lock (SQLite + PostgreSQL 18.4 concurrent FOR UPDATE serialization)` | 394–654 | 394–658 | 9 |
| C1-252 | `src/runtime/v2_hierarchy_retention_audit_test.mbt` | `Controller/ReadOnlyQuery rich queries + _InteractionEvent_.result_ids_json + TransactionalAudit.retention_ttl_ms across SQLite and PostgreSQL 18.4` | 854–1174 | 858–1178 | 3 |
| C1-253 | `src/runtime/v2_hierarchy_retention_audit_test.mbt` | `regression: TransactionalAudit(capture_result_ids=true) captures ordered IDs without leaking 'id' when omitted by DataPolicy, Fields, or Tree across SQLite and PostgreSQL 18.4` | 1176–1392 | 1180–1396 | 4 |
| C1-254 | `src/runtime/v2_hierarchy_retention_audit_test.mbt` | `dynamic_hierarchy_lock_pg_concurrency` | 1512–1810 | 1516–1814 | 1 |
| C1-255 | `src/runtime/v2_properties_and_routing_test.mbt` | `4D O(1) ComputationSourceMap interaction & field-level routing with 220 handles + legacy wildcard fallback` | 1362–1468 | 1362–1468 | 3 |
| C1-256 | `src/runtime/v2_runtime_contracts_test.mbt` | `ActionKind::Get zero-write ReadOnlyQuery, DataPolicy tightening, @secret redaction, register_action guard, and subscription/audit promotion` | 708–1075 | 708–1075 | 6 |
| C1-257 | `src/runtime/v2_runtime_contracts_test.mbt` | `ActionKind::Get AttributeQuery::Tree recursively redacts @secret across One/Many relations and multi-hop nested_nodes, plus <record>.* wildcard parity` | 1884–2161 | 1885–2162 | 9 |
| C1-258 | `src/runtime/v2_update_policy_pushdown_test.mbt` | `run_rt_policy_oracle_with_fault` | 1105–1164 | 1105–1164 | 3 |
| C1-259 | `src/v211_transfer_cas_guard_e2e_test.mbt` | `run_heterogeneous_transfer_cas_guard_e2e` | 8–565 | 8–565 | 4 |
| C1-260 | `src/v212_outbox_edge_rsm_e2e_test.mbt` | `run_v212_rsm_and_ep_outbox_edge_e2e` | 21–354 | 21–354 | 5 |
| C1-261 | `src/v21_codec_and_rich_read_facade_test.mbt` | `v2.1 facade: schema codec, idempotent replay, exists semi-join, and ManagedRuntime forwarding on SQLite` | 91–277 | 91–277 | 2 |
| C1-262 | `src/v21_codec_and_rich_read_facade_test.mbt` | `v2.1 facade: ManagedRuntime vector distance projection and HnswIterativeScan on PostgreSQL` | 279–375 | 279–375 | 2 |
| C1-263 | `src/v21_codec_and_rich_read_facade_test.mbt` | `run_facade_merged_codec_e2e` | 539–786 | 539–786 | 1 |
| C1-264 | `src/v21_erase_subject_rsm_ep_test.mbt` | `verify_e2e_rsm_ep_outbox_blob_pseudonymize` | 32–383 | 32–386 | 2 |
| C1-265 | `src/v21_mealy_rsm_facade_test.mbt` | `run_v21_mealy_facade_case` | 7–168 | 7–168 | 3 |
| C1-266 | `src/v21_post_commit_internal_defer_facade_test.mbt` | `run_v21_post_commit_internal_defer_facade_e2e` | 1–166 | 1–166 | 2 |
| C1-267 | `src/v21_related_record_lock_test.mbt` | `run_related_lock_functional_parity` | 432–762 | 432–766 | 5 |
| C1-268 | `src/v2_patch_and_rsm_contracts_test.mbt` | `run_target_lookup_key_rsm_suite` | 677–907 | 677–907 | 2 |
| C1-269 | `src/v2_patch_and_rsm_contracts_test.mbt` | `run_relation_rsm_sql_where_cas_suite` | 922–1229 | 922–1243 | 5 |
| C1-270 | `src/v2_routing_realtime_hierarchy_e2e_test.mbt` | `realtime_targeted_wakeup_no_full_scan` | 112–344 | 112–349 | 3 |
| C1-271 | `src/vertical_spine_e2e_test.mbt` | `e2e vertical spine: multi-step editorial workflow (Interaction -> Event -> StateMachine + Count) with incremental trace and compute_full equivalence` | 1184–1722 | 1187–1725 | 5 |
| C1-272 | `src/vertical_spine_e2e_test.mbt` | `e2e vertical spine: three-way single-transaction atomic rollback (condition, action, computation) and post-rollback Count zero-drift` | 1724–2077 | 1727–2080 | 3 |
| C1-273 | `src/vertical_spine_e2e_test.mbt` | `e2e vertical spine: StateMachine illegal transition rejection, non-matching trigger isolation, and duplicate trigger idempotency` | 2453–2692 | 2456–2695 | 2 |
