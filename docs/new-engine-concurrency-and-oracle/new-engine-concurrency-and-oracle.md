```text
status: 已完成
design-round: 1/3
cycle: 11/11
current-milestone: M-03
milestones: 3/3
risks: 7/7
progress: step2_concurrency_milestones_remaining(down): 10, 2, 0 || 12, 9, 4, 0 || 10, 7, 5, 4, 3, 1, 0
reentries: 0
next-step: 无（任务已完成，交主 agent 补充终止总结并向用户报告）
```

# 设计文档：新内核并发止血、参考语义裁判与两级锁并发改造

## 1. 背景与基线

- **Git 基线**：`origin/main` = `8940475b`（2026-12-30 快进同步，已合入并关闭 `#64`–`#74` 及对应 `docs/escaped-defects/2026-12-30-issue-64..74-*.md` 回归测试）。
- **工作树状态**：`docs/agent-project-profile.md` 已更新补充新内核四包、冻结 v2 门禁与缺陷复盘协议；既有未跟踪草稿 `docs/architecture/new-engine-refactor-paradigm-audit.md` 保持不动（严禁提交或删除）；21 个冻结 v2 包（相对 `9cb5d759`）零改动。
- **基线测试与门禁实测**（证据：`docs/new-engine-concurrency-and-oracle/evidence/d0/baseline_and_slices.txt`）：
  - 完整 `bash scripts/ci.sh`：**PASS**（exit 0，24m28s）：`moon fmt --check`、`moon info`（native/js `.mbti` 零分叉）、`moon check --deny-warn`（native + js）、`wasm-gc` 全纯包（`core` 182、`text` 18、`digest` 2、`calendar` 11、`ontology` 5、`plan` 110、`sql_compiler` 48）、`scripts/must-not-compile.sh`（27/27 拒错 + 4 内部包外部导入阻断）、`scripts/every-bound-is-needed.py`（`frozen_v2=21/21`, `shared_infra=3/3`, `bounds_verified=5`, `sql_plan_op_bijection=active(OK)`，当前 `SqlPlanOp`/`PlanOpTag` 各 56 变体）、`native` 与 `js` 全量测试 0 失败。
  - 新内核 4 包增量门禁（`./src/ontology ./src/plan ./src/sql_compiler ./src/engine`，379 tests）：`native` `71.8s`、`js` `68.2s`。
- **问题现状证据**（`evidence/d0/step0_population.txt`、`step1_step2_population.txt`、`pg_experiments.txt`）：
  1. 步骤 0 人口：`src/engine/` 非测试代码含 8 处 `40001/40P01/55P03` 重试循环（全为 0ms 紧循环）；`dispatch.mbt:4209-4236` 与 `erasure.mbt:1138-1163` 通过 `SELECT pg_advisory_xact_lock[_shared]` 取锁导致 `SERIALIZABLE` 快照前置冻结；`fire_due_timer` / `settle_external_receipt` / `settle_external_process` 的既有全局锁序为 `ErasureGates (1..9999) < "_CausalRoot_" UPSERT < "_ExternalReceipt_" 行锁 < SCC Gates (10001+) < 业务行锁`；`src/engine/` 有 9 个捕获 SQL 执行 `EXPLAIN` 的测试文件及 `m02_s22` 等 `pg_locks` 观测测试。
  2. 步骤 1 人口：写路径存在 Mode A (`CrossTableWarSiblingCte`) / Mode B (`MixedFoldSetSinglePublish`) / Mode C (`set_pushdown.mbt`) / Mode D (`fold.mbt` + `eval.mbt`) 及混合分段；`dispatch.mbt:5890-6019` 重复内联 `compile_policy_sql`；`Engine` 仅有布尔 `executed_op_tags()` 集合而无次数计数器；现有 `m02_s23_diff_150_seeds_test.mbt` 仅覆盖单一 4 表纯派生 Mode C。
  3. 步骤 2 人口：三条竖切 30/30 个交互全部推成 `Serializable`；`analysis.mbt:593-601` 对跨表 `Lookup` 无条件加双向边形成大 SCC；`IvmExtremumRefresh`、`IvmLookupRefresh`/`ReverseRefresh`、`CrossTableWarSiblingCte`、`IvmKeyedProjectionMerge` 存在单语句 `EvalPlanQual` 风险；`src/plan/` 与 `src/engine/` 共有 88 处 `IsolationLevel::Serializable` / `required_scc_gates` 断言；`phase3_r2_b03_b04_deadlock_test.mbt:641-652` 要求单行单分支常规路径保持 0 条 `OrderedLateralLockTag`。

## 2. 目标与完成定义

| 任务项 | 对应要求 | 确立方式 |
|---|---|---|
| 核心目标 1（步骤 0 并发止血） | `REQ-01`、`REQ-02`、`REQ-03` | 契约 1（A 类 PG 18 16 并发 × 600 次压测 + B 类 8 处重试循环/全部门锁点人口全覆盖 + 既有 `EXPLAIN`/`pg_locks`/死锁回归双目标全绿） |
| 核心目标 2（步骤 1 独立参考语义与全路径随机差分） | `REQ-04`、`REQ-05` | 契约 2（B 类全语法变体与写/读路径覆盖 + 独立内存参考求值器四项全等 + A 类 CI 100 种子 / 验收 500 种子双目标全绿 + C 类分歧按 `#63` 全查裁定） |
| 核心目标 3（步骤 2 两级锁与冲突组 `ReadCommitted`） | `REQ-06`、`REQ-07`、`REQ-08`、`REQ-09` | 契约 3（B 类全写入口冲突组与 D.1–D.7 Fail-Closed 白名单 + 6 类 PG 18 对抗用例 + A 类热点 0 失败 / 并发 1→16 吞吐扩展 / 随机并发线性化 0 违例 + C 类既有隔离级断言逐条裁定） |
| 全仓门禁红线 | `REQ-10` | `bash scripts/ci.sh` 全部 0..6 阶段（含冻结 v2 21/21 零 diff、`wasm-gc`、`must-not-compile.sh`、`every-bound-is-needed.py`、`native` + `js` 全量测试） |

- **完成定义**：全部 3 份核心目标验收契约通过，全部 7 条风险（`R-01`–`R-07`）均 `已退休`，全部 3 个里程碑（`M-01`–`M-03`）均为 `已完成`，且最终在干净克隆上执行完整 `bash scripts/ci.sh` 与 500 种子验收零失败。

## 3. 决定登记

### D-01：零行零列门锁表 + `SqlPlanOp::TableGateLock` 统一取代 `AdvisorySccGate` 并覆盖擦除/组门锁
- **结论**：
  1. `src/sql_compiler/ddl.mbt` 的 `compile_all_ddl` 为每个 `SubjectErasurePlan.erasure_gate_id` 生成 `CREATE TABLE IF NOT EXISTS "_Gate_Erasure_<id>" ()`，为每个需要门锁的 SCC（步骤 0）及冲突组（步骤 2）生成 `CREATE TABLE IF NOT EXISTS "_Gate_Scc_<id>" ()` / `"_Gate_Group_<id>" ()`（PostgreSQL 原生零列零行表，`pg_attribute` 用户列数 = 0，对 `scan_canary_across_public_schema` 零查询零副作用）。
  2. 在 `src/sql_compiler/ops.mbt` 将 `SqlPlanOp::AdvisorySccGate`（及 `PlanOpTag::AdvisorySccGateTag`）演进替换为 `SqlPlanOp::TableGateLock(gate_tables~ : ReadOnlyArray[String], exclusive~ : Bool, sql~ : String)`（配 `PlanOpTag::TableGateLockTag`，同步更新 `op_tag`、`all_sql_plan_op_variants_sample()` 与 `all_plan_op_tags()`，保持 56/56 严格 1-to-1 双射且零死 tag，使 `op55` 全标签覆盖测试 100% 真实命中）。同模式多张门锁表按 `(kind_rank, gate_id)` 去重升序编译为单条 `LOCK TABLE "_Gate_...", "_Gate_..." IN SHARE|EXCLUSIVE MODE`（保持 `O(1)` SQL 条数，PostgreSQL `LockTableCommand` 按列表从左到右加锁）。
  3. `Engine::dispatch` 与 `Engine::erase_subject` 在事务开启后、首条建立快照的查询之前，先执行擦除门锁 `TableGateLock`（`dispatch` 用 `SHARE MODE`，`erase_subject` 用 `EXCLUSIVE MODE`），再执行表组门锁 `TableGateLock`（步骤 0 用 `EXCLUSIVE MODE`，步骤 2 按交互用 `SHARE` / `EXCLUSIVE MODE`）。
  4. 保留 `SqlPlanOp::AdvisoryFairnessGate` 与能力门控接口 `Engine::acquire_fairness_gate(cap, tx, bucket_key, exclusive~)` 供既有非 schema 任意 `bucket_key` 测试（`42L`/`9001L`/`55001L`/`551001L`）继续运行。
- **理由**：实测 E1 证实 `LOCK TABLE` 在 `SERIALIZABLE` 下不提前建立事务快照，16 并发零重试下 160/160 全部成功（0 冲突 vs 旧咨询锁 147/160 冲突），零列建表天然避开 canary 扫描，且单条 `LOCK TABLE` 可直接无缝复用于步骤 2 的 `SHARE` / `EXCLUSIVE` 两级锁。
- **证据位置**：`docs/new-engine-concurrency-and-oracle/evidence/d0/pg_experiments.txt`（E1.1–E1.4）、`evidence/d0/step0_population.txt`。
- **被否替代方案**：① 新增 `TableGateLock` 同时保留 `AdvisorySccGate`（会导致 `AdvisorySccGateTag` 运行期永远不命中，破坏 `m05_s51_sql_plan_op_o1_explain_test` 100% `PlanOpTag` 实测覆盖）；② 继续用 `SELECT pg_advisory_xact_lock`（在 PG 中 `SELECT` 必然提前调用 `GetTransactionSnapshot()`，无法根治 1d 过期快照）；③ 为每张门锁表建占位列（会触发 `scan_canary_across_public_schema` 对门锁表发出无谓查询）。
- **若错了的返工后果**：若多表单条 `LOCK TABLE` 在某些路径引发锁序或观测歧义，只需改写 `compile_table_gate_lock_op` 与引擎锁调用点，局限于 `M-01` 内可控修改。

