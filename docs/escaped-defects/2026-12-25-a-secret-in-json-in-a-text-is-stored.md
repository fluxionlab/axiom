# 载荷里实体的机密列，与文本里 JSON 的机密键，原样存进内核的表

```escaped-defect
issue: #23
tier: full
mechanism: admission-policy
module: core, runtime, async_computations
lanes: facade-e2e, contract
status: closed
fix-commit: 15169191
```

## Escaped defect

- 症状：机密列叫 `pin`。应用放进 `after_dispatch` 上下文的文本是 `{"pin":"…"}` 时，这段文本原样交回调用方，也原样存进 `_DispatchIdempotency_.context_json`，留到这一行被清理。`result_json` 会清掉，但只看到第 8 层，更深的原样放行。声明为实体或关系的载荷项，连同里面的机密列，原样存进 `_InteractionEvent_.payload_json`，订阅事件行的发件箱条目也带着它。
- 证据（测试输出，修复之前，SQLite，native）：七种写法（对象、文本、对象里的文本、文本的文本、前面有空白的文本、文本里 12 层数组、十层文本相套）逐一派发，再查每张表的每一列：对象不漏在上下文里，其余六种都漏。载荷项声明为 `EntityRef("Card")`（单个或列表）而 `Card.pin` 是机密列时，`pin` 的值在 `_InteractionEvent_.payload_json` 里；订阅事件行的发件箱条目把它又存一份在 `_Outbox_.payload_json`。
- 划分（负责裁定的一方定的）：给人看的（上下文、结果、拒绝的参数）按键名去掉；拿去办事的（事件载荷、发件箱、计时器载荷、幂等键）只按声明去掉。按键名会误伤：某个实体有机密列叫 `code`，别的载荷里正常的 `code` 就悄悄没了，由它算出的值也跟着错。
- 同一条界线的另一面：发件箱、计时器与外部过程的 JSON 列，以前就按键名去，经过这种键的 `payload_fields` 悄悄跳过；处理函数收到的内容少了几项而没有人知道。`89979e99` 撤掉，JSON 照原样存、照原样发；这一行的机密列仍不发，它们的值仍从别的列里抹去。升级说明第 6.4 节写明哪些列会比以前多，与怎样在升级前查。
- 声明为机密而不存的，计算若从事件行去读，读到的是空，算出错的值而没有人知道。以前机密的载荷项就是这样；现在编译拒绝，发件箱与计时器从事件行取字段的也一样。
- 层：runtime（派发之后的上下文、事件行的载荷、幂等记录）、core（计算从事件行读什么的编译检查）。
- 根因（机制，而不是看得见的失败）：同一件事有三份代码：`redact_json_secrets`、`redact_json_recursive` 不看文本里的 JSON，`sanitize_idempotency_text_value` 看，但到第 8 层为止；事件行的载荷只看项自己是不是机密，不看它声明为哪个实体、那个实体有没有机密列。
- 最近的现有测试（路径；没有则写「无」和应负责的 lane）：`src/runtime/after_dispatch_context_secrets_test.mbt`，它让上下文带着机密的值，查的是已知的值有没有抹去；没有只凭名字能认出的。
- 逃逸证明（escape-proof 命令与结果）：没有跑：上面那个文件里没有一条涉及键名，在修复之前就通过。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：测试没有把「JSON 是对象还是文本」列成维度，也没有逐列查内核的表。
- 要补的覆盖（层、推导方法、目标文件）：`src/secrets_in_what_is_stored_test.mbt`，两种库：每种写法派发一次交互、一次事件源，表名从库里取，逐列查；另一条查声明为实体、实体的列表的载荷项；对照查普通文本列、没有声明结构的 JSON 与幂等键里的同名键原样留着，与发件箱、计时器、外部过程的命令逐字的内容。`src/core/payload_reads_test.mbt`：编译拒绝的每一种读法，与照常编译的对照。`src/internal/secret_values/secret_values_test.mbt`：20 万层的 JSON。
- 类别普查（修复后）：内核的表里，可以放进应用给的 JSON 或文本的列。

  | 列 | 状态 |
  |---|---|
  | `_DispatchIdempotency_.result_json`、`context_json` | covered |
  | `_InteractionEvent_.payload_json`（交互与事件源），以及遥测里的载荷 | covered（遥测与它同一个函数，没有单独的用例）。只按声明去掉，不抹已知的值：事件行是计算的来源，改别的项的值会改变算出的结果 |
  | 超过阈值、转存到外部存储的载荷项 | 转存之前先去掉，没有单独的用例 |
  | `_Outbox_.payload_json`、`old_record_json`（含外部过程的命令） | 机密列不发，别的列里抹去这一行的机密值：以前就这样。应用自己放进普通文本列或 JSON 列里的，照原样发，登记为 OOS-129 |
  | `_ScheduledTrigger_.payload_json` | 同上 |
  | `_Outbox_.last_error`、`_ScheduledTrigger_.last_error`、`_MigrationRunState_.error_message` | 不存文字，只存哪一种错误 |
  | `_DispatchIdempotency_.idempotency_key` | 照原样存。取自机密项或实体的机密列的声明不能编译；应用自己拼进文本的归 OOS-129 |
  | `_ScheduledTrigger_.dispatch_progress_json`、`_MigrationRunState_.checkpoint_json`、`_MigrationOpLog_`、`_MigrationManifest_` | 不适用：内核自己的进度与声明 |
  | 异步计算的任务表的 `args`、`result` | 照原样存：后台工人要用它们，由应用的计算决定放什么 |
  | 计算的状态（`_ComputationState_` 与实体上的状态列）、全局字典 | 照原样存：算出下一个值要用 |

- 现在的做法：三份合成 `src/internal/secret_values` 的一份（`redact_json`、`redact_fields`、`redact_json_text`、`redact_text`），不限层数，不靠递归；没有要去掉的，文本一字不改。
- 给人看的几处仍认不出的：不完整的 JSON 文本里的键（`{"pin":` 之后截断），以及换了名字的键；后者只有值是这次派发见过的机密值时才抹去。
- 照原样发的那一面：`bash scripts/escape-proof.sh --target native|js src 3ffced7e 'sent as it is: *'` → 还没有跑（等测试库）；同样的测试只留 SQLite，在 `3ffced7e` 上 native 是 2 条全部失败（同名的键不见，`doc.pin` 不能编译），修复之后 native 与 js 全部通过。
- red-first 证明（修复后；命令与结果）：`bash scripts/escape-proof.sh --target native|js src 021ad6fd 'secrets in what is stored: *'` → 还没有跑（等测试库）；同样的测试只留 SQLite，在 `021ad6fd` 上 native 是 4 条全部失败，修复之后 native 与 js 全部通过
- 最小 schema 复现（下游报告时必填）：不适用。
- 依赖缺陷（仅 C2）：不适用。
