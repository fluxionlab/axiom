# One name in a table was the end of a relation for some rows and something else for others

```escaped-defect
issue: #23
tier: full
mechanism: compile-validation
module: core
lanes: compile, facade-e2e, pg
status: closed
fix-commit: 279cbb5f63e790e7bef48f05960d13fcd1b88280
```

登记表里的编号是 OOS-35 与 OOS-104（`docs/write-surface-closure/write-surface-closure-review.md`）。不另开 issue。它同时关闭 OOS-147：两条同名的关系编译不过之后，载荷里的机密不必再猜是哪一条。视图的、合并实体的、嵌套的十二个名字两两配对，见 `src/secrets_under_every_name_of_a_table_test.mbt` 的 `no two relations of a table with one property compile`。

载荷里还剩一个名字有两个意思：`link` 是连接自己的列，关系的端点也可以叫 `link`。按端点算，写在 `link` 下面的连接的机密列会存进事件行；两边都算，又会丢掉正常的列。所以端点不许叫 `link`，编译时拒绝。十二个名字 × 两端 × 普通、过滤、合并关系，见同一个文件的 `no end of a relation is called link`；实体的普通属性叫 `link` 不受影响，见 `a column called link is what it is of the entity`。端点改名之后库里要改什么，见 `src/migration/relation_end_renamed_wbtest.mbt` 与升级说明第 7.6 节。

## Escaped defect

- 症状。合并实体的几个输入、一个实体与它的视图，行在同一张表里。一个输入上关系的端点名，与另一个输入的属性或另一条关系的端点同名时：
  1. 外键与那个属性是同一列。读关系把别的输入的行也当作连接，以关系为来源的 `Transform` 多产出行，不报错。
  2. 两条关系同名时，路径按表解析，全部行都走其中一条。例如 `Card.owner`、`Note.owner` 是两条关系，按 `owner.name` 筛选 `Card` 一行也没有，计数是 0，不报错。
  3. 属性占了外键的列名时，经关系的查询报 `no such column`。
  4. 两条一对一关系同名时，唯一索引跨两个输入，互相冲突。
- 证据：`src/core/names_of_tables_test.mbt` 在 `7c54ace9` 上失败：应当拒绝的都编译通过。
- 层：core（声明的检查）。
- 根因：名字按记录登记，列与路径按表解析。没有一处核对同一张表里一个名字只指一样东西。
- 最近的现有测试：`src/computations/agg_differential_oracle_test.mbt` 的 `unbound relation aggregations (JoinTable/InlineFK/FilteredRelation/MergedRelation) on SQLite`，里面的名字都不相同。`src/declared_column_owner_test.mbt` 把「两个输入各有一条 `peer`」写成可以；`src/foreign_key_column_owner_test.mbt` 只看写，不看读。应负责的 lane：compile。
- 逃逸证明：`bash scripts/escape-proof.sh src/computations 7c54ace975467484f9965fb524c2738222b195c8 'unbound relation aggregations*on SQLite'` → `ESCAPE-PROOF: green`。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：测试机制正常，看了写进哪一列，没有看按这个名字读出什么。
- 修复：`validate_names_of_tables`：同一张表里，关系的端点名不能再是另一条关系的端点或一个属性，报 `ConflictingDeclaration`，写明两个声明与改法。没有例外。合并关系与它的一个输入同名也拒绝：同一个输入有两条关系并进去时，`Card.owner` 会把另一条的连接也算上（在 SQLite 上写过）。每个输入只有一条关系并进去、三处都叫 `owner` 的写法，以前在 SQLite 上读得都对，现在也拒绝，改法是给输入的端点另取名字，或只在合并实体上声明一条。
- 改法证明写得通：共有的关系只声明一次，写在合并实体上。以前输入的条件里不能写合并实体的关系，编译报 `UnknownReference`；现在视图与输入认得它们所属整体的关系，条件、视图、计算都能用。`src/relation_of_merged_entity_test.mbt`，两库、native 与 js：一对一、多对一、多对多 × 两个方向 × 关系有没有属性 × 宿主是输入还是对面，连上、断开、换主、改名、删两端之后，读、按路径筛选、视图、计数、`Max` 都对；再经一次迁移（加列、加计数，以及把关系从一个输入搬到合并实体上），原有的连接都在，之后照样对。**没有试的**：旧库里两个输入各有一条同名的关系，并成合并实体上的一条；这样的旧 schema 用新版本编译不过，测试里造不出旧库。
- 要补的覆盖：`src/core/names_of_tables_test.mbt`（关系对关系、关系对属性 × 兄弟输入、嵌套合并、视图与基 × 四种基数，一条关系的两端，合并关系）；上面的 `src/relation_of_merged_entity_test.mbt`。
- 类别普查（修复后）：

  | 同一张表里同名的两个声明 | 状态 |
  |---|---|
  | 关系的端点与属性；两条关系的端点；一条关系的两端 | covered：拒绝 |
  | 过滤关系、合并关系与别的关系 | covered：与普通关系同一条规则；合并关系与自己的输入同名也拒绝 |
  | 两个输入各有同名的属性 | 放行：各写各的行，路径读的也是这一行自己的列 |

