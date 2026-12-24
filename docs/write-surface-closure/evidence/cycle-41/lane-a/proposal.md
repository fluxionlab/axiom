# 工作者提案（第 41 圈 A 路，M-04 第 (3) 步）

- **执行者。** Claude Opus 5.5，新起；本次运行中途上下文压缩过一次，压缩前后同一会话。
- **工作位置。** 本路 worktree，分支 `claude/charming-noyce-71b73c-lane-a`，起点 `85b5b54`。
- **提案的位置。** 按设计契约 1 C 类「工作者提案的位置」写在本文件。本路不写验收记录、`retro.md`、状态头与账本。

**提交。**
- `1691678`：只含红测试（两个新测试文件）与红证明的输出 `01-red-*.txt`。修复前的检出加这个提交即「只用旧接口的回归测试」的状态（缺陷协议第 4 节）。
- `7186421`：步提交（修复与夹具）。台账条目的 `fix-commit`。
- `2561ba4`：台账条目、`test-changes.md` 三处、本目录的脚本与输出。
- `e53625d`：本文件与 `retro-entry.md` 的初稿。
- `ef32873`（顾问之后）：夹具二的修正。`7186421` 上新建的 `FuzzJob` 行 `secret_token` 是空串（第 2 节第 3 条）；只改 `managed_effects_generative_fuzz_test.mbt`，附探针脚本与输出。
- 最后一个提交：`test-changes.md` 与台账条目的相应修正、新的反向比对输出、CI 复跑记录、本文件与 `retro-entry.md`。
- 门禁、上溯与模块之外的攻击在 `7186421` 上运行。`ef32873` 相对 `7186421` 只改一个测试文件（`git diff --stat 7186421 ef32873 -- src`：1 个文件，+8 −10），不涉及 `.mbti`、产品代码与铸造点。CI、反向比对与 `moon info && moon fmt` 在 `ef32873` 上重跑过。

## 1. 修改的文件与条目

**步提交 `7186421`**（`git diff --stat 85b5b54 7186421 -- src`，在 `gates40-on-7186421.txt`「commit」一节的同类命令里）

- `src/runtime/controller.mbt`：`Controller::register_computation` 加 `cap : @kernel.Cap` 参数并转交给 `register_handle`；文档注释写明它是没有声明的注册入口。
- `src/runtime/protocol.mbt`：
  - `ComputationRegistry::register_handle` 加 `_cap : @kernel.Cap` 参数（D-11 (i)）。
  - `build_handle_from_binding`（D-11 (ii)）：调用工厂之前取定声明（`target` 的副本；状态机还取 spec 的 `all_owned_properties()` 的副本），工厂收到 `target` 的另一份副本；原有的分派体改名为私有的 `build_handle_from_binding_unchecked`；随后读一次 `handle.target()`、复制，经私有的 `reported_target_is_declared` 对照：等于声明目标，或对状态机是同一记录上、每一列都属于绑定属性或 spec 拥有的属性的 `Properties`；否则 `RuntimeError::Unsupported`。返回模块私有的 `PinnedHandle`：`target()` 每次返回所钉副本的新拷贝，`id()` 返回首次读取时钉住的值，其余 11 个方法转发。
  - 私有的 `ComputationTarget::owned_copy`（`Properties` 复制属性数组，其余原样）；本步不公开（D-12 在第 (4) 步需要时再定），所以 `.mbti` 没有新增行。
  - `ComputationContext::new` 与 `with_owner_scope` 保存属主的 `owned_copy`（D-11 (iii)）。
- `src/async_computations/engine.mbt`：`attach` 以 `@kernel.Cap::mint()` 调用加闸的 `register_computation`（设计第 6 节 M-04 (3) 允许的一处临时铸造），加注释说明它由后续改动去掉。D-12 的部分（`register_declared_computation`、`register_declared_handle`、`needs_declaration`、`schema_declares_async_computation_on`、`handle_async_return` 的对照、引擎注册处的 `owned_copy`）没有放进本步。D-13 没有放进本步。
- `src/runtime/pkg.generated.mbti`：只改两行。

