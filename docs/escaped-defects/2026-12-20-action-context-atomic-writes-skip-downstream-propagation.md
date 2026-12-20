# Atomic writes inside an interaction handler change a fact column without driving the computations that read it

```escaped-defect
issue: #23
tier: full
mechanism: incremental-derivation
module: runtime
lanes: facade-e2e, pg
status: open
fix-commit: none
```

本条是写面关闭任务（`docs/write-surface-closure/`，下称「该任务」）的一条执行结论，对应候选 H-2「原子写不发变更事件」中持有者为 `ActionWriteContext`、目标为记录字段的 4 格：{`ActionWriteContext`} × {`atomic_increment`、`atomic_compare_and_set`} × {`AtomicTarget::RecordField` 指向一个没有声明拥有者、被下游计算读取的事实列} × {SQLite、PostgreSQL}。4 格都在基线上复现。

同一候选中目标为全局键的格子本条没有结论，见文末「未得出结论的格子」。持有者为 `Controller` 与 `BusinessTransactionScope` 的格子见 `2026-12-20-atomic-writes-outside-interactions-skip-downstream-propagation.md`：那些写面由该任务删除，本条的写面不删除，所以分开登记。

**处置：本条保持 `open`，该任务不修。**

- `ActionWriteContext` 是交互之内的写面。按该任务价值判断 P-14 第 (i) 条，它的写方法形态不在该任务改动。
- 按价值判断 P-9，该任务对这类格子只复现或证伪，修复归写入模型内核改造第 2 项。
- 登记去向按价值判断 P-13：该任务设计的范围外事项（评审账本 `out-of-scope`，由该任务最后一个里程碑汇总进 PR 描述），不开 issue。该任务设计 D-09 的 OOS-08 目前只写了 `ActionWriteContext` 原子写绕过守卫（H-1），本条尚未登记，见该任务本步的「工作者提案」。
- 修复时按缺陷协议交 `red [test-failure]` 转 `green` 的证明。下面的探针不引用该任务删除清单（D-06）中的任何符号，删除之后仍能编译，可以作为那时的红测试。放入 `src/` 之前，要去掉文件头注释里的任务名与候选编号（项目画像第 5 节第 5 条）。

## 逐格结论

下游计算是全局值 `nc_hits_total`，声明为 `NcItem.hits` 的 `Summation`。`hits` 没有任何声明写者。交互都是 `Public`。

| 格 | 结论 | 目标断言处的实际值 | 证据 |
|---|---|---|---|
| `ActionWriteContext` × `atomic_increment` × SQLite | 复现 | 处理器内被接受，返回 `Int(8)`；派发无错误，派发结果里 `NcItem` 事件 0 条；`hits` `3 → 8`；提交后 `nc_hits_total` 仍为 `Float(3)`，按存储行重算为 8 | `evidence/cycle-3/h2-native-action_context_atomic_write_downstream_probe_test.txt`、`h2-js-…` |
| `ActionWriteContext` × `atomic_increment` × PostgreSQL | 复现 | 同上 | 同上 |
| `ActionWriteContext` × `atomic_compare_and_set` × SQLite | 复现 | 被接受，返回 `true`；派发无错误，`NcItem` 事件 0 条；`hits` `3 → 7`；`nc_hits_total` 仍为 `Float(3)`，重算为 7 | 同上 |
| `ActionWriteContext` × `atomic_compare_and_set` × PostgreSQL | 复现 | 同上 | 同上 |

4 个失败都落在目标断言 `assert_eq(violations, [])` 上：SQLite 的格子在探针第 319 行，PostgreSQL 的格子在第 327 行。native 与 js 结果相同，两种方言结论相同。

每格的对照都在目标断言之前断言并通过：

- 正对照：同一 schema 上，交互 `SetHits` 的处理器以 `update_fact` 把同一行的 `hits` 设为 3，在它自己的派发里提交；派发结果里 `NcItem` 事件 1 条，`nc_hits_total` 从 `Float(0)` 变为 `Float(3)`，等于按存储行重算的和。目标断言与正对照用同一个谓词。
- 派发无错误；原子写被接受（自增返回新值，比较设置返回 `true`）；存储值确实改变。
- 原子写是该派发事务内对这一行的唯一写入，结论在提交之后读取。

判别对照与另一条共用：临时补丁让本条的 4 格全部通过、`nc_hits_total` 变为 8 或 7，同时未打补丁的格子仍失败（`evidence/cycle-3/h2-discrimination-temporary-patch.txt`）。补丁已撤销，未提交。

