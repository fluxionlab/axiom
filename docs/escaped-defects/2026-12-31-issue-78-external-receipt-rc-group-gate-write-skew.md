# `Engine::settle_external_receipt` 对 `ReadCommitted` 绑定交互缺少声明门控与快照前排他组门锁导致 Write Skew（方案 1A）

```escaped-defect
issue: #78
tier: full
mechanism: concurrency-race
module: ontology, plan, engine
lanes: compile, pg, concurrency
status: closed
fix-commit: 2c9aafda2e8086854f1df19277d46cba42471bca
```

同机制既有条目：`grep -l 'mechanism: concurrency-race' docs/escaped-defects/*.md` 在新增本批（`M-03-S2`）条目前共命中 6 篇既有条目（`2026-12-23-cleanup-acts-on-a-definition-it-did-not-admit.md`、`2026-12-24-a-due-trigger-dispatches-after-it-was-taken-away.md`、`2026-12-24-a-list-changed-during-the-call-changes-what-the-call-does.md`、`2026-12-24-a-task-that-has-been-applied-takes-another-result.md`、`2026-12-30-issue-71-ep-same-pk-recreate-fence-collision.md`、`2026-12-31-issue-78-mode-c-ivm-lookup-anchor-overlock.md`），归入 `#78` 跨隔离级锁序与快照边界治理。

## Escaped defect

- 症状：在 `2c9aafda` 之前，当 `Engine::settle_external_receipt` 绑定一个在静态并发规划中被分类为 `IsolationLevel::ReadCommitted` 的业务交互，并与普通并发 `Engine::dispatch` 交错竞争同一组不变量（例如单锚树或多锚组的唯一名额/最少值班人数约束）时，会稳定发生混合隔离级 Write Skew：两个并发事务在各自快照下同时通过业务前置守卫并提交，破坏互斥或配额不变量（40 轮对抗交错下 39/40 轮触发违例）。
- 证据（测试输出 / SQL 与参数 / 数据库行 / plan / 错误值）：
  - 在修复前父提交 `340202c502bb422b1c0f258ef35857562d6877aa` 上：
    1. `src/ontology/schema.mbt:1068` 的 `InteractionDecl` 未声明交互是否允许由 `settle_external_receipt` 触发；
    2. `src/plan/concurrency_plan.mbt:3196` 的 `use_no_gate` 允许单锚树 `ReadCommitted` 冲突组采用 `GroupGateMode::NoGate`（不分配 `"_Gate_Group_<gid>"`），且 Layer-2 `G_SDG` 可将单向写交互救为无门锁 `ReadCommitted + NoGate`；
    3. `src/engine/causal_external_process.mbt:674-1010`（具体在 `:867`）中，`settle_external_receipt` 事务以 `SERIALIZABLE` 开启并先执行 Step 1 `"_CausalRoot_"` UPSERT（冻结 PostgreSQL `SERIALIZABLE` 快照 $S_0$），直到 Step 4 才调用 `execute_dispatch_body_in_tx` 进而于 `src/engine/dispatch.mbt:4625` 尝试拿 `_Gate_Group_<gid>`（对 `NoGate` 则完全无锁）。在 $S_0$ 冻结之后、Step 4 之前并发提交的 `ReadCommitted` `dispatch` 写入对 $S_0$ 永久不可见，PostgreSQL SIREAD 又无法跨 `READ COMMITTED` 事务追踪 rw-antidependency，导致 Write Skew。
  - 在修复前父提交 `340202c5` 独立检出上，使用旧公开接口运行 40 轮 PG 18 对抗并发复现（`native` 与 `js` 结果一致）：
    - 单锚树组未分配 `_Gate_Group_`（`NoGate`）且与并发 `dispatch` 交错触发 `39 != 0` Write Skew；
    - 多锚组 `m01_s1: plan1a multi-anchor group settle_external_receipt vs dispatch 0 write skew (40 rounds)` 失败：`FAILED: 39 != 0`（40 轮中 39 轮违例）。
