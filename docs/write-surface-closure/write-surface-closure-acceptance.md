# 验收记录：第 38 圈（两路并行，各路合并的时点不同）

本文件由主 agent 在合并时按设计第 6 节「派发的补充」(2) 拼成：下面逐字搬入各路验收者写在本路证据目录的 `acceptance.md`，主 agent 不加判断。
- A 路：M-05 第 (1a) 步，结论「接受」，原文 `evidence/cycle-38/lane-a/acceptance.md`，已合并。
- B 路：M-04 第 (2a0) 步，A 路合并时尚在进行；它的 `acceptance.md` 在该路合并时追加在本文件末尾。
- 第 37 圈复评写的上一版在 `76abaa2` 的本文件。

<!-- lane-a begin -->
# 验收记录 · 第 38 圈 A 路（M-05 第 (1a) 步）

本文件是第 38 圈两路并行中 A 路的验收结论，按设计第 6 节「派发的补充」(2)「各路写哪些文件」写在本路证据目录；合并后由主 agent 原样拼进验收记录。判据取自第 37 圈复评改写的验收记录（`76abaa2` 上的本任务验收记录，下称「上一版记录」）「下一步要达成的结果」A 路一条与「门禁」。工作者提案在同目录 `proposal.md`。

第 38 圈 A 路验收者，Claude Opus 5.5 high（新起）。
- **核验对象。** 本路分支 `claude/charming-noyce-71b73c-lane-a` 的 `aacb31b`，在本角色暂存子目录的干净克隆上核验；`src/` 与 `README.mbt.md` 与步提交 `296daad` 相同（`acceptor/gates-own.txt`「commit」一节）。
  - 本路提交：`296daad`（产品代码与新测试），`687ed0e`、`afdc122`、`f3c6364`（划分、登记、脚本与输出），`aacb31b`（只改本目录的 `proposal.md` 与 `retro-entry.md`）。起点 `76abaa2`。
- **读序（如实记录）。**
  - 进入后第一条命令用了 `git log --oneline -5`，看到了本路五个提交的标题，其中有「division of the 339 direct-write units」「enclosing-catch diagnostic」「HX-132 basis per the main agent's answer」。没有看到内容。本步不是设计契约 1 C 类「独立性的可核对条件」所列的裁定步，记下备查。
  - 然后读任务文件、设计（契约 1 B (3)–(6)、契约 3「两类的划分」「四处读法」B 类第 4、5 条、D-07、第 6 节 M-05）与上一版记录，建判据。
  - 单元人口、R1/R2/M-06 重叠与第 5 条的输入，都由本角色自写的脚本从编译器报错独立取得（`acceptor/census_iter.py`、`units.py`、`classify_own.py`），写出之后才打开工作者的 `division/` 与 `test-changes.md` 的表做比对。
  - `population-additions.md` 的 HX-132 一行，本角色先读到了工作者写的依据栏（含主 agent 的回答），再写下自己的裁定；这一行不算独立于工作者材料的判断，见「不阻塞的记录」第 2 条。
  - `proposal.md` 与 `retro-entry.md` 在以上核验都做完之后才打开。
- **本圈输出**在 `acceptor/`：`02-checks.txt` 是全部命令与结果的索引，其余是脚本与原始输出。

