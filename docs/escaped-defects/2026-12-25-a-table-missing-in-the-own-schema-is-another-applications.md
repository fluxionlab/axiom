# 自己的 schema 里缺一张表，就读写到旁边那份应用的同名表上

```escaped-defect
issue: #27
tier: full
mechanism: migration-state
module: storage, runtime, migration, async_computations
lanes: wbtest, pg
status: closed
fix-commit: d2baddf4
```

登记：OOS-176。前一张卡片是 `2026-12-25-an-application-in-a-schema-of-its-own-is-looked-for-in-public.md`（OOS-169）：那里改的是查系统表、删索引与锁，读写行的语句没有动。

## Escaped defect

- 症状：PostgreSQL 上，`search_path` 是 `app,public`，旁边那份应用在 `public`，自己的 `app` 里缺一张表。
  - 没有声明计时器的应用，`ManagedWorker` 每一轮取走旁边到期的计时器，办不成，6 轮之后成了 `dead_letter`，旁边那份再也不办。
  - 声明了发件箱而装库时没有挂引擎的，收到旁边的消息，并标成已办。
  - 不挂迁移引擎附着（`Attach`），而模型比库里多一个实体的，行写进旁边的同名表，不报错。
- 证据（测试输出，修复之前）：见下面的 red-first 证明。
- 层：storage、runtime、migration、async_computations。
- 根因（机制，而不是看得见的失败）：框架执行的语句只写表名，由数据库照 `search_path` 找，所以「自己的 schema 里有这张表」是每条语句的前提。没有一处保证它：没有声明队列的模型不建队列的表，后台的工作却照样去看；附着只在自己一张框架的表也没有时才拒绝。
- 最近的现有测试（路径；没有则写「无」和应负责的 lane）：`src/migration/applications_in_schemas_wbtest.mbt`。两份应用的模型相同，表也都齐，没有「模型比旁边少」与「少一张表」。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：已有「旁边还有谁」这一维，没有「旁边有而自己没有的是什么」。
- 要补的覆盖（层、推导方法、目标文件）：`src/migration/tables_missing_in_the_own_schema_wbtest.mbt`。每个场景都是两份应用在一个库里，末了旁边那一份的表与每一行必须一点没变。
  - 模型比旁边少：没有发件箱、没有计时器的，与只声明发件箱而不挂引擎的；两种装法；旁边那份先装或后装。自己跑一轮什么也取不到，旁边那份随后照常办它自己的。
  - 自己少一张表：表名不手写，取旁边那份在库里的每一张表与编号用的序列（迁移自己的四张除外，它们先在自己的 schema 里查到了才用），逐张改名，三种附着都要拒绝并写出是哪一张；框架的表，照报错里的语句建了就能附着。
  - 模型比库里多一个实体；迁移之前少了一张实体表或关系表；旧版本装的、没有那两张队列表的库，旁边没有别人时照常附着，有别人时拒绝，迁移一次就补上。
- 类别普查（修复后）：会按名字用到的表，由 `src/internal/own_tables` 的 `tables_by_name` 说定，不另列一份。

  | 表 | 从哪里来 | 缺了怎样 |
  |---|---|---|
  | 框架在每个库里都有的（字典、幂等、大对象的两张登记表、编号用的序列） | `@storage.framework_tables` | 安装、迁移时建；附着时旁边有同名的就拒绝 |
  | `_Outbox_`、`_ScheduledTrigger_` | `@own_tables.queues` | `search_path` 后面还有别的 schema 时，不论声明没声明，安装、迁移都建；附着时同上 |
  | 异步计算的任务表 | 挂着的引擎的 `task_tables`；迁移引擎从模型推出 | 同上 |
  | 实体与关系的表（事件表在内） | `ERStorage` 的表映射 | 附着、迁移开头，旁边有同名的就拒绝 |
  | `_MigrationManifest_`、`_MigrationOpLog_`、`_MigrationRunState_`、`_MigrationLock_` | 迁移引擎 | 不用查：先在自己的 schema 里查到了才读，锁的那张用之前先建 |

- 修复：
  - 判断交给数据库：`@own_schema.found_elsewhere` 用 `to_regclass` 问每个名字找到的是哪一张，落在别的 schema 里的就是。视图、分区表、外部表也算，因为语句同样会用到它们。
  - `Controller::setup_on` 的每个出口、迁移引擎的附着都问一次；迁移在动手之前，用前一个版本的清单问一次。
  - 两张队列表的建表语句从 `async_computations` 挪到 `internal/own_tables`，不挂任何引擎的 `setup` 也建得出来。
  - 何时多建：只看 `search_path` 后面还有没有别的 schema，不看那里此刻有没有同名的表。旁边那份应用可能后装，那时这一份正在跑。
  - 顺手：`axiom,"$user",public` 这样自己的 schema 已经写明在 `"$user"` 之前的，写明安装不再拒绝。
- 不管的：旧版本装的、缺队列表的库，附着之后旁边才装别的应用，或后来才把别的 schema 加进 `search_path`，正在跑的进程不会知道，下一次附着才拒绝。写在升级说明第 8 节。
- red-first 证明：`scripts/escape-proof.sh`，修复之前的 `2cc0f9de`，PostgreSQL，native 与 js 都是 `red [test-failure]`：`a table missing in the own schema:*` 6 条全部失败，`a schema that is written out before*` 1 条失败。取走计时器的那一条红在正处：旁边那份的计时器从没有试过变成试过一次、推到了以后。
- 改坏试验（js，每次只改一处，测试都变红）：安装时不建队列的表；迁移时不建；不挂引擎的附着不问；钩子交回 `Handled` 时不问；交回 `SkipInit` 时不问；迁移引擎的附着不问；迁移之前不问。
- 最小 schema 复现（下游报告时必填）：不适用。
- 依赖缺陷（仅 C2）：不适用。
