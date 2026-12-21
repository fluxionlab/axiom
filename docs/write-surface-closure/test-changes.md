# 允许变更清单（REQ-07）

本文件是契约 3 的允许变更清单，由删除写面的各步追加。四节：第一类（只替换数据进入方式）、第二类（以被关闭写面为被测对象）、可执行文档、新增测试文件（设计契约 3）。四节之外被改动的测试文件即失败。

- 基线：`e225a67`（本分支在 M-01 第 4 步之前的提交，产品代码与它相同，测试文件也与它相同：`git diff --stat e225a67 b62855c -- src` 为空）。下文的「基线行」指该提交上的行号。
- 单元：测试文件里一个顶层 `test` 块或一个顶层函数。人口取删除符号之后编译器的报错位置，不以检索代替。

## 第一类：只替换数据进入方式

（M-01 第 4 步没有第一类单元。）

### M-03 第 (1) 步：44 个存储写方法加闸

- **文件名单。** `git diff --name-only a54b1dd 254b1e4 -- '*_test.mbt' '*_wbtest.mbt' '*.mbt.md' ':!docs/**'`，共 59 个文件。
- **唯一的记号。** 44 个加闸方法（`population.md` 3.6 的 SW-001–SW-044）的调用处多一个 `@kernel.Cap::mint()` 实参，再经 `moon fmt`。
- **证据。** 反向替换脚本是 `evidence/cycle-25/gate/05-reverse.py`，比对输出在 `05-reverse-compare.txt`。
- **与 M-01 第二类重叠的文件。** `src/pg_retention_and_atomic_test.mbt` 同时含 M-01 的第二类单元 W2-C 和本步的一处能力实参。它反向还原后，与 `a54b1dd` 上的版本逐字节相同。

### M-03 第 (2) 步：存储访问器、两个 driver 访问器与 `with_transaction` 加闸

- **文件名单。** `git diff --name-only 808fc15 7b20b6c -- '*_test.mbt' '*_wbtest.mbt' ':!docs/**'`，共 79 个文件（可执行文档 `README.mbt.md` 见「可执行文档」一节）。
- **记号。** 只有下列几种，再经 `moon fmt`：
  - 经 `Controller` 公开字段的读 `X.storage` 改为访问器调用 `X.storage(@kernel.Cap::mint())`（访问器名 `storage`）；
  - `with_transaction(`、`.driver(`、`.read_replica_driver(` 的调用处多一个 `@kernel.Cap::mint()` 实参；
  - 基线上用根门面重导出的 3 个文件（`src/facade_test.mbt`、`src/mesh_reference_archetype_test.mbt`、`src/v2_routing_realtime_hierarchy_e2e_test.mbt`），`@axiom.with_transaction(` 改为 `@driver.with_transaction(`。
- **证据。** 反向替换脚本是 `evidence/cycle-27/gate/05-reverse.py`（设计契约 3 B 类第 1–3 条，按此顺序；访问器名是脚本里的常量），比对脚本与输出是 `05-reverse-compare.sh`、`05-reverse-compare.txt`。基线测试与可执行文档中 `.storage(` 出现 0 次，在同一输出的开头。
- **与 M-01 第二类重叠的文件。** M-01 改过的两个文件（W2-A/B、W2-C）本步也有改动；它们按上面三条还原后，与第 (1) 步提交 `254b1e4` 按第 (1) 步的规则还原的结果逐字节相同（同一输出末段）。

### M-03 第 (3) 步：三个大对象存储访问器加闸

- **文件名单。** `git diff --name-only d8989bb a23bfa2 -- '*_test.mbt' '*_wbtest.mbt' '*.mbt.md' ':!docs/**'` 中的既有文件，共 2 个：`src/runtime/v2_replica_telemetry_blob_test.mbt`（1 处）、`src/storage/v2_idempotency_and_blob_test.mbt`（2 处）。同一命令列出的另两个文件是新增的，见「新增测试文件」。
- **唯一的记号。** `.blob_store()` 的调用处多一个 `@kernel.Cap::mint()` 实参（设计契约 3 B 类第 2 条）。`ensure_blob_store` 在测试与可执行文档里没有调用；两个 `set_blob_store` 在测试与可执行文档里没有调用，删除它们不改任何测试。
- **证据。** 反向替换沿用 `evidence/cycle-27/gate/05-reverse.py`，比对输出在 `evidence/cycle-28/lane-a/05-reverse-compare.txt`。

