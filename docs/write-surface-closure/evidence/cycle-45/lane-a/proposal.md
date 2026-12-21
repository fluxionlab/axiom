# 工作者提案（第 45 圈 A 路，M-04 第 (5a) 步返工，只做卡片 1）

本文件只是改动与验证的索引。判据是第 43 圈 A 路验收结论 `evidence/cycle-43/lane-a/acceptance.md`：卡片 1 与「下一步要达成的结果」第 1–4 条。其中第 3 条末句由主 agent 的答复（账本 N-60 (2)）替换：只取 driver 的三个方法在不变量之内，不列 debt，做法须是一处权威。反方向的撞名按 N-60 (3) 不在本次返工之内。

「已核验并锁定保留的条目」都没有改：D-13 (i)、C2-54、A1 已有的 12 个测试块，以及迁移一侧、普查与 M-05 的锁定部分。`src/` 里只改了异步引擎两个文件与一个新测试文件。HX-144、HX-145 两行的签名没有变，只更新了位置与读码事实（见第 1 节）。

**提交**（都在本路分支 `claude/charming-noyce-71b73c-lane-a`，基于 `2bd8f36`）：

| 提交 | 内容 |
|---|---|
| `d8dd70e` | 红测试：新文件 `src/async_task_table_late_registration_test.mbt`，五个测试块 |
| `6306473` | 补两组测试，都早于修复提交：「`setup` 之前只经 `register_async_hook`」一路，以及「引擎为第二个 schema 执行方法后重新准入」一个块 |
| `e86b4ba` | 修复，`src/` 定稿 |
| `9c16a84` | 台账、`test-changes.md`、`population-additions.md`，以及证据 01–03 |
| 之后 | 证据 04–07 与本提案、`retro-entry.md` |

## 1. 修改的文件与条目

**产品代码**（`git diff --numstat 2bd8f36 e86b4ba -- src`）：

- `src/async_computations/engine.mbt`：+120 / −37。
- `src/async_computations/ddl.mbt`：+38 / −9。
- `.mbti` 无差异（`moon info` 之后 `git diff` 为空）；公开签名都没有变。

**改了什么：引擎只有一处准入规则 `AsyncComputationEngine::admission_refusal`（`engine.mbt:159` 起）。**

- **引擎记得它服务过的表。**
  - `serve(table_map)` 把一个 schema 的实体表、关系连接表与框架表并入引擎的 `ServedTables`。键是小写的物理名，集合只增不减，每新增一张表 `generation` 加一。
  - 调用 `serve` 的地方：`attach`、钩子 `on_setup`，以及三个按控制器的方法（`invalidate_unapplied_tasks`、`handle_async_return`、`cleanup_async_tasks`）。
- **语句之前先准入。** 定义在它的任务表上执行第一条语句之前，要按引擎知道的全部表准入。
  - 比较规则与 `task_table_collision` 是同一处：拆成私有的 `other_table_names` 与 `collision_with_tables`，公开函数的结果不变。
  - 引擎知道了更多的表之后，已经准入过的定义要重新准入。做法是每个条目记下自己是在哪个 `generation` 上准入的。
  - 引擎还没有服务过任何 schema 时，一律拒绝，因为它无从判断。
- **所有执行语句的路径都经过这一处。** 取条目只经 `admit`、`admitted_entry`、`admit_all`、`admit_for_hook` 四个入口，它们都调用 `admission_refusal`。
  - 只取 driver 的三个方法：`admitted_entry`。
  - 三个按控制器的方法：先 `serve`，再 `admitted_entry` 或 `admit_all`。
  - `attach`：先 `serve`，再 `admit_all`，在注册任何东西之前；第 43 圈的拒绝照旧。
  - 钩子 `on_setup`：先 `serve`，再对全部定义 `admit_for_hook`，然后才建任何任务表。
  - 钩子 `on_sync_output_produced`、`on_async_scheduled`：先 `admit_for_hook`。
  - 钩子 `on_mutations_propagated`：先对该宿主的全部定义 `admit_for_hook`，再执行任何语句。
