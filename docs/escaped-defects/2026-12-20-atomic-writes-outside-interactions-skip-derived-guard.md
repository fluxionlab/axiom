# Atomic writes on `Controller` and `BusinessTransactionScope` overwrite declaration-owned columns and global keys

```escaped-defect
issue: #23
tier: full
mechanism: admission-policy
module: runtime
lanes: facade-e2e
status: closed
fix-commit: 0a81e350d60005e616f703dc8d0610ac442e72b2
```

本条是写面关闭任务（`docs/write-surface-closure/`，下称「该任务」）的一条执行结论，对应候选 H-1「`atomic_increment` / `atomic_compare_and_set` 不过 `DerivedFieldGuard`」中持有者为 `Controller` 与 `BusinessTransactionScope` 的 8 格：{`Controller`、`BusinessTransactionScope`} × {`atomic_increment`、`atomic_compare_and_set`} × {`AtomicTarget::RecordField` 指向声明拥有的列、`AtomicTarget::GlobalKey` 指向声明拥有的全局键}，SQLite。8 格都在基线上复现。同一候选中持有者为 `ActionWriteContext` 的 4 格见 `2026-12-20-action-context-atomic-writes-skip-derived-guard.md`，处置不同，分开登记。

所在写面要删除，修复的形态就是删除这四个方法（`Controller::atomic_increment`、`Controller::atomic_compare_and_set`、`BusinessTransactionScope::atomic_increment`、`BusinessTransactionScope::atomic_compare_and_set`）。依据是该任务设计的决定 D-06（交互之外的直写入口删除清单），它来自价值判断 P-2、P-3。按该任务价值判断 P-13 与任务特定说明第 5 条，证明采用删除型形态：

- 基线上复现该行为的测试及其输出，存在 `evidence/`，不进入 `src/`；
- 加上这四个符号从 `src/runtime/pkg.generated.mbti` 消失的差异。

原因是修复之后被测的方法不再存在，回归测试无法引用它；`scripts/escape-proof.sh` 对引用已删除符号的测试只能给出 `red [compile-failure]`，那不构成证明。删除由该任务里程碑 M-01 第 4 步交付，删除提交是 `0a81e35`；本条随之 `closed`，`.mbti` 差异的位置见下文「red-first 证明」。按 P-13，跟踪去向是该任务的设计与评审账本，不开 issue。

## 逐格结论

「声明拥有」用了两种声明：记录字段是定时触发器 `oa_due` 的 `on_due_patches` 写的列 `OaItem.due_hits`；全局键是声明为 `OaItem` 行数 `Count` 的 `oa_item_count`。

| 格 | 结论 | 目标断言处的实际值（存储值：写前 → 提交后） | 证据 |
|---|---|---|---|
| `Controller` × `atomic_increment` × `RecordField` | 复现 | 调用被接受，返回 `Int(5)`；`Some(Int(0))` → `Some(Int(5))` | `evidence/cycle-2/h1-native-atomic_write_owned_target_holder_probe_test.txt`、`h1-js-…` |
| `Controller` × `atomic_compare_and_set` × `RecordField` | 复现 | 被接受，返回 `true`；`Some(Int(0))` → `Some(Int(7))` | 同上 |
| `Controller` × `atomic_increment` × `GlobalKey` | 复现 | 被接受，返回 `Int(7)`；`Some(Int(2))` → `Some(Int(7))`，此时 `OaItem` 仍是 2 行 | 同上 |
| `Controller` × `atomic_compare_and_set` × `GlobalKey` | 复现 | 被接受，返回 `true`；`Some(Int(2))` → `Some(Int(7))`，仍是 2 行 | 同上 |
| `BusinessTransactionScope` × `atomic_increment` × `RecordField` | 复现 | 被接受、事务提交，返回 `Int(5)`；`Some(Int(0))` → `Some(Int(5))` | 同上 |
| `BusinessTransactionScope` × `atomic_compare_and_set` × `RecordField` | 复现 | 被接受、事务提交，返回 `true`；`Some(Int(0))` → `Some(Int(7))` | 同上 |
| `BusinessTransactionScope` × `atomic_increment` × `GlobalKey` | 复现 | 被接受、事务提交，返回 `Int(7)`；`Some(Int(2))` → `Some(Int(7))`，仍是 2 行 | 同上 |
| `BusinessTransactionScope` × `atomic_compare_and_set` × `GlobalKey` | 复现 | 被接受、事务提交，返回 `true`；`Some(Int(2))` → `Some(Int(7))`，仍是 2 行 | 同上 |

