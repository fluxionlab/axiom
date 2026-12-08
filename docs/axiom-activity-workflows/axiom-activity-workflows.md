```text
status: 已完成
design-round: 1/3
cycle: 5/6
current-milestone: M-03
milestones: 3/3
risks: 5/5
progress: q05-contract-cells-passing(up): 0, 4, 8, 11, 14, 15
reentries: 0
next-step: 已完成：M-01..M-03 全部通过、R-01..R-05 全部退休、PR #1 已合入 origin/main 并通过干净克隆全量核验
```

# Activity 多步交互工作流、Gateway 编排与工作流生成式模糊测试（Q-05）— 设计文档

## 1. 背景与基线

- **任务来源**：路线图队列 `/Users/camus/Work/fluxionlab/axiom/docs/axiom-roadmap/axiom-roadmap.md` 的 **Q-05（`axiom-activity-workflows`）**，运行于隔离 worktree `/Users/camus/Work/fluxionlab/axiom-activity-workflows`（分支 `axiom-activity-workflows`）。
- **起始 Git 基线与状态**：
  - Revision：`2a88bf4dbef9e4ee85428bcb06c5ef9296cfc939`（与 `origin/main` 一致）。
  - 基线工作树：干净；当前 `src/` 不含 `src/activity/` 目录。
  - 基线全量门禁 `bash scripts/ci.sh`：退出码 `0`（`wasm-gc`: `src/core` `10/10`；`native`: `113/113`；`js`: `113/113`；零格式化/接口漂移/编译警告；`psql` 确认 `127.0.0.1:55439` 上 `axiom_test_*` 孤儿库为 `0`）。
  - 立项基线实测证据：`docs/axiom-activity-workflows/evidence/d1/gates_baseline.json`、`contracts_baseline.json`、`gates_neg_selftest.json`、`contracts_neg_selftest.json`、`d04_vertical_experiment.log`，以及 `docs/axiom-activity-workflows/evidence/d0/unit_cost_probe.json`。
- **前序冻结接口与零侵占集成实测核验（`R-01` 真实代码实验）**：
  - 在隔离临时克隆（commit `2a88bf4dbef9e4ee85428bcb06c5ef9296cfc939`，不改动本 worktree `src/`）上运行了真实 `core`+`driver`+`storage`+`runtime` 竖切实验（`evidence/d1/d04_vertical_experiment.log`，`--target native` `2/2 ok`、`--target js` `2/2 ok`，覆盖 SQLite 与真实隔离 PostgreSQL `127.0.0.1:55439`）：
    1. 显式声明 `_Activity_`、`_InteractionEvent_` 与 `OneToMany` 关系 `activityInteraction`（`_Activity_.interaction` → `_InteractionEvent_.activity`），配合 `<activityName>:<interactionName>` 命名空间 `EventSource`/`Interaction` 与合法标识符 `Condition.name`（无冒号，满足 `src/core/schema.mbt:1724`），在 SQLite 与真实 PG 上建表与运行全通；
    2. 非首步缺 `activityId` 在 `ConditionCheckContext` 准入拒绝并回滚（`_InteractionEvent_` 零残留）；首步创建 `_Activity_`、事务内以 `MatchExp::And(Eq("interaction_name", ...), IsNull("activity"))` 唯一命中并绑定 `activityInteraction`、`atomic_compare_and_set` 原子递增 `stateVersion`、`after_dispatch` 输出 `activityId`/`stateVersion`/`nextState`；
    3. 已完成首步带相同幂等键重放命中 `DispatchOutcome::Replayed` 并返还原 `activityId`，未误报错误；次步准入内通过 `MatchExp::RelationMatch("activity", Eq("id", aid))` 跨步检索历史事件；陈旧版本 CAS 返回 `false` 并原子回滚业务实体 `Order` 与 `_InteractionEvent_`；
    4. 实验同时实测暴露并锁定了一条跨方言细节：PostgreSQL `JSONB` 会在落盘/回读时规范化 JSON 空格（如 `{"current": "step2"}`），因此持久化 `_Activity_.state` 必须始终经 `@json.parse` 结构化解析与规范化比较（严禁裸字符串相等比较）。

## 2. 目标与完成定义

