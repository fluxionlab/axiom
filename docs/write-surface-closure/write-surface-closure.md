```text
status: 已完成
design-round: 3/3
cycle: 56/59
current-milestone: M-07
milestones: 7/7
risks: 11/11
progress: unadjudicated-m04-rows(down): 42, 36, 24, 0 || 4, 0 || 367, 368, 341, 328, 368, 362, 311, 299, 299, 299 || 3, 3, 2, 0 || 51, 7, 3, 0, 0 || 35, 29 || 36, 13, 0 || 17, 5, 3, 3 || 339, 6, 0 || 3, 1, 1, 1, 1, 1, 1, 1, 0, 0, 0 || 353, 348, 0, 0
reentries: 0
next-step: 无。PR 34 等负责人审阅；后续各项见 PR 正文「范围之外的事项」
```

# 关闭交互之外的不透明写面：设计

任务文件：`docs/write-surface-closure/write-surface-closure-task.md`。本文只陈述当前结论；过程在 `retro.md`，实验输出在 `evidence/`。下文的 P-n 指任务文件「价值判断」一节的条目，含 2026-12-20 的七条立项期补充结论。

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
- **F-10 `ComputationContext` 的写方法校验的属主来自 handle 自报，基线上应用可以自选。** `*_owned_*` 与 `set_owned_global_value` 在方法体开头校验所写对象是当前属主的目标，`set_internal_state` 只校验键的前缀（`evidence/d0/population/trial-classification.md` 第 8–13 行）。这里的「所写对象」只指方法直接点名的记录，存储层另外写的对象见 F-17。`ensure_group_host_by_key` 不在此列（复评 c16 按 N-21 更正）：它只要求属主是宿主实体上的某个属性，键列与取值都由调用方给出（`src/runtime/protocol.mbt:767`–`:806`），见 F-17 的 E1、E4。`advance_external_process_fence` 不校验属主：它校验上下文的 `allow_external_process_fence` 标志，再按控制器 schema 查进程名，写该进程声明的宿主实体（`src/runtime/protocol.mbt:929` 起；复评 c6 按 N-10 更正）。属主取自计算 handle 的 `target()`（`src/runtime/scheduler.mbt:1716`、`:1956`、`:2077`）。基线上有两条路让模块之外的 handle 自报任意目标并借此写入一个没有任何声明的事实实体，都已实测成功：经 `Controller::register_computation` 直接注册（`evidence/d0/review-d0/owner-self-selection-outside-module.txt`）；经工厂为一条已声明的自定义计算构造、却自报另一个目标（`evidence/d1/owner-binding/01-before-fix.txt`）。切片三——两个无声明注册入口加能力参数、`build_handle_from_binding` 在 handle 自报目标超出绑定声明时报错——之后，前一条编译失败，后一条 `setup` 报错且该实体 0 行；86 处调用点由脚本改完（`evidence/d1/owner-binding/02-after-fix.txt`）。这条校验同时查出内核自己的测试里有两个夹具在做同一件事：测试自定义的状态机 handle 绑定在单个状态属性上，却自报并写入另外三到四个没有任何声明的列。按「自报目标必须等于绑定目标」校验时 5 个测试失败（`03-exact-equality-gate.txt`）；把校验放宽到「状态机可以自报其 spec 声明的 `owned_properties`」并给其中一个夹具补上一行 `owned_properties` 声明之后，native 的 839 个测试通过 837 个，剩下 2 个都属于另一个夹具（`04-declared-footprint-gate.txt`）。另一个夹具补上声明后被派生字段守卫拒绝（夹具里还有别的写者写同一批列），要改夹具才能通过。只在构造时校验一次还不够：调度器在初始化与增量传播时重新向 handle 询问 `target()` 来定属主（`src/runtime/scheduler.mbt:1716`、`:1956`、`:2077`），一个第一次报声明目标、之后报别的目标的 handle 通过了校验并写入了未声明的实体（`evidence/d1/review-d1/owner-target-shift-outside-module.txt`）；即使把读到的值存下来，`Properties` 目标里的属性数组仍与应用共享，应用在校验之后往数组里加一个列，内核存下的属主就跟着变（`evidence/d2/owner-pinning/02-shared-array-before-copy.txt`）。同一根因还有两处：`build_handle_from_binding` 把用来比对的那份声明目标原样交给应用的工厂，工厂往它的属性数组里加一个列再返回自报同样加宽目标的 handle，校验放行，钉住的就是加宽后的属主（`03-declared-target-widened-by-factory.txt`）；调度器在传播时把交给 `with_owner_scope` 的同一个目标值又传给钩子（`src/runtime/scheduler.mbt` 的 `on_async_scheduled`、`on_sync_output_produced` 调用处），钩子改动它，上下文里的属主跟着变（`04-owner-scope-probe.txt` 的红）。切片四把属主改成内核自己持有的副本：`build_handle_from_binding` 在调用工厂之前先取定声明（目标的副本与状态机的拥有属性表），工厂拿到另一份副本；随后读一次 `target()`、复制、对照声明校验，返回一个模块私有的包装 handle，包装的 `target()` 每次返回这个副本的新拷贝，`with_owner_scope` 对传入的属主再复制一次。之后五条攻击（直接注册、常量自报、自报值随调用变化、校验后改数组、工厂加宽声明）全部失败，目标实体 0 行，内核持有的属主不变（`evidence/d2/owner-pinning/01-five-attacks-after-pinning.txt`），`with_owner_scope` 的探针转绿（`04-owner-scope-probe.txt`）；完整门禁里失败的测试与切片四之前相同：native 838 / 840、单独运行的 js 测试阶段 805 / 807（比基线各多一个探针测试），失败的都是上面那个夹具的 2 个测试；这次的校验不含上一轮草稿里对外部过程共同拥有列的放宽，接口文件的变化只有两个注册入口的签名（`05-gate.txt`）。包装把 `id()` 也在首次读取时钉住（异步引擎的钩子按它选任务表），`kind()` 照常转发，它只决定分派路径。
- **F-15 异步计算引擎是另一条让模块之外自选目标的路，基线与切片四上都成立。** 第三次立项评审实测：`AsyncComputationDef::new` 的目标由调用方给，`AsyncComputationEngine::register`、`attach` 把它注册进调度器（`attach` 在内核内部调用加闸的注册入口），一个没有任何计算绑定的事实实体被写入，经上下文写方法与经 `SyncEntityRecords` 结果各 1 行（`evidence/d2/review-d2/async-engine-self-chosen-target.txt`）。同一条路的第二个落点：`handle_async_return` 以定义自带的目标作上下文属主，一个从未挂接的引擎拿着同名定义去应用另一个引擎的任务结果，同样写入 1 行（`evidence/d3/05-async-return-before-fix.txt`）。内核门面不挂这个引擎；运行时原先从不把异步定义与 schema 对照；带上这条对照后既有异步测试全部通过，没有测试需要补声明。切片五让引擎把定义交给一个按 schema 对照的注册入口，并在 `handle_async_return` 里再对照一次：两条攻击都失败、目标实体 0 行（`evidence/d3/04-eight-attacks-after-fix.txt`、`06-gate.txt`）。谁能把 handle 放进调度器、内核在哪里代调用方铸造能力、内核在哪里给上下文定属主，三份清单由检索派生（`evidence/d3/01-handle-sources.txt`、`02-mint-sites.txt`、`03-owner-sites.txt`）：调度器的 handle 只有三个来源；铸造点在切片四的树上 8 处、其中 1 处（引擎的 `attach`）把调用方选的对象转交给加闸符号，切片五之后 7 处、0 处；定属主的位置除调度器外有引擎 1 处与迁移 3 处，迁移的 3 处取自已解析的 handle。
- **F-16 计算的输出通道能越出声明目标。** 调度器应用 `RecordPatch` 时豁免硬删除属性 `_isDeleted_`：一个声明在单个属性上的自定义计算返回只含它的补丁，宿主事实行被硬删除（`evidence/d2/review-d2/hard-deletion-through-record-patch.txt`）。去掉豁免后该攻击被拒，全树只有 1 个测试受影响，它测的正是这项豁免，让它的 handle 把 `_isDeleted_` 列进目标后通过；实体声明了 `_isDeleted_` 属性时，绑定把它列进目标属性能通过 `Schema::compile`，所以「声明了才能硬删除」有合法写法（`evidence/d3/04-eight-attacks-after-fix.txt` 末段、`06-gate.txt`）。事件通道（`ComputationOutput::Mutations` 与异步结果的 `SyncMutations`、`Mutations`）把 handle 给的事件不经核对推入传播；试过「事件的记录必须是目标的记录」这条规则，36 个测试失败，内建计算本来就合法地报告别的记录上的事件，这条规则不对（`evidence/d3/07-mutations-record-rule-rejected.txt`）。异步结果的 `EntityRecords`、`RelationLinks` 经 `create_owned_*`、`delete_owned_*` 写入且只接受实体、关系目标（`src/async_computations/handle.mbt:126–200`），受属主校验约束。
- **F-17 计算上下文的写方法实际写入的对象，宽于守卫所指的属主目标（复评 c16 实测）。** 运行在 `8406973` 的克隆上，SQLite，原生目标。D-03、D-04、D-11、D-12、D-13 都还没有落地（`evidence/cycle-17/review-c16/verification.md` 第 2–4 节）。
  - **E1。** 一条 `Custom` 绑定声明在普通事实实体的单个属性上，没有 `auto_create_host`。它的处理函数调用 `ensure_group_host_by_key`，在该实体里新建了一行，非键列也由它任选。同一处理函数调用 `create_owned_entity` 则被拒绝。
  - **E4。** 声明的绑定同样没有 `auto_create_host`。应用的工厂用公开的 `build_computation_handle_from_binding` 和一条自己编造的绑定（`Count`、`KeyEquiJoin`、`auto_create_host=true`、目标与声明相同）造出内建 handle，宿主实体被建出 1 行。去掉编造绑定里的 `auto_create_host` 是 0 行。
    - 这一行的建立由 handle 自带的参数授权，不由 schema 授权。D-11 只校验 `target()`，落地之后这条路仍通。只给 `ensure_group_host_by_key` 加闸也不够，因为调用它的是模块内的内建 handle。以上两句是读码推断，未执行。
  - **E2。** 计算拥有的派生实体可以做 reliance 的源端。`delete_owned_entity` 删掉它的行，同时删掉依赖它的普通事实实体的行与连接，并把引用它的普通事实实体上的内联外键置空。被波及的对象由 schema 的关系声明（reliance、基数与布局）确定。
  - **E3。** 实体属主经 `create_owned_entity` 的补丁写外键属性，就建出了外键放在该实体上的关系的连接。被写的关系既可以是没有任何绑定的关系，也可以是另一条计算的声明目标。
    - 让三个实体写方法拒绝内联外键属性之后，原生全量 840 个既有测试全部通过，被拒的只有这两次写（`inline-fk-rejection-full-native.txt`）。
    - 只执行了 `create_owned_entity`。`update_owned_entity`、`upsert_owned_entity_by_key` 与 `SyncEntityRecords` 同样可写，是读码推断，未执行：三者都把补丁或记录原样交给存储层，存储层按 `fk_property` 识别内联外键（`src/storage/filtered_views.mbt:1962` 起）。
- **F-18 替计算写入的路径，在现有属主检查处停下之后，还有 9 个写声明不经任何属主检查（复评 c20 实测，`evidence/cycle-21/review-c20/p1-backtest-output.txt`）。**
  - **做法。** 用 `p1_backtest.py`，在 M-02 已派生的调用边（`evidence/cycle-6/derive/all-edges2.tsv`）上求可达：
    - 入口 43 个：42 个内建计算 handle 实现，加调度器的 `apply_computation_output`。handle 返回的输出不经调用边，由后者应用。
    - 沿调用边向下；遇到方法体调用了现有 5 个属主检查之一的声明，就停在那里，记为「停止点」。
    - 到达而又含写汇点、却不是停止点的声明，逐个报出。
  - **结果。** 可达 118 个声明；停止点 12 个，是带属主检查的 `ComputationContext` 写方法；报出 9 个：
    - 4 个内部状态方法；
    - `ensure_group_host_by_key` 与它调用的助手 `ensure_entity_row_by_key_in_tx`（E1、E4 的位置）；
    - 调度器的 `apply_computation_output`、`apply_record_patch_in_tx`、`hard_delete_host_in_tx`（F-16 的位置）。
  - **已知缺陷的落点。** E3 在停止点 `create_owned_entity` 里：检查存在，但不看补丁里的内联外键列。
  - **入口之外的路径。** 外部过程引擎经 `advance_external_process_fence` 写；异步引擎应用结果、迁移给上下文定属主的位置（3.3 的 SC-006–SC-009）也不在这次的入口里。M-02 第 8 步补进入口后重跑。
  - **不加停止规则时**，从 handle 实现可达的含写汇点的声明是 21 个：17 个 `ComputationContext` 写方法与 4 个 `row_insert.mbt` 助手（`reach-output.txt`）。各写声明调用了哪些检查，见 `guard-calls.txt`。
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
| REQ-01 | M-02 交付 `docs/write-surface-closure/population.md` 的人口与处置清单；每个尚未锁定、或依据带前提的行，在处置清单写明的裁定步里裁定一次（M-03、M-04、M-06 末，或 M-07 第 (3)–(5) 步），裁定时它的前提已在该提交上成立；M-07 在最后一个提交上重新派生人口并复核（复评 c20，契约 1 C 类「裁定时点」） |
| REQ-02、REQ-03 | M-01、M-03、M-04、M-05、M-06 的关闭步；每步门禁全绿即内核自身调用方成立 |
| REQ-04、REQ-05 | M-01 的前三步给出结论；处置在 M-01 第 4 步与 M-06 |
| REQ-06 | 取决于 H-3 的结论，见 R-03；复现则在 M-06 实现 P-7 的规则 |
| REQ-07 | 允许变更清单 `docs/write-surface-closure/test-changes.md`，由 M-01、M-03 至 M-06 的各步追加 |
| REQ-08、REQ-09、REQ-12 | M-07 |
| REQ-10 | 全程不改 `src/write_model_prototype/`；F-13 表明关闭不波及它 |
| REQ-11 | 每圈验收对本圈新增文本做一次性检索 |

**完成定义。** 三份契约全部通过，全部风险退休，七个里程碑全部 `已完成`。

## 3. 决定登记

- **D-01 可见性机制：内部包里的抽象能力类型。** 新增包 `src/internal/kernel`（包路径 `fluxionlab/axiom/internal/kernel`），内含一个抽象类型 `Cap` 和唯一的铸造函数 `Cap::mint()`。「模块之外不可调用」的含义定为：该符号有一个类型为 `@kernel.Cap` 的必需参数，或者它的接收者类型的值只能经这样的符号取得。理由：F-2、F-3 表明模块之外既不能导入该包也造不出值，F-5、F-6、F-7 表明它在真实树、两个后端和完整门禁上成立。实测的「模块之外」都是同一 workspace 里的另一个模块；经注册表依赖本模块的情形没有测（发布不在本任务范围），依据是该规则由构建系统按模块判定（F-2 的报错来自求解包关系的阶段）。证据：`evidence/d0/visibility/`、`evidence/d0/slice-gated-constructor/`。被否的替代：(i) 只从根门面撤掉重导出——F-1；(ii) 把句柄类型整个搬进内部包、依靠「未导入的包的类型不能调用方法」——这条规则会连带让 (c) 类钩子收到的句柄失效，超出负责人划的范围，而且该规则在模块内的表现立项时观察到不一致，不作为依据；(iii) 把四个包合并成一个包、用包内私有——改变项目画像的分层。若它错了：G2 的全部关闭要重做。此风险已在立项期退休（R-01）。
- **D-02 能力值不得外泄。** 任何非内部包的 `.mbti` 中不得出现：返回 `@kernel.Cap` 的函数；类型含 `@kernel.Cap` 的公开字段；函数类型的参数（回调）里出现它；`pub(open)` trait 的方法签名里出现它；对它的 `pub using`。理由与证据：F-4。若它错了：某个加闸符号对模块之外重新可调用，补一处即可，不牵连其它里程碑。
- **D-03 存储一侧（P-4 的 (a)）按「写方法不可调用」关闭。** `ERStorage` 的每个写方法增加一个 `@kernel.Cap` 参数。写方法的名单是 `storage` 包里经调用图到达契约 1 所列写汇点（`.execute(`，或发出 DML 的 `.query(`）的公开方法，由 M-02 第 1 步机械派生并整组登记，不逐个做语义裁定；立项按方法名初判约 43 个。P-4 (a) 点名的另外三个符号按 Task 做到模块之外不可调用：`Controller.storage` 改为私有字段并另设带能力参数的访问器，`Controller::driver()` 与 `@driver.with_transaction` 增加能力参数，`with_transaction` 同时撤出根门面。`ERStorage` 的两个构造函数、读方法与 `setup` 不加闸，根门面对 `ERStorage` 类型的重导出保留。理由：F-7——句柄经 (c) 类钩子本来就交到应用手里，关来源关不住写；写方法加闸之后，经句柄的方法只能读与建表，构造函数加闸不再增加保护。句柄交出的可变值要另外关（M-07 改写原句「从哪里拿到都无害」）：`table_map` 已收回，应用得不到内核正在用的映射（N-235 (3)）；`schema` 仍是内核在用的那一份，改它能改变内核写什么，归 OOS-09。依据：P-4 补充结论三。被否的替代：只关构造函数与 `Controller.storage`——被 F-7 的攻击否定。若它错了（某个写方法没被派生出来）：该方法补一个参数；派生的精度是 R-05。`with_transaction` 加闸之后应用仍可在自带 driver 上自行开事务，按 P-4 补充结论一是已确认的残余（OOS-05）。
- **D-04 内核跨包管道（P-4 的 (b)）一律加能力参数，成员以 M-02 的归类为准。** 立项时已知的成员：`run_in_retryable_framework_transaction`、`propagate_mutations_in_tx`、`propagate_mutations_with_phase1_in_tx`、`claim_idempotency_in_tx`、`finish_idempotency_in_tx`、`notify_before_commit_in_tx`、`Scheduler` 的 `propagate*` 与 `initialize_all*`、`ComputationContext::new`、`ComputationContext::set_internal_state`。（`initialize_all_with_async_hooks` 与 `propagate_with_async_hooks` 只有本包调用，在 M-04 改为包内私有，比加闸更严，账本 N-253 (2)。）`ComputationContext` 的其余写方法逐个归类：方法体校验了所写对象是当前属主的目标的，归「由声明驱动的框架写」并保持公开，前提是属主只能来自 schema 声明：`population.md` 3.3 所列的每个定属主位置，以及向这些位置提供 handle 或属主的每条公开路径，都已加闸或钉住。本提交上已知的有：`ComputationContext::new(..., active_owner~)`（人口行 SC-010）与自建 `Scheduler` 运行调用方给的 handle（`Scheduler::new*` 与四个运行方法）由本条加闸；工厂一路与按声明注册一路由 D-11、D-12 钉住。完整的路径集合由 M-02 从 3.3 用命令派生、按行号引用，不以本句的列举为准；任何一条不成立，保留不成立。写不出声明绑定的加闸。

  **「所写对象」与写集（复评 c16，F-17）。** 上一句的「所写对象」指方法直接点名的记录。存储层因这次写另外改动的对象，按谁选定分两种：
  - **生命周期后果。** 对象与变更种类由 schema 声明确定，调用方只选根记录。例子：删除根行时的 reliance 级联、连接删除、引用方内联外键置空（E2）；根行自身外键列上存放的连接随行删除，即外键放在本实体上、被引用一端存活的关系的连接（复评 c18 执行，`evidence/cycle-19/review-c18/probes-output-native.txt`）。这种对象属于该行的写集，依据须写出（可按种类引用写集表），并写明决定它的声明；它不改变归类，按 P-1 口径 (a) 成立。编译器不对它建模，是 OOS-06。
  - **对象按声明的种类计，不按语句计**（复评 c18）。一个物理行里存放了哪些声明对象，插入、改写或删除这一行就写了这些对象：实体行存放本实体的一条记录与外键放在本实体上的各关系的连接，连接表的行存放一条连接。写集是这些对象，加上内核为这次写另发语句写的对象，加上不发 SQL 的副作用（大对象载荷、id 序列）。数据库自身不另外写：DDL 的外键约束不带 `ON DELETE` / `ON UPDATE` 动作，也没有触发器。
  - **调用方选定的值落在属主目标之外。** 例子：经实体补丁写别的关系的外键（E3），按调用方给的键列在宿主实体里建行（E1、E4）。这种对象不因 schema 里有相应的列就算声明了。它是缺陷，按 D-11 (iv)、D-13 (iv) 处置；修复落地之前，相关行的保留以修复为前提。

  理由：P-4 补充结论二、五与 F-10。若它错了：个别方法改判，改动限于该方法的签名与调用点。
- **D-05 经公开字段带出的 `Controller`（P-4 的 (d)）按「带不出不透明写」关闭，字段保持公开。** `ManagedRuntime.controller` 与 `MigrationHandlerContext.controller` 不改可见性。关闭的含义是：G1 删除、D-03 与 D-04 落地之后，`Controller` 的公开方法里没有一个既不带能力参数、又能不经声明写基础事实；由 M-02 确立：`Controller` 的公开方法中到达写汇点的每一个都在人口文档里逐个归类，不到达写汇点的由汇点追踪排除。理由：`Controller::new` 本身公开，应用自己就持有 `Controller`，字段私有化不增加保护；F-11 表明这两个字段的正当用法是读与派发。依据：P-4 补充结论四。被否的替代：字段私有化并补转发方法。若它错了：改为私有化，影响 `src/facade.mbt` 与迁移引擎构造上下文的十余处。
- **D-06 G1 的删除清单。** `Controller` 的九个方法（`create_fact`、`create_facts_batch`、`update_fact`、`delete_fact`、`create_relation`、`update_relation`、`delete_relation`、`atomic_increment`、`atomic_compare_and_set`）；`BusinessTransactionScope` 的同名九个；`StorageTransactionScope` 的两个，连同该类型、`Controller::run_in_storage_transaction` 与根门面对它的重导出；`TransactionalAuditContext` 的两个；`ManagedRuntime` 的两个转发。`run_in_business_transaction` 与 `BusinessTransactionScope::dispatch` 及其读方法保留。`register_transactional_audit_callback` 保留，回调成为只读观察者。依据：P-2、P-3 及其补充结论。
- **D-07 测试支撑入口（P-5）。** 新增内部包 `src/internal/test_support`，内含抽象类型 `TestCap` 与 `TestCap::mint()`。`runtime` 包新增类型 `TestWriter`，只能经 `Controller` 上一个以 `@test_support.TestCap` 为参数的方法取得；它带七个方法，名字与参数同被删除的 `Controller` 直写方法，方法体由原方法原样搬入，不改逻辑。除 `runtime` 包为了写出签名而在主导入块导入 `internal/test_support` 之外，其它包只允许在 `for "test"` 或 `for "wbtest"` 导入块里导入它；这一条由对各 `moon.pkg` 的一次性检索核对。原子写两个方法不进入 `TestWriter`：F-9 表明它们在 `Controller` 上绕过守卫，搬进去等于保留一个已复现的缺陷；用到它们的测试按第二类逐个裁定（试裁见 `evidence/d0/c-class-trial/`）。`README.mbt.md` 的示例一律改为经交互派发。被否的替代：把实现搬进内部包——直写的实现依赖 `Controller` 的私有字段与十余个包内私有函数，搬出去就得把它们都变成公开符号。若它错了（搬移后某个测试必须改断言才能通过）：见 R-04。
- **D-08 模块之外的对照由验收者用一次性草稿模块完成，不入库。** 做法同 F-5：在临时目录建一个 workspace，成员是本分支的干净克隆与一个外部模块，外部模块里写组合攻击并 `moon check`。理由：P-8 把信任基限于 `.mbti`、编译器与已有门禁；一次性草稿模块用的正是编译器。不为此新增门禁脚本或仓库内的第二个模块。
- **D-09 登记去向与范围外事项（P-13）。** 缺陷与证伪进 `docs/escaped-defects/`；下列范围外事项记入评审账本（`out-of-scope`），M-07 汇总进 PR 描述：OOS-01 `dispatch_event_source` 不经准入；OOS-02 迁移处理器不透明；OOS-03 (c) 类扩展 trait 与回调参数里的事务连接（可执行原始 SQL）与可写上下文；F-7 的五处句柄在 D-03 之后只剩读与建表；OOS-04 「每事务一行汇总」的审计行没有声明式表达；OOS-05 应用自带 driver 上的原始 SQL；OOS-06 Pass 6 对级联删除、内联外键置空与尾部擦除的建模；OOS-07 项目画像写 7 个子包而树上另有原型包；OOS-08 `ActionWriteContext` 的原子写绕过守卫（F-9 已复现一格，按 P-9 台账记 `open`，修复归第 2 项）。
- **D-10 工作者的模型放置。** 任务文件把 G2 句柄外露的关闭放在 Claude Fable 5.2 high，理由是它依赖尚未验证的可见性机制。该机制已在立项期验证（R-01），F-6 表明改动是在编译与测试道护航下的机械改写（两条切片共 565 处调用点都由脚本完成），因此 M-03 与 M-04 各步改用 Claude Opus 5.5 high；升级规则不变。各步的放置见第 6 节。
- **D-11 计算的属主只能来自 schema 声明。** (i) 没有声明的注册入口 `Controller::register_computation` 与 `ComputationRegistry::register_handle` 增加能力参数（切片五之后非测试代码里没有调用方，只剩测试使用；`evidence/d3/01-handle-sources.txt` 第 3 节）。(ii) 调度器的 handle 有三个来源（F-15 的清单）：带能力参数的直接注册、工厂构造、按声明注册（D-12）。后两个来源的属主都在解析时确定一次，此后不再向应用询问。工厂一路经 `ComputationRegistry::build_handle_from_binding`：该函数在调用工厂之前取定声明（绑定目标的副本、状态机 spec 的拥有属性表），交给工厂的是另一份副本；然后读一次工厂返回的 handle 的 `target()`，复制成内核自己持有的值，要求这个值落在声明之内——等于绑定的目标（复评 c48：「等于」经 `source_key` 判定，键须是目标身份的单射编码，见 D-12 A1「钉住」一条；在 `7b1c270` 上不是，自报 `Properties(Acct, ["name,note"])` 对声明 `[name, note]` 被接受并钉住，`evidence/cycle-48/review-c48/03-*`；第 (6a) 步改正），或者（状态机）是同一记录上由绑定目标的属性与其 spec 声明的 `owned_properties`、`version_property` 组成的属性集的子集——否则报错，`Controller::setup` 与 `build_source_map` 因此失败关闭；通过后返回一个模块私有的包装 handle，调度器经它读到的 `target()` 与 `id()` 是那次读到并校验过的值。(iii) 属主值与用来校验它的声明值都不与模块之外共享可变状态：声明在调用工厂前复制，自报值在钉住时复制，包装的 `target()` 每次返回新拷贝，`ComputationContext::with_owner_scope` 对传入的属主复制后再存；因此传给钩子与应用 handle 的目标值被改动时，上下文里的属主不变。同类位置按 F-15 的三份清单逐处处置，清单在 M-02 第 1 步与 M-04 第 3 步（旧步号，即现在的第 (4) 步，第 42 圈 A 路已做；复评 c42 据 N-56 (1) 注明）各重新派生一次，新出现的行按同一口径处置；模块之外拿着自己的 handle 还能做什么，由两条检索派生（`evidence/d3/01-handle-sources.txt` 第 7、8 节）：`Scheduler` 的公开方法 8 个，其中构造 2 个、读计数 2 个、运行 handle 的 4 个（`initialize_all`、`initialize_all_with_async_hooks`、`propagate`、`propagate_with_async_hooks`），这 4 个都接收存储句柄与事务，是 D-04 的成员（`M4` 上带 `_with_async_hooks` 的两个已收为包内函数，公开方法剩 6 个，构造的两个与 `initialize_all`、`propagate` 都带能力参数，N-248）；八份非内部 `.mbti` 里签名含 `&ComputationHandle` 的行（立项草稿切片上 29 行，`01-handle-sources.txt` 第 8 节写的 30 有误；本分支 `0a81e35` 的树上 27 行，见 `population.md` (iii)-5），分为接收 handle、接收工厂、把 handle 交还调用方三组，各组的处置写在同一文件里，M-02 逐行登记；`ComputationContext::new(..., active_owner?)` 同样在 D-04 加闸，`with_owner_scope` 是私有的。(ii)(iii) 是既有缺陷的修复，按缺陷协议登记并交 `red [test-failure]` 转 `green` 的证明，红测试至少包含契约 1 A 类第 (5) 段的后四条与 `with_owner_scope` 的探针。这里的「声明」指解析 handle 时内核从已编译的 schema 读到的值；`Schema::compile` 之后应用仍能改动自己传给 schema 的数组（实测见 `03-declared-target-widened-by-factory.txt` 末段），这是 schema 值的不可变性问题，记为范围外事项 OOS-09。内核自己的测试里靠自报更宽目标写未声明列的两个夹具（F-10）改为声明它们所写的列，按第二类逐个裁定。此后应用能装进来的每个 handle 都对应 schema 里一条计算绑定，它经 `*_owned_*` 方法能写的对象就是该绑定声明的目标，符合 P-1 的口径 (a)。

  (iv) **`target()` 之外的自报值不参与写入授权**（复评 c16；R-07 预登记的分支，由 F-17 的 E4 触发）。
  - **不变量。** 内核替计算写入属主目标之外的对象时，授权它的绑定参数取自内核从已编译 schema 读到、并已钉住的那条绑定，不取自 handle 或工厂自带的参数，也不取自调用方。本提交上的实例是 `ensure_group_host_by_key`（TR-158）：只有属主对应的 schema 绑定声明了 `auto_create_host`，它才在宿主实体里建行，键列与所写的列等于该绑定 `KeyEquiJoin` 的宿主列；否则失败关闭。
  - **一个物理列只有一条声明拥有，点名写它的声明在编译期核对（复评 c51，账本 N-89 (2)、N-91 (G)；在第 (6c) 步）。** 在本项范围内：允许集由绑定推出，它的正确性以「一列一个属主」为前提；N-54 拒绝整体属主写别人的列，理由同样是一列两个写者。两条都由 `Schema::compile` 拒绝（`Schema::new` 走同一条路）：
    - **两条绑定拥有同一个物理列。** 合并实体与它的输入（含多层合并）、视图与它的基表、同一基表上的两个视图，都算同一列。关系存成外键时，外键列的属主是这条关系；由计算产出的关系不与别的声明共用它。状态机与外部过程、定时触发器的共管是仅有的例外，外部过程的围栏列没有例外。「同一列」按逻辑名认定，不同的逻辑名得出同一个物理名归 OOS-24（N-118 (1)）。实测（两库）：一列上放 `Max` 与 `Min`，编译接受，列里是后写的那个值，对两条声明都不对。
      - 「哪些名字指同一个物理列」取 `Schema::is_derived_field` 已经用的那一处推导，不另写一份。
      - 谓词互斥的两个视图也拒绝：互斥一般判定不了，行离开两个视图之后旧值留着不变。需要时声明两列。
    - **声明点名要写、规则却一定拒绝的列。** `KeyedProjection` 的键列，与 `auto_create_host` 的宿主键列，若归别的声明拥有（别的计算、外部过程的围栏、不许手工给值的序列），或是关系的外键而规则不放行，编译拒绝。现在编译接受，此后每一次写都失败。宿主键列是没有计算的普通关系的外键时照旧放行（账本 N-85 (3)）。
      - 要成立的性质：编译接受的声明，它点名的列在运行期不会被授权规则拒绝。写语句自己的失败（例如宿主是合并实体的输入时，`ON CONFLICT` 与唯一约束不匹配）不在内，归 OOS-30 (4)（N-108 (4)）。运行期规则对写请求的判断照旧。
    - 试跑：`evidence/cycle-51/review-c51/03-g-*`，16 种键的声明与 11 种属主的声明，两边逐一相符。
  - **红测试。** 至少含 F-17 的 E1、E4，以及一条按声明建宿主行仍成功的正对照。按缺陷协议先红后绿。
  - **同类。** 内建 handle 从绑定里取用、并参与决定写入对象的参数，由 M-02 在计算 handle 实现各行与 `build_computation_handle*` 两行逐个列出；每个参数写明内核是否对照 schema 绑定，没有对照的按本款处置。
  - **TR-158 的处置。** 归「内核跨包管道」，按 D-04 加闸。理由：`auto_create_host` 只能声明在内建的分组聚合上（`src/core/compile.mbt:1436`–`:1500`），模块之外没有任何正当的调用方；它公开只因为 `computations` 包要调用它，这正是 P-4 (b) 的情形。只加闸关不住 E4，所以上面的不变量同样要成立：加闸管模块之外，不变量管内核自己的调用。

  理由与证据：F-10、F-17。依据：P-4 补充结论五。被否的替代：把 `ComputationContext` 的写方法全部加闸——会去掉已声明的自定义计算经上下文写其目标的能力；归 (c) 只登记——负责人已否。若它错了（还有别的途径让属主脱离声明，或还有别的自报值参与写入授权）：M-02 对 `Scheduler`、注册表与 `ComputationHandle` 各方法的返回值在调度器里的用途逐个归类时会列出，补闸该途径或把该值一并钉住。
