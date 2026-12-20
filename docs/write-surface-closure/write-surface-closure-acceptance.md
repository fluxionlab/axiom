# 验收记录

本文件每圈由验收者覆盖写入，保留下面四个常设段落，末尾是工作者提案段。本版由第 4 圈验收者写入（2026-12-21，M-01 第 3 步，含运行期复评 c2 之后的续做），结论 `接受`。

## 未闭合缺陷

本步没有实现缺陷，也没有验证缺口。本步不改 `src/`，交付物是 H-2 的 24 格探针的执行结论与两条台账。验收者在干净克隆上复跑，结论与工作者一致。

到本圈为止，M-01 复现了六处基线缺陷，契约 2 的 42 格全部有执行结论（复现 42，证伪 0，未知 0）。这些缺陷是任务要求处置的对象，不是本步的实现缺陷。处置已排进后续步骤与里程碑，不是本步的完成条件：

| 台账 | 格 | 结论 | 处置与所在步骤 |
|---|---|---|---|
| `docs/escaped-defects/2026-12-20-business-transaction-dispatch-isolation.md`（`open`） | H-3 × {SQLite、PostgreSQL} | 复现（第 1 圈） | 写面保留（D-06）。按 P-7 (a) 及其运行期补充结论修复，交 `red [test-failure]` 转 `green` 的证明；在 M-06 第 7 步 |
| `docs/escaped-defects/2026-12-20-audit-callback-writes-skip-propagation.md`（`open`） | H-4 × {`create_fact`、`create_facts_batch`} × {SQLite、PostgreSQL} | 复现（第 1 圈） | 写面删除（D-06），采用删除型证明；在 M-06 第 2–3 步 |
| `docs/escaped-defects/2026-12-20-atomic-writes-outside-interactions-skip-derived-guard.md`（`open`） | H-1 × {`Controller`、`BusinessTransactionScope`} × 两个操作 × 两种目标，8 格 | 复现（第 2 圈） | 写面删除（D-06），删除型证明；在 M-01 第 4 步关闭 |
| `docs/escaped-defects/2026-12-20-action-context-atomic-writes-skip-derived-guard.md`（`open`） | H-1 × {`ActionWriteContext`} × 两个操作 × 两种目标，4 格 | 复现（第 2 圈） | 本任务不修。按 P-9 保持 `open`，修复归第 2 项；登记去向 OOS-08（P-13） |
| `docs/escaped-defects/2026-12-20-atomic-writes-outside-interactions-skip-downstream-propagation.md`（`open`） | H-2 × {`Controller`、`BusinessTransactionScope`} × 两个操作 × {无主事实列、无主全局键} × {SQLite、PostgreSQL}，16 格 | 复现（本圈） | 写面删除（D-06），删除型证明；在 M-01 第 4 步关闭，与 H-1 那条同一个删除提交 |
| `docs/escaped-defects/2026-12-20-action-context-atomic-writes-skip-downstream-propagation.md`（`open`） | H-2 × {`ActionWriteContext`} × 两个操作 × 两种目标 × 两个方言，8 格 | 复现（本圈） | 本任务不修。按 P-9 保持 `open`，修复归第 2 项；登记去向 OOS-10（P-13） |

**已核验并锁定保留的条目**（后续步骤只在修复或删除落地时原地更新 `status`、`fix-commit` 及标为待办的字段，不改写下列已锁定的结论）：

