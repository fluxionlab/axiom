# 文本里是 JSON 时，与机密列同名的键原样存进内核的表

```escaped-defect
issue: #23
tier: full
mechanism: admission-policy
module: runtime, async_computations
lanes: facade-e2e, contract
status: closed
fix-commit: 0526435b
```

## Escaped defect

- 症状：机密列叫 `pin`。应用放进 `after_dispatch` 上下文的文本是 `{"pin":"…"}` 时，这段文本原样交回调用方，也原样存进 `_DispatchIdempotency_.context_json`，留到这一行被清理。`result_json` 会清掉，但只看到第 8 层，更深的原样放行。同一段文本是普通文本列的值时，还存进 `_Outbox_.payload_json` 与 `_ScheduledTrigger_.payload_json`；是交互的载荷时，存进 `_InteractionEvent_.payload_json`，那里连 JSON 项内部的同名键也不清。
- 证据（测试输出，修复之前，SQLite，native）：七种写法（对象、文本、对象里的文本、文本的文本、前面有空白的文本、文本里 12 层数组、十层文本相套）逐一派发，再查每张表的每一列。对象漏在三张表，对象里的文本漏在四张，其余五种在四张表的五列都漏。
- 同一类里另修的一处：幂等键取自一个文本项，而它本身是 JSON 时，原样存进 `_DispatchIdempotency_.idempotency_key`（修复之前实测，SQLite）。前面几处在 `dbbc8d0f` 修好，这一处在 `fix-commit`。
- 层：runtime（派发之后的上下文、事件行的载荷、幂等记录）、async_computations（发件箱、计时器、外部过程的命令）。
- 根因（机制，而不是看得见的失败）：同一件事有三份代码：`redact_json_secrets`、`redact_json_recursive` 不看文本里的 JSON，`sanitize_idempotency_text_value` 看，但到第 8 层为止；事件行的载荷只按最外层的项名去掉，不经过任何一份。
- 最近的现有测试（路径；没有则写「无」和应负责的 lane）：`src/runtime/after_dispatch_context_secrets_test.mbt`，它让上下文带着机密的值，查的是已知的值有没有抹去；没有只凭名字能认出的。
- 逃逸证明（escape-proof 命令与结果）：没有跑：上面那个文件里没有一条涉及键名，在修复之前就通过。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：测试没有把「JSON 是对象还是文本」列成维度，也没有逐列查内核的表。
- 要补的覆盖（层、推导方法、目标文件）：`src/secrets_in_what_is_stored_test.mbt`，两种库：每种写法派发一次交互、一次事件源，表名从库里取，逐列查；另一条查不是机密的部分一字不改。`src/internal/secret_values/secret_values_test.mbt`：20 万层的 JSON。
- 类别普查（修复后）：内核的表里，可以放进应用给的 JSON 或文本的列。

  | 列 | 状态 |
  |---|---|
  | `_DispatchIdempotency_.result_json`、`context_json` | covered |
  | `_InteractionEvent_.payload_json`（交互与事件源），以及遥测里的载荷 | covered（遥测与它同一个函数，没有单独的用例）。只按名字去掉，不抹已知的值：事件行是计算的来源，改别的项的值会改变算出的结果 |
  | 超过阈值、转存到外部存储的载荷项 | 转存之前先去掉，没有单独的用例 |
  | `_Outbox_.payload_json`、`old_record_json`（含外部过程的命令） | covered |
  | `_ScheduledTrigger_.payload_json` | covered |
  | `_Outbox_.last_error`、`_ScheduledTrigger_.last_error`、`_MigrationRunState_.error_message` | 不存文字，只存哪一种错误 |
  | `_DispatchIdempotency_.idempotency_key` | covered：键是 JSON 时去掉同名的字段，后面接整个键的 SHA-256，只在机密上不同的两个键仍是两个。取自机密项的声明本来就不能编译 |
  | `_ScheduledTrigger_.dispatch_progress_json`、`_MigrationRunState_.checkpoint_json`、`_MigrationOpLog_`、`_MigrationManifest_` | 不适用：内核自己的进度与声明 |
  | 异步计算的任务表的 `args`、`result` | 照原样存：后台工人要用它们，由应用的计算决定放什么 |
  | 计算的状态（`_ComputationState_` 与实体上的状态列）、全局字典 | 照原样存：算出下一个值要用 |

- 现在的做法：三份合成 `src/internal/secret_values` 的一份（`redact_json`、`redact_fields`、`redact_json_text`、`redact_text`），不限层数，不靠递归；没有要去掉的，文本一字不改。
- 仍认不出的：不完整的 JSON 文本里的键（`{"pin":` 之后截断），以及换了名字的键；后者只有值是这次派发见过的机密值时才抹去。
- red-first 证明（修复后；命令与结果）：`bash scripts/escape-proof.sh --target native|js src 021ad6fd 'secrets in what is stored: *'` → 还没有跑（等测试库）；同样的测试只留 SQLite，在修复的前一个提交 `021ad6fd` 上 native 是 4 条全部失败，修复之后 native 与 js 全部通过
- 最小 schema 复现（下游报告时必填）：不适用。
- 依赖缺陷（仅 C2）：不适用。
