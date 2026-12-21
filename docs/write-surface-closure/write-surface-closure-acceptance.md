# 验收记录：第 40 圈（两路并行，各路合并的时点不同）

本文件由主 agent 在合并时按设计第 6 节「派发的补充」(2) 拼成：下面逐字搬入各路验收者写在本路证据目录的 `acceptance.md`，主 agent 不加判断。
- A 路：M-05 第 (5) 步，结论「接受」，原文 `evidence/cycle-40/lane-a/acceptance.md`，已合并。
- B 路：M-04 第 (2a) 步首批，A 路本次合并时验收尚在进行；它的 `acceptance.md` 在该路合并时追加在本文件末尾。
- 此前各路的验收结论：`evidence/cycle-39/lane-a/acceptance.md`（M-05 第 (1b) 步）、`evidence/cycle-38/lane-b/acceptance.md`（M-04 第 (2a0) 步）；上一版的本文件在 `8fa5caf`。

<!-- lane-a begin -->
# 验收记录 · 第 40 圈 A 路（M-05 第 (5) 步）

本文件是第 40 圈 A 路的验收结论，按设计第 6 节「派发的补充」(2)「各路写哪些文件」写在本路证据目录，合并后由主 agent 原样拼进验收记录。判据取自 `aefaae5` 上的验收记录（下称「上一版记录」）A 路一节的「下一步要达成的结果」与「门禁」，以及设计第 6 节 M-05 (5)、D-07、契约 1 B (2)(5)(6)、契约 3 B 类与 C 类、「可执行文档」一条。工作者提案在同目录 `proposal.md`。

第 40 圈 A 路验收者，Claude Opus 5.5 high（新起）。
- **核验对象。** 本路分支 `claude/charming-noyce-71b73c-lane-a` 的 `a23e9fb`，在本角色暂存子目录的干净克隆上核验。`aefaae5..a23e9fb` 中只有步提交 `d9076f6` 改 `src/` 与 `README.mbt.md`；`a23e9fb` 与它的 `src/`、`README.mbt.md` 相同。`aefaae5` 的 `src/`、`README.mbt.md` 与上一步的 `652d219` 相同。
  - 本路提交：`d9076f6`（README、`controller.mbt`、`facade.mbt`、`test_writer.mbt`、两个 `.mbti`），`0de7523`、`6912844`（`population-additions.md`、`test-changes.md`、脚本与输出），`a23e9fb`（只改本目录的 `proposal.md` 与 `retro-entry.md`）。
- **读序（如实记录）。**
  - 进入后第一条命令用了 `git log` 列出本路提交，看到了四个提交的标题（含「seed README examples through interactions」与顾问之后修正的标题列举，其中有「A1 existing coverage」字样）以及改动的文件名。没有看到内容。
  - 然后读任务文件、设计（契约 1、契约 3、第 6 节 M-05 与「派发的补充」）与上一版记录，建判据。
  - 删除、搬移、门禁、README 的范围、探针与判别变体，都由本角色在干净副本上自跑取得。README 六个单元的逐组裁定写在 `acceptor/01-independent-readme-adjudication.md`，在打开 `test-changes.md` 本步新增的 README 一节、`proposal.md`、`retro-entry.md` 与工作者的 README 证据之前，单独提交为 `573fc85`。
  - 在 `573fc85` 之前，本角色还读过工作者改的 `population-additions.md`（HX-132–HX-139 的差异，`popadd-cols.txt`）并运行了 `06-new-pub-lines.sh`。它们是核验对象，不含 README 的处置。
  - 顾问调用之后，本角色补跑了两条探针（P5、P6，`readme-probes2.txt`），并据此修正了本文件的几处陈述。`01` 文件保持提交时的原样，其中需要更正的地方在本文件写明（「根因与范围」第 1 条末）。
- **本圈输出**在 `acceptor/`：`02-checks.txt` 是全部命令与结果的索引（A–N 节），其余是脚本与原始输出。

**结论：接受。M-05 仍为 `开放`（第二类其余 60 个单元未裁定，本步不标 `待审`）；`next-step` 的 A 路指向 M-04 第 (3) 步。**
- 非内部 `.mbti` 只少 `Controller` 的七行与 `ManagedRuntime` 的两行，没有新增行；两个目标 `moon check --deny-warn` 通过（`ci.sh` 第 3 段）；模块之外调用这九个方法在两个目标上各报 9 处 `[4015]`，全在攻击者文件里。
- 七个 `TestWriter` 方法的方法体与 `aefaae5` 上被删的 `Controller` 方法逐字相同，只差接收者类型、`self` 的类型与 `let self = self.controller` 一行（`delete_relation` 另差块尾一个空行）；`controller.mbt` 删去的 468 行正好是这七个方法。
- README 的 6 个单元，本角色分 11 组，全部「迁到交互派发」；按下文的对应关系与工作者的 14 组逐组一致；README 与基线的差异 39 块全部落在 C2-01–C2-06 的行范围内；README 之外的测试文件本步一个未改。
- `ci.sh` 退出码 0，82 / 843 / 810，测试数不变。

**进度量（M-05，按「派发的补充」(2)「圈与状态头」写在本路）：** `direct-write-units(down)`：6 → **0**。本角色取得：九个定义在 `d9076f6` 上都不存在（`body-cmp.txt` 各方法「Controller items at step 0」，`.mbti` 差异），两个目标 `moon check --deny-warn` 通过，即编译器报出的调用为 0（`02-checks.txt` A、B 节）。A 路回到 M-04 第 (3) 步时换回 M-04 的 `ungated-plumbing`：在 `a23e9fb` 上 `m04-initial.sh` 为 3（TR-158、SC-026、SC-031，`m04-ungated-on-d9076f6.txt`）。

**对上一圈预期的核对**（上一版记录 A 路「下一圈的预期」）：
1. 「步提交的非内部 `.mbti` 中 `Controller::create_fact` 等七行与 `ManagedRuntime` 的两行都不存在，两个目标 `moon check --deny-warn` 退出码 0；`direct-write-units` 为 0」：**命中**（A、B 节）。
2. 「README 的 6 个单元在 `test-changes.md` 逐组写出处置；README 之外原有的文件经第 1–5 条还原后与本步起点相同（0 个文件不同）」：**命中**。处置表在 `test-changes.md`「M-05 第 (5) 步：README 六个单元迁到交互派发」；`d9076f6` 相对 `aefaae5` 没有改动 README 之外的任何测试文件，第 39 圈的 `rev_compare.py` 在 `d9076f6` 上报还原结果与参照不同的只有 README（1 / 145）（D 节）。
3. 「`ci.sh` 退出码 0，测试数 82 / 843 / 810，或每处减少都有登记」：**命中**，测试数不变（F 节）。

**预计投入**：工作者 45–90 分钟，实际按提交时刻约 28 分钟（派发 `aefaae5` 23:17:16，修正提交 `6912844` 23:45:22）。验收者 40–60 分钟，实际见本路 `retro-entry.md` 本角色一条。

**两路试行的对照量（设计第 7 节 B6）**：本路本步首验接受 1/1，阻塞卡片 0。

## 未闭合缺陷

本圈 A 路没有实现缺陷，也没有阻塞的卡片。

### 已核验并锁定保留的条目

- 第 39 圈及以前锁定的照旧，以上一版记录为准；M-05 的划分（C1-001–C1-273、C2-01–C2-66）与筛选表（筛 C2-07–筛 C2-66）本步未改（`test-changes.md` 的差异只有新增的两节与「新增测试文件」中 `test_writer_test.mbt` 一行的补注）。
- **C2-01–C2-06（README 六个单元）的处置**：`test-changes.md`「M-05 第 (5) 步：README 六个单元迁到交互派发」一节的逐组处置，全部「迁到交互派发」，C2-01 A1 的断言形式与 C2-06 F2 的期望值 `rec_3` 两处改写有据。依据：本角色在 `573fc85` 提交的独立裁定（11 组）与工作者表中涉及被删符号的 14 组，在下面的对应关系下处置逐组一致：
  - C2-01：a ↔ A1，b ↔ A2，c ↔ A4；
  - C2-02：a ↔ B1 + B2；
  - C2-03：a ↔ C1 + C2–C4；
  - C2-04：a ↔ D1 + D2，b ↔ D3；
  - C2-05：a ↔ E1，b ↔ E2；
  - C2-06：a ↔ F1，b ↔ F2。

  工作者另列了不涉及被删符号的 2 组（A3、D4，未改）与六行「播种交互」（为各组提供写入口）。工作者把本角色的一组拆成两组的地方，是把「播种」与「读到它的断言」分开写，处置相同。A1 一行的已有覆盖引了三处，本角色逐个读过：`src/declaration_taboo_fuzz_test.mbt:4342`–`4368`（C2-23，第二次同键建行返回第一次的 `id` 与载荷）；`src/runtime/controller.mbt:519`（在 `ActionWriteContext::create_fact` 内，调用 `insert_entity_row_in_tx`；`TestWriter::create_fact` 在 `test_writer.mbt:40` 调用同一函数）；`src/storage/v21_cross_dialect_decode_and_batch_test.mbt:526`（在 `run_create_batch_storage_contracts` 内，第 535 行断言批内重复键返回同一 `id`）。
  - **本步的判断数**：按本角色的分组是 11（每单元 1–3 个，均值约 1.8）；按工作者的分组是 14。B4 按第 (6) 步首批的实测重算（设计第 6 节 M-05 (6)），本步的数只作参考。
  - 「迁到交互派发」这一写法的校准批由此通过。
- **HX-132–HX-139 的位置、事实与依据栏**：分类「测试支撑例外」与处置「例外（P-5 (b)）」未改；第 4 栏的 `.mbti` 行与定义行、第 5 栏的汇点调用行由本角色在 `d9076f6` 上逐个核对（`popadd-cols.txt`、H 节）。

### 不阻塞的记录

