# 验收记录：axiom-computations-full（Q-04）

## 未闭合缺陷

当前里程碑 **`M-03`** 无开放缺陷（`0` 张开放缺陷卡片）。

### 前序已完成里程碑 `M-02` 闭合汇总（Cycle 22 干净克隆独立验收 `已完成`，`R-04` `已退休`）
- **`D-C19-01` & `D-C19-02`（`状态模型缺维度 · src/computations`，Cycle 22 `已闭合`）**：按 `design-r1` 修订后的 `D-05` 彻底删除 `src/computations/scoped_sequence.mbt` 中全部 `__axiom_seq_pa__` / `__axiom_seq_alloc__` / `ViewPhaseAState` / `ViewPhaseANote` / `view_delete_sources*` 与 `ctx.tx.tx_id()` 持久化隔离逻辑（全包生产源码 `LEGACY_SYMBOL_FOUND=0`，`tx_id` 零引用，`_RealDictionary_` 仅保留 `__axiom_seq__:<seq_name>:<canonical_scope_json>` 作用域计数器）；落地单一权威 `match_exp_is_pure_discriminator` + `is_dynamic_reenterable_view_host` + `ensure_non_reenterable_host` 构造期/运行期双入口 `RuntimeError::ComputationFailed`（零 `Unsupported`）守卫。Cycle 22 干净克隆（commit `64dece5` / 代码 `558ae72`）复验：`check_q04_gates.mjs` `10/10`、`--contract 1` `7/7`、`--contract 2` `5/5`（`12/18`）、跨端 `.mbti` 零分歧、全仓 `bash scripts/ci.sh`（`wasm-gc 10/10`、`native 232/232`、`js 232/232`）、独立对抗探针 `ADV-C22-P1..P4`（真 SQLite 文件 & 真 PG 重连重启、3 级纯合并实体/关系、对称关系、下游聚合、`Case X1`、`BusinessTransaction` `SAVEPOINT` 回滚、7 类异构拒绝拓扑、3VL `match_exp`、负值自种子化、`EventTrack` `Transform` → `ScopedSequence` → `StateMachine`/`Count`）`16/16` 全绿，以及独立生产坏真值 `ADV-BT-C22-1..5` `5/5` 全部捕获（`docs/axiom-computations-full/evidence/cycle-22/verifier_cycle22.log`）。
- **`D-C17-01`、`D-C15-01`（承续 `D-C14-03`）、`D-C14-01`、`D-C14-02`、`D-C12-01`、`D-C11-01`、`D-C11-02`**：全部于前序周期及 Cycle 22 干净克隆复验闭合无退化；全部 12 算子严格注册零 `Unsupported`，全 Handle `D-01` 机检全绿。

### 前序已完成里程碑 `M-01` 闭合汇总（Cycle 10 `已完成`，`R-03` `已退休`）
- `M-01` 全部 9 张历史阻塞卡片与 `N-04(1)/(2)` 已于 Cycle 10 闭合；Cycle 22 干净克隆全量 `bash scripts/ci.sh` 与 `--contract 1` 复验零退化。

## 根因与范围

1. **Cycle 22 `M-02` 收口核验结论**：
   - Cycle 21 运行期独立评审设定的刚性核对点 2 全部命中：`design-r1` 修订后的 `D-05` 将 `ScopedSequence` 宿主边界收口至单一权威判定 `is_dynamic_reenterable_view_host`，从结构上永久消除 `D-C19-01`/`D-C19-02`（以及历史连续 4 圈视图状态机缺陷源头），零新增实现缺陷、零验证缺口。
   - 范围外上游运行时/驱动边界项 `O-01`（`DerivedFieldGuard` 缺少 `ScopedSequence(allow_manual_value=true)` 豁免）与 `O-03`（冻结 `Scheduler` 无视图重入批次钩子、`DerivedFieldGuard` 未传播过滤视图派生列至基表、进程局部 `tx_id()`）以及有界门禁残余 `N-09`（`ADV-GATE-V4`）与 `N-03`（`EXP-C8-7`）继续保留于评审账本，不阻断 `M-03`。