- 层：`ontology`（`src/ontology/schema.mbt`）、`plan`（`src/plan/concurrency_plan.mbt`）与 `engine`（`src/engine/causal_external_process.mbt`、`src/engine/dispatch.mbt`）。
- 根因（机制，而不是看得见的失败）：PostgreSQL 的 `SERIALIZABLE`（SSI）仅在两个事务同为 `SERIALIZABLE` 时才能追踪 rw-antidependency；当 `settle_external_receipt`（`SERIALIZABLE`）与普通 `dispatch`（`READ COMMITTED`）并发访问同一冲突组时，若 `settle_external_receipt` 在冻结快照 $S_0$（Step 1 `"_CausalRoot_"` UPSERT）之前未持有互斥组门锁，则在 $S_0$ 之后提交的 `READ COMMITTED` 写入无法被 $S_0$ 看到也不会触发 `40001`，从而形成混合隔离级 Write Skew；而单锚树 `NoGate` 组与 Layer-2 救援交互甚至没有可供排他锁定的 `"_Gate_Group_<gid>"`。
  - 修复（`2c9aafda`，方案 1A）：
    1. `src/ontology/schema.mbt:1072, 1085, 1096`（`2c9aafda`）：`InteractionDecl` 及 `InteractionDecl::new` 新增不可变公开字段 `allow_external_receipt : Bool`（默认 `false`，零破坏既有调用），并在 `Engine::settle_external_receipt` 入口对未声明交互立即抛 `EngineError::InvalidParam` Fail-Closed 拒绝；
    2. `src/plan/concurrency_plan.mbt:3200-3211, 3316-3320, 3614-3617`（`2c9aafda`）：含 `allow_external_receipt == true` 交互的冲突组在 Layer-1 强制禁用 `NoGate`（分配 `"_Gate_Group_<gid>"` 走 `Shared`/`Exclusive`，同时 100% 保留未声明单锚树的 `NoGate` 零表锁快路径）、在 Layer-2 禁止被救为无门锁 `ReadCommitted + NoGate`（留在 `in_core` `Serializable`），并在构造后静态不变量守卫中兜底校验；
    3. `src/engine/causal_external_process.mbt:876-898, 1043` 与 `src/engine/dispatch.mbt:4559, 4603, 4628`（`2c9aafda`）：在 `settle_external_receipt` 事务 Step 0b（紧接 `_Gate_Erasure_*` `SHARE` 之后、严格在 Step 1 `"_CausalRoot_"` UPSERT 冻结快照 $S_0$ 之前）对 `ReadCommitted` 绑定交互获取 `LOCK TABLE "_Gate_Group_<gid>" IN EXCLUSIVE MODE`，并在 Step 4 通过 `preacquired_exclusive_group_gate=true` 跳过重复加锁且置 `effective_exclusive_group_gate = true`（`Serializable` 绑定交互保持 `ErasureGates < "_CausalRoot_" < "_ExternalReceipt_" < SCC Gates` 锁序不变，全局锁序 `_Gate_Erasure_ < _Gate_Group_ < "_CausalRoot_" < "_ExternalReceipt_" < _Gate_Scc_ < 业务行` 严格无环）。
- 最近的现有测试（路径）：
  - `src/plan/m03_s1_concurrency_plan_test.mbt`（`m03_s1_04`）
  - `src/engine/m03_s32_causal_root_receipt_external_process_test.mbt`（`m03_s32_02`）
- 逃逸证明（escape-proof 命令与结果）：
  - 在修复前父提交 `340202c5` 独立检出上运行最近既有测试：
    - `moon test --target native ./src/plan -f '*m03_s1_04*'` → `Total tests: 1, passed: 1, failed: 0.`（green）
    - `moon test --target native ./src/engine -f '*m03_s32_02*'` → `Total tests: 1, passed: 1, failed: 0.`（green）
- 逃逸类别与子类：B1 缺维度。
- 类别依据：既有 `m03_s32_*` 测试仅验证了串行或同为 `Serializable` 事务下的外部回执仲裁与幂等，`m03_s1_04` 仅验证了普通 `dispatch` 的单锚树 `NoGate` 判定，从未覆盖 `settle_external_receipt`（`SERIALIZABLE`）绑定 `ReadCommitted` 交互与并发 `Engine::dispatch`（`READ COMMITTED`）交错竞争的混合隔离级维度。
- 要补的覆盖（层、推导方法、目标文件）：
  - `src/plan/m01_s1_plan1a_external_receipt_test.mbt`（4 项规划单测，`native`/`js`/`wasm-gc`）：覆盖单锚树未声明保留 `NoGate` vs 声明后分配 `Shared`、单诞生组禁 `NoGate`、多锚组分配 `Shared`、以及 Layer-2 禁止救援 `allow_external_receipt=true`。
  - `src/engine/m01_s1_plan1a_external_receipt_concurrency_test.mbt`（5 项 PG 18 并发与契约测试，`native` + `js`）：覆盖单锚树 40 轮与多锚组 40 轮 `settle_external_receipt` vs `dispatch` 0 Write Skew / 0 死锁、未声明交互 Fail-Closed 拒绝 + 非回执单锚树保留 `NoGate`、RC 回执与跨组 EP 结算 16 轮 4 路并发全局锁序 0 死锁，以及 `Serializable` 绑定交互保留既有 `"_CausalRoot_"` 锁序。
