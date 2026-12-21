# 验收记录：第 42 圈（两路并行，各路合并的时点不同）

本文件由主 agent 在合并时按设计第 6 节「派发的补充」(2) 拼成：下面逐字搬入各路验收者写在本路证据目录的 `acceptance.md`，主 agent 不加判断。
- A 路：M-04 第 (4) 步，结论「接受」，原文 `evidence/cycle-42/lane-a/acceptance.md`，已合并。
- B 路：M-04 第 (2b) 步，结论「接受」，原文 `evidence/cycle-42/lane-b/acceptance.md`，先于 A 路合并，排在 A 路一节之后；B 路的 R-10 判据试跑在途，它的 `acceptance.md` 在该路合并时追加在本文件末尾。
- 此前各路的验收结论：`evidence/cycle-41/lane-a/acceptance.md`（M-04 第 (3) 步）、`evidence/cycle-41/lane-b/acceptance.md`（M-04 第 (2a) 步第二批）；上一版的本文件在 `6fc6214`。

<!-- lane-a begin -->
# 验收记录 · 第 42 圈 A 路（M-04 第 (4) 步）

本文件是第 42 圈 A 路的验收结论。按设计第 6 节「派发的补充」(2)「各路写哪些文件」，它写在本路证据目录，合并后由主 agent 原样拼进验收记录。

**判据来源：**
- `c8edb4e` 上的验收记录（下称「上一版记录」）A 路一节的「下一步要达成的结果」与「门禁」；
- 设计 D-11 (ii)(iii)、D-12、F-15；
- 契约 1 A 类第 (6) 段与 B (5)「D-12 新增的四个符号」、B (7)；
- 契约 3 B 类；
- 第 6 节 M-04 (4)。

工作者提案在同目录 `proposal.md`。

第 42 圈 A 路验收者，Claude Opus 5.5 high（新起）。

**核验对象。** 本路分支 `claude/charming-noyce-71b73c-lane-a` 的 `257bc86`。改 `src/` 的提交有三个：
- 红测试 `c3b0d89`；
- 步提交 `1b09462`；
- 补测试 `4f36b1c`，只改 `src/runtime/computation_handle_id_pinning_test.mbt`。

`257bc86` 与 `4f36b1c` 的 `src/` 相同。核验都在本角色暂存子目录的干净克隆上做。

**读序（如实记录）。**
1. 按契约 1 C 类「验收者的读入步骤」取提交号，只用 `--format=%h`：`P` = `257bc86`，`Q` = `c8edb4e`，`P^` = `4f36b1c`。
2. 读任务文件「验收者」段、设计（D-11、D-12、F-15、契约 1、第 6 节 M-04 与「派发的补充」）与上一版记录，建判据。
3. 为取得各提交改了哪些文件，运行过 `git diff --name-only`，另有三次 `git diff --stat`：`c8edb4e 4f36b1c -- src`、`1b09462 4f36b1c`、`c8edb4e 4f36b1c -- population-additions.md population.md README.mbt.md`。第二次列出了工作者全部证据文件的名字与行数，第三次显示 `population-additions.md` 加了 4 行。看到的只有名字与行数，没有内容（`01-independent-judgment.md` 只记了 `--name-only`，这里补全）。
4. 本步的 `src/` 差异与两个新测试文件是核验对象，直接读了。CI、红转绿、变体、模块之外的攻击、B (7) 上溯、F-15 清单与各门禁都由本角色自跑。
5. 独立判断写在 `acceptor/01-independent-judgment.md`，连同 `acceptor/` 下的全部输出单独提交为 `67e734f`。在此之前没有打开 `proposal.md`、`retro-entry.md`、步提交说明、`population-additions.md` 新增四行的内容、`test-changes.md` 本步的差异、台账新条目与工作者的证据内容。
6. 之后读了这些文件，比对结果写在下文「根因与范围」第 7 条。
7. 顾问调用（本文件初稿提交 `a459362` 之后）后补查了四项，命令与输出在 `acceptor/03-post-advisor-checks.txt`，`01` 文件保持原样：
   - `handles` 与 `needs_declaration` 两个平行数组是否在每个写入点成对，见「根因与范围」第 1 条；
   - 引擎只作为异步钩子登记时写什么，见「不阻塞的记录」第 8 条；
   - 每次解析都重读按声明交来的 handle，见第 9 条；
   - 缺陷协议第 4、6 节与「Done 标准」，见第 10 条。

**本圈输出**在 `acceptor/`。`01-independent-judgment.md` 逐条写了命令与对应的输出文件；`03-post-advisor-checks.txt` 是顾问之后补查的命令与输出；脚本 `mutations.py`、`outsider42.py` 也在这里。

**结论：接受。M-04 仍为 `开放`；`next-step` 的 A 路指向 M-04 第 (5) 步（D-13），开始条件是 B 路第 (2b) 步被接受。**
- **D-12。** 异步引擎改经新的公开入口 `Controller::register_declared_computation` 交出 handle，`attach` 不再铸造能力。解析时对照 schema 的异步绑定并钉住 `target()` 与 `id()`；引擎在 `register` 时复制定义的目标；`handle_async_return` 在应用结果之前再对照一次。
- **契约 1 A 类第 (6) 段。** 三个红测试在 `c8edb4e` 上 `red [test-failure]`，在 `4f36b1c` 上 `green`，native 与 js 相同。模块之外的同样三条攻击在 `c8edb4e` 上写入 1 行，在 `4f36b1c` 上被拒、0 行；两个应当通过的对照都通过。
- **判别力。** 8 个变体都被新测试抓到，含上一圈未被抓到的 `id()` 转发。
- **B (7)。** 铸造点 359 → 358，减少的一处是 `attach`；不在人口文件里的公开函数只剩两个。
- **F-15 的三份清单与 B (5)。** 三份清单重新派生，新行都是本步的两个按声明注册入口；四个新符号各有一行（HX-140–HX-143），`06-new-pub-lines.sh` 缺失 0。
- **测试数。** `ci.sh` 退出码 0，82 / 857 / 824（native、js 各 +8，没有减少）。

**进度量（M-04，按「派发的补充」(2)「圈与状态头」写在本路）：** `ungated-plumbing(down)`：1 → **1**。本角色在 `4f36b1c` 上运行 `evidence/cycle-34/acceptor/m04-initial.sh`：17 个符号中只剩 TR-158 `ComputationContext::ensure_group_host_by_key` 未加闸（`acceptor/m04-initial-4f36b1c.txt`）。D-12 的四个新符号不是处置为加闸的管道符号，本步不改变这个量。

**对上一圈预期的核对**（上一版记录 A 路「下一圈的预期」）：
1. **命中。** 预期：「第 (6) 段两条（三个测试）在修复前的提交上是 `red [test-failure]`，在步提交上是 `green`，台账有条目或更新」。
   - 本角色在 `c3b0d89`（只加了红测试）的工作副本上对 `c8edb4e` 运行 `escape-proof.sh src/async_computations`：native、js 都是 66 测 3 败，`red [test-failure]`，三处都是 `(false, 1) != (true, 0)`。
   - 在 `4f36b1c` 上同一包两个目标都是 67/67，`green`。
   - 台账条目是 `docs/escaped-defects/2026-12-22-async-definition-target-not-checked-against-schema.md`。
