# Another task comes between statements of a migration that have to be one whole

```escaped-defect
issue: #23
tier: full
mechanism: transaction-boundary
module: migration, driver
lanes: wbtest, contract
status: closed
fix-commit: a8780715
```

修 OOS-56（`2026-12-24-another-tasks-statement-falls-into-an-open-sqlite-transaction.md`）时带来，合并之前由独立检查查出。证据目录：`docs/write-surface-closure/evidence/oos-56/`，下文写作 `R/`。

## Escaped defect

- 症状：只在 SQLite 上。迁移在事务之外连着执行几条语句，别的任务在等连接时，会插到它们中间。
  1. 重建表要先关外键、建完再打开。关着的时候，别的任务提交了指向不存在的行的引用，留在库里。
  2. 打开外键的那一条也要排队。试算本身没有跑成时，它等满 5 秒被放弃，错误没有报出来，这个连接从此不查外键。
  3. 生成差异时的试算同样会关外键；它开始事务时被放弃，就不声不响地改用不准的删除范围。
  4. 重建之前查过没有放不下的值，查完到重建之间别的任务写进一个，存进了新表。
  5. 读目录是一串语句，读到一半别的任务重建了一张表，这张表读出来没有列。
  6. 两个模型同时 `setup`，两个都得到「装好了」，清单是后一个的；两边逐条交替建表，同名的表可能是对方建的，没有自己声明的列或 `CHECK`，以后也查不出来。
  7. 语句被放弃时，错误的种类丢了：`QueryFailed`、`InstallFailed`、`Unsupported`，或者 `MigrationLockBusy`（其实没有别人持有）。取锁后的核对被放弃，或释放锁的 `DELETE` 被放弃，自己的租约留着，要等 30 秒才能重跑。
  8. 迁移已经提交、正等着释放锁时被取消，进程内的锁没有放，这个 driver 从此不能再迁移（`66db4bbd` 上的复查查出，是那时的修法带来的）。
- 证据（测试输出）：`R/statement-given-up-before.txt`（把每一步的每一条语句各放弃一次）、`R/proofs.txt`。
- 层：migration；driver 没有「这几条是一个整体」的说法。
- 根因（机制，而不是看得见的失败）：以前 SQLite 的语句之间不会让出，几条连着的语句碰巧是一个整体，迁移靠着这一点，却没有写出来。加了排队之后，每条语句结束都把连接交给下一个等着的。
- 最近的现有测试（路径；没有则写「无」和应负责的 lane）：`src/driver/statements_beside_a_transaction_test.mbt`，它只看单条语句与单个事务。迁移旁边有别的任务的测试没有。
- 逃逸证明（escape-proof 命令与结果）：修复前（`9a0c4fe1`）`src/migration` 的 147 个测试在 native 与 js 上全部通过。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：迁移的测试都是库里只有迁移一个任务。
- 要补的覆盖（层、推导方法、目标文件）：
  - `src/migration/migration_beside_other_tasks_wbtest.mbt`：迁移时别的任务不停地写与派发；把两种 `setup`、生成差异（试算跑得成与跑不成）、单事务迁移、分批迁移、带试算的迁移各自的每一条语句放弃一次，每次都要报 `ConnectionBusy`、外键开着、不留租约、重跑成功且结果相同。两个不同的模型同时安装（列不同、`CHECK` 不同；两种 `setup`、谁先开始、连接是否正被占着，各种组合），库里的表要与只装胜出的那个完全相同；同一个模型由两边同时安装，两边都装好，谁也不等自己。释放锁时被取消，或一直等不到连接。
  - `src/driver/held_connection_test.mbt`：占着连接的一段，八种结束（正常、抛错、里面的事务抛错、提交失败、提交与回滚都失败、事务没有结束、被取消、里面的事务被取消）之后，做过的留着，驱动空着；占不到、用错时机、占着时关闭。
  - `src/migration/foreign_keys_off_wbtest.mbt`：正常、抛错、取消，以及里面的事务抛错、提交失败、提交与回滚都失败、被取消之后，外键都开着，驱动没有关；真打不开时报错，驱动已关闭。
