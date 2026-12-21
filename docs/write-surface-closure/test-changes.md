# 允许变更清单（REQ-07）

本文件是契约 3 的允许变更清单，由删除写面的各步追加。四节：第一类（只替换数据进入方式）、第二类（以被关闭写面为被测对象）、可执行文档、新增测试文件（设计契约 3）。四节之外被改动的测试文件即失败。

- 基线：`e225a67`（本分支在 M-01 第 4 步之前的提交，产品代码与它相同，测试文件也与它相同：`git diff --stat e225a67 b62855c -- src` 为空）。下文的「基线行」指该提交上的行号。
- 单元：测试文件里一个顶层 `test` 块或一个顶层函数。人口取删除符号之后编译器的报错位置，不以检索代替。

## 第一类：只替换数据进入方式

（M-01 第 4 步没有第一类单元。）

### M-03 第 (1) 步：44 个存储写方法加闸

- **文件名单。** `git diff --name-only a54b1dd 254b1e4 -- '*_test.mbt' '*_wbtest.mbt' '*.mbt.md' ':!docs/**'`，共 59 个文件。
- **唯一的记号。** 44 个加闸方法（`population.md` 3.6 的 SW-001–SW-044）的调用处多一个 `@kernel.Cap::mint()` 实参，再经 `moon fmt`。
- **证据。** 反向替换脚本是 `evidence/cycle-25/gate/05-reverse.py`，比对输出在 `05-reverse-compare.txt`。
- **与 M-01 第二类重叠的文件。** `src/pg_retention_and_atomic_test.mbt` 同时含 M-01 的第二类单元 W2-C 和本步的一处能力实参。它反向还原后，与 `a54b1dd` 上的版本逐字节相同。

### M-03 第 (2) 步：存储访问器、两个 driver 访问器与 `with_transaction` 加闸

- **文件名单。** `git diff --name-only 808fc15 7b20b6c -- '*_test.mbt' '*_wbtest.mbt' ':!docs/**'`，共 79 个文件（可执行文档 `README.mbt.md` 见「可执行文档」一节）。
- **记号。** 只有下列几种，再经 `moon fmt`：
  - 经 `Controller` 公开字段的读 `X.storage` 改为访问器调用 `X.storage(@kernel.Cap::mint())`（访问器名 `storage`）；
  - `with_transaction(`、`.driver(`、`.read_replica_driver(` 的调用处多一个 `@kernel.Cap::mint()` 实参；
  - 基线上用根门面重导出的 3 个文件（`src/facade_test.mbt`、`src/mesh_reference_archetype_test.mbt`、`src/v2_routing_realtime_hierarchy_e2e_test.mbt`），`@axiom.with_transaction(` 改为 `@driver.with_transaction(`。
- **证据。** 反向替换脚本是 `evidence/cycle-27/gate/05-reverse.py`（设计契约 3 B 类第 1–3 条，按此顺序；访问器名是脚本里的常量），比对脚本与输出是 `05-reverse-compare.sh`、`05-reverse-compare.txt`。基线测试与可执行文档中 `.storage(` 出现 0 次，在同一输出的开头。
- **与 M-01 第二类重叠的文件。** M-01 改过的两个文件（W2-A/B、W2-C）本步也有改动；它们按上面三条还原后，与第 (1) 步提交 `254b1e4` 按第 (1) 步的规则还原的结果逐字节相同（同一输出末段）。

### M-03 第 (3) 步：三个大对象存储访问器加闸

- **文件名单。** `git diff --name-only d8989bb a23bfa2 -- '*_test.mbt' '*_wbtest.mbt' '*.mbt.md' ':!docs/**'` 中的既有文件，共 2 个：`src/runtime/v2_replica_telemetry_blob_test.mbt`（1 处）、`src/storage/v2_idempotency_and_blob_test.mbt`（2 处）。同一命令列出的另两个文件是新增的，见「新增测试文件」。
- **唯一的记号。** `.blob_store()` 的调用处多一个 `@kernel.Cap::mint()` 实参（设计契约 3 B 类第 2 条）。`ensure_blob_store` 在测试与可执行文档里没有调用；两个 `set_blob_store` 在测试与可执行文档里没有调用，删除它们不改任何测试。
- **证据。** 反向替换沿用 `evidence/cycle-27/gate/05-reverse.py`，比对输出在 `evidence/cycle-28/lane-a/05-reverse-compare.txt`。

### M-04 第 (1) 步：六个管道函数与 `Scheduler` 的两个构造函数、四个运行方法加闸

- **文件名单。** `git diff --name-only 777da16 6d24f13 -- '*_test.mbt' '*_wbtest.mbt' '*.mbt.md' ':!docs/**'`，共 7 个既有文件：`src/async_computations/async_hygiene_compat_test.mbt`（3 处）、`src/computations/computation_generative_fuzz_test.mbt`（3 处）、`src/computations/scoped_sequence_contract_test.mbt`（12 处）、`src/computations/scoped_sequence_host_boundary_test.mbt`（13 处）、`src/computations/state_machine_contract_test.mbt`（4 处）、`src/runtime/pg_transaction_protocol_test.mbt`（3 处）、`src/runtime/v2_replica_telemetry_blob_test.mbt`（1 处）。处数是该文件中 `@kernel.Cap::mint()` 在两个提交间的增量，合计 39。可执行文档与 `src/write_model_prototype/` 没有调用这 12 个符号，未改。
- **唯一的记号。** 12 个加闸符号（`Controller::run_in_retryable_framework_transaction`、`propagate_mutations_in_tx`、`propagate_mutations_with_phase1_in_tx`、`notify_before_commit_in_tx`、`claim_idempotency_in_tx`、`finish_idempotency_in_tx`，`Scheduler::new`、`new_with_schema`、`initialize_all_with_async_hooks`、`initialize_all`、`propagate_with_async_hooks`、`propagate`）的调用处多一个 `@kernel.Cap::mint()` 实参，再经 `moon fmt`（设计契约 3 B 类第 2 条）。
- **证据。** 反向替换沿用 `evidence/cycle-27/gate/05-reverse.py`；在 `6d24f13` 上的比对输出除提交号外与 `evidence/cycle-28/lane-a/05-reverse-compare.txt` 逐字节相同（`evidence/cycle-35/gates.txt`「contract 3 class B」一节）。7 个文件都在「与基线逐字节相同」的 92 个之中。