2. **命中。** 预期：「B (7) 上溯命令在步提交上的『不在人口文件里的公开函数』中没有 `AsyncComputationEngine::attach`。只剩 `ManagedRuntime::close` 与 `Controller::build_source_map` 两个，或更少」。见 `acceptor/b7-4f36b1c/summary.txt`。
3. **命中。** 预期：「`ci.sh` 退出码 0，测试数在 82 / 849 / 816 上只增不减，或每处减少都有登记；`06-new-pub-lines.sh` 缺失 0」。实测 82 / 857 / 824（`acceptor/ci-summary.txt`），缺失 0（`acceptor/gates38-on-4f36b1c.txt`）。

**预计投入。**
- 工作者：计划 50–100 分钟，按提交时刻约 31 分钟（派发 `c8edb4e` 01:25:07，最后一个提交 `257bc86` 01:56:16）。
- 验收者：计划 40–60 分钟，实际见本路 `retro-entry.md` 本角色一条。

**两路试行的对照量（设计第 7 节 B6）**：本路本步首验接受 1/1，阻塞卡片 0。

## 未闭合缺陷

本圈 A 路没有未闭合的实现缺陷，也没有阻塞的卡片。本步修复的是 F-15 那条既有缺陷，台账 `status: closed`，`fix-commit` `1b0946211e2d…` 能被 git 解析（`git cat-file -t` 为 `commit`）。

### 已核验并锁定保留的条目

- **第 41 圈及以前锁定的条目照旧**，以上一版记录为准。
- **M-05 的锁定部分本步未改。** 包括划分（C1-001–C1-273、C2-01–C2-66）、筛选表、C2-01–C2-06 与 C2-65 的处置。`test-changes.md` 本步的差异只有「新增测试文件」表末两行。
- **既有测试本步一个未改。** 第 38 圈 `gates.sh` 的测试文件一节与反向比对都只多出两个新文件（反向比对 new 6 → 8，identical 35、differ 107 不变），所以本步没有第二类单元。
- **HX-140–HX-143 四行只是补行。** 归类栏都写「未归类」，依据栏写事实与裁定步（M-04 第 (8) 步），符合契约 1 B (5)「D-12 新增的四个符号」。本圈不裁定，也不锁定它们的依据文字；依据里的行号取自 `1b09462`。

### 不阻塞的记录

1. **提案在 `P^` 上已经存在。**
   - 提案文件第一次提交在 `d2ccdf5`，之后还有改 `src/` 的 `4f36b1c`；提案提交 `257bc86` 除提案与工作者条目外，还改了证据、`population-additions.md`、`test-changes.md` 与台账条目。所以契约 1 C 类「结构条件」所说的「需要读的事实都在父提交上，工作者的叙述不在」在本步不成立。
   - 「独立性的可核对条件」的适用范围是裁定步。本步是改 `src/` 的步，不是裁定步，所以这不算偏离。
   - 本角色的做法：在独立判断提交之前，不打开这些文件的内容（见上文读序第 5 条）。
   - 第 (8) 步起是裁定步，那时这一条件适用。提醒工作者：提案与工作者条目放在最后一个单独的提交里，且只改这两个文件。
2. **两个新测试文件里有 5 个不是红测试**（`async_declared_target_test.mbt` 第四个，`computation_handle_id_pinning_test.mbt` 四个）。
   - 引擎副本那一个只用旧接口，本角色用 `4f36b1c` 的测试对 `c8edb4e` 运行，它也失败（67 测 4 败，`acceptor/escape-final-tests-on-c8edb4e-*.txt`）。
   - runtime 包的四个用到本步新增的入口，在修复前编译不过，判别力由变体 N4–N7 给出。
   - 上一圈「不阻塞的记录」第 1 条（`PinnedHandle::id()` 没有测试抓到）由此补上：本角色的 N4 与工作者的 M3 都被两个 `id()` 测试抓到。
3. **`registered_handles()` 返回未经对照的原始列表。**
   - 它的四个非测试读者，本角色读码核对过：
     - `controller.mbt:1385` 读目标与依赖，只标记哪些记录要取完整的旧值；
     - `:1832` 是 `computation_count` 在解析失败时的计数；
     - `:3493`、`:4458` 判空。
   - 都不运行 handle、不定属主。调度器只在 `:1846` 用 `resolve_schema_handles` 的结果构造。
   - 工作者把这一点写进了 HX-141 的依据，归第 (8) 步裁定，本角色同意。
4. **两种规范键的写法不同。** `ComputationTarget::source_key` 对属性去重，`BindingTarget::canonical_key` 只排序。但 `Schema::compile` 拒绝 `Properties` 目标里重复的属性（`src/core/compile.mbt:724`），所以合法 schema 上两者给出相同的键。handle 一侧自报重复列时，去重后的集合仍须等于声明。两种情形都不越出声明。工作者的观察与此一致。
5. **HX-142、HX-143 可能是「非人口成员」。** 两者不调存储与 driver，不交出句柄。它们是否按契约 1 B (5)「只因 B (5) 成行的行」写「非人口成员」，由第 (8) 步裁定，工作者的依据也这样写。HX-140、HX-141 是调度器 handle 的来源，在 F-15 的清单里，不属那一条。
6. **工作者的红证明是从工作区直接运行的**，不是从另建的只含红测试的检出。
   - 工作者写明：工作区当时处于 `c3b0d89`，并另从步提交的树核对了 native 一次。
   - 本角色在 `c3b0d89` 的独立工作副本上复跑，两个目标结论相同。
7. **没有重跑的。**
   - 工作者的三条最近测试的逃逸证明（`06-escape-proof-nearest-tests.txt`）；
   - 第 40 圈 `gates.sh`、`move_compare.py`；
   - 工作者的 `outsider_async.py`。本角色另写了 `outsider42.py`，覆盖同样四段攻击加两个对照。
8. **引擎只作为异步钩子登记、不经 `attach` 时（顾问之后补查）。**
   - `Controller::register_async_hook` 公开且不带能力参数，模块之外可以只登记钩子。
   - 引擎的五个钩子方法（`engine.mbt:352`–`:460`）都只写任务表：建任务表、作废未应用的任务、插入待办任务、宿主删除时解除任务。`entry.def.target` 在这里只用来选作用域列。
   - 以定义的目标为属主写入的位置只有 `handle_async_return`（`:859`），本步已在它之前对照 schema。
   - B (7) 中私有的 `cleanup_single_task_table_in_tx`（`:961`）的两处铸造上溯到 `cleanup_async_tasks`，它是人口里已有的行。
   - 任务表名由定义给出（`resolve_task_table_name(def.target, def.config)`，`:49`），不与绑定的 `async_config` 对照。D-12 写明「定义自带的任务表名、id 与绑定的对照，以及引擎写任务表的公开函数」进人口逐行归类，所以不在本步。这些事实交 B 路第 (2b) 步（TR-007–TR-014）与第 (8) 步的裁定参考。
   - F-15「定属主的位置」一份的检索只匹配 `active_owner` 与 `with_owner_scope`，看不到只用目标选作用域列的写。上面四个钩子就属这类，它们写的都是任务表。
