# 工作者提案（第 38 圈 A 路，M-05 第 (1a) 步）

- **执行者。** Claude Opus 5.5 high，新起。
- **工作位置。** 本路 worktree，分支 `claude/charming-noyce-71b73c-lane-a`，起点 `76abaa2`。
- **提案的位置。** 按设计契约 1 C 类「工作者提案的位置」写在本文件。本路不写验收记录、`retro.md`、状态头与账本。

**提交。**
- `296daad`：产品代码与新测试（7 个文件，见第 1 条）。
- `687ed0e`：`test-changes.md`、`population-additions.md` 与本目录的脚本和输出。
- `afdc122`：`gates.txt`，以及 `rule5-trial-tests.txt` 文件头的说明。
- `f3c6364`：顾问意见之后的修正：
  - 单元行范围改从 `///|` 分隔行起算；
  - `classify.py` 加包围组后接 `catch` 的诊断；
  - HX-132 的依据栏按主 agent 的第二个回答改写。
  - 类别与计数都不变：`division/units.tsv` 新旧两版除行范围一栏外逐字相同。
- 本文件与 `retro-entry.md` 放在其后单独的最后一个提交里。

## 1. 修改的文件与条目

**产品代码（`296daad`；对 `76abaa2` 只有新增，见 `gates.txt`「commit」一节）**
- `src/internal/test_support/`（`moon.pkg`、`test_support.mbt`、`pkg.generated.mbti`）：抽象类型 `TestCap` 与 `TestCap::mint()`。
- `src/runtime/test_writer.mbt`：
  - 抽象类型 `TestWriter`；
  - `Controller::test_writer(self, _cap : @test_support.TestCap)`；
  - 7 个写方法，与 `Controller` 的直写方法同名同参，方法体各一句，转交给 `self.controller` 上的同名方法。
  - `Controller` 的 7 个直写方法与 `ManagedRuntime` 的 2 个转发暂留，未改。
- `src/runtime/moon.pkg`：在主导入块加入 `internal/test_support`。
- `src/runtime/pkg.generated.mbti`：多 1 行导入与 9 行符号（`gates.txt`「.mbti lines changed」一节）。
- `src/runtime/test_writer_test.mbt`：新增 1 个测试块。

**文档**
- `test-changes.md`：
  - 「第一类」加「M-05 第 (1a) 步：直写单元的划分」一节，列 C1-001–C1-273；
  - 「第二类」加同名一节，列 C2-01–C2-66；
  - 「新增测试文件」加 `src/runtime/test_writer_test.mbt` 一行。
- `population-additions.md`：加 HX-132–HX-139，共 8 行。
  - HX-132 对应取得方法 `Controller::test_writer`，HX-133–HX-139 对应 7 个写方法。位置见各行第 4 栏。
  - B (5)「测试支撑入口的行」一条只点名 7 个写方法。`06-new-pub-lines.sh` 把 `Controller::test_writer` 也报为新增的 `pub` 行，所以它也成了一行。
  - 类型 `TestWriter` 在 `.mbti` 里是抽象的 `type TestWriter`，不以 `pub` 开头，B (5) 的命令不提取它，所以没有成行。
- `population.md`、`evidence/cycle-6/`、`README.mbt.md` 与既有测试文件都未改（`gates.txt` 末节；`git diff --name-only 76abaa2 296daad` 列出的测试文件只有新增的那一个）。

**本目录的脚本与输出**
- 普查：`census.py`，输出在 `census/`。
- 划分：`classify.py`，输出在 `division/`。
- 第 5 条反向替换：`reverse.py`。
- 第 5 条的对照：`rule5-controls.sh`、`trial_rewrite.py`，输出是 `rule5-controls.txt`、`rule5-trial-tests.txt`。
- 门禁：`gates.sh`，输出是 `gates.txt`。
- CI 摘要：`ci.txt`。
- 判别对照：`discrimination.txt`、`discrimination-before-weight-assert.txt`。

## 2. 验证命令与退出码

**CI。** `bash scripts/ci.sh` 在 `296daad` 上运行，退出码 0，墙钟 157 秒，测试数 82 / 843 / 810（`ci.txt`）。相对 82 / 842 / 809：
- native 与 js 各多 1，都是新增的 `src/runtime/test_writer_test.mbt` 的那 1 个测试块；
- wasm-gc 不变，因为 `runtime` 不在 wasm-gc 目标上。