- 探针源码：`docs/write-surface-closure/evidence/cycle-3/action_context_atomic_write_downstream_probe_test.mbt.txt`。播种、正对照与被测写入都走交互派发，没有用交互之外的直写入口。
- 复跑：在产品代码与 `e225a67` 相同的检出上，从仓库根目录运行（`evidence/cycle-3/00-baseline-equivalence.txt`）。

  ```bash
  export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
  bash scripts/ensure-deps.sh
  cp docs/write-surface-closure/evidence/cycle-3/action_context_atomic_write_downstream_probe_test.mbt.txt src/action_context_atomic_write_downstream_probe_test.mbt
  NODE_PATH="$PWD/node_modules" moon test --target native ./src/action_context_atomic_write_downstream_probe_test.mbt   # 也可用 --target js
  rm src/action_context_atomic_write_downstream_probe_test.mbt
  ```

  预期结果：`Total tests: 4, passed: 0, failed: 4`，失败落在第 319 行（SQLite）与第 327 行（PostgreSQL）的目标断言上。

## Escaped defect

- 症状：交互处理器里，`ActionWriteContext` 对一个事实列做原子写，派发正常提交、存储值改变，但读取该列的计算没有更新，派发结果里也没有这一行的变更事件。
- 证据：见上表与 `evidence/cycle-3/`。
- 同族检索：与 `2026-12-20-atomic-writes-outside-interactions-skip-downstream-propagation.md` 同因，是同一缺陷在另一个持有者上的格子，因处置不同而分开登记。按 `mechanism: incremental-derivation` 另命中 `2026-12-20-audit-callback-writes-skip-propagation.md`（H-4）：规则相同（已提交的基础事实写入没有进入事件传播），代码路径不同（H-4 丢弃已收集的事件，本条从不构造事件）。
- 层：runtime。
- 根因（机制，而不是看得见的失败）：`ActionWriteContext::atomic_increment` / `atomic_compare_and_set`（`src/runtime/controller.mbt`）调用 `ERStorage::*_in_tx`，并记下写前快照（`src/runtime/atomic_baseline.mbt`）。快照只被 `merge_tx_baseline_snapshots_into_events` 用来改写此后同一行上已有的 `Update` 事件，自己不生成事件；同一上下文的 `update_fact` 把事件推入 `self.events`，原子写不推入任何事件。处理器里原子写之后没有对该行的 `Update` 时，这次变更不进入传播，依赖该列的计算不会被唤醒，派发结果也不报告它。`mechanism` 取 `incremental-derivation`：增量计算漏触发，与全量重算结果不一致。
- 最近的现有测试（路径；没有则写「无」和应负责的 lane）：
  - `src/async_computations/v21_bt_hooks_and_atomic_baseline_test.mbt` 的 `run_atomic_baseline_suite`：处理器里的每次原子写之后，同一事务里都有对同一行的 `update_fact`，断言的是那条 `Update` 事件。
  - `src/pg_full_stack_transactions_e2e_test.mbt`：处理器里原子递增 `Account.balance`，之后不更新该行；schema 里的计算只有两个 `LedgerOrder` 的 `Count`，没有计算读 `balance`（读它的是准入条件处理器 `has_sufficient_balance`）。
  - 应负责的 lane：facade-e2e、pg。
- 逃逸证明（escape-proof 命令与结果）：最近的现有测试在基线上通过（`1ad923a` 的完整 `bash scripts/ci.sh` 退出码 0，产品代码与 `e225a67` 相同，`docs/write-surface-closure/evidence/d0/baseline/ci-summary.txt`）。结论是「green：测试跑了，但看不见」。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：测试机制正常。缺的维度是「原子写之后同一事务内没有对该行的 `Update`」与「被原子写的列有下游读者」同时成立。
- 要补的覆盖（层、推导方法、目标文件）：修复时，把本条探针作为回归测试放入根包（facade-e2e、pg），覆盖两种操作 × 两种方言。修复归写入模型内核改造第 2 项。
- 类别普查（修复后；A / B）：待修复时做。需核对 `ActionWriteContext` 全部写方法是否都把变更送入传播，以及全局键目标（见下节）。

## 未得出结论的格子

同一候选中 `ActionWriteContext` × 两个操作 × {一个没有声明拥有者、被下游计算读取的全局键} × {SQLite、PostgreSQL} 的 4 格，本步没有给出复现或证伪的结论。原因与证据同另一条的同名一节：当前内核里没有一条会发事件的写路径能改变无主全局键，正对照建不起来（`evidence/cycle-3/h2-global-key-event-paths.txt`）。观察（不是结论）：处理器内两种原子写都被接受、键值改变，派发结果里没有 `_RealDictionary_` 事件，读取该键的下游镜像值不变（`evidence/cycle-3/h2-{native,js}-global_key_downstream_observation.txt`）。已向主 agent 提问。
