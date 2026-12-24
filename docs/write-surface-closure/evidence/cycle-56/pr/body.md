Refs #23

写入模型内核改造的第 1 项：**关闭交互之外的不透明写面**。此前应用拿到控制器、事务作用域、审计回调上下文或存储对象，就能绕过交互直接写基础事实：不经准入条件、策略与载荷校验，不留事件，也能写到声明没有给它的列。现在，应用只能在交互的处理器里写事实；计算只能写它声明过的目标。

这是**不兼容的改动**。升级已有的库与代码，照 [`docs/write-surface-closure/upgrade-notes.md`](https://github.com/fluxionlab/axiom/blob/claude/charming-noyce-71b73c/docs/write-surface-closure/upgrade-notes.md) 做。

## 改了什么

- **直写入口删除或加闸。** `Controller`、业务事务作用域、`ManagedRuntime` 与审计回调上的直写方法删除；存储包的写方法带一个应用造不出来的能力参数 `Cap`。
- **计算的写入按声明核对。** 目标、状态键、计时器、序列、任务表的归属都取自 schema 里的声明，不再取自 handle 自报的值。
- **借出去的上下文会收回。** 动作、计算、业务事务的上下文在回调结束之后不能再用；失败的写不会留下一半。
- **应用交来的值取副本。** 应用事后改动交给内核的数组、映射，不再影响内核。
- 新增按描述符读大对象的只读入口 `read_external_blob`。

全部写入口 557 行逐行归类，未归类 0：`docs/write-surface-closure/population.md` 与 `population-additions.md`。设计在 `write-surface-closure.md`，验收记录在 `write-surface-closure-acceptance.md`。

## 迁移对照

| 原来 | 现在 |
|---|---|
| `Controller::create_fact`、`create_facts_batch`、`update_fact`、`delete_fact`、`create_relation`、`update_relation`、`delete_relation`、`atomic_increment`、`atomic_compare_and_set` | 声明一个交互，用 `Controller::register_action` 登记处理器，在处理器里调 `ActionWriteContext` 的同名方法，再 `dispatch` |
| `BusinessTransactionScope` 上的同样九个方法 | 在业务事务里 `scope.dispatch(…)` 上面那样的交互 |
| `ManagedRuntime::create_fact`、`create_facts_batch` | 同上，经 `ManagedRuntime::dispatch` |
| `Controller::run_in_storage_transaction` 与 `StorageTransactionScope` | `Controller::run_in_business_transaction`；写经 `dispatch`，读用作用域的读方法 |
| `TransactionalAuditContext::create_fact`、`create_facts_batch` | 审计回调只能读；要与业务写入同事务的记录，由交互处理器写，或声明成计算 |
| `ERStorage` 的写方法 | 带 `Cap`，应用不能调用；改法同第一行，保留期清理用 `Controller::maintain_entity_retention` |
| `with_transaction` | 根门面不再导出，`driver` 包的带 `Cap`；用 `run_in_business_transaction` |

其余的签名变化、现在被拒绝的声明与新的报错，见升级说明第 3 至 9 节。

**持久化格式有两处变化，没有随附升级工具**：内部状态与计时器的键改了编码；异步任务表的名字与新鲜度键按规范化的列序取。升级说明第 1 节给出查询、改写函数与次序，在 SQLite 与 PostgreSQL 上、native 与 js 都从头到尾走过（OOS-26）。

## 前提

1. **「内核只写声明过的目标」，是相对内核读到的那份 schema 说的。** `Schema` 里的数组在编译之后仍能被改动，内核会照改过的执行。实测的后果包括：换掉绑定的目标之后，行写进别的实体；清空 `policy_bindings` 之后，受保护的交互被放行。完整的表在升级说明第 11 节。这一项（OOS-09）已定为落地之后第一个做；在那之前，请把编译好的 schema 与造它时用的数组当作只读。
2. **写入的归属以「物理名两两不同」为前提。** 两个声明得出同一个表名或索引名时，不一定报错，例如只差大小写的两个实体，或超过 63 字节的长名（OOS-24，`evidence/reserved-names/report.md`；可复用的有 `table_name_key`、`task_table_collision`）。

## 没有修、留着的缺陷

`ActionWriteContext::atomic_increment` 与 `atomic_compare_and_set` 不核对派生列，也不引起下游计算。它们属于改造第 2 项，两条台账记 `open`：

- `2026-12-20-action-context-atomic-writes-skip-derived-guard.md`（OOS-08）
- `2026-12-20-action-context-atomic-writes-skip-downstream-propagation.md`（OOS-10）

另有一处本任务之前就有、没有改的行为：失败的派发会通知钩子两次。

## 公开接口的差异

以 `e225a67` 为基线，公开行消失 43、加能力参数 68、改签名 10，类型之内的字段、变体与 trait 方法变化 10 行。逐条在 `docs/write-surface-closure/evidence/cycle-56/review-c56/interface-diff.txt`。新增的公开行 138，逐条的说明在 `population-additions.md`。

- 删去两个错误码：`NestedStorageTransaction`、`DispatchInNonBtTransaction`。
- 新增 `RuntimeError::InsufficientIsolation`。
- 改签名的多数是 `ComputationContext` 的状态与计时器方法、`StateMutationFn` 与 `ComputationCallbacks::register_state_mutation`。

## 台账

`docs/escaped-defects/` 新增 50 条，48 条 `closed`，2 条 `open`（上面两条）。

同一机制反复出现的有两类：`admission-policy` 全仓 17 条，其中本任务 15 条；`transaction-boundary` 10 条，全是本任务的。协议建议为此开整改 issue；按交付边界，这里只提出，由负责人定。

<details><summary>50 条的文件名、状态与机制</summary>

{{LEDGER}}

</details>

## 范围之外的事项

做的过程中查出、没有在这里改的，都登记在 `docs/write-surface-closure/write-surface-closure-review.md`，每条有复现或源码位置。`OOS-18`、`OOS-37`、`OOS-47` 已在本任务内关闭；`OOS-11` 改为在本任务内修好；其余另立任务。建议的先后：

{{OOS}}

## 测试与验证

- `bash scripts/ci.sh`：{{CI}}
- 测试计数，wasm-gc / native / js：基线 82 / 839 / 806，现在 {{COUNTS}}。既有的块减少 6 个，都在 `now_ms_default_insert_paths_test.mbt`，测的是被删除的写入口。
- 改过的 147 个既有测试文件与 README 逐处对过基线，没有无理由变弱的断言；单子在 `test-changes.md`，一条命令可重做：`docs/write-surface-closure/evidence/cycle-56/contract-3/contract3.sh`。
- 从模块之外写的九段攻击，native 与 js 都被拒；同样的直写调用在基线上能编译通过。
- 仓库没有远端检查，上面的输出就是门禁证据。
- 历史脚本 `check_c01_perf_routing_locks.mjs` 没有随状态键的格式改；它不在 `ci.sh` 里。

过程记录与证据占了这个 PR 的大部分行数；产品代码、测试与文档的改动在 `src/`、`README.mbt.md`、`docs/agent-project-profile.md` 与 `docs/architecture/`。

🤖 Generated with [Claude Code](https://claude.com/claude-code)
