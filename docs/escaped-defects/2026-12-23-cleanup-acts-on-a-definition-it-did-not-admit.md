# A cleanup deleted rows for a definition it had not admitted

```escaped-defect
issue: #23
tier: full
mechanism: concurrency-race
module: async_computations
lanes: facade-e2e, pg
status: closed
fix-commit: 0a3efcc53e4c8ee4491f2eddf0b961cc7538726d
```

本条是写面关闭任务的执行结论（账本 N-190 (3)）；N-191 (4) 的探针也证实了它。

修复与跟踪：跟踪去向是写面关闭任务（`docs/write-surface-closure/`）的设计与评审账本，不开 issue、不在 issue 上评论（该任务价值判断 P-13）。

证据目录：`docs/write-surface-closure/evidence/cycle-55/lane-a-loan/`，下文写作 `R/`。

## Escaped defect

- 症状：`cleanup_async_tasks` 准入引擎的全部定义，接着问 driver 的能力，再清理。应用自己的 driver 在被问到时登记一个新定义，它没有经过准入，它的任务表就被清理：schema 没有声明它，表里已结束的任务也被删掉。
- 证据（测试输出）：`R/tests/cleanup-red.txt`：`the other pending`，应为 `the other applied pending`。
- 层：async_computations（`src/async_computations/engine.mbt`）。
- 根因（机制，而不是看得见的失败）：准入与遍历各读一次引擎的活数组，中间调用了应用的代码。
- 最近的现有测试（路径；没有则写「无」和应负责的 lane）：`src/async_task_table_late_registration_test.mbt`，挂接之后登记的定义在各条路径上被准入。
- 逃逸证明（escape-proof 命令与结果）：`bash scripts/escape-proof.sh --target native|js src fe10764b 'async task table late registration*'` → `ESCAPE-PROOF: green`（`R/tests/cleanup-nearest.txt`）。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：现有测试在两次操作之间登记，没有在一次操作之中登记。
- 要补的覆盖（层、推导方法、目标文件）：根包黑盒 `src/async_definition_registered_meanwhile_test.mbt`，两库，四个时机。
- 类别普查（修复后）：引擎里先准入、再等待、再用活数组或活条目的地方。

  | 位置 | 准入之后等待什么 | 结论 |
  |---|---|---|
  | `cleanup_async_tasks`，准入与遍历之间 | 问 driver 的能力 | 有缺陷，本条修 |
  | 同上，遍历之中（`on_tasks_deleted`、driver） | 应用的回调 | 修复前就成立：测试在旧代码上通过。两个目标上，`for` 都不走到循环中后加的条目；这是测出来的，不是语言写明的保证。现在遍历的是副本 |
  | `on_setup` | 建每张任务表 | 成立：两个循环之间没有等待，后一个循环同上；它仍遍历活数组。测试在旧代码上通过 |
  | `on_mutations_propagated` | 逐个处理宿主被删的任务 | 同上。测试在旧代码上通过 |
  | `on_sync_output_produced`、`on_async_scheduled`、`keeps_tasks_of` | — | 不适用：取出一个条目，准入之后只用这一个；条目不可变 |
  | `handle_async_return`、`invalidate_unapplied_tasks`、`list_tasks`、`find_task`、`complete_task_as_worker` | — | 不适用：同上 |
  | `attach` | 不等待 | 不适用 |

- red-first 证明（修复后；命令与结果）：
  - `bash scripts/escape-proof.sh --target native|js src fe10764b 'a definition registered while the engine waits*'` → `ESCAPE-PROOF: red [test-failure]`（`R/tests/cleanup-red.txt`）。四个时机里只有第一个失败。
  - 同一命令在 `0a3efcc5` 上 → `ESCAPE-PROOF: green`（`R/tests/cleanup-green.txt`）。
  - 修复：`admit_all` 复制一份，准入它并交回，清理遍历这一份。
  - 判别：C1（不复制）、C2（只调换次序，遍历活数组）都变红，native 与 js（`R/tests/variants-loan.txt`）。
- 最小 schema 复现（下游报告时必填）：不适用（读码与探针发现）。最小 schema 在测试文件里。
- 依赖缺陷（仅 C2）：不适用。
