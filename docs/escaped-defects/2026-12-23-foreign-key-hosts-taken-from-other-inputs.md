# Removing links or a record changed, and deleted, rows of another input of a merged entity

```escaped-defect
issue: #23
tier: full
mechanism: sql-pushdown
module: storage, migration
lanes: facade-e2e, wbtest, pg
status: closed
fix-commit: 42549df5161d60d6cb540aa9bfdbd7b7bccbc0f9
```

本条是写面关闭任务（`docs/write-surface-closure/`，下称「该任务」）的执行结论，对应设计 D-11 (iv) 与账本 N-108、N-110、N-111，在该任务 M-04 第 (6c) 步的返工里修复：存储层在 `42549df`，迁移在 `6cd762f`。`fix-commit` 写改写数据的那一处。同机制的既有条目 0 条（`grep -l 'mechanism: sql-pushdown' docs/escaped-defects/*.md`），`sql-pushdown` 首次出现；按缺陷协议第 5 节，合并时在 PR 描述里点出。

修复与跟踪：按该任务价值判断 P-13，跟踪去向是该任务的设计与评审账本，不开 issue、不在 issue 上评论。

证据目录：`docs/write-surface-closure/evidence/cycle-53/lane-a-rework/`，下面简写为 `R/`。

## Escaped defect

- 背景：合并实体的各个输入共用一张表，以外键存储的关系在宿主表里是一列。`In1` 的属性 `p`（或它的关系 `Rk` 的外键）与 `In2` 上关系 `Lk` 的外键是同一列，各在各的行里。这样的声明是合法的。
- 症状：
  1. 经 `Lk` 删一条连接，若给的宿主是 `In1` 的行、列里的值相同，`In1` 的 `p` 被清空：应用写的事实、计算写的值、`Rk` 的连接都一样。逐条「读出全部连接再删」也会这样，不需要值巧合，因为读出的连接里有 `In1` 的行。
  2. `Lk` 是依赖关系（`is_target_reliance`，1:n）时，删对端把 `In1` 里经 `Rk`（不是依赖关系）连着同一个对端的整行也删掉。不需要值巧合。
  3. 1:1 的依赖关系，外键在依赖方一侧时：删 `In1` 的一行，把它经 `Rk` 连着的对端当成 `Lk` 的依赖方删掉。
  4. 表里已有属性 `p` 时不另建外键列，删对端的级联却按外键列名 `fk_p_id` 写：PostgreSQL 与 js 的 SQLite 报列不存在，删除失败；native 的 SQLite 把它当作字符串，`In2` 自己的行不处置，连接悬空。
  5. `update_with_relations` 换连接时按外键值找别的宿主，同样会清掉 `In1` 的列。没有运行期入口调用它，只有存储层的接口。
  6. 迁移里由计算接手 `Lk`，或接手作为合并实体输入的实体时，列给审批的是整张表的行，含别的输入的；执行时只删自己的行，于是全部批准之后仍以 `DestructiveComputedOutput` 拒绝，没有可走的迁移。没有多删。PostgreSQL 上还可能先以症状 4 的列名失败。
- 证据（测试输出）：`R/red/host-rows-native.txt`、`-js.txt`、`R/red/takeover-rows-native.txt`、`-js.txt`。
- 层：storage（`src/storage/er_storage.mbt` 的删连接与删记录、`src/storage/relation_writes.mbt`）；migration（`src/migration/diff.mbt` 的 `query_live_record_ids`、`src/migration/recompute_executor.mbt` 的 `query_record_count_in_tx`）。
- 根因：「哪些行可以是这条关系的宿主」没有一处定义。各处按物理表与外键值找，不问那一行属于哪个输入。
- 最近的现有测试（路径）：`src/storage/merged_views_test.mbt` 的 `regressions (abstract JoinTable/InlineFK pollution…`；迁移一侧是 `src/migration/diff_contract_wbtest.mbt` 的接手一块。应负责的 lane：facade-e2e、wbtest。
- 逃逸证明：
  - `bash scripts/escape-proof.sh --target native src/storage 24fd530 'regressions (abstract JoinTable*'` → `ESCAPE-PROOF: green`（`R/red/nearest-host-rows-native.txt`）。
  - `bash scripts/escape-proof.sh --target native src/migration 001696e 'specialized diff and approval contracts*'` → `ESCAPE-PROOF: green`（`R/red/nearest-takeover-rows-native.txt`）。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：已有的测试里，合并实体的表中与外键同名的列只有一个输入在用，缺「另一个输入用同一列」这一维。
