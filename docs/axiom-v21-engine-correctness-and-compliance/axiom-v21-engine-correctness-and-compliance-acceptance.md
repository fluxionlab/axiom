# 验收记录：axiom-v21-engine-correctness-and-compliance

## 未闭合缺陷

无（`c=1` 独立验收 `M-01-S1` 检查点 `8ddf34d` 全部通过；`REQ-01`、`REQ-02`、`REQ-03` 闭合，风险 `R-03` 实证退休，里程碑 `M-01` 保持 `开放` 等待 `M-01-S2` 完成 `REQ-04` 后标 `待审`）。

## 根因与范围

- 本圈未检出实现缺陷或验证缺口。
- 已在干净克隆 `/tmp/axiom-accept-axiom-v21-engine-correctness-and-compliance-c1`（检出 `8ddf34d8ce271adaf3485de08e718276cabd1066`，验后已清理）独立复验：
  - `bash scripts/ensure-pg.sh` 退出 `0`，`axiom-pg-test` 为本机 `pgvector/pgvector:pg18` 含 `vector.control`，默认新隔离库保持未装扩展 `42704` 负控且按需 `CREATE EXTENSION IF NOT EXISTS vector` + HNSW `<=>` 可用（退休 `R-03`）。
  - `moon fmt --check`、`moon info --target native/js` 零 `.mbti` 漂移与分叉、`moon check --deny-warn` 三目标、`src/core` `wasm-gc`（38/38）、`./src/storage ./src/runtime ./src/async_computations ./src/migration ./src` `native`（258/258）与 `js`（258/258）全部通过。
  - 独立负向变异控制实证判别力：回退 `er_storage.mbt` / `filtered_views.mbt` 后 `v21_concurrency_row_lock_test.mbt`（2/3 失败）与 `v21_outbox_concurrency_test.mbt`（1/1 失败）必红；移除 `row_locking.mbt` 排序后 `v21_row_lock_and_lock_records_test.mbt`（2/2 失败，顺序不符且 PG `max_retries=0` 触发死锁）必红。
  - 核对 `evidence/cycle-1/verifier_c1.txt` 与架构红线（零新增 `NestedDispatch`、零 Perceus 环、零内部术语、零删减测试）。

## 下一步要达成的结果

- **目标步**：`M-01-S2`（属于里程碑 `M-01`，覆盖 `REQ-04` 并在完整门禁全绿后将 `M-01` 标为 `待审`）。
- **须成立的不变量与验收判定标准**：
  1. **`BusinessTransactionScope` 直接写事实/关系事件累积与提交前两阶段钩子闭环（`REQ-04` / `D-04` #1）**：
     - `BusinessTransactionScope` 的 `create_fact` / `update_fact` / `delete_fact` / `create_relation` / `update_relation` / `delete_relation` 在传播同步计算时按动态 `compute_dynamic_full_old_record_entities()` 保留必要完整 `old_record`，并将成功写入与调度产生的变更事件累积至外层业务事务缓冲区（单次失败的写入不得污染缓冲区）。
     - 在外层 `run_in_business_transaction` 回调成功返回、`!aborted` 且数据库 `COMMIT` 之前，若存在累积的直接写事件，必须按两阶段钩子时序统一执行：Phase 1（`run_phase1_hooks_and_propagate_once`，确保 `ExternalProcessSpec` 自增 `attempt_fence` 并填充待落库状态、`ScheduledTriggerSpec` 与 `OutboxSpec` Phase 1 钩子及非重入下游传播完整执行）与 Phase 2（`hook.before_commit`，同事务原子落库 `_Outbox_`、`_ScheduledTrigger_` 与 `ExternalProcess`）；外层事务成功 `COMMIT` 后对直接写事件执行敏感字段脱敏并分发 `hook.after_commit`。
     - 直接写触发的 `OutboxSpec`、`ExternalProcessSpec` 与 `ScheduledTriggerSpec` 均须在 SQLite 与真实 PostgreSQL 双库、`native` 与 `js` 双目标下原子生效（事务回滚/中止时上述持久化条目零残留）。
  2. **`SAVEPOINT` 精准回滚裁剪与事件隔离（`REQ-04` / `D-04` #1）**：
     - 业务事务内混合调用直接写与 `bt.dispatch` 时：已回滚的 `bt.dispatch` `SAVEPOINT` 既不得向 `_Outbox_` / `_ScheduledTrigger_` / `ExternalProcess` 泄漏事件，也不得误清外层已累积的直接写事件或破坏其待触发状态。
     - 事务内子检查点 / `SAVEPOINT` 包装（如 `with_savepoint`）在发生 `ROLLBACK TO SAVEPOINT` 时，必须精确截断该 `SAVEPOINT` 之后新增的直接写事件并还原 `tx_baseline_snapshots` 至进入 `SAVEPOINT` 前的状态，确保已回滚子块内直接写与 `atomic_*` 零泄漏。
  3. **同事务 `atomic_*` + `update_fact` 事务前基线快照合并（`REQ-04` / `D-04` #2）**：
     - 在 `ActionWriteContext` 与 `BusinessTransactionScope` 中，同事务内先对某实体行调用 `atomic_increment` 或 `atomic_compare_and_set`（CAS 命中返回 `true`），随后再调用 `update_fact` 更新该行时：
       - `update_fact` 不得走丢弃 `old_record` 的 `BlindSetUpdate` / `MinimalColumnProjection` 分支，必须产出携带事务开始前（首次 `atomic_*` 之前）完整初始基线快照作为 `old_record` 的 `Update` 事件；
       - 经 `atomic_*` 改写的字段以及基线快照与最终新记录之间全部值发生变化的字段，必须去重并入 `ev.changed_keys`；
       - 合并后消耗该基线条目，使同事务内后续第二次 `update_fact` 以第一次 `update_fact` 后的状态为 `old_record` 而非重复回滚至初始基线；
       - 挂载 `OutboxSpec` 与 `ScheduledTriggerSpec`（依赖 `changed_keys` 与 `old_record`）时，二者收到的 `old_record` 与触发决策与真实事务前状态 100% 一致。
