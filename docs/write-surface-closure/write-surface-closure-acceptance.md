# 验收记录

本文件每圈由验收者覆盖写入，保留下面四个常设段落，末尾是工作者提案段。本版由第 5 圈验收者写入（2026-12-21，M-01 第 4 步，M-01 `待审`），结论 `接受`：M-01 `已完成`，R-03 退休，下一步是 M-02 第 1 步。

## 未闭合缺陷

本圈没有实现缺陷，也没有验证缺口。M-01 的全部验收命令与契约在验收者的干净克隆上通过，见「根因与范围」。

M-01 处置的六条台账，当前状态如下：

| 台账 | 格 | 结论 | 状态与去向 |
|---|---|---|---|
| `docs/escaped-defects/2026-12-20-business-transaction-dispatch-isolation.md` | H-3 × {SQLite、PostgreSQL} | 复现 | `open`。写面保留，在 M-06 第 7 步按 P-7 (a) 及其运行期补充结论修复，交 `red [test-failure]` 转 `green` |
| `docs/escaped-defects/2026-12-20-audit-callback-writes-skip-propagation.md` | H-4，4 格 | 复现 | `open`。写面删除，删除型证明，在 M-06 第 2–3 步 |
| `docs/escaped-defects/2026-12-20-atomic-writes-outside-interactions-skip-derived-guard.md` | H-1，8 格 | 复现 | **本圈核实 `closed`**，`fix-commit` 为 `0a81e35`（删除型） |
| `docs/escaped-defects/2026-12-20-atomic-writes-outside-interactions-skip-downstream-propagation.md` | H-2，16 格 | 复现 | **本圈核实 `closed`**，`fix-commit` 为 `0a81e35`（删除型） |
| `docs/escaped-defects/2026-12-20-action-context-atomic-writes-skip-derived-guard.md` | H-1 × `ActionWriteContext`，4 格 | 复现 | `open`。按 P-9 不在本任务修，归第 2 项；OOS-08 |
| `docs/escaped-defects/2026-12-20-action-context-atomic-writes-skip-downstream-propagation.md` | H-2 × `ActionWriteContext`，8 格 | 复现 | `open`。按 P-9 不在本任务修，归第 2 项；OOS-10 |

**已核验并锁定保留的条目**（后续步骤只在修复或删除落地时原地更新 `status`、`fix-commit` 及标为待办的字段）：

- 第 1 圈：H-3 与 H-4 的 6 格结论；`evidence/cycle-1/` 下的两份探针源码与基线输出；两条台账的元数据块与「逐格结论」节。M-06 修复或删除时只原地更新 `status`、`fix-commit` 与标为待办的字段。
- 第 2 圈：H-1 的 12 格结论；`evidence/cycle-2/` 下的两份探针源码、四份基线输出与判别补丁记录；两条台账的元数据块、「逐格结论」节，以及「Escaped defect」节的根因与逃逸证明。
- 第 3、4 圈：H-2 的 24 格结论；`evidence/cycle-3/` 下的三份探针源码、六份基线输出与两份判别记录；两条台账的元数据块、「逐格结论」节（四张表），以及「Escaped defect」节的根因、最近的现有测试与逃逸证明。
- 本圈新增锁定：
  - `test-changes.md` 中「M-01 第 4 步」一节：W2-A、W2-B、W2-C 三个单元、十组断言的处置；
  - 新增测试文件 `src/async_computations/atomic_baseline_dispatch_in_business_transaction_test.mbt`；
  - 两条已关闭台账的元数据块、「类别普查」与「red-first 证明」两节。

**不阻塞的记录：**

1. **A4 的断言判不出「失败的比较设置不留基线」，迁移前后一样。** `test-changes.md` 写 A4 保护「失败的原子写不留基线、不重新武装」。验收者的变异只改一处：让比较设置失败时也记基线。
   - 新文件仍绿；基线上业务事务作用域一侧做同样变异，原测试也仍绿。所以这是继承下来的弱断言，强度没有因迁移降低。
   - 这条性质实际由保留的第 2 段第 853 行（`!miss_upds[0].changed_keys.contains("fence")`）守着，同一变异下它变红（`evidence/cycle-5/acceptance/05-paired-mutations.txt`）。覆盖没有丢失。
   - 只记录，不退回。