- 要补的覆盖：
  - `src/foreign_key_host_rows_test.mbt`，根包黑盒，两库，三块：删连接、删记录、换连接。维度是另一个输入的列归谁（事实、计算、关系）× `Lk` 是否由计算拥有 × 声明在输入、视图、上一层合并实体 × 基数 × 是否依赖关系。每格都有正对照：`In2` 自己的行照旧处置，`Rk` 自己的连接按 `Rk` 的声明处置，离开视图的行照旧处置。
  - `src/migration/takeover_merged_input_wbtest.mbt`，两库：接手实体与接手关系（外键在输入、视图、两个输入之上的合并实体、目标端；别的输入用同名属性或同名关系；合并关系的一个输入）。断言列给审批的行等于迁移前后真正变了的行。
- 类别普查（修复后）：按外键找宿主行的写，与迁移里按整张表读行的位置。

  | 位置 | 哪些行 |
  |---|---|
  | `delete_relation_in_tx_with_ledger` | `match_foreign_key_hosts` |
  | `delete_in_tx_with_ledger`：1:n 找依赖的宿主，1:1、n:1 由宿主找依赖方，清对端 | 同上，三处；清列时用真实的列名 |
  | `relation_writes.mbt`：从别的源上取走目标、清掉一个源的旧连接 | 同上，两处 |
  | `create_relation_in_tx` | 宿主由调用方给出，写之前核对它是声明的端的行，不是就报 `InvalidRecord` |
  | `update_relation`、`update_relation_by_id` | 不写：以外键存储的关系没有自己的列，两个入口都落到 `update_relation_in_tx_with_ledger`，补丁里写了什么都被拒 |
  | 建行、批量建行、按键写入、改行时认出「这一行带着外键」（`er_storage.mbt` 三处、`concurrency_primitives.mbt` 两处，条件是 `host_entity == …`） | 不找也不写别的行：只收集并比较视图的进出，然后报事件。它按表认关系，所以会替 `In1` 的行报 `Lk` 的视图事件，属读的一侧 |
  | 迁移：上一个计算没有记下自己的行时，问该记录有没有行（`rows_of_replaced_computations_in_tx`） | `find_relations_in_tx`，会读出别的输入的行，见下 |
  | 迁移：`query_record_count_in_tx`（执行前核对行数） | 同上，外键的一支；连接表的一支按 `__type` |
  | 迁移：`query_live_record_ids`（列给审批的行，分析式的后备名单也用它） | `merged_inputs_in_manifest`，同一规则从旧清单读出：那时库还是旧 schema 的，没有它的存储对象 |
  | 迁移：`set_backfill.mbt` 的四条 `UPDATE` | 宿主是合并的输入时都带 `__type` 条件 |
  | 迁移：属性接手时的行数与非空数（`read_live_takeover_scope` 的 `property`、`properties` 两支） | **整张表**，见下 |
  | 迁移：空记录移除、无种子的序列（`query_table_row_count`） | 整张表：别的输入有行时更不会放行，失败关闭 |
  | 迁移：保留旧值接手时的非空核对（`recompute_executor.mbt`） | 整张表：别的输入有空值时多拒，失败关闭 |

  不在本条，交该任务登记：
  - 计算接手合并实体的输入上的一个属性时，数的是整张表，与执行时按记录数的不符，别的输入有行就拒绝迁移（`R/probes/property-takeover-native.txt`）。没有写任何行。
  - 读的一侧没有改：`find_relations("Lk")`、以关系为来源的计算与关系的视图，仍会读出 `In1` 的行（`R/probes/read-side-runtime.txt`、`read-side-migration.txt`）。因此还有一处误拒：换掉 `Lk` 上没有记下自己的行的计算时，`Lk` 一条连接也没有、只有 `In1` 的列有值，迁移也报 `UnrebuildableComputation`（`R/probes/takeover-without-account.txt`，两库）。失败关闭，报错里写的两步走法可以走。
  - 1:1 关系的唯一索引建在整张表上，`In2` 与 `In1` 的两条关系不能连同一个对端，失败关闭。
- red-first 证明：
  - `bash scripts/escape-proof.sh --target <native|js> src 24fd530 'foreign key host rows*'` → 3 块全部失败，`ESCAPE-PROOF: red [test-failure]`；`42549df` 上通过。
  - `bash scripts/escape-proof.sh --target <native|js> src/migration 001696e 'a computation that takes over an input*'` → 失败，`ESCAPE-PROOF: red [test-failure]`；`6cd762f` 上通过。
- 既有测试：没有改动。
- 最小 schema 复现（下游报告时必填）：不适用（该任务的返工查出）。
- 依赖缺陷（仅 C2）：不适用。
