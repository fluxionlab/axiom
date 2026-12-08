# 验收记录：axiom-erstorage-views-and-fuzz

> Cycle 9 独立验收完成（验收提交：`f5c7b02`，结论：**`已完成`**；干净克隆 `/tmp/axiom-accept-c9` 全量终态复验通过：`check_q03_contracts.mjs --contract all` 退出码 `0`（`18/18` 全部等量通过：Contract 1 `6/6`、Contract 2 `6/6`、Contract 3 `6/6`，`unknownCount = 0`，`native 113/113 (19.61s)`、`js 113/113 (15.89s)`，`gatesExit = 0`）、`check_q03_contracts.mjs --contract 3 --pkg src/storage --fuzz-seeds 150` 退出码 `0`（`Q03-C3-Z1..Z6` `6/6`，`native 42/42 (78.06s)`、`js 42/42 (60.81s)`，`0` 失败，`0` 孤儿库）、`bash scripts/ci.sh` 退出码 `0`（`wasm-gc 10/10`、`native 113/113`、`js 113/113`、`0` 警告、`0` `.mbti` 漂移）、`check_q03_gates.mjs` `7/7`（`0` 架构/Perceus/全局状态违例、`0` `axiom_test_*` 孤儿库）、`moon info --target native` vs `--target js` 全 6 包零 `.mbti` 分歧、`psql` 终态核验 `axiom_test_% = 0`，以及 2 组独立生产代码坏真值注入（Probe A 仅移除 `MatchExp::Between` PG `COLLATE "C"` -> `native`/`js` `seed=31 step=34 query=match#1` exit 2；Probe B 仅丢弃 PG `FilteredEntity` enter `Create` 事件 -> `native`/`js` `seed=1 step=18 op=update(DfE0#rec_5)` exit 2）均精准捕获；零阻塞缺陷；`M-03` 标为 **`已完成`**，`R-06` 标为 **`已退休`**；最终状态：`status: 已完成`、`cycle: 9/8`、`milestones: 3/3`、`risks: 6/6`、`progress: 0, 2, 6, 9, 9, 12, 12, 12, 16, 18`、`next-step: 已完成`）。

## 未闭合缺陷

无（Cycle 9 干净克隆全量终态复验与对抗审查零阻塞实现缺陷，全部里程碑 `M-01..M-03` 均无未闭合缺陷）。

## 根因与范围

- **上一圈预期核对（Cycle 9 / `M-03 Step 3.2` 待审终验）**：
  1. 干净克隆上 `check_q03_contracts.mjs . --contract all` 退出码 `0`（`18/18` 全部等量通过，`q03ContractCellsPassing` 由 `16` 升至 `18`，`unknownCount = 0`，`gatesExit = 0`）：**命中**（干净克隆 `f5c7b02` 实测 `18/18`，Contract 1 `6/6`、Contract 2 `6/6`、Contract 3 `6/6`，`unknownCount = 0`，`native 113/113 (19.61s)`、`js 113/113 (15.89s)`，`gatesExit = 0`）。
  2. 干净克隆上 `AXIOM_FUZZ_SEEDS=150` 扩展种子运行全部三大模糊测试套件（`match_semantics_fuzz`、`write_path_structural_fuzz`、`driver_differential_fuzz`）在 `--target native` 与 `--target js`（SQLite + 真实 PG）全部 `0` 失败，`bash scripts/ci.sh`、`check_q03_gates.mjs .`、`src/core` `wasm-gc` 与 `moon info --target native/js` 全绿（`0` 警告、`0` `.mbti` 跨后端分歧、`0` Perceus/架构违例、`0` `axiom_test_*` 孤儿库）：**命中**（干净克隆 `f5c7b02` 实测 `check_q03_contracts.mjs --contract 3 --pkg src/storage --fuzz-seeds 150` 退出码 `0`：`Q03-C3-Z1..Z6` `6/6`，`native 42/42 (78.06s)`、`js 42/42 (60.81s)`，`0` 失败；`ci.sh` exit 0：`wasm-gc 10/10`、`native 113/113`、`js 113/113`；`check_q03_gates.mjs` `passedCount=7, failedCount=0, unknownCount=0, orphanDbsForWorktree=[], totalAxiomTestDbs=0`；`MBTI_NATIVE_DIFF=0`、`MBTI_JS_DIFF=0`；`psql` 终态查验 `axiom_test_%` 为 `0`）。
  3. 留下检查点 Git 提交、`evidence/cycle-9/` 实测证据（含生产代码坏真值对照日志与全三套件 150 种子日志）及「工作者提案」，且 `M-03` 标为 `待审`，独立对抗审查零阻塞缺陷：**命中**（提交 `f5c7b02`、`evidence/cycle-9/{ci.log,gates.json,contracts_all.json,fuzz_150_seeds.log,bad_truth_controls.log,mbti_parity.log,pg_orphan_check.log}` 与「工作者提案」完整；`M-03` 已标 `待审`；独立对抗审查零阻塞缺陷）。
  - **投入核对**：工作者预计 22–30 分钟、实测约 20 分钟且全部预期命中；独立验收者预计 8–11 分钟、实测约 6.5 分钟（含干净克隆全量 CI、`18/18` 契约、150 种子全三套件双后端压测与 2 组独立生产代码坏真值注入）。
