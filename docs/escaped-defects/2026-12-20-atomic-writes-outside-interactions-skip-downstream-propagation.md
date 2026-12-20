# Atomic writes on `Controller` and `BusinessTransactionScope` change a fact column or a global key without driving the computations that read it

```escaped-defect
issue: #23
tier: full
mechanism: incremental-derivation
module: runtime
lanes: facade-e2e, pg
status: closed
fix-commit: 0a81e350d60005e616f703dc8d0610ac442e72b2
```

本条是写面关闭任务（`docs/write-surface-closure/`，下称「该任务」）的一条执行结论，对应候选 H-2「原子写不发变更事件」中持有者为 `Controller` 与 `BusinessTransactionScope` 的 16 格：{`Controller`、`BusinessTransactionScope`} × {`atomic_increment`、`atomic_compare_and_set`} × {`AtomicTarget::RecordField` 指向一个没有声明拥有者、被下游计算读取的事实列；`AtomicTarget::GlobalKey` 指向一个没有声明拥有者、被下游计算读取的全局键} × {SQLite、PostgreSQL}。16 格都在基线上复现。

持有者为 `ActionWriteContext` 的格子见 `2026-12-20-action-context-atomic-writes-skip-downstream-propagation.md`，处置不同，分开登记。

所在写面要删除，修复的形态就是删除这四个方法（`Controller::atomic_increment`、`Controller::atomic_compare_and_set`、`BusinessTransactionScope::atomic_increment`、`BusinessTransactionScope::atomic_compare_and_set`）。依据是该任务设计的决定 D-06，它来自价值判断 P-2、P-3。按该任务价值判断 P-13 与任务特定说明第 5 条，证明采用删除型形态：

- 基线上复现该行为的测试及其输出，存在 `evidence/`，不进入 `src/`；
- 加上这四个符号从 `src/runtime/pkg.generated.mbti` 消失的差异。

原因是修复之后被测的方法不再存在，回归测试无法引用它。删除由该任务里程碑 M-01 第 4 步交付（与 `2026-12-20-atomic-writes-outside-interactions-skip-derived-guard.md` 同一个删除提交 `0a81e35`）；本条随之 `closed`，`.mbti` 差异的位置见下文「red-first 证明」。按 P-13，跟踪去向是该任务的设计与评审账本，不开 issue。

## 逐格结论

### 记录字段的 8 格

下游计算是全局值 `nd_hits_total`，声明为 `NdItem.hits` 的 `Summation`。`hits` 没有任何声明写者，调用方本来可以写它。

| 格 | 结论 | 目标断言处的实际值 | 证据 |
|---|---|---|---|
| `Controller` × `atomic_increment` × SQLite | 复现 | 被接受，返回 `Int(8)`；`hits` `3 → 8`；提交后 `nd_hits_total` 仍为 `Float(3)`，按存储行重算为 8 | `evidence/cycle-3/h2-native-atomic_write_downstream_holder_probe_test.txt`、`h2-js-…` |
| `Controller` × `atomic_increment` × PostgreSQL | 复现 | 同上 | 同上 |
| `Controller` × `atomic_compare_and_set` × SQLite | 复现 | 被接受，返回 `true`；`hits` `3 → 7`；`nd_hits_total` 仍为 `Float(3)`，重算为 7 | 同上 |
| `Controller` × `atomic_compare_and_set` × PostgreSQL | 复现 | 同上 | 同上 |
| `BusinessTransactionScope` × `atomic_increment` × SQLite | 复现 | 被接受、业务事务提交，返回 `Int(8)`；`hits` `3 → 8`；`nd_hits_total` 仍为 `Float(3)`，重算为 8 | 同上 |
| `BusinessTransactionScope` × `atomic_increment` × PostgreSQL | 复现 | 同上 | 同上 |
| `BusinessTransactionScope` × `atomic_compare_and_set` × SQLite | 复现 | 被接受、业务事务提交，返回 `true`；`hits` `3 → 7`；`nd_hits_total` 仍为 `Float(3)`，重算为 7 | 同上 |
| `BusinessTransactionScope` × `atomic_compare_and_set` × PostgreSQL | 复现 | 同上 | 同上 |

8 个失败都落在目标断言 `assert_eq(violations, [])` 上：SQLite 的格子在探针第 341 行，PostgreSQL 的格子在第 349 行。native 与 js 结果相同，两种方言结论相同。

每格的对照都在目标断言之前断言并通过，所以失败不是夹具错误：

