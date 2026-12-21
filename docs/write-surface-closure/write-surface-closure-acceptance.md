# 验收记录

本文件每圈由验收者覆盖写入。本版是第 36 圈（2026-12-21），单路，M-04 第 (2) 步。第 35 圈的验收记录在 `3f02809` 的本文件，下文称「上一版记录」。按设计契约 1 C 类「工作者提案的位置」，本圈的工作者提案在 `evidence/cycle-36/proposal.md`，本文件不保留提案段。

第 36 圈验收者，Claude Opus 5.5 high（新起）。
- **核验对象。** 任务分支 `b856eaa`，在本角色暂存子目录的干净克隆上核验；`src/` 与 `README.mbt.md` 与步提交 `f1e0dd4` 相同。
  - 提交号按读入步骤第 1 步取得：`P` = `c78d7a9`（只改 `retro.md` 与 `evidence/cycle-36/proposal.md`），`Q` = `3f02809`；`$Q..$P^` 中改 `src/` 或 `README.mbt.md` 的只有步提交 `f1e0dd4`，父提交 `902f660`。证据提交 `00e3547`、`7d3fc67`；`b856eaa` 是主 agent 的派发记录，只改 `retro.md` 与 `evidence/process-review-2/`。步提交不改验收记录。
- **读序（如实记录）。**
  - 判据取自上一版记录「下一步要达成的结果」、设计 D-04、R-07（第 179 行）、契约 1 B (3)(4)(5)(7)、A 类第 (5) 段、契约 3 B 类与 C 类。
  - 取提交号时用了 `git log --format='%h %ci %s'` 与 `git diff --name-only <提交>^ <提交>`，看到了工作者提交的标题与文件名 `r07-branch-1.md`，没有看到内容。读入步骤对裁定步禁止这一写法；本步是代码步，但 R-07 的判定是语义判断，所以记下。
  - 其中一条标题写着「R-07 judgment under the narrower reading」，所以本角色写独立判定之前，已经知道工作者取了某种「较窄」的读法。逐处的事实栏不受影响。「内核之外的包」取窄义这一选择，则不能算两份独立判断。这次偏离是否计入设计第 6 节「判断上限 20」的回退条件 (iii)，交给复评。
  - 然后读了步提交的源码与 `.mbti` 差异，跑了 `ci.sh`、`m04-initial.sh`，在步提交的源码上自己列了两个符号的 21 处测试调用并逐处判定，写成 `evidence/cycle-36/acceptor/01-r07-independent.md`，单独提交为 `3789bba`。
  - 之后才打开 `r07-branch-1.md`、`test-changes.md` 的差异、`proposal.md` 与本圈 `retro.md` 条目；`gates.sh` 与各模块之外的对照在此之后运行。这些都是确定性命令，结果不依赖读者。
- **本圈输出**在 `evidence/cycle-36/acceptor/`：
  - `01-r07-independent.md` 是读工作者材料之前写下的 R-07 判定；
  - `outsider-own.py` 是本角色自写的模块之外的对照，输出在 `03-outsider-own.txt`；
  - `02-checks.txt` 是其余命令与输出。

**结论：提请复评。M-04 仍为 `开放`；第 (2) 步要成立的结果全部成立。**
- 两个符号在 `.mbti` 中的签名都带 `@kernel.Cap`；`.mbti` 的差异只有这 2 行。
- `m04-initial.sh` 在 `f1e0dd4` 上输出 `ungated 3`（`902f660` 上 5）。
- 「门禁」一节的「不得退化」全部成立；`ci.sh` 退出码 0，测试数 82 / 842 / 809，未变。
- R-07 第一个分支：21 处的事实栏（包、单元、是否在回调之内、角色）由本角色独立得出，与工作者逐处一致。按「内核之外的包」取窄义，触发 1 个单元，不触发 20 处；按宽义，21 处都不触发。读法这一项不算两份独立判断，理由见「读序」第 2 条。
- **提请复评的原因。**
  - 第一个问题是「内核之外的包」取哪种读法。它在设计里两种用法都有，本圈取窄义；而且读法定了，下一个问题才有没有（宽义下没有第二类单元）。
  - 按窄义，触发的单元转入了第二类。但契约 3 C 类的三种处置（迁到交互派发、留在测试支撑入口、随写面删除）都是对被删除的符号写的，对只加闸的符号三种都不逐字适用，所以 `test-changes.md` 里这一行的处置写「待独立评审」。
  - 这两项都属改冻结项（任务文件「何时复评」情形③）。工作者的提案第 10 条也请复评裁定。
  - M-04 第 (3) 步的两个符号在根包测试里还有 13 处调用（`register_computation(` 8 处、`register_handle(` 5 处，`02-checks.txt` 末节），所以口径最好在第 (3) 步之前定下来。
  - 主 agent 已把第 37 圈的评审排在第 (2a) 步之前（账本 N-50），本项可以并入那次评审。