9. **钉住是「每次解析一次」（顾问之后补查）。**
   - `resolve_schema_handles` 每次调用都重读按声明交来的 handle 的 `target()` 与 `id()`。非测试调用方有三处：`Controller::resolved_handles`（`controller.mbt:1517`，迁移在用）、`computation_count`（`:1831`）、调度器重建（`:1845`）。
   - 工厂一路的目标由绑定固定。按声明一路则不同：schema 有两个以上异步绑定时，同一个 handle 在不同的解析里可以落在不同的已声明目标上。
   - 每次解析都对照 schema，同一个调度器里的包装 handle 不再变，所以 D-12 的性质成立。本步的 `id()` 测试与变体都只解析一次，没有碰到这一点。
   - 记给 HX-140、HX-141 在第 (8) 步的裁定。
10. **台账条目与缺陷协议第 4、6 节、「Done 标准」（顾问之后补查）。**
    - **第 4 节。** 红测试只用旧接口，修复前编译通过、断言失败，是 `red [test-failure]`，失败信息就是该缺陷。新接口的测试另放在 runtime 包，不影响 async_computations 包的证明。符合。
    - **第 6 节。** 新测试只在 SQLite 上运行，native 与 js 结果一致。两处对照都在任何 SQL 之前进行：解析 handle 是纯内存计算，`handle_async_return` 的对照在开事务之前。所以结果与方言无关，与契约 2 对 H-1 只跑 SQLite 的理由相同。本角色认为合规。
    - **「Done 标准」。** full 要求「确定一个层」。条目的「层」写了 async_computations 与 runtime 两个包，`module` 只取 async_computations。修复确实跨两个包；元数据只有一个 `module`，所以不算缺项，留作记录。

## 根因与范围

本步修复的缺陷是 F-15：异步计算的写在定义自带的目标下进行，这个目标由应用给出，修复前没有任何地方与 schema 对照。台账条目写了：
- 层：async_computations 与 runtime；
- 机制：`admission-policy`。同机制连本条共 6 条（`grep -l` 实测 6），按协议第 5 节合并时在 PR 描述里点出；
- 逃逸类别：B1 缺维度；
- 普查表与 red-first 证明。

本角色核对过：`fix-commit` 可解析；`issue: #23` 与本任务其余条目一致；按 P-13 不开 issue；卡片字段与缺陷协议第 5 节的模板一一对应；`mechanism`、`module`、`lanes` 取自 README 的封闭词表。命令与原始输出见 `acceptor/01-independent-judgment.md` 与同目录各文件。

**判据。** 上一版记录 A 路「下一步要达成的结果」第 1–5 条与「门禁」中「不得退化」各条，以及本文件开头列出的设计条目。

**逐条结果。**

1. **先交红测试，再修。成立。**
   - 红转绿：见上文「对上一圈预期的核对」第 1 条（`acceptor/escape-red-*.txt`、`escape-green-*.txt`）。
   - 模块之外（`acceptor/outsider42.py`，输出 `outsider42-<提交>-<目标>.txt`）：
     - 在 `c8edb4e` 上，A6a 两种写法与 A6b 都写入 Acct 1 行；
     - 在 `4f36b1c` 上，A6a 两种写法 `setup` 报 `Unsupported`、0 行；A6b 报 `InvalidConfiguration`、0 行；
     - A6c 经新入口交一个报 Acct 的应用 handle，解析时被拒；
     - 对照 C1（已声明的异步计算照常应用结果，Shadow 1 行）与 C2（新入口报已声明目标，解析通过）通过。
   - `id()` 钉住：两个 `id()` 测试分别经按声明注册与经工厂，断言 `resolved_handles()` 给出的 handle 两次 `id()` 都是解析时读到的值。调度器构造（`controller.mbt:1845`–`:1846`）用的是同一个 `resolve_schema_handles`。
   - 变体（`acceptor/mutations-native.txt`）：N1 解析时不对照、N2 应用结果前不对照、N3 引擎不复制目标、N4 `id()` 转发、N5 对照后不包装、N6 钉住时不复制、N7 不要求 `async_config`、N8 对照用常量键。8 个都至少有一个测试失败。
   - 两个平行的私有数组（顾问之后补查，`acceptor/03-post-advisor-checks.txt` 第 1 节）。
     - `handles` 的写入只有 `new` 的初值与两个注册函数各一处 `push`，`needs_declaration` 在同样三处成对写入。
     - 没有别处构造或复制 `ComputationRegistry`；`registered_handles()` 返回的是副本。
     - 所以解析时按下标读 `needs_declaration` 不会错位，按声明交来的 handle 不会被当作直接注册而跳过对照。

2. **去掉 `attach` 的临时铸造。成立。**
   - `attach` 只调 `register_async_hook` 与 `register_declared_computation`。
   - B (7) 上溯（第 (2a0) 步的 `trace.sh`，docs 取 `c8edb4e`）：`4f36b1c` 上铸造点 358，`c8edb4e` 上 359，原始检索与表都相等。两份 `mint-sites.tsv` 按所在函数比，只差 `AsyncComputationEngine::attach` 一处；`@kernel.Cap` 参数声明 67 不变，「其他」形态 0。
   - `handle_async_return` 在 `require_entry` 之后、开事务之前对照 schema，见读码。

3. **重新派生 F-15 的三份清单。成立。** 本角色在两个提交上用 `evidence/d3/01`–`03` 的命令派生（`acceptor/f15-own-*.txt`）：
   - **handle 来源。** `resolve_schema_handles` 三处入列。加闸注册入口的非测试调用方 2 → 1，去掉的是 `attach`。按声明注册入口的非测试调用方只有 `attach`。
   - **铸造点。** 359 → 358。
   - **定属主的位置。** 不变。工作者计 14 行，比本角色的 13 行多一行字段声明，事实相同。引擎那一处取自引擎自己的副本，应用前对照 schema。
   - **含 `&ComputationHandle` 的 `.mbti` 行。** 27 → 29，新增的是两个按声明注册的入口。
   - 新出现的行按 D-11 (ii) 的「按声明注册」处置：解析时对照并钉住。工作者的 `02-f15-dispositions.md` 与此一致。
   - 这一项也补上了第 41 圈「不阻塞的记录」第 4 条所说的那次重新派生。

4. **四个新符号进 `population-additions.md`。成立。**
   - HX-140 `Controller::register_declared_computation`、HX-141 `ComputationRegistry::register_declared_handle`、HX-142 `schema_declares_async_computation_on`、HX-143 `ComputationTarget::owned_copy`。
   - `.mbti` 恰好新增这四行（另一行是空行）。新增的 pub 行 79 → 83，`06-new-pub-lines.sh 4f36b1c` 缺失 0。
   - 四行的位置与读码事实，本角色抽核过：`protocol.mbt:1601`–`:1618` 的对照与包装、`engine.mbt:40` 的复制、`:649` 的对照。与源码一致。

5. **受波及的既有异步测试。成立（无）。** 既有测试文件一个未改，`ci.sh` 全部通过。两个新测试文件不播种数据，不出现 `test_writer`、`create_fact` 或 `TestCap`。

