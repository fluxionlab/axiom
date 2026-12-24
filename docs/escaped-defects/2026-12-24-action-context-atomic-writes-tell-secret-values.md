# The error of a failed action told the secret values an atomic write was given

```escaped-defect
issue: #23
tier: full
mechanism: admission-policy
module: runtime
lanes: facade-e2e, pg
status: closed
fix-commit: 53b703d510de3e4bfe8aec66dc7f43037e7ca046
```

修复 `2026-12-20-action-context-atomic-writes-skip-downstream-propagation.md` 时发现，同一个提交修复。不另开 issue。

## Escaped defect

- 症状：动作对标了 `Secret` 的列做 `atomic_compare_and_set` 之后失败，派发交给调用方的错误里，`expected`、`next`、`default_value` 是明文。同样的值经 `update_fact` 写入，错误里是 `[REDACTED]`。
- 证据：`src/action_atomic_write_events_test.mbt` 的 `the secret values of an atomic write of an action are taken out of what the dispatch tells`。在 `79a9b9ce` 上，同一句错误消息 `token-of-a, guessed-one, new-one`：经 `update_fact` 得到 `[REDACTED], guessed-one, [REDACTED]`；经比较设置，不论写成与否，三个值都原样出现。SQLite 与 PostgreSQL、native 与 js 相同。
- 同族检索：`2026-12-23-secret-values-known-in-a-business-transaction.md`，同一份「已知机密值」名单的另一处遗漏。那一条的普查表里「派发的处理器写入时给出的值」一行记为 covered，核对的是 `create_fact`、`update_fact`，没有单列原子写。
- 层：runtime。
- 根因（机制，而不是看得见的失败）：两条途径都没有经过原子写。
  - 写方法收到的值，由每个方法各自登记（`collect_secret_values_from_fields`），两个原子写方法没有做；
  - 被替换掉的旧值，由变更事件带出，在派发失败时统一登记；原子写没有事件，旧值也就没有登记。
- 最近的现有测试：`src/runtime/business_transaction_known_secrets_test.mbt` 与 `src/runtime/dispatch_event_secrets_test.mbt`，处理器的写入只用 `create_fact`、`update_fact`、`delete_fact`。应负责的 lane：facade-e2e。
- 逃逸证明：最近的现有测试在修复前通过（`51aa31e9` 的完整 `bash scripts/ci.sh` 退出码 0，产品代码与 `79a9b9ce` 相同）。结论是「green：测试跑了，但看不见」。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：测试机制正常，缺的是「值由哪个写方法收到」这一维里的原子写。
- 修复：两个方法在写之前登记收到的值：增量的 `delta`，比较设置的 `expected`、`next`、`default_value`，写成与否都登记。旧值随变更事件登记，用的是既有的那一处。
- red-first 证明：同 `2026-12-20-action-context-atomic-writes-skip-downstream-propagation.md` 所列的命令，这个测试在其中，`79a9b9ce` 上失败，修复后通过。
- 类别普查（修复后），`ActionWriteContext` 收到列的值的全部写方法：

  | 写方法 | 状态 |
  |---|---|
  | `create_fact`、`create_facts_batch`、`update_fact`、`create_relation`、`update_relation` | covered：方法开头登记（既有） |
  | `atomic_increment`、`atomic_compare_and_set` | covered（本条） |
  | `delete_fact`、`delete_relation` | 不收列的值；删掉的行随事件登记（既有） |

  `update_fact`、`delete_fact` 的条件里写的机密值不登记，读方法的条件也一样：只读过代码。条件里的值是应用自己给的，不是内核读出来的；要不要登记是另一个问题，不在本条的性质之内。
- 最小 schema 复现：在测试文件里，一个有机密列的实体与一个交互。
- 依赖缺陷（仅 C2）：不适用。
