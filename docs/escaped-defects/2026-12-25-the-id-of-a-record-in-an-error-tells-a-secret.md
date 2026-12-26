# 错误里的记录 id 与业务事务的名字带出机密

```escaped-defect
issue: #23
tier: lightweight
mechanism: admission-policy
module: runtime
lanes: facade-e2e
status: closed
fix-commit: 322c603e
```

- 症状：应用抛出的 `ConcurrencyConflict`，`detail` 里的机密去掉了，`record_id` 里的原样带出。同样原样带出的还有：`PostCommitRerun` 的 `record_id` 与 `record_name`；`PostCommitRerun`、`BusinessTransactionBoundary`、`InsufficientIsolation` 的 `business_transaction_name`；`TransactionRetryExhausted`、`AfterCommitFailed` 的 `operation`，里面拼着记录的 id。
- 根因：清洗错误时把这些字段当成声明里的名字，只修半个字符，不去机密。它们是运行时给的，可以拿任何内容拼。
- 普查：`RuntimeError`、`StorageError`、`DriverError` 里其余不去机密的字段，都是声明里的名字（实体、属性、约束、违反码、交互、条件、计算、序列、幂等的命名空间）、数据库给的错误码与列名，或内核写死的文字（`OlderInternalState` 的 `message`）。`PostCommitPhaseFailure.record_id` 保持原样：它是真实的一行的 id，应用拿它去重跑，改了就找不到那一行。
- 不在本条，也没有修：`cleanup_async_tasks` 的 `on_tasks_deleted` 用上下文里的 `storage` 或 `tx` 读到机密列，再写进自己抛的错误，`AsyncCleanupFailure.error` 原样带出（在 SQLite 上实测，驱动错误与普通错误都是）。那两个入口读到的行，内核没有登记；要改就得换掉这个公开的上下文给的读取入口。
- 回归测试：`src/secrets_in_errors_test.mbt` 中的 `secrets in errors: an id and a name given at run time are told without them`
- red-first：`bash scripts/escape-proof.sh --target native|js src 19a58b10 'secrets in errors: an id and a name*'` → native 与 js 都是 `ESCAPE-PROOF: red [test-failure]`；修复之后通过。