### D-02：定时器与外部回执结算路径严守既有锁序，仅原位替换为 `TableGateLock`
- **结论**：`fire_due_timer`、`ingest_external_receipt`、`settle_external_receipt`、`mark_external_receipt_manual_review`、`dismiss_external_receipt`、`settle_external_process` 严守既有全局锁序 `ErasureGates (1..9999 ASC) < "_CausalRoot_" UPSERT < "_ExternalReceipt_" 行锁 < SCC Gates (10001+ ASC) < 业务行锁` 不倒置；擦除门锁在事务开头快照前经 `TableGateLock(SHARE)` 获取，SCC 门锁在原位（`_CausalRoot_`/`_ExternalReceipt_` 之后）经 `TableGateLock(EXCLUSIVE)` 获取，不改变相对顺序，冲突交由 D-03 指数退避吸收。
- **理由**：`settle_external_receipt` 必须先锁读 `"_ExternalReceipt_"` 才能获知绑定的交互或外部过程及其 `required_scc_gates`；若将 `fire_due_timer` 或 `settle_external_process` 的 SCC 门锁提到 `"_CausalRoot_"` UPSERT 之前，会与 `settle_external_receipt` 产生确定性 `_CausalRoot_ <-> SCC Gate` 死锁。
- **证据位置**：Issue `#78` 共识 B、`evidence/d0/step0_population.txt`（`outbox_timer.mbt:2408-2465`, `causal_external_process.mbt:814-1024, 2104-2139, 2579-2611`）。
- **被否替代方案**：将 `fire_due_timer` 的 SCC 门锁提前到 `_CausalRoot_` 之前（会与 `settle_external_receipt` 死锁）。
- **若错了的返工后果**：死锁将在 `m03_s32` 与并发回归中被立即拦截，需恢复原序。

### D-03：全部 8 处重试循环统一全抖动指数退避与可配置退避基数
- **结论**：在 `src/engine/moon.pkg` 主 `import` 中引入 `"moonbitlang/core/async"`；为 `Engine::new` 与 `Engine::open` 增加向后兼容可选参数 `retry_base_delay_ms? : Int32 = 5`、`retry_max_delay_ms? : Int32 = 100`；在 `Engine` 内维护单调递增的原子/可变发号器（与 `@async.now()` 混合初始化 `DetRng`），由统一辅助函数 `sleep_retry_backoff(attempt)` 计算全抖动延迟 `rng.next_int(min(max_delay, base * 2^(attempt-1)) + 1)` 毫秒后调用 `@async.sleep`（基数为 `0` 时跳过睡眠以支持确定性瞬时单测）。`src/engine/` 全部 8 处 `40001/40P01/55P03` 重试循环统一调用该辅助函数；同时统一更新全部 9 个 `EXPLAIN` 测试跳过 `LOCK TABLE `，并更新 `m02_s22` 的 SCC `pg_locks` 观测断言为 `locktype = 'relation' AND relation = '"_Gate_Scc_<id>"'::regclass`。
- **理由**：0ms 紧循环使 16 并发无门锁热点与小表 `SIREAD` 伪冲突在 `max_retries=8` 内踩踏耗尽；独立每调用种子防止并发协程同相位重撞；可选参数默认生效且允许极端单元测试调小基数。
- **证据位置**：Issue `#78` 评论 `#8210461053` 第四节、`evidence/d0/step0_population.txt`（8 处 `max_retries` 循环与 9 处 `EXPLAIN` 测试）。
- **被否替代方案**：固定常数睡眠（仍会导致并发协程同相位惊群重撞）；全局固定种子 PRNG（多线程/协程同序重撞）；增大默认 `max_retries`（掩盖而非缓解退避问题，违反 Issue `#78` 默认 `max_retries=8` 验收口径）。
- **若错了的返工后果**：若默认 `5ms/100ms` 实测在 `post_ledger_entry` 16 并发下失败率接近 2%，仅需调整默认退避参数（由 `R-04` 跟踪），无跨里程碑返工。

### D-04：与被测 SQL 编译路径完全隔离的独立内存参考求值器 + 收口 `dispatch.mbt` 重复策略编译
- **结论**：
  1. 在 `src/engine/` 测试套件中建立独立内存参考求值器（零导入/零调用 `src/sql_compiler` 及 `src/engine/{eval,fold,set_pushdown,query}.mbt`），直接解释 `@ontology` AST，严格遵循 Issue `#63` 定稿八条「逐条分层折叠」形式语义：同层读 `s0` 初值、碰撞判定 `(wa & wb) | ((fa & fb) & (ra | rb))`、按声明全序 + PK 破平逐条折叠、Rule 6 已达成校验（本次派发同转移进入且此刻仍在该状态）、层末全量重算 5 类 `DerivedDef` 与核对 `GateDecl`、事务末核对 `CheckConstraint`/`UniqueConstraint`/FK、物化 4 种 `DispatchOutcome` 与非 Secret 列 `_version`/`_Change_` 审计记录、以及解释执行带 `LEFT JOIN` 3VL 与 `PolicySpec` 的只读 `QuerySpec`。
  2. 收口被测 SQL 侧内部重复策略编译：由 `src/sql_compiler/query_sql.mbt` 导出 `compile_policy_expr_sql` 供 `dispatch.mbt:5890-6019`（`enforce_caller_policy_in_tx`）复用并删除内联副本；**关键安全修正**：针对实测 E3 发现的 `query_sql.mbt:2008` `OnlyBy` 生成 `(($k) IS NOT NULL AND t."col" = $k)` 在 `NOT(OnlyBy)` + `$k IS NULL` 下翻转成 `TRUE`（fail-open）的陷阱，在 `compile_policy_expr_sql` 中依据 Kleene 3VL 确保 `OnlyBy` 生成纯粹等价比较（或保留 `UNKNOWN` 传播），使 `NOT(OnlyBy)` 在 `caller_id=None` 时严格为 `UNKNOWN`（fail-closed），同时保证顶层正向 `OnlyBy` 在 `IS TRUE` 下仍拒绝 `NULL`！
- **理由**：隔离实现避免裁判与被测 SQL/Mode D 犯相同错误；收口 `dispatch.mbt` 内联策略编译消除已知第二写者，同时避免合并时把 `Not(OnlyBy)` 搞成 fail-open 漏洞。
- **证据位置**：`evidence/d0/pg_experiments.txt`（E3：`not_onlyby_with_is_not_null=true`, `not_onlyby_pure_eq=null`）、Step-1 调研报告第 2 节。
- **被否替代方案**：直接把 `Engine` 强制 Mode D 当裁判（`#72` 已证明 Mode D 本身可能违背 `#63` 语义，且 Mode D 与读侧共享部分逻辑）；直接无条件把 `dispatch.mbt` 切到现有 `query_sql.mbt:2008`（实测 E3 证明会引入 `Not(OnlyBy)` fail-open 安全缺陷）。
- **若错了的返工后果**：若参考求值器本身对 `#63` 某条边界理解有误，会在 `M-02-S2` 10 种子校准切片中立即暴露，按 `#63` 修正参考求值器并重跑即可。

### D-05：执行路径可观测计数与全路径随机差分裁判（100 种子 CI / 500 种子验收）
- **结论**：
  1. 在 `Engine` 新增 `pub fn Engine::executed_op_tag_counts(self) -> ReadOnlyArray[(@sql_compiler.PlanOpTag, Int32)]`（或同步维护 `Map[@sql_compiler.PlanOpTag, Int32]`，并在 `reset_executed_op_tags()` 时一并清零），用于精确统计并断言每条写执行路径（Mode A `CrossTableWarSiblingCteTag`、Mode B `MixedFoldSetSinglePublishTag`、Mode C `SetBirthWithChangeTag`/`SetUpdateWithChangeTag`/`SetDeleteWithChangeTag`、Mode D `FoldWriteBackWithChangeTag`、以及混合分段）与读查询路径（`ReadQuerySelectTag` 等）的真实执行次数。
  2. 构建确定性（`mulberry32`）随机 Schema/规则/操作/读查询生成器，按种子随机组合覆盖：`Branch`、`KeyOrBornBranch`、多层级联、`Gate`、3VL `NULL` 与 `PolicyExpr`（`AllowAll`/`DenyAll`/`Predicate`/`Has`/`IsLive`/`IsLiveEntity`/`OnlyBy`/`And`/`Or`/`Not`）、`KeyedProjection`（`Count`/`Sum` + 归零删除）、`Lookup`、`GroupAggregate`（全 6 种 `AggOp`）、`Extremum`（`Latest`/`Earliest`）、`SameRowScalar`、`MatchBorn`/`MatchKeyOrBorn`/`MatchConst`/`MatchSelf`/`MatchUpFk`/`MatchByColEq`、`AddDelta`、`Delete`，并按种子结构覆盖 Mode A、Mode B、Mode C、Mode D 及混合分段。
  3. 每步操作后与独立内存参考求值器核对四项全等：① `Ok` vs `Refused(code)`（含 `Gate`/策略/`Refuse`/约束拒绝码）；② 全部 4 种 `DispatchOutcome`（`Unit`/`CreatedIds`/`UpdatedVersion`/`Projected`）；③ 全表业务行、`_version` 与 `_Change_` 审计集合；④ 随机生成的读查询 `QuerySpec`（含 `LEFT JOIN` 3VL 与 `PolicySpec`）结果。
  4. 常驻 CI 固定运行 **100 个种子**（`native` + `js`）；验收阶段通过扩展种子测试/运行器跑满 **500 个种子**（`native` + `js`）；分歧裁定遵循 `#63` 唯一准则（不默认 Mode D 正确），同步核实 `#69`–`#74` 回归测试全绿。
- **理由**：完整满足 Issue `#78` 共识 C 全部 4 条要求，为 `M-03` 并发改造提供单线程语义铁闸，并为 `M-03` 随机并发线性化测试直接复用参考求值器。
- **证据位置**：Issue `#78` 共识 C、`evidence/d0/step1_step2_population.txt`（全部 AST 变体计数）、`evidence/d0/baseline_and_slices.txt`（单种子约 `123ms`）。
- **被否替代方案**：仅在既有 `m02_s23_diff_150_seeds_test.mbt` 固定 4 表 schema 上补用例（无法覆盖 `Branch`/多层级联/`Gate`/`PolicyExpr`/Mode A/B/D/混合分段与 4 种 Outcome）；只靠布尔 `executed_op_tags()` 而不记次数（无法核实多种子下各路径真实命中频次）。
- **若错了的返工后果**：生成器若漏生某条写路径会导致路径计数断言直接为红，在 `M-02-S3` 内即时修补生成器分布即可。

