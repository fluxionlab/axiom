# 工作者提案（第 43 圈 A 路，M-04 第 (5a) 步）

- **执行者。** Claude Opus 5.5，新起；本轮中途上下文被压缩一次，之后接着做。
- **工作位置。** 本路 worktree，分支 `claude/charming-noyce-71b73c-lane-a`，起点 `ea8c3ce`。
- **提案的位置。** 按设计契约 1 C 类「工作者提案的位置」写在本文件。本路不写验收记录、`retro.md`、状态头与账本。

**提交。**
- `043a734`：只含红测试三个文件（`src/runtime/record_patch_hard_deletion_declared_test.mbt`、`src/async_computations/async_task_table_collision_test.mbt` 当时的四个块、`src/migration/async_task_table_migration_names_wbtest.mbt`）。
- `321fac5`：D-13 (i) 的修复、A1 引擎一侧的修复、C2-54 的三行声明、`.mbti`。D-13 (i) 台账条目的 `fix-commit`。
- `5fabe8c`：只含迁移一侧的红测试 `src/migration/async_task_table_collision_migration_wbtest.mbt`。
- `8815f70`：A1 迁移一侧的修复，规则改为公开的 `task_table_collision` 供两个引擎共用；引擎读物理名改为不铸造能力。
- `52e6566`：A1 的第五个测试（`attach` 之后注册的定义），只改这一个测试文件。
- `ae25d7c`：两个台账条目、`test-changes.md`、`population-additions.md`、本目录的脚本与输出。
- `5f4f3a9`：第 38、40 圈门禁与 B (7) 上溯的输出，本文件与 `retro-entry.md` 的初稿。
- 顾问意见之后：
  - `553378e`：只改 `async_task_table_collision_test.mbt`。名字测试加 id 序列名与迁移临时表名两例（红）；第五个测试改为列出全部表。
  - `40ff5e7`：规则补上 PostgreSQL 的 id 序列与迁移临时表前缀；迁移的临时表前缀提成常量；迁移包名字测试加临时表一例。A1 台账条目的 `fix-commit`。`src/` 在此定稿。
  - `ad3a996`：台账、`test-changes.md`、`population-additions.md` 与证据随之更新，`40ff5e7` 上的 `ci.sh`、绿证明、变体与门禁重跑（提交时也带上了本文件与 `retro-entry.md` 的中间稿）。
- 最后一个提交：本文件与 `retro-entry.md`，只改这两个文件。

## 1. 修改的文件与条目

**产品代码**（`git diff --numstat ea8c3ce 40ff5e7 -- src`）

- `src/runtime/scheduler.mbt`（+4 −9）：`apply_record_patch_in_tx` 的补丁键校验去掉 `k != @core.hard_deletion_property_name &&` 的豁免（`:1417`–`:1427`）；删去两处因此不可达的 `continue`（硬删除键不在目标里时跳过）。
- `src/async_computations/ddl.mbt`（+60）：
  - 私有常量 `framework_table_names`：9 个框架表名加 PostgreSQL 的 id 序列名，迁移的 4 个按值列出；
  - 私有常量 `migration_shadow_table_prefix`；
  - 新公开 `task_table_collision(@storage.EntityToTableMap, String) -> String?`：忽略 ASCII 大小写比较实体表名、关系连接表名、上述名字，并拒绝临时表前缀。
  - 名单按全树 `CREATE (TABLE|VIEW|SEQUENCE)` 检索逐处对账（`15-physical-names-reconciliation.txt`）。
- `src/async_computations/engine.mbt`（+74 −3）：
  - `attach` 改为 `-> Unit raise AsyncError`，在注册钩子与 handle 之前对全部定义检查；
  - `on_setup` 在建任何任务表之前对全部定义检查（`attach` 之后注册的定义），报 `RuntimeError::Unsupported`；
  - 新私有 `require_entry_for(controller, id)`，`invalidate_unapplied_tasks`、`handle_async_return` 改用它；`cleanup_async_tasks` 在任何语句之前对全部定义检查；
  - 物理名取自 `@storage.EntityToTableMap::from_schema(controller.schema)`，不新增铸造点。
