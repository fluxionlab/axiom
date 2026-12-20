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
| B-04 | d1 | blocking | R-08 的预定分支（及其对 D-01 判定的排除） | 后果：与 Task 明文约束冲突，且分支依据的关键主张未验证。(1) 核心目标 1 按谓词划定人口：目标为实体或关系、规格 is_event_based() 的绑定所建记录，@pii 与 retention 都按事实实体处理；Task 价值判断写明 REQ-04 取「事件折叠实体生效、状态派生视图编译期拒绝」，编译期拒绝只授权给状态派生视图。R-08 的分支在 M-01 第 1 步、不经评审即把「会被整体重建」的事件折叠目标从 D-01 排除并在其上拒绝 @pii / retention，等于删去核心目标 1 应覆盖的对象（固定约束 1），并代用户作范围判定（固定约束 5）。(2) 分支的前提「声明无法兑现」未验证且读码不支持：整体替换由异步回调在运行时的返回值决定（EntityRecords / RelationLinks 才替换，Mutations / Value / NoOp 不替换，src/async_computations/handle.mbt:181-205、295-346），声明层只有 async_config 是否存在，编译期无法区分「会被整体重建的目标」；擦除与 retention 在执行时刻对这些行照样生效，之后的异步返回是目标拥有者的一次新写入，与处理器在擦除后重建事实行同性质。要成立：R-08 的各结果分支不得把 is_event_based 目标移出核心目标 1 与 D-01 的覆盖；若 M-01 第 1 步取得证据表明某类成员上的声明确实无法兑现，分支写为按「何时复评」③ 提请复评并按固定约束 5 交负责人，而不是预先授权排除。同类检查范围：R-01 的分支（混合拥有者时编译期拒绝）已由 DuplicateDerivedOwner 使其不可达（d0 评审读码），不受影响；其余风险分支未见缩小核心目标人口的写法。 | closed | d2: d1 补充：Task 价值判断中「具体取舍由负责人委托主 agent 作出」只覆盖开工前已向负责人逐项陈述并确认的取舍（REQ-02、REQ-04、REQ-05、REQ-06、REQ-07 各一条），不含对事件折叠目标的编译期拒绝；同节「降级分支」写明三条核心目标都不可降级。正文中「之后的异步返回与处理器在擦除后重建事实行同性质」为读码推断，未执行；在途异步任务可能写回擦除前的数据，这一点由 M-01 第 1 步的 R-08 测试取得事实，本项的成立只依赖 (1) 与「整体替换由运行时返回值决定」这一读码事实。；d2: 修：R-08 的分支不再缩小覆盖或预先决定编译期拒绝，异步变体与同步成员同在核心目标 1 之内，证据不利时提请复评并交负责人；同类位置 R-01 的分支一并修正 |
| B-05 | d1 | blocking | 契约:1、2、3 的快照比对（第 5 节「资格化方式」）与 REQ-11 的基线锚点；同根因波及设计引用的全部 *.log 证据 | 后果：判定器的正反对照不真实（关键技术主张的验证不真实），且每个里程碑的验收命令在 Task 规定的验收环境中对未改动的树判失败。证据：.gitignore:14 为 *.log（git check-ignore -v 确认），evidence/d0/baseline-ci-7a476fd.log 未被跟踪；Task 任务特定说明 10 与验收者段要求在本分支最后一个提交的干净克隆上核验。评审在 d80e696 的干净克隆中按设计原文执行 snapcmp.sh：基线文件不存在，sqlite 与 postgres 均 DIFFERENT，退出码 1；同一 CI 日志改用 worktree 中基线日志的绝对路径则 identical、退出 0（evidence/d1/review/review-d1-summary.txt 第 3 项）。立项实验的正对照是在基线文件存在的环境中取得的，不代表验收环境。REQ-11 的承重比对锚点只存在于一个工作树的被忽略文件中，也不随 PR 交付。同类检查范围：设计与账本引用的 evidence/d0/probe/run.log、evidence/d0/review/review-u.log、evidence/d1/logs/ep-*.log、evidence/d1/logs/ci-acc5898.log 同样因 *.log 未被跟踪，干净克隆中不存在；验收者与后续评审按「只读文件」复核时取不到。要成立：快照比对的基线锚点在本分支的跟踪文件中，判定器的正反对照在干净克隆中重做（未改动的树退出 0、改 1 字节退出 1）；设计引用为证据的其它日志在干净克隆中可读，或设计写明它们的获取方式。 | closed | d2: 修：21 个被忽略的 .log 证据以 git add -f 入库，此后文本证据用 .txt；干净克隆中按相对路径运行快照比对退出 0、负对照退出 1（evidence/d2/snapcmp-clean-clone.txt）；同类位置 gh pr view 改为显式 --repo |
| N-08 | d1 | note | 契约 2 A 类的「关系建行（联结表与内联外键两种存储形态）」 | 带属性的关系一律映射为联结表，内联外键关系没有属性列且建链时带属性即报 UnknownProperty（src/storage/table_map.mbt:1214-1216、2420-2421；er_storage.mbt:4256-4262）。RSM 状态 / 版本列与 NowMs 默认列都是记录属性，因此内联外键形态上不存在挂 RSM 或 NowMs 的关系行，该形态的 A 类测试无法构造；按 REQ-05 归为「目标不可能挂 RSM」并附上述依据即可，不应作为缺测试判失败。另：存储层内部隐式建链只在 create_with_relations_in_tx / update_with_relations_in_tx（relation_writes.mbt:1316、1527、1603），src/storage 之外没有非测试调用，D-04 对 src/runtime 20 处的人口因此完整。 | note | d2: d1 补充（已读码核实）：BindingTarget::Properties 要求每个属性在该记录上声明（src/core/compile.mbt:719-735），关系一旦带属性即映射为联结表；ERStorage::create_in_tx 的建行体只对内联外键做端点前置检查，不写联结表行（er_storage.mbt:812-835）。 |
| N-09 | d1 | note | 设计第 2 节允许变更清单与第 4 节编号 | 第 2 节允许变更清单的 REQ-08 一行与表头之间有空行（设计第 51 行），渲染后脱离表格；第 4 节风险顺序为 R-01..R-06、R-08、R-09、R-07。均为排版，不影响判定。 | note | |
| OOS-01 | d1 | out-of-scope | src/migration/diff.mbt:4132-4148 的计算接管审查 | 迁移把「原为事实、现有计算拥有者」判为接管，理由文本为 existing output must be discarded before rebuild，该前提假定目标可由现存状态重建；事件折叠目标的源事件被擦除或过期后，丢弃即丢失权威行。manifest.mbt:3211、3270 读取的 is_derived 供给该检查（slice-report.md B1 #17、#18）。属 Task 划定的范围外（迁移重建），本任务不改；是否开 issue 由负责人决定。 | note | |
| N-10 | d2 | note | R-08 的消除时点与 M-01 第 1、2 步的划分 | R-08 写明 M-01 第 1 步确认事件型 Custom 与异步变体上 retention 与擦除在执行时刻与同步成员一致，并在第 1 步退休；但事件折叠目标的擦除在第 2 步才实现，第 1 步时两类成员的擦除都仍被跳过，此时的一致是空真。按目的应为：第 1 步确认两类成员可达且 retention 一致；擦除一致在第 2 步确认后 R-08 才完全退休。另：账本 B-04 处置说明把在途异步任务在清理之后写回擦除前数据列为读码推断、未执行，R-08 的测试应执行并记录这一事实。均限于 M-01 内部，不触及核心目标覆盖，不阻塞；已写入验收记录的下一步预期。 | note | |
| B-06 | c3 | blocking | M-01 第 2 步的完成条件；契约:1 的 A 类（REQ-03 的确立方式） | c3 复评。后果：核心目标 1 与 REQ-02、REQ-03 不成立，且由本任务改动造成。专用事件实体中主体的事件行由两套擦除实现之一处理，副作用集合由认领阶段决定，而不是由实体的声明决定。执行确认（evidence/cycle-4/review/review-probes.txt）：(1) P7，自身声明 @pii ExternalBlobRef 的专用事件实体：HEAD 上 blob、hook 快照、records 计数、提交的 Delete 事件四项全部缺失，7a476fd 与 e5fdf95 上四项俱在（84a132a 引入）；(2) P8，对专用事件实体的数据型 keyed Count：HEAD 上擦除后派生计数停在旧值。自身无 @pii 时，03b0194 起即如此（第 2 圈锁定的成果同样受影响，锁定测试只断言行的最终状态）；自身有 @pii 时自 84a132a 起，基线与 e5fdf95 上计数正确。原设计与验收口径没有定义这类行的副作用集合，两次返工都在这一空白上自行取舍。要成立：写明逐行类别的效果表与取舍依据，写明单一实现的结构性条件，验证方法换成对同构事实实体的差分对照。 | closed | c3: c3 复评：口径、取舍、结构性条件与验证方法已写入设计第 2 节「REQ-03 的口径」，并转为 M-01 第 2 步返工的完成条件（验收记录「下一步要达成的结果」）；实现由返工工作者完成，验收者核对 |
| N-11 | c3 | note | 第 2、3 圈的工作者取舍与验收口径 | 第 3 圈返工的工作者把「事件行由 Phase D.1 独占」作为实现选择，未就副作用集合提问。目的（与 _InteractionEvent_ 相同处理）只在行的去留这一层满足，副作用随之丢失；这项偏离已按未完成处理（第 3 圈不接受）。第 2 圈对「自身无 @pii 的专用事件实体」锁定的成果，其断言不覆盖变更事件与传播（P8 dedicated），属验证缺口：锁定的断言继续成立，补足的效果按 B-06 写入完成条件，不算改动锁定条目。 | note | |
| N-12 | c3 | note | 核心目标 1 的人口：同时带 event_deps 与 data_deps 的 Custom | 第 2、3 圈验收者供参考项。ComputationSpec::is_event_based 对 Custom 要求 event_deps 非空且 data_deps 为空（src/core/computation.mbt:1099）；Task 以 is_event_based() 划定核心目标 1 的人口，该组合归状态派生视图、擦除跳过，符合 Task 文字，不是覆盖缺口。是否把混合依赖的 Custom 视为权威状态属 Task 定义层面的问题，由负责人决定。 | note | |
| OOS-02 | c3 | out-of-scope | EventSource 的事件实体 | dispatch_event_source 把事件行写入 EventSource.entity_name 指名的实体；其中属于被擦除主体的行不在 REQ-03 的文字范围内（REQ-03 只提 Interaction.event_entity_name），未核查。第 2、3 圈验收者供参考项。 | note | |
| OOS-03 | c3 | out-of-scope | _InteractionEvent_ 行删除不传播 | erase_subject 删除 _InteractionEvent_ 行时不产生可传播的变更事件。以 _InteractionEvent_ 为数据源的数据型计算（scheduler.mbt:720 的 data_interaction_event_subscribers）在擦除后停在旧值：P8 default 在 7a476fd、e5fdf95、HEAD 上相同，属基线既有行为，本任务未改变。 | note | |
| OOS-04 | c3 | out-of-scope | ExternalBlobRef 按内容寻址时的跨主体共享 URI | 两个主体的 blob 内容相同时共用一个 URI，擦除其中一个主体会删除另一主体仍在引用的 blob（第 3 圈验收者在 e5fdf95 上观察到，P6 初版）。属既有行为，与本任务改动无关。 | note | |
| OOS-05 | c3 | out-of-scope | 删除行时未按主体匹配的 ExternalBlobRef 列 | 擦除删除整行时，只回收按被擦除主体匹配的 @pii 列的 blob。同一行上其它 ExternalBlobRef 列（另一主体的 @pii 或非 @pii 列）引用的 blob 成为孤儿，之后的擦除也找不到它（读码：compliance.mbt collect_pre_erasure 只看 matched_columns；仓库没有删除行时的通用 blob 回收）。事实路径 Erase 的基线行为即如此。本任务新增的删行使它在新的行上出现（P9，evidence/cycle-4/review/review-probes.txt）：K2 类事件行自 03b0194 起、K1 在 Pseudonymize 下自 84a132a 起，基线上这些行被保留或改写、blob 仍被引用；M-01 第 1 步的事件折叠实体 retention 删行同样不回收 blob。按设计第 2 节「REQ-03 的口径」取舍 3 不作为缺陷：核对过的要求句子（核心目标 1、REQ-02、REQ-03）与项目权威文档都不要求回收未声明 @pii 的列，仓库其它删行路径也不回收。安全回收需要引用检查（内容寻址共享 URI，OOS-04），属新机制，交负责人。 | note | |
| N-13 | c10 | note | REQ-06 的确立方式：合并记录默认值的声明优先次序 | 入口 clock_default_properties（src/runtime/row_insert.mbt）复写了存储层取 Literal 默认值的声明次序（自身声明在前、合并公共属性在后、第一个带默认值的声明决定），是同一规则的第二个实现。输入自身声明 NowMs 与合并公共属性同名 Literal 的组合可编译、可达；现行为正确（入口取自身声明），但把次序反过来的变异下全套 native 804/804 通过，没有测试拒收（evidence/cycle-11/review/merged-default-precedence-probe.txt）。按 escaped-defect SKILL 第 3 节「第二写者」须由测试绑定。本次改动造成（D-06 引入入口解析），当前树中无成员被掩盖为错，属验证缺口。处置：列入 M-03 第 2 步完成条件（实体与关系的合并输入，两种组合，SQLite 与 PostgreSQL；次序反转变异须被拒收），不重开 M-02。 | note | |
| N-14 | c10 | note | REQ-11 术语卫生的适用范围：docs/escaped-defects/ 台账 | 本任务六份台账（docs/escaped-defects/2026-12-20-* 中除 record-id-strategy 外）有五份含任务内部代号，正文共 42 处（第 N 圈、第 N 步、卡 C2-1/C3-1/C8-1、账本 B-06、OOS-03、探针 P7/P10 等，按去掉证据路径后计数）。验收记录每圈覆盖，这些卡号在 HEAD 上已无出处；台账是跨任务长期文档，main 上既有两份台账没有这类代号；项目画像第 5 节第 5 条的目的（自解释、无内部轮次代号）同样适用。裁定：适用。处置：列入 M-03 第 2 步完成条件；证据文件路径保留；D-n、REQ-n 只在台账写明设计文件路径时保留。src/** 与 README.mbt.md 的新增行检索为 0。 | note | |
| N-15 | c10 | note | REQ-06 的确立方式：Task 未规定的四个组合 | 第 8、9 圈验收者的裁定逐项核验后写入设计第 2 节「REQ-06 的口径」第 1–4 条：业务事务内派发取本次派发的 now_ms（基线 7a476fd 上 BusinessTransactionScope::dispatch 已自读 now_ms，测试 :854/:859 拒收变异 M13）；保留期维护等操作取调用方值或操作开始时一次读数（retention.mbt:421 的 effective_now 同时用于 TTL 截止与传播）；异步返回与迁移重建中计算读到的时间改为事务开始时的读数（docs/architecture、项目画像与 ComputationContext::new 注释均无相反契约）；迁移回填与重建各读一次时钟（回填不在 REQ-05 人口内，Task 要求回填不变）。均为填补未规定组合（固定约束 5），未放宽承重结果。附带：DefaultValueSpec::NowMs 文档注释未覆盖第 2 条，列入 M-03 第 2 步完成条件。 | note | |
| N-16 | c10 | note | REQ-03 的口径：schema 声明的默认事件实体上的 @pii | 第 5 圈主 agent 的回答（retro「回答工作者提问」）与验收者裁定把该格按 K1 处理，设计口径正文未写。核验：基线上该格表现出 C2-1 同类缺陷（evidence/cycle-5/acceptance/baseline-7a476fd-declared-default.txt），按 K1 处理同时满足 REQ-02 与 REQ-03，测试已固定。主 agent 的回答只涉及传播一项，与 K1 一致；未越过冻结项。处置：写入设计第 2 节「REQ-03 的口径」人口。 | note | |
| N-17 | c10 | note | D-07 的保守定级 | 含任一可串行化绑定的 schema 中，所有带处理器的非查询交互以 Serializable 执行，含只写不被观察的记录的交互；PostgreSQL 上重试率的影响不在 Task「隔离级的验证范围」之内。Task 价值判断已定取舍，不重开。D-08 删除空处理器后对应交互不再被提高，与 REQ-07 一致。 | note | |
| OOS-06 | c10 | out-of-scope | 直接调用 ERStorage 时合并输入上的默认值次序 | 输入自身声明 NowMs、合并公共属性同名声明 Literal 时，直接 ERStorage::create 写入公共属性的 Literal（5），而非留空：存储层看不到 NowMs，次序上落到下一条声明。基线行为；D-06 已写明直接调用不解析 NowMs，属 Task 的 REQ-05/06 人口之外（evidence/cycle-11/review/merged-default-precedence-probe.txt）。是否改为编译期拒绝这类组合或让存储层跳过被 NowMs 遮蔽的 Literal，由负责人决定。 | note | |
| N-18 | c10 | note | 第 5–10 圈验收者「供独立评审参考」中未在 N-13 至 N-17 处置的条目 | 逐条处置：(1) 第 5 圈：擦除不为任何实体新增 Outbox 条目，事实实体亦然；设计效果表中「传播到 Outbox」按「与同构事实行同等」判定（P11、P12，evidence/cycle-5/acceptance/）。接受，不改设计：契约本就以同构事实实体为对照。(2) 第 6、7 圈：入口暂无时钟参数（第 8 圈已加）；两包测试引用新符号使更早参照提交的 escape-proof 为 compile-failure（各步已按此选参照）；escape-proof.sh 只打印末 80 行（各圈以完整运行补归因，红绿仍取脚本结论）。均已消解或为工具特性，无需处置。(3) 第 9 圈：新测试的时钟在开事务前不推进，区分不了「事务开始时的读数」与「开事务前更早的一次读数」。两者之间没有可经公开接口推进时钟的点（读数是事务闭包的第一条语句，验收者读码），差别不可观察；接受读码确立。(4) 第 8、9 圈其余条目见 N-15。 | note | |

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

## 评审结论 · d1（首次立项的评审）

**结论：需要修订。** `design-round` 由 1/3 记为 2/3，`status` 保持 `立项中`。

上一轮 `open` 项的核验（`diff design-d1` 与亲自复跑）：

- **B-01 修订成立，维持 closed。** 三份契约各有资格化方式、真实成员上的运行计数与单位成本；未实测组合列为 R-09，未执行成员列为 R-08；估算引用实测。评审在 `d80e696` 的干净克隆中复跑 3 次 `escape-proof.sh`（成员 1、5 的 SQLite 与成员 4 的 PostgreSQL，native），均 `red [test-failure]`，失败值与 `escape-proof-summary.tsv` 一致；去掉红测试后完整 `bash scripts/ci.sh` 退出 0，146 秒，`74/74`、`650/650`、`649/649`（`evidence/d1/review/`）。快照判定器在验收环境中不可用，另立 B-05，不回开 B-01。
- **B-02 修订成立，维持 closed。** D-04 逐形态写明命中已有行时的行为与保证层，按键 upsert 的仅插入值经存储层可选参数进入插入列；冲突分支的确定性测试登记为 R-07 并列为 M-02 的验收对象，符合 B-02 给出的两种成立方式之一。存储层内部的隐式建链只在 `create_with_relations_in_tx` / `update_with_relations_in_tx`，`src/storage` 之外无非测试调用（N-08），D-04 的人口完整。
- **B-03 修订成立，维持 closed。** 快照比对进入每个里程碑的验收命令，R-06 覆盖 D-01 至 D-07 并写明漂移分支。比对命令在干净克隆中的可用性见 B-05。

按「评审条件」逐条：

1. **没有未反驳的阻塞问题** — 不成立。B-04、B-05 为 `open`。
2. **契约字段齐全、残余与 Task 一致、全称要求写明确立方式** — 成立。三份契约对应三条核心目标，残余容忍 0，资格化方式已补；契约 2 A 类中内联外键形态的测试无法构造（N-08），按 REQ-05 的「目标不可能挂 RSM」归类即可，不阻塞。本任务不涉及模型能力。
3. **每份契约在真实切片上运行过，有计数与单位成本，估算使用这些数字** — 成员运行与 CI 计时成立（评审复跑一致）；快照比对的正对照只在基线文件存在的环境中成立，在 Task 规定的干净克隆中对未改动的树判失败（B-05）。
4. **风险有消除方式、立项期义务已退休、M-01 是竖切** — 消除方式与竖切成立；R-08 的预定分支缩小核心目标 1 的人口，且其前提在声明层不可判定（B-04）。

评审亲自核验的事实：

- Pass 6 的 `needs_serializable` 只有 `binding_requires_serializable` 一个来源（`src/core/compiler_passes.mbt:1009-1021、1061-1075、1413-1433`），D-07 的「schema 级最高要求隔离级」定义与之一致。
- 带属性的关系一律为联结表（`src/storage/table_map.mbt:1214-1216、2420-2421`）；内联外键建链拒绝属性（`er_storage.mbt:4256-4262`）。
- 异步目标的整体替换由回调运行时返回值决定（`src/async_computations/handle.mbt:181-205、295-346`）；`AsyncComputationDef` 按 id 注册、只带 `data_dep_sources`（`types.mbt:203-251`，`engine.mbt:33-83`）。
- `.gitignore:14` 的 `*.log` 使 `evidence/` 下全部日志未被跟踪；干净克隆中按设计原文执行快照比对退出 1，改用工作树中基线日志的绝对路径退出 0。
- 快照内容不含隔离级或重试次数字段（对基线快照行检索 `isolation`、`attempts`、`Serializable`、`ReadCommitted` 均无命中），D-07 不直接改变快照文本。

未重开的事项：D-02、D-03、D-07 与 N-07 已有结论，未见新证据。N-08、N-09 为注意事项，OOS-01 为范围外，均不要求写入设计。

## 评审结论 · d2（首次立项的评审）

**结论：通过。** `design-round` 保持 2/3，`status` 由 `立项中` 改为 `实现中`，`next-step` 为 M-01 第 1 步。

上一轮 `open` 项的核验（`diff design-d2` 与亲自复跑）：

- **B-04 修订成立，维持 closed。** `diff design-d2` 显示风险段只有 R-01、R-08 改动：R-08 的分支不再把 `is_event_based` 目标移出 D-01 或核心目标 1，异步变体与同步成员同在覆盖之内，证据不利时提请复评并交负责人；R-01 的分支同样改为证据加提请复评。对设计全文检索「拒绝」「排除」「事件折叠」「is_event_based」：编译期拒绝只出现在状态派生视图（D-03、R-03、契约 1、M-01 第 1 步），D-01 至 D-03、契约 1 与 M-01 各步没有其它缩小事件折叠目标人口的写法。
- **B-05 修订成立，维持 closed。** 在 `a5a38fd` 的干净克隆中：`evidence/` 下 43 个文件被跟踪，其中 21 个 `.log`；按设计第 5 节写明的相对路径运行快照比对，未改动的 CI 日志退出 0，对同一日志 `AXIOM_Q06_SNAPSHOT:sqlite` 行改 1 字节退出 1（作者的负对照只用了空日志，本轮补做 B-05 要求的 1 字节对照）；设计、账本与运行记录引用的证据路径在克隆中全部可读。契约 3 的 `--repo fluxionlab/axiom` 与 worktree 的 `origin` 一致。输出 `evidence/d2/review/review-d2-summary.txt`。

按「评审条件」逐条：

1. **没有未反驳的阻塞问题** — 成立。B-01 至 B-05 均 closed 且修订经核验；本轮无新阻塞项。
2. **契约字段齐全、残余与 Task 一致、全称要求写明确立方式** — 成立（d1 已核，本轮差异只收窄了契约 2 A 类中不可构造的成员并给出依据，见 N-08）。本任务不涉及模型能力。
3. **每份契约在真实切片上运行过，有计数与单位成本，估算使用这些数字** — 成立。产品代码自 `7a476fd` 起未变（`git diff --stat 7a476fd..a5a38fd` 在任务目录之外为空），d1 评审在干净克隆中复跑的 escape-proof 与完整 CI 结论仍适用；快照判定器在验收环境中的正反对照本轮补齐。
4. **风险有消除方式、立项期义务已退休、M-01 是竖切** — 成立。9 条风险各有消除步与分支，均不属立项期义务；M-01 第 1 步贯通 `src/core` 分类到 `src/runtime` retention 与编译期拒绝。R-08 的消除时点与步划分的错位记为 N-10，限于 M-01 内部，已写入验收记录的下一步预期。

评审亲自核验的事实：

- `binding_requires_serializable` 对 `requires_serializable` 与数据轨 `Transform` 均返回真（`src/core/compiler_passes.mbt:1009-1021`），Task 背景所列两类触发条件都在 D-07 的「最高要求隔离级」之内。
- `is_derived_entity(` / `is_derived_relation(` 在非测试、非 `.mbti` 代码中 16 处（含 4 处定义），与契约 1 人口一致。
- `SchemaError::InvalidRetention(entity~, detail~)`（`src/core/errors.mbt:17`）可承载 REQ-04 要求的绑定说明；Invariant B 测试在 `src/runtime/v2_properties_and_routing_test.mbt:1860`。

未重开的事项：D-01 至 D-09 与 N-01 至 N-09 已有结论，未见新证据。N-10 为注意事项，不要求改写设计。

## 复评结论 · 第 4 圈（运行期复评，第 3 圈验收者提请）

**结论：继续。** `cycle` 3/10 记为 4/14（`C` 由 10 修正为 14，依据见设计第 7 节）。`status` 保持 `实现中`，`reentries` 不变。`next-step` 为 M-01 第 2 步返工，按设计第 2 节「REQ-03 的口径」执行。

**提请原因核验**：「何时复评」①（同一步连续第二次不接受）与 ④（同一失效因果跨圈重复逃逸）都成立。

- C3-1 在 HEAD 上复现，验收者 P6 原样复跑。
- 验收者只读码的三项，本轮在三棵树上执行确认（P7）：hook 快照、`records`、提交的变更事件。HEAD 上缺失，`7a476fd` 与 `e5fdf95` 上存在。
- 本轮另取得一项事实（P8）：对专用事件实体的数据型派生计数在擦除后停在旧值。
  - 自身无 `@pii` 的专用事件实体自 `03b0194` 起如此；第 2 圈锁定的成果也受影响。
  - 自身有 `@pii` 的自 `84a132a` 起如此。
  - `_InteractionEvent_` 在基线上即如此，属范围外，记为 OOS-03。
- 证据：`evidence/cycle-4/review/review-probes.txt`。

**两个问题的回答**：

1. *完成条件能否以有界的工作达成？* 能。
   - 人口是闭合的：专用事件实体中主体行的四个类别（K1–K4），以及效果表的五列。
   - 改动限于 `erase_subject_in_tx` 一个函数内两条路径的合并。
   - 不改任何 `D-n`、契约人口或里程碑划分。D-02 只管事件折叠目标，专用事件实体由 REQ-03 管。本轮写入的是 REQ-03 的口径与 M-01 第 2 步的完成条件，属「替换证明方法与附加要求」与「改变完成条件」的范围，不是技术再设计。
2. *继续推进是否仍是合理投入？* 是。
   - M-01 的其余成果已锁定：REQ-01、REQ-02、REQ-04、R-01、R-03、R-08。
   - 剩余缺陷只有一个机制。两次漏检的原因已查明：
     - 设计与验收口径没有定义「被擦除的行产生哪些副作用」，工作者两次在空白处自行取舍；
     - 验证只断言行的最终状态，看不到副作用。
   - 本轮对这两点各有修正：
     - 口径改为逐类别的效果表，并说明取舍依据；
     - 验证改为对同构事实实体的差分对照，比较全部可观察量。P7 已表明这类比较能区分三棵树。

**对上一圈预期的核对**（第 3 圈验收者写下的预期）：
- (a)、(b) 命中；
- (c) 部分命中，「M-01 判 `已完成`」未命中；
- 投入：工作者用时低于预计，而主要预期未命中，投入预计不准确。

**历次核对的读法**：
- 推进类预期：第 1 圈全部命中；第 2、3 圈各有一条未命中，两次都在 REQ-03 的专用事件实体上。
- 门禁类预期（CI、快照、红证明）：每圈都命中。

据此，问题出在完成条件的定义，不在执行能力，因此修正口径与验证方法，不换方案。

**对偏离的核对**：第 3 圈返工的工作者自行决定由 D.1 独占事件行，没有就副作用集合提问。这项偏离没有满足目的，已按未完成处理（N-11）。验收者用临时探针复现，证据存为 `.txt`，满足目的。

**模型放置**：同一步连续两次退回。按 Task「模型放置」，主 agent 应把这一步的工作者换为 Fable 5.2 high，并记入运行记录。

**验收者的参考项处置**：
- 混合依赖的 `Custom`：N-12，不是覆盖缺口；
- EventSource 事件实体：OOS-02；
- 共享 URI 的 blob：OOS-04；
- 删除行时未匹配列的 blob：OOS-05；
- `_InteractionEvent_` 删除不传播：OOS-03。

## 复评结论 · 第 11 圈（运行期复评，主 agent 请求，M-03 第 2 步之前）

**结论：继续。** `cycle` 10/14 记为 11/14，`C` 核对后不变（设计第 7 节）。`status` 保持 `实现中`，`reentries` 不变。`next-step` 为 M-03 第 2 步，完成条件按本轮增补。

**请求原因核验**：「何时复评」③ 成立。主 agent 提交的六项都涉及 REQ-06 与术语卫生的验收口径，属冻结项（验收契约）的解释，不能由验收者或主 agent 单方定稿。本轮另按复评第 1 步核对了第 5 圈主 agent 回答工作者的问题（N-16）：该回答没有越过冻结项，但口径正文没有写入，本轮补写。

**两个问题的回答**：

1. *完成条件能否以有界的工作达成？* 能。三条核心目标的实质行为已被验收锁定：M-01、M-02 `已完成`，REQ-07 第 10 圈成立。剩余工作的人口都是闭合的：
   - REQ-08：`README.mbt.md` 与 `src/mesh_reference_archetype_test.mbt` 中的 `register_action` 注册；
   - REQ-10：`git diff 7a476fd..HEAD` 中被修改的既有测试；
   - 本轮增补的三项：两种合并组合 × {实体, 关系} × {SQLite, PostgreSQL} 的测试；一段文档注释；五份台账中 42 处代号；
   - 门禁与开 PR。
2. *继续推进是否仍是合理投入？* 是。
   - 剩余投入约一步工作者与一圈验收。
   - 停止会使核心目标 3 的交付（PR）与 REQ-08、REQ-11 不成立。
   - 本轮增补的三项各自补上一处具体缺口：验证缺口、公开陈述与口径不一致、长期文档的可读性。成本都在一步之内。

**对上一圈预期的核对**（第 10 圈验收者写下，针对 M-03 第 2 步）：(a)–(c) 均判「无法判断」，该步尚未执行。
**历次核对的读法**：
- 推进类预期：第 2、3、8 圈各有一条未命中。前两次在 REQ-03 的副作用口径上，已由第 4 圈复评修正；第 8 圈在时钟普查的人口上，已由第 9 圈修正。第 1、5、6、7、9、10 圈命中（第 5–10 圈本轮逐圈读了 `retro.md` 的验收者记录，第 1–3 圈取第 4 圈复评的核对）。
- 第 6、7 圈的偏离（入口暂无时钟参数、`escape-proof.sh` 只打印末 80 行而另做完整运行归因、增加白盒测试与普查覆盖测试）各自写明了目的怎样仍被满足，核对成立。
- 门禁类预期：每圈命中。
- 同一机制的缺陷卡：多副本漂移 · runtime 累计 C2-1、C3-1、B-06 三张，已在第 5 圈结构性消除；多副本漂移 · 跨模块 C8-1 一张，已在第 9 圈闭合。
- 预计结束圈：M-01 后移一次（3→5），M-02 提前（5→4），M-03 未变。

据此判断推进方式有效，不需要再设计。

**六项的裁定**：
- 项 1–4 写入设计第 2 节「REQ-06 的口径」（N-15）。
  - 第 1–4 条核定验收者的裁定，均为填补 Task 未规定的组合，没有放宽承重结果。
  - 合并组合一项由本轮探针执行确认：现行为正确，但缺少拒收次序反转的测试（N-13），列入完成条件。
  - 直接调用 `ERStorage` 的同一组合记 OOS-06。
- 项 5：N-17，不重开。
- 项 6：N-14。台账适用项目画像第 5 节第 5 条，列入完成条件。
- 第 5–10 圈验收者留给独立评审的其余条目：N-18，逐条处置，均不改完成条件。

**亲自核验的事实**（证据 `evidence/cycle-11/review/merged-default-precedence-probe.txt`，其余为读码）：
- 基线 `7a476fd` 的 `src/runtime/business_transaction.mbt:316`：业务事务内的派发自读 `now_ms`。
- `src/now_ms_default_insert_paths_test.mbt` 的 `nmd_tx_audit_run`（`:820-851`）直接断言业务事务内派发建出的行取派发的 `now_ms`（20200），事务的审计行取事务开始时的读数（20000）。变异 M13 被 `:854`、`:859` 拒收，出自工作者的变异日志 `evidence/cycle-8/mutation-nowms-async-return.txt`，本轮未重跑。
- `src/runtime/retention.mbt:421`：`effective_now` 只读一次，同时用于 TTL 截止与传播。
- `src/migration/migrate.mbt:837` 读 `tx_now_ms`，之后 `recompute_executor.mbt:243` 的回填自读一次。
- `src/core/property.mbt:87-93` 的 `NowMs` 文档注释未覆盖接受调用方 `now_ms` 的操作。
- 合并组合：探针在干净克隆中执行（native + SQLite）。
  - `Schema::compile` 接受输入自身声明与合并公共属性同名、默认值不同的组合。
  - 入口取自身声明；直接 `ERStorage::create` 取公共属性的 `Literal`。
  - 把入口的声明次序反过来后，探针结果翻转，而全套 native 804/804 通过。
  - 克隆已删除，`src/` 未留文件。
- `src/**` 与 `README.mbt.md` 自 `7a476fd` 以来的新增行中，任务内部代号为 0。
- 台账中 `mechanism: admission-policy` 在本任务内出现两次。按 `.agents/skills/escaped-defect/SKILL.md` 第 5 节，PR 描述应点出；Task 禁止开 issue，整改 issue 交负责人。