### D-06：完整「读写 + 写写」冲突图构建、`erase_subject` 表锁隔离边界与 `Lookup` 写图边精化
- **结论**：
  1. 在 `src/plan/analysis.mbt` 新增完整冲突图构建 Pass：节点涵盖全部普通 `InteractionDecl`、全部合成 `TimerDecl` 交互，以及未通过互斥表锁与业务事务完全隔开的隐式 `Serializable` 系统入口代表节点（绑定外部过程结算 `ExternalProcessDecl`、外部回执仲裁）。
  2. **`erase_subject` 的独立表锁隔离边界（解决 `B-03`）**：`erase_subject` 在事务快照前持有 `"_Gate_Erasure_<id>"` 的 **`EXCLUSIVE MODE`** 表锁，而所有触碰对应主体覆盖实体（含 `IsLive`/`IsLiveEntity` 读取）的普通交互在快照前持有同一 `"_Gate_Erasure_<id>"` 的 **`SHARE MODE`** 表锁，二者在执行时间上严格互斥不重叠，在 PostgreSQL 18 下不会形成混合 `Serializable + ReadCommitted` 并发写偏序（见实验 E6）。因此，只要静态检查器机械证明冲突组内每个触碰/读取主体覆盖实体的交互其 `required_erasure_gates` 均已完整包含对应 `erasure_gate_id`（并在快照前取 `SHARE MODE`），`erase_subject` 不作为阻断该业务冲突组切换 `ReadCommitted` 的冲突图节点；若存在任何未受 `_Gate_Erasure_` 覆盖的漏项，则 Fail-Closed 将 `erase_subject` 视为混组 `Serializable` 节点阻断降级。
  3. 每个节点的列级读集 $R(t)$ 与写集 $W(t)$ 补全现有遗漏项：`OutboxDecl`/`TimerDecl`/`ExternalProcessDecl` 钩子的 `trigger_pred`/`payload_cols`/`input_cols`/`due_at_expr`/`causal_root_col`/`subject_id_col`，且 `GateDecl` 读列精确归属到能进入其 `entered_state` 的交互（不再全局污染无关交互）。
  4. 按列级 `WW ∪ RW ∪ WR` 构造无向冲突图并求连通分量 $\{C_1, \dots, C_m\}$；同时对每个未整组切入 `ReadCommitted` 的冲突组 $C_k$，保留组内列级有向依赖图 $G_{\text{SDG}}(C_k)$（含 `ww`/`wr`/`rw` 有向边）供 `D-08` 第二层收紧条件 4 使用。
  5. 精化 `build_table_write_graph` 中 `Lookup` 的边（原 `analysis.mbt:593-601`）：正向边 `host -> target` 仅在存在对 `host` 写入/出生 `pointer_fk` 的写者时必要，反向边 `target -> host` 仅在存在修改 `target_col`（或删除 `target_entity`）的写者时必要；当 `target_col` 为纯 `Fact` 且 `target_entity` 不可物理删除时，不存在运行期 `LookupReverseRefresh`，不伪造 `target -> host` 反向边，消除无意义的跨表假 SCC。
- **理由**：实测 EXP6 证明纯读写冲突即可产生写偏斜，故冲突组必须按 `WW ∪ RW ∪ WR` 划分；实测 E6 证明 `_Gate_Erasure_` `EXCLUSIVE` vs `SHARE` 表锁使 `erase_subject` 与业务 `ReadCommitted` 严格不重叠（0 写偏序），避免含隐私擦除的业务域被误锁在 `Serializable`；精化 `Lookup` 边消除无写者的静态外键展示查找导致的假 SCC 串行化。
- **证据位置**：Issue `#78` 共识 D.7、`evidence/d1/pg_d1_experiments.txt`（E6：`with_gate=false sum_v=2` vs `with_gate=true sum_v=1`）、Step-2 调研报告第 1.1 & 3.2 节。
- **被否替代方案**：将 `erase_subject` 无条件混入无向冲突图阻断所有含 `SubjectErasurePlan` 的业务域（锁死注销/预约等真实业务）；盲目删除 `Lookup` 双向边（可变 `target_col` 会破坏 `LookupReverseRefresh` 锁序导致 `40P01` 死锁）。
- **若错了的返工后果**：冲突组划分或擦除门锁覆盖漏项会在 `M-03` 混合隔离级写偏序对抗测试与随机并发线性化测试中被直接抓出；因封装在 `src/plan/analysis.mbt`，修正集中可控。

### D-07：组级单锚树免锁条件、两级门锁（含缺失锚回滚升级 `EXCLUSIVE`）与统一 `G_tbl` 有序预锁阶段
- **结论**：
  1. 在 `src/plan/types.mbt` 为 `CompiledInteractionPlan` 扩展静态并发计划字段（`conflict_group_id`、`group_gate_mode: None | Shared(gate_id) | Exclusive(gate_id)`、`unified_prelocks: ReadOnlyArray[UnifiedPrelockSpec]`，同步更新 `listing()` 与 `.mbti`），并由 `src/sql_compiler/ddl.mbt` 为每个需组锁表的冲突组生成零列门锁表 `"_Gate_Group_<id>" ()`。
  2. **组级互斥闭合的三态门锁判定（解决 `B-01` 第一部分）**：
     - **单锚树全组免锁特例（`None`，组级充要条件）**：当且仅当整个冲突组 $C$ 同时满足：① 严格单锚树骨架（唯一根 $R$、组内每个实体通过唯一不可变非空单父 FK 链归属 $R$，无双父菱形、无自环、无跨根 `KeyedProjection`/可变指针），且组内全部读写/级联/IVM/`Gate`/谓词读均同锚闭合；② 组内 **0 个 `GroupExclusive` 交互**；③ 组内 **0 个锚实体出生交互（无 `MatchBorn`/`MatchKeyOrBorn` 写 $R$）且 0 个子行反查父锚交互**。只有同时满足 ①②③，整组 $C$ 才免建组锁表、组内全部交互取 `None`（绝不允许同组内混用 `None` 与 `Exclusive`！）。
     - **两级零列门锁表模式（`Shared` vs `Exclusive`，只要组内不满足上述 ①②③ 任一项则整组配表 `"_Gate_Group_<id>" ()`）**：
       - 组内所有入参可静态确定全部锚行集合 $A(I)$ 的交互（以及无未覆盖谓词读的纯根出生 `MatchBorn(R)` 交互）取 **`Shared`**（快照前执行 `LOCK TABLE "_Gate_Group_<id>" IN SHARE MODE`），不同锚行 100% 并行无互斥；
       - 组内无法静态确定全部锚行的交互（如整组级联取消 `close_demand`/`freeze_wallet`、动态 `EntityCol`、跨根扫表）取 **`Exclusive`**（快照前执行 `LOCK TABLE "_Gate_Group_<id>" IN EXCLUSIVE MODE`），与同组全部 `Shared` 和 `Exclusive` 严格互斥。
  3. **`ReadCommitted` 下 0 行预锁 / 子行反查零命中的确定性回滚升级 `EXCLUSIVE`（解决 `B-01` 第二部分）**：
     - 当 `Shared` 交互执行「不可变子行反查父锚 ID（仅限反查单条不可变非空 FK）」返回 **0 行**，或执行统一预锁阶段 `OrderedLateralLock` 发现任一入参预期必存锚行**未命中（`locked_count < expected_count`）** 时，引擎**严禁**带着空锁或残缺锚集进入 Step 1c / Layer 0 新快照！
     - 引擎立即 `ROLLBACK` 释放已持有的 `SHARE` 表锁与任何行锁，置 `escalate_to_exclusive_gate = true`（不计入普通冲突重试配额、最多触发 1 次），在新事务开头直接获取 **`LOCK TABLE "_Gate_Group_<id>" IN EXCLUSIVE MODE`** 重跑本次请求：在独占组锁下同组零并发写入（无并发 `MatchBorn`、无 `子行 -> 锚行` 逆序死锁、无 EPQ 超卖），并精确产出与单线程参考语义 100% 一致的错误/拒绝/结果！
     - 静态检查器强制保证：凡组内允许子行反查或存在同组锚实体出生交互的 `ReadCommitted` 组，必分配 `"_Gate_Group_<id>" ()`（不走 `None`），确保升级路径恒有表锁可用。
  4. **统一 `G_tbl` 有序先行预锁阶段（合并 Step 1c 与锚预锁，解决 `B-02`）**：
     - 彻底废弃把 `AnchorPrelocks` 与 Step 1c 拆成两段先后加锁的做法。编译器将每个交互的完整预锁目标合并为单一集合：`PreLockSet(I) = AnchorEntities(I) ∪ CallerStaticEntityColTargets(I) ∪ DeletableFkParents(I)`，严格按 **`G_tbl.entity_lock_order` 升序**排序（与现行 `analysis.mbt:638-645` 的 `caller_locked_ents -> full_fp` 拓扑序 100% 一致，例如 `booking` 中恒为 `bk_member -> bk_slot -> bk_booking`）。
     - 锁强度规则：在 `ReadCommitted` 冲突组内，`PreLockSet(I)` 中所有实体统一使用 **`FOR NO KEY UPDATE`**（若目标实体可物理删除或本交互删该行则 **`FOR UPDATE`**），**严禁使用 `FOR SHARE`**（消除 `FOR SHARE` 锁升级死锁及 `Has` 谓词漏锁）；仅在 `Serializable` 组内对纯只读 Step 1c 实体维持既有 `FOR SHARE` 兼容。
     - 单行零额外锁保护：对退化为单行单表无跨行读/无级联/无 IVM/无外键删父预锁/无调用者表预锁的常规交互，跳过冗余 `OrderedLateralLock`（维持 `phase3_r2_b03_b04_deadlock_test.mbt:641-652` 的 0 条 `OrderedLateralLockTag` 约束）。
     - 事务内全局唯一严格锁序：
       1. `ErasureGates`（`TableGateLock`, `1..9999` ASC，快照前）；
       2. `ConflictGroup / SCC Gates`（`TableGateLock`, `10001+` ASC，快照前）；
       3. **统一先行预锁阶段（Unified Ordered Pre-Lock Phase）**：按 `(G_tbl.entity_lock_order ASC, id COLLATE "C" ASC)` 对 `PreLockSet(I)` 逐表发出独立先行 `OrderedLateralLock` 语句（每表最多 1 条去重升序锁，遇缺失预期锚行即按第 3 条回滚升级 `EXCLUSIVE`）；
       4. **Step 1c 策略求值（纯校验，跳过已预锁实体的重复加锁）** → **Layer 0..K 业务执行（Mode B/C/D、IVM、Gate）**。
