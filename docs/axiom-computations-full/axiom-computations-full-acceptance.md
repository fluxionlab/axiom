# 验收记录：axiom-computations-full（Q-04）

## 未闭合缺陷

当前里程碑 **`M-02`** 累计 **8 张**缺陷卡片：前序 `Step 2.1` 的 3 张卡片（`D-C11-01`、`D-C11-02`、`D-C12-01`）、Cycle 14 的 `D-C14-01`/`D-C14-02` 以及 Cycle 15 检出的跨事务 pending 比特缺陷 **`D-C15-01`**（承续 `D-C14-03`）均已于本圈（Cycle 17）干净克隆复验闭合；本圈干净克隆全量门禁与契约（`--contract 1` `7/7`、`--contract 2` `5/5`、`q04ContractCellsPassing = 12/18`、`unknownCount = 0`、全仓 `bash scripts/ci.sh` `234/234`、`check_q04_gates.mjs` `10/10`、跨端 `.mbti` 零分歧、独立 `ADV-C17-P4` `MergedRelation`/合成 `MergedRelation` `4/4` 通过）均全部通过。但独立对抗性审查在 commit `ce302d3` 为协调同事务 Phase A→B 而新增的 Handle 内存状态 `phase_a_view_allocs : Map[Int64, Map[String, PhaseAViewAlloc]]`（`src/computations/scoped_sequence.mbt:92, 941-1002, 1134, 1201-1334`）中检出 **1 张范围内阻塞实现缺陷卡片 `D-C17-01`**（根因机制 **`多副本漂移 · src/computations`**，直接违背冻结设计决定 `D-01` 明文否决的替代方案 #2「在 Handle 结构体内存 `Map` 缓存状态」，且属 `M-02` 同机制复现与同文件连续第 3 圈视图标记缺陷），经独立对抗探针 `ADV-C17-P1`、`ADV-C17-P2`、`ADV-C17-P3` 在 SQLite & 真实 PostgreSQL（`127.0.0.1:55439`）× `native` & `js` 四组合上 **12/12 稳定复现**。按协议将 `M-02` 由 `待审` 恢复为 **`开放`**；同时触发 **Cycle 16 运行期独立评审设定的刚性核对点 2**（「若 Cycle 17 仍未闭合 `M-02`，必须立即再次提请独立评审而不得盲目续跑」），本圈结论为 **`提请复评`**。

### 缺陷卡片 `D-C17-01`（`阻塞` · `开放` · Cycle 17 检出）
- **现象**：`ScopedSequenceHandle` 挂载在动态视图宿主（`FilteredEntity` / `FilteredRelation` 等）且配置 `allow_manual_value = false` 时，因事务内 Phase A→B 状态被缓存在 Handle 内存 `Map` `phase_a_view_allocs` 中（不受 SQL `ROLLBACK TO SAVEPOINT` 回滚）并仅以裸整数 `db_marker == Some(note.allocated)` 及 `old_val_opt is None` 交叉校验，在同一事务（同一 `tx_id`，例如 `Controller::run_in_business_transaction` 或 `tx.savepoint`）内触发以下三类破坏性失效：
  1. **跨作用域 `SAVEPOINT` 回滚破坏合法无篡改重入（`ADV-C17-P1`）**：记录 `r1` 在作用域 `tenant = "t1"` 获配 `vseq = 1`（DB 标记 `1`）；在后续事务 `SAVEPOINT` 内删除 `r1` 并在另一新作用域 `tenant = "t_fresh_p1"` 空值重建 `r1`（Phase A 获配同值 `1`、`prev_marker = None`）叠加 Phase B 中止后执行 `ROLLBACK TO SAVEPOINT`（DB 还原为 `r1` 在 `"t1"` 且 `vseq = 1`、DB 标记 `1`）；随后外层事务执行完全合法的「离视图 + 未篡改重入视图（`vseq = 1`）」，Phase B 误将 `db_marker == Some(1)` 撞上内存残留 `note.allocated == 1` 而取 `effective_marker = note.prev_marker = None`，**合法重入异常抛出 `RuntimeError::ComputationFailed` 崩溃**；
  2. **跨作用域 `SAVEPOINT` 回滚绕过 `allow_manual_value = false` 放行非法篡改值（`ADV-C17-P2`，安全绕过）**：记录 `r1` 在 `"t1"` 获配 `vseq = 1`；在后续事务 `SAVEPOINT` 内先删后建于 `"t2"` 获配 `vseq = 2`（DB 标记 `2`），再在同一批删除并在新作用域 `"t3"` 空值重建（Phase A 获配 `1`、`prev_marker = Some(2)`）叠加 Phase B 中止后 `ROLLBACK TO SAVEPOINT`（DB 还原为 `"t1"`、`vseq = 1`、DB 标记 `1`）；随后外层事务将 `r1` 移出视图并**非法篡改 `vseq = 2`** 后重入视图，Phase B 再次发生 `Some(1) == Some(note.allocated)` 假命中并取 `effective_marker = Some(2)`，**静默 `Skip` 放行并提交非法篡改值 `vseq = 2`**；
  3. **同 `tx_id` 多次 `propagate()` 物理删除后误恢复已清理视图标记（`ADV-C17-P3`）**：同 `tx_id` 内 `propagate #1` 创建 `r1` 获配 `vseq = 1`（留存 `note` 且 `saw_empty_create = true`）；`propagate #2` 在视图外将 `vseq` 置 `Null` 后物理删除 `r1`（`old_record.vseq = Null`，使 `old_val_opt is None` 为真），随后重建并覆写 `vseq = 1`（与工作者自测 `7e` 同结构、仅将 `999L` 改为 `Null`）；`scoped_sequence.mbt:1229` 的 `(!note.saw_empty_create || old_val_opt is None)` 将前次 `propagate()` 的旧行误判为本次 `propagate()` 内部空建并置 `restore_after_delete = true`，随后 `Create(empty)` **错误地将已清理的 DB 标记重新写回 `Some(Int(1))`**（预期应保持 `Some(Null)`）。