**结论：接受。M-05 仍为 `开放`（本步不标 `待审`）；`next-step` 的 A 路指向 M-05 第 (1b) 步。**
- `TestWriter` 与 `src/internal/test_support` 落地，旧方法暂留；`.mbti` 的差异只有新包的 `TestCap`、`TestCap::mint`，`runtime` 的 1 行导入、取得方法 1 行与 `TestWriter` 的 8 行。
- 单元人口：本角色的编译器普查得 2476 处、339 个单元，与工作者逐处、逐单元相同；划分（第一类 273、第二类 66）与本角色对 R1、R2（字面）与 M-06 重叠的独立判定一致，差别只是 5 个 README 单元，它们按「四处读法」第 4 条归第二类，本角色的脚本没有编入这一条。
- 契约 3 B 类第 5 条：写法、文件名单、两条前提、正对照 1 条与反对照 3 条，用本角色的普查作输入重跑，输出与工作者的逐字相同。
- HX-132–HX-139 已补，契约 1 B (3)(4)(5)(6) 对 `TestCap`、`TestWriter` 成立；模块之外导入 `internal/test_support` 被构建拒绝。
- `ci.sh` 退出码 0，82 / 843 / 810；相对 82 / 842 / 809 的两处 +1 都是新增的 `src/runtime/test_writer_test.mbt`。

**进度量（M-05，按「派发的补充」(2)「圈与状态头」写在本路）：** `direct-write-units(down)` 初值 339，本角色复跑：在 `76abaa2` 的副本上改名 7 个直写方法与 2 个转发后，编译器报出的单元数（`acceptor/own-units.tsv`）。本步不改测试，没有第二个值。状态头的 `progress` 按 `current-milestone`（M-04）由 B 路给出。

**对上一圈预期的核对**（上一版记录「下一圈的预期」）：
1. B 路的预期：不归本路判定，见 B 路的 `acceptance.md`。
2. 「A 路：`test-changes.md` 列出编译器报出的全部单元及其类别与命中条目；B 类第 5 条的正反对照各 1 条已运行；`ci.sh` 退出码 0，测试数相对 82 / 842 / 809 的每处变化都逐个说明」：**命中**。339 行（C1 273、C2 66），每行的类别与调用处数与本角色的普查一致（`acceptor/compare-out.txt` 第 3 节）；第二类每行写了命中条目；第一类一节写明「R1–R4 都不命中…也不调用 M-06 所删的符号」，本角色核对成立；对照见 `acceptor/rule5-own-run.txt`；测试数变化在 `test-changes.md`「新增测试文件」一行说明。
3. 「两路合并前的三项核对通过，合并后一次 `cycle advance`」：本路验收时**无法判断**，它是合并时主 agent 的动作。本路改动的文件：`src/internal/test_support/` 三个、`src/runtime/` 四个、`population-additions.md`、`test-changes.md` 与本目录。

**预计投入**：工作者 30–60 分钟，实际按提交时刻约 30 分钟（21:56–22:25，提案自估约 60 分钟）。验收者 30–50 分钟，实际约 20 分钟（按时刻：干净克隆建于 22:26，第一个验收提交 22:40，最后一个提交约 22:45；本角色跨过一次上下文压缩，压缩前的读入与核验另有耗时，未单独计时；`ci.sh` 在干净克隆上 2 分 45 秒）。

**两路试行的对照量（设计第 7 节 B6，第 38 圈起计）**：本路本步首验接受 1/1，阻塞卡片 0。

## 未闭合缺陷

本圈 A 路没有实现缺陷，也没有阻塞的卡片。

### 已核验并锁定保留的条目

- 第 37 圈及以前锁定的照旧，以上一版记录为准。本步不改 `population.md` 与 `evidence/cycle-6/`。
- **M-05 的单元划分**：`test-changes.md` 第一类「M-05 第 (1a) 步」一节 C1-001–C1-273 与第二类同名一节 C2-01–C2-66，含每行的类别、命中条目、两种行范围与调用处数，以及「裁定在」一栏的去向（M-05 44、M-04 2、M-06 20）。依据：本角色独立的编译器普查与 R1/R2/重叠判定（`acceptor/compare-out.txt` 第 1–4 节）。此后的步只在第二类各单元的裁定步改它们的处置栏，不改划分；验收者在第一类里发现以被关闭写面为被测对象的单元时，按契约 3 照常退回。
- **契约 3 B 类第 5 条的写法与 `reverse.py` 的 `MR_FILES`**：`<rt>.controller.test_writer(@test_support.TestCap::mint()).<M>(`，只在 7 个文件里还原，先于第 4 条执行。
- **`population-additions.md` 的 HX-132–HX-139**：归类「测试支撑例外」，处置「例外（P-5 (b)）」。HX-133–HX-139 第 7 栏中「方法体只转交」一句在第 (5) 步搬入方法体时随之改写（见「下一步要达成的结果」），归类与处置不变。