- **完成条件**：
  - 上述三项不变量均具备先红后绿双库（SQLite + 真实 PostgreSQL `127.0.0.1:55439`）与双目标（`native` + `js`）回归测试及证据（存放于 `evidence/cycle-2/`），覆盖 `OutboxSpec`、`ExternalProcessSpec`、`ScheduledTriggerSpec`、混合 `SAVEPOINT` 回滚及 `ActionWriteContext` + `BusinessTransactionScope` 两条路径的 `atomic_* + update_fact`。
  - 如有新增公开 API（如 `with_savepoint`），同步更新 `moon info && moon fmt` 并在 `src/facade.mbt`（若需重导出）保持接口卫生零分叉。
  - 运行完整 `bash scripts/ci.sh` 退出 `0`（零警告、零 `.mbti` 分叉、三目标全绿、既有测试零删减），将设计文档中 `M-01` 状态标为 `待审`，留下检查点提交与客观「工作者提案」。
- **下一圈可二元判定的预期（c=2）**：
  1. `BusinessTransactionScope` 直接写事实/关系在 SQLite 与 PostgreSQL 双库、`native` 与 `js` 双目标下原子触发 `OutboxSpec`、`ExternalProcessSpec` 与 `ScheduledTriggerSpec`，且已回滚的 `bt.dispatch` / 子 `SAVEPOINT` 零事件泄漏、零破坏外层存活直接写事件（修复前对应测试必红，修复后全绿）。
  2. 同事务 `atomic_increment` / `atomic_compare_and_set` + `update_fact`（覆盖 `ActionWriteContext` 与 `BusinessTransactionScope`）在双库双目标下将事务前初始快照作为 `old_record`、并入 `changed_keys` 并准确触发 `OutboxSpec` 与 `ScheduledTriggerSpec`（修复前必红，修复后全绿）。
  3. 完整 `bash scripts/ci.sh` 在干净克隆上退出 `0`（`src/core` `wasm-gc`、`native`、`js` 全量零失败、零警告、零 `.mbti` 分叉），`M-01` 可顺利验收标记 `已完成`。
- **预计投入**：工作者 12–20 分钟（含完整 `bash scripts/ci.sh` 约 2.5 分钟），验收者 6–10 分钟（含干净克隆完整 `bash scripts/ci.sh`）。

## 门禁

- **当前应红（先红后绿复现目标）**：
  - `BusinessTransactionScope` 直接写事实/关系触发 `OutboxSpec` / `ExternalProcessSpec` / `ScheduledTriggerSpec` 回归测试（修复前直接写未累积事件且未调用提交前两阶段钩子，落库数为 0）。
  - 同事务 `atomic_increment` / `atomic_compare_and_set` + `update_fact` 事务前基线快照与 `changed_keys` 合并回归测试（修复前 `old_record` 读取的是 `atomic_*` 改写后值且缺失 `atomic_*` 改写字段）。
- **完成应绿**：
  - `bash scripts/ci.sh`（涵盖 `ensure-deps.sh`、`ensure-pg.sh`、`moon fmt --check`、`moon info` 零 `.mbti` 漂移与分叉、三目标 `moon check --deny-warn`、`wasm-gc` / `native` / `js` 全量测试）。
- **不得退化**：
  - 既有全部 484 个测试（含 `M-01-S1` 新增 6 个测试、`v2_modular_migration_contract_wbtest` `42704` 负控与 `pg_business_tx_and_post_commit_test` 既有 `SAVEPOINT`/`NestedDispatch` 契约）零删减、零新增失败。

