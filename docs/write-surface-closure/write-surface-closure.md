```text
status: 立项中
design-round: 0/3
cycle: 0/33
current-milestone: M-01
milestones: 0/6
risks: 2/8
progress: h-cells-open(down): 24
reentries: 0
next-step: 待评审
```

# 关闭交互之外的不透明写面：设计

任务文件：`docs/write-surface-closure/write-surface-closure-task.md`。本文只陈述当前结论；过程在 `retro.md`，实验输出在 `evidence/`。下文的 P-n 指任务文件「价值判断」一节的条目，含 2026-12-20 的三条立项期补充结论。

## 1. 背景与基线

**基线。** 产品代码的基线是 `main` 的 `e225a67`。任务分支 `claude/charming-noyce-71b73c` 在其上只增加了 `docs/write-surface-closure/` 下的文件，立项时工作树干净。在 `1ad923a`（产品代码与 `e225a67` 相同）上运行 `bash scripts/ci.sh`：退出码 0，wasm-gc 82、native 839、js 806 个测试全部通过，墙钟 158.65 秒（`evidence/d0/baseline/ci-summary.txt`）。

**事实。** 下列每条都有运行输出，位置在括号里。

- **F-1 模块之外可以直接导入任何一个非内部子包。** 草稿模块直接导入库的子包 `rt` 并调用其公开函数，编译通过（`evidence/d0/visibility/toy-attacks.log` 的 A7）。因此从根门面撤掉重导出不构成关闭；公开符号的人口是七个子包加根门面，共八份 `pkg.generated.mbti`。
- **F-2 `internal/` 目录下的包不能被别的模块导入。** 报错为 `Cannot import internal package … due to internal visibility rules`（同上 A1；真实树上见 `evidence/d0/visibility/real-tree-attack/03-…log`）。规则按模块判定，与模块名是否以本模块路径为前缀无关（`toy-attack-name-prefix.log`）。本模块的各包及其黑盒测试可以导入，包括只在 `for "test"` 导入块里导入（玩具模块 `lib/src/comp/comp_test.mbt`、`lib/src/root_test.mbt` 通过；真实树上见 F-6）。
- **F-3 没有导入内部包的代码造不出该包里抽象类型的值。** 结构体字面量、不带包名调用铸造函数、经依赖别名拼包路径三种写法都被拒绝（`toy-attacks.log` 的 A4–A6，`real-tree-attack/04-…log`）。
- **F-4 能力值有四种自造的泄漏会被模块之外利用。** 公开函数返回它、公开字段持有它、公开函数的回调参数收到它、开放 trait 的方法参数收到它，四种情形下模块之外都能把它传给加闸的符号并通过编译；用 `pub using` 再导出类型别名则不能用来铸造（`evidence/d0/visibility/toy-capability-leaks.log` 的 L1–L5，L0 为对照）。
- **F-5 基线上，模块之外不经 `Controller` 就能写入基础事实。** 一个 workspace 里的外部模块只用公开符号——`@storage.ERStorage::new`、自己打开的 SQLite driver、`@driver.with_transaction`、`ERStorage::create_in_tx`——写入一行并通过测试（`real-tree-attack/01-baseline-attack-succeeds.log`）。给 `ERStorage::new` 加一个内部包里的能力参数之后，同一段代码编译失败，报错位置在攻击者的调用点（`02-…log`）；改为导入内部包或用字面量伪造也失败（`03`、`04`）。
- **F-6 「存储句柄构造函数加闸」这一条切片在全树上通过完整门禁。** 草稿克隆里新增 `src/internal/kernel`，`ERStorage::new` 增加能力参数，118 处调用点（47 个文件，其中测试文件 43 个）用一次脚本替换加 `moon fmt` 改完；`bash scripts/ci.sh` 退出码 0，测试数 82 / 839 / 806 不变，墙钟 162.93 秒。非内部包的 `.mbti` 只有 `storage` 的一行签名变化；测试文件的差异里没有一行断言被改动（`evidence/d0/slice-gated-constructor/`）。
- **F-7 `ERStorage` 值的公开来源共八处。** 三处属 P-4 的 (a) 类：两个构造函数（`ERStorage::new`、`ERStorage::with_blob_store`）与 `Controller.storage` 公开字段。五处属 (c) 类：开放 trait 的方法参数 `AsyncTaskLifecycleHook::on_setup`、`RuntimeHook::on_setup`、`SetupAcceptanceHook::before_setup`、`SetupAcceptanceHook::after_setup`，以及钩子上下文的公开字段 `AsyncCleanupHookContext.storage`（对八份 `.mbti` 的一次性检索，命令与输出见 `evidence/d0/population/handle-sources.txt`）。
- **F-8 driver 层是应用自带的句柄。** `DatabaseDriver` 与 `TransactionConn` 是 `pub(open)` trait，带 `execute`、`query`、`begin_transaction`、`commit`；`SqliteDriver::open*`、`PostgresDriver::open` 由应用调用（`src/driver/pkg.generated.mbti`）。负责人已定：这一层的原始 SQL 归 P-14 第 (ii) 条的残余。
- **F-9 H-1 的五格已在基线复现。** 最小 schema：一个实体，其 `due_hits` 列只由一条定时触发器的补丁写。`Controller::create_fact` 写该列被 `DerivedFieldWriteForbidden` 拒绝（对照）；`Controller::atomic_increment`、`Controller::atomic_compare_and_set`、`BusinessTransactionScope::atomic_increment`、`BusinessTransactionScope::atomic_compare_and_set`、`ActionWriteContext::atomic_increment` 五个调用都被接受并改了存储值（`evidence/d0/probe-h1/`，SQLite）。
- **F-10 `ComputationContext` 的写方法分两种。** `*_owned_*`、`set_owned_global_value`、`ensure_group_host_by_key`、`advance_external_process_fence` 在方法体开头校验所写对象是当前计算声明的目标；`set_internal_state` 只校验键的前缀（`evidence/d0/population/trial-classification.md` 第 8–13 行）。
- **F-11 迁移处理器与受管运行时经公开字段拿到的 `Controller`，在仓库内只被用于读与派发。** 处理器（测试中）用到 `get_global_value`、`now_ms`、`driver`；处理器的写入靠返回值，由引擎写进声明的目标。`ManagedRuntime` 自己对 `controller` 的使用除两个直写转发外都是读、派发、setup 与编解码（一次性检索，见 `evidence/d0/population/controller-field-uses.txt`）。
- **F-12 既有声明不能完整替代审计回调的同事务写。** `Transform` 的事件跟踪能按事件在同一事务派生行（既有测试 `src/insert_time_rsm_initial_state_test.mbt`、`src/computations/transform_contract_test.mbt`，在基线门禁中通过），但其回调签名只收到单个 `RecordMutationEvent`，没有任何声明能收到 `TransactionalAuditContext.deltas` 那份按事务合并的变更。负责人已定：仍关闭，缺口另立任务（P-3 补充结论）。
- **F-13 一次性原型包不使用任何将被关闭的符号。** `src/write_model_prototype/` 只在白盒测试里导入 `core` 与 `driver`，检索不到 `ERStorage::new`、`with_transaction`、`.storage`、`.driver()`、G1 方法名（见 `evidence/d0/population/prototype-package-uses.txt`）。
- **F-14 规模（近似，按接收者变量名分类，精确值以删除符号后编译器的报错为准）。** 测试中经 `Controller` 的七个直写方法约 2606 处、349 个测试块、113 个文件；经事务作用域的直写约 86 处、28 个测试块；经受管运行时约 25 处；`run_in_storage_transaction` 6 处；`Controller` 与事务作用域的原子写 8 处、2 个文件。内核非测试代码对 `Controller.storage` 的使用：`async_computations` 40 处、`migration` 106 处、`computations` 1 处；`.driver()` 21 处；跨包管道函数约 30 处。测试中 `.storage` 212 处、`ERStorage::new` 118 处。