| Task 目标 / 编号要求 | 承重 | 确立方式 |
|---|---|---|
| **核心目标 1**：Arena 无环声明、编译期校验与 Group/Gateway 编排引擎 | 核心 | 契约 1（`Q05-C1-Z1..Z5`）+ `check_q05_gates.mjs` `G2` 静态无环/无全局注册表检查，双后端全绿 |
| `REQ-01` 不可变声明与 `NodeId`/`SeqId` Arena 无环图 | 核心目标 1 | `Q05-C1-Z1` + `G2` 静态结构检查 |
| `REQ-02` 编译期 fail-fast 非法拓扑与非法 Gateway 拒绝 | 核心目标 1 | `Q05-C1-Z2` 全非法矩阵双后端测试 |
| `REQ-03` `Any`/`Every`/`Race` 与 `Exclusive`/`Parallel` Gateway 语义 | 核心目标 1 | `Q05-C1-Z3`、`Q05-C1-Z4`、`Q05-C1-Z5` |
| **核心目标 2**：`ActivityManager` 持久化、准入防御与真实 PG 并发 CAS 安全 | 核心 | 契约 2（`Q05-C2-Z1..Z5`）双后端双数据库全绿 |
| `REQ-04` `_Activity_`/`_InteractionEvent_`/`activityInteraction`/命名空间与幂等重放 | 核心目标 2 | `Q05-C2-Z1` |
| `REQ-05` 非法调用与 `userRef`/角色准入精确拒绝并原子回滚 | 核心目标 2 | `Q05-C2-Z2` |
| `REQ-06` `stateVersion` CAS 乐观锁与真实 PG 双连接并发抢占安全 | 核心目标 2 | `Q05-C2-Z4`、`Q05-C2-Z5` |
| `REQ-07` 经典业务流（好友申请、多角色审批、订单履约）双库端到端 | 核心目标 2 | `Q05-C2-Z3` |
| **核心目标 3**：工作流生成式模糊测试防线与零冲突合入 `main` | 核心 | 契约 3（`Q05-C3-Z1..Z5`）+ 坏真值敏感性 + `origin/main` 干净克隆全门禁 |
| `REQ-08` `activity_generative_fuzz`（40 种子 CI / ≥150 种子验收 + 坏真值敏感性） | 核心目标 3 | `Q05-C3-Z1`、`Q05-C3-Z2`、`Q05-C3-Z3` |
| `REQ-09` 并行独占写边界、`.mbti` 零漂移、零警告、零 PG 孤儿库 | 核心目标 1–3 | `Q05-C3-Z4`（`check_q05_gates.mjs` `G1..G7` 全绿） |
| `REQ-10` 合并 `origin/main`、PR 合入 `main` 并在 `origin/main` 干净克隆复验 | 核心目标 3 | `Q05-C3-Z5` + 独立验收者在 `origin/main` 干净克隆执行全量 `bash scripts/ci.sh` 与 `15/15` 合同单元 |

- **完成定义**：3 份验收契约（15/15 合同单元，`unknown = 0`，`failed = 0`）在 `--target native` 与 `--target js` 全部通过，全部风险（`5/5`）标为 `已退休`，全部里程碑（`3/3`）由独立验收者判为 `已完成`，且 `origin/main` 干净克隆上全量 `bash scripts/ci.sh` 退出码为 `0`。

## 3. 决定登记

- **D-01（Arena 无环声明与编译图表示）**：
  - **结论**：提供不可变构造器 `Activity`、`ActivityGroup`（`GroupKind`: `Any` / `Every` / `Race`）、`Gateway`（`GatewayKind`: `ExclusiveSplit` / `ExclusiveJoin` / `ParallelSplit` / `ParallelJoin` / `Unconfigured`）、`Transfer`（携带 `TransferCondition`：`Unconditional` / `Predicate(@core.BoolExp)` / `NamedGuard(String)` / `DefaultBranch`）与 `ActivityEvent`；`ActivityCall::compile` 将整图编译为纯索引 Arena（`nodes : Array[GraphNode]`、`seqs : Array[ActivitySeq]`、`transfers : Array[CompiledTransfer]`，边全部以 `NodeId(Int32)` / `SeqId(Int32)` / `TransferId(Int32)` 表示），禁止双向指针和全局可变单例池。
  - **理由**：彻底消除旧版 TS `InteractionNode`/`ActivityGroupNode`/`parentSeq` 引用环，契合 MoonBit `--target native` Perceus 引用计数零泄漏要求，且支持确定性 JSON 状态序列化。
  - **证据位置**：`docs/agent-project-profile.md` 第 3–4 节；`docs/axiom-activity-workflows/reference/check_q05_gates.mjs` (`G2`)。
  - **被否替代方案**：采用 `Ref` 或互指 `struct` 链表还原 TS `ActivityCall.ts`（在 native Perceus 下产生确定性内存泄漏，违反架构红线）。
  - **错误返工后果**：需重写整个 `src/activity/` 编译与状态机层（跨全部里程碑返工）。