6. **「不得退化」。成立。**
   - `ci.sh` 退出码 0，之后工作树无差异。
   - 第 38 圈 `gates.sh` 在 `4f36b1c` 上：与第 41 圈 `gates38-on-ef32873.txt` 比，只差以下几类：
     - 暂存路径与提交号；
     - 本步四行 `.mbti` 与随之移动的行号；
     - 两个新测试文件；
     - 新增 pub 行 91 → 96；
     - 反向比对 new 6 → 8。

     唯一的 `[exit 1]` 与上一圈是同一条（已删的七个 `Controller` 方法的比较）。
   - `outsider_ts.py`、`outsider41.py` 两个目标各 4/4。A1、A2 在模块之外照旧编译失败；`register_computation`、`register_handle` 仍带 `@kernel.Cap`。
   - 第 34 圈 `outsider.py`（只改工作目录的副本）两个目标 13 例失败 0。
   - `body_cmp.py aefaae5 4f36b1c` 的输出与第 41 圈 `body-cmp.txt` 逐字节相同，末行「methods differing or unknown: 1」。
   - `07-ungated-storage-symbols.sh` 为 0；五种泄漏形态 0（`gates.sh` 的 D-02 一节）。
   - G1 的九个符号与 `ManagedRuntime` 的两个转发仍不在非内部 `.mbti` 中：本步的 `.mbti` 差异恰为四行新增。
   - D-11 (ii)(iii) 的六个测试在 `ci.sh` 中通过。
   - `population.md`、`README.mbt.md` 本步未改。

7. **工作者的提案与记录。** 在 `67e734f` 之后读。
   - 取数与本角色一致的有：
     - 红转绿（工作者用过滤器 3 个测试，本角色跑整个包，结论相同）；
     - B (7) 的比较；
     - F-15 清单各节的条数；
     - `06-new-pub-lines.sh`；
     - CI 计数（工作者在 `4f36b1c` 上也是 82 / 857 / 824）；
     - `m04-initial.sh`、`body_cmp.py`、`outsider41.py`、`outsider_ts.py`、第 34 圈 `outsider.py`。
   - 工作者的变体 M1–M7 与本角色的 N1–N7 一一对应，结论相同；本角色多一个 N8。
   - 提案第 4 节的四条观察都已回应：`registered_handles()` 见「不阻塞的记录」第 3 条；两种键见第 4 条；内联计算展开成绑定，与本角色读到的 `Schema::compile` 一致；`id()` 见第 2 条。
   - 工作者条目的四条偏离都已回应：红证明的运行位置见第 6 条，`id()` 测试不能作红测试见第 2 条，模块之外的脚本见第 7 条，HX-140–HX-143 写「未归类」见「已核验并锁定保留的条目」。
   - 工作者条目中的提交时刻与 `git log` 一致。

`ci.sh` 已运行全部测试。

## 下一步要达成的结果

**A 路（改 `src/`）：M-04 第 (5) 步（D-13 (i)–(iii)）。**
- 依据：设计第 6 节 M-04 (5) 与 D-13、F-16、R-10；契约 1 A 类第 (7) 段；契约 3 B 类、C 类。
- 这是第 7 节两路排程中改 `src/` 一路的下一步。开始条件：B 路第 (2b) 步被接受，因为第 (2b) 步的事件通道事实表是 R-10 判据的输入（「派发的补充」(2)「不并行的组合」）。B 路第 (2b) 步未被接受之前，A 路不开始第 (5) 步；其间这一路是否另配别的步，由主 agent 按三个条件定。
- 模型：Opus 5.5 high。

要成立的不变量与完成条件：
1. **先交红测试，再修。** 红测试是契约 1 A 类第 (7) 段：声明在单个属性上的计算返回只含 `_isDeleted_` 的补丁被拒，宿主行还在。
   - `escape-proof.sh` 给出 `red [test-failure]` 转 `green`，台账在 `docs/escaped-defects/` 有条目或更新。
   - 另有一条应当通过的对照：目标属性里列了 `_isDeleted_` 的计算经补丁硬删除宿主行仍然成功。
2. **`hard_delete_host_in_tx` 的调用点各有依据。** 每个调用点写明它的硬删除来自哪条声明。设计期只有两个：记录补丁与单属性目标本身就是 `_isDeleted_` 的值输出。若本步的树上不是两个，按实际的每个调用点写。
3. **受影响的既有测试按契约 3 第二类裁定。** 设计预计 1 个，改为声明它所硬删的属性，断言不改；不是 1 个时如实列出。
4. **事件通道按 R-10 处置。**
   - 以第 (2b) 步被接受的事实表为输入，给出「只改动声明的目标」的判据。
   - 在全树上运行这一判据，报出的每一处有处置。
   - 判据若要改冻结的决定或契约，按「何时复评」提请，不自行定。

**下一圈的预期**（二元可判）：
1. 第 (7) 段的红测试在修复前的提交上是 `red [test-failure]`，在步提交上是 `green`；应当通过的对照在两边都通过；台账有条目或更新。
2. `ci.sh` 退出码 0，测试数在 82 / 857 / 824 上只增不减，或每处减少都有登记；第二类单元在 `test-changes.md` 有处置行。
3. R-10 的判据在全树上运行过，输出存本步证据目录，报出的每一处都有处置或复评提请。

**预计投入。**
- 工作者 60–120 分钟：红测试与对照、修复、受影响测试的第二类裁定、R-10 判据与全树运行。第 (3)(4) 步按提交时刻各约 44、31 分钟；本步多一项 R-10，不确定性较大。
- 验收者 50–70 分钟：完整门禁、`escape-proof.sh` 复跑、变体、第二类裁定的独立核对、R-10 判据的抽核。

## 门禁

- **不得退化**（M-04、M-05 各步的提交上）：
  - `bash scripts/ci.sh` 退出码 0，测试数 82 / 857 / 824 只增不减，减少的须逐个登记；
  - `moon info && moon fmt` 之后工作树无差异；
  - 测试支撑边界：`evidence/cycle-38/lane-a/gates.sh <步提交> <暂存目录>` 的 (i)(iii) 与本圈 `acceptor/gates38-on-4f36b1c.txt` 除暂存路径外相同，(ii)(iv) 除 `.mbti` 行号外相同；`python3 -B evidence/cycle-38/lane-a/acceptor/outsider_ts.py <仓库> <步提交> native|js <工作目录>` 两个目标 4/4；
  - 非内部 `.mbti` 中不再出现 `Controller` 的七个直写方法与 `ManagedRuntime` 的两个转发；
  - `python3 -I evidence/cycle-40/lane-a/acceptor/body_cmp.py <仓库> aefaae5 <步提交>`：末行「methods differing or unknown: 1」，唯一差异是 `delete_relation` 块尾一个空行；此外报出的差异须逐条说明；
  - `@kernel.Cap` 的五种泄漏形态为 0，`evidence/cycle-25/gate/07-ungated-storage-symbols.sh` 为 0，`evidence/cycle-34/outsider.py` 两个目标 13 例失败 0；
  - `Controller::register_computation` 与 `ComputationRegistry::register_handle` 带 `@kernel.Cap`；第 41 圈 `acceptor/outsider41.py` 的 A1、A2 在模块之外照旧编译失败；
  - D-11 (ii)(iii) 的六个测试与 D-12 的八个测试（`src/async_computations/async_declared_target_test.mbt`、`src/runtime/computation_handle_id_pinning_test.mbt`）照旧通过；本圈 `acceptor/outsider42.py` 在步提交上 x 包 4/4、y 包 2/2；
  - B (7) 上溯（`evidence/cycle-38/lane-b/b7/trace.sh`）不在人口文件里的公开函数不多于 `ManagedRuntime::close`、`Controller::build_source_map` 两个，新增的铸造点逐处说明；
  - `06-new-pub-lines.sh` 缺失 0；`population.md` 只经生成器改写；
  - 锁定的划分（C1-001–C1-273、C2-01–C2-66）、筛选表、C2-01–C2-06 与 C2-65 的处置不改；
  - README 只经交互派发写入，不出现 `@test_support`、`TestCap`、`@kernel.Cap`。
