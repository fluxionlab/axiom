# 验收记录 · 第 45 圈 A 路（M-04 第 (5a) 步返工的续验）

本文件是第 45 圈 A 路的验收结论。按设计第 6 节「各路写哪些文件」，它写在本路证据目录，合并后由主 agent 原样拼进验收记录。

**判据来源：**
- 本路 `evidence/cycle-43/lane-a/acceptance.md`（上一圈本路验收结论）：卡片 1、「已核验并锁定保留的条目」、「不阻塞的记录」第 3 条的口径、「下一步要达成的结果」第 1–4 条、三条预期与「门禁」；
- 设计状态头 `next-step` 的 A 路一段；账本 N-60 (2)、N-61 (1)(2)(3)、N-62 (2)；
- 任务文件「验收的范围与局部保留续验」（可执行门禁主导的步：复跑受影响的自动化测试与门禁，人工对抗审查聚焦未闭合卡片、本次差异与受影响的跨模块接口）。

工作者提案在同目录 `proposal.md`，工作者的运行记录在同目录 `retro-entry.md`。

第 45 圈 A 路验收者，Claude Opus 5.5（新起）。

**核验对象。** 本路分支的 `0054564`（主 agent 的合并提交，`src/` 与 `04e0447` 相同）。改 `src/` 的返工提交：红测试 `d8dd70e`、`6306473`、`558037e`，修复 `e86b4ba`、`e550800`，补测试 `04e0447`。提案提交 `236f925`，父提交 `b46611a`。核验都在本角色暂存子目录的两个干净克隆上做：`0054564` 一份跑 `ci.sh` 与门禁，`04e0447` 一份跑探针、红转绿与变体。

**读序。**
1. 提交号取自派发说明，另用 `git log --format='%h %p %ci %s'` 与逐个提交的 `git diff --name-only` 核对。
2. 读任务文件「验收者」段、设计契约 1 C 类读入步骤、上一圈本路验收结论与账本 N-60–N-62，建判据。
3. 返工的 `src/` 差异与三个新测试文件是核验对象，直接读了。运行过一次 `git diff --stat 2bd8f36 04e0447 -- src`，看到文件名与行数，按复评 c42 不算偏离。对 `2bd8f36`（返工之前）的两个人口文件运行过一次 `git grep`，查被删的公开 `impl` 是不是人口行。
4. 独立判断写在 `acceptor/01-independent-judgment.md`，连同 `acceptor/` 下的输出单独提交为 `95e6200`。在此之前没有打开：
   - `proposal.md`（含 `b46611a` 树上的初稿）与 `retro-entry.md`；
   - 工作者证据目录里的文件，只看到了文件名；
   - 提交正文；
   - 台账 A1 条目、`test-changes.md`、`population-additions.md` 本步的改动。
5. 之后读了这些文件与 `src/` 提交的正文，比对结果在下文「根因与范围」第 7 条。
6. 暂存文件都在本角色子目录 `c45a-acceptor` 内，没有用 `/tmp`。

**本圈输出**在 `acceptor/`。`01-independent-judgment.md` 逐条写了命令与对应的输出文件；可复跑的脚本有：
- `run-probes.sh`，探针源码 `acc45_probes_test.mbt.txt`，外部编译探针 `acc45_compile_probe_test.mbt.txt`；
- `mutations45.py`；
- `run-gates.sh`。

**结论：接受。卡片 1 闭合；M-04 仍为 `开放`（第 (5b)、(6)、(8) 步未做）；A 路下一步是 M-04 第 (5b) 步。**
- 卡片 1 的三种时序，连同上一圈列出的全部维度，在返工上都被拒绝，同名实体的行不动，两库相同，先红后绿：
  - 维度有注册时机、`setup` 模式（含 `SkipInit` / `Handled`）、id 相同、登记方式与两库。
  - 维度之外还有 N-61 的三项：(1) 迁移按上一份清单的任务表名，(2) 钩子按控制器绑定，(3) 只取 driver 的方法。
