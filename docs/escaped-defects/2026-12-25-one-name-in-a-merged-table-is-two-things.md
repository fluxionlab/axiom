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

登记表里的编号是 OOS-35 与 OOS-104（`docs/write-surface-closure/write-surface-closure-review.md`）。不另开 issue。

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
- 逃逸证明：@@ESCAPE-35@@
- 逃逸类别与子类：B1 缺维度。
- 类别依据：测试机制正常，看了写进哪一列，没有看按这个名字读出什么。
- 修复：`validate_names_of_tables`：同一张表里，关系的端点名不能再是另一条关系的端点或一个属性，报 `ConflictingDeclaration`，写明两个声明与改法。没有例外。合并关系与它的一个输入同名也拒绝：同一个输入有两条关系并进去时，`Card.owner` 会把另一条的连接也算上（在 SQLite 上写过）。
- 改法证明写得通：共有的关系只声明一次，写在合并实体上。以前输入的条件里不能写合并实体的关系，编译报 `UnknownReference`；现在视图与输入认得它们所属整体的关系，条件、视图、计算都能用。`src/relation_of_merged_entity_test.mbt`，两库、native 与 js：一对一、多对一、多对多 × 两个方向 × 关系有没有属性 × 宿主是输入还是对面，连上、断开、换主、改名、删两端之后，读、按路径筛选、视图、计数、`Max` 都对；再经一次迁移（加列、加计数，以及把关系从一个输入搬到合并实体上），原有的连接都在，之后照样对。
- 要补的覆盖：`src/core/names_of_tables_test.mbt`（关系对关系、关系对属性 × 兄弟输入、嵌套合并、视图与基 × 四种基数，一条关系的两端，合并关系）；上面的 `src/relation_of_merged_entity_test.mbt`。
- 类别普查（修复后）：

  | 同一张表里同名的两个声明 | 状态 |
  |---|---|
  | 关系的端点与属性；两条关系的端点；一条关系的两端 | covered：拒绝 |
  | 过滤关系、合并关系与别的关系 | covered：与普通关系同一条规则 |
  | 两个输入各有同名的属性 | 放行：各写各的行，路径读的也是这一行自己的列 |

- 没有修的（原来 OOS-35 的第 3 点）：计算接手一个输入上的属性时，迁移按整张表数已有的值，别的输入有值就拒绝。失败关闭，不写任何东西。只读过代码。
- 既有测试：改了四处。`src/declared_column_owner_test.mbt`、`src/foreign_key_column_owner_test.mbt` 的期望改为拒绝，后者 1148 格里 952 格是「一张表」，与原来可以的 282 格、两个属主的 670 格之和相同。写入互不影响的那几个测试（后者的第二个、`src/foreign_key_host_rows_test.mbt`）与 `src/get_data_policy_test.mbt` 给第二个声明换了名字，断言照旧。
- red-first 证明：@@RED-35@@
- 最小 schema 复现：在测试文件里。
- 依赖缺陷（仅 C2）：不适用。
