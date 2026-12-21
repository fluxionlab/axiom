# 验收记录

本文件每圈由验收者覆盖写入。本版是第 35 圈（2026-12-21），单路，M-04 第 (1) 步。第 34 圈的验收记录在 `ade9da0` 的本文件，下文称「上一版记录」。按设计契约 1 C 类「工作者提案的位置」，本圈的工作者提案在 `evidence/cycle-35/proposal.md`，本文件不保留提案段。

第 35 圈验收者，Claude Opus 5.5 high（新起）。
- **核验对象。** 任务分支 `873c57d`，在本角色暂存子目录的干净克隆上核验；`src/` 与 `README.mbt.md` 与步提交 `6d24f13` 相同。
  - 步提交 `6d24f13`（产品代码与测试），父提交 `777da16`；证据提交 `6cae520`、`2cf7a91`；提案提交 `f75911a`，只改 `retro.md` 与 `evidence/cycle-35/proposal.md`；其后的 `873c57d` 是主 agent 的派发记录，只改 `retro.md`。
  - 提交号按读入步骤第 1 步取得：`P` = `f75911a`，`Q` = `ade9da0`，`$Q..$P^` 中改 `src/` 或 `README.mbt.md` 的只有 `6d24f13`。
- **读序（如实记录）。** 本步是编译器驱动的代码步，不是裁定步，读入步骤的独立裁定提交不适用。实际顺序：
  - 判据从上一版记录「下一步要达成的结果」、设计契约 1 B (3)(4)(5)、A 类第 (5) 段、契约 3 B 类与 D-04 取得；
  - 然后读了步提交的源码差异与 `.mbti` 差异，运行 `ci.sh`、自写的模块之外的攻击、`m04-initial.sh`、反向还原、B (5) 与 `.mbti` 各项检查；
  - 在打开提案之前读了 `test-changes.md` 的差异（工作者写的第一类一节）；
  - 打开 `proposal.md` 时，`cycle-29/run.sh` 与两份沿用的模块之外的对照还在后台运行；`carry.py` 与 `b23.py` 在读提案之后运行，调用方式取自工作者的 `gates.sh`（与第 34 圈 `gates.sh` 的写法相同）。
  - 这些后读后跑的项都是确定性命令，结果不依赖读者；`.mbti`、攻击与反向还原这几项判据性结论在读工作者材料之前已经得出。
- **本圈输出**在 `evidence/cycle-35/acceptor/`：
  - `outsider-own.py` 是本角色自写的模块之外的对照，输出在 `01-outsider-own.txt`；
  - `02-checks.txt` 是其余命令与输出。

**结论：接受。M-04 仍为 `开放`。**
- 12 个符号在 `.mbti` 中的签名都带 `@kernel.Cap`；`.mbti` 的差异只有这 12 行。
- `m04-initial.sh` 在 `6d24f13` 上输出 `ungated 5`（`777da16` 上 17）。
- 「门禁」一节的「不得退化」全部成立；`ci.sh` 退出码 0，测试数 82 / 842 / 809，未变。

**对上一圈三条预期的核对：**
1. 「`m04-initial.sh` 的输出由 17 变为 5」：**命中**（`02-checks.txt`「m04-initial.sh」一节）。
2. 「`ci.sh` 退出码 0；测试数若有变化，逐个说明」：**命中**，退出码 0，82 / 842 / 809，没有变化。
3. 「首验接受」：**命中**。

**预计投入**：工作者 50–80 分钟，实际约 26 分钟（主 agent 派发记录里执行环境报告的墙钟）。验收者 35–55 分钟，实际约 20 分钟（派发提交 20:21 到本圈最后一次提交，见该提交时刻；`ci.sh`、`cycle-29/run.sh` 与沿用的模块之外的对照在后台运行，`ci.sh` 的用时未取得）。两侧都低于预计，主要预期全部命中；本步的调用点由脚本按编译器报错补齐，比按 M-03 第 (1) 步估的快。

## 未闭合缺陷

本圈没有实现缺陷，也没有阻塞的卡片。

### 已核验并锁定保留的条目

- 第 34 圈及以前锁定的照旧，以上一版记录为准。本步不改 `population.md`、`population-additions.md` 与 `evidence/cycle-6/`（`git diff --quiet 777da16 873c57d` 对这三处成立；`regen.sh 873c57d` 逐字节相同，违反 0）。
- 本步不是裁定步，没有新锁定的人口行。
- `test-changes.md` 第一类「M-04 第 (1) 步」一节：7 个文件、39 处，与本角色按文件数出的 `@kernel.Cap::mint()` 增量一致（3、3、12、13、4、3、1）。