2. **工作者留下的三件事，验收者定的去向**（都不违反 M-01 的任何条件）：
   - (a) `BusinessTransactionScope` 的私有状态 `tx_baseline_snapshots` 在 HEAD 上已没有写者。剩下的使用点有三处：
     - 作用域 `update_fact` / `delete_fact` 里的读取与合并（`src/runtime/business_transaction.mbt` 第 834–871、930 行附近）；
     - `with_savepoint` 的 clone / restore（第 628、669 行）；
     - 提交路径上的清空（第 1801、1840 行）。

     **去向：M-06。** M-06 删除作用域的直写方法之后，必须成立的是：运行时不再保留一份只由已删除写面写入的作用域状态，也不再保留只对它操作的代码路径。编译器的报错推不出这一条，所以需要显式核对。
   - (b) `with_savepoint` 的文档注释（第 608–613 行）说会恢复 `tx_baseline_snapshots`、保留「baseline snapshots」。字面仍然成立，但描述的是一份恒为空的状态。**去向：与 (a) 同在 M-06，最迟在 M-07 按 REQ-08**（公开接口文档注释与实际行为一致）。
   - (c) 测试块名「BusinessTransactionScope::with_savepoint … restores tx_baseline_snapshots」（`src/async_computations/v21_bt_hooks_and_atomic_baseline_test.mbt` 第 1211 行）在 B1–B3 之后已不再断言它所说的恢复。块本身不在本步人口内，按清单规则不改。**去向：M-06。** M-06 改写 `run_bt_with_savepoint_suite`（它用作用域直写）时，调用它的测试块名必须描述它实际断言的行为；改名作为登记的改动写进 `test-changes.md`。
   - 本验收记录每圈覆盖，这三条另写进本圈的运行记录，请主 agent 依 P-15 登记为 M-06 的「量反映不了的完成条件」。
3. **术语一条的适用范围（裁定）。** 上一圈「下一步要达成的结果」第 8 条把「台账」列入不得出现任务内编号的文本；同一列表的第 5 条却要求台账指向 OOS-10，P-13 也把评审账本定为跟踪去向。两条只能这样同时成立：
   - 台账条目与本任务目录下的文档，可以以「文档路径 + 编号」的形式引用任务文档里的编号（例如「该任务设计的决定 D-06」「评审账本 OOS-10（路径）」）；
   - `src/` 下的代码、测试名、注释与提交信息不得出现任务内编号。本步检索为 0。
   - `docs(write-surface-closure):` 这类提交标题写的是文档目录名，沿用此前各圈的做法。
   - REQ-11 管的是下游业务词汇；本步新增与改写的全部文本里检索为 0。
4. **契约 3 B 类判据的字面人口多出两个文件（判据的误报，不是本步的失败）。**
   - 契约 3 B 类的人口命令是 `git diff --name-only e225a67..HEAD -- '*_test.mbt' '*_wbtest.mbt' '*.mbt.md'`，在 HEAD 上列出 5 个文件。除本步的两个改动文件与一个新增文件外，还有立项期证据目录里的两个玩具测试文件：`docs/write-surface-closure/evidence/d0/visibility/toy/lib/src/comp/comp_test.mbt` 与 `…/toy/lib/src/root_test.mbt`。
   - 它们不是既有测试（REQ-07 管的对象），不在 `src/` 下，门禁不运行它们，所以本步不因此失败。但按「三节之外的文件即失败、残余 0」的字面，下一次运行 B 类判据（M-03 第 1 步）会把它们报成失败。
   - 在那之前必须成立：该命令的字面输出与 `test-changes.md` 的三节一致。做法二选一：在清单里单列这两个证据文件；或者由有权改契约的角色把人口命令限定到 `src/` 与 `README.mbt.md`。验收者不改契约。
