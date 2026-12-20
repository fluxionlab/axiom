# 验收记录

本文件每圈由验收者覆盖写入，保留下面四个常设段落，末尾是工作者提案段。本版由第 1 圈验收者写入（2026-12-20，M-01 第 1 步，结论 `接受`）。

## 未闭合缺陷

本步没有实现缺陷，也没有验证缺口。本步不改 `src/`，交付物是 6 格探针的执行结论与两条台账；验收者在干净克隆上复跑，结论与工作者一致。

本步复现的两处基线缺陷是任务要求处置的对象，不是本步的实现缺陷。它们的处置已排进后续里程碑，不是本步的完成条件：

| 台账 | 格 | 结论 | 处置与所在里程碑 |
|---|---|---|---|
| `docs/escaped-defects/2026-12-20-business-transaction-dispatch-isolation.md`（`open`） | H-3 × {SQLite、PostgreSQL} | 复现 | 写面保留（D-06），按 P-7 (a) 修复，并交 `red [test-failure]` 转 `green` 的证明，在 M-06 第 7 步 |
| `docs/escaped-defects/2026-12-20-audit-callback-writes-skip-propagation.md`（`open`） | H-4 × {`create_fact`、`create_facts_batch`} × {SQLite、PostgreSQL} | 复现 | 写面删除（D-06）。删除型证明：基线输出加 `.mbti` 消失的差异，在 M-06 第 2–3 步 |

**已核验并锁定保留的条目：** 上表 6 格的结论、两份探针源码与基线输出（`evidence/cycle-1/` 下工作者交付的文件），以及两条台账的元数据块与「逐格结论」节。后续步骤只在修复或删除落地时原地更新 `status`、`fix-commit` 及标为「待 M-06」的字段，不改写已锁定的结论。

**不阻塞的记录：**

1. **工作者提出的 P-7 解释问题尚未回答。** 问题是：P-7 (a) 的「计划隔离级」指 Pass 6 的计划值，还是包含处理器提升在内的实际要求值。
   - 主 agent 已按固定约束 5 交回负责人。
   - 它不影响本步结论：两格只依据 `RecordLedger` 即复现，验收者复跑的 4 次输出里 `RecordLedger` 都在违约列表中。
   - 须在 M-06 第 7 步把探针放进 `src/` 之前取得回答。在此之前，H-3 台账「逐格结论」节对 `RecordNoteAndLedger` 的保留说明继续有效。
2. **H-4 台账的 `lanes` 字段。** 它写 `facade-e2e, pg`，但该条目按删除型证明不新增回归覆盖。按 README，`lanes` 指新增或修改的回归覆盖所在层。这里填的是探针所在层，台账正文写明了原因，不改。

## 根因与范围

- **基线等价。** 验收者的干净克隆取自 `4eef7a4`，`git diff --stat e225a67 HEAD -- src scripts moon.mod` 为空，产品代码与基线相同。工作者在工作树上运行这一偏离，因此不影响结论。
- **复跑。** 两份探针源码按台账的复跑命令拷入 `src/`，各在 native 与 js 上运行，共 4 次：
  - 退出码都是 2；H-3 为 2 个测试 2 个失败，H-4 为 4 个测试 4 个失败。
  - 失败都落在目标断言行：H-3 第 289 行、H-4 第 216 行。
  - 对照断言全部在目标断言之前通过：计划值 `Some(Serializable)` 与 `Some(ReadCommitted)`；`Controller::dispatch` 下 `result=Serializable,handler=Serializable`，PostgreSQL 物理事务 `serializable`；处理器写入后 `rows=1, count=1, events=1`。
  - 观察值与工作者的输出逐行一致。H-4 在 PostgreSQL 上各行的打印顺序因并行测试而交错，不影响结论。
  - 输出在 `evidence/cycle-1/acceptance/rerun-*.txt`。
