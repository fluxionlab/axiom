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
  8. 视图的条件没有一行能拿来问时，编译放过。之后读这个视图必定报错，多数情形下基记录也一行都写不进。
  9. SQLite 上，过滤关系的 `FieldRef` 比较小数位不同的两个十进制列，比的是存储的整数：1.50 与 1.5000 不相等。
- 证据：`src/get_data_policy_test.mbt`、`src/core/data_policy_compile_test.mbt`、`src/core/condition_compile_test.mbt`、`src/storage/view_hierarchy_test.mbt`、`src/storage/view_decimal_scale_test.mbt`，在 `0e28eaad` 上失败，失败信息逐例列出实际交回的行。例如 `SharedColumn` 得到 `c1->ann; n1->hidden | audited `，应为 `c1->ann | audited c1->ann`。
- 层：runtime（读的执行）、core（声明的检查）、storage（关系的条件）。
- 根因：
  - 按声明读数据有两条路。`execute_get_query_with_audit_ids` 遇到关系就提前返回，下面的合并、检查、审计只写给了实体。存储层的 `find_relations` 也没有条件、列、排序、行数可给。
  - 「哪些列不能用来筛选、排序」没有一处定义，只有距离排序自己查了一次。
  - 策略是声明，却到读的时候才解释，看不懂的部分当作没有写。关系条件的编译器遇到不会编译的条件也是这样，写成 `1 = 1`。
  - 视图的条件在编译期只查了每条路径的第一段是不是认得的名字，路径的其余部分、运算符、值都留给存储在执行时拒绝。
  - 过滤关系的条件另有一份 `FieldRef` 的编译，没有实体那份对小数位的换算，也没有它对自定义类型的拒绝。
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
  - 过滤实体、过滤关系、策略的条件都由 `RecordPaths::match_problem` 一处判断，提交是 `a50695a0471ab8b20fef30793db0abf6fc0dd453` 与 `cf2220d9057fe9b680aef638ac1e34c44e4f0ab0`；后者更正前者与 `925d0022` 对「视图又是合并的输入」的误拒，由旧测试发现。
  - 过滤关系的 `FieldRef` 改用实体的 `compile_field_ref`。这一步单独看是一处回退：比较自定义类型列的过滤关系原来写得进，改了之后基关系写不进，检查时发现；现在在编译期拒绝。
- 要补的覆盖：
  - `src/get_data_policy_test.mbt`，根包黑盒，两库。每个用例用三种方式各读一次：只读、业务事务里、被审计，三次交回的行要相同，审计 id 要与交回的行一致。维度是记录的种类（有列的关系、视图、外键在源、外键在目标、合并关系与它的输入、自对称、与别的输入同列的外键）× 策略与调用方各写哪一项；机密列的一组是列的位置 × 条件的种类。
  - `src/core/data_policy_compile_test.mbt`：能编译的写法，与每一项写错的写法。
  - `src/core/condition_compile_test.mbt`：同一个条件分别放进过滤实体、过滤关系、策略，三处的答案相同；能执行的与不能执行的各一组；层级条件的五种 `parent_key`；视图又是合并的输入。
  - `src/storage/view_decimal_scale_test.mbt`，两库：小数位不同的两列，多对多与外键两种关系的视图，实体的视图作对照。
  - `src/storage/view_hierarchy_test.mbt`，两库：层级条件的实体视图与关系视图，成员与进出的事件。
