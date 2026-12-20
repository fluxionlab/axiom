```text
status: 立项中
design-round: 3/3
cycle: 0/46
current-milestone: M-01
milestones: 0/7
risks: 2/9
progress: h-cells-open(down): 42
reentries: 0
next-step: 再设计：处理评审账本 B-01（改回 open：异步计算引擎的公开符号让模块之外自选计算目标，attach 替调用方铸造能力调用加闸的注册入口，handle_async_return 也以该目标作属主，没有任何绑定的事实实体被写入，见 evidence/d2/review-d2/async-engine-self-chosen-target.txt）。先交回负责人：异步计算的定义是否必须来自 schema 声明；同时交回 N-08 的范围判定（调度器输出通道在本项关闭还是属 P-4 (c)）。这是首次立项的第三次修订，再不通过即协议失败
```

# 关闭交互之外的不透明写面：设计

任务文件：`docs/write-surface-closure/write-surface-closure-task.md`。本文只陈述当前结论；过程在 `retro.md`，实验输出在 `evidence/`。下文的 P-n 指任务文件「价值判断」一节的条目，含 2026-12-20 的五条立项期补充结论。

## 1. 背景与基线

**基线。** 产品代码的基线是 `main` 的 `e225a67`。任务分支 `claude/charming-noyce-71b73c` 在其上只增加了 `docs/write-surface-closure/` 下的文件，立项时工作树干净。在 `1ad923a`（产品代码与 `e225a67` 相同）上运行 `bash scripts/ci.sh`：退出码 0，wasm-gc 82、native 839、js 806 个测试全部通过，墙钟 158.65 秒（`evidence/d0/baseline/ci-summary.txt`）。

**事实。** 下列每条都有运行输出，位置在括号里。