### 未完成（不是缺陷）

无。M-04 的其余步照设计第 6 节。

### 不阻塞的记录

1. **「当前应红」的七份探针中有一份多了报错。** `evidence/cycle-3/atomic_write_unowned_global_key_downstream_probe_test.mbt.txt` 的正对照在第 183、206 行调用 `run_in_retryable_framework_transaction` 与 `propagate_mutations_in_tx`，本步加闸后这两处多出 5 个报错；原有报错（188、189、260、265、273、278）不变，探针仍是红的。其余六份探针不含这 12 个符号的名字。工作者的运行在 `evidence/cycle-35/probes.txt`，本角色核对了这两行的源码与按名字的检索。「门禁」一节的「当前应红」据此改写。
2. **文档注释。** 12 个符号的文档注释没有提到能力参数；M-03 的 `Controller::storage` 写了，`Controller::driver` 没有写。REQ-08「公开接口文档注释与实际行为一致」由 M-07 处理，这里只记下供 M-07 一并核对。
3. **HX-117 的前提。** `Controller::initialize_scheduler_only` 向模块之外返回内核建的 `Scheduler`。本角色只测了：在模块之外对它返回的调度器调用 `propagate`、`propagate_with_async_hooks`、`initialize_all`、`initialize_all_with_async_hooks` 四条，不给能力参数时 `moon check` 失败。HX-117 在附录 H 为「M-04 末」，未锁定，届时在当时的树上裁定，本条不替它下结论。
4. **R-07 第一个分支（「归类为加闸的方法在内核之外的包的测试回调里被用作被测对象→转入第二类裁定」）。不触发。**
   - 判的是分支条件本身：本步改的 39 处测试调用，分属 `runtime` 2 个文件、`computations` 4 个、`async_computations` 1 个（`02-checks.txt` 末节），没有一处在根包、`migration` 或其它包里；三个包都是 D-04 所说「内核跨包管道」的调用方所在的包。条件中的「内核之外的包」不成立。
   - 这些单元按契约 3 B 类第 2 条反向还原后与基线逐字节相同，断言未动。
   - R-07 要的「M-04 第 1 步实测调用点」：82 处，非测试 43（本角色数非测试、非内部源码的铸造点 307 → 350）、测试 39。
   - **下一步更可能触发。** `ComputationContext::new` 与 `set_internal_state` 在根包的两个测试文件里有调用（`src/vertical_spine_e2e_test.mbt` 3 行、`src/v2_patch_and_rsm_contracts_test.mbt` 1 行），`set_internal_state` 在 `async_computations`、`runtime` 的测试里可能出现在 handle 实现内（`02-checks.txt` 末节）。所以本条写进了「下一步要达成的结果」。`README.mbt.md` 两个名字都没有出现。
5. **铸造点增加 43 处，其中一处是新的一种。**
   - 42 处给已有的、对加闸函数的调用加实参。`Controller::ensure_scheduler` 一处是为构造函数 `Scheduler::new_with_schema` 铸造，此前它不是铸造点。
   - 契约 1 B (7) 要求从每个铸造点上溯到的、最近的不带能力参数的公开函数各是人口里的一行。`ensure_scheduler` 有 31 处非测试调用。本角色只查了直接调用它的五个公开函数：`initialize_scheduler_only`（HX-117）、`setup_with_mode`（TR-128）、`erase_subject`（TR-112）、`maintain_entity_retention`（TR-164）有行；**`Controller::build_source_map` 在两份人口文件里都没有行**。它只返回 `sched.source_map`，方法体没有写，但 B (7) 要的是「有一行」。
   - 这不是本步的完成条件：铸造点清单与上溯按 `population.md` 第 917 行在 M-04 第 3 步与 M-07 重新派生，`777da16` 上已有的 307 处也在那里处理。交给那一次派生：`build_source_map` 至少要补一行（写法照契约 1 B (5)「只因 B (5) 成行的行」或按派生结果归类），其余经私有函数间接调用 `ensure_scheduler` 的公开函数本角色未逐个核对。
   - `@kernel.Cap` 在非测试、非内部源码里只出现在铸造实参与参数声明里：不是参数声明的行，`@kernel.Cap::mint()` 后都紧跟 `,` 或 `)`；绑定、返回、带 `Cap` 类型的局部的检索为 0（`02-checks.txt` 末节）。

## 根因与范围

本圈没有缺陷，不需要逃逸证明与同类普查。下面是对抗性核对的范围与逐条结果。

