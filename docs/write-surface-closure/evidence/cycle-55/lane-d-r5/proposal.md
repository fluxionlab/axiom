# 第 55 圈 D 路提案：M-04 第 (8) 步，重裁引到的声明变过的行，第五步（账本 N-236、N-249、N-252）

## 1. 范围

- 派发的 84 行与另核的 HX-092、HX-115 全部做完：`population.md` 79 行，`population-additions.md` 7 行。没有留给下一步的行。
- 5 个判断，改了 10 行的话。其余 76 行只有位置与标记变了。
- 归类都不变；**TR-165 的处置由「加闸」变为「改为私有」**，见第 4 节，请主 agent 过目。
- 代码以 M4 = `3292a25a` 为准，位置与标记都取自它。没有改 `src/` 与测试。
- 提交：`16a53289` HX-133 删字（恰好一处）；`0bdc71b1` 本步的输入、两份人口文件与核对脚本；其后的提交只补记录与证据，人口文件不变。
- 输入文件叫 `classified.d/c55-t5.py`，不是派发说的 `c55-r5.py`：各文件按文件名次序生效，TR-007 至 TR-010、TR-017、TR-037、TR-054 上次是由 `c55-s1.py` 裁的，它排在 `c55-r5.py` 之后，用原名会在核对标记时停下。

每行的表在 `rows.md`；改动前后的文字与位置在 `checks.txt`。

## 2. 判断

| 判断 | 行 | 原来的话 | 现在 |
|---|---|---|---|
| 1 | TR-017、TR-026、TR-027、TR-037 | 登记时由 `on_registered` 比较两份 schema，列了 `register_hook` 与 `register_pii_erasure_hook` 两处 | 内置引擎的 `attach` 改用 `Controller::register_engine_hook`，它自己也调 `on_registered`（`src/runtime/controller.mbt:1431`）。补上这一处；后面「不论登记经不经 `attach`」仍成立 |
| 2 | SC-001 | 「公开字段 `source_map` 应用能改……属主仍取自运行的那个 handle」 | 字段已是私有的，没有函数把它交出去。只删这一句：余下的话完整，仍支持归类（N-206） |
| 3 | SC-015、SC-016、SC-017 | 「本函数自身带 `@kernel.Cap`」 | 两个函数现在是包内私有的，没有能力参数 |
| 4 | TR-165 | 「加闸由契约 1 B (3) 判定：签名带 `@kernel.Cap`」 | 包内私有，模块之外调不到，由契约 1 B (2) 判定：11 份 `.mbti` 里都没有它（`facts.txt` 第 1 节）。处置随之改为「改为私有」 |
| 5 | TR-127 | 「TR-167 按 D-04 是「本项关闭（处置：加闸）」」；「TR-167 的签名带 `@kernel.Cap`，能力由本行铸造」 | TR-167 是包内私有的；本行铸造的能力现在只交给 TR-126。没有预先写 TR-167 的处置，那由它自己的行定。「调用方没有东西可选」仍成立 |

判断 1 有仓库的测试：经 `attach` 登记到两个控制器、登记在两个控制器、从没有登记过三种情形（`probe.txt`）。判断 2 至 5 是读码与接口文件，命令输出在 `facts.txt`。

## 3. 按声明：改了什么，管到哪些行，有没有影响

差异取 `21e7066f`→`3292a25a` 逐个读过一次。`b6663a93`→`21e7066f` 之间另变了的 `schedule_timer` 是写整体生效那一步的改动，一并读了。引到的行取自沿用判定命令，含它按裸行号误找到的。

各行上次裁定所在的提交不同，所以另对 `21e7066f` 跑了一遍沿用判定（`before-lane-b.sh`，`before-lane-b.txt`），看此前有没有漏读的变化：

| 结果 | 行 | 说明 |
|---|---|---|
| 沿用 78 行 | 其余各行 | 引到的声明在 `21e7066f` 之前没有另外变过，上面的一次差异管到它们 |
| 重裁 5 行 | TR-036、TR-093、SC-006、HX-174、HX-203 | 只因 `schedule_timer`，已读，见下表 |
| 重裁 3 行 | TR-151 至 TR-153 | 它们上次裁在 `87702f60`，已含 B 路此前的改动；从那里到 M4 只变了 `src/storage/table_map.mbt`，见下表 `from_schema` |

