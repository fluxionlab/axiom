# 第 43 圈 A 路 · 验收者的独立判断（M-04 第 (5a) 步）

写于打开工作者材料之前，单独提交。本文件之后不改；读过工作者材料之后的比对写在本路 `acceptance.md`。

## 所用的提交号与读序

- 派发提交（起点）`ea8c3ce`；最后一个提交 `P` = `d9d3633`（只改 `proposal.md` 与 `retro-entry.md`，`git diff --name-only ad3a996 d9d3633` 恰为这两个文件）；`P^` = `ad3a996`；`src/` 最后一次改动在 `40ff5e7`，`d9d3633` 的 `src/` 与它相同。
- 本步改 `src/` 的提交（用 `git log --format='%h %p'`、`%ci` 与逐个提交的 `git diff --name-only` 取得）：红测试 `043a734`（三个新测试文件）；D-13 与 A1 的修复 `321fac5`；迁移一侧的红测试 `5fabe8c`；迁移一侧的修复 `8815f70`；补测试 `52e6566`、`553378e`；补正 `40ff5e7`。`ae25d7c`、`ad3a996` 改台账两个条目、`population-additions.md`、`test-changes.md` 与证据。
- 判据读自：任务文件「验收者」段与共享规范；设计 D-13、F-16、R-10、契约 1 A 类第 (7) 段与 C 类「验收者的读入步骤」「独立性的可核对条件」、契约 3、第 6 节 M-04 与「派发的补充」(2)；`ea8c3ce` 上验收记录 A 路一节「下一步要达成的结果」「门禁」，与 B 路一节「不阻塞的记录」第 1 条（A1 的事实）；`ea8c3ce` 上 `retro.md` 最后两条主 agent 的派发记录；账本 N-57。
- 核验对象：本步的 `src/` 差异与四个新测试文件（直接读）。核验都在本角色暂存子目录里 `d9d3633` 的干净克隆上做。
- 本文件提交之前没有打开：`proposal.md`、`retro-entry.md`、步提交说明、`test-changes.md` 本步的差异、`docs/escaped-defects/` 的两个新条目、`population-additions.md` 新增行的内容、工作者证据目录里的任何文件。看到过的只有：逐个提交的 `git diff --name-only` 列出的工作者证据文件名；`06-new-pub-lines.sh` 的输出里新增两行的编号 HX-144（`task_table_collision`）、HX-145（`AsyncComputationEngine::attach`）。
- 本步不是裁定步。没有运行 `--oneline`、`--stat`（`gates.sh` 内部的 `git diff --stat` 除外，输出只有 `src/` 与 README 的文件名与行数）、不带 `--format` 的 `git log` 或 `git show <提交>`。

## 判据（本步要成立的）

1. D-13 (i)：声明在单个属性上的计算返回只含 `_isDeleted_` 的补丁被拒，宿主行还在；`escape-proof.sh` 红 `[test-failure]` 转绿；应当通过的对照（目标属性列了 `_isDeleted_`）照常硬删除；台账有条目。
2. `hard_delete_host_in_tx` 的每个调用点写明硬删除来自哪条声明。
3. 受影响的既有测试按契约 3 第二类裁定（设计预计 1 个）。
4. A1：异步任务表名不得等于任何实体、关系或框架表的物理名，在任何 DDL 之前拒绝，两库相同，同名实体的行不动；先红后绿，两库各有红测试与不撞名的正对照；台账有条目；一条命令普查实体名能否等于框架表名并存输出。
5. 预期 1、2 与派发加的一条（A1 的红测试修复前 `red [test-failure]`、步提交 `green`，两库相同）；「门禁」的不得退化各条。

## 结果

输出都在本目录；`<S>` 是本角色的暂存子目录。

1. **CI。** `bash scripts/ci.sh` 退出码 0；之后工作树无差异；82 / 869 / 836（`ci-summary.txt`）。相对 82 / 857 / 824 各 +12，等于四个新测试文件的测试数（3 + 5 + 3 + 1）；本步的差异里没有删去的测试。

