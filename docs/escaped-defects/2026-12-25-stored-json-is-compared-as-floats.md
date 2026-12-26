# Stored JSON is compared as floats

```escaped-defect
issue: #23
tier: full
mechanism: value-codec
module: storage, computations, migration
lanes: facade-e2e, wbtest, pg
status: closed
fix-commit: 71a22ed6
```

登记为 OOS-166（比较并写入）与 OOS-167（序列），合起来就是 OOS-91。升级时怎么改见 `docs/write-surface-closure/upgrade-notes.md` 第 1.3 节与第 5.7 节。

## Escaped defect

- 症状：
  - JSON 列里是 `{"n":9007199254740993}`，预期给 `{"n":9007199254740992}`，`atomic_compare_and_set` 返回 `true`，盖掉别人写的值；`Json` 的字典与它的缺省值同样。
  - 按 JSON 列分组的 `ScopedSequence`，这样的两组共用一个计数器；迁移给已有的行起算时也并成一组。
- 证据（测试输出）：下面的测试在 `b5159c2e` 上的结果。
- 层：storage（比较并写入）、computations 与 migration（作用域的键）。
- 根因：三处各自把 JSON 写成一种固定的文本再比，都用 `Json::number(n)` 丢掉了写下的数字，只剩浮点数。这三处在 `@text` 有按精确值写数的函数之前就有，后来没有跟着改；OOS-91 登记时只读了码，没有构造。
- 修法：
  - 比较并写入直接用 `@text.is_same_json`，删去自己的一份写法。整数与浮点数之间用 `@exact_int.compare`。
  - 作用域的两处不再动数，由 `@text.json_text` 写出精确值。与旧的写法不同的，只有精确值与旧文本所写的不是同一个的数，也就是原来会并错的；别的逐字相同，测试里钉住了 14 种写法。
- 换了键的作用域（`4e6251f3` 红，`81a40b34` 修复）：第一次建计数器时，由 `@text.json_texts_of_earlier_versions` 算出以前的键，从那个计数器的值接着发；派发与迁移的 `Max` 都是。值在建计数器的同一个事务里读，建计数器的仍是原来那一句 `INSERT … ON CONFLICT DO NOTHING`，所以两个同时头一次发号的也不重。第一稿要人在升级前手抄计数器，漏了就悄悄重号，没有采用。代价：旧计数器是几组共用的，可能跳号；新建的库里相邻的两组也会。
- 最近的现有测试：`src/storage/atomic_test.mbt` 里 JSON 的比较，与 `src/computations/scoped_sequence_contract_test.mbt`；用的数都不超过 2^53。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：JSON 的比较与分组有测试，没有「两个数是同一个浮点数」这一维。
- 要补的覆盖：`src/json_numbers_kept_apart_test.mbt`（列、字典、缺省值，各七种数；序列分组；键的文本）、`src/migration/sequence_scope_json_wbtest.mbt`（迁移起算，与旧计数器取大的）、`src/sequence_goes_on_from_older_counter_test.mbt`（从旧计数器接着发；PostgreSQL 上两个同时头一次发号）、`src/internal/text/text_test.mbt`（以前的写法）。除最后一个，都在两种库上跑。
- 类别普查：见 `2026-12-25-two-conditions-that-are-one-float-are-one-index.md` 的表；全仓另由检查者搜过一遍，剩下的就是这三处与那一条里补改的一处。
- red-first 证明：`bash scripts/escape-proof.sh --target native <包> b5159c2e <名字>`，都是 `ESCAPE-PROOF: red [test-failure]`，各 1 个，失败：`src` 的 `'JSON is compared before*'`、`'*one float are numbered apart'`；`src/migration` 的 `'a sequence that comes to rows goes on*'`。从旧计数器接着发的三条，同一命令对 `3c958543`，也都是红，各 1 个，失败：`src` 的 `'a scope whose text is another one now*'`、`'two that come first to a scope with an older*'`；`src/migration` 的 `'a migration goes on from the counter two*'`。
- 复看后补改（测试 `b8d9fbdd`，修复 `71a22ed6`）：
  - `Json` 字典里的标量按文本比，存 `1.0`、预期 `1` 不相符，而 JSON 的列相符。现在按字典声明的类型决定，数组的字典也是；`String` 的字典里 `1.0` 与 `1` 仍不同。red-first：`bash scripts/escape-proof.sh --target native src b8d9fbdd 'JSON is compared before*'` → `ESCAPE-PROOF: red [test-failure]`，1 个，失败。
  - 作用域的键只有一种规范写法，`@text.json_with_sorted_keys`；迁移里的另一份删去。
  - 只预留、没有行的号，升级后不重发。这一条在 `81a40b34` 就成立，补了测试。
- 持久化格式：`ScopedSequence` 的作用域是 `Json`、里面有上述的数时，计数器的键变了，旧键还会读。更早的 `f9addfa9` 改过 `Float` 与 `Json` 作用域里 2^53 以上的写法，那种旧键也一并读。
- 用旧版本建的库：在 SQLite 上用 `5715d9a8` 经 `MigrationEngine` 建库，`…992` 一组得到 1，`…993` 一组得到 2、3；用新代码打开，不改键，再各发一次，`…992` 得到 4，`…993` 得到 5、6，另一组 `5` 从 1 接到 2。只预留、没有行的也试了：旧版本给两组预留了 1 至 6，新版本给 `…993` 与 `…992` 各预留三个，都从 7 开始，没有重发。没有用旧版本在 PostgreSQL 上建库试；更早的（`f9addfa9` 之前）`Float` 作用域的键，是在测试里把键改成旧写法来验证的，两种库都有。
- 最小 schema 复现（下游报告时必填）：不适用（普查发现）。
- 依赖缺陷（仅 C2）：不适用。