- **第 43 圈逐个入口的检查都删掉了**：`require_entry_for`、`require_distinct_task_table`、`task_table_collision_message`，以及 `attach`、`on_setup`、`cleanup` 里各自的循环。
- **为什么不在 `register` 时拒绝。**
  - 锁定的第五个测试（`attach` 之后注册）要求 `register` 成功、由 `setup` 拒绝。
  - `register` 时引擎可能还不知道任何 schema。
  - 所以准入放在「第一次使用」这一点上，而不是「进入引擎」那一点。

**一处有意的行为变化（交验收与主 agent 知悉）。**

- **哪些引擎受影响。** 没有服务过任何 schema 的引擎，现在拒绝一切对任务表的语句，包括不撞名的。这样的引擎有三种：
  - 从未 `attach`；
  - 只经 `register_async_hook` 在 `setup` 之后登记，所以没有经过 `on_setup`；
  - 也从未为任何控制器执行过方法。
- **后果。**
  - 正对照里「只经 `register_async_hook`、在 `setup` 之后」一路，从 `accepted` 变为 `refused`。
  - 从未挂接的引擎调用 `list_tasks` 等，也被拒绝。
  - 现有测试里没有这样用的：`ci.sh` 全过。
- **理由。** 这样的引擎不知道库里还有哪些表，执行语句就无法守住不变量，所以拒绝。
- **另一种做法**是让 `Controller::register_async_hook` 把 schema 交给钩子，这要改 `runtime` 的公开 trait。本步没有这样做。

**一处保守的取舍。**

- 引擎服务过的 schema 只增不减。
- 同一个引擎先服务 A 库（`Tk` 是它的任务表），又为 B 库（`Tk` 是实体表）执行了方法之后，在 A 上对 `Tk` 也拒绝。新测试的第六个块断言了这一点。
- 一个引擎服务两个不同的 schema，本来就不是常规用法。

**测试：新文件 `src/async_task_table_late_registration_test.mbt`，六个测试块，放在根包。**

- **为什么放在根包。** P7 的同步 `Count` 计算要用 `@computations.builtin_computation_registry`，异步包的测试不导入它。
- **覆盖的路径。** 验收「下一步要达成的结果」第 1 条的各维度，共八条路径：
  - 注册时机：`setup` 之后注册，引擎的登记方式分三种（经 `attach`；只经 `register_async_hook`；`setup` 之前只经 `register_async_hook`）；
  - `setup` 的模式：在 `attach` 与跳过初始化的 `setup` 之间注册，跳过的方式分三种（`setup_with_mode(Attach)`；`SetupAcceptanceHook` 答 `SkipInit`；答 `Handled`）；
  - 定义的 id：等于同步计算 `hst_count`（P7）；等于异步计算 `prop:Hst.summary`（到达 `on_async_scheduled`，验收者当时没有构造出这一路）。
- **六个测试块。**
  1. SQLite：撞名时被拒，`Tk` 三行不动。
  2. PostgreSQL：同上。
  3. 正对照（两库）：任务表是预先建好的 `TkTasks`，语句作用在 `TkTasks` 上，`Tk` 不动。
  4. 只取 driver 的三个方法，撞名时两库都被拒。
  5. 只取 driver 的三个方法，不撞名时照常（两库）。
  6. 重新准入（SQLite）：引擎为第二个 schema 执行三个按控制器的方法之后，按新知道的表重新准入。

**文档。**

- **台账** `docs/escaped-defects/2026-12-22-async-task-table-name-collides-with-another-table.md`：
  - `fix-commit` 改为 `e86b4ba…`；
  - 症状加第 4 条（卡片 1）；
  - 根因加「按入口逐个补检查」一句；
  - 逃逸类别注明 B1 又漏了一个维度；
  - 补覆盖一条；
  - 类别普查表按「谁执行语句」重做，三个钩子方法与三个只取 driver 的方法都单列并有状态，只取 driver 的一行按 N-60 (2) 为 covered；
  - 迁移的旧任务表一行照旧是 debt，并注明 N-60 (3)；
  - red-first 加卡片 1 的命令与取值；
  - 修复加准入规则一段。
- **`test-changes.md`**：「新增测试文件」加一行。
- **`population-additions.md`**：HX-144、HX-145 两行改位置与读码事实。
  - HX-144：非测试调用点从 2 处变为 1 处（迁移），引擎改用同一对私有函数。
  - HX-145：方法体改为 `serve` 加 `admit_all`。
  - 归类栏与裁定步没有改。