- 正对照：同一 schema 上，交互 `SetHits` 的处理器以 `update_fact` 把同一行的 `hits` 设为 3，在它自己的派发里提交；`nd_hits_total` 从 `Float(0)` 变为 `Float(3)`，等于按存储行重算的和。目标断言与正对照用的是同一个谓词（声明的值等于按存储行重算的值），所以这个谓词在该 schema 上能成立。
- 原子写被接受：自增返回新值，比较设置返回 `true`。
- 存储值确实改变：`Some(Int(3))` → `Some(Int(8))` 或 `Some(Int(7))`。
- 业务事务内的格子，原子写是该事务内对这一行的唯一写入，结论在提交之后读取。

判别对照：一个临时补丁在 `ActionWriteContext` 的两个原子写与 `BusinessTransactionScope::atomic_increment` 之后，在同一事务里对同一行追加一次同值的 `update_fact`，使已有的基线快照把它变成一条 `Update` 事件；`Controller` 的两个方法与 `BusinessTransactionScope::atomic_compare_and_set` 不打补丁。运行前写下的预测是被打补丁的 6 格通过、其余 6 格失败在目标断言上；native 与 js 的结果都与预测逐格相同（`evidence/cycle-3/h2-discrimination-temporary-patch.txt`，含补丁差异与输出）。补丁已撤销，未提交。这说明目标断言对「是否产生变更事件」敏感，且一格的结论不受他格影响。

- 探针源码：`docs/write-surface-closure/evidence/cycle-3/atomic_write_downstream_holder_probe_test.mbt.txt`。播种与正对照只走交互派发。
- 复跑：在产品代码与 `e225a67` 相同的检出上，从仓库根目录运行。本分支在该任务 M-01 第 4 步之前的提交都满足这一条（`evidence/cycle-3/00-baseline-equivalence.txt`）。PostgreSQL 的格子经 `@driver.with_isolated_pg_db` 在 `127.0.0.1:55439` 上运行。

  ```bash
  export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
  bash scripts/ensure-deps.sh
  cp docs/write-surface-closure/evidence/cycle-3/atomic_write_downstream_holder_probe_test.mbt.txt src/atomic_write_downstream_holder_probe_test.mbt
  NODE_PATH="$PWD/node_modules" moon test --target native ./src/atomic_write_downstream_holder_probe_test.mbt   # 也可用 --target js
  rm src/atomic_write_downstream_holder_probe_test.mbt
  ```

  预期结果：`Total tests: 8, passed: 0, failed: 8`，失败落在第 341 行（SQLite）与第 349 行（PostgreSQL）的目标断言上，每行输出带 `[持有者, 操作, 目标, 方言]` 标签。

### 全局键的 8 格

下游计算是全局值 `gk_mirror`，一个 `RealDictionary` 计算，唯一的数据依赖是 `DictionaryDep(gk_base)`，值就是该键（缺省为 0）。`gk_base` 是一个没有任何计算拥有的全局键，调用方本来可以写它。`Schema::compile` 接受这样的 schema（只检查被依赖的字典存在）。

「应当更新」按验收记录「下一步要达成的结果」第 3 条（运行期复评 c2 改写）由声明定义：提交之后，`gk_mirror` 等于按 `gk_base` 的存储值重新求值的结果，即 `gk_mirror == gk_base`。依据见 `evidence/cycle-3/review-c2/verification.txt` 第 2 节。

| 格 | 结论 | 目标断言处的实际值 | 证据 |
|---|---|---|---|
| `Controller` × `atomic_increment` × SQLite | 复现 | 被接受，返回 `Int(8)`；`gk_base` `3 → 8`；提交后 `gk_mirror` 仍为 `Int(3)`，按存储值重算为 8 | `evidence/cycle-3/h2-native-atomic_write_unowned_global_key_downstream_probe_test.txt`、`h2-js-…` |
| `Controller` × `atomic_increment` × PostgreSQL | 复现 | 同上 | 同上 |
| `Controller` × `atomic_compare_and_set` × SQLite | 复现 | 被接受，返回 `true`；`gk_base` `3 → 7`；`gk_mirror` 仍为 `Int(3)`，重算为 7 | 同上 |
| `Controller` × `atomic_compare_and_set` × PostgreSQL | 复现 | 同上 | 同上 |
| `BusinessTransactionScope` × `atomic_increment` × SQLite | 复现 | 被接受、业务事务提交，返回 `Int(8)`；`gk_base` `3 → 8`；`gk_mirror` 仍为 `Int(3)`，重算为 8 | 同上 |
| `BusinessTransactionScope` × `atomic_increment` × PostgreSQL | 复现 | 同上 | 同上 |
| `BusinessTransactionScope` × `atomic_compare_and_set` × SQLite | 复现 | 被接受、业务事务提交，返回 `true`；`gk_base` `3 → 7`；`gk_mirror` 仍为 `Int(3)`，重算为 7 | 同上 |
| `BusinessTransactionScope` × `atomic_compare_and_set` × PostgreSQL | 复现 | 同上 | 同上 |

