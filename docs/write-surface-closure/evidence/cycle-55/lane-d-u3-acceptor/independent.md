# 独立判断（读工作者的提案、`lane-d-u3/` 与第二个提交的内容之前写）

读过的：任务文件、设计 D-19 与契约 1 C 类、N-236 至 N-271、上一次的验收记录、`f779d767` 的两份人口文件、M4 的 `src/`、P1 在 M4 上的输出（lane-c 分支）。派发告诉了我的：79 行补四样、三行改一句、异步绑定与没有属主的上下文是可疑处；这几样相合不算独立的证据。提交标题与文件名见过。

## 命令

`python3 -B candidates.py f779d767 > candidates.txt`：起点上归「由声明驱动的框架写」或「内核跨包管道」的行，B、C 路的除外，共 170 行；裁定段里缺四样（P1 的输出、属主、P2、附录 F）之一的，151 行。命令只看字，要不要写由下面的判据定。

## 判据

要写的：计算的写经本行发生。即 (a) 本行自己到达 P1 的写声明，或内核按本行的输出去写；(b) 把带属主的上下文借出；(c) 造、登记、交出、选定随后由内核运行的 handle，或定它的属主；(d) 使计算运行的入口，或把这种入口交到应用手里的引擎。

不要写的：(e) 写只限框架表，由框架的语句定死，P1 列在排除表里；(f) 没有写；(g) 管道，归类靠能力参数，不靠规则。

一句「四样见某行」够，条件是那一行的情形相同。

## 请求种类由属主的目标定（`src/runtime/write_authorization.mbt:213` 起）

| 目标 | 许可的请求 | 附录 F 里除点名的记录外还有由声明决定的对象的行 |
|---|---|---|
| 实体 | `EntityRows`、`InternalState`、`Timer`（带不带宿主都行） | `insert_entity_row_in_tx`、SW-036、`upsert_entity_row_by_key_in_tx`、SW-027 |
| 关系 | `RelationLinks`、`InternalState`、`Timer`（同上） | `insert_relation_link_in_tx`、SW-039；SW-029 没有别的对象 |
| 一列 | `RecordColumns`、`InternalState`、`Timer`（带宿主）；绑定声明了 `auto_create_host` 时另有 `GroupHost` | SW-036、SW-013、SW-039、SW-015；目标是 `_isDeleted_` 而输出把它置真时 SW-027；`GroupHost` 是 `ensure_entity_row_by_key_in_tx` |
| 几列 | 同上，没有 `GroupHost` | 同上，没有 `ensure_…` |
| 字典项 | `GlobalValue`、`InternalState`、`Timer`（不带宿主） | 没有（SW-003、SW-009、SW-032、SW-034 都写「无」） |
| 没有属主 | 只有 `ProcessFence`，且只在给钩子的上下文上 | SW-036，补丁只有声明的围栏列 |

- `auto_create_host` 只有九种内建聚合的绑定能声明（`src/core/compile.mbt:1462`–`:1475`）；异步的配置只有 Transform、Custom、KeyedProjection 三种有（`src/core/computation.mbt:1106`–`:1111`）。所以**目标上的绑定是异步的，或是 Custom 的，就没有 `GroupHost`，附录 F 也没有 `ensure_…` 一行**。
- 但应用登记给聚合种类的工厂可以交回任何 handle，包括异步定义造的（不要求绑定是异步的）：经工厂到得了的行，七种都许可。
- 计时器写 `_ScheduledTrigger_`，不在附录 F 里。

## 逐类

| 类 | 行 | 许可的种类 | 附录 F |
|---|---|---|---|
| 任何绑定的 handle 或属主 | SC-001、SC-003、SC-009、SC-013 至 SC-015、SC-017 至 SC-022、SC-025、SC-027 至 SC-030、SC-032、SC-033、SC-036、SC-039 至 SC-042、HX-005、HX-084、HX-121、HX-167、AD-010、OV-011 | 七种，没有 `ProcessFence` | 九行 |
| 限于异步绑定 | SC-004、HX-140、HX-141、HX-145、HX-092、AD-002、TR-013 | 六种，没有 `GroupHost` | 八行，没有 `ensure_…` |
| 限于 Custom 绑定的工厂 | SC-023、SC-024、SC-034、SC-035 | 六种，没有 `GroupHost` | 八行，没有 `ensure_…` |
| 目标是一列或几列 | SC-008、SC-016、AD-011 | `RecordColumns`、`GroupHost`、`InternalState`、`Timer` | SW-013、SW-015、SW-027、SW-036、SW-039、`ensure_…` |
| 目标是字典项 | SC-007、HX-123 | `GlobalValue`、`InternalState`、`Timer` | 没有 |
| 内核应用一种输出 | HX-122：`RecordColumns`；OV-001：`RecordColumns`、`GlobalValue`；OV-004（迁移置空）：`RecordColumns`；OV-014：同 OV-001 的两种；OV-008、OV-015：`EntityRows`；OV-009、OV-016：`RelationLinks` | 左 | HX-122：SW-036、SW-039、SW-027；OV-001 同；OV-004：SW-036、SW-039，不删行；OV-008、OV-015：SW-027、`insert_entity_row_in_tx`；OV-009、OV-016：`insert_relation_link_in_tx`；OV-014：SW-036、SW-039，经 OV-001 的一路另有 SW-027 |
| 换成另一种输出 | OV-007（归 OV-001 等）、OV-013（归 OV-004 等） | 引那几行 | 引那几行 |
| 计时器 | TR-036、HX-174；TR-145 已写三样，写集一句说没有别的对象 | `Timer` | 没有 |
| 序列计数器 | HX-230、HX-231 | `InternalState` | 已写 |
| 推进围栏 | TR-016 | `ProcessFence` | SW-036 |
| 使计算运行的入口 | TR-001、TR-128、TR-129、TR-096、TR-127；TR-132、TR-143、TR-112、TR-144、TR-164；TR-018、TR-019、HX-131；TR-038、TR-039、TR-006、TR-022 至 TR-024；TR-086、TR-087、TR-093 | 七种；经第一阶段钩子的另有 `ProcessFence` | 九行 |
| 交出这种入口的引擎 | HX-089 至 HX-092、HX-094、HX-095、HX-097、HX-115 | 引各入口行 | 引各入口行 |

## 可写可不写的

- SC-011：没有属主，一个写都不放行；写明了派生之后由 SC-016、SC-017 定属主。不补也成立。
- HX-001、HX-080、HX-081：只剩 TR-071 一处替序列写，行里已点了它，TR-071 四样齐。
- OV-006、OV-012、OV-018：这一种输出自己不使内核经规则写；上下文方法的写与 `compute_full` 的输出归别的行。OV-012 交给 OV-005。
- HX-186、HX-187、HX-189、HX-190：同符号的行，已写「依据同该行」。

## 不要写的

- (e) TR-007 至 TR-012、TR-014、TR-015、TR-017、TR-025 至 TR-035、TR-037、TR-040 至 TR-042、TR-092、TR-094、TR-095、TR-097、HX-088、HX-096、HX-114、AD-001、AD-003 至 AD-008。
- (f) SN-007、HX-172、HX-196、HX-197。
- (g) TR-158、HX-052、HX-059、HX-154、HX-155、HX-185、HX-205。