5. **一条前几圈的记录，本圈照旧带下去（第 2 圈记录，仍有效）。** H-1 的两份探针把「被拒绝」判定为错误变体必须是 `DerivedFieldWriteForbidden`；将来对全局键的正确修复可能报另一个类型化错误。`ActionWriteContext` 的 H-1 探针作为第 2 项的红测试时，应把这一判定放宽为「任一类型化拒绝」。台账里没有这一句，所以在这里保留。
6. **R-06 的校准值。** 第二类单元 3 个、断言组 10 个。验收者逐组复裁约 20 分钟，与工作者的约 25 分钟同量级。这个数距 R-06 的复评阈值（150 个单元）很远，单元数的不确定性留给 M-05、M-06 的第 1 步。

## 根因与范围

- **基线与产品差异。**
  - 验收者的干净克隆取自 HEAD `66aaa2d`；`src/` 与删除提交 `0a81e35` 相同。
  - `git diff e225a67 HEAD -- src` 的非测试部分只有两项：
    - 删除 `Controller` 与 `BusinessTransactionScope` 上的四个方法（`controller.mbt` −32 行、`business_transaction.mbt` −69 行）；
    - `src/runtime/pkg.generated.mbti` 删除这四行。
  - 没有新增行。
- **上一圈预期的核对：**
  1. 八份非内部 `.mbti`（另加原型包，共九份）对四个符号的检索为 0；HEAD 上 `bash scripts/ci.sh` 退出码 0。**命中**（`evidence/cycle-5/acceptance/02-ci-summary.txt`：wasm-gc 82、native 840、js 807，失败 0，墙钟 156 秒；运行后工作树无差异）。
  2. `test-changes.md` 的单元集合等于编译器报出的集合，验收者逐单元独立裁定与工作者一致。**命中**，见下面两条。
  3. 两条删除型台账为 `closed`，`fix-commit` 能被 `git` 解析且等于删除提交。**命中**：`git cat-file -t` 为 `commit`，`0a81e35` 是 HEAD 的祖先，且就是改动 `.mbti` 的那个提交。
- **编译器人口（独立派生）。** 在父提交 `b62855c` 的干净克隆上，只删这四个方法，然后运行 `moon check --deny-warn`：
  - native 与 js 退出码都是 1，各 10 处 `[4015]`，位置逐一相同，没有警告；
  - 10 处落在 3 个顶层函数里：`run_atomic_baseline_suite`（基线 647–1077 行）、`run_bt_with_savepoint_suite`（1080–1421 行）、`run_real_dict_interop_on_driver`（717–807 行）；
  - 两个被改文件的 `git diff -U0` 块头，旧行范围全部落在这三个单元内；
  - `src/` 下被改的测试文件只有这两个，另有一个已登记的新增文件（契约 3 B 类命令的字面输出另含两个证据目录里的玩具文件，见「未闭合缺陷」不阻塞的记录 4）；
  - 第一类单元为 0（`01-population-rederived.txt`）。
- **第二类裁定（验收者对照基线原文独立裁定，之后才读工作者的理由）。** 十组全部与工作者一致：
  - **A1、A2、A4、A5 → 迁到交互派发。**
    - 原测试观察的是：业务事务内，原子写之后接更新，第一条更新事件带事务前的基线；原子写迫使盲任务做完整快照，从而重新武装触发器；失败的比较设置不重新武装。
    - 在保留的入口下，这些行为经「业务事务内派发、处理器用 `ActionWriteContext` 按原顺序写」仍可达。
    - 新文件第 232–380 行逐行保留了原断言。闭包里的比较设置返回值断言，改成了派发后对 `cas_results` 的断言；这更严格，还多核对了调用次数。
  - **A3 → 随段迁移的前置组，断言不变。**
  - **B1–B3 → 随写面删除。** 它们观察的是作用域自己的基线表跨保存点的保存与恢复。验收者读码确认了两点：
    - 作用域基线表在 HEAD 上没有写者；
    - `ActionWriteContext` 每次派发新建自己的表（`controller.mbt` 第 3395 行），不与作用域共享。

    所以这一行为在保留的入口下不可达。B1 删除的两行断言（载荷 `balance == 530`、`changed_keys` 含 `balance`）观察的正是被删的外层原子写；B2、B3 保留的断言仍然成立，只是不再观察被删写面。
  - **C1、C2 → 迁到交互派发。** 原测试断言的是运行时一侧的原子写与存储层、`get_global_value` 读的是同一张 `_RealDictionary_` 表；`ActionWriteContext` 的原子写走同一条 `*_in_tx` 路径。返回值断言与读回断言都保留。
