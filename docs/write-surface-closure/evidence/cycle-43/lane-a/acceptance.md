# 验收记录 · 第 43 圈 A 路（M-04 第 (5a) 步）

本文件是第 43 圈 A 路的验收结论。按设计第 6 节「派发的补充」(2)「各路写哪些文件」，它写在本路证据目录，合并后由主 agent 原样拼进验收记录。

**判据来源：**
- `ea8c3ce` 上的验收记录（下称「上一版记录」）A 路一节的「下一步要达成的结果」第 1–3 条与「门禁」；
- `ea8c3ce` 的状态头 `next-step` 与 `retro.md` 最后两条主 agent 的派发记录：本步做第 1–3 条与预期第 1、2 条，另加 A1（账本 N-57 (1)，事实在上一版记录 B 路一节「不阻塞的记录」第 1 条），第 4 条与预期第 3 条留给第 (5b) 步；
- 设计 D-13、F-16、R-10，契约 1 A 类第 (7) 段，契约 3 B 类、C 类，第 6 节 M-04。

工作者提案在同目录 `proposal.md`，工作者的运行记录在同目录 `retro-entry.md`。

第 43 圈 A 路验收者，Claude Opus 5.5（新起）。

**核验对象。** 本路分支 `claude/charming-noyce-71b73c-lane-a` 的 `d9d3633`；`src/` 最后一次改动在 `40ff5e7`，两者的 `src/` 相同。改 `src/` 的提交：红测试 `043a734`、修复 `321fac5`、迁移一侧的红测试 `5fabe8c`、迁移一侧的修复 `8815f70`、补测试 `52e6566` 与 `553378e`、补正 `40ff5e7`。核验都在本角色暂存子目录里 `d9d3633` 的干净克隆上做。

**读序（如实记录）。**
1. 提交号取自派发说明（`ea8c3ce`、`d9d3633`、`ad3a996`、`40ff5e7`），其余用 `git log --format='%h %p'`、`%ci` 与逐个提交的 `git diff --name-only` 取得。逐个提交的文件清单里看到了工作者证据的文件名。
2. 读任务文件「验收者」段、设计与上一版记录，建判据。
3. 本步的 `src/` 差异与四个新测试文件是核验对象，直接读了。CI、红转绿、变体、模块之外的攻击、自己的探针、普查与各门禁都由本角色自跑。`06-new-pub-lines.sh` 的输出里看到了新增两行的编号 HX-144、HX-145。
4. 独立判断写在 `acceptor/01-independent-judgment.md`，连同 `acceptor/` 下的全部输出单独提交为 `7e4004f`。在此之前没有打开 `proposal.md`、`retro-entry.md`、步提交说明、`test-changes.md` 本步的差异、两个台账新条目、`population-additions.md` 新增行的内容与工作者证据目录里的文件。
5. **更正（顾问意见后查出，事实在 `acceptor/03-post-advisor-checks.txt` 第 1 节）。** `01` 第 12 行写「除 `gates.sh` 内部外没有运行 `--stat`」，这句不成立：
   - 在 `7e4004f` 之前，本角色直接运行过三次 `git diff --stat`：五份治理文件，输出为空；`ea8c3ce d9d3633 -- src`，看到了文件名与行数；C2-54 所在文件在 `e225a67..ea8c3ce` 的差异。派发说明禁止带 `--stat` 的命令。
   - 还对 `ad3a996` 的 `docs` 运行过一次 `git grep`，范围包含工作者新写的台账条目与 `test-changes.md`；显示的 20 行都是更早圈的证据。
   - 在暂存子目录之外（`/tmp`）建过两个临时文件，都已删除。
   - 这些是否构成偏离、对独立性有无影响，本角色不自判，交主 agent 与下一次复评。
6. 之后读了这些文件，比对结果写在下文「根因与范围」第 6 条。C2-54 的 D1–D4 四组是在读过工作者材料之后核对的（见「已核验并锁定保留的条目」）；这一点同样交主 agent 与复评判断。
7. 顾问调用在初稿 `ef34355` 之后。按意见补做的核对在 `acceptor/03-post-advisor-checks.txt`，处理见 `retro-entry.md` 本角色一条。

**本圈输出**在 `acceptor/`。`01-independent-judgment.md` 逐条写了命令与对应的输出文件；脚本 `run-probes.sh`（探针 `acc43_probes_test.mbt.txt`）、`mutations43.py`、`outsider43.py` 也在这里。

