# 验收记录：axiom-v2-storage-sql-pushdown

> **Cycle 9 验收结论：`已完成`**（最终提交 `a0dd2e6` 干净克隆独立复验与全任务终态核验全部通过：完整 `bash scripts/ci.sh` 一次全绿 `134s`——`moon fmt --check` 通过、`.mbti` native/js 零漂移零分叉、`moon check --deny-warn` 三目标零警告、`wasm-gc 34/34`、`native 348/348`、`js 348/348` 均含默认 40 种子与真实 PG 18.4；扩展 150 种子双后端验证 `AXIOM_FUZZ_SEEDS=150` `src/storage` 在 `native` `57/57` `82s` 与 `js` `57/57` `62s` 一次全绿且 5 组模糊目标均实测打印 `seeds=150`；独立静态审计确认 `src/core`/`src/driver`/`src/storage`/`src/runtime` 全部公共契约在 `src/facade.mbt` / `src/pkg.generated.mbti` 零遗漏；0 阻塞实现缺陷，0 验证缺口；进度量 `fuzz_and_freeze_gates_missing(down)` 归零 `4 -> 0`，**`M-04` 标为 `已完成`**（`milestones: 4/4`、`risks: 8/8`），全部 3 份核心目标契约 `C-01`/`C-02`/`C-03` 与 7 项编号要求 `REQ-01..REQ-07` 终态核验通过，状态头置为 **`status: 已完成`**）。

## 未闭合缺陷

- **当前未闭合阻塞缺陷**：**0 项**（`M-04.1`、`M-04` 与全任务 `M-01..M-04` 终态核验全部一次性通过；累计 `C-01` `10/10`、`C-02` `10/10`、`C-03` `7/7`、`M-04` 4/4 门禁全部闭合，`R-01..R-08` `8/8` 全部退休）。

## 根因与范围

- **Cycle 9 预期核对（`M-04.1` & `M-04` `待审` & 全任务终态核验）**：
  1. 预期 1（三大存储模糊测试 `match_semantics_fuzz_test.mbt`、`write_path_structural_fuzz_test.mbt`、`driver_differential_fuzz_test.mbt` 均完成 v2 维度扩展与坏真值自检，并在干净克隆上以 `AXIOM_FUZZ_SEEDS=150` 于 `native` 与 `js` 双后端零失败通过且日志可观测实际跑满 150 种子）：**命中**（干净克隆 `a0dd2e6` 执行 `AXIOM_FUZZ_SEEDS=150 moon test -v src/storage --target native` `57/57` `82s` 与 `AXIOM_FUZZ_SEEDS=150 NODE_PATH="$PWD/node_modules" moon test -v src/storage --target js` `57/57` `62s` 一次全绿，日志确认 SQLite / PostgreSQL 18.4 / SQLite-vs-PG 全部 5 组模糊入口均精确输出 `seeds=150`；证据：`docs/axiom-v2-storage-sql-pushdown/evidence/cycle-9/acceptance_c9_fuzz150_native.txt`、`docs/axiom-v2-storage-sql-pushdown/evidence/cycle-9/acceptance_c9_fuzz150_js.txt`）。
  2. 预期 2（根包 `src/facade.mbt` 重导出同步完成，干净克隆运行完整 `bash scripts/ci.sh` 一次全绿，`moon fmt --check` 通过、`.mbti` native/js 零漂移零分叉、`moon check --deny-warn` 三目标零警告、全仓全部测试零失败零回归）：**命中**（独立 Python `.mbti` 符号审计确认 `src/core`/`src/driver`/`src/storage`/`src/runtime` 全部公开类型/Trait/错误/函数在 `src/facade.mbt` 与 `src/pkg.generated.mbti` 缺漏数为 `0`，`src/core/pkg.generated.mbti` 相对基线 `34d9019` 零变动；干净克隆 `a0dd2e6` 运行完整 `bash scripts/ci.sh` 一次全绿 `134s`，`wasm-gc 34/34`、`native 348/348`、`js 348/348`，默认 40 种子全跑且 0 警告、`.mbti` 零漂移零分叉；证据：`docs/axiom-v2-storage-sql-pushdown/evidence/cycle-9/acceptance_c9_clean_ci.txt`）。
  3. 预期 3（进度量 `fuzz_and_freeze_gates_missing(down)` 由 `4` 降至 **`0`**，`M-04` 标为 **`已完成`** `milestones: 4/4`、`risks: 8/8`，全部 3 份核心契约与 7 项编号要求最终核验通过，任务状态收敛为 **`已完成`**）：**命中**（独立复算 4 项 `M-04` 门禁全部闭合，`fuzz_and_freeze_gates_missing(down) = 0`，完成全任务终态核验并更新 `status: 已完成`）。