### M-04 第 (2) 步：`ComputationContext::new` 与 `ComputationContext::set_internal_state` 加闸

- **文件名单。** `git diff --name-only 902f660 f1e0dd4 -- '*_test.mbt' '*_wbtest.mbt' '*.mbt.md' ':!docs/**'`，共 11 个既有文件：`src/async_computations/async_concurrency_and_retry_test.mbt`（2 处）、`src/async_computations/scheduled_trigger_test.mbt`（3 处）、`src/computations/computations_test.mbt`（1 处）、`src/computations/scoped_sequence_contract_test.mbt`（2 处）、`src/computations/scoped_sequence_host_boundary_test.mbt`（1 处）、`src/computations/state_machine_contract_test.mbt`（2 处）、`src/computations/v2_keyed_projection_contract_test.mbt`（2 处）、`src/computations/v2_sequence_range_and_realtime_timer_test.mbt`（3 处）、`src/runtime/runtime_test.mbt`（1 处）、`src/v2_patch_and_rsm_contracts_test.mbt`（1 处）、`src/vertical_spine_e2e_test.mbt`（3 处）。处数是该文件中 `@kernel.Cap::mint()` 在两个提交间的增量，合计 21。可执行文档与 `src/write_model_prototype/` 没有调用这两个符号，未改。
- **唯一的记号。** 两个加闸符号的调用处多一个 `@kernel.Cap::mint()` 实参，再经 `moon fmt`（设计契约 3 B 类第 2 条）。
- **证据。** 反向替换沿用 `evidence/cycle-27/gate/05-reverse.py`；在 `f1e0dd4` 上自 `e225a67` 起改动或新增的文件 99 个：相同 93、与基线不同 3、新增 3（`evidence/cycle-36/gates.txt`「contract 3 class B」一节）。与 `evidence/cycle-28/lane-a/05-reverse-compare.txt` 相比只多一个相同的文件 `src/runtime/runtime_test.mbt`，它在本步第一次被改动。11 个文件都在相同的 93 个之中。
- **R-07 第一个分支。** 21 处的逐处判定在 `evidence/cycle-36/r07-branch-1.md`；触发的 1 个单元同时列在下文「第二类」的「M-04 第 (2) 步」一节，它所在文件的改动同样只有一处能力实参，反向还原后与基线逐字节相同。

### M-05 第 (1a) 步：直写单元的划分（第一类 273 个）

本步只划分，不改测试；改写在 M-05 第 (1b) 步。

- **人口。** 在 `296daad` 的导出副本上，把 `Controller` 的 7 个直写方法和 `ManagedRuntime` 的 2 个转发改名，然后循环 `moon check`，直到不再报错。每一处「类型没有该方法」（4015）都记作一个调用处。共 2476 处，分布在 107 个文件、339 个单元；接收者是 `Controller` 的 2450 处，是 `ManagedRuntime` 的 26 处。native 与 js 报出的调用处相同。在基线 `e225a67` 上重跑，每个文件的调用处数只在两个文件不同，都是 M-01 改过的：`v21_bt_hooks_and_atomic_baseline_test.mbt` 少 2 处，新增文件 `atomic_baseline_dispatch_in_business_transaction_test.mbt` 多 2 处。脚本是 `evidence/cycle-38/lane-a/census.py`，输出在同目录 `census/`，与基线的比较在 `census/baseline-crosscheck.txt`。
- **划分。** 按契约 3「两类的划分」R1–R4 与「四处读法」划分，脚本是 `evidence/cycle-38/lane-a/classify.py`，全表在 `division/units.tsv`，计数在 `division/summary.txt`。
  - R1：单元名或文件名规范化后做子串匹配。
  - R2 按字面读：只认断言的实参、`try` / `try?` / `try!` 之内、后接含断言的 `catch` 三种位置。先 `let` 绑定、后断言的不算，作 `match` / `guard` 主体的也不算。
  - R3：在 M-05 不命中，因为每个被删符号都有同名同参的 `TestWriter` 方法，`ManagedRuntime` 的两个转发也一样（四处读法第 3 条）。
  - R4：D-13 (i) 的单元与 R-07 的单元。D-11 的两个夹具和 D-14 的单元里没有直写调用处，不在这 339 个单元里。
- **下表各单元的属性。** R1–R4 都不命中，不在可执行文档里，也不调用 M-06 所删的符号。M-05 第 (1b) 步把它们的直写改为同名同参的测试支撑入口（契约 3 B 类第 4、5 条）。
- **一处读法上的边界。** C1 中 `src/computations/v21_mealy_rsm_and_atomic_init_test.mbt` 第 625 行的调用包在 `Ok(...)` 里。`catch` 接在 `Ok(...)` 上，分支只有 `e => Err(e)`，不含断言；结果先绑定到 `res`，再作 `match` 主体。按字面读，它不命中 R2。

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

## 第二类：以被关闭写面为被测对象

### M-04 第 (2) 步：R-07 第一个分支触发的单元

加闸的符号：`ComputationContext::set_internal_state`（本步，符号未删除）。按设计 R-07 第一个分支转入本类；判定见 `evidence/cycle-36/r07-branch-1.md` 第 18 行。

| 单元 | 文件 | 所在包 | 行（基线 `e225a67`） | 行（`f1e0dd4`） | 调用位置 |
|---|---|---|---|---|---|
| `run_computation_context_encapsulation_negative_suite` | `src/v2_patch_and_rsm_contracts_test.mbt` | 根包 | 1246–1564 | 1260–1579 | 第 1448 行（基线 1434），在经 `ComputationCallbacks::register_custom_handlers` 注册的 Custom 回调 `encap_prop_custom_cb` 之内，模式 `forbid_non_internal_dict` |