- `src/migration/ddl_executor.mbt`（+28）：新私有 `require_distinct_async_task_tables(schema)`，对 `collect_schema_async_task_targets` 给出的每个任务表调用上面的规则，报 `MigrationError::Runtime(Unsupported)`。
- `src/migration/migrate.mbt`（+1）、`setup_acceptance.mbt`（+2）：`migrate`（参数检查之后、取锁之前）、`setup`、`create_migration_baseline` 第一步调用它。
- `src/migration/column_promotion.mbt`（+7 −1）：SQLite 列重建的临时表前缀 `__axiom_shadow_` 提成私有常量 `migration_shadow_table_prefix`，行为不变。
- `src/async_computations/pkg.generated.mbti`（+3 −1）：

```
+pub fn task_table_collision(@storage.EntityToTableMap, String) -> String?
-pub fn AsyncComputationEngine::attach(Self, @runtime.Controller) -> Unit
+pub fn AsyncComputationEngine::attach(Self, @runtime.Controller) -> Unit raise AsyncError
```

  其余八份非内部 `.mbti` 未变，根门面没有重导出。

**测试**
- 新文件 4 个，12 个测试块（`test-changes.md`「新增测试文件」末四行）。
- 改动的既有测试 1 个：C2-54（`src/runtime/v2_properties_and_routing_test.mbt`）加 3 行声明，断言未改（`test-changes.md`「M-04 第 (5a) 步」一节）。

**文档**
- `docs/escaped-defects/2026-12-22-record-patch-hard-deletion-without-declaration.md`：`tier: full`、`admission-policy`、`runtime`、`contract`、`closed`、`fix-commit: 321fac5…`。同机制条目连本条 7 条。
- `docs/escaped-defects/2026-12-22-async-task-table-name-collides-with-another-table.md`：`tier: full`、`ddl-generation`、`async_computations, migration`、`contract, wbtest, pg`、`closed`、`fix-commit: 40ff5e7…`。普查表有两行 `debt`（见第 4 节问题 1、2）。
- 两条都按 P-13 不开 issue、不评论；`issue: #23` 沿用前两条的写法。
- `test-changes.md`：第二类加「M-04 第 (5a) 步：C2-54」一节（5 组，处置都是「留在测试支撑入口」，D5 的夹具改为如实声明）；「新增测试文件」加四行。锁定的划分表与筛选表未改。
- `population-additions.md`：HX-144 `task_table_collision`、HX-145 `AsyncComputationEngine::attach`（改签名使 `.mbti` 行成为新增行），归类栏「未归类」，裁定步 M-04 第 (8) 步。

**本目录**