- 修复：
  - `@driver.with_connection_held(cap, driver, f)`（`cdac5236`）。SQLite 上从头到尾占着连接，`f` 拿到的驱动不再排队，里面照常可以开事务；占不到就报 `ConnectionBusy`，`f` 没有开始。做法是向驱动开一个事务取得连接，随即 `ROLLBACK`，结束时再交还，所以公开的 `DatabaseDriver` 没有变，应用包装过的驱动只要照常转交事务，就同样有效。PostgreSQL 上直接调用 `f(driver)`，行为不变。
  - 从查放不放得下、读目录，到外键重新打开，都在这一段里（`45110d9d`）。外键打开之后读回来核对；打不开就关闭驱动并报错。抛错与取消也走这一步。
  - 读目录改成一条语句。
  - `MigrationEngine::setup` 与挂了钩子的 `Controller::setup`（`a8780715`）：先不占连接看一次清单，接上已有的库时到此为止，不写。要安装时占住连接，再看一次，从这里到建表、钩子的 `on_setup`、算初始值、写清单一直占着；后来的模型看到清单已经写好，报 `ManifestMismatch`，一张表也没有建。先前的修法（`45110d9d`、`594edd68`）只在写清单那一刻占着，挡不住交替建表。PostgreSQL 上写清单之前多读一次，但不占连接，空档变小而没有关上；这在以前就有，不在本条。
  - `ConnectionBusy` 一路保留种类。同一处转换里，别的驱动错误、存储错误与运行时错误也不再压成 `QueryFailed` 的一段文字，这一点 PostgreSQL 上同样变了。试算没有跑成时报错，不改用不准的范围。取锁后多余的核对去掉（那条写入影响了一行就是取到了）；释放锁防着取消（`a8780715`）；删租约等满时再试一次，仍不成就留给租约到期，进程内的锁照放，下一次迁移的 `MigrationLockBusy` 写明租约什么时候到期。
- 类别普查（修复后）：`R/one-whole-census.txt`，由脚本列出 `src/` 里在事务之外直接在驱动上执行的函数（修好时 101 个、143 处；合入「迁移缺陷」第一批后，migration 的各条重列过，共 106 个、148 处），逐个写明后一条是不是靠着前一条、为什么安全或怎样改；末尾另列几个函数连着用的。除「已改」的几处与逐条放弃的测试走到的语句以外，都是读码所得。归起来：

  | 位置 | 状态 |
  |---|---|
  | `PRAGMA foreign_keys` 关与开（重建表、试算）；先查放不放得下再重建；重建用的索引清单 | 已改，实测 |
  | `introspect_database_catalog`：表、列、索引分开读 | 已改成一条语句，实测 |
  | 迁移锁：写入之后另外核对；释放 | 已改，实测。续期是一条带持有者条件的写入，等满时迁移停下并释放锁，实测可以重跑 |
  | 两个不同的模型同时 `setup`，经 `MigrationEngine::setup` 或挂了钩子的 `Controller::setup` | SQLite 已改，实测：落败的一方一张表也没有建。PostgreSQL 见上。没有挂钩子的 `Controller::setup` 不看也不写清单，不在内 |
  | 同一个模型连着的建表、建索引、建控制表 | 安全：每条都是 `IF NOT EXISTS`，建出来的相同。模型不同时不安全：同名的表是先建的那个形状，后来的不会发觉，见上一行 |
  | 运行记录、`_MigrationOpLog_`、逐条建表与登记：先查、再写 | 安全：只有持有迁移锁的一个写。写不进时报错，重跑从记录接着走 |
  | 差异里的行数与要删的行；接管之前的检查 | 安全：在迁移的事务里再核对，或由数据库的约束拒绝 |
  | 分批迁移的批与批之间 | 安全：本来就允许别的任务写，两种库相同；每批是一个事务，进度写在同一个事务里 |
  | 生成差异、`find`、`find_page`、只读的派发：读好几条才凑成一个结果 | 与 PostgreSQL 的默认隔离级相同：可能是前后两个时刻。需要同一时刻的，放进事务读 |
  | `set_global_value`：先核对、再写 | 安全：写的那一条自己带着「不比现在的旧」的条件 |
  | 发件箱、计时器、异步任务 | 安全：各是一条语句或一个事务，按租约核对 |
  | `VACUUM` | 没有用到 |
  | 计时器已经触发并提交，提交后的通知等满被放弃，报告写成 `FailedRetry` | 不在本条：库里已记为触发，错的只是报告，登记为 OOS-90 |
- red-first 证明（修复后；命令与结果）：`R/proofs.txt`，`escape-proof.sh` 对 `9a0c4fe1`，native 与 js 都是 `red [test-failure]`：`migration_beside_other_tasks_wbtest.mbt` 的 5 个测试都失败，原有的 147 个都通过。对 `66db4bbd` 再跑一次，后来加的 3 个（两个模型的表、释放锁时被取消、租约留到到期）在 native 与 js 上都失败，其余都通过。跑的时候把 `foreign_keys_off_wbtest.mbt` 移开：它与 `held_connection_test.mbt` 测的是新加的函数，修复前编译不过，不算红。
- 最小 schema 复现（下游报告时必填）：不适用（检查发现）。
- 依赖缺陷（仅 C2）：不适用。