2. **`M-03` 风险与范围焦点（`R-05`、`R-06`、`N-07`）**：
   - `M-03 Step 3.1` 聚焦退休 `R-05`：在 `src/computations/**` 独占写边界内建成两大确定性生成式模糊测试防线（`computation_generative_fuzz` 与 `event_computation_generative_fuzz`），同时落实 Cycle 10 备忘 **`N-07` / `ADV-BT-A`**（对核心数值/布尔/3VL 聚合叠加不共享生产 `compute_full` 的独立参考真值双保险，防止 `inc` 与新鲜库 `setup()` 共用同一生产路径时发生同错同过）。
   - `M-03 Step 3.2`（本步之后）再合入最新 `origin/main` 经 PR 合入 `main` 并在 `origin/main` 干净克隆终态复验退休 `R-06`；本步严禁提前发起 PR 或推送至 `main`。

## 下一步要达成的结果

- **下一步**：**`M-03 Step 3.1`（双轨生成式模糊防线建设与分支验收，Cycle 23，起全新工作者）**
- **要成立的不变量与输入范围（严守 `D-07`、`REQ-08`、`REQ-09`、`REQ-10`、`N-07` 与 Task 价值判断）**：
  1. **`computation_generative_fuzz`（覆盖 `Q04-C3-F1` SQLite、`Q04-C3-F2` 真实 PG、`Q04-C3-F3` 坏真值资格化；`REQ-08`、`D-07`、`N-07`）**：
     - 使用确定性 `mulberry32(seed)` 伪随机发生器，支持环境变量 `AXIOM_FUZZ_SEEDS`（默认 `40` 种子常驻 CI，验收支持 `>= 150` 种子），每种子执行 `30..60` 步随机合法操作，失败消息打印精确 `seed`、`step` 与最近操作摘要以支持一键复现；
     - 随机生成涵盖多实体、多基数关系（含自对称与 `n:n` 权重/附带属性）、`FilteredEntity`/`FilteredRelation`、`DataTrack` `Transform` 派生实体、以及多级链式计算拓扑（聚合套聚合、Filtered 视图套聚合、Transform 派生实体再聚合，覆盖 `Count`/`Summation`/`WeightedSummation`/`Average`/`Every(not_empty=false/true)`/`Any`/`Transform`）；
     - **双预言机每步全量对账**：每步将增量调度后的数据库状态与「独立全新数据库从零回放全部事实快照并运行 `setup` 全量重算（Full Recompute Oracle）」逐字段对账，**同时**落实 `N-07` / `ADV-BT-A` 双保险——对核心数值/布尔/3VL 聚合叠加不共享生产 `compute_full` 代码路径的独立参考真值校验；并显式断言 `ExecutionTrace` 真实命中 `Incremental` 分支及不可逆边界显式 `FullRecompute`；
     - 真实 PostgreSQL 套件在单个 `with_isolated_pg_db` 隔离库内按种子清理/复用 `public` schema（结束时销毁整库，零 `axiom_test_*` 孤儿库），将 `40` 种子常驻 CI 耗时控制在合理秒级内；
     - `Q04-C3-F3` 与生产代码坏真值对照日志（`evidence/cycle-23/`）证实：向 `src/computations/` 生产代码注入典型故障（如破坏增量差值、陈旧 `Average`、篡改 `Every`/`Any` 不可逆退化或 `hydrate_relation_path_atom` 3VL `under_not` 返回值）时，在 `native` 与 `js` 上均以精确 `seed + step` 立即变红，还原后全绿。
  2. **`event_computation_generative_fuzz`（覆盖 `Q04-C3-E1` SQLite、`Q04-C3-E2` 真实 PG、`Q04-C3-E3` 坏真值资格化；`REQ-09`、`D-07`）**：
     - 使用确定性 `mulberry32(seed)` 伪随机发生器，支持 `AXIOM_FUZZ_SEEDS`（默认 `40` 种子常驻 CI，验收支持 `>= 150` 种子），每种子 `30..60` 步随机 `Controller.dispatch` 与存储写入（含事务回滚/异常注入与多作用域发号），失败消息打印精确 `seed`、`step` 与操作摘要；
     - 随机生成多节点状态转移图（覆盖状态名流派与动态 `compute_value` 计数器流派、交互/宿主/关系链接触发、非法触发跳过与转移状态持久化）、`ScopedSequence`（多作用域 + `match_exp` 条件过滤）及 `EventTrack` `Transform`（多 `event_deps` 重叠去重、空/单/多条数组输出、条件跳过与链式下游 `Count`）；
     - 每步将数据库持久化状态与**独立纯内存事件折叠参考预言机**逐字段逐记录对账，覆盖 SQLite 与真实 PostgreSQL（单库按种子重置 `public` schema，零孤儿库）；
     - `Q04-C3-E3` 与生产代码坏真值对照日志（`evidence/cycle-23/`）证实：向 `src/computations/` 生产代码注入典型事件计算故障（如破坏状态机转移/动态状态持久化、破坏重叠 `event_deps` 去重、破坏 `ScopedSequence` 单调计数或 `match_exp` 跳过）时，在 `native` 与 `js` 上均以精确 `seed + step` 立即变红，还原后全绿。
  3. **独占写边界与零退化约束（`REQ-10`）**：
     - 严格仅改动 `src/computations/**` 与 `docs/axiom-computations-full/**`（零越界、零 `.mbti` 跨端分歧、零编译警告、零 `axiom_test_*` 孤儿库）；
     - 保持 `M-03` 状态为 **`开放`**（待本步分支验收通过并退休 `R-05` 后，再于 `M-03 Step 3.2` 合并 `origin/main` 并发起 PR 标 `待审`）。