### M-04 第 (1) 步：六个管道函数与 `Scheduler` 的两个构造函数、四个运行方法加闸

- **文件名单。** `git diff --name-only 777da16 6d24f13 -- '*_test.mbt' '*_wbtest.mbt' '*.mbt.md' ':!docs/**'`，共 7 个既有文件：`src/async_computations/async_hygiene_compat_test.mbt`（3 处）、`src/computations/computation_generative_fuzz_test.mbt`（3 处）、`src/computations/scoped_sequence_contract_test.mbt`（12 处）、`src/computations/scoped_sequence_host_boundary_test.mbt`（13 处）、`src/computations/state_machine_contract_test.mbt`（4 处）、`src/runtime/pg_transaction_protocol_test.mbt`（3 处）、`src/runtime/v2_replica_telemetry_blob_test.mbt`（1 处）。处数是该文件中 `@kernel.Cap::mint()` 在两个提交间的增量，合计 39。可执行文档与 `src/write_model_prototype/` 没有调用这 12 个符号，未改。
- **唯一的记号。** 12 个加闸符号（`Controller::run_in_retryable_framework_transaction`、`propagate_mutations_in_tx`、`propagate_mutations_with_phase1_in_tx`、`notify_before_commit_in_tx`、`claim_idempotency_in_tx`、`finish_idempotency_in_tx`，`Scheduler::new`、`new_with_schema`、`initialize_all_with_async_hooks`、`initialize_all`、`propagate_with_async_hooks`、`propagate`）的调用处多一个 `@kernel.Cap::mint()` 实参，再经 `moon fmt`（设计契约 3 B 类第 2 条）。
- **证据。** 反向替换沿用 `evidence/cycle-27/gate/05-reverse.py`；在 `6d24f13` 上的比对输出除提交号外与 `evidence/cycle-28/lane-a/05-reverse-compare.txt` 逐字节相同（`evidence/cycle-35/gates.txt`「contract 3 class B」一节）。7 个文件都在「与基线逐字节相同」的 92 个之中。

### M-04 第 (2) 步：`ComputationContext::new` 与 `ComputationContext::set_internal_state` 加闸

- **文件名单。** `git diff --name-only 902f660 f1e0dd4 -- '*_test.mbt' '*_wbtest.mbt' '*.mbt.md' ':!docs/**'`，共 11 个既有文件：`src/async_computations/async_concurrency_and_retry_test.mbt`（2 处）、`src/async_computations/scheduled_trigger_test.mbt`（3 处）、`src/computations/computations_test.mbt`（1 处）、`src/computations/scoped_sequence_contract_test.mbt`（2 处）、`src/computations/scoped_sequence_host_boundary_test.mbt`（1 处）、`src/computations/state_machine_contract_test.mbt`（2 处）、`src/computations/v2_keyed_projection_contract_test.mbt`（2 处）、`src/computations/v2_sequence_range_and_realtime_timer_test.mbt`（3 处）、`src/runtime/runtime_test.mbt`（1 处）、`src/v2_patch_and_rsm_contracts_test.mbt`（1 处）、`src/vertical_spine_e2e_test.mbt`（3 处）。处数是该文件中 `@kernel.Cap::mint()` 在两个提交间的增量，合计 21。可执行文档与 `src/write_model_prototype/` 没有调用这两个符号，未改。
- **唯一的记号。** 两个加闸符号的调用处多一个 `@kernel.Cap::mint()` 实参，再经 `moon fmt`（设计契约 3 B 类第 2 条）。
- **证据。** 反向替换沿用 `evidence/cycle-27/gate/05-reverse.py`；在 `f1e0dd4` 上自 `e225a67` 起改动或新增的文件 99 个：相同 93、与基线不同 3、新增 3（`evidence/cycle-36/gates.txt`「contract 3 class B」一节）。与 `evidence/cycle-28/lane-a/05-reverse-compare.txt` 相比只多一个相同的文件 `src/runtime/runtime_test.mbt`，它在本步第一次被改动。11 个文件都在相同的 93 个之中。
- **R-07 第一个分支。** 21 处的逐处判定在 `evidence/cycle-36/r07-branch-1.md`；触发的 1 个单元同时列在下文「第二类」的「M-04 第 (2) 步」一节，它所在文件的改动同样只有一处能力实参，反向还原后与基线逐字节相同。

