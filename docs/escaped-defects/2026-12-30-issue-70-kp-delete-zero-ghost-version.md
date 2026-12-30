# 同事务 `IvmKeyedProjectionDeleteZero` 删除 KP 行后 `OutcomeSpec::UpdatedVersion` 返回过期幽灵版本

```escaped-defect
issue: #70
tier: full
mechanism: incremental-derivation
module: engine
lanes: pg
status: closed
fix-commit: 64026517
```

## Escaped defect

- 症状：同一事务中较早层（Layer 0）诞生或更新 `KeyedProjection` 行（写入 `updated_max_version_by_ent[kp_ent]`），随后级联层（Layer 1）将源行移出 KP 过滤条件并触发 `IvmKeyedProjectionDeleteZero` 物理删除该 KP 行时，`OutcomeSpec::UpdatedVersion(kp_ent)` 直接读取未失效的 `updated_max_version_by_ent[kp_ent]`，返回已删除行的幽灵版本号（全删光时返回 `1L` 而非 `0L`；高版本行被删而低版本行存活时返回高版本幽灵值而非存活行真实最大版本）。
- 证据（测试输出，修复前 `59d3dc40`，PG 18.7，native & js）：`src/engine/issue_69_70_kp_delete_zero_pg_test.mbt:966` 断言失败：`UpdatedVersion(entity="i70_kp", version=1) != UpdatedVersion(entity="i70_kp", version=0)`（此时表 `"i70_kp"` 中对应分组已有 `0` 行）。
- 层：engine（`src/engine/dispatch.mbt`、`src/engine/set_pushdown.mbt`）。
- 根因（机制，而不是看得见的失败）：`updated_max_version_by_ent` 作为单调上界缓存仅在 `record_touched_row_and_version` 中增量取 `max`，在行被物理删除时从未失效。更进一步，若删除时仅简单 `remove(entity)`，当后续层（Layer 2）又写入同实体的另一低版本行（例如 `ver = 1L < 存活行 ver = 2L`）时会重新写入低版本缓存并遮蔽存活行真实最大版本。修复引入单一权威函数 `record_deleted_row_and_invalidate_version` 将 `updated_max_version_by_ent[entity]` 置为毒化哨兵 `-1L`，`record_touched_row_and_version` 保持 `< 0L` 毒化状态不被后续低版本写入覆盖，直到事务末尾 `OutcomeSpec::UpdatedVersion` 在 `cached_ver <= 0L` 时从剩余 `touched_ids_by_ent` 精确重算（空集零 SQL 返回 `0L`，非空集经 PK 索引查 `COALESCE(MAX("_version"), 0)`）。
- 最近的现有测试（路径；没有则写「无」和应负责的 lane）：`src/engine/phase4_s21_r3_c04_c05_pg_test.mbt`（测了同事务 KP Layer 0 诞生 + Layer 1 DeleteZero，但只断言 `OutcomeSpec::CreatedIds`，未测 `OutcomeSpec::UpdatedVersion`）与 `src/engine/def_c23_regression_test.mbt`（测了 Mode C / Mode D 下 `UpdatedVersion` 传播，但未涵盖同事务删除场景）。
- 逃逸证明（escape-proof 命令与结果）：
  - `bash scripts/escape-proof.sh engine 59d3dc40 'phase4_r3_c04_pg*'` → `Total tests: 1, passed: 1, failed: 0.` / `ESCAPE-PROOF: green`
- 逃逸类别与子类：B1 缺维度。
- 类别依据：同事务 `IvmKeyedProjectionDeleteZero` 的 `OutcomeSpec` 维度仅覆盖 `CreatedIds`，缺少 `UpdatedVersion` 维度（以及「全删光 → `0L`」「高版本删+低版本存活 → 存活最大版本」「删除后 Layer 2 再诞生更低版本行 → 仍返回存活最大版本」三种组合）。
- 要补的覆盖（层、推导方法、目标文件）：`src/engine/issue_69_70_kp_delete_zero_pg_test.mbt`（PG 18.7 `native` + `js`），覆盖 Mode C 与 Mode D 的全删光 `0L`、混合存活行真实最大版本、以及 Layer 1 DeleteZero 后 Layer 2 诞生低版本行的完整矩阵。
- 类别普查（修复后；`OutcomeSpec` × `IvmKeyedProjectionDeleteZero` 及所有物理删除写者）：

  | 组合 / 写者 | 语义保证 | 状态 |
  |---|---|---|
  | `OutcomeSpec::CreatedIds` + Mode C/D `IvmKeyedProjectionDeleteZero` | 删除后从 `created_ids_by_ent` 裁剪 | covered (`phase4_r3_c04_pg*`) |
  | `OutcomeSpec::Projected` + Mode C/D `IvmKeyedProjectionDeleteZero` | 从 `touched_ids_by_ent` 移除，仅投影存活行 | covered (`touched_ids_by_ent.remove`) |
  | `OutcomeSpec::UpdatedVersion` + Mode C `IvmKeyedProjectionDeleteZero`（全删光 / 混合存活 / L2 低版本诞生） | `record_deleted_row_and_invalidate_version` 毒化版本缓存 `-1L` 并从存活 `touched_ids_by_ent` 精确解析 | covered (`issue_70_kp_delete_zero_updated_version_pg`) |
  | `OutcomeSpec::UpdatedVersion` + Mode D `IvmKeyedProjectionDeleteZero`（全删光 / 混合存活） | `record_deleted_row_and_invalidate_version` 毒化版本缓存 `-1L` 并从存活 `touched_ids_by_ent` 精确解析 | covered (`issue_70_kp_delete_zero_updated_version_pg`) |
  | `OutcomeSpec::UpdatedVersion` + Mode C/D 显式 `MutationBody::Delete` | 共享同一 `record_deleted_row_and_invalidate_version` 写者，消除第二写者分叉 | covered（单写者统一路径） |

- red-first 证明（修复后；命令与结果）：
  - 修复前（native）：`bash scripts/escape-proof.sh engine 59d3dc40 'issue_70*'` → `FAILED: UpdatedVersion(entity="i70_kp", version=1) != UpdatedVersion(entity="i70_kp", version=0)` / `ESCAPE-PROOF: red [test-failure]`
  - 修复前（js）：`bash scripts/escape-proof.sh --target js engine 59d3dc40 'issue_70*'` → `FAILED: UpdatedVersion(entity="i70_kp", version=1) != UpdatedVersion(entity="i70_kp", version=0)` / `ESCAPE-PROOF: red [test-failure]`
  - 修复后（native）：`bash scripts/escape-proof.sh engine HEAD 'issue_70*'` → `Total tests: 1, passed: 1, failed: 0.` / `ESCAPE-PROOF: green`
  - 修复后（js）：`bash scripts/escape-proof.sh --target js engine HEAD 'issue_70*'` → `Total tests: 1, passed: 1, failed: 0.` / `ESCAPE-PROOF: green`
- 最小 schema 复现（下游报告时必填）：不适用。
- 依赖缺陷（仅 C2）：不适用。
