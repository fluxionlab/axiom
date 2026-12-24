# 普通列里碰巧与机密相同的值，发出去与重放时变成 `[REDACTED]`

```escaped-defect
issue: #23
tier: full
mechanism: admission-policy
module: runtime, async_computations
lanes: facade-e2e
status: closed
fix-commit: 19c06416
```

## Escaped defect

- 症状：机密列里是 `2026` 或 `stripe` 时，同一行普通列里的 `2026`、`stripe` 在发件箱、旧行（`old_record`）、计时器的载荷与外部过程的命令里都成了 `[REDACTED]`；处理函数照着办，办的就是错的内容，没有人知道。带幂等键的派发重放时，交回的行 id 是 `order-[REDACTED]`，普通 JSON 里与机密列同名的键不见，与第一次交回的不同；`after_dispatch` 的上下文也一样。
- 证据（测试输出，SQLite 与 PostgreSQL，native 与 js 相同）：见下面的红证明。`c12b4831` 上只有文本里的子串会被换掉；整数、小数、JSON 里的值与键名是 `15169191` 起合并三份代码时加进去的，没有发布过。
- 层：runtime（幂等记录、上下文）、async_computations（发件箱、计时器、外部过程的编码）。
- 根因（机制，而不是看得见的失败）：「不让机密漏出去」只有一种做法，就是把见过的值从所有文字里抹去，不分这段文字是说给人听的，还是要拿去办事的。值相同不等于是机密；只有声明说得准哪一列是。
- 最近的现有测试（路径；没有则写「无」和应负责的 lane）：`src/secrets_in_what_is_stored_test.mbt` 的 `sent as it is: *`，它把 `a [REDACTED]` 当成对的结果写进了期望。
- 逃逸证明（escape-proof 命令与结果）：在 `ca863b55` 的工作树里 `bash scripts/escape-proof.sh --target native|js src ca863b55 'sent as it is: *'`（用当时的测试）→ native 与 js 都是 `ESCAPE-PROOF: green`，2 条通过：测试跑了，它的期望里写着 `a [REDACTED]`。
- 逃逸类别与子类：C3 需求未定义。
- 类别依据：场景跑到了，断言照着当时的做法写。哪些内容可以按值改，当时没有定；现在定了：只有说给人听的错误可以。后续动作就是这条界线，写在升级说明第 6.4 节与下面的普查里。
- 要补的覆盖（层、推导方法、目标文件）：`src/secrets_in_what_is_stored_test.mbt`，两种库。
  - `sent as it is: a column that holds the same as a secret one`：机密的整数、小数、JSON，普通的 JSON、文本、整数、小数列里放同样的值；查发件箱、旧行、外部过程的命令、计时器，与计时器触发之后的事件行。
  - `a replay gives back what the first dispatch did`：行的 id、每种列、JSON 与文本里的键名都与机密相同；单独派发、业务事务、事件源三种，比较整份 `mutations`；上下文比较交回的、提交后处理函数收到的、存下的、重放的四处。
  - `src/idempotency_key_of_whom_test.mbt` 的 `idempotency key: what is not declared secret is compared, whatever it holds` 与 `idempotency key: a record that cannot be read is refused, and is not taken for done`：交互、业务事务、事件源。
