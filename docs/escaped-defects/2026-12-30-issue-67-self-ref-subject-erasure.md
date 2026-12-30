# 自引用 `subject_path` 在 `subject_entity` 上导致内部表 PII 泄漏与擦除后 `FOR SHARE` 守卫绕过

```escaped-defect
issue: #67
tier: full
mechanism: admission-policy
module: plan, sql_compiler, engine
lanes: compile, contract, pg
status: closed
fix-commit: 45ebc046f744f02afe7632d3b7ea840cd25afc7f
```

## Escaped defect
- 症状：当主体实体 `User` 自身声明自引用外键 `referrer_id -> User.id` 并在 `User` 上标注 `Personal("User", ["referrer_id"])` 时，执行 `Engine::erase_subject("User", "u1")` 后，被推荐人 `u2` 行对应的内部表 `_Change_`、`_Outbox_`、`_Idempotency_`、`_ExternalReceipt_`、`_CausalRoot_`、`_ExternalProcessAttempt_` 未被清洗（仍留存 `u1` 的 PII canary）；且擦除后写入带 `referrer_id = "u1"` 的新 `User` 行或更新 `u2` 不会被 `FOR SHARE` 墓碑守卫以 `SUBJECT_ERASED` 拒绝。
- 证据（测试输出 / SQL 与参数 / 数据库行 / plan / 错误值）：
  - `src/plan/issue_67_68_privacy_test.mbt` 在 `59d3dc40` 上失败：`guarded_descendant_paths must include 1-hop self-referential path i67_user.referrer_id -> i67_user.id`；
  - `src/sql_compiler/issue_67_erasure_sql_test.mbt` 在 `59d3dc40` 上失败：`compile_subject_erase_change_table_op` 仅生成 `c."subject_id" = $1::text UNION ... c."entity" = 'sc_i67_user' AND c."row_id" = $1::text`，缺失 `e."referrer_id" = $1::text` 分支；
  - `src/engine/issue_67_68_pg_test.mbt` 在 `59d3dc40` 上 PG 18.7 实测失败：`u2 referrer_note canary leaked in internal tables (_Change_)`。
- 层：`plan` / `sql_compiler` / `engine`（三处同一假设的第二写者）。
- 根因（机制，而不是看得见的失败）：三处代码均以 `entity != subject_entity`（`start_e == subj` / `tgt.entity != subj` / `cent != subject_entity` / `child_ent != subj`）作为 `path_hops.length() > 0` 的代理条件来区分「1+ 跳后代路径」与「0 跳主体根行 `id = $1`」，导致起始实体等于 `subject_entity` 但跳数 `>= 1` 的自引用路径（含 1 跳 `User -> User` 与多跳环 `User -> Team -> User`）在 `guarded_descendant_paths`、内部表擦除 SQL 谓词收集以及写入侧 `subject_refs` 收集和 `FOR SHARE` 守卫中被系统性跳过。
- 最近的现有测试：`src/engine/def_c45_regression_test.mbt`（仅覆盖跨实体的 2 跳/3 跳后代，未覆盖起点与终点同为 `subject_entity` 的自引用路径）。
- 逃逸证明（escape-proof 命令与结果）：
  - `bash scripts/escape-proof.sh engine 59d3dc40 'def_c45_01*'` → `ESCAPE-PROOF: green`（现有测试覆盖了跨实体多跳后代但看不见自引用主体路径）。
