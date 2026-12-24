# 验收记录 · 第 45 圈 A 路（M-04 第 (5a) 步返工的续验）

本文件是第 45 圈 A 路的验收结论。按设计第 6 节「各路写哪些文件」，它写在本路证据目录，合并后由主 agent 原样拼进验收记录。

**判据来源：**
- 本路 `evidence/cycle-43/lane-a/acceptance.md`（上一圈本路验收结论）：
  - 卡片 1、「已核验并锁定保留的条目」、「不阻塞的记录」第 3 条的口径；
  - 「下一步要达成的结果」第 1–4 条、三条预期与「门禁」。
- 设计状态头 `next-step` 的 A 路一段；账本 N-60 (2)、N-61 (1)(2)(3)、N-62 (2)。
- 任务文件「验收的范围与局部保留续验」：可执行门禁主导的步，复跑受影响的自动化测试与门禁，人工对抗审查聚焦未闭合卡片、本次差异与受影响的跨模块接口。

工作者提案在同目录 `proposal.md`，工作者的运行记录在同目录 `retro-entry.md`。

第 45 圈 A 路验收者，Claude Opus 5.5（新起）。

**核验对象。** 本路分支的 `0054564`（主 agent 的合并提交，`src/` 与 `04e0447` 相同）。
- 改 `src/` 的返工提交：红测试 `d8dd70e`、`6306473`、`558037e`，修复 `e86b4ba`、`e550800`，补测试 `04e0447`。
- 提案提交 `236f925`，父提交 `b46611a`。
- 核验在本角色暂存子目录的两个干净克隆上做：`0054564` 一份跑 `ci.sh` 与门禁，`04e0447` 一份跑探针、红转绿与变体。

**读序。**
1. 提交号取自派发说明，另用 `git log --format='%h %p %ci %s'` 与逐个提交的 `git diff --name-only` 核对。
2. 读任务文件「验收者」段、设计契约 1 C 类读入步骤、上一圈本路验收结论与账本 N-60–N-62，建判据。
3. 返工的 `src/` 差异与三个新测试文件是核验对象，直接读了。
   - 运行过一次 `git diff --stat 2bd8f36 04e0447 -- src`，看到文件名与行数，按复评 c42 不算偏离。
   - 对 `2bd8f36`（返工之前）的两个人口文件运行过一次 `git grep`，查被删的公开 `impl` 是不是人口行。
4. 独立判断写在 `acceptor/01-independent-judgment.md`，连同 `acceptor/` 下的输出单独提交为 `95e6200`。在此之前没有打开：
   - `proposal.md`（含 `b46611a` 树上的初稿）与 `retro-entry.md`；
   - 工作者证据目录里的文件，只看到了文件名；
   - 提交正文；
   - 台账 A1 条目、`test-changes.md`、`population-additions.md` 本步的改动。
5. 之后读了这些文件、`src/` 提交的正文与工作者的 `03-census.txt`、`04-mutations.txt`、`12-probe-driver-only-unbound.txt`；比对结果在「根因与范围」第 7 条。
6. 初稿 `8c5694c` 的结论是「接受」。顾问调用在它之后，按意见补做的核对在 `acceptor/03-post-advisor-checks.txt`，其中第 1 节查出卡片 2，结论因此改为「不接受」。处理见本角色 `retro-entry.md` 一条。
7. 暂存文件都在本角色子目录 `c45a-acceptor` 内，没有用 `/tmp`。

**更正 `01-independent-judgment.md`（已提交的文件不改，在此更正）。**
- 第 5 节把 P10b 写成「(e2) 复现」，不成立。v1 里 `Tk` 只是任务表，没有实体 `Tk`；被删的两行是退役任务表的任务行，删掉它们是设计行为。`40ff5e7` 上 P10b 显示的是 (e1)：迁移照常进行，v2 的实体 `Tk` 绑到旧任务表上。
- (e2) 的证据只有工作者的 `retired name` 第二个测试块。本角色读了它（`03-post-advisor-checks.txt` 第 3 节）：v1 同时有实体 `Tk` 与任务表 `Tk`，清单经 `save_migration_manifest` 记下，写入三行实体行，期望两库被拒且行不动。本角色跑过它的红转绿：`40ff5e7` 上红，返工上绿。
- 第 3 节「全部 29 处」只检索了两个包。补做的三项核对都没有找到新的语句位置（`03-post-advisor-checks.txt` 第 2 节）：
  - 两个包之外只有 `facade.mbt` 重导出 `resolve_task_table_name`；
  - 只取 driver 的三个方法在 `src/` 里没有非测试调用方；
  - `destructive_audit.mbt:758` 所在的 `get_cascade_aware_deletion_scope` 只经 `enrich_diff_with_live_db` 与 `validate_approved_diff` 到达，都在 `plan_migration_schema` 之后。