**结论：不接受。M-04 仍为 `开放`；`next-step` 的 A 路仍指向 M-04 第 (5a) 步，只返工卡片 1。**
- **成立的部分（锁定，见「已核验并锁定保留的条目」）。** D-13 (i) 先红后绿，模块之外的攻击修复前成功、修复后被拒，对照照常硬删除；`hard_delete_host_in_tx` 的两个调用点各有依据；受影响的既有测试恰为 C2-54 一个，第二类裁定成立；A1 在 `attach`、`on_setup`、三个按控制器的引擎函数与迁移三个入口上的拒绝，两库相同，先红后绿；实体名与框架表名的普查；`ci.sh` 退出码 0，82 / 869 / 836；各项不得退化成立。
- **不成立的部分（卡片 1，阻塞）。** 引擎在 `attach` 之后注册、其后没有经过 `on_setup` 的定义，任务表名不经对照。三种时序都复现了，同名实体 `Tk` 的 3 行里删掉 2 行，SQLite 与 PostgreSQL 都是这样：
  - 定义在 `setup` 之后注册，宿主行被删除时，生命周期钩子 `on_mutations_propagated` 对这个名字执行 `DELETE` 与 `UPDATE`；引擎经 `attach` 登记或只经 `register_async_hook` 登记，结果相同；
  - 定义在 `attach` 与一次跳过初始化的 `setup` 之间注册，`on_setup` 不被调用，删除宿主时同上。实测的是 `setup_with_mode(Attach)`；`SetupAcceptanceHook` 返回 `SkipInit` 或 `Handled` 时同样不调 `on_setup`，这一点只读了码（`controller.mbt:2114`–`:2128`），未运行；
  - 定义在 `setup` 之后注册、id 等于控制器里一个同步计算的 id，该计算产出值时钩子 `on_sync_output_produced` 以 `All` 范围对这个名字执行失效 `DELETE`。
  - 派发写明的「同名实体的行不动」在这些路上不成立。

**进度量（M-04，按「派发的补充」(2)「圈与状态头」写在本路）：** `ungated-plumbing(down)`：1 → **1**。本角色在 `d9d3633` 上运行 `evidence/cycle-34/acceptor/m04-initial.sh`：17 个符号只剩 TR-158 `ComputationContext::ensure_group_host_by_key` 未加闸（`acceptor/m04-initial-d9d3633.txt`）。本步关闭的两条路不是这个量的成员。

**对上一圈预期的核对**（上一版记录 A 路「下一圈的预期」；派发把第 3 条移到第 (5b) 步，另加一条）：
1. **命中。** 预期：「第 (7) 段的红测试在修复前的提交上是 `red [test-failure]`，在步提交上是 `green`；应当通过的对照在两边都通过；台账有条目或更新」。
   - `escape-proof.sh src/runtime ea8c3ce 'record patch hard deletion*'`：native、js 都是 3 测 2 败，`red [test-failure]`，两处都是 `(false, 0) != (true, 1)`；对照通过。对 `40ff5e7` 两个目标 3/3，`green`。
   - 台账条目 `docs/escaped-defects/2026-12-22-record-patch-hard-deletion-without-declaration.md`，`fix-commit` 能被 git 解析。
2. **命中。** 预期：「`ci.sh` 退出码 0，测试数在 82 / 857 / 824 上只增不减，或每处减少都有登记；第二类单元在 `test-changes.md` 有处置行」。实测 82 / 869 / 836（`acceptor/ci-summary.txt`），+12 等于四个新文件的测试块数；C2-54 有一节。
3. **不在本步。** R-10 判据的全树运行，派发移到第 (5b) 步。
4. **命中（派发加的一条）。** 预期：「A1 的红测试在修复前的提交上是 red [test-failure]、在步提交上是 green，两库相同」。
   - 引擎一侧：`ea8c3ce` 上 native、js 都是 5 测 4 败，`40ff5e7` 上 5/5。
   - 迁移一侧：去掉引用新符号的名字测试后，`ea8c3ce` 上 3 测 2 败，`40ff5e7` 上 3/3。
   - 两库的测试期望同一个值，都通过。
   - 这条预期按字面命中，但它的测试没有覆盖卡片 1 的时序，见下文。

**预计投入。**
- 工作者：计划 60–120 分钟（含 R-10，派发后移出）。按提交时刻约 52 分钟（派发 `ea8c3ce` 02:17:47，最后一个提交 `d9d3633` 03:09:34）。
- 验收者：计划 50–70 分钟，实际见本路 `retro-entry.md` 本角色一条。

**两路试行的对照量（设计第 7 节 B6）**：本路本步首验接受 0/1，阻塞卡片 1。
- 累计：第 38 圈起的两路轮是 38、40、41、42、43，已满 4 个，本圈作 B6 判定；第 43 圈 B 路验收没有写这一判定。
- 各路各步首验接受 9/10（不计 B 路的 R-10 判据试跑为 8/9）；阻塞卡片每步 0.1（1/10，或 1/9 ≈ 0.11）。
- 基线首验接受 6/8、每步阻塞卡片 0.375（设计第 7 节「对照量」），两项都不比基线差，按 B6 继续两路。
- B 路各圈没有写 B6 行，按「该步只有一份验收结论」计为首验；逐圈来源在 `acceptor/03-post-advisor-checks.txt` 第 6 节。