1. **README 第 7 节正文仍写 `Controller::create_fact`**（`README.mbt.md:1360`，基线 1207）。它在六个单元的行范围之外，本步按契约 3「可执行文档」的判据不能改；属 REQ-08，归 M-07 第 (1) 步（R-08 的文档句子取数）。`src/**` 非测试代码里检索不到被删九个名字的文档引用。`AGENTS.md`、`docs/agent-project-profile.md` 与 `docs/architecture/` 只按 `Controller::create_fact|create_facts_batch` 两个名字检索过，0 个文件；其余七个名字在这些文件里没有检索，留给 M-07 第 (1) 步的取数。
2. **C2-01 A1 不再观察第二次插入的返回值。** 本角色的探针 P5（`readme-probes2.txt`）读到第二次同键派发的 `latest_record("Workspace")` 是 `None`，所以基线的 `ws1.id() == ws2.id()` 无从照写，改为「该 slug 恰 1 行且 id 等于第一次所建」。探针 P1 证明新断言分得出 identity 失效。「收敛的建行返回已有记录」由 `src/declaration_taboo_fuzz_test.mbt` 第 4342–4368 行（C2-23，经 `TestWriter::create_fact`，方法体即被删方法体）断言，本角色读过。另外，`src/pg_identity_concurrency_test.mbt` 经 `dispatch` 写入（6 处 `dispatch`、0 处 `test_writer(`），断言并发同键的两个事务合计只有 1 个 Create 事件。
3. **设计契约 1 B (5)「测试支撑入口的行」一条仍写「方法体只转交」**（设计第 254 行）。D-07 规定删除时方法体原样搬入，本步之后该句与事实不符；本角色按 D-07 用 `body_cmp.py` 核对了搬入（E 节）。设计由独立评审改，本路不写；请主 agent 登记给下一次评审。
4. **`src/runtime/test_writer_test.mbt` 的测试名「forwards all seven writes」** 已不合搬入后的事实。测试本身照旧有判别力（G 节）；改名留给后续触及该文件的步。
5. **B (7) 的铸造点随搬移换了所在函数。** 非测试、非内部代码中 `Cap::mint()` 仍是 358 处，`controller.mbt` 少 11 处、`test_writer.mbt` 多 11 处（`mint-sites.txt`）。上溯到的公开函数由 TR-133–TR-139 换成 HX-133–HX-139，两组行都在人口文件里。B (7) 的上溯命令是 M-04 的检查，在 M-04 第 (8) 步首步重跑时会给出这一变化。
6. **`evidence/cycle-34/outsider.py` 的工作目录写死在另一角色的暂存子目录。** 本角色运行只改这一路径的副本（`outsider34-*.txt` 第 20 行一处差异），13 例照原样运行。

## 根因与范围

本圈 A 路没有缺陷，不需要逃逸证明与同类普查。下面是判据、范围与逐条结果；命令与原始输出索引在 `acceptor/02-checks.txt`。

**判据。** 上一版记录 A 路「下一步要达成的结果」第 1–5 条与「门禁」中「不得退化」各条；设计 D-07、契约 1 B (2)(5)(6)、契约 3 B 类、C 类与「可执行文档」一条、第 6 节 M-05 (5)。

**逐条结果。**
1. **README 六个单元。成立。** 本角色先从基线原文独立裁定 11 组（`01-independent-readme-adjudication.md`，`573fc85`），再与工作者的表比对：处置逐组一致，都是「迁到交互派发」，没有「随写面删除」。两处断言改写：C2-01 A1（见「不阻塞的记录」第 2 条）、C2-06 F2 的期望值 `rec_1` → `rec_3`。后者有据：探针 P4 读到 `_InteractionEvent_` 两行是 `rec_1`、`rec_2`，与 README 第 7 节「一个由全部实体与内部行共用的全局序列」一致；`rec_3` 仍分得出显式 `id` 不消耗序列值。本角色的三条负对照：删 `identity` → C2-01 报 `2 != 1`；删 `CheckConstraint` → C2-01 的 `check_failed` 断言失败；把内联上限提到 100000 → C2-02 的卸载断言失败；原样 7/7（`readme-probes-own.txt`、`p4-detail.txt`）。README 中 `@test_support`、`TestCap`、`@kernel.Cap`、`test_writer` 出现 0 次。README 与基线 `diff -U0` 的 39 块，按锁定表的基线行范围逐块归属，全部落在 C2-01–C2-06 内，范围外 0；314、322 两块在 C2-01 内，即已登记的 M-03 改写（`readme-range-check.txt`）。
   - **对 `01` 文件的补证与更正。** `01` 文件写下时有两句没有运行支撑，顾问调用之后补跑：
     - C2-05 a 组的「事件行不留明文」：P6 在 `CreateStudioOwner` 派发之后读 `_InteractionEvent_` 全部行（1 行），文本列中含 `sk-owner-private` 的为 0（`readme-probes2.txt`）。
     - C2-01 a 组的「交互路径上并发重复插入收敛由 `src/pg_identity_concurrency_test.mbt` 覆盖」：该文件经 `dispatch` 写入，断言两事务合计 1 个 Create 事件，这句成立。
     - 另外，`01` 文件说「已看到的只有提交标题与文件名」，漏了 `population-additions.md` 的差异，补在上面的「读序」里。
2. **删除与 `.mbti`。成立。** `git diff aefaae5 d9076f6` 的 `.mbti` 差异恰为 9 行删除、0 行新增；`controller.mbt`、`facade.mbt` 只有删除（468、23 行）。`ci.sh` 的 `moon check --deny-warn` 在两个目标上通过。另做模块之外的攻击：一个外部模块调用这九个方法，native、js 各报 9 处 `[4015]`（「has no method」），全在攻击者文件（`outsider-g1.txt`）。契约 1 B (2) 对 TR-133–TR-139 与两个转发行成立。`direct-write-units` = 0。
3. **D-07 搬入。成立。** `python3 -I acceptor/body_cmp.py <仓库> aefaae5 d9076f6`：七个方法按「接收者类型、`self` 类型、去掉 `let self = self.controller`」归一后，六个逐字相同，`delete_relation` 只差块尾一个空行（它在 `test_writer.mbt` 是文件最后一项）；`d9076f6` 上 `Controller::<M>` 的定义 0 个（`body-cmp.txt`）。负对照：把搬入后 `create_fact` 的 `derived_guard.check_write(entity_name, data)` 改成空补丁，报出这一行（`body-cmp-neg.txt`）。`population-additions.md` HX-133–HX-139 的第 7 栏改为搬入后的事实，第 6 栏与处置未变，HX-132 只改位置栏（`popadd-cols.txt`）；`06-new-pub-lines.sh d9076f6` 缺失 0，HX-132–HX-139 对上。
4. **契约 3 B 类与 `test_writer_test.mbt`。成立。** `d9076f6` 相对 `aefaae5` 改动的测试与可执行文档只有 `README.mbt.md`；第 39 圈的 `rev_compare.py` 在 `d9076f6` 上：与基线相同 138、不同 3、新增 4，还原结果与参照不同的只有 README（它按第 39 圈的 README 规则把单元内的 37 块报为「范围外」，单元范围由上面第 1 条按 C2-01–C2-06 取得）（`rev-compare-d9076f6.txt`）。本步没有新增测试文件。`test_writer_test.mbt` 照旧通过；本角色在搬入后的方法体上施加三个变体：`update_fact` 写空补丁、`delete_relation` 对调两端、`create_relation` 丢掉属性，native 与 js 上分别失败于第 57、87、74 行，还原后两个目标都通过（`tw-mutations.txt`）。
5. **测试数。成立。** 82 / 843 / 810，与上一步相同，没有减少，无需登记。
6. **「不得退化」。成立**（F–L 节）：`ci.sh` 退出码 0；`moon info && moon fmt` 后无差异；第 38 圈 `gates.sh` 在 `d9076f6` 上：(i) 与第 38 圈 `gates-own.txt` 相同，(ii)(iv) 只差 `.mbti` 行号（七行 `Controller` 删去后上移 5 或 7 行），(iii) 与第 39 圈 `gates38-on-652d219.txt` 除暂存路径外相同（主导入块只有 `runtime`），(v)(vi) 按上一版记录改为第 2、3 条的判据（`gates38-i-iv-vs-c38.txt`）；`outsider_ts.py` 两个目标 4/4；`@kernel.Cap` 65 行、五种泄漏形态 0；`07-ungated-storage-symbols.sh` 0；`outsider.py` 两个目标 13 例失败 0；`population.md` 未改。
7. **R-04。** 搬移之后既有测试只替换了调用、没有改别处（README 之外的测试文件本步一个未改，`ci.sh` 全过）。上一版记录「不阻塞的记录」第 1 条留下的「搬移后」一半由此成立，R-04 的两半都已成立、没有触发分支。R-04 何时改为退休由主 agent 定；本路不写设计与状态头。
8. **工作者的提案。** 在 `573fc85` 之后读。提案的取数与本角色的一致；第 3 节七条偏离不改变判据与比较对象。第 5 条改了 `rev_compare.py` 的 README 规则，本角色没有用改后的脚本，README 的范围由自己的命令取得。

**没有重跑的：** `regen.sh` 与 `population.md` 的派生链、M-01 的探针、契约 1 A 类第 (5)–(8) 段的对照。本步不改 `population.md` 与这些对照的输入；`ci.sh` 已运行全部测试。工作者的 `readme_probes.sh`、`move_compare.py`、`discrimination.sh` 没有运行，本角色用自己的探针、比较与变体代替。

## 下一步要达成的结果

**A 路（改 `src/`）：M-04 第 (3) 步（D-11）。** 设计第 6 节 M-04 (3) 与 D-11 (i)–(iii)；第 7 节两路排程中改 `src/` 一路的下一步。可与 B 路的 M-04 第 (2a)(2b) 步配对（设计第 6 节「派发的补充」(2) 复评 c36 核准的组合「M-04 第 (2a)(2b) 步各批 ∥ M-05 第 (1b)(5) 步、M-04 第 (3)(4) 步」；配对与先后由主 agent 定）。Opus 5.5 high。

