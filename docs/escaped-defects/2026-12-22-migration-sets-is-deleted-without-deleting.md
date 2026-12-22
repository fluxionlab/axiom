# A migration set `_isDeleted_` where the same output deletes the row at run time, and asked for no approval

```escaped-defect
issue: #23
tier: full
mechanism: migration-state
module: migration
lanes: wbtest, pg
status: closed
fix-commit: 56a476a
```

本条是写面关闭任务（`docs/write-surface-closure/`，下称「该任务」）的执行结论，对应评审账本 N-105，在该任务 M-04 第 (6c) 步的迁移一侧修复。

修复与跟踪：按该任务价值判断 P-13，跟踪去向是该任务的设计与评审账本，不开 issue、不在 issue 上评论。

证据目录：`docs/write-surface-closure/evidence/cycle-53/lane-b/`，下面简写为 `E/`。

## Escaped defect

- 症状：
  1. 目标是属性组、其中有 `_isDeleted_` 的计算，重算时交回真值：迁移把这一列写成真，行留在库里。运行时同一个输出删掉这一行。
  2. 迁移也不为它要求破坏性审批。属性组与 `RecordStateMachine` 目标里的 `_isDeleted_` 都不在审批范围里，操作者看不到会删哪些行。
- 证据（测试输出、数据库行）：`E/red-2-hard-delete.txt`；`E/probes/item7-and-deleted-patch-b74ac23.txt` 的 `ZD` 各行：单属性要求审批，属性组 `asked []`，库里是 `o1, 1`。
- 层：migration。
- 根因：「这个计算决定宿主存不存在」在迁移里按「目标是名为 `_isDeleted_` 的单个属性」判断，在审计、差异校验、分批选择、重算与依赖图各写了一遍；写列的一侧根本没有这个判断。
- 最近的现有测试（路径）：`src/migration/diff_contract_wbtest.mbt` 的 `cascade-aware destructive deletion scope simulation, approval necessity invariant, …`：断言单属性 `_isDeleted_` 的审批范围与实际删除一致，两库。应负责的 lane：wbtest。
- 逃逸证明：在 `2b96e69` 的检出里，`bash scripts/escape-proof.sh src/migration 2b96e69 '*cascade-aware destructive deletion scope*'` → `ESCAPE-PROOF: green`，native 与 js（`E/nearest-2b96e69.txt`）。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：既有测试只有单属性这一种目标；没有枚举「`_isDeleted_` 以哪种目标出现」。
- 要补的覆盖（层、推导方法、目标文件）：两库，整体与分批两条路。
  - `src/migration/hard_delete_output_wbtest.mbt`：`_isDeleted_` 单独、与一列、与两列（次序不同）× 未批准、已批准、批准之后又多出一行、只在真正执行的那一次多删一行。
  - `src/migration/recompute_write_authorization_wbtest.mbt`：状态机映射到带 `_isDeleted_` 的目标，删掉批准的行；到执行时才要删的，分批也整个不做。
- 类别普查（修复后；B）：`ComputationManifest::decides_existence` 是唯一一处定义，用到它的地方：

  | 位置 | 决定什么 |
  |---|---|
  | `src/migration/destructive_audit.mbt` | 哪些计算的删除要列给审批，并与实际删除逐行比较 |
  | `src/migration/diff_validation.mbt` 两处 | 没有批准就拒绝 |
  | `src/migration/keyset_batch.mbt` | 有它就不分批，整体在一个事务里 |
  | `src/migration/recompute_executor.mbt`、`src/migration/dependency_graph.mbt` | 删除之后的下游重算 |

  写列的一侧，凡真值的 `_isDeleted_` 都在 `write_computation_columns_in_tx` 一处变成删行。
- 持久化的旧数据：以前的迁移留下的「`_isDeleted_` 为真而行还在」的行。下一次重算同一计算会把它们列给审批。没有重算就不会动。
- red-first 证明（修复后；命令与结果）：在 `7c46de1` 的检出里 `bash E/proof.sh 7c46de1 '*asks for the rows it deletes*' '*nobody approved deletes nothing*' '*deletes the jobs approved*'`：三块都是 `ESCAPE-PROOF: red [test-failure]`，native 与 js。修复后：`E/green.txt`。变体 H01–H07。
- 最小 schema 复现（下游报告时必填）：不适用（该任务执行中查出）。
- 依赖缺陷（仅 C2）：不适用。