- **涉及该调用的断言组。** 回调以非 `__axiom_` 键 `user_namespace_key` 调用 `set_internal_state`；单元断言该模式下的派发报 `DerivedFieldWriteForbidden`（`f1e0dd4` 第 1545–1570 行的循环，基线 1530–1555），以及全部被拒的尝试之后 `user_namespace_key` 没有值（`f1e0dd4` 第 1578 行，基线 1563）。
- **本步的改动。** 只在第 1449 行加一个 `@kernel.Cap::mint()` 实参；断言未改。
- **反向还原。** 该文件按契约 3 B 类还原后与基线逐字节相同。
- **测试结果。** `ci.sh` 在 `f1e0dd4` 上通过（native、js；SQLite 与 PostgreSQL 两次运行都在该测试块内）。
- **处置。** 待独立评审（主 agent 第 36 圈的回答，出处见 `retro.md` 本圈工作者条目）。

### M-01 第 4 步：删除 `Controller` 与 `BusinessTransactionScope` 上的四个原子写方法

被删除的符号：`Controller::atomic_increment`、`Controller::atomic_compare_and_set`、`BusinessTransactionScope::atomic_increment`、`BusinessTransactionScope::atomic_compare_and_set`。

人口：在本步删除提交的父提交上只删这四个方法，`moon check --deny-warn` 在 native 与 js 上各报 10 处 `[4015]`（`evidence/cycle-5/01-compiler-population-native.txt`、`01-compiler-population-js.txt`，两份报错位置相同），落在下面 3 个单元里。3 个单元都按 R3 归第二类（这四个方法没有测试支撑入口可换，D-07）。

| 单元 | 文件 | 基线行 | 报错位置（基线行） |
|---|---|---|---|
| W2-A `run_atomic_baseline_suite` | `src/async_computations/v21_bt_hooks_and_atomic_baseline_test.mbt` | 647–1077 | 919、927、949、1026、1054 |
| W2-B `run_bt_with_savepoint_suite` | 同上 | 1080–1420 | 1241、1276、1289 |
| W2-C `run_real_dict_interop_on_driver` | `src/pg_retention_and_atomic_test.mbt` | 717–806 | 774、786 |

两个文件的全部改动都落在这三个单元的行范围内（`git diff -U0` 的每个块头都在上表行范围内）；调用它们的 `async test` 块、`build_atomic_baseline_schema` 与文件里其它单元一行未改。

#### W2-A `run_atomic_baseline_suite`

单元的第 1、2 段（基线 647–890 行）用交互内的 `ActionWriteContext` 原子写，不涉及被删符号，未改。第 3、4 段（基线 892–1076 行）用业务事务作用域上的原子写，整段移出本单元，迁入新文件 `src/async_computations/atomic_baseline_dispatch_in_business_transaction_test.mbt`（见「新增测试文件」）。没有留在本单元里迁移，是因为迁移需要新的交互声明，而本单元的 schema 由另一个顶层函数 `build_atomic_baseline_schema` 构造，改它会越出本单元。

迁入方式：每个原来的业务事务闭包，改为在同样名字、同样默认隔离级的业务事务里经 `bt.dispatch` 派发一个交互，交互的处理器用 `ActionWriteContext` 按原顺序做同样的写（同样的记录、属性、增量、期望值与 `note` 文本）。新文件的 schema 复刻了原 schema 中这两段用到的两个实体、Outbox 与两个定时触发器（名字相同），只是交互换成了复刻写序列的三个。原来写在闭包里的比较设置返回值断言，改为处理器把返回值存进一个外部数组、派发之后断言该数组。

| 组 | 基线行 | 原断言表达的行为 | 处置 | 迁入位置（新文件行） | 理由 |
|---|---|---|---|---|---|
| A1 | 892–994 | 同一事务内先原子自增 `balance`、再比较设置 `fence`（10→11，断言成功），再两次更新 `note`：第一条 Outbox 行的 `old_record` 是事务开始前的值（200、10、`bt_init`），载荷是两次原子写之后的值（275、11）；第二条 Outbox 行的 `old_record` 是第一次更新之后的值（275、11、`bt_step_1`） | 迁到交互派发 | 232–302（播种 233–254，派发 256–270，`cas_results == [true]` 在 271，Outbox 断言在 273–302） | 「原子写与其后更新在同一事务里，第一条更新事件带事务前基线」是应用经交互仍可达的行为；基线由 `ActionWriteContext` 在同一处理器内维护，断言行逐行保留 |
| A2 | 996–1007 | 账本任务的触发器代次随 `fence` 变为 11；盲任务（计划不需要完整旧记录）在原子自增 `fence`（+2）后接无关更新，触发器代次变为 12 | 迁到交互派发 | 304–315 | 同上；盲任务一侧验证原子写基线迫使完整快照、从而重新武装触发器，这一规则属于基线与触发器，不属于被删持有者 |
| A3 | 1009–1020 | 推进时钟、排空到期触发器后，盲任务的触发器为 `Fired` | 随段迁移（不涉及被删符号，是 A4、A5 的前置） | 317–328 | 与 A4、A5 同一夹具状态，一并迁移；断言行不变 |
| A4 | 1022–1048 | 比较设置失败（999→1000，断言返回 `false`）后接无关更新，不得把已触发的触发器重新置为待触发 | 迁到交互派发 | 330–354（返回值断言在 348，状态断言在 349–354） | 「失败的原子写不留基线、不重新武装」是交互内原子写仍可达的行为；新增交互 `AtomicBlindCasAndUpdate` 复刻该写序列 |
| A5 | 1050–1076 | 原子自增成功（+1）后接无关更新，必须把 `Fired` 的触发器重新置为 `Pending`，代次 13 | 迁到交互派发 | 356–380 | 同上；新增交互 `AtomicBlindIncAndUpdate` |

已有覆盖的对照：本单元第 1、2 段经 `ctrl.dispatch` 覆盖了交互内原子写的基线，但没有覆盖「在业务事务内派发」这一维，也没有覆盖 `Fired` 触发器的不重新武装与重新武装（A4、A5），所以没有以「已有等价覆盖」代替迁移。

