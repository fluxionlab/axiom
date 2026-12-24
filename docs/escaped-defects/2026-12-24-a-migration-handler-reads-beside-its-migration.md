# A migration handler reads beside the transaction of its migration

```escaped-defect
issue: #23
tier: full
mechanism: dialect-divergence
module: migration, runtime
lanes: wbtest, pg
status: closed
fix-commit: a2e3d1c8
```

修 OOS-56（`2026-12-24-another-tasks-statement-falls-into-an-open-sqlite-transaction.md`）时普查直接在驱动上执行的语句查出。证据目录：`docs/write-surface-closure/evidence/oos-56/`，下文写作 `R/`。

## Escaped defect

- 症状：迁移调用处理器时给它一个 `controller`，处理器在迁移的事务里运行，这个 `controller` 却走驱动。同样的处理器在两种库上结果不同（`R/handler-before.txt`）：
  1. 单事务的迁移里，SQLite 上读得到这次迁移已写的值，PostgreSQL 上读不到。
  2. PostgreSQL 上，迁移去掉一张表的检查约束之后，处理器读这张表一直没有回答（探针限时 3 秒，用满）。
  3. 处理器里派发或擦除，SQLite 拒绝，PostgreSQL 照做并单独提交：迁移失败回滚之后它仍留着，续跑时处理器再跑一遍，就再写一次。实测 3 行数据、每次处理派发一次，第一次在第 2 行失败、续跑成功，单事务留下 5 条，分批留下 4 条，该有 3 条（`R/handler-dispatch-resumed.txt`）。
- 证据（测试输出）：`R/handler-before.txt`，探针 `R/handler-before.mbt.txt`。
- 层：migration（交给处理器的上下文）与 runtime（`Controller` 的读方法只会走驱动）。
- 根因（机制，而不是看得见的失败）：处理器的上下文装的是应用的那个 `Controller`，它不知道自己正在哪个事务里。SQLite 只有一条连接，读碰巧落进迁移的事务；PostgreSQL 从连接池另取一条，看不到没有提交的内容，还会等迁移自己的锁。
- 最近的现有测试（路径；没有则写「无」和应负责的 lane）：`src/migration/v2_rsm_hierarchy_and_lock_regression_wbtest.mbt` 的 `rsm_state_graph_mapping_migration covers single-tx and batched Keyset paths on SQLite and PostgreSQL`，它的处理器经 `controller` 读，两种库都跑。
- 逃逸证明（escape-proof 命令与结果）：修复前全部 native 测试里，处理器在开着的事务里直接用驱动 283 次，涉及 5 个测试，都通过（`R/runtime-census.txt`）。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：这些处理器读的都是这次迁移没有改过、也没有锁住的内容，走哪条连接结果都一样。
- 要补的覆盖（层、推导方法、目标文件）：`src/migration/handler_reads_in_transaction_wbtest.mbt`，两库 × 单事务与分批：读这次迁移写过的行，且表被迁移锁住；这个 `controller` 上所有会写或会开事务的公开方法（派发三种、业务事务、擦除、保留期清理、按时间重算、`setup` 两种、提交后回调的重跑两种、通知钩子），以及收它的 `reserve_sequence_range`、`settle_external_process`、`drain_due_triggers`、`MigrationEngine` 的建基线与迁移，逐个立刻被拒绝，迁移照常完成，没有多写一行；事务结束之后再用留下的 `controller`，拒绝，别的事务开着时也一样。
- 修复：`Controller::reading_in(cap, tx)` 交出一个只经 `tx` 读的 `Controller`；要自己开事务或写的，立刻报 `DriverError::TransactionCapability`，错误文字写明该怎么改。不一定会走到开事务的（没有声明保留期的清理、`Attach` 的 `setup`）和本来就只该在提交之后跑的（提交后回调的重跑、通知钩子），在入口拒绝；其余由只读的驱动拒绝。
- 类别普查（修复后）：构造 `MigrationHandlerContext` 的 10 处（`keyset_batch.mbt` 3 处、`recompute_executor.mbt` 7 处）都改用它；`grep -rn 'MigrationHandlerContext::new' src/migration` 没有别的。
- red-first 证明（修复后；命令与结果）：`R/proofs.txt`，对 `0e28eaad`。native 上 3 个新测试都失败，`red [test-failure]`。js 上后两个各自 `red [test-failure]`；读被锁住的表那一个，修复前在 js 上一直不返回，测试里的限时也停不住它，超过 10 分钟后停掉，所以没有正式的红。
- 最小 schema 复现（下游报告时必填）：不适用（普查发现）。
- 依赖缺陷（仅 C2）：不适用。
