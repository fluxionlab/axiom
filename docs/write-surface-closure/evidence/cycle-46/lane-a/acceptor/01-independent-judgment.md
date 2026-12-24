# 第 46 圈 A 路验收者 · 独立判断（读工作者材料之前）

第 46 圈 A 路验收者，Claude Opus 5.5（新起）。核验 M-04 第 (5a) 步第三次提交。

**所用提交号**（取自派发说明，另用 `git log --format='%h %p %ci %s' 7c9e4b7^..96d8efb` 与逐个提交的 `git diff --stat` 核对）：
- 起点 `7c9e4b7`；`git diff --stat 04e0447 7c9e4b7 -- src` 为空，`src/` 与上一次验收的定稿相同。
- 红测试 `dc56e22`，修复 `da4a842`（`src/` 定稿）；记录类提交 `20af374`、`9f68015`、`c5fb179`；合并 `96d8efb`。
- `7c9e4b7..96d8efb` 的 `src/` 差异：`da4a842` 的 9 个文件，加上任务分支带进来的 `src/v21_batch_create_and_facade_test.mbt`。

**本文件提交之前没有打开：** `proposal.md`、`retro-entry.md`、工作者证据目录里的文件（只看到文件名与 `--stat`）、提交正文、`docs/escaped-defects/` A1 条目本步的改动、`test-changes.md` 与 `population-additions.md` 本步的改动。直接读了的：`da4a842` 的 `src/` 差异、新加的四个测试文件与改动的锁定测试文件（核验对象）；账本 N-64–N-71（主 agent 的答复属已登记的决定）。

**判据：** 设计 D-12 A1（不变量、名字的三个来源、钉住、「同一张表」、边界、普查与停止条件）；第 6 节 M-04「(5a) 第三次提交要成立的结果」；验收记录「运行期复评 c44 · A 路」一节；第 45 圈本路验收结论的锁定条目与「门禁」；账本 N-67、N-69、N-71。

暂存在本角色子目录 `c46a-acceptor`：`ci-96d8efb`（跑 `ci.sh` 与门禁）、`w-da4a842`（红转绿）、`mut/mut-tree`（变体）、`probe-*`（探针）。输出复制在本目录。

## 1. 门禁与红转绿

- `ci.sh` 在 `96d8efb`（两路合并后的树，账本 N-65 (3)、N-70 (7)）：退出码 0，82 / 903 / 870，失败 0，之后工作树无差异（`ci-96d8efb-summary.txt`）。相对 82 / 880 / 847 各加 23，等于四个新测试文件的块数 7 + 7 + 3 + 6。
- `escape-proof.sh --target native|js <pkg> 04e0447 <filter>`（`red-*.txt`），`da4a842` 上 `moon test`（`green-*.txt`），两目标结果相同：

  | 组 | 04e0447 | da4a842 |
  |---|---|---|
  | `async task table name key*`（卡片 2 与任务表之间，引擎） | 7 测 5 败，`red [test-failure]` | 7/7 |
  | `async task table between*`（任务表之间，迁移） | 6 测 4 败，`red [test-failure]` | 6/6 |
  | `async task table pin*` | 7 测 6 败，`red [test-failure]` | 7/7 |
  | `async task table late registration*`（锁定文件，N-67 改的两块） | 8 测 2 败，`red [test-failure]` | 8/8 |
  | `async task table declared late registration*`（N-67 重立的正对照） | 3/3，`green` | 3/3 |

  失败数与各组非对照块数一致（对照块在旧码上本应通过）。
- 「不得退化」各条：见本目录 `run-gates-log.txt` 与第 6 节（门禁跑完后补入，本节不改结论）。

## 2. 变体（`mut46.py`，`mutations-da4a842*.txt`）

在 `da4a842` 的副本上逐个替换，替换不恰好命中一处的不运行；跑 A1 与 D-12 的 10 个测试文件（47 个测试块），native。未改动时 47/47。