- 没有修的（原来 OOS-35 的第 3 点，另记为 OOS-137）：计算接手一个输入上的属性时，迁移按整张表数已有的值，别的输入有值就拒绝。失败关闭，不写任何东西。只读过代码。
- 既有测试：改了五处。
  - `src/migration/takeover_merged_input_wbtest.mbt` 看的是「计算接手一个输入时，只要它自己的行」。原来的例子里，`In1` 的属性或外键与 `Lk` 的外键同名，已经不能声明，另加一条断言五种形状都编译不过。原来的断言照旧，名字错开；`In1` 那一行的外键列里用 SQL 留一个值，否则别的输入在这一列上总是空，按整张表数也数不错。把 `query_live_record_ids` 里「只数自己的输入」去掉，这条照旧失败，别的输入那一行又被列给审批。
  - `src/declared_column_owner_test.mbt`、`src/foreign_key_column_owner_test.mbt` 的期望改为拒绝。后者 1148 格里 840 格是「一张表」，另外 308 格是「一条记录里同名」。在没有本条修复的 `ec52dfdd` 上，这 840 格里 274 格可以声明，566 格报两个属主：这 566 格现在先报本条的错，不再报 `DuplicateDerivedOwner`。
  - `src/foreign_key_column_owner_test.mbt` 的第二个测试删去：它写的是「连接与别的声明的属性在同一列时，写一个不改另一个」，这种形状已经不能声明。
  - `src/foreign_key_host_rows_test.mbt` 看的是「删连接不动别的输入的行」。原来的例子里，两行的同一列属于两个声明，已经不能声明，改成了两列，对「共用一列」不再说明什么。仍能走到的共用一列，是关系声明在合并实体上、两个输入的行各连各的：为它加了一个测试，64 种情形，两库。
  - `src/get_data_policy_test.mbt` 里「一列是一个输入的外键、又是另一个输入的机密列」已经不能声明，机密列换了名字；机密列不能用来筛选、排序的断言照旧。
- red-first 证明：修复前的参照是合入的 `7c54ace9`，在 `e9f5ab83`（并入 `6a3a44e2` 之前）的树上取；更新的测试树用到后来的接口，换到这个参照上编不过。端点叫 `link` 的一条，参照是合入的 `d54ba94d`。native 与 js 都是 `ESCAPE-PROOF: red [test-failure]`。

  | 命令（`bash scripts/escape-proof.sh --target <native\|js>` 之后） | 修复前失败 |
  |---|---|
  | `src/core 7c54ace975467484f9965fb524c2738222b195c8 'a name of one table is that of one relation or one property'` | 两条关系同名的声明编译通过 |
  | `src 7c54ace975467484f9965fb524c2738222b195c8 'a relation of a merged entity is one of each input (SQLite)'` | 出路以前走不通：输入的条件与计算不认得合并实体的关系，报 `UnknownReference` |
  | `src d54ba94d55df4aa411f6e5a78594b8df0bf8a404 'no end of a relation is called link'` | 端点叫 `link` 的声明编译通过 |
- 最小 schema 复现：在测试文件里。
- 依赖缺陷（仅 C2）：不适用。