## 2. 目标与完成定义

| Task 条目 | 怎样确立 |
|---|---|
| 核心目标 1 | 契约 1。G1 的 24 个方法从全部非内部 `.mbti` 中消失；G2 的 (a)(b) 两类符号的签名带内核能力参数；(d) 类按 D-05；人口文档中未归类成员为 0；验收者独立重新派生并逐项裁定；模块之外的对照攻击编译失败 |
| 核心目标 2 | 契约 2。H-1 至 H-4 共 24 格各有一个可复跑的测试与其在基线上的输出，结论与处置逐格写进台账 |
| 核心目标 3 | 契约 3。`bash scripts/ci.sh` 退出码 0；被改写的测试文件全部落在允许变更清单内；第二类逐个裁定；PR 指向 `main`、未合入 |
| REQ-01 | M-02 交付 `docs/write-surface-closure/population.md`；M-06 在最后一个提交上复核 |
| REQ-02、REQ-03 | M-01、M-03、M-04、M-05 的关闭步；每步门禁全绿即内核自身调用方成立 |
| REQ-04、REQ-05 | M-01 第 1 步；处置分散在 M-01 第 3 步与 M-05 |
| REQ-06 | 取决于 H-3 的结论，见 R-03；复现则在 M-05 实现 P-7 的规则 |
| REQ-07 | 允许变更清单 `docs/write-surface-closure/test-changes.md`，由 M-01、M-03、M-04、M-05 的各步追加 |
| REQ-08、REQ-09、REQ-12 | M-06 |
| REQ-10 | 全程不改 `src/write_model_prototype/`；F-13 表明关闭不波及它 |
| REQ-11 | 每圈验收对本圈新增文本做一次性检索 |

