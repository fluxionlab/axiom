# 普查：内核持有、不带能力就能拿到的可变对象（第 55 圈 C 路，关联 N-195）

`src/` 等于 `8efac751`，本次没有改 `src/` 与测试。行号都取自这一版。

## 1. 名单的来历与个数

命令：`python3 positions.py src positions.tsv`，再 `python3 groups.py positions.tsv`（两份脚本与输出 `positions.tsv`、`groups.txt` 在本目录）。

- 来源是 8 个 `pkg.generated.mbti`（7 个包加根包）。带 `@kernel.Cap` 或 `@test_support.TestCap` 参数的函数不算，包外造不出这两样。
- 类型算可变：它是 `Map`、`Array`、`Ref`、`FixedArray`、`ArrayView`、`Json`，或经公开字段、枚举载荷、别名逐层展开含有它们。带 `mut` 公开字段的公开结构：**0 个**。
- 名单 **1290 处**：返回值 503，公开字段 465，枚举与错误的载荷 168，回调参数 97，trait 方法参数 39，trait 方法返回值 18。
- 分成 16 组，每处恰在一组，脚本核对合计。前 5 组（442 处）里有改了有后果的对象，见第 2、3 节；后 11 组（848 处）见第 5 节。

名单按类型得出，不含：参数方向上应用交给内核、内核随后还在读的对象（OOS-09 的异步定义即此类）；只有私有字段的类型本身（它们交出的东西由各自的方法列出）。

## 2. 改了有后果的（除 schema）

探针：`probes/zz_c55u_test.mbt.txt`，输出 `out-native.txt`、`out-js.txt`。SQLite 与 PostgreSQL、native 与 js 四种组合，结果逐行相同（排序后比较）。对照是同一段代码不改对象时的结果。

| | 从哪里拿到（同一个对象） | 改了什么 | 结果 | 影响 |
|---|---|---|---|---|
| **A1** | `ComputationContext::table_map()` | `Note` 的 `text`、`other` 两列的列名互换 | 此后 `text` 的值写进 `other` 列，调用正常返回 | 写到哪一列 |
| **A2** | 同上 | 自己目标上一个外键列的 `is_foreign_key` 改成 false | 原来拒绝的外键列写入被接受，值落库 | 一次写准不准 |
| **A3** | 同上 | 清空 `views` 与 `view_order` | 订阅这个视图的计算不再运行，派生行缺失 | 传播 |
| **A4** | `AsyncCleanupHookContext.storage.table_map`（清理回调） | `Note` 的映射换成 `Ledger` 的 | 此后 `Note` 的行写进 `Ledger` 表 | 写到哪张表 |
| **B** | `Controller::build_source_map()`；`initialize_scheduler_only().source_map` | 清空订阅表；清空 `topo_order`；把订阅全指向另一个计算 | 派生行缺失，动作的写照常提交，没有报错；第三种改法让另一个计算被唤起 | 传播 |
| **C1** | `PostCommitContext.mutations`（提交后处理器） | 清空 | 后面的副作用处理器不再运行，`after_commit` 钩子收到 0 条，`dispatch` 的返回值也是 0 条；已提交的行不变 | 提交后的传播 |
| **C2** | 业务事务里 `dispatch` 的返回值 `mutations` | 提交前清空 | 同 C1 | 提交后的传播 |
| **D** | `ConditionCheckContext.interaction_ctx.payload`（条件处理器） | 排在后面的条件处理器，在属主守卫放行之后改 payload | 守卫查的是 u1，动作改的、内核自动擦除的都是 u2；事件行记的是改后的 payload | 哪一行、准入 |

说明：

- A 的表重定向与写进未声明的表，验收者的 zs6、zs7 与各设置钩子已证实，这里不重复。只清空 `views_by_trigger_entity` 没有观察到后果。查询方法（`get_entity`、`get_relation`、`get_view`、`get_merged_*`、`resolve_merged_*`、`managed_*`）交出的是映射里的同一批对象，只收字段不够。
- B 只把次序数组与名次一起颠倒，这份 schema 上没有可见后果（两个计算互不依赖）。写集不变：属主取自私有的句柄。迁移的重算次序也读这张图（`src/migration/recompute_executor.mbt:2911`），没有试。这把 OOS-11 的「只读码」补成实测。
- C 与 OOS-20 同一族：`after_dispatch_context`、`mutations` 在提交后的各接收者与返回值之间是一个对象。`DispatchResult.data` 在业务事务里也与待提交队列共用（`src/runtime/business_transaction.mbt:562`–`:583`），没有单独试。
- D 的对象由应用造、应用交入，改它的也是应用自己登记的条件。要紧的是内核先按旧值判准入，后按新值写。

## 3. schema 一问（只报事实）

