# 第 45 圈 A 路验收者 · 独立判断（M-04 第 (5a) 步返工的续验）

第 45 圈 A 路验收者，Claude Opus 5.5（新起）。本文件在读工作者材料之前写成并单独提交。

## 读入

**提交号**（取自派发说明，另用 `git log --format='%h %p %ci %s'` 与逐个提交的 `git diff --name-only` 核对）：
- 上一圈验收结束：`a1da827`；返工起点：`2bd8f36`（`src/` 与 `40ff5e7` 相同，`git diff --name-only 40ff5e7 2bd8f36 -- src` 为空）。
- 改 `src/` 的返工提交：`d8dd70e`、`6306473`（红测试）、`e86b4ba`（修复）、`558037e`（红测试）、`e550800`（修复）、`04e0447`（补测试）。
- 提案提交 `P` = `236f925`，只改 `proposal.md` 与 `retro-entry.md`；`P^` = `b46611a`。分支顶端 `0054564` 是主 agent 的合并提交，`src/` 与 `04e0447` 相同。
- 核验在本角色暂存子目录里 `0054564` 的干净克隆（`repo`，跑 `ci.sh` 与门禁）和另一个干净克隆（`probe`，`04e0447`，跑探针、红转绿与变体）上做。

**判据来源。** 本路 `evidence/cycle-43/lane-a/acceptance.md`（上一圈本路验收结论）的卡片 1、「已核验并锁定保留的条目」、「不阻塞的记录」第 3 条的口径、「下一步要达成的结果」第 1–4 条、预期三条与「门禁」；设计状态头 `next-step`；账本 N-60 (2)、N-61 (1)(2)(3)、N-62 (2)。

**本文件提交之前没有打开：** `proposal.md`（含 `b46611a` 树上的初稿）、`retro-entry.md`、工作者证据目录里的文件（只看到逐个提交 `--name-only` 列出的文件名）、提交正文、`docs/escaped-defects/` A1 条目本步的改动、`test-changes.md` 与 `population-additions.md` 本步的改动。直接读了的：返工的 `src/` 差异与三个新测试文件（核验对象）。`git diff --stat 2bd8f36 04e0447 -- src` 运行过一次；`gates.sh` 内部的 `--stat` 照旧。对 `2bd8f36`（返工之前）的 `population.md`、`population-additions.md` 运行过一次 `git grep`，查被删的公开 `impl` 是不是人口行。

## 本步判据（先于读提案写下）

1. 引擎对任务表执行的每一条语句都不落在实体表、关系连接表或框架表上；维度：注册时机（`attach` 前、`attach` 与 `setup` 之间、`setup` 之后）、`setup` 模式（完整、`setup_with_mode(Attach)`、`SetupAcceptanceHook` 答 `SkipInit` / `Handled`）、定义 id 与控制器计算 id 相同或不同、登记方式、两库。撞名时不执行以该任务表名为对象的 DDL 或 DML（上一圈的取舍口径）。
2. 先红后绿：卡片 1 的三种时序在 `40ff5e7` 上 `red [test-failure]`，返工上 `green`，两库；有不撞名的正对照。
3. 普查从「谁执行对任务表的语句」出发列全，含三个生命周期钩子方法与只取 driver 的三个方法（N-60 (2)：在不变量之内，一处权威）。
4. N-61 (1)：迁移按上一份清单记下的任务表名执行的语句（(e1)(e2)）同样不落在新 schema 的别的表上，经迁移入口有红测试（N-62 (2)）。
5. N-61 (2)：引擎不再能被裸登记为别的控制器的钩子；每个钩子按它所属控制器的表核对。
6. N-61 (3)：只取 driver 的方法经同一条准入规则；调用方传入引擎从未绑定过的库的 driver 这一余下情形，是否阻塞由验收者判。
7. 公开接口少一行时按契约 1 B (5) 处理人口文件。
8. 「已核验并锁定保留的条目」不改；「不得退化」各条成立。

## 逐条结果

### 1. 不变量与维度（探针，`acc45_probes_test.mbt.txt`，`run-probes.sh`）