- **理由**：实测 E5 证实零列门锁表两级锁使双父菱形并发 1→16 吞吐提升 4.07x 且 0 死锁；实测 E7 证实 0 行锚预锁回滚升级 `EXCLUSIVE` 在 20 轮并发 `MatchBorn` + 8 并发抢单中触发 153 次升级、0 死锁 0 超卖；实测 E8 证实统一 `G_tbl` 全序 `member -> slot` 合并 Step 1c 与锚预锁在 16 并发 320 次混合执行下 0 死锁 0 计数器偏差。
- **证据位置**：Issue `#78` 共识 D.1–D.3 & D.6、`evidence/d0/pg_experiments.txt`（E4、E5）、`evidence/d1/pg_d1_experiments.txt`（E7、E8）、Step-2 调研报告第 2.1 & 2.3 节。
- **被否替代方案**：在单锚树同组内混用 `None` 与 `Exclusive`（互斥失效）；0 行锚预锁直接放行进 Layer 0（触发逆序死锁与 EPQ 超卖）；把 `AnchorPrelocks` 排在 Step 1c 之前（与 `G_tbl` 拓扑序倒置触发确定性 `40P01` 死锁）。
- **若错了的返工后果**：任何锁序违规或 0 行预锁竞态会在双连接死锁测试（`phase3_r2_b01..b04` 与新增 E7/E8 同类并发测试）中确定性触发 `40P01` 或超卖，局限于 `M-03` 内即时定位。

### D-08：两层无矛盾 Fail-Closed `ReadCommitted` 静态白名单（D.1–D.7）与残留组件 SDG 危险环收紧
- **结论**：在 `src/plan/analysis.mbt` 重构 `derive_isolation_levels`，按严格两层无矛盾顺序决策（彻底消除 `B-03` 逻辑冲突）：
  - **第一层：完整冲突组整体切换 `ReadCommitted`（Issue `#78` 共识 D.1–D.7 主通道）**
    对 `D-06` 划分的每个无向连通冲突组 $C_k$（`erase_subject` 已按 `D-06.2` 经 `_Gate_Erasure_` 表锁验证隔离），整组切换为 `ReadCommitted` 当且仅当同时证明以下 6 条静态条件（缺任一条即进入第二层，绝不静默放行）：
    1. **无非表锁隔离的 `Serializable` 系统入口**：$C_k$ 内不含合成 `TimerDecl`、绑定 `ExternalProcess` 结算或 `ExternalReceipt` 仲裁（且若触碰 `SubjectErasurePlan` 覆盖实体，所有涉及交互均已受 `_Gate_Erasure_` 覆盖）；
    2. **D.1–D.2 组锁闭环与排他预锁**：$C_k$ 满足 `D-07` 组级互斥闭合条件（要么全组满足单锚树三条件取 `None`，要么整组配备 `"_Gate_Group_<id>"` 并按交互分配 `Shared` / `Exclusive`），全部 `Shared` 交互的 `PreLockSet(I)` 均可静态解析且统一按 `G_tbl` 全序加排他锁（`FOR NO KEY UPDATE`/`FOR UPDATE`，严禁 `FOR SHARE`）；
    3. **D.3 后继锁同锚归属**：交互在统一预锁阶段之后加锁/写入的每一行均静态归属于某已持有排他锚行（或受 `GroupExclusive` 覆盖），且组内其他会锁该行的交互亦先持有同一排他锚行（或 `GroupExclusive`）；
    4. **D.4 外键与可物理删除父表闭环（放宽旧条件 3）**：定义 `entity_is_deletable(ent)` = 存在可达 `TransitionStmt::Delete` **或** `ent` 为 `KeyedProjection` host（隐式 `IvmKeyedProjectionDeleteZero`）；对指向**不可删除父表**的外键（引用键已由 `compile.mbt:2683-2707` 保证不可变），彻底放宽旧条件 3；若存在指向可删除父表的外键，子表写交互必须将该父行纳入 `PreLockSet(I)` 全序预锁，确定不了则取 `GroupExclusive`（或判组不可整切进入第二层）；
    5. **D.5 谓词读与可能未命中主键点查的排他锚覆盖**：组内一切谓词读（`PolicyExpr::Has`、非唯一列 `MatchByColEq`、`extra_filter`、`GateDecl` 跨行读、`GroupAggregate`/`Extremum` 子表扫描）以及可能未命中的主键点查（带 `on_zero_match_refuse` 的点查、`MatchKeyOrBorn`、可返回 `NULL` 的 `EntityCol`、`IsLive*`）必须全部等值收窄在当前交互已持有的排他锚行 $a \in \text{PreLockSet}(I)$ 之下（且配合 `D-07.3` 缺失锚回滚升级 `EXCLUSIVE`），同时组内所有能影响其结果的写入/出生/删除交互均先持同一排他锚行 $a$（或 `GroupExclusive`）；无法静态证明锚覆盖的交互取 `GroupExclusive`（若整组因此退化为全 `Exclusive` 仍安全但无并发收益，也可 Fail-Closed 进入第二层）；
    6. **D.6 独立先行行锁消除单语句 EPQ & 禁用 Mode A**：组内涉及 `IvmExtremumRefresh`、`IvmLookupRefresh`/`ReverseRefresh`、`IvmKeyedProjectionMerge` 或跨表 `EntityCol` 的写交互，必须确保所有可能等待的行锁已在独立先行 `Unified Ordered Pre-Lock Phase` 或 `GroupExclusive` 中拿完；且 `Engine` 在 `IsolationLevel::ReadCommitted` 事务中**强制跳过 Mode A（`CrossTableWarSiblingCte`）**，自动落入 Mode C/D。
  - **第二层：未整组通过的冲突组 $C_k$ 内部——按 $G_{\text{SDG}}(C_k)$ 危险环收紧条件 4（精确解救无环单实体原子写交互，解决 `B-03`）**
    对未通过第一层整组切换的冲突组 $C_k$，设组内必须留在 `Serializable` 的初始核心集为 $S_k$（包含所有硬编码 `Serializable` 系统入口、所有未通过单实体原子写条件的交互、以及所有存在跨表 IVM / 多行谓词读 / 可删除父表外键未闭合的交互）：
    - 组内其余候选交互 $t \in C_k \setminus S_k$（必须自身满足单实体/单行无跨行读的原子写条件——即旧条件 1 + 放宽后的无删父外键条件 3 + 无跨表 IVM 耦合——且与 $S_k$ 无 `WW` 写写冲突 $W(t) \cap W(S_k) = \emptyset$）：
    - 在列级有向依赖图 $G_{\text{SDG}}(C_k)$（边集含 `ww`、`wr`、`rw`，且 `GateDecl` 读列已精确归属激活交互）上执行不动点迭代：若 $t$ 位于任何**同时经过 $t$ 与当前 $S_k$ 且包含至少 2 条 `rw` 边（Cahill/Fekete 危险结构，既覆盖 2-事务 Write Skew $t \xrightarrow{rw} s \xrightarrow{rw} t$ 也覆盖 3-事务 `G-SIb` $s_1 \xrightarrow{rw} t \xrightarrow{wr} s_2 \xrightarrow{rw} s_1$）的有向环**上，或与当前 $S_k$ 产生 `WW` 冲突，则将 $t$ 升格并入 $S_k$，重复直至 $S_k$ 不再增长；
    - 不动点收敛后，仍留在 $C_k \setminus S_k$ 中的单向无危险环交互（例如仅单向更新 `member.state`、不读任何其他被写列且不被两跳 `rw` 环闭合的独立状态更新）可安全降级为 `ReadCommitted`，彻底消除现行条件 4 单跳全局 `ser_reads` 误杀，而所有参与危险环（含 2-环与 3-环混合 `Ser + RC` 异常）的交互均 100% 留在 `Serializable`！
- **理由**：两层分工彻底消灭自相矛盾（第一层整组切完整可证业务域，第二层只在未整组通过的组内对单向无危险环孤立写者做 SDG 危险环条件 4 收紧）；同时既保护 2-事务 Write Skew 也保护 3-事务 `s1 --rw--> t(RC) --wr--> s2 --rw--> s1` 混合隔离级异常，100% 符合 Fekete/Cahill 理论与 Issue `#78` 共识 B & D.7。
- **证据位置**：Issue `#78` 评论 `#8210690443` 共识 D、`evidence/d0/pg_experiments.txt`（E4、E5）、`evidence/d1/pg_d1_experiments.txt`（E6、E7、E8）、Fekete et al. TODS 2005。
- **被否替代方案**：无向连通分量整组留 `Serializable` 与 SDG 有向环收紧并列（导致后者恒为死代码，即 `B-03`）；仅检查 2-事务 `rw-rw` 环而漏检 3-事务 `s1 --rw--> t --wr--> s2 --rw--> s1`（混合 `Ser+RC` 下会被 PG `predicate.c` 漏检）。
- **若错了的返工后果**：任何白名单或 SDG 环判断漏洞会被 `M-03-S2` 的对抗性测试（含 2-环与 3-环混合 `Ser+RC` 测试）与 `M-03-S3` 随机并发线性化测试检出，可直接收紧判定函数回到 Fail-Closed。

