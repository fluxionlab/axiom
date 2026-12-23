# What the application hands over stays its own, and changes between the check and the write

```escaped-defect
issue: #23
tier: full
mechanism: admission-policy
module: runtime, computations, async_computations, migration
lanes: contract, wbtest, pg
status: closed
fix-commit: 69ce3fb
```

本条在写面关闭任务（`docs/write-surface-closure/`，下称「该任务」）M-04 第 (8) 步的裁定中查出，登记为该任务评审账本的 N-119、N-121，在该步修复。第一次修复 8e4231b 之后，验收（`docs/write-surface-closure/evidence/cycle-54/lane-a-fix-acceptor/acceptance.md`）查出还有交接没有断开（N-126 至 N-128），第二次修复 0738710。续验（同一文件的卡片 4）与复评 c54（N-134）查出机密规则的两处，第三次修复 6aadde9；填规则调用处的表时又由探针查出一处（N-138），修复 286972c。那次修复的续验又查出钩子收到的目标仍是共用的（N-147），第四次修复 69ce3fb。跟踪去向是该任务的设计与账本（价值判断 P-13），不开 issue、不在 issue 上评论。

证据目录：`docs/write-surface-closure/evidence/cycle-54/lane-a/fix/`，下面简写为 `E/`；第三次的在 `docs/write-surface-closure/evidence/cycle-54/lane-a-rework2/`，简写为 `E3/`；第四次的在 `docs/write-surface-closure/evidence/cycle-54/lane-d-target/`，简写为 `E4/`。

## Escaped defect

- 症状：
  1. 重算的计算交回一个 `RecordPatch`，在内核问过规则之后、写入之前再往这个 Map 里加列：不属于它的列被写下，加 `_isDeleted_` 则删掉宿主行。迁移成功，不报错。
  2. 应用批准了一份迁移 diff，在核对之后再往已批准的删除名单里加 id，或改状态映射：没有人批准过的行被删，状态变成没有人批准过的值。
  3. 不越过规则、但写下的不是交回时的内容：运行期的补丁，`Transform` 交回的行与连接，异步定义交回的行、连接与任务参数，钩子交回的事件。
  4. 反方向：内核把自己随后还要用的行、事件或载荷直接交给应用，应用改了它，内核接着用改后的。记录状态机的版本按被改的行递增；迁移的分批游标取自被改的行，后面的行不再回填，迁移仍报成功；outbox 的载荷与任务参数是被改过的。
  5. 第一次修复之后仍在的，都是应用传入或交回、内核在核对之后还读原件的：
     - 动作的写方法：动作在核对之后往 Map、行或条件的数组里加东西，写下了别人的列、更新或删除了条件原本找不到的行。计算的 `update_owned_entity`、`delete_owned_entity` 的条件同样。
     - 批准的 diff 除决定以外的部分：迁移记下的计划与哈希不是批准的那一份。`migrate` 自己的核对之前也有语句，在那里加进删除名单的 id 会被删；处理函数的 Map 同样可以换。
     - `fail_outbox` 的机密清单：第一条查询之后才复制，先清空它，错误文本里的机密明文落库。
     - 序列的声明：与声明的那一份比较之后仍读调用方的，改掉范围就从 1 重新发号。
     - 写下的与交出时不同：外部进程的结果（`Completed` 与 `Failed`）、`after_dispatch` 处理函数交回的嵌套 Json、`save_migration_manifest` 的内容（与同一行的哈希对不上）。
  6. 第二次修复之后仍在的，都使去掉机密的规则失效（D-19 的机密一组）：
     - `hydrate_lookups`：行读回之后，由应用的 `lookups` 数组定去掉哪些列。中途清空或换掉它，十个公开方法都把机密列的明文交给应用；动作经 `after_dispatch` 交回它，明文就进了幂等记录。
     - `Get` 查询的排序：「不得按机密向量列排距离」核对之后，执行时再读调用方的数组。中途换掉它，返回的行带着到机密向量的距离。
     - 钩子收到的事件：同一个机密也写在非机密列里时，内核按值清洗，要清的值取自事件的机密列；而那个事件数组也交给了 `before_commit` 与 `on_mutations_propagated`。钩子遮掉自己手里的机密（记日志之前合理的写法），清洗就找不到它，出箱的载荷与旧行、触发器的载荷存下明文，幂等记录有一种情形也有。机密列本身按列名去掉，不受影响。
  7. 第三次修复之后仍在的：目标是 `ComputationTarget::Properties` 时，交给 `keeps_tasks_of`、`on_sync_output_produced` 与两个 `on_async_scheduled` 的列名数组，就是调度器随后要用的那一个。一个钩子清空它，任务不入队，也不报错；换成另一个计算的列，任务进了另一个计算的队列，送达之后原来的列仍没有值；当场的输出报错，事务回滚；别的钩子收到改后的目标。当场输出一路，在两个方法里、按两种改法改，都没有写下别人的列（两库，native 与 js；归属检查用目标自己的副本，这是读码）；进了另一个队列的任务只送达过一种回调，别的写法没有试。