- **F-1 模块之外可以直接导入任何一个非内部子包。** 草稿模块直接导入库的子包 `rt` 并调用其公开函数，编译通过（`evidence/d0/visibility/toy-run.txt` 的 A7）。因此从根门面撤掉重导出不构成关闭；公开符号的人口是七个子包加根门面，共八份 `pkg.generated.mbti`。
- **F-2 `internal/` 目录下的包不能被别的模块导入。** 报错为 `Cannot import internal package … due to internal visibility rules`（同上 A1；真实树上见 `evidence/d0/visibility/real-tree-attack/03-gated-attack-imports-internal.txt`）。规则按模块判定，与模块名是否以本模块路径为前缀无关（同上 A8）。本模块的各包及其黑盒测试可以导入，包括只在 `for "test"` 导入块里导入（玩具模块 `lib/src/comp/comp_test.mbt`、`lib/src/root_test.mbt` 通过；真实树上见 F-6）。
- **F-3 没有导入内部包的代码造不出该包里抽象类型的值。** 结构体字面量、不带包名调用铸造函数、经依赖别名拼包路径三种写法都被拒绝（`toy-run.txt` 的 A4–A6，`real-tree-attack/04-gated-attack-forges-literal.txt`）。
- **F-4 能力值有四种自造的泄漏会被模块之外利用。** 公开函数返回它、公开字段持有它、公开函数的回调参数收到它、开放 trait 的方法参数收到它，四种情形下模块之外都能把它传给加闸的符号并通过编译；用 `pub using` 再导出类型别名则不能用来铸造（`toy-run.txt` 的 L1–L5，L0 为对照）。
- **F-5 基线上，模块之外不经 `Controller` 就能写入基础事实。** 一个 workspace 里的外部模块只用公开符号——`@storage.ERStorage::new`、自己打开的 SQLite driver、`@driver.with_transaction`、`ERStorage::create_in_tx`——写入一行并通过测试（`real-tree-attack/01-baseline-attack-succeeds.txt`）。给 `ERStorage::new` 加一个内部包里的能力参数之后，同一段代码编译失败，报错位置在攻击者的调用点（`02-gated-attack-unchanged.txt`）；改为导入内部包或用字面量伪造也失败（`03`、`04`）。
- **F-6 「给一个公开符号加能力参数」在全树上通过完整门禁，做了两条切片。** 切片一：草稿克隆里新增 `src/internal/kernel`，`ERStorage::new` 增加能力参数，118 处调用点（47 个文件，其中测试文件 43 个）用一次脚本替换加 `moon fmt` 改完；`bash scripts/ci.sh` 退出码 0，测试数 82 / 839 / 806 不变，墙钟 162.93 秒；非内部包的 `.mbti` 只有 `storage` 的一行签名变化（`evidence/d0/slice-gated-constructor/`）。切片二：在切片一之上给 `ERStorage::create` 与 `ERStorage::create_in_tx` 增加能力参数，447 处调用点（50 个文件）由一个「读编译器报错位置、在该处补实参」的脚本三轮改完；`bash scripts/ci.sh` 退出码 0，测试数 82 / 839 / 806 不变，墙钟 153.96 秒；`.mbti` 只有这两个方法的签名变化（`evidence/d0/slice-gated-write-methods/`）。
- **F-7 模块之外可以从扩展钩子的参数拿到 `ERStorage`，只关句柄的来源关不住写。** `ERStorage` 值的公开来源共八处：两个构造函数、`Controller.storage` 公开字段，以及五处 (c) 类——开放 trait 的方法参数 `AsyncTaskLifecycleHook::on_setup`、`RuntimeHook::on_setup`、`SetupAcceptanceHook::before_setup`、`SetupAcceptanceHook::after_setup` 与钩子上下文的公开字段 `AsyncCleanupHookContext.storage`（`evidence/d0/population/handle-sources.txt`）。在切片一（构造函数已加闸）上，模块之外的代码实现 `SetupAcceptanceHook` 并注册，存下 `before_setup` 收到的句柄，再调 `storage.create` 写入一行，测试通过（`real-tree-attack/05-gated-constructor-hook-parameter-attack.txt`）。在切片二（`create` 已加闸）上同一段代码编译失败，报错位置在攻击者对 `storage.create` 的调用（`06-gated-write-method-hook-parameter-attack.txt`）。`ERStorage` 的 75 个公开方法里写方法约 43 个（名单按方法名初判，见 `handle-sources.txt` 末节；逐个归类属 M-02）。
- **F-8 driver 层是应用自带的句柄。** `DatabaseDriver` 与 `TransactionConn` 是 `pub(open)` trait，带 `execute`、`query`、`begin_transaction`、`commit`；`SqliteDriver::open*`、`PostgresDriver::open` 由应用调用（`src/driver/pkg.generated.mbti`）。负责人已定：这一层的原始 SQL 归 P-14 第 (ii) 条的残余。
- **F-9 H-1 的六格已在基线复现。** 最小 schema 一：一个实体，其 `due_hits` 列只由一条定时触发器的补丁写；`Controller::create_fact` 写该列被 `DerivedFieldWriteForbidden` 拒绝（对照），而 `Controller::atomic_increment`、`Controller::atomic_compare_and_set`、`BusinessTransactionScope::atomic_increment`、`BusinessTransactionScope::atomic_compare_and_set`、`ActionWriteContext::atomic_increment` 五个调用都被接受并改了存储值。最小 schema 二：一个全局值声明为某实体的行数；两行时读到 2（对照），`Controller::atomic_increment` 对该全局键加 5 被接受，此后行数仍是 2 而读到 7（`evidence/d0/probe-h1/`，SQLite）。
- **F-10 `ComputationContext` 的写方法校验的属主来自 handle 自报，基线上应用可以自选。** `*_owned_*`、`set_owned_global_value`、`ensure_group_host_by_key`、`advance_external_process_fence` 在方法体开头校验所写对象是当前属主的目标，`set_internal_state` 只校验键的前缀（`evidence/d0/population/trial-classification.md` 第 8–13 行）。属主取自计算 handle 的 `target()`（`src/runtime/scheduler.mbt:1716`、`:1956`、`:2077`）。基线上有两条路让模块之外的 handle 自报任意目标并借此写入一个没有任何声明的事实实体，都已实测成功：经 `Controller::register_computation` 直接注册（`evidence/d0/review-d0/owner-self-selection-outside-module.txt`）；经工厂为一条已声明的自定义计算构造、却自报另一个目标（`evidence/d1/owner-binding/01-before-fix.txt`）。切片三——两个无声明注册入口加能力参数、`build_handle_from_binding` 在 handle 自报目标超出绑定声明时报错——之后，前一条编译失败，后一条 `setup` 报错且该实体 0 行；86 处调用点由脚本改完（`evidence/d1/owner-binding/02-after-fix.txt`）。这条校验同时查出内核自己的测试里有两个夹具在做同一件事：测试自定义的状态机 handle 绑定在单个状态属性上，却自报并写入另外三到四个没有任何声明的列。按「自报目标必须等于绑定目标」校验时 5 个测试失败（`03-exact-equality-gate.txt`）；把校验放宽到「状态机可以自报其 spec 声明的 `owned_properties`」并给其中一个夹具补上一行 `owned_properties` 声明之后，native 的 839 个测试通过 837 个，剩下 2 个都属于另一个夹具（`04-declared-footprint-gate.txt`）。另一个夹具补上声明后被派生字段守卫拒绝（夹具里还有别的写者写同一批列），要改夹具才能通过。只在构造时校验一次还不够：调度器在初始化与增量传播时重新向 handle 询问 `target()` 来定属主（`src/runtime/scheduler.mbt:1716`、`:1956`、`:2077`），一个第一次报声明目标、之后报别的目标的 handle 通过了校验并写入了未声明的实体（`evidence/d1/review-d1/owner-target-shift-outside-module.txt`）；即使把读到的值存下来，`Properties` 目标里的属性数组仍与应用共享，应用在校验之后往数组里加一个列，内核存下的属主就跟着变（`evidence/d2/owner-pinning/02-shared-array-before-copy.txt`）。同一根因还有两处：`build_handle_from_binding` 把用来比对的那份声明目标原样交给应用的工厂，工厂往它的属性数组里加一个列再返回自报同样加宽目标的 handle，校验放行，钉住的就是加宽后的属主（`03-declared-target-widened-by-factory.txt`）；调度器在传播时把交给 `with_owner_scope` 的同一个目标值又传给钩子（`src/runtime/scheduler.mbt` 的 `on_async_scheduled`、`on_sync_output_produced` 调用处），钩子改动它，上下文里的属主跟着变（`04-owner-scope-probe.txt` 的红）。切片四把属主改成内核自己持有的副本：`build_handle_from_binding` 在调用工厂之前先取定声明（目标的副本与状态机的拥有属性表），工厂拿到另一份副本；随后读一次 `target()`、复制、对照声明校验，返回一个模块私有的包装 handle，包装的 `target()` 每次返回这个副本的新拷贝，`with_owner_scope` 对传入的属主再复制一次。之后五条攻击（直接注册、常量自报、自报值随调用变化、校验后改数组、工厂加宽声明）全部失败，目标实体 0 行，内核持有的属主不变（`evidence/d2/owner-pinning/01-five-attacks-after-pinning.txt`），`with_owner_scope` 的探针转绿（`04-owner-scope-probe.txt`）；完整门禁里失败的测试与切片四之前相同：native 838 / 840、单独运行的 js 测试阶段 805 / 807（比基线各多一个探针测试），失败的都是上面那个夹具的 2 个测试；这次的校验不含上一轮草稿里对外部过程共同拥有列的放宽，接口文件的变化只有两个注册入口的签名（`05-gate.txt`）。包装对 `id()` 与 `kind()` 照常转发：它们在调度器里只用于来源图的键、钩子回调的参数、错误信息与分派路径的选择，不参与任何写入的属主判定（`ComputationContext` 的各项校验只读 `active_owner`）。
- **F-11 迁移处理器与受管运行时经公开字段拿到的 `Controller`，在仓库内只被用于读与派发。** 处理器（测试中）用到 `get_global_value`、`now_ms`、`driver`；处理器的写入靠返回值，由引擎写进声明的目标。`ManagedRuntime` 自己对 `controller` 的使用除两个直写转发外都是读、派发、setup 与编解码（一次性检索，见 `evidence/d0/population/controller-field-uses.txt`）。
- **F-12 既有声明不能完整替代审计回调的同事务写。** `Transform` 的事件跟踪能按事件在同一事务派生行（既有测试 `src/insert_time_rsm_initial_state_test.mbt`、`src/computations/transform_contract_test.mbt`，在基线门禁中通过），但其回调签名只收到单个 `RecordMutationEvent`，没有任何声明能收到 `TransactionalAuditContext.deltas` 那份按事务合并的变更。负责人已定：仍关闭，缺口另立任务（P-3 补充结论）。
- **F-13 一次性原型包不使用任何将被关闭的符号。** `src/write_model_prototype/` 只在白盒测试里导入 `core` 与 `driver`，检索不到 `ERStorage::new`、`with_transaction`、`.storage`、`.driver()`、G1 方法名（见 `evidence/d0/population/prototype-package-uses.txt`）。
- **F-14 规模（近似，按接收者变量名分类，精确值以删除符号后编译器的报错为准）。** 测试中经 `Controller` 的七个直写方法约 2606 处、349 个测试块、113 个文件；经事务作用域的直写约 86 处、28 个测试块；经受管运行时约 25 处；`run_in_storage_transaction` 6 处；`Controller` 与事务作用域的原子写 8 处、2 个文件。内核非测试代码对 `Controller.storage` 的使用：`async_computations` 40 处、`migration` 106 处、`computations` 1 处；`.driver()` 21 处；跨包管道函数约 30 处。测试中 `.storage` 212 处、`ERStorage::new` 118 处。

## 2. 目标与完成定义