在 `04e0447` 上（`probes-04e0447.txt`）：
- P3（`setup` 之后注册，经钩子 `on_mutations_propagated`）：SQLite、PostgreSQL 都报 `Unsupported("async task table 'Tk' of computation 'late' is also the physical name of the table of entity 'Tk'")`，`Tk` 三行都在。
- P6（`attach` 与 `setup_with_mode(Attach)` 之间注册）：两库同上。
- P7（`setup` 之后注册、id 等于同步计算 `hst_count`，经 `on_sync_output_produced`）：两库同上，报错在建 `Hst` 那次写。
- 三者的默认任务表名对照：报 `no such table: _AsyncTask_…`（准入通过、语句落在自己的任务表名上），`Tk` 三行都在。
- 在 `40ff5e7` 上（`probes-40ff5e7.txt`）：P3、P6、P7 两库都是 `[after] Tk rows: 1 ["t2/done"]`，与第 43 圈相同。

`SetupAcceptanceHook` 答 `SkipInit` / `Handled` 与经 `on_async_scheduled` 的一路，本角色没有另写探针：工作者 `src/async_task_table_late_registration_test.mbt` 的 `ltr_paths` 七条路径含这三条（`ltr_run` 第 276–302 行），断言两库都是 `refused` 且三行都在，本角色读了这段测试代码并看到它在 `40ff5e7` 上失败、在返工上通过（第 2 条）。变体 M3（去掉 `on_async_scheduled` 的准入）被它抓到（第 7 条）。

### 2. 先红后绿（`escape-*.txt`、`green-*.txt`）

- `escape-proof.sh src 40ff5e7 'async task table late registration*'`：native、js 都是 8 测 5 败，`red [test-failure]`；失败的断言是 `"accepted" → "refused"`、`[("t2","done")] → 三行`。在 `04e0447` 上两个目标 8/8。
- `escape-proof.sh src/migration 40ff5e7 'async task table retired name*'`：native、js 都是 3 测 2 败，`red [test-failure]`；`04e0447` 上 3/3。
- 正对照：两组里各有 `control` 测试，在两边都通过。

### 3. 普查：对任务表执行语句的全部位置（`census-statements-04e0447.txt`）

命令按「`quote_identifier` 作用于任务表名」与「语句辅助函数的调用点」检索 `async_computations`、`migration` 的非测试文件，得 29 个位置。逐条写它经哪一处准入：

| 位置 | 语句 | 准入 |
|---|---|---|
| `ControllerBoundHook::on_setup` → `setup_async_task_table` | 建表、建索引 | 先对全部定义 `admit_for_hook(entry, hook.tables)`，再建 |
| `ControllerBoundHook::on_sync_output_produced` → `invalidate_unapplied_in_tx` | `DELETE` | `admit_for_hook` |
| `ControllerBoundHook::on_async_scheduled` → `insert_pending_task_in_tx` | `INSERT`、查询 | `admit_for_hook` |
| `ControllerBoundHook::on_mutations_propagated` → `detach_host_tasks_on_delete_in_tx` | `DELETE`、`UPDATE` | 同一宿主的全部定义先 `admit_for_hook`，再执行 |
| `list_tasks`、`find_task`、`complete_task_as_worker` | `SELECT`、`UPDATE` | `admitted_entry(id, bound_tables())`：引擎经 `attach` 绑定过的全部控制器的表；从未 `attach` 时一律拒绝 |
| `invalidate_unapplied_tasks` | `DELETE` | `admitted_entry(id, Some(controller_tables(controller)))` |
| `handle_async_return`（含 4 处 `mark_task_status_in_tx`） | `SELECT`、`UPDATE` | 同上，在开事务之前 |
| `cleanup_async_tasks` → `cleanup_single_task_table_in_tx` | `DELETE` 等 | `admit_all(Some(controller_tables(controller)))` |
| 迁移 `compile_migration_async_task_table_ddl`（经 `apply_pre_recompute_ddl_*`） | 建表 | 只在 `migrate` 校验之后与 `simulate_cascade_deletion_scope_inner`（接收已规划的 `schema_plan`）里到达；`migrate` 入口 `require_distinct_async_task_tables(schema)`，规划 `plan_migration_schema` 再查一次 |
| 迁移 `invalidate_retired_async_task_tables_in_tx`、`invalidate_async_tasks_for_target_in_tx` → `invalidate_async_task_table_by_name_in_tx` | `DELETE` | 两个名字来源：新 schema 声明的名字与上一份清单记下的名字，都在 `plan_migration_schema` 开头经 `require_distinct_async_task_tables(next_schema, previous=…)` 对新 schema 的表核对；`generate_migration_diff`、`validate_approved_diff` 都先调它，`migrate` 经 `validate_approved_diff`，`ManifestWritten` 续跑一路不执行任务表语句 |
| 迁移 `setup`、`create_migration_baseline` | 建表 | 入口 `require_distinct_async_task_tables(controller.schema)`（上一圈已锁定） |