**完成定义。** 三份契约全部通过，八条风险全部退休，六个里程碑全部 `已完成`。

## 3. 决定登记

- **D-01 可见性机制：内部包里的抽象能力类型。** 新增包 `src/internal/kernel`（包路径 `fluxionlab/axiom/internal/kernel`），内含一个抽象类型 `Cap` 和唯一的铸造函数 `Cap::mint()`。「模块之外不可调用」的含义定为：该符号有一个类型为 `@kernel.Cap` 的必需参数，或者它的接收者类型的值只能经这样的符号取得。理由：F-2、F-3 表明模块之外既不能导入该包也造不出值，F-5、F-6 表明它在真实树、两个后端和完整门禁上成立。证据：`evidence/d0/visibility/`、`evidence/d0/slice-gated-constructor/`。被否的替代：(i) 只从根门面撤掉重导出——F-1；(ii) 把句柄类型整个搬进内部包、依靠「未导入的包的类型不能调用方法」——这条规则会连带让 (c) 类钩子收到的句柄失效，超出负责人划的范围，而且该规则在模块内的表现立项时观察到不一致，不作为依据；(iii) 把四个包合并成一个包、用包内私有——改变项目画像的分层。若它错了：G2 的全部关闭要重做。此风险已在立项期退休（R-01）。
- **D-02 能力值不得外泄。** 任何非内部包的 `.mbti` 中不得出现：返回 `@kernel.Cap` 的函数；类型含 `@kernel.Cap` 的公开字段；函数类型的参数（回调）里出现它；`pub(open)` trait 的方法签名里出现它；对它的 `pub using`。理由与证据：F-4。若它错了：某个加闸符号对模块之外重新可调用，补一处即可，不牵连其它里程碑。
- **D-03 存储句柄一侧（P-4 的 (a)）按「拿不到句柄」关闭。** `ERStorage::new`、`ERStorage::with_blob_store` 增加能力参数；`Controller.storage` 改为私有字段，另设带能力参数的访问器；`Controller::driver()` 增加能力参数；`@driver.with_transaction` 增加能力参数；根门面不再重导出 `ERStorage` 类型与 `with_transaction`。`ERStorage` 的四十个写方法本身不改。理由：F-7 列出的来源加闸之后，模块之外拿不到 `ERStorage` 的值，这些方法就无从调用（F-5 的正反对照）；F-7 中属 (c) 类的五处按 P-4 不在本项，登记为 OOS-03。被否的替代：给四十个写方法逐个加能力参数——会让 (c) 类钩子手里的句柄一并失效，等于在本项关闭 (c)。若它错了（存在 F-7 之外的来源）：补闸该来源。`with_transaction` 加闸之后应用仍可在自带 driver 上自行开事务，这一点按 P-4 补充结论一是已确认的残余（OOS-05）。
- **D-04 内核跨包管道（P-4 的 (b)）一律加能力参数，成员以 M-02 的归类为准。** 立项时已知的成员：`run_in_retryable_framework_transaction`、`propagate_mutations_in_tx`、`propagate_mutations_with_phase1_in_tx`、`claim_idempotency_in_tx`、`finish_idempotency_in_tx`、`notify_before_commit_in_tx`、`Scheduler` 的 `propagate*` 与 `initialize_all*`、`ComputationContext::new`、`ComputationContext::set_internal_state`。`ComputationContext` 的其余写方法逐个归类：方法体校验了所写对象是当前计算声明的目标的，归「由声明驱动的框架写」并保持公开；写不出声明绑定的加闸。理由：P-4 补充结论二与 F-10。若它错了：个别方法改判，改动限于该方法的签名与调用点。
- **D-05 经公开字段带出的 `Controller`（P-4 的 (d)）按「带不出不透明写」关闭，字段保持公开。** `ManagedRuntime.controller` 与 `MigrationHandlerContext.controller` 不改可见性。关闭的含义是：G1 删除、D-03 与 D-04 落地之后，`Controller` 的公开方法里没有一个既不带能力参数、又能不经声明写基础事实；这一点由 M-02 的人口文档对 `Controller` 的每个公开方法逐个归类来确立。理由：F-11——处理器与受管运行时对该字段的正当用法是读与派发，字段私有化会去掉这些用法而不增加任何保护。被否的替代：字段私有化并补转发方法。若它错了：改为私有化，影响 `src/facade.mbt` 与迁移引擎构造上下文的十余处。
- **D-06 G1 的删除清单。** `Controller` 的九个方法（`create_fact`、`create_facts_batch`、`update_fact`、`delete_fact`、`create_relation`、`update_relation`、`delete_relation`、`atomic_increment`、`atomic_compare_and_set`）；`BusinessTransactionScope` 的同名九个；`StorageTransactionScope` 的两个，连同该类型、`Controller::run_in_storage_transaction` 与根门面对它的重导出；`TransactionalAuditContext` 的两个；`ManagedRuntime` 的两个转发。`run_in_business_transaction` 与 `BusinessTransactionScope::dispatch` 及其读方法保留。`register_transactional_audit_callback` 保留，回调成为只读观察者。依据：P-2、P-3 及其补充结论。
- **D-07 测试支撑入口（P-5）。** 新增内部包 `src/internal/test_support`，内含抽象类型 `TestCap` 与 `TestCap::mint()`。`runtime` 包新增类型 `TestWriter`，只能经 `Controller` 上一个以 `@test_support.TestCap` 为参数的方法取得；它带七个方法，名字与参数同被删除的 `Controller` 直写方法，方法体由原方法原样搬入，不改逻辑。除 `runtime` 包为了写出签名而在主导入块导入 `internal/test_support` 之外，其它包只允许在 `for "test"` 或 `for "wbtest"` 导入块里导入它；这一条由对各 `moon.pkg` 的一次性检索核对。原子写两个方法不进入 `TestWriter`：F-9 表明它们在 `Controller` 上绕过守卫，搬进去等于保留一个已复现的缺陷；用到它们的测试按第二类逐个裁定。`README.mbt.md` 的示例一律改为经交互派发。被否的替代：把实现搬进内部包——直写的实现依赖 `Controller` 的私有字段与十余个包内私有函数，搬出去就得把它们都变成公开符号。若它错了（搬移后某个测试必须改断言才能通过）：见 R-04。
- **D-08 模块之外的对照由验收者用一次性草稿模块完成，不入库。** 做法同 F-5：在临时目录建一个 workspace，成员是本分支的干净克隆与一个外部模块，外部模块里写组合攻击并 `moon check`。理由：P-8 把信任基限于 `.mbti`、编译器与已有门禁；一次性草稿模块用的正是编译器。不为此新增门禁脚本或仓库内的第二个模块。
- **D-09 登记去向与范围外事项（P-13）。** 缺陷与证伪进 `docs/escaped-defects/`；下列范围外事项记入评审账本（`out-of-scope`），M-06 汇总进 PR 描述：OOS-01 `dispatch_event_source` 不经准入；OOS-02 迁移处理器不透明；OOS-03 (c) 类扩展 trait 与回调参数里的事务连接、存储句柄（含 F-7 的五处）；OOS-04 「每事务一行汇总」的审计行没有声明式表达；OOS-05 应用自带 driver 上的原始 SQL；OOS-06 Pass 6 对级联删除、内联外键置空与尾部擦除的建模；OOS-07 项目画像写 7 个子包而树上另有原型包；OOS-08 `ActionWriteContext::atomic_increment` 绕过守卫（F-9 第五格，按 P-9 台账记 `open`，修复归第 2 项）。
- **D-10 工作者的模型放置。** 任务文件把 G2 句柄外露的关闭放在 Claude Fable 5.2 high，理由是它依赖尚未验证的可见性机制。该机制已在立项期验证（R-01），F-6 表明改动是在编译与测试道护航下的机械改写，因此 M-01 第 2 步与 M-03 各步改用 Claude Opus 5.5 high；升级规则不变。各步的放置见第 6 节。