**本圈输出**在 `acceptor/`。`01-independent-judgment.md` 与 `03-post-advisor-checks.txt` 逐条写了命令与对应的输出文件。可复跑的脚本有：
- `run-probes.sh <提交> <输出> <暂存目录> [探针]`：探针源码与脚本同目录，有 `acc45_probes_test.mbt.txt`、`acc45_compile_probe_test.mbt.txt`、`acc45_longname_probe_test.mbt.txt`；
- `mutations45.py`；
- `run-gates.sh`（本圈的运行记录，路径写死在本角色暂存目录）。

**结论：不接受。M-04 仍为 `开放`；`next-step` 的 A 路仍指向 M-04 第 (5a) 步，只返工卡片 2。**
- **同一步连续第二次「不接受」。** 第 43 圈是第一次。按任务文件「何时复评」①，应起运行期独立复评。另照「模型放置」的升级规则，由主 agent 决定是否更换工作者的模型。
- **成立的部分（锁定，见「已核验并锁定保留的条目」）。**
  - 卡片 1 闭合。它的三种时序与上一圈列出的全部维度，在返工上都被拒绝，同名实体的行不动，两库相同，先红后绿：
    - 维度有注册时机、`setup` 模式（含 `SkipInit` / `Handled`）、id 相同、登记方式与两库；
    - N-61 的三项：(1) 迁移按上一份清单的任务表名，(2) 钩子按控制器绑定，(3) 只取 driver 的方法。
  - 普查从「谁执行对任务表的语句」出发，本角色独立列出 29 处，每处都核对过准入。
  - 十个变体全部被抓到。「不得退化」各条成立。
  - N-61 (3) 的余下情形不阻塞。
- **不成立的部分（卡片 2，阻塞）。** 准入按字符串比较名字，只折叠 ASCII 大小写。PostgreSQL 把超过 63 字节的标识符截断到前 63 字节。
  - 晚注册的定义，任务表名为「63 字节的实体名 + `_late`」：准入放行。
  - 删除宿主时，钩子在 PostgreSQL 上对这个名字执行的 `DELETE` 落在实体表上，三行删掉两行。
  - `40ff5e7` 上结果相同。SQLite 不截断，报 `no such table`。
- **登记文件的编号错误（不阻塞）。** 工作者把 N-61 的分项编号排错了，随返工改正，见「不阻塞的记录」第 2 条。

**进度量（M-04，按设计第 6 节「圈与状态头」写在本路）：** `ungated-plumbing(down)`：1 → **1**。
- 本角色在 `0054564` 上运行 `evidence/cycle-34/acceptor/m04-initial.sh`：17 个符号只剩 TR-158 `ComputationContext::ensure_group_host_by_key` 未加闸（`acceptor/m04-initial-04e0447.txt`）。
- 本步关闭的路径不是这个量的成员。

**对上一圈预期的核对**（上一圈本路验收结论「下一圈的预期」）：
1. **命中。** 预期：「卡片 1 的红测试覆盖三种时序（`setup` 之后注册、注册后跳过初始化的 `setup`、id 与控制器同步计算相同），在 `40ff5e7` 上是 `red [test-failure]`，在返工提交上是 `green`，SQLite 与 PostgreSQL 相同；去掉新加的检查的变体被它抓到」。
   - `escape-proof.sh src 40ff5e7 'async task table late registration*'`：native、js 都是 8 测 5 败，`red [test-failure]`。`04e0447` 上两个目标都是 8/8（`acceptor/escape-late-*.txt`、`green-late-*.txt`）。
   - 七条路径都是两库，含三种时序与 `SkipInit`、`Handled`、`on_async_scheduled`。
   - 本角色的 P3、P6、P7 探针：`40ff5e7` 上两库都只剩 `t2/done`，返工上两库都被拒、三行都在（`acceptor/probes-*.txt`）。
   - 变体 M1–M3、M7 去掉钩子的准入，都被抓到。