## 未闭合缺陷

### 卡片 1：引擎在 `attach` 之后注册、其后没有经过 `on_setup` 的定义，任务表名不经对照，经生命周期钩子删改同名实体的行（阻塞）

- **现象（三种时序，都已运行）。**
  - **P3，`setup` 之后注册。** 先 `attach` 引擎（没有定义，或只有不撞名的定义），再 `setup` 控制器，之后 `register` 一个定义：`Property` 目标、宿主实体 `Hst`、任务表名 `Tk`、`orphan_policy = DeleteOnHostDelete`。删掉一行 `Hst` 时，钩子 `on_mutations_propagated` 调 `detach_host_tasks_on_delete_in_tx`（`engine.mbt:360` 起），对 `"Tk"` 执行 `DELETE … WHERE host_record_id = ? AND status IN ('pending','success')` 与 `UPDATE … SET host_record_id = NULL`。实体 `Tk` 有 `host_record_id`、`status` 两列，原有 3 行（`pending`、`done`、`success`），删后只剩 `t2/done`。
  - **P6，在 `attach` 与跳过初始化的 `setup` 之间注册。** 第一个控制器先建好库；第二个控制器 `attach` 引擎（无定义）、`register` 同样的定义、`setup_with_mode(Attach)`。这一模式不调 `on_setup`（`controller.mbt:2114`–`:2128`），删除宿主时结果同 P3。`SetupAcceptanceHook` 返回 `SkipInit` 或 `Handled` 也不调 `on_setup`：只读码，未运行。
  - **P7，`setup` 之后注册、id 与控制器里的同步计算相同。** schema 有一个 `Global` 目标的 `Count(Hst)`，绑定 id `hst_count`。`setup` 之后注册 id 为 `hst_count`、`Global` 目标、任务表名 `Tk` 的定义，然后建一行 `Hst`。该同步计算产出值时，调度器调 `on_sync_output_produced(tx, "hst_count", …)`。引擎在自己的 id 索引里查到这个定义，以 `All` 范围执行 `invalidate_unapplied_in_tx`：`DELETE FROM "Tk" WHERE status IN (…)`，只需要 `status` 一列。结果同上。
- **证据。**
  - P3：`acceptor/probes-40ff5e7.txt` 中三处 `[after] Tk rows: 1 ["t2/done"]`：
    - SQLite，经 `attach` 登记；
    - SQLite，只经公开的 `Controller::register_async_hook` 在 `setup` 之后登记；
    - PostgreSQL（`127.0.0.1:55439` 的隔离库），经 `attach` 登记。
  - P6、P7：`acceptor/probes2-40ff5e7.txt`，SQLite 与 PostgreSQL 都是 `[after] Tk rows: 1 ["t2/done"]`。
  - 对照：三者都改用默认任务表名，分别报 `no such table: _AsyncTask_Hst_name` 或 `no such table: _AsyncTask_hst_count`，`Tk` 三行都在。
  - `ea8c3ce` 上结果相同（`acceptor/probes-ea8c3ce.txt`、`acceptor/probes2-ea8c3ce.txt`）。
  - 复现：脚本 `acceptor/run-probes.sh <提交> <输出>`，探针源码 `acceptor/acc43_probes_test.mbt.txt` 的 `acc_p3`、`acc_p6`、`acc_p7`。
- **根因机制 · 模块。** 手工注册表遗漏 · `src/async_computations`。
  - 不变量「引擎对任务表的语句不落在别的表上」是按入口逐个补检查实现的：`attach`、`on_setup`、`invalidate_unapplied_tasks`、`handle_async_return`、`cleanup_async_tasks`。
  - `attach` 之后注册的定义只在 `on_setup` 被调用时才受检查，而 `on_setup` 不一定在注册之后发生：`setup` 已经跑过，或这次 `setup` 跳过初始化。
  - 三个生命周期钩子方法（`on_sync_output_produced`、`on_async_scheduled`、`on_mutations_propagated`）也到达任务表语句，没有进入这张清单。
    - `on_mutations_propagated` 按宿主实体名遍历全部 `Property` 定义；
    - `on_sync_output_produced` 按计算 id 在引擎自己的索引里查。
    - 两者都不经控制器的注册。
  - 台账 A1 条目的类别普查表（`docs/escaped-defects/2026-12-22-async-task-table-name-collides-with-another-table.md`）与 `09-a1-same-class-census.txt` 第 C 节，列的是取 `require_entry` 的公开方法，不含钩子方法。普查表因此漏了这些路，同时属「证据归属或范围误差」。
