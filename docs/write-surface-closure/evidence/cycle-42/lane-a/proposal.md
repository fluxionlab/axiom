# 工作者提案（第 42 圈 A 路，M-04 第 (4) 步）

- **执行者。** Claude Opus 5.5，新起。
- **工作位置。** 本路 worktree，分支 `claude/charming-noyce-71b73c-lane-a`，起点 `c8edb4e`。
- **提案的位置。** 按设计契约 1 C 类「工作者提案的位置」写在本文件。本路不写验收记录、`retro.md`、状态头与账本。

**提交。**
- `c3b0d89`：只含红测试 `src/async_computations/async_declared_target_test.mbt`（三个测试）。修复前的检出加这个提交即「只用旧接口的回归测试」的状态。
- `1b09462`：步提交（修复、第四个测试、`src/runtime/computation_handle_id_pinning_test.mbt`、`.mbti`）。台账条目的 `fix-commit`。
- `e364c6b`：台账条目、`population-additions.md` 四行、`test-changes.md` 两行、本目录的脚本与输出。
- `d2ccdf5`：门禁输出、F-15 处置说明、本文件与 `retro-entry.md` 的初稿。
- `4f36b1c`：顾问意见后补的一个测试（`computation_handle_id_pinning_test.mbt` 第四个块），只改这一个测试文件。
- 最后一个提交：变体重跑、F-15 清单 E 节、`4f36b1c` 上的 `ci.sh`、文档随之更新。
- 门禁、上溯、模块之外的攻击在 `1b09462` 上运行；`4f36b1c` 只加一个测试，`src/` 的非测试代码与 `.mbti` 与 `1b09462` 相同（`git diff --stat 1b09462 4f36b1c -- src` 只列这个测试文件）。变体与 `ci.sh` 在 `4f36b1c` 上重跑。

## 1. 修改的文件与条目

**步提交 `1b09462`**（`git diff --numstat c8edb4e 1b09462`）

- `src/runtime/protocol.mbt`（+71 −6）：
  - `ComputationRegistry` 加私有的平行数组 `needs_declaration`；`register_handle` 压入 `false`。
  - 新公开 `ComputationRegistry::register_declared_handle(Self, &ComputationHandle)`：压入 handle 与 `true`，不带能力参数。
  - 新公开 `schema_declares_async_computation_on(@core.Schema, String) -> Bool`：schema 有一条 `canonical_key()` 等于参数、且 `spec.async_config()` 为 `Some` 的绑定时为真。
  - `resolve_schema_handles`：`needs_declaration` 为真的项读一次 `target()`（`owned_copy`）与 `id()`，按上一函数对照，不符报 `RuntimeError::Unsupported`；符合时包成 `PinnedHandle`（与工厂一路同一个包装）。
  - `ComputationTarget::owned_copy` 由私有改为公开（引擎要用）。
  - 文档注释：`resolve_schema_handles`、`PinnedHandle`。
- `src/runtime/controller.mbt`（+13）：新公开 `Controller::register_declared_computation(Self, &ComputationHandle)`，转交 `register_declared_handle` 并标记调度器需重建。
- `src/async_computations/engine.mbt`（+29 −7）：
  - `register` 以 `owned_copy` 复制定义的目标后保存；
  - `attach` 去掉第 (3) 步的临时铸造，改调 `register_declared_computation`；
  - `handle_async_return` 在 `require_entry` 之后、开事务之前用 `schema_declares_async_computation_on` 对照定义的目标，不符报 `AsyncError::InvalidConfiguration`；
  - 文档注释：`attach`、`handle_async_return`。
- `src/runtime/pkg.generated.mbti`（+5）：恰为四个新符号各一行，另一行是空行。

```
+pub fn schema_declares_async_computation_on(@core.Schema, String) -> Bool
+pub fn ComputationRegistry::register_declared_handle(Self, &ComputationHandle) -> Unit
+pub fn ComputationTarget::owned_copy(Self) -> Self
+pub fn Controller::register_declared_computation(Self, &ComputationHandle) -> Unit
```

  其余八份非内部 `.mbti` 未变；根门面没有重导出它们。
- 新测试文件两个（`test-changes.md`「新增测试文件」两行）；runtime 包那个的第四个块在 `4f36b1c` 补。既有测试文件一个未改。