## 工作者提案

- **步编号与里程碑状态**：`M-01-S2`（覆盖 `REQ-04`），`M-01` 已在设计文档标为 `待审`。
- **代码检查点提交**：`5cb5481`（`feat(runtime): accumulate BT direct-write hooks, add with_savepoint, and preserve atomic baseline snapshots`）；文档与证据提交见本步最新 HEAD。
- **修改与新增文件清单**：
  - `src/runtime/atomic_baseline.mbt`（新增）：`tx_baseline_snapshots` 键/克隆/还原、`pre_read_tx_baseline_if_needed`、`record_tx_baseline_after_atomic`、`has_tx_baseline_for_entity`、`merge_tx_baseline_snapshots_into_events`、`clear_tx_baselines_for_deleted_events`、`truncate_array`。
  - `src/runtime/controller.mbt`：`ActionWriteContext` 增补 `tx_baseline_snapshots`，在 `atomic_increment` / `atomic_compare_and_set` / `update_fact` / `delete_fact` 接入基线预读、强制 `FullSnapshot`、事件 `old_record` + `changed_keys` 合并与消费。
  - `src/runtime/business_transaction.mbt`：`BusinessTransactionScope` 增补 `direct_events` / `direct_secret_values` / `tx_baseline_snapshots` 与 `with_savepoint`；`create_fact` / `update_fact` / `delete_fact` / `create_relation` / `update_relation` / `delete_relation` 透传 `compute_dynamic_full_old_record_entities()` 并在成功后累积事件；`atomic_increment` / `atomic_compare_and_set` / `update_fact` 接入基线快照合并；`Controller::run_in_business_transaction` 提交前按序运行 Phase 1（`run_phase1_hooks_and_propagate_once`）与 Phase 2（`notify_before_commit_in_tx`），提交后对脱敏 `direct_events` 调用 `hook.after_commit`。
  - `src/runtime/pkg.generated.mbti`：由 `moon info && moon fmt` 生成，新增 `BusinessTransactionScope::with_savepoint` 签名（`BusinessTransactionScope` 已在 `src/facade.mbt` 重导出）。
  - `src/async_computations/v21_bt_hooks_and_atomic_baseline_test.mbt`（新增）：3 组 SQLite + 真实 PostgreSQL（`127.0.0.1:55439`）回归测试，覆盖直接写触发 `OutboxSpec` / `ExternalProcessSpec` / `ScheduledTriggerSpec`、混合 `bt.dispatch`（`Continue` 回滚）与外层回滚、`ActionWriteContext` + `BusinessTransactionScope` 同事务 `atomic_* + update_fact`（含 `AtomicBlindTask` 覆写 `BlindSetUpdate`、`Fired -> Pending` 重武装、二次 `update_fact` 消费、失败 CAS 不污染）、以及 `with_savepoint` 回滚裁剪与基线还原。
- **执行的验证命令、退出码与证据位置**：
  - 修复前先红证据：`moon test --target native ./src/async_computations/v21_bt_hooks_and_atomic_baseline_test.mbt` -> 退出码 `2`（2/2 失败于目标断言：`attempt_fence` `0 != 1`、`old_record.balance` `150 != 100`），见 `evidence/cycle-2/req04_before_red.txt`。
  - 修复后专项双目标回归：`moon test --target native ./src/async_computations/v21_bt_hooks_and_atomic_baseline_test.mbt` -> 退出码 `0`（3/3 通过，见 `evidence/cycle-2/req04_after_green_native.txt`）；`NODE_PATH="$PWD/node_modules" moon test --target js ./src/async_computations/v21_bt_hooks_and_atomic_baseline_test.mbt` -> 退出码 `0`（3/3 通过，见 `evidence/cycle-2/req04_after_green_js.txt`）。
  - 完整门禁：`bash scripts/ci.sh` -> 退出码 `0`（`ensure-deps.sh`、`moon fmt --check`、`moon info` 零漂移/零分叉、`moon check --deny-warn` 三目标、`src/core` `wasm-gc` 38/38、`native` 488/488、`js` 487/487，墙钟 2m29s），见 `evidence/cycle-2/m01_s2_full_ci.txt`。
- **进度量本步实测值及来源**：剩余未闭合编号要求数 `7`（`REQ-01..04` 均已实现并过门禁，剩余 `REQ-05..11`，待验收者独立核验确认）。
- **实际投入**：活动墙钟约 16 分钟（含一次服务重启恢复及完整 `bash scripts/ci.sh` 2m29s）；外部费用 `USD 0`。
- **下一步请求**：由独立验收者执行圈 `c=2` 验收（验证 `M-01-S2` 与整个 `M-01` 里程碑），通过后推进至 `M-02-S1`。
- **向主 agent 提过的问题与回答**：无。