隔离级：新文件里的三个业务事务保持默认 `ReadCommitted`。`Controller::dispatch` 对这三个交互实际采用 `ReadCommitted`（该 schema 的 `max_binding_isolation` 为 `ReadCommitted`，`evidence/cycle-5/02-dispatch-isolation-probe.txt`），所以事务内派发不比直接派发弱。

#### W2-B `run_bt_with_savepoint_suite`

改动：删除三处作用域原子写调用（外层对 `sp_a1.balance` +30；savepoint 内对 `sp_a1.fence` +9、对 `sp_a2.balance` +99）与两行只观察外层 +30 的断言；四处注释改为描述剩下的写序列。其余写入与断言不变。

依据的事实：处理器拿到的 `ActionWriteContext` 每次派发新建自己的基线表（`src/runtime/controller.mbt` 3395 行 `tx_baseline_snapshots: Map([])`），不与作用域共享；作用域上那份基线表唯一的写者就是被删的两个方法（`evidence/cycle-5/04-scope-baseline-state-without-writers.txt`）。因此「作用域基线表跨 savepoint 保存与恢复」在保留的入口下没有写者，不可达。

| 组 | 基线行 | 原断言表达的行为 | 处置 | 理由 |
|---|---|---|---|---|
| B1 | 1241–1248 的调用；断言 1394（载荷 `balance == 530`）、1402（`changed_keys` 含 `balance`） | 外层原子写在作用域上留下的基线，经过一次回滚的 savepoint 之后仍完整，被外层随后的更新带进事件 | 随写面删除：删调用与这两行断言 | 被观察的是作用域基线表本身；该表在保留入口下没有写者。交互内的原子写有自己的、随派发结束的基线表，不存在「跨 savepoint 的作用域基线」这一对应物 |
| B2 | 1276–1283 的调用；断言 1393、1395（`old_record.fence == 1`、载荷 `fence == 1`）、1404（`changed_keys` 不含 `fence`） | savepoint 内的原子写与消费基线的更新回滚之后，作用域基线恢复到 savepoint 之前，不含 `fence` | 随写面删除：删调用；断言行保留不变 | 理由同 B1。保留的断言仍然成立，现在观察的是「savepoint 内对 `sp_a1` 的更新回滚后，外层更新的旧值与载荷不含它」，属于作用域直写（M-06 处置），不再观察被删写面 |
| B3 | 1289–1296 的调用；断言 1409–1419（`sp_a2` 事件旧值与新值 `balance == 800`、`changed_keys` 只有 `note`） | savepoint 内对 `sp_a2` 的原子写回滚之后，作用域上不留「幻影基线」 | 随写面删除：删调用；断言行保留不变 | 理由同 B1。保留的断言仍然成立，现在只观察外层对 `sp_a2` 的普通更新 |

单元内其余断言（回滚的派发不进 `dispatch_results`、不跑 post-commit；回滚的作业不在库、Outbox、外部过程命令与定时触发器里；`a1_ob` 条数、`old_record.balance == 500` 与载荷 `note`，基线 1391、1392、1396 行；`a1_ev` 条数与含 `note`，1401、1403 行）不涉及被删符号，不变。

本单元的测试块名（基线 1423 行）写着「restores tx_baseline_snapshots」，按本步范围不改（它不在人口内）；与之对应的生产侧状态见工作者提案。

#### W2-C `run_real_dict_interop_on_driver`

改动：在单元自己构造的 schema 里增加两个交互 `CasGlobalSeq`、`BumpItemVersion`，注册处理器分别做 `ActionWriteContext::atomic_compare_and_set`（全局键 `global_seq`，3→10）与 `ActionWriteContext::atomic_increment`（`Item.version` +4），把返回值存进外部数组；原来的两个 `Controller` 调用改为派发这两个交互，并断言派发无错误。一处注释改为点名 `ActionWriteContext`。交互声明与处理器在当前第 731–778 行。

| 组 | 基线行 | 原断言表达的行为 | 处置 | 迁入位置（当前行） | 理由 |
|---|---|---|---|---|---|
| C1 | 772–784 | 运行时一侧对全局键的比较设置返回 `true`，存储层随后读到同一行的新值 10 | 迁到交互派发 | 817–827（返回值断言 `cas_results == [true]` 在 823） | 被断言的是「运行时的原子写与存储层、`get_global_value` 读的是同一张 `_RealDictionary_` 表的同一行」，交互内的原子写同样经这张表；返回值与读回值两条断言都保留 |
| C2 | 785–806 | 运行时一侧对记录字段原子自增返回 `Int(5)`，随后读到的值一致 | 迁到交互派发 | 828–845（返回值断言 `increment_results == [Int(5)]` 在 835） | 同上 |

### 计数与耗时（R-06 校准）

- 第二类单元 3 个；涉及被删符号的断言组 10 个（A1–A5、B1–B3、C1–C2，其中 A3 是随段迁移的前置组）。
- 处置：迁到交互派发 7 组（A1–A5、C1、C2），随写面删除 3 组（B1–B3）。留在测试支撑入口 0 组（D-07 不为原子写提供该入口）。
- 被删除的断言 2 行（B1）；被删除的测试块 0 个；测试总数相对基线只增不减（新增 1 个测试块，见下节）。
- 耗时：读三个单元与相关生产代码并逐组裁定约 25 分钟（含核对 `ActionWriteContext` 基线表是否与作用域共享），改写与运行约 20 分钟；即每组裁定约 2–3 分钟，改写另计。

### M-05 第 (1a) 步：直写单元的划分（第二类 66 个）

人口、脚本与读法见上文「第一类」的「M-05 第 (1a) 步」一节。第二类是单元的属性，单元只裁定一次（四处读法第 2 条）。「裁定在」一列写的就是在哪一步裁定。