| Task 条目 | 怎样确立 |
|---|---|
| 核心目标 1 | 契约 1。G1 的 24 个方法从全部非内部 `.mbti` 中消失；G2 的 (a)(b) 两类符号的签名带内核能力参数；(d) 类按 D-05；人口文档中未归类成员为 0；验收者独立重新派生并逐项裁定；模块之外的对照攻击编译失败 |
| 核心目标 2 | 契约 2。H-1 至 H-4 共 42 格各有一个可复跑的测试与其在基线上的输出，结论与处置逐格写进台账 |
| 核心目标 3 | 契约 3。`bash scripts/ci.sh` 退出码 0；被改写的测试文件全部落在允许变更清单内；第二类逐个裁定；PR 指向 `main`、未合入 |
| REQ-01 | M-02 交付 `docs/write-surface-closure/population.md`；M-07 在最后一个提交上复核 |
| REQ-02、REQ-03 | M-01、M-03、M-04、M-05、M-06 的关闭步；每步门禁全绿即内核自身调用方成立 |
| REQ-04、REQ-05 | M-01 的前三步给出结论；处置在 M-01 第 4 步与 M-06 |
| REQ-06 | 取决于 H-3 的结论，见 R-03；复现则在 M-06 实现 P-7 的规则 |
| REQ-07 | 允许变更清单 `docs/write-surface-closure/test-changes.md`，由 M-01、M-03 至 M-06 的各步追加 |
| REQ-08、REQ-09、REQ-12 | M-07 |
| REQ-10 | 全程不改 `src/write_model_prototype/`；F-13 表明关闭不波及它 |
| REQ-11 | 每圈验收对本圈新增文本做一次性检索 |

**完成定义。** 三份契约全部通过，九条风险全部退休，七个里程碑全部 `已完成`。

## 3. 决定登记