- **当前应红：**
  - 契约 1 A 类第 (7) 段在 `4f36b1c` 上应当攻击成功。本圈没有运行，依据是设计 F-16 与 D-13 (i) 的读码：记录补丁里的 `_isDeleted_` 仍被豁免。
  - `m04-initial.sh` 报 `ungated 1`（TR-158，按 D-11 (iv) 在 M-04 第 (6) 步处置）。
- **完成应绿：**
  - M-04 第 (5) 步：上面「下一圈的预期」三条；
  - M-04 第 (6) 步与第 (8) 步起各步：照设计第 6 节 M-04。
<!-- lane-a end -->

<!-- lane-b begin (cycle 42) -->
## 第 42 圈 · B 路验收 · M-04 第 (2b) 步

第 42 圈 B 路验收者，Claude Opus 5.5（强度未向本角色报告），新起。按设计第 6 节「派发的补充」(2)，本文件是本路的验收结论，由主 agent 合并后拼进验收记录。本路不写状态头、验收记录、`retro.md` 与账本。

**核验对象。** 本路分支，在本角色暂存子目录的普通克隆上核验。
- 提案提交 `P` = `51a4b9b`，只改本路 `proposal.md` 与 `retro-entry.md`。
- 起点 `Q` = `2ffeee0`（本步的派发提交）。
- 步提交 `3a3c22d`、`86ee029`、`7e574dd`、`4128fcc`，都只改 `evidence/cycle-42/lane-b/`。`git diff --name-only 2ffeee0 51a4b9b` 在该目录之外 0 个文件。
- `src/` 在 `2ffeee0` 与 `4128fcc` 相同。

**读序。**
- 本角色先在 `P^` = `4128fcc` 的源码与无归类视图上写下自己的表，写成 `acceptor/01-independent.md`，单独提交为 `f7ded24`。之后才打开 `proposal.md`、`retro-entry.md`、`facts.md` 与 `probes/`。
- 偏离见「不阻塞的记录」第 6 条。

**本圈输出**在 `evidence/cycle-42/lane-b/acceptor/`：
- `01-independent.md`：读工作者材料之前的独立表；
- `probes-acc.mbt.txt`、`run-acc.sh`、`02-acc-probes-output.txt`：本角色的两条探针 A1、A2，SQLite 与隔离 PostgreSQL 各一次；
- `03-progress-at-Pparent.txt`：进度量；
- `04-worker-probes-rerun.txt`：工作者探针在干净克隆上的复跑与比对。

**结论：接受。** M-04 仍为 `开放`。`ungated-plumbing` 为 3：`m04-initial.sh` 在 `4128fcc` 上输出 `ungated 3`；本步不改 `src/`，量不变。本步的结果都成立：

1. **14 行事实。** 名单与第 41 圈 B 路「下一步要达成的结果」相同。每行写出写的对象、由谁选定与 `文件:行`，对照标出越出。本角色的独立表与 `facts.md` 第 2.4 节逐行比对：
   - 对象与由谁选定在 14 行上一致。工作者另写出两件本角色漏写的事实，本角色核对后采纳：TR-011 只按 `task_id` 过滤，可把已应用的任务改回 `success` 再应用一次（F4b）；TR-008/TR-009 的计算撞名在建调度图时被拒（`scheduler.mbt:673`–`:675`，N9）。
   - 越出标注一致的行：TR-010、TR-013（`Mutations` 分支）、TR-070–TR-072、OV-003、OV-010、OV-017 标越出；TR-009、TR-011、TR-014 无越出（TR-011 另有工作者的待定 Q1）。
   - **TR-007、TR-008、TR-012：两边不一致，以本角色一栏为准。**
     - 本角色独立表（`f7ded24`）在这三行的越出栏写了「`task_record_name` 撞实体表时」建表静默跳过、`DELETE` 落在实体表上，注明「读码推断，未运行」；第 4 节的探针建议 E-task 标「待定」。
     - 工作者在这三行写「无绑定」或「落在定义自己的任务表内」，没有这一事实。同一根因（`register` 不与实体名比对）工作者只写进了 Q2，作为 TR-014 合成事件改名的开放问题，没有落到这三行。
     - 本角色的探针 A1 只执行了 TR-012 一个入口，两库删到实体行；TR-008 仍是读码；TR-007 的 `setup` 在 SQLite 上通过，在 PostgreSQL 上报错。见「不阻塞的记录」第 1 条。
2. **三个事件变体与钩子行。**
   - 两边列出的「事件种类 × 钩子行」组合在钩子行上相同：TR-026、TR-037（Create / Delete / Update / 相关记录重评）、TR-016、TR-017（暂存命令与取消两路）、TR-010（Delete）。可达性也相同：OV-003、OV-010 与 OV-017 的 `Resolved` 路径到全部钩子行；`handle_async_return` 路径不到 TR-016，因而也不到 TR-017 的暂存命令一路。本角色独立表的 OV-017 一栏只写了 `handle_async_return` 路径；`Resolved` 路径转为 OV-003 一事写在第 3.1 节。所以两边事实相同，工作者分两栏写得更清楚。
   - 本角色另有两件，工作者没有写：伪造的交互事件经 `interaction_name` 选定发件箱的交互名过滤与 TR-016 的交互触发；`Controller::dispatch` 写 `_InteractionEvent_.result_ids_json`。见「不阻塞的记录」第 2 条。
   - 内建计算报告非目标记录事件的情形，两边一致：都是存储层为真实的写报出的事件，包括级联删除、视图成员与连接关系。本角色另写了内联外键置空的 `Update` 与跨实体视图事件（`er_storage.mbt:3781`–`:3794`、`:799`–`:825`），工作者另写了 `filtered_views.mbt` 的位置。合起来就是完整的情形清单。「事件只驱动下游重算」两边都不作为保留理由。
3. **新的越出各有探针。** 工作者的探针 F（含 F1、F2、F4b 三个对照）、N8（含对照）、N9 在本角色的干净克隆上复跑：3 个测试全过。按标签与提交的输出逐行相同，SQLite 与 PostgreSQL 去掉标签后相同（`04-worker-probes-rerun.txt`）。本角色读过探针源码，确认各条经所称的声明与路径到达：
   - F5 是声明在 `NLog` 上的 `Custom` 经 `apply_event` 返回 `Mutations`；
   - F3、F7 是异步定义的 `compute` 返回 `SyncMutations`；
   - F4 走 `complete_task_as_worker` 加 `handle_async_return`，F6 走 `Resolved`；
   - 写都经 `TestWriter`，即 `test_writer.mbt:58` 一类会跑第一阶段的路径。

   F4 中真实宿主的围栏不变、F5–F7 中围栏变成「伪造值 + 1」，与本角色独立表第 3.3 节的读码推断一致。

   有一处缺口：A1 的越出（TR-007、TR-008、TR-012）没有工作者的探针，探针是本角色补的。本角色照样接受本步，依据有三：
   - 本步交付的是事实表，作设计输入，不改产品代码；
   - 缺的是三行里的一件事实，不是行或钩子组合的遗漏；工作者已在 Q2 里提出同一根因；
   - 这件事实已由本角色的表与两库探针补齐。

   **`facts.md` 的这三行没有改正。** 派发第 (4) 步时要读本文件「不阻塞的记录」第 1 条，不能只读 `facts.md`。