| 文件 | 内容 |
|---|---|
| `01-red-d13-{native,js}.txt` | `escape-proof.sh src/runtime ea8c3ce 'record patch hard deletion*'` |
| `01-red-a1-{native,js}.txt`、`01-red-a1-native-values.txt` | `escape-proof.sh src/async_computations ea8c3ce 'async task table collision*'`（当时四个块）；后者是两个撞名测试在修复前的取值 |
| `01-red-a1-late-registration-{native,js}.txt` | 第五个块对 `ea8c3ce` |
| `01-red-a1-migration-{native,js}.txt` | `escape-proof.sh src/migration ea8c3ce 'async task table collision*'`（当时只有名字测试） |
| `01-red-a1-migration-route-{native,js}.txt`、`…-native-values.txt` | 迁移一侧对 `321fac5`（只有引擎一侧修复）；后者是修复前的取值 |
| `05-green-{d13,a1,a1-migration}-{native,js}.txt` | 同三个过滤对 `HEAD`（= `40ff5e7`） |
| `02-hard-delete-callers.txt` | `hard_delete_host_in_tx` 的调用点，`ea8c3ce` 与 `321fac5` |
| `census.sh`、`census-entity-framework-names.mbt.txt`、`03-census-entity-framework-names.txt` | 实体名能否等于框架表名的普查（一条命令） |
| `04-ci-321fac5.txt`、`04-ci-52e6566.txt`、`04-ci-40ff5e7.txt` | `ci.sh` 摘要 |
| `06-rev-compare-8815f70.txt` | 第 40 圈 `rev_compare.py` 的契约 3 B 类反向替换比对 |
| `mutations.py`、`07-mutations.txt` | 判别力：16 个变体（D-13 两个、A1 十四个），在 `40ff5e7` 上 |
| `08-escape-proof-nearest-tests.txt` | 四条最近的现有测试对 `ea8c3ce` |
| `09-a1-same-class-census.txt` | A1 的同类普查：任务表名的产生处、执行语句处与检查 |
| `10-new-pub-lines.txt` | `06-new-pub-lines.sh HEAD`，缺失 0 |
| `11-progress.txt` | 进度量 `m04-initial.sh` |
| `12-gates.txt`、`gates38-on-*.txt`、`gates40-on-*.txt`、`b7-52e6566/` | 第 38、40 圈 `gates.sh`（`52e6566` 与 `40ff5e7`）与 B (7) 上溯（`52e6566`）的输出与摘要 |
| `13-red-a1-sequence-shadow-{native,js}.txt` | 顾问意见后补的两例对 `52e6566` |
| `14-hard-deletion-outside-runtime.txt` | 硬删除属性在 storage、migration、core 的引用；迁移的 `RecordPatch` 分支 |
| `15-physical-names-reconciliation.txt` | 全树 `CREATE (TABLE|VIEW|SEQUENCE)` 与规则名单的逐处对账 |

## 2. 验证命令与退出码

按验收记录 A 路「下一步要达成的结果」第 1–3 条、A1 与预期。

**第 1 条（D-13 (i) 先红后绿、对照、台账）。**
- 红：`bash scripts/escape-proof.sh --target native src/runtime ea8c3ce 'record patch hard deletion*'` → `Total tests: 3, passed: 1, failed: 2`，`ESCAPE-PROOF: red [test-failure]`；js 相同。两个失败都是 `(false, 0) != (true, 1)`：第二次 `setup` 没有失败、宿主 0 行。对照（目标列了 `_isDeleted_`）通过。
- 绿：同命令对 `HEAD`（`40ff5e7`）→ `3/3`，`green`；js 相同。
- 变体 D13-a（放回豁免）被两个红测试抓到；D13-b（去掉经补丁的硬删除）被对照抓到。
- 台账条目见上。

**第 2 条（`hard_delete_host_in_tx` 各调用点的依据）。** `git grep -nE 'hard_delete_host_in_tx\(' 321fac5 -- src ':!*_test.mbt' ':!*_wbtest.mbt'`（`02-hard-delete-callers.txt`）：定义 1 处，调用 2 处，与设计 D-13 (i) 所说相同。
- `src/runtime/scheduler.mbt:1431`（`apply_record_patch_in_tx`）：授权的声明是计算目标的属性列表。补丁的每个键，含 `_isDeleted_`，都必须在其中（`:1417`–`:1427`），否则报 `ComputationFailed` 并回滚。目标来自 `resolve_schema_handles` 钉住的声明（D-11、D-12）。
- `src/runtime/scheduler.mbt:1617`（`apply_computation_output` 的值输出）：条件是目标为 `Property(entity, property)` 且 `property == _isDeleted_`、值为真。目标本身就是该属性，目标即声明；目标同样来自钉住的声明。
- 迁移一侧不调用这个函数：`write_migration_scalar_value_in_tx`（`src/migration/recompute_executor.mbt:2626`）对 `_isDeleted_` 的 `Property` 目标自行删行，条件与上一处相同；迁移的 `RecordPatch` 分支（`:2858`）整体调用 `update_in_tx`，存储包里没有一处引用硬删除属性（`14-hard-deletion-outside-runtime.txt`），所以那里是一次列写。写进台账普查表；另见第 4 节观察。

