# Timers that a computation sets at once are refused, because the engine that keeps them is taken for a hook of the application

```escaped-defect
issue: #23
tier: full
mechanism: transaction-boundary
module: runtime, async_computations
lanes: facade-e2e, pg
status: closed
fix-commit: 901105fd
```

本条是写面关闭任务第 55 圈自己带来的：`d012eb38` 让应用的代码在写里面运行时，外层的上下文立即被拒绝（台账 `2026-12-23-half-of-a-failed-write-is-committed.md` 的返工第 3 条），内核分不出哪个钩子是应用的，把自己的引擎也算了进去。没有离开该任务的分支。账本 N-232 (2)、N-235 (3) 丙、N-238；跟踪去向是该任务的设计与评审账本，不开 issue（该任务 P-13）。

证据目录：`docs/write-surface-closure/evidence/cycle-55/lane-b-table-map/`，下文写作 `R/`。

## Escaped defect

- 症状：一个计算用几个并行的任务各设一个计时器，控制器上只挂了 `ScheduledTriggerEngine`。PostgreSQL 上只成一个，其余报 `a write of this context is running a callback inside of it`；SQLite 上都成，因为那里的语句不让出。同时进行的别的读写也一样。计算若接住错误，派发照常提交，少掉的计时器没有人知道。
- 证据（测试输出）：`R/proofs.txt` 的 `timers set at once…`。
- 症状的另一半（`475a9c84` 之后仍在）：控制器上另有一个应用的钩子，哪怕它不管计时器，走缺省的空实现，轮到它时先在排队的照样被拒绝，PostgreSQL 上仍只成一个。只实现 `before_commit` 的审计钩子就是这样。
- 层：runtime（`ComputationContext::schedule_timer` 与钩子的登记）。
- 根因（机制，而不是看得见的失败）：拒绝外层是为了不让一次写等应用的代码，应用的代码可能正在等外层。引擎的 `on_schedule_timer` 只发内核自己的语句，不会等任何人；但引擎与应用的钩子经同一个入口登记，登记之后没有区别。另一半同理：拒绝排队的人，凭的是「应用的钩子在运行」，而应当凭「它可能在等」；一次都没有让出的钩子不可能在等谁，也没有别人能在它运行时进来。
- 最近的现有测试（路径；没有则写「无」和应负责的 lane）：`src/write_takes_effect_whole_test.mbt` 的 `a write inside a write: the context around it is refused while the hook runs`：钩子是测试自己的，正是应当拒绝的一种。
- 逃逸证明（escape-proof 命令与结果）：这一块在 `ee694b70` 上通过，native 与 js（`R/proofs.txt` 的 nearest 一段）。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：测试枚举了钩子做什么、怎样结束，没有枚举钩子是谁的；用引擎设计时器的现有测试都一次设一个。
- 要补的覆盖（层、推导方法、目标文件）：根包黑盒 `src/write_takes_effect_whole_test.mbt`，两库：同时设三个计时器并写一行，在计算运行的每一处（派发、setup、另造的上下文）；钩子是谁的（引擎、应用的、包着引擎的、经 `register_hook` 登记的引擎、两种一起按两种次序、没有登记的）× 外层等还是被拒绝；钩子让不让出 × 怎样结束（返回、抛错、被取消）× 先在排队的三个。
- 类别普查（修复后）：握着轮次时内核会调用的，只有 `on_schedule_timer`。

  | 登记的钩子 | 经哪个入口 | 它的 `on_schedule_timer` | 状态 |
  |---|---|---|---|
  | `ScheduledTriggerEngine::attach` | `register_engine_hook` | 比较两份 schema，核对请求，发 `_ScheduledTrigger_` 上的一条查询与一条写。时刻取自上下文，不问应用给的 `Clock` | covered |
  | `OutboxEngine::attach` | `register_engine_hook` | 没有实现，缺省什么都不做 | 不适用 |
  | `ExternalProcessEngine::attach` | `register_engine_hook` | 没有实现，缺省什么都不做 | 不适用 |
  | `AsyncComputationEngine::attach` | `register_async_hook` | 是另一种钩子，没有这个方法 | 不适用 |
  | 应用的钩子，包括转给引擎的 | `register_hook` | 应用的代码 | covered：让出之后，外层立即被拒绝；从未让出，先在排队的继续排队 |
  | 交给 `ComputationContext::new`、`Scheduler::propagate`、`initialize_all` 的 | 没有登记 | 不知道是谁的 | covered：算应用的 |
- red-first 证明（修复后；命令与结果）：`R/proofs.txt`（脚本 `R/tests/proofs.sh`），native 与 js 相同：
  - `bash scripts/escape-proof.sh --target native|js src ee694b70 'timers set at once*'` → `failed: 1`，`ESCAPE-PROOF: red [test-failure]`。
  - `bash scripts/escape-proof.sh --target native|js src ee694b70 'a timer: the context*'` → `failed: 1`，`red [test-failure]`。同一个过滤器的另一块（没有登记的钩子）守的是修复带来的风险，本来就成立。
  - 修复：引擎经带 `@kernel.Cap` 的 `Controller::register_engine_hook` 登记，这个记号跟着钩子走到每一处造上下文的地方。引擎运行时那次写不放开轮次，别的操作排队；应用的钩子照旧。
    - `901105fd` 改准应用的钩子一半。写在进入钩子之前把轮次交给排队的第一个，那只是把它放进待运行队列；它得到运行时，钩子还在运行就说明让出过，记下并拒绝；钩子已经结束而从未让出，就把轮次还回去，排到那次写后面。对 `7991870b`：`bash scripts/escape-proof.sh --target native|js src 7991870b 'a write inside a write: those that wait*'` 与 `'timers set at once: also*'` → 各 `failed: 1`，`red [test-failure]`。
- 判别：T2 至 T7、P2、P5、G1 至 G3 各去掉一条规则，都变红。`R/variants.txt`。
- 最小 schema 复现（下游报告时必填）：不适用（该任务自己的验收发现）。
- 依赖缺陷（仅 C2）：不适用。
