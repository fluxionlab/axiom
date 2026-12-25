# A migration throws away what a handler of the application answers

```escaped-defect
issue: #23
tier: full
mechanism: migration-state
module: migration
lanes: wbtest, pg
status: closed
fix-commit: c177b6ee
```

登记：`docs/write-surface-closure/write-surface-closure-review.md` 的 OOS-68。跟踪去向是该登记表，不另开 issue。

## Escaped defect

- 症状：目标是一组列的异步计算，迁移的差异推荐重算（`Changed`）。照选之后，`async_completion` 处理器只被调用一次，不带行，交回的值被丢弃；没有应用的任务已经作废，每一行留着旧值，迁移报成功。
- 证据（数据库行）：修复前跑 `src/migration/handler_values_written_wbtest.mbt`，三行都还是 `old+old`，应为处理器交回的值；两库、一次事务与分批、native 与 js 相同。
- 层：migration。
- 根因：重算异步计算时，只有目标是一列的按宿主逐行问处理器，其余的目标合在一个分支里，问一次，结果写成 `let _ = handler_fn(…)`。由事件驱动的计算早已为一组列另写了逐行的分支，异步的没有跟上；两条执行路径（一次事务的与分批的）各写了一遍，错得一样。
- 最近的现有测试（路径）：`src/migration/execution_contract_wbtest.mbt` 的 `online default backfill, … async task invalidation …`：目标是一列的异步计算，逐行比处理器交回的值。应负责的 lane：wbtest。
- 逃逸证明：`bash scripts/escape-proof.sh [--target js] src/migration 0e28eaad '*online default backfill, FilteredEntity*'` → `ESCAPE-PROOF: green`，native 与 js。
- 逃逸类别与子类：B2 缺实例。
- 类别依据：处理器的测试只有「一列」这一种目标的异步计算。
- 要补的覆盖（层、推导方法、目标文件）：`src/migration/handler_values_written_wbtest.mbt`，两库，一次事务与分批。
  - 一组列的异步计算：换版本与接管，两列与一列；处理器答全、只答一列、不答。
  - 交回的值没有地方写的，迁移失败，库不变：两列而答的不是 JSON 对象；异步与事件驱动 × 目标是实体与关系。
- 类别普查（修复后；B）：处理器两种（`async_completion`、`event_rebuild`）× 目标五种，两条执行路径相同。

  | 目标 | 异步 | 由事件驱动 |
  |---|---|---|
  | 一列 | 逐行问，写下（原来就对） | 逐行问，写下（原来就对） |
  | 一组列 | 逐行问，写下，covered | 逐行问，写下（原来就对） |
  | 全局值 | 问一次，写下（原来就对） | 问一次，写下（原来就对） |
  | 实体、关系 | 问一次，处理器自己写行；交回值的报 `InvalidApprovedDiff`，covered | 同左，covered |

- 持久化的旧数据：以前照推荐迁移过的，那些列是旧值。给计算一个新的 `version` 再迁移一次，由处理器交回每一行的值（升级说明第 1.6 节）。
- red-first 证明：取 `6a047deb` 的整份代码，只换上这一个测试文件（`escape-proof.sh` 会换上整个包的测试，别的文件用到新的声明，在修复前编译不过），native 与 js 各跑一遍，结果相同：两条测试都是断言失败，第一条读到 `old+old`，第二条里迁移报了成功。先跑的 SQLite 就失败；PostgreSQL 上的见上面的证据。在 `ed63ffda` 上都通过。
- 最小 schema 复现（下游报告时必填）：不适用（该任务的验收查出）。
- 依赖缺陷（仅 C2）：不适用。