- **证据**：干净克隆 commit `b4301cf`（代码 `ce302d3`）上独立对抗探针 `ADV-C17-P1`、`ADV-C17-P2`、`ADV-C17-P3` 在 SQLite & 真实 PostgreSQL（`127.0.0.1:55439`）× `native` & `js` 四组合 **12/12 全部稳定复现失败**（`ADV-C17-P1`: `FAILED: false is not true`；`ADV-C17-P2`: `FAILED: true is not false`；`ADV-C17-P3`: `FAILED: Some(Int(1)) != Some(Null)`；完整日志 `docs/axiom-computations-full/evidence/cycle-17/verifier_cycle17.log` 第 2 节）。对照源码：`src/computations/scoped_sequence.mbt:92` 定义 Handle 内存可变字段 `phase_a_view_allocs : Map[Int64, Map[String, PhaseAViewAlloc]]`，于 `1134` 写入、`1201-1237` / `1279-1334` 读写，未被 SQL `ROLLBACK TO SAVEPOINT` 回滚且缺乏唯一事务内事件代次标识，与 `_RealDictionary_` 事务状态形成双副本漂移。
- **根因机制与模块**：`多副本漂移 · src/computations`（将同一事务内视图分配标记状态拆分为 `_RealDictionary_` 持久化副本与 `ScopedSequenceHandle.phase_a_view_allocs` 内存副本两处维护，前者随 SQL `SAVEPOINT` 回滚而后者不回滚，直接违背冻结决定 `D-01` 被否替代方案 #2，且跨作用域相同整数序号 `allocated = 1` 击穿基于裸值比对的补丁校验；同时延续 `D-C14-03` → `D-C15-01` 在同文件视图标记状态机上的连续缺陷谱系）。
- **能否在任务基线上复现**：否（`src/computations/scoped_sequence.mbt` 及 `phase_a_view_allocs` 均为本任务 `Step 2.2` Cycle 14–17 新建/修改代码）。
- **阻塞判断与依据**：**阻塞（范围内）**。直接违反冻结决定 **`D-01`**（明文禁止在 Handle 结构体内存 `Map` 缓存事务状态）、**`REQ-05`**（承重核心目标 2：`allow_manual_value = false` 严禁接受非法篡改手工值，且 `ScopedSequence` 多作用域隔离是核心语义）、以及 Cycle 16 收口不变量 #1（合法未篡改重入不得失败、物理删除必须彻底终结旧记录权限），并直接由本步 commit `ce302d3` 引入。