- **D-01 可见性机制：内部包里的抽象能力类型。** 新增包 `src/internal/kernel`（包路径 `fluxionlab/axiom/internal/kernel`），内含一个抽象类型 `Cap` 和唯一的铸造函数 `Cap::mint()`。「模块之外不可调用」的含义定为：该符号有一个类型为 `@kernel.Cap` 的必需参数，或者它的接收者类型的值只能经这样的符号取得。理由：F-2、F-3 表明模块之外既不能导入该包也造不出值，F-5、F-6、F-7 表明它在真实树、两个后端和完整门禁上成立。实测的「模块之外」都是同一 workspace 里的另一个模块；经注册表依赖本模块的情形没有测（发布不在本任务范围），依据是该规则由构建系统按模块判定（F-2 的报错来自求解包关系的阶段）。证据：`evidence/d0/visibility/`、`evidence/d0/slice-gated-constructor/`。被否的替代：(i) 只从根门面撤掉重导出——F-1；(ii) 把句柄类型整个搬进内部包、依靠「未导入的包的类型不能调用方法」——这条规则会连带让 (c) 类钩子收到的句柄失效，超出负责人划的范围，而且该规则在模块内的表现立项时观察到不一致，不作为依据；(iii) 把四个包合并成一个包、用包内私有——改变项目画像的分层。若它错了：G2 的全部关闭要重做。此风险已在立项期退休（R-01）。
- **D-02 能力值不得外泄。** 任何非内部包的 `.mbti` 中不得出现：返回 `@kernel.Cap` 的函数；类型含 `@kernel.Cap` 的公开字段；函数类型的参数（回调）里出现它；`pub(open)` trait 的方法签名里出现它；对它的 `pub using`。理由与证据：F-4。若它错了：某个加闸符号对模块之外重新可调用，补一处即可，不牵连其它里程碑。
- **D-03 存储一侧（P-4 的 (a)）按「写方法不可调用」关闭。** `ERStorage` 的每个写方法增加一个 `@kernel.Cap` 参数。写方法的名单是 `storage` 包里经调用图到达契约 1 所列写汇点（`.execute(`，或发出 DML 的 `.query(`）的公开方法，由 M-02 第 1 步机械派生并整组登记，不逐个做语义裁定；立项按方法名初判约 43 个。P-4 (a) 点名的另外三个符号按 Task 做到模块之外不可调用：`Controller.storage` 改为私有字段并另设带能力参数的访问器，`Controller::driver()` 与 `@driver.with_transaction` 增加能力参数，`with_transaction` 同时撤出根门面。`ERStorage` 的两个构造函数、读方法与 `setup` 不加闸，根门面对 `ERStorage` 类型的重导出保留。理由：F-7——句柄经 (c) 类钩子本来就交到应用手里，关来源关不住写；写方法加闸之后，句柄只剩读与建表，从哪里拿到都无害，构造函数加闸不再增加保护。依据：P-4 补充结论三。被否的替代：只关构造函数与 `Controller.storage`——被 F-7 的攻击否定。若它错了（某个写方法没被派生出来）：该方法补一个参数；派生的精度是 R-05。`with_transaction` 加闸之后应用仍可在自带 driver 上自行开事务，按 P-4 补充结论一是已确认的残余（OOS-05）。
- **D-04 内核跨包管道（P-4 的 (b)）一律加能力参数，成员以 M-02 的归类为准。** 立项时已知的成员：`run_in_retryable_framework_transaction`、`propagate_mutations_in_tx`、`propagate_mutations_with_phase1_in_tx`、`claim_idempotency_in_tx`、`finish_idempotency_in_tx`、`notify_before_commit_in_tx`、`Scheduler` 的 `propagate*` 与 `initialize_all*`、`ComputationContext::new`、`ComputationContext::set_internal_state`。`ComputationContext` 的其余写方法逐个归类：方法体校验了所写对象是当前属主的目标的，归「由声明驱动的框架写」并保持公开，前提是属主只能来自 schema 声明（D-11）；写不出声明绑定的加闸。理由：P-4 补充结论二、五与 F-10。若它错了：个别方法改判，改动限于该方法的签名与调用点。
- **D-05 经公开字段带出的 `Controller`（P-4 的 (d)）按「带不出不透明写」关闭，字段保持公开。** `ManagedRuntime.controller` 与 `MigrationHandlerContext.controller` 不改可见性。关闭的含义是：G1 删除、D-03 与 D-04 落地之后，`Controller` 的公开方法里没有一个既不带能力参数、又能不经声明写基础事实；由 M-02 确立：`Controller` 的公开方法中到达写汇点的每一个都在人口文档里逐个归类，不到达写汇点的由汇点追踪排除。理由：`Controller::new` 本身公开，应用自己就持有 `Controller`，字段私有化不增加保护；F-11 表明这两个字段的正当用法是读与派发。依据：P-4 补充结论四。被否的替代：字段私有化并补转发方法。若它错了：改为私有化，影响 `src/facade.mbt` 与迁移引擎构造上下文的十余处。
- **D-06 G1 的删除清单。** `Controller` 的九个方法（`create_fact`、`create_facts_batch`、`update_fact`、`delete_fact`、`create_relation`、`update_relation`、`delete_relation`、`atomic_increment`、`atomic_compare_and_set`）；`BusinessTransactionScope` 的同名九个；`StorageTransactionScope` 的两个，连同该类型、`Controller::run_in_storage_transaction` 与根门面对它的重导出；`TransactionalAuditContext` 的两个；`ManagedRuntime` 的两个转发。`run_in_business_transaction` 与 `BusinessTransactionScope::dispatch` 及其读方法保留。`register_transactional_audit_callback` 保留，回调成为只读观察者。依据：P-2、P-3 及其补充结论。
- **D-07 测试支撑入口（P-5）。** 新增内部包 `src/internal/test_support`，内含抽象类型 `TestCap` 与 `TestCap::mint()`。`runtime` 包新增类型 `TestWriter`，只能经 `Controller` 上一个以 `@test_support.TestCap` 为参数的方法取得；它带七个方法，名字与参数同被删除的 `Controller` 直写方法，方法体由原方法原样搬入，不改逻辑。除 `runtime` 包为了写出签名而在主导入块导入 `internal/test_support` 之外，其它包只允许在 `for "test"` 或 `for "wbtest"` 导入块里导入它；这一条由对各 `moon.pkg` 的一次性检索核对。原子写两个方法不进入 `TestWriter`：F-9 表明它们在 `Controller` 上绕过守卫，搬进去等于保留一个已复现的缺陷；用到它们的测试按第二类逐个裁定（试裁见 `evidence/d0/c-class-trial/`）。`README.mbt.md` 的示例一律改为经交互派发。被否的替代：把实现搬进内部包——直写的实现依赖 `Controller` 的私有字段与十余个包内私有函数，搬出去就得把它们都变成公开符号。若它错了（搬移后某个测试必须改断言才能通过）：见 R-04。
- **D-08 模块之外的对照由验收者用一次性草稿模块完成，不入库。** 做法同 F-5：在临时目录建一个 workspace，成员是本分支的干净克隆与一个外部模块，外部模块里写组合攻击并 `moon check`。理由：P-8 把信任基限于 `.mbti`、编译器与已有门禁；一次性草稿模块用的正是编译器。不为此新增门禁脚本或仓库内的第二个模块。
- **D-09 登记去向与范围外事项（P-13）。** 缺陷与证伪进 `docs/escaped-defects/`；下列范围外事项记入评审账本（`out-of-scope`），M-07 汇总进 PR 描述：OOS-01 `dispatch_event_source` 不经准入；OOS-02 迁移处理器不透明；OOS-03 (c) 类扩展 trait 与回调参数里的事务连接（可执行原始 SQL）与可写上下文；F-7 的五处句柄在 D-03 之后只剩读与建表；OOS-04 「每事务一行汇总」的审计行没有声明式表达；OOS-05 应用自带 driver 上的原始 SQL；OOS-06 Pass 6 对级联删除、内联外键置空与尾部擦除的建模；OOS-07 项目画像写 7 个子包而树上另有原型包；OOS-08 `ActionWriteContext` 的原子写绕过守卫（F-9 已复现一格，按 P-9 台账记 `open`，修复归第 2 项）。
- **D-10 工作者的模型放置。** 任务文件把 G2 句柄外露的关闭放在 Claude Fable 5.2 high，理由是它依赖尚未验证的可见性机制。该机制已在立项期验证（R-01），F-6 表明改动是在编译与测试道护航下的机械改写（两条切片共 565 处调用点都由脚本完成），因此 M-03 与 M-04 各步改用 Claude Opus 5.5 high；升级规则不变。各步的放置见第 6 节。
- **D-11 计算的属主只能来自 schema 声明。** (i) 没有声明的注册入口 `Controller::register_computation` 与 `ComputationRegistry::register_handle` 增加能力参数（内核的异步计算引擎与测试继续使用）。(ii) 模块之外提供的 handle 只经 `ComputationRegistry::build_handle_from_binding` 进入调度器，它的属主在这里确定一次，此后不再向应用询问：该函数在调用工厂之前取定声明（绑定目标的副本、状态机 spec 的拥有属性表），交给工厂的是另一份副本；然后读一次工厂返回的 handle 的 `target()`，复制成内核自己持有的值，要求这个值落在声明之内——等于绑定的目标，或者（状态机）是同一记录上由绑定目标的属性与其 spec 声明的 `owned_properties`、`version_property` 组成的属性集的子集——否则报错，`Controller::setup` 与 `build_source_map` 因此失败关闭；通过后返回一个模块私有的包装 handle，调度器经它读到的 `target()` 永远是那个已校验的值。(iii) 属主值与用来校验它的声明值都不与模块之外共享可变状态：声明在调用工厂前复制，自报值在钉住时复制，包装的 `target()` 每次返回新拷贝，`ComputationContext::with_owner_scope` 对传入的属主复制后再存；因此传给钩子与应用 handle 的目标值被改动时，上下文里的属主不变。同类位置：`build_handle_from_binding` 的全部调用点是 `resolve_schema_handles` 里的三处（`src/runtime/protocol.mbt:1416`、`:1420`、`:1421`），四种工厂注册函数注册的工厂都只在它内部被调用；不经校验的构造函数是私有的；`ComputationRegistry::build_handle` 在非测试代码里没有调用方，M-02 归类时按无声明注册入口处理；另一条设定属主的路 `ComputationContext::new(..., active_owner?)` 已在 D-04 加闸，`with_owner_scope` 本来就是私有的。(ii)(iii) 是既有缺陷的修复，按缺陷协议登记并交 `red [test-failure]` 转 `green` 的证明，红测试至少包含契约 1 A 类第 (5) 段的后四条与 `with_owner_scope` 的探针。这里的「声明」指解析 handle 时内核从已编译的 schema 读到的值；`Schema::compile` 之后应用仍能改动自己传给 schema 的数组（实测见 `03-declared-target-widened-by-factory.txt` 末段），这是 schema 值的不可变性问题，记为范围外事项 OOS-09。内核自己的测试里靠自报更宽目标写未声明列的两个夹具（F-10）改为声明它们所写的列，按第二类逐个裁定。此后应用能装进来的每个 handle 都对应 schema 里一条计算绑定，它经 `*_owned_*` 方法能写的对象就是该绑定声明的目标，符合 P-1 的口径 (a)。理由与证据：F-10。依据：P-4 补充结论五。被否的替代：把 `ComputationContext` 的写方法全部加闸——会去掉已声明的自定义计算经上下文写其目标的能力；归 (c) 只登记——负责人已否。若它错了（还有别的途径让属主脱离声明，或还有别的自报值参与写入授权）：M-02 对 `Scheduler`、注册表与 `ComputationHandle` 各方法的返回值在调度器里的用途逐个归类时会列出，补闸该途径或把该值一并钉住。

## 4. 风险清单

