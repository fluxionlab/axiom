# 工作者提案（第 35 圈，M-04 第 (1) 步）

M-04 第 (1) 步，编译器驱动的代码步，单路。工作者 Claude Opus 5.5 high，新起，在任务分支 `claude/charming-noyce-71b73c` 上，起点 `777da16`。本提案按任务文件 P-21 与设计契约 1 C 类「工作者提案的位置」写在本文件，不写进验收记录。下文不带路径的文件名都指 `evidence/cycle-35/` 下的文件；`$S` 指本角色的暂存子目录。

- **步提交。**
  - `6d24f13`：产品代码与测试（18 个文件），连同两个一次性脚本 `add_cap_param.py`、`gatefix.py`；
  - `6cae520`：`test-changes.md` 的一节与本步其余证据；
  - `2cf7a91`：`gates.sh` 两处改正后重跑的 `gates.txt`，以及七份探针的运行 `probes.txt`（顾问意见，见 `retro.md`）。
- 本文件与 `retro.md` 的一条在其后单独的最后一个提交里。

1. **修改的内容。**
   - 12 个符号的定义加 `_cap : @kernel.Cap,` 参数（`add_cap_param.py`，12 处，缺失 0）：有接收者的放在 `self` 之后，`Scheduler::new`、`Scheduler::new_with_schema` 放在第一个参数。位置与 M-03 加闸的符号相同。
     - `src/runtime/controller.mbt`：`run_in_retryable_framework_transaction`、`propagate_mutations_in_tx`、`propagate_mutations_with_phase1_in_tx`、`notify_before_commit_in_tx`；
     - `src/runtime/idempotency.mbt`：`claim_idempotency_in_tx`、`finish_idempotency_in_tx`；
     - `src/runtime/scheduler.mbt`：`Scheduler::new`、`new_with_schema`、`initialize_all_with_async_hooks`、`initialize_all`、`propagate_with_async_hooks`、`propagate`。
   - 调用点由 `gatefix.py`（M-03 第 (1) 步脚本的改写，见文件头）按 `moon check --target native` 的报错位置补 `@kernel.Cap::mint()`，4 轮，82 处，最后一轮 0 错误（`gatefix-log.txt`）；之后 `moon check --deny-warn` 在 native、js 上都为 0，再 `moon info && moon fmt`。
     - 82 处按文件的增量：非测试 43 处（`runtime` 23、`async_computations` 19、`computations` 1），测试 39 处（7 个文件，见 `test-changes.md`「M-04 第 (1) 步」）。
     - 加闸函数内部调用别的加闸函数时，也在调用处铸造，不转交自己收到的参数（与 M-03 相同）。
   - `.mbti` 的差异只有 `src/runtime/pkg.generated.mbti` 的 12 行签名，每行多一个 `@kernel.Cap`；没有新增或删除的公开符号（`gates.txt`「the twelve symbols」一节）。
   - 没有改 `moon.pkg`：用到这 12 个符号的包（`runtime`、`async_computations`、`computations`）及其测试已能导入 `internal/kernel`。
   - `README.mbt.md`、`src/write_model_prototype/`、`population.md`、`population-additions.md`、`evidence/cycle-6/` 未改。
   - `test-changes.md` 第一类加「M-04 第 (1) 步」一节。

