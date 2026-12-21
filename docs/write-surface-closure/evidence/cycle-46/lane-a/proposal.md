# 工作者提案（第 46 圈 A 路，M-04 第 (5a) 步第三次提交）

本文件只是改动与验证的索引。判据：

- 设计 D-12 A1 与第 6 节 M-04「(5a) 第三次提交要成立的结果」（复评 c44）；验收记录末尾「运行期复评 c44 · A 路『下一步要达成的结果』的修订」。
- 主 agent 在本步中的三次答复：账本 N-67（晚注册文件的两个块）、N-69（`attach` 不钉住）、N-71（`table_name_key` 的放置）。

「已核验并锁定保留的条目」里，本步只动了设计列出的解除锁定的条目；`async_task_table_collision_test.mbt`、`async_task_table_collision_migration_wbtest.mbt`、`async_task_table_retired_name_migration_wbtest.mbt`、`async_task_table_migration_names_wbtest.mbt`、`async_declared_target_test.mbt` 都没有改（`git diff --stat 04e0447 da4a842 -- src` 只有下面列出的 9 个文件）。

**提交**（都在本路分支 `claude/charming-noyce-71b73c-lane-a`，基于 `7c9e4b7`）：

| 提交 | 内容 |
|---|---|
| `dc56e22` | 三组红测试（四个新测试文件）与锁定的晚注册文件的改动 |
| `da4a842` | 修复（台账的 `fix-commit`）。`src/` 在此定稿 |
| `20af374` | 台账、`test-changes.md`、`population-additions.md`、红绿与变体证据 |
| `9f68015` | 门禁输出、本文件与 `retro-entry.md` |
| 最后一个提交 | 顾问之后：准入结构的变体 S-1–S-19、普查逐处比较、N-71 的写明与记录的改正。不改 `src/` |

## 1. 修改的文件与条目

**产品代码**（`git diff --numstat 04e0447 da4a842 -- src ':!*_test.mbt' ':!*_wbtest.mbt'`）：`src/async_computations/ddl.mbt`（+54 −10）、`engine.mbt`（+274 −92）、`pkg.generated.mbti`（+2）、`src/migration/ddl_executor.mbt`（+65 −23）。

**(A) 比较键，一处。**

- 新增公开函数 `@async_computations.table_name_key(name : String) -> String`（`ddl.mbt:55`）：按整字符取不超过 63 个 UTF-8 字节的最长前缀，再把 ASCII 大写折成小写。不取方言参数，两库同一个键。
- 使用处 8 处（`census.txt` 第 (6) 节）：
  - `other_table_names`、`collision_with_tables`（引擎的准入与迁移的 `task_table_collision` 都经这两个私有函数）；
  - `AsyncComputationEngine::register` 的「任务表已被占用」检查；
  - `controller_tables` 与 `collision_refusal`（schema 为别的目标声明的任务表）；
  - 迁移的 `require_distinct_async_task_tables` 两处。
- 这三个文件的非测试代码里不再有 `.to_lower()`。
- 多拒的情形（失败关闭，设计允许）：PostgreSQL 上只差大小写的两个名字；SQLite 上只有前 63 字节相同的两个超长名字。两种都有测试断言被拒。
- `.mbti` 只多一行 `pub fn table_name_key(String) -> String`。公开的原因：迁移包要用同一个键，迁移包依赖异步包、反过来不行（与 HX-144 同一理由）。`population-additions.md` 新增 HX-147（契约 1 B (5)）。设计写明「比较键只有一处，引擎与迁移都用它」，没有写它在哪个包、是否公开。我在顾问之后向主 agent 提了三个选项（维持公开在异步包；挪进 `internal/kernel`；新建内部包），主 agent 答复 N-71：维持现状，本步不再改 `src/`；它与 HX-144 是同一对，是否收进内部包由第 (8) 步对 HX-144、HX-147 两行一起裁定。
- 多拒还有一种来自默认名（读码，未运行）：默认任务表名 `_AsyncTask_<实体>_<属性>` 不截断，实体名不短于 52 字节时，它上面两个属性的异步计算的默认名前 63 字节相同，现在两库都被拒。修复前 SQLite 上是两张表，PostgreSQL 上 `on_setup` 按标识符长度报错。