### 不阻塞的记录

1. **方法体是转交，不是搬入。** D-07 写「方法体由原方法原样搬入，不改逻辑」，本步 7 个方法各一句转交给暂留的同名方法。派发写明「旧方法暂留」，两者并存时搬入就是复制，所以本步取转交不算偏离。第 (5) 步删除旧方法时须把方法体搬入；契约 1 B (5)「测试支撑入口的行」一条写的「方法体只转交」届时对 HX-133–HX-139 不再字面成立，第 (5) 步要把这 7 行第 7 栏的那一句改成搬入后的事实（与被删方法体逐字相同）。
2. **HX-132 的归类出自主 agent 的回答。** 契约 1 B (5)「测试支撑入口的行」只点名 7 个写方法，`Controller::test_writer` 的归类没有条文，工作者问了主 agent，主 agent 依 P-22 答「测试支撑例外」。本角色的裁定与之相同，理由是契约 1 C 类「只交出句柄、自身不到达写汇点的行」：它交出的 `TestWriter` 剩下的写只有 HX-133–HX-139（`.mbti` 中 `TestWriter` 是抽象类型，公开方法只有这 7 个，`src/runtime/pkg.generated.mbti` 第 817–824 行），同属一类；它的签名带 `@test_support.TestCap` 而不是 `@kernel.Cap`，不是加闸。本角色写这一判定之前已读到工作者写的依据栏，所以它不算一份独立判断（见「读序」）。合并时主 agent 按其回答登记运行期补充结论。
3. **R-04 未退休。** 本步没有改写测试。工作者在暂存副本上把 2461 处改成第 (1b) 步的写法，两个目标 `moon check --deny-warn` 都通过（本角色重跑，`acceptor/rule5-own-run.txt`），全树测试也通过（工作者的 `rule5-trial-tests.txt`，本角色未重跑测试）。这是参考事实；R-04 按设计在第 (1b) 步以 `runtime` 包的测试先跑通来判定。
4. **`TestCap::mint` 没有人口行。** 契约 1 B (5) 的取数命令（`evidence/cycle-28/lane-a/06-new-pub-lines.sh`，复评 c30 定为现行规则）只读九份非内部 `.mbti`，内部包的 `pub` 行不在其中；`@kernel.Cap::mint` 在 M-03 也是这样处理的。人口的权威来源本来就是非内部 `.mbti`，本条只是记下一致。
5. **R2 字面读法的一处边界。** 第一类 C1 中 `src/computations/v21_mealy_rsm_and_atomic_init_test.mbt:625` 的调用包在 `Ok(...)` 里，`catch` 接在外层，分支只有 `e => Err(e)`。本角色的脚本对这一处给出「无断言的 `catch`」，与工作者的诊断一致；按字面不命中 R2，与复评 c36「R2 按字面」一致。
6. **工作者 `rule5-trial-tests.txt` 两行退出码为空**（子 shell 取 `PIPESTATUS` 有误），工作者已在文件头写明以总数行为准。不影响本步结论。

## 根因与范围

本圈 A 路没有缺陷，不需要逃逸证明与同类普查。下面是对抗性核对的判据、范围与逐条结果；命令与原始输出索引在 `acceptor/02-checks.txt`。