- 普查从「谁执行对任务表的语句」出发，本角色独立列出 29 处，每处的准入都已核对。异步引擎一侧全部落在 `admission_refusal` 一处，迁移一侧全部在规划或入口的同一规则之后。
- 十个变体全部被抓到。「不得退化」各条成立。
- N-61 (3) 的余下情形不阻塞，见「不阻塞的记录」第 1 条。
- 有一处登记文件的编号错误，不阻塞，写进下一步：工作者把 N-61 的三个分项编号排错了，见「不阻塞的记录」第 2 条。

**进度量（M-04，按设计第 6 节「圈与状态头」写在本路）：** `ungated-plumbing(down)`：1 → **1**。本角色在 `0054564` 上运行 `evidence/cycle-34/acceptor/m04-initial.sh`，17 个符号只剩 TR-158 `ComputationContext::ensure_group_host_by_key` 未加闸（`acceptor/m04-initial-04e0447.txt`）。本步关闭的路径不是这个量的成员。

**对上一圈预期的核对**（上一圈本路验收结论「下一圈的预期」）：
1. **命中。** 预期：「卡片 1 的红测试覆盖三种时序（`setup` 之后注册、注册后跳过初始化的 `setup`、id 与控制器同步计算相同），在 `40ff5e7` 上是 `red [test-failure]`，在返工提交上是 `green`，SQLite 与 PostgreSQL 相同；去掉新加的检查的变体被它抓到」。
   - `escape-proof.sh src 40ff5e7 'async task table late registration*'`：native、js 都是 8 测 5 败，`red [test-failure]`。`04e0447` 上两个目标都是 8/8（`acceptor/escape-late-*.txt`、`green-late-*.txt`）。
   - 七条路径都是两库，含三种时序与 `SkipInit`、`Handled`、`on_async_scheduled`。
   - 本角色的 P3、P6、P7 探针：`40ff5e7` 上两库都只剩 `t2/done`，返工上两库都被拒、三行都在（`acceptor/probes-*.txt`）。
   - 变体 M1–M3、M7 去掉钩子的准入，都被抓到。
2. **命中。** 预期：「`ci.sh` 退出码 0，测试数在 82 / 869 / 836 上只增不减；本步已有的 12 个新测试块与 C2-54 照旧通过」。实测退出码 0，82 / 880 / 847（`acceptor/ci-summary.txt`），全部通过。
3. **命中。** 预期：「台账 A1 条目的普查表列出三个生命周期钩子方法，每行有状态」。
   - 条目的类别普查表列了 `on_sync_output_produced`、`on_async_scheduled`、`on_mutations_propagated`（作为到达入口，标 †），状态都是 covered。
   - 另列 `on_setup`、`attach`、经 `register_async_hook` 登记（不可表达）、只取 driver 的三个方法（「余下情形未闭合，是否阻塞由验收者判」）与迁移的旧清单一行。
   - `fix-commit` 为 `e550800…`，能被 git 解析。

**预计投入。**
- 工作者：计划 30–60 分钟，按提交时刻约 52 分钟（派发 `2bd8f36` 03:44:01，最后一个提交 `236f925` 04:36:14）；其间范围两次扩大（迁移一路的更正与 N-61）。
- 验收者：计划 30–45 分钟，实际见本路 `retro-entry.md` 本角色一条。

**两路试行的对照量（设计第 7 节 B6）。** 本圈是返工后的续验，不是首验，不改变首验接受率（各路各步 9/10，见第 43 圈本路结论）。第 45 圈 B 路的结论由该路验收者写。

## 未闭合缺陷

无阻塞的实现缺陷。

**卡片 1（第 43 圈）：闭合。** 依据见「根因与范围」第 1–6 条。闭合的证据：
- 红转绿：`acceptor/escape-*.txt`、`green-*.txt`。
- 两个版本上的探针：`acceptor/probes-40ff5e7.txt`、`probes-04e0447.txt`。
- 变体：`acceptor/mutations45-04e0447.txt`。

### 已核验并锁定保留的条目

第 (5b) 步改 `engine.mbt`（事件通道），不得改动下列部分的行为。续验时只复核这些条目所受的牵连：
- **第 43 圈锁定的条目照旧**：
  - D-13 (i)（`scheduler.mbt` 的改动、三个测试、两个调用点的依据）；
  - C2-54 的第二类裁定；
  - 实体名与框架表名的普查；
  - M-05 的锁定部分。