- **完成条件（`M-03 Step 3.1` 交验充分必要条件）**：
  1. `node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract all` 退出码 `0`（`18/18 pass`，其中 Contract 3 `Q04-C3-F1..E3` `6/6 pass`，`nativeOk == jsOk >= 1`，`unknownCount = 0`）；
  2. `node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract 3 --fuzz-seeds 150` 退出码 `0`（`6/6 pass`，`150` 种子零失败，`native` & `js` 全绿）；
  3. 留存两大模糊预言机的**生产代码坏真值注入敏感性对照日志**于 `docs/axiom-computations-full/evidence/cycle-23/`（含 `N-07` `ADV-BT-A` 3VL 同错盲区打破实证，确认 `native` 与 `js` 均以精确 `seed + step` 立即变红、还原后全绿）；
  4. `node docs/axiom-computations-full/reference/check_q04_gates.mjs .`（`10/10 pass`，`writeBoundary.violations == []`，`orphanDbsForWorktree == []`，`totalAxiomTestDbs == 0`）、`moon fmt --check ./src`、`moon info --target native/js` 零跨端 `.mbti` 分歧与全仓 `bash scripts/ci.sh`（含常驻 `40` 种子两大模糊套件）退出码 `0`；
  5. 提交检查点并推送至 `origin axiom-computations-full`（保持 `M-03` 为 `开放`，不改状态头、不发起 PR、不推 `main`），在本文末尾填写「工作者提案」。
- **可二元判定的预期（Cycle 23 `M-03 Step 3.1` 实现与分支独立验收）**：
  1. **推进预期**：`M-03 Step 3.1` 完成后，`check_q04_contracts.mjs . --contract all` 达 **`18/18 pass`**（`q04ContractCellsPassing: 12 -> 18`，`Q04-C3-F1..E3` `6/6 pass`，`unknownCount = 0`），`--contract 3 --fuzz-seeds 150` 在 `native` & `js` 零失败，且两大模糊预言机通过生产代码坏真值敏感性对照（含 `N-07` 双保险实证）；经独立验收者在干净克隆复验通过后退休 **`R-05`**（`risks: 4/6 -> 5/6`）并推进 `next-step` 至 `M-03 Step 3.2`。
  2. **门禁预期**：`check_q04_gates.mjs .`（`10/10`）、`moon fmt --check`、`moon info --target native/js` 零 `.mbti` 分歧及全仓 `bash scripts/ci.sh`（含常驻 `40` 种子模糊套件，耗时在合理范围内）全部退出码 `0`，零 `axiom_test_*` 孤儿库。
