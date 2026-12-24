# Interactions with a registered action handler commit at a weaker isolation than the bindings they reach require

```escaped-defect
issue: #23
tier: full
mechanism: plan-inference
module: core, runtime
lanes: compile, contract, pg, facade-e2e
status: closed
fix-commit: 3b5e706
```

## Escaped defect

- 症状：非 `Get` 交互注册了 `Controller::register_action` 处理器，处理器写入的记录被某个要求可串行化的绑定观察（`requires_serializable=true`，或数据轨 `Transform`）。`Controller::dispatch` 仍以 `ReadCommitted` 开事务并提交：`DispatchResult.isolation == ReadCommitted`，处理器内 `current_isolation() == ReadCommitted`。没有升级，没有重试，也没有拒绝。下列情形都会出现：
  - 交互没有声明 `data`；
  - `data` 指向另一条记录；
  - `data` 指向被写的记录，但 `ActionKind` 与处理器实际的写入不符（`Update`，处理器却 insert）。
- 证据：`src/handler_dispatch_isolation_test.mbt` 在修复前提交 `4cb59b1` 上 native 与 js 都是 4/4 失败，SQLite 与 PostgreSQL 都失败。失败都落在隔离级的组合断言上（`:208`）：
  - `requires_serializable` 计数绑定：四个交互都得到 `result=ReadCommitted,handler=ReadCommitted,attempts=1`；
  - 数据轨 `Transform`：除 `WriteBUpdateDataB` 外，其余三个交互得到同样的结果。`WriteBUpdateDataB` 在修复前已是 `Serializable`，因为它声明的 `data` 与 `Update` 恰好落在 `Transform` 观察的变更上。
- 层：core（Pass 6 的可达种子）与 runtime（`Controller::dispatch` 选定隔离级处）。
- 根因（机制，而不是看得见的失败）：Pass 6 只从交互的 `data` 记录（按 `ActionKind` 的变更类型）或准入锁定的记录出发，求可达绑定的闭包，再据此推导隔离级。处理器的写集对编译器不可见，可能是任何记录；它触达的绑定不在这个闭包里。运行时直接采用这个按交互推导的隔离级，处理器是否注册不参与选择。规格要求沿 `ComputationSourceMap` 求可达算子闭包，并在 BEGIN 前按目标隔离级开事务（`docs/architecture/compiler-backward-inference-and-annotations.md`，Pass 6）；处理器写入可达的算子没有进入这个闭包。
- 最近的现有测试（路径；没有则写「无」和应负责的 lane）：
  - `src/runtime/v2_runtime_contracts_test.mbt` 的 `Pass 6 static transaction isolation direct dispatch (default vs explicit override) on SQLite and real PostgreSQL`。其中 `WritePlain` 注册了处理器，所在 schema 含 `requires_serializable` 绑定，测试断言它以 `ReadCommitted` 派发，即把缺陷行为当作契约。
  - `src/core/compiler_passes_test.mbt` 的 `Compiler Pass 6 & diagnostics: static isolation, multi-hop closure, legacy cyclic safety, and explain()`：只断言按交互推导的计划，不涉及处理器。
  - 应负责的 lane：facade-e2e + pg（需要 `computations` 的内置注册表与真实的数据轨 `Transform`）。
- 逃逸证明（escape-proof 命令与结果）：上述两个测试在修复前原样运行，均通过：修复前提交 `4cb59b1` 与 `16429ff` 只差文档，后者上的完整 `bash scripts/ci.sh` 全绿（native 796/796、js 795/795；`docs/axiom-honoured-declarations/evidence/cycle-9/acceptance/ci-16429ff.txt`）。改为断言正确值之后，前者在修复前失败：`bash scripts/escape-proof.sh --target native src/runtime 4cb59b1 'Pass 6 static transaction isolation direct dispatch*'` 得到 `red [test-failure]`，落在 `WritePlain` 的隔离级断言上（`ReadCommitted != Serializable`）。前者看得见隔离级，但断言的是错误的值；后者只看计划。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：隔离级测试的机制正常，断言值，覆盖双方言。缺的是「交互写集的来源」这一维度。测试只枚举了声明的 `data`，没有枚举处理器写入 `data` 之外记录的情形；唯一涉及处理器的断言把按 `data` 推导的结果当作正确值。
- 要补的覆盖（层、推导方法、目标文件）：
  - facade-e2e + pg：`src/handler_dispatch_isolation_test.mbt`，SQLite / PostgreSQL × native / js。
    - 变体：{`requires_serializable` 计数绑定, 数据轨 `Transform`} × {无 `data`、`data` 指向另一记录、`data` 指向被写记录但 `ActionKind::Update`、处理器只写不被观察的记录}。
    - 每次派发断言三项可观察量：`DispatchResult.isolation`、处理器内 `current_isolation()`、`DispatchResult.attempts == 1`。
    - 对照（修复前后都通过）：没有处理器的交互、`Get` 查询交互、`isolation_override`、不含可串行化要求绑定的 schema 中的处理器交互；按交互的计划隔离级不受处理器注册影响。
  - compile：`src/core/max_binding_isolation_test.mbt`，native / js / wasm-gc。`CompiledSchemaPlan::max_binding_isolation` 在无绑定、普通绑定、`requires_serializable` 绑定、数据轨 `Transform` 四种 schema 与 `CompiledSchemaPlan::empty()` 上的取值，以及 `explain()` 中的输出。