**(B) 任务表与任务表。**

- 引擎：
  - `register` 按比较键查占用（原来按原字符串）。
  - 准入的撞名一半（`collision_refusal`，`engine.mbt:222`）新增一类对方：schema 为**别的目标**声明的任务表（`DeclaredTables.task_tables`，由 `controller_tables` 从 `schema.resolved_bindings()` 取）。
- 迁移（`require_distinct_async_task_tables`，`ddl_executor.mbt:727`）：
  - 两个目标声明的任务表名比较键相同时拒绝；
  - 上一份清单里的任务表名与新 schema 为别的目标声明的任务表比较键相同时拒绝，同一目标保留自己的任务表不拒绝；
  - `collect_schema_async_task_targets` 改为按目标去重（原来按表名）。同一计算被遍历两次仍只列一次；不同目标同名的两条都列出。
- 事实：`require_distinct_async_task_tables` 里「两个目标声明同一个键」被拒绝两次——列出第二个目标时一次，随后逐个任务表与「别的目标声明的任务表」比较的循环里又一次。只去掉前一处时行为不变（变体 T-3a，按预期不被抓到）；两处都去掉才放行（变体 T-3，被抓到）。

**(C) 钉住。**

- 准入仍只有一处：`admission_refusal(entry, declared)`（`engine.mbt:330`）。先 `collision_refusal`，再 `pin_refusal`（`:262`）：schema 在定义的目标上要有异步绑定，且某条绑定的 `async_config` 与定义的 `config` 相等（`AsyncConfig` 的 `Eq`）。
- 参数由「该库的表」改为「该库 schema 的声明」：`priv struct DeclaredTables { others, async_configs, task_tables }`，取代 `BoundTables`；`ControllerBoundHook` 的字段 `tables` 改为 `declared`。都读自 `controller.schema`，不铸造能力。
- 两种拒绝的报错文本可以分开：
  - 撞名：`async task table '<T>' of computation '<id>' is also the physical name of <对方>` 或 `… is also the task table of the asynchronous computation the schema declares on '<目标>'`；
  - 钉住：`asynchronous computation '<id>' is not used: the schema declares no asynchronous computation binding on its target '<目标>'` 或 `… is not used: its configuration differs from the async_config of the asynchronous computation binding the schema declares on its target '<目标>' (<不同的字段>)`。钉住的文本不含 `async task table '`。
- 各路径用哪份声明（29 处语句位置逐处，见台账普查第二张表与 `census.txt` 第 (0)(1)(3) 节）：
  - 四个钩子方法：`hook.declared`（登记时那个控制器的 schema）；
  - `invalidate_unapplied_tasks`、`handle_async_return`、`cleanup_async_tasks`：传入控制器的 schema；
  - `list_tasks`、`find_task`、`complete_task_as_worker`：引擎挂接过的**每一个**控制器的声明都要准入（`bound_refusal`），从未挂接时拒绝。签名不变。

**(D) `attach` 不钉住（账本 N-69，对设计「变体按路径给」一句的偏离）。**

- `attach`（`engine.mbt:134`–`:156`）不执行语句，只做撞名检查（`collision_refusal`），在登记任何东西之前；不钉住。
- 设计第 6 节 (5a)「变体按路径给」列了 `attach`、`on_setup`、三个钩子、按控制器的方法、清理。本步没有 `attach` 的钉住变体，因为 `attach` 处没有钉住。这是对该句的偏离，来自主 agent 的答复 N-69：不变量说的是「执行任何语句之前」；`attach` 之后注册的定义它看不到；在 `attach` 钉住会把 D-12 两个反例的拒绝点从 `setup` 挪到 `attach`。其余路径的变体逐条给出（第 2 节）。
- 一个定义从进入引擎到第一处语句位置之间的路径（台账普查第二张表之后的一段；`census.txt` 第 (3) 节）：
  - 定义只经 `register` 进入（`self.entries.push` 只有 `engine.mbt:99` 一处），`register` 不执行语句；
  - 读 `self.entries` 的只有 `attach`、`admit_all`、`require_entry`（只被 `admitted_entry` 与 `bound_entry` 调用）、四个钩子方法与 `should_skip_setup_init`、`registered_computation_ids`、`task_table_name`；
  - `attach` 交出的 `AsyncComputationHandle`（`handle.mbt`）不对任务表执行语句（该文件里没有 `execute(` / `query(`）；
  - `attach` 之前注册的定义：第一处语句位置是 `on_setup`（先准入全部定义，再建表）；跳过初始化时是下一条钩子或方法；
  - `attach` 之后注册的定义：第一处是钩子或方法；
  - 每条路径都先经 `admit` / `admitted_entry` / `admit_all` / `admit_for_hook` / `bound_entry` 才执行语句。

