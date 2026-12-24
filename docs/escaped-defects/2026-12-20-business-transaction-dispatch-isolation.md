# Interactions dispatched inside a business transaction run at the transaction's lower isolation without being rejected

```escaped-defect
issue: #23
tier: full
mechanism: transaction-boundary
module: runtime
lanes: facade-e2e, pg
status: closed
fix-commit: aecb16ba4741a86d75d7c0ebfbc1e9ad9a6daab4
```

本条是写面关闭任务（`docs/write-surface-closure/`，下称「该任务」）的一条执行结论，对应候选 H-3：「`BusinessTransactionScope::dispatch` 不读计划隔离级」。两格（SQLite、PostgreSQL）都在基线上复现。

修复与跟踪：
- `BusinessTransactionScope::dispatch` 这个写面保留，依据是该任务设计的决定 D-06（G1 删除清单）。
- 修复按该任务价值判断 P-7 (a) 交付：被派发交互的计划隔离级高于事务隔离级时，拒绝并报类型化错误。第 55 圈 B 路修复，提交见 `fix-commit`；本条由 `open` 转 `closed`。
- 按该任务价值判断 P-13，跟踪去向是该任务的设计与评审账本，不开 issue。

## 逐格结论

| 格 | 结论 | 失败位置 | 证据 |
|---|---|---|---|
| H-3 × SQLite | 复现 | 目标断言 `assert_eq(silent, [])`，得到 `["RecordLedger", "RecordNoteAndLedger"]`。只看 `RecordLedger` 就已复现：计划隔离级为 `Serializable`，派发没有被拒绝，`DispatchResult.isolation` 与处理器内的隔离级都是 `ReadCommitted`。这一格的违约在运行时层面；SQLite 物理上没有隔离不足，见下文「方言差异」 | `docs/write-surface-closure/evidence/cycle-1/h3-native-output.txt`、`h3-js-output.txt` |
| H-3 × PostgreSQL | 复现 | 同上，只看 `RecordLedger` 就已复现。另外，派发过程中物理事务的隔离级为 `read committed` | 同上 |

两格的结论都只依据 `RecordLedger`，即候选 H-3 原文的情形（计划隔离级高于事务隔离级）。`RecordNoteAndLedger` 是附加发现：它的计划隔离级是 `ReadCommitted`，`Controller::dispatch` 因为它注册了写处理器，在 BEGIN 之前把隔离级提到 `Serializable`，这一提升（台账 `2026-12-20-handler-dispatch-isolation.md`）不经过业务事务这条路径。P-7 (a) 的「计划隔离级」包含这一提升（负责人 2026-12-20 的补充结论，见该任务 P-7）：比较的是 `Controller::dispatch` 对该交互实际会采用的隔离级，两项都留在目标断言里。

- 探针源码：`docs/write-surface-closure/evidence/cycle-1/bt_dispatch_planned_isolation_probe_test.mbt.txt`。复现的测试不进入 `src/`，因为它在修复前会使门禁失败。
- 复跑：在产品代码与 `e225a67` 相同的检出上，从仓库根目录运行。本分支在该任务 M-01 第 4 步（首次改动产品代码）之前的提交都满足这一条；也可以直接用 `e225a67` 的检出，从本分支拷入探针文件，见 `evidence/cycle-1/00-baseline-equivalence.txt`。前两行是前置步骤：工具链路径，以及 js 所需的 `node_modules` 和隔离 PostgreSQL 容器（`127.0.0.1:55439`）。

  ```bash
  export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
  bash scripts/ensure-deps.sh
  cp docs/write-surface-closure/evidence/cycle-1/bt_dispatch_planned_isolation_probe_test.mbt.txt src/bt_dispatch_planned_isolation_probe_test.mbt
  NODE_PATH="$PWD/node_modules" moon test --target native ./src/bt_dispatch_planned_isolation_probe_test.mbt   # 也可用 --target js
  rm src/bt_dispatch_planned_isolation_probe_test.mbt
  ```

  预期结果：`Total tests: 2, passed: 0, failed: 2`，两个失败都落在目标断言上。
- 判别力：一个临时补丁让 `bt.dispatch` 在要求的隔离级高于事务隔离级时报错。打上这个补丁后，同一探针 2/2 通过；补丁运行完即撤销，不是修复方案（`evidence/cycle-1/h3-discrimination-temporary-patch.txt`）。

## Escaped defect

- 症状：业务事务以默认选项（`ReadCommitted`）打开。在事务内用 `BusinessTransactionScope::dispatch` 派发一个要求 `Serializable` 的交互，派发成功，事务正常提交，没有报错。下列观察量都是 `ReadCommitted`：`DispatchResult.isolation`、处理器内的 `current_isolation()`、作用域的 `current_isolation()`。PostgreSQL 上，派发过程中物理事务的 `current_setting('transaction_isolation')` 为 `read committed`。要求 `Serializable` 的两种来源都复现：
  - `RecordLedger`：Pass 6 的计划本身就是 `Serializable`（`data` 是一条 `requires_serializable` 绑定观察的记录）；
  - `RecordNoteAndLedger`：计划为 `ReadCommitted`，但它注册了写处理器，`Controller::dispatch` 会在 BEGIN 之前把它提到 `max_binding_isolation`，即 `Serializable`。