## 4. 风险清单

| 编号 | 不确定的量 | 依赖它的决定 | 消除方式与分支 | 状态 |
|---|---|---|---|---|
| R-01 | 工具链是否有「对本模块其它包可见、对模块之外不可见」的机制，且在真实树、两个后端和完整门禁上成立 | D-01、D-03、D-04、D-07 | 立项期义务。玩具模块正反对照、真实树上的组合攻击对照、全树切片的完整门禁（F-2 至 F-6） | 已退休 |
| R-02 | 现有声明能否替代审计回调的同事务写 | D-06 中审计两个方法的处置 | 立项期义务（P-3）。结论为不能完整替代，已交回负责人并得到「仍关闭、缺口另立任务」的决定（F-12） | 已退休 |
| R-03 | H-1 至 H-4 其余 19 格的结论 | D-07 中原子写不进入 `TestWriter`；REQ-06 是否适用 | M-01 第 1 步。分支：H-3 复现→M-05 按 P-7 (a) 实现并交红转绿证明；H-3 证伪→REQ-06 不适用，台账记 `refuted`。H-2、H-4 无论结论如何，所在写面都按 D-06 删除，复现的按 P-13 的形态留证；`ActionWriteContext` 上复现的格子按 P-9 记 `open` | 开放 |
| R-04 | `TestWriter` 搬移后，既有测试能否只替换调用、不改断言就通过 | D-07 | M-04 第 1 步在 `runtime` 包的测试上先跑通。分支：出现必须改断言的测试→该测试转入第二类逐个裁定；同一原因超过 5 个→提请复评 | 开放 |
| R-05 | 人口派生的精度：汇点追踪脚本不识别 `impl … with` 的方法边界，`.query(` 里的 DML 只粗查，经闭包传递的调用看不出 | 契约 1 的 B 类覆盖 | M-02 第 1 步。做法：汇点调用点以 `rg` 对汇点名的原始输出逐条归到所在函数并人工核对边界；另从八份 `.mbti` 反向列出签名里出现句柄类型的全部公开符号，两路对照。分支：两路不一致的成员补入人口并重跑 | 开放 |
| R-06 | 第二类测试（以被关闭写面为被测对象）的数量与单个裁定成本；立项只按接收者名估了约 44 个测试块，没有试裁 | 契约 3 的 C 类；M-05 的步数 | M-05 第 1 步先交 4–6 个校准。分支：实际数量超过估计的两倍→提请复评修正 `C` | 开放 |
| R-07 | (b) 类加闸的调用点规模，以及 `ComputationContext` 十七个写方法逐个归类的结果 | D-04；M-03 的步数 | M-02 归类给出名单；M-03 第 1 步实测调用点。分支：归类为加闸的方法在内核之外的包的测试回调里被用作被测对象→转入第二类裁定 | 开放 |
| R-08 | 根门面撤掉 `ERStorage`、`with_transaction`、`StorageTransactionScope` 的重导出后，`README.mbt.md` 的可执行示例与文档句子要改多少 | REQ-08；M-06 的步数 | M-06 第 1 步以编译器对 `README.mbt.md` 的报错与对文档的一次性检索取数 | 开放 |

