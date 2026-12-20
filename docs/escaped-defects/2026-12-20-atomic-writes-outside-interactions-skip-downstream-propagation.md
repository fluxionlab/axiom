# Atomic writes on `Controller` and `BusinessTransactionScope` change a fact column without driving the computations that read it

```escaped-defect
issue: #23
tier: full
mechanism: incremental-derivation
module: runtime
lanes: facade-e2e, pg
status: open
fix-commit: none
```

本条是写面关闭任务（`docs/write-surface-closure/`，下称「该任务」）的一条执行结论，对应候选 H-2「原子写不发变更事件」中持有者为 `Controller` 与 `BusinessTransactionScope`、目标为记录字段的 8 格：{`Controller`、`BusinessTransactionScope`} × {`atomic_increment`、`atomic_compare_and_set`} × {`AtomicTarget::RecordField` 指向一个没有声明拥有者、被下游计算读取的事实列} × {SQLite、PostgreSQL}。8 格都在基线上复现。

同一候选中目标为全局键的格子本条没有结论，见文末「未得出结论的格子」。持有者为 `ActionWriteContext` 的格子见 `2026-12-20-action-context-atomic-writes-skip-downstream-propagation.md`，处置不同，分开登记。

所在写面要删除，修复的形态就是删除这四个方法（`Controller::atomic_increment`、`Controller::atomic_compare_and_set`、`BusinessTransactionScope::atomic_increment`、`BusinessTransactionScope::atomic_compare_and_set`）。依据是该任务设计的决定 D-06，它来自价值判断 P-2、P-3。按该任务价值判断 P-13 与任务特定说明第 5 条，证明采用删除型形态：

- 基线上复现该行为的测试及其输出，存在 `evidence/`，不进入 `src/`；
- 加上这四个符号从 `src/runtime/pkg.generated.mbti` 消失的差异。

原因是修复之后被测的方法不再存在，回归测试无法引用它。删除由该任务里程碑 M-01 第 4 步交付（与 `2026-12-20-atomic-writes-outside-interactions-skip-derived-guard.md` 同一个删除提交），届时把 `status` 改为 `closed`、`fix-commit` 填删除提交，并补上 `.mbti` 差异的位置。在此之前本条保持 `open`；按 P-13，跟踪去向是该任务的设计与评审账本，不开 issue。

## 逐格结论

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

## Escaped defect

- 症状：交互之外，用 `Controller` 或业务事务作用域对一个事实列做原子写，存储值改变、调用成功，但读取该列的计算没有更新；提交后声明的派生值与按存储行重算的值不一致（3 对 8、3 对 7）。
- 证据：见上表与 `evidence/cycle-3/`。
- 同族检索：`grep -l 'mechanism: incremental-derivation' docs/escaped-defects/*.md` 命中 `2026-12-20-audit-callback-writes-skip-propagation.md`（H-4）。两条失效的规则相同：一次已提交的基础事实写入没有进入事件传播。代码路径不同：H-4 是收集了事件却丢弃；本条是原子写路径从不构造事件。不是同一处代码的复发。另检索 `atomic`，命中的两条（H-1 的两条）是归属检查，与事件无关。
- 层：runtime。
- 根因（机制，而不是看得见的失败）：
  - `Controller::atomic_increment` / `atomic_compare_and_set`（`src/runtime/controller.mbt`）直接转给 `ERStorage::atomic_increment` / `atomic_compare_and_set` 的非事务形式。它们不开框架事务、不收集事件、不调用调度器的传播。
  - `BusinessTransactionScope` 的两个同名方法（`src/runtime/business_transaction.mbt`）调用 `ERStorage::*_in_tx`，并经 `pre_read_tx_baseline_if_needed` / `record_tx_baseline_after_atomic`（`src/runtime/atomic_baseline.mbt`）记下一份写前快照。这份快照只被 `merge_tx_baseline_snapshots_into_events` 读取：它只改写此后同一行上已有的 `Update` 事件（替换 `old_record`、合并 `changed_keys`），自己不生成事件。业务事务提交时（`run_in_business_transaction` 末尾）快照被清空，也不生成事件。所以原子写之后同一事务里没有对该行的 `Update` 时，这次变更不产生任何事件，依赖该列的计算不会被唤醒。
  - 结果是原子写成了绕过单向数据流（`AGENTS.md` 核心契约第 5 条：Interaction → Event → Computation → Data）的旁路：基础事实变了，派生值没有跟着变。`mechanism` 取 `incremental-derivation`：增量计算漏触发，与全量重算结果不一致。