要成立的不变量与完成条件：
1. **D-11 (i)**：`Controller::register_computation` 与 `ComputationRegistry::register_handle` 在非内部 `.mbti` 中的签名含 `@kernel.Cap`（契约 1 B (3)）；契约 1 A 类第 (5) 段「直接注册的一条编译失败」在模块之外的对照里成立，报错位置在攻击者代码里。
2. **D-11 (ii)(iii)**：先交红测试，再修。红测试至少含契约 1 A 类第 (5) 段的后四条（工厂自报常量假目标、自报值随调用变化、校验之后改动属性数组、工厂加宽收到的声明目标）与 `with_owner_scope` 的探针；`bash scripts/escape-proof.sh <pkg> <修复前提交> <过滤器>` 给出 `red [test-failure]` 转 `green`，台账在 `docs/escaped-defects/` 有条目（缺陷协议；P-13 的去向）。
3. **夹具与第二类裁定**：D-11 点名的两个 F-10 夹具改为声明它们所写的列，按第二类逐个裁定（契约 3 C 类）；`src/v2_patch_and_rsm_contracts_test.mbt` 的 `run_computation_context_encapsulation_negative_suite`（C2-65）按契约 3「加闸、未删除的符号」一条裁定；按 `test-changes.md` 第 437 行，其中对 `Controller` 直写的断言组也在这一步按第二类的三种处置裁定，判断数计入本步。工作者写处置，验收者对照基线原文独立裁定。
4. **B (7)**：第 (3) 步提交上允许 `src/async_computations/engine.mbt` 的 `attach` 一处临时铸造；上溯命令（M-04 第 (2a0) 步构建）只报出这 1 处（设计第 6 节 M-04 (3)）。
5. 新写的测试经 `TestWriter` 播种（设计第 6 节 M-05 末条）；测试总数的减少按契约 3 A 类登记。

**下一圈的预期**（二元可判）：
1. 步提交上 `evidence/cycle-34/acceptor/m04-initial.sh` 报 `ungated 1`，只剩 TR-158（它按 D-11 (iv) 在 M-04 第 (6) 步处置，设计第 726 行）；SC-026、SC-031 两行带 `@kernel.Cap`。
2. D-11 (ii)(iii) 的红测试在修复前的提交上是 `red [test-failure]`，在步提交上是 `green`（`escape-proof.sh` 的输出），台账有条目。
3. `ci.sh` 退出码 0，测试数在 82 / 843 / 810 上只增不减，或每处减少都有登记。

**预计投入**：工作者 60–120 分钟（加闸与调用点改写、四条以上红测试与修复、两个夹具与一个第二类单元的裁定；先例：M-04 第 (1)(2) 步各约一圈、首验接受），验收者 40–60 分钟（完整门禁、`escape-proof.sh` 复跑、两个夹具与 C2-65 的独立裁定）。

## 门禁

- **不得退化**（M-04、M-05 各步的提交上）：
  - `bash scripts/ci.sh` 退出码 0，测试数 82 / 843 / 810 只增不减，减少的须逐个登记；
  - `moon info && moon fmt` 之后工作树无差异；
  - 测试支撑边界：`evidence/cycle-38/lane-a/gates.sh <步提交> <暂存目录>` 的 (i)(iii) 与本圈 `acceptor/gates38-on-d9076f6.txt` 除暂存路径外相同，(ii)(iv) 除 `.mbti` 行号外相同；`python3 -B evidence/cycle-38/lane-a/acceptor/outsider_ts.py <仓库> <步提交> native|js <工作目录>` 两个目标 4/4；
  - 非内部 `.mbti` 中不再出现 `Controller` 的七个直写方法与 `ManagedRuntime` 的两个转发（本圈 `acceptor/outsider-g1.txt` 的九处调用在模块之外照旧编译失败）；
  - `TestWriter` 七个方法的方法体只随被调用的内核函数的签名变化而变（`python3 -I acceptor/body_cmp.py <仓库> aefaae5 <步提交>` 在 `d9076f6` 上的基准输出是末行「methods differing or unknown: 1」，唯一的差异是 `delete_relation` 块尾一个空行（`body-cmp.txt`）；此外报出的差异须逐条说明）；
  - `@kernel.Cap` 的五种泄漏形态为 0，`evidence/cycle-25/gate/07-ungated-storage-symbols.sh` 为 0，`evidence/cycle-34/outsider.py` 两个目标 13 例失败 0；
  - `06-new-pub-lines.sh` 缺失 0；`population.md` 只经生成器改写；
  - 锁定的划分（C1-001–C1-273、C2-01–C2-66）、筛选表与 C2-01–C2-06 的处置不改；
  - README 只经交互派发写入，不出现 `@test_support`、`TestCap`、`@kernel.Cap`。
- **当前应红：**
  - `.mbti` 中 `Controller::register_computation`、`ComputationRegistry::register_handle`、`ComputationContext::ensure_group_host_by_key` 不带 `@kernel.Cap`（`m04-initial.sh` 报 `ungated 3`）；
  - 契约 1 A 类第 (5) 段的五条中，直接注册一条在模块之外仍编译通过（本圈没有运行，由 `.mbti` 中两个注册入口不带 `@kernel.Cap` 推断）。
- **完成应绿：**
  - M-04 第 (3) 步：上面「下一圈的预期」三条；
  - M-05 其余各步（第 (6) 步起的第二类裁定）：照设计第 6 节 M-05 与契约 3 B、C 类，首批按分支 B4 重算。
<!-- lane-a end -->

<!-- lane-b begin (cycle 40, M-04 step (2a) first batch) -->
## 第 40 圈 · B 路验收 · M-04 第 (2a) 步首批

第 40 圈 B 路验收者，Claude Opus 5.5 high（新起）。按设计第 6 节「派发的补充」(2)，本文件是本路的验收结论，由主 agent 合并后拼进验收记录；本路不写状态头、验收记录、`retro.md` 与账本。
- **核验对象。** 本路分支，提案提交 `P` = `77fb308`，在本角色暂存子目录的干净克隆上核验。
  - 提案提交只改本路 `proposal.md` 与 `retro-entry.md`。
  - 步提交 `25f63cc`、`7e0baf0`、`6bf8fc6`，都只改 `evidence/cycle-40/lane-b/`。起点 `Q` = `8fa5caf`。
  - `src/` 在 `8fa5caf`、`6bf8fc6`、`77fb308` 三处相同。
- **读序（契约 1 C 类「独立性的可核对条件」「验收者的读入步骤」）。**
  - 本角色先在 `6bf8fc6`（`P^`）的源码上写下自己的表，并自己派生 P1 的输入表、自己跑 P1，写成 `acceptor/01-independent.md`，单独提交为 `417b5f5`。之后才打开 `proposal.md`、`retro-entry.md`、`facts.md`、`probes/`、`p1/`、`out/`、`chain/`。
  - 偏离：独立提交之前用过 `git log --oneline -5`（看到四个提交标题）、`git diff --name-only 8fa5caf 6bf8fc6`（只有文件名）与 `git diff --stat 7e20c0a 6bf8fc6 -- src`（只涉及 A 路第 39 圈改的 `src/`），并列过本路目录的文件名。见「不阻塞的记录」第 7 条。
- **本圈输出**在 `evidence/cycle-40/lane-b/acceptor/`：
  - `01-independent.md`：读工作者材料之前的独立表、回测与 P1 比较；
  - `01-stale-*.txt`、`02-c38-vs-acceptor-tables.txt`：门禁与新旧两组表的比较；
  - `03-p1-*.txt`：本角色在自己派生的表上跑的 P1；
  - `04-card1-plain-clone.txt`：卡片 1 补救在普通克隆里的复跑；
  - `05-probes-rerun.txt`：工作者探针的复跑输出；
  - `06-p1-run-rerun.txt`：工作者 `p1/run.sh` 的复跑；
  - `07-worker-vs-acceptor-tables.txt`：工作者的表与本角色的表逐个 `cmp`。

**结论：接受。** M-04 仍为 `开放`。`ungated-plumbing` 为 3：`evidence/cycle-34/acceptor/m04-initial.sh` 在 `6bf8fc6` 上输出 `ungated 3`；本步不改 `src/`，量不变。本步的结果都成立：
1. **六行事实。** 6 个写声明各有一行，写出由调用方或 handle 选定的请求部分及其 `文件:行`，并对照钉住的绑定标出越出。
   - 本角色的独立表与工作者的 `facts.md` 逐行比对：每行的对象、由谁选定与位置一致，差异三处，见「不阻塞的记录」第 1、2、4 条。
   - 越出的标注一致的有 5 行（第 1、2、3、4、6 行）。第 5 行 `set_internal_state` 的事实相同，标注不同，本角色按设计的口径撤回自己的标注（第 1 条）。
   - 工作者另报出一处本角色没有提出的待定问题（N4，第 2 条）；第 3 行的行由谁选定两边写法不同（第 4 条）。
2. **回测。** E1、E4 落在 `ensure_group_host_by_key`，E3 落在 `create_owned_entity`，F-16 落在 `apply_record_patch_in_tx`（豁免）与 `hard_delete_host_in_tx`（落点）。两张表都报出这四项。
   - 工作者在本批提交上重新执行了四项（E1、E3、E4 用第 17 圈探针机械移植，F-16 用新写的 B-F16）。本角色在干净克隆上复跑，输出与提交的相同，只差首行的提交号（`05-probes-rerun.txt`）。
3. **新的越出各有探针。**
   - N1：`ensure_group_host_by_key` 的 `fields` 带内联外键列，建出一条没有绑定的关系的连接。
   - N2：迁移路径 `apply_migration_computation_output_in_tx` 应用 `RecordPatch` 时不核对补丁的键，把目标之外的列 `note` 写进两行；同一输出在运行期被调度器拒绝。
   - N3：内部状态键的命名空间取 handle 自带的 id，工厂一路由工厂选定。N3b：工厂取另一条已声明绑定的 id 时，`setup` 以 `DuplicateComputation` 拒绝。
   - 本角色的独立表在读码时也报出了 N2 的越出（`01-independent.md` 第 6 行），N1 的内联外键在第 1 行里一并写出。三条探针都在本批的 `src/` 上执行过，本角色复跑结果相同。
   - 本角色读过 `probes/probes.mbt.txt` 中 N1、N2、N3/N3b、N4、B-F16 各段的源码，每条都经由所称的声明与设置到达：N1 是 `Property(PHost.tag)` 上的 `Custom`，不带 `auto_create_host`，`fields` 带关系端 `w`；N3 经 `register_custom_computation_binding_factory` 由工厂以 `build_computation_handle_from_binding` 建出另一 id 的 `Average`；N4 由 `Entity(Der)` 属主调 `create_owned_entity`；B-F16 是 `Property(FHost.note)` 上的 `Custom` 返回只含 `_isDeleted_` 的 `RecordPatch`。