- **判别力。** 验收者另做了一条与工作者不同的正对照：把 H-3 探针里的业务事务改为以 `Serializable` 打开，同一探针 2/2 通过，物理事务为 `serializable`（`evidence/cycle-1/acceptance/h3-serializable-scope-discrimination.txt`）。工作者的临时补丁覆盖「拒绝」分支，这一条覆盖「以要求的隔离级运行」分支，两条都被接受。H-4 没有做补丁式正对照，它的观察量对正确行为的敏感性由同一夹具上的处理器写对照证明：计数随写入变化，事件进入 `mutations`。
- **根因核对（读码）。**
  - H-3：`BusinessTransactionScope::dispatch`（`src/runtime/business_transaction.mbt:285` 起）读取了 `plan_opt`，只用来判断 `ReadOnlyQuery`，没有比较 `plan.isolation` 与作用域的隔离级。
  - H-4：`TransactionalAuditContext::create_fact` 与 `create_facts_batch`（`src/runtime/audit.mbt:183`、`:217`）把事件收进局部数组 `local_events` 后丢弃。
  - 台账卡片引用的两处规格（`compiler-backward-inference-and-annotations.md:116`、`interaqt-mesh-practice-review.md:138`）确有点名 `run_in_business_transaction` 的句子。
  - 逃逸证明里的检索命令，验收者重跑后只得到 `src/runtime/v2_runtime_contracts_test.mbt`。
  - `2026-12-20-handler-dispatch-isolation.md` 第 58 行确把 `BusinessTransactionScope::dispatch` 记为不适用。
- **逃逸类别。** 两条都是 B1 缺维度，验收者同意：
  - H-3 缺的是「派发入口」维度；
  - H-4 缺的是「回调写入的实体是计算的源」这一维度，以及 `mutations` 这一观察量。
- **同类与复发。** 按 `mechanism: transaction-boundary`、`incremental-derivation` 检索台账，都没有更早的条目。H-3 与 `handler-dispatch-isolation`（`plan-inference`）同族不同机制：前一次修复的入口普查明确把本入口排除在外，不是同因复发。
- **阻塞判断。** 两处缺陷位于本任务要求处置的写面，按概念 8 属于范围内。当前里程碑 M-01 只要求它们有执行结论，本步已满足。修复或删除属于 M-06，是该里程碑的完成条件。
- **术语卫生（REQ-11）。** 本步新增与改写的 12 个文件经一次性检索，没有下游业务词汇。唯一命中的是仓库已有文件名 `interaqt-mesh-practice-review.md`，它是 `AGENTS.md` 指定的权威文档路径，不是新引入的词汇。

## 下一步要达成的结果

**所属：** M-01 第 2 步。这是逐项语义裁定步，沿用第 1 步的探针写法与台账格式。

**输入范围：** H-1 的 12 格，只在 SQLite 上运行（契约 2：守卫是发 SQL 之前的内存检查）。维度如下：
- 持有者：`Controller`、`BusinessTransactionScope`、`ActionWriteContext`；
- 操作：`atomic_increment`、`atomic_compare_and_set`；
- 目标：
  - `AtomicTarget::RecordField`，指向一个由声明拥有的列；
  - `AtomicTarget::GlobalKey`，指向一个由声明拥有的全局键。

其中 6 格是立项期主 agent 在草稿克隆上运行过的（设计 F-9，`evidence/d0/probe-h1/`），本步随 12 格一并重新交付（账本 N-13），不另计进度。

**要成立的不变量与判定标准：**

1. **探针。** 每格有一个只用本仓库公开接口、不含应用代码的最小 schema 测试，在基线产品代码上运行过。
   - 断言写的是契约应有的行为：对声明拥有的目标，原子写被拒绝（报错），且存储值不变。
   - 失败落在目标断言上的，判复现；通过的，判证伪；编译错误与夹具错误不算结论。
2. **对照（契约 2「资格化方式」）。** 每格自带对照，证明夹具里的声明确实生效：
   - 记录字段的格子：在同一 schema 上，经一条已知受守卫的写路径写该列，得到拒绝；
   - 全局键的格子：先读到由声明算出的值。