8 个失败都落在目标断言 `assert_eq(violations, [])` 上：SQLite 的格子在探针第 360 行，PostgreSQL 的格子在第 368 行。native 与 js 的判定行逐行相同（排序后 `diff` 为空），两种方言结论相同。

每格的对照都在目标断言之前断言并通过：

- 正对照（第 3 条的五项）：同一个键 `gk_base`、同一个下游 `gk_mirror`、同一谓词（`gk_mirror == gk_base`）。在被测写入之前，在它自己的已提交框架事务里（`Controller::run_in_retryable_framework_transaction`），把 `gk_base` 设为 3，并以内核自己为全局计算输出构造的 `_RealDictionary_` 变更事件形态（`src/runtime/scheduler.mbt` 第 1570–1603 行，`ComputationTarget::Global(key)` 分支：`record_name` 为 `_RealDictionary_`、`record_id` 为键名、字段 `key`/`value`、`changed_keys` 为 `["value"]`，首次写为 `Create`）经 `Controller::propagate_mutations_in_tx` 进入传播。`gk_mirror` 从 `Int(0)` 变为 `Int(3)`，谓词成立。SQLite 与 PostgreSQL 上每格各通过一次，native 与 js 都是 12/12。
- 原子写被接受：自增返回 `Int(8)`，比较设置（期望 3、新值 7）返回 `true`。
- 存储值确实改变：`Some(Int(3))` → `Some(Int(8))` 或 `Some(Int(7))`。
- 业务事务内的格子，原子写是该事务内对这个键的唯一写入，结论在提交之后读取；正对照在另一个、更早提交的事务里。

判别对照：同一探针文件只把 `gk_emulate_fix` 改为 `true`，探针在原子写提交之后自己补发与正对照相同形态的事件（即正确行为）。运行前的预测是 12 格全部通过；native 与 js 都是 `Total tests: 12, passed: 12, failed: 0`，每格 `gk_mirror` 随之变为 8 或 7（`evidence/cycle-3/h2-global-key-discrimination.txt`，含开关差异与输出）。说明目标谓词能接受正确行为，失败来自缺少事件，而不是谓词或夹具。

- 探针源码：`docs/write-surface-closure/evidence/cycle-3/atomic_write_unowned_global_key_downstream_probe_test.mbt.txt`（一个文件含三个持有者的 12 格；`ActionWriteContext` 的 4 格登记在另一条）。正对照用到 `Controller.storage`、`run_in_retryable_framework_transaction`、`propagate_mutations_in_tx`，这些符号该任务之后会加闸，所以探针只放 `evidence/`。
- 复跑（条件同上）：

  ```bash
  export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
  bash scripts/ensure-deps.sh
  cp docs/write-surface-closure/evidence/cycle-3/atomic_write_unowned_global_key_downstream_probe_test.mbt.txt src/atomic_write_unowned_global_key_downstream_probe_test.mbt
  NODE_PATH="$PWD/node_modules" moon test --target native ./src/atomic_write_unowned_global_key_downstream_probe_test.mbt   # 也可用 --target js
  rm src/atomic_write_unowned_global_key_downstream_probe_test.mbt
  ```

  预期结果：`Total tests: 12, passed: 0, failed: 12`，失败全部落在第 360 行（SQLite）与第 368 行（PostgreSQL）的目标断言上；其中持有者为 `Controller` 与 `BusinessTransactionScope` 的 8 个属于本条。每格的两行输出（`control …`、`probe …`）带 `[持有者, 操作, 目标, 方言]` 标签。

## Escaped defect