- **M-05：44 个。** M-05 自己的规则命中、又不与 M-06 重叠的单元共 46 个，其中 2 个由决定指定在 M-04 裁定，所以是 46 − 2 = 44。这 44 个里有 6 个是可执行文档的单元（四处读法第 4 条）。
- **M-04：2 个。** 两个单元都是整个单元在 M-04 裁定一次，M-05 第 (1b) 步只对它们做同名同参的改写。
  - C2-54：D-13 (i) 的单元，在 M-04 第 (5) 步裁定，依据是设计第 6 节 M-05 (1b)。
  - C2-65：R-07 的单元（复评 c36），在 M-04 第 (3) 步裁定，其中对 `Controller` 直写的断言组也在那一步裁定。加闸的那一组按契约 3 C 类「留在加闸的入口」的两个条件处置，直写的各组按原有的三种处置。判断数计入 M-04 第 (3) 步。
  - 这两项排法出自主 agent 第 38 圈对 A 路提问的回答，记录在 `evidence/cycle-38/lane-a/retro-entry.md`。
- **M-06：20 个。** 这 20 个单元同时调用 M-06 所删的符号，在 M-06 裁定一次；M-05 第 (1b) 步只改写它们对 `Controller` 的调用（四处读法第 2 条）。其中 6 个也命中 M-05 自己的规则（R1 或 R2），另外 14 个按 M-05 自己的规则属第一类。
- **R2 命中处。** 下表「命中的条目」一列写出 `296daad` 上的行号，可用 `division/units.tsv` 复核。`src/v21_related_record_lock_test.mbt` 的 C2-63 另有 3 处直写后接 `catch`，分支只 `raise`，按夹具处理（R2 的规定），不算命中。