- 类别普查（修复后）：

  按声明或按调用方的查询读数据的入口：

  | 入口 | 条件、列、排序、行数 | 机密列的条件与排序 |
  |---|---|---|
  | `Get`：只读、被审计、业务事务里 | covered：同一个函数，实体与关系不分 | covered：同上 |
  | `Get`：只读副本 | 走同一个函数，只读过代码 | 同左 |
  | 迁移处理器的只读控制器（`ReadsWithin`） | 不能派发，到不了 `Get`；它的 `find_*` 是应用代码用的，与下面各行相同（只读过代码） | 不适用 |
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

  声明里的条件，存储执行不了而编译放过的。核对过两次，都在 SQLite 上：12 种列类型 × 97 种条件逐个编译、写入、更新、读视图，只剩下表最后一行的情形；对 27 种实体与关系（含各种布局、视图、嵌套合并、视图作合并的输入）写 78004 条不同路径的条件，编译的答案与存储的逐条比，没有一条是编译放过而存储拒绝的。反过来，编译拒绝而存储能执行的有 1142 条，都是原来就报 `UnknownReference` 的，或层级条件经指向别的记录的关系、经关系的视图。

  | 条件 | 过滤实体、过滤关系、策略 |
  |---|---|
  | 路径中途没有关系，最后一段不是列；外键关系自己的 `id` | 编译期拒绝 |
  | `FieldRef`、`join_pairs`：自定义类型的列，经过对多的关系 | 编译期拒绝 |
  | 大小比较的值是 null | 编译期拒绝 |
  | `In`、`NotIn` 用在自定义类型的列上 | 编译期拒绝 |
  | 与十进制列比较的值不是数，或放不下 | 编译期拒绝 |
  | `HierarchyMatch` 的 `parent_key` 不是能存上级的列 | 编译期拒绝 |
  | 自定义类型的列与值比较，编解码器没有给出这个运算 | 编译看不到编解码器，执行时报 `InvalidQuery` |

  声明里别的条件，按 `validate_record_match_exp` 的调用处逐个列。「试过」是在 SQLite 上各写 10 种条件：1 种对照，9 种上表里的错误写法：

  | 位置 | 编译放过之后 | 依据 |
  |---|---|---|
  | `ScopedSequence`、`ScheduledTriggerSpec` | **每次写入都报错**（与 null 比大小除外），与本条同一类，没有修 | 试过 |
  | `Any`、`Every` | `FieldRef` 经过对多的关系、路径最后一段不是列，**写入时报错**；其余在内存里求值，不报错。没有修 | 试过 |
  | `Count`、`Summation`、`WeightedSummation`、`Average`、`Min`、`Max`、`LatestBy` | `setup` 时报错（与 null 比大小除外，那是合法的恒假） | 试过 |
  | `IndexSpec` 的 `where_clause` | `setup` 时报错；自定义类型的列用 `In`、与列比较能执行 | 试过 |
  | `OutboxSpec`、`StateTransferSpec` 与 `RecordStateTransferSpec` 的 `trigger_match`、`host_match`、`initial_state_rules` | 在内存里求值，不报错；路径写错时当作没有值，条件不成立 | 试过 |
  | `ExternalProcessSpec` 的 `trigger_match` 与 `settle_host_match`、`KeyedProjection` 的来源、`RecordDep`、`ScopedSequenceInitializer` | 条件交给存储执行，会在执行到时报错 | 只读过代码 |
  | 准入策略的 `MatchLock`、`HierarchyLock` | 条件交给存储执行，派发时报错 | 只读过代码 |

  这张表是本条修复时的情形，其余位置后来也在编译期检查，见 `2026-12-25-a-condition-is-refused-only-when-it-is-run.md`。

  这些位置不能照搬同一处判断：与 null 比大小在计算里是合法的恒假，索引的条件允许对自定义类型的列用 `In`。`_InteractionEvent_` 没有声明成实体时，不能作视图的基，也不能作 `Get` 的 `data`。

  查出而不在本条修的：
  - `attribute_query` 只管交回哪些列，不防调用方按没有放行的普通列筛选、排序，登记为 OOS-88。经 `Tree` 绕回同一种记录能读到策略藏起的行，登记为 OOS-102。
  - 调用方在实体的 `Get` 里写 `Exists`，能探到没有任何 `Get` 的实体，登记为 OOS-101。
  - 合并实体的机密列与共用列、端点是视图的关系，登记为 OOS-103 至 OOS-105。
  - 层级条件的视图，祖先移动时，后代离开视图没有事件，只有被移动的那一行有。实体的视图原来就这样；关系的视图现在按条件过滤，也是这样。依赖这些事件的计算会过时。`view_hierarchy_test.mbt` 的最后一步写明不核对这些事件。
  - OOS-35 (1)：`find_relations` 不带新参数时，仍会读出合并实体别的输入的行。本条只让 `Get` 不再读出。
- red-first 证明，native 与 js 都是 `ESCAPE-PROOF: red [test-failure]`。修复前的参照是合入的 `2c7242aa`，在合入它之后的树上取。测试树用到它的接口，换成更早的提交编不过；上面「逃逸证明」的两条是合入之前取的，道理相同：

  | 命令（`bash scripts/escape-proof.sh --target <native\|js>` 之后） | 修复前失败 |
  |---|---|
  | `src 2c7242aa 'a* Get *(SQLite)'`，`'a* Get *(PostgreSQL)'` 相同 | 各 3 / 3 |
  | `src 2c7242aa 'an order a Get query changes after*'` | 本条的 1 个，另 1 个是同名前缀的旧测试 |
  | `src 2c7242aa 'a Get of a relation orders by the distance*'`，SQLite 没有向量距离，只在 PostgreSQL 上 | 1 / 1 |
  | `src/core 2c7242aa 'a *'` | 本条的两个文件共 8 个，其余是同名前缀的旧测试 |
  | `src/storage 2c7242aa 'a view of a hierarchy *(SQLite)'`，`'…(PostgreSQL)'` 相同 | 各 1 / 1 |
  | `src/core 2c7242aa 'a condition that no row can be asked*'`、`'what a condition joins*'`、`'a view of links that are a foreign key*'` | 各 1 / 1 |
  | `src/storage 2c7242aa 'a view compares decimals*(SQLite)'` | 1 / 1；PostgreSQL 上修复前后都对 |
- 既有测试：改了 `src/core/core_test.mbt` 的一处声明。`rejects computation combined with filtered/merged…` 用来说明合法写法的过滤关系，条件是外键关系自己的 `id`；这种视图在 `0e28eaad` 与 `0e46e8d4` 上都一条连接也写不进，改成 `source.name`。不连 PostgreSQL 的旧测试在修复后的代码上，native 与 js 都通过；连 PostgreSQL 的写在 PR 说明里。
- 最小 schema 复现：在测试文件里。
- 依赖缺陷（仅 C2）：不适用。