- 症状：交互之外，用 `Controller` 或业务事务作用域对一个事实列或一个无主全局键做原子写，存储值改变、调用成功，但读取它的计算没有更新；提交后声明的派生值与按存储值重算的值不一致（3 对 8、3 对 7）。
- 证据：见上表与 `evidence/cycle-3/`。
- 同族检索：`grep -l 'mechanism: incremental-derivation' docs/escaped-defects/*.md` 命中 `2026-12-20-audit-callback-writes-skip-propagation.md`（H-4）。两条失效的规则相同：一次已提交的基础事实写入没有进入事件传播。代码路径不同：H-4 是收集了事件却丢弃；本条是原子写路径从不构造事件。不是同一处代码的复发。另检索 `atomic`，命中的两条（H-1 的两条）是归属检查，与事件无关。
- 层：runtime。
- 根因（机制，而不是看得见的失败）：
  - `Controller::atomic_increment` / `atomic_compare_and_set`（`src/runtime/controller.mbt`）直接转给 `ERStorage::atomic_increment` / `atomic_compare_and_set` 的非事务形式。它们不开框架事务、不收集事件、不调用调度器的传播。
  - `BusinessTransactionScope` 的两个同名方法（`src/runtime/business_transaction.mbt`）调用 `ERStorage::*_in_tx`，并经 `pre_read_tx_baseline_if_needed` / `record_tx_baseline_after_atomic`（`src/runtime/atomic_baseline.mbt`）记下一份写前快照。这份快照只被 `merge_tx_baseline_snapshots_into_events` 读取：它只改写此后同一行上已有的 `Update` 事件（替换 `old_record`、合并 `changed_keys`），自己不生成事件。业务事务提交时（`run_in_business_transaction` 末尾）快照被清空，也不生成事件。所以原子写之后同一事务里没有对该行的 `Update` 时，这次变更不产生任何事件，依赖该列的计算不会被唤醒。
  - 目标为 `AtomicTarget::GlobalKey` 时，两个快照函数直接跳过（`atomic_baseline.mbt` 中 `GlobalKey(_) => None` / `()`），连快照都没有；而 `_RealDictionary_` 变更事件只在全局计算写出自己的输出时构造（`scheduler.mbt`、`async_computations/handle.mbt`、`migration/recompute_executor.mbt` 三处，都在 `ComputationTarget::Global(key)` 分支）。`DictionaryDep` 按 `record_name` 与键名匹配事件，不看拥有者（`src/computations/deps_common.mbt` 约 1040 行），所以只要有事件，读者就会更新（正对照即此）；原子写不发这条事件。
  - 结果是原子写成了绕过单向数据流（`AGENTS.md` 核心契约第 5 条：Interaction → Event → Computation → Data）的旁路：基础事实变了，派生值没有跟着变。`mechanism` 取 `incremental-derivation`：增量计算漏触发，与全量重算结果不一致。
- 最近的现有测试（路径；没有则写「无」和应负责的 lane）：
  - `src/async_computations/v21_bt_hooks_and_atomic_baseline_test.mbt` 的 `run_atomic_baseline_suite` 与 `run_bt_with_savepoint_suite`：业务事务与处理器里的每次原子写之后，同一事务里都有对同一行的 `update_fact`；前者断言的是那条 `Update` 事件的 `old_record` 与 `changed_keys`。
  - `src/pg_retention_and_atomic_test.mbt` 的 `run_real_dict_interop_on_driver`：`Controller::atomic_increment` 写 `Item.version`，`Controller::atomic_compare_and_set` 写全局键 `global_seq`；schema 里唯一的计算是 `Item` 的 `Count`，没有计算读 `version` 或 `global_seq`。
  - 既有测试里唯一以无主键为 `DictionaryDep` 源的是 `src/migration/v2_modular_migration_contract_wbtest.mbt` 的 `taxRate`，测试从不写它，只断言迁移清单的静态通道 `dict:taxRate`（`evidence/cycle-3/h2-global-key-event-paths.txt` 第 6 节）。
  - 应负责的 lane：facade-e2e、pg。