- **能否在任务基线上复现。** 能：`ea8c3ce` 上三种时序都已运行复现；`register`、两个钩子方法与 `setup_with_mode` 的这一部分本步未改。
- **逃逸证明。** 工作者在步提交上运行的验收命令（`ci.sh`、三个过滤的 `escape-proof.sh`、16 个变体）都看不到它。
  - 新测试里「`attach` 之后注册」的一例，只覆盖注册之后跟着一次完整 `setup` 的时序，由 `on_setup` 拒绝。
  - 没有一个测试在注册之后不经 `on_setup`、再经钩子到达任务表。
  - 工作者的变体逐个去掉已有的检查点，不检验检查点清单本身是否完整。
- **逃逸类别。** B 用例不足，B1 缺维度。缺的维度：注册相对 `setup` 的时序、`setup` 的模式、定义 id 与控制器计算 id 是否相同、引擎的登记方式。补救按「同类一次处理」：不是只补这几例，而是由「引擎里哪些路径对任务表执行语句」的检索列全，逐条写出它怎样被覆盖。
- **同类普查（本角色做到的范围）。**
  - `on_mutations_propagated`：P3、P6 已运行复现。
  - `on_sync_output_produced`：P7 已运行复现。
  - `on_async_scheduled`：只读码，未核实。它按控制器给的 id 在引擎索引里查定义并插入任务行；要到达它，控制器里须有一个输出 `AsyncScheduled`、id 等于某个晚注册定义的 handle，本角色没有构造出这样的运行。
  - 只取 driver 的 `list_tasks`、`find_task`、`complete_task_as_worker` 是工作者提的问题 1，不在本卡（见「不阻塞的记录」第 2 条）。
- **复现与结构性修改。** 本卡与第 42 圈 B 路的 A1 违反的是同一条规则（任务表名不得等于别的表的物理名），本步修了其中按入口列出的部分。漏检的原因是同类普查从「谁取 `require_entry`」出发，而钩子方法不取它，`on_setup` 的检查也假定注册总在一次完整 `setup` 之前。这次要求普查从「谁执行对任务表的语句」出发列全，见「下一步要达成的结果」。
- **阻塞判断与依据。** 阻塞。派发写明的结果是「同名实体的行不动」，本卡在步提交上给出了同名实体的行被引擎删改、可复现的运行；所在内容正是本步要修复的对象（概念 8 第一条），由本步要关闭的缺陷延续而来。

### 已核验并锁定保留的条目

返工不改下列部分，续验只复核卡片 1 的改动与受它牵连的台账、测试清单行：
- **D-13 (i)。** `scheduler.mbt` 本步的改动；`src/runtime/record_patch_hard_deletion_declared_test.mbt` 三个测试；`hard_delete_host_in_tx` 两个调用点的依据（`scheduler.mbt:1431` 记录补丁，键须在目标属性里；`:1617` 目标即 `_isDeleted_`）；台账 D-13 条目。该条目本角色在顾问意见后读了全文并核了字段，见 `acceptor/03-post-advisor-checks.txt` 第 5 节。
- **C2-54 的第二类裁定。** `test-changes.md`「M-04 第 (5a) 步：C2-54」一节的 5 组：D5 一组本角色在独立判断里先于读工作者材料裁定（断言不改，行为在声明 `_isDeleted_` 的合法写法上仍被断言，未声明一侧由新测试断言）；D1–D4 四组本角色在读过工作者材料后对照 `e225a67` 第 1036–1122 行原文核对，处置与理由成立。5 个判断。
- **A1 已有的检查与测试。** `task_table_collision` 的比较规则与名单（本角色由全树 `CREATE` 与 `*_table_name` 常量独立派生的对象与名单一致）；`attach`、`on_setup`、`invalidate_unapplied_tasks`、`handle_async_return`、`cleanup_async_tasks` 与迁移 `setup`、`migrate`、`create_migration_baseline` 的拒绝；四个新测试文件现有的 12 个测试块。
- **普查（实体名能否等于框架表名）。** 本角色与工作者各跑一次，结论相同：能（下文「不阻塞的记录」第 1 条）。
- **HX-144、HX-145 两行。** 归类栏「未归类」，裁定步 M-04 第 (8) 步，位置与读码事实与源码一致。卡片 1 的返工若改变这两个符号或新增公开符号，按契约 1 B (5) 更新或补行。
- **M-05 的锁定部分本步未改。** 划分（C1-001–C1-273、C2-01–C2-66）、筛选表、C2-01–C2-06 与 C2-65 的处置；`test-changes.md` 本步只加 C2-54 一节与「新增测试文件」四行。

### 不阻塞的记录

1. **实体名可以等于框架表名（普查结果）。**
   - 本角色用 12 个名字各建一个实体：10 个框架表名（含 `_axiom_id_seq`）、`__axiom_shadow_X`、`_AsyncTask_x`。`Schema::compile` 全部接受，物理表名就是实体名，SQLite 上 `setup` 全部成功（`acceptor/probes-*.txt` 的 P4）。
   - 工作者的普查（`03-census-entity-framework-names.txt`）另有「实体名等于默认任务表名」「实体名等于另一关系的连接表名」两例，同样被接受。
   - 后果是同类撞名的另一对对象：框架表用 `CREATE TABLE IF NOT EXISTS`，先建的一方占有这张表。本步的要求只是普查并存输出，已做到。是否另立一项由主 agent 定（工作者提案第 4 节问题 2）。
