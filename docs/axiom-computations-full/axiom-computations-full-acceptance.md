# 验收记录：axiom-computations-full（Q-04）

## 未闭合缺陷

### `D-C7-01`（`阻塞` · `M-01 Step 1.2`）
- **现象**：当聚合算子（`Count`、`Summation`、`WeightedSummation`、`Average`、`Every`、`Any`）的 `match_exp` 在嵌套关系路径上使用 `@core.MatchOp::NotIn`、`Contains`、`StartsWith` 或 `EndsWith`（例如 `customer.tier NotIn ["blocked"]`、`customer.name Contains "vip"`），或在组合谓词（`And`/`Or`/`Not`）中将任意嵌套关系路径原子与局部 `NotIn`/`Contains`/`StartsWith`/`EndsWith` 混用（例如 `And(Eq("customer.tier", "gold"), Contains("note", "urgent"))`）时，全部 6 个聚合算子均静默返回错误值（如 `Count = 0`、`Any = false`，与权威 `ERStorage::find` SQL 语义直接相悖）。
- **证据**：干净克隆 commit `8cd95e6`（代码 `2ae60c1`）上运行独立对抗探针 `ADV-C7 Probe 3`（日志：`docs/axiom-computations-full/evidence/cycle-7/verifier_cycle7.log` 第 3.2 节），在 SQLite 与真实 PostgreSQL（`127.0.0.1:55439`）× `--target native` 与 `--target js` 四组合上 100% 稳定复现以下全部 6 项失败：
  - `cnt_nested_not_in: got=Int(0) expected=Int(1)`
  - `cnt_nested_contains: got=Int(0) expected=Int(1)`
  - `cnt_nested_starts_with: got=Int(0) expected=Int(1)`
  - `cnt_nested_ends_with: got=Int(0) expected=Int(1)`
  - `cnt_mixed_nested_eq_local_contains: got=Int(0) expected=Int(1)`
  - `any_nested_contains: got=Bool(false) expected=Bool(true)`
- **根因机制与模块**：`多副本漂移` · `src/computations`（`src/computations/expr_eval.mbt:619-711` 保留了一套 Q-01 时期手工复制的 `compile_atom_to_match_exp` / `compile_bool_exp_to_match_exp`，与 `src/storage/table_map.mbt:588-622` 已公开导出的唯一权威编译器 `pub fn @storage.bool_exp_to_match_exp` 发生漂移，漏编译 `NotIn`/`Contains`/`StartsWith`/`EndsWith` 并返回 `None`，导致 `compute_agg_full_summary` 与 `precompute_join_nested_atoms` 退回未水合内存求值并把全部嵌套路径原子求值为 `None`/`Unknown`/`false`）。
- **能否在任务基线上复现**：是（经 `git show 40e6404:src/computations/expr_eval.mbt` 核实该 Q-01 手工副本自基线已存在）。
- **逃逸证明**：在修复前代码（`8cd95e6` / `2ae60c1`）运行工作者全部既有测试 `check_q04_contracts.mjs . --contract 1`（`native 40/40`、`js 40/40`）、`bash scripts/ci.sh`（`166/166`）与 `bad_truth_and_structural_gate_c7.log` 均未暴露该失败，因既有测试仅在局部单表字段上测试了 `NotIn`，零用例覆盖嵌套关系路径或混合嵌套谓词上的 `NotIn`/`Contains`/`StartsWith`/`EndsWith`。
- **逃逸类别**：**B（用例不足）**。
- **同类普查**：已逐项核查 `src/computations/expr_eval.mbt:619-711` 全部 13 个 `@core.MatchOp` 分支、`src/storage/table_map.mbt:588-622` 与 `src/storage/sql_compiler.mbt`（含 `PRAGMA case_sensitive_like = ON`）：
  - `Eq`、`Ne`、`Gt`、`Gte`、`Lt`、`Lte`（非 `Null`）、`IsNull`、`IsNotNull`、`In` 已能编译为 `@storage.MatchExp`；
  - `NotIn`、`Contains`、`StartsWith`、`EndsWith` 全部 4 个算子在 `expr_eval.mbt:658-661` 返回 `None`，统一影响 `Unbound`、`InlineFkChild`、`InlineFkHost`（`agg_common.mbt:2326,2352`）及 `JoinTableLink` 的 `precompute_join_nested_atoms`（`agg_common.mbt:1378`）上的全部 6 个聚合算子；
  - `Gt`/`Gte`/`Lt`/`Lte(Null)` 在 `sql_compiler.mbt` 中按非法查询抛 `InvalidQuery`，在 `expr_eval.mbt` 需继续安全退回 `None`（不触发 `InvalidQuery`）。