4. **是否替计算写入。** 两边对 TR-008、TR-009、TR-013（替计算）与 TR-007、TR-010、TR-011、TR-012、TR-014、TR-071、TR-072（不替计算）的判定相同。TR-070 两边的事实相同，判定不同：工作者以「在某个计算的上下文里写」归替计算写入；本角色以「不由调度器或计算执行入口到达」归不替计算。按 D-19「内部状态键、定时器与围栏」，两种写法得出同一处置（键由 handle 选定、不由钉住的绑定求出，第 (6) 步加闸）。这一栏只在 D-19 P1 的排除表上有用，而 P1 的入口到不了 TR-070（它是 `ScopedSequenceHandle` 的方法，不是 `ComputationContext` 的），所以不影响下游。
5. **判断数与 B1。**
   - 工作者计 13 个判断，只把 OV-003、OV-010 并为一组。本角色逐对核对过：OV-010 经 `handle.mbt:293`–`:294` 原样转为 OV-003，到达的钩子行相同（F3、F7 与 F5 同形），孪生成立。
   - 本角色的独立表计 12 个，多并了 TR-070 与 TR-072。**以工作者的计法为准**：两者的上下文与事务一个来自调用方，一个来自 `controller` 的框架事务，「由谁选定」不同。
   - 两种计法都在上限 20 之内。
   - **B1。** (2b) 剩余 0 行。(2a) 剩余 20 行（P1 迁移组的 21 个报出减首批的 1 个，第 41 圈 B 路结论第 5 条），另有 P-22 补充结论 5 加边之后的新报出，数目在加边之前未知。
     - 按每批 20 个判断、30 行的上限：新报出为 0 时剩余 1 步；新报出使判断数超过 20 时为 2 步或更多。在加边的那一步里按实际报出重估。
     - 第 41 圈之后估剩余 2 步（(2a) 1 步、(2b) 1 步），本步用了其中 1 步。剩余下限 1 步，落在第 7 节的区间之内，不提请复评。

`population.md`、`population-additions.md`、`test-changes.md`、`evidence/cycle-6/`、`src/` 都未改。

**对上一圈预期的核对**（第 41 圈 B 路验收结论「下一圈 B 路的预期」）：
1. 「第 (2b) 步的事实表覆盖 14 行，每行有写入对象、由谁选定与 `文件:行`；验收者的独立表与之在越出标注上逐行一致（标「待定」的行按事实一致计）」：**覆盖命中；越出标注 11 行命中，TR-007、TR-008、TR-012 三行未命中**（结论第 1 条，「不阻塞的记录」第 1 条）。
   - 本角色在这三行写了表名可撞实体表这一事实（读码推断，探针建议标「待定」），工作者在这三行没有写，也没有标「待定」。
   - 工作者在 Q2 里提出了同一根因，所以算作把根因留成了开放问题，但没有落到行上。按预期的字面，这三行不按一致计。
2. 「OV-003、OV-010、OV-017 三个事件变体经钩子引起的框架表写入，两边列出的「事件种类 × 钩子行」组合相同」：**命中**（结论第 2 条）。本角色多写的两件不是钩子行，另记。

**预计投入**：
- 工作者预计 30–60 分钟，实际约 24 分钟：快进 01:19:09，提案提交 01:42:30。
- 验收者预计 40–60 分钟，实际约 21 分钟（低于预计）。开始时刻没有用 `date` 记下，下限是提案提交的 01:42:30；独立表提交 `f7ded24` 在 01:52:26；顾问之后、最后一次提交之前，`date` 读到 02:03。普通克隆里工作者探针一次约 13 秒，本角色探针一次约 1 分钟（含编译）。

## 未闭合缺陷

本圈没有阻塞本步的缺陷，没有缺陷卡片。本步不改产品代码；交付的事实表与探针在干净克隆上都复现了。A1 执行的是一处新的越出，按本步的写法（同第 41 圈 N5–N7）记为事实，列入「门禁」的当前应红，由后续步处置。

### 已核验并锁定保留的条目

- 第 41 圈及以前锁定的照旧。本步不是裁定步，没有新锁定的人口行。
- 本步 14 行事实按本步的用途核验通过，TR-007、TR-008、TR-012 三行的对照栏以本角色一栏为准。它们是 M-04 第 (3)–(6) 步的设计输入，按设计第 6 节「事实表的用途」，不作为 M-04 末裁定的已锁定依据。

### 不阻塞的记录

1. **A1：异步任务表名可以是实体表（TR-007、TR-008、TR-012）。**
   - 事实：`resolve_task_table_name` 在 `AsyncConfig.task_record_name` 非空时直接用它（`ddl.mbt:9`–`:11`）。`Schema` 只查它是合法标识符（`src/core/schema.mbt:1887`–`:1891`），`register` 只查它没被另一条异步定义占用（`engine.mbt:46`–`:56`）。没有一处把它与实体或关系的物理表比对，实体 `Tk` 的物理表名就是 `Tk`（`readable_physical_identifier("", name)`，`table_map.mbt:370`）。
   - 探针 A1（`02-acc-probes-output.txt`）：实体 `Tk` 有 `status` 列，三行 `pending`、`done`、`success`；异步定义 `g_tk` 的 `task_record_name = "Tk"`。
     - 公开的 `invalidate_unapplied_tasks(ctrl, "g_tk", All)`（TR-012，不要能力）返回 `removed=2`，`Tk` 只剩 `t2/done`；
     - 对照（默认任务表 `_AsyncTask_g_tk`）删 0 行，`Tk` 三行都在；
     - 两库的 `removed` 与剩余行相同。`setup`（TR-007）两库不同：SQLite 上通过；PostgreSQL 上报 `42703 column "freshness_key" does not exist`。报错的语句没有在输出里显示；按读码，可能是 `IF NOT EXISTS` 跳过建表之后，任务表的索引语句（`ddl.mbt:156` 起，含 `freshness_key`）落在实体表上，这一点未核实。探针忽略这个错误继续执行：实体表已由同一次 `setup` 建好，所以造行与 `DELETE` 照常执行。
     - 所以「这一组合能建成」在 SQLite 上无条件成立，在 PostgreSQL 上要调用方忽略 `setup` 的错误。
   - 同一条 `DELETE` 也由 TR-008 在计算同步出值时执行，条件是目标不是 `Property`/`Properties`；这两种目标的 `DELETE` 要求 `host_record_id` 列，实体表没有这一列时 SQL 报错（`engine.mbt:122`–`:143`，读码，未运行）。TR-014 的终态清理先按 `freshness_key` 列查活行（`:947`–`:975`），实体表没有这一列时报错，删不到实体行（读码，未运行）。
   - 基线：`ddl.mbt` 自 `0a81e35` 未改，`engine.mbt` 只改了能力实参与访问器，所以基线上同样成立（读码，未在基线上运行）。
   - D-12 在第 (4) 步把异步定义钉到 schema 的绑定，但绑定的 `async_config.task_record_name` 仍是同一个未比对的名字，单靠钉住不能关闭这条路。处置交主 agent 排进第 (4) 步，见「下一步要达成的结果」的结转。
   - 回答了工作者的 Q2：这一组合能建成（在 PostgreSQL 上有上面的条件），后果比 Q2 设想的事件改名更直接。