**本目录**

| 文件 | 内容 |
|---|---|
| `01-red-native.txt`、`01-red-js.txt` | `escape-proof.sh src 40ff5e7 'async task table late registration*'` |
| `01-red-native-values.txt` | 在 `40ff5e7` 的树上放入新测试文件运行，完整取值 |
| `02-green-*.txt` | 在 `e86b4ba` 上：新文件 6/6，第 43 圈的 `async task table collision*` 5/5，native 与 js |
| `census.sh`、`03-census.txt` | 同类普查：从 `.execute(` / `.query(` 出发，列出所在函数、调用处、取条目与准入的每一处 |
| `mutations.py`、`04-mutations.txt` | 返工的 15 个变体 |
| `05-new-pub-lines.txt` | `06-new-pub-lines.sh e86b4ba` |
| `06-progress.txt` | `m04-initial.sh` |
| `07-gates38-on-e86b4ba.txt`、`07-gates40-on-e86b4ba.txt`、`b7-e86b4ba/` | 第 38、40 圈 `gates.sh` 与 B (7) 上溯 |
| `08-body-cmp.txt` | 第 40 圈 `body_cmp.py aefaae5 e86b4ba` |

## 2. 验证命令与退出码

PATH 按 AGENTS.md 设置；PostgreSQL 只用 `127.0.0.1:55439` 的隔离库，即 `@driver.with_isolated_pg_db`。

**第 1 条（不变量，八条路径 × 两库，正对照）。** 测试块 1–3 在 `e86b4ba` 上通过（`02-green-*.txt`）。

**第 2 条（先红后绿）。**

- `bash scripts/escape-proof.sh --target native src 40ff5e7 'async task table late registration*'`：`Total tests: 6, passed: 1, failed: 5`，`ESCAPE-PROOF: red [test-failure]`，退出码 0。`--target js` 的结果相同。
- 取值（`01-red-native-values.txt`）：
  - 撞 `Tk` 的八条路径中，七条在两库都是 `accepted`，`Tk` 只剩 `t2/done`。
  - 异步计算 id 一路是 `other error`：`INSERT` 已在 `Tk` 上执行，SQLite 因取不到整数 id、PostgreSQL 因 `id` 非空而回滚，所以 `Tk` 的三行还在。
  - 只取 driver 的三个方法依次是 `other error`、`accepted`、`accepted`。`other error` 是 `SELECT` 已在 `Tk` 上执行、之后解码失败；`complete_task_as_worker` 的 `UPDATE` 执行了，但 `Tk` 的 id 是文本，没有匹配到行。
  - 第六个块只差最后一步：`40ff5e7` 上的引擎不记得已经服务过的 schema。
  - 正对照只差「只经 `register_async_hook`、在 `setup` 之后」一路，即第 1 节所说的有意变化。
  - 唯一通过的是只取 driver 的正对照。
- 第 1 条的路径来自验收者的 P3、P6、P7：P3 两种登记方式与两库，P6 两库，P7 两库。
- green：`… src e86b4ba 'async task table late registration*'` native 与 js 都是 6/6，`ESCAPE-PROOF: green`。
- 锁定的 `… src/async_computations e86b4ba 'async task table collision*'` native 与 js 都是 5/5。

**第 3 条（同类普查从「谁执行语句」出发）。**

- `bash evidence/cycle-45/lane-a/census.sh e86b4ba`（`03-census.txt`），各节内容：
  - 第 (1) 节：24 处语句，分在 10 个函数里；
  - 第 (2) 节：这些函数的 10 个调用处；
  - 第 (3) 节：读条目与准入的每一处；
  - 第 (4) 节：包内其它非测试文件只在报告结构里带任务表名。
- 台账普查表逐行对应这份输出。
- 三个生命周期钩子方法各占一行，都是 covered。

**第 4 条（`population-additions.md`）。** 公开签名都没有变。HX-144、HX-145 只更新位置与读码事实，见第 1 节。`06-new-pub-lines.sh e86b4ba`：新增 pub 行 85，每行都找到了人口行号，缺失 0（`05-new-pub-lines.txt`），与第 43 圈的输出逐行相同。

**变体（`python3 -I evidence/cycle-45/lane-a/mutations.py e86b4ba <暂存目录>`，`04-mutations.txt`）。** 

