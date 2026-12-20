# Atomic writes inside an interaction handler overwrite declaration-owned columns and global keys

```escaped-defect
issue: #23
tier: full
mechanism: admission-policy
module: runtime
lanes: facade-e2e
status: open
fix-commit: none
```

本条是写面关闭任务（`docs/write-surface-closure/`，下称「该任务」）的一条执行结论，对应候选 H-1「`atomic_increment` / `atomic_compare_and_set` 不过 `DerivedFieldGuard`」中持有者为 `ActionWriteContext` 的 4 格：{`ActionWriteContext`} × {`atomic_increment`、`atomic_compare_and_set`} × {`AtomicTarget::RecordField` 指向声明拥有的列、`AtomicTarget::GlobalKey` 指向声明拥有的全局键}，SQLite。4 格都在基线上复现。

同一候选中持有者为 `Controller` 与 `BusinessTransactionScope` 的 8 格见 `2026-12-20-atomic-writes-outside-interactions-skip-derived-guard.md`。那 8 格所在的写面由该任务删除；本条的写面不删除，所以分开登记。

**处置：本条保持 `open`，该任务不修。**

- `ActionWriteContext` 是交互之内的写面。按该任务价值判断 P-14 第 (i) 条，它的写方法形态不在该任务改动。
- 按价值判断 P-9，该任务对这类格子只复现或证伪，修复归写入模型内核改造第 2 项。
- 登记去向按价值判断 P-13：该任务设计的范围外事项 OOS-08（评审账本 `out-of-scope`，由该任务最后一个里程碑汇总进 PR 描述），不开 issue。
- 修复时按缺陷协议交 `red [test-failure]` 转 `green` 的证明。下面的探针不引用该任务删除清单（D-06）中的任何符号，删除之后仍能编译，可以作为那时的红测试。放入 `src/` 之前，要去掉文件头注释里的任务名与候选编号（项目画像第 5 节第 5 条）。

## 逐格结论

「声明拥有」用了两种声明：记录字段是定时触发器 `ac_due` 的 `on_due_patches` 写的列 `AcItem.due_hits`；全局键是声明为 `AcItem` 行数 `Count` 的 `ac_item_count`。交互都是 `Public`，守卫走严格分支，没有共同拥有列的放行。

| 格 | 结论 | 目标断言处的实际值（存储值：写前 → 派发提交后） | 证据 |
|---|---|---|---|
| `ActionWriteContext` × `atomic_increment` × `RecordField` | 复现 | 处理器内调用被接受，返回 `Int(5)`；派发无错误；`Some(Int(0))` → `Some(Int(5))` | `evidence/cycle-2/h1-native-action_context_atomic_write_owned_target_probe_test.txt`、`h1-js-…` |
| `ActionWriteContext` × `atomic_compare_and_set` × `RecordField` | 复现 | 被接受，返回 `true`；派发无错误；`Some(Int(0))` → `Some(Int(7))` | 同上 |
| `ActionWriteContext` × `atomic_increment` × `GlobalKey` | 复现 | 被接受，返回 `Int(7)`；派发无错误；`Some(Int(2))` → `Some(Int(7))`，此时 `AcItem` 仍是 2 行 | 同上 |
| `ActionWriteContext` × `atomic_compare_and_set` × `GlobalKey` | 复现 | 被接受，返回 `true`；派发无错误；`Some(Int(2))` → `Some(Int(7))`，仍是 2 行 | 同上 |

每格的两条违约都出现：`atomic write on the owned target not rejected` 与 `stored value of the owned target changed`。4 个失败都落在目标断言 `assert_eq(violations, [])`（探针第 422 行），native 与 js 结果相同。

每格的对照都在目标断言之前断言并通过：

- 记录字段的格子：处理器里的 `update_fact` 写 `due_hits` 被拒，`forbidden (AcItem.due_hits)`。
- 全局键的格子：两行之后读到声明算出的 `Some(Int(2))`。
- 每一格：同一操作作用于无主的列 `free_hits` 或无主的键 `ac_free_counter` 时被接受，派发无错误，存储值改变。

判别对照与另一条共用：一个临时补丁在六个原子写方法开头加上归属检查，打上后本文件的 4 格探针全部通过，存储值不变；补丁已撤销，未提交（`evidence/cycle-2/h1-discrimination-temporary-patch.txt`）。