```
-pub fn ComputationRegistry::register_handle(Self, &ComputationHandle) -> Unit
+pub fn ComputationRegistry::register_handle(Self, @kernel.Cap, &ComputationHandle) -> Unit
-pub fn Controller::register_computation(Self, &ComputationHandle) -> Unit
+pub fn Controller::register_computation(Self, @kernel.Cap, &ComputationHandle) -> Unit
```

- 测试文件：20 个文件 85 处调用加 `@kernel.Cap::mint()`（脚本 `gate_call_sites.py`，再 `moon fmt`）；两个 F-10 夹具（夹具二在 `ef32873` 又改一次）；两个新测试文件。各测试包的 `moon.pkg` 已导入 `internal/kernel`，未改。逐项见 `test-changes.md`。

**文档（`2561ba4`）**
- `docs/escaped-defects/2026-12-22-computation-owner-from-handle-self-report.md`：新条目，`issue: #23`、`tier: full`、`mechanism: admission-policy`、`module: runtime`、`lanes: contract, wbtest`、`status: closed`、`fix-commit: 718642133fcb…`（即 `7186421`）。按 P-13 不开 issue、不评论。同机制的既有条目 4 条（`grep -l 'mechanism: admission-policy'`），按缺陷协议第 5 节应在 PR 描述里点出。
- `test-changes.md`：
  - 第一类加「M-04 第 (3) 步」一节（文件名单、记号、反向替换证据、R-07 第一个分支的检索）；
  - 第二类加「M-04 第 (3) 步：C2-65 与 D-11 点名的两个夹具（工作者处置，第 41 圈）」一节；「M-04 第 (2) 步」一节的处置一行后补一句指向它；
  - 「新增测试文件」加两行。
  - 锁定的 C1-001–C1-273、C2-01–C2-66 与筛选表未改。
- `population.md`、`population-additions.md` 未改。

**新增测试**（只用公开入口，不播种数据，所以不涉及 `TestWriter`）
- `src/runtime/computation_owner_pinning_test.mbt`：4 个攻击加 1 个对照（契约 1 A 类第 (5) 段的后四条）。
- `src/runtime/computation_owner_scope_wbtest.mbt`：`with_owner_scope` 的探针。

**本目录**

| 文件 | 内容 |
|---|---|
| `01-red-native.txt`、`01-red-js.txt` | `escape-proof.sh --target native|js src/runtime 85b5b54 'computation owner pinning*'`，在只含红测试的工作区上 |
| `03-green-native.txt`、`03-green-js.txt` | 同上，`HEAD`（= `7186421`） |
| `06-escape-proof-nearest-tests.txt` | 最近的三条现有测试在修复前的 escape-proof（在 `1691678` 的临时检出上运行） |
| `gate_call_sites.py`、`02-call-sites-rewritten.txt` | 85 处能力实参的改写脚本与逐处清单 |
| `outsider_registration.py`、`04-outsider-registration-{native,js}.txt`、`04-outsider-registration-prefix-native.txt` | 契约 1 A 类第 (5) 段「直接注册」：模块之外的编译失败对照，步提交与修复前各一份 |
| `05-progress-and-body-cmp.txt` | 进度量 `m04-initial.sh`（步提交与 `85b5b54`）；`body_cmp.py` |
| `07-owner-sites.txt` | 台账条目普查表的检索输出 |
| `b7/` | 契约 1 B (7) 上溯命令（`evidence/cycle-38/lane-b/b7/trace.sh`）在 `85b5b54` 与 `7186421` 上的输出，`compare.txt` 是两者的比较 |
| `rev-compare-ef32873.txt`、`rev-compare40-85b5b54.txt` | 契约 3 B 类与筛选表（第 40 圈的副本 `evidence/cycle-40/lane-a/rev_compare.py`，它接受 README 的第二类范围） |
| `rev-compare-7186421.txt`、`rev-compare-85b5b54.txt` | 同上，早先用第 39 圈脚本的输出（多报 README 的 37 块） |
| `fuzz_secret_probes.py`、`08-fuzz-secret-probes.txt` | 夹具二 `secret_token` 的两个探针（行值；Outbox 脱敏是否仍被走到），在 `85b5b54`、`7186421` 与 `ef32873` 的夹具上 |
| `gates40-on-7186421.txt`、`gates38-on-7186421.txt` | 第 40 圈与第 38 圈 `gates.sh` 在步提交上的输出 |
| `ci.txt` | CI 摘要（`7186421` 与 `ef32873` 各一次） |