- 第 1 圈锁定的条目不变：H-3 与 H-4 的 6 格结论；`evidence/cycle-1/` 下的两份探针源码与基线输出；两条台账的元数据块与「逐格结论」节。
- 第 2 圈锁定的条目不变：H-1 的 12 格结论；`evidence/cycle-2/` 下的两份探针源码、四份基线输出与判别补丁记录；两条台账的元数据块、「逐格结论」节，以及「Escaped defect」节的根因与逃逸证明。
- 本圈新增锁定：
  - H-2 的 24 格结论；
  - `evidence/cycle-3/` 下的三份探针源码（`atomic_write_downstream_holder_probe_test.mbt.txt`、`action_context_atomic_write_downstream_probe_test.mbt.txt`、`atomic_write_unowned_global_key_downstream_probe_test.mbt.txt`）、六份基线输出与两份判别记录；
  - 本圈两条台账的元数据块、「逐格结论」节（四张表），以及「Escaped defect」节的根因、最近的现有测试与逃逸证明。
  - 不锁定：`ActionWriteContext` H-2 那条台账第 21 行「本条尚未登记」一句（见下条不阻塞的记录 3）。

**不阻塞的记录：**

1. **全局键格子的目标断言比契约窄（第 2 圈记录，仍有效）。** H-1 两份探针把「被拒绝」判定为错误变体必须是 `DerivedFieldWriteForbidden`；将来对全局键的正确修复可能报另一个类型化错误。`ActionWriteContext` 的 H-1 探针作为第 2 项的红测试时，应把这一判定放宽为「任一类型化拒绝」。只记录，不退回。
2. **删除型台账的 `lanes`。** 删除型条目不新增回归覆盖，与前两圈对 H-4、H-1 台账的记录同类。不改。
3. **一句已过时的陈述。** `docs/escaped-defects/2026-12-20-action-context-atomic-writes-skip-downstream-propagation.md` 第 21 行写「该任务设计 D-09 的 OOS-08 目前只写了 … 本条尚未登记」。评审账本在复评 c2 已登记 OOS-10（`write-surface-closure-review.md` 第 31 行），早于工作者的续做提交，工作者提案也写明了这一点，但台账这句没有改。结论、处置与登记去向本身都对，只是这句陈述与账本不符。M-01 第 4 步改为指向 OOS-10（见「下一步要达成的结果」第 5 条）。
4. **`R-03` 的不确定量已经得出。** 42 格全部复现：H-3 复现，REQ-06 适用，走 M-06 的分支；H-2、H-4 所在写面按 D-06 删除；`ActionWriteContext` 的格子按 P-9 记 `open`。按验收者段第 6 步，风险随里程碑一起退休，所以 `R-03` 在 M-01 `已完成` 时标 `已退休`，本圈 `risks` 不变。

## 根因与范围

- **基线等价。** 验收者的干净克隆取自 `3bed4ff`。`git diff --stat e225a67 HEAD -- src scripts moon.mod` 为空，即产品代码与基线相同。
- **复跑。** 三份探针按台账的复跑命令拷入 `src/`，各在 native 与 js 上运行一次，共 6 次。输出在 `evidence/cycle-4/acceptance/rerun-*.txt`。
  - `moon check --deny-warn` 在 native 与 js 上退出码都是 0。
  - 6 次测试的退出码都是 2：记录字段持有者文件 8/8 失败，`ActionWriteContext` 记录字段文件 4/4 失败，全局键文件 12/12 失败。
  - 失败全部落在目标断言行：持有者文件第 341 行（SQLite）×4、第 349 行（PostgreSQL）×4；`ActionWriteContext` 文件第 319、327 行各 2；全局键文件第 360、368 行各 6。
  - 每格的对照都在目标断言之前通过：
    - 记录字段：处理器 `update_fact` 使下游由 `Float(0)` 变为 `Float(3)`，`ActionWriteContext` 一侧派发结果里该实体事件 1 条；
    - 全局键：`gk_base` `None → Some(Int(3))`，`gk_mirror` `Some(Int(0)) → Some(Int(3))`；
    - 原子写都被接受（`Int(8)` 或 `true`），存储值都改变（`3 → 8` 或 `3 → 7`）。
  - 三个文件按标签排序后，native 与 js 的输出逐行相同，与工作者的 `evidence/cycle-3/h2-{native,js}-*.txt` 也逐行相同。每格在两个方言上结论相同。
