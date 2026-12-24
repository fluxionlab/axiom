# 工作者提案（第 36 圈，M-04 第 (2) 步）

M-04 第 (2) 步，编译器驱动的代码步，单路。工作者 Claude Opus 5.5 high，新起，在任务分支 `claude/charming-noyce-71b73c` 上，起点 `902f660`。本提案按设计契约 1 C 类「工作者提案的位置」写在本文件，不写进验收记录。下文不带路径的文件名都指 `evidence/cycle-36/` 下的文件；`$S` 指本角色的暂存子目录。

- **提交。**
  - `f1e0dd4`：产品代码与测试（19 个文件），连同 `gatefix.py`、`gatefix-log.txt`；
  - `00e3547`：`test-changes.md` 的两节与本步其余证据；
  - `7d3fc67`：顾问意见之后补跑的第 35 圈模块之外对照（`outsider-m04-carry.txt`）与 `r07-branch-1.md` 补的一句；
  - 本文件与 `retro.md` 的一条在其后单独的最后一个提交里。

1. **修改的内容。**
   - `src/runtime/protocol.mbt`：`ComputationContext::new` 的第一个参数加 `_cap : @kernel.Cap`；`ComputationContext::set_internal_state` 在 `self` 之后加同一参数。位置与已加闸的符号相同（构造函数在第一个参数，方法在接收者之后）。
   - 调用点由 `gatefix.py`（第 35 圈脚本只改了符号集，见文件头）按 `moon check --target native` 的报错位置补 `@kernel.Cap::mint()`，5 轮，29 处，最后一轮 0 错误（`gatefix-log.txt`）；之后 `moon check --deny-warn` 在 native、js 上都为 0，再 `moon info && moon fmt`。
     - 非测试 8 处：`runtime/scheduler.mbt` 1（`Scheduler::initialize_all_with_async_hooks`）、`async_computations/engine.mbt` 1（`AsyncComputationEngine::handle_async_return`）、`computations/scoped_sequence.mbt` 2（`ScopedSequenceHandle::reserve_sequence_range`、`reserve_sequence_range`）、`computations/agg_common.mbt` 1（私有 `set_internal_state_in_tx`）、`migration/keyset_batch.mbt` 2（私有 `run_batched_short_tx_phase2`）、`migration/recompute_executor.mbt` 1（私有 `run_migration_recomputations_in_tx`）。非测试、非内部源码的铸造实参 350 → 358（`gates.txt`「contract 1 B (7)」一节）。
     - 测试 21 处，11 个文件（`test-changes.md`「M-04 第 (2) 步」一节）。
   - `.mbti` 的差异只有 `src/runtime/pkg.generated.mbti` 的 2 行签名，每行多一个 `@kernel.Cap`；没有新增或删除的公开符号。
   - 没有改 `moon.pkg`。`README.mbt.md`、`src/write_model_prototype/`、`population.md`、`population-additions.md`、`evidence/cycle-6/` 未改。
   - `test-changes.md`：第一类加「M-04 第 (2) 步」一节；第二类加「M-04 第 (2) 步：R-07 第一个分支触发的单元」一节（见第 4 条）。