- 退出码 0，最后一行是 `all variants caught`：15 个变体每一个都至少被一个测试抓到。
- 未变异时两组测试分别是 6/6、5/5。
- 各变体与抓到它的测试：

| 变体 | 抓到它的测试 |
|---|---|
| B-a 准入不比较 | 两组 |
| B-b 不服务 schema 的引擎也准入 | 新文件 |
| B-c 准入后永不重查 | 第六个块 |
| B-d / B-e / B-f 三个钩子各自不准入 | 新文件 |
| B-g / B-h / B-i 三个只取 driver 的方法各自不准入 | 新文件 |
| B-j `on_setup` 不 `serve` | 「`setup` 之前只经 `register_async_hook`」的正对照 |
| B-k `attach` 不 `serve` 也不准入 | 锁定的 collision 测试 |
| B-l `on_setup` 不准入 | 锁定的第五个测试 |
| B-m / B-n / B-o 三个按控制器的方法各自不 `serve` | 第六个块 |

**测试数与门禁（都在 `e86b4ba` 上）。**

- `bash scripts/ci.sh`：退出码 0，82 / 875 / 842。派发时是 82 / 869 / 836，各加 6，等于新文件的测试块数，只增不减。
- `moon info && moon fmt` 之后工作树无差异；`.mbti` 无差异。
- `m04-initial.sh`：`distinct symbols 17; ungated 1`，未加闸的仍只有 TR-158（`06-progress.txt`）。
- 第 38 圈 `gates.sh e86b4ba`（`07-gates38-on-e86b4ba.txt`）：
  - 26 条命令，25 条退出码 0。
  - 退出码 1 的一条与第 43 圈验收者 `acceptor/gates38-on-d9d3633.txt` 是同一条：已删的七个 `Controller` 方法的比较。
  - 与该文件相比，除暂存路径与提交号外只差三处，都来自本步：
    - 两个引擎文件的行数；
    - 新测试文件出现在「自 `e225a67` 起改动的文件」里（154 → 155，反向比对 new 12 → 13，identical 35 与 differ 107 不变）；
    - `files-differing-between-rules-1-3-and-rules-1-5=107` 不变。
  - `.mbti` 的泄漏检查五种形态都是 0。
- 第 40 圈 `gates.sh e86b4ba`：31 条退出码都是 0。
- `body_cmp.py aefaae5 e86b4ba`（`08-body-cmp.txt`）：除首行外，与验收者的 `acceptor/body-cmp-d9d3633.txt` 逐字相同，末行 `methods differing or unknown: 1`。
- B (7) 上溯 `trace.sh e86b4ba`（`b7-e86b4ba/`，退出码 0）：`summary.txt` 与 `evidence/cycle-42/lane-a/b7/1b09462/summary.txt` 逐字相同。本步没有新增铸造点，引擎读物理名不铸造能力。

## 3. 实际投入

- 派发（合并提交 `2bd8f36`）03:44:01；红测试 `d8dd70e` 03:53:06；补测试 `6306473` 与修复 `e86b4ba` 都是 03:58:07；文档 `9c16a84` 04:04:04。之后是门禁与本文件，提交时刻见 `git log`。
- 计划 30–60 分钟。
- 机器时间：`ci.sh` 两次（第一次在测试文件补齐之前），escape-proof 6 次，在 `40ff5e7` 的树上取值一次，变体一轮（15 个），第 38、40 圈门禁与 `body_cmp` 各一次，B (7) 一次。

## 4. 下一步与请求

- **交验收**：卡片 1 的返工。M-04 保持 `开放`，进度量 `ungated-plumbing` 仍为 1，即 TR-158，按 D-11 (iv) 在 M-04 第 (6) 步处置。
- **请主 agent 知悉**：第 1 节「一处有意的行为变化」。没有服务过任何 schema 的引擎一律拒绝；只经 `register_async_hook` 在 `setup` 之后登记的引擎属于这种情况。若要让这类引擎可用，做法是由 `Controller::register_async_hook` 把 schema 交给钩子，要改 `runtime` 的公开 trait。本步没有做，交主 agent 定。
- **反方向撞名**：按 N-60 (3) 没有处理，台账普查表最后一行照旧是 debt。
- **没有向主 agent 提的问题。**