**判据。**
- 上一版记录「下一步要达成的结果」第 1–5 条与完成条件；
- 设计 D-04 的成员名单；契约 1 B (3)(4)(5)、A 类第 (5) 段；契约 3 B 类第 1、2 条。

**逐条结果：**
1. **12 个符号加闸。成立。**
   - `git diff 777da16 6d24f13 -- 'src/**/pkg.generated.mbti' src/pkg.generated.mbti` 只有 `src/runtime/pkg.generated.mbti` 的 12 行，每行多一个 `@kernel.Cap`，没有新增或删除的公开符号。
   - 12 个符号都在 D-04 的立项名单与「本提交上已知」一句里。
   - 新增的参数都是 `_cap : @kernel.Cap`；内部的加闸函数调用别的加闸函数时在调用处铸造。
   - `run_in_retryable_framework_transaction` 的能力参数是直接参数，回调只收到事务连接、隔离级与重试次数（`02-mbti-leak-checks.sh` 第 (3) 项为 0）。
2. **契约 1 A 类第 (5) 段「自建 `Scheduler` 运行自带 handle」。成立。** 本角色自写 12 条攻击，每条在模块之外调用一个本步的符号、不给能力参数：
   - 在 `6d24f13` 上，native、js 各 12 条 `moon check` 失败，报错都在攻击者文件里，别处 0；只经 `Controller::dispatch` 的对照能编译。
   - 把能力的位置换成 `panic()`，12 条都能编译，说明报错只来自能力参数。
   - 在 `777da16` 上同样 12 条都能编译。
   - 工作者的 `outsider-m04.py` 另在 `777da16` 上跑通了运行期攻击（自建调度器运行自带 handle，写入 1 行），与本角色的编译期结果一致。
3. **契约 1 B (4)(5)。成立。** `mbti_checks.sh` 与 `02-mbti-leak-checks.sh` 的五种泄漏形态都为 0；`src/internal/kernel` 的公开面只有 `Cap` 与 `Cap::mint()`。`06-new-pub-lines.sh 6d24f13` 缺失 0，12 行改动的签名各对到人口里已有的一行（HX-059、TR-124–TR-126、TR-140、TR-141、SC-037、SC-038、TR-165–TR-168）；本步没有新符号，`population-additions.md` 不需要新行。
4. **契约 3 B 类。成立。** `05-reverse-compare.sh 6d24f13` 的输出屏蔽提交号后与 `evidence/cycle-28/lane-a/05-reverse-compare.txt` 逐字节相同：98 个文件，相同 92，与基线不同 3 个（`README.mbt.md`、`src/async_computations/v21_bt_hooks_and_atomic_baseline_test.mbt`、`src/pg_retention_and_atomic_test.mbt`，后两个 `same`），新增 3 个。本步改的 7 个测试文件都在相同的 92 个里。
5. **「不得退化」。全部成立**（`02-checks.txt`）：
   - `ci.sh` 退出码 0，82 / 842 / 809；`moon info && moon fmt` 之后工作树无差异；
   - `.mbti` 中 `atomic_*` 与 `set_blob_store` 为 0；`07-ungated-storage-symbols.sh` 为 0；D-20 (i) 的签名在；
   - `carry.py --bases evidence/cycle-34/bases.tsv --target 6d24f13` 后 `b23.py`：54 行 OK、失败 0，B (3a) 4 行失败 0；
   - `regen.sh 873c57d` 逐字节相同，违反 0；
   - `evidence/cycle-29/run.sh d8989bb` 退出码 0，改写的 `evidence/cycle-29/` 文件与锁定的逐字节相同；
   - `evidence/cycle-34/outsider.py` 两个目标各 13 例符合预期；`evidence/cycle-28/lane-a/04-outsider.sh` 两个目标 5 条攻击失败、只读入口的对照能编译。这两个脚本从只改了暂存路径的副本运行。
6. **工作者的提案。** 读过，与上面各项的取数一致。偏离（沿用脚本从只改暂存路径的副本运行、B (7) 第三款的检索内联）不改变判据与比较对象，目的仍被满足。提案与 `retro.md` 条目只写编号、计数与位置，本步不是裁定步，内容条件不适用。

**没有重跑的：** 七份探针，理由见「不阻塞的记录」第 1 条；本角色核对了受影响的那一份的源码行。

## 下一步要达成的结果

**下一步是 M-04 第 (2) 步。** 单路，编译器驱动的代码步。提案写在 `evidence/cycle-36/proposal.md`，不写进本文件。