4. **P1 试跑。**
   - 输入表：本角色在 `6bf8fc6` 上独立派生的 28 张表、视图与 P1 输出，与工作者在 `out/chain-step/` 提交的逐字节相同（`07-worker-vs-acceptor-tables.txt`）。`stale_check.py` 三次退出码 0。
   - 排除表：两边都判定 6 个声明都是替计算写入，排除表为空。
   - 比较：P1 报出 5 个，事实表标出越出的有 5 个（工作者口径）或 6 个（本角色原口径），两种口径下都不相等。原因两边写的相同：E3 在停止点 `create_owned_entity` 里，守卫只比实体名，P1 遇到守卫即停。工作者另写了第 5 行与 (d) 两处差异的原因，都成立。
   - 工作者的 `p1/run.sh` 在本角色的检出上复跑，除提交号外与提交的相同；`p1x.py` 不带选项时与 `p1.py` 逐字节相同，排除的两种对照都按预期（`06-p1-run-rerun.txt`）。
5. **B1。** 首批 6 个判断（6 行，没有孪生）。(2a) 剩余 39 行：第 8 步清单 44 个减本批 6 个，加不在清单里的 TR-145；⌈39 ÷ 20⌉ = 2 步。(2b) 14 行，⌈14 ÷ 20⌉ = 1 步。两边独立算得相同。剩余合计 3 步，设计第 7 节的估算是 4 步，落在区间之内，不提请复评。
6. **卡片 1 的补救。** 本批运行了 `chain.sh`，所以这一条是本批的完成条件。本角色在普通克隆里复跑 `run-chain.sh`，结果如下（`04-card1-plain-clone.txt`）：
   - `git-common-dir` 打印为相对的 `.git`，正是卡片 1 的触发条件。
   - 读历史提交的段：`exit=128` 0 段，`invalid object name|bad revision|bad object|fatal:` 0 行。
   - `0a81e35` 上 26 张表 `identical`，`DIFFERS` 0；`population.md`、视图与 P1 输出的 `cmp` 都通过。
   - 162 段的逐段退出码与第 38 圈验收者手工改绝对路径后的结果相同。
   - 本批树上的 `rerun.log` 与本角色在 worktree 里的运行去掉提交号后逐字相同。

`population.md`、`population-additions.md`、`test-changes.md`、`evidence/cycle-6/`、`src/` 都未改。

**对上一圈预期的核对**（第 38 圈 B 路验收结论「下一圈 B 路的预期」）：
1. 「首批提交上 `stale_check.py` 对两张输入表三次退出码 0，或过期、已重新派生后再查为 0」：**命中**。第 38 圈的旧表在本批提交上 0 过期，重新派生的表也是 0（`acceptor/01-stale-at-Pparent.txt`）。另见「不阻塞的记录」第 6 条：旧表不过期，但缺 7 条新边。
2. 「首批事实表报出 E1、E3、E4 与 F-16 中落在这 6 个声明上的越出，验收者的独立表与之逐行一致」：**命中**。四项的落点两边逐行相同；六行的对象、由谁选定与位置逐行一致。两表在第 5 行的标注（`417b5f5` 可查）、N4 与第 3 行的写法上有差异，都不涉及这四项，见「不阻塞的记录」第 1、2、4 条。
3. 「P1 试跑的报出集合与首批事实表标出的越出相等；不相等时原因已写出」：**命中（不相等，原因已写出）**，见结论第 4 条。

**预计投入**：工作者 40–70 分钟，实际约 22 分钟（派发提交 23:38 到提案提交 00:00，按提交时间戳）。验收者 40–60 分钟，实际约 25 分钟（约 00:01 起，到 00:26 前后的最后一次提交）。
- 链在 worktree 里一次 2 分 51 秒，在普通克隆里两棵树一次 7 分 34 秒。

## 未闭合缺陷

本圈没有阻塞的缺陷，没有缺陷卡片。本步不改产品代码；交付的事实表、探针与脚本在干净克隆上都复现了。

### 已核验并锁定保留的条目

- 第 39 圈及以前锁定的照旧。本步不是裁定步，没有新锁定的人口行。
- 本批 6 行事实按本步的用途核验通过。它们是 M-04 第 (3)–(6) 步的设计输入，按设计第 6 节「事实表的用途」，不作为 M-04 末裁定的已锁定依据。
- 卡片 1（第 38 圈）关闭：补救在普通克隆里成立（结论第 6 条）。

### 不阻塞的记录

1. **第 5 行 `set_internal_state` 的标注。**
   - 本角色的独立表把它标为「越出（种类是内部状态）」，理由是所写的键不是绑定目标，也不由钉住的绑定求出。工作者写的是「不在 D-19 的四种请求里」，加闸与否由「由谁选定」一栏机械得出。
   - 设计 D-19「内部状态键、定时器与围栏」一条明写这类对象「不在上面的四种请求里」，按「由谁选定」一栏得出处置，所以工作者的写法是设计的口径。本角色撤回自己的标注，事实两边相同：键由内建 handle 的代码选定，其中的 id 在工厂一路由工厂选定（N3）。本提交上它已带能力参数。
   - 本角色独立表里「同前缀下可以写到别的计算的内部状态」一句，被 N3b 否定了它的一条路：取另一条已声明绑定的 id 时，`setup` 拒绝。本角色没有别的执行证据，这句撤回。
2. **N4 的口径待定（工作者在 `facts.md` 第 4 节 (b) 提出）。** `Entity(Der)` 与 `Property(Der.score)` 两条绑定同时存在时 `Schema::compile` 接受；实体属主建行时写入了另一条绑定的目标列 `score`（`05-probes-rerun.txt`）。
   - 本角色的独立表把本实体的列都算在 `Entity` 目标之内，没有提出这个问题。设计没有规定 `Entity` 目标的允许集是否排除本实体上由另一条绑定声明的列。
   - 它决定 D-19 允许集的求法（R-11），是第 (6) 步的输入；第 (2a) 余批里的 `update_owned_entity`、`upsert_owned_entity_by_key` 同样会遇到。事实表可以照本批的写法标「待定」，不阻塞余批。
   - **请主 agent 在派发第 (6) 步之前定下并登记**（任务文件「对话边界」：属新决定的登记为 `D-n`；若认为它改变 D-19 或 D-04 的已有口径，先起独立评审）。
3. **规则放在哪里（`facts.md` 第 4 节 (d)）。** F-16 的成因在 `apply_record_patch_in_tx` 的豁免，落点在 `hard_delete_host_in_tx`，后者另有 `Value` 一路的合法调用。这是第 (6) 步「单一权威」的放置问题，属实现设计，记为输入，不需要决定。
4. **第 3 行的行由谁选定。** 工作者写 `host_id` 由调度器给出。初始化一路是调度器遍历的行；传播一路经 `resolve_target_hosts` 取自 handle 的 `resolve_target_ids`（`src/runtime/scheduler.mbt:1304`–`:1323`、`:2151`、`:2334`）。行不在 D-19 的四种请求里，属性目标覆盖该记录的全部行，不改变越出的判断。
5. **第 4 行关系分支按端点对删除。** `hard_delete_host_in_tx` 对关系调 `delete_relation_in_tx(source, target)`，按端点对而不是按 `rid` 删除（`src/storage/er_storage.mbt:4549`–`:4596`，对称关系两个方向）。连接表若允许同一对端点有多条连接，就会多删。本角色没有核实连接表的唯一约束，也没有运行，只作记录，供第 (6) 步与 M-04 末裁定参考。
6. **旧表不过期，但不完整。** 第 38 圈在 `7e20c0a` 上派生的表，在本批提交上 `stale_check.py` 三次都是 0 过期，但 `all-edges2.tsv` 少 7 条边：A 路第 39 圈新加的 `src/runtime/test_writer.mbt` 里 `TestWriter` 的七个方法（`02-c38-vs-acceptor-tables.txt`）。
   - 门禁只核对已记录的行，看不出漏了新增的边，设计对此已有说明（D-19「门禁只查声明的行」）。这 7 条边不在计算入口之下，不影响本批的 P1。
   - 所以门禁通过不能代替重新派生。设计 D-19 已要求「P1 每次运行前，先在它要报告的提交上重新派生这两张表」；上一圈预期第 1 条的「或者」读法更宽，下一圈的预期改按设计的原句写。
7. **本角色的读序偏离。** 独立提交之前运行过：
   - `git log --oneline -5`，看到四个提交标题（步编号、「行见 `evidence/cycle-40/lane-b/`」、「chain copy with the card-1 fix and its runner」、提案提交的标题）；
   - `git diff --name-only 8fa5caf 6bf8fc6`，只看到文件名；
   - `git diff --stat 7e20c0a 6bf8fc6 -- src`，只涉及 A 路第 39 圈改的 `src/`；
   - 并列过本路目录的文件名。

   这些输出里没有人口编号，也没有任何一行的对象、由谁选定或越出的内容；独立表只读 `P^` 的源码，提交号写在 `01-independent.md` 开头。「结构条件」两条按字面都成立：提案提交只改两个文件；独立裁定只读 `P^` 并写明提交号。偏离的是「读入步骤」第 1 步对取数命令的限制。

   本角色的读法是它不计入判断上限 20 的回退条件 (iii)，先例是复评对第 36 圈读序偏离的裁定（`retro.md`：「评审裁定第 36 圈的偏离不计入」），计数仍为 1。这是本角色对自己的偏离作的裁定，而 (iii) 再计一次即全体退回 12，所以**请下一次复评核对**（与第 36 圈的处理相同）。