**第 3 条（受影响的既有测试按第二类裁定）。**
- 修复提交上未改夹具时失败的只有 C2-54（`moon test -p fluxionlab/axiom/runtime`：109 测 1 败，`RuntimeError.ComputationFailed`）；`ci.sh` 在 `321fac5`（已改夹具）上全过。
- 处置写在 `test-changes.md`「M-04 第 (5a) 步」一节，5 组。反向替换（`06-rev-compare-8815f70.txt`）：C2-54 一行两栏为 NO，文件级 3 个差异块都标 `inside C2-54`，即 3 行声明。

**A1（任务表名撞名，先红后绿，两库，台账，普查）。**
- 引擎一侧红：`escape-proof.sh --target native src/async_computations ea8c3ce 'async task table collision*'` → `4` 测 `3` 败，`red [test-failure]`；js 相同。修复前的取值（`01-red-a1-native-values.txt`）：
  - SQLite：四步都是 `accepted`，`Tk` 只剩 `("t2", "done")`；
  - PostgreSQL：`setup`、`cleanup`、`handle_async_return` 报别的错误，`invalidate_unapplied_tasks` 为 `accepted`，`Tk` 同样只剩一行。
  - 第五个块（`attach` 之后注册）对 `ea8c3ce`：`setup` 没有被拒，建出了任务表 `_AsyncTask_entity_Shadow`，两个目标都是 `red [test-failure]`（`01-red-a1-late-registration-*.txt`，当时只列 `_AsyncTask_` 开头的表）。
  - 这条路上「在任何 DDL 之前」不成立：`setup` 在调用钩子之前已建出实体表与框架表，成立的是「在任何任务表 DDL 之前」。`553378e` 起第五个块列出全部表并断言这一点。`attach` 之后注册的定义也不会作为 handle 交给控制器，因为 `attach` 只注册它当时有的定义。见第 4 节问题 1 的补充。
- 名单的完整性（顾问意见后补）：全树 `CREATE (TABLE|VIEW|SEQUENCE)` 检索逐处对账（`15-physical-names-reconciliation.txt`），补出两处：
  - PostgreSQL 的 id 序列 `_axiom_id_seq`，PostgreSQL 上序列与表共用命名空间；
  - 迁移在 SQLite 上重建列时先 `DROP TABLE IF EXISTS` 的临时表 `__axiom_shadow_<表>`。
  - 两例先红：`escape-proof.sh src/async_computations 52e6566 'async task table collision*'` → 5 测 1 败，两例为 `accepted`，native 与 js（`13-red-a1-sequence-shadow-*.txt`）；`40ff5e7` 修复后为绿。
  - 过滤视图没有 `CREATE VIEW`，经基表读写，不是物理名。
- 迁移包的名字测试对 `ea8c3ce`：`red [test-failure]`，两个目标。
- 迁移一侧红：`escape-proof.sh --target native src/migration 321fac5 'async task table collision*'` → `4` 测 `2` 败；js 相同。修复前的取值（`01-red-a1-migration-route-native-values.txt`）：
  - `migrate`：SQLite 上 `accepted` 且 `Tk` 只剩一行；PostgreSQL 上报 `column "freshness_key" does not exist`；
  - `setup(install)`：`accepted` 并建出 6 张表。
- 绿：三个包同一过滤对 `40ff5e7` 都是 `green`，native 与 js。
- 两库相同：撞实体表名的测试在 SQLite 与 PostgreSQL 上期望同一个值，都通过；修复前两库结果不同（见上）。
- 正对照：默认名在两库上都被接受、行不动，引擎与迁移各一个。
- 判别：`python3 -I mutations.py HEAD <暂存目录>`，HEAD = `40ff5e7`（`07-mutations.txt`）。16 个变体全部被抓到，未变异的三组都全过：
  - 大小写、连接表、框架表、迁移表名、id 序列、临时表前缀六项；
  - 引擎五个检查点逐个去掉：`attach`、`on_setup`、`invalidate`、`handle_async_return`、`cleanup`；
  - 迁移三个入口逐个去掉；
  - D-13 两个。