- **A1 与卡片 1 的修复**：
  - 准入规则 `admission_refusal`，以及它在全部 29 处语句位置之前的调用；
  - `ControllerBoundHook` 与「引擎不实现 `AsyncTaskLifecycleHook`」；
  - 迁移 `require_distinct_async_task_tables(schema, previous?)` 及其在 `plan_migration_schema` 开头的调用；
  - A1 与卡片 1 的五个测试文件共 20 个测试块（`async_task_table_collision_test.mbt` 5 个、`async_task_table_collision_migration_wbtest.mbt` 3 个、`async_task_table_migration_names_wbtest.mbt` 1 个、`async_task_table_late_registration_test.mbt` 8 个、`async_task_table_retired_name_migration_wbtest.mbt` 3 个；D-13 (i) 的 3 个在上一项）；
  - 台账 A1 条目的普查表。
- **人口文件**：
  - HX-144、HX-145 的位置更新与新增的 HX-146；
  - `test-changes.md` 新增的两行；
  - 编号错误一处待改，见「不阻塞的记录」第 2 条。

### 不阻塞的记录

1. **只取 driver 的三个方法，传入引擎从未绑定过的库的 driver（N-61 (3) 的余下情形）。**
   - 事实（本角色 P9 (b)，工作者 `12-probe-driver-only-unbound.txt` 与之一致）：
     - 引擎只 `attach` 到库 A，对库 B（实体 `Tk`）调用。语句落在 B 的 `Tk` 上。
     - `complete_task_as_worker(1)` 被接受，影响 0 行，因为实体 `id` 是文本 `rec_N`。
     - `list_tasks` 解码失败。B 的三行不变。
   - 判断：不阻塞本步。依据：
     - 三个方法的签名里没有可核对的 schema；改为绑定控制器是对外部 worker 接口的改动，N-61 (3) 已写明不在本步。
     - 能到达这一情形的调用方持有那个库的原始 driver，本来就能执行任意 SQL；引擎没有替它新增越出的写。卡片 1 的路径不同：它由控制器自己的写经钩子触发，不需要持有 driver。
     - 框架表名不论绑定与否都在核对名单里。实测中整数 `id` 条件不改动实体与连接表的行。
   - 是否另立一项（例如外部 worker 接口改为按控制器绑定），由主 agent 定。台账普查表如实写为「余下情形未闭合」，与本判断不冲突。
2. **N-61 分项编号排错（登记文件的引用错误，「证据归属或范围误差」）。**
   - 账本 N-61 的分项是：(1) 迁移按上一份清单的任务表名，(2) 钩子按控制器绑定，(3) 只取 driver 的方法。
   - 工作者的提案、运行记录与下列登记文件把它们排成了 (1) 钩子、(2) 只取 driver、(3) 迁移：
     - 台账 A1 条目第 28、40、41、59、63 行；
     - `population-additions.md` HX-146（「账本 N-61 (1)」）；
     - `test-changes.md` 第 745、746 行。
   - 各处写的内容本身正确，读者能据内容对上，所以不阻塞；但这些是会被后续角色引用的登记，写进下一步改正。
3. **迁移的拒绝面。** 上一份清单的任务表名等于新 schema 的实体、连接表或框架表名时，迁移整体被拒。本角色认为这是失败关闭：旧表仍在库里，新实体的建表会被跳过（(e1)），没有不丢数据又能继续的做法。
   - 本角色的 P10b 用正常的 v1 → v2 迁移（去掉异步绑定、新增实体 `Tk`）造出了 (e2)：`40ff5e7` 上两库都把 `Tk` 的 pending、success 两行删掉，返工上两库都在 `generate_migration_diff` 与 `migrate` 被拒。
   - 所以 (e2) 的起始状态不必经 `save_migration_manifest`，普通迁移就能造出。这与工作者提案的「请主 agent 知悉」第 1 条同向，事实更强。
4. **名字的两个来源不互相对照**（引擎定义的 config 与 schema 绑定，工作者提案「请主 agent 知悉」第 2 条）。两侧各自按库里的表核对，各自的语句都不落在别的表上，不在本步不变量之外。是否要求一致性检查，由主 agent 定。
5. **第一版之后、返工之内的测试改写。**
   - 工作者删去了第一版自己写的两条 `register_async_hook` 路径：N-61 (2) 之后它们不再能编译。
   - 「第二个库」一块的期望由 `refused` 改为 `accepted`：去掉了第一版按并集准入造成的过度拒绝。
   - 两处都不涉及锁定条目。本角色的外部编译探针证明裸登记不再能编译：`40ff5e7` 上通过，返工上报 `[4018]`。

