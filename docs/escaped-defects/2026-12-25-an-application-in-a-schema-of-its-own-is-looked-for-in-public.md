# 应用的表建在自己的 schema 里，框架却到 `public` 里去查

```escaped-defect
issue: #27
tier: full
mechanism: migration-state
module: storage, migration, async_computations
lanes: wbtest, facade-e2e, pg
status: closed
fix-commit: 9f4eba83
```

登记：`docs/write-surface-closure/write-surface-closure-review.md` 的 OOS-169。

## Escaped defect

- 症状：PostgreSQL 上，连接的 `search_path` 指向 `public` 以外的 schema 时，表照 `search_path` 建，查表却只查 `public`。
  - 迁移引擎看不见应用自己的表：把它当成空库，或当成 `public` 里那一份应用。
  - 排序规则不对的列查不出来。
  - 别的 schema 里有同名的外键，自己的就不建，也不报错。
  - `search_path` 后面还列着别的 schema 时，自己这边没有的索引，`DROP INDEX IF EXISTS` 会删到那边同名的（查到的是 `public` 的索引，删的是只写了名字的那一个）；自己没有编号用的序列，就用那边的编号。
  - `search_path` 里的 schema 一个也不存在时，当成空库，走到建表才失败。自己的 schema 里没有表、而后面的 schema 里有的，也当成空库。默认的 `search_path` 是 `"$user", public`，后来有人建一个与用户同名的 schema，已有的应用就成了这样。
  - 两份应用放在一个库里，一边迁移，另一边报 `MigrationLockBusy`；一边的计时器在跑，另一边那一轮跳过。
- 证据（测试输出，修复之前）：见下面的 red-first 证明。
- 层：storage、migration、async_computations 里查系统表与拿锁的地方。
- 根因（机制，而不是看得见的失败）：「应用的表在哪个 schema」没有一处说定。建表不写 schema，由数据库照 `search_path` 决定；查系统表的各处各写一个答案：多数写死 `public`，两处用「看得见」（`pg_table_is_visible`，会认到别的 schema 的表），两处不限定。锁的键整个库共用，也没有算上是哪份应用。
- 最近的现有测试（路径；没有则写「无」和应负责的 lane）：`src/migration/framework_tables_wbtest.mbt` 的「they are found in another schema」。库里只有一份应用，先装再附着，附着成功就算过；迁移引擎看见的是空库它也不知道。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：PostgreSQL 的测试每个都有自己的库，应用总在 `public`，库里也总只有一份应用。没有「在哪个 schema」「旁边还有谁」这两维。
- 要补的覆盖（层、推导方法、目标文件）：`src/migration/applications_in_schemas_wbtest.mbt`。判定不靠列出各处查询，而是比两次运行：
  - 同一份应用把装库、写入、发件箱与计时器、大对象、迁移、再附着、迁移后的工作走一遍。一次旁边什么也没有，一次旁边有一份同名的应用。两次说的话、留下的表、列、索引、约束必须逐项相同；旁边那一份的表与每一行必须一点没变，之后它自己也迁移得成。迁移里有去掉索引、唯一约束、检查约束，一对一的关系改成多对一，改列的类型，加两张互相引用的表。
  - 四种位置：`app`；`app` 后面列着 `public`；应用在 `public`、别人在 `app`；名字里有大写与点、要加引号的 schema。
  - 自己的索引被手工删掉，而旁边有同名的；定好计划之后、删之前索引才没了的，另有一条，因为查对了 schema 之后只剩这个口子；自己的序列没有了，而旁边有同名的；自己的 schema 空着，而后面列着的 `public` 有整份应用；后来多出一个与用户同名的 schema；`search_path` 里的 schema 一个也不存在。后三种，附着、挂钩子的 `setup`、不挂的 `setup`、比较、迁移、补基线、两种写明安装的，逐个写出结果。
  - 锁：一份应用拿着迁移的锁，或正在开始、结束安装，同一份的另一个进程拿不到，别的应用拿得到；一份的计时器正在触发时，另一份的照样触发（`src/the_lock_of_the_triggers_test.mbt`）。
