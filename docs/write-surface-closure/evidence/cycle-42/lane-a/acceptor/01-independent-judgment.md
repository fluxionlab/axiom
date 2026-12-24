# 第 42 圈 A 路验收者的独立判断（M-04 第 (4) 步，D-12）

写于读工作者的提案、步提交说明与证据之前，单独提交。

## 读入步骤所用的提交号（契约 1 C 类「验收者的读入步骤」）

1. 取提交号，只用 `--format=%h`：
   - 提案提交 `P` = `257bc86`（`git log --format=%h -n1 -- docs/write-surface-closure/evidence/cycle-42/lane-a/proposal.md`）；
   - 起点 `Q` = `c8edb4e`（本步的派发提交）；
   - `Q..P^` 的提交：`c3b0d89`、`1b09462`、`e364c6b`、`d2ccdf5`、`4f36b1c`；改 `src/` 的是 `c3b0d89`（只加红测试）、`1b09462`（修复）、`4f36b1c`（只改一个新测试文件）；
   - `P^` = `4f36b1c`，第一个步提交的父提交 = `c8edb4e`。
2. 判据：`P^` 上的验收记录 A 路一节（与工作树相同）、设计 D-11、D-12、F-15、契约 1 A 类第 (6) 段、B (5)「D-12 新增的四个符号」、B (7)、第 6 节 M-04 (4)。
3. 事实：`P^` 的 `src/`；本步不是裁定步，不生成无归类视图。
4. 本文件提交之后才读提案、步提交说明与工作者的证据。

**如实记录。**
- 为取得各提交改了哪些文件，运行过 `git diff --name-only <c>^ <c>`。输出里有工作者证据的文件名，含 `proposal.md`、`retro-entry.md`；只看到了名字。
- 由此知道：提案文件第一次提交在 `d2ccdf5`，早于最后一个改 `src/` 的提交 `4f36b1c`，所以 `P^` 上已有提案；`P` 除提案与工作者条目外还改了证据、`population-additions.md`、`test-changes.md` 与台账条目。「结构条件」的适用范围是裁定步，本步不是，所以这不算偏离，记在验收结论里。
- `06-new-pub-lines.sh` 的输出给出了四个新符号对到的行号 HX-140–HX-143，只有编号；这四行的内容、`test-changes.md` 的差异与台账条目，本文件提交前没有打开。
- 读了 `src/` 的差异与两个新测试文件全文（核验对象），以及设计的证据 `evidence/d3/01`–`03`、`04`（F-15 三份清单的命令）。

## 判断

所有运行在本角色暂存子目录的干净克隆上（`4f36b1c`，与 `257bc86` 的 `src/` 相同）；输出都在本目录。

1. **契约 1 A 类第 (6) 段的红转绿。成立。**
   - 在只加了红测试的 `c3b0d89` 的工作副本上对 `c8edb4e` 运行 `escape-proof.sh src/async_computations`：native、js 都是 66 测 3 败，`red [test-failure]`。三处失败都在目标断言上，都是 `(false, 1) != (true, 0)`：上下文写、`SyncEntityRecords`、未挂接的引擎应用结果（`escape-red-native.txt`、`escape-red-js.txt`）。
   - 在 `4f36b1c` 上同一包：两个目标 67/67，`green`（`escape-green-*.txt`）。
   - 用 `4f36b1c` 的测试对 `c8edb4e` 再跑一次：67 测 4 败，第四个是修复提交里加的「引擎持有自己的目标副本」（`escape-final-tests-on-c8edb4e-*.txt`）。
2. **模块之外的对照（A 类第 (6) 段原文是模块之外的攻击）。成立。** 本角色自写 `outsider42.py`：
   - 在 `4f36b1c` 上两个目标都是 x 包 4/4、y 包 2/2。A6a 两种写法 `setup` 报 `Unsupported`，Acct 0 行；A6b `handle_async_return` 报 `InvalidConfiguration`，Acct 0 行；A6c 经新入口 `register_declared_computation` 交一个报 Acct 的应用 handle，解析时被拒。
   - 两个对照：C1 已声明的异步计算照常挂接、完成、应用结果，写入 Shadow 1 行；C2 同一新入口报已声明的异步目标，解析通过。
   - 在 `c8edb4e` 上，三条攻击都写入 Acct 1 行（三个测试失败，C1 通过）；y 包因入口不存在而编译失败（`outsider42-*.txt`）。