**对上一圈三条预期的核对：**
1. 「`m04-initial.sh` 的输出由 5 变为 3」：**命中**（`02-checks.txt`「m04-initial.sh」一节）。
2. 「`ci.sh` 退出码 0；测试数若有变化，逐个说明」：**命中**，退出码 0，82 / 842 / 809，没有变化。
3. 「首验接受」：**未命中**。本步要成立的结果都成立，没有退回；结论是「提请复评」，原因是 R-07 分支在本步第一次触发，暴露了契约 3 C 类的措辞缺口。这条预期没有考虑到这种情况。

**预计投入**：工作者 30–60 分钟，实际约 19 分钟（主 agent 派发记录里执行环境报告的墙钟）。验收者 30–50 分钟，实际约 17 分钟（派发提交 21:01 到本圈最后一次提交，约 21:18；`ci.sh` 在干净克隆上 21:02:47–21:05:27，约 2 分 40 秒）。两侧都低于预计，前两条预期命中。

## 未闭合缺陷

本圈没有实现缺陷，也没有阻塞的卡片。

### 已核验并锁定保留的条目

- 第 35 圈及以前锁定的照旧，以上一版记录为准。本步不改 `population.md`、`population-additions.md` 与 `evidence/cycle-6/`（`regen.sh f1e0dd4` 逐字节相同，违反 0）。
- 本步不是裁定步，没有新锁定的人口行。
- `test-changes.md` 第一类「M-04 第 (2) 步」一节：11 个文件、21 处，与本角色按文件列出的调用处一致（`01-r07-independent.md` 的表）。
- R-07 第一个分支对这两个符号的判定：锁定的是 21 处的事实栏（文件:行、包、单元、是否在回调或测试 handle 之内、被测对象还是夹具），`evidence/cycle-36/r07-branch-1.md` 与 `01-r07-independent.md` 一致。「触发」一栏不锁定：它按窄义成立，读法待复评裁定。

### 未完成（不是缺陷）

1. **第二类单元 `run_computation_context_encapsulation_negative_suite`（根包 `src/v2_patch_and_rsm_contracts_test.mbt`）的处置。** 它在 `test-changes.md` 第二类「M-04 第 (2) 步」一节登记了单元、行范围、调用位置与涉及的断言组，处置写「待独立评审」。处置要等复评给出口径，见「下一步要达成的结果」。
   - 本角色对照基线 `e225a67` 原文的看法：基线上这一支（`forbid_non_internal_dict`）断言 `Custom` 回调以非 `__axiom_` 键调用 `set_internal_state` 时派发报 `DerivedFieldWriteForbidden`，并且 `user_namespace_key` 没有值。
   - 加闸以后，应用的回调已经调不到这个方法，`03-outsider-own.txt` 显示模块之外编译失败。但这项校验（`require_internal_state_key`，`src/runtime/protocol.mbt:444`）仍是内核方法的行为，内建计算经 `agg_common.mbt` 的 `set_internal_state_in_tx` 走到它。
   - 在本树的测试与可执行文档里，它是唯一断言这项校验会拒绝的单元：另外三个受同一校验的方法在测试里没有调用，`set_internal_state` 其余 7 处测试调用的键都以 `__axiom_` 开头。7 处的键，本角色逐处核对了字面值、助手函数与前缀的构造位置（`02-checks.txt` 末节）。
   - 本步只给它加了一个能力实参，断言未改，反向还原后与基线逐字节相同。这个看法不替复评定口径。