- **预计投入**：
  - 工作者（全新会话）：`1` 步，预计活动墙钟 `25–35 min`（复用 `M-01`/`M-02` 预言机底座建成双轨模糊套件、`150` 种子压测、双端生产坏真值验证与全量 CI）；
  - 独立验收者（Cycle 23）：`1` 圈，预计活动墙钟 `14–20 min`（干净克隆复验全仓 CI、`150` 种子扩展压测、独立生产坏真值注入与预言机对抗审查）。

## 门禁

- **当前应红（`M-03 Step 3.1` 完成后须全部转绿）**：
  - `node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract 3`（`Q04-C3-F1..E3` 6 单元尚未创建）
  - `node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract 3 --fuzz-seeds 150`
  - `node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract all`（当前 `12/18`，完成后须达 `18/18`）
- **当前已绿且不得退化**：
  - `node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract 1`（`7/7 pass`，`unknownCount = 0`，退出码 `0`）
  - `node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract 2`（`5/5 pass`，`q04ContractCellsPassing = 12/18`，`unknownCount = 0`，退出码 `0`）
  - `node docs/axiom-computations-full/reference/check_q04_gates.mjs .`（`10/10 pass` 含全 Handle `D-01` 机检，退出码 `0`，`writeBoundary.violations == []`，`orphanDbsForWorktree == []`，`totalAxiomTestDbs == 0`）
  - `moon fmt --check ./src`、`moon check --deny-warn --target native/js ./src`、`moon info --target native/js` 零 `.mbti` 跨端分歧（相对 `origin/main` 仅 `src/computations/pkg.generated.mbti` 变更）
  - 全仓 `bash scripts/ci.sh`（`wasm-gc 10/10`、`native` & `js` 全量通过，退出码 `0`）

## 工作者提案