2. **命中。** 预期：「`ci.sh` 退出码 0，测试数在 82 / 869 / 836 上只增不减；本步已有的 12 个新测试块与 C2-54 照旧通过」。实测退出码 0，82 / 880 / 847（`acceptor/ci-summary.txt`），全部通过。
3. **命中。** 预期：「台账 A1 条目的普查表列出三个生命周期钩子方法，每行有状态」。
   - 条目的类别普查表把 `on_sync_output_produced`、`on_async_scheduled`、`on_mutations_propagated` 列为到达入口（标 †），状态都是 covered。
   - 另列 `on_setup`、`attach`、经 `register_async_hook` 登记（不可表达）、只取 driver 的三个方法（「余下情形未闭合，是否阻塞由验收者判」）与迁移的旧清单一行。
   - `fix-commit` 为 `e550800…`，能被 git 解析。
   - 这三条预期按字面都命中，但没有一条检验名字在库里的等价（卡片 2）。

**预计投入。**
- 工作者：计划 30–60 分钟，按提交时刻约 52 分钟（派发 `2bd8f36` 03:44:01，最后一个提交 `236f925` 04:36:14）；其间范围两次扩大（迁移一路的更正与 N-61）。
- 验收者：计划 30–45 分钟，实际见本路 `retro-entry.md` 本角色一条。

**两路试行的对照量（设计第 7 节 B6）。** 本圈是返工后的续验，不是首验，不改变首验接受率（各路各步 9/10，见第 43 圈本路结论）。第 45 圈 B 路的结论由该路验收者写。

## 未闭合缺陷

### 卡片 2：PostgreSQL 截断超过 63 字节的标识符，准入不按截断比较名字，晚注册的长名任务表经钩子删改实体的行（阻塞）

- **现象。**
  - 实体名 `Tk` 加 61 个 `a`，共 63 字节，物理表名就是它本身。实体有 `status`、`label`、`host_record_id` 三列，宿主实体为 `Hst`。
  - 路径与卡片 1 的 P3 相同：先 `attach`（无定义），再 `setup`，写入宿主与三行实体行（pending、done、success），然后 `register` 一个 `Property(Hst.name)` 定义。该定义的 `task_record_name` 为实体名加 `_late`，共 68 字节，`orphan_policy = DeleteOnHostDelete`。
  - 删除宿主时，`on_mutations_propagated` 的准入放行：68 字节的名字与任何表名都不是同一个字符串。`detach_host_tasks_on_delete_in_tx` 随后执行 `DELETE`、`UPDATE`。
  - PostgreSQL 把标识符截断到前 63 字节，语句落在实体表上：三行只剩 `t2/done`。
  - SQLite 不截断，报 `no such table: Tkaaa…_late`，三行都在。
- **证据。**
  - `acceptor/longname-04e0447.txt` 与 `longname-40ff5e7.txt`，两个版本结果相同。
  - 复现：`bash acceptor/run-probes.sh <提交> <输出> <暂存目录> acc45_longname_probe_test.mbt`，探针源码 `acceptor/acc45_longname_probe_test.mbt.txt`。
- **根因机制 · 模块。** 上游契约不符 · `src/async_computations`。
  - 准入的比较键是「小写后的字符串」。它模拟了 SQLite 的大小写不敏感，没有模拟 PostgreSQL 对标识符的截断。
  - 标识符长度只在建表时检查：`setup_async_task_table` 调 `validate_identifier_length`，`ddl.mbt:234`。只有 `on_setup` 一路经过它。
  - 晚注册后经钩子、按控制器的方法、只取 driver 的方法，这些路都不检查长度。
  - 实体名、连接表名超过 63 字节时，存储层截断并加哈希，物理名不超过 63 字节；任务表名原样取自 `task_record_name`（`resolve_task_table_name`，`ddl.mbt:5`）。
- **迁移一侧。** 只读了码、未运行，按以下两点判为不受影响（`03-post-advisor-checks.txt` 第 1 节）：
  - 建任务表前 `compile_migration_async_task_table_ddl` 检查长度（`ddl_executor.mbt:847`）；
  - 失效语句只在实时目录里有完全相同的名字时才执行（`recompute_executor.mbt:1643`），PostgreSQL 目录里的名字不超过 63 字节。