### 当前里程碑 `M-02` 已闭合卡片汇总（Cycle 12–17 干净克隆复验闭合无退化）
- **`D-C15-01`（`状态模型缺维度 · src/computations`，`已闭合`）**：`_RealDictionary_` 视图标记 `__axiom_seq_alloc__:<handle_id>:<rid>` 已彻底移除跨事务 `p:`/`c:` pending 比特并直接写入完备终态 `SqlValue::Int(allocated)` / `SqlValue::Null`，`view_delete_sources_for_host` 统一构造期与运行期口径（`N-06`），经 `Q04-C2-Q1`（`12/12`）、独立对抗探针 `ADV-C17-P4`（`MergedRelation` 具体输入、`FilteredRelation` over `MergedRelation` 与合成 `MergedRelation` 直接挂载 `setup()` + 删后重建 + 重入，SQLite & PG × `native` & `js` `4/4` 通过）及独立坏真值 `ADV-BT-C17-A`（破坏合成基表解析双端 `exit=2` 捕获）复验闭合。
- **`D-C14-03`（`状态模型缺维度 · src/computations`，`原跨事务场景已闭合；同事务协调遗留缺口转为 D-C17-01`）**。
- **`D-C14-01`（`跨边界丢字段 · src/computations`，`已闭合`）**、**`D-C14-02`（`多副本漂移 · src/computations`，`已闭合`）**、**`D-C12-01`（`多副本漂移 · src/computations`，`已闭合`）**、**`D-C11-01`（`状态模型缺维度 · src/computations`，`已闭合`）**、**`D-C11-02`（`状态模型缺维度 · src/computations`，`已闭合`）**：Cycle 17 干净克隆全量 Contract 1 `7/7`、Contract 2 `5/5` 与全仓 `bash scripts/ci.sh`（`234/234`）复验零退化。

### 前序已完成里程碑 `M-01` 闭合汇总（Cycle 10 `已完成`，`R-03` `已退休`）
- `M-01` 全部 9 张历史阻塞卡片与 `N-04(1)/(2)` 已于 Cycle 10 闭合；Cycle 17 干净克隆全量 `bash scripts/ci.sh` 与 `--contract 1` 复验零退化。

## 根因与范围

1. **逃逸证明与逃逸类别（`D-C17-01`）**：
   - 在修复前 commit `b4301cf` 干净克隆上运行工作者声称通过的全部验收命令（`check_q04_contracts.mjs --contract 1`、`--contract 2`、`check_q04_gates.mjs`、跨端 `.mbti` 一致性与全仓 `bash scripts/ci.sh`）：全部退出码 `0`（Contract 1 `7/7`、Contract 2 `5/5`、`q04ContractCellsPassing = 12/18`、`unknownCount = 0`、`gates 10/10`、`wasm-gc 10/10`、`native 234/234`、`js 234/234`）。
   - 核验工作者 `evidence/cycle-17/pre_fix_repro.log`（`091cdd7` 上 `6/6` 双端失败）与 `bad_truth_sensitivity.log`（`BT-C17-1..4` `4/4` 捕获）属实，并在干净克隆上独立注入 `ADV-BT-C17-A`（破坏 `view_delete_sources_for_host` 合成基表解析），双端均以 `exit=2` 立即捕获，验证体系本身无 A 类缺陷。
   - 逃逸原因：工作者自测 `7c`/`7d`（`scoped_sequence_view_lifecycle_test.mbt:1180-1391`）在 `SAVEPOINT` 内巧合地复用了同一作用域 `"tE"`（使回滚前的 `allocated = 2` 与外层 `"tE"` 的 `1` 恰好不等），漏测了 `ScopedSequence` 最典型的跨作用域相同序号 `1` 碰撞场景；自测 `7e`（`1396-1453`）只测试了视图外改 `vseq = 999L` 而未测试置 `Null` 后删除的同源路径 → 逃逸类别为 **B 类（用例不足）**。
