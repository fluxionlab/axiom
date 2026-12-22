# 工作者提案（第 53 圈 B 路，M-04 第 (6c) 步，迁移一侧）

本文件是改动与验证的索引。判据：设计 D-19、D-13 (i)、第 6 节 M-04 (6) 的 (6c)，账本 N-60 (4)、N-62 (6)(7)、N-63 (2)(3)、N-66 (1)–(3)、N-104 (4)(5)、N-105、N-106，第 52 圈 A 路验收「不阻塞的记录」第 1 条 a、b、d 组与第 7 条。`E/` 指本目录。父提交 `2b96e69`。

## 1. 每条性质：提交、做法、为什么成立

每一行可以单独锁定。台账在 `docs/escaped-defects/2026-12-22-<名>.md`。

| 条 | 红 | 修复 | 台账 |
|---|---|---|---|
| 0 验收留下的测试缺口 a、b、d | 无（代码本来就对） | `b74ac23` | 无 |
| 1 重算只写绑定拥有的东西 | `afe1f0c` | `5791194` | `migration-writes-what-a-computation-does-not-own` |
| 2 全局值的比较与事件取用 A 路的一处 | 无（重构） | `17b010d` | 无 |
| 3 给出 `_isDeleted_` 就删行，并列给审批 | `7c46de1` | `56a476a` | `migration-sets-is-deleted-without-deleting` |
| 4 状态属于（id，目标）一对 | `248dadb` | `7a2c1d1` | `migration-hands-on-state-of-an-earlier-target` |
| 5 不与别的计算产出的行重复 | `248dadb`、`c8616c4` | `7a2c1d1`、`926e60e` | `migration-makes-rows-of-a-replaced-computation-again` |

`926e60e` 是本路产品代码的定稿；`850e541` 合并 A 路的 `8a04c37`，没有冲突，合并时没有改代码。此后只加了三个测试块和一块里的两种情形（`032fe6f`、`e13b432`、`78f75ad`），因为有四个变体没有被抓到；产品代码没有再改。

1. **只写绑定拥有的东西**（`src/migration/computation_writes.mbt`）。
   - 迁移自己替计算写入时，属主只在 `rebuilt_computation_owner` 一处得出（播种序列计数器的一处直接取按目标找到的绑定）：按清单里的 id 找 schema 的绑定，取声明的 id 与目标，不取 handle 报的，也不取清单的文本。
   - 计算在重算中经上下文写的，与运行时一样按 handle 钉住的目标判定（`recompute_executor.mbt` 一处、`keyset_batch.mbt` 两处的 `ComputationOwner::of_handle`）。钉住的与声明的只在 `RecordStateMachine` 上可以不同（`state_machine_target`），而它是事件来源的（`ComputationSpec::is_event_based`），在那三处之前就转给操作者的处理函数，到不了 `compute_full`。所以在那三处两者相同。
   - 每个替计算写的声明在写之前经 `authorize_rebuild_write` 问 `authorize_computation_write`，请求里写明列、行、全局项、序列或状态的键族。没有第二套规则。
   - 「检查通过 ⇒ 写下的归它」：请求的列就是随后写的列（`write_computation_columns_in_tx` 拿整个补丁的键去问，再写这个补丁）；行与连接按目标的记录名删；三条一次写整列的语句，列名与请求取自同一个目标；状态的键由同一个 id 拼出，序列计数器的键由同一条绑定声明的序列名拼出（规则里的 `sequence_of_owner` 找的也是它）。
   - 拒绝经 `@runtime.output_write_error` 转述为 `ComputationFailed`，带声明的 id、记录与列名。只包规则判定这一步。
2. **全局值**：迁移原来的一份比较与事件删去，改调 `ERStorage::change_global_value_in_tx`。
3. **删行**：`ComputationManifest::decides_existence`（目标里有没有 `_isDeleted_`）是唯一的定义，五个文件里的八处判断都用它。真值在 `write_computation_columns_in_tx` 一处变成删行，与调度器相同。批准的行之外又多出要删的，整个迁移不做；整体与分批两条路都如此（有这一列的不分批）。
4. **状态**（`src/migration/computation_succession.mbt`）：`MigrationManifest::has_no_earlier` 是唯一的判定。没有同一对时，重建之前清掉这个 id 之下除序列计数器以外的全部键族。目标按清单的身份比较，属性组的列次序不影响。
5. **行**：要重建一个记录的行时，看上一份清单里同一目标上的计算。
   - 同一个 id、又记下了自己的行：照旧对齐。
   - 换了 id、记下了：按那份记录删行（应用写的行不碰），经破坏性审批，再建。
   - 没有记下：有行就拒绝，在迁移开始之前，库不变；没有行就继续。
   - 迁移会自己产出整行的只有「由数据产出、当场写入的 `Transform`」：事件来源与异步的由操作者批准的处理函数负责，`Custom` 与 `KeyedProjection` 作用在记录上时迁移本来就拒绝重建。所以判定只对它做，对「上一个」则不分种类。

