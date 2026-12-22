# 工作者提案（第 45 圈 A 路，M-04 第 (5a) 步返工，只做卡片 1）

本文件只是改动与验证的索引。判据有两层：

- 第 43 圈 A 路验收结论 `evidence/cycle-43/lane-a/acceptance.md`：卡片 1 与「下一步要达成的结果」第 1–4 条。
- 主 agent 的三次答复：
  - 账本 N-60 (2)：只取 driver 的三个方法在不变量之内。
  - 更正消息：迁移按旧清单里的任务表名执行语句一路（只读调查 `9cc6a16` 的 (e1)(e2)）在本次返工之内；(e2) 的起始状态能否只经公开入口造出，由本步确定。
  - 账本 N-61：钩子取选项 (1)（按控制器的适配器）；只取 driver 的三个方法保留同一规则、不改签名，余下情形按事实写明。

不涉及任务表名的撞名（实体名等于框架表名、连接表名、影子前缀、索引名、只差大小写、长名截断）不在本步，没有处理。

「已核验并锁定保留的条目」都没有改：

- D-13 (i)、C2-54；
- A1 已有的 12 个测试块，包括 `src/migration/async_task_table_collision_migration_wbtest.mbt`，该文件没有改，新文件只调用它的函数；
- M-05 的锁定部分。

HX-144、HX-145 只更新了位置与读码事实。HX-146 是新增的一行，记删去的公开 trait 实现（契约 1 B (5)）。

**提交**（都在本路分支 `claude/charming-noyce-71b73c-lane-a`，基于 `2bd8f36`）：

| 提交 | 内容 |
|---|---|
| `d8dd70e`、`6306473` | 卡片 1 的红测试 |
| `e86b4ba` | 卡片 1 的修复：引擎唯一的准入规则 |
| `9c16a84`、`a47e9a9` | 台账、文档与证据 01–08 |
| `1b4e0b3` | 顾问之后的探针 09 与 `ci.sh` 记录 10 |
| `558037e` | N-61 的红测试：钩子按控制器，以及迁移的旧任务表名 |
| `e550800` | N-61 的修复（台账的 `fix-commit`） |
| `04e0447` | 补一个测试块：从未挂接的引擎拒绝只取 driver 的方法。`src/` 在此定稿 |
| `9224431`、`b46611a` | 证据 11–14、普查与变体脚本更新、门禁重跑、台账与文档 |
| 最后一个提交 | 只改本文件与 `retro-entry.md` |

## 1. 修改的文件与条目

**产品代码**（`git diff --numstat 2bd8f36 04e0447 -- src ':!*_test.mbt' ':!*_wbtest.mbt'`）：

- `src/async_computations/engine.mbt`、`ddl.mbt`；
- `src/migration/ddl_executor.mbt`、`diff.mbt`；
- `src/async_computations/pkg.generated.mbti`：只删一行 `pub impl @runtime.AsyncTaskLifecycleHook for AsyncComputationEngine`。其它 `.mbti` 无差异。

**(A) 钩子：按挂接的控制器准入（N-61 (1)）。**

- **缺口的原因。** `e86b4ba` 上，准入的依据是引擎服务过的全部 schema 的并集。钩子只拿到事务，不知道语句落在哪个库。
  - 顾问的探针（`09-*`）：引擎挂接 A 之后，再登记为 B 的钩子。B 上的删除与同步输出两条路径对 B 的实体表 `Tk` 执行了语句。
- **做法。**
  - `AsyncComputationEngine` 不再实现 `@runtime.AsyncTaskLifecycleHook`。
  - `attach` 向控制器登记包外不可见的 `priv struct ControllerBoundHook { engine, tables }`。`tables` 是该控制器 schema 的表，由 `other_table_names(EntityToTableMap::from_schema(controller.schema))` 取得，不铸造能力。
  - 五个钩子方法改为这个适配器的实现，方法体执行的语句不变，准入时按 `hook.tables`。
  - 不成环：控制器持有适配器，适配器持有引擎，引擎不回指控制器。
