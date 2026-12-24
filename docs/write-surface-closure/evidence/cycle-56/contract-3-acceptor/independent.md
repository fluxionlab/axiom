# 契约 3 的 B、C 两类：验收者的独立判断（读提案与脚本之前）

比较的是 `e225a67` 与 `47335993`。写下本文件时没有打开过 `evidence/cycle-56/contract-3/` 的任何文件，也没有看过 `test-changes.md` 在本步的改动。
要说明的一处：为取单元名单读了 `test-changes.md` 在 `8326c330` 上的内容，检索 C2 行时，约三分之二的单元连同已接受的处置各带出一行。那些行的处置因此不算独立；下文第 3 节只列不受影响的单元，或只凭基线原文就能定的。

## 1. 做法

- `run.py`（用 `canon.py`）：自己写的比较，不按文本，按记号。每个顶层单元切成记号，去掉空白与尾逗号；在新的一侧去掉 `@kernel.Cap::mint()`、`.storage(…)` 与 `.table_map(…)` 的能力实参、`.test_writer(@test_support.TestCap::mint())`，再逐单元比。其它记号（状态键、计时器、`ManagedRuntime` 的 `.controller`、`@driver.with_transaction`、去掉的载荷）一概不还原，留着读。
- 结果：基线上已有的 146 个文件里 83 个相同，63 个有差异，178 个单元。全部读过。README 的差异另读全文。
- `count.py`：数测试块。

## 2. 断言变了的地方

「弱」指原来会失败的错误现在不会失败。

| 处 | 变化 | 判断 |
|---|---|---|
| 状态键字面改 `internal_state_key(…)`（均值、实时、状态机、变换、布尔计数、极值、求和、投影、序列） | 键的写法换了，期望值不变 | 不弱。键由同一个函数算出，读不到就是 `None`，与期望值不等；期望 `None` 的几处（重试审计、迁移清缓存）在同一单元里都有同一函数算出的键读到值的对照 |
| `runtime_test.mbt` `plan_incremental 4 branches …` 的三处计数 | 由「任何计算写下的模拟键」变为「`global:post_metric` 写下的模拟键」 | 不弱。原来断言的是：调度的钩子在事务里写下一行（1）、第二次再一行（2）、`before_commit` 失败后那一行回滚（仍是 2）。三样都还在，前两样是正的计数，查不到行就失败。schema 里只有这一个计算，钩子只在被调度时写；`events_log` 另断言恰调度一次、归 `global:post_metric`。范围在字面上窄了：若内核把同一次写多记一份到别的属主名下，原来数得到，现在数不到。基线与现在都没有这样的写法 |
| `scheduled_trigger_test.mbt` 三处 `__axiom_st_prog__` 改查表 | 由读键变为查行 | 不弱。基线上产品代码已不写这个键，两边断言的都是「没有旧版本的那一行」；现在连值为 `Null` 的行也算有 |
| `async_hygiene_compat_test.mbt` 两处、`runtime_test.mbt` 的 `topo_order_ids`、`v2_properties_and_routing_test.mbt` 的 `handles[0].id()` | 期望的 id 改为 schema 声明的 id | 是行为的决定，不是换进入方式。末一处原来借 id 认出直接登记的 handle；优先关系仍由同一单元的 `Lookup` 工厂调用 0 次、`handles.length()` 为 6 两条断言 |
| `setup_hook_and_hard_delete_test.mbt` | `sched.source_map.node_count()` 改为 `build_source_map().node_count()` | 不弱。`build_source_map` 取的就是重建之后的调度器的 `handles`（`src/runtime/controller.mbt` `build_source_map`） |
| `scoped_sequence_host_boundary_test.mbt` | 查全部 `__axiom_%`，另要求至少一条计数器 | 变强 |
| `v2_sequence_range_and_realtime_timer_test.mbt` A 段 | 空范围序列的预留（两次成功、四个坏范围键被拒）换成「没有声明的序列不给号、不留计数器」 | 原行为已被取消：空范围在基线上就不能声明（`src/core/schema.mbt` `ScopedSequence requires a non-empty scope`），只能靠手写的 spec 走到；现在没有声明的序列一律拒绝。范围对象各字段在后面各段仍有断言。要有登记写明 |
| 同一文件的计时器请求 | 期望值由 `ComputationTimer` 算出触发键，其余字段逐一在 | 不弱 |
| `v2_runtime_contracts_test.mbt` 计时器 | 请求的 `record_name`、`record_id` 由应用自报的 `Job` 与行 id 改为属主的 `latest_job_fence`、`__global__` | 行为的决定，要有登记 |
| 同一单元与 `facade_test.mbt` 的 PII 钩子 | 由直接调通知函数改为 `erase_subject`，断言 `hook_rows_erased` 与调用次数 | 不弱，走的是应用可达的路 |
| `v2_patch_and_rsm_contracts_test.mbt` `forbid_non_internal_dict` | 由 `set_internal_state` 写非内部键改为 `set_owned_global_value` 写没有归属的键 | 不弱。前者的键参数已换成类型，写不出这种键；计算仍不能改应用的字典 |
| 并发三处的等待 | 限次空转后断言，改为等到为止、等不到就报错 | 不弱，去掉了忙机器上的误报 |
| `v2_properties_and_routing_test.mbt` C2-54 的声明 | `_isDeleted_` 要声明 | 断言没有变 |
| `managed_effects_generative_fuzz_test.mbt`、`external_process_test.mbt` | 状态机的列写进 `owned_properties`，写移进 handle | 断言没有变 |
| README | 同一自然键写两次：由「两次返回同一个 id」改为「只有一行，它的 id 是第一次的」；末例 `rec_1` 改 `rec_3` | 前者不弱，多断言了行数；后者因事件行占了两个号 |

