# 调用没有返回时改交进去的清单，这次调用就照改过的做

```escaped-defect
issue: #23
tier: lightweight
mechanism: concurrency-race
module: storage, async_computations
lanes: facade-e2e, pg
status: closed
fix-commit: b5fc3da9
```

- 症状：`claim_outbox_batch` 领取的是后来改成的主题；`cleanup_terminal_entries` 与 `cleanup_terminal_triggers` 核对的是一份状态清单、删除照的是另一份，没有到终态的条目被删掉；`find*` 与 `find_page` 的查询树在两条语句之间被改，结果一半按原来的请求。写面关闭任务账本的 OOS-39、OOS-43、OOS-45。
- 根因：这几个公开入口留着调用者的数组，过了一次等待、或过了一次应用自己实现的 `dialect()` 之后又去读。改为在入口取副本；读的条件与查询树在 `src/storage/detached_request.mbt` 一处复制。
- 回归测试：`src/given_to_the_application_engines_test.mbt` 中的 `given: a claim is of the topics it was asked for`、`given: a cleanup removes only entries with the statuses that were looked at`、`given: a read answers what it was asked, whatever becomes of the arrays it was asked with`
- red-first：`bash scripts/escape-proof.sh --target native|js src be7895e3 'given: *'` → `ESCAPE-PROOF: red [test-failure]`；在修复提交上 → `ESCAPE-PROOF: green`