| 声明 | 改了什么 | 不再成立的一类话 | 引到它的行 | 影响 |
|---|---|---|---|---|
| `Scheduler::propagate_with_async_hooks`、`Scheduler::initialize_all_with_async_hooks` | 收为包内；去掉能力参数；钩子的类型改为 `RuntimeHooks` | 说它公开、带能力，或引它在接口文件里的行号 | TR-101、127、165，HX-122、141、167，SC-001 至 004、011、013 至 025、027、028、036、039 至 042，OV-001、002、005、006、018，AD-010、011 | 判断 3、4、5；其余各行引的是函数体里的位置，或说由它定属主，不变 |
| `type Scheduler` | `source_map` 改为私有 | 说应用能改它 | SC-001、016、017、041、042 | 判断 2；其余四行没有这样的话 |
| `Controller::register_hook` | 记下「不是内核的引擎」；另有带能力的 `register_engine_hook` | 说 `attach` 经 `register_hook` 登记，或把 `on_registered` 的调用处列全而没有后者 | TR-017、026、027、037 | 判断 1 |
| 三个引擎的 `attach` | 改用 `register_engine_hook` | 同上 | HX-088、089、090、094、096、097 | 无：话是「把引擎登记为一个控制器的钩子」，仍成立；HX-089、090、094、096、097 所引的那一行改了写法 |
| `Controller::rebuild_context` | 先造上下文，再换上控制器的钩子，连同「是不是内核的引擎」 | 说钩子作为参数传给 `new` | TR-013、054，SC-007 至 009、018 至 025、027、028、036、039、040，HX-165、167、203 | 无：带能力、属主照所给的、带着控制器的钩子，三点都不变；SC-007 至 009、HX-203 所引的两行改了写法 |
| `ComputationContext::new` | 交来的钩子一律算应用的 | 说经它给的钩子算内核的引擎 | TR-013、054，SC-006 至 010、018 至 025、027、028、036、039、040，OV-002，HX-165、167、203、230、231 | 无：各行只说带能力、属主由参数给、缺省没有钩子 |
| `type ComputationContext`、`type Controller`、`Controller::new`、`type ActionWriteContext` | 钩子数组的类型改为 `RuntimeHooks` | 说字段类型的话 | TR-007 至 010、013、037、054、093、096、101，SC-001、004、006、016 至 019、041、042，OV-002、008、009、015、016，AD-010，HX-174、203 | 无：没有一行说到字段类型 |
| `for_runtime_hook`、`with_full_old_record_entities`、`tell_async_scheduled`、`apply_computation_output`、`resolve_runtime_update_policy` | 参数或传递的类型同上 | 同上 | TR-013、016、036，SC-001 至 004、006、011、012、018 至 025、027、028、036、039 至 042，OV-001、002、004 至 009、011 至 016、018，AD-011，HX-090、094、141、174 | 无：没有属主、给运行期钩子用、借给每个钩子，都不变。`for_runtime_hook` 仍是两个调用方，`with_full_old_record_entities` 仍是一个（`facts.txt` 第 4 节） |
| `ComputationContext::schedule_timer` | 每个钩子收到借出的一份；内核的引擎在写之内运行，应用的钩子另行让出；应用代码让出之后外层上下文一律被拒绝 | 说钩子拿到的是原来的那个上下文，或同一次调用之后还能用它 | TR-036、093，SC-006 至 009，HX-174、203 | 无：各行说「先以属主问规则，再把请求交给这些钩子」。借出的一份属主相同，所以 `require_own_timer` 核对的仍是这个计算（HX-174、TR-036）；它仍只有触发器引擎一处调用 |
| `Scheduler::propagate`、`Scheduler::initialize_all` | 交来的钩子算应用的 | 说签名变了 | TR-168、166 | 无：仍公开，仍带能力（`src/runtime/pkg.generated.mbti:736`、`:731`） |
| `ComputationContext::table_map` | 带能力 | 说应用能取它 | OV-014 | 无：依据没有说到它 |
| `EntityToTableMap::from_schema` | 所有可变的部分都用自己的副本 | 说它与 schema 共用 | TR-151 至 153 | 无：只有标记之前 `0a81e35` 的一段引到它，那段逐字未动；标记之后没有引 |
| `schema_declares_async_computation_on` | 删去 | 引它 | TR-093 | 无：依据没有引它，是命令按裸行号误找到的 |

派发点名不能只比声明的各行，逐行看过说到钩子、计时器、上下文交给谁的话：

- TR-013、OV-011、OV-018、AD-011、HX-092：说的是借给定义的上下文，`lend` 没有变，属主相同。
- TR-016：说控制器把给运行期钩子用的上下文借给第一阶段的钩子，应用的钩子也在内。仍是这样。
- SC-012：说没有属主的上下文交给每个钩子的 `after_propagation_before_finalize`，应用也能实现它。仍是这样。
- TR-036、TR-093、HX-174、HX-203：见上表 `schedule_timer` 一行。
- OV-005：两处把上下文借给每个异步通知，不变。
- OV-014 至 OV-016：依据没有说到钩子、计时器或借出的上下文。
- HX-092：`AsyncComputationEngine::attach` 仍用 `register_async_hook`，没有变。HX-115：说的是建库钩子，与 `schedule_timer` 无关。