2. **验证命令与退出码。**
   - `bash scripts/ci.sh`：退出码 0，测试数 82 / 842 / 809，与门禁记录的数相同（`ci.txt`）。
   - `bash docs/write-surface-closure/evidence/cycle-35/gates.sh 6d24f13 $S/g`（`gates.txt`），每条命令的退出码写在文件里，都是 0：
     - `moon info && moon fmt` 之后 `src/` 与 `README.mbt.md` 无差异；
     - 契约 1 B (3)：12 个符号在九份非内部 `.mbti` 中的签名行 12 行，不含 `@kernel.Cap` 的 0 行；
     - `evidence/cycle-34/acceptor/m04-initial.sh`：`ungated 5`；
     - `.mbti` 中 `Controller::atomic_*`、`BusinessTransactionScope::atomic_*`、`set_blob_store` 为 0；`src/internal/kernel` 的公开面只有 `Cap` 与 `Cap::mint()`；
     - 契约 1 B (4)：`mbti_checks.sh` 与 `02-mbti-leak-checks.sh` 的五种泄漏形态都为 0；
     - `07-ungated-storage-symbols.sh` 为 0；D-20 (i) 的签名行；
     - 契约 1 B (5)：`06-new-pub-lines.sh 6d24f13` 缺失 0；12 个符号的签名行各对到人口里已有的一行，共 12 行（`rows=12`）；本步没有新增公开符号，`population-additions.md` 不需要新行；
     - 契约 1 B (7) 第三款：非测试、非内部源码里 `kernel.Cap` 的 413 行都是参数声明（63）或调用实参（350），其余形态 0；
     - 契约 3 B 类：`evidence/cycle-27/gate/05-reverse-compare.sh 6d24f13` 的输出除提交号外与 `evidence/cycle-28/lane-a/05-reverse-compare.txt` 逐字节相同；自 `e225a67` 起改动或新增的文件 98 个：相同 92；与基线不同 3 个，逐一是 `README.mbt.md`、`src/async_computations/v21_bt_hooks_and_atomic_baseline_test.mbt`、`src/pg_retention_and_atomic_test.mbt`（后两个按 M-01 的规则在第二类单元的行范围之外为 `same`）；新增 3 个，逐一是 `src/async_computations/atomic_baseline_dispatch_in_business_transaction_test.mbt`、`src/runtime/external_blob_read_test.mbt`、`src/storage/external_blob_read_test.mbt`。与第 28 圈 A 路相同，本步没有增加。本步改的 7 个测试文件都在相同的 92 个之中；
     - `evidence/cycle-30/regen.sh 6d24f13`：与 `population.md` 逐字节相同，违反 0；
     - 契约 1 B (2)(3)(3a) 对 M-03 落地的行：用 `carry.py --bases evidence/cycle-34/bases.tsv --target 6d24f13` 重新取得 `rows.tsv`，`evidence/cycle-34/b23.py` 54 行 `OK`、失败 0，(3a) 4 行失败 0。
   - 契约 1 A 类第 (5) 段中本步的一条：`python3 -B docs/write-surface-closure/evidence/cycle-35/outsider-m04.py <rev> <native|js> [base]`，输出 `outsider-m04.txt`，四次运行退出码 0、失败 0。
     - 在 `777da16` 上：模块之外自建 `Scheduler`、用自己实现的 handle（目标是一个没有计算绑定的事实实体）运行 `initialize_all` 的测试通过，该实体 1 行；同一段代码与 S2、S3 都能编译。
     - 在 `6d24f13` 上：同一段代码在构造与两个运行调用的三行各报错，报错都在攻击者的文件里；S2 对六个 `Scheduler` 符号、S3 对六个管道函数各一行报错；把能力的位置换成 `panic()` 的对照能编译；只经 `Controller::dispatch` 写入的对照能编译。native、js 相同。
   - 契约 1 A 类第 (1)(2)(3) 段：`evidence/cycle-34/outsider.py` 两个目标各 13 例，失败 0；`evidence/cycle-28/lane-a/04-outsider.sh` 两个目标的输出替换工作区路径与提交号后与 `evidence/cycle-34/outsider-blob.txt` 相同（`outsider-m03.txt`）。两个脚本都从一份只改了暂存工作区路径的副本运行，改动的那一行列在该文件开头。
   - `evidence/cycle-29/run.sh d8989bb $S/c29`：结果见第 7 条。
   - 「当前应红」的七份探针：`evidence/cycle-27/gate/10-probes.sh 6d24f13` 从只改了暂存工作区路径的副本运行，输出 `probes.txt`。
     - 六份与第 28 圈 A 路的输出相同。
     - `atomic_write_unowned_global_key_downstream_probe_test` 多了报错：第 183 行与第 206 行，各是本步 12 个符号中一个的调用（`run_in_retryable_framework_transaction`、`propagate_mutations_in_tx`），报错种类与位置列在 `probes.txt` 末节。该探针原有的报错行（188、189、260、265、273、278）与计数不变，所以它仍是红的，只是多了两个被本步关闭的调用点。
     - 七份探针源码中只有这一份含本步 12 个符号的名字（按名字检索，其余六份 0 处）。

3. **进度量 `ungated-plumbing`**：由 17 变为 5。来源：`m04-initial.sh` 在 `6d24f13` 上的输出（`gates.txt`）。剩下的是 `ComputationContext::new`、`set_internal_state`、`ensure_group_host_by_key`、`ComputationRegistry::register_handle`、`Controller::register_computation`。