- 类别普查（修复后；全仓 `settle_external_receipt` 调用点、冲突组分类路径与隔离级交互矩阵普查）：

  | 入口 / 分类路径 | 行为与守卫 | 状态 |
  |---|---|---|
  | `src/ontology/schema.mbt` (`InteractionDecl` / `InteractionDecl::new`) | 全仓 1250 处构造点零结构体字面量；默认 `allow_external_receipt=false`，仅 3 个既有回执测试交互（`verify_profile_note`、`on_pay_ok`、`pay_order`）显式声明 `true` | covered（`m01_s1_plan` + 全仓编译） |
  | `src/plan/concurrency_plan.mbt` Layer-1 `use_no_gate`（单锚树 / 单诞生组） | 组内含 `allow_external_receipt=true` 时强制禁 `NoGate` 分配 `_Gate_Group_<gid>`；未含时 100% 保留 `NoGate` | covered（`m01_s1_plan` + `m01_s1`） |
  | `src/plan/concurrency_plan.mbt` Layer-2 `in_core` & 构造后不变量守卫 | `allow_external_receipt=true` 禁止被 Layer-2 救为 `ReadCommitted + NoGate`，守卫断言兜底回退 `Serializable` | covered（`m01_s1_plan`） |
  | `Engine::settle_external_receipt` 入口校验（`interaction_name=Some`） | 未声明 `allow_external_receipt=true` 立即抛 `InvalidParam` Fail-Closed；与 `external_process_settlement` 静态互斥 | covered（`m01_s1`） |
  | `Engine::settle_external_receipt` Step 0b（`ReadCommitted` 绑定交互） | `_Gate_Erasure_ (SHARE) < _Gate_Group_ (EXCL) < "_CausalRoot_"` 严格在快照 $S_0$ 前获锁；遇到意外 `NoGate` 抛 `SafetyViolation` | covered（`m01_s1` 40 轮 × 2 + 16 轮） |
  | `Engine::settle_external_receipt` Step 4（`Serializable` 绑定交互） | Step 0b 不碰 `_Gate_Group_`，Step 4 按既有 `_Gate_Erasure_ < "_CausalRoot_" < "_ExternalReceipt_" < _Gate_Scc_` 执行 | covered（`m01_s1` 16 轮） |

- red-first 证明（修复后；命令与结果）：
  - 说明：因 `2c9aafda` 在 `src/ontology/schema.mbt` 新增了公开字段 `allow_external_receipt`，在 `340202c5` 上运行整包 `escape-proof.sh` 会因新测试引用该字段而报 `red [compile-failure]`；按协议在 `340202c5` 独立检出上使用旧公开接口的单文件黑盒复现（去掉 `allow_external_receipt=true` 实参）运行 40 轮对抗并发测试取得真实 `red [test-failure]`：
  - 修复前 `340202c5`（旧接口单文件黑盒复现，`native` 与 `js`）：
    - `moon test --target native ./src/engine -f '*m01_s1: plan1a*'` → 单锚树无组门锁（且跳过门锁检查直接并发时 `39 != 0` Write Skew），多锚组 `FAILED: 39 != 0`，`Total tests: 2, passed: 0, failed: 2.`（exit `2`，`red [test-failure]`）
    - `NODE_PATH="$PWD/node_modules" moon test --target js ./src/engine -f '*m01_s1: plan1a*'` → `Total tests: 2, passed: 0, failed: 2.`（exit `2`，`red [test-failure]`）
  - 修复后（`HEAD`）：
    - `bash scripts/escape-proof.sh --target <native|js|wasm-gc> plan HEAD '*m01_s1_plan:*'` → 三目标均 `Total tests: 4, passed: 4, failed: 0. ESCAPE-PROOF: green`
    - `bash scripts/escape-proof.sh --target <native|js> engine HEAD '*m01_s1:*'` → 双目标均 `Total tests: 5, passed: 5, failed: 0. ESCAPE-PROOF: green`
- 最小 schema 复现（下游报告时必填）：不适用（`#78` 深度架构安全审查发现）。
- 依赖缺陷（仅 C2）：不适用。
