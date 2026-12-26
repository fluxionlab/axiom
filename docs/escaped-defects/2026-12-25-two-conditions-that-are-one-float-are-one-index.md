# Two conditions that are one float are one index

```escaped-defect
issue: #23
tier: full
mechanism: ddl-generation
module: core, async_computations, migration
lanes: compile, facade-e2e, wbtest, pg
status: closed
fix-commit: 343bdd2d
```

登记为 OOS-161。升级时怎么改见 `docs/write-surface-closure/upgrade-notes.md` 第 5.7 节与第 7.1 节。

## Escaped defect

- 症状：同一组列上两个唯一索引，条件是 `n = 9007199254740992` 与 `n = 9007199254740993`，只建了前一个，不报错；`n` 是 `…993` 的重复行写得进去。
- 证据（测试输出）：`src/index_conditions_test.mbt` 在 `5715d9a8` 上，`n` 是 `…993` 的两行都写进去了，应当只有一行；实体与关系，前一个是 `IndexSpec` 与 `UniqueConstraint`，四种都是。
- 层：storage 建表列映射时去掉重复的索引；根因在 core。
- 根因：`src/storage/table_map.mbt` 用 `==` 判断两个条件是不是同一个。条件里的值是 `JsonLiteral`，它的相等是派生的，用的是 `Json` 自带的相等，而那个只比浮点数，不看写下的数字。
- 修法：
  - 新增 `@text.is_same_json`：数按精确值比（`number_text`，签名用的也是它，`1`、`1.0`、`1e0` 是同一个），对象的键不分先后，嵌套多深都不占栈。
  - `JsonLiteral` 的相等与 `equals_json` 用它。条件、默认值、各种声明的相等都由 `JsonLiteral` 派生，一并改正，不在各处另改。
  - 迁移清单的 `is_same_json`（OOS-150 时加的）改为调用它，不留两份。
- 最近的现有测试：`src/big_integer_declared_test.mbt` 的 `a migration makes an index anew whose condition is another one`。
- 逃逸证明：`bash scripts/escape-proof.sh --target native src 5715d9a8 'a migration makes an index anew*(SQLite)'` → `ESCAPE-PROOF: green`。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：大整数的测试里，每组列上只有一个带条件的索引；没有「两个声明只差一个相邻的数」这一维。
- 要补的覆盖：`src/index_conditions_test.mbt`（两种库；唯一索引的四种组合；写法不同的同一个数仍只建一个；outbox）、`src/core/json_literal_test.mbt`（字面量、条件、默认值的相等；重复声明的自定义类型）、`src/core/declarations_without_effect_refused_test.mbt`（视图的默认值）、`src/async_computations/outbox_literal_wbtest.mbt`。
- 类别普查：`src/core` 里的 `==` 与 `!=`，除去名字、路径、长度、种类之间的，逐处看过；别的包按声明的字样（条件、默认值、规格、约束等）搜 `==` 与 `!=`；全部非测试源码里搜 `Number(n, ..)`、`equals_json`，以及派生了相等而含有 `Json` 的类型。

  | 地方 | 状态 |
  |---|---|
  | 二级索引与已有索引、约束比（`table_map.mbt`，实体与关系各两处） | covered |
  | 编译时推导的索引与已声明的比（`compiler_passes.mbt` 的 `index_key_subsumes`） | 同一个相等，随之改正；没有单独的测试 |
  | 视图重复写基表的列，默认值与基表不同（`declarations_without_effect.mbt`） | covered：以前不拒绝 |
  | 同名的自定义类型在两个模块里各声明一次，参数不同（`compile.mbt`、`schema.mbt`） | covered：以前不拒绝 |
  | outbox 的条件与 JSON 里的对象、数组相比（`outbox.mbt`） | covered：以前误发 |
  | 按计算的声明找它的序列（`write_authorization.mbt`） | 同一个相等，随之改正；没有单独的测试 |
  | 迁移前后的清单 | 原来就按精确值比（OOS-150），改用同一个函数 |
  | 条件与列的值相比：条件求值、状态机、策略、幂等 | 不变：整数与 `Decimal` 的列已按写下的数比，`Float` 的列按浮点数比是对的 |
  | 两个外部过程在 `Decimal` 列上的条件能不能同时成立（`conditions_together.mbt` 的 `amount_of`） | covered：检查后补改，见下 |
  | 按 JSON 列比较并写入，序列按 JSON 分组 | 另立一条：`2026-12-25-stored-json-is-compared-as-floats.md`（OOS-166、OOS-167） |
  | 运行时的记录与结果（任务、消息、派发结果）派生的相等 | 不是声明；没有看它们各自在哪里比 |
- red-first 证明：`bash scripts/escape-proof.sh --target native <包> 5715d9a8 <名字>`，都是 `ESCAPE-PROOF: red [test-failure]`，各 1 个，失败：`src` 的 `'two unique indexes whose*'`、`'a message is sent for the row with*'`；`src/core` 的 `'a JSON literal is compared by the exact*'`、`'a view declares no column its base*'`、`'a custom type declared twice*'`。
- 检查后补改（测试 `afa07a74`，修复 `9af6eadb`）：检查者构造出我普查时放过的一处。`amount_of` 把数读成浮点数再写成十进制，`== 9007199254740992` 与 `…993`、`== 0.1` 与 `0.10000000000000000001` 都当成同一个，没有一行同时满足的两个外部过程编译被拒。普查时看到它对超过 2^53 的数答「不知道」就放过了，没有想到等于 2^53 的那个浮点数与小数。改成 `Decimal` 的列按写下的数算；`Int` 的列试的值都不超过 15 位，`Float` 的列按浮点数比是对的，都不改。随之，`Decimal` 列上超过 2^53 而确实会同时满足的两个条件，以前看不出，现在拒绝。测试在 `src/core/processes_over_together_test.mbt`，九种；red-first：`bash scripts/escape-proof.sh --target native src/core b5159c2e 'processes of one state are kept apart by two*'` → `ESCAPE-PROOF: red [test-failure]`。
- 持久化格式：不变。声明里有这样两个索引的，清单里多一项，模型的哈希随之改变。
- 用旧版本建的库：在 SQLite 上用 `5715d9a8` 建库，再用新代码打开。`setup` 报 `ManifestMismatch`；差异里只有 `index:Row.idx_Row_second`，`Added`；没有重复行的，迁移建好索引，再生成的差异为空；有重复行的，报 `UniqueViolation`，索引没有建。
- 最小 schema 复现（下游报告时必填）：不适用（普查发现）。
- 依赖缺陷（仅 C2）：不适用。
