# 工作者提案（第 53 圈 B 路，M-06 第 (1) 步与迁移的测试缺口）

本文件是改动与验证的索引。`E/` 指本目录。起点 `0ce7c06`。两组互不依赖，可以分别锁定。逐组的处置与理由只在 `test-changes.md`，本文件不写。

| 组 | 提交 | 产品代码 |
|---|---|---|
| 一、迁移的测试缺口（N-112 (4)） | `5264e96` | 没有改 |
| 二、M-06 第 (1) 步 | `29a0dd0`（删除与改写）、`da27db3`（登记与台账）、`8ff166b`（A8、A9 与对 `test-changes.md` 的更正） | `src/runtime/audit.mbt`、`src/runtime/business_transaction.mbt` |

第一组的变体输出 `E/migration-gaps/variants.txt` 在 `da27db3` 里。本文件与运行记录最后的修订在 `8ff166b` 之后的一个提交，只改文档。

`git diff --name-only 0ce7c06 HEAD -- src`：

- 第一组：`src/migration/computation_replaced_wbtest.mbt`、`src/migration/hard_delete_output_wbtest.mbt`。
- 第二组的产品代码：`src/runtime/audit.mbt`、`src/runtime/business_transaction.mbt`、`src/runtime/pkg.generated.mbti`。
- 第二组的测试：`src/insert_time_rsm_initial_state_write_api_test.mbt`、`src/now_ms_default_insert_paths_test.mbt`、`src/perceus_stress_test.mbt`、`src/runtime/v21_transactional_audit_test.mbt`、`src/v21_managed_worker_and_audit_facade_test.mbt`。

`git diff --name-only 29a0dd0 HEAD -- src` 为空，所以 `ci.sh` 与变体的结果适用于本分支顶端。

## 1. 迁移的测试缺口

依据：`evidence/cycle-53/lane-b-acceptor/acceptance.md`「不阻塞的记录」第 1、2 条。新增 5 个测试块，每块跑两库，native 与 js 都跑。

| 缺口 | 变体 | 测试块（`src/migration/`） |
|---|---|---|
| a 以整数给出 `_isDeleted_` | E1 | `hard_delete_output_wbtest.mbt` 225：`a rebuild takes the same values of _isDeleted_ for a deletion as the scheduler`。真、1、假、0、空五个值，三种目标，整体与分批；同一个值在运行期由调度器处理一次作对照 |
| b 第一次落到某个目标而决定是 `Unchanged` | F1 | `computation_replaced_wbtest.mbt` 349：`… leaves its state behind also when nothing is rebuilt`。全局项、实体、关系三种目标。其余目标不接受 `Unchanged`，见下 |
| c 记录读不懂 | F2、F3 | 同文件 729：`… whose account cannot be read makes no row`。五种写坏的内容，实体与关系；拒绝，行与状态都不变 |
| d 记录按 id 限定 | F9 | 同文件 770：`… deletes no row that a third one has an account of`。第三个计算的 id 取 `t:`、`tt`、`w` |
| e 含 `_isDeleted_` 的一组列，一行都不删或 diff 时算不出 | D3、D4 | `hard_delete_output_wbtest.mbt` 168：`a rebuild that deletes no row is asked for all the same, and goes on once approved`。清单里恰好一条、没有 id；没有批准就拒绝且库不变，批准后通过、列已写 |

- b 的范围：验收者的探针 `BG2` 里，单列、状态机、事件来源的行在 `Unchanged` 之下都报 `InvalidApprovedDiff`，走不到要测的分支；新建的全局项与已有的走同一处，取已有的。
- 变体：`python3 -I evidence/process-review-3/variants.py <工作副本> 5264e96 <暂存> E/migration-gaps/variants.json --trees 2`。变体的改法照抄 `lane-b-acceptor/variants/variants-own.json`。结果 `E/migration-gaps/variants.txt`：7 个全部被抓到，都在两个指定文件里，没有靠全量。
- 改正的两句：`evidence/cycle-53/lane-b/proposal.md` 第 4 节第 5 条；台账 `2026-12-22-migration-makes-rows-of-a-replaced-computation-again.md`「反方向」一条。改成 `BD1` 的实测。

## 2. M-06 第 (1) 步

### 2.1 人口（`class2-units-open` 的初值）

- **98 处调用，31 个单元；加 D-14 点名的测试块，共 32 个单元。** 初值 32。native 与 js 的报错位置逐行相同。
  - 命令：`git archive 0ce7c06 | tar -x -C <树>`；`python3 -I evidence/cycle-38/lane-a/census.py <树> m06 <native|js> <前缀>`；`python3 -I E/m06/units.py 0ce7c06 E/m06/sites-0ce7c06.tsv <输出目录>`。
  - 输出：`E/m06/sites-0ce7c06.tsv`、`rounds-0ce7c06.txt`、`units-0ce7c06/`。单元表在 `test-changes.md`「M-06 的单元」一节，M6-01 至 M6-32。
  - 按持有者：业务事务作用域 71，存储事务 16（含 `run_in_storage_transaction` 6），审计回调上下文 11。
  - 与基线 `e225a67` 比：103 处，差的 5 处都是 M-01 在 `v21_bt_hooks_and_atomic_baseline_test.mbt` 里去掉的 `update_fact`。
