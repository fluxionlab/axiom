# 验收记录

本文件每圈由验收者覆盖写入，保留下面四个常设段落，末尾是工作者提案段。本版由第 2 圈验收者写入（2026-12-20，M-01 第 2 步，结论 `接受`）。

## 未闭合缺陷

本步没有实现缺陷，也没有验证缺口。本步不改 `src/`，交付物是 H-1 的 12 格探针的执行结论与两条台账。验收者在干净克隆上复跑，结论与工作者一致。

到本圈为止，M-01 复现了四处基线缺陷。它们是任务要求处置的对象，不是本步的实现缺陷。处置已排进后续步骤与里程碑，不是本步的完成条件：

| 台账 | 格 | 结论 | 处置与所在步骤 |
|---|---|---|---|
| `docs/escaped-defects/2026-12-20-business-transaction-dispatch-isolation.md`（`open`） | H-3 × {SQLite、PostgreSQL} | 复现（第 1 圈） | 写面保留（D-06）。按 P-7 (a) 及其运行期补充结论修复，交 `red [test-failure]` 转 `green` 的证明；在 M-06 第 7 步 |
| `docs/escaped-defects/2026-12-20-audit-callback-writes-skip-propagation.md`（`open`） | H-4 × {`create_fact`、`create_facts_batch`} × {SQLite、PostgreSQL} | 复现（第 1 圈） | 写面删除（D-06），采用删除型证明；在 M-06 第 2–3 步 |
| `docs/escaped-defects/2026-12-20-atomic-writes-outside-interactions-skip-derived-guard.md`（`open`） | H-1 × {`Controller`、`BusinessTransactionScope`} × {`atomic_increment`、`atomic_compare_and_set`} × {`RecordField`、`GlobalKey`}，8 格 | 复现（本圈） | 写面删除（D-06），采用删除型证明。在 M-01 第 4 步：`status` 改 `closed`，`fix-commit` 填删除提交，补 `src/runtime/pkg.generated.mbti` 的差异位置 |
| `docs/escaped-defects/2026-12-20-action-context-atomic-writes-skip-derived-guard.md`（`open`） | H-1 × {`ActionWriteContext`} × 两个操作 × 两种目标，4 格 | 复现（本圈） | 本任务不修。按 P-9 保持 `open`，修复归第 2 项；登记去向为 OOS-08（P-13） |

**已核验并锁定保留的条目**（后续步骤只在修复或删除落地时原地更新 `status`、`fix-commit` 及标为待办的字段，不改写下列已锁定的结论）：

- 第 1 圈锁定的条目不变：
  - H-3 与 H-4 的 6 格结论；
  - `evidence/cycle-1/` 下的两份探针源码与基线输出；
  - 两条台账的元数据块与「逐格结论」节。
- 本圈新增锁定：
  - H-1 的 12 格结论；
  - `evidence/cycle-2/` 下的两份探针源码、四份基线输出与判别补丁记录；
  - 本圈两条台账的元数据块、「逐格结论」节，以及「Escaped defect」节的根因与逃逸证明。

**不阻塞的记录：**

1. **P-7 的口径已有回答。** 第 1 圈记录为「待负责人回答」，现已过时。负责人已在任务文件 P-7 的运行期补充结论中定下：比较对象是 `Controller::dispatch` 对该交互实际会采用的隔离级，含写处理器带来的提升。H-3 探针里 `RecordNoteAndLedger` 这一情形在 M-06 第 7 步留在目标断言内。
2. **全局键格子的目标断言比契约窄。**
   - 两份探针把「被拒绝」判定为错误变体必须是 `DerivedFieldWriteForbidden`。但 `DerivedFieldGuard` 没有全局键的归属表，这一点 H-1 台账的根因节已写明。
   - 将来对全局键的正确修复可能报另一个类型化错误，届时这 4 个格子的探针会误判为未拒绝。
   - 本圈的观察值是「被接受且存储值改变」，与变体无关，所以不影响任何结论。
   - `ActionWriteContext` 那条台账写明其探针将来要作为第 2 项的红测试。到那时应把这一判定放宽为「任一类型化拒绝」。这里只记录，不退回。
3. **删除型台账的 `lanes: facade-e2e`。** 该条目按删除型证明不新增回归覆盖，与第 1 圈对 H-4 台账的记录同类。不改。