- 逃逸类别与子类：B1（缺少维度：实体图拓扑中「起点 == `subject_entity` 且 `path_hops.length() >= 1`」的自引用/环路径维度）。
- 类别依据：现有 `DEF-C45-01` 回归测试覆盖了 1 跳/2 跳/3 跳异表后代与非 PK `parent_ref_col`，但未覆盖自引用 1 跳及多跳环路径；同时 `plan`、`sql_compiler`、`engine` 三处各自独立做了 `entity != subject_entity` 判断（多个写者重复同一不变量）。
- 要补的覆盖（层、推导方法、目标文件）：
  - `plan` 层（native / js / wasm-gc）：`src/plan/issue_67_68_privacy_test.mbt` 覆盖 1 跳自引用 `User.referrer_id -> User.id` 与 2 跳环 `User.team_id -> Team.owner_id -> User.id`（含 `Team` 自身环的终止性检验）；
  - `sql_compiler` 层（native / js / wasm-gc）：`src/sql_compiler/issue_67_erasure_sql_test.mbt` 覆盖全部 5 张内部表 SQL 生成器；
  - `engine` PG 18.7 层（native / js）：`src/engine/issue_67_68_pg_test.mbt` 覆盖业务表保留非目标行字段 + 全库 `pg_catalog` canary 0 命中 + `_Change_`/`_Outbox_`/`_Idempotency_` 清洗 + 擦除后写入/更新 `SUBJECT_ERASED` 拒绝 + 正常写入放行 + `EXPLAIN (COSTS OFF)` 0 Seq Scan。
- 类别普查（修复后；B 类）：

| 位置 / 路径 | 旧判断（第二写者） | 修复后不变量 | 状态 |
|---|---|---|---|
| `src/plan/privacy_flow.mbt` `record_desc_path` | `if start_e == subj { return }` | 仅过滤 `hops.length() == 0` | covered |
| `src/plan/privacy_flow.mbt` `targets` 收录 | `if tgt.entity != subj && tgt.path_hops.length() > 0` | `if tgt.path_hops.length() > 0` | covered |
| `src/plan/privacy_flow.mbt` `dfs_desc_paths` 入口 | `if ent_name == subj { continue }` | 允许 `ent_name == subj` 起跳，遇 `to_ent == subj` 落盘且不继续递归，由 `visited` + `max_desc_depth` 保证无死循环 | covered |
| `src/sql_compiler/erasure_sql.mbt` `collect_all_child_match_preds` (`targets`) | `if tgt.entity != erasure_plan.subject_entity` | `if tgt.path_hops.length() > 0` | covered |
| `src/sql_compiler/erasure_sql.mbt` `collect_all_child_match_preds` (`guarded_descendant_paths`) | `if cent != erasure_plan.subject_entity` | 仅按 `hops.length() > 0` | covered |
| `src/sql_compiler/erasure_sql.mbt` `collect_all_child_match_preds` (`guarded_child_refs`) | `if child_ent != erasure_plan.subject_entity` | 全部 1 跳 `guarded_child_refs` 均纳入 | covered |
| `src/engine/erasure.mbt` `collect_active_descendant_paths` (`add_path`) | `if start_e == subj { return }` | 仅过滤 `hops.length() == 0` | covered |
| `src/engine/erasure.mbt` `collect_active_descendant_paths` (`guarded_child_refs`) | `if child_ent != subj` | 全部 1 跳 `guarded_child_refs` 均纳入（同时覆盖 `collect_touched_subject_refs_in_tx` 与 `enforce_subject_not_erased_in_tx`） | covered |

- red-first 证明（修复后；命令与结果）：
  - 修复前（`59d3dc40`）：
    - `bash scripts/escape-proof.sh plan 59d3dc40 'issue_67*'` → `ESCAPE-PROOF: red [test-failure]`
    - `bash scripts/escape-proof.sh sql_compiler 59d3dc40 'issue_67*'` → `ESCAPE-PROOF: red [test-failure]`
    - `bash scripts/escape-proof.sh engine 59d3dc40 'issue_67*'` → `ESCAPE-PROOF: red [test-failure]`
  - 修复后（`45ebc046`）：
    - `bash scripts/escape-proof.sh plan HEAD 'issue_67*'`（native / js / wasm-gc）→ `ESCAPE-PROOF: green`
    - `bash scripts/escape-proof.sh sql_compiler HEAD 'issue_67*'`（native / js / wasm-gc）→ `ESCAPE-PROOF: green`
    - `bash scripts/escape-proof.sh engine HEAD 'issue_67*'`（native / js）→ `ESCAPE-PROOF: green`
