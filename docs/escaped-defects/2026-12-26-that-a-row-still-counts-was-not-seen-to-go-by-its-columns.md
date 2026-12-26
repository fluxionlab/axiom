# 问「这一行自己还算不算数」，没有当成凭它的列

```escaped-defect
issue: #63
tier: full
mechanism: incremental-derivation
module: plan, engine, locks
lanes: wbtest, pg
status: closed
fix-commit: 827192e80b2d0de34ee29c020ce52b78df33d307
```

## Escaped defect

- 症状：同一个条件，写 `谁.is_live(这一行自己的 id)` 与直接写它的列，结果不同。上一次修的（`2026-12-26-a-row-as-it-was-was-asked-about-as-it-is.md`）只让求值看对了那一行；「写了哪一列要重算什么、要锁什么、要再问什么」仍旧看不出 `is_live` 凭这一列。
- 证据（SQLite 与 PostgreSQL 相同；数字取自 `whether the row still counts comes to the same…` 在两个旧提交上的失败信息）。最后存下的数不对而派发答「办成了」的在前：

  | 写在哪里 | `fcafc32d` | `98a84966` |
  |---|---|---|
  | 行的检查，凭查上来的列 | 悄悄写错：上限改到 1，存着的行是 4，照样办成；该拒绝 | 相同 |
  | 规则算出的新值，决策读过那一列 | 悄悄写错：存下 8；直接写列时中止，仍是 0 | 相同 |
  | 合计 `count`、`sum` | 悄悄写错：存下 2，应是 1；存下 30，应是 10 | 派发中止：`writes what is not held` |
  | 合计 `latest`、`earliest` | 派发中止 | 派发中止 |
  | 关门的集合 | 见 `2026-12-26-a-row-came-in-behind-a-door-that-was-shut.md` | 同左 |
  | 没有写关门的集合、决策读的一批 | 数是对的，改那一列的派发少锁了上面一行 | 相同 |
- 影响：规则、检查与合计照声明写的结果不成立；中止的那些，正确的操作办不成。
- 层：计划（`src/internal/plan`），以及问它的引擎、锁、落库。
- 根因：「这个表达式凭这一行的哪些列」有十处各自回答，每处自己走一遍表达式，都不进 `is_live` 问的条件。上一次修了求值，没有找出还有谁要读懂这种写法。
- 修复：只留一处回答，`src/internal/plan/own_columns.mbt`：对表达式的每一种逐种写出，没有兜底的分支；名字、套一层、代谁行事的引用都算进去。重算、锁、行的检查再问、决策读过之后又变、几条规则碰在一起，都问它。
- 界线（设计上收窄）：留着的结果只能凭那一行自己。问自己算不算数、凭自己的列，准；凭别人、算出来的列、时间、设置的，打开时拒绝。行的检查凭自己算出来的列仍准，那一列变了会再问。
- 最近的现有测试：`src/internal/examples/writes/kept_right_wbtest.mbt` 的 `a total and a check of a row that go by the row alone stay right`，只有「一次派发改一行」，而且同一行上另有一个直接写列的合计，替它触发了重算与锁。
- 逃逸证明：这条测试在 `98a84966` 上通过。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：缺「谁在读这个条件」这一维，也没有让两种说法各自单独成一个应用。
- red-first 证明：`AXIOM_LAYERS=1 bash scripts/escape-proof.sh src/internal/examples/writes 98a84966 '<名字>'`，下面五条都是 `red [test-failure]`，修复后 `green`：
  - `whether the row still counts comes to the same*`
  - `whether the row still counts is told rightly while many*`
  - `what a rule makes of a column by whether*`
  - `what a decision went by is watched alike*`
  - `of two rules in no order it is told that they meet*`
- 最小 schema 复现：`src/internal/examples/writes/said_twice_wbtest.mbt`。
- 依赖缺陷（仅 C2）：不适用。

## 类别普查

一格一个应用，同一个条件说两遍，逐格比答复、存着的数、变更记录的每一行；写不出直接写法的，与从现有的行重算的比。

| 写在哪里 | 自己存着的列；小组；套一层 | 查上来的列 | 自己的合计 | 所指的别人 |
|---|---|---|---|---|
| `count`、`sum`、`latest`、`earliest` 的筛选；`latest` 的取值与次序 | added，相同 | 打不开 | 打不开 | 打不开 |
| 行的检查 | added，相同 | added，对 | added，对 | 打不开 |
| 写了关门的集合 | added，相同 | 打不开 | 打不开 | 打不开 |
| 没有写关门的集合、决策读的一批 | added，相同 | added，对 | added，对 | added，对 |
| 来的一行要是唯一的一行（`has` 取反） | 打不开；直接写列可以 | 打不开 | 打不开 | 打不开 |
| 规则算出的新值 | added，相同 | added，对 | added，对 | added，对 |

每格走过：改这一行（算数与不算数两个方向）、改上面一行、生与删、上面一行的上限改变；合计另有「两行并列、两条规则各使一行不算数，合起来才变」，记录里两条规则都在。

逐处改坏：把唯一的一处改回看不进 `is_live`，六条变红；叫它的各处各自单独改成不叫，除下面四处都变红。

| 没有变红的 | 为什么 |
|---|---|
| `has` 取反时的锁 | 打开时就拒绝，遇不到 |
| `sum` 加的数 | 只能是一列，写不出条件 |
| 某类人的 `live` 里问同一类人 | 一个实体只能是一类人，另一类打不开 |
| 「往自己上面加」的判断 | 加的那个数另外求一次值，求值时读的每一列都记下，碰在一起由那里发现 |
