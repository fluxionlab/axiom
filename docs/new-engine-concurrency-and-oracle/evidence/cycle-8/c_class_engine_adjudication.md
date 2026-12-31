# M-03-S2 C 类引擎既有测试断言裁定台账（cycle-8）

> 目的：登记步骤 2（`M-03-S2`）移除 `D-11` 临时护栏、真实启用 `READ COMMITTED` + 冲突组门锁 `_Gate_Group_<gid>` + `Unified Ordered Pre-Lock Phase` + `D-12`（`has_cross_table_war_cycle` 冲突组 Fail-Closed `Serializable`）后，既有引擎测试中因旧行为（步骤 1 `D-11` 强制 `Serializable` + `_Gate_Scc_`）变化而需逐条裁定的 3 处断言变更；**零项**涉及静默放松语义或删除不变量，全部 32 条 `c=6`/`c=7` 锁定 C 类断言保持零改动。

## 1. 既有测试断言逐条裁定表（共 3 项）

| # | 文件与行号 | 测试名 | 原断言 | 裁定后断言 | 根因与语义核证 |
|---|---|---|---|---|---|
| 1 | `src/engine/def_c23_regression_test.mbt:480-486` | `def_c23_01: unified Mode D and Mode C (is_birth=true/false) cross-table ...` | `assert_eq(snap_prom.sql_count, 3)`（旧路径：`_Gate_Scc_` + Mode C SetUpdate+IVM + `SET CONSTRAINTS ALL IMMEDIATE`） | `assert_eq(snap_prom.sql_count, 5)`（仍保持 $O(1)$ 与 0 `MAX("_version")`） | `promote_booking` 在步骤 1 已归入 `ReadCommitted` + `Shared(g)` + `ChildFkReverseLookup(c23_cu_book -> slot_id)` + `OrderedLateralLock(c23_cu_slot)`。移除 `D-11` 后，事务按 `D-07.3` 执行 5 条常数 SQL：`LOCK "_Gate_Group_*" SHARE`、`ChildFkReverseLookup`、`OrderedLateralLock`、单条 Mode C SetUpdate+IVM、`SET CONSTRAINTS ALL IMMEDIATE`；原测试核心不变量「零额外 `MAX("_version")` 查询 + $O(1)$ SQL 条数」完整保留。 |
| 2 | `src/engine/phase3_f06_f07_pg_test.mbt:1404-1406` | `phase3_f07_pg: MatchKeyOrBorn concurrent 23505 auto-retry convergence ...` | `assert_true(total_ser_retries > 0)`（旧路径：`hit_ser` 走无门锁 `Serializable`，8 并发 `MatchKeyOrBorn` 必撞 `40001`/`23505` 重试） | `assert_eq(total_ser_retries, 0)` | `hit_ser` 包含 `MatchKeyOrBorn`，步骤 1 `D-07.2` 赋予 `GroupGateMode::Exclusive(g)`。移除 `D-11` 后，`hit_ser` 在快照前先持 `_Gate_Group_<g> EXCLUSIVE`，8 并发按序串行收敛为 `cnt == 3` 且零 `23505`/`40001` 重试（性能与收敛语义均严格优于旧行为）；同测试 B 组单表无门锁 `MatchKeyOrBorn` 仍继续验证真实并发 `23505` 自动重试收敛。 |
| 3 | `src/engine/hardening_c06_c07_test.mbt:2098-2119` | `hardening_c06_c07_all_5_derived_personal_kinds_kp_nat_key_unique_vec` | 断言 `bump_un` 的 `executed_op_tags()` 既不含 `AdvisoryFairnessGateTag` 也不含 `TableGateLockTag` | 断言 `bump_un_ip.required_erasure_gates.length() == 0`、`required_scc_gates.length() == 0`，且 `executed_op_tags()` 不含 `AdvisoryFairnessGateTag` | 原测试验证「与 `SubjectErasurePlan` 无关的 `bump_un` 不承担任何擦除门锁开销」。该测试 schema 中 `bump_un` 与 `mk_un`（root `Birth`）同属一个 `ReadCommitted` 冲突组，因此 `bump_un` 合理持有自身冲突组的 `_Gate_Group_<g> SHARE`（发出 `TableGateLockTag`），与 `SubjectErasurePlan` 零关联；新增的 `required_erasure_gates.length() == 0` 与 `required_scc_gates.length() == 0` 直接精确锁死零擦除/零 SCC 门锁开销。 |

## 2. `D-12` 规划层收口核证（0 项既有 `src/plan/` 或 `src/engine/` 断言被修改）

- **改动位置**：`src/plan/concurrency_plan.mbt`（冲突组内任意交互存在 `lp.has_cross_table_war_cycle == true` 时，该冲突组 Fail-Closed 留在 `Serializable`，记录 `fail_closed_reason = Some("has_cross_table_war_cycle")`），并在 `src/engine/dispatch.mbt` 保留运行期纵深防御 `allow_mode_a_for_isolation(IsolationLevel::ReadCommitted) == false`。
- **影响面普查**：
  - 三条核心竖切（`booking` / `deactivation` / `ledger`，共 30 个交互）并发归类 **0 变化**。
  - 既有 7 个覆盖 Mode A（`CrossTableWarSiblingCte`）的测试（`#73`、`M-02` 100 种子与 500 种子差分 oracle、`m05_s51` 56/56 `PlanOpTag`、`r3_a06`、`def_c48`、`hardening_b01_b05`）**0 改动、全绿**，`M-02` 100 种子 `modeA` 保持 `> 0`。
  - 此前 `c=6`/`c=7` 锁定的 32 条 C 类断言 **0 改动、全绿**。
  - 新增单元测试 `src/plan/m03_s2_war_fail_closed_test.mbt` 与白盒测试 `src/engine/m03_s2_mode_a_rc_guard_wbtest.mbt` 分别锁死规划层 Fail-Closed 与运行期纵深防御。