**文档（`e364c6b`）**
- `docs/escaped-defects/2026-12-22-async-definition-target-not-checked-against-schema.md`：新条目，`tier: full`、`mechanism: admission-policy`、`module: async_computations`、`lanes: contract`、`status: closed`、`fix-commit: 1b0946211e2d…`。按 P-13 不开 issue、不评论。同机制的条目连本条共 6 条，按缺陷协议第 5 节合并时在 PR 描述里点出。
- `population-additions.md`：HX-140 `Controller::register_declared_computation`、HX-141 `ComputationRegistry::register_declared_handle`、HX-142 `schema_declares_async_computation_on`、HX-143 `ComputationTarget::owned_copy`。归类栏都写「未归类」，依据栏写事实与裁定步（M-04 第 (8) 步，契约 1 B (5)「D-12 新增的四个符号」）。
- `test-changes.md`：只在「新增测试文件」表末加两行；锁定的划分、筛选表与第二类处置未改。
- `population.md`、`README.mbt.md` 未改。

**本目录**

| 文件 | 内容 |
|---|---|
| `01-red-native.txt`、`01-red-js.txt` | `escape-proof.sh --target native|js src/async_computations c8edb4e '*self-chosen target*'`，工作区处于 `c3b0d89` |
| `01-red-native-from-step-tree.txt` | 同一命令从步提交的树运行（同一结论） |
| `04-green-native.txt`、`04-green-js.txt` | 同上，以 `HEAD`（= `1b09462`）为参照 |
| `f15_lists.sh`、`02-f15-lists-c8edb4e.txt`、`02-f15-lists-1b09462.txt`、`02-f15-dispositions.md` | F-15 的三份清单的重新派生与新行处置 |
| `b7/` | 契约 1 B (7) 上溯（`evidence/cycle-38/lane-b/b7/trace.sh`）在两个提交上的输出，`compare.txt` 是比较 |
| `03-new-pub-lines-before-rows.txt`、`03-new-pub-lines.txt` | `06-new-pub-lines.sh 1b09462`，补行前（缺 4）与补行后（缺 0） |
| `mutations.sh`、`05-mutations.txt` | 修复与新测试的判别力：七个变体，在 `4f36b1c` 上 |
| `06-escape-proof-nearest-tests.txt` | 三条最近的现有测试在修复前的 escape-proof |
| `outsider_async.py`、`07-outsider-async-native.txt`、`07-outsider-async-js.txt` | 契约 1 A 类第 (6) 段在模块之外的运行，两个提交各一次 |
| `gates38-on-1b09462.txt`、`gates40-on-1b09462.txt`、`08-other-gates.txt` | 不得退化的门禁 |
| `ci.txt` | `ci.sh` 摘要 |

## 2. 验证命令与退出码

按验收记录 A 路「要成立的不变量与完成条件」的编号。

**第 1 条（先红后绿，台账，`id()`）。**
- 红：`bash scripts/escape-proof.sh --target native src/async_computations c8edb4e '*self-chosen target*'` → `Total tests: 3, passed: 0, failed: 3`、`ESCAPE-PROOF: red [test-failure]`；js 相同。三个失败都是 `(false, 1) != (true, 0)`：没有报错且 `Acct` 写入 1 行。
  - 修复提交没有改 async_computations 包里别的测试文件，新文件的第四个测试只用旧接口；所以从步提交的树直接运行得到同一结论（`01-red-native-from-step-tree.txt`），不需要第 (3) 步那样另建只含红测试的检出。