2. **工作者问题 1：只取 driver 的三个引擎方法。** `list_tasks`、`find_task`、`complete_task_as_worker` 不经控制器，看不到 schema。
   - 本角色的事实核对，只读了码、未运行：调用它们要有 `&DatabaseDriver`，即应用自己建的 driver；`Controller::driver()` 已加闸。持有 driver 的应用本来就能执行任意 SQL，所以这三处不给应用新增越出的写。它们的语句错误地落在别的表上，仍是与 A1 同类的稳健性问题。
   - 与卡片 1 的区别：卡片 1 的语句由控制器自己的写（删宿主、同步计算产出值）经钩子触发，应用不持有 driver 也会到达；这三处只有持有 driver 的调用方才能到达。
   - 判断：不阻塞本步。做法与是否在本任务内做，由主 agent 按「对话边界」定。卡片 1 的返工不以它为前提。
3. **「在任何 DDL 之前」的取舍（概念 4，本圈取舍，写入本记录）。** 在 `attach` 之后、`setup` 之前注册的一路上，成立的是「在任何任务表 DDL 之前」：`setup` 先建实体表与框架表，再调钩子，`on_setup` 才拒绝。工作者如实写明了这一点，第五个测试断言了全部表。
   - 取舍后的口径：撞名时，异步引擎与迁移引擎都不执行任何以该任务表名为对象的 DDL 或 DML；控制器为 schema 自己的实体、关系与框架表执行的 DDL 不在此限。
   - 依据：派发这一句保护的结果是「同名实体的行不动、两库相同」。第 42 圈 B 路探针里，PostgreSQL 的报错来自任务表的索引语句落在实体表上，那是以任务表名为对象的 DDL。控制器建自己的表不以任务表名为对象，不会落在别的表上。这一取舍只改证明方法，不改应覆盖的对象：卡片 1 的三种时序都在这个口径之内。
   - 证据位置：工作者 `async_task_table_collision_test.mbt` 第五个测试（断言全部表），以及本角色 `acceptor/probes-*.txt` 的 P1、P5。
   - 下一圈按这一口径二元判定（「下一步要达成的结果」第 1 条）。若返工在注册时就拒绝，这一路会提前到任何 DDL 之前，也满足该口径。
4. **迁移重算对 `RecordPatch` 不做键检查**（`recompute_executor.mbt:2858`，以铸造的能力整体 `update_in_tx`）。补丁里的 `_isDeleted_` 在调度器里是硬删除，在迁移重算里是一次列写；补丁写未声明的列在迁移一侧不被拒。本角色与工作者独立地都记了这一点。它不调用 `hard_delete_host_in_tx`，不在 D-13 (i) 之内；该函数已在 D-19 的 P1 输出里（第 22、25 圈），交第 (6) 步（D-19）与第 (8) 步的裁定参考。
5. **迁移引擎一侧超出派发的字面范围。** 派发与第 42 圈 B 路的探针只走异步引擎，工作者按同类普查查出迁移引擎从 schema 取同一个名字建表并执行失效 `DELETE`，一并修了，先红后绿。本角色同意，这是同一条规则的另一条路。由此新增公开函数 HX-144，异步包按值列出迁移包的四个表名，由迁移包的白盒测试防漂移（本角色的变体 A10 证明它能抓到）。
6. **`gates.sh` 中「rules 1-3 与 rules 1-5 不同的文件数」一行由 106 变为 107。** 它不在 (i)–(iv) 之内，与工作者在 `52e6566`、`40ff5e7` 上的输出相同。
   - 本角色在 `bash -c` 下复算出 107 个文件（`acceptor/rules13-vs-15-d9d3633.txt`；初稿在 zsh 下复算得 0，是 zsh 不对 `$L` 分词）。
   - 新增的一个是本步新建的 `src/runtime/record_patch_hard_deletion_declared_test.mbt`：它用 `TestWriter`，规则 4、5 会改写它。不影响 (i)–(iv)。
7. **`create_migration_baseline` 的红只证明错误种类变了。** 工作者已写明：修复前它在空库上也报 `SchemaSuperset`。本角色的 P5 与此一致；`setup(install)` 一例是实质的红（修复前建出了表）。
8. **迁移失效旧任务表一行（台账 A1 条目普查表第二个 `debt`）。** 迁移按数据库里上一份 manifest 记下的旧任务表名执行失效 `DELETE`（`recompute_executor.mbt:1688` 起），旧名字等于新 schema 里某个新实体的表名时不被拒。
   - 判断：不阻塞本步。
   - 依据：派发对 A1 的要求是「异步任务表名」（当前 schema 或引擎声明的名字）不得等于同库别的表，本步按入口与卡片 1 补齐的正是这一方向。这一行是反方向：新 schema 的实体名占用了旧 schema 拥有的表名，与「实体名可以等于框架表名」是同一缺口（第 1 条）；派发对该缺口只要求普查。
   - 本角色没有运行这一路，行是否真被删掉未核实。交主 agent，与工作者问题 2 一并定。