**(E) 锁定的晚注册文件（账本 N-67）。** `src/async_task_table_late_registration_test.mbt`：

- 只改 schema 一侧的：
  - `Hst.summary` 的绑定加 `orphan_policy=DeleteOnHostDelete`，与 `attach` 之前注册的定义 `own` 相同；
  - 只取 driver 的两个块与「第二个 schema」一块的 schema 加一条 `Hst.name` 上的异步绑定，声明晚注册的定义。
  - 这些块的定义、操作与断言不变，期望被拒的仍因撞名被拒，期望被接受的照旧被接受。
- 改了期望的两块：第三块（原正对照）与第七块（两个控制器）。
  - 这是设计第 6 节 (5a)「只改 schema 一侧做不到时」的情形：被测的定义指向操作要写的普通列 `Hst.name`，或借用 `hst_count`、`prop:Hst.summary` 的 id，schema 一侧给不出与它相等的绑定而不改变被测对象。我停下来报告，主 agent 答复 N-67：定义与操作不动，期望改为按钉住被拒。
  - 设计里「期望被接受的照旧被接受」「没有一个改为因钉住被拒」两句对这两块不适用，对其余各块照旧。
  - 断言用运行时报错的文本分清原因：`ltr_outcome` 多分出 `not declared`、`declared differently` 两种结果（报错不含任务表名）；同时断言 `Tk` 三行与 `TkTasks` 的行不动。
  - 原断言、新断言、原行为为何被禁止、接替的正对照，见 `test-changes.md` 末尾「M-04 第 (5a) 步第三次提交：晚注册文件改期望的两个块」。
- 失去的正对照在新文件 `src/async_task_table_declared_late_registration_test.mbt` 重新立起：有绑定且与绑定相等的晚注册定义，七条路径逐条、两个控制器一例、两库。
- `src/async_computations/async_task_table_collision_test.mbt` 没有改：它的第五块（`attach` 之后注册的撞名定义）仍因撞名被拒，因为撞名在钉住之前。

**新测试文件**（各块的内容见 `test-changes.md` 新增的四行）：

| 文件 | 块数 | 组 |
|---|---|---|
| `src/async_task_table_name_key_test.mbt` | 7 | 比较键；任务表之间（引擎） |
| `src/migration/async_task_table_between_migration_wbtest.mbt` | 6 | 比较键与任务表之间（迁移），含上一份清单 |
| `src/async_task_table_pin_test.mbt` | 7 | 钉住 |
| `src/async_task_table_declared_late_registration_test.mbt` | 3 | N-67 第 2 点的正对照 |

测试不调用新增的 `table_name_key`，所以能原样放到 `04e0447` 上。

**文档。**

- 台账 `docs/escaped-defects/2026-12-22-async-task-table-name-collides-with-another-table.md`：
  - `fix-commit` 改为 `da4a842…`；
  - 症状加第 7、8、9 条；根因补三处；覆盖补四个文件与变体；red-first 与修复各加一段；
  - 类别普查重写为三张表：比较键的使用处；29 处语句位置与准入（含 `attach` 一行与定义到第一处语句位置的路径）；「来源 (a)(b)(c) × 对方的种类 × 库」；
  - 「同一目标上的两个定义」单列一段（N-67 第 5 点）；
  - N-61 的分项编号改正（五处）。
