# 验收记录：axiom-computations-full（Q-04）

## 未闭合缺陷

无（首次立项评审 `d1` 刚通过，尚未进入实现圈）。

## 根因与范围

无（首次立项通过，范围外上游接口缺口已于评审账本登记 `O-01`）。

## 下一步要达成的结果

- **目标步**：`M-01 Step 1.1`（`M-01` 保持 `开放`，本步不标 `待审`）。
- **要成立的不变量**：
  1. **`Count` 全作用域与视图/级联收敛（`Q04-C1-A1`）**：在 `Global`、`Property`（含实体属性与关系属性）、`1:1` / `1:n` / `n:1` / `n:n` / 自对称关系、`FilteredEntity` / `FilteredRelation` / `MergedEntity` / `MergedRelation` 视图及多层聚合套聚合下，增量调度收敛值与从零全量重算结果 100% 一致；可局部增量场景通过 `ExecutionTrace` 显式断言 `incremental_count` 递增且 `full_recompute_count` 不递增。
  2. **`Summation` 与 `WeightedSummation` 数值口径与严格增量（`Q04-C1-A2`）**：支持 `Global` 与 `Property` 作用域（含 `InlineFk` 与连接表 `JoinTable` 权重/值字段、自定义回调、`Null`/缺失/非有限浮点归 `0.0`、空集归 `0.0`），增删改与权重/值变更后与全量重算完全等价；可局部增量场景 `ExecutionTrace.incremental_count` 严格递增且 `full_recompute_count` 不递增，严禁在 `compute_incremental` 内偷做全表扫描冒充 `Incremental`。
  3. **`Average` 事务级分子分母状态与回滚一致（`Q04-C1-A3`）**：支持 `Global` 与 `Property` 作用域，分子 `sum` 与分母 `count` 持久化在事务内（按 `D-01` 写入 `_RealDictionary_` 冒号命名空间键，不发射虚假变更事件），事务中止/回滚时 `sum`/`count` 与目标字段同步原子回滚零残留；空集边界（`0.0`）与 `Null` 计入分母口径在全量与增量下严格一致，增量场景命中 `ExecutionTrace.incremental_count`。
  4. **工厂注册、跨端一致与独占写边界（`REQ-01`、`REQ-10` 部分）**：`Count` / `Summation` / `WeightedSummation` / `Average` 均可在内置注册表与 `Controller` 工厂中解析运行且保持既有 `ComputationCallbacks` 公共签名零破坏兼容；仅改动 `src/computations/**` 与 `docs/axiom-computations-full/**`；`moon info --target native ./src` 与 `moon info --target js ./src` 产出零 `.mbti` 分歧；无全局可变注册表、Perceus 零可变循环引用、真实 PG 零 `axiom_test_*` 孤儿库。
- **输入范围**：
  - 覆盖双数据库（SQLite + 隔离容器真实 PostgreSQL `127.0.0.1:55439`，经 `@driver.with_isolated_pg_db` 创建并自动销毁）× 双后端（`--target native` + `--target js`）。
  - 所有既有 `src/computations` 测试（`12/12`）持续通过，不新增跳过或删除断言（`Average` 的 Q-01 `Unsupported` 旧占位断言可在本步或 `Step 1.2` 同步替换为真实行为断言，若本步已支持 `Average` 则须保证全量 `src/computations` 测试全绿）。
- **判定标准与完成条件**：
  1. `node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract 1` 报告 `Q04-C1-A1`、`Q04-C1-A2`、`Q04-C1-A3` 三项均为 `pass`（`nativeOk == jsOk >= 1`、`nativeFail == 0`、`jsFail == 0`），`unknownCount == 0`，`gatesExit == 0`（`q04ContractCellsPassing >= 3`）。
  2. `node docs/axiom-computations-full/reference/check_q04_gates.mjs .` 退出码 `0`（`passedCount == 8`，`failedCount == 0`，`unknownCount == 0`，`writeBoundary.violations == []`，`pgIsolation.orphanDbsForWorktree == []`）。
  3. `moon fmt --check ./src`、`moon check --deny-warn --target native ./src`、`moon check --deny-warn --target js ./src`、`moon info ./src`（仅 `src/computations/pkg.generated.mbti` 变动且跨 `native`/`js` 零分歧）全部退出码 `0`。
  4. 交给验收前在独立于改动路径的变体或坏真值上完成自查并记录输出至 `docs/axiom-computations-full/evidence/cycle-1/`；留下检查点提交并推送至 `origin axiom-computations-full`；在本文末尾写明「工作者提案」并在 `retro.md` 追加本轮记录。