2. **验证命令与退出码。**
   - `bash scripts/ci.sh`：退出码 0，测试数 82 / 842 / 809，与门禁记录的数相同，墙钟 2 分 42 秒（`ci.txt`）。
   - `bash docs/write-surface-closure/evidence/cycle-36/gates.sh f1e0dd4 $S/g`（`gates.txt`；第 35 圈 `gates.sh` 只改了基准提交、符号集与预期计数，见文件头），每条命令的退出码写在文件里，都是 0：
     - `moon info && moon fmt` 之后 `src/` 与 `README.mbt.md` 无差异；
     - 契约 1 B (3)：两个符号在九份非内部 `.mbti` 中的签名行 2 行，不含 `@kernel.Cap` 的 0 行；
     - `evidence/cycle-34/acceptor/m04-initial.sh`：`ungated 3`（`ComputationContext::ensure_group_host_by_key`、`ComputationRegistry::register_handle`、`Controller::register_computation`）；
     - `.mbti` 中 `Controller::atomic_*`、`BusinessTransactionScope::atomic_*`、`set_blob_store` 为 0；`src/internal/kernel` 的公开面只有 `Cap` 与 `Cap::mint()`；
     - 契约 1 B (4)：`mbti_checks.sh` 与 `02-mbti-leak-checks.sh` 的五种泄漏形态都为 0；
     - `07-ungated-storage-symbols.sh` 为 0；D-20 (i) 的签名行在；
     - 契约 1 B (5)：`06-new-pub-lines.sh f1e0dd4` 缺失 0；两行签名各对到人口里已有的一行（`ComputationContext::new` → HX-052，`set_internal_state` → TR-147；`rows=2`）；本步没有新公开符号，`population-additions.md` 不需要新行；
     - 契约 1 B (7) 第三款：非测试、非内部源码里 `kernel.Cap` 的 423 行都是参数声明（65）或调用实参（358），其余形态 0；
     - 契约 3 B 类：`evidence/cycle-27/gate/05-reverse-compare.sh f1e0dd4`：自 `e225a67` 起改动或新增的文件 99 个，相同 93、与基线不同 3、新增 3。与 `evidence/cycle-28/lane-a/05-reverse-compare.txt` 相比，屏蔽提交号后只有两行不同：文件数 98 → 99、相同 92 → 93；多出的是 `src/runtime/runtime_test.mbt`，它在本步第一次被改动。与基线不同的 3 个逐一是 `README.mbt.md`、`src/async_computations/v21_bt_hooks_and_atomic_baseline_test.mbt`、`src/pg_retention_and_atomic_test.mbt`（后两个按 M-01 的规则在第二类单元的行范围之外为 `same`）；新增的 3 个逐一是 `src/async_computations/atomic_baseline_dispatch_in_business_transaction_test.mbt`、`src/runtime/external_blob_read_test.mbt`、`src/storage/external_blob_read_test.mbt`；与第 28 圈 A 路相同。另对 `runtime_test.mbt`、`v2_patch_and_rsm_contracts_test.mbt`、`vertical_spine_e2e_test.mbt` 三个文件直接 `cmp` 了还原结果与 `e225a67`，相同；
     - `evidence/cycle-30/regen.sh f1e0dd4`：与 `population.md` 逐字节相同，违反 0；
     - 契约 1 B (2)(3)(3a) 对 M-03 落地的行：`carry.py --bases evidence/cycle-34/bases.tsv --target f1e0dd4` 后 `evidence/cycle-34/b23.py` 54 行 `OK`、失败 0，(3a) 4 行失败 0。
   - 契约 1 A 类第 (5) 段中本步的一条：`python3 -B docs/write-surface-closure/evidence/cycle-36/outsider-m04-2.py <rev> <native|js> [base]`，输出 `outsider-m04-2.txt`，四次运行退出码 0、失败 0。
     - 在 `902f660` 上：模块之外自建 `ERStorage`、自开 driver 与事务、以 `active_owner=Some(Entity("E"))` 构造 `ComputationContext::new` 并经 `create_owned_entity` 写入、再经 `set_internal_state` 写一个 `__axiom_` 键，这段代码能编译，作为测试运行后 `E`（schema 中没有计算绑定）1 行、该键有值。
     - 在 `f1e0dd4` 上：C1（构造）在构造那一行报错，C2（对持有的上下文调用 `set_internal_state`）在调用那一行报错，报错都在攻击者文件里、别处 0；把能力的位置换成 `panic()` 的两条对照能编译；只经 `Controller::dispatch` 写入的对照能编译。native、js 相同。
   - 契约 1 A 类第 (5) 段中第 (1) 步落地的一条（「不得退化」所列）：`evidence/cycle-35/outsider-m04.py` 从只改了暂存工作区路径的副本运行，`evidence/cycle-35/acceptor/outsider-own.py` 照原样运行（工作区是参数），都在 `f1e0dd4` 上、两个目标（`outsider-m04-carry.txt`）。`outsider-m04.py` 两个目标各 6 例、失败 0，屏蔽提交号与工作区路径后与第 35 圈在 `6d24f13` 上的输出逐字节相同；`outsider-own.py` native 的攻击 13 例与对照 12 例与第 35 圈验收者的输出相同，js 的攻击 13 例的结果行相同（第 35 圈只记了结果行），js 对照 12 例全部 OK（第 35 圈没有记 js 对照）。
   - 契约 1 A 类第 (1)(2)(3) 段：`evidence/cycle-34/outsider.py` 两个目标各 13 例，失败 0；`evidence/cycle-28/lane-a/04-outsider.sh` 两个目标的完整输出替换工作区路径与提交号后与 `evidence/cycle-34/outsider-blob.txt` 逐行相同，只有退出码的写法不同（`outsider-m03.txt`）。两个脚本从只改了暂存工作区路径的副本运行，改动的那一行列在该文件开头。
   - `evidence/cycle-29/run.sh d8989bb $S/c29`：结果见 `cycle29-run.txt`（第 7 条）。
   - 「当前应红」的七份探针：`evidence/cycle-27/gate/10-probes.sh f1e0dd4` 从只改了暂存路径的副本运行（`probes.txt`），报错种类、计数与行号与第 35 圈的 `evidence/cycle-35/probes.txt` 相同。对七份探针源码（`evidence/cycle-{1,2,3}/*_probe_test.mbt.txt`）按 `ComputationContext::new|set_internal_state` 检索，每份 0 处。

3. **进度量 `ungated-plumbing`**：由 5 变为 3。来源：`m04-initial.sh` 在 `f1e0dd4` 上的输出（`gates.txt`）。