- `test-changes.md`：晚注册文件一行补本步的改动；新增四行；末尾新增一小节两段（N-67 第 4 点）；N-61 的编号改正两处。
- `population-additions.md`：新增 HX-147；HX-144、HX-145、HX-146 补本步的位置与事实；N-61 的编号改正两处。

**本目录。**

| 文件 | 内容 |
|---|---|
| `red.sh`、`red/*.txt` | 三组与晚注册文件对 `04e0447` 的 escape-proof，native 与 js；`1a`–`1c`、`2a`–`2d` 是单个测试 |
| `green.sh`、`green/*.txt` | 同样各组对 `da4a842`，加异步包全部测试 |
| `mutations.py`、`mutations.txt` | 31 个变体加 T-3a，在 `da4a842` 上 |
| `mutations-structure.txt` | 同一脚本的 S-1–S-19（准入结构），在 `da4a842` 上 |
| `census.sh`、`census.txt` | 同类普查，在 `da4a842` 上；第 (0) 节 29 处语句位置，第 (6) 节比较键的使用处 |
| `census-compare.sh`、`census-compare.txt` | 29 处与第 45 圈验收者的普查逐处比较 |
| `probes/d12-negatives-error-text_test.mbt.txt`、`.native.txt`、`.js.txt` | D-12 三个反例现在的拒绝点与报错文本 |
| `cycle42-n-variants-on-da4a842.txt`、`cycle42-n8-on-da4a842.py` | 第 42 圈验收者的变体 N1–N8 在 `da4a842` 上 |
| `run-gates.sh`、`gates/` | 「不得退化」各条与第 45 圈验收者的三个探针 |
| `ci-da4a842.txt` | `bash scripts/ci.sh` |

## 2. 验证命令与退出码

PATH 按 AGENTS.md 设置；PostgreSQL 只用 `127.0.0.1:55439` 的隔离库。

**先红**（`bash docs/write-surface-closure/evidence/cycle-46/lane-a/red.sh`，修复前 `04e0447`，每条 native 与 js 结果相同）：

| 组 | 命令的过滤 | 结果 |
|---|---|---|
| 比较键与任务表之间（引擎） | `src`，`'async task table name key*'` | `Total tests: 7, passed: 2, failed: 5`，`red [test-failure]`；通过的两个是正对照 |
| 同上，单个测试（`1a`–`1c`） | 超长名、字符边界、两个计算一张任务表 | 各 `1/1 failed`，`red [test-failure]` |
| 比较键与任务表之间（迁移） | `src/migration`，`'async task table between*'` | `6 / 2 / 4`，`red [test-failure]`；通过的两个是正对照 |
| 同上，单个测试（`2a`–`2d`） | 上一份清单的任务表改给另一个目标、超长名、两个目标一张任务表、`setup(install)` 与 `create_migration_baseline` | 各 `1/1 failed`，`red [test-failure]` |
| 钉住 | `src`，`'async task table pin*'` | `7 / 1 / 6`，`red [test-failure]`；通过的是「与声明相等」的正对照 |
| 晚注册文件 | `src`，`'async task table late registration*'` | `8 / 6 / 2`，`red [test-failure]`；失败的是改了期望的两块 |
| N-67 的正对照 | `src`，`'async task table declared late registration*'` | `3 / 3 / 0`，`green`（修复前后都被接受） |

修复前的取值（台账症状第 7、8、9 条）：

- 超长名与字符边界，PostgreSQL：删除宿主与 `invalidate_unapplied_tasks` 都 `accepted`，实体表只剩 `t2/done`。
- 两个计算一张任务表：`attach` 与 `setup` 通过；引擎 A 的 `invalidate_unapplied_tasks` 之后共用的表为 `[]`，两库相同。这是「一个计算的作废删掉另一个计算的任务」的第一次运行。
- 迁移：两个目标同名被 `migrate` 与 `setup(install)` 接受（后者建出表）；`create_migration_baseline` 在空库上报 `SchemaSuperset`（缺表），不是按撞名拒绝。上一份清单的任务表改给另一个目标时 `("accepted", ["failed"])`，`pending`、`success` 两条被删。

