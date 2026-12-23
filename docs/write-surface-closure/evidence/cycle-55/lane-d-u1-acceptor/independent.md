# 独立裁定（读工作者的结果之前）

代码：`3292a25a`（交验分支的 `src/` 与它相同，`git diff --stat 3292a25a a217c4cf -- src` 无输出）。人口文件与设计取起点 `595a8eda`，账本取任务分支（到 N-259）。
写下本文件之前看过的工作者产出：三个提交的标题、改动的文件名、账本 N-259（自述的行号、判断数、HX-198 的更正）。没有看 diff、`lane-d-u1/` 与分支顶端的人口文件。
位置一律是 `3292a25a` 上的；`.mbti` 未写包名的是 `src/runtime/pkg.generated.mbti`。裁定步：各行都是 M-04 末（第 (8) 步）。

## 决定点名、由命令判定（不计判断）

| 行 | 归类与处置 | 核什么 |
|---|---|---|
| TR-147、HX-188 | 本项关闭（加闸，D-04） | `set_internal_state` :245 的签名含 `@kernel.Cap` |
| TR-158、HX-154 | D-11 (iv) 写「归『内核跨包管道』，按 D-04 加闸」；契约 1 对关闭类的行又要写「本项关闭（处置：加闸）」。两种写法都认，处置必须是加闸 | `ensure_group_host_by_key` :229 含 `@kernel.Cap` |
| TR-167、HX-211 | 本项关闭（改为私有，N-253 (2)） | 九份 `.mbti` 检索不到；包内定义 `scheduler.mbt:1856` |
| HX-210 | 同 TR-165：本项关闭（改为私有） | 同上；`scheduler.mbt:1687` |
| HX-155 | 同 TR-163（加闸，D-19） | :215 含 `@kernel.Cap` |
| HX-185 | 同 HX-052（加闸，D-04） | :240 含 `@kernel.Cap` |

## 要判断的

| 行 | 归类与处置 | 依据里必须有的事实 |
|---|---|---|
| HX-186、HX-187、HX-189、HX-190 | 由声明驱动的框架写，同 TR-145、TR-146、TR-148、TR-149 | 这次改签名之后，键与计算 id 由钉住的属主得出，调用方只给槽与子键；先问 `authorize_computation_write`。说法与人口行一致 |
| HX-172 | 由声明驱动的框架写，写集为空 | 只有一条 `SELECT`；它是成员只因铸造点上溯（契约 1 B (7)），所以不能归「非人口成员」；键由属主得出，读不到别的计算的键 |
| HX-142 | 非人口成员（不适用，N-222 (3)） | 任务基线 `e225a67` 与 M4 的 `src/` 都没有这个名字（已用 `git grep` 核，两边 0） |
| HX-205 | 不多给写入：属主、存储、事务与接收者同一个，只多一个期限；带 `@kernel.Cap`。归「本项关闭（加闸）」要有理由，归「由声明驱动的框架写」或「内核跨包管道」也要说明剩下的写归哪几行 | 跨包调用两处（`trace_and_callbacks.mbt:760`、`handle.mbt:301`）；回调结束后上下文不能再用 |
| HX-207、HX-208 | 本项关闭（加闸，N-195 (2)、N-235 (3) 甲） | `src/storage/pkg.generated.mbti:328`、:247 含 `@kernel.Cap`；映射可以原地改，改了就改变写到哪一列哪一张表；不带能力得到映射的只剩 `EntityToTableMap::from_schema`（每次新算） |
| HX-209 | 非人口成员：带 `@kernel.Cap`，不到汇点，不交出句柄，函数体不铸造 | 与 `register_hook` 的差别只是记下 `of_kernel=true`（`controller.mbt:1426`–`:1433`），应用经 `register_hook` 登记的一律是 `false`（:1415–:1421） |
| HX-198 | 归类不变 | 应写：由 `Controller::register_hook`（`controller.mbt:1419`）与 `Controller::register_engine_hook`（:1431）调用。:1576 在 `register_pii_erasure_hook` 里，调的是 HX-199 的方法 |
| HX-121、HX-123 | 由声明驱动的框架写 | 构造函数只存字段；handle 自己不写；写由两处来：应用回调经借出的上下文（归写方法各行）、交回的输出（归 OV 各行）。进内核的两条路（登记加闸与不加闸）都把目标与 id 对照 schema 钉住，所以调用方给的目标不能选定写入对象。`RealDictionaryHandle::new` 另拒绝不是 `Global` 的目标 |
| SC-029、SC-030 | 由声明驱动的框架写，写集为空（F-15 清单，签名含 `&ComputationHandle`） | 只调 handle 的声明类方法（`scheduler.mbt:647`–`:797`），不调 driver；图没有交回内核的入口：九份 `.mbti` 里没有函数收 `ComputationSourceMap` 作参数（方法自己的 `Self` 除外） |
| HX-197 | 由声明驱动的框架写 | 铸造点在 `ensure_scheduler`（`controller.mbt:1970`）；交出的是新算的一张，改它不影响控制器；`strict=true` 时会重建并换掉控制器的调度器，但内容仍由 schema 与登记过的 handle 决定 |
| HX-117 | 交出的 `Scheduler` 字段全私有，运行方法 TR-165 至 TR-168 全关闭，剩两个只读方法（:732、:733）。不剩写，照契约归「本项关闭（保留；前提为 TR-165 至 TR-168）」。归「由声明驱动的框架写」要靠铸造点上溯，与 HX-197 同理，须写明 | 同 HX-197 的铸造点；会让控制器换上新建的调度器 |
| HX-082、HX-083 | 本项关闭（保留，P-4 (d)、D-05） | 见下「`Controller` 的公开方法」；HX-083 的处理器在交互之外（OOS-02），经字段得到的仍只是同一个 `Controller` |
| HX-087 | 非人口成员：剩下的写分属两类以上，类型从句柄基础集排除，三条理由写全 | 见下「`ManagedRuntime`」 |
| HX-005 | 由声明驱动的框架写。附录 H 的「范围外」是兜底规则给的，不对：三个回调收到的只有 `ComputationContext`、`AsyncReturnContext`，都不带事务连接 | 定义只收目标，不登记就不起作用；登记时经 `register_declared_computation` 对照 schema 钉住；结算时经 `rebuild_context` 重建，仍是钉住的属主；写方法各归其行 |