- **对抗性审查与终态核验摘要**：
  - **三大存储模糊测试扩展（`D-10`、`REQ-07`、核心目标 2）**：
    - `src/storage/fuzz_helpers_test.mbt`：`fuzz_seed_count()` 通过 `@driver.get_env("AXIOM_FUZZ_SEEDS")` 默认 `40`、扩展无缝读取整数值（跨 `native`/`js` 生效）；`FuzzSqlSpyDriver`/`FuzzSqlSpyLog` 忠实包装全部驱动/事务 `query`/`execute` 调用并记录 SQL 分类与返回行数；`fuzz_dec_pool()` 覆盖负数、零、微小小数与跨位数（`"-100.000000"`, `"-12.500000"`, `"9.500000"`, `"10.000000"`, `"100.000001"`）。
    - `src/storage/match_semantics_fuzz_test.mbt`：真实构造深度 >= 4 树结构与显式 2 节点环（`users[6] <-> users[7]`），对 `Decimal(18, 6)` 比较/排序、`HierarchyMatch`（`Descendants`/`Ancestors`、`include_self`、`max_depth` 与防环）及 `find_page`（Offset + `COUNT(*) OVER()` + Keyset 全程拼接，由 `FuzzSqlSpyDriver` 强制校验单次 `LIMIT` 下推无全表扫描）与独立参考预言机逐条对账；8 项坏真值故障注入（含 `CorruptDecimalLexicographic`、`CorruptHierarchyIgnoreMaxDepth`、`CorruptHierarchyIgnoreCycle`、`CorruptPaginationTotalCount`、`CorruptPaginationPushdownSpy`）均走真实预言机路径并立即变红。
    - `src/storage/write_path_structural_fuzz_test.mbt`：在 `WpE0`/`WpE2` 上验证 `Decimal(18, 6)` 写读与 `scale == 6`/`balance >= reserved` 持久不变量、`CheckConstraint("avail_ge_zero")` 在 `create`/`update`/`PlanDriven` 盲更新上的精准 `StorageError::CheckConstraintViolation` 分类与零事件原子回滚，以及 `WpE2` 上 `UpdateOldRecordPolicy::PlanDriven` 盲集合 `UPDATE` 的 SQL 拦截计数断言（严格 `SELECT == 0`、`UPDATE == 1`、`old_record == None`）；8 项坏真值故障注入（含 `DegradeBlindUpdateToPreSelect`、`SkipCheckViolationClassification`、`CorruptDecimalCheckInvariant`）全部变红。
    - `src/storage/driver_differential_fuzz_test.mbt`：在严格互不相交的 SQLite / PostgreSQL ID 空间经 `DfIdBijection` 验证 `Decimal(18, 6)` 比较/排序/`atomic_delta` 算术/`aggregate`（`COUNT`/`SUM`/`MIN`/`MAX`）、`CheckConstraint` 违例分类及 `DfE2Tree` 自关联 `HierarchyMatch` 递归 CTE 双库逐字段 parity；8 项坏真值故障注入（含 `CorruptPgDecimalAggregate`、`CorruptPgCheckClassification`、`CorruptPgHierarchyResult`）全部变红。
    - 核查提交 `86fe854`（`seq` 补齐 `nullable=false`，实际加强了 `GuardFailFast` 与 `ORDER BY` 唯一决胜键不变量）与提交 `a0dd2e6`（`v2_hierarchy_retention_audit_test.mbt` 用锁获取/兄弟完成标志与提交前事件消除 PostgreSQL `COMMIT` 后 fiber 调度竞态，保留全部行锁不阻塞兄弟与 `FOR UPDATE` 严格阻塞 `tx2` 至 `COMMIT` 并读取 `touches == 10L` 的核心断言），均属根因修复且零削弱。
  - **门面重导出与 `.mbti` 终态冻结（`REQ-07`）**：
    - `src/facade.mbt` 与 `src/facade_test.mbt` 完整重导出并端到端覆盖全部 `M-01..M-03` 新增公共契约；独立脚本比对 `src/{core,driver,storage,runtime}/pkg.generated.mbti` 与 `src/pkg.generated.mbti` 确认零缺失（`@runtime.NodeId` / `@activity.NodeId` 按既定消歧别名 `ComputationNodeId` / `ActivityNodeId` 导出）；`ci.sh` `[2/6]` 验证全仓 `.mbti` 零漂移、native/js 零分叉。
  - **全任务终态核验（`M-01..M-04`、`C-01..C-03`、`REQ-01..REQ-07`、`R-01..R-08`）**：
    - 核心目标 1 / `C-01`（`REQ-01`、`REQ-02`、`M-01`）：已完成，双库双后端全绿零回归；
    - 核心目标 2 / `C-02`（`REQ-03`、`REQ-04`、`REQ-05`、`M-02` + `M-04`）：已完成，SQL 下推/层级闭包/丰富查询/并发原语与 150 种子三大扩展模糊测试双库双后端全绿；
    - 核心目标 3 / `C-03`（`REQ-06`、`M-03`）：已完成，定长 SHA-256 幂等键、副本路由、遥测流、大载荷卸载、`@secret` 零泄露与 `erase_subject` 原子级联擦除双库双后端全绿；
    - 风险 `R-01..R-08` `8/8` 全部已退休；用户硬预算（付费外部调用 = `0`）未触碰；总计 9 圈完成（提前于估算 `C = 10` 1 圈，零再入 `reentries: 0`）。