- 类别普查（修复后；B）。
  - 写集来源（Pass 6 的种子与运行时的补足）：

    | 写集来源 | 由谁决定隔离级 | 覆盖 |
    |---|---|---|
    | 声明的 `data`（按 `ActionKind` 的变更类型） | Pass 6 按交互推导 | covered（既有：`compiler_passes_test.mbt`、`v2_runtime_contracts_test.mbt`） |
    | 准入锁定的记录（无 `data` 时） | Pass 6 按交互推导 | covered（既有：`compiler_passes_test.mbt`） |
    | 已注册处理器的写入 | `Controller::dispatch` 在 BEGIN 前取按交互推导值与 `max_binding_isolation` 的较高者 | covered（本条） |

  - `binding_requires_serializable` 为真的成员（权威登记处：`src/core/compiler_passes.mbt` 中该函数，即 Pass 6 自身使用的判定；`max_binding_isolation` 复用它，没有第二个写者）：

    | 成员 | 覆盖 |
    |---|---|
    | 任意规格且 `requires_serializable=true` | covered（计数绑定） |
    | `Transform` 数据轨 | covered |

  - 执行处理器的入口（`execute_dispatch_attempt_in_tx` 的全部调用方，检索命令 `rg -n "execute_dispatch_attempt_in_tx\(" src -g "*.mbt" -g "!*_test.mbt" -g "!*_wbtest.mbt"`）：

    | 调用方 | 事务 | 本修复 |
    |---|---|---|
    | `Controller::dispatch`（`controller.mbt`） | 自开事务，经 `run_with_transaction_retry` | 适用 |
    | `BusinessTransactionScope::dispatch`（`business_transaction.mbt`） | 在外层业务事务内以 `SAVEPOINT` 执行，隔离级由外层事务决定 | 不适用：按本修复所属任务的范围判定，业务事务内写入的隔离级不在范围内；后来由 `2026-12-20-business-transaction-dispatch-isolation.md` 修复：低于要求时拒绝 |

    `dispatch_event_source` 不执行处理器（事件源没有处理器注册入口），隔离级不变。`Get` 交互不能注册处理器（`register_action` 拒绝）。
- red-first 证明（修复后；命令与结果）：
  - `bash scripts/escape-proof.sh --target native src 4cb59b1 'handler-backed dispatch isolation*'`：`ESCAPE-PROOF: red [test-failure]`，4/4 失败在隔离级断言上。`--target js` 结果相同。
  - `bash scripts/escape-proof.sh --target native src 4cb59b1 'dispatch isolation unchanged*'`：`ESCAPE-PROOF: green`，对照在修复前即通过。
  - 在修复之后的提交上，`bash scripts/escape-proof.sh --target {native,js} src HEAD '*dispatch isolation*'`：`ESCAPE-PROOF: green`，6/6 通过。
- 最小 schema 复现（下游报告时必填）：不适用。本缺陷由本仓库的最小 schema 探针发现。
- 依赖缺陷（仅 C2）：不适用。

## 修复

- core：`CompiledSchemaPlan` 新增 `max_binding_isolation : ExecutionIsolation`，编译时由 `schema.computation_bindings` 一次算出。只要任一绑定满足 `binding_requires_serializable`，取 `Serializable`，否则取 `ReadCommitted`；`CompiledSchemaPlan::empty()` 取 `ReadCommitted`。`explain()` 输出这一行。按交互的 `InteractionExecutionPlan.isolation` 不变。
- runtime：`Controller::dispatch` 对非 `Get` 且已注册处理器的交互，在 BEGIN 之前把隔离级定为按交互推导的值与 `max_binding_isolation` 的较高者。声明了 `data` 也不豁免。`DispatchOptions.isolation_override` 仍然优先。不引入事务中途升级，不新增 `RequireSerializableRetry` 的抛出点。运行时不扫描绑定。
- 既有测试：`v2_runtime_contracts_test.mbt` 中 `WritePlain` 的派发隔离级断言由 `ReadCommitted` 改为 `Serializable`（SQLite 两处、PostgreSQL 两处）。按交互计划的断言（`ReadCommitted`）保留。修复后完整 `bash scripts/ci.sh` 中没有其它既有测试受影响。
  - 受影响的人口另行核对：在 `dispatch_static_isolation` 中临时打印每次被提高的派发，跑完整 native 套件（SQLite 与 PostgreSQL）。被提高的交互只出现在 7 个测试文件中；除 `v2_runtime_contracts_test.mbt` 与本条的新测试外，其余文件没有断言隔离级、`attempts` 或重试次数。
  - 被提高的集合只取决于绑定与处理器注册，与时序无关。PostgreSQL 并发测试没有派发被提高的交互。

**后来的变化**：`2026-12-24-a-computation-that-needs-serializable-is-run-at-less.md` 把 `max_binding_isolation` 换成了 `serializable_computation_ids`，测试文件随之改名为 `src/core/serializable_computations_test.mbt`；调用者用 `DispatchOptions` 要了更低的级别而碰到要 `Serializable` 的计算时，现在重跑，不再照要的跑。