- **下一圈可二元判定的预期**：
  1. **推进预期 1**：`check_q04_contracts.mjs . --contract 1` 中 `Q04-C1-A1`、`Q04-C1-A2`、`Q04-C1-A3` 全部 `pass`（`q04ContractCellsPassing` 从 `0` 推进至 `3`，`nativeOk == jsOk >= 1`，`unknownCount == 0`），且三项测试均覆盖 SQLite 与真实 PostgreSQL 并显式断言 `ExecutionTrace`。
  2. **门禁预期 2**：`check_q04_gates.mjs .`（含 `git:write-boundary` 与 `pg:isolation`）、`moon fmt --check ./src`、`moon check --deny-warn`（`native`/`js`）及 `moon test --target native/js ./src/computations` 全部退出码 `0`，零 `.mbti` 跨后端分歧。
- **预计投入**：工作者 1 步预计活动墙钟 `18–25 min`（参考 `Q-03` 新功能步均值 `22.3 min/步`）；验收者 1 圈预计活动墙钟 `7–10 min`（参考 `Q-03` 验收均值 `8.3 min/圈`）。

## 门禁

- **当前应红（待后续步达成）**：
  - `node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract 1`（`Q04-C1-A4/T1/R1/D1` 尚未实现，整条契约退出码仍非 0；但本步完成后 `Q04-C1-A1/A2/A3` 必须全为 `pass`）
  - `node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract all`
- **本步完成应绿**：
  - `node docs/axiom-computations-full/reference/check_q04_gates.mjs .`（退出码 `0`）
  - `moon fmt --check ./src`
  - `moon check --deny-warn --target native ./src`
  - `moon check --deny-warn --target js ./src`
  - `moon test --target native ./src/computations`
  - `NODE_PATH="$PWD/node_modules" moon test --target js ./src/computations`
- **不得退化**：
  - `src/computations` 既有 12 项基线测试（`Average` `Unsupported` 旧占位断言更新后全量保持 `failed == 0`）
  - 独占写边界（仅 `src/computations/**` 与 `docs/axiom-computations-full/**`）与 `axiom_test_<wt_hash>_*` 零孤儿库

## 工作者提案