## 4. 查出的问题

没有「应当关闭」的行，没有新的产品缺陷。请主 agent 定或转告的：

1. **TR-165 的处置是我按代码改的。** 理由：它已不在接口文件里，契约 1 B (3) 要的「签名含 `@kernel.Cap`」查不到，B (2) 查得到；HX-210 也写明裁定时 TR-165 按它更新；这一收窄已由 N-245、N-248、N-251 接受。与它对不上的设计文字有两处：D-04 列名、由本条加能力参数的 TR-165–TR-168；契约 1 C 类「改为私有：决定点名的（D-03 的 `Controller.storage`）」，没有列它。需要在契约里补上这一例，或另给说法。
2. **TR-167 是同一个问题，还没有裁。** 附录 H 里它仍写「未锁定，加闸，D-04 已知成员」。它不在本步的行里，我没有动。TR-127 引它的归类，现在只写「本项关闭」；TR-167 锁定时要回来核对 TR-127。
3. HX-080 的归类栏与 SN-007、HX-078 的依据写「TR-165–TR-168 加闸」。包内私有比加闸更严，前提仍满足，但字面已不准；这三行不在本步，没有动。
4. HX-198 写 `on_registered`「由 `Controller::register_hook` 调用」。M4 上另有 `register_engine_hook`（`src/runtime/controller.mbt:1431`）与 `register_pii_erasure_hook`（`:1576`）也调它，所以不全；归类靠的是这个方法只收 schema、不到达汇点，不受影响。命令仍报它沿用，因为那是按名字写的，没有位置。它不在本步，没有动。HX-209 说的与 M4 相符。
5. HX-092、HX-115 派发时说的是「另核」。话没有变，但有位置移动，所以一并换到了 M4 的标记。

## 5. 核对

| 项 | 命令（仓库根） | 结果 |
|---|---|---|
| 恰好变本步的行，位置都对得上 M4 | `python3 -B docs/write-surface-closure/evidence/cycle-55/lane-d-r5/check.py 16a53289`（`checks.txt`） | 错误 0。`population.md` 79 行：没改的话里未动 834 个位置、移动 1067 个，改过的话里 10 个；附加文件 7 行：未动 52 个，移动 51 个。所引的那一行本身改了写法的 14 处，逐处列出 |
| 工作区的 `src/` 就是 M4 | `git diff --stat 3292a25a HEAD -- src` | 空 |
| 重新生成 | `bash docs/write-surface-closure/evidence/cycle-30/regen.sh WORKTREE <目录>` | 再生成一次相同，违例 0 |
| 沿用判定，本步的行 | `carry_segments.py HEAD … 3292a25a <暂存> <86 行>`；`carry-before.txt`、`carry-after.txt` | 改后 86 行都沿用 |
| 沿用判定，第 54、55 圈裁过的全部行 | `bash docs/write-surface-closure/evidence/cycle-55/lane-d-r5/all-rows.sh <暂存>`（`all-rows-carry.txt`） | 227 行：217 沿用；5 行重裁，都是关闭类（TR-122、TR-163、OV-003、OV-010、OV-017）；5 行读不出（HX-146、156、169、177、183），前几步已看过 |
| 已裁各行的位置 | `python3 -B docs/write-surface-closure/evidence/cycle-54/lane-a/population/positions.py` | 227 行，错误 0 |
| 改过的话的依据 | `bash docs/write-surface-closure/evidence/cycle-55/lane-d-r5/facts.sh` | `facts.txt` |
| 仓库的测试，M4，native | `bash docs/write-surface-closure/evidence/cycle-55/lane-d-r5/probe.sh <暂存>` | 8 个测试全部通过，`probe.txt` |

`check.py` 逐个位置比所在的声明与那一行的文字。它不证明话的意思仍然对，那是第 3 节读差异得出的。

## 6. 没有验证的

- P1、P2、F-15 的输出没有在 M4 上重跑，依据里引的仍是当时提交的输出。
- 判断 2 至 5 没有另写模块之外的探针，靠接口文件里没有这些符号。
- 测试只跑了 native。

## 7. 下一步

本步的清单没有剩下的行。TR-167 裁定时要用第 4 节第 1 点的结论，并回来核对 TR-127。