**判据。**
- 上一版记录「下一步要达成的结果」A 路一条：`src/internal/test_support` 与 `TestWriter`，旧方法暂留；由编译器报错取得全部单元，按契约 3「两类的划分」与「四处读法」划分并写进 `test-changes.md`；契约 3 B 类第 5 条的写法与一正一反对照；`population-additions.md` 补 `TestWriter` 的行。
- 设计 D-07；契约 1 B (3)(4)(5)(6) 与 B (5)「测试支撑入口的行」；契约 3 A 类（测试数）、B 类第 4、5 条、「新增的测试文件单列一节」；上一版记录「门禁」中「不得退化」各条。

**逐条结果。**
1. **`TestWriter` 与测试支撑包。成立。**
   - `src/internal/test_support` 的 `.mbti` 只有抽象 `type TestCap` 与 `TestCap::mint`；`Controller::test_writer(Self, @test_support.TestCap) -> TestWriter`；`TestWriter` 抽象，7 个方法去掉接收者类型后与 `Controller` 的 7 行逐字相同；方法体各一句转交（`gates-own.txt` (i)(ii)(v)(vi)）。`ManagedRuntime` 的两个转发与 `TestWriter` 的同名方法签名也相同（`src/pkg.generated.mbti:230`–`:231`），方法体只转给 `self.controller`。
   - B (6)：主导入块导入该包的只有 `src/runtime/moon.pkg`。B (4)：`TestCap`、`TestWriter` 的泄漏形态各 0，返回 `TestWriter` 的只有取得方法 1 行，`runtime` 之外的 `.mbti` 提到它们 0 次。
   - 模块之外：本角色自写 `outsider_ts.py`，在 native、js 上导入 `internal/test_support` 被构建规划拒绝（「internal visibility rules」），不导入而直接写 `@test_support.TestCap` 在攻击者代码里报 [4037]；只经派发的对照能编译；把能力换成 `panic()` 能通过类型检查，说明拒绝只来自能力（`outsider-ts.txt`）。
   - 新测试的判别力：工作者的三个变体之外，本角色另做一个（`create_facts_batch` 只转交第一行），失败于行数断言，还原后通过（`02-checks.txt` G 节）。
2. **单元人口与划分。成立。**
   - 本角色不读工作者的 `census.py`，自写「改名 + 逐列改回 + 循环 `moon check`」：native、js 各 3 轮，2476 处，与工作者的普查逐处相同；339 个单元，与工作者一一对应（`compare-out.txt` 第 1、2 节）。按接收者：`Controller` 2450、`ManagedRuntime` 26。
   - M-06 重叠：本角色另对 M-06 所删的 11 个方法与 `run_in_storage_transaction` 普查，98 处、31 个单元，与 339 个的交集 20 个，与工作者相同；其中 14 个按 M-05 自己的规则属第一类，与「四处读法」第 2 条的取数报告一致。
   - R1 12、R2 38（含 `assert_guard_blocks` 实参 1 处）：逐单元与工作者相同。README 6 个单元、15 处，与「四处读法」第 4 条一致，全部第二类。R4：D-13 (i) 与 R-07 的单元都另有 R2 命中，类别不受 R4 影响；D-14 的测试块（`v21_bt_hooks_and_atomic_baseline_test.mbt:1211`）不在 339 个之内（该文件在 339 个里的单元只有第 195、647、894 行起的三个，本角色的 `own-units.tsv`）。D-11 的两个夹具（F-10）不在 339 个之内是工作者的取数（`division/units.tsv` 中计数为 0）；本角色只核对了其中 `external_process_test.mbt` 的 `build_render_lifecycle_schema` 不在 `own-units.tsv` 里，另一个夹具没有逐名核对。它们不在人口里，不影响 M-05 的划分。
   - `test-changes.md` 两张表 339 行，类别与调用处数逐行与本角色的结果相同；677 个行范围都落在所列单元上（`compare-out.txt` 第 3、4 节）。
   - 第二类「裁定在」一栏：C2-54 在 M-04 第 (5) 步，依据设计第 6 节 M-05 (1b)「D-13 (i) 点名的单元……第二类裁定仍在 M-04 第 (5) 步」；C2-65 在 M-04 第 (3) 步，依据契约 3 C 类「待裁的单元」与「四处读法」第 2 条「单元只裁定一次」，排法由主 agent 依设计第 6 节「步的划分由主 agent 管理」定。两项与条文不冲突。
   - P-6 兜底：本角色按名字筛读第一类 56 个单元，三个读到调用处，都是播种或触发数据，未发现应退回的（`02-checks.txt` I 节）。
