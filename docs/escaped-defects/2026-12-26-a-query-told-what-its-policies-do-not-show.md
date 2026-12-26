# A query told what its policies do not show

```escaped-defect
issue: #63
tier: full
mechanism: admission-policy
module: check, read, model, plan
lanes: wbtest, compile, pg, fuzz
status: closed
fix-commit: 2321f5a694b63355abb445a8131aeb8a3b44ca06
```

## Escaped defect

- 症状：策略用 `shows` 说明给看哪些列。查询直接交出一个没给看的列，应用照常打开，来者拿到真值，也没有任何提示。查询不交出这一列，只用它来选行、排序或计算时，来者换着参数问几次，或者看哪些行回来了，同样推得出它的值。
- 证据：`23b94162` 上，策略只给看 `times`，查询写 `shows("glow", …)`，打开成功。读库测试随机造出的 640 条查询里，有 197 条用到了没给看的列，全部照常打开。
- 影响：每一条用到没给看的列的查询，包括等待用的查询。写声明的人以为策略已经挡住。
- 层：打开时的检查（`src/internal/check`）。读库一侧（`src/internal/read/look.mbt`）只在两处按策略判断：可以不给的参数、来者选的次序。
- 根因：声明的说明写着「没有写 `shows_if_visible` 的列，每条策略都给看，打开时检查」，读库的代码依此直接交出真值，而这条检查从来没有写。条件、次序与计算用到的列，连说明也没有。
- 修复：谁能知道什么，只由策略一处说了算。下面普查表里的写法在打开时一律拒绝，写死的常量条件也拒绝，因为回来的每一行都说明它满足那个条件。拒绝的话写明是哪个查询、哪一列、哪条策略没给看，并给出改法：把条件搬进策略的 `allows(..)`，或在策略里给看，或写 `visible_or(..)`。参数可以不给的条件与来者选的次序仍在派发时判断，来者的策略没给看就答 `filter_not_allowed`。
- 最近的现有测试：`src/internal/read/both_ways_wbtest.mbt` 的 `both ways`。
- 逃逸证明：这条测试的辅助文件随修复改过，拿现在的测试跑修复前的代码编译不过，所以检出 `23b94162` 用当时的测试跑：`moon test --target native src/internal/read -F 'both ways*'` → 全过，而它造的查询里有 197 条在泄露。
- 逃逸类别与子类：A5 判定器缺口。
- 类别依据：随机造的查询已经走到了这种写法，参照只比对选出哪些行、交出什么值，对「这一列该不该由他知道」什么也不说。
- 类别普查（查询能让来者知道一列的各种途径）：

  | 途径 | 修复前 | 状态 |
  |---|---|---|
  | 直接交出一列；交出引用指向的那一行的版本 | 打开 | added：`hands_over_hidden` 等三个例子 |
  | 几条策略里只有一条给看 | 打开 | added：`hands_over_hidden_by_one` |
  | 条件、次序、计算出来的值用到这一列，常量条件在内 | 打开 | added：`goes_by_hidden`、`goes_by_hidden_always` |
  | 问另一张表有没有、有几行，按那边没给看的列 | 打开 | added：`asks_hidden_beside` |
  | 用 `is_live(..)` 问某人还算不算数，而那取决于没给看的列；由来者点名的人一律拒绝 | 打开 | added：`asks_who_counts`、`asks_who_counts_named` |
  | `only_by` 的策略只给已经有那个值的人，查询却不问那个值 | 打开 | added：`value_not_asked`、`value_not_asked_of_an_id` |
  | 只用来排除的策略（`only_to_exclude`）被用来放行，或按参数去试 | 打开 | added：`excludes_nothing`、`excludes_by_argument` |
  | 策略什么都没给看，只许计数，查询却交出行 | 打开 | added：`hands_over_rows` |
  | 同上，不交出任何列，但下一页的游标文本里带着行的 id | 交出 | added：`where nothing is shown the rows are only counted` |
  | 用 `has(..)` 问有没有一行，不管来者看不看得见 | 编译得过 | added：只能写在策略里，查询里编译不过（`scripts/must-not-compile/src/refused/rows.mbt`） |
  | 等待用的查询，不单独列在模块里 | 打开 | added：`waits_for_hidden` |
  | 参数可以不给的条件、来者选的次序 | `filter_not_allowed` | covered，另证它不因那一行在不在而不同：`what he may not go by is refused alike for every row` |
  | 游标里的排序值 | 个人数据只留行 id 与是否已删除 | covered：上面的检查之后，别的排序值只会是给看的列 |

- 每个打不开的例子旁边都有一个照改法改完能打开的例子。改完以后来者确实推不出来，由 `nothing that comes back tells of a column that is hidden` 在两种数据库上证明：只改没给看的那一列，每一页、游标与计数都不变；对照是改给看的列时会变。
- 随机比对也补上了：生成器现在守这些规矩，另外专门造应当拒绝的查询。`a query made up is refused if it lets something out, and only then` 用 4000 个种子核对「拒绝」与「真会泄露」一致，两个方向都看。
- red-first 证明：

  | 命令 | 修复前 | 修复后 |
  |---|---|---|
  | `bash scripts/escape-proof.sh src/internal/examples/checks 23b94162 'each is opened*'` | `red [test-failure]`，列出上表的例子都打开了 | `green` |
  | 随机那一条：在修复后的代码上从名单里去掉这组检查 | 红 | 绿 |

  `src/internal/read` 的新测试用到随修复加入的依赖，拿到修复前的代码上编译不过，不能当红的证据，所以随机那一条用去掉检查的办法。
- 不拒绝的两处，是有意的：只用来排除的策略里，连接两张表的条件可以用那边没给看的列，屏蔽名单一类的声明非这样写不可；参数的 `visible_by=` 可以用只许计数的策略，来者得到的只是「没有这一行」。
- 最小 schema 复现：`src/internal/examples/checks/shown_wbtest.mbt`。
- 依赖缺陷（仅 C2）：不适用。
