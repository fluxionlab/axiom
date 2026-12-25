# 迁移建的框架表缺列，启动时又不查框架的表在不在

```escaped-defect
issue: #23
tier: full
mechanism: migration-state
module: migration, storage
lanes: wbtest, pg
status: closed
fix-commit: 720b54d1
```

登记：`docs/write-surface-closure/write-surface-closure-review.md` 的 OOS-63 与 OOS-69。跟踪去向是该登记表，不另开 issue。

修复是 `aad84139`；`6dee88ce` 使报错一次给全：以前先报缺表，照着建了再报缺哪个索引，五张表都不在时要来回五轮。`720b54d1` 使 `setup` 先核对框架的表，再查没办完的事：队列表缺 `topic`、`trigger_kind` 这样的列时，js 上以前报的是 SQLite 原样的 `no such column`。测试 `a queue of the framework's without a column is told as such`，放到 `1553c099` 上 js 断言失败，native 通过（它的 SQLite 把不认得的双引号名字当成字符串）。

## Escaped defect

- 症状：
  1. 库里没有 `_RealDictionary_` 时，迁移建的只有三列，安装建六列，之后写字典项失败；`_DispatchIdempotency_` 迁移不建（OOS-63）。
  2. 清单相同时 `setup` 返回 `Exact`，不看框架的表在不在：任务表没有照升级说明改名的，启动成功，之后每次排任务的派发都报没有这张表。补基线查了几张，漏了任务表；缺列、缺索引都不查（OOS-69）。
- 证据（测试输出，修复之前，SQLite）：迁移之后 `_DispatchIdempotency_` 不存在。五张表逐一改名，`setup` 五次都成功；去掉 `_RealDictionary_` 的一列或计时器表的一个索引，`setup`、补基线与迁移都报成功。
- 层：migration（`ddl_executor.mbt`、`setup_acceptance.mbt`），storage（建表语句）。
- 根因：框架有哪些表、各有哪些列写了几遍：安装一份，迁移两份（记日志的与不记的），任务表的建表语句又抄了一份，接受检查另列一遍名字。迁移的那份停在早先的三列。
- 最近的现有测试（路径）：`src/migration/v2_ddl_compat_wbtest.mbt`，从已经装好的库开始，框架的表都在。
- 逃逸证明：该文件在提交 `0fb7602b` 上单独跑过，SQLite 与 PostgreSQL，native 与 js，全部通过。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：没有「库里框架的表缺了一样」这一维。
- 要补的覆盖（层、推导方法、目标文件）：`src/migration/framework_tables_wbtest.mbt`，两库，4 条。五张表都去掉再迁移，与安装建的逐列、逐索引相同，字典写得进浮点；五张表逐一不在，`setup` 与补基线都报出来并给出建表语句，任务表另提示改名，迁移会建上；少一列、少一个索引都报。五张表都去掉，照报错里的语句执行一遍，`setup` 就通过，表与安装建的相同（在 `baf11fac` 上这一条失败）。
- 类别普查（修复后；第二写者）：框架有哪些表，只有一处：每个库都有的在 `src/storage/framework_tables.mbt`，随声明而有的队列由 `src/migration/framework_tables.mbt` 加上，用的就是运行时建表的语句；列与索引的名字从语句里读出来。

  | 用在哪里 | 状态 |
  |---|---|
  | 迁移（单事务与分步）、安装 | covered |
  | `setup` 接上、补基线、安装之后的核对 | covered |
  | 迁移遇到已有而缺列的表 | covered：补得上的列由迁移补上，每一行都要有值的列在动手之前拒绝 |
  | 改过名的任务表，索引仍是旧名 | 不报：升级说明允许 |
  | 没有挂迁移钩子的 `Controller::setup` | 原来就自己建缺的表；缺列不查，没有修 |

- 持久化的旧数据：以前的迁移建出的三列的 `_RealDictionary_`，升级后 `setup` 与补基线拒绝，写明缺哪一列和 `ALTER TABLE … ADD COLUMN` 的语句；迁移自己补上。
- red-first 证明：取 PR 44 的头 `b9d1e26e` 那时的整份代码，只换上这一个测试文件（建表清单用一小段代替）；SQLite，native 与 js 结果相同：3 条都断言失败。修复之后，两种库、native 与 js 全部通过。PostgreSQL 那一半没有在旧代码上跑。
- 最小 schema 复现（下游报告时必填）：不适用。
- 依赖缺陷（仅 C2）：不适用。