3. **契约 3 B 类第 5 条。成立。** 用本角色的普查作输入重跑 `rule5-controls.sh`，输出除第 1 行外与工作者的逐字相同：文件名单 7 个，与 `MR_FILES` 相同；前提一交集 0；前提二三种写法在基线各 0 次；2461 处试改写在两个目标上编译通过；正对照 106/106 相同；反对照三条（去掉第 5 条 6 个文件不同、第 5 条不限文件 4 个不同、改一个实参 1 个不同）。设计只要求一正一反，多出的两条反对照都能分出错误。
4. **契约 1 B (5) 的行。成立。** `06-new-pub-lines.sh 296daad` 缺失 0，8 个新名字对到 HX-132–HX-139；TR-133–TR-139 正是 `Controller` 的 7 个直写方法（`population.md` 第 596–602 行），各行所引 `.mbti` 行号与 `296daad` 一致。HX-133–HX-139 按 B (5) 不计判断；HX-132 见「不阻塞的记录」第 2 条。
5. **「不得退化」。成立**（本步只新增文件，按风险抽样）：工作者的 `gates.sh` 在干净克隆上重跑，结果行与 `gates.txt` 全部相同（不同的 5 行只是 HEAD 与暂存目录路径，`02-checks.txt` E 节）；`ci.sh` 退出码 0；`moon info && moon fmt` 后无差异；`@kernel.Cap` 65 行、五种泄漏形态 0；`07-ungated-storage-symbols.sh` 为 0；`evidence/cycle-34/outsider.py` 两个目标 13 例失败 0；契约 3 B 类第 1–3 条：相同 93、与基线不同 3、新增 4，按第 1–5 条还原的结果与之没有差别；`population.md` 未改。
6. **工作者的提案。** 读过，与上面各项取数一致。提案第 7 条所列偏离（转交而非搬入、`ci.txt` 只存摘要、试改写测试的退出码行为空）都不改变判据与比较对象。

**没有重跑的：** `regen.sh`、`carry.py` 与 `b23.py`、`evidence/cycle-29/run.sh`、契约 1 A 类第 (5) 段的四份对照、七份探针。本路不改 `population.md`、`evidence/cycle-6/` 与任何既有源文件，这些命令的输入不随本步变化；`ci.sh` 已运行全部测试。

## 下一步要达成的结果

**A 路（改 `src/`）：M-05 第 (1b) 步。** 设计第 6 节 M-05「复评 c36 的建议排法」(1b)。可与 M-04 第 (2a) 步首批配对（设计第 6 节「派发的补充」(2)；配对与先后由主 agent 定）。Opus 5.5 high。