**门禁。** `bash docs/write-surface-closure/evidence/cycle-38/lane-a/gates.sh 296daad <scratch>`，整体退出码 0，每条命令的退出码在 `gates.txt` 里。
- `moon info && moon fmt` 之后 `src/` 与 `README.mbt.md` 无差异。
- 测试支撑边界：
  - (i) `src/internal/test_support` 的 `.mbti` 只有 `type TestCap` 与 `TestCap::mint`；
  - (ii) 取得方法签名里不含 `@test_support.TestCap` 的行数为 0；
  - (iii) 在主导入块导入该包的只有 `src/runtime/moon.pkg`，`runtime` 之外为 0；
  - (iv) 九份非内部 `.mbti` 中，返回 `TestCap`、字段类型、函数类型内、开放 trait 内、`using` 或重导出各为 0；返回 `TestWriter` 的只有取得方法 1 行；`runtime` 之外提到这两个类型的为 0；
  - (v) 7 个方法去掉接收者类型后，与 `Controller` 的 7 行逐字相同；
  - (vi) 8 个函数体的全部行都已列出。
- `mbti_checks.sh` 与 `02-mbti-leak-checks.sh`：`@kernel.Cap` 的五种泄漏形态都为 0，含 `@kernel.Cap` 的行数仍是 65。
- 契约 1 B (5)：`06-new-pub-lines.sh 296daad` 缺失 0；8 个新名字依次对到 HX-132–HX-139。
- 契约 3 B 类第 1–3 条：`05-reverse-compare.sh 296daad` 的结果是相同 93、与基线不同 3、新增 4。与第 36 圈（93 / 3 / 3）相比，只多了新增的 `test_writer_test.mbt`。
- 改用本步的 `reverse.py`（第 1–5 条）对同一批文件还原，与第 1–3 条的结果不同的文件为 0。

**判别对照。** 新测试的三个变体：
- `update_fact` 转发空补丁，失败于第 57 行；
- `delete_relation` 对调两端，失败于第 87 行；
- `create_relation` 丢掉 `properties`，失败于第 74 行。

三个变体在 native 与 js 上都失败，还原后通过（`discrimination.txt`）。第一次运行时，第三个变体在两个目标上都通过了（`discrimination-before-weight-assert.txt`）。之后补了对 `weight` 的断言，第二次运行三个都失败。

## 3. 单元的划分（契约 3「两类的划分」与「四处读法」）

**人口。** 编译器报出 2476 个调用处、107 个文件、339 个单元。接收者 `Controller` 2450 处、`ManagedRuntime` 26 处。native 与 js 报出的调用处相同。
- 在 `e225a67` 上重跑，每个文件的调用处数只在 M-01 改过的两个文件上不同（`census/baseline-crosscheck.txt`）。
- 命令：`python3 -I census.py <git archive 副本> m05|m06 native|js <out>`。

**划分。** 命令：`python3 -I classify.py 296daad census/296daad-m05-native-sites.tsv census/296daad-m06-native-sites.tsv division`，计数在 `division/summary.txt`。
- 第一类 273 个，第二类 66 个。
- 第二类按裁定所在的步分：
  - M-05：44 个，即 46 − 2。46 是 M-05 自己的规则（R1、R2、R4、可执行文档）命中、又不与 M-06 重叠的单元数。减去的 2 个由决定放在 M-04 裁定。这 44 个里含 README 的 6 个单元。
  - M-04：2 个。C2-54 是 D-13 (i) 的单元，在 M-04 第 (5) 步裁定；C2-65 是 R-07 的单元，在 M-04 第 (3) 步裁定（第 6 条的问答）。
  - M-06：20 个。这 20 个单元同时调用 M-06 所删的符号，按四处读法第 2 条在 M-06 整单元裁定，M-05 第 (1b) 步只改写它们对 `Controller` 的调用。其中 6 个也命中 M-05 自己的规则，14 个按 M-05 自己的规则属第一类。
- 规则命中数：R1 12、R2 38（R2a 1、R2b 37、R2c 0）、R3 0、R4 2、README 6。
- 与取数报告的对账（`evidence/process-review-1/m05-m06-census.md` 第 14、15、110、111 行与第 146 行的 README 一行）：
  - 报告是第一类 292、第二类 47，R1 12，R2 38（R2a 1、R2b 37），与本次相同。
  - 本次第一类 = 292 − 14 − 5 = 273。14 是与 M-06 重叠的单元（四处读法第 2 条），5 是报告里属第一类的 README 单元（第 4 条）。
  - 本次第二类 = 47 + 14 + 5 = 66。
