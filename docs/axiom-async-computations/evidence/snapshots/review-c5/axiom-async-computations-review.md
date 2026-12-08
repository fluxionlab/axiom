# 设计评审账本

跨轮追加，不覆盖。类别：blocking（阻塞）、note（注意事项）、out-of-scope（范围外）。状态：open、closed、rebutted、note。

| id | 轮次 | 类别 | 攻击对象 | 后果或内容 | 状态 | 处置说明 |
|---|---|---|---|---|---|---|
| N-01 | d0 | note | D-01 | PostgreSQL 下 _AsyncTask_* 衍生索引名（freshness_id / host_status）亦须遵守 63 字节 NAMEDATALEN 限制，建表时应经 SchemaDialect::validate_identifier_length 校验或采用有界命名，防止长任务表名触发 PG 静默截断或冲突。 | note | |
| N-02 | d0 | note | D-02 | Scheduler::propagate_with_async_hooks 在 handles 为空时亦不应跳过 on_mutations_propagated，且 src/runtime/{controller,business_transaction,retention}.mbt 中全部 sched.propagate 调用点（含 StorageTransactionScope::create_fact）均应统一接入 propagate_with_async_hooks。 | note | |
| N-03 | d0 | note | D-04 | handle_async_return Step 7 建议在调用 RuntimeHook::before_commit 之前将任务行更新为 status='applied'（例如先更新状态或将传播与 before_commit 拆步），确保 before_commit 观察者看到一致的提交前任务终态。 | note | |


## [d0] 首次立项独立评审结论：通过

- **评审结论**：`通过`（`0` 项阻塞问题，`3` 项非阻塞注意事项 `N-01..N-03`）。
- **四项评审条件逐条核验**：
  1. **无未反驳的阻塞问题**：逐条核验 `D-01..D-06` 与仓库真实源码（`src/core/computation.mbt`、`src/driver/{pg_native,pg_js}.mbt`、`src/driver/pkg.generated.mbti`、`src/storage/relation_writes.mbt`、`src/runtime/{protocol,scheduler,controller,business_transaction,transaction_retry,retention}.mbt`、`scripts/ci.sh`）及权威参考 `/Users/camus/Work/interqat/interaqt/src/runtime/{Scheduler.ts,Controller.ts}`、`tests/runtime/asyncTaskRetention.spec.ts`：
     - `D-01` 单调整数主键（SQLite `INTEGER PRIMARY KEY AUTOINCREMENT` / PG `BIGSERIAL PRIMARY KEY`）经 `r01` 实证零复用，且确认 `pg_native.mbt` 与 `pg_js.mbt` 对 OID `20`（`int8`）均统一解码为 `SqlValue::Int(Int64)`；
     - `D-02` 纯增量 `AsyncTaskLifecycleHook` 与 `Controller`/`Scheduler` 扩展保持既有 `.mbti` 零破坏（`r02` 实证 `existingRuntimeMbtiRemovedCount = 0`），且所有权为严格单向 DAG（`Controller` 仅以方法参数传入 `handle_async_return` / `cleanup_async_tasks`），Perceus 零引用环；
     - `D-03` / `D-04` / `D-05` 完整对齐 `interaqt` 新鲜度分区与上下文物理作废解耦、1:1 宿主持链置换、孤儿停放优先于最新性校验、PG 分区升序 `FOR UPDATE` 锁序列化及 `cleanup_async_tasks` 终态限制与防陈旧复活分区跳过；核实 `ERStorage::update_in_tx` 与 `update_relation_in_tx` 均产出精确 `changed_keys`；
     - `D-06` 核实 `@driver.get_env` 与 `@driver.with_isolated_pg_db(..., max_connections=...)` 均已存在于 `src/driver/pkg.generated.mbti`，PG 单库 schema 重置实测耗时满足 CI 预算（`r03`：40 种子 `149.54 ms`、150 种子 `462.84 ms`、0 孤儿库）。
  2. **验收契约与编号要求确立方式完备**：3 份核心目标契约字段齐全、残余容忍均为 `0`（与 Task「价值判断」一致），`REQ-01..REQ-10` 全部写明确立方式。
  3. **真实切片运行、单位成本与估算/硬预算分离**：亲自运行 `check_q06_gates.mjs .`（`8/8` 通过，中位单包 `7.21 ms`，0 写边界违例，0 孤儿 PG 库）及 `check_q06_contracts.mjs . --contract 1 --pkg src/core`（`EXIT=1`，准确识别 `5` 缺失单元与 `0` 未知标签），复核 `evidence/d0/check_q06_contracts_slice.log`、`check_q06_gates_controls.log` 与 `docs/axiom-erstorage-views-and-fuzz/retro.md` 历史单位成本实测值，确认 `C = 7` 估算依据真实、假设明确、硬预算（0 付费调用、无时间/圈数硬上限）与估算分离。
  4. **风险清单与首里程碑竖切**：`R-01..R-03`（全部立项期义务风险）均以真实实验退休，`R-04..R-06` 均有明确消解里程碑与分支；`M-01` 为真实端到端竖切片（四作用域生命周期 + 混合交错 + 作废解耦 + 孤儿停放）。
- **状态头更新**：`status: 实现中`，`next-step` 设为 `M-01 Step 1.1`，并已在 `docs/axiom-async-computations/axiom-async-computations-acceptance.md` 写入初始「下一步要达成的结果」与预期/预计投入。