## 3. 从基线原文定的处置

| 单元 | 基线原文断言的 | 我的处置 |
|---|---|---|
| `run_atomic_baseline_suite` 第 3、4 段 | 业务事务里原子写之后接更新：发件箱旧值取原子写之前的行、第二次更新取第一次之后的行；失败的比较交换不使已触发的计时器复活，成功的递增使它复活 | 迁到交互派发；要在新文件里逐条找到 |
| `run_bt_with_savepoint_suite` | 保存点回滚丢掉写、派发与通知；另有「保存点之前的原子写的基线照原样恢复」 | 前者迁到交互派发；后者随写面删除：基线快照现在属于一次派发，跨派发没有要恢复的 |
| 同单元 `balance` 530、`changed_keys` 含 `balance` | 上面那个原子写的结果 | 随写面删除 |
| `run_bt_direct_hooks_suite` 的 `after_commit` 以业务事务名为 op id | 直写的事件以业务事务名报出 | 随写面删除；派发的事件以各自的 `event_id` 报出，现已断言 |
| `itrsw_run` 的 `WaDoc` 两组、同文件的 `scope.create_relation` | 存储事务与审计回调建的行也物化初始状态 | 前两组随写面删除；末一组迁到交互派发 |
| `nmd_business_tx_run`、`nmd_storage_tx_run`、`nmd_audit_run`（6 个测试块） | 三个写面上的时钟读数 | 随写面删除，净减 6 |
| `nmd_tx_computation_run`、`nmd_tx_audit_run`、`nmd_phase1_run` | 事务里计算建的行、派发建的行、第一阶段一波建的行各用哪个读数 | 迁到交互派发，读数改为各派发自己的；存储事务与审计两组随写面删除 |
| `async_hook_test.mbt` | 没有计算时钩子照样收到事件：直写、存储事务、业务事务、保留期 | 存储事务一条换成单独的派发；业务事务一条原来没有断言，现在有 |
| `run_q02_c3_r4_suite` | 业务事务的边界错误六种、写与派发同成败 | `DispatchInNonBtTransaction`、`NestedStorageTransaction` 随写面删除（错误码已不在 `src/`）；计数 3、6、9 改 2、4、7 是少了两行直写的种子 |
| `run_tx_audit_single_dispatch_suite`、`run_tx_audit_business_tx_suite` | 审计回调能在同一事务里写行，回滚时一起撤 | 写行的四条随写面删除；业务写随回调失败回滚仍有断言；回调在事务之内读，新加了断言 |
| `run_facade_mw_audit_e2e`、`run_perceus_managed_worker_iteration` | 审计回调写的一行 | 随写面删除；后者改为断言回调收到的内容，更强 |
| `run_ep_coownership_guard_matrix` 第 5 条 | 业务事务里的裸写被守卫拒绝 | 迁到交互派发 |
| 同单元三条 `Controller` 裸写 | 裸写被守卫拒绝 | 留在测试支撑入口；应用可达的一面由同单元第 6 条的公开交互断言 |
| `run_merged_ep_member_rsm_version_guard_case` | 同上，合并实体的成员 | 留在测试支撑入口；应用一面由同单元 `caught_public` 断言 |
| `verify_d1_downstream_freeze_suite` 第 6 条 | 业务事务里写关系的派生列被拒，写普通列生效 | 迁到交互派发 |
| `Controller::maintain_entity_retention …`（名字含 direct DELETE） | 保留期的删除怎样发 SQL | 被测对象不是直写，写入是播种：留在测试支撑入口 |
| `registered_taboo_cells` 的一格 | 两条转移同时命中时报「ambiguous」 | 留在测试支撑入口；被测的是状态机 |
| `nmd_controller_run` | 每次写入各读一次时钟，一批一个读数 | 留在测试支撑入口；交互一侧由 `nmd_handler_run` 断言 |
| `top-level @axiom facade … degradation helpers …` | 不支持的索引方法被跳过，跳过之后仍能写行 | 留在测试支撑入口 |
| `run_real_dict_interop_on_driver` | 原子写与普通写落在同一张字典表与同一行 | 迁到交互派发 |

## 4. 计数

基线 839 个测试块，现在 1373：既有文件里 `now_ms_default_insert_paths_test.mbt` 36 减到 30，`external_process_coownership_and_settle_match_test.mbt` 3 增到 4，其余文件只有改名（6 对）；新增文件 106 个，539 块。没有删去的文件。净减的 6 块就是第 3 节的三个写面。

## 5. 拿着去对照提案的问题

1. 空范围序列、计时器的 `record_name`、三处 id、`_isDeleted_` 的声明，各有没有登记与出处。
2. 命令里反向替换的记号有没有把上表里「行为的决定」一起还原掉，从而看不见。
3. 106 个新文件是不是逐个登记。