- **D-02（编译期拓扑校验与结构化 Gateway 规则）**：
  - **结论**：`ActivityCall::compile` 强制 fail-fast 校验：拒绝空活动、重复活动名/节点名/交互名、空 `ActivityGroup`、跨层或穿透子组的 `Transfer`、非网关节点多出边、有向环（DFS 判环）、入口/出口不唯一、以及 `Gateway` 合法性（`Unconfigured` 一律拒绝；`ExclusiveSplit` 需 ≥2 出边、至多 1 条 `DefaultBranch` 且其余出边均带条件；`ExclusiveJoin` 需 ≥2 入边且 ≤1 出边；`ParallelSplit` 需 ≥2 出边并与匹配 `ParallelJoin` 良构闭合；禁止悬空网关）。全部编译错误返回结构化 `ActivityError`。
  - **理由**：兼顾旧版 `review-repro-activity.spec.ts` F4（裸网关不静默卡死）与 Q-05 要求的完整条件/并行 `Gateway` 编排能力。
  - **证据位置**：`/Users/camus/Work/interqat/interaqt/tests/runtime/review-repro-activity.spec.ts`；队列 Q-05 正文第 230、233 行。
  - **被否替代方案**：(a) 一律拒绝所有 `Gateway`（违反 Q-05 核心目标 1 与 `activity_generative_fuzz` 网关拓扑要求）；(b) 允许任意非结构化无环/有环自由 Petri 网（状态树序列化与漂移检测无界、极易产生不可达死锁）。
  - **错误返工后果**：需重构状态树格式与模糊测试拓扑生成器。

- **D-03（纯函数状态树推进、规范化 JSON 持久化与定义漂移检测）**：
  - **结论**：持久化状态树 `ActivityStateData` 采用无父指针递归值树（`SeqStateData { current : NodeStateData? }`，`NodeStateData = Interaction(node_name) | Group(node_name, children) | Parallel(split_name, join_name, branches)`），按稳定键序规范化 JSON 落盘 `_Activity_.state`；状态推进为纯函数 `advance_state`：
    - `Any`：任一子分支首步完成后，若该分支有后继则立即剪枝所有兄弟分支，仅留活跃分支走完后组完成；若为单步则组立即完成；
    - `Every`：全部子分支 `current == None` 时组完成；
    - `Race`：任一子分支尾节点完成时组立即完成；
    - `ExclusiveSplit`：按声明顺序求值出边条件（基于当前 `InteractionContext` 与已注册命名守卫），命中首个真值或 `DefaultBranch` 并立即穿透激活目标节点（支持级联网关）；无命中且无默认分支报 `NoMatchingGatewayBranch` 并回滚；
    - `ExclusiveJoin`：立即穿透至其后继节点（无后继则序列完成）；
    - `ParallelSplit` / `ParallelJoin`：分叉时同步激活全部出边分支；任一分支到达 `ParallelJoin` 标记完成，全部分支到达后释放并推进至 `ParallelJoin` 后继。
    水合时严格经 `@json.parse` 反序列化（禁止对 `_Activity_.state` 做裸字符串相等比较，兼容 PostgreSQL `JSONB` 空格规范化与 SQLite `TEXT`），并校验节点存在性、类型匹配及分支数（`Any` 允许 `1..declared`，`Every`/`Race`/`Parallel` 严格相等），否则报 `DefinitionDrift` / `CorruptedState`。
  - **理由**：与 `interaqt` `ActivityCall.ts` 精确对齐，无父指针避免循环引用，且纯函数推进与结构化 JSON 解析便于跨 SQLite/PG 一致性与独立指称预言机逐字段对账。
  - **证据位置**：`/Users/camus/Work/interqat/interaqt/src/builtins/interaction/activity/ActivityCall.ts:135-227,477-522`；`docs/axiom-activity-workflows/evidence/d1/d04_vertical_experiment.log`。
  - **被否替代方案**：在运行时为每次水合构造带父指针的可变对象树（在 native Perceus 下产生引用环）。
  - **错误返工后果**：需重做状态序列化格式、漂移测试与模糊测试对账逻辑。