- 证据：对照在同一 schema 上成立，探针才算结论。两个计划值分别为 `Some(Serializable)`、`Some(ReadCommitted)`。经 `Controller::dispatch` 派发时，两个交互都是 `result=Serializable,handler=Serializable,attempts=1`，PostgreSQL 的物理事务为 `serializable`。经 `bt.dispatch` 派发时则是 `result=ReadCommitted,handler=ReadCommitted`，PostgreSQL 物理事务为 `read committed`，并以 `committed, scope isolation=ReadCommitted` 结束。native 与 js 的结果相同。
- 方言差异：SQLite 驱动对任何隔离级都在唯一连接上执行 `BEGIN IMMEDIATE`（`src/driver/sqlite_native.mbt`、`sqlite_js.mbt` 的 `begin_transaction`；`DriverCapability::sqlite().supports_concurrent_connections == false`），物理上没有并发事务，看不到隔离级降低带来的异常。运行时层面的违约在两个方言上相同：没有拒绝，并按 `ReadCommitted` 报告与执行。两格结论一致。
- 同族：`2026-12-20-handler-dispatch-isolation.md`（`mechanism: plan-inference`）修的是 `Controller::dispatch` 的隔离级。它的入口普查表把本条的入口排除在外。按 `mechanism: transaction-boundary` 检索，没有更早的条目。
- 层：runtime。
- 根因（机制，而不是看得见的失败）：`BusinessTransactionScope::dispatch`（`src/runtime/business_transaction.mbt`）把作用域的 `self.isolation` 原样传给 `execute_dispatch_attempt_in_tx`，并写进 `DispatchResult.isolation`。它既不读交互计划的 `isolation`，也不调用 `Controller::dispatch_static_isolation`。与之对比，`Controller::dispatch` 在 BEGIN 前经 `resolve_plan_isolation(self.dispatch_static_isolation(...))` 决定隔离级。外层事务在 `Controller::run_in_business_transaction` 里已按 `BusinessTransactionOptions.isolation` 开启，内层派发既不升级、也不拒绝。规格把「在 `run_in_business_transaction` 中」点名为 Pass 6 静态隔离要根治的场景（`docs/architecture/compiler-backward-inference-and-annotations.md` 第 116 行，`docs/architecture/interaqt-mesh-practice-review.md` 第 138 行），该路径没有接入这一推导。
- 最近的现有测试（路径；没有则写「无」和应负责的 lane）：
  - `src/runtime/v2_runtime_contracts_test.mbt` 的 `Pass 6 static transaction isolation direct dispatch (default vs explicit override) on SQLite and real PostgreSQL`：只经 `Controller::dispatch`。
  - `src/handler_dispatch_isolation_test.mbt`：只经 `Controller::dispatch`。它对应的台账条目 `2026-12-20-handler-dispatch-isolation.md` 的入口普查表，把 `BusinessTransactionScope::dispatch` 记为「不适用：业务事务内写入的隔离级不在范围内」。
  - `src/runtime/v2_properties_and_routing_test.mbt` 的 `Properties + Get inside BusinessTransactionScope with SAVEPOINT isolation`、`src/pg_full_stack_transactions_e2e_test.mbt` 的业务事务段：都在业务事务内派发，但被派发交互要求的隔离级都不高于事务隔离级。
  - 应负责的 lane：facade-e2e + pg。