- **迁移后断言的判别力（成对变异，运行前写下预测，结果全部命中；`05-paired-mutations.txt`）。** 工作者的对照只落在 A1（第 277 行），验收者另做了三对：
  - 盲任务的原子自增不记基线：HEAD 上新文件红在第 310–315 行（`10 != 12`，A2）；父提交上作用域一侧做同样变异，原测试红在第 1002–1007 行（同一断言）。
  - 只在增量为 1 时不记基线：新文件红在第 376–379 行（`Fired != Pending`，A5）；原测试红在第 1072–1075 行。
  - 比较设置失败时也记基线：见「未闭合缺陷」不阻塞的记录 1。

  三对都是迁移前后同红或同绿，迁移没有丢掉覆盖。
- **新文件的隔离级。** 验收者的探针让三个交互各派发一次，`Controller::dispatch` 都取 `ReadCommitted`（`06-dispatch-isolation.txt`）。依据是 `dispatch_static_isolation`（`controller.mbt` 第 3738 行）：只取计划值与 `max_binding_isolation` 中较高者，与处理器内容无关。所以新文件的业务事务取默认 `ReadCommitted`，没有借 H-3 的缺陷通过。
- **契约 2 全部重跑（`03-probes-baseline-and-head.txt`）。** 七份探针拷入 `b62855c` 的干净克隆，native 与 js 各运行一次：
  - 42 格全部失败，失败都落在目标断言行。H-3 落在第 289 行；H-4 落在第 216 行；H-1 落在第 415、422 行；H-2 落在第 341/349、319/327、360/368 行。
  - 在 HEAD 上，三份含 `Controller` / 作用域格子的探针编译失败，共 12 处 `[4015]`，这是删除型证明的预期形态。
  - 只含 `ActionWriteContext` 格子的两份探针，以及 H-3、H-4 的两份，在 HEAD 上仍然是红的。
- **契约 1 的 B (2) 与 REQ-02。** 四个符号在九份 `.mbti` 中的检索为 0。`.mbti` 差异只有四行删除，没有新增公开符号。仍公开的原子写只剩三类：`ActionWriteContext` 的两个（P-14 (i)）、`ComputationContext` 的三个（M-02 归类）、`ERStorage` 的 10 个（M-03）。最后这个数已与 `src/storage/pkg.generated.mbti` 核对。
- **契约 1 A 类第 (4) 段：模块之外的对照（D-08，`04-out-of-module.txt`）。** 一次性 workspace 由 HEAD 的干净克隆加外部模块 `outsider/app` 组成：
  - 四个方法各写一处调用，`moon check` 在 native 与 js 上都失败，各 4 处 `[4015]`，位置在攻击者文件的第 17、26、39、43 行；
  - 只经 `Controller::dispatch` 写入的对照，在 native 与 js 上都通过；
  - 判别：同一 workspace 换成父提交 `b62855c` 时，攻击代码编译无错并能执行。
- **台账。**
  - 两条关闭条目相对 `b62855c` 的差异只落在五处：元数据块、引言一段、「类别普查」、「red-first 证明」，以及 `ActionWriteContext` H-2 条目第 21 行（改指 OOS-10）。
  - `evidence/cycle-1..4` 无差异。已锁定的逐格结论、根因与逃逸证明都没有改动。
  - 普查表里的事实已逐项核对：storage 包有 10 个 `ERStorage::atomic_*`；OOS-08 在评审账本第 21 行，OOS-10 在第 31 行。
- **其它。**
  - `src/write_model_prototype/` 无差异（REQ-10）。
  - 文档引用：`README.mbt.md`、`AGENTS.md`、`docs/agent-project-profile.md`、`docs/architecture/` 中没有被删四个方法的引用（只在本任务目录的历史文档里出现），这四个符号不给 REQ-08 增加工作。
