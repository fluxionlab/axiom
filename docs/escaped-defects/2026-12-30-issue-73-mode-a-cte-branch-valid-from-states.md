# Mode A `CrossTableWarSiblingCte` 在命中的 `Branch` 分支未写状态列时仍误触发 `valid_from_states` 违规

```escaped-defect
issue: #73
tier: full
mechanism: sql-pushdown
module: engine, sql_compiler
lanes: contract, pg
status: closed
fix-commit: ed174d172340efdfbb18cfa35cd371706da10bcf
```

同机制既有条目：`grep -l 'mechanism: sql-pushdown' docs/escaped-defects/*.md` 命中 4 条（`2026-12-23-foreign-key-hosts-taken-from-other-inputs.md`、`2026-12-25-a-long-condition-ends-the-process.md`、`2026-12-30-issue-64-json-object-ifelse-3vl-witness.md`、`2026-12-30-issue-66-unary-not-branch-aware-witness.md`），将在 PR 描述中点出。

## Escaped defect

- 症状：
  在跨表 `WAR` 互读互写循环编译到 Mode A `CrossTableWarSiblingCte` 时，若目标实体上的 `NamedTransition` 声明了 `valid_from_states`（如 `Some(["open"])`）且 `body` 包含条件分支 `TransitionStmt::Branch(cond, then_branch, else_branch)`，其中只有部分分支写入 `StateRole` 列（如 `then_branch` 写 `status = "closed"`，而 `else_branch` 只写非状态列 `note`）：
  当某行当前 `status = "draft"`（不在 `valid_from_states` 中）且 `cond` 求值为 `FALSE` 或 `NULL`（走不写状态列的 `else_branch`）时，Mode A 仍以 `EngineError::SafetyViolation(kind="VALID_FROM_STATES_VIOLATION")` 误拒绝并回滚整笔事务；而 Mode D 参考实现（`src/engine/fold.mbt:1172-1220`）因 `writes_state == false` 正常提交对 `note` 的更新。
- 证据（测试输出 / SQL 与参数 / 数据库行 / plan / 错误值）：
  - 在基线 `f9feea05` 上运行 `bash scripts/escape-proof.sh engine f9feea05 'issue_73*'`（以及 `--target js`）：
    3 个 PG 18.7 回归用例全部以 `SafetyViolation(VALID_FROM_STATES_VIOLATION: Mode A cross-table WAR transition violated valid_from_states on row a1)` 失败。
  - 修复前 `compile_war_sibling_cte_op`（`src/sql_compiler/dml_sql.mbt:1259-1274`）对所有被 `upd_{m_idx}` 更新的行无条件生成 `SELECT '_vf_viol' AS _entity, u._row_id, 0::bigint AS _new_ver FROM upd_{m_idx} AS u WHERE (u._old_{col_idx} IS NULL OR u._old_{col_idx} NOT IN (...))`，未判断该行命中的 `Branch` 臂是否实际写入了 `StateRole` 列。
- 层：`engine`（`src/engine/dispatch.mbt` 的 `try_compile_war_sibling_cte_layer` + `collect_stmt_state_write_preds`）与 `sql_compiler`（`src/sql_compiler/dml_sql.mbt` 的 `compile_war_sibling_cte_op`）。
- 根因（机制，而不是看得见的失败）：
  commit `9e85a7f8` 将 `valid_from_states` 下推到 Mode A `CrossTableWarSiblingCte` 时，在 `try_compile_war_sibling_cte_layer` 中直接把 `(ent_idx, ci, vfs)` 压入 `valid_from_checks`，在 `compile_war_sibling_cte_op` 中仅用 `upd_{m_idx}` 的 `RETURNING` 行集与 `u._old_{col_idx} NOT IN (...)` 判定违规，遗漏了 Mode D `apply_validated_effect` 中 `!is_birth_write && writes_state` 的分支条件守卫。
  同时，在 PostgreSQL 18 `UPDATE ... AS t ... RETURNING` 中，裸 `t."col"` 指向更新后的 `NEW` 行而非语句起点 `s0` 的 `OLD` 行；因此守卫谓词必须以 `table_alias="OLD"`（含 `build_same_row_scalar_subst_map(..., table_alias="OLD")`）结构化编译并在 `upd_{m_idx}` 的 `RETURNING` 中投影为 `((<old_writes_state_pred>) IS TRUE) AS _vf_req_<i>`，再由外层 `_vf_viol` 查询使用 `WHERE u._vf_req_<i> AND (u._old_{col_idx} IS NULL OR u._old_{col_idx} NOT IN (...))` 检查；同时不能使用 `OLD.status IS DISTINCT FROM NEW.status` 近似替代（因为同态写入如 `draft -> draft` 在 Mode D 中 `writes_state == true` 同样必须触发 `VALID_FROM_STATES_VIOLATION`）。
- 最近的现有测试（路径）：
  - `src/engine/phase4_s11_r3_a06_pg_test.mbt`（`r3_a06_pg_mode_a`）
- 逃逸证明（escape-proof 命令与结果）：
  - `bash scripts/escape-proof.sh engine f9feea05 'r3_a06_pg_mode_a*'` → `Total tests: 1, passed: 1, failed: 0. ESCAPE-PROOF: green`
