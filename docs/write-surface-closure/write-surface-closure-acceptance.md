# 验收记录

本文件每圈由验收者覆盖写入。本版是第 36 圈（2026-12-21），单路，M-04 第 (2) 步。第 35 圈的验收记录在 `3f02809` 的本文件，下文称「上一版记录」。按设计契约 1 C 类「工作者提案的位置」，本圈的工作者提案在 `evidence/cycle-36/proposal.md`，本文件不保留提案段。

第 36 圈验收者，Claude Opus 5.5 high（新起）。
- **核验对象。** 任务分支 `b856eaa`，在本角色暂存子目录的干净克隆上核验；`src/` 与 `README.mbt.md` 与步提交 `f1e0dd4` 相同。
  - 提交号按读入步骤第 1 步取得：`P` = `c78d7a9`（只改 `retro.md` 与 `evidence/cycle-36/proposal.md`），`Q` = `3f02809`；`$Q..$P^` 中改 `src/` 或 `README.mbt.md` 的只有步提交 `f1e0dd4`，父提交 `902f660`。证据提交 `00e3547`、`7d3fc67`；`b856eaa` 是主 agent 的派发记录，只改 `retro.md` 与 `evidence/process-review-2/`。步提交不改验收记录。
- **读序（如实记录）。**
  - 判据取自上一版记录「下一步要达成的结果」、设计 D-04、R-07（第 179 行）、契约 1 B (3)(4)(5)(7)、A 类第 (5) 段、契约 3 B 类与 C 类。
  - 取提交号时用了 `git log --format='%h %ci %s'` 与 `git diff --name-only <提交>^ <提交>`，看到了工作者提交的标题（其中一条写着「R-07 judgment under the narrower reading」）与文件名 `r07-branch-1.md`，没有看到内容。读入步骤对裁定步禁止这一写法；本步是代码步，但 R-07 的判定是语义判断，所以记下。
  - 然后读了步提交的源码与 `.mbti` 差异，跑了 `ci.sh`、`m04-initial.sh`，在步提交的源码上自己列了两个符号的 21 处测试调用并逐处判定，写成 `evidence/cycle-36/acceptor/01-r07-independent.md`，单独提交为 `3789bba`。
  - 之后才打开 `r07-branch-1.md`、`test-changes.md` 的差异、`proposal.md` 与本圈 `retro.md` 条目；`gates.sh` 与各模块之外的对照在此之后运行。这些都是确定性命令，结果不依赖读者。
- **本圈输出**在 `evidence/cycle-36/acceptor/`：
  - `01-r07-independent.md` 是读工作者材料之前写下的 R-07 判定；
  - `outsider-own.py` 是本角色自写的模块之外的对照，输出在 `03-outsider-own.txt`；
  - `02-checks.txt` 是其余命令与输出。

**结论：提请复评。M-04 仍为 `开放`；第 (2) 步要成立的结果全部成立。**
- 两个符号在 `.mbti` 中的签名都带 `@kernel.Cap`；`.mbti` 的差异只有这 2 行。
- `m04-initial.sh` 在 `f1e0dd4` 上输出 `ungated 3`（`902f660` 上 5）。
- 「门禁」一节的「不得退化」全部成立；`ci.sh` 退出码 0，测试数 82 / 842 / 809，未变。
- R-07 第一个分支：本角色的独立判定与工作者逐处一致，触发 1 个单元，不触发 20 处。
- **提请复评的原因。** 触发的单元按分支转入了第二类，但契约 3 C 类的三种处置（迁到交互派发、留在测试支撑入口、随写面删除）都是对被删除符号写的。对只加闸、没有删除的符号，三种都不逐字适用，所以 `test-changes.md` 里这一行的处置写「待独立评审」。要补这项处置，就得改契约，这是冻结项（任务文件「何时复评」情形③）。工作者的提案第 10 条也请复评裁定。M-04 第 (3) 步的两个符号在根包测试里还有 13 处调用（`register_computation(` 8 处、`register_handle(` 5 处，`02-checks.txt` 末节），所以这条口径最好在第 (3) 步之前定下来。主 agent 已把第 37 圈的评审排在第 (2a) 步之前（账本 N-50），本项可以并入那次评审。

**对上一圈三条预期的核对：**
1. 「`m04-initial.sh` 的输出由 5 变为 3」：**命中**（`02-checks.txt`「m04-initial.sh」一节）。
2. 「`ci.sh` 退出码 0；测试数若有变化，逐个说明」：**命中**，退出码 0，82 / 842 / 809，没有变化。
3. 「首验接受」：**未命中**。本步要成立的结果都成立，没有退回；结论是「提请复评」，原因是 R-07 分支在本步第一次触发，暴露了契约 3 C 类的措辞缺口。这条预期没有考虑到这种情况。