- 逃逸证明（escape-proof 命令与结果）：最近的现有测试在基线上通过（`1ad923a` 的完整 `bash scripts/ci.sh` 退出码 0，产品代码与 `e225a67` 相同，`docs/write-surface-closure/evidence/d0/baseline/ci-summary.txt`）。结论是「green：测试跑了，但看不见」：上面两个业务事务与处理器的测试在每次原子写之后都补了一次对同一行的 `update_fact`，`Controller` 的测试写的列与全局键都没有下游读者。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：测试机制正常。缺的维度有两个：「原子写之后同一事务内没有对该行的 `Update`」，以及「被原子写的列或全局键有下游读者」。
- 要补的覆盖（层、推导方法、目标文件）：不补回归测试。修复是删除这四个方法（D-06），删除后没有可被测试引用的对象。
- 类别普查（修复后；B）：权威登记处是删除提交上八份非内部 `pkg.generated.mbti` 对 `atomic_` 的检索（`docs/write-surface-closure/evidence/cycle-5/05-atomic-symbol-census-and-mbti-diff.txt`）。`debt` 的跟踪去向按该任务价值判断 P-13 写评审账本的行号或该任务的里程碑，不开 issue。

  | 公开的原子写符号 | 删除提交上的状态 | 覆盖 |
  |---|---|---|
  | `Controller::atomic_increment`、`Controller::atomic_compare_and_set` | 已删除（检索为 0） | covered（本条，删除） |
  | `BusinessTransactionScope::atomic_increment`、`BusinessTransactionScope::atomic_compare_and_set` | 已删除（检索为 0） | covered（本条，删除） |
  | `ActionWriteContext::atomic_increment`、`ActionWriteContext::atomic_compare_and_set` | 保留（交互之内的写面） | debt → 评审账本 OOS-10（`docs/write-surface-closure/write-surface-closure-review.md` 第 31 行）；同样不产生事件，已复现，台账 `2026-12-20-action-context-atomic-writes-skip-downstream-propagation.md`（`open`，修复归写入模型内核改造第 2 项） |
  | `ComputationContext::atomic_increment_internal_state`、`ComputationContext::atomic_compare_and_set_internal_state` | 保留 | debt → 该任务 M-02 的人口归类（设计 D-04）。计算上下文写自己的内部状态键，不是交互之外的应用入口，同类与否由归类定 |
  | `ComputationContext::atomic_delta_owned` | 保留 | debt → 该任务 M-02 的人口归类（设计 D-04、D-11）。写属主声明的目标 |
  | `ERStorage::atomic_*`（`storage` 包 10 个） | 保留 | debt → 该任务 M-03（设计 D-03，存储写方法加闸） |

  `Controller` 与 `BusinessTransactionScope` 的公开方法里不再有原子写。
- red-first 证明（修复后；命令与结果）：删除型形态（该任务价值判断 P-13、任务特定说明第 5 条）。修复提交 `0a81e350d60005e616f703dc8d0610ac442e72b2` 删除这四个方法；`src/runtime/pkg.generated.mbti` 的差异是删除这四行（父提交 `b62855c` 上第 181、182、366、367 行），没有新增行，见 `docs/write-surface-closure/evidence/cycle-5/05-atomic-symbol-census-and-mbti-diff.txt`。基线上的复现是本文件「逐格结论」所列的探针与输出（`evidence/cycle-3/`）。在修复提交上，含 `Controller` 与 `BusinessTransactionScope` 格子的三份探针编译失败，错误只有对这四个方法的 12 处 `[4015]`，另有 9 处警告是包住这些调用的 `try` / `async fn` 因此不再抛错或挂起（`docs/write-surface-closure/evidence/cycle-5/07-holder-probes-on-deletion-tree.txt`）；这是删除型证明的预期形态，不是 `red [test-failure]`。受删除影响的既有测试的逐单元裁定见 `docs/write-surface-closure/test-changes.md`。
- 最小 schema 复现（下游报告时必填）：不适用。候选来自 issue #23 最后一条评论的读码推断，复现用的是本仓库的最小 schema：记录字段的格子是一个实体、一个 `Summation` 全局值、两个交互；全局键的格子是一个无主全局键、一个以它为 `DictionaryDep` 的 `RealDictionary` 计算、一个交互。
- 依赖缺陷（仅 C2）：不适用。

## 全局键格子的裁定经过

本步第一次交付时，全局键的格子停在「期望未定义」：原第 3 条要求正对照经一条会发事件的现成写路径进入，而内核没有对无主键发事件的非原子写者（`evidence/cycle-3/h2-global-key-event-paths.txt`、`h2-global-key-generic-write-probe.txt`、观察文件 `global_key_downstream_observation_test.mbt.txt`）。工作者据此提问。运行期复评 c2（评审账本，2026-12-21）裁定「继续」：预期由声明定义，正对照允许以内核自己的 `_RealDictionary_` 事件形态经公开管道注入，并在基线上做了方法实验（`evidence/cycle-3/review-c2/`）。上表的结论按改写后的第 3 条得出；方法实验不是本条的证据。