## 2. 验证命令与退出码

按验收记录 A 路「要成立的不变量与完成条件」的编号。

**第 1 条（D-11 (i)）。**
- `.mbti` 差异只有上面两行（`gates40-on-7186421.txt`「.mbti lines changed」一节）。
- `python3 -B outsider_registration.py 7186421 native|js <暂存目录>`，退出码 0，各 `5 OK of 5`：
  - R1 `register_computation`、R2 `register_handle` 不带能力：`moon check` 退出码 1，报错 `[4014]`、`[4080]` 全在攻击者文件（第 56 行），其它位置 0；
  - R3 导入 `internal/kernel` 铸造：`Cannot import internal package`；
  - C1 同样两处调用、能力位置写 `panic()`：编译通过；C2 经工厂交出同一个 handle：编译通过。
- 同一脚本在 `85b5b54` 上：R1、R2 编译通过（攻击成立），C1 报 `[4080]`（`2 OK of 5`，`04-outsider-registration-prefix-native.txt`）。

**第 2 条（D-11 (ii)(iii)，先红后绿）。**
- 红：`bash scripts/escape-proof.sh --target native src/runtime 85b5b54 'computation owner pinning*'` → `Total tests: 6, passed: 1, failed: 5`、`ESCAPE-PROOF: red [test-failure]`；js 相同。5 个失败都在目标断言上（`1 != 0` 两处、`[name,note]` 对 `[name]` 两处、`accepted with target properties:Acct.[name,note]` 对 `rejected`），对照通过。
  - 这次运行时工作区处于 `1691678`（只含红测试）。从修复后的树直接运行同一命令得到的是 `red [compile-failure]`：脚本把该包的全部测试文件覆盖到修复前的检出上，而那些文件已经给加闸的入口传能力实参。复跑要先在暂存目录对 `1691678` 建临时检出，再在其中运行；步骤写在台账条目的红证明一行。
- 绿：同命令以 `HEAD` 为参照 → `Total tests: 6, passed: 6`、`ESCAPE-PROOF: green`；js 相同。
- 逃逸证明：在 `1691678` 的临时检出上，三条最近的现有测试对 `85b5b54` 都是 `ESCAPE-PROOF: green`（`06-escape-proof-nearest-tests.txt`）。临时检出在暂存目录，用完已 `git worktree remove`。
- 台账条目见上。