- 类别普查（修复后）：非测试代码里所有查系统表、用名字删东西、拿锁的地方。

  | 哪里 | 以前 | 现在 |
  |---|---|---|
  | `catalog.mbt` 的表、列、索引、检查约束；`text_collation.mbt`；`unfinished_run.mbt`；`unchanged_since_made.mbt`；`physical_names.mbt` | 写死 `public` | `current_schema()` |
  | `external_blob_ledger.mbt` 找队列；附着时查框架的表 | 看得见的都算 | `current_schema()`；后者改用 `introspect_database_catalog`，不再另有一条查询 |
  | 建外键之前查有没有（`sql_compiler.mbt`、`ddl_executor.mbt`） | 整个库里同名就算有 | 只看这张表上的 |
  | `DROP INDEX IF EXISTS`（`ddl_executor.mbt` 四处，`relation_indexes.mbt` 一处） | 只写名字 | 写明自己的 schema，都经过 `drop_own_index_in_tx` |
  | 去掉一列之前先删它的索引（`unclaimed_links.mbt`） | 只写名字 | 只在 SQLite 上这样做；PostgreSQL 去掉列时自己会带走索引 |
  | `DROP TABLE`（`ddl_executor.mbt`、`unclaimed_links.mbt`）、`ALTER TABLE … DROP CONSTRAINT IF EXISTS` | 只写表名 | 不用改：删表的那个事务里先在自己的 schema 里查到了它，再数它的行；约束跟着表走 |
  | `CREATE … IF NOT EXISTS` | 数据库只看 `current_schema()` | 不用改 |
  | 编号用的序列（`nextval`、`setval`） | 只写名字 | 仍只写名字；附着时自己的 schema 里没有它就拒绝，写明建它的语句 |
  | 安装的锁、迁移的锁、计时器的锁 | 一个库一把 | 一个 schema 一把，键由 `own_lock_key` 算；`public` 的键不变 |
  | `to_regtype`（列的类型） | 照 `search_path` | 不变：扩展与自定义类型可以装在别处 |

- 修复分四步：`a8337d36` 改查表、删索引与锁，`7d75203e` 加上「自己没有、后面有」的拒绝，`66236ea4` 让带着安装选项的钩子照样能装，`9f4eba83` 并入「安装不用别人的表」那一批时，改了它带来的安装锁与去掉一列时的删索引。
- 是不是新库：由 `tables_further_on` 判断，建库、附着、比较、迁移、补基线都先问它，那时一张表也还没有建。自己没有而后面有的，只有写明安装才放行；自己的 schema 是靠 `"$user"` 得来的，写明安装也不放行。
- 没有修的，另记为 OOS-176：读写行的语句仍只写表名。自己的 schema 里缺一张表、`search_path` 后面又有同名的，就读写到别人那张上；`tables_further_on` 只在自己一张框架的表也没有时才拒绝。例外与避法写在升级说明第 8 节。
- 不管的：应用的 schema 不存在时框架不建，一开始就报 `3F000`，写明怎样设；一个应用的连接 `search_path` 不一致，框架看不出来，写在升级说明第 8 节。
- red-first 证明：`scripts/escape-proof.sh`，修复之前的 `1e4fa899`，PostgreSQL，native 与 js 都是 `red [test-failure]`：`applications_in_schemas_wbtest.mbt` 其中 8 条全部失败（第 9 条「they are installed at the same time」查的锁那时还没有），`the_lock_of_the_triggers_test.mbt` 里另一份应用的那一条失败。删索引那一条（「an index that is gone meanwhile」）红在正处：旁边那份应用少了两个索引。其余几条在旧代码上，第二份应用多半连装都装不成，单看变红分不出是哪一处造成的，所以另在修好的代码上各改坏一处（PostgreSQL，js）：
  - `DROP INDEX` 只写名字：「an index that is gone meanwhile」失败，旁边那份应用少了两个索引；其余的通过。
  - 安装的锁整个库一把：「they are installed at the same time」失败，另一份应用也要等。
  - 去掉列时在 PostgreSQL 上也先按名字删索引：「an index that is gone meanwhile」失败，旁边那份应用少了一个索引。
  - 不查编号用的序列在不在：「ids are not counted in the sequence of another one」失败。
  - 查外键不限定是哪张表：「each is as if it were alone」与「what one lacks」失败，自己的外键没有建。
- 最小 schema 复现（下游报告时必填）：不适用。
- 依赖缺陷（仅 C2）：不适用。