- **探针是否测到了该测的东西。** 验收者读了三份探针源码：
  - 只用 `@axiom` 公开接口，没有应用代码。记录字段两份的播种与正对照只走交互派发。
  - 业务事务与处理器里，原子写是该事务内对这一行或这个键的唯一写入，提交之后读取（第 4 条）。
  - 全局键的正对照满足第 3 条的五项：
    - 同一个键、同一个下游、同一谓词（`mirror1 == base1` 与 `mirror2 != base2` 判的是同一件事）；
    - 事件形态与 `src/runtime/scheduler.mbt` 第 1570–1603 行 `ComputationTarget::Global(key)` 分支逐字段一致：`record_name`、`record_id`、`key`/`value` 字段、`old_record`、`Create`/`Update` 的选择、`changed_keys=["value"]`；
    - 正对照在独立的、更早提交的框架事务里；
    - 两个方言各通过；
    - 在目标断言之前断言。
  - `DictionaryDep` 按记录名与键名匹配事件，不看拥有者（`src/computations/deps_common.mbt` 第 1040 行附近），这与正对照能成立相符。
- **判别力与逐格独立。** 工作者做了两次判别：
  - 记录字段：产品侧部分补丁，在三处原子写之后补一次同值 `update_fact`。
  - 全局键：探针自己补发事件，只证明谓词能接受正确行为。

  验收者另做两次：
  - **全局键，产品侧部分补丁**（验收者自己写，未提交，已撤销）。补丁让 `Controller::atomic_increment` 对全局键在框架事务里写入并传播内核的 `_RealDictionary_` 事件；让 `BusinessTransactionScope::atomic_compare_and_set` 在业务事务内传播同一事件；其余持有者与操作不动。
    - 运行前的预测：`Controller × atomic_increment` 与 `BusinessTransactionScope × atomic_compare_and_set` 各 2 格通过，其余 8 格在第 360、368 行失败；记录字段文件不受影响。
    - 结果：native 与 js 都是 12 格 4 通过 8 失败，失败的 8 个测试名与预测逐个相同；记录字段文件仍 8/8 失败。
    - 这说明目标断言能接受真实的产品修复，一格的结论不受他格影响（`evidence/cycle-4/acceptance/discrimination-product-partial-patch.txt`，含预测、补丁差异与输出）。
  - **记录字段，复跑工作者的补丁。** 把 `evidence/cycle-3/h2-discrimination-temporary-patch.txt` 里的差异 `git apply` 到干净克隆。native 与 js 都得到持有者文件 2 通过 6 失败、`ActionWriteContext` 文件 4/4 通过；失败的 6 个测试名与工作者的预测相同。之后已撤销（`evidence/cycle-4/acceptance/discrimination-record-field-worker-patch-rerun.txt`）。
- **根因核对。** 验收者读码，依据如下：
  - `Controller` 的两个原子写方法直接转给 `ERStorage` 的非事务形式（`src/runtime/controller.mbt:5184`、`:5196`）：不开框架事务，不构造事件，不传播。
  - `BusinessTransactionScope` 的两个方法（`src/runtime/business_transaction.mbt:1362`、`:1393`）只调用 `*_in_tx` 并记写前快照。`merge_tx_baseline_snapshots_into_events`（`src/runtime/atomic_baseline.mbt`）对 `kind != Update` 的事件不处理，只改写已有 `Update` 事件的 `old_record` 与 `changed_keys`，自己不生成事件。
  - 全局键目标在 `atomic_baseline.mbt` 第 73、102 行直接跳过（`GlobalKey(_) => None` / `()`）。
  - 台账的根因成立。