- **准入规则仍只有一处。** `admission_refusal(entry, tables : Map?)` 改为以「语句所落的那个库的表」为参数的自由函数，比较仍是 `collision_with_tables`（与 HX-144 的 `task_table_collision` 同一规则）。`e86b4ba` 的 `ServedTables`、`serve` 与按代数缓存的准入都去掉了，每条语句直接按所落库的表核对。各条路径用哪些表：
  - 钩子：`hook.tables`。
  - 按控制器的三个方法（`invalidate_unapplied_tasks`、`handle_async_return`、`cleanup_async_tasks`）：传入控制器的表。它们不再把这些表并入引擎记下的表，因此 `e86b4ba` 上「为 B 执行之后在 A 上也拒绝」的过度拒绝没有了，第六个块的期望相应改为 `accepted`。
  - `attach`：本控制器的表，在登记任何东西之前；第 43 圈的拒绝照旧。
  - 只取 driver 的三个方法：见 (B)。
- **「只经 `register_async_hook` 登记」由不可表达闭合。** 裸的 `ctrl.register_async_hook(engine)` 不再编译。
  - 包外攻击（`11-attack-register-engine-as-hook_test.mbt.txt` 放进根包）：native 与 js 都是 `moon check` 退出码 1，报 `AsyncComputationEngine does not implement trait AsyncTaskLifecycleHook`。
  - 同一攻击在 `e86b4ba` 上编译通过，退出码 0（`11-attack-register-engine-as-hook.txt`）。
  - 测试里原来的两条路径（「只经 `register_async_hook`」「`setup` 之前只经 `register_async_hook`」）因此不能再写，换成「引擎先挂接另一个 schema 的控制器、再在 `setup` 之后挂接本控制器」一路。

**(B) 只取 driver 的三个方法（N-61 (2)）。** 签名不变。

- **现在的核对。** 经同一条准入规则，`tables` 取引擎挂接过的各控制器的表（`bound_tables`）。引擎从未挂接时拒绝，新测试块断言了这一点，两库。
- **三条语句。**
  - `list_tasks`、`find_task` 只执行只读 `SELECT`。
  - `complete_task_as_worker` 执行 `UPDATE <任务表> SET result, status WHERE id = <task_id>`。
- **余下情形。**
  - 前提：调用方传入一个该引擎从未挂接过的库的 driver。三个方法的签名里没有 schema，引擎无从得知那个库有哪些表。
  - 探针 `12-probe-driver-only-unbound.txt`（两库，native 与 js 相同）：引擎挂接 A，A 上没有 `Tk` 实体；对 B 的 driver 调用，B 上 `Tk` 是实体表。三条语句都在 B 的 `Tk` 上执行：
    - `list_tasks` 读出实体行后解码失败，报 `InvalidRecord("async task row missing integer id")`；
    - `find_task(1)` 没有找到行；
    - `complete_task_as_worker(1)` 的 `UPDATE` 影响 0 行，因为实体 id 是文本 `rec_N`；
    - `Tk` 三行不变。
  - 把这三个方法改为绑定控制器，是对外部 worker 接口的改动，不在本步。
  - 台账普查表的这一行写的是「余下情形未闭合，是否阻塞由验收者判」，没有写成已闭合。

**(C) 迁移：上一份 manifest 记下的任务表名（N-61 (3)，调查的 (e1)(e2)）。**

- **语句与名字的来源**（普查第 (5) 节）。
  - `invalidate_retired_async_task_tables_in_tx` 按旧 manifest 里每条异步计算的任务表名执行失效 `DELETE`。名字由 `extract_manifest_async_task_table` 取出。
  - 它经 `run_migration_recomputations_in_tx` 与 `run_batched_short_tx_phase2` 到达。
  - 前者还被 `simulate_cascade_deletion_scope_inner` 在回滚的事务里调用，`generate_migration_diff` 与 `validate_approved_diff` 都会走到这里。
- **一处权威。** 没有在各入口另加检查，而是扩展原有的 `require_distinct_async_task_tables(schema, previous? : MigrationManifest)`：
  - 除了 schema 绑定的名字，还检查 `previous` 里每一个任务表名；
  - 规则仍是 `task_table_collision`，比较对象是新 schema 的表；
  - 报错仍是 `MigrationError::Runtime(Unsupported)`。
