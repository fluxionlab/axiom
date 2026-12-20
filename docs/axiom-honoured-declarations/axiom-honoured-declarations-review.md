# 设计评审账本

跨轮追加，不覆盖。类别：blocking（阻塞）、note（注意事项）、out-of-scope（范围外）。状态：open、closed、rebutted、note。

| id | 轮次 | 类别 | 攻击对象 | 后果或内容 | 状态 | 处置说明 |
|---|---|---|---|---|---|---|
| B-01 | d0 | blocking | 契约:1、2、3 的「真实切片上的运行」「资格化方式」字段与第 7 节估算 | 后果：与 Task 明文约束冲突（评审条件 3、设计文档要求 5 属按原文执行的内容，运行记录中「目的仍被满足」的偏离说明对它不适用）。(1) 三份契约的单位成本均写「未计时」，基线日志也无计时，C=9 没有任何实测数字支撑；(2) 切片上运行的只是断言缺陷存在的探针（native + SQLite），契约自己的通过路径没有在任何一个成员上运行过：没有一条按 REQ-09 写成的红测试，没有一次 escape-proof.sh 的 red [test-failure] 输出，契约 1 的 B 类归类只做了 3/16，契约 2 的归类依据「目标不可能挂 RSM」未试行；(3) 契约 1、2 的切片（探针）没有在 PostgreSQL 与 js 上运行，契约 1 的 src/core 部分没有在 wasm-gc 上运行（基线 CI 在这些后端与目标上跑的是既有测试，不是契约的成员），这一点只在背景中说明，没有列入风险清单；(4) 三份契约都没有「资格化方式」字段，B 类判定器（一次性检索的人口 + 逐点归类）没有正反对照。要成立：每份契约按其写明的命令在至少一个真实成员上运行一次，给出通过、失败、未知的计数与清单位置；单位成本由不少于 5 个实际处理的样本取中位（人口不足时全查）；未实测的后端与目标逐项列为风险并写明消除它的里程碑与分支；估算引用这些数字。评审只读码核对了设计引用的代码位置与三项人口计数（16、20、13），并在临时克隆中重跑探针（输出与 run.log 一致，evidence/d0/review/probe-rerun-summary.txt），这些不能代替作者的切片运行。 | closed | d1: 修：三份契约按其命令在真实成员上运行（5 个红测试 x 3 组合共 15 次 escape-proof，全部 red [test-failure]；判定器正反对照 2 次；完整 CI 一次 149 秒；快照比对及负对照），人口 19 与 20 处全部试归类，补资格化方式字段，未实测组合列为 R-09，未执行成员列为 R-08，估算引用实测。证据 evidence/d1/slice-report.md |
| B-02 | d0 | blocking | D-04、D-06（并波及 D-05）在按键 upsert 路径上的入口次序与「存储层不变」 | 后果：关键技术主张未验证（D-04 的入口次序对五种建行形态都成立），且在按键 upsert 形态上被证伪后须改变方案（D-06 的「存储层不变」或入口的职责划分）。适用条件：并发首插竞争，见下。证据：ERStorage::upsert_by_key_in_tx 的冲突分支把调用方 fields 中出现的每个键都写入更新补丁（src/storage/concurrency_primitives.mbt:1083-1099），Literal 默认值只在插入列循环中补入、不进补丁（同文件 914-929）。评审实验（evidence/d0/review/zz_review_u_test.mbt 与 review-u.log，基线 6f3c484，native + SQLite）：(a) Schema::compile 接受在 KeyedProjection 目标实体上声明 NowMs 默认值，也接受在其上再挂 RecordStateMachine，该组合可达；(b) 对已存在的键再次 upsert 且 fields 带有预先解析的值时，first_seen 100 变为 200、status published 变为 draft、version 3 变为 0；(c) fields 不带这些键时行保持不变，Literal 默认列不被重置。可达范围（评审核对了句柄的三个调用点，src/computations/keyed_projection.mbt:1331-1335 与 1402-1409、1529-1536、2609-2615）：句柄先以行锁按键查找，键已存在时走 update_owned_entity，不经过建行入口；upsert_owned_entity_by_key 只在查找未命中时调用，所以存储层的冲突分支只在两个事务并发首插同一自然键时命中（源码注释即写明 concurrent insert race；SQLite 单写者下实际不可达，PostgreSQL ReadCommitted 下可达）。在该竞争下，按 D-04 的次序（解析时钟默认值、物化 RSM 初值、再调用存储层）且存储层不变，后到事务会把先到事务已插入行的 NowMs 列改写为自己的时钟值，并把状态与版本写回初值（先到事务在同一事务内已推进状态机时即为状态回退），与 REQ-06「规则与 Literal 一致、仅当调用方未提供该键时应用」不一致；普通的再投影不受影响。评审实验是对存储层冲突分支的直接调用，没有构造并发竞争。要成立：设计写明按键 upsert 命中已有行时，时钟默认值与 RSM 初值不作用于该行，并写明由哪一层保证；需要存储层配合时相应修订 D-06 的「存储层不变」；该行为以存储层冲突分支上的实验确立，或把并发首插竞争列为 M-02 的验收对象并写入风险清单。同类检查范围：ensure_record_by_key_in_tx 冲突时不改行（读码），无此问题；设计应对 D-04 列出的五种建行形态逐一写明「命中已有行」时的行为。 | closed | d1: 修：D-04 写明五种建行形态命中已有行时的行为与保证层；时钟默认值与 RSM 初值定为仅插入值；按键 upsert 经存储层新增的可选仅插入字段参数传入，D-06 的存储层不变相应修订；冲突分支的确定性测试列为 M-02 验收对象并登记 R-07 |
| B-03 | d0 | blocking | R-06 的范围与契约 1、契约 2 的验收命令 | 后果：重做已完成里程碑的工作。AXIOM_Q06_SNAPSHOT 逐字节一致是 REQ-11 的承重条件（残余 0），快照含 migration 的 v1_model_hash、v2_model_hash、diff_hash 以及挂有 RecordStateMachine 与 Outbox 的行内容；设计只在契约 3（M-03）比对快照，R-06 只覆盖 D-07 的计划字段。M-01 改动分类并触及 migration/manifest.mbt:3211、3270 所读的判定，M-02 改变建行的事件形态与列值，两者引入的漂移不会使任何测试失败（快照只被打印，sqlite 与 postgres 互比），要到 M-01、M-02 已完成之后才暴露。评审读码：产生快照的场景当前不含 NowMs、事件轨 Transform、retention 与 PII，挂 RSM 的行经直接事实写入建出，漂移概率不高但没有被任何里程碑的命令排除。要成立：每个里程碑的验收命令都包含快照两行与基线的比对，R-06（或新增风险）覆盖 D-01 至 D-06 的改动并写明漂移时的分支。 | closed | d1: 修：快照比对命令（evidence/d1/logs/snapcmp.sh，含正反对照）写入共同字段并进入每个里程碑的验收命令；R-06 扩大到 D-01 至 D-07 并写明漂移分支 |
| N-01 | d0 | note | 契约 1 的 B 类人口 | 按函数名检索得到的 16 处不含经 Schema::derived_entities() / derived_relations() 读取同一分类的消费者：src/runtime/protocol.mbt:1635、1639 由这两个列表构造 DerivedFieldGuard（compliance.mbt 的两个跳过点实际读的是这份副本），src/core/compile.mbt:1454 另有一份 derived_entity_targets 的推导。Task 按函数名定义人口，故不阻塞；REQ-01 要求调用点不各自重新推导，归类时应一并覆盖这些读取点。 | note | |
| N-02 | d0 | note | 契约 2 的 B 类人口 | 评审对照 src/storage/pkg.generated.mbti 的 ERStorage 公开方法核对：20 处、全部在 src/runtime 成立；update_with_relations*、create_with_relations*、upsert_by_key 与各非事务形式在 src/storage 之外没有非测试调用。人口之外另有两类建行未被列出：src/async_computations 与 src/migration 中直接拼写的 INSERT（评审读到的目标均为框架内部表、影子表与字典表），以及存储层内部经外键字段隐式建立关系的路径（关系挂 RSM 时是否可达未核）。归类清单应把这两类列出并写明依据。 | note | |
| N-03 | d0 | note | 契约 2 的 A 类判据「无补初值 Update」 | 探针 H7 在已物化的处理器建行路径上得到 [Create, Update]：RSM 拥有的非状态列与带 compute_value 的状态节点在建行后由状态机补写属现有设计（rsm_init.mbt 对 compute_value 节点跳过物化）。判据应限定为「不出现只为补初始状态或初始版本的 Update」，否则验收会把这类 Update 判为缺陷。 | note | |
| N-04 | d0 | note | D-01 的判定依据 | is_event_based() 为真且目标为实体或关系的绑定不只有同步的事件轨 Transform：带 async_config 的 Transform 与事件型 Custom 的异步返回经 replace_entity_records_in_tx / replace_relation_links_in_tx 整体删除并重建目标记录（src/async_computations/handle.mbt:126-168、185-199）。在这类目标上按事实实体执行的擦除与 retention 会被下一次异步返回覆盖。探针只执行了同步事件轨 Transform 一种成员；其余成员（事件型 Custom、异步变体）未列入风险清单。 | note | d0: 限定：整体替换发生在异步返回为 EntityRecords / RelationLinks 时；validate_async_config（src/core/schema.mbt:1776 起）只校验数值，评审未见把 async_config 限定在数据轨的编译期校验；该组合的可达性只读码、未执行。 |
| N-05 | d0 | note | D-07 的适用入口 | BusinessTransactionScope::dispatch 在外层事务内以外层隔离级执行交互（src/runtime/business_transaction.mbt:405-416），不经过 controller.mbt:3859 的选定点，也无法在 BEGIN 前定级。Task 把业务事务内写入的隔离级划在范围外；设计应写明该入口不在 D-07 之内，避免验收时被当作漏项。 | note | |
| N-06 | d0 | note | 允许变更清单与 D-08 | REQ-08 要求删除 README.mbt.md 与参考原型测试中的空处理器注册，这些是对既有测试文件的修改；清单只预留了 R-03、R-04、R-05 产生的候选，契约 3 的 B 类核对按现文会把 D-08 的改动判为清单之外。清单应写明 REQ-08 的条目怎样进入。另：R-03 只统计在状态派生视图上声明 retention 的既有测试；开启 run_retention_after_dispatch 且在事件折叠实体上声明 retention 的既有测试在 D-03 之后行数会变化，同一步应一并统计。 | note | |
| N-07 | d0 | note | M-02 第 2 步与 R-05 的排期 | M-02 第 2 步把 18 处调用点迁移、NowMs 的全部路径与两条台账捆在一步，独立行为规则超过「步的大小」对可执行门禁主导的步给出的上限。R-05（隔离级提高后 PostgreSQL 上既有并发测试是否稳定）是清单中对核心目标影响最大的不确定量，被排在最后一个里程碑，且其不稳定分支只写「提请复评」；D-07 与 M-01、M-02 无代码依赖。 | note | |