2. **同类普查与「复现与结构性修改」判断**：
   - **`多副本漂移 · src/computations` 复现分析（`M-02` 第 2 张同类卡片：`D-C12-01`、`D-C17-01`；且为 `scoped_sequence.mbt` 视图标记状态机连续第 3 圈缺陷：`D-C14-03` → `D-C15-01` → `D-C17-01`）**：
     - 全量普查 `src/computations/*.mbt` 全部 12 个算子句柄结构体字段：除纯观测计数器 `ExecutionTrace` 与只读回调表 `ComputationCallbacks` 外，**仅 `ScopedSequenceHandle` 存在可变内存事务状态字段 `phase_a_view_allocs : Map[Int64, Map[String, PhaseAViewAlloc]]`**；其余 11 个算子（含 `Average`/`Summation`/`Transform`/`StateMachine`/`RealTime` 全部其它有状态算子）均严格遵守 `D-01`，100% 事务状态唯一存放在 `_RealDictionary_` 中，无第二内存副本。
     - **结构性结论**：原因确在结构上——任何存放于 Handle 内存 `Map` 的事务状态副本都无法感知 SQL `ROLLBACK TO SAVEPOINT`，试图用 `db_marker == Some(note.allocated)` 之类启发式比对去修补内存副本与 DB 的分歧注定会被多作用域相同序号击穿。结构性根治标准：**彻底移除 `ScopedSequenceHandle` 上任何事务级内存可变状态副本，使全部事务级状态（含视图分配标记与任意同事务 Phase A→B 协调态）拥有唯一事务写者与唯一权威载体 `_RealDictionary_`（在 `ctx.tx` 内随 `ROLLBACK` 与 `ROLLBACK TO SAVEPOINT` 自动原子回滚），同时保持零跨事务 pending 粘连**。
3. **为何本圈严格判 `提请复评` 而非继续 `不接受`**：
   - **直接触发 Cycle 16 独立评审设定的刚性核对点 2**（`axiom-computations-full.md:242`、`axiom-computations-full-review.md:208`、`axiom-computations-full-acceptance.md:58` 均明文约定：「Cycle 17 结束时 `M-02` 必须达成 `已完成` 且 `R-04` `已退休`；若 Cycle 17 仍未闭合 `M-02`，必须立即再次提请独立评审而不得盲目续跑」）。
   - 同时叠加「何时复评」多项事实：`M-02` 已历 7 圈（Cycles 11–17，含 Cycle 16 复评），`cycle` 已达 `17/20`、`progress` 连续 3 圈停在 `12`（`..., 12, 12, 12`），`scoped_sequence.mbt` 视图标记状态机连续 3 圈（Cycles 14、15、17）出现阻塞缺陷且本圈新增实现直接违背冻结决定 `D-01`，必须由独立评审审视完成条件、重校 `C`（原 `20`）与剩余 `M-02`/`M-03` 推进方式。
   - 同时向独立评审呈报全部已验证资产：`M-02` 全部 12 算子、`12/18` 契约单元、全仓 `234/234` CI、`check_q04_gates.mjs` `10/10`、跨端 `.mbti` 零分歧、`D-C15-01`（零跨事务 pending 状态 + 5 类视图 + `MergedRelation` `ADV-C17-P4`）均已在干净克隆复验稳固，唯一未闭口仍聚焦于 `src/computations/scoped_sequence.mbt` 单文件内「如何严格遵守 `D-01`（零内存事务状态副本）且无跨事务 pending 粘连地协调同事务 Phase A→B 视图分配状态」。

## 下一步要达成的结果

