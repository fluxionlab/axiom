# 声明里点名机密列，照样编译通过

```escaped-defect
issue: #23
tier: full
mechanism: compile-validation
module: core
lanes: compile
status: closed
fix-commit: 586bf41d
```

## Escaped defect

- 症状：
  1. 发件箱、计时器的 `payload_fields` 与外部过程的 `input_projection` 写了机密列，编译通过，运行时这一项悄悄不见，收的一方拿不到，也没有提示。
  2. 幂等键的路径指向机密的载荷项，编译通过，键原样存进 `_DispatchIdempotency_`；计时器的 `due_at_property`、`fence_property` 与外部过程的 `attempt_fence_property` 同样原样存进框架的表。
- 证据（测试输出，修复之前，native 与 js 相同）：`src/core/secrets_not_named_test.mbt` 的两条拒绝用例全部是 `compiles`。
- 层：core（`Schema::compile`）。
- 根因（机制，而不是看得见的失败）：机密只在运行时按值、按名去掉，编译期从不问「这个声明会不会把机密存下来或发出去」。
- 最近的现有测试（路径；没有则写「无」和应负责的 lane）：`src/async_computations/outbox_test.mbt`，它故意点名机密列，断言发出的内容里没有，把「悄悄去掉」当成规则。
- 逃逸证明（escape-proof 命令与结果）：上述测试在 `d8ab848d` 上通过。
- 逃逸类别与子类：A5 判定器缺口。
- 类别依据：测试把不该编译的声明当成了前提。
- 测试体系的修正：五个测试文件不再点名机密列，「发出的内容里没有机密」的断言都留着；点名的一律由 `src/core/secrets_not_named_test.mbt` 断言拒绝。
- 类别普查（修复后）：`Schema` 里会使一个值被存进框架的表或发出去、又能写出列名的声明。

  | 声明 | 状态 |
  |---|---|
  | `OutboxSpec.payload_fields`（含视图的机密列、事件表里没有存下的机密） | covered |
  | 上面三种声明里，JSON 列内部的路径 | 不拒绝：里面的键叫什么都可以，`586bf41d` 曾按键名拒绝，`89979e99` 撤掉，见 `2026-12-25-a-secret-in-json-in-a-text-is-stored.md` |
  | `ScheduledTriggerSpec` 的 `payload_fields`、`due_at_property`、`fence_property` | covered |
  | `ExternalProcessSpec` 的 `input_projection`、`attempt_fence_property` | covered |
  | 交互与事件源的幂等键（载荷项、载荷项里的路径、`metadata`） | covered |
  | 不写 `payload_fields`，发整行 | 运行时去掉机密列，与以前相同 |
  | 计算、补丁把机密列写进普通列 | 不在本条：编号 OOS-87，待写进账本 |

- red-first 证明（修复后；命令与结果）：`bash scripts/escape-proof.sh --target native|js src/core d8ab848d '*secret*'` → 两个目标都是 `Total tests: 5, passed: 3, failed: 2.`、`ESCAPE-PROOF: red [test-failure]`；通过的三条里，一条是对照 `what is not secret can still be sent and be a key`，两条是原有的。修复之后全部通过。
- 最小 schema 复现（下游报告时必填）：不适用。
- 依赖缺陷（仅 C2）：不适用。