### D-09：随机并发线性化测试与热点/扩展验收协议
- **结论**：在 `src/engine/` 建设步骤 2 并发验收套件（隔离 PG 18，`native` + `js`）：
  1. **6 类对抗性正确性回归**（负向对照 + 引擎正向验证）：双父菱形并发（0 `40P01`）、隐式 FK 删父并发（0 `40P01`）、谓词读 `Has` + 可能未命中主键点查并发（0 超卖/0 写偏斜）、`Extremum` + `Lookup` 在 `ReadCommitted` 下并发刷新（0 EPQ 旧值覆写）、混合 `Serializable + ReadCommitted` 冲突组保护（0 Write Skew）、单行常规路径保持 0 额外 `OrderedLateralLockTag`；
  2. **热点竞争与吞吐扩展实测**：① 16 并发 × 600 次、默认 `max_retries=8`：单锚树预约同槽、双父菱形同键、托管账户同键均断言 **0 `RetryExhausted`、0 死锁、0 数据不一致**；② 互不相干键并发 1 vs 并发 16（互异 `slot` 预约、双父菱形互异 `demand/wallet` 报名+混合取消、互异账户记账）断言并发 16 吞吐显著大于并发 1（例如 `tps_16 > tps_1 * 1.5`，同时记录绝对 TPS 与放大倍数）；
  3. **随机并发线性化裁判**：直接复用 `M-02` 的独立内存参考求值器，随机生成覆盖单锚树、双父菱形、多分支/级联/Gate/Extremum/GroupAgg 及 Fail-Closed 复杂拓扑的并发批次（每批 `k = 4..6` 个并发连接派发 × 多轮确定性种子），并发执行后收集每笔调用的 `(ok/refused, DispatchOutcome)` 与最终数据库全表状态，用确定性排列回溯搜索验证**必然存在至少一个合法串行执行顺序**使参考求值器产出完全相同的返回值与终态。
- **理由**：实测覆盖并发安全性（线性化 + 零死锁）与可用性/性能（热点零失败 + 异键扩展），彻底避免“只改隔离级但没证可串行化”的假通过。
- **证据位置**：Issue `#78` 共识 B 步骤 2 完成标准、Task 核心目标 3 与 `REQ-09`。
- **被否替代方案**：仅测单业务手工并发用例而不做随机并发线性化搜索（无法覆盖多交互组合交错下白名单潜在边界）。
- **若错了的返工后果**：随机线性化测试一旦发现任意种子无合法串行序，直接给出精确种子与交错序列，按 escaped-defect 定位收紧 `src/plan` 白名单或 `src/engine` 预锁顺序。

### D-10：独立参考裁判的 `_version` 与 `OutcomeSpec::UpdatedVersion` 分层核验口径（`M-02-S2` 局部决定）
- **结论**：不修改既有引擎经由 `m02_s21` 契约测试与 `IvmLookupTargetAnchor` SSI 锁锚确立的物理 `_version` 递增机制（`Extremum` 非破纪录写入递增宿主 `_version`、`IvmLookupTargetAnchor` 递增目标行 `_version`、Mode C 合并多 `GroupAggregate` 列 `+1` vs Mode D 逐列 `+K`）；独立参考裁判对 `_version` 与 `OutcomeSpec::UpdatedVersion` 执行严格分层核验：
  1. **未触碰行**（参考求值器判定既非直写目标、也非本事务任何 IVM/Lookup/KP 宿主或锁锚目标的行）：严格断言 `actual._version == prev._version`；
  2. **纯非 IVM 直写行**（仅经 Mode A/B/C/D 出生或修改、未受同事务 IVM/Lookup 刷新触碰）：严格断言精确相等 `actual._version == expected._version`（出生 `1L`、每改动层 `+1L`）；
  3. **受 IVM / `LookupTargetAnchor` 触碰的宿主或目标行**：出生断言 `actual._version >= 1L`；值变更（含派生列改变）、直写或触发 `Extremum` 刷新时严格单调递增 `actual._version > prev._version` 且不超过该行本事务直写层数 + 宿主派生刷新次数 + 锁锚命中次数的物理上界；仅锁锚或无值变化刷新断言 `actual._version >= prev._version`；核验通过后同步该行真实 `_version` 作为下一步差分基线；
  4. **`OutcomeSpec::UpdatedVersion(entity)` 独立集合精确核对**：由独立参考求值器自行推导出本事务存活受触碰行集合 `touched_live_ids(entity)`——为空时严格断言 `version == 0L`（锁死 `#70` 鬼版本回归），非空时严格断言 `version == max(db[id]._version for id in touched_live_ids)`（绝不以 DB 反推集合），且纳入四项全等故障注入正反资格化检验。
- **理由**：既有引擎中 `m02_s21_ivm_scalar_extremum_test.mbt:2489-2514` 与 `src/sql_compiler/ivm_sql.mbt:1494` 显式依赖 `Extremum` / `LookupTargetAnchor` 的 `_version` 递增作为并发锁锚与契约行为，强行压平为每层 `+1` 会破坏既有契约测试与 SSI 锁锚安全性；上述分层口径既对纯直写与未触碰行做到 100% 精确比对，又通过独立 `touched_live_ids` 集合与上下界检验防止漏递增、鬼版本与越界递增。
- **证据位置**：`src/engine/m02_s21_ivm_scalar_extremum_test.mbt:2489-2514`、`src/sql_compiler/ivm_sql.mbt:1331,1494`、`src/engine/dispatch.mbt:1959`。
- **被否替代方案**：修改引擎抹平 `Extremum`/`LookupTargetAnchor`/Mode C vs D 的 `_version` 递增（破坏既有契约与 SSI 锁锚）；或对所有行一律放弃 `_version` 精确比对（会漏检纯直写行与未触碰行版本异常及 `#70` 鬼版本）。
- **若错了的返工后果**：仅涉及测试裁判侧 `_version` 断言函数，零跨里程碑返工。

### D-11：`M-03-S1` 与 `M-03-S2` 跨步防裸奔过渡护栏（`M-03-S1` 局部决定）
- **结论**：`M-03-S1` 在 `src/plan` 完整产出并暴露新并发计划（`CompiledInteractionPlan` 的真实 `isolation`、`conflict_group_id`、`group_gate_mode`、`unified_prelocks` 与标记是否依赖步骤 2 运行期两级锁/统一预锁/禁 Mode A 协议的布尔字段）。由于 `src/sql_compiler` 与 `src/engine` 对两级零列门锁表、统一 `G_tbl` 排他预锁、缺失锚升级 `EXCLUSIVE` 与 `ReadCommitted` 禁 Mode A 的运行期执行在紧随其后的 `M-03-S2` 落地，为防止 `M-03-S1` 步级验收跑 `src/engine` 并发测试（如 `m01_s2_02` 16 并发 `post_ledger_entry` 与 `booking_s14_07`）时已放宽为 `ReadCommitted` 的交互在尚未接通先行预锁的情况下裸奔，允许在 `M-03-S1` 于 `src/engine/dispatch.mbt` 保留 3 行临时过渡护栏（当交互依赖步骤 2 运行期协议时运行期暂按 `Serializable` 开启事务）；该过渡护栏必须在 `M-03-S2` 完整接通运行期协议后彻底删除，并由 `M-03-S2` 验收实证这些交互真实以 `BEGIN ISOLATION LEVEL READ COMMITTED` 执行。同时，受 `plan.interactions()` 静态输出变更影响的既有静态断言（含 `src/plan/*test.mbt` 与 `src/engine/booking_vertical_slice_test.mbt:1798-1806` 等）均在 `M-03-S1` 纳入 C 类全查逐条裁定表同步更新。
- **理由**：避免规划步（`M-03-S1`）与执行步（`M-03-S2`）拆步期间并发测试裸奔引发虚假并发故障，同时保持 `CompiledPlan` 公开规划输出在 `M-03-S1` 即可完整独立验收。
- **证据位置**：`src/engine/dispatch.mbt:4082`、`src/engine/booking_vertical_slice_test.mbt:1798-1806`、`src/engine/m01_s2_step0_concurrency_bleeding_test.mbt`。
- **被否替代方案**：不加过渡护栏直接让未接预锁的 `post_ledger_entry` 在 `M-03-S1` 裸奔 `ReadCommitted`（必然在 `m01_s2_02` 触发 `balance_after` 并发读旧值错算）；或将 `M-03-S1` 与 `M-03-S2` 硬合并成一个超大步（违反「步的大小」并增大返工风险）。
- **若错了的返工后果**：仅 3 行过渡代码，在 `M-03-S2` 移除并由 `M-03-S2` 实测 `READ COMMITTED` 覆盖，零跨里程碑返工。

### D-12：跨表 WAR 环（`has_cross_table_war_cycle`）在规划层 Fail-Closed 留 `Serializable` + 执行层 `ReadCommitted` 纵深禁 Mode A（`M-03-S2` 局部决定）
- **结论**：采取双层纵深防线落实 `D-08.6` 与 Task 降级分支（“`ReadCommitted` 禁 Mode A，`Serializable` 下保持 Mode A 正常工作并纳入步骤 1 差分裁判”）：
  1. **规划层 Fail-Closed 收口（`src/plan/concurrency_plan.mbt`）**：凡冲突组内存在任一交互的层满足 `lp.has_cross_table_war_cycle == true`（其对应跨表互读互写单语句 Mode A CTE，依赖单事务级快照且在三条业务竖切与双父菱形中零出现），将该冲突组 Fail-Closed 留在 `Serializable`（不通过 Layer-1 `ReadCommitted` 整组白名单）；
  2. **执行层纵深防御（`src/engine/dispatch.mbt`）**：同时在 `Engine::dispatch` 中保留硬防线——当运行期事务隔离级为 `IsolationLevel::ReadCommitted` 时强制跳过 Mode A（`CrossTableWarSiblingCte`），自动回退 Mode C/D，并在 `M-03-S2` 补充专项白盒/单元测试直接验证该运行期防线生效。
- **理由**：比放宽白名单更严格（纯收紧 Fail-Closed，零放宽安全性）；同时保证 `#73` 回归（`issue_73_mode_a_branch_state_pg_test.mbt`）、步骤 1 100/500 种子差分裁判（`m02_s2`/`m02_s3` `modeA > 0`）与 `m05_s51` 56/56 `PlanOpTag` 全覆盖零改动、零退化，且对三条业务竖切 30 个交互的 `ReadCommitted` 归类零影响。
- **证据位置**：`src/plan/collisions.mbt:289,674`、`src/engine/dispatch.mbt:4427`、`src/engine/issue_73_mode_a_branch_state_pg_test.mbt`、`src/engine/m02_s3_random_diff_oracle_test.mbt`、`src/engine/m05_s51_sql_plan_op_o1_explain_test.mbt`。
- **被否替代方案**：修改 7 个既有测试与步骤 1 差分裁判强塞虚假 `TimerDecl` 绕过 `ReadCommitted`（污染既有回归与随机差分模型）。
- **若错了的返工后果**：仅涉及 `concurrency_plan.mbt` 一条白名单判定条件，零跨里程碑返工。