每格的两条违约都出现：`atomic write on the owned target not rejected` 与 `stored value of the owned target changed`。8 个失败都落在目标断言 `assert_eq(violations, [])`（探针第 415 行），native 与 js 结果相同。

每格的对照都在目标断言之前断言并通过，所以失败不是夹具错误：

- 记录字段的格子：同一持有者的 `update_fact` 写 `due_hits` 被拒，`forbidden (OaItem.due_hits)`。这说明守卫认得这条声明，且对该持有者的普通写生效。
- 全局键的格子：两行之后读到声明算出的 `Some(Int(2))`。
- 每一格：同一持有者、同一操作作用于无主的列 `free_hits` 或无主的键 `oa_free_counter` 时被接受，存储值改变（`Some(Int(0))` → `Some(Int(5))` 或 `Some(Int(7))`；`None` → `Some(Int(5))` 或 `Some(Int(7))`）。这说明调用形式合法，比较设置所用的 `expected` 也能成功。

判别对照：一个临时补丁在六个原子写方法开头加上归属检查，打上后 12 格探针全部通过，存储值不变；补丁已撤销，未提交（`evidence/cycle-2/h1-discrimination-temporary-patch.txt`，含补丁差异与输出）。

- 探针源码：`docs/write-surface-closure/evidence/cycle-2/atomic_write_owned_target_holder_probe_test.mbt.txt`。
- 复跑：在产品代码与 `e225a67` 相同的检出上，从仓库根目录运行。本分支在该任务 M-01 第 4 步（首次改动产品代码）之前的提交都满足这一条，见 `evidence/cycle-2/00-baseline-equivalence.txt`；也可以直接用 `e225a67` 的检出，从本分支拷入探针文件。只用 SQLite 内存库，js 需要 `node_modules`。

  ```bash
  export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
  bash scripts/ensure-deps.sh
  cp docs/write-surface-closure/evidence/cycle-2/atomic_write_owned_target_holder_probe_test.mbt.txt src/atomic_write_owned_target_holder_probe_test.mbt
  NODE_PATH="$PWD/node_modules" moon test --target native ./src/atomic_write_owned_target_holder_probe_test.mbt   # 也可用 --target js
  rm src/atomic_write_owned_target_holder_probe_test.mbt
  ```

  预期结果：`Total tests: 8, passed: 0, failed: 8`，八个失败都落在第 415 行的目标断言上，每行输出带 `[持有者, 操作, 目标, SQLite]` 标签。

## Escaped defect

- 症状：交互之外，用 `Controller` 或业务事务作用域的原子写，可以改写由声明拥有的值。
  - 定时触发器补丁写的列：同一持有者的 `update_fact` 写它会被拒，原子写却被接受。
  - `Count` 声明拥有的全局键：被改成与行数不符的值（2 行、计数 7）。
