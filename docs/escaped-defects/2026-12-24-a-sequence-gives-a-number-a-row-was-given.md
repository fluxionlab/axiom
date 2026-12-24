# A sequence gives a number that a row was given already

```escaped-defect
issue: #23
tier: full
mechanism: event-folding
module: computations, runtime
lanes: contract, pg, facade-e2e
status: closed
fix-commit: 31a05117
```

写面关闭那一项登记的 OOS-21。

## Escaped defect

- 症状：声明了 `allow_manual_value` 的序列收下行自己带的号，计数器不动，以后又给出同一个号。
- 证据（`cb308808`）：序列给过 1，一行自己带 5，之后给出 2；`Transform` 一次建三行，号依次是空、2、空，得到 1、2、2。
- 层：computations（`ScopedSequence`）与 runtime（调度器）。
- 根因有两处，缺一处都修不好：
  - `apply_event` 只核对给定的号是不是有限的数，不动计数器；
  - 调度器先给这次传播里所有没有值的新行发号，之后才处理建行的事件。同一次里带着的号，发号时还没有看见。
- 最近的现有测试：`src/computations/scoped_sequence_contract_test.mbt`、`scoped_sequence_host_boundary_test.mbt` 与两份参照模型。它们把旧行为写成了预期（「WITHOUT burning counter」），模型里收下给定的号时也不动计数。
- 逃逸类别与子类：A5 判定器缺口。
- 类别依据：参照模型与被测的实现有同一个错误，差分比较看不出来。

## 修复

在 `71d66c87`；`31a05117` 改正了它的一处过头。

- 收下给定的号时，把那个作用域的计数器推到不小于它，在计数器的行锁之下，与发号用同一把锁；计数器只升不降。还没有计数器的作用域，起点与发号时相同（`initial_value`、`initialize_from`）。
- `ComputationHandle` 多一个有默认实现的 `applies_creations_first`；序列答「是」，调度器就先处理这次的建行事件，再给没有号的行发号。于是空、2、空得到 3、2、4：给定的号不变，发出的号都在它之后。
- 给定的号不按 `step` 对齐，之后是「给定的号加 `step`」，与 `initialize_from` 相同。`Float` 列按不大于它的整数算；大于等于 2^63 的，没有计数器能越过，报错。
- 行自己带号而作用域是空的，照旧收下：它不属于任何作用域，没有计数器要动。作用域之后才补上的（例如之后才连上关系），计数器不知道这个号，与以前相同。作用域有值而编不成的（例如空的引用 `id`），以前收下，现在与不带号的行一样报错。
- 事后更新行上的号本来就不允许（`accepts_manual_value` 只管建行），所以只有建行一处。

**测试**：`src/given_sequence_number_test.mbt`：19 次写依次进行，给定的号高于、低于计数器，先于计数器，低于 `initial_value`，与 `initialize_from` 一起，不是整数；同一次里带号与不带号的四种排法；PostgreSQL 上 12 个派发同时写同一个作用域，四轮，没有重号，之后的号大于全部；放不下的号；没有作用域的行。两份参照模型与旧预期改成新规则。

**red-first 证明**

命令是 `bash scripts/escape-proof.sh --target <t> src <ref> "sequence:*"`，修复前 `cb308808`，修复后是本分支改完的代码；native 与 js 结果相同。

| 测试 | 修复前 | 修复后 |
|---|---|---|
| `sequence: the numbers after…` | red：`Sqlite, write 2: [1, 2, 5], not [1, 5, 6]` | green |
| `sequence: a given number is not given again…` | red：`a number is there twice, Sqlite, book 0: [1, 2, 2]` | green |
| `sequence: a given number that no counter can pass…` | red | green |
| `sequence: numbers that are given while…`（PostgreSQL） | red：之后给出的 9 小于已有的 1000 | green |
| `sequence: a row with a number of its own needs no scope` | green | green；修复的第一稿（`71d66c87`）上是 red，由 `31a05117` 改正 |



**类别普查**

| 计数器从哪里动 | 状态 |
|---|---|
| 发号、批量发号 `reserve_sequence_range` | 原来就对 |
| 收下给定的号 | covered |
| `initialize_from` 起算 | 原来就对，两条路现在用同一个函数 |
| 迁移的 `ScopedSequenceSeed` | 取现有行里最大的，原来就对 |
| 迁移重建 `Transform` 的行，行里带着给定的号，而序列自己没有变 | **没有改**：读代码所见，迁移写行不经过调度器，这次审批里也没有 `ScopedSequenceSeed`，计数器不动；没有运行验证 |