## 根因与范围

台账条目 `docs/escaped-defects/2026-12-22-async-task-table-name-collides-with-another-table.md`：
- 元数据：`tier: full`，`mechanism: ddl-generation`，`module: async_computations, migration`，`status: closed`。
- `fix-commit` 已更新为 `e550800`，类别普查表按 `04e0447` 重写。
- 卡片 1 的机制（第 43 圈判为「手工注册表遗漏 · `src/async_computations`」，兼「证据归属或范围误差」）已由结构性修改消除：逐个入口的检查换成一处准入规则，钩子改为按控制器的适配器。

**判据。** 上一圈本路「下一步要达成的结果」第 1–4 条、「门禁」中「不得退化」各条；账本 N-60 (2)、N-61、N-62 (2)。

**逐条结果。**

1. **不变量（第 1 条）。成立。**
   - 本角色探针 P3、P6、P7：两库被拒、三行都在；默认名对照报 `no such table: _AsyncTask_…`。
   - 工作者测试的七条路径覆盖其余维度，本角色读过测试代码并看到它们先红后绿：`SkipInit`、`Handled`、`on_async_scheduled`、「先挂接另一个 schema」。
   - 口径照第 43 圈的取舍：撞名时不执行以该任务表名为对象的 DDL 或 DML。`on_setup` 一路在建任何任务表之前准入。
2. **先红后绿（第 2 条）。成立。** 见「对上一圈预期的核对」第 1 条；迁移一侧 `escape-proof.sh src/migration 40ff5e7 'async task table retired name*'` 两个目标都是 3 测 2 败，`red [test-failure]`，返工上 3/3。工作者另对中间版本 `e86b4ba` 做了 N-61 的红（钩子 8 测 2 败、迁移 3 测 2 败）。
3. **普查（第 3 条）。成立。**
   - 本角色的检索（`acceptor/census-statements-04e0447.txt`）得 29 处，逐处的准入见 `01-independent-judgment.md` 第 3 节。工作者普查表的行与之一一对应，没有本角色有而它没有的行。
   - 一处权威：
     - 异步引擎一侧的准入全部经 `admission_refusal`，差别只在传入哪个库的表；
     - 迁移一侧对两个名字来源都在 `plan_migration_schema` 开头经 `require_distinct_async_task_tables` 核对；
     - 两侧的比较规则同源，都是 `collision_with_tables`。
   - 只取 driver 的三个方法按 N-60 (2) 纳入不变量，余下情形见「不阻塞的记录」第 1 条。
4. **N-61 (1) 迁移。成立。** 本角色 P10b 在 `40ff5e7` 上两库复现 (e2)，返工上两库被拒；全部迁移语句位置都在规划或入口检查之后（`01` 第 3 节的表）。变体 M8、M9 被工作者的迁移测试抓到。
5. **N-61 (2) 钩子按控制器。成立。**
   - `.mbti` 删去 `pub impl @runtime.AsyncTaskLifecycleHook for AsyncComputationEngine`。
   - 外部编译探针：裸登记在返工上编译失败。
   - P8：一台引擎绑定两个库，B 上被拒、A 上照常；变体 M7 被抓到。
   - 无引用环：适配器持有引擎，引擎不持有控制器。
6. **人口文件（第 4 条）。成立。**
   - 删去的公开 `impl` 对应 `population.md` 的 TR-007–TR-010。HX-146 记了删除与「这四行此后指向适配器的同名实现，由 M-04 第 (8) 步裁定」。
   - `06-new-pub-lines.sh` 新增 pub 行 85、缺失 0。
   - `population.md` 本步未改。
   - HX-146 的账本编号见「不阻塞的记录」第 2 条。