## 第二类：以被关闭写面为被测对象

### M-04 第 (2) 步：R-07 第一个分支触发的单元

加闸的符号：`ComputationContext::set_internal_state`（本步，符号未删除）。按设计 R-07 第一个分支转入本类；判定见 `evidence/cycle-36/r07-branch-1.md` 第 18 行。

| 单元 | 文件 | 所在包 | 行（基线 `e225a67`） | 行（`f1e0dd4`） | 调用位置 |
|---|---|---|---|---|---|
| `run_computation_context_encapsulation_negative_suite` | `src/v2_patch_and_rsm_contracts_test.mbt` | 根包 | 1246–1564 | 1260–1579 | 第 1448 行（基线 1434），在经 `ComputationCallbacks::register_custom_handlers` 注册的 Custom 回调 `encap_prop_custom_cb` 之内，模式 `forbid_non_internal_dict` |

- **涉及该调用的断言组。** 回调以非 `__axiom_` 键 `user_namespace_key` 调用 `set_internal_state`；单元断言该模式下的派发报 `DerivedFieldWriteForbidden`（`f1e0dd4` 第 1545–1570 行的循环，基线 1530–1555），以及全部被拒的尝试之后 `user_namespace_key` 没有值（`f1e0dd4` 第 1578 行，基线 1563）。
- **本步的改动。** 只在第 1449 行加一个 `@kernel.Cap::mint()` 实参；断言未改。
- **反向还原。** 该文件按契约 3 B 类还原后与基线逐字节相同。
- **测试结果。** `ci.sh` 在 `f1e0dd4` 上通过（native、js；SQLite 与 PostgreSQL 两次运行都在该测试块内）。
- **处置。** 待独立评审（主 agent 第 36 圈的回答，出处见 `retro.md` 本圈工作者条目）。

### M-01 第 4 步：删除 `Controller` 与 `BusinessTransactionScope` 上的四个原子写方法

被删除的符号：`Controller::atomic_increment`、`Controller::atomic_compare_and_set`、`BusinessTransactionScope::atomic_increment`、`BusinessTransactionScope::atomic_compare_and_set`。

人口：在本步删除提交的父提交上只删这四个方法，`moon check --deny-warn` 在 native 与 js 上各报 10 处 `[4015]`（`evidence/cycle-5/01-compiler-population-native.txt`、`01-compiler-population-js.txt`，两份报错位置相同），落在下面 3 个单元里。3 个单元都按 R3 归第二类（这四个方法没有测试支撑入口可换，D-07）。

| 单元 | 文件 | 基线行 | 报错位置（基线行） |
|---|---|---|---|
| W2-A `run_atomic_baseline_suite` | `src/async_computations/v21_bt_hooks_and_atomic_baseline_test.mbt` | 647–1077 | 919、927、949、1026、1054 |
| W2-B `run_bt_with_savepoint_suite` | 同上 | 1080–1420 | 1241、1276、1289 |
| W2-C `run_real_dict_interop_on_driver` | `src/pg_retention_and_atomic_test.mbt` | 717–806 | 774、786 |

两个文件的全部改动都落在这三个单元的行范围内（`git diff -U0` 的每个块头都在上表行范围内）；调用它们的 `async test` 块、`build_atomic_baseline_schema` 与文件里其它单元一行未改。

#### W2-A `run_atomic_baseline_suite`

单元的第 1、2 段（基线 647–890 行）用交互内的 `ActionWriteContext` 原子写，不涉及被删符号，未改。第 3、4 段（基线 892–1076 行）用业务事务作用域上的原子写，整段移出本单元，迁入新文件 `src/async_computations/atomic_baseline_dispatch_in_business_transaction_test.mbt`（见「新增测试文件」）。没有留在本单元里迁移，是因为迁移需要新的交互声明，而本单元的 schema 由另一个顶层函数 `build_atomic_baseline_schema` 构造，改它会越出本单元。