- **能否在任务基线上复现。** 能，`40ff5e7` 上已运行复现。比较规则自第 43 圈（`321fac5`）起就是这样。
- **逃逸证明。**
  - A1 与卡片 1 的全部测试都用同一个短名 `Tk` 撞名，没有一个用超过 63 字节的名字。
  - 工作者的 17 个与本角色的 10 个变体，都是去掉某处准入，不检验比较键本身。
  - 第 43 圈本角色独立派生过名单，对比较规则只核了大小写，没有核标识符截断，并把「比较规则与名单」列入了锁定条目。锁定不使缺陷免于成立，本卡解除对比较规则的锁定，只为改这一处。
- **逃逸类别。** B 用例不足，B1 缺维度。缺的维度是「名字在各库的标识符解析下何时指向同一张表」。
- **同类普查（本角色做到的范围）。**
  - ASCII 大小写：已由 `to_lower` 覆盖。SQLite 只折叠 ASCII，`to_lower` 若折叠更多字符只会多拒，不漏。
  - PostgreSQL 的 63 字节截断：本卡。
  - 引擎对标识符一律加引号，不经过 PostgreSQL 对无引号名字的小写折叠；`quote_identifier` 转义引号，名字里的点不构成「库.表」限定。这一点只读了码。
  - 受影响的路径是不经 `on_setup` 的全部路径。
    - 已运行：经 `on_mutations_propagated`。
    - 只读码、同理：`on_sync_output_produced`、`on_async_scheduled`、`invalidate_unapplied_tasks`、`handle_async_return`、`cleanup_async_tasks`（在另一个没经本引擎 `setup` 的控制器上），以及只取 driver 的三个方法。
- **复现与结构性修改。** 违反的规则与卡片 1 相同，即 A1：任务表名不得与同库别的表是同一张表。失效的因果不同：卡片 1 是「哪些路径做核对」，本卡是「核对时怎样判定两个名字是同一张表」。所以不是卡片 1 的同因复发，是同一规则下的另一个缺维度。
- **阻塞判断与依据。** 阻塞。
  - 上一圈要求的结果是「名字撞上时，同名实体的行不动」，两库都要成立。本卡在步提交上给出 PostgreSQL 上同名实体的行被删、可复现的运行。
  - 所在内容正是本步修改的准入规则（概念 8 第一条）。
  - 输入只经公开入口构造（`AsyncConfig::new(task_record_name=…)`、`register`、`TestWriter`），不是假想写法。

### 已核验并锁定保留的条目

返工只改卡片 2 牵涉的比较键与它的测试、台账，续验只复核这些改动。下列部分不改：
- **第 43 圈锁定的条目照旧**：D-13 (i)（`scheduler.mbt` 的改动、三个测试、两个调用点的依据）；C2-54 的第二类裁定；实体名与框架表名的普查；M-05 的锁定部分。
  - 例外：「`task_table_collision` 的比较规则」按卡片 2 解除锁定，只限比较键。名单不变。
- **卡片 1 的修复（本圈锁定）：**
  - 准入的结构：异步引擎一侧全部 29 处语句位置之前都经 `admission_refusal`，各路径各传入它所落的库的表；
  - `ControllerBoundHook` 与「引擎不实现 `AsyncTaskLifecycleHook`」；
  - 迁移的 `require_distinct_async_task_tables(schema, previous?)` 及其在 `plan_migration_schema` 开头的调用；
  - A1 与卡片 1 的五个测试文件共 20 个测试块：`async_task_table_collision_test.mbt` 5 个、`async_task_table_collision_migration_wbtest.mbt` 3 个、`async_task_table_migration_names_wbtest.mbt` 1 个、`async_task_table_late_registration_test.mbt` 8 个、`async_task_table_retired_name_migration_wbtest.mbt` 3 个；
  - 台账 A1 条目普查表的现有各行。
- **人口文件**：HX-144、HX-145 的位置更新与新增的 HX-146；`test-changes.md` 新增的两行。编号错误一处待改，见「不阻塞的记录」第 2 条。

### 不阻塞的记录

