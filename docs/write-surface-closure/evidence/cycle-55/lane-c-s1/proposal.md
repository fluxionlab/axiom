# 第 55 圈 C 路提案：M-04 第 (8) 步，重裁引到的声明变过的行（账本 N-240 (5)）

## 1. 范围

- 派发的 18 行全部裁完：TR-007 至 TR-012、TR-015、TR-017 至 TR-019、TR-022、TR-025、TR-031、TR-032、TR-035、TR-037、TR-054、TR-071。7 个判断；8 行有话改了，10 行只有位置变了。归类、处置与前提都没有变。没有留给下一步的行。
- 源码：起点 `62b9c9bf`。没有改 `src/` 与测试，也没有改生成器。
- 输入是 `evidence/cycle-6/derive/classified.d/c55-s1.py`。每行的表在 `rows.md`；改动前后的文字在 `checks.txt`。

## 2. 改了的话

| 判断 | 行 | 原来的话 | 现在的代码 | 怎样改 |
|---|---|---|---|---|
| 1 | TR-007 至 TR-010 | 「本行在 9b829e7 上是包内私有类型……」，后面跟着位置 | 位置换成 `62b9c9bf` 上的之后，这一句对 `9b829e7` 不成立；类型与方法没有变 | 「本行现在是……」 |
| 2 | TR-032 | 表随 schema 的 `OutboxSpec` 而有，条目由声明的订阅写入 | 两个引擎的 `on_setup` 都无条件建这张表；外部过程也写入条目（`src/async_computations/external_process.mbt:1430`） | 表与列由框架的建表语句定死，不随 schema 变；条目由声明的订阅与外部过程写入。前半句照 TR-031 已接受的说法 |
| 3 | TR-054 | 上下文的属主只由 `new` 与 `with_owner_scope` 写入 | 交给 handle 的上下文现在是 `ComputationContext::lend` 照抄的一份，属主相同，带能力 | 加一句 |
| 4 | TR-054 | `f15` 清单列出全部定属主位置 | 新增 `Controller::rebuild_context`，带能力；迁移（模拟时除外）与异步引擎经它把属主交给 `new` | 加一句，写明是清单之后加的；清单取自 `39cf46a`，那时迁移与异步引擎直接调 `new`，各处都在其中 |
| 5 | TR-054 | handle 的目标钉在绑定上 | 状态机可以报它的 spec 自己声明所有的列 | 换成 SC-013、SC-016 已接受的说法 |
| 6 | TR-071 | 第二次裁定的一段：引到的声明与 `4219524` 比较，预留的本体「文字与位置都未变」 | 预留的本体改由 `with_transaction` 开事务与重试 | 删去这一段；第一次的依据逐句仍成立，换成现在的位置 |

| 7 | TR-022 | 「TR-032 已锁定，其余四行在本批」 | 「本批」指第一次裁定的那一批，标记换过之后指代不对；五行现在都已裁 | 删去括号，「五行都是「由声明驱动的框架写」」不变 |

- 判断 2、5 的话不是这次的代码改动弄错的，在 `39cf46a` 上已经如此（判断 2：`git grep -n -e "insert_outbox_entry_in_tx(" -e "setup_outbox_table(" 39cf46a -- src/async_computations`，给出 `external_process.mbt:1381` 与 `:1025`）；第 54 圈校准时就有。归类不受影响。
- 判断 6 删去的一段里，不成立的是预留的本体「文字未变」，以及接口文件里「现在」的行号；仍成立的是探针文件多了一行、其余几个声明的文字未变、属主取自 `of_sequence` 而不经异步引擎。后几句只为与 `a71651b`、`4219524` 的比较而写，归类要用的（属主的来源、探针文件）第一次的依据里都有，所以随这次比较一起删去。
- 判断 6：依据里「自己开事务」「写只有两处」「在开事务之前抛错」「中途改了 spec 则比较不同，抛错」都重新核过。`allocate_steps_in_tx_for_spec`、`owner_of_declared_sequence` 没有变；属主在第一次尝试之前定下，每次重试都用它，并再比一次 spec。
- 同一误区的扫查：「条目由声明的订阅写入」「本行在某提交上是」在两张人口表里没有别的行，「本批」在本步的行里只有 TR-022；「钉在绑定上」还有 TR-148、OV-002，已在 N-239 (5)，不在本步。

## 3. 只有位置变了的：每处改动为什么不影响依据里的话

