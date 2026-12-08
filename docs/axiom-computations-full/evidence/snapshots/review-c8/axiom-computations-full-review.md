# 设计评审账本

跨轮追加，不覆盖。类别：blocking（阻塞）、note（注意事项）、out-of-scope（范围外）。状态：open、closed、rebutted、note。

| id | 轮次 | 类别 | 攻击对象 | 后果或内容 | 状态 | 处置说明 |
|---|---|---|---|---|---|---|
| B-01 | d0 | blocking | D-05 & R-02（ScopedSequence 调度触发、allow_manual_value 校验与冻结接口退休） | 核查冻结源码 src/runtime/scheduler.mbt、src/runtime/protocol.mbt、src/runtime/controller.mbt 与 src/core/property.mbt 发现两处同源冲突：(1) D-05 规定 ScopedSequenceHandle 为 EventBased、data_dep_sources()=[]、event_dep_sources()=[]，声称仅由 Scheduler 在 initialize_all 与 Phase A 触发 compute_full(ctx, Some(rid)) 并在目标字段已有非空值时按 spec.allow_manual_value 校验（false 抛 ComputationFailed，true 校验合法数值并保留）。但 src/runtime/scheduler.mbt:823-836（initialize_all）与 937-941（propagate Phase A，EventBased 下 is_view_reentry_recompute==false）均仅在 row.get(property) 为 None 或 Null 时调用 compute_full，遇到非空值直接跳过；且因 event_dep_sources()=[]，Phase B apply_event 亦永不执行，导致该非空校验分支在 Scheduler 真实路径下完全不可达（经 storage.create_in_tx + Scheduler::propagate 写入手工值时 allow_manual_value=false 会静默放行而非拒绝）。(2) src/core/property.mbt:252-254（is_derived 对全部 computation: Some(_) 返回 true）与 src/runtime/protocol.mbt:435-438,517-543（DerivedFieldGuard::check_write）在 Controller::create_fact / ActionWriteContext::create_fact 入口对 ScopedSequence(allow_manual_value=true) 无任何豁免，传入任何手工值均在进入 Scheduler 前即抛出 DerivedFieldWriteForbidden，而 REQ-10 与 Task 价值判断第 4 条严禁本任务修改 src/core/ 与 src/runtime/。(3) R-02 仅凭既有 runtime/storage 测试日志即标为已退休，未核验 ScopedSequence.allow_manual_value 等新增算子在冻结 Scheduler/DerivedFieldGuard 下的真实可达性。后果：关键技术主张（D-05 与 R-02）与冻结源码直接矛盾，导致 REQ-05（承重核心目标 2）与 Q04-C2-Q1 的 allow_manual_value 验收口径在 M-02 无法按设计达成并在独占写边界下引发方案变更与跨里程碑再入返工。同类检查范围：全部 12 种算子在冻结 Scheduler::initialize_all、Scheduler::propagate Phase A/B 与 DerivedFieldGuard 下的写入、触发与空/非空分支可达性；修订须重新给出 ScopedSequence 在 Scheduler::propagate 下可达的校验机制（避免死代码与 Phase A 重复触发），按 Task 价值判断第 4 条界定 Q04-C2-Q1 在独占写边界内的真实可验证路径并对接范围外项 O-01，同时以覆盖全部 12 算子冻结路径的核验证据重新审定 R-02。 | closed | d1: 修：已重构 D-05（Phase A 空值自动发号 + Phase B 经 event_dep_sources=[host_entity] 检查原始创建快照 create_event.record.get(property) 实现真实可达的 allow_manual_value 校验且零重复发号）、对齐 REQ-05/Q04-C2-Q1/M-02 与范围外项 O-01 的独占写边界口径，并完成全部 12 算子冻结路径逐项源码核查更新 R-02（evidence/d1/frozen_12_operators_audit.log）。 |
| O-01 | d0 | out-of-scope | src/runtime/protocol.mbt（DerivedFieldGuard 缺少对 ScopedSequence allow_manual_value=true 的创建期放行） | src/core/property.mbt:252-254 将挂载 ScopedSequence 的属性一概判为 derived，src/runtime/protocol.mbt:435-438,517-543 的 DerivedFieldGuard::from_schema/check_write 未对 allow_manual_value=true 做创建期豁免，导致经 Controller::create_fact / ActionWriteContext::create_fact 传入合法手工序号会被 DerivedFieldWriteForbidden 拦截。因 Q-04 并行 worktree 独占写边界严禁改动 src/runtime/**，按 Task 价值判断第 4 条登记为范围外上游接口缺口，供后续具备 src/runtime/ 写权限的集成阶段（如 Q-08）统一补齐。 | note | |
| N-01 | d0 | note | D-03（Transform DataTrack 派生 Relation 的删除/更新追踪键） | ERStorage::delete_relation_in_tx(tx, rel_name, source_id, target_id, events) 按 (source_id, target_id) 删除关系边而非按 link_id，且 InlineForeignKey 布局无独立连接表行；D-03 对派生 Relation 在 _RealDictionary_ 中除 link_id 外应保存结构化 (link_id, source_id, target_id) 映射以确保增删改对齐与孤儿边清理对两种布局均生效。 | note | |
| N-02 | d0 | note | D-06（Custom 同时声明 data_deps 与 event_deps 时的调度归类） | src/core/computation.mbt:400 定义 Custom 仅在 event_deps 非空且 data_deps 为空时 is_event_based()=true，而 src/runtime/scheduler.mbt:576-599 按 kind() 仅路由单一订阅表；实现 CustomHandle 时对双非空声明需明确归类策略（合并进 data_dep_sources 或显式 fail-fast 报错），避免 event_deps 静默不触发。 | note | |
| B-02 | c4 | blocking | R-02 | 立项设计 §1（第 21 行）与 R-02（第 150 行）声称全仓仅 src/computations/computations_test.mbt:74 存在 Q-01 Unsupported 占位断言，但独立复评亲自复跑 moon test -v --target native src/vertical_spine_e2e_test.mbt（EXIT=2，4/5 pass，第 2728 行失败）并核查 origin/main（7bcc2fc）证实：根包 src/vertical_spine_e2e_test.mbt:2597-2765（Q-01 提交 439ed55）显式断言全部 10 个 Q-04 算子在 @computations.build_computation_handle 以及常规 Order/Summation Schema 在 @computations.builtin_computation_registry + Controller::build_source_map(strict=true) 上返回 RuntimeError::Unsupported。后果：核心目标 1/2 与 REQ-01..07（实现全部 12 算子且 strict=true 零 Unsupported）、核心目标 3 与 REQ-10/REQ-11（全仓 bash scripts/ci.sh 退出码 0 并合入 main）、以及核心目标 3/REQ-10/Task 价值判断第 4-5 条/设计 §7 硬预算（严禁修改根包 src/*.mbt，其它子包文件改动硬上限为 0）三者形成严格逻辑互斥，在不改变用户范围授权或前置更新 origin/main 的情况下无法完成任务，按固定约束 1 与 5 须判停止尝试交负责人裁决。 | closed | 负责人授权按方案 A 恢复：主仓 origin/main 提交 9841612 已将 src/vertical_spine_e2e_test.mbt:2611-2764 解耦为空 ComputationRegistry 严格 Unsupported 校验（保留原契约意图），并合入本分支 axiom-computations-full；全仓按符号普查确认无其它根包/子包 Q-04 Unsupported 占位断言，check_q04_gates.mjs writeBoundary.violations=[] 且全仓 bash scripts/ci.sh 通过。 |
| O-02 | c4 | out-of-scope | src/vertical_spine_e2e_test.mbt:2611-2764（根包 Q-01 遗留占位测试阻碍 Q-04 通过全仓 bash scripts/ci.sh） | 根包 src/vertical_spine_e2e_test.mbt:2611-2764 断言全部 10 个 Q-04 算子及 Summation 严格注册返回 RuntimeError::Unsupported，而 Q-04 独占写边界与硬预算（0）严禁改动根包 src/*.mbt；核实 Q-05 已合入 main（7bcc2fc）且在途并行任务 Q-06（axiom-async-computations）未改动根包 src/，零并行文件冲突。恢复须由负责人二选一：（方案 A 推荐）在 origin/main 先行清理或更新该过时 Q-01 占位断言后再让 Q-04 merge origin/main 恢复；或（方案 B）在 Task 与硬预算中显式授予 Q-04 修改单文件 src/vertical_spine_e2e_test.mbt 的范围豁免（同步更新 check_q04_gates.mjs）。 | note | |

## [Design Round 0] 独立评审结论：`需要修订`

- **四条件逐项核验**：
  1. **无未反驳的阻塞问题**：**未满足**。存在 1 项带冻结源码核实证据的阻塞问题（`B-01`：`D-05` `ScopedSequence` 调度触发与 `allow_manual_value` 校验协议和冻结 `Scheduler`/`DerivedFieldGuard` 直接冲突，且 `R-02` 漏验该冻结路径即标 `已退休`）；另登记 1 项范围外上游接口缺口（`O-01`）与 2 项非阻塞注意事项（`N-01`、`N-02`）。
  2. **核心目标契约与编号要求确立方式齐全**：**满足**。全部 3 份核心目标验收契约字段完整、残余容忍与 Task「价值判断」一致，`REQ-01..REQ-11` 均有清晰的可执行确立方式（注：`Q04-C2-Q1` 的 `allow_manual_value` 可验证路径须随 `B-01` 修订一并明确对齐冻结边界）。
  3. **真实切片运行、单位成本与估算/硬预算分离**：**满足**。独立评审亲自重跑 `check_q04_gates.mjs .`（`exit=0`，`discovered=6`，`passed=8`，`failed=0`，`unknown=0`，单包中位 `7.04 ms`，总耗时 `134.84 ms`，`git:write-boundary` 与 `pg:isolation` 均通过）与 `check_q04_contracts.mjs . --contract all`（`0/18`，`unknownCount=0`，`native 12/12 (46.16 ms)`，`js 12/12 (143.26 ms)`，总耗时 `348.71 ms`），并核实 `Q-03` `retro.md:809,863-868` 实测数据完全吻合；估算 `C = 8` 标注了假设与核对点，硬预算独立列明。
  4. **风险清单消除方式、立项期义务退休与首里程碑竖切**：**部分未满足**。`R-01` 实测证据充分、`R-03..R-06` 消除方式清晰、`M-01` 为真实端到端竖切片；但 `R-02` 属立项期义务，仅运行既有测试即标为 `已退休`，漏检了 `ScopedSequence.allow_manual_value` 在冻结 `Scheduler` 与 `DerivedFieldGuard` 下的冲突（见 `B-01`）。
- **结论**：`需要修订`（`design-round` 已通过 `cycle.mjs` 推进至 `1/3`）。请主 agent 存 `design-d1` 快照后处置 `B-01`（重构 `D-05` 使 `ScopedSequence` 非空手工值校验在 `Scheduler::propagate` 下真实可达且避免 Phase A 重复触发，按 Task 价值判断第 4 条界定 `Q04-C2-Q1` 在独占写边界内的可验证口径并衔接 `O-01`，以及以覆盖全部 12 算子冻结路径的核查证据重新确认 `R-02`），完成后重新提请首次立项独立评审。

## [Design Round 1] 独立评审结论：`通过`

- **上轮 `open` 阻塞项核验（`diff design-d1`）**：
  - `B-01`（`closed` → **核验通过**）：
    1. **冻结 `Scheduler` 拓扑与 Phase A/B 可达性亲自复核**：查阅 `src/runtime/scheduler.mbt:59-74,193-244,360-368,575-601,912-966,1041-1053` 与 `src/storage/er_storage.mbt:721-732`，确认 `ScopedSequenceHandle` 订阅 `event_dep_sources = [host_entity]` 不会产生同实体兄弟属性伪循环或视图自循环（`ce != e` 防护生效），且 `ERStorage::create_in_tx` 发射的 `Create` 事件中 `record = Some(created.clone())` 保持 Phase A 写入前的原始创建快照；因此空值创建走 Phase A 自动发号、Phase B 见原始快照为 `None | Null` 立即 `Skip`（零重复发号），而经 `ERStorage::create_in_tx` + `Scheduler::propagate` 写入非空手工值时 Phase A 跳过、Phase B 必然触达 `apply_event` 执行 `allow_manual_value` 校验与回滚，原不可达死代码彻底消除。
    2. **独占写边界口径与 `O-01` 衔接核验**：`D-05`、`REQ-05`、`Q04-C2-Q1`（`check_q04_contracts.mjs:100-103`）与 `M-02 Step 2.2` 已统一明确双路径验证（`Controller::create_fact` 常规发号 + `DerivedFieldGuard` 拦截；`ERStorage::create_in_tx` + `Scheduler::propagate` 覆盖 `allow_manual_value = false/true` 完整分支），并清晰衔接范围外上游接口缺口 `O-01`，零越界修改冻结子包。
    3. **全部 12 算子冻结路径核查与 `R-02` 复核**：核对 `evidence/d1/frozen_12_operators_audit.log` 与 `src/core/computation.mbt:1-413`，全部 12 种 `ComputationSpec` 在冻结 `Scheduler`、`DerivedFieldGuard` 与 `ERStorage` 下的路由与约束边界均已逐项查实，`N-01`/`N-02` 已纳入 `R-02` 说明，`R-02` 退休证据充分。
- **四条件逐项核验**：
  1. **无未反驳的阻塞问题**：**满足**（`B-01` 核验闭合，无新增阻塞问题）。
  2. **核心目标契约与编号要求确立方式齐全**：**满足**（3 份核心目标契约字段完整、残余容忍与 Task 价值判断一致，`REQ-01..REQ-11` 确立方式齐全且与独占写边界自洽）。
  3. **真实切片运行、单位成本与估算/硬预算分离**：**满足**（本轮独立重跑 `check_q04_gates.mjs .` 退出码 `0`，`passed=8/8`、`unknown=0`、单包中位 `7.14 ms`、总耗时 `140.02 ms`、`git:write-boundary` 与 `pg:isolation` 全绿；重跑 `check_q04_contracts.mjs . --contract all` 实测 `0/18`、`unknownCount=0`、`native 12/12 (48.11 ms)`、`js 12/12 (143.49 ms)`、总耗时 `349.20 ms`；估算 `C = 8` 标明假设与下一次核对点，硬预算独立列明）。
  4. **风险清单消除方式、立项期义务退休与首里程碑竖切**：**满足**（立项期义务 `R-01`/`R-02` 均已以实测与源码普查退休，`R-03..R-06` 均有明确消除里程碑与分支，`M-01` 为真实端到端竖切片）。
- **结论**：`通过`。已通过 `cycle.mjs` 将状态头推进为 `status: 实现中`、`next-step: M-01 Step 1.1`，并在验收记录 `docs/axiom-computations-full/axiom-computations-full-acceptance.md` 写入 `M-01 Step 1.1` 的「下一步要达成的结果」、可二元判定预期与预计投入。


## [Cycle 5 运行期复评] 独立评审结论：`停止尝试`

### 1. 历次预期核对、偏离与决定审计
- **上一圈预期核对（Cycle 4 验收者 & Cycle 5 派发）**：
  - 预期 1（独立评审对 `src/vertical_spine_e2e_test.mbt:2597` 冻结约束冲突与 `D-C4-01` / 估算作出独立可执行裁决并同步落盘至评审账本、设计文档与状态头）：**命中**（本轮亲自复跑门禁与根包失败测试、核实 `origin/main` 与在途并行分支 `axiom-async-computations`，作出 `停止尝试` 裁决并落盘至账本、快照 `review-c4`、设计文档与状态头）。
- **历次核对结果汇总**：
  - 立项 `d0` → `d1`：1 轮修订通过（捕获并闭合 `B-01`，登记 `O-01`/`N-01`/`N-02`），但立项期与 `d0`/`d1` 评审均漏检根包 `src/vertical_spine_e2e_test.mbt:2597-2765`，使设计 §1 与 `R-02` 关于「其它子包零 Q-01 占位断言」的假设在实现期被证伪。
  - `Cycle 1`（`M-01 Step 1.1`）：推进预期（`Q04-C1-A1..A3` 3/3、`progress: 0 -> 3`）与子包门禁预期均命中，但独立对抗审查捕获 2 项阻塞缺陷（`D-C1-01` `多副本漂移`、`D-C1-02` `跨边界丢字段`）→ `不接受`。
  - `Cycle 2`（`M-01 Step 1.1` 第 1 次续用）：缺陷闭合与门禁预期均命中，但独立对抗审查新捕获 `D-C2-01`（`状态模型缺维度`）→ `不接受`。
  - `Cycle 3`（`M-01 Step 1.1` 第 2 次续用）：全部预期与对抗探针命中，`M-01 Step 1.1` → `接受`。
  - `Cycle 4`（`M-01 Step 1.2`）：`Q04-C1-A1..A4` 达 `4/4 pass`（`progress: 3 -> 4`），但推进预期 1（标 `M-01` `待审`）与门禁预期 2（`bash scripts/ci.sh` exit 0）均**未命中**：一是根包 `src/vertical_spine_e2e_test.mbt:2597-2765` 与 `REQ-10` 独占写边界及 `bash scripts/ci.sh` 互斥，二是对抗审查检出结构性复现缺陷 `D-C4-01`（`多副本漂移 · src/computations`）→ `提请复评`。
- **历次偏离与问题回答核查**：
  - `d1` 主 agent 因 `cycle.mjs ledger set` 管道符截断手工修复账本表格格式（满足记账目的，合规）。
  - `Cycle 4` 工作者尝试 `send_message` 提问失败后按「对话边界」降级写入 `retro.md`、严守独占写边界未改动 `src/vertical_spine_e2e_test.mbt` 且未标 `待审`（满足目的，合规）。
  - 无主 agent 越权修改代码、绕过验收或擅自改变冻结项的情形。

### 2. 独立复验与核心互斥证据
本轮独立评审亲自复跑并核验以下事实：
1. **结构门禁与写边界干净**：`node docs/axiom-computations-full/reference/check_q04_gates.mjs .` 退出码 `0`（`discovered=6`、`passed=8/8`、`failed=0`、`unknown=0`、`medianPkgMs=10.93ms`、`writeBoundary.violations=[]`、`pgIsolation.orphanDbsForWorktree=[]`、`totalAxiomTestDbs=0`）。
2. **根包 Q-01 占位测试必然失败**：亲自执行 `moon test -v --target native src/vertical_spine_e2e_test.mbt`，退出码 **`2`**（`Total tests: 5, passed: 4, failed: 1`），唯一失败为 `src/vertical_spine_e2e_test.mbt:2597 ("e2e vertical spine: REQ-07 scope boundary typed errors for reserved unimplemented capabilities")` 第 2728 行（`FAILED: false is not true`）。
3. **源码与分支核查**：
   - `src/vertical_spine_e2e_test.mbt:2611-2765`（Q-01 提交 `439ed55`，且在当前最新 `origin/main` `7bcc2fc` 上未作任何改动）第 2612–2729 行循环调用 `@computations.build_computation_handle("reserved_" + label, Global(label), spec)` 断言全部 10 个 Q-04 算子抛出 `RuntimeError::Unsupported`，第 2732–2764 行以常规 `Order(amount)` + `RealDictionary("total_amount", Summation)` 调用 `@computations.builtin_computation_registry(sum_schema)` 与 `controller.build_source_map(strict=true)` 断言抛出 `RuntimeError::Unsupported`。
   - 核查队列与并行分支现状：`Q-05`（`axiom-activity-workflows`）已合入 `origin/main`（`7bcc2fc`）；当前唯一并行在途分支 `Q-06`（`axiom-async-computations`）的 `git diff` 仅修改 `src/async_computations/**`、`src/runtime/**` 与 `docs/axiom-async-computations/**`，**零触碰根包 `src/`**（因此修改 `src/vertical_spine_e2e_test.mbt` 实际上不存在任何并行合并冲突，但受限于本任务明文硬约束无法由本循环自行放行）。
4. **`D-C4-01` 结构性复现核实**：审阅 `src/computations/bool_agg.mbt:1232-1388` 与 `evidence/cycle-4/verifier_cycle4.log`，确认 `Every`/`Any` 跨实体 `JoinTableLink` 增量分支未复用 `agg_common.mbt` 的 `_RealDictionary_` 每边持久化状态 `__axiom_agg_item__`，确属与 `D-C1-01` 同源的结构性 `多副本漂移 · src/computations`；但该缺陷在技术上完全可在 `src/computations/` 内 1 步结构性闭合，并非不可克服的阻塞。

### 3. 「复评与停止」两问裁决与出口选择
- **问题 1：当前的完成条件是否仍能以有界的工作达成？**
  - **否。** 在当前未修改 Task 范围授权与硬预算的条件下，以下三项承重硬约束构成严格的逻辑互斥（`P ∧ ¬P`）：
    1. **核心目标 1/2 & `REQ-01..07`（承重）**：要求 `@computations.build_computation_handle` 与 `builtin_computation_registry` / `resolve_schema_handles(..., strict=true)` 完整实现全部 12 算子且零 `Unsupported` 拒绝；
    2. **核心目标 3 & `REQ-10`/`REQ-11`（承重）**：要求全仓 `bash scripts/ci.sh`（运行包含 `src/vertical_spine_e2e_test.mbt:2597` 在内的全仓 `moon test --target native/js`）在分支与 PR 合入后的 `origin/main` 干净克隆上退出码 `0`；
    3. **核心目标 3 & `REQ-10`（承重）& Task 价值判断第 4/5 条 & 设计 §7 硬预算**：严格限定仅允许修改 `src/computations/**` 与 `docs/axiom-computations-full/**`，明文禁改根包 `src/*.mbt`，将「其它子包文件改动硬上限」设为 `0`（已用量 `0`），并明确「不接受越界修改 `src/computations/**` 以外源码作为降级交付」。
  - 依**固定约束 1**与**固定约束 5**，任何角色均无权自行放宽上述硬约束或扩大写权限，亦不得以红灯 `bash scripts/ci.sh` 合并 `main` 或用硬编码特例绕过 `src/vertical_spine_e2e_test.mbt`。
- **问题 2：按它继续推进，是否仍是达成任务目标的合理投入？**
  - **否。** 即使在分支期跳过 `bash scripts/ci.sh` 继续耗费 6–10 圈完成 `M-01`/`M-02`/`M-03 Step 3.1`，在 `M-01` 标 `待审` 与 `M-03 Step 3.2` 合入 `origin/main` 时仍会撞上完全相同的不可逾越授权硬墙。依固定约束 5（「不扩大授权、不提高硬预算，执行会突破硬预算的工作前停止尝试并记录已用量。继续确实需要改变用户目标、质量、授权或硬约束时停止尝试，写明约束、证据与建议交负责人」），必须在突破硬预算前立即 **`停止尝试`**。
- **为何不判 `不可实现` / `再设计` / `继续`**：
  - 不判 **`不可实现`**（概念 7）：`Q-04` 产品目标技术上完全可达，冲突仅来自过时的 Q-01 占位测试与静态写边界硬约束的叠加，而非目标本身不可达。
  - 不判 **`再设计`**：主 agent 无权修改 Task 价值判断、承重 `REQ-10` 或硬预算，在 `src/computations/**` 内部不存在合法的再设计方案能同时满足 `REQ-01`/`REQ-07` 与 `src/vertical_spine_e2e_test.mbt:2597-2765`。
  - 不判 **`继续`**：无合法不突破硬约束的终态路径。

### 4. 已保存成果、硬预算已用量、失败路径、剩余工作与恢复条件
- **已保存成果（均已提交并推送至 `origin axiom-computations-full`，HEAD 代码 `0094728` / 证据 `fc1b386`）**：
  - 建成并资格化可执行判定器 `docs/axiom-computations-full/reference/check_q04_gates.mjs` 与 `check_q04_contracts.mjs`（18 单元契约矩阵）。
  - 完成 `M-01 Step 1.1`（验收 `接受`，`D-C1-01`/`D-C1-02`/`D-C2-01` 全部闭合）：共享聚合引擎 `src/computations/agg_common.mbt`、`Count` 加固、`Summation`、`WeightedSummation`、`Average`（事务内 `_RealDictionary_` 分子分母持久化与回滚），`Q04-C1-A1..A3` 在 SQLite & 真实 PG × `native` & `js` 全绿。
  - 完成 `M-01 Step 1.2` 核心实现：`Every`（`not_empty=false/true`）与 `Any` 短路增量及不可逆边界显式 `FullRecompute`（`src/computations/bool_agg.mbt`），`Q04-C1-A1..A4` 达 `4/4 pass`（`native 34/34`、`js 34/34`、`unknownCount=0`、`gates 8/8`）。
- **硬预算已用量**：
  - 付费外部 API 调用：`0 / 0`；
  - 宿主机 `127.0.0.1:5432` 与非自身测试库触碰：`0 / 0`（`totalAxiomTestDbs = 0`）；
  - 其它子包/根包文件改动：`0 / 0`（`writeBoundary.violations = []`）。
- **已证伪/不可行路径**：
  - 在不改动 `src/vertical_spine_e2e_test.mbt:2597-2765` 的前提下实现 `Summation`..`Custom` 并要求 `bash scripts/ci.sh` 返回 `0`。
- **剩余工作（恢复后预计需额外 `6–7` 圈，建议恢复时将 `C` 由 `8` 修正为 `11–12`）**：
  1. 解除 `B-02`/`O-02`（见下方恢复方案）并重退休 `R-02`。
  2. `M-01 Step 1.2`（预计 1 圈）：结构性闭合 `D-C4-01`（将跨实体 `JoinTableLink` 的 `_RealDictionary_` 每边事务内状态追踪收口至 `agg_common.mbt` 单一权威路径，消除 `bool_agg.mbt:1232-1388` 跨表快照拼接副本并补单事务 `link + target` 双写回归），跑通全仓 `bash scripts/ci.sh` 并完成 `M-01` 验收。
  3. `M-02`（预计 2–3 圈）：`Transform`（`DataTrack`/`EventTrack`）、`RealTime`、`RealDictionary`、`Custom`、全作用域 `StateMachine` 与并发安全 `ScopedSequence`（`Q04-C1-T1/R1/D1` + `Q04-C2-S1/S2/T2/Q1/Q2`，推进 `progress: 4 -> 12`）。
  4. `M-03`（预计 2 圈）：`computation_generative_fuzz` 与 `event_computation_generative_fuzz`（`40` 种子 CI + `150` 种子扩展 + 坏真值对照，`progress: 12 -> 18`），合并 `origin/main`、PR 合入 `main` 并在 `origin/main` 干净克隆终态复验。
- **交负责人的恢复建议（二选一，零并行冲突）**：
  - **建议方案 A（推荐，完全保住 Q-04 独占写边界）**：在主仓 `origin/main` 上提交 1 个前置清理提交，将 `src/vertical_spine_e2e_test.mbt:2611-2764` 中已过时的 Q-04 算子 `RuntimeError::Unsupported` 占位断言移除或限定为尚未实现的外部未知算子名（保留第 2598–2609 行 `open_postgres_placeholder` 断言，或由主仓清理该测试块）；随后让 `axiom-computations-full` 执行 `git merge origin/main`，重置状态头 `status: 实现中`、`next-step: M-01 Step 1.2` 从闭合 `D-C4-01` 恢复。
  - **建议方案 B（显式授予单文件范围豁免）**：由负责人修订 `docs/axiom-computations-full/axiom-computations-full-task.md`（`REQ-10`、价值判断第 4/5 条）与设计 §7 硬预算，明确授权 Q-04 更新单文件 `src/vertical_spine_e2e_test.mbt`（将 Q-04 占位断言更新为验证 Q-04 算子注册），同步在 `check_q04_gates.mjs` 白名单加入该单文件后从 `M-01 Step 1.2` 恢复（核实 `Q-05` 已合入、`Q-06` 未修改根包 `src/`，零合并冲突）。