- 比较键：K1 只折叠大小写（不截断）、K2 只截断（不折叠）、K3 在 64 字节截断、K4 按 UTF-16 单元计长、K5 引擎占用按原字符串——全部被抓到。
- 任务表之间：T1 引擎不对照别的目标声明的任务表、T2 迁移去掉两处检查、T3 迁移对上一份清单的名字不按目标区分、T4 `collect_schema_async_task_targets` 改回按任务表名去重——全部被抓到。
- 钉住：P0 全部去掉、P1 只比 `task_record_name`、P2 只比目标；按路径去掉：P3 `on_setup`、P4 `on_sync_output_produced`、P5 `on_async_scheduled`、P6 `on_mutations_propagated`、P7 只取 driver 的三个方法、P8 `invalidate_unapplied_tasks`、P9 `handle_async_return`、P10 `cleanup_async_tasks`——全部被抓到。`attach` 不钉住（N-69），没有对应变体。
- 次序：C1 先钉住后撞名、C2 准入只剩钉住——都被抓到，说明锁定测试分得清两种拒绝。

## 3. 普查（独立建，按「来源 × 对方 × 库」）

语句位置：按第 45 圈本路验收者的检索式在 `da4a842` 上重跑，`quote_identifier` 作用于任务表名 12 处、语句辅助函数的调用 17 处，共 29 处，与第 45 圈相同（行号移动）。异步引擎一侧每处之前都经 `admission_refusal`（撞名，再钉住）：钩子经 `admit_for_hook`，取控制器的方法经 `admitted_entry`/`admit_all`，只取 driver 的方法经 `bound_entry`/`bound_refusal`（对绑定过的每个控制器）。`collision_refusal` 单独只在 `attach` 用，`attach` 不执行语句。迁移一侧照旧在 `plan_migration_schema` 开头经 `require_distinct_async_task_tables`。

| 来源 | 对方：实体表、连接表、框架表、迁移临时表 | 对方：同库另一个异步计算的任务表 | 两库 |
|---|---|---|---|
| (a) 引擎的定义 | `collision_with_tables`，按键 | 声明的：`collision_refusal` 的任务表对照；同一引擎的：`register` 按键占用；未声明的另一引擎定义：须先过钉住 | 键覆盖两库的解析 |
| (b) schema 的绑定 | 引擎经钉住后同 (a)；迁移 `task_table_collision` | 迁移 `declared_by_key`；引擎 `collision_refusal` | 同上 |
| (c) 上一份清单 | 迁移 `task_table_collision`（第 45 圈锁定） | 迁移按目标对照 (b)；(c) 与 (c) 之间：都是已退役的表，不是现存声明，不适用 | 同上 |

这张表成立的前提是钉住使 (a) 与 (b) 合一（D-12 A1「钉住」一条末句）。第 4 节表明它对 `Properties` 目标不成立。

## 4. 新发现：钉住不保证定义的任务表就是绑定所声明的那张（候选卡片 3）

- **事实。** 钉住比较的是目标的规范键（`source_key`，`Properties` 的列先排序）与 `AsyncConfig` 的 `Eq`。默认任务表名由 `resolve_task_table_name(def.target, def.config)` 按定义里列的**原有顺序**拼成（`"_AsyncTask_" + record + "_" + properties.join("_")`）。
  - 探针 A（`acc46_probes_test.mbt.txt`，`probes-da4a842.txt`）：schema 声明 `Properties(Acct, [name, note])`、默认配置，绑定所指的表是 `_AsyncTask_Acct_name_note`。定义写成 `[note, name]`：`attach`、`setup` 都接受，引擎建并使用 `_AsyncTask_Acct_note_name`。两个定义各写一种顺序：两个都被接受，库里有两张任务表。
  - 探针 M（`acc46_migration_probe_wbtest.mbt.txt`，`migration-probe-*.txt`）：v1 如上，引擎（定义写成 `[note, name]`）在 `_AsyncTask_Acct_note_name` 里有 `pending`、`success` 两个任务。v2 再声明实体 `Acct_note` 的属性 `name` 为异步 Custom、默认名，它的任务表也是 `_AsyncTask_Acct_note_name`。v1 → v2 迁移被接受，迁移之后这两个任务被删光。SQLite、PostgreSQL 相同；`04e0447` 与 `da4a842` 相同。对照：定义按声明顺序 `[name, note]` 时，同一迁移之后两个任务都在。
- **违反的规则。** D-12 A1 不变量：迁移以任务表为对象的语句落在了同库另一个异步计算（`Properties(Acct,[name,note])`）实际使用的任务表上，对方的行被删。直接原因是迁移只认 (b)(c) 的名字，而钉住没有让 (a) 等于 (b)。
- **范围。** 涉及任务表名，在 A1 之内，不属 OOS-24 或「边界」所列。输入只经公开入口（`AsyncComputationDef::new` 的目标）。
- **判断（待读工作者材料后定稿）：** 阻塞。所在内容是本步新建的钉住；它使本步要成立的不变量在可复现的路径上不成立。

