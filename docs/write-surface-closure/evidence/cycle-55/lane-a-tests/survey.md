# 普查：`e225a67` 上就有的、靠固定毫秒数定次序的测试

范围：`e225a67` 的 `src/**/*_test.mbt` 与 `*_wbtest.mbt` 里全部 `@async.sleep`、`@async.with_timeout`、`pg_sleep`、`retry_backoff_ms`、`lease_ms`，共 118 行、23 个文件，逐处读过。行号是 `e225a67` 的。只列，不改。结论是读码得出的，没有逐个压出来。

## 机器忙时会变红

| 位置 | 靠什么 | 什么时候红 |
|---|---|---|
| `src/runtime/pg_transaction_protocol_test.mbt:566-572` | 两个派发在关口互等，最多 200 次、每次 1 ms | 另一个派发晚到 0.2 s 以上，两个事务不重叠，没有冲突，`round_action_calls >= 3` 失败。**最容易红** |
| `src/async_computations/async_concurrency_and_retry_test.mbt:1425-1433` | 同上，250 次、每次 2 ms | 晚到 0.5 s 以上，`round_serializable_calls >= 3` 失败 |
| 同上 `:165-169`、`:692-696` | 等另一个任务走到，250 次、每次 2 ms，之后断言它到了 | 前一处要等另一个任务写一行、完成一个任务，超过 0.5 s 就红 |
| `src/migration/v2_rsm_hierarchy_and_lock_regression_wbtest.mbt:1292-1296`、`:1374-1378` | 等 PostgreSQL 的后端进程退出，20 次、每次 25 ms | 后端 0.5 s 之内没有退出 |
| `src/mesh_reference_archetype_test.mbt:2990-2994` | 等旁边一次更新做完，最多 2 s | 超过之后次序的断言失败 |
| `src/runtime/v2_hierarchy_retention_audit_test.mbt:555-559`、`:1690-1694` | 同上，2 s 与 3 s | 同上 |
| `src/driver/pg_driver_test.mbt:381`、`:568`、`:608`、`:717`、`:760` | 整段限时 5 s，`:717` 是 3 s | 里面要新开连接；本机连接停顿 2 到 8 s 时就超（见 `proposal.md` 第 4 节） |
| `src/async_computations/v21_outbox_concurrency_test.mbt:106-111`、`:169-174`、`:227-232`；`src/runtime/v21_row_lock_and_lock_records_test.mbt:404-409`、`:414-419` | 等另一个任务走到，至少 10 s，之后断言 | 停顿 10 s 以上 |
| `src/migration/v2_rsm_hierarchy_and_lock_regression_wbtest.mbt:1260`；`src/write_model_prototype/schedule_wbtest.mbt:177`、`:224`、`:282` | 整段限时 20 s；每个角色至多 30 s | 只在很长的停顿下 |

## 机器忙时不变红，但可能没有测到要测的

等的时间只为让另一方走到锁上。它来得晚，两边就先后做完，断言照样成立，那一次没有碰到竞争。

| 位置 | 固定的毫秒数 |
|---|---|
| `src/async_computations/async_concurrency_and_retry_test.mbt:172`、`:178`、`:237`、`:470`、`:482`、`:581`、`:595`、`:1393` | 60；40 或 20；5；30 |
| `src/async_computations/v21_outbox_concurrency_test.mbt:112` | 30 |
| `src/computations/scoped_sequence_contract_test.mbt:2281` | 15 |
| `src/driver/pg_driver_test.mbt:578`、`:622`、`:1025` | 50、50、20 |
| `src/driver/pg_driver_test.mbt:159`、`:944`、`:960` | `pg_sleep(0.02)`，占住连接 |
| `src/driver/pg_native_wbtest.mbt:101-108` | 25 ms 之后取消 2 s 的查询，另一个 10 ms 之后排队 |
| `src/mesh_reference_archetype_test.mbt:2995` | 120 |
| `src/pg_identity_concurrency_test.mbt:115` | 15 |
| `src/runtime/pg_business_tx_and_post_commit_test.mbt:995`、`:1012` | 15、5 |
| `src/runtime/pg_transaction_protocol_test.mbt:836`、`:875`、`:1570` | 20、20、15 |
| `src/runtime/v21_row_lock_and_lock_records_test.mbt:311`、`:454`、`:495` | 15、10、10 |
| `src/runtime/v2_hierarchy_retention_audit_test.mbt:560`、`:1695` | 150、120 |
| `src/storage/atomic_test.mbt:595`、`:681` | 10、10 |
| `src/storage/v21_concurrency_row_lock_test.mbt:442`、`:506`、`:563` | 100 |

## 不靠时间定次序

其余的：等一个标志的轮询（`pg_driver_test.mbt:390`、`:417`、`:583`、`:632`、`:775`、`:803`，两个层级测试与参考测试里的 `sleep(5)`），`pg_native_wbtest.mbt:16`、`:35` 的预热，以及 `retry_backoff_ms` 与 `lease_ms`：后者或用手动时钟，或只是两次尝试之间的间隔，次序不由它定。