- **同类与复发。** 本圈没有新的缺陷卡片。两条关闭的台账是同一删除提交关闭的同因条目，下面是检索行（运行记录里也有）。

## 下一步要达成的结果

**所属：** M-02 第 1 步，逐项语义裁定主导，Opus 5.5 high。本步不改 `src/`，验收不建干净环境、不跑测试道。

**要成立的不变量与判定标准：**

1. **人口文档。** 新建 `docs/write-surface-closure/population.md`，在本步提交上从契约 1「人口的权威来源」派生出全部人口行。行的来源分下面七类；每类写明派生命令与原始输出条数，命令从仓库根目录可原样复跑：
   - (i) 写汇点调用点。汇点名单是：`ERStorage` 的写方法（名单从 `src/storage/pkg.generated.mbti` 取并写进文档）、`src/runtime/row_insert.mbt` 的五个助手、`driver` 与 `storage` 两个包之外的 `.execute(`、发出 DML 的 `.query(`。每个调用点归到所在函数（`impl … with` 形式的方法边界要识别，R-05），再追到能从包外到达它的公开符号。`Controller` 的公开方法中到达写汇点的，每个各一行（D-05）。
   - (ii) 签名交出句柄的公开符号、公开字段与开放 trait 方法。句柄指 `ERStorage`、事务连接、driver、可写上下文。来源是 `src/**` 全部非内部包的 `pkg.generated.mbti`（含原型包，0 行也写明）。
   - (iii) F-15 的三份清单在本步提交上重新派生：调度器 handle 的来源、`Cap::mint()` 的非测试调用点、给计算上下文定属主的位置。签名含 `&ComputationHandle` 的 `.mbti` 行，以及 `Scheduler` 的公开方法，逐行登记（D-11）。
   - (iv) `ComputationOutput`、`AsyncComputeOutcome`、`AsyncReturnApplyResult` 的每个变体，各一行（D-13、R-10）。
   - (v) D-12 点名的引擎公开函数（`complete_task_as_worker`、`cleanup_async_tasks`、`invalidate_unapplied_tasks`），以及异步定义自带的任务表名与 id 的使用点。
   - (vi) `ERStorage` 的写方法，作为机械派生的一组登记（D-03）：名单按调用图到达汇点派生，不逐个做语义裁定。
   - (vii) 设计点名、但本步提交上还不存在的符号不编造行：D-12 的四个新增公开符号、`Cap::mint()` 的调用点（`src/internal/kernel` 尚未落地）。文档单列它们，并写明由哪个里程碑引入、在哪次重新派生时补行（设计已定 M-04 第 3 步与 M-07）。
2. **两路对照（R-05）。** 汇点追踪得到的公开符号集，与 (ii) 从 `.mbti` 反向列出的集合做双向差集。差集写进文档，差集中的成员补成行。B (1) 成立：汇点调用点的原始条数等于文档登记的调用点条数。
3. **行的字段。** 每行至少有这些字段：
   - 编号、来源类别、符号或位置（本步提交上的 `文件:行`）；
   - 到达的汇点，或交出的句柄；
   - 归类：REQ-01 的五类之一，或「未归类」；
   - 已归类的行另写依据：「由声明驱动的框架写」写所凭的声明与写集来源；「内核跨包管道」写 P-4 的处置；「范围外」写 OOS 编号。
4. **校准行。** 归类其中 4–6 行，其余标「未归类」。
   - 这几行至少覆盖五类中的三类。
   - 至少一行的「保留」以 D-11 或 D-12 落地为前提，例如 `ComputationContext` 的某个属主校验写方法。这一行必须写明前提，见契约 1「资格化方式」最后一句。
   - 裁定口径是 P-1 的口径 (a) 及 P-3、P-4 的补充结论。写不出声明与写集来源的判未知。
5. **进度量的初值。** 文档给出总行数与「未归类」行数，作为 `unclassified-rows(down)` 的实测初值。初值由下一圈验收者复核后写入状态头。
6. **范围。** `src/` 不改：`git diff --stat 0a81e35 HEAD -- src` 为空。本任务目录下的文档可以以「文档路径 + 编号」引用任务编号；不出现下游业务词汇（REQ-11）。

