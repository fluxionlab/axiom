# What a computation returns is dropped without a word where the target has no place for it

```escaped-defect
issue: #23
tier: full
mechanism: error-classification
module: runtime, async_computations, migration
lanes: wbtest, pg, facade-e2e
status: closed
fix-commit: 975fee55
```

登记：`docs/write-surface-closure/write-surface-closure-review.md` 的 OOS-57。跟踪去向是该登记表，不另开 issue。

## Escaped defect

- 症状：
  1. 目标声明为一组列、计算交回一个值：运行时一列的写下、多列的抛错；迁移两种都不写，行上留着旧值，报成功。
  2. 全量重算自己交回 `FullRecomputeFallback`：运行时与迁移都不写也不报错，新建的行那一列为空。
  3. 普查时另查出：目标是全局值而交回 `RecordPatch`，迁移不写也不报错；目标是实体或关系而交回 `Value`，运行时不写也不报错。
  4. 异步计算另有一份「一列还是几列」的判断；写不下时报 `Unsupported`，不写明是哪个计算。
- 证据（数据库行）：修复前跑 `src/migration/output_written_or_refused_wbtest.mbt`，不符的都是 44 处，两种库各 22 处；该写而没写的、该失败而没失败的，行上全是空的（native 与 js 相同）。
- 层：runtime（规则在这里），migration（第二处实现）。
- 根因：「哪种结果能写进哪种目标」没有一处说全。`apply_computation_output` 与 `apply_migration_computation_output_in_tx` 各写一遍，各自对写不下的组合用空分支吞掉，吞的还不一样。写一列的规则（谁能写、真值即删行、只写变了的列）也写了三遍：派发、异步与上下文、迁移。
- 最近的现有测试（路径）：`src/migration/computation_output_window_migration_wbtest.mbt` 的 `… is reported before the returned Value` 与 `… RecordPatch`：比迁移写下的值与事件，目标是一列与一组列，但一组列只交回 `RecordPatch`。应负责的 lane：wbtest。
- 逃逸证明：`bash scripts/escape-proof.sh [--target js] src/migration 0e28eaad '*reported before the returned*'` → `ESCAPE-PROOF: green`，native 与 js。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：结果的种类与目标的种类没有交叉枚举过。`src/computation_write_events_test.mbt` 甚至把第 3 种的「不写也不报错」当作前提（`an output the target ignores`）；那条测试守的是经上下文写的行会往下传，现在改为断言计算失败、什么也不留。
- 要补的覆盖（层、推导方法、目标文件）：`src/migration/output_written_or_refused_wbtest.mbt`，目标（全局值、一列、一列的组、两列的组、实体、关系）× 结果（`Value`、`RecordPatch`、`FullRecomputeFallback`，以及不写的对照）× 运行时与迁移（一次事务与分批）× 两库，期望只有「写下」与「计算失败」两种。
  `src/async_value_written_or_refused_test.mbt`：异步交回的 `Value` × 同样六种目标 × 当场得出与由任务带来 × 两库，结果与上面的相同。
- 类别普查（修复后；B）：第二写者。哪种结果写进哪种目标，修复后只有 `ComputationOutput::for_target` 一处（提交 1ea6f9c5），异步的 `Value` 也走它；写列只有 `src/runtime/column_writes.mbt` 的 `write_computation_columns_in_tx` 一处（提交 975fee55）。异步特有的 `EntityRecords`、`RelationLinks` 不在这张表里。

  | 结果 | 全局值 | 一列、一列的组 | 多列的组 | 实体、关系 |
  |---|---|---|---|---|
  | `Value` | 写 | 写 | 失败 | 失败 |
  | `RecordPatch` | 失败 | 写 | 写 | 失败 |
  | `FullRecomputeFallback`（全量重算交回） | 失败 | 失败 | 失败 | 失败 |
  | `Mutations`、`Skip` | 没有要写的 | 没有要写的 | 没有要写的 | 没有要写的 |

  内置计算的 `compute_full` 都不交回 `FullRecomputeFallback`（在 `src/computations` 里逐处看过，只有增量路径用它）。增量路径交回它，照旧改做全量重算。`AsyncScheduled` 在运行时交给异步引擎，在迁移里没有处理器时报 `AsyncMigrationComputation`，不变。
- 持久化的旧数据：迁移留下旧值的列、运行时留空的列，框架认不出来。给计算一个新的 `version` 再迁移一次；交回写不下的结果的计算要先改好，否则迁移会报出是哪个计算。
- red-first 证明：取 `6a047deb` 的整份代码，只换上这一个测试文件（`escape-proof.sh` 会换上整个包的测试，别的文件用到新的声明，在修复前编译不过），native 与 js 各跑一遍，结果相同：`output_written_or_refused_wbtest.mbt` 的一条断言失败，列出上面的 44 处；`src/async_value_written_or_refused_test.mbt` 的一条断言失败，得到 `Unsupported`，应为写明是哪个计算的 `ComputationFailed`。在 `ed63ffda` 上都通过。
- 最小 schema 复现（下游报告时必填）：不适用（该任务的验收查出）。
- 依赖缺陷（仅 C2）：不适用。
