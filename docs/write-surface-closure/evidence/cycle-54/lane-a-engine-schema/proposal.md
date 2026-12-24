# 引擎按控制器的 schema 写，否则不写（N-148）

A 路工作者，2026-12-23，第 54 圈。起点 `a51f414`，其中 `src/` 与 `978c3e8` 相同。

| 提交 | 内容 |
|---|---|
| `91158f6` | 红测试 |
| `f69946e` | 已锁定的测试加一行挂接（主 agent 同意） |
| `2725e66` | 修复 |
| `539c813`、`38350ea` | 三个测试各加一格：去掉核对的变体与顾问工具查出的缺口 |

台账：`docs/escaped-defects/2026-12-23-engine-writes-by-another-schema.md`。

## 1. 结论

`OutboxEngine`、`ScheduledTriggerEngine`、`ExternalProcessEngine` 据以写、据以遮掩的声明，现在就是它所挂的控制器的声明。两份不同，或者没有人核对过，都拒绝：建库、每一次提交、每一次擦除都报错，报错写明是哪一个引擎，事实表与框架表都不写。`ManagedWorker`、`drain_due_triggers`、`settle_external_process` 在认领或读取之前与手里的控制器核对。`fail_outbox` 没有控制器，只接受核对过、结论为相同的引擎。

公开接口（`.mbti`）没有变化，引擎不持有控制器，产品代码只动了 `src/async_computations`。

## 2. 「相同」的判据

两份 schema 展开写成文本，逐字相同才算相同（`engine_schema.mbt` 的 `same_declarations`）。是同一个值时直接成立，不展开。

- **行为不同的都被拒绝**：任何一处差异都算不同，不去判断哪些差异没有影响。声明的类型都是派生的 `Debug`，字段一个不少；展开的深度不设上限。
- **用过的 schema 与新编译的展开相同**：`Schema` 的缓存字段只在编译时写（`grep -rn 'derived_field' src/core src/storage`），`src/core` 的声明没有可变字段。正对照也这样跑：控制器的 schema 在前一轮已经建库、派发、重算、排空过，后一轮再与另外编译的一份比较。
- **不用 `==`**：`Json` 的 `==` 不比较数字的写法（`repr`），而出箱、触发器对小数列的条件正是按写法比较的。测试里的一格就是只差写法的两份 schema。
- **不只看是不是同一个值**：标准库写明 `physical_equal` 的结果不能作为程序语义的依据；声明相同、编译了两次的 schema 是正当用法，也应当接受。它在这里只省一次展开，结果不同也不改变结论。
- **核对之后引擎改用控制器的那一份值**。应用之后改自己手里的 schema，引擎不受影响；下一次核对也不再展开。
- **代价**：两份不是同一个值时，每次挂接展开一次。100 个实体约 0.1 秒，400 个约 0.3 至 0.5 秒（`timing.txt`）。是同一个值时测不出耗时。没有挂接过、schema 又是另外编译的引擎，直接调用 `drain_due_triggers` 或 `settle_external_process`，每次调用都要展开。

## 3. 做法

引擎原来的 `schema` 与 `table_map` 两个字段换成一个私有类型 `EngineSchema`。它有三种状态：没有核对过、相同、不同。声明只能经它的 `declared`（钩子）或 `require`（其余方法）取得，状态不是「相同」就报错。字段换了类型，原来直接读 `self.schema.outboxes` 一类的写法不再能编译，所以没有漏改的读取。

| 入口 | 做什么 |
|---|---|
| `attach` | 核对，把引擎的一个副本登记到控制器。副本只属于这个控制器，与原来的引擎共用按事务记的表。不同时也登记，由它来拒绝；若不登记，提交会成功而出箱里少了行 |
| `on_setup` | 与存储带的 schema 核对，不同则在建表之前报错 |
| `after_propagation_before_finalize`、`on_schedule_timer` | 要求已核对，并与 `ctx.schema()` 再比一次 |
| `before_commit`、`on_erase_subject` | 要求已核对，声明从这里取 |
| `drain_due_triggers`、`settle_external_process`（引擎的方法） | 与收到的控制器核对，先于认领与读取 |
| `ManagedWorker` | 构造时与它的控制器各核对一次，每次轮询之前三个引擎都要是相同的，先于回收与认领 |
| `fail_outbox` | 要求已核对，先于开事务 |

给 A2：`after_propagation_before_finalize` 与 `on_schedule_timer`（TR-036）加了核对。除 `ExternalProcessEngine` 的前一个方法原来就从引擎的声明取外部过程，其余仍不从引擎的 schema 取声明，只比较。

`on_setup` 拒绝时，控制器自己的表已经建好，没有行；引擎的表没有建。