4. **R-07 第一个分支：触发 1 个单元，不触发 20 处。** 逐处判定在 `r07-branch-1.md`（人口、「内核之外的包」所指及另一种读法的后果、21 行判定表）。
   - 触发的是根包 `src/v2_patch_and_rsm_contracts_test.mbt` 的 `run_computation_context_encapsulation_negative_suite`，第 1448 行。已登记进 `test-changes.md` 第二类，只写事实，处置一栏写「待独立评审」（第 5 条）。
   - 本步对该单元只加了一个能力实参，断言未改；该文件反向还原后与基线逐字节相同；`ci.sh` 通过。

5. **向主 agent 的提问与回答。**
   - 问（SendMessage，本圈）：触发的单元转入第二类后，契约 3 C 类的三种处置（迁到交互派发、留在测试支撑入口、随写面删除）按被删除的符号写成，本单元的符号只加闸，处置怎样标。
   - 答（主 agent）：契约措辞的问题，主 agent 不代定，不批准第四种写法，并入下一次独立评审；本步在 `test-changes.md` 只写事实、处置写「待独立评审」；工作者打算的处置与理由只写在本文件。依据设计第 453 行与任务文件「对话边界」。不登记 D-n。
   - **本角色打算的处置与理由（供独立评审，不是裁定）。** 打算：留在加闸后的 `set_internal_state` 上、以铸造的能力调用、断言不变。理由：
     - 断言保护的行为是 `set_internal_state` 对非 `__axiom_` 键报 `DerivedFieldWriteForbidden` 且不留下行（`require_internal_state_key`，`src/runtime/protocol.mbt:444`）。加闸后这一校验对模块之内的调用方仍然生效（例如 `computations/agg_common.mbt` 的 `set_internal_state_in_tx`），所以行为没有随写面删除。
     - `require_internal_state_key` 守着四个方法（`lock_internal_state`、`set_internal_state`、`atomic_compare_and_set_internal_state`、`atomic_increment_internal_state`）。在 `f1e0dd4` 的测试与可执行文档里，后三个没有调用；`set_internal_state` 的 8 处调用中，其余 7 处的键都以 `__axiom_` 开头（`r07-branch-1.md` 第 1–5、14、17 行）。所以这是唯一断言该校验会拒绝的单元，删掉这一组会失去对该校验的覆盖。
     - 模块之外那一半（应用的回调不能再调用该方法）由第 2 条的 C2 在编译期证明，不由本单元承担。
     - 三个标签都不逐字适用：没有交互派发的对应物；不是测试支撑入口；符号没有删除。最接近的是「留在测试支撑入口」，即断言保护的是保留下来的入口必须保持的语义。

6. **偏离。** 四份沿用脚本（`evidence/cycle-34/outsider.py`、`evidence/cycle-28/lane-a/04-outsider.sh`、`evidence/cycle-27/gate/10-probes.sh`、`evidence/cycle-35/outsider-m04.py`）把工作区写死在别的角色的暂存子目录下，从只改了那一行的副本运行，改动列在 `outsider-m03.txt`、`probes.txt`、`outsider-m04-carry.txt` 的开头。攻击代码、判定与比较对象不变。`gates.sh` 与 `cycle-29/run.sh` 运行时把 `TMPDIR` 指向本角色子目录。

7. **`evidence/cycle-29/run.sh d8989bb`**：重跑一次（`cycle29-run.txt`），退出码 0，约 4 分 27 秒。跑完后 `git diff --quiet -- docs/write-surface-closure/evidence/cycle-29` 退出码 0，`git status --short` 只列出本步尚未提交的 `test-changes.md` 与 `evidence/cycle-36/` 下的文件，即它改写的 `evidence/cycle-29/` 文件与锁定的逐字节相同。

8. **实际投入。** 派发提交 `902f660` 之后读入任务文件、设计、验收记录与第 35 圈材料；代码步提交 `f1e0dd4` 20:45，证据提交 `00e3547` 20:55（提交时刻，派发提交 `902f660` 20:41）；`ci.sh` 2 分 42 秒；模块之外的对照、沿用比对与 `cycle-29/run.sh` 在后台运行。本角色的墙钟与用量执行环境未报告。

9. **范围说明。** 代码步提交 `f1e0dd4` 的提交说明写「模块之外不能再写内部字典状态」，说多了：同一类型上的 `lock_internal_state`（按其文档注释，PostgreSQL 上以 `ON CONFLICT DO NOTHING` 插入后加锁）、`atomic_compare_and_set_internal_state`、`atomic_increment_internal_state` 仍是公开的、不带能力参数。它们不在本步：验收记录「下一步要达成的结果」第 1 条只点名这两个符号，并写明 TR-145、TR-146、TR-148、TR-149、TR-163 不在本步。提交说明的哈希已被证据引用，没有改写。

10. **下一步与请求。** 下一步由验收者定；按设计第 6 节是 M-04 第 (2a) 步（主 agent 的派发记录提到第 37 圈的独立评审在其前）。M-04 未完成，不标 `待审`。另请下一次独立评审裁定第 5 条的处置标签。

11. **顾问。** 在本文件与 `retro.md` 条目写完之后、最后一次提交之前调用一次；意见与处理见 `retro.md` 本圈工作者条目。
