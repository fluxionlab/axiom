# Two computations shared a key for their internal state when an id contained the separator, and rebuilding one deleted the state of the other

```escaped-defect
issue: #23
tier: full
mechanism: incremental-derivation
module: storage, computations, migration
lanes: contract, facade-e2e, wbtest, pg
status: closed
fix-commit: 38cca344561a0d89b49865b94b2050f678f83fa0
```

本条是写面关闭任务（`docs/write-surface-closure/`，下称「该任务」）的执行结论：评审账本 N-66 (4)、N-68，判据见设计 D-19「内部状态键的命名空间」(c)，在该任务 M-04 第 (6b) 步的第一部分修复。

修复与跟踪：按该任务价值判断 P-13，跟踪去向是该任务的设计与评审账本，不开 issue、不在 issue 上评论。

证据目录：`docs/write-surface-closure/evidence/cycle-52/lane-a/`，下面简写为 `E/`。

## Escaped defect

- 症状：
  1. 计算 `avg`、`avg:b` 都按宿主求平均值，宿主 id 为 `b:h` 与 `h`。第一轮写入之后，`avg:b` 在一个宿主上得到 500.5，应为 1000。`global`（宿主 `dict_c:__global__`）与默认 id 为 `global:dict_c` 的计算同样：得到 5.5，应为 10。
  2. 迁移只改了 `avg` 与 `global` 的声明。重算它们时，`avg:b` 与 `global:dict_c` 的状态行也被删去：四行只剩两行。
- 证据（测试输出）：`E/red/c81230d-native.txt`、`E/red/c81230d-js.txt`，两库。
- 层：computations 与 migration 各自拼键；存储只见到字符串。
- 根因（机制，而不是看得见的失败）：
  - 状态键是「键族、计算 id、子键」用 `:` 直接相连，不带长度也不转义。绑定的显式 id 与宿主 id 都可以含 `:`，不同的三元组因此得到同一个字符串。
  - 迁移按「键族、计算 id、`:`」的前缀删，`avg` 的前缀也是 `avg:b` 的键的前缀。
  - 拼接散在两个包约三十处，没有一处给出「某个计算的键有哪些」。
- 最近的现有测试（路径）：
  - `src/computations/numeric_agg_contract_test.mbt` 的 `Average transactional sum/count persistence…`：核对平均值的状态键与回滚，id 取默认值，宿主 id 由库分配。
  - `src/migration/v2_modular_migration_contract_wbtest.mbt` 的 `MigrationDependencyGraph v2 channels…`：核对清缓存不碰别的 id，对照取 `Order.min_amt` 与 `Order.min_amt_2`，前者加 `:` 不是后者的前缀。
  - 应负责的 lane：contract（`src/storage`，键的性质）、facade-e2e 与 wbtest（两库）。
- 逃逸证明：`bash scripts/escape-proof.sh src/computations c81230d 'Average transactional sum/count*'` 与 `… src/migration c81230d 'MigrationDependencyGraph v2 channels*'` 都是 `ESCAPE-PROOF: green`，native 与 js（`E/red/nearest-c81230d.txt`，在红测试提交的检出里运行）。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：既有测试变化的是键族、宿主与值，id 只取默认写法，宿主 id 只取库分配的。缺的维度是 id 与子键里的字符：编码自己的分隔符，以及一个 id 加分隔符恰是另一个 id 的开头。
- 要补的覆盖（层、推导方法、目标文件）：
  - 性质 `src/storage/internal_state_key_test.mbt`：约一百个文本（分隔符、长度的写法、转义符、NUL、不成对的代理项、`LIKE` 的通配符、大小写、键自身，加按固定种子取的短串）两两作 id 与子键，遍历全部键族与子键形状。断言解码得回原来的三元组，所以编码是单射；任何两个（键族，id）的命名空间互不为前缀；SQL 里拼出的宿主键等于编码函数的输出。
  - 端到端两库 `src/internal_state_key_test.mbt`、`src/internal_state_key_joined_test.mbt`；迁移两库 `src/migration/internal_state_key_wbtest.mbt`。
  - 判别：`E/mutations.py`，结果在 `E/mutations.txt`。
- 类别普查（修复后；B）：`E/census.txt`，在 `21c9d46` 上（`fix-commit` 之后的一次修正，见下）。

  | 位置 | 状态 |
  |---|---|
  | 拼键的函数 14 个（`src/computations`），迁移 3 处（状态机重映射、序列播种、布尔计数的整句 SQL） | 都调用 `internal_state_key`（第 1 节）；非测试代码里没有别的旧键族字面（第 2 节） |
  | 按前缀删的两处（`clear_computation_internal_cache_in_tx`、`set_backfill.mbt`） | 都改为 `clear_internal_state_in_tx(owner, families)`，不收前缀字符串 |
  | `__axiom_ep_settled__` | 不受影响：过程名是编译核对过的标识符，不属于任何计算 |
  | `src/runtime/scheduler.mbt` 与 `real_time.mbt` 的触发键 `realtime:<id>:<宿主>` | 同一机制，不是内部状态键；归该任务第 (6b) 步的第二部分 |

- 持久化的旧键：键的格式变了，已有数据库里的状态在旧键下。只换编码会把它当作没有：旧计数 41 存在时下一个号是 1。所以存储层按键读写字典表的每个入口先看旧格式是否存着同一条状态，有则以 `StorageError::OlderInternalState` 拒绝，不读、不写、不删；红测试覆盖全部十二个键族的派发与迁移的重算、播种、布尔计数，状态机改名的一块与每个入口的穷举随修复提交。改写旧键不在该任务内（OOS-26）。
- 修复之后的一次修正（`21c9d46`）：`fix-commit` 为了知道有没有宿主 id 含 NUL，在 SQLite 上对宿主表多跑一条 `SELECT`，违反整句重算不读宿主表的约定；既有测试 `src/migration/v2_set_backfill_and_keyset_resume_wbtest.mbt` 在全量里查出。改为看这条语句自己写出的行。
- red-first 证明（修复后；命令与结果）：
  - 修复前：`TMPDIR=<暂存目录> bash E/red.sh 4176e0c c81230d <输出目录>`：根包 12 块失败 10 块，迁移 6 块全部失败，native 与 js 相同，都是断言失败。补充的三块也都失败（`E/red/joined-c81230d.txt`）。通过的两块是对照。`scripts/escape-proof.sh` 对 `c81230d` 同样是 `ESCAPE-PROOF: red [test-failure]`。
  - 修复后：`E/green/`，在 `21c9d46` 上全部通过。
- 最小 schema 复现（下游报告时必填）：不适用（该任务的评审查出）。最小 schema 是 `src/internal_state_key_test.mbt` 的 `isk_shared_key_schema`。
- 依赖缺陷（仅 C2）：不适用。