2. **D-13 (i) 先红后绿。成立。**
   - `escape-proof.sh src/runtime ea8c3ce 'record patch hard deletion*'`：native、js 都是 3 测 2 败，`red [test-failure]`，两处都是 `(false, 0) != (true, 1)`，即宿主行被删、第二次 `setup` 没有失败；对照通过。对 `40ff5e7`：两个目标 3/3，`green`（`escape-d13-*.txt`）。
   - 模块之外（契约 1 A 类第 (7) 段，`outsider43.py`）：宿主行经 `dispatch` 的交互写入。`ea8c3ce` 上 A7 的行被硬删除（1 → 0）；`40ff5e7` 上第二次 `setup` 报 `ComputationFailed`，行还在（1 → 1）。对照 C7（实体声明 `_isDeleted_`、目标属性列出它）两边都硬删除（1 → 0）。native、js 相同（`outsider43-*.txt`）。
   - 读码：`apply_record_patch_in_tx`（`scheduler.mbt:1399` 起）去掉了键检查里对 `_isDeleted_` 的豁免，以及两处构造补丁时跳过 `_isDeleted_` 的分支；现在补丁的每个键都要在目标属性里。

3. **`hard_delete_host_in_tx` 的调用点。** 本步的树上非测试调用点 2 个，与设计期相同：
   - `scheduler.mbt:1431`：记录补丁。按上一条，`_isDeleted_` 必须在目标属性里，硬删除来自目标属性列出的 `_isDeleted_`。
   - `scheduler.mbt:1617`：`Property` 目标的值输出，且目标属性就是 `_isDeleted_`。硬删除来自目标本身。
   - 同类而不调用该函数的位置（不阻塞，见下文「记录」第 2 条）：迁移重算 `recompute_executor.mbt:2674` 自带一份「`Property` 目标为 `_isDeleted_` 的值输出」的硬删除，依据同上；迁移重算对 `RecordPatch`（`:2858`）不做任何键检查，直接 `update_in_tx`，不硬删除。

4. **受影响的既有测试。** 恰为 1 个单元：把 `ea8c3ce` 的 `src/runtime/v2_properties_and_routing_test.mbt` 放回修复后的源码上，runtime 包 109 测 1 败，即 `RecordPatch unowned-column rejection, _isDeleted_ hard delete, and Relation Properties`（`old-v2-test-on-fixed-src.txt`）。其余既有测试文件本步未改，`ci.sh` 全部通过。
   - 本步对它的改动三处：`Task` 实体加 `_isDeleted_` 属性；绑定的目标属性与 handle 的 `target_scope` 各加 `_isDeleted_`。没有一处落在断言行。
   - 本角色的第二类裁定（对照 `e225a67` 的原文）：该单元断言两件事与本步相关，(a) 补丁写未声明的列 `title` 被拒、值不变；(b) 补丁含 `_isDeleted_ = true` 时宿主行被硬删除。(a) 未变。(b) 保护的行为在保留的入口上仍被断言：计算声明 `_isDeleted_` 后经补丁硬删除，正是本步留给应用的合法写法；未声明时被拒，由新文件的两个红测试断言。断言不改、覆盖不丢，处置是「留在保留的入口」，夹具改为声明。随写面删除的断言 0。

5. **A1 的修复。读码。**
   - 新的 `task_table_collision`（`ddl.mbt`）把任务表名与实体表、关系的连接表、10 个框架表名（含 PostgreSQL 的 id 序列）与迁移在 SQLite 上重建列时的临时表前缀比较，忽略 ASCII 大小写。
   - 调用位置：`attach`（注册任何东西之前）；钩子 `on_setup`（建任务表之前）；`invalidate_unapplied_tasks`、`handle_async_return`（经 `require_entry_for`）；`cleanup_async_tasks`；迁移的 `migrate`、`setup`、`create_migration_baseline`（`require_distinct_async_task_tables`，在入口处）。
   - 框架表名单的完整性：本角色自己 `git grep -nE 'CREATE (TEMP |TEMPORARY )?(TABLE|VIEW|SEQUENCE|INDEX)'` 加 `^(pub )?let .*(table|sequence)_name` 取全非测试代码，建的对象是实体表、关系表、`_RealDictionary_`、`_DispatchIdempotency_`、`_Outbox_`、`_ScheduledTrigger_`、四个迁移表、`_axiom_id_seq`、任务表与迁移的 `__axiom_shadow_<表>`；没有视图。名单与此一致。