## 根因与范围

- **基线等价。** 验收者的干净克隆取自 `d63a653`。`git diff --stat e225a67 HEAD -- src scripts moon.mod` 为空，即产品代码与基线相同。工作者在工作树上运行这一偏离，因此不影响结论。
- **复跑。** 两份探针按台账的复跑命令拷入 `src/`，各在 native 与 js 上运行一次，共 4 次。
  - `moon check --deny-warn --target native` 退出码 0。
  - 4 次测试的退出码都是 2：8 格文件 8/8 失败，4 格文件 4/4 失败。失败分别落在目标断言行 415 与 422。
  - 每格的两条对照都在目标断言之前通过：
    - 记录字段格：`update_fact` 被拒，`forbidden (OaItem.due_hits)` / `forbidden (AcItem.due_hits)`；全局键格：读到 `Some(Int(2))`。
    - 同一调用作用于无主目标时被接受，存储值改变。
  - 观察值与工作者的输出逐行一致，native 与 js 相同。
  - 输出在 `evidence/cycle-2/acceptance/rerun-*.txt`。
- **判别力与逐格独立。** 工作者的临时补丁在六个方法上全部加检查，只覆盖「全部拒绝」这一分支。验收者另做了一个部分补丁（未提交，已撤销），四个分支各对应一个预测：
  - `Controller::atomic_increment` 在存储写之后才检查。预测：报错被拒，但值已改变。
  - `Controller::atomic_compare_and_set` 在写之前检查记录字段与全局键。预测：两格通过。
  - `BusinessTransactionScope` 的两个方法只检查记录字段。预测：记录字段两格通过，全局键两格失败。
  - `ActionWriteContext` 不打补丁。预测：四格全部失败。

  结果与预测逐格相同：8 格文件 4 通过、4 失败，4 格文件 4/4 失败。其中 `Controller::atomic_increment` 的两格只报出「stored value … changed」这一条违约。这说明目标断言的两半各自独立生效，一格的结论也不受他格影响（`evidence/cycle-2/acceptance/discrimination-partial-patch.txt`，含补丁差异与输出）。
- **根因核对。** 验收者读码，依据如下：
  - 记录字段：三个持有者的原子写方法都没有调用守卫。
    - `Controller` 的两个方法直接转给 `ERStorage` 的非事务形式（`src/runtime/controller.mbt:5184`、`:5196`）。
    - `BusinessTransactionScope` 的两个方法在 `assert_usable` 与基线预读之后调用 `*_in_tx`（`src/runtime/business_transaction.mbt:1362`、`:1393`）。
    - `ActionWriteContext` 的两个方法在基线预读之后调用 `*_in_tx`（`src/runtime/controller.mbt:911`、`:937`）。
  - 全局键：`DerivedFieldGuard` 只有四张表（`src/runtime/protocol.mbt:1638`），没有全局键的归属表。`require_global_owner` 只被 `ComputationContext::set_owned_global_value` 调用（`protocol.mbt:606`）。
  - 台账的两层根因成立。
- **逃逸证明。** 验收者核对了台账点名的最近测试，三处的原子写都不以声明拥有的目标为对象：
  - `src/pg_retention_and_atomic_test.mbt`：原子写只写未声明的 `global_seq` 与 `Item.version`，对声明的 `item_count` 只读。
  - `src/async_computations/v21_bt_hooks_and_atomic_baseline_test.mbt`：业务事务与处理器的原子写只写 `balance`、`fence`。两个定时触发器的补丁写 `expired`，`fence` 只是 `fence_property`。`compute_derived_fields_cache`（`src/core/schema.mbt:307` 起）对定时触发器只登记 `on_due_patches` 的属性。
  - `src/pg_full_stack_transactions_e2e_test.mbt`：原子写的目标是 `Account.balance`，该列没有计算声明。
  - 「green：跑了但看不见」成立。