- 证据（测试输出）：`E/red-first.txt`、`E/red-first-given.txt`、`E3/red-first.txt`、`E3/red-first-hooks.txt`，两库、native 与 js；逐条语句之前改一次的探针，修复前后各一份：`evidence/cycle-54/lane-a/probes/given-39cf46a.txt`、`given-0145ea2.txt`（在 `docs/write-surface-closure/` 下）；机密规则的在 `evidence/cycle-54/review-c54/01-handed-over.txt`（修复前）与 `E3/rv54.txt`（修复后），钩子的在 `E3/hooks54.txt`（修复前后，SQLite）。目标的在 `E4/red-first.txt`。
- 层：内核与应用代码之间的边界，在 runtime、computations、async_computations、migration 四个包里。
- 根因：检查与使用之间输入可被调用方改动。Map、数组、Json 与记录按引用传递，交接时没有哪一方取副本，两边一直握着同一个对象；内核在检查与写入之间要等语句返回，这段时间里应用的代码可以运行。
- 最近的现有测试（路径）：`src/computation_callback_event_copy_test.mbt`（各回调收到的事件互不影响）；`src/migration/recompute_write_authorization_wbtest.mbt` 的 `a rebuilt computation returns a patch with a column its target does not have`（补丁里别人的列被拒）；`src/runtime/write_authorization_wbtest.mbt` 的 `write authorization: columns added to a request after it was authorized are not written`（计算上下文的写方法收到的 Map，正是本条的维度，但只有这一族方法，只有顶层的 Map，没有条件）。机密规则的：`src/runtime/v21_vector_and_lookup_hydration_test.mbt` 的 `v2.1 runtime vector distance…` 与 `v2.1 runtime lookup hydration…`（各上下文的脱敏，不在中途改）；`src/returned_output_changed_later_test.mbt` 的 `returned output: what the application is told of without a transaction is not what the framework goes on from`（没有事务连接的回调）。
- 逃逸证明：`E/nearest-5f3fc84.txt`，三处都是 `ESCAPE-PROOF: green`，native 与 js。机密规则的 `E3/nearest-2b6bf46.txt`（native 与 js）与 `E3/red-first-hooks.txt` 的「nearest tests there were」一段（native），同样都是绿的。目标的：`src/hook_events_changed_test.mbt` 的 `a secret a hook masks…` 与 `what a hook does to the events it was given…` 在 4d05ffc 上都是绿的，native 与 js（`E4/nearest-4d05ffc.txt`）。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：缺的维度是「交接之后再改」。已有的测试只看交接那一刻的内容，或只看一个方向、一族方法。第一次修复又缺了一次：普查只列了内核调用应用代码的位置，没有列应用调用内核的位置，台账把「计算的写方法开头取副本」写成了全部写方法。第二次修复缺的不是维度，是分法：`E/inputs.tsv` 用一行正则把读的方法都判成「只读」，没有问读回之后规则还读不读这个参数；钩子收到事务连接，就按「给副本不减少它能写的东西」整类放到范围外，没有看内核自己的清洗也读同一个数组。所以第三次改从规则出发，见下面的普查。
- 要补的覆盖（层、推导方法、目标文件）：八个文件，每格都跑两库，`Get` 的排序除外：SQLite 没有向量距离，只跑 PostgreSQL。改动由测试的驱动包装在下一条语句之前触发，不靠时序。
  - `src/migration/returned_output_changed_later_wbtest.mbt`，整事务与分批。越过规则或审批：补丁加事实列、加 `_isDeleted_`，删除名单加 id，状态映射改目标。写下的不同：补丁改值，默认值生成函数与重建处理函数改收到的行。
  - `src/returned_output_changed_later_test.mbt`。补丁（全量、增量、事件三个入口），`Transform`（数据、事件）与 `KeyedProjection` 的行与连接，异步定义的三条路（当场、`Resolved`、送达），任务参数与计划的载荷（改的是嵌套的对象与数组），钩子交回的事件；反方向的状态机宿主行、三处没有事务连接的回调。上下文写方法收到的 Map 在修复前就是绿的，作对照。
  - `src/given_values_changed_later_test.mbt`（第二次）。动作的六个写方法的列与行；条件里每一种能装数组的形状，动作与计算各两个方法；外部进程的结果，处理函数交回与直接结算、`Completed` 与 `Failed`、顶层与嵌套；`after_dispatch` 三处；序列；`fail_outbox` 的机密。
  - `src/migration/given_values_changed_later_wbtest.mbt`（第二次）。diff 的每个可变部分，改动由测试遍历整个 diff 得出并核对遍历到了哪些种类；在 `migrate` 核对之前与之后；四个处理函数的 Map；清单。
  - `src/secret_rule_changed_later_test.mbt`（第三次）。`lookups` 清空与替换各一格，经动作读到再查幂等记录；`Get` 的排序在每条语句之前各换一次，策略带不带自己的修饰各一格；`rerun_post_commit` 收到的事件，副本原有，补的是测试。
  - `src/hook_events_changed_test.mbt`（第三次）。钩子遮掉机密，两个方法各一格，查出箱、触发器与幂等记录里存下的；后一个钩子看到什么，按 `before_commit` 的六条路逐条（动作、事件源、业务事务、直写、结算、送达）；内核自己的维护另有一个测试，五条路（保留期三种、擦除、时钟）；任务参数的载荷，改的是顶层与嵌套。
  - `src/migration/setup_acceptance_given_wbtest.mbt`（第三次）。`accept_model_hashes` 交出之后再改；副本原有，补的是测试。
  - `src/hook_target_changed_test.mbt`（第四次）。在收到目标的四个方法里各改一次，清空与换成另一个计算的列。经引擎的一组，钩子登记在引擎之前与之后各一遍，看任务在哪个队列、当场的输出、送达写到哪里；两个应用钩子的一组，看计划排队、算完排队、当场输出三条路上每个钩子每次收到的目标。