### 不阻塞的记录

1. **新增铸造点 8 处。** 非测试、非内部源码中的铸造实参由 350 增到 358（`02-checks.txt`「contract 1 B (7)」一节与末节）。
   - 此前不是铸造点、本步才成为铸造点的函数有三个（逐函数核对，`02-checks.txt` 末节）：
     - 公开的 `ScopedSequenceHandle::reserve_sequence_range`，人口行 TR-071，M-04 末；
     - 私有的 `set_internal_state_in_tx`（`agg_common.mbt:2922`），被 `agg_common`、`extremum`、`keyed_projection`、`real_time`、`state_machine`、`transform` 里的 14 处调用；
     - `Scheduler::initialize_all_with_async_hooks`。它自己带能力参数，所以上溯停在它的调用方，那些调用方已经铸造。
   - 其余新增的铸造都落在 `902f660` 上已经铸造的函数里。
   - 契约 1 B (7) 要求：从每个铸造点上溯到的最近一个不带能力参数的公开函数，都要在人口里有一行。上一版记录第 5 条已经把这次上溯交给 M-04 第 3 步与 M-07 的派生（`population.md` 第 917 行）。本条只补上这次新增的起点，本角色没有逐个上溯。
2. **内部字典状态在本步之后还没有关完。** 同一类型上受同一校验的 `lock_internal_state`、`atomic_compare_and_set_internal_state`、`atomic_increment_internal_state`（TR-146、TR-148、TR-149）仍是公开的，也不带能力参数。按设计第 6 节，它们在第 (2a) 步读清写入对象，判为加闸的在第 (6) 步处置；本步不包括它们。
   - 步提交 `f1e0dd4` 的提交说明写了「code outside the module can no longer … write internal dictionary state」，这句说多了。工作者在提案第 9 条已经指出，提交未改写。
   - REQ-11 与提交信息有关的只是术语，这一句不涉及术语，只记下供 M-07 写 PR 描述时注意。
3. **文档注释。** 两个符号的文档注释没有提到能力参数，与上一版记录第 2 条同类，由 M-07 处理（REQ-08）。
4. **单元名称。** 触发的单元的测试名是「unauthorized writes from Property and Entity Custom callbacks raise DerivedFieldWriteForbidden」。对 `set_internal_state` 这一支，应用一侧现在是编译期就失败，不再是运行期报错。名称怎样处理随上面的处置一起定。

## 根因与范围

本圈没有缺陷，不需要逃逸证明与同类普查。下面是对抗性核对的范围与逐条结果。

**判据。**
- 上一版记录「下一步要达成的结果」第 1–6 条与完成条件；
- 设计 D-04、R-07；契约 1 B (3)(4)(5)(7)、A 类第 (5) 段；契约 3 B 类第 1、2 条与 C 类。

**逐条结果：**
1. **两个符号加闸。成立。**
   - `git diff 902f660 f1e0dd4` 对全部 `pkg.generated.mbti` 只有 `src/runtime/pkg.generated.mbti` 的 2 行，每行多一个 `@kernel.Cap`，没有新增或删除的公开符号。
   - `ComputationContext` 的字段除 `now_ms` 外都是 `priv`，模块之外不能用结构体字面量构造它。
   - TR-158、TR-145、TR-146、TR-148、TR-149、TR-163 未动，与要求一致。
2. **契约 1 A 类第 (5) 段「经 `ComputationContext::new` 自带属主」与 `set_internal_state`。成立。** 本角色自写 4 条攻击（`outsider-own.py`）：自选属主构造后经 `create_owned_entity` 写、不带属主构造、对持有的上下文调用 `set_internal_state`（方法调用与限定调用两种写法）。
   - 在 `f1e0dd4` 上，native、js 各 4 条 `moon check` 失败，报错都在攻击者文件里，别处 0。只经 `Controller::dispatch` 的对照能编译。
   - 把能力的位置换成 `panic()`，4 条都能编译。
   - 在 `902f660` 上，4 条都能编译。
   - 工作者的 `outsider-m04-2.py` 另在 `902f660` 上跑通了运行期写入，与本角色的编译期结果一致。