- 绿：同命令以 `HEAD` 为参照 → `3/3`、`ESCAPE-PROOF: green`；js 相同。
- 逃逸证明（在 `c3b0d89` 的临时检出上，native）：`entity-scope and relation-scope async lifecycle*`、`parallel worktree hygiene*`、`computation owner pinning*` 对 `c8edb4e` 都是 `ESCAPE-PROOF: green`。
- 台账条目见上。
- `id()`：`src/runtime/computation_handle_id_pinning_test.mbt` 用一个第一次被问 `id()` 报一个值、之后报另一个值的 handle，经 `Controller::register_declared_computation` 与经工厂各一个，断言 `Controller::resolved_handles()` 给出的 handle 两次 `id()` 都是解析时读到的值。用到本步新增的入口，不能作红测试；判别力见变体 M3、M4。
- 目标的复制：同文件第四个块（`4f36b1c`），handle 自报的属性数组在解析之后加长，解析出的目标不变。
- 调度器读到的就是这些测试观察的值：`Controller::resolved_handles()`（`controller.mbt:1517`）与调度器构造（`Controller::ensure_scheduler`，`:1845`–`:1846`）调用同一个 `resolve_schema_handles`（`02-f15-lists-1b09462.txt` E1 节）。
- 变体（`bash mutations.sh 4f36b1c <暂存目录>`，`05-mutations.txt`；五列依次是三个红测试、引擎副本、两个 `id()` 测试、非异步绑定被拒、按声明注册的目标在解析时复制）：
  - M0 不改：全部通过；
  - M1 按声明注册不对照 schema：红测试 2 个失败、非异步绑定 1 个失败；
  - M2 `handle_async_return` 不对照：红测试 1 个失败；
  - M3 `PinnedHandle::id` 转发给被包装的 handle：`id()` 测试 2 个失败；
  - M4 按声明注册对照但不钉住：`id()` 测试 1 个失败、目标复制 1 个失败；
  - M5 引擎不复制定义的目标：引擎副本 1 个失败；
  - M6 任何绑定都算（不看 `async_config`）：非异步绑定 1 个失败；
  - M7 按声明注册的 handle 钉住时不复制目标：目标复制 1 个失败。

**第 2 条（去掉 `attach` 的临时铸造）。**
- `src/async_computations/engine.mbt` 的 `attach` 不再出现 `Cap::mint()`；铸造点 359 → 358（`02-f15-lists-*.txt` B 节，原始检索与 B (7) 表都相等）。
- B (7) 上溯（`TMPDIR=<暂存目录> bash evidence/cycle-38/lane-b/b7/trace.sh <rev> b7/<rev> HEAD`，两次退出码 0）：`1b09462` 上两份人口文件里都找不到的公开函数只剩 `ManagedRuntime::close`、`Controller::build_source_map`；`AsyncComputationEngine::attach` 不再出现。减少的一处就是 `attach`（`b7/compare.txt`）。
- 模块之外（`python3 -B outsider_async.py <rev> native|js <暂存目录>`，`07-outsider-async-*.txt`），四段在 `c8edb4e` 与 `1b09462` 上：
  - 自选目标、经上下文写：`setup ok`、`Acct` 1 行 → `Unsupported(... no asynchronous computation binding ...)`、0 行；
  - 自选目标、经 `SyncEntityRecords`：同上；
  - 未挂接的引擎应用结果：`Applied`、1 行 → `InvalidConfiguration(...)`、0 行；
  - （只在 `1b09462`）模块之外的 handle 经 `register_declared_computation` 自报 `Acct`：`setup` 报错、0 行；对照，自报 `Shadow`（schema 在其上声明了异步绑定）：`setup ok`。

**第 3 条（F-15 的三份清单）。** `02-f15-dispositions.md`：
- handle 来源多一处 `push`（按声明注册，对照并钉住），加闸注册入口的非测试调用点 2 → 1；
- 铸造点 359 → 358，没有新增；
- 定属主的位置 14 行不变，其中引擎一行的来源现在是引擎自己的副本并先对照 schema；
- 签名含 `&ComputationHandle` 的行 27 → 29，新增两行是按声明注册的入口；
- E 节（顾问意见后补）：未经对照的原始列表 `registered_handles()` 的四个非测试读者不运行 handle、不定属主；调度器只经 `resolve_schema_handles` 取 handle。

**第 4 条（四个新符号进 `population-additions.md`）。** `06-new-pub-lines.sh 1b09462`：补行前 `MISSING` 4（正是四个新符号），补行后 0（`03-new-pub-lines*.txt`）。

**第 5 条（受波及的既有异步测试）。** 无。修复提交上 `ci.sh` 全部通过，没有既有测试需要补声明或改写；新写的测试不播种数据，不涉及 `TestWriter`。