## 4. 风险清单

| 编号 | 不确定的量 | 依赖它的决定 | 消除方式与预设分支 | 状态 |
|---|---|---|---|---|
| `R-01` | PG 18.7 下零列零行门锁表 + `LOCK TABLE` 是否不冻结 `SERIALIZABLE` 快照、对 canary 0 列无干扰、且可由 `pg_locks` 观测？ | `D-01` | 立项期 PG 18 最小实验 E1 已实测：0 列、16 并发 0 冲突 vs 旧锁 147 冲突、`pg_locks` 观测 `ShareLock`、`EXPLAIN` 报 `42601`（`evidence/d0/pg_experiments.txt`）。 | **已退休** |
| `R-02` | 合并 `dispatch.mbt:5890` 与 `query_sql.mbt:1987` 策略编译是否存在隐蔽 3VL 安全回退？ | `D-04` | 立项期 PG 18 最小实验 E3 已实测证实 `query_sql.mbt:2008` `OnlyBy` 在 `NOT(OnlyBy)` + `NULL` 下返回 `true`（fail-open），据此在 `D-04` 明确 Kleene 3VL fail-closed 修正。 | **已退休** |
| `R-03` | `ReadCommitted` 下除 `Extremum` / Mode A 外，`IvmLookupRefresh` 单语句 CTE 是否也触发 `EvalPlanQual` 旧快照覆写？ | `D-08` | 立项期 PG 18 最小实验 E4 已实测证实无独立先行锁时覆写为 `v1`，独立先行 `FOR NO KEY UPDATE` 后准确得 `v2`，已写入 `D-08` D.6 白名单。 | **已退休** |
| `R-04` | 默认退避参数（`5ms/100ms`）在无表组锁热点与小表 `SIREAD` 伪冲突（`post_ledger_entry` 16 并发 × 600 次，`max_retries=8`）下能否稳定使失败率 < 2% 且不明显拖慢常规测试？ | `D-03` | `M-01-S2` 实测确认 `5ms/100ms` 失败率 6.7–7.0%，按预设分支调优默认退避为 `120ms/4000ms`（保持 `max_retries=8` 不变）；干净克隆独立复验（`e4e1d581`）下独立运行双目标 `0/600`（`0.00%`），完整 18 核并行 `bash scripts/ci.sh` 负载下双目标同账户 `3/600`（`0.50% < 2%`）、异账户 `0/600`，`ci.sh` 总耗时 `25m03s`（基线 `24m28s`），0 死锁（`evidence/cycle-2/verifier_clean_clone.txt`）。 | **已退休** |
| `R-05` | 独立参考求值器跑 100/500 种子时，是否暴露既有引擎（Mode A/B/C/D 或读查询）未发现的深水 `#63` 语义缺陷导致返工超估？ | `D-04`, `D-05` | `M-02-S3` 在 100/500 种子随机差分中捕获并按 `#63`/PG 18 根因修复 3 项被测引擎缺陷（`CountOnly` 行策略绕过/`08P01`、`expr_safe_for_set_ivm` 漏递归 `SameRowScalar` 报 `42703`、`compute_fold_entity_scopes` 漏 `deletes_row` 删除增量错算）与 3 项参考求值器对齐；干净克隆独立复验（`3a6925ff`）确认 3 项引擎修复变异全击杀、500 种子双目标 `13328` 步全路径一致零失败、完整 `bash scripts/ci.sh` 全绿（`evidence/cycle-5/verifier_clean_clone.txt`、`r05_adjudication.md`）。 | **已退休** |
| `R-06` | 三条既有竖切（预约、付款、注销）在完整 D.1–D.7 白名单下的实际归类（如预约 `bk_booking` 双 FK 归入两级共享组锁 + 双锚预锁；付款含 `Timer`/`EP` 冲突组归类）及受影响既有隔离级断言数？ | `D-06`, `D-07`, `D-08` | `M-03-S1` 完成三条竖切 `listing()` 归类（`17/30 ReadCommitted`、`13/30 Serializable`，`evidence/cycle-6/vertical_slices_listing.txt`）并对 32+3 处受影响 C 类断言逐条书面裁定（`evidence/cycle-6/c_class_assertion_adjudication.md`、`evidence/cycle-8/c_class_engine_adjudication.md`）；`M-03-S3`/`M-03-S4` 在干净克隆（`340202c5`）实测预约、双父菱形（纯与混合 5% `Exclusive`）、托管账户 `conc=1 -> conc=16` 双目标稳定正向扩展（`native 2.51x–3.07x`、`js 3.82x–4.69x`，0 死锁 0 失败，`evidence/cycle-11/verifier_standalone.log`）。 | **已退休** |
| `R-07` | `TableGateLock` 与独立先行排他锚预锁是否与既有 `O(1)` SQL 模板断言（`booking_s14_05` 等）或单行 0 额外锁断言（`phase3_r2_b03_b04_deadlock_test:641-652`）冲突？ | `D-01`, `D-07` | 干净克隆（`340202c5`）独立与全量 `bash scripts/ci.sh` 双目标验证通过：`booking_s14_05`（`M in {1,20,1000}` 恒定 $O(1)$ SQL/参数/模板）、`phase3_r2_b03_b04_deadlock_test:641-652`（单行单表常规路径 0 条额外 `OrderedLateralLockTag`）与 `m05_s51_sql_plan_op_o1_explain_test`（56/56 `PlanOpTag` 实测覆盖与 $O(1)$ SQL）全部零退化通过（`evidence/cycle-11/verifier_standalone.log`、`verifier_ci_full.log`）。 | **已退休** |

## 5. 验收契约

### 契约 1：核心目标 1（步骤 0 并发止血）
- **人口的权威来源**：
  - B 类人口：`src/engine/*.mbt`（非测试文件）中全部 `begin_transaction(` 与 `max_retries` 重试循环（基线普查 8 处重试循环，见 `evidence/d0/step0_population.txt`）、全部擦除/SCC 门锁调用点、以及 `src/sql_compiler/pkg.generated.mbti` 中 `SqlPlanOp` 与 `PlanOpTag` 全部变体（56 项）。
  - A 类场景：隔离 PG 18（`127.0.0.1:55439`）默认 `max_retries=8`、16 并发 × 600 次的 `book_one`（同热点名额，有表组锁）与 `post_ledger_entry`（同托管账户及互异账户，无表组锁）；既有 9 个 `EXPLAIN` 测试、`m02_s22` 等 `pg_locks` 测试、以及定时器/回执死锁回归测试。
- **信任基**：PostgreSQL 18.7 MVCC/SSI 与 `LOCK TABLE` 锁语义、`moon` 工具链、`scripts/every-bound-is-needed.py`、`scripts/must-not-compile.sh`。
- **未知即失败**：`src/engine/` 中存在未接入统一退避的 `40001/40P01/55P03` 重试循环、任何门锁在 `dispatch`/`erase_subject` 首条查询之后获取、任何定时器/回执路径出现锁序倒置、或 `SqlPlanOp`/`PlanOpTag` 双射失败，一律判失败。
- **残余容忍**（抄录自 Task 价值判断）：有表组锁普通派发热点 16 并发 × 600 次失败数为 **0**；无表组锁普通派发同账户与异账户 16 并发 × 600 次失败率均 **< 2%**；0 死锁、0 数据不一致；定时器/回执路径保原序靠退避缓解、不承诺 0 失败。
- **资格化方式**：正反对照——基线 `8940475b` 上旧咨询锁在 E1.2 16 并发零重试下失败 147/160（Issue `#78` 实测 `book_one` 失败 390/600、`post_ledger_entry` 失败 390/600 与 111/600），修复后同一负载达标（`book_one` 0/600、`post_ledger_entry` < 12/600）；且 `scripts/every-bound-is-needed.py --self-test` 及 `m02_s22` `pg_locks` 屏障正反可区分。
- **立项真实切片运行**（`evidence/d0/pg_experiments.txt` & `evidence/d0/baseline_and_slices.txt`）：
  - 静态人口核查：8/8 重试循环已定位、56/56 `SqlPlanOp` 双射通过、0 未知；
  - PG 18 真实切片运行：E1.2 对照 `adv` 失败 147/160 vs `tbl` 通过 160/160（0 失败，0 未知）；既有并发与锁切片 5 样本（`phase3_r2_b01_b02` 753ms、`phase3_r2_b03_b04` 582ms、`m02_s22` 34262ms、`m05_s51_op_explain` 3323ms、`booking_vertical_slice` 11930ms）全部通过（22/22 tests passed, 0 failed, 0 unknown）；
  - 实际处理成员数：5 个测试文件（22 tests）+ 160 并发事务探针；**中位单位成本：`3.32s / 测试文件`**（7 样本全集中位数同样为 `3.32s`）。
- **A 类门禁命令与预期**：
  - `moon test --target native ./src/ontology ./src/plan ./src/sql_compiler ./src/engine` → exit 0, 0 failed；
  - `NODE_PATH="$PWD/node_modules" moon test --target js ./src/ontology ./src/plan ./src/sql_compiler ./src/engine` → exit 0, 0 failed；
  - 新增步骤 0 压测测试断言 `same_slot_failed == 0`、`hot_account_failed < 12`、`distinct_account_failed < 12`、全部计数器与不变量精确一致；
  - `M-01` `待审` 时追加 `moon check --deny-warn --target wasm-gc`（纯包）、`bash scripts/must-not-compile.sh`、`python3 scripts/every-bound-is-needed.py` 与完整 `bash scripts/ci.sh` → exit 0。

### 契约 2：核心目标 2（步骤 1 唯一参考语义与全路径随机差分裁判）
- **人口的权威来源**：
  - B 类语法与路径人口：`src/ontology/pkg.generated.mbti` 枚举全集（`TransitionStmt` 6、`DerivedDef` 5、`AggOp` 6、`ExtremumKind` 2、`ProjectionReducer` 2、`MatchSpec` 6、`PolicyExpr` 11、`OutcomeSpec` 4、`QueryAggOp` 6）与 `src/engine/` 全部活跃写执行路径（Mode A/B/C/D/混合分段）及读查询路径（`evidence/d0/step1_step2_population.txt`）。
  - C 类裁定人口：差分裁判在 100/500 种子执行中发现的全部「独立参考求值器 vs 被测路径」分歧条目（全查，不抽样）。
