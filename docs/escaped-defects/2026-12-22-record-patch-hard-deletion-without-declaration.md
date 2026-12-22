# A computation's record patch could hard-delete its host row without declaring the hard-deletion property

```escaped-defect
issue: #23
tier: full
mechanism: admission-policy
module: runtime
lanes: contract
status: closed
fix-commit: 321fac523bc74d6005c8425e006525c4a43b13ca
```

本条是写面关闭任务（`docs/write-surface-closure/`，下称「该任务」）的执行结论，对应设计决定 D-13 (i)，在该任务 M-04 第 (5a) 步修复。同机制的既有条目 6 条，加本条 7 条（`grep -l 'mechanism: admission-policy' docs/escaped-defects/*.md`）；按缺陷协议第 5 节，合并时在 PR 描述里点出。

修复与跟踪：按该任务价值判断 P-13，跟踪去向是该任务的设计与评审账本，不开 issue、不在 issue 上评论。

## Escaped defect

- 症状：计算输出 `ComputationOutput::RecordPatch` 时，调度器要求补丁的每个键都在计算声明的目标属性里，硬删除属性 `_isDeleted_` 例外。声明在单个属性 `Acct.note` 上的计算返回只含 `_isDeleted_ = true` 的补丁，宿主行被硬删除；声明在关系属性 `OwnerTask.note` 上的计算同样删掉了宿主关系行。计算改动了它没有声明的对象：宿主的存在。
- 证据（测试输出）：`src/runtime/record_patch_hard_deletion_declared_test.mbt` 在修复前的提交 `ea8c3ce` 上 3 个测试 2 个失败，都在目标断言上：`(false, 0) != (true, 1)`（第二次 `setup` 没有失败，宿主 0 行）。正对照（目标属性列了 `_isDeleted_`）通过。输出：`docs/write-surface-closure/evidence/cycle-43/lane-a/01-red-d13-native.txt`、`01-red-d13-js.txt`。设计期的探针：`docs/write-surface-closure/evidence/d2/review-d2/hard-deletion-through-record-patch.txt`。
- 层：runtime（`src/runtime/scheduler.mbt` 的 `apply_record_patch_in_tx`）。
- 根因（机制，而不是看得见的失败）：补丁键的属主校验对硬删除属性写了豁免（`k != @core.hard_deletion_property_name && !allowed_properties.contains(k)`），随后只要补丁里该键为真就调用 `hard_delete_host_in_tx`。授权依据是补丁里有没有这个键，不是计算声明了什么。
- 最近的现有测试（路径；没有则写「无」和应负责的 lane）：`src/runtime/v2_properties_and_routing_test.mbt` 的 `RecordPatch unowned-column rejection, _isDeleted_ hard delete, and Relation Properties`。它断言补丁硬删除有效，夹具的声明目标是 `[state, note]`，不含 `_isDeleted_`，即断言的正是这条豁免。应负责的 lane：contract（runtime 包黑盒）。
- 逃逸证明（escape-proof 命令与结果）：`bash scripts/escape-proof.sh --target native src/runtime ea8c3ce 'RecordPatch unowned-column rejection*'` → `Total tests: 1, passed: 1`，`ESCAPE-PROOF: green`（`docs/write-surface-closure/evidence/cycle-43/lane-a/08-escape-proof-nearest-tests.txt`；工作区里该测试已按本步改为声明 `_isDeleted_`，在修复前同样通过：它只覆盖声明了的一侧）。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：测试断言了硬删除的效果，缺的是「声明了没有」这一维度：没有一个测试让未声明 `_isDeleted_` 的计算返回含该键的补丁。
- 要补的覆盖（层、推导方法、目标文件）：runtime 包黑盒 `src/runtime/record_patch_hard_deletion_declared_test.mbt`：实体宿主与关系宿主各一个红测试，加一个正对照（声明了 `_isDeleted_` 的计算经补丁硬删除宿主）。维度从 `hard_delete_host_in_tx` 的调用点推出（下表）。判别：把豁免放回、或去掉经补丁的硬删除，两个变体各被抓到（`docs/write-surface-closure/evidence/cycle-43/lane-a/07-mutations.txt`）。
- 类别普查（修复后；B）：替计算硬删除宿主行的函数只有一个，`hard_delete_host_in_tx`；检索命令与输出 `docs/write-surface-closure/evidence/cycle-43/lane-a/02-hard-delete-callers.txt`。

  | 位置 | 授权硬删除的声明 | 状态 |
  |---|---|---|
  | `src/runtime/scheduler.mbt:1431`（`apply_record_patch_in_tx`） | 补丁的每个键（含 `_isDeleted_`）都要在计算目标的属性里（`:1417`–`:1427`）；目标来自 `resolve_schema_handles` 钉住的声明 | covered（`record_patch_hard_deletion_declared_test.mbt` 三个测试；C2-54） |
  | `src/runtime/scheduler.mbt:1617`（`apply_computation_output` 的值输出） | 目标是 `Property(entity, property)` 且 `property == _isDeleted_`：目标本身就是该属性，目标即声明 | covered by construction（D-13 (i) 第二个调用点；没有专门的新测试） |
  | `src/migration/recompute_executor.mbt:2626` 的 `write_migration_scalar_value_in_tx`（`Property` 目标是 `_isDeleted_` 的值输出） | 与上一行相同的条件，迁移重算一侧；不调用 `hard_delete_host_in_tx` | covered by construction |
  | `src/migration/recompute_executor.mbt:2858` 的 `RecordPatch` 分支 | 按补丁整体调用 `update_in_tx`（经铸造的能力），不解释 `_isDeleted_`、不硬删除；存储包里没有一处引用硬删除属性（`git grep -n hard_deletion_property_name 40ff5e7 -- src/storage src/migration src/core`，`docs/write-surface-closure/evidence/cycle-43/lane-a/14-hard-deletion-outside-runtime.txt`），所以 `_isDeleted_` 在这里是一次列写 | 不适用于本条（没有经补丁的硬删除）。另见提案「观察」：迁移重算的补丁不检查键是否在目标里，且声明了 `_isDeleted_` 的补丁在调度器里是硬删除、在迁移重算里是列写，两处语义不同（该任务第 (6c) 步已改为相同：`2026-12-22-migration-writes-what-a-computation-does-not-own.md`、`2026-12-22-migration-sets-is-deleted-without-deleting.md`） |