**预计投入**：工作者 30–60 分钟，实际约 19 分钟（主 agent 派发记录里执行环境报告的墙钟）。验收者 30–50 分钟，实际约 25 分钟（派发提交 21:01 到本圈最后一次提交；`ci.sh` 在干净克隆上 21:02:47–21:05:27，约 2 分 40 秒）。两侧都低于预计，前两条预期命中。

## 未闭合缺陷

本圈没有实现缺陷，也没有阻塞的卡片。

### 已核验并锁定保留的条目

- 第 35 圈及以前锁定的照旧，以上一版记录为准。本步不改 `population.md`、`population-additions.md` 与 `evidence/cycle-6/`（`regen.sh f1e0dd4` 逐字节相同，违反 0）。
- 本步不是裁定步，没有新锁定的人口行。
- `test-changes.md` 第一类「M-04 第 (2) 步」一节：11 个文件、21 处，与本角色按文件列出的调用处一致（`01-r07-independent.md` 的表）。
- R-07 第一个分支对这两个符号的判定：21 处逐处锁定（`evidence/cycle-36/r07-branch-1.md` 与 `01-r07-independent.md` 一致）。

### 未完成（不是缺陷）

1. **第二类单元 `run_computation_context_encapsulation_negative_suite`（根包 `src/v2_patch_and_rsm_contracts_test.mbt`）的处置。** 它在 `test-changes.md` 第二类「M-04 第 (2) 步」一节登记了单元、行范围、调用位置与涉及的断言组，处置写「待独立评审」。处置要等复评给出口径，见「下一步要达成的结果」。
   - 本角色对照基线 `e225a67` 原文的看法：基线上这一支（`forbid_non_internal_dict`）断言 `Custom` 回调以非 `__axiom_` 键调用 `set_internal_state` 时派发报 `DerivedFieldWriteForbidden`，并且 `user_namespace_key` 没有值。
   - 加闸以后，应用的回调已经调不到这个方法，`03-outsider-own.txt` 显示模块之外编译失败。但这项校验（`require_internal_state_key`，`src/runtime/protocol.mbt:444`）仍是内核方法的行为，内建计算经 `agg_common.mbt` 的 `set_internal_state_in_tx` 走到它。
   - 在本树的测试与可执行文档里，它是唯一断言这项校验会拒绝的单元：另外三个受同一校验的方法在测试里没有调用，`set_internal_state` 其余 7 处测试调用的键都以 `__axiom_` 开头。
   - 本步只给它加了一个能力实参，断言未改，反向还原后与基线逐字节相同。这个看法不替复评定口径。

### 不阻塞的记录

1. **新增铸造点 8 处。** 非测试、非内部源码中的铸造实参由 350 增到 358（`02-checks.txt`「contract 1 B (7)」一节与末节）。
   - 此前不是铸造点、本步才成为铸造点的函数有两个：
     - 公开的 `ScopedSequenceHandle::reserve_sequence_range`，人口行 TR-071，M-04 末；
     - 私有的 `set_internal_state_in_tx`（`agg_common.mbt:2922`），被 `agg_common`、`extremum`、`keyed_projection`、`real_time`、`state_machine`、`transform` 里的 14 处调用。
   - 契约 1 B (7) 要求：从每个铸造点上溯到的最近一个不带能力参数的公开函数，都要在人口里有一行。上一版记录第 5 条已经把这次上溯交给 M-04 第 3 步与 M-07 的派生（`population.md` 第 917 行）。本条只补上这次新增的两个起点，本角色没有逐个上溯。
2. **内部字典状态在本步之后还没有关完。** 同一类型上受同一校验的 `lock_internal_state`、`atomic_compare_and_set_internal_state`、`atomic_increment_internal_state`（TR-146、TR-148、TR-149）仍是公开的，也不带能力参数。按设计第 6 节，它们在第 (2a) 步读清写入对象，判为加闸的在第 (6) 步处置；本步不包括它们。
   - 步提交 `f1e0dd4` 的提交说明写了「code outside the module can no longer … write internal dictionary state」，这句说多了。工作者在提案第 9 条已经指出，提交未改写。
   - REQ-11 与提交信息有关的只是术语，这一句不涉及术语，只记下供 M-07 写 PR 描述时注意。