2. **伪造的交互事件与 `result_ids_json`（OV-003 → TR-026、TR-016；非钩子的写）。**
   - 探针 A2：发件箱规格限定 `interaction_names=["Pay"]`。应用计算交出伪造的 `Create Ord`，单独交出时 `_Outbox_` 0 行；同时再交一条伪造的交互事件（`record_name` 为交互事件实体，`interaction_name = "Pay"`）时，`_Outbox_` 落一行 `topic=ord.pay`、`interaction=Pay`。两种情形都没有派发任何交互，库里也没有 `Ord` 行。两库相同。
   - 读码：TR-016 的 `collect_tx_interaction_names`（`external_process.mbt:803`–`:830`）读同样的事件，命中 `trigger_interaction_names` 即触发（`:1099`–`:1106`、`:1150`）。
   - 读码：`Controller::dispatch` 在 `TransactionalAudit(capture_result_ids=true)` 下把本事务各事件的 `record_id` 写进交互事件行的 `result_ids_json`（`controller.mbt:3622`–`:3657`），伪造事件的 id 也在其中。这不是钩子行，任务文件 P-4 补充结论八没有列出，第 (5) 步定 R-10 的判据时要一并覆盖。
3. **工作者的三个问题**（`facts.md` 第 6 节），事实本角色都核对过，交主 agent：
   - Q1：TR-011 能把已应用的任务改回 `success` 再应用（F4b）。属 worker 协议的设计问题，按「对话边界」定。
   - Q2：已由 A1 回答（第 1 条）。
   - Q3：`compute_batch_incremental` 是第四条事件通道（TR-055、TR-079、HX-069）。本角色独立表第 3.1 节同样记了它，并记了迁移重算对 `Mutations` 的原样收下（`recompute_executor.mbt:2854`–`:2857`）。两者都要在第 (5) 步的 R-10 判据里覆盖。
4. **P1 本步没有跑。** 工作者的理由成立：本步的写都经 trait 派发或公开入口到达，正是 N-55 所说 P1 看不见的边。第 41 圈的门禁写的是「本步若运行 P1」，所以不运行不违反门禁。
5. **内容条件与结构条件（工作者一侧）：成立。**
   - 提案提交只改两个文件，步提交的标题只写步编号、「补正」「探针在步提交上重跑」与「行见」。
   - `proposal.md` 与 `retro-entry.md` 里没有一行人口编号带归类、处置、依据或写集，只有总数「14 行」「13 个判断」，也没有按类别的分项计数。`retro-entry.md`「顾问」一段说「一种事件通道的到达路径」「一组孪生」，不写编号。
   - 这一判断是本角色在独立提交之后通读两份文件作出的。
6. **本角色的读序偏离。** 设计契约 1 C 类「读入步骤」之前，第一条命令里就运行了 `git log --oneline -5`，派发说明要求的「先读读入步骤再运行 git 命令」没有做到。由此看到本步五个提交的标题。另外为核对步提交的范围运行了 `git diff --name-only 2ffeee0 51a4b9b^`，看到工作者证据的文件名。两件都写在独立表开头。
   - 这些输出里没有任何一行的对象、由谁选定或越出。没有打开 `population.md` 带归类栏的行（事实取自 `regen.sh 4128fcc` 的 `view.md`），也没有打开工作者的文件。性质与第 40 圈 B 路相同（标题与文件名），比第 41 圈轻。
   - 「结构条件」两条按字面成立。偏离的是「读入步骤」第 1 步对取数命令的限制。
   - 本角色的判断：不构成独立性条件不成立，不计入回退条件 (iii)，计数仍为 1。这是第三次由验收者自己裁定自己的偏离，**交主 agent，并请下一次复评一并核对**。
   - 原因：本角色在读设计的同一条命令里顺带看了工作树状态，`git log --oneline` 是习惯性的取数。这次派发里已有的提醒没有挡住这一点。

## 根因与范围

本圈没有阻塞本步的缺陷。下面是对抗性核对的范围与结果。

**判据**：
- 第 41 圈 B 路验收结论「下一步要达成的结果」与两条预期；
- 设计 D-04「所写对象与写集」、D-12、D-13 (iii)、D-19（含「内部状态键、定时器与围栏」）、R-10；任务文件 P-4 补充结论六、七、八；
- 契约 1 C 类「独立性的可核对条件」「工作者提案的位置」「验收者的读入步骤」「内容条件的补充」；
- 第 6 节 M-02 一段「M-04 第 (2b) 步」、复评 c23 与复评 c36 的补充、「派发的补充」(2)。

**逐项结果**：
1. **独立表与工作者的表：成立，三行以本角色一栏为准**（结论第 1 条）。本角色抽查了工作者引用的 `文件:行` 共 22 处，都指向所述内容：
   - `scheduler.mbt:1534`–`:1540`、`:2206`–`:2221`、`:2373`、`:674`；
   - `handle.mbt:183`–`:186`、`:293`–`:294`、`:351`–`:352`；
   - `engine.mbt:45`、`:114`、`:326`–`:337`、`:528`、`:826`–`:832`、`:850`–`:864`、`:1126`–`:1137`、`:1247`–`:1261`；
   - `external_process.mbt:1215`–`:1219`、`:1380`；
   - `scheduled_trigger.mbt:1066`、`:1069`–`:1070`；
   - `scoped_sequence.mbt:1816`、`:2323`；
   - `src/core/schema.mbt:1887`。
2. **事件 × 钩子行：成立**（结论第 2 条）。另记两件（「不阻塞的记录」第 2 条）。
3. **新越出的探针：成立**（结论第 3 条）。工作者的探针与本角色的 A1、A2 都放在仓库外的副本里加测试文件运行，不改 `src/`，各有对照。
4. **同类核查。** A1 的同类：物理表名来自配置、又不与 schema 的表比对的地方。本角色只查了 `task_record_name`。实体名本身能否等于框架表名（`_Outbox_`、`_ScheduledTrigger_`、`_RealDictionary_`、`_AsyncTask_*`）没有查，写进结转，由第 (4) 步用命令普查。
5. **孪生与 B1：成立**（结论第 5 条）。
6. **结构条件与内容条件（工作者一侧）：成立**（「不阻塞的记录」第 5 条）。
7. **判断上限 20 的回退条件。**
   - (i)：本步 13 个判断，超过 12 送验收，首验接受，不触发。
   - (ii)：首验接受，阻塞卡片 0，不使累计量变差。
   - (iii)：本角色判为不计入，计数仍为 1。这是第三次自裁定，交主 agent 与复评核对（「不阻塞的记录」第 6 条）。