`should_skip_setup_init`、`task_table_name`、`registered_computation_ids` 不执行语句。异步引擎一侧全部语句位置的准入都落在同一个函数 `admission_refusal`（`engine.mbt:160`），差别只在传入哪个库的表；这符合 N-60 (2)「一处权威」的要求。迁移一侧的规则是 `task_table_collision`，与异步引擎的比较规则同源（`collision_with_tables`）。

### 4. 钩子按控制器绑定（N-61 (2)）

- `AsyncComputationEngine` 不再公开实现 `AsyncTaskLifecycleHook`：`.mbti` 少一行 `pub impl @runtime.AsyncTaskLifecycleHook for AsyncComputationEngine`；`attach` 为每个控制器登记包内私有的 `ControllerBoundHook`，带该控制器的表。
- 模块之外的编译探针 `acc45_compile_probe_test.mbt.txt`（`ctrl.register_async_hook(eng)`）：`40ff5e7` 上编译并通过；`04e0447` 上编译失败，错误 `[4018] … AsyncComputationEngine does not implement trait …AsyncTaskLifecycleHook`（`compile-probe-*.txt`）。
- P8（一台引擎先 `attach` 到库 B（有实体 `Tk`）、再 `attach` 到库 A（无 `Tk`），之后注册任务表 `Tk` 的定义）：B 里删宿主被拒，`Tk` 三行都在；A 里删宿主被接受，A 的任务表 `Tk` 中该宿主的 pending 行被删掉（1 → 0）。两库相同。`40ff5e7` 上 B 的 `Tk` 只剩 `t2/done`。
- 引擎与适配器之间无环：`ControllerBoundHook` 持有引擎与一份表名 `Map`，引擎不持有控制器（AGENTS.md 第 4 条）。

### 5. 迁移按上一份清单的任务表名（N-61 (1)）

- P10b（v1：`Shd` 上异步绑定、任务表 `Tk`，install 后在 `Tk` 放 pending、done、success 三行；v2：去掉该绑定、新增实体 `Tk`）：`40ff5e7` 上两库都是 `generate_migration_diff` 接受、`migrate` 接受、`invalidated_async_task_count=2`，之后 `Tk` 只剩 `done`——v2 叫作实体 `Tk` 的表的两行被删（(e2) 复现）。`04e0447` 上两库都在 `generate_migration_diff` 与 `migrate` 报 `async task table 'Tk' of computation 'entity:Shd' recorded in the previous _MigrationManifest_ is also the physical name of the table of en…`，三行都在。
- P10（绑定保留、任务表改为 `Tk2`）：`04e0447` 上同样被拒；`40ff5e7` 上 `migrate` 因缺异步完成处理器先报错，没有到达这条路，不作红的证据。
- 拒绝面：上一份清单的任务表名等于新 schema 的实体、连接表或框架表名时，迁移整体被拒。本角色认为这是失败关闭，不是过度拒绝：这张旧表在库里仍存在，新实体的 `CREATE TABLE IF NOT EXISTS` 会被跳过（(e1)），没有既不丢数据又能继续的做法。

### 6. 只取 driver 的方法的余下情形（N-61 (3)）

- P9 (a)：引擎 `attach` 到有实体 `Tk` 的库，之后注册任务表 `Tk` 的定义：`list_tasks`、`complete_task_as_worker` 都报 `InvalidConfiguration(… is also the physical name of the table of entity 'Tk')`，三行都在。从未 `attach` 时三个方法一律拒绝，由工作者 `04e0447` 的测试与变体 M6 证明。
- P9 (b)（余下情形）：引擎只 `attach` 到库 A（无 `Tk`），对从未绑定的库 B（有实体 `Tk`）调 `complete_task_as_worker(…, 1L, …)`：被接受，`rows_affected=0`，B 的三行不变。实体的 `id` 是文本（`rec_1`…），语句的 `WHERE id = <整数>` 在 SQLite 上不匹配。
- **判断：不阻塞本步。** 依据：
  - 这三个方法的签名只有 driver，没有可核对的 schema；把它们绑定到控制器是对外部 worker 接口的改动，N-61 (3) 已写明不在本步。
  - 能到达这一情形的调用方手里已有那个库的原始 driver，本来就能执行任意 SQL；引擎没有替它新增越出的写。卡片 1 的路径不同：语句由控制器自己的写经钩子触发，应用不持有 driver 也会到达。
  - 框架表名不论绑定与否都在核对名单里（`other_table_names` 加入全部框架表名，绑定后进入并集）；实体与连接表的 `id` 是文本，`complete_task_as_worker` 的整数 `id` 条件在实测中不改动它们的行。
  - 记入「不阻塞的记录」，交主 agent 决定是否另立事项。