8. **工作者在内部状态键来源里列的 `scoped_sequence.mbt:1817`。** 该行是 `seq_counter_key`，在 `:2110` 用于 `atomic_compare_and_set_internal_state`（`:2150`），不经 `set_internal_state`。它是内部状态键的来源之一，但属于下一批 `atomic_*_internal_state` 那几行，不改变第 5 行的结论。
9. **N3 的一条读码推断。** 工作者写内建 handle 拼键用自己的字段、不读调度器的 `id()`（`src/computations/average.mbt:305`），所以 D-11 (ii) 钉住 `id()` 不改变这个键。本角色核对过该行，推断成立，未执行。它是第 (3)(6) 步的输入：钉住 `id()` 不足以使内部状态键由绑定求出。

## 根因与范围

本圈没有阻塞的缺陷。下面是对抗性核对的范围与结果。

**判据**：
- 第 38 圈 B 路验收结论「下一步要达成的结果」与三条预期；
- 设计 D-04「所写对象与写集」、D-11 (ii)(iv)、D-13 (i)(iv)、D-19（含「内部状态键、定时器与围栏」与 P1 的排除表）；
- 契约 1 C 类「独立性的可核对条件」「验收者的读入步骤」「内容条件的补充」；
- 第 6 节 M-02 一段「M-04 第 (2a) 步」、复评 c23 的三处修改、复评 c36 的四点补充，「预登记的分支」B1，「判断上限 20」的回退条件。

**逐项结果**：
1. **独立表与工作者的表。成立**，逐行比对见结论第 1 条。工作者引用的 `文件:行` 本角色抽查了 14 处，都指向所述内容。
2. **回测。成立**（结论第 2 条）。
3. **新越出的探针。成立**（结论第 3 条）。探针在仓库外的副本里加测试文件运行，不改 `src/`，各有对照：N1 不给外键时 0 条连接，N2 运行期被拒，N3 声明的同种计算以绑定 id 为键，B-F16 未武装时行数 1。
4. **P1 试跑与排除表。成立**（结论第 4 条）。`p1x.py` 的 `--exclude` 只接受在并集里恰好报出一次的声明，停止点与路径形式都被拒，排除的判别力有对照。
5. **B1。成立**（结论第 5 条），结果在第 7 节区间之内。
6. **卡片 1 的补救。成立**（结论第 6 条）。
7. **内容条件与结构条件（工作者一侧）。成立，有两处待复评看的边界。**
   - 判断是本角色在独立提交之后通读两份文件作出的，不是用关键词判的；`grep` 的人口编号 0 行只作辅助。
   - 步提交的标题只写步编号、批次与「行见」；第一个步提交的标题写脚本的用途，不涉及任何一行。提案提交只改两个文件。
   - 两处不带编号、但能指认行的文字：`proposal.md` 第 4 节「待设计回答的两点」（N4 与 F-16 的规则放在哪里），`retro-entry.md` 里「N4 是否算越出」一句。本角色读的时点在独立提交之后，不影响本圈的独立性。本角色的读法是：它们是交主 agent 的设计问题，写的是问题而非某行的裁定结果，所以不算偏离内容条件。这一读法交下一次复评一并看。
8. **判断上限 20 的回退条件。**
   - (i) 本批 6 个判断，未按超过 12 送验收，不触发。
   - (ii) 本步首验接受、阻塞卡片 0，不使累计量变差，不触发。
   - (iii) 计数仍为 1，是本角色的读法，交复评核对（「不阻塞的记录」第 7 条）。
   - 第 5 行的标注差异不触发回退：M-02 一段「任一步出现裁定不一致，回到 12」已被「判断上限 20」一段的回退条件取代；而且本步是事实步，不是裁定步。
9. **范围。成立。** 本路只写 `evidence/cycle-40/lane-b/`；不改 `src/`，按「验收的范围」不建测试道、不运行 `ci.sh`。

**没有重跑的**：`ci.sh` 与测试道（本步不改 `src/`）；`regen.sh`（`population.md` 与 `evidence/cycle-6/` 都未改）。

## 下一步要达成的结果

**B 路的下一步：M-04 第 (2a) 步第二批**，非校准批（同一写法的校准批已在本圈接受）。可以与另一里程碑的步配对，不与第 (6) 步并行（设计第 6 节「派发的补充」(2)）。Opus 5.5 high。

- **输入与范围。** 第 (2a) 步剩余 39 行，按 B1 分两批，每批不超过 20 个判断、30 行。建议的分法（主 agent 可按「步的划分由主 agent 管理」另排）：
  - **第二批，19 行**：P1 并集里除本批之外的 11 个停止点（`ComputationContext` 的 `*_owned_*` 写方法与 `set_owned_global_value`）；7 个非迁移的报出（`lock_internal_state`、`atomic_compare_and_set_internal_state`、`atomic_increment_internal_state`、`advance_external_process_fence`、`ensure_entity_row_by_key_in_tx`、`apply_computation_output`、`mark_task_status_in_tx`）；加 TR-145 `schedule_timer`。这一批含 D-19「内部状态键、定时器与围栏」点名的 TR-145、TR-146、TR-148、TR-149、TR-163，先做，因为它们的「由谁选定」一栏决定第 (6) 步加闸的名单。
  - **第三批，20 行**：`src/migration` 的其余 20 个报出。这一批是排除表的主要输入，每个排除的声明按 D-19「排除表」一条写明写的对象（表、行、列）、对象由谁选定、属于哪一行人口的写或为什么不属于任何一行。
  - 行的名单以 P1 在该批提交上的输出为准。
- **判定标准。**
  - 每行写出由调用方或 handle 选定的请求部分及 `文件:行`，对照钉住的绑定标出越出；不是替计算写入的，写明对象、由谁选定与所属的人口行。
  - TR-145、TR-146、TR-148、TR-149、TR-163 各写出所写的对象与「由谁选定」，这一栏要能机械得出 D-19 的加闸或保持公开。
  - 停止点各行写出守卫实际核对了哪些请求部分、没有核对哪些（本批第 2 行与 N4 的情形：守卫只比实体名）。N4 一类口径未定的，照本批标「待定」并写出事实。
  - 新的越出各有一条在该批提交上执行过的探针，输出在证据目录，带对照。
  - 验收者先在单独的提交里写下自己的表（契约 1 C 类「独立性的可核对条件」与「验收者的读入步骤」）。
- **P1。** 该批若运行 P1，先在该批提交上重新派生两张输入表，再过 `stale_check.py`（「不阻塞的记录」第 6 条）。在普通克隆里运行用本路的 `chain/chain.sh`（卡片 1 已补）。
- **完成条件。** 本批各行的事实交出；判断数按第 6 节的计法写出，孪生行由验收者逐对核对。
- **交给主 agent 的事项（不是工作者的完成条件）**：N4 的口径在派发第 (6) 步之前定下并登记（「不阻塞的记录」第 2 条）。
- **从第 38 圈 B 路结论带过来、仍然有效的事项**（已登记在账本 N-52 (1)(3)(4)(5)，主 agent 的处置是排到 M-04 末与 M-07 第 (2) 步时写进该步的派发记录；N-52 (2) 即卡片 1，本圈关闭）：
  - M-04 末与 M-07 第 (2) 步的比对用 `evidence/cycle-38/lane-b/carry/carry.py`，不用 `evidence/cycle-29/carry.py`；
  - 新行与 `population-additions.md` 按符号对，不按编号；
  - 生成器报出的 `#position-not-carried … (line-gone)` 逐条人工对到新位置，第 (3)–(6) 步加闸改行之后会变多；
  - B (7) 上溯报出的两个不在人口里的公开函数 `ManagedRuntime::close`、`Controller::build_source_map`，在 M-04 末的裁定步按契约 1 B (5) 补行。

**下一圈 B 路的预期**（二元可判）：
1. 第二批的事实表覆盖上面列出的 19 行（或主 agent 另排的批次名单），每行有请求部分、由谁选定与 `文件:行`；验收者的独立表与之在越出标注上逐行一致（标「待定」的行按事实一致计）。
2. TR-145、TR-146、TR-148、TR-149、TR-163 的「由谁选定」一栏，工作者与验收者的结论相同，由它得出的加闸名单两边相同。

**预计投入**：工作者 30–60 分钟，验收者 40–60 分钟（含独立写表；19 行约为本批的三倍）。

## 门禁

- **不得退化**（本路各步的提交上）：
  - 只读一路的 `git diff --name-only <起点>..<分支>` 不含 `src/`；
  - `evidence/cycle-6/derive/` 不就地改；
  - `population.md` 只经生成器改写（`regen.sh <提交> <目录>` 逐字节相同，`disposition.py check` 违反 0），裁定批改它时适用；
  - P1 运行之前，两张输入表在运行的提交上重新派生并过 `stale_check.py`（三次退出码 0）；
  - `chain.sh 0a81e35` 的正对照：26 张表、`population.md`、P1 输出与 `rerun.log` 逐字节相同；在普通克隆里用 `evidence/cycle-40/lane-b/chain/chain.sh`，读历史提交的段 `exit=128` 0 段；
  - B (7) 命令在对照副本上报出 `b7_control_forward`、`b7_control_via_helper`，不报 `b7_control_gated`；
  - `evidence/cycle-38/lane-b/carry/run.sh` 的 12 行对照 `unresolved-*` 为 0；
  - 本批的探针 `evidence/cycle-40/lane-b/probes/run.sh` 在 `src/` 未改的提交上输出不变（N1、N2、N3、N3b、N4、B-F16 与移植的 E1、E3、E4）。