| 编号 | 不确定的量 | 依赖它的决定 | 消除方式与分支 | 状态 |
|---|---|---|---|---|
| R-01 | 工具链是否有「对本模块其它包可见、对模块之外不可见」的机制，且在真实树、两个后端和完整门禁上成立 | D-01、D-03、D-04、D-07 | 立项期义务。玩具模块正反对照、真实树上的组合攻击与钩子攻击对照、两条全树切片的完整门禁（F-2 至 F-7） | 已退休 |
| R-02 | 现有声明能否替代审计回调的同事务写 | D-06 中审计两个方法的处置 | 立项期义务（P-3）。结论为不能完整替代，已交回负责人并得到「仍关闭、缺口另立任务」的决定（F-12） | 已退休 |
| R-03 | H-1 至 H-4 其余 36 格的结论 | D-07 中原子写不进入 `TestWriter`；REQ-06 是否适用 | M-01 第 1–3 步。分支：H-3 复现→M-06 按 P-7 (a) 实现并交红转绿证明；H-3 证伪→REQ-06 不适用，台账记 `refuted`。H-2、H-4 无论结论如何，所在写面都按 D-06 删除，复现的按 P-13 的形态留证；`ActionWriteContext` 上复现的格子按 P-9 记 `open` | 开放 |
| R-04 | `TestWriter` 搬移后，既有测试能否只替换调用、不改别处就通过 | D-07 | M-05 第 1 步在 `runtime` 包的测试上先跑通。分支：出现必须改别处的测试→该测试转入第二类逐个裁定；同一原因超过 5 个→提请复评 | 开放 |
| R-05 | 人口派生的精度：汇点追踪脚本不识别 `impl … with` 的方法边界，`.query(` 里的 DML 只粗查，经闭包传递的调用看不出 | 契约 1 的 B 类覆盖 | M-02 第 1 步。做法：汇点调用点以 `rg` 对汇点名的原始输出逐条归到所在函数并人工核对边界；另从八份 `.mbti` 反向列出签名里出现句柄类型的全部公开符号，两路对照。分支：两路不一致的成员补入人口并重跑 | 开放 |
| R-06 | 第二类测试的数量与单个裁定成本。立项按划分规则在基线上估得约 100 个单元（`Controller` 与受管运行时 55，事务作用域 27，审计回调 14，原子写 4），接收者按变量名近似；试裁了 5 组断言（`evidence/d0/c-class-trial/`），一个单元里常有多组需要裁定的断言 | 契约 3 的 C 类；M-05、M-06 的步数 | M-01 第 4 步交原子写两个文件的全部裁定作校准；M-05 与 M-06 的第 1 步由编译器报错取得精确人口并套用划分规则。分支：第二类单元数超过 150→提请复评修正 `C` | 开放 |
| R-07 | (b) 类加闸的调用点规模；`ComputationContext` 十七个写方法逐个归类的结果；D-11 的目标校验波及的既有夹具能否在不削弱断言的前提下改成如实声明（立项实测：两个夹具，一个补一行声明即通过，另一个还要改夹具，见 F-10） | D-04、D-11；M-04 的步数 | M-02 归类给出名单；M-04 第 1 步实测调用点。分支：归类为加闸的方法在内核之外的包的测试回调里被用作被测对象→转入第二类裁定；出现状态机之外的自报目标宽于绑定目标的情形→逐种写明它由哪条声明推出，写不出的按缺陷处理；出现 `target()` 之外的自报值参与写入授权→与属主同样钉住并补对照；第二个夹具改写后必须改断言才能通过→提请复评 | 开放 |
| R-08 | 根门面撤掉 `with_transaction`、`StorageTransactionScope` 的重导出、`Controller` 少了直写方法之后，`README.mbt.md` 的可执行示例与文档句子要改多少 | REQ-08；M-07 的步数 | M-07 第 1 步以编译器对 `README.mbt.md` 的报错与对文档的一次性检索取数 | 开放 |
| R-09 | 存储写方法加闸的调用点规模：立项测了约 43 个方法中的 2 个，共 447 处，几乎全在测试里；其余未测 | D-03；M-03 的步数 | M-03 第 1 步用 F-6 切片二的编译器驱动脚本实测。分支：反向还原后与基线不同的测试文件转入第二类；这类文件超过 10 个→提请复评 | 开放 |

## 5. 验收契约

### 契约 1：交互之外不再有内核提供的不透明基础事实写入口（核心目标 1）