- **调用点放在 `plan_migration_schema` 的第一步**（`diff.mbt:1630`），而不是放在各入口。
  - 理由：旧 manifest 只在规划时与新 schema 相遇。`plan_migration_schema` 的调用处只有 `generate_migration_diff` 与 `validate_approved_diff`，二者都在模拟删除范围之前调用它。
  - `migrate_with_lock`（含 dry run）在任何 DDL 之前调用 `validate_approved_diff`（`migrate.mbt:593`，DDL 在 `:679`）。在此之前只有两段读：读未完成的迁移记录，以及「清单已写、只差收尾」的续跑一路，后者不对任务表执行语句。
  - 原来在 `migrate`、`setup`、`create_migration_baseline` 入口第一步的调用不变，锁定的测试照旧。
- **(e1) 也由这一处闭合。** 新实体 `Tk` 的表名等于旧 manifest 里的任务表名，规划的第一步就拒绝，不会走到「建表被跳过、实体绑到旧任务表上」。
- **(e2) 的起始状态能否只经公开入口造出：能。**
  - 新测试在修复后的树上这样造：不挂引擎的 `Controller::setup` 建出实体 `Tk` 的表，再用公开的 `build_migration_manifest(v1)` 与 `save_migration_manifest(driver, …)` 记下一份把 `Tk` 同时记为实体表与任务表的 manifest。
  - `MigrationEngine::setup(install)` 与 `create_migration_baseline` 拒绝记下这样的 manifest，见第 43 圈锁定的 `installing or baselining …` 测试。
  - `build_migration_manifest` 本身不检查。
  - 修复因此要保证的是：不管 manifest 从哪里来，迁移都不按它记下的、与新 schema 的表同名的任务表执行语句。
  - 本步没有给 `save_migration_manifest` 或 `build_migration_manifest` 加检查：它们只写或只算 manifest，不对任务表执行语句。
- **名字的前两个来源不互相对照。** 两个来源是引擎定义的 config 与 schema 绑定，这是调查的事实。读码看两边各自都按库里的表核对过，不一致时各自的语句不落在实体表、连接表或框架表上；台账普查表最后一行写明了这一点。本步没有加两者的一致性检查。

**测试。**

- **`src/async_task_table_late_registration_test.mbt`**（根包，八个块）。
  - 改动：两条 `register_async_hook` 路径换成「先挂接另一个 schema 的控制器」一路，共七条路径；第六个块的期望由 `refused` 改为 `accepted`，即上文说的过度拒绝。
  - 新增两个块：
    - 一个引擎挂接两个控制器（SQLite）：A 上删除宿主，照常清掉 A 的任务；B 上被拒，`Tk` 不动。
    - 从未挂接的引擎拒绝只取 driver 的三个方法（两库）。
- **`src/migration/async_task_table_retired_name_migration_wbtest.mbt`**（新文件，三个块）。
  - (e1)：两库都 `rejected`，`Tk` 的三条任务不动。
  - (e2)：两库都 `rejected`，实体 `Tk` 三行不动。
  - 正对照：新实体名为 `Tk2`，两库都 `accepted`，照常清掉 `Tk` 的 `pending`、`success`。

**文档。**

- **台账** `docs/escaped-defects/2026-12-22-async-task-table-name-collides-with-another-table.md`：
  - `fix-commit` 改为 `e550800…`；
  - 症状第 4 条补上 `e86b4ba` 上的跨库探针，另加第 6 条，即迁移的 (e1)(e2) 与 (e2) 起始状态的事实；
  - 根因补两句：按并集准入；任务表名的三个来源；
  - 覆盖补两条；
  - 普查表按 `04e0447` 重写：
    - 钩子按适配器；
    - 新增「经 `register_async_hook` 登记」一行，为不可表达；
    - 只取 driver 一行写明余下情形与探针；
    - 迁移旧 manifest 一行改为 covered；
    - 新增「名字的两个来源」一行；
  - red-first 与修复各加 N-61 一段。
- **`test-changes.md`**：根包测试文件一行按现状重写；新增迁移测试文件一行。
- **`population-additions.md`**：
  - HX-144：非测试调用点的位置改为 `ddl_executor.mbt:759`。
  - HX-145：方法体改为登记 `ControllerBoundHook`。
  - 新增 HX-146：删去的 `pub impl`，以及 `population.md` 的 TR-007–TR-010 此后指向适配器的同名实现，由 M-04 第 (8) 步裁定。