**测试数与门禁。**
- `bash scripts/ci.sh` 在 `1b09462` 的干净树上：退出码 0，82 / 856 / 823；在 `4f36b1c` 上：退出码 0，82 / 857 / 824（`ci.txt` 两节）。相对 82 / 849 / 816 各加 8：新文件的 4 + 4 个测试，没有减少。
- `moon info && moon fmt` 之后 `src/` 无改动（`08-other-gates.txt` 末节）。
- 第 38 圈 `gates.sh 1b09462`：25 条退出码 0、1 条退出码 1。退出码 1 的一条与第 41 圈验收者的 `gates38-on-ef32873.txt` 同一条（已删的七个 `Controller` 方法的比较）。与该文件逐行比较，差别只有：提交号与暂存路径、本步改动的文件统计、四行新 `.mbti`、随之移动的行号、新增 pub 行 91 → 96、两个新测试文件。
- 第 40 圈 `gates.sh 1b09462`：31 条退出码都是 0。与第 41 圈工作者的 `gates40-on-7186421.txt` 比较，差别同上类。其中：
  - `move_compare.py` `OTHER 0`，`--mutate` `OTHER 1`；
  - `@kernel.Cap` 泄漏形式各 0；
  - `07-ungated-storage-symbols.sh` 0；
  - `evidence/cycle-34/outsider.py` 的副本两个目标 `cases 13 failures 0`；
  - `outsider_ts.py` 两个目标 `4/4 as expected`；
  - `06-new-pub-lines.sh` `MISSING` 0。
- `08-other-gates.txt`：
  - `body_cmp.py aefaae5 1b09462` 末行 `methods differing or unknown: 1`，唯一差异仍是 `delete_relation` 块尾一个空行；
  - `m04-initial.sh`：`distinct symbols 17; ungated 1`（TR-158，第 (6) 步处置）；
  - 第 41 圈验收者的 `outsider41.py`：两个目标 A1、A2 照旧在攻击者文件编译失败，`4/4 as expected`。

**进度量。** `ungated-plumbing`：`m04-initial.sh` 在 `1b09462` 上是 1，与上一圈相同。本步关闭的是 D-12 的路，不在这个量的 17 个符号里。

## 3. 实际投入

- 按提交时刻：派发提交 `c8edb4e` 01:25:07；红测试 `c3b0d89` 01:29:07；步提交 `1b09462` 01:32:08；台账与证据 `e364c6b` 01:41:29；最后一个提交见 `git log`。
- 机器时间较长的几项：`ci.sh` 两次（`1b09462`、`4f36b1c`）；escape-proof 共 8 次（红 3、绿 2、最近测试 3）；变体三轮（第一轮 M5 的正则没匹配上，修正后整轮重跑；顾问意见后加 M7 在 `4f36b1c` 上再跑一轮）；B (7) 上溯 2 次；模块之外的异步攻击 4 次（两个提交 × 两个目标）；第 38、40 圈 `gates.sh` 各 1 次；`outsider41.py` 两个目标。
- 改动规模：产品代码 3 个文件（`protocol.mbt` +71 −6，`controller.mbt` +13，`engine.mbt` +29 −7），`.mbti` 4 行，新测试文件 2 个（+238、+190）。

## 4. 下一步与请求

- **下一步。** 按设计第 6 节，A 路是 M-04 第 (5) 步（D-13：硬删除先红后绿），要等 B 路第 (2b) 步接受。
- **观察（不是请求）。**
  - `ComputationRegistry::registered_handles()` 返回未经对照的原始列表，含按声明注册、尚未对照的 handle。它在 `1b09462` 上的四个非测试读者（`02-f15-lists-1b09462.txt` E 节，`02-f15-dispositions.md` 第五节）只读、计数或判空，不运行 handle、不定属主；本步没有改。写在 HX-141 的依据里，供第 (8) 步裁定时参考。
  - `schema_declares_async_computation_on` 比较的是绑定的 `canonical_key()` 与 handle 目标的 `source_key()`。两者只在 `Properties` 有重复列名时不同（`source_key` 去重，`canonical_key` 只排序不去重）。handle 自报的列表有重复时，去重后等于声明即通过，钉住的列集合仍是声明的列集合；绑定一侧的列表有重复时，两个键不等，结果是拒绝。两种情形都不越出声明。
  - `schema_declares_async_computation_on` 只看 `resolved_bindings()`。实体、属性、关系、字典上的内联计算由 `Schema::compile` 展开成绑定（`src/core/compile.mbt:3704`–`:3770`，压入 `computation_bindings`）；`Schema::new` 委托给 `Schema::compile`（`src/core/schema.mbt:40`–`:65`）；`Schema` 是 `pub struct`，包外不能构造。所以内联声明的异步计算也在 `resolved_bindings()` 里，不会被误拒。
  - 第 41 圈「不阻塞的记录」第 1 条（`PinnedHandle::id()` 没有测试抓到）：本步的 `id()` 测试也覆盖工厂一路，变体 M3 被抓到。
- **向主 agent 提过的问题。** 无。
