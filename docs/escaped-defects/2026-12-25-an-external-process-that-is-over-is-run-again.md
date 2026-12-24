# 外部过程已经了结，它的处理函数又被调用

```escaped-defect
issue: #23
tier: full
mechanism: transaction-boundary
module: async_computations
lanes: facade-e2e, pg
status: closed
fix-commit: fe714f41
```

本条关闭写面关闭任务账本的 OOS-122。

## Escaped defect

- 症状：外部过程的一次尝试已经结算，而它在发件箱里的条目没有确认成（例如连接断开）。租约到期后条目再领一次，处理函数又被调用。处理函数第二次报错的，条目记一次失败，重试到用尽：共调用 7 次，条目进死信，而宿主行早已是办成的状态。对方若是扣款，就是重复扣款。尝试到期、被新的一次取代、宿主被取消或删除之后，也一样。
- 证据（测试输出，修复之前，SQLite，native）：`completed: called for 1,1,1,1,1,1,1; job paid; entries dead_letter`，应为 `called for 1; job paid; entries acked`；另外七种了结的方式相同。
- 层：async_computations（`ManagedWorker::poll_outbox_once`）。
- 根因（机制，而不是看得见的失败）：判断「这次尝试还算不算数」只写在结算里，在处理函数之后；工人先调用处理函数，再去问。结算自己是幂等的，所以宿主行没有错，错的只有外面那一次。
- 最近的现有测试（路径；没有则写「无」和应负责的 lane）：`src/async_computations/v21_managed_worker_and_multi_topic_test.mbt`，它让四种不再算数的条目各走一遍，查的是结算的结果与条目的确认，没有数处理函数的调用。
- 逃逸证明（escape-proof 命令与结果）：在 `1a4a06f2` 的工作树里 `bash scripts/escape-proof.sh --target native|js src/async_computations 1a4a06f2 'ManagedWorker topic closure*'`（用当时的测试）→ native 与 js 都是 `ESCAPE-PROOF: green`，1 条通过：没有数处理函数的调用。
- 逃逸类别与子类：A5 判定器缺口。
- 类别依据：场景走到了，没有问处理函数该不该被调用。
- 要补的覆盖（层、推导方法、目标文件）：`src/settled_process_not_run_again_test.mbt`，两种库：每种了结的方式 × 确认两次不成 × 租约到期，处理函数从第二次起报错；数它为哪几次尝试被调用，查宿主行与条目的终态。读不出是否了结的，两种：事务开不了，记录不是认得的写法。
- 类别普查（修复后）：会调用应用的处理函数的入口。

  | 入口 | 状态 |
  |---|---|
  | `poll_outbox_once` 的外部过程处理函数，`tick_once` 经过它 | covered |
  | `register_outbox_handler` 收到外部过程的条目 | covered |
  | `register_outbox_handler` 收到别的条目 | 不适用：没有结算，内核不知道办成与否；确认不成的会再调用一次，已写进升级说明 |
  | 计时器的目标 | 不适用：核对、执行与记下在同一个事务里 |
  | 处理函数回答 `Started`，而条目确认不成 | 已知，登记为 OOS-128，会再调用一次：记下的 `Started` 分不出是处理函数的回答，还是它做到一半自己报的；后者中断了要再调用才能做完。升级说明要求把 `record_id` 与 `attempt_fence` 作为幂等键交给对方 |

- 现在的做法：`external_process_attempt_in_tx` 是唯一判断一次尝试是否了结的地方，结算与工人都问它。结算记录认不出写法的报错，不再当成没有结算。
- 报告里的文字，在 `4733fff4` 补正：了结之后确认不成的，以前写成「它的处理函数已经办完」，而处理函数可能一次也没有调用过；结算记录认不得的，以前不说是哪一行，这个过程的超时计时器也只是停着。现在前者分开写，后者写出 `_RealDictionary_` 的键。回归测试 `told of a process: *` 两条；`bash scripts/escape-proof.sh --target native|js src 89979e99 'told of a process: *'` → native 与 js 都是 `ESCAPE-PROOF: red [test-failure]`，2 条，全部失败。
- red-first 证明（修复后；命令与结果）：`bash scripts/escape-proof.sh --target native|js src 1a4a06f2 'settled process: *'` → native 与 js 都是 `ESCAPE-PROOF: red [test-failure]`，4 条全部失败；修复之后两种库、native 与 js 全部通过
- 最小 schema 复现（下游报告时必填）：不适用。
- 依赖缺陷（仅 C2）：不适用。