**后绿**（`bash …/green.sh da4a842`，native 与 js 各 `ESCAPE-PROOF: green`）：7/7、迁移包 `'async task table*'` 13/13、7/7、8/8、3/3、异步包全部 72/72。

**变体**（`python3 -I …/mutations.py da4a842 <暂存目录>`，退出码 0，末行 `all variants caught (those marked expected not caught excepted)`）：

| 变体 | 内容 | 抓到它的测试组 |
|---|---|---|
| K-1 | 比较键改回「只折叠大小写的原字符串」 | name key 4/7 失败；迁移 2/13 |
| K-2 | 键保留大小写 | name key、锁定的 collision、迁移 |
| K-3 | 键按字符数而不是字节数截断 | name key（字符边界一块） |
| K-4 | 准入对任务表名只折叠大小写 | name key、迁移 |
| K-5 | 引擎的占用检查按原字符串 | name key |
| K-6 | 引擎对别的目标声明的任务表按原字符串比较 | name key |
| K-7、K-8 | 迁移的两处比较按原字符串 | 迁移 |
| T-1 | 引擎不与别的目标声明的任务表比较 | name key |
| T-2 | 去掉引擎的占用检查 | name key |
| T-3 | 迁移不拒绝两个目标声明同一任务表 | 迁移 |
| T-3a | 只去掉两处重复拒绝中的前一处 | 按预期不被抓到（行为不变） |
| T-4 | 迁移按表名去重（即 `04e0447` 的做法） | 迁移 |
| T-5 | 迁移不比较上一份清单的任务表与别的目标声明的任务表 | 迁移 |
| P-0 | 准入不钉住 | pin 6/7；晚注册 2/8 |
| P-1 | `on_setup` 不钉住 | pin |
| P-2、P-3、P-4 | 三个钩子各自不钉住 | pin；晚注册 |
| P-5、P-6 | `invalidate_unapplied_tasks`、`handle_async_return` 各自不钉住 | pin |
| P-7 | `cleanup_async_tasks` 不钉住 | pin |
| P-8、P-9、P-10 | 只取 driver 的三个方法各自不钉住 | pin |
| P-11 | 钉住放过没有绑定的目标 | pin；晚注册 |
| P-12 | 钉住只比较任务表名 | pin |
| P-13 | 钉住不比较任务表名 | pin；晚注册 |
| P-14 | 只取 driver 的方法只按第一个挂接的控制器钉住 | pin |
| O-1 | 先报钉住、后报撞名 | 晚注册 4/8；锁定的 collision 1/5；name key 1/7 |
| O-2 | 准入不查撞名 | 晚注册、N-67 的正对照文件、锁定的 collision、name key |

- 没有 `attach` 的钉住变体，见第 1 节 (D)。
- **准入结构的变体**（顾问之后补；`python3 -I …/mutations.py da4a842 <暂存目录> S-`，输出 `mutations-structure.txt`，退出码 0，19 个都被抓到）。第 45 圈的 17 个变体是按旧名字写的，锚点在本步的代码上已不匹配，所以按新名字重写了一遍（B-a 即上表的 O-2）：

  | 变体 | 内容 | 抓到它的测试组 |
  |---|---|---|
  | S-1 | 从未挂接的引擎准入只取 driver 的方法 | 晚注册 1/8 |
  | S-2 | 钩子按第一个挂接的控制器的声明准入，而不是自己的控制器 | 晚注册 3/8；N-67 的正对照文件 3/3 |
  | S-3、S-4、S-5 | 三个钩子各自完全不准入 | 晚注册；pin |
  | S-6 | `on_setup` 完全不准入 | 锁定的 collision；pin |
  | S-7、S-8、S-9 | 只取 driver 的三个方法各自完全不准入 | 晚注册；pin |
  | S-10 | `attach` 不记下控制器的声明 | 晚注册；pin |
  | S-11 | `attach` 不查撞名 | 锁定的 collision 3/5；name key |
  | S-12、S-13、S-14 | 按控制器的三个方法改按挂接过的控制器准入，而不是传入的控制器 | 晚注册（第二个库一块） |
  | S-15、S-16、S-17 | 按控制器的三个方法各自完全不准入 | 锁定的 collision；pin |
  | S-18 | 迁移不查上一份清单的任务表名 | 迁移 3/13 |
  | S-19 | `plan_migration_schema` 不检查 | 迁移 3/13 |
