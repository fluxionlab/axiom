Refs #23

写入模型内核改造（共十项，见 `docs/write-model-target-shape/write-model-target-shape.md` 第 8 节）的第 1 项：**关闭交互之外的不透明写面**。此前应用拿到控制器、事务作用域、审计回调上下文或存储对象，就能绕过交互直接写基础事实：不经准入条件、策略与载荷校验，不留事件，也能写到声明没有给它的列。现在，应用经内核写基础事实，只能在交互的处理器里写，或派发声明的事件源；计算只能写它声明过的目标。仍然绕得过去的几处，见「前提」第 3 条。

这是**不兼容的改动**。升级已有的库与代码，照 [`docs/write-surface-closure/upgrade-notes.md`](https://github.com/fluxionlab/axiom/blob/claude/charming-noyce-71b73c/docs/write-surface-closure/upgrade-notes.md) 做。

## 改了什么

- **直写入口删除或加闸。** `Controller`、业务事务作用域、`ManagedRuntime` 与审计回调上的直写方法删除；存储包的写方法带一个应用造不出来的能力参数 `Cap`。
- **计算的写入按声明核对。** 目标、状态键、计时器、序列、任务表的归属都取自 schema 里的声明，不再取自计算的实现（handle）自己报的值。
- **借出去的上下文会收回。** 动作、计算、业务事务的上下文在回调结束之后不能再用；失败的写不会留下一半。
- **应用交来的值取副本。** 动作与计算写入的值、计算与钩子交回的结果、外部过程的结果、批准过的迁移差异，内核收下时取副本，应用之后再改没有影响。没有取副本的：编译好的 schema（「前提」第 1 条）、派发中的 `payload`（OOS-38），与几处读和清理的参数（OOS-39、43、45）。`OOS-` 编号见「范围之外的事项」。
- 新增按描述符读大对象的只读入口 `read_external_blob`。

写入口与可能通到写入的公开符号共 557 行，逐行归类，未归类 0：`population.md` 与 `population-additions.md`。设计在 `write-surface-closure.md`，验收记录在 `write-surface-closure-acceptance.md`。这几个文件与下文没有写目录的，都在 `docs/write-surface-closure/`。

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

**持久化格式有两处变化，没有随附升级工具**：计算的内部状态与计时器的键改了编码；目标是几列的异步计算，任务表的名字与新鲜度键改用排过序的列名。**旧版本的进程要先全部停掉。** 升级说明第 1 节给出查询、改写函数与次序，在 SQLite 与 PostgreSQL 上、native 与 js 都从头到尾走过；没有试过的情形列在第 1.7 节末（OOS-26）。

## 前提

1. **「内核只写声明过的目标」，是相对内核读到的那份 schema 说的。** `Schema` 里的数组在编译之后仍能被改动，内核会照改过的执行。实测的后果包括：换掉绑定的目标之后，行写进别的实体；清空 `policy_bindings` 之后，受保护的交互被放行。完整的表在升级说明第 11 节。这一项（OOS-09）已定为落地之后第一个做；在那之前，请把编译好的 schema 与造它时用的数组当作只读。
2. **写入的归属以「物理名两两不同」为前提。** 两个声明得出同一个表名或索引名时，不一定报错，例如只差大小写的两个实体，或超过 63 字节的长名（OOS-24）。查到的各类情形在 `evidence/reserved-names/report.md`；另立任务时可以复用 `src/async_computations/ddl.mbt` 的 `table_name_key`（名字的比较键）与 `task_table_collision`（撞名的规则）。
3. **下面几处不在本项之内，仍能绕过。** 应用注册的钩子收到的事务连接与 driver、应用自己打开的 driver，都能执行任意 SQL（OOS-03、OOS-05）；应用自己带来的大对象存储，它可以直接写（OOS-12）；迁移处理器交回什么值，内核不核对依据（OOS-02）；`dispatch_event_source` 不经准入条件、策略与载荷校验（OOS-01）。

## 台账里记 `open` 的两条

`ActionWriteContext::atomic_increment` 与 `atomic_compare_and_set` 不核对派生列，也不引起下游计算。它们归改造第 2 项（交互声明完整的写集并强制），这里没有修：

- `2026-12-20-action-context-atomic-writes-skip-derived-guard.md`（OOS-08）
- `2026-12-20-action-context-atomic-writes-skip-downstream-propagation.md`（OOS-10）

另有一处本任务之前就有、没有改的行为：业务事务里一次派发失败，`RuntimeHook::on_rollback` 会被调用两次。其余没有改的，见「范围之外的事项」。

## 公开接口的差异

以 `e225a67` 为基线，公开行消失 43、加能力参数 68、改签名 10，类型之内的字段、变体与 trait 方法变化 10 行。逐条在 `evidence/cycle-56/final-acceptor-2/interface-diff.txt`。新增的公开行 138，包括上面加了参数、改了签名之后的新行；逐条在同一目录的 `new-public-lines.txt`，后面的编号指 `population.md` 与 `population-additions.md` 里的说明。标 `MISSING` 的一行是字符串常量，脚本按名字找不到，它的说明在 `HX-177`。

- 删去两个错误码：`NestedStorageTransaction`、`DispatchInNonBtTransaction`。
- 新增 `RuntimeError::InsufficientIsolation` 与 `StorageError::OlderInternalState`，逐项匹配这两个类型的代码要加分支。
- 改签名的多数是 `ComputationContext` 的状态与计时器方法、`StateMutationFn` 与 `ComputationCallbacks::register_state_mutation`。

## 台账

`docs/escaped-defects/` 新增 50 条，48 条 `closed`，2 条 `open`（上面两条）。

同一机制在台账里再次出现时，缺陷协议要求在 PR 里点出来，并开整改 issue 或评论已有的。按本任务的交付边界，这里只点出来，不开也不评论，由负责人定：

| 机制 | 本任务新增 | 全仓 |
|---|---|---|
| `admission-policy` | 15 | 17 |
| `transaction-boundary` | 10 | 10 |
| `incremental-derivation` | 7 | 7 |
| `migration-state` | 6 | 6 |
| `compile-validation` | 4 | 5 |
| `ddl-generation` | 2 | 3 |
| `capability-gap` | 1 | 3 |
| `plan-inference` | 1 | 2 |

`admission-policy` 已有整改 issue 32，讲的是擦除，没有包括这里的 15 条；其余没有。

<details><summary>50 条的文件名、状态与机制</summary>

| 文件 | 状态 | 机制 |
|---|---|---|
| `2026-12-20-action-context-atomic-writes-skip-derived-guard.md` | open | admission-policy |
| `2026-12-20-action-context-atomic-writes-skip-downstream-propagation.md` | open | incremental-derivation |
| `2026-12-20-atomic-writes-outside-interactions-skip-derived-guard.md` | closed | admission-policy |
| `2026-12-20-atomic-writes-outside-interactions-skip-downstream-propagation.md` | closed | incremental-derivation |
| `2026-12-20-audit-callback-writes-skip-propagation.md` | closed | incremental-derivation |
| `2026-12-20-business-transaction-dispatch-isolation.md` | closed | transaction-boundary |
| `2026-12-21-read-external-blob-by-descriptor.md` | closed | capability-gap |
| `2026-12-22-async-definition-target-not-checked-against-schema.md` | closed | admission-policy |
| `2026-12-22-async-invalidation-deletes-tasks-of-other-rows.md` | closed | incremental-derivation |
| `2026-12-22-async-task-table-name-collides-with-another-table.md` | closed | ddl-generation |
| `2026-12-22-computation-changes-a-settled-sequence-number.md` | closed | admission-policy |
| `2026-12-22-computation-owner-from-handle-self-report.md` | closed | admission-policy |
| `2026-12-22-computation-reaches-state-of-another.md` | closed | admission-policy |
| `2026-12-22-computation-target-key-is-not-injective.md` | closed | admission-policy |
| `2026-12-22-computation-writes-columns-and-hosts-it-does-not-own.md` | closed | admission-policy |
| `2026-12-22-global-value-written-through-context-does-not-propagate.md` | closed | incremental-derivation |
| `2026-12-22-internal-state-keys-of-two-computations-meet.md` | closed | incremental-derivation |
| `2026-12-22-migration-hands-on-state-of-an-earlier-target.md` | closed | migration-state |
| `2026-12-22-migration-makes-rows-of-a-replaced-computation-again.md` | closed | migration-state |
| `2026-12-22-migration-sets-is-deleted-without-deleting.md` | closed | migration-state |
| `2026-12-22-migration-writes-what-a-computation-does-not-own.md` | closed | admission-policy |
| `2026-12-22-one-column-has-two-declared-owners.md` | closed | compile-validation |
| `2026-12-22-propagation-trusts-events-returned-by-computations.md` | closed | incremental-derivation |
| `2026-12-22-record-patch-hard-deletion-without-declaration.md` | closed | admission-policy |
| `2026-12-22-refused-output-blames-the-writer-of-the-fact.md` | closed | error-classification |
| `2026-12-22-reserved-dictionary-name-compiles.md` | closed | compile-validation |
| `2026-12-22-sequence-name-declared-twice-compiles.md` | closed | compile-validation |
| `2026-12-23-action-write-context-outlives-the-action.md` | closed | transaction-boundary |
| `2026-12-23-async-target-array-reaches-the-application.md` | closed | admission-policy |
| `2026-12-23-binding-id-hides-a-view-in-the-plan.md` | closed | plan-inference |
| `2026-12-23-business-transaction-scope-outlives-its-body.md` | closed | transaction-boundary |
| `2026-12-23-cancelled-sequence-reservation-leaves-its-transaction-open.md` | closed | resource-lifecycle |
| `2026-12-23-cancelled-work-stays-in-a-business-transaction.md` | closed | transaction-boundary |
| `2026-12-23-cleanup-acts-on-a-definition-it-did-not-admit.md` | closed | concurrency-race |
| `2026-12-23-computation-context-outlives-its-callback.md` | closed | transaction-boundary |
| `2026-12-23-engine-writes-by-another-schema.md` | closed | admission-policy |
| `2026-12-23-foreign-key-hosts-taken-from-other-inputs.md` | closed | sql-pushdown |
| `2026-12-23-half-of-a-failed-write-is-committed.md` | closed | transaction-boundary |
| `2026-12-23-migration-gives-an-answer-to-another-computation.md` | closed | migration-state |
| `2026-12-23-migration-hands-on-timers-of-an-earlier-target.md` | closed | migration-state |
| `2026-12-23-migration-loses-the-timers-it-is-asked-for.md` | closed | migration-state |
| `2026-12-23-postgres-commit-answered-by-a-rollback.md` | closed | transaction-boundary |
| `2026-12-23-savepoint-takes-back-what-another-task-wrote.md` | closed | transaction-boundary |
| `2026-12-23-secret-values-known-in-a-business-transaction.md` | closed | admission-policy |
| `2026-12-23-task-table-named-as-a-record.md` | closed | ddl-generation |
| `2026-12-23-timer-set-in-async-return-is-lost.md` | closed | transaction-boundary |
| `2026-12-23-two-bindings-go-by-one-computation-id.md` | closed | compile-validation |
| `2026-12-23-values-handed-over-stay-the-applications.md` | closed | admission-policy |
| `2026-12-24-the-engine-that-keeps-timers-is-taken-for-a-hook-of-the-application.md` | closed | transaction-boundary |
| `2026-12-24-the-kernel-hands-out-the-mapping-and-the-graph-it-runs-by.md` | closed | admission-policy |

</details>

## 范围之外的事项

做的过程中查出、不属于本项的，都登记在 `write-surface-closure-review.md`，共 71 条；多数写明了是实测过还是只读过代码。`OOS-11`、`OOS-18`、`OOS-37`、`OOS-47` 已在本任务内修好，其余没有改。OOS-03、04、09、24 已由负责人定为另立任务，06、08、10 归改造的后续各项，别的去向是建议。建议的先后：

1. **落地后第一个做**：OOS-09（编译之后 schema 仍能被改）。
2. **派发与机密值**：OOS-38（准入之后还能改 payload，先做）、55（条件处理器也能改）、40（读到的机密以明文进幂等记录）、41（`after_commit` 收到没有脱敏的事件，要负责人定）、42（擦除后触发器行留有明文）、44（`aggregate` 交出的机密不登记）、61（读不到机密值时错误文字原样存下）、65（擦除主体之后，大对象存储里仍留着它的内容）。
3. **迁移**。不报错而丢数据或留下错值的：OOS-57（丢掉计算交回的结果）、68（一组列的异步目标照推荐选 `Changed` 就丢）、70（清掉新声明的计算原有的状态）、62（SQLite 重建表丢掉声明之外的列）、33（对调来源时少一行）、36（级联删除的行不在审批名单）、49（不认声明之外的依赖，算出过时的值）。其余：31（几种计算换版本之后没有可走的迁移，等六处）、25（状态机的声明与迁移审批三处不一致）、63（补建的字典表少三列）、69（任务表不在也报 `Exact`）、71（照差异批准删除反而报错）、27（旧控制器在迁移之后继续运行）。
4. **计算、引擎与计时器**：OOS-46（内置计算登记表不核对 schema）、51 与 66（没有挂引擎或没有定义时悄悄丢掉请求）、52（到期触发器可能执行两次）、22（已应用的任务能再应用一次）、50（外部过程换宿主之后当成已结算）、60（异步结果给 `_isDeleted_` 真值时不删行）、28 与 48（多列目标不随依赖重算，28 要负责人定）、32（多列目标的任务在宿主行删除后仍留着）、58（`NaN` 每次都当作变了）、67（过滤实体上的序列编译接受、建库拒绝）。
5. **声明的核对**：OOS-24（两个声明得出同一个物理名），连同 35（合并实体的读取没有按输入分开，会不报错地算错，先做）、30（视图与合并实体的外键列，四处）、34（视图自己声明的列，计算写不进去）、16（关系作另一个关系的端点，编译接受而存不了）。
6. **事务与存储**：OOS-56（SQLite 上别的任务的语句落进开着的事务）、53（取消时钩子收不到回滚通知）、54（事务回滚之后，大对象的载荷留在存储里）、29（宿主 id 含 NUL 或不成对的代理项时，存成别的 id，native 上可使进程退出）。
7. **先复现再定**：OOS-19（主体擦除的选行，只读过码）、20（后提交回调改写派发结果）。
8. **改造的其它项**：OOS-08 与 10（动作里的原子写，第 2 项）、06（编译期不分析级联删除等连带的写，第 2、8 项）、15（内联外键的连接被删时不发关系级事件，第 2、8 项）、01（`dispatch_event_source` 不经准入）、02（迁移处理器交回的值不核对依据）、03 与 23（钩子拿到的连接与返回值）、04（每个事务一行汇总审计）。
9. **影响小，顺手做**：OOS-39、43、45（调用者的参数在调用中途被改）、59（清理回调能改掉报告里的删除数）、17（读大对象不核对摘要）、64（整包测试占满本机的连接状态表）。另有两条等负责人定：26（要不要做升级工具）、07（项目画像写 7 个子包，没有算原型包）。
10. **不是缺陷，或关不住**：OOS-05、12（应用自带的 driver 与存储实例）、14（读方法里的会话设置）、21（人工序号不推进计数器，既有语义，改不改由负责人定）、13（只读副本的 driver 构造之后仍可换掉，建议另立一项，改为只在构造时给）。

## 测试与验证

- `bash scripts/ci.sh`：在 `51aa31e9` 上单独跑，从头到尾退出 0，3 分 18 秒，跑后工作树没有改动；SQLite 与 PostgreSQL，native 与 js，`src/core` 另加 wasm-gc。在它之前的一次退出 2：native 全过，js 有 18 个测试失败，都是连不上本机的 PostgreSQL（`ConnectionFailed`）。整包测试的短连接会占满 macOS 的连接状态表（OOS-64；这一次在用数到过 9,978，上限 10,000）。等状态表空出来，没有改任何东西，整个重跑就通过了。此后只加了记录。
- 测试计数，wasm-gc / native / js：基线 82 / 839 / 806，现在 103 / 1380 / 1348。既有的块减少 6 个，都在 `now_ms_default_insert_paths_test.mbt`，测的是被删除的写入口。
- 改过的 147 个既有文件（测试与 README）逐处对过基线，没有无理由变弱的断言；单子在 `test-changes.md`。文字上的比较可以重做：`bash docs/write-surface-closure/evidence/cycle-56/contract-3/contract3.sh <暂存目录>`，几秒，不要数据库。
- 从模块之外写的九段攻击，native 与 js 都被拒，有的编译不过，有的在安装或运行时被拒。另对每个删除的直写方法与 `run_in_storage_transaction` 各写一次调用，共 25 个：现在都编译不过，在基线上都能编译。
- 仓库没有远端检查，上面的输出就是门禁证据。
- 历史脚本 `check_c01_perf_routing_locks.mjs` 没有随状态键的格式改；它不在 `ci.sh` 里。

过程记录与证据占了这个 PR 的大部分行数；产品代码、测试与文档的改动在 `src/`、`README.mbt.md`、`docs/agent-project-profile.md`、`docs/architecture/` 与 `docs/escaped-defects/`，其余都在 `docs/write-surface-closure/`。

运行中由主 agent 代负责人定的事项，记在 `write-surface-closure-review.md` 与设计里，标着「依 P-15」或「依 P-22」；逐条的标题与编号在 `evidence/cycle-56/pr/rulings.md`，负责人可以事后改判；这两条授权的原文在 `write-surface-closure-task.md`。

🤖 Generated with [Claude Code](https://claude.com/claude-code)