- 行范围的取法写在 `test-changes.md` 第一类一节：从 `///|` 分隔行起算，与第二类「M-04 第 (2) 步」一节相同；M-01 的 W2-A–W2-C 从 `fn` 行起算，差一行。
- 自查：
  - 第一类单元中，凡是包住某个调用的括号或花括号后面直接跟 `catch` 的，`classify.py` 都列出来（这超出 R2c 的字面形态，只作诊断，见 `division/summary.txt`）。结果是 1 处：`src/computations/v21_mealy_rsm_and_atomic_init_test.mbt:625`，它的 `catch` 不含断言。含断言的为 0。这一处的读法写在 `test-changes.md` 第一类一节末条。
  - 先做过一次文本窗口检查（同一行及后续 12 行）。除上面这一处之外，它只报出一处 `try`，那是字符串 `"LedgerEntry"` 的子串，不是 `try`。
  - D-11 的两个夹具与 D-14 的单元不在这 339 个单元里（`division/units.tsv` 中这些名字的计数为 0）。

## 4. 契约 3 B 类第 5 条（`ManagedRuntime` 接收者）

**写法。**
- 接收者是 `ManagedRuntime` 时：`<rt>.controller.test_writer(@test_support.TestCap::mint()).<M>(`。
- 接收者是 `Controller` 时：`<ctl>.test_writer(@test_support.TestCap::mint()).<M>(`。
- 反向的第 5 条：只在 `MR_FILES` 里，把 `.controller.test_writer(@test_support.TestCap::mint()).<M>(` 还原成 `.<M>(`。第 5 条在第 4 条之前执行（`reverse.py`）。

**命令与输出。** `bash rule5-controls.sh 296daad census/296daad-m05-native-sites.tsv <scratch>`，输出 `rule5-controls.txt`，退出码 0。
- 存档的输出实际用的是暂存目录里普查的调用处表。它与 `census/296daad-m05-native-sites.tsv` 的第 1–5 栏用 `cmp` 比对，相同。
- 文件名单：编译器报出的 `ManagedRuntime` 接收者所在的 7 个文件（6 个测试文件，加 `README.mbt.md`），与 `reverse.py` 的 `MR_FILES` 相同。
- 前提一：基线上含 `.controller.<直写>(` 的 4 个文件与该名单的交集为 0。
- 前提二：基线的测试与可执行文档里，`.controller.test_writer(`、`.test_writer(`、`test_support` 各 0 次。
- 试改写：把 `README.mbt.md` 之外的 2461 个调用处改成上述写法，在 7 个导入块里加入 `internal/test_support`，再 `moon fmt`。
  - `moon check` 在 native 与 js 上退出码都是 0。
  - 改写后写法出现 2462 次。多出的 1 次是 `test_writer_test.mbt` 本身。其中 `ManagedRuntime` 写法 34 次，在 `ManagedRuntime` 的 24 个调用处之外，另有 10 次是经 `rt.controller` 接收者的 `Controller` 调用。
  - 改写后的全树 `moon test`：native 843/843、js 810/810（`rule5-trial-tests.txt`）。
- 正对照：第 1–5 条还原后，106 个文件与参照（同一批文件在 `296daad` 上按第 1–3 条还原的结果）全部逐字节相同。参照与 `e225a67` 相比是相同 103、与基线不同 2（M-01 的两个文件）、新增 1。
- 反对照：
  - 去掉第 5 条：6 个 `ManagedRuntime` 文件不同；
  - 第 5 条不限文件：基线上含 `.controller.<直写>(` 的 4 个文件不同；
  - 改动 `ManagedRuntime` 写法里的一个实参：该文件不同。
- 试改写只在暂存副本里做，不在本路的提交里。它的输出可作 M-05 第 (1b) 步的参照。

## 5. 进度量

`direct-write-units` 的初值是 339：在 `296daad` 的副本上删除（改名）7 个直写方法与 2 个转发之后，编译器报出的单元数（`division/summary.txt` 第 2 行）。本步不改测试，所以没有第二个值。

## 6. 向主 agent 的提问与回答

