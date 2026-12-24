# A computation could read and rewrite the state another computation keeps, and set or cancel its timers

```escaped-defect
issue: #23
tier: full
mechanism: admission-policy
module: runtime, computations, async_computations, storage
lanes: contract, facade-e2e, wbtest, pg
status: closed
fix-commit: 8b7dec2
```

本条是写面关闭任务（`docs/write-surface-closure/`，下称「该任务」）的执行结论：评审账本 N-66 (4)、N-85 (1)、N-92 (3)、N-98，判据见设计 D-19「内部状态键的命名空间」(a)(b)(d)，在该任务 M-04 第 (6b) 步的第二部分修复。

修复与跟踪：按该任务价值判断 P-13，跟踪去向是该任务的设计与评审账本，不开 issue、不在 issue 上评论。

证据目录：`docs/write-surface-closure/evidence/cycle-52/lane-a2/`，下面简写为 `E/`。

## Escaped defect

- 症状：
  1. 应用的一个计算在回调里拿另一个计算的状态键调用上下文方法，能读到、改掉、锁住它在两次事件之间保存的值，例如平均值背后的和与个数；之后那个计算的派生值就是错的，不报错。没有计算在运行的钩子也能这样做。
  2. 应用构造的 handle 报的 id 与声明的不同时，它的状态存在自报的 id 下。这个 id 恰是另一条绑定的 id 时，两个计算共用状态：总和得到 122.4，应为 4。
  3. 区间预留的三个公开入口用调用方带来的序列声明发号，步长、作用域与 schema 不同也照发，schema 没有声明的名字也发。
  4. 一个计算能以任意触发键排定、取消定时器：取消别人的，或让别人的在别的宿主上触发。id 含分隔符的两个计算的触发键还会相同，后排的覆盖先排的。
- 证据（测试输出）：`E/red/3a14500-native.txt`、`E/red/3a14500-js.txt`，两库。
- 层：runtime（`ComputationContext` 的状态与定时器方法、handle 的解析）；键由 computations 拼好后交进来。
- 根因（机制，而不是看得见的失败）：
  - 上下文方法收整个键，只查它以 `__axiom_` 开头。「这是谁的状态」由调用方写进字符串，没有一处拿它与正在运行的计算比较。
  - 属主只钉住了目标，没有钉住 id；id 取 handle 自报的。
  - 定时器请求由计算自己填满全部字段，包括触发键、记录名与宿主 id，钩子照收。
- 最近的现有测试（路径）：
  - `src/v2_patch_and_rsm_contracts_test.mbt` 的 `computation_context_encapsulation: unauthorized writes …`：逐个方法核对计算写不属于它的列、行与字典项被拒，两库；内部状态只有「键不以 `__axiom_` 开头」一例。
  - `src/runtime/computation_owner_pinning_test.mbt`：核对目标被钉住；id 只核对「后来再报别的也不变」。
  - 应负责的 lane：contract（`src/runtime`，准入规则），facade-e2e（两库）。
- 逃逸证明：在红测试提交 `ff318d7` 的检出里，`bash scripts/escape-proof.sh src 3a14500 'computation_context_encapsulation*'` 与 `… src/runtime 3a14500 'computation owner pinning*'` 都是 `ESCAPE-PROOF: green`，native 与 js（`E/red/nearest-3a14500.txt`）。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：既有测试按「写到哪张表的哪一列」枚举请求；状态与定时器存在框架表里，枚举里没有「属主」这一维，只有「是不是框架的键」。
- 要补的覆盖（层、推导方法、目标文件）：
  - 规则 `src/runtime/state_authorization_wbtest.mbt`，两库：每种属主 × 每种子键 × 每个上下文方法，允许集手写在测试里，与实际改动的行逐项比较；定时器的每种属主 × 有无宿主。子键的种类新增一种时，文件里的表要补，否则新种类没有覆盖。
  - 端到端 `src/computation_state_scope_test.mbt`、`src/computation_timer_test.mbt`、`src/runtime/computation_taken_id_test.mbt`、`src/async_definition_name_test.mbt`，两库。
  - 键的性质 `src/storage/computation_timer_key_test.mbt`。
  - 判别：`E/variants.json`，结果在 `E/variants.txt`。
- 类别普查（修复后；B）：计算状态与定时器的每一条到达路径。

  | 路径 | 状态 |
  |---|---|
  | 上下文的五个状态方法（读、锁、写、比较交换、增量） | 只收子键，属主由钉住的绑定给出；没有绑定在运行时拒绝 |
  | `ComputationContext::get_global_value` | 拒绝 `__axiom_` 开头的键 |
  | `find_records` 等按记录名读写的方法 | 两张框架表不是 schema 里的记录，写不出请求 |
  | 区间预留的三个入口 | 属主由声明的序列推出，声明不相等就在写之前拒绝 |
  | 内建序列 handle 分配号码 | 与绑定的声明比较，不相等就拒绝 |
  | `ComputationContext::schedule_timer`、`ScheduledTriggerEngine` 的 `on_schedule_timer` | 前者只收宿主、名字与时间；后者是公开的，写之前再核对一次 |
  | `insert_pending_task_in_tx`、`invalidate_unapplied_in_tx`、两个触发器引擎的 `before_commit` | 同一机制；归该任务第 (6c) 步 |
  | 迁移的 11 处写声明 | 第 (6c) 步修复：`2026-12-22-migration-writes-what-a-computation-does-not-own.md` |

- 持久化的旧数据：
  - 旧格式的状态键说不清是谁的，库里有任何一行时，没有一条路径读、写、锁、删计算状态而不报错（`OlderInternalState`），清理之后不用重启。测试在 `src/internal_state_key_test.mbt`、`src/storage/internal_state_key_test.mbt`、`src/migration/internal_state_key_wbtest.mbt`。
  - 旧格式的触发器：同一宿主上的排定与取消被拒，到期时报错、进死信。
- red-first 证明（修复后；命令与结果）：
  - 修复前：`TMPDIR=<暂存目录> bash E/red.sh ff318d7 8b7dec2 3a14500 <输出目录>`：红测试文件七块全部失败，改了期望的既有文件三块失败；随修复写的、旧代码上也能编译的五个文件里七块失败。native 与 js 相同。
  - 修复后：`E/green/`，在 `8b7dec2` 上全部通过。
- 最小 schema 复现（下游报告时必填）：不适用（该任务的评审查出）。
- 依赖缺陷（仅 C2）：不适用。