3. **每格可以独立判定。** 一格的失败不得遮住另一格的结论；输出里每格的判定都能单独读出。第 2 步可能同时出现复现与证伪，所以这一条是必需的。
4. **按持有者处置，逐格写进 `docs/escaped-defects/` 的台账**（格式沿用第 1 步）：
   - `Controller` 与 `BusinessTransactionScope` 的 8 格：写面在 M-01 第 4 步删除（D-06）。复现的采用删除型证明，即基线上的测试源码与输出存 `evidence/cycle-2/`、不进入 `src/`。
   - `ActionWriteContext` 的 4 格：复现的，台账记 `open`（P-9，修复归第 2 项）。
   - 证伪的：台账记 `refuted`。有长期价值的测试留在 `src/`。
5. **留在 `src/` 的测试有两条约束**（按复跑与门禁可执行的要求，不规定写法）：
   - 不引用 D-06 删除清单中的任何符号，否则会在 M-01 第 4 步或 M-05、M-06 失去编译能力；
   - 文件、测试名与注释里不出现任务内的编号或任务名（项目画像第 5 节第 5 条、REQ-11）。格子编号与任务的对应关系只写在台账与 `evidence/`。
6. **进度。** 进度量 `h-cells-open` 从 36 降到 24，由验收者按台账与证据逐格复数。

**完成条件：**
- 12 格各有执行结论（未知 0）、台账条目与证据位置；
- 检查点提交存在；
- 「工作者提案」写明各格结论、证据位置与命令退出码；
- 若有测试留在 `src/`，按「门禁」运行 `bash scripts/ci.sh`。

**下一圈的预期**（可二元判定）：
1. 12 格全部有执行结论，没有一格停在「读码推断」或「编译/夹具错误」。
2. 与立项期 F-9 重叠的 6 格结论都是「复现」。若有不同，台账写明原因。
3. 验收者照工作者给出的命令复跑，每格结论与工作者一致。

**预计投入：**
- 工作者一步 20–45 分钟。第 1 步 6 格实测约 15 分钟，本步格数翻倍但只跑 SQLite，且立项期有现成夹具；
- 验收一圈 15–25 分钟，若有测试留在 `src/` 需跑完整门禁，加约 3 分钟。

## 门禁

- **不得退化：** 本步在 `src/` 下新增或修改测试时，在本步提交上运行 `bash scripts/ci.sh`。相对基线（wasm-gc 82、native 839、js 806，全部通过）不新增失败，留在 `src/` 的测试必须通过。不改 `src/` 时不运行测试道。
- **当前应红：**
  - 第 1 步复现的 6 格：用台账里的复跑命令在基线产品代码上运行，应在目标断言上失败。验收者第 1 圈已确认：native 与 js，H-3 为 2/2 失败、H-4 为 4/4 失败。
  - 第 2 步判为复现的各格同样适用。
- **完成应绿：** 无。M-01 第 4 步之前不改生产代码。

## 工作者提案

M-01 第 1 步，工作者（Claude Opus 5.5 high）。

**交付的文件与条目**

- 台账：
  - `docs/escaped-defects/2026-12-20-business-transaction-dispatch-isolation.md`（H-3，`status: open`）
  - `docs/escaped-defects/2026-12-20-audit-callback-writes-skip-propagation.md`（H-4，`status: open`，删除型证明形态）
- 证据：`docs/write-surface-closure/evidence/cycle-1/`
  - `00-baseline-equivalence.txt`：`git diff --stat e225a67 HEAD -- src scripts moon.mod` 为空
  - `bt_dispatch_planned_isolation_probe_test.mbt.txt`、`audit_callback_write_propagation_probe_test.mbt.txt`：探针源码
  - `h3-native-output.txt`、`h3-js-output.txt`、`h4-native-output.txt`、`h4-js-output.txt`：基线运行输出
  - `h3-discrimination-temporary-patch.txt`：H-3 探针的判别对照。临时补丁打上后探针 2/2 通过，补丁已撤销
- `src/` 没有新增或修改文件，生产代码未改动。

**逐格结论**（复跑命令见各台账条目的「复跑」）