- **逃逸证明。** 验收者核对了台账点名的最近测试：
  - `src/async_computations/v21_bt_hooks_and_atomic_baseline_test.mbt`：第 919–1054 行，业务事务里的每次原子写之后，同一事务都有对同一行的 `update_fact`。第 1241–1289 行，保存点里 `sp_a1` 的原子写之后有同一行的 `update_fact`；`sp_a2` 的原子写随保存点回滚，外层随后又对 `sp_a1`、`sp_a2` 各做一次 `update_fact`。
  - `src/pg_retention_and_atomic_test.mbt` 的 `run_real_dict_interop_on_driver`：唯一的计算是 `Item` 的 `Count`，原子写的对象 `version` 与 `global_seq` 没有读者。
  - `src/pg_full_stack_transactions_e2e_test.mbt`：两个计算都是 `Count`；`balance` 只被准入条件 `has_sufficient_balance` 与测试断言读取。
  - 「green：跑了但看不见」成立。逃逸类别 B1 缺维度，与 `.agents/skills/escaped-defect/SKILL.md` 第 82 行的定义相符。
- **同类与复发。** 验收者重跑 `grep -l 'mechanism: incremental-derivation' docs/escaped-defects/*.md`。除本圈两条外，只命中 H-4 那条。失效的规则相同（已提交的基础事实写入没有进入传播），代码路径不同：H-4 收集了事件后丢弃，本条从不构造事件。不是同一处代码的复发；本圈两条同因，按处置拆分登记。
- **台账元数据。** 两条新条目的元数据块字段齐全。`incremental-derivation`、`facade-e2e`、`pg`、`open` 都在 `docs/escaped-defects/README.md` 的封闭词表内（第 18、62、94、97 行）。
- **阻塞判断。** 六处缺陷都在本任务要求处置的写面上，按概念 8 属于范围内。M-01 前三步只要求它们有执行结论，现已全部满足。删除与修复分别是 M-01 第 4 步与 M-06 的完成条件；`ActionWriteContext` 的格子按 P-9 不在本任务修复。
- **术语卫生（REQ-11）。** 本步新增与改写的文件（`git diff --name-only d63a653 HEAD`）经一次性检索，没有下游业务词汇。
- **第 8 条（留在 `src/` 的测试）。** 本步结束时 `src/` 无改动，没有测试留在 `src/`，所以不需要运行完整门禁。

## 下一步要达成的结果

**所属：** M-01 第 4 步，可执行门禁主导，Opus 5.5 high。内容是删除四个原子写方法，并逐个裁定受影响的测试。

**要成立的不变量与判定标准：**

1. **符号消失（契约 1 B (2)）。** 在本步的提交上，`moon info` 生成的八份非内部 `pkg.generated.mbti` 都检索不到下面四个符号：
   - `Controller::atomic_increment`
   - `Controller::atomic_compare_and_set`
   - `BusinessTransactionScope::atomic_increment`
   - `BusinessTransactionScope::atomic_compare_and_set`

   同时不得新增一个不经声明就能写基础事实的公开符号，即 REQ-02：不改名、不另设一个同样不受声明约束的入口、不挪到别的包。`git diff e225a67..HEAD` 中 `.mbti` 的每一行变化逐条说明（任务特定说明第 9 条）。`ActionWriteContext` 与 `ERStorage` 上的原子写不在本步范围内：前者按 P-14 (i)，后者按 D-03 在 M-03 处理。
2. **原子写不进入测试支撑入口（D-07）。** 本步不为这四个方法提供任何替代的测试写入口。
3. **受影响测试的人口与裁定（契约 3 的划分与 C 类）。**
   - 人口：删除符号后编译器报错位置所在的全部单元（顶层 `test` 块或顶层函数），不以检索代替。按 R3，这些单元全部属于第二类。
   - 每个单元写进 `docs/write-surface-closure/test-changes.md`（REQ-07 的允许变更清单，本步新建）。逐个写明：
     - 其中每一组涉及这四个方法的断言；
     - 处置：迁到交互派发（写明迁入的测试或已有的等价覆盖），或随写面删除（写明它只保护被删入口自身的接口形态）；
     - 理由。

     按 D-07，「留在测试支撑入口」不适用于原子写。
   - 清单之外的既有测试一行不改。测试总数相对基线的每一处减少，都对应清单里一条「随写面删除」。
   - 这些裁定是 R-06 的校准：记录本步第二类单元数与单个裁定的实际耗时。