## 5. 对主 agent 偏离（N-67、N-69、N-71）的判定

- **N-67**：锁定文件第 3、7 块的定义与操作未改，期望改为因钉住被拒并按报错文本区分原因，断言任务表与 `Tk` 的行不动；正对照在新文件 `async_task_table_declared_late_registration_test.mbt` 重立（七条路径逐条、两个控制器、两库）。运行时报错文本（`locked-error-texts-da4a842.txt`，对两份锁定文件插桩）：期望撞名被拒的全部是撞名文本（`is also the physical name of …`），因钉住被拒的只出现在第 3 块（14 次）与第 7 块（1 次），另 6 次是「从未挂接」的拒绝（第 8 块）。`async_task_table_collision_test.mbt` 未改：它的 schema 一侧已与定义相等，唯一不等的第五块仍因撞名被拒（文本核对）。判：偏离满足目的（正对照没有丢，换成了声明一致的定义）。N-67 (4) 的问题见第 4 节：同一目标两个定义有一种仍都被接受的形态。
- **N-69**：`attach` 不钉住。语句位置的普查表明 `attach` 与第一处语句之间没有不经准入的任务表语句。D-12 的三个反例现在的拒绝点（探针 B）：前两个由 `on_setup` 的钉住拒绝（`… is not used: the schema declares no asynchronous computation binding on its target 'entity:Acct'`）；第三个（从未挂接的引擎应用结果）由 `handle_async_return` 准入里的「任务表之间」拒绝（`… is also the task table of the asynchronous computation the schema declares on 'entity:Shadow'`）。判：偏离满足目的。附带后果：D-12 自己的两处检查不再被这三个反例触发，见 `cycle42-n-variants-on-da4a842.txt`（第 6 节）。
- **N-71**：`table_name_key` 公开，是纯函数，不到达写汇点；与 HX-144 一起交第 (8) 步。判：不阻塞，照答复。

## 6. 「不得退化」与 D-12 变体（`run-gates46.sh`，在 `96d8efb` 的干净克隆上对 `da4a842` 运行，`run-gates-log.txt` 各步退出码 0）

- `gates38-on-da4a842.txt` 与第 45 圈 `gates38-on-04e0447.txt` 去掉暂存路径与提交号后比：只差本步新增与改动文件的统计行、`.mbti` 新增 `pub fn table_name_key`（added lines 99 → 101）、反向比对 new 14 → 18（四个新测试文件）；identical 35、differ 107 不变。
- `outsider_ts.py` 两目标 4/4；第 34 圈 `outsider.py` 两目标 13 例失败 0；`outsider41.py` 4/4；`outsider42.py` 通过；`outsider43.py` A7 被拒、行还在，C7 硬删除。
- `body_cmp.py aefaae5 da4a842` 末行 `methods differing or unknown: 1`；`07-ungated-storage-symbols.sh` 为 0。
- B (7) 上溯：铸造点 358，不在人口文件里的公开函数仍只有 `ManagedRuntime::close`、`Controller::build_source_map`。
- `06-new-pub-lines.sh`：added pub lines 86，`table_name_key` 对应 HX-147，无缺失行。
- `m04-initial.sh`：17 个符号 ungated 1（TR-158）。`ungated-plumbing` 本圈为 **1**。
- `acc45_compile_probe_test.mbt` 照旧编译失败（`[4018]`）。卡片 2 的长名探针在 `da4a842` 上两库都被拒、三行都在。
- D-12 变体 N1–N8（第 42 圈本路验收者的 `mutations.py`，`cycle42-n-variants-on-da4a842.txt`）：
  - N1 仍被 `computation_handle_id_pinning_test.mbt` 抓到，但 `async_declared_target_test.mbt` 不再抓到：两个 `self_chosen` 反例现在先由 `on_setup` 的钉住拒绝。
  - N2（去掉 `handle_async_return` 的 schema 检查）不再被抓到：第三个反例现在在准入处因「任务表之间」被拒，到不了这处检查；而能过准入的定义，钉住已保证其目标有异步绑定，这处检查已不能单独失败。
  - N3–N7 照旧被抓到。
  - N8 原替换串现在出现 3 次，原脚本断言失败、未运行；只替换 `handle_async_return` 里那一处后，不再被抓到，原因同 N2：反例到不了那里。按声明目标写入时用哪个键来限定，现在没有测试区分。

