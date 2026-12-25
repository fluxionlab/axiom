# The default of a dictionary is not read

```escaped-defect
issue: #23
tier: full
mechanism: compile-validation
module: core, storage, migration
lanes: compile, facade-e2e, wbtest, pg
status: closed
fix-commit: 4337db1b
```

登记为 OOS-150。升级时怎么改见 `docs/write-surface-closure/upgrade-notes.md` 第 7.1、3.1、8 节。

## Escaped defect

- 症状：没有计算的字典声明了 `default_value`，没有写过时到处读到空；比较设置以缺省值为预期不成立；缺省 5 增量 1 得 1；迁移改了缺省值，读它的计算不动。
- 证据（测试输出）：红测试在 `c8a846bf` 上的结果，见下面的 red-first 证明。
- 层：storage（`get_global_value` 与 `get_global_value_in_tx`）、migration（重算计划）、core（值与类型）。
- 根因：字典的值只从 `_RealDictionary_` 的行来，没有行就是空；声明的缺省值只有极值算子在没有来源行时去取，没有计算的字典没有任何一处去取。迁移的重算计划只从计算与视图的变化算起，字典的变化只列在差异里。
- 修法：
  - 缺省值不存进库。`ERStorage` 建立时按声明算好没有计算的字典各自的缺省值，两个读函数在没有行时给出它。所有读取都经过这两个函数，不另外改各处。
  - 比较设置与增量自己锁行，另改：没有行时从缺省值算起；事件的旧值是缺省值。
  - 缺省值怎样变成存储的值，与列用同一个函数（`default_sql_value`）；极值算子原来自己的一份删去，改用 `dictionary_default`。
  - 迁移：没有计算的字典缺省值变了，或带着缺省值改了类型，把 `dict:<名字>` 记为已变，读它的计算随依赖图重算。
  - 编译拒绝不是这个类型的缺省值。计算不是极值的字典写缺省值，仍拒绝。
- 没有采用：安装与迁移时把缺省值写成一行。那样库里多一份，之后改缺省值时分不清那一行是当初的缺省值，还是动作写的。
- 「没有行」与「行里是空」：没有计算的字典上，两者分得开。只有框架内部状态的加锁会留下空的占位行，它的键以 `__axiom_` 开头，不能声明成字典；增量的占位行在同一条写里就换成数。所以写过空的读到空。
- 最近的现有测试：`src/storage/atomic_test.mbt` 的 `GlobalKey` 几段（没有行时的读、比较设置与增量）。
- 逃逸证明：`bash scripts/escape-proof.sh src/storage c8a846bf 'storage.atomic*'` → `ESCAPE-PROOF: green`。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：字典的测试都没有声明缺省值；声明了的只有绑着极值算子的。没有「声明了缺省值 × 没有写过」这一维。
- 要补的覆盖：`src/dictionary_default_test.mbt`（各处读取；八种写；每种类型的值）、`src/migration/dictionary_default_migration_wbtest.mbt`（九种改法，其中两种先把旧的缺省值写进去）、`src/core/declarations_without_effect_refused_test.mbt`（每种类型合与不合），前两个两种库。
- 类别普查：取全局值的地方是 `src/*/pkg.generated.mbti` 里的 `get_global_value` 与两种原子写。

  | 地方 | 状态 |
  |---|---|
  | 条件、动作、`after_dispatch`、审计、`post_commit`、业务事务、`Controller`、计算的依赖与上下文 | covered |
  | 策略、`RecordMutationSideEffect`、只读副本、`ManagedRuntime` | 读码：同一对读函数，没有单独的测试 |
  | 动作的比较设置与增量 | covered |
  | 有计算的字典：调度器的 `setup` 与当前值、状态机迁移 | 不变：这些键没有登记缺省值 |
  | 框架内部状态（序列、计时器、外部过程的结算标记） | 不变：键以 `__axiom_` 开头 |
  | 条件语言里取全局值 | 没有这样的写法 |
  | 列的缺省值与类型不合 | debt：OOS-98 |
- red-first 证明：修复之前这种声明编译不过，所以先单独放开那条拒绝（`c8a846bf`），再在它上面跑，native：`bash scripts/escape-proof.sh src c8a846bf '*dictionary without a value*'` → `red [test-failure]`，2 个全部失败；`src/migration` 的 `'a migration that changes the default*'` → `red [test-failure]`，1 个失败。类型不合的那条在 `c8a846bf` 上直接跑 `src/core/declarations_without_effect_refused_test.mbt`，失败。
- 检查后补改（测试 `6ccea3f4`，修复 `4f2f6888`）：
  1. 缺省从 `9007199254740992` 改成 `…993`，差异里没有，读它的计算不重算。根因：`Json` 的相等只比浮点数，清单逐处拿它比。改成比签名用的文本（`is_same_json`）：一个数不管怎样写，只有一种文本，键排好序，所以比的是值。清单里直接比 `Json` 的都改了：列与字典的缺省值、自定义类型的参数、机密标记、视图与合并的条件、自然键、保留期、关系的布局、二级索引。视图条件的一处同样出过错：条件换成相邻的数，数视图的 `Count` 不重算，红测试里有。待批准的差异本身仍用派生的相等比，由两端的模型哈希守住。
     同一个 schema 不会因此多报：`src/migration/older_manifest_wbtest.mbt` 里是 `main`（`5aac9038`）写下的清单原文，与新代码比，差异为空，换一种写法写数、换键的先后也为空；`src/migration/same_json_wbtest.mbt` 逐对比数与对象的各种写法。`e225a675` 写下的另外试过一次：数在 2^53 以内，差异为空；超过的，它存进清单的就是舍入后的数，会报出来。
  2. 由极值算子算的字典，改了缺省值不重算（原来就有）。没有行时库里存的就是缺省值，所以把那个计算列进重算。
  3. `Decimal` 的字典，比较设置的预期写 `1.5`、读到 `1.50`，不成立。改为按数值比，整数与 `Decimal` 之间也是。记录的列不经过这里：两边先按列的位数编码。
  4. `String`、`Id` 的缺省值写成数的，编译拒绝；以前与列一样存成文字（列的见 OOS-98）。
  5. `src/storage/atomic_test.mbt` 的 Race B、Race E 各加了声明缺省值的字典：增量先插入缺省值，是新的一条路。
  6. red-first：`bash scripts/escape-proof.sh --target native <包> 0d19132d <名字>` → 都是 `ESCAPE-PROOF: red [test-failure]`：`src/migration` 的 `'a migration*default*'`（2 个全部失败）与 `'a migration sees that*'`，`src` 的 `'a dictionary is set where*'`，`src/core` 的 `'the default of a dictionary*'`（各 1 个，失败）。竞争的两条没有红证明：它们补的是覆盖，加上时就是绿的。
- 持久化格式：不变。缺省值原来就在迁移清单里。
- 最小 schema 复现（下游报告时必填）：不适用（普查发现）。
- 依赖缺陷（仅 C2）：不适用。
