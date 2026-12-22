# 工作者提案（第 52 圈 A 路，M-04 第 (6b) 步第一部分：内部状态键的编码与存量）

本文件是改动与验证的索引。判据：设计 D-19「内部状态键的命名空间」(c) 与 (d) 第一点、末点里播种的键，契约 1、契约 3，账本 N-92 (2)(4)、N-91 (A)、N-68。`E/` 指本目录。

| 提交 | 内容 |
|---|---|
| `4176e0c` | 红测试，三个新文件 |
| `38cca34` | 修复、其余新测试、既有测试的改写（台账的 `fix-commit`） |
| `21c9d46` | 全量查出的一处修正（第 6 节第 4 条）与 `src/internal_state_key_joined_test.mbt`；`src/` 在此定稿 |
| 其后 | 证据、台账、登记、本文件与 `retro-entry.md` |

## 1. 成立的性质与做法

**编码**（`src/storage/internal_state_key.mbt`，唯一一处）。键的写法：

```
__axiom_state__:<键族>:<长度>:<属主>:<子键的段数>:<长度>:<段>:…:<末段>
```

- 命名空间是到「属主」后的冒号为止。属主前有长度，所以任何两个不同（键族，属主）的命名空间互不为前缀，与属主里的字符无关。
- 除末段外每段带长度，末段到键尾为止，所以键可以唯一解码：`decode_internal_state_key` 取回（属主，子键）。解码后再编码一次比对，同一条状态只有一种写法。
- 没有宿主的状态段数为 0，不再借用 `__global__`，与 id 恰为 `__global__` 的宿主分开。
- 反斜杠、NUL、不成对的代理项在属主与各段里转义，否则库会截断或替换它们，两个键在库里变成一个。
- 属主是计算 id；`SequenceCounter` 的属主是序列名（(d)）。
- 键族与子键是枚举 `InternalStateFamily`、`InternalStateSlot`，调用方写不出少一段或次序不对的子键。

**旧格式键失败关闭**（存储层，字典表的每个按键入口）。

- 每次按键访问先由 `older_format_key` 分类：旧格式的键直接拒绝；新格式的键算出它在旧格式下的那一个键。
- 读与锁在同一条语句里一并取回旧键的行；写与增量在同一条语句里带上「旧键不存在」的条件。旧行在就报 `StorageError::OlderInternalState`，不写、不留占位行。比较交换先经同一个读（PostgreSQL 上锁行），再写，是两条语句。都不靠 `setup`。
- 旧键有歧义时同样拒绝：`avg` 的宿主 `b:h` 与 `avg:b` 的宿主 `h` 对应同一个旧键，两个都被拒。
- 清除（`clear_internal_state_in_tx`）按（属主，键族）删，不收前缀字符串；旧格式里可能属于这个属主的行存在时，先拒绝。
- 报错：`internal state is stored under an older key format; upgrade the database before running this version on it`。
- `__axiom_ep_settled__` 不算旧格式，有一块对照测试。

**同名序列**（`src/core/compile.mbt`）。绑定 id 查重之后，同一个序列名属于两条声明时报 `DuplicateName(kind="ScopedSequence")`，`Schema::compile` 与 `Schema::new` 同样。

## 2. 修改的文件

- **产品**：新文件 `src/storage/internal_state_key.mbt`；`src/storage` 的 `global_state.mbt`、`atomic.mbt`、`types.mbt`、`er_storage.mbt`、`secret_sanitize.mbt`；`src/core/compile.mbt`；`src/computations` 九个文件里 14 处拼接改为调用编码函数；`src/migration` 的 `recompute_executor.mbt`、`set_backfill.mbt`、`state_machine_migration.mbt`；`src/runtime/controller.mbt` 与 `src/async_computations/handle.mbt` 各补一支错误转换。
- **公开接口**：只有 `src/storage/pkg.generated.mbti` 变化，登记为 HX-156–HX-164。
- **既有测试**：15 个文件，`test-changes.md`「M-04 第 (6b) 步第一部分」。
- **新增测试**：五个文件，同上「新增测试文件」。
- **台账**：`docs/escaped-defects/2026-12-22-internal-state-keys-of-two-computations-meet.md`、`docs/escaped-defects/2026-12-22-sequence-name-declared-twice-compiles.md`。

## 3. 验证命令与结果

PATH 按 AGENTS.md；PostgreSQL 只用 `127.0.0.1:55439` 的隔离库；在仓库根目录运行。`<暂存>` 是仓库外的一个目录。

