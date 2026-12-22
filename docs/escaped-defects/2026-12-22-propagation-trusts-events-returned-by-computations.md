# Propagation used the events a computation returned, not the writes it made

```escaped-defect
issue: #23
tier: full
mechanism: incremental-derivation
module: runtime, async_computations, computations, migration
lanes: facade-e2e, pg, wbtest
status: closed
fix-commit: 8e161af2beee9c77a1620055391b498caf656a08
```

本条是写面关闭任务（`docs/write-surface-closure/`，下称「该任务」）的执行结论，对应设计决定 D-13 (iii)，在该任务 M-04 第 (5b) 步修复。同机制的既有条目 3 条，加本条 4 条（`grep -l 'mechanism: incremental-derivation' docs/escaped-defects/*.md`）；按缺陷协议第 5 节，合并时在 PR 描述里点出。

修复与跟踪：按该任务价值判断 P-13，跟踪去向是该任务的设计与评审账本，不开 issue、不在 issue 上评论。

证据目录：`docs/write-surface-closure/evidence/cycle-50/lane-a/`，下面简写为 `E/`。

## Escaped defect

- 症状：
  1. 计算经 `ComputationContext` 的写方法写了行，然后返回 `Skip`、`Value`、`RecordPatch`、`AsyncScheduled` 等不带事件的输出：行已提交，依赖这些行的聚合、`_Outbox_`、定时触发、外部过程与 `result_ids_json` 都不知道，派生值与全量重算不一致。异步计算的 `compute` 与 `async_return` 同样；迁移重算时，计算删掉的派生行不在迁移 diff 里，也不需要批准。
  2. 反过来，计算返回 `Mutations` 时可以交回编造、重复、改过或漏掉的事件，内核照样传播，下游按没有发生过的写更新。
  3. 事件出参、写方法返回的记录、交给计算的输入事件与内核传播用的是同一个对象：计算改动它们，别的计算与发件箱看到的事件随之改变。
- 证据（测试输出）：`b3fda4d` 上 `src/computation_write_events_test.mbt` 31 个测试、`src/computation_input_event_handle_test.mbt` 5 个、`src/computation_write_order_test.mbt` 2 个、`src/computation_callback_event_copy_test.mbt` 6 个、`src/migration/computation_write_events_migration_wbtest.mbt` 2 个全部失败，都在目标断言上（`E/red/`）。症状 2 的写法在公开签名上，修复后写不出来；基线上的复现是第 43 圈的探针（`docs/write-surface-closure/evidence/cycle-43/lane-b/`），同一批探针在步前步后的输出在 `E/controls/`。
- 层：runtime（`src/runtime/scheduler.mbt` 的 `apply_computation_output` 与传播循环、`src/runtime/protocol.mbt` 的 `ComputationContext`）；异步回写（`src/async_computations/engine.mbt`）与迁移重算（`src/migration/recompute_executor.mbt`）各有一处相同的取法。
- 根因（机制，而不是看得见的失败）：内核有权威的事实——存储层为每次写报出的事件——却不保存，而是请写入的一方把它再陈述一遍。五处公开签名承担这个通道：`ComputationOutput::Mutations`、`AsyncComputeOutcome::SyncMutations`、`AsyncReturnApplyResult::Mutations` 的载荷，`compute_batch_incremental` 与 `StateMutationFn` 的返回值。传播什么因此取决于计算说了什么，不取决于它写了什么。
- 最近的现有测试（路径；没有则写「无」和应负责的 lane）：`src/runtime/runtime_test.mbt` 的 `Entity and Relation computation handles propagate Mutations downstream, initialize derived properties, and roll back atomically`，它的 handle 如实交回自己写出的事件；`src/runtime/computation_owner_pinning_test.mbt` 的 `OwnerProbeHandle` 写后返回 `Skip`，但只断言行数。应负责的 lane：facade-e2e（根包黑盒，两库）。
- 逃逸证明（escape-proof 命令与结果）：在只含红测试的提交 `d90a8c0` 的检出里对 `b3fda4d` 运行，`bash scripts/escape-proof.sh --target native src/runtime b3fda4d 'Entity and Relation computation handles propagate Mutations downstream*'` → `Total tests: 1, passed: 1`，`ESCAPE-PROOF: green`；`'computation owner pinning*'` → `Total tests: 6, passed: 6`，`ESCAPE-PROOF: green`（`E/red/6-nearest-tests.txt`）。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：既有测试只枚举了「返回 `Mutations` 且如实交回」一种组合。缺的维度是「写了什么」与「返回什么」不一致：写后返回别的变体、返回之后改动事件。
- 要补的覆盖（层、推导方法、目标文件）：
  - 根包黑盒 `src/computation_write_events_test.mbt`，两库：维度是 `ComputationOutput`、`AsyncComputeOutcome`、`AsyncReturnApplyResult` 的变体 × 写的时机（求宿主、计算、回退全量、`on_async_scheduled` 钩子），加改动事件出参、返回记录与输入事件。
  - 应用直接实现的 handle 改动输入事件 `src/computation_input_event_handle_test.mbt`、写入次序 `src/computation_write_order_test.mbt`、同一计算的几次回调各得原样 `src/computation_callback_event_copy_test.mbt`、批量方法 `src/computation_write_events_batch_test.mbt`、通知次序的对照 `src/computation_batch_notification_test.mbt`、迁移 `src/migration/computation_write_events_migration_wbtest.mbt`、记账规则与深拷贝 `src/runtime/computation_recorded_events_wbtest.mbt`。
  - 判别：`E/mutations.py` 逐一撤回修复的各部分，结果在 `E/mutations.txt`。
