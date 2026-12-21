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