| 检查 | 命令 | 结果 | 输出 |
|---|---|---|---|
| 先红 | `TMPDIR=<暂存> bash E/red.sh 4176e0c c81230d E/red` | 根包 12 块失败 10 块（其余两块是对照），迁移 6 块全部失败，core 3 块失败 2 块（余一块是对照）；native 与 js 相同，都是断言失败 | `E/red/c81230d-*.txt` |
| 补充的三块在修复前 | `scripts/escape-proof.sh src c81230d '*older key format stops the next change'` | 三块都失败，native 与 js | `E/red/joined-c81230d.txt` |
| 最近的既有测试在修复前 | `scripts/escape-proof.sh` 三条 | 都是 green，native 与 js | `E/red/nearest-c81230d.txt` |
| 后绿 | `bash E/green.sh 4176e0c 21c9d46 E/green` | 新文件与改过的既有文件全部通过，native 与 js；core 两个文件另跑 wasm-gc；根包与 core 的红测试文件与红提交相同 | `E/green/` |
| 变体 | `python3 -I E/mutations.py "$PWD" 21c9d46 <暂存>` | 60 个变体，59 个被抓到；1 个等价（M2：整句重算的两个调用方已在同一事务里先清过），理由在输出里；不改的一份通过 | `E/mutations.txt` |
| 既有测试的机械改写 | `TMPDIR=<暂存> bash E/rewrite-check.sh 4176e0c 21c9d46` | 13 个文件逐字节相同；另两个是手工改动，差别全文在输出里 | `E/rewrite-check.txt` |
| 旧键算得对不对 | `TMPDIR=<暂存> bash E/probes/older_keys.sh c81230d 21c9d46` | `c81230d` 的 15 个键函数对每种形状（宿主有与没有）实际给出的键，与本步要找的旧键逐条相同 | `E/probes/older_keys.txt` |
| 普查 | `bash E/census.sh 21c9d46` | 第 4 节 | `E/census.txt` |
| `ci.sh` | `bash scripts/ci.sh` | 退出码 0；`18446d3`（`src/` 同 `21c9d46`）上 wasm-gc 90、native 1084、js 1051（基线 87、1049、1016，差数就是新增的 3 块与 35 块） | `E/ci.txt` |

迁移的红测试文件在修复提交里加了两块，前六块没有改（`git diff 4176e0c 38cca34 -- src/migration/internal_state_key_wbtest.mbt` 只有新增行）。

## 4. 性质的全称检查

| 性质 | 怎样检查 |
|---|---|
| 不同（键族，id，子键）得到不同的键 | `src/storage/internal_state_key_test.mbt` 第一块：约一百个文本两两作 id 与子键，遍历全部键族与子键形状，十万个以上的键逐个解码得回原三元组；键本身不含库会改动的字符 |
| 命名空间互不相交、互不为前缀 | 同一文件第二块：全部（键族，id）两两比较 |
| 库里有旧键时没有一条路径按「没有」继续 | 入口一侧：字典表的 SQL 只在 `src/storage` 的 `global_state.mbt`、`atomic.mbt`、`internal_state_key.mbt` 与 `src/migration/set_backfill.mbt` 的一条写入、一条对写入结果的检查里（普查第 3 节）；前三者的每条按键语句都先分类（第 4 节）；第四处的写入紧接在 `clear_internal_state_in_tx` 之后，它先拒绝。行为一侧：每种按键访问 × 19 个旧键 × 新格式的行在与不在，都被拒、库不变 |
| 端到端 | 没有调用 `setup` 就派发的控制器，十二个键族共十一块；迁移的重算、播种 `Max` 与 `Replace`、布尔计数的整句 SQL、状态机改名各一块 |

普查结论：非测试代码里没有旧键族的字面拼接；旧键只在 `older_internal_state_key` 一处算出，它与修复前的键函数逐条核对过（第 3 节「旧键算得对不对」）。测试里的旧键字面是手写的，单靠它们查不出两边抄错同一处。

## 5. 留给第二部分的接口