- **补救与结构性修改要求**：因本卡片与 `M-01` 既有已闭合卡片 `D-C1-01`、`D-C4-01`、`D-C6-01`、`D-C6-02` 具有**相同「机制·模块」（`多副本漂移 · src/computations`）**，按「复现与结构性修改」确认原因在结构上：`src/computations/` 自行保留了与上游权威 `pub fn @storage.bool_exp_to_match_exp` 重复的 `BoolExp -> @storage.MatchExp` 翻译副本。补救须在结构上消除 `src/computations/` 中手工维护的 `@core.MatchOp -> @storage.MatchExp` 翻译副本，统一委托唯一权威来源 `@storage.bool_exp_to_match_exp`（仅保留对 `Gt/Gte/Lt/Lte(Null)` 的安全拦截以防触发 SQL `InvalidQuery`），并在 `check_q04_gates.mjs` 固化机检规则守护该单一权威约束（防止 `src/computations/` 再次引入重复的 `MatchOp -> @storage.MatchExp` 翻译副本），同时在 SQLite & 真实 PG × `native` & `js` 上补齐嵌套关系路径（含 `Unbound`/`InlineFkChild`/`InlineFkHost`/`JoinTableLink` 及混合嵌套+局部谓词、`NotIn([..., Null])` 3VL）的完整回归与新鲜库/SQL 预言机对账。
- **阻塞判断与依据**：**阻塞（范围内）**——位于本任务为 `M-01` 修改的产品文件 `src/computations/expr_eval.mbt` 中，直接导致 `M-01` 交付的全部 6 个聚合算子在嵌套关系谓词下违背核心目标 1、`REQ-01`/`REQ-02` 及 Task 价值判断（「残余缺陷容忍度为 0」），按概念 8 属当前里程碑范围内阻塞缺陷。