6. **A1 先红后绿。成立。**
   - `escape-proof.sh src/async_computations ea8c3ce 'async task table collision*'`：native、js 都是 5 测 4 败，`red [test-failure]`（失败是断言不符，不是编译错误）；对 `40ff5e7` 都 5/5，`green`。
   - 迁移包：`async_task_table_migration_names_wbtest.mbt` 引用本步新增的符号，在 `ea8c3ce` 上编译不过，所以在另建的工作副本里去掉这一个文件后运行：`ea8c3ce` 上 native、js 都 3 测 2 败，`red [test-failure]`；`40ff5e7` 上 3/3（`escape-a1mig-*.txt`）。
   - 本角色自己的探针（`acc43_probes_test.mbt.txt`，放进根包运行，`probes-*.txt`）：
     - P1：schema 在 `Shd` 上声明异步绑定，任务表名 `Tk`，实体 `Tk` 有 `status` 列、三行。`ea8c3ce` 上 `invalidate_unapplied_tasks(All)` 删 2 行，SQLite 与 PostgreSQL 都只剩 `t2/done`；PostgreSQL 上 `setup` 另报 `Driver(...)`。`40ff5e7` 上 `attach`、`invalidate`、`cleanup` 都报 `InvalidConfiguration`，两库三行都在。大小写变体 `tK` 在 SQLite 上同样被拒、行不动。默认表名的对照两库都通过、删 0 行。
     - P2：从未 `attach` 的引擎对一个有 `Tk` 表的控制器调用 `invalidate`：`ea8c3ce` 上两库各删 2 行；`40ff5e7` 上被拒、行不动。
     - P5：迁移 `setup(install)` 与 `create_migration_baseline` 用任务表名 `Tk` 的 schema：`40ff5e7` 上都被拒，库里没有任何表或索引；`ea8c3ce` 上 `setup(install)` 建出了表。
   - 变体（`mutations43.py`，`mutations-40ff5e7.txt`）：D1 恢复豁免；A1–A5 逐个去掉 `attach`、`on_setup`、`invalidate`、`handle_async_return`、`cleanup` 的检查；A6 区分大小写；A7 不比关系（首次替换写法编译错误，改写后重跑，`mutation-A7-rerun.txt`）；A8 不比框架表；A9 不比临时表前缀；A10 名单少 `_MigrationLock_`；A11、A12 迁移三个入口不查。13 个都至少有一个测试失败。

7. **普查：实体名能否等于框架表名。** P4 用 12 个名字（10 个框架表名、`__axiom_shadow_X`、`_AsyncTask_x`）各建一个实体：`Schema::compile` 全部接受，物理表名就是实体名，SQLite 上 `setup` 全部成功（`ea8c3ce` 与 `40ff5e7` 相同）。所以实体名可以等于框架表名，而 `CREATE TABLE IF NOT EXISTS` 不会报错：先建的一方占有这张表。这是与 A1 同类的撞名（另一对对象：实体表与框架表），本步的要求只是普查并存输出；处置看工作者的登记，见 `acceptance.md`。

8. **不得退化。** 都在 `d9d3633`（`src/` 同 `40ff5e7`）上：
   - `gates.sh`（第 38 圈）与第 42 圈 `gates38-on-4f36b1c.txt` 比：(i)–(iv) 只差暂存路径；`.mbti` 差异恰为本步两行（新增 `task_table_collision`，`attach` 加 `raise AsyncError`）；新增 pub 行 85，缺失 0；反向比对 identical 35、differ 107 不变，new 8 → 12（四个新测试文件）；唯一的 `[exit 1]` 与上一圈相同（已删的七个 `Controller` 方法）。另有一行「rules 1-3 与 1-5 不同的文件数」106 → 107，不在 (i)–(iv) 之内，本角色未复核其口径（`gates38-on-d9d3633.txt`）。
   - `outsider_ts.py` 两个目标 4/4；第 34 圈 `outsider.py` 两个目标 13 例失败 0；`outsider41.py` 两个目标 4/4（A1、A2 照旧编译失败）；`outsider42.py` 两个目标 x 包 4/4、y 包 2/2。
   - `body_cmp.py aefaae5 d9d3633` 与第 42 圈 `body-cmp-4f36b1c.txt` 逐字节相同，末行「methods differing or unknown: 1」。
   - `07-ungated-storage-symbols.sh` 为 0。
   - B (7) 上溯（`trace.sh d9d3633 … ea8c3ce`）：铸造点 358，与第 42 圈相同；按所在函数比只有行号移动；不在人口文件里的公开函数仍只有 `ManagedRuntime::close`、`Controller::build_source_map`。
   - `population.md`、`README.mbt.md` 本步未改（`git diff --name-only`）。