| 格 | 结论 | 目标断言处的实际值 |
|---|---|---|
| H-3 × SQLite | 复现 | `["RecordLedger", "RecordNoteAndLedger"] != []`。结论只依据 `RecordLedger`：计划隔离级 `Serializable`，派发未被拒绝，并以 `result=ReadCommitted,handler=ReadCommitted` 提交。违约在运行时层面，SQLite 物理事务为 `BEGIN IMMEDIATE` |
| H-3 × PostgreSQL | 复现 | 同上，只依据 `RecordLedger`。物理事务为 `read committed`；对照中 `Controller::dispatch` 为 `serializable` |
| H-4 × `create_fact` × SQLite | 复现 | 计数与行数不符（行数 2、计数 1），`mutations` 中 0 个审计行事件 |
| H-4 × `create_fact` × PostgreSQL | 复现 | 同上 |
| H-4 × `create_facts_batch` × SQLite | 复现 | 行数 3、计数 1，`mutations` 中 0 个 |
| H-4 × `create_facts_batch` × PostgreSQL | 复现 | 同上 |

未知 0。各格的对照（计划隔离级、`Controller::dispatch` 的隔离级、处理器写入推动计数并进入 `mutations`）都在目标断言之前断言并通过。H-3 的 SQLite 与 PostgreSQL 结论相同；方言差异（SQLite 单连接 `BEGIN IMMEDIATE`）写在 H-3 台账里。

**执行的命令与退出码**

| 命令 | 退出码 | 结果 |
|---|---|---|
| `moon test --target native ./src/bt_dispatch_planned_isolation_probe_test.mbt` | 2 | 2 failed |
| `moon test --target js ./src/bt_dispatch_planned_isolation_probe_test.mbt` | 2 | 2 failed |
| `moon test --target native ./src/audit_callback_write_propagation_probe_test.mbt` | 2 | 4 failed |
| `moon test --target js ./src/audit_callback_write_propagation_probe_test.mbt` | 2 | 4 failed |
| 带临时补丁的 H-3 探针（native） | 0 | 2 passed |
| `moon check --deny-warn --target native`（探针在 `src/` 时） | 0 | 无警告 |

js 运行时加 `NODE_PATH="$PWD/node_modules"`。探针文件随后移入 `evidence/`；按台账写的复跑命令从 `evidence/` 拷回再运行一次，结果相同。本步没有改动 `src/`，按门禁段未运行 `bash scripts/ci.sh`。

**进度量**：`h-cells-open` 本步实测 36，即 42 减本步有执行结论的 6 格。来源是两份台账的逐格表。状态头未改动。

**实际投入**：约 15 分钟墙钟。

**下一步**：按设计 M-01 第 2 步（H-1 的 12 格，含立项期 6 格的重新交付，账本 N-13）。本步定下的写法如下，第 2、3 步可以沿用：
- 每个探针测试名用描述行为的技术名，单元格编号只写在文件头注释；
- 每行输出带格标签；
- 对照断言放在目标断言之前；
- 目标断言收集全部违约后一次比较；
- 每个缺陷一份台账，内含逐格表与复跑命令。

**向主 agent 提过的问题**：本步没有在会话中提问，以下问题按「对话边界」的降级方式写在这里与运行记录中，待主 agent 回答。它不影响本步 6 格的结论。

- 问题：探针里的 `RecordNoteAndLedger` 计划隔离级为 `ReadCommitted`，只因注册了写处理器才被 `Controller::dispatch_static_isolation` 提到 `Serializable`；在业务事务内派发时，它同样以 `ReadCommitted` 静默提交。P-7 (a) 与 REQ-06 中的「计划隔离级」，指 Pass 6 的计划值，还是含处理器提升在内的实际要求值？
- 它影响 M-06 第 7 步：
  - 若只指计划值，该探针在修复后仍会因 `RecordNoteAndLedger` 为红，须把它从目标断言中拆出；
  - 若含处理器提升，修复须调用同一套隔离级推导。

  这关系到对冻结项 P-7 的解释，按「对话边界」可能需要独立评审裁定。

**检查点提交**：
- `ab38b05`：台账、证据、本段与运行记录；
- `db606b3`：补记提交号；
- 随后一个文档提交：台账补写复跑的前置步骤、按 `RecordLedger` 写明逐格依据、展开任务内编号，并补上上面的问题。