- 类别普查（修复后；B）：

  计算代码把事件交给内核的公开签名（`E/census/event-channel.txt`）：

  | 签名 | 状态 |
  |---|---|
  | `ComputationOutput::Mutations` 的载荷 | 删除，留作不带载荷的标记 |
  | `AsyncComputeOutcome::SyncMutations` 的载荷 | 同上 |
  | `AsyncReturnApplyResult::Mutations` 的载荷 | 同上 |
  | `ComputationHandle::compute_batch_incremental` 的返回值 | 改为 `Bool`（这一批是否处理完） |
  | `StateMutationFn` / `ComputationCallbacks::register_state_mutation` 的返回值 | 改为 `Unit` |
  | `RuntimeHook::after_propagation_before_finalize` 的返回值 | 不在本条：钩子通道，登记在该任务账本 OOS-23 |

  内核取一次调用的写入事件的位置（`git grep -n 'take_recorded_events(' 8e161af -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'`）：

  | 位置 | 时机 | 状态 |
  |---|---|---|
  | `src/runtime/scheduler.mbt:1522` | 计算的输出点（每个变体） | covered |
  | `src/runtime/scheduler.mbt:1530` | 输出为 `AsyncScheduled` 时，`on_async_scheduled` 钩子之后 | covered |
  | `src/runtime/scheduler.mbt:2168` | data-based 计算求宿主之后 | covered |
  | `src/runtime/scheduler.mbt:2227` | 批量方法之后，返回 `true` 或 `false` | covered |
  | `src/runtime/scheduler.mbt:2270` | 计划为 `Async` 时，`on_async_scheduled` 钩子之后 | covered |
  | `src/runtime/scheduler.mbt:2357` | event-based 计算求宿主之后 | covered |
  | `src/async_computations/engine.mbt:1219` | `async_return` 回写 | covered |
  | `src/migration/recompute_executor.mbt:2800` | 迁移重算 | covered |

  把事件交给计算代码的位置逐处列在 `E/census/input-events.txt`，每处交的都是副本。

  没有纳入的一种写：`ComputationContext::set_owned_global_value` 写全局值时存储层不报事件，写后返回 `Skip` 照旧不传播（`E/probes/observations.txt`）。传播一个全局值的写法是返回 `Value`。该任务已登记这一点，交下一次复评（账本 N-80）。
- red-first 证明（修复后；命令与结果）：
  - 修复前：`TMPDIR=<暂存目录> bash docs/write-surface-closure/evidence/cycle-50/lane-a/red.sh`。它在 `d90a8c0` 的检出里运行 `bash scripts/escape-proof.sh --target <native|js> src b3fda4d 'computation write events:*'` → `Total tests: 31, passed: 0, failed: 31`，与 `src/migration b3fda4d 'computation write events migration:*'` → `Total tests: 2, passed: 0, failed: 2`；另把步提交之后补的三个测试文件（只用旧签名）放进同一检出，`src b3fda4d 'computation input event:*'` → `Total tests: 5, passed: 0, failed: 5`，`'computation write order:*'` → `Total tests: 2, passed: 0, failed: 2`，`'computation callback event:*'` → `Total tests: 6, passed: 0, failed: 6`；native 与 js 都是 `ESCAPE-PROOF: red [test-failure]`（`E/red/`）。要在那个检出里跑，是因为修复提交里别的测试文件随签名改写，在 `b3fda4d` 上编译不过。
  - 修复后：两个红测试文件与 `d90a8c0` 逐字节相同，在 `374a350`（`8e161af` 加上述三个测试文件）上 31 / 31、2 / 2、5 / 5、2 / 2 与 6 / 6 通过，native 与 js（`green.sh`，`E/green/`）。
  - 修复：`ComputationContext` 记下存储层为它的每次写报出的事件（副本，写失败时已报出的也记）；内核在每次调用之后取走这些事件并传播，不论返回哪一种输出；上表五处签名删去事件；交给计算的输入事件改为副本。
- 最小 schema 复现（下游报告时必填）：不适用（设计期读码发现）。最小 schema 在 `src/computation_write_events_test.mbt` 的夹具里。
- 依赖缺陷（仅 C2）：不适用。