3. **修复的判别力。成立。** `mutations.py` 的 8 个变体都被至少一个新测试抓到（`mutations-native.txt`）：
   - N1 解析时不对照 schema；
   - N2 `handle_async_return` 不对照；
   - N3 `register` 不复制目标；
   - N4 包装的 `id()` 改为转发（第 41 圈的 M7）——这次被抓到，补上了上一圈「不阻塞的记录」第 1 条；
   - N5 对照后不包装；
   - N6 钉住时不复制目标；
   - N7 不要求 `async_config`；
   - N8 对照用常量键而不是定义的目标。
4. **读码。与 D-12 相符。**
   - `resolve_schema_handles` 对按声明交来的 handle 读一次目标与 id，要求 schema 有规范键相同且带 `async_config` 的绑定，否则 `RuntimeError::Unsupported`；通过后放进 `PinnedHandle`，`target()` 每次返回副本。
   - `register` 用 `owned_copy` 复制目标；`attach` 只调 `register_declared_computation`，不再铸造；`handle_async_return` 在 `require_entry` 之后、任何写之前对照 schema。
   - 两种键的写法：`ComputationTarget::source_key` 对属性去重，`BindingTarget::canonical_key` 不去重；`Schema::compile` 拒绝 `Properties` 目标里重复的属性（`src/core/compile.mbt:724`），所以两者对合法 schema 给出相同的键。
5. **B (7) 上溯。成立。**
   - 第 (2a0) 步的 `trace.sh`，docs 取 `c8edb4e`。`4f36b1c` 上铸造点 358，原始检索 358，相等；`c8edb4e` 上 359。
   - 唯一减少的一处所在函数是 `AsyncComputationEngine::attach`：两份 `mint-sites.tsv` 按所在函数排序后只差这一行，`functions.tsv` 只差 `attach`。
   - 不在人口文件里的公开函数只剩 `ManagedRuntime::close`、`Controller::build_source_map`；`@kernel.Cap` 的「其他」形态 0，参数声明 67 不变（`b7-4f36b1c/`、`b7-c8edb4e/`）。
6. **F-15 的三份清单。本角色在两棵树上用 `evidence/d3/01`–`03` 的命令重新派生**（`f15-own-c8edb4e.txt`、`f15-own-4f36b1c.txt`），差异如下：
   - handle 来源：`resolve_schema_handles` 仍是三处入列（直接、按声明、工厂）；加闸入口的非测试调用方从 2 行减为 1 行，去掉的是 `engine.mbt` 的 `attach`，留下的是 `Controller::register_computation` 的转交；`register_declared_*` 的非测试调用方只有引擎的 `attach`。
   - 铸造点：359 → 358，见第 5 条。
   - 定属主的位置：9 行，位置与形态不变；`engine.mbt` 那一处取自引擎自己的副本，并已在应用前对照 schema。
   - 非内部 `.mbti` 中含 `&ComputationHandle` 的行：27 → 29，新增的两行是两个按声明注册的入口，都在解析时对照 schema 并钉住，处置与 D-11 (ii) 的「按声明注册」一项相同。
7. **B (5)。** `06-new-pub-lines.sh 4f36b1c` 缺失 0；新增的 pub 行 79 → 83，正是四个新符号，各对到 `population-additions.md` 的一行（行的内容在读入步骤第 4 步核对）。
8. **不得退化。成立。**
   - `ci.sh` 退出码 0，82 / 857 / 824（native、js 各 +8，即两个新文件的 4 + 4 个测试），之后工作树无差异（`ci-summary.txt`）。
   - 第 38 圈 `gates.sh` 与第 41 圈 `gates38-on-ef32873.txt` 比：只差暂存路径、本步四行 `.mbti` 与随之移动的行号、两个新测试文件，`06` MISSING 0（`gates38-on-4f36b1c.txt`）。
   - `outsider_ts.py`、`outsider41.py` 两个目标各 4/4；第 34 圈 `outsider.py`（只改工作目录的副本）两个目标 13 例失败 0。
   - `body_cmp.py aefaae5 4f36b1c` 与第 41 圈的输出逐字节相同。
   - `07-ungated-storage-symbols.sh` 为 0；`m04-initial.sh` 报 `ungated 1`，只剩 TR-158。
   - 既有测试文件本步一个未改（`gates.sh` 测试文件一节只多两个新文件），所以没有第二类单元；两个新文件不播种数据，不出现 `test_writer`、`create_fact`、`TestCap`。
9. **进度量。** `ungated-plumbing(down)` 仍为 1：本步的新符号不属处置为加闸的管道符号，本步不改变这个量。

**独立判断的结论（待读提案后核对）：** 上一圈「下一圈的预期」三条都命中，「下一步要达成的结果」第 1–5 条在 `src/` 与命令上成立；第 3 条中清单的处置、第 4 条中行的内容、台账条目与 `test-changes.md` 的改动，在读入步骤第 4 步核对。
