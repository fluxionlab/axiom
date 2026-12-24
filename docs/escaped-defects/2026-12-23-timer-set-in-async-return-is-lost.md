# A timer set in `async_return` was stored by nobody

```escaped-defect
issue: #23
tier: full
mechanism: transaction-boundary
module: async_computations
lanes: facade-e2e, pg
status: closed
fix-commit: fe10764bdd9187b25aff1c558c9bddde1c7cccc2
```

本条是写面关闭任务的执行结论（账本 N-181 (3)），由计时器一路的普查查出。

修复与跟踪：跟踪去向是写面关闭任务（`docs/write-surface-closure/`）的设计与评审账本，不开 issue、不在 issue 上评论（该任务价值判断 P-13）。

证据目录：`docs/write-surface-closure/evidence/cycle-55/lane-a-loan/`，下文写作 `R/`。

## Escaped defect

- 症状：异步定义在 `async_return` 里经 `comp_ctx` 设计时器，结果应用成功，计时器没有存下，也不报错，以后不会触发。同步短路时的 `async_return` 用的是派发的上下文，没有这个问题。
- 证据（测试输出）：`R/tests/timer-red.txt`。
- 层：async_computations（`src/async_computations/engine.mbt`）。
- 根因（机制，而不是看得见的失败）：派发造的上下文带着控制器的钩子，应用异步结果的一处自己造，没有带。`schedule_timer` 逐个通知钩子，没有钩子就什么也不做。与 `2026-12-23-migration-loses-the-timers-it-is-asked-for.md` 是同一个根因，那一条的普查列出了这一处。
- 最近的现有测试（路径；没有则写「无」和应负责的 lane）：`src/computation_timer_test.mbt`，派发里设的计时器到期触发。
- 逃逸证明（escape-proof 命令与结果）：`bash scripts/escape-proof.sh --target native|js src 0631731a 'a computation on the database as a whole keeps several timers*'` → `ESCAPE-PROOF: green`（`R/tests/timer-nearest.txt`）。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：计时器的测试都由派发触发计算，没有一个由异步结果触发。
- 要补的覆盖（层、推导方法、目标文件）：根包黑盒 `src/timer_set_in_async_return_test.mbt`，两库。目标 3 种（列、实体、全局值）× 当场短路与投递：等待的计时器相同，到期触发；钩子只收到计时器，各一次；任务过期而没有应用、钩子拒绝时没有计时器；没有引擎时照旧不报错。
- 类别普查（修复后）：给计算造上下文的各处见那一条的表。余下不带钩子的只有两种：模拟删除范围的一处，全部回滚；预留序列号两处，不设计时器。
- red-first 证明（修复后；命令与结果）：
  - `bash scripts/escape-proof.sh --target native|js src 0631731a '*async_return*dispatch'`：红（`R/tests/timer-red.txt`）。三个测试块在 `46d624a0`（修复的前一个提交）的代码上都失败，见变体 T1。
  - 同一命令在 `fe10764b` 上：绿（`R/tests/timer-green.txt`）。
  - 修复：改经 `Controller::rebuild_context`，与迁移同一个入口。没有登记计时器引擎时的行为不变（该任务的 OOS-51）。
  - 判别：T1 去掉它，三个测试块都变红，native 与 js（`R/tests/variants-loan.txt`）。
- 最小 schema 复现（下游报告时必填）：不适用（普查发现）。最小 schema 在测试文件里。
- 依赖缺陷（仅 C2）：不适用。