不核对的公开方法是只收 driver、不读 schema 的：`claim_outbox_batch`、`ack_outbox`、`reclaim_expired_leases`、`replay_dead_letter`、`cleanup_*`、`find_*`、`list_*`。取声明的位置由 `schema_reads.py` 列出（`schema_reads.txt`）：修复前 10 个函数 56 处；修复后只有 `EngineSchema` 自己的三个方法读那一份。A2 的 `schema_reads.py` 只从指定的几个方法出发，也不列缓存的存储（`storage_cache`）；把它找的字段换成 `storage_cache` 在 `a51f414` 上再跑，那几行同样是 0 处，A2 的结论在那个提交上不受影响。

**在修复之后的代码上，A2 的脚本不再全是 0 处**：`TR-018`、`TR-019`（`settle_external_process`）与 `TR-036`（`on_schedule_timer`）现在读引擎的 schema，只用来与控制器的比较；`TR-028`、`TR-029` 出现的两处是按名字匹配到了同名的 `compare`，它们自己没有改。

## 4. 一个引擎先后挂到两个控制器

- **两个控制器的声明都与引擎相同**：两边都照常。
- **只有一个相同，都用 `attach`**：相同的那个照常，先后次序不影响；另一个的每次提交都被拒绝。相同一侧的 `ManagedWorker` 也照常，包括处理失败时写错误文本。应用自己拿这个引擎调 `fail_outbox` 被拒绝，因为只有 driver，看不出是哪一边的条目。
- **绕过 `attach`，把同一个引擎直接 `register_hook` 到两个控制器**：钩子不知道自己在为谁运行，所以一旦看到不同就两边都拒绝，之后不再恢复。
- **盖不住的一种**：直接登记到两个控制器，第一个建过库，第二个从没有调用过 `on_setup`，并且第二个走的是没有第一阶段的提交（保留期清理、没有计时的 `recompute_time_dependent`）。`before_commit` 只收到事务，分不出是哪个控制器。第二个只要先有过一次普通提交，就会被发现并拒绝。要关上它，需要 `src/runtime` 在登记时告诉钩子，本次没有动。

## 5. 行为变化（供升级说明用）

1. 引擎的 schema 与控制器的不同：`setup`（跳过初始化时除外）、每次提交与擦除都报 `RuntimeError::Unsupported`。以前静默地按引擎的那一份写。
2. **用 `register_hook` 直接登记引擎，而控制器没有调用它的 `on_setup`**（`SetupMode::Attach`，或 `MigrationSetupHook` 判定数据库已就绪而跳过初始化）：提交被拒绝，即使 schema 相同。改用 `attach`。
3. `fail_outbox` 只接受核对过的引擎（`attach` 过，或登记之后由 `setup` 核对过），否则报 `AsyncError::InvalidConfiguration`，条目、尝试次数与租约不变。只有 driver、没有控制器的进程，要先用同一份 schema 建一个控制器并 `attach`。
4. `ManagedWorker` 的轮询与引擎的 `drain_due_triggers`、`settle_external_process`：引擎的 schema 与控制器的不同时报 `AsyncError::InvalidConfiguration`，不认领。

声明相同、另外编译的 schema 照常可用。

## 6. 同类一次查完

`survey.py` 列出 `src/` 里留着 schema、由它做出来的东西、控制器或引擎的类型 28 个，控制器收钩子用的 trait 的全部实现，以及同时收 schema 或引擎与控制器的函数（`survey.txt`）。`EngineSchema` 是本次新加的；`Schema` 自己不挂在控制器上。其余的结论：

| 类型 | 结论 |
|---|---|
| `OutboxEngine`、`ScheduledTriggerEngine`、`ExternalProcessEngine` | 有这个缺陷，已修 |
| `ManagedWorker` | 会用没有挂接过的引擎，已修 |
| `AsyncComputationEngine`、`ControllerBoundHook` | 没有。不留 schema；`attach` 时从控制器取声明，收控制器的三个方法每次从控制器取 |
| `ManagedRuntime` | 没有。控制器与引擎由同一个 `schema` 值做出，字段在包外不能换 |
| `Controller`、`ERStorage` | 没有。控制器的存储与派生列守卫由它自己的 schema 做出 |
| 各种上下文、`BusinessTransactionScope`、`StorageTransactionScope`、`TestWriter`、`MigrationHandlerContext`、`AsyncCleanupHookContext` | 没有。留的是控制器自己，或它的存储，由内核构造 |
| `MigrationEngine`、`MigrationSetupHook` | 没有。不留 schema，每次从收到的控制器取 |
| **`CustomHandle`、`KeyedProjectionHandle`、`RealDictionaryHandle`、`RealTimeHandle`、`TransformHandle`，以及求和一类在构造时按 schema 定输出类型的内置计算** | **有同样的缺陷，本次没有修**，见第 8 节第 1 条 |