| # | 文件 | 单元 | 基线行 | `296daad` 行 | 调用处 | 命中的条目 | 裁定在 |
|---|---|---|---|---|---|---|---|
| C2-01 | `README.mbt.md` | `readme: open schema modules, decimal check constraint, and relational IVM` | 56–327 | 56–327 | 4 | R2 在 `try` 之内（第 251 行）；可执行文档（四处读法第 4 条） | M-05 |
| C2-02 | `README.mbt.md` | `readme: backward inference, replica routing, secret redaction, blob offload, and PII erasure` | 336–489 | 336–489 | 1 | 可执行文档（四处读法第 4 条） | M-05 |
| C2-03 | `README.mbt.md` | `readme: record state machine, fenced external process, outbox, and scheduled triggers` | 500–700 | 500–700 | 2 | 可执行文档（四处读法第 4 条） | M-05 |
| C2-04 | `README.mbt.md` | `readme: modular V1 to V2 online migration with Keyset takeover` | 709–865 | 709–865 | 4 | 可执行文档（四处读法第 4 条） | M-05 |
| C2-05 | `README.mbt.md` | `readme: v2.1 schema codec, idempotent replay, exists semi-join, and batch lookup hydration` | 874–1200 | 874–1200 | 2 | 可执行文档（四处读法第 4 条） | M-05 |
| C2-06 | `README.mbt.md` | `readme: application-supplied record ids` | 1216–1236 | 1216–1236 | 2 | 可执行文档（四处读法第 4 条） | M-05 |
| C2-07 | `src/async_computations/async_concurrency_and_retry_test.mbt` | `Real PostgreSQL multi-connection concurrent handle_async_return delivery (same-task race, dual-order same-partition race, TOCTOU stale-overwrite prevention, and 5-way reverse-order deadlock freedom)` | 117–842 | 117–842 | 9 | R2 在 `try` 之内（第 697 行） | M-05 |
| C2-08 | `src/async_computations/async_freshness_and_orphan_test.mbt` | `run_c1_s5_orphan_parking_and_displacement` | 1183–2112 | 1183–2112 | 24 | 同时调用 M-06 所删符号（四处读法第 2 条） | M-06 |
| C2-09 | `src/async_computations/external_process_test.mbt` | `run_c03_full_lifecycle_suite` | 1084–1818 | 1084–1832 | 3 | R2 在 `try` 之内（第 1142,1163 行） | M-05 |
| C2-10 | `src/async_computations/v21_bt_hooks_and_atomic_baseline_test.mbt` | `run_bt_direct_hooks_suite` | 195–504 | 195–504 | 1 | 同时调用 M-06 所删符号（四处读法第 2 条） | M-06 |
| C2-11 | `src/async_computations/v21_bt_hooks_and_atomic_baseline_test.mbt` | `run_bt_with_savepoint_suite` | 1080–1420 | 894–1208 | 2 | 同时调用 M-06 所删符号（四处读法第 2 条） | M-06 |
| C2-12 | `src/computations/agg_differential_oracle_test.mbt` | `run_m01_agg_diff_oracle_seed` | 1979–2879 | 1998–2898 | 6 | 同时调用 M-06 所删符号（四处读法第 2 条） | M-06 |
| C2-13 | `src/computations/scoped_sequence_contract_test.mbt` | `verify_q04_c2_q1_scoped_sequence_suite` | 29–1243 | 29–1303 | 37 | R2 在 `try` 之内（第 693,742,752,773 行） | M-05 |
| C2-14 | `src/computations/scoped_sequence_contract_test.mbt` | `verify_q04_c2_q2_custom_event_and_registry_suite` | 1267–1895 | 1327–1955 | 5 | R2 在 `try` 之内（第 1674,1732 行） | M-05 |
| C2-15 | `src/computations/scoped_sequence_host_boundary_test.mbt` | `verify_r1_allowed_host_topologies` | 277–1777 | 277–1823 | 20 | R2 在断言 `assert_guard_blocks` 的实参里（第 1225,1237,1249,1260 行） | M-05 |
| C2-16 | `src/computations/transform_contract_test.mbt` | `verify_q04_c1_t1_data_track_suite` | 82–1081 | 82–1090 | 14 | R2 在 `try` 之内（第 910 行） | M-05 |
| C2-17 | `src/computations/v21_ivm_auto_host_and_rsm_cas_test.mbt` | `run_v21_auto_create_host_matrix` | 356–881 | 356–881 | 7 | R2 在 `try` 之内（第 857 行）；同时调用 M-06 所删符号（四处读法第 2 条） | M-06 |
| C2-18 | `src/computations/v21_mealy_rsm_and_atomic_init_test.mbt` | `run_mealy_rsm_case` | 20–463 | 20–463 | 18 | R2 在 `try` 之内（第 338,407,445 行） | M-05 |
| C2-19 | `src/computations/v21_mealy_rsm_and_atomic_init_test.mbt` | `run_atomic_init_rules_case` | 660–1128 | 660–1130 | 10 | R2 在 `try` 之内（第 1054,1074 行）；同时调用 M-06 所删符号（四处读法第 2 条） | M-06 |
| C2-20 | `src/computations/v21_mealy_rsm_and_atomic_init_test.mbt` | `run_shared_event_host_match_truth_table_case` | 1327–1589 | 1329–1591 | 10 | R2 在 `try` 之内（第 1518,1553 行） | M-05 |
| C2-21 | `src/computations/v2_keyed_projection_contract_test.mbt` | `v2 KeyedProjection: factory registration, error guards & real upsert concurrent-delete race retry/escalation` | 328–607 | 328–618 | 4 | R2 在 `try` 之内（第 374,424,466 行） | M-05 |
| C2-22 | `src/declaration_taboo_fuzz_test.mbt` | `registered_taboo_cells` | 492–3957 | 492–3957 | 2 | R2 在 `try` 之内（第 1639,1647 行） | M-05 |
| C2-23 | `src/declaration_taboo_fuzz_test.mbt` | `registered_legal_twin_cells` | 3960–5030 | 3960–5030 | 19 | R2 在 `try` 之内（第 3989,3997,4077,4086,4101,4241,4326,4336,4352,4418,4425,4432,4444,4578,4792,4800,4823,4989,4997 行） | M-05 |
| C2-24 | `src/facade_test.mbt` | `facade covers v2.1 public APIs across locking, batch writes, savepoint, PII context, outbox scrubbing, and index degradation` | 1699–2057 | 1711–2073 | 3 | 同时调用 M-06 所删符号（四处读法第 2 条） | M-06 |
| C2-25 | `src/filtered_views_cascade_test.mbt` | `verify_f3_filtered_views_reactive_cascade` | 421–898 | 421–898 | 13 | R2 在 `try` 之内（第 854,868,884 行）；同时调用 M-06 所删符号（四处读法第 2 条） | M-06 |
| C2-26 | `src/insert_time_rsm_initial_state_write_api_test.mbt` | `itrsw_run` | 87–228 | 87–228 | 4 | 同时调用 M-06 所删符号（四处读法第 2 条） | M-06 |
| C2-27 | `src/merged_and_downstream_freeze_test.mbt` | `verify_m1_controller_and_counts_suite` | 317–477 | 317–477 | 4 | R2 在 `try` 之内（第 395 行） | M-05 |
| C2-28 | `src/merged_and_downstream_freeze_test.mbt` | `verify_d1_downstream_freeze_suite` | 494–885 | 494–894 | 5 | R2 在 `try` 之内（第 818 行）；同时调用 M-06 所删符号（四处读法第 2 条） | M-06 |
| C2-29 | `src/merged_and_downstream_freeze_test.mbt` | `verify_m2_merged_relation_and_common_derived_suite` | 902–1164 | 911–1175 | 8 | R2 在 `try` 之内（第 1046,1064,1068,1075 行） | M-05 |
| C2-30 | `src/merged_and_downstream_freeze_test.mbt` | `verify_c5_runtime_and_count_regressions_suite` | 1302–1813 | 1313–1827 | 19 | R2 在 `try` 之内（第 1404,1446 行） | M-05 |
| C2-31 | `src/mesh_reference_archetype_test.mbt` | `run_mesh_loops_1_and_2` | 1750–2942 | 1750–2944 | 7 | R2 在 `try` 之内（第 2724 行） | M-05 |
| C2-32 | `src/migration/execution_contract_wbtest.mbt` | `run_e1_suite_on_driver` | 395–1032 | 395–1046 | 19 | R2 在 `try` 之内（第 501,711,752,790 行） | M-05 |
| C2-33 | `src/migration/migration_destructive_fuzz_wbtest.mbt` | `run_destructive_fuzz_seed` | 581–1728 | 581–1734 | 22 | R2 在 `try` 之内（第 709,721,788 行） | M-05 |
| C2-34 | `src/migration/migration_generative_fuzz_wbtest.mbt` | `run_generative_fuzz_seed` | 531–1436 | 531–1439 | 18 | R2 在 `try` 之内（第 644,673,694,1349 行） | M-05 |
| C2-35 | `src/migration/v2_column_promotion_and_takeover_wbtest.mbt` | `run_c02_02_sqlite_promotion_suite` | 848–1219 | 857–1233 | 9 | R2 在 `try` 之内（第 1154,1178 行） | M-05 |
| C2-36 | `src/migration/v2_column_promotion_and_takeover_wbtest.mbt` | `SQLite Phase 1/Phase 2 unique constraint & managed index lifecycle boundary: kill-resume, rollback preservation, join-table & scaled PartialUnique` | 1762–2306 | 1776–2322 | 15 | R2 在 `try` 之内（第 2300 行） | M-05 |
| C2-37 | `src/now_ms_default_insert_paths_test.mbt` | `nmd_controller_run` | 319–355 | 319–355 | 6 | R1 文件名含 "insert path" | M-05 |
| C2-38 | `src/now_ms_default_insert_paths_test.mbt` | `nmd_keyed_run` | 708–739 | 708–739 | 2 | R1 文件名含 "insert path" | M-05 |
| C2-39 | `src/now_ms_default_insert_paths_test.mbt` | `nmd_host_run` | 1183–1233 | 1183–1233 | 3 | R1 文件名含 "insert path" | M-05 |
| C2-40 | `src/now_ms_default_insert_paths_test.mbt` | `nmd_relation_transform_run` | 1251–1351 | 1251–1351 | 2 | R1 文件名含 "insert path" | M-05 |
| C2-41 | `src/now_ms_default_insert_paths_test.mbt` | `nmd_ordering_run` | 1523–1597 | 1523–1597 | 6 | R1 文件名含 "insert path"；R2 在 `try` 之内（第 1575,1583 行） | M-05 |
| C2-42 | `src/now_ms_default_insert_paths_test.mbt` | `nmd_merged_run` | 1617–1651 | 1617–1651 | 3 | R1 文件名含 "insert path" | M-05 |
| C2-43 | `src/now_ms_default_insert_paths_test.mbt` | `nmd_merged_relation_run` | 1654–1727 | 1654–1727 | 4 | R1 文件名含 "insert path" | M-05 |
| C2-44 | `src/pg_full_stack_transactions_e2e_test.mbt` | `run_full_stack_tx_e2e` | 117–520 | 117–520 | 1 | 同时调用 M-06 所删符号（四处读法第 2 条） | M-06 |
| C2-45 | `src/runtime/async_hook_test.mbt` | `AsyncTaskLifecycleHook receives on_mutations_propagated even with zero computation handles across fact, storage-tx, BT, and retention paths` | 60–149 | 60–149 | 2 | 同时调用 M-06 所删符号（四处读法第 2 条） | M-06 |
| C2-46 | `src/runtime/external_process_coownership_guard_test.mbt` | `run_ep_coownership_guard_matrix` | 28–790 | 28–790 | 4 | R2 在 `try` 之内（第 551,567,582 行）；同时调用 M-06 所删符号（四处读法第 2 条） | M-06 |
| C2-47 | `src/runtime/external_process_coownership_guard_test.mbt` | `run_merged_ep_member_rsm_version_guard_case` | 807–1099 | 807–1099 | 1 | R2 在 `try` 之内（第 1082 行） | M-05 |
| C2-48 | `src/runtime/runtime_test.mbt` | `DerivedFieldGuard blocks all external entity/property/relation tamper paths and rolls back actions` | 934–1167 | 935–1168 | 10 | R2 在 `try` 之内（第 1019,1038,1055,1070,1083,1101,1113 行） | M-05 |
| C2-49 | `src/runtime/runtime_test.mbt` | `DerivedFieldGuard blocks inline foreign-key writes for OneToOne, ManyToOne, and OneToMany derived relations` | 1772–2073 | 1773–2074 | 9 | R2 在 `try` 之内（第 1901,1919,1936,1954,1971,1989 行） | M-05 |
| C2-50 | `src/runtime/v21_transactional_audit_test.mbt` | `run_tx_audit_single_dispatch_suite` | 176–573 | 176–573 | 4 | 同时调用 M-06 所删符号（四处读法第 2 条） | M-06 |
| C2-51 | `src/runtime/v21_transactional_audit_test.mbt` | `run_tx_audit_business_tx_suite` | 576–861 | 576–861 | 1 | 同时调用 M-06 所删符号（四处读法第 2 条） | M-06 |
| C2-52 | `src/runtime/v2_hierarchy_retention_audit_test.mbt` | `Controller::maintain_entity_retention SQL ROW_NUMBER() window Cap (0-SELECT direct DELETE vs ID-only subscribed propagate + bad-oracle self-check) on SQLite and PostgreSQL 18.4` | 657–852 | 661–856 | 3 | R1 单元名含 "direct delete" | M-05 |
| C2-53 | `src/runtime/v2_properties_and_routing_test.mbt` | `Properties + RecordPatch full pipeline, DerivedFieldGuard precision, same-table coexistence without false cycles, and consolidated event` | 247–814 | 247–814 | 5 | R2 在 `try` 之内（第 683 行） | M-05 |
| C2-54 | `src/runtime/v2_properties_and_routing_test.mbt` | `RecordPatch unowned-column rejection, _isDeleted_ hard delete, and Relation Properties` | 866–1125 | 866–1125 | 6 | R2 在 `try` 之内（第 1073,1092 行）；R4 D-13 (i) | M-04 第 (5) 步 |
| C2-55 | `src/runtime/v2_properties_and_routing_test.mbt` | `External ComputationBinding Invariant A: external ComputationBinding(Relation) guards inline FK on ManyToOne, OneToMany, OneToOne, and MergedEntity members` | 1613–1857 | 1613–1857 | 10 | R2 在 `try` 之内（第 1743,1766,1788,1808,1829 行） | M-05 |
| C2-56 | `src/runtime/v2_properties_and_routing_test.mbt` | `run_d_c7_01_invariant_c_on_driver` | 1918–2253 | 1918–2253 | 8 | R2 在 `try` 之内（第 2168,2203,2236 行） | M-05 |
| C2-57 | `src/runtime/v2_update_policy_pushdown_test.mbt` | `run_runtime_update_policy_pushdown_suite` | 365–808 | 365–808 | 13 | 同时调用 M-06 所删符号（四处读法第 2 条） | M-06 |
| C2-58 | `src/v21_batch_create_and_facade_test.mbt` | `run_batch_create_full_stack` | 9–313 | 9–313 | 4 | R1 单元名含 "batch create"；R1 文件名含 "batch create"；R2 在 `try` 之内（第 281 行）；同时调用 M-06 所删符号（四处读法第 2 条） | M-06 |
| C2-59 | `src/v21_batch_create_and_facade_test.mbt` | `run_batch_260_benchmark` | 328–459 | 328–459 | 4 | R1 文件名含 "batch create" | M-05 |
| C2-60 | `src/v21_batch_create_and_facade_test.mbt` | `top-level @axiom facade re-exports unsupported index method degradation helpers and ManagedRuntime config` | 474–538 | 474–538 | 1 | R1 文件名含 "batch create" | M-05 |
| C2-61 | `src/v21_record_reader_and_policy_test.mbt` | `run_record_reader_all_8_types_suite` | 204–564 | 204–564 | 4 | 同时调用 M-06 所删符号（四处读法第 2 条） | M-06 |
| C2-62 | `src/v21_record_reader_and_policy_test.mbt` | `run_policy_decision_and_action_rejected_suite` | 567–1641 | 567–1641 | 1 | 同时调用 M-06 所删符号（四处读法第 2 条） | M-06 |
| C2-63 | `src/v21_related_record_lock_test.mbt` | `PostgreSQL RelatedRecordLock deterministic zero AB-BA deadlock and FK drift TOCTOU retry convergence` | 780–1284 | 784–1290 | 7 | 同时调用 M-06 所删符号（四处读法第 2 条） | M-06 |
| C2-64 | `src/v2_patch_and_rsm_contracts_test.mbt` | `run_patch_eval_div_mod_zero_parity_suite` | 20–662 | 20–662 | 4 | R2 在 `try` 之内（第 446,469 行） | M-05 |
| C2-65 | `src/v2_patch_and_rsm_contracts_test.mbt` | `run_computation_context_encapsulation_negative_suite` | 1250–1564 | 1264–1579 | 3 | R2 在 `try` 之内（第 1548 行）；R4 R-07 的单元（复评 c36） | M-04 第 (3) 步 |
| C2-66 | `src/vertical_spine_e2e_test.mbt` | `e2e vertical spine: unidirectional data flow DerivedFieldGuard across direct writes, actions, derived entities, and derived relation inline FKs` | 2080–2451 | 2083–2454 | 12 | R1 单元名含 "direct write"；R2 在 `try` 之内（第 2294,2311,2325,2357,2370,2381,2397,2428,2438 行） | M-05 |