- **当前应红**：`m04-initial.sh` 报出的 3 个符号不带 `@kernel.Cap`。
- **完成应绿**：
  - M-04 其余各步到 M-07，照设计第 6 节；
  - 第 (6) 步：P2 对第 (2a) 步事实表列出的每一种请求各有一条红测试与一条正对照，含本批的 N1、N2 两种：
    - N1（宿主建行时的内联外键列）由 D-11 (iv) 收；
    - N2（迁移路径应用 `RecordPatch` 的列）不在 D-13 (i)(iv) 点名的范围内，由 D-19 在第 (6) 步收；
    - 两者修时按 escaped-defect 协议红先，并在 `docs/escaped-defects/` 登记；
  - M-07 第 (2) 步若要在改过的树上完整生成 `population.md` 或运行 `disposition.py check`（`01-rerun.sh` 第 39、154 段），由该步补上手段（已登记为 N-52 (1)）。
<!-- lane-b end -->

<!-- lane-b begin (cycle 41, M-04 step (2a) second batch) -->
## 第 41 圈 · B 路验收 · M-04 第 (2a) 步第二批

第 41 圈 B 路验收者，Claude Opus 5.5 high，新起。按设计第 6 节「派发的补充」(2)，本文件是本路的验收结论，由主 agent 合并后拼进验收记录。本路不写状态头、验收记录、`retro.md` 与账本。

**核验对象。** 本路分支，在本角色暂存子目录的普通克隆上核验。
- 提案提交 `P` = `b767073`，只改本路 `proposal.md` 与 `retro-entry.md`。
- 起点 `Q` = `5031a92`。
- 步提交 `f7cf945`、`dc19472`，都只改 `evidence/cycle-41/lane-b/`。
- `src/` 在 `5031a92`、`dc19472`、`b767073` 三处相同。

**读序。**
- 本角色先在 `P^` = `dc19472` 的源码上写下自己的表。P1 的两张输入表与 P1 也由本角色自己派生、自己运行。写成 `acceptor/01-independent.md`，单独提交为 `d195bdc`。之后才打开 `proposal.md`、`retro-entry.md`、`facts.md`、`p1/`、`probes/`、`out/`。
- 偏离见「不阻塞的记录」第 6 条。

**本圈输出**在 `evidence/cycle-41/lane-b/acceptor/`：
- `01-independent.md`：读工作者材料之前的独立表；
- `01-stale-and-p1-at-Pparent.txt`、`02-p1-output-full.txt`：本角色派生的表上的门禁与 P1；
- `03-worker-vs-acceptor-tables.txt`：工作者的表与本角色的表逐个 `cmp`；
- `04-p1-run-rerun.txt`：工作者 `p1/run.sh` 的复跑；
- `05-probes-rerun.txt`：工作者探针的复跑，SQLite 与隔离 PostgreSQL；
- `06-progress-at-Pparent.txt`：进度量；
- `07-trait-dispatch-reached.txt`：P1 入口到达的 trait 派发点及其实现的人口行。

**结论：接受。** M-04 仍为 `开放`。`ungated-plumbing` 为 3：`m04-initial.sh` 在 `dc19472` 上输出 `ungated 3`；本步不改 `src/`，量不变。本步的结果都成立：

1. **19 行事实。** 名单与第 40 圈「下一步要达成的结果」所列相同，也与 P1 在本批提交上的并集相符：
   - P1 的并集有停止点 12 个、报出 32 个；本角色在 `dc19472` 上的输出与第 40 圈逐字节相同；
   - 本批取其中除首批之外的 11 个停止点与 7 个非迁移报出，加 TR-145。

   每行写出请求部分、由谁选定与 `文件:行`，对照钉住的绑定标出越出。停止点各行写出守卫核对了哪些请求部分、没核对哪些。本角色的独立表与工作者的 `facts.md` 逐行比对：
   - 每行的对象与由谁选定一致，差异见「不阻塞的记录」第 1–3 条。
   - 越出标注一致的行：
     - 第 2、3 行：内联外键列越出，另一条绑定的列待定；
     - 第 1、4、7–11 行：无越出；
     - 第 16 行：同 TR-158；
     - 第 17 行：本函数自己的写无越出；
     - 第 18 行：不是替计算写入。
   - 第 5、6 行：两边事实相同。本角色漏标「待定」，采纳工作者的标注（第 1 条）。
   - 第 12–15、19 行：两边事实相同，标注写法不同。本角色撤回「越出」二字，改按设计的口径写（第 2 条）。
2. **TR-145、TR-146、TR-148、TR-149、TR-163 的「由谁选定」。**
   - 前四行两边的结论与依据都相同：写的对象由 handle 选定，不由钉住的绑定求出。
   - TR-163 两边都判为加闸，但工作者 2.4 节表里的依据（行与值）单凭本批的写法得不出加闸。以本角色一栏为准，见「不阻塞的记录」第 3 条。
   - 按 D-19「内部状态键、定时器与围栏」，加闸名单两边都是这五行，保持公开的 0 行。
3. **新的越出各有探针。** 本角色在干净克隆上复跑，输出去掉提交号后与提交的逐字相同，5 个测试全过；N5 在 SQLite 与隔离 PostgreSQL 上各一次（`05-probes-rerun.txt`）：
   - **N5**：应用声明在 `Entity(NLog)` 上的自定义计算，以 `atomic_compare_and_set_internal_state` 改写声明的内建 `Average` 的内部状态键 `__axiom_avg__:decl_avg:rec_1`；此后 `avg_decl` 为 502，对照为 3。另外两个自造的 `__axiom_` 键被接受。
   - **N6**：应用的计算以 `schedule_timer` 取消声明式定时触发规格的行 `spec:due_spec:rec_1`（`pending` → `cancelled`），并造出一行 `realtime` 触发器。本角色独立表里「未运行」的那条读码推断，由此得到执行。
   - **N7**：经 `Controller::register_hook` 注册的应用钩子把 `Job.attempt_fence` 推进到 999；计算 handle 的同一调用被拒，作为对照。
   - **E3u、E3k**：实体属主经更新与按键 upsert 写内联外键列，连接数 0→1、1→2；不给外键的对照不变。
   - **N4r**：`Relation(RLink)` 与 `Property(RLink.weight)` 两条绑定并存时 `Schema::compile` 接受，关系属主写入 `weight`。

   本角色读过各探针的源码，每条都经由所称的声明与设置到达：N5、N6 是声明在 `Entity(NLog)` 上的 `Custom`；N7 用 `register_hook`；E3uk 是 `Entity(Own)` 上的 `Custom`，`OwnW` 无绑定；N4r 是两条 `Custom` 绑定。
4. **P1。**
   - **输入表。** 本角色以第 40 圈 B 路的 `chain/chain.sh` 在普通克隆里重新派生，与工作者在 `out/chain-step/` 提交的 28 张表、`view.md`、`p1-output.txt`、`stale-check.txt` 逐字节相同（`03-worker-vs-acceptor-tables.txt`）。`stale_check.py` 三次退出码 0。
   - **复跑。** 工作者的 `p1/run.sh` 在本角色的克隆上复跑，替换提交号后与提交的相同（`04-p1-run-rerun.txt`）。
   - **排除表** 只有 `mark_task_status_in_tx` 一行。两边都判定它不是替计算写入，属 TR-013，写的对象、由谁选定与人口行都已写出。
   - **比较。** P1 的报出集与事实表标出的越出不相等。工作者写出的原因 (a)–(f) 本角色逐条核对过，都成立，其中 (c) 见「不阻塞的记录」第 4 条。
5. **判断数与 B1。**
   - **判断数。** 工作者计 14 个判断。孪生由本角色逐对核对，三组都成立：
     - T1：`update_owned_property`、`atomic_delta_owned`、`compare_and_set_owned`、`compare_and_set_relation_owned`。请求种类都是「实体或关系」与「列」，都由 handle 选定、都对照属性属主；CAS 的 `expected_*` 只进 `WHERE`。
     - T2：两个原子内部状态方法。
     - T3：`ensure_entity_row_by_key_in_tx` 与首批 TR-158。请求部分由 `protocol.mbt:805`–`:807` 原样传入，首批已计 1 个判断。
   - 本角色的独立表计 16 个，分组更严：没有把第 8、11 行并入，也没有把第 16 行计为首批的孪生。
   - 独立表的第 91 行以「第 11 行的对象是关系，与第 9、10 行种类不同」为由不并。**以工作者的读法为准。** D-19 的四种请求里，「实体或关系」是一种，不是两种；第 11 行与第 9、10 行的请求部分、由谁选定与对照的守卫都相同，只是对象落在连接表上。本角色撤回独立表的这条理由。
   - 两种计法都在上限 20 之内。
   - **B1。** (2a) 剩余 20 行，即 P1 迁移组的 21 个报出减首批的 1 个；⌈20 × 6 ÷ 6 ÷ 20⌉ = 1 步。(2b) 14 行，1 步。剩余合计 2 步。第 40 圈之后估 3 步，落在第 7 节的区间之内，不提请复评。

`population.md`、`population-additions.md`、`test-changes.md`、`evidence/cycle-6/`、`src/` 都未改。

**对上一圈预期的核对**（第 40 圈 B 路验收结论「下一圈 B 路的预期」）：
1. 「第二批的事实表覆盖 19 行，每行有请求部分、由谁选定与 `文件:行`；验收者的独立表与之在越出标注上逐行一致（标「待定」的行按事实一致计）」：**命中**。19 行全覆盖。越出标注在全部 19 行上，按事实一致，差异与处理见「不阻塞的记录」第 1–3 条：
   - 第 5、6 行：本角色漏标的「待定」按事实一致计；
   - 第 12–15、19 行：本角色撤回「越出」的写法，种类与加闸结论两边相同。
2. 「TR-145、TR-146、TR-148、TR-149、TR-163 的「由谁选定」一栏，工作者与验收者的结论相同，由它得出的加闸名单两边相同」：**名单命中**，两边都是这五行（`01-independent.md` 第 3 节，`facts.md` 第 2.4 节）。「由谁选定」一栏：
   - 前四行两边相同；
   - TR-163 两边结论相同、依据不同，以本角色一栏为准，并入 Q1（「不阻塞的记录」第 3、5 条）。

**预计投入**：
- 工作者预计 30–60 分钟，实际约 22 分钟：派发提交之后到提案提交 00:52，本路分支 reflog 记快进为 00:29:51。
- 验收者预计 40–60 分钟，实际约 25 分钟：约 00:53 起，到 01:16 的最后一次提交。第一次提交是 `d195bdc`（01:03），验收结论初稿提交是 `4bbb56b`。普通克隆里的链 2 分 51 秒，探针 12 秒。