9. **进度量。** `m04-initial.sh`：17 个符号只剩 TR-158 未加闸，`ungated-plumbing` = **1**，本步不改变它。

## 缺陷（本角色独立发现）

**卡片 1：引擎在 `setup` 之后才注册的定义，任务表名不经对照，经生命周期钩子删改同名实体的行。阻塞。**

- **现象。** 引擎先 `attach`（此时没有定义，或只有不撞名的定义）并 `setup`，之后 `register` 一个 `Property` 目标（宿主实体 `Hst`）、任务表名 `Tk`、`orphan_policy = DeleteOnHostDelete` 的定义。删掉一行 `Hst` 时，钩子 `on_mutations_propagated` 调 `detach_host_tasks_on_delete_in_tx`，对 `"Tk"` 执行 `DELETE … WHERE host_record_id = ? AND status IN ('pending','success')` 与 `UPDATE … SET host_record_id = NULL`。实体 `Tk` 有 `host_record_id`、`status` 两列时，它的三行里删掉 2 行（`pending`、`success`）。不经 `attach`、只用公开的 `Controller::register_async_hook` 在 `setup` 之后登记引擎，结果相同。
- **证据。** `probes-40ff5e7.txt` 的 P3：SQLite 的两种登记方式与 PostgreSQL 都是 `[after] Tk rows: 1 ["t2/done"]`；`ea8c3ce` 上相同（`probes-ea8c3ce.txt`）。对照（默认任务表名）报 `no such table`，`Tk` 三行都在。
- **为什么本步的检查拦不住。** 检查放在 `attach`、`on_setup` 与三个公开的引擎函数里。`setup` 之后才注册的定义不再经过 `on_setup`；钩子方法只拿到事务连接与事件，没有对照。工作者的「`attach` 之后注册」测试只覆盖了 `setup` 之前注册的一种时序。
- **根因机制 · 模块。** 手工注册表遗漏 · `src/async_computations`：不变量按入口逐个补检查，漏了钩子这条到达任务表语句的路径；注册时序（`setup` 之后）这一维没有进入检查的覆盖。
- **能否在任务基线上复现。** 能（读码：`detach_host_tasks_on_delete_in_tx` 与 `register` 自基线未改这一部分；`ea8c3ce` 上已运行复现）。
- **逃逸证明。** 本步的红测试与工作者在步提交上运行的验收命令看不到它：新测试没有覆盖 `setup` 之后注册、经钩子到达的组合；`ci.sh` 全绿。逃逸类别 B（用例不足：缺注册时序与登记方式两个维度）。
- **阻塞判断与依据。** 阻塞。派发写明的结果是「同名实体的行不动」，本卡在步提交上给出了同名实体的行被引擎改动的可复现运行；这正是本步要修复的对象（概念 8 第一条）。
- **完成条件（写要成立的，不写实现）。** 引擎对任务表执行的每一条语句，不论定义在 `attach`、`setup` 之前还是之后注册、引擎经 `attach` 还是只经 `register_async_hook` 登记，都不能落在实体、关系或框架表上；两库相同；先交红测试（本卡的 P3 可移作红测试），修复后按「同类一次处理」列出引擎里到达任务表语句的全部路径并说明每条怎样被覆盖。

## 记录（不阻塞）

1. **实体名可以等于框架表名**（上文第 7 条）。同类撞名的另一对对象，本步只要求普查。
2. **迁移重算对 `RecordPatch` 不做键检查**（`recompute_executor.mbt:2858`）：补丁的任何键都经 `update_in_tx` 写入，`_isDeleted_` 作为普通列写入而不硬删除。D-13 (i) 的硬删除在迁移一侧不成立，所以不属本步；补丁写未声明的列是「替计算写入的授权」（D-19）的范围，该函数已在 P1 的输出里（第 22、25 圈），交第 (6) 步。
3. **`setup` 之后注册、默认任务表名的定义**使删除宿主报 `no such table`（P3 的对照）。是失败关闭，不越出，记给第 (8) 步裁定 `register` 一行时参考。
4. **取 driver 的引擎函数**：`find_task`、`complete_task_as_worker` 等取 `&DatabaseDriver` 的引擎函数不经控制器，没有可对照的 schema；它们以应用自己持有的 driver 运行，不在本步。