### 当前里程碑已闭合缺陷历史（保留用于复现跟踪）
- **`D-C1-01`（`已闭合` · Cycle 2 复验通过）**：`多副本漂移` · `src/computations`——Cycle 1 的 4 类 `JoinTableLink` 过滤/方向前缀/混合谓词/`FilteredEntity` 目标+非同名连接表谓词复现及 `CountHandle` 重复实现已在 commit `4b89abd` 统一收口并复验通过。
- **`D-C1-02`（`已闭合` · Cycle 2 复验通过）**：`跨边界丢字段` · `src/computations`——`Int` 目标列上的 `Summation`/`WeightedSummation` 浮点累加、负数、删除、事务回滚与全量重算对账已在 commit `4b89abd` 闭合且在 SQLite & 真实 PG × `native` & `js` 复验通过。
- **`D-C2-01`（`已闭合` · Cycle 3 复验通过）**：`状态模型缺维度` · `src/computations`——`JoinTableLink` 视图对端加载需求（`needs_target`）与未加前缀同名字段归属（`prefer_target`）混淆已在 commit `a45c36d` 解耦修复并在 SQLite & 真实 PG × `native` & `js` 复验通过。
- **`D-C4-01`（`已闭合` · Cycle 6 复验通过）**：`多副本漂移` · `src/computations`——跨实体 `JoinTableLink` 每边事务持久化状态（`__axiom_agg_item__`）与全量/增量引擎已在 commit `aaf1792` 统一收口至 `agg_common.mbt` 单一权威路径并复验闭合。
- **`D-C6-01`（`已闭合` · Cycle 7 复验通过）**：`多副本漂移` · `src/computations`——`agg_common.mbt` 内部 `InlineFkHost` 布尔专用宿主/对端分叉与 `exact_single_on_inline_host_target` 旁路已在 commit `2ae60c1` 彻底消除并经 `Q04-C1-A4`、结构门禁 `EXP-C7-2..5` 与独立 `ADV-C7 Probe 1`（16 个派生属性、同步 FK+目标更新、自环进出 `FilteredEntity`、删除在绑经理、单事务多写与全新库对账，SQLite & PG × `native` & `js`）复验闭合。
- **`D-C6-02`（`已闭合` · Cycle 7 复验通过）**：`多副本漂移` · `src/computations`——`expr_eval.mbt` `MatchOp::In` / `NotIn` 3VL 偏离已在 commit `2ae60c1` 修复并经 `Q04-C1-A4` 与独立 `ADV-C7 Probe 2`（`In([])`/`NotIn([])`/`In([Null])`/`NotIn([Null])`/`Or`/`Not(And)`/`InlineFkChild`/`JoinTableLink`，SQLite & PG × `native` & `js`）复验闭合。

## 根因与范围

1. **复现与结构性判断（`多副本漂移 · src/computations`）**：`D-C7-01` 与 `M-01` 既有已闭合卡片 `D-C1-01`、`D-C4-01`、`D-C6-01`、`D-C6-02` 具有相同 `机制·模块`。对全部相关卡片复核表明：
   - `D-C6-01` 与 `D-C6-02` 均已于 `2ae60c1` 彻底闭合并通过独立扩展对抗探针（`ADV-C7 Probe 1/2/4`）复验；
   - `D-C7-01` 暴露了 `src/computations/expr_eval.mbt:619-711` 仍保留与上游 `pub fn @storage.bool_exp_to_match_exp` 重复的 `BoolExp -> @storage.MatchExp` 手工翻译副本，导致 `NotIn`/`Contains`/`StartsWith`/`EndsWith` 在嵌套关系路径与混合谓词上静默失效；本次须在结构上收口至唯一权威 `@storage.bool_exp_to_match_exp` 并以机检门禁守护。
2. **结构门禁未列出构造形态备忘（供后续独立评审参考，非本圈不接受理由）**：验收者在干净克隆对 `check_q04_gates.mjs:703-822` 执行第二路径核验时，`EXP-C7-2..5`（`plan_bool_agg_incremental` 重复路由、`bool_agg.mbt` 匹配 `InlineFkHost`、重新引入 `exact_single_on_inline_host_target` 参数、重新引入 `event.record_name == target_entity` `Transitions` 旁路）全部立即变红；新构造的未列出变体 `EXP-C7-6/7`（在 `agg_common.mbt` 添加不以 `plan_` 命名且不返回 `IncrementalPlan` 的辅助函数检查 `event.record_name == host_entity`，或不以 `incremental|delta` 命名的函数匹配 `InlineFkHost`）未被拦截。经全包检索 `event.record_name` 与 `AggRelationBinding::InlineFkHost`，**当前树中零成员被 `EXP-C7-6/7` 掩盖**，按「复现与结构性修改」记入此处供独立评审知悉，不作为本圈不接受理由。
3. **本圈 `不接受` 理由**：Cycle 6 两条预期均已命中，且 `D-C6-01`/`D-C6-02` 复验闭合；但独立对抗审查新发现 1 项范围内阻塞实现缺陷 `D-C7-01`（属孤立可 1 步结构性闭合缺陷，且为 `M-01 Step 1.2` 第 2 次续用，无设计证伪或冻结约束冲突），故暂不提请复评，将 `M-01` 恢复为 `开放`，维持 `next-step = M-01 Step 1.2` 续用同一步工作者闭合后重新标 `待审` 交验（若下一圈仍未闭合 `M-01`，按「何时复评」提请运行期独立评审）。