7. **工作者的提案与记录。** 在 `95e6200` 之后读。
   - 与本角色一致的：
     - 准入的结构、29 处语句位置的覆盖、迁移检查的位置与理由；
     - `ci.sh` 82 / 880 / 847；
     - 余下情形的事实；
     - `gates.sh`、`body_cmp`、B (7)、`m04-initial.sh` 的结果。
   - 工作者有 17 个变体，本角色有 10 个。两组覆盖的去掉准入的位置大体对应，结论都是全部被抓到。工作者另有 B-c（钩子按并集准入），本角色的变体集里没有对应项，它由「两个控制器」一块抓到。
   - 工作者的「返工前 82 / 875 / 842」指中间版本 `e86b4ba`；相对上一圈锁定的 82 / 869 / 836，各加 11，等于四个返工测试文件的块数差（根包 8 + 迁移 3）。
   - 工作者条目的五条偏离都已回应：第 1、2 条见「不阻塞的记录」第 5 条；第 3、4 条，补测试晚于修复、红绿重跑，本角色以最终测试对 `40ff5e7` 复跑红绿，结论相同；第 5 条见本节第 4 条。
   - 工作者条目里的提交时刻与 `git log --format=%ci` 一致。

**「不得退化」。成立。** 都在 `src/` = `04e0447` 上（`acceptor/` 下各输出）：
- `ci.sh` 退出码 0，之后工作树无差异。
- 第 38 圈 `gates.sh`：与第 43 圈 `gates38-on-d9d3633.txt` 比，(i)–(iv) 只差暂存路径。
  - `.mbti` 差异多一行删除的 `pub impl`。
  - 反向比对 identical 35、differ 107 不变，new 12 → 14。
  - rules 1-3 与 1-5 不同的文件数 107 不变。
  - 唯一的 `[exit 1]` 与上一圈相同。
- `outsider_ts.py` 两个目标 4/4；第 34 圈 `outsider.py` 13 例失败 0；`outsider41.py` 4/4；`outsider42.py` x 包 4/4、y 包 2/2；`outsider43.py` A7 被拒、行还在，C7 硬删除。都是两个目标。
- `body_cmp.py aefaae5 04e0447` 除提交号外与第 43 圈相同，末行「methods differing or unknown: 1」。
- `07-ungated-storage-symbols.sh` 为 0。
- B (7) 上溯 `summary.txt` 与第 43 圈相同：铸造点 358，不在人口文件里的公开函数仍只有 `ManagedRuntime::close`、`Controller::build_source_map`。
- `population.md`、README 本步未改。

## 下一步要达成的结果

**A 路（改 `src/`）：M-04 第 (5b) 步（事件通道）。**
- 依据：设计第 6 节 M-04「(5b) 要成立的结果（复评 c42）」与 D-13 (iii) 的 (I1)–(I5)，原文为准；账本 N-62 (8)，即 N10、N11 补进红测试候选、第 42 圈 F 用带绑定的版本、N9 用带绑定的定义重验。
- 证据目录 `evidence/cycle-46/lane-a/`，提案在该目录的 `proposal.md`。
- 起点是本路 `0054564` 之后合并进任务分支的提交。
- 模型照设计对这一步的放置。

要成立的结果：
1. 设计 M-04「(5b) 要成立的结果」所列各项完成条件，照原文，不在此复述。
2. **本步附带改正**「不阻塞的记录」第 2 条的编号：台账 A1 条目、`population-additions.md` HX-146、`test-changes.md` 第 745、746 行中 N-61 的分项编号，按账本改为 (1) 迁移、(2) 钩子、(3) 只取 driver。只改编号，不改其它内容。
3. **不退化**「已核验并锁定保留的条目」：`engine.mbt` 的钩子方法在 (5b) 里会被改动，准入 `admit_for_hook` 必须仍在每个钩子的任务表语句之前。

**下一圈的预期**（二元可判）：
1. (I5) 的红测试，即写后返回 `Skip`、下游更新，在本步的父提交上是 `red [test-failure]`，在步提交上是 `green`，native 与 js 相同。
2. (I2) 的五处载荷不在任何非内部 `.mbti` 里，`.mbti` 差异逐条有说明。`ci.sh` 退出码 0，测试数在 82 / 880 / 847 上只增不减，或每处减少都有第二类登记。
3. 本圈锁定的 A1 与卡片 1 的测试，即根包 `late registration` 8 块与迁移 `retired name` 3 块，在步提交上照旧通过；本圈 `acceptor/run-probes.sh` 在步提交上 P3、P6、P7、P8、P10b 都是被拒、行不动。