- **人口的权威来源。** `moon info` 生成的八份非内部 `pkg.generated.mbti`（公开符号全集）与 `src/**` 中不以 `_test.mbt`、`_wbtest.mbt` 结尾的源码（调用关系）。写汇点为：`ERStorage` 的写方法（名单从 `src/storage/pkg.generated.mbti` 取并写进人口文档）、`src/runtime/row_insert.mbt` 的五个助手、`driver` 与 `storage` 两个包之外的 `.execute(`、含 DML 的 `.query(`。人口成员有两种行：从汇点调用点追到的公开符号；签名里交出句柄（`ERStorage`、事务连接、driver、可写上下文）的公开符号、公开字段与开放 trait 方法。
- **信任基。** `.mbti`、MoonBit 编译器、`scripts/ci.sh`。
- **未知即失败。** 汇点调用点没有落在任何一行的、成员没有归类的、归类理由写不出声明与写集来源的，都使契约失败。
- **残余容忍。** 0（P-8）。
- **B 类：覆盖与关闭形态。** (1) 汇点调用点的 `rg` 原始输出条数等于人口文档中登记的调用点条数。(2) 归为「本项关闭」且处置为删除或改为私有的成员（G1 的方法、`Controller.storage` 字段）在八份 `.mbti` 中检索不到。(3) 归为「本项关闭」的 G2 成员在 `.mbti` 中的签名含 `@kernel.Cap`，`TestWriter` 的取得方法含 `@test_support.TestCap`。(4) D-02 的五种泄漏形态在八份 `.mbti` 中检索为 0，对 `@test_support.TestCap` 与由它换来的 `TestWriter` 同样。(5) `git diff e225a67..HEAD -- 'src/**/pkg.generated.mbti' src/pkg.generated.mbti` 中新增的每一行 `pub` 都在人口文档里有一行说明。(6) 除 `runtime` 外没有包在主导入块导入 `internal/test_support`。
- **A 类：模块之外的对照。** 按 D-08，外部模块中的五段攻击全部失败，前四段是 `moon check` 失败且报错位置在攻击者的代码里：(1) F-5 的组合直写（自造句柄、自开 driver、`with_transaction`、`create_in_tx`）；(2) F-7 的钩子攻击（实现 `SetupAcceptanceHook` 取得句柄后调写方法），对 `ERStorage` 的每个写方法各写一个调用；(3) 经 `Controller` 的公开字段或方法取存储句柄、driver；(4) 调用任一 G1 方法；(5) F-10 的五条自选属主：直接注册的一条编译失败；经工厂、自报常量假目标的一条 `setup` 报错且目标实体 0 行；自报值随调用变化的一条（第一次报声明目标、之后报别的目标）写入被拒且目标实体 0 行；校验之后改动属性数组的一条（应用自己留着的数组，与包装的 `target()` 交出的数组）内核持有的属主不变；工厂加宽收到的声明目标再自报同样目标的一条校验报错。经 `ComputationContext::new` 自带属主的一条随 D-04 加闸，在 `moon check` 失败。同一外部模块中保留两个应当通过的对照：只经 `Controller::dispatch` 写入；钩子里用句柄做读取。
- **C 类：归类。** 固定人口为人口文档的全部行；全查（P-6）。裁定依据是 P-1 的口径 (a) 及 P-3、P-4 的补充结论：写集（哪些实体、哪些列、哪种变更）由 schema 声明静态确定的入口保留并写明声明与写集来源，取值可以来自调用方。工作者给出归类与理由；验收者从源码独立裁定，不看工作者的理由，再比对。不一致的成员按未知处理；发现一处裁定错误时对已锁定的成员就同一误区做定向扫查。裁定记录在 `docs/write-surface-closure/population.md` 与各圈的验收记录。
- **资格化方式。** B 类 (2)(3)：在基线上应报告失败（符号在、签名无能力参数），在 F-6 的两条切片上 `ERStorage::new`、`ERStorage::create`、`ERStorage::create_in_tx` 三行转为通过，已运行。B 类 (4)：玩具模块的 L1–L4 命中、L0 与 L5 不被利用，已运行。A 类：F-5 的一正三反、F-7 的一正一反与 F-10 的五条（每条都有修复前攻击成功、修复后失败的一对输出），已运行；F-7 的那次「正」是在「只关句柄来源」的形态上攻击成功，说明这组对照能发现关闭形态选错。C 类：试归类里同时有应判关闭的（第 1–4、12 行）与应判保留的（第 5–11 行），判据能把两者分开；其中第 8–11 行「保留」的理由在基线上不成立（F-10），要到 D-11 落地后才成立，M-02 归类这些行时须写明这一前提；独立性由验收者不读工作者理由保证。
- **一次真实切片上的运行。** 汇点追踪：248 个调用点、158 个所在函数，其中公开的 `runtime` 50、`async_computations` 9、`migration` 3、`storage` 12，机器时间不足 1 秒（`evidence/d0/population/sink-trace-output.txt`；精度缺口见 R-05）。试归类：16 个成员，五类都出现，未知 0，1 行标为待复核（`trial-classification.md`）。句柄来源检索：8 处（F-7）。关闭形态：两条切片上 3 个符号通过、其余按预期未通过。模块之外的对照：10 次运行（`real-tree-attack/01`–`06`，`evidence/d1/owner-binding/01`、`02` 各两段），其中攻击成功 4 次（都在相应关闭之前），被拒绝 6 次。
- **单位成本。** 试归类中计时的一批 5 个成员共 26 秒（主 agent，方法的文档注释直接写明了校验，属于容易的一类）。工作者与验收者的成本取上一个任务 `docs/axiom-honoured-declarations/retro.md` 终止总结的实测：工作者每步墙钟中位 29 分钟（18–62），验收每圈中位 13 分钟（6–21）。按每步 8–12 行估算，M-02 约 10 步。模块之外的对照一次约 15 秒（编译外部模块）。

### 契约 2：三处缺陷候选的每一格都有执行层面的结论（核心目标 2）

- **人口。** 42 格，固定如下，维度取自 Task 的候选表（持有者 × 操作 × 目标，另加方言）。H-1（原子写不过派生字段守卫）：持有者 {`Controller`、`BusinessTransactionScope`、`ActionWriteContext`} × 操作 {`atomic_increment`、`atomic_compare_and_set`} × 目标 {`AtomicTarget::RecordField` 指向声明拥有的列、`AtomicTarget::GlobalKey` 指向声明拥有的全局键}，SQLite，12 格；守卫是发 SQL 之前的内存检查，与方言无关，所以只跑 SQLite。H-2（原子写不发变更事件）：同样的持有者与操作 × 目标 {被一个下游计算读取的事实列、被一个下游计算读取且没有声明拥有者的全局键} × {SQLite、PostgreSQL}，24 格；目标取调用方本来可以写的对象，所以与 H-1 的目标不同。可观察量是下游计算在原子写之后是否更新；「应当更新」的依据是 `AGENTS.md` 核心契约第 5 条的单向数据流（基础事实的每次变更经事件驱动依赖它的计算）。H-3（事务内派发不读计划隔离级）：{SQLite、PostgreSQL}，2 格，可观察量是计划隔离级高于事务隔离级的交互在该事务内被派发时，实际所处的隔离级与是否报错。H-4（审计回调的写丢弃变更事件）：{`create_fact`、`create_facts_batch`} × {SQLite、PostgreSQL}，4 格。
- **信任基、未知、残余。** 同契约 1；没有执行结论的格子使契约失败；残余 0。
- **A 类命令与预期。** 每格一个不含应用代码的最小 schema 测试，断言写的是「按契约应有的行为」，在基线上运行：失败且失败在目标断言上即复现，通过即证伪；编译错误与夹具错误不算结论。PostgreSQL 的格子经 `@driver.with_isolated_pg_db` 运行。复现且所在写面保留的（预期只有 H-3 可能）：`bash scripts/escape-proof.sh <pkg> <修复前提交> <过滤器>` 给出 `red [test-failure]` 转 `green`。复现且写面被删除的：基线上的测试源码与输出存 `evidence/cycle-<c>/`，加该符号从 `.mbti` 消失的差异（P-13）。证伪的：台账 `refuted`，有长期价值的测试留在 `src/`。`ActionWriteContext` 上复现的：台账 `open`（P-9）。
- **资格化方式。** 每个探针测试自带对照，证明夹具里的声明确实生效：记录字段的格子在同一 schema 上经已知受守卫的路径（`create_fact` 写该列）得到拒绝；全局键的格子先读到声明算出的值。探针断言失败时打印实际结果。已在 F-9 的六格上运行。
- **一次真实切片上的运行。** H-1 的 6 格（记录字段目标：`Controller` × 2、`BusinessTransactionScope` × 2、`ActionWriteContext::atomic_increment`；全局键目标：`Controller::atomic_increment`）：6 格全部复现，通过 0，未知 0（`evidence/d0/probe-h1/`）。立项期的这 6 格由主 agent 在草稿克隆上运行，M-01 第 1 步由工作者按台账要求重新交付，不计入进度量。
- **单位成本。** 6 格首次编译加运行共 9.9 秒，即每格机器时间不到 2 秒。未实测的部分：PostgreSQL 上的格子与需要下游计算的 H-2、H-4 夹具，列入 R-03。