- **问**（SendMessage，本圈）：D-13 (i) 的单元与 R-07 的单元都命中 M-05 的 R2b，决定又把它们放在 M-04 的某一步。它们在 `test-changes.md` 里标哪一步裁定？本角色的读法是两个都标 M-04，M-05 的第二类因此是 44 个。
- **答**（主 agent）：确认这个读法，两个单元都标「M-04」。
  - (a) D-13 (i) 的单元照设计第 6 节 M-05 (1b) 的原文，在 M-04 第 (5) 步裁定。
  - (b) R-07 的单元在 M-04 第 (3) 步整单元裁定一次，其中对 `Controller` 直写的断言组也在那一步裁定：加闸的那一组按契约 3 C 类「留在加闸的入口」的两个条件处置，直写的各组按原有的三种处置。判断数计入 M-04 第 (3) 步。M-05 对它只做 (1b) 的同名同参改写，照常进筛选表。
  - 依据是四处读法第 2 项「单元只裁定一次」，(a) 是先例。这项排法按设计第 6 节「步的划分由主 agent 管理」与任务文件 P-22 由主 agent 定，合并时登记为运行期补充结论。
  - 主 agent 要求在 `test-changes.md` 的这两行写明裁定步与出处，并在提案里写出 44 的算式与 20 个重叠单元的去向。这三项见 `test-changes.md` 第二类一节与本文件第 3 条。
- **第二问**（SendMessage，本圈，顾问意见之后）：HX-132 是取得方法 `Controller::test_writer`。B (5)「测试支撑入口的行」只点名 7 个写方法，所以没有给它定类；HX-127（`Controller::storage`，加闸、交出句柄）是另一种归类的先例。问它第 6 栏取什么值。在回答之前，该行照现在的写法。
- **答**（主 agent，本圈）：确认「测试支撑例外」，处置「例外（P-5 (b)）」，不归「本项关闭（加闸）」。理由有两条：
  - 契约 1 B (3) 把 `@kernel.Cap`（加闸）与 `@test_support.TestCap` 分开写，HX-127 带的是 `@kernel.Cap`；
  - 契约 1 C 类「只交出句柄、自身不到达写汇点的行」：交出的 `TestWriter` 剩下的写只有七个写方法，该行随它们同类。
  - 依据栏只写边界事实与命令，「同名同参、方法体只转交」不写进这一行。
  - 这是条文没写到的一行的归类口径，由主 agent 依任务文件 P-22 定，合并时登记为运行期补充结论。
  - 已照此改写 HX-132 的依据栏，出处指向本条。

## 7. 偏离与说明

- **方法体是转交，不是搬入。** D-07 写的是「方法体由原方法原样搬入」，本步的 7 个方法只转交给 `Controller` 上暂留的同名方法。依据是本步的派发「旧方法暂留」：两个方法并存时搬入就是复制。删除旧方法的那一步（设计第 6 节 M-05 (5)）要把方法体搬入，届时 HX-133–HX-139 第 7 栏中关于方法体的一句要随之改写。
- **R-04。** D-07 的 R-04 由 M-05 第 1 步在 `runtime` 包的测试上先跑通。本步没有改写任何测试。第 4 条的全树试改写（方法体是转交）在两个目标上全部通过，可作参考事实，不作 R-04 的退休证据。
- **`ci.txt`。** 完整日志 19 MB，只提交了摘要行；完整日志在本角色的暂存子目录。
- **`rule5-trial-tests.txt`。** 两行退出码是空的：命令在子 shell 里读 `${PIPESTATUS[0]}`，取数有误。结果以测试总数行为准，文件头写明了这一点。
- **合并前核对的事实。** 写本文件时，本路与 B 路相对 `76abaa2` 改动的文件交集为空（`git diff --name-only` 两边取交集）。

## 8. 实际投入

- 派发提交 `76abaa2` 在 21:56。代码步提交 `296daad` 在 22:02，划分与登记提交 `687ed0e` 在 22:17，门禁输出提交 `afdc122` 在其后。
- 本角色的活动跨过一次上下文压缩，墙钟按提交时刻计约 30 分钟，自估实际约 60 分钟（含压缩前的读入与普查）。
- `ci.sh` 跑了 1 次，2 分 37 秒；试改写树上的全量测试跑了 1 次。
- 预计是 30–60 分钟。

## 9. 下一步与请求

- 下一步由验收者定。按设计第 6 节与验收记录的排法，是 M-05 第 (1b) 步。它可以与 M-04 第 (2a) 步首批配对。
- M-05 未完成，不标 `待审`。
- 没有复评或换量的请求。

## 10. 顾问

在本文件与 `retro-entry.md` 写完之后、最后一次提交之前调用一次。意见与处理见 `retro-entry.md`。