`ctx.schema()` 交出的就是 `Controller.schema` 与内核各处正在读的那一个；从同一份 schema 造的几个控制器共用它。以下都由声明了目标 `Made` 的计算 `made` 在运行中改，四种组合结果相同。

**能不能写到自己没有声明的目标**

- **能，立即**：把自己绑定的 `spec` 换成另一个绑定的 `ScopedSequence`，同一次运行里就能给那个序列的计数器加 100；那个序列下一个号从 2 变成 102。不改时拒绝。
- **不能立即，调度器重建之后能**：把自己绑定的 `target` 改成实体 `Ledger`。同一次运行、下一次 `dispatch` 都拒绝，因为属主固定在调度器的句柄上。`Controller::reset_scheduler()`（公开，不带能力）之后接受，行写进 `Ledger`。读码：登记任何计算或工厂、`build_source_map(strict=true)` 也会重建。

**能不能让内核把行写到别处**

- **换表不能**：`Note` 与 `Ledger` 的声明名互换，行仍写进原来的表。映射在造控制器时已算好。
- **但内核会做 schema 没有声明的写，或不做该做的事**：

| 改了什么 | 结果 |
|---|---|
| 给别的实体的列加 `NowMs` 默认值 | 内核给新行填上这一列 |
| 加一个指向别的实体的列的 `RecordStateMachine` 绑定 | 新行的这一列写入初始状态 |
| 给别的实体加 `retention` | 应用调 `maintain_entity_retention()` 时删掉它的行 |
| 清空 `policy_bindings` | 原来拒绝的受保护交互被放行，行写入 |
| 清空 `side_effects` | 副作用不再运行 |
| `plan.interaction_plans` 一项的 `persist_interaction_event` 改成 false | 交互照常写，不留事件行 |
| 同一项的 `execution_mode` 改成 `ReadOnlyQuery` | `dispatch` 正常返回，动作的写没有落库 |

**结论**：能。schema 对象上的改动可以绕过 D-11（属主只取自声明）与 D-12，因为「声明」本身可改；准入与传播也随之失守。与 `table_map` 不同的是，它不能把已声明实体的行改写到另一张表。
派生字段的判断（`is_derived_field`、`accepts_manual_value`）读的是私有的集合，改数组不影响。

**只读码、没有试**：自动建宿主行的键列（`GroupHost`）与外部过程的栅栏列（`ProcessFence`）也从 schema 现读（`src/runtime/write_authorization.mbt:264`、`:314`）；`interactions`、`external_processes`、`outboxes` 等其余数组；从设置钩子与 `on_registered` 改 schema。

## 4. 改法与规模

### A. `table_map`：拟定的做法走得通，已在一次性克隆里试过

做法：`ERStorage` 的字段改私有，加 `ERStorage::table_map(Self, @kernel.Cap)`；`ComputationContext::table_map` 加同样的参数。脚本 `trial-table-map.py`，结果 `trial-table-map.txt`：native 与 js 的 `moon check` 都是 0 个错误，接口文件只变这两行。测试没有跑。

| 包 | 产品代码（行 / 文件） | 测试（行 / 文件） |
|---|---|---|
| storage | 7 / 1（包内 107 处读私有字段，不动） | 36 / 12 |
| runtime | 99 / 16 | 2 / 1 |
| migration | 85 / 11 | 4 / 3 |
| computations | 60 / 11 | 10 / 3 |
| async_computations | 19 / 4 | 2 / 2 |
| 根包 | 0 | 9 / 4 |

- **能力拿得到**：这五个包与根包的 `moon.pkg` 都已引入 `internal/kernel`；测试也能取到。逐处加参数是机械改动。
- **应用一侧会失去的**：README 与 `docs/architecture` 没有用法。像应用代码的只有两处测试：`src/async_computations/async_lifecycle_test.mbt:90`（计算里问一个名字是不是关系）与 `src/facade_test.mbt:1875`（看受管索引）。两者都能改用 `EntityToTableMap::from_schema`；内核自己的那份也是用它、只由 schema 算出的（`src/storage/er_storage.mbt:49`）。
- **别的路**：没有找到。改后不带能力而能得到映射的只剩 `from_schema`，它每次新算。`ERStorage` 其余不带能力、返回容器的方法逐个看过方法体，都不交出映射里的数组：`entity_creation_order` 新排一份（`src/storage/sql_compiler.mbt:162`），`match_foreign_key_hosts` 新造条件，其余是查询结果。计算回调里不带能力的 `ctx.table_map()` 改后编译不过（`trial-table-map.txt` 末尾）。计算句柄、守卫、异步引擎、清单各有自己算的一份，都是私有字段；`RecordStateMachineHandle::from_table_map` 是收入调用方的映射，不交出。驱动上的裸 SQL 是 OOS-03。
- **一个前提**：`from_schema` 读的是可改的 schema 对象。schema 若在造控制器之前就被改过，两份映射都照改后的算；这属于 OOS-09。
- **比较过的别的做法**：把映射的各类型改成只读视图，要连同 `EntityMapping` 等 9 个公开结构一起改，规模更大，得不到更多。建议按拟定的做。

