| # | 文件 | 单元 | 基线行 | `296daad` 行 | 调用处 | 命中的条目 | 裁定在 |
|---|---|---|---|---|---|---|---|
| C2-01 | `README.mbt.md` | `readme: open schema modules, decimal check constraint, and relational IVM` | 55–327 | 55–327 | 4 | R2 在 `try` 之内（第 251 行）；可执行文档（四处读法第 4 条） | M-05 |
| C2-02 | `README.mbt.md` | `readme: backward inference, replica routing, secret redaction, blob offload, and PII erasure` | 335–489 | 335–489 | 1 | 可执行文档（四处读法第 4 条） | M-05 |
| C2-03 | `README.mbt.md` | `readme: record state machine, fenced external process, outbox, and scheduled triggers` | 499–700 | 499–700 | 2 | 可执行文档（四处读法第 4 条） | M-05 |
| C2-04 | `README.mbt.md` | `readme: modular V1 to V2 online migration with Keyset takeover` | 708–865 | 708–865 | 4 | 可执行文档（四处读法第 4 条） | M-05 |
| C2-05 | `README.mbt.md` | `readme: v2.1 schema codec, idempotent replay, exists semi-join, and batch lookup hydration` | 873–1200 | 873–1200 | 2 | 可执行文档（四处读法第 4 条） | M-05 |
| C2-06 | `README.mbt.md` | `readme: application-supplied record ids` | 1215–1236 | 1215–1236 | 2 | 可执行文档（四处读法第 4 条） | M-05 |
| C2-07 | `src/async_computations/async_concurrency_and_retry_test.mbt` | `Real PostgreSQL multi-connection concurrent handle_async_return delivery (same-task race, dual-order same-partition race, TOCTOU stale-overwrite prevention, and 5-way reverse-order deadlock freedom)` | 116–842 | 116–842 | 9 | R2 在 `try` 之内（第 697 行） | M-05 |
| C2-08 | `src/async_computations/async_freshness_and_orphan_test.mbt` | `run_c1_s5_orphan_parking_and_displacement` | 1160–2112 | 1160–2112 | 24 | 同时调用 M-06 所删符号（四处读法第 2 条） | M-06 |
| C2-09 | `src/async_computations/external_process_test.mbt` | `run_c03_full_lifecycle_suite` | 1083–1818 | 1083–1832 | 3 | R2 在 `try` 之内（第 1142,1163 行） | M-05 |
| C2-10 | `src/async_computations/v21_bt_hooks_and_atomic_baseline_test.mbt` | `run_bt_direct_hooks_suite` | 194–504 | 194–504 | 1 | 同时调用 M-06 所删符号（四处读法第 2 条） | M-06 |
| C2-11 | `src/async_computations/v21_bt_hooks_and_atomic_baseline_test.mbt` | `run_bt_with_savepoint_suite` | 1079–1420 | 893–1208 | 2 | 同时调用 M-06 所删符号（四处读法第 2 条） | M-06 |
| C2-12 | `src/computations/agg_differential_oracle_test.mbt` | `run_m01_agg_diff_oracle_seed` | 1975–2879 | 1994–2898 | 6 | 同时调用 M-06 所删符号（四处读法第 2 条） | M-06 |
| C2-13 | `src/computations/scoped_sequence_contract_test.mbt` | `verify_q04_c2_q1_scoped_sequence_suite` | 6–1243 | 6–1303 | 37 | R2 在 `try` 之内（第 693,742,752,773 行） | M-05 |
| C2-14 | `src/computations/scoped_sequence_contract_test.mbt` | `verify_q04_c2_q2_custom_event_and_registry_suite` | 1259–1895 | 1319–1955 | 5 | R2 在 `try` 之内（第 1674,1732 行） | M-05 |
| C2-15 | `src/computations/scoped_sequence_host_boundary_test.mbt` | `verify_r1_allowed_host_topologies` | 257–1777 | 257–1823 | 20 | R2 在断言 `assert_guard_blocks` 的实参里（第 1225,1237,1249,1260 行） | M-05 |
| C2-16 | `src/computations/transform_contract_test.mbt` | `verify_q04_c1_t1_data_track_suite` | 68–1081 | 68–1090 | 14 | R2 在 `try` 之内（第 910 行） | M-05 |
| C2-17 | `src/computations/v21_ivm_auto_host_and_rsm_cas_test.mbt` | `run_v21_auto_create_host_matrix` | 355–881 | 355–881 | 7 | R2 在 `try` 之内（第 857 行）；同时调用 M-06 所删符号（四处读法第 2 条） | M-06 |
| C2-18 | `src/computations/v21_mealy_rsm_and_atomic_init_test.mbt` | `run_mealy_rsm_case` | 19–463 | 19–463 | 18 | R2 在 `try` 之内（第 338,407,445 行） | M-05 |
| C2-19 | `src/computations/v21_mealy_rsm_and_atomic_init_test.mbt` | `run_atomic_init_rules_case` | 659–1128 | 659–1130 | 10 | R2 在 `try` 之内（第 1054,1074 行）；同时调用 M-06 所删符号（四处读法第 2 条） | M-06 |
| C2-20 | `src/computations/v21_mealy_rsm_and_atomic_init_test.mbt` | `run_shared_event_host_match_truth_table_case` | 1326–1589 | 1328–1591 | 10 | R2 在 `try` 之内（第 1518,1553 行） | M-05 |
| C2-21 | `src/computations/v2_keyed_projection_contract_test.mbt` | `v2 KeyedProjection: factory registration, error guards & real upsert concurrent-delete race retry/escalation` | 327–607 | 327–618 | 4 | R2 在 `try` 之内（第 374,424,466 行） | M-05 |
| C2-22 | `src/declaration_taboo_fuzz_test.mbt` | `registered_taboo_cells` | 491–3957 | 491–3957 | 2 | R2 在 `try` 之内（第 1639,1647 行） | M-05 |
| C2-23 | `src/declaration_taboo_fuzz_test.mbt` | `registered_legal_twin_cells` | 3959–5030 | 3959–5030 | 19 | R2 在 `try` 之内（第 3989,3997,4077,4086,4101,4241,4326,4336,4352,4418,4425,4432,4444,4578,4792,4800,4823,4989,4997 行） | M-05 |
| C2-24 | `src/facade_test.mbt` | `facade covers v2.1 public APIs across locking, batch writes, savepoint, PII context, outbox scrubbing, and index degradation` | 1698–2057 | 1710–2073 | 3 | 同时调用 M-06 所删符号（四处读法第 2 条） | M-06 |
| C2-25 | `src/filtered_views_cascade_test.mbt` | `verify_f3_filtered_views_reactive_cascade` | 420–898 | 420–898 | 13 | R2 在 `try` 之内（第 854,868,884 行）；同时调用 M-06 所删符号（四处读法第 2 条） | M-06 |
| C2-26 | `src/insert_time_rsm_initial_state_write_api_test.mbt` | `itrsw_run` | 86–228 | 86–228 | 4 | 同时调用 M-06 所删符号（四处读法第 2 条） | M-06 |
| C2-27 | `src/merged_and_downstream_freeze_test.mbt` | `verify_m1_controller_and_counts_suite` | 316–477 | 316–477 | 4 | R2 在 `try` 之内（第 395 行） | M-05 |
| C2-28 | `src/merged_and_downstream_freeze_test.mbt` | `verify_d1_downstream_freeze_suite` | 493–885 | 493–894 | 5 | R2 在 `try` 之内（第 818 行）；同时调用 M-06 所删符号（四处读法第 2 条） | M-06 |
| C2-29 | `src/merged_and_downstream_freeze_test.mbt` | `verify_m2_merged_relation_and_common_derived_suite` | 901–1164 | 910–1175 | 8 | R2 在 `try` 之内（第 1046,1064,1068,1075 行） | M-05 |
| C2-30 | `src/merged_and_downstream_freeze_test.mbt` | `verify_c5_runtime_and_count_regressions_suite` | 1296–1813 | 1307–1827 | 19 | R2 在 `try` 之内（第 1404,1446 行） | M-05 |
| C2-31 | `src/mesh_reference_archetype_test.mbt` | `run_mesh_loops_1_and_2` | 1747–2942 | 1747–2944 | 7 | R2 在 `try` 之内（第 2724 行） | M-05 |
| C2-32 | `src/migration/execution_contract_wbtest.mbt` | `run_e1_suite_on_driver` | 394–1032 | 394–1046 | 19 | R2 在 `try` 之内（第 501,711,752,790 行） | M-05 |
| C2-33 | `src/migration/migration_destructive_fuzz_wbtest.mbt` | `run_destructive_fuzz_seed` | 580–1728 | 580–1734 | 22 | R2 在 `try` 之内（第 709,721,788 行） | M-05 |
| C2-34 | `src/migration/migration_generative_fuzz_wbtest.mbt` | `run_generative_fuzz_seed` | 530–1436 | 530–1439 | 18 | R2 在 `try` 之内（第 644,673,694,1349 行） | M-05 |
| C2-35 | `src/migration/v2_column_promotion_and_takeover_wbtest.mbt` | `run_c02_02_sqlite_promotion_suite` | 847–1219 | 856–1233 | 9 | R2 在 `try` 之内（第 1154,1178 行） | M-05 |
| C2-36 | `src/migration/v2_column_promotion_and_takeover_wbtest.mbt` | `SQLite Phase 1/Phase 2 unique constraint & managed index lifecycle boundary: kill-resume, rollback preservation, join-table & scaled PartialUnique` | 1761–2306 | 1775–2322 | 15 | R2 在 `try` 之内（第 2300 行） | M-05 |
| C2-37 | `src/now_ms_default_insert_paths_test.mbt` | `nmd_controller_run` | 318–355 | 318–355 | 6 | R1 文件名含 "insert path" | M-05 |
| C2-38 | `src/now_ms_default_insert_paths_test.mbt` | `nmd_keyed_run` | 707–739 | 707–739 | 2 | R1 文件名含 "insert path" | M-05 |
| C2-39 | `src/now_ms_default_insert_paths_test.mbt` | `nmd_host_run` | 1182–1233 | 1182–1233 | 3 | R1 文件名含 "insert path" | M-05 |
| C2-40 | `src/now_ms_default_insert_paths_test.mbt` | `nmd_relation_transform_run` | 1250–1351 | 1250–1351 | 2 | R1 文件名含 "insert path" | M-05 |
| C2-41 | `src/now_ms_default_insert_paths_test.mbt` | `nmd_ordering_run` | 1522–1597 | 1522–1597 | 6 | R1 文件名含 "insert path"；R2 在 `try` 之内（第 1575,1583 行） | M-05 |
| C2-42 | `src/now_ms_default_insert_paths_test.mbt` | `nmd_merged_run` | 1616–1651 | 1616–1651 | 3 | R1 文件名含 "insert path" | M-05 |
| C2-43 | `src/now_ms_default_insert_paths_test.mbt` | `nmd_merged_relation_run` | 1653–1727 | 1653–1727 | 4 | R1 文件名含 "insert path" | M-05 |
| C2-44 | `src/pg_full_stack_transactions_e2e_test.mbt` | `run_full_stack_tx_e2e` | 116–520 | 116–520 | 1 | 同时调用 M-06 所删符号（四处读法第 2 条） | M-06 |
| C2-45 | `src/runtime/async_hook_test.mbt` | `AsyncTaskLifecycleHook receives on_mutations_propagated even with zero computation handles across fact, storage-tx, BT, and retention paths` | 59–149 | 59–149 | 2 | 同时调用 M-06 所删符号（四处读法第 2 条） | M-06 |
| C2-46 | `src/runtime/external_process_coownership_guard_test.mbt` | `run_ep_coownership_guard_matrix` | 27–790 | 27–790 | 4 | R2 在 `try` 之内（第 551,567,582 行）；同时调用 M-06 所删符号（四处读法第 2 条） | M-06 |
| C2-47 | `src/runtime/external_process_coownership_guard_test.mbt` | `run_merged_ep_member_rsm_version_guard_case` | 806–1099 | 806–1099 | 1 | R2 在 `try` 之内（第 1082 行） | M-05 |
| C2-48 | `src/runtime/runtime_test.mbt` | `DerivedFieldGuard blocks all external entity/property/relation tamper paths and rolls back actions` | 933–1167 | 934–1168 | 10 | R2 在 `try` 之内（第 1019,1038,1055,1070,1083,1101,1113 行） | M-05 |
| C2-49 | `src/runtime/runtime_test.mbt` | `DerivedFieldGuard blocks inline foreign-key writes for OneToOne, ManyToOne, and OneToMany derived relations` | 1771–2073 | 1772–2074 | 9 | R2 在 `try` 之内（第 1901,1919,1936,1954,1971,1989 行） | M-05 |
| C2-50 | `src/runtime/v21_transactional_audit_test.mbt` | `run_tx_audit_single_dispatch_suite` | 175–573 | 175–573 | 4 | 同时调用 M-06 所删符号（四处读法第 2 条） | M-06 |
| C2-51 | `src/runtime/v21_transactional_audit_test.mbt` | `run_tx_audit_business_tx_suite` | 575–861 | 575–861 | 1 | 同时调用 M-06 所删符号（四处读法第 2 条） | M-06 |
| C2-52 | `src/runtime/v2_hierarchy_retention_audit_test.mbt` | `Controller::maintain_entity_retention SQL ROW_NUMBER() window Cap (0-SELECT direct DELETE vs ID-only subscribed propagate + bad-oracle self-check) on SQLite and PostgreSQL 18.4` | 656–852 | 660–856 | 3 | R1 单元名含 "direct delete" | M-05 |
| C2-53 | `src/runtime/v2_properties_and_routing_test.mbt` | `Properties + RecordPatch full pipeline, DerivedFieldGuard precision, same-table coexistence without false cycles, and consolidated event` | 246–814 | 246–814 | 5 | R2 在 `try` 之内（第 683 行） | M-05 |
| C2-54 | `src/runtime/v2_properties_and_routing_test.mbt` | `RecordPatch unowned-column rejection, _isDeleted_ hard delete, and Relation Properties` | 865–1125 | 865–1125 | 6 | R2 在 `try` 之内（第 1073,1092 行）；R4 D-13 (i) | M-04 第 (5) 步 |
| C2-55 | `src/runtime/v2_properties_and_routing_test.mbt` | `External ComputationBinding Invariant A: external ComputationBinding(Relation) guards inline FK on ManyToOne, OneToMany, OneToOne, and MergedEntity members` | 1612–1857 | 1612–1857 | 10 | R2 在 `try` 之内（第 1743,1766,1788,1808,1829 行） | M-05 |
| C2-56 | `src/runtime/v2_properties_and_routing_test.mbt` | `run_d_c7_01_invariant_c_on_driver` | 1917–2253 | 1917–2253 | 8 | R2 在 `try` 之内（第 2168,2203,2236 行） | M-05 |
| C2-57 | `src/runtime/v2_update_policy_pushdown_test.mbt` | `run_runtime_update_policy_pushdown_suite` | 364–808 | 364–808 | 13 | 同时调用 M-06 所删符号（四处读法第 2 条） | M-06 |
| C2-58 | `src/v21_batch_create_and_facade_test.mbt` | `run_batch_create_full_stack` | 8–313 | 8–313 | 4 | R1 单元名含 "batch create"；R1 文件名含 "batch create"；R2 在 `try` 之内（第 281 行）；同时调用 M-06 所删符号（四处读法第 2 条） | M-06 |
| C2-59 | `src/v21_batch_create_and_facade_test.mbt` | `run_batch_260_benchmark` | 327–459 | 327–459 | 4 | R1 文件名含 "batch create" | M-05 |
| C2-60 | `src/v21_batch_create_and_facade_test.mbt` | `top-level @axiom facade re-exports unsupported index method degradation helpers and ManagedRuntime config` | 473–538 | 473–538 | 1 | R1 文件名含 "batch create" | M-05 |
| C2-61 | `src/v21_record_reader_and_policy_test.mbt` | `run_record_reader_all_8_types_suite` | 203–564 | 203–564 | 4 | 同时调用 M-06 所删符号（四处读法第 2 条） | M-06 |
| C2-62 | `src/v21_record_reader_and_policy_test.mbt` | `run_policy_decision_and_action_rejected_suite` | 566–1641 | 566–1641 | 1 | 同时调用 M-06 所删符号（四处读法第 2 条） | M-06 |
| C2-63 | `src/v21_related_record_lock_test.mbt` | `PostgreSQL RelatedRecordLock deterministic zero AB-BA deadlock and FK drift TOCTOU retry convergence` | 779–1284 | 783–1290 | 7 | 同时调用 M-06 所删符号（四处读法第 2 条） | M-06 |
| C2-64 | `src/v2_patch_and_rsm_contracts_test.mbt` | `run_patch_eval_div_mod_zero_parity_suite` | 19–662 | 19–662 | 4 | R2 在 `try` 之内（第 446,469 行） | M-05 |
| C2-65 | `src/v2_patch_and_rsm_contracts_test.mbt` | `run_computation_context_encapsulation_negative_suite` | 1246–1564 | 1260–1579 | 3 | R2 在 `try` 之内（第 1548 行）；R4 R-07 的单元（复评 c36） | M-04 第 (3) 步 |
| C2-66 | `src/vertical_spine_e2e_test.mbt` | `e2e vertical spine: unidirectional data flow DerivedFieldGuard across direct writes, actions, derived entities, and derived relation inline FKs` | 2079–2451 | 2082–2454 | 12 | R1 单元名含 "direct write"；R2 在 `try` 之内（第 2294,2311,2325,2357,2370,2381,2397,2428,2438 行） | M-05 |
