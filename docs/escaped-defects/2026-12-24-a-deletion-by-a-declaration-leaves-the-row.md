# A deletion by a declaration leaves the row on some paths

```escaped-defect
issue: #23
tier: full
mechanism: event-folding
module: runtime, computations, async_computations
lanes: facade-e2e, pg
status: closed
fix-commit: 28bb3a51
```

登记为 OOS-25 (2)；触发器与外部过程是查同类时找到的，记为 OOS-97。

证据目录：`docs/write-surface-closure/evidence/dead-declarations/`，下文写作 `E/`。升级时怎么改见 `docs/write-surface-closure/upgrade-notes.md` 第 5.2 节。

## Escaped defect

- 症状：同一条声明把 `_isDeleted_` 写成真，走的路不同，结果不同。计算的返回值、状态机给新行的初始值、迁移重建都删行；状态机的转移、触发器的 `on_due_patches`、外部过程各步的补丁只写这一列，行还在，下游的计数也不变。
- 证据（测试输出）：`src/deletion_by_a_declaration_test.mbt` 在 `cb308808` 上 4 块全红（`E/proofs.txt`）。
- 层：runtime（写补丁的入口），以及三处调用它的计算与异步路径。
- 根因：「`_isDeleted_` 为真就删行」写在调度器写回结果的那一处，不在写补丁的公共入口。带守卫的更新（CAS）是另一个入口，没有这条规则。
- 修法：定成一种行为，删行。删行收到 `src/runtime/scheduler.mbt` 的 `hard_delete_row_in_tx` 一处，状态机的转移把这一列的值交回调度器，触发器（3 处）与外部过程（1 处）经 `delete_row_if_patched_so_in_tx`；都在守卫通过之后、同一个事务里，级联、连接与下游计算照删行处理。
  - 选删行而不选只标记：重建与初始值已经删行，转移只标记的话，同一份历史重算一遍，行数就不同。
- 最近的现有测试：`src/migration/hard_delete_output_wbtest.mbt` 的 `a rebuild takes the same values of _isDeleted_ for a deletion as the scheduler`。
- 逃逸证明：`bash scripts/escape-proof.sh src/migration cb308808 'a rebuild takes the same values of _isDeleted_*'` → `ESCAPE-PROOF: green`（`E/proofs.txt`）。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：它对照了调度器与迁移两处，没有按「谁写的补丁」逐个走。
- 要补的覆盖：`src/deletion_by_a_declaration_test.mbt`，两库，native 与 js，每处都看行与下游计数。
- 类别普查：写宿主行补丁的入口。

  | 入口 | 修复前 | 状态 |
  |---|---|---|
  | 计算的返回值（调度器） | 删 | 已有 |
  | 状态机：新行的初始值 | 删 | 已有 |
  | 状态机：转移，状态列就是 `_isDeleted_`，或由补丁写；实体与关系 | 留 | covered |
  | 触发器的 `on_due_patches`，带与不带 `target_interaction` | 留 | covered |
  | 外部过程：开始、完成、失败、取消、超时 | 留 | covered |
  | 迁移重建 | 删 | 已有 |
  | 异步计算的结果 | 留 | OOS-60，由另一条分支修 |

- red-first 证明：`bash scripts/escape-proof.sh --target native|js src cb308808 '*_isDeleted_*'` → `failed: 4`，`ESCAPE-PROOF: red [test-failure]`；修复后通过。
- 既有测试：没有因此改动断言。
- 最小 schema 复现（下游报告时必填）：不适用（普查发现）。
- 依赖缺陷（仅 C2）：不适用。
