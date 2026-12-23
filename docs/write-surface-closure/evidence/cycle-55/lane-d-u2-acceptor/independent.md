# M-04 第 (8) 步第七步：验收者的独立裁定

模型 `claude-opus-5-6`。写于读工作者的 diff 与 `evidence/cycle-55/lane-d-u2/` 之前。出发点：`508db175` 的行、设计、契约 1、附录 F，与 M4 `3292a25a` 的源码（`git rev-parse` 三棵树的 `src` 相同：`3a4f7a65`）。

**事先已知的**（不算独立得出）：账本 N-264、N-265、N-266 写着 HX-005 的读法与 vu5、vu6 的结论、「不能直接调」的改法、24 行 10 个判断；OOS-23 点名了 HX-074 的归类；`git diff --stat` 的文件名与行数；lane-b 分支上 HX-062、063、073、075、076、079、002 与 TR-071、072 的现行依据。

## 1. 上下文与事务能转交给谁（从 M4 的九份接口文件列）

| 应用手里有的 | 不带能力、收它的内建公开代码 | 由此能写什么 |
|---|---|---|
| 计算上下文 | 18 个内建 handle 与 `AsyncComputationHandle` 的 trait 方法；`build_handle`、`build_handle_from_binding` 交出的 handle | handle 自己铸造能力，可到 `ensure_group_host_by_key`（`agg_common.mbt:2268`、`:2328`）与 `set_internal_state`（`:2928`）；规则仍按上下文的属主查，建宿主行要绑定声明 `auto_create_host`，内部状态的键由属主的 id 得出 |
| 计算上下文 | `ScopedSequenceHandle::reserve_sequence_range_in_tx` | 属主绑定所声明的序列的计数器 |
| 计算上下文 | `ExternalProcessEngine::after_propagation_before_finalize`（`external_process.mbt:1112`） | 围栏列。`ComputationContext::new` 与 `with_owner_scope` 造的围栏标志为假（`protocol.mbt:277`），`advance_external_process_fence` 拒绝；只有 `for_runtime_hook`（`:243`）造的能过 |
| 计算上下文 | 另两个引擎的同一方法；三个引擎的 `on_async_scheduled` | 只记时间戳；空的 |
| 上下文与事务 | `ScheduledTriggerEngine::on_schedule_timer` | `require_own_timer` 核过属主之后写自己计时器的一行 |
| 事务 | 引擎的 `before_commit`、`claim_outbox_batch_in_tx` 等 | 框架表；事务本身能执行任意 SQL（OOS-03） |
| `ERStorage` 与 driver | TR-071 `reserve_sequence_range`；三个引擎的 `on_setup`；`MigrationSetupHook` | 声明的序列计数器；按声明建框架表与系统表 |

结论：没有一条越出声明的写；写「调不到」的话按「直接」与否都要重看。

## 2. HX-005 与 N-264 的读法

工厂交回的异步 handle 不经声明登记入口：`build_handle_from_binding`（`protocol.mbt:1909`）只比较目标（`:1927`，状态机例外 `:1930`），不查绑定是异步的。它写到哪里，逐条追：
1. 调度器取固定的 id 与目标（`PinnedHandle`）作属主；handle 经上下文与经交回的输出做的写都问规则，范围是绑定的目标。
2. 交回 `Async` 时，调度器以固定的 id 与目标通知钩子（`scheduler.mbt:1524`）；引擎按目标找自己的定义（`engine.mbt:824`），没有就什么也不做（OOS-66），有就先准入（`:835`：绑定是异步的、任务表与声明相同）再写任务表。
3. 任务的结果经 `handle_async_return` 先准入（`:1073`），属主取 schema 的 id 与目标（`:1074`）。

所以没有写到绑定没有声明的表或行。要改的是说「没有异步计算的绑定即抛错」的那句：它只对声明登记入口（`:2203`）成立。

## 3. 每一行

「照规则」指依据要写：经哪些写声明写入、属主取自哪条绑定（D-11）、P2 覆盖的请求种类、生命周期后果引附录 F 哪一行（D-19）。