- **当前步**：**`M-02 Step 2.2`（Cycle 19 终态收口步，须起全新工作者）**；`M-02` 当前状态 **`开放`**，完成全部条件后重标 **`待审`**（不标 `已完成`）。
- **必须成立的核心不变量（只写要达成什么，严守 `D-01` 与独占写边界，不改 `src/core/`/`src/driver/`/`src/storage/`/`src/runtime/` 或根包 `src/`）**：
  1. **严守 `D-01` 零 Handle 内存事务状态副本（结构性根治 `多副本漂移 · src/computations`）**：彻底移除 `ScopedSequenceHandle.phase_a_view_allocs` 与 `PhaseAViewAlloc`；`src/computations` 全部 12 个 `*Handle` 结构体均不得持有任何运行期可变内存事务状态缓存/容器，全部事务级视图分配标记与任意同事务 Phase A→B 协调态必须唯一存放在 `ctx.tx` 内的 `_RealDictionary_` 中，天然随 SQL `ROLLBACK` 与 `ROLLBACK TO SAVEPOINT` 100% 原子回滚，且严禁引入跨事务持久化 pending 粘连（完整保持 `D-C15-01` 闭合结论）。
  2. **结构性机检防复发（按「复现与结构性修改」）**：在 `docs/axiom-computations-full/reference/check_q04_gates.mjs` 中面向 `src/computations` 全部结构发现的 `impl @runtime.ComputationHandle` 结构体补齐 `D-01` 机检（拒绝任意 `*Handle` 声明 `mut` 字段、`Ref[...]` 或运行期发生修改/含 `mut` 子结构体的内存状态容器，允许纯构造期只读查找表如 `StateMachineHandle.state_map`、`ExecutionTrace` 与 `ComputationCallbacks`）；须以未列出的新增/换名内存状态变体核验（加回第二条内存状态路径时门禁立即变红、移除后全绿，留存证据日志至 `evidence/cycle-19/`）。
  3. **先红后绿彻底闭合 `D-C17-01` 全部 3 项失效与同类场景**：
     - **`ADV-C17-P1`（跨作用域 `SAVEPOINT` 回滚保全合法无篡改重入）**：记录在作用域 `A` 获配 `vseq = 1` 后，同事务 `SAVEPOINT` 内删后在新作用域 `B` 空值重建获配同值 `1` 并触发 Phase B 中止回滚 `ROLLBACK TO SAVEPOINT`；外层事务执行合法离开 + 未篡改重入（`vseq = 1`）必须成功并保持 `vseq = 1` 不耗号；
     - **`ADV-C17-P2`（跨作用域 `SAVEPOINT` 回滚阻断非法篡改安全绕过）**：记录在作用域 `A` 获配 `vseq = 1` 后，同事务 `SAVEPOINT` 内改配 `2` 再于新作用域重建 `1` 触发 Phase B 中止回滚 `ROLLBACK TO SAVEPOINT`；外层事务离视图并非法篡改 `vseq = 2` 重入视图，必须 fail-fast 抛 `RuntimeError::ComputationFailed` 拒绝并回滚；
     - **`ADV-C17-P3`（同 `tx_id` 多次 `propagate()` 视图外置 `Null` 物理删后不误恢复标记）**：同 `tx_id` 内 `propagate #1` 空建记录获配 `vseq = 1`，`propagate #2` 离视图并将 `vseq` 置 `Null`（或留在视图内直接置 `Null`）后物理删除并重建空行再覆写 `vseq = 1`，视图分配标记必须保持已清理（`Some(Null)`），绝不误恢复旧标记；
     - **同 `tx_id` `initialize_all` → `propagate()` 同类场景**：在同一事务内先执行 `initialize_all` 再于同 `tx_id` 执行合法离开+未篡改重入、删后手工重建拒绝及 `ADV-C17-P3` 风格删后重建覆写，均必须满足与跨事务 `setup()` 一致的完整安全与合法重入语义。
  4. **交验前确定性视图生命周期参考模型扫雷（终结手写单点漏测）**：在 `[Q04-C2-Q1]` 固化确定性伪随机（`mulberry32`）参考模型扫雷测试，覆盖多作用域共享相同序列整数（`1, 2, ...`）、`Controller::setup()`/`initialize_all` 与运行期双初始化路径、跨事务与同 `tx_id` 多次 `propagate()`、`SAVEPOINT` 提交与回滚、空值/手工创建、离开/视图外篡改或置 `Null`/重入、物理删除与同批删后重建，在 SQLite & 真实 PG（`127.0.0.1:55439`）× `native` & `js` 四组合上每步与独立纯内存参考模型逐状态对账零漂移（同时 100% 保留既有 5 类视图 + `MergedRelation` 含合成基表、`N-06` 与兄弟派生镜像零环全部回归）。
- **完成条件（标 `M-02` `待审` 前须全部满足并留证于 `evidence/cycle-19/`）**：
  1. 修改生产代码前留存 `D-C17-01`（`ADV-C17-P1`/`P2`/`P3` + 同 `tx_id` `initialize_all` 组合）及 `check_q04_gates.mjs` `D-01` 机检的先红复现日志（双后端确认失败）；
  2. 完成修复后留存双库双后端全绿回归日志（含视图生命周期参考模型扫雷）、`check_q04_gates.mjs` `D-01` 变体核验日志及针对性生产代码坏真值对照日志（覆盖 `SAVEPOINT` 跨作用域、多 `propagate()` 置 `Null` 与物理删除清理，双端立即变红、还原全绿）；
  3. 跑通全量 `check_q04_contracts.mjs . --contract 1`（`7/7`）、`--contract 2`（`5/5`，`q04ContractCellsPassing == 12/18`，`unknownCount == 0`）、`check_q04_gates.mjs .`（`10/10` 含新增 `D-01` 机检，`writeBoundary.violations == []`、`orphanDbsForWorktree == []`、`totalAxiomTestDbs == 0`）、`moon info --target native/js` 零 `.mbti` 跨端分歧（相对 `origin/main` 仅 `src/computations/pkg.generated.mbti` 变更）与全仓 `bash scripts/ci.sh`（退出码 `0`）；
  4. 将设计文档 §6 `M-02` 重标为 `待审`、提交检查点并推送至 `origin axiom-computations-full`，填写「工作者提案」与 `retro.md`。