## 5. 验收契约

### 契约 1：交互之外不再有内核提供的不透明基础事实写入口（核心目标 1）

- **人口的权威来源。** `moon info` 生成的八份非内部 `pkg.generated.mbti`（公开符号全集）与 `src/**` 中不以 `_test.mbt`、`_wbtest.mbt` 结尾的源码（调用关系）。写汇点为：`ERStorage` 的写方法（名单从 `src/storage/pkg.generated.mbti` 取并写进人口文档）、`src/runtime/row_insert.mbt` 的五个助手、`driver` 与 `storage` 两个包之外的 `.execute(`、含 DML 的 `.query(`。人口成员有两种行：从汇点调用点追到的公开符号；签名里交出句柄（`ERStorage`、事务连接、driver、可写上下文）的公开符号、公开字段与开放 trait 方法。
- **信任基。** `.mbti`、MoonBit 编译器、`scripts/ci.sh`。
- **未知即失败。** 汇点调用点没有落在任何一行的、成员没有归类的、归类理由写不出声明与写集来源的，都使契约失败。
- **残余容忍。** 0（P-8）。
- **B 类：覆盖与关闭形态。** (1) 汇点调用点的 `rg` 原始输出条数等于人口文档中登记的调用点条数。(2) 归为「本项关闭」的 G1 成员在八份 `.mbti` 中检索不到。(3) 归为「本项关闭」的 G2 成员在 `.mbti` 中的签名含 `@kernel.Cap`，`TestWriter` 的取得方法含 `@test_support.TestCap`。(4) D-02 的五种泄漏形态在八份 `.mbti` 中检索为 0，对 `@test_support.TestCap` 同样。(5) `git diff e225a67..HEAD -- 'src/**/pkg.generated.mbti' src/pkg.generated.mbti` 中新增的每一行 `pub` 都在人口文档里有一行说明。(6) 除 `runtime` 外没有包在主导入块导入 `internal/test_support`。
- **A 类：模块之外的对照。** 按 D-08，外部模块中的三段攻击——F-5 的组合直写、经 `Controller` 的公开字段或方法取存储句柄后写、调用任一 G1 方法——`moon check` 全部失败，报错位置在攻击者的代码里。
- **C 类：归类。** 固定人口为人口文档的全部行；全查（P-6）。裁定依据是 P-1 的口径 (a) 及 P-3、P-4 的补充结论：写集（哪些实体、哪些列、哪种变更）由 schema 声明静态确定的入口保留并写明声明与写集来源，取值可以来自调用方。工作者给出归类与理由；验收者从源码独立裁定，不看工作者的理由，再比对。不一致的成员按未知处理；发现一处裁定错误时对已锁定的成员就同一误区做定向扫查。裁定记录在 `docs/write-surface-closure/population.md` 与各圈的验收记录。
- **资格化方式。** B 类 (2)(3)：在基线上应报告失败（符号在、签名无能力参数），在 F-6 的切片上 `ERStorage::new` 一行转为通过，已运行。B 类 (4)：玩具模块的 L1–L4 命中、L0 与 L5 不被利用，已运行。A 类：F-5 的一正三反，已运行。C 类：试归类里同时有应判关闭的（第 1–4、12 行）与应判保留的（第 5–11 行），判据能把两者分开；独立性由验收者不读工作者理由保证。
- **一次真实切片上的运行。** 汇点追踪：248 个调用点、158 个所在函数，其中公开的 `runtime` 50、`async_computations` 9、`migration` 3、`storage` 12，机器时间不足 1 秒（`evidence/d0/population/sink-trace-output.txt`；精度缺口见 R-05）。试归类：16 个成员，五类都出现，未知 0，1 行标为待复核（`trial-classification.md`）。句柄来源检索：8 处（F-7）。关闭形态：切片上 1 个符号通过、其余按预期未通过。模块之外的对照：4 次运行。
- **单位成本。** 试归类中计时的一批 5 个成员共 26 秒（主 agent，方法的文档注释直接写明了校验，属于容易的一类）。工作者与验收者的成本取上一个任务 `docs/axiom-honoured-declarations/retro.md` 终止总结的实测：工作者每步墙钟中位 29 分钟（18–62），验收每圈中位 13 分钟（6–21）。按每步 8–12 行估算，M-02 约 10 步。模块之外的对照一次约 15 秒（编译外部模块）。

