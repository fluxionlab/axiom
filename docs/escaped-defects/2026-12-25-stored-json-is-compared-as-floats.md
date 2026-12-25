# Stored JSON is compared as floats

```escaped-defect
issue: #23
tier: full
mechanism: value-codec
module: storage, computations, migration
lanes: facade-e2e, wbtest, pg
status: closed
fix-commit: 9af6eadb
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
- 没有采用：启动时自动复制计数器。旧键里已经看不出是哪几个数并在一起，要扫宿主表才知道。
- 最近的现有测试：`src/storage/atomic_test.mbt` 里 JSON 的比较，与 `src/computations/scoped_sequence_contract_test.mbt`；用的数都不超过 2^53。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：JSON 的比较与分组有测试，没有「两个数是同一个浮点数」这一维。
- 要补的覆盖：`src/json_numbers_kept_apart_test.mbt`（列、字典、缺省值，各七种数；序列分组；键的文本）、`src/migration/sequence_scope_json_wbtest.mbt`（迁移起算）。前者的两条与后者在两种库上跑。
- 类别普查：见 `2026-12-25-two-conditions-that-are-one-float-are-one-index.md` 的表；全仓另由检查者搜过一遍，剩下的就是这三处与那一条里补改的一处。
- red-first 证明：`bash scripts/escape-proof.sh --target native <包> b5159c2e <名字>`，都是 `ESCAPE-PROOF: red [test-failure]`，各 1 个，失败：`src` 的 `'JSON is compared before*'`、`'*one float are numbered apart'`；`src/migration` 的 `'a sequence that comes to rows goes on*'`。
- 持久化格式：`ScopedSequence` 的作用域是 `Json`、里面有上述的数时，计数器的键变了。
- 用旧版本建的库：在 SQLite 上用 `5715d9a8` 建库，再用新代码打开。`MigrationEngine` 装的，不复制计数器，`…993` 一组从 1 重新发；照升级说明复制之后从 4 接着发。直接调 `Controller::setup()` 的，不复制也从 4 接着发，因为它会看现有各行的号。
- 最小 schema 复现（下游报告时必填）：不适用（普查发现）。
- 依赖缺陷（仅 C2）：不适用。