**要成立的是：**
1. `ComputationContext::new`（SC-010，与 HX-052 同一个符号）与 `ComputationContext::set_internal_state`（TR-147）带 `@kernel.Cap` 参数（D-04 点名；设计第 6 节 M-04 第 (2) 步）。内核各包与测试相应改写。TR-158 在第 (6) 步；TR-145、TR-146、TR-148、TR-149、TR-163 不在本步。
2. 契约 1 B (3)：这两个符号在 `.mbti` 中的签名含 `@kernel.Cap`。契约 1 A 类第 (5) 段中「经 `ComputationContext::new` 自带属主」一条在模块之外 `moon check` 失败，报错在攻击者的代码里；只经 `Controller::dispatch` 写入的正对照能编译；把能力的位置换成 `panic()` 的对照能编译。
3. 契约 1 B (4)(5) 照旧；契约 3 B 类的反向还原照第 28 圈 A 路的口径，与基线不同的文件逐个列出。
4. 「门禁」一节的「不得退化」全部成立。
5. 不改 `population.md`。
6. **R-07 第一个分支的判定**（设计第 179 行），写成判定，不作为开放的事实交出：
   - 列出这两个符号在测试与可执行文档里的全部调用处：文件、所在包、所在单元，以及是否在测试回调或测试里实现的 handle 之内；
   - 对照分支条件逐处写明是否触发，「内核之外的包」按设计的用法写明所指；
   - 触发的单元按分支转入契约 3 C 类第二类裁定，写进 `test-changes.md`；不触发的写明理由。

**完成条件：** `m04-initial.sh` 在本步提交上输出 `ungated 3`；第 6 条的判定写出。剩下的是 `ensure_group_host_by_key`（第 (6) 步）、`ComputationRegistry::register_handle`、`Controller::register_computation`（第 (3) 步）。

**下一圈的预期：**
1. `m04-initial.sh` 的输出由 5 变为 3。
2. `ci.sh` 退出码 0；测试数若有变化，逐个说明。
3. 首验接受。

**预计投入：** 工作者 30–60 分钟，验收者 30–50 分钟。依据：第 (1) 步实测工作者约 26 分钟、82 处调用；本步两个符号在 `6d24f13` 的 `src/` 里约 31 行（`ComputationContext::new(` 21 行、`set_internal_state(` 10 行，不含 `atomic_compare_and_set_internal_state`，含定义与测试），调用面小于第 (1) 步；上限放宽，因为根包测试与 handle 实现里的调用要做 R-07 的判定，触发时还有第二类裁定。

## 门禁

- **不得退化**（M-04 各步的提交上）：
  - `bash scripts/ci.sh` 退出码 0，测试数 82 / 842 / 809；变化须逐个说明；
  - `moon info && moon fmt` 之后工作树无差异；
  - `.mbti` 中 `Controller::atomic_*`、`BusinessTransactionScope::atomic_*`、`set_blob_store` 为 0；
  - 已加闸的签名含 `@kernel.Cap`，含本步的 12 个；`07-ungated-storage-symbols.sh` 为 0；
  - `src/internal/kernel` 的公开面只有 `Cap` 与 `Cap::mint()`；`@kernel.Cap` 不出现在回调参数里；
  - D-20 (i) 的签名；
  - 契约 1 B (2)–(5) 对已落地的行成立（`evidence/cycle-34/b23.py` 对 M-03 的 54 行与 B (3a) 的 4 行）；
  - 新公开符号登记在 `population-additions.md`；
  - `population.md` 只经生成器改写：`regen.sh <提交> <目录>` 逐字节相同，`disposition.py check` 违反 0；
  - `evidence/cycle-29/run.sh d8989bb` 的输出与第 29 圈锁定的逐字节相同；
  - 契约 1 A 类第 (1)(2)(3) 段：`evidence/cycle-34/outsider.py`、`evidence/cycle-28/lane-a/04-outsider.sh`，两个目标；
  - 契约 1 A 类第 (5) 段已落地的一条：`evidence/cycle-35/outsider-m04.py`、`evidence/cycle-35/acceptor/outsider-own.py`，两个目标。
  - 写死了别的角色暂存路径的脚本，从只改该路径的副本运行。
- **当前应红：**
  - `m04-initial.sh` 报出的 5 个符号不带 `@kernel.Cap`。
  - 七份探针：六份照第 28 圈记录 A 路；`atomic_write_unowned_global_key_downstream_probe_test` 照 `evidence/cycle-35/probes.txt`（第 183、206 行多出的报错来自本步加闸的两个符号）。
- **完成应绿：**
  - M-04 第 (2) 步：上文第 1–5 条；
  - M-04 至 M-07：照设计第 6 节。