- 探针源码：`docs/write-surface-closure/evidence/cycle-2/action_context_atomic_write_owned_target_probe_test.mbt.txt`。播种与对照都走交互派发，没有用交互之外的直写入口。
- 复跑：在产品代码与 `e225a67` 相同的检出上，从仓库根目录运行，见 `evidence/cycle-2/00-baseline-equivalence.txt`。只用 SQLite 内存库。

  ```bash
  export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
  bash scripts/ensure-deps.sh
  cp docs/write-surface-closure/evidence/cycle-2/action_context_atomic_write_owned_target_probe_test.mbt.txt src/action_context_atomic_write_owned_target_probe_test.mbt
  NODE_PATH="$PWD/node_modules" moon test --target native ./src/action_context_atomic_write_owned_target_probe_test.mbt   # 也可用 --target js
  rm src/action_context_atomic_write_owned_target_probe_test.mbt
  ```

  预期结果：`Total tests: 4, passed: 0, failed: 4`，四个失败都落在第 422 行的目标断言上。

## Escaped defect

- 症状：交互处理器里，`ActionWriteContext` 的原子写可以改写由声明拥有的值，派发正常提交。
  - 定时触发器补丁写的列：同一处理器上下文的 `update_fact` 写它会被拒，原子写却被接受。
  - `Count` 声明拥有的全局键：被改成与行数不符的值（2 行、计数 7）。
- 证据：见上表与 `evidence/cycle-2/`。
- 同族检索：与 `2026-12-20-atomic-writes-outside-interactions-skip-derived-guard.md` 同因，是同一缺陷在另一个持有者上的格子，因处置不同而分开登记。按 `mechanism: admission-policy` 另命中 `2026-12-20-dedicated-event-entity-erasure.md` 与 `2026-12-20-event-folded-pii-erasure.md`，它们是主体擦除漏掉一类记录，不是同因复发；同一机制再次出现，按 P-13 在该任务的 PR 描述中点出。
- 层：runtime。
- 根因（机制，而不是看得见的失败）：有两层，与另一条相同。
  - **记录字段：守卫存在，原子写路径没有调用它。** `ActionWriteContext::atomic_increment` / `atomic_compare_and_set`（`src/runtime/controller.mbt`）读基线快照后直接调 `ERStorage::*_in_tx`。同一上下文的 `create_fact`、`update_fact` 调用 `check_action_create` / `check_action_update`，原子写不调用任何检查。
  - **全局键：`DerivedFieldGuard` 没有全局键的归属表**（只有 `derived_entities`、`derived_relations`、`derived_fields`、`co_owned_guard_cols`）。

  结果是声明拥有的值能被处理器改写，绕过单向数据流（`AGENTS.md` 核心契约第 5 条）。`mechanism` 取 `admission-policy`，理由同另一条。
- 最近的现有测试（路径；没有则写「无」和应负责的 lane）：
  - `src/async_computations/v21_bt_hooks_and_atomic_baseline_test.mbt` 在处理器里用 `ActionWriteContext` 的原子写写 `fence`、`balance` 等无声明写者的列；
  - `src/pg_full_stack_transactions_e2e_test.mbt` 在处理器里原子递增一个记录字段。

  两者都不以声明拥有的目标为对象：`compute_derived_fields_cache`（`src/core/schema.mbt`）对定时触发器只登记 `on_due_patches` 写的属性（前一个测试里是 `expired`），不登记 `fence_property`；两个测试里的 `balance` 都没有声明写者。应负责的 lane：facade-e2e。
- 逃逸证明（escape-proof 命令与结果）：最近的现有测试在基线上通过（`1ad923a` 的完整 `bash scripts/ci.sh` 退出码 0，产品代码与 `e225a67` 相同，`docs/write-surface-closure/evidence/d0/baseline/ci-summary.txt`）。结论是「green：测试跑了，但看不见」。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：测试机制正常。缺的是「原子写的目标由声明拥有」这一维度。
- 要补的覆盖（层、推导方法、目标文件）：修复时，把本条探针作为回归测试放入根包（facade-e2e），覆盖两种操作 × 两种目标。修复归写入模型内核改造第 2 项。
- 类别普查（修复后；A / B）：待修复时做。需核对 `ActionWriteContext` 全部写方法与守卫的对应关系，以及全局键归属在守卫中的表达。
- red-first 证明（修复后；命令与结果）：待修复时做。本条探针在基线上为 `red [test-failure]`（见上），修复后应为 `green`。
- 最小 schema 复现（下游报告时必填）：不适用。复现用的是本仓库的最小 schema：一个实体、一个定时触发器、两个全局值、三个交互。
- 依赖缺陷（仅 C2）：不适用。

## 未探测的观察量

- 本条只用了两种「声明拥有」：定时触发器补丁写的列，以及 `Count` 声明的全局键。状态机拥有的列、派生实体上的列、外部过程拥有的列没有探测。
- `Protected` 交互下守卫对外部过程共同拥有列的放行与原子写的关系，也没有探测。
- 原子写是否发变更事件属于候选 H-2，由该任务 M-01 第 3 步探测。