- O-1 被锁定的测试抓到，说明期望被拒的锁定块是因撞名、不是因钉住被拒：把次序对调，它们就失败。

**D-12 的三个反例**（`async_declared_target_test.mbt` 未改；探针 `probes/d12-negatives-error-text_test.mbt.txt` 把同样的构造放进异步包运行，native 与 js 输出相同）：

- `self_chosen_async`（经上下文写、经 `SyncEntityRecords` 两个）：`attach` 返回；`setup` 报 `RuntimeError::Unsupported: asynchronous computation 'self_chosen_async' is not used: the schema declares no asynchronous computation binding on its target 'entity:Acct'`。拒绝点是 `on_setup` 里的钉住，先于 D-12 原有的声明核对（`resolve_schema_handles`）。
- 第三个（从未挂接的引擎应用任务结果）：`handle_async_return` 报 `AsyncError::InvalidConfiguration: async task table '_AsyncTask_shared' of computation 'shadow_async' is also the task table of the asynchronous computation the schema declares on 'entity:Shadow'`。拒绝点是准入的撞名一半（任务表之间），先于钉住，也先于 `handle_async_return` 里 D-12 原有的核对。

**第 42 圈验收者的变体 N1–N8**（`python3 -I evidence/cycle-42/lane-a/acceptor/mutations.py <da4a842 的暂存副本> …`；N8 的锚点在 `da4a842` 上出现三次，原脚本在 N8 处断言失败，改用只指向 `handle_async_return` 那一处的锚点另跑，脚本 `cycle42-n8-on-da4a842.py`）：

| 变体 | 第 42 圈（`4f36b1c`） | `da4a842` | 原因 |
|---|---|---|---|
| N1 `resolve_schema_handles` 不核对声明 | 3 个测试失败 | 1 个失败（`computation_handle_id_pinning_test.mbt` 的「没有异步绑定的目标被拒」） | `async_declared_target_test.mbt` 的两个自选目标反例现在先由 `on_setup` 的钉住拒绝，去掉声明核对后仍被拒 |
| N2 `handle_async_return` 不核对 schema | 1 个失败 | 不被抓到 | 该核对现在被准入蕴含：`admitted_entry` 先钉住，钉住要求同一个目标键上有异步绑定，条件比它强。第三个反例由准入拒绝。该段代码保留未删 |
| N3 | 1 个失败 | 同 | 不涉及本步 |
| N4、N5、N6、N7 | 2、2、1、1 个失败 | 同 | 不涉及本步 |
| N8 `handle_async_return` 的核对用常量键 | 1 个失败 | 不被抓到 | 同 N2：该核对在钉住之后才到达，对它的改动不再可见；写入的属主作用域仍取 `entry.def.target`（`engine.mbt:1211`），没有变 |

**普查**（`bash …/census.sh da4a842`）：对任务表名执行语句的位置 29 处（第 (0) 节）。与第 45 圈验收者的 `acceptor/census-statements-04e0447.txt` 逐处比较（`census-compare.sh`，输出 `census-compare.txt`）：29 处的文件、所在函数与语句文本都相同，只差行号。每处所在函数的准入调用见第 (3) 节。

**门禁**（都在 `da4a842` 上；`bash …/run-gates.sh da4a842 <暂存目录>`，输出在 `gates/`，对照的是第 45 圈验收者 `acceptor/` 里 `04e0447` 上的同名输出）：