4. **R-07 的第一个分支不触发；7 个测试文件归第一类。**
   - **分支的条文。** 设计第 179 行 R-07：「归类为加闸的方法在内核之外的包的测试回调里被用作被测对象→转入第二类裁定」。
   - **本步的测试调用都在内核包里。** 7 个文件分属 `runtime`、`computations`、`async_computations`。设计所说的「内核各包」就是这几个包：
     - 第 228 行称 `ERStorage` 的写方法是「内核各包组合事务写入所用的存储原语」。非测试源码里的铸造点分布在 `runtime`、`computations`、`async_computations`、`migration`、`storage` 与根包（`6d24f13`，`gates.txt`「contract 1 B (7)」一节的按包计数）；其中 `computations`、`async_computations` 在 M-03 已为调用存储写方法铸造。
     - D-04 把本步的 12 个符号定为「内核跨包管道」；它们的非测试调用方在 `runtime`、`computations`、`async_computations` 三个包里（提案第 1 条）。
     - 因此条件「内核之外的包」不成立，分支不触发。
   - **契约 3 的第二类划分不适用。** 契约 3 的 R1–R4（设计第 438 行）划分的人口是「调用了任一被删除符号的全部单元」；本步加闸，没有删除符号。本步对测试文件的判据是契约 3 B 类：反向替换后与基线逐字节相同。7 个文件都满足（第 2 条）。
   - **以被闸符号为被测对象的单元。** 有两类，列出供验收者核对：
     - `src/async_computations/async_hygiene_compat_test.mbt` 的 `run_c3_z3_pure_legacy_sync_contract`（第 417 行起）。第 535 行的注释写明，它验证 `Scheduler::initialize_all` 与 `Scheduler::propagate` 的直接调用仍可用；调用在第 536、544、561 行。
     - `src/computations/` 的四个测试文件直接构造并运行 `Scheduler`（`Scheduler::new*` 调用与运行调用的处数：`computation_generative_fuzz_test.mbt` 2 与 1、`scoped_sequence_contract_test.mbt` 6 与 6、`scoped_sequence_host_boundary_test.mbt` 3 与 10、`state_machine_contract_test.mbt` 2 与 2）。
   - **这两类单元断言的行为本步没有改变。** 加闸后这些 API 在模块内照旧可用，行为没有随写面删除。这些单元的改动只有铸造记号，断言未动。

5. **向主 agent 的提问**：无。

6. **偏离。** 本轮的派发说明只允许用本角色的暂存子目录，以下三份沿用脚本都从只改了临时路径的副本运行。目的不变：攻击代码、判定与比较对象都与原脚本相同。
   - `evidence/cycle-34/outsider.py`、`evidence/cycle-28/lane-a/04-outsider.sh`、`evidence/cycle-27/gate/10-probes.sh` 把工作区写死在别的角色的暂存子目录下。副本只改了那一行，改动列在 `outsider-m03.txt`、`probes.txt` 的开头。
   - 契约 1 B (7) 第三款原用 `evidence/cycle-25/gate/04-cap-positions-and-mint-sites.sh`，它把临时文件写在 `/tmp`。本轮改用 `gates.sh` 内联的同口径检索 `capforms.sh`（写在本角色子目录里），文本在 `gates.sh` 里。
   - 其余沿用脚本（`m04-initial.sh`、`06-new-pub-lines.sh`、`regen.sh`、`05-reverse-compare.sh`、`carry.py`、`cycle-29/run.sh`）的临时文件取自 `mktemp` 或参数给的目录。`gates.sh` 与 `cycle-29/run.sh` 运行时把 `TMPDIR` 指向本角色子目录。
   - 「当前应红」的探针的副本运行，见第 2 条。

7. **`evidence/cycle-29/run.sh d8989bb`**：重跑了一次（`cycle29-run.txt`），退出码 0，约 4 分 33 秒。它改写 `evidence/cycle-29/` 下已锁定的文件；跑完后 `git diff --quiet -- docs/write-surface-closure/evidence/cycle-29` 退出码 0，`git status --short` 无输出，即改写的结果与锁定的文件逐字节相同。第二次运行与第一次的三份输出相同，`--premises off` 与第 28 圈 B 路的比对相同。

8. **实际投入。** 按提交时刻：派发提交 `777da16`（19:54）到代码步提交 `6d24f13`（19:57）约 3 分钟，到证据提交 `6cae520`（20:12）约 18 分钟，到改正提交 `2cf7a91`（20:19）约 25 分钟；这是提交时刻之差，不是本角色的墙钟，后者执行环境未报告；`ci.sh` 2 分 48 秒；门禁脚本、模块之外的对照与沿用比对在后台运行。本文件与 `retro.md` 条目另计。

9. **下一步与请求。** 下一步由验收者定；按设计第 6 节是 M-04 第 (2) 步。M-04 未完成，不标 `待审`。

10. **顾问。** 在本文件与 `retro.md` 条目写完之后、最后一次提交之前调用一次；意见与处理见 `retro.md` 本圈工作者条目。
