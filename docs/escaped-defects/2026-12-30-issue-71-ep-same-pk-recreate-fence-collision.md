# ExternalProcess 宿主物理删除后同 PK 重建导致 `_ep_fence_<proc>` 归零并与历史 `op_idempotency_key` 冲突而被静默丢弃

```escaped-defect
issue: #71
tier: full
mechanism: concurrency-race
module: sql_compiler
lanes: contract, pg
status: closed
fix-commit: dc6fa873b7a5648a33ede2caabac08ffda249729
```

同机制既有条目：`grep -l 'mechanism: concurrency-race' docs/escaped-defects/*.md` 命中 4 条（`2026-12-23-cleanup-acts-on-a-definition-it-did-not-admit.md`、`2026-12-24-a-due-trigger-dispatches-after-it-was-taken-away.md`、`2026-12-24-a-list-changed-during-the-call-changes-what-the-call-does.md`、`2026-12-24-a-task-that-has-been-applied-takes-another-result.md`），将在 PR 描述中点出。

## Escaped defect

- 症状：
  1. 宿主行 `(H, id='h1')` 首次创建并触发 `ExternalProcessDecl` 时，宿主表隐藏围栏列 `"_ep_fence_<proc>"` 从 `0` 自增至 `1`，写入 `"_ExternalProcessAttempt_"` 行 `(attempt_fence = 1, op_idempotency_key = sha256(proc:h1:1))`。
  2. 当该尝试结算（`status = 'settled'`）或因宿主物理删除被终止（`status = 'settled', settled_outcome = 'host_deleted'`）后，历史记录按设计保留在 `"_ExternalProcessAttempt_"` 中。
  3. 之后以同一主键 `'h1'` 重新创建宿主行（无论跨事务还是同事务 `Delete + Birth`）时，新宿主行的 `"_ep_fence_<proc>"` 归零，推进围栏后仍得到 `1`，与历史记录产生完全相同的 `op_idempotency_key = sha256(proc:h1:1)`，在 `ExternalProcessEnqueueBatch` 的 `ON CONFLICT ("op_idempotency_key") DO NOTHING` 处被静默丢弃，导致新创建的宿主行无任何待执行尝试。
- 证据（测试输出 / SQL 与参数 / 数据库行 / plan / 错误值）：
  - 在基线 `f1d5642d` 上运行 `bash scripts/escape-proof.sh engine f1d5642d 'issue_71*'`：
    重建同 PK 宿主 `'h1'` 后，查询 `"i71_job"."_ep_fence_ep71_run"` 返回 `Some(Int(1))` 而非 `Some(Int(2))`（`FAILED: Some(Int(1)) != Some(Int(2))`），且 `ExternalProcessEnqueueBatch` 新尝试被静默丢弃。
  - 在基线 `f1d5642d` 上运行 `bash scripts/escape-proof.sh sql_compiler f1d5642d 'issue_71*'`：
    `compile_external_process_bump_fence_batch_op` 生成 `SET "_ep_fence_ep71_primary" = h."_ep_fence_ep71_primary" + 1`，未查询 `"_ExternalProcessAttempt_"` 历史最大围栏。
  - 现有测试 `src/engine/phase4_s12_r3_a02_b02_b03_b05_pg_test.mbt`（`r3_b02_pg`）中 `ep_active` 声明了 `trigger_on_born=true`，同事务 `del_then_kob` 重建 `r1` 时本应武装 fence=2 的新尝试，却因该缺陷静默丢弃而被测试夹具固化为 `assert_eq(ep_r1.length(), 1)`。
