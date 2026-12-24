# A Get of a relation returned every link, whatever its policy and its caller said

```escaped-defect
issue: #23
tier: full
mechanism: admission-policy
module: runtime, core, storage
lanes: facade-e2e, compile, contract, pg
status: closed
fix-commit: 925d00222c3b861f843fb129f64442c016b95456
```

登记表里的编号是 OOS-85（`docs/write-surface-closure/write-surface-closure-review.md`）。不另开 issue。修的时候查出实体的读也有三处不守策略（下面的 E1 至 E3），以及过滤关系的层级条件不生效，都在同一个提交里修。

## Escaped defect

- 症状。前三条是关系，其余也涉及实体：
  1. `Get` 交互的 `data` 是关系或关系的视图时，`DataPolicy` 与调用方的 `match_exp`、`attribute_query`、`modifier` 都不生效，也不报错，交回全部连接。条件里写了不存在的列也一样。
  2. 以外键存储的关系被审计时，交回了连接，`result_ids_json` 却是 `[]`。
  3. 关系的外键与合并实体另一个输入的列是同一列时，那个输入的行也当作连接交回。那一列在那边标了 `Secret`，值也以 `target_id` 的名义交回。
  4. E1：调用方可以按机密列筛选、排序，隔着关系也可以。逐位试前缀，看交回几行，就能得出机密。原来只拦向量距离的排序。子树的排序还可以在交出查询之后再改。
  5. E2：策略的 `modifier` 写错时（例如 `limit` 给了 `"1"`），那一项悄悄不生效，编译也不报。
  6. E3：策略的 `attribute_query` 里，任何以 `.*` 结尾的名字都当成「不限列」：`Doc` 的策略写 `Person.*`，交回 `Doc` 的全部列。
  7. 过滤关系的定义里写 `HierarchyMatch`，条件恒真，视图等于没有过滤。
- 证据：`src/get_data_policy_test.mbt`、`src/core/data_policy_compile_test.mbt`、`src/storage/view_hierarchy_test.mbt`，在 `0e28eaad` 上失败，失败信息逐例列出实际交回的行。例如 `SharedColumn` 得到 `c1->ann; n1->hidden | audited `，应为 `c1->ann | audited c1->ann`。
- 层：runtime（读的执行）、core（声明的检查）、storage（关系的条件）。
- 根因：
  - 按声明读数据有两条路。`execute_get_query_with_audit_ids` 遇到关系就提前返回，下面的合并、检查、审计只写给了实体。存储层的 `find_relations` 也没有条件、列、排序、行数可给。
  - 「哪些列不能用来筛选、排序」没有一处定义，只有距离排序自己查了一次。
  - 策略是声明，却到读的时候才解释，看不懂的部分当作没有写。关系条件的编译器遇到不会编译的条件也是这样，写成 `1 = 1`。
- 最近的现有测试：`src/runtime/v2_runtime_contracts_test.mbt` 的 `ActionKind::Get zero-write ReadOnlyQuery, DataPolicy tightening…`，`src/storage/filtered_views_test.mbt` 的 `Cross-entity FilteredEntity & FilteredRelation…`。应负责的 lane：facade-e2e、compile、contract。
- 逃逸证明：
  - `bash scripts/escape-proof.sh src/runtime 0e28eaad 'ActionKind::Get zero-write*'` → `ESCAPE-PROOF: green`。
  - `bash scripts/escape-proof.sh src/storage 0e28eaad 'Cross-entity FilteredEntity*on SQLite'` → `ESCAPE-PROOF: green`。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：测试机制正常。`Get` 的策略只在实体上测过，缺「`data` 是哪一种记录」；条件只测过不机密的列，缺「列是不是机密、在查询的哪个位置」；过滤关系的定义只测过比较，缺 `BoolExp` 的其它种类。
- 修复：
  - 关系与实体走同一条路：合并策略与调用方的查询、查机密列、执行、记审计 id、抹去机密列。`ERStorage::find_relations`、`find_relations_in_tx` 加了可选的 `match_exp`、`query`、`modifier`，一条 SQL 执行；不给时行为不变。
  - 调用方的查询先取一份副本再检查，检查的就是执行的。按机密列筛选、排序报 `AdmissionDenied`，条件是 `FieldSensitivity::Secret`，错误里只有路径，没有值。策略自己可以用机密列，那是应用的声明。
  - 没有自己的 id 的连接，审计 id 是 `<源 id>-><目标 id>`，与它的变更事件相同。
  - 策略的 `modifier` 只在 `DataPolicy::read_modifier` 一处解释。`Schema::compile` 拒绝没有一次读能执行的策略，报 `InvalidInteraction`，写明交互的名字与 `DataPolicy.` 的哪一项。
  - 过滤关系的层级条件，`parent_key` 写 `source.<列>` 或 `target.<列>` 的能执行，别的写法在编译期拒绝，报 `ConflictingDeclaration`。关系条件的编译器不再有「不会就当恒真」的分支。