- 类别普查（修复后；B）。内核调用应用代码的位置：内核调用应用代码的全部位置由 `E/boundary.py` 从接口文件与源码派生，逐条的结论在 `E/boundary.tsv`，输出在 `E/boundary.txt`。条目 194 个，其中返回值没有可改部分的 89 个，门面的重导出 30 个，其余 75 个归在 22 行里。有取副本的声明的：

  | 交接 | 取副本的声明 | 副本断到哪一层 |
  |---|---|---|
  | 计算的 `plan_incremental`、`compute_full`、`compute_incremental`、`apply_event` 的返回值 | `PinnedHandle`（调度与迁移手里的句柄都是它） | 补丁复制 Map，值不可变；载荷的 Json 逐层复制 |
  | `resolve_target_ids` 的返回值 | `resolve_target_hosts`（原有） | id 数组 |
  | `Transform` 数据与事件回调的返回值 | `require_data_fn`、`require_event_fn`（`settled_transform_rows`） | 数组、每行的 Map、连接的属性 |
  | `KeyedProjection` 回调的返回值 | `normalize_entity_outputs`、`normalize_relation_outputs`（原有） | 每行自己的 Map |
  | 异步定义交回的行、连接 | `apply_return_result_in_tx` | 数组、每行的 Map、连接的属性 |
  | 状态机补丁回调的返回值 | `RecordStateMachineHandle::apply_event`（原有，逐键放进自己的 Map） | Map |
  | 钩子交回的事件 | `run_phase1_hooks_and_propagate_once`、`propagate_mutations_with_phase1_in_tx` | `detached_event`：两份记录连同嵌套的关联记录、改动的键 |
  | 批准的迁移 diff | `MigrationEngine::migrate` 与直接调用的 `validate_approved_diff`（`MigrationDiff::handed_over`） | 整个 diff：过滤条件的 Json、各数组、决定、名单、映射 |
  | `ComputationContext` 写方法收到的 Map | 各写方法开头（原有） | Map |
  | `ActionWriteContext` 写方法收到的 Map 与行 | 各写方法开头，写规则之前 | 数组、每行的 Map |
  | 上面两种上下文按条件写的四个方法收到的 `MatchExp` | 同上（`detached_match`） | 条件树与其中的数组 |
  | 外部进程的结果 | `settle_external_process_impl`（`ExternalProcessOutcome::handed_over`），处理函数交回与直接调用都经过 | 字段的 Map，Json 逐层 |
  | `after_dispatch` 处理函数交回的 Map | 三处调用（只读的查询、交互、事件源） | 顶层的键（原有），Json 逐层 |
  | 迁移的处理函数 | `MigrationEngine::migrate` | 四个 Map |
  | 序列的声明 | `allocate_steps_in_tx_for_spec`：比较之后只读声明的那一份 | 不复制 |
  | `fail_outbox` 的机密清单 | 函数开头 | 数组 |
  | 迁移清单 | `save_migration_manifest`：第一条语句之前序列化 | 字符串 |
  | 交给状态机补丁回调的宿主行 | `RecordStateMachineHandle::apply_event` | `Record::clone`，逐层 |
  | 交给迁移处理函数与默认值生成函数的行 | `MigrationHandlerContext::new`、`resolve_default_backfill_value` | `Record::clone`，逐层 |
  | 交给 `after_propagation_before_finalize` 与 `after_dispatch` 处理函数的事件 | `run_phase1_hooks_and_propagate_once`、`propagate_mutations_with_phase1_in_tx`、两处构造 `AfterDispatchContext` 的声明 | `detached_event` |
  | 交给 `RuntimeHook::on_async_scheduled` 的载荷 | `apply_computation_output`、`Scheduler::propagate_with_async_hooks` | Json 逐层 |
  | 交给 `RuntimeHook::before_commit` 的事件 | `Controller::notify_before_commit_in_tx`：唯一调用这个方法的地方，原来直接调用钩子的 16 处都改经它 | 每个钩子各得一份 `detached_events` |
  | 交给 `AsyncTaskLifecycleHook::on_mutations_propagated` 的事件 | `Scheduler::propagate_with_async_hooks` | 每个钩子各得一份 `detached_events` |
  | 交给 `AsyncTaskLifecycleHook::on_async_scheduled` 的载荷 | `notify_async_scheduled` | 每个钩子各得一份，Json 逐层 |
  | 交给 `keeps_tasks_of`、`on_sync_output_produced` 与 `AsyncTaskLifecycleHook::on_async_scheduled` 的目标 | `require_one_task_keeper`、`notify_sync_output_produced`、`notify_async_scheduled` | 每个钩子各得一份 `owned_copy`：列名的数组 |
  | 交给 `RuntimeHook::on_async_scheduled` 的目标 | `apply_computation_output`、`Scheduler::propagate_with_async_hooks` | 同上 |
  | `hydrate_lookups` 收到的 `lookups` | `ReadExecutor::hydrate_lookups`，十个公开方法都到这里 | 数组；规则读的两个字段是 `String` |
  | `Get` 查询的排序 | `Controller::execute_get_query_with_audit_ids`，合并策略与调用方的修饰之后、核对之前 | 数组；`OrderBy` 的字段都不能就地改，规则读的列名是 `String` |
  | 建库接受的哈希 | `resolve_setup_acceptance`（原有） | 数组 |

  可变的值类型是 `Map`、`Array`、`Json`（对象与数组）与 `Record`。`SqlValue` 的每个变体（含 `Bytes`）与 `String` 不可变，所以值为 `SqlValue` 的 Map 复制一层就断开。

  应用调用内核的位置（第二次补的一类）由 `E/inputs.py` 从接口文件派生：公开函数里每个带可改部分的参数各有结论，写在 `E/inputs.tsv`，输出在 `E/inputs.txt`；结论是「副本」的行写明声明里必须有的文本，去掉副本脚本就报错。条目与各结论的条数在输出的末尾。派生漏掉 `build_computation_handle` 与 `build_computation_handle_from_binding`：它们返回 trait 对象，脚本不认作会留下参数的类型；与已列出的 `*Handle::new` 同类，结论同为「声明」（OOS-09）。

  前两张清单从边界出发，问「交接的东西断开没有」；判据由第三张给出，从规则出发：`E/rule-sites.tsv` 列出五组规则（写归声明所有的、派生列守卫、迁移审批、序列、机密）的每一个调用处 135 行，由 `evidence/cycle-54/review-c54/rule_sites.py`（54a08ae）给出，逐行写明规则读的值从哪里来，凡「副本」都写声明与锁定的测试；私有函数写它每一个调用方的来源。机密一组另从源头反查补两行（`E3/secret_readers.py`、`E3/secret-readers.txt`）。钩子的一处就是填这张表时查出的：出箱与触发器引擎读的事件是内核自造的，但也交给过钩子，读码以为不影响清洗，写了探针才看到明文。

  没有修的：
  - `BusinessTransactionScope` 的五个写方法（与 `delete_fact` 的条件）和 `StorageTransactionScope` 的两个：规则之后仍读调用方的值，能写下没有核对过的列。由该任务的 M-06 删除这七个方法来关闭（N-126），在那之前缺陷还在。
  - 派发时调用方的 `payload` 与 `metadata`：条件与策略放行之后再改，动作读到的是改后的；`payload` 里的机密，清单在派发的第一行收集，之后才改的值不在清单里，会以明文进幂等记录（OOS-38、N-129）。
  - `claim_outbox_batch` 的 `topics`：开事务之前改，领取改后的主题。只影响这次选中哪些行，存下的各份一致。