9. **台账 A1 条目的 `fix-commit` 是 `40ff5e7`。** 卡片 1 的返工若改动产品代码，`fix-commit` 与类别普查表随之更新，条目在返工被接受之前不应视为已关闭。

## 根因与范围

本步修复两条缺陷，各有台账条目（`tier: full`，`closed`）：
- D-13 (i)：`mechanism: admission-policy`，`module: runtime`；同机制连本条 7 条（`grep -l` 实测 7）。
- A1：`mechanism: ddl-generation`，`module: async_computations, migration`；逃逸类别 B1。

本角色核对过：两个 `fix-commit` 都能被 git 解析为提交；`issue: #23` 与本任务其余条目一致；按 P-13 不开 issue。

**判据。** 上一版记录 A 路「下一步要达成的结果」第 1–3 条与「门禁」中「不得退化」各条；派发加的 A1；本文件开头列出的设计条目。

**逐条结果。**

1. **D-13 (i) 先红后绿，有对照。成立。**
   - 红转绿：见上文「对上一圈预期的核对」第 1 条（`acceptor/escape-d13-*.txt`）。
   - 模块之外（契约 1 A 类第 (7) 段，`acceptor/outsider43.py`，输出 `outsider43-<提交>-<目标>.txt`）：宿主行经 `Controller::dispatch` 写入。`ea8c3ce` 上 A7 的行被硬删除（1 → 0）；`40ff5e7` 上第二次 `setup` 报 `ComputationFailed`，行还在。对照 C7（实体声明 `_isDeleted_`、目标列出它）两边都硬删除。native、js 相同。
   - 变体 D1（放回豁免）被两个红测试抓到（`acceptor/mutations-40ff5e7.txt`）；工作者另有 D13-b（去掉经补丁的硬删除）被对照抓到。

2. **`hard_delete_host_in_tx` 的调用点各有依据。成立。**
   - 非测试调用点 2 个，与设计期相同：`scheduler.mbt:1431`（记录补丁，补丁的每个键含 `_isDeleted_` 都须在目标属性里）；`:1617`（`Property` 目标且属性就是 `_isDeleted_`，目标即声明）。
   - 不调用它的同类位置：迁移重算的 `_isDeleted_` 值输出自带删行，依据同第二处；迁移重算的 `RecordPatch` 见「不阻塞的记录」第 4 条。
   - 工作者的依据（提案第 2 节、台账普查表）与此一致。

3. **受影响的既有测试按第二类裁定。成立。**
   - 恰为 1 个单元 C2-54：把 `ea8c3ce` 的测试文件放回修复后的源码上，runtime 包 109 测 1 败，就是它（`acceptor/old-v2-test-on-fixed-src.txt`）。
   - 改动 3 行声明，不落在断言行；裁定见「已核验并锁定保留的条目」。

4. **A1。部分成立，卡片 1 不成立。**
   - 成立的部分：P1、P2、P5 与先红后绿，见 `acceptor/01-independent-judgment.md` 第 5、6 条。迁移的名字测试在 `ea8c3ce` 上不改动运行是 `red [compile-failure]`（`acceptor/escape-a1mig-unmodified-ea8c3ce-native.txt`），迁移一侧实质的红是去掉该文件后的 `test-failure`。
   - 不成立的部分：P3、P6、P7，见卡片 1。
   - 名单的完整性：本角色独立派生的对象与工作者 `15-physical-names-reconciliation.txt` 的对账结论相同。
   - 13 个变体全部被抓到。工作者的 16 个变体与本角色的大体对应，结论相同；本角色另有 A10（名单少一个迁移表名）。
   - 普查：见「不阻塞的记录」第 1 条。

5. **「不得退化」。成立。** 都在 `d9d3633`（`src/` 同 `40ff5e7`）上：
   - `ci.sh` 退出码 0，之后工作树无差异。
   - 第 38 圈 `gates.sh`：与第 42 圈 `gates38-on-4f36b1c.txt` 比，(i)–(iv) 只差暂存路径；`.mbti` 差异恰为本步两行；新增 pub 行 85，缺失 0；反向比对 identical 35、differ 107 不变，new 8 → 12；唯一的 `[exit 1]` 与上一圈相同。
   - `outsider_ts.py` 两个目标 4/4；第 34 圈 `outsider.py` 两个目标 13 例失败 0；`outsider41.py` 两个目标 4/4；`outsider42.py` 两个目标 x 包 4/4、y 包 2/2。
   - `body_cmp.py aefaae5 d9d3633` 与第 42 圈逐字节相同，末行「methods differing or unknown: 1」。
   - `07-ungated-storage-symbols.sh` 为 0；五种泄漏形态 0（`gates.sh` 的 D-02 一节）。
   - B (7) 上溯：铸造点 358 不变，按所在函数只有行号移动；不在人口文件里的公开函数仍只有 `ManagedRuntime::close`、`Controller::build_source_map`。
   - D-11 (ii)(iii) 的六个测试与 D-12 的八个测试在 `ci.sh` 中通过。
   - `population.md`、`README.mbt.md` 本步未改。