3. **文档注释。** 两个符号的文档注释没有提到能力参数，与上一版记录第 2 条同类，由 M-07 处理（REQ-08）。
4. **单元名称。** 触发的单元的测试名是「unauthorized writes from Property and Entity Custom callbacks raise DerivedFieldWriteForbidden」。对 `set_internal_state` 这一支，应用一侧现在是编译期就失败，不再是运行期报错。名称怎样处理随上面的处置一起定。

## 根因与范围

本圈没有缺陷，不需要逃逸证明与同类普查。下面是对抗性核对的范围与逐条结果。

**判据。**
- 上一版记录「下一步要达成的结果」第 1–6 条与完成条件；
- 设计 D-04、R-07；契约 1 B (3)(4)(5)(7)、A 类第 (5) 段；契约 3 B 类第 1、2 条与 C 类。

**逐条结果：**
1. **两个符号加闸。成立。**
   - `git diff 902f660 f1e0dd4` 对全部 `pkg.generated.mbti` 只有 `src/runtime/pkg.generated.mbti` 的 2 行，每行多一个 `@kernel.Cap`，没有新增或删除的公开符号。
   - `ComputationContext` 的字段除 `now_ms` 外都是 `priv`，模块之外不能用结构体字面量构造它。
   - TR-158、TR-145、TR-146、TR-148、TR-149、TR-163 未动，与要求一致。
2. **契约 1 A 类第 (5) 段「经 `ComputationContext::new` 自带属主」与 `set_internal_state`。成立。** 本角色自写 4 条攻击（`outsider-own.py`）：自选属主构造后经 `create_owned_entity` 写、不带属主构造、对持有的上下文调用 `set_internal_state`（方法调用与限定调用两种写法）。
   - 在 `f1e0dd4` 上，native、js 各 4 条 `moon check` 失败，报错都在攻击者文件里，别处 0。只经 `Controller::dispatch` 的对照能编译。
   - 把能力的位置换成 `panic()`，4 条都能编译。
   - 在 `902f660` 上，4 条都能编译。
   - 工作者的 `outsider-m04-2.py` 另在 `902f660` 上跑通了运行期写入，与本角色的编译期结果一致。
3. **契约 1 B (4)(5)(7) 第三款。成立。**
   - 本角色在干净克隆上运行 `evidence/cycle-36/gates.sh f1e0dd4`，输出除 HEAD 一行外与工作者的 `gates.txt` 逐字节相同（`02-checks.txt`）。
   - 五种泄漏形态都为 0，`src/internal/kernel` 的公开面只有 `Cap` 与 `Cap::mint()`。
   - `06-new-pub-lines.sh` 缺失 0，两行改动的签名对到 HX-052（与 SC-010 同符号）与 TR-147。
   - `kernel.Cap` 共 423 行：参数声明 65，铸造实参 358，两者以外 0。
4. **契约 3 B 类。成立。**
   - `05-reverse-compare.sh f1e0dd4`：自 `e225a67` 起改动或新增的文件 99 个，相同 93，与基线不同 3，新增 3。
   - 与第 28 圈 A 路相比只多了一个相同的文件 `src/runtime/runtime_test.mbt`，它在本步第一次被改动。
   - 本步改的 11 个测试文件都在相同的 93 个里，含触发 R-07 的那个文件。
5. **R-07 第一个分支的判定（第 6 条）。成立，且与本角色的独立判定一致。**
   - 「内核之外的包」两个人都取窄义（七个子包是内核，根包不是），并写明了宽义下分支在仓库内不可能触发。
   - 触发与不触发的逐处结论、单元、是否在回调之内、角色，两份逐行相同。
   - 触发的单元已转入第二类并登记事实；处置见「未完成」第 1 条。
6. **「不得退化」。全部成立**（`02-checks.txt`）：
   - `ci.sh` 退出码 0，82 / 842 / 809；`moon info && moon fmt` 之后工作树无差异；
   - `.mbti` 中 `atomic_*` 与 `set_blob_store` 为 0；`07-ungated-storage-symbols.sh` 为 0；D-20 (i) 的签名在；
   - `carry.py` 后 `b23.py`：54 行 OK、失败 0，B (3a) 4 行失败 0；
   - `regen.sh f1e0dd4` 逐字节相同，违反 0；
   - 下列对照从只改了暂存路径的副本运行，在 `f1e0dd4` 的两个目标上都符合预期：
     - `evidence/cycle-34/outsider.py`：13 例，失败 0；
     - `evidence/cycle-35/outsider-m04.py`：6 例，失败 0；
     - `evidence/cycle-35/acceptor/outsider-own.py`：13/13；
     - `evidence/cycle-28/lane-a/04-outsider.sh`：5 条攻击失败，只读入口的对照能编译。
