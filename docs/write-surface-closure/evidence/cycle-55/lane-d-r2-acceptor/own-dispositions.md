# 第 55 圈 D 路重裁第二步：验收者的独立裁定

写于读工作者的 diff 与 `lane-d-r2/` 之前。输入：起点 `f921c81e` 的 `population.md`（16 行的现有依据）、`src/`，以及 `carry_segments.py f921c81e … f921c81e` 列出的每行变过的声明（`carry-start.tsv`）。读的差异：`8efac75..f921c81e`（SC）、`9b829e7..f921c81e`（AD）。

**一处没有做到独立。** 查账本 N-236、N-239 时我搜了 `docs/write-surface-closure/*.md`，搜的是分支顶端的工作树，把工作者写的 HX-230 整行打了出来。HX-230 下面的裁定因此不算独立；HX-231 与其余 16 行没有看到。N-239 (5) 也已点名 SC-027、SC-028、SC-036、SC-039、SC-040 没有写 `lend`，那一句不算我查出。

## 已锁定的 16 行

归类全部不变：由声明驱动的框架写，不带前提。没有一处改动换了属主的来源、规则许可的东西，或去掉能力参数。

1. **SC-027、SC-028、SC-036、SC-039、SC-040：「造上下文的两个公开入口带能力」。** 接口文件里交出上下文的公开函数现在有三个：`ComputationContext::new`（`src/runtime/pkg.generated.mbti:243`）、`Controller::rebuild_context`（`:438`）、`ComputationContext::lend`（`:241`），都带 `@kernel.Cap`。要把 `lend` 写进去，或写明「造」不含它。
2. **同五行：「应用可以拿回调里收到的上下文直接调 handle 的方法」。** 仍成立，但只在回调运行时：之后每个读写数据库的方法都抛错（`Loan::enter`）。属主不变（`{ ..self, loan }`，`src/runtime/protocol.mbt:306`）。没有写期限不算错；写了更准。
3. **「经上下文的写方法做的写，都先以这个属主问规则，不符即抛错」（七行）。** 仍成立。每个写方法现在在 `ComputationContext::write` 里先问规则再调存储；`schedule_timer` 也在里面问（`:597`），再把借出的上下文交给钩子。调度器写输出的两处 `src/runtime/scheduler.mbt:1437`、`:1619`，次序不变，只换了取连接的写法。
4. **SC-027 的「内核在四处取这个数组」。** 仍是四处：`src/runtime/controller.mbt:1486`、`:1939`、`:3672`、`:4624`。
5. **SC-028、SC-036 的迁移一句。** `rebuilt_computation_owner` 只把求 id 的函数换成同一个方法；仍成立。
6. **SC-032 至 SC-035。** 四个登记方法本身没有变，只有位置变。沿用判定报的 `compare_and_set_owned` 是把省略了路径的 `:1295` 一类位置认到 `protocol.mbt` 上得来的，与这四行说的话无关。
7. **SC-041、SC-042。** 只有位置变；传播里多了 `left_running` 与被收回的事件，不碰这两个字段。
8. **AD-001 至 AD-005：「准入……要求这个名字不是这份 schema 的实体表、连接表、框架表或别的目标的任务表」。** 说的四样仍成立，但准入现在多一条：名字也不能是事件里别的东西的名字（`collision_refusal`，`DeclaredTables.event_names`）。应补上，只更新位置会让这句话少写一条。它只会多拒绝，不改归类。
9. **AD-001：`resolve_task_table_name` 的调用。** 引擎两处（`src/async_computations/engine.mbt:94`、`:197`）、迁移三处（`ddl_executor.mbt:855`、`manifest.mbt:1590`、`recompute_executor.mbt:1682`），数目不变。
10. **AD-002。** 登记不与 schema 比、id 取自声明、没有绑定时沿用定义的 id 且不予准入，都仍成立。
11. **AD-003、AD-004。** 非测试源码里仍没有调用。`cleanup_async_tasks` 改为按准入过的一份副本走，归 TR-014。
12. **AD-005。** 调用仍只有一处（`:842`），之前先准入；方法体没有变，写集不变。

## 新的两行

- **HX-231（`src/computations/scoped_sequence.mbt:2415`，在包级 `reserve_sequence_range` 里）：由声明驱动的框架写，不带前提。** 存储取自控制器（`controller.storage`），所以属主由控制器自己的 schema 定：`owner_of_declared_sequence`（`:2405`）要有一条绑定声明的序列与所给 spec 完全相等，否则在开事务之前抛错（`:2406` 才开）。上下文只交给 `allocate_reserved_range_in_tx`（`:2417`），没有给钩子，没有交给应用的函数。写只有播种（`:2161`）与加步长（`:2174`）两处，之前再比一次声明与 spec（`:2110`、`:2111`），写时各问一次规则。写集：`_RealDictionary_` 里这个序列名下、一个范围的计数器一行（SW-003、SW-009）。调用方选范围键与个数。与 HX-230 不同的只有两样：schema 与 driver 出自控制器，回滚时控制器的钩子收到一个事务 id（`Controller::notify_rollback`），没有上下文。
- **HX-230（`:2353`）：同类，不带前提（非独立）。** 存储与 driver 由调用方给，见 TR-071。