- **D-12 异步计算的定义必须对应 schema 里的计算绑定。** 做法：异步引擎不再调用加闸的注册入口，改为把 handle 交给一个公开、不带能力参数的入口 `Controller::register_declared_computation`；这个入口不信任交来的任何东西，解析 handle 时读一次它的目标与 id，要求 schema 里有一条目标的规范键相同、且带 `async_config` 的计算绑定，通过后与工厂一路同样钉住，否则 `setup` 失败关闭。引擎在 `register` 时复制定义里的目标自己持有；`handle_async_return` 在应用结果之前再对照一次 schema，因为引擎可以不经挂接就被要求应用结果。（复评 c46 改：这次对照已被下面 A1 的准入蕴含，在第 (5a) 步第四次提交删去，理由见 A1「钉住」的「被蕴含的检查」一条。）公开入口与补充结论五不冲突的理由：它能装进调度器的只有 schema 已声明目标的计算。「对应」的范围是目标与异步标记（说明，账本 N-264：异步标记的对照管的是这个公开入口；应用在登记的工厂里交回的 handle 只比较目标，它的任务与结果仍经引擎的定义，由下面 A1 的准入要求绑定是异步的）；定义自带的任务表名、id 与绑定的对照，以及引擎写任务表的公开函数（`complete_task_as_worker`、`cleanup_async_tasks`、`invalidate_unapplied_tasks`），进 M-02 的人口逐行归类。新增的四行公开符号（`register_declared_computation`、`register_declared_handle`、`schema_declares_async_computation_on`、`ComputationTarget::owned_copy`）各在人口文档里有一行。理由与证据：F-15。依据：P-4 补充结论六。被否的替代：给引擎的 `register`、`attach` 加闸——去掉应用定义异步计算的能力，负责人已否；归 (c) 登记——负责人已否。若它错了（还有内核公开函数替调用方调用加闸符号）：契约 1 的 B (7) 在每个加闸步之后重新派生铸造点清单，会列出它。
  - **A1：异步任务表所指的表（复评 c44，账本 N-64 (A)；取代上文「『对应』的范围是目标与异步标记」中关于 `config` 的部分，id 的对照仍归人口裁定）。** 依据：P-4 补充结论六（目标落在绑定的声明之内并由内核钉住）与补充结论八（框架表上的写算本项的写面）；R-07 最后一个分支的两半——任务表名与 schema 的表同名、定义与绑定的 `async_config` 不一致——都已触发，前一半在第 (5a) 步执行，后一半此前没有执行（第 42 圈 A 路验收记录第 105 行按本条旧文把它留给人口裁定；第 45 圈 A 路工作者提案「请主 agent 知悉」第 2 条），本次并入同一步。
    - **不变量。** 在每个库上，异步引擎与迁移引擎以某个异步任务表为对象执行的每一条语句（DDL 与 DML），落在的表都不是该库里另一条声明的表：实体表、关系连接表、框架表、迁移的临时表，或同库另一个异步计算的任务表。撞上时失败关闭，该语句不执行，对方的行不动。
    - **名字的来源只有三处，普查按它们列全：** (a) 引擎的定义（`AsyncComputationDef.config`）；(b) schema 在同一目标上的异步绑定（`async_config`）；(c) 上一份 `_MigrationManifest_` 记下的任务表名。
    - **钉住（复评 c46 改，账本 N-73 (A)；复评 c44 的原文见快照 `review-c46`）。** 引擎对一个定义的任务表执行任何语句之前，schema 在该定义的目标上要有一条异步绑定，满足两条，否则失败关闭：
      - 绑定的目标与定义的目标是同一个目标。按目标的身份比较：身份是（种类，记录，列的集合）；`Properties` 的列取规范化的列表（排序并去重）。
        - **键是身份的单射编码（复评 c48，账本 N-77 (A1)；卡片 4）。** 钉住、按声明注册与 D-11 都比较键（`source_key`、`canonical_key`），所以「按身份比较」成立，当且仅当对任意字符串的目标，两个键相等 ⇔ 两个身份相等。在 `7b1c270` 上不成立：键把列用 `,` 连接、把记录与属性用 `.` 连接，分隔符不转义，定义 `Properties(Acct, ["name,note"])` 与声明 `[name, note]` 得同一个键（卡片 4）。
        - 要成立的性质：
          - 编码只有一处定义，`canonical_key` 与 `source_key` 是同一个函数作用在同一个身份上（`source_key` 换成 `BindingTarget` 后取 `canonical_key`，或两者调用同一个函数）。这也合并了复评 c46 (A4) 所说两套规范键中的这两套。
          - 对任意字符串（含编码自己的分隔符、空串），键相等 ⇔ 身份相等。
          - 对标识符（`[A-Za-z_][A-Za-z0-9_]*`）组成、没有重复列的目标，键逐字节不变。已编译的绑定都是这样（编译拒绝带重复列的绑定），所以绑定的默认 id 与一切由它持久化的值不变，不涉及 OOS-26。带重复列的运行期目标，`canonical_key` 原先只排序不去重，试改之后经 `canonical_target_properties` 去重，与 `source_key` 一致。
          - 试改只加私有函数：`moon info` 之后没有 `.mbti` 变化，`moon fmt --check` 通过（`06-*`）。
        - 试改（`evidence/cycle-48/review-c48/01-*.diff`，只作参考，不是定稿）：分隔符 `\` `.` `,` `[` `]` 前加 `\`，空串写作 `\e`，`source_key` 经 `canonical_key`。在 `7b1c270` 上 native 全量 917、js 全量 884 全过，卡片 4 的两个探针与 D-11 的探针都被拒（见本条「复评 c48 的试跑」）。
        - 钉住的比较（`pin_refusal`）本身不改：它比较键，键单射之后比较的就是身份。
      - 绑定的 `async_config` 与定义的 `config` 相等（`AsyncConfig` 的 `Eq`）。
      - **推出的量只依赖目标的身份。** 引擎与迁移由目标推出、并在语句里用到的量，对 `Properties` 一律取规范化的列表，不取原列序。规范化与 `source_key` 是同一处定义，排序并去重。这些量包括：
        - 任务表名（`resolve_task_table_name`）；
        - `ByComputationGlobal` 的新鲜度键（`src/async_computations/ddl.mbt:424` 起）；
        - 普查列出的其余量。
      - **为什么。**
        - 卡片 3 的根因：钉住比较的关系（规范键）粗于名字推导所依赖的关系（`properties.join("_")` 按原列序）。
        - 第三处推导：迁移清单记录的 `target_properties` 按 `sorted_strings` 排好序（先比长度、再逐码元比，即 shortlex），记下的 `task_table_name` 由这个排好序的目标推出（`src/migration/manifest.mbt:3153`、`:1590`）。复评 c46 原写「本来就取规范化的列表」，对列名等长的目标成立，对列名长度不同的不成立（账本 N-75；复评 c48 改正）。第 (5a) 步之后清单的取名经 `resolve_task_table_name`，传入什么顺序都得规范化的名字。
        - 复评的探针在 `da4a842` 上验证了这一点（`evidence/cycle-46/review-c46/04-*`）：
          - 声明为 `Properties(Acct, [note, name])`，定义与声明逐字相同。引擎与按绑定建表都用 `_AsyncTask_Acct_note_name`，上一份清单记的却是 `_AsyncTask_Acct_name_note`。后者恰好是 `Acct_name.note` 上异步计算的默认任务表。
          - 删掉这个计算的迁移、加上 `Acct_name.note` 那个计算的迁移，都被「任务表之间」的检查拒绝，两库一样。
          - 拒绝是失败关闭，但被拒的迁移本来合法。若没有这次检查，迁移会按清单里的名字对另一个计算的任务表执行语句。
          - 所以 (a)(b)(c) 三个来源在 `da4a842` 上本来就不一致，与定义怎么写无关。
        - 系统里 `Properties` 目标的身份处处是集合：编译拒绝重复的列（`src/core/compile.mbt:719`），两个规范键都排序，清单也排序。只有推导按原列序。
        - 让推导只依赖身份之后，三个来源是同一个函数作用在同一个身份上，推出的每个量必然相同。钉住按身份比较即足够，这一点不靠列举输入的形态。
          - 复评 c48 的限定：这一句以「钉住比较的是身份」为前提，在键不单射时不成立（卡片 4）。它的成立由「普查与验收的停止条件」中的全称检查判定，不由「两侧调用同一段代码」判定。
      - 适用的路径就是第 (5a) 步已锁定的那 29 处语句位置，逐处成立，不按入口另加：`on_setup`、晚注册后经三个生命周期钩子、按控制器的方法、`cleanup_async_tasks`。只取 driver 的方法照准入的做法，对照引擎绑定过的各控制器。
        - `attach` 不执行语句，只做撞名检查（账本 N-69，复评 c46 核对成立）。
      - 这样 (a)(b)(c) 合一，任务表名只来自声明与上一份清单，两者一致。
        - 复评 c48：这一句在键单射之后成立（第 (6a) 步），此前卡片 4 的写法使引擎用第四张表。
        - 复评 c44 写下「(a)(b) 合一」时推导按原列序，这句不成立（卡片 3）。
        - 复评 c46 先写下的是「钉住按值相等」，试跑之后改掉了：探针 04 表明那样关不住清单一侧。
      - **被蕴含的检查。** `handle_async_return` 先以同一控制器的声明准入（`engine.mbt:1011`），钉住已要求目标上有带 `async_config` 的绑定。随后的 D-12 对照（`schema_declares_async_computation_on`，`src/runtime/protocol.mbt:1231`）查的是同一个谓词：绑定的 `canonical_key` 等于定义的 `source_key`，且 `async_config` 为 `Some`。所以随后 D-12 的那次 schema 对照（`:1015`–`:1027`）没有一个输入能使它单独失败，它的注释「不经挂接」也已不成立：准入不依赖挂接。
        - 删去它，权威只留准入一处。补用例做不到：没有输入能让它单独失败。
        - 第 42 圈的变体 N2、N8 改的正是这次对照，随之作废。
        - D-12 的两个反例照旧通过，由钉住拒绝。
      - 晚注册的定义原先不经 `register_declared_computation`，没有任何与 schema 的对照。钉住同时补上了这一处。
      - **试跑。** native 全量 880 个测试，在有 schema 的每个准入点插桩（`evidence/cycle-45/review-c44/04-pin-trial-all-paths-native.txt`，插桩 `03-*.diff`；只在 `attach` 一处的先一次试跑在 `02-*`）。
        - 比较 5,681 次，相等 5,628 次，不相等 53 次。
        - 不相等的全部出在三个测试文件：
          - 第 (5a) 步新加、已锁定的 `async_task_table_late_registration_test.mbt`：晚注册的定义没有绑定（`Hst.name`、`hst_count`）；任务表名与绑定不同（自定义的 `Tk`、`TkTasks` 对绑定的默认名）；只有 `orphan_policy` 不同。
          - 同样新加、已锁定的 `async_task_table_collision_test.mbt`：`shadow_async_late` 的自定义名对绑定的默认名。
          - 第 (5a) 步之前就有的 `async_declared_target_test.mbt`：D-12 的两个反例（`self_chosen_async`、`shadow_async`），无绑定。它们断言被拒且 0 行，钉住之下照样成立，只是拒绝可能先由钉住给出。
        - 只取 driver 的方法与 js 没有插桩。
        - 这次试跑比较的只是配置，没有比较推出的名字，所以分不出卡片 3。
      - **复评 c46 的试跑。**
        - 按值相等的插桩（`evidence/cycle-46/review-c46/02-*`、`03-*`），在 `da4a842` 上：
          - native 全量 903 个测试，现行钉住接受 15,179 次；按值相等成立 15,179 次，推出的名字与绑定推出的相同 15,179 次。
          - 卡片 3 的探针 A 上，列序颠倒与一列写两次，这两项都不成立。
          - 这次插桩说明现有测试里没有能分出卡片 3 的输入，判别力只能来自探针。
        - 规范化推导（`05-*.diff`，两处推导改为取规范化的列表），在 `da4a842` 上：
          - native 全量 903 个通过。现有测试里没有一个异步 `Properties` 目标用默认任务表名，所以全量分不出差别。
          - 第 46 圈的探针 A：列序颠倒、一列写两次的定义都用声明的任务表；两种列序各写一个定义时，第二个在注册时被「已被占用」拒绝。
          - 第 46 圈的探针 M（迁移）：两库都不丢任务。
          - 探针 04：规范化之后，`Acct.[note, name]` 与 `Acct_name.note` 两个声明的默认任务表同名，`setup` 失败关闭。这是两个声明真撞名，属于应有的拒绝（`05-*.txt`）。
        - js 都没有运行。
      - **复评 c48 的试跑**（在 `7b1c270` 上加试改 `01-*.diff`，`evidence/cycle-48/review-c48/`）：
        - 卡片 4 的两个探针，两库：定义 `["name,note"]` 在 `setup` 被拒（按声明注册一处），钉住在任务表的任何语句之前拒绝，两库都没有建出 `_AsyncTask_Acct_name,note`；`["a,b", "c"]` 同样被拒；对照 `["name", "note"]` 照旧被接受，删掉该计算的迁移清空它的任务（`04-*`）。
        - D-11 一侧的探针：自报 `["name,note"]`、`["a,b", "c"]` 被拒；`["note", "name"]`、`["name", "note", "name"]` 照旧被接受，钉住的是自报的原值（这一点归第 (6a) 步，复评 c46 (A4)）（`03-*`）。
        - 全称检查：见「普查与验收的停止条件」复评 c48 一条（`02-*`）。
        - native 全量 920、js 全量 887，全过（各含 3 个探针文件；`05-*`）。`moon check --deny-warn` 两个目标、`src/core` 的 wasm-gc 82 个通过。没有运行完整的 `ci.sh`（探针文件不过格式检查）。
      - **被否的替代。**
        - （复评 c48，账本 N-77 (A1)）钉住与推导都从定义的列表取值，但在钉住处另做一次结构比较（不经键）：比较的输入与推导的输入一致，可是键仍不单射，按声明注册、D-11 与 `covered_targets` 各自用键判「同一个目标」，每一处都要另加同样的结构比较，「目标相同」就有了键与结构两种权威。
        - （同上）引擎的任务表名与新鲜度键只取自钉住的绑定，定义只用来找绑定：找绑定仍按键，卡片 4 的定义会找到 `[name, note]` 的绑定，引擎用对了表，但交给调度器的 handle 仍报告 `["name,note"]`，按声明注册照旧按键放行并钉住它；另要按控制器取名的结构（复评 c46 已否）。
        - （同上）在准入处要求定义的列都是标识符：要在每个收进应用目标的入口各加一条（引擎的定义、工厂 handle 的自报、按声明注册），键的单射性落在入口规则上；与复评 c46 (E) 对内部状态键取「无歧义的编码」而不取「对声明加约束」同理。
        - 钉住按值相等（列序与重复都计），推导照旧按原列序。这是本次复评先写下的做法，探针 04 推翻了它：
          - 定义与声明逐字相同时，清单一侧仍不一致；要关住，还得另改清单，让它按原列序记名。
          - 只改声明列序时，清单的身份不变，任务表名却变了，迁移要多处理一种情形。
          - 它还会拒绝只是列序不同、指同一个目标的定义。
        - 只比较推出的任务表名：新鲜度键等其余推出的量仍可以不同。让推导只依赖身份，就把它们一并覆盖了。
        - 名字只从绑定推一次、定义不参与：一个引擎可以挂接多个控制器，只取 driver 的方法没有 schema，名字还得在各控制器之间一致。这样要多一套按控制器取名的结构，而且关不住清单一侧。
        - 拒绝带重复列的定义、不做去重：与编译一侧对绑定的做法一致，同样可行。但规范化本来就排序，去重放在同一处不多一条规则，所以取去重。
        - 只比较任务表名、不比较整份配置：`orphan_policy` 等字段决定引擎删不删、何时删任务行，迁移按绑定一侧的配置处理，两侧不一致同样是运行期定义越过声明。
        - 维持旧文、交第 (8) 步的人口裁定：裁定只能判它不由声明驱动，到时仍要修，而修的位置与准入在同一处。
      - **若它错了**（有应用确实需要定义与绑定配置不同）：它表现为第 (5a) 步之前的测试被拒。第 6 节写明工作者此时停下来报告，由主 agent 依 P-22 定。
      - **已部署的库。**
        - 声明的列序不是字典序时，任务表名与新鲜度键按新推导会变。
        - 上一份清单记的名字由 shortlex 排序的列推出。列名等长时它与新推导一致；列名长度不同时不一致，例如声明 `[name, nb]`，旧引擎的表是 `_AsyncTask_Acct_name_nb`（原列序），清单记 `_AsyncTask_Acct_nb_name`，新推导是 `_AsyncTask_Acct_name_nb`（账本 N-75；复评 c48 改正复评 c46 的「本来就是规范化的名字」）。新代码在这样的已部署库上第一次迁移时怎样处理，没有运行，记在 OOS-26。
        - 原列序名下已有的任务表与其中的任务，新代码不再指到。为下游已有的数据库改名或搬迁，属一次性升级工具，与 OOS-26 同理不在本项，记在 OOS-26。
    - **「同一张表」按库的标识符解析判定。** PostgreSQL 把超过 63 字节的标识符截断到 63 字节（在字符边界），带引号的名字区分大小写；SQLite 不截断，表名不分 ASCII 大小写。引擎与迁移对标识符一律加引号、不带库名限定，所以只有这两条。实体表与连接表的物理名由 `EntityToTableMap` 给出，超过 63 字节时已截断并加哈希（`readable_physical_identifier`）；框架表名都短于 63 字节。比较键只有一处：引擎的准入、引擎内「任务表已被占用」的检查、迁移的检查都用它。多拒（例如 PostgreSQL 上只差大小写的两个名字）是失败关闭，可以接受；不得少拒。按截断后比较、拒绝超长的名字，两种实现都满足。
    - **边界：不在 A1 内的。**
      - 不涉及任务表名的两个声明撞名，见 OOS-24。
      - 库里应用自建、schema 没有声明的表，以及数据库的系统表。它们不是声明；求「一个名字在库里指哪个对象」的通用权威属 OOS-24，本项不作结论。
      - 索引、序列与约束。它们不是表，DML 对它们报错而不写行（数据库的文档语义，未运行）。框架名单里已有的序列 `_axiom_id_seq` 照旧，多拒无妨。
      - 视图。`src/` 的非测试代码不建视图（`04-*` 末节，`git grep` 0 个文件）；应用自建的视图归上面第二条。
      - 只取 driver 的三个方法，调用方传入引擎从未绑定过的库的 driver（N-61 (3) 的余下情形）。调用方本来就持有该库的 driver，同 OOS-05 的道理；第 45 圈验收者判为不阻塞，本次维持，不另立项。
      - 引擎绑定的控制器的 schema 比库里的清单旧（库已被迁移到新版，旧控制器与挂在它上面的引擎继续使用）。准入对照的是引擎绑定过的控制器的声明；不变量里的「该库里另一条声明」在这种情形下指不到库的现行声明。这是部署期的版本围栏，波及旧控制器的一切读写，不只是任务表，登记为 OOS-27（复评 c48，账本 N-77 (C)）。「隔一次迁移之后退役的名字被别的声明占用，旧引擎写进别人的表」是读码推得，没有运行。
    - **普查与验收的停止条件。** 台账 A1 条目的普查表按「来源 (a)(b)(c) × 对方的种类 × 库」逐格写明怎样覆盖，或按上面的边界写明为什么不适用。验收者对照这张表核对；越出边界的发现记入 OOS-24，不作卡片（任务文件「探索边界」）。
      - **另加一维（复评 c46）：推出的量 × 钉住比较的关系。** 引擎、迁移与清单由目标推出、并在语句里用到或记进清单的量，逐个列出：任务表名、索引名、新鲜度键等。每个量写明两点：
        - 它是不是（目标的身份，配置）的函数。都是的，由「推出的量只依赖目标的身份」一条成立，这一维即闭合，不再按输入的形态列举。
        - 另有输入的，写明那个输入由谁选定、是否落在 A1 之内。
        - 验收者读两处：一是规范化的那一处定义及其调用者，二是 `pin_refusal`。核对推导取的身份，正是钉住比较的那个。
        - **复评 c48 改：「钉住放行 ⇒ 推出的量相同」由一条全称检查判定，读码不再作为这一项的停止条件。** 卡片 4 表明，两侧调用同一段规范化，推不出比较的输入与推导的输入一一对应。检查写成产品测试（白盒，`src/async_computations`，`mulberry32` 固定种子，失败时打印种子与目标）：
          - 每个生成的定义经 `AsyncComputationEngine::register` 注册，再交给语句位置调用的准入函数（`admission_refusal`，撞名检查加钉住），不单调用 `pin_refusal`。
          - (1) 放行的定义，schema 里恰有一条异步绑定与它结构上是同一个目标。结构身份在测试里独立算出（种类、记录、列的集合），按值比较，不经内核的键与规范化，也不经测试自己的另一种字符串编码。
          - (2) 引擎为放行的定义实际持有的任务表名（`task_table_name(id)`）与新鲜度键，等于那条绑定推出的；绑定一侧的推导也是迁移取名所用的。不在两侧各自重算定义的名字。
          - (3) 生成的全部目标与绑定的目标上，两个键相等 ⇔ 两个结构身份相等，两个方向都查。
          - (4) 放行的样本数有下限（复评的版本取 1,000），不足即失败。
          - 生成器：一部分由声明的列表变形而来（换序、重复、把一列换成记号、把相邻两列用分隔符拼成一列、换记录名），保证放行样本足够；其余取编码的每个分隔符（`,` `.` `[` `]` `\`）、空串、转义记号本身、大小写不同、超过 63 字节、重复、不同顺序、0 至 4 列；目标的五种都生成，记录名里含分隔符；外加卡片 3、卡片 4 的固定写法。
          - 判别力，每条断言都要各自红过：
            - 在 `7b1c270` 上 `red [test-failure]`：(1) 170 处、(3) 4,291 处键冲突，native 与 js；
            - 试改上把任务表名、或只把新鲜度键改回原列序，(2) 各 1,223 处；
            - 试改上 `green`，放行 3,477 个（`evidence/cycle-48/review-c48/02-*`）。
          - 两库：钉住与推导都是不读库的纯函数，相等的名字在两库上经同一个 `table_name_key`；所以全称检查不分库，两库各跑的是下面「端到端」的固定写法。
        - 第 46 圈卡片 3 落在这一维上；前两张卡片的维度已在上面的表里。
    - **被否的替代（A1 整体）。**
      - 先建一处求「任意名字在库里指哪个对象」的权威，再比较：那是 OOS-24 的修法。A1 比较的另一侧已各有权威，用不着它。
      - 只做卡片 2：任务表之间与钉住会在下一次按「名字怎样指向一张表」的普查里再被查出。
    - **若 A1 的边界错了**（边界外的情形被证实写到了基础事实）：按「探索边界」，那是推翻已有结论的新证据。由当圈验收者提请复评，不在步内扩大范围。
- **D-13 计算的输出只能改动它声明的目标。** (i) 记录补丁里的硬删除属性不再豁免：目标属性里列了 `_isDeleted_` 的计算才能经补丁硬删除宿主行，按缺陷协议先红后绿；替计算硬删除宿主行的函数 `hard_delete_host_in_tx` 只有两个调用点（`evidence/d3/08-cap-positions-and-hard-delete-callers.txt`），一个是记录补丁（即本条），另一个是单属性目标本身就是 `_isDeleted_` 的值输出，目标即声明（复评 c46 更正：这只是运行期一侧。迁移另有一处替计算硬删宿主行的写，即 `write_migration_scalar_value_in_tx` 里的 `delete_in_tx`（`src/migration/recompute_executor.mbt:2714`），状态机重映射到删除值时到达；它由第 (6c) 步收进同一处规则，账本 N-66 (3)。`:4221` 是实体接管时清空目标实体自身的行，目标即声明。见 `evidence/cycle-46/review-c46/verification.md` 第 2 节第 6 条）；受影响的 1 个既有测试改为声明它，按第二类裁定。(ii) 异步结果的 `EntityRecords`、`RelationLinks` 已受属主校验约束，M-02 各记一行并写明依据。(iii) **事件通道：传播只以内核自己记下的写入事件为来源，计算交回事件的通道删除（复评 c42，账本 N-58、N-59 (A)；取代立项期「见 R-10」一句）。**
  - **不变量。**
    - (I1) 一次计算调用引起的传播（连同它驱动的发件箱、定时触发、外部过程与 `result_ids_json`）所用的事件，恰好是这次调用经内核交给它的上下文的写方法写入时、存储层报出的事件，按写入次序，各一次。计算代码交回或改动什么都不能增加、删去、改动或重排它们。
      - **全局值也在内（复评 c51，账本 N-80 (6)、N-91 (C)；在第 (6c) 步）。** 存储层写字典项不报事件，所以 `set_owned_global_value` 的写照上一句的字面不在内，写后返回 `Skip` 时下游不更新，(I5) 的目的在这里不成立（两库、同步、异步与迁移都实测到，`evidence/cycle-51/review-c51/05-c-*`）。要成立的性质：经上下文改变一个全局值，与返回 `Value` 改变它，引起同样的传播；值没有变就没有事件。
      - 「比较旧值、写入、给出事件」只在一处定义。现在有三处各写一份：调度器应用 `Value`、异步回写、迁移重算。写方法记下事件之后，异步回写的全局值经该方法写，就在窗口里，不再另交一条，否则会计两次。
    - (I2) 非内部 `.mbti` 里不再有计算代码把事件交给内核用于传播的签名。现有五处删去事件载荷（P-2 的删除形态）：`ComputationOutput::Mutations` 的载荷、`AsyncComputeOutcome::SyncMutations` 的载荷、`AsyncReturnApplyResult::Mutations` 的载荷、`ComputationHandle::compute_batch_incremental` 返回的事件数组、`StateMutationFn`（`ComputationCallbacks::register_state_mutation`）返回的事件数组。变体是否留作不带载荷的标记由实现定。标记留下时，它只表示「这次的输出就是经上下文做的写」，不携带也不挑选事件，各变体现有的其它作用（如异步任务失效通知）对内建计算的输出保持不变。全集由命令派生（`evidence/cycle-43/review-c42/01-event-channel-census.txt` 第 1 节）；派生出新的一处，同样处理。
    - (I3) 内核记下的事件，与交给计算代码的任何对象（写方法的事件出参、返回的记录）不共享可变部分。此后改动这些对象的任何可达部分（含 `Record.relations` 里关系值的内部），被传播的事件都不变。交给计算的输入事件同样是副本；聚合的谓词与取值回调收到的记录取自这份副本，不必再复制一次，因为改动它到不了别的读者（复评 c51 核对 N-80 (3)、N-81，`evidence/cycle-51/review-c51/08-d-output.txt`）。
    - **12 个写方法的事件出参保留，本条不删。**
      - 它的方向是内核交给调用方，内容是「你这次的写产生了哪些事件」。第 (5b) 步之后这句契约仍然成立，内核也从来不读它，所以它不是上面否掉的「保留签名、内核不采信」：那种形态是计算交给内核、契约却不成立。
      - 内建计算用它的长度选输出的变体（`transform.mbt` 4 处、`keyed_projection.mbt` 3 处）。
      - 删除它不关闭任何写面，却要改 78 个调用处（非测试 33 处、6 个文件；测试与 README 45 处、17 个文件；`05-post-advisor-reading.txt` 第 5 节）。
      - 它带来的风险由 (I3) 管住。
    - (I4) 窗口的边界。
      - **窗口按调用切分。** 窗口是这次调用开始时到它的输出点之间、记在这次调用所用上下文上的事件。调度器每秩共用一个 `handle_ctx`（`scheduler.mbt:2106`，第 43 圈验收结论非阻塞记录 3），所以窗口按记账位置切分，不取整本账；每条事件只进一个窗口。
      - **抛错。** 抛错且所在事务随之回滚的调用不贡献任何事件，窗口丢弃。读码核对过：非测试代码里计算、异步回调与状态回调的调用处，抛错全部再抛出，没有吞掉之后继续提交的位置（`evidence/cycle-43/review-c42/05-post-advisor-reading.txt` 第 3 节）。若第 (5b) 步发现这样的位置，那里的窗口照传播，不丢弃。
      - **框架代写。** 输出点之后框架代写的部分照旧经框架自己的路径传播，不重复计入：异步回写的 `Value`、`EntityRecords`、`RelationLinks`，调度器应用的 `Value`、`RecordPatch`。`apply_return_result_in_tx` 经同一个上下文写 `EntityRecords`、`RelationLinks` 时，同一条事件也只计一次。自动建宿主的缓冲照旧，也不重复计入。
      - **钩子的上下文不是来源。** 第一阶段钩子用的上下文（`ComputationContext::for_runtime_hook`，`controller.mbt:1691`）上记下的事件，不作传播的来源。钩子的事件仍按它返回的数组传播（OOS-23）。内核自己的钩子既经该上下文写、又返回事件，若把两者都作来源，就会重复。
      - **`RuntimeHook::on_async_scheduled` 的窗口（复评 c51 补，账本 N-80 (5)）。** 这个钩子拿到的不是上一条的钩子上下文，是计算自己的上下文；它没有返回值，不交回事件。它经该上下文做的写，在全部钩子返回之后、异步引擎登记任务之前取一次窗口，随这次输出传播。来源有两处：计算返回 `AsyncScheduled`，与计划给出 `Async`。写仍受这个计算的属主约束。
    - 闭合核对：全树上，记下的事件 = 各调用传播的窗口 + 框架代写的部分 + 抛错丢弃的窗口 + 钩子上下文上的事件，残差为 0。第 43 圈补量的 7 条残差在这里归属。
    - (I5) 窗口非空时，不论计算返回哪一种输出，窗口里的事件照传播。返回的变体只决定框架自己还写什么，不决定经上下文已写的事实传不传播。现状下「写后返回 `Skip`」会使真实的写不传播，这一条消除它。
  - **理由。**
    - 比对与本条都只承认存储层为本次调用报出的事件，所以合法事件的原件内核本来就有，回传的是副本。D-19 与任务文件「复现与结构性修改」都要求单一权威。保留副本再比对，留下的是两处陈述，以及一种比对拦不住的错误：计算少交回，真实的写就不传播（补量中的 `declared_on_shadow`）。
    - 编造事件从「运行时被拒」变成「写不出来」。任务文件 P-15 要求在两个都站得住的选项里取关闭更彻底的一个。
  - **证据。** 第 43 圈的补量（`evidence/cycle-43/lane-b/acceptance.md`「补量」、`acceptor/03-window-stats.txt`）：在到达输出点的全部调用上，内建计算交回的事件与内核的写入账没有一次不同，没有子集、没有改次序、没有账外事件。其中 `sched` 的 `Mutations` 27581 / 27579 次、批量 16 次、`ov017h` 18 次、迁移 408 次，`Value`、`RecordPatch`、`AsyncScheduled`、`Fallback` 窗口非空 0 次。静态上也逐处读过非测试代码里 30 处 `Mutations(`：内建计算的载荷都是本地新建的数组，只由上下文写方法或经同一上下文的内核辅助函数填写，没有一处过滤、合并他处事件或改次序；交回应用给的载荷的 4 处就是要删的通道（`05-post-advisor-reading.txt` 第 1、2 节）。所以对内建计算，改用内核账传播与现状逐条相同。唯一不同的是测试 handle `declared_on_shadow`（写后返回 `Skip`），按 (I5) 改为传播，该测试只断言行数与 setup 是否失败（`src/runtime/computation_owner_pinning_test.mbt:71`–`:82` 与其调用处）。
  - **被否的替代。**
    - **比对（第 43 圈 B 路试跑的 C1）。** 它成立，全树 0 拒绝。不采用的理由见上：它保留冗余副本，放过少交回，深拷贝的要求（K1）照样存在，只是挪到比对一侧。试跑的记账、窗口与迁移通道的上下文传参由本条沿用。
    - **保留签名、内核不采信。** 公开签名写着计算能交回事件，内核却不用，这是不成立的契约；按 P-2 删除。
  - **证明形态。** 删除型修复，按 P-13：基线上的复现输出（第 43 圈 `probes/probes-output-base.txt`、`acceptor/05-acc-probes-base.txt` 中 F3–F7、A2 forge、T1–T3、R forge、Q forge、B batch、M forge、A3 在基线被接受），加五处载荷从 `.mbti` 消失的差异。仍能用公开接口写出的情形按缺陷协议交 `red [test-failure]` 转 `green`：(I5) 写后返回 `Skip` 的写在基线不传播、修复后传播；(I3) 若事件出参或返回的记录仍交给计算代码，写后改动它们，传播的事件不变。
  - **钩子不在本条（复评 c42，N-59 (B)）。** `RuntimeHook::after_propagation_before_finalize` 返回的事件属 P-4 (c)，见 OOS-23。
  - **若它错了。** 某个内建计算确实需要传播一条不是它本次经上下文写出的事件：全树补量没有这样的调用；若在实现中出现，按 R-10 的分支提请复评，不在该计算里特判。

  (iv) **实体属主不写别的关系的连接**（复评 c16，F-17 的 E3）。
  - **不变量。** 实体属主写本实体的行时，补丁不得写入属主声明目标之外的关系的连接；外键放在该实体上的关系也一样。被写的关系没有绑定、或是另一条计算的声明目标，都失败关闭。适用于实体属主的创建、更新、按键 upsert，以及把实体记录交给内核写入的输出（如 `SyncEntityRecords`）。
  - **依据。** 关系是独立的目标种类；连接表布局下实体属主本来就写不了这些连接，写入权限不随布局而变。另据 P-4 补充结论七。这一条不需要新的范围判定。
  - **全树证据。** 拒绝全部内联外键属性后，原生 840 个既有测试全部通过（F-17）。
  - **红测试与范围。** 红测试至少含 E3 的两种情形，以及两条正对照：一条只写本实体的列；另一条由以该关系为声明目标的计算写同一条内联外键关系，仍然成功，证明合法的写法还在。按缺陷协议先红后绿。更新、按键 upsert 与 `SyncEntityRecords` 各有一条红测试，因为本次只执行了创建。删除时的级联不属本款，见 D-04「所写对象与写集」。

  理由与证据：F-16、F-17。依据：P-4 补充结论七。若它错了（还有别的输出通道）：M-02 对 `ComputationOutput`、`AsyncComputeOutcome`、`AsyncReturnApplyResult` 的每个变体各记一行，逐个归类时会列出。
- **D-14 删除写面后失去写者的内部状态，随最后一个读者所在的步一并删除。** M-01 第 4 步删掉业务事务作用域上的两个原子写方法后，作用域的私有字段 `tx_baseline_snapshots` 没有写者了，只剩初始化、`update_fact` 与 `delete_fact` 里的读取、保存点的复制恢复与清空；`with_savepoint` 的文档注释和一个测试块的名字（`src/` 中含 "restores tx_baseline_snapshots" 的那一个）还在描述它（`evidence/cycle-5/04-scope-baseline-state-without-writers.txt`，第 5 圈验收记录的不阻塞记录）。处置：M-06 删除 `BusinessTransactionScope` 的 `update_fact`、`delete_fact` 的那一步，同时删除这个字段及其保存点处理、改正文档注释、把测试块改名为它实际断言的内容；该测试块按第二类裁定。同一口径适用于后续各步：一个内部状态因本任务的删除而没有写者或没有读者时，在使它失去最后一个使用者的那一步删除，不留到文档收尾。理由：没有写者的状态连同描述它的注释与测试名是错误的说明，留在树里会被当成仍然有效的机制。依据：任务文件 P-15（主 agent 代定，架构正确优先）；验收者在第 5 圈提请写入设计。若它错了（某个状态另有测试之外的读者）：编译器会在删除时报出，按报出的位置处理。
- **D-15 `Controller::read_replica_driver` 与 `Controller::driver()` 同样关闭。** 它交出 Controller 持有的只读副本 driver（`src/runtime/controller.mbt:1145`，`src/runtime/pkg.generated.mbti:407`），经它可以执行原始 SQL，而副本 driver 可以就是主库的 driver。D-03 按任务文件 P-4 (a) 的点名关闭了 `driver()`，没有提到这个同形的访问器。处置：M-03 给它加 `@kernel.Cap` 参数，与 `driver()` 在同一步；人口文档里它归「本项关闭」。理由：D-05 要求经公开字段带出的 Controller 带不出不透明写；拿到一个不是自己构造的 Controller 的代码（迁移处理器、受管运行时的使用者）经这个访问器拿到的 driver 不是 OOS-05 所说「应用自己开的 driver」，留着它等于把 `driver()` 的关闭绕开。依据：任务文件 P-15（主 agent 代定）；M-02 第 3 步工作者的问题。被否的替代：归 OOS-05——那一条登记的是应用自带 driver 的残余，不覆盖经内核对象转手的 driver。若它错了（内核之外的包需要读它）：编译器在加闸时报出调用点，内核内的调用方铸造能力，其余按 M-02 的归类处理。`set_read_replica_driver` 不交出句柄，不在本决定之内。
- **D-16 大对象载荷是基础事实的值；经内核对象交出的可改动载荷的存储属于本项的写面。** 声明为 `ExternalBlobRef` 的列在行里只存描述符，内容存在 `ExternalBlobStore` 里；内核在创建与更新时 `put`，自己不解引用描述符。复评 c10 实测：`Controller::blob_store()` 交出内核自建的存储，对它 `delete` 删掉了一条基础事实的载荷，行里的描述符不变，没有事件、没有守卫、不在事务里（`evidence/cycle-11/review-c10/verification.txt` 第 6 节）。裁定：(i) 载荷是这一列的值的一部分，改动或删除载荷就是写基础事实，`ExternalBlobStore` 的 `put` 与 `delete` 进入契约 1 的汇点集。(ii) 经内核对象拿到存储的三个访问器 `Controller::blob_store`、`ERStorage::blob_store`、`ERStorage::ensure_blob_store` 是 P-4 (a) 同类的句柄外露，归「本项关闭」，处置为加闸，与存储一侧同在 M-03；这与存储是内核自建的还是应用传入的无关，理由同 D-15——拿到一个不是自己构造的 `Controller` 或 `ERStorage` 的代码不应经它改动载荷，而 D-03「句柄只剩读与建表」的前提也要求 `ERStorage` 不再交出可写的存储。(iii) 模块之外读取载荷的能力保留：加闸的同时提供一个按描述符取载荷的只读入口，不交出存储本身。
  - **签名。** 由主 agent 依 P-15 在 M-03 第 (3) 步派发前选定，登记为一条 D-n。候选有三种：`Controller` / `ERStorage` 上的方法、只读视图类型、拆分的 trait。不论选哪一种，都须满足下面五条，由第 (3) 步验收者逐条判定：
    1. 以描述符为参数，返回载荷或类型化错误。描述符不存在、或载荷缺失时，报类型化错误。
    2. 返回值与它可达的值里没有 `put`、`delete`，也没有 `ExternalBlobStore`。用契约 1 B (4) 的五种泄漏形态检索新增的 `.mbti` 行，结果为 0。
    3. 不要求 `@kernel.Cap`。
    4. 经钩子参数拿到 `ERStorage` 的代码也能经它读载荷。按 D-03，句柄只剩读与建表。
    5. 对内核自己 `put` 进去的载荷，它的结果与内核解析描述符的结果相同。两种后端、native 与 js 上都要有测试。
  - **证明形态**（复评 c25 改写，原文「按缺陷协议先交红测试（以复评 c10 的探针为准）再修」见快照 `review-c25`）：
    - **三个访问器的关闭**按契约 1 证明：B (3) 的签名，加 A 类第 (3) 段在模块之外的一对输出。基线上，复评 c10 的探针删除载荷成功（`evidence/cycle-11/review-c10/verification.txt` 第 6 节）；加闸之后，同一段攻击在攻击者的调用处编译失败。
    - **只读入口**是新的公开接口，按 `escaped-defect` 协议第 7 节（能力增强）交付：语义测试、接口差异、文档、`tier: capability` 的台账条目。
    - 加闸之后，模块之内的测试仍可铸造能力，所以写不出模块之内的「修复后为绿」。原文要求的红测试是设计自己选的证明方式，协议并不要求，改写它不放宽协议（`evidence/cycle-26/review-c25/verification.md` 第 5 节）。(iv) 应用自己构造并传入的存储实例，应用手里本来就有引用，属与 OOS-05 同理的残余，登记为 OOS-12。(v) `Controller::set_blob_store`、`ERStorage::set_blob_store` 由契约 1 的「改绑」一条成行，M-02 归类时把「替换存储会使既有描述符经内核解析不到载荷」写进依据（复评 c10 续答实测，`evidence/cycle-12/review-c10-reply/verification.txt` 第 2 节）。`ERStorage::with_blob_store`（HX-081）不在此列：它围绕调用方自己的存储新建一个 `ERStorage`，不改绑内核持有的对象，内核的描述符照旧经内核的存储解析；HX-081 已锁定的依据不加这句（复评 c10 续答修订 (v)，原文见 `481450d`）。依据：任务文件 P-15（主 agent 代定）；账本 N-16（复评 c10 指定由主 agent 在 M-02 第 4 步验收之前定出）。被否的替代：整体登记为范围外——载荷的删除是对基础事实内容的不透明写，登记不关与本项的目标相反；只给访问器加闸而不给只读入口——内核不解引用描述符，应用会失去读取内核自建存储里载荷的唯一途径。若它错了（只读入口不足以覆盖既有用法）：M-03 加闸时编译器报出全部调用点，逐处判断它需要的是读还是写。本决定给 M-03 增加的工作已由复评 c14 计入 M-03（第 (3) 步，4 圈）。复评 c14 核对 (ii) 与 D-17 (i) 的关系：二者都符合契约 1 B 类「取哪一种」一条，`Controller::blob_store` 有测试调用方，加闸不变。
- **D-17 改绑内核所持句柄的三个公开方法的处置。** (i) `Controller::set_blob_store` 与 `ERStorage::set_blob_store` 删除，大对象存储只在构造时绑定（`Controller::new(blob_store~)`、`new_managed_controller(blob_store~)`、`ERStorage::new(blob_store~)`、`ERStorage::with_blob_store`）。事实：前者没有非测试调用方，测试与 README 里也没有调用；后者的调用方只有前者（`src/runtime/controller.mbt:1166`）。理由：构造之后替换存储会使既有描述符经内核解析不到载荷（复评 c10 续答的探针，`evidence/cycle-12/review-c10-reply/`），按 D-16 (i) 这是不经声明改动基础事实的值；加闸会在内核里留下一个没有任何调用方的改绑能力，改为私有同理。删除与 D-16 的三个访问器同在 M-03。(ii) `Controller::set_read_replica_driver` 不属于本项的写面，登记为 OOS-13，本项不改动它。事实：内核只经副本 driver 读——字段的非测试读取点只有 `src/runtime/controller.mbt:3850`，在计划为只读查询且路由到副本时把它交给只读派发；访问器 `read_replica_driver()` 已按 D-15 加闸。替换它改变的是只读查询读到哪里，不写任何东西；这与 OOS-09、OOS-11 同族（内核对象构造之后仍可变）。依据：任务文件 P-15（主 agent 代定）；M-02 第 5 步工作者的问题；第 12 圈验收记录要求此类判定先由主 agent 登记。被否的替代：(i) 加闸——见上；(ii) 一并删除 `set_read_replica_driver`——它不是写入口，删除它不是任何一条编号要求的验收条件所需，按范围规则登记而不在本项处理。若它错了：(i) 删除时编译器报出遗漏的调用方，按报出的位置判断它需要的是构造时绑定还是别的；(ii) 若归类时发现内核经副本 driver 有写路径，该行改归本项关闭并按 (i) 的口径处置。
- **D-18 读方法里的事务级会话设置不属于本项的写面。** `ERStorage` 的六个读方法 `find`、`find_in_tx`、`find_one`、`find_one_in_tx`、`find_page`、`find_page_in_tx`（人口 3.7 的 SN-001–SN-006）进入人口，是因为在 PostgreSQL 上、调用方传了 `iterative_scan` 时，它们在查询之前经 `.execute(` 发一条 `SET LOCAL hnsw.iterative_scan`（`src/storage/er_storage.mbt:2531`–`:2538`、`src/storage/rich_queries.mbt:1618`–`:1624`）。裁定：这条语句不写基础事实，也不写宿主状态——它只在当前事务内生效，事务结束即失效，不留下任何持久化的改动；语句文本由类型化的枚举 `HnswIterativeScan` 经 `hnsw_iterative_scan_sql` 生成，调用方给不了 SQL 文本。因此这六个方法不属于本项的写面，登记为 OOS-14，本项不改动它们；这与 D-03「读方法与 setup 不加闸」一致，不改 D-03。本决定只管这六行的范围；`ERStorage::setup`（SN-007）发的是 DDL，不在本决定之内，由 M-02 按既有决定归类。依据：任务文件 P-15（主 agent 代定）；M-02 第 6 步工作者的问题。被否的替代：归「由声明驱动的框架写」并写「写集为空」——它不是写，套进一个写的类别会让该类别的定义失去判别力。若它错了（发现这条语句的文本可由调用方控制，或设置会越出事务）：该路径是一处原始 SQL 写面，六行改归本项关闭，处置另定。本决定与 D-17 由复评 c14 核对事实与程序后认可（账本 N-17，`evidence/cycle-15/review-c14/verification.txt` 第 3 节）。
- **D-19 替计算写入的授权规则只有一处推导，并由可复跑的检查证明（复评 c20，账本 N-26）。** 本条规定要成立的性质与证明义务，不规定实现；它不改变 D-04、D-11、D-13 要强制的内容，只把它们的证明从逐行读方法体改为一处规则加两项可复跑的检查。
  - **不变量。**
    - 内核替计算写入时，写请求里由调用方或 handle 选定的部分须落在允许集之内。这些部分是：写哪个实体或关系、写哪些列（含内联外键列与 `_isDeleted_`）、在宿主实体里按哪些键列建行、写哪个全局键。
    - 允许集由钉住的、取自已编译 schema 的那条绑定求出（D-11 (iii)、(iv)）。求允许集的逻辑只在一个声明里，即单一权威。
    - **整体属主的「列」（任务文件 P-22 补充结论 4，复评 c42 核对并改定排除集）。** 目标是 `Entity(X)` 或 `Relation(X)` 时，建行、改行、按键建或改行可写的列，是 X 的列去掉 `Schema::is_derived_field(X, 列)` 为真的列。这一集合是已编译的派生列集，包含三部分：计算绑定拥有的列（含 Lookup 与 RSM 的附带列）；外部过程管辖的列（围栏列、状态列、`on_*` 补丁列与 `co_owned_properties`）；定时触发的 `on_due` 补丁列（`src/core/schema.mbt:307` 起）。唯一的例外是拥有该列的声明明示允许写入者给值的，现在只有 `ScopedSequence` 的 `allow_manual_value=true`，而且只在建行时（复评 c51 收窄，见下）。
      - **手工给的序号只在建行时有效（复评 c51，账本 N-85 (6)、N-91 (E)；在第 (6c) 步）。** 要成立的性质：一行的序号在建行时定下，或由写入者给，或由序列分配；此后没有人改它。交来与该行现值相同的号，不算改动；不同的号，失败关闭。适用于改行、按键 upsert 到已有的行、按 id 改关系行这三个写方法，以及经它们写的内建 `Transform`。
        - 理由：序列只在 `Create` 事件上校验手工值，改行时带的值没有人校验。实测（两库）整体属主可以把已分配的 1 改成 900、改成空、改成 `NaN`，都被接受，其中 `NaN` 在两库上存成不同的值。这一例外的用处是导入与补录，建行就够；改行正是「同一列两个写者」。
        - 代价：`Transform` 把来源的编号映射到这一列时，来源改编号会被拒，不再静默覆盖。需要随来源变的编号，不该声明成序列。
        - 试跑：`evidence/cycle-51/review-c51/04-e-*`。
      - 改定的理由：补充结论 4 原文写的是「定理 1 所用的同一份『绑定拥有的属性』」。按 `binding_owned_property_pairs`（`src/core/compile.mbt:1996`）读，外部过程独占的围栏列不在排除集里。读码没有找到禁止外部过程的宿主同时是整体绑定目标的规则（`validate_external_processes` 与定理 1 的所有者表，未运行）。若编译接受这种并存，整体属主建宿主行时就可以自带围栏值，绕过围栏的单调性。这与该结论 (d) 的理由（同一列两个写者）同属一事，也与项目画像第 2.1 节「派生目标单一写者」相同。
      - 试跑：N4 普查的动态核对用的正是 `is_derived_field`。在 `5031a92` 上全量 843 个测试里，属主写这类列 0 次，正对照命中（`evidence/n4-census/owned-lines.txt`、`positive-control.txt`）。当前树上没有整体绑定与外部过程宿主并存。所以改定仍是纯收紧，不触发 R-11（`evidence/cycle-43/review-c42/03-n4-derived-set.txt`）。
      - 第 (6) 步的 P2 在补充结论 4 (f) 的红测试之外，有条件地再加一条：整体属主建外部过程宿主行时带围栏列，被拒。
        - 条件：`Schema::compile` 接受「整体绑定的目标同时是外部过程的宿主」。这一点复评 c42 只读了 `validate_external_processes` 与定理 1 的所有者表，没有找到拒绝它的规则，但没有运行。
        - 第 (6) 步先用一个最小 schema 编译一次。接受，就写这条红测试；拒绝，就记下报错，作为这种情形已由编译关闭的证据，不写红测试。
        - 排除集的改定不取决于这一点：它在全体上已试跑，命中 0。
    - 每个替计算写入的写汇点调用，之前都经过这条规则判定，判不过的失败关闭。
    - **拒绝归属到谁（复评 c51，账本 N-86、N-91 (F)；内建计算与异步引擎一侧在第 (6c) 步）。** 计算代码自己调用上下文的方法而越出，报 `DerivedFieldWriteForbidden`；计算把输出交给框架（含内建计算）去写而越出，报 `ComputationFailed`，带计算 id、实体与列名。理由：触发这次计算的调用方写的是合法的列，出错的是计算。判定只有规则一处，这里只是转述，转述也只在一处定义。交回输出的来源除 `RecordPatch` 外有：异步引擎当场应用与送达后应用的行和连接，内建 `Transform`（两种轨道）与 `KeyedProjection` 的回调交回的行，迁移重算应用的输出。
    - 生命周期后果不在请求里，由 schema 决定，按 D-04「所写对象与写集」引用附录 F，不经这条规则。
    - **问规则读的，与随后用的，是同一份（复评 c54，账本 N-119 至 N-132、N-140）。** 要成立的性质：内核问一条规则时读到的值，与它随后据此执行、写下、记录或交出的内容，取自同一份应用改不到的值。
      - 「规则」指这五组，按调用处核对，不按参数核对：写权限（本条的单一规则）；派生列守卫（`DerivedFieldGuard` 的 `check_*`）；迁移的审批；序列的规格与声明相符；机密（查出机密列或机密值，据此去掉、登记、替换或拒绝）。
      - 不交给这五组规则的输入，只决定应用本来就能自己定的事：写什么值、选中哪些行、读到什么。它不在本条之内；A 路已经修的这类各处不退回。派发请求的 `payload`、`metadata` 在条件与策略放行之后再改，也不在本条之内（OOS-38）：先要定条件与策略函数改它算不算有意的写法，归写入模型改造的第 2、3 项。
      - **完成条件（取代「应用交出的每个可变参数都不受以后的改动影响」）。** 从五组规则的调用处出发，每一处写明规则的输入从哪里来。人口由 `evidence/cycle-54/review-c54/rule_sites.py` 给出（`68b619d` 上 135 行，按所在函数一行），逐行的来源写在 `evidence/cycle-54/lane-a/fix/rule-sites.tsv`：
        - 输入是不可变的值，或内核自己造的、自己从库里解出的：读码就够，写明是哪一种；
        - 输入里有应用仍能改的 Map、数组、Json、记录：在问规则之前取副本，问与用都读副本，并有一个去掉副本就失败的测试。只读码写「改不到」不算数。
      - 改写的理由：原来的条件要给三百多个参数逐个下结论，「没有问题」一格只能靠读码，两次验收的反例都出在这一格。规则的调用处个数有限，由编译器给出；一个参数到不了任何规则，就不需要对它下别的结论。
      - 核对过蕴含：读方法里，只有 `hydrate_lookups` 与 `Get` 查询的排序把应用仍能改的值交给机密规则；其余读方法问规则用的是实体名（字符串）与内核自己解出的行，行里的关系名与行的内容取自同一个请求节点。动作的四个读方法（分页取三种请求），12 种改法，在每条语句之前各改一次，幂等记录里没有出现机密明文；去掉一处登记，同一探针报出泄漏。`count` 与 `aggregate` 没有试：它们只有一条语句，请求在语句之前读完；`aggregate` 读到的机密不登记是另一件事（OOS-40）。`evidence/cycle-54/review-c54/verification.md` 第 1 节。
      - **被否的替代：在全部公开函数的入口统一取副本。** 它要为查询树、聚合请求、查找规格各写一套逐层复制，改到 `storage` 包；多得到的只是「一次读的结果前后一致」，与写面无关。读方法的请求在查询中途被改的后果登记为 OOS-45。
  - **证明义务。**
    - **P1（结构，命令）。**
      - 从计算执行的全部入口向下求可达。入口包括：内建 handle 的实现、应用的 handle、调度器应用输出的函数、异步引擎应用结果的函数、迁移给上下文定属主的位置、外部过程引擎推进围栏的路径。
      - **应用的 handle 怎么入图（续答 c20）。** 应用代码不在 `src` 里，它能到达的，就是 `ComputationHandle` 的方法收到的值上的公开 API。本提交上这就是 `ComputationContext` 的全部公开方法：
        - 由 `src/runtime/pkg.generated.mbti` 检索给出，本提交 33 行。若 trait 签名以后多了带写方法的参数类型，一并列入。
        - 它们作为一组入口，结果并入 P1 的输出，不单列为参考。
        - handle 返回的输出已由调度器应用输出的函数作入口覆盖。
      - **经 trait 方法的调用（任务文件 P-22 补充结论 5，复评 c42 核对成立）。** 对 trait 方法的每一处调用，边表连到该方法在 `src/` 非测试代码里的每一个实现，包括 trait 自带的默认实现（`impl Trait with fn …`）。这是过近似：只会多报，不会藏住汇点。
        - 函数值的调用（闭包、`StateMutationFn` 一类回调类型）不经 trait。汇点表把闭包体里的汇点记在写出该闭包的声明上。加边的那一步用一次性命令列出非测试代码里体内含写汇点的闭包，写明它所在的声明是否被 P1 的入口到达；不被到达、又会被到达的代码调用的，按同一办法加边；没有，写 0。
      - 遇到调用上述规则的声明即停，这些声明即「写声明」。
      - 到达而又含写汇点、却不是写声明、也不在下面的排除表里的声明为 0。
      - **排除表（复评 c23）。** 入口取整个函数，所以迁移组会一直报出迁移引擎自己的写：迁移锁的心跳、运行状态表、身份索引与约束的 DDL 等（M-02 第 8 步的输出里，`src/migration` 的 21 个报出都只由迁移组到达，`evidence/cycle-22/p1-output.txt`）。它们不是替计算写入，调不调用规则都不对，不排除就达不到「为 0」。
        - 一个报出的声明进入排除表，须在 M-04 第 (2a) 步的事实表里写明：它写的对象（表、行、列）；对象由谁选定；它是哪一行人口的写，或者为什么不属于任何一行。验收者对照源码逐行核对，与其余事实同样独立。
        - 排除表是 P1 命令的一个固定输入，按声明名列出，命令输出被排除的每一行及其理由在事实表中的位置。
        - **异步任务与触发器的四处（复评 c51，账本 N-89 (1)、N-91 (H)；在第 (6c) 步进表）。** `insert_pending_task_in_tx`、`invalidate_unapplied_in_tx`，以及定时触发、外部过程两个引擎的 `before_commit` 进排除表，不经规则。判据是**写到哪张表、哪一族键由声明推出**：
          - 任务表是这条计算自己的，表名由钉住的绑定推出，执行语句之前同一个函数里核对过准入（D-12 A1）。
          - 触发器与发件箱的键由 schema 里的声明名（编译核对过的标识符、不重名）加内核记下的事件的记录 id 组成。
          - N-89 (1) 原来的判据「宿主 id 只由声明和触发它的事件决定」不成立，也不需要：异步定义可以自带解析宿主的回调，宿主 id 由应用给。它只用来选本计算任务表里的行，与计算选择改自己目标的哪一行相同，规则本来就不管行。
          - **作废的范围要改正。** 目标是 `Properties` 的计算，为一行算出同步结果时，会删掉其它各行还没有送达的任务（实测，两库；`Property` 目标的对照正确）；对没有行的目标给出一行的范围，同样删掉整张表。要成立的性质：作废只删所给范围之内的任务；范围与目标不相配时报错，不扩大。按缺陷协议先红后绿。
        - 不得按名字或文件排除。例如 `clear_computation_internal_cache_in_tx` 在迁移里，却删的是 `_RealDictionary_` 表里计算的内部状态（`src/migration/recompute_executor.mbt:1743` 起），是不是替计算写入要读了才知道。
        - **沿用条件。** 排除的理由读的是第 (2a) 步提交上的代码。M-04 第 (7) 步（复评 c36 起并入第 (8) 步首步）重跑 P1 时，被排除的声明只有声明体自该提交以来逐字未变（按契约 3 B 类第 1、2 条的顺序还原（先把访问器调用还原成字段读，再删能力实参）并删去能力参数之后，判据同 M-07 第 (2) 步的沿用判定），才沿用排除；否则在第 (7) 步重读。
        - 回测不变：按一份只含明显簿记与 DDL 的临时排除表过滤之后，回测的 9 个仍全部报出（`evidence/cycle-24/review-c23/p1-provisional-exclusion.txt`）。
      - 由一条可复跑的命令给出，在 M-04 末的提交上运行。`evidence/cycle-21/review-c20/p1_backtest.py` 是这条命令在本提交上的写法，入口按上面补全，检查名换成规则名。
      - **输入表在运行的提交上重新派生（复评 c36，账本 N-50，报告一 #1）。** P1 读的调用边表 `all-edges2.tsv` 与汇点所在声明表 `sink-encl.tsv`（`evidence/cycle-6/derive/`）记的是 `0a81e35` 上的行号。在第 36 圈的提交上，汇点所在声明 140 个里 75 个、边表的被调一侧 205 个里 87 个、调用一侧 232 个里 76 个，行号已不指向记录的声明；P1 照常以退出码 0 给出不同的结果。`0a81e35` 上三项都是 0，是正对照（`evidence/cycle-37/review-c36/01-p1-edge-table-staleness.txt`）。所以：
        - P1 每次运行前，先在它要报告的提交上重新派生这两张表；
        - 运行前以 `evidence/cycle-37/review-c36/stale_check.py` 对两张表作门禁（`sink-encl.tsv` 用 `--at 0`；`all-edges2.tsv` 用 `--at 0` 与 `--at 2`）：有一个声明不在记录的行上，即非零退出，不出结果。门禁只查声明的行，不查边表第 7 列的调用位置；
        - 派生链在 M-04 第 (2a0) 步重建（第 6 节）。
      - **内部状态键、定时器与围栏（复评 c36，报告一 #2）。** TR-145、TR-146、TR-148、TR-149、TR-163 写的对象不在上面的四种请求里。第 (2a) 步的事实表写出它们写的对象与「由谁选定」。是否加闸按 D-04 的判据由这一栏机械得出：对象由 handle 或调用方选定、又不由钉住的绑定求出的，在第 (6) 步加闸，它的请求种类并入本条的请求种类，P2 各补一条红测试与一条正对照；由绑定求出的，保持公开，P2 补一条正对照。这一栏由第 (2a) 步验收者对照源码核对；该行的归类仍在 M-04 末裁定。
        - **内部状态键的命名空间（复评 c46，账本 N-66 (4)、N-68；在第 (6b) 步）。** 要成立的性质：一个计算经它的上下文，只能读、写、锁、删由它钉住的绑定推出的命名空间里的键；不同绑定的命名空间互不相交，也互不为前缀。绑定推出的命名空间有两种（复评 c51 改，原文只写了「钉住的绑定 id 推出的」）：以它的 id 命名的；绑定是 `ScopedSequence` 时，另加以它声明的序列名命名的计数器。没有绑定在运行的上下文，允许集为空（试跑只覆盖了序列一族；别的键族里若有合法的写因此被拒，照 R-11；模块之内直接注册、schema 没有声明的 handle 照 N-66 (4)(b) 处置）。分四处：
          - (a) 上下文里不带能力参数的内部状态方法，按这个命名空间核对（N-66 (4)(a)）。
          - (b) id 与目标一样由内核从声明取定并钉住（N3，N-66 (4)(b)）。
          - (c) 命名空间互不相交，由键的编码保证，不靠对声明加约束。
            - 键由一个编码函数给出：对（键族，计算 id，子键）是单射；任何一个 id 的命名空间前缀都不是另一个 id 的命名空间前缀，与 id 里出现什么字符无关。
            - 现在的 29 处字面拼接，包括迁移的前缀表、迁移里复制的状态机键、序列计数键的两处（`src/computations/scoped_sequence.mbt:1817`、`src/migration/recompute_executor.mbt:4989`），都改为调用它（复评 c51：原文把序列的两处除外）。迁移清缓存按它给出的前缀删除。
            - `__axiom_ep_settled__` 不在内：它由外部过程引擎写，过程名是编译核对过的标识符，不属于任何计算的命名空间，计算的上下文碰不到它。它不是旧格式的计算状态键，下面的失败关闭不得把它算进去。
            - 持久化的旧格式键不得被静默忽略（复评 c46 定，不交工作者）：
              - 新的编码带一个旧格式不可能有的标记，所以新旧可以区分。
              - 要成立的性质（复评 c51 改写；原文是「内部状态的读取遇到不带标记的键，失败关闭」。读取按新格式的完整键找一行，永远「遇不到」旧键，只会得到「没有」，照原文实现可以一次都不触发）：库里存着某条状态的旧格式键时，任何一条路径都不得按「没有这条状态」继续，要失败关闭，报错写明是旧格式，并指向升级。旧键有歧义、分不清属于谁时，同样失败关闭。
                - 路径包括计算的读取与分配、迁移的重算与播种，也包括没有调用过 `setup` 就直接派发的控制器；只在 `setup` 里查一次不够。
                - 先红后绿。序列一例的红：旧格式计数 41 存在时，只换编码不加这一条，下一个号是 1，迁移的 `Max` 播种也把 50 当作没有（复评 c51 试跑，`evidence/cycle-51/review-c51/verification.md` 第 1 节）。
              - 不在本项里改写旧键。改写要知道当时的 id 全集，而旧键本身有歧义（正是 N-68 的问题）。由一次迁移在不知道 id 全集时改写，可能改错；失败关闭不会。为既有数据库提供改写工具不在本项，见 OOS-26。
            - 红测试用 step6-facts 报告第三节的探针：`avg` 与 `avg:b`、`global` 与 `global:dict_c`、子键里带分隔符；两库都跑。
            - 既有测试里写着旧键字面的，一律改取编码函数的输出。不能靠「测试变红」去找：`kill_resume_contract_wbtest.mbt` 的两处与 `scoped_sequence_host_boundary_test.mbt` 的一处按旧前缀查库，换编码后查到 0 行，照样通过，断言却空了（复评 c51 试跑）。
          - (d) **序列计数器（复评 c51，账本 N-88 (4)、N-91 (A)）。** 计数器以序列名为身份：名字随声明走，不随宿主改名而变，区间预留也按它找到计数器。要成立的性质：一个序列名在一个已编译的 schema 里恰好属于一条声明；计数器只按这条声明推进，即名字、作用域、步长、初值、播种来源都取自声明。分三点：
            - **同一个序列名声明两次，`Schema::compile` 拒绝**（`Schema::new` 同样），与绑定 id 重名同一种处理。
              - 理由：两条声明共用一个计数器时，编译现在接受，而播种只看先到的那条声明自己的行，后一条会发出它已经用过的号（实测 `InvB` 已有 2，又发出 2；名字不同的对照发出 3）；步长不同、作用域取自不同的列也都静默混用。
              - 需要几种记录共用一串号的，把序列声明在它们的合并实体上，这种写法现有测试已覆盖。
              - 这不是 (c) 里否掉的「用约束消除编码的歧义」：编码对任意字符串都单射，这里拒绝的是两条声明声称拥有同一个东西，拒绝的理由在声明里看得见。
            - **计算的上下文**：序列的绑定可以碰自己声明的那个名字下的计数器，别的计算一律不能，包括应用的计算在自己的上下文里调用 `ScopedSequenceHandle::reserve_sequence_range_in_tx`（TR-070）。不开放整个计数器键族。
            - **区间预留**（`reserve_sequence_range`、`ScopedSequenceHandle::reserve_sequence_range`，TR-072、TR-071）：调用方给的规格须等于 schema 里声明的那一条，否则在写之前失败关闭；写入以那条声明为属主，经同一处规则。任务文件 P-1 保留它们，凭的就是「写集由声明确定」，照调用方自带的规格推进不满足这一条。改成只收序列名也满足本条，由实现定，签名变化照契约 1 B (5)。
            - 迁移的播种（`seed_scoped_sequences_in_tx`）从已编译的 schema 取规格，键经同一个编码函数；是否调用规则归第 (6c) 步。
            - 试跑：上面每一处来源各跑一次，两库；序列涉及的既有测试文件里，除下面三个之外不改就通过。
              - `src/core/accepts_manual_value_test.mbt`（第 (6a) 步锁定）：三条声明同用 `seq` 一个名字，两个测试块因此报 `DuplicateName`；各取不同的名字，断言不变（复评 c51 更正：第一次提交漏跑了 `src/core`，写成两个文件）；
              - `execution_contract_wbtest.mbt` 一处旧键字面；
              - `v2_sequence_range_and_realtime_timer_test.mbt` 的区间预留一块，用了 schema 没有声明的规格：能声明的改为声明在宿主上；作用域为空的规格编译本来就拒绝，它的几条断言随「未声明的规格被拒」改写，按契约 3 第二类裁定。
          - **N-68 的裁定：取无歧义的编码，不取「解析后的 id 全集不得互为前缀」。** 两种都能使命名空间不相交，按正确性比：
            - 约束的办法把存储编码的歧义变成对声明的全局约束。显式 id `global` 会因为任何一个 `Global` 目标的默认 id 而被拒，拒绝的理由在声明层面看不出来。约束还要在每个解析 id 的位置（编译、钉住 handle 与异步定义的 id）都检查一遍，以后每加一个键族都得记得它。
            - 编码的办法把歧义消在编码处，一处给出，(a) 的核对也由同一个函数定义；状态机的键现在在两个包里各拼一次，也随之合一。
            - 代价是持久化的键要变。按负责人的判据，迁移成本不作否决理由；不能接受的只是静默丢状态，由上面「失败关闭或改写」一条排除。
            - N-66 (4)(c) 原来的理由「会改写已持久化的状态」用了负责人排除的判据，主 agent 已在 N-68 自认。
    - **P2（行为，探针）。** 规则的红转绿探针至少包含契约 1 A 类第 (5)–(8) 段，以及上面每一种由调用方选定的部分各一条红测试和一条正对照（按声明写入仍成功）。
  - **回测（判别力）。** 在本提交上，把「规则」换成现有的 5 个属主检查跑 P1（F-18，`p1-backtest-output.txt`）：
    - 报出 9 个，含 E1、E4 与 F-16 的位置；
    - 带属主检查的 12 个是停止点，不报。
    - P1 报不出的是 E3：它在停止点里，检查存在、只是不看内联外键列。这一类由 P2 的「列」一条覆盖。
    - 同理，P1 的粒度是声明，不是分支：停止点的一个分支问了规则、另一个分支没有问时，它也报 0（第 53 圈 B 路验收者实测，账本 N-112 (3)）。改动停止点的步，「P1 为 0」之外还要逐分支读过停止点。
    - **验证限度：先写后问。** 停止点里规则在写之后才被调用时，P1 仍报 0，P2 的探针也全过（反例 V3；原因应是被拒的写随保存点退回，这一句是读码推断）。这一点靠读码：`M4` 上现有的停止点都读过，都是先问后写（N-263 (4)）。改动停止点的步要再读一遍次序。
    - 第 16 圈卡片 1 与第 18 圈卡片 2 是生命周期后果，不在请求里，由附录 F 及其穷尽判据覆盖，已锁定。
    - 六处历史发现都有一项覆盖。
  - **对归类的作用。** 计算族保留行的依据引用 P1 的输出行、P2 的探针编号与附录 F 的行（契约 1 C 类「计算族保留行的依据」），各行只在命令给出的事实上不同，可按孪生行计。
  - **理由。** 「实际写入宽于守卫或依据所指」已累计七处，c16 起两次返工都出在这一机制上。逐行读方法体在首验拦不住它；任务文件「复现与结构性修改」要求重复推导改为单一权威、可独立确定的结构性质用判定器机检。
  - **依据。** P-4 补充结论五、七；任务文件 P-16。
  - **被否的替代。**
    - 维持逐方法检查、逐行裁定：不消除这一机制，每个保留行仍要读方法体。
    - 在存储层统一检查：存储层不知道当前属主，`ERStorage` 的写方法也被交互与框架写调用。
  - **若它错了。** 某个内建计算有合法的写落在允许集之外、又不是生命周期后果：按 R-11 的分支处理。
- **D-20 按描述符取载荷的只读入口的签名（主 agent 依任务文件 P-15 代定，2026-12-21；D-16 (iii)「签名」一条指定由主 agent 在 M-03 第 (3) 步派发前选定）。** (i) **签名。** 在 `storage` 包新增 `pub(all) suberror ExternalBlobReadError { NotFound(uri~ : String); Store(StorageError) }`，并经根门面重导出，使应用能写出它的名字；`pub async fn ERStorage::read_external_blob(Self, ExternalBlobDescriptor) -> Bytes raise ExternalBlobReadError`；`pub async fn Controller::read_external_blob(Self, @storage.ExternalBlobDescriptor) -> Bytes raise @storage.ExternalBlobReadError`，后者只转发前者。类型名、方法名、参数与返回类型以此为准；派生的 trait、文档注释与形参名由实现定。(ii) **语义。** 结果是该 `ERStorage` 所持存储的 `get(descriptor.uri)` 返回的字节；没有绑定存储、或存储在该 URI 下没有载荷，报 `NotFound`；存储自己的 `get` 报错，包成 `Store`。入口不绑定存储（不经 `ensure_blob_store`），不交出存储，不要求能力。它不核对 `sha256` 与 `byte_length`：读取时的完整性校验是另一项能力，会改变应用自带存储的既有行为，登记为 OOS-17。(iii) **为什么是两个方法而不是一个。** D-16「签名」第 4 条要求经钩子参数拿到 `ERStorage` 的代码也能读，所以入口在 `ERStorage` 上；M-03 第 (2) 步之后只持有 `Controller` 的代码取不到 `ERStorage`，所以 `Controller` 上另设一个转发。(iv) **被否的选项与依据。** 返回 `Bytes?`：不满足「签名」第 1 条的类型化错误。只读视图类型：第 2 条要靠「以后不给它加返回存储的方法」这一约定成立，编译器不保证，还多出一个要进人口的类型与访问器。拆分只读 trait：改动应用要实现的开放 trait，父 trait 对象能否转回可写对象未验证。给 `StorageError` 加变体：在副本上试过，`--deny-warn` 下 4 处穷尽匹配中断，其中 3 处在既有测试文件里，契约 3 没有这类改动的位置。`Controller` 的入口改抛 `RuntimeError`：`RuntimeError::Storage` 只包 `StorageError`，要给 `RuntimeError` 加变体，同样打断穷尽匹配。(v) **写进设计之前的试跑（第 6 节「新定义先试跑」）。** 在 `b536eba` 的仓库外副本上加入本签名：`moon check --deny-warn` 在 native 与 js 上通过；`moon info` 后新增的 `.mbti` 行是上述 1 个类型与 2 个方法，其中不含 `kernel`、`ExternalBlobStore`、`put`、`delete`（`evidence/d20/signature-trial.txt`）。「签名」五条是否成立由 M-03 第 (3) 步验收者按 D-16 判定，本条不预判。**更正（主 agent，2026-12-21，第 28 圈）：** 上面的试跑副本没有包含 (i) 要求的根门面重导出，`signature-trial.txt` 只比对了 `storage` 与 `runtime` 两份 `.mbti`；所以实际新增的公开行比这里列的多一行，即根门面 `.mbti` 里的 `pub using @storage {type ExternalBlobReadError}`。这一行第一次编译是在 A 路的步提交 `a23bfa2`（分支 `claude/charming-noyce-71b73c-lane-a`），由第 28 圈 A 路验收者复验。依据：任务文件 P-15；事实取自 `evidence/process-review-1/m03-steps-2-3-facts.md` 第 4 节。

## 4. 风险清单

| 编号 | 不确定的量 | 依赖它的决定 | 消除方式与分支 | 状态 |
|---|---|---|---|---|
| R-01 | 工具链是否有「对本模块其它包可见、对模块之外不可见」的机制，且在真实树、两个后端和完整门禁上成立 | D-01、D-03、D-04、D-07 | 立项期义务。玩具模块正反对照、真实树上的组合攻击与钩子攻击对照、两条全树切片的完整门禁（F-2 至 F-7） | 已退休 |
| R-02 | 现有声明能否替代审计回调的同事务写 | D-06 中审计两个方法的处置 | 立项期义务（P-3）。结论为不能完整替代，已交回负责人并得到「仍关闭、缺口另立任务」的决定（F-12） | 已退休 |
| R-03 | H-1 至 H-4 其余 36 格的结论 | D-07 中原子写不进入 `TestWriter`；REQ-06 是否适用 | M-01 第 1–3 步。分支：H-3 复现→M-06 按 P-7 (a) 实现并交红转绿证明；H-3 证伪→REQ-06 不适用，台账记 `refuted`。H-2、H-4 无论结论如何，所在写面都按 D-06 删除，复现的按 P-13 的形态留证；`ActionWriteContext` 上复现的格子按 P-9 记 `open` | 已退休（第 5 圈，M-01 完成：42 格全部复现；H-3 走 M-06 分支，`evidence/cycle-5/acceptance/03-probes-baseline-and-head.txt`） |
| R-04 | `TestWriter` 搬移后，既有测试能否只替换调用、不改别处就通过 | D-07 | M-05 第 1 步在 `runtime` 包的测试上先跑通。分支：出现必须改别处的测试→该测试转入第二类逐个裁定；同一原因超过 5 个→提请复评 | 已退休（第 40 圈：M-05 第 (1b) 步只替换调用，第 (5) 步方法体原样搬入后完整门禁通过、测试数不减；`evidence/cycle-39/lane-a/acceptance.md`、`evidence/cycle-40/lane-a/acceptance.md`；验收者交主 agent 定退休时点） |
| R-05 | 人口派生的精度：汇点追踪脚本不识别 `impl … with` 的方法边界，`.query(` 里的 DML 只粗查，经闭包传递的调用看不出 | 契约 1 的 B 类覆盖 | M-02 第 1 步。做法：汇点调用点以 `rg` 对汇点名的原始输出逐条归到所在函数并人工核对边界；另从八份 `.mbti` 反向列出签名里出现句柄类型的全部公开符号，两路对照。分支：两路不一致的成员补入人口并重跑 | 已退休（第 25 圈：M-02 已完成，收口提交上派生复跑 162 段与第 23 圈逐段相同）。复评 c32 查到一处漏行：调用边不识别经 `pub using` 导入的名字的非限定调用，漏了 `ManagedRuntime::settle_external_process`（N-48）。定义已补（契约 1 B (5)「经 `using` 导入的名字的调用算调用边」）。按补后的定义重跑：普查覆盖根包全部非测试文件与 `fnalias`，得 3 处调用、1 个新增成员。补行 HX-131 在 M-03 B 批，完整重新派生在 M-07 第 (2) 步。不重开 |
| R-06 | 第二类测试的数量与单个裁定成本。立项按划分规则在基线上估得约 100 个单元（`Controller` 与受管运行时 55，事务作用域 27，审计回调 14，原子写 4），接收者按变量名近似；试裁了 5 组断言（`evidence/d0/c-class-trial/`），一个单元里常有多组需要裁定的断言 | 契约 3 的 C 类；M-05、M-06 的步数 | M-01 第 4 步交原子写两个文件的全部裁定作校准；M-05 与 M-06 的第 1 步由编译器报错取得精确人口并套用划分规则。分支：第二类单元数超过 150→提请复评修正 `C` | 已退休（第 55 圈：M-01、M-05、M-06 的第二类单元约 101 个，低于 150 的界线，账本 N-176 (1)） |
| R-07 | (b) 类加闸的调用点规模；`ComputationContext` 十七个写方法逐个归类的结果；D-11 的目标校验波及的既有夹具能否在不削弱断言的前提下改成如实声明（立项实测：两个夹具，一个补一行声明即通过，另一个还要改夹具，见 F-10；D-12 不波及既有异步测试，D-13 (i) 波及 1 个测试，见 F-15、F-16） | D-04、D-11、D-12、D-13；M-04 的步数 | M-02 归类给出名单；M-04 第 1 步实测调用点。分支：归类为加闸的方法在内核之外的包的测试回调里被用作被测对象→转入第二类裁定（复评 c36 释义，账本 N-51 (A)：「内核之外的包」指根包。七个子包与 `internal/*` 是内核各包，它们的测试是内核自己的测试（F-10、D-11 的用语），即使测试里实现了 handle 或钩子，用的也是模块之内的入口；根包是门面，它的测试从应用的视角调用内核。触发要同时满足：单元在根包；调用在测试实现、交给内核调用的 handle、钩子或回调体里；加闸符号是被测对象。在第 36 圈的 21 处上得 1 个单元，即第 36 圈两份判定的窄义；按「整个模块都是内核」的宽义得 0，作为反例。子包里回调体内的调用（如 `src/async_computations` 测试里的 `set_internal_state`）不触发。根包里不在回调体内的直接调用不触发。触发的单元按契约 3 C 类「加闸、未删除的符号」一条处置）；出现状态机之外的自报目标宽于绑定目标的情形→逐种写明它由哪条声明推出，写不出的按缺陷处理；出现 `target()` 之外的自报值参与写入授权→与属主同样钉住并补对照（复评 c16：已触发，`auto_create_host` 与 `KeyEquiJoin`，F-17 的 E4，处置为 D-11 (iv)）；第二个夹具改写后必须改断言才能通过→提请复评；异步定义自带的任务表名或 id 与 schema 记录的表同名，或与对应绑定的 `async_config` 不一致→在 M-04 第 4 步按失败关闭处理并补对照（立项期未做实验，D-12；复评 c44：两半都已触发，第 4 步没有执行，改由 M-04 第 (5a) 步执行，不变量与边界见 D-12 A1） | 已退休（第 55 圈整体核对：管道符号都已加闸，两个夹具在 M-04 第 (3) 步裁定） |
| R-10 | 事件通道的规则：handle 经 `Mutations` 一类输出交给内核的事件，按什么判据才算「只改动声明的目标」。立项试过「事件的记录等于目标的记录」，被 36 个测试证伪（F-16） | D-13 (iii)；M-04 的步数 | M-04 第 (2b) 步（复评 c20 指定在 M-02 第 10 步，复评 c23 移入 M-04）读清三个事件变体：内建计算在哪些情形下报告别的记录的事件，以及每种事件能经哪些钩子（发件箱、定时触发、外部过程）引起框架表的写；M-04 第 5 步提出判据并在全树上运行。分支：存在一条全树通过、且能拒绝伪造事件对照的判据→按它实现并交红转绿证明；判据需要改写内建计算才能通过→提请复评；读下来事件只驱动下游重算、不构成对任何存储对象的写→在 M-04 第 (2b) 步的事实表里写明，归类在 M-04 末的裁定步按契约 1 的 C 类独立裁定（复评 c23 由「在 M-02 归为保留」改）。**复评 c42：** 第 43 圈的试跑落在第一条分支；形态定为 D-13 (iii)：只用内核记下的事件，回传通道删除，不是比对。改写内建计算只是删去返回处的载荷，不改它们的逻辑，有补量的逐条证据，不触发「需要改写内建计算」一支。第 (5b) 步验收接受时退休 | 已退休（第 (5b) 步接受；第 55 圈 `outsiders.sh` 的 `50` 段 15 例照预期） |
| R-11 | D-19 的允许集是否装得下内建计算的全部合法写：有没有内建计算按声明合法地写了绑定目标之外、又不属生命周期后果的对象（复评 c20 登记；F-17 的 E3 全树证据表明内联外键这一类没有，其余类未查） | D-19；M-04 的步数 | M-02 第 8 步给出写声明清单，M-04 第 (2a) 步给出各声明的请求种类（复评 c23 由 M-02 第 9 步移入）；M-04 第 (6) 步实现规则后在全树上运行。分支：全树通过→按 D-19 交 P1、P2；有测试因合法写被拒→逐种写明它由哪条声明推出，能推出的并入允许集的求法，推不出的按缺陷处理；需要改写内建计算才能通过→提请复评 | 已退休（第 55 圈：规则在全树上跑通，P1、P2 在 `M4` 上成立） |
| R-08 | 根门面撤掉 `with_transaction`、`StorageTransactionScope` 的重导出、`Controller` 少了直写方法之后，`README.mbt.md` 的可执行示例与文档句子要改多少 | REQ-08；M-03、M-05、M-06 各加闸或删除步的范围，M-07 的步数 | 可执行示例：编译器在加闸或删除符号的那一步报出调用点，在同一步按契约 3「可执行文档」一条改写。M-03 第 (2) 步实测 2 处，见复评 c25 合跑（`evidence/cycle-26/review-c25/`）；M-05 第 (11) 步与 M-06 按编译器报错取数。文档句子：M-07 第 1 步一次性检索取数。（复评 c25 改：原来全部放在 M-07 第 1 步，但示例在加闸的那一步就编译不过。） | 已退休（第 56 圈：文档在 M-07 第 (1) 步改完并接受，账本 N-301、N-306；PR 34 开出，指向 `main`，未合入） |
| R-09 | 存储写方法加闸的调用点规模：立项测了约 43 个方法中的 2 个，共 447 处，几乎全在测试里；其余未测 | D-03；M-03 的步数 | M-03 第 1 步用 F-6 切片二的编译器驱动脚本实测。分支：反向还原后与基线不同的测试文件转入第二类；这类文件超过 10 个→提请复评 | 已退休（第 34 圈，M-03 完成：契约 3 B 类的反向还原在 `9043118` 上与基线不同的文件 3 个，即 `README.mbt.md` 与 M-01 的两个第二类测试文件（与按 M-01 规则在 `254b1e4` 上的结果相同），未超过 10；输出与第 28 圈 A 路逐字节相同，`evidence/cycle-34/acceptor/02-checks.txt` 第 7 节） |

## 5. 验收契约

### 契约 1：交互之外不再有内核提供的不透明基础事实写入口（核心目标 1）

- **人口的权威来源。** `moon info` 生成的八份非内部 `pkg.generated.mbti`（公开符号全集）与 `src/**` 中不以 `_test.mbt`、`_wbtest.mbt` 结尾的源码（调用关系）。写汇点为：`ERStorage` 的写方法（名单从 `src/storage/pkg.generated.mbti` 取并写进人口文档）、`src/runtime/row_insert.mbt` 的五个助手、`driver` 与 `storage` 两个包之外的 `.execute(`、含 DML 的 `.query(`。人口成员有四种行：从汇点调用点追到的公开符号——从每个调用点的所在声明沿引用关系向上求闭包，闭包穿过公开声明继续、跨包继续，闭包里每个公开声明各成一行（REQ-01「全部公开符号」取字面；遇到第一个公开符号即停的读法会删掉 Task 点名的成员，如 `ManagedRuntime::create_fact`、`reserve_sequence_range`，不采用，复评 c6，`evidence/cycle-7/review-c6/verification.txt` 第 1 节）；签名里交出句柄的公开符号、公开字段与开放 trait 方法——句柄类型是 `ERStorage`、事务连接、driver、可写上下文，再对公开包装类型闭合：某个公开类型的公开可读字段或枚举变体的载荷在值的位置（任何函数类型之外，含 `Option`、`Array` 等包装）持有集合内的类型，该类型并入集合，迭代到不动点；`Controller` 按 D-05 不并入，它的公开方法在汇点追踪里逐个成行，`Controller.storage` 单独成行（第 6 圈卡片 1；本树上的不动点是基础类型加 `AsyncReturnContext`、`AsyncCleanupHookContext`，同上第 3 节）；内核代为调用加闸符号、代为决定写入对象的位置——`Cap::mint()` 的每个非测试调用点、调度器 handle 的每个来源、给计算上下文定属主的每个位置，各由一条检索命令派生（F-15）；计算把结果交给内核应用的每个输出变体（`ComputationOutput`、`AsyncComputeOutcome`、`AsyncReturnApplyResult`）。
- **汇点集与句柄基础集按派生定义（复评 c10）。** 上一条列举的写汇点与基础句柄类型是立项时手列的。第 6 圈卡片 1、第 9 圈卡片 3，以及本次复评查到的大对象存储，都出在这一点上（`evidence/cycle-11/review-c10/verification.txt` 第 3–7 节）。自本次复评起，两者按下列定义取得，人口文档第 0 节写出派生命令与结果：
  - **汇点集**：内核里改动持久化的基础事实数据的全部调用。
    - 除 S1–S4 外，九份 `.mbti` 中的每个开放 trait 逐个列出，写明它能否改动持久化数据。能的，其改动方法的非测试调用点进入汇点集。
    - 本提交上至少有 `ExternalBlobStore` 的 `put`、`delete`。基础事实列在 `ExternalBlobRef` 存储形态下只存描述符，载荷只在大对象存储里，内核不解引用（同上第 6 节）。
  - **句柄基础集**由两部分组成：
    - 上一条中能改动持久化数据的 trait 及其公开实现；
    - 3.1 各行的接收者类型，即有方法到达汇点的类型。
  - **排除。** `Controller` 按 D-05 排除。其余类型要排除，须写出与 D-05 同形的理由：
    - 它在九份 `.mbti` 里的每个交出位置都由命令列出，含返回值、公开字段、回调参数；
    - 经这些位置拿到的对象，其写只能经该类型已成行的方法；
    - 这些行的依据考虑了经这些位置拿到的内核持有的实例。
  - **闭合。** 基础集再对公开包装类型闭合，到不动点。
  - **范围判定。** 大对象存储的载荷算不算本项的基础事实写，是范围判定，由主 agent 依 P-15 在归类这些行之前定出并登记。这一判定不影响这些行进入人口。
  - **写能力的判定口径（复评 c10 续答）。** 开放 trait 的方法经实现方自身持有的状态，或经参数里句柄基础集的类型，能改动持久化的基础事实数据，即为「能」。理由：
    - 上面句柄基础集的第二部分取 3.1 的接收者类型，不区分写经 `Self` 还是经参数。42 个内建计算 handle 实现就是只经参数 `ComputationContext` 到达汇点的。
    - trait 一侧若只认经 `Self` 的写，实现同一 trait 的类型会因闭包看不看得见而一进一出。
    - 人口宁可多收；持有它是否就能写，由归类判定。
    - **两种「能」分开处理。**
      - 只经参数能写的 trait，只进入句柄基础集，不给汇点集增加调用点。它的写落在参数类型自己的汇点上，已由 S1–S5 追踪。内核把句柄交给实现方的位置，是开放 trait 方法参数的交出行。
      - 经 `Self` 能写的 trait，其改动方法的调用点按上面「汇点集」一条进入汇点集。
  - **改绑（复评 c10 续答）。** 非测试代码中对字段的赋值，字段的声明类型含句柄基础集的类型，且公开调用方能借它把一个已经绑定的句柄换掉，即为改绑点。
    - 换上的值是调用方给的还是内核新建的，不影响判定。实测中换上的就是内核新建的空存储（`set_blob_store(None)`）。
    - 改绑点的所在声明，沿引用闭包到的公开符号各成一行；已在人口里的标在原行。
    - 理由：替换内核对象持有的可写句柄，会改变内核此后经它写入或解析基础事实值的去处。实测 `Controller::set_blob_store` 使既有描述符经内核解析不到载荷（`evidence/cycle-12/review-c10-reply/verification.txt` 第 1、2 节）。
    - 不算改绑的赋值，各须写明为什么换掉也不丢基础事实值。本提交上有三处：
      - `ERStorage::ensure_blob_store` 只在未绑定时赋值，不换掉已绑定的存储（`src/storage/blob_store.mbt:473`–`:483`）；
      - `ensure_scheduler`、`reset_scheduler` 换掉的调度器由内核按注册表重建，调度器不持有基础事实值；改路由不改写集，见 OOS-11。
    - 往集合里登记钩子不是改绑：登记的对象收到句柄的位置，已是开放 trait 方法参数的交出行。
- **信任基。** `.mbti`、MoonBit 编译器、`scripts/ci.sh`。
- **未知即失败。** 汇点调用点没有落在任何一行的、成员没有归类的、归类理由写不出声明与写集来源的，都使契约失败。
- **残余容忍。** 0（P-8）。
- **B 类：覆盖与关闭形态。** (1) 汇点调用点的 `rg` 原始输出条数等于人口文档中登记的调用点条数。登记的条数是 `0a81e35` 上的。此后的提交上（复评 c56），调用点由派生命令从源码重新取得，不与附录 A.1 的条数相比；判据改为：派生用的调用点就是检索的全部输出，沿它们向上到达的公开符号没有行的 0（`whole-check.sh` 第 3、4 项）。
  - **处置。** 每个「本项关闭」行的归类栏写明处置，取「删除」「改为私有」「加闸」「保留」之一，可由一条命令按处置提取（复评 c10；第 10 圈验收记录「不阻塞的记录」第 2 条）。
    - **取哪一种（复评 c14，统一 D-03、D-16 (ii)、D-17 (i)）：**
      - 删除：决定去掉这项能力本身（P-2、D-06），或该符号在全仓没有任何调用方——测试与可执行文档里的调用也算，同样处置为删除的符号对它的调用不算（D-17 (i)：`ERStorage::set_blob_store` 只被 `Controller::set_blob_store` 调用）；
      - 改为私有：决定点名的（D-03 的 `Controller.storage`）；
      - 加闸：其余按 P-4 关闭为「模块之外不可调用」的符号；
      - 保留：见 (3a)。
    - 理由：P-4 的判据是模块之外能否调用，加闸已经做到。一个有调用方的符号在模块内承担一个角色，它的可见性按角色定，不按当前调用点落在哪个包定：`ERStorage` 的写方法是内核各包组合事务写入所用的存储原语，非事务形式与 `_in_tx` 形式同属一族，其中 25 个 `_in_tx` 形式有 22 个被别的内核包调用。所以只被测试调用、或只被同包调用，都不把加闸改成删除或改为私有；没有任何调用方的符号没有角色，留着它（即使加闸）只是保留一项没有用途的能力。本提交上 79 个「本项关闭」行都符合这一条（`evidence/cycle-15/review-c14/verification.txt` 第 4 节）。
  - (2) 处置为删除或改为私有的成员（如 G1 的方法、`Controller.storage` 字段）在八份 `.mbti` 中检索不到。
  - (3) 处置为加闸的成员在 `.mbti` 中的签名含 `@kernel.Cap`；`TestWriter` 的取得方法含 `@test_support.TestCap`。
  - (3a) 处置为保留的成员，指符号保留、它交出的写由别的行的关闭消除的那些。要求：
    - 依据列出的每个前提行都是处置为删除、改为私有或加闸的「本项关闭」行，并在同一提交上通过 (2) 或 (3)；
    - 该成员本身不删除、不加闸，签名与依据所引的决定一致；
    - 归类结论在处置清单写明的裁定步（前提落地的里程碑末）作为带前提的行重新裁定（复评 c20；原为 M-07 第 (2) 步）。
    - **消费者被判为保留时（复评 c30，账本 N-44 (3)）。** 前提只能是关闭行。句柄行的某个消费者（C 类「前提随结论」）若在它的裁定步被判为保留类，例如「由声明驱动的框架写」，它就不是 (3a) 的前提：经它剩下的写属于它的类。
      - 这时该句柄行按「只交出句柄」一条，归剩下的写所属的类，依据引用该消费者，不再是「本项关闭（保留）」。
      - HX-080 与同形的 HX-001、HX-081 在 M-04 末按 TR-071 的裁定写成两种之一；TR-071 先于它们裁定。
  - (2)(3)(3a) 在各里程碑只核对处置或前提在该里程碑落地的行，M-07 终验时对全部「本项关闭」行核对。
  - (4) D-02 的五种泄漏形态在八份 `.mbti` 中检索为 0，对 `@test_support.TestCap` 与由它换来的 `TestWriter` 同样。(5) `git diff e225a67..HEAD -- 'src/**/pkg.generated.mbti' src/pkg.generated.mbti` 中新增的每一行 `pub` 都在人口文档里有一行说明。复评 c25 补两点：
    - **名字提取。** 取数命令从新增行取名字时，要能取出自由函数与泛型函数的名字。第 25 圈的命令取不出 `pub async fn[T] with_transaction(`，会把它报为缺失（`evidence/cycle-26/review-c25/06-new-pub-extraction.txt`）。对照：这一行对到 HX-043。
    - **名字提取的现行规则（复评 c30，账本 N-38）。** 新增行按 `^pub[ (]` 取，`pub(all) suberror` 一类也算。名字取三种写法：`pub (async )?fn(\[…\])? 名(::名)?(`；`pub using @包 {type|trait 名}`；`pub(…) suberror|struct|enum|type|trait 名`。命令是 `evidence/cycle-28/lane-a/06-new-pub-lines.sh`，同时检索两个人口文件。
      - 反例：第 27 圈的命令在 `a23bfa2` 上把根门面重导出一行报为缺失，也不计 `pub(all) suberror`（`06-new-pub-lines-cycle27-command.txt`）。
      - 本提交上 55 行新增，缺失 0（`evidence/cycle-31/review-c30/02-new-pub-head.txt`）。
      - 重导出不另成行，依据是 `population.md` 第 1 节原句。
    - **只因 B (5) 成行的行（复评 c30，账本 N-37）。** 新符号若不到达汇点集、不交出句柄基础集的类型、不在 F-15 的三份清单与输出变体里，它就不是 REQ-01 人口的成员，在附加文件里只是一行说明。例如 M-03 第 (3) 步的 HX-128–HX-130。
      - 归类栏写「非人口成员」，依据写出它不到达汇点、不交出句柄的事实与命令；处置栏写「不适用」，不计入未归类数。
      - 是否成员由 M-07 第 (2) 步的重新派生确定。派生把它产出为成员的，在 M-07 第 (3)–(5) 步照常归类。
      - 理由：REQ-01 要求归类的是写入口人口的成员。B (5) 是新符号不漏进人口的覆盖核对，它要求的是「有一行说明」。
    - **测试支撑入口的行（复评 c36，报告二第 2 节第 6 项）。** `TestWriter` 的写方法到达写汇点，不属上一条。它们在 M-05 第 (1a) 步的 `population-additions.md` 各一行，归类写「测试支撑例外」，处置写「例外（P-5 (b)）」，依据写这一例外的边界，各项由命令或编译器核对：所在包在 `internal/` 下，模块之外不可导入（R-01）；取得方法的签名含 `@test_support.TestCap`（B (3)）；只有 `runtime` 在主导入块导入它（B (6)）；B (4) 对 `TestCap` 与 `TestWriter` 检索为 0；每个写方法与被删的直写方法同名同参。方法体在 M-05 第 (5) 步是被删方法体原样搬入，由 `evidence/cycle-40/lane-a/acceptor/body_cmp.py` 在该步的提交上核对。此后的差异逐条写在 HX-133，不再以那条命令判定（复评 c56）。不计判断；M-07 第 (2) 步重新派生时这些行按本条，不重新归类。
    - **D-12 新增的四个符号（复评 c36，报告一 #7）。** 两条条文给出不同的裁定步：本条「新符号的行」指向 M-07 第 (3)–(5) 步，C 类「M-04 末：计算族」把处置依赖 D-12 的行放在 M-04 末。按后者，它更具体：`register_declared_computation` 是调度器 handle 的一个来源（F-15 的清单），处置依赖 D-12。四行在 M-04 第 (4) 步补进 `population-additions.md`，在 M-04 第 (8) 步裁定，计入第 7 节的 J。`population.md` 第 918–921 行写的「M-04 第 3 步」是旧步号，指现在的第 (4) 步；该文件已锁定，不改。
    - **新符号的行。** M-02 之后新增的公开符号（例如 M-03 第 (2) 步的 storage 访问器、第 (3) 步的只读入口）登记在单独的文件 `population-additions.md`，表头与 `population.md` 第 3 节相同，编号接在 HX-126 之后，每行写明它取代或派生自哪一行、它的处置；加闸的处置由契约 1 B (3) 判定。`population.md` 不改：它的生成命令（`gen_population.py` 与本文件逐字节比对）与处置核对（`disposition.py check` 断言 416 行）都按锁定的内容写，往里加行会使两者失败。B (5) 的取数命令同时检索两个文件；复评 c25 的试跑：只检索 `population.md` 时访问器报缺失，加上一行假的附加行后对到该行（`evidence/cycle-26/review-c25/13-newpub-trial.txt`）。M-07 第 (2) 步重新派生时，附加文件的行按新增行处理。
    - **经 `using` 导入的名字的调用算调用边（复评 c32，账本 N-48）。** M-02 的调用边表 `all-edges2.tsv` 把 `pub using` 列表里的名字记作调用点，不记经这些名字的非限定调用，因此漏了 `ManagedRuntime::settle_external_process`。人口的定义补这一句：非测试源码里经 `using` 块或 `fnalias` 导入的函数名，在导入包的非测试文件中的非限定调用，算一条调用边，指向被导入的函数。
      - **按补后的定义重跑。** 这一机制的人口重跑由普查命令给出：`evidence/cycle-33/review-c32/using_census.py`，输出在同目录 `03-using-call-census.txt`。
        - 它解析每个 `using` 块的全部名字，在导入包的全部非测试文件里找非限定调用，也检索 `fnalias`、`traitalias`。
        - 在 `0a81e35` 与 `49bba66` 上结果相同：`using` 只出现在 `src/facade.mbt`，没有 `fnalias`、`traitalias`；非限定调用 3 处，新增成员 1 个。
        - 这个成员在 `population-additions.md` 补为 HX-131（M-03 B 批）。
      - **其余边不变。** 补的这一句只给调用边加边，不删边；加的边只在这 3 处。所以其余行的成员资格不变，不必重跑整个派生。M-07 第 (2) 步的完整重新派生照补后的定义做，以 HX-131 为正对照。
  - (6) 除 `runtime` 外没有包在主导入块导入 `internal/test_support`。(7) 代调用方调用加闸符号的形态。本检查只管条数与机械分流：非测试、非内部包里 `Cap::mint()` 的调用点清单是存于 `evidence/` 的派生表，条数与检索的原始输出相等（复评 c36 改，账本 N-50：原句要求每个调用点是人口文档的一行，而 `population.md` 已锁定，第 36 圈的提交上已有 358 处，`evidence/cycle-37/review-c36/03-census.txt` 第 1 节；复评 c25 已把它读作机械清单）；从每个调用点沿调用关系上溯到最近的公开且不带能力参数的函数（所在函数自身带能力参数的到此为止），这些函数各应是人口文档里的一行，在 `population.md` 与 `population-additions.md` 里都找不到的，按 B (5) 补行。上溯命令在 M-04 第 (2a0) 步构建并在该步提交上运行，对照是：在副本里给一个公开函数加一处铸造并把调用方的参数转交加闸符号，命令应报出它；M-04 第 (8) 步首步在 M-04 实现完成的提交上重跑（第 35、36 圈验收记录交来的铸造点所在函数，如 `Controller::build_source_map`，在这次重跑里取得）；`@kernel.Cap` 在非测试、非内部包里除调用实参与函数参数声明之外的出现为 0（字段、局部绑定、闭包捕获都会让铸造不出现在调用点清单里；草稿切片上是 5 行参数声明、其余 0，`evidence/d3/08-cap-positions-and-hard-delete-callers.txt`）。上溯到的每个公开函数是否把调用方选定的写入对象转交给了加闸符号，是语义裁定，走 C 类：按 P-1 的口径 (a)，被写的对象必须来自 schema 声明或在调用加闸符号之前对照过声明，判不过的为缺陷。同一检查覆盖 F-15 的另两份清单：调度器 handle 的来源与给上下文定属主的位置，各自的检索命令与条数写在人口文档里，条数与原始输出相等。
- **A 类：模块之外的对照。** 按 D-08，外部模块中的九段攻击全部失败，前四段是 `moon check` 失败且报错位置在攻击者的代码里：(1) F-5 的组合直写（自造句柄、自开 driver、`with_transaction`、`create_in_tx`）；(2) F-7 的钩子攻击（实现 `SetupAcceptanceHook` 取得句柄后调写方法），对 `ERStorage` 的每个写方法各写一个调用；(3) 经 `Controller` 的公开字段或方法取存储句柄、driver；(4) 调用任一 G1 方法；(5) F-10 的五条自选属主：直接注册的一条编译失败；经工厂、自报常量假目标的一条 `setup` 报错且目标实体 0 行；自报值随调用变化的一条（第一次报声明目标、之后报别的目标）写入被拒且目标实体 0 行；校验之后改动属性数组的一条（应用自己留着的数组，与包装的 `target()` 交出的数组）内核持有的属主不变；工厂加宽收到的声明目标再自报同样目标的一条校验报错。经 `ComputationContext::new` 自带属主的一条、自建 `Scheduler` 运行自带 handle 的一条都随 D-04 加闸，在 `moon check` 失败；(6) F-15 的两条异步路：自选目标的异步定义经引擎挂接后 `setup` 报错、目标实体 0 行（上下文写与 `SyncEntityRecords` 两种写法）；未挂接的引擎以同名定义应用任务结果时报错、目标实体 0 行；(7) F-16 的硬删除：声明在单个属性上的计算返回只含 `_isDeleted_` 的补丁被拒，宿主行还在。(8) F-17 的三条（复评 c16 补入）：E1、E4 在宿主实体里建行被拒，宿主实体行数不变；E3 的两种情形（没有绑定的关系、另一条计算声明的关系）被拒，没有新连接。(9) D-13 (iii) 的事件通道（复评 c42 补入）：D-13 (iii) (I2) 所列五处载荷，外部模块各写一个交回事件的调用：handle 返回 `Mutations` 带事件、异步计算返回 `SyncMutations` 带事件、异步回写返回 `Mutations` 带事件、批量方法返回事件数组、状态回调返回事件数组。每一个都使 `moon check` 失败，报错位置在攻击者的代码里；外部模块的 handle 经上下文真实建一行，返回非 `Mutations` 的输出，这一行照样传播（下游计数随之变化）。同一外部模块中保留两个应当通过的对照：只经 `Controller::dispatch` 写入；钩子里用句柄做读取。
- **C 类：归类。** 固定人口为人口文档的全部行；全查（P-6）。裁定依据是 P-1 的口径 (a) 及 P-3、P-4 的补充结论：写集（哪些实体、哪些列、哪种变更）由 schema 声明静态确定的入口保留并写明声明与写集来源，取值可以来自调用方。

  **以下两条由复评 c30 恢复（账本 N-45）。** 它们由复评 c20 的第二个提交 `b4ded18` 删去，删除没有记录理由；设计第 6 节、验收记录与 `population.md` 第 (viii)(xiii) 节仍在引用，各批也一直按它们写。原文照 `evidence/snapshots/review-c20/write-surface-closure.md` 第 180–202 行恢复，未改一字。

  **保留行的写集按存储方法实际写入的对象写（复评 c16，F-17）。** 第 16 圈卡片 1 与 E3 说明，逐行读方法体只看到直接调用的存储方法名，看不到它另外写什么。为此：
  - **写集表。** `population.md` 增加一份由源码派生的表，人口 3.6 的每个存储写方法与 S2 的五个助手各占一行。每行写出：
    - 除点名的记录之外还写哪些对象，例如 reliance 级联、连接表、引用方内联外键、补丁里的内联外键属性、大对象存储、幂等表；
    - 每个对象由哪条声明决定，或由哪个调用方参数决定；
    - 出处的 `文件:行`。
    
    这份表是派生，不是归类，由验收者全查，不计入判断上限。
  - **对象一栏怎样算穷尽（复评 c18）。** 第 16 圈卡片 1 与第 18 圈卡片 2 都是对象一栏漏了一类。c16 的派生只按存储方法发出的语句找对象，没有规定穷尽的判据；卡片 2 的对象没有自己的语句，存放在被删行的外键列里。自本次复评起，对象一栏按下面四个来源取并集，每个来源都从权威派生，不手列：
    - **(A) 被写的物理行存放的对象。** 来源是 `table_map` 给物理表登记列的全部位置：实体表的 `id` 与属性（`src/storage/table_map.mbt:352`–`:367`），连接表的 `id`、两端与关系属性（`:631`–`:645`），合并实体与合并关系的判别列（`:1387`–`:1477`、`:2018`–`:2110`），以及登记在宿主实体表上的内联外键列（`:2484`）。实体行插入、改写或删除时，它存放的外键放在本实体上的关系的连接随之新建、改连或消失。
    - **(B) 内核另发语句写的对象。** 即 (xiii) 现有的按语句派生：K1–K3、K7、K10 等。另加反向核对：每行可达的每个 DML 调用点（3.6 各行依据已按 `文件:行` 列出，S2 取所转调的行）都归到点名的对象或某个 K，归不到的即为漏列。
    - **(C) 不发 SQL 的副作用。** 即 (xiii)-1 的四个种子。种子是否齐全，对照 S5 在 `src/storage` 里的汇点调用点：只有 `blob_store.mbt:530`、`:553` 两处 `put`，都在 `offload_external_blob_fields` 里；storage 包不删载荷。
    - **(D) 组合。** 转调或组合别的存储写方法的行，对象是它可达的各写声明的对象之并；可达集已由脚本复算。
    
    写成一张决策表：操作（建行、改行、原子写、删行、窗口删、连接操作、嵌套写）×本行的角色（连接表端点、内联外键的宿主、内联外键的目标、reliance 的源端）。每格写出对象种类或「无」，并带 `文件:行` 或使它为「无」的规则出处。回测：在 c16 之前只写点名记录的口径上，(A) 报出 K4（F-17 的 E3）与卡片 2 那一格，卡片 1 的 K1–K3 由 (B) 的语句派生补出（复评 c18 对 SW-027 的八个 DML 调用点做了反向核对，全部归得到点名的行或 K1–K3）；本提交附录 F 49 行的对象一栏逐行按 (A) 核对，报出 SW-027（SW-024 经「同」继承），另有 SW-025 窗口删的对象一栏写「无」，而方法本身不排除做内联外键宿主的实体，排除它的是唯一调用方（`src/runtime/retention.mbt:121`–`:142`），对象一栏应写成带条件的形式。自关联关系（同一行既是宿主又是目标）与以过滤、合并实体名删除，都落在已有的格里（`evidence/cycle-19/review-c18/verification.md` 第 2 节）。
  - **依据引用写集表。** 归为「由声明驱动的框架写」或「保留」的行，依据里的写集按这份表给出全部对象（写法见下面「引用的写法」），并按 D-04「所写对象与写集」分成生命周期后果与调用方选定的值。后者落在属主目标之外时，该行以 D-11 (iv) 或 D-13 (iv) 的修复为前提。
    - **引用的写法（复评 c18）。** 生命周期后果按写集表的行引用，写「附录 F 某行『由声明决定』的全部对象」，不在依据里逐类抄写；依据只写本行自己的部分：点名的对象由谁选、调用方选定的对象是否落在属主目标之外、本行对参数另加的限制。理由：附录 F S2 五行已用这一写法；对象只写在一处，写集表补上一类由声明决定的对象时，引用它的行不必重开。补上一类调用方选定的对象时，引用它的行仍须重开，这是应当重开的情形。已锁定的行不为改写法而改写。
  - **对已锁定行的定向扫查。** 已锁定的、依据里陈述了写集或枚举了剩余写能力的行，按写集表逐行核对。核对出不符的重开该行的依据；标签另有变化的重新裁定。行集由命令取得：归类栏是「由声明驱动的框架写」「内核跨包管道」或处置为「保留」的已锁定行，本提交上 20 行。这一核对是对照写集表的确定性核对，由验收者全查，不计入判断上限；核对后重开的行各计 1 个判断。

  **只交出句柄、自身不到达写汇点的行**，按本任务全部关闭落地之后被交出的对象还剩的写归类（复评 c10 采纳；原为主 agent 对 M-02 第 3 步工作者的回答，写在 `population.md` 第 1 节 (viii)，以本句为准）：
  - 剩下的写属于哪一类，该行就归哪一类。
  - 不剩任何写的归「本项关闭」，处置为「保留」。依据写明符号按哪条决定保留，它交出的写由哪些行的关闭消除。
  - 结论依赖尚未落地的关闭时，依据写成前提，逐条引用人口行。
  - 「剩下的写」按本契约当时的汇点集与句柄基础集枚举。两者扩大时，对已锁定的此类行，就其依据里「只剩读与建表」一类的枚举做定向扫查。

  **交出对象剩下的写分属两类以上（复评 c32，账本 N-47 (1)）。** 上一条只在剩下的写属一类或不剩写时适用。属两类以上时，被交出的类型 T 按本契约「句柄基础集 · 排除」一条处理，即 D-05 对 `Controller` 的做法：类型不并入句柄基础集，它的每个写方法各自成行。
  - **三条理由**，在裁定提交上写出，(1)(2) 由命令给出：
    1. T 在九份 `.mbti` 里的每个交出位置（返回值、公开字段、回调参数、开放 trait 方法参数）；
    2. T 的每个公开方法，要么是人口里已成行的方法，要么不到达汇点集。T 的公开字段若持有句柄基础集的类型，该字段自己成行。
       其余公开字段（数据）交出后可能被调用方改动。对每个这样的字段，找出读同一对象的内核代码，分两种情形：
       - 内核不据以写入；
       - 内核据以写入，但写的是人口里已成行的入口的写，写集（哪些实体、哪种变更）仍由声明静态确定，被改动的字段只提供取值，或在该入口静态确定的几种写之间选一种。这符合 P-1 口径 (a)，不给调用方新的写入对象；这条路径登记为范围外，写明它是否属缺陷。
       两种情形都写明依据（读码位置，能运行的给出探针）。不属这两种的，条件 2 不成立；
    3. T 的写方法所在各行都已裁定，依据考虑了内核持有的实例（构造点、私有字段）。
  - **三条成立时**，T 从句柄基础集排除。只因交出 T 而成行的行：
    - 归类栏写「非人口成员」，依据写三条理由与命令；处置写「不适用」，不计入未归类数。写法同契约 1 B (5)「只因 B (5) 成行的行」。
    - 是否成员由 M-07 第 (2) 步的重新派生确定，派生的排除名单加入 T。
    - 裁定步取 T 的写方法各行中最晚的一个：条件 3 陈述了它们的状态，它们是本行的前提。
  - **任一条不成立时**，T 不能排除，交出 T 的行判未知。不成立的是条件 2 时，人口漏了 T 的写方法，按「未知即失败」补行，补行之后再判。
  - **不在本条之内。** Task 点名的交出行照处置清单：HX-082、HX-083 交出 `Controller`，由 P-4 (d) 与其补充结论四点名为本项关闭。
  - **理由。** 交出行自身没有写。经它能做的每个写都已在别的行上归类，再给它选一个类只是重复那些行的结论；「一行一类」又不允许把两个结论都写上。D-05 已经这样处理写分属多类的 `Controller`。
  - **试跑**（`evidence/cycle-33/review-c32/01-mixed-class-trial.txt`、`02-exclusion-conditions.txt`、`05-post-commit-defer-probe.txt`）。
    - **对象与取数。** 对象是 `0a81e35` 上派生的句柄基础集 50 个类型。剩下的写按处置清单取：已锁定的取归类栏，未锁定的取暂定类别（多为规则 C7 的兜底值），处置为删除、改为私有、加闸的不计。
    - **结果是下界。** `mixed.py` 只匹配 3.1 节里写成 `T::`、`T.` 的行；经 trait 实现到达汇点的方法匹配不到，暂定类别在裁定后也可能变。所以「3 个类型」是下界：裁定步上若有别的交出行遇到多类，照本条判。
    - **三个类型。** 剩下的写分属两类以上的有 3 个：
      - **`PostCommitContext`**：TR-142 交互之内的写；TR-143、TR-144 由声明驱动的框架写。交出行 HX-057。试跑上的情况如下，裁定由 B 批在裁定提交上做，本条不替它下结论：
        - (1) 交出位置只有 `Controller::register_post_commit` 的回调参数一处，另一处是根门面的重导出。
        - (2) 12 个公开方法里 3 个成行，其余 9 个只读（方法体见 `evidence/cycle-32/hx057-facts.txt` 第 (6) 节）。
          - 公开字段 `after_dispatch_context`、`mutations` 是同一个对象，原样放进 `DispatchResult`（`src/runtime/controller.mbt:4062`–`:4108`）。调度器的到期排空在派发之后读它们，据以改写 `_ScheduledTrigger_` 行（`src/async_computations/scheduled_trigger.mbt:3505`–`:3540`）。
          - 探针 05：一个后提交回调只在 `after_dispatch_context` 里写了保留键，排空就把本该触发的定时行改期；对照组（没有回调）照常触发。
          - 被写的是排空正在处理的那一行；照常触发时，还派发这一行的声明以 `target_event_source` 指定的事件源（如有），再写声明以 `on_due_patches` 指定的宿主记录，并传播由此引起的计算（事实更正，账本 N-262 (3)、N-292 (2)）。写集由声明静态确定，回调只提供改期的时间，并在「触发」与「改期」之间选一种。所以这条路径属条件 2 的第二种情形，登记为 OOS-20。
          - `interaction_ctx` 不放进 `DispatchResult`。
          - 第一稿的条件 2 只写了「内核不据以写入」一种情形，依据也只查了 `mutations` 交给钩子的一处，探针 05 推翻了它。现在的条件 2 是看到探针 05 之后改的，这里如实记下。
        - (3) TR-142–TR-144 已锁定，依据写明唯一构造点 `src/runtime/post_commit.mbt:687` 与私有字段。
      - **`ManagedRuntime`**：TR-004、TR-005 交互之内的写；TR-001 由声明驱动的框架写，TR-006 暂定同类。交出行 HX-087。
        - 条件 2 在 `0a81e35` 上不成立：`ManagedRuntime::settle_external_process` 经 TR-019 到达汇点，却不在人口里（N-48）。这是判别力的反例：写没有全部成行的类型被分出去了。
        - 补行之后再判。HX-087 的裁定步是 M-04 末（账本 N-167 改，原写 M-06 末）：本条的条件 3 要求取被交出类型的写方法所在各行中最晚的一步，那是 TR-006 与 HX-131 的 M-04 末；原来的理由（返回的 `ManagedRuntime` 带 HX-082 的字段）只算了一个字段。
      - **`ComputationContext`**：按暂定类别分属两类，内核跨包管道（TR-145、TR-146、TR-148、TR-149、TR-163）与由声明驱动的框架写（12 行）。内核跨包管道按 D-04 处置为加闸，加闸后不计入剩下的写，就只剩一类。所以它落不落入本条，要到 M-04 末这几行裁定之后才知道；交出它的 47 行都在 M-04 末，届时按本条或上一条判。

  **前提随结论：入口行与句柄行（复评 c30，账本 N-44 (1)）。** 上一条规定只交出句柄的行怎样归类；本条规定一行的前提取哪些行。判据是：该行的归类结论本身是否陈述了别的行的状态。「写入对象由谁选定」不是判据。
  - **入口行。** 自身在内核事务里执行、由调度器或别的人口行替它写入的行，例如派发、事件源派发、`setup`、主体擦除、留存维护。
    - 经别的人口行做的写，归那些行。依据只按编号引用它们，并写明本行路径上的写入对象由谁选；不陈述被引行的归类，也不以它作本行归类的理由。
    - 被引行不是本行的前提，本行的裁定步不随它们移动。本行的归类只就本行自己的写作出。
    - 理由：写入对象若由调用方或应用的 handle 选定，开放点在选定它的那一行（注册入口、属主写方法、输出通道），关闭它的修复也在那一行。把它记成每个入口行的前提，会把同一项义务复制到经过它的所有入口行上，并使已锁定的 TR-164、TR-142、TR-001 失去依据。
    - 被引行在后续里程碑被改动、本行依据引用的声明随之变化时，由下文「里程碑末的重裁」与 M-07 第 (2) 步的比对判为重裁，不靠前提移动。
  - **句柄行。** 签名、公开字段或回调参数交出句柄基础集类型的行，按上一条归类。
    - 结论若陈述「经该句柄不剩写」或与之等价，则每个接受该句柄类型、不带能力参数、经它写入的公开函数都是前提；未加闸时，裁定步取它加闸的那一步。下面两种结论都属此类：
      - 「本项关闭（保留）」，按 B (3a) 必然如此；
      - 交出 `ERStorage` 的 P-4 (c) 行，按 P-4 补充结论三「模块之外的钩子不能再用它写」。
    - 只交出事务连接或 driver 的行，剩下的写是原始 SQL（OOS-03、OOS-05），不因别的行关闭而改变，不带这类前提。
    - **消费者名单**由一条命令取得，在裁定提交上重跑：九份 `.mbti` 中参数含 `ERStorage`、`AsyncCleanupHookContext` 或 `AsyncReturnContext`、不含 `@kernel.Cap` 的非 `ERStorage::` 函数，去掉只在回调类型里出现这些类型的函数（那是交出位置）。另核对这些类型出现在参数里的开放 trait 方法的内核公开实现，经句柄有写的也算。本提交上是 6 个：HX-052、TR-165–TR-168、TR-071。三个类型名取自句柄基础集里可写的成员；句柄基础集扩大时，名单命令随之扩大，与上文「两者扩大时」一条相同。
  - **试跑**（`evidence/cycle-31/review-c30/01-attribution-trial.txt`，脚本在同目录）。对象是附录 H 标「M-03 末」的 30 行、`.mbti` 行交出存储句柄或事务的 24 行，以及三个已锁定的参照行，合计 46 行。
    - 本条把 HX-001、HX-062、HX-073、HX-079、HX-081 的裁定步移到 M-04 末，与第 30 圈对 HX-078、HX-080 的结论一致；TR-001、TR-142、TR-164 不动。
    - 反例：按「写入对象由谁选定」读，13 个入口行都要移到 M-04 末，其中 3 个是已锁定的参照行。
  - **落进附录 H。** 句柄行的这一移动由 `$D/disposition.py` 的一条规则从消费者名单派生，名单作为 `$D` 下的输入保存，不用显式清单。HX-078 的 `STEP_OVERRIDE` 随之改由该规则给出。

  **裁定的写入方式（复评 c30，账本 N-44 (4)）。**
  - 裁定写进 `$D`（`evidence/cycle-6/derive/`）的生成器输入，由生成器重新生成 `population.md`，不手改。
    - `population.md` 描述的是 `0a81e35` 的树，所以生成器用 `evidence/cycle-30/regen.sh <docs 来源> <目录>` 在 `0a81e35` 的 `src/` 上运行。
    - 每个裁定步的门禁：生成结果与文件逐字节相同，`disposition.py check` 违反 0。
  - 裁定步由 `disposition.py` 的规则派生。`STEP_OVERRIDE` 只在规则表达不了时用，每条写明所依的设计条文。
    - 规则与 `STEP_OVERRIDE` 的改动是逐行的裁定步，所以不写进提案（「内容条件的补充」）。工作者把 `$D` 的差异与每条所依的条文存为 `evidence/cycle-<c>/derive-changes.txt`，提案只写这个路径。验收者在读入步骤第 4 步才打开它，逐条核对。
  - **裁定所在的树。** 每个裁定行在依据中本次所写的部分以一句固定的话开头：「裁定：第 <c> 圈，位置取自 <提交>」。提交是该步 `src/` 所在的提交，即第一个步提交的父提交。
    - 附录 H 的「不再裁定」不保留这一信息；比对命令的 `--bases` 由这句话取得，用一次性 `grep`。
    - 第 30 圈锁定的 HX-120、TR-001、TR-113、TR-142，提交是 `7a7b9b8`（第一个步提交 `8ee52cf` 的父提交），不为补这句话改写。
  - 第 29 圈验收记录门禁中「`population.md` 与 `evidence/cycle-6/` 不改」一句，管的是 M-03 第 (2)(3) 步的新符号（它们登记在 `population-additions.md`），不适用于裁定步。

  **附录 F 在 `M4` 上仍然有效（复评 c55b，账本 N-291）。** 写集表描述的是 `0a81e35`，依据裁定在 `M4` 上，两者之间存储层改过，所以要在 `M4` 上核对一次：派生的一栏 49 行全部相同；有能力参数而表里没有的写方法两个，`change_global_value_in_tx` 与 SW-034 的写集相同，`clear_internal_state_in_tx` 只删 `_RealDictionary_` 里一个属主的内部状态的行，每类状态一个命名空间；存储层的改动没有增加对象种类。命令 `appendix_f.py`。

  **里程碑末的重裁（复评 c30，账本 N-41、N-43）。** M-03、M-04 各在最后一个提交上运行比对命令（`evidence/cycle-29/carry.py`），基准取各行最后一次裁定的提交。
  - 判重裁的已锁定行中，关闭类按契约 1 B (2)(3) 核对，属派生档。
  - 其余行（处置为「不关闭」或「保留」）在该里程碑末的裁定步重新裁定。M-03 末是 N-43 的 12 行：HX-002、HX-042、HX-044–HX-051、HX-124、SN-007。HX-001、HX-080、HX-081 按上文「前提随结论」移到 M-04 末。
  - M-05、M-06 改动波及的行，仍按 M-07 第 (2) 步处理。

  **裁定时点与处置清单（复评 c20，任务文件 P-16，账本 N-27）。** 每一行只做一次 C 类裁定，放在它的前提已在该提交上成立之后。全查、一行一类、保留行写明声明与写集来源、验收者先独立裁定，这几条都不变。
  - **处置清单。** M-02 第 8 步给人口的每一行写一条处置：
    - 已锁定的行照抄其归类与处置。归类不是「本项关闭」、因而没有处置可抄的已锁定行写「不关闭」：它只表示本行不由本项关闭，不陈述该符号在本任务里改不改（第 22 圈卡片 1；复评 c23 补进取值表）。
    - 其余行写「删除」「改为私有」「加闸」或「暂定」。前三种各引所依的决定；决定点名的名单由命令取得。「暂定」写暂定的类别。
    - 每一行写裁定步：M-03 末、M-04 末或 M-06 末；已锁定、依据不带前提的写「不再裁定」。依据带前提的已锁定行也写，取前提落地的那一步。
    - 处置清单是计划，不是归类。暂定的类别不约束任何角色，裁定步上照常独立裁定。它同时是交给下游的决定级处置表（P-16 第 (5) 条，REQ-12 的底稿）。
  - **关闭类的行。** 决定点名了该符号、处置为删除、改为私有或加闸的行：
    - 归类栏写「本项关闭（处置：…）」与决定编号，不另写依据；
    - 验收者在处置落地的里程碑核对两件事：决定点名了它；契约 1 B (2)(3) 成立。这就是这一行的裁定。
    - 决定没有点名、由工作者按 D-04 的判据提议加闸的行，在裁定步上照常裁定。
    - **「点名」的读法（续答 c20）。** 决定以符号名、带接收者的通配或人口编号写出某一行，并对它给出删除、改为私有或加闸的处置，这一行才算被点名。
      - 通配只在同一接收者的人口符号上展开，命令输出每个匹配。
      - 「钉住」不是这三种处置，钉住的行不算点名。
      - 「X 内的调用」一类位置行，决定写的是它所在的符号，不是这一行，所以不算点名，写「暂定」。例外是决定直接写出了行号的，例如 D-04 的 SC-010。
    - 理由：编译器、`.mbti` 与模块之外的对照能发现「标了关闭而没有关上」。反方向的错——应当关闭却标了保留、框架写或范围外——它们看不见，所以非关闭的行仍逐行独立裁定。
  - **裁定步。** 每行取它的前提全部成立的最早一个裁定步。
    - **转发行（复评 c23）。** 一行没有自己的写，只把调用转给另一行，它的归类就要引被转发行的归类，取两者中较晚的裁定步。本提交上是 TR-006（转给 TR-038、TR-039）与 TR-127（转给 TR-167），都取 M-04 末。TR-127 在附录 H 里写的是 M-03 末，未锁定，由 M-03 第 (4) 步起的裁定步移到 M-04 末。有自己的写的派发类行（第 22 圈验收记录 6.2 列出的其余 7 行）不按这一条移动，照「M-03 末」一条的例子。
    - **M-04 末：计算族。** 计算族指落在 M-04 改动位置的行，或处置依赖 D-04、D-11、D-12、D-13、D-19 的行。异步引擎与迁移一侧未读的行（如 TR-015–TR-042、TR-086–TR-097）也在这里。在这里查出的「应当关闭」，修复仍在 M-04 之内，不重开已完成的里程碑。
    - **M-03 末：其余未锁定的行。** 前提不待 M-04–M-06 落地的，在 M-03 末裁定，例如 `Controller` 的建立与派发、提交后上下文、PII 擦除钩子、`ManagedRuntime` 的字段与构造。依据带前提、前提在 M-03 落地的已锁定行也在这里。
      - 理由：这些行若在 M-07 才裁定，查出的「应当关闭」会落在 M-03–M-06 完成、M-05 改写完测试之后，正是任务文件概念 3 要避免的返工。
    - **M-06 末：** 前提在 M-05、M-06 落地的行，含依据带前提的已锁定行。
    - **M-07 第 (3)–(5) 步：** 只裁定此后新增的行，以及所在声明或被引声明被 M-05、M-06 改动的行（第 (2) 步的比对给出）。现有的行不标 M-07。
    - 处置清单覆盖 416 行、每行恰有一个裁定步，由一条命令核对。
  - **计算族保留行的依据（D-19）。** 写本行经哪些写声明写入（P1 的输出行），属主取自哪条绑定（D-11），P2 的哪些探针覆盖它的请求种类，生命周期后果引用附录 F 的哪些行。各行只在命令给出的事实上不同的，按孪生行计。
    - **哪些行写、写到什么程度（复评 c55b，账本 N-269 (3)、N-290）。** 归「由声明驱动的框架写」、而计算的写经它发生的行都写全四样：自己到达写声明的，把上下文或事务借出的，造、登记、选定随后要运行的 handle 的，使计算运行的入口行。
      - 四样已在另一条已锁定的行里写全、本行情形相同的，可以只引那一行。情形相同指目标的种类、请求的种类与由谁选定都相同；不同的只写不同之处。
      - 不经计算写的行，与处置为加闸的管道行，不必写；由命令列出，验收记录里按理由分组写明。
      - 四样彼此要对得上：写明的请求种类，等于所列写声明向规则问的种类；引的附录 F 各行，是这些种类写得到的方法；附录 F 该行没有「由声明决定」的对象时写「没有」。上下文只在某一种目标的分支里造出来的，种类与附录 F 按那种目标写，不多写。
      - `agree.py`（`evidence/cycle-55/review-c55b/`）核对四样在不在与对不对得上。它看不出目标的种类把写声明的请求收窄了，这样的行由人读。
  - **不再裁定的行。** M-02 已锁定、依据不带前提的行不重新裁定，按 M-07 第 (2) 步的沿用判定处理。
  - **N-27 的计数更正。** 「已锁定 117 行里 63 行带前提」是关键词计数，其中 44 行是 3.6 的存储写方法，只在依据里提到别的行的前提。按 M-07 第 (2) 步的定义，依据本身带前提的已锁定行是 19 行：TR-150–TR-157、TR-159–TR-162、HX-001、HX-058、HX-078、HX-080、HX-081、HX-085、HX-086（`evidence/cycle-21/review-c20/locked-rows-premise-in-class.txt` 与 HX-078）。改顺序的理由不靠那个数，靠的是剩余 299 行：其中约 250 行落在计算族，现在裁定都要带 D-04、D-11、D-12、D-13 的前提。

  **依据里的话不成立时，退回还是只删（复评 c55，账本 N-206）。** 查法不变：逐行独立裁定，依据里的话对着代码核对，「只」「都」「选不到」一类找反例，能运行的用探针。查出不成立或漏写的，依次问：
  - **代码该不该如此。** 违反契约或设计的是产品缺陷，照缺陷处理，这一行等它关闭。
  - **删去不成立的字之后，剩下的话是否为真，并且写全**：写哪些表与列、哪种变更，每一样由谁选定，为什么属于这一类，以及设计点名要它写的。
    - 是：不退回。验收者写下要删的原字，这一行按删后的文字锁定；下一步的工作者照删，下一位验收者用命令核对差异恰为这些字。
    - 否：退回。归类、处置、前提不对的也退回。
  - 只删的话，同样照准入表对同一误区定向扫查。
  - 理由：REQ-01 要的是归类与写集来源。删掉之后两样都还在的话，不是这条要求要的内容，按任务文件概念 8 不阻塞。试跑见 `evidence/cycle-55/review-c55/verification.md` 第 2 节。

  **独立性的可核对条件（复评 c20）。** 第 18、20 圈验收者都在提交独立裁定之前读到了工作者的材料；只规定读序，两次都没有做到。改为两条：第一条是结构，可由命令核对；第二条是内容，由人读判。
  - **适用范围。** 需要独立语义裁定的步：M-04 第 (2a)(2b) 步（原 M-02 第 9、10 步，复评 c23 移入），各里程碑的裁定步，M-07 第 (3)–(5) 步。
  - **结构条件（命令核对）。**
    - 工作者把提案段与本圈的 `retro.md` 工作者条目放在本步最后一个单独的提交里。这个提交只改这两处：`git diff --name-only <步提交>^ <步提交>` 恰为 `retro.md` 与验收记录两个文件，且验收记录的 hunk 都在提案段之内（按上一条的 hunk 核对）。
    - 验收者的独立裁定只读 `<步提交>^` 上的文件，即 `git show <步提交>^:<路径>`。在独立裁定的文件里写明所读的提交号。
    - 这样，需要读的事实（`population.md` 的无归类视图、命令、证据）都在父提交上，工作者的叙述不在。
  - **内容条件（人读）。** 工作者在本圈的工作者条目与提案段中，含人口编号的行不写归类、处置、依据、写集或对象种类，只写编号、计数、命令与 `population.md` 中的位置。记偏离时写编号、被偏离的条款与位置，内容只写在 `population.md`。向主 agent 的提问与回答不在此限：回答已登记为设计的决定，验收者本来就读。
    - 由下一个独立角色读判：验收者在提交独立裁定之后读，复评读抽查。不以关键词代替这一判断（任务文件概念 2）。
    - `evidence/cycle-21/review-c20/independence-check.sh` 只是辅助取数：列出同时含人口编号与归类一类词的行，供读的人先看。它在第 20 圈报出 4 行，含 SW-025 两个附加分支那一句。它漏掉了第 18 圈「前六栏（含「归类」）全部不变」一句，那一行没有人口编号；第 20 圈的 4 行里有 3 行是复评 c18 要求工作者写的范围行。所以它不是门禁，输出为空也不说明条件成立。
  - **不成立时。** 按偏离记录；本步的一致不计入把判断上限升到 16 的条件。自复评 c30 起另计入第 6 节「判断上限 20」的回退条件 (iii)。
  - 验收者仍先在无归类视图上写下裁定并单独提交。
  - **工作者提案的位置（复评 c32，账本 N-47 (2)；任务文件 P-21（主 agent 待记），负责人 2026-12-21 授权）。** 第 18–20、30、32 圈的五次偏离都出在验收者先读到了验收记录里的提案；只规定读序与读法，五次都没有拦住。所以自第 34 圈起改文件结构：
    - 工作者的提案写在 `docs/write-surface-closure/evidence/cycle-<c>/proposal.md`，`<c>` 是本圈的圈号（派发时状态头的 `c` 加一）。内容照任务文件「工作者」第 9 步。两路并行时写在本路证据目录的 `proposal.md`。
    - 工作者不改验收记录。验收者覆盖验收记录时只写四个常设段落，不再保留提案段。
    - 任务文件中「验收记录末尾的『工作者提案』」「在验收记录末尾写『工作者提案』段」「末尾保留工作者提案段供下一圈覆盖」三处，自第 34 圈起按本条读。
    - 上文「结构条件」第一条改为：提案提交只改 `retro.md` 与本圈的 `proposal.md`，即 `git diff --name-only <提案提交>^ <提案提交>` 恰为这两个文件；步提交不改验收记录。内容条件与「内容条件的补充」照旧，适用于 `proposal.md`。
    - 第 33 圈以前的圈不回溯。
    - **生效条件。** 授权写在本条时，还只在主 agent 转来的消息里。所以本条在任务文件记下 P-21 之后生效：第 34 圈派发前任务文件已记 P-21 的，自第 34 圈起按本条；未记的，那一圈仍按复评 c30 的原条文（提案写在验收记录末尾，读入步骤照快照 `review-c32`），本条自记下之后的第一圈起生效。派发者在派发说明里写明按哪一种。
  - **验收者的读入步骤（复评 c30，账本 N-44 (6)；复评 c32 按上一条改写第 1、2 步，原文见快照 `review-c32`）。** 规定读什么、用什么命令读。
    1. **取提交号**，只用输出提交号的命令。
       - 提案提交：`P=$(git log --format=%h -n1 -- docs/write-surface-closure/evidence/cycle-<c>/proposal.md)`。
       - 起点：`Q=$(git log --format=%h -n1 $P -- docs/write-surface-closure/write-surface-closure-acceptance.md)`，即本步之前最后一次改验收记录的提交（上一圈验收者或复评的提交）。
       - 步提交：`git log --format=%h $Q..$P^ -- docs/write-surface-closure/population.md`。要限定路径，因为不限定时，主 agent 的派发提交也落在这个区间里。非裁定步，限定为该步改动的文件。
       - 回放（`evidence/cycle-33/review-c32/04-read-recipe-replay.txt`）：在第 32 圈上（提案还在验收记录里，`P` = `2e6a340`），本式给出 `Q` = `10391da`、步提交 `8fc9285`、`84f2d27`、第一个步提交的父提交 `de04ad1`，与该圈验收记录一致；原式把占位写成全路径，结果相同。第 30 圈的回放见 `evidence/cycle-31/review-c30/04-read-recipe-replay.txt`。
       - 独立裁定提交之前，不打开工作者写的内容。具体是：不用 `git show <提交>`，不用不带 `--name-only` 或 `--stat` 的 `git diff` 看步提交与提案提交的改动内容；不打开工作树里的 `proposal.md`、`retro.md` 本圈的工作者条目与工作者的证据文件；不打开 `population.md` 中未锁定的行与 `check.txt`。
       - **复评 c42 改写本条（原文禁止 `--oneline`、`--stat` 与不带 `--format` 的 `git log`，见快照 `review-c42`）。** 提交标题受「内容条件的补充」约束，不写理由与归类；文件名与改动统计也不是工作者的结论。结构条件第一条与范围核对本来就要运行 `git diff --name-only`。所以看到标题、文件名与统计，不算独立性偏离，不必记录。已锁定的行本来就是第 3 步许读的内容，经 `grep` 读到也不算偏离。理由：第 40–43 圈的六次自裁定全落在这几类上（复评 c42 结论 (E)），记录它们只增加文字，不保护独立性。
    2. **判据**读上一圈的验收记录，工作树里的与 `P^` 上的相同。运行记录从 `P^` 读。工作树里的 `retro.md` 与 `proposal.md`，在独立裁定提交之前不打开。
    3. **事实**：无归类视图用 `regen.sh P^ <目录>` 生成，输出目录里只打开 `view.md`，不打开 `population.md` 与 `check.txt`（第 30 圈验收者先读到的附录 H 分项计数就来自生成结果）；已锁定行与附录 H 读第一个步提交的父提交；源码读 `P^` 的 `src/`。
    4. 写下独立裁定并单独提交之后，才读提案、步提交说明与工作者的证据。

    验收者在独立裁定文件的开头写明这四步所用的提交号。
  - **内容条件的补充（复评 c30）。**
    - 内容条件同样约束步提交的标题与正文：只写步编号、批次，以及「行见 `population.md`」，不写理由、规则名，也不写按类别、按规则或按裁定步的分项计数。
    - 提案与工作者条目同样不写这些分项计数，也不写「与暂定类别不同的行数」。理由：处置清单已列出暂定类别，这几种写法不写编号也能指认行（第 30 圈验收记录「不阻塞的记录」第 2 条）。

- **资格化方式。** B 类 (2)(3)：在基线上应报告失败（符号在、签名无能力参数），在 F-6 的两条切片上 `ERStorage::new`、`ERStorage::create`、`ERStorage::create_in_tx` 三行转为通过，已运行。B 类 (4)：玩具模块的 L1–L4 命中、L0 与 L5 不被利用，已运行。A 类：F-5 的一正三反、F-7 的一正一反与 F-10 的五条、F-15 的两条、F-16 的一条（每条都有修复前攻击成功、修复后失败的一对输出），已运行；F-17 的三条（E1、E4、E3）在修复前攻击成功，E4、E3 各有一条应当通过的对照（复评 c16，`evidence/cycle-17/review-c16/`），修复后被拒的运行由 M-04 第 (6) 步交出；B 类 (7)：在切片四的树上 8 个铸造点里报出引擎的 `attach` 1 处，切片五之后 7 处、报出 0 处，两个公开的构造函数作为应当通过的对照，已运行（`evidence/d3/02-mint-sites.txt`）；F-7 的那次「正」是在「只关句柄来源」的形态上攻击成功，说明这组对照能发现关闭形态选错。C 类：试归类里同时有应判关闭的（第 1–4、12 行）与应判保留的（第 5–11 行），判据能把两者分开；其中第 8–11 行「保留」的理由在基线上不成立（F-10），要到 D-04 写明的前提成立后才成立——每个定属主位置及向它提供 handle 或属主的每条公开路径都已加闸或钉住（D-04、D-11、D-12）。M-02 归类这些行时，按 3.3 派生出的路径逐条写明这一前提（复评 c6，第 6 圈卡片 2）；独立性由验收者不读工作者理由保证。D-19 的 P1：在本提交上以现有 5 个属主检查代替授权规则，报出 9 个写声明，含 E1、E4、F-16 的位置，调用属主检查的 12 个不报；E3 由 P2 覆盖（复评 c20，`evidence/cycle-21/review-c20/`）。
- **一次真实切片上的运行。** 汇点追踪：248 个调用点、158 个所在函数，其中公开的 `runtime` 50、`async_computations` 9、`migration` 3、`storage` 12，机器时间不足 1 秒（`evidence/d0/population/sink-trace-output.txt`；精度缺口见 R-05）。试归类：16 个成员，五类都出现，未知 0，1 行标为待复核（`trial-classification.md`）。句柄来源检索：8 处（F-7）。关闭形态：两条切片上 3 个符号通过、其余按预期未通过。模块之外的对照：F-5 与 F-7 的 6 次运行（`real-tree-attack/01`–`06`，攻击成功 2 次、被拒绝 4 次），F-10、F-15、F-16 的八条攻击各有至少一次修复前成功的运行与一次修复后被拒绝的运行（`evidence/d0/review-d0/`、`evidence/d1/`、`evidence/d2/`、`evidence/d3/04-eight-attacks-after-fix.txt`、`05-async-return-before-fix.txt`）；八条在最终草稿切片上一次运行里全部被拒绝。三份派生清单：调度器 handle 的来源 3 个，铸造点 7 处，定属主的位置 9 行（`evidence/d3/01`–`03`）。
- **单位成本。** 试归类中计时的一批 5 个成员共 26 秒（主 agent，方法的文档注释直接写明了校验，属于容易的一类）。工作者与验收者的成本取上一个任务 `docs/axiom-honoured-declarations/retro.md` 终止总结的实测：工作者每步墙钟中位 29 分钟（18–62），验收每圈中位 13 分钟（6–21）。M-02 的步数与圈数见第 6、7 节（复评 c6 按第 1 步实测的 373 行修正）。模块之外的对照一次约 15 秒（编译外部模块）。

### 契约 2：三处缺陷候选的每一格都有执行层面的结论（核心目标 2）

- **人口。** 42 格，固定如下，维度取自 Task 的候选表（持有者 × 操作 × 目标，另加方言）。H-1（原子写不过派生字段守卫）：持有者 {`Controller`、`BusinessTransactionScope`、`ActionWriteContext`} × 操作 {`atomic_increment`、`atomic_compare_and_set`} × 目标 {`AtomicTarget::RecordField` 指向声明拥有的列、`AtomicTarget::GlobalKey` 指向声明拥有的全局键}，SQLite，12 格；守卫是发 SQL 之前的内存检查，与方言无关，所以只跑 SQLite。H-2（原子写不发变更事件）：同样的持有者与操作 × 目标 {被一个下游计算读取的事实列、被一个下游计算读取且没有声明拥有者的全局键} × {SQLite、PostgreSQL}，24 格；目标取调用方本来可以写的对象，所以与 H-1 的目标不同。可观察量是下游计算在原子写之后是否更新；「应当更新」的依据是 `AGENTS.md` 核心契约第 5 条的单向数据流（基础事实的每次变更经事件驱动依赖它的计算）。H-3（事务内派发不读计划隔离级）：{SQLite、PostgreSQL}，2 格，可观察量是计划隔离级高于事务隔离级的交互在该事务内被派发时，实际所处的隔离级与是否报错。H-4（审计回调的写丢弃变更事件）：{`create_fact`、`create_facts_batch`} × {SQLite、PostgreSQL}，4 格。
- **信任基、未知、残余。** 同契约 1；没有执行结论的格子使契约失败；残余 0。
- **A 类命令与预期。** 每格一个不含应用代码的最小 schema 测试，断言写的是「按契约应有的行为」，在基线上运行：失败且失败在目标断言上即复现，通过即证伪；编译错误与夹具错误不算结论。PostgreSQL 的格子经 `@driver.with_isolated_pg_db` 运行。复现且所在写面保留的（预期只有 H-3 可能）：`bash scripts/escape-proof.sh <pkg> <修复前提交> <过滤器>` 给出 `red [test-failure]` 转 `green`。复现且写面被删除的：基线上的测试源码与输出存 `evidence/cycle-<c>/`，加该符号从 `.mbti` 消失的差异（P-13）。证伪的：台账 `refuted`，有长期价值的测试留在 `src/`。`ActionWriteContext` 上复现的：台账 `open`（P-9）。
- **资格化方式。** 每个探针测试自带对照，证明夹具里的声明确实生效：记录字段的格子在同一 schema 上经已知受守卫的路径（`create_fact` 写该列）得到拒绝；全局键的格子先读到声明算出的值。探针断言失败时打印实际结果。已在 F-9 的六格上运行。H-2 的全局键格子（无主键）另有规定（运行期复评 c2 补入）：
  - 「应当更新」由声明定义：提交之后，下游的声明值等于按该键的存储值重新求值的结果。依据见 `evidence/cycle-3/review-c2/verification.txt` 第 2 节：
    - `DictionaryDep` 的触发只按键匹配，不看归属；
    - `Schema::compile` 接受对无主键的依赖；
    - `dict:<D>` 被定义为字典值的变更通道。
  - 内核没有对无主键发事件的非原子写者，这不使预期未定义。
  - 正对照不要求经内核已有的写者：只要同一个键的变化带着内核自己的 `_RealDictionary_` 事件形态，在被测写入之前、在独立的已提交事务里进入，同一个下游按同一谓词更新即可。
  - 这一做法在基线上已运行，正反对照都成立：12 格目标谓词违反；探针自己补发同一事件时谓词成立（同一文件第 3 节）。
  - 被替换的是验收记录中「经会发事件的写路径」「找不到路径时不得记结论」的口径，原文与替换理由见评审账本的复评 c2 结论。
- **一次真实切片上的运行。** H-1 的 6 格（记录字段目标：`Controller` × 2、`BusinessTransactionScope` × 2、`ActionWriteContext::atomic_increment`；全局键目标：`Controller::atomic_increment`）：6 格全部复现，通过 0，未知 0（`evidence/d0/probe-h1/`）。立项期的这 6 格由主 agent 在草稿克隆上运行，M-01 第 2 步由工作者按台账要求重新交付，不计入进度量。
- **单位成本。** 6 格首次编译加运行共 9.9 秒，即每格机器时间不到 2 秒。未实测的部分：PostgreSQL 上的格子与需要下游计算的 H-2、H-4 夹具，列入 R-03。

### 契约 3：全部改动通过门禁并以分支与 PR 交付，既有行为的覆盖没有因改写而丢失（核心目标 3）

- **A 类。** `bash scripts/ci.sh` 退出码 0；`moon info && moon fmt` 后工作树无差异；测试总数相对基线（82 / 839 / 806）的每一处减少都对应允许变更清单第二类里一条「随写面删除」的记录；PR 存在、指向 `main`、状态为未合入。
- **两类的划分。** 单元是测试文件里一个顶层 `test` 块或一个顶层函数；人口是基线上调用了任一被删除符号的全部单元，取自删除符号后编译器的报错位置。一个单元属于第二类，当且仅当下列任一条成立，否则属于第一类：(R1) 它的测试名、函数名或所在文件名含某个被删除方法的名字或下列词之一（不分大小写，空格、下划线、连字符等价）：`direct write`、`direct create`、`direct update`、`direct delete`、`insert path`、`batch create`、`storage transaction`、`audit callback`；(R2) 某个被删除符号的调用位于断言的实参里，或位于 `try`、`try?`、`try!` 表达式里，或后接 `catch` 分支且分支里有断言（测试直接观察它的返回值或错误）；后接 `catch` 而分支只把错误转抛的属于夹具，不因此归入第二类；(R3) 被删除的符号没有同名同参的测试支撑入口可换（`BusinessTransactionScope`、`StorageTransactionScope`、审计回调上下文上的全部写方法，以及四个原子写方法）；(R4) 设计的决定点名要改写的既有单元，无论是否调用被删除符号：D-11 的两个夹具（F-10）、D-13 (i) 的 1 个测试、D-14 改名的测试块，以及此后决定点名的同类单元（复评 c6 按 N-11 补入）。划分结果连同每个单元命中的条目写进 `test-changes.md`。验收者在第一类里发现以被关闭写面为被测对象而未被命中的单元时，按 P-6 处理：退回该单元，把它暴露的特征补进 R1 的词表或 R2 的形态，对全部第一类单元重新套用。
  - **四处读法（复评 c36，账本 N-51 (E)，报告二第 2 节第 1、2、4 项）。** M-05 第 (1a) 步套用划分规则时按下面读：
    - **R2 按字面。** 返回值先经 `let` 绑定、之后才被断言或作 `match`、`guard` 判别对象的，不算 R2（报告二的偏宽读法多 27 个单元）。理由：M-05 的改写把这些调用同名同参地换成测试支撑入口，断言逐字节不变，按 P-5 两者语义一致；这样的单元即使本该算第二类，断言也照旧在保留入口上成立，覆盖不丢。P-6 的兜底照旧：验收者发现以被关闭写面为被测对象而未被命中的单元，退回并补 R2。
    - **同时调用 M-05 与 M-06 所删符号的单元**（报告二计 20 个，其中 14 个对 M-05 而言是第一类）：第二类是单元的属性，单元只裁定一次，放在 M-06。M-05 只把其中对 `Controller` 直写的调用按同名同参改写，反向替换逐字节相同；这些断言组计入 M-06 的判断数（第 7 节）。
    - **`ManagedRuntime` 的两个转发**：测试支撑入口有同名同参的方法，R3 不命中。
    - **`README.mbt.md` 的直写**：经 `Controller` 或 `ManagedRuntime` 的 15 处、6 个单元（`evidence/cycle-37/review-c36/03-census.txt` 第 6 节；另有 3 处 `wctx.` 是交互之内的写，不在人口里）没有语义等价的公开入口，按下文「可执行文档」一条不适用，全部第二类。
- **B 类：第一类，只替换数据进入方式的改写。** 人口：`git diff --name-only e225a67..HEAD -- '*_test.mbt' '*_wbtest.mbt' '*.mbt.md' ':!docs/**'` 的全部文件。`docs/` 下的测试文件是本任务与上一个任务的证据和玩具模块，不是产品测试；可执行文档 `README.mbt.md` 在范围内（`src/README.mbt.md` 是指向它的符号链接；复评 c6 按 N-14 收窄，`evidence/cycle-7/review-c6/verification.txt` 第 4 节）。判据：对 `HEAD` 上的文件执行反向替换并 `moon fmt` 之后，与基线 `e225a67` 的同名文件逐字节相同；文件里有第二类单元时，剩余的差异必须全部落在 `test-changes.md` 所列第二类单元的行范围内，或属下文第 8 条的三种；可执行文档里按下文「可执行文档」一条列出的行不计入（复评 c25）。反向替换是固定的记号改写，符号由设计 D-03、D-04、D-07、D-11、D-15、D-16 所列符号机械导出，按下列顺序执行，第 6、7 条先于第 1 条，只做这几种替换（复评 c25 按 N-35 改写，合跑与对照见 `evidence/cycle-26/review-c25/verification.md` 第 2 节）：
  1. **带能力参数的访问器还原成字段读**：`.<访问器名>(@kernel.Cap::mint())` 还原成 `.storage`，括号内允许换行与尾逗号。访问器名取 M-03 第 (2) 步实际定的名字，在脚本里写成一个常量。前提是基线的测试与可执行文档中 `.<访问器名>(` 出现 0 次，这条替换才是单射；取数命令与输出存证据。访问器名取 `storage` 时，这个数实测为 0。
  2. **删掉加闸符号多出的能力实参**：`@kernel.Cap::mint()` 连同其后的逗号与空白。第 1 条必须先于本条执行：先删实参会把访问器调用留成 `.storage()`。错序的对照有 58 个文件不同。
  3. **门面形态还原**：只在 `src/facade_test.mbt`、`src/mesh_reference_archetype_test.mbt`、`src/v2_routing_realtime_hierarchy_e2e_test.mbt` 三个文件里，把 `@driver.with_transaction(` 还原成 `@axiom.with_transaction(`。基线上用门面形态的恰好是这三个文件，而且它们不含 `@driver.` 形态。不限文件的对照有 41 个文件不同。
  4. **测试支撑入口还原**：把「取得测试支撑入口并调用同名方法」还原成「在 `Controller` 上调用该方法」（M-05 起）。
  5. **`ManagedRuntime` 接收者的还原**（M-05 起；复评 c36 按报告二第 2 节第 1 项补）。第 4 条对这类接收者不是单射：基线上是 `rt.create_fact(` 一类经转发的调用，改写后经 `rt.controller` 取测试支撑入口，按第 4 条还原得 `rt.controller.create_fact(`；而基线上另有 4 个文件本来就写 `.controller.<直写>(`（`03-census.txt` 第 7 节），去掉 `.controller` 的全局规则会弄坏它们。所以：
     - 改写后的写法由第 (1a) 步定，本条把它还原成基线上的 `<接收者>.<方法>(`；
     - 只在第 (1a) 步用命令列出的文件里执行，即基线上含 `ManagedRuntime` 接收者直写的文件（报告二计 6 个测试文件加 `README.mbt.md`，取数，未复跑）；
     - 前提由命令给出并存证据：这些文件与上述 4 个文件不相交；改写后的写法在基线的这些文件里出现 0 次；
     - 在这些文件里，第 4 条不作用于这一写法。第 (1a) 步对本条做一条正对照与一条反对照（新定义先试跑）。
  6. **后来各步的记号（复评 c56，账本 N-310）。** `evidence/cycle-56/contract-3/rules.py` 的七类：映射访问器、状态键、状态键的前缀、错误类型的新分支、计时器请求，与两个测试文件自己的状态键辅助函数。四个条件都由命令判定：新写法在基线出现 0 次；每类有写成代码的逆；对每个改过的文件，还原再改回与原文相同；每类有一个改了意思的反对照被报出。加一类记号要改本条。
  7. **删去的载荷（M-04 第 (5b) 步）。** 由 `evidence/cycle-50/lane-a/restore/restore_payloads.py` 放回，只在该步改过的文件里执行。
  8. **第二类单元之外允许的差异，只有三种。** 每处在 `evidence/cycle-56/contract-3/places.tsv` 占一行，并在 `test-changes.md` 写明。
     - (a) **跟上签名或记号**：既有的调用或辅助函数换成新签名要求的写法，所在单元的断言一字未变，签名由写明编号的决定改变。
     - (b) **等对方的办法**：只限 `src/async_computations/async_concurrency_and_retry_test.mbt` 与 `src/runtime/pg_transaction_protocol_test.mbt` 的互等，断言的结果不变。依据是改前改后各一遍的错误注入（`evidence/cycle-54/lane-d-target/barriers.txt`）：从前报得出的现在仍报得出。增加文件要改本条。
     - (c) **不动既有代码的**：增加测试块，或只改说明文字。

     基线上的断言有一条不再逐字存在的单元、调用过被删除符号的单元，与所查或所请求的内容变了的辅助单元，不适用本条，按规则 R3、R4 属第二类。
  9. **靠命令证明的与靠人读的。**
     - 命令证明（第三人可重做，不要数据库）：`contract3.sh <暂存目录>` 退出 0，即记号可逆、余下的差异与读过的 `residual.diff` 逐行相同、每条不再逐字存在的断言都在 `assertions.tsv`、新增文件都已登记、每个单元都有处置；`python3 -I evidence/cycle-56/review-c56/outside_units.py evidence/cycle-56/review-c56/outside.py` 退出 0，即第二类之外没有断言文字变了的单元，R4-01 至 R4-12 各行都在、行范围对得上、每组有处置。R4 各行只由后一条命令查，前一条不认识它们。
     - 人读：`residual.diff` 的每一处与所写理由相符；没有断言变弱；处置选得对，所引的测试确实覆盖原断言的行为；新增文件的内容。由验收者对照基线原文做，读过一次后靠「逐行相同」沿用；差异变了，只读变了的部分。
     - 命令证明不了的：辅助单元查什么、请求什么变没变（R4-04、R4-11 是人读出来的，以后的由人读 `residual.diff`）；它们只比文字，不知道断言是否仍有判别力；也不会因为新增文件少了测试块而失败，三个计数要与预期值相比。

  测试里经 `Controller.storage` 的读写，一律改经第 1 条的访问器，不改成 `Controller` 的公开读方法。原因有三：公开读方法不可反向，会触发 R-09；有 7 处读是有意绕开包装的 driver；有 1 处断言依赖 `StorageError` 类型。反向替换的脚本存 `evidence/cycle-<c>/`，验收者核对其中没有上述记号之外的替换。
- **可执行文档。** 仓库只有一份可执行文档：`README.mbt.md`，`README.md` 与 `src/README.mbt.md` 都是指向它的符号链接。它作为根包的黑盒测试由 `moon check` 编译、由 `moon test` 运行，所以加闸或删除符号的那一步就必须改它，不能等 M-07。可执行文档是应用的视角，按 P-5 不能写铸造能力。对被关闭符号的调用，改为调用语义等价的公开入口。本条只适用于这一形态（复评 c25 在 M-03 第 (2) 步的两处读上试过）；没有语义等价公开入口的调用，例如 M-05 删除的直写方法，不适用本条，按第二类处理。判据：
  - 与基线的差异只落在被改写的调用表达式所在的行，断言行逐字不变；
  - 每处改写在 `test-changes.md`「可执行文档」一节成对列出旧表达式与新表达式；
  - 验收者在该步提交上核对两者的方法体等价。

  M-03 第 (2) 步是第 314、322 两行：`ctrl.storage.find(db, E)` 改为 `ctrl.find_records(E)`，方法体等价（`Controller::find_records` 用 `self.driver` 调 `self.storage.find`，只把错误包成 `RuntimeError::Storage`）。差异若超出所列的行，即失败。
- 新增的测试文件单列一节，写明它服务的台账条目或契约。第一类、第二类、新增、可执行文档四节之外的文件即失败。残余 0。
- **C 类：第二类，以被关闭写面为被测对象的改写。** 固定人口为上述划分出的全部第二类单元；全查（P-6）。裁定依据是基线 `e225a67` 上该单元的原文：原断言表达的行为在保留的入口下是否仍被断言，或该行为是否确已随写面删除。处置三选一并写明理由：迁到交互派发（断言保护的是应用仍然可达的行为；须指出迁入的测试，或已有的等价覆盖）；留在测试支撑入口（断言保护的是测试支撑入口必须保持的语义，即 P-5 的「与被删除的入口一致」）；随写面删除（断言保护的只是被删入口自身的接口形态）。**两处读法（复评 c56，账本 N-310）。** 保留的入口不是派发时，处置写「迁到保留的入口」，即 REQ-07 的「迁到保留入口」，写明是哪个入口。原断言的行为为关闭写面而被一条决定禁止的，处置写「随写面删除」，写明决定与取代它的断言；没有这样一条决定的，是缺陷，不能这样处置。工作者逐单元写明其中每一组涉及被删写面的断言、处置与理由；验收者对照基线原文独立裁定。记录在 `test-changes.md` 与验收记录。
- **加闸、未删除的符号（复评 c36，账本 N-51 (A)(B)）。** 上面三种处置是按被删除的符号写的，加闸的符号还在，三种都不逐字适用。
  - **范围：只适用于 R-07 第一个分支触发的单元。** 其余以加闸符号为被测对象的单元不因此入第二类。
    - REQ-07 的第二类是「以被关闭写面本身为被测对象的」改写。加闸关闭的是模块之外的那条路；模块之内的测试走不到那条路，它们的被测对象是保留的模块内入口，改写只加一个能力实参，属 REQ-07 的「只替换数据进入方式、断言不变的」一类。这是对「被关闭写面」的读法，不放宽 REQ-07：断言是否未变照旧逐文件核对（B 类），模块之外不可调用照旧由契约 1 A 类的编译失败攻击证明（第 36 圈的 C2）。
    - 全体上的结果：第 36 圈验收者在 `f1e0dd4` 上跑 B 类比对，自 `e225a67` 起改动或新增的文件 99 个，与基线逐字节相同 93、不同 3（`README.mbt.md` 与 M-01 的两个第二类文件）、新增 3（`evidence/cycle-36/acceptor/02-checks.txt`）。已加闸符号的测试调用全在相同的 93 个里，所以按本条与按「全部入第二类」对已做的部分没有处置上的差别：都是断言未变。这与 M-03 按 R-09 定的口径相同，M-03 不重开。
  - **第四种处置：留在加闸的入口。** 这是 REQ-07「迁到保留入口」在加闸符号上的形态：保留的入口就是加了闸的那个符号。单元继续以铸造的能力调用它，断言不变。两条同时成立才可用：
    - (i) 该单元的行范围经 B 类反向替换后与基线逐字节相同；
    - (ii) 写出至少一条模块之内仍到达被断言行为的路径（`文件:行`），验收者读码核对。
    - (ii) 不成立时处置为「随写面删除」，单元删去，测试总数的减少按 A 类登记。
    - 整单元计 1 个判断，验收者复跑 (i) 的命令（同下文「契约 3 C 类的判断数」第二条）。
  - **待裁的单元。** `src/v2_patch_and_rsm_contracts_test.mbt` 的 `run_computation_context_encapsulation_negative_suite`（第 36 圈，`test-changes.md` 处置写「待独立评审」）在 M-04 第 (3) 步按本条裁定：工作者写处置，验收者对照基线原文独立裁定。本评审只核对了 (ii) 有候选路径（`src/computations/agg_common.mbt` 的 `set_internal_state_in_tx` 到 `require_internal_state_key`，`src/runtime/protocol.mbt:444`），不替该步下结论。
  - **第 (3) 步两个符号在根包测试的 13 处**（`register_computation(` 8、`register_handle(` 5）都在顶层测试或套件函数的函数体里，不在回调体里：13 行都只缩进 2 格，所在顶层项是 `async test` 或 `async fn verify_*_suite`（`03-census.txt` 第 3 节的原始检索与所在项），R-07 不触发，按上面的「范围」一条处理。
- **「由反向替换命令确立」的适用范围（复评 c36，N-51 (E)，报告三第 4 节）。** 第 6 节「契约 3 C 类的判断数」第二条，命令给出的只是「断言未变」这一句；处置选哪一种仍是验收者的判断，每单元 1 个。它适用于「留在测试支撑入口」与「留在加闸的入口」两种。M-05 第 (1b) 步交一张筛选表，用命令列出行范围经反向替换后与基线逐字节相同的第二类单元（第 6 节 M-05）；其余单元的断言组照常按组计。
- **资格化方式。** B 类判据的正反对照已运行（`evidence/d0/test-rewrite-rule/controls.txt`）：F-6 两条切片改过的 55 个测试文件，反向还原后与基线不同的 0 个；在其上改一处多行 `assert_eq` 续行里的期望值、改一处 `catch` 分支的匹配模式，各检出 1 个文件。这两种改动不含 `assert`、`inspect`、`fail(` 字样，按行内关键字检索的判据两次都漏检，所以不用。A 类是项目已有门禁。C 类的判据是「原断言表达的行为在保留入口下是否仍被断言」，立项试裁 5 组（见下）；独立性由验收者对照基线原文另行裁定保证。 划分规则的对照：独立评审举出的五处以直写为被测对象的测试全部被 R1 或 R2 命中，同时 339 个 `Controller` 与受管运行时的单元里有 284 个不被命中（`evidence/d1/class2-rule/derive-output.txt`）。
- **一次真实切片上的运行。** 完整门禁在基线上 158.65 秒、在两条全树切片上 162.93 秒与 153.96 秒，均退出码 0，测试数不变。B 类判据在两条切片的 55 个测试文件上运行：通过 55，失败 0，未知 0。C 类试裁：`Controller` 与 `BusinessTransactionScope` 原子写的 5 组断言，迁到保留入口 5，随写面删除 0，未知 0（`evidence/d0/c-class-trial/trial-adjudication.md`）。 划分规则在基线全树上运行（按接收者名近似）：`Controller` 的 323 个单元命中 52 个，受管运行时的 16 个单元命中 3 个；事务作用域 27 个单元、审计回调 14 个单元按 R3 全部属于第二类；未知 0。
- **单位成本。** 完整门禁约 160 秒；B 类判据（反向替换加 `moon fmt` 加比对）约 10 秒；加闸的调用点由脚本完成，切片一 118 处一次替换，切片二 447 处经 3 轮 `moon check`。C 类试裁 5 组共 56 秒（主 agent，只裁定、未改写、未运行）；工作者改写并运行、验收者对照基线复裁的成本取上一个任务的每步实测，余下的不确定量列在 R-06。

## 6. 圈计划

每个里程碑的验收命令都包含 `bash scripts/ci.sh` 与对本里程碑涉及的 `.mbti` 行的一次性检索；下表只列额外的。工作者模型一栏的依据是任务文件「模型放置」与 D-10。

| 里程碑 | 可观察的结果 | 覆盖 | 前置 | 额外的验收 | 退休 | 进度量 | 估算圈数 |
|---|---|---|---|---|---|---|---|
| M-01 竖切：探针与原子写面 | 42 格探针各有结论与台账条目；`Controller` 与 `BusinessTransactionScope` 上的四个原子写方法删除，用到它们的测试逐个裁定 | REQ-04、REQ-05；REQ-02、REQ-07 各一条竖切 | 无 | 契约 2 全部；契约 1 的 B (2) 对这四个符号；契约 3 的 C 类对这两个测试文件；A 类对照的第 (4) 段 | R-03 | `h-cells-open(down)`，初值 42 | 5 |
| M-02 人口与处置清单 | `population.md`：人口 416 行固定；已锁定 117 行；其余每行有处置与裁定步（契约 1 C 类「裁定时点与处置清单」），没有处置的行为 0；D-19 的写声明清单与 P1 输出（复评 c20 改写，原为「全部成员有归类」；复评 c23 把第 9、10 步的事实表移入 M-04 第 (2a)(2b) 步，原文的结果一栏见快照 `review-c23`） | REQ-01（人口与处置；归类在各裁定步） | M-01 | 契约 1 的 B (1)；处置清单的覆盖命令；P1 的输出可复跑 | R-05 | `m02-open-steps(down)`：第 8 步起尚未接受的步数，复评 c20 换量，初值 3；复评 c23 移出第 9、10 步后为 0，余下的是第 25 圈的收口核验 | 19（复评 c23 定为实际：第 6–24 圈，含复评 c6、c10、c14、c16、c18、c20、c23；收口与 M-03 第 (1) 步同在第 25 圈，不另计；历次 15、21、29、31、39、41、21） |
| M-03 存储一侧 | `src/internal/kernel` 落地；M-02 派生出的 `ERStorage` 写方法全部带能力参数；`Controller.storage`、`Controller::driver()`、`with_transaction` 按 D-03 关闭，`Controller::read_replica_driver` 按 D-15 关闭；D-16 的三个访问器加闸并有按描述符取载荷的只读入口（证明形态按 D-16 (iii)，复评 c25 改），D-17 (i) 的两个 `set_blob_store` 删除；M-02 归为「本项关闭」、处置为加闸的其余存储一侧符号同样关闭；处置清单标「M-03 末」的行在 M-03 最后一个提交上逐行裁定，未知 0 | REQ-01（标「M-03 末」的行）、REQ-02、REQ-03、REQ-07 第一类 | M-02（实际依赖的只是第 1–8 步的产物：3.6 的写方法名单与处置清单，都已在第 23 圈锁定；M-02 的收口核验与本里程碑第 (1) 步同在第 25 圈，复评 c23） | 契约 1 的 B (2)(3)(3a)(4)(5)，(2)(3)(3a) 只对处置或前提在本里程碑落地的行（存储一侧）；契约 1 的 C 类（标「M-03 末」的行）；A 类对照的第 (1)(2)(3) 段；契约 3 的 B 类 | R-09 | `ungated-storage-symbols(down)`，初值为 M-02 派生出的写方法个数，加上 M-02 归为「本项关闭」、处置为加闸或改为私有的其余存储一侧符号个数（本提交上 44 + 4 + 3 = 51：`Controller.storage`、`driver()`、`read_replica_driver`、`with_transaction`，加 D-16 的三个访问器 HX-116、HX-118、HX-119；复评 c10 按 D-15 由 47 改为 48，复评 c14 按 D-16 改为 51；D-17 (i) 删除的两个 `set_blob_store` 按 B (2) 另核，不计入）；第 (4) 步起换为 `unadjudicated-m03-rows(down)`，初值为处置清单标「M-03 末」的行数；复评 c30 换为 `m03-rows-open(down)`，初值 36（第 (4) 步 A、B 两批要裁定的行） | 8（复评 c30：已用第 25、27–30 圈共 5 圈，余 3；复评 c25 为 10，由 8 修正） |
| M-04 跨包管道、属主绑定、统一授权与计算族裁定 | 第 (2a)(2b) 步的事实表：写声明的请求种类与 P1 的排除表、事件通道与异步引擎的写入对象（复评 c23 由 M-02 移入）；处置清单中处置为加闸的管道符号与 `ComputationContext::new` 全部带能力参数；计算的属主只能来自 schema 声明（D-11、D-12）；计算的输出只能改动声明的目标（D-13）；替计算写入的授权只有一处推导（D-19）；内核各包与测试相应改写；处置清单标「M-04 末」的行在 M-04 最后一个提交上逐行裁定，未知 0 | REQ-01（计算族）、REQ-02、REQ-03、REQ-07 | M-03 | 第 (2a)(2b) 步的事实表由验收者对照源码逐行核对（独立性的可核对条件适用）；契约 1 的 B (3)(4)(5)；A 类对照的第 (5)–(8) 段；契约 1 的 B (7)；D-11 (ii) 的红转绿证明；D-19 的 P1（含排除表）、P2；契约 1 的 C 类（标「M-04 末」的行）；契约 3 的 B 类 | R-07、R-10、R-11 | 第 (1)–(7) 步 `ungated-plumbing(down)`，初值为处置清单中处置为加闸的管道符号个数加 2；第 (2a)(2b) 步不改变它，这两步由第 7 节的核对点跟踪；第 (8) 步起换为 `unadjudicated-m04-rows(down)`，初值为处置清单标「M-04 末」的行数 | 28（复评 c30 按判断上限 20 由 38 修正；复评 c25 由 25 修正；算式见第 7 节） |
| M-05 直写入口换成测试支撑入口 | `TestWriter` 落地；`Controller` 的七个直写方法与 `ManagedRuntime` 的两个转发删除；第一类单元改经 `TestWriter`，第二类单元逐个裁定 | REQ-02、REQ-07 | M-03 | 契约 3 的 B 类与 C 类；契约 1 的 B (2)(6) | R-04 | `direct-write-units(down)`，初值为第 1 步删除符号试编译时编译器报出的单元数 | 20（复评 c36 由 25 修正：第一类改写合为一步、删除提前；复评 c30 按判断上限 20 由 36 修正；复评 c25 由 13 修正；算式与分支见第 6、7 节） |
| M-06 作用域与审计回调的写面 | `BusinessTransactionScope` 的七个直写方法、`StorageTransactionScope` 及 `run_in_storage_transaction`、审计回调上下文的两个写方法删除；其单元全部按第二类逐个裁定；H-3 按结论处置 | REQ-02、REQ-05、REQ-06、REQ-07 第二类 | M-01、M-05 | 契约 3 的 C 类；契约 1 的 B (2)；H-3 复现时的红转绿证明 | R-06 | `class2-units-open(down)`，初值为第 1 步由编译器报错取得的单元数 | 10（复评 c36 由 9 修正：加 M-06 末一步与重叠单元；复评 c30 按判断上限 20 由 12 修正；复评 c25 由 8 修正，见第 7 节） |
| M-07 文档、终验与 PR | `README.mbt.md` 与各文档同步；人口在最后一个提交上重新派生并复核，新增的行与声明有变化的行逐行裁定，全体未归类 0；PR 开出并含迁移对照、OOS 汇总与台账索引 | REQ-01（终验）、REQ-08、REQ-09、REQ-11、REQ-12；三份契约的终验 | 全部 | 三份契约全部命令；A 类对照的九段；人口复核（见步划分） | R-08 | `open-reqs(down)`，初值 4 | 2（复评 c55b 由 4 修正：第 (2)–(5) 步并入 M-04 的整体核对；复评 c25 由 5 修正：第 (2) 步的比对命令前移到 M-03 第 (3b) 步构建；复评 c20 由 7 修正；复评 c6 由 3 修正） |

**步的划分由主 agent 管理（复评 c36）。** 冻结的是决定、契约、里程碑划分与完成条件。里程碑之内的步怎样切、合并、排序，是主 agent 的计划，按任务文件 P-17 (iv) 安排，在派发记录里写明理由即可，不经评审。下文各里程碑的步列表是建议的排法，不是约束。改排法时，若某项契约检查因此少做或换了对象，那是改契约，仍经评审。两路配对另按「派发的补充」(2)。
- **依据在任务文件本身。** 「对话边界」列的冻结项是已有决定、验收契约、里程碑划分、核心目标的确立方式；「何时复评」③ 列的是决定、契约、里程碑划分、授权边界。两处都没有步的划分。准入分类下「切片与步的大小」一句明写「不是冻结项」。P-17 (iv) 把排序交给主 agent。
- **这改变了此前的读法。** 设计与报告一、报告二都把第 6 节的步划分当作冻结项（例如报告二称「(1b)–(4) 四步是冻结的步划分」），所以步的合并、先后都送了评审。本次按任务文件的原文改正。负责人 2026-12-21 的话（「作为架构师和管理者，灵活地管理整个过程」）与这一读法同向，但本条不以它为依据。

**M-01 为什么是竖切。** 它在一个写面（两个持有者上的原子写）上走完三份契约各自最没把握的一段：探针给出执行结论并入台账（契约 2），生产符号删除并在 `.mbti` 上核对（契约 1），以它为被测对象的测试逐个裁定后通过完整门禁（契约 3 的 C 类）。能力参数机制不在 M-01 里再走一遍，因为它已在立项期的两条全树切片上通过完整门禁（F-6）。

**量反映不了的完成条件。** M-01：四个原子写方法的删除与其测试的裁定（第 4 步不改变进度量）。M-02：句柄类型的闭合定义与其派生命令；不含「归类」「依据」两栏的人口视图可由生成脚本复跑得到（复评 c6）；处置清单与 P1 的输出（复评 c20；第 9、10 步的设计输入由复评 c23 移入 M-04）。M-03：`with_transaction` 撤出根门面；可执行文档按契约 3 改写；第 (3b) 步的比对命令与它的正反对照（复评 c25）；处置清单标「M-03 末」的行在 M-03 最后一个提交上裁定（复评 c20）。M-04：第 (2a)(2b) 步的事实表与 P1 的排除表（复评 c23）；D-11 (ii)、D-11 (iv)、D-13 (iv) 的台账条目；D-19 的 P1 输出与 P2 探针。M-05：`moon.pkg` 导入位置的核对；七个方法与两个转发的删除。M-06：H-3 的处置；D-14 列出的失去写者的状态、注释与测试名已清除；处置清单标「M-06 末」的行在 M-06 最后一个提交上裁定（复评 c20）。M-07：PR 的状态与描述内容；沿用的行都由第 (2) 步的比对命令判为未变，其余行在各自的裁定步裁定过。

**初始的步划分。** 探针步与归类步是逐项裁定步，按「首步 4–6 条校准，之后每步 8–12 条」划分；其余是门禁主导步，按可独立验证的竖切划分。

**步的大小按证明方式分档（复评 c20，账本 N-28）。** 第 20 圈之前的实测表明，每圈的成本近似固定（工作者约 18–25 分钟、验收者约 10–19 分钟），限住批量的是判断数上限。此后按本步结论由什么证明分三档：
- **派生与确定性核对**：由命令或编译器判定、验收者复跑命令全查的内容，例如处置清单的覆盖与决定点名、写集表、P1 的输出。不设行数上限，不计判断数。
- **有命令给出共用条件的标签裁定**：判断上限 20（下一段），按第 6 节 M-02 的计法；孪生行的逐行事实全由命令给出、验收者对每一行复跑该命令的，整组不受 30 行上限约束。
- **需要读代码裁定写入对象的行**：判断上限 20（下一段），行数上限 30 不变。

每种新的写法在它第一次出现的步只交 4–6 条校准（任务文件「步的大小」）。理由：任务文件限制的是独立判断的条数，不是行数；把命令能判定的部分也计入上限，只会增加圈数而不提高召回。

**判断上限 20（任务文件 P-20，复评 c30 核准，账本 N-42）。** 自第 32 圈起，逐项语义裁定步每步至多 20 个判断，原为 12。**第 55 圈起恢复 12**：下面的条件 (ii) 触发，首验接受 11/16，低于 6/8（账本 N-185）；本节与第 7 节里按 20 算的步数改用 12。适用于本节的两档、契约 3 C 类的断言组、M-04 第 (2a)(2b) 步的事实表。每一行仍逐项核查，不抽样。
- **与任务文件「步的大小」的关系。** 那一段写「每步控制在 8–12 条」「禁止将二十条以上独立判断捆成一步」。P-20 是负责人此后对同一事项的明文授权，数字写的就是 20，所以 20 是上限，超过 20 的仍禁止。那一段的首步 4–6 条校准照旧，每种新写法第一次出现时适用。
- **行数上限 30 不变。** 验收者逐行读依据，成本随行数增长；按 20 个判断计，M-04 第 (8) 步每步约 28 行，仍在 30 之内（第 7 节）。
- **生效条件。** P-20 要求 M-03 第 (4) 步首批校准被接受，第 30 圈已接受。该圈验收者一侧的独立性条件不成立，但 P-20 没有把独立性列为条件；这一缺口由契约 1 C 类「验收者的读入步骤」修正，并由下面的回退条件 (iii) 兜底。
- **回退条件**，由验收者在每个裁定步判定，主 agent 在派发记录里写明：
  - (i) 某种写法第一次按超过 12 个判断送验收、首验不接受，该写法退回 12。写法指：M-03 与 M-04 末的人口行裁定、M-04 第 (2a)(2b) 步的事实表、契约 3 C 类第二类断言组。
  - (ii) 自第 32 圈起累计的裁定步中，首验接受率低于基线 6/8，或每步阻塞卡片数高于基线 0.375（基线取第 9–25 圈，第 27 圈派发记录），全部写法恢复 12，记入运行记录。至少有 4 个裁定步才判定。
  - (iii) 按 20 送验收的步里，验收者一侧的独立性结构条件不成立的累计达到 2 步，全部写法恢复 12。
    - 复评 c42 写明两个用词。「按 20 送验收的步」指判断数超过 12 的裁定步。「验收者一侧的结构条件不成立」指独立裁定用到了「读入步骤」第 1 步列为不得先打开的内容。
    - 第 40–43 圈六次都不计入，计数仍为 1，逐次理由见账本「结论 · 运行期复评 · c42」(E)。
- 旧条文中「升到 16 的条件」（M-02 一段「上限」）与本段并存时，以本段为准。

**新定义先试跑（复评 c25，账本 N-32）。** 这一条约束所有角色写进设计或验收记录的东西：新的定义、判据、取值表、步长、估算。
- 写进去之前，先在它的全部对象上运行一次，并对至少一个已知的反例运行一次，看它能否分出来。
- 估算写出算式与每个输入的出处。输入是取数报告里的数、没有复跑的，标「取数，未复跑」。
- 输出存 `evidence/`，正文引用它的位置。
- 验收者与下一次复评核对：试跑的输出存在，正文引用的数与输出一致。缺试跑的，按未闭合处理。

理由：前 24 圈的 13 个非前进圈里，约 5 圈出自复评新写、未在全体上试过的定义或估算，约 6 圈出自立项留下的定义缺口（`evidence/process-review-1/rework-root-causes-and-premortem.md`）。

**契约 3 C 类的判断数（复评 c25，账本 N-33 (c)）。** 第二类的裁定对象是契约 3 C 类写的「每一组涉及被删写面的断言」，所以判断按断言组计，不按单元计。计法沿用第 6 节 M-02 一段的孪生规则：
- 同一单元里处置相同、理由除断言位置外逐字相同的组，合计 1 个判断。
- 处置为「留在测试支撑入口」的单元，若它的行范围经契约 3 B 类的反向替换后与基线逐字节相同，「断言未变」一句就由命令给出。这样的单元整体计 1 个判断，验收者对每个单元复跑该命令。

每步至多 20 个判断（复评 c30 按 P-20 由 12 改），首步 4–6 组校准。按单元计会把每单元约 5 组（M-05 第二类 `G_seg` 合计 248，47 个单元）压成 1 个，违反「步的大小」的目的，不采用。

**预登记的分支（复评 c25，账本 N-33 (h)）。** 下列条件在所在步的验收时由验收者判定。命中时，按写好的算式改步数与 `C`，不另起复评；只有算出的结果超出第 7 节的区间，才提请复评。主 agent 在派发记录里写明用了哪一条。
- **B1 · M-04 第 (2a) 步首批。** 首批 6 个写声明验收时，用实测的判断数推算第 (2a)(2b) 步的剩余步数，算式为 ⌈(剩余行数 × 首批的判断数 ÷ 6) ÷ 20⌉（复评 c30 由 ÷ 12 改；回退到 12 时用 12）。
- **B2 · M-04 第 (8) 步首步。** 首步验收时，用实测的「判断数 ÷ 行数」乘以 282（复评 c30：原 274 行加第 30 圈与该次移入的 7 行；复评 c32 加 HX-131），代入 1 + ⌈(J − 5)/20⌉，替换第 7 节里的 J（复评 c30 由 /12 改；回退到 12 时用 12）。
- **B3 · D-19 的派生档。** M-04 第 (6)(7) 步交出 D-19 的 P1、P2 之后，若同时满足三条：P1 在第 (7) 步提交上报出的、未被排除的写声明为 0；P2 的探针全部通过；该行不是 P1 的停止点，且第 (2a) 步事实表列出的它的每一种写请求都有 P2 探针覆盖。满足的行，依据只引「写入经 D-19 的授权规则」时，可以按「有命令给出共用条件的标签裁定」档成组裁定，不受 30 行上限约束；名单由命令给出，验收者逐行复跑。第三条是复评 c25 加的：复评 c23 裁定 1 不取「P1 为 0 加 P2 通过」作证明，理由是 P1 看不见停止点内部漏看的请求部分（E3），P2 只覆盖写了探针的种类；第三条把这两种情形都排除在外，所以 B3 不与那条裁定冲突。
- **B4 · M-05 第 (6) 步首批**（复评 c36 由第 (5) 步改，并删去「若实测值 ≤ 2，每步 8–12 个单元」一句，见第 6 节 M-05）。用实测的「每单元判断数」乘以剩余第二类单元数，代入 ⌈·/20⌉（复评 c30 由 /12 改；回退到 12 时用 12），替换第 7 节 M-05 的第二类步数。
- **B5 · M-06 第 (1) 步。** 与 B4 同法。

**派发的补充（任务文件 P-19，复评 c25 核准）。** 下面两项从第 27 圈起试行 4–6 圈。

**(1) 顾问调用。** brief 在「派发与 brief」的四项之外加下面一句，原文如下，不加别的话：

> 本次运行中顾问工具只调用一次，时点在产出与记录写完之后、最后一次提交之前。

**(2) 两路并行。** 条件与做法如下。
- **允许并行的组合。** 两路中至多一路改 `src/`，另一路只读一个固定提交上的代码、只写文档与证据。两路改动的文件集互不相交；裁定的行集互不相交，按编号集合核对。已定可以并行的组合：
  - M-03 第 (3) 步 ∥ 第 (3b) 步；
  - M-03 第 (4) 步起的裁定批 ∥ M-04 第 (1)(2) 步；
  - M-04 第 (8) 步起的裁定批 ∥ M-05 第 (1a)–(4) 步。
  - 原第 4 项「同一里程碑校准批被接受之后的两个裁定批」由复评 c30 删去（账本 N-44 (5)）。理由：每个裁定批都改 `$D` 的生成器输入与 `population.md` 的计数行，两路改动文件的交集不止 `population.md`，过不了下面的合并前核对。要合并，就得先把生成器输入按行分片并在合并时重新生成，这是新的定义，要先试跑。上限 20 之后，M-03 余下两批、M-04 第 (8) 步约 10 批；两个裁定批并行，省下的圈数抵不上这份定义与核对的成本。裁定批只串行，可以与改 `src/` 的步配对（上面第 2、3 项）。
  - **复评 c36 核准的组合**（任务文件 P-19 (iv) 要求「哪些步可以并行」由独立评审核准并写进设计；第 7 节的排程用的就是这些）：
    - M-04 第 (2a0) 步 ∥ M-05 第 (1a) 步；
    - M-04 第 (2a)(2b) 步各批 ∥ M-05 第 (1b)(5) 步、M-04 第 (3)(4) 步。第 (3)(4) 步不以事实表为输入，事实表是第 (6) 步的输入（报告一第 3 节）；
    - M-04 第 (8) 步的非校准批 ∥ M-05 第 (6) 步起的各批、M-06 的各步；
    - M-06 末 6 行的裁定步 ∥ M-07 第 (1) 步。
    - 校准批可以配另一个里程碑的非校准步（上面第 2 项里 (2a) 首批配 (1b) 即是）；同一写法的校准批与它的余批不并行。理由：不让校准批并行，为的是先看口径再推同一写法的余批，配一个无关里程碑的步不影响这一目的。
    - 裁定批之间按分片并行（报告三 L7）与跨里程碑配对争同一条通道。只读一路在第 7 节的排程里不在关键路径上，本次不核准它。（复评 c51 改：第 (8) 步现在在关键路径上，核准见下一条。）
  - **两个裁定批可以并行（复评 c51，账本 N-88 (2)、N-91 (B)；取代 N-44 (5) 与上面「裁定批只串行」一句）。** N-44 (5) 缺的那份定义已经试跑过（`evidence/step8-early/report.md` 第 6 问，复评另跑一个变体，`evidence/cycle-51/review-c51/02-b-*`）。
    - **要成立的性质。** (i) 合并的结果等于从两路输入的并集重新生成的结果，也等于两批先后做的结果。(ii) 任一批的依据不引用另一批正在裁定的行；只引用已锁定的行与本批的行。
    - **做法。** 每批一个自己的生成器输入文件，不追加进同一个 `classified.py`。合并之后重新生成 `population.md`，提交的是重新生成的结果，不是 git 合并的结果：计数行会被 git 无冲突地合成错值（调查与复评两次试跑都出现），没有冲突不说明合并正确。
    - **放在一路里做的。** 校准批；改规则、模板或 `disposition.py` 的批，因为它们改变另一批的行怎样生成；原地重裁已锁定的行，改的是共用的旧输入文件，全部归同一批；`population-additions.md` 是手写的表，要裁定的行相邻，全部归同一批。后两种只要求归同一批，那一批可以与另一批并行。
    - 三路同时（两路裁定加 M-06）超出 P-19 的授权，不核准，由主 agent 连同数字报负责人。（负责人 2026-12-22 已允许，范围与前提见任务文件 P-24。）
  - **此后不再逐对核准（复评 c36）。** 负责人 2026-12-21 对主 agent 说：「不要加这些机械式的条文……作为架构师和管理者，灵活地管理整个过程」。按这一方向，上面的列举不再是穷尽清单：哪两步配对、先后怎样排，由主 agent 按本段的三个条件（至多一路改 `src/`、文件集与行集不相交、开始条件互不依赖）自己定，在派发记录里写一句理由。
    - 理由：这次积下约十对待核准的组合（报告一第 3 节、报告二第 4 节），都只是这三个条件的实例。
    - **生效条件**（同复评 c32 对 P-21 的写法）：负责人这段话记进任务文件之后的第一圈起生效。未记之前，只用上面核准的组合。
- **不并行的组合。**
  - 两个都改 `src/` 的步。
  - 同一写法的校准批与它的余批。
  - 一路的开始条件取决于另一路结果的两步，例如 M-03 第 (2)(3) 步、M-04 第 (2b) 与 (5) 步、M-04 第 (2a) 余批与 (6) 步。（复评 c36 删去原例「M-04 第 (2a) 与 (3) 步」：事实表是第 (6) 步的输入，不是第 (3)(4) 步的，报告一第 3 节。）
- **工作副本与分支。** 每路有自己的 worktree 与分支，从同一个任务分支提交上开出。每路起自己的工作者与验收者，按「模型放置」指定模型。
  - **位置（复评 c30 按 N-40 (1) 补）。** 执行环境的钩子拒绝文件写入工具写会话目录之外的路径。工作副本建在任务分支工作副本之内、已被忽略的 `prompt/output/lanes/lane-<a|b>`，派发前主 agent 用文件写入工具试写一次。被拒时停下来问主 agent，不自行切换会话的工作目录。
  - **移除（N-40 (5)）。** lane 目录嵌在任务分支工作副本里，按目录树遍历的派生脚本会看到多份 `src/`。合并之后、派发下一步之前，主 agent 移除两个 lane 工作副本。
- **各路写哪些文件。**
  - 每路只写自己的产品文件（如有）、`evidence/cycle-<c>/lane-<a|b>/`，以及本路裁定行所在的 `population.md` 或 `test-changes.md` 行。本步契约要求的登记文件也算本路的文件，例如 `population-additions.md`、`docs/escaped-defects/` 的条目（N-40 (2)）；它们计入合并前核对的交集。
  - 验收结论写在本路证据目录的 `acceptance.md`，运行记录写在本路证据目录的 `retro-entry.md`。
  - 状态头、验收记录、`retro.md`、账本，两路都不写。
- **合并。** 两路都验收结束后，主 agent 依次合并两路分支，规则如下：
  - 合并前核对三件事：两路的 `git diff --name-only <起点>..<分支>` 交集只含 `population.md`、`test-changes.md` 或 `population-additions.md`（复评 c36 加后者，报告一第 3 节：M-05 第 (1a) 步补 `TestWriter` 的行，第 (8) 步裁定 HX-131 与 D-12 的四行，都写这个文件）；这些文件在两路里改动的行编号集合不相交；只读的那一路 `git diff --name-only` 里没有 `src/`。
    - **两路都是裁定批时（复评 c51）。** 第一件不变，生成器输入各写各的文件，所以不在交集里；第二件的「行编号」指 TR、HX 一类的编号，不是文件里的行号，因为计数行与小节合计两路都会改；第三件对两路都适用。合并后另做两件：重新生成 `population.md` 并提交生成的结果；运行 `check`，违例为 0。
  - **第 (8) 步读的源码钉在固定提交上（复评 c36，报告一第 3 节）。** 主 agent 在第 (8) 步首批的派发记录里写下 `M4`：M-04 第 (6) 步（含返工）被接受后的任务分支提交。第 (8) 步各批的裁定都读 `M4` 的 `src/`，验收者读入步骤第 3 步的「源码读 `P^` 的 `src/`」在这些批里改为读 `M4`。另一路在 `M4` 之后对非测试代码的改动，由 M-07 第 (2) 步的比对命令判沿用或重裁。
    - **`M4` 的取法（复评 c54，账本 N-141；取代「M-04 第 (6) 步被接受后的提交」一句的时点）。** 要成立的性质：一批的依据读到的声明，在它裁定之后不再因已经排定的步而改变文字；否则那一行到 M-07 第 (2) 步要重裁。
      - 已经排定、还要改 `src/` 非测试代码的有两处：卡片 4 的返工（`src/runtime/read_query.mbt`），与 M-06 第 (5) 步（删除七个直写方法，连带改 `ComputationContext` 的四个写方法、它的构造与 `Scheduler` 的传播入口）。所以 `M4` 取两处都接受、合并之后的任务分支提交，第 (7) 步的派生只在它上面重跑一次。
      - 不必都等 `M4`。A2 与两处改动都不相交，可以先在返工接受之后的提交上裁定；`M4` 定下之后，对它引用的声明核对一次文字未变即沿用，变了的行重读。A1 等第 (5) 步：26 行里 3 行就是被改的声明，另有 9 行的条目点名了被改的构造 `ComputationContext::new`。A3 起本来就等 A1。
      - 第三处已排定的改动是 H-3：它已复现（R-03），M-06 照 P-7 (a) 改 `BusinessTransactionScope::dispatch`，可能给 `RuntimeError` 加一种错误。`M4` 不等它：10 批里条目点名这个作用域或 `RuntimeError` 的只有 HX-140（A9）与 TR-113（A8），两批都排在 H-3 之后，这两行读 H-3 接受之后的提交。依据另外引到它改过的声明的，由 M-07 第 (2) 步判沿用或重裁。
    - **`M4` 再定一次（复评 c55，账本 N-207）。** 照上面那条性质，`M4` 取 lane-a 的上下文与计时器、lane-b 的 M-06 返工都合入之后的提交。
      - 已裁的 107 行里，88 行按沿用判定要重裁，在新的 `M4` 上一次做完（`evidence/cycle-55/review-c55/04-carry.txt`）。合入之前不再裁会被它们改到的行。
      - **对应表一步（N-195、N-196）不必等。** 它把 `table_map` 的读改成带能力参数的访问器，与契约 3 B 类第 1 条还原 `storage` 的写法相同。这一步的工作者把 `table_map` 加进 `carry.py` 的还原规则，做一条正对照与一条反对照。试改上这样还原之后，它使要重裁的行增加 0；不还原是 50。依据写到对应表本身的行（N-195 (4) 所列），与计算图的一半，仍等它合入。
  - `git merge` 有冲突时，后合并的那一路不合并，下一轮重做，它的验收者复核冲突的部分。
  - 合并之后，主 agent 把两路的 `acceptance.md` 原样按路序拼进验收记录，把两路的 `retro-entry.md` 原样追加进 `retro.md`，用 `diff` 核对确为逐字搬入。
  - 然后执行一次 `cycle advance`。
- **圈与状态头。** 一轮记一圈，不论一路还是两路。具体写法：
  - `current-milestone` 取两路中较早的里程碑。
  - `progress` 追加该里程碑的量；另一路的量写在它的 `acceptance.md`。
  - `next-step` 写成「A 路：…；B 路：…」。
  - **下一步由谁写（N-40 (3)(4)）。** 每路验收者在本路 `acceptance.md` 写本路的下一步及其预期。主 agent 合并后把两条拼成 `next-step`，不加新的要求。两条不构成上面允许的组合时，下一轮单路，先后按任务文件 P-17 (iv) 排，主 agent 在派发记录里写明顺序与理由。
  - `C` 按轮计。复评 c36 起第 7 节的估算计入并行节省，并在第 7 节登记回退分支 B6：并行轮的对照量变差时，按串行重算。
- **一路被退回。** 另一路被接受的结果照常合并。被退回的一路在下一轮返工，可以与另一路的新步再配对，配对条件照上文。
- **试行的对照。**
  - 对照量：首验接受率，按每路每步计；每步的阻塞卡片数。
  - 基线是第 9–25 圈的同一组量。主 agent 在试行第一圈的派发记录里写出基线的数值与取数命令。
  - 4–6 圈后，两个对照量中任一个比基线差，顾问与并行两条一起恢复原条文，并记入运行记录。两条同时试行，变差时无法分清是哪一条的影响，所以一起恢复。
  - **第 27–30 圈的结果**（第 31 圈主 agent 的提请记录）：首验接受 5/5，基线 6/8；阻塞卡片 0，基线每步 0.375。两项都不比基线差，两条保留。并行只用过一轮，仍在试行；第 32 圈起按上面改过的组合继续计量。
  - **第 31–36 圈**（复评 c36 核对）：并行仍只用过第 28 圈那一轮（`evidence/` 下只有 `cycle-28/lane-a`、`lane-b`）。顾问一条：首验接受累计 9/9、阻塞卡片 0，不比基线差，保留。并行一条的 4–6 圈试行从第 38 圈重新计起，对照量与基线不变。

- M-01：(1) H-3 与 H-4 的 6 格探针与台账，兼作探针写法与台账格式的校准；(2) H-1 的 12 格；(3) H-2 的 12 个探针，各在两个方言上运行，共 24 格；(4) 删除四个原子写方法，受影响的两个测试文件按第二类裁定。全部 Opus 5.5 high。
- M-02：(1) 派生全部人口行并归类其中 4–6 行校准口径，人口的来源是汇点追踪、F-15 的三份清单（重新派生）、`ComputationOutput`、`AsyncComputeOutcome`、`AsyncReturnApplyResult` 的每个变体，以及 D-12 列出的引擎公开函数与新增公开符号；第 6 圈验收后返工（卡片 1、2）。(2) 起按组推进：G1、句柄外露、`ComputationContext` 的写方法、`Controller` 与 `runtime` 其余到达写汇点的公开符号、`async_computations` 与 `migration`、开放 trait 与回调。每步不超过 12 个独立判断、不超过 30 行（复评 c6 修正，原为每步 8–12 行）。几行算作一个判断，当且仅当它们依据中共用的部分由同一条可复跑命令给出（例如沿 `evidence/cycle-6/derive/all-edges2.tsv` 求出的必经人口行集合，或同一组 `.mbti` 行），各行只在「本符号多做了什么」上不同；各行仍各写归类与依据（契约 1 C 类）。共用部分第一次出现时算一个判断：验收者用该命令复核每一行都满足共用条件，并在人口里找出至少一行不满足它的作为反例，说明这个条件能把不属于该组的行分出去。第一个按组推进的步只含两组，用来校准这一做法。理由：「步的大小」限制的是独立判断的条数，目的是工作者会话可靠、验收者首验召回高；共用部分由命令确定时，同组各行的增量判断很小，每步 12 个判断、30 行仍在这一目的之内；已测得 3.1 中 42 个计算 handle 实现到汇点的路径全部经过 `ComputationContext` 的公开方法，即 TR-145–162 中的 18 个（`evidence/cycle-7/review-c6/verification.txt` 第 2 节），这类共用条件确实存在。

  **判断数的计法（复评 c10 统一）。** 第 2 步按组内归类相同的行合计，第 3 步大多逐行计，两步计法不一（第 10 圈验收记录「不阻塞的记录」第 3 条）。此后一律按下面的计法：
  - 每组的共用条件计 1 个判断。
  - 组内每行各计 1 个，「孪生行」合计 1 个。孪生行指归类相同，且依据除符号名、`文件:行` 与共用命令给出的逐行事实外逐字相同。例如同一操作的 `_in_tx` 与非事务两种形态，或只差一个构造参数的两个构造函数。
  - 工作者在 `population.md` 第 6 节写出每组的孪生行划分；验收者核对每对孪生行确实满足上面的条件。

  **上限。**
  - 按此计法，每步不超过 12 个判断、不超过 30 行。
  - 自第 7 步起判断上限为 16，行数上限仍为 30（复评 c14）。16 仍低于「步的大小」禁止的二十条以上。
    - 复评 c10 预先登记的条件是第 4、5 步首验接受、按提交顺序独立裁定且全部一致。按提交前读到的内容逐圈核对（`evidence/cycle-15/review-c14/verification.txt` 第 1 节）：第 4 步不满足，验收者事先读到了提案里的处置计数与前提文字；第 5、6 步满足其目的，事先读到的提案里没有任何一行的归类、处置或依据，只有设计里本就写明的决定与编号、计数。
    - 第 5、6 步是连续两步首验接受、独立且全部一致，达到了该条件要的证据。
  - 此后任一步出现裁定不一致，回到 12。
  - **第 7 步出现了依据上的不一致（第 16 圈卡片 1），自第 7 步返工起回到 12（复评 c16）。** 复评没有另定的理由：这一次的不一致是系统性的同一误区，第 16 圈双方一致的 TR-151 至 TR-153 也在其中（F-17 的 E3）。再升到 16 的条件与复评 c10 预登记的相同：此后连续两步首验接受、按提交顺序独立裁定且全部一致。复评 c20 加一条：这两步的「独立性的可核对条件」（契约 1 C 类）都成立。
  - 3.6 的存储写方法按 D-03 整组机械登记，计 1 个判断，不受 30 行上限约束。

  全部 Opus 5.5 high。本里程碑各步不改可执行代码，验收不建干净环境。

  **第 4 步（复评 c10）。** 是派生步，性质同第 1 步，不归类新增的行。内容依次为：
  - 按契约 1「汇点集与句柄基础集按派生定义」补齐定义并重新派生人口，新行接在各节已有编号之后，HX-084–HX-086 与新行的编号都钉进 `row-ids.tsv`；
  - 给全部「本项关闭」行写上处置；
  - 就扩大后的汇点集，对已锁定行中依据枚举了句柄剩余能力的行做定向扫查。

  每步 12 个判断的上限管归类判断。本步的写能力 trait 表与类型排除是契约定义的派生，由验收者全查（P-6），不计入；定向扫查每行计 1 个判断。新增行从第 5 步起按组归类。

  具体要求写在验收记录「下一步要达成的结果」。

  **第 7 步返工（复评 c16）。** 性质同第 4 步：先派生，再按派生结果修正依据。内容依次为：
  - 按契约 1 C 类「保留行的写集按存储方法实际写入的对象写」，派生写集表。表是派生，由验收者全查，不计入判断上限。
  - 按写集表与 D-04「所写对象与写集」重写 TR-154、TR-164 的写集一句；按 D-13 (iv) 重写 TR-151、TR-152、TR-153 的写集一句并加前提。五行标签预计不变；依据改动后，验收者独立重新裁定。
  - 按同一条做已锁定行的定向扫查。扫查本身是确定性核对，不计入上限；重开的行各计 1 个判断。五行改写合计 5 个判断。重开的行使判断数超过 12 时，超出的行移到下一步。
  - TR-158 与 HX-006 留到下一个按组的步。TR-158 按 D-11 (iv) 归「内核跨包管道」、加闸，并以该款的不变量为前提；HX-006 按「只交出句柄」一条归类。

  **第 7 步第二次返工（复评 c18）。** 第 18 圈卡片 2 的补救，性质仍是派生。内容依次为：
  - 把契约 1 C 类「对象一栏怎样算穷尽」的 (A)–(D) 与决策表写进 `population.md` 第 1 节 (xiii)，每格带出处；附录 F 已锁定的行按它核对，不改写。
  - 附录 F：SW-027 补上 (A) 报出的一类对象及决定它的声明，SW-024 经「同」继承；SW-025 的对象一栏改为带条件的形式；SW-021 补「K5」编号。这三行之外的附录 F 行不动。
  - TR-154、TR-164 的写集一句按契约 1 C 类「引用的写法」改写。标签预计不变；有变的写明理由。
  - 定向扫查：已锁定的保留类行里，凡到达 SW-024、SW-025、SW-027 的，按改正后的表核对；行集由命令取得。重开的行各计 1 个判断，上限 12。

  **第 8–10 步（复评 c20 改写，取代原「(2) 起按组推进」中尚未做的部分）。** M-02 不再给未锁定的行写归类与依据；归类在契约 1 C 类「裁定时点」规定的裁定步做。M-02 剩下三步，都不改 `src/`：
  - **第 8 步：处置清单与写声明清单（派生档）。**
    - 按契约 1 C 类「裁定时点与处置清单」给 416 行各写处置与裁定步，写进 `population.md`，可由一条命令按处置、按裁定步提取。
    - 关闭类的处置引所依的决定，名单由命令从决定点名的集合取得：D-03 的 (vi)-4、D-04 的两句列举（「立项时已知的成员」与「本提交上已知的有」中由本条加闸的部分；「四个运行方法」即 `Scheduler` 的 `propagate*` 与 `initialize_all*`，本提交上是 TR-165–TR-168）、D-06、D-11 (i)、D-11 (iv) 的 TR-158、D-15、D-16、D-17。
    - 其余写「暂定」与暂定的类别。依据带前提的 19 行（契约 1 C 类「N-27 的计数更正」）写前提落地的那一步。
    - D-19 P1 在本提交上的输出，由一条命令给出：
      - 入口按 D-19 P1 的定义补全，即在 F-18 的 43 个之外补上异步引擎应用结果、迁移给上下文定属主（3.3 的 SC-006–SC-009）与外部过程引擎推进围栏的路径；
      - 检查名仍取现有 5 个属主检查；
      - 列出停止点与报出的声明。报出的声明与停止点合起来，就是第 9 步要读的写声明清单。
    - 顺带把附录 F 表头的「K1–K12」改为「K1–K13」（第 20 圈不阻塞的记录第 1 条）。
  - **复评 c23：第 9、10 步移入 M-04，在 M-04 第 (1)(2) 步之后、第 (3) 步之前执行，记为 M-04 第 (2a)(2b) 步。** 内容照下面两条，另有三处修改，写在两条之后。M-02 以第 8 步收口。
    - 理由：这些读的发现只能改 M-04。阅读集各行在附录 H 都标「M-04 末」，D-03、D-15、D-16、D-17 没有一条以它们为前提，M-03 的完成条件不依赖它们（`evidence/cycle-24/review-c23/verification.md` 第 2 节）。
    - 因此任务文件 P-16 (3)「推迟的是文字，不是发现」的目的，由「先于 M-04 第一个依赖它们的步（第 (3) 步）读完」满足；P-17 (iv) 要求编译器作裁判的 M-03 排在前面。
    - 原文是复评 c20 写的，见快照 `review-c23`。
  - **M-04 第 (2a) 步（原第 9 步）：写声明的请求种类（读码档）。**
    - 对第 8 步清单中的每个写声明，写出它的写请求里由调用方或 handle 选定的部分：实体或关系、列（含内联外键列与 `_isDeleted_`）、宿主建行的键列、全局键。各带 `文件:行`。
    - 对照钉住的绑定所声明的目标，标出越出的部分。E1、E3、E4 与 F-16 已知，应当被报出，作为回测。
    - TR-145–TR-149、TR-163 的写入对象与由谁选定，一并写出。
    - 新的越出各交一条在本提交上执行过的探针，输出放 `evidence/`；不改产品代码，处置在 M-04 第 (3)–(6) 步。
  - **M-04 第 (2b) 步（原第 10 步）：事件通道与异步引擎（读码档）。**
    - R-10：OV-003、OV-010、OV-017 三个事件变体，内建计算在哪些情形下报告非目标记录的事件；每种事件能经哪些钩子行（发件箱、定时触发、外部过程，及其 `before_commit`、`after_propagation_before_finalize`）引起框架表的写。
    - TR-007–TR-014：异步引擎各函数写入的对象与由谁选定。
    - TR-070–TR-072（复评 c30 加入，账本 N-46）：序列预留写入的对象与由谁选定。`ScopedSequenceHandle::new` 是公开的，目标与序列规格由调用方给；`reserve_sequence_range` 用调用方给的 `ERStorage` 与 driver 构造不带属主的上下文后写入。读码，未运行。TR-071 是 HX-001、HX-080、HX-081 的前提，所以先于它们读清。
    - 新的越出同样各交一条探针。
  - **复评 c23 的三处修改。**
    - **非替计算写入的声明。** 第 (2a) 步对每个报出的声明先写明它是不是替计算写入。不是的，写明它写的对象、对象由谁选定、属于哪一行人口的写；这些行就是 D-19 P1 排除表的输入。
    - **校准与分组。** 第 (2a) 步的首批是第 23 圈验收记录选的 6 个写声明（`ensure_group_host_by_key`、`create_owned_entity`、`apply_record_patch_in_tx`、`hard_delete_host_in_tx`、`set_internal_state`、`apply_migration_computation_output_in_tx`），覆盖已知的越出与两类入口，兼作校准。
      - 此后按第 6 节的计法，孪生行合计 1 个判断。
      - 分组可用三个由命令给出的键：P1 输出中停止点的守卫名（12 个停止点对应 5 个守卫）；到达该声明的入口组（`src/migration` 的 21 个只由迁移组到达）；直接调用的汇点种类（44 个声明 28 种，`evidence/cycle-24/review-c23/shape-output.txt`）。
      - 键相同只是分组的线索。汇点种类不是请求种类：最大的一组是迁移的 13 个 `S3:execute`，里面有锁心跳、运行状态、DDL 与集合回填，并不同质。孪生行仍按第 6 节的条件由验收者逐对核对。
    - **事实表的用途。** 这两步的表是 M-04 第 (3)–(6) 步的设计输入。M-04 末的裁定在改动之后的代码上重读，不把这两张表当作已锁定的依据引用。原文的「在裁定步，这些表由依据引用」作废：M-04 会改写这批声明，引用改动之前的表，等于把 c20 为计算族消掉的二次裁定请回来。
  - **步长。** 第 (2a)(2b) 步各不超过 20 个判断（复评 c30 按 P-20 由 12 改）、30 行；超出的移到下一步。
  - **产物的性质。** 这两步的产物是写入对象的事实表，不是归类。验收者对照源码逐行核对，并先于读工作者的材料在单独的提交里写下自己的表（契约 1 C 类「独立性的可核对条件」适用）。
  - 全部 Opus 5.5 high。
- M-03（复评 c25 改写第 (2)–(4) 步；原文见快照 `review-c25`）：
  - **(1)** `src/internal/kernel` 与 `ERStorage` 写方法加闸，调用点用编译器驱动的脚本改写。
  - **(2)** 内容如下：
    - `Controller.storage` 改为私有，另设带 `@kernel.Cap` 参数的访问器；
    - `Controller::driver()`、`Controller::read_replica_driver`（D-15）与 `@driver.with_transaction` 加闸；
    - `with_transaction` 撤出根门面，其余调用点改写。

    测试按契约 3 B 类第 1–3 条改写。README 的两处读按契约 3「可执行文档」一条改写。新访问器按契约 1 B (5) 在 `population-additions.md` 加一行。复评 c25 已在草稿上合跑过（`evidence/cycle-26/review-c25/`）：451 + 123 + 27 处调用点，113 个文件；`moon check` 在两个目标上均为 0；根包测试 225 个全过；反向替换正对照 1 条、反对照 4 条。导入块要改三处：`driver` 主导入加 `internal/kernel`；`computations` 与根包把它从 `for "test"` 移到主导入。
  - **(3)** D-16 的三个访问器加闸，并新增只读取载荷入口，按 D-16 (iii) 的五条与证明形态交付；D-17 (i) 的两个 `set_blob_store` 删除（复评 c14 按 N-20 补出）。契约 1 A 类第 (3) 段对三个访问器各补一段模块之外的攻击，另补一个经只读入口读载荷、应当通过的对照。
  - **(3b)** 构建 M-07 第 (2) 步的比对命令，并在本提交上运行（复评 c25 按 N-33 (e) 前移）。
    - 对 M-02 锁定的 416 行，在 `0a81e35` 与本步提交之间逐行比对，输出「沿用」「重裁」两个名单。
    - 正对照：所在声明与被引声明只因第 (1)(2) 步的记号而变的行，判为沿用。复评 c25 在草稿上试过这一归一化：非测试、非内部源码中自 `e225a67` 以来改过的 35 个文件，按序归一化后 32 个与基线逐字节相同，其余 3 个是 M-01 的删除、根门面撤出与新访问器；只删能力实参与参数时有 16 个不同（`evidence/cycle-26/review-c25/12-m07-normalisation.txt`）。
    - 反对照：人为改动一个被依据引用的声明体，相关行应判为重裁。
    - 本步属派生档。它不改 `src/`，可与第 (3) 步并行（第 6 节「派发的补充」）。
  - **(4) 起** 处置清单标「M-03 末」的 35 行逐行裁定，在 M-03 实现完成后的提交上进行。
    - 首批 4–6 行校准。这是任务文件 P-16 定下的「在前提成立的代码上一次裁定、依据引用写集表与探针」第一次实际运行，属新写法，所以设校准批；复评 c23 的「不另设校准批」作废。
    - 此后按第 6 节「步的大小按证明方式分档」。估 4 步。
    - **复评 c30 的改写。** 首批 6 行在第 30 圈接受。余下的按契约 1 C 类「前提随结论」「里程碑末的重裁」重排为两批，都在 `src/` 与 `49bba66` 相同的提交上，单路依次进行：
      - **A 批**：附录 H 标「M-03 末」的行中，除 TR-127（转发行，移 M-04 末）与 HX-001、HX-062、HX-073、HX-079、HX-081（句柄行，移 M-04 末）之外的 24 行，即 TR-004、TR-005、TR-112、TR-114、TR-116–TR-121、TR-128–TR-132、TR-143、TR-144、HX-057、HX-063–HX-065、HX-071、HX-072、HX-075。TR-001 的条件锁定在本批解除或改判。六行的裁定步移动按「落进附录 H」一条，由规则派生，不计判断。估 15–18 个判断。
      - A 批超出 20 个判断时，多出的行移入 B 批，B 批的余量足够。
      - **B 批**：N-43 的 12 行重裁，加上 M-03 末比对命令判重裁的关闭类行的 B (2)(3) 核对（派生档）。估 6–8 个判断。本批工作者在 M-03 的全部验收命令通过后标 `待审`，验收者在同一圈执行 M-03 的全部验收命令。
      - **复评 c32 并入 B 批的三项**（A 批在第 32 圈接受，HX-057 留出）：
        - HX-057 按契约 1 C 类「交出对象剩下的写分属两类以上」裁定，计 1–2 个判断。这是该条第一次使用，1 行，在校准批的条数之内。
        - N-48 补行（派生档）：在 `population-additions.md` 加 HX-131 `ManagedRuntime::settle_external_process`。
          - 编号接附加文件现有的 HX-130。
          - 来源写「复评 c32 补：M-02 派生漏掉的成员（N-48）」，依据写漏掉的机制与普查（`evidence/cycle-33/review-c32/03-using-call-census.txt`）。
          - 归类「未归类」，暂定由声明驱动的框架写，裁定步 M-04 末（转发行，转给 TR-019）。`population.md` 不改。
          - 它不在附录 H 里：附录 H 由 `population.md` 生成。它在 M-04 末被裁定，由第 7 节 M-04 的行数（282）与 M-04 第 (8) 步的进度量计入它来保证。
          - 契约 1 B (5) 的取数命令要能对到这一行（它不是新增的 `pub` 行，取数命令本来不查它）。
        - HX-128–HX-130 的归类栏按契约 1 B (5)「只因 B (5) 成行的行」改写为「非人口成员」，处置「不适用」，依据写出命令。复评 c30 已裁定这一写法，文件里还没改。派生档，不计判断。
        - 生成器与 `disposition.py check` 接受「非人口成员」与「不适用」两个取值（若 HX-057 按新条文得出该结论）。改动写进 `derive-changes.txt`。
        - 合计估 8–10 个判断，在上限 20 之内；进度量 `m03-rows-open` 仍是 13（12 行加 HX-057）。
    - **进度量**换为 `m03-rows-open(down)`：A、B 两批要裁定的行数，初值 36 = 24 + 12。
  - 全部 Opus 5.5 high。
- M-04（复评 c36 改写剩余各步，原文见快照 `review-c36`；第 (1)(2) 步已在第 35、36 圈接受）：
  - **(2a0) 派生链在改过的树上重建（新增，派生档，不改 `src/`）。** 依据：P1 的输入表已有 75/140 行过期（`evidence/cycle-37/review-c36/01-p1-edge-table-staleness.txt`）；M-07 第 (2) 步的派生全链在改过的树上失败（报告二第 2 节第 9 项：`closure.py` 三处 `ValueError`，`gen_population.py` 在 `Controller::setup_with_mode` 处断言失败）；B (7) 的上溯命令不存在（报告一 #4）。交付四项，各在本步提交上运行，输出存证据：
    - P1 的两张输入表在本步提交上重新派生，`stale_check.py` 对新表退出码 0，对旧表非零；
    - 派生全链（`evidence/cycle-6/01-rerun.sh` 所跑的各段）改为从当前树逐层派生。正对照：在 `0a81e35` 上的输出与存档逐字节相同。在本步提交上能跑通，输出存档，不要求与存档相同；
    - B (7) 的上溯命令及其对照（契约 1 B (7)）；
    - `carry.py --bases` 对就地重裁的行不再报 `unresolved`（N-49 (3)），用 M-03 末的 12 行作对照。
    - 新定义先试跑一条照常适用。
    - 只写新文件：脚本与输出放在本步的证据目录（两路时是 `lane-<x>/`）。`evidence/cycle-6/derive/` 不就地改，因为 `regen.sh` 的逐字节门禁与已锁定的派生都读它。Opus 5.5 high。
  - **(2a)(2b)** 写声明的请求种类、事件通道与异步引擎的事实表（复评 c23 由 M-02 第 9、10 步移入，内容见上文 M-02 一段）。复评 c36 补四点：
    - **判断单位（报告一 #5）。** 一个写声明是一行事实、计 1 个判断，不论它有几个请求部分；第 (2b) 步一行人口（TR-007–TR-014、OV-003、OV-010、OV-017、TR-070–TR-072）计 1 个判断。孪生按第 6 节的条件：请求部分的种类与「由谁选定」都相同，只在符号名、`文件:行` 与命令给出的事实上不同。B1 用这个单位。
    - **第 (2b) 步不另设校准批**：它与第 (2a) 步是同一写法（事实表）。估 (2a) 3 步、(2b) 2 步（报告一 #9），B1 在 (2a) 首批时重算两者。
    - **TR-145、TR-146、TR-148、TR-149、TR-163** 的写入对象与「由谁选定」写在 (2a) 的事实表里；是否加闸按 D-19「内部状态键、定时器与围栏」一条由这一栏得出，不另起评审。
    - **(2a) 首批的 P1 试跑**在第 (2a0) 步之后、用重新派生的表运行；内容照下文原句。
  - **(3) D-11**：两个无声明注册入口加闸，属主的校验与钉住先交红测试（契约 1 A 类第 (5) 段的后四条，加 `with_owner_scope` 的探针）再修，两个受波及的夹具按第二类裁定；另裁定契约 3 C 类「加闸、未删除的符号」一条所说的那个待裁单元。**与 D-11 (i) 前提的冲突（报告一 #3）：不合并第 (3)(4) 步。** 第 (3) 步加闸之后，`src/async_computations/engine.mbt:81` 的 `attach` 要铸造能力才能调用 `register_computation`，B (7) 会报出它；这是基线上就有、由 D-12 在第 (4) 步关闭的那条路，第 (3) 步不使它更宽。所以第 (3) 步提交上允许这一处临时铸造：B (7) 在第 (3) 步只报出 `attach` 这 1 处（与 d3 切片四的结果相同，是正例），第 (4) 步之后为 0。工作者可以把 `evidence/d3/slice3-6.diff` 中属于 D-11、D-12 的部分分别用作第 (3)(4) 步的起点。不合并的理由：两步各有自己的红转绿（A 类第 (5) 段五条、第 (6) 段两条）；先红后绿的行为修复合在一步里，一处失败就整步退回，省下的 1 圈抵不上；报告三第 2 节同此意见。
  - **(4) D-12**：异步定义对照 schema，先交红测试（契约 1 A 类第 (6) 段的两条）再修，重新派生 F-15 的三份清单；D-12 的四个新符号补进 `population-additions.md`（契约 1 B (5)「D-12 新增的四个符号」）。
  - **(5) D-13**：硬删除先红后绿，受影响的 1 个测试按第二类裁定，事件通道按 R-10 处置。要等第 (2b) 步接受。主 agent 把它拆为 (5a)（硬删除与 A1）与 (5b)（事件通道）。R-10 的判据先由只读一路试跑，第 43 圈接受。
    - **(5a) 第三次提交要成立的结果（复评 c44，账本 N-64）。** 第 43、45 圈两次「不接受」，锁定的部分照第 45 圈 A 路验收记录「已核验并锁定保留的条目」不改。本次交付 D-12 A1 余下的部分，取代该记录「下一步要达成的结果」中「只做卡片 2」的范围：
      - **卡片 2 与比较键。** 照 D-12 A1「同一张表」一条。比较键一处，用在准入、引擎内的占用检查与迁移的检查三处。
      - **任务表之间。** 同库两个不同目标的异步计算，任务表名在该键下相同时，失败关闭。
        - 引擎内：现在只按原字符串查占用。
        - 迁移：`collect_schema_async_task_targets` 的 `seen` 按原字符串去重。它首先是为同一个计算被遍历两次而设：先经 `resolved_bindings`，再经实体、属性、字典上的内联计算。所以同一目标的重复照旧合并，只有不同目标同名时才拒绝。
        - 上一份清单里的名字，对照新 schema 的任务表，按 A1 普查表写明怎样覆盖或为什么不适用。
        - 「一个计算的作废删掉另一个计算的任务」是读码所见（任务表的 `DELETE` 不按计算 id 过滤），未运行；只读调查的 (d4) 写明「跨定义互删没有证实」。本步的红测试就是它的第一次运行。
      - **钉住。** 照 D-12 A1「钉住」一条，两库先红后绿。没有绑定、绑定的任务表名不同、只有别的字段不同三种，各有一例被拒，任务表上没有执行语句。
        - 钉住在 A1 普查的 29 处语句位置上逐处成立。变体按路径给，每条路径去掉钉住的变体都要被抓到：`attach`、`on_setup`、三个钩子、按控制器的方法、清理。
        - 已锁定的测试按试跑在两个文件里：`async_task_table_late_registration_test.mbt`、`async_task_table_collision_test.mbt`。只改它们的 schema 一侧（改绑定的配置或补上绑定），使绑定与定义一致；定义、操作与断言不改。只改 schema 一侧做不到时（例如补上的绑定改变了 `setup` 的流程），工作者停下来报告主 agent。
        - 改后，期望被拒的每个锁定测试仍因撞名被拒，期望被接受的照旧被接受。验收者取运行时的报错文本逐个核对，确认没有一个改为因钉住被拒；不要求改测试的断言。
        - D-12 的两个反例（`async_declared_target_test.mbt`）不改。工作者写明它们现在由哪一处拒绝。第 42 圈 A 路验收者的 D-12 变体 N1–N8 在步提交上重跑，不再被抓到的逐个说明原因。
      - **先交红测试，再修。** 卡片 2、任务表之间、钉住各一组，在 `04e0447` 上 `red [test-failure]`，在本步提交上 `green`，native 与 js。
        - 另有应当通过的对照：不超过 63 字节、不撞名的自定义名字；与绑定配置相等的定义。
        - 把比较键改回「只折叠大小写的原字符串」的变体被抓到；钉住的变体照上。
      - **解除锁定的条目**（第 45 圈 A 路验收记录「已核验并锁定保留的条目」中的；其余照旧锁定）：
        - 比较键（卡片 2 已解除）；
        - 引擎的占用检查与迁移的 `require_distinct_async_task_tables`、`collect_schema_async_task_targets`（任务表之间）；
        - `ControllerBoundHook` 与准入的结构：只许加上钉住所需的内容，29 处每处仍经准入；
        - 上面两个已锁定测试文件的 schema 一侧；
        - 台账 A1 条目的普查表（重写）；
        - N-61 的分项编号。
      - **续验的范围。** 验收者复核上列解除锁定的条目与本步新增的测试，运行「门禁」各条。其余锁定条目只经门禁确认没有退化，不再人工通读。这一条取代第 45 圈 A 路验收记录里「续验只复核卡片 2 的改动」一句。
      - **普查。** 台账 A1 条目的普查表按 D-12 A1「普查与验收的停止条件」重写，并更新 `fix-commit`。
      - **附带改正。** 第 45 圈 A 路验收记录「不阻塞的记录」第 2 条的编号，只改编号。公开签名若有变化，照契约 1 B (5)。
      - **既有测试。** 新的比较或钉住若拒绝第 (5a) 步之前就有的测试，工作者停下来报告主 agent，不改那个测试。这样的测试意味着有声明有意共用任务表，属需要裁定的事。
      - **门禁。** `ci.sh` 退出码 0，测试数在 82 / 880 / 847 上只增不减；第 45 圈 A 路验收记录「门禁」中「不得退化」各条成立。
      - **工作者。** 照任务文件「模型放置」的升级规则（high 的步连续两次被退回），起新的工作者，用 Claude Fable 5.2 high。
      - **排在 (5b) 之前，不与 (5b) 并行。** 两步都要改 `src/async_computations/engine.mbt`，不满足 P-19 (ii) 的文件集不相交。验收接受之后照常合并 A 路分支，此前不合并。（复评 c48 取代「此前不合并」：第四次提交在卡片 4 未闭合时合并，见下面「(5a) 到此结束」。）
    - **(5a) 第四次提交要成立的结果（复评 c46，账本 N-73 (A)）。** 第 43、45、46 圈三次「不接受」。第 46 圈 A 路验收记录（A 路分支 `evidence/cycle-46/lane-a/acceptance.md`）「已核验并锁定保留的条目」全部保留。本次只交卡片 3 与被蕴含的检查：
      - **推出的量只依赖目标的身份。** 照 D-12 A1「钉住」的现行文字。规范化只在一处定义，与 `source_key` 共用；任务表名、新鲜度键与普查列出的其余量都调用它。钉住的比较不改。
        - 先红后绿的写法有两组：
          - 卡片 3 的写法：列序颠倒、一列写两次、两种列序各写一个定义、迁移随后删光任务。
          - 清单一致：声明的列序不是字典序，定义与声明逐字相同。引擎用的任务表、按绑定建的表、上一份清单记的名字，三者相同。随后删掉这个计算的迁移，只清这一张表。
        - 红绿的口径：在 `da4a842` 上是 `red [test-failure]`，在本步提交上是 `green`。native 与 js 都跑；迁移各例两库都跑。
        - 应当通过的对照：
          - 按字典序列声明、定义同序：在 `da4a842` 上已经通过，本步之后照旧通过；
          - `Properties` 目标带显式 `task_record_name` 的定义。
        - 两个声明经规范化之后真撞名，例如 `Acct.[note, name]` 与 `Acct_name.note`，照「任务表之间」失败关闭。
      - **变体。** 推导改回原列序的变体，要被上面两组红测试抓到。只把任务表名改回、新鲜度键不改回的变体，也要被抓到。第 46 圈的变体集合照旧被抓到。
      - **删去被蕴含的检查。** 照 D-12 A1「被蕴含的检查」一条，删去 `handle_async_return` 里 D-12 的那次 schema 对照，改正注释。台账 A1 条目写明依据，并写明 N2、N8 作废。
      - **普查。** 照 D-12 A1「普查与验收的停止条件」新加的一维重写：
        - 台账 A1 条目第三张表里受影响的一格，与「(a)(b) 合一」一句（改为 (a)(b)(c)）；
        - 新的一节：推出的量逐个列出，引擎、迁移与清单三处都列；
        - 提案第 3 节「同一目标上的两个定义」的表，补上 `Properties` 的形态。
        - 更新 `fix-commit`。
      - **试跑。** 在本步提交上，对引擎 20 处语句位置所用的任务表名，逐次与两个名字比较：该库 schema 的绑定推出的名字；上一份清单记的名字（库里有清单时）。native 与 js 全量各一次。
        - 一次性插桩，输出存 `evidence/`，不进 `src/`。
        - 正对照：卡片 3 的探针与复评的探针 04（`evidence/cycle-46/review-c46/04-*`），都在 `da4a842` 上。
        - 这一条核对的是不变量本身；它分不出现有测试没有覆盖的输入形态，那一部分由上面的普查与红测试承担。
      - **解除锁定的条目**（其余照第 46 圈锁定）：
        - 规范化的那一处定义（与 `source_key` 共用），以及调用它的推导：`resolve_task_table_name`、新鲜度键，和普查列出的其余量；
        - `handle_async_return` 里 D-12 的检查块（删去）；
        - 台账 A1 条目里上面所列的格、句与新的一节；
        - 提案的表。
        - 新测试另立文件或在已有文件末尾追加块，第 46 圈锁定的 23 块不改。
      - **既有测试。** 复评在 `da4a842` 上试跑规范化推导，native 全量 903 个通过（`evidence/cycle-46/review-c46/05-*`）。步提交上若有第 (5a) 步之前的测试因此要改，工作者停下来报告主 agent。
      - **门禁。** `ci.sh` 退出码 0，测试数在 82 / 903 / 870 上只增不减；第 46 圈 A 路验收记录「门禁」中「不得退化」各条成立。变体集合按上面「变体」一条更新。
      - **续验的范围。** 验收者复核解除锁定的条目、新测试与试跑，运行门禁，并读规范化的那一处定义及其调用者、`pin_refusal`（D-12 A1「普查与验收的停止条件」新加的一维）。其余锁定条目只经门禁确认没有退化。
      - **工作者。** Claude Fable 5.2 high。第三次提交的工作者可以续用时，由主 agent 续用（任务文件「派发一步」第 5 步）。
      - **为什么只改推导、不换做法**（N-73 (A3)）：
        - 三张卡片都是验收者从不变量出发另造探针查出的。工作者与验收者的变体都是删去或削弱某处检查，复评 c44 的试跑只比较配置——这两种办法都分不出「推导依赖的关系与比较的关系不同」。
        - 现在停止条件里有了这一维，并且由两处读码就能判定。逐张卡片返工的流程本身照旧。
        - 「(a)(b) 合一」的推论是复评 c44 写下的，写下时没有按推出的名字试跑，是评审一侧的缺口。
        - 复评 c46 先写下「钉住按值相等」，按推出的名字试跑时只试了引擎与绑定两侧，没有试清单一侧。顾问指出之后补跑了探针 04，改为现在的做法。
    - **(5a) 到此结束（复评 c48，账本 N-77 (A5)）。** 第四次提交（`7b1c270`，A 路分支 `8d22dcf`）里，除卡片 4 之外的结果都已由第 48 圈 A 路验收者核验，列在该记录「已核验并锁定保留的条目」，照旧锁定。卡片 4 仍是阻塞 M-04 的缺陷，改由第 (6a) 步交付（见 (6) 下「复评 c48：卡片 4 并入 (6a)」一条），不派第五次提交。
      - 理由：卡片 4 的修复在键的编码，不在第 (5a) 步改过的推导与准入；第 (5b) 步（事件通道）不读这个键；第 (6a) 步要定「目标相同」的单一定义，正以键的单射为前提，复评 c46 (A4) 已把两套规范键放在那里。并入后少一次验收的固定成本。
      - 合并之前卡片 4 照旧存在；`04e0447` 及更早没有钉住，合并不使任何写法变宽。
      - 主 agent 现在合并 A 路分支，派第 (5b) 步。第 48 圈 A 路验收记录的「门禁」照旧是此后各步的「不得退化」。
    - **(5b) 要成立的结果（复评 c42）。** 事件通道按 D-13 (iii) 的 (I1)–(I5) 落地。完成条件：
      - (I2) 的五处载荷不在任何非内部 `.mbti` 里，`.mbti` 的差异逐条说明。
      - (I5) 交 `escape-proof.sh` 的 `red [test-failure]` 转 `green`：写后返回 `Skip`，下游在基线不更新、修复后更新。
      - (I3)：事件出参或返回的记录仍交给计算代码时，写后改动它们的字段与关系值内部，传播的事件不变，两库各一次。
      - 删除型的部分按 P-13：引用第 43 圈基线上的复现输出，加 `.mbti` 差异。
      - 正对照照第 43 圈 B 路验收结论「交给主 agent 的事项」所列，在步提交上运行，两库相同：P1–P3、Q real/syncreal/resolvedreal/again、M real、A5、F1、F2。P1–P3 依赖第 (5b) 先于第 (6) 步落地。
      - (I4) 的闭合核对在步提交上的全树运行一次，残差 0，7 条残差各有归属。
      - 契约 1 A 类第 (9) 段在外部模块上运行。
      - `ci.sh` 退出码 0。
      - 钩子通道不改：A4 照旧被接受，`NmdPhase1Hook` 的两个测试不动（OOS-23）。
    - **测试的改写。** 测试里实现 handle 与回调的代码随签名删去载荷，36 处、15 个文件（按 `Mutations(`、`register_state_mutation`、`compute_batch_incremental` 三个记号检索的并集，含 README，复评 c42 取数；`01-event-channel-census.txt` 第 3 节是分记号的计数）。按契约 3「由反向替换命令确立」处理：反向替换是把载荷补回，命令给出每个文件除此以外逐字节相同，断言不变。断言依赖被删载荷的单元（例如断言交回的事件被传播或被接受的），进第二类逐个裁定。
    - **对人口行的作用。**
      - OV-003、OV-010、OV-017 的载荷删除后属关闭类，由 `.mbti` 与编译器判定（契约 1 B (2)(3)），不再是 M-04 末的保留行裁定。
      - 另两处载荷在人口里没有单独的行（`05-post-advisor-reading.txt` 第 6 节）。相关的 HX-069（`compute_batch_incremental`）、HX-013 与 HX-035（`register_state_mutation`、`StateMutationFn`）登记的是交出上下文，不是返回事件，按原来的归类裁定。裁定时注明：返回事件这一半已随 (5b) 删除。
    - **还原命令。** 契约 3「由反向替换命令确立」原来列的是 D-03、D-04、D-07、D-11 的符号。本步的还原是把删去的载荷补回，不是固定的记号改写。第 (5b) 步的工作者写出命令，验收者核对两点：命令只碰返回处；对照组里有一个断言依赖载荷的单元，命令确实把它分出来。
    - **工作量。** 一个代码步，改 `runtime`、`async_computations`、`computations`、`migration` 四个包，加上测试的机械改写。估 1–2 轮，按代码步 1.2 计。
  - **(6) D-11 (iv)、D-13 (iv) 与 D-19**：先交红测试（契约 1 A 类第 (8) 段，加各自的正对照，加 D-19 P2 按请求种类各一条），再把授权规则收为一处推导并修；重新派生内建 handle 从绑定取用的授权参数清单（复评 c16 补出）；在全树上运行规则，按 R-11 处置；交 P1 在本步提交上的输出（复评 c20 并入 D-19）。要等第 (2a) 步全部接受。复评 c36 补两点：
    - **B3 的前提写成本步的交付物（报告三第 5 节）。** P2 对第 (2a) 步事实表列出的每一种请求各有一条红测试与一条正对照；验收者用命令把事实表的请求种类与 P2 的探针编号对上，缺一种即不接受。
    - **N-25 不作为本步的红测试（报告一 #10）。** N-25 说的是 `RecordField` 目标的列校验 `validate_mutable_record_atomic_column`（`src/storage/atomic.mbt:107`），它不排除内联外键列。读码所见（`03-census.txt` 第 8 节）：
      - 用这个校验的只有 `ERStorage::atomic_increment_in_tx` 与 `atomic_compare_and_set_in_tx` 的 `RecordField` 分支；
      - 计算一侧经 `ComputationContext` 的原子写（TR-148、TR-149）走 `atomic_*_global_in_tx`，目标固定为 `GlobalKey`，到不了 `RecordField` 分支；
      - 到达 `RecordField` 分支的非测试调用方是 `ActionWriteContext::atomic_increment`、`atomic_compare_and_set`（交互之内）与 `ERStorage` 已加闸的非事务形式；
      - TR-160、TR-161 的汇点 `atomic_delta_in_tx`、`compare_and_set_record_in_tx` 不用这个校验，它们的列由 D-19 的「列（含内联外键列）」一种请求覆盖，P2 照常各有一条红测试。
      - 所以本步不改 N-25 那条路，N-25 照旧在到达它的行（OOS-08、OOS-10）的裁定里处理。报告一的「本步改的正是这条路径」不成立：计算一侧的同类风险在 TR-160、TR-161 上，已在 D-19 之内。
    - **拆为 (6a)(6b)(6c)（主 agent，账本 N-66 (5)；复评 c46 核对成立）。**
      - (6a) 单一规则与运行期的汇点；
      - (6b) 内部状态键，照 D-19「内部状态键的命名空间」一条（复评 c46 定了 N-68）；
      - (6c) 迁移的 11 个写声明调用同一处规则。
        - **复评 c51 放进 (6c) 的结果（账本 N-91）。** 都不改 (6b) 要做的事。每一条是行为改变的，按缺陷协议先红后绿，两库，native 与 js；探针在 `evidence/cycle-51/review-c51/probes/`，可直接改作测试块。
          - 声明：一个物理列只有一条声明拥有，点名写的列在编译期核对（D-11 (iv) 复评 c51 一条）。解除锁定：`src/core/accepts_manual_value_test.mbt` 里一列两个属主的一半，改为断言编译拒绝；`src/computation_write_authorization_test.mbt` 的三个宿主键测试块与 `src/runtime/write_authorization_wbtest.mbt` 里用到这类声明的一个，拒绝的位置由运行期移到编译期。运行期规则里对宿主键列归属的再核对，此后应当被编译蕴含：在定稿的代码上确认编译接受的声明上它从不拒绝，就删去，理由同 D-12 A1「被蕴含的检查」；不是这样，说明编译漏了一种，补编译。复评在试改上核对过：两边按不同的办法找外键（编译按记录名，运行期按物理表），差别只可能出在视图与合并实体上，而那些声明编译早已另行拒绝（`evidence/cycle-51/review-c51/03-g-output.txt` 的 `X` 各行）。
          - 序号：手工给的值只在建行时有效（D-19「整体属主的『列』」复评 c51 一条）。解除锁定：`src/computation_write_authorization_test.mbt` 里把序号由 7 改成 8 的测试块，与 `write_authorization_wbtest.mbt` 允许表里 `update_owned_entity` 的这一列。
          - 全局值：经上下文写的与返回 `Value` 的，引起同样的传播（D-13 (iii) (I1) 复评 c51 一条）。
          - 错误归属：交回的输出越出，归属到计算（D-19「拒绝归属到谁」），含迁移一侧。解除锁定：`src/computation_write_authorization_test.mbt` 里异步计算交回的行越出的三个测试块（`:1311`、`:1322`、`:1333`），期望由 `refused(…)` 改为 `failed(doc_feed: …)`。
            - 迁移一侧实测（两库）：重算 `Transform` 时报 `DerivedFieldWriteForbidden`；重算目标是 `Property` 的计算，它返回的 `RecordPatch` 带别的声明拥有的列时，迁移**接受并写进去**。后一种由迁移的写声明调用规则关住，作为那一条的红测试（探针 `zz_c51_migration_owner_wbtest`）。
          - 排除表的四处与作废的范围（D-19 P1「异步任务与触发器的四处」）。
          - `engine.mbt` 的 `declared_target` 并入 `of_binding_target`（账本 N-89 (5)）。
          - 前五条与迁移调用规则互不依赖，可以分作两个锁定单元先后做、一次交验收；怎样切由主 agent 定。
          - (6c) 全部接受之后的提交才是 `M4`：这几条改动的声明都是第 (8) 步要读的。
      - 次序与各步的普查照 N-66 (5)。N-66 (1)–(3) 的读法与定性、OOS-25 的范围判断，复评 c46 都核对成立。
      - (6a) 另把两件事写进派发记录（复评 c46 (A4)）：
        - 同步一侧的钉住（`reported_target_is_declared` 与按声明注册的解析）按 `source_key` 比较，钉住的却是自报的原值；
        - 两套规范键在已编译的绑定上相同，只在带重复列的运行期目标上不同（`evidence/cycle-46/review-c46/verification.md` 第 2 节第 3、4 条）。
        - 单一规则所用的「目标相同」只取一种定义。对 `Properties` 目标的列序或重复敏感的推导，按 D-12 A1「为什么比较推导的输入本身」一条处置；一次性检索只找到 `scheduler.mbt:1676` 一处，它是失败关闭的。
      - **复评 c48：卡片 4 并入 (6a)，是 (6a) 的完成条件，先于本步其余部分交付。** 不变量与停止条件见 D-12 A1「钉住」的「键是身份的单射编码」与「普查与验收的停止条件」复评 c48 一条。要成立的结果：
        - 卡片 4 单独作一个检查点提交、单独一个锁定单元交验收；验收不接受时只退回这一部分。
        - 键的编码一处定义，`canonical_key` 与 `source_key` 是同一个函数；对任意字符串键相等 ⇔ 身份相等；标识符组成、没有重复列的目标的键逐字节不变。公开签名若有变化，照契约 1 B (5)。
        - 先红后绿，红在 `7b1c270` 上 `red [test-failure]`，绿在步提交上，native 与 js：
          - 全称检查（D-12 A1「普查与验收的停止条件」复评 c48 一条），放在 `src/async_computations` 的白盒测试里；它的 (2) 要自己抓到第 48 圈 A 路验收记录的 R1、R2（推导改回原列序），不靠别的测试；
          - 端到端，两库，只经公开入口：定义 `Properties(Acct, ["name,note"])`、`["a,b", "c"]` 对声明 `[name, note]`、`[a, b, c]`，`setup` 失败关闭、任务表上没有执行语句、没有建出未声明的表；其后删掉该计算的迁移照常；对照 `["name", "note"]` 照旧（第 48 圈 A 路验收者的 `acc48_comma_*` 两个探针与复评的 `04-*` 可直接改作测试块）；
          - D-11 一侧：工厂 handle 自报 `["name,note"]` 对声明 `[name, note]` 被拒（复评的 `03-*`）；
          - 按声明注册一侧：`register_declared_computation` 交来报告 `["name,note"]` 的 handle，`setup` 失败关闭。
        - 变体：把转义去掉（键回到逗号连接）、`source_key` 改回自己拼接而 `canonical_key` 保留转义，都要被上面的红测试抓到；第 48 圈 A 路验收记录「门禁」所列变体照旧被抓到。反过来只让 `canonical_key` 不转义，在已编译的 schema 上行为相同（绑定都是标识符），测试抓不到，也不必抓；「一处定义」由读这两个函数判定。
        - 第 48 圈 A 路验收记录「不阻塞的记录」第 1 条（变体 R7）的探针改作测试块，在 `7b1c270` 上通过、在 R7 上失败。
        - 同一个键的使用者普查（账本 N-77 (A4) 的复评结论列出了 28 处的分组），逐处写明一侧是否来自应用；来自应用的各有上面一条红测试或写明为什么不需要。另有三处自己拼键或解析键的代码（`src/core/compile.mbt` 手拼的 `property:` 键、迁移清单的 `data_context`、`src/runtime/scheduler.mbt` 与 `controller.mbt` 按前缀解析依赖键），写明输入是否只来自已编译的声明；清单的编码与 N-75 一样不在本步改。
        - 台账 A1 条目「推出的量」一节「各量与钉住比较的关系」一段与「(a)(b)(c) 合一」一句改写，引用全称检查与红测试；卡片 4 的台账条目照缺陷协议登记。合并 A 路之后到 (6a) 交付之前，台账 A1 条目里「钉住放行即推出的量相同」一类的话对含分隔符的定义不成立；合并时由主 agent 在该条目加一句指向卡片 4 的注。
        - 解除锁定：`BindingTarget::canonical_key`、`ComputationTarget::source_key` 与它们的文档注释；台账 A1 条目上面所列的段与句。其余照第 48 圈 A 路验收记录锁定。`pin_refusal`、`resolve_task_table_name`、`resolve_freshness_key`、`@core.canonical_target_properties` 不需要改；若工作者认为要改，停下来报告主 agent。
        - 既有测试：试改上 native 917、js 884 全过。步提交上若有既有测试因此要改，工作者停下来报告主 agent。
  - **(7) 并入第 (8) 步首步（报告三 A2）。** 内容不变：本里程碑新落地的关闭类行按契约 1 B (2)(3) 核对；重新派生 F-15 的三份清单与 D-19 的写声明清单；在 `M4` 上重跑 P1（先过 `stale_check.py`）与 B (7) 的上溯。属派生档，不计判断；B3 在这一步判定。
  - **(8) 起**：处置清单标「M-04 末」的行逐行裁定，读固定提交 `M4` 的 `src/`（第 6 节「派发的补充」）；第一步按组校准 4–6 行，之后按第 6 节「步的大小按证明方式分档」，余 19 步，区间 16–23（复评 c55；原估 11 步，复评 c36 由 10 改：J 加 M-04 末要重裁的已锁定非关闭行至少 9 行，报告一 #8，加 D-12 的四行），算式见第 7 节；首步验收时按分支 B2 重算，B2 的行数取 282 加这两部分的实数，D-19 的 P1、P2 成立时按分支 B3 成组（复评 c25）。裁定出的缺陷是本里程碑的完成条件。
    - **末步：三路合并后的整体核对（复评 c55b，账本 N-290、N-293）。** 一步，工作者与验收者各一；清单、每一项的预期与允许留下的行在 `evidence/cycle-55/review-c55b/whole-check.md`，命令是同目录的 `whole-check.sh`。M-07 第 (2)–(5) 步并入本步。
      - 产品代码自 `M4` 起不变，由「去掉注释后逐字相同」证明；文档、公开接口的注释与只改测试的提交，验收后即可合入，不必等本步。
      - 本步另跑契约 1 A 类九段（`outsiders.sh`）。接受后 `unadjudicated-m04-rows` 记 0，M-04 完成；命令在合并后报 16，是清单第 7 节列明、由验收者读过的行（账本 N-208、N-293）。
  - **第 (2a) 步首批另交 D-19 P1 的一次试跑**（复评 c25 按 N-32、N-33 (b)）：在首批的提交上，对首批 6 个写声明运行 P1，输出报出集合与停止点；排除表只写这 6 个声明里不是替计算写入的那些，看报出集合是否等于首批事实表标出的越出。不相等时，原因写进验收记录，作为第 (3)–(6) 步的设计输入。Opus 5.5 high。
- M-05（复评 c25 按 N-33 (c)(d) 改写；原文见快照 `review-c25`）：
  - **(1a)** `src/internal/test_support` 与 `TestWriter`，旧方法暂留；由编译器报错取得全部单元并套用划分规则，把划分结果写进 `test-changes.md`。取数报告在基线上得 339 个单元，第一类 292、第二类 47（取数，未复跑，`evidence/process-review-1/m05-m06-census.md`）。本步的划分是它的复跑。Opus 5.5 high。
  - **复评 c36 的建议排法**（报告二、报告三 L1、A3、A4；原 (1b)–(4) 四步与「最后一步」见快照 `review-c36`）。M-05 的前置只有 M-03，代码步与 M-04 的只读步并行；删除提前，让 `Controller` 的接口早定型：
    - **(1a)** 照上；另交契约 3 B 类第 5 条（`ManagedRuntime` 接收者）的写法与对照，按契约 3「四处读法」划分，补 `TestWriter` 的人口行（契约 1 B (5)「测试支撑入口的行」）。
    - **(1b)** 一步把全部有同名同参测试支撑入口的调用改写，第一类与第二类都改（README 除外），编译器驱动，先例是 M-03 第 (1)(2) 步（977 处、601 处，各一步、首验接受）。交筛选表：每个第二类单元的行范围经反向替换后是否与基线逐字节相同（契约 3「由反向替换命令确立」的适用范围）。D-13 (i) 点名的单元一并机械改写，它的第二类裁定仍在 M-04 第 (5) 步。Opus 5.5 high。
    - **(5)** README 的 6 个单元改经交互派发（第二类，「迁到交互派发」这一写法的校准批），同一步删除七个方法与两个转发，编译器确认无剩余调用。
    - **(6) 起** 其余第二类单元逐个裁定。单元已在 (1b) 改到测试支撑入口；处置为「留在测试支撑入口」且在筛选表里逐字节相同的，整单元计 1 个判断；处置不同的，在本批里改写。首批是 B4 的校准批：取整单元，组数合计 4–6（单元多于 6 组时取 1 个）；B4 用实测的每单元判断数，代入 ⌈·/20⌉，原「实测 ≤ 2 时每步 8–12 个单元」一句删去（报告二第 2 节第 3 项：它与 /20 在边界上反向）。估 13 步（不利端，第 7 节）。
    - 此后新写的测试（M-04 第 (3)–(6) 步的红测试、P2 探针）经 `TestWriter` 播种（报告二第 4 节）。
- M-06（复评 c36 改写，报告二第 2 节第 7、8 项、报告三 A 档）：
  - **(1)** 审计回调一组兼作校准（6 个单元，9 个判断；原写 5 个单元 5 组，少算了 `itrsw_run`，第 53 圈编译器取数，账本 N-114、N-115；`StorageTransactionScope` 一组 6 个单元 12 组放不下），按分支 B5 重算。
  - **(2)** 起：每组写方法的删除与该组最后一批裁定在同一步，编译器确认无剩余调用。组：审计回调上下文的两个写方法；`StorageTransactionScope` 与 `run_in_storage_transaction`；`BusinessTransactionScope` 的七个直写方法。同时调用 M-05 所删符号的单元在这里整单元裁定（契约 3「四处读法」第二条）。
  - 计法同 M-05。取数报告在基线上得 31 个单元、`G_seg` 44 组，加上述重叠单元的 `Controller` 一侧 42 组（取数，未复跑）。估裁定步 6（含校准，删除并入）。第 53 圈实测初值 32 个单元，校准之后余 27 个，照 6 步排：第 (1) 步之后还有 5 步，第 (2) 步收完存储事务一组（账本 N-116 (1)）。
  - **H-3 的处置** 一步。
  - **M-06 末的 6 行**（附录 H：TR-100、TR-101、TR-111、HX-058、HX-085、HX-086；HX-082、HX-083、HX-087 改在 M-04 末，账本 N-167、N-168）在 M-06 最后一个提交上裁定，一步，只读；附录 H 里「M-06 第 (7) 步」「M-05 第 (11) 步」是旧步号，指这一步。
  - 全部 Opus 5.5 high。
- M-07（复评 c55b 改写，原文见快照 `review-c55b`，账本 N-293）：
  - **(1)** 文档同步与 `README.mbt.md`，连同公开接口的注释。已在第 55 圈由 B 路提前做。
  - **(2)–(5)**（人口重新派生、沿用判定、逐行裁定）并入 M-04 的整体核对。理由：它们要在最后一个提交上做，是因为 M-05、M-06 还会改产品代码；现在两个里程碑都已完成，`M4` 之后非测试代码没有变，最后一个提交上派生的结果就是 `M4` 上的结果。
    - 沿用的两条照旧（声明按契约 3 B 类第 1、2 条还原后逐字相同；没有未核对成立的前提），另加一条还原：先去掉注释再比。依据引用的是代码，注释不参与归类。
    - 依据里的 `文件:行` 不再更新：每一段都写明「位置取自 <提交>」，没有写的是 `0a81e35`，在那个提交上读。更新 500 余行的行号不增加任何可核对的内容，还会动到已锁定的文字。
    - 整体核对之后又改了非测试代码的：对改动后的提交重跑 `whole-check.sh`，只裁它报出的行。
  - **(6)** 终验、迁移对照与 PR（步号不动，别处引用的 (2) 至 (5) 指上一条）：
    - `code_same.py <M4> <最后一个提交>` 报 0，人口与归类的结论即沿用到最后一个提交；
    - `scripts/ci.sh` 退出 0，要隔离的 PostgreSQL；升级说明里两句 SQL 与旧库升级的全过程在 PostgreSQL 上走一遍（账本 N-275 (6)）；
    - 契约 3 的 A 类与 B 类在最后一个提交上跑（测试在 `M4` 之后改过）；契约 1 A 类引用整体核对的验收者在 `M4` 上的结果；
    - 迁移对照、OOS 汇总、台账索引与 PR。
  - Opus 5.5 medium。

## 7. 估算与硬预算

- **`C` = 59 圈**（复评 c55b 由 67 改；复评 c55 维持 67；复评 c54 由 74 改；复评 c51 由 78 改为 74，复评 c46 由 84 改为 78，复评 c48 维持；历次：立项 38，d1 46，d3 53，c2 维持 53，c6 63，c10 71，c14 74，c16 84，c18 86，c20 83，c23 88，c25 130，c30 104，c32 维持 104，c36 84，c42、c44 维持 84）。
  - **复评 c55b 的重估：`C` 由 67 改为 59，区间 57–63。** 第 (8) 步的裁定在第 55 圈内全部做完，c55 估 2、5、12 圈，实用 0 圈（同一轮，不另计圈）。

    | 段 | 下限 | 点 | 上限 | 依据 |
    |---|---|---|---|---|
    | 已用 | 55 | 55 | 55 | 含第 55 圈 |
    | 整体核对 | 1 | 2 | 2 | 一步；点与上限含一次返工。各项命令已由复评在试合并上跑过一遍 |
    | M-07 第 (6) 步 | 1 | 2 | 4 | 一步；点含一次返工；上限另计 PostgreSQL 恢复后才查得出的问题 |
    | 复评 | 0 | 0 | 2 | — |

    隔离的 PostgreSQL 没有恢复时 M-07 第 (6) 步不能结束，等待不计圈。
  - **复评 c55 的重估（已由 c55b 取代）：`C` 维持 67，区间 61–75。** 取数在 `evidence/cycle-55/review-c55/verification.md` 第 3 节。
    - 实测（第 54、55 圈七批首次交验，107 行、88 个判断）：每行 0.82 个判断，各批 0.60–1.00；lane-c 五批由派发到接受 30–47 分钟，平均 39 分钟（A7 第一部分算到续验交回）。
    - 第 (8) 步余下 19 步，区间 16–23。每步 12 个判断，每行下限 0.70、点 0.82、上限 0.95 个：

      | 部分 | 下限 | 点 | 上限 | 算式 |
      |---|---|---|---|---|
      | 逐行读，约 168 行 | 10 | 12 | 14 | 未裁 267 行减 A3 的 106 行，加 HX-082、HX-083、HX-087、HX-201、HX-202、HX-204 至 HX-206 与 TR-144，减改归关闭类的 TR-122、TR-123 |
      | A3 的 106 行，由命令判定 | 1 | 1 | 1 | `batches.tsv` |
      | 已裁而要重裁的 88 行 | 5 | 6 | 8 | 62、72、84 个判断；上限加退回 1 步 |

    - 墙钟：按每步 30、39、47 分钟，一路 8、12、18 小时，两路约减半；不含等待合并。
    - 圈数：

      | 段 | 下限 | 点 | 上限 | 依据 |
      |---|---|---|---|---|
      | 已用 | 55 | 55 | 55 | 含第 55 圈 |
      | 第 (8) 步余下，两路 | 2 | 5 | 12 | 16 步按每路每圈 5 步，19 步按 2 步，23 步按 1 步。5 步是第 55 圈 lane-c 的实数，1 步是 c54 的排法，2 步是估计 |
      | M-07 | 4 | 5 | 6 | 同 c54 |
      | 复评 | 0 | 1 | 2 | c54 的 0–3 减去本次 |

    - 合计 61、66、75。点与 67 差 1，不改 `C`。对应表一步在第三路上与裁定同时做，不另占圈。判断上限已按 12 算，不再另加。
  - **复评 c54 的重估（已由 c55 取代）：`C` 由 74 改为 67，区间 63–77。**
    - 已用到第 54 圈。(6b)(6c) 实用 1 圈（第 52 圈计在 c51 的已用里，第 53 圈做完 (6c)），c51 估 2.5。
    - 第 (8) 步余下的按实际的切法算：10 批，每轮两批，5 轮（第 55–59 圈）。账本 N-124 (2) 的 14 步按 253 个判断算，实际派发照 10 批的切法，切分时估 178 个判断；A1、A2 的实测决定哪个对，差额计在上限里。M-06 余下的第 (5) 步在第 54 圈内做，H-3 与 M-06 末各一步，在第三路上与裁定批同时（任务文件 P-24），不另占轮。
    - 余下各段：

      | 段 | 下限 | 点 | 上限 | 依据 |
      |---|---|---|---|---|
      | 第 (8) 步余批与 M-06 | 5 | 6.5 | 11 | 10 批 5 轮；退回按每步 0.25 计 2.5 批，两路约 1.5 轮。上限：A1、A2 实测比值高于 0.8 而拆成约 13 批，加 2 轮；退回 3 轮；第 (5) 步退回、A1 晚一轮，加 1 |
      | M-07 | 4 | 5 | 6 | 第 6 节的步：(1)、(2)、(3)–(5) 一到两步、(6)，共 4–5 步，逐步先后做；点取 4 步加退回 1 |
      | 复评 | 0 | 1.5 | 3 | c51 的 1–4 减去本次 |

    - 合计：下限 54 + 9 = 63，点 54 + 13 = 67，上限 54 + 20 = 74；第 (8) 步的判断上限退回 12 时再加 3，到 77。
  - **复评 c51 的重估（已由 c54 取代）：`C` 由 78 改为 74，区间 69–83。**
    - 已用到第 52 圈。第 52 圈是一轮两路：只读一路是本次复评，改 `src/` 一路是第 (6b) 步，(A) 先交之后就派出了。按「一轮记一圈」只计一圈。
    - 实测：第 50、51 圈做完 (5b)、(6a) 与 M-05 第二类的余下部分，用 2 圈，等于复评 c48 给这两步的下限。换用新模型之后首验接受 4/4（账本 N-90，样本小）。
    - 余下各段：

      | 段 | 下限 | 点 | 上限 | 依据 |
      |---|---|---|---|---|
      | 第 (6b) 步返工 | 0 | 0.5 | 1 | 首交计在第 52 圈 |
      | 第 (6c) 步 | 1 | 2 | 3 | 原 1–2；复评 c51 放进五组结果，加 1 |
      | 第 (8) 步与 M-06 | 10 | 12 | 14 | 总量约 14 + 10 轮，两路对半；第 (8) 步剩余的非校准批可以自己占两路（第 6 节）。上下各 2 轮是推断，两项都没有开始 |
      | M-06 末与 M-07 | 5 | 5 | 5 | 照 c46 |
      | 复评 | 1 | 2.5 | 4 | c48 的 2–5 减去本次 |

    - 合计：下限 52 + 17 = 69，点 52 + 22 = 74，上限 52 + 27 = 79。第 (8) 步的判断上限退回 12 时再加 4，到 83。
    - 两批并行省的约 2 轮算在第三段里（14 改 12）。它若第一次就不成立，这一段的点与上限各加 2：点估计 76，上限 81，判断上限也退回时 85，超出本区间，届时重估。
  - **复评 c48 的重估：`C` 维持 78，区间 73–88 不变。**
    - 已用 50 圈（含本次复评）。第 48 圈的第四次提交用掉了 c46 估的「(5a) 1 轮」；第五次提交不派，卡片 4 并入 (6a)。
    - 改 `src/` 一路在第 (8) 步之前还有 4–8 轮：(5b) 1–2 轮；(6a)(6b)(6c) 由 3–5 改为 3–6 轮，(6a) 多出卡片 4（一个编码函数、四组红测试，试改已在全量上跑过），按多 0–1 轮计。
    - 其后照 c46：两路取较大者 12–16 轮；M-06 末与 M-07 5 轮；余下的复评由 3–6 次减为 2–5 次（本次是其中一次）。
    - 合计：下限 50 + 4 + 12 + 5 + 2 = 73，上限 50 + 8 + 16 + 5 + 5 = 84，点估计 50 + 6 + 14 + 5 + 3 = 78。第 (8) 步的判断上限退回 12 时上限到 88。
    - 派第五次提交的话点估计是 79；并入 (6a) 省下的是一次验收的固定成本。
  - **复评 c46 的重估：`C` 由 84 改为 78，区间 73–88。** 算式与输入见 `evidence/cycle-46/review-c46/verification.md` 第 3 节。
    - 已用 48 圈（含本次）。
    - 改 `src/` 一路在第 (8) 步之前还有 5–8 轮：(5a) 第四次提交 1 轮，(5b) 1–2 轮，(6a)(6b)(6c) 3–5 轮。
      - (6b) 因 N-68 的裁定变大：一个编码函数、27 处字面拼接改为调用它、读到旧格式键时失败关闭。三件事是同一个函数的机械替换，各有红测试，估 1–2 轮。(6a)、(6c) 各 1–2 轮。合计仍在 3–5 轮内，所以上限不调。
    - 第四次提交从「钉住按值相等」改为「推导只依赖身份」，改动更小，仍计 1 轮。
    - 第 (6c) 接受之后两路并行，取较大者 12–16 轮：
      - 只读一路的第 (8) 步约 14 轮；
      - 改 `src/` 一路的 M-06 约 10 轮；
      - M-05 第二类余下的第三批约 2 步，放在 (5b) 合并之后、(6c) 之前的空档里。
    - M-06 末与 M-07 5 轮；复评 3–6 次。
    - 合计：下限 73，上限 83，点估计约 78。第 (8) 步的判断上限若退回 12，上限到 88。
    - 与两种已有算法的对照：
      - B 路验收者的 74（账本 N-70）没有计入第 (6) 步拆三步与第 (5a) 步第四次提交；
      - 主 agent 的约 76 计入了拆三步，没有计入第四次提交。
    - M-05 第二类：B4 换为 3 步之后，第二批按回退条件 (i) 退回 12。余下 16 个单元，按两批合计每单元约 1.05 个判断，⌈17/12⌉ = 2 步。所以 M-05 第二类共 4 步：首批 1、第二批 1、第三批 2。
  - **复评 c44 的重估：`C` 维持 84，区间改为 73–95。**
    - 自 c42 起：B 路接受 (2a) 第三、四批，(2a)(2b) 全部完成；A 路第 (5a) 步两次不接受（第 43、45 圈），比 c42 估的「(5a)(5b)(6) 约 4 轮」多出 1–2 轮。
    - 余下的改 `src/` 一路：(5a) 第三次提交 1 轮，(5b) 1–2 轮，(6) 1–2 轮；其后照 c42。
    - 已用 46 圈（含本次）。下限 44 + 19 + 5 + 4 由 72 改为 73，上限仍在 95 之内。
    - B 路空闲到第 (8) 步。主 agent 可以在这段时间派 M-05 第 (6) 步的首批（B4 校准）给 B 路，条件是 P-19 (ii) 的文件集与裁定行集不相交：
      - 与 (5a) 不相交：(5a) 改 `test-changes.md`，两路各写的位置要由主 agent 按第 6 节「各路写哪些文件」安排；
      - 与 (5b) 的 15 个测试文件不相交（复评 c42 `01-event-channel-census.txt` 第 3 节）。
      - 做到时，改 `src/` 一路后面的 M-05 (6) 少 1–4 轮。这是排程上的建议，由主 agent 定。
  - **复评 c42 的重估。** 输入取自 `retro.md` 第 38–43 圈的派发与合并记录。
    - 实测：第 38–42 圈 5 个计圈的轮接受 10 步（A 路 M-05 (1a)(1b)(5)、M-04 (3)(4)；B 路 (2a0)、(2a) 两批、(2b)、R-10 试跑），首验全部成立，阻塞卡片 0。执行圈平均约 51 分钟。复评自 c36 起只有本次。
    - B6 的判定：两路已满 4 轮，对照量没有变差，不回退串行。上限因此不再取串行的 104。
    - 余下各段：
      - 改 `src/` 的一路：M-04 (5a)(5b)(6) 约 4 轮（(5b) 按本次的形态是跨四个包的代码步，按 1–2 轮计）；M-05 (6) 起 5–16 轮（B4 的有利端与不利端）；M-06 10 轮。合计 19–30。
      - 只读一路：(2a) 第三批 1–2 轮，(8) 约 14 轮（11 步 × 1.25），藏在改 `src/` 的一路之后。
      - 两路之后：M-06 末与 M-07 约 5 轮。
      - 复评：按 0.18 次每轮计约 5 次。下式里取 4（不利端 6），每次复评计一圈。
    - 已用约 44 圈（含本次复评与第 43 圈 A 路合并时计的圈）。
    - 合计：下限 44 + 19 + 5 + 4 = 72，上限 44 + 30 + 5 + 6 = 85；判断上限回退到 12 时，改 `src/` 一路的裁定步再加约 6 轮，到 91。
    - `C` 取 84 不变，区间改为 72–95（原为 70–115）。
  - **组成**（复评 c36；算式与输入见下文「本次修正的依据与算式（复评 c36）」）。已用 37 圈（含本次复评）。余下按两路排程约 40 轮：改 `src/` 的一路约 33 轮，是关键路径；只读一路约 23 轮，藏在它后面；两路之后 M-06 末与 M-07 约 5 轮。另留运行期复评 7 圈（见「复评圈数」）。合计 37 + 40 + 7 = 84。
  - **串行时是 104**：各里程碑工作量（含退回）M-04 26、M-05 20、M-06 10、M-07 4，加复评 7，加已用 37。这正是分支 B6 的回退值。
  - **区间 70–115。**
    - 下限 70：B4 有利（M-05 第二类多数单元由命令确立、整单元计 1 个判断，第 (6) 步起约 4 步而不是 13 步），复评 4 次。
    - 上限 115：两路配对失效、按串行（104），再加判断上限按回退条件退回 12 约 10 圈。
  - **用于运行速度监督（任务文件 P-17）时**，剩余预算是 `C − c`，本次之后为 47；并行节省已计入（复评 c36）。实测窗口照「P-17 的实测窗口」一条，自第 27 圈起。
- **计划与实际**（复评 c20 起，每次复评与里程碑完成时更新本表；进度监督的口径与触发线按任务文件 P-17，不在此重复）。
  - 速度的单位是被接受的步，对照第 6 节「步划分」与本表的估算圈数。

  | 里程碑 | 立项计划 | 当前估算 | 已用（圈号） | 状态 |
  |---|---|---|---|---|
  | M-01 | 5 | 5 | 5（1–5） | 已完成 |
  | M-02 | 15 | 19 | 19（6–24，含复评 c6、c10、c14、c16、c18、c20、c23） | 已完成（第 25 圈验收者在收口提交 `14e37d2` 的干净克隆上复核，`evidence/cycle-25/acceptance/`） |
  | M-03 | 3 | 8 | 7（25、27–30、32、34；复评 c25、c30、c32 的第 26、31、33 圈不计入） | 已完成（第 34 圈验收者在 `e431114` 的干净克隆上复核全部验收命令，`evidence/cycle-34/acceptor/`） |
  | M-04 | 6 | 28 | 2（35、36）；第 38 圈起两路并行，各步见 `retro.md` | 已完成（第 55 圈整体核对接受，`unadjudicated-m04-rows` 记 0，账本 N-302；此前：第 (1)–(4) 步、(2a0)、(2a) 两批、(2b) 与 R-10 试跑接受；复评 c42：余下 (5a)(5b)(6) 约 4 轮，(2a) 第三批与 (8) 在只读一路；(2a) 第 45 圈全部接受；复评 c44：(5a) 两次不接受，余下 (5a)(5b)(6) 3–5 轮；复评 c46：(5a) 三次不接受，(6) 拆三步，余下 (5a)(5b)(6a)(6b)(6c) 5–8 轮，(8) 约 14 轮在其后；复评 c48：(5a) 第四次不接受，到此结束，卡片 4 并入 (6a)，余下 (5b)(6a)(6b)(6c) 4–8 轮；(5b) 第 50 圈、(6a) 第 51 圈首验接受；复评 c51：余下 (6b) 与 (6c) 1–4 轮，其后 (8)；(6b) 第 52 圈首验接受，(6c) 第 53 圈分两路做，一条首验不接受、返工后续验接受，账本 N-104、N-108、N-118；`M4` 原定 `5f3fc84`；复评 c54：第 (8) 步首步第 54 圈接受，余 10 批，`M4` 改取卡片 4 的返工与 M-06 第 (5) 步合并之后的提交，见第 6 节；`M4` 是第 54 圈收尾的合并提交，账本 N-156 (7)、N-157） |
  | M-05 | 13 | 20 | 第 38、39、46、51 圈，都在 B 路 | 已完成（第 51 圈验收者收尾核验成立，账本 N-90 (1)；复评 c36 由 25 改；第 46 圈 B4：第二类 13 步换为 3 步；复评 c46：按回退条件 (i) 第三批 2 步，第二类共 4 步） |
  | M-06 | 8 | 10 | 第 53、54 圈，都在 B 路 | 已完成（第 55 圈，账本 N-215；此前：第 (1)–(4) 步接受；第 (5) 步第 54 圈：裁定与删除接受，机密值一组返工，账本 N-154；余该返工、H-3、M-06 末，复评 c54；复评 c36 由 9 改：加 M-06 末一步与重叠单元） |
  | M-07 | 3 | 4 | 55、56 | 已完成（第 56 圈终验接受，PR 34 开出，账本 N-322、N-323；此前：第 (1) 步第 55 圈接受，账本 N-301；第 (2)–(5) 步并入整体核对；余第 (6) 步） |

- **本次修正的依据与算式（复评 c36）。** 退回率照复评 c30：读码、裁定与派生步每步 0.25，代码步 0.2。
  - **M-04 余下 26** = 只读与裁定步 17 × 1.25（(2a0) 1、(2a) 3、(2b) 2、(8) 11）+ 代码步 4 × 1.2（(3)–(6)）。
    - (8)：J = 183 + 9 + 4 = 196。9 是 M-04 末要重裁的已锁定非关闭行的下界（报告一 #8，取数，未复跑），4 是 D-12 的四行；1 + ⌈(196 − 5)/20⌉ = 11 步。(7) 并入 (8) 首步，不另计。
    - 报告一 #12：(1)–(7) 原估 10 圈；(1)(2) 实用 2 圈，都首验接受，余下的代码步按 4 步计。
  - **M-05 20** = 代码步 (1a)(1b) 2 × 1.2 + (5) 1 × 1.25 + (6) 起 13 × 1.25。13 是不利端：`G_seg` 248 加 README 8 组，孪生不合并，1 + ⌈(256 − 5)/20⌉ = 14，减去 README 已在 (5) 的那 1 步。B4 在 (6) 首批换成实测。
    - **B4 的实测（第 46 圈 B 路验收，主 agent 照预登记分支 B4 落实，账本 N-70）。** 首批 5 个单元 6 个判断，每单元 1.2；剩余第二类单元 33，⌈33 × 1.2 / 20⌉ = 2。第二类步数由 13 换为 3（首批 1 加余下 2）。首批按规则只取小单元（平均 2.2 处调用，余下平均 10.4 处），没有推翻不利端；第二批的实测再核对。`C` 本身不在这里改，见账本 N-70。
  - **M-06 10** = 裁定步 6 × 1.25（1 + ⌈(44 + 42 − 5)/20⌉ = 6，删除并入）+ H-3 1 × 1.2 + M-06 末 1 × 1.25。42 是重叠单元在 `Controller` 一侧的组数（报告二，取数，未复跑）。
  - **两路排程**（第 6 节「派发的补充」；报告二表 C 的同类排法）。改 `src/` 的一路：M-05 (1a)(1b)(5) → M-04 (3)(4) → (5)(6)（各等 (2b)、(2a)）→ M-05 (6) 起 → M-06，约 33 轮。只读一路：M-04 (2a0) → (2a) → (2b) → 等 (6) → (8) → M-06 末，约 23 轮；(8) 约在第 47–61 圈，在改 `src/` 的一路结束（约第 71 圈）之前做完。之后 M-06 末与 M-07 约 5 轮。
  - **复评圈数：7。** 历史比例：全程 12/37；第 27–37 圈 3/11，其中第 31 圈那次替代了原定的 M-03 完成时的评审，其余两次（c32、c36）各起于一处条文没写到的对象。余下约 40 轮按 0.18 次每轮（2/11）计约 7 次。原来留的 3 次（M-04–M-06 各完成时 1 次）比任何一段的历史比例都低，不再单列，含在 7 次里。若步划分交主 agent 管理（第 6 节）真把与步有关的提请消掉，下一次复评按实际下调。
  - **B6 · 两路配对的回退。** 第 38 圈起计 4 个两路的轮之后，当圈验收者按「派发的补充」的对照量（首验接受率、每步阻塞卡片数）与基线比；任一项变差，此后单路，`C` 按串行改为 104，不另起复评。
- **本次修正的依据与算式**（复评 c30；复评 c25 的算式见快照 `review-c30`；取数在 `evidence/cycle-31/review-c30/verification.md` 第 4 节）：
  - **判断上限 20**（第 6 节，任务文件 P-20）。行数上限 30 不变。
  - **退回率按实测。** 第 1–30 圈首做的步 17 个，返工 4 圈，约 0.24。读码或裁定步每步按 0.25 圈退回计；编译器驱动的代码步按 0.2 计。复评 c25 取 0.33，那时只有前 12 步的数据。
  - **M-03 剩余 3**：A、B 两批，加退回 0.5，向上取整（第 6 节 M-03 一段）。
  - **M-04 剩余 28** = 第 (1)–(7) 步 10（不变）+ 第 (2a)(2b) 步 4 及退回 1 + 第 (8) 步起 10 及退回 3。
    - 第 (2a) 步：复评 c25 按 12 估 4 步，按 20 估 3 步；第 (2b) 步 1 步。分支 B1 在首批时按实测重算。
    - 第 (8) 步起：复评 c25 的 274 行（附录 H 的 273 行加 TR-127），加第 30 圈移入的 HX-078、HX-080 与复评 c30 移入的 5 个句柄行，共 281 行，其中机械 16 行；复评 c32 再加 N-48 补的 HX-131，共 282 行。J 取 175 + 7 + 1 = 183（复评 c25 的点估计 175 为取数，未复跑；新增 8 行各计 1）。1 + ⌈(183 − 5)/20⌉ = 10 步。行数上限要求至少 ⌈265/30⌉ = 9 步，不起作用。
  - **M-05 剩余 25** = 代码步 5 及退回 1 + 第二类 14 及退回 4 + 删除 1。第二类：`G_seg` = 248，1 + ⌈243/20⌉ = 14 步；孪生合并的比例仍由分支 B4 在第 (5) 步换成实测值。
  - **M-06 剩余 9** = 代码步 3 + H-3 1 + 裁定 1 + ⌈39/20⌉ = 3 + 退回 2。
  - **M-07 剩余 4**，不变。M-07 第 (3)–(5) 步约 20 行的估算不变：M-03、M-04 改动波及的行改在各自里程碑末重裁（契约 1 C 类「里程碑末的重裁」）。
- **已测的单位成本**（执行环境报告与主 agent 的派发记录）：
  - 实测窗口第 27–30 圈：每圈墙钟 31、64、55、49 分钟，平均 50 分钟；4 圈接受 5 步，首验接受 5/5，复评 0 圈。复评 c25 估的每圈约 33 分钟偏低：窗口里有一轮两路并行加合并，各圈都含主 agent 的处理。
  - 首批校准 6 行：工作者约 30 分钟，验收者约 20 分钟。
  - token：工作者 13–36 万、验收者 11–35 万、复评约 31 万一次（第 27–31 圈的派发记录）。
  - 按每圈 50 分钟，剩余 73 圈约 61 小时；按 33–60 分钟，约 40–73 小时；区间上限 99 圈约 83 小时。
  - `C` 计圈数，这些数不改变 `C`。
- 复评 c6 至 c25 时各里程碑的估算及其依据，见快照 `evidence/snapshots/review-c10/` 至 `review-c30/` 中 `write-surface-closure.md` 第 7 节。
- **下一次核对点**（复评 c36 改；复评 c32 的第一条「M-03 在第 35 圈结束时完成」已命中，第 34 圈完成）：
  - 第 40 圈结束时：M-04 第 (2a0) 步与 (2a) 首批、M-05 第 (1a)(1b) 步都已接受（两路三轮，留 0–1 圈退回）。
  - 第 56、58 圈的两条都已提前命中，撤去（复评 c54）：第 (6c) 步第 53 圈接受，`ungated-plumbing` 为 0；第 (8) 步首批第 54 圈接受并按 B2 重算，M-05 第二类第 51 圈全部接受。原文见快照 `review-c54`。
  - 第 57 圈结束时（复评 c55b 改）：整体核对已接受，M-04 完成。原来的条件（A1 余下 5 行与 A3 已接受）在第 55 圈命中。
  - 第 61 圈结束时（复评 c55b 改）：M-07 完成；只差隔离的 PostgreSQL 时照实写明，不因此复评。原来的条件（第 (8) 步全部接受）由上一条取代。
  - M-04 第 (2a) 首批按 B1、第 (8) 步首步按 B2 重算；M-05 第 (6) 步首批按 B4、M-06 第 (1) 步按 B5 重算；4 个两路的轮之后按 B6 判定。结果落在本节区间内不复评，超出区间由当圈验收者提请复评。
  - 判断上限 20 的回退条件（第 6 节）在每个裁定步判定；触发时按 12 重算剩余步数，结果超出区间才复评。
  - 上面按圈的两条未达成时，先由主 agent 查明原因并按第 6 节「步的划分由主 agent 管理」重排；只有原因落在契约、决定或完成条件上，才提请复评（复评 c36 改：原为一律由当圈验收者提请复评）。
- **硬预算。** 外部付费 USD 0（P-11），已用 0。不设验收圈数硬上限（P-6）。