- **检查点提交**：代码提交 `c9b748f`（分支 `axiom-computations-full`，已推送至 `origin axiom-computations-full`；文档/证据/提案提交随后落盘并同步推送）；`M-03` 严格保持 **`开放`**（未改状态头、未发起 PR、未触碰 `main`）。
- **本步做了什么（`M-03 Step 3.1`，严格遵守 `src/computations/**` 与 `docs/axiom-computations-full/**` 独占写边界）**：
  1. **共享确定性模糊测试底座（`src/computations/fuzz_common_test.mbt`）**：实现确定性 `mulberry32` 伪随机发生器 `CompFuzzRng`、读取 `AXIOM_FUZZ_SEEDS`（默认 `40`，扩展验收支持 `>= 150`）、PG `public` schema 重置、以及浮点容差/SQL 值比对与近邻操作日志格式化工具。
  2. **数据驱动生成式模糊防线（`src/computations/computation_generative_fuzz_test.mbt`，覆盖 `[Q04-C3-F1]` SQLite、`[Q04-C3-F2]` 真实 PG、`[Q04-C3-F3]` 坏真值资格化，`REQ-08`、`D-07`、`N-07`）**：
     - 每种子随机生成严格无环多级拓扑：5 类基础实体（`CfVendor`、`CfOrg`、`CfStore`、`CfTag`、`CfItem`）、多基数关系（`ManyToOne` `InlineForeignKey`、`ManyToMany` 带 `link_weight`/`link_active` 连接表、对称自关系 `CfItemPeer`）、随机谓词的 `FilteredEntity`（`CfActiveItem`、`CfActiveStore`）与 `FilteredRelation`（`CfHeavyItemTag`）、随机正反向 `JoinTableLink`/`FilteredRelation` 聚合方向、随机源（`CfItem` 或 `CfActiveItem`）的 `DataTrack` `Transform` 派生实体 `CfLedger`（`0`/`1`/`2` 行输出）、3 级聚合套聚合（`CfItem -> CfStore -> CfOrg -> Global`）、`FilteredEntity` 套聚合、`Transform` 派生实体套 `Count`/`Summation`/`Average`/`Every`/`Any`，以及 **1-hop / 2-hop to-one 否定关系+JSON 3VL（`Not(store.meta.zone == "us")`、`Not(store.org.meta.zone == "us")`）对比 to-many `NOT EXISTS`（`Not(tags.meta.tier == "prime")`）**；
     - 每种子执行 `30..40` 步（严守 `30..60` 步要求）随机操作（含 FK 改绑与置 `Null`、JSON 字段更新、关系链接增删改、单事务多写 `CfMultiWriteTx` 及意图回滚 `CfAbortTx`），**每步**同步对账 **双独立预言机**：
       - **Oracle A（独立纯参考真值预言机，`N-07` / `ADV-BT-A` 双保险）**：不调用任何 `src/computations` 路径，直接基于原始基础表重算全部视图、3VL 否定关系+JSON、`Transform` 多重集及多级聚合；
       - **Oracle B（独立全新库全量重算预言机）**：在独立数据库（SQLite 每步新建内存库；PG 在独立隔离库 `q04_comp_fuzz_ora` 内每步从零回放，并在第 0 步/每 3 步/终步跑真 PG `ora_pg` 全量重算、中间步叠加跨方言全新内存 SQLite 全量重算，终步完整运行 `Controller::setup()`）从零重算并逐字段对账；
     - 显式断言 `ExecutionTrace` 证实数值增量命中、`Every`/`Any` 短路增量命中、不可逆边界显式 `FullRecompute` 触发及 `DataTrack` `Transform` 增量对齐命中；`[Q04-C3-F3]` 验证 7 类故障注入（含 `N-07` 3VL `Not(Null)`）均带 `seed=` + `step=` 立即失败。
  3. **事件驱动生成式模糊防线（`src/computations/event_computation_generative_fuzz_test.mbt`，覆盖 `[Q04-C3-E1]` SQLite、`[Q04-C3-E2]` 真实 PG、`[Q04-C3-E3]` 坏真值资格化，`REQ-09`、`D-07`）**：
     - 每种子随机生成多节点 `StateMachine`（`EvA`/`EvB` 属性级 + 全局 `g_sm`，同时覆盖 `Name` 状态名流派与动态 `compute_value` 计数器流派含自环/多跳、交互/宿主增改删/关系链接增删触发）、双 `ScopedSequence`（`EvA` 复合 `ScalarScope` + `EvB` `RefScope(EvOrg)` + `ScalarScope`，随机 `initial_value`/`step`/`match_exp` 过滤不烧号 + 下游 `Summation`）及双 `EventTrack` `Transform`（`EvDerived0` 必含重叠 `event_deps` 去重、`EvDerived1` 覆盖链接/交互/删除触发与数组/空跳过 + 链式 `Count`/`Summation`）；
     - 每种子执行 `30..45` 步随机 `Controller.dispatch`（合法 ref、守卫拦截 bogus ref 返回 `AdmissionDenied`、无 payload 交互及 `EvIxAbort` 事务回滚）与存储增删改/关系操作（含级联删链按 `link_id` 排序事件折叠），**每步**与独立纯内存事件折叠参考预言机 `EventFuzzModel` 逐字段逐记录对账；`[Q04-C3-E3]` 验证 6 类事件故障注入均带 `seed=` + `step=` 立即失败。
  4. **交验前自查——10 组真实生产代码坏真值敏感性实证（`docs/axiom-computations-full/evidence/cycle-23/bad_truth_sensitivity.log`）**：
     - 依次真实篡改 `src/computations/{agg_common,summation,average,transform,state_machine,scoped_sequence}.mbt` 共 **10 处生产逻辑**（含 Cycle 10 `ADV-BT-A` 同款 `hydrate_relation_path_atom` 破坏 `under_not` 3VL、增量 `Summation` `+1.0` 偏移、`Average` 陈旧分母、`Every` 删 `false` 跳过 `FullRecompute`、`Any` 删 `true` 跳过 `FullRecompute`、`DataTrack` `Transform` 删行漏清孤儿、`StateMachine` 禁用持久化 `current_state`、`EventTrack` `Transform` 破坏重叠 `event_deps` 去重、`ScopedSequence` 步长归零撞号与绕过 `match_exp` 烧号）；
     - **10/10** 均在 `native` 与 `js` 双后端、SQLite 与真实 PG 双库上于 `seed=1` 精确 `step=` 立即捕获（其中 `BT-C23-D1_ADV-BT-A` 在 `seed=1 step=5` 经独立纯参考预言机直接报错 `pure.dict.g_3vl_toone_not_json_cnt: actual=Int(1) ref=Int(0)`），SHA-256 逐字节还原后双端全部恢复全绿。