- **信任基**：GitHub Issue `#63` 定稿八条形式语义、PostgreSQL 18.7 关系与 Kleene 3VL 规范、以及代码完全独立于 `src/sql_compiler`/`src/engine/{eval,fold,set_pushdown,query}` 的参考求值器。
- **未知即失败**：参考求值器遇到未实现的语法变体或未知策略/查询节点立即显式报错失败（禁止静默跳过）；任何目标写路径或读查询在种子池中命中计数 == 0 即判定覆盖失败；四项核对（拒绝码、`DispatchOutcome`、业务行/`_version`/`_Change_`、随机读查询）任一项存在差异即失败。
- **残余容忍**（抄录自 Task 价值判断）：跨路径语义分叉容忍 = **0**；常驻 CI 固定 **100 个种子**全绿，里程碑验收 **500 个种子**全绿（`native` + `js`）；所有 `#63` 分歧 100% 裁定清零。
- **资格化方式**：正反对照——对独立参考求值器与四项全等断言做定向故障注入验证（如故意扰动某拒绝码、`DispatchOutcome`、`_version`/`_Change_`、或读查询 3VL 一处返回值，确认裁判准确拒收并打印 `seed` 与步骤编号，还原后通过）；用 `#69`–`#74` 与 E3 `Not(OnlyBy)` 3VL 用例做历史缺陷回归验证。
- **立项真实切片运行**（`evidence/d0/baseline_and_slices.txt` & `evidence/d0/pg_experiments.txt`）：
  - 既有差分测试切片 `src/engine/m02_s23_diff_150_seeds_test.mbt`（150 种子 × 50 步）：1/1 passed（0 failed，0 unknown），总耗时 `18.43s`，**实测单种子单位成本 = `123ms / 种子`**（按此估算 100 种子 CI 约 `12–25s`，500 种子验收约 `60–120s`）；
  - 语法变体全集核对：共 48 个核心语法变体已从 `.mbti` 导出普查（当前 `m02_s23` 覆盖约 22/48，缺 26 个变体及 Mode A/B/D/混合分段与 3.5 项对账，留待 `M-02` 补齐）；
  - E3 `Not(OnlyBy)` 正反对照已实测通过（确认 `query_sql.mbt:2008` 存在 fail-open 陷阱）。
- **A 类门禁命令与预期**：
  - 常驻 CI 100 种子差分测试 + `#69`–`#74` 回归在 `native` 与 `js` 双目标下 exit 0，输出所有写路径与读查询命中计数均 > 0；
  - 500 种子验收测试（`native` + `js`）exit 0，0 差异，所有路径命中计数 > 0；
  - `M-02` `待审` 时跑完整 `bash scripts/ci.sh` → exit 0。
- **C 类裁定口径**：逐例对照 Issue `#63` 定稿八条与 PG 18 规范裁定，记录分歧原因、权威依据与修复提交于 `retro.md` 及对应缺陷卡片，无未解释放行。

### 契约 3：核心目标 3（步骤 2 按交互两级锁与读写冲突组 `ReadCommitted` 并发改造）
- **人口的权威来源**：
  - B 类人口：任意 `CompiledPlan` 中的全部写入口（普通 `InteractionDecl` + 合成 `TimerDecl` + 外部过程/回执/擦除隐式入口）、全部内置行锁 `SqlPlanOp`（`IvmExtremumRefresh`/`IvmLookupRefresh`/`IvmLookupReverseRefresh`/`IvmKeyedProjectionMerge`/`CrossTableWarSiblingCte`/`OrderedLateralLock`/`FoldReadLocked`），以及 `src/plan/` 与 `src/engine/` 中既有 88 处隔离级/SCC 门锁断言（`evidence/d0/step1_step2_population.txt`）。
  - C 类裁定人口：受 D.1–D.7 放宽影响发生断言变更的全部既有隔离级/SCC 门锁测试用例（全查，不抽样）。
- **信任基**：PostgreSQL 18.7 `READ COMMITTED` / `SERIALIZABLE`（SSI `predicate.c`）与 `EvalPlanQual` / `FOR NO KEY UPDATE` / `FOR UPDATE` / `LOCK TABLE` 语义、Fekete et al. TODS 2005 SDG 理论、Issue `#78` 共识 D.1–D.7，以及 `M-02` 建成的独立内存参考求值器。
- **未知即失败**：D.1–D.7 静态判定器采取严格 Fail-Closed——遇到无法静态证明的谓词、动态行 ID、未知外键删除风险、跨根跳转或混入硬编码 `Serializable` 入口，必须整组留在 `Serializable`（禁止默认放行 `ReadCommitted`）；并发测试出现任意 1 次 `40P01` 死锁、热点 1 次 `RetryExhausted`、1 次线性化无解或 1 次不变量偏差即失败。
- **残余容忍**（抄录自 Task 价值判断）：**0 死锁、0 写偏序/幻读/EPQ 不变量违例、0 线性化违例、热点 16 并发 0 自排队失败**；无法通过 D.1–D.7 证明的复杂拓扑允许且要求 Fail-Closed 保留 `Serializable` + 快照前表组锁 + 随机退避。
- **资格化方式**：6 类正反并发对抗验证（`EXP1`–`EXP6` 及立项 `E4`/`E5`：无保护时实测触发 `40P01`/超卖/Write Skew/EPQ 旧值覆写，经引擎 D.1–D.7 静态保护后 0 异常）+ 互异键并发 1 → 16 吞吐实测 + 随机并发线性化搜索（正反验证：故意注入错算/丢更新时线性化搜索必报错失败）。
- **立项真实切片运行**（`evidence/d0/pg_experiments.txt` & `evidence/d0/baseline_and_slices.txt`）：
  - E4（`IvmLookupRefresh` EPQ 切片）：`prelock=false` 失败（`actual=v1 != v2`），`prelock=true` 通过（`actual=v2`）；
  - E5（双父菱形两级零列门锁表切片，320 次事务）：`conc=1` `1208 TPS`（265ms）→ `conc=16` `4923 TPS`（65ms，4.07x 扩展），0 死锁、0 计数错误；
  - 既有竖切与死锁切片 5+ 样本（`booking_vertical_slice` 11.93s、`payment_vertical_slice` 0.95s、`phase3_r2_b01_b02` 0.75s、`phase3_r2_b03_b04` 0.58s、`m02_s22` 34.26s）基线全部通过，**中位单位成本：`3.32s / 测试文件`**（4 包全量增量回归 `71.8s` native / `68.2s` js）。
- **A 类门禁命令与预期**：
  - 6 类并发对抗测试 + 热点 16 并发 × 600 次（0 `RetryExhausted`、0 死锁、0 不一致）+ 互异键（预约、双父菱形、账户记账）并发 1 → 16 显著正向扩展 + 随机并发线性化测试（0 违例）在 `native` 与 `js` 全绿；
  - 步骤 1 的 500 种子差分回归在并发改造后依然全绿；
  - 完整 `bash scripts/ci.sh`（全部 0..6 阶段）exit 0。
- **C 类裁定口径**：对既有 88 处隔离级/SCC 门锁断言中发生变化的每一条，逐条记录在 `retro.md`（写明原断言、变更理由、对应的 D.1–D.7 条款及新增并发验证），严禁未说明理由删除或弱化安全断言。

## 6. 圈计划

### `M-01`：步骤 0 并发止血（竖切片，退休最高可用性风险）— `已完成`（`c=2`）
- **可观察结果**：普通派发与主体擦除在快照前经零列门锁表 `LOCK TABLE` 拿锁；定时器/回执保原序原位替换；全部 8 处重试循环统一全抖动指数退避；隔离 PG 18 16 并发 × 600 次默认 `max_retries=8`：`book_one` 热点 0 失败、`post_ledger_entry` 同账户与异账户失败率 < 2%、不变量 100% 准确；双目标及静态架构门禁全绿。
- **覆盖要求**：核心目标 1、`REQ-01`、`REQ-02`、`REQ-03`、`REQ-10`（部分）。
- **前置里程碑**：无。
- **退休的风险**：`R-04`（`R-01` 已于立项退休）、`R-07`（步骤 0 部分）。
- **进度量**：`step0_remaining_gates_and_loops(down)`（初值 `10`，目标 `0`）。
- **估算圈数及依据**：预计 `2–3` 圈（2 步主实现 + 1 圈退避参数/适配缓冲；基于新内核 4 包增量回归 `~2.3 min` 实测）。
- **量反映不了的完成条件**：`m03_s32` 与 `def_c37` 定时器/回执并发无死锁；`scan_canary_across_public_schema` 对零列门锁表零副作用；`every-bound-is-needed.py` 56/56 双射通过且 21 个冻结 v2 包零改动。
- **验收命令**：
  - 步级：`moon fmt --check && moon info && moon check --deny-warn --target native && moon check --deny-warn --target js && moon check --deny-warn --target wasm-gc ./src/ontology ./src/plan ./src/sql_compiler && moon test --target wasm-gc ./src/ontology ./src/plan ./src/sql_compiler && bash scripts/must-not-compile.sh && python3 scripts/every-bound-is-needed.py && moon test --target native ./src/ontology ./src/plan ./src/sql_compiler ./src/engine && NODE_PATH="$PWD/node_modules" moon test --target js ./src/ontology ./src/plan ./src/sql_compiler ./src/engine`
  - 里程碑 `待审` 终验：以上全部 + 完整 `bash scripts/ci.sh`。