### 契约 3：全部改动通过门禁并以分支与 PR 交付，既有行为的覆盖没有因改写而丢失（核心目标 3）

- **A 类。** `bash scripts/ci.sh` 退出码 0；`moon info && moon fmt` 后工作树无差异；测试总数相对基线（82 / 839 / 806）的每一处减少都对应允许变更清单第二类里一条「随写面删除」的记录；PR 存在、指向 `main`、状态为未合入。
- **两类的划分。** 单元是测试文件里一个顶层 `test` 块或一个顶层函数；人口是基线上调用了任一被删除符号的全部单元，取自删除符号后编译器的报错位置。一个单元属于第二类，当且仅当下列任一条成立，否则属于第一类：(R1) 它的测试名、函数名或所在文件名含某个被删除方法的名字或下列词之一（不分大小写，空格、下划线、连字符等价）：`direct write`、`direct create`、`direct update`、`direct delete`、`insert path`、`batch create`、`storage transaction`、`audit callback`；(R2) 某个被删除符号的调用位于断言的实参里，或位于 `try`、`try?`、`try!` 表达式里，或后接 `catch` 分支且分支里有断言（测试直接观察它的返回值或错误）；后接 `catch` 而分支只把错误转抛的属于夹具，不因此归入第二类；(R3) 被删除的符号没有同名同参的测试支撑入口可换（`BusinessTransactionScope`、`StorageTransactionScope`、审计回调上下文上的全部写方法，以及四个原子写方法）。划分结果连同每个单元命中的条目写进 `test-changes.md`。验收者在第一类里发现以被关闭写面为被测对象而未被命中的单元时，按 P-6 处理：退回该单元，把它暴露的特征补进 R1 的词表或 R2 的形态，对全部第一类单元重新套用。
- **B 类：第一类，只替换数据进入方式的改写。** 人口：`git diff --name-only e225a67..HEAD -- '*_test.mbt' '*_wbtest.mbt' '*.mbt.md'` 的全部文件。判据：对 `HEAD` 上的文件执行反向替换并 `moon fmt` 之后，与基线 `e225a67` 的同名文件逐字节相同；文件里有第二类单元时，剩余的差异必须全部落在 `test-changes.md` 所列第二类单元的行范围内。反向替换是固定的记号改写，只把「取得测试支撑入口并调用同名方法」还原成「在 `Controller` 上调用该方法」、把加闸符号多出的能力实参删掉，由设计 D-03、D-04、D-07、D-11 所列符号机械导出；脚本存 `evidence/cycle-<c>/`，验收者核对其中没有这些记号之外的替换。新增的测试文件单列一节，写明它服务的台账条目或契约；三节之外的文件即失败。残余 0。
- **C 类：第二类，以被关闭写面为被测对象的改写。** 固定人口为上述划分出的全部第二类单元；全查（P-6）。裁定依据是基线 `e225a67` 上该单元的原文：原断言表达的行为在保留的入口下是否仍被断言，或该行为是否确已随写面删除。处置三选一并写明理由：迁到交互派发（断言保护的是应用仍然可达的行为；须指出迁入的测试，或已有的等价覆盖）；留在测试支撑入口（断言保护的是测试支撑入口必须保持的语义，即 P-5 的「与被删除的入口一致」）；随写面删除（断言保护的只是被删入口自身的接口形态）。工作者逐单元写明其中每一组涉及被删写面的断言、处置与理由；验收者对照基线原文独立裁定。记录在 `test-changes.md` 与验收记录。
- **资格化方式。** B 类判据的正反对照已运行（`evidence/d0/test-rewrite-rule/controls.txt`）：F-6 两条切片改过的 55 个测试文件，反向还原后与基线不同的 0 个；在其上改一处多行 `assert_eq` 续行里的期望值、改一处 `catch` 分支的匹配模式，各检出 1 个文件。这两种改动不含 `assert`、`inspect`、`fail(` 字样，按行内关键字检索的判据两次都漏检，所以不用。A 类是项目已有门禁。C 类的判据是「原断言表达的行为在保留入口下是否仍被断言」，立项试裁 5 组（见下）；独立性由验收者对照基线原文另行裁定保证。 划分规则的对照：独立评审举出的五处以直写为被测对象的测试全部被 R1 或 R2 命中，同时 339 个 `Controller` 与受管运行时的单元里有 284 个不被命中（`evidence/d1/class2-rule/derive-output.txt`）。
- **一次真实切片上的运行。** 完整门禁在基线上 158.65 秒、在两条全树切片上 162.93 秒与 153.96 秒，均退出码 0，测试数不变。B 类判据在两条切片的 55 个测试文件上运行：通过 55，失败 0，未知 0。C 类试裁：`Controller` 与 `BusinessTransactionScope` 原子写的 5 组断言，迁到保留入口 5，随写面删除 0，未知 0（`evidence/d0/c-class-trial/trial-adjudication.md`）。 划分规则在基线全树上运行（按接收者名近似）：`Controller` 的 323 个单元命中 52 个，受管运行时的 16 个单元命中 3 个；事务作用域 27 个单元、审计回调 14 个单元按 R3 全部属于第二类；未知 0。
- **单位成本。** 完整门禁约 160 秒；B 类判据（反向替换加 `moon fmt` 加比对）约 10 秒；加闸的调用点由脚本完成，切片一 118 处一次替换，切片二 447 处经 3 轮 `moon check`。C 类试裁 5 组共 56 秒（主 agent，只裁定、未改写、未运行）；工作者改写并运行、验收者对照基线复裁的成本取上一个任务的每步实测，余下的不确定量列在 R-06。

## 6. 圈计划

每个里程碑的验收命令都包含 `bash scripts/ci.sh` 与对本里程碑涉及的 `.mbti` 行的一次性检索；下表只列额外的。工作者模型一栏的依据是任务文件「模型放置」与 D-10。