**完成条件：**
- 第 1–6 条全部成立。
- 检查点提交存在。
- 「工作者提案」列出：各来源类别的派生命令与原始条数、两路差集的条数、总行数与未归类行数、校准行的编号。

**下一圈的预期**（可二元判定）：
1. 验收者在本步提交上逐条重跑 `population.md` 里的派生命令，每条的原始条数都与文档相同；B (1) 的条数相等。
2. 验收者对 4–6 个校准行独立裁定（不看工作者的理由），与工作者的归类全部一致。
3. 人口总行数落在 100–250 之间（设计估算约 145）。超出时，下一次复评据实测修正 M-02 的步数与 `C`。

**预计投入：**
- 工作者 60–120 分钟：七类派生、两路对照、4–6 行裁定。
- 验收者 30–50 分钟：重跑派生命令，独立裁定校准行。

## 门禁

- **不得退化：**
  - M-02 各步不改 `src/`。若改了，该步提交上 `bash scripts/ci.sh` 必须退出码 0，测试数相对 82 / 840 / 807 的每一处变化都对应 `test-changes.md` 的一条。
  - 九份 `.mbti` 对 `Controller::atomic_*`、`BusinessTransactionScope::atomic_*` 的检索保持 0。
- **当前应红**（在 HEAD 及此后的提交上，直到各自的修复落地；用台账里的复跑命令）：
  - H-3 2/2：第 289 行，修复在 M-06 第 7 步；
  - H-4 4/4：第 216 行，随 M-06 删除；
  - `ActionWriteContext` 的 H-1 4/4（第 422 行）与 H-2 4/4（第 319、327 行）：本任务内不修；
  - 含 `Controller` / 作用域格子的三份探针在 HEAD 上编译失败（12 处 `[4015]`），这是删除型证明的预期形态。
- **完成应绿（M-02 第 1 步）：** `population.md` 的每条派生命令在本步提交上可复跑、条数相等；B (1) 条数相等；未知行为 0（未归类的行不算未知，归类后写不出依据的才算）。

## 工作者提案

M-02 第 1 步，工作者（Claude Opus 5.5 high）。M-01 第 4 步的提案见提交 `e6e3945` 中本文件的版本。

**提交**
- `7ce3456`：新增 `population.md` 与 `evidence/cycle-6/`。
- 随后一个文档提交（步提交）：
  - trait 派发种子改由脚本 `derive/trait_seeds.py` 派生，方法名单补上 `after_propagation_before_finalize` 与 `on_erase_subject_with_context`，种子 27 → 28。全量闭包的边不变。
  - 补 (iv) 与 (i)-3 的命令。
  - 一行校准依据补读源码后改写。
  - 在步提交上重跑核对。

**各来源类别的派生命令与原始条数**：命令原文见 `population.md` 第 1 节。`$D` 指 `docs/write-surface-closure/evidence/cycle-6/derive`。

| 类别 | 原始条数 | 成行 |
|---|---|---|
| (vi) storage 包内 `.execute(` / `.query(` | 30 / 53（DML 21 + 16） | DML 所在声明 21 个 → 闭包得 `ERStorage` 写方法 44 个（3.6，SW-001–044）；只到非 DML 的公开方法 7 个（3.7，SN-001–007） |
| (i) S1+S2（编译器，native = js） | 102 | 一并计入下一行 |
| (i) S3 `.execute(` | 113 | 一并计入下一行 |
| (i) S4 `.query(` | 70（DML 8、转发 3、读 59） | 汇点 226 条，所在声明 140 个；trait 派发 66 行 → 53 行 → 种子 28 个；全量种子 153 个；闭包节点 327 个 → 公开符号与 impl 方法 168 行（3.1，TR-001–168；其中 impl 方法 60 行） |
| (ii) `.mbti` 交出句柄 | 101 + `Controller` 字段 2 = 103 | 根门面重导出 19 行并入原行；84 行进对照 |
| (iii) 调度器构造 / 注册调用 / `Cap::mint()` / 定属主 / `&ComputationHandle` / `Scheduler` 公开方法 | 3 / 2 / 0 / 12 / 27 / 8 | 3.3（SC-001–042）；已在 3.1、3.2 的 4 处标在原行 |
| (iv) 三个枚举的变体 | 18 | 3.4（OV-001–018） |
| (v) 异步定义 id 与任务表名使用点 | 29 行，17 组 | 3.5（AD-001–011）；6 组在 3.1 原行 |
| (vii) 本提交上不存在的符号 | 5 个名称，检索均为 0 | 不成行，列在第 4 节 |