要成立的不变量与完成条件：
1. 除 `README.mbt.md` 之外，339 个单元里对 7 个直写方法与 2 个转发的全部调用都改为同名同参的测试支撑入口，写法照本步锁定的两种（`Controller` 接收者、`ManagedRuntime` 接收者），第一类与第二类都改；断言与其余代码不改。用到的包在 `for "test"` 或 `for "wbtest"` 导入块里导入 `internal/test_support`，主导入块仍只有 `runtime`（B (6)）。
2. 判定：在步提交的 `git archive` 副本上运行本步工作者的 `evidence/cycle-38/lane-a/census.py <副本> m05 native|js <输出>`，两个目标报出的都只剩 `README.mbt.md` 的 15 处、6 个单元。用这条命令作量具，是因为它把库内的调用者（`ManagedRuntime` 的 2 个转发与 `TestWriter` 的 7 个转发）指向改名后的定义；本角色的 `acceptor/census_iter.py` 是在没有 `test_writer.mbt` 的 `76abaa2` 副本上跑的，在 (1b) 的提交上照原样重跑会多报出 `TestWriter` 的 7 处。
3. 契约 3 B 类：用本步的 `reverse.py`（第 1–5 条）还原后 `moon fmt`，自 `e225a67` 起改动的测试文件中，不含第二类单元的与基线逐字节相同（M-01 的两个文件按已有登记）；含第二类单元的，差异只落在 `test-changes.md` 所列第二类单元的行范围内。
4. 筛选表：第二类中 README 之外的 60 个单元，逐个写出其行范围经反向替换后是否与基线逐字节相同（契约 3「由反向替换命令确立」的适用范围），由一条命令给出。
5. R-04：先在 `runtime` 包的测试上跑通；出现必须改调用之外的测试，该测试转第二类逐个裁定，同一原因超过 5 个提请复评。
6. `test-changes.md` 第一类「M-05 第 (1b) 步」一节写文件名单与唯一的记号；新出现的测试文件在「新增测试文件」一节。

**下一圈的预期**（二元可判）：
1. 步提交上 `census.py … m05` 在 native 与 js 上都只报出 `README.mbt.md` 的 15 处、6 个单元；`direct-write-units` 由 339 变为 6。
2. 第 1–5 条还原后，不含第二类单元的已改测试文件与基线逐字节相同；筛选表覆盖 60 个单元。
3. `ci.sh` 退出码 0，测试数 82 / 843 / 810 不变。

**预计投入**：工作者 30–60 分钟（先例：M-03 第 (1)(2) 步各一步、编译器驱动的改写 977 处、601 处），验收者 30–50 分钟。

**此后由第 (5) 步承担、本步记下的完成条件**：删除 7 个直写方法与 2 个转发时，按 D-07 把方法体原样搬入 `TestWriter`，并把 HX-133–HX-139 第 7 栏的「方法体只转交」改成搬入后的事实（「不阻塞的记录」第 1 条）。

## 门禁

- **不得退化**（M-05 各步的提交上；M-04 的各条见上一版记录与 B 路，本路不改它们的输入）：
  - `bash scripts/ci.sh` 退出码 0，测试数 82 / 843 / 810；有变化的须逐个说明；
  - `moon info && moon fmt` 之后工作树无差异；
  - 测试支撑边界：`evidence/cycle-38/lane-a/gates.sh <步提交> <暂存目录>` 的 (i)–(v) 各节与本圈 `acceptor/gates-own.txt` 相同；B (6) 主导入块只有 `runtime`；
  - `python3 -B acceptor/outsider_ts.py <仓库> <步提交> native|js <本角色暂存子目录下的工作目录>` 在两个目标上 4/4 符合预期（工作目录是参数，不含本角色的路径）；
  - `@kernel.Cap` 的五种泄漏形态为 0，`07-ungated-storage-symbols.sh` 为 0，`evidence/cycle-34/outsider.py` 两个目标 13 例失败 0；
  - `06-new-pub-lines.sh` 缺失 0；`population.md` 只经生成器改写；
  - 本步锁定的划分（C1-001–C1-273、C2-01–C2-66）不改。
- **当前应红：**
  - `.mbti` 中仍有 `Controller` 的 7 个直写方法与 `ManagedRuntime` 的 2 个转发（第 (5) 步删除）；
  - `census.py … m05` 报出 339 个单元（第 (1b) 步后应为 6，第 (5) 步后为 0；量具见「下一步要达成的结果」第 2 条）。
- **完成应绿：**
  - 第 (1b) 步：上面「下一圈的预期」三条；
  - M-05 其余各步：照设计第 6 节 M-05 与契约 3 B、C 类、契约 1 B (2)(6)。
<!-- lane-a end -->