- **D-04（零侵占 `Controller::dispatch` 集成、包依赖隔离与事务内 CAS 推进协议）**：
  - **结论**：不修改 `src/core/`、`src/storage/`、`src/runtime/` 任何文件；`src/activity/moon.pkg` 严格遵守 `docs/agent-project-profile.md` 第 4 节依赖表，仅声明 `core`、`driver`、`storage`、`runtime`、`json`（测试附加 `async`），**严禁依赖 `fluxionlab/axiom/computations`**（`REQ-07` 经典业务流中的派生计数与状态机在测试中通过 `@runtime.ComputationHandle` 插件协议注册验证，与并行 `Q-04` 完全零耦合）。`ActivityManager` 产出 `_Activity_`、`_InteractionEvent_`、`activityInteraction`（`1:n`）及 `<activityName>:<interactionName>` 命名空间 `EventSource` / `Interaction`（保留用户 `payload`、`conditions`、`idempotency`；自动生成的准入 `Condition.name` 采用合法标识符 `admit_<activityName>_<interactionName>`，不含冒号），并通过 `bind_controller(controller)` 注册：
    1. **准入守卫（`register_condition`）**：事务内检查 `activityId`（优先 `metadata["activityId"]`，次选 `payload["activityId"]`）、`_Activity_` 归属与可用性、状态水合无漂移，以及用户声明的 `conditions`（含角色与基于 `activityInteraction` 关联的 `userRef` 守卫）；非法立即拒绝并回滚。
    2. **事务动作（`register_action`）**：首步无 `activityId` 创建 `_Activity_`（`stateVersion = 0`）；否则在调用用户业务动作前重读 `_Activity_` 并二次确认步骤可用性（防止 `READ COMMITTED` 下准入与动作间并发提交造成多余业务写入）；用 `MatchExp::And(Eq("interaction_name", Text(scoped_name)), IsNull("activity"))` 在当前 MVCC 事务内精确定位刚插入的 `_InteractionEvent_` 并调用 `write_ctx.create_relation("activityInteraction", activity_id, ev_id)`；调用用户注册的业务步骤动作（透传解析后的 `activity_id`）；计算 `next_state`；执行 `write_ctx.atomic_compare_and_set(RecordField("_Activity_", activity_id, "stateVersion"), Int(cur_ver), Int(cur_ver + 1L), default_value=Some(Int(0L)))`；CAS 返回 `false` 立即抛出 `ActivityStateError::ConcurrentModification` 触发整笔事务原子回滚；CAS 成功后（持有行锁）调用 `write_ctx.update_fact("_Activity_", ..., state=next_state_json)`。
    3. **`after_dispatch`（`register_after_dispatch`）**：输出 `activityId`、`nextState`、`stateVersion`、`completed` 并合并用户自定义 `after_dispatch` 输出（自动被 `_DispatchIdempotency_` 缓存供幂等重放）。
  - **理由**：100% 满足并行 `worktree` 独占写目录与包 DAG 边界，经 `d1` 真实双库双后端实验证实可行，且完整复用 `Controller::dispatch` 幂等短路、事务重试、派生计算调度与提交后副作用隔离。
  - **证据位置**：`docs/axiom-activity-workflows/evidence/d1/d04_vertical_experiment.log`、`src/runtime/controller.mbt:1121-1334`、`src/storage/atomic.mbt:511-557`、`src/storage/er_storage.mbt:2997-3009`、`docs/agent-project-profile.md` 第 4 节。
  - **被否替代方案**：修改 `src/runtime/controller.mbt` 新增 `open` 钩子（违反并行独占写目录硬约束，合入 `main` 时与 `Q-06`/`Q-07` 产生 `.mbti` 冲突）。
  - **错误返工后果**：若 `Controller::dispatch` 某处无法无侵占集成，须升级独立评审并重新协商接口边界。

- **D-05（错误分类与双入口一致性）**：
  - **结论**：定义 `pub(all) suberror ActivityError`（编译期）与 `pub(all) suberror ActivityStateError`（运行期）；准入或动作内触发的 `ActivityStateError` 携带确定性机器可读前缀码（如 `[AXIOM_ACTIVITY:<Variant>]`），提供 `classify_runtime_error(@runtime.RuntimeError) -> ActivityStateError?` 解码器及 `ActivityManager::dispatch(...)` 便捷封装（直接委托 `Controller::dispatch`），确保直接调用 `controller.dispatch` 与调用 `manager.dispatch` 拥有完全一致的事务与错误分类语义。
  - **理由**：`Controller::dispatch` 的 `lift_runtime_error` 将未知错误统一包装为 `RuntimeError::AdmissionDenied` / `RuntimeError::ActionFailed`，结构化前缀码使调用方与预言机无需修改 `RuntimeError` 定义即可零歧义识别每个 `ActivityStateError` 变体。
  - **证据位置**：`src/runtime/controller.mbt:955-1028,610-772`。
  - **被否替代方案**：往 `RuntimeError` 新增变体（违反独占写边界）。
  - **错误返工后果**：局部影响错误解析辅助与测试断言。