3. **契约 1 B (4)(5)(7) 第三款。成立。**
   - 本角色在干净克隆上运行 `evidence/cycle-36/gates.sh f1e0dd4`，输出除 HEAD 一行外与工作者的 `gates.txt` 逐字节相同（`02-checks.txt`）。
   - 五种泄漏形态都为 0，`src/internal/kernel` 的公开面只有 `Cap` 与 `Cap::mint()`。
   - `06-new-pub-lines.sh` 缺失 0，两行改动的签名对到 HX-052（与 SC-010 同符号）与 TR-147。
   - `kernel.Cap` 共 423 行：参数声明 65，铸造实参 358，两者以外 0。
4. **契约 3 B 类。成立。**
   - `05-reverse-compare.sh f1e0dd4`：自 `e225a67` 起改动或新增的文件 99 个，相同 93，与基线不同 3，新增 3。
   - 与第 28 圈 A 路相比只多了一个相同的文件 `src/runtime/runtime_test.mbt`，它在本步第一次被改动。
   - 本步改的 11 个测试文件都在相同的 93 个里，含触发 R-07 的那个文件。
5. **R-07 第一个分支的判定（第 6 条）。判定已写出；事实栏与本角色的独立判定一致，读法待复评。**
   - 单元、是否在回调之内、被测对象还是夹具，两份逐行相同，由本角色独立得出。
   - 「内核之外的包」两份都取窄义（七个子包是内核，根包不是），并写明宽义下分支在仓库内不可能触发。本角色取窄义时已经看到工作者的提交标题，见「读序」。
   - 触发的单元已转入第二类并登记事实；处置见「未完成」第 1 条。
6. **「不得退化」。全部成立**（`02-checks.txt`）：
   - `ci.sh` 退出码 0，82 / 842 / 809；`moon info && moon fmt` 之后工作树无差异；
   - `.mbti` 中 `atomic_*` 与 `set_blob_store` 为 0；`07-ungated-storage-symbols.sh` 为 0；D-20 (i) 的签名在；
   - `carry.py` 后 `b23.py`：54 行 OK、失败 0，B (3a) 4 行失败 0；
   - `regen.sh f1e0dd4` 逐字节相同，违反 0；
   - 下列对照从只改了暂存路径的副本运行，在 `f1e0dd4` 的两个目标上都符合预期：
     - `evidence/cycle-34/outsider.py`：13 例，失败 0；
     - `evidence/cycle-35/outsider-m04.py`：6 例，失败 0；
     - `evidence/cycle-35/acceptor/outsider-own.py`：13/13；
     - `evidence/cycle-28/lane-a/04-outsider.sh`：5 条攻击失败，只读入口的对照能编译。
7. **工作者的提案。** 读过，与上面各项的取数一致。偏离只有一项：沿用的脚本从只改暂存路径的副本运行。它不改变判据与比较对象，目的仍被满足。

**没有重跑的：**
- `evidence/cycle-29/run.sh d8989bb`：输入都是固定提交，脚本自 `902f660` 起未改，结果不随本步变化；
- 七份探针：探针源码不含这两个符号的名字，工作者的运行（`evidence/cycle-36/probes.txt`）与第 35 圈相同。

## 下一步要达成的结果

本节由第 37 圈的运行期复评（复评 c36）改写；结论与依据见账本「结论 · 运行期复评 · c36」。第 36 圈验收者写的提请复评的四项照原文留在本节末尾作对照，全节原文在 `36c619f` 的本文件。