6. **工作者的提案与记录。** 在 `7e4004f` 之后读。
   - 与本角色一致的：D-13 的红转绿与对照、两个调用点的依据、C2-54 恰为 1 个且 109 测 1 败、A1 的红转绿（工作者引擎一侧当时 4 测 3 败，第五个测试后加并单独证明红，本角色用最终的 5 个测试对 `ea8c3ce` 是 5 测 4 败）、迁移一侧的红转绿（工作者对 `321fac5`，本角色对 `ea8c3ce`）、CI 计数、普查结论、新增 pub 行与 B (7)。
   - 工作者没有的：卡片 1（`attach` 之后注册、其后不经 `on_setup`，经钩子）；模块之外的 A (7) 攻击（工作者的红证明在包内）。
   - 工作者条目的四条偏离都已回应：迁移一侧超出字面范围见「不阻塞的记录」第 5 条；红证明从工作区运行，本角色在干净克隆上复跑，结论相同；第五个测试晚于修复，本角色以最终测试对 `ea8c3ce` 复跑；脚本从 `git archive` 取树，不动工作区。
   - 提案第 4 节的两个问题与五条观察：问题 1、2 见「不阻塞的记录」第 2、1 条；迁移重算的 `RecordPatch` 见第 4 条；PostgreSQL 上按不分大小写拒绝、迁移表名按值列出、`create_migration_baseline` 的红、`from_schema` 每次重建的代价，本角色核对过事实，不另作要求。
   - 提案第 1 节写 C2-54 的处置「都是留在测试支撑入口」，D5 写「夹具改为如实声明」，与本角色对 D5 的表述（留在保留的入口，夹具改为声明）实质相同。
   - 工作者条目中的提交时刻与 `git log --format=%ci` 一致。

## 下一步要达成的结果

**A 路（改 `src/`）：M-04 第 (5a) 步返工，只做卡片 1。**
- 依据：本文件卡片 1；派发对 A1 的要求（`ea8c3ce` 的 `next-step`）；任务文件「同类一次处理」「复现与结构性修改」。
- 遵守「验收的范围与局部保留续验」：不改「已核验并锁定保留的条目」，续验只复核卡片 1 的改动与受它牵连的台账、`test-changes.md`、`population-additions.md` 行。
- 模型：Opus 5.5 high。

要成立的不变量与完成条件：
1. **引擎对任务表执行的每一条语句都不落在实体表、关系连接表或框架表上。**
   - 范围：
     - 注册时机：定义在 `attach` 之前、在 `attach` 与 `setup` 之间、在 `setup` 之后注册；
     - `setup` 的模式：完整初始化，或跳过初始化（`setup_with_mode(Attach)`；`SetupAcceptanceHook` 返回 `SkipInit` / `Handled`）；
     - 定义的 id：与控制器里某个计算的 id 相同或不同；
     - 引擎的登记方式：经 `attach`，或只经 `Controller::register_async_hook`；
     - 两库。
   - 名字撞上时，同名实体的行不动。
   - 口径按「不阻塞的记录」第 3 条的取舍：撞名时不执行任何以该任务表名为对象的 DDL 或 DML。
2. **先交红测试，再修。** 卡片 1 的 P3、P6、P7（`acceptor/acc43_probes_test.mbt.txt` 的 `acc_p3`、`acc_p6`、`acc_p7`）可移作红测试：在 `40ff5e7` 上 `escape-proof.sh` 为 `red [test-failure]`，返工提交上 `green`，SQLite 与 PostgreSQL 都有；另有不撞名的正对照。
3. **同类普查从「谁执行对任务表的语句」出发列全。** 用一条检索命令列出引擎里对任务表执行语句的全部函数，包括三个生命周期钩子方法，逐条写明它怎样被覆盖、或为什么到达不了。更新台账 A1 条目的类别普查表与 `fix-commit`。工作者问题 1 的三个只取 driver 的方法照旧列为 `debt`，等主 agent 定。
4. 若改变公开签名或新增公开符号，按契约 1 B (5) 在 `population-additions.md` 更新或补行。