## 2. 修改的文件

- **产品**：`git diff --stat 2b96e69 926e60e -- 'src/migration/*.mbt' ':!*wbtest.mbt'`，9 个文件，新文件两个。没有改 `src/migration` 之外的代码。
- **公开接口**：本路没有增删或改动，HX-230 起的编号没有用（`population-additions.md` 末尾写明）。HX-183 在迁移里的两处调用（`computation_succession.mbt`、`set_backfill.mbt`）现在都先问规则。
- **既有测试**：没有一块既有断言改动；4 个文件改实参或加测试块，见 `test-changes.md`「M-04 第 (6c) 步（迁移一侧）」。加审批（第 3 条）没有使任何既有测试需要补批准。
- **新增测试**：三个文件，22 个测试块；既有的两个文件另加 6 块。
- **台账**：四条。另改三条既有台账里指向本步的说明。

## 3. 验证命令与结果

PATH 按 AGENTS.md；PostgreSQL 只用 `127.0.0.1:55439` 的隔离库；在仓库根目录运行。`<暂存>` 是仓库外的一个目录。

| 检查 | 命令 | 结果 | 输出 |
|---|---|---|---|
| 先红 | 在各自的红提交上 `bash E/proof.sh <红提交> <测试名>…` | 2、3、7、2 块都是 `red [test-failure]`，同时列出的对照是 `green`；native 与 js | `E/red-1-….txt` 至 `E/red-4-….txt` |
| 最近的既有测试在修复前 | 在 `2b96e69` 的检出里 `proof.sh 2b96e69 …` | 三块都是 `green`，native 与 js | `E/nearest-2b96e69.txt` |
| 后绿 | `bash E/green.sh 78f75ad` | 5 个文件合成一次调用，39 块全部通过，native 与 js | `E/green.txt` |
| a、b、d 组的变体 | `variants.py "$PWD" b74ac23 <暂存> E/variants-state.json` | 14 个都被抓到。O4、O5、O6 与 C 组取自第 52 圈验收者的清单 | `E/variants-state-results.json` |
| 本步改动的变体 | `python3 -I docs/write-surface-closure/evidence/process-review-3/variants.py "$PWD" <提交> <暂存> E/variants.json` | 52 个：抓到 49，没有抓到的 3 个都跑过全量 native，见表后；各在哪个提交上跑的写在输出里 | `E/variants.txt` |
| P1，全部入口 | `TMPDIR=<暂存> bash E/p1/run.sh 850e541` | 运行时各组与全部入口都是无闸的写声明 0；全部入口一次退出码 0，排除表 23 行各恰好报出一次。运行时各组一次退出码 3：排除表里迁移的 10 行没有用上，是预期的 | `E/p1/` |
| `ci.sh` | `lockf -k <锁文件> bash scripts/ci.sh` | 在 `cb1cf29` 上（`src/` 同 `78f75ad`，其后只有记录）退出码 0；91 / 1165 / 1132，A 路单独时是 91 / 1137 / 1104 | `E/ci.txt` |

**没有被抓到的 3 个变体**，都是去掉写之前的一次询问，规则在那里不会拒绝，逐个对过规则的分支：
- W03（删全部行）、W04（删全部连接）：实体名、关系名取自属主自己的目标，`columns=[]`，落在 `EntityRows` / `RelationLinks` 里「等于自己的目标」的分支，没有列要查。
- W06（播种序列计数器）：属主是按目标找到的、`spec` 为 `ScopedSequence` 的绑定；`InternalState` 的分支只在 `sequence_of_owner` 找不到同一目标、同一 id 的 `ScopedSequence` 绑定时拒绝，而它就是那一条。

**P1 的脚本**与 A 路的有两处不同，写在 `E/p1/run.sh` 开头。停止名单加 `authorize_rebuild_write`：脚本先核对它的函数体只问规则、只转述，不成立就停，并列出调用它的 11 个声明。`read-sites.tsv` 换成本提交的位置，多一行（`read_account_of_rows_in_tx` 的一条 `SELECT`）。排除表用 A 路的，没有加行。

## 4. 偏离与请主 agent 知悉的事