7. **工作者的提案。** 读过，与上面各项的取数一致。偏离只有一项：沿用的脚本从只改暂存路径的副本运行。它不改变判据与比较对象，目的仍被满足。

**没有重跑的：**
- `evidence/cycle-29/run.sh d8989bb`：输入都是固定提交，脚本自 `902f660` 起未改，结果不随本步变化；
- 七份探针：探针源码不含这两个符号的名字，工作者的运行（`evidence/cycle-36/probes.txt`）与第 35 圈相同。

## 下一步要达成的结果

**下一步是运行期复评**（任务文件「何时复评」情形③：需要改冻结项中的契约 3 C 类）。可以并入主 agent 排在第 37 圈、M-04 第 (2a) 步之前的评审（账本 N-50）。

**要复评裁定的是：**
1. R-07 第一个分支触发的单元怎样写处置。这类单元的符号只加闸、没有删除，契约 3 C 类的三种处置都是对被删除的符号写的。要裁定的有三项：
   - 这类单元的处置集合与判据，写进契约 3 C 类或 R-07；
   - 由谁、在哪一步按它裁定 `run_computation_context_encapsulation_negative_suite`，即 `test-changes.md` 第二类里处置为「待独立评审」的一行；
   - 第 (3) 步的两个符号（`Controller::register_computation`、`ComputationRegistry::register_handle`）在根包测试里共 13 处调用，R-07 第一个分支在第 (3) 步照同一口径判定。
2. 「内核之外的包」的所指写进 R-07，免得每一步重新解释：本圈工作者与验收者都取窄义，即根包在内核之外。

**恢复点：** M-04 `开放`。第 (1)(2) 步的结果已成立，`ungated-plumbing` 为 3。按设计第 6 节，下一步是第 (2a) 步首批（6 个写声明，另交 D-19 P1 的一次试跑），其后是第 (3) 步，剩下的加闸符号由第 (3)(6) 步处理。

**下一圈的预期**（复评一圈）：
1. 契约 3 C 类或 R-07 写出了加闸符号的第二类单元的处置集合与判据，并指定了裁定上述单元的步。
2. R-07 写明了「内核之外的包」的所指。

**预计投入**：独立评审一次。本项是一处契约措辞，加一个单元的口径，并入 N-50 的那次评审只增加很小的一部分。

## 门禁

- **不得退化**（M-04 各步的提交上）：
  - `bash scripts/ci.sh` 退出码 0，测试数 82 / 842 / 809；有变化的须逐个说明；
  - `moon info && moon fmt` 之后工作树无差异；
  - `.mbti` 中 `Controller::atomic_*`、`BusinessTransactionScope::atomic_*`、`set_blob_store` 为 0；
  - 已加闸的签名都含 `@kernel.Cap`，含第 (1) 步的 12 个与本步的 `ComputationContext::new`、`ComputationContext::set_internal_state`；`07-ungated-storage-symbols.sh` 为 0；
  - `src/internal/kernel` 的公开面只有 `Cap` 与 `Cap::mint()`；`@kernel.Cap` 不出现在回调参数里；
  - D-20 (i) 的签名；
  - 契约 1 B (2)–(5) 对已落地的行成立（`evidence/cycle-34/b23.py` 对 M-03 的 54 行与 B (3a) 的 4 行）；
  - 新公开符号登记在 `population-additions.md`；
  - `population.md` 只经生成器改写：`regen.sh <提交> <目录>` 逐字节相同，`disposition.py check` 违反 0；
  - `evidence/cycle-29/run.sh d8989bb` 的输出与第 29 圈锁定的逐字节相同；
  - 契约 1 A 类第 (1)(2)(3) 段：`evidence/cycle-34/outsider.py`、`evidence/cycle-28/lane-a/04-outsider.sh`，两个目标；
  - 契约 1 A 类第 (5) 段已落地的各条：`evidence/cycle-35/outsider-m04.py`、`evidence/cycle-35/acceptor/outsider-own.py`、`evidence/cycle-36/outsider-m04-2.py`、`evidence/cycle-36/acceptor/outsider-own.py`，两个目标；
  - 写死了别的角色暂存路径的脚本，从只改该路径的副本运行。
- **当前应红：**
  - `m04-initial.sh` 报出的 3 个符号（`ComputationContext::ensure_group_host_by_key`、`ComputationRegistry::register_handle`、`Controller::register_computation`）不带 `@kernel.Cap`。
  - 七份探针：照 `evidence/cycle-36/probes.txt`，与第 35 圈相同。
- **完成应绿：**
  - 复评的两项裁定（上文）；
  - M-04 其余各步到 M-07：照设计第 6 节。