- 普查（「用一条命令普查实体名能否等于框架表名并存输出」）：`bash census.sh 321fac5 <暂存目录>` → `03-census-entity-framework-names.txt`。以下 11 个实体名都被 `Schema::compile` 接受，在 SQLite 上 `setup` 也成功：
  - 9 个框架表名；
  - 默认任务表名 `_AsyncTask_entity_Shadow`；
  - 与另一关系的连接表同名的 `rel_OwnerItem`。
  - 本步没有改这一边（第 4 节问题 2）。
- 同类普查：`09-a1-same-class-census.txt`，台账 A1 条目的普查表。

**预期。**
1. D-13 (i) 红测试在修复前的提交上 `red [test-failure]`、在步提交上 `green`，对照两次都通过，台账有条目：见上。
2. `ci.sh` 退出码 0。`40ff5e7` 上 82 / 869 / 836（派发提交上 82 / 857 / 824），三个数只增不减，增加的 12 个是本步的 12 个新测试块。第二类单元 C2-54 在 `test-changes.md` 有一节。`321fac5` 上 82 / 865 / 832，`52e6566` 上 82 / 869 / 836。
3. A1 的红测试在修复前的提交上 `red [test-failure]`、在步提交上 `green`，两库相同：见上。

**测试数与门禁。**
- `moon info && moon fmt` 之后 `src/` 无改动。
- `06-new-pub-lines.sh HEAD`：新增 pub 行 85，缺失 0（`10-new-pub-lines.txt`）。
- 进度量 `bash evidence/cycle-34/acceptor/m04-initial.sh HEAD`：`distinct symbols 17; ungated 1`（`11-progress.txt`）。`ungated-plumbing` 1 → 1，本步关闭的两条路都不在这个量的成员里。
- 第 38 圈 `gates.sh`：在 `52e6566` 与 `40ff5e7` 上都是 25 条退出码 0、1 条退出码 1。退出码 1 的一条与 `evidence/cycle-42/lane-a/gates38-on-1b09462.txt` 同一条（已删的七个 `Controller` 方法的比较）。第 40 圈 `gates.sh`：两个提交上 31 条退出码都是 0。
- B (7) 上溯（`trace.sh 52e6566`，退出码 0）：摘要与 `evidence/cycle-42/lane-a/b7/1b09462/summary.txt` 逐字相同。铸造点 358 个，未变（引擎读物理名不铸造能力；`40ff5e7` 只加私有常量与一处前缀比较，不铸造，没有重跑）；两份人口文件都找不到的公开函数仍是 `ManagedRuntime::close`、`Controller::build_source_map`（`12-gates.txt`）。

## 3. 实际投入

- 提交时刻：
  - 派发提交 `ea8c3ce` 02:17:47；
  - 红测试 `043a734` 02:31:00，修复 `321fac5` 02:31:52；
  - 迁移红测试 `5fabe8c` 02:39:14，修复 `8815f70` 02:40:11；
  - 第五个测试 `52e6566` 02:42:21；
  - 台账与证据 `ae25d7c` 02:51:58；
  - 顾问意见后：红例 `553378e`、修复 `40ff5e7`；最后一个提交见 `git log`。
- 机器时间较长的几项：
  - `ci.sh` 四次（`321fac5`、`8815f70`、`52e6566`、`40ff5e7`）；
  - escape-proof 约 37 次（红、绿两轮、最近测试，另有两次为取修复前的完整取值）；
  - 变体两轮（`52e6566` 上 14 个，`40ff5e7` 上 16 个）；
  - 普查一次；
  - 反向替换比对一次；
  - 第 38、40 圈 `gates.sh` 各两次，B (7) 上溯一次。
- 改动规模：
  - 产品代码 7 个文件（+176 −13，不含 `.mbti`），`.mbti` 3 行；
  - 新测试文件 4 个（+844）；
  - 既有测试 1 个（3 行）。

## 4. 下一步与请求