- **实际投入**：约 `46 min` 活动墙钟（含 3 轮性能实测调优、150 种子双后端完整压测 `5.5 min`、10 组双端真实生产坏真值验证 `2 min` 及全仓 CI `2.2 min`）。
- **对照预期的完成情况**（最终裁定交独立验收者）：
  - `node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract all`（默认 `40` 种子）：退出码 `0`，**`18/18 pass`**（Contract 3 `Q04-C3-F1..E3` `6/6 pass`，`native 99/99 (60.7s)`、`js 99/99 (48.6s)`，`unknownCount = 0`，`gatesExit = 0`；`evidence/cycle-23/contracts_all_seeds40.json`）。
  - `node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract 3 --fuzz-seeds 150`：退出码 `0`，**`6/6 pass`**（`q04ContractCellsPassing = 18/18`，`150` 种子零失败，`native 99/99 (178.7s)`、`js 99/99 (155.2s)`，`unknownCount = 0`，`gatesExit = 0`；`evidence/cycle-23/contracts_c3_seeds150.json`）。
  - 生产坏真值对照：`10/10` 全部双端双库以精确 `seed=` + `step=` 捕获并逐字节还原验证通过（`evidence/cycle-23/bad_truth_sensitivity.log`）。
  - 门禁与全仓 CI：`moon fmt --check ./src`、`moon info --target native/js` 零 `.mbti` 漂移与零跨端分歧、`bash scripts/ci.sh`（`wasm-gc 10/10`、`native 238/238`、`js 238/238`、`evidence/cycle-23/ci_full.log`）及 `check_q04_gates.mjs .`（`10/10 pass`，`writeBoundary.violations = []`，`orphanDbsForWorktree = []`，`totalAxiomTestDbs = 0`，`evidence/cycle-23/gates.json`）全部退出码 `0`。
- **进度量的本步值及来源**：`q04-contract-cells-passing = 18`（来源：`docs/axiom-computations-full/evidence/cycle-23/contracts_all_seeds40.json`，较上一圈 `12` 净增 `+6` 达 `18/18`）。
- **下一步提案及理由**：提请 Cycle 23 独立验收者在干净克隆上复验 `M-03 Step 3.1`（全量 `18/18` 契约、`--contract 3 --fuzz-seeds 150`、独立生产坏真值验证与全仓 `bash scripts/ci.sh`）；若验收通过，正式退休 **`R-05`**（`risks: 4/6 -> 5/6`）并推进 `next-step` 至 **`M-03 Step 3.2`**（合并最新 `origin/main` → 全量 `bash scripts/ci.sh` 与 `150` 种子复测 → `gh pr create --fill` & `gh pr merge --merge` 合入 `main` → 标 `M-03` `待审` 交由独立验收者在 `origin/main` 干净克隆上完成终态复验）。
- **复评或换量提案**：无（进度量 `12 -> 18` 准确刻画 `M-03 Step 3.1` 进展，`M-03 Step 3.2` 合入 `main` 与终态复验边界清晰，剩余 1 步即可收口）。
- **向主 agent 提过的问题及得到的回答**：无（本步无歧义或冻结项冲突）。