- red-first 证明（修复后；命令与结果）：
  - `bash scripts/escape-proof.sh --target native src/runtime ea8c3ce 'record patch hard deletion*'` → `Total tests: 3, passed: 1, failed: 2`，`ESCAPE-PROOF: red [test-failure]`；`--target js` 同（`01-red-d13-native.txt`、`01-red-d13-js.txt`；运行时工作区在修复提交 `321fac5` 上，runtime 包的测试文件在修复前后只差 C2-54 的三行声明）。
  - `bash scripts/escape-proof.sh --target native src/runtime HEAD 'record patch hard deletion*'`（HEAD = `40ff5e7`，本步 `src/` 定稿的提交；runtime 包自 `321fac5` 起未再改动）→ `Total tests: 3, passed: 3`，`ESCAPE-PROOF: green`；`--target js` 同（`05-green-d13-native.txt`、`05-green-d13-js.txt`）。
  - 修复：去掉豁免，`_isDeleted_` 与其它键一样必须在目标属性里；删去两处因此不再可达的 `continue`。受影响的既有测试 C2-54 改为在实体、绑定与 handle 的目标里声明 `_isDeleted_`，断言不变（`docs/write-surface-closure/test-changes.md`「M-04 第 (5a) 步」）。
- 最小 schema 复现（下游报告时必填）：不适用（设计期读码发现）。最小 schema 在新测试文件：实体 `Acct`（`name`、`note`），绑定 `Property(Acct, note)` 上的 Custom 计算返回 `RecordPatch({_isDeleted_: true})`。
- 依赖缺陷（仅 C2）：不适用。