4. **两条删除型台账关闭（P-13 适配一）。**
   - 对象：
     - `docs/escaped-defects/2026-12-20-atomic-writes-outside-interactions-skip-derived-guard.md`；
     - `docs/escaped-defects/2026-12-20-atomic-writes-outside-interactions-skip-downstream-propagation.md`。
   - 两条都改为：
     - `status: closed`；
     - `fix-commit` 填删除提交，必须能被 `git` 解析；
     - 写明 `src/runtime/pkg.generated.mbti` 差异的位置；
     - 「类别普查」与「red-first 证明」两处标为待办的字段按删除型形态填写。
   - 其余已锁定内容不动。
5. **修正过时陈述。** `docs/escaped-defects/2026-12-20-action-context-atomic-writes-skip-downstream-propagation.md` 第 21 行改为指向评审账本的 OOS-10。不改该条的其它内容。
6. **模块之外的对照（契约 1 A 类第 (4) 段，只针对这四个符号）。** 按 D-08，由验收者在一次性草稿模块里核对：外部模块调用这四个方法中的任一个都在 `moon check` 失败，报错位置在攻击者的代码里；只经 `Controller::dispatch` 写入的对照能通过。工作者可以自行先跑一遍，但这不是交付物。
7. **门禁（契约 3 A 类，REQ-09）。** 在本步提交上：
   - `moon info && moon fmt` 之后工作树无差异；
   - `bash scripts/ci.sh` 退出码 0；
   - native 与 js 的 `.mbti` 无分叉；
   - `src/write_model_prototype/` 不变（REQ-10）。
8. **术语卫生（REQ-11）。** 新增与改写的代码、测试名、注释、台账与提交信息里，不出现任务内编号、任务名或下游业务词汇。

**完成条件：**
- 第 1–8 条全部成立。
- 检查点提交存在。
- 「工作者提案」列出以下各项：删除提交；`.mbti` 差异；`test-changes.md` 的单元数与处置分布；门禁命令与退出码；测试总数相对基线的变化及其对应的清单条目。

**下一圈的预期**（可二元判定）：
1. 本步提交上，八份非内部 `.mbti` 对四个符号的检索结果为 0，`bash scripts/ci.sh` 退出码 0。
2. `test-changes.md` 里的单元集合，等于验收者在本步提交的父提交上删除这四个方法后、编译器报出的单元集合。验收者对每个单元独立裁定，与工作者的处置全部一致。
3. 两条删除型台账为 `closed`，`fix-commit` 能被 `git` 解析，且等于删除这四个符号的提交。

**预计投入：**
- 工作者 40–70 分钟。立项估计原子写调用约 8 处、分布在 2 个文件，以编译器报错为准；另加两条台账与一次完整门禁（约 3 分钟）。
- 验收一圈 35–50 分钟：干净克隆、完整门禁、编译器人口复核、逐单元对照基线原文裁定、一次草稿模块对照。

## 门禁

- **不得退化：** 本步提交上 `bash scripts/ci.sh` 退出码 0。相对基线（wasm-gc 82、native 839、js 806，全部通过），不新增失败；测试数的每一处减少，都对应 `test-changes.md` 里一条「随写面删除」。
- **当前应红：** 在产品代码与 `e225a67` 相同的检出上，用台账里的复跑命令运行，下列各格应在目标断言上失败（native 与 js 都已由验收者确认）：
  - 第 1 圈：H-3 2/2，H-4 4/4。
  - 第 2 圈：H-1 两个文件，8/8（第 415 行）与 4/4（第 422 行）。
  - 本圈：H-2 三个文件：
    - 记录字段持有者文件 8/8（第 341、349 行）；
    - `ActionWriteContext` 记录字段文件 4/4（第 319、327 行）；
    - 全局键文件 12/12（第 360、368 行）。
  - M-01 第 4 步删除四个方法之后，H-1、H-2 中引用这四个方法的探针在新提交上编译失败。这是删除型证明的预期形态，不算退化。它们的基线输出已存 `evidence/`。