## 未闭合缺陷

本圈没有阻塞的缺陷，没有缺陷卡片。本步不改产品代码；交付的事实表、探针与 P1 输出在干净克隆上都复现了。

### 已核验并锁定保留的条目

- 第 40 圈及以前锁定的照旧。本步不是裁定步，没有新锁定的人口行。
- 本批 19 行事实按本步的用途核验通过。它们是 M-04 第 (3)–(6) 步的设计输入，按设计第 6 节「事实表的用途」，不作为 M-04 末裁定的已锁定依据。

### 不阻塞的记录

1. **第 5、6 行的 N4r（关系上的 N4 类）。**
   - 本角色的独立表只把 N4 一类问题写在实体目标上，第 5、6 行标「无」，漏掉了关系上的对应情形；工作者标「待定」，并交了探针 N4r。
   - 两边的事实相同：关系属主只能写本关系的列，存储层拒绝 `id`、`source_id`、`target_id` 与鉴别列。本角色采纳「待定」。
   - 这一问题扩大了账本 N-53 (1) 的范围，见第 5 条。
2. **第 12–15、19 行的标注。** 本角色的独立表把这几行写成「越出（种类是内部状态 / 定时器）」。设计 D-19「内部状态键、定时器与围栏」明写这些对象不在四种请求里，按「由谁选定」一栏得出处置。工作者的写法是设计的口径，本角色撤回「越出」二字，与第 40 圈对 `set_internal_state` 的处理相同。种类、事实与加闸结论两边相同。
3. **本角色独立表的其它差异。**
   - 第 12 行 `lock_internal_state`：独立表没写清它只在 PostgreSQL 上插入占位行，SQLite 上只读（`src/storage/global_state.mbt:285`–`:300`）。工作者写对了，本角色核对过。
   - **第 15 行 TR-163：名单相同，「由谁选定」一栏的依据不同。**
     - 工作者 2.4 节的表把实体与列记为由 `ExternalProcessSpec` 声明求出，加闸只依据「行与值由调用方选定」。
     - 照本批的写法，行不是请求部分，值可以由调用方给出（P-1 (a)），所以单凭这一栏得不出加闸。
     - 本角色一栏的依据是：钩子的上下文不带钉住的绑定；任一已登记的钩子都可以按过程名在声明过的过程里选中实体与列。由此加闸。
     - 工作者在 `facts.md` 第 189–202 行的逐方法表里写有同样的事实：「调用方只选进程名」「没有钉住的计算绑定可对照」。
     - 第 (6) 步依这一栏加闸、不再复评，所以**以本角色一栏为准**，工作者的行与值作为补充事实。并入 Q1（第 5 条）。
   - 第 3 行：工作者另写出 `fields` 可带显式 `id`（`src/storage/concurrency_primitives.mbt:938`）。本角色核对过，`id` 是本实体的列，不改变越出判断。
4. **P1 看不到经 trait 派发的写（工作者第 4 节 (c)）。**
   - P1 的边表 `all-edges2.tsv` 没有从 trait 方法调用到实现的边。所以 `schedule_timer` 在 P1 里是 `reached-not-a-sink`：它的写在 `ScheduledTriggerEngine::on_schedule_timer`（TR-036），P1 的入口到不了。本角色在 `02-p1-output-full.txt` 与 `04-p1-run-rerun.txt` 末段核对过。
   - **派发点从链的表结构地求出**（`acceptor/07-trait-dispatch-reached.txt`）。以 `trait-seeds.tsv` 的 28 个含 trait 派发的声明为 `--focus` 运行 P1，D-19 的入口到达其中 8 个，P1 报出 2 个，到达未报出 6 个。8 个声明在 `trait-seeds-raw.tsv` 里的派发点分两类：
     - **钩子方法。** 每个内核实现都有人口行，分别落在已排的步：
       - `on_schedule_timer` → TR-036，由本批 TR-145 点名；
       - `AsyncTaskLifecycleHook` 的 `on_sync_output_produced`、`on_async_scheduled`、`on_mutations_propagated` → TR-008、TR-009、TR-010，在第 (2b) 步；
       - `before_commit` → TR-017（外部过程）、TR-026（发件箱）、TR-037（定时触发）。由 `propagate_mutations_in_tx` 与 `notify_before_commit_in_tx` 到达，`handle_async_return` 经这两处到达。第 (2b) 步追 OV-003、OV-010、OV-017 的钩子行时覆盖它们；
       - `RuntimeHook::on_async_scheduled` 的三个内核实现是空方法。
     - **计算 handle 的方法**：`compute_full`、`compute_incremental`、`compute_batch_incremental`、`apply_event`、`resolve_target_ids`，派发到各计算的实现。本圈**没有**逐个把这些实现映射到人口行。
   - 所以「钩子方法」一类在当前树上没有掩盖未被覆盖的成员；「计算 handle 的方法」一类本圈未核对。按验收者第 2 步，这是验证缺口，记录供下次独立评审参考，不据此退回。是否属于契约定义缺陷，交评审判定。
   - 它影响 B3：B3 的第一条以「P1 报出 0」为条件，P1 看不到经派发的写。写进「下一步要达成的结果」的 M-04 结转项。
5. **交主 agent 的两个设计问题**（工作者 `facts.md` 第 7 节，本角色核对过事实）：
   - **Q1。** `advance_external_process_fence`（TR-163）不是替计算写入。计算的上下文以 `allow_external_process_fence` 为假被拒，N7 的对照也证实。它也被 D-19「内部状态键、定时器与围栏」点名加闸。两处设计文字对它在 P1 里该进排除表还是成为停止点，指向不同；本批的排除表没有写它。定 Q1 时一并确认它加闸的依据：是由调用方按过程名选中实体与列，不是行与值（第 3 条）。这是第 (6) 步的设计问题，在派发第 (6) 步之前定，不阻塞余批。
   - **Q2。** 账本 N-53 (1) 的 N4 口径是否也包括 `Relation` 目标上由另一条 `Property` 绑定声明的关系属性（第 1 条）。与 N-53 (1) 一并定。
   - 两者都属任务文件「对话边界」：属新决定的登记为 `D-n`；改变 D-19 已有口径的先起独立评审。
6. **本角色的读序偏离。** 独立提交之前：
   - 运行过 `git log --oneline -8`，看到本步三个提交的标题（步编号、「行见 `evidence/cycle-41/lane-b/`」、提案提交的标题），并列过本路目录的文件名；
   - 人口编号是用 `grep` 在 `dc19472` 的 `population.md` 里取的 TR-145–TR-168 几行，没有经 `regen.sh` 的无归类视图。看到的归类栏是 M-02 已锁定的内容，`population.md` 在 `Q..P` 之间未改。

   这些输出里没有工作者写的任何一行的对象、由谁选定或越出。「结构条件」两条按字面成立：提案提交只改两个文件；独立表只读 `P^` 并写明提交号。偏离的是「读入步骤」第 1、3 步对取数命令与读法的限制。

   **这次偏离与第 40 圈 B 路不同，也更重。** 第 40 圈只看到提交标题、文件名与 `src/` 统计。这次还打开了 `population.md` 带归类栏的行，这是「读入步骤」第 3 步点名不许的读法。归类栏的内容是 M-02 已锁定的，不是本批工作者写的，所以本角色的判断是：不构成独立性结构条件不成立，不计入回退条件 (iii)，计数仍为 1。

   但这是第二次由验收者自己裁定自己的偏离，两次之间没有复评。**交主 agent，并请下一次复评核对。** 若复评判为计入，计数到 2，全部写法恢复 12，剩余步数改为：
   - (2b) 14 行 2 步；
   - (2a) 余 20 行 2 步；
   - 合计 4 步。

   是否超出第 7 节的区间，由主 agent 照第 7 节判定。
7. **工作者的两处偏离，目的都满足。**
   - **链的运行位置。** 工作者在 worktree 里跑链，没有在普通克隆里跑。本角色在普通克隆里派生的表与之逐字节相同。
   - **探针只在 SQLite 上跑（N5 除外）。** REQ-04 的双库要求针对 H-1–H-4 的格子。本步的探针是事实表的执行证据，不是缺陷候选的结论，所以不受这条约束；第 (6) 步的 P2 红测试按契约 1 A 类的要求另定。
8. **N5 与第 40 圈第 1 条的关系。** 第 40 圈本角色曾写「同前缀下可以写到别的计算的内部状态」，因 N3b 撤回；那一条针对的是已加闸的 `set_internal_state`。N5 在未加闸的三个方法上执行了这一情形：应用的计算直接给出另一条计算的键，不经 id 冲突。它支持这三行的加闸结论。

## 根因与范围

本圈没有阻塞的缺陷。下面是对抗性核对的范围与结果。

**判据**：
- 第 40 圈 B 路验收结论「下一步要达成的结果」与两条预期；
- 设计 D-04「所写对象与写集」、D-11 (ii)(iv)、D-13 (i)(iv)、D-19（含「内部状态键、定时器与围栏」与排除表）；
- 契约 1 C 类「独立性的可核对条件」「工作者提案的位置」「验收者的读入步骤」「内容条件的补充」；
- 第 6 节 M-02 一段「M-04 第 (2a) 步」、复评 c23 的三处修改、复评 c36 的四点补充，「预登记的分支」B1、B3，「派发的补充」(2)。

**逐项结果**：
1. **独立表与工作者的表：成立**，逐行比对见结论第 1 条。本角色抽查了 15 处工作者引用的 `文件:行`，都指向所述内容：
   - `global_state.mbt:285`–`:300`、`concurrency_primitives.mbt:938`、`:175`–`:191`、`:204`；
   - `engine.mbt:45`–`:58`、`:371`–`:393`、`:130`–`:139`、`ddl.mbt:5`–`:20`；
   - `scheduled_trigger.mbt:220`、`:1006`–`:1034`；
   - `protocol.mbt:790`–`:800`、`:805`–`:807`、`:958`–`:962`；
   - `controller.mbt:1293`、`:1673`。

   `scheduled_trigger.mbt:924`–`:943` 是本角色独立表自己的引用，不在其中。