**复评对第 36 圈所提四项的裁定**（全文在设计 R-07 与契约 3 C 类「加闸、未删除的符号」）：
1. R-07「内核之外的包」指根包（子包与 `internal/*` 的测试是内核自己的测试）；触发还要在回调体里、以加闸符号为被测对象。触发 1 个单元，即本圈的窄义。
2. 加第四种处置「留在加闸的入口」，条件是反向替换逐字节相同、并写出一条模块之内仍到达被断言行为的路径；不成立时「随写面删除」。待裁的那一行在 M-04 第 (3) 步裁定。第 (3) 步的 13 处不在回调体里，不触发。
3. 范围只限 R-07 触发的单元；其余以加闸符号为被测对象的单元，由 B 类的逐字节相同给出断言未变，与 M-03 按 R-09 的口径一致。
4. 本圈的读序偏离记为偏离，不计入回退条件 (iii)：本圈不是按 20 个判断送验收的步。(iii) 的计数仍是 1。

**下一步：两路并行一轮**（设计第 6 节「派发的补充」与第 7 节的排程；配对与先后由主 agent 定，下面是复评建议的第一轮）：
- **A 路（改 `src/`）：M-05 第 (1a) 步。** `src/internal/test_support` 与 `TestWriter`，旧方法暂留；由编译器报错取得全部单元，按契约 3「两类的划分」与「四处读法」划分，写进 `test-changes.md`；写出契约 3 B 类第 5 条（`ManagedRuntime` 接收者）所用的写法，并交一条正对照、一条反对照；在 `population-additions.md` 补 `TestWriter` 的行（契约 1 B (5)「测试支撑入口的行」）。Opus 5.5 high。
- **B 路（只读，只写证据）：M-04 第 (2a0) 步。** 派生链在改过的树上重建，四项交付见设计第 6 节 M-04「(2a0)」。Opus 5.5 high。
- 第 (2a) 步首批（6 个写声明与 P1 试跑）排在第 (2a0) 步之后，可以与 M-05 第 (1b) 步配对。

**恢复点：** M-04 `开放`，`ungated-plumbing` 为 3；M-05 `开放`，自本轮起与 M-04 并行。

**下一圈的预期**（二元可判）：
1. B 路：在步提交上，`stale_check.py` 对重新派生的两张 P1 输入表（`sink-encl.tsv` 用 `--at 0`，`all-edges2.tsv` 用 `--at 0` 与 `--at 2`）退出码 0，对 `evidence/cycle-6/derive/` 的旧表非零；派生链在 `0a81e35` 上的输出与存档逐字节相同；`evidence/cycle-6/derive/` 未改。
2. A 路：`test-changes.md` 列出编译器报出的全部单元及其类别与命中条目；B 类第 5 条的正反对照各 1 条已运行；`ci.sh` 退出码 0，测试数相对 82 / 842 / 809 的每处变化都逐个说明（例如为 `TestWriter` 新增的测试）。
3. 两路合并前的三项核对通过（交集只含 `population.md`、`test-changes.md`、`population-additions.md`，行编号不相交，只读一路不含 `src/`），合并后一次 `cycle advance`。

**预计投入**：每路工作者 30–60 分钟、验收者 30–50 分钟；一轮含合并约 60–75 分钟。

**第 36 圈提请复评裁定的是**（验收者原文，复评已裁定，保留作对照）：
1. **R-07「内核之外的包」的所指，写进 R-07。** 下面第 2 项以它为前提。
   - 窄义：七个子包是内核，根包在内核之外。在窄义下本步触发 1 个单元。
   - 宽义：内核即本模块，依据见 D-15「内核内的调用方铸造能力」、F-10/D-11「内核自己的测试」、REQ-03 把 `ManagedRuntime` 列为内核自身的调用方。在宽义下本步 21 处都不触发，没有第二类单元，第 2 项不存在，`test-changes.md` 第二类「M-04 第 (2) 步」一节要撤回。
   - 本圈两份判定都取窄义，理由是宽义下这条预先登记的分支在仓库内不可能触发。本角色取窄义之前已经看到工作者的提交标题（「读序」第 2 条）。