1. **只取 driver 的三个方法，传入引擎从未绑定过的库的 driver（N-61 (3) 的余下情形）。**
   - 事实（本角色 P9 (b) 只在 SQLite 上运行；工作者 `12-probe-driver-only-unbound.txt` 两库、native 与 js 都相同）：
     - 引擎只 `attach` 到库 A，对库 B（实体 `Tk`）调用，语句落在 B 的 `Tk` 上；
     - `complete_task_as_worker(1)` 被接受，影响 0 行，因为实体 `id` 是文本 `rec_N`；
     - `list_tasks` 解码失败；
     - B 的三行不变。
   - 判断：不阻塞本步。依据：
     - 三个方法的签名里没有可核对的 schema。改为绑定控制器是对外部 worker 接口的改动，N-61 (3) 已写明不在本步。
     - 能到达这一情形的调用方持有那个库的原始 driver，本来就能执行任意 SQL；引擎没有替它新增越出的写。卡片 1、卡片 2 的路径不同：它们由控制器自己的写经钩子触发，不需要持有 driver。
     - `src/` 里这三个方法没有非测试调用方（`03-post-advisor-checks.txt` 第 2 节）。
     - 框架表名不论绑定与否都在核对名单里。实测中整数 `id` 条件不改动实体的行。
   - 是否另立一项（例如外部 worker 接口改为按控制器绑定），由主 agent 定。台账普查表如实写为「余下情形未闭合」，与本判断不冲突。
2. **N-61 分项编号排错（登记文件的引用错误，「证据归属或范围误差」）。**
   - 账本 N-61 的分项是：(1) 迁移按上一份清单的任务表名，(2) 钩子按控制器绑定，(3) 只取 driver 的方法。
   - 工作者的提案、运行记录与下列登记文件把它们排成了 (1) 钩子、(2) 只取 driver、(3) 迁移：
     - 台账 A1 条目第 28、40、41、59、63 行；
     - `population-additions.md` HX-146（「账本 N-61 (1)」）；
     - `test-changes.md` 第 745、746 行。
   - 各处写的内容本身正确，读者能据内容对上，所以不阻塞。这些登记会被后续角色引用，随卡片 2 的返工改正。
3. **迁移的拒绝面。** 上一份清单的任务表名等于新 schema 的实体、连接表或框架表名时，迁移整体被拒。本角色认为这是失败关闭：旧表仍在库里，新实体的建表会被跳过（(e1)），没有不丢数据又能继续的做法。
   - 本角色的 P10b 用正常的 v1 → v2 迁移造出了 (e1)，没有造出 (e2)：v1 去掉异步绑定，v2 新增实体 `Tk`。
   - `40ff5e7` 上两库都迁移通过，v2 的实体 `Tk` 绑到旧任务表上。返工上两库都在 `generate_migration_diff` 与 `migrate` 被拒。
4. **名字的两个来源不互相对照**（引擎定义的 config 与 schema 绑定，工作者提案「请主 agent 知悉」第 2 条）。两侧各自按库里的表核对，各自的语句都不落在别的表上，不在本步不变量之外。是否要求一致性检查，由主 agent 定。
5. **第一版之后、返工之内的测试改写。**
   - 工作者删去了第一版自己写的两条 `register_async_hook` 路径：N-61 (2) 之后它们不再能编译。
   - 「第二个库」一块的期望由 `refused` 改为 `accepted`：去掉了第一版按并集准入造成的过度拒绝。
   - 两处都不涉及锁定条目。本角色的外部编译探针证明裸登记不再能编译：`40ff5e7` 上通过，返工上报 `[4018]`。

## 根因与范围

台账条目 `docs/escaped-defects/2026-12-22-async-task-table-name-collides-with-another-table.md`：
- 元数据：`tier: full`，`mechanism: ddl-generation`，`module: async_computations, migration`，`status: closed`，`fix-commit` 为 `e550800`。
- 卡片 1 已闭合（见下）。卡片 2 与该条目是同一规则，返工应更新同一条目（`fix-commit`、症状、普查）。在卡片 2 闭合之前，`status: closed` 不应视为最终。

**判据。** 上一圈本路「下一步要达成的结果」第 1–4 条、「门禁」中「不得退化」各条；账本 N-60 (2)、N-61、N-62 (2)。

**逐条结果。**

1. **不变量（第 1 条）。卡片 1 的维度成立；名字等价的维度不成立（卡片 2）。**
   - 本角色探针 P3、P6、P7：两库被拒、三行都在；默认名对照报 `no such table: _AsyncTask_…`。
   - 工作者测试的七条路径覆盖其余维度：`SkipInit`、`Handled`、`on_async_scheduled`、「先挂接另一个 schema」。本角色读过这段测试代码并看到它先红后绿。
   - 口径照第 43 圈的取舍：撞名时不执行以该任务表名为对象的 DDL 或 DML。`on_setup` 一路在建任何任务表之前准入。