| 行 | 归类 | 处置、裁定步 | 必须写到的事实 |
|---|---|---|---|
| HX-001 | 由声明驱动的框架写 | M-04 末；不再是「本项关闭（保留）」 | 公开字段交出内核的 `ERStorage`；它自己的写方法（SW-001 至 SW-044）与 HX-118、HX-119、TR-165 至 TR-168、HX-052 都带能力，HX-126 已删；不带能力的消费者里会写的是 TR-071（保留类，写声明的序列计数器），所以按契约 1 (3a) 随它归类；另有 SN-007 建表、SN-001 至 SN-006 的会话设置（OOS-14）；它不带 driver；同一上下文的 `tx` 归 HX-002 |
| HX-080、HX-081 | 由声明驱动的框架写 | M-04 末 | 同上；调用方自己构造的存储，driver 也是自己的（OOS-05） |
| HX-005 | 由声明驱动的框架写 | — | 第 2 节；`ensure_group_host_by_key` 不能直接调，经内建 handle 到得了，规则查 `auto_create_host`；生命周期后果含 `ensure_entity_row_by_key_in_tx` 一行 |
| HX-084 | 由声明驱动的框架写 | — | 字段是同一个回调；内核两处调用（`handle.mbt:345`、`engine.mbt:1278`），都先借出上下文；写经 `comp_ctx` 的写方法与交回的结果；照规则 |
| HX-052 | 内核跨包管道 | 加闸（`src/runtime/pkg.generated.mbti:240` 含 `@kernel.Cap`） | 不再引 (viii)-9、-10；调用点现为 5 处：`scoped_sequence.mbt:2348`、`:2410`、`recompute_executor.mbt:4088`，同包 `controller.mbt:1628`、`scheduler.mbt:1696`；属主不再由外面的调用方任选 |
| HX-074 | 范围外并已登记 | OOS-23，另 OOS-03 | 上下文没有属主，规则对它只许可声明的围栏；写方法直接调全部被拒；转给外部过程引擎的公开钩子能推进声明的围栏列；交回的事件再传播一次 |
| HX-077 | 范围外并已登记 | OOS-03 | 参数里有事务连接；上下文是正在运行的那条计算的，照规则 |
| HX-078 | 范围外并已登记 | OOS-03 | 参数里有 driver；经 `ERStorage` 不再到达调用方选定的写，剩声明的序列计数器（TR-071）、建表、会话设置 |
| HX-085、HX-086 | 交互之内的写 | — | 直接写 M4 事实：作用域上到达写汇点的只有 `dispatch`、`dispatch_internal`；HX-085 方法体只抛错（`business_transaction.mbt:349`），HX-086 交出同一事务的另一个作用域（`:824`） |
| HX-121、HX-123 | 由声明驱动的框架写 | — | 只改点名的句；「不能直接调」 |
| TR-150、TR-152 至 TR-157 | 由声明驱动的框架写 | — | 去掉对 (viii)-9 的依赖：五个守卫已不存在，改为 `authorize_computation_write`；其余照现行依据 |
| TR-159 | 由声明驱动的框架写 | 前提去掉 | `protocol.mbt:1356`；`RecordColumns` 问规则（`:1368`）先于写；一列一行；附录 F SW-036 或 SW-039；外键列不会被放行（规则的列取自目标，编译拒绝属性与关系同名）所以 K4 不发生；K5 可能；给 `_isDeleted_` 真值只写列（OOS-60） |
| TR-160 | 同上 | 同上 | `:1400`；SW-006，没有别的对象；列清单先复制再问 |
| TR-161 | 同上 | 同上 | `:1431`；SW-013；`expected_*` 的列名由调用方给，只作条件、不问规则 |
| TR-162 | 同上 | 同上 | `:1468`；SW-015；只改附带属性 |

TR-159 至 TR-162 读 `Properties` 目标的列清单：属主持有自己的副本，别的行「不读列清单」的话不能照抄。

## 4. (viii) 各条在 M4 上

| 条 | 成立与否 | 原因 |
|---|---|---|
| -5 | 成员仍是 3 个，位置与签名变 | `src/storage/pkg.generated.mbti:273`、`:298`，`src/runtime/pkg.generated.mbti:396`，都带能力 |
| -7 | (b) 导入一句、(c) 不成立 | 接口文件另导入 `internal/kernel`；首参之前多了 `@kernel.Cap`，(c) 的命令全是 `NO-MATCH` |
| -8 | 共用条件成立 | 三个取 id 的函数的调用方仍是那五个；两处会话设置不变 |
| -9 | 不成立 | 五个守卫在源码里 0 处 |
| -10 | 调用点数不成立 | 8 行变 6 行；行本身仍由 D-04 点名 |

引到这几条而处置不是「本项关闭」的行，用命令从起点的人口文件列：-9：TR-150、TR-152 至 TR-157、TR-159 至 TR-162、HX-052；-10：HX-052；-8：SN-001 至 SN-007；-5、-7：没有。另引 -4 的：HX-001、HX-080、HX-081（关闭·保留）、HX-002、HX-050、HX-051；引 -3 的：HX-085、HX-086、HX-058、HX-056；引 -2、-6 的 HX-042、HX-044 至 HX-049、HX-124；这几组里后面各行 lane-b 分支已改掉，只剩 HX-058。

SN-001 至 SN-006 可以不动：它们靠 -8 的共用条件，那一条在 M4 上成立；归类由 OOS-14 点名。
