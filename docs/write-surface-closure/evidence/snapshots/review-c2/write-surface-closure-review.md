# 设计评审账本

跨轮追加，不覆盖。类别：blocking（阻塞）、note（注意事项）、out-of-scope（范围外）。状态：open、closed、rebutted、note。

| id | 轮次 | 类别 | 攻击对象 | 后果或内容 | 状态 | 处置说明 |
|---|---|---|---|---|---|---|
| B-01 | d0 | blocking | D-04（ComputationContext 写方法的归类判据）、F-10、契约 1 C 类的裁定依据（试归类第 8–11 行） | D-04 与 F-10 主张「方法体校验了所写对象是当前计算声明的目标」即属由声明驱动。实验证伪：计算上下文的属主取自 handle 自报的 target()（scheduler.mbt:1716、1956、2077），而 Controller::register_computation 把应用实现的 ComputationHandle 原样推入（protocol.mbt:1188–1193、1336–1339），不对照 schema 声明；同一 workspace 里的外部模块实现 ComputationHandle、自报 target=Entity("Acct")（schema 中 Acct 是没有任何计算的事实实体）、注册后在 compute_full 里调 create_owned_entity，setup 后写入一行，build_source_map(strict=true) 也不拒（evidence/d0/review-d0/owner-self-selection-outside-module.txt）。同类检查范围：属主取值的三处都来自 handle.target()；register_computation 与四个 register_*_factory 是 handle 的全部来源，工厂返回的 handle 的 target() 与 binding 目标没有比对（protocol.mbt:1262 起的 build_handle_from_binding）。后果：与 P-4 补充结论二的明文「模块之外……不能自选属主」冲突；按 D-04 保留公开的 *_owned_* 等方法写不出 schema 声明来源，REQ-01 归类判未知，契约 1 不可达；修正会改动 D-04、M-04 的范围与步数。这一路径是否落在 P-4 (c)「开放 trait 拿到的可写上下文」之内、还是按补充结论二在本项关闭，涉及范围判定，须由负责人表态（固定约束 5），不由循环代做。要成立的是：设计对这些方法的归类所凭的声明真实存在，或其处置有负责人的明文依据 | closed | d1: 修。负责人定本项关闭（任务文件 P-4 补充结论五）。新增 D-11：两个无声明注册入口加能力参数；工厂构造的 handle 自报目标须落在绑定声明之内，否则失败关闭。改 F-10、D-04、契约 1 的 A 类第 (5) 段与资格化、R-07、M-04 第 3 步。最小实验：两条自选属主攻击在修复前成功、修复后一条编译失败一条 setup 报错；完整门禁 native 837/839，余下 2 个属于一个靠自报更宽目标写未声明列的既有夹具，列入 R-07 的分支（evidence/d1/owner-binding/）。同类位置：register_computation、register_handle 与全部工厂路径都经 build_handle_from_binding；d1: 独立评审 d1 改回 open：修不成立。D-11 (ii) 只在 build_handle_from_binding 里读一次 handle.target() 作校验，而写入时的属主在 scheduler.mbt:1715、1955、2076 等处（同类全部读点：protocol.mbt:1338，scheduler.mbt:684、1307、1516、1715、1955、2076、2142，controller.mbt:1349；切片三不改这些行）再次读应用 handle 自报的 target()。在 47d5406 加三份切片的草稿克隆上，外部模块经 register_custom_computation_factory 为已声明在 Shadow 上的自定义计算返回一个 handle，其 target() 第一次报 Entity(Shadow)、此后报 Entity(Acct)：setup ok，没有任何声明的事实实体 Acct 写入 1 行；同一克隆上 d0 的直接注册攻击编译失败、d1 的常量自报攻击 setup 报错且 0 行（evidence/d1/review-d1/owner-target-shift-outside-module.txt）。攻击对象：D-11 (ii) 的机制与「此后应用能装进来的每个 handle……能写的对象就是该绑定声明的目标」一句；D-04 保留 *_owned_* 等方法公开所依赖的前提；契约 1 A 类第 (5) 段及其资格化——两条对照都只用常量自报，修复形态选错时照样通过，没有判别力。后果：关键技术主张的验证不真实；按现设计落地后核心目标 1 不成立，与 P-4 补充结论五「计算上下文的属主必须来自 schema 声明」冲突。同类范围：状态机先报 Property、后报更宽 Properties 的变体同属此因。归属已由补充结论五定下，不需要再交回负责人。要成立的是：写入时使用的属主不取自应用 handle 在校验之后仍能改变的自报值，经实验验证；契约 1 A 类对照含一条自报值随调用变化的 handle；d2: 修（第二次）。D-11 改为不变量：模块之外提供的 handle 只经 build_handle_from_binding 进入调度器，属主在该处读一次、复制、校验、钉住，调度器此后读到的是模块私有包装返回的已校验值；属主值在钉住时、包装每次交出时、进入上下文时各复制一次，不与模块之外共享数组。改 F-10、D-11、契约 1 A 类第 (5) 段（四条对照）与资格化、R-07、M-04 第 3 步。实验：评审的变目标攻击在修复后写入被拒且 0 行；另查出同一根因的两处数组共享并关闭；四条攻击全部失败；门禁 native 837/839、js 804/806，失败的是同一个既有夹具的 2 个测试（evidence/d2/owner-pinning/）。同类位置：build_handle_from_binding 的三处调用点、四种工厂注册函数、ComputationContext::new 的 active_owner 参数（D-04 加闸）、id() 与 kind()（不参与属主判定）；d2: 修（第二次）。D-11 改为不变量：模块之外提供的 handle 只经 build_handle_from_binding 进入调度器；该函数在调用工厂前取定声明，读一次自报目标、复制、对照声明校验、钉住，调度器此后读到的是模块私有包装返回的已校验值；声明值与属主值都不与模块之外共享数组（调用工厂前、钉住时、包装每次交出时、进入上下文时各复制一次）。改 F-10、D-11、契约 1 A 类第 (5) 段（五条对照）与资格化、R-07、M-04 第 3 步。实验：评审的变目标攻击修复后写入被拒且 0 行；沿同一根因另查出四处共享（应用留存的数组、包装交出的数组、交给工厂的声明、传给钩子的目标值）并逐一用探针做了修复前后对照；五条攻击全部失败；门禁 native 838/840、js 805/807，失败的是同一个既有夹具的 2 个测试（evidence/d2/owner-pinning/）。同类位置：build_handle_from_binding 的三处调用点、四种工厂注册函数、ComputationContext::new 的 active_owner 参数（D-04 加闸）、id() 与 kind()（不参与属主判定）；d2: d2 评审：改回 open。属主钉住机制本身成立：在 1ad923a 加两份 d0 切片与 slice3-4.diff 的草稿克隆上，五条攻击的结果与证据文件一致；逐一撤掉五处复制或包装（m1–m5），对应的攻击或探针各自翻转，判别力成立（evidence/d2/review-d2/owner-pinning-verification.txt）。但 D-11 (ii)「模块之外提供的 handle 只经 build_handle_from_binding 进入调度器」不成立：D-11 (i) 让内核的异步计算引擎继续使用已加闸的注册入口，而该引擎的公开符号 AsyncComputationDef::new(id, target, compute~, async_return~)、AsyncComputationEngine::register、AsyncComputationEngine::attach 让模块之外自选 target，attach 替调用方铸造能力并调用 register_computation（切片后 src/async_computations/engine.mbt 的 attach）。外部模块以一个没有任何计算绑定的事实实体 Acct 为 target 注册异步定义，setup 之后 Acct 写入 1 行：一次经 compute 回调里的 create_owned_entity，一次经 SyncEntityRecords 结果；基线与切片四之后结果相同（evidence/d2/review-d2/async-engine-self-chosen-target.txt）。schema 侧有 async_config（CustomComputationSpec 等），但 async_computations、computations、runtime 的非测试代码不读它，AsyncComputationDef 的 target 与 schema 声明没有任何对照。攻击对象：D-11 (i)(ii) 及其末句「此后应用能装进来的每个 handle 都对应 schema 里一条计算绑定」；D-02 的泄漏形态清单与契约 1 的 B (4)、A 类第 (5) 段——它们只看 .mbti 签名或直接调用加闸符号，看不出第六种形态：模块之外可调用的内核公开函数自己铸造能力，把调用方给的参数转交加闸符号（同一形态在切片一里也出现过：公开的 ERStorage::with_blob_store 铸造能力调用加闸的 ERStorage::new；D-03 终稿不闸构造函数，此处只作同类证据）。后果：与 P-4 补充结论五「计算上下文的属主必须来自 schema 声明」及 REQ-02「不得把同一能力挪到另一个包的公开符号上」冲突；P-1 把异步引擎的回写归「由声明驱动」所依据的声明不存在，按 REQ-01 判未知，按现设计核心目标 1 不可达。同类范围：切片树上非测试代码的全部 9 处 Cap::mint（列在证据文件末节），其中把公开调用方的参数转交加闸入口的已确认 1 处（attach）。要成立的是：模块之外能让一条计算进入调度器的每条路（含内核代为注册的路）目标都由 schema 声明决定，或者这条路的处置有负责人的明文依据——异步定义与 schema 的关系触及 P-1 对异步引擎归类的前提，按固定约束 5 交回负责人，先例 F-7、B-01；同类位置由派生得出（例如加闸入口在非内部包里的全部调用点，逐个核对实参是否来自公开调用方），并有修复前后的模块之外对照；d3: d2 评审补充：另一个设定属主的入口 ComputationContext::new(..., active_owner?) 在 src/** 非测试代码里的调用点已全查（切片树）：runtime/scheduler.mbt:1712 与 computations/scoped_sequence.mbt:2323、2400 不带属主；async_computations/engine.mbt:823（handle_async_return）以 entry.def.target 为属主，它同样来自应用的 AsyncComputationDef，是同一条路在异步回写上的第二个落点；migration/recompute_executor.mbt:4208、keyset_batch.mbt:1582、1678 以 controller.resolved_handles() 中 handle 的 target() 为属主，绑定来的 handle 已被钉住，经异步引擎注册的 handle 带着它自选的目标。两个入口之外没有找到别的代理；d3: 修（第三次）。负责人定异步定义必须对应 schema 绑定、本项关闭（任务文件 P-4 补充结论六）。新增 D-12：异步引擎改经按 schema 对照的注册入口，解析时读一次目标与 id、要求同目标且带 async_config 的绑定、钉住；handle_async_return 应用结果前再对照一次。D-11 (ii) 的全称表述改为由检索派生的三份清单（调度器 handle 的来源、Cap::mint() 调用点、给上下文定属主的位置），契约 1 增 B (7) 检查代调用方调用加闸符号的形态、A 类增第 (6) 段，人口增两种行。实验：评审的异步攻击两种写法修复后 setup 报错且 0 行；另查出未挂接引擎经 handle_async_return 写入的第二落点，修复前 1 行、修复后报错且 0 行；B (7) 在切片四的树上报出 attach 1 处、之后 0 处；八条攻击在最终草稿切片上全部被拒；门禁 native 839/841、js 806/808，失败的是同一个既有夹具的 2 个测试（evidence/d3/）；d3: d3 评审：修成立，维持 closed。在 1ad923a 加两份 d0 切片与 evidence/d3/slice3-6.diff 的新草稿克隆上，八条模块之外攻击的结果与 04-eight-attacks-after-fix.txt 一致（direct 编译失败；attack、toctou、asyncdef 两种写法、asyncreturn 的目标实体 0 行；grow 属主不变；widen 校验报错；harddel 被拒、宿主行仍在）。判别力：撤掉 handle_async_return 的对照、撤掉按声明注册时的对照、恢复硬删除豁免，asyncreturn、asyncdef 两种写法、harddel 各自翻转为写入或删除成功，还原后恢复。三份派生清单的条数在该树上重跑相同（铸造点 7、定属主位置 9、handle 来源 3）；切片四的树上铸造点 8 处、报出 engine.mbt:82 一处，B (7) 的正例成立。迁移的 3 个定属主位置读码核实取自已解析的 handle。独立克隆上完整门禁 native 839/841、js 806/808，失败的仍是 R-07 夹具的 2 个测试（evidence/d3/review-d3/verification.txt） |
| B-02 | d0 | blocking | 契约:3 C 类的人口（REQ-07 第二类的确立方式）与 M-05 的步划分 | REQ-07 明文把「以被关闭写面本身为被测对象的」测试定为第二类，要求逐个写明原断言、处置与理由。设计只把「反向替换后与基线不逐字节相同」的文件与 M-01、M-06 范围内的测试块送入第二类；M-05 的七个 Controller 直写方法与两个 ManagedRuntime 转发没有任何第二类识别与裁定，以它们为被测对象的测试只要换成 TestWriter 后能反向还原就落入第一类。基线上的实例：src/now_ms_default_insert_paths_test.mbt:358、363（Controller create_fact, batch and relation）、src/vertical_spine_e2e_test.mbt:2080（DerivedFieldGuard across direct writes）、src/v21_batch_create_and_facade_test.mbt:316、462（create_facts_batch 端到端与基准）；同一文件 :415–473 里业务事务、存储事务与审计回调的同类变体却因 M-06 的范围进第二类，口径不一致。后果：与 REQ-07（承重：核心目标 3）明文冲突，第二类人口成为按里程碑范围手选的清单（概念 2）；M-05 各步按第一类验收后再发现须重新裁定，属于重做已完成里程碑；R-06 的约 44 个测试块与 C=38 未计入这部分。要成立的是：第二类的人口由一条覆盖全部被改写测试的确定规则派生，以被关闭写面为被测对象的测试无论能否机械还原都进入逐个裁定，并据此修正 R-06 与估算 | closed | d1: 修。契约 3 增加「两类的划分」：人口是调用了被删除符号的全部测试单元，按 R1（名字）、R2（调用位于断言实参或 try 内）、R3（无同名测试支撑入口可换）确定第二类，其余第一类；验收者发现漏网单元时补规则并重套。C 类处置改为三选一。M-05 增加第二类步（第 5–10 步），R-06 与 C 按约 100 个第二类单元修正，C 由 38 改为 46。规则在基线全树上运行：评审举出的五处全部命中（evidence/d1/class2-rule/） |
| N-01 | d0 | note | D-03 写方法名单的派生规则 | D-03 写「经调用图到达 DML .execute( 的公开方法」。存储层的原子写与比较并交换经 tx.query 发出 UPDATE … RETURNING（src/storage/atomic.mbt:208–227 起、src/storage/concurrency_primitives.mbt 多处 tx.query），按字面规则会漏掉 atomic_increment*、atomic_compare_and_set*、compare_and_set_* 等；R-05 的两路对照会把它们找回，所以不阻塞。建议把规则写成「到达 .execute( 或发出 DML 的 .query(」，与契约 1 的汇点定义一致。另核实：storage 包除 ERStorage 的方法外没有签名含 DatabaseDriver 或 TransactionConn 的公开符号 | note | d1: 采纳为措辞更正：D-03 的派生规则改为到达契约 1 所列写汇点（.execute( 或发出 DML 的 .query(） |
| N-02 | d0 | note | 契约 3 B 类判据的反向替换脚本 | 判据的判别力取决于反向替换只还原数据进入调用；脚本由被验的工作者按批编写。建议设计固定反向映射（由「被删符号 → 替代写法」的对照机械导出），验收者核对脚本只含这些记号改写，不含能还原断言行的宽泛替换 | note | d1: 采纳，并入因 B-02 改写的契约 3 B 类：反向替换是由 D-03、D-04、D-07、D-11 所列符号机械导出的固定记号改写，验收者核对没有别的替换 |
| N-03 | d0 | note | 契约 2 H-2 的目标与预期依据 | H-2 写「同样 12 个组合」，即目标取 H-1 的「声明拥有的列/全局键」；但对声明拥有的目标，按 H-1 的契约写入本应被拒，事件是否发出无从定义。建议写明 H-2 的目标是被下游计算读取的事实列与可由调用方写的全局键，并写明「应发事件、下游应更新」所依据的规范出处；ActionWriteContext 上的格子按 P-9 记 open，其结论的质量依赖这一定义 | note | d1: 采纳为措辞更正：契约 2 写明 H-2 的目标是调用方本来可写、且被下游计算读取的事实列与全局键，依据是 AGENTS.md 核心契约第 5 条的单向数据流 |
| N-04 | d0 | note | retro.md 立项 d0 记录与证据文件 | retro.md 第 19 行写「契约 3 的 C 类立项期没有试裁，由 M-05 第 1 步退休」，与设计 R-06（已试裁 5 组，由 M-01 第 4 步退休）不符；evidence/d0/c-class-trial/trial-adjudication.md 写「M-01 第 3 步」，设计的步划分里是第 4 步。是第一稿的残留 | note | d1: 已更正 evidence/d0/c-class-trial/trial-adjudication.md 的步号；retro.md 立项 d0 记录第 19 行是第一稿时写下的，不回改，在 d1 记录里注明以设计 R-06 为准 |
| N-05 | d0 | note | D-02 与 D-07 的泄漏形态 | D-02 只禁止 @kernel.Cap 与 TestCap 本身外泄；由它们换来的值（TestWriter、带能力参数的访问器返回的句柄）若经公开字段、回调或开放 trait 参数交给应用，同样等于外泄写能力。建议契约 1 B (4) 一并检索 TestWriter；并写明 P-5「不进根门面、对模块之外不可见」对 Controller 上取得 TestWriter 的方法（随 Controller 类型出现在根门面）按 D-01「不可调用」解释 | note | d1: 部分采纳：契约 1 B (4) 的检索加上 TestWriter。P-5 的「不进根门面」按 D-01 的「不可调用」解释这一点未写入设计，留给 M-05 第 1 步的工作者提案与验收 |
| OOS-01 | d0 | out-of-scope | Controller::dispatch_event_source | 按列名拷贝载荷，不经条件、策略与载荷校验；P-1 归由声明驱动的框架写，不经准入一点登记为范围外（D-09） | note | |
| OOS-02 | d0 | out-of-scope | MigrationHandlers 迁移处理器 | P-1 判为不透明，不在本项关闭，另立任务（D-09） | note | |
| OOS-03 | d0 | out-of-scope | P-4 (c) 开放扩展 trait 与回调参数 | RuntimeHook、AsyncTaskLifecycleHook、PiiErasureHook、SetupAcceptanceHook 等方法参数里的事务连接（可执行原始 SQL）与可写上下文；F-7 的五处句柄在 D-03 之后只剩读与建表。另立任务（D-09）。ComputationHandle 自报属主一路的归属见 B-01 | note | |
| OOS-04 | d0 | out-of-scope | 同事务审计「每事务一行汇总」 | 审计回调关闭写能力后，按事务合并的汇总审计行没有声明式表达；P-3 补充结论定为另立任务（F-12、D-09） | note | |
| OOS-05 | d0 | out-of-scope | 应用自带 driver 上的原始 SQL | DatabaseDriver、TransactionConn 是开放 trait，应用自开的 driver 可直接执行 SQL；P-4 补充结论一归 P-14 (ii) 残余（F-8、D-09） | note | |
| OOS-06 | d0 | out-of-scope | Pass 6 对级联删除、内联外键置空与尾部擦除的建模 | P-14 确认只登记，归第 2、8 项（D-09） | note | |
| OOS-07 | d0 | out-of-scope | 项目画像的子包计数 | 画像写 7 个活跃子包，树上另有一次性原型包 src/write_model_prototype/；是否修订画像由负责人决定（任务特定说明第 8 条、D-09） | note | |
| OOS-08 | d0 | out-of-scope | ActionWriteContext 的原子写 | F-9 已在基线复现 ActionWriteContext::atomic_increment 绕过派生字段守卫；按 P-9 台账记 open，修复归第 2 项（D-09） | note | |
| N-06 | d1 | note | 契约 3「两类的划分」R2 | R2 写「调用位于断言实参或 try 表达式里」，没有写 MoonBit 的后缀形式「call(...) catch { ... }」（不带 try）。基线全树上按接收者名检索，Controller 直写后接后缀 catch 且同行无 try 的只有 3 处（src/v21_related_record_lock_test.mbt:1135、1197、1255），都是在另一连接上注入外键漂移、把错误转抛的夹具，按第一类处理正确；契约 3 自带「发现漏网就补规则重套」的条款，所以不阻塞。建议 R2 的措辞把后缀 catch 与 try? 一并写明，免得 M-05 第 1 步的划分脚本与验收者的复算口径不一 | note | d2: 采纳为措辞更正：R2 写明 try、try?、try! 与后接 catch 的形式；后接 catch 而分支只转抛错误的属于夹具 |
| N-07 | d1 | note | 圈计划 M-06 第 2 步的步长 | M-06 第 2 步一次处理审计回调上下文两个写方法的全部单元，R-06 与 derive-output 给出 14 个，超出「步的大小」对逐项裁定步每步 8–12 条的上限；M-05 第 5–10 步与 M-06 第 3–5 步按约 55 与约 21 个第二类单元的划分自洽。建议 M-06 第 2 步拆开或写明偏离理由；不改变 C 的量级 | note | d2: 采纳：M-06 审计回调的一步拆为两步（每步一个方法、约 7 个单元），M-06 共 7 步，估算仍为 8 圈，C 不变 |
| OOS-09 | d2 | out-of-scope | Schema::compile 之后 schema 值的不可变性 | 应用留着传给 BindingTarget::Properties 的数组，在 Schema::compile 之后往里加一个列，已编译 schema 里该绑定的目标随之加宽（evidence/d2/owner-pinning/03-declared-target-widened-by-factory.txt 末段）；RecordStateMachineSpec 的 owned_properties 等数组同理未验证。属于 AGENTS.md 第 3 条的不可变声明，不是本任务的写面；D-11 的声明指解析 handle 时内核读到的 schema。是否另立任务由负责人决定 | note |  |
| N-08 | d2 | note | 计算输出通道：调度器对 handle 结果的处理（scheduler.mbt 的 apply_computation_output、apply_record_patch_in_tx、hard_delete_host_in_tx）；D-11「若它错了」所指的 M-02 归类 | 与 B-01 不同根因（属主校验照常通过，目标就是声明的目标），不改变 B-01 的结论。apply_record_patch_in_tx 检查补丁键时豁免硬删除属性 _isDeleted_，不要求它在目标属性内，也不要求宿主实体声明它；一个经工厂构造、声明在 Acct.note 上的自定义计算返回 RecordPatch({_isDeleted_: true})，不调用任何上下文写方法，就把基础事实实体 Acct 的行硬删除了；基线与切片四之后结果相同（evidence/d2/review-d2/hard-deletion-through-record-patch.txt）。编译器的依赖模型（core/compile.mbt 的 RecordExistence 判定）假定记录的存在只由属性集含 _isDeleted_ 的产出者改变，这条路与之不符。同一函数里 ComputationOutput::Mutations 把 handle 给的事件不经核对推入传播缓冲（只读代码，未运行）。三个函数都已在汇点追踪的人口里（evidence/d0/population/sink-trace-output.txt 第 135–137 行），D-11 的「若它错了」与 R-07 已把 handle 返回值在调度器里的用途交给 M-02 逐个归类，修复会落在 M-04，不返工已完成的里程碑，所以不阻塞。这条路是在本项关闭还是属 P-4 (c) 登记，是范围判定，由负责人定（固定约束 5）；应在 M-02 归类这三行之前取得 | note | d3: 负责人定本项关闭（任务文件 P-4 补充结论七）。新增 D-13：硬删除属性不再豁免，实验见 evidence/d3/04、06（攻击被拒，1 个既有测试改为声明后通过，声明有合法写法）；事件通道的规则立项期未定出，试过的一条被 36 个测试证伪，列为 R-10 并带分支，由 M-02 归类、M-04 第 5 步处置 |
| N-09 | d2 | note | 设计第 5、6 节与证据文件的残留文字 | M-07 的验收写「A 类对照的四段」，契约 1 的 A 类现为五段；契约 1「一次真实切片上的运行」中模块之外对照仍记 10 次，未计入 d2 的五条攻击与探针；evidence/d2/owner-pinning/02-shared-array-before-copy.txt 末行与 retro.md 再设计 d2 记录正文仍引用旧文件名 01-four-attacks-after-pinning.txt（补充段已说明以新文件名为准）。顺手更正即可 | note | d3: 已更正：M-07 的验收改为七段；契约 1 的运行计数按 d2、d3 的运行重写；evidence/d2/owner-pinning/02 末行的文件名已改。retro.md 再设计 d2 记录正文里的旧文件名不回改，其补充段已注明 |
| N-10 | d3 | note | 设计 D-11 与 F-10、契约 1 单位成本，evidence/d3/01-handle-sources.txt 第 8 节 | 文字与计数残留：(1) D-11 与 01 第 8 节写签名含 &ComputationHandle 的公开符号 30 行，01 自己列出的与在 d3 切片上重跑的都是 29 行；(2) 契约 1「单位成本」仍写「M-02 约 10 步」，第 6、7 节已按约 145 行改为 15 圈；(3) F-10 把 advance_external_process_fence 列入「方法体开头校验属主」的一组，实际它校验的是 allow_external_process_fence 标志与控制器 schema 里是否有该名字的外部过程（protocol.mbt:929–956），属主为 None 的钩子上下文正是靠这个标志通过。三处都不改变结论；第 (3) 处在 M-02 归类该方法时按源码写明依据（evidence/d3/review-d3/verification.txt 第 4、8 节） | note | |
| N-11 | d3 | note | 契约 3「两类的划分」与 C 类人口 | D-11 与 D-13 (i) 要求改写的 3 个既有测试（external_process_test 中补 owned_properties 的夹具、managed_effects_generative_fuzz_test 的 2 个测试、v2_properties_and_routing_test.mbt:866）不调用任何被删除符号，按契约 3 的划分规则不进入第二类人口，而设计正文要求它们「按第二类逐个裁定」，B 类判据也要求差异落在 test-changes.md 所列第二类单元内。建议契约 3 写明：设计决定点名改写的单元并入第二类人口，与规则派生的单元同样逐个裁定；否则 M-04 的 B 类核对与 C 类人口口径不一 | note | |
| N-12 | d3 | note | R-10 第三个分支的前提 | R-10 写「读下来事件只驱动下游重算、不构成对任何存储对象的写→归为保留」。读码：ComputationOutput::Mutations 的事件不经核对进入 emitted_out，随后 OutboxEngine 的 before_commit 为 source_record 匹配的事件写 _Outbox_ 行（对 _InteractionEvent_ 记录的事件还会决定同事务其它事件的交互名），ScheduledTriggerEngine 按 Delete 事件取消宿主的定时行、按 Create/Update 排定，ExternalProcessEngine 按宿主事件决定是否发出命令（evidence/d3/review-d3/verification.txt 第 7 节，未运行）。即 handle 编造的事件会作为一条对外投递的消息落库，而没有任何基础事实行变化。这些写落在框架表上，是否算本项的写面是范围判定；M-02 归类这三个事件变体时须把钩子一侧的落库写进依据，第三个分支的前提按原文不成立。不阻塞：P-4 补充结论七已把 Mutations 等通道排给 M-02 归类，R-10 的第二个分支（需要改写内建计算）已指向复评 | note | c0: 去向：这是范围判定（handle 编造的事件经钩子写进框架表，算不算本项的写面），按固定约束 5 由负责人定，先例 N-08；须在 M-02 归类三个事件变体之前取得，由主 agent 交回；c0: 已交回负责人（2026-12-20）：本项关闭，写入任务文件 P-4 运行期补充结论八。R-10 第三个分支（归为保留）对钩子一侧的落库不再适用；M-02 归类三个事件变体时把钩子一侧的落库写进依据，判据在 M-04 第 5 步定出，需要改写内建计算时按 R-10 第二个分支提请复评 |
| N-13 | d3 | note | 契约 2「一次真实切片上的运行」与第 6 节 M-01 的步划分 | 契约 2 写立项期 H-1 的 6 格「M-01 第 1 步由工作者按台账要求重新交付」，而第 6 节 M-01 第 1 步是 H-3 与 H-4 的 6 格、H-1 的 12 格在第 2 步。按步划分执行即可：立项期的 6 格随第 2 步重新交付，不计入进度量；契约 2 的步号顺手更正 | note | |

## 结论 · 首次立项的评审 · d0 · 2026-12-20

**需要修订。** 评审条件 1 不成立：有两条未反驳的阻塞问题（B-01、B-02）。条件 2–4 的其余部分成立，核验如下。

- **条件 2（契约字段与确立方式）。** 三份契约字段齐全，残余容忍与 P-6、P-8 一致；人口、信任基、未知即失败、资格化、切片运行、单位成本都有。不成立的两处正是 B-01（契约 1 C 类对 `ComputationContext` 写方法的裁定依据）与 B-02（契约 3 C 类人口的确立方式）。本任务不含模型能力。
- **条件 3（真实切片与单位成本）。** 亲自复核：把 `evidence/d0/visibility/toy/` 复制到仓库之外执行 `bash run.sh`，15 条结论全部符合预期，与 `toy-run.txt` 一致；在草稿克隆的 `1ad923a` 上应用两份 `slice.diff`，`moon check --deny-warn` 在 native 与 js 上均通过，`src/internal/kernel` 的 `Cap` 为抽象枚举、唯一铸造函数公开；`git diff e225a67 1ad923a -- src scripts` 为空。另补做两条对照：内部包里的能力类型即使有 `pub impl Default`，模块之外用 `Default::default()` 推断也造不出值（编译器报未实现，草稿实验，未入库）；外部模块经 `ComputationHandle` 自选属主写入事实行成功（B-01 的证据）。三份契约在 `evidence/d0/` 各有一次切片运行与计数；单位成本中工作者与验收的墙钟取上一个任务的实测并标明是假设，符合「估算」的做法。
- **条件 4（风险与竖切）。** R-01、R-02 两条立项期义务已退休，R-01 的证据经上面的复核成立。其余风险各有消除里程碑与分支。M-01 作为竖切在一个写面上走通三份契约最没把握的一段，可接受。

**修订时要成立的结果**（不规定做法）：

1. B-01：`ComputationContext` 各写方法的归类所凭的声明真实存在且经实验验证（包括经 `register_computation` 与各工厂注册的 handle 自报目标这一路），或者这一路的处置（本项关闭，或归 P-4 (c) 登记为范围外）有负责人的明文依据。属主取值来自 handle 自报这一事实推翻了 P-4 补充结论二所依据的立项核实，按固定约束 5 交回负责人，先例是 F-7 → 补充结论三。
2. B-02：契约 3 第二类的人口由覆盖全部被改写测试的确定规则派生，以被关闭写面（含 `Controller` 七个直写方法与 `ManagedRuntime` 两个转发）为被测对象的测试进入逐个裁定；R-06、M-05 的步划分与 `C` 按新口径修正。
3. 注意事项 N-01 至 N-05 不阻塞，作者自行取舍；N-04 的残留文字顺手更正即可。

**对主 agent 预期的核对**（retro 立项 d0 一节）：
1. 三份契约各能在 `evidence/d0/` 找到一次真实切片的运行输出与计数——命中（契约 1：`population/`、`visibility/real-tree-attack/`；契约 2：`probe-h1/`；契约 3：`baseline/`、两条切片的 `ci-summary.txt`、`test-rewrite-rule/controls.txt`、`c-class-trial/`）。
2. 仓库之外执行 `toy/run.sh` 得到相同的 15 条结论——命中（`summary: 15 as expected, 0 unexpected`）。
3. 首轮评审的阻塞问题不超过 3 条——命中（2 条）。

## 结论 · 首次立项的评审 · d1 · 2026-12-20

**需要修订。** 评审条件 1 不成立：B-01 的修不成立，改回 `open`（理由与证据见该行处置说明）。B-02 的修成立，维持 `closed`。新增注意事项 2 条（N-06、N-07），无新的阻塞问题。

**上一轮 `open` 项的逐项核验**（`diff design-d1`）：

- **B-01 → 改回 `open`。** 处置的归属有负责人明文依据（P-4 补充结论五），这一半成立。机制不成立：D-11 (ii) 在构造时读一次应用 handle 自报的 `target()` 作校验，写入时的属主仍在调度器各处重新读同一个自报值（切片三不改这些行）。自报值第一次是声明目标、此后换成另一个实体的 handle 通过校验，并在 `setup` 中把一行写进没有任何声明的事实实体；同一克隆上 d0 与 d1 的两条常量自报攻击都被拒，所以契约 1 A 类第 (5) 段现有的两条对照分辨不出这一错误形态（`evidence/d1/review-d1/owner-target-shift-outside-module.txt`）。
- **B-02 → 维持 `closed`。** 第二类人口改由 R1–R3 的确定规则从「调用了被删除符号的全部单元」派生，不再按里程碑范围手选。d0 举出的五处都在 `evidence/d1/class2-rule/derive-output.txt` 中命中：`now_ms_default_insert_paths_test.mbt` 的 `:358`、`:363` 在第 319 行起的单元内（R1）；`v21_batch_create_and_facade_test.mbt` 的 `:316` 在第 9 行起的单元内（R1 R2），`:462` 在第 328 行起的单元内（R1）；`vertical_spine_e2e_test.mbt:2080`（R1 R2）。R-06、M-05 第 5–10 步与 `C` = 46 按新口径给出。R2 的措辞缺后缀 `catch` 一种写法，基线上只有 3 处，都应归第一类，记 N-06。
- **N-01 至 N-05**：措辞更正与部分采纳都已落在设计相应段落，不再跟踪。

**评审条件逐条：**

1. **没有未反驳的阻塞问题**：不成立，B-01 未闭合。
2. **契约字段与确立方式**：三份契约字段齐全，残余容忍与 P-6、P-8 一致。契约 3 第二类的确立方式现在成立。契约 1 有缺口：A 类第 (5) 段对照的判别力不足（B-01），C 类对 `ComputationContext` 写方法的「保留」裁定以 D-11 为前提，而这个前提目前不成立。
3. **切片运行与单位成本**：契约 2、契约 3 不变，仍成立。契约 1 的切片三在门禁上做到 native 837/839，js 未运行，剩下的一个夹具挂在 R-07；这一缺口作为风险可以接受，它只决定那一个测试归第一类还是第二类，不推翻 D-11，也不触及已完成的里程碑。B-01 修正后的新机制要重新运行门禁与对照。
4. **风险与竖切**：R-01、R-02 仍然退休，复核依据不变。M-01 仍是竖切。`C` 的加总（5+10+3+4+13+8+3=46）与各步核对一致。

**修订时要成立的结果**（不规定做法）：

1. B-01：写入时生效的计算属主（`ComputationContext` 的属主作用域，以及调度器对计算输出的落点）不再取自应用 handle 在校验之后仍能改变的自报值，经最小实验验证：同一外部模块里的三条攻击——直接注册、常量自报不同目标、自报值随调用变化——全部失败，且目标实体 0 行；带着新机制的切片通过门禁，或者把未通过的部分列为风险，写明分支。契约 1 A 类第 (5) 段与资格化纳入「自报值随调用变化」的对照。状态机先报 `Property`、后报更宽 `Properties` 的变体属同一根因，一并覆盖。
2. N-06、N-07 不阻塞，由作者自行取舍。

**对上一轮预期的核对：**

- 主 agent 再设计 d1 的预期 1「应用 `slice3.diff` 后自己的属主攻击不再成功」：按字面命中（d0 的直接注册攻击编译失败）；评审补做的变体攻击仍然成功，所以作为「B-01 已修」的证据未命中。
- 主 agent 预期 2「对 B-01、B-02 的处置不提出新的阻塞问题，若有不超过 1 条」：命中。没有新开阻塞项，B-01 改回 `open`，1 条。
- 独立评审 d0 的预期 1「属主自报这一路有负责人明文处置，且 D-04 对保留公开的写方法所凭的声明来源有实验支撑」：前半命中；后半未命中，实验没有覆盖自报值可变的 handle。
- 独立评审 d0 的预期 2「第二类规则覆盖 `now_ms_default_insert_paths_test.mbt:358` 一类，R-06 与 `C` 给出新数字」：命中。
- 独立评审 d0 的预期 3「下一轮不出现新的阻塞问题，或不超过 1 条」：命中（0 条新阻塞项，1 条改回 `open`）。

## 结论 · 首次立项的评审 · d2 · 2026-12-20

**需要修订。** 评审条件 1 不成立：B-01 第二次的修不成立，改回 `open`（理由与证据见该行处置说明）。新增注意事项 2 条（N-08、N-09），无新编号的阻塞问题。

**上一轮 `open` 项的逐项核验**（`diff design-d2`；改动限于 F-10、D-11、契约 1 A 类第 (5) 段与资格化、契约 3 的 R2、R-07、M-04 第 3 步、M-06 的步划分）：

- **B-01 → 改回 `open`。** 属主钉住这一半成立：草稿克隆（`1ad923a` 加两份 d0 切片与 `slice3-4.diff`，均干净应用）上五条攻击的结果与 `01-five-attacks-after-pinning.txt` 一致；逐一撤掉调用工厂前的声明复制、钉住时的复制、包装 `target()` 的复制、包装本身、`with_owner_scope` 的复制，`widen`、`grow`（两种）、`shift` 与白盒探针各自翻转，还原后恢复（`evidence/d2/review-d2/owner-pinning-verification.txt`）。不成立的是另一半——「模块之外提供的 handle 只经 `build_handle_from_binding` 进入调度器」：D-11 (i) 让异步计算引擎继续使用加闸的注册入口，而引擎的公开符号让模块之外自选目标，`attach` 替它铸造能力；外部模块以一个没有任何计算绑定的事实实体为目标，`setup` 后写入 1 行（两种写法各 1 行，基线与切片四之后相同，`async-engine-self-chosen-target.txt`）。引擎的 `handle_async_return` 也以这个自选目标作上下文属主（`engine.mbt:823`），是同一条路在异步回写上的第二个落点。这一条与 N-08 都在基线上复现，但不能像 N-08 那样留给 D-11 的「若它错了」在 M-02 处理，理由有三：其一，D-11 (i) 正面决定异步引擎继续使用加闸入口，错的是一条已登记的决定，而不是一行尚未归类的人口；其二，那条后备只覆盖 `Scheduler`、注册表与 `ComputationHandle` 返回值的用途，`AsyncComputationEngine::register` 与 `attach` 不在汇点追踪的人口里（`sink-trace-output.txt` 中 `engine.mbt` 只有任务表的私有函数与 `complete_task_as_worker`）；其三，`register` 在非测试代码里没有调用方，所有异步定义的目标都由模块之外提供，不是边角情形。修正会改动 D-11、契约 1 的检查与 P-1 对异步引擎的归类前提。
- **N-06、N-07**：措辞更正与步划分的拆分已落在设计相应段落，不再跟踪。
- **OOS-09** 的登记合适。

**评审条件逐条：**

1. **没有未反驳的阻塞问题**：不成立，B-01 未闭合。
2. **契约字段与确立方式**：契约 2、契约 3 不变，仍成立；契约 3 的 R2 现含后缀 `catch` 与 `try?`、`try!`。契约 1 有缺口：A 类第 (5) 段与 B 类 (4) 只覆盖直接调用加闸符号与 D-02 的五种签名泄漏，看不出「内核公开函数自己铸造能力、转交调用方参数」这一形态（B-01）；C 类对 `ComputationContext` 写方法与异步引擎回写的「保留」以 D-11 为前提，前提不成立。
3. **切片运行与单位成本**：成立。评审在独立克隆上重跑完整门禁：native 838 / 840，失败的是 `managed_effects_generative_fuzz_test.mbt:4038`、`:4088` 两个测试，与 `05-gate.txt` 相同（`evidence/d2/review-d2/gate-summary.txt`），R-07 对该夹具的分支仍可接受。B-01 修正后的机制要重新运行门禁与对照。
4. **风险与竖切**：R-01、R-02 仍退休，M-01 仍是竖切，`C` 的加总与步划分一致。

**修订时要成立的结果**（不规定做法）：

1. B-01：模块之外能让一条计算进入调度器的每条路——包括内核公开函数代为注册的路——其目标都由 schema 声明决定，或者这条路的处置有负责人的明文依据。异步定义与 schema 之间目前没有任何对照，而 P-1 把异步引擎的回写归「由声明驱动」，这一前提被证据推翻，按固定约束 5 交回负责人（先例 F-7、B-01）。补充结论五定了「计算上下文的属主必须来自 schema 声明」并给两个无声明注册入口加闸，没有回答异步计算的定义从哪里来；要负责人定的是：异步计算是否必须由 schema 里的计算绑定声明（核心层已有 `async_config` 字段，但运行时不读），由引擎对照 schema 取得定义，还是另作处置。上一轮结论说归属已由补充结论五定下、无需交回，那是就工厂一路而言；异步引擎这一路需要交回。同类位置由派生得出，不靠举例：加闸入口在非内部包里的每个调用点，核对其实参是否来自公开调用方；契约 1 的检查覆盖这一形态，并有修复前后的模块之外对照。
2. N-08 不阻塞，但它是范围判定：调度器的输出通道（`_isDeleted_` 豁免、`Mutations`）在本项关闭还是属 P-4 (c) 登记，须在 M-02 归类这三行之前由负责人定，可与第 1 条一并交回。N-09 顺手更正。

**对上一轮预期的核对：**

- 主 agent 再设计 d2 的预期 1「依次应用三份切片后，攻击结果与证据文件一致」：命中（五条全部一致）。
- 主 agent 预期 2「沿『校验之后还能变的自报值』再找不到能写入未声明对象的路径；若找到，不超过 1 条」：按字面命中——校验之后可变的自报值没有再找到新路径（m1–m5 证明五处都必要且有效），找到的是 1 条完全绕过校验的路；但它使 B-01 不成立，作为「B-01 已修」的证据未命中。
- 独立评审 d1 的预期 1「变目标攻击失败、目标实体 0 行，d0、d1 两条仍失败」：命中。
- 独立评审 d1 的预期 2「A 类第 (5) 段含自报值随调用变化的对照」：命中。
- 独立评审 d1 的预期 3「下一轮不出现新的阻塞问题」：未命中。没有新编号，但 B-01 因一条新路径改回 `open`。

## 结论 · 首次立项的评审 · d3 · 2026-12-20

**通过。** 四个评审条件全部成立。B-01 第三次的修成立，维持 `closed`；没有新的阻塞问题。新增注意事项 4 条（N-10 至 N-13），都不阻塞。

**上一轮 `open` 项的逐项核验**（`diff design-d3`；改动在 F-15、F-16、D-11 (i)(ii)、D-12、D-13、契约 1 的人口与 B (7)、A 类第 (6)(7) 段、R-07、R-10、M-02 与 M-04 的步划分、`C`）：

- **B-01 → 维持 `closed`。** 负责人对异步定义的处置有明文依据（P-4 补充结论六）。机制在新建的草稿克隆上复核成立（`1ad923a` 加两份 d0 切片与 `evidence/d3/slice3-6.diff`，三份差异都干净应用）：八条模块之外的攻击与 `04-eight-attacks-after-fix.txt` 一致；撤掉 `handle_async_return` 的对照、撤掉按声明注册时的对照、恢复硬删除豁免，对应的三条攻击各自翻转为写入或删除成功，还原后恢复，所以每一处修复都有判别力。三份派生清单在该树上重跑，条数与 `01`–`03` 相同；在切片四的树上，B (7) 的检索给出 8 处铸造点，报出的是 `engine.mbt:82` 这一处，正例成立。迁移里 3 个给上下文定属主的位置，读代码核实属主取自已解析 handle 的 `target()`，找不到 handle 时在到达这些行之前报错。独立克隆上的完整门禁：native 839 / 841，单独运行的 js 阶段 806 / 808，失败的仍是 R-07 那个夹具的 2 个测试，没有第三个失败（`evidence/d3/review-d3/verification.txt`）。
- **N-08 → 已由负责人定为本项关闭**（P-4 补充结论七）。硬删除一路由 D-13 (i) 关闭，判别力见上；事件一路转为 R-10。
- **N-09**：更正已落在设计中。

**沿同一根因的补查**（内核公开函数是否代调用方调用加闸符号，或代为决定写入对象）。三条路没有到达基础事实：
- 用另一份 schema 构造的外部过程引擎与定时触发引擎：结算与到期执行按控制器的 schema 查规格；外部过程推进围栏经 `advance_external_process_fence`，按控制器的 schema 查进程名，查不到就拒绝。引擎用自己的 schema 时只写 `_Outbox_` 与 `_ScheduledTrigger_` 两张框架表（verification 第 8 节）。
- `schedule_timer`：只写 `_ScheduledTrigger_` 行，触发后只注入一个时钟事件。
- 事件通道的事件：除下游重算外，还驱动钩子写 `_Outbox_` 与定时行，记为 N-12，落在 R-10 与 M-02 已列出的三个人口行里。

**R-10 转为风险是否合规。** 事件通道在立项期没有定出规则，按概念 3，只有在实现期被证伪会造成返工的情况下，才必须在立项期关闭。这里不属于那种情况：
- P-4 补充结论七明文把 `Mutations` 等通道交给 M-02 逐个归类后处置；
- 三个分支都不会重做已完成的里程碑：M-02 在 M-04 之前，人口文档到 M-07 还要在最后一个提交上复核，M-03 不受影响；
- 三个分支都不涉及不可逆操作或硬约束；
- 需要改写内建计算的分支已经指向复评。

N-12 指出第三个分支「不构成对任何存储对象的写」这一前提按原文不成立，M-02 归类时须把钩子一侧的落库写进依据。

**评审条件逐条：**

1. **没有未反驳的阻塞问题**：成立。B-01、B-02 已 `closed`。
2. **契约字段与确立方式**：成立。三份契约字段齐全，残余容忍与 P-6、P-8 一致。契约 1 新增两种人口行（代调用方调用加闸符号与定属主的位置、计算的输出变体），新增 B (7)：机械部分只承诺条数与分流，逐处判定走 C 类，分工成立。新增 A 类第 (6)(7) 段，修复前后的对照都有运行。契约 3 的划分对设计点名改写的夹具测试没有写明归属（N-11），不影响人口的确定性。本任务不含模型能力。
3. **切片运行与单位成本**：成立。三份契约在真实切片上都有计数。d3 的新机制已运行门禁与对照，并经本轮在独立克隆上复核。门禁没有全绿的部分在 R-07 里，带分支。圈数估算使用实测，并标明假设：
   - 工作者与验收的墙钟取上一个任务的实测；
   - M-02 约 145 行是估算，第 1 步核对。
4. **风险与竖切**：成立。R-01、R-02 两条立项期义务已退休，复核依据不变。其余八条（R-03 至 R-10）各有消除里程碑与分支，按概念 3 都不属于立项期义务。M-01 是竖切。`C` = 53，与各里程碑的圈数加总一致（5+15+3+6+13+8+3）。

**对上一轮预期的核对：**

- 主 agent 再设计 d3 的预期 1「八条攻击的结果与 `04` 一致」：命中。
- 主 agent 预期 2「三条检索的条数与 `01`–`03` 相同」：命中（7、9、3）。`01` 第 8 节的子清单写 30 行，实为 29 行（N-10），不属于这三条检索。
- 主 agent 预期 3「再找不到能写入未声明对象的路径；若找到，它落在 R-10 或 M-02 已列出的人口行里」：命中。补查的三条路都到不了基础事实，事件通道的钩子写落在 R-10。
- 独立评审 d2 的预期 1「异步攻击两种写法不再写入，此前五条仍失败」：命中。
- 独立评审 d2 的预期 2「给出加闸入口调用点及实参来源的派生清单，契约 1 有经正反对照的检查」：命中。正例是切片四上报出 1 处，反例是 d3 树上报出 0 处、两个公开构造函数通过。
- 独立评审 d2 的预期 3「下一轮评审不出现阻塞问题」：命中。

**交给实现的事项**（不规定做法）：
- N-10 至 N-13 由作者或相应步顺手处理。
- N-12 是范围判定，按固定约束 5 由主 agent 交回负责人，在 M-02 归类三个事件变体之前取得结论（先例 N-08）。
- M-01 第 1 步的预期写在验收记录「下一步要达成的结果」。
