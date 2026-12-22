# A result computed at once for one row deleted the waiting tasks of every other row

```escaped-defect
issue: #23
tier: full
mechanism: incremental-derivation
module: async_computations
lanes: facade-e2e, pg
status: closed
fix-commit: ceac3b6ba92a363de3c8b5596df55136c3dfed58
```

本条是写面关闭任务（`docs/write-surface-closure/`，下称「该任务」）的执行结论，对应评审账本 N-93，在该任务 M-04 第 (6c) 步修复。同机制的既有条目 5 条，本步加 2 条（另一条是 `2026-12-22-global-value-written-through-context-does-not-propagate.md`；`grep -l 'mechanism: incremental-derivation' docs/escaped-defects/*.md`）；按缺陷协议第 5 节，合并时在 PR 描述里点出。

修复与跟踪：按该任务价值判断 P-13，跟踪去向是该任务的设计与评审账本，不开 issue、不在 issue 上评论。

证据目录：`docs/write-surface-closure/evidence/cycle-53/lane-a/`，下面简写为 `E/`。

## Escaped defect

- 症状：
  1. 目标是一组属性（`Properties`）的异步计算，为一行当场得出结果时，任务表里其它各行还没有应用的任务也被删掉。那些行的结果不会再来，没有报错。
  2. 目标没有行（全局值、实体、关系）时，经公开方法 `invalidate_unapplied_tasks` 给出一行的范围，删掉整张任务表。
- 证据（测试输出）：`E/red/invalidation-native.txt`、`-js.txt`。如 `sqlite, properties, one: a:pending b:pending | written | `（应留下 `b:pending`）；目标是单个属性时结果正确。
- 层：async_computations（`src/async_computations/engine.mbt` 的 `invalidate_unapplied_in_tx`）。
- 根因：按范围与目标分支时，一行的范围只认 `Property` 目标，其余组合都落到「删全部」的一支。没有认出的组合得到最大的范围，而不是被拒绝。
- 最近的现有测试（路径）：`src/async_computations/async_freshness_and_orphan_test.mbt` 的 `freshness-key vs data-context…`，一行的范围用在 `Property` 目标上。应负责的 lane：facade-e2e。
- 逃逸证明：`bash scripts/escape-proof.sh --target native src/async_computations 609b339 'freshness-key vs data-context*'` → `ESCAPE-PROOF: green`（`E/red/nearest-invalidation-native.txt`）。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：范围的测试缺「目标的种类」这一维。
- 要补的覆盖：`src/async_invalidation_scope_test.mbt`，根包黑盒，两库，三个测试块。目标的种类（一个属性、一组属性里一个与两个、全局值、实体、关系）× 两个入口（当场得出结果、公开方法）× 两种范围；每次核对整张任务表。
- 类别普查（修复后）：按范围删任务的位置。

  | 位置 | 范围 |
  |---|---|
  | `invalidate_unapplied_in_tx` | 一行：只有这一行的；目标没有行则报 `Unsupported`，不执行语句。全部：整张表 |
  | `detach_host_tasks_on_delete_in_tx` | 总带宿主列的条件。函数本身不分目标，但注册时只把 `Property` 目标记进 `property_entries_by_host`，所以删除宿主时 `Properties` 目标的任务到不了这里，仍连着已不存在的行（该任务 OOS-32） |
  | `insert_pending_task_in_tx` 解开旧任务 | 同上，`Property` 与 `Properties` 同一支 |
  | 清理已应用、失败与孤儿任务 | 由调用方的条件选，与宿主无关 |

- red-first 证明：`bash scripts/escape-proof.sh --target <native|js> src 609b339 'async invalidation scope*'` → 3 块里 2 块失败，`ESCAPE-PROOF: red [test-failure]`，通过的一块是「全部」的对照；修复后 3 块通过，native 与 js（`E/green/`）。
- 既有测试：没有改动。
- 最小 schema 复现（下游报告时必填）：不适用（该任务的复评查出）。
- 依赖缺陷（仅 C2）：不适用。