- **下一圈（Cycle 19 · `M-02 Step 2.2` 终态收口）可二元判定的预期**：
  1. **缺陷闭合与 `M-02` 收口预期 1（终极刚性核对点 2）**：全新工作者彻底移除 `ScopedSequenceHandle.phase_a_view_allocs` 回归 `D-01`、补齐并变体核验 `check_q04_gates.mjs` 全 Handle `D-01` 机检、先红后绿通过 `ADV-C17-P1..P3` 与多作用域/`SAVEPOINT`/多 `propagate()`/`initialize_all` 视图生命周期参考模型扫雷及坏真值对照，经 Cycle 19 干净克隆独立验收闭合 `D-C17-01`、**`M-02` 达成 `已完成`、`R-04` 标为 `已退休`**（`milestones: 1/3 -> 2/3`、`risks: 3/6 -> 4/6`、`next-step -> M-03 Step 3.1`）。若 Cycle 19 仍未闭合 `M-02`，必须立即提请独立评审并正面审视是否触发 **`再设计`**。
  2. **全量门禁与边界预期 2**：`check_q04_contracts.mjs . --contract 1`（`7/7`）、`--contract 2`（`5/5`，`q04ContractCellsPassing == 12/18`，`unknownCount == 0`）、`check_q04_gates.mjs .`（`10/10` 含 `D-01` 机检，`writeBoundary.violations == []`、`orphanDbsForWorktree == []`、`totalAxiomTestDbs == 0`）、`moon info --target native/js` 零 `.mbti` 跨端分歧及全仓 `bash scripts/ci.sh` 全部退出码 `0`。
- **预计投入**：全新工作者 1 步 `14–22 min` + 独立验收者 1 圈 `12–16 min`。

## 门禁

- **当前应红（Cycle 19 修复后应全部转绿，`M-03` 项待后续步骤转绿）**：
  - `check_q04_gates.mjs` 新增全 Handle `D-01` 零内存事务状态机检（当前 `ce302d3` 含 `phase_a_view_allocs` 应立即报红，移除后全绿，并以换名内存状态变体核验再变红）
  - `D-C17-01` 独立对抗回归组与视图生命周期参考模型扫雷（`ADV-C17-P1`、`ADV-C17-P2`、`ADV-C17-P3`、同 `tx_id` `initialize_all` → `propagate` 及多作用域/`SAVEPOINT`/多 `propagate()` 随机扫雷——当前 `ADV-C17-P1..P3` 在 SQLite & 真实 PG × `native` & `js` `12/12` 失败，修复后须 100% 全绿）
  - `node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract 3`（`Q04-C3-F1..E3` 属 `M-03 Step 3.1`）
- **当前已绿且不得退化**：
  - `node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract 1`（`7/7 pass`，`unknownCount = 0`，退出码 `0`）
  - `node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract 2`（`5/5 pass`，`q04ContractCellsPassing = 12/18`，`unknownCount = 0`，退出码 `0`）
  - `node docs/axiom-computations-full/reference/check_q04_gates.mjs .`（`10/10 pass`，退出码 `0`，`writeBoundary.violations == []`，`orphanDbsForWorktree == []`，`totalAxiomTestDbs == 0`）
  - `moon fmt --check ./src`、`moon check --deny-warn --target native/js ./src`、`moon info --target native/js` 零 `.mbti` 跨端分歧（相对 `origin/main` 仅 `src/computations/pkg.generated.mbti` 变更）
  - 全仓 `bash scripts/ci.sh`（`wasm-gc 10/10`、`native >= 234`、`js >= 234`，退出码 `0`）

## 工作者提案