- **D-06（生成式模糊测试独立预言机与坏真值敏感性架构）**：
  - **结论**：在 `src/activity/activity_generative_fuzz_test.mbt` 使用 `mulberry32(seed)` 生成深度 `0..2` 随机拓扑（顺序链 + 嵌套 `Any`/`Every`/`Race` + `ExclusiveSplit/Join` + `ParallelSplit/Join` + 角色约束）并在双并行实例上执行 `30..60` 步合法/非法混合 `Controller::dispatch`；预言机独立基于生成 AST 重实现工作流语义与业务记录计数，逐步骤比对可用集合、错误族、规范化状态 JSON、`stateVersion`、完成态、跨实例隔离与业务表/事件表计数；支持 `AXIOM_ACTIVITY_FUZZ_SEEDS`（默认 `40`，验收 `>= 150`），内置 4 类典型坏真值敏感性对照测试。
  - **理由**：覆盖 `interaqt` `activityGenerativeFuzz.spec.ts` 全域并扩展至 `Gateway`、角色约束与真实 PostgreSQL。
  - **证据位置**：`/Users/camus/Work/interqat/interaqt/tests/runtime/activityGenerativeFuzz.spec.ts`；队列「各项共同约定」第 4 条。
  - **被否替代方案**：仅手写静态场景用例或复用生产 `ActivityCall` 充当预言机（违反独立预言机原则，无法发现实现共因缺陷）。
  - **错误返工后果**：需重写测试生成器与预言机，不返工生产代码。

## 4. 风险清单

| 编号 | 不确定的量 | 依赖决定 | 状态 | 消除方式与预设分支 |
|---|---|---|---|---|
| **R-01** | Q-03 冻结的 `core`/`storage`/`runtime` 接口是否足以在不修改独占目录外文件的前提下支撑 `ActivityManager` 全功能（含 `OneToMany` 关联 `_InteractionEvent_`、CAS 与幂等重放） | `D-04`, `D-05` | **已退休** | 立项 `d1` 经隔离克隆真实代码实验退休（`evidence/d1/d04_vertical_experiment.log`：SQLite + 真实隔离 PG `127.0.0.1:55439`，`native 2/2 ok`、`js 2/2 ok`，零警告、零修改 `src/`）。 |
| **R-02** | 复杂嵌套 `Gateway`（`Exclusive`/`Parallel`）与 `ActivityGroup` 混编在 Arena 图上的编译判环、良构配对校验与漂移检测是否存在漏判 | `D-01`, `D-02`, `D-03` | **已退休** | Cycle 2 独立验收在 commit `1f260ad`（代码检查点 `c9383de`）干净克隆上经 `check_q05_contracts.mjs --contract 1`（`Q05-C1-Z1..Z5` `5/5 passed`、`native 16/16` / `js 16/16`）与对抗审查实测确认：三阶段编译覆盖全部非法拓扑（四方向与跨表亲跨层转移、5 类环、重复边、SESE 并行配对、根入口无上下文 `ExclusiveSplit`），`Any`/`Every`/`Race`/多级嵌套与 `Exclusive`/`Parallel` 双向混编及漂移/损坏校验全绿无阻塞缺陷而退休。 |
| **R-03** | 事务内通过 `interaction_name = scoped_name AND activity IS NULL` 定位并绑定 `activityInteraction` 在竖切真实工作流与 `BusinessTransactionScope` 多步事务下是否严格唯一且兼容下游 `Scheduler` | `D-04` | **已退休** | Cycle 1 独立验收在 commit `9be74ed` 干净克隆上经 `Q05-C2-Z1`（单步 `Controller::dispatch` + 多步 `BusinessTransactionScope`）与 `Q05-C2-Z4` 在 SQLite 与真实隔离 PostgreSQL（`127.0.0.1:55439`）及 `native`/`js` 双后端实测全部通过、零未绑定事件残留而退休（`M-02 Step 2.2` 并发场景进一步复核 `R-04`）。 |
| **R-04** | 真实 PostgreSQL（`127.0.0.1:55439`）双连接多轮并发抢占同一步骤在 `native` (`libpq`) 与 `js` (`pg`) 双后端下的 `READ COMMITTED` CAS 竞争与 `SERIALIZABLE` 重试收敛表现 | `D-04`, `D-05` | **已退休** | Cycle 3 独立验收在 commit `192da06`（含代码检查点 `0c96ce8`）干净克隆上经 `Q05-C2-Z5` 实测退休：真实隔离 PG（`127.0.0.1:55439`）双独立 `PostgresDriver`/`Controller` 连接配合动作内同步屏障完成 `READ COMMITTED` 6 轮（全部 `ConcurrentModification`）与 `SERIALIZABLE` 6 轮（全部 PG `40001` 重试收敛至 `InteractionNotAvailable`），在 `native` (`libpq`) 与 `js` (`pg`) 双后端均严格单赢家、业务表/事件表/派生 `RaceTracker.claim_count` 零脏写、双驱动 `active_tx_count == 0` 且零孤儿库。 |
| **R-05** | `activity_generative_fuzz` 40 种子常驻 CI 耗时、150 种子扩展耗时，以及最终合并最新 `origin/main`（可能含并行 `Q-04`/`Q-06` 提交）时的零冲突与零回归 | `D-06` | **已退休** | Cycle 5 独立验收在 `origin/main`（PR #1 合并提交 `a99999dd43bfe9df2000584ec983ee98b50ff268`）干净克隆 `/tmp/axiom-q05-verify-c5` 上实测退休：无 rebase 合并主干 `d61f6a0` 后经 PR #1 合入零冲突且 `G1` 对 `origin/main^1` 核验全部 56 文件零越界；40 种子 `native 8.15s (cold)` / `js 3.08s`（远低于 `< 15s`），150 种子 `native 4.85s` / `js 5.14s` 均 `15/15 passed`；全量 `bash scripts/ci.sh` 全绿（`wasm-gc 10/10`、`native 138/138`、`js 138/138`），清理后本克隆/工作树 PG 孤儿库为 `0`。 |

