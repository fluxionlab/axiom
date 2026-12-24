# 运行期复评 c20 · 核验记录

树：`0808f71`（`src/` 与 `0a81e35` 相同）。全部命令在仓库根目录运行。

## 1. 上一圈预期的核对（复评 c18 的三条）

- 第 1 条：按行比对 `D` = `3e37d9f` 与步提交 `d15ff32` 的 `population.md` 第 3 节行表，整行有变化的恰是 TR-154、TR-164；附录 F 有变化的恰是 3 行（SW-021、SW-025、SW-027）。命令：对两个提交各取 `^\| (TR|HX|SC|OV|AD|SW|SN)-[0-9]+ ` 行排序后 `diff`；附录 F 取 `## 附录 F` 到 `## 附录 G` 之间的行 `diff`。**命中**，与第 20 圈验收者一致。
- 第 2 条：验收者按决策表逐格核对、首验接受。本次不复做逐格核对，采信验收记录 `evidence/cycle-20/acceptance/03-verification.md` 第 3 节。**命中**。
- 第 3 条：hunk 核对与提交顺序按字面成立；提交独立裁定之前读了提案与工作者的运行记录条目。**按字面命中，目的未满足**（第 18 圈同样）。处置见第 5 节。

## 2. N-27 的计数

- 「已锁定 117 行里 63 行带前提」是对「归类」「依据」两栏的关键词计数（`locked-rows-premise-keyword.tsv`，第 2 栏 `P`）。
- 其中 44 行是 3.6 的存储写方法：依据里只写到「已锁定的 HX-001、HX-080、HX-081 以『SW-001–SW-044 加闸』为前提」，本行自身没有前提。
- 依据本身带前提的已锁定行：归类栏含「前提」的 18 行（`locked-rows-premise-in-class.txt`），加依据含前提的 HX-078，共 19 行。
- 剩余 299 行按所在包的分布（对第 3 节未归类行按位置列的包计数）：`async_computations` 72、`computations` 99、`migration` 18、`runtime` 的 `protocol.mbt` 与 `scheduler.mbt` 21、`runtime` 的 `.mbti` 行 48、`runtime` 其余源码 30（含 SC 2 行）、根包 10、`storage` 1。落在 M-04 改动位置或处置依赖 D-04、D-11、D-12、D-13 的约 250 行，其余约 40 行在 `runtime` 的 `Controller`、业务事务、提交后上下文与根门面一侧。

## 3. 替计算写入的声明（F-18、D-19 的回测）

- `reach.py`：在 `evidence/cycle-6/derive/all-edges2.tsv` 上，从 42 个 `impl @runtime.ComputationHandle for …` 声明向下求可达，与 `sink-encl.tsv` 求交。输出 `reach-output.txt`：可达声明 118 个，其中含写汇点的 21 个：`ComputationContext` 的 17 个公开写方法与 `row_insert.mbt` 的 4 个助手。
- `guard_calls.py`：对 `protocol.mbt` 第 540–960 行的 18 个写方法与 `scheduler.mbt` 的 3 个输出应用函数，列出方法体里出现的检查。输出 `guard-calls.txt`。
- 上面两项是第一个提交上的写法：`reach.py` 不设停止规则，`guard_calls.py` 的方法范围是手写的行号，两者合起来的「21 个、报出 9 个」不是 D-19 P1 所定义的检查。同一复评的第二个提交改为 `p1_backtest.py`，按 P1 的停止规则在派生的调用边上运行。
- `p1_backtest.py`（输出 `p1-backtest-output.txt`）：入口 43 个（42 个 handle 实现加调度器的 `apply_computation_output`，后者应用 handle 返回的输出，不经调用边）；沿调用边向下，遇到方法体调用了现有 5 个属主检查（`require_entity_owner`、`require_relation_owner`、`require_global_owner`、`require_property_owner`、`require_patch_properties_owned`）之一的声明即停；到达而含写汇点、却不是停止点的报出。
  - 可达 118 个；停止点 12 个，都是带属主检查的 `ComputationContext` 写方法。
  - 报出 9 个：4 个内部状态方法、`ensure_group_host_by_key` 与它调用的 `ensure_entity_row_by_key_in_tx`、调度器的 `apply_computation_output`、`apply_record_patch_in_tx`、`hard_delete_host_in_tx`。
  - E1、E4 在 `ensure_group_host_by_key`，被报出；F-16 经 `apply_record_patch_in_tx` 到 `hard_delete_host_in_tx`，被报出。
  - `advance_external_process_fence` 不在这组入口的可达集里，它属外部过程引擎的入口，由第 8 步补进。
  - 12 个停止点不报，其中含 E3 所在的 `create_owned_entity`。E3 的检查存在、只是不看内联外键列，P1 看不见，由 P2 的「列」一条覆盖。
  - 第 16 圈卡片 1（级联）与第 18 圈卡片 2（宿主行外键列上的连接）是生命周期后果，不在写请求里，由附录 F 及其穷尽判据覆盖，第 20 圈已锁定。
