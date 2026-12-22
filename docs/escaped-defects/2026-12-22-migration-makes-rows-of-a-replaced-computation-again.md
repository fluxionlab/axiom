# A Transform that takes the place of another computation on a record made its rows next to those already there

```escaped-defect
issue: #23
tier: full
mechanism: migration-state
module: migration
lanes: wbtest, pg
status: closed
fix-commit: 926e60e
```

本条是写面关闭任务（`docs/write-surface-closure/`，下称「该任务」）的执行结论，对应评审账本 N-105 与 N-106，在该任务 M-04 第 (6c) 步的迁移一侧修复。分两次：`7a2c1d1`（换了 id），`926e60e`（id 相同，前一个没有记下自己的行）。同一步另有一条说状态而不是行：`2026-12-22-migration-hands-on-state-of-an-earlier-target.md`。

修复与跟踪：按该任务价值判断 P-13，跟踪去向是该任务的设计与评审账本，不开 issue、不在 issue 上评论。

证据目录：`docs/write-surface-closure/evidence/cycle-53/lane-b/`，下面简写为 `E/`。

## Escaped defect

- 症状：记录 `E1` 由一个计算产出，新版本换成一个由数据产出的 `Transform`。
  1. 新的 `Transform` 换了 id：迁移报成功，每一行都多出一份，2 行变 4 行。旧的一份再也没有计算管。目标是关系，或行的 id 由输出给出时，迁移撞上唯一约束。
  2. id 没有换，但前一个按事件产出（或是 `Custom`、`KeyedProjection`，或由后台任务写入）：同样多出一份或撞上唯一约束。
- 证据（测试输出、数据库行）：`E/probes/item7-and-deleted-patch-b74ac23.txt` 的 `renamed on its record` 各行；`E/probes/track-changes.txt`；`E/red-3-computation-replaced.txt`、`E/red-4-rows-without-account.txt`。
- 层：migration。
- 根因：由数据产出的 `Transform` 在自己的 id 之下记着每个来源产出了哪些行，重算时据此对齐。别的计算不留这份记录，换了 id 就读不到前一个的。迁移重建一个记录之前，没有问过「已有的行是谁产出的、有没有记下」。
- 最近的现有测试（路径）：`src/migration/v2_column_promotion_and_takeover_wbtest.mbt` 的 `TakeoverWithBackfill (incl. discard-and-rebuild compat & Properties multi-column) …`：没有计算的记录由 `Transform` 接管，已有的行经审批删掉，两库。应负责的 lane：wbtest。
- 逃逸证明：在 `2b96e69` 的检出里，`bash scripts/escape-proof.sh src/migration 2b96e69 '*TakeoverWithBackfill (incl. discard-and-rebuild*'` → `ESCAPE-PROOF: green`，native 与 js（`E/nearest-2b96e69.txt`）。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：接管只枚举了「前一个版本里没有计算」；「前一个版本里是另一个计算」没有测试。
- 要补的覆盖（层、推导方法、目标文件）：`src/migration/computation_replaced_wbtest.mbt`，两库。
  - 换 id：行与连接重建后与原来相同，应用写进同一张表的行不动；一行没有批准就整个不做。
  - 前一个没有记下自己的行：事件 `Transform`、`Custom`、`KeyedProjection`、异步 `Transform` × 实体与关系 × 同一个 id 与另一个 id。迁移开始之前拒绝，库不变；报错写明计算、目标与走法；照走法分两次迁移，行数恰好正确，之后的事件也对。
  - 对照：没有行；没有东西要重建（计算没改，或改的是别处）；事件来源的由操作者的处理函数重建；身份改变时整表重建。
  - 反方向（数据来源改成事件来源）：旧的记录留着，以后的事件产出的行与从来没有它时相同；再改回来时，目标上还有行就按「没有记下」拒绝，不用那份过时的记录。没有覆盖的情形：行已经全部没有时不拒绝，过时的记录仍被用来对齐；产出不变时结果正确，行自带 id 而两个来源又对调产出时少一行（`docs/write-surface-closure/evidence/cycle-53/lane-b-acceptor/probes/output.txt` 的 `BD1` 各行）。这是 `Transform` 对齐的既有行为，不由本修复引起。
- 类别普查（修复后；B）：能把实体或关系作目标的计算，前一个 → 这一次。

  | 这一次要重建的 | 前一个 | 处理 |
  |---|---|---|
  | 由数据产出、当场写入的 `Transform` | 同一个 id，同一种 | 按自己的记录对齐，既有行为 |
  | 同上 | 另一个 id，同一种 | 按前一个的记录删行，经破坏性审批，再重建 |
  | 同上 | 其余任何一种，或记录的格式读不懂 | 有行就拒绝，没有行就继续 |
  | 同上 | 没有计算 | 接管，既有行为 |
  | 事件来源的、异步的 | 任何一种 | 由操作者批准的处理函数负责，迁移自己不产出行 |
  | 其余由数据产出的（`Custom`、`KeyedProjection`） | 任何一种 | 迁移本来就拒绝重建 |

- 持久化的旧数据：以前的迁移已经多出来的行，没有记录说明是谁的，框架认不出来。去掉这个计算再声明一次，接管会把全部旧行列给审批。
- red-first 证明（修复后；命令与结果）：换 id 的三块在 `248dadb`，没有记录的两块在 `c8616c4`，都是 `ESCAPE-PROOF: red [test-failure]`，native 与 js（`E/red-3-computation-replaced.txt`、`E/red-4-rows-without-account.txt`）。修复后：`E/green.txt`。变体 S08–S14、S16–S22。
- 最小 schema 复现（下游报告时必填）：不适用（该任务执行中查出）。
- 依赖缺陷（仅 C2）：不适用。