1. **合法的迁移写有没有被拒**（R-11）：修复 1 之后全量 native 没有一处失败，没有要逐种处置的。
2. **状态机重映射**：状态列不在目标里的，原来写、现在拒，照 N-66 (2)。
3. **`Transform` 换 id 时多了一次审批**：原来报成功而行重复，现在列出要删的旧行。
4. **身份改变时不问记录**：这时该记录的全部行本来就经审批删掉重建，不因上一个计算没有记下而拒绝。N-106 没有写到这一种，我按「不影响合法的迁移」放行，有正对照。
5. **反方向实测**（数据来源改成事件来源）：旧的 `TransformSource` 留着，以后的事件产出的行与从来没有它时逐步相同，两库。事件来源的 `Transform` 不读它。改回数据来源时，目标上还有行就按「没有记下」拒绝，不用那份过时的记录；行已经全部没有时没有行可拒绝，过时的记录仍被用来对齐（验收实测 `BD1`：产出不变时结果正确；行自带 id、两个来源又对调产出时，迁移报成功而少一行；关系目标在对调时被拒绝）。对齐的做法不在本路的改动里，见验收记录「不阻塞的记录」第 2 条。
6. **序列移到别的目标**（同一个 id 与序列名，H1 三行 → H2），两库相同：不给起始时接着发号，下一个是 4，H2 有没有行都一样；按已有的最大值起始时，下一个是计数器与已有最大值中较大的加一（H2 有 2 → 4，有 9 → 10）。没有改（`E/probes/sequence-moves.txt`）。
7. **有的测试没有先红**：逐个写声明的一块随修复写成，在旧代码上编译不过；`032fe6f`、`e13b432`、`78f75ad` 里的在变体之后补写。它们的判别力由变体给出（W 组、H05、H06、S20）。
8. **交回的补丁与行上的值全都相同时，不再报事件**：`2b96e69` 上报一个 `changed_keys` 为空的更新，现在不写也不报，与调度器相同（`5791194`）。有一列不同的，前后报的一样。由探针量得，两库（`E/probes/equal-patch.txt`）；没有单独的红测试，变体 H06 说明现在的测试看得到这一处比较。
9. **第一次为本步跑的变体与 P1 中途停下**：收到 N-106 的答复，代码要改。最终一次都在合并之后。

## 5. 要登记账本的内容

**查出而没有修的既有行为**，都不涉及越权的写：

1. 作用在实体或关系上的 `Custom`（代码上 `KeyedProjection` 走同一条件，没有单独试）改了版本之后没有可走的迁移：报错要求给 `event-rebuild-handler`，给了又报「与要审的项不符」。失败关闭。
2. 交回的输出种类与目标不相配时，迁移不报错地不写：属性组交回 `Value`（调度器：只有一列就写，多列报 `ComputationFailed`），全局、实体、关系交回 `RecordPatch`（调度器：报 `ComputationFailed`）。读码得出，没有写探针。
3. 换掉属性或全局目标上的计算，新的计算给 `Skip` 时，旧的计算写的值留着。
4. 操作者对换了 id 的 `Transform` 批准 `StateOnly` 时，旧行留着，没有计算再管它们。这是操作者明确的决定。
5. 删掉的计算的状态在同一个 id 再次声明时才清，不在删的那次迁移里清。

**维护上要知道的两处**：

- `computation_state_families` 是手写的键族名单；`InternalStateFamily` 新增一族时要在这里决定清不清，编译器不提醒。
- `TransformSource` 的格式现在有两处读：`TransformHandle` 与 `read_account_of_rows_in_tx`。后者遇到读不懂的内容按「没有记下」拒绝，不会删错行。要合成一处需改 `src/computations`，不在本路范围内。

**OOS-25 (3)** 由第 3 条了结。

**OOS-26 的升级说明要加的**：
- 重算时补丁或状态映射带了别的声明的列，迁移失败，不再写进去。
- 目标里有 `_isDeleted_` 的属性组与 `RecordStateMachine`，迁移会删行并要求审批。以前的迁移留下的「标成已删而行还在」的行，下一次重算时会列出来。
- 一个 id 换了目标，新的计算从空状态开始，应用经 `Application(name~)` 存的也清。
- 重算交回的补丁与行上的值全都相同时，不再有 `changed_keys` 为空的更新事件。
- `Transform` 换 id 要审批删旧行；从事件、`Custom`、`KeyedProjection` 或异步换成由数据产出的 `Transform`，要分两次迁移。

**PR 描述里要点出的机制条目数**：`admission-policy` 加 1；`migration-state` 首次出现，3 条。
