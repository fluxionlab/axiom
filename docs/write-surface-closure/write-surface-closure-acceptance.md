# 验收记录

本文件每圈由验收者覆盖写入，保留下面四个常设段落，末尾是工作者提案段。首版由独立评审在立项通过时（d3，2026-12-20）写入，只填「下一步要达成的结果」与「门禁」。

## 未闭合缺陷

无。尚未开始实现。已锁定保留的条目：无。

## 根因与范围

无。立项期在基线上复现的 H-1 六格见设计 F-9 与 `evidence/d0/probe-h1/`。它们由主 agent 在草稿克隆上运行，没有进入台账，也不计入进度量；在 M-01 第 2 步随 H-1 的全部 12 格重新交付（账本 N-13）。

## 下一步要达成的结果

**所属：** M-01（竖切：探针与原子写面）第 1 步。这是逐项语义裁定步，也是校准步：这一步定下的探针写法与台账格式，第 2、3 步沿用。

**输入范围：** 契约 2 人口中的 6 格。

- H-3（`BusinessTransactionScope::dispatch` 不读计划隔离级）× {SQLite、PostgreSQL}，2 格。可观察量：事务的隔离级低于某交互的计划隔离级时，在该事务内派发这个交互，实际所处的隔离级，以及是否报错。
- H-4（`TransactionalAuditContext::create_fact` 与 `create_facts_batch` 的写丢弃变更事件）× {SQLite、PostgreSQL}，4 格。可观察量至少包含：写入的行是否触发以该实体为源的下游计算；是否进入 `DispatchResult.mutations`。

**要成立的不变量与判定标准：**

1. 每格有一个只用本仓库公开接口、不含任何应用代码的最小 schema 测试，断言写的是按契约应有的行为，在基线产品代码（`e225a67`，与 `1ad923a` 的产品代码相同）上运行过。
   - 失败且失败在目标断言上，判复现；通过，判证伪。
   - 编译错误、夹具错误不算结论。
   - 每个探针自带对照，证明夹具里的声明确实生效（契约 2「资格化方式」）：H-3 须先证明该交互的计划隔离级确实高于事务的隔离级；H-4 须证明同一实体经交互派发写入时，下游计算确实会更新。
   - PostgreSQL 的格子经 `@driver.with_isolated_pg_db` 在 `127.0.0.1:55439` 上运行。
2. 每格的结论按契约 2 的「A 类命令与预期」与 P-13 留证，并写进 `docs/escaped-defects/` 的台账条目（格式按其 `README.md`）：
   - H-4 所在写面按 D-06 删除：复现的格子留基线上的测试源码与输出，存 `evidence/cycle-1/`，不进入 `src/`；台账条目写明采用删除型证明形态及其原因。
   - H-3 所在写面保留：复现的，台账记 `open`（`fix-commit: none`），本步留测试源码、基线上的失败输出与复跑命令；修复与 `escape-proof.sh` 的红转绿证明是 M-06 第 7 步的交付，不属本步。证伪的，台账记 `refuted`，有长期价值的测试留在 `src/`。
3. 进度量 `h-cells-open` 从 42 降到 36，由验收者按台账与证据逐格复数。

**完成条件：** 6 格各有执行结论（复现或证伪，未知 0）、台账条目与证据位置；检查点提交存在；「工作者提案」段写明各格结论、证据位置与命令退出码。

**下一圈的预期**（可二元判定）：

1. 6 格全部有执行结论，没有一格停在「读码推断」或「编译/夹具错误」。
2. H-3 的两格在 SQLite 与 PostgreSQL 上给出同一结论；若不同，差异有方言能力上的解释并写进台账。
3. 验收者照工作者给出的命令复跑，每格结论与工作者的一致。

**预计投入：** 工作者一步 30–60 分钟（上一个任务每步墙钟中位 29 分钟；本步含 PostgreSQL 与下游计算夹具，取偏高值）；验收一圈 15–25 分钟。

## 门禁

- **不得退化：** 本步在 `src/` 下新增或修改了测试时，在本步提交上运行 `bash scripts/ci.sh`，相对基线（wasm-gc 82、native 839、js 806，全部通过）不新增失败，留在 `src/` 的测试必须通过。本步不改 `src/` 时不运行测试道，只核对台账与证据（「验收的范围与局部保留续验」）。证明复现的测试不进入门禁会运行的路径，复跑命令写在台账与证据里。
- **当前应红：** 本步判为复现的格子，用记录下来的命令在基线产品代码上复跑，应在目标断言上失败。
- **完成应绿：** 无。本步不改生产代码，REQ-04 要求结论出来之前不改相应的生产代码。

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