- 要补的覆盖：
  - `src/get_data_policy_test.mbt`，根包黑盒，两库。每个用例用三种方式各读一次：只读、业务事务里、被审计，三次交回的行要相同，审计 id 要与交回的行一致。维度是记录的种类（有列的关系、视图、外键在源、外键在目标、合并关系与它的输入、自对称、与别的输入同列的外键）× 策略与调用方各写哪一项；机密列的一组是列的位置 × 条件的种类。
  - `src/core/data_policy_compile_test.mbt`：能编译的写法，与每一项写错的写法。
  - `src/storage/view_hierarchy_test.mbt`，两库：层级条件的实体视图与关系视图，成员与进出的事件。
- 类别普查（修复后）：

  按声明或按调用方的查询读数据的入口：

  | 入口 | 条件、列、排序、行数 | 机密列的条件与排序 |
  |---|---|---|
  | `Get`：只读、被审计、业务事务里 | covered：同一个函数，实体与关系不分 | covered：同上 |
  | `Get`：只读副本 | 走同一个函数，只读过代码 | 同左 |
  | `AttributeQuery::Tree` 的子树 | 实体上照旧执行；关系上报 `InvalidQuery` | covered：每一层的条件与排序 |
  | `include_distance_as`、`iterative_scan` | 关系上报 `InvalidQuery`；以前后者悄悄不生效 | covered：距离排序同一处检查 |
  | 游标（`Keyset`）、计数、聚合 | `GetQueryOptions` 里没有，`Get` 的调用方到不了 | 不适用 |
  | `find_records`、`find_one`、`find_page`、`count`、`aggregate` | 应用代码用，不经策略；给关系名报 `UnknownEntity`（只读过代码） | 不适用 |
  | 各上下文的 `find_relations`、`RecordReader`、惰性视图 | 应用代码用，本来就不经策略 | 不适用 |

  条件的每一种，在策略、过滤关系的定义、调用方的查询里：

  | 条件 | 实体 | 关系 |
  |---|---|---|
  | 比较、`FieldRef`、`And`、`Or`、`Not` | 执行 | 执行；路径是自己的列，或 `source.…`、`target.…`，可以多跳 |
  | `HierarchyMatch` | 执行 | 两端的执行；自己的列在编译期拒绝，调用方写的报 `InvalidQuery` |
  | `Exists`、`NotExists` | 执行 | 编译期拒绝，调用方写的报 `InvalidQuery` |

  查出而不在本条修的：
  - `attribute_query` 只管交回哪些列，不防调用方按没有放行的普通列筛选、排序，登记为 OOS-88。
  - 层级条件的视图，祖先移动时，后代离开视图没有事件，只有被移动的那一行有。实体的视图原来就这样；关系的视图现在按条件过滤，也是这样。依赖这些事件的计算会过时。`view_hierarchy_test.mbt` 的最后一步写明不核对这些事件。
  - OOS-35 (1)：`find_relations` 不带新参数时，仍会读出合并实体别的输入的行。本条只让 `Get` 不再读出。
- red-first 证明，native 与 js 都是 `ESCAPE-PROOF: red [test-failure]`：

  | 命令（`--target` 各跑一次） | 修复前失败 |
  |---|---|
  | `bash scripts/escape-proof.sh --target <native\|js> src 0e28eaad 'a* Get *(SQLite)'`，`'a* Get *(PostgreSQL)'` 相同 | 各 3 / 3 |
  | `bash scripts/escape-proof.sh --target <native\|js> src 0e28eaad 'an order a Get query changes after*'` | 本条的 1 个，另 1 个是同名前缀的旧测试 |
  | `bash scripts/escape-proof.sh --target <native\|js> src/core 0e28eaad 'a *'` | 本文件的 5 个，另 13 个是同名前缀的旧测试 |
  | `bash scripts/escape-proof.sh --target <native\|js> src/storage 0e28eaad 'a view of a hierarchy *(SQLite)'`，`'…(PostgreSQL)'` 相同 | 各 1 / 1 |
  | `bash scripts/escape-proof.sh --target <native\|js> src 0e28eaad 'a Get of a relation orders by the distance*'`，SQLite 没有向量距离，只在 PostgreSQL 上 | 1 / 1 |
- 既有测试：没有改动。读 `Get`、策略、连接、视图、层级条件的 89 个旧文件在修复后的代码上跑过，两库、native 与 js 都通过。
- 最小 schema 复现：在测试文件里。
- 依赖缺陷（仅 C2）：不适用。