- 本次没有执行 E1–E4、F-16 的探针；它们修复前的运行已在 `evidence/cycle-17/review-c16/`、`evidence/d2/review-d2/`、`evidence/cycle-19/review-c18/`。本节只验证 P1 这一结构检查能把已知的旁路与带检查的方法分开。

## 4. 推进方式（N-27、P-16）

- 判据：保证 REQ-01 的不是 M-02 的标签，而是最后一个提交上的人口与归类（核心目标 1 (b)(c)）。M-02 在改动之前的树上给 250 行写依据，这些依据都要带 M-04 的前提，到 M-04 之后还要重新裁定一次。
- 错误方向：编译器、`.mbti` 与模块之外的对照只能发现「标了关闭而没有关上」。应当关闭而标了保留、框架写或范围外的，它们看不见。所以非关闭的行仍须在裁定步逐行独立裁定，处置清单里的暂定类别不约束任何角色。
- 返工检验：c16、c18 两次的发现（E1–E4、卡片 1、卡片 2）都改变了 M-04 或写集表，都是读行读出来的。可能改变 M-03、M-04 设计、而尚未读过的行留在 M-02 第 9、10 步先读：写声明的请求种类、TR-145–TR-149、TR-163、三个事件变体与钩子、异步引擎 TR-007–TR-014。只经已读过的 `ComputationContext` 方法到达汇点的行（handle 实现、构造函数、回调类型）推迟到 M-04 末。
- REQ-01 的「写明声明与写集来源」一句不需要改写：它只对保留的成员要求，改的是何时写、依据引用什么。不回负责人。

## 5. 验收者的读序（结构性问题）

- 第 18、20 圈都是在提交独立裁定之前读到工作者材料。第 20 圈泄露的内容在 `retro.md` 工作者条目的「偏离」段（SW-025 的两个附加分支）。
- 读序本身不能由命令核对。设计契约 1 C 类加「独立性的可核对条件」：结构条件（工作者把提案与 `retro.md` 条目放在最后一个单独的提交里，验收者的独立裁定只读其父提交）由命令核对；内容条件（含人口编号的行不写归类、处置、依据、写集或对象种类）由人读判。`independence-check.sh` 只作辅助。
- 起初试的是按 `git diff B_acc <步提交>` 取新增行的写法，它会把同一窗口里主 agent 的派发记录、工作者的问答也算进去（第 13 圈 2 行误报），改为按节取工作者条目与提案段，并跳过问答一项。

## 6. 核对命令的判别力

`independence-check-cycle20.txt`：第 20 圈 4 行（含 SW-025 两个附加分支，即泄露的内容）；第 18 圈 1 行（列交付物时写了「写集表」）；第 13、14、16 圈 0 行。第 13、14 圈是复评 c14 认定按提交顺序独立的两圈。

它不能作门禁：
- 第 18 圈泄露的是提案第 4 条「前六栏（含「归类」）全部不变」一句（`6e0eff9` 验收记录提案段第 28 行），那一行没有人口编号，脚本漏报。
- 第 20 圈的 4 行里有 3 行是复评 c18 要求工作者写的范围行（改写的编号与计数），算不上泄露。
- 任务文件概念 2 不许以关键词代替语义判断。所以内容条件由人读判，脚本的输出只供先看。