- **本步做了什么（Cycle 19 · `M-02 Step 2.2` 终态收口，代码检查点 `aa3344b`）**：
  1. **彻底回归 `D-01` 零 Handle 内存事务状态副本（`src/computations/scoped_sequence.mbt`）**：完全删除 `PhaseAViewAlloc`、`ScopedSequenceHandle.phase_a_view_allocs` 及全部内存读写辅助方法；`ScopedSequenceHandle` 现为 100% 不可变配置 + `ExecutionTrace`（与全包其余 11 个算子严格对齐）。全部视图分配标记（`__axiom_seq_alloc__:<handle_id>:<rid>`，仍仅存完备终态 `SqlValue::Int(allocated)` / `SqlValue::Null`）及同事务 Phase A→B 协调态（`__axiom_seq_pa__:<handle_id>:<rid>`，按 `ctx.tx.tx_id()` 严格隔离，跨事务自动忽略，零跨事务 pending 粘连）唯一存放于 `ctx.tx` 内的 `_RealDictionary_`，天然随 SQL `ROLLBACK` 与 `ROLLBACK TO SAVEPOINT` 100% 原子回滚。补齐 `Create(B)` / `Delete(B)` / `Delete(V)` / `Update(V, host_property)` / `Create(V)` 全视图生命周期转移，同时闭合 `ADV-C17-P1`、`ADV-C17-P2`、`ADV-C17-P3`（含视图外置 `Null`、视图内置 `Null`、直接删除与 Path-B 手工重入拒绝）、同 `tx_id` `initialize_all` → `propagate()`、`Attack Z` 及 `7K-MUTATED-SAME`。
  2. **结构性 `D-01` 机检补强与 5 变体资格化（`docs/axiom-computations-full/reference/check_q04_gates.mjs`）**：从源码结构发现全部 `impl @runtime.ComputationHandle` 结构体，对除纯观测 `ExecutionTrace` 与构造期只读 `ComputationCallbacks` 外的全部字段执行 5 项 `D-01` 机检（禁 `mut` 字段、禁直接/传递 `Ref[...]`、禁传递含 `mut` 子结构体、禁嵌套可变容器及隐藏 `Map`/`Set` 的包装结构体、禁运行期写/别名/解构/可变辅助函数修改容器）。在修复前基线 `ce302d3` 上立即报红拦截 `phase_a_view_allocs`（`5` 条 `D01_*` 违例，`exit=1`），并以 `5` 组跨 5 个不同 Handle 的未列出换名内存状态变体完成红/绿对照验证（`evidence/cycle-19/d01_gate_variant_check.log`：`5/5` 立即变红，还原 `10/10` 全绿）。
  3. **先红后绿回归与确定性视图生命周期参考模型扫雷（`src/computations/scoped_sequence_d_c17_01_test.mbt`，全部归入 `[Q04-C2-Q1]`）**：
     - 修复前在 `ce302d3` 上 `4/4`（SQLite & 真实 PG × `native` & `js`）稳定复现失败（`ADV-C17-P1` 失败 + 参考模型扫雷在 `seed=7 step=3 op=9` 立即检出 `ADV-C17-P3` 标记漂移，`evidence/cycle-19/pre_fix_repro.log`）；
     - 固化 `ADV-C17-P1`/`P2`/`P3(a..d)`、同 `tx_id` `initialize_all` → `propagate()` 全 7 组用例、`Attack Z`、`7K-MUTATED-SAME`、`FilteredRelation` 跨作用域 `SAVEPOINT` 回滚，以及独立纯内存参考模型 `mulberry32` 扫雷（SQLite `50` 种子 × `40` 步 = `2,000` 步、真实 PG `12` 种子 × `30` 步 = `360` 步，覆盖多作用域共享整数 `1, 2, 3`、同 `tx_id` `initialize_all` 与跨事务 `setup()`、嵌套 `SAVEPOINT` 提交与回滚、中断 Phase A 跨作用域回滚及全生命周期操作；自查阶段 50 种子扫雷在 `seed=33 step=16 op=9` 提前捕获 `AssumedInitUsed` 后接 `Db + Cv(None) + Uv(None, 1)` 边界并当轮根治），修复后 `20/20`（3 个 `ScopedSequence` 测试文件）双端全绿（`evidence/cycle-19/post_fix_verification.log`）；
     - 完成 `4` 组针对性生产代码坏真值对照（`BT-C19-1..4` 分别破坏 `Confirmed` 多 `propagate` 清理、物理 `Delete` 标记清理、同 `tx_id` `initialize_all` `AssumedInit` 与 `Attack Z` fail-closed 防线），`4/4 CAUGHT_BOTH_TARGETS` 且还原后双端全绿（`evidence/cycle-19/bad_truth_sensitivity.log`）。
  4. **全量 `M-02` 待审门禁全部通过并重标 `M-02` `待审`**：已将设计文档 §6 `M-02` 状态由 `开放` 重标为 `待审`（未触碰状态头，未标 `已完成`）。