- **目标步与里程碑状态**：`M-01 Step 1.1` 完成（`M-01` 保持 `开放`，等待 `Step 1.2` 完成 `Every`/`Any` 与全量 `bash scripts/ci.sh` 后标 `待审`）。
- **本步做了什么**：
  1. 抽离共享聚合绑定与严格增量引擎 [agg_common.mbt](file:///Users/camus/Work/fluxionlab/axiom-computations-full/src/computations/agg_common.mbt)：统一承载 `AggRelationBinding`（`Unbound` / `InlineFkChild` / `InlineFkHost` / `JoinTableLink`）、嵌套关系路径依赖提取、实体与关系双宿主 `find_all_host_ids`（修复 `Count` 在关系宿主属性与 `Unbound` 绑定下的目标 ID 解析缺口）、`JoinTableLink` 跨实体字段分类与 `_RealDictionary_` 事务内每边状态（`__axiom_agg_item__:<handle_id>:<host_id>:<link_id>`，消除同事务 link+target 双更新跨项双算与目标级联删除缺快照问题，全程零表扫描）、以及统一 `plan_numeric_agg_incremental` / `compute_numeric_agg_full` / `compute_numeric_agg_delta`。
  2. 重构 [count.mbt](file:///Users/camus/Work/fluxionlab/axiom-computations-full/src/computations/count.mbt) 复用 `agg_common.mbt`，保持 `CountHandle::new` 签名完全向后兼容。
  3. 新增 [summation.mbt](file:///Users/camus/Work/fluxionlab/axiom-computations-full/src/computations/summation.mbt)（`SummationHandle`、`WeightedSummationHandle`）与 [average.mbt](file:///Users/camus/Work/fluxionlab/axiom-computations-full/src/computations/average.mbt)（`AverageHandle`，按 `D-01` 在 `_RealDictionary_` 维护 `__axiom_avg__:<handle_id>:<host_key>` 事务级 `{sum, count}` 状态、空集 `0.0` 归零防浮点漂移、`Null`/非有限值按 `0.0` 计入分子并计入分母），扩展 [trace_and_callbacks.mbt](file:///Users/camus/Work/fluxionlab/axiom-computations-full/src/computations/trace_and_callbacks.mbt) 类型化回调（`ValueExtractorFn`、`WeightedValueFn`）并在 [computations.mbt](file:///Users/camus/Work/fluxionlab/axiom-computations-full/src/computations/computations.mbt) 工厂中注册 `Summation`/`WeightedSummation`/`Average`；更新 [computations_test.mbt](file:///Users/camus/Work/fluxionlab/axiom-computations-full/src/computations/computations_test.mbt) 中过时的 Q-01 `Average` `Unsupported` 旧占位断言（验证 `Average` 严格解析通过，并将 `Unsupported` 验证切至尚未实现的 `RealTime`）。
  4. 新增双库双后端契约测试套件 [numeric_agg_contract_test.mbt](file:///Users/camus/Work/fluxionlab/axiom-computations-full/src/computations/numeric_agg_contract_test.mbt)，覆盖 `Q04-C1-A1`、`Q04-C1-A2`、`Q04-C1-A3`（SQLite + 真实隔离 PG `127.0.0.1:55439` × `native` + `js`），显式校验 `ExecutionTrace` 增量命中、3 级聚合套聚合与新鲜库全量重算对账、同事务 link+target 双更新、`FilteredEntity` 视图退出/外变/重入、`Average` 事务回滚原子性与空集/NULL 边界。
  5. 完成交付前生产代码坏真值注入自查（`evidence/cycle-1/self_check_bad_truth.log`：注入 `Average` 忽略 `count_delta` 与 `JoinTableLink` 强退 `FullRecompute` 两个故障，在 `native` 与 `js` 的 SQLite/PG 均立即变红，还原后 `18/18` 全绿），并生成更新后的 `src/computations/pkg.generated.mbti`（`native`/`js` 零分歧）。
- **检查点提交**：`0167913`（代码与初始证据，随同本步日志与提案提交一并推送至 `origin axiom-computations-full`）。
- **实际投入**：活动墙钟约 `24 min`（位于预计 `18–25 min` 区间内）；执行环境未报告 token/费用明细（用量：无）。
- **对照预期的完成情况**：
  1. 推进预期 1（`Q04-C1-A1`、`Q04-C1-A2`、`Q04-C1-A3` 均 `pass`，`q04ContractCellsPassing: 0 -> 3`，`nativeOk == jsOk >= 1`，`unknownCount == 0`）：已达成（三项均 `nativeOk=2, jsOk=2, nativeFail=0, jsFail=0`，`q04ContractCellsPassing=3/18`，`unknownCount=0`，证据 `evidence/cycle-1/contracts_c1_step1_1.json`）。
  2. 门禁预期 2（`check_q04_gates.mjs`、`moon fmt --check ./src`、`moon check --deny-warn` 双后端、`moon test` 双后端与 `.mbti` 跨端零分歧）：已达成（`check_q04_gates.mjs` `8/8` 退出码 `0`、`writeBoundary.violations=[]`、`pgIsolation.orphanDbsForWorktree=[]`、`native 18/18`、`js 18/18`、仅 `src/computations/pkg.generated.mbti` 变更且 `native/js` diff 为空，证据 `evidence/cycle-1/gates_step1_1.json`、`evidence/cycle-1/checks_step1_1.log`）。
- **进度量的本步值及来源**：`q04-contract-cells-passing = 3`（来源：`node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract 1`，保存于 `docs/axiom-computations-full/evidence/cycle-1/contracts_c1_step1_1.json`）。
- **下一步提案及理由**：按圈计划进入 **`M-01 Step 1.2`**——基于已抽离的 `agg_common.mbt` 实现 `Every`（`not_empty=false/true`）与 `Any`（严格短路 `Incremental` vs 不可逆边界显式 `IncrementalPlan::FullRecompute` / `FullRecomputeFallback` 与 FK 改绑安全），完成 `Q04-C1-A4` 双库双后端契约测试与 `M-01` 坏真值自查，跑通全量 `bash scripts/ci.sh` 后将 `M-01` 标为 `待审` 并退休 `R-03`。
- **复评或换量提案**：无（当前设计决定 `D-01`/`D-02`、进度量与估算均准确匹配实测）。
- **向主 agent 提过的问题及得到的回答**：无（本步所有语义与接口契约均已在设计与冻结源码中明确定义）。