| 改动 | 行 | 为什么不影响 |
|---|---|---|
| `collision_refusal` 多拒绝一种名字：任务表名等于事件里别的东西的名字（`other_event_names`）；`controller_tables` 随之多一项，`admission_refusal` 只改注释 | TR-007 至 TR-012 | 准入只收得更紧；依据写的两项要求（同一目标上有相等的 `async_config`；名字不是别的声明的表）照旧，表名仍由同一个函数算出 |
| `controller_tables`：id 由 `ComputationBinding::computation_id` 得出 | TR-007 至 TR-012 | 依据不写 id 的来源 |
| `AsyncComputationEngine::attach` 的注释 | TR-007 至 TR-010 | 代码没有变 |
| `propagate_mutations_with_phase1_in_tx`：调用第一阶段钩子改经 `ask_phase1_hooks`，钩子收到借出的上下文 | TR-018、TR-019 | 依据只说由传播发生的写归 TR-125，本行不选定其中的对象；TR-125 仍是本项关闭（加闸） |
| `resolve_schema_handles`：id 由 `binding.computation_id()` 得出；不再单独遍历内联声明 | TR-054 | 仍只由绑定得出 id；内联的计算已在 `resolved_bindings()` 里，余下的一路同样核对并钉住 |
| `with_owner_scope` 改用 `..self` 照抄；`ComputationContext` 与 `new` 多出借期、撤回的事件等字段，事务连接换成 `ContextTx` | TR-054 | 属主仍是私有字段，两处仍各存一份副本 |
| `handle_async_return` 改经 `rebuild_context` 造上下文，`async_return` 收到借出的一份 | TR-054 | 属主仍由 `admitted_entry` 准入过的条目的目标与 schema 声明的 id 组成；改了造法见判断 4 |
| `fail_outbox` 的注释 | TR-031，及转发给它的 TR-022（判断 7 之外） | 代码没有变；TR-022 所引五行的归类仍都是「由声明驱动的框架写」 |
| `RuntimeHook` 多一个 `on_registered` | TR-032、TR-071 | 它只收 schema；不带能力就交出 driver 的 trait 方法在接口文件里仍是四个 |

- TR-015、TR-017、TR-025、TR-035、TR-037 引到的声明都没有变，报出来的只被裸行号碰到（`rows.md` 第三栏）；这五行的函数与 `9b829e7` 上相同，位置移动的只有 `src/runtime/controller.mbt` 里的几处。
- `ActionWriteContext` 的各方法（只被裸行号碰到）也读了差异：语句移进 `ActionWriteContext::write` 与 `read`，本步的依据没有一句说到它们。`protocol.mbt` 里读了 TR-054、TR-071 的写经过的四个方法（`atomic_delta_owned`、`set_internal_state`、`atomic_compare_and_set_internal_state`、`atomic_increment_internal_state`）：都在 `ComputationContext::write` 里先问规则再发语句；其余只被裸行号碰到的没有逐个读差异。
- TR-007 与 TR-010 写「先全部准入再写」：引擎等待时另登记的定义，由 `src/async_definition_registered_meanwhile_test.mbt` 的「setup」「host deleted」两格管着；本步读了这个测试，没有重跑。
- A2 各行的括号里「改过的只按 9b829e7 上的代码写」说的是命令输出取自哪里、第一次裁定时怎样写成，没有动。

## 4. 查出的问题

没有「应当关闭」的行，没有新的产品缺陷。

## 5. 核对

| 项 | 命令（仓库根） | 结果 |
|---|---|---|
| 恰好变本步的行，且只变依据栏；没有改的话里，每个位置在 `62b9c9bf` 上与上次裁定的提交上是同一声明里的同一行文字；改了的话与其中的位置逐条列出 | `python3 -B docs/write-surface-closure/evidence/cycle-55/lane-c-s1/check.py 62b9c9bf` | 18 行，位置 417 个，错误 0（`checks.txt`） |
| 重新生成 | `bash docs/write-surface-closure/evidence/cycle-30/regen.sh WORKTREE <目录>` | 再生成一次相同，违例 0 |
| 沿用判定 | 派发给的命令；改前 `carry-before.txt`，改后 `carry-after.txt` | 改前 18 行重裁，改后 18 行沿用 |
| 已裁各行的位置 | `python3 -B docs/write-surface-closure/evidence/cycle-54/lane-a/population/positions.py` | 218 行，错误 0 |
| 改了的话 | `bash docs/write-surface-closure/evidence/cycle-55/lane-c-s1/probe.sh <目录>`，仓库已有的测试，native | 5 个测试各通过 1 个，失败 0（`probe.txt`）；第一个证明判断 2（schema 里没有 `OutboxSpec`，表照建，外部过程照写条目）；第三个证明判断 5；第四、五个在改过的预留本体上运行，对应判断 6；第二个只说明交给 handle 的是借出的一份。判断 1、4、7 与「借出的一份属主相同」是读码 |
| 设计里点名本步各行的地方 | 按行号检索 `write-surface-closure.md`，区间写法展开 | 与归类有关的是 TR-071 在 D-19「区间预留」一条（规格不等于声明的在写之前失败关闭，写入以声明为属主），与依据相符；其余是裁定步、计数与次序 |

## 6. 没有验证的

- P1、P2、`f15`、`b3` 与 `reached.txt` 没有在 `62b9c9bf` 上重跑；依据仍引原来提交上的输出。重跑属于 A3 一步。
- 探针只跑了 native。

## 7. 下一步

C 路的 TR-007 至 TR-071 一段已裁完。照 N-240 (5)，余下的从 TR-094 起归 D 路；TR-145 至 TR-157 单独一步。
