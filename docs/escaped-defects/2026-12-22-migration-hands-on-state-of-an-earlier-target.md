# A computation declared on another target went on from the state it, or another one, had left on the earlier target

```escaped-defect
issue: #23
tier: full
mechanism: migration-state
module: migration
lanes: wbtest, pg
status: closed
fix-commit: 7a2c1d1
```

本条是写面关闭任务（`docs/write-surface-closure/`，下称「该任务」）的执行结论，对应第 52 圈 A 路验收「不阻塞的记录」第 7 条与评审账本 N-105，在该任务 M-04 第 (6c) 步的迁移一侧修复。同一步另有一条说行而不是状态：`2026-12-22-migration-makes-rows-of-a-replaced-computation-again.md`。

修复与跟踪：按该任务价值判断 P-13，跟踪去向是该任务的设计与评审账本，不开 issue、不在 issue 上评论。

证据目录：`docs/write-surface-closure/evidence/cycle-53/lane-b/`，下面简写为 `E/`。

## Escaped defect

- 症状：把一个计算的 id 声明到另一个目标上（直接移过去，或先删掉、隔一个版本再声明），新的计算接着用旧的留下的状态。
  1. `Transform` 移到另一个记录：旧状态里的行 id 或端点恰好与这一轮刚在新记录里建出的相同，对齐时就把刚建的行改掉或删掉，两个来源只留下一行。迁移报成功。
  2. `StateMachine` 移到另一个记录，宿主 id 相同：新宿主读到旧宿主到过的状态，从初始状态出发的转移不再发生。
- 证据（测试输出、数据库行）：`E/probes/item7-and-deleted-patch-b74ac23.txt` 的 `Z7` 各行（`id moves, record stays`、`gone, record stays, declared on another`）；`E/red-3-computation-replaced.txt`。
- 层：migration。
- 根因：内部状态的键里只有计算的 id，没有目标；状态属于（id，目标）这一对。运行时 id 与目标由一条绑定钉在一起，所以看不出来。只有迁移能让同一个 id 换目标，而它重算前只清缓存一类的键族，`StateMachine`、`Application`、`Transform` 的状态有意留着，没有区分「同一个计算重算」与「id 换了主人」。
- 最近的现有测试（路径）：`src/migration/v2_column_promotion_and_takeover_wbtest.mbt` 的 `TakeoverWithBackfill (incl. discard-and-rebuild compat & Properties multi-column) …`：新的计算接管已有的列与记录，两库；库里没有同一个 id 留下的状态。应负责的 lane：wbtest。
- 逃逸证明：在 `2b96e69` 的检出里，`bash scripts/escape-proof.sh src/migration 2b96e69 '*TakeoverWithBackfill (incl. discard-and-rebuild*'` → `ESCAPE-PROOF: green`，native 与 js（`E/nearest-2b96e69.txt`）。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：既有测试枚举「同一对（id，目标）重算」与「新 id 接管」，没有「同一个 id，另一个目标」。
- 要补的覆盖（层、推导方法、目标文件）：`src/migration/computation_replaced_wbtest.mbt`，两库。
  - 每一种状态键各放一条，属主取这个 id 与两个形近的 id；全局、列、属性组、状态机、异步、实体、关系各移一次目标，直接移与隔一个版本，整体与分批。清掉的恰是这个 id 的、除计数器以外的全部。
  - 同一对（id，目标）重算：`StateMachine`、`Application` 的状态留着；属性组的列换个次序仍算同一个目标。
  - 端到端：状态机与 `Transform` 移动之后，结果与在空库上声明相同；两个 `Transform` 互换记录。
- 类别普查（修复后；B）：键族取自 `@storage.InternalStateFamily`。

  | 键族 | 换目标时 |
  |---|---|
  | `JoinItem`、`Sum`、`Average`、`BooleanCounters`、`RealTime`、`Extremum`、`ProjectionKey`、`ProjectionSource` | 清 |
  | `StateMachine`、`TransformSource`、`TransformIndex`、`Application` | 清（原来留着） |
  | `SequenceCounter` | 不清：属主是序列名，不是计算的 id |

  名单是手写的（`computation_state_families`）。枚举新增一族时要在这里决定；上面第一项测试按枚举逐种放状态，只在测试的名单补上新的一族之后才会看到它。
- 持久化的旧数据：删掉的计算留下的状态不在删的那次迁移里清，等同一个 id 再次声明时清（`30bd94de` 起改为在删的那次就清，见 `2026-12-24-state-of-an-undeclared-computation-cleared-without-a-word.md`）。以前的迁移已经让新计算接着用了旧状态的，框架认不出来，要去掉再声明一次。
- red-first 证明（修复后；命令与结果）：在 `248dadb` 的检出里 `bash E/proof.sh 248dadb …`，本条的四块（`a computation that moves …`、`a state machine that moves …`、`a Transform that moves …`、`two Transforms that trade …`）都是 `ESCAPE-PROOF: red [test-failure]`，native 与 js。修复后：`E/green.txt`。变体 S01–S08、S15。
- 最小 schema 复现（下游报告时必填）：不适用（该任务的验收查出）。
- 依赖缺陷（仅 C2）：不适用。