- 证据：见上表与 `evidence/cycle-2/`。
- 同族检索：`grep -l 'mechanism: admission-policy' docs/escaped-defects/*.md` 命中两条更早的条目：`2026-12-20-dedicated-event-entity-erasure.md` 与 `2026-12-20-event-folded-pii-erasure.md`。它们是主体擦除漏掉一类记录；本条是写路径缺少写入前的归属检查。机制标签相同，失效的规则与因果不同，不是同因复发。同一机制再次出现，按 P-13 在该任务的 PR 描述中点出。另检索 `DerivedFieldGuard`，命中的条目都与原子写无关，没有更早的同类条目。
- 层：runtime。
- 根因（机制，而不是看得见的失败）：有两层，分开写。
  - **记录字段：守卫存在，原子写路径没有调用它。**
    - `Controller::atomic_increment` / `atomic_compare_and_set`（`src/runtime/controller.mbt`）直接转给 `ERStorage::atomic_increment` / `atomic_compare_and_set`。
    - `BusinessTransactionScope` 的两个同名方法（`src/runtime/business_transaction.mbt`）在 `assert_usable` 之后读基线快照，再调 `ERStorage::*_in_tx`。
    - 两处都没有调用 `DerivedFieldGuard` 的任何检查。同一持有者的 `create_fact` / `update_fact` 调用 `check_write`，所以普通写被拒、原子写放行。`DerivedFieldGuard` 的检查方法收的是实体名或关系名，写检查另带字段映射或属性映射；没有一个接收 `AtomicTarget`。
  - **全局键：守卫里没有全局键的归属表。** `DerivedFieldGuard` 只有四张表：`derived_entities`、`derived_relations`、`derived_fields`、`co_owned_guard_cols`（`src/runtime/protocol.mbt`）。由声明拥有的全局键（`RealDictionary.computation`，或目标为 `BindingTarget::Global` 的计算绑定）没有登记处，任何持有者都无从检查。存储层对 `_RealDictionary_` 的原子写也不读 schema。运行时里对全局键做属主检查的是计算上下文的私有函数 `require_global_owner`（`src/runtime/protocol.mbt`），检索它只有 `ComputationContext::set_owned_global_value` 一处调用，只在计算上下文里可用。

  两层合起来，原子写成了绕过单向数据流（`AGENTS.md` 核心契约第 5 条：Interaction → Event → Computation → Data）的旁路：一个值由声明拥有，却能被声明之外的调用者改写。`mechanism` 取 `admission-policy`：缺的是写入前的 fail-closed 归属检查。数值偏差是它的后果，不是增量导数本身的错误。
- 最近的现有测试（路径；没有则写「无」和应负责的 lane）：`src/pg_retention_and_atomic_test.mbt` 的 `run_real_dict_interop_on_driver`。它用 `Controller::atomic_compare_and_set` 写全局键 `global_seq`（没有声明），用 `Controller::atomic_increment` 写 `Item.version`（没有声明写者）。同一 schema 里有声明拥有的 `item_count`，但测试从不对它做原子写。业务事务一侧：`src/async_computations/v21_bt_hooks_and_atomic_baseline_test.mbt` 用 `BusinessTransactionScope` 的原子写写 `fence`、`balance` 一类无声明写者的列，断言的是基线快照。应负责的 lane：facade-e2e。
  - 「无声明写者」的依据：`compute_derived_fields_cache`（`src/core/schema.mbt`）对定时触发器只登记 `on_due_patches` 写的属性，不登记 `fence_property`。上面两个测试里的触发器补丁写的是 `expired`，`fence` 只是触发器的 `fence_property`，`balance` 没有任何声明写它。