迁入方式：每个原来的业务事务闭包，改为在同样名字、同样默认隔离级的业务事务里经 `bt.dispatch` 派发一个交互，交互的处理器用 `ActionWriteContext` 按原顺序做同样的写（同样的记录、属性、增量、期望值与 `note` 文本）。新文件的 schema 复刻了原 schema 中这两段用到的两个实体、Outbox 与两个定时触发器（名字相同），只是交互换成了复刻写序列的三个。原来写在闭包里的比较设置返回值断言，改为处理器把返回值存进一个外部数组、派发之后断言该数组。

| 组 | 基线行 | 原断言表达的行为 | 处置 | 迁入位置（新文件行） | 理由 |
|---|---|---|---|---|---|
| A1 | 892–994 | 同一事务内先原子自增 `balance`、再比较设置 `fence`（10→11，断言成功），再两次更新 `note`：第一条 Outbox 行的 `old_record` 是事务开始前的值（200、10、`bt_init`），载荷是两次原子写之后的值（275、11）；第二条 Outbox 行的 `old_record` 是第一次更新之后的值（275、11、`bt_step_1`） | 迁到交互派发 | 232–302（播种 233–254，派发 256–270，`cas_results == [true]` 在 271，Outbox 断言在 273–302） | 「原子写与其后更新在同一事务里，第一条更新事件带事务前基线」是应用经交互仍可达的行为；基线由 `ActionWriteContext` 在同一处理器内维护，断言行逐行保留 |
| A2 | 996–1007 | 账本任务的触发器代次随 `fence` 变为 11；盲任务（计划不需要完整旧记录）在原子自增 `fence`（+2）后接无关更新，触发器代次变为 12 | 迁到交互派发 | 304–315 | 同上；盲任务一侧验证原子写基线迫使完整快照、从而重新武装触发器，这一规则属于基线与触发器，不属于被删持有者 |
| A3 | 1009–1020 | 推进时钟、排空到期触发器后，盲任务的触发器为 `Fired` | 随段迁移（不涉及被删符号，是 A4、A5 的前置） | 317–328 | 与 A4、A5 同一夹具状态，一并迁移；断言行不变 |
| A4 | 1022–1048 | 比较设置失败（999→1000，断言返回 `false`）后接无关更新，不得把已触发的触发器重新置为待触发 | 迁到交互派发 | 330–354（返回值断言在 348，状态断言在 349–354） | 「失败的原子写不留基线、不重新武装」是交互内原子写仍可达的行为；新增交互 `AtomicBlindCasAndUpdate` 复刻该写序列 |
| A5 | 1050–1076 | 原子自增成功（+1）后接无关更新，必须把 `Fired` 的触发器重新置为 `Pending`，代次 13 | 迁到交互派发 | 356–380 | 同上；新增交互 `AtomicBlindIncAndUpdate` |

已有覆盖的对照：本单元第 1、2 段经 `ctrl.dispatch` 覆盖了交互内原子写的基线，但没有覆盖「在业务事务内派发」这一维，也没有覆盖 `Fired` 触发器的不重新武装与重新武装（A4、A5），所以没有以「已有等价覆盖」代替迁移。

隔离级：新文件里的三个业务事务保持默认 `ReadCommitted`。`Controller::dispatch` 对这三个交互实际采用 `ReadCommitted`（该 schema 的 `max_binding_isolation` 为 `ReadCommitted`，`evidence/cycle-5/02-dispatch-isolation-probe.txt`），所以事务内派发不比直接派发弱。

#### W2-B `run_bt_with_savepoint_suite`

改动：删除三处作用域原子写调用（外层对 `sp_a1.balance` +30；savepoint 内对 `sp_a1.fence` +9、对 `sp_a2.balance` +99）与两行只观察外层 +30 的断言；四处注释改为描述剩下的写序列。其余写入与断言不变。

依据的事实：处理器拿到的 `ActionWriteContext` 每次派发新建自己的基线表（`src/runtime/controller.mbt` 3395 行 `tx_baseline_snapshots: Map([])`），不与作用域共享；作用域上那份基线表唯一的写者就是被删的两个方法（`evidence/cycle-5/04-scope-baseline-state-without-writers.txt`）。因此「作用域基线表跨 savepoint 保存与恢复」在保留的入口下没有写者，不可达。