- **独立进度量复算（`fuzz_and_freeze_gates_missing(down) = 0`）**：
  - 4 项 `M-04` 门禁（`match_semantics_fuzz`、`write_path_structural_fuzz`、`driver_differential_fuzz`、`facade` + `.mbti` 终态冻结与全仓 `ci.sh` + 150 种子双后端验证）全部实测通过，剩余 `0`。

## 下一步要达成的结果

- **无（任务已完成）**：全部 4 个里程碑（`M-01..M-04`）均已 `已完成`，全部 8 项风险（`R-01..R-08`）均已 `已退休`，全部 3 份核心契约（`C-01..C-03`）、7 项编号要求（`REQ-01..REQ-07`）与干净克隆终态门禁全部通过；交由主 agent 按「运行记录」补充终止总结、向用户报告并执行队列接力条款。

## 门禁

- **当前应红**：无（全部门禁已绿）。
- **终态已绿（Cycle 9 干净克隆 `a0dd2e6` 实测全部通过）**：
  - `bash scripts/ci.sh`（`134s`：`moon fmt --check` 通过、`.mbti` native/js 零漂移零分叉、`moon check --deny-warn` 三目标零警告、`wasm-gc 34/34`、`native 348/348`、`js 348/348`，含默认 40 种子与真实 PG 18.4）
  - `AXIOM_FUZZ_SEEDS=150 moon test -v src/storage --target native`（`82s`：`57/57`，全 5 组模糊目标实测 `seeds=150`）
  - `AXIOM_FUZZ_SEEDS=150 NODE_PATH="$PWD/node_modules" moon test -v src/storage --target js`（`62s`：`57/57`，全 5 组模糊目标实测 `seeds=150`）
- **不得退化**：
  - 全仓 `348` 项 `native`/`js` 测试、`34` 项 `wasm-gc` 测试及冻结的 `src/core/`、`src/driver/`、`src/storage/`、`src/runtime/`、`src/` `pkg.generated.mbti` 接口契约。

## 工作者提案

（任务已于 Cycle 9 终态验收收敛为 `已完成`，无后续工作者提案。）