2. **先红后绿（第 2 条）。成立。**
   - 见「对上一圈预期的核对」第 1 条。
   - 迁移一侧 `escape-proof.sh src/migration 40ff5e7 'async task table retired name*'`：两个目标都是 3 测 2 败，`red [test-failure]`；返工上 3/3。
   - 工作者另对中间版本 `e86b4ba` 做了 N-61 的红：钩子 8 测 2 败、迁移 3 测 2 败。
3. **普查（第 3 条）。按「谁执行语句」成立。**
   - 本角色的检索（`acceptor/census-statements-04e0447.txt`）得 29 处，两个包之外的补查没有新的位置。逐处的准入见 `01-independent-judgment.md` 第 3 节。
   - 工作者 `03-census.txt` 第 (1)(2)(5) 节与台账普查表列出的函数与调用处，本角色逐行对过，都在本角色的 29 处之内，没有本角色有而它缺的位置。
   - 一处权威：
     - 异步引擎一侧的准入全部经 `admission_refusal`，差别只在传入哪个库的表；
     - 迁移一侧对两个名字来源都在 `plan_migration_schema` 开头经 `require_distinct_async_task_tables` 核对；
     - 两侧的比较规则同源，都是 `collision_with_tables`。
   - 正因为只有一处，卡片 2 的比较键缺陷对全部路径都成立，修一处即可。
4. **N-61 (1) 迁移。成立。**
   - (e2)：工作者的 `retired name` 第二个测试块在 `40ff5e7` 上红、返工上绿，两库。
   - (e1)：本角色的 P10b 与工作者的第一个测试块，`40ff5e7` 上迁移通过，返工上被拒。
   - 全部迁移语句位置都在规划或入口检查之后。
   - 变体 M8、M9 被工作者的迁移测试抓到。
5. **N-61 (2) 钩子按控制器。成立。**
   - `.mbti` 删去 `pub impl @runtime.AsyncTaskLifecycleHook for AsyncComputationEngine`。
   - 外部编译探针：裸登记在返工上编译失败。
   - P8：一台引擎绑定两个库，B 上被拒、A 上照常；变体 M7 被抓到。
   - 无引用环：适配器持有引擎，引擎不持有控制器。
6. **人口文件（第 4 条）。成立。**
   - 删去的公开 `impl` 对应 `population.md` 的 TR-007–TR-010。HX-146 记了删除，并写明这四行此后指向适配器的同名实现，由 M-04 第 (8) 步裁定。
   - `06-new-pub-lines.sh` 新增 pub 行 85、缺失 0。
   - `population.md` 本步未改。
   - HX-146 的账本编号见「不阻塞的记录」第 2 条。
7. **工作者的提案与记录。** 在 `95e6200` 之后读。
   - 与本角色一致的：
     - 准入的结构、语句位置的覆盖、迁移检查的位置与理由；
     - `ci.sh` 82 / 880 / 847；
     - 余下情形的事实，工作者的探针另有 PostgreSQL 与 js；
     - `gates.sh`、`body_cmp`、B (7)、`m04-initial.sh` 的结果。
   - 变体：工作者 `04-mutations.txt` 列了 17 个，末行 `all variants caught`。本角色 10 个，全部被抓到。去掉准入的位置两组大体对应。工作者另有 B-c（钩子按并集准入），由「两个控制器」一块抓到，本角色没有对应项。
   - 工作者写的「返工前 82 / 875 / 842」指中间版本 `e86b4ba`。相对上一圈锁定的 82 / 869 / 836，各加 11，等于两个返工测试文件的块数（根包 8 + 迁移 3）。
   - 工作者没有的：卡片 2。
   - 工作者条目的五条偏离都已回应：
     - 第 1、2 条，见「不阻塞的记录」第 5 条；
     - 第 3、4 条，补测试晚于修复、红绿重跑：本角色以最终测试对 `40ff5e7` 复跑红绿，结论相同；
     - 第 5 条，迁移检查放在规划函数里：见本节第 4 条。
   - 工作者条目里的提交时刻与 `git log --format=%ci` 一致。