**第 3 条（夹具与第二类裁定）。**
- 写在 `test-changes.md` 第二类「M-04 第 (3) 步」一节：C2-65 分 4 组（加闸的 1 组「留在加闸的入口」、直写的 3 组「留在测试支撑入口」），两个夹具各「迁到交互派发（在原单元内）」。判断数 6。
- C2-65 的条件 (i)：`rev-compare-ef32873.txt` 筛选表 C2-65 一行两栏 yes；条件 (ii) 的路径与读码限定写在该节。D2、D3 的理由按各自断言保护的东西重写过（顾问指出原先「迁走会破坏 G 的条件 (i)」是为了保住另一组而定处置）。
- 两个夹具的断言未改，依据是反向比对的差异块位置：夹具一 1 块（基线 624），夹具二 13 块。基线上判定器 `ManagedEffectsOracle` 是 1161–2270、核对函数 `reconcile_all` 是 2551–2936，13 块都不在这两段里。`run_managed_effects_fuzz_seed` 里的块只在动作注册（基线 2373–2502）与驱动创建操作构造派发载荷处（2975–2994）。
- 反向比对的两个计数不是 0：`hunks outside listed class-2 ranges: 14`、`differing files without any class-2 unit: 1`（`rev-compare-ef32873.txt`；在 `85b5b54` 上都是 0）。14 块就是上面两个夹具的块，那 1 个文件是夹具二所在文件（它没有 C2 行）。原因是脚本只读 C2 行与既有补充单元，不读 `test-changes.md` 新写的「M-04 第 (3) 步」一节。逐块到单元的对应写在该节。
- 夹具二的 `secret_token`（顾问之后发现并修正）。
  - 问题：`7186421` 上状态机从派发载荷读 `secret_token`，但交互事件保存的载荷去掉了 `@secret` 列，状态机给新建的行写了空串。判定器不比较这一列，所以测试通过。
  - 探针 A（`fuzz_secret_probes.py`，`08-fuzz-secret-probes.txt`）：每次创建与重试之后读行、与判定器记下的值比较。
    - `85b5b54`：创建 394 次、重试 316 次都相同；
    - `7186421`：创建 394 次都不同（空串）；
    - `ef32873`：都相同。
  - 修正 `ef32873`：创建的载荷改带 `secret_tag`，状态机写 `tok-sec-<tag>`，与基线 `RetryFuzzJob` 的做法相同；交给判定器的值不变。
  - 探针 B：让 Outbox 不去掉 `@secret` 列与密值明文（只对建行事件，或对全部事件）。模糊测试在 `85b5b54` 与 `ef32873` 上都失败（exit 2）；不加探针的对照都通过。说明密值脱敏在改写后仍被走到。
  - 判定器与断言都没有改，所以本路认为设计 R-07「必须改断言才能通过→提请复评」的分支仍未触发。夹具二比原先多改了一处（驱动的创建载荷），交验收者判。
- 修复提交上未改夹具时，native 全量 849 个测试失败 5 个，都属于这两个夹具（`external_process_test.mbt` 2、`v2_managed_effects_pg_concurrency_test.mbt` 1、`managed_effects_generative_fuzz_test.mbt` 2）；夹具一补一行声明后前 3 个通过；夹具二改为状态机独占写四列后后 2 个通过。这次全量运行的日志在暂存目录，没有存进证据。

**第 4 条（B (7)）。**
- `TMPDIR=<暂存目录> bash evidence/cycle-38/lane-b/b7/trace.sh <rev> <输出目录> HEAD`，两次退出码 0。
- `7186421`：铸造点 359 = 原始检索 359；到达的公开函数 106，人口两份文件里都找不到的 3 个：`AsyncComputationEngine::attach`（`src/async_computations/engine.mbt:75`，铸造点 1）、`ManagedRuntime::close`、`Controller::build_source_map`。
- `85b5b54`：358 = 358；105 个，找不到的 2 个（后两个）。
- 两次之间铸造点只多 `attach` 一处，到达的公开函数只多 `attach`（`b7/compare.txt`；比较时去掉了行号）。`@kernel.Cap` 的其它出现形式 0，参数声明 65 → 67（两个加闸签名）。

**第 5 条（测试数）。**
- `bash scripts/ci.sh` 在 `7186421` 与 `ef32873` 的干净树上各一次，退出码都是 0，都是 82 / 849 / 816（`ci.txt`）。相对上一圈 82 / 843 / 810 各加 6，即两个新文件的 6 个测试；没有减少。

**进度量。** `bash evidence/cycle-34/acceptor/m04-initial.sh`：`85b5b54` 上 `ungated 3`，`7186421` 上 `ungated 1`，只剩 `ComputationContext::ensure_group_host_by_key (TR-158)`；SC-026、SC-031 两行 `gated`（`05-progress-and-body-cmp.txt`）。