### 7. 变体（`mutations45.py`，`mutations45-04e0447.txt`）

在 `04e0447` 的树上逐个施加，跑根包 `late registration`、迁移 `retired name`、`async_computations` 的 `collision` 三组测试（native）。10 个全部被抓到：
- M1 去掉 `on_mutations_propagated` 的准入（3 败）；M2 `on_sync_output_produced`（2 败）；M3 `on_async_scheduled`（2 败）；M4 `on_setup`（`collision` 1 败）；M5 只取 driver 的方法不准入（2 败）；M6 未绑定时按空表核对（1 败）；M7 钩子的表为空（late 3 败、collision 1 败）；M8 `plan_migration_schema` 不核对（2 败）；M9 迁移核对忽略上一份清单（2 败）；M10 `handle_async_return` 不准入（late 1 败、collision 2 败）。

### 8. 「不得退化」（`run-gates.sh`，输出见同目录）

都在 `src/` = `04e0447` 上：
- `ci.sh` 退出码 0，82 / 880 / 847（`ci-summary.txt`），比 82 / 869 / 836 各多 11；之后工作树无差异（`repo-status-after-gates.txt` 为空）。
- 第 38 圈 `gates.sh`（`gates38-on-04e0447.txt`）与第 43 圈 `gates38-on-d9d3633.txt` 比：除暂存路径、文件统计与两个新测试文件外，`.mbti` 差异多一行 `-pub impl @runtime.AsyncTaskLifecycleHook for AsyncComputationEngine`；反向比对 identical 35、differ 107 不变，new 12 → 14；rules 1-3 与 1-5 不同的文件数 107 不变；唯一的 `[exit 1]` 与上一圈相同（已删的七个 `Controller` 直写方法）。
- `outsider_ts.py` 两个目标 4/4；第 34 圈 `outsider.py` 两个目标 13 例失败 0；`outsider41.py` 两个目标 4/4；`outsider42.py` 两个目标 x 包 4/4、y 包 2/2；`outsider43.py` 两个目标 A7 被拒、行还在（1 → 1），C7 硬删除（1 → 0）。
- `body_cmp.py aefaae5 04e0447` 除提交号外与第 43 圈逐字节相同，末行「methods differing or unknown: 1」。
- `07-ungated-storage-symbols.sh` 为 0。
- B (7) 上溯：`summary.txt` 与第 43 圈相同（铸造点 358，不在人口文件里的公开函数仍只有 `ManagedRuntime::close`、`Controller::build_source_map`），铸造点按所在函数比只有行号移动。
- `06-new-pub-lines.sh`：新增 pub 行 85，缺失 0（本步没有新增 pub 行）。
- `population.md`、README 本步未改（逐个提交的文件清单）。

### 9. 进度量

`m04-initial.sh`：17 个符号只剩 TR-158 `ComputationContext::ensure_group_host_by_key` 未加闸，`ungated-plumbing` = **1**，本步不改变它。

### 10. 读工作者材料之后要核对的项

- 预期第 3 条：台账 A1 条目的普查表列出三个生命周期钩子方法，每行有状态；`fix-commit` 指向返工的修复提交。
- 判据第 7 条：被删的公开 `impl` 对应 `population.md` 的 TR-007–TR-010（返工之前的位置写的是 `impl @runtime.AsyncTaskLifecycleHook for AsyncComputationEngine :: on_setup` 等，`engine.mbt:343` 起）。`population.md` 已锁定、只经生成器改写；本角色期望 `population-additions.md` 有一处说明这四行的符号变为包内私有的 `ControllerBoundHook` 实现（契约 1 B (5) 与上一圈「下一步要达成的结果」第 4 条）。
- `test-changes.md` 本步只新增行，不改锁定的划分与处置。

## 初步结论（只就 `src/` 与可执行证据）

卡片 1 的三种时序与上一圈列出的全部维度、N-61 (1)(2) 的两条路都已关闭，先红后绿、两库相同，十个变体都被抓到，「不得退化」成立。N-61 (3) 的余下情形不阻塞。最终结论在核对第 10 条之后写进 `acceptance.md`。