- 最近的现有测试（路径；没有则写「无」和应负责的 lane）：
  - `src/async_computations/v21_bt_hooks_and_atomic_baseline_test.mbt` 的 `run_atomic_baseline_suite` 与 `run_bt_with_savepoint_suite`：业务事务与处理器里的每次原子写之后，同一事务里都有对同一行的 `update_fact`；前者断言的是那条 `Update` 事件的 `old_record` 与 `changed_keys`。
  - `src/pg_retention_and_atomic_test.mbt` 的 `run_real_dict_interop_on_driver`：`Controller::atomic_increment` 写 `Item.version`，schema 里唯一的计算是 `Item` 的 `Count`，没有计算读 `version`。
  - 应负责的 lane：facade-e2e、pg。
- 逃逸证明（escape-proof 命令与结果）：最近的现有测试在基线上通过（`1ad923a` 的完整 `bash scripts/ci.sh` 退出码 0，产品代码与 `e225a67` 相同，`docs/write-surface-closure/evidence/d0/baseline/ci-summary.txt`）。结论是「green：测试跑了，但看不见」：上面两个业务事务与处理器的测试在每次原子写之后都补了一次对同一行的 `update_fact`，`Controller` 的测试写的列没有下游读者。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：测试机制正常。缺的维度有两个：「原子写之后同一事务内没有对该行的 `Update`」，以及「被原子写的列有下游读者」。
- 要补的覆盖（层、推导方法、目标文件）：不补回归测试。修复是删除这四个方法（D-06），删除后没有可被测试引用的对象。
- 类别普查（修复后；A / B）：待 M-01 第 4 步。届时核对 `Controller` 与 `BusinessTransactionScope` 的公开方法里不再有原子写；同类「持有者上的原子写不产生事件」的其它持有者已知为 `ActionWriteContext`，见另一条。
- red-first 证明（修复后；命令与结果）：不适用。证明形态是删除型：本文件「逐格结论」的基线输出，加删除提交上 `src/runtime/pkg.generated.mbti` 的差异，待 M-01 第 4 步填入。
- 最小 schema 复现（下游报告时必填）：不适用。候选来自 issue #23 最后一条评论的读码推断，复现用的是本仓库的最小 schema：一个实体、一个 `Summation` 全局值、两个交互。
- 依赖缺陷（仅 C2）：不适用。

## 未得出结论的格子

同一候选中目标为全局键的 8 格：{`Controller`、`BusinessTransactionScope`} × 两个操作 × {一个没有声明拥有者、被下游计算读取的全局键} × {SQLite、PostgreSQL}。本步没有给出复现或证伪的结论，原因如下。

- 该格要求的正对照是：同一个下游计算会因同一个无主全局键的变化而更新，且变化经一条会发事件的写路径进入。这样的写路径在当前内核里不存在。
  - 构造 `_RealDictionary_` 变更事件的位置只有三处：`src/runtime/scheduler.mbt`、`src/async_computations/handle.mbt`、`src/migration/recompute_executor.mbt`。三处都在目标为 `ComputationTarget::Global(key)` 的分支里，即该键由一条计算拥有。
  - 交互一侧的持有者里，写全局键的公开方法只有被测的原子写。
  - `DictionaryDep` 只被 `record_name == "_RealDictionary_"`、`record_id == 键名` 的事件触发。
  - `Schema::compile` 只检查被依赖的字典存在，所以「无主键 + 下游读取」的 schema 是合法的。
  - 既有测试里没有一个改变无主键并期待其 `DictionaryDep` 读者更新；处理器用 `create_fact` / `update_fact` 写 `_RealDictionary_` 被拒（`UnknownEntity`）。
  - 原始输出：`evidence/cycle-3/h2-global-key-event-paths.txt`（第 6、7 节为后两点）、`h2-global-key-generic-write-probe.txt`。
- 观察（不是结论）：在这样一个合法的 schema 上，三个持有者的两种原子写都被接受、键值改变；读取该键的下游镜像值不变；处理器内的派发结果里没有 `_RealDictionary_` 事件。同一 schema 上，读取一个由 `Count` 拥有的键的镜像会随插入而更新，说明依赖机制本身生效（`evidence/cycle-3/global_key_downstream_observation_test.mbt.txt`、`h2-{native,js}-global_key_downstream_observation.txt`）。
- 按验收记录「下一步要达成的结果」第 3 条，这些格子不记为复现或证伪，已向主 agent 提问，见 `retro.md` 本步记录与验收记录「工作者提案」。