## 5. 验收契约

可执行权威判定器位于 `docs/axiom-activity-workflows/reference/check_q05_contracts.mjs`（15 个合同单元 + 进程/未标签测试健康门禁）与 `check_q05_gates.mjs`（7 项门禁，含与 `src/driver/pg_common.mbt` 完全一致的 `fnv1a32_hex` 孤儿库识别与 `5432` 端口拒绝）。

- **公共信任基**：MoonBit 1.0 工具链与标准库文档语义、仓库既有门禁 `bash scripts/ci.sh`、SQLite 与本机隔离 PostgreSQL `axiom-pg-test`（`127.0.0.1:55439`）文档化 SQL/MVCC 语义。
- **公共未知即失败规则**：任何合同单元在 `native` 或 `js` 任一目标缺少测试、双目标通过数不等、出现未登记的 `[Q05-*]` 标签、测试进程非零退出或任一未打标签测试失败（`runHealth.healthy == false`）、出现越界改动文件、指向 `5432` 端口、存在本 worktree `axiom_test_<fnv1a32_hex>_*` 孤儿库，或 `src/activity/` 尚为空包，均分类为 `unknown` / `failed` 并以非零码退出。
- **公共残余容忍**（抄录自 Task「价值判断」）：核心语义不变量残余缺陷容忍度为 **0**；`moon check --deny-warn` 编译警告容忍度为 **0**；PostgreSQL `axiom_test_*` 孤儿库残留容忍度为 **0**。
- **资格化证据（d1 复测）**：
  - `node docs/axiom-activity-workflows/reference/check_q05_gates.mjs . --self-test-negative` → 退出码 `0`（**8/8 负向探针全部拦截**：越界路径、`src/activity/moon.pkg` 禁引 `computations`、FFI 泄漏、全局可变注册表、Perceus 自引用/`Ref` 环、禁连 `5432` 端口、缺省端口 URL、以及基于 `fnv1a32_hex` (`7cee2017`) 的非 `"activity"` 命名前缀孤儿库检测，输出见 `evidence/d1/gates_neg_selftest.json`）。
  - `node docs/axiom-activity-workflows/reference/check_q05_contracts.mjs . --self-test-negative` → 退出码 `0`（**8/8 探针通过**：缺失单元、单目标缺失、单目标失败、双目标数量漂移、未登记标签、未打标签测试失败、非零进程退出与正向健康通过，输出见 `evidence/d1/contracts_neg_selftest.json`）。
  - 真实 `moon test -v` 格式核实与 8 样本单位成本实测（`core`/`driver`/`computations`/`runtime` × `native`/`js`）：单包套件中位耗时 `194.9 ms`，单测试中位耗时 `16.3 ms/test`（`evidence/d0/unit_cost_probe.json`）。

| 契约 | 对应核心目标 | 人口权威来源 | d1 真实切片运行结果（`evidence/d1/contracts_baseline.json`） | 实测单位成本 |
|---|---|---|---|---|
| **契约 1** | 核心目标 1（Arena 声明、校验与 Group/Gateway 语义） | `check_q05_contracts.mjs --contract 1` 派生 5 单元 `Q05-C1-Z1..Z5` + `src/activity/**` `moon test -v`（`native`+`js`） | 通过 `0` / 失败 `0` / 未知 `5`（`runHealth.healthy = false`，`src/activity/` 尚未创建） | `16.3 ms/test`（8 样本中位）；预计 `native+js` 契约 1 运行 `< 1s` |
| **契约 2** | 核心目标 2（`ActivityManager`、准入、业务流与 PG 并发 CAS） | `check_q05_contracts.mjs --contract 2` 派生 5 单元 `Q05-C2-Z1..Z5` + SQLite/PG 双库双后端运行 | 通过 `0` / 失败 `0` / 未知 `5`（`runHealth.healthy = false`，`src/activity/` 尚未创建） | `40.9–42.7 ms/test`（参考 `runtime` PG 测试实测）；预计契约 2 `native+js` `< 6s` |
| **契约 3** | 核心目标 3（生成式模糊测试、独占门禁与合入 `main`） | `check_q05_contracts.mjs --contract 3` 派生 5 单元 `Q05-C3-Z1..Z5` + `check_q05_gates.mjs` (`G1..G7`) + `git diff` + `psql` | 通过 `0` / 失败 `1`（`Z4` 因 `G2` 检出 `src/activity/` 为空 `unknown`） / 未知 `4` | `check_q05_gates.mjs` 实测 `~1.0s`；全量 `ci.sh` 实测 `~42s`；40 种子 fuzz 预计 `2–6s`，150 种子预计 `10–25s` |