- 「A1 与卡片 1 的 20 个测试块照旧通过」一条：20 个块都通过；其中 18 个的断言没有改，2 个（晚注册文件第三、第七块）按 N-67 改了期望，见第 1 节 (E)。D-11 (ii)(iii) 的六个、D-12 的八个、D-13 (i) 的三个测试没有改，照旧通过（`ci.sh`）。
- `bash scripts/ci.sh`：退出码 0，82 / 903 / 870（`ci-da4a842.txt`）。`04e0447` 上是 82 / 880 / 847，native 与 js 各加 23，等于本步新增的测试块数（7 + 7 + 3 + 6）；没有减少的。
- `moon info && moon fmt` 之后 `src/` 无差异（`gates38-on-da4a842.txt:160`–`:163`）。
- 第 38 圈 `gates.sh`：26 条命令，25 条退出码 0，退出码 1 的一条与此前各圈相同（已删的七个 `Controller` 方法的比较）。与验收者的 `gates38-on-04e0447.txt` 相比（暂存路径除外）只差：提交号；本步改动文件的行数；四个新测试文件（改动文件 143 → 147，反向比对 new 14 → 18，identical 35、differ 107 不变）；`.mbti` 差异多出 `+pub fn table_name_key(String) -> String` 一行；非内部 `.mbti` 的新增行 99 → 101（这一行与它后面的一个空行）。
- 第 40 圈 `gates.sh`：31 条命令退出码都是 0。
- `outsider_ts.py` 两个目标 4/4；第 34 圈 `outsider.py` 两个目标 13 例失败 0；`outsider41.py` 两个目标 4/4；`outsider43.py` 两个目标与验收者的输出逐字相同（提交号除外）。
- `outsider42.py`：x 包 4/4、y 包 2/2，两个目标。与验收者的输出相比有三行报错文本不同，即 D-12 三个反例的拒绝点（上文）：两处 `setup error` 由 `… reports target 'entity:Acct' but the schema declares no asynchronous computation binding on it` 变为钉住的 `… is not used: the schema declares no asynchronous computation binding on its target 'entity:Acct'`；`handle_async_return error` 变为任务表之间的撞名文本。行数的断言都不变（`Acct rows … 0`）。
- `body_cmp.py aefaae5 da4a842`：除首行外与验收者的 `body-cmp-04e0447.txt` 逐字相同，末行 `methods differing or unknown: 1`。
- `07-ungated-storage-symbols.sh da4a842`：`storage write methods ungated: 0 of 44`。
- B (7) 上溯 `trace.sh da4a842 … HEAD`：退出码 0，`gates/b7-da4a842/summary.txt` 与验收者的 `b7-04e0447/summary.txt` 逐字相同。本步没有新增铸造点：`table_name_key`、`DeclaredTables`、`controller_tables` 与迁移的检查都只读 schema 与名字。
- `06-new-pub-lines.sh da4a842`：新增行 101，其中 pub 行 86（`04e0447` 上是 99 与 85），缺失 0；与验收者的 `new-pub-lines-04e0447.txt` 相比只多 `table_name_key HX-147` 一行与一个空行。`population.md` 没有改。
- `m04-initial.sh`：`distinct symbols 17; ungated 1`，未加闸的仍只有 TR-158。
- `acc45_compile_probe_test.mbt`（`run-probes.sh`）：照旧编译失败，`Error: [4018]`，`exit=1`。
- 「当前应红」的卡片 2 探针 `acc45_longname_probe_test.mbt`：两库 `[delete host] raised Unsupported("async task table '…_late' … is also the physical name of the table of entity …")`，`[after] entity rows` 三行都在（`gates/acc45_longname_probe-da4a842.txt`）。
- 第 45 圈验收者的 `acc45_probes_test.mbt`（只打印，不断言；`gates/acc45_probes-da4a842.txt`）：撞名的各例（P3、P6、P8 的 B、P9 (a)、P10、P10b）仍按撞名拒绝，行不动；它的对照例（P3-control、P6-control、P8 的 A、P9 (b)）用的是没有绑定的晚注册定义，现在按钉住被拒（`… is not used: the schema declares no asynchronous computation binding on its target …`），与晚注册文件第三、第七块同一情形。
- `gates/repo-status-after-gates.txt` 列出的是当时尚未提交的文档与证据文件，`src/` 无改动。

## 3. 单列的事实

**同一目标上的两个定义**（N-67 第 5 点；测试 `async_task_table_pin_test.mbt` 的 `of two definitions on one target …` 一块，SQLite）：