- 逃逸类别与子类：B2 缺实例（既有 `r3_a06_pg_mode_a` 仅覆盖无条件 `Patch` 写入 `StateRole` 列，未覆盖 `TransitionStmt::Branch` 中部分臂不写状态列、嵌套 `Branch`、条件列被同语句改写、`EntityCol` 兄弟表条件及同态写入等场景）。
- 类别依据：`r3_a06_pg_mode_a` 在 `tr_vf_a` 中仅使用扁平 `Patch([patch_state(...), patch_set(...)])`，未能暴露 `CrossTableWarSiblingCte` 将 `valid_from_checks` 无条件作用于 `upd_{m_idx}` 全部更新行的问题；且其余执行路径（Mode B/C/D）中 Mode B（`dispatch.mbt:3645`）与 Mode C（`set_pushdown.mbt:4842,5441`）在 `valid_from_states is Some(_)` 时显式回退到 Mode D，仅 Mode A 实现了 SQL 下推 `valid_from_checks`（无第二写者）。
- 要补的覆盖（层、推导方法、目标文件）：
  - `src/sql_compiler/issue_73_mode_a_branch_state_sql_test.mbt`（`issue_73_sql`，native / js / wasm-gc）：校验 `compile_war_sibling_cte_op` 在传入 `valid_from_check_guards` 时按成员在 `RETURNING` 投影 `_vf_req_<i>` 并在 `_vf_viol` 中用 `u._vf_req_<i> AND ...` 守卫，且省略 `valid_from_check_guards` 时保持向后兼容。
  - `src/engine/issue_73_mode_a_branch_state_pg_test.mbt`（`issue_73_mode_a_*`，PG 18.7 native + js）：覆盖参数条件 `FALSE` / `NULL`（3VL）走不写状态列分支、非法源态走写状态列分支原子回滚双表、合法源态提交、嵌套 `Branch` 写不同目标态、条件读目标列且同 `then` 臂改写该列（验证 `OLD."flag"`）、条件读兄弟 WAR 表 `EntityCol` 且兄弟 CTE 同语句翻转该列（验证 `s0` 快照一致）、同态写入 `draft -> draft`、`else`-only 写状态列、组合 `from_states` + `valid_from_states`，以及 Mode A 与 Mode D 差分对账。
- 类别普查（修复后；全执行模式 `valid_from_states` × `TransitionStmt` 普查）：

  | 执行模式 / 路径 | `valid_from_states` 处理机制 | 条件 `Branch`（含 `FALSE`/`NULL`/嵌套/同态写/改写条件列）一致性 | 状态 |
  |---|---|---|---|
  | Mode A (`CrossTableWarSiblingCte`, `dispatch.mbt` + `dml_sql.mbt`) | `collect_stmt_state_write_preds(table_alias="OLD")` 生成每检查 `_vf_req_<i>` 并在 `_vf_viol` 用 `u._vf_req_<i> AND (...)` 守卫；无任何写状态臂时不发射检查 | 与 Mode D `writes_state` 语义逐臂完全一致，保持单 SQL 往返 | covered |
  | Mode B (`MixedFoldSetSinglePublish`, `dispatch.mbt:3645`) | `sd.valid_from_states is Some(_)` 回退 Mode D | 委托单一真源 Mode D `fold.mbt` | covered |
  | Mode C (`SetDeleteWithChange` / `SetUpdateWithChange`, `set_pushdown.mbt:4842,5441`) | `d.valid_from_states is Some(_)` 回退 Mode D | 委托单一真源 Mode D `fold.mbt` | covered |
  | Mode D (`fold.mbt:1172-1220`) | 先求值 `eval_stmt_checked` 得 `ops`，仅当 `!is_birth_write && writes_state` 时校验 `valid_from_states` | 参考真源 | covered |

- red-first 证明（修复后；命令与结果）：
  - `bash scripts/escape-proof.sh engine f9feea05 'issue_73*'` → `Total tests: 3, passed: 0, failed: 3. ESCAPE-PROOF: red [test-failure]`
  - `bash scripts/escape-proof.sh --target js engine f9feea05 'issue_73*'` → `Total tests: 3, passed: 0, failed: 3. ESCAPE-PROOF: red [test-failure]`
  - `bash scripts/escape-proof.sh engine HEAD 'issue_73*'` → `Total tests: 3, passed: 3, failed: 0. ESCAPE-PROOF: green`
  - `bash scripts/escape-proof.sh --target js engine HEAD 'issue_73*'` → `Total tests: 3, passed: 3, failed: 0. ESCAPE-PROOF: green`
  - `bash scripts/escape-proof.sh sql_compiler HEAD 'issue_73*'` → `Total tests: 1, passed: 1, failed: 0. ESCAPE-PROOF: green`
  - `bash scripts/escape-proof.sh --target js sql_compiler HEAD 'issue_73*'` → `Total tests: 1, passed: 1, failed: 0. ESCAPE-PROOF: green`
  - `bash scripts/escape-proof.sh --target wasm-gc sql_compiler HEAD 'issue_73*'` → `Total tests: 1, passed: 1, failed: 0. ESCAPE-PROOF: green`
- 最小 schema 复现（下游报告时必填）：不适用（Round-4 内部对抗审计发现）。
- 依赖缺陷（仅 C2）：不适用。
