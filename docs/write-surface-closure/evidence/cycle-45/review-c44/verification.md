# 复评 c44 的取数与读码

评审：Claude Opus 5.5 high，新起。读的是任务分支 `7924bea`（评审自己的工作副本 `prompt/output/lanes/review`）与 A 路分支 `37dce36`（`src/` 与 `04e0447` 相同）；A 路分支克隆在本角色暂存子目录 `c45-review/lanea`，只在克隆里插桩，不提交。

## 1. 读过的记录

- 任务文件「共享规范」「价值判断」P-1、P-4（补充结论五至八）、P-15、P-19、P-22、「模型放置」「独立评审」。
- 设计状态头、D-12、D-13、R-07、第 6 节 M-04、第 7 节。
- 账本 N-57–N-64、OOS-24、结论 c42。
- A 路分支：`evidence/cycle-43/lane-a/acceptance.md`、`evidence/cycle-42/lane-a/acceptance.md` 第 105 行、`evidence/cycle-45/lane-a/acceptance.md`、`proposal.md`「请主 agent 知悉」。
- `evidence/reserved-names/report.md`。
- `retro.md` 第 3753–3796、3883–3887、4081–4100、4169–4201、4305–4323 行。

## 2. 读码（A 路分支 `37dce36`）

| 事实 | 位置 |
|---|---|
| 任务表名取自定义的 `config`，有自定义名时原样使用 | `src/async_computations/ddl.mbt:5-21` |
| 准入的比较键是 `to_lower()` 后的字符串；「别的表」是实体表、连接表、框架表与影子前缀，不含别的任务表 | `ddl.mbt:57-110`（`other_table_names`、`collision_with_tables`） |
| 引擎内的占用检查按原字符串 | `engine.mbt:59-90`（`register` 的 `table_owners`） |
| 长度只在建表时核对（`on_setup` 一路）；准入不核对 | `ddl.mbt:234`；`git grep validate_identifier_length -- src/async_computations` 只命中 `setup_async_task_table` 一处 |
| 实体表与连接表的物理名经 `readable_physical_identifier`，超过 63 字节截断并加哈希 | `src/storage/schema_dialect.mbt:205-231`；`src/storage/table_map.mbt:2419-2451` |
| `Schema::compile` 只核对 `task_record_name` 的语法 | `src/core/schema.mbt:1887-1891` |
| D-12 的对照只查目标上有带 `async_config` 的绑定，不比较配置 | `src/runtime/protocol.mbt:1231-1242`、`:1604` |
| 迁移收集绑定的任务表名时，按原字符串去重，同名的两条绑定合成一张 | `src/migration/ddl_executor.mbt:772-787`（`collect_schema_async_task_targets` 的 `seen`） |
| 迁移的旧清单一路只在实时目录里有完全相同的名字时才执行 | `src/migration/recompute_executor.mbt` `invalidate_async_task_table_by_name_in_tx` 起首（`!catalog.tables.contains(task_table)`） |
| 任务表的 `DELETE` 只按 `host_record_id` 与 `status` 过滤，没有计算 id 一列 | `engine.mbt` 第 289、304 行附近；`ddl.mbt` 建表语句 |

## 3. 运行：钉住的试跑

- 插桩：`01-pin-instrumentation.diff`，在 `attach` 处把每个定义的 `config` 与 schema 同一目标上的异步绑定的 `async_config` 比较，打印结果。
- 命令：`moon test --target native`（`AXIOM_PG_URL` 指隔离容器 `127.0.0.1:55439`），墙钟 1 分 28 秒，880/880 通过。
- 结果：`02-pin-trial-native.txt`。比较 315 次，相等 311 次；不等 4 次，都在 `async_task_table_late_registration_test.mbt`（第 (5a) 步新加，已锁定）：绑定用默认配置（第 39 行），定义用 `DeleteOnHostDelete`（第 93 行），任务表名相同；无绑定 2 次，是 D-12 的反例 `self_chosen_async`。
- 这一次没覆盖的：晚注册之后的路径；js。

## 3b. 运行：钉住的试跑，全部有 schema 的准入点（顾问之后补做）

- 插桩：`03-pin-instrumentation-all-paths.diff`。`ControllerBoundHook` 带上 schema，在以下各点比较：`attach`、`on_setup`、三个生命周期钩子、按控制器的方法、`cleanup_async_tasks`。只取 driver 的方法没有 schema，未插桩。
- 命令同上，墙钟 1 分 23 秒，880/880 通过。
- 结果：`04-pin-trial-all-paths-native.txt`。比较 5,681 次，相等 5,628 次，不相等 53 次。
- 不相等的出处：
  - 第 (5a) 步新加、已锁定的 `async_task_table_late_registration_test.mbt`：无绑定 27 次，任务表名不同 4 次，只有别的字段不同 16 次；
  - 同样新加、已锁定的 `async_task_table_collision_test.mbt`：任务表名不同 1 次；
  - 第 (5a) 步之前的 `async_declared_target_test.mbt`：无绑定 5 次，是 D-12 的两个反例。
- 由 `04-*` 的逐行清单按 id 与任务表名归到文件，归法写在该文件末节。
- 读码补充：`collect_schema_async_task_targets` 的 `seen` 首先是为同一个计算被遍历两次而设，先经 `resolved_bindings`，再经内联计算（`ddl_executor.mbt:772-830`）。非测试 `src/` 不建视图，`git grep` 0 个文件。

## 4. 读序的两处自裁定（N-60 (6) 留给复评的一项，与第 43 圈验收记录读序第 5、6 条）

- 第 43 圈 A 路验收者对 `ad3a996` 的 `docs` 运行过一次 `git grep`，范围包含工作者新写的台账条目与 `test-changes.md`，显示的 20 行都是更早圈的证据（该记录读序第 5 条）。没有看到工作者的内容。
- C2-54 的 D1–D4 四组在读过工作者材料之后核对。`test-changes.md` 第 625 行的筛选表上 C2-54 两栏都是「是」，即反向替换后与基线逐字节相同；处置「留在测试支撑入口」由命令确立。只有 D5（夹具改为如实声明）要语义裁定，它是在读工作者材料之前裁定的。