- **完成应绿（M-01 第 4 步）：**
  - 八份非内部 `.mbti` 对四个符号的检索为 0；
  - `moon info && moon fmt` 后无差异；
  - `bash scripts/ci.sh` 退出码 0；
  - 草稿模块里调用这四个方法的攻击 `moon check` 失败，只经 `dispatch` 的对照通过。

## 工作者提案

M-01 第 4 步，工作者（Claude Opus 5.5 high）。M-01 标 `待审`（本步是 M-01 的最后一步）。

**提交**

- `0a81e35`：删除提交。删除四个方法，改写三个受影响单元，新增一个测试文件，新建 `test-changes.md`，附本步证据 01–04。
- `2da0132`、`8f49655`：两条删除型台账关闭、`ActionWriteContext` H-2 台账第 21 行改指 OOS-10，证据 05–08。
- 随后一个文档提交：本段、运行记录、证据 06（在 HEAD 上重跑的门禁摘要）与 09。
- 删除提交曾以 `1d636b4` 提交过一次，因提交信息里含任务目录路径而重写为 `0a81e35`。两者树相同（`git diff 1d636b4 0a81e35` 为空），`1d636b4` 不在分支上。

**`.mbti` 差异**（`git diff e225a67 HEAD -- 'src/**/pkg.generated.mbti' src/pkg.generated.mbti`，只有 `src/runtime/pkg.generated.mbti`，4 行删除、0 行新增）

| 删除的行 | 说明 |
|---|---|
| `pub async fn BusinessTransactionScope::atomic_compare_and_set(...)` | D-06 删除；H-1、H-2 在该持有者上的格子随之关闭 |
| `pub async fn BusinessTransactionScope::atomic_increment(...)` | 同上 |
| `pub async fn Controller::atomic_compare_and_set(...)` | 同上（`Controller` 持有者） |
| `pub async fn Controller::atomic_increment(...)` | 同上 |

- 八份非内部 `.mbti` 对这四个符号的检索为 0；native 与 js 无分叉（门禁第 2 步通过）。
- `src/write_model_prototype/` 不变。
- 原子写的公开符号普查见 `evidence/cycle-5/05-atomic-symbol-census-and-mbti-diff.txt`。

**受影响测试（`docs/write-surface-closure/test-changes.md`）**

- 人口：只删四个方法时，native 与 js 各 10 处 `[4015]`，落在 3 个单元（`evidence/cycle-5/01-compiler-population-{native,js}.txt`）：
  - `run_atomic_baseline_suite`
  - `run_bt_with_savepoint_suite`
  - `run_real_dict_interop_on_driver`

  全部按 R3 归第二类。
- 断言组共 10 组：迁到交互派发 7 组（A1–A5、C1、C2），随写面删除 3 组（B1–B3），留在测试支撑入口 0 组。被删除的断言共 2 行（B1）。
- A 组迁入新文件 `src/async_computations/atomic_baseline_dispatch_in_business_transaction_test.mbt`。原因是本单元的 schema 由另一个顶层函数构造，改它会越出单元。新文件的判别对照见 `evidence/cycle-5/03-new-test-discrimination.txt`。
- 新文件里业务事务的隔离级取 `ReadCommitted`，等于 `Controller::dispatch` 对这些交互的实际取值（`evidence/cycle-5/02-dispatch-isolation-probe.txt`）。
- 两个文件的改动都落在三个单元的基线行范围内。调用这些单元的 `async test` 块名未改。
- R-06 校准：第二类单元 3 个、断言组 10 个。裁定约 25 分钟，即每组约 2–3 分钟；改写与运行约 20 分钟。

**台账**