- 层：`sql_compiler`（`src/sql_compiler/async_sql.mbt` 的 `compile_external_process_bump_fence_batch_op`）。
- 根因（机制，而不是看得见的失败）：
  - `compile_external_process_bump_fence_batch_op` 仅以当前宿主行上的 `h."_ep_fence_<proc>" + 1` 作为新围栏值，隐含假设宿主行永不被物理删除后同 PK 重建；
  - 一旦宿主行被物理删除并同 PK 重建，宿主列围栏归零，而 `"_ExternalProcessAttempt_"` 作为持久化历史表仍保留原 `(process_name, host_entity, host_id, attempt_fence)` 及唯一键 `op_idempotency_key`，破坏了围栏全局单调递增不变量。
  - 根因修复将 `compile_external_process_bump_fence_batch_op` 统一改为：
    `GREATEST(h."_ep_fence_<proc>", COALESCE((SELECT a."attempt_fence" FROM "_ExternalProcessAttempt_" AS a WHERE a."process_name" = <proc_lit> AND a."host_entity" = <ent_lit> AND a."host_id" = h."id" ORDER BY a."attempt_fence" DESC NULLS LAST LIMIT 1), 0)) + 1`，
    命中 `idx__ExternalProcessAttempt__host_fence`（前导三列 `("process_name", "host_entity", "host_id")` 等值匹配 + 第四列 `"attempt_fence"` 逆序 `LIMIT 1`），既保证跨物理删除同 PK 重建的单调递增与唯一键不冲突，又保持单参数 `$1::text[]` 与 `0 Seq Scan` 契约。
- 最近的现有测试（路径）：
  - `src/sql_compiler/sql_compiler_test.mbt`（`m03_s32 sql_compiler: ...`）
  - `src/engine/phase4_s12_r3_b01_pg_test.mbt`（`r3_b01_pg: ...`）
  - `src/engine/phase4_s12_r3_a02_b02_b03_b05_pg_test.mbt`（`r3_b02_pg: ...`）
- 逃逸证明（escape-proof 命令与结果）：
  - `bash scripts/escape-proof.sh sql_compiler f1d5642d 'm03_s32 sql_compiler*'` → `Total tests: 1, passed: 1, failed: 0. ESCAPE-PROOF: green`
  - `bash scripts/escape-proof.sh engine f1d5642d 'r3_b01_pg*'` → `Total tests: 1, passed: 1, failed: 0. ESCAPE-PROOF: green`
  - `bash scripts/escape-proof.sh engine f1d5642d 'r3_b02_pg*'`（修复夹具前）→ `Total tests: 1, passed: 1, failed: 0. ESCAPE-PROOF: green`
- 逃逸类别与子类：B1 缺维度（同时 `phase4_s12_r3_a02_b02_b03_b05_pg_test.mbt` 的 `r3_b02_pg` 存在 A6 夹具漂移）。
- 类别依据：已有 EP 生命周期测试分别验证了正常重试/结算、物理删除终止孤儿尝试（`r3_b01_pg`）与同事务删除重建（`r3_b02_pg`），但未验证「历史尝试落表 → 宿主物理删除 → 同 PK 重建后新尝试成功武装且围栏单调递增」这一生命周期维度；且 `r3_b02_pg` 的 `ep_r1.length() == 1` 夹具恰好被该静默丢弃掩盖（A6 漂移），本次同步修正为断言 fence=1 `host_deleted` + fence=2 `pending`。
- 要补的覆盖（层、推导方法、目标文件）：
  - `src/sql_compiler/issue_71_ep_fence_sql_test.mbt`（`issue_71_sql`，native / js / wasm-gc）：校验主进程与补偿进程 `compile_external_process_bump_fence_batch_op` 生成的 SQL 均通过 `idx__ExternalProcessAttempt__host_fence` 前导三列查询历史最大围栏并保持 `$1::text[]` 单参数，且校验单引号转义。
  - `src/engine/issue_71_ep_fence_pg_test.mbt`（`issue_71_pg`，PG 18.7 native + js）：覆盖 (a) settled → delete → recreate + 迟到 fence=1 拦截 + fence=2 正常结算；(b) pending / processing → delete（`host_deleted`）→ 多代同 PK 重建（fence 1 → 2 → 3）；(c) 同事务 `Delete + Birth`；(d) 迟到成功补偿进程（`compensation_process_name`）跨删除重建；(e) 5,000 行 ANALYZEd 表 `EXPLAIN (FORMAT JSON)` 验证 `0 Seq Scan` 且命中 `idx__ExternalProcessAttempt__host_fence`。
  - `src/engine/phase4_s12_r3_a02_b02_b03_b05_pg_test.mbt`（`r3_b02_pg`）：修正 A6 漂移夹具，验证 `ep_r1` 保留 fence=1 `settled/host_deleted` 并新增 fence=2 `pending`。