- **审计回调一组是 11 处调用、6 个单元**：M6-10、M6-12、M6-17、M6-24、M6-25、M6-29。设计第 6 节写 5 个单元，少算的是 M6-10（`itrsw_run`），它另外还调用业务事务作用域与存储事务的方法。
- **本步之后** `class2-units-open` = 27。命令：`grep '^| M6-[0-9]* | `src' docs/write-surface-closure/test-changes.md | awk -F'|' 'NF==12 {s=$(NF-1); gsub(/^ +| +$/,"",s); if (s !~ /^第/) o++} END {print o+0}'`。

### 2.2 裁定与判断数

- 裁定完的整单元 5 个：M6-12、M6-17、M6-24、M6-25、M6-29。M6-10 只裁定审计一组，留下的三组与归属写在 `test-changes.md`；共用状态核对过，也写在那里。
- 判断数 9：M6-10 计 1，M6-12 计 1，M6-17 计 1，M6-24 计 2，M6-25 计 3，M6-29 计 1。
- **分支 B5 的输入。** 整单元裁定完的 5 个单元 8 个判断，每单元 1.6。剩余单元 27（含 M6-04 与裁定了一组的 M6-10）：⌈27 × 1.6 ÷ 20⌉ = ⌈2.16⌉ = **3** 步。
  - 按机械代理算是 **5** 步：剩余 27 个单元的 `groups+`（被删调用与测试支撑入口的调用合起来，后面跟着断言的段数）合计 104；整单元裁定完的 5 个单元 9 个断言组得 8 个判断，104 × 8 ÷ 9 ≈ 92，⌈92 ÷ 20⌉ = 5。这 5 个单元的 `groups+` 合计只有 7（M6-12 的断言不在单元之内，代理为 0），所以它们比剩余单元小。剩余单元里只用业务事务作用域的 21 个占 91。

### 2.3 产品代码

- 删除 `TransactionalAuditContext::create_fact`、`create_facts_batch`。只供它们使用的私有字段 `tx`、`derived_guard`、`touched_secret_values`、`insert_clock_ms`，与内部函数的参数 `insert_clock_ms`，同一提交删除（D-14）；类型的说明改写为只读观察者，`tx_started_at_ms` 的说明去掉审计回调。
- `.mbti` 的差异只有 `src/runtime/pkg.generated.mbti` 两行删除（契约 1 B (2)）。

### 2.4 验证

| 命令 | 结果 |
|---|---|
| `moon test --target native` 与 `--target js`，改动的 5 个测试文件 | 43 / 43，两个目标 |
| `variants.py <工作副本> 29a0dd0 <暂存> E/m06/variants.json --trees 2` | A1–A9：8 个断言失败，A4 使测试程序中止（脚本记作 `CRASHED`，位置是 `src/runtime/v21_transactional_audit_test.mbt` 773 取旧记录处）。没有靠全量。A8、A9 在前七个跑完之后补，单独跑。各变体落在哪一条断言：`E/m06/variants.txt` 末尾 |
| `rev_compare.py`（`evidence/cycle-51/lane-b/`）在 `0ce7c06` 与 `29a0dd0` 上 | 5 个文件在 `0ce7c06` 上还原后与基线相同，在 `29a0dd0` 上不同（`E/m06/rev-compare.txt`） |
| `python3 -I E/m06/hunks.py 0ce7c06 29a0dd0 <5 个文件>` | 48 段差异都落在 `test-changes.md` 所列的行范围里（`E/m06/hunks.txt`） |
| H-4 的台账 | `closed`，`fix-commit` 为 `29a0dd0`；`.mbti` 差异、同类持有者、探针在修复提交上只剩 2 处 `[4015]`：`E/m06/h4-deletion.txt` |
| `bash scripts/ci.sh`（两组之后，一次） | 在 `da27db3` 上（`src/` 同 `29a0dd0`）：退出码 0，91 / 1175 / 1142（`E/ci.txt`）。起点 91 / 1172 / 1139，两组合计加 5 减 2 |

## 3. 要登记账本的内容

1. **M-06 的初值与审计一组的单元数。** `class2-units-open` 初值 32，现在 27；审计回调一组是 6 个单元，不是 5 个。
2. **B5 的结果，请主 agent 定**：按设计写的公式（每单元判断数）是 3 步；按断言组的代理是 5 步。校准的 5 个单元比剩余单元小，按 3 步切，业务事务作用域的第一步很可能超过 P-20 的 20 个判断。建议按 5 步排，或按 `units.tsv` 的 `groups+` 切批。
3. **`rev_compare.py` 不认识 M-06 的单元表**：它按 M-05 的编号与 M-01 的三个单元读范围，所以本步的差异在它那里报作范围之外；本步用 `E/m06/hunks.py` 按本节所列范围核对。后面的 M-06 各步要沿用其中之一。
4. **处置清单里待落地的前提。** `population.md` 的 TR-098、TR-099 处置为删除，已在 `29a0dd0` 落地；HX-058 的前提是这两行删除。没有改 `population.md`。
5. **单元之外的改动。** 裁定连带改了 12 处声明或注释（schema 里只供审计行使用的实体与交互、两个观察函数、测试块的名字、注释），列在 `test-changes.md` 的第二张表。契约 3 B 类写的是「差异落在所列第二类单元的行范围内」，这 12 处是按所列范围放行，请核对这一读法。
6. **「不涉及写权限」**：本步没有这样的登记项。
