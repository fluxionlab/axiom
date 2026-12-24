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

### M-04 第 (3) 步：`Controller::register_computation` 与 `ComputationRegistry::register_handle` 加闸

- **文件名单。** `git diff --name-only 85b5b54 7186421 -- '*_test.mbt' '*_wbtest.mbt' '*.mbt.md' ':!docs/**'` 共 24 个文件。其中只加能力实参的既有文件 20 个：`src/async_computations/async_cleanup_test.mbt`（1 处）、`async_concurrency_and_retry_test.mbt`（4）、`async_hygiene_compat_test.mbt`（5）、`async_lifecycle_test.mbt`（7）、`scheduled_trigger_test.mbt`（3），`src/computations/computations_test.mbt`（2）、`numeric_agg_contract_test.mbt`（1）、`v2_keyed_groupby_contract_test.mbt`（1），`src/merged_and_downstream_freeze_test.mbt`（8），`src/migration/setup_acceptance_contract_wbtest.mbt`（3），`src/runtime/pg_business_tx_and_post_commit_test.mbt`（2）、`runtime_test.mbt`（11）、`setup_hook_and_hard_delete_test.mbt`（8）、`v2_compliance_secret_pii_test.mbt`（4）、`v2_hierarchy_retention_audit_test.mbt`（2）、`v2_properties_and_routing_test.mbt`（13）、`v2_runtime_contracts_test.mbt`（1）、`v2_update_policy_pushdown_test.mbt`（4），`src/vertical_spine_e2e_test.mbt`（3）、`src/vertical_spine_smoke_test.mbt`（2）。合计 85 处，与设计 F-10 的 86 处相差的 1 处是产品代码里引擎的 `attach`（`src/async_computations/engine.mbt:85`，本步的临时铸造）。另外 2 个是 D-11 点名的两个夹具所在文件（下文「第二类」M-04 第 (3) 步一节），2 个是新增文件（「新增测试文件」）。可执行文档与 `src/write_model_prototype/` 没有调用这两个符号，未改。
- **唯一的记号。** 两个加闸符号的调用处多一个 `@kernel.Cap::mint()` 实参，再经 `moon fmt`（设计契约 3 B 类第 2 条）。改写由一次性脚本完成：`evidence/cycle-41/lane-a/gate_call_sites.py`，逐处清单 `02-call-sites-rewritten.txt`（行号是改写前、`moon fmt` 前的）。
- **证据。** 反向替换与比对用第 40 圈的副本 `evidence/cycle-40/lane-a/rev_compare.py`（第 1–5 条；它接受 README 的第二类范围）：`ef32873` 上自 `e225a67` 起改动或新增的 148 个文件，与基线逐字节相同 137、不同 5、新增 6；「不在所列第二类范围内的差异块」14、「不含任何第二类单元的不同文件」1（`evidence/cycle-41/lane-a/rev-compare-ef32873.txt`）。同一脚本在本步之前的 `85b5b54` 上是 138、3、4，两个计数都是 0（`rev-compare40-85b5b54.txt`）。两份输出除提交号与随之变化的计数行外，差别只有：`external_process_test.mbt` 由相同变为不同（1 块）、`managed_effects_generative_fuzz_test.mbt` 首次出现且不同（13 块；该文件没有 C2 行，就是那个「不含第二类单元」的文件）、两个新增文件、`C2-09` 的还原后行号后移一行（筛选表两栏仍是 yes）。14 块都是两个夹具的，脚本只读 C2 行与既有补充单元、不读下文第二类「M-04 第 (3) 步」一节，所以报为范围外；它们逐块对应到该节所列单元。所以上列 20 个文件还原后都与基线逐字节相同。（`rev-compare-7186421.txt`、`rev-compare-85b5b54.txt` 是第 39 圈脚本在步提交上的早先输出，那个脚本不接受 README 的范围，另报 README 的 37 块，其余与上面相同。）
- **R-07 第一个分支。** 根包里的 13 处（`merged_and_downstream_freeze_test.mbt` 8、`vertical_spine_e2e_test.mbt` 3、`vertical_spine_smoke_test.mbt` 2）都只缩进 2 格，位于顶层测试或套件函数的函数体里，不在回调体里，不触发（设计契约 3 C 类「加闸、未删除的符号」第 3 条的检索，在 `85b5b54` 上复核）。子包里的调用不触发（R-07 释义）。

### M-05 第 (1a) 步：直写单元的划分（第一类 273 个）

本步只划分，不改测试；改写在 M-05 第 (1b) 步。

- **人口。** 在 `296daad` 的导出副本上，把 `Controller` 的 7 个直写方法和 `ManagedRuntime` 的 2 个转发改名，然后循环 `moon check`，直到不再报错。每一处「类型没有该方法」（4015）都记作一个调用处。共 2476 处，分布在 107 个文件、339 个单元；接收者是 `Controller` 的 2450 处，是 `ManagedRuntime` 的 26 处。native 与 js 报出的调用处相同。在基线 `e225a67` 上重跑，每个文件的调用处数只在两个文件不同，都是 M-01 改过的：`v21_bt_hooks_and_atomic_baseline_test.mbt` 少 2 处，新增文件 `atomic_baseline_dispatch_in_business_transaction_test.mbt` 多 2 处。脚本是 `evidence/cycle-38/lane-a/census.py`，输出在同目录 `census/`，与基线的比较在 `census/baseline-crosscheck.txt`。
- **划分。** 按契约 3「两类的划分」R1–R4 与「四处读法」划分，脚本是 `evidence/cycle-38/lane-a/classify.py`，全表在 `division/units.tsv`，计数在 `division/summary.txt`。
  - R1：单元名或文件名规范化后做子串匹配。
  - R2 按字面读：只认断言的实参、`try` / `try?` / `try!` 之内、后接含断言的 `catch` 三种位置。先 `let` 绑定、后断言的不算，作 `match` / `guard` 主体的也不算。
  - R3：在 M-05 不命中，因为每个被删符号都有同名同参的 `TestWriter` 方法，`ManagedRuntime` 的两个转发也一样（四处读法第 3 条）。
  - R4：D-13 (i) 的单元与 R-07 的单元。D-11 的两个夹具和 D-14 的单元里没有直写调用处，不在这 339 个单元里。
- **行范围的取法。** 单元从它上方的 `///|` 分隔行开始，中间的 `///` 文档注释也在范围内；到下一个顶层项或分隔行之前结束，去掉末尾空行。这与上文「第二类」中「M-04 第 (2) 步」一节的取法相同（1246–1564）。M-01 第 4 步的 W2-A、W2-B、W2-C 是从 `fn` 那一行起算的（基线 647 等），比本取法少一行分隔行。
- **下表各单元的属性。** R1–R4 都不命中，不在可执行文档里，也不调用 M-06 所删的符号。M-05 第 (1b) 步把它们的直写改为同名同参的测试支撑入口（契约 3 B 类第 4、5 条）。
- **一处读法上的边界。** C1 中 `src/computations/v21_mealy_rsm_and_atomic_init_test.mbt` 第 625 行的调用包在 `Ok(...)` 里。`catch` 接在 `Ok(...)` 上，分支只有 `e => Err(e)`，不含断言；结果先绑定到 `res`，再作 `match` 主体。按字面读，它不命中 R2。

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

### M-05 第 (1b) 步：直写改经测试支撑入口

本步把 M-05 第 (1a) 步人口中 `README.mbt.md` 之外的全部调用处改写，第一类与第二类单元都改；第二类单元的裁定不在本步，仍按上文第 (1a) 步一节「裁定在」一栏。

- **文件名单。** `git diff --name-only d2fef42 652d219 -- '*_test.mbt' '*_wbtest.mbt' '*.mbt.md' ':!docs/**'`，共 106 个测试文件，都在第 (1a) 步的 107 个文件之内，少的一个是 `README.mbt.md`（第 (5) 步改）。另改 4 个 `moon.pkg`（见下）。本步没有新增测试文件。
- **唯一的记号。** 第 (1a) 步 `census/296daad-m05-native-sites.tsv` 中 `README.mbt.md` 之外的 2461 个调用处（`Controller` 接收者 2437、`ManagedRuntime` 接收者 24），在方法名前插入固定文本，再经 `moon fmt`（契约 3 B 类第 4、5 条的正向形态）：
  - `Controller` 接收者：`<ctl>.<M>(` 改为 `<ctl>.test_writer(@test_support.TestCap::mint()).<M>(`；
  - `ManagedRuntime` 接收者：`<rt>.<M>(` 改为 `<rt>.controller.test_writer(@test_support.TestCap::mint()).<M>(`。
  - 改写脚本是第 (1a) 步的 `evidence/cycle-38/lane-a/trial_rewrite.py`，原样使用，先只改 `src/runtime` 的 165 处并跑通该包测试（R-04，`evidence/cycle-39/lane-a/r04-runtime-first.txt`），再改其余 2296 处。
- **导入块。** `src/moon.pkg` 与 `src/computations/moon.pkg` 的 `for "test"` 块、`src/async_computations/moon.pkg` 与 `src/migration/moon.pkg` 的 `for "test"` 和 `for "wbtest"` 块各加一行 `"fluxionlab/axiom/internal/test_support"`；主导入块只有 `src/runtime/moon.pkg` 导入它（契约 1 B (6)，`evidence/cycle-39/lane-a/gates.txt` (iii)）。
- **证据。** 反向替换用 `evidence/cycle-38/lane-a/reverse.py`（第 1–5 条），比对脚本 `evidence/cycle-39/lane-a/rev_compare.py`，输出 `rev-compare.txt`：自 `e225a67` 起改动或新增的 145 个文件，与基线逐字节相同 138、不同 3（`README.mbt.md` 与 M-01 的两个文件，剩余差异块全部落在本文件所列的行范围内）、新增 4；145 个文件还原后都与派发提交 `d2fef42` 上同样还原的结果逐字节相同。改写后的普查（`evidence/cycle-39/lane-a/census/`）在 native 与 js 上都只报出 `README.mbt.md` 的 15 处、6 个单元。

### M-04 第 (5b) 步：事件载荷删除后的机械改写

- **做法。** 设计第 6 节 M-04「(5b) 要成立的结果」下「测试的改写」：测试里实现 handle 与回调的代码随签名删去载荷。三种改动，都只在计算交回结果的位置：`X::Mutations(v)`、`X::SyncMutations(v)` 改为不带载荷的标记；`register_state_mutation` 的回调删去末尾的 `v`、返回类型改为 `Unit`；同一回调里 `_ => []` 改为 `_ => ()`。`src/runtime/runtime_test.mbt` 另有两处文档注释里的写法同步。
- **文件名单。** `git diff --name-only --diff-filter=M b3fda4d 8e161af -- '*_test.mbt' '*_wbtest.mbt' '*.mbt.md'` 共 15 个，都在 `src/` 下（括号里是还原的处数）：`async_computations/async_declared_target_test.mbt`（1）、`async_lifecycle_test.mbt`（1）、`external_process_test.mbt`（2）、`managed_effects_generative_fuzz_test.mbt`（2）、`scheduled_trigger_test.mbt`（2）；`computations/realtime_dict_custom_contract_test.mbt`（2）、`scoped_sequence_contract_test.mbt`（4）、`state_machine_contract_test.mbt`（13）、`v2_routing_and_realtime_perf_test.mbt`（1）；`event_folded_async_retention_test.mbt`（1）、`event_folded_erase_test.mbt`（4）、`event_folded_retention_test.mbt`（3）、`now_ms_default_insert_paths_test.mbt`（1）、`v2_patch_and_rsm_contracts_test.mbt`（2）；`runtime/runtime_test.mbt`（4，含注释 2）。README 没有这类写法。
- **还原命令。** `python3 -I docs/write-surface-closure/evidence/cycle-50/lane-a/restore/restore_payloads.py b3fda4d 8e161af`（仓库根目录）。它只在上述三种位置把载荷补回，15 个文件还原后与 `b3fda4d` 逐字节相同，所以断言与其余代码都没有改动。同一命令在 `b3fda4d` 的文本上给每一处载荷分类：载荷是所在块里新建的空数组、交回之前只作为写方法（或以上下文为首个实参的辅助函数）的事件出参使用的，记 `plain`，其余记 `SEPARATE`。40 处载荷，分出 0 处，因此没有单元进第二类。对照组 `restore/control.mbt.txt` 的 7 个单元里，断言依赖载荷的 5 个（编造一条、清空、重复一条、手工填入、回调返回编造的一条）都被分出，另 2 个不分出。输出：`restore/restore.txt`。
- **测试数。** 这 15 个文件没有增删测试块。

### M-04 第 (6a) 步：`ComputationContext::ensure_group_host_by_key` 与 `ComputationContext::advance_external_process_fence` 加闸

- **文件名单。** `git diff --name-only --diff-filter=M 9174d67 cc6e9c7 -- '*_test.mbt' '*_wbtest.mbt' '*.mbt.md'` 共 3 个，各 1 处，都是 `advance_external_process_fence` 的调用：`src/v2_patch_and_rsm_contracts_test.mbt`、`src/runtime/v2_runtime_contracts_test.mbt`、`src/runtime/computation_recorded_events_wbtest.mbt`（第 50 圈锁定的 52 块所在的文件之一；账本 N-85 (4) 只点名前两个，这一个也只补实参）。`ensure_group_host_by_key` 没有测试调用它。
- **唯一的记号。** 调用处多一个 `@kernel.Cap::mint()` 实参，再经 `moon fmt`（设计契约 3 B 类第 2 条；账本 N-85 (4)）。
- **还原命令。** `python3 -I docs/write-surface-closure/evidence/cycle-51/lane-a2/restore.py 9174d67 cc6e9c7 <暂存目录>`：去掉这个实参再 `moon fmt`，3 个文件与 `9174d67` 逐字节相同（`restore.txt`），断言没有改动。
- **R-07 第一个分支。** 根包的一处触发：`src/v2_patch_and_rsm_contracts_test.mbt` 第 1469 行在 Custom 回调里，被测对象就是这个方法的拒绝。它所在的单元 `run_computation_context_encapsulation_negative_suite` 在第 (2) 步已触发并在第 (3) 步裁定过（C2-65），本步的一处见「第二类」的「M-04 第 (6a) 步」一节。另两处在子包 `src/runtime`，不触发（R-07 释义）。
- **测试数。** 这 3 个文件没有增删测试块。

### M-04 第 (6b) 步第一部分：内部状态键改取编码函数的输出，序列名各属一条声明

- **文件名单。** `git diff --name-only --diff-filter=M 4176e0c 21c9d46 -- '*_test.mbt' '*_wbtest.mbt'` 共 16 个；去掉本步自己的 `src/migration/internal_state_key_wbtest.mbt`，既有文件 15 个。
- **旧键字面（11 个文件，只换字面）。** `src/computations/` 下 `numeric_agg_contract_test.mbt`、`state_machine_contract_test.mbt`、`transform_contract_test.mbt`、`realtime_dict_custom_contract_test.mbt`、`v2_bool_agg_dual_counter_test.mbt`、`v2_sequence_range_and_realtime_timer_test.mbt`；`src/migration/` 下 `execution_contract_wbtest.mbt`、`v2_bool_agg_backfill_wbtest.mbt`、`v2_modular_migration_contract_wbtest.mbt`、`kill_resume_contract_wbtest.mbt`、`v2_column_promotion_and_takeover_wbtest.mbt`。写着旧键的字面换成 `@storage.internal_state_key(…)` 的同一条状态；`kill_resume_contract_wbtest.mbt` 两处按旧前缀 `LIKE` 查库的换成 `internal_state_namespace(SequenceCounter, "kitem_seq")`，否则查到 0 行也照样通过。期望值与断言不动。
- **错误类型多一个变体（2 个文件）。** `src/storage/driver_differential_fuzz_test.mbt` 两处、`src/storage/write_path_structural_fuzz_test.mbt` 一处穷尽匹配 `StorageError`，各补 `OlderInternalState` 一支，只用于把错误写成文字。
- **还原命令。** `TMPDIR=<暂存目录> bash docs/write-surface-closure/evidence/cycle-52/lane-a/rewrite-check.sh 4176e0c 21c9d46`：把 `rewrite.py` 用在步前的文件上再 `moon fmt`，以上 13 个文件与步提交逐字节相同（`rewrite-check.txt` 的 `same` 各行）。
- **`src/computations/scoped_sequence_host_boundary_test.mbt`（手工，1 个辅助函数）。** `r1_assert_clean_seq_dict_keys` 按 `LIKE '__axiom_seq_%'` 取行，再断言每行都是计数器键；换编码后取到 0 行，断言空了。改为取全部 `__axiom_%` 行：旧的两种协调键与任何 `__axiom_seq` 开头的键都算失败，另要求解码得到的计数器键至少一条。断言比原来强，没有放松的一条。
- **`src/core/accepts_manual_value_test.mbt`（手工，第 (6a) 步锁定的文件；主 agent 准许）。** 辅助函数 `amv_sequence` 给三条声明用了同一个序列名，两个测试块在编译期报 `DuplicateName`。给辅助函数加一个名字参数，属性 `m` 与 `In1.n` 上的声明各取一个名字；断言与场景不动。
- **R-07。** 以上改动都不涉及被删除或加闸的符号。
- **测试数。** 这 15 个文件没有增删测试块。

### M-04 第 (6b) 步第二部分：上下文的状态与定时器方法改签名

- **文件名单。** `git diff --name-only --diff-filter=M 3a14500 8b7dec2 -- '*_test.mbt' '*_wbtest.mbt'` 共 24 个。本节是其中只改实参、只改取编码函数输出的；改了断言的在第二类「M-04 第 (6b) 步第二部分」，两节可以指同一个文件。
- **属主参数由目标改为「id 与目标」（6 个文件，只改实参）。** `src/computations/state_machine_contract_test.mbt`（补 `active_owner`：原来不给属主也能写状态）、`src/computations/v2_keyed_projection_contract_test.mbt`、`src/migration/computation_output_window_migration_wbtest.mbt`、`src/runtime/computation_owner_scope_wbtest.mbt`、`src/runtime/computation_recorded_events_wbtest.mbt`、`src/runtime/write_authorization_wbtest.mbt`（经新辅助函数 `wa_owner`，给出绑定声明的 id）。
- **清缓存的函数多一个存储参数（2 个文件，只改实参）。** `src/migration/v2_bool_agg_backfill_wbtest.mbt`、`src/migration/v2_modular_migration_contract_wbtest.mbt`。
- **`TimerScheduleRequest::new` 多 `computation_id`（1 个文件）。** `src/facade_test.mbt`。
- **上下文方法改收子键，触发键改取编码函数的输出。** `src/async_computations/async_concurrency_and_retry_test.mbt`、`src/async_computations/scheduled_trigger_test.mbt`（`sub_rt_next`、`sub_rt_trigger_key`）、`src/runtime/runtime_test.mbt`（`mock_async_key`；三处按 `LIKE` 数行的改用同一个函数，见「第 56 圈：契约 3 的 B、C 两类在最后的树上核对」）、`src/computations/v2_sequence_range_and_realtime_timer_test.mbt`（`rt2_timer_request` 与 `V2RtTimerHookSpy` 的状态键；请求的到期时间、围栏、是否取消逐字段照旧断言）。
- **`src/runtime/write_authorization_wbtest.mbt` 另加一个测试块**（账本 N-90 (4)）：组宿主只能带键列建出，多给一列就被拒、不建行。

### M-04 第 (6c) 步（迁移一侧）：内部函数改签名

- **文件名单。** `git diff --name-only --diff-filter=M 2b96e69 926e60e -- 'src/migration/*_wbtest.mbt'` 共 4 个，都是白盒测试。没有一个既有测试块的断言改动。
- **应用输出、清缓存的函数改收属主「id 与目标」（3 个文件，只改实参）。** `src/migration/computation_output_window_migration_wbtest.mbt`、`src/migration/v2_bool_agg_backfill_wbtest.mbt`、`src/migration/v2_modular_migration_contract_wbtest.mbt`。
- **`src/migration/computation_output_window_migration_wbtest.mbt` 另加三个测试块**：重算写全局值时的比较与事件（账本 N-80 (6) 的迁移一侧），两块；行上已有的值不报事件，一块（`032fe6f`）。
- **`src/migration/internal_state_key_wbtest.mbt` 另加三个测试块**（第 52 圈 A 路验收「不阻塞的记录」第 1 条 a、b、d 组），辅助函数多一个分批大小的参数。其中「a Transform that takes over the rows …」的期望在本步的修复 `7a2c1d1` 里改过一次：第一次提交 `b74ac23` 记的是当时的行为，新声明的计算 `out` 的 `StateMachine`、`Application` 状态留着；账本 N-105 (1) 定为清掉。
- **R-07。** 以上改动都不涉及被删除或加闸的符号。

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
- **处置。** 待独立评审（主 agent 第 36 圈的回答，出处见 `retro.md` 本圈工作者条目）。工作者的处置写在下文「M-04 第 (3) 步」一节的 C2-65（第 41 圈），验收者对照基线原文独立裁定。

### M-04 第 (3) 步：C2-65 与 D-11 点名的两个夹具（工作者处置，第 41 圈）

本步加闸的符号：`Controller::register_computation`、`ComputationRegistry::register_handle`（D-11 (i)）。本步还改了属主的来源（D-11 (ii)(iii)），两个夹具因此按 R4 入第二类。判断数：C2-65 计 4（加闸的一组按「留在加闸的入口」整单元计 1，直写的 3 组各 1），两个夹具各计 1，合计 6。

#### C2-65 `run_computation_context_encapsulation_negative_suite`（`src/v2_patch_and_rsm_contracts_test.mbt`，基线 1246–1564，`7186421` 上 1277–1592）

基线原文（`e225a67`）的被测对象是 `ComputationContext` 写方法的属主校验：一个 Property 级与一个 Entity 级的自定义计算回调按宿主记录的 `mode` 走 11 种越权写，单元断言每一种都使引起它的写报 `DerivedFieldWriteForbidden` 并整体回滚。引起计算的写在基线上是 `Controller::create_fact`（M-05 删除，现经 `TestWriter` 同名同参调用）；回调里的 `ComputationContext::set_internal_state` 在 M-04 第 (2) 步加闸。按设计契约 3 C 类第 480 行与 `test-changes.md` 本文件「M-05 第 (1a) 步」一节 C2-65 的安排，加闸的一组按「留在加闸的入口」的两个条件处置，直写的各组按原有三种处置，整个单元在本步裁定一次。

| 组 | 基线行 | 涉及的写面 | 断言 | 处置 | 理由 |
|---|---|---|---|---|---|
| G 加闸的一组 | 1434（回调里 `ctx.set_internal_state(.., "user_namespace_key", ..)`，模式 `forbid_non_internal_dict`）；断言 1530–1555 的循环中这一模式的一次、1563 | `ComputationContext::set_internal_state`（加闸，未删除） | 这一模式的写报 `DerivedFieldWriteForbidden`；全部被拒之后 `get_global_value("user_namespace_key")` 为 `None` | 留在加闸的入口 | (i) 单元行范围经 B 类反向替换后与基线逐字节相同：`evidence/cycle-41/lane-a/rev-compare-ef32873.txt` 筛选表 C2-65 一行两栏都是 yes（本步没有改这个文件，`git log 652d219..ef32873 -- src/v2_patch_and_rsm_contracts_test.mbt` 为空）。(ii) 模块之内仍到达被断言行为的路径：`src/computations/agg_common.mbt:2927` 的 `set_internal_state_in_tx` 以铸造的能力调用 `ComputationContext::set_internal_state`（`src/runtime/protocol.mbt:556`），其第一句 `require_internal_state_key(key)`（`:562`）在键不以 `__axiom_` 开头时报 `DerivedFieldWriteForbidden(entity=_RealDictionary_, field=key)`（`:446`–`:453`），报错先于 `:563` 的写入，所以不留值。读码限定：模块之内的调用方给的键都由 `__axiom_` 前缀的键函数生成（如 `agg_common.mbt:2980`、`transform.mbt:51`、`state_machine.mbt:44`），走这条路径时拒绝分支不会被命中；被断言的是这条校验本身，它在每一次模块之内的调用上都先执行。另外，同一校验也是未加闸的三个公开方法的第一句（`lock_internal_state` `:547`、`atomic_compare_and_set_internal_state` `:577`、`atomic_increment_internal_state` `:597`），应用的自定义回调经它们仍能到达同一拒绝分支 第 (6b) 步起这一组改经 `set_owned_global_value`，(i) 只对那之前的提交成立；见「M-04 第 (6b) 步第二部分」末段。 |
| D1 播种 | 1497–1504（`create_fact("EncapTarget", code=seed, note=original)`） | 直写（M-05 删除） | 无直接断言；1560–1561 的「目标实体仍只有 1 行、`note` 仍为 `original`」以它为前提 | 留在测试支撑入口 | 这是数据进入方式，不是被测对象；断言保护的是「越权写没有改动既有事实」，与种子怎样写入无关。`TestWriter::create_fact` 是被删方法体原样搬入（D-07，`evidence/cycle-40/lane-a/acceptor/body_cmp.py` 本步输出末行仍是 `methods differing or unknown: 1`，见 `evidence/cycle-41/lane-a/05-progress-and-body-cmp.txt`），种子落库的行为与基线相同 |
| D2 合法的写 | 1507–1521 | 直写（M-05 删除）引起两个自定义计算 | `derived_tag` 为 `clean`；镜像实体 1 行 | 留在测试支撑入口 | 断言保护的是：同一个写入口上，计算写它声明的目标时这次写成功、计算的写落库。它是 D3 的对照组：D3 断言越权写使引起它的那次写整体失败并回滚，对照必须在同一入口上成立，D3 的结论才不是「这个入口上的写一律失败」。所以它的入口随 D3 定（见 D3） |
| D3 越权写的拒绝与零泄漏 | 1524–1562（循环 1530–1555，其中 1532–1537 的 `try` 是 R2 命中处；零泄漏断言 1558–1562） | 直写（M-05 删除）引起两个自定义计算的越权写 | 10 种越权写各报 `DerivedFieldWriteForbidden`（第 11 种即 G）；之后宿主仍 1 行、目标仍 1 行且 `note` 未变、镜像仍 1 行 | 留在测试支撑入口 | 断言保护两件事。(a) 上下文写方法的属主校验拒绝每一种越权写并报类型化错误：这是 `ComputationContext` 的行为，与写入口无关（`src/runtime/protocol.mbt` 的 `require_entity_owner` 等），应用经交互派发同样到达。(b) 错误原样传给引起计算的那次写的调用方，这次写连同计算已做的部分全部回滚：这是写入口的事务语义，测试支撑入口必须与被删入口一致（P-5 (b)）；`TestWriter::create_fact` 是被删方法体原样搬入（同上），(b) 由同一段代码保证。处置按 (b) 定为留在测试支撑入口。(a) 的派发路径覆盖：检索 `src` 下同时含上下文写方法调用（`create_owned_entity` 等 9 个 `ctx.` 写方法）与 `DerivedFieldWriteForbidden` 的测试文件，除本文件外得 4 个（`src/runtime/v2_runtime_contracts_test.mbt`、`src/runtime/runtime_test.mbt`、`src/async_computations/external_process_test.mbt`、`src/computations/scoped_sequence_contract_test.mbt`）。读过之后，这些文件里的上下文写方法调用都在合法的回调里，被断言的拒绝都来自派生字段守卫对直写或动作写的拒绝，不是上下文属主校验。本步新增的 `computation_owner_pinning_test.mbt` 经注册时的全量计算驱动，不经派发。所以经派发到达 (a) 的现有覆盖为无。这一点与「加闸的一组和直写的各组同在一个单元」的张力列在提案的问题里 |

- **本步没有改这个单元。** 断言、种子与调用逐字节未变；`7186421` 上的 `ci.sh` 两个 target、SQLite 与 PostgreSQL 都运行了它并通过（`evidence/cycle-41/lane-a/ci.txt`）。本步的属主钉住之后它仍通过：两个回调由内核内置的 Custom 工厂构造，如实报告绑定目标，经 `build_handle_from_binding` 的对照。

#### F-10 夹具一：`RenderJob` 的状态机（`src/async_computations/external_process_test.mbt`）

| 单元 | 基线行 | `7186421` 行 | 改动 |
|---|---|---|---|
| `build_render_lifecycle_schema` | 493–987 | 493–988 | 第 625 行在 `rsm_render_job_status` 的 `RecordStateMachineSpec::new` 里加一行 `owned_properties=["retry_count", "held_credits", "refunded_credits"]` |

- **为什么入第二类。** R4：D-11 点名。测试自定义的 `RenderJobRsmHandle` 绑定在 `RenderJob.status` 上，`target()` 自报 `Properties(RenderJob, [status, retry_count, held_credits, refunded_credits])` 并写这四列，spec 没有声明后三列。本步之后自报目标必须由声明推出，修复提交上未改夹具时 5 个测试失败（`external_process_test.mbt` 的两个、`v2_managed_effects_pg_concurrency_test.mbt` 的一个都报 `RuntimeError::Unsupported`；另两个属于夹具二）。
- **用到这个夹具、其断言依赖这三列的单元。** `run_c03_full_lifecycle_suite`（C2-09）与同文件经 `build_render_lifecycle_schema` 建 schema 的其余测试，`src/async_computations/v2_managed_effects_pg_concurrency_test.mbt` 的测试。断言例：`retry_count` 为 1（基线第 1390 行附近）、结算后 `held_credits`、失败与取消后的 `refunded_credits`（基线第 1508、1623、1662、1725、1729 行附近）。
- **处置：迁到交互派发（在原单元内）。** 断言保护的是应用经交互派发仍然可达的行为：状态机与外部过程共同拥有宿主的几列，各结局按声明的补丁结算。这些单元原本就经 `Controller::dispatch` 驱动，被关闭的只是「handle 自报宽于声明的目标」这一夹具做法；改为 spec 如实声明它写的列之后，同一 handle 的同一自报目标由声明推出，断言逐字未改。
- **反向替换。** 该文件还原后与基线只差第 624 行之后插入的这一行（`rev-compare-ef32873.txt`：1 个差异块，基线 624，在本单元 493–987 之内）。

#### F-10 夹具二：`FuzzJob` 的状态机（`src/async_computations/managed_effects_generative_fuzz_test.mbt`）

| 单元 | 基线行 | `ef32873` 行 | 改动 |
|---|---|---|---|
| `mf_patch_sla_from_payload`（新函数） | — | 593–607 | 把载荷里的 `sla_fence`（有则写）与 `sla_due_at`（无则写空）放进补丁；即基线 `apply_event` 里 `RetryFuzzJob` 分支的这两段，抽出供三处共用 |
| `FuzzJobRsmHandle` 的 `apply_event` | 611–728 | 630–775 | 新增 `UpdateFuzzJobSla`：不迁移状态，以当前状态为 CAS 期望值只写两列 SLA；`CreateFuzzJobQueued` / `Draft` 另写 `secret_token`（载荷里有 `secret_tag` 则为 `tok-sec-<tag>`，无则空串）与两列 SLA；`CreateFuzzJobRollback` 另写 `secret_token`=`rollback-secret-<id>`、`sla_fence`=1、`sla_due_at`=载荷值（无则 200000）；`RetryFuzzJob` 的两段 SLA 改调新函数 |
| `build_managed_effects_fuzz_schema` | 731–1110 | 778–1158 | `rsm_fuzz_job_status` 的 spec 加 `owned_properties=["held_credits", "sla_fence", "sla_due_at", "secret_token"]` |
| `run_managed_effects_fuzz_seed` | 2317–4035 | 2365–4043 | 三个创建动作不再写 `secret_token`、`sla_due_at`、`sla_fence`（只写 `id`、`account_id`、`owner_note`）；`UpdateFuzzJobSla` 的动作改为空（与 `RetryFuzzJob`、`CancelFuzzJobDirect` 相同）；驱动的创建操作在派发载荷里放 `secret_tag` 而不是 `secret_token`（交给判定器的 `sec` 值不变） |

- **两次提交。** 本夹具先在步提交 `7186421` 改写，后在 `ef32873` 补了 `secret_token` 的来源。`7186421` 上状态机从派发载荷读 `secret_token`，但交互事件保存的载荷去掉了 `@secret` 列，状态机读到的是空，于是给新建的行写了空串；判定器不比较这一列，所以模糊测试照样通过。工作者在顾问提醒之后用一次性探针查出（`evidence/cycle-41/lane-a/08-fuzz-secret-probes.txt`，脚本 `fuzz_secret_probes.py`）。`ef32873` 改为与基线 `RetryFuzzJob` 相同的做法：载荷带标签，状态机写 `tok-sec-<tag>`。上表与下面各段是 `ef32873` 上的事实。

- **为什么入第二类。** R4：D-11 点名。`FuzzJobRsmHandle` 绑定在 `FuzzJob.status` 上，自报并写 `held_credits`、`sla_fence`、`sla_due_at`、`secret_token` 四列，spec 没有声明。只给 spec 补声明不够：这四列一旦由状态机拥有就是派生字段，基线上另有写者（三个创建动作写后三列，`UpdateFuzzJobSla` 的动作写两列 SLA），公开交互的动作写派生字段被派生字段守卫拒绝（`DerivedFieldWriteForbidden`，设计 F-10）。所以夹具改为由状态机 handle 独占写这四列。
- **行为与基线相同的理由（读码，逐项）。**
  - 创建：基线上动作建行时带这三列，状态机在同一次派发里随后以一次 CAS 更新写 `status` 与 `held_credits`；现在建行不带这三列（`secret_token` 与 `sla_due_at` 可空、无默认值，`sla_fence` 默认 0），同一次 CAS 更新把它们一起写入。派发结束时行的值相同（`secret_token` 的值由探针 A 实测：每次创建与每次重试之后读行，与判定器记下的值比较，`85b5b54` 上创建 394 次、重试 316 次全部相同，`ef32873` 上同样全部相同，`7186421` 上创建 394 次全部不同、为空串）；产生的变更事件仍是一次建、一次改，所以审计 Outbox 的条数不变（判定器 `on_create_job` 对两种初始状态都按一建一改建模）。SLA 定时器的条件是 `status = queued`：建行时状态是默认的 `draft`，前后都不满足；在那次更新上前后都看到 `queued`、同样的 `sla_due_at` 与 `sla_fence`。
  - `UpdateFuzzJobSla`：基线上动作按 `id` 更新两列；现在 handle 在同一事务里读出当前状态，以它为 CAS 期望值更新同样两列，不改 `status`，仍是一次更新事件。驱动在载荷里总是带 `sla_fence`（`run_managed_effects_fuzz_seed` 中该分支构造载荷处），所以基线动作「缺省写 0」与 handle「缺省不写」的差别不被走到。
  - `CreateFuzzJobRollback`：写入的值与基线相同，整个事务按设计回滚。
  - 密值脱敏仍被走到：创建时的密值现在不在派发载荷里，而由状态机写进行，再随行的变更事件进入 Outbox。探针 B 让 Outbox 构造载荷时不再去掉 `@secret` 列与密值明文（只对建行事件，或对全部事件），模糊测试在 `85b5b54` 与 `ef32873` 上都失败；不加探针的对照都通过。
- **断言。** 判定的依据是差异块的位置，不是关键词检索。基线上判定器 `ManagedEffectsOracle` 是 1161–2270，核对函数 `reconcile_all` 是 2551–2936；该文件还原后的 13 个差异块没有一个落在这两段里（见下面「反向替换」）。`run_managed_effects_fuzz_seed` 里的差异块只在动作注册（基线 2373–2502）与驱动创建操作构造派发载荷处（基线 2975–2994），之后调用判定器 `on_create_job` 的参数未变。本文件的两个测试（含「7 种注入故障在 SQLite 与 PostgreSQL 上都被抓到」的坏真值灵敏度测试）在 `ef32873` 上 native、js 都通过，覆盖计数断言（如 `update_job_sla > 0`、`create_job_draft > 0`）照旧成立。设计 R-07 的分支「第二个夹具改写后必须改断言才能通过→提请复评」没有触发。
- **处置：迁到交互派发（在原单元内）。** 断言保护的是应用经交互派发可达的行为：托管副作用（Outbox、定时器、外部过程、下游汇总、`@secret` / `@pii`）与独立判定器一致。单元原本就经派发驱动；被关闭的是「handle 自报宽于声明的目标」，改为声明之后，状态机独占它所写的列，其余写者改由同一次派发里的状态机完成。
- **反向替换。** 该文件还原后的 13 个差异块（`rev-compare-ef32873.txt`，基线行 590 处插入新函数；657、686、688、695–704 在 `apply_event` 611–728 内；957 在 `build_managed_effects_fuzz_schema` 731–1110 内；2412–2423、2430–2432、2448–2451、2458–2460、2479–2500、2975–2980、2994 在 `run_managed_effects_fuzz_seed` 2317–4035 内）都落在上表所列单元之内。比较脚本只读 C2 行与既有的补充单元，不读本节，所以它把这 13 块与夹具一的 1 块报为「不在所列范围内」。

### M-04 第 (5a) 步：C2-54（D-13 (i)，工作者处置，第 43 圈）

#### C2-54 `RecordPatch unowned-column rejection, _isDeleted_ hard delete, and Relation Properties`（`src/runtime/v2_properties_and_routing_test.mbt`，基线 865–1125，步提交上 865–1126）

入第二类的条目：R2（`try` 之内的两处直写，`296daad` 第 1073、1092 行）与 R4（D-13 (i) 点名的 1 个测试）。M-05 第 (1b) 步只把它对 `Controller` 的 6 处直写同名同参改到 `TestWriter`，裁定留在本步（上文「M-05 第 (1a) 步」一节）。

基线原文（`e225a67`）的被测对象：一个 `Properties` 目标的计算的补丁不能写目标之外的列（报 `ComputationFailed` 并回滚），补丁里 `_isDeleted_` 为真时硬删除宿主行，关系 `Properties` 目标的补丁原子地填两列、对其中一列的直写被派生字段守卫拒绝。

本步的改动（D-13 (i)）：调度器不再豁免补丁里的 `_isDeleted_`，只有目标属性列了它的计算才能经补丁硬删除宿主。单元的夹具 `Task.props` 声明的目标是 `[state, note]`，不含 `_isDeleted_`，修复后单元在硬删除一组失败于 `ComputationFailed`（「unowned property '_isDeleted_'」）。改为如实声明：`Task` 实体加属性 `_isDeleted_`（`boolean`，可空），绑定 `Task.props` 与 mock handle 的目标都加 `@core.hard_deletion_property_name`，共 3 行。断言、种子与调用未改。

| 组 | 基线行 | 涉及的写面 | 断言 | 处置 | 理由 |
|---|---|---|---|---|---|
| D1 播种 | 1036–1047（`create_fact` 的 `Owner`、`Task`） | 直写（M-05 删除，现经 `TestWriter` 同名同参） | 无直接断言；之后各组以这两行为前提 | 留在测试支撑入口 | 数据进入方式，不是被测对象；`TestWriter::create_fact` 是被删方法体原样搬入（D-07） |
| D2 关系补丁 | 1050–1068（`create_relation`，之后 `find_relations` 与三个断言） | 直写建关系，引起关系 `Properties` 计算 | 关系 1 行，`sync_label` 为 `L:lead`、`sync_rank` 为 10 | 留在测试支撑入口 | 断言保护的是关系 `Properties` 目标的补丁一次填齐声明的两列，这是调度器的行为，与引起它的写入口无关；建关系的入口必须与被删入口一致（P-5 (b)），`TestWriter::create_relation` 是原样搬入 |
| D3 关系派生列直写被拒 | 1070–1086（`try` 内 `update_relation`，R2） | 直写关系的派生列 | 报 `DerivedFieldWriteForbidden(OwnerTask, sync_label)` | 留在测试支撑入口 | 断言保护的是派生字段守卫：测试支撑入口必须与被删入口一样拒绝对派生列的写（P-5 (b)）。守卫在写入口的方法体里，`TestWriter::update_relation` 原样搬入 |
| D4 越权补丁被拒并回滚 | 1088–1109（`try` 内 `update_fact`，R2） | 直写引起计算，计算的补丁写目标之外的 `title` | 报 `ComputationFailed(Task.props, …unowned property…)`；`title` 仍为 `Ship` | 留在测试支撑入口 | (a) 补丁键的属主校验是调度器的行为（`src/runtime/scheduler.mbt:1417`–`:1427`），应用经交互派发同样到达；(b) 错误原样传给引起计算的写、这次写整体回滚，是写入口的事务语义，测试支撑入口必须与被删入口一致 |
| D5 经补丁硬删除（D-13 (i)） | 1111–1122（`update_fact` 置 `kill_flag`，之后 `find_one` 为空） | 直写引起计算，计算的补丁含 `_isDeleted_ = true` | 宿主行被删除 | 留在测试支撑入口，夹具改为如实声明 `_isDeleted_` | 断言保护的是：目标属性列了 `_isDeleted_` 的计算可以经补丁硬删除宿主（D-13 (i) 保留的那一半），这是调度器的行为（`scheduler.mbt:1429`–`:1433`），应用的计算声明该属性即可到达。被关闭的只是「不声明也能删」，那一半由新测试 `src/runtime/record_patch_hard_deletion_declared_test.mbt` 的两个红测试断言。夹具改为声明之后断言一字未改 |

- **判断数。** 5 组，各 1。
- **反向替换。** 步提交上按契约 3 B 类反向替换后，本单元与基线差 3 个差异块，都在本单元之内，都是上面的 3 行声明：基线第 874 行之后插入实体属性、第 897 行与第 928 行的属性列表各加一项（`evidence/cycle-43/lane-a/06-rev-compare-8815f70.txt`，该文件「screening table」中 C2-54 一行两栏为 NO，文件级比对 3 个差异块都标 `inside C2-54`）。所以「断言未变」这一句不由命令给出，由这 3 个差异块的内容给出。
- **测试结果。** 修复提交上单元在 native、js 通过（`ci.sh`）；修复前的提交上它也通过（`evidence/cycle-43/lane-a/08-escape-proof-nearest-tests.txt`）：它只覆盖声明了的一侧。
- **`register_computation` 的两处调用**（基线 1032–1033）以铸造的能力调用加闸的入口，不在回调体里，按设计契约 3 C 类「加闸、未删除的符号」的「范围」一条不因此入第二类，本步不裁定。

### M-04 第 (6a) 步：C2-65 里第二个加闸的符号（R-07 第一个分支，工作者处置，第 51 圈 A 路）

`run_computation_context_encapsulation_negative_suite` 的模式 `forbid_fence_escalation` 在 Custom 回调里调用 `ComputationContext::advance_external_process_fence`（基线 `e225a67` 第 1441 行，`cc6e9c7` 第 1469 行）。这个符号在本步加闸。单元的其余各组在第 (3) 步已处置（C2-65），本步没有碰。

| 组 | 基线行 | 涉及的写面 | 断言 | 处置 | 理由 |
|---|---|---|---|---|---|
| G2 加闸的第二组 | 1440–1444；断言在循环（`cc6e9c7` 第 1560 行起的名单）中这一模式的一次 | `ComputationContext::advance_external_process_fence`（加闸，未删除） | 计算的回调推进围栏时，引起它的写报 `DerivedFieldWriteForbidden` 并整体回滚 | 留在加闸的入口 | (i) 组合成立：B 类反向替换之后，单元与基线只差两行，都是 `ComputationOutput::Mutations(emitted)` 的载荷，由第 (5b) 步删去并有自己的还原命令（上文「M-04 第 (5b) 步」）；本步之前的 `9174d67` 上就是这两行，本步没有带来新的差异（`evidence/cycle-51/lane-a2/rev-compare.txt`，筛选表 C2-65 因此前后都是 NO）。只去掉本步的能力实参，整个文件与 `9174d67` 逐字节相同（`restore.txt`）。(ii) 模块之内仍到达被断言行为的路径：`src/async_computations/external_process.mbt:1220` 调用这个方法，它的第一句（`src/runtime/protocol.mbt:1026`）在上下文不属于钩子时报这个错误，先于任何写入。读码限定：那条路径上的上下文总是钩子的，拒绝分支不会被命中；被断言的是这句检查，它在每一次调用上都先执行 |

### M-04 第 (6b) 步第二部分：断言与设计或账本的决定相反的块

都由主 agent 在第 52 圈 A 路的答复里准许，原文摘在 `evidence/cycle-52/lane-a2/proposal.md` 第 7 节。每行写旧断言、新断言与相反的决定。

| 文件 | 块 | 旧断言 | 新断言 | 相反的决定 |
|---|---|---|---|---|
| `src/runtime/computation_handle_id_pinning_test.mbt` | 两块，改名为「… has the declared id, whatever it reports then or later」 | id 是解析 handle 时 handle 报的 `id_read_when_resolved`，后来再报别的也不变 | id 是声明的 `declared_on_shadow`，后来再报别的也不变 | N-66 (4)(b)、D-19 (b)：id 取绑定的，不取自报的 |
| `src/computations/v2_sequence_range_and_realtime_timer_test.mbt` | `ScopedSequence reserve_sequence_range contract …` | 用 schema 没有声明的序列也能预留区间 | 溢出、各标量类型、上界的场景改为在 `SrMisc` 上声明的序列，断言不变；未声明的序列 `sr_undeclared` 被拒且不留计数器行。空作用域的一组删去，它只在未声明的序列上断言过 | D-19 (d)：预留只收声明的序列 |
| `src/runtime/v2_runtime_contracts_test.mbt` | 「Two-phase hook assertion 7」 | 全局目标的计算给 `Job` 的一行排定时器，触发键由它自己写 | 全局目标的计算用 `host_id=None` 加名字排定；钩子收到的请求与计算给出的仍逐字段比较 | D-19 (b)：宿主记录只能是目标的记录。端到端的正对照在 `src/computation_timer_test.mbt` |
| `src/storage/internal_state_key_test.mbt`（第一部分的文件） | 「state is accessible while no older row holds it …」拆成三块 | 别人的旧格式行不影响我的状态 | 有任何旧格式的行时，每一种访问都被拒，清理之后不用重启；没有时可以访问，其它键始终可以；一个存储只查一次（用计语句数的连接断言） | 主 agent 对第 6 项的更正：旧格式的键说不清是谁的 |
| 同上 | 「clearing refuses …」 | 旧格式的行可能属于这个属主时清除被拒 | 旧格式的行不论是谁的，清除都被拒 | 同上 |
| `src/async_computations/scheduled_trigger_test.mbt` | 三处读 `__axiom_st_prog__:` 键 | `get_global_value` 读到没有值或空值 | 直接查表，没有这一行 | 这族键不在框架保留名单里，按键读它现在被拒 |
| `src/async_computations/async_hygiene_compat_test.mbt` | `run_c3_z3_coexistence_contract` | 应用的钩子收到定义自己的标签 `async:CompatItem.async_enriched`、`async:global.digest` | 收到声明的 id `CompatItem.async_enriched`、`global:async_global_digest` | N-66 (4)(b) |
| `src/runtime/runtime_test.mbt` | `ComputationSourceMap Kahn sort …` | 拓扑次序里是 handle 自报的 `post_stage`、`post_badge` | 是声明的 `Post.stage`、`Post.badge`，次序不变 | 同上 |
| `src/runtime/v2_properties_and_routing_test.mbt` | `ComputationRegistry 6 new factory keys …` | handle 的 id 是工厂给的 `direct_lookup_override` | 是声明的 `properties:Item.[cat_code,cat_label]`；工厂各被调用一次的断言不变 | 同上 |
| `src/runtime/computation_target_key_test.mbt` | 「a directly registered handle does not displace …」 | 目标相同时名单是 `["direct"]` | 目标相同时名单是 `["declared"]`，另断言工厂没有被调用：分得清是直接注册的那个 | 同上 |
| `src/async_task_table_pin_test.mbt` | 「of two definitions on one target …」 | 两个引擎各持一个与声明相等的定义，都被接受，一次排定插两条任务 | 被拒：`setup` 时，或第二个在 `setup` 之后注册的，第一次排定时；没有任务行。另加标签不同、晚注册的两种 | 一条绑定只有一个计算（主 agent 对第 5 处的答复） |
| 同上 | 「a definition whose target has no asynchronous computation binding …」 | 七条路径都报「没有声明」 | `on_sync_output_produced`、`on_async_scheduled` 两条为 `accepted`，任务表的行不变；其余五条照旧 | 钩子按钉住的目标找定义，标签相同不再把别人的计算交给它（第 6 处的答复） |
| `src/async_task_table_target_identity_test.mbt` | 「definitions in both orders …」 | 两个引擎各持一种列次序的定义，都被接受，各插一条任务 | `setup` 报同一个计算有两个，声明的任务表是空的 | 同第 5 处 |

**`src/v2_patch_and_rsm_contracts_test.mbt` 的模式 `forbid_non_internal_dict`**（C2-65 的 G 组，处置见上文「M-04 第 (3) 步」）。这一组以任意键 `user_namespace_key` 调用 `set_internal_state`；方法改收子键之后，这个请求写不出来。改为经 `set_owned_global_value` 请求写同一个键，即这样的写现在唯一能走的上下文方法。断言没有动：派发报 `DerivedFieldWriteForbidden`、整体回滚、键没有值。原调用形式由编译器排除；`set_internal_state` 本身的拒绝由 `src/runtime/state_authorization_wbtest.mbt` 逐属主、逐子键覆盖。

`src/migration/internal_state_key_wbtest.mbt`、`src/internal_state_key_test.mbt`（第一部分的文件）只加测试块；前者把一段场景提成了函数，断言不动。

### M-04 第 (6c) 步（运行期与声明一侧）：断言与本步要成立的性质相反的块

第 53 圈 A 路。「依据」一栏：「设计点名」指设计第 6 节 M-04 (6)「复评 c51 放进 (6c) 的结果」写明解除锁定；「性质相反」指没有点名、只因那条性质直接相反而改，照派发列给主 agent。

| 文件 | 块 | 旧断言 | 新断言 | 依据 |
|---|---|---|---|---|
| `src/core/accepts_manual_value_test.mbt` | 「a column of a merged entity follows its declaration, …」 | `In1.n` 有两个属主时编译通过，`accepts_manual_value` 为否 | 两种声明次序都报 `DuplicateDerivedOwner(target="property:In1.n")` | 性质相反：一个物理列只有一条声明拥有（D-11 (iv)） |
| `src/computation_write_authorization_test.mbt` | 「a grouped aggregate creates no host row by …」三块（别的计算的列、外部过程的围栏列、由计算拥有的关系的外键） | 派发报 `refused(Host.X)`，没有写任何行 | 编译报 `key column 'Host.X' is not one computation 'host_total' can write` | 性质相反：点名写的列在编译期核对，运行期的再核对删去（D-13 (iii) (I1)） |
| `src/runtime/write_authorization_wbtest.mbt` | 「records that share a table with others …」 | 键列为 `plain` 时允许、为 `agent` 时拒绝 | 只留 `plain`；键列为 `agent` 的 schema 编译不过，由 `src/declared_column_owner_test.mbt` 断言。其余断言不变 | 同上 |
| 同上 | 「every write method changes only what the table …」 | 拥有实体的计算用 `update_owned_entity` 给已有的行写 `serial` 被接受 | 被拒：库里的行没有发过号，写号就是改号。允许集的其余各项不变 | 性质相反：手工给的序号只在建行时有效 |
| `src/computation_write_authorization_test.mbt` | 「updating an owned row with its own columns, and with the number it has, …」（原名没有中间一句） | 号由 7 改为 8 被接受 | 给出已有的 7 被接受，其余列照写；另加一块：给出 8 被拒 | 同上 |
| 同上 | 异步返回的行三块（当场的外键列、送达的外键列、当场的派生列） | `refused(Doc.src)`、`refused(Doc.tagged)` | `failed(doc_feed: unowned property 'src' on 'Doc')` 等；行数仍为 0 | 设计点名（D-19「拒绝归属到谁」） |

`src/async_computations/async_target_key_identity_wbtest.mbt` 只把调用的函数由 `declared_target` 换成 `ComputationTarget::of_binding_target`，断言不变。`src/storage/internal_state_key_test.mbt` 加三块、`src/computation_timer_test.mbt` 与 `src/async_task_table_pin_test.mbt` 各加一段场景（第 52 圈 A 路验收「不阻塞的记录」第 1 条的 c、e、f、g、h 组），已有的断言不变。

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


### M-05 第 (1b) 步：第二类单元的筛选表

设计第 6 节 M-05 (1b) 与契约 3「由反向替换命令确立」的适用范围：对上文第 (1a) 步一节中 `README.mbt.md` 之外的 60 个第二类单元，在步提交 `652d219` 上按契约 3 B 类第 1–5 条反向替换并 `moon fmt` 之后，取同一单元（按种类、名字与出现序号定位，行范围的取法同第 (1a) 步）的文本与基线上该单元的文本逐字节比较。命令：`python3 -I docs/write-surface-closure/evidence/cycle-39/lane-a/rev_compare.py 652d219 <暂存目录>`，输出 `evidence/cycle-39/lane-a/rev-compare.txt` 末节。本表首列写「筛」加第二类编号，与上文划分表的行区分开。本表只给出「断言未变」这一句的命令结果，不是处置；处置在「裁定在」一栏所写的步裁定。

- 60 个单元：与基线逐字节相同 59 个，不同 1 个，未知 0 个。
- 不同的一个是 C2-11（`run_bt_with_savepoint_suite`），即上文 M-01 第 4 步一节的 W2-B，M-01 已改过它；它的剩余差异块全部在 W2-B 的行范围内。最后一栏把各单元与派发提交 `d2fef42` 上同样还原的同一单元比较，60 个都相同，所以本步对 60 个单元的改动都由反向替换还原。
- 判别对照（`evidence/cycle-39/lane-a/rev-compare-neg-class2.txt`、`rev-compare-neg-class1.txt`）：在改写后的副本里把 C2-07 第一个 `assert_eq(` 改成 `assert_not_eq(`，本表 C2-07 两栏都变为「否」；把同一文件第一类单元 C1-004 的一个 `assert_eq(` 同样改动，筛选表不变，文件级比对报出 1 个落在所列第二类行范围之外的差异块。

| 筛选行（第二类编号） | 文件 | 单元 | 基线行 | 还原后行 | 与基线逐字节相同 | 与 `d2fef42` 还原后的同一单元相同 | 裁定在 |
|---|---|---|---|---|---|---|---|
| 筛 C2-07 | `src/async_computations/async_concurrency_and_retry_test.mbt` | `Real PostgreSQL multi-connection concurrent handle_async_return delivery (same-task race, dual-order same-partition race, TOCTOU stale-overwrite prevention, and 5-way reverse-order deadlock freedom)` | 116–842 | 116–842 | 是 | 是 | M-05 第 (6) 步第二批（第 46 圈） |
| 筛 C2-08 | `src/async_computations/async_freshness_and_orphan_test.mbt` | `run_c1_s5_orphan_parking_and_displacement` | 1160–2112 | 1160–2112 | 是 | 是 | M-06 第 (4) 步（第 54 圈） |
| 筛 C2-09 | `src/async_computations/external_process_test.mbt` | `run_c03_full_lifecycle_suite` | 1083–1818 | 1083–1818 | 是 | 是 | M-05 第 (6) 步第三批第一部分（第 51 圈） |
| 筛 C2-10 | `src/async_computations/v21_bt_hooks_and_atomic_baseline_test.mbt` | `run_bt_direct_hooks_suite` | 194–504 | 194–504 | 是 | 是 | M-06 |
| 筛 C2-11 | `src/async_computations/v21_bt_hooks_and_atomic_baseline_test.mbt` | `run_bt_with_savepoint_suite` | 1079–1420 | 893–1208 | 否 | 是 | M-06 |
| 筛 C2-12 | `src/computations/agg_differential_oracle_test.mbt` | `run_m01_agg_diff_oracle_seed` | 1975–2879 | 1975–2879 | 是 | 是 | M-06 第 (4) 步（第 54 圈） |
| 筛 C2-13 | `src/computations/scoped_sequence_contract_test.mbt` | `verify_q04_c2_q1_scoped_sequence_suite` | 6–1243 | 6–1243 | 是 | 是 | M-05 第 (6) 步第三批第一部分（第 51 圈） |
| 筛 C2-14 | `src/computations/scoped_sequence_contract_test.mbt` | `verify_q04_c2_q2_custom_event_and_registry_suite` | 1259–1895 | 1259–1895 | 是 | 是 | M-05 第 (6) 步第三批第一部分（第 51 圈） |
| 筛 C2-15 | `src/computations/scoped_sequence_host_boundary_test.mbt` | `verify_r1_allowed_host_topologies` | 257–1777 | 257–1777 | 是 | 是 | M-05 第 (6) 步第二批（第 46 圈） |
| 筛 C2-16 | `src/computations/transform_contract_test.mbt` | `verify_q04_c1_t1_data_track_suite` | 68–1081 | 68–1081 | 是 | 是 | M-05 第 (6) 步第二批（第 46 圈） |
| 筛 C2-17 | `src/computations/v21_ivm_auto_host_and_rsm_cas_test.mbt` | `run_v21_auto_create_host_matrix` | 355–881 | 355–881 | 是 | 是 | M-06 第 (4) 步（第 54 圈） |
| 筛 C2-18 | `src/computations/v21_mealy_rsm_and_atomic_init_test.mbt` | `run_mealy_rsm_case` | 19–463 | 19–463 | 是 | 是 | M-05 第 (6) 步第二批（第 46 圈） |
| 筛 C2-19 | `src/computations/v21_mealy_rsm_and_atomic_init_test.mbt` | `run_atomic_init_rules_case` | 659–1128 | 659–1128 | 是 | 是 | M-06 第 (4) 步（第 54 圈） |
| 筛 C2-20 | `src/computations/v21_mealy_rsm_and_atomic_init_test.mbt` | `run_shared_event_host_match_truth_table_case` | 1326–1589 | 1326–1589 | 是 | 是 | M-05 第 (6) 步第二批（第 46 圈） |
| 筛 C2-21 | `src/computations/v2_keyed_projection_contract_test.mbt` | `v2 KeyedProjection: factory registration, error guards & real upsert concurrent-delete race retry/escalation` | 327–607 | 327–607 | 是 | 是 | M-05 第 (6) 步第二批（第 46 圈） |
| 筛 C2-22 | `src/declaration_taboo_fuzz_test.mbt` | `registered_taboo_cells` | 491–3957 | 491–3957 | 是 | 是 | M-05 第 (6) 步首批（第 46 圈） |
| 筛 C2-23 | `src/declaration_taboo_fuzz_test.mbt` | `registered_legal_twin_cells` | 3959–5030 | 3959–5030 | 是 | 是 | M-05 第 (6) 步第二批（第 46 圈） |
| 筛 C2-24 | `src/facade_test.mbt` | `facade covers v2.1 public APIs across locking, batch writes, savepoint, PII context, outbox scrubbing, and index degradation` | 1698–2057 | 1698–2057 | 是 | 是 | M-06 第 (2) 步（第 54 圈） |
| 筛 C2-25 | `src/filtered_views_cascade_test.mbt` | `verify_f3_filtered_views_reactive_cascade` | 420–898 | 420–898 | 是 | 是 | M-06 第 (3) 步（第 54 圈） |
| 筛 C2-26 | `src/insert_time_rsm_initial_state_write_api_test.mbt` | `itrsw_run` | 86–228 | 86–228 | 是 | 是 | M-06 第 (1) 步（审计一组，第 53 圈）与第 (2) 步（其余各组，第 54 圈） |
| 筛 C2-27 | `src/merged_and_downstream_freeze_test.mbt` | `verify_m1_controller_and_counts_suite` | 316–477 | 316–477 | 是 | 是 | M-05 第 (6) 步第二批（第 46 圈） |
| 筛 C2-28 | `src/merged_and_downstream_freeze_test.mbt` | `verify_d1_downstream_freeze_suite` | 493–885 | 493–885 | 是 | 是 | M-06 第 (4) 步（第 54 圈） |
| 筛 C2-29 | `src/merged_and_downstream_freeze_test.mbt` | `verify_m2_merged_relation_and_common_derived_suite` | 901–1164 | 901–1164 | 是 | 是 | M-05 第 (6) 步第二批（第 46 圈） |
| 筛 C2-30 | `src/merged_and_downstream_freeze_test.mbt` | `verify_c5_runtime_and_count_regressions_suite` | 1296–1813 | 1296–1813 | 是 | 是 | M-05 第 (6) 步第二批（第 46 圈） |
| 筛 C2-31 | `src/mesh_reference_archetype_test.mbt` | `run_mesh_loops_1_and_2` | 1747–2942 | 1747–2942 | 是 | 是 | M-05 第 (6) 步第二批（第 46 圈） |
| 筛 C2-32 | `src/migration/execution_contract_wbtest.mbt` | `run_e1_suite_on_driver` | 394–1032 | 394–1032 | 是 | 是 | M-05 第 (6) 步第二批（第 46 圈） |
| 筛 C2-33 | `src/migration/migration_destructive_fuzz_wbtest.mbt` | `run_destructive_fuzz_seed` | 580–1728 | 580–1728 | 是 | 是 | M-05 第 (6) 步第二批（第 46 圈） |
| 筛 C2-34 | `src/migration/migration_generative_fuzz_wbtest.mbt` | `run_generative_fuzz_seed` | 530–1436 | 530–1436 | 是 | 是 | M-05 第 (6) 步第二批（第 46 圈） |
| 筛 C2-35 | `src/migration/v2_column_promotion_and_takeover_wbtest.mbt` | `run_c02_02_sqlite_promotion_suite` | 847–1219 | 847–1219 | 是 | 是 | M-05 第 (6) 步第二批（第 46 圈） |
| 筛 C2-36 | `src/migration/v2_column_promotion_and_takeover_wbtest.mbt` | `SQLite Phase 1/Phase 2 unique constraint & managed index lifecycle boundary: kill-resume, rollback preservation, join-table & scaled PartialUnique` | 1761–2306 | 1761–2306 | 是 | 是 | M-05 第 (6) 步第二批（第 46 圈） |
| 筛 C2-37 | `src/now_ms_default_insert_paths_test.mbt` | `nmd_controller_run` | 318–355 | 318–355 | 是 | 是 | M-05 第 (6) 步第三批第一部分（第 51 圈） |
| 筛 C2-38 | `src/now_ms_default_insert_paths_test.mbt` | `nmd_keyed_run` | 707–739 | 707–739 | 是 | 是 | M-05 第 (6) 步第三批第一部分（第 51 圈） |
| 筛 C2-39 | `src/now_ms_default_insert_paths_test.mbt` | `nmd_host_run` | 1182–1233 | 1182–1233 | 是 | 是 | M-05 第 (6) 步第三批第一部分（第 51 圈） |
| 筛 C2-40 | `src/now_ms_default_insert_paths_test.mbt` | `nmd_relation_transform_run` | 1250–1351 | 1250–1351 | 是 | 是 | M-05 第 (6) 步第三批第一部分（第 51 圈） |
| 筛 C2-41 | `src/now_ms_default_insert_paths_test.mbt` | `nmd_ordering_run` | 1522–1597 | 1522–1597 | 是 | 是 | M-05 第 (6) 步第三批第一部分（第 51 圈） |
| 筛 C2-42 | `src/now_ms_default_insert_paths_test.mbt` | `nmd_merged_run` | 1616–1651 | 1616–1651 | 是 | 是 | M-05 第 (6) 步第三批第一部分（第 51 圈） |
| 筛 C2-43 | `src/now_ms_default_insert_paths_test.mbt` | `nmd_merged_relation_run` | 1653–1727 | 1653–1727 | 是 | 是 | M-05 第 (6) 步第三批第一部分（第 51 圈） |
| 筛 C2-44 | `src/pg_full_stack_transactions_e2e_test.mbt` | `run_full_stack_tx_e2e` | 116–520 | 116–520 | 是 | 是 | M-06 第 (3) 步（第 54 圈） |
| 筛 C2-45 | `src/runtime/async_hook_test.mbt` | `AsyncTaskLifecycleHook receives on_mutations_propagated even with zero computation handles across fact, storage-tx, BT, and retention paths` | 59–149 | 59–149 | 是 | 是 | M-06 第 (2) 步（第 54 圈；测试名随之改动，`rev_compare.py` 按名字找不到，报 `UNKNOWN`） |
| 筛 C2-46 | `src/runtime/external_process_coownership_guard_test.mbt` | `run_ep_coownership_guard_matrix` | 27–790 | 27–790 | 是 | 是 | M-06 第 (3) 步（第 54 圈） |
| 筛 C2-47 | `src/runtime/external_process_coownership_guard_test.mbt` | `run_merged_ep_member_rsm_version_guard_case` | 806–1099 | 806–1099 | 是 | 是 | M-05 第 (6) 步首批（第 46 圈） |
| 筛 C2-48 | `src/runtime/runtime_test.mbt` | `DerivedFieldGuard blocks all external entity/property/relation tamper paths and rolls back actions` | 933–1167 | 933–1167 | 是 | 是 | M-05 第 (6) 步第三批第一部分（第 51 圈） |
| 筛 C2-49 | `src/runtime/runtime_test.mbt` | `DerivedFieldGuard blocks inline foreign-key writes for OneToOne, ManyToOne, and OneToMany derived relations` | 1771–2073 | 1771–2073 | 是 | 是 | M-05 第 (6) 步第三批第一部分（第 51 圈） |
| 筛 C2-50 | `src/runtime/v21_transactional_audit_test.mbt` | `run_tx_audit_single_dispatch_suite` | 175–573 | 175–573 | 是 | 是 | M-06 第 (1) 步（第 53 圈） |
| 筛 C2-51 | `src/runtime/v21_transactional_audit_test.mbt` | `run_tx_audit_business_tx_suite` | 575–861 | 575–861 | 是 | 是 | M-06 第 (1) 步（第 53 圈） |
| 筛 C2-52 | `src/runtime/v2_hierarchy_retention_audit_test.mbt` | `Controller::maintain_entity_retention SQL ROW_NUMBER() window Cap (0-SELECT direct DELETE vs ID-only subscribed propagate + bad-oracle self-check) on SQLite and PostgreSQL 18.4` | 656–852 | 656–852 | 是 | 是 | M-05 第 (6) 步首批（第 46 圈） |
| 筛 C2-53 | `src/runtime/v2_properties_and_routing_test.mbt` | `Properties + RecordPatch full pipeline, DerivedFieldGuard precision, same-table coexistence without false cycles, and consolidated event` | 246–814 | 246–814 | 是 | 是 | M-05 第 (6) 步第三批第二部分（第 51 圈） |
| 筛 C2-54 | `src/runtime/v2_properties_and_routing_test.mbt` | `RecordPatch unowned-column rejection, _isDeleted_ hard delete, and Relation Properties` | 865–1125 | 865–1125 | 是 | 是 | M-04 第 (5) 步 |
| 筛 C2-55 | `src/runtime/v2_properties_and_routing_test.mbt` | `External ComputationBinding Invariant A: external ComputationBinding(Relation) guards inline FK on ManyToOne, OneToMany, OneToOne, and MergedEntity members` | 1612–1857 | 1612–1857 | 是 | 是 | M-05 第 (6) 步第三批第二部分（第 51 圈） |
| 筛 C2-56 | `src/runtime/v2_properties_and_routing_test.mbt` | `run_d_c7_01_invariant_c_on_driver` | 1917–2253 | 1917–2253 | 是 | 是 | M-05 第 (6) 步第三批第二部分（第 51 圈） |
| 筛 C2-57 | `src/runtime/v2_update_policy_pushdown_test.mbt` | `run_runtime_update_policy_pushdown_suite` | 364–808 | 364–808 | 是 | 是 | M-06 第 (3) 步（第 54 圈） |
| 筛 C2-58 | `src/v21_batch_create_and_facade_test.mbt` | `run_batch_create_full_stack` | 8–313 | 8–313 | 是 | 是 | M-06 |
| 筛 C2-59 | `src/v21_batch_create_and_facade_test.mbt` | `run_batch_260_benchmark` | 327–459 | 327–459 | 是 | 是 | M-05 第 (6) 步首批（第 46 圈；本步改写，两栏是 `652d219` 上的结果，改写后见该节「反向还原」） |
| 筛 C2-60 | `src/v21_batch_create_and_facade_test.mbt` | `top-level @axiom facade re-exports unsupported index method degradation helpers and ManagedRuntime config` | 473–538 | 473–538 | 是 | 是 | M-05 第 (6) 步首批（第 46 圈） |
| 筛 C2-61 | `src/v21_record_reader_and_policy_test.mbt` | `run_record_reader_all_8_types_suite` | 203–564 | 203–564 | 是 | 是 | M-06 第 (3) 步（第 54 圈） |
| 筛 C2-62 | `src/v21_record_reader_and_policy_test.mbt` | `run_policy_decision_and_action_rejected_suite` | 566–1641 | 566–1641 | 是 | 是 | M-06 第 (3) 步（第 54 圈） |
| 筛 C2-63 | `src/v21_related_record_lock_test.mbt` | `PostgreSQL RelatedRecordLock deterministic zero AB-BA deadlock and FK drift TOCTOU retry convergence` | 779–1284 | 779–1284 | 是 | 是 | M-06 第 (3) 步（第 54 圈） |
| 筛 C2-64 | `src/v2_patch_and_rsm_contracts_test.mbt` | `run_patch_eval_div_mod_zero_parity_suite` | 19–662 | 19–662 | 是 | 是 | M-05 第 (6) 步第三批第二部分（第 51 圈） |
| 筛 C2-65 | `src/v2_patch_and_rsm_contracts_test.mbt` | `run_computation_context_encapsulation_negative_suite` | 1246–1564 | 1246–1564 | 是 | 是 | M-04 第 (3) 步 |
| 筛 C2-66 | `src/vertical_spine_e2e_test.mbt` | `e2e vertical spine: unidirectional data flow DerivedFieldGuard across direct writes, actions, derived entities, and derived relation inline FKs` | 2079–2451 | 2079–2451 | 是 | 是 | M-05 第 (6) 步第二批（第 46 圈） |

### M-05 第 (5) 步：README 六个单元迁到交互派发

被删除的符号：`Controller::create_fact`、`create_facts_batch`、`update_fact`、`delete_fact`、`create_relation`、`update_relation`、`delete_relation`，`ManagedRuntime::create_fact`、`create_facts_batch`。方法体按 D-07 原样搬入 `TestWriter`（`src/runtime/test_writer.mbt`）。

人口：在派发提交 `aefaae5` 上只删这九个方法，README 尚未改写。`moon check --deny-warn` 在 native 与 js 上各报 15 处 `[4015]`，全部在 `README.mbt.md`，两份报错位置相同（`evidence/cycle-40/lane-a/01-delete-before-readme-native.txt`、`01-delete-before-readme-js.txt`）。按基线行，这 15 处是：

- C2-01：232、239、251、287；
- C2-02：423；
- C2-03：606、611；
- C2-04：733、738、745、845；
- C2-05：1044、1125；
- C2-06：1223、1231。

与上文第二类表「调用处」一列的 4、1、2、4、2、2 相同。非 README 文件没有报错，因为它们已在 M-05 第 (1b) 步改经测试支撑入口。

改写方式：每个单元在自己的 schema 里声明 `Interaction::public`，动作为 `ActionKind::Create`、数据为被播种的实体；`register_action` 的处理器做 `wctx.create_fact(<实体>, ictx.payload)`。原来的直写改为派发该交互，需要记录时取 `DispatchResult::latest_record(<实体>)`。原来的断言行除下表注明的两处外未改。README 与基线 `e225a67` 的差异有 39 个块，全部落在 C2-01–C2-06 的基线行范围内，其中两块是已登记的 314、322 行（`evidence/cycle-40/lane-a/rev-compare.txt` 的「README.mbt.md」一段，范围外 0 块）。README 中 `@test_support`、`TestCap`、`@kernel.Cap`、`test_writer`、`TestWriter` 各出现 0 次（`readme-checks.txt`）。

下表的「组」是涉及被删符号的断言组，以及断言读到被删符号所建记录的组。新行号取自提交 `d9076f6`。

| 单元 | 组 | 基线行 | 原断言表达的行为 | 处置 | 迁移后位置（`d9076f6` 行） | 理由 |
|---|---|---|---|---|---|---|
| C2-01 | 播种交互 | — | — | — | 声明 98–110，模块 `interactions` 114，处理器 241–247 | 为下面四组提供写入口 |
| C2-01 | A1 | 230–247（调用 232、239，断言 246） | 同一自然键 `slug` 写两次收敛为同一行：两次直写返回同一个 `id` | 迁到交互派发；断言改写 | 250–279（派发 252–263、264–272，断言 277–278） | 第二次派发经 `Entity.identity` 收敛，不产生 `Workspace` 变更，它的 `DispatchResult` 里没有记录（`readme-probes.txt` 第 1 项：`mutations=0`，`latest_record` 为 `None`）。所以 `ws2.id()` 无从取得，原断言 `ws1.id() == ws2.id()` 改为「`slug = studio-alpha` 的行恰有 1 行，且 `id` 等于第一次所建」。被断言的仍是「重复自然键收敛到已有行」。负对照：去掉 `identity` 后第 277 行报 `2 != 1`（`readme-probes.txt` 第 4 项）。原断言另一半「收敛的建行返回已有记录」的已有覆盖：C2-23 `registered_legal_twin_cells`（`src/declaration_taboo_fuzz_test.mbt` 第 4342–4368 行，`d9076f6`）经 `TestWriter::create_fact` 断言第二次同键建行返回第一次的 `id` 与载荷；该方法体与被删的 `Controller::create_fact` 相同，交互内的 `ActionWriteContext::create_fact` 与它同经 `insert_entity_row_in_tx`（`src/runtime/controller.mbt` 第 519 行）；存储层另有 `run_create_batch_storage_contracts`（`src/storage/v21_cross_dialect_decode_and_batch_test.mbt` 第 526 行）断言批内重复键返回同一 `id` |
| C2-01 | A2 | 249–264（调用 251 在 `try` 内，断言 264） | 负的 `Decimal` 余额被 `CheckConstraint` 拒绝 | 迁到交互派发 | 281–300（派发 283，断言 300） | 约束在交互内的写入同样生效；`catch` 分支与基线相同。负对照：去掉 `CheckConstraint` 后派发成功，第 300 行的断言失败（改动后的文件少 8 行，报在第 292 行；`readme-probes.txt` 第 5 项） |
| C2-01 | A3 | 266–284 | 受保护交互以跨模块 `PolicyBinding` 拒绝非法载荷 | 不涉及被删符号，未改 | 302–320 | 只读取 A1 所建行的 `ws_id` |
| C2-01 | A4 | 286–324（调用 287；断言 304、312、315–320、323–324） | 合法派发使无键 `Summation`、多列 `Lookup` 与 `KeyedProjection` 一并收敛 | 迁到交互派发 | 322–365（播种 323–334；断言 345、353、356–361、364–365） | 只换 `AssetVersion` 的播种方式；断言行未改。314、322 两行是 M-03 第 (2) 步已登记的改写（见下文「可执行文档」） |
| C2-02 | 播种交互 | — | — | — | 声明 416–420，模块 433，处理器在 `replica_ctrl` 上 467–469 | 文档写在副本库上，与基线相同 |
| C2-02 | B1 | 415–430（调用 423，断言 430） | 超过内联上限的载荷建行时卸载到 `ExternalBlobStore` | 迁到交互派发 | 471–484（派发 472–483，断言 484） | 卸载发生在存储写入，交互内写入同样经过。负对照：把内联上限改大后第 484 行失败（`readme-probes.txt` 第 6 项） |
| C2-02 | B2 | 432–456 | 未订阅的 `Auto` Get 路由到副本，主库 `_InteractionEvent_` 为 0 行；读回的描述符与字节等于原载荷 | 迁到交互派发（只换种子） | 486–510（断言未改） | 播种的派发由 `replica_ctrl` 在副本库执行，事件行落在副本库，主库计数仍为 0 |
| C2-03 | 播种交互 | — | — | — | 声明 572–576，模块 637，处理器 660–662（在 `verify_handler_closure` 之前） | `handler_closure_violations` 仍为空（665） |
| C2-03 | C1 | 606–615 | 两个任务以 `draft` 状态建立 | 迁到交互派发 | 668–687 | 记录取自 `latest_record("RenderJob")` |
| C2-03 | C2–C4 | 617–697（断言 642、644、657、668、678、686–690、697） | RSM 迁移、事务内 `_Outbox_` 两条、过期围栏被忽略、匹配围栏结算、定时触发器使第二个任务过期 | 迁到交互派发（只换种子） | 689–769（断言 714、716、729、740、750、758–763、769） | 断言行未改；`createJob` 的事件不在 RSM 的转移表里 |
| C2-04 | 播种交互 | — | — | — | 声明 790–800，`schema_v1` 801–807，`schema_v2` 880–887（同一组交互），注册函数 808–816，调用 825、895 | v1 与 v2 声明同一组交互，迁移差异不含交互变化 |
| C2-04 | D1 | 733–751 | v1 播种一个项目、两个片段 | 迁到交互派发 | 830–857 | — |
| C2-04 | D2 | 836–842 | 接管回填后 `clip_count = 2` | 迁到交互派发（只换种子） | 947–953 | 断言行未改 |
| C2-04 | D3 | 844–858（调用 845，断言 858） | 迁移后新增片段，`clip_count` 实时变为 3 | 迁到交互派发 | 955–971（派发 956，断言 971） | 交互内建行同样触发 `Count` 增量 |
| C2-04 | D4 | 859–862 | 存储的迁移清单哈希等于 `schema_v2` 构建的哈希 | 不涉及被删符号，未改 | 972–975 | 两侧都由同一个 `schema_v2` 得出 |
| C2-05 | 播种交互 | — | — | — | 声明 1091–1116，模块 1122，处理器 1181–1187 | `CreateStudioOwner` 的载荷把 `signing_key` 声明为 `Secret`。该交互的 `_InteractionEvent_` 行的 `payload_json` 只有 `display_name`，任何文本列都不含原始密钥（`readme-probes.txt` 第 3 项） |
| C2-05 | E1 | 1044–1051，以及读到它的 1053–1122、1156–1185 | 建立所有者；策略条件 `owner_must_exist` 放行；水合后的 JSON 含所有者名，不含两个密钥 | 迁到交互派发 | 1190–1202；读到它的断言 1233、1258–1273、1334–1338 未改 | 记录取自 `latest_record("StudioOwner")` |
| C2-05 | E2 | 1124–1154（调用 1125，断言 1140、1154） | 跨实体 `Exists` / `NotExists` 半连接下推 | 迁到交互派发 | 1275–1307（派发 1276，断言 1293、1307） | — |
| C2-06 | 播种交互 | — | — | — | `Schema::new(..., interactions=[CreateInvoice])` 1370–1384，处理器 1387–1390 | 处理器把载荷（含可选的 `id`）原样作为建行数据 |
| C2-06 | F1 | 1223–1230 | 建行数据里给出的文本 `id` 原样作为记录 ID | 迁到交互派发 | 1392–1404 | 断言行未改 |
| C2-06 | F2 | 1231–1235 | 不给 `id` 时取全局序列的 `rec_<n>`；基线为 `rec_1` | 迁到交互派发；期望值改为 `rec_3` | 1405–1415（断言 1415，注释 1414） | 两次派发各写一行 `_InteractionEvent_`，它们与业务行共用同一序列，先取走 `rec_1`、`rec_2`（`readme-probes.txt` 第 2 项）。README 第 1358 行（基线 1205）说明这个序列「shared by all entities and internal rows」，新期望值正是这句话的实例。断言仍是对序列取值的精确断言 |

- **处置合计。** 6 个单元，15 处调用全部迁到交互派发，在原单元内迁移，没有新文件。其中 2 处的断言改写：A1 的断言形式、F2 的期望值。另有 5 组只换种子、断言行未改，2 组不涉及被删符号。留在测试支撑入口 0 组：README 是对外文档，不写 `TestCap`（契约 3「可执行文档」）。随写面删除 0 组。
- **测试数。** README 仍为 7 个测试块；`ci.sh` 在 `d9076f6` 上为 82 / 843 / 810，与基线相同，没有减少（`evidence/cycle-40/lane-a/ci.txt`）。
- **反向还原（契约 3 B 类）。** 非 README 的 144 个文件按 B 类还原后，与派发提交 `aefaae5` 上同样还原的结果逐字节相同。145 个文件里只有 README 不同，它的 39 个块都在 C2-01–C2-06 的范围内（`rev-compare.txt`；负对照见 `rev-compare-neg.txt`）。
- **README 里留下的文档句子。** README 第 1360 行（基线 1207）的说明文字仍列出 `Controller::create_fact`。它在单元范围之外，本步不改（README 的差异只允许落在单元范围与 314、322 行之内）。按 R-08，文档句子在 M-07 第 1 步检索取数。后来第 55 圈的文档一步（`4487c29c`）已改这一句，见「可执行文档」的「第 55 圈：说明文字」。

### M-05 第 (6) 步首批：五个单元（B4 的校准批，第 46 圈 B 路）

被删除的符号同第 (5) 步一节（`Controller` 的七个直写方法与 `ManagedRuntime` 的两个转发，方法体按 D-07 原样搬入 `TestWriter`）。本批的单元在第 (1b) 步已改经测试支撑入口；本步只改写处置不是「留在测试支撑入口」的单元。

- **取批。** 「裁定在」为 M-05、不在 `README.mbt.md` 的第二类单元共 38 个；其中 16 个在 `evidence/cycle-46/lane-b-excluded-test-files.md` 所列的文件里（C2-09、C2-13、C2-14、C2-37–C2-43、C2-48、C2-49、C2-53、C2-55、C2-56、C2-64），本批不取（账本 N-65 (2)）；余 22 个。本批取整单元 5 个：C2-22、C2-47、C2-52、C2-59、C2-60，组数合计 6（设计第 6 节 M-05「(6) 起」：组数 4–6）。
- **组的数法。** 同 `evidence/process-review-1/m05-m06-census.md` 第 6.1 节的刺激簇：一个被删调用，或中间不隔断言、也不隔保留入口操作的一串被删调用，加上单元内（或单元的结果被判定处）依赖它的断言；断言归给它依赖的最近一个刺激簇。
- **读的版本。** 原文读基线 `e225a67`；表中「基线行」是基线的行号，「迁移后位置」是本步提交 `a153770` 的行号。C2-59 以外的四个单元在本步未改；C2-22、C2-47、C2-52 的行号与派发提交 `7b59fcc` 相同，C2-60 与 C2-59 在同一文件、在它之后，行号后移 42 行（测试块头 `7b59fcc` 490 行、`a153770` 532 行；写入 545 → 587 行）。

| 单元 | 组 | 基线行 | 涉及的写面 | 原断言表达的行为 | 处置 | 迁移后位置（`a153770` 行） | 理由 |
|---|---|---|---|---|---|---|---|
| C2-22 `registered_taboo_cells` | G1 状态机歧义转移（格 `state_machine_ambiguous_runtime_transition`） | 1637–1665（`create_fact` 1639、`update_fact` 1647，都在 `try` 内；`catch` 1653–1665）；格的结果由 `evaluate_taboo_cell`（基线 5033 起）判定，断言在测试块 5213 的 5226 行 | `create_fact`、`update_fact` | 宿主上两条转移在同一次 `Update`（`trigger_keys=["label"]`）上从 `s0` 去往不同的状态；第一次匹配的更新报 `ComputationFailed`，消息含 `ambiguous`，错误原样到达写入的调用方，格判为「按预期拒绝」 | 留在测试支撑入口 | — | 断言依赖两件事。(a) 歧义检测：`src/computations/state_machine.mbt` 663–675 行 `distinct_nexts.length() > 1` 分支，与写入口无关；经交互派发到达同一分支的已有覆盖是 `src/computations/state_machine_contract_test.mbt` 1057–1074 行（`7b59fcc`，`amb_ctrl.dispatch("Decide")` 报 `ambiguous`；那里的转移由交互事件触发，本格由宿主的更新触发，进入同一分支）。(b) 计算在写入的传播里报的错，经写入口的 `catch`（`lift_runtime_error`、`sanitize_runtime_error`）原样交给调用方，格只有在拿到 `ComputationFailed` 且消息含 `ambiguous` 时才判为按预期拒绝：这是写入口的语义，测试支撑入口必须与被删入口一致（P-5 (b)）；`TestWriter::update_fact` 是被删方法体原样搬入（D-07）。处置按 (b) 定。单元行范围经 B 类反向替换后与基线逐字节相同（`evidence/cycle-46/lane-b/rev-compare-a153770.txt` 筛选表 C2-22 两栏 yes） |
| C2-47 `run_merged_ep_member_rsm_version_guard_case` | G1 交互之外改共管列 | 1080–1097（`update_fact` 1082 在 `try` 内，`catch` 1090–1094，断言 1095–1098） | `update_fact` | 交互之外的更新写外部过程共管列 `result_url`，即使以具体成员状态机的版本列 `ver` 为条件，也报 `DerivedFieldWriteForbidden(field="result_url")` | 留在测试支撑入口 | — | 交互之外的写过 `DerivedFieldGuard::check_write`（`src/runtime/protocol.mbt` 2250–2276），它对共管列没有豁免；带守卫列的豁免只在 `check_action_update` 的 `Protected` 分支里（2204 起）。M-05、M-06 之后，交互之外对事实更新调用 `check_write` 的只剩 `TestWriter::update_fact`（`src/runtime/test_writer.mbt` 199 行，被删方法体原样搬入），所以断言保护的是测试支撑入口与被删入口一致的守卫（P-5 (b)）：测试不能经它往共管列里播种。应用一侧的同一守卫，同一单元里另有经交互派发的断言：`Public` 交互带 `ver` 条件的更新被拒（基线 1062–1078 的 `caught_public`，经 `check_action_update` 2212 行转到 `check_write`）。自查：在临时副本里去掉 `TestWriter::update_fact` 的 `check_write` 调用，本单元在 SQLite 与 PostgreSQL 上都失败于最后一条断言（现行 1105–1108 行），其前的断言通过；不改的副本通过（`evidence/cycle-46/lane-b/c2-47-self-check.txt`；同文件 M-06 的 C2-46 也随之失败）。单元行范围经反向替换后与基线逐字节相同（同上 C2-47 一行） |
| C2-52 `Controller::maintain_entity_retention SQL ROW_NUMBER() window Cap (…)` | G1 播种 | 748–787（三重 `create_fact` 752、760、768，在 750 起的循环内；断言 779–782、784–787） | `create_fact` | 三个带 `Cap` 留存的实体各播种 30 行；经 `register_handle` 注册的两个全局计算看到播种的建行事件：计数 30、按字段求和 1650 | 留在测试支撑入口 | — | 这是数据进入方式，不是被测对象。单元的被测对象是 `maintain_entity_retention`（测试名；其后 789–842 行的断言依赖保留入口 `maintain_entity_retention`，不归本组）。R1 命中的 "direct DELETE" 指留存执行的那一条 SQL `DELETE`（基线 796 行 `count_kind("DELETE") == 1`），不是 `delete_fact`。播种后的两条断言核对留存断言所依据的初始状态；播种的建行事件传给已注册计算，是写入口的语义，`TestWriter::create_fact` 是被删方法体原样搬入（D-07）。单元行范围经反向替换后与基线逐字节相同（同上 C2-52 一行） |
| C2-59 `run_batch_260_benchmark` | G1 260 行批量建行 | 384–434 与 457（播种 `PerfBucket` 386，预热空批 400，计时批 403；断言 405、428、432、434，以及 457 的 `batch_ms < 500`） | `create_facts_batch` | 260 行一批写入：返回全部 260 条记录；按键 `Count` 与 `Summation` 由一次传播精确收敛（每桶 52，合计 260 与 33930）；耗时在 500 毫秒之内 | 迁到交互派发 | 交互声明 360–370、模块 374，处理器 406–416，辅助闭包 `import_into` 417–430；播种 442、预热 456、计时批 459；断言 461、484、488、490、515，文字未改 | 单元的被测对象就是批量建行入口本身（测试块名「create_facts_batch 260-row single-transaction IVM benchmark」，文件头写的是 `Controller`、`ActionWriteContext`、`BusinessTransactionScope` 上的单事务批量建行）。删除之后，应用能到达的批量建行是交互之内的 `ActionWriteContext::create_facts_batch`（`src/runtime/controller.mbt` 533–562），它与被删方法共用 `insert_entity_rows_in_tx`（`src/runtime/row_insert.mbt` 59 行），事件由派发统一传播一次。这一行为不是测试支撑入口必须保持的语义：P-5 要求的是夹具改写只换调用、断言不变，与播种入口的批量性能无关。已有覆盖不等价：C2-58（M-06 裁定）经 `ImportTasks` 派发 2 行（现行 125–139、207–224 行），覆盖收敛，不覆盖 260 行的规模与耗时。所以在原单元内迁移：`ImportPerfRows` 的处理器把暂存的行以一次 `wctx.create_facts_batch` 写进载荷所指的实体，把返回的记录存进外部变量；播种 `PerfBucket` 与预热同经此交互。判别（`evidence/cycle-46/lane-b/c2-59-discrimination.txt`，临时副本里改产品代码，只运行本测试块）：`ActionWriteContext::create_facts_batch` 少写最后一行，失败于 461 行（`259 != 260`）；它不把事件交给派发，在 478 行中止（`cnt` 无值，即未传播）；`TestWriter::create_facts_batch` 少写最后一行，本单元仍通过。对照本步之前的单元：`TestWriter` 的同一改动使它失败于 419 行，`ActionWriteContext` 的同一改动它照样通过。即覆盖由测试支撑入口移到了应用的批量路径。耗时断言按墙钟判定，与基线同样不由变体判别 |
| C2-59 | G2 与逐行建行的比较 | 436–449 与 458（260 次 `create_fact` 439，在 438 起的循环内；断言 458 `batch_ms < single_ms`） | `create_fact` | 一批 260 行比 260 次各自一个事务的单行写入快 | 迁到交互派发 | 循环 494–506（每次派发 `CreatePerfRow`，处理器 413–416 以 `wctx.create_fact` 写载荷为一行）；断言 516，文字未改 | 被比较的是应用建行的两种方式：260 次派发各建一行，对一次派发批量建 260 行。两边都含派发的固定开销（每次派发一行 `_InteractionEvent_`），比较的仍是 N 个事务对 1 个事务。派发在处理器报错时把错误抛给调用方（`Controller::dispatch` 返回 `DispatchResult raise RuntimeError`），所以循环跑完即 260 次写入都成功。判别（`evidence/cycle-46/lane-b/c2-59-g2-check.txt`，临时副本里让单行写入在第一句报错，只运行本测试块）：`ActionWriteContext::create_fact` 报错时本单元失败，`TestWriter::create_fact` 报错时本单元通过；本步之前的单元正好相反。实测：只运行本测试块（native，`c2-59-discrimination.txt` 的 `none` 与 `TW-drop-last` 两次）SQLite 1 毫秒对 23 毫秒，PostgreSQL 5 毫秒对 313–326 毫秒；`ci.sh` 全量并行时（`ci-a153770.txt`）native 上 SQLite 1 对 41、PostgreSQL 14 对 3246，js 上 SQLite 4 对 80、PostgreSQL 14 对 3230。只运行本测试块时单行一侧在 PostgreSQL 上，本步之前的单元为 257–265 毫秒，本步之后为 313–326 毫秒，多出的是每次派发的开销（两份判别输出中单行一侧没有受改动影响的变体：`c2-59-g2-check.txt` 的 `before-AWC-…`、`after-TW-…`，`c2-59-discrimination.txt` 的 `none`、`TW-drop-last`、`HEAD-unit-AWC-drop-last`） |
| C2-60 `top-level @axiom facade re-exports unsupported index method degradation helpers and ManagedRuntime config` | G1 降级后建行 | 527–530（`create_facts_batch` 527；断言 530 `recs.length() == 1`） | `create_facts_batch` | 以 `ignore_unsupported_index_methods=true` 建的控制器在 SQLite 上跳过 HNSW 索引，表照常可写 | 留在测试支撑入口 | — | 这是数据进入方式，不是被测对象：R1 只命中文件名（"batch create"）；单元的被测对象是门面重导出的索引降级辅助函数与 `ControllerConfig`（测试名，以及基线 475–486、532–537 行的其余断言）。写入是否成功取决于 `setup` 建出的表，与经哪个写入口无关；`TestWriter::create_facts_batch` 是被删方法体原样搬入（D-07）。单元行范围经反向替换后与基线逐字节相同（同上 C2-60 一行；它在本步提交上的还原后行号是 523–588，因为 C2-59 变长了） |

- **处置合计。** 5 个单元、6 组：留在测试支撑入口 4 组（C2-22、C2-47、C2-52、C2-60，各 1 组），迁到交互派发 2 组（C2-59 的 G1、G2，在原单元内迁移，没有新文件），随写面删除 0 组。断言行没有改动，也没有删除。
- **判断数。** 按设计第 6 节「契约 3 C 类的判断数」：处置为留在测试支撑入口、且单元行范围经反向替换后与基线逐字节相同的 4 个单元，各整体计 1；C2-59 的两组处置相同、理由不同，计 2。合计 6 个判断，每单元 1.2。
- **反向还原（契约 3 B 类）。** 第 40 圈的 `evidence/cycle-40/lane-a/rev_compare.py` 在 `a153770` 上：自 `e225a67` 起改动或新增的 150 个文件，与基线逐字节相同 136、不同 6、新增 8；与派发提交 `7b59fcc` 上的同一输出相比，只多出 `src/v21_batch_create_and_facade_test.mbt` 一个不同的文件，它的 11 个差异块都在 C2-59 的基线行范围 327–459 之内；「不在所列第二类范围内的差异块」仍是那 14 块（上文 M-04 第 (3) 步一节已逐块对应到两个夹具）。筛选表：60 个单元里与基线逐字节相同 58、不同 2（C2-11 与本步的 C2-59）、未知 0（`rev-compare-a153770.txt`、`rev-compare-7b59fcc.txt`）。
- **测试数。** 本步没有增删测试块。`ci.sh` 在 `a153770` 上退出码 0，82 / 857 / 824，与派发提交之前最后一次改 `src/` 的 `4f36b1c` 上的 82 / 857 / 824 相同（`evidence/cycle-46/lane-b/ci-a153770.txt`）。

### M-05 第 (6) 步第二批：十七个单元（第 46 圈 B 路）

被删除的符号同第 (5) 步一节。本批单元在第 (1b) 步已改经测试支撑入口；本批没有处置为迁移或删除的组，所以没有改测试文件。

- **取批。** 输入是账本 N-70 (3) 所列、不在 `evidence/cycle-46/lane-b-excluded-test-files.md` 所列文件里的 17 个单元，按所列顺序取整单元，到再取一个就超过 20 个判断为止。17 个全部取完，合计 17 个判断（见下文「判断数」），没有剩余：C2-07、C2-15、C2-16、C2-18、C2-20、C2-21、C2-23、C2-27、C2-29、C2-30、C2-31、C2-32、C2-33、C2-34、C2-35、C2-36、C2-66。
- **组的数法。** 同首批一节。组多、处置相同、理由除位置外相同的，按设计第 6 节「契约 3 C 类的判断数」的孪生规则合成一行，「基线行」一栏列出每个刺激簇的被删调用行。
- **读的版本。** 原文读基线 `e225a67`，表中行号都是基线行号；产品代码读派发提交 `f8e47e5`。本批单元在本步都未改。
- **共用的依据。** 下表「理由」一栏以字母引用：
  - **(a) 测试支撑入口与被删入口一致。** `TestWriter` 的七个写方法是被删方法体原样搬入（D-07；第 40 圈 `evidence/cycle-40/lane-a/body_cmp.py`）。每次调用自开一个事务（`src/runtime/test_writer.mbt` 36 行 `with_hooked_transaction`），写前过守卫，事务内传播计算，错误经 `lift_runtime_error`、`sanitize_runtime_error` 交给调用方（72–73 行）。
  - **(b) 守卫。** `TestWriter` 写前调用 `check_write`、`check_delete`、`check_relation_write`、`check_relation_delete`（`test_writer.mbt` 32、101、199、270、323、390、456 行）。交互之内的 `ActionWriteContext` 用的是同一组函数：`delete_fact` 627 行，`create_relation` 664 行，`update_relation` 693 行，`delete_relation` 713 行（`src/runtime/controller.mbt`）；`create_fact`、`update_fact` 经 `check_action_create`、`check_action_update`：可见性为 `Public` 时转到 `check_write`；为 `Protected` 或 `Internal` 时只多放行 `ExternalProcessSpec` 的共有列，其余派生列与派生实体照样拒绝（`src/runtime/protocol.mbt` 2128–2136、2163–2196、2204–2244 行）。断言保护的是测试支撑入口必须与被删入口一致的守卫（P-5 (b)）：测试不能经它往派生列、派生实体或派生关系里播种。首批 C2-47 是同一口径。
  - **(c) 计算错误交给写入的调用方。** 计算在写入的传播里报的错，经写入口原样交给调用方，这是测试支撑入口必须保持的语义（(a)）。被测对象是计算的拒绝条件（状态机的 CAS 与歧义、Transform 与 KeyedProjection 的快速失败）。首批 C2-22 是同一口径。
  - **(d) 声明的约束与自然键收敛。** 建行时，`TestWriter::create_fact` 与 `ActionWriteContext::create_fact` 在守卫之后都调用 `insert_entity_row_in_tx`（`test_writer.mbt` 40 行，`controller.mbt` 519 行）；改行时，两者都调用 `ERStorage::update_in_tx`（`test_writer.mbt` 214 行，`controller.mbt` 601 行）。`UniqueConstraint`、`CheckConstraint`、非空约束、外键与 `Entity.identity` 的检查与收敛都在这两个调用之内，入口不参与。被测对象是声明，或迁移装上、改写、重建后的约束；写入只是探针。
  - **(e) 数据进入。** 被删调用是播种，或是驱动计算、迁移、异步交付的输入；断言观察的是计算结果、迁移结果或交付结果，被测对象不是写入口本身。
- **自查**（`evidence/cycle-46/lane-b2/guard-self-check.sh` / `.txt`，在暂存副本里改产品代码，不动仓库）。在 `f8e47e5` 的副本里删去 `TestWriter` 的七行守卫调用（脚本核对恰删 7 行，否则不运行该变体），运行本批六个含 (b) 组单元的 SQLite 测试块：
  - C2-15 失败于 `assert_guard_blocks` 的 `fail`（基线 1201 行），C2-27 失败于基线 405 行，C2-29 失败于基线 1052 行，C2-30 失败于基线 1407 行，C2-66 失败于基线 2303 行，都是各单元第一条守卫断言。
  - C2-31 失败于 `RuntimeError.Storage`：守卫不再拦截时，写负值的更新撞上 `CheckConstraint`，由该组 `catch` 的 `err => raise err`（基线 2732 行）抛出。所以它说明这组断言依赖守卫，但失败点不在 2734 行的断言。
  - 不改的副本六个块都通过。

| 单元 | 组 | 基线行 | 原断言表达的行为 | 处置 | 理由 |
|---|---|---|---|---|---|
| C2-07 | G1–G9 建触发行产生异步任务（场景 1、2、3a、3b、4、5） | 273；350；432、446（每轮两簇，中间隔 `complete_task_as_worker`）；534、550（同上）；657、697（同上）；750。断言 281–345、359–424、499–525、567–642、705、727–740、798–840 | 多连接并发的 `handle_async_return` 交付：同任务竞争只应用一次、同分区双序竞争、TOCTOU 防旧值覆盖、五路逆序无死锁 | 留在测试支撑入口 | (e)：写入只用来产生异步任务，被测对象是交付的并发语义。697 行在 T2 分支的 `try` 内，`catch`（716–718）只把错误记下，722–725 行据此 `fail`，等同只转抛的夹具；这一场景还要求写入在 T1 持锁期间完成（T1 的回调在 165–169 行等 T2 开始交付），这一时序由写入自己的事务决定，`TestWriter` 与被删入口相同（(a)） |
| C2-15 | G1 各种宿主上的建行与改行 | 987、1007、1034、1048、1072、1089、1096、1125、1144、1145、1151、1176、1276；重启后 1698、1719、1752 | `ScopedSequence` 在普通实体、关系、Transform 派生、合并实体与关系的各层宿主上按范围分配序号；`match_exp` 不命中时不消耗计数；Case X1 之后的更新保留序号；`tx_id` 重启后序号接续 | 留在测试支撑入口 | (e)：被测对象是序号计算在各宿主拓扑上的行为。经交互派发分配序号的覆盖在同一单元的 Case X1（1254–1365） |
| C2-15 | G2 守卫拦截派生序号列 | 1206、1218、1230、1241（`assert_guard_blocks` 1189–1250） | 嵌套与顶层纯合并实体、合并关系上的序号列不能由写入给值 | 留在测试支撑入口 | (b)；自查失败于 1201 行 |
| C2-16 | G1 源记录写入驱动 Transform | 613、626、698、717、753、768、828；第二个控制器 1019、1024、1035、1047、1055、1072 | DataTrack Transform：派生行就地更新、增量与全量重算的计数、内联外键切换、过滤实体离开与重入、删除源后清理；关系宿主上的 Transform | 留在测试支撑入口 | (e)：被测对象是 Transform 的增量与清理 |
| C2-16 | G2 输出变体错误 | 903（`try` 902–910，断言 911） | 回调返回关系形态的输出时，写入报 `ComputationFailed` | 留在测试支撑入口 | (c) |
| C2-18 | G1 建行物化初始状态 | 209（断言 211–220） | 建行返回的记录已带初始状态 `pending` 与版本 0 | 留在测试支撑入口 | 被测对象是记录状态机声明的初始状态与初始版本，由建行助手 `insert_entity_row_in_tx` 物化（`src/runtime/row_insert.mbt` 1–16 行的说明，197 行 `materialize_rsm_initial_fields`）；交互内的 `ActionWriteContext::create_fact` 经同一助手（(d) 所引两行），写入口只是把记录交回，不参与物化，(a) |
| C2-18 | G2 事件行驱动 Mealy 状态机 | 221、240、242、249、268、273、281、299、317、365、370、378、399、426 | 多源 `from_states` 取消、`host_match` 分支、自环计数、不满足时跳过、版本列递增 | 留在测试支撑入口 | (e)：被测对象是记录状态机的转移 |
| C2-18 | G3 CAS 与歧义错误 | 338（断言 353–362）、407（419–423）、445（458–462） | 不在源状态时报 `StateCasMismatch` 且列出全部源状态；重叠 `host_match` 去往不同状态时报 `ComputationFailed`；满足条件但状态已变时报 `StateCasMismatch` | 留在测试支撑入口 | (c) |
| C2-20 | G1 事件行驱动共享事件的真值表 | 1447、1455、1480、1485、1506、1535、1540、1570 | 情形 1、3、5：唯一匹配时转移，全部不满足时跳过 | 留在测试支撑入口 | (e) |
| C2-20 | G2 歧义与 CAS 错误 | 1516（断言 1528–1532）、1551（1563–1567） | 情形 2 报 `ComputationFailed`（`ambiguous`），情形 4 报 `StateCasMismatch` | 留在测试支撑入口 | (c) |
| C2-21 | G1 未注册回调 | 374（断言 389–393） | 回调未注册时报 `ComputationFailed`（「unregistered KeyedProjection callback」） | 留在测试支撑入口 | 374 行的写入执行不到：同一 `try` 里先执行的 373 行 `ctrl_missing_cb.setup()` 已报这个错，`catch`（386–388）接住它。断言观察的是 `setup()` 的快速失败，不涉及被删写面；写入行只是不会执行的残留，原样保留。判别见 `evidence/cycle-46/lane-b2/c2-21-reach-check.sh` / `.txt`：在这次写入之前插入 `abort`，测试块照样通过 |
| C2-21 | G2 快速失败 | 424（断言 439–445）、466（481–485） | 自然键为空、实体目标收到关系输出，各报 `ComputationFailed` | 留在测试支撑入口 | (c)：两处的 `setup()` 都在 `try` 之外（422、464 行），`try` 体里只有这一次写入。同一判别里，在任一处写入之前插入 `abort`，测试块都失败于插入点 |
| C2-21 | G3 并发删除竞争的重试 | 541（断言 553–554） | 驱动对投影表的前 2 次 `INSERT ... ON CONFLICT` 返回空行，写入仍成功：注入计数为 2，投影行 1 行 | 留在测试支撑入口 | (e)：故障注入在驱动里（`KpRaceInjectTx::query`），被测对象是 `KeyedProjection` 经 `upsert_by_key_in_tx` 的有界重试。两次注入都发生在 541 行写入的传播里，不在 540 行的 `setup()` 里：同一判别中，`setup()` 之后检查注入计数为 0 的变体通过，写入之后检查计数不为 0 的变体失败于插入点。其后 556–601 行的耗尽重试一段由存储层 `create_in_tx` 与 `compute_incremental` 直接驱动，不含被删调用，不属于本组 |
| C2-23 | G1 各合法孪生格的播种与驱动 | 3989、3997；4077、4086、4101；4241；4418、4425、4432、4444；4578；4792、4800；4989、4997。格的结果由 `evaluate_legal_twin_cell`（5084 起）判定，断言在测试块 5213 的 5226 行 | 与禁忌格对应的合法声明端到端可用：同名同类型合并、状态机按 `trigger_keys` 更新、记录状态机与外部过程、过滤级联、多层无环计算、开放 schema、KeyedProjection 与 Lookup | 留在测试支撑入口 | (e)：被测对象是这些声明组合的合法性与运行结果；4578 的子行由交互内的写入建立 |
| C2-23 | G2 自然键收敛与独立唯一约束 | 4326、4336（4345–4347 比较）、4352（`catch` 4361–4371） | 同自然键第二次建行返回第一条记录的 `id` 与载荷；违反另一条 `UniqueConstraint` 报 `UniqueConstraintViolation` | 留在测试支撑入口 | (d)：被测对象是 `Entity.identity` 与 `UniqueConstraint` 的声明。「收敛的建行返回已有记录」经交互派发观察不到：收敛的派发不产生变更，`DispatchResult` 里没有记录（第 (5) 步 C2-01 A1，`readme-probes.txt` 第 1 项）；第 (5) 步 C2-01 A1 已把本组引为这一点的已有覆盖 |
| C2-23 | G3 `CheckConstraint` 拒绝 | 4823（`catch` 4830–4838） | 负的 `Decimal` 余额报 `CheckConstraintViolation` | 留在测试支撑入口 | (d) |
| C2-27 | G1 守卫拦截抽象合并实体 | 395（断言 405） | 直接建抽象实体 `Contact` 报 `DerivedFieldWriteForbidden` | 留在测试支撑入口 | (b)；自查失败于 405 行 |
| C2-27 | G2 具体输入的建、改、删 | 408、450、461（断言 413–424、455–458、465–476） | 合并实体上的三个 `Count` 随具体输入收敛 | 留在测试支撑入口 | (e)：经交互派发的覆盖在同一单元 427–447 |
| C2-29 | G1 守卫拦截派生列与抽象合并关系 | 1037（断言 1052）；1055、1059、1066（断言 1079） | `common_properties` 派生列不能写；抽象合并关系不能建。`try` 里前两次建行各自提交，之后按名字读回 | 留在测试支撑入口 | (b)，以及 (a) 的「每次调用自开一个事务」；自查失败于 1052 行 |
| C2-29 | G2 具体关系的建、改、删 | 1095、1116、1139、1155 | `effectiveScore` 派生、两个全局 `Count`、宿主上的 `socialCount` 随具体关系收敛 | 留在测试支撑入口 | (e) |
| C2-30 | G1 守卫拦截关系派生列 | 1393（断言 1407）、1433（断言 1446） | `doubledWeight` 在建关系与改关系时都不能写 | 留在测试支撑入口 | (b)；自查失败于 1407 行 |
| C2-30 | G2 驱动派生与计数 | 1383、1387、1409、1421、1448；1571、1576、1586、1611、1640、1654、1669、1674、1690；1780、1788、1801 | 关系派生列随写入更新；合并实体具体输入上的内联外键 `Count` 随建行、改绑、激活、解绑变化（1571–1666）；过滤实体宿主上的内联外键 `Count`（1669–1701）；Part C 中直写的建、改、删之后计数收敛（1780–1812） | 留在测试支撑入口 | (e)：经交互派发的覆盖在同一单元 1763–1779，那里还断言派发结果里没有合成事件 |
| C2-31 | G1 清理、迁移与删除驱动派生 | 2215、2374、2447、2465、2487 | 键控投影的多重度、工作区用量求和与 `LatestBy` 随节点更新、跨工作区迁移、删除后回退 | 留在测试支撑入口 | (e)：同一单元的其余写入都经交互派发 |
| C2-31 | G2 守卫拦截派生列 | 2722（`catch` 2727–2733，断言 2734–2737） | 直接改派生列 `reserved` 报 `DerivedFieldWriteForbidden` | 留在测试支撑入口 | (b)；自查见上文。其后 2739–2767 经交互派发写同一列的负值，断言的是 `CheckConstraint` 的第二个合取项，不是守卫，不算本组的应用一侧覆盖 |
| C2-31 | G3 建行物化初始状态 | 2770（断言 2785–2787） | 建行后的记录带初始状态 `pending`、版本 0 与 `fence` 1 | 留在测试支撑入口 | 同 C2-18 G1：被测对象是记录状态机声明的初始物化，由建行助手完成，(a)；此后的转移都经交互派发 |
| C2-32 | G1 迁移前后的播种 | 412、422、537、545、643、662；907、914、921 | 迁移计划、兼容判定、非空旧表阻断迁移（643 建的行使 649 的迁移报 `PhysicalLayoutChange`，662 删去它）；907–921 播种的三行在同一次迁移里先放宽唯一约束再重算，重算值违反旧约束也能完成（断言 940、947），再收紧时报 `UniqueViolation` 并原子回滚（断言 998–1008） | 留在测试支撑入口 | (e)：被测对象是迁移引擎 |
| C2-32 | G2 迁移装上、改写或去掉的约束 | 496（`catch` 504–516，断言 517）；695、703（`catch` 713–725，断言 726）；729；744（`catch` 754–763，断言 764）；782（`catch` 792 起，断言 805）；824 | 新增的非空约束；改为只对活跃行生效的唯一约束；去掉的唯一约束不再拦；新唯一约束；PostgreSQL 上加上又去掉的非空约束 | 留在测试支撑入口 | (d) |
| C2-32 | G3 迁移装上或改写的自然键 | 520、528（断言 536）；767（断言 776） | 新表的自然键收敛；改写后的组合自然键收敛到原记录 | 留在测试支撑入口 | (d)：被测对象是迁移后的 `Entity.identity`；收敛的建行返回已有记录这一点经派发观察不到，同 C2-23 G2 |
| C2-33 | G1 随机与确定的播种 | 659、669、677、681、694、709、721；738、745、749、754、761、765、784、785、786、788 | 破坏性迁移前的数据面；随机步里的错误由 `catch { _ => () }` 忽略 | 留在测试支撑入口 | (e)：被测对象是破坏性迁移与它的预言 |
| C2-33 | G2 坏真值注入 | 1251 | 模拟 `HardDeletionStateOnly` 误删一行时预言报错 | 留在测试支撑入口 | (e)：写入是对预言判别力的注入 |
| C2-33 | G3 迁移后的增量冒烟 | 1568、1658、1683、1701 | 迁移后新写入使计数、谓词、镜像与硬删除按新声明生效 | 留在测试支撑入口 | (e) |
| C2-34 | G1 随机播种 | 586、604、626、644、673、694 | 生成式迁移前的数据面；随机步里预期的外键与唯一冲突由 `catch` 忽略 | 留在测试支撑入口 | (e) |
| C2-34 | G2 坏真值注入 | 897、911 | 数据保真破坏、缺失默认值回填时预言报错 | 留在测试支撑入口 | (e) |
| C2-34 | G3 迁移后的增量冒烟 | 1121、1135、1187、1203、1210、1219、1243、1267、1271 | 迁移后建、改、删与关系连断使计算按新声明增量生效 | 留在测试支撑入口 | (e) |
| C2-34 | G4 约束行为探针 | 1346（`probe_accepts` 1343–1351，比较在 1352 起的 `expect_probe`） | 迁移后的约束接受或拒绝与 v2 声明独立推出的期望一致 | 留在测试支撑入口 | (d) |
| C2-35 | G1 迁移前播种 | 858、870、882、894、902、906 | 播种的边界值使三个负对照迁移失败并回滚（收紧非空 974、精度超限 1007、收紧 `CheckConstraint` 1036），原整数不变（1045–1046）；正向迁移后 SQLite 里按比例精确存为整数（1063–1090 起） | 留在测试支撑入口 | (e) |
| C2-35 | G2 重建后的约束 | 1140（`catch` 1147–1158，断言 1159）、1164（`catch` 1175–1187，断言 1188）、1208 | 影子重建后外键与新 `CheckConstraint` 仍生效；去掉 `CheckConstraint` 之后可写 | 留在测试支撑入口 | (d) |
| C2-36 | G1 各阶段播种 | 1782；1881、1889；1992、2000、2008、2012；2088、2096、2100；2198、2205、2212 | 列提升与唯一约束、受管索引的阶段一、二边界：去掉唯一约束时中断恢复（Case 1）；改唯一约束因重复值失败时回滚并保留旧索引（Case 2）；受管唯一索引改写失败与连接表列提升的中断恢复（Case 3）；`WHERE` 引用被缩放列的部分唯一约束在中断恢复后的收敛（Case 4） | 留在测试支撑入口 | (e)：被测对象是迁移引擎 |
| C2-36 | G2 缩放的部分唯一约束 | 2275、2284（`catch` 2291–2303，断言 2304） | 迁移后，金额超过阈值的重复编码被拒，未超过的可写 | 留在测试支撑入口 | (d) |
| C2-66 | G1 播种 | 2262、2267、2275 | 用户、文章、标签三行，供其后的篡改尝试引用 | 留在测试支撑入口 | (e) |
| C2-66 | G2 九次直接篡改被拦截 | 2291、2308、2322、2354、2367、2378、2394、2425、2435（断言 2303、2318、2332、2363、2373、2390、2404、2431、2441；整体不变的断言 2444–2449） | 直接写派生属性、派生实体、派生关系与派生内联外键都报 `DerivedFieldWriteForbidden`，库与事件表不变 | 留在测试支撑入口 | (b)；经交互派发的对应覆盖在同一单元的两次 `dispatch`（2337、2408：派生属性与派生内联外键）；派生实体与派生关系上，交互之内用的是同一组 `check_delete`、`check_relation_write`、`check_relation_delete`（(b)）。自查失败于 2303 行 |

- **处置合计。** 17 个单元，表中 41 行（每行是处置与理由相同的若干组；其中 C2-21 G1 一行记的是执行不到的调用处）：全部留在测试支撑入口；迁到交互派发 0，随写面删除 0。没有改动测试文件，断言行没有改动，也没有删除。
- **判断数。** 按设计第 6 节「契约 3 C 类的判断数」第二条：17 个单元的处置都是留在测试支撑入口，行范围经反向替换后与基线逐字节相同（下一条），各整体计 1。合计 17 个判断，每单元 1.0。
- **反向还原（契约 3 B 类）。** `evidence/cycle-40/lane-a/rev_compare.py` 在 `f8e47e5` 上：自 `e225a67` 起改动或新增 150 个文件；不在所列第二类范围内的差异块仍是那 14 块。筛选表：60 个单元里与基线逐字节相同 58、不同 2（C2-11、C2-59），未知 0；本批 17 个单元两栏都是 yes（`evidence/cycle-46/lane-b2/rev-compare-f8e47e5.txt`）。本步不改测试文件，所以步提交上的结果与之相同。
- **测试数。** 本步没有增删测试块。`ci.sh` 在派发提交 `f8e47e5` 的树上退出码 0，82 / 857 / 824，与首批之后相同（`evidence/cycle-46/lane-b2/ci-f8e47e5.txt`）；本步只改 `docs/`。

### M-05 第 (6) 步第三批第一部分：十二个单元（第 51 圈 B 路）

被删除的符号同第 (5) 步一节。本批单元在第 (1b) 步已改经测试支撑入口；本批没有处置为迁移或删除的组，所以没有改测试文件。

- **取批。** 按账本 N-82 (3) 所列次序（C2-09、C2-13、C2-14、C2-37–C2-43、C2-48、C2-49、C2-64）取整单元，到再取一个就超过 12 个判断为止。取到 C2-49 为 12 个判断（见下文「判断数」），C2-64 留给第二部分。
- **组的数法。** 同首批、第二批两节。
- **读的版本。** 原文读基线 `e225a67`，表中行号都是基线行号；产品代码读派发提交 `648c0d3`。本批单元在本步都未改。
- **共用的依据。** 「理由」一栏的 (a)–(e) 沿用第二批一节的定义。在 `648c0d3` 上重新核对的结果：
  - (a) 仍成立：`test_writer.mbt` 自 `f8e47e5` 起未改；`evidence/cycle-40/lane-a/acceptor/body_cmp.py . aefaae5 648c0d3` 的结果（`evidence/cycle-51/lane-b/body-cmp-648c0d3.txt`）是六个方法体归一后相同，`delete_relation` 只差末尾一个空行。第二批一节写的脚本路径少了 `acceptor/` 一级。
  - (b)、(d) 所引 `test_writer.mbt`、`controller.mbt` 的行号不变；`protocol.mbt` 的行号移到 `visibility_allows_co_owned_write` 2223–2231、`check_action_create` 2258–2292、`check_action_update` 2299–2341，内容与第二批所述一致。
  - 本批新增一条：**(f) 建行时钟。** `TestWriter` 的每次写入在开始时读一次时钟（`create_fact` 34 行、`create_facts_batch` 120 行、`create_relation` 325 行），把这一个读数交给共用的建行助手（40、127、330 行），也交给本次传播（48、136、340 行起），所以计算在同一次写入里建的行用同一个读数。`NowMs` 默认值、它与状态机初始规则的先后、合并输入上的共有默认值，都在 `src/runtime/row_insert.mbt` 的助手里解析；交互之内的 `ActionWriteContext` 用派发的读数 `current_ms` 调用同一组助手（`controller.mbt` 519、665 行）。
- **判别**（`evidence/cycle-51/lane-b/variants.py`，输出 `variants-648c0d3.txt`；只在 `648c0d3` 的暂存副本里改代码）。脚本在每个被删调用处与 `TestWriter` 的每个写方法里加打印，记下该处是否执行到、返回还是报了哪个错；并让每条 `assert_*` 各自报告成立与否，所以一次运行给出单元里每条断言的结果。替换处数与预期不符时，该变体不运行。对照在 SQLite 与 PostgreSQL 上各跑一遍（C2-48、C2-49 只有 SQLite，C2-09 一个测试块跑两种库），变体只跑 SQLite 块（C2-09 同前）。对照里，12 个单元的 90 处被删调用全部执行到，全部断言成立；断言报错的调用，错误都出自该次写入本身，不出自同一单元的 `setup()`。各理由的判别如下，行号是断言行：
  - **(b)** 删去 `TestWriter` 的七行守卫（`tw-no-guard`）：C2-09 的 1159、1180，C2-13 的 778，C2-48 的七条与 C2-49 的六条直接写入断言都不成立。漏进来的行还带来后果：C2-09 的 1263、1267、1275、1683 不成立，测试随后中止，1704 起的八条执行不到；C2-48 的 1149 不成立，1156 撞唯一约束，1162 执行不到；C2-49 的 2033、2067 不成立。没有 (b) 组的单元全部成立。让守卫多拦普通字段（`tw-guard-too-strict`，拒绝 `author` 与 `weight`）：C2-48 的 1156、C2-49 的 1887 被拒，1162、1895 执行不到。只放开交互一侧的守卫（`awc-no-guard`）：上述直接写入断言都成立，不成立的是同单元里经交互派发的断言（C2-48 的 1147、1149、1150，C2-49 的 2032–2034、2066–2068）。
  - **(c)** 把 `TestWriter` 交出的 `create_fact`、`create_facts_batch` 错误换成别的错误（`tw-mask-error`）：C2-13 的 735、751，C2-14 的 1625、1682，C2-41 的 1580、1590 不成立，(b) 组的断言仍成立（守卫在被换的 `catch` 之前报错）。
  - **(a) 的「每次调用自开一个事务」** 让传播失败的 `create_fact` 先提交、再报错（`tw-commit-then-raise`）：C2-13 的 752、C2-14 的 1626 不成立；C2-41 全部成立，因为它的错误出自建行，不出自传播。
  - **(d)** 放宽 C2-41 声明的 `CheckConstraint`（`decl-check-loose`）：1580、1581、1590、1591、1596 不成立。
  - **(e)** 去掉 `TestWriter` 的传播（`tw-no-propagate`）：C2-13 有 27 条、C2-14 有 11 条、C2-38 两条、C2-39 一条断言不成立；其余单元全部成立，它们的被删写入不靠传播影响断言。改计算本身：序号的起始值加一（`seq-first-value-plus-1`）使 C2-13 有 20 条不成立，C2-14 全部成立；事件依赖不再匹配（`custom-event-never-matches`）使 C2-14 有 11 条不成立，C2-13 只有 551 不成立。逐处略去写入的结果（`drop-*`）写在表里。
  - **(f)** `TestWriter` 的时钟读数加一（`tw-clock-plus-1`）：C2-37、C2-38、C2-39、C2-41、C2-42、C2-43 都有断言不成立，C2-40 与同文件经交互写入的 `nmd_handler_run`（294–306）成立。交互写入的读数加一（`awc-clock-plus-1`）：只有 `nmd_handler_run` 不成立。计算建行的读数加一（`computation-clock-plus-1`）：C2-38、C2-39、C2-40 不成立，其余成立。逐个去掉建行助手里的时钟解析（`no-clock-*`、`rules-before-clock`）：不成立的单元见表。

| 单元 | 组 | 基线行 | 原断言表达的行为 | 处置 | 理由 |
|---|---|---|---|---|---|
| C2-09 | G1 播种账户 | 1131（经 `total_held` 的断言 1253、1507、1676、1720） | 账户 `acc_1` 的 `total_held` 随作业的创建、结算与超时退款收敛 | 留在测试支撑入口 | (e)：写入只放入账户一行，作业的创建、结算与退款都经派发、`settle_external_process` 与触发器。略去这一处，测试在第一次读回账户时中止，1253 起的断言都执行不到 |
| C2-09 | G2 守卫拦截派生列与共有列 | 1142（断言 1159）、1163（断言 1180） | 直接写 `attempt_fence`、直接写共有的 `status` 都报 `DerivedFieldWriteForbidden` | 留在测试支撑入口 | (b)：直接写入走 `check_write`，共有列 `status` 也不放行 |
| C2-13 | G1 序号的旧数据 | 292、300、308、316（断言 395、416、458、484） | `initialize_from` 取同范围内满足条件的最大值：20 与 34 取 34，作废的 999 不计；`small` 的旧值 4 低于起点，仍从初始值 10 开始 | 留在测试支撑入口 | (e)。单独略去 300 时 395、458、484 不成立。292、308、316 是「不应改变结果」的输入，单独略去时断言都成立；把取最大改为取最小、不看条件、不与初始值比较，则分别使 395 等三条、395 等三条、416 不成立 |
| C2-13 | G2 各宿主上的建行、改行与建链 | 325、333、341、350、358、366；376、397、418；439、466、491、515；554；571、575、579、580、581；650；885；1057；1167、1171、1175、1180、1187；1215、1219 | 条件不满足时 `seq_no` 为空且不耗号；同范围递增、换范围从初始值开始；下游求和与派生的收据编号；改 `rush` 不改已有序号；关系宿主；回滚后不漏号；手工值之后的计数；自播种；经关系取范围；合并实体共用计数 | 留在测试支撑入口 | (e)：被测对象是 `ScopedSequence` 的分配。554 的断言是「不变」，略去写入仍成立；让序号在改 `rush` 时重新分配，559 不成立。略去 1175 的建链，1180 报范围缺失。回滚（615 行起）与手工值（784、815、851 行起）几段用的是保留的存储入口与 `Scheduler`，不是被删写入 |
| C2-13 | G3 范围缺失与类型不符 | 728（断言 735）、738（断言 751），整体断言 752 | 序号的范围值为空、不是字符串时，写入报 `ComputationFailed`，且不留下行 | 留在测试支撑入口 | (c)；752 另依据 (a) 的「每次调用自开一个事务」。`bad_ctrl.setup()` 在 `try` 之外，错误出自 728、738 的写入 |
| C2-13 | G4 守卫拦截序号列 | 759（断言 778） | 直接写 `seq_no` 报 `DerivedFieldWriteForbidden` | 留在测试支撑入口 | (b)。去掉守卫后写入仍失败，但错误换成序号计算的 `ComputationFailed`，断言认的是守卫的错误 |
| C2-13 | G5 没有断言的写入 | 679（`try` 678–692） | 无。`order` 为空时 `match_exp` 为假，写入成功，`saw_missing_scope` 保持假，在 753 行被 `ignore` | 留在测试支撑入口 | 对照里这一处返回成功，不报错；略去它，全部断言仍成立。它只多建一行，不承载被断言的行为，保留是为了不改原文 |
| C2-14 | G1 事件依赖去重 | 1544（断言 1552、1553、1557、1561）、1575（断言 1580、1590） | 同一事件命中两条 `event_deps` 只触发一次：审计 1 行、计数 1；`event_hits` 由 0 到 1；全局计数 12、14 | 留在测试支撑入口 | (e)：被测对象是 Custom 的事件匹配与去重 |
| C2-14 | G2 供派发引用的标签 | 1596（断言 1609） | 经 `LinkOrderTag` 派发建链后有一条关系 | 留在测试支撑入口 | (e)：写入只提供派发载荷里的 `tag_id`；链由订阅派发事件的 Custom 回调在派发的传播里建出（1494 行），所以事件依赖不再匹配时 1609 不成立 |
| C2-14 | G3 计算中止使写入回滚 | 1614（断言 1625，整体断言 1626–1628） | 审计回调报错时写入报 `ComputationFailed`，订单、审计与全局计数不变 | 留在测试支撑入口 | (c)；1626 依据 (a) 的事务边界。先提交再报错的变体里 1627、1628 仍成立：报错时审计行与全局计数都还没有写 |
| C2-14 | G4 缺少 `apply_event` 回调 | 1672（断言 1682） | 宿主没有行时，第一个事件就使写入报 `ComputationFailed`，消息指出 `apply_event` | 留在测试支撑入口 | (c)。`miss_ctrl.setup()` 在 `try` 之外，错误出自 1672 的写入 |
| C2-37 | G1 写入口的时钟读数 | 322、323、324、328、337、340（断言 347、351） | 每次写入在开始时读时钟（6000、6100、6200），一批共用一个读数；显式值与显式空值保留 | 留在测试支撑入口 | (f)：被测对象就是写入口的读数与三种建行形式，`TestWriter` 必须与被删入口一致（(a)），C2-38、C2-39、C2-41–C2-43 都依赖它。交互一侧的同一行为在同文件 `nmd_handler_run`。去掉单行、批量、建链三处的时钟解析，不成立的依次是 347、347、351 |
| C2-38 | G1 键控投影建的行 | 713（三次，断言 724）、730（断言 735） | 投影行的时钟列用源写入的读数 12000，显式值与空值保留；改名后时钟列不变 | 留在测试支撑入口 | (e)，读数依据 (f)：行由 `KeyedProjection` 经 `upsert_entity_row_by_key_in_tx` 建出，去掉该处的时钟解析后两条都不成立。730 走的是投影对已有行的更新，不走 upsert；让这一更新改写时钟列，735 不成立 |
| C2-39 | G1 自动建的宿主 | 1224、1227、1228（断言 1229） | 分组宿主的时钟列用第一个成员写入的读数：x 为 13000，y 为 13500；第二个 x 成员不改宿主 | 留在测试支撑入口 | (e)，读数依据 (f)：宿主由 `Count` 经 `ensure_entity_row_by_key_in_tx` 建出，去掉该处的时钟解析后 1229 不成立。1227 是「不应改变结果」的输入，单独略去时断言仍成立；让已有宿主被重写，断言不成立 |
| C2-40 | G1 供派发引用的端点 | 1327、1332（断言 1347） | 关系 Transform 建的链用派发的读数 14000，显式值与空值保留 | 留在测试支撑入口 | (e)：写入只提供派发载荷里的 `doc_id`、`tag_id`。时钟值出自派发里的计算建行，与 `TestWriter` 的读数无关 |
| C2-41 | G1 初始规则看到时钟值 | 1534、1535（断言 1548）、1551（断言 1569） | 状态机的 `initial_state_rules` 按本行的时钟值判定初始状态，单行与批量相同 | 留在测试支撑入口 | (f)：被测对象是建行助手里「先时钟、后初始规则」的次序；次序对调后 1548、1569 不成立 |
| C2-41 | G2 约束按时钟值判定 | 1575（断言 1580、1581）、1583（断言 1590、1591）、1592（断言 1596） | 时钟值违反 `CheckConstraint` 时，单行与批量都被拒且不留下行；显式的 500 可写 | 留在测试支撑入口 | (d)，被判定的值依据 (f)：放宽约束后五条都不成立；去掉单行的时钟解析，1575 被接受，去掉批量的，1583 被接受。1592 是正向对照 |
| C2-42 | G1 合并实体的具体输入 | 1643、1645、1646（断言 1647、1648、1650） | 具体输入得到 `common_properties` 声明的时钟默认值（17000、17100）与字面默认值 7，显式的 42 保留 | 留在测试支撑入口 | (f)：被测对象是合并输入上的默认值解析；去掉这一分支后 1647、1648 不成立，1650 的字面默认值由存储层给出，仍成立 |
| C2-43 | G1 节点 | 1698（四次） | 供建链引用的端点 | 留在测试支撑入口 | (e) |
| C2-43 | G2 合并关系的具体输入 | 1703、1710、1716（断言 1722、1723） | 具体关系得到 `common_properties` 声明的时钟默认值（21000、21100），显式的 42 保留 | 留在测试支撑入口 | (f)：去掉合并关系输入这一分支后两条都不成立，而 C2-42 仍成立 |
| C2-48 | G1 播种 | 1004、1008 | 文章与标签供其后引用 | 留在测试支撑入口 | (e) |
| C2-48 | G3 守卫放行普通关系属性 | 1156（断言 1162） | 只带非派生列 `weight` 的建链成功，读回一条关系 | 留在测试支撑入口 | (b) 的另一侧，以及 (a)：断言看的是这次写入自己建出的链，与 G2 相对，说明守卫只拦派生列。略去它，或让守卫连 `weight` 也拦，1162 都不成立或执行不到 |
| C2-48 | G2 七次直接篡改被拦截 | 1018、1037、1054、1069、1082、1100、1112（断言 1032、1049、1065、1077、1095、1108、1120） | 直接建、改派生列，建、删派生实体，带派生列建链，建、删派生关系，都报 `DerivedFieldWriteForbidden` | 留在测试支撑入口 | (b)；交互一侧在同一单元 1123–1153，用 `write_ctx` 改派生列，断言整个派发回滚。1149 的「只有一篇文章」也要求 1018 的写入没有留下行 |
| C2-49 | G1 播种 | 1875、1880 | 用户与档案供其后引用 | 留在测试支撑入口 | (e) |
| C2-49 | G3 守卫放行普通内联外键 | 1887（断言 1895） | 写普通外键 `author` 成功，返回的记录带该值 | 留在测试支撑入口 | (b) 的另一侧，以及 (a)：断言看的是这次写入自己的返回值，与 G2 相对，说明守卫只拦派生的内联外键。让守卫连 `author` 也拦，1895 执行不到 |
| C2-49 | G2 六次直接写派生内联外键被拦截 | 1900、1918、1935、1953、1970、1988（断言 1914、1930、1949、1965、1984、2000） | 多对一、一对多、一对一的派生内联外键在建行与改行时都不能写 | 留在测试支撑入口 | (b)；交互一侧在同一单元 2003–2071，覆盖多对一的建行与一对多的改行。2033、2067 的「只有一篇文章」也要求 1900、1935 的写入没有留下行 |

- **处置合计。** 12 个单元，表中 26 行（每行是处置与理由相同的若干组）：全部留在测试支撑入口；迁到交互派发 0，随写面删除 0。没有改动测试文件，断言行没有改动，也没有删除。
- **判断数。** 按设计第 6 节「契约 3 C 类的判断数」第二条：12 个单元的处置都是留在测试支撑入口，行范围经反向替换后与基线逐字节相同（下一条），各整体计 1。合计 12 个判断，每单元 1.0。
- **反向还原（契约 3 B 类）。** 第 (5b) 步改了测试里手工构造的事件，所以在原脚本之前加一步还原：`evidence/cycle-51/lane-b/rev_compare.py` 先用 `evidence/cycle-50/lane-a/restore/restore_payloads.py` 的 `restore` 函数还原 15 个文件（还原后与 `b3fda4d` 逐字节相同，15/15），其余与 `evidence/cycle-40/lane-a/rev_compare.py` 相同。在 `648c0d3` 上：自 `e225a67` 起改动或新增 172 个文件；不在所列第二类范围内的差异块 14 块，与第 (5b) 步之前的 `b3fda4d` 上原脚本的结果相同。筛选表：60 个单元里与基线逐字节相同 57、不同 3（C2-11、C2-54、C2-59），未知 0；本批 12 个单元两栏都是 yes（`rev-compare-648c0d3.txt`，`rev-compare-b3fda4d.txt`）。不做还原一步时范围外差异块为 51，不同的单元为 5（`rev-compare-648c0d3-no-restore.txt`）。本步不改测试文件，所以步提交上的结果与之相同。
- **测试数。** 本步没有增删测试块。`ci.sh` 在派发提交 `648c0d3` 的树上退出码 0，82 / 969 / 936，与第 (5b) 步合并时相同（`evidence/cycle-51/lane-b/ci-648c0d3.txt`）；本步只改 `docs/`。

### M-05 第 (6) 步第三批第二部分：四个单元（第 51 圈 B 路）

被删除的符号同第 (5) 步一节。本批单元在第 (1b) 步已改经测试支撑入口；本批没有处置为迁移或删除的组，所以没有改测试文件。

- **取批。** 账本 N-83 (1) 所列余下的全部 4 个单元：C2-64、C2-53、C2-55、C2-56。做完之后，「裁定在」为 M-05 的第二类单元没有剩余。
- **组的数法。** 同首批、第二批两节。
- **读的版本。** 原文读基线 `e225a67`，表中行号都是基线行号；产品代码读派发提交 `4fd225b`，它的 `src/` 与 `648c0d3` 相同。本批单元在本步都未改。
- **共用的依据。** 「理由」一栏的 (a)、(b)、(e) 沿用第二批一节的定义，它们在第三批第一部分一节已按 `648c0d3` 重新核对，`src/` 此后未变（方法体比对在 `4fd225b` 上重跑，输出相同：`evidence/cycle-51/lane-b2/body-cmp-4fd225b.txt`）。本批的补充：
  - (a) 还包括两点。`TestWriter` 把建出的记录原样交还调用方（`create_fact`，`src/runtime/test_writer.mbt` 86 行）；提交之前，把这次写入的全部事件（写入自己的与传播产生的）交给已注册的钩子（`update_fact`，236–238 行）。
  - (b) 守卫拦哪些列，由 schema 的声明决定：
    - 外部过程各结局的补丁列与定时触发器的补丁列（`src/core/schema.mbt` 377–396 行）；
    - 派生关系的内联外键，连同合并实体的各成员（`src/runtime/protocol.mbt` 2050–2076 行）。
  - 新增一条：**(g) 计算绑定的列在物理表上可空。** 由外部 `ComputationBinding` 计算的列，即使声明 `nullable=false`，建表时也不加非空约束（`src/storage/table_map.mbt` 296 行；实体 360 行，关系 643 行，合并实体的成员 1449 行）。所以只给普通列的建行能先插入，再由传播填上计算值。这由表的定义决定，与经哪个写入口无关。
- **判别**（`evidence/cycle-51/lane-b2/variants.py`，输出 `variants-4fd225b.txt`；方法同第一部分，只在 `4fd225b` 的暂存副本里改代码）。对照里，4 个单元的 27 处被删调用全部执行到，全部断言成立；报错的调用报的都是守卫的 `DerivedFieldWriteForbidden`，四个单元的 `setup()` 都在 `try` 之外。C2-64 一个测试块跑两种库，C2-53、C2-55 只有 SQLite，C2-56 的对照与 (g) 的三个变体在两种库上各跑一遍，其余变体只跑 SQLite。行号是断言行：
  - **(b)** 删去 `TestWriter` 的七行守卫（`tw-no-guard`）：C2-64 的 466、489，C2-53 的 696（五轮都是），C2-55 的 1758、1783、1803、1823、1847（两轮都是），C2-56 的 2184（三轮都是）不成立；C2-56 在 2203 的写入撞唯一约束，走到 2215 的 `fail`，其后执行不到。只删 `create_fact` 的一行（`tw-no-guard-on-create-fact`）：C2-56 走完，2184、2251 不成立。漏进来的值还使 C2-53 的 732、736 不成立。只放开交互一侧的守卫（`awc-no-guard`）：四个单元全部成立。
  - **(b) 的列从哪条声明来。** 守卫不认派生关系的内联外键（`guard-without-inline-fk`）：只有 C2-55 不成立，是 1717–1722 与上述五条；只不认合并成员（`guard-without-inline-fk-of-members`）：1721、1722、1847 不成立。派生列不含外部过程与触发器的补丁列（`derived-without-process-and-trigger-patches`）：只有 C2-64 的 466、489 不成立。
  - **(b) 的另一侧。** 让 `TestWriter` 多拦普通列或普通建链（`tw-refuses-ordinary-1` 至 `-3`）：测试在 C2-53 的 672，C2-55 的 1760、1849，C2-56 的 2152、2193、2221 中止。
  - **(a)** `create_fact` 只交还 `id`（`tw-returns-only-id`）：C2-55 的 1853，C2-56 的 2229、2230 不成立，其余成立。`update_fact` 不在提交前通知钩子（`tw-no-before-commit`）：C2-53 的 729 不成立，随后取第一个事件时中止。通知时少给写入自己的那个事件（`tw-before-commit-without-own-event`）：只有 748 不成立。
  - **(e)** 去掉 `TestWriter` 的传播（`tw-no-propagate`）：C2-53 的 662、663、667、722、723、729 不成立，随后中止；C2-56 的 2160–2162、2200 不成立；C2-55、C2-64 全部成立。不对新建的行做初始计算（`no-initialization-of-created-rows`）：C2-56 的同四条不成立，C2-53 全部成立，因为它的计算也由建行事件触发。改计算一侧：补丁按列分开写（`patch-writes-one-event-per-column`），C2-53 的 729、731、744、760、762 不成立；除以零给出空值而不报错（`division-by-zero-gives-null`），C2-64 的 533（五轮都是）、542 不成立。
  - **初始状态。** 建行助手不物化状态机的初始状态（`no-initial-state-on-insert`）：C2-53、C2-64 全部成立；再去掉传播（`no-initial-state-on-insert-and-no-propagate`）：C2-53 的 668、C2-64 的 542 不成立。即初始状态由建行助手或该次写入的传播给出，任一条在就够。
  - **(g)** 让计算绑定的列照声明加非空约束：实体（`bound-entity-column-not-null`）使 C2-56 的 2152、关系（`bound-relation-column-not-null`）使 2193、合并实体的成员（`bound-member-column-not-null`，同一写法在合并关系一侧的 2083 行也一并改，本单元没有合并关系）使 2221 报 `NotNullViolation`，两种库相同；另三个单元全部成立。

| 单元 | 组 | 基线行 | 原断言表达的行为 | 处置 | 理由 |
|---|---|---|---|---|---|
| C2-64 | G1 守卫拦截补丁列 | 446（断言 466）、469（断言 489） | 直接写外部过程的非状态补丁列 `ep_note`、定时触发器的补丁列 `due_hits` 都报 `DerivedFieldWriteForbidden` | 留在测试支撑入口 | (b)。这份 `ExternalProcessSpec` 没有声明 `co_owned_properties`，所以交互之内的写在任何可见性下也不放行这两列；本单元没有交互一侧的断言 |
| C2-64 | G2 播种账户 | 492（断言 562–568、586、587、607、633–639）、503（断言 533、542、661） | 同步与异步的补丁求值：除零与取模零快速失败，`If`、`SubDecimal`、`AddInt`、`SubInt` 的结果，按 `tier` 分支的 `CheckConstraint` | 留在测试支撑入口 | (e)：写入只放入两行账户，其后都经派发与 `settle_external_process`；661 的约束也由派发触发，不由被删写入触发。略去 492，562 起执行不到；略去 503，533 不成立，542 起执行不到。542 读到的 `ready` 是建行时的初始状态，断言要求五次失败的派发没有改动它 |
| C2-53 | G1 建行驱动初始计算 | 631、640（断言 657–669；这两行也供其后的断言使用） | 建行之后，`badge` 与 `Lookup` 的两列已由计算填好，状态为 `draft`，普通列保留写入的值 | 留在测试支撑入口 | (e)：662、663、667 依赖传播；657、658 是写入的值；668 见「初始状态」；669 的列此时本来为空 |
| C2-53 | G2 守卫放行普通列 | 672 | 写普通列 `raw_tag` 成功。没有断言读回它 | 留在测试支撑入口 | (b) 的另一侧：守卫若连它也拦，测试在此中止。略去它，全部断言仍成立；原注释说的「不触及派生列」没有被断言 |
| C2-53 | G3 守卫拦截派生列 | 683（五轮，断言 690、691、696） | 直接改 `proj_name`、`proj_size`、`status`、`settled_at`、`badge` 都报 `DerivedFieldWriteForbidden`，并指出该列 | 留在测试支撑入口 | (b) |
| C2-53 | G4 多列补丁合成一个事件 | 708（断言 722、723、729–748） | 改 `FileVersion` 一次，`FileNode` 的两列一起更新，只产生一个 `Update` 事件，事件带两列的新旧值；钩子至少收到两个事件 | 留在测试支撑入口 | (e)：被测对象是调度器对 `RecordPatch` 的写入（`src/runtime/scheduler.mbt` 1399 行起）；事件经 (a) 的提交前钩子读到，748 还要求其中有写入自己的事件。经派发的同一行为在同一单元 757–762，读的是 `DispatchResult.mutations` |
| C2-55 | G1 供引用的三行 | 1724、1729、1734 | 无。只给其后被拦的写入提供外键值 | 留在测试支撑入口 | (e) 的播种，但没有断言依赖它：守卫在查找外键所指的行之前就拒绝。把这三个 `id` 与 1760 所建行的 `id` 换成不存在的值（`ids-of-no-row`），全部断言仍成立 |
| C2-55 | G2 守卫拦截派生的内联外键 | 1743（断言 1752、1753、1758）、1766（1776、1777、1783）、1788（1797、1798、1803）、1808（1817、1818、1823）、1829（两轮，1838、1839、1847） | 外部绑定所派生的关系，其内联外键在多对一、一对多、一对一与合并实体的成员上都不能直接写 | 留在测试支撑入口 | (b)。本单元没有交互一侧的断言；经派发写派生内联外键被拒的覆盖在 C2-49（`src/runtime/runtime_test.mbt` 基线 2003–2071，多对一与一对多） |
| C2-55 | G3 守卫放行普通列 | 1760、1849（两轮，断言 1853） | 只带普通列的建行成功，返回的记录带该值 | 留在测试支撑入口 | (b) 的另一侧；1853 另依据 (a) 的交还记录。1760 的结果没有断言，只作 1766 的更新对象 |
| C2-56 | G1 实体上声明非空的计算列 | 2152（断言 2160–2162） | 只给 `title` 建行成功，三个声明 `nullable=false` 的计算列随后有值 | 留在测试支撑入口 | (g) 使插入成功；三个值依据 (e)，出自对新建行的初始计算 |
| C2-56 | G2 守卫拦截这些列 | 2168（三轮，断言 2177、2178、2184） | 直接给 `badge`、`status`、`reason` 赋值都报 `DerivedFieldWriteForbidden` | 留在测试支撑入口 | (b) |
| C2-56 | G3 关系上声明非空的计算列 | 2188、2193（断言 2199、2200） | 不带属性建链成功，`computed_weight` 随后有值 | 留在测试支撑入口 | (g) 使插入成功；2200 依据 (e)。2188 只提供端点：换成不存在的 `id`（`id-of-no-tag`），2193 报外键错误 |
| C2-56 | G4 守卫拦截关系上的计算列 | 2203（断言 2211、2212、2217） | 建链时给 `computed_weight` 赋值报 `DerivedFieldWriteForbidden` | 留在测试支撑入口 | (b)，关系一侧是 `check_relation_write`。去掉守卫后写入仍失败，但错误换成唯一约束冲突（2193 已建同一条链），断言认的是守卫的错误 |
| C2-56 | G5 合并实体成员上声明非空的计算列 | 2221、2225（断言 2229、2230） | 只给 `title` 建成员行成功，返回的记录带该值 | 留在测试支撑入口 | (g)，以及 (a) 的交还记录。计算列的值没有被断言：去掉传播，两条仍成立 |
| C2-56 | G6 守卫拦截成员上的计算列 | 2236（两轮，断言 2245、2246、2251） | 直接给 `triage_state`、`triage_owner` 赋值报 `DerivedFieldWriteForbidden` | 留在测试支撑入口 | (b) |

- **处置合计。** 4 个单元，表中 15 行：全部留在测试支撑入口；迁到交互派发 0，随写面删除 0。没有改动测试文件，断言行没有改动，也没有删除。
- **判断数。** 按设计第 6 节「契约 3 C 类的判断数」第二条，各整体计 1，合计 4 个判断，每单元 1.0。M-05 第 (6) 步各批合计 39 个判断、38 个单元。
- **反向还原（契约 3 B 类）。** 用第一部分的 `evidence/cycle-51/lane-b/rev_compare.py`，在 `4fd225b` 上：不在所列第二类范围内的差异块 14 块；60 个单元里与基线逐字节相同 57、不同 3（C2-11、C2-54、C2-59），未知 0；本批 4 个单元两栏都是 yes（`evidence/cycle-51/lane-b2/rev-compare-4fd225b.txt`，与第一部分 `648c0d3` 上的输出只差提交号）。本步不改测试文件，所以步提交上的结果与之相同。
- **测试数。** 本步没有增删测试块。`ci.sh` 在派发提交 `4fd225b` 的树上退出码 0，82 / 969 / 936，与第一部分相同（`evidence/cycle-51/lane-b2/ci-4fd225b.txt`）；本步只改 `docs/`。

### M-06 的单元（32 个，第 53 圈 B 路）

M-06 删除的符号：`BusinessTransactionScope` 的七个直写方法，`StorageTransactionScope` 的 `create_fact`、`create_facts_batch` 与 `Controller::run_in_storage_transaction`，`TransactionalAuditContext` 的 `create_fact`、`create_facts_batch`。

人口：`evidence/cycle-38/lane-a/census.py` 的 `m06` 模式在派发提交 `0ce7c06` 的导出树上跑到没有报错为止，98 处调用，native 与 js 相同，落在 31 个单元里；加 D-14 点名改名的测试块（M6-04）。划分与各列由 `evidence/cycle-53/lane-b-m06/m06/units.py` 给出，全部输出在同目录 `units-0ce7c06/`。「调用」一列依次是业务事务作用域、存储事务（含 `run_in_storage_transaction`）、审计回调上下文三处的调用数；「直写」是单元里经测试支撑入口的调用数，它们的断言组也在 M-06 裁定（四处读法第 2 条）。

「裁定在」一列由各步填写，空着的还没有裁定，写在括号里的只裁定了一部分。`class2-units-open` 是这一列里不以「第」开头的行数。

| # | 文件 | 单元 | 基线行 | `0ce7c06` 行 | 调用 | 直写 | 命中的条目 | M-05 编号 | 裁定在 |
|---|---|---|---|---|---|---|---|---|---|
| M6-01 | `src/async_computations/async_freshness_and_orphan_test.mbt` | `run_c1_s5_orphan_parking_and_displacement` | 1160–2112 | 1220–2211 | 1 / 0 / 0 | 24 | R3 | C2-08 | 第 (4) 步 |
| M6-02 | `src/async_computations/v21_bt_hooks_and_atomic_baseline_test.mbt` | `run_bt_direct_hooks_suite` | 194–504 | 194–506 | 11 / 0 / 0 | 1 | R2 在 `try` 之内（第 464,472 行）；R3 | C2-10 | 第 (5) 步 |
| M6-03 | `src/async_computations/v21_bt_hooks_and_atomic_baseline_test.mbt` | `run_bt_with_savepoint_suite` | 1079–1420 | 899–1218 | 7 / 0 / 0 | 2 | R2 在 `try` 之内（第 1070,1077,1092 行）；R3 | C2-11 | 第 (5) 步 |
| M6-04 | `src/async_computations/v21_bt_hooks_and_atomic_baseline_test.mbt` | `BusinessTransactionScope::with_savepoint truncates rolled-back direct writes, deferred dispatches, and restores tx_baseline_snapshots (SQLite + PostgreSQL)` | 1422–1433 | 1220–1231 | 0 / 0 / 0 | 0 | R1 单元名含 "direct write"；R4 D-14 | — | 第 (5) 步 |
| M6-05 | `src/computations/agg_differential_oracle_test.mbt` | `run_m01_agg_diff_oracle_seed` | 1975–2879 | 2000–2908 | 3 / 0 / 0 | 6 | R3 | C2-12 | 第 (4) 步 |
| M6-06 | `src/computations/v21_ivm_auto_host_and_rsm_cas_test.mbt` | `run_v21_auto_create_host_matrix` | 355–881 | 365–905 | 2 / 0 / 0 | 7 | R3 | C2-17 | 第 (4) 步 |
| M6-07 | `src/computations/v21_mealy_rsm_and_atomic_init_test.mbt` | `run_atomic_init_rules_case` | 659–1128 | 699–1181 | 2 / 0 / 0 | 10 | R3 | C2-19 | 第 (4) 步 |
| M6-08 | `src/facade_test.mbt` | `facade covers v2.1 public APIs across locking, batch writes, savepoint, PII context, outbox scrubbing, and index degradation` | 1698–2057 | 1728–2094 | 1 / 2 / 0 | 3 | R3 | C2-24 | 第 (2) 步 |
| M6-09 | `src/filtered_views_cascade_test.mbt` | `verify_f3_filtered_views_reactive_cascade` | 420–898 | 420–924 | 1 / 0 / 0 | 13 | R3 | C2-25 | 第 (3) 步 |
| M6-10 | `src/insert_time_rsm_initial_state_write_api_test.mbt` | `itrsw_run` | 86–228 | 86–232 | 1 / 3 / 2 | 4 | R3 | C2-26 | 第 (2) 步；审计一组在第 (1) 步 |
| M6-11 | `src/merged_and_downstream_freeze_test.mbt` | `verify_d1_downstream_freeze_suite` | 493–885 | 498–906 | 2 / 0 / 0 | 5 | R2 在 `try` 之内（第 785 行）；R3 | C2-28 | 第 (4) 步 |
| M6-12 | `src/now_ms_default_insert_paths_test.mbt` | `nmd_write_api_controller` | 228–291 | 228–291 | 0 / 0 / 4 | 0 | R1 文件名含 "insert path"；R3 | — | 第 (1) 步 |
| M6-13 | `src/now_ms_default_insert_paths_test.mbt` | `nmd_business_tx_run` | 367–412 | 378–423 | 6 / 0 / 0 | 0 | R1 文件名含 "insert path"；R3 | — | 第 (2) 步 |
| M6-14 | `src/now_ms_default_insert_paths_test.mbt` | `nmd_storage_tx_run` | 424–444 | 435–455 | 0 / 5 / 0 | 0 | R1 文件名含 "insert path"；R3 | — | 第 (2) 步 |
| M6-15 | `src/now_ms_default_insert_paths_test.mbt` | `nmd_tx_computation_run` | 758–808 | 773–823 | 3 / 3 / 0 | 0 | R1 文件名含 "insert path"；R3 | — | 第 (2) 步 |
| M6-16 | `src/now_ms_default_insert_paths_test.mbt` | `nmd_phase1_run` | 945–1015 | 960–1030 | 1 / 0 / 0 | 0 | R1 文件名含 "insert path"；R3 | — | 第 (2) 步 |
| M6-17 | `src/perceus_stress_test.mbt` | `run_perceus_managed_worker_iteration` | 878–985 | 885–992 | 0 / 0 / 1 | 0 | R3 | — | 第 (1) 步 |
| M6-18 | `src/pg_full_stack_transactions_e2e_test.mbt` | `run_full_stack_tx_e2e` | 116–520 | 116–522 | 2 / 0 / 0 | 1 | R3 | C2-44 | 第 (3) 步 |
| M6-19 | `src/runtime/async_hook_test.mbt` | `AsyncTaskLifecycleHook receives on_mutations_propagated even with zero computation handles across fact, storage-tx, BT, and retention paths` | 59–149 | 59–153 | 2 / 2 / 0 | 2 | R3 | C2-45 | 第 (2) 步 |
| M6-20 | `src/runtime/external_process_coownership_guard_test.mbt` | `run_ep_coownership_guard_matrix` | 27–790 | 27–798 | 1 / 0 / 0 | 4 | R2 在 `try` 之内（第 609 行）；R3 | C2-46 | 第 (3) 步 |
| M6-21 | `src/runtime/pg_business_tx_and_post_commit_test.mbt` | `run_q02_c3_r4_suite` | 256–1052 | 256–1052 | 2 / 1 / 0 | 0 | R3 | — | 第 (2) 步 |
| M6-22 | `src/runtime/v21_row_lock_and_lock_records_test.mbt` | `run_row_locking_parity_suite` | 58–262 | 58–262 | 4 / 0 / 0 | 0 | R3 | — | 第 (3) 步 |
| M6-23 | `src/runtime/v21_row_lock_and_lock_records_test.mbt` | `pg concurrent FOR UPDATE SKIP LOCKED and reverse-order lock_records zero AB-BA deadlock` | 280–586 | 280–588 | 8 / 0 / 0 | 0 | R3 | — | 第 (3) 步 |
| M6-24 | `src/runtime/v21_transactional_audit_test.mbt` | `run_tx_audit_single_dispatch_suite` | 175–573 | 175–581 | 0 / 0 / 2 | 4 | R3 | C2-50 | 第 (1) 步 |
| M6-25 | `src/runtime/v21_transactional_audit_test.mbt` | `run_tx_audit_business_tx_suite` | 575–861 | 583–871 | 1 / 0 / 1 | 1 | R3 | C2-51 | 第 (1) 步 |
| M6-26 | `src/runtime/v2_properties_and_routing_test.mbt` | `Properties + Get inside BusinessTransactionScope with SAVEPOINT isolation` | 1470–1610 | 1497–1637 | 2 / 0 / 0 | 0 | R2 在 `try` 之内（第 1593 行）；R3 | — | 第 (2) 步 |
| M6-27 | `src/runtime/v2_update_policy_pushdown_test.mbt` | `run_runtime_update_policy_pushdown_suite` | 364–808 | 364–834 | 1 / 0 / 0 | 13 | R3 | C2-57 | 第 (3) 步 |
| M6-28 | `src/v21_batch_create_and_facade_test.mbt` | `run_batch_create_full_stack` | 8–313 | 8–321 | 2 / 0 / 0 | 4 | R1 单元名含 "batch create"；R1 文件名含 "batch create"；R2 在 `try` 之内（第 242 行）；R3 | C2-58 | 第 (5) 步 |
| M6-29 | `src/v21_managed_worker_and_audit_facade_test.mbt` | `run_facade_mw_audit_e2e` | 111–268 | 111–268 | 0 / 0 / 1 | 0 | R3 | — | 第 (1) 步 |
| M6-30 | `src/v21_record_reader_and_policy_test.mbt` | `run_record_reader_all_8_types_suite` | 203–564 | 203–572 | 1 / 0 / 0 | 4 | R3 | C2-61 | 第 (3) 步 |
| M6-31 | `src/v21_record_reader_and_policy_test.mbt` | `run_policy_decision_and_action_rejected_suite` | 566–1641 | 574–1651 | 2 / 0 / 0 | 1 | R2 在 `try` 之内（第 1453 行）；R3 | C2-62 | 第 (3) 步 |
| M6-32 | `src/v21_related_record_lock_test.mbt` | `PostgreSQL RelatedRecordLock deterministic zero AB-BA deadlock and FK drift TOCTOU retry convergence` | 779–1284 | 793–1315 | 2 / 0 / 0 | 7 | R3 | C2-63 | 第 (3) 步 |

### M-06 第 (1) 步：审计回调一组（第 53 圈 B 路，兼作校准）

被删除的符号：`TransactionalAuditContext::create_fact`、`TransactionalAuditContext::create_facts_batch`（D-06）。删除与裁定在同一提交 `29a0dd0`；父提交 `5264e96` 的这些测试文件与派发提交 `0ce7c06` 相同。

- **本步的 6 个单元。** 本步两个符号的 11 处调用落在下表 6 个单元里。M6-10 以外的 5 个整单元裁定完毕，M6-10 只裁定审计一组，见下一条。
- **M6-10 `itrsw_run` 还没有裁定完。** 本步裁定的是审计一组。留下的三组归后面的步：`BusinessTransactionScope::create_relation` 一组（基线 188–203）归业务事务作用域的一步；`StorageTransactionScope` 一组（205–216）归存储事务的一步；经测试支撑入口播种的四行（142–157）随单元的最后一步。
  - 共用的状态：审计回调只在交互 `AuditedPing` 里写，这个交互在留下的各组的断言全部执行完之后才派发，所以留下的断言没有一条读得到审计回调写的行。反过来，审计一组的断言重读了存储事务写的三行 `stx-1` 至 `stx-3`；这三行的同样内容由留下的断言（213–216）逐字断言，没有丢。
- **读的版本。** 原文读基线 `e225a67`，「基线行」是基线行号；「现在的位置」是 `29a0dd0` 的行号。这 5 个文件在 `0ce7c06` 上经反向替换与基线逐字节相同（`rev_compare.py`）。
- **共用的依据。** (a)、(e) 沿用「M-05 第 (6) 步第二批」一节的定义。
- **对照与变体。** `evidence/cycle-53/lane-b-m06/m06/variants.json`，编号 A1–A9，结果 `variants.txt`，下表所说「使某行失败」的行号取自各变体的输出。A4 不是断言失败，是测试在取旧记录时中止（原生后端 SIGABRT；js 上的栈指到同一行）。

| 单元 | 文件 | 名字 | 基线行 |
|---|---|---|---|
| M6-10（C2-26） | `src/insert_time_rsm_initial_state_write_api_test.mbt` | `itrsw_run` | 86–228 |
| M6-12 | `src/now_ms_default_insert_paths_test.mbt` | `nmd_write_api_controller` | 228–291 |
| M6-17 | `src/perceus_stress_test.mbt` | `run_perceus_managed_worker_iteration` | 878–985 |
| M6-24（C2-50） | `src/runtime/v21_transactional_audit_test.mbt` | `run_tx_audit_single_dispatch_suite` | 175–573 |
| M6-25（C2-51） | `src/runtime/v21_transactional_audit_test.mbt` | `run_tx_audit_business_tx_suite` | 575–861 |
| M6-29 | `src/v21_managed_worker_and_audit_facade_test.mbt` | `run_facade_mw_audit_e2e` | 111–268 |

裁定（「现在的位置」空着的，断言已经删除）：

| 单元 | 组 | 基线行 | 涉及的写面 | 原断言表达的行为 | 处置 | 现在的位置 | 理由 |
|---|---|---|---|---|---|---|---|
| M6-10 | 审计一组 | 126、130；断言 224–227 | `create_fact`、`create_facts_batch` | 审计回调插入的行带有状态机的初始状态与初始版本，命中 `initial_state_rules` 的一行为 `escalated` | 随写面删除 | — | 审计回调不再插入行。初始状态由建行助手物化，与从哪个入口来无关；交互内的 `create_fact` 与 `create_facts_batch` 由 `src/computations/v21_mealy_rsm_and_atomic_init_test.mbt` 的 `run_atomic_init_rules_case` C 段断言（派发 `CreateInitOrdersViaAction`，单行与批量、规则命中与不命中、版本 0），两库 |
| M6-12 | 单次派发 | 275、276、280、281；断言在 `nmd_audit_run` 461–464 | 同上 | 审计回调插入的行，`NowMs` 列取派发的时刻 9000，明确给出的值与 `Null` 照旧 | 随写面删除 | — | 审计回调不再插入行，「它插入的行取哪个时刻」没有对象了。`NowMs` 在交互内建行时的同样规则（缺省、明确给值、`Null`、批量）由 `nmd_handler_run` 断言 |
| M6-12 | 业务事务 | 同上四处；断言在 `nmd_tx_audit_run` 843–846 | 同上 | 业务事务提交时，审计回调插入的行取事务开始的时刻 20000 | 随写面删除 | — | 同上一行。事务内派发的行取自己的时刻，这一断言（847–850）没有涉及被删写面，保留在 `nmd_tx_dispatch_run`，现 799–802；A7 使它失败 |
| M6-17 | 审计一组 | 926；断言 981 | `create_fact` | 审计回调在一次审计的提交里恰好运行一次，且在原生后端反复运行时不泄漏、不崩溃 | 迁到交互派发 | 928–937、978 | 被测对象是回调的登记与运行。观察改为由回调记下它看见的东西：交互名、变更条数、事务内 `MwStressJob` 的行数；断言记下的恰好是 `["MwStressSubmit:1:1"]`。比原断言多看一件事：变更合并成一条。行数是经上下文读出的，没有变体改动这个读取器，所以它不证明读的是事务内。A1、A2、A5 使它失败 |
| M6-24 | 审计一组 | 367、386；断言 530、536、572 | `create_fact`、`create_facts_batch` | 审计行随派发一起提交（2 行）；重放不再写；回调报错时与业务写入一起回滚 | 随写面删除 | — | 审计行不再存在。三处断言里不属于审计行的部分由留下的断言给出：回调在重放时不再运行，`captured_calls == 1`（现 499）；回调报错时业务写入回滚，`balance == 350`（现 534）。A8（重放也运行回调）使 499 失败，A9（回调报错时业务写入留下）使 534 失败；A1、A6 在更早的断言（415、525）就失败 |
| M6-24 | 播种两个账户、一个标签；复位余额 | 185、195、205；431。断言 448–528、562–571 | `Controller::create_fact`、`Controller::update_fact`（M-05 已改经测试支撑入口） | 审计回调看到的合并后的变更：先改后改、先改后删、关系、遮蔽 | 留在测试支撑入口 | 177–211；396–402 | (e)：写入只给出派发之前的行，断言观察的是派发的变更 |
| M6-25 | 审计一组 | 686；断言 824、860 | `create_fact` | 一个业务事务只写一行审计行；回调报错时它与整个事务一起回滚 | 随写面删除 | — | 审计行不再存在。回调在一个事务里只运行一次由 `bt_audit_calls == 1` 给出（现 762）；回调报错时整个事务回滚由 `balance == 40` 与 `bt_temp` 不存在给出（现 809、810–816）。A1 使 762 失败，A9 使 809 失败，810–816 在它之后、没有单独的变体；A6 在更早的断言（801）就失败 |
| M6-25 | 事务内的直接写 | 754；断言 818，另 809（`bt_deltas.length()`） | `BusinessTransactionScope::update_fact` | 同一事务里，审计的派发之前另有一次对同一行的改动时，合并后的变更以那次改动之前的值为旧值 | 迁到交互派发 | 709–716；断言现 776 | 「审计的派发之前另有改动」经保留入口仍可达：先在同一事务里派发不审计的 `AutoUpdate`。它的处理器改为从载荷取余额，没有给时仍为 15，情形 A 因此不变。断言行没有改。A3（只收审计派发的事件）使旧值变为 20，使 776 失败；A4（不审计的派发不取完整的旧记录）使旧记录缺失，测试在 773 取它时中止 |
| M6-25 | 播种账户 | 584；断言 806–823、852 | `Controller::create_fact`（M-05 已改经测试支撑入口） | 同上两组 | 留在测试支撑入口 | 546–556 | (e) |
| M6-29 | 审计一组 | 171；断言 201 | `create_fact` | 经根门面登记的审计回调恰好运行一次，它写的行随派发提交 | 随写面删除 | — | 审计行不再存在。回调恰好运行一次由 `audit_deltas.length() == 1` 给出（现 180）：回调把每次看到的变更追加进同一个数组。A1、A5 使它失败 |

随单元改动的声明与注释（不调用被删符号，但它们只为上面的断言存在，或描述的是上面的断言）：

| 文件 | 声明 | 基线行 | 改动 |
|---|---|---|---|
| `src/insert_time_rsm_initial_state_write_api_test.mbt` | 文件头注释 | 7–8 | 去掉审计回调一条 |
| `src/insert_time_rsm_initial_state_write_api_test.mbt` | `itrsw_schema` | 17–84 | 去掉交互 `AuditedPing` |
| `src/insert_time_rsm_initial_state_write_api_test.mbt` | 两个测试块（sqlite、pg） | 230–238 | 名字去掉「transactional audit」 |
| `src/now_ms_default_insert_paths_test.mbt` | 小节注释 | 176–177 | 去掉审计回调 |
| `src/now_ms_default_insert_paths_test.mbt` | `nmd_write_api_schema` | 180–226 | 去掉交互 `NmdAudited` |
| `src/now_ms_default_insert_paths_test.mbt` | `nmd_audit_run` 与它的两个测试块 | 456–479 | 删除，见「测试数」 |
| `src/now_ms_default_insert_paths_test.mbt` | 小节注释 | 752–756 | 去掉审计回调，写明事务内派发的行取自己的时刻 |
| `src/now_ms_default_insert_paths_test.mbt` | `nmd_tx_audit_run` 与它的两个测试块 | 820–867 | 改名 `nmd_tx_dispatch_run`；去掉派发 `NmdAudited` 与审计行的断言；派发之前的两次推进时钟（各 100）合成一次 200，派发行的断言没有改 |
| `src/perceus_stress_test.mbt` | `perceus_build_managed_worker_schema` | 791–876 | 去掉实体 `MwStressAudit` |
| `src/runtime/v21_transactional_audit_test.mbt` | 文件头注释 | 6–7 | 去掉两个写方法 |
| `src/runtime/v21_transactional_audit_test.mbt` | `build_tx_audit_schema` | 12–153 | 去掉实体 `AuditBatchLog` |
| `src/v21_managed_worker_and_audit_facade_test.mbt` | `build_facade_mw_audit_schema` | 8–102 | 去掉实体 `FacadeAuditEntry` |

这 5 个文件对基线的全部差异都落在上面两张表的行范围里（`evidence/cycle-53/lane-b-m06/m06/hunks.txt`）。

- **处置合计。** 10 组：随写面删除 6（M6-10、M6-12 两组、M6-24、M6-25、M6-29 各一），迁到交互派发 2（M6-17、M6-25），留在测试支撑入口 2（M6-24、M6-25）。M6-24 的播种与复位合成一行。
- **判断数。** 按设计第 6 节「契约 3 C 类的判断数」：M6-10 计 1，M6-12 计 1（两组处置与理由相同），M6-17 计 1，M6-24 计 2，M6-25 计 3，M6-29 计 1，合计 9。
- **随写面删除的状态（D-14）。** `TransactionalAuditContext` 的私有字段 `tx`、`derived_guard`、`touched_secret_values`、`insert_clock_ms`，以及 `Controller::run_transactional_audit_callbacks_in_tx` 的参数 `insert_clock_ms`，只供两个写方法使用，同一提交删除；类型与 `BusinessTransactionScope.tx_started_at_ms` 的说明随之改写。
- **测试数。** 删除 2 个测试块：`NowMs default on insert paths: transactional audit create_fact and batch` 的 sqlite 与 pg 两块，native 与 js 各减 2，对应上表 M6-12 的「单次派发」一行。没有别的减少。
- **直写方法还在期间的缺口。** 第 (4) 步补登记（账本 N-130 (4)）。M6-25 的「事务内的直接写」一组迁到交互派发之后，下表两条规则失去测试；原来抓到它们的是 `0ce7c06` 上 `src/runtime/v21_transactional_audit_test.mbt` 的 825、828 行。去掉它们的变体在 `0ce7c06` 上被抓到，在本步的提交 `29a0dd0` 与 `ce96a67` 上都没有。照账本 N-130 (3) 处理，不补测试。

  | 方法 | 规则 | 变体 | 原来断言它的单元 |
  |---|---|---|---|
  | `update_fact` | 它的写入报给审计 | DU4 | M6-25 |
  | `update_fact` | 登记了审计回调时，取完整的旧记录 | DU7 | M6-25 |

  变体在 `evidence/cycle-54/lane-b-step4/m06/methods.json`，结果见第 (4) 步的「缺口」。DU7 在 `0ce7c06` 上不是断言失败，是测试在 825 行取旧记录时中止。

### M-06 第 (2) 步：存储事务一组，另加只涉及业务事务作用域的 3 个单元（第 54 圈 B 路）

被删除的符号：`StorageTransactionScope`（类型与它的全部方法）、`Controller::run_in_storage_transaction`、根门面对该类型的重导出（D-06）。删除与裁定在同一提交 `1c2326a`；它的父提交 `d1545aa` 是派发提交。

- **本步的 9 个单元。** 涉及存储事务的 6 个：M6-08、M6-10、M6-14、M6-15、M6-19、M6-21。只涉及业务事务作用域、补进来的 3 个：M6-13、M6-16、M6-26。都整单元裁定完毕，M6-10 至此也裁定完。前两个补进来的与 M6-14、M6-15 在同一文件里讲同一条规则（一次事务取一个时刻），放在一起读一遍。
- **读的版本。** 原文读基线 `e225a67`，「基线行」是基线行号；「现在的位置」是本节所在提交的行号。
- **共用的依据。** (a)、(e) 沿用「M-05 第 (6) 步第二批」一节的定义。
- **事务内派发与直接写的不同。** 改成派发的各组都受下面三条影响，表里不再重复：派发里建的行取派发的时刻，直接写的行取事务开始的时刻；派发留下交互事件行；派发的 `post_commit` 与变更副作用在外层提交之后运行，直接写没有这一段。
- **对照与变体。** `evidence/cycle-54/lane-b/m06/variants.json`：O1–O5 取自第 (1) 步的验收者，A7 取自第 (1) 步，W1–W15 是本步的。结果 `variants.txt`，下表所说「使某行失败」取自各变体的输出。

| 单元 | 文件 | 名字 | 基线行 |
|---|---|---|---|
| M6-08（C2-24） | `src/facade_test.mbt` | `facade covers v2.1 public APIs across locking, batch writes, savepoint, PII context, outbox scrubbing, and index degradation` | 1698–2057 |
| M6-10（C2-26） | `src/insert_time_rsm_initial_state_write_api_test.mbt` | `itrsw_run` | 86–228 |
| M6-13 | `src/now_ms_default_insert_paths_test.mbt` | `nmd_business_tx_run` | 367–412 |
| M6-14 | `src/now_ms_default_insert_paths_test.mbt` | `nmd_storage_tx_run` | 424–444 |
| M6-15 | `src/now_ms_default_insert_paths_test.mbt` | `nmd_tx_computation_run` | 758–808 |
| M6-16 | `src/now_ms_default_insert_paths_test.mbt` | `nmd_phase1_run` | 945–1015 |
| M6-19（C2-45） | `src/runtime/async_hook_test.mbt` | `AsyncTaskLifecycleHook receives on_mutations_propagated even with zero computation handles across fact, storage-tx, BT, and retention paths` | 59–149 |
| M6-21 | `src/runtime/pg_business_tx_and_post_commit_test.mbt` | `run_q02_c3_r4_suite` | 256–1052 |
| M6-26 | `src/runtime/v2_properties_and_routing_test.mbt` | `Properties + Get inside BusinessTransactionScope with SAVEPOINT isolation` | 1470–1610 |

裁定（「现在的位置」空着的，断言已经删除）：

| 单元 | 组 | 基线行 | 涉及的写面 | 原断言表达的行为 | 处置 | 现在的位置 | 理由 |
|---|---|---|---|---|---|---|---|
| M6-08 | 存储事务的批量写 | 1942–1951；断言 1950 | `StorageTransactionScope::create_facts_batch` | 经根门面能调用它，写一行返回一行 | 随写面删除 | — | 类型不再存在。它写的 `IT-ST` 没有别的断言点名；后面 `many.length() >= 2` 仍由 `IT-1` 与 `IT-ACT` 两行满足 |
| M6-08 | 业务事务保存点里的批量写 | 2008–2017；断言 2019 | `BusinessTransactionScope::create_facts_batch` | 经根门面，在 `with_savepoint` 里写一行，值经保存点与事务两层传出 | 迁到交互派发 | 2048–2061；断言 2063 | 在保存点里派发已有的 `lockAndBatch`，行的代码改由载荷给；传出的值改为该派发建的 `FacadeV21Item` 行数，断言行没有改。W9（派发不返回变更）使 2063 失败 |
| M6-08 | 另一个库上的批量写 | 1915–1920；断言 1921 | `ManagedRuntime::create_facts_batch`（M-05 已改经测试支撑入口） | 降级建索引之后库可写 | 留在测试支撑入口 | 1958–1965；断言 1966 | (a)：断言看的是写入交回的行数，测试支撑入口把建出的记录原样交回；被测对象是降级建索引之后库可写 |
| M6-08 | 播种一个用户、一行 `IT-1` | 1924–1940 | `ManagedRuntime::create_fact`、`create_facts_batch`（M-05 已改经测试支撑入口） | 加锁读、出箱、擦除三段的初始数据 | 留在测试支撑入口 | 1969–1986 | (e) |
| M6-10 | 业务事务里建关系 | 188–199；断言 200–203 | `BusinessTransactionScope::create_relation` | 关系带有状态机的初始状态 `open` 与版本 0 | 迁到交互派发 | 141–158；断言 159–162 | 在业务事务里派发已有的 `PinWa`，断言行没有改。W3（关系不取初始状态与缺省值）使建关系的派发报错，停在更早的一次派发（现 114），159 没有单独的变体 |
| M6-10 | 存储事务的单行与批量写 | 205–212；断言 213–216 | `StorageTransactionScope::create_fact`、`create_facts_batch` | 三行带有初始状态与版本，命中 `initial_state_rules` 的一行为 `escalated` | 随写面删除 | — | 类型不再存在。交互内的单行与批量、命中与不命中、版本 0，由 `src/computations/v21_mealy_rsm_and_atomic_init_test.mbt` 的 `run_atomic_init_rules_case` C 段断言，两库 |
| M6-10 | 播种四行 | 142–157 | `Controller::create_fact`（M-05 已改经测试支撑入口） | 关系的两端 | 留在测试支撑入口 | 92–111 | (e) |
| M6-13 | 整个单元 | 367–412 | `BusinessTransactionScope::create_fact`、`create_facts_batch`、`create_relation` | 事务自己写的行，`NowMs` 列取事务开始的时刻，不随中途的时钟变；明确给出的值与 `Null` 照旧 | 随写面删除 | — | 事务自己不再写行，「取事务开始的时刻」没有对象了。事务内派发的行取派发的时刻，单行、批量、明确给值、`Null` 由 `nmd_tx_dispatch_run` 断言（现 722–725）；关系一种原来在那里没有断言，本步补上（现 726–729）。A7 使 722 失败，W2 使 726 失败 |
| M6-14 | 整个单元 | 424–444 | `StorageTransactionScope::create_fact`、`create_facts_batch` | 同上，存储事务 | 随写面删除 | — | 类型不再存在。交互内同样的规则由 `nmd_handler_run` 断言（现 265–272） |
| M6-15 | 业务事务一段 | 760–786；断言 787–790 | `BusinessTransactionScope::create_fact`、`create_facts_batch`、`update_fact` | 事务的写触发计算，计算建的行取一个时刻，不随中途的时钟变；改键之后建的行也是 | 迁到交互派发 | 668–688；断言 689–692 | 两次派发：一次单行加批量建源行，一次改键。处理器运行中时钟继续走，断言改为每次派发一个时刻，18100 与 18700。A7、W1 使它失败 |
| M6-15 | 存储事务一段 | 791–803；断言 804–807 | `StorageTransactionScope::create_fact`、`create_facts_batch` | 同上，存储事务 | 随写面删除 | — | 类型不再存在。交互内计算建的行取派发的时刻，由上一行与 `nmd_keyed_run` 断言 |
| M6-16 | 整个单元 | 1005–1013；断言 1014 | `BusinessTransactionScope::create_fact` | 钩子在 `after_propagation_before_finalize` 返回的事件继续传播，计算由此建的行取事务的时刻 | 迁到交互派发 | 891–908；断言 909 | 事务里派发一个建 `NmdPlain` 的交互，钩子在该派发的第 1 阶段运行。行取派发的时刻，断言由 22000 改为 22100。W1、W8（钩子的事件不传播）、A7 使它失败 |
| M6-19 | 存储事务的写 | 94–101；断言 146、147 | `StorageTransactionScope::create_fact` | 没有计算时，异步钩子仍收到这一行的建立；保留期删除它时也收到 | 迁到交互派发 | 143–150；断言 212、213 | 改为派发 `WriteLog`。W14（没有另行登记的计算时，单独的派发跳过传播）使 212 失败 |
| M6-19 | 业务事务的建与删 | 103–116；原来没有断言 | `BusinessTransactionScope::create_fact`、`delete_fact` | 测试名说业务事务一路也通知钩子，断言里却没有这一行 | 迁到交互派发 | 152–171；断言 214、215 | 事务里派发 `WriteLog` 与 `DropLog`；补两条断言，使测试名说的成立。W15（同样，只限事务内的派发）使 214 失败 |
| M6-19 | 直接建与删 | 83–92；断言 145 | `Controller::create_fact`、`delete_fact`（M-05 已改经测试支撑入口） | 没有计算时，直接写也通知钩子 | 留在测试支撑入口 | 128–139；断言 211 | (a)。W4（没有计算就不通知钩子）使 211 失败 |
| M6-21 | 业务事务自己的两行 | 400–404、623–627；断言 695–701，另有四处合计 470、532、726、853 | `BusinessTransactionScope::create_fact` | 与派发在同一事务里的直接写一起提交、计入全局计数，不产生提交后的阶段 | 随写面删除 | — | 事务自己不再写行。派发的行一起提交、计入计数，由同几处合计断言（现 465、527、709、836，去掉这两行后为 2、2、4、7）；早先写的行在其后的保存点回滚之后仍在，由 `cont_ok_1` 断言（现 682–688） |
| M6-21 | 存储事务里的两个错误 | 905–938 | `Controller::run_in_storage_transaction`、`StorageTransactionScope::dispatch`、`run_in_business_transaction` | 存储事务里派发报 `DispatchInNonBtTransaction`，开业务事务报 `NestedStorageTransaction` | 随写面删除 | — | 两种误用在类型上不再写得出来；两个错误码只有这里抛出，一并删除。同一枚举余下四个码的断言没有改 |
| M6-26 | 建一行与读 | 1559–1562、1584–1600；断言 1589–1597、1601、1605、1607 | `BusinessTransactionScope::create_fact` | 事务里建的行触发 `Properties` 计算；同一事务里的 `Get` 读得到未提交的行；`Get` 不写交互事件 | 迁到交互派发 | 1611–1618、1634–1650；断言 1639–1647、1651、1655、1657 | 建行改为派发 `write_note`。最后一条由「没有交互事件」改为「只有 `write_note` 一条」，仍然排除两次 `Get`，另外排除被回滚的 `tamper_notes`。W7（失败的派发不回滚）使最后一条失败。W6（事务里的 `Get` 在事务之外读）在这里抓不到，因为 SQLite 上是同一个连接，与基线相同；它由 `src/runtime/v2_runtime_contracts_test.mbt` 1088 抓到 |
| M6-26 | 拒绝写计算列 | 1563–1582 | `BusinessTransactionScope::update_fact` | 事务里直接写 `summary` 报 `DerivedFieldWriteForbidden`，带实体与字段名 | 迁到交互派发 | 1619–1632 | 派发 `tamper_notes`，由处理器写 `summary`；事务取 `Continue`，错误在结果的 `error` 里，实体与字段名照旧断言。W5（处理器可以写计算列）使派发没有错误，测试停在 `fail("expected DerivedFieldWriteForbidden in BT")` 一支 |

单元之外改动的声明与注释：

| 文件 | 声明 | 基线行 | 改动 |
|---|---|---|---|
| `src/insert_time_rsm_initial_state_write_api_test.mbt` | 文件头注释 | 1–15 | 只剩 `ActionWriteContext::create_relation` 一条路径 |
| `src/insert_time_rsm_initial_state_write_api_test.mbt` | `itrsw_schema` | 17–84 | 去掉只供存储事务一组使用的实体 `WaDoc`、它的状态机与交互 `CloseWaDoc` |
| `src/insert_time_rsm_initial_state_write_api_test.mbt` | 两个测试块（sqlite、pg） | 230–238 | 名字去掉「storage transaction inserts」 |
| `src/now_ms_default_insert_paths_test.mbt` | 文件头注释 | 1–13 | 规则改写为每次派发、每次写入一个时刻 |
| `src/now_ms_default_insert_paths_test.mbt` | 小节注释 | 175–178 | 去掉业务事务与存储事务 |
| `src/now_ms_default_insert_paths_test.mbt` | M6-13 的两个测试块 | 414–422 | 删除，见「测试数」 |
| `src/now_ms_default_insert_paths_test.mbt` | M6-14 的两个测试块 | 446–454 | 删除，见「测试数」 |
| `src/now_ms_default_insert_paths_test.mbt` | `nmd_keyed_controller` | 636–692 | 加两个交互与它们的处理器，供 M6-15。`nmd_keyed_run` 也用这个函数，它不派发这两个交互 |
| `src/now_ms_default_insert_paths_test.mbt` | 小节注释 | 752–756 | 只剩事务内的派发 |
| `src/now_ms_default_insert_paths_test.mbt` | M6-15 的两个测试块 | 810–818 | 改名 |
| `src/now_ms_default_insert_paths_test.mbt` | `nmd_tx_dispatch_run`（基线名 `nmd_tx_audit_run`） | 820–851 | 补关系一条断言，承接 M6-13 |
| `src/now_ms_default_insert_paths_test.mbt` | 小节注释 | 863–867 | 第 1 阶段一波改属事务内的派发 |
| `src/now_ms_default_insert_paths_test.mbt` | M6-16 的两个测试块 | 1017–1025 | 改名 |
| `src/runtime/pg_business_tx_and_post_commit_test.mbt` | M6-21 的测试块 | 1700–1717 | 名字里的「all 6 boundary errors」改为 4：删去了两个错误码 |
| `src/runtime/v21_transactional_audit_test.mbt` | `run_tx_audit_business_tx_suite`（M6-25，第 (1) 步已裁定） | 575–861 | 补一条断言：审计回调经上下文读到同一事务里 `AuditedStepB` 写的 `v4` 与 40（现 641、649–652、772–776）。原有断言没有改 |

- **O1。** 变体 O1 让业务事务里的审计回调在事务之外读。补上的断言在 PostgreSQL 一块里抓到它；SQLite 一块抓不到，因为那里事务与驱动是同一个连接，事务之外读到的也是未提交的行。
- **直写方法还在期间的缺口。** 本步的裁定使业务事务直写方法的下列规则失去测试。去掉对应规则的变体在本步之后全量跑都没有失败；这些规则随方法一起消失，接受到删除它们的那一步为止（账本 N-117 (1)、N-120 (1)）。原来只登记了时刻一条，这张表在第 (3) 步补全。

  | 方法 | 规则 | 变体 | 原来断言它的单元 |
  |---|---|---|---|
  | `create_fact` | 建的行取事务开始的时刻 | W12 | M6-13 |
  | `create_facts_batch` | 同上 | C1 | M6-13 |
  | `create_relation` | 同上 | C2 | M6-13 |
  | `create_fact` | 它引起的计算行取事务开始的时刻 | G2 | M6-15 |
  | `update_fact` | 同上 | C3 | M6-15 |
  | `create_facts_batch` | 同上 | C4 | M6-15 |
  | 提交时的第 1 阶段一波 | 取事务开始的时刻 | W13 | M6-16 |
  | `create_relation` | 建的关系有状态机的初始状态与缺省值 | G1 | M6-10（初始状态）、M6-13（缺省值） |

  W12、W13 在 `evidence/cycle-54/lane-b/m06/variants.json`，其余在 `evidence/cycle-54/lane-b-acceptor/variants/own.json`。
- **处置合计。** 19 组：随写面删除 7，迁到交互派发 8，留在测试支撑入口 4。
- **判断数。** 按设计第 6 节「契约 3 C 类的判断数」：M6-08 计 4，M6-10 计 3，M6-13 计 1，M6-14 计 1，M6-15 计 2，M6-16 计 1，M6-19 计 3，M6-21 计 2，M6-26 计 2，合计 19。
- **随写面删除的状态（D-14）。** `BusinessTransactionBoundaryCode` 的 `NestedStorageTransaction` 与 `DispatchInNonBtTransaction`：只由被删类型抛出，设计没有点名。注释三处：该枚举、`ComputationContext.insert_clock_ms`、`Scheduler::propagate_with_insert_clock`。
- **测试数。** 删除 4 个测试块：`NowMs default on insert paths` 的 business transaction 与 storage transaction 两组，各有 sqlite 与 pg 两块，native 与 js 各减 4，对应 M6-13 与 M6-14。没有别的减少。
- **反向还原（契约 3 B 类）。** `evidence/cycle-54/lane-b/m06/class_b.py` 把还原后的 7 个文件与基线逐段比，差异都落在第 (1) 步与本步各表的行范围里，只有 5 段例外，它们在 `d1545aa` 上已经存在，由前面的里程碑登记：`src/facade_test.mbt` 1125（`TimerScheduleRequest::new` 多 `computation_id`），`src/runtime/v2_properties_and_routing_test.mbt` 874、897、928（C2-54）与 1359（handle 的 id）。输出 `class-b.txt`。单元之内的每一段都读过，没有与被删写面无关的改动；`src/facade_test.mbt` 的小节注释另去掉了 M-05 已删除的 `ManagedRuntime::create_facts_batch`。

### M-06 第 (3) 步：业务事务作用域的第一批（第 54 圈 B 路）

本步不删除符号，产品代码不改；`BusinessTransactionScope` 的七个直写方法在最后一批删除。

- **本步的 9 个单元。** M6-09、M6-18、M6-20、M6-22、M6-23、M6-27、M6-30、M6-31、M6-32，都整单元裁定完毕。
- **读的版本。** 原文读基线 `e225a67`，「基线行」是基线行号；「现在的位置」是本节所在提交的行号。
- **共用的依据。** (a)、(b)、(e) 沿用「M-05 第 (6) 步第二批」一节的定义。
- **事务内派发与直接写的不同。** 见第 (2) 步同名一条，表里不再重复。
- **变体。** `evidence/cycle-54/lane-b-step3/m06/variants.json` 的 S1–S11 证明改写后的断言仍有判别力，结果 `variants.txt`；下表所说「使某行失败」的行号取自各变体的输出。

| 单元 | 文件 | 名字 | 基线行 |
|---|---|---|---|
| M6-09（C2-25） | `src/filtered_views_cascade_test.mbt` | `verify_f3_filtered_views_reactive_cascade` | 420–898 |
| M6-18（C2-44） | `src/pg_full_stack_transactions_e2e_test.mbt` | `run_full_stack_tx_e2e` | 116–520 |
| M6-20（C2-46） | `src/runtime/external_process_coownership_guard_test.mbt` | `run_ep_coownership_guard_matrix` | 27–790 |
| M6-22 | `src/runtime/v21_row_lock_and_lock_records_test.mbt` | `run_row_locking_parity_suite` | 58–262 |
| M6-23 | `src/runtime/v21_row_lock_and_lock_records_test.mbt` | `pg concurrent FOR UPDATE SKIP LOCKED and reverse-order lock_records zero AB-BA deadlock` | 280–586 |
| M6-27（C2-57） | `src/runtime/v2_update_policy_pushdown_test.mbt` | `run_runtime_update_policy_pushdown_suite` | 364–808 |
| M6-30（C2-61） | `src/v21_record_reader_and_policy_test.mbt` | `run_record_reader_all_8_types_suite` | 203–564 |
| M6-31（C2-62） | `src/v21_record_reader_and_policy_test.mbt` | `run_policy_decision_and_action_rejected_suite` | 566–1641 |
| M6-32（C2-63） | `src/v21_related_record_lock_test.mbt` | `PostgreSQL RelatedRecordLock deterministic zero AB-BA deadlock and FK drift TOCTOU retry convergence` | 779–1284 |

裁定：

| 单元 | 组 | 基线行 | 涉及的写面 | 原断言表达的行为 | 处置 | 现在的位置 | 理由 |
|---|---|---|---|---|---|---|---|
| M6-09 | 业务事务里改关系的属性 | 806–817；断言 818–834 | `BusinessTransactionScope::update_relation` | 事务里把 `isActive` 改回真，提交后两个关系视图的计数与 `User.activeAssignmentCount` 各增 1 | 迁到交互派发 | 824–839；断言 840–856 | 在事务里派发已有的 `toggle_assignment_active`，断言行没有改。S2（事务内派发的写不传播）、S1（派发成功后它的写被回滚）使 841 失败 |
| M6-09 | 播种，与驱动视图进出的直接写 | 539–581、686–707、736–787、837–850 | `Controller::create_fact`、`update_fact`、`create_relation`、`update_relation`（M-05 已改经测试支撑入口） | 改一行或一条关系，它进出视图，计数随之变化 | 留在测试支撑入口 | 539–592、696–721、750–796、859–873 | (e)：被测对象是视图计数的级联与次序，写入只给出那一次变化 |
| M6-09 | 三次被拒的直接写 | 852–897 | `Controller::update_relation`、`create_fact`（M-05 已改经测试支撑入口） | 写视图、写视图关系、写关系的计算列，报 `DerivedFieldWriteForbidden` | 留在测试支撑入口 | 875–927 | (b) |
| M6-18 | 业务事务里同一身份建两次 | 386–395；断言 440–447 | `BusinessTransactionScope::create_fact` | 两次建 `IdemObserver`，自然键相同，收敛为一行；与同一事务里成功和失败的派发互不影响 | 迁到交互派发 | 409–417；断言 463–471 | 新交互 `observe_ref`，派发两次，每次断言没有错误；行数仍为 1。`dispatch_results` 因此由 1 条变为 3 条，`place_order` 那条由下标 0 变为 2，其余断言没有改。S8（同一身份的第二行算冲突）使第二次派发报错，测试停在 416 之前，与原来第二次直接写报错相同；S9（失败的派发留下提交后的阶段）使 465 失败 |
| M6-18 | 播种账户 | 239–245 | `Controller::create_fact`（M-05 已改经测试支撑入口） | 各情形的初始余额 | 留在测试支撑入口 | 259–267 | (e) |
| M6-20 | 业务事务里带版本条件改共有列 | 598–619 | `BusinessTransactionScope::update_fact` | 不经受保护的交互改共有列 `result_url`，带了版本条件也被拒，报 `DerivedFieldWriteForbidden(result_url)` | 迁到交互派发 | 604–623 | 在事务里派发已有的公开交互 `PubUpdateWithFence`，它的处理器带同样的版本条件；错误类别与字段的断言没有改，说明文字改了。S11（事务内派发的公开交互当作受保护的）只改事务内派发一侧，使这一处失败。S7（处理器可以写计算列）也使它失败，但第 6 节单独派发同一交互的一组同样会抓到 S7 |
| M6-20 | 三次被拒的直接写 | 550–596 | `Controller::create_fact`、`create_facts_batch`、`update_fact`（M-05 已改经测试支撑入口） | 直接写共有列被拒，单行、批量、带版本条件的更新 | 留在测试支撑入口 | 550–602 | (b) |
| M6-20 | 播种 `BareFenceJob` | 747–753 | `Controller::create_fact`（M-05 已改经测试支撑入口） | 没有状态机的宿主一行 | 留在测试支撑入口 | 751–759 | (e) |
| M6-22 | 播种四行 | 153–192 | `BusinessTransactionScope::create_fact` | 加锁次序与加锁读的初始数据 | 留在测试支撑入口 | 163–197 | (e)。四行原来在一个事务里建，现在各自提交；断言在四行都建好之后才读，建行时没有别的写者 |
| M6-23 | 两个并发事务各自加锁后把四行加一 | 445–527；断言 573、583 | `BusinessTransactionScope::update_fact` | 次序相反的 `lock_records` 不死锁、不需要重试、不丢更新，合计 20 | 迁到交互派发 | 476–511；断言 557、568 | 加锁仍由事务的 `lock_records` 做；锁住之后派发新交互 `BumpUnlocked`，它读出再加一，自己不加锁。被测的仍是事务持有的锁：S4（事务的 `lock_records` 不加锁）使 557 失败，合计为 14 |
| M6-23 | 播种四行 | 344–383 | `BusinessTransactionScope::create_fact` | 同 M6-22 | 留在测试支撑入口 | 380–414 | (e)，同 M6-22 |
| M6-27 | 业务事务里改一行 | 451–464 | `BusinessTransactionScope::update_fact` | 计划驱动的更新不先读旧记录：0 条 SELECT，1 条 UPDATE | 迁到交互派发 | 455–472 | 在事务里派发已有的 `update_doc_note`，断言行没有改。这个交互不持久化事件，所以派发没有多出语句。S6（事务内的派发总取完整旧记录）使 471 失败 |
| M6-27 | 观察旧记录策略的直接更新 | 416–423、474–480、490–496、566–572、631–649、698–718、778–785 | `Controller::update_fact`（M-05 已改经测试支撑入口） | 各种钩子、副作用、计算登记之下，更新先读还是不先读旧记录，以及它们由此收到的旧记录、变更列与重算 | 留在测试支撑入口 | 418–427、482–490、500–508、578–586、647–669、720–744、806–815 | (a)：测试支撑入口是被删除的入口搬移的方法体，取同一个策略 |
| M6-27 | 播种 | 404–412、613–627、686–694、767–774 | `Controller::create_fact`（M-05 已改经测试支撑入口） | 上一组各段的初始行 | 留在测试支撑入口 | 404–414、627–643、706–716、793–802 | (e) |
| M6-30 | 业务事务里建一行 | 512–519；断言 531–558 | `BusinessTransactionScope::create_fact` | 事务里读得到自己未提交的行与随之更新的全局计数，提交后别的读取器也读到 | 迁到交互派发 | 536；断言 548–575 | 新交互 `open_account` 建同一行，期望的记录没有改。派发在提交后多跑一次副作用 `account_created_se`，它改写的摘要在此之前已经断言过。S2 使 559 失败（全局计数停在 3），S1 也使它失败（少一行） |
| M6-30 | 播种 | 380–403 | `ManagedRuntime::create_fact`、`Controller::create_relation`（M-05 已改经测试支撑入口） | 八种读取器共用的初始数据 | 留在测试支撑入口 | 396–427 | (e) |
| M6-31 | 失败的派发之前事务自己写的一行，`Abort` 与 `Continue` 各一次 | 1443–1449、1487–1493；断言 1477、1554–1559 | `BusinessTransactionScope::create_fact` | 派发失败时，`Abort` 连同先写的一行一起回滚，`Continue` 保留先写的一行 | 迁到交互派发 | 1491–1499、1537–1546；断言 1527、1607–1612 | 先写的一行改由新交互 `log_transfer` 写，断言行没有改；`Continue` 一处另断言这次派发没有错误。两组处置相同、理由除断言位置外相同，计 1 个判断。S10（中止的事务所写的被提交）使 1527 失败，S1、S3（失败的派发不回滚）使 1607 失败 |
| M6-31 | 播种钱包 | 1033–1042 | `ManagedRuntime::create_fact`（M-05 已改经测试支撑入口） | 各段的初始行 | 留在测试支撑入口 | 1079–1090 | (e) |
| M6-32 | A 段先加锁的事务把两行加一 | 925–948；断言 969–992、1087、1097 | `BusinessTransactionScope::update_fact` | 持有父行锁的事务先写完，等锁的派发随后读到 1，两行最后为 2 | 迁到交互派发 | 967–985；断言 1006–1029、1124、1134 | 新交互 `SetCounters` 不加锁、没有条件，写入载荷给的值；值仍由事务在加锁读之后算出。断言行没有改。S1 使 1008 失败；S5（事务的 `find_one` 不加锁）使等锁的派发报 `TransactionRetryExhausted` |
| M6-32 | 播种，与 C 段在另一个连接上改、删子行 | 792–817、1135–1146、1185–1208、1255–1262 | `Controller::create_fact`、`update_fact`、`delete_fact`（M-05 已改经测试支撑入口） | 初始数据；在预读与加锁之间改外键或删行，使被测的派发发现漂移 | 留在测试支撑入口 | 816–847、1172–1185、1224–1250、1299–1306 | (e)，这一条的定义同时包括播种与驱动，计 1 个判断：被测对象是派发发现漂移之后的重试，另一个连接只给出那一次变化 |

单元之外改动的声明与注释：

| 文件 | 声明 | 基线行 | 改动 |
|---|---|---|---|
| `src/pg_full_stack_transactions_e2e_test.mbt` | `build_full_stack_tx_schema` | 1–114 | 加交互 `observe_ref` |
| `src/runtime/external_process_coownership_guard_test.mbt` | 文件头注释 | 1–7 | 业务事务一项改写为「公开交互，单独与在业务事务里」 |
| `src/runtime/v21_row_lock_and_lock_records_test.mbt` | `build_row_locking_test_schema` | 1–56 | 加交互 `BumpUnlocked`。M6-22 也用这个 schema，它不派发这个交互 |
| `src/v21_related_record_lock_test.mbt` | `build_related_lock_test_schema` | 180–430 | 加交互 `SetCounters`。同一文件别的测试也用这个 schema，它们不派发这个交互 |

- **直写方法还在期间的缺口。** 本步的裁定使下表的规则失去测试。做法：把 `create_fact`、`update_fact`、`update_relation` 三个方法体里的规则逐条去掉（`evidence/cycle-54/lane-b-step3/m06/methods.json`，20 个变体），这 9 个单元在作用域上只调用过这三个直写方法。先在本步改写之后的测试上全量跑（`methods-end.txt`），没有测试失败的再在起点 `e84e3c0` 上跑（`methods-start.txt`）；起点上被抓到、本步之后没有的，就是本步失去的。

  | 方法 | 规则 | 变体 | 原来断言它的单元 |
  |---|---|---|---|
  | `update_fact` | 不能写计算、状态机与外部过程拥有的列，带了版本条件也不能 | DU1 | M6-20 |
  | `update_fact` | 计划驱动，不先读完整的旧记录 | DU7 | M6-27 |

  - 其余 18 个：7 个本步之后仍被抓到（DC2、DC3、DU2、DU3、DR1、DR2、DR3），靠的是还没有裁定的 M6-02、M6-03、M6-05、M6-06、M6-11；11 个在起点上就没有测试，与本步无关：`create_fact` 的派生列守卫（DC1），`update_fact` 对先前原子写的旧值合并（DU8），三个方法各自的写入报给审计（DC4、DU4、DR4）、记住密值（DC5、DU5、DR5）、报错时清洗密值（DC6、DU6、DR6）。
  - 不属于某个方法的两条没有列：`create_fact` 按自然键收敛（M6-18）在共用的 `insert_entity_row_in_tx` 里，S8 仍抓到它；事务提交或中止带走直写的行（M6-31）是事务的规则，S10 仍抓到它。
- **处置合计。** 20 组：迁到交互派发 8，留在测试支撑入口 12。没有随写面删除的。
- **判断数。** 按设计第 6 节「契约 3 C 类的判断数」（「同一单元里处置相同、理由除断言位置外逐字相同的组，合计 1 个判断」），每行 1：M6-09 计 3，M6-18 计 2，M6-20 计 3，M6-22 计 1，M6-23 计 2，M6-27 计 3，M6-30 计 2，M6-31 计 2，M6-32 计 2，合计 20。
- **随写面删除的状态（D-14）。** 没有：本步不删符号。
- **测试数。** 没有增减测试块。
- **反向还原（契约 3 B 类）。** `rev_compare.py` 与 `class_b.py` 把还原后的 7 个文件与基线逐段比，44 段差异都落在上面两张表的行范围里，输出 `evidence/cycle-54/lane-b-step3/m06/class-b.txt`。每一段都读过，没有与被删写面无关的改动。其中 10 段在单元之内、不在任何一组的行范围里，都是上表所说改写带来的：新交互的声明、登记与处理器（`src/pg_full_stack_transactions_e2e_test.mbt` 179，`src/v21_record_reader_and_policy_test.mbt` 243、258、325、745、775、952，`src/v21_related_record_lock_test.mbt` 890），与两处提到直写方法的注释（`src/filtered_views_cascade_test.mbt` 735，`src/runtime/v2_update_policy_pushdown_test.mbt` 397）。M6-23 的处理器在播种一组之前，与它落在同一批差异段里。

### M-06 第 (4) 步：业务事务作用域的第二批（第 54 圈 B 路）

本步不删除符号，产品代码不改；`BusinessTransactionScope` 的七个直写方法在第 (5) 步删除。

- **本步的 5 个单元。** M6-01、M6-05、M6-06、M6-07、M6-11，都整单元裁定完毕。
- **读的版本。** 原文读基线 `e225a67`，「基线行」是基线行号；「现在的位置」是 `ce96a67` 的行号，其后 `src/` 没有改动。
- **共用的依据。** (a)、(b)、(c)、(e) 沿用「M-05 第 (6) 步第二批」一节的定义。
- **事务内派发与直接写的不同。** 见第 (2) 步同名一条，表里不再重复。
- **变体。** `evidence/cycle-54/lane-b-step4/m06/variants.json` 的 U1–U7，结果 `variants.txt`；U3、U4 使 `src/computations` 的测试进程中止，盖住了别的结果，所以在 `variants-split.json` 里按文件再跑一次，结果 `variants-split.txt`。下表所说「使某行失败」的行号取自各变体的输出。

| 单元 | 文件 | 名字 | 基线行 |
|---|---|---|---|
| M6-01（C2-08） | `src/async_computations/async_freshness_and_orphan_test.mbt` | `run_c1_s5_orphan_parking_and_displacement` | 1160–2112 |
| M6-05（C2-12） | `src/computations/agg_differential_oracle_test.mbt` | `run_m01_agg_diff_oracle_seed` | 1975–2879 |
| M6-06（C2-17） | `src/computations/v21_ivm_auto_host_and_rsm_cas_test.mbt` | `run_v21_auto_create_host_matrix` | 355–881 |
| M6-07（C2-19） | `src/computations/v21_mealy_rsm_and_atomic_init_test.mbt` | `run_atomic_init_rules_case` | 659–1128 |
| M6-11（C2-28） | `src/merged_and_downstream_freeze_test.mbt` | `verify_d1_downstream_freeze_suite` | 493–885 |

裁定：

| 单元 | 组 | 基线行 | 涉及的写面 | 原断言表达的行为 | 处置 | 现在的位置 | 理由 |
|---|---|---|---|---|---|---|---|
| M6-01 | 外层事务中止，连同它删宿主一事一起回滚 | 1972–1994；断言 1995–1999 | `BusinessTransactionScope::delete_fact` | 事务里删了宿主，事务中止之后，异步任务仍挂在宿主上 | 迁到交互派发 | 2059–2091；断言 2092–2097 | 在事务里派发已有的 `delete_job`，原断言没有改。`catch _` 会把派发自己的失败也当成中止，所以另加断言 `bt_deleted`：中止之前事务里已读不到这一行。U1（中止的事务所写的被提交）使 2094 失败，U4（事务的 `find_one` 读事务之外）使 2092 失败 |
| M6-01 | 经直接写删宿主、删关系 | 1683–1715、1725–1744、1786–1805、2035–2068 | `Controller::delete_relation`、`delete_fact`（M-05 已改经测试支撑入口） | 删关系、删端点实体带走的关系、删宿主之后，任务断开或被删掉，迟到的交付被跳过 | 留在测试支撑入口 | 1750–1784、1795–1816、1862–1883、2139–2173 | (a)：被测对象是异步引擎对宿主删除的反应，入口只须把删除交给同一组异步钩子 |
| M6-01 | 播种，与驱动任务产生、换代、改挂的直接写 | 1486–1502、1579–1583、1618–1652、1718–1723、1750、1783、1808–1812、1869–1873、1973、2005–2025、2073 | `Controller::create_fact`、`update_fact`、`create_relation`、`update_relation`（M-05 已改经测试支撑入口） | 各段的宿主行，与使任务过期或改挂的那一次变化 | 留在测试支撑入口 | 1546–1566、1643–1649、1684–1719、1787–1794、1823–1825、1858–1860、1887–1895、1952–1960、2060–2062、2103–2129、2179–2181 | (e) |
| M6-05 | 一个事务里改关系、端点实体、另一个实体（第 14 种操作） | 2781–2800；断言在 `verify_step`，2844 | `BusinessTransactionScope::update_relation`、`update_fact` | 同一事务里三次写各自传播，提交后每个增量值都等于从头重算 | 迁到交互派发 | 2846–2866；断言 2910 | 三个新交互各写一次，在一个事务里依次派发，仍是每次写传播一次；重算一侧重放的操作没有改。U2（事务内派发的写不传播）、U3（派发成功后它的写被回滚）、U6（传播两次）都使对账失败，报错的步名就是这种操作 |
| M6-05 | 播种，与随机序列里的其余写 | 2186–2245 | `Controller` 的六个单行写方法（M-05 已改经测试支撑入口） | 随机一步写之后，每个增量值都等于从头重算 | 留在测试支撑入口 | 2243–2310 | (e) |
| M6-06 | 同一事务里为新分组建两行 | 777–812；断言 813–827 | `BusinessTransactionScope::create_fact` | 只建一个宿主，计数为 2，没有重复计 | 迁到交互派发 | 804–843；断言 844–858 | 新交互 `add_ac_mat_event` 照载荷建一行，在一个事务里派发两次，断言行没有改。U2、U3 使 851 失败（没有宿主），U6 使 852 失败（计数为 3） |
| M6-06 | 驱动宿主建立、复用、改组与不重建的直接写 | 631–645、658–672、714–728、744–748、830–840 | `Controller::create_fact`、`update_fact`、`delete_fact`（M-05 已改经测试支撑入口） | 连接键为空不建宿主；首行建宿主；同组复用；改组另建；宿主删后删来源行不重建 | 留在测试支撑入口 | 650–666、679–695、737–753、769–775、861–875 | (e) |
| M6-06 | 宿主缺必填列 | 855–880 | `Controller::create_fact`（M-05 已改经测试支撑入口） | 自动建宿主违反非空约束时，写入报存储错误，不吞掉 | 留在测试支撑入口 | 890–917 | (c) |
| M6-07 | 事务里单行与批量建行 | 998–1041；断言 1042–1047 | `BusinessTransactionScope::create_fact`、`create_facts_batch` | 行一建好，事务里就读得到初始状态与版本 0，单行与批量一样 | 迁到交互派发 | 1045–1072；断言 1073–1078 | 在事务里派发 C 段已有的 `CreateInitOrdersViaAction`，它单行建一行、批量建两行；建了哪些行由派发返回的变更给出，状态与版本仍由事务自己读。三条规则都还在，期望的次序随这个交互的行改为 `vip_review`、`manual_review`、`auto_approved`。U3、U4 使测试在 1057 行取这些行时中止（原生后端 SIGABRT；行号由 js 上单独跑一次得出） |
| M6-07 | 直接写单行与批量建行 | 898–957 | `Controller::create_fact`、`create_facts_batch`（M-05 已改经测试支撑入口） | 写入返回的行已带初始状态与版本 0，`fence` 仍为空 | 留在测试支撑入口 | 939–1004 | (a)：初始状态由建实体行的共用助手给出，入口只把行交回 |
| M6-07 | 直接写状态列、版本列被拒 | 1050–1087 | `Controller::create_fact`、`create_facts_batch`（M-05 已改经测试支撑入口） | 报 `DerivedFieldWriteForbidden`，单行与批量 | 留在测试支撑入口 | 1081–1122 | (b) |
| M6-07 | 自定义 `compute_value_name` 的宿主行，与 G 段的两个端点 | 1090–1109、1112–1119 | `Controller::create_fact`（M-05 已改经测试支撑入口） | 建行时不写状态，由全量计算给出；端点行只供建关系 | 留在测试支撑入口 | 1125–1146、1149–1154 | (e) |
| M6-07 | 直接建状态机所在的关系 | 1120–1127 | `Controller::create_relation`（M-05 已改经测试支撑入口） | 返回的关系已带初始状态与版本 0 | 留在测试支撑入口 | 1155–1164 | (a)：初始状态由建关系的共用助手 `insert_relation_link_in_tx` 给出，与建实体行的不是同一个 |
| M6-11 | 事务里改关系的 `rawScore` | 787–791；断言 795–807 | `BusinessTransactionScope::update_relation` | 关系的计算列与过滤关系上的全局计数随之更新，计算读得到上一个值 | 迁到交互派发 | 815–824；断言 828–841 | 在事务里派发已有的 `ApprovalFlow:approve`，断言行没有改，另断言派发没有错误。U2、U3 使 833 失败，U6 使 837 失败 |
| M6-11 | 事务里改关系的计算列被拒 | 768–786 | `BusinessTransactionScope::update_relation` | 报 `DerivedFieldWriteForbidden(Membership, effectiveScore)`，事务继续 | 迁到交互派发 | 792–814 | 新交互 `ApprovalFlow:overrideScore` 写这一列；事务改为 `Continue`，错误由派发结果给出，类别与字段的断言没有改。U5（处理器可以写关系的计算列）、U7（失败的派发丢掉错误的类别）使 814 的断言不成立；它在事务里，变体的输出只有事务包成的 `ActionFailed`，行号由在 814 放探针得出 |
| M6-11 | 直接改关系的计算列被拒 | 810–824 | `Controller::update_relation`（M-05 已改经测试支撑入口） | 同一错误 | 留在测试支撑入口 | 844–860 | (b) |
| M6-11 | 播种，与驱动关系计算和按时重算的行 | 722–731、827–840 | `Controller::create_fact`、`create_relation`（M-05 已改经测试支撑入口） | 新关系得到计算列的初值；时钟推进后任务过期 | 留在测试支撑入口 | 743–753、863–880 | (e) |

单元之外改动的声明与注释：

| 文件 | 声明 | 基线行 | 改动 |
|---|---|---|---|
| `src/computations/agg_differential_oracle_test.mbt` | `build_m01_differential_oracle_schema` | 920–1973 | 加交互 `DiffSetLinkWeight`、`DiffSetTagPrice`、`DiffSetCustActive`。只有 M6-05 用这个 schema |
| `src/computations/v21_mealy_rsm_and_atomic_init_test.mbt` | 文件头注释 | 1–17 | `BusinessTransactionScope` 一项改写为「单独与在业务事务里」 |

- **直写方法还在期间的缺口。** 做法：七个直写方法的方法体逐条去掉一条规则，60 个变体（`evidence/cycle-54/lane-b-step4/m06/methods.json`），在 `ce96a67` 与 M-06 开始之前的 `0ce7c06` 上各跑一次（`methods-end.txt`、`methods-0ce7c06.txt`），只跑调用这七个方法的测试文件：方法体只有它们执行得到（`run_methods.py`；文件由编译器的调用点给出）。`0ce7c06` 上被抓到、现在没有的有 11 个，下表 6 个是本步失去的，在本步起点 `a816f3d` 上还被抓到（`methods-a816f3d.txt`）；DU4、DU7 在第 (1) 步失去，DK8 在第 (2) 步，DU1、DU8 在第 (3) 步，都列在那一步的「缺口」。这些缺口照账本 N-130 (3) 处理，不补测试。

  | 方法 | 规则 | 变体 | 原来断言它的单元 |
  |---|---|---|---|
  | `create_fact` | 它的写引起计算 | DC2 | M6-06 |
  | `create_fact` | 建的行有状态机的初始状态 | DC8 | M6-07 |
  | `create_facts_batch` | 同上 | DB8 | M6-07 |
  | `update_fact` | 它的写引起计算 | DU2 | M6-05 |
  | `update_relation` | 同上 | DR2 | M6-05、M6-11 |
  | `update_relation` | 不能写归声明所有的列 | DR1 | M6-11 |
  | `create_fact` | 返回所建的行 | Cr | M6-07 |
  | `create_facts_batch` | 返回所建的各行 | Br | M6-07 |

  - 末两行由验收者找出（`evidence/cycle-54/lane-b-step4-acceptor/variants/methods-own.json`），第 (5) 步补登；本步的 60 个变体没有返回值这一类。第 (5) 步删除了这些方法，表中各行随之不再有对象。
  - 本步的编号与第 (3) 步的 `methods.json` 不同：那里的 DU7、DU8 是这里的 DU8、DU9。
  - 现在仍被抓到的 8 个：`create_facts_batch` 的写引起计算（DB2，靠 M6-28），与七个方法各自的写交给第 1 阶段与提交后的通知（DC3、DB3、DU3、DD3、DK3、DR3、DX3，靠 M6-02、M6-03、M6-28）。
  - 其余 41 个在 `0ce7c06` 上就没有测试抓到，与 M-06 的裁定无关。其中有派生列守卫五条（`create_fact`、`create_facts_batch`、`delete_fact`、`create_relation`、`delete_relation`）；连同 DU1、DR1，七条守卫现在都没有测试。
- **处置合计。** 17 组：迁到交互派发 6，留在测试支撑入口 11。没有随写面删除的。
- **判断数。** 按设计第 6 节「契约 3 C 类的判断数」，照字面计，每行 1：M6-01 计 3，M6-05 计 2，M6-06 计 3，M6-07 计 5，M6-11 计 4，合计 17。
- **随写面删除的状态（D-14）。** 没有：本步不删符号。
- **测试数。** 没有增减测试块。
- **反向还原（契约 3 B 类）。** `rev_compare.py` 与 `class_b.py` 把还原后的 5 个文件与基线逐段比，29 段差异都落在上面两张表的行范围里，输出 `evidence/cycle-54/lane-b-step4/m06/class-b.txt`。每一段都读过，没有与被删写面无关的改动。其中 5 段在单元之内、不在任何一组的行范围里，都是新交互的声明与处理器：`src/computations/agg_differential_oracle_test.mbt` 2010，`src/computations/v21_ivm_auto_host_and_rsm_cas_test.mbt` 623、627，`src/merged_and_downstream_freeze_test.mbt` 628、704。

### M-06 第 (5) 步：业务事务作用域的末批，与七个直写方法的删除（第 54 圈 B 路）

- **本步的 4 个单元。** M6-02、M6-03、M6-04、M6-28，都整单元裁定完毕；32 个单元至此全部裁定。
- **读的版本。** 原文读基线 `e225a67`，「基线行」是基线行号；「现在的位置」是 `31b49d1` 的行号。测试的改写与删除在同一个提交 `8adf0d1`。
- **共用的依据。** (a)、(d)、(e) 沿用「M-05 第 (6) 步第二批」一节的定义。
- **事务内派发与直接写的不同。** 见第 (2) 步同名一条，表里不再重复。
- **变体。** `evidence/cycle-54/lane-b-step5/variants/own.json` 与 `again.json`，结果 `own*.txt`、`again*.txt`。表里的行号出自它们的日志；S-1、S1、W8 三个另只对这两个文件在 js 上各跑一次得出行号（`evidence/cycle-54/lane-b-step5/variants/lines.txt`）。

| 单元 | 文件 | 名字 | 基线行 |
|---|---|---|---|
| M6-02（C2-10） | `src/async_computations/v21_bt_hooks_and_atomic_baseline_test.mbt` | `run_bt_direct_hooks_suite` | 194–504 |
| M6-03（C2-11） | `src/async_computations/v21_bt_hooks_and_atomic_baseline_test.mbt` | `run_bt_with_savepoint_suite` | 1079–1420 |
| M6-04 | `src/async_computations/v21_bt_hooks_and_atomic_baseline_test.mbt` | 测试块 `BusinessTransactionScope::with_savepoint truncates rolled-back direct writes, …` | 1422–1433 |
| M6-28（C2-58） | `src/v21_batch_create_and_facade_test.mbt` | `run_batch_create_full_stack` | 8–313 |

裁定：

| 单元 | 组 | 基线行 | 涉及的写面 | 原断言表达的行为 | 处置 | 现在的位置 | 理由 |
|---|---|---|---|---|---|---|---|
| M6-02 | 事务里的写触发 outbox、外部过程、定时器，与脱敏后的提交后通知 | 249–303；断言 305–364、368–377 | `BusinessTransactionScope::create_fact`、`update_fact`、`delete_fact`、`create_relation`、`update_relation`、`delete_relation` | 每种写各留下应有的 outbox、外部过程命令、超时与定时器各行，密值不出现在 outbox 与通知里 | 迁到交互派发 | 344–399；断言 401–460、468–486 | 四个新交互在一个事务里派发五次，每次写仍由同一组钩子处理，断言行没有改。另加两条：提交之前没有通知（397），通知里确有 `j_ep` 的行（468–476），否则密值一条对空的通知也成立。W8（第 1 阶段钩子返回的事件不再传播）使 411 失败 |
| M6-02 | 提交后通知的操作号等于事务名 | 366–367 | 同上六个 | 事务自己的写，提交后以事务名为操作号通知一次 | 随写面删除 | — | 只有直写的变更这样通知，它们没有了，事务名不再是任何通知的操作号。派发的通知用各自的事件号，改为断言这一点：462–467，五次派发、次序相同。T9（提交后的处理改用事务名作操作号）使 464 失败 |
| M6-02 | 与失败的派发混用 | 379–416；断言 418–447 | `BusinessTransactionScope::create_fact` | 失败的派发不留任何行，也不带走事务里已写下的 | 迁到交互派发 | 488–528；断言 530–559 | 先写下的那一行改为先派发一次，断言行没有改，另断言这次派发没有错误。S3（失败的派发写下的行留在事务里）使 530 失败 |
| M6-02 | 外层回滚 | 449–492；断言 493–503 | `BusinessTransactionScope::create_fact` | 事务报错之后，outbox、外部过程、定时器、通知都不多出一行 | 迁到交互派发 | 561–616；断言 617–628 | 两行改由派发建，断言行没有改。派发若自己失败，原断言也会成立，所以另断言报错之前事务里数得到这两行（618）。S10（中止的事务仍提交）使 619 失败 |
| M6-02 | 播种 `j_to_delete` | 235–243 | `Controller::create_fact`（M-05 已改经测试支撑入口） | 事务里要删的那一行 | 留在测试支撑入口 | 328–338 | (e) |
| M6-03 | 保存点之外与成功的保存点里的写 | 1233–1240、1312–1321；断言 1338–1340、1367–1368、1376–1378 | `BusinessTransactionScope::create_fact` | 两行与它们的外部过程命令都留下 | 迁到交互派发 | 1240–1241、1273–1276；断言 1285–1289、1316–1317、1325–1327 | 派发已有的 `CreateSpJob`。留下的写现在有派发结果与提交后处理，所以 1339–1340 的「0 条」改为恰好没有回滚的那几次：结果四条，处理器两次。S-2（回滚的保存点留下提交后处理）使 1286 失败，W11（成功的保存点被回滚）使 1317 失败 |
| M6-03 | 回滚的保存点里的写 | 1250–1274、1284–1288、1297–1310；断言 1338–1363、1369–1371、1384 | `BusinessTransactionScope::create_fact`、`update_fact` | 两行、一次派发都不留下，也没有 outbox、命令、定时器、提交后处理 | 迁到交互派发 | 1243–1271；断言 1285–1312、1318–1320、1333 | `CreateSpJob` 加可选的 `due_at`，带它就建有定时器的一行；改 `sp_a1` 由新交互 `SetSpNote` 做。断言行没有改。S-1（保存点失败时不回滚）使 1292 失败 |
| M6-03 | 回滚之后的更新取到的旧值与变更列 | 1323–1334；断言 1386–1419 | `BusinessTransactionScope::update_fact` | 回滚之后再更新两行，旧值是事务之前的，变更列只有 `note` | 迁到交互派发 | 1278–1281；断言 1335–1366 | 两次更新改由 `SetSpNote` 派发。注释里「restored baseline」的说法随基线快照删去；关于原子写的断言在 M-01 第 4 步已处置（那里的 B1–B3）。S-1 先停在 1292；把 1291–1333 的断言临时去掉之后，它使 1340 失败（多出一条旧更新的 outbox） |
| M6-03 | 播种两个账户 | 1210–1227 | `Controller::create_fact`（M-05 已改经测试支撑入口） | 要更新的两行 | 留在测试支撑入口 | 1213–1234 | (e) |
| M6-04 | 名字 | 1423 | — | 名字说「截去直写」「恢复基线快照」 | 改名（D-14） | 1370 | 现名 `BusinessTransactionScope::with_savepoint drops the writes, deferred dispatches, and notifications of a rolled-back savepoint (SQLite + PostgreSQL)`，说的是现在断言的内容 |
| M6-28 | 空批 | 154–156 | `Controller::create_facts_batch`（M-05 已改经测试支撑入口） | 空数组不报错，返回空数组 | 留在测试支撑入口 | 164–168 | (a)：入口对空数组与原方法一样直接返回 |
| M6-28 | 批量建两行 | 158–199 | 同上 | 返回两行，计数、合计、outbox、围栏、定时器一次到位 | 留在测试支撑入口 | 170–213 | (a)：被测对象是批量写引起的传播，入口与处理器用同一个批量助手 |
| M6-28 | 事务里批量建行 | 220–231；断言 262–276 | `BusinessTransactionScope::create_facts_batch` | 提交之后计数、合计、outbox、定时器都含这一行 | 迁到交互派发 | 234–248；断言 282–296 | 新交互 `ImportTaskRow` 的处理器用 `ActionWriteContext::create_facts_batch` 写一行，仍是批量写。断言行没有改。S1（成功的派发被回滚）使 288 失败 |
| M6-28 | 回滚的保存点里批量建行 | 232–258；断言 262–276 | 同上 | 回滚的那一批不留行、不改计数、不留 outbox 与定时器 | 迁到交互派发 | 249–278；断言 282–296 | 在保存点里派发同一个交互，之后报错。断言行没有改：多出一行时计数、合计与 8、3 两个总数都会变。S-1 使 288 失败（计数是 3，不是 2） |
| M6-28 | 违反 `CheckConstraint` 的一批 | 278–312 | `Controller::create_facts_batch`（M-05 已改经测试支撑入口） | 报 `CheckConstraintViolation`，整批不留 | 留在测试支撑入口 | 298–334 | (d) |
| M6-28 | 播种两个桶 | 143–152 | 同上 | 计数与合计的宿主行 | 留在测试支撑入口 | 151–162 | (e) |

单元之外改动的声明与注释：

| 文件 | 声明 | 基线行 | 改动 |
|---|---|---|---|
| `src/async_computations/v21_bt_hooks_and_atomic_baseline_test.mbt` | `build_bt_direct_hooks_schema` | 70–192 | 加交互 `BtCreateJob`、`BtRelabelJob`、`BtDeleteJob`、`BtTagAndUntagJob`。只有 M6-02 用这个 schema |
| `src/async_computations/v21_bt_hooks_and_atomic_baseline_test.mbt` | 测试块 `BusinessTransactionScope direct writes trigger …` | 1435–1448 | M6-02 的外壳，改名为 `BusinessTransactionScope::dispatch triggers Outbox/ExternalProcess/ScheduledTrigger with SAVEPOINT isolation (SQLite + PostgreSQL)` |
| `src/v21_batch_create_and_facade_test.mbt` | 文件头注释 | 1–6 | `BusinessTransactionScope` 一项改写为「单独与在业务事务里派发」 |
| `src/now_ms_default_insert_paths_test.mbt` | `nmd_phase1_run`（M6-16，第 (2) 步已裁定） | 1014–1014 | 只加一条断言：第 1 阶段一波里计算写下的行，也在派发的结果里。原有断言没有动，裁定不变 |

- 另加两个辅助函数 `sp_job_ctx`、`sp_note_ctx`，只供 M6-03 造派发的载荷。
- 夹具里的 `direct` 字样（`run_bt_direct_hooks_suite`、`BtDirectJob`、`bt_direct_all` 等）没有改：它们是标识，不出现在测试名里，改了会使每一行都与基线不同。
- **处置合计。** 16 组：迁到交互派发 8，留在测试支撑入口 6，随写面删除 1，改名 1。
- **判断数。** 照字面计，每行 1：M6-02 计 5，M6-03 计 4，M6-04 计 1，M6-28 计 6，合计 16。比第 (4) 步提案的 15 多 1：M6-28 的空批与批量建行，理由各有一句只属于自己，分开计。
- **随写面删除的状态（D-14）。** 作用域的私有字段 `direct_events`、`tx_baseline_snapshots`、`tx_started_at_ms`；`clone_tx_baseline_snapshots`、`restore_tx_baseline_snapshots`；`Scheduler::propagate_with_insert_clock`；`ComputationContext` 的私有字段 `insert_clock_ms` 与 `Controller::run_phase1_hooks_and_propagate_once` 的同名参数。随之不再有的规则：提交时为直写再走一次第 1 阶段；直写的行与它们引起的行，`NowMs` 取事务开始的时刻。后一条的测试在第 (2) 步随 M6-13 删除。
- **随写面删除的测试。** 断言一条，即表中 M6-02 第二行。测试块没有减少。
- **直写方法失去测试的规则。** 各步「缺口」里的行随方法一起没有了，不再是缺口。
- **测试数。** 裁定与删除不增减测试块；两个新文件各加 2 块（见「新增测试文件」），native 与 js 各增 4。没有减少。
- **反向还原（契约 3 B 类）。** `rev_compare.py` 与 `class_b.py` 把还原后的 3 个文件与基线逐段比，共 100 段。本步裁定的两个文件 61 段，其中 46 段落在本步各表的行范围里，输出 `evidence/cycle-54/lane-b-step5/class-b.txt`、`rev-compare.txt`。另 15 段由前面的里程碑登记：`run_atomic_baseline_suite` 4 段（基线 890–1076，M-01 第 4 步 W2-A），`run_batch_260_benchmark` 11 段（基线 347–445，C2-59，M-05 第 (6) 步首批）。第三个文件 `src/now_ms_default_insert_paths_test.mbt` 39 段，本步只加了基线 1014 处的一条断言；其余由第 (1)、(2) 步与 M-05 登记，基线 365 一段在第 (2) 步验收的 `evidence/cycle-54/lane-b-acceptor/class-b/class-b.txt` 里已经同样列为不在表中，不是本步带来的。本步的 46 段都读过，没有与被删写面无关的改动。其中 8 段在单元之内或 schema 里、不在任何一组的行范围里，都是新交互的声明、登记与处理器：`src/async_computations/v21_bt_hooks_and_atomic_baseline_test.mbt` 230、1113、1117、1168、1191，`src/v21_batch_create_and_facade_test.mbt` 103、108、140。M6-03 的差异里还含 M-01 第 4 步 B1–B3 已删的原子写（1241、1276、1289、1394、1402）。


### M-06 返工：通知擦除钩子的两个方法对应用关闭（账本 N-180，第 55 圈 B 路）

`Controller::notify_pii_erasure_hooks_with_context_in_tx` 要传内核能力（`@kernel.Cap`），应用造不出；`Controller::notify_pii_erasure_hooks_in_tx` 删去。原来直接调用它们的两个测试改经 `Controller::erase_subject`。

| 文件与测试 | 原来断言的 | 现在 |
|---|---|---|
| `src/facade_test.mbt`，`@axiom root facade re-exports complete v2 Open Schema, …` | 通知一次，返回的合计为 1；钩子被调用 1 次 | `erase_subject` 的报告里 `hook_rows_erased` 为 1；钩子被调用 1 次。交给钩子的上下文照旧用 `@axiom` 的构造函数造一次，只核对再导出 |
| `src/runtime/v2_runtime_contracts_test.mbt`，`two-phase non-reentrant RuntimeHook, …` | 一个事务里通知两次（`Erase` 与 `Pseudonymize`），合计各为 5；两个钩子各被调用 2 次，收到的主体与方式 | 两次 `erase_subject`，`hook_rows_erased` 各为 5；调用次数、主体与方式的断言没有动。两次现在各在自己的事务里，原来没有断言它们在同一个事务里 |

两个测试里的钩子都只实现 `on_erase_subject`，所以旧钩子也会被调到这一条由它们断言。钩子收到的快照与大对象，这两个测试原来没有断言；由 `src/facade_test.mbt` 的 `FacadeContextAwarePiiHook` 与 `src/runtime/v21_erase_subject_compliance_test.mbt` 经 `erase_subject` 断言，没有动。没有一条断言因此去掉。

### 第 56 圈：断言由决定改写的既有单元（复评 c56，契约 3 规则 R3、R4）

这 12 个单元属第二类。10 个的断言文字与基线不同（R4-12 还调用过被删除的 `notify_pii_erasure_hooks_in_tx`）；另两个是辅助单元，查什么（R4-04）或请求什么（R4-11）随决定变了。旧断言与新断言的全文在所引的小节；这里补行范围与处置，每组断言一行。行号是基线 `e225a67` 的。

| 编号 | 文件 | 单元 | 基线行 | 断言组 | 处置 | 理由 | 决定 | 全文所在 |
|---|---|---|---|---|---|---|---|---|
| R4-01 | `src/async_computations/async_hygiene_compat_test.mbt` | `run_c3_z3_coexistence_contract` | 588–813 | 钩子收到定义自报的标签 | 随写面删除 | 自报的标签不再作 id；同一单元改为断言声明的 id | N-66 (4)(b)、N-102 (1) | M-04 第 (6b) 步第二部分：断言 |
| R4-02 | `src/async_computations/scheduled_trigger_test.mbt` | `run_c02_bug_m02_04_related_entity_dispatch_suite` | 3341–3631 | 没有写进度 | 迁到保留的入口 | 直接查表，断言没有这一行；比「没有值或空值」严；进度自 0152786 起不写在字典里，这条在基线上已恒为真 | N-102 (4) | 同上 |
| R4-03 | `src/async_computations/scheduled_trigger_test.mbt` | `run_c02_bug_m02_05_external_cancel_no_resurrection_suite` | 3704–3981 | 没有写进度 | 迁到保留的入口 | 同 R4-02 | N-102 (4) | 同上 |
| R4-04 | `src/computations/scoped_sequence_host_boundary_test.mbt` | `r1_assert_clean_seq_dict_keys` | 152–181 | 序列留下的键都是计数器键 | 迁到保留的入口 | 键由编码函数解出，取全部框架键，另要求至少一条计数器键；比原来严 | D-19 (c)、N-98 (5) | M-04 第 (6b) 步第一部分 |
| R4-05 | `src/computations/v2_sequence_range_and_realtime_timer_test.mbt` | `verify_m032_scoped_sequence_range_suite` | 291–1030 | 溢出、各标量类型、上界 | 迁到保留的入口 | 改在 `SrMisc` 上声明的序列预留，断言的内容不变 | D-19 (d)、N-99 (2) | M-04 第 (6b) 步第二部分：断言 |
| R4-05 | `src/computations/v2_sequence_range_and_realtime_timer_test.mbt` | `verify_m032_scoped_sequence_range_suite` | 291–1030 | 没有声明的序列也能预留，含空作用域一组 | 随写面删除 | 预留只收声明的序列，schema 不收空作用域的声明；改为断言未声明的被拒、不留计数器行 | D-19 (d) | 同上 |
| R4-06 | `src/facade_test.mbt` | `@axiom root facade re-exports …` | 926–1185 | 通知擦除钩子一次，合计 1 | 迁到保留的入口 | `Controller::erase_subject`；合计与次数的断言照旧 | N-180 | M-06 返工 |
| R4-07 | `src/runtime/runtime_test.mbt` | `ComputationSourceMap Kahn sort …` | 1169–1479 | 次序里是自报的 id | 随写面删除 | 次序的断言留在同一单元，名字是声明的 id | N-66 (4)(b)、N-102 (1) | M-04 第 (6b) 步第二部分：断言 |
| R4-08 | `src/runtime/runtime_test.mbt` | `plan_incremental 4 branches …` | 1480–1770 | 钩子写的状态的值与条数 | 迁到保留的入口 | 同一条状态经编码出的键读，值与条数不变 | D-19 | M-04 第 (6b) 步第二部分：上下文 |
| R4-09 | `src/runtime/setup_hook_and_hard_delete_test.mbt` | `SetupAcceptanceHook, SetupMode, …` | 250–335 | 计算图的节点数是 1 | 迁到保留的入口 | 经 `Controller::build_source_map` 读，数不变；从返回的调度器读图已收回，不再断言 `initialize_scheduler_only` 的返回值 | N-235 (3) | 第 55 圈：内核的表映射与计算图收回 |
| R4-10 | `src/runtime/v2_properties_and_routing_test.mbt` | `ComputationRegistry 6 new factory keys …` | 1127–1361 | 直接登记的计算保有自取的 id | 随写面删除 | 改为断言声明的 id；它取代工厂由 Lookup 的工厂 0 次、其余各 1 次断言，不变 | N-66 (4)(b)、N-102 (1) | M-04 第 (6b) 步第二部分：断言 |
| R4-11 | `src/runtime/v2_runtime_contracts_test.mbt` | `V2JobFenceTrackerHandle::compute_incremental` | 461–497 | 全局目标的计算给别的记录的行排定时器（辅助单元，由 R4-12 断言） | 随写面删除 | 宿主只能是目标的行；改用 `host_id=None` 加名字 | D-19 (b)、N-101 | 同上 |
| R4-12 | `src/runtime/v2_runtime_contracts_test.mbt` | `two-phase non-reentrant RuntimeHook, …` | 1628–1883 | 钩子收到的定时器请求 | 随写面删除 | 同 R4-11；请求仍逐字段比较 | D-19 (b)、N-101 | 同上 |
| R4-12 | `src/runtime/v2_runtime_contracts_test.mbt` | `two-phase non-reentrant RuntimeHook, …` | 1628–1883 | 擦除钩子的合计、次数、主体与方式 | 迁到保留的入口 | `Controller::erase_subject`；断言的值照旧，两次各在自己的事务里 | N-180 | M-06 返工 |

## 可执行文档

设计契约 3「可执行文档」一条：对被关闭符号的调用改为语义等价的公开入口，不写铸造能力；与基线的差异只落在被改写的调用表达式所在的行，断言行不变。

### M-03 第 (2) 步

| 基线行 | 旧表达式 | 新表达式 |
|---|---|---|
| `README.mbt.md:314` | `ctrl.storage.find(db, "Asset")` | `ctrl.find_records("Asset")` |
| `README.mbt.md:322` | `ctrl.storage.find(db, "CatalogEntry")` | `ctrl.find_records("CatalogEntry")` |

- 该测试块里的 `ctrl` 由 `@axiom.Controller::new(schema, db, …)` 构造（`README.mbt.md:204`–`:206`），所以控制器持有的 driver 就是 `db`。`Controller::find_records`（`src/runtime/controller.mbt:5090`）的方法体是 `self.storage.find(self.driver, entity_name, …)`，其余参数取默认值，错误包成 `RuntimeError::Storage`。
- 编译器没有报出 README 里本步符号的其它调用。与基线的差异见 `evidence/cycle-27/gate/05-reverse-compare.txt` 的「README.mbt.md」一段，只有这两行。

### M-05 第 (5) 步

README 的 6 个单元是第二类单元（上文「M-05 第 (1a) 步：直写单元的划分（第二类 66 个）」），按第二类的三种处置逐组裁定，见上文「M-05 第 (5) 步：README 六个单元迁到交互派发」。它们的改写不是本节「改为语义等价的公开入口、断言行不变」的情形。本节 M-03 第 (2) 步的两行仍是与基线相同的改写。

### 第 55 圈：说明文字

文档一步改了 `README.mbt.md` 的三行说明文字（基线行号；提交 `4487c29c`、`94b9d261`、`40eb91b3`）。都不在代码块里，断言与代码没有动。

| 基线行 | 改动 |
|---|---|
| 16、27 | 不再说声明的 schema「不可变」：编译之后当作只读，内核用的就是交给它的那个 `Schema`，不是副本 |
| 1207 | 可以给出 `id` 的写入，去掉应用已经没有的 `Controller::create_fact` 与 `ERStorage::create*` |

## 新增测试文件

本节末尾四个小节说的是既有文件，按各自写明的归第一类或第二类。

| 文件 | 服务的对象 | 内容 |
|---|---|---|
| `src/async_computations/atomic_baseline_dispatch_in_business_transaction_test.mbt` | 契约 3 的 C 类（W2-A 的 A1–A5 迁入处）；台账 `docs/escaped-defects/2026-12-20-atomic-writes-outside-interactions-skip-derived-guard.md` 与 `…-skip-downstream-propagation.md` 的删除型修复不再留下以被删写面为对象的测试 | 一个测试块，在 SQLite 与 PostgreSQL（`@driver.with_isolated_pg_db`）上各运行一次。判别对照：临时去掉 `ActionWriteContext::update_fact` 里把原子写基线并入更新事件的调用，该测试在 native 与 js 上都失败于第 277 行（`Some(275) != Some(200)`），还原后通过（`evidence/cycle-5/03-new-test-discrimination.txt`） |
| `src/storage/external_blob_read_test.mbt` | 设计 D-16「签名」第 1、2、5 条与 D-20 (ii) 的语义；台账 `docs/escaped-defects/2026-12-21-read-external-blob-by-descriptor.md`（`tier: capability`） | 一个测试块，在 SQLite 与 PostgreSQL（`@driver.with_isolated_pg_db`）上各运行一次：存储引擎自建存储、创建时自己卸载的文本列与字节列载荷，经 `ERStorage::read_external_blob` 读回的字节等于原值，也等于所持存储对同一 URI 的 `get`；存储里没有的 URI 报 `NotFound(uri)`；未绑定存储报 `NotFound` 且读取后仍未绑定；存储的 `get` 报错时包成 `Store`，错误原样带出。判别对照：读入口少返回一个字节、读取时绑定存储、把存储错误报成 `NotFound` 三个变体，各在本测试的对应断言上失败，还原后通过（`evidence/cycle-28/lane-a/03-read-entry-test-discrimination.txt`） |
| `src/runtime/external_blob_read_test.mbt` | 设计 D-16「签名」第 4、5 条与 D-20 (iii)；台账同上 | 一个测试块，在 SQLite 与 PostgreSQL 上各运行一次：控制器不传存储（由内核自建、应用不持有引用），派发的交互建行时卸载载荷，`Controller::read_external_blob` 读回的字节等于原值，也等于内核所持存储对同一 URI 的 `get`；setup 钩子参数里拿到的 `ERStorage` 读到同样的字节；存储里没有的 URI 报 `NotFound(uri)`。判别对照：同上文件中「少返回一个字节」的变体使本测试在第 124 行失败（同一证据文件） |
| `src/runtime/test_writer_test.mbt` | 设计 D-07（测试支撑入口与被删除的入口同名同参）、任务文件 P-5 (b)「与被删除的入口一致」；契约 1 B (5) 的测试支撑例外行 HX-132–HX-139 | 一个测试块，在 SQLite 内存库上运行。经 `Controller::test_writer` 取得写入器，7 个写方法各调用一次，断言行数、更新后的值、关系属性 `weight` 的建与改、两种删除。另断言对派生字段 `review_count` 的直写仍报 `DerivedFieldWriteForbidden(entity="Post", field="review_count")`，且行数不变。判别对照有三个变体：`update_fact` 转发空补丁、`delete_relation` 对调两端、`create_relation` 丢掉 `properties`。它们在 native 与 js 上分别失败于第 57、87、74 行，还原后通过（`evidence/cycle-38/lane-a/discrimination.txt`）。M-05 第 (5) 步把被删方法体搬入 `TestWriter` 之后，三个变体改施加在搬入后的方法体上重跑一次，失败位置与还原后的结果相同（`evidence/cycle-40/lane-a/discrimination.txt`）；测试名里的「forwards」已不合搬入后的事实，测试文件本步未改 |
| `src/runtime/computation_owner_pinning_test.mbt` | 设计 D-11 (ii)：工厂构造的 handle 的属主由声明推出并钉住；契约 1 A 类第 (5) 段的后四条；台账 `docs/escaped-defects/2026-12-22-computation-owner-from-handle-self-report.md`（`tier: full`） | 五个测试块，SQLite 内存库，只用公开入口（`Controller::new`、`register_custom_computation_factory`、`setup`、`ComputationRegistry::build_handle_from_binding`），不播种数据：工厂为绑定在 `Shadow` 上的 Custom 计算返回自报常量目标 `Acct` 的 handle，`setup` 失败且 `Acct` 0 行；handle 第一次报声明目标、之后报 `Acct`，`Acct` 0 行；内核持有的属主在应用改动它与 handle 共享的属性数组、以及 `target()` 交出的数组之后不变；工厂往收到的声明目标里加一列并自报加宽的目标，被拒绝，声明不变；对照：如实报告的 handle 写入 `Shadow` 1 行。判别：在修复前的 `85b5b54` 上 4 个攻击测试失败于目标断言，对照通过（`evidence/cycle-41/lane-a/01-red-native.txt`、`01-red-js.txt`），在 `7186421` 上全部通过（`03-green-*.txt`） |
| `src/runtime/computation_owner_scope_wbtest.mbt` | 设计 D-11 (iii)：`with_owner_scope` 保存属主的副本；台账同上 | 一个白盒测试块（`with_owner_scope` 是私有函数），SQLite 内存库：在事务里建上下文、以一个 `Properties` 目标进入属主作用域，再往调用方的数组里加一列，上下文的属主仍是 `properties:Acct.[name]`。判别：在 `85b5b54` 上失败于目标断言（`[name,note]`），在 `7186421` 上通过（同上） |
| `src/async_computations/async_declared_target_test.mbt` | 设计 D-12：异步计算的定义必须对应 schema 里带 `async_config` 的计算绑定；契约 1 A 类第 (6) 段的两条；台账 `docs/escaped-defects/2026-12-22-async-definition-target-not-checked-against-schema.md`（`tier: full`） | 四个测试块，SQLite 内存库，只用公开入口（`Controller::new`、`AsyncComputationEngine::new`、`register`、`attach`、`list_tasks`、`complete_task_as_worker`、`handle_async_return`、`Controller::setup`、`find_records`、`resolved_handles`），不播种数据。前三个是红测试：自选目标（没有任何计算绑定的 `Acct`）的定义挂接后 `setup` 失败、`Acct` 0 行，经上下文写与经 `SyncEntityRecords` 各一个；从未挂接的引擎以同名、同任务表、目标自选的定义应用另一个引擎创建并完成的任务时报错、`Acct` 0 行（同一测试里挂接的如实定义 `setup` 成功、建出 1 个任务，是正对照）。第四个是正对照：注册定义之后应用加长自己的属性数组，`setup` 仍成功，解析出的目标仍是 `properties:Acct.[name]`。红证明：前三个在 `c8edb4e` 上 `red [test-failure]`、在 `1b09462` 上 `green`（`evidence/cycle-42/lane-a/01-red-*.txt`、`04-green-*.txt`）；判别：变体 M1、M2、M5（`05-mutations.txt`）。 |
| `src/runtime/computation_handle_id_pinning_test.mbt` | 设计 D-11 (ii) 与 D-12 的「与工厂一路同样钉住」：调度器经包装读到的 `id()` 是解析时读到的值；第 41 圈验收记录「不阻塞的记录」第 1 条 | 四个测试块，SQLite 内存库，不运行 `setup`，不播种数据。handle 第一次被问 `id()` 时报一个值、之后报另一个值；经 `Controller::register_declared_computation`（schema 在目标上声明了异步绑定）与经 `register_custom_computation_binding_factory`（同一目标上的非异步绑定）各一个，断言 `Controller::resolved_handles()` 给出的 handle 两次 `id()` 都是解析时读到的值；第三个断言按声明注册到只有非异步绑定的目标时，解析报 `RuntimeError::Unsupported`。第四个（提交 `4f36b1c` 补）：按声明注册的 handle 自报 `Properties(Shadow,[name])`，数组由它自己持有，解析之后加长，解析出的 handle 的目标仍是 `properties:Shadow.[name]`。用到本步新增的公开入口，不是红测试；判别：变体 M3、M4、M6、M7（`evidence/cycle-42/lane-a/05-mutations.txt`）。 |
| `src/runtime/record_patch_hard_deletion_declared_test.mbt` | 设计 D-13 (i)：记录补丁里的硬删除属性不再豁免；台账 `docs/escaped-defects/2026-12-22-record-patch-hard-deletion-without-declaration.md`（`tier: full`） | 三个测试块，SQLite 内存库，只用公开入口（`Controller::new`、`register_custom_computation_factory`、`setup`、`TestWriter::create_fact` / `create_relation`、`find_records` / `find_relations`）。一个 Custom 计算在第二次 `setup` 的全量计算里返回只含 `_isDeleted_ = true` 的补丁：声明在 `Property(Acct, note)` 上时 `setup` 失败、`Acct` 仍 1 行；声明在关系属性 `Property(OwnerTask, note)` 上时同样失败、关系仍 1 行；正对照的目标是 `Properties(Acct, [note, _isDeleted_])`，`setup` 成功、`Acct` 0 行。判别：修复前的提交 `ea8c3ce` 上前两个失败于 `(false, 0) != (true, 1)`，对照通过（`evidence/cycle-43/lane-a/01-red-d13-*.txt`）；去掉经补丁的硬删除时对照失败（`07-mutations.txt` D13-b） |
| `src/async_computations/async_task_table_collision_test.mbt` | 账本 N-57 (1)（A1）：异步任务表名不得等于同库实体表、关系连接表或框架表的物理名，在任何 DDL 之前拒绝，两库相同；台账 `docs/escaped-defects/2026-12-22-async-task-table-name-collides-with-another-table.md`（`tier: full`） | 五个测试块。撞事实实体 `Tk` 的表名：SQLite 与 PostgreSQL（`@driver.with_isolated_pg_db`）各一个，`attach`+`setup`、`invalidate_unapplied_tasks`、`cleanup_async_tasks`、`handle_async_return` 四步都报 `AsyncError::InvalidConfiguration`，`Tk` 的三行（`pending`、`done`、`success`）不动；撞关系连接表、五个框架表、PostgreSQL 的 id 序列名、迁移的临时表名 `__axiom_shadow_Tk` 与大小写变体 `tk` 各名都被拒（SQLite）；`attach` 之后注册的撞名定义由 `setup` 拒绝，库里只有实体表与框架表、没有任务表（`setup` 在调用钩子之前已建实体表与框架表）；默认名的正对照两库都接受、行不动。判别：`ea8c3ce` 上前四个之中三个失败、对照通过，第五个单独运行失败（`01-red-a1-*.txt`）；id 序列与临时表两例对 `52e6566` 失败（`13-red-a1-sequence-shadow-*.txt`）；A1 的 14 个变体中的 10 个由本文件抓到（`07-mutations.txt`） |
| `src/migration/async_task_table_collision_migration_wbtest.mbt` | 同上，迁移引擎一侧（第 43 圈工作者在同类普查中查出：迁移按 schema 的异步绑定取同一个名字建表与执行失效 `DELETE`） | 白盒（用同包测试的 `exec_test_build_decisions`），三个测试块。从无异步计算的 schema 迁到 `Shadow.tag` 的任务表名为 `Tk` 的 schema：SQLite 与 PostgreSQL 都报 `MigrationError::Runtime(Unsupported)`，`Tk` 三行不动；`setup(install)` 与 `create_migration_baseline` 对这样的 schema 都被拒且库里没有建出任何表（SQLite）；默认名的正对照两库都接受、行不动。判别：只有引擎一侧修复的 `321fac5` 上两个失败（SQLite 上 `migrate` 接受并删掉 2 行，PostgreSQL 上建索引时报驱动错误；`setup(install)` 接受并建出全部表），对照通过（`01-red-a1-migration-route-*.txt`）；去掉三个入口的任一检查都被抓到（`07-mutations.txt` A1-j、k、l） |
| `src/migration/async_task_table_migration_names_wbtest.mbt` | 同上：异步包按值列出迁移引擎的四个表名（迁移包依赖异步包），本测试防止两处漂移 | 白盒（迁移包的两个表名常量与临时表前缀是私有的），一个测试块，SQLite 内存库：以迁移包的四个表名常量与临时表前缀加 `Tk` 各作任务表名，`attach`+`setup` 都报 `AsyncError::InvalidConfiguration`。判别：`ea8c3ce` 上失败（`01-red-a1-migration-*.txt`，当时只有四个表名）；从异步包的名单里去掉这四个名字、或不查临时表前缀时失败（`07-mutations.txt` A1-d、A1-n） |
| `src/async_task_table_late_registration_test.mbt` | 第 43 圈 A 路验收卡片 1（M-04 第 (5a) 步返工，第 45 圈）：定义在 `attach` 之后注册、其后不经 `on_setup` 时，引擎的生命周期钩子与只取 driver 的方法同样不得对同名的别的表执行语句，两库相同；账本 N-60 (2)、N-61 (2)(3)；台账 `docs/escaped-defects/2026-12-22-async-task-table-name-collides-with-another-table.md`（`tier: full`） | 根包黑盒（同步 `Count` 计算要用 `@computations` 的内建注册表，异步包的测试不导入它），八个测试块，只用公开入口与 `TestWriter`。撞事实实体 `Tk` 的七条路径（`setup` 之后注册：经 `attach`；引擎先挂接另一个 schema 的控制器、再在 `setup` 之后挂接本控制器；在 `attach` 与跳过初始化的 `setup` 之间注册：`setup_with_mode(Attach)`、`SetupAcceptanceHook` 答 `SkipInit`、答 `Handled`；id 等于同步计算 `hst_count`；id 等于异步计算 `prop:Hst.summary`），SQLite 与 PostgreSQL 各一个块，触发钩子的写（删宿主或建宿主）被拒、`Tk` 三行不动；正对照用预先建好的任务表 `TkTasks`，两库一个块；只取 driver 的三个方法撞名时两库都被拒、不撞名时照常（两个块）；按控制器的三个方法按传入控制器的表准入，为另一个库执行之后在原库上照旧接受（SQLite）；一个引擎挂接两个控制器，每个钩子按自己控制器的表准入（SQLite）；从未挂接的引擎拒绝只取 driver 的三个方法（两库）。第 45 圈按 N-61 (2) 改过一次：原来的两条路径「只经 `register_async_hook` 登记」「`setup` 之前只经 `register_async_hook`」不再能编译（引擎不再是生命周期钩子），换成「先挂接另一个 schema 的控制器」一路；第六个块的期望由在原库上 `refused` 改为 `accepted`；新增后两个块。判别：`40ff5e7` 上（改动之前的六个块）6 个测试 5 个失败（`evidence/cycle-45/lane-a/01-red-*.txt`、`01-red-native-values.txt`）；`e86b4ba` 上 8 个测试 2 个失败（`13-red-late-registration-*.txt`）；返工的 17 个变体各被抓到（`04-mutations.txt`）。第 46 圈（M-04 第 (5a) 步第三次提交，D-12 A1 的钉住；账本 N-67）改过一次，块数仍是八个，定义与操作都没有改：(1) schema 一侧——`Hst.summary` 的绑定的 `async_config` 加 `orphan_policy=DeleteOnHostDelete`，与 `attach` 之前注册的定义 `own` 相同；只取 driver 的两个块与「第二个 schema」一块的 schema 加一条 `Hst.name` 上的异步绑定（`ltr_late_binding`），声明晚注册的定义，这些块的期望不变；(2) `ltr_outcome` 多分出两种结果：报错不含任务表名而说「目标上没有异步绑定」时为 `not declared`，说「配置与绑定的 `async_config` 不同」时为 `declared differently`；(3) 第三、第七两个块的期望由被接受改为按钉住被拒，第三块改名，见本节末尾「M-04 第 (5a) 步第三次提交：晚注册文件改期望的两个块」。撞 `Tk` 的各块仍因撞名被拒（撞名在钉住之前）。判别：`04e0447` 上 8 个测试 2 个失败，即这两块（`evidence/cycle-46/lane-a/red/4-late-registration.*.txt`）；变体见 `evidence/cycle-46/lane-a/mutations.txt` |
| `src/migration/async_task_table_retired_name_migration_wbtest.mbt` | 账本 N-61 (1)：迁移按上一份 `_MigrationManifest_` 记下的任务表名执行失效 `DELETE`，旧名字等于新 schema 的表时不得执行（只读调查 `9cc6a16` 的 (e1)(e2)）；台账同上 | 白盒（用同包测试的 `exec_test_build_decisions` 与 `async_task_table_collision_migration_wbtest.mbt` 的 `migration_collision_schema`、`migration_collision_outcome`、`migration_collision_rows`、`migration_collision_seeded_rows`，那个文件不改），三个测试块。(e1)：`MigrationEngine::setup(install)` 加挂接异步引擎的 `Controller::setup` 建出任务表 `Tk` 并放入三条任务，迁到去掉异步计算、新增实体 `Tk` 的 schema；(e2)：不挂引擎的 `Controller::setup` 加公开的 `build_migration_manifest`、`save_migration_manifest` 记下把 `Tk` 同时记为实体表与任务表的 manifest，迁到去掉异步计算的 schema；两库都报 `MigrationError::Runtime(Unsupported)`、`Tk` 的行不动。正对照：(e1) 起始状态迁到新实体名为 `Tk2` 的 schema，两库都照常清掉 `Tk` 的 `pending`、`success`。判别：`e86b4ba` 上 3 个测试 2 个失败（`evidence/cycle-45/lane-a/13-red-retired-name-*.txt`），变体 M-a、M-b 被抓到（`04-mutations.txt`） |
| `src/async_task_table_name_key_test.mbt` | 设计 D-12 A1 与第 6 节 M-04「(5a) 第三次提交要成立的结果」第一、二组：一处比较键（PostgreSQL 截断到 63 字节、SQLite 不分 ASCII 大小写），同库两个异步计算的任务表不得是同一张表；第 45 圈 A 路验收卡片 2；台账 `docs/escaped-defects/2026-12-22-async-task-table-name-collides-with-another-table.md`（`tier: full`） | 根包黑盒，七个测试块，只用公开入口与 `TestWriter`，SQLite 内存库与 PostgreSQL（`@driver.with_isolated_pg_db`）。(1) 实体物理名 63 字节、任务表名是它加 `_late`（68 字节）：`attach` 之前注册加 `setup`、`setup` 之后注册加删除宿主、`invalidate_unapplied_tasks`、`list_tasks` 四条路径两库都被拒，实体三行不动。(2) 实体物理名 62 字节、任务表名是它加一个两字节字符（定义没有绑定，因为 schema 的 `task_record_name` 只能是 ASCII 标识符）：同样四条路径被拒。(3) 正对照：63 字节、不是别的表的任务表名照常使用。(4) 同一引擎的 `register`：任务表名相同、只差大小写、前 63 字节相同的第二个定义被拒，63 字节内不同的被接受。(5)(6) 两个目标声明同一任务表名、只差大小写、前 63 字节相同：两个引擎在 `attach` 之前注册与 `setup` 之后注册两种时序下都在任何语句之前被拒，表里的任务不被删。(7) 正对照：两个不同的任务表照常使用。不调用新增的 `table_name_key`，所以能原样放到修复前的树上。判别：`04e0447` 上 7 个测试 5 个失败、两个正对照通过（`evidence/cycle-46/lane-a/red/1-name-key.*.txt`，单个测试 `1a`–`1c`）；变体 K-1–K-6、T-1、T-2、O-1、O-2（`evidence/cycle-46/lane-a/mutations.txt`） |
| `src/async_task_table_pin_test.mbt` | 设计 D-12 A1 与第 6 节 M-04 (5a) 第三组：引擎对任务表执行任何语句之前，schema 在定义的目标上要有异步绑定且 `async_config` 与定义的 `config` 相等；账本 N-67 (4)、N-69；台账同上 | 根包黑盒，七个测试块。定义 id 取内建 Custom handle 的 id `Hst.note`，这样三个钩子都能到达。十条路径：`on_setup`、`on_sync_output_produced`、`on_async_scheduled`、`on_mutations_propagated`、`invalidate_unapplied_tasks`、`handle_async_return`、`cleanup_async_tasks`、`list_tasks`、`find_task`、`complete_task_as_worker`（`attach` 不执行语句、不钉住，没有它的变体，N-69）。(1) 正对照：定义与绑定相等，十条路径照常执行，两库。(2)(3)(4) 目标上没有异步绑定、绑定的任务表名不同、只有 `orphan_policy` 不同：十条路径都被拒，任务表的行不动，两库。(5) `freshness_strategy`、`max_retries`、`timeout_ms`、`retention_ms` 各一个字段不同时十条路径被拒（SQLite）。(6) 同一目标两个定义的八种形态（见台账「同一目标上的两个定义」）。(7) 引擎挂接两个控制器时，只取 driver 的三个方法要求每个控制器的 schema 都声明该定义。判别：`04e0447` 上 7 个测试 6 个失败、正对照通过（`red/3-pin.*.txt`）；变体 P-0–P-14 各被本文件抓到（`mutations.txt`） |
| `src/async_task_table_declared_late_registration_test.mbt` | 账本 N-67 第 2 点：`async_task_table_late_registration_test.mbt` 第三、第七两块原先承担的正对照（准入不过度拒绝）用「有绑定且与绑定相等」的晚注册定义重新立起；同时是设计 (5a) 第三组要求的「与绑定配置相等的定义」对照 | 根包黑盒，三个测试块，沿用晚注册文件的夹具函数（同包测试共享）。晚注册定义指向 `Hst.note`（schema 在它上面声明相等的异步绑定，操作不写这一列），id 为 `Hst.note`。(1) 正对照：任务表 `TkTasks`，七条路径（与晚注册文件相同的七条）都被接受，引擎的语句作用在 `TkTasks` 上，`Tk` 三行不动，两库。(2) 同样的定义任务表为实体表 `Tk`：七条路径都因撞名被拒，两库。(3) 一个引擎挂接两个控制器：A 上删除宿主照常清掉任务，B 上被拒、`Tk` 不动，SQLite 与 PostgreSQL。判别：不是红测试，`04e0447` 上 3/3 通过（`red/5-declared-late-registration-control.*.txt`），证明有绑定且相等的定义在修复前后都被接受；变体 O-2（准入不查撞名）使它的两个块失败（`mutations.txt`） |
| `src/migration/async_task_table_between_migration_wbtest.mbt` | 设计 D-12 A1 与第 6 节 M-04 (5a) 第一、二组的迁移一侧：迁移引擎按同一比较键检查；两个目标的任务表不得是同一张表；上一份 manifest 的任务表不得被新 schema 给了别的目标；台账同上 | 白盒（用同包测试的 `exec_test_build_decisions` 等），六个测试块。(1) 迁到 `Shadow.tag` 与 `Shadow.memo` 任务表名相同、只差大小写、前 63 字节相同的 schema：两库都报 `MigrationError::Runtime(Unsupported)`。(2) `setup(install)` 与 `create_migration_baseline` 对这样的 schema 被拒，库里没有建出任何表（SQLite）。(3) 任务表名超过 63 字节、前 63 字节是实体表：两库被拒，实体三行不动。(4) 正对照：两个不同的任务表，两库接受。(5) 上一份 manifest 把 `Shared` 记为 `Shadow.tag` 的任务表，新 schema 把它给 `Shadow.memo`（同名、只差大小写）或两个目标对调：两库被拒，`Shared` 的三条任务不动。(6) 正对照：同一目标保留自己的任务表、或旧任务表无人接手，两库接受。判别：`04e0447` 上 6 个测试 4 个失败、两个正对照通过（`red/2-between-migration.*.txt`，单个测试 `2a`、`2b`）；变体 K-1、K-2、K-4、K-7、K-8、T-3–T-5（`mutations.txt`；T-3a 只去掉两处重复拒绝中的一处，行为不变，按预期不被抓到） |
| `src/async_task_table_target_identity_test.mbt` | 设计 D-12 A1「钉住」（复评 c46：推出的量只依赖目标的身份）与第 6 节 M-04「(5a) 第四次提交要成立的结果」的引擎一侧；第 46 圈 A 路验收卡片 3；台账同上 | 根包黑盒，八个测试块，每块在 SQLite 与 PostgreSQL（`@driver.with_isolated_pg_db`）上各运行一次。schema：实体 `Acct`（`name`、`note`），`Properties(Acct, [name, note])` 上一条异步 Custom 计算，不给任务表名。(1) 定义的列写成 `[note, name]`：引擎用声明的 `_AsyncTask_Acct_name_note`，`_AsyncTask_Acct_note_name` 不存在。(2) 列写成 `[name, note, name]`：同样用声明的表。(3) 两种列序各一个定义：同一引擎里第二个 `register` 被拒；两个引擎各持一种时共用声明的表，表里两条待办任务。(4) `ByComputationGlobal` 的新鲜度键在定义颠倒、声明颠倒时都是 `Acct.[name,note]`。(5) 带显式任务表名 `PpTasks` 时新鲜度键同样。(6) 声明写成 `[note, name]`、定义逐字相同：任务表是 `_AsyncTask_Acct_name_note`。(7) schema 同时声明 `Properties(Acct, [note, name])` 与 `Acct_name.note`（规范化后默认任务表相同）：`attach` 按「另一个计算的任务表」拒绝，没有建表。(8) 对照：定义与声明同序；带显式 `task_record_name` 而列序不同。判别：`da4a842` 上 8 个测试 7 个失败、对照通过，native 与 js（`evidence/cycle-48/lane-a/red/1-engine.*.txt`，单个测试 `1a`–`1g`、对照 `1z`）；步提交 `7b1c270` 上 8/8（`green/1-engine.*.txt`）；变体 I-1–I-5、I-8（`evidence/cycle-48/lane-a/mutations.txt`） |
| `src/migration/async_task_table_target_identity_migration_wbtest.mbt` | 同上，迁移一侧与「清单一致」一组；账本 N-75（列名长度不同的形态并入这一组） | 白盒（用同包测试的 `between_migrate`、`between_statuses`、`migration_collision_outcome`，并读 `_MigrationManifest_` 记下的任务表名），六个测试块，每块两库。schema：`Acct`（`name`、`note`、`nb`、`other`）与 `Shadow.tag` 上的异步计算；先装不含 `Properties` 计算的 schema，再迁到声明它的 schema（迁移按绑定建表并写清单），挂引擎、放入 `pending` 与 `success` 各一条任务，再做被测的迁移。(1) 定义列序颠倒或重复一列，迁移加上 `Acct_note.name` 的异步计算：任务留着。(2) 声明 `[note, name]`、定义逐字相同：迁移建的表、引擎用的表、清单记的名字都是 `_AsyncTask_Acct_name_note`；删掉该计算的迁移清掉这张表的两条任务，`Shadow.tag` 的任务不动。(3) 声明 `[name, nb]`（列名长度不同）：三处都是 `_AsyncTask_Acct_name_nb`，删除迁移同样只清这一张。(4) `Properties(Acct, [note, name])` 与 `Acct_name.note` 同时声明：`setup(install)`、`create_migration_baseline`、`migrate` 都被拒，库里没有建出表。(5) 先有 `Properties` 一个、再迁到加上 `Acct_name.note` 的 schema：被拒，任务留着。(6) 对照：声明与定义都按 `[name, note]`，加上 `Acct_note.name` 的迁移之后任务留着，删掉该计算的迁移之后任务被清。判别：`da4a842` 上 6 个测试 5 个失败、对照通过，native 与 js（`red/2-migration.*.txt`，单个测试 `2a`–`2e`、对照 `2z`）；步提交上 6/6（`green/2-migration.*.txt`）；变体 I-1、I-2、I-4–I-8（`mutations.txt`） |
| `src/computation_write_events_test.mbt` | 设计 D-13 (iii) 的 (I1)(I3)(I5) 与 (I4) 的框架代写、抛错两条；契约 1 A 类第 (9) 段的模块之内对应；账本 N-80 的 Q3、Q5；台账 `docs/escaped-defects/2026-12-22-propagation-trusts-events-returned-by-computations.md`（`tier: full`） | 根包黑盒，三十一个测试块，只用公开入口与 `TestWriter`，每块在 SQLite 内存库与 PostgreSQL（`@driver.with_isolated_pg_db`）上各运行一次并比较同一个期望（失败的写一块第 55 圈改了期望，见「第 55 圈：一次写整个生效或一行不留」）。覆盖：写后返回 `Skip`、`Value`、`RecordPatch`、`AsyncScheduled`、`FullRecomputeFallback`；求宿主时写（两种 kind）；两处 `on_async_scheduled` 钩子写；异步 `compute` 与 `async_return` 的各结果；写后改动出参与返回记录（含关系内部）；改动输入事件（六种回调）；`result_ids_json`；定时触发与外部过程的超时。观察量是派生聚合、`_Outbox_` 行、`_ScheduledTrigger_` 行与钩子收到的事件。在 `b3fda4d` 上三十一块全部失败于目标断言，步提交上全过，native 与 js（`evidence/cycle-50/lane-a/red/`、`green/`） |
| `src/migration/computation_write_events_migration_wbtest.mbt` | 同上，迁移重算一侧 | 白盒（用同包测试的 `exec_test_build_decisions`），两个测试块，各两库：DataTrack `Transform` 的回调经上下文删去派生行后返回空，迁移 diff 要点名这两行、没有批准则拒绝。在 `b3fda4d` 上两块失败（diff 为空），步提交上通过 |
| `src/computation_write_events_batch_test.mbt` | 设计 D-13 (iii) (I2)(I5) 的批量方法；账本 N-80 的 Q2 | 根包黑盒，三个测试块，各两库，沿用 `computation_write_events_test.mbt` 的夹具：批量方法写后返回 `true`、写后返回 `false`、不写返回 `false`。断言传播的事件、下游计数与 `on_sync_output_produced` 的通知。用到新签名，在 `b3fda4d` 上编译不过，不作红测试 |
| `src/computation_batch_notification_test.mbt` | 账本 N-80 的 Q2「内建计算的通知须与现状逐条相同」 | 根包黑盒，一个测试块，两库：一次写入四条明细，内建 `Count`、`Summation` 走批量路径，断言通知与传播的逐条次序。只用步前已有的签名：在 `b3fda4d` 与步提交上都通过，期望相同（对照，不是红测试） |
| `src/computation_input_event_handle_test.mbt` | 设计 D-13 (iii) 的 (I3)，按账本 N-80 的 Q3 含输入事件 | 根包黑盒，五个测试块，各两库：应用直接实现 `ComputationHandle` 的计算在 `plan_incremental`、`resolve_target_ids`（两种 kind）、`compute_incremental`、`apply_event` 里改动收到的事件，被传播的事件不变。`computation_write_events_test.mbt` 的同类测试走内建 handle 的回调，那里另有一份副本，看不见调度器这一份（变体 W11 在补这个文件之前没有被抓到）。在 `b3fda4d` 上五块全部失败，native 与 js |
| `src/computation_write_order_test.mbt` | 设计 D-13 (iii) 的 (I1)「按写入次序」 | 根包黑盒，两个测试块，各两库：计算先经上下文写一列，再返回 `Value` 或 `RecordPatch`，断言被传播的两次更新按这个次序。在 `b3fda4d` 上两块都失败，native 与 js（变体 W20 在补这个文件之前没有被抓到） |
| `src/computation_callback_event_copy_test.mbt` | 设计 D-13 (iii) 的 (I3)，按账本 N-80 的 Q3 含输入事件 | 根包黑盒，六个测试块，各两库：自定义计算（两种 kind）、全局字典、状态机、记录状态机、事件 `Transform` 各一块。每次回调先记下收到的事件是否原样，再改动它；断言同一计算的后一次回调（含另一个宿主的）读到的仍是原样。在 `b3fda4d` 上六块全部失败，native 与 js |
| `src/runtime/computation_recorded_events_wbtest.mbt` | 设计 D-13 (iii) (I3) 的深拷贝（含关系内部、嵌套记录）与 (I4) 的记账规则 | 白盒（`detached_event` 与上下文的构造函数是私有的），两个测试块，SQLite 内存库：副本与原件不共享可变部分；同一本账由 `with_owner_scope` 共用、取走即清空、`for_runtime_hook` 的上下文不记账。判别见 `evidence/cycle-50/lane-a/mutations.txt` 的 W13、W15、W16、W17 |
| `src/async_computations/async_target_key_identity_wbtest.mbt` | 设计 D-12 A1「普查与验收的停止条件」复评 c48 的全称检查（第 48 圈卡片 4） | 白盒（`admission_refusal` 与 `resolve_freshness_key` 是私有的），两个测试块，SQLite 内存库只用来构造控制器：`mulberry32` 种子 48，20,000 个生成的目标加 18 个固定写法。第一块：准入放行当且仅当恰有一条异步绑定在同一目标上，引擎持有的任务表名与新鲜度键等于那条绑定推出的，放行不少于 1,000 个；第二块：键相等当且仅当目标相同。在 `7b1c270` 与 `648c0d3` 上两块都失败，native 与 js |
| `src/async_task_table_target_key_test.mbt` | 设计 D-12 A1「普查与验收的停止条件」（第 48 圈卡片 4）的端到端一半 | 根包黑盒，五个测试块，各两库，只经公开入口；包装的 driver 记下全部语句。定义把声明的两列、三列中的几列写成一列时 `setup` 拒绝，显式任务表名时 `attach` 拒绝，都没有一条语句提到任务表、没有建出任务表；在 `7b1c270` 与 `648c0d3` 上三块都失败，native 与 js。两块对照在修复前后都通过：定义与声明同列；第 48 圈验收者的 R7 探针改作的一块（声明不按字典序时，绑定一侧的任务表名也取列的集合；五个文件里只有它抓到变体 R7） |
| `src/migration/async_task_table_target_key_migration_wbtest.mbt` | 设计 D-12 A1「普查与验收的停止条件」（第 48 圈卡片 4）的迁移一半 | 白盒（复用本包测试的 `between_migrate`、`between_statuses`、`tidm_def`），两个测试块，各两库：迁移建出声明的任务表并写入两条任务，挂上把声明的列写成一列的定义后被拒、没有第二张任务表，删掉计算的迁移清空声明的那张表。在 `7b1c270` 与 `648c0d3` 上失败，native 与 js；对照（定义与声明同列）在修复前后都通过 |
| `src/runtime/computation_target_key_test.mbt` | 设计 D-11 (ii)、D-12 的按声明注册，与直接注册的覆盖判断（卡片 4） | 包级黑盒，三个测试块，SQLite，复用 `OwnerProbeHandle`：handle 报告把声明的列写成一列的目标时，工厂构造的与按声明注册的都在 `setup` 被拒，直接注册的不顶掉声明的计算；换序与重复的写法照旧视为同一目标。在 `7b1c270` 与 `648c0d3` 上三块都失败，native 与 js |
| `src/core/binding_target_key_test.mbt` | 设计 D-12 A1「钉住」的「键是身份的单射编码」 | 包级黑盒，三个测试块，native、js 与 wasm-gc：标识符组成的目标的键与绑定的默认 id 逐字节固定（修复前后都通过）；重复的列不改变键；名字含分隔符、转义符与空名的几组目标各有自己的键（后两块在 `7b1c270` 与 `648c0d3` 上失败）。五个文件的判别见 `evidence/cycle-51/lane-a/mutations.txt` |
| `src/computation_write_authorization_test.mbt` | 设计 D-19 的 P2、D-11 (iii)、契约 1 A 类第 (8) 段的模块之内一半；台账 `docs/escaped-defects/2026-12-22-computation-writes-columns-and-hosts-it-does-not-own.md`（`tier: full`） | 根包黑盒，49 个测试块，各两库，只经公开入口：每种写请求的越出与合法写入各成一块（对照见 `evidence/cycle-51/lane-a2/proposal.md` 第 4 节），另有异步两条路、应用输出时的错误归属、拒绝之后计算继续。在 `9174d67` 上 26 块失败，native 与 js；另 23 块是对照 |
| `src/runtime/write_authorization_wbtest.mbt` | 设计 D-19：规则放行当且仅当声明允许，且放行之后实际写入都在允许集内（账本 N-84 (5)） | 白盒（写方法的上下文构造函数带能力参数，规则用例直接调用），七个测试块，SQLite 内存库。第一块穷举：schema 里每条绑定的目标与没有目标（17 个）× 12 个写方法的 13 种写法 × 每个记录 × 列的取法，19,652 个请求，放行 193 个，对照手写的允许表与库的前后快照。其余：字典（第 13 个写方法）与围栏、上下文持有属主的副本、拒绝时报出的记录与列、授权之后再给请求或交回的补丁加列、与别的记录共用一张表的记录 |
| `src/runtime/computation_declared_target_pinning_test.mbt` | 设计 D-11 (ii)：钉住的是声明的值，不是 handle 报告的写法（账本 N-85 (5)） | 包级黑盒，四个测试块，复用 `ctk_schema`、`ctk_handle`：工厂构造的、按声明注册的 handle 重复或换序报告声明的列时，留下的是声明的列；状态机报告的列集去重后留下，报告不归它的列或别的记录时被拒 |
| `src/core/accepts_manual_value_test.mbt` | 设计 D-19 里手工序列列的一条（账本 N-85 (6)） | 包级黑盒，两个测试块，native、js 与 wasm-gc：只有声明了 `allow_manual_value` 的 `ScopedSequence` 独占的列为真；同一列另有属主时为假 |
| `src/migration/computation_output_window_migration_wbtest.mbt` | 设计 D-13 (iii) (I1)：迁移应用计算输出之前先传播它经上下文写入的事件（第 50 圈验收记录「不阻塞的记录」要的补充，账本 N-84 (4)） | 白盒，两个测试块。产品代码在第 (5b) 步已满足，两块在 `9174d67` 上也通过；判别见 `evidence/cycle-51/lane-a2/mutations.txt` 的 G1–G3 |
| `src/computation_callback_old_record_test.mbt` | 设计 D-13 (iii) (I3)：回调拿到的事件的 `old_record` 也是副本（同上） | 根包黑盒，一个测试块。在 `9174d67` 上也通过；判别见同一文件的 G4 |
| `src/internal_state_key_test.mbt` | 设计 D-19「内部状态键的命名空间」(c)；台账 `docs/escaped-defects/2026-12-22-internal-state-keys-of-two-computations-meet.md`（`tier: full`） | 根包黑盒，十二个测试块，各两库，只经公开入口与 `TestWriter`。三块：`avg` 与 `avg:b`、`global` 与 `global:dict_c` 在子键含分隔符的宿主上三轮写入都得到正确的平均值，与普通 id 的对照。八块：九个键族各存一条旧格式的状态，用没有调用过 `setup` 的控制器写入，要被拒绝、报错写明旧格式与升级、库不变。一块对照：`__axiom_ep_settled__` 不算旧格式。在 `c81230d` 上失败 10 块，两块对照通过，native 与 js |
| `src/migration/internal_state_key_wbtest.mbt` | 同上，迁移一侧，与 (d) 的播种 | 白盒（用同包测试的 `exec_test_build_decisions` 等），八个测试块，各两库：重算不碰别的计算的状态；旧格式存在时，重算（自己的行、分不清属于谁的行）、序列播种 `Max` 与 `Replace`、布尔计数的整句 SQL、状态机改名都被拒，库不变；整句 SQL 写出的键与计算读的键相同，宿主 id 含分隔符、转义符、通配符与 NUL。前六块在 `c81230d` 上全部失败；后两块随修复提交 |
| `src/storage/internal_state_key_test.mbt` | 同上，性质一侧 | 包级黑盒，九个测试块：编码可逆、命名空间互不为前缀（约一百个文本两两组合，全部键族与子键形状）；不合规范的写法不被当作键；SQL 拼出的键等于编码函数的输出；字典表的每种按键访问 × 每种子键形状，旧格式的行存在时都被拒、不留下任何行，新行同时存在时也是；清除只清指定属主的指定键族。用到新接口，在 `c81230d` 上编译不过，不作红测试；判别见 `evidence/cycle-52/lane-a/mutations.txt` |
| `src/internal_state_key_joined_test.mbt` | 设计 D-19 同一条 (c)；台账同 `src/internal_state_key_test.mbt` | 根包黑盒，三个测试块，各两库：连接的逐条状态、整数列背后的精确和、投影的键状态以旧格式存着时，下一次改动被拒，库不变。与上面第一个文件合起来，十二个键族各有一条派发的场景。在 `c81230d` 上三块都失败，native 与 js（`evidence/cycle-52/lane-a/red/joined-c81230d.txt`） |
| `src/core/scoped_sequence_name_owner_test.mbt` | 设计 D-19 同一条 (d) 第一点；台账 `docs/escaped-defects/2026-12-22-sequence-name-declared-twice-compiles.md`（`tier: full`） | 包级黑盒，三个测试块，native、js 与 wasm-gc：同一个序列名由两条绑定、绑定与属性、两个属性声明时，`Schema::compile` 与 `Schema::new` 都拒绝；对照是名字不同与声明在合并实体上的一条。前两块在 `c81230d` 上失败 |
| `src/computation_state_scope_test.mbt` | 设计 D-19「内部状态键的命名空间」(a)(b)(d)；台账 `docs/escaped-defects/2026-12-22-computation-reaches-state-of-another.md`（`tier: full`） | 根包黑盒，八个测试块，各两库。一个计算经上下文的每个方法去读、改、锁别的计算的状态；没有计算在运行的钩子做同样的事；报别的 id 的 handle 的状态存在声明的 id 下；三个区间预留入口只收与声明相等的序列，写之前拒绝；应用自己造的序列 handle；两个计算的定时器不相遇；排定、取消别人的定时器或宿主在别的记录上。以上七块在 `3a14500` 上全部失败，native 与 js。第八块是应用的计算用自选名字存状态的正对照，随修复提交 |
| `src/runtime/state_authorization_wbtest.mbt` | 同上，P2 的状态与定时器两种请求 | 白盒，三个测试块：每种属主（没有计算、六种目标、声明序列的计算）× 每种子键 × 每个上下文方法，做到或被拒与规则写明的允许集逐项相同，做到的只改自己命名空间里的那一行；定时器的每种属主 × 有无宿主；存状态与定时器的两张框架表不是计算能碰的记录，`__axiom_` 开头的键不能当字典项读写 |
| `src/computation_timer_test.mbt` | 同上 (b)；N-99 (5)、N-101 | 根包黑盒，四个测试块，各两库：全局目标的两个有名字的定时器到期都触发，载荷各是各的，取消一个另一个照常；宿主行不在、或 id 属于别的记录时跳过，五种目标；旧格式的触发器使同一宿主上的排定与取消被拒，到期报错、进死信；引擎只收运行中的计算自己的请求 |
| `src/storage/computation_timer_key_test.mbt` | 同上 | 包级黑盒，四个测试块：触发键单射，没有名字与空名字不同，不合规范的写法不被当作键，SQL 的旧格式条件与解码一致 |
| `src/runtime/computation_taken_id_test.mbt` | 同上 (b)；N-66 (4)、N-99 (4) | 包级黑盒，两个测试块：没有声明的 handle 不能用任何声明的 id 或另一个 handle 的 id，`setup` 与不经 `setup` 的派发都拒绝，没有写任何行，两库。在 `3a14500` 上失败 |
| `src/async_definition_name_test.mbt` | 同上 (b)；N-99 (3) | 根包黑盒，一个测试块，两库：三个引擎里标签相同、或标签等于别的绑定 id 的定义，排定、完成、作废、清理各归各的；报错带声明的 id。在 `3a14500` 上失败于 `DuplicateComputation`：那时标签就是 id |
| `src/declared_column_owner_test.mbt` | 设计 D-11 (iv)、D-13 (iii) (I1)；台账 `docs/escaped-defects/2026-12-22-one-column-has-two-declared-owners.md`（`tier: full`） | 根包黑盒，五个测试块：两条计算经不同的记录名拥有同一列（合并、视图、嵌套、重叠与不相交的视图）；关系、外部过程、定时触发、状态机参与时；由计算拥有的关系的外键列；`KeyedProjection` 与 `auto_create_host` 的键列。接受的情形经派发核对值。在 `bccb5bb` 上四块都失败，native 与 js；触发器与状态机在视图上的两种情形是修复之后补的；第五块（键写在 `Min`、`Max`、`LatestBy` 的规格里，关系带自己的列）在 `4c084f2` 补上，核对的是已经成立的行为，没有先红 |
| `src/core/reserved_dictionary_name_test.mbt` | 账本 N-103 (4)；台账 `docs/escaped-defects/2026-12-22-reserved-dictionary-name-compiles.md`（`tier: full`） | 包级黑盒，一个测试块，native、js 与 wasm-gc。在 `02816a1` 上失败 |
| `src/settled_sequence_value_test.mbt` | 设计 D-13 (iii) (I1)；台账 `docs/escaped-defects/2026-12-22-computation-changes-a-settled-sequence-number.md`（`tier: full`） | 根包黑盒，三个测试块，各两库：实体、关系、`Transform`。在 `707f145` 上都失败，native 与 js。`Transform` 一块的两行期望在 `f037f72` 里由「被拒」收紧为「算作计算 `te` 的失败」 |
| `src/global_value_events_test.mbt` | 账本 N-80 (6)；台账 `docs/escaped-defects/2026-12-22-global-value-written-through-context-does-not-propagate.md`（`tier: full`） | 根包黑盒，两个测试块，各两库：同步 7 种、异步 6 种写法。在 `c093e66` 上都失败，native 与 js |
| `src/output_attribution_test.mbt` | 设计 D-19「拒绝归属到谁」；台账 `docs/escaped-defects/2026-12-22-refused-output-blames-the-writer-of-the-fact.md`（`tier: full`） | 根包黑盒，七个测试块，各两库：六条途径 × 实体与关系 × 建行、改行、换端、`setup`。在 `ac33ea2` 上失败六块，合法输出的对照通过，native 与 js；换端与 `setup` 两块是修复之后补的 |
| `src/async_invalidation_scope_test.mbt` | 账本 N-93；台账 `docs/escaped-defects/2026-12-22-async-invalidation-deletes-tasks-of-other-rows.md`（`tier: full`） | 根包黑盒，三个测试块，各两库：目标的种类 × 两个入口 × 两种范围。在 `609b339` 上失败两块，「全部」的对照通过，native 与 js |
| `src/migration/recompute_write_authorization_wbtest.mbt` | 设计 D-19、D-13 (i)，账本 N-62 (7)、N-63 (2)(3)、N-66 (1)–(3)；台账 `docs/escaped-defects/2026-12-22-migration-writes-what-a-computation-does-not-own.md`（`tier: full`） | 包内白盒，九个测试块，各两库，整体与分批：交回的补丁、状态机映射、没有 handle 的重建、逐个写声明的拒绝，与各自的对照。在 `afe1f0c` 上失败两块，对照通过，native 与 js；逐个写声明的一块随修复 `5791194` 写成；handle 报出别的列的一块（`e13b432`）与运行时才要删的一块（`78f75ad`）因变体 W11、W12、H05 补写，没有先红 |
| `src/migration/hard_delete_output_wbtest.mbt` | 账本 N-105 (2)；台账 `docs/escaped-defects/2026-12-22-migration-sets-is-deleted-without-deleting.md`（`tier: full`） | 包内白盒，两个测试块，各两库，整体与分批：目标带 `_isDeleted_` 时删行，列给审批的与真正删的一致。在 `7c46de1` 上都失败，native 与 js |
| `src/migration/computation_replaced_wbtest.mbt` | 账本 N-105 (1)、N-106；台账 `docs/escaped-defects/2026-12-22-migration-hands-on-state-of-an-earlier-target.md`、`…-migration-makes-rows-of-a-replaced-computation-again.md`（都是 `tier: full`） | 包内白盒，十一个测试块，各两库：换目标的计算从空状态开始；换 id、换来源的 `Transform` 不重复产出行；没有记下的行失败关闭与两步的走法；对照。在 `248dadb` 上失败七块，在 `c8616c4` 上失败两块，native 与 js |
| `src/foreign_key_column_owner_test.mbt` | 设计 D-11 (iv)，账本 N-108；台账 `docs/escaped-defects/2026-12-22-one-column-has-two-declared-owners.md`（`tier: full`） | 根包黑盒，两个测试块。只编译的一块：同一张表的每两个记录上各放一条以外键存储的关系与一个属性，乘以两方由谁拥有、基数、声明次序，三种结果（接受、两个属主、同一记录重名）逐格核对。写入的一块两库：属性的值不因建连接而变，或编译拒绝并点名那一列。在 `e4c7f07` 上都失败，native 与 js；`same_merged` 一行的期望列名在修复提交 `d296914` 里由输入的名字改为合并实体的名字（报错点的是先撞上的那个名字）。第 54 圈（账本 N-118 (4)，w14）：第一块的属主多一种 `fence`，即外部过程以这个属性为围栏；984 格变为 1148 格，原有的格不变 |
| `src/foreign_key_host_rows_test.mbt` | 账本 N-110、N-111；台账 `docs/escaped-defects/2026-12-23-foreign-key-hosts-taken-from-other-inputs.md`（`tier: full`） | 根包黑盒，三个测试块，各两库：删连接、删记录、换连接时别的输入的行不变，自己的行照旧处置。在 `24fd530` 上都失败，native 与 js；「离开视图」的几行是修复提交 `42549df` 里补的。第 54 圈（账本 N-118 (4)，w01）：多两种情形，`Lk` 声明在视图的视图上，外键由事实占列与依赖级联 |
| `src/migration/takeover_merged_input_wbtest.mbt` | 账本 N-111；台账同上 | 包内白盒，一个测试块，两库：计算接手实体或关系时，列给审批的行等于迁移真正改动的行。在 `001696e` 上失败，native 与 js |
| `src/migration/takeover_nested_merged_entity_wbtest.mbt` | 账本 N-118 (4)，w19 | 包内白盒，一个测试块，两库，外键在来源与在目标各一次：计算接手声明在两层合并的实体上的关系时，列给审批的行是每个输入里有连接的行，等于迁移真正改动的行。写成时就通过；判别由变体证明（`evidence/cycle-54/lane-b-step3/gaps/`），下同 |
| `src/link_target_membership_test.mbt` | 账本 N-118 (4)，w05 | 根包黑盒，一个测试块，两库：关系的一端声明为视图或合并实体的一个输入时，连到视图之外、别的输入的行被拒，报错点名那一行、那一端与声明的实体，不留连接；三种基数 × 两端，各有接受的对照 |
| `src/runtime/business_transaction_known_secrets_test.mbt` | 台账 `docs/escaped-defects/2026-12-23-secret-values-known-in-a-business-transaction.md`（`tier: full`） | runtime 包黑盒，两个测试块，SQLite 与 PostgreSQL 各一：机密值的 16 种来历 × 4 种错误出口，加准入条件自己、审计回调、`after_commit`、`post_commit`、保留清理的报错，都已脱敏；另核对只读 `Get` 的 `after_dispatch` 返回值。在 `dfa9e17` 上都失败，native 与 js。它取代 `dfa9e17` 里的 `business_transaction_read_secrets_test.mbt`，那个文件只在这两个提交之间存在 |
| `src/runtime/business_transaction_scope_lifecycle_test.mbt` | M-06 第 (5) 步：删除直写时改过的 `run_in_business_transaction` 与 `with_savepoint` 里，原来没有测试的规则 | runtime 包黑盒，两个测试块，SQLite 与 PostgreSQL 各一：回滚的保存点不留下遥测、并通知钩子回滚；派发失败与只读 `Get` 被拒同样通知；提交或失败之后作用域拒绝派发、开保存点与读；离开保存点与事务的错误按机密列名去掉参数 |
| `src/runtime/dispatch_event_secrets_test.mbt` | 台账 `docs/escaped-defects/2026-12-23-secret-values-known-in-a-business-transaction.md`「第二次修复」 | runtime 包黑盒，两库：机密值只在变更事件里时，派发失败在哪一段都不把它写进错误；另有事件源的派发 |
| `src/runtime/computation_step_secrets_test.mbt` | 台账 `docs/escaped-defects/2026-12-23-secret-values-known-in-a-business-transaction.md`「第二次修复」 | runtime 包黑盒，两库：计算在失败的那一步里写下的值，与这一步里为分组自动建的宿主，不进错误 |
| `src/runtime/after_dispatch_context_secrets_test.mbt` | 台账 `docs/escaped-defects/2026-12-23-secret-values-known-in-a-business-transaction.md`「第二次修复」 | runtime 包黑盒，四个测试块（派发与事件源 × 两库）：`after_dispatch` 处理函数交出的内容，返回值、重放与存下的 `context_json` 都已脱敏 |
| `src/business_transaction_dispatch_isolation_test.mbt` | 台账 `docs/escaped-defects/2026-12-20-business-transaction-dispatch-isolation.md` | 根包黑盒，四个测试块：业务事务的隔离级低于交互所需的，派发被拒绝，什么都不写；`Abort` 之下事务体接住错误，事务仍不能提交 |
| `src/runtime/business_transaction_scope_kept_test.mbt` | 台账 `docs/escaped-defects/2026-12-23-business-transaction-scope-outlives-its-body.md` | runtime 包黑盒，五个测试块，两库：留下的作用域在审计回调里、提交之后、同一事务的派发里面、另一个任务里都不能用；被回滚的派发不留下它里面的结果；参数不合法的派发在 `Abort` 之下使事务作废。在 `552a16fc` 上都失败，native 与 js。第 55 圈（N-216）改了等待的写法：留下的任务停在写明的地方，由审计回调放行并等它结束，不再各自睡一段时间；原有的断言没有放宽，另断言被扣住的操作到了那里、没有等到时限 |
| `src/runtime/business_transaction_cancelled_test.mbt` | 台账 `docs/escaped-defects/2026-12-23-cancelled-work-stays-in-a-business-transaction.md` | runtime 包黑盒，五个测试块，两库：派发、只读派发、保存点被取消时回滚；回滚不成则事务不能提交；PostgreSQL 等锁时超时，告诉调用方的与提交的一致。在 `51ca2b1e` 上 native 都失败，js 失败四个。第 55 圈（N-216）改了等待的写法：步骤停在写明的地方才取消，并断言它到了那里、没有等到时限；等锁的一块从 `pg_stat_activity` 看到会话在等锁才取消，取消之后持锁的一方才放手，断言里的「timed out」随之写成「cancelled」 |
| `src/action_context_kept_test.mbt` | 台账 `docs/escaped-defects/2026-12-23-action-write-context-outlives-the-action.md` | 根包黑盒，四个测试块，两库：动作结束之后，它的写上下文的 20 个方法都被拒绝；动作结束时还有写入在运行，事务不能提交；动作返回、报错、被取消各一格。在 `2795fdfa` 上都失败，native 与 js。第 55 圈（N-216）改了等待的写法：动作停在写明的地方才取消，被扣住的写入在派发结束之后才放行，断言它在那时确实还在运行、没有等到时限；扣住语句的驱动改用 `computation_context_kept_test.mbt` 里的一份 |
| `src/computations/sequence_reserve_transaction_test.mbt` | 台账 `docs/escaped-defects/2026-12-23-cancelled-sequence-reservation-leaves-its-transaction-open.md` | computations 包黑盒，三个测试块：预留序列号被取消，不留下开着的事务，也不漏连接；另一块断言重试的次数与抛出的错误，修复前后都通过。第 55 圈（N-216）改了等待的写法：语句停住了才取消；等锁的一块看到会话在等锁才取消。断言没有改 |
| `src/engine_registration_test.mbt` | 台账 `docs/escaped-defects/2026-12-23-engine-writes-by-another-schema.md`；账本 N-162、N-175 | 根包黑盒，七个测试块，两库：引擎以各种方式、各种次序交给两个控制器，每个操作要么与声明相同的引擎留下的一样，要么被拒绝而什么都不留。末一块（本圈 B 路加）：只收到事务、没有被告诉过是谁的引擎拒绝，应用自己调用过它的 `on_setup` 也一样 |
| `src/async_computations/engine_schema_mismatch_test.mbt` | 台账 `docs/escaped-defects/2026-12-23-engine-writes-by-another-schema.md` | async_computations 包黑盒，20 个测试块：由另一份 schema 造的引擎在写之前就被拒绝，报错点名引擎；声明相同的照常工作 |
| `src/async_target_handed_out_test.mbt` | 台账 `docs/escaped-defects/2026-12-23-async-target-array-reaches-the-application.md`；账本 N-159、N-162 (1) | 根包黑盒，两个测试块：应用改它从引擎的 handle 取到的目标数组，不改变计算可以写哪些列 |
| `src/computation_id_shared_test.mbt` | 台账 `docs/escaped-defects/2026-12-23-two-bindings-go-by-one-computation-id.md` | 根包黑盒，两个测试块，两库：两个计算不能用同一个 id，各控制器的状态与定时器互不相干 |
| `src/core/computation_id_owner_test.mbt` | 台账 `docs/escaped-defects/2026-12-23-two-bindings-go-by-one-computation-id.md` | core 包黑盒，四个测试块，native、js 与 wasm-gc：显式 id 与另一条绑定的缺省 id 相同则不编译；只是看着像的照常编译 |
| `src/core/plan_node_identity_test.mbt` | 台账 `docs/escaped-defects/2026-12-23-binding-id-hides-a-view-in-the-plan.md` | core 包黑盒，三个测试块：绑定的 id 与视图在 plan 里显示的文字相同，视图后面的计算仍被触发，经过视图的环仍被拒绝 |
| `src/given_values_changed_later_test.mbt` | 台账 `docs/escaped-defects/2026-12-23-values-handed-over-stay-the-applications.md` | 根包黑盒，七个测试块，两库：应用交给框架的值，交出之后再改，框架核对、查找与写入的仍是交出时的 |
| `src/returned_output_changed_later_test.mbt` | 台账 `docs/escaped-defects/2026-12-23-values-handed-over-stay-the-applications.md` | 根包黑盒，九个测试块，两库：计算、异步定义与钩子返回的值，返回之后再改，写入、调度与传播的仍是返回时的 |
| `src/secret_rule_changed_later_test.mbt` | 台账 `docs/escaped-defects/2026-12-23-values-handed-over-stay-the-applications.md` | 根包黑盒，三个测试块：应用在框架等语句时改它交出的查找清单、事件或 `Get` 的排序，机密值也不会因此出来 |
| `src/hook_events_changed_test.mbt` | 台账 `docs/escaped-defects/2026-12-23-values-handed-over-stay-the-applications.md` | 根包黑盒，四个测试块：钩子改它收到的事件与任务参数，不影响存下的内容与下一个钩子 |
| `src/hook_target_changed_test.mbt` | 台账 `docs/escaped-defects/2026-12-23-values-handed-over-stay-the-applications.md` | 根包黑盒，两个测试块：钩子改它收到的目标，不影响任务进哪个队列、结果写到哪里与下一个钩子 |
| `src/action_derived_guard_test.mbt` | 契约 1 C 类与 `DerivedFieldGuard`：原来没有测试守着的四个写方法（提交 0e555f93） | 根包黑盒，一个测试块，两库：动作经批量建行、删行、建连接、改连接写属于计算的列或行，在写之前被拒绝。写成时就通过，由去掉守卫的变体证明 |
| `src/timers_set_in_migration_test.mbt` | 台账 `docs/escaped-defects/2026-12-23-migration-loses-the-timers-it-is-asked-for.md` | 根包黑盒，四个测试块，两库：迁移里重算的计算设的计时器存下并到期触发；钩子各收到一次，别的不通知；迁移失败时计时器与值同在或同无；内建种类的回调同样可以设。在 `00f55279` 上失败三个；内建种类的一个是返工时加的，在 `d87df8c4` 上失败。都是 native 与 js |
| `src/computation_timer_migration_test.mbt` | 台账 `docs/escaped-defects/2026-12-23-migration-hands-on-timers-of-an-earlier-target.md` | 根包黑盒，三个测试块，两库：迁移之后，等待的计时器只为设它的那个计算触发，或者没有了；目标不变的保留；迁移中断时计时器与状态同在或同无。在 `bd16e61e` 上都失败，native 与 js |
| `src/async_tasks_after_migration_test.mbt` | 台账 `docs/escaped-defects/2026-12-23-migration-gives-an-answer-to-another-computation.md` | 根包黑盒，一个测试块，两库：迁移之后，异步任务的结果只给提出它的计算，或者没有人收；schema 里换掉的是另一个计算时，任务留着。在 `f5ac7d6f` 上失败，native 与 js |
| `src/computation_context_kept_test.mbt` | 台账 `docs/escaped-defects/2026-12-23-computation-context-outlives-its-callback.md` | 根包黑盒，八个测试块，两库：每一处收到计算上下文的回调（派发 31 处、迁移 8 处）结束之后，留下的上下文不能再用；29 个异步方法逐个；回调报错或被取消；回调结束时还有操作在运行，事务不提交；转交给别的计算的一份随原来的一起关闭。在 `3a845e7a` 上都失败，native 与 js。第 55 圈（N-216）改了等待的写法：回调停在写明的地方才取消，被扣住的操作在派发或投递结束之后才放行，断言它在那时确实还在运行、没有等到时限；「还在运行」那一块的增量回调留下操作之后就返回，不再接着用同一个上下文。新增一块：转交给别的计算的一份，它的操作还在运行时调用就结束了，派发失败（验收变体 A2），在 `c2cd5c94` 上也失败 |
| `src/timer_set_in_async_return_test.mbt` | 台账 `docs/escaped-defects/2026-12-23-timer-set-in-async-return-is-lost.md` | 根包黑盒，三个测试块，两库：在 `async_return` 里设的计时器与派发里设的一样存下并触发；钩子各收到一次，别的不通知；结果没有应用、钩子拒绝、没有引擎时没有计时器 |
| `src/async_definition_registered_meanwhile_test.mbt` | 台账 `docs/escaped-defects/2026-12-23-cleanup-acts-on-a-definition-it-did-not-admit.md` | 根包黑盒，一个测试块，两库：引擎等待的四个时机里登记的定义，正在进行的操作不碰它的任务表。在 `fe10764b` 上只有「问 driver 的能力」一个时机失败，另三个写成时就通过 |
| `src/async_task_table_record_name_test.mbt` | 台账 `docs/escaped-defects/2026-12-23-task-table-named-as-a-record.md` | 根包黑盒，三个测试块，两库：任务表的名字等于事件里别的东西的名字时，`attach`、`setup`、清理、列任务、安装与迁移都拒绝；对照的名字照常；从前一版留下这种表的库可以迁走 |
| `src/migration/given_values_changed_later_wbtest.mbt` | 台账 `docs/escaped-defects/2026-12-23-values-handed-over-stay-the-applications.md` | 迁移包白盒，五个测试块，两库：批准的 diff、处理函数与 manifest 交出之后再改，迁移仍按交出时的执行与记录 |
| `src/migration/returned_output_changed_later_wbtest.mbt` | 台账 `docs/escaped-defects/2026-12-23-values-handed-over-stay-the-applications.md` | 迁移包白盒，五个测试块，两库：重算的计算返回的值、已核对的批准事项，之后再改，写入与删除的仍是原来的 |
| `src/migration/setup_acceptance_given_wbtest.mbt` | 台账 `docs/escaped-defects/2026-12-23-values-handed-over-stay-the-applications.md`；写成时就通过（提交 0e555f93） | 迁移包白盒，一个测试块，两库：`setup` 接受的哈希是交给它时的那些 |
| `src/runtime/business_transaction_savepoint_scope_test.mbt` | 台账 `docs/escaped-defects/2026-12-23-savepoint-takes-back-what-another-task-wrote.md` | runtime 包黑盒，九个测试块，两库（两块只用 SQLite）：保存点的回调用自己的作用域；它开着时外层都被拒绝，别的任务也是；它结束后不能再用；它留下的任务使事务不能提交；作废对每一层都成立；保存点名不重复。在 `1a72a1b9` 上 6 块失败，另外 2 块（作废对每一层都成立、名字不重复）本来就成立，native 与 js。第 55 圈（N-216）改了等待的写法：留下的任务在保存点结束之后才放行；原有的断言没有放宽，另断言被扣住的操作到了那里、没有等到时限。新增一块：结束保存点的那条语句停在半路，外层与它自己的作用域都不能用，三种用法、三种结束方式、两库（验收变体 A2、A3），在 `1a72a1b9` 上失败 |
| `src/runtime/business_transaction_running_read_test.mbt` | 台账 `docs/escaped-defects/2026-12-23-savepoint-takes-back-what-another-task-wrote.md` | runtime 包黑盒，六个测试块，两库（一块只用 PostgreSQL）：读在运行时不能开始派发与保存点，9 个读方法逐个；读与读可以同时；读失败或被取消之后作用域空出来；保存点留下的读；说锁住了的行都锁着。在 `fd866899` 上 4 块失败，「失败或被取消之后」一块本来就成立，native 与 js。第 55 圈（N-216）新增一块：事务体留下的读在提交之前读完，拿不到结果，事务照常提交（验收变体 A9），在 `fd866899` 上也失败。同圈返工（N-300）：「保存点留下的读」另断言读到过闸门、保存点照所说的结束；「事务体留下的读」在事务结束之后也放行，没有提交就失败，不再挂住。原有的断言没有放宽。第 56 圈返工（N-318，验收卡片 4）：停在闸门上的语句至多等一分钟，到时测试失败并写明等的是什么；此前读开始得太晚时，「保存点留下的读」在 PostgreSQL 上挂住。断言没有动 |
| `src/runtime/business_transaction_running_dispatch_test.mbt` | 账本 N-193；上次验收留下的三个存活变体 O3、O4、O10；台账 `docs/escaped-defects/2026-12-23-savepoint-takes-back-what-another-task-wrote.md` | runtime 包黑盒，五个测试块，两库：派发等下一次尝试时作用域仍被占用；保存点没能回滚就不再尝试；事务失败后，还在运行的派发仍清除它错误里的机密值；保存点留下一次在等下一次尝试的派发，事务不能提交。前三块是补测试，在 `1a72a1b9` 上就通过；第四块在 `1a72a1b9` 上失败，native 与 js。第 55 圈（N-216）改了等待的写法：等下一次尝试的两块从回滚的那一刻起算，只有要做的事在间隔的前一半之内做完才判断，否则换更长的间隔重来，4 次都来不及就失败；另一块由测试放行。原有的断言没有放宽，另断言被扣住的操作到了那里、没有等到时限。同圈返工（N-300）在末尾新增第五块：保存点的回调被取消，它留下的派发正在等下一次尝试，事务不能提交（验收变体 Z16）；是补测试，产品代码不改就通过 |
| `src/driver/commit_answered_by_rollback_test.mbt` | 台账 `docs/escaped-defects/2026-12-23-postgres-commit-answered-by-a-rollback.md` | driver 包黑盒，四个测试块：PostgreSQL 以回滚回应 `COMMIT` 时报错，冲突仍是冲突，连接照常归还；回滚到保存点的失败不算；SQLite 自己回滚之后 `COMMIT` 也报错。在 `1a72a1b9` 与 `e225a67` 上 3 块失败，SQLite 一块本来就成立，native 与 js |
| `src/runtime/commit_answered_by_rollback_test.mbt` | 台账 `docs/escaped-defects/2026-12-23-postgres-commit-answered-by-a-rollback.md` | runtime 包黑盒，三个测试块：事务体接住读的错误之后返回，不报已提交，没有结果、提交后阶段与 `after_commit`，同一个幂等键再来是新做的；接住的冲突仍以冲突报出。在 `1a72a1b9` 与 `e225a67` 上 2 块失败，单个派发一块本来就成立，native 与 js |
| `src/driver/commit_answered_with_the_conflict_test.mbt` | 账本 N-216；上次验收没有测试守着的变体 B1、B3 | driver 包黑盒，一个测试块，只用 PostgreSQL：40001、40P01、55P03 被接住之后，`COMMIT` 仍以同一个代码报冲突，别的失败报 25P02；`COMMIT` 的错误里没有原来那个错误的文字。补测试，产品没有缺陷；在 `1a72a1b9` 上失败，native 与 js |
| `src/async_cleanup_admits_every_definition_test.mbt` | 账本 N-216；上次验收没有测试守着的变体 C3 | 根包黑盒，一个测试块，两库：引擎里有两个定义，第二个的任务表是实体的表，清理被拒绝，第一个的任务一条也没有删。补测试，产品没有缺陷 |
| `src/async_task_table_name_of_a_dictionary_or_base_test.mbt` | 账本 N-216；上次验收没有测试守着的变体 D1、D3、D5 | 根包黑盒，两个测试块，两库：迁移不建以字典为名的任务表；任务表不能叫合并的实体或关系在框架内部的名字。补测试，产品没有缺陷 |
| `src/write_takes_effect_whole_test.mbt` | 账本 N-193 (3)、N-216 (8)、N-235；台账 `docs/escaped-defects/2026-12-23-half-of-a-failed-write-is-committed.md`、`docs/escaped-defects/2026-12-24-the-engine-that-keeps-timers-is-taken-for-a-hook-of-the-application.md` | 根包黑盒，二十四个测试块，两库，经真实的派发：动作的每一个写方法在它的每一条语句上停下（没有执行、执行之后报错、执行之后被取消），一行不留、没有事件，派发照常提交；20000 行的批量；正对照：接住被拒绝的写之后做的别的事照常提交，在业务事务里也是；撤不回去时派发不能提交；同时运行的另一个任务写的不被撤走；超时；被撤回的事件里的机密值仍从错误里清除；计算里的失败在下游不留东西；两个同名的保存点不同时开着；在开头与末尾被取消（开保存点的话到数据库之前、之后各一格）；原子写留给下一次更新的旧值，那一行删掉之后不留给同 id 的新行；放不掉保存点、开保存点执行了却报错时这次写不算数，派发照常提交，开保存点被拒绝而撤不掉时派发不能提交；碰到冲突的写（动作、计算、业务事务里的派发各一块，PostgreSQL 上前两块是真的 40001）与要求更严隔离级的写，接住了也由内核重试。前十二块在 `a42cb0d7` 上的红绿见 `evidence/cycle-55/lane-b-half-write/tests/proofs.txt`，冲突的四块在 `f63be064` 上的见同目录 `conflict-red.txt`。账本 N-226 的返工改了一块、加了三块：碰到冲突之后 `reject` 或抛别的错误，在动作、计算、钩子哪一层接住都由内核重试；钩子留下没有做完的写，不论停在哪里、钩子怎样结束，派发都不能提交；钩子运行时外层上下文立即被拒绝，先在排队的也是，之后照旧能用。这四块在 `81d5163e` 的产品代码上的红见 `rework-red.txt`。账本 N-235、N-238 加五块：同一个计算同时设三个计时器并写一行，在派发、setup 与另造的上下文里都设成；钩子是应用的（直接登记、包着引擎、引擎经 `register_hook` 登记、与引擎一起登记）时外层立即被拒绝，是引擎时外层等；没有登记过的钩子算应用的；同一件事在另有两个不管计时器的应用钩子时也一样；钩子一次都不让出就结束（返回、抛错、被取消）时，先在排队的三个按原来的次序照常完成，只要让出过一次，三个都被拒绝。红绿见 `evidence/cycle-55/lane-b-table-map/proofs.txt`；第三、四块在修复前就通过，由变体 T4、P2、P5 证明 |
| `src/framework_handles_write_failure_test.mbt` | 账本 N-226 | 根包黑盒，三个测试块，两库，用上一行的驱动：框架自己在事务里接住失败的三处。序列换成冲突再抛，派发重来；外部过程的结算在每一条语句上停下，什么也不留；报告消息失败时读不出机密值，报告整个写下或没有写。守着已经成立的行为，修复前后都绿 |
| `src/runtime/computation_write_whole_wbtest.mbt` | 台账 `docs/escaped-defects/2026-12-23-half-of-a-failed-write-is-committed.md` | runtime 包白盒（要给出计算的属主，造上下文的函数是私有的），四个测试块，两库：计算上下文的十九个写方法（二十四种情形）在每一条语句上停下，一行不留、没有事件；撤不回去时计算不能正常结束；钩子为计时器写的，与那次写同进退；等到计算结束才轮到的写不再开始，经转借的上下文等的也是。红绿见同一文件 |
| `src/kernel_map_changed_by_the_application_test.mbt` | 台账 `docs/escaped-defects/2026-12-24-the-kernel-hands-out-the-mapping-and-the-graph-it-runs-by.md` | 根包黑盒，五个测试块，两库。前三块：计算、清理的钩子各改掉它拿到的表映射（对调两列、换成另一张表、清空视图、换掉关系的外键列），内核仍照声明写行、传播、拒绝。修复之后应用拿到的是 `from_schema` 算的一份，改动不变，取得它的两个辅助函数随接口改了一次。改之前（`d1d86c78`）的三块在 `ee694b70` 上都失败，native 与 js；改之后的在那里也通过，守住交出的一份的是接口（`evidence/cycle-55/lane-b-table-map/outsider.txt`）。第四块：应用改自己一份里的条件（视图的连接键、检查约束读的东西、唯一约束与唯一索引的条件的值，实体与关系），在建表之前与计算里各改一次，写成的、被拒绝的与派生的行照声明。第五块只在 js 上：走遍对象图，内核的映射与应用的一份、与 schema 共用的数组和 Map 为 0。这两块在 `87702f60` 上失败。第 55 圈返工（N-300）给第五块的 schema 添了两种嵌套：`In` 的值里的数组与对象，`Coalesce` 里的 `Coalesce`（验收变体 B1、B7，此前都不变红） |
| `src/kernel_graph_changed_by_the_application_test.mbt` | 台账 `docs/escaped-defects/2026-12-24-the-kernel-hands-out-the-mapping-and-the-graph-it-runs-by.md` | 根包黑盒，一个测试块，两库：应用改掉控制器交出的计算图（清空订阅、清空次序、都订到另一个计算），之后的派发里该跑的计算照样跑。在 `ee694b70` 上失败，native 与 js |

第 54 圈另在 `src/core/external_process_coownership_and_settle_match_test.mbt` 末尾加一个测试块（账本 N-118 (4)，w07；native、js 与 wasm-gc）：外部过程在结果里把记录状态机的状态改成没有声明的状态，编译拒绝，不论过程有没有把它写成 `state_property`；`on_completed`、`on_failed` 各一次，改成声明过的状态作对照。该文件原有的块不变。

### 第 55 圈：一次写整个生效或一行不留（账本 N-193 (3)、N-216 (8)）

两个已有的测试文件各改一处，测试块的数目没有变。

| 文件与测试 | 原来断言的 | 现在 |
|---|---|---|
| `src/computation_write_events_test.mbt`，原名 `computation write events: the rows a failed write changed before its error was handled are propagated on SQLite`，新名 `computation write events: nothing is left of a failed write whose error was handled, and nothing propagated` | 只在 SQLite 上：一条更新改了 `a`、在 `b` 上违反唯一约束，计算接住错误之后，`a` 的改动留着（`rows=[same,b]`），并且被传播（`reported(3)`） | 两库：`rows=[a,b]`，只传播两次建行（`reported(2)`）。原来的期望正是这次修掉的缺陷：失败的写留下一半。要保护的性质没有放宽：传播的事件仍然恰好是留在库里的写 |
| `src/runtime/business_transaction_savepoint_scope_test.mbt`，辅助的 `SpNamesTx::savepoint` | 收集每一个保存点的名字；31 个，没有重复 | 不收集以 `axiom_write` 开头的名字。每次写现在各开一个保存点，名字固定，前一个撤掉之后才开下一个，所以名字会再用。31 与「没有重复」两条断言没有动，仍然说业务事务与派发自己的保存点。两个同名的保存点不同时开着，由 `src/write_takes_effect_whole_test.mbt` 的 `a write: two savepoints of one name are never open at a time` 对全部保存点断言（变体 R17、R02、R07） |

### 第 55 圈：内核的表映射与计算图收回（账本 N-235 (3)）

测试读内核映射的写法由字段或无参方法改为 `.table_map(@kernel.Cap::mint())`，23 个文件，断言不变（名单：`git show --name-only 11c69bf8 -- '*_test.mbt' '*_wbtest.mbt'`，去掉新增的 `src/kernel_map_changed_by_the_application_test.mbt` 与下表的前两个），由 `evidence/cycle-55/lane-c-survey/trial-table-map.py` 改写。包内白盒把钩子的数组包成 `RuntimeHooks::of_application(…)`，三个文件，断言不变。另改三处，测试块的数目没有变：

| 文件 | 原来 | 现在 |
|---|---|---|
| `src/async_computations/async_lifecycle_test.mbt`，辅助的 `compute_prefix_full` | 像应用那样写的计算，经 `ctx.table_map()` 问一个名字是不是关系 | 用 `EntityToTableMap::from_schema(ctx.schema())` 自己算一份，即升级说明给应用的写法 |
| `src/facade_test.mbt`，外部大对象与受管索引一块 | 读存储的 `table_map.managed_indexes()` | 同上，由 schema 算 |
| `src/runtime/setup_hook_and_hard_delete_test.mbt` 的 `reset_scheduler` 一段 | `initialize_scheduler_only().source_map.node_count()` 是 1 | 同一个控制器的 `build_source_map().node_count()` 是 1。字段已是私有的 |

### 第 56 圈：契约 3 的 B、C 两类在最后的树上核对

命令：`bash docs/write-surface-closure/evidence/cycle-56/contract-3/contract3.sh <暂存目录> [<提交>]`。它把每个既有测试文件与 README 反向替换之后同基线 `e225a67` 比，剩下的差异每一处都要落在改写过的第二类单元、M-06 各表所列的声明，或 `places.tsv` 的一行里，并与读过的文本 `residual.diff` 逐行相同。

**原来没有写明的改动。** 没有一条断言变弱。

| 文件 | 基线行 | 原来 | 现在 |
|---|---|---|---|
| `src/runtime/pg_transaction_protocol_test.mbt`，`Controller.dispatch configurable isolation, …`（提交 `0e555f93`） | 567–580、637 | 先读完的一方最多等另一方 200 次、每次 1 毫秒，等不到就照样往下走，这一轮于是没有竞争，也没有人报 | 等到另一方读过为止；30_000 次之后仍不来，派发报 `ActionFailed`，这段文字进 `unexpected_err`，测试失败。各轮的断言没有动 |
| `src/async_computations/async_concurrency_and_retry_test.mbt`，C2-07 的 TOCTOU 一段（提交 `35b95716`） | 164–172、686–696、717 | T1 等 T2 的交付开始（250 次、每次 2 毫秒，再断言它已开始），然后持锁再睡 60 毫秒；T2 同样等 T1 进入 | 新的辅助函数 `await_other_side` 最多等 30 秒，等不到就报错。T1 持锁到 T2 在等锁或已经应用为止：没有行锁时 T2 先应用，仍被次序的断言抓到。交付的次数、次序与结果的断言没有动 |
| 同上，可串行化冲突的一段（提交 `35b95716`） | 1429–1433 | 两次交付互等 250 次，等不到就照样往下走 | 经 `await_other_side`，等不到就报错 |
| 同上，两段里记下错误的 `catch` | 686、717、1548、1562 | 后到的错误盖掉先到的 | 留先到的；`async_err_to_string` 收任何 `Error`，并写出 `ComputationFailed` 的消息 |
| 同上，`retry_state_key` | 844 起 | 测试自己的状态写在 `__axiom_test_retry_audit:`、`__axiom_test_ssi_budget:` 开头的键下 | 同一个计算的 `Application` 子键，名字是原来键的后半段；读写的值与断言没有动 |
| `src/computations/v2_sequence_range_and_realtime_timer_test.mbt` | 629、765 | 事务里的两处预留不给属主 | 给 `ComputationOwner::of_sequence(schema, single_ref_spec)`；结果的断言没有动 |
| `src/runtime/runtime_test.mbt`，`plan_incremental 4 branches, …` | 1651–1732 | 三处按 `LIKE '__axiom_mock_async:%'` 数行，不分计算 | 只数 `global:post_metric` 的行。这个 schema 里只有它安排异步任务；每次派发里钩子收到的全部调用另由 `events_log` 的整条比较断言，别的计算若安排了任务，那里会失败 |
| `src/computations/v2_sequence_range_and_realtime_timer_test.mbt`，空作用域的一组（第 (6b) 步写明删去，原因补在这里） | 507–530 | 对没有声明的空作用域序列预留两次、拒绝两种错的作用域键 | 删去。schema 不收空作用域的序列（`src/core/schema.mbt:2541`），预留只收声明的，这个状态到不了；空作用域的键编码仍由同文件第 189 行断言 |
| `src/runtime/async_hook_test.mbt`（M6-19） | 60 | 测试名写「fact, storage-tx, BT」 | 写「fact, dispatch, BT」，说的是现在断言的入口 |

**C 类所引的别处的断言。** 各节的「现在的位置」是那一节写明的提交上的行号，后来的步移动过它们，以声明的名字为准。裁定之后又改过的单元，已在本文件写明。至少有 C2-05（README 基线第 1207 行）、C2-07（上表）、C2-16（状态键的写法）、C2-21（属主实参）、C2-65（载荷、能力实参与 `forbid_non_internal_dict`），C2-31、C2-32、C2-34、M6-07（映射访问器的写法），以及六个文件里的几处：`src/facade_test.mbt`（M6-08 之外的一块改经 `erase_subject`，与由 schema 算映射）、`src/now_ms_default_insert_paths_test.mbt`（M6-16 加一条断言）、`src/runtime/v21_transactional_audit_test.mbt`（M6-25 补一条断言，改一句注释）、`src/runtime/pg_business_tx_and_post_commit_test.mbt`（M6-21 的测试名，6 改为 4）、`src/v21_related_record_lock_test.mbt` 与 `src/v21_batch_create_and_facade_test.mbt`（映射访问器的写法）。所引的断言现在在：

| 单元 | 声明 | 说明 |
|---|---|---|
| M6-12 的业务事务一组 | `nmd_tx_dispatch_run` | 第 (1) 步写的行号是 799–802；第 (2) 步之后另断言关系，承接 M6-13 |
| M6-25 | `run_tx_audit_business_tx_suite` | 第 (1) 步写的 762、776、801、809–816 在第 (2) 步补断言之后现为 768、787、812、820–827，断言没有动 |
| M6-10、M6-12、M6-14、M6-15、M6-21、M6-24、M6-26、M6-29、M6-02，C2-01、C2-22、C2-47、C2-54、C2-65，W2-A、W2-C | 见 `evidence/cycle-56/contract-3/cites.tsv` | 每行写明声明与必须还在的断言文字，由上面的命令核对 |

### M-04 第 (5a) 步第三次提交：晚注册文件改期望的两个块（账本 N-67）

`src/async_task_table_late_registration_test.mbt` 是第 45 圈锁定的文件。设计第 6 节 M-04 (5a) 写明锁定的测试只改 schema 一侧、期望被接受的照旧被接受；这两个块里被测的定义指向操作要写的普通列 `Hst.name`，或借用同步计算、另一个异步计算的 id，schema 一侧给不出与它相等的绑定而不改变被测对象，属于「只改 schema 一侧做不到时」的情形。主 agent 的答复（账本 N-67）：定义与操作不动，期望改为按钉住被拒；设计里「期望被接受的照旧被接受」「没有一个改为因钉住被拒」两句对这两块不适用，对其余各块照旧。

**第三块。** 原名 `async task table late registration control: a task table that is no other table is used on SQLite and PostgreSQL and no entity row changes`。原断言：七条路径上晚注册定义的任务表为 `TkTasks`（不是别的表），每条路径的结果是 `("accepted", Tk 三行不动, TkTasks 的状态)`，`TkTasks` 的状态在删除宿主的路径上为 `[]`（待办任务被删）、在异步调度的路径上为 `["pending", "pending"]`（新增一条）。新名 `async task table late registration: a late definition the schema does not declare is refused on SQLite and PostgreSQL though its task table is no other table, and no row changes`。新断言：同样七条路径、同样的定义与操作，六条路径为 `("not declared", Tk 三行不动, ["pending"])`，id 等于 `prop:Hst.summary` 的一条为 `("declared differently", Tk 三行不动, ["pending"])`（`Hst.summary` 上有异步绑定，任务表名不同）；两种结果都由运行时报错的文本分出，报错不含任务表名，所以不是撞名的拒绝。原行为现在被禁止的原因：D-12 A1 规定引擎对一个定义的任务表执行任何语句之前，schema 在该定义的目标上要有 `async_config` 与定义相等的异步绑定；这七个定义都没有这样的绑定，原断言的「没有绑定的晚注册定义照常执行语句」正是被禁止的行为。失去的正对照（不撞名的晚注册定义在七条路径上被接受）由 `src/async_task_table_declared_late_registration_test.mbt` 的第一个块接替：有绑定且相等的晚注册定义，七条路径逐条，两库。

**第七块。** 名字不变：`async task table late registration: an engine attached to two controllers checks each hook against its own controller's tables`。原断言：`("accepted", "refused", [], Tk 三行不动)`，即 A 上删除宿主照常清掉 A 的任务表 `Tk` 里的待办任务，B 上（`Tk` 是实体表）被拒。新断言：`("not declared", "refused", ["pending"], Tk 三行不动)`：A 的 schema 没有声明这个定义（`Hst.name` 是测试要写的普通列），A 上的删除按钉住被拒，待办任务还在；B 上仍因撞名被拒，`Tk` 三行不动。原行为现在被禁止的原因同上：A 上的定义没有绑定。这一块仍然证明每个钩子按自己控制器的声明准入（A、B 的拒绝原因不同）。失去的正对照（两个控制器时在 A 上被接受）由 `src/async_task_table_declared_late_registration_test.mbt` 的第三个块接替：A 的 schema 声明该定义，A 上照常清掉任务，B 上被拒，SQLite 与 PostgreSQL。