**不得回退的门禁**（第 40 圈 `gates.sh` 在 `7186421` 上，31 条命令退出码都是 0，`gates40-on-7186421.txt`；与第 40 圈的 `gates.txt` 逐行比较，差别只有提交号、暂存路径、`git diff --stat` 的范围、上面两行签名，以及随之变化的计数：带 `@kernel.Cap` 的行 65 → 67、`Self, @kernel.Cap,` 54 → 56、新增 pub 行 89 → 91）
- `moon info && moon fmt`：工作树无改动（在 `ef32873` 上也一样）。
- G1 的九个符号：`deleted-lines-left=0`；`TestWriter` 七行与 `652d219` 上被删的七行 `identical-7`。
- `move_compare.py`：`OTHER 0`；`--mutate`：`OTHER 1`。`body_cmp.py aefaae5 7186421` 末行 `methods differing or unknown: 1`（与基准相同）。
- `@kernel.Cap` 五种泄漏形式各 0（`mbti_checks.sh`、`02-mbti-leak-checks.sh`）。
- `07-ungated-storage-symbols.sh`：0。
- `evidence/cycle-34/outsider.py` 的副本：native、js 各 `cases 13 failures 0`。`outsider_ts.py`：native、js 各 `4/4 as expected`。
- `06-new-pub-lines.sh 7186421`：MISSING 0。
- `population.md` 本路未改。
- 第 38 圈 `gates.sh` 在 `7186421` 上（`gates38-on-7186421.txt`）：25 条退出码 0、1 条退出码 1；退出码 1 的一条是 (v) 对已删除的七个 `Controller` 方法的比较，第 40 圈参照 `gates38-on-d9076f6.txt` 里同一条也是 1。其余差别与上面相同。

## 3. 实际投入

- 一次工作者运行，各提交的时刻见 `retro-entry.md`。机器时间较长的几项：`ci.sh` 两次；夹具二的探针 3 棵树共 7 次模糊测试运行；escape-proof 共 7 次（红 2、绿 2、逃逸证明 3）；`rev_compare.py` 4 次（第 39 圈脚本 2 次、第 40 圈副本 2 次）；B (7) 上溯 2 次；第 40、38 圈 `gates.sh` 各 1 次；模块之外的注册攻击 3 次（含一次因攻击者 handle 缺 trait 方法而重跑）。
- 改动规模：产品代码 3 个文件（`git diff --numstat 85b5b54 7186421`：`protocol.mbt` +195 −3，`controller.mbt` +6 −1，`engine.mbt` +7 −1），`.mbti` 2 行，测试文件 24 个。

## 4. 下一步与请求

- **下一步。** 按设计第 6 节，M-04 第 (4) 步（D-12：异步计算定义改经按 schema 对照的注册入口，`handle_async_return` 再对照一次，去掉本步 `attach` 里的临时铸造）。D-12 需要 `ComputationTarget::owned_copy` 时按 B (5) 决定是否公开。
- **观察（不是请求）。**
  - B (7) 上溯把 `AsyncComputationEngine::attach` 报为「两份人口文件里都没有的公开函数」。验收记录本步允许这一处临时铸造；本步没有给它补人口行，因为第 (4) 步就去掉这处铸造。是否需要临时补行，由验收者判。
  - 设计 F-10 写「86 处调用点由脚本改完」，本步测试里是 85 处，第 86 处是产品代码里的 `attach`。
  - 夹具二的改法不只是补声明：别的写者改由同一次派发里的状态机 handle 写入，驱动的创建载荷改带密值标签。逐项的等价理由与探针在 `test-changes.md` 与第 2 节第 3 条。断言与判定器未改。
  - 同一机制（`admission-policy`）在台账里已有 4 条。按缺陷协议第 5 节，合并时的 PR 描述应点出。
- **请验收者判定的问题：C2-65 一个单元里两种处置并存。**
  - 契约 3 C 类要 C2-65 在同一单元里，加闸的一组用「留在加闸的入口」，直写的各组用原有三种之一。
  - 「留在加闸的入口」的条件 (i) 要整个单元还原后与基线逐字节相同；直写的各组若迁到交互派发，单元就会改变。
  - 本路给 D2、D3 的处置（留在测试支撑入口）是按各自断言保护的东西定的，不是为了保住 (i)。但两者确实只能同时成立在「直写的各组不迁」这一边。
  - D3 断言里「上下文属主校验拒绝越权写」那一半，经派发到达的现有覆盖本路没有找到（检索与读过的文件列在 `test-changes.md` 该行）。若验收者认为这一半应经派发覆盖，需要另加一个经派发的测试，不改 C2-65。这超出本步范围，本路没有加。
- **向主 agent 提过的问题。** 无。