| 组 | 基线行 | 原断言表达的行为 | 处置 | 理由 |
|---|---|---|---|---|
| B1 | 1241–1248 的调用；断言 1394（载荷 `balance == 530`）、1402（`changed_keys` 含 `balance`） | 外层原子写在作用域上留下的基线，经过一次回滚的 savepoint 之后仍完整，被外层随后的更新带进事件 | 随写面删除：删调用与这两行断言 | 被观察的是作用域基线表本身；该表在保留入口下没有写者。交互内的原子写有自己的、随派发结束的基线表，不存在「跨 savepoint 的作用域基线」这一对应物 |
| B2 | 1276–1283 的调用；断言 1393、1395（`old_record.fence == 1`、载荷 `fence == 1`）、1404（`changed_keys` 不含 `fence`） | savepoint 内的原子写与消费基线的更新回滚之后，作用域基线恢复到 savepoint 之前，不含 `fence` | 随写面删除：删调用；断言行保留不变 | 理由同 B1。保留的断言仍然成立，现在观察的是「savepoint 内对 `sp_a1` 的更新回滚后，外层更新的旧值与载荷不含它」，属于作用域直写（M-06 处置），不再观察被删写面 |
| B3 | 1289–1296 的调用；断言 1409–1419（`sp_a2` 事件旧值与新值 `balance == 800`、`changed_keys` 只有 `note`） | savepoint 内对 `sp_a2` 的原子写回滚之后，作用域上不留「幻影基线」 | 随写面删除：删调用；断言行保留不变 | 理由同 B1。保留的断言仍然成立，现在只观察外层对 `sp_a2` 的普通更新 |

单元内其余断言（回滚的派发不进 `dispatch_results`、不跑 post-commit；回滚的作业不在库、Outbox、外部过程命令与定时触发器里；`a1_ob` 条数、`old_record.balance == 500` 与载荷 `note`，基线 1391、1392、1396 行；`a1_ev` 条数与含 `note`，1401、1403 行）不涉及被删符号，不变。

本单元的测试块名（基线 1423 行）写着「restores tx_baseline_snapshots」，按本步范围不改（它不在人口内）；与之对应的生产侧状态见工作者提案。

#### W2-C `run_real_dict_interop_on_driver`

改动：在单元自己构造的 schema 里增加两个交互 `CasGlobalSeq`、`BumpItemVersion`，注册处理器分别做 `ActionWriteContext::atomic_compare_and_set`（全局键 `global_seq`，3→10）与 `ActionWriteContext::atomic_increment`（`Item.version` +4），把返回值存进外部数组；原来的两个 `Controller` 调用改为派发这两个交互，并断言派发无错误。一处注释改为点名 `ActionWriteContext`。交互声明与处理器在当前第 731–778 行。

| 组 | 基线行 | 原断言表达的行为 | 处置 | 迁入位置（当前行） | 理由 |
|---|---|---|---|---|---|
| C1 | 772–784 | 运行时一侧对全局键的比较设置返回 `true`，存储层随后读到同一行的新值 10 | 迁到交互派发 | 817–827（返回值断言 `cas_results == [true]` 在 823） | 被断言的是「运行时的原子写与存储层、`get_global_value` 读的是同一张 `_RealDictionary_` 表的同一行」，交互内的原子写同样经这张表；返回值与读回值两条断言都保留 |
| C2 | 785–806 | 运行时一侧对记录字段原子自增返回 `Int(5)`，随后读到的值一致 | 迁到交互派发 | 828–845（返回值断言 `increment_results == [Int(5)]` 在 835） | 同上 |

### 计数与耗时（R-06 校准）