- **逃逸类别。** 验收者同意 B1 缺维度：缺的是「原子写的目标由声明拥有」这一维度。
- **同类与复发。** 验收者重跑 `grep -l 'mechanism: admission-policy' docs/escaped-defects/*.md`。除本圈两条之外，命中的是两条主体擦除的条目，失效的规则与因果不同，不是同因复发。本圈两条同因，按处置拆分登记。
- **机制标签。** `admission-policy`：缺的是写入前 fail-closed 的归属检查。这与 README 词表的定义相符。
- **阻塞判断。** 四处缺陷都在本任务要求处置的写面上，按概念 8 属于范围内。M-01 第 2 步只要求它们有执行结论，本步已满足。删除与修复分别是 M-01 第 4 步与 M-06 的完成条件；`ActionWriteContext` 的格子按 P-9 不在本任务修复。
- **术语卫生（REQ-11）。** 本步新增与改写的 13 个文件经一次性检索，没有下游业务词汇。
- **台账元数据。** `scripts/` 下没有台账校验脚本。两条新条目的元数据块字段齐全，取值都在 README 的封闭词表内。

## 下一步要达成的结果

**所属：** M-01 第 3 步。这是逐项语义裁定步，沿用前两步的探针写法与台账格式。

**输入范围：** H-2 的 24 格（契约 2）：
- 持有者：`Controller`、`BusinessTransactionScope`、`ActionWriteContext`；
- 操作：`atomic_increment`、`atomic_compare_and_set`；
- 目标：
  - 一个被下游计算读取、调用方本来可以写的事实列（没有声明拥有者）；
  - 一个被下游计算读取、没有声明拥有者的全局键；
- 方言：SQLite、PostgreSQL。

目标与 H-1 不同（账本 N-03）。「应当发事件、下游应当更新」的依据是 `AGENTS.md` 核心契约第 5 条的单向数据流：基础事实的每次变更都经事件驱动依赖它的计算。

**要成立的不变量与判定标准：**

1. **探针。** 每格有一个只用本仓库公开接口、不含应用代码的最小 schema 测试，在基线产品代码上运行过。
   - 目标断言：原子写提交之后，读取该目标的下游计算反映了新值。
   - 失败落在目标断言上的，判复现；通过的，判证伪；编译错误与夹具错误不算结论。
2. **写入确实落地。** 在目标断言之前断言：原子写被接受（比较设置返回 `true`），且提交后存储值已改变。否则「下游未更新」可能只是因为没有写入。
3. **正对照。** 每格在同一 schema 上证明，同一个下游计算会因同一目标的变化而更新，变化经一条会发事件的写路径进入（例如交互派发）。
   - 若全局键找不到这样的路径，或没有任何计算能以无主全局键为源，那么「应当更新」在现有声明能力下没有定义。工作者先查明这一点并给出证据（源码位置或编译报错），向主 agent 提问，不得记为复现或证伪。
4. **事务内持有者的观察条件。** 对 `BusinessTransactionScope` 与 `ActionWriteContext`，原子写必须是该事务内对这一行或这个键的唯一写入，结论在提交之后观察。
   - 理由：Task 候选表写明，此后有 `Update` 时，基线快照会并入那条事件。没有 `Update` 时是否产生事件，正是未验证的情形。
   - 同一事务里另有对同一行的更新，会遮住这一情形。
5. **每格可以独立判定。**
   - 一格的失败不得遮住另一格；输出里每格（含方言）的判定都能单独读出。
   - 同一格在 SQLite 与 PostgreSQL 上结论不同时，台账写明差异与原因。
6. **PostgreSQL 隔离。** PostgreSQL 的格子只经 `@driver.with_isolated_pg_db` 在 `127.0.0.1:55439` 上运行。
7. **按持有者处置，逐格写进 `docs/escaped-defects/` 的台账。**
   - `Controller` 与 `BusinessTransactionScope` 的 16 格：写面在 M-01 第 4 步删除（D-06）。复现的采用删除型证明（P-13），测试源码与输出存 `evidence/cycle-3/`，不进入 `src/`。证伪的记 `refuted`，测试同样不进入 `src/`，因为它引用 D-06 删除清单中的符号。
   - `ActionWriteContext` 的 8 格：复现的记 `open`（P-9）；证伪的记 `refuted`，有长期价值的测试可以留在 `src/`。
8. **留在 `src/` 的测试有两条约束：**
   - 不引用 D-06 删除清单中的任何符号；
   - 文件、测试名与注释里不出现任务内的编号或任务名（项目画像第 5 节第 5 条、REQ-11）。
   - 有测试留在 `src/` 时，在本步提交上运行 `bash scripts/ci.sh`。
