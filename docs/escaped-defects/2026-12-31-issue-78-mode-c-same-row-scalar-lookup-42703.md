# Mode C 内联 IVM 放行 `SameRowScalar -> Lookup` 传递依赖导致 PostgreSQL `42703` 列不存在崩溃

```escaped-defect
issue: #78
tier: full
mechanism: incremental-derivation
module: engine
lanes: pg, fuzz
status: closed
fix-commit: 3a6925ff16473c201b6d119a4315e0fe94c0be3c
```

同机制既有条目：`grep -l 'mechanism: incremental-derivation' docs/escaped-defects/*.md` 在新增本批条目前共命中 12 篇既有条目（含新内核条目 `2026-12-30-issue-70-kp-delete-zero-ghost-version.md`），归入 `#78` 增量派生依赖闭包与执行模式回退治理。

## Escaped defect

- 症状：当父实体派生列为 `GroupAggregate`（或 `KeyedProjection`），其聚合/值表达式引用子实体的 `SameRowScalar` 列（如 `eff_amt = Coalesce(amt, 0) + Coalesce(target_bonus, 0)`），而该 `SameRowScalar` 又进一步引用同表上的跨表派生列 `Lookup`（如 `target_bonus = Lookup(target_id -> target.bonus)`）时，若更新子行非外键列 `amt`（或删除子行）且未触碰 `pointer_fk`（`target_id`），引擎误选 Mode C 内联增量 CTE 路径（`compile_merged_host_multi_ivm_delta_cte`），在只投影非派生基础列的 `upd` CTE 别名 `u` 上发出 `u."target_bonus"`，导致 PostgreSQL 18 崩溃报错 `QueryFailed(42703): column u.target_bonus does not exist`。
- 证据（测试输出 / SQL 与参数 / 数据库行 / plan / 错误值）：
  - 在修复前父提交 `f9ab6f9dd959e497c0e492839f299fb9ea408c2a` 的 `src/engine/set_pushdown.mbt:1169-1174` 中，`try_build_set_ivm_ctes_for_entity` 内的局部守卫 `expr_safe_for_set_ivm` 对本表读取列匹配 `None | Some(@ontology.DerivedDef::SameRowScalar(..)) => ()`，仅检查一层而未递归检查 `SameRowScalar` 的 `sub_expr`。
  - 在修复前父提交 `f9ab6f9d` 上以独立最小黑盒探针（同 `m02_s3_02_r05_engine_findings_regression_pg` 第 2 段：`p3_tgt` -> `p3_itm.{target_bonus(Lookup), eff_amt(SameRowScalar)}` -> `p3_par.amt_sum(GroupAggregate)`，执行 `upd_amt`）运行（`native` 与 `js` 一致）：
    `DriverFailure(QueryFailed(42703): column u.target_bonus does not exist)`（exit `2`）。
- 层：`engine`（`src/engine/set_pushdown.mbt` `try_build_set_ivm_ctes_for_entity` -> `expr_safe_for_set_ivm`）。
- 根因（机制，而不是看得见的失败）：Mode C 合并内联增量 CTE 的 `u._old_i` / `u._new_i` 仅包含源表的非派生基础列，编译期展开 `SameRowScalar` 表达式时只对纯基础列传递闭合有效。`expr_safe_for_set_ivm` 仅排除了直接引用的 `Lookup`/`GroupAggregate`/`Extremum`/`KeyedProjection`，却把任意 `SameRowScalar` 无条件放行，漏检了「`GroupAggregate`/`KeyedProjection` -> `SameRowScalar` -> 跨表派生列」的传递依赖；修复（`3a6925ff`）改为在 `expr_safe_for_set_ivm` 中遇到 `Some(@ontology.DerivedDef::SameRowScalar(expr=sub_expr))` 时递归调用 `expr_safe_for_set_ivm(sub_expr)`（由于 Graph 1 经静态无环证明，递归必然终止），遇跨表派生列即返回 `false` 干净回退至 Mode D / 后置刷新。
- 最近的现有测试（路径）：
  - `src/engine/def_c25_regression_test.mbt`（`def_c25_01`：`SameRowScalar -> GroupAggregate`，无 `Lookup`）
  - `src/engine/def_c29_regression_test.mbt`（`def_c29_01`：`Lookup -> SameRowScalar`，无下游 `GroupAggregate`）
- 逃逸证明（escape-proof 命令与结果）：
  - 在修复前父提交 `f9ab6f9d` 独立检出上运行最近既有测试：
    - `moon test --target native ./src/engine -f '*def_c25_01*'` → `Total tests: 1, passed: 1, failed: 0.`（green）
    - `moon test --target native ./src/engine -f '*def_c29_01*'` → `Total tests: 1, passed: 1, failed: 0.`（green）