### 契约 2：三处缺陷候选的每一格都有执行层面的结论（核心目标 2）

- **人口。** 24 格，固定如下。H-1（原子写不过派生字段守卫）：持有者 {`Controller`、`BusinessTransactionScope`、`ActionWriteContext`} × 操作 {`atomic_increment`、`atomic_compare_and_set`}，SQLite，6 格。H-2（原子写不发变更事件）：同样 6 个组合 × {SQLite、PostgreSQL}，12 格，可观察量是依赖该列的下游计算在原子写之后是否更新。H-3（事务内派发不读计划隔离级）：{SQLite、PostgreSQL}，2 格，可观察量是计划隔离级高于事务隔离级的交互在该事务内被派发时，实际所处的隔离级与是否报错。H-4（审计回调的写丢弃变更事件）：{`create_fact`、`create_facts_batch`} × {SQLite、PostgreSQL}，4 格。
- **信任基、未知、残余。** 同契约 1；没有执行结论的格子使契约失败；残余 0。
- **A 类命令与预期。** 每格一个不含应用代码的最小 schema 测试，断言写的是「按契约应有的行为」，在基线上运行：失败且失败在目标断言上即复现，通过即证伪；编译错误与夹具错误不算结论。PostgreSQL 的格子经 `@driver.with_isolated_pg_db` 运行。复现且所在写面保留的（预期只有 H-3 可能）：`bash scripts/escape-proof.sh <pkg> <修复前提交> <过滤器>` 给出 `red [test-failure]` 转 `green`。复现且写面被删除的：基线上的测试源码与输出存 `evidence/cycle-<c>/`，加该符号从 `.mbti` 消失的差异（P-13）。证伪的：台账 `refuted`，有长期价值的测试留在 `src/`。`ActionWriteContext` 上复现的：台账 `open`（P-9）。
- **资格化方式。** 每个探针测试自带对照：同一 schema 上经已知受守卫的路径（如 `create_fact` 写该列）得到拒绝，证明夹具里守卫确实生效；探针断言失败时打印实际结果。已在 F-9 的五格上运行。
- **一次真实切片上的运行。** H-1 的 5 格（`Controller` × 2、`BusinessTransactionScope` × 2、`ActionWriteContext::atomic_increment`）：5 格全部复现，通过 0，未知 0；对照行为「拒绝」（`evidence/d0/probe-h1/`）。立项期的这 5 格由主 agent 在草稿克隆上运行，M-01 第 1 步由工作者按台账要求重新交付，不计入进度量。
- **单位成本。** 5 格首次编译加运行共 9.9 秒，缓存后重放 0.04 秒；即每格机器时间约 2 秒。未实测的部分：PostgreSQL 上的格子与需要下游计算的 H-2、H-4 夹具，列入 R-03。