- **实际投入**：活动墙钟约 `34 min`（`2026-12-08T14:30:13Z` – `2026-12-08T15:04Z`；含 33 场景形式化状态机推演、50 种子扫雷自查提前捕获并修复 `seed=33 step=16`、5 变体 `D-01` 门禁验证、4 组双端坏真值及全量 CI）；用量：无。
- **对照预期的完成情况**（自查对照，最终裁定交独立验收者）：
  - **预期 1（终极刚性核对点 2：回归 `D-01`、`check_q04_gates.mjs` `D-01` 机检与变体核验、先红后绿闭合 `D-C17-01` 与同 `tx_id` `initialize_all` 及视图生命周期参考模型扫雷 + 坏真值对照）**：自测全部达标——代码检查点 `aa3344b`；`pre_fix_repro.log`（`GATES_PRE_FIX_EXIT=1`、`TEST_PRE_FIX_NATIVE_EXIT=2` `0/4`、`TEST_PRE_FIX_JS_EXIT=2` `0/4`）；`post_fix_verification.log`（`20/20` 双端全绿）；`d01_gate_variant_check.log`（`5/5` 未列出变体拦截 + 还原 `10/10`）；`bad_truth_sensitivity.log`（`4/4 CAUGHT_BOTH_TARGETS` + 还原 `4/4` 双端全绿）。
  - **预期 2（全量契约、结构门禁、跨端 `.mbti` 零分歧与全仓 `bash scripts/ci.sh`）**：自测全部退出码 `0`——`contracts_c1.json`（`7/7 pass`，`native 99/99`，`js 99/99`，`unknownCount = 0`）；`contracts_c2.json`（`5/5 pass`，`Q04-C2-Q1` `16/16`，`q04ContractCellsPassing = 12/18`，`unknownCount = 0`）；`mbti_parity.log`（`FMT_CHECK_EXIT=0`、`MBTI_NATIVE_DRIFT=0`、`MBTI_JS_DRIFT=0`、`MBTI_CROSS_DIFF_EXIT=0`，相对 `origin/main` 仅 `src/computations/pkg.generated.mbti` 变更）；`ci_full.log`（`CI_EXIT=0`，`wasm-gc 10/10`、`native 238/238`、`js 238/238`）；`gates.json`（`10/10 pass`，`writeBoundary.violations = []`，`orphanDbsForWorktree = []`，`totalAxiomTestDbs = 0`）。
- **进度量的本步值及来源**：`q04-contract-cells-passing = 12`（总计 `18`；来源 `docs/axiom-computations-full/evidence/cycle-19/contracts_c1.json` 与 `contracts_c2.json`；`M-02` 目标范围 `12/12` 全部通过）。
- **下一步提案及理由**：提交独立验收者在干净克隆上执行 Cycle 19 `M-02` 全量待审复验；验收通过后闭合 `D-C17-01`、将 `M-02` 标为 `已完成`、将 `R-04` 标为 `已退休`（`milestones: 1/3 -> 2/3`、`risks: 3/6 -> 4/6`）并推进 `next-step` 至 **`M-03 Step 3.1`**（双轨生成式模糊防线 `computation_generative_fuzz` + `event_computation_generative_fuzz`，含 `N-07` 独立参考真值双保险、`40` 种子常驻 CI + `150` 种子扩展压测与坏真值对照）。
- **复评或换量提案**：无（不建议复评或换量，全部 `M-02` 义务与 Cycle 18 复评结构性要求均已满足，等待独立验收者裁定）。
- **向主 agent 提过的问题及得到的回答**：无（本步所有不变量、冻结边界与验收口径在任务文档、设计文档与 Cycle 18 复评结论中均已清晰明确）。
