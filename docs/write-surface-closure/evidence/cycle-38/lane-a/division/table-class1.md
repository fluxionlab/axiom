| # | 文件 | 单元 | 基线行 | `296daad` 行 | 调用处 |
|---|---|---|---|---|---|
| C1-001 | `src/async_computations/async_cleanup_test.mbt` | `run_c2_r1_retention_contract_on_driver` | 303–1136 | 303–1138 | 14 |
| C1-002 | `src/async_computations/async_cleanup_test.mbt` | `cleanup_async_tasks terminal-only cleanup, active-state fail-fast, anti-stale-resurrection partition protection, and post-delivery cleanup across all 4 scopes on SQLite & real PostgreSQL` | 1139–1271 | 1141–1273 | 2 |
| C1-003 | `src/async_computations/async_cleanup_test.mbt` | `run_c2_r2_isolation_contract_on_driver` | 1312–1758 | 1314–1761 | 2 |
| C1-004 | `src/async_computations/async_concurrency_and_retry_test.mbt` | `run_c2_p2_retry_contract_on_driver` | 871–1321 | 871–1322 | 1 |
| C1-005 | `src/async_computations/async_concurrency_and_retry_test.mbt` | `handle_async_return retryable framework transaction (RequireSerializableRetry automatic SERIALIZABLE upgrade, conflict auto-retry & exhaustion, and genuine PG SSI 40001 concurrent retry convergence) on SQLite and PG` | 1324–1720 | 1325–1728 | 3 |
| C1-006 | `src/async_computations/async_freshness_and_orphan_test.mbt` | `run_c1_s4_freshness_and_invalidation_decoupling` | 22–1147 | 22–1147 | 33 |
| C1-007 | `src/async_computations/async_fuzz_test.mbt` | `run_async_fuzz_seed` | 850–1790 | 850–1790 | 3 |
| C1-008 | `src/async_computations/async_hygiene_compat_test.mbt` | `run_c3_z3_coexistence_contract` | 589–812 | 608–831 | 1 |
| C1-009 | `src/async_computations/async_hygiene_compat_test.mbt` | `run_c3_z3_multi_instance_isolation_and_guards` | 886–1082 | 905–1101 | 2 |
| C1-010 | `src/async_computations/async_lifecycle_test.mbt` | `run_c1_s1_property_lifecycle` | 460–931 | 460–931 | 16 |
| C1-011 | `src/async_computations/async_lifecycle_test.mbt` | `run_c1_s2_global_lifecycle` | 945–1220 | 945–1220 | 9 |
| C1-012 | `src/async_computations/async_lifecycle_test.mbt` | `run_c1_s3_entity_and_relation_lifecycle` | 1234–1778 | 1234–1778 | 16 |
| C1-013 | `src/async_computations/atomic_baseline_dispatch_in_business_transaction_test.mbt` | `run_atomic_baseline_dispatch_suite` | 新增 | 124–381 | 2 |
| C1-014 | `src/async_computations/external_process_rollback_wbtest.mbt` | `drain_due_triggers honors optional max_chain_depth parameter symmetrically with settle_external_process` | 433–535 | 433–535 | 1 |
| C1-015 | `src/async_computations/external_process_test.mbt` | `run_c03_no_state_empty_patch_plan_and_pii_suite` | 1834–2258 | 1848–2276 | 8 |
| C1-016 | `src/async_computations/external_process_test.mbt` | `run_c03_rollback_and_savepoint_suite` | 2274–2451 | 2292–2475 | 1 |
| C1-017 | `src/async_computations/external_process_test.mbt` | `run_c03_multi_proc_and_edge_cases_suite` | 2467–2741 | 2491–2768 | 3 |
| C1-018 | `src/async_computations/external_process_test.mbt` | `run_c03_bug_m03_01_dynamic_on_started_suite` | 2933–3587 | 2960–3619 | 4 |
| C1-019 | `src/async_computations/outbox_test.mbt` | `run_outbox_capture_and_rollback_suite` | 430–674 | 430–674 | 5 |
| C1-020 | `src/async_computations/outbox_test.mbt` | `OutboxEngine requires_full_old_record=false preserves PlanDriven blind set-updates (zero pre-SELECT) on SQLite and PostgreSQL` | 723–831 | 723–831 | 7 |
| C1-021 | `src/async_computations/outbox_test.mbt` | `run_outbox_consumer_lifecycle_suite` | 869–1161 | 869–1161 | 4 |
| C1-022 | `src/async_computations/outbox_test.mbt` | `Real PostgreSQL multi-connection FOR UPDATE SKIP LOCKED zero-duplicate claim and expired-lease race` | 1177–1347 | 1177–1347 | 2 |
| C1-023 | `src/async_computations/outbox_test.mbt` | `run_pii_erasure_and_pseudonymize_suite` | 1445–1661 | 1445–1661 | 8 |
| C1-024 | `src/async_computations/outbox_test.mbt` | `run_multihop_pii_outbox_suite` | 1772–1901 | 1772–1901 | 6 |
| C1-025 | `src/async_computations/scheduled_trigger_test.mbt` | `run_c02_01_ddl_status_and_plan_driven_suite` | 819–1008 | 829–1018 | 1 |
| C1-026 | `src/async_computations/scheduled_trigger_test.mbt` | `run_c02_02_tx_lifecycle_redaction_and_rollback_suite` | 1011–1253 | 1021–1263 | 4 |
| C1-027 | `src/async_computations/scheduled_trigger_test.mbt` | `run_c02_03_drain_patches_propagation_stale_fence_and_maintenance_suite` | 1256–1488 | 1266–1498 | 4 |
| C1-028 | `src/async_computations/scheduled_trigger_test.mbt` | `run_c02_04_target_interaction_and_event_source_suite` | 1491–1731 | 1501–1741 | 3 |
| C1-029 | `src/async_computations/scheduled_trigger_test.mbt` | `run_c02_05_realtime_dual_clock_paths_suite` | 1734–1965 | 1744–1975 | 4 |
| C1-030 | `src/async_computations/scheduled_trigger_test.mbt` | `run_c02_06_concurrent_drain_suite` | 1968–2209 | 1978–2219 | 3 |
| C1-031 | `src/async_computations/scheduled_trigger_test.mbt` | `run_c02_adversarial_recurring_and_edge_suite` | 2279–2505 | 2289–2515 | 3 |
| C1-032 | `src/async_computations/scheduled_trigger_test.mbt` | `run_c02_bug_m02_01_combined_dispatch_retry_suite` | 2521–2810 | 2531–2820 | 2 |
| C1-033 | `src/async_computations/scheduled_trigger_test.mbt` | `run_c02_bug_m02_03_relation_match_exp_suite` | 2813–2991 | 2823–3001 | 8 |
| C1-034 | `src/async_computations/scheduled_trigger_test.mbt` | `run_c02_bug_m02_04_related_entity_dispatch_suite` | 3342–3630 | 3364–3652 | 2 |
| C1-035 | `src/async_computations/scheduled_trigger_test.mbt` | `run_c02_bug_m02_05_external_cancel_no_resurrection_suite` | 3705–3980 | 3727–4002 | 7 |
| C1-036 | `src/async_computations/scheduled_trigger_test.mbt` | `run_c02_bug_m02_06_progress_isolation_suite` | 4073–4780 | 4095–4802 | 13 |
| C1-037 | `src/async_computations/v212_outbox_enter_match_test.mbt` | `run_v212_direct_composite_enter_match_suite` | 28–166 | 28–166 | 8 |
| C1-038 | `src/async_computations/v212_outbox_enter_match_test.mbt` | `run_v212_ep_settle_and_pii_pseudonymize_suite` | 169–384 | 169–384 | 3 |
| C1-039 | `src/async_computations/v21_bt_hooks_and_atomic_baseline_test.mbt` | `run_atomic_baseline_suite` | 647–1077 | 647–891 | 2 |
| C1-040 | `src/async_computations/v21_managed_worker_and_multi_topic_test.mbt` | `run_multi_topic_sql_interception_suite` | 416–606 | 416–608 | 2 |
| C1-041 | `src/async_computations/v21_managed_worker_and_multi_topic_test.mbt` | `run_managed_worker_closure_and_ep_suite` | 609–869 | 611–871 | 4 |
| C1-042 | `src/async_computations/v21_managed_worker_and_multi_topic_test.mbt` | `ManagedWorker poll_triggers_once deterministic mutex and error lock release (SQLite)` | 930–1053 | 932–1055 | 1 |
| C1-043 | `src/async_computations/v21_managed_worker_and_multi_topic_test.mbt` | `ManagedWorker poll_triggers_once PG Advisory Lock dual-pool deterministic mutex and error release` | 1056–1167 | 1058–1169 | 1 |
| C1-044 | `src/async_computations/v21_outbox_concurrency_test.mbt` | `end-to-end PG READ COMMITTED with attached _Outbox_: concurrent claim and delete have zero Lost Update` | 2–260 | 2–263 | 2 |
| C1-045 | `src/async_computations/v21_scheduled_trigger_defer_and_internal_test.mbt` | `run_v21_scheduled_trigger_defer_and_internal_suite` | 2–559 | 2–559 | 4 |
| C1-046 | `src/async_computations/v21_secret_pii_channels_test.mbt` | `run_secret_pii_outbox_and_trigger_channels_test` | 2–252 | 2–252 | 1 |
| C1-047 | `src/async_computations/v2_managed_effects_pg_concurrency_test.mbt` | `v2_managed_effects_pg_concurrency_test: zombie fence, duplicate settle, timeout vs settle, SKIP LOCKED claim & RSM cancel races on real PostgreSQL` | 14–638 | 14–646 | 5 |
| C1-048 | `src/chained_external_process_test.mbt` | `run_chained_external_process_in_same_tx_suite` | 5–375 | 5–375 | 4 |
| C1-049 | `src/chained_external_process_test.mbt` | `run_chained_external_process_depth_guard_suite` | 391–639 | 391–639 | 1 |
| C1-050 | `src/computations/agg_differential_oracle_test.mbt` | `run_c10_d_c8_01_and_n04_1_scenario` | 367–883 | 386–902 | 3 |
| C1-051 | `src/computations/agg_differential_oracle_test.mbt` | `run_c10_n04_2_local_json_scenario` | 2919–3279 | 2938–3298 | 9 |
| C1-052 | `src/computations/agg_differential_oracle_test.mbt` | `run_c10_d_c8_02_unbound_relations_scenario` | 3287–3862 | 3306–3881 | 18 |
| C1-053 | `src/computations/bool_agg_contract_test.mbt` | `run_c1_a4_core_scenario` | 355–1346 | 355–1371 | 30 |
| C1-054 | `src/computations/bool_agg_contract_test.mbt` | `run_c1_a4_advanced_scenario` | 1805–2549 | 1830–2609 | 27 |
| C1-055 | `src/computations/bool_agg_contract_test.mbt` | `run_c1_a4_d_c4_01_dual_update_scenario` | 2892–3911 | 2952–3981 | 14 |
| C1-056 | `src/computations/bool_agg_contract_test.mbt` | `run_c1_a4_d_c6_01_self_inline_host_scenario` | 4085–4598 | 4155–4670 | 18 |
| C1-057 | `src/computations/bool_agg_contract_test.mbt` | `run_c1_a4_d_c6_02_in_null_3vl_scenario` | 4606–5000 | 4678–5078 | 7 |
| C1-058 | `src/computations/bool_agg_contract_test.mbt` | `run_c1_a4_d_c7_01_nested_match_ops_scenario` | 5039–6400 | 5117–6515 | 30 |
| C1-059 | `src/computations/computation_generative_fuzz_test.mbt` | `run_data_fuzz_seed` | 2444–3039 | 2455–3054 | 18 |
| C1-060 | `src/computations/computations_test.mbt` | `Global Count auto-assembled via registry: unfiltered, 3VL filtered, skip, and rollback zero-drift` | 188–492 | 195–499 | 10 |
| C1-061 | `src/computations/computations_test.mbt` | `Property Count on ManyToOne and OneToMany inline FK relations: incremental CRUD, FK rebind, unlink, and rollback` | 495–890 | 502–897 | 11 |
| C1-062 | `src/computations/computations_test.mbt` | `Property Count on ManyToMany join-table relations: incremental links, target filter, symmetric friends, and cascade cleanup` | 893–1175 | 900–1182 | 12 |
| C1-063 | `src/computations/computations_test.mbt` | `Count nested relation filter and custom callback fall back to FullRecompute cleanly` | 1178–1300 | 1185–1307 | 5 |
| C1-064 | `src/computations/computations_test.mbt` | `StateMachine property lifecycle: initialization, multi-step flow, illegal transition rejection, no double-step, and rollback` | 1303–1839 | 1310–1846 | 1 |
| C1-065 | `src/computations/computations_test.mbt` | `StateMachine trigger_keys, compute_value, compute_target, and Global StateMachine` | 1842–2050 | 1849–2057 | 3 |
| C1-066 | `src/computations/computations_test.mbt` | `Same-transaction host+child creation avoids double counting and StateMachine routes distinct target_id_paths on one event` | 2053–2255 | 2060–2262 | 1 |
| C1-067 | `src/computations/computations_test.mbt` | `StateMachine declared before sibling derived Count builds topological edge and transitions` | 2258–2393 | 2265–2400 | 3 |
| C1-068 | `src/computations/computations_test.mbt` | `Global Count with ManyToMany nested filter tracks join-table link mutations` | 2396–2490 | 2403–2497 | 6 |
| C1-069 | `src/computations/computations_test.mbt` | `Global Count with OneToMany inverse nested filter tracks child FK bind and rebind` | 2493–2611 | 2500–2618 | 8 |
| C1-070 | `src/computations/computations_test.mbt` | `Self-referencing InlineFkHost Property Count and nested Global Count` | 2614–2778 | 2621–2785 | 3 |
| C1-071 | `src/computations/event_computation_generative_fuzz_test.mbt` | `run_event_fuzz_seed` | 1713–2142 | 1713–2142 | 8 |
| C1-072 | `src/computations/numeric_agg_contract_test.mbt` | `verify_q04_c1_a1_count_suite` | 315–816 | 315–831 | 17 |
| C1-073 | `src/computations/numeric_agg_contract_test.mbt` | `verify_q04_c1_a2_summation_suite` | 1053–1643 | 1068–1658 | 22 |
| C1-074 | `src/computations/numeric_agg_contract_test.mbt` | `verify_q04_c1_a3_average_suite` | 1784–2243 | 1799–2258 | 22 |
| C1-075 | `src/computations/numeric_agg_contract_test.mbt` | `verify_join_table_filter_regression` | 2598–3213 | 2613–3245 | 31 |
| C1-076 | `src/computations/numeric_agg_contract_test.mbt` | `verify_int_target_fractional_sum_regression` | 3216–3575 | 3248–3612 | 9 |
| C1-077 | `src/computations/numeric_agg_contract_test.mbt` | `verify_d_c2_01_colliding_view_fields` | 3868–4277 | 3905–4320 | 17 |
| C1-078 | `src/computations/realtime_dict_custom_contract_test.mbt` | `verify_q04_c1_r1_realtime_suite` | 65–590 | 65–591 | 8 |
| C1-079 | `src/computations/realtime_dict_custom_contract_test.mbt` | `verify_q04_c1_d1_dict_and_custom_suite` | 618–1689 | 619–1690 | 10 |
| C1-080 | `src/computations/realtime_dict_custom_contract_test.mbt` | `verify_d_c11_realtime_regressions` | 1706–2164 | 1707–2165 | 18 |
| C1-081 | `src/computations/realtime_dict_custom_contract_test.mbt` | `verify_d_c11_deps_and_custom_regressions` | 2181–3141 | 2182–3142 | 35 |
| C1-082 | `src/computations/realtime_dict_custom_contract_test.mbt` | `verify_d_c12_01_qualified_property_dep_lifecycle` | 3171–3834 | 3172–3835 | 26 |
| C1-083 | `src/computations/realtime_dict_custom_contract_test.mbt` | `verify_d_c12_01_qualified_property_dep_acyclicity` | 3837–4099 | 3838–4100 | 8 |
| C1-084 | `src/computations/scoped_sequence_contract_test.mbt` | `ScopedSequence real PostgreSQL multi-connection concurrency (brand-new/seeded/hot/rollback/multi-scope/SERIALIZABLE) + Custom EventBased & 12/12 registry on PostgreSQL` | 1905–2336 | 1965–2396 | 6 |
| C1-085 | `src/computations/scoped_sequence_contract_test.mbt` | `verify_scoped_sequence_and_custom_reference_sweep` | 2343–2539 | 2403–2625 | 2 |
| C1-086 | `src/computations/scoped_sequence_contract_test.mbt` | `verify_d_c14_02_custom_use_last_value_clamp` | 2560–3201 | 2646–3288 | 6 |
| C1-087 | `src/computations/scoped_sequence_host_boundary_test.mbt` | `verify_r1_allowed_host_reference_sweeper` | 2725–3258 | 2778–3330 | 4 |
| C1-088 | `src/computations/state_machine_4d_routing_test.mbt` | `200+ real StateMachineHandles achieve strict O(actual subscribers) interaction routing` | 2–247 | 2–247 | 1 |
| C1-089 | `src/computations/state_machine_4d_routing_test.mbt` | `200+ real StateMachineHandles field-level Update routing + mixed Create/Update trigger_keys` | 250–435 | 250–435 | 4 |
| C1-090 | `src/computations/state_machine_contract_test.mbt` | `verify_q04_c2_s1_state_machine_suite` | 24–1371 | 24–1389 | 17 |
| C1-091 | `src/computations/state_machine_contract_test.mbt` | `verify_q04_c2_s2_entity_relation_state_machine_suite` | 1398–2038 | 1416–2056 | 2 |
| C1-092 | `src/computations/state_machine_contract_test.mbt` | `verify_state_machine_reference_sweep` | 2059–2357 | 2077–2388 | 1 |
| C1-093 | `src/computations/state_machine_contract_test.mbt` | `verify_d_c14_01_relation_endpoint_trigger_match` | 2380–3090 | 2411–3124 | 14 |
| C1-094 | `src/computations/transform_contract_test.mbt` | `run_transform_data_track_reference_sweep` | 1112–1709 | 1121–1721 | 6 |
| C1-095 | `src/computations/transform_contract_test.mbt` | `verify_q04_c2_t2_event_track_suite` | 1734–2372 | 1746–2386 | 10 |
| C1-096 | `src/computations/transform_contract_test.mbt` | `verify_d_c11_transform_regressions` | 2389–3256 | 2403–3270 | 40 |
| C1-097 | `src/computations/v211_transfer_cas_guard_test.mbt` | `run_transfer_cas_guard_matrix` | 7–482 | 7–482 | 3 |
| C1-098 | `src/computations/v211_transfer_cas_guard_test.mbt` | `run_multi_edge_ambiguity_and_precedence_case` | 485–1015 | 485–1016 | 8 |
| C1-099 | `src/computations/v21_ivm_auto_host_and_rsm_cas_test.mbt` | `run_v21_def_init_case` | 20–341 | 20–341 | 5 |
| C1-100 | `src/computations/v21_ivm_auto_host_and_rsm_cas_test.mbt` | `run_v21_rsm_cas_guard_case` | 1110–1438 | 1110–1438 | 3 |
| C1-101 | `src/computations/v21_mealy_rsm_and_atomic_init_test.mbt` | `Postgres concurrent multi-source CAS & self-loop row lock (zero lost update)` | 478–657 | 478–657 | 5 |
| C1-102 | `src/computations/v21_mealy_rsm_and_atomic_init_test.mbt` | `run_field_ref_e2e_case` | 1143–1312 | 1145–1314 | 4 |
| C1-103 | `src/computations/v21_mealy_rsm_and_atomic_init_test.mbt` | `run_real_db_not_null_ddl_parity_case` | 1696–2103 | 1698–2109 | 9 |
| C1-104 | `src/computations/v2_bool_agg_dual_counter_test.mbt` | `run_bool_agg_witness_loss_probe` | 263–714 | 263–714 | 26 |
| C1-105 | `src/computations/v2_bool_agg_dual_counter_test.mbt` | `bool_agg persisted dual counters survive concurrent PostgreSQL ReadCommitted updates via FOR UPDATE` | 733–874 | 733–874 | 4 |
| C1-106 | `src/computations/v2_extremum_contract_test.mbt` | `run_v2_extremum_spy_suite` | 302–808 | 302–808 | 31 |
| C1-107 | `src/computations/v2_extremum_contract_test.mbt` | `run_v2_extremum_bindings_and_types_suite` | 832–1292 | 832–1308 | 14 |
| C1-108 | `src/computations/v2_extremum_contract_test.mbt` | `run_v2_extremum_oracle_seed` | 1501–1937 | 1517–1955 | 10 |
| C1-109 | `src/computations/v2_extremum_contract_test.mbt` | `v2 Extremum: bad-truth injection self-check (stale delete, spurious non-winner SELECT, Decimal Double truncation)` | 1966–2100 | 1984–2118 | 4 |
| C1-110 | `src/computations/v2_keyed_groupby_contract_test.mbt` | `run_v2_leaf_pushdown_and_r03_suite` | 376–601 | 376–605 | 9 |
| C1-111 | `src/computations/v2_keyed_groupby_contract_test.mbt` | `run_v2_r03_dynamic_downstream_suite` | 607–657 | 611–661 | 5 |
| C1-112 | `src/computations/v2_keyed_groupby_contract_test.mbt` | `run_v2_keyed_groupby_all_six_and_oracle_suite` | 660–1235 | 664–1241 | 14 |
| C1-113 | `src/computations/v2_keyed_groupby_contract_test.mbt` | `v2: binding-aware factory, JoinKeySpec::RelationPath (FromSource & FromTarget), and legacy compatibility` | 1238–1395 | 1244–1401 | 5 |
| C1-114 | `src/computations/v2_keyed_groupby_contract_test.mbt` | `v2: bad-truth injection self-check (oracle & SQL spy discrimination)` | 1432–1586 | 1438–1592 | 8 |
| C1-115 | `src/computations/v2_keyed_groupby_contract_test.mbt` | `v2: adversarial edge cases (inline join_key, fine-scale decimal shadow, decimal BoolExp filter, self-equijoin)` | 1595–1806 | 1601–1812 | 11 |
| C1-116 | `src/computations/v2_keyed_projection_contract_test.mbt` | `run_v2_kp_entity_spy_contract` | 610–915 | 621–928 | 14 |
| C1-117 | `src/computations/v2_keyed_projection_contract_test.mbt` | `run_v2_kp_relation_deps_and_cascade_contract` | 1189–1493 | 1202–1525 | 9 |
| C1-118 | `src/computations/v2_keyed_projection_contract_test.mbt` | `run_v2_kp_oracle_seed` | 1927–2235 | 1959–2276 | 7 |
| C1-119 | `src/computations/v2_keyed_projection_contract_test.mbt` | `v2 KeyedProjection: bad-truth injection self-check (multiplicity drop, PK id change, Decimal Double truncation)` | 2260–2388 | 2301–2429 | 3 |
| C1-120 | `src/computations/v2_keyed_projection_contract_test.mbt` | `run_v2_kp_adversarial_edge_cases` | 2396–2781 | 2437–2826 | 12 |
| C1-121 | `src/computations/v2_lookup_contract_test.mbt` | `run_v2_lookup_spy_suite` | 284–856 | 284–856 | 26 |
| C1-122 | `src/computations/v2_lookup_contract_test.mbt` | `run_v2_lookup_topology_matrix` | 1175–1647 | 1175–1647 | 36 |
| C1-123 | `src/computations/v2_lookup_contract_test.mbt` | `run_v2_lookup_cascade_suite` | 1790–1906 | 1790–1906 | 8 |
| C1-124 | `src/computations/v2_lookup_contract_test.mbt` | `run_v2_lookup_oracle_seed` | 2451–2725 | 2451–2728 | 12 |
| C1-125 | `src/computations/v2_lookup_contract_test.mbt` | `v2 Lookup: bad-truth injection self-check (stale field bleed, historical target spurious UPDATE, Decimal Double truncation)` | 2754–2891 | 2757–2894 | 4 |
| C1-126 | `src/computations/v2_lookup_contract_test.mbt` | `v2 Lookup: Controller::dispatch consolidated single RecordPatch event, Pass 5 host(ptr_key) index & Pass 6 ReadCommitted (SQLite & Postgres)` | 2899–3065 | 2902–3068 | 3 |
| C1-127 | `src/computations/v2_pg_concurrency_stress_test.mbt` | `v2 PG READ COMMITTED dual-connection concurrency [1/5]: Lookup pointer-switch vs target-update cross-contention` | 37–420 | 37–420 | 4 |
| C1-128 | `src/computations/v2_pg_concurrency_stress_test.mbt` | `v2 PG READ COMMITTED dual-connection concurrency [2/5]: Max extremum-delete vs new-extremum-insert cross-contention` | 425–688 | 425–688 | 3 |
| C1-129 | `src/computations/v2_pg_concurrency_stress_test.mbt` | `v2 PG READ COMMITTED dual-connection concurrency [3/5]: KeyedProjection same-natural-key confluence, multiplicity safety & delete-vs-insert race` | 695–1098 | 695–1098 | 3 |
| C1-130 | `src/computations/v2_pg_concurrency_stress_test.mbt` | `v2 PG READ COMMITTED dual-connection concurrency [4/5]: RecordStateMachine CAS / version / fence contention` | 1104–1610 | 1104–1610 | 4 |
| C1-131 | `src/computations/v2_pg_concurrency_stress_test.mbt` | `v2 PG READ COMMITTED dual-connection concurrency [5/5]: reserve_sequence_range multi-task zero-overlap & seamless union` | 1616–1762 | 1616–1762 | 1 |
| C1-132 | `src/computations/v2_pg_concurrency_stress_test.mbt` | `v2 PG READ COMMITTED dual-connection concurrency [7/7]: Global & Relation-host Every/Any/Average dual-counter lock zero drift` | 2085–2542 | 2088–2548 | 17 |
| C1-133 | `src/computations/v2_record_state_machine_contract_test.mbt` | `v2 RecordStateMachine: factory registration, Properties + single Property mounts, and legacy StateMachine compatibility (SQLite + PG)` | 43–312 | 43–312 | 3 |
| C1-134 | `src/computations/v2_record_state_machine_contract_test.mbt` | `v2 RecordStateMachine: all FieldPatchExpr & ScalarExpr variants + exact 18-digit Decimal(18, 6) + NowMs (SQLite + PG)` | 318–688 | 318–688 | 3 |
| C1-135 | `src/computations/v2_record_state_machine_contract_test.mbt` | `v2 RecordStateMachine: single target resolution, compute_patch_name, and strict allowed_properties / read-only fence_property guards (SQLite + PG)` | 694–988 | 694–988 | 3 |
| C1-136 | `src/computations/v2_record_state_machine_contract_test.mbt` | `v2 RecordStateMachine: conflict classification matrix, FailWithConflict vs IgnoreStale, rollback, and ambiguity (SQLite + PG)` | 995–1374 | 995–1383 | 2 |
| C1-137 | `src/computations/v2_record_state_machine_contract_test.mbt` | `v2 RecordStateMachine: Relation host JoinTable multi-column CAS & conflict classification (SQLite + PG)` | 1379–1640 | 1388–1651 | 3 |
| C1-138 | `src/computations/v2_record_state_machine_contract_test.mbt` | `v2 RecordStateMachine: CompSqlSpyDriver single UPDATE, single Update event, zero Torn Rows, downstream cascade, and 4D routing (SQLite + PG)` | 1646–1958 | 1657–1969 | 3 |
| C1-139 | `src/computations/v2_record_state_machine_contract_test.mbt` | `v2 RecordStateMachine: independent reference state machine oracle + 3-fault bad-truth injection self-check (SQLite + PG)` | 2053–2439 | 2064–2459 | 4 |
| C1-140 | `src/computations/v2_record_state_machine_contract_test.mbt` | `v2 RecordStateMachine: domain Update trigger_keys, Delete old_record.*, and upstream Lookup DAG ordering (SQLite + PG)` | 2445–2679 | 2465–2699 | 7 |
| C1-141 | `src/computations/v2_record_state_machine_fuzz_test.mbt` | `run_v2_rsm_fuzz_seed` | 954–1486 | 954–1486 | 5 |
| C1-142 | `src/computations/v2_relational_ivm_generative_fuzz_test.mbt` | `run_v2_ivm_fuzz_seed` | 1626–2074 | 1630–2078 | 18 |
| C1-143 | `src/computations/v2_routing_and_realtime_perf_test.mbt` | `realtime_broadcast_recompute_scans_due_hosts` | 265–402 | 265–402 | 3 |
| C1-144 | `src/computations/v2_sequence_range_and_realtime_timer_test.mbt` | `verify_m032_scoped_sequence_range_suite` | 292–1029 | 296–1041 | 16 |
| C1-145 | `src/computations/v2_sequence_range_and_realtime_timer_test.mbt` | `ScopedSequence reserve_sequence_range PG READ COMMITTED dual-connection concurrent zero-overlap` | 1045–1149 | 1057–1161 | 1 |
| C1-146 | `src/computations/v2_sequence_range_and_realtime_timer_test.mbt` | `verify_m032_realtime_schedule_timer_suite` | 1152–1665 | 1164–1678 | 9 |
| C1-147 | `src/computations/v2_sequence_range_and_realtime_timer_test.mbt` | `verify_m032_realtime_no_hook_compat` | 1668–1746 | 1681–1759 | 1 |
| C1-148 | `src/dedicated_event_entity_erase_test.mbt` | `dee_run` | 76–107 | 76–107 | 1 |
| C1-149 | `src/dedicated_event_entity_erase_test.mbt` | `dee_tail_run` | 165–196 | 165–196 | 1 |
| C1-150 | `src/dedicated_event_entity_erase_test.mbt` | `dee_pii_seed` | 296–309 | 296–309 | 1 |
| C1-151 | `src/event_folded_erase_test.mbt` | `efe_seed` | 477–490 | 477–490 | 2 |
| C1-152 | `src/event_folded_erase_test.mbt` | `efe_view_run` | 939–1017 | 939–1017 | 1 |
| C1-153 | `src/explicit_record_id_facade_test.mbt` | `run_explicit_record_id_e2e` | 181–372 | 181–372 | 5 |
| C1-154 | `src/external_process_coownership_facade_test.mbt` | `run_external_process_coownership_facade_case` | 7–289 | 7–289 | 1 |
| C1-155 | `src/facade_test.mbt` | `top-level @axiom facade exercises all 7 subpackages end-to-end` | 5–907 | 5–911 | 4 |
| C1-156 | `src/facade_test.mbt` | `@axiom root facade re-exports complete v2 Open Schema, CompiledSchemaPlan, and runtime contracts` | 927–1184 | 931–1189 | 1 |
| C1-157 | `src/facade_test.mbt` | `top-level @axiom facade re-exports v2 physical-layer, pushdown, and compliance contracts` | 1187–1328 | 1192–1340 | 1 |
| C1-158 | `src/facade_test.mbt` | `top-level ManagedRuntime factory, DistanceMetric alias, Property::bytes, and ScopedSequenceInitializer::new ergonomics` | 1331–1549 | 1343–1561 | 3 |
| C1-159 | `src/facade_test.mbt` | `top-level @axiom facade covers TransferCasGuard compilation, runtime CAS, and manifest` | 2064–2505 | 2080–2521 | 1 |
| C1-160 | `src/filtered_views_cascade_test.mbt` | `verify_f3_defect_c3_04_count_all_bindings` | 1137–1330 | 1137–1330 | 10 |
| C1-161 | `src/full_stack_parity_e2e_test.mbt` | `run_fulfillment_parity_scenario` | 954–2237 | 954–2237 | 11 |
| C1-162 | `src/handler_closure_facade_test.mbt` | `run_handler_closure_facade_e2e` | 6–98 | 6–98 | 1 |
| C1-163 | `src/interaction_event_row_erasure_effects_test.mbt` | `iee_seed_events` | 368–380 | 368–380 | 1 |
| C1-164 | `src/interaction_event_row_erasure_effects_test.mbt` | `iee_seed_fact_twins` | 384–400 | 384–400 | 1 |
| C1-165 | `src/interaction_event_row_erasure_effects_test.mbt` | `iee_unmatched_run` | 703–822 | 703–822 | 1 |
| C1-166 | `src/merged_and_downstream_freeze_test.mbt` | `verify_c6_view_reentry_regressions_suite` | 1839–2208 | 1853–2224 | 16 |
| C1-167 | `src/merged_default_precedence_test.mbt` | `mdp_entity_case` | 44–75 | 44–75 | 2 |
| C1-168 | `src/merged_default_precedence_test.mbt` | `mdp_relation_case` | 83–155 | 83–155 | 3 |
| C1-169 | `src/mesh_reference_archetype_test.mbt` | `Mesh 6-module archetype Loops 1-2 + PG dual-connection subtree lock & RecordStateMachine CAS` | 2953–3282 | 2955–3288 | 3 |
| C1-170 | `src/migration/diff_contract_wbtest.mbt` | `run_c1_d1_suite` | 265–2212 | 265–2216 | 9 |
| C1-171 | `src/migration/diff_contract_wbtest.mbt` | `run_c1_d2_suite` | 2215–3416 | 2219–3420 | 11 |
| C1-172 | `src/migration/execution_contract_wbtest.mbt` | `run_e1_drop_empty_table_with_non_null_on_driver` | 1039–1093 | 1053–1110 | 1 |
| C1-173 | `src/migration/execution_contract_wbtest.mbt` | `run_e1_entity_identity_on_conflict_recompute_on_driver` | 1099–1344 | 1116–1364 | 4 |
| C1-174 | `src/migration/execution_contract_wbtest.mbt` | `dual-dialect structural DDL, managed constraint reconciliation, SQLite NonNull DialectCapability & twin equivalence on SQLite and real PostgreSQL` | 1347–1533 | 1367–1556 | 3 |
| C1-175 | `src/migration/execution_contract_wbtest.mbt` | `run_e2_backfill_and_filtered_on_driver` | 2301–2585 | 2324–2614 | 10 |
| C1-176 | `src/migration/execution_contract_wbtest.mbt` | `run_e2_transform_and_takeover_on_driver` | 2588–2846 | 2617–2875 | 8 |
| C1-177 | `src/migration/execution_contract_wbtest.mbt` | `run_e2_scoped_sequence_on_driver` | 2849–3093 | 2878–3125 | 13 |
| C1-178 | `src/migration/execution_contract_wbtest.mbt` | `run_e2_async_invalidation_on_driver` | 3096–3282 | 3128–3314 | 2 |
| C1-179 | `src/migration/execution_contract_wbtest.mbt` | `run_e2_like_wildcard_cache_isolation_on_driver` | 3290–3410 | 3322–3442 | 4 |
| C1-180 | `src/migration/execution_contract_wbtest.mbt` | `run_e2_async_lifecycle_transitions_on_driver` | 3419–3742 | 3451–3774 | 4 |
| C1-181 | `src/migration/kill_resume_contract_wbtest.mbt` | `k1_seed_v1_database` | 698–806 | 698–806 | 8 |
| C1-182 | `src/migration/kill_resume_contract_wbtest.mbt` | `k1_verify_post_resume_attach_and_live_writes` | 1109–1212 | 1110–1213 | 6 |
| C1-183 | `src/migration/kill_resume_contract_wbtest.mbt` | `k1_build_fresh_install_v2_twin_snapshot` | 1217–1324 | 1218–1325 | 8 |
| C1-184 | `src/migration/kill_resume_contract_wbtest.mbt` | `run_k1_suite_on_backend` | 1332–2091 | 1333–2092 | 1 |
| C1-185 | `src/migration/migration_destructive_fuzz_wbtest.mbt` | `run_v2_destructive_variant` | 1733–3043 | 1739–3049 | 8 |
| C1-186 | `src/migration/migration_generative_fuzz_wbtest.mbt` | `run_v2_modular_generative_fuzz_seed` | 2309–3587 | 2312–3590 | 9 |
| C1-187 | `src/migration/migration_qualification_wbtest.mbt` | `q1_run_qualification_on_backend` | 47–300 | 47–300 | 1 |
| C1-188 | `src/migration/public_api_test.mbt` | `migration public API black-box lifecycle (V1->V2)` | 4–126 | 4–126 | 1 |
| C1-189 | `src/migration/setup_acceptance_contract_wbtest.mbt` | `run_setup_acceptance_suite` | 179–986 | 179–986 | 1 |
| C1-190 | `src/migration/state_machine_and_audit_contract_wbtest.mbt` | `run_c2_e3_suite` | 422–1280 | 422–1280 | 23 |
| C1-191 | `src/migration/state_machine_and_audit_contract_wbtest.mbt` | `run_c2_e3_def_c7_02_regressions` | 1283–2145 | 1283–2145 | 17 |
| C1-192 | `src/migration/state_machine_and_audit_contract_wbtest.mbt` | `run_c2_e4_suite` | 2193–3518 | 2193–3518 | 27 |
| C1-193 | `src/migration/state_machine_and_audit_contract_wbtest.mbt` | `run_c2_e4_def_c7_01_regressions` | 3521–4116 | 3521–4116 | 18 |
| C1-194 | `src/migration/state_machine_and_audit_contract_wbtest.mbt` | `run_c2_e3_def_c8_01_regressions` | 4119–4790 | 4119–4790 | 15 |
| C1-195 | `src/migration/state_machine_and_audit_contract_wbtest.mbt` | `run_c2_e4_def_c8_02_regressions` | 4793–5526 | 4793–5526 | 32 |
| C1-196 | `src/migration/state_machine_and_audit_contract_wbtest.mbt` | `run_c2_e4_def_c10_01_regressions` | 5529–6207 | 5529–6207 | 22 |
| C1-197 | `src/migration/v2_bool_agg_backfill_wbtest.mbt` | `run_bool_agg_migration_takeover_and_incremental` | 22–334 | 22–360 | 6 |
| C1-198 | `src/migration/v2_column_promotion_and_takeover_wbtest.mbt` | `PG native ALTER COLUMN TYPE lossless promotions, nullability & CheckConstraint evolution + rollback controls (real PG 18.4)` | 288–698 | 288–707 | 8 |
| C1-199 | `src/migration/v2_column_promotion_and_takeover_wbtest.mbt` | `SQLite exact fixed-point shadow table rebuild (memory + file DB), Int64::min overflow pre-check & fault-injected kill-resume` | 1222–1469 | 1236–1483 | 4 |
| C1-200 | `src/migration/v2_column_promotion_and_takeover_wbtest.mbt` | `run_c02_03_lossy_blocking_matrix` | 1472–1597 | 1486–1611 | 1 |
| C1-201 | `src/migration/v2_column_promotion_and_takeover_wbtest.mbt` | `Lossy narrowing fail-closed blocking & SQLite NonNullConstraint DialectCapability vs CheckConstraint boundary (SQLite + PG)` | 1600–1759 | 1614–1773 | 1 |
| C1-202 | `src/migration/v2_column_promotion_and_takeover_wbtest.mbt` | `run_c02_04_takeover_with_backfill_on_driver` | 2869–3508 | 2885–3524 | 35 |
| C1-203 | `src/migration/v2_column_promotion_and_takeover_wbtest.mbt` | `run_c02_05_takeover_preserve_existing_on_driver` | 3511–3893 | 3527–3915 | 17 |
| C1-204 | `src/migration/v2_column_promotion_and_takeover_wbtest.mbt` | `run_c02_06_takeover_negative_guards_on_driver` | 3896–4553 | 3918–4575 | 10 |
| C1-205 | `src/migration/v2_column_promotion_and_takeover_wbtest.mbt` | `run_def02_single_property_rsm_on_driver` | 4556–5043 | 4578–5065 | 11 |
| C1-206 | `src/migration/v2_migration_lock_contract_wbtest.mbt` | `PostgreSQL 18.4 session-pinned Advisory Lock concurrency, dry_run bypass, abnormal-exit release, disconnect auto-release & unrelated-key negative control` | 198–423 | 198–423 | 2 |
| C1-207 | `src/migration/v2_migration_lock_contract_wbtest.mbt` | `SQLite dual-layer mutex & _MigrationLock_ TTL lease: contention, heartbeat, expiry takeover, fenced owner_id release, abnormal exit & cross-dialect run.updated_at parity` | 426–887 | 426–887 | 4 |
| C1-208 | `src/migration/v2_rsm_hierarchy_and_lock_regression_wbtest.mbt` | `run_rsm_state_graph_mapping_suite` | 387–698 | 387–706 | 13 |
| C1-209 | `src/migration/v2_rsm_hierarchy_and_lock_regression_wbtest.mbt` | `run_rsm_relation_state_graph_mapping_suite` | 790–852 | 798–866 | 6 |
| C1-210 | `src/migration/v2_rsm_hierarchy_and_lock_regression_wbtest.mbt` | `run_hierarchy_match_migration_suite` | 937–1032 | 951–1046 | 6 |
| C1-211 | `src/migration/v2_rsm_hierarchy_and_lock_regression_wbtest.mbt` | `pg_max_connections_1_migration_advisory_lock avoids pool starvation and leaks zero backend connections` | 1250–1383 | 1264–1399 | 1 |
| C1-212 | `src/migration/v2_set_backfill_and_keyset_resume_wbtest.mbt` | `run_c02_07_fact_defaults_on_driver` | 482–682 | 482–682 | 11 |
| C1-213 | `src/migration/v2_set_backfill_and_keyset_resume_wbtest.mbt` | `c0207_seed_whitebox_matrix_data` | 1259–1510 | 1259–1510 | 17 |
| C1-214 | `src/migration/v2_set_backfill_and_keyset_resume_wbtest.mbt` | `run_c02_07_whitebox_matrix_on_driver` | 1513–1729 | 1513–1729 | 5 |
| C1-215 | `src/migration/v2_set_backfill_and_keyset_resume_wbtest.mbt` | `run_c02_07_fallback_safety_on_driver` | 1888–2082 | 1888–2082 | 20 |
| C1-216 | `src/migration/v2_set_backfill_and_keyset_resume_wbtest.mbt` | `run_c02_07_m2m_and_takeover_on_driver` | 2259–2446 | 2259–2446 | 13 |
| C1-217 | `src/migration/v2_set_backfill_and_keyset_resume_wbtest.mbt` | `run_c02_07_def03_large_dec_avg_on_driver` | 2505–2712 | 2505–2712 | 8 |
| C1-218 | `src/migration/v2_set_backfill_and_keyset_resume_wbtest.mbt` | `PG Average Decimal exact div_trunc on large Decimal(18,4) & high-scale Decimal(24,20)/(28,22)/(10,0) (SQLite + PG)` | 2715–3012 | 2715–3012 | 8 |
| C1-219 | `src/migration/v2_set_backfill_and_keyset_resume_wbtest.mbt` | `SQLite Decimal(hp,hs) precision overflow guard across Average, Lookup, Min, Max & LatestBy` | 3019–3409 | 3019–3409 | 8 |
| C1-220 | `src/migration/v2_set_backfill_and_keyset_resume_wbtest.mbt` | `run_c02_07_def05_lookup_jt_filtered_on_driver` | 3416–3590 | 3416–3590 | 7 |
| C1-221 | `src/migration/v2_set_backfill_and_keyset_resume_wbtest.mbt` | `c0208_seed_data` | 3854–3920 | 3854–3920 | 5 |
| C1-222 | `src/migration/v2_set_backfill_and_keyset_resume_wbtest.mbt` | `c0209_seed_jobs` | 4346–4389 | 4350–4393 | 3 |
| C1-223 | `src/migration/v2_set_backfill_and_keyset_resume_wbtest.mbt` | `run_c02_09_batched_kill_resume` | 4392–4625 | 4396–4629 | 2 |
| C1-224 | `src/migration/v2_set_backfill_and_keyset_resume_wbtest.mbt` | `run_c02_09_exact_multiple_takeover_resume` | 4727–4981 | 4731–4985 | 2 |
| C1-225 | `src/migration/v2_set_backfill_and_keyset_resume_wbtest.mbt` | `run_c02_10_atomic_guards_on_driver` | 5020–5487 | 5024–5505 | 3 |
| C1-226 | `src/now_ms_migration_rebuild_test.mbt` | `nmr_run` | 85–175 | 85–175 | 1 |
| C1-227 | `src/perceus_stress_test.mbt` | `run_perceus_v2_lifecycle_iteration` | 292–584 | 292–587 | 2 |
| C1-228 | `src/pg_retention_and_atomic_test.mbt` | `run_retention_suite_on_driver` | 242–698 | 242–698 | 17 |
| C1-229 | `src/pg_retention_and_atomic_test.mbt` | `run_real_dict_interop_on_driver` | 717–806 | 717–849 | 1 |
| C1-230 | `src/runtime/pg_business_tx_and_post_commit_test.mbt` | `run_q02_c3_r6_suite` | 1336–1698 | 1336–1698 | 1 |
| C1-231 | `src/runtime/pg_transaction_protocol_test.mbt` | `Controller.dispatch configurable isolation, conflict auto-retry with zero leaked writes/events, TransactionRetryExhausted, and real PG SERIALIZABLE write-skew convergence (>=5 rounds)` | 520–679 | 520–679 | 2 |
| C1-232 | `src/runtime/pg_transaction_protocol_test.mbt` | `AdmissionSnapshot RecordLock & MatchLock (PostgreSQL FOR UPDATE) stabilizing admission reads before conditions on SQLite & PostgreSQL` | 902–1099 | 902–1099 | 4 |
| C1-233 | `src/runtime/runtime_test.mbt` | `ComputationSourceMap Kahn sort detects cycles and executes multi-hop DAG propagation in order` | 1170–1478 | 1171–1479 | 1 |
| C1-234 | `src/runtime/runtime_test.mbt` | `Entity and Relation computation handles propagate Mutations downstream, initialize derived properties, and roll back atomically` | 2573–2799 | 2574–2800 | 1 |
| C1-235 | `src/runtime/setup_hook_and_hard_delete_test.mbt` | `SetupAcceptanceHook, SetupMode, and narrow migration accessors work backward-compatibly` | 251–334 | 251–337 | 1 |
| C1-236 | `src/runtime/setup_hook_and_hard_delete_test.mbt` | `_isDeleted_ hard-deletes entity, relation, reliance cascade, and propagates to filtered/merged views regardless of declaration order` | 337–565 | 340–568 | 9 |
| C1-237 | `src/runtime/v21_erase_subject_compliance_test.mbt` | `verify_multi_subject_bucketing_isolation` | 94–433 | 94–437 | 8 |
| C1-238 | `src/runtime/v21_erase_subject_compliance_test.mbt` | `verify_pseudonymize_rsm_and_external_process_columns` | 436–646 | 440–655 | 1 |
| C1-239 | `src/runtime/v21_erase_subject_compliance_test.mbt` | `verify_external_blob_and_context_hook_contract` | 649–978 | 658–990 | 4 |
| C1-240 | `src/runtime/v21_erase_subject_compliance_test.mbt` | `verify_external_blob_delete_error_propagates` | 981–1045 | 993–1057 | 2 |
| C1-241 | `src/runtime/v21_erase_subject_compliance_test.mbt` | `verify_action_relation_write_secret_sanitization` | 1048–1131 | 1060–1143 | 2 |
| C1-242 | `src/runtime/v21_post_commit_auto_erase_internal_test.mbt` | `run_post_commit_borrow_suite` | 115–304 | 115–304 | 1 |
| C1-243 | `src/runtime/v21_post_commit_auto_erase_internal_test.mbt` | `run_same_tx_auto_erase_and_blob_lifecycle_suite` | 307–800 | 307–801 | 1 |
| C1-244 | `src/runtime/v21_post_commit_auto_erase_internal_test.mbt` | `run_internal_visibility_suite` | 803–1095 | 804–1096 | 1 |
| C1-245 | `src/runtime/v21_schema_codec_test.mbt` | `run_runtime_codec_e2e` | 253–394 | 253–394 | 1 |
| C1-246 | `src/runtime/v21_schema_codec_test.mbt` | `run_runtime_merged_codec_dispatch_e2e` | 690–769 | 690–769 | 1 |
| C1-247 | `src/runtime/v21_vector_and_lookup_hydration_test.mbt` | `v2.1 runtime vector distance: real PG GetQueryOptions include_distance_as + DataPolicy.attribute_query + TransactionalAudit + @secret vector guard + SQLite contract` | 183–511 | 183–511 | 4 |
| C1-248 | `src/runtime/v21_vector_and_lookup_hydration_test.mbt` | `run_rt_hydrate_suite` | 593–834 | 593–834 | 4 |
| C1-249 | `src/runtime/v2_compliance_secret_pii_test.mbt` | `verify_secret_full_channel_redaction` | 479–1182 | 479–1185 | 1 |
| C1-250 | `src/runtime/v2_compliance_secret_pii_test.mbt` | `verify_erase_subject_end_to_end` | 1656–2233 | 1659–2236 | 1 |
| C1-251 | `src/runtime/v2_hierarchy_retention_audit_test.mbt` | `AdmissionSnapshot HierarchyMatch subtree lock (SQLite + PostgreSQL 18.4 concurrent FOR UPDATE serialization)` | 395–654 | 395–658 | 9 |
| C1-252 | `src/runtime/v2_hierarchy_retention_audit_test.mbt` | `Controller/ReadOnlyQuery rich queries + _InteractionEvent_.result_ids_json + TransactionalAudit.retention_ttl_ms across SQLite and PostgreSQL 18.4` | 855–1174 | 859–1178 | 3 |
| C1-253 | `src/runtime/v2_hierarchy_retention_audit_test.mbt` | `regression: TransactionalAudit(capture_result_ids=true) captures ordered IDs without leaking 'id' when omitted by DataPolicy, Fields, or Tree across SQLite and PostgreSQL 18.4` | 1177–1392 | 1181–1396 | 4 |
| C1-254 | `src/runtime/v2_hierarchy_retention_audit_test.mbt` | `dynamic_hierarchy_lock_pg_concurrency` | 1513–1810 | 1517–1814 | 1 |
| C1-255 | `src/runtime/v2_properties_and_routing_test.mbt` | `4D O(1) ComputationSourceMap interaction & field-level routing with 220 handles + legacy wildcard fallback` | 1363–1468 | 1363–1468 | 3 |
| C1-256 | `src/runtime/v2_runtime_contracts_test.mbt` | `ActionKind::Get zero-write ReadOnlyQuery, DataPolicy tightening, @secret redaction, register_action guard, and subscription/audit promotion` | 709–1075 | 709–1075 | 6 |
| C1-257 | `src/runtime/v2_runtime_contracts_test.mbt` | `ActionKind::Get AttributeQuery::Tree recursively redacts @secret across One/Many relations and multi-hop nested_nodes, plus <record>.* wildcard parity` | 1885–2161 | 1886–2162 | 9 |
| C1-258 | `src/runtime/v2_update_policy_pushdown_test.mbt` | `run_rt_policy_oracle_with_fault` | 1106–1164 | 1106–1164 | 3 |
| C1-259 | `src/v211_transfer_cas_guard_e2e_test.mbt` | `run_heterogeneous_transfer_cas_guard_e2e` | 9–565 | 9–565 | 4 |
| C1-260 | `src/v212_outbox_edge_rsm_e2e_test.mbt` | `run_v212_rsm_and_ep_outbox_edge_e2e` | 22–354 | 22–354 | 5 |
| C1-261 | `src/v21_codec_and_rich_read_facade_test.mbt` | `v2.1 facade: schema codec, idempotent replay, exists semi-join, and ManagedRuntime forwarding on SQLite` | 92–277 | 92–277 | 2 |
| C1-262 | `src/v21_codec_and_rich_read_facade_test.mbt` | `v2.1 facade: ManagedRuntime vector distance projection and HnswIterativeScan on PostgreSQL` | 280–375 | 280–375 | 2 |
| C1-263 | `src/v21_codec_and_rich_read_facade_test.mbt` | `run_facade_merged_codec_e2e` | 540–786 | 540–786 | 1 |
| C1-264 | `src/v21_erase_subject_rsm_ep_test.mbt` | `verify_e2e_rsm_ep_outbox_blob_pseudonymize` | 33–383 | 33–386 | 2 |
| C1-265 | `src/v21_mealy_rsm_facade_test.mbt` | `run_v21_mealy_facade_case` | 8–168 | 8–168 | 3 |
| C1-266 | `src/v21_post_commit_internal_defer_facade_test.mbt` | `run_v21_post_commit_internal_defer_facade_e2e` | 2–166 | 2–166 | 2 |
| C1-267 | `src/v21_related_record_lock_test.mbt` | `run_related_lock_functional_parity` | 433–762 | 433–766 | 5 |
| C1-268 | `src/v2_patch_and_rsm_contracts_test.mbt` | `run_target_lookup_key_rsm_suite` | 678–907 | 678–907 | 2 |
| C1-269 | `src/v2_patch_and_rsm_contracts_test.mbt` | `run_relation_rsm_sql_where_cas_suite` | 923–1229 | 923–1243 | 5 |
| C1-270 | `src/v2_routing_realtime_hierarchy_e2e_test.mbt` | `realtime_targeted_wakeup_no_full_scan` | 113–344 | 113–349 | 3 |
| C1-271 | `src/vertical_spine_e2e_test.mbt` | `e2e vertical spine: multi-step editorial workflow (Interaction -> Event -> StateMachine + Count) with incremental trace and compute_full equivalence` | 1185–1722 | 1188–1725 | 5 |
| C1-272 | `src/vertical_spine_e2e_test.mbt` | `e2e vertical spine: three-way single-transaction atomic rollback (condition, action, computation) and post-rollback Count zero-drift` | 1725–2077 | 1728–2080 | 3 |
| C1-273 | `src/vertical_spine_e2e_test.mbt` | `e2e vertical spine: StateMachine illegal transition rejection, non-matching trigger isolation, and duplicate trigger idempotency` | 2454–2692 | 2457–2695 | 2 |