**两路差集**
- A（汇点追踪的公开符号）168。
- B（`.mbti` 交出句柄，去重后）84。
- B∩A 1；B\A 83，补成 3.2 的行（HX-001–083）；A\B 167。

**行数**
- 总 373 行，未归类 367 行。
- 跨节符号名与位置的重复检查：0 个重复。同名的只有「定属主位置」类的 12 行，它们位置各不相同。
- 校准 6 行：

  | 行 | 归类 |
  |---|---|
  | TR-135 | 本项关闭 |
  | TR-115 | 交互之内的写 |
  | TR-151 | 由声明驱动的框架写（前提 D-11、D-12） |
  | TR-164 | 由声明驱动的框架写 |
  | HX-059 | 内核跨包管道 |
  | HX-078 | 范围外并已登记（OOS-03） |

**进度量**：`unclassified-rows(down)` 实测初值 367。来源：`population.md` 第 2 节，复跑命令见 `01-rerun-log.txt` 末两段。本步没有运行 `progress` / `state`。

**运行的核对命令与退出码**：`bash docs/write-surface-closure/evidence/cycle-6/01-rerun.sh`，在步提交的树上运行（`src/` 与 `0a81e35` 相同），退出码 0，输出 `01-rerun-log.txt`。
- 37 段命令逐段记录退出码：33 段为 0，4 段为 1。
- 为 1 的 4 段是 `git grep` 无匹配（计数 0）：
  - 注释行检查；
  - 一行两次调用检查；
  - `::(execute|query)\(`；
  - `Cap::mint\(\)`。
- 各中间文件与复跑输出逐行相同：storage 种子与闭包边、S1/S2/S3/S4 调用点、所在声明、trait 派发种子、全量种子与闭包边、交出句柄。
- 名单完备性核对（`trait_seeds.py check`）为 `(none)`。
- `population.md` 与生成脚本的输出逐字节相同。
- 复跑后 `git status` 无新增文件。
- `git diff --stat 0a81e35 HEAD -- src` 为空。
- 九份 `.mbti` 对 `Controller::atomic_*`、`BusinessTransactionScope::atomic_*` 的检索为 0。
- REQ-11：对本步新增与改写的文本做了一次下游业务词检索，词表不写入任务文档。唯一命中是 `derive/sinkprobe.sh` 里编译器 JSON 输出的字段名 `diagnostic`，属通用技术词。

**实际投入**：约 210 分钟（含一次上下文压缩后的续做）。

**提请**：总行数 373 不在预期 3 的 100–250 之内（设计估算约 145）。按预期 3，提请下一次复评据实测修正 M-02 的步数与 `C`。

| 节 | 内容 | 行数 |
|---|---|---|
| 3.1 | 汇点追踪 | 168 |
| 3.2 | 交出句柄差集 | 83 |
| 3.3 | 调度器与属主 | 42 |
| 3.4 | 输出变体 | 18 |
| 3.5 | 异步定义使用点 | 11 |
| 3.6 | 存储写方法 | 44 |
| 3.7 | storage 非 DML | 7 |

供复评对照的实测：
- 闭包只穿过非公开声明、遇到第一个公开符号即停时，终点公开符号 96 个（中间结果，未作为人口）。
- 取字面读法、穿过公开声明继续时为 168 个，本文件取后者。
- 168 行中 impl 方法 60 行，其中 `ComputationHandle` 的实现 42 行。

**向主 agent 的提问**：无。