**本目录**（`e86b4ba` 时的 01–02、07–10 留作历史；03–06、08 已在 `04e0447` 上重跑并覆盖）：

| 文件 | 内容 |
|---|---|
| `01-*`、`02-*` | 卡片 1 第一版的红（对 `40ff5e7`）与绿（`e86b4ba`） |
| `census.sh`、`03-census.txt` | 同类普查，在 `04e0447` 上；第 (5) 节为迁移 |
| `mutations.py`、`04-mutations.txt` | 17 个变体，在 `04e0447` 上 |
| `05-new-pub-lines.txt`、`06-progress.txt` | `06-new-pub-lines.sh 04e0447`、`m04-initial.sh` |
| `07-gates38-on-04e0447.txt`、`07-gates40-on-04e0447.txt`、`b7-04e0447/` | 第 38、40 圈 `gates.sh` 与 B (7) 上溯 |
| `08-body-cmp.txt` | `body_cmp.py aefaae5 04e0447` |
| `09-*` | 顾问之后的跨库探针（`e86b4ba`） |
| `10-ci-04e0447.txt` | `ci.sh` |
| `11-*` | 包外攻击 |
| `12-*` | 只取 driver 的余下情形探针 |
| `13-red-*` | N-61 的红：escape-proof 对 `e86b4ba` |
| `14-green-*` | N-61 的绿 |

## 2. 验证命令与退出码

PATH 按 AGENTS.md 设置；PostgreSQL 只用 `127.0.0.1:55439` 的隔离库（`@driver.with_isolated_pg_db`）。

**先红后绿。**

- 卡片 1 第一版：`escape-proof.sh src 40ff5e7 'async task table late registration*'` 6 测 5 败，`red [test-failure]`，native 与 js（`01-*`）。
- N-61，钩子：`bash scripts/escape-proof.sh --target native src e86b4ba 'async task table late registration*'` 得 `Total tests: 8, passed: 6, failed: 2`，`ESCAPE-PROOF: red [test-failure]`；js 相同（`13-red-late-registration-*.txt`）。失败的两个：
  - 两个控制器一例：`e86b4ba` 上 A 的删除也被拒，A 的任务没有清掉；
  - 第二个库一例：`e86b4ba` 上在 A 上也拒绝。
- N-61，迁移：`bash scripts/escape-proof.sh --target native src/migration e86b4ba 'async task table retired name*'` 得 `Total tests: 3, passed: 1, failed: 2`，`red [test-failure]`；js 相同（`13-red-retired-name-*.txt`）。
  - (e1) 两库都是 `("accepted", ["failed"])`：两条任务被删，迁移通过。
  - (e2) 两库都是 `("accepted", [("t2", "done")])`。
  - 正对照通过。
- green 在 `9224431` 上（`src/` 与 `04e0447` 相同；`14-green-*.txt`）：根包 8/8、迁移包 `async task table*` 7/7、异步包 72/72，native 与 js。

**变体**（`python3 -I evidence/cycle-45/lane-a/mutations.py 04e0447 <暂存目录>`，`04-mutations.txt`）：退出码 0，最后一行 `all variants caught`。未变异时三组测试分别是 8/8、5/5、7/7。17 个变体各至少被一组抓到：

| 变体 | 抓到它的测试 |
|---|---|
| B-a 准入不比较 | 根包与锁定的 collision 测试 |
| B-b 从未挂接的引擎准入只取 driver 的方法 | 根包（从未挂接一块） |
| B-c 钩子按挂接过的全部控制器的表准入（即 `e86b4ba` 的并集） | 根包（两个控制器一块） |
| B-d / B-e / B-f 三个钩子各自不准入 | 根包 |
| B-g / B-h / B-i 三个只取 driver 的方法各自不准入 | 根包 |
| B-j `attach` 不记下控制器的表 | 根包 |
| B-k `attach` 不准入 | 锁定的 collision 测试 |
| B-l `on_setup` 不准入 | 锁定的第五个测试 |
| B-m / B-n / B-o 三个按控制器的方法改按挂接过的表准入 | 根包（第二个库一块） |
| M-a 不查旧 manifest 的任务表名 | 迁移的 (e1)(e2) |
| M-b `plan_migration_schema` 不检查 | 迁移的 (e1)(e2) |