| 形态 | 结果 | 由哪一处 |
|---|---|---|
| 同一引擎，同一任务表 | 第二次 `register` 被拒 | 引擎的占用检查 |
| 同一引擎，第二个用另一个任务表 | `setup` 被拒，两张任务表都没有建 | `on_setup` 的钉住（`declared differently (task_record_name)`） |
| 两个引擎，相同 id，都在 `setup` 之前挂接 | `setup` 被拒 | 控制器的 `DuplicateComputation`（D-12 之前就有） |
| 两个引擎，不同 id，配置都等于绑定 | 都被接受，各在声明的那张任务表上建任务 | — |
| 两个引擎，第二个在 `setup` 之后注册（相同 id），配置等于绑定 | 都被接受 | — |
| 两个引擎，第二个的任务表与绑定不同 | 第二个被拒，那张表不建 | `on_setup` 或钩子的钉住 |

- 钉住之后，一个目标上被使用的定义都与绑定相等，所以彼此相等：合法的形态只剩「同一个声明被两个引擎各持一份」，它们用同一张任务表。任务表不记录任务属于哪个定义，两份定义的任务在同一张表里；它们属于同一个声明的计算。
- 第 45 圈锁定的两处「同一目标、任务表名不同」的测试（晚注册文件的 `prop:Hst.summary` 一路、collision 文件第五块）：撞 `Tk` 时仍按撞名拒绝，不撞名时按钉住拒绝。

**只取 driver 的三个方法。** 定义要在引擎挂接过的每个控制器的 schema 里都有相等的绑定。一个引擎挂接两个 schema 不同的控制器、只有其中一个声明该定义时，这三个方法对该定义在两个库上都被拒；钩子与按控制器的方法不受影响（各按自己的控制器）。测试 `async_task_table_pin_test.mbt` 最后一块断言了这一点。N-61 (3) 的余下情形（引擎从未挂接过的库的 driver）不在 A1 之内，没有处理：定义在挂接过的各控制器里都有相等绑定时，对未挂接过的库的 driver 调用照旧执行语句。第 45 圈验收者的探针 P9 (b) 用的定义在挂接过的 A 里没有绑定，所以现在被钉住拒绝（`gates/acc45_probes-da4a842.txt`），这不说明余下情形已闭合。

**含多字节字符的任务表名。** schema 的 `task_record_name` 只能是 ASCII 标识符（`src/core/schema.mbt:1887`），所以这样的名字只能来自没有相等绑定的定义，总被拒绝（撞名时按撞名，否则按钉住）。字符边界的红测试用的是这样的定义；63 字节的正对照只有 ASCII 一例。

**没有在 PostgreSQL 上单独运行的格子。** 关系连接表、框架表作为对方时的各名字（锁定的 collision 文件只在 SQLite 上运行这一块）；迁移的 `setup(install)` 与 `create_migration_baseline`。规则不取方言参数。台账普查第三张表逐格写明。

## 4. 实际投入

- 派发（合并提交 `7c9e4b7`）05:34:26；红测试 `dc56e22` 与修复 `da4a842` 06:14:06；文档与证据 `20af374`；其后是门禁、本文件与运行记录。时刻以 `git log --format=%ci` 为准。
- 复评 c44 预计工作者 75–120 分钟。
- 向主 agent 报告三次并各等到答复（N-67、N-69，以及顾问之后的 N-71）；等待期间继续做不依赖答复的部分。
- 机器时间：native 全量两次；escape-proof 红 24 次、钉住组重跑 2 次、绿 12 次；变体两轮（第一轮 T-3 的写法编译不过，改写后整轮重跑），顾问之后另跑 S-1–S-19；N1–N8 一轮；`ci.sh` 一次；门禁一轮。

## 5. 下一步与请求

- **交验收**：M-04 第 (5a) 步第三次提交。M-04 保持 `开放`；进度量 `ungated-plumbing` 仍为 1（TR-158）。
- **请验收者判定**：
  1. `table_name_key` 的放置已由主 agent 定（N-71），不必再判；
  2. 只取 driver 的三个方法「每个挂接过的控制器都要声明」的收紧（第 3 节）；
  3. `handle_async_return` 里 D-12 原有的核对现在被钉住蕴含、保留未删（第 2 节 N2、N8）。
- **没有未答复的问题。**