2. **加闸、未删除的符号的第二类单元怎样写处置。** 契约 3 C 类的三种处置都是对被删除的符号写的。要裁定的有三项：
   - 这类单元的处置集合与判据，写进契约 3 C 类或 R-07；
   - 由谁、在哪一步按它裁定 `run_computation_context_encapsulation_negative_suite`，即 `test-changes.md` 第二类里处置为「待独立评审」的一行；
   - 第 (3) 步的两个符号（`Controller::register_computation`、`ComputationRegistry::register_handle`）在根包测试里共 13 处调用，R-07 第一个分支在第 (3) 步照同一口径判定。
3. **范围。** 本角色在独立判定里取窄义的理由之一，是任务文件 REQ-07 把「以被关闭写面本身为被测对象」的测试归第二类，而加闸是「本项关闭」的处置之一。这条理由不只适用于 R-07 和根包：M-03 与 M-04 第 (1) 步已加闸的符号，在测试里作被测对象时同理。所以请复评一并裁定，处置集合只适用于 R-07 第一个分支触发的单元，还是适用于所有以加闸符号为被测对象的单元。本角色没有做这项普查。
4. **读序偏离。** 「读序」第 2 条的偏离是否计入设计第 6 节「判断上限 20」的回退条件 (iii)。

第 36 圈写给本次复评的两条预期，复评的核对见账本「结论 · 运行期复评 · c36」：(1) R-07 写明所指：命中；(2) 写出处置集合与判据并指定裁定的步：命中（M-04 第 (3) 步）。

## 门禁

- **不得退化**（M-04 各步的提交上）：
  - `bash scripts/ci.sh` 退出码 0，测试数 82 / 842 / 809；有变化的须逐个说明；
  - `moon info && moon fmt` 之后工作树无差异；
  - `.mbti` 中 `Controller::atomic_*`、`BusinessTransactionScope::atomic_*`、`set_blob_store` 为 0；
  - 已加闸的签名都含 `@kernel.Cap`，含第 (1) 步的 12 个与本步的 `ComputationContext::new`、`ComputationContext::set_internal_state`；`07-ungated-storage-symbols.sh` 为 0；
  - `src/internal/kernel` 的公开面只有 `Cap` 与 `Cap::mint()`；`@kernel.Cap` 不出现在回调参数里；
  - D-20 (i) 的签名；
  - 契约 1 B (2)–(5) 对已落地的行成立（`evidence/cycle-34/b23.py` 对 M-03 的 54 行与 B (3a) 的 4 行）；
  - 新公开符号登记在 `population-additions.md`；
  - `population.md` 只经生成器改写：`regen.sh <提交> <目录>` 逐字节相同，`disposition.py check` 违反 0；
  - `evidence/cycle-29/run.sh d8989bb` 的输出与第 29 圈锁定的逐字节相同；
  - 契约 1 A 类第 (1)(2)(3) 段：`evidence/cycle-34/outsider.py`、`evidence/cycle-28/lane-a/04-outsider.sh`，两个目标；
  - 契约 1 A 类第 (5) 段已落地的各条：`evidence/cycle-35/outsider-m04.py`、`evidence/cycle-35/acceptor/outsider-own.py`、`evidence/cycle-36/outsider-m04-2.py`、`evidence/cycle-36/acceptor/outsider-own.py`，两个目标；
  - 写死了别的角色暂存路径的脚本，从只改该路径的副本运行。
- **当前应红：**
  - `m04-initial.sh` 报出的 3 个符号（`ComputationContext::ensure_group_host_by_key`、`ComputationRegistry::register_handle`、`Controller::register_computation`）不带 `@kernel.Cap`。
  - 七份探针：照 `evidence/cycle-36/probes.txt`，与第 35 圈相同。
- **完成应绿：**
  - 复评对上文各项的裁定；
  - **M-04 的完成条件（进度量反映不了）**：`test-changes.md` 第二类「M-04 第 (2) 步」一行的处置不再是「待独立评审」。按复评的口径，或者写明处置与理由（契约 3 C 类要求每个第二类单元三选一并写明理由），或者在宽义下撤回该节。`ungated-plumbing` 到 0 时，这一行仍可能挂着；
  - M-04 其余各步到 M-07：照设计第 6 节。