## 下一步要达成的结果

- **目标步**：`M-01 Step 1.2`（第 2 次续用同一步工作者结构性闭合 `D-C7-01` 并重新交付 `M-01` 待审；完成后将 `M-01` 标为 **`待审`**，不标 `已完成`）。
- **要成立的不变量**：
  1. **结构性闭合 `D-C7-01`（单一权威 `BoolExp -> @storage.MatchExp` 编译与全 13 算子嵌套路径一致）**：
     - `src/computations/` 中不再存在手工复制的 `@core.MatchOp -> @storage.MatchExp` 分支翻译副本，全部 `BoolExp -> @storage.MatchExp` 编译统一委托唯一权威来源 `@storage.bool_exp_to_match_exp`（仅保留对 `Gt/Gte/Lt/Lte(Null)` 的安全拦截以防 SQL `InvalidQuery`）；
     - 全部 6 个聚合算子（`Count`、`Summation`、`WeightedSummation`、`Average`、`Every`、`Any`）在 `Unbound`、`InlineFkChild`、`InlineFkHost` 与 `JoinTableLink` 作用域下，对嵌套关系路径（如 `customer.tier`、`target.customer.name`）使用 `NotIn`（含 3VL `Null` 列表）、`Contains`、`StartsWith`、`EndsWith` 以及将嵌套关系路径原子与局部 `NotIn`/`Contains`/`StartsWith`/`EndsWith` 通过 `And`/`Or`/`Not` 组合时，其增量更新与全量重算结果 100% 与权威 `ERStorage::find` SQL 语义及独立全新库全量重算一致；
     - 结构性质受 `check_q04_gates.mjs` 机检守护（防止在 `src/computations/` 中再次引入重复的 `@core.MatchOp -> @storage.MatchExp` 手工翻译副本），并完成第二路径负向注入资格化与生产代码坏真值对照。
  2. **`M-01` 全部契约、全量 CI、结构门禁与跨端 `.mbti` 零漂移全绿**：
     - `Q04-C1-A1..A4`（含 `D-C7-01` 双库双后端回归）在 SQLite & 真实 PostgreSQL（`127.0.0.1:55439`）× `--target native` & `--target js` 全部通过；完整 `bash scripts/ci.sh`、`check_q04_gates.mjs .`（`writeBoundary.violations == []`、`orphanDbsForWorktree == []`）与 `moon info --target native/js` 零 `.mbti` 分歧全部退出码 `0`。
