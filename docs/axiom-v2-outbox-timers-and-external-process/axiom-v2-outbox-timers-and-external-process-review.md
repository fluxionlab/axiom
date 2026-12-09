# 设计评审账本

跨轮追加，不覆盖。类别：blocking（阻塞）、note（注意事项）、out-of-scope（范围外）。状态：open、closed、rebutted、note。

| id | 轮次 | 类别 | 攻击对象 | 后果或内容 | 状态 | 处置说明 |
|---|---|---|---|---|---|---|
| N-01 | d0 | note | D-07 | src/runtime/compliance.mbt:1598-1604 在 erase_subject 事务内先调用 notify_pii_erasure_hooks_in_tx，再调用 hook.before_commit(tx, fact_events)（含被删/假名化实体的 old_record 原始 PII）；M-01 实现 OutboxEngine 时须在 on_erase_subject 按 tx.tx_id() 登记擦除/假名化主体并在同事务 before_commit 中抑制（Erase）或脱敏（Pseudonymize）匹配事件，防止删后重插 PII。 | note | |
| N-02 | d0 | note | D-09 | Controller.hooks 与 Controller.async_hooks 为 src/runtime 私有字段（src/runtime/pkg.generated.mbti:285-291）；M-02 在 effective_now_ms != controller.now_ms() 分支调用 sched.propagate 时，应显式传入 [self as &@runtime.RuntimeHook]（顶层 drain_due_triggers 用临时引擎实例）以保证 on_schedule_timer 正常注册下次重算，再调用 controller.notify_before_commit_in_tx(tx, derived_events) 触发全部已注册钩子的 before_commit；默认 effective_now_ms == controller.now_ms() 路径继续走 controller.propagate_mutations_in_tx 以兼顾 async_hooks。 | note | |
| N-03 | d0 | note | D-05 | Controller::dispatch（controller.mbt:2532）与 dispatch_event_source（controller.mbt:2849）内部均通过 run_with_transaction_retry 自开顶层事务；M-02 实现 REQ-05 的 ScheduledTriggerSpec.target_interaction / target_event_source 时，严禁在已开启的 run_in_retryable_framework_transaction 内嵌套调用（SQLite 报嵌套事务错，PostgreSQL 持行锁会自死锁），须在租约认领事务外完成校验与派发后再于短事务标 fired；纯 on_due_patches / realtime / external_process_timeout 仍保持单一可重试原子事务。 | note | |
| N-04 | d0 | note | D-04/D-06 | M-03 实现须注意三处冻结层边界：① ERStorage::compare_and_set_record_in_tx（concurrency_primitives.mbt:129-134）对空 patch 会报 InvalidRecord，on_* 补丁为空时在 FOR UPDATE + fence 校验后跳过 CAS 调用；② Started 时须在 _RealDictionary_ 记录 <fence>:started 以便无 state_property 时也能拦截重复 Started 返回 AlreadySettled，同时允许后续终态结单且不得将 on_started 改写后的运行态误判为已终态结单；③ after_propagation_before_finalize 入口先清理同 tx.tx_id() 旧暂存项，防 BusinessTransactionScope SAVEPOINT 回滚后续跑泄漏已回滚命令。 | note | |


## Design Round 0 评审结论：`通过`

- **四项评审条件核验**：
  1. **无未反驳阻塞问题（概念 6）**：成立。亲自核验 `src/core/ports.mbt`、`src/core/compile.mbt`、`src/core/schema.mbt`、`src/core/compiler_passes.mbt`、`src/runtime/controller.mbt`、`src/runtime/protocol.mbt`、`src/runtime/compliance.mbt`、`src/runtime/business_transaction.mbt`、`src/storage/concurrency_primitives.mbt` 及 `src/async_computations/`，并复跑基线单包测试（`native 12/12`、`js 12/12`）及验证隔离 PostgreSQL 18.4（`127.0.0.1:55439`）存活。决定 `D-01..D-10` 均可在只读冻结层之上于独占写目录 `src/async_computations/**` 闭合实现；发现的 4 项冻结层交互注意事项（`N-01..N-04`）均不引发跨里程碑返工或违背硬约束，已登记为 `note` 供各里程碑实现与验收对照。
  2. **核心目标契约与编号要求确立方式齐全**：成立。核心目标 1–3 对应 `C-01`、`C-02`、`C-03`，人口权威来源、信任基、未知即失败、残余容忍（均为 `0`，与 Task「价值判断」一致）、资格化方式（含负向对照与 6 类坏真值注入自检）字段齐全；`REQ-01..REQ-08` 全部有明确确立方式。
  3. **真实切片运行、单位成本与估算/硬预算分离**：成立。三份契约均在当前 `pkg.generated.mbti` / `*_test.mbt` 真实切片上运行（总计 `25` 项，`pass=0, fail=25, unknown=0`，证据 `evidence/d0/e02_dialect_and_contract_slice.txt`），单包双后端基线耗时与 `ci.sh` 耗时已实测，圈数估算 `C = 6` 基于 `Q-01`/`Q-02` 实测单位成本与明确假设并标明下次核对点，硬预算与估算严格分离。
  4. **风险清单与首个竖切里程碑**：成立。立项期义务 `R-01`、`R-02` 已由实验与源码核验退休，剩余风险 `R-03..R-06` 均有明确消除方式与归属里程碑；`M-01` 覆盖公开 DDL + 同事务 `_Outbox_` + 并发 `SKIP LOCKED`/CAS 消费 + `@secret`/`@pii` 擦除端到端竖切并前置消除 `R-05` 与 `R-03`（Outbox 侧）。
- **状态头与下一步**：`status -> 实现中`，`next-step -> M-01.1`，并在验收记录写入 `M-01.1` 的「下一步要达成的结果」、可二元判定预期与预计投入。
