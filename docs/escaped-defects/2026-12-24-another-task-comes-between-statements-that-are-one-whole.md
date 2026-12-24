# Another task comes between statements of a migration that have to be one whole

```escaped-defect
issue: #23
tier: full
mechanism: transaction-boundary
module: migration, driver
lanes: wbtest, contract
status: closed
fix-commit: 45110d9d
```

修 OOS-56（`2026-12-24-another-tasks-statement-falls-into-an-open-sqlite-transaction.md`）时带来，合并之前由独立检查查出。证据目录：`docs/write-surface-closure/evidence/oos-56/`，下文写作 `R/`。

## Escaped defect

- 症状：只在 SQLite 上。迁移在事务之外连着执行几条语句，别的任务在等连接时，会插到它们中间。
  1. 重建表要先关外键、建完再打开。关着的时候，别的任务提交了指向不存在的行的引用，留在库里。
  2. 打开外键的那一条也要排队，等满 5 秒被放弃，错误没有报出来，这个连接从此不查外键。
  3. 生成差异时的试算同样会关外键；它开始事务时被放弃，就不声不响地改用不准的删除范围。
  4. 重建之前查过没有放不下的值，查完到重建之间别的任务写进一个，存进了新表。
  5. 读目录是一串语句，读到一半别的任务重建了一张表，这张表读出来没有列。
  6. 两个模型同时 `setup`，两个都得到「装好了」，清单是后一个的。
  7. 语句被放弃时，错误的种类丢了：`QueryFailed`、`InstallFailed`，或者 `MigrationLockBusy`（其实没有别人持有）。取锁后的核对被放弃，或释放锁的 `DELETE` 被放弃，自己的租约留着，要等 30 秒才能重跑。
- 证据（测试输出）：`R/statement-given-up-before.txt`（把每一步的每一条语句各放弃一次）、`R/proofs.txt`。
- 层：migration；driver 没有「这几条是一个整体」的说法。
- 根因（机制，而不是看得见的失败）：以前 SQLite 的语句之间不会让出，几条连着的语句碰巧是一个整体，迁移靠着这一点，却没有写出来。加了排队之后，每条语句结束都把连接交给下一个等着的。
- 最近的现有测试（路径；没有则写「无」和应负责的 lane）：`src/driver/statements_beside_a_transaction_test.mbt`，它只看单条语句与单个事务。迁移旁边有别的任务的测试没有。
- 逃逸证明（escape-proof 命令与结果）：修复前（`9a0c4fe1`）`src/migration` 的 147 个测试在 native 与 js 上全部通过。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：迁移的测试都是库里只有迁移一个任务。
- 要补的覆盖（层、推导方法、目标文件）：
  - `src/migration/migration_beside_other_tasks_wbtest.mbt`：迁移时别的任务不停地写与派发；把 `setup`、生成差异、单事务迁移、分批迁移、带试算的迁移各自的每一条语句放弃一次，每次都要报 `ConnectionBusy`、外键开着、不留租约、重跑成功且结果相同。
  - `src/driver/held_connection_test.mbt`：占着连接的一段，八种结束（正常、抛错、里面的事务抛错、提交失败、提交与回滚都失败、事务没有结束、被取消、里面的事务被取消）之后，做过的留着，驱动空着；占不到、用错时机、占着时关闭。
  - `src/migration/foreign_keys_off_wbtest.mbt`：正常、抛错、取消之后外键都开着；打不开时报错，驱动已关闭。
- 修复：
  - `@driver.with_connection_held(cap, driver, f)`（`cdac5236`）。SQLite 上从头到尾占着连接，`f` 拿到的驱动不再排队，里面照常可以开事务；占不到就报 `ConnectionBusy`，`f` 没有开始。做法是向驱动开一个事务取得连接，随即 `ROLLBACK`，结束时再交还，所以公开的 `DatabaseDriver` 没有变，应用包装过的驱动只要照常转交事务，就同样有效。PostgreSQL 上直接调用 `f(driver)`，行为不变。
  - 从查放不放得下、读目录，到外键重新打开，都在这一段里（`45110d9d`）。外键打开之后读回来核对；打不开就关闭驱动并报错。抛错与取消也走这一步。
  - 读目录改成一条语句。
  - `setup` 写清单之前，占着连接再读一次；已经有别的模型就报 `ManifestMismatch`。PostgreSQL 上也多读这一次，但不占连接，空档变小而没有关上；这在以前就有，不在本条。
  - `ConnectionBusy` 一路保留种类。试算没有跑成时报错，不改用不准的范围。取锁后多余的核对去掉（那条写入影响了一行就是取到了）；释放锁时遇到等满就再试，最多试到租约本来到期的时候。