**预计投入。**
- 工作者 90–150 分钟：五处载荷的删除、36 处 15 个文件的测试改写与反向替换核对、(I5) 与 (I3) 的红转绿、(I4) 全树闭合核对、正对照与 A 类第 (9) 段、`ci.sh`。
- 验收者 60–90 分钟。

**交主 agent 的事项**（不是下一步的完成条件）：
- 只取 driver 的三个方法的余下情形是否另立一项，见「不阻塞的记录」第 1 条。
- 名字的两个来源是否要求一致性检查，见第 4 条。
- (e2) 的起始状态经普通迁移即可造出，见第 3 条。这也说明 OOS-24 一类「新 schema 的实体名占用旧 schema 的表名」在实际迁移中可达。

## 门禁

- **不得退化**（M-04、M-05 各步的提交上）：
  - `bash scripts/ci.sh` 退出码 0，测试数 82 / 880 / 847 只增不减，减少的须逐个登记；
  - `moon info && moon fmt` 之后工作树无差异；
  - 测试支撑边界：
    - `evidence/cycle-38/lane-a/gates.sh <步提交> <暂存目录>` 的 (i)(iii) 与本圈 `acceptor/gates38-on-04e0447.txt` 除暂存路径外相同，(ii)(iv) 除 `.mbti` 行号与本步逐条说明的差异外相同；
    - `python3 -B evidence/cycle-38/lane-a/acceptor/outsider_ts.py <仓库> <步提交> native|js <工作目录>` 两个目标 4/4；
  - 非内部 `.mbti` 中不再出现 `Controller` 的七个直写方法、`ManagedRuntime` 的两个转发，以及 `pub impl @runtime.AsyncTaskLifecycleHook for AsyncComputationEngine`；
  - `python3 -I evidence/cycle-40/lane-a/acceptor/body_cmp.py <仓库> aefaae5 <步提交>`：末行「methods differing or unknown: 1」；
  - `@kernel.Cap` 的五种泄漏形态为 0，`evidence/cycle-25/gate/07-ungated-storage-symbols.sh` 为 0，`evidence/cycle-34/outsider.py` 两个目标 13 例失败 0；
  - 第 41 圈 `acceptor/outsider41.py` 两个目标 4/4；第 42 圈 `acceptor/outsider42.py` x 包 4/4、y 包 2/2；第 43 圈 `acceptor/outsider43.py` A7 被拒、行还在，C7 硬删除；
  - D-11 (ii)(iii) 的六个测试、D-12 的八个测试、D-13 (i) 的三个测试与 A1、卡片 1 的二十个测试块照旧通过；本圈 `acceptor/run-probes.sh <步提交> <输出>` 中 P3、P6、P7、P8、P9 (a)、P10、P10b 被拒且行不动；`acc45_compile_probe_test.mbt` 照旧编译失败；
  - B (7) 上溯（`evidence/cycle-38/lane-b/b7/trace.sh`）不在人口文件里的公开函数不多于 `ManagedRuntime::close`、`Controller::build_source_map` 两个，新增的铸造点逐处说明；
  - `06-new-pub-lines.sh` 缺失 0；`population.md` 只经生成器改写；
  - 锁定的划分（C1-001–C1-273、C2-01–C2-66）、筛选表、C2-01–C2-06、C2-65 与 C2-54 的处置不改；
  - README 只经交互派发写入，不出现 `@test_support`、`TestCap`、`@kernel.Cap`。
- **当前应红：**
  - `m04-initial.sh` 报 `ungated 1`（TR-158，按 D-11 (iv) 在 M-04 第 (6) 步处置）；
  - 第 (5b) 步：设计 M-04「(5b) 要成立的结果」所列基线复现（第 43 圈 B 路 `probes/probes-output-base.txt`、`acceptor/05-acc-probes-base.txt`）。
- **完成应绿：**
  - M-04 第 (5b) 步：上面「下一圈的预期」三条与设计所列完成条件；
  - M-04 第 (6) 步与第 (8) 步起各步：照设计第 6 节 M-04。