| 里程碑 | 可观察的结果 | 覆盖 | 前置 | 额外的验收 | 退休 | 进度量 | 估算圈数 |
|---|---|---|---|---|---|---|---|
| M-01 竖切：探针与原子写面 | 42 格探针各有结论与台账条目；`Controller` 与 `BusinessTransactionScope` 上的四个原子写方法删除，用到它们的测试逐个裁定 | REQ-04、REQ-05；REQ-02、REQ-07 各一条竖切 | 无 | 契约 2 全部；契约 1 的 B (2) 对这四个符号；契约 3 的 C 类对这两个测试文件；A 类对照的第 (4) 段 | R-03 | `h-cells-open(down)`，初值 42 | 5 |
| M-02 人口与归类 | `population.md`：全部成员有归类，未知 0；`ERStorage` 的写方法作为机械派生的一组登记 | REQ-01 | M-01 | 契约 1 的 B (1) 与 C 类 | R-05 | `unclassified-rows(down)`，初值为第 1 步派生出的行数 | 10 |
| M-03 存储一侧 | `src/internal/kernel` 落地；M-02 派生出的 `ERStorage` 写方法全部带能力参数；`Controller.storage`、`Controller::driver()`、`with_transaction` 按 D-03 关闭 | REQ-02、REQ-03、REQ-07 第一类 | M-02 | 契约 1 的 B (3)(4)(5)；A 类对照的第 (1)(2)(3) 段；契约 3 的 B 类 | R-09 | `ungated-storage-symbols(down)`，初值为 M-02 派生出的写方法个数加 3 | 3 |
| M-04 跨包管道与属主绑定 | M-02 归为「内核跨包管道」的符号与 `ComputationContext::new` 全部带能力参数；计算的属主只能来自 schema 声明（D-11）；内核各包与测试相应改写 | REQ-02、REQ-03、REQ-07 | M-03 | 契约 1 的 B (3)(4)(5)；A 类对照的第 (5) 段；D-11 (ii) 的红转绿证明；契约 3 的 B 类 | R-07 | `ungated-plumbing(down)`，初值为 M-02 给出的名单长度加 2 | 4 |
| M-05 直写入口换成测试支撑入口 | `TestWriter` 落地；`Controller` 的七个直写方法与 `ManagedRuntime` 的两个转发删除；第一类单元改经 `TestWriter`，第二类单元逐个裁定 | REQ-02、REQ-07 | M-03 | 契约 3 的 B 类与 C 类；契约 1 的 B (2)(6) | R-04 | `direct-write-units(down)`，初值为第 1 步删除符号试编译时编译器报出的单元数 | 13 |
| M-06 作用域与审计回调的写面 | `BusinessTransactionScope` 的七个直写方法、`StorageTransactionScope` 及 `run_in_storage_transaction`、审计回调上下文的两个写方法删除；其单元全部按第二类逐个裁定；H-3 按结论处置 | REQ-02、REQ-05、REQ-06、REQ-07 第二类 | M-01、M-05 | 契约 3 的 C 类；契约 1 的 B (2)；H-3 复现时的红转绿证明 | R-06 | `class2-units-open(down)`，初值为第 1 步由编译器报错取得的单元数 | 8 |
| M-07 文档、终验与 PR | `README.mbt.md` 与各文档同步；人口在最后一个提交上复核；PR 开出并含迁移对照、OOS 汇总与台账索引 | REQ-08、REQ-09、REQ-11、REQ-12；三份契约的终验 | 全部 | 三份契约全部命令；A 类对照的四段 | R-08 | `open-reqs(down)`，初值 4 | 3 |

**M-01 为什么是竖切。** 它在一个写面（两个持有者上的原子写）上走完三份契约各自最没把握的一段：探针给出执行结论并入台账（契约 2），生产符号删除并在 `.mbti` 上核对（契约 1），以它为被测对象的测试逐个裁定后通过完整门禁（契约 3 的 C 类）。能力参数机制不在 M-01 里再走一遍，因为它已在立项期的两条全树切片上通过完整门禁（F-6）。

**量反映不了的完成条件。** M-01：四个原子写方法的删除与其测试的裁定（第 4 步不改变进度量）。M-03：`with_transaction` 撤出根门面。M-04：D-11 (ii) 的台账条目。M-05：`moon.pkg` 导入位置的核对；七个方法与两个转发的删除。M-06：H-3 的处置。M-07：PR 的状态与描述内容。

**初始的步划分。** 探针步与归类步是逐项裁定步，按「首步 4–6 条校准，之后每步 8–12 条」划分；其余是门禁主导步，按可独立验证的竖切划分。

- M-01：(1) H-3 与 H-4 的 6 格探针与台账，兼作探针写法与台账格式的校准；(2) H-1 的 12 格；(3) H-2 的 12 个探针，各在两个方言上运行，共 24 格；(4) 删除四个原子写方法，受影响的两个测试文件按第二类裁定。全部 Opus 5.5 high。
- M-02：(1) 派生全部人口行并归类其中 4–6 行校准口径；(2) 起每步 8–12 行，按组推进：G1、句柄外露、`ComputationContext` 的写方法、`Controller` 与 `runtime` 其余到达写汇点的公开符号、`async_computations` 与 `migration`、开放 trait 与回调。全部 Opus 5.5 high。本里程碑各步不改可执行代码，验收不建干净环境。
- M-03：(1) `src/internal/kernel` 与 `ERStorage` 写方法加闸，调用点用编译器驱动的脚本改写；(2) `Controller.storage`、`Controller::driver()`、`with_transaction` 与根门面。Opus 5.5 high。
- M-04：(1) 六个管道函数与 `Scheduler` 的方法；(2) `ComputationContext::new` 与归为加闸的写方法；(3) D-11：两个无声明注册入口加闸，属主的校验与钉住先交红测试（契约 1 A 类第 (5) 段的后四条，加 `with_owner_scope` 的探针）再修，两个受波及的夹具按第二类裁定。Opus 5.5 high。
- M-05：(1) `src/internal/test_support` 与 `TestWriter`，旧方法暂留；由编译器报错取得全部单元并套用划分规则，把划分结果写进 `test-changes.md`；改写 `src/runtime` 的第一类单元，Opus 5.5 high；(2) `src/computations` 的第一类单元；(3) `src/async_computations` 与 `src/migration` 的第一类单元；(4) 根包的第一类单元与 `README.mbt.md`；(2)–(4) Opus 5.5 medium；(5) 第二类单元的首批 4–6 个，校准裁定口径；(6)–(10) 其余第二类单元，每步 8–12 个；(5)–(10) Opus 5.5 high；(11) 删除七个方法与两个转发，由编译器确认无剩余调用，Opus 5.5 high。
- M-06：(1) `StorageTransactionScope` 与 `run_in_storage_transaction` 的单元（估 6 个），兼作校准；(2)–(3) 审计回调上下文的两个写方法及其单元（估 14 个，每步一个方法、约 7 个单元）；(4)–(6) `BusinessTransactionScope` 的七个直写方法，每步 8–12 个单元；(7) H-3 的处置。全部 Opus 5.5 high。
- M-07：(1) 文档同步与 `README.mbt.md`；(2) 终验、迁移对照与 PR。Opus 5.5 medium。

## 7. 估算与硬预算

- **`C` = 46 圈。** 各里程碑的步数加约两成返工：5 + 10 + 3 + 4 + 13 + 8 + 3。假设：工作者每步墙钟中位 29 分钟、验收每圈中位 13 分钟（上一个任务的实测），完整门禁 160 秒（本任务实测）；M-02 的行数约 100（立项估算，M-02 第 1 步实测后修正）；第二类单元约 100 个（R-06）。下一次核对点：M-01 第 1 步验收通过时核对每步墙钟，M-02 第 1 步核对行数，M-05 第 1 步核对单元数与第二类单元数。
- **硬预算。** 外部付费 USD 0（P-11），已用 0。不设验收圈数硬上限（P-6）。
