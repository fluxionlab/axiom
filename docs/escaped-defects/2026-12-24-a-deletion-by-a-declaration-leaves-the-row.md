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

登记为 OOS-97：查 OOS-25 (2)（状态机的转移）的同类时找到。状态机那一半在另一条分支上同时修了（`4603e093`，`2026-12-24-a-computation-sets-is-deleted-without-deleting.md`）；合并时采用那边的判断与做法，这一条留下触发器与外部过程。

证据目录：`docs/write-surface-closure/evidence/dead-declarations/`，下文写作 `E/`。升级时怎么改见 `docs/write-surface-closure/upgrade-notes.md` 第 5.2 节。

## Escaped defect

- 症状：同一条声明把 `_isDeleted_` 写成真，走的路不同，结果不同。计算的返回值、状态机给新行的初始值、迁移重建都删行；状态机的转移、触发器的 `on_due_patches`、外部过程各步的补丁只写这一列，行还在，下游的计数也不变。
- 证据（测试输出）：`src/deletion_by_a_declaration_test.mbt` 在 `cb308808` 上 4 块全红（`E/proofs.txt`）。
- 层：runtime（写补丁的入口），以及两个异步引擎里写补丁的三处。
- 根因：「`_isDeleted_` 为真就删行」写在调度器写回结果的那一处，不在写补丁的公共入口。带守卫的更新（CAS）是另一个入口，没有这条规则。
- 修法：定成一种行为，删行。触发器（按时、超时各一处）与外部过程（一处）在守卫通过之后、同一个事务里调 `src/runtime/scheduler.mbt` 的 `delete_row_if_patched_so_in_tx`；什么值算删、怎么删，与计算写这一列用同一处（`deletes_row`、`hard_delete_host_in_tx`），级联、连接与下游计算照删行处理。
  - 选删行而不选只标记：状态机的转移、计算的结果与重建都删行。列由补丁写，动作就不能再写它，所以它与计算写的列是同一类，不同于动作更新的事实。
  - 合并之前，另一条分支的台账与升级说明写的是「触发器与外部过程的补丁不删行」，当时只读了码，没有测试；两处都已改。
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
  | 状态机：转移，状态列就是 `_isDeleted_`，或由补丁写；实体与关系 | 留 | covered，代码由 `4603e093` 修 |
  | 触发器的 `on_due_patches`，带与不带 `target_interaction` | 留 | covered |
  | 外部过程：开始、完成、失败、取消、超时 | 留 | covered |
  | 迁移重建 | 删 | 已有 |
  | 异步计算的结果 | 留 | OOS-60，由 `4603e093` 修 |

- 修复引出的缺陷（检查时发现，合入之前改正，`1a931792`）：宿主是视图，同一个补丁既删行又把行移出视图时，行没有删，却报 `Fired`、`Applied`。`hard_delete_host_in_tx` 在写完之后按视图的名字再找，找不到就当没事。
  1. 改法：写过之后要删的，换成基表的名字按 id 删（`delete_written_row_in_tx`），找不到就报错。写之前就决定删的（`update_owned_property` 一类）仍按原名找，行不在视图里就不动。
  2. 同类：状态机的转移（实体与关系）、`atomic_delta_owned`、`compare_and_set_owned`、`compare_and_set_relation_owned` 也是先写后删，一并改了。
  3. 覆盖：`src/deletion_through_a_view_test.mbt`，触发器、完成、超时、状态机 × 基实体、视图、视图的视图、合并实体、合并实体的视图，另有关系与它的视图；看行、连接与每个名字下的计数。
  4. red-first：`bash scripts/escape-proof.sh --target <native|js> src c9c166ec 'deletion through a view: *'` → `ESCAPE-PROOF: red [test-failure]`，5 个全部失败，两端。
  5. 漏掉的原因：普查按「谁写的补丁」走，没有「宿主是哪一种记录」这一维。
- red-first 证明：`bash scripts/escape-proof.sh --target native|js src cb308808 '*_isDeleted_*'` → `failed: 4`，`ESCAPE-PROOF: red [test-failure]`；修复后通过。
- 既有测试：没有因此改动断言。
- 最小 schema 复现（下游报告时必填）：不适用（普查发现）。
- 依赖缺陷（仅 C2）：不适用。