## 可执行文档

设计契约 3「可执行文档」一条：对被关闭符号的调用改为语义等价的公开入口，不写铸造能力；与基线的差异只落在被改写的调用表达式所在的行，断言行不变。

### M-03 第 (2) 步

| 基线行 | 旧表达式 | 新表达式 |
|---|---|---|
| `README.mbt.md:314` | `ctrl.storage.find(db, "Asset")` | `ctrl.find_records("Asset")` |
| `README.mbt.md:322` | `ctrl.storage.find(db, "CatalogEntry")` | `ctrl.find_records("CatalogEntry")` |

- 该测试块里的 `ctrl` 由 `@axiom.Controller::new(schema, db, …)` 构造（`README.mbt.md:204`–`:206`），所以控制器持有的 driver 就是 `db`。`Controller::find_records`（`src/runtime/controller.mbt:5090`）的方法体是 `self.storage.find(self.driver, entity_name, …)`，其余参数取默认值，错误包成 `RuntimeError::Storage`。
- 编译器没有报出 README 里本步符号的其它调用。与基线的差异见 `evidence/cycle-27/gate/05-reverse-compare.txt` 的「README.mbt.md」一段，只有这两行。

## 新增测试文件

| 文件 | 服务的对象 | 内容 |
|---|---|---|
| `src/async_computations/atomic_baseline_dispatch_in_business_transaction_test.mbt` | 契约 3 的 C 类（W2-A 的 A1–A5 迁入处）；台账 `docs/escaped-defects/2026-12-20-atomic-writes-outside-interactions-skip-derived-guard.md` 与 `…-skip-downstream-propagation.md` 的删除型修复不再留下以被删写面为对象的测试 | 一个测试块，在 SQLite 与 PostgreSQL（`@driver.with_isolated_pg_db`）上各运行一次。判别对照：临时去掉 `ActionWriteContext::update_fact` 里把原子写基线并入更新事件的调用，该测试在 native 与 js 上都失败于第 277 行（`Some(275) != Some(200)`），还原后通过（`evidence/cycle-5/03-new-test-discrimination.txt`） |
| `src/storage/external_blob_read_test.mbt` | 设计 D-16「签名」第 1、2、5 条与 D-20 (ii) 的语义；台账 `docs/escaped-defects/2026-12-21-read-external-blob-by-descriptor.md`（`tier: capability`） | 一个测试块，在 SQLite 与 PostgreSQL（`@driver.with_isolated_pg_db`）上各运行一次：存储引擎自建存储、创建时自己卸载的文本列与字节列载荷，经 `ERStorage::read_external_blob` 读回的字节等于原值，也等于所持存储对同一 URI 的 `get`；存储里没有的 URI 报 `NotFound(uri)`；未绑定存储报 `NotFound` 且读取后仍未绑定；存储的 `get` 报错时包成 `Store`，错误原样带出。判别对照：读入口少返回一个字节、读取时绑定存储、把存储错误报成 `NotFound` 三个变体，各在本测试的对应断言上失败，还原后通过（`evidence/cycle-28/lane-a/03-read-entry-test-discrimination.txt`） |
| `src/runtime/external_blob_read_test.mbt` | 设计 D-16「签名」第 4、5 条与 D-20 (iii)；台账同上 | 一个测试块，在 SQLite 与 PostgreSQL 上各运行一次：控制器不传存储（由内核自建、应用不持有引用），派发的交互建行时卸载载荷，`Controller::read_external_blob` 读回的字节等于原值，也等于内核所持存储对同一 URI 的 `get`；setup 钩子参数里拿到的 `ERStorage` 读到同样的字节；存储里没有的 URI 报 `NotFound(uri)`。判别对照：同上文件中「少返回一个字节」的变体使本测试在第 124 行失败（同一证据文件） |
| `src/runtime/test_writer_test.mbt` | 设计 D-07（测试支撑入口与被删除的入口同名同参）、任务文件 P-5 (b)「与被删除的入口一致」；契约 1 B (5) 的测试支撑例外行 HX-132–HX-139 | 一个测试块，在 SQLite 内存库上运行。经 `Controller::test_writer` 取得写入器，7 个写方法各调用一次，断言行数、更新后的值、关系属性 `weight` 的建与改、两种删除。另断言对派生字段 `review_count` 的直写仍报 `DerivedFieldWriteForbidden(entity="Post", field="review_count")`，且行数不变。判别对照有三个变体：`update_fact` 转发空补丁、`delete_relation` 对调两端、`create_relation` 丢掉 `properties`。它们在 native 与 js 上分别失败于第 57、87、74 行，还原后通过（`evidence/cycle-38/lane-a/discrimination.txt`） |
