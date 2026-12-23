# An asynchronous computation's target was taken from the application's definition, not checked against the schema declaration

```escaped-defect
issue: #23
tier: full
mechanism: admission-policy
module: async_computations
lanes: contract
status: closed
fix-commit: 1b0946211e2dffc2196966a5c5f8dc6b45db541e
```

本条是写面关闭任务（`docs/write-surface-closure/`，下称「该任务」）的执行结论，对应设计发现 F-15 与决定 D-12，在该任务 M-04 第 (4) 步修复。它是 `2026-12-22-computation-owner-from-handle-self-report.md` 普查表最后一行（`handle_async_return`，标 debt）所指的那条路；同机制的既有条目连同那一条共 5 条，加本条 6 条（`grep -l 'mechanism: admission-policy' docs/escaped-defects/*.md`），按缺陷协议第 5 节，合并时在 PR 描述里点出。

修复与跟踪：
- 按该任务价值判断 P-13，跟踪去向是该任务的设计与评审账本，不开 issue、不在 issue 上评论。
- 修复跨两个包：对照与钉住在 runtime（`src/runtime/protocol.mbt`、`controller.mbt`），引擎一侧的改接与第二处对照在 async_computations（`src/async_computations/engine.mbt`）。`module` 取缺陷所在的引擎。

## Escaped defect

- 症状：异步计算的写在定义自带的目标下进行（调度器经 handle 的 `target()`，`handle_async_return` 经 `entry.def.target` 定上下文的属主）。这个目标由构造 `AsyncComputationDef` 的代码给出，修复前没有任何地方把它与 schema 对照：
  1. 自选目标的定义经 `AsyncComputationEngine::register` 与 `attach` 进入调度器：`attach` 以内核铸造的能力调用加闸的 `Controller::register_computation`（M-04 第 (3) 步留下的临时铸造，基线上则直接调用当时未加闸的同一入口），`setup` 正常结束，一个没有任何计算绑定的事实实体被写入 1 行；经上下文写（`create_owned_entity`）与经 `SyncEntityRecords` 结果两种写法都是如此。
  2. 一个从未挂接的引擎拿着同名、同任务表、目标自选的定义去应用另一个引擎创建并完成的任务：`handle_async_return` 以这个自选目标为属主应用结果，同样写入 1 行。
  另有同根的一点：引擎保存的定义与应用共享 `Properties` 目标的属性数组，应用之后改动数组，引擎交出的目标跟着改变。
- 证据（测试输出）：`src/async_computations/async_declared_target_test.mbt` 的前三个测试在修复前的提交 `c8edb4e` 上 3 个全部失败，都在目标断言上：`(false, 1) != (true, 0)`（`setup` 没有失败且 `Acct` 写入 1 行；第三个测试是 `handle_async_return` 没有报错且写入 1 行）。输出：`docs/write-surface-closure/evidence/cycle-42/lane-a/01-red-native.txt`、`01-red-js.txt`。设计期在模块之外的同类攻击：`docs/write-surface-closure/evidence/d2/review-d2/async-engine-self-chosen-target.txt`、`evidence/d3/05-async-return-before-fix.txt`。
- 层：async_computations（`src/async_computations/engine.mbt`）与 runtime（`src/runtime/protocol.mbt` 的 handle 解析）。
- 根因（机制，而不是看得见的失败）：内核代调用方把一个调用方选定写入对象的 handle 交给了没有声明对照的注册入口。`attach` 把应用定义的目标原样包成 `AsyncComputationHandle` 交给直接注册入口，`resolve_schema_handles` 对直接注册的 handle 不做任何对照；`handle_async_return` 不经调度器，直接以 `entry.def.target` 为属主构造上下文，也不对照。引擎保存的是应用的定义值本身。
- 最近的现有测试（路径；没有则写「无」和应负责的 lane）：
  - `src/async_computations/async_lifecycle_test.mbt` 的 `entity-scope and relation-scope async lifecycle (setup skip, replace & patch apply, downstream propagation) on SQLite and PG`：定义的目标与 schema 的异步绑定一致，只覆盖如实的定义。
  - `src/async_computations/async_hygiene_compat_test.mbt` 的 `parallel worktree hygiene & runtime backward compatibility (… multi-instance engine isolation) on SQLite & real PostgreSQL`：多个引擎实例并存，但每个引擎只应用自己挂接后创建的任务。
  - `src/runtime/computation_owner_pinning_test.mbt` 的 `computation owner pinning*`：同一族（属主来自 handle 的自报值），只覆盖工厂一路。
  - 应负责的 lane：contract（async_computations 包黑盒）。