### 契约 3：全部改动通过门禁并以分支与 PR 交付，既有行为的覆盖没有因改写而丢失（核心目标 3）

- **A 类。** `bash scripts/ci.sh` 退出码 0；`moon info && moon fmt` 后工作树无差异；测试总数相对基线（82 / 839 / 806）的每一处减少都对应允许变更清单第二类里一条「随写面删除」的记录；PR 存在、指向 `main`、状态为未合入。
- **B 类：只替换数据进入方式的改写。** 人口：`git diff --name-only e225a67..HEAD -- '*_test.mbt' '*_wbtest.mbt' '*.mbt.md'` 的全部文件。每个文件要么列在 `docs/write-surface-closure/test-changes.md` 的第一类，要么列在第二类；两类之外的文件即失败。第一类文件的判据：该文件的差异中没有任何一行增删匹配 `assert|inspect|fail\(`；命中的文件不得留在第一类，转入第二类。残余 0。
- **C 类：以被关闭写面为被测对象的改写。** 固定人口为清单第二类的每个测试块；全查（P-6）。裁定依据是基线 `e225a67` 上该测试的原文：原断言表达的行为在新入口下是否仍被断言，或该行为是否确已随写面删除。工作者逐个写明原断言、处置（迁到保留入口或随写面删除）与理由；验收者对照基线原文独立裁定。记录在 `test-changes.md` 与验收记录。
- **资格化方式。** B 类判据的正反对照已运行：F-6 的切片（43 个测试文件）命中 0；在其上把一处 `assert_eq` 换成 `assert_true(true)` 后命中 2（`evidence/d0/slice-gated-constructor/test-diff-rule-controls.txt`）。A 类是项目已有门禁。C 类由独立裁定保证，立项期没有试裁（R-06）。
- **一次真实切片上的运行。** 完整门禁在基线上 158.65 秒、在全树切片上 162.93 秒，均退出码 0。B 类判据在切片的 43 个文件上运行，通过 43，失败 0，未知 0。
- **单位成本。** 完整门禁约 160 秒；B 类判据不足 1 秒；切片的 118 处调用点由一次脚本替换完成。C 类未实测，见 R-06。

## 6. 圈计划

每个里程碑的验收命令都包含 `bash scripts/ci.sh` 与对本里程碑涉及的 `.mbti` 行的一次性检索；下表只列额外的。工作者模型一栏的依据是任务文件「模型放置」与 D-10。