### 其余各条

| | 建议 | 规模 |
|---|---|---|
| B | `Scheduler.source_map` 改私有；`build_source_map()` 每次用 `ComputationSourceMap::build_with_schema` 新算一张交出，签名不变。应用照样能看图、能查环 | `scheduler.mbt` 1 处、`controller.mbt` 1 处；测试 1 处（`setup_hook_and_hard_delete_test.mbt:339`）。字段改私有后的编译试过，只有这一处报错；重算那一半没有试 |
| C | 给每个接收者各一份：用现成的 `detached_events` 与 `detached_json`。返回值与待提交队列也分开 | `post_commit.mbt` 3 处、`business_transaction.mbt` 1 处、`controller.mbt` 4 处；`retention.mbt` 3 处与 `compliance.mbt` 1 处同样把一个数组交给多个钩子（读码）。约 12 处。OOS-20 的提交后回调一并解决 |
| D | `dispatch` 入口复制一份 payload 与 metadata；交给条件处理器的再各给一份，内核只读自己的那份 | `controller.mbt` 与条件求值，约 3–5 处（估计）。先要定：条件处理器改 payload 是不是被允许的用法 |
| F | 各公开入口交出深拷贝，或把 `Schema` 的数组收成私有并只给读法 | 前者入口约 6 处，但计算每次取用都要拷一份；后者动 `src/core` 与约 200 处读取。没有试，属于 OOS-09 |

## 5. 没有后果的

「探针」指本目录的探针在四种组合上试过；其余只读码。

| 组 | 处数 | 理由 |
|---|---|---|
| 声明的构造与现算的名单（core） | 132 | 调用方自己造的值，或每次新算的数组 |
| 迁移处理器的参数 | 12 | `MigrationHandlerContext::new` 交出记录的副本（`src/migration/diff.mbt:650`）。**探针 zm1**：处理器改掉 `id`，批大小 1，没有漏行或重行 |
| 迁移的选项、差异、计划、清单、目录 | 163 | 新算的结果或应用自己的值；交入的处理器表在入口已拷（`src/migration/migrate.mbt:403`） |
| 驱动的行与参数 | 9 | 一条语句用完即弃 |
| 异步：任务行、出箱行、报告 | 64 | 每次从库里读；此后内核只用不可变的 id。例外见下 |
| 计算回调的参数与返回值 | 63 | 记录与事件是副本或刚读出的行；改动只影响这个计算自己的值 |
| 存储的查询、记录、结果 | 132 | 查询条件是调用方的，记录是新读出或复制的，名单与 SQL 是现算的 |
| 钩子收到的事件、目标、载荷 | 18 | `detached_events`、`owned_copy`、`detached_json`；`after_commit` 不在此列，见 C |
| 审计与 `after_dispatch` | 21 | 交出副本。**探针 zu11**：清空 `deltas` 之后，返回值与幂等重放的结果不变；清空 `AfterDispatchContext.mutations`（7 条）之后，返回值仍是 7 条，派生行、副作用与 `after_commit` 照常 |
| 句柄与目标 | 35 | 目标与 id 固定或复制，数组是副本。**探针 zu11**：清空 `resolved_handles()` 之后计算照常 |
| 读接口、动作的写结果、错误、选项 | 199 | **探针 zu11**：改动作拿到的记录（含 `id`），落库的行与派生行不变；条件处理器改 `get_locked_record(s)` 交出的那条记录的属主，后面的属主守卫仍以 403 拒绝 |

派发里点名、没有后果的：`derived_guard` 字段全私有，`co_owned_guard_columns` 交副本；`config` 只有标量；`property_types` 由控制器造时是空表；`registered_handles` 交副本。`LookupHandle` 的公开字段与 schema 共用规格，归在 schema 一组。

例外（不影响写入）：清理回调清空 `deleted_tasks`，报告里的 `removed` 会变小，因为计数在回调之后取（`src/async_computations/engine.mbt:1583`）。读码所得。

## 6. 没有查到的

- 第 3 节末尾列出的 schema 其余数组与入口；B 对迁移次序的影响；C 里 `DispatchResult.data` 与保留、擦除两处的钩子。
- OOS-20 的「Path B」没有补跑。
- 并发：应用在 `dispatch` 挂起时从别处改同一个对象，没有试。
- 应用交入、内核继续读的参数，不在这份名单里。
- `table_map` 改法只编译过，没有跑测试。