- 修在哪里：比较过三处。在迁移的写函数开头取副本，只管住那个函数之内，从收到到写入之间的审批核对仍读原来的 Map。在迁移收到输出的那一处取，管住迁移，管不住运行时。在 `PinnedHandle` 取，调度与迁移都经过它，返回与复制之间没有语句，以后新增的写入路径也不必再取。第二次：条件在上下文的写方法里取，不在存储的 `update_in_tx`、`delete_in_tx` 里取——那里只有两处，但在写规则之后，规则与写会读到不同的条件。diff 在 `migrate` 入口整份复制，不只复制决定再改用批准时的哈希：前者一处盖住计划、名单与哈希，哈希的算法与接口都不变。第三次：`lookups` 在 `ReadExecutor::hydrate_lookups` 取，不在十个公开方法里各取一次。钩子的事件在交出去的地方取，不在出箱与触发器两个引擎里另收一份机密：后者只补住这两个读者，下一个读事件数组的地方还会漏；`before_commit` 收成一处调用，以后新增的路径不必再记得取。第四次：目标在每次交给钩子的地方取，不在调度器取得目标时取一次：后者断开了内核，断不开钩子与钩子。
- red-first 证明（修复后；命令与结果）：测试先提交（1f9de22、6ca2239、d71df8b、5a7bf2a）；39cf46a 在修复之后补一格（结算一路的钩子事件），是去掉副本的变体查出的缺口，在 5f3fc84 上同样是红的。`bash scripts/escape-proof.sh [--target js] src 5f3fc84 'returned*'` 与 `… src/migration 5f3fc84 …` 逐个测试，都是 `ESCAPE-PROOF: red [test-failure]`（`E/red-first.txt`）。修复后两个文件 native 与 js 全绿（`E/green.txt`），`ci.sh` 通过（`E/ci.txt`）。逐个去掉副本的变体 32 个，都被抓到（`E/variants.txt`）。第二次：测试 aa457b1、ee15767 先提交；0145ea2、a71651b 在修复之后加了几种嵌套，后一处是去掉副本的变体查出的缺口；十二个测试在 39cf46a 上逐个都是 `ESCAPE-PROOF: red [test-failure]`，native 与 js（`E/red-first-given.txt`）；变体 66 个（其中 7 个是第一次的）都被抓到（`E/variants-given.txt`）；`ci.sh` 通过（`E/ci-given.txt`）。第三次：测试 31d75e2、b048bed 先提交，修复 6aadde9、286972c；978c3e8 在修复之后补了维护的五条路；六个测试在各自修复之前的树（2b6bf46、0e555f9）上逐个都是 `ESCAPE-PROOF: red [test-failure]`，native 与 js（`E3/red-first.txt`、`E3/red-first-hooks.txt`）；去掉副本的变体 24 个（其中 9 个试的是某条路不经 `notify_before_commit_in_tx` 而自己调用钩子）都被抓到（`E3/variants.txt`、`E3/variants-hooks.txt`、`E3/variants-new.txt`）；`ci.sh` 通过（`E3/ci.txt`）。第四次：测试 4d05ffc 先提交，修复 69ce3fb；两个测试在 4d05ffc 上都是红的，native 与 js（`E4/red-first.txt`）；交出目标的位置由 `E4/handed_targets.py` 从接口文件与源码列出，六处里五处给副本，`should_skip_setup_init` 只对没有数组的目标调用（`E4/handed-targets.txt`）；五处副本逐个去掉、逐个改成几个钩子共用一份的变体共 10 个，都被抓到（`E4/variants/results.txt`）。
- 最小 schema 复现（下游报告时必填）：不适用（该任务的裁定查出）。
- 依赖缺陷（仅 C2）：不适用。