- 类别普查（修复后；全量 `_ep_fence_*` 推进点与 `_ExternalProcessAttempt_` 写入路径普查）：

  | 位置 / 路径 | 角色 | 是否推进 `_ep_fence_*` / 计算 `op_idempotency_key` | 修复后状态 |
  |---|---|---|---|
  | `src/sql_compiler/async_sql.mbt` `compile_external_process_bump_fence_batch_op` | 唯一围栏递增 SQL 编译器 | 是（唯一写者；统一查询 `_ExternalProcessAttempt_` 历史最大围栏） | covered |
  | `src/engine/outbox_timer.mbt` `apply_outboxes_and_timers_in_tx` | 常规 EP 武装（born / state / pred，含同事务 delete+recreate） | 调用 `compile_external_process_bump_fence_batch_op(ep)` + `compute_external_process_op_key` | covered |
  | `src/engine/causal_external_process.mbt` `execute_settle_external_process_in_tx` | 迟到成功补偿 EP 武装（`compensation_process_name`） | 调用 `compile_external_process_bump_fence_batch_op(comp_ep)` + `compute_external_process_compensation_key` | covered |
  | `src/engine/causal_external_process.mbt` `execute_settle_external_process_in_tx`（未声明独立 `comp_ep` 的内联补偿） | 迟到成功内联补偿 | 复用主尝试已单调递增的 `attempt_fence` 计算 `compensation_idempotency_key` | covered |
  | `src/sql_compiler/ivm_sql.mbt` `compile_plan` | 预编译 `external_process_ops` | 调用 `compile_external_process_bump_fence_batch_op(ep)` | covered |

- red-first 证明（修复后；命令与结果）：
  - `bash scripts/escape-proof.sh sql_compiler f1d5642d 'issue_71*'` → `Total tests: 2, passed: 0, failed: 2. ESCAPE-PROOF: red [test-failure]`
  - `bash scripts/escape-proof.sh engine f1d5642d 'issue_71*'` → `Total tests: 1, passed: 0, failed: 1. ESCAPE-PROOF: red [test-failure]`
  - `bash scripts/escape-proof.sh --target native engine f1d5642d 'r3_b02_pg*'`（修正 A6 夹具后）→ `Total tests: 1, passed: 0, failed: 1. ESCAPE-PROOF: red [test-failure]`
  - `bash scripts/escape-proof.sh --target native sql_compiler HEAD 'issue_71*'` → `Total tests: 2, passed: 2, failed: 0. ESCAPE-PROOF: green`
  - `bash scripts/escape-proof.sh --target js sql_compiler HEAD 'issue_71*'` → `Total tests: 2, passed: 2, failed: 0. ESCAPE-PROOF: green`
  - `bash scripts/escape-proof.sh --target wasm-gc sql_compiler HEAD 'issue_71*'` → `Total tests: 2, passed: 2, failed: 0. ESCAPE-PROOF: green`
  - `bash scripts/escape-proof.sh --target native engine HEAD 'issue_71*'` → `Total tests: 1, passed: 1, failed: 0. ESCAPE-PROOF: green`
  - `bash scripts/escape-proof.sh --target js engine HEAD 'issue_71*'` → `Total tests: 1, passed: 1, failed: 0. ESCAPE-PROOF: green`
  - `bash scripts/escape-proof.sh --target native engine HEAD 'r3_b02_pg*'` → `Total tests: 1, passed: 1, failed: 0. ESCAPE-PROOF: green`
- 最小 schema 复现（下游报告时必填）：不适用（Round-4 内部对抗审计发现）。
- 依赖缺陷（仅 C2）：不适用。