- **初始步划分**：
  - **`M-01-S1`**：在 `src/sql_compiler` 实现零列门锁表 DDL 与 `SqlPlanOp::TableGateLock`（替换 `AdvisorySccGate`，维护 1-to-1 双射）；在 `src/engine` 切换 `dispatch`/`erase_subject` 为快照前 `LOCK TABLE`、定时器/回执 6 路径原位替换保序、全部 8 处重试循环统一全抖动指数退避（含 `retry_base_delay_ms`/`retry_max_delay_ms` 可选参数）；同步适配 `sql_compiler_test`、`op55`、全部 9 个 `EXPLAIN` 测试及 `m02_s22` `pg_locks` 观测测试，使新内核 4 包双目标 + `wasm-gc` + 静态门禁全绿。
  - **`M-01-S2`**：新增步骤 0 并发止血验收测试（`native` + `js`，默认 `max_retries=8`、16 并发 × 600 次：`book_one` 热点 0 失败、`post_ledger_entry` 同账户与异账户失败率 < 2%、计数器与不变量 100% 准确、canary 零列零干扰、定时器/回执并发锁序无死锁），并在 `M-01` 标 `待审` 时跑完完整 `bash scripts/ci.sh`。

### `M-02`：步骤 1 唯一参考语义与全路径随机差分裁判 — `已完成`（`c=5`）
- **可观察结果**：收口 `dispatch.mbt` 重复策略编译（守住 `Not(OnlyBy)` Kleene 3VL fail-closed）；提供 `Engine::executed_op_tag_counts()`；建成与被测 SQL 编译路径完全隔离的独立内存参考求值器（遵循 `#63` 定稿八条）；随机差分覆盖共识 C 全语法与全写/读路径、四项全等；常驻 CI 100 种子 + 验收 500 种子在 `native` 与 `js` 全绿，所有执行路径计数器 > 0，`#69`–`#74` 回归保护无退化。
- **覆盖要求**：核心目标 2、`REQ-04`、`REQ-05`、`REQ-10`（部分）。
- **前置里程碑**：`M-01`。
- **退休的风险**：`R-05`（`R-02` 已于立项退休）。
- **进度量**：`step1_oracle_and_diff_gaps(down)`（初值 `12`，目标 `0`）。
- **估算圈数及依据**：预计 `3–4` 圈（3 步实现 + 1 圈潜在深水分歧修复缓冲；基于单种子 `123ms` 实测，100 种子约 15–25s、500 种子约 1–2 min）。
- **量反映不了的完成条件**：参考求值器代码 0 引用 `src/sql_compiler` 与被测 `eval.mbt`/`fold.mbt`/`set_pushdown.mbt`/`query.mbt`；故障注入资格化正反对照证明四项全等裁判对错误真拒收；所有 `#63` 分歧 100% 裁定清零。
- **验收命令**：
  - 步级：新内核 4 包 `native` + `js` + `wasm-gc` + 静态门禁（含 100 种子差分测试与路径计数断言）；
  - 里程碑 `待审` 终验：以上全部 + 500 种子双目标差分验收（`native` + `js`）+ 完整 `bash scripts/ci.sh`。
- **初始步划分**：
  - **`M-02-S1`**：在 `src/sql_compiler/query_sql.mbt` 导出 `compile_policy_expr_sql`（修补 `OnlyBy` 在 `Not(...)` 下 Kleene 3VL fail-closed 并加正反测试），删除 `dispatch.mbt:5890-6019` 内联 `compile_policy_sql` 改为复用；在 `Engine` 新增 `executed_op_tag_counts()`（同步 `moon info && moon fmt`），核实 `#69`–`#74` 回归测试全绿。
  - **`M-02-S2`**：实现与被测 SQL 编译/执行代码完全隔离的独立内存参考求值器（完整支持 `#63` 八条、`TransitionStmt` 6 变体、5 类 `DerivedDef`、Kleene 3VL 与 `PolicyExpr`、4 种 `DispatchOutcome`、`_version`/`_Change_` 与 `QuerySpec` 含 `LEFT JOIN` 3VL 与 `PolicySpec`），并完成四项全等断言的故障注入资格化对照，在 10 种子真实切片（命中 Mode A/B/C/D/混合分段与读查询）上端到端跑通对账并修复任何早期分歧。
  - **`M-02-S3`**：构建覆盖共识 C 全语法变体的确定性随机 Schema/规则/操作/读查询生成器与路径命中计数断言；接入常驻 CI 固定 100 种子测试（`native` + `js`）并执行 500 种子双目标验收（`native` + `js`），清零全部 `#63` 分歧，跑完完整 `bash scripts/ci.sh` 后标 `待审`。

### `M-03`：步骤 2 按交互两级锁与读写冲突组 `ReadCommitted` 并发改造 — `已完成`（`c=11`）
- **可观察结果**：`src/plan` 完成完整读写+写写冲突组划分、`Lookup` 边精化、单锚树与按交互两级锁规划、D.1–D.7 全部 7 条 Fail-Closed 白名单及 SDG 环条件 4 / 条件 3 精化；`src/sql_compiler` 与 `src/engine` 落地两级零列门锁表、独立先行排他锚预锁（消除 `Extremum`/`Lookup`/`KeyedProjection` EPQ、`ReadCommitted` 禁 Mode A、单行维持 0 额外 `OrderedLateralLockTag`）；隔离 PG 18 上 6 类对抗用例 0 异常、热点 16 并发 0 `RetryExhausted`/0 死锁/0 不一致、预约/双父菱形/账户记账并发 1→16 显著正向扩展、随机并发线性化 0 违例，且 500 种子回归与完整 `bash scripts/ci.sh` 100% 全绿。
- **覆盖要求**：核心目标 3、`REQ-06`、`REQ-07`、`REQ-08`、`REQ-09`、`REQ-10`。
- **前置里程碑**：`M-02`。
- **退休的风险**：`R-06`、`R-07`（`R-03` 已于立项退休）。
- **进度量**：`step2_concurrency_milestones_remaining(down)`（初值 `10`，目标 `0`）。
- **估算圈数及依据**：预计 `4–5` 圈（4 步实现 + 1 圈并发线性化/断言适配缓冲）。
- **量反映不了的完成条件**：既有 88 处隔离级/SCC 门锁断言中每处变更均有逐条 `#78` D.1–D.7 书面裁定记录；21 个冻结 v2 包零 diff；步骤 1 500 种子差分回归在并发改造后零退化。
- **验收命令**：
  - 步级：受影响包 `native` + `js` + `wasm-gc` + 静态门禁（含 6 类对抗用例、100 种子差分及并发基准/线性化测试）；
  - 里程碑 `待审` 终验：步骤 1 500 种子双目标差分回归 + 步骤 2 热点/吞吐/随机并发线性化双目标测试 + 完整 `bash scripts/ci.sh`。
- **初始步划分**：
  - **`M-03-S1`**：在 `src/plan` 实现完整读写+写写冲突图（按 `D-06` 区分表锁隔离的 `erase_subject` 与隐式 `Serializable` 入口，补齐异步钩子读列与 `GateDecl` 精确归属）、`Lookup` 写图边精化、组级互斥闭合的单锚树与两级锁计划字段及合并 Step 1c 的 `Unified Ordered Pre-Lock Phase` 静态规格、以及 `D-08` 两层无矛盾 D.1–D.7 白名单与第二层 $G_{\text{SDG}}$ 危险环（含 2-环与 3-环 `rw` 边检测）条件 4 收紧；同步 `moon info && moon fmt`，逐条裁定并更新 `src/plan` 既有隔离级/SCC 断言，通过 `wasm-gc` 与 `src/plan` 全量测试。
  - **`M-03-S2`**：在 `src/sql_compiler` 与 `src/engine` 落地冲突组零列门锁表 DDL、按交互 `SHARE`/`EXCLUSIVE` `TableGateLock`、合并 Step 1c 与锚预锁的统一 `G_tbl` 全序排他预锁（含 `D-07.3` 缺失锚/0 行子行反查自动回滚升级 `EXCLUSIVE` 重跑，且保护单行常规路径 0 额外 `OrderedLateralLockTag`）、`ReadCommitted` 下禁用 Mode A 及消除 `Extremum`/`Lookup`/`KeyedProjection` EPQ；完成全部 PG 18 对抗性回归测试（含菱形死锁、隐式 FK 删父死锁、0 行预锁并发 `MatchBorn` 升级、Step 1c+锚统一全序、谓词读/未命中点查、`Extremum`/`Lookup` EPQ、2-环与 3-环混合 `Ser+RC` 写偏序及 `_Gate_Erasure_` 隔离）并逐条裁定适配受影响的引擎隔离级断言（如 `booking_s14_10`），通过新内核 4 包双目标测试与步骤 1 100 种子差分。
  - **`M-03-S3`**：新增步骤 2 并发验收套件（`native` + `js`）：热点 16 并发 × 600 次（预约/双父菱形/账户，0 `RetryExhausted`/0 死锁/0 不一致）、互不相干键并发 1 → 16 吞吐扩展基准（预约/双父菱形混合取消/账户记账）、以及复用独立参考求值器的随机并发线性化测试（0 违例）。
  - **`M-03-S4`**：复跑步骤 1 500 种子双目标差分回归确认并发改造零语义退化，核查工作树与 21 个冻结 v2 包零改动，运行完整 `bash scripts/ci.sh` 全套 0..6 门禁通过后标 `待审`。

## 7. 估算与硬预算

- **预计总圈数 `C = 11`**（`M-01`: 2–3 圈，`M-02`: 3–4 圈，`M-03`: 4–5 圈；含 2 圈跨里程碑缓冲）。
- **估算假设与单位成本实测来源**：
  - 本项目尚未有同架构新内核的前序 `orchestrated-task` 终止总结，故测试耗时取本机实测（`evidence/d0/baseline_and_slices.txt`：新内核 4 包 `native`+`js` 约 `2.3 min`，单切片中位 `3.32s`，差分单种子 `123ms`，完整 `bash scripts/ci.sh` 约 `24.5 min`），工作者编码与验收墙钟按同类复杂 Rust/MoonBit 编译器步经验暂设假设（每步工作者约 `10–20 min`，每圈验收约 `6–15 min`，里程碑终验含完整 `ci.sh` 约 `30 min`）。
  - **下一次估算核对点**：`M-01` 完成时以实测单步工作者墙钟、每圈验收墙钟与返工率复核 `C`。
- **硬预算（独立于估算，不随估算上调）**：
  - 外部付费 API 调用费用上限：**`0`**（来源：Task 价值判断；当前已用量：`0`）。
  - 差分种子预算：常驻 CI 固定 **`100` 种子**，里程碑验收 **`500` 种子**（来源：Task 核心目标 2 与价值判断；当前已用量：`0` 新差分种子）。
  - 圈数与时间：Task 未规定硬性上限。
