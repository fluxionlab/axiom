# `IvmKeyedProjectionDeleteZero` 未写入 `deleted_ids_by_ent`，遗留孤儿 `pending` / `processing` `_ExternalProcessAttempt_`

```escaped-defect
issue: #69
tier: full
mechanism: transaction-boundary
module: engine
lanes: pg
status: closed
fix-commit: 64026517
```

## Escaped defect

- 症状：当挂载了 `ExternalProcessDecl` 的 `KeyedProjection` 宿主行在所有贡献源行退出过滤条件或被删除后由 `IvmKeyedProjectionDeleteZero` 物理删除时，同事务的 R3-B-01 宿主删除清理（`apply_outboxes_and_timers_in_tx`）未将该宿主行的活跃 `_ExternalProcessAttempt_` 行置为 `status = 'settled'` / `settled_outcome = 'host_deleted'`，导致遗留孤儿 `pending` 或 `processing` 尝试且仍可被 `claim_external_process_batch` 领出。
- 证据（测试输出，修复前 `59d3dc40`，PG 18.7，native & js）：`src/engine/issue_69_70_kp_delete_zero_pg_test.mbt:289` 断言失败：`Some(Text("pending")) != Some(Text("settled"))`（Mode C `SetUpdateWithChange` + `IvmKeyedProjectionDeleteZero` 后 KP 宿主行已物理删除，但 `_ExternalProcessAttempt_` 仍停留在 `pending`；Mode C `SetDeleteWithChange` 与 Mode D `execute_kp_layer_merge_in_tx` 同样遗漏）。
- 层：engine（`src/engine/dispatch.mbt`、`src/engine/set_pushdown.mbt`）。
- 根因（机制，而不是看得见的失败）：事务内物理行删除后的状态同步分散在 4 处各自维护：显式 `MutationBody::Delete`（Mode C `set_pushdown.mbt` 与 Mode D `dispatch.mbt`）更新了 `deleted_ids_by_ent[entity]`，而隐式 `IvmKeyedProjectionDeleteZero`（Mode C `execute_flat_entity_plans_in_tx` 与 Mode D `execute_kp_layer_merge_in_tx`）只清理了 `touched_ids_by_ent` 和 `created_ids_by_ent`，且 Mode D 的 `refresh_layer_ivm_in_tx` / `execute_kp_layer_merge_in_tx` 根本未传入 `deleted_ids_by_ent`，导致 `apply_outboxes_and_timers_in_tx` 与 `EnforceDeferredConstraints` 看不到 KP 隐式物理删除。
- 最近的现有测试（路径；没有则写「无」和应负责的 lane）：`src/engine/phase4_s12_r3_b01_pg_test.mbt`（只测显式 `MutationBody::Delete` 清理非 KP 宿主 EP）与 `src/engine/phase4_s21_r3_c04_c05_pg_test.mbt`（只测 KP 首生触发 EP 及同事务瞬时诞生后 DeleteZero 裁剪 `created_ids_by_ent`，未测已存在 KP 行带活跃 EP 时被 DeleteZero 删除）。
- 逃逸证明（escape-proof 命令与结果）：
  - `bash scripts/escape-proof.sh engine 59d3dc40 'r3_b01_pg*'` → `Total tests: 1, passed: 1, failed: 0.` / `ESCAPE-PROOF: green`
  - `bash scripts/escape-proof.sh engine 59d3dc40 'phase4_r3_c04_pg*'` → `Total tests: 1, passed: 1, failed: 0.` / `ESCAPE-PROOF: green`
- 逃逸类别与子类：B2 缺实例。
- 类别依据：物理行删除共有两类写者（显式 `MutationBody::Delete` 与隐式 `IvmKeyedProjectionDeleteZero`）× 两种执行模式（Mode C 与 Mode D），R3-B-01 的宿主删除清理测试仅覆盖显式删除成员，漏掉了 `IvmKeyedProjectionDeleteZero` 成员；且删除后的缓存同步在四处重复书写形成第二写者分叉。
- 要补的覆盖（层、推导方法、目标文件）：`src/engine/issue_69_70_kp_delete_zero_pg_test.mbt`（PG 18.7 `native` + `js`），按「删除写者 × 执行模式 × EP 状态（`pending` / `processing`）× 存活对照（multiplicity 2→1 保留 vs 1→0 终止）」完整覆盖。
- 类别普查（修复后；全部物理行删除写者均收口到唯一权威函数 `record_deleted_row_and_invalidate_version`）：

  | 物理删除路径 | 实现位置 | 状态 |
  |---|---|---|
  | Mode C 显式 `MutationBody::Delete` (`SetDeleteWithChange`) | `src/engine/set_pushdown.mbt` → `record_deleted_row_and_invalidate_version` | covered (`r3_b01_pg*`) |
  | Mode D 显式 `MutationBody::Delete` (`FoldWriteBackWithChange`) | `src/engine/dispatch.mbt` → `record_deleted_row_and_invalidate_version` | covered (`r3_b01_pg*`) |
  | Mode C 隐式 `IvmKeyedProjectionDeleteZero`（`SetUpdateWithChange` / `SetDeleteWithChange` 触发） | `src/engine/set_pushdown.mbt` → `record_deleted_row_and_invalidate_version` | covered (`issue_69_kp_delete_zero_ep_orphan_pg`) |
  | Mode D 隐式 `IvmKeyedProjectionDeleteZero`（`execute_kp_layer_merge_in_tx`） | `src/engine/dispatch.mbt` → `record_deleted_row_and_invalidate_version` | covered (`issue_69_kp_delete_zero_ep_orphan_pg`) |
  | Mode A (`CrossTableWarSiblingCte`) / Mode B (`MixedFoldSetSinglePublish`) | 仅允许无派生物/无删除的纯单层写入，不执行物理删除 | 不适用 |

- red-first 证明（修复后；命令与结果）：
  - 修复前（native）：`bash scripts/escape-proof.sh engine 59d3dc40 'issue_69*'` → `FAILED: Some(Text("pending")) != Some(Text("settled"))` / `ESCAPE-PROOF: red [test-failure]`
  - 修复前（js）：`bash scripts/escape-proof.sh --target js engine 59d3dc40 'issue_69*'` → `FAILED: Some(Text("pending")) != Some(Text("settled"))` / `ESCAPE-PROOF: red [test-failure]`
  - 修复后（native）：`bash scripts/escape-proof.sh engine HEAD 'issue_69*'` → `Total tests: 1, passed: 1, failed: 0.` / `ESCAPE-PROOF: green`
  - 修复后（js）：`bash scripts/escape-proof.sh --target js engine HEAD 'issue_69*'` → `Total tests: 1, passed: 1, failed: 0.` / `ESCAPE-PROOF: green`
- 最小 schema 复现（下游报告时必填）：不适用。
- 依赖缺陷（仅 C2）：不适用。