**门禁**（都在 `04e0447` 上）：

- `bash scripts/ci.sh`：退出码 0，82 / 880 / 847（`10-ci-04e0447.txt`）。返工前是 82 / 875 / 842，各加 5，等于本次新增的测试块数（根包 +2，迁移 +3），只增不减。
- `moon info && moon fmt` 之后工作树无差异；`.mbti` 只差上述一行删除。
- `06-new-pub-lines.sh 04e0447`：新增 pub 行 85，每行都找到人口行号（`05-new-pub-lines.txt`）。除首行外与 `e86b4ba` 上的输出相同；删去的 `pub impl` 行不是新增行，由 HX-146 记。
- `m04-initial.sh`：`distinct symbols 17; ungated 1`，未加闸的仍只有 TR-158（`06-progress.txt`）。
- 第 38 圈 `gates.sh`：26 条命令，25 条退出码 0；退出码 1 的一条与 `e86b4ba` 上、第 43 圈验收者 `acceptor/gates38-on-d9d3633.txt` 是同一条（已删的七个 `Controller` 方法的比较）。与 `07-gates38-on-e86b4ba.txt` 相比只差本步带来的几处：改动文件的行数，新增迁移测试文件（改动文件 155 → 156，反向比对 new 13 → 14，identical 35 与 differ 107 不变），`.mbti` 差异多出删去的 `pub impl` 一行。
- 第 40 圈 `gates.sh`：31 条退出码都是 0；与 `e86b4ba` 上的输出相比只差改动文件的行数与新增的迁移测试文件。
- `body_cmp.py aefaae5 04e0447`：除首行外与验收者的 `acceptor/body-cmp-d9d3633.txt` 逐字相同，末行 `methods differing or unknown: 1`（`08-body-cmp.txt`）。
- B (7) 上溯 `trace.sh 04e0447`：退出码 0，`b7-04e0447/summary.txt` 与 `evidence/cycle-42/lane-a/b7/1b09462/summary.txt` 逐字相同。本步没有新增铸造点：适配器与迁移的检查都只读物理名，不铸造能力。

## 3. 实际投入

- 派发（合并提交 `2bd8f36`）03:44:01。
  - 卡片 1 第一版：修复 `e86b4ba` 03:58:07。
  - 顾问之后的探针与给主 agent 的消息：`1b4e0b3`。
  - N-61 答复之后：红测试 `558037e`、修复 `e550800`、补测试 `04e0447`、证据 `9224431`、门禁重跑 04:26–04:35、文档 `b46611a`，时刻见 `git log`。
- 计划 30–60 分钟；实际超出，因为范围两次扩大：迁移一路的更正，以及 N-61。
- 机器时间：
  - `ci.sh` 三次；
  - escape-proof 共 14 次（第一版 6 次，N-61 两轮各 4 次）；
  - 变体两轮（15 个、17 个）；
  - 门禁、`body_cmp`、B (7)、`06-new-pub-lines.sh`、`m04-initial.sh` 各两轮；
  - 探针三次（`09`、`11`、`12`）。

## 4. 下一步与请求

- **交验收**：卡片 1 的返工，含 N-61 的三项。
  - M-04 保持 `开放`。
  - 进度量 `ungated-plumbing` 仍为 1，即 TR-158，按 D-11 (iv) 在 M-04 第 (6) 步处置。
- **请验收者判定**：只取 driver 的三个方法的余下情形（第 1 节 (B)）是否阻塞。
- **请主 agent 知悉**：
  1. (e2) 的起始状态在修复后的树上仍能只经公开入口造出（`build_migration_manifest` 加 `save_migration_manifest`）。修复保证的是迁移不按这样的名字执行语句，不是这样的 manifest 写不进去。
  2. 名字的前两个来源（引擎定义的 config 与 schema 绑定）之间仍没有一致性检查（第 1 节 (C) 末条）。
- **没有向主 agent 提的问题。**