**「不得退化」。成立。** 都在 `src/` = `04e0447` 上，各输出在 `acceptor/` 下：
- `ci.sh` 退出码 0，之后工作树无差异。
- 第 38 圈 `gates.sh`：与第 43 圈 `gates38-on-d9d3633.txt` 比，(i)–(iv) 只差暂存路径。
  - `.mbti` 差异多一行删除的 `pub impl`；
  - 反向比对 identical 35、differ 107 不变，new 12 → 14；
  - rules 1-3 与 1-5 不同的文件数 107 不变；
  - 唯一的 `[exit 1]` 与上一圈相同。
- 外部模块攻击，都是两个目标：
  - `outsider_ts.py` 4/4；
  - 第 34 圈 `outsider.py` 13 例失败 0；
  - `outsider41.py` 4/4；
  - `outsider42.py` x 包 4/4、y 包 2/2；
  - `outsider43.py` A7 被拒、行还在，C7 硬删除。
- `body_cmp.py aefaae5 04e0447` 除提交号外与第 43 圈相同，末行「methods differing or unknown: 1」。
- `07-ungated-storage-symbols.sh` 为 0。
- B (7) 上溯 `summary.txt` 与第 43 圈相同：铸造点 358，不在人口文件里的公开函数仍只有 `ManagedRuntime::close`、`Controller::build_source_map`。
- `population.md`、README 本步未改。

## 下一步要达成的结果

**A 路（改 `src/`）：M-04 第 (5a) 步返工，只做卡片 2。** 前提是主 agent 按「何时复评」① 起运行期复评，复评的结论不改变本节。
- 依据：本文件卡片 2；第 43 圈本路结论的不变量第 1 条与取舍口径；任务文件「同类一次处理」「复现与结构性修改」。
- 遵守「验收的范围与局部保留续验」：不改「已核验并锁定保留的条目」，续验只复核卡片 2 的改动与受它牵连的台账、`test-changes.md`、`population-additions.md` 行。
- 证据目录与提案位置照主 agent 的派发。

要成立的不变量与完成条件：
1. **名字在库里的等价。** 任务表名与实体表、关系连接表或框架表在该库的标识符解析下是同一张表时，引擎对它不执行任何语句。
   - 库的标识符解析：PostgreSQL 截断到 63 字节；SQLite 不分 ASCII 大小写。
   - 范围：卡片 1 已锁定的全部路径与维度，加名字等价这一维度，两库。
   - 同名实体的行不动。
2. **先交红测试，再修。** 卡片 2 的探针（`acceptor/acc45_longname_probe_test.mbt.txt`）可移作红测试：
   - 在 `04e0447` 上 PostgreSQL 一侧为 `red [test-failure]`，返工提交上为 `green`，native 与 js；
   - 另有应当通过的对照，例如不超过 63 字节、不撞名的自定义名字照常可用。
3. **同类普查按「名字怎样指向一张表」列全。**
   - 对两库各写出：标识符的大小写规则、长度与截断、引号；逐条写明准入怎样覆盖，或为什么不适用。
   - 写进台账 A1 条目的普查表，更新 `fix-commit`。
   - 迁移一侧本角色判为不受影响，只读了码；返工确认或推翻并写明。
4. **附带改正**「不阻塞的记录」第 2 条：台账 A1 条目、`population-additions.md` HX-146、`test-changes.md` 第 745、746 行中 N-61 的分项编号，按账本改为 (1) 迁移、(2) 钩子、(3) 只取 driver。只改编号。
5. 若改变公开签名或新增公开符号，按契约 1 B (5) 在 `population-additions.md` 更新或补行。

**下一圈的预期**（二元可判）：
1. 卡片 2 的红测试在 `04e0447` 上是 `red [test-failure]`、在返工提交上是 `green`，native 与 js；把比较键改回「只折叠大小写的字符串相等」的变体被它抓到。
2. `ci.sh` 退出码 0，测试数在 82 / 880 / 847 上只增不减；本圈锁定的 20 个 A1 与卡片 1 测试块照旧通过。
3. 台账 A1 条目有按名字等价列出的普查，两库各行有状态；N-61 的分项编号已按账本改正。

**预计投入。**
- 工作者 30–60 分钟：红测试与对照、比较键的修复、普查与台账、`ci.sh` 与相关门禁。
- 验收者 30–45 分钟：`escape-proof.sh` 复跑、长名探针与本圈探针复跑、变体、普查逐行核对、`ci.sh` 与不得退化各条。