- 类别普查（修复后）：产品代码里每一处用到「见过的机密值」（`SecretValues`）与按键名去的函数。包 `async_computations` 不再引入 `internal/secret_values`；编码要存、要发的内容的函数，参数里没有机密值，编译器保证不会再抹。

  | 位置 | 哪一种 | 做法 |
  |---|---|---|
  | `sent_record_json`：发件箱、旧行、计时器、外部过程的命令 | 办事的 | 只去掉这一行的机密列 |
  | `encode_idempotency_result_json`：`result_json` 与重放 | 办事的 | 事件先按声明去掉机密列（`redact_mutation_events`），编码时一字不改 |
  | `payload_item_kept`：事件行、遥测、提交后处理函数与审计回调收到的载荷 | 办事的 | 只按声明，见 `2026-12-25-the-secrets-of-a-record-in-a-payload-are-told.md` |
  | `idempotency_payload_digest`：同一个键的两份载荷是不是同一笔 | 办事的 | 只按声明，与事件行同一份。`main` 上按值抹去：机密的值出现在别的项里时，两份不同的载荷算成同一笔，第二笔悄悄不办 |
  | 幂等键（`idempotency_key`） | 办事的 | 照原样存；取自机密的声明不能编译 |
  | `fields_without`：`after_dispatch` 的上下文，每次派发结束时去一次，交回、交给提交后处理函数、存下的是同一份；重放与 `rerun_post_commit` 对给它的那一份再去一次 | 按键名 | 不按值改 |
  | `json_without`：提交后处理函数与副作用处理函数交回的值 | 按键名 | 不按值改。裁定里没有点名这一处，照上下文办 |
  | `sanitize_runtime_error_with_keys`、`redact_runtime_error`、`redact_storage_error`、`redact_driver_error`、`sanitize_secret_text`：所有入口抛出的错误 | 给人看的 | 按值 |
  | 同上，拒绝的 `params`（`redact_fields`） | 给人看的 | 按键名，也按值：它说的是错误。裁定里没有点名这一处 |
  | `after_commit.mbt` 的 `failures`、`post_commit.mbt` 的 `failures`：`post_commit_phase.failures` | 给人看的 | 按值 |
  | `AttemptRecords::redacted`：`drain_due_triggers` 报告里的错误文字 | 给人看的 | 按值 |
  | `last_error`、死信的原因、`_MigrationRunState_.error_message` | 给人看的 | 不存文字，只存哪一种错误与代码 |

- 删去的：`finish_idempotency_in_tx`。它按值抹去再存结果，没有任何调用者。
- 不再由框架去掉的：应用自己把机密写进普通列，或在上下文里换个名字交回的（OOS-129）。升级说明第 6.4 节写明怎样在升级之前查。
- 改了期望的旧测试，每一条都是因为它要求按值抹去：`src/async_computations/outbox_test.mbt`、`src/async_computations/v21_secret_pii_channels_test.mbt`、`src/hook_events_changed_test.mbt`、`src/secret_rule_changed_later_test.mbt`、`src/runtime/after_dispatch_context_secrets_test.mbt`、`src/runtime/business_transaction_known_secrets_test.mbt`、`src/runtime/v212_record_guard_runtime_test.mbt`、`src/runtime/v2_compliance_secret_pii_test.mbt`、`src/runtime/v21_idempotency_replay_test.mbt`、`src/runtime/v21_idempotency_replay_wbtest.mbt`；`src/secret_deep_in_kept_result_test.mbt` 要求 `result_json` 里按键名去到底，正好相反，改成上下文里去到底、`result_json` 里照原样。
- red-first 证明（修复后；命令与结果）：
  - `bash scripts/escape-proof.sh --target native|js src ca863b55 'sent as it is: *'` → native 与 js 都是 `ESCAPE-PROOF: red [test-failure]`，3 条全部失败（测试取自 `19c06416`，这个文件之后没有改过；下一条相同）。
  - `bash scripts/escape-proof.sh --target native|js src ca863b55 'a replay gives back what the first dispatch did'` → native 与 js 都是 `ESCAPE-PROOF: red [test-failure]`，1 条，失败。
  - 摘要的两条，修复前是 `538c403c`：这个包别的测试文件用到了那时没有的接口，`escape-proof.sh` 在那里只会得到编译失败，所以在 `538c403c` 的检出里只换上 `src/idempotency_key_of_whom_test.mbt`，逐条跑 `moon test`。SQLite，native 与 js 都是断言失败：
    - `what is not declared secret…`：四位的机密也出现在 `text` 里、`doc` 与 `text` 里的 JSON 只差与机密同名的键，这三种得到 `applied, replayed`，应为 `applied, PayloadMismatch`。机密只有一位的那一种，以前也比较（太短的值不抹）。
    - `a record that cannot be read…`：`"Some(Applied)" != "refused"`。
- 最小 schema 复现（下游报告时必填）：不适用。
- 依赖缺陷（仅 C2）：不适用。