- **根因修复与范围核查**：
  - 核查提交 `f5c7b02` 中针对 `driver_differential_fuzz` 首跑暴露的 PostgreSQL `en_US.utf8` 与 SQLite `BINARY` 文本排序/范围比较差异的 SQL 编译器根因修复（`src/storage/sql_compiler.mbt`、`src/storage/filtered_views.mbt`、`src/storage/er_storage.mbt`）：仅在 `self.dialect == @driver.Dialect::Postgres && col.logical_kind == ColumnLogicalKind::Text`（及 PG `id` 文本决胜键）上附加 `COLLATE "C"`，覆盖 `Gt`/`Gte`/`Lt`/`Lte`/`Between`/`FieldRef` 范围比较（含 `FilteredRelation` 关系 `FieldRef`）、`compile_order_by_sql` 与对称 `UNION ALL` 水合外层 `ORDER BY`，零 `.mbti` 公共接口变更，未误加于非文本列。
  - 核查全任务提交范围 `4a46385..f5c7b02`（38 个文件）：全部位于 `src/` 内（`core`、`driver`、`storage`、`runtime`、`computations` 与根包端到端测试），严守单向 DAG 与范围边界，零外部只读仓库修改、零付费 API 调用、零宿主机 `5432` 或 `iris-wt-*` 触碰。
- **独立对抗性审查与生产坏真值验证**：
  - 逐段审计 `src/storage/driver_differential_fuzz_test.mbt`（3810 行）：确认使用确定性 `mulberry32` 覆盖全关系基数/自引用/自对称/reliance/`InlineForeignKey`/`JoinTable`/`Filtered*`/`Merged*`；显式偏移 PG 序列（`50000 + seed * 100`）强制非平凡逻辑 ID 双射；34 步随机操作（含 2 跳嵌套创建、改绑/解绑、对称反向边防重与删边、关系属性更新、级联删除与 10 类 fail-fast 守卫）逐操作对账错误分类、回滚后零事件与快照不变性、经 ID 双射归一的事件多重集及全表全视图全字段快照；期中与期末对账 3VL `MatchExp`、`NULLS` 多列排序、大小写敏感 `LIKE`、2 跳 `AttributeQuery::Tree` 水合与 `find_relations`/`find_relation_by_id`；常驻 `[Q03-C3-Z6]` 覆盖 5 类注入故障。
  - **独立生产代码坏真值注入（干净克隆 `/tmp/axiom-accept-c9`）**：
    - Probe A（仅移除 `src/storage/sql_compiler.mbt` `MatchExp::Between` 的 PG `COLLATE "C"`，保留 `OrderBy` 与其余比较完好）：`driver_differential_fuzz` 在 `native` 与 `js` 均于 `seed=31 step=34 query=match#1`（`root=DfE0 exp=label BETWEEN "A" AND "b"`）立即失败退出码 `2`；
    - Probe B（仅在 PG 上跳过 `src/storage/filtered_views.mbt` `FilteredEntity` enter `Create` 事件）：`driver_differential_fuzz` 在 `native` 与 `js` 均于 `seed=1 step=18 op=update(DfE0#rec_5)`（`[event-group-size] group 'Create|DfHighE0' diverges: SQLite=1 vs PG=0`）立即失败退出码 `2`。
- **终态核验与里程碑判定**：
  - 全部 3 条核心目标契约（`18/18`，`unknownCount = 0`）、全部编号要求（`REQ-01..REQ-11`，无取舍降级）、全部 6 条风险（`R-01..R-06` 已退休）、全部 3 个里程碑（`M-01..M-03` 已完成）与项目基础检查（`ci.sh`、`check_q03_gates.mjs`、`.mbti` 跨后端零分歧、150 种子压测、`axiom_test_% = 0`）均 100% 通过。
  - 判定结论：**`已完成`**。

## 下一步要达成的结果

- **任务已达到终态 `已完成`**，无待执行实现步。
- 请主 agent 按「运行记录」补充任务终止总结、提交并推送终态归档记录至 `origin main`，向用户报告后按任务特定说明第 1 条执行队列接力。

## 门禁

- **当前应红**：无（全部 18/18 契约单元、全部 3 个里程碑与全部 6 条风险已闭合）。
- **最终全部已绿（干净克隆 `f5c7b02` 独立实测）**：
  - `bash scripts/ci.sh`（exit 0：`wasm-gc 10/10`、`native 113/113`、`js 113/113`、`0` 警告、`0` `.mbti` 漂移）
  - `node docs/axiom-erstorage-views-and-fuzz/reference/check_q03_gates.mjs <clean-clone>`（exit 0：`7/7`、`0` 违例、`0` 未知、`0` 孤儿库）
  - `node docs/axiom-erstorage-views-and-fuzz/reference/check_q03_contracts.mjs <clean-clone> --contract all`（exit 0：`18/18`、`unknownCount = 0`、`gatesExit = 0`）
  - `node docs/axiom-erstorage-views-and-fuzz/reference/check_q03_contracts.mjs <clean-clone> --contract 3 --pkg src/storage --fuzz-seeds 150`（exit 0：`6/6`、`native 42/42 (78.06s)`、`js 42/42 (60.81s)`、`gatesExit = 0`）
  - `moon info --target native ./src` vs `moon info --target js ./src`（全 6 包零 `.mbti` 分歧）
  - `psql` 查验 `127.0.0.1:55439/axiom_default` 中 `axiom_test_%` 为 `0`

## 工作者提案

（任务已终态 `已完成`，本段保留为空。）