**交主 agent 的事项**（不是下一步的完成条件）：
- **复评。** 同一步连续第二次「不接受」，按「何时复评」① 起运行期复评。两次的缺陷都在 A1 这一条规则内：第 43 圈缺路径，本圈缺名字等价。
- **模型。** 「模型放置」的升级规则：high 的步被连续两次退回时换为 Claude Fable 5.2 high。是否适用由主 agent 定。
- 只取 driver 的三个方法的余下情形是否另立一项，见「不阻塞的记录」第 1 条。
- 名字的两个来源是否要求一致性检查，见第 4 条。
- **OOS-24。** 存储层对超过 63 字节的实体名截断并加哈希，任务表名不经这一步。实体与实体之间的截断撞名是 OOS-24 的一项，本卡只涉及任务表名，按 OOS-24 末句「涉及任务表名的…属 A1 同类」归在本步。
- 第 (5b) 步照设计原文，等本步接受后派发。

## 门禁

- **不得退化**（M-04、M-05 各步的提交上）：
  - `bash scripts/ci.sh` 退出码 0，测试数 82 / 880 / 847 只增不减，减少的须逐个登记；
  - `moon info && moon fmt` 之后工作树无差异；
  - 测试支撑边界：
    - `evidence/cycle-38/lane-a/gates.sh <步提交> <暂存目录>` 的 (i)(iii) 与本圈 `acceptor/gates38-on-04e0447.txt` 除暂存路径外相同，(ii)(iv) 除 `.mbti` 行号与本步逐条说明的差异外相同；
    - `python3 -B evidence/cycle-38/lane-a/acceptor/outsider_ts.py <仓库> <步提交> native|js <工作目录>` 两个目标 4/4；
  - 非内部 `.mbti` 中不再出现以下各行：`Controller` 的七个直写方法、`ManagedRuntime` 的两个转发、`pub impl @runtime.AsyncTaskLifecycleHook for AsyncComputationEngine`；
  - `python3 -I evidence/cycle-40/lane-a/acceptor/body_cmp.py <仓库> aefaae5 <步提交>`：末行「methods differing or unknown: 1」；
  - `@kernel.Cap` 的五种泄漏形态为 0，`evidence/cycle-25/gate/07-ungated-storage-symbols.sh` 为 0，`evidence/cycle-34/outsider.py` 两个目标 13 例失败 0；
  - 第 41 圈 `acceptor/outsider41.py` 两个目标 4/4；第 42 圈 `acceptor/outsider42.py` x 包 4/4、y 包 2/2；第 43 圈 `acceptor/outsider43.py` A7 被拒、行还在，C7 硬删除；
  - D-11 (ii)(iii) 的六个测试、D-12 的八个测试、D-13 (i) 的三个测试照旧通过；A1 与卡片 1 的 20 个测试块照旧通过；
  - `acc45_compile_probe_test.mbt`（`acceptor/run-probes.sh`）照旧编译失败；
  - B (7) 上溯（`evidence/cycle-38/lane-b/b7/trace.sh`）不在人口文件里的公开函数不多于 `ManagedRuntime::close`、`Controller::build_source_map` 两个，新增的铸造点逐处说明；
  - `06-new-pub-lines.sh` 缺失 0；`population.md` 只经生成器改写；
  - 锁定的划分（C1-001–C1-273、C2-01–C2-66）、筛选表、C2-01–C2-06、C2-65 与 C2-54 的处置不改；
  - README 只经交互派发写入，不出现 `@test_support`、`TestCap`、`@kernel.Cap`。
- **当前应红：**
  - 卡片 2：`bash acceptor/run-probes.sh 04e0447 <输出> <暂存目录> acc45_longname_probe_test.mbt` 中 `LONG postgres [after] entity rows: ["t2/done"]`；
  - `m04-initial.sh` 报 `ungated 1`（TR-158，按 D-11 (iv) 在 M-04 第 (6) 步处置）。
- **完成应绿：**
  - M-04 第 (5a) 步返工：上面「下一圈的预期」三条；
  - M-04 第 (5b) 步：设计第 6 节 M-04「(5b) 要成立的结果」；
  - M-04 第 (6) 步与第 (8) 步起各步：照设计第 6 节 M-04。