- **下一步。** 按状态头，A 路是 M-04 第 (5b) 步：事件通道按 R-10 处置与预期第 3 条。要等 B 路的 R-10 判据试跑被接受。
- **超出派发范围的改动（请主 agent 知悉）。** 派发说 A1 是「异步任务表名」。第 42 圈 B 路的探针只走异步引擎。按缺陷协议做同类普查时，查出迁移引擎按 schema 的同一个名字建表并执行失效 `DELETE`。修复前在 SQLite 上 `migrate` 删掉了同名实体的两行，所以本步一并修了（`5fabe8c`、`8815f70`）。这使规则成为公开函数（HX-144）。
- **向主 agent 的问题。**
  1. **只拿驱动的三个引擎方法没有检查。** `list_tasks`、`find_task`、`complete_task_as_worker` 不接收控制器，看不到 schema；引擎也可能从未挂接。其中 `complete_task_as_worker` 执行 `UPDATE <任务表> SET result, status`。若名字撞上一个恰有这些列的实体表，就会改动该实体的行。可选的做法：
     - (a) 这三个方法也接收控制器（或 schema），按同一规则检查（改三个公开签名）；
     - (b) `attach` 时记下控制器的表名映射，没挂接的引擎拒绝这三个调用；
     - (c) 记为台账普查表的 `debt`，留给人口逐行归类（目前的写法）。
     - 请定哪一种，是否在本任务内做。
     - 同一处还有一点：在 `attach` 之后注册的定义，由 `setup` 的钩子在建任何任务表之前拒绝，但那时 `setup` 已建出实体表与框架表，所以这条路上是「在任何任务表 DDL 之前」，不是「在任何 DDL 之前」。做法 (b) 也能让 `register` 在已挂接时当场拒绝，把这条路也提到 DDL 之前。
  2. **另一个方向的撞名没有拦。** 实体名可以等于框架表名、等于默认任务表名、等于另一关系的连接表名，`Schema::compile` 与 `setup` 都接受（`03-census-entity-framework-names.txt`）。本步的规则只在任务表一侧拦，所以：
     - 实体名等于另一个异步计算的默认任务表名，在 `attach` 与迁移入口会被拒；
     - 实体名等于框架表名（如 `_Outbox_`），任务表一侧拦不到；
     - 迁移时上一份 manifest 记下的旧任务表名等于新 schema 的新实体表名，失效 `DELETE` 会作用在新实体的表上（台账 A1 普查表最后一行，`debt`）。
     - 根因的位置像是 `Schema::compile` 不保留框架表名、存储映射不检查物理名唯一。这超出 A1 的范围，请定是否另立一项。
- **观察（不是请求）。**
  - PostgreSQL 的带引号标识符区分大小写，规则按 SQLite 的不分大小写一并拒绝，使两库行为相同。代价是 PostgreSQL 上 `tk` 与 `Tk` 本可共存，现在被拒。
  - 框架表名单里迁移的 4 个名字在异步包按值列出（迁移包依赖异步包），由 `src/migration/async_task_table_migration_names_wbtest.mbt` 对照迁移包的常量，变体 A1-d 证明它能抓到漂移。新增框架表时要加进名单，这一点没有机械检查。
  - `create_migration_baseline` 在空库上修复前也会失败（`SchemaSuperset`，缺表），所以迁移测试里这一个分支的红只证明错误种类变了；`setup(install)` 那一个分支是实质的红。
  - 不铸造能力的代价：`require_entry_for` 与 `cleanup_async_tasks` 每次调用都用 `EntityToTableMap::from_schema(controller.schema)` 重建表名映射，`handle_async_return` 每个任务一次。没有测量开销。
  - 迁移重算的 `RecordPatch` 分支（`src/migration/recompute_executor.mbt:2858`）以铸造的能力整体调用 `update_in_tx`，不检查补丁键是否在计算的目标里。声明了 `_isDeleted_` 的补丁在调度器里是硬删除，在迁移重算里是一次列写，两处语义不同。这不在 D-13 (i) 的两个调用点之内，本步没有改，供主 agent 安排（可能属 D-13 (iv) 或计算族的逐行裁定）。
- **向主 agent 提过的问题。** 无（本轮没有中途提问）。
