# 调用没有返回时改交进去的清单，这次调用就照改过的做

```escaped-defect
issue: #23
tier: lightweight
mechanism: concurrency-race
module: storage, runtime, async_computations
lanes: facade-e2e, pg
status: closed
fix-commit: 1ca1e68e
```

- 症状：`claim_outbox_batch` 领取的是后来改成的主题；`cleanup_terminal_entries` 与 `cleanup_terminal_triggers` 核对的是一份状态清单、删除照的是另一份，没有到终态的条目被删掉；`find*` 与 `find_page` 的查询树在两条语句之间被改，结果一半按原来的请求。写面关闭任务账本的 OOS-39、OOS-43、OOS-45。这几处在 `b5fc3da9` 修好；检查时又查出两处同类的，在 `fix-commit` 修好：动作与计算里的读（`find_records`、`find_one`、`find_page`、`count`、`aggregate`、`lock_records`、`hydrate_lookups`、`find_first_relation_by_fields_for_update`）排在前一个操作后面时，等待期间改条件数组，只要一行的请求得到两行；条件处理函数改 `DispatchOptions.query`，`Get` 返回的行和列跟着变。
- 根因：这几个公开入口留着调用者的数组，过了一次等待、或过了一次应用自己实现的 `dialect()` 之后又去读。改为在入口取副本；读的条件与查询树在 `src/storage/detached_request.mbt` 一处复制。第一次修复把副本取在存储层的入口，而动作的读在到达那里之前先要排队；现在在公开方法的第一步取，任何等待之前。`DispatchOptions::detached` 在派发、到期排空与后台工人的入口取，业务事务的重试间隔在它的入口取。
- 核对过、没有改的：业务事务范围的读不排队，正忙时当场拒绝；条件、审计、提交后的读直接到存储层，存储层在第一条语句之前已取好副本；`reclaim_expired_leases` 与 `replay_dead_letter` 在等待之前就把清单拼进了语句。
- 回归测试：`src/given_to_the_application_engines_test.mbt` 中的 `given: a claim is of the topics it was asked for`、`given: a cleanup removes only entries with the statuses that were looked at`、`given: a read answers what it was asked, whatever becomes of the arrays it was asked with`
- red-first：`bash scripts/escape-proof.sh --target native|js src be7895e3 'given: *'` → `ESCAPE-PROOF: red [test-failure]`；在修复提交上 → `ESCAPE-PROOF: green`
- 后两处：`src/runtime/reads_ask_what_they_were_called_with_wbtest.mbt` 的三条 `asked: *`；`bash scripts/escape-proof.sh --target native|js src/runtime 68fbc560 'asked: *'` → native 与 js 都是 `ESCAPE-PROOF: red [test-failure]`，3 条全部失败；修复之后两种库、native 与 js 全部通过
- 又一处，在 `6a23db62` 修好：`cleanup_async_tasks` 逐张任务表清理，表与表之间会调用应用的回调；回调改了重试的选项，下一张表就照改过的等。改为在入口取副本。回归测试 `src/given_to_the_application_engines_test.mbt` 的 `given: a cleanup waits as long as it was told when it was called`；`bash scripts/escape-proof.sh --target native|js src 1a4a06f2 'given: a cleanup waits*'` → native 与 js 都是 `ESCAPE-PROOF: red [test-failure]`，1 条失败。修复之后两种库、native 与 js 都通过