1. **按值核对。** `decode_internal_state_key(key)` 给出属主与子键，规则可以比较「属主等于钉住的绑定 id」或「键族是 `SequenceCounter` 且属主等于声明的序列名」，不比较前缀。`None` 表示不是计算状态键。
2. **上下文的签名没有改。** `ComputationContext` 的四个内部状态方法仍收字符串键，只查 `__axiom_` 开头。第二部分可以改为收 `InternalStateSlot`、由内核填入属主；内建调用都已经过 `*_state_key` 一类小函数，改动集中在这些函数上。
3. **应用自己的键。** 应用的计算今天可以用任意 `__axiom_*` 键存自己的状态，这样的键不属于任何键族。第二部分若只放行绑定的命名空间，需要给它们一个键族或一律拒绝。本部分没有加键族。
4. **触发键。** `src/computations/real_time.mbt:229`、`:386` 的 `realtime:<id>:<宿主>` 是同一种歧义，存在 `_ScheduledTrigger_`，不是内部状态键，没有动。
5. **清除的属主由调用方给出。** `clear_internal_state_in_tx` 不核对，归 (6c)。

## 6. 偏离、设计没有写明的取舍与请主 agent 知悉的事

1. **`StorageError` 多一个变体。** 用 `InvalidRecord` 不行：序列分配把它当作可重试的过期快照（`src/computations/scoped_sequence.mbt` 分配循环），拒绝会被重试掩盖。代价是穷尽匹配 `StorageError` 的下游代码要加一支。
2. **读旧格式的键也被拒。** `get_global_value("__axiom_avg__:…")` 一类读，原来得到值，现在报错。
3. **存不进库的子键被拒。** 宿主 id 含不成对的代理项，或在 PostgreSQL 上含 NUL 时，带它的状态键被拒。这样的宿主今天已经坏了，与计算无关：`E/probes/ill_formed_id.txt` 显示，native 在 PostgreSQL 上不报错地存成另一个 id，js 把代理项存成另一个字符，native 遇到代理项时进程退出。这是既有缺陷，不属本步，请定是否另行登记。这条检查只看子键，不看属主：计算 id 含这两种字符时，新键能存能读；旧行存在时都被拒，或因驱动报错、进程退出而停下，没有一种按「没有」继续（`E/probes/ill_formed_owner.txt`）。js 在 PostgreSQL 上，id 含 NUL 的计算每次访问状态都报驱动错误 22021，与修复前相同。
4. **SQLite 上宿主 id 含 NUL 时，布尔计数的整句 SQL 让位给逐行重算**，因为 SQL 里写不出这个键的转义。`38cca34` 用一条查宿主表的 `SELECT` 来判断，违反「整句重算不读宿主表」；既有测试 `src/migration/v2_set_backfill_and_keyset_resume_wbtest.mbt:1609` 在全量里失败。没有改这个断言，`21c9d46` 改产品：先写计数，再看写出的键里有没有 NUL，有则清掉并让位。计数因此改在宿主列之前写，让位时宿主没有被动过。
5. **清除不再用 `LIKE`。** SQLite 的 `LIKE` 不分大小写，旧代码清 `avg` 时也会清掉 `AVG`。
6. **查的是每次访问，不是启动时扫一遍。** 已删去的计算留下的旧行不妨碍别的计算。旧版本的进程与新版本同时运行时，旧版本仍会写旧键；新版本下一次访问这条状态就拒绝，不会误算，但混跑期间会报错。
7. **要改名的既有测试是三个文件**（主 agent 的更正）。`src/core` 全部在 native 上跑过，提到 `ScopedSequence` 的测试文件在 native 上逐个跑过，没有第四个因重名失败；全量也没有（`21c9d46`）。全量在 `38cca34` 上唯一的失败是第 4 条那一处。另有两个存储的模糊测试文件因新变体各补一支匹配。
8. **历史脚本。** `docs/axiom-v2-final-polish/reference/check_c01_perf_routing_locks.mjs` 的 C01-08、C01-09 在源码里找 `__axiom_bool__:` 字面，现在会报 fail。`ci.sh` 不跑它，没有改。
9. **P1、`mut48`、`mut50`、`mut51` 与闭合核对没有跑**，照 N-92 (4) 由验收者跑。`evidence/cycle-25/gate/07-ungated-storage-symbols.sh` 在 `21c9d46` 上为 0；`evidence/cycle-28/lane-a/06-new-pub-lines.sh` 多出的符号都对到 HX-156–HX-164。

## 7. 要登记账本的内容

- 第 6 节第 3 条（宿主 id 存入时被改写）：新的既有缺陷，建议登记为范围外。
- 第 6 节第 1、2、6 条：升级说明要写到，归 OOS-26。
- 第 5 节第 3 条：第二部分派发前或进行中要定。