## 6. 圈计划

| 里程碑 | 状态 | 覆盖要求 | 前置 | 退休风险 | 进度量目标 | 估算圈数及依据 | 量反映不了的完成条件 |
|---|---|---|---|---|---|---|---|
| **M-01** | `已完成` | `REQ-01`, `REQ-04`, `REQ-06`(单步 CAS), `REQ-09` | 无（`R-01` 已退休） | `R-03` | `0 -> 4`（`Q05-C1-Z1`, `Q05-C2-Z1`, `Q05-C2-Z4`, `Q05-C3-Z4`） | **1–2 圈**（端到端竖切片：Arena 声明+基础线性/`Any` 编译 → `ActivityManager` → `Controller::dispatch` → SQLite & 真实 PG 持久化/CAS/幂等重放 + `G1..G7` 门禁） | 零双向引用环、零全局可变注册表、零 `computations` 依赖经 `G2` 与对抗审查确认；`src/activity/pkg.generated.mbti` 公共 API 清晰且双目标一致 |
| **M-02** | `已完成` | `REQ-02`, `REQ-03`, `REQ-05`, `REQ-06`(并发), `REQ-07`, `REQ-09` | `M-01` | `R-02`, `R-04` | `4 -> 11`（`Q05-C1-Z2..Z5`, `Q05-C2-Z2`, `Q05-C2-Z3`, `Q05-C2-Z5`） | **2 圈**（2 步：Step 2.1 全量编译校验+Group/Gateway 编排；Step 2.2 准入拒绝全矩阵+三大经典业务流+真实 PG 双连接并发 CAS & `SERIALIZABLE`） | 真实 PG 双连接并发抢占在 `native` 与 `js` 均发生真实竞争且严格仅 1 赢家、零脏写、零孤儿库；三大业务流使用 `@runtime.ComputationHandle` 零耦合 `computations` |
| **M-03** | `已完成` | `REQ-08`, `REQ-09`, `REQ-10` | `M-02` | `R-05` | `11 -> 15`（`Q05-C3-Z1..Z3`, `Q05-C3-Z5`） | **2–3 圈**（2 步：Step 3.1 `activity_generative_fuzz`+150 种子+坏真值自检；Step 3.2 合并 `origin/main` + PR 合入 `main`） | 生产代码独立坏真值注入被预言机立即捕获；`origin/main` 干净克隆上 `bash scripts/ci.sh` 与 `15/15` 全绿且 `psql` 零孤儿库 |

### 里程碑验收命令与初始步划分

- **M-01（端到端竖切片：Arena 基础声明/编译 → `ActivityManager` → `Controller::dispatch` → SQLite/PG 持久化、CAS 与幂等重放 + 门禁）**：
  - 验收命令：`node docs/axiom-activity-workflows/reference/check_q05_contracts.mjs . --contract all`（核验 `Q05-C1-Z1`, `Q05-C2-Z1`, `Q05-C2-Z4`, `Q05-C3-Z4` 4 项通过且 `runHealth.healthy == true`）、`node docs/axiom-activity-workflows/reference/check_q05_gates.mjs .`、`bash scripts/ci.sh`。
  - **Step 1.1**：创建 `src/activity/moon.pkg`（仅依赖 `core`, `driver`, `storage`, `runtime`, `json`，测试附加 `async`，严禁依赖 `computations`）、不可变声明构造器与 Arena 编译基础（`NodeId`/`SeqId`/`TransferId`、线性与基础 `Any` 组、规范化 JSON 编解码与 `@json.parse` 水合）、完整 `ActivityManager`（`_Activity_`, `_InteractionEvent_`, `activityInteraction`, 命名空间包装, 合法标识符 `Condition.name`, 准入/动作重查/事件绑定/CAS `stateVersion` 推进/`after_dispatch`/幂等重放与 `classify_runtime_error`），交付 `[Q05-C1-Z1]`、`[Q05-C2-Z1]`、`[Q05-C2-Z4]` 双后端（SQLite + 真实 PG）测试并执行 `moon info && moon fmt`，通过 `check_q05_gates.mjs` (`G1..G7`, `Q05-C3-Z4`) 与全量 `bash scripts/ci.sh`。