9. **进度。** 进度量 `h-cells-open` 从 24 降到 0，由验收者按台账与证据逐格复数。
   - M-01 之后仍有第 4 步，即四个原子写方法的删除与受影响测试的裁定。这是进度量反映不了的完成条件。

**完成条件：**
- 24 格各有执行结论（未知 0）、台账条目与证据位置；
- 检查点提交存在；
- 「工作者提案」写明各格结论、证据位置与命令退出码。

**下一圈的预期**（可二元判定）：
1. 24 格全部有执行结论，没有一格停在「读码推断」「编译/夹具错误」或「期望未定义」。
2. 每格在 SQLite 与 PostgreSQL 上结论相同；不同的，台账写明了原因。
3. 验收者照工作者给出的命令复跑，每格结论与工作者一致。

**预计投入：**
- 工作者一步 45–90 分钟：格数是第 2 步的两倍；PostgreSQL 与下游计算的夹具在 R-03 下未实测；还要先查清全局键的下游读取能力。
- 验收一圈 25–40 分钟：复跑含 PostgreSQL；若有测试留在 `src/`，另加一次完整门禁，约 3 分钟。

## 门禁

- **不得退化：** 本步在 `src/` 下新增或修改测试时，在本步提交上运行 `bash scripts/ci.sh`。相对基线（wasm-gc 82、native 839、js 806，全部通过）不新增失败，留在 `src/` 的测试必须通过。不改 `src/` 时不运行测试道。
- **当前应红：** 用台账里的复跑命令在基线产品代码上运行，下列各格应在目标断言上失败。
  - 第 1 圈：H-3 为 2/2，H-4 为 4/4（native 与 js）。
  - 第 2 圈：H-1 两个文件分别为 8/8（第 415 行）与 4/4（第 422 行），native 与 js 都已由验收者确认。
  - 第 3 步判为复现的各格同样适用。
- **完成应绿：** 无。M-01 第 4 步之前不改生产代码。

## 工作者提案

M-01 第 2 步，工作者（Claude Opus 5.5 high）。

**交付的文件与条目**

- 台账（按处置拆成两条）：
  - `docs/escaped-defects/2026-12-20-atomic-writes-outside-interactions-skip-derived-guard.md`：`Controller` 与 `BusinessTransactionScope` 的 8 格，`status: open`，删除型证明，待 M-01 第 4 步关闭。
  - `docs/escaped-defects/2026-12-20-action-context-atomic-writes-skip-derived-guard.md`：`ActionWriteContext` 的 4 格，`status: open`（P-9，修复归第 2 项；去向 OOS-08）。
- 证据：`docs/write-surface-closure/evidence/cycle-2/`
  - `00-baseline-equivalence.txt`：`git diff --stat e225a67 HEAD -- src scripts moon.mod` 为空。
  - 探针源码：
    - `atomic_write_owned_target_holder_probe_test.mbt.txt`：8 格；
    - `action_context_atomic_write_owned_target_probe_test.mbt.txt`：4 格。播种与对照只走交互派发，不引用 D-06 删除清单中的符号。
  - 基线输出：`h1-{native,js}-atomic_write_owned_target_holder_probe_test.txt`、`h1-{native,js}-action_context_atomic_write_owned_target_probe_test.txt`。
  - `h1-discrimination-temporary-patch.txt`：判别对照。临时补丁在六个原子写方法开头加归属检查，打上后 12 格全部通过；文件含补丁差异与输出，补丁已撤销、未提交。
  - `h1-rerun-from-evidence.txt`：按台账的复跑命令从 `evidence/` 拷回再跑一次的结果。
- `src/` 结束时无改动，没有测试留在 `src/`。

**逐格结论**（SQLite；复跑命令见两条台账的「复跑」）

