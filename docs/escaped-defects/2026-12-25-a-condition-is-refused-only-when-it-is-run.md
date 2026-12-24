# A condition of a computation, a timer, a lock or an index was refused only when it was run

```escaped-defect
issue: #23
tier: full
mechanism: compile-validation
module: core
lanes: compile
status: closed
fix-commit: 111332bcb46672ff5d88c3e38c78702f6ef0ef80
```

登记表里的编号是 OOS-109（`docs/write-surface-closure/write-surface-closure-review.md`）。不另开 issue。`2026-12-24-a-get-of-a-relation-returns-every-link.md` 修了视图与策略的条件，这里是其余的位置。

## Escaped defect

- 症状。条件写在视图与策略之外的地方时，`Schema::compile` 只查路径的第一段：
  1. 没有一行能拿来问的条件编译通过，之后 `setup` 报错，或者有关的记录每次写入、外部过程每次结算、交互每次派发都报错。
  2. 计算与序列的条件里有一条走进 JSON 列的路径，或与 null 比大小，或来源是关系时，同一个条件里的 `Exists`、`NotExists`、`HierarchyMatch`、一边在别的记录上的 `FieldRef` 恒不成立。`Count` 是 0，不报错。`Any`、`Every` 里前三种总是这样。
- 证据：`src/core/condition_places_test.mbt` 在 `c3e3e64b` 上失败，逐个位置列出放过了哪些条件。
- 层：core（声明的检查）。
- 根因：条件由谁执行因位置而异，编译期没有一处知道。计算遇到存储不会编译的条件时改在内存里求值，而内存里的求值器对查库的几种条件一律答「不成立」。
- 最近的现有测试：`src/core/condition_compile_test.mbt` 的 `a condition that no row can be asked does not compile, as a view or a policy`。应负责的 lane：compile。
- 逃逸证明：@@ESCAPE-109@@
- 逃逸类别与子类：B1 缺维度。
- 类别依据：测试机制正常，缺「条件写在哪里」这一维。
- 修复：`validate_condition_places` 列出全部这些位置，用视图与策略同一处判断 `RecordPaths::match_problem`，另给一个参数说明条件怎样执行（`ConditionUse`）：由数据库；由数据库为加锁而查；在内存里；由索引。
- 要补的覆盖：`src/core/condition_places_test.mbt`：20 个位置 × 20 种条件，写明每个位置拒绝哪些；关系作来源时路径能走多远；`HierarchyLock` 的五种 `parent_key`。
- 类别普查（修复后）。「试过」是在 SQLite 上逐个写条件、装库、写入、派发、结算，对照编译的答案：

  | 位置 | 条件怎样执行 | 依据 |
  |---|---|---|
  | 七种聚合、`KeyedProjection` 的来源、`RecordDep`、`ScopedSequence` 与 `ScopedSequenceInitializer` | 数据库；有 JSON 路径、与 null 比大小、来源是关系时在内存里 | `Count`、`KeyedProjection`、`RecordDep`、两种序列试过；其余六种聚合只试过错误的条件，JSON 与混合的条件没有逐个试，用的是同一个函数 |
  | `Any`、`Every` | 内存；自己没有 JSON 与 null 时，经关系的 `FieldRef` 由数据库 | 试过 |
  | `ScheduledTriggerSpec`、`trigger_match`、`settle_host_match` | 数据库 | 试过 |
  | `MatchLock`、`HierarchyLock` | 数据库；不支持字符串匹配 | 试过 |
  | `IndexSpec` 的 `where_clause` | 索引 | 试过 |
  | 状态机的 `trigger_match`、`host_match`、`initial_state_rules`，`OutboxSpec` | 对事件在内存里求值，路径不通的当作没有值，不检查 | 试过 |
  | `CheckConstraint` | 用自己的 `ScalarExpr`，不是这种条件 | 只读过代码 |

  编译仍看不到的：自定义类型的列与值比较，而编解码器没有给出这个运算；索引的条件用 `Contains`、`StartsWith`、`EndsWith`，SQLite 上 `setup` 报错（PostgreSQL 没有试）。

  以前能执行而现在拒绝的写在升级说明第 7.4 节。依赖层级视图的计算会过时，是另一条，登记为 OOS-110。
- 既有测试：没有改。第一版误拒了走进 JSON 列的路径，由不连 PostgreSQL 的 7 条旧测试发现。
- red-first 证明：@@RED-109@@
- 最小 schema 复现：在测试文件里。
- 依赖缺陷（仅 C2）：不适用。