## 评审结论 · d0（首次立项的评审）

**结论：需要修订。** `design-round` 由 0/3 记为 1/3，`status` 保持 `立项中`。

按「评审条件」逐条：

1. **没有未反驳的阻塞问题** — 不成立。B-01、B-02、B-03 为 `open`。
2. **每条核心目标有契约、字段齐全、残余与 Task 一致、全称要求写明确立方式** — 部分成立。三份契约与三条核心目标一一对应，残余容忍 0 与 Task 一致，REQ-01、REQ-05、REQ-10、REQ-11 的全称部分各有人口与核对方式；三份契约都缺「资格化方式」字段（并入 B-01）。本任务不涉及模型能力。
3. **每份契约在真实切片上运行过一次，有计数与测得的单位成本；未验证部分列为风险；估算使用这些数字** — 不成立（B-01）。
4. **每条风险有消除方式，立项期义务已退休，第一个里程碑是竖切片** — R-01 至 R-06 各有消除方式与所在步，M-01 第 1 步是贯通 `src/core` 到 `src/runtime` 的竖切。B-02 指出的主张（D-04 的入口次序对按键 upsert 形态成立）没有验证，评审在存储层冲突分支上取得了反例；其可达范围限于并发首插竞争，设计需写明该分支的行为并修订受影响的决定或把它列为风险；R-06 的范围不足（B-03）。

