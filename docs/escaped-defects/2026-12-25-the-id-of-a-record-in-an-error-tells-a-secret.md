# 错误里的记录 id 带出机密

```escaped-defect
issue: #23
tier: lightweight
mechanism: admission-policy
module: runtime
lanes: facade-e2e
status: closed
fix-commit: d73c7a26
```

- 症状：应用抛出的 `ConcurrencyConflict`，`detail` 里的机密去掉了，`record_id` 里的原样带出。`PostCommitRerun` 的 `record_id` 也一样；`RecordNotFound` 的 `id` 以前就去。
- 根因：清洗错误时，把 `record_id` 当成声明里的名字，只修半个字符，不去机密。id 是数据，应用可以拿任何内容拼。
- 普查：`RuntimeError`、`StorageError` 里其余只当名字处理的字段，都是声明里的名字（实体、属性、交互、约束、计算）或操作名。`PostCommitPhaseFailure.record_id` 保持原样：它是真实的一行的 id，应用拿它去重跑，改了就找不到那一行。
- 不在本条：`cleanup_async_tasks` 的 `on_tasks_deleted` 把任务的参数或结果写进自己的错误。任务里哪些是机密，内核没有登记，见 `2026-12-24-an-error-outside-a-dispatch-tells-the-secrets-it-was-made-from.md`。
- 回归测试：`src/secrets_in_errors_test.mbt` 中的 `secrets in errors: the id of a record is told without them`
- red-first：`bash scripts/escape-proof.sh --target native|js src 19a58b10 'secrets in errors: the id of a record*'` → native 与 js 都是 `ESCAPE-PROOF: red [test-failure]`；修复之后通过。