- **M-02（完整编译校验、Group/Gateway 编排语义、准入防御矩阵、三大经典业务流与真实 PG 双连接并发 CAS）**：
  - 验收命令：`node docs/axiom-activity-workflows/reference/check_q05_contracts.mjs . --contract 1`、`node docs/axiom-activity-workflows/reference/check_q05_contracts.mjs . --contract 2`、`node docs/axiom-activity-workflows/reference/check_q05_gates.mjs .`、`bash scripts/ci.sh`。
  - **Step 2.1**：补全编译期 fail-fast 非法拓扑拒绝矩阵（`[Q05-C1-Z2]`）、完整 `ActivityGroup` 语义（`Any` 多步剪枝、`Every`、`Race`、多级嵌套与 group-as-root，`[Q05-C1-Z3]`），以及完整 `Gateway` 编排（`ExclusiveSplit`/`ExclusiveJoin` 条件与默认分支 `[Q05-C1-Z4]`、`ParallelSplit`/`ParallelJoin` 并行分叉汇合与混合嵌套 `[Q05-C1-Z5]`），通过 `check_q05_contracts.mjs --contract 1`（5/5）与 `check_q05_gates.mjs`。
  - **Step 2.2**：补全事务准入拒绝与原子回滚全矩阵（缺/未知/串号 `activityId`、定义漂移/分支数漂移/损坏状态、已完成/已剪枝/未激活步骤、角色与跨步 `userRef`，`[Q05-C2-Z2]`）、三大经典多角色业务工作流（好友申请含基于 `@runtime.ComputationHandle` 的派生计数/状态机、多角色审批、订单履约，SQLite + 真实 PG，`[Q05-C2-Z3]`）以及真实 PostgreSQL 双连接多轮并发抢占 CAS & `SERIALIZABLE` 竞争测试（`[Q05-C2-Z5]`），通过 `check_q05_contracts.mjs --contract 2`（5/5）与全量 `bash scripts/ci.sh`。
- **M-03（生成式模糊测试防线、150 种子压力验证与合入 `main` 闭环）**：
  - 验收命令：`node docs/axiom-activity-workflows/reference/check_q05_contracts.mjs . --contract all --fuzz-seeds 150`、`node docs/axiom-activity-workflows/reference/check_q05_gates.mjs .`、`bash scripts/ci.sh`（终态在 `origin/main` 干净克隆上复验）。
  - **Step 3.1**：实现 `src/activity/activity_generative_fuzz_test.mbt`（`mulberry32` 随机拓扑含顺序链/嵌套 Group/条件与并行 Gateway/角色约束、双实例合法与非法交错、独立指称预言机逐字段对账、SQLite 40 种子 + 真实 PG 覆盖 + 4 类坏真值敏感性自检，`[Q05-C3-Z1]`..`[Q05-C3-Z3]`），完成 `AXIOM_ACTIVITY_FUZZ_SEEDS=150` 验证与全量 `bash scripts/ci.sh`。
  - **Step 3.2**：将最新 `origin/main` 合并进分支（`git merge origin/main`，不用 rebase），确认独占目录与 `.mbti` 零冲突、全量 `bash scripts/ci.sh` 与 `150` 种子扩展测试全绿，执行 `gh pr create --fill` 与 `gh pr merge --merge` 合入 `main`，标 `M-03` 为 `待审` 交验收者在 `origin/main` 干净克隆上终态核验（`Q05-C3-Z5`）。

## 7. 估算与硬预算

- **预计总圈数 `C = 6`**：
  - 依据：共 5 个初始实现步（`M-01`: 1 步，`M-02`: 2 步，`M-03`: 2 步），参考本项目前序任务 Q-03 终止总结实测单位成本（工作者均值 `18.3 min/步`、新功能步 `22.3 min/步`、修复续用 `10.3 min/步`；独立验收者均值 `8.3 min/圈`；独立评审 `4.75 min/轮`、复评率 `0/9`），预留 1 圈缺陷修复缓冲 → `C = 6` 圈（预计总墙钟约 `2.2–2.8 小时`）。
  - 下一次核对点：`M-01` 验收结束（Cycle 1）核对实际单步耗时与合同单元吞吐。
- **用户硬预算**：
  - 付费外部调用上限：**0**（来源：Task「价值判断」；当前已用量：`0`）。
  - 独占写边界硬约束：严禁改动 `src/activity/**` 与 `docs/axiom-activity-workflows/**` 之外任何文件（来源：Task `REQ-09`；当前越界数：`0`）。
  - 无额外时间或圈数硬限额；超过 `C` 不自动停止。