- 类别普查（修复后）：`src/` 里在事务之外、直接在驱动上执行的每一处（`R/direct-driver-calls.txt`），看后一条是不是靠着前一条。除写明实测的以外，都是读码所得。

  | 位置 | 状态 |
  |---|---|
  | `PRAGMA foreign_keys` 关与开：重建表、试算 | 已改，实测 |
  | 先查放不放得下、再重建表；重建用的索引清单 | 已改，实测 |
  | `introspect_database_catalog`：表、列、索引分开读 | 已改成一条语句，实测 |
  | 迁移锁：建表、写入、核对、释放 | 已改，实测。取锁本来就是一条写入 |
  | 两个不同的模型同时 `setup` | SQLite 已改，实测；PostgreSQL 见上。落败的一方已经建了自己的表；两边有同名的表时，留下的是先建的那个形状，列不对时写入会报错 |
  | 同一个模型同时 `setup`；`ERStorage::setup`、`setup_*_table`、`execute_managed_ddl` 等连着的建表 | 安全：每条都是 `IF NOT EXISTS`，清单是一条覆盖写，初始值在一个事务里 |
  | `sync_next_id`：`setup` 里读已有的 id | 安全：内存里的计数只会往上走，之后的写入自己也会推高它 |
  | `run_state.mbt`：先查运行记录、再写；`_MigrationOpLog_` 先查、再记 | 安全：只有持有迁移锁的一个写。写不进时报错，重跑从记录接着走 |
  | `apply_pre_recompute_ddl_with_op_log`：先看表在不在、再建、再登记 | 安全：别的任务不建这些表；真有同名的，建表报错。建完没有登记的，重跑时从目录看出来 |
  | 分批迁移的批与批之间 | 安全：本来就允许别的任务写，两种库相同；每批是一个事务，进度写在同一个事务里 |
  | 批准的行数与要删的行 | 安全：在迁移的事务里再核对一遍，对不上就停 |
  | 生成差异、补基线、核对现有的库：读好几条 | 与 PostgreSQL 相同：读到的可能是前后两个时刻。照着做之前在事务里再核对 |
  | `ERStorage::find`、`find_page` 等要读几条才凑成一个结果的 | 与 PostgreSQL 的默认隔离级相同：需要同一时刻的，放进事务读 |
  | `set_global_value`：先核对、再写 | 安全：写的那一条自己带着「不比现在的旧」的条件 |
  | 发件箱、计时器、异步任务：认领、确认、续期、清理 | 安全：各是一条语句或一个事务，按租约核对 |
  | `load_leased_trigger_progress`、`confirm_trigger_rescheduled_pending` | 安全：读回的结果按租约核对 |
  | `discard_unfinished_migration_run` 与正在跑的迁移 | 与 PostgreSQL 相同，不靠语句连着 |
  | `VACUUM` | 没有用到 |
  | 计时器的交互已经提交，提交后的通知等满被放弃，报告写成 `FailedRetry` | 不在本条：触发过的不会再触发，只是报告不对，登记为 OOS-78 |
- red-first 证明（修复后；命令与结果）：`R/proofs.txt`，对 `9a0c4fe1`，`migration_beside_other_tasks_wbtest.mbt` 的 5 个测试在 native 与 js 上都失败。另两个文件测的是新加的函数，修复前没有，编译不过，不算红。
- 最小 schema 复现（下游报告时必填）：不适用（检查发现）。
- 依赖缺陷（仅 C2）：不适用。
