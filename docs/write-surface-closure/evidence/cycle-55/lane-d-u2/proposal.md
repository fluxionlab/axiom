# 第 55 圈 D 路提案：M-04 第 (8) 步，第六步的返工与第七步

各行的归类与依据在两份人口文件里，本文件不写。`rows.md`、`facts.txt` 与生成器输入 `c55-u2.py`、`c55-u3.py` 也看得出来：验收者先自己裁定再打开这几份。

## 1. 范围

- **返工**（账本 N-261，提交 `8a0fb2d1`，单独一个提交）：13 行。12 行恰好删去验收记录「只删的原字」一表所列的字；HX-121 照卡片 1 改写。
- **第七步**：21 行。HX-074、HX-077、HX-084；HX-001、HX-078、HX-080、HX-081、TR-159 至 TR-162；TR-150、TR-152 至 TR-157；HX-052、HX-085、HX-086。
- **HX-005**：主 agent 在本步进行中准许一并改（`c55-u3.py`；账本随交回登记），所以人口文件的预期多这一行。
- `population.md` 第 1 节 (viii) 开头加一段，写在 `population-head.tmpl`；条件的正文没有改。
- 位置都取自 `3292a25a`（M4），工作区的 `src/` 与它相同。没有改 `src/` 与测试。

## 2. 判断怎样计

9 个。返工不计。

1. HX-074
2. HX-077
3. HX-084、HX-005（同一个事实：异步定义的 handle 怎样进内核、属主由谁定）
4. HX-001、HX-080、HX-081（交出的都是 `ERStorage`，经它剩下的写相同）
5. HX-078
6. TR-159 至 TR-162（同一请求种类下的四个写方法）
7. TR-150、TR-152 至 TR-157（各行只留最后一段；删去的是讲原依据与旧位置的话，另把声明的名字写全）
8. HX-052
9. HX-085、HX-086（同一个作用域类型）

派发里的行都做到了，没有留给下一步的。

## 3. 返工时查的同类句子

第六步裁的行里，说到目标由谁选定、写有几处的话各看了一遍：

- **HX-005**：一句有反例，已改。原句说「schema 在定义的目标上没有异步计算的绑定即抛错」。这只对经 `register_declared_handle` 登记的一路成立；应用登记的工厂交回 `AsyncComputationHandle` 的，只比较目标，不要求绑定是异步的（探针 vu3）。`RecordStateMachine` 的例外原来也没有写。
- **HX-123**：说到几处写的话已在返工里照所列的字改；目标由谁选定的话成立。
- SC-029、SC-030、HX-197、HX-209：没有这样的毛病。
- 本步之外另看了 SC-001 至 SC-003、SC-018、HX-122：都已写了 `RecordStateMachine` 的例外。
- HX-230、HX-231、TR-036 里也有「写有两处」；在 M4 上看是对的，没有动。

## 4. 设计 D-12 的两件核对（主 agent 要的）

**(1)「带 `async_config` 的绑定」管哪一条入口。** D-12 的「做法」把这项要求写在公开入口 `register_declared_computation` 上；工厂只在「通过后与工厂一路同样钉住」一句里作对照，没有对它提这项要求。代码与此相同：查异步标记的是 `ComputationRegistry::resolve_schema_handles` 对 `register_declared_handle` 登记的 handle（`src/runtime/protocol.mbt:2203`）；工厂一路是 `build_handle_from_binding`，比较的是目标（`:1927`）。标题与「『对应』的范围是目标与异步标记」一句没有写明不含工厂，单看这两句可以读成也管它。主 agent 照前一种读法在设计 D-12 补了一句说明（账本 N-264，在任务分支上，本分支没有）。

**(2) 工厂一路上各处写按什么定位。**

| 写 | 按什么定位 | 依据 |
|---|---|---|
| 目标 | handle 固定后的目标，即绑定声明的（状态机可以是声明的属主列里的一组） | `src/runtime/protocol.mbt:1943`；探针 vu3 |
| 任务表 | handle 自己不写任务表，它的 `config` 不定表。引擎的钩子按固定后的目标找引擎自己的定义（`ControllerBoundHook::entry_on`），写之前过准入：schema 在这个目标上有异步计算的绑定，且配置与引擎的定义相等（`admission_refusal`、`pin_refusal`），表名由这份配置与目标定 | `src/async_computations/engine.mbt:754`、`:303`、`:353`；`resolve_task_table_name`；探针 vu5 |
| 任务的 id | 那张表的自增 id | `insert_pending_task_in_tx`；探针 vu5e |
| 应用结果 | `handle_async_return` 按引擎的定义的 id 找条目，先过同一准入（`:1073`），在条目的任务表里按 id 找行，结果写到条目的目标，属主是 schema 声明的 id 与这个目标（`:1074`），仍问规则 | SC-006；探针 vu5e |

没有一处写落到绑定没有声明的表或行。vu5 试了七种：绑定是不是异步的，引擎没有定义、在挂接前或后得到定义，定义的任务表与声明的相同或不同。准入不过的，建库、派发、交任务、应用结果都报错，任务表没有建；准入通过的，任务进声明的表，工厂的定义自报的另一张表没有出现。

## 5. 第 1 节 (viii) 的共用条件

B 路列出的 (viii)-1、2、3、4、6、8 与没有核过的 (viii)-5、7、9、10 都在 M4 上重核，命令与输出在 `facts.txt` 第 5、7 节与 `sn.txt`。