- **输入范围**：
  - 双数据库（SQLite + 真实 PG `127.0.0.1:55439`）× 双后端（`native` + `js`）；
  - 嵌套关系路径（`ManyToOne` / `OneToMany` / `ManyToMany` `JoinTableLink` `target.*.*`）上的 `NotIn`（含空列表与含 `Null` 列表 3VL）、`Contains`（含 `%`/`_`/`\` 与大小写敏感语义）、`StartsWith`、`EndsWith`，以及 `And`/`Or`/`Not` 混合嵌套路径 + 局部 `NotIn`/`Contains`/`StartsWith`/`EndsWith` 谓词，覆盖数值与布尔聚合在创建、关联变更、对端字段更新与删除后的收敛及与 SQL/全新库预言机对账；同时验证 `Gt/Gte/Lt/Lte(Null)` 不触发 `InvalidQuery`。
- **判定标准与完成条件**：
  1. `node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract 1` 报告 `Q04-C1-A1..A4` `4/4 pass`（`q04ContractCellsPassing == 4`，`nativeOk == jsOk >= 1`，`unknownCount == 0`，`gatesExit == 0`）。
  2. 完整 `bash scripts/ci.sh` 退出码 `0`；`node docs/axiom-computations-full/reference/check_q04_gates.mjs .` 退出码 `0`（含新的单权威 `BoolExp -> MatchExp` 机检守护）；`moon info --target native ./src` 与 `moon info --target js ./src` 零 `.mbti` 分歧。
  3. 交验前留存 `D-C7-01` 先红后绿、结构门禁负向注入与生产代码坏真值自查日志至 `docs/axiom-computations-full/evidence/cycle-8/`；将设计文档中 `M-01` 标为 **`待审`**；提交检查点并推送至 `origin axiom-computations-full`；覆盖填写本文末尾「工作者提案」并在 `retro.md` 追加记录。
- **下一圈可二元判定的预期**：
  1. **缺陷闭合与结构性收口预期 1**：`D-C7-01`（嵌套关系路径与混合谓词上的 `NotIn`/`Contains`/`StartsWith`/`EndsWith` 在 SQLite & 真实 PG × `native` & `js` 与 SQL/全新库全量重算 100% 一致，且 `Gt(Null)` 不抛 `InvalidQuery`；`src/computations/` 消除重复 `@core.MatchOp -> @storage.MatchExp` 翻译副本并受 `check_q04_gates.mjs` 机检守护）全部通过；`Q04-C1-A1..A4` `4/4 pass`、`unknownCount == 0`、`M-01` 标为 `待审`。
  2. **全量门禁预期 2**：完整 `bash scripts/ci.sh`、`check_q04_gates.mjs .`（`writeBoundary.violations == []`、`orphanDbsForWorktree == []`）与 `moon info --target native/js` 零 `.mbti` 跨端分歧全部退出码 `0`。
- **预计投入**：工作者第 2 次续用修复 1 步预计活动墙钟 `5–8 min`；验收者 1 圈（`M-01` 待审完整干净克隆复验）预计活动墙钟 `6–8 min`。

## 门禁

- **当前应红（本步修复前可复现，修复后应绿）**：
  - 独立对抗探针 `D-C7-01`（嵌套关系路径及混合谓词上的 `NotIn`/`Contains`/`StartsWith`/`EndsWith` 聚合，SQLite & PG × `native` & `js`）
  - `node docs/axiom-computations-full/reference/check_q04_contracts.mjs . --contract 1`（`Q04-C1-T1/R1/D1` 属 `M-02`，整条契约退出码仍非 0；`Q04-C1-A1..A4` 须 `4/4 pass`）
- **本步完成应绿（`M-01` 标 `待审` 必跑全量）**：
  - `bash scripts/ci.sh`（退出码 `0`）
  - `node docs/axiom-computations-full/reference/check_q04_gates.mjs .`（退出码 `0`）
  - `moon fmt --check ./src`、`moon check --deny-warn --target native/js ./src`、`moon info --target native/js` 零分歧
- **不得退化**：
  - `D-C1-01`、`D-C1-02`、`D-C2-01`、`D-C4-01`、`D-C6-01`、`D-C6-02` 既有全部回归与 `Q04-C1-A1..A4` 全部场景，以及全仓其它子包（含 `src/activity`）测试保持 `failed == 0`
  - 独占写边界（仅 `src/computations/**` 与 `docs/axiom-computations-full/**`）与 `axiom_test_<wt_hash>_*` 零孤儿库

## 工作者提案

- **目标步与状态**：`M-01 Step 1.2`（第 2 次续用，Cycle 8）已完成 `D-C7-01` 结构性闭合与全量回归验证，设计文档 §6 表中 `M-01` 已重新标为 **`待审`**（不标 `已完成`，未触碰状态头）。
- **核心改动与结构性收口（代码提交 `3c11b59`）**：
  1. **结构性闭合 `D-C7-01`（单一权威 `BoolExp -> @storage.MatchExp` 委托，[expr_eval.mbt](file:///Users/camus/Work/fluxionlab/axiom-computations-full/src/computations/expr_eval.mbt#L618-L651)）**：
     - 彻底删除 Q-01 遗留的 90 行手工翻译副本 `compile_atom_to_match_exp` 及 `compile_bool_exp_to_match_exp` 中的分支与手拼 `RelationMatch` 循环；
     - 保留精简的 `bool_exp_has_null_order_cmp` 安全拦截（仅对 `Gt`/`Gte`/`Lt`/`Lte(Null)` 返回 `None` 以防 SQL 编译器抛 `StorageError::InvalidQuery`），其余全部统一委托上游唯一权威 `pub fn @storage.bool_exp_to_match_exp(exp)`，全量覆盖全部 13 个 `@core.MatchOp` 算子（含 `NotIn`、`Contains`、`StartsWith`、`EndsWith`）与多跳关系路径（`ManyToOne`、`OneToMany`、`ManyToMany`）。
  2. **同步加固 `JoinTableLink` 嵌套原子在 `Not(...)` 下的 SQL 3VL（[agg_common.mbt](file:///Users/camus/Work/fluxionlab/axiom-computations-full/src/computations/agg_common.mbt#L1335-L1436)）**：
     - `collect_bool_exp_atoms` 追踪 `under_not` 上下文；当 `JoinTableLink` 嵌套目标原子位于 `Not(...)` 之下时，`precompute_join_nested_atoms` 补跑单次批量 `IN` 的 `Not(sql_atom)` 查询以区分 `TriBool::False` 与 `TriBool::Unknown`（对无 `Not` 的过滤零额外 SQL），确保 `Not(target.vendor.tier = 'blocked')` 在空外键/空字段及 `Not(target.vendor.tier IN ['blocked', NULL])` 下严格对齐 SQL 3VL。
  3. **机检结构门禁守护与 Cycle 7 备忘收紧（[check_q04_gates.mjs](file:///Users/camus/Work/fluxionlab/axiom-computations-full/docs/axiom-computations-full/reference/check_q04_gates.mjs#L714-L876)）**：
     - 新增 `SINGLE_BOOL_EXP_MATCH_COMPILER` 规则，跨 `src/computations/*.mbt` 全部生产文件机检：（a）必须存在 `@storage.bool_exp_to_match_exp(` 委托调用；（b）严禁手工构造任意谓词类 `@storage.MatchExp::` 变体（`Ne`/`Gt`/`Gte`/`Lt`/`Lte`/`IsNull`/`IsNotNull`/`NotIn`/`Like`/`NotLike`/`Contains`/`StartsWith`/`EndsWith`/`Between`/`FieldRef`/`RelationMatch`/`RelationLinkMatch`/`CustomOp`）；（c）严禁任意顶层函数（不限文件名/函数名）返回 `MatchExp` 却直构 `MatchExp::`，或同时匹配 `@core.MatchOp::` 与构造 `@storage.MatchExp::`；
     - 顺手按 Cycle 7 备忘收紧 `SINGLE_INLINE_FK_HOST_PLANNER` 与 `SINGLE_INLINE_FK_HOST_EXECUTION`（不再依赖 `plan_`/`incremental|delta` 命名白名单），同步拦截 `EXP-C7-6` 与 `EXP-C7-7` 变体。
  4. **双库双后端 `D-C7-01` 回归与预言机对账（[bool_agg_contract_test.mbt](file:///Users/camus/Work/fluxionlab/axiom-computations-full/src/computations/bool_agg_contract_test.mbt#L5034-L6425)）**：
     - 新增 `[Q04-C1-A4] D-C7-01` SQLite + 真实 PG 回归套件，覆盖全部 6 个聚合算子 × 全部 4 种绑定（`Unbound`/`InlineFkChild`/`InlineFkHost`/`JoinTableLink`）及 `OneToMany`（`orders.note Contains`）/ 2-hop `ManyToMany`+`ManyToOne`（`tags.vendor.name EndsWith`），覆盖 `NotIn`（非空 / `[]` / `[..., Null]` 3VL）、`Contains`（`%`/`_`/`\` 字面转义 + 大小写敏感 `"VIP"` vs `"vip"`）、`StartsWith`、`EndsWith`、混合 `And`/`Or`/`Not`、`JoinTableLink` `Not(...)` 3VL 及 `Gt/Gte/Lt/Lte(Null)` 安全不抛 `InvalidQuery`；对端更新/局部更新/外键改绑/删除后双向对账权威 `ERStorage::find(..., match_exp=@storage.bool_exp_to_match_exp(...))` 与独立全新库全量重算 `oracle`。
- **关键自查与全量验证结果**：
  - **先红后绿**（`evidence/cycle-8/repro_d_c7_01_red_green.log`）：修复前 `D-C7-01` 在 SQLite & PG × `native` & `js` 四组合稳定失败（`Some(Int(0)) != Some(Int(2))`）；修复后 `bool_agg_contract_test.mbt` `12/12`、`src/computations` `42/42` 双端全绿。
  - **隔离 `/tmp` 结构门禁负向注入与生产坏真值对照**（`evidence/cycle-8/bad_truth_and_structural_gate_c8.log`）：
    - `S-C8-CLEAN` `exit=0`；`S-C8-NEG-1..3`（在 `expr_eval.mbt` 恢复手工开关、新建 `shadow_match_compiler.mbt`、移除 `@storage.bool_exp_to_match_exp` 委托）均 `exit=1` 触发 `SINGLE_BOOL_EXP_MATCH_COMPILER`；`S-C8-NEG-4/5`（`EXP-C7-6/7`）分别触发 `SINGLE_INLINE_FK_HOST_PLANNER` 与 `SINGLE_INLINE_FK_HOST_EXECUTION`；
    - 生产代码坏真值 `BAD-TRUTH-C8-1`（退回 `Contains`/`NotIn -> None`）、`BAD-TRUTH-C8-2`（移除 `bool_exp_has_null_order_cmp` 触发 `InvalidQuery`）、`BAD-TRUTH-C8-3`（移除 `JoinTableLink` `under_not` 3VL）在 SQLite & PG × `native` & `js` 均稳定失败；恢复干净树后 `12/12` 双端全绿。
  - **`M-01` 契约矩阵**（`evidence/cycle-8/contracts_c1_c8.json`）：`Q04-C1-A1..A4` **`4/4 pass`**（`nativeOk == jsOk`: `6, 6, 6, 12`；`native 42/42`、`js 42/42`；`q04ContractCellsPassing = 4/18`、`unknownCount = 0`、`gatesExit = 0`）。
  - **门禁与 `.mbti` 跨端零漂移**（`evidence/cycle-8/gates_c8.json`、`evidence/cycle-8/ci_and_checks_c8.log`）：`check_q04_gates.mjs .` `9/9 pass`（`exit 0`、`writeBoundary.violations = []`、`pgIsolation.orphanDbsForWorktree = []`、`totalAxiomTestDbs = 0`）；`moon info --target native/js` 零 `.mbti` 分歧（`MBTI_NATIVE_VS_JS_DIFF_EXIT=0`）。
  - **完整全仓 CI**（`evidence/cycle-8/ci_and_checks_c8.log`）：`bash scripts/ci.sh` 退出码 `0`（`moon fmt --check`、`moon info`、`moon check --deny-warn` 双端、`wasm-gc 10/10`、`native 168/168`、`js 168/168` 全绿）。
- **风险与写边界自查**：独占写边界严格受限于 `src/computations/**` 与 `docs/axiom-computations-full/**`；无残余 `axiom_test_*` 孤儿库；未触碰宿主机 `5432`。请求 Cycle 8 独立验收者在干净克隆上复验 `D-C7-01` 与 `M-01` 待审全部门禁。
