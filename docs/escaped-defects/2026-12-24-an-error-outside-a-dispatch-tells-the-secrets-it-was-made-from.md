# 派发以外的入口抛错时，错误里带着机密值

```escaped-defect
issue: #23
tier: full
mechanism: admission-policy
module: runtime, async_computations, storage
lanes: facade-e2e, pg, contract
status: closed
fix-commit: 70ef70ed
```

本条关闭写面关闭任务账本（`docs/write-surface-closure/write-surface-closure-review.md`）OOS-44 里「`Controller::erase_subject` 单独调用时错误不经脱敏」「计算返回了机密值，写入之前钩子就失败」两种，以及同类的其余入口。

## Escaped defect

- 症状：应用的回调或钩子报错，文字里引了它读到或收到的行，这个错误从派发以外的入口原样抛给调用者，机密列是明文。
- 证据（测试输出，修复之前，SQLite 与 PostgreSQL、native 与 js 相同）：`secrets in errors: *` 四条全部失败；异步结果的 `async_return`、新行与到期重算里的计算回调、`before_commit` 拒绝（测试写入、擦除、保留期、异步交付、外部过程结算）、擦除钩子，错误里都有文字、整数、JSON 与字节四列中的机密。
- 层：runtime（各个开事务的入口）、async_computations（交付、结算、到期排空）、storage（清洗函数）。
- 根因（机制，而不是看得见的失败）：两层。
  1. 登记机密值与清洗错误写在派发自己的代码里，别的入口各开各的事务，抛错时没有名单可用。
  2. 名单是一个文本数组，三处各写一份往里放的函数：整数、小数不放；JSON 只放整段文字，PostgreSQL 读出来多一个空格就对不上；字节只放一种写法。
- 最近的现有测试（路径；没有则写「无」和应负责的 lane）：`src/async_computations/v21_secret_pii_channels_test.mbt`，它只问发件箱与计时器两处，机密是文字，并且就在宿主行上。
- 逃逸证明（escape-proof 命令与结果）：`bash scripts/escape-proof.sh src/async_computations d8ab848d 'async_computations: Secret & SecretPii*'` → `ESCAPE-PROOF: green`。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：现有测试没有把「入口」与「机密列的类型」列成维度。
- 要补的覆盖（层、推导方法、目标文件）：根包黑盒，两种库，`src/secrets_in_errors_test.mbt`：一行上有文字、整数、JSON、字节四种机密列和一列普通文字，让每个入口的回调把整行写进错误；普通文字必须还在，否则这一格没有测到东西。`src/internal/secret_values/secret_values_test.mbt`：一个值的各种写法。
- 类别普查（修复后）：`src/runtime` 与 `src/async_computations` 里每个开事务、并在其中运行应用代码的入口。

  | 入口 | 状态 |
  |---|---|
  | `dispatch`、`dispatch_event_source`、业务事务 | covered：已有的测试 |
  | `erase_subject` | covered |
  | `maintain_entity_retention` | covered |
  | `handle_async_return` | covered |
  | `settle_external_process` | covered |
  | `recompute_time_dependent` | covered |
  | 测试写入（`TestWriter`） | covered |
  | `cleanup_async_tasks`、`invalidate_unapplied_tasks` | 走同一个函数，没有单独的用例；`on_tasks_deleted` 收到的任务参数与结果照原样，任务里的内容是不是机密，内核不知道，也没有登记；它用上下文的 `storage`、`tx` 自己读到的行，内核也没有登记，写进错误就原样带出 |
  | `setup` 里的初次计算、`drain_due_triggers` | 走同一个函数；`drain_due_triggers` 交回的错误文字由 `v21_secret_pii_channels_test.mbt` 查，`setup` 没有单独的用例 |
  | 提交之后的处理函数与副作用的错误 | 用同一份名单清洗；经上下文读到的行登记 |
  | 迁移的回调与生成器 | 见 `2026-12-25-a-migration-hands-out-and-notes-secrets.md`：生成器不再收到机密列，内核自己的错误不带值；处理器仍收到，它写进错误的照原样抛给执行迁移的一方 |
  | 条件、策略、动作、`after_dispatch`、审计、业务事务、`Controller::find_*` 里点名机密列（`aggregate`、关系的列、分页游标） | 不在本条：这些入口由新的声明层取代，机密列在那里点不到名（账本 OOS-40、OOS-41 后一半、OOS-44） |
  | `before_commit` 钩子拿着事务连接自己执行 SQL，再把读到的写进错误 | 管不住：内核看不到它读了什么。给它的事件里的机密已登记 |

- 现在的做法：`src/runtime` 与 `src/async_computations` 里，事务体运行应用回调的入口，抛错都经过一个函数 `with_attempt_events`，归类与清洗都在它的一处。不经过它的事务有这些，都不运行应用的回调：到期排空认领与了结触发器（`DispatchClaim`）、发件箱的认领与失败登记（`claim_outbox_batch`、`fail_outbox`）、storage 与 computations 自己开的事务。不开事务的只读 `Get` 由派发自己清洗，与以前相同。一次尝试的事件与机密名单在同一个值 `AttemptRecords` 里，由它交给事务体。名单只有一个类型 `SecretValues`（`src/internal/secret_values`），storage、runtime、async_computations 共用。整数与小数只在前后不是数字时替换，短的文字与 JSON 里的值按整词替换。
- red-first 证明（修复后；命令与结果）：`bash scripts/escape-proof.sh --target native|js src d8ab848d 'secrets in errors: *'` → 两个目标都是 `Total tests: 4, passed: 0, failed: 4.`、`ESCAPE-PROOF: red [test-failure]`。其中后两条属于 `2026-12-24-a-stored-failure-keeps-the-text-of-the-error.md`。修复之后全部通过。
- 最小 schema 复现（下游报告时必填）：不适用（普查发现）。最小 schema 在测试文件里。
- 依赖缺陷（仅 C2）：不适用。