评审亲自核验的事实：

- 设计第 1 节引用的代码位置逐一读码，均与所述一致；三项人口计数（`is_derived_*` 16 处、存储层建行调用 20 处、RSM 物化调用 13 处）以一次性检索复核一致；20 处对照 `src/storage/pkg.generated.mbti` 的公开方法核对无遗漏（N-02 列出人口定义之外的两类）。
- 探针在临时克隆（`6f3c484`，native + SQLite）重跑，11 个测试通过，`PROBE` 行与 `evidence/d0/probe/run.log` 排序后无差异（`evidence/d0/review/probe-rerun-summary.txt`）。
- B-02 的实验：`evidence/d0/review/zz_review_u_test.mbt`，输出 `evidence/d0/review/review-u.log`（对存储层冲突分支的直接调用）；句柄调用点读码核对后，该分支的可达范围限定为并发首插竞争，B-02 的正文按此口径写。
- 基线日志：`wasm-gc 74/74`、`native 650/650`、`js 649/649`，快照行 4 行；日志不含计时。
- R-01 的问题在代码中已有答案可查：`SchemaError::DuplicateDerivedOwner`（`src/core/compile.mbt:2355-2368`）拒绝同一目标的第二个拥有者；仍按设计在 M-01 第 1 步以测试确认。

未重开的事项：D-02、D-03、D-07 的取舍来自 Task「价值判断」中负责人已确认的结论，评审未发现推翻它们的证据。N-01 至 N-07 为注意事项，不阻塞，不要求写入设计。Task 已列出的范围外发现不重复登记。