- 第二类单元 3 个；涉及被删符号的断言组 10 个（A1–A5、B1–B3、C1–C2，其中 A3 是随段迁移的前置组）。
- 处置：迁到交互派发 7 组（A1–A5、C1、C2），随写面删除 3 组（B1–B3）。留在测试支撑入口 0 组（D-07 不为原子写提供该入口）。
- 被删除的断言 2 行（B1）；被删除的测试块 0 个；测试总数相对基线只增不减（新增 1 个测试块，见下节）。
- 耗时：读三个单元与相关生产代码并逐组裁定约 25 分钟（含核对 `ActionWriteContext` 基线表是否与作用域共享），改写与运行约 20 分钟；即每组裁定约 2–3 分钟，改写另计。

## 可执行文档

设计契约 3「可执行文档」一条：对被关闭符号的调用改为语义等价的公开入口，不写铸造能力；与基线的差异只落在被改写的调用表达式所在的行，断言行不变。

### M-03 第 (2) 步

| 基线行 | 旧表达式 | 新表达式 |
|---|---|---|
| `README.mbt.md:314` | `ctrl.storage.find(db, "Asset")` | `ctrl.find_records("Asset")` |
| `README.mbt.md:322` | `ctrl.storage.find(db, "CatalogEntry")` | `ctrl.find_records("CatalogEntry")` |

- 该测试块里的 `ctrl` 由 `@axiom.Controller::new(schema, db, …)` 构造（`README.mbt.md:204`–`:206`），所以控制器持有的 driver 就是 `db`。`Controller::find_records`（`src/runtime/controller.mbt:5090`）的方法体是 `self.storage.find(self.driver, entity_name, …)`，其余参数取默认值，错误包成 `RuntimeError::Storage`。
- 编译器没有报出 README 里本步符号的其它调用。与基线的差异见 `evidence/cycle-27/gate/05-reverse-compare.txt` 的「README.mbt.md」一段，只有这两行。

## 新增测试文件

| 文件 | 服务的对象 | 内容 |
|---|---|---|
| `src/async_computations/atomic_baseline_dispatch_in_business_transaction_test.mbt` | 契约 3 的 C 类（W2-A 的 A1–A5 迁入处）；台账 `docs/escaped-defects/2026-12-20-atomic-writes-outside-interactions-skip-derived-guard.md` 与 `…-skip-downstream-propagation.md` 的删除型修复不再留下以被删写面为对象的测试 | 一个测试块，在 SQLite 与 PostgreSQL（`@driver.with_isolated_pg_db`）上各运行一次。判别对照：临时去掉 `ActionWriteContext::update_fact` 里把原子写基线并入更新事件的调用，该测试在 native 与 js 上都失败于第 277 行（`Some(275) != Some(200)`），还原后通过（`evidence/cycle-5/03-new-test-discrimination.txt`） |
| `src/storage/external_blob_read_test.mbt` | 设计 D-16「签名」第 1、2、5 条与 D-20 (ii) 的语义；台账 `docs/escaped-defects/2026-12-21-read-external-blob-by-descriptor.md`（`tier: capability`） | 一个测试块，在 SQLite 与 PostgreSQL（`@driver.with_isolated_pg_db`）上各运行一次：存储引擎自建存储、创建时自己卸载的文本列与字节列载荷，经 `ERStorage::read_external_blob` 读回的字节等于原值，也等于所持存储对同一 URI 的 `get`；存储里没有的 URI 报 `NotFound(uri)`；未绑定存储报 `NotFound` 且读取后仍未绑定；存储的 `get` 报错时包成 `Store`，错误原样带出。判别对照：读入口少返回一个字节、读取时绑定存储、把存储错误报成 `NotFound` 三个变体，各在本测试的对应断言上失败，还原后通过（`evidence/cycle-28/lane-a/03-read-entry-test-discrimination.txt`） |
| `src/runtime/external_blob_read_test.mbt` | 设计 D-16「签名」第 4、5 条与 D-20 (iii)；台账同上 | 一个测试块，在 SQLite 与 PostgreSQL 上各运行一次：控制器不传存储（由内核自建、应用不持有引用），派发的交互建行时卸载载荷，`Controller::read_external_blob` 读回的字节等于原值，也等于内核所持存储对同一 URI 的 `get`；setup 钩子参数里拿到的 `ERStorage` 读到同样的字节；存储里没有的 URI 报 `NotFound(uri)`。判别对照：同上文件中「少返回一个字节」的变体使本测试在第 124 行失败（同一证据文件） |
