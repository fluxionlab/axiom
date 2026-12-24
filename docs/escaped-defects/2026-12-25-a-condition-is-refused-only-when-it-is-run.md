# A condition of a computation, a timer, a lock or an index was refused only when it was run

```escaped-defect
issue: #23
tier: full
mechanism: compile-validation
module: core
lanes: compile
status: closed
fix-commit: 959a6b0e964fb05cf0b772b8bf16cb2229fa5e2f
```

登记表里的编号是 OOS-109（`docs/write-surface-closure/write-surface-closure-review.md`）。不另开 issue。`2026-12-24-a-get-of-a-relation-returns-every-link.md` 修了视图与策略的条件，这里是其余的位置。

## Escaped defect

- 症状。条件写在视图与策略之外的地方时，`Schema::compile` 只查路径的第一段：
  1. 没有一行能拿来问的条件编译通过，之后 `setup` 报错，或者有关的记录每次写入、外部过程每次结算、交互每次派发都报错。
  2. 计算的条件在内存里求值时，一边在别的记录上的 `FieldRef` 恒不成立，`Count` 是 0，不报错。`Exists`、`NotExists`、`HierarchyMatch` 在每一种聚合里都是这样，只有宿主后建、从头算的那一次是对的。
- 证据：`src/core/condition_places_test.mbt` 在 `c3e3e64b` 上失败，逐个位置列出放过了哪些条件。
- 层：core（声明的检查）。
- 根因：条件由谁执行因位置而异，编译期没有一处知道。计算要不要在内存里求值，随条件的内容、来源的种类、按什么找到它的行而定，而内存里的求值器对要查库的几种条件一律答「不成立」。
- 最近的现有测试：`src/core/condition_compile_test.mbt` 的 `a condition that no row can be asked does not compile, as a view or a policy`。应负责的 lane：compile。
- 逃逸证明：`bash scripts/escape-proof.sh src/core 7c54ace975467484f9965fb524c2738222b195c8 'a condition that no row can be asked does not compile, as a view or a policy'` → `ESCAPE-PROOF: green`。那个测试只问了视图与策略。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：测试机制正常，缺「条件写在哪里」这一维。
- 修复：`validate_condition_places` 列出全部这些位置，用视图与策略同一处判断 `RecordPaths::match_problem`，另给一个参数说明条件怎样执行（`ConditionUse`）：由数据库；由数据库为加锁而查；由聚合，先由数据库、之后逐行；在内存里；由索引。聚合用哪一种，由 `RecordPaths::links_of` 按连接存在哪里定。
  - 先后两个提交：`111332bcb46672ff5d88c3e38c78702f6ef0ef80` 与上面的 `fix-commit`，后者更正前者对聚合的判断。
- 要补的覆盖：`src/core/condition_places_test.mbt`：21 个位置 × 20 种条件，写明每个位置拒绝哪些；9 种聚合 × 13 种找到行的办法 × 6 种条件；关系作来源时路径能走多远；`HierarchyLock` 的五种 `parent_key`。
- 类别普查（修复后）。「试过」是在 SQLite 上逐个写条件、装库、写入、派发、结算，对照编译的答案：

  | 位置 | 条件怎样执行 | 依据 |
  |---|---|---|
  | `KeyedProjection` 的来源、`RecordDep`、`ScopedSequence` 与 `ScopedSequenceInitializer` | 数据库；有 JSON 路径、与 null 比大小、来源是关系时在内存里 | 试过；初始化器读关系没有试 |
  | 七种数值聚合，按全部行、相等的列、来源行上的外键找到行 | 先由数据库、之后逐行；有 JSON 路径或与 null 比大小时在内存里 | 试过 |
  | 七种数值聚合，按宿主上的外键、有自己的表的连接、过滤关系、合并关系的输入 | 内存；`Summation` 按宿主上的外键时由数据库 | 试过 |
  | `Any`、`Every` | 内存 | 试过 |
  | `ScheduledTriggerSpec`、`trigger_match`、`settle_host_match` | 数据库 | 试过 |
  | `MatchLock`、`HierarchyLock` | 数据库；不支持字符串匹配 | 试过 |
  | `IndexSpec`、`UniqueConstraint` 的 `where_clause` | 索引 | 试过 |
  | 状态机的 `trigger_match`、`host_match`、`initial_state_rules`，`OutboxSpec` | 对事件在内存里求值，路径不通的当作没有值，不检查 | 试过 |
  | 准入条件的 `predicate` | 对派发的内容在内存里求值，不问记录，不检查 | 只读过代码 |
  | `CheckConstraint` | 用自己的 `ScalarExpr`，不是这种条件 | 只读过代码 |

  九种聚合共 1643 格（找到行的办法 × 条件，含后续更新），把开着与关着这项检查的结果逐格比：原来对的都能编译，原来报错或悄悄错的都拒绝。例外三类：自定义类型与值比较，见下；对多的关系当列用，`IsNull` 恒真，有意拒绝；`Exists` 与层级只在从头算时对，有意拒绝。

  编译仍看不到的：自定义类型的列与值比较，而编解码器没有给出这个运算；索引的条件用 `Contains`、`StartsWith`、`EndsWith`，SQLite 上 `setup` 报错（PostgreSQL 没有试）。

  以前能执行而现在拒绝的写在升级说明第 7.4 节。依赖层级视图的计算会过时，是另一条，登记为 OOS-110。
- 既有测试：没有改。第一版误拒了走进 JSON 列的路径，由不连 PostgreSQL 的 7 条旧测试发现；第二版没有分聚合按什么找到它的行，既误拒又漏放，没有旧测试发现，是逐格比较查出来的。
- red-first 证明：修复前的参照是合入的 `7c54ace9`，在 `e9f5ab83`（并入 `6a3a44e2` 之前）的树上取；更新的测试树用到后来的接口，换到这个参照上编不过。native 都是 `ESCAPE-PROOF: red [test-failure]`，js 待补。

  | 命令（`bash scripts/escape-proof.sh --target <native\|js>` 之后） | 修复前失败 |
  |---|---|
  | `src/core 7c54ace975467484f9965fb524c2738222b195c8 'a condition that cannot be asked where it is declared does not compile'` | 逐个位置列出放过了哪些条件 |
  | `src/core 7c54ace975467484f9965fb524c2738222b195c8 'what a condition of an aggregation may ask depends on where its links are'` | 聚合的条件 |
- 最小 schema 复现：在测试文件里。
- 依赖缺陷（仅 C2）：不适用。