| 里程碑 | 可观察的结果 | 覆盖 | 前置 | 额外的验收 | 退休 | 进度量 | 估算圈数 |
|---|---|---|---|---|---|---|---|
| M-01 竖切 | 24 格探针各有结论与台账条目；`src/internal/kernel` 落地，存储句柄一侧按 D-03 关闭；四个原子写方法（`Controller` 与 `BusinessTransactionScope` 各两个）删除 | REQ-04、REQ-05 的一部分；REQ-02、REQ-03、REQ-07 各一条竖切 | 无 | 契约 2 全部；契约 1 的 B (2)(3)(4) 对本里程碑的符号；A 类对照的第一、二段 | R-03 | `h-cells-open(down)`，初值 24 | 4 |
| M-02 人口与归类 | `population.md`：全部成员有归类，未知 0 | REQ-01 | M-01 | 契约 1 的 B (1) 与 C 类 | R-05 | `unclassified-rows(down)`，初值为第 1 步派生出的行数 | 10 |
| M-03 跨包管道 | M-02 归为「内核跨包管道」的符号与 `ComputationContext::new` 全部带能力参数；内核各包与测试相应改写 | REQ-02、REQ-03、REQ-07 | M-02 | 契约 1 的 B (3)(4)(5) | R-07 | `ungated-plumbing(down)`，初值为 M-02 给出的名单长度 | 3 |
| M-04 直写入口换成测试支撑入口 | `TestWriter` 落地；`Controller` 的七个直写方法与 `ManagedRuntime` 的两个转发删除；全部测试改经 `TestWriter` | REQ-02、REQ-07 第一类 | M-01 | 契约 3 的 B 类；契约 1 的 B (2)(6) | R-04 | `direct-write-sites(down)`，初值为第 1 步删除符号试编译时编译器报出的调用点数 | 6 |
| M-05 作用域与审计回调的写面 | `BusinessTransactionScope` 的七个直写方法、`StorageTransactionScope` 及 `run_in_storage_transaction`、审计回调上下文的两个写方法删除；第二类测试逐个裁定；H-3 按结论处置 | REQ-02、REQ-05、REQ-06、REQ-07 第二类 | M-01、M-04 | 契约 3 的 C 类；契约 1 的 B (2)；H-3 复现时的红转绿证明 | R-06 | `class2-tests-open(down)`，初值为第 1 步由编译器报错取得的测试块数 | 7 |
| M-06 文档、终验与 PR | `README.mbt.md` 与各文档同步；人口在最后一个提交上复核；PR 开出并含迁移对照、OOS 汇总与台账索引 | REQ-08、REQ-09、REQ-11、REQ-12；三份契约的终验 | 全部 | 三份契约全部命令；A 类对照的三段 | R-08 | `open-reqs(down)`，初值 4 | 3 |

**量反映不了的完成条件。** M-01：存储句柄一侧的五处改动与四个原子写方法的删除（逐条核对 `.mbti`）；用到原子写的测试的第二类裁定。M-04：`moon.pkg` 导入位置的核对。M-05：H-3 的处置。M-06：PR 的状态与描述内容。

**初始的步划分。**

- M-01：(1) 24 格探针与台账，Opus 5.5 high；(2) `src/internal/kernel` 与 D-03 的五处改动及全部调用点，Opus 5.5 high；(3) 删除四个原子写方法，受影响测试按第二类裁定（估 2 个文件 8 处），Opus 5.5 high。
- M-02：(1) 派生全部人口行并归类其中 4–6 行校准口径；(2) 起每步 8–12 行，按组推进：G1、句柄外露、`ComputationContext` 的写方法、`runtime` 其余公开符号、`async_computations` 与 `migration`、开放 trait 与回调。全部 Opus 5.5 high。本里程碑各步不改可执行代码，验收不建干净环境。
- M-03：(1) 六个管道函数与 `Scheduler` 的方法；(2) `ComputationContext::new` 与归为加闸的写方法；(3) 留作 R-07 分支的余量。Opus 5.5 high。
- M-04：(1) `src/internal/test_support` 与 `TestWriter`，旧方法暂留，改写 `src/runtime` 的测试，Opus 5.5 high；(2) `src/computations` 的测试；(3) `src/async_computations` 与 `src/migration` 的测试；(4) 根包的测试与 `README.mbt.md`；(2)–(4) Opus 5.5 medium；(5) 删除七个方法与两个转发，由编译器确认无剩余调用，Opus 5.5 high。
- M-05：(1) `StorageTransactionScope` 与 `run_in_storage_transaction`（估 6 个测试块，兼作第二类裁定的校准）；(2) 审计回调上下文的两个写方法；(3)–(5) `BusinessTransactionScope` 的七个直写方法，每步 8–12 个测试块；(6) H-3 的处置。全部 Opus 5.5 high。
- M-06：(1) 文档同步与 `README.mbt.md`；(2) 终验、迁移对照与 PR。Opus 5.5 medium。

## 7. 估算与硬预算

- **`C` = 33 圈。** 各里程碑的步数加约两成返工：4 + 10 + 3 + 6 + 7 + 3。假设：工作者每步墙钟中位 29 分钟、验收每圈中位 13 分钟（上一个任务的实测），完整门禁 160 秒（本任务实测）；M-02 的行数约 100（立项估算，M-02 第 1 步实测后修正）；第二类测试约 44 个测试块（R-06）。下一次核对点：M-01 验收通过时核对每步墙钟，M-02 第 1 步核对行数，M-05 第 1 步核对第二类测试数。
- **硬预算。** 外部付费 USD 0（P-11），已用 0。不设验收圈数硬上限（P-6）。