- 逃逸类别与子类：B1 缺维度。
- 类别依据：既有回归测试分别覆盖了 `Lookup -> SameRowScalar` 与 `SameRowScalar -> GroupAggregate` 两条 2 跳子链，但未组合 3 跳传递派生链 `Lookup -> SameRowScalar -> GroupAggregate` 并在不修改 `pointer_fk` 的 Mode C 更新/删除路径上触发内联 CTE 编译守卫。
- 要补的覆盖（层、推导方法、目标文件）：
  - `src/engine/m02_s3_random_diff_oracle_test.mbt`（`m02_s3_02_r05_engine_findings_regression_pg` 第 2 段及 100/500 种子随机差分生成器，PG 18 `native` + `js`）：显式构造 `reg_tgt -> reg_itm(Lookup -> SameRowScalar) -> reg_par(GroupAggregate)` 并在 `upd_itm_amt_only` 与 `del_itm` 后断言精确 `Decimal` 值，同时由随机差分生成器在多跳派生拓扑下持续与参考裁判对账。
- 类别普查（修复后；`DerivedDef` 全 5 种构造子与 `expr_safe_for_set_ivm` 全部调用点普查）：

  | 维度 / 位置 | 对象 | `expr_safe_for_set_ivm` 判定结果 | 状态 |
  |---|---|---|---|
  | `DerivedDef::SameRowScalar(expr)` | 同表标量派生（直接或任意深度嵌套） | 递归调用 `expr_safe_for_set_ivm(sub_expr)`，仅当传递闭合只依赖基础列时放行 | covered（本次修复，`m02_s3_02` + `def_c25_01`） |
  | `DerivedDef::Lookup` | 同表跨表解引用 | 直接返回 `false`（禁止内联 `u.<col>`，回退 Mode D） | covered（`m02_s3_02`） |
  | `DerivedDef::GroupAggregate` / `Extremum` / `KeyedProjection` | 同表跨表聚合/极值/投影派生 | 直接返回 `false`（禁止内联，回退 Mode D） | covered（`set_pushdown.mbt:1177` `_ => return false`） |
  | 调用点 1：`set_pushdown.mbt:1249-1258` | `GroupAggregate`（`Sum`/`Average`/`WeightedSum`/`filter`） | 全部经过同一 `expr_safe_for_set_ivm` 守卫 | covered（`m02_s3_02` + 随机差分） |
  | 调用点 2：`set_pushdown.mbt:1407-1442` | `KeyedProjection`（`value_expr` / `select_expr` / `filter`） | 全部经过同一 `expr_safe_for_set_ivm` 守卫 | covered（随机差分） |

- red-first 证明（修复后；命令与结果）：
  - 说明：直接运行 `bash scripts/escape-proof.sh engine f9ab6f9d '*m02_s3_02*'` 会因工作树后续提交新增的公开接口覆盖整包测试而报 `ESCAPE-PROOF: red [compile-failure]`，且 `m02_s3_02` 第 1 段先于本缺陷触发 `08P01`。为独立验证本缺陷，在未改动的修复前父提交 `f9ab6f9d` 独立分离检出上运行对应最小黑盒探针（`p3_tgt` / `p3_par` / `p3_itm` `upd_amt`），并在修复提交 `3a6925ff` 与 `HEAD` 验证全绿：
  - 修复前 `f9ab6f9d`（未改动生产代码，`native` 与 `js` 一致）：
    - `probe_item3_same_row_scalar_lookup_42703` → `DriverFailure(QueryFailed(42703): column u.target_bonus does not exist)`（exit `2`，`red [test-failure]`）
  - 修复提交 `3a6925ff`（同一探针，`native` 与 `js` 一致）：`passed: 1, failed: 0`（green）
  - 修复后（`HEAD`）：
    - `bash scripts/escape-proof.sh --target native engine HEAD '*m02_s3_02_r05_engine_findings_regression_pg*'` → `Total tests: 1, passed: 1, failed: 0. ESCAPE-PROOF: green`
    - `bash scripts/escape-proof.sh --target js engine HEAD '*m02_s3_02_r05_engine_findings_regression_pg*'` → `Total tests: 1, passed: 1, failed: 0. ESCAPE-PROOF: green`
- 最小 schema 复现（下游报告时必填）：不适用（`#78` 随机差分裁判 `seed=4 step=24` 捕获）。
- 依赖缺陷（仅 C2）：不适用。