- **成立**：(viii)-5、(viii)-8。(viii)-8 的差集在 M4 上重做，仍恰是 SN-001 至 SN-007，所以 SN-001 至 SN-006 没有动。
- **有不成立的句子**：(viii)-1、2、3、4、6、7、9、10，逐条写在 (viii) 开头的一段里。与 B 路所列一致；另补 (viii)-1 (b) 现在的行数、(viii)-3 里 `TransactionalAuditContext` 的写方法已删、(viii)-7 的导入与参数次序。
- **引 (viii)-9 的** TR-150、TR-152 至 TR-157、TR-159 至 TR-162、HX-052，与引 (viii)-3 的 HX-085、HX-086，都改为直接写 M4 上的事实。TR-151 不引它，没有动。
- **有没有漏**：`facts.txt` 第 8 节列出处置不是「本项关闭」而仍引到 (viii) 的行。除 SN-001 至 SN-006 外有两种：
  - TR-111 引的是「归类口径」，即契约 1 的文字，不是条件。
  - HX-002、HX-042、HX-044 至 HX-051、HX-056、HX-124、SN-007：B 路分支上已经改写，本分支没有合并，所以还列出来。开头一段说「各自直接写 M4 上的事实」，要在两路合并之后才成立；请合并之后把第 8 节的命令再跑一次。

## 6. 与附录 H、别的记录不一致的地方（本路没有动）

- 附录 H：HX-001、HX-005、HX-078、HX-080、HX-081、HX-084 的裁定步仍写「M-04 末」（规则 L4），行里已不带前提。由 `disposition.py` 得出，请 C 路看。
- `disposition.py` 第 43、44 行的注释讲 HX-078 的旧前提，也已不成立。
- `evidence/cycle-6/derive/storage-consumers.tsv` 取自旧提交，仍列 HX-052 与 TR-165 至 TR-168。M4 上接收 `ERStorage`、不带能力而会写的只有 TR-071（`facts.txt` 第 4 节）。`consumers.py` 是 `evidence/cycle-32/consumers.py` 去掉写回那个文件的一步。

## 7. 查出的问题

- 没有「应当关闭」的行。
- **一处现象，主 agent 已登记为 OOS-66**（在任务分支上；不是写面，不影响归类）：异步引擎已挂接、但在一个目标上没有定义时，工厂的 handle 交回 `Async`，派发成功，没有任务，没有报错，目标列留空；绑定声明了 `async_config` 时也一样（探针 vu5a、vu5d）。引擎的 `on_async_scheduled` 找不到条目时什么也不做（`src/async_computations/engine.mbt:824`）。
- 探针 vu1 里，第一阶段钩子交回一条没有对应行的 `Create`，字典里的计数由 1 变为 2。这是 OOS-23 已登记的情形；那里写的后果是发件箱多一行；派生值跟着偏，是同一情形的另一个后果。

## 8. 请验收者单独看的行

- **HX-074**：归类由交回的事件定，不是由上下文定。
- **HX-001、HX-080、HX-081**：归类不再是关闭类，理由是经句柄还剩下 SN-007 与 TR-071 两种写。
- **TR-159 至 TR-162**：没有逐个方法的探针；P2 按请求种类覆盖，P1 与 P2 的输出取自较早的提交。
- **TR-150、TR-152 至 TR-157**：原来的末段照留，开头讲属主来源的一段换成写全名字的同一段话。

## 9. 核对

| 项 | 命令（仓库根） | 结果 |
|---|---|---|
| 第七步：恰好变给出的行、归类取值合法、位置都对得上 M4 的 `src/`、依据写出每个位置所在声明的名字 | `python3 -B docs/write-surface-closure/evidence/cycle-55/lane-d-u2/check.py 8a0fb2d1 <22 行>` | 22 行，408 个位置，错误 0；输出 `checks.txt` |
| 返工与第七步一起 | 同一脚本，起点 `508db175`，35 行 | 510 个位置，错误 0 |
| 重新生成 | `bash docs/write-surface-closure/evidence/cycle-30/regen.sh WORKTREE <目录>` | 再生成一次相同，违例 0 |
| 两份人口文件的位置 | `python3 -B docs/write-surface-closure/evidence/cycle-54/lane-a/population/positions.py` | 288 行，错误 0 |
| 加闸、改为私有、保留的前提 | `python3 -B docs/write-surface-closure/evidence/cycle-54/lane-a/closing_rows.py` | 没有 `FAIL` |
| 依据用的其余事实 | `bash docs/write-surface-closure/evidence/cycle-55/lane-d-u2/facts.sh`；`sn.sh <临时目录>` | `facts.txt`、`sn.txt` |
| 探针 vu1 至 vu5 | 见 `probe.txt` 第一行 | 5 个都通过 |

22 行：`HX-074,HX-077,HX-084,HX-005,HX-001,HX-078,HX-080,HX-081,TR-159,TR-160,TR-161,TR-162,TR-150,TR-152,TR-153,TR-154,TR-155,TR-156,TR-157,HX-052,HX-085,HX-086`

返工的 13 行：`HX-121,HX-123,HX-082,HX-083,HX-154,HX-155,HX-185,HX-186,HX-187,HX-188,HX-189,HX-190,HX-205`

`population.md` 里另有随之变的计数、第 6 节的组与附录 H，`check.py` 打印前两种。未归类的行由 108 变为 105。

## 10. 没有验证的

- 探针只在 native 与 SQLite 上跑，没有跑 js 与 PostgreSQL（容器引擎停着）。
- 探针 vu1 至 vu3 的计算目标是一列；目标是实体、关系、字典项、一组列的没有试。HX-077 里经借来的上下文再排计时器也没有试。
- vu5 的绑定是 `Custom`；工厂为 `RecordStateMachine` 的绑定交回异步 handle 的情形是读码。
- 迁移重算时运行工厂交回的异步 handle 没有试。