- 逃逸证明（escape-proof 命令与结果）：上列测试在基线上全部通过。`1ad923a` 的完整 `bash scripts/ci.sh` 退出码 0（wasm-gc 82、native 839、js 806），`1ad923a` 与 `e225a67` 的产品代码相同（`docs/write-surface-closure/evidence/d0/baseline/ci-summary.txt`）。结论是「green：测试跑了，但看不见」。要求可串行化的两种来源都由绑定决定（`requires_serializable=true` 或数据轨 `Transform`）。检索同时出现这两种绑定之一与 `run_in_business_transaction` 的测试文件（`rg -l 'requires_serializable=true|TransformTrack::DataTrack' src -g '*_test.mbt' | xargs rg -l run_in_business_transaction`），只有 `src/runtime/v2_runtime_contracts_test.mbt`。该文件的两段业务事务（`:1078`、`:1477` 起的测试）所在的 schema 都不含这类绑定。修复之前的 `99ab94f` 上，前两份测试用 `scripts/escape-proof.sh` 单独跑过，native 与 js 都是 `ESCAPE-PROOF: green`：`src '*dispatch isolation*'` 6 / 6，`src/runtime 'Pass 6 static transaction isolation direct dispatch*'` 1 / 1（`docs/write-surface-closure/evidence/cycle-55/lane-b/isolation/nearest-*.txt`）。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：隔离级测试的机制正常，既断言值，也覆盖两个方言。缺的是「派发入口」这一维度：只枚举了 `Controller::dispatch`，没有枚举 `BusinessTransactionScope::dispatch`（及经它转发的 `dispatch_internal`）。上一次修复的普查表明确把它排除在外。
- 要补的覆盖（层、推导方法、目标文件）：facade-e2e + pg，`src/business_transaction_dispatch_isolation_test.mbt`，SQLite 与 PostgreSQL × native 与 js。维度与来源：
  - 交互 7 种，按 `Controller::dispatch` 怎样得出隔离级分：计划值、写处理器的提升、`Internal`（经 `dispatch_internal`）、没有处理器的写、只读 `Get`、落事件的 `Get`、被可串行化绑定订阅的 `Get`。每种的要求值先由 `Controller::dispatch` 的结果核对，不只写在表里；
  - 事务的隔离级 2 种（`IsolationLevel` 的全部取值）；
  - 在事务体里或在保存点里；
  - 失败的派发怎样处理：`Abort`、`Continue`。

  被拒绝的格断言：错误的种类与四个字段；处理器没有运行；业务表、`_InteractionEvent_`、`_DispatchIdempotency_` 的行数不变；`Continue` 之下事务照常往下走并提交。`Abort` 之下事务体接住这个错误再往下走，事务仍作废：之后的派发与事务本身都报 `BusinessTransactionBoundary`（`Aborted`），什么都没有写下；这一格在第 55 圈验收之后补上，去掉它守的规则就失败（变体 J5，`docs/write-surface-closure/evidence/cycle-55/lane-b-m06/tests/`）。没有被拒绝的格断言派发成功，隔离级等于事务的。
- 规则与各入口的结论：次序是 `ReadCommitted` < `Serializable`；计划为 `ReadOnly` 的按 `ReadCommitted` 执行，任何事务都满足（`isolation_satisfies`）。

  | 入口或情形 | 结论 |
  |---|---|
  | `BusinessTransactionScope::dispatch` | 要求的隔离级高于事务的：报 `RuntimeError::InsufficientIsolation`，在打开保存点、占用幂等键之前。等于或低于：不变 |
  | `dispatch_internal` | 经 `dispatch`，同一规则 |
  | 保存点里的派发 | 同一个作用域，同一规则 |
  | 嵌套的 `run_in_business_transaction` | 不变：一律以 `Reentrant` 拒绝，没有内层的隔离级可比 |
  | 只读 `Get`（没有订阅者，也不落事件） | 不会被拒绝：顶层也不开事务 |
  | 落事件或加锁的 `Get` | 按计划值比较；被可串行化的绑定订阅时，在 `ReadCommitted` 的事务里被拒绝 |
  | 系统交互（`InteractionVisibility::Internal`） | 没有例外，同一规则。框架自己派发它们的地方（定时触发）走 `Controller::dispatch`，自己开事务，不受影响 |
  | 幂等键已经用过的重放 | 同样拒绝，五张表不变；在 `Serializable` 的事务里照常重放，也不写。运行所得，两库，native 与 js：探针 `docs/write-surface-closure/evidence/cycle-55/lane-b-acceptor/probes/acc55_isolation_test.mbt.txt`，输出是同目录的 `secrets-isolation-truthy-fixed-native.txt` 与 `-js.txt`。没有写成测试 |

  `Controller::dispatch` 的 `isolation_override` 仍可以由调用方写明取更低的隔离级；事务内派发没有这个选项。
- 类别普查（修复后）：`Controller::execute_dispatch_attempt_in_tx` 的全部调用方，与其它在已开的事务里执行交互的入口。

  | 调用方 | 状态 |
  |---|---|
  | `Controller::dispatch`（经 `dispatch_with_post_commit_depth`） | covered：隔离级在 BEGIN 之前由 `resolve_dispatch_isolation` 决定 |
  | `BusinessTransactionScope::dispatch` | covered：用同一个函数求要求值，低于它就拒绝 |
  | 事件源（`dispatch_event_source`） | 不适用：自己开事务，业务事务的作用域没有派发事件源的方法 |

- red-first 证明（修复后；命令与结果）：过滤式 `'business transaction dispatch below the required isolation*'`。
  - `bash scripts/escape-proof.sh --target native|js src 99ab94f '<过滤式>'` → `Total tests: 2, passed: 0, failed: 2`，`ESCAPE-PROOF: red [test-failure]`。
  - 同一命令在 `ace75ac` 上 → `Total tests: 2, passed: 2`，`ESCAPE-PROOF: green`。
  - 输出：`docs/write-surface-closure/evidence/cycle-55/lane-b/isolation/`。测试从错误的文本读出种类与字段，不引用新的错误，所以在修复之前也能编译。
  - 判别：变体与结果见 `docs/write-surface-closure/evidence/cycle-55/lane-b/variants/group2.json`、`group2.txt`。
- 最小 schema 复现（下游报告时必填）：不适用。候选来自 issue #23 最后一条评论的读码推断，复现用的是本仓库的最小 schema：两个实体、一个带 `requires_serializable` 的 `Count` 绑定、两个交互。
- 依赖缺陷（仅 C2）：不适用。