8. **范围：成立。** 本路只写 `evidence/cycle-42/lane-b/`。不改 `src/`，按「验收的范围」不建测试道、不运行 `ci.sh`。

**没有重跑的**：`ci.sh` 与测试道（本步不改 `src/`）；`regen.sh` 只为取无归类视图跑过一次（`population.md: identical to 4128fcc`，`violations 0`）；`carry/run.sh`、链的正对照与 B (7)（`population.md`、`evidence/cycle-6/` 与链脚本都未改）。

## 下一步要达成的结果

**B 路的下一步：M-04 第 (2a) 步第三批**（主 agent 已在 `next-step` 排定），同一步里先按任务文件 P-22 补充结论 5 给 P1 的边表加上 trait 派发的边。第三批的行名单以加边后的 P1 输出为准。可以与另一里程碑的步或 A 路的第 (4) 步配对；不与第 (6) 步并行，因为第 (6) 步要等第 (2a) 步全部接受。Opus 5.5 high。

- **加边（派生档，先于第三批）。**
  - 不变量：P1 的边表含从 trait 方法调用点到各内核实现的边，覆盖第 41 圈 B 路 `acceptor/07-trait-dispatch-reached.txt` 列出的两类派发点：钩子方法与计算 handle 的方法。
  - 判定：加边前后各跑一次 P1。加边后，第 41 圈记为「到达未报出」的派发点中，实现含写汇点的要么成为报出，要么成为写声明，要么进排除表，三者之一。正对照：`schedule_timer` 经 `on_schedule_timer` 到达 TR-036 被报出或停止。输入表在运行的提交上重新派生并过 `stale_check.py`。
  - 新定义先试跑一条，照常适用。
- **第三批。** 加边后 P1 的报出中，首批、第二批与本步 (2b) 的 14 行之外的写声明与停止点，加 P1 迁移组余下的 20 个报出；超过 20 个判断或 30 行的移到下一批。判定标准同第 41 圈 B 路「下一步要达成的结果」的 (2a) 部分：请求部分、由谁选定、`文件:行`、越出标注、非替计算写入的写明人口行，新越出各有探针与对照。
- **完成条件。** 加边的前后对照与正对照在本步提交上运行过；第三批的事实交出；判断数按第 6 节写出，孪生由验收者逐对核对；验收者先在单独的提交里写自己的表。
- **交给主 agent 的事项**（不是工作者的完成条件）：
  - **A1 的处置**（「不阻塞的记录」第 1 条）：派发 A 路第 (4) 步（D-12）时写进该步，作为红测试的候选。要成立的是：异步任务表名不得等于任何实体、关系或框架表的物理名，由 `register`、`Schema::compile` 或 D-12 的绑定对照在任何 DDL 之前拒绝，两库相同，`Tk` 的行不动。A1 的两库探针可直接移作红测试。同时用命令普查实体名能否等于框架表名（`根因与范围` 第 4 条）。修时按 escaped-defect 协议红先，并在 `docs/escaped-defects/` 登记。
  - **第 (5) 步（R-10）的判据要覆盖**：OV-003、OV-010、OV-017 的两条路径；`compute_batch_incremental` 与迁移重算两条同类通道（Q3）；伪造的交互事件对发件箱交互名过滤与 TR-016 交互触发的作用（A2）；`_InteractionEvent_.result_ids_json`。正对照用本步 2.2 节与本角色独立表 3.2 节合起来的内建非目标事件情形（级联、视图、连接关系、内联外键置空、跨实体视图、自动建宿主），这些合法输出都应当通过。
  - 工作者的 Q1（TR-011 重放已应用的任务）按「对话边界」定。
  - 本角色读序偏离的计数（「不阻塞的记录」第 6 条），交下一次复评，与第 40、41 圈的两次一并核对。
- **M-04 后续步的结转**（在第 (5)(6) 步与 B3 的派发里写进该步，不是下一步的完成条件）：
  - **第 (5) 步**：F5、F3、F7、F4、F6 与 A2 是事件通道的红测试候选，F1、F2、F4b 与 A2 的对照是正对照候选。
  - **第 (6) 步的 P2**：N8（TR-070–TR-072 的序列计数器）补进第 41 圈 B 路结转的名单，按 D-19「内部状态键」一条，各有红测试与正对照（N8-control）。
  - **B3 的 P1 前提**：第 41 圈 B 路所列照旧。本步的写全部经 trait 派发或公开入口到达，加边之后应能在 P1 里看到 TR-008–TR-010、TR-016、TR-017、TR-026、TR-037 的到达。
- **从第 40、41 圈带过来、仍然有效的事项**：账本 N-52 (1)(3)(4)(5)；第 41 圈 B 路结转的第 (6) 步 P2 名单与 B3 的 P1 前提。条文见账本与 `evidence/cycle-41/lane-b/acceptance.md`「下一步要达成的结果」，本圈不变。

**下一圈 B 路的预期**（二元可判）：
1. 加边之后的 P1 在该步提交上报出或停止于 `on_schedule_timer` 的实现（TR-036），加边之前不报出。
2. 第三批的事实表覆盖加边后 P1 名单里本批应做的全部行（或主 agent 另排的名单），验收者的独立表与之在越出标注上逐行一致（标「待定」的行按事实一致计）。

**预计投入**：工作者 40–70 分钟（加边是新定义，要试跑），验收者 40–60 分钟。

## 门禁

- **不得退化**（本路各步的提交上）：
  - 第 41 圈 B 路门禁的九条原样保留（`evidence/cycle-41/lane-b/acceptance.md`「门禁」）；
  - 本步的探针 `evidence/cycle-42/lane-b/probes/run.sh` 在 `src/` 未改的提交上输出不变（F0–F7 与 F4b、N8、N8-control、N9），按标签比较；
  - 本角色的探针 `evidence/cycle-42/lane-b/acceptor/run-acc.sh` 同样不变（A1、A1-control、A2），按标签比较。PostgreSQL 的多行 `raised:` 文本不带标签，会与别的输出交错，不计入比较。
- **当前应红**：
  - `m04-initial.sh` 报出的 3 个符号不带 `@kernel.Cap`；
  - 第 41 圈的 N5、N6、N7、E3u、E3k；
  - 本步 F3–F7 的伪造事件引起 `_Outbox_`、`_ScheduledTrigger_`、宿主围栏与任务行的写；N8 的伪造 spec 推进声明序列；A1 的任务作废删除实体行；A2 的伪造交互事件满足发件箱过滤。
- **完成应绿**：
  - M-04 其余各步到 M-07，照设计第 6 节；
  - 第 (4) 步：A1 在修复后于任何 DDL 之前被拒（任务表名与实体表同名时 `register` 或 `compile` 失败关闭），两库相同，`Tk` 三行不动。今天 PostgreSQL 上 `setup` 已经报错，所以「`setup` 报错」不能作判定。A1-control 照常通过；
  - 第 (5) 步：上面列出的事件通道红测试转绿，内建非目标事件的正对照通过；
  - 第 (6) 步：P2 含 N8 与第 41 圈结转的名单；加闸名单的方法带 `@kernel.Cap`；
  - M-07 第 (2) 步若要在改过的树上完整生成 `population.md` 或运行 `disposition.py check`，由该步补上手段（账本 N-52 (1)）。
<!-- lane-b end -->