- 逃逸证明（escape-proof 命令与结果）：最近的现有测试在基线上通过。`1ad923a` 的完整 `bash scripts/ci.sh` 退出码 0（wasm-gc 82、native 839、js 806），`1ad923a` 与 `e225a67` 的产品代码相同（`docs/write-surface-closure/evidence/d0/baseline/ci-summary.txt`）。结论是「green：测试跑了，但看不见」：现有测试的原子写目标都没有声明拥有者。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：测试机制正常，断言的是写入的值。缺的是「原子写的目标由声明拥有」这一维度。
- 要补的覆盖（层、推导方法、目标文件）：不补回归测试。修复是删除这四个方法（D-06），删除后没有可被测试引用的对象。
- 类别普查（修复后；B）：权威登记处是删除提交上八份非内部 `pkg.generated.mbti` 对 `atomic_` 的检索（`docs/write-surface-closure/evidence/cycle-5/05-atomic-symbol-census-and-mbti-diff.txt`）。`debt` 的跟踪去向按该任务价值判断 P-13 写评审账本的行号或该任务的里程碑，不开 issue。

  | 公开的原子写符号 | 删除提交上的状态 | 覆盖 |
  |---|---|---|
  | `Controller::atomic_increment`、`Controller::atomic_compare_and_set` | 已删除（检索为 0） | covered（本条，删除） |
  | `BusinessTransactionScope::atomic_increment`、`BusinessTransactionScope::atomic_compare_and_set` | 已删除（检索为 0） | covered（本条，删除） |
  | `ActionWriteContext::atomic_increment`、`ActionWriteContext::atomic_compare_and_set` | 保留（交互之内的写面） | debt → 评审账本 OOS-08（`docs/write-surface-closure/write-surface-closure-review.md` 第 21 行）；同样绕过守卫，已复现，台账 `2026-12-20-action-context-atomic-writes-skip-derived-guard.md`（`open`，修复归写入模型内核改造第 2 项） |
  | `ComputationContext::atomic_increment_internal_state`、`ComputationContext::atomic_compare_and_set_internal_state` | 保留 | debt → 该任务 M-02 的人口归类（设计 D-04）。计算上下文写自己的内部状态键，不是交互之外的应用入口，同类与否由归类定 |
  | `ComputationContext::atomic_delta_owned` | 保留 | debt → 该任务 M-02 的人口归类（设计 D-04、D-11）。写属主声明的目标 |
  | `ERStorage::atomic_*`（`storage` 包 10 个） | 保留 | debt → 该任务 M-03（设计 D-03，存储写方法加闸） |

  `Controller` 与 `BusinessTransactionScope` 的公开方法里不再有原子写。
- red-first 证明（修复后；命令与结果）：删除型形态（该任务价值判断 P-13、任务特定说明第 5 条）。修复提交 `0a81e350d60005e616f703dc8d0610ac442e72b2` 删除这四个方法；`src/runtime/pkg.generated.mbti` 的差异是删除这四行（父提交 `b62855c` 上第 181、182、366、367 行），没有新增行，见 `docs/write-surface-closure/evidence/cycle-5/05-atomic-symbol-census-and-mbti-diff.txt`。基线上的复现是本文件「逐格结论」所列的探针与输出（`evidence/cycle-2/`）。在修复提交上，含 `Controller` 与 `BusinessTransactionScope` 格子的三份探针编译失败，错误只有对这四个方法的 12 处 `[4015]`，另有 9 处警告是包住这些调用的 `try` / `async fn` 因此不再抛错或挂起（`docs/write-surface-closure/evidence/cycle-5/07-holder-probes-on-deletion-tree.txt`）；这是删除型证明的预期形态，不是 `red [test-failure]`。受删除影响的既有测试的逐单元裁定见 `docs/write-surface-closure/test-changes.md`。
- 最小 schema 复现（下游报告时必填）：不适用。候选来自 issue #23 最后一条评论的读码推断，复现用的是本仓库的最小 schema：一个实体、一个定时触发器、两个全局值、一个播种交互。
- 依赖缺陷（仅 C2）：不适用。

## 未探测的观察量

- 本条只用了两种「声明拥有」：定时触发器补丁写的列，以及 `Count` 声明的全局键。状态机拥有的列、派生实体上的列、外部过程拥有的列没有探测。契约 2 的人口固定为这 8 格，写面删除之后这一问题不再存在。
- 原子写是否发变更事件属于候选 H-2，由该任务 M-01 第 3 步探测。