- `docs/escaped-defects/2026-12-20-atomic-writes-outside-interactions-skip-derived-guard.md` 与 `…-skip-downstream-propagation.md`：
  - `status: closed`，`fix-commit: 0a81e350d60005e616f703dc8d0610ac442e72b2`；
  - 引言改为已完成的陈述；
  - 「类别普查」逐行标 `covered` / `debt`；
  - 「red-first 证明」写删除型形态，含 `.mbti` 差异位置与三份探针在删除提交上的编译结果：只有 12 处 `[4015]`，另有 9 处由此引起的未用 `try` / `async` 警告（`evidence/cycle-5/07-holder-probes-on-deletion-tree.txt`）。
- `docs/escaped-defects/2026-12-20-action-context-atomic-writes-skip-downstream-propagation.md` 第 21 行改指 OOS-10。
- 只含 `ActionWriteContext` 格子的两份探针在删除提交上仍能编译，并仍红在原断言行（第 422 行；第 319、327 行；native 与 js 都是 4/4），见 `evidence/cycle-5/08-action-context-probes-on-deletion-tree.txt`。
- 台账正文沿用已锁定条目的写法，引用了任务目录路径与任务内编号（D-06、P-13、OOS-n、M-n）。`src` 下的代码、测试名、注释与三个提交的提交信息里没有这类词（下面的检索）。

**执行的验证命令与退出码**

| 命令 | 退出码 | 结果 |
|---|---|---|
| 父提交上只删四个方法：`moon check --deny-warn --target {native,js}` | 1 / 1 | 各 10 处 `[4015]`，位置相同 |
| 改写后：`moon check --deny-warn --target {native,js}` | 0 / 0 | — |
| `moon test --target {native,js}` 三个受影响文件与新文件 | 0 | 4 + 2 个测试通过（两个后端） |
| 新文件判别：临时去掉 `ActionWriteContext::update_fact` 的基线并入 | 2 | native、js 都失败于第 277 行，`Some(275) != Some(200)`；已还原 |
| `bash scripts/ci.sh`（HEAD `8f49655`，src 与 `0a81e35` 相同） | 0 | wasm-gc 82、native 840、js 807，失败 0；墙钟 184 秒（`evidence/cycle-5/06-ci-summary.txt`） |
| 模块之外的对照（D-08 形态，一次性 workspace，非交付物） | 1 / 0 | 调用四个方法：4 处 `[4015]`，位于攻击者代码第 12、13、21、22 行；只经 `dispatch` 的对照通过（`evidence/cycle-5/09-out-of-module-check.txt`） |
| 术语检索：`git diff b62855c HEAD -- src` 的新增行与三个提交信息，检索任务内编号、任务名 | — | 命中 0 |

**测试总数**：相对基线 82 / 839 / 806 变为 82 / 840 / 807。native 与 js 各多 1 个，是新增文件的 1 个测试块（`test-changes.md`「新增测试文件」）。没有减少。

**进度量**：`atomic-write-symbols-open` 本步实测 0。来源是八份非内部 `.mbti` 对这四个符号的检索（证据 05）。状态头未改动。

**留给验收者与主 agent 定的三件事**（不在本步「下一步要达成的结果」内，生产侧未改；`evidence/cycle-5/04-scope-baseline-state-without-writers.txt`）

1. `BusinessTransactionScope` 的私有字段 `tx_baseline_snapshots` 已没有写者，只剩初始化、读、clone/restore 与清空。剩余的读点在作用域直写方法 `update_fact`、`delete_fact` 里，M-06 删除作用域直写时会再裁一次；`with_savepoint` 与提交路径上的 clone/restore、清空不随 M-06 消失。
2. `with_savepoint` 的文档注释（`business_transaction.mbt` 第 610–613 行）仍说会恢复基线快照。
3. 测试块名「BusinessTransactionScope::with_savepoint … restores tx_baseline_snapshots」（`v21_bt_hooks_and_atomic_baseline_test.mbt`）不在人口内，按清单规则未改。

**向主 agent 提过的问题**：无。

**实际投入**：约 95 分钟墙钟，含三次完整门禁与一次模块之外的对照。

**下一步**：M-01 `待审`，请求按里程碑全部验收命令验收。