## `Controller` 的公开方法（自己从 `.mbti` 列）

公开字段 3 个：`schema`（OOS-09）、`derived_guard`（字段全私有）、`config`（值），都交不出存储或 driver。

- 带能力参数：`blob_store`、`claim_idempotency_in_tx`、`driver`、`finish_idempotency_in_tx`、`notify_before_commit_in_tx`、`notify_pii_erasure_hooks_with_context_in_tx`、`propagate_mutations_in_tx`、`propagate_mutations_with_phase1_in_tx`、`read_replica_driver`、`rebuild_context`、`register_computation`、`register_engine_hook`、`run_in_retryable_framework_transaction`、`storage`；`test_writer` 带测试能力。
- 不带能力、已成行：`build_source_map`、`dispatch`、`dispatch_event_source`、`dispatch_internal`、`erase_subject`、`initialize_scheduler_only`、`maintain_entity_retention`、`read_external_blob`、`recompute_time_dependent`、`register_action`、四个 `register_*_factory`、`register_declared_computation`、`register_post_commit`、`register_transactional_audit_callback`、`resolved_handles`、`run_in_business_transaction`、`set_read_replica_driver`、`setup`、`setup_with_mode`。
- 其余不带能力、不成行：读、编解码、时钟，`load_idempotency_in_tx`（只有一条 `SELECT`，`src/storage/idempotency.mbt:158`–`:214`），登记钩子与回调的方法，`reset_scheduler`，`rerun_post_commit`、`rerun_create_mutation_side_effects`。

「没有一个既不带能力参数、又能不经声明写基础事实」有两处要写限定，否则有反例：登记的钩子会拿到内核的事务连接或 driver（开放 trait，OOS-03）；`dispatch_event_source` 的 `map_event_data` 与 `post_event_process`（OOS-01）。

## `ManagedRuntime`

返回它的公开符号只有 `new_managed_controller`（`src/pkg.generated.mbti:148`）。公开字段四个：`controller`（HX-082）、`outbox`（HX-088）、`triggers`（HX-089）、`external_processes`（HX-090）。公开方法里成行的：`close` HX-196、`dispatch` TR-004、`dispatch_internal` TR-005、`drain_due_triggers` TR-006、`new_worker` HX-091、`settle_external_process` HX-131、`setup` TR-001；其余 12 个是读与编解码。交互之内的写与由声明驱动的框架写都有，所以不能照剩下的一类归。

## 判断的计数

不计上面第一张表的 9 行。其余按「变过的话」合并：HX-186/187/189/190 一处改动一个，HX-172，HX-142，HX-205，HX-207/208 一个，HX-209，HX-121/123 一个，SC-029/030 一个，HX-117/197 一到两个，HX-082/083 一个，HX-087，HX-005，共 12 或 13 个。