**下一圈的预期**（二元可判）：
1. 卡片 1 的红测试覆盖三种时序（`setup` 之后注册、注册后跳过初始化的 `setup`、id 与控制器同步计算相同），在 `40ff5e7` 上是 `red [test-failure]`，在返工提交上是 `green`，SQLite 与 PostgreSQL 相同；去掉新加的检查的变体被它抓到。
2. `ci.sh` 退出码 0，测试数在 82 / 869 / 836 上只增不减；本步已有的 12 个新测试块与 C2-54 照旧通过。
3. 台账 A1 条目的普查表列出三个生命周期钩子方法，每行有状态。

**预计投入。**
- 工作者 30–60 分钟：红测试与对照、修复、普查表与台账更新、`ci.sh` 与相关门禁。
- 验收者 30–45 分钟：`escape-proof.sh` 复跑、P3、P6、P7 探针复跑、变体、普查表逐行核对、`ci.sh` 与不得退化各条。

**交主 agent 的事项**（不是本步的完成条件）：
- 工作者提案第 4 节的两个问题（只取 driver 的三个引擎方法；实体名可以等于框架表名），见「不阻塞的记录」第 2、1 条；迁移失效旧任务表一行与问题 2 同一缺口，见第 8 条。
- 本角色读序上的更正（`--stat` 三次、一次 `git grep`、暂存目录之外的临时文件），见开头「读序」第 5 条，是否构成偏离交主 agent 与下一次复评。
- 迁移重算对 `RecordPatch` 不做键检查，交第 (6) 步（D-19），见「不阻塞的记录」第 4 条。
- 第 (5b) 步（事件通道按 R-10 处置与预期第 3 条）照派发，等 B 路的 R-10 判据试跑被接受；它与本步的返工改动的文件可能相交（`engine.mbt`），先后由主 agent 排。

## 门禁

- **不得退化**（M-04、M-05 各步的提交上）：
  - `bash scripts/ci.sh` 退出码 0，测试数 82 / 869 / 836 只增不减，减少的须逐个登记；
  - `moon info && moon fmt` 之后工作树无差异；
  - 测试支撑边界：`evidence/cycle-38/lane-a/gates.sh <步提交> <暂存目录>` 的 (i)(iii) 与本圈 `acceptor/gates38-on-d9d3633.txt` 除暂存路径外相同，(ii)(iv) 除 `.mbti` 行号外相同；`python3 -B evidence/cycle-38/lane-a/acceptor/outsider_ts.py <仓库> <步提交> native|js <工作目录>` 两个目标 4/4；
  - 非内部 `.mbti` 中不再出现 `Controller` 的七个直写方法与 `ManagedRuntime` 的两个转发；
  - `python3 -I evidence/cycle-40/lane-a/acceptor/body_cmp.py <仓库> aefaae5 <步提交>`：末行「methods differing or unknown: 1」，唯一差异是 `delete_relation` 块尾一个空行；
  - `@kernel.Cap` 的五种泄漏形态为 0，`evidence/cycle-25/gate/07-ungated-storage-symbols.sh` 为 0，`evidence/cycle-34/outsider.py` 两个目标 13 例失败 0；
  - `Controller::register_computation` 与 `ComputationRegistry::register_handle` 带 `@kernel.Cap`；第 41 圈 `acceptor/outsider41.py` 两个目标 4/4；第 42 圈 `acceptor/outsider42.py` 在步提交上 x 包 4/4、y 包 2/2；
  - D-11 (ii)(iii) 的六个测试、D-12 的八个测试、D-13 (i) 的三个测试与 A1 的九个测试照旧通过；本圈 `acceptor/outsider43.py` 在步提交上 A7 被拒、行还在，C7 硬删除；
  - B (7) 上溯（`evidence/cycle-38/lane-b/b7/trace.sh`）不在人口文件里的公开函数不多于 `ManagedRuntime::close`、`Controller::build_source_map` 两个，新增的铸造点逐处说明；
  - `06-new-pub-lines.sh` 缺失 0；`population.md` 只经生成器改写；
  - 锁定的划分（C1-001–C1-273、C2-01–C2-66）、筛选表、C2-01–C2-06、C2-65 与 C2-54 的处置不改；
  - README 只经交互派发写入，不出现 `@test_support`、`TestCap`、`@kernel.Cap`。
- **当前应红：**
  - 卡片 1：`acceptor/run-probes.sh 40ff5e7 <输出>` 中 P3 三处、P6 两处、P7 两处 `[after] Tk rows: 1`；
  - `m04-initial.sh` 报 `ungated 1`（TR-158，按 D-11 (iv) 在 M-04 第 (6) 步处置）。
- **完成应绿：**
  - M-04 第 (5a) 步返工：上面「下一圈的预期」三条；
  - M-04 第 (5b) 步：上一版记录 A 路「下一步要达成的结果」第 4 条与预期第 3 条（R-10）；
  - M-04 第 (6) 步与第 (8) 步起各步：照设计第 6 节 M-04。
