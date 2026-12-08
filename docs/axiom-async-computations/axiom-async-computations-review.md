# 设计评审账本

跨轮追加，不覆盖。类别：blocking（阻塞）、note（注意事项）、out-of-scope（范围外）。状态：open、closed、rebutted、note。

| id | 轮次 | 类别 | 攻击对象 | 后果或内容 | 状态 | 处置说明 |
|---|---|---|---|---|---|---|
| N-01 | d0 | note | D-01 | PostgreSQL 下 _AsyncTask_* 衍生索引名（freshness_id / host_status）亦须遵守 63 字节 NAMEDATALEN 限制，建表时应经 SchemaDialect::validate_identifier_length 校验或采用有界命名，防止长任务表名触发 PG 静默截断或冲突。 | note | |
| N-02 | d0 | note | D-02 | Scheduler::propagate_with_async_hooks 在 handles 为空时亦不应跳过 on_mutations_propagated，且 src/runtime/{controller,business_transaction,retention}.mbt 中全部 sched.propagate 调用点（含 StorageTransactionScope::create_fact）均应统一接入 propagate_with_async_hooks。 | note | |
| N-03 | d0 | note | D-04 | handle_async_return Step 7 建议在调用 RuntimeHook::before_commit 之前将任务行更新为 status='applied'（例如先更新状态或将传播与 before_commit 拆步），确保 before_commit 观察者看到一致的提交前任务终态。 | note | |
| OOS-01 | c5 | out-of-scope | src/activity (state.mbt:5-20, types.mbt:201-256) | origin/main (9841612, Q-05 PR #1 a99999d) 既有包 src/activity 的两处无 mut/无 Ref 递归值树声明（SeqStateData <-> NodeStateData 经 Array[SeqStateData]，Activity <-> ActivityGroup 经 Array[ActivityGroup]/Array[Activity]）在 check_q06_gates.mjs（及 origin/main 既有的 check_q03_gates.mjs）上触发 2 项 PERCEUS_MUTABLE_CYCLE；在纯净未修改 origin/main 上原样复现（MAIN_GATES_EXIT=1），且 REQ-08 严禁本任务修改 src/activity/**。按概念 8 判为范围外不阻塞，登记给 src/activity（Q-05 后续 Perceus 卫生跟进，目标 v1 发布前评估 ReadOnlyArray 或 Arena 化）。 | note | |


## [d0] 首次立项独立评审结论：通过

- **评审结论**：`通过`（`0` 项阻塞问题，`3` 项非阻塞注意事项 `N-01..N-03`）。
- **四项评审条件逐条核验**：
  1. **无未反驳的阻塞问题**：逐条核验 `D-01..D-06` 与仓库真实源码（`src/core/computation.mbt`、`src/driver/{pg_native,pg_js}.mbt`、`src/driver/pkg.generated.mbti`、`src/storage/relation_writes.mbt`、`src/runtime/{protocol,scheduler,controller,business_transaction,transaction_retry,retention}.mbt`、`scripts/ci.sh`）及权威参考 `/Users/camus/Work/interqat/interaqt/src/runtime/{Scheduler.ts,Controller.ts}`、`tests/runtime/asyncTaskRetention.spec.ts`：
     - `D-01` 单调整数主键（SQLite `INTEGER PRIMARY KEY AUTOINCREMENT` / PG `BIGSERIAL PRIMARY KEY`）经 `r01` 实证零复用，且确认 `pg_native.mbt` 与 `pg_js.mbt` 对 OID `20`（`int8`）均统一解码为 `SqlValue::Int(Int64)`；
     - `D-02` 纯增量 `AsyncTaskLifecycleHook` 与 `Controller`/`Scheduler` 扩展保持既有 `.mbti` 零破坏（`r02` 实证 `existingRuntimeMbtiRemovedCount = 0`），且所有权为严格单向 DAG（`Controller` 仅以方法参数传入 `handle_async_return` / `cleanup_async_tasks`），Perceus 零引用环；
     - `D-03` / `D-04` / `D-05` 完整对齐 `interaqt` 新鲜度分区与上下文物理作废解耦、1:1 宿主持链置换、孤儿停放优先于最新性校验、PG 分区升序 `FOR UPDATE` 锁序列化及 `cleanup_async_tasks` 终态限制与防陈旧复活分区跳过；核实 `ERStorage::update_in_tx` 与 `update_relation_in_tx` 均产出精确 `changed_keys`；
     - `D-06` 核实 `@driver.get_env` 与 `@driver.with_isolated_pg_db(..., max_connections=...)` 均已存在于 `src/driver/pkg.generated.mbti`，PG 单库 schema 重置实测耗时满足 CI 预算（`r03`：40 种子 `149.54 ms`、150 种子 `462.84 ms`、0 孤儿库）。
  2. **验收契约与编号要求确立方式完备**：3 份核心目标契约字段齐全、残余容忍均为 `0`（与 Task「价值判断」一致），`REQ-01..REQ-10` 全部写明确立方式。
  3. **真实切片运行、单位成本与估算/硬预算分离**：亲自运行 `check_q06_gates.mjs .`（`8/8` 通过，中位单包 `7.21 ms`，0 写边界违例，0 孤儿 PG 库）及 `check_q06_contracts.mjs . --contract 1 --pkg src/core`（`EXIT=1`，准确识别 `5` 缺失单元与 `0` 未知标签），复核 `evidence/d0/check_q06_contracts_slice.log`、`check_q06_gates_controls.log` 与 `docs/axiom-erstorage-views-and-fuzz/retro.md` 历史单位成本实测值，确认 `C = 7` 估算依据真实、假设明确、硬预算（0 付费调用、无时间/圈数硬上限）与估算分离。
  4. **风险清单与首里程碑竖切**：`R-01..R-03`（全部立项期义务风险）均以真实实验退休，`R-04..R-06` 均有明确消解里程碑与分支；`M-01` 为真实端到端竖切片（四作用域生命周期 + 混合交错 + 作废解耦 + 孤儿停放）。
- **状态头更新**：`status: 实现中`，`next-step` 设为 `M-01 Step 1.1`，并已在 `docs/axiom-async-computations/axiom-async-computations-acceptance.md` 写入初始「下一步要达成的结果」与预期/预计投入。

---

## [c6] 运行期复评独立评审结论：继续

- **评审结论**：`继续`（不触发 `再设计`；新增 `1` 项范围外基线登记 `OOS-01`，修订冻结判定器 `check_q06_gates.mjs` 的跨并行目录 Perceus 容器环分级口径并要求先完成正负对照资格化再执行 PR 合入；`cycle` 推进至 `6/7`，维持预计总圈数 `C = 7`）。
- **历次预期核对与任务推进审计（`d0` + `Cycle 1..5` + `Cycle 6` 在途状态）**：
  - `d0` 首次立项评审与 `Cycle 1..5` 共 5 圈实现/验收预期 **100% 全部命中**，`0` 实现缺陷、`0` 验证缺口、`0` 次再入；`M-01`（`R-04`）与 `M-02`（`R-05`）均已完成；Cycle 2/4 验收者沿用连续同口径进度量并在 Cycle 5 达终点 `12/12` 后换量 `m03-main-integration-gates-remaining(down): 4`，符合「进度量」目的；主 agent 在工作者触及冻结判定器时严守「对话边界」与「固定约束 6」，未越权答复或修改。
  - **独立核实 `Cycle 6` 合并提交 `611beb0`（`Merge remote-tracking branch 'origin/main' into axiom-async-computations`）**：
    - `git rev-list --parents -n 1 611beb0` 确认为标准双父合并提交（父 `e696c9b` + `origin/main` `9841612`，非 rebase）；
    - `git diff --name-status origin/main..HEAD` 仅含 `26` 个允许路径文件（`src/async_computations/**`、`src/runtime/**`、`docs/axiom-async-computations/**`），`git diff origin/main..HEAD -- src/activity/` 为 `0` 行，`src/runtime/pkg.generated.mbti` 仅新增 `+17` 行、既有行删除数为 `0`；
    - 合并后 `evidence/cycle-6/` 实测：`bash scripts/ci.sh` 全绿（`wasm-gc 10/10`、`native 151/151`、`js 151/151`），`check_q06_contracts.mjs --contract all --skip-gates` `12/12`（`unknownCount = 0`），`--fuzz-seeds 150 --skip-gates` `3/3`（`native 12/12`、`js 12/12`）；
    - 亲自在当前工作树运行 `check_q06_gates.mjs .`（`EXIT=1`）：除 `src/activity` 外全部 `9` 项（`src`、`src/async_computations`、`src/computations`、`src/core`、`src/driver`、`src/runtime`、`src/storage`、`boundary:write-scope`、`pg:isolation`）全绿，仅 `src/activity` 报 2 项 `PERCEUS_MUTABLE_CYCLE`：
      1. `SeqStateData -> NodeStateData -> SeqStateData (via field 'Group')`（`src/activity/state.mbt:5-20`）
      2. `ActivityGroup -> Activity -> ActivityGroup (via field 'groups')`（`src/activity/types.mbt:201-256`）
    - 亲自在**纯净未修改 `origin/main`（`9841612`）临时导出目录**运行 `check_q06_gates.mjs --skip-boundary --skip-pg`（`MAIN_GATES_EXIT=1`），并在当前树运行 `origin/main` 既有脚本 `docs/axiom-erstorage-views-and-fuzz/reference/check_q03_gates.mjs . --skip-pg`（`Q03_EXIT=1`）：两者均原样复现完全一致的 2 项 `src/activity` `PERCEUS_MUTABLE_CYCLE`；
    - 逐行审查 `src/activity/{state,types,graph}.mbt` 证实：`SeqStateData`/`NodeStateData` 与 `Activity`/`ActivityGroup` 均无 `mut` 字段、无 `Ref[...]`，运行时图 `ActivityCall` 严格采用 Arena 整数下标（`NodeId`/`SeqId`/`TransferId`），`state.mbt` 全程采用不可变 `children.copy()`/`branches.copy()` 函数式构造；触发原因在于 `findPerceusMutableCycles` 将 MoonBit `Array[...]` 容器边一概视作可变环边并无差别阻断了 `Q-06` 无权修改的并行兄弟包 `src/activity`。
- **复评两问独立判断**：
  1. **当前完成条件是否仍能以有界的工作达成？** 未修正的 `check_q06_gates.mjs` 因对 `origin/main` 不可修改的兄弟包 `src/activity` 阻断报错而无法退出 `0`；在固定约束 1 与概念 4、概念 8 允许范围内对 `check_q06_gates.mjs` 实施「不隐藏失败、不削弱本任务与核心包约束、透明登记范围外基线」的分级口径修正后，仅需本步（`M-03 Step 3.2`）与最终 `origin/main` 干净克隆验收（Cycle 7）即可有界闭环。
  2. **按其继续推进是否仍是达成任务目标的合理投入？** 是。全部 `12/12` 契约、150 种子模糊防线、5/5 真实坏真值探针与合并后全量 CI（`151/151`）均已通过，剩余仅门禁脚本口径精化与正负资格化、PR 合入及最终干净克隆核验（预计工作者 `12–18 min`、验收者 `8–12 min`）。
- **具约束力裁决（按概念 4、概念 8 与「替换证明方法与附加要求」）**：
  1. **概念 8 范围外判定与登记（`OOS-01`）**：`src/activity` 上述 2 项 `PERCEUS_MUTABLE_CYCLE` 位于 `REQ-08` 明文禁止 `Q-06` 修改的并行目录且在纯净 `origin/main` 上原样复现，判为**范围外不阻塞**；严禁 `Q-06` 修改 `src/activity/**`，已作为 `OOS-01` 登记给 `src/activity`（`Q-05` 后续 Perceus 卫生跟进，目标 v1 发布前评估 `ReadOnlyArray` 或 Arena 化）。
  2. **授权并限定 `check_q06_gates.mjs` 的精确修订口径（零削弱、零隐藏）**：
     - 保留完整发现人口（`walkMoonPkgs(srcRoot)` 全量遍历 `src/**`，未知包仍判 `UNKNOWN` 并失败）及全部通用硬门禁（DAG、`FFI`/`extern`、全局可变状态、`5432`/`iris-wt-*`、deprecated derive、`src/core` 不可变、`EMPTY_PACKAGE`、`MISSING_MBTI`、写目录边界与 PG 零孤儿库）。
     - 在 `findPerceusMutableCycles` 中严格区分两类环边：
       - **`directMutable` 环**（环上任一边含 `mut` 字段或 `Ref[...]`）：对 `src/**` **全部包**（含 `src/activity`、`src/computations`、`src/migration`）维持 **HARD FAIL (`PERCEUS_MUTABLE_CYCLE`)**。
       - **`containerOnly` 环**（无 `mut`、无 `Ref[...]`，仅经 `Array`/`FixedArray`/`Map`/`HashMap`/`HashSet`/`Set`）：对 `Q-06` 可写包（`src/async_computations`、`src/runtime`）及基础包（`src`、`src/core`、`src/driver`、`src/storage`）维持 **HARD FAIL (`PERCEUS_MUTABLE_CYCLE`)**；仅对 `REQ-08` 禁止本任务修改的并行兄弟包（`src/activity`、`src/computations`、`src/migration`）且未遭本任务修改时，**透明输出至报告顶层字段 `outOfScopeBaselineNotes`**（`code: "OUT_OF_SCOPE_CONTAINER_TREE_CYCLE"`，附 `member`、`detail`、`owner`、`nonBlockingBasis`），绝不静默丢弃，且不计入阻塞 `failed`。
     - **强制资格化证明（先证拒绝再合入）**：工作者修订 `check_q06_gates.mjs` 后，须在隔离 `/tmp` 副本执行 `4` 负向 + `1` 正向对照并留证 `docs/axiom-async-computations/evidence/cycle-6/check_q06_gates_controls.log`：(1) `src/async_computations` 注入 `Array[...]` 环 → `exit=1` (`PERCEUS_MUTABLE_CYCLE`)；(2) `src/runtime` 注入 `Array[...]` 环 → `exit=1` (`PERCEUS_MUTABLE_CYCLE`)；(3) `src/activity` 注入 `mut`/`Ref[...]` 环 → `exit=1` (`PERCEUS_MUTABLE_CYCLE`)；(4) 修改 `src/activity` 任意文件 → `exit=1` (`WRITE_BOUNDARY_VIOLATION`)；(5) 当前合并树正向运行 → `exit=0`、`failedCount=0`、`unknownCount=0` 且 `outOfScopeBaselineNotes.length == 2`。
  3. **修订设计与状态头**：已先存快照 `evidence/snapshots/review-c5`，同步更新设计文档 §2.1、§5、§6、§7 及验收记录「下一步要达成的结果」与「门禁」；`cycle` 推进至 `6/7`，`C = 7` 仍准确（5 圈实现验收 + 第 6 圈本次复评 + 第 7 圈 `origin/main` 干净克隆终验 = `7`），维持不变。