2. **加闸名单：成立**（结论第 2 条）。
3. **新越出的探针：成立**（结论第 3 条）。探针在仓库外的副本里加测试文件运行，不改 `src/`，各有对照。
4. **P1 与排除表：成立**（结论第 4 条）。排除表一行，理由写在 `facts.md` 第 3 节，有写的对象、由谁选定与人口行。TR-163 未排除，作为问题交主 agent（「不阻塞的记录」第 5 条）。
5. **孪生与 B1：成立**（结论第 5 条）。
6. **结构条件与内容条件（工作者一侧）：成立。**
   - 提案提交只改两个文件；步提交的标题只写步编号、批次与「行见」。
   - `proposal.md` 与 `retro-entry.md` 里没有人口编号带归类、处置或依据的行，也没有按类别的分项计数；只有判断总数 14 与「判断数由 15 改为 14」。
   - `retro-entry.md` 里「把 `ensure_entity_row_by_key_in_tx` 计为首批一行的孪生」一句点名一个非人口的私有函数，写的是计数方法。本角色在独立提交之后才读到，不影响本圈的独立性。
   - 判断是本角色通读两份文件作出的。
7. **判断上限 20 的回退条件。**
   - (i)：本批 14 个判断，超过 12 送验收，首验接受，不触发。
   - (ii)：首验接受，阻塞卡片 0，不使累计量变差。
   - (iii)：本角色判为不计入，计数仍为 1。这是第二次自裁定，偏离也比第 40 圈重，交主 agent 与复评核对（「不阻塞的记录」第 6 条）。
8. **范围：成立。** 本路只写 `evidence/cycle-41/lane-b/`。不改 `src/`，按「验收的范围」不建测试道、不运行 `ci.sh`。

**没有重跑的**：`ci.sh` 与测试道（本步不改 `src/`）；`regen.sh` 与 `carry/run.sh`（`population.md` 与 `evidence/cycle-6/` 都未改）。

## 下一步要达成的结果

**B 路的下一步：M-04 第 (2b) 步**（主 agent 已在 `next-step` 排定：第二批之后先做第 (2b) 步，再做第 (2a) 步第三批）。它与第 (2a) 步同一写法，不另设校准批（复评 c36）。可以与另一里程碑的步配对；不与第 (5) 步并行，因为第 (5) 步要等本步接受。Opus 5.5 high。

- **输入与范围。** 14 行：TR-007–TR-014、OV-003、OV-010、OV-017、TR-070–TR-072（设计第 6 节 M-02 一段「M-04 第 (2b) 步」）。每行计 1 个判断，孪生按第 6 节的条件；不超过 20 个判断、30 行。
- **判定标准。**
  - TR-007–TR-014、TR-070–TR-072：每行写出写入的对象（表、行、列）与「由谁选定」，带 `文件:行`；对照钉住的绑定标出越出；不是替计算写入的，写明属于哪一行人口。
  - OV-003、OV-010、OV-017：每个事件变体写出内建计算在哪些情形下报告非目标记录的事件；每种事件经哪些钩子行引起框架表的写，钩子行包括发件箱、定时触发、外部过程，及其 `before_commit`、`after_propagation_before_finalize`。按任务文件 P-4 补充结论八，「事件只驱动下游重算」不能作为保留的理由。
  - 本批第二批交过来的事实，在本步各行里核对或使用：
    - `apply_computation_output` 经 `on_async_scheduled`、`on_sync_output_produced` 写异步任务表，表由 `handle.id()` 选定，属 TR-009、TR-008；
    - `Mutations` 不经核对并入传播（R-10）；
    - `seq_counter_key` 取序列规格的名字，`ScopedSequenceHandle::new` 是公开的（TR-070）。
  - 新的越出各有一条在该批提交上执行过的探针，输出在证据目录，带对照。涉及事务、隔离级或事件传播的，在 SQLite 与 PostgreSQL 上各跑一次。
  - 验收者先在单独的提交里写下自己的表（契约 1 C 类「独立性的可核对条件」与「验收者的读入步骤」）。
- **P1。** 本步若运行 P1，先在该批提交上重新派生两张输入表，再过 `stale_check.py`。本步的大部分写经 trait 派发到达，P1 看不到（「不阻塞的记录」第 4 条），所以事实表不以 P1 的报出为准。
- **完成条件。** 14 行的事实交出；判断数按第 6 节的计法写出，孪生行由验收者逐对核对。
- **交给主 agent 的事项**（不是工作者的完成条件）：
  - N4 的口径（账本 N-53 (1)），连同关系上的对应情形（Q2），在派发第 (6) 步之前定下并登记；
  - TR-163 在 P1 里排除还是成为停止点（Q1），连同它加闸的依据，同样在派发第 (6) 步之前定；
  - 本角色读序偏离的计数（「不阻塞的记录」第 6 条）。这是验收者第二次自己裁定，交下一次复评核对。若计入，判断上限回到 12，派发第 (2b) 步时按 2 步排。
- **M-04 后续步的结转**（在第 (6)(7) 步与 B3 的派发里写进该步，不是第 (2b) 步的完成条件）：
  - **第 (6) 步的 P2。** 对第二批的事实各有一条红测试与一条正对照，按 escaped-defect 协议红先，修时在 `docs/escaped-defects/` 登记：
    - 内部状态键（N5，TR-146、TR-148、TR-149）；
    - 定时器（N6，TR-145）；
    - 围栏（N7，TR-163）；
    - 实体属主经更新与按键 upsert 写内联外键（E3u、E3k，D-13 (iv)）。
  - **B3 的 P1 前提。** B3 的第一条以「P1 在第 (7) 步提交上报出的、未被排除的写声明为 0」为条件，而 P1 看不到经 trait 派发的写。所以 B3 判定时，经派发到达的写不得因 P1 为 0 而视为已覆盖，须另有依据。这些写包括：本批的 TR-145 → TR-036；第 (2b) 步的 TR-008–TR-010；`before_commit` 的 TR-017、TR-026、TR-037；计算 handle 方法派发到的实现。是否改 P1 的定义交下次独立评审（「不阻塞的记录」第 4 条）。
- **从第 40 圈带过来、仍然有效的事项**：账本 N-52 (1)(3)(4)(5)，主 agent 排到 M-04 末与 M-07 第 (2) 步时写进派发记录。条文见账本 N-52 与 `evidence/cycle-40/lane-b/acceptance.md`「下一步要达成的结果」末条，本圈不变。

**下一圈 B 路的预期**（二元可判）：
1. 第 (2b) 步的事实表覆盖上面列出的 14 行（或主 agent 另排的名单），每行有写入对象、由谁选定与 `文件:行`；验收者的独立表与之在越出标注上逐行一致（标「待定」的行按事实一致计）。
2. OV-003、OV-010、OV-017 三个事件变体经钩子引起的框架表写入，两边列出的「事件种类 × 钩子行」组合相同。

**预计投入**：工作者 30–60 分钟，验收者 40–60 分钟（含独立写表；14 行里有三个事件变体要追钩子）。

## 门禁

- **不得退化**（本路各步的提交上）：
  - 只读一路的 `git diff --name-only <起点>..<分支>` 不含 `src/`；
  - `evidence/cycle-6/derive/` 不就地改；
  - `population.md` 只经生成器改写（`regen.sh <提交> <目录>` 逐字节相同，`disposition.py check` 违反 0），裁定批改它时适用；
  - P1 运行之前，两张输入表在运行的提交上重新派生并过 `stale_check.py`（三次退出码 0）；
  - `chain.sh 0a81e35` 的正对照：26 张表、`population.md`、P1 输出与 `rerun.log` 逐字节相同；在普通克隆里用 `evidence/cycle-40/lane-b/chain/chain.sh`，读历史提交的段 `exit=128` 0 段；
  - B (7) 命令在对照副本上报出 `b7_control_forward`、`b7_control_via_helper`，不报 `b7_control_gated`；
  - `evidence/cycle-38/lane-b/carry/run.sh` 的 12 行对照 `unresolved-*` 为 0；
  - 第 40 圈的探针 `evidence/cycle-40/lane-b/probes/run.sh` 在 `src/` 未改的提交上输出不变（N1、N2、N3、N3b、N4、B-F16 与移植的 E1、E3、E4）；
  - 本批的探针 `evidence/cycle-41/lane-b/probes/run.sh` 同样不变（N5、N6、N7、E3u、E3k、N4r）。

  以上前七条照第 40 圈 B 路门禁（`evidence/cycle-40/lane-b/acceptance.md`「门禁」）原样保留；本圈没有重跑 `0a81e35` 正对照、B (7) 与 `carry/run.sh`，因为 `src/`、`population.md`、`evidence/cycle-6/` 与链脚本都未改。
- **当前应红**：
  - `m04-initial.sh` 报出的 3 个符号不带 `@kernel.Cap`；
  - 本批 N5、N6、N7、E3u、E3k 的攻击在 `src/` 未改时被接受。
- **完成应绿**：
  - M-04 其余各步到 M-07，照设计第 6 节；
  - 第 (6) 步：P2 对第 (2a) 步事实表列出的每一种请求各有一条红测试与一条正对照，含首批的 N1、N2 与本批的 N5、N6、N7、E3u、E3k；修时按 escaped-defect 协议红先，并在 `docs/escaped-defects/` 登记。N1、N2 的收法照第 40 圈 B 路门禁：N1 由 D-11 (iv) 收；N2 不在 D-13 (i)(iv) 点名的范围内，由 D-19 在第 (6) 步收；
  - 加闸名单 TR-145、TR-146、TR-148、TR-149、TR-163 的方法带 `@kernel.Cap`；
  - M-07 第 (2) 步若要在改过的树上完整生成 `population.md` 或运行 `disposition.py check`（`01-rerun.sh` 第 39、154 段），由该步补上手段（账本 N-52 (1)）。
<!-- lane-b end -->