`survey.txt` 第三段的函数：

| 函数 | 结论 |
|---|---|
| 三个引擎的 `attach`、`bound_to`，`ManagedWorker::new`，引擎的 `drain_due_triggers`、`settle_external_process` | 核对的入口，见第 3 节 |
| `scheduled_trigger.mbt` 的六个私有函数（执行触发器、记失败、触发器里的传播） | 没有。声明与表的对应关系都取自 `controller`；引擎只提供时钟与按事务记的时间 |
| `builtin_computation_registry`、`register_builtin_computations` | 有，见第 8 节第 1 条。`register_builtin_computations_on_controller` 用控制器的 schema，没有 |
| `Controller::new` | 存储与守卫由收到的 schema 做出，没有；收到的登记表不核对，见第 8 节第 1 条 |
| `ComputationRegistry::resolve_schema_handles` | 没有。只由控制器用自己的 schema 调用，核对的是目标，不是 handle 里留着的声明 |

## 7. 证明

| 文件 | 内容 |
|---|---|
| `red-first.txt` | 修复前 20 个测试里 18 个红，两个正对照绿；两库，native 与 js 逐行相同；`escape-proof.sh` 两个 target 都是 `red [test-failure]`。末尾是 `539c813`、`38350ea` 加的三格，同样是红的 |
| `nearest-a51f414.txt` | 最近的四个既有测试在修复前是绿的 |
| `green.txt`、`outer.txt` | 修复后：新测试文件与 `src/async_computations` 整个包；别处用到引擎的 30 个测试文件，逐个列出；`README.mbt.md` 的 7 个测试。native 与 js |
| `variants.py`、`variants.txt` | 逐处去掉核对的变体 47 个，native 与 js 都被抓到。第一次跑漏了一个（「拒绝之后不再恢复」）；顾问工具指出还缺「与手里的控制器核对」一类，补 5 个。为这两处共加三格 |
| `attached-line.txt` | 加了一行的测试仍抓得到它原来要抓的错 |
| `registry_probe.mbt.txt`、`registry_probe.txt` | 第 8 节第 1 条的探针 |
| `timing.mbt.txt`、`timing.txt` | 核对的耗时 |

红测试先列出数据上的错，再列出没有拒绝：围栏从 3 退到 1、第一次尝试的结果被接受并写进宿主；新建一个 `Peer` 使同 id 的 `Job` 的围栏从 3 变成 1；出箱里有没人声明的条目和机密明文；触发器按另一列的时间存下；假名化报告完成而出箱里仍有持有人；错误文本里有机密明文。

`src/given_values_changed_later_test.mbt` 原先锁定。改动是「a secret taken from the list after a failure was reported is not stored」准备部分的一行 `engine.attach(ctrl)`：它从 `ctrl.schema` 建引擎却没有挂接，`fail_outbox` 现在拒绝这种用法。断言与其余各行不变。去掉它守着的那处副本，两个 target 上仍失败。实跑确认受影响的既有测试只有这一个。

没有跑 `ci.sh`，由验收者在试合并上跑。

## 8. 要主 agent 定的

1. **内置计算的登记表也有这个缺陷，在 `src/computations`**。`builtin_computation_registry(schema)` 收应用给的 schema，做出的计算按它定输出类型和表的对应关系，`Controller::new` 不核对。探针：控制器声明 `total` 两位小数，登记表用零位小数的那一份建，一笔 1.25 的明细使 `total` 存成 1.00，不报错；两库、native 与 js 相同。写的仍是这个计算自己的列。建议登记，另做一项；一种修法是登记表记下它用的 schema，由 `Controller::new` 或 `setup` 用同一个判据核对。
2. 第 4 节末尾盖不住的一种要不要关。它要动 `src/runtime`。
3. 自由函数 `drain_due_triggers(controller)` 不知道控制器上挂着被拒绝的引擎。以 `Attach` 方式启动、又用自由函数排空时，每个触发器的提交都被拒绝，尝试次数用完就进死信；报错写明引擎。默认方式启动时 `setup` 就已经失败。

## 9. 偏离

- 派发写「提交前的入口与擦除入口各查一次已核对的标记」。第一阶段与存计时器的两处也查：`ExternalProcessEngine` 的围栏是在第一阶段写的；直接登记到两个控制器的引擎，只有这两处看得到控制器的 schema。
- 派发写「一个引擎先后挂到两个控制器」由标记区分。改成每次 `attach` 登记一个副本，否则一个控制器的错误会连累另一个。
- 顾问工具：见 `retro-entry.md`。
