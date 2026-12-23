# A11：每行的归类、判断的计数、引到的声明

验收者先自己裁定，再打开本文件：它写着归类。声明在 `b6663a91` 的 `src/`，表由 `rows.py` 从 `checks.txt` 得出；trait 实现的方法只写方法名。

| 行 | 归类 | 判断 | 引到的声明 |
|---|---|---|---|
| SC-006 | 由声明驱动的框架写 | 1 | `async_computations/engine.mbt`：`AsyncComputationEngine::handle_async_return`、`pin_refusal`、`DeclaredTables::computation_id`、`AsyncComputationEngine::register`；`async_computations/handle.mbt`：`AsyncComputationHandle::new`、`target`、`lend_to_definition`、`apply_return_result_in_tx`；`runtime/protocol.mbt`：`ComputationContext::new`、`ComputationContext::schedule_timer`、`ComputationContext::lend`、`ComputationContext::write`；`runtime/write_authorization.mbt`：`authorize_computation_write`；`runtime/pkg.generated.mbti`：`ComputationContext::ensure_group_host_by_key` |
| HX-203 | 本项关闭（处置：加闸） | 2 | `runtime/controller.mbt`：`Controller::rebuild_context`；`runtime/write_authorization.mbt`：`ComputationOwner`、`authorize_computation_write`；`runtime/protocol.mbt`：`ComputationContext::schedule_timer`；`runtime/pkg.generated.mbti`：`Controller::rebuild_context` |
| SC-010 | 本项关闭（处置：加闸） | 不计 | `runtime/pkg.generated.mbti`：`ComputationContext::new` |
| SC-026 | 本项关闭（处置：加闸） | 不计 | `runtime/pkg.generated.mbti`：`ComputationRegistry::register_handle` |
| SC-031 | 本项关闭（处置：加闸） | 不计 | `runtime/pkg.generated.mbti`：`Controller::register_computation` |
| SC-037 | 本项关闭（处置：加闸） | 不计 | `runtime/pkg.generated.mbti`：`Scheduler::new` |
| SC-038 | 本项关闭（处置：加闸） | 不计 | `runtime/pkg.generated.mbti`：`Scheduler::new_with_schema` |
| TR-165 | 本项关闭（处置：加闸） | 不计 | `runtime/pkg.generated.mbti`：`Scheduler::initialize_all_with_async_hooks` |
| TR-166 | 本项关闭（处置：加闸） | 不计 | `runtime/pkg.generated.mbti`：`Scheduler::initialize_all` |
| TR-168 | 本项关闭（处置：加闸） | 不计 | `runtime/pkg.generated.mbti`：`Scheduler::propagate` |

「不计」的八行由契约 1 B (3) 的命令判定，D-04 或 D-11 (i) 点了它们的名。HX-203 的加闸也由同一条命令判定，但没有决定点它的名，关不关由本步裁，所以计 1 个。合计 2 个判断、10 行。HX-204 的返工不计。

合入与以后各步要重核的行：

- SC-006：间接靠借出的上下文成立，写了 `ComputationContext::lend`、`ComputationContext::write` 与 `ComputationContext::schedule_timer`（`src/runtime/protocol.mbt:292`、`:321`、`:579`）。前两个声明的文字没有变、而 `Loan` 或 `ContextTx` 变了时，也请重核。
- HX-203：引了 `ComputationContext::schedule_timer`，用的只是它把请求交给上下文的钩子。
- 没有一行的依据靠内核持有的表映射或共用的计算图成立。规则 `authorize_computation_write` 用表映射判断列在不在记录里，SC-006 与 HX-203 引了它；那一步改了它的文字时，按名字比对会报出来。
- 八行加闸的在签名变了之后重跑命令即可。