| 格 | 结论 | 目标断言处：调用结果；存储值 写前 → 提交后 |
|---|---|---|
| `Controller` × `atomic_increment` × `RecordField` | 复现 | 接受，`Int(5)`；`Some(Int(0))` → `Some(Int(5))` |
| `Controller` × `atomic_compare_and_set` × `RecordField` | 复现 | 接受，`true`；`Some(Int(0))` → `Some(Int(7))` |
| `Controller` × `atomic_increment` × `GlobalKey` | 复现 | 接受，`Int(7)`；`Some(Int(2))` → `Some(Int(7))` |
| `Controller` × `atomic_compare_and_set` × `GlobalKey` | 复现 | 接受，`true`；`Some(Int(2))` → `Some(Int(7))` |
| `BusinessTransactionScope` × `atomic_increment` × `RecordField` | 复现 | 接受，`Int(5)`；`Some(Int(0))` → `Some(Int(5))` |
| `BusinessTransactionScope` × `atomic_compare_and_set` × `RecordField` | 复现 | 接受，`true`；`Some(Int(0))` → `Some(Int(7))` |
| `BusinessTransactionScope` × `atomic_increment` × `GlobalKey` | 复现 | 接受，`Int(7)`；`Some(Int(2))` → `Some(Int(7))` |
| `BusinessTransactionScope` × `atomic_compare_and_set` × `GlobalKey` | 复现 | 接受，`true`；`Some(Int(2))` → `Some(Int(7))` |
| `ActionWriteContext` × `atomic_increment` × `RecordField` | 复现 | 接受，`Int(5)`，派发无错误；`Some(Int(0))` → `Some(Int(5))` |
| `ActionWriteContext` × `atomic_compare_and_set` × `RecordField` | 复现 | 接受，`true`，派发无错误；`Some(Int(0))` → `Some(Int(7))` |
| `ActionWriteContext` × `atomic_increment` × `GlobalKey` | 复现 | 接受，`Int(7)`，派发无错误；`Some(Int(2))` → `Some(Int(7))` |
| `ActionWriteContext` × `atomic_compare_and_set` × `GlobalKey` | 复现 | 接受，`true`，派发无错误；`Some(Int(2))` → `Some(Int(7))` |

- 未知 0。
- 失败位置：12 个失败都落在各自文件的目标断言 `assert_eq(violations, [])` 上，8 格文件第 415 行，4 格文件第 422 行。每格两条违约都出现：未被拒绝，且存储值改变。
- 「声明拥有」：记录字段取定时触发器补丁写的列，全局键取 `Count` 声明的全局值。
- 对照：每格自带两条，都在目标断言之前断言并通过。
  - 声明生效：记录字段格是同一持有者的 `update_fact` 写该列被 `DerivedFieldWriteForbidden` 拒绝；全局键格是先读到 `Some(Int(2))`。
  - 调用合法：同一持有者、同一操作作用于无主列或无主键，被接受，存储值改变。
- 与立项期 F-9 重叠的 6 格结论都是复现，与 F-9 相同。F-9 的探针只断言调用结果；本步的目标断言另加「存储值不变」，并给每格补了上面两条对照。

**执行的命令与退出码**（js 运行时加 `NODE_PATH="$PWD/node_modules"`）

| 命令 | 退出码 | 结果 |
|---|---|---|
| `moon check --deny-warn --target native`（两个探针在 `src/` 时） | 0 | 无警告 |
| `moon check --deny-warn --target js`（同上） | 0 | 无警告 |
| `moon test --target native ./src/atomic_write_owned_target_holder_probe_test.mbt` | 2 | 8 failed |
| `moon test --target js ./src/atomic_write_owned_target_holder_probe_test.mbt` | 2 | 8 failed |
| `moon test --target native ./src/action_context_atomic_write_owned_target_probe_test.mbt` | 2 | 4 failed |
| `moon test --target js ./src/action_context_atomic_write_owned_target_probe_test.mbt` | 2 | 4 failed |
| 带临时补丁的两个探针（native） | 0、0 | 8 passed、4 passed |
| 从 `evidence/` 拷回复跑（native） | — | 8 failed、4 failed，失败行同上 |

本步没有改动 `src/`，按门禁段未运行 `bash scripts/ci.sh`。

**进度量**：`h-cells-open` 本步实测 24，即 36 减本步有执行结论的 12 格。来源是两条台账的逐格表。状态头未改动。

**实际投入**：约 45 分钟墙钟。

**下一步**：按设计 M-01 第 3 步（H-2 的 12 个探针，各在 SQLite 与 PostgreSQL 上运行，共 24 格）。

**向主 agent 提过的问题**：无。

**检查点提交**：`afd8356`（台账、证据、本段与运行记录）；`462987f`（补记提交号）；`c9022b8`（两条台账补同族检索，根因措辞按源码收紧）；随后一个文档提交补记本行。