- 逃逸证明（escape-proof 命令与结果）：在只含红测试的提交 `c3b0d89`（= `c8edb4e` 加新测试文件）的临时检出上运行，三条最近的现有测试在修复前都是 green，即测试跑了但看不见：`bash scripts/escape-proof.sh --target native src/async_computations c8edb4e 'entity-scope and relation-scope async lifecycle*'`（1/1）、`… src/async_computations c8edb4e 'parallel worktree hygiene*'`（1/1）、`… src/runtime c8edb4e 'computation owner pinning*'`（6/6），各 `ESCAPE-PROOF: green`（`docs/write-surface-closure/evidence/cycle-42/lane-a/06-escape-proof-nearest-tests.txt`）。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：异步测试的机制正常，断言值，也覆盖两个方言。缺的是「定义的目标从哪里来」这一维度：已有测试的定义都如实对应 schema 的异步绑定，没有枚举「目标没有声明」「未挂接的引擎应用别的引擎的任务」「目标数组与应用共享」。
- 要补的覆盖（层、推导方法、目标文件）：async_computations 包黑盒契约测试 `src/async_computations/async_declared_target_test.mbt`（三个红测试，加一个「引擎持有自己的目标副本」的正对照，SQLite 内存库）；runtime 包黑盒 `src/runtime/computation_handle_id_pinning_test.mbt`（按声明注册与工厂两路的 handle 的 `id()` 在解析时钉住；非异步绑定上的按声明注册被拒；按声明注册的 handle 的目标在解析时复制，提交 `4f36b1c` 补）。维度从「调度器 handle 的来源」与「定属主的位置」两份检索派生（下表）。修复的判别力：七个变体各被至少一个测试抓到（`docs/write-surface-closure/evidence/cycle-42/lane-a/05-mutations.txt`）。
- 类别普查（修复后；B）：调度器 handle 的来源与定属主的位置，检索命令与输出在 `docs/write-surface-closure/evidence/cycle-42/lane-a/02-f15-lists-1b09462.txt`（A、C 节；修复前 `02-f15-lists-c8edb4e.txt`）。

  | 位置 | 写入对象（属主）的来源 | 状态 |
  |---|---|---|
  | `src/runtime/protocol.mbt:1597` `resolve_schema_handles` 第一处 `push` | 经加闸的 `register_handle` 直接注册的 handle；非测试调用点只有 `Controller::register_computation` 转交自己的能力参数（A3 节），内核不再代调用方铸造 | covered by gate（第 41 圈的编译失败对照） |
  | `src/runtime/protocol.mbt:1613` 同函数第二处 `push` | 经 `register_declared_handle` 交来的 handle：读一次 `target()`、`id()`，要求 schema 在该目标上有异步计算绑定，钉住 | covered（`async_declared_target_test.mbt` 前两个测试；`computation_handle_id_pinning_test.mbt`） |
  | `src/runtime/protocol.mbt:1632` 同函数第三处 `push` | 工厂一路，`build_handle_from_binding` 对照并钉住 | covered（上一条目；`id()` 的钉住由 `computation_handle_id_pinning_test.mbt` 补上） |
  | `src/async_computations/engine.mbt:859` `handle_async_return` 的 `active_owner=Some(entry.def.target)` | 引擎在 `register` 时复制的目标；应用结果之前对照 schema（`:649`） | covered（`async_declared_target_test.mbt` 第三、四个测试）。引擎的 handle 当时仍把这个数组交给应用，见 `2026-12-23-async-target-array-reaches-the-application.md` |
  | `src/runtime/scheduler.mbt` 三处 `with_owner_scope`、`src/migration` 三处 `active_owner=Some(target)` | 来自 `resolve_schema_handles` 的结果，与上三行同一来源 | covered by construction |

- red-first 证明（修复后；命令与结果）：
  - `bash scripts/escape-proof.sh --target native src/async_computations c8edb4e '*self-chosen target*'` → `Total tests: 3, passed: 0, failed: 3`，`ESCAPE-PROOF: red [test-failure]`；`--target js` 同（`docs/write-surface-closure/evidence/cycle-42/lane-a/01-red-native.txt`、`01-red-js.txt`，运行时工作区处于只含红测试的 `c3b0d89`）。修复提交没有改动 async_computations 包里别的测试文件，新文件的第四个测试只用旧接口，所以从修复后的树直接运行同一命令得到同一结论（native 已核对：`01-red-native-from-step-tree.txt`）。
  - `bash scripts/escape-proof.sh --target native src/async_computations HEAD '*self-chosen target*'`（HEAD = `1b09462`）→ `Total tests: 3, passed: 3`，`ESCAPE-PROOF: green`；`--target js` 同（`04-green-native.txt`、`04-green-js.txt`）。
  - 修复：`AsyncComputationEngine::attach` 不再铸造能力，改经新的公开入口 `Controller::register_declared_computation`（→ `ComputationRegistry::register_declared_handle`）交出 handle；`resolve_schema_handles` 对这类 handle 读一次 `target()` 与 `id()`，要求 `schema_declares_async_computation_on(schema, 目标的规范键)`，否则 `RuntimeError::Unsupported`，`setup` 失败关闭；通过后与工厂一路同样包成 `PinnedHandle`。`AsyncComputationEngine::register` 以 `ComputationTarget::owned_copy`（改为公开）复制定义的目标自己持有；`handle_async_return` 在应用结果之前用同一函数对照 schema，不符报 `AsyncError::InvalidConfiguration`。
- 最小 schema 复现（下游报告时必填）：不适用（读码与设计期实测发现，不来自下游报告）。最小 schema 在 `async_declared_target_test.mbt`：两个实体 `Acct`、`Shadow`；第三个测试另有一条绑定在 `Shadow` 上的异步 Custom 计算。
- 依赖缺陷（仅 C2）：不适用。
