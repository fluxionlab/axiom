# 工作者提案（第 52 圈 A 路，M-04 第 (6b) 步第二部分：一个计算能碰哪些内部状态与触发器）

本文件是改动与验证的索引。判据：设计 D-19「内部状态键的命名空间」(a)(b)(d)，契约 1、契约 3，账本 N-66 (4)、N-85 (1)、N-90 (4)、N-92 (3)(4)、N-98 (1)(2)，以及主 agent 在本步进行中的四次答复（第 7 节）。`E/` 指本目录。

| 提交 | 内容 |
|---|---|
| `ff318d7` | 红测试，一个新文件与两个改了期望的既有文件 |
| `8b7dec2` | 修复、其余测试（台账的 `fix-commit`）；`src/` 在此定稿 |
| 其后 | 证据、台账、登记、本文件与 `retro-entry.md` |

## 1. 成立的性质与做法

**属主**（`src/runtime/write_authorization.mbt`）。上下文钉住的由「目标」扩为 `ComputationOwner{id, target}`，两项都取自绑定。内建、工厂构造、异步与直接注册的 handle 都改用声明的 id；默认 id 只在 `declared_computation_id` 一处算出。没有声明的 handle 用自己的 id，但它不得等于任何声明的 id 或另一个 handle 的 id，否则 `resolve_schema_handles` 报 `DuplicateComputation`，先于任何一次写。

**状态**。上下文的五个状态方法（读、锁、写、比较交换、增量）只收子键 `InternalStateSlot`。键由上下文拼：属主是钉住的 id；计数器的属主是绑定声明的序列名，绑定没有声明序列就拒绝。没有绑定在运行时全部拒绝。`get_global_value` 不再给出 `__axiom_` 开头的键。应用自选的键有了键族 `Application(name~)`，与内建键族同样落在自己的命名空间里。

「检查通过 ⇒ 性质成立」分三步：

1. 请求里没有属主，调用方写不出别人的键；
2. 任何两个不同（键族，属主）的命名空间不相交（第一部分的性质测试）；
3. 两条绑定不会有同一个 id 或同一个序列名（编译拒绝），没有声明的 handle 不会占用别人的 id（解析时拒绝）。

**区间预留**（TR-070、TR-071、TR-072）。属主由 `ComputationOwner::of_sequence` 推出：要有一条绑定，它的声明与调用方带来的逐字段相等，否则在开始写之前报错。分配函数再与绑定的声明比一次；两道检查各自去掉时另一道仍拦住（变体 s06、s07），一起去掉就被测试抓到（s08、s09）。

**定时器**。`schedule_timer` 只收宿主 id、可选的名字、到期时间等。计算 id、记录名与触发键由属主推出。触发键的编码对（计算 id，名字，宿主）单射，「没有名字」与「名字是空文本」不同（`src/storage/computation_timer_key.mbt`）。宿主的范围：全局目标没有宿主；属性与属性组必须有；实体与关系可有可无。引擎的钩子是公开的，所以它在写之前再核对一次请求与运行中的计算相符。

**旧格式的行**。照主 agent 的更正：一个存储第一次访问计算状态之前全表查一次 `_RealDictionary_`，有任何旧格式的行就报 `OlderInternalState`。没有查到才记住，查到时不记，清理之后不用重启。第一部分逐条对应的检查保留。旧格式的触发器：同一宿主上还有未触发的，新的排定与取消都被拒；它到期时报错、进死信。

**异步定义**。引擎里定义的 id 只作标签。排定、完成、作废、清理都按钉住的目标找定义，报错带声明的 id。一个计算有两个定义时拒绝：`setup` 时，或第二个引擎在 `setup` 之后才注册的，第一次排定或同步产出时。

## 2. 修改的文件

- **产品**：`git diff --stat 3a14500 8b7dec2 -- src ':!*_test.mbt' ':!*_wbtest.mbt'`，32 个文件，新文件一个（`src/storage/computation_timer_key.mbt`）。
- **公开接口**：`src/runtime`、`src/storage` 与根包三个 `.mbti`，native 与 js 相同，登记为 HX-165–HX-191。
- **既有测试**：24 个文件，`test-changes.md` 的两节「M-04 第 (6b) 步第二部分」。
- **新增测试**：六个文件，同上「新增测试文件」。
- **台账**：`docs/escaped-defects/2026-12-22-computation-reaches-state-of-another.md`。机制 `admission-policy`，N-90 (6) 要在 PR 描述里点出的条目数因此加一。

**第一部分的代码里改了什么**（都为接上规则）：

| 文件 | 改动 |
|---|---|
| `src/storage/internal_state_key.mbt` | 加键族 `Application`、`InternalStateSlot::family`；`older_format_key` 对名单外的 `__axiom_` 键一律拒绝；框架保留键的名单 `framework_key_prefixes`；全表查一次 `refuse_older_state`；自由函数 `clear_internal_state_in_tx` 改为 `ERStorage` 的方法，清除之前也查一次 |
| `src/storage/global_state.mbt`、`atomic.mbt`、`er_storage.mbt` | 每个按键入口改经 `admit_key`；存储多一个私有的「没有查到」标记 |
| `src/computations` 的键函数 | 由「拼出整个键」改为「给出子键」 |
| `src/storage/internal_state_key_test.mbt`、`src/migration/internal_state_key_wbtest.mbt`、`src/internal_state_key_test.mbt` | 前者改两块断言（主 agent 准许）；后两个只加测试块 |

没有发现第一部分的缺陷。

## 3. 验证命令与结果

PATH 按 AGENTS.md；PostgreSQL 只用 `127.0.0.1:55439` 的隔离库；在仓库根目录运行。`<暂存>` 是仓库外的一个目录。

| 检查 | 命令 | 结果 | 输出 |
|---|---|---|---|
| 先红 | `TMPDIR=<暂存> bash E/red.sh ff318d7 8b7dec2 3a14500 E/red` | 红测试文件 7 块全部失败；改了期望的两个既有文件 3 块失败；随修复写的、旧代码上能编译的五个文件里 7 块失败。native 与 js 相同 | `E/red/3a14500-*.txt` |
| 最近的既有测试在修复前 | `scripts/escape-proof.sh` 两条 | 都是 green，native 与 js | `E/red/nearest-3a14500.txt` |
| 后绿 | `bash E/green.sh 3a14500 8b7dec2 E/green` | 30 个文件合成一次调用，173 块全部通过，native 与 js | `E/green/` |
| 变体 | `python3 -I docs/write-surface-closure/evidence/process-review-3/variants.py "$PWD" 8b7dec2 <暂存> E/variants.json` | 37 个：35 个被抓到，都由清单里写的测试文件抓到；2 个等价（s06、s07，理由在清单里） | `E/variants.txt` |
| P1 | `TMPDIR=<暂存> bash E/p1/run.sh 8b7dec2` | TR-146–TR-149 与 `schedule_timer` 不再报出。运行时各组报 4 处：`insert_pending_task_in_tx`、`invalidate_unapplied_in_tx`、`upsert_scheduled_trigger_in_tx`、`cancel_scheduled_trigger_by_key_in_tx`；全部入口再加迁移的 11 处。都是放进 (6c) 的 | `E/p1/` |
| `ci.sh` | `bash scripts/ci.sh` | 退出码 0；`d18d8b9`（`src/` 同 `8b7dec2`）上 wasm-gc 90、native 1111、js 1078（基线 90、1084、1051）；其后只有记录的提交 | `E/ci.txt` |
| 新的公开符号 | `evidence/cycle-28/lane-a/06-new-pub-lines.sh`、`evidence/cycle-25/gate/07-ungated-storage-symbols.sh` | 多出的符号都对到 HX-165–HX-191（脚本不认 `pub let`，仍把 `external_process_settlement_prefix` 列为 MISSING，它登记在 HX-177）；后者为 0 | 无 |

**P1 的脚本与第 51 圈有两处不同**，写在 `E/p1/run.sh` 开头：

- 停止名单加 `own_state_key`。五个状态方法经它问规则，与 `authorize_write` 是同一种包装；脚本先核对它的函数体里规则在给出键之前，且只有这五个方法调它，不成立就停。
- 四处读语句补了判断（`E/p1/read-sites.tsv`，逐处写理由）。推导把没有判断的语句当作写；其中 `global_state.mbt` 的两处与 `set_backfill.mbt` 的一处是第一部分改写的，那时没有跑 P1。不补时另报 `ComputationContext::get_global_value`、`read_target_current_value`、`ExternalProcessEngine :: before_commit` 与迁移的三个函数，它们只经字典表的读到达。其余没有判断的语句仍当作写。

验收者用第 51 圈的脚本直接跑，会看到这些多出的行。

红测试文件在修复提交里改过实参与读状态的写法，因为被测方法的签名变了；断言没有放松，另加了一块正对照。`src/async_definition_name_test.mbt` 在旧代码上失败于 `setup` 报 `DuplicateComputation`，不是断言失败：那时标签就是计算的 id。

## 4. 性质的全称检查

| 性质 | 怎样检查 |
|---|---|
| 经上下文只碰自己的状态 | `src/runtime/state_authorization_wbtest.mbt`，两库：每种属主 × 15 种子键 × 5 个方法。库里预先放好 8 个名字 × 15 种子键的状态，每次之后比较全表，改动的行恰是允许集里的那一行 |
| 只为自己的绑定排定、取消 | 同一文件第二块：每种属主 × 有无宿主，收到的请求逐字段比较；`src/computation_timer_test.mbt` 第四块：引擎收到别人的计算 id、记录、宿主、触发键时都拒绝 |
| 没有绑定在运行时允许集为空 | 同一文件第一、二块里属主为 `None` 的各行；`src/computation_state_scope_test.mbt` 第二块，由钩子端到端 |
| 内建计算的全部合法写装得下 | `ci.sh` 的全量没有失败；十二个键族各有派发场景（第一部分的文件） |
| 有旧格式的行时没有一条路径继续 | `src/internal_state_key_test.mbt` 新加的一块：`setup`、没有调用过 `setup` 的控制器、预留的三个入口、清理之后恢复；`src/migration/internal_state_key_wbtest.mbt` 新加的一块：迁移的重算 |

**控制器与存储的实例普查**（更正第 2 点）：`ERStorage` 只在四处新建。`controller.mbt` 一处，每个控制器一个，状态都经它。`external_process.mbt`、`scheduled_trigger.mbt` 的后备各一处，只碰结算键与记录。`recompute_executor.mbt` 一处，临时 schema，只算视图成员。没有一处每次重查，也没有一处漏查。

**保留键的名单**（更正第 4 点）：只有 `__axiom_ep_settled__:` 一族。

**定时器宿主的普查**（第 5 项）：宿主不在目标记录之内的只有既有测试里的 `V2JobFenceTrackerHandle`，照主 agent 的第三次答复处理。内建计算里只有 `RealTime` 排定时器，宿主都是目标的记录。

## 5. 代价

- 状态：每个控制器一生多一条查询，每次访问不多。
- 定时器：每次排定或取消多一条查询，有部分索引 `…_older_timer_host`，升级后的库里索引为空。
- 异步钩子：不多。
- **`Serializable` 下的冲突**：全表查一次会让两个都是第一次访问状态的并发事务相撞，后提交的那个报 40001。只有一个在查时不撞（`E/ssi-probe.cjs`、`E/ssi-probe.txt`，在隔离库上：`one looks` 两个都提交，`both look` 一个 40001）。「没有查到」在回滚时也保留，所以重试那一次不再查，一个事务至多因此多重试一次（探针直接发 SQL；重试这一步是读码得出的，没有用控制器实测）。这次查询在事务里做，回滚不影响它的结论：旧格式的行不会由新版本写出。

## 6. 偏离、设计没有写明的取舍与请主 agent 知悉的事

1. **C2-65 的 G 组换了调用。** `src/v2_patch_and_rsm_contracts_test.mbt` 的 `forbid_non_internal_dict` 以任意键调用 `set_internal_state`；方法改收子键之后写不出这个请求，改为经 `set_owned_global_value` 写同一个键。断言没有动。这一处没有事先问，它属于签名变化，但不只是换实参；请核对 C2-65 的处置是否要补一句。
2. **`set_internal_state` 的能力参数不再是性质所需**：属主钉住之后，应用拿到它也只能写自己的状态。没有去掉，请定去留（与 TR-147 的裁定有关）。应用的 Custom 计算要存自己的状态，现在用不收能力参数的 `atomic_increment_internal_state` 与 `atomic_compare_and_set_internal_state`。
3. **`declared_async_computation` 等辅助函数公开**，因为异步引擎与迁移在别的包里。都是纯函数。
4. **`src/async_computations/scheduled_trigger.mbt` 到期时的宿主检查**原来只看实体，现在关系也看；旧代码在关系上不检查，直接触发。
5. **`spec_name` 列**原来从载荷里取 `computation_id` 或 `spec_name`，取不到就用触发键；现在就是计算的声明 id。
6. **`clear_computation_internal_cache_in_tx` 不清** `Application`、`StateMachine` 与计数器的状态。前者是应用的，重算时是否该清没有规定；后两者照旧。请定是否归 (6c)。
7. **空作用域的预留**：编译拒绝空作用域的序列，预留只收声明的，所以 `normalize_scope_key_for_spec` 里空作用域的一支现在到不了。没有删。
8. **没有做的**：放进 (6c) 的各项；第一部分的代码没有别的改动。
9. **性质依赖的两个前提，都已登记为范围外**：
   - schema 在编译之后不变（OOS-09）。属主声明的序列从 `resolved_bindings()` 查，它返回的是共享的数组。
   - 没有实体或关系与框架表同名（OOS-24，N-78 定为另立任务）。编译与 `setup` 都接受名为 `_RealDictionary_` 的实体。用一次性的探针试过只声明 `key` 一列的情形：库里建出的是只有实体各列的表，两库都在第一次写状态时报缺列。把框架表的各列都声明出来时会怎样没有试；读码看，`find_records` 会读到那张表。
10. **顾问没有给出意见**：按要求在产出与记录提交之后调用了一次，超时。没有再调。代替它做的是对读取一侧再查一遍，结果就是上一条。

**一条声明为异步的绑定排了任务、而没有引擎持有它的定义时**（主 agent 第四次答复第 6 处的问题）：每个钩子都不认它，任务不入队，不报错。改动之前标签对不上或没有引擎时也一样，是既有行为，并入 OOS-28。本步新造成的只有已准许的那一种：标签相同而目标没有绑定，原来报错，现在不认。同一类的还有：控制器没有定时器引擎时 `schedule_timer` 不做事；`async_return` 的上下文没有钩子，在那里排定时器也不做事。两者都是既有行为。

## 7. 主 agent 的答复与照办情况

| 答复 | 结论 | 落实 |
|---|---|---|
| 一、第 1、2 项 | 准许改 id 钉住测试与区间预留测试 | `ff318d7`；`test-changes.md` |
| 一、第 3 项 | 异步定义的 id 只作标签，条件是任何查找都不能查到别人的 | `src/async_definition_name_test.mbt`；迁移从绑定取任务表，不按标签查 |
| 一、第 4 项 | 没有声明的 handle 用自己的 id，条件是不与别人重 | `resolve_schema_handles`；`src/runtime/computation_taken_id_test.mbt` |
| 一、第 5 项 | 触发键单射；旧格式的触发器不静默；宿主普查 | `src/storage/computation_timer_key_test.mbt`、`src/computation_timer_test.mbt`；第 4 节 |
| 二（取代一的第 6 项） | 全表查一次 | 第 1、4、5 节 |
| 三 | 准许改「Two-phase hook assertion 7」，三个条件 | 端到端正对照与五种目标的宿主检查在 `src/computation_timer_test.mbt`；升级说明见第 8 节 |
| 四 | 准许六组断言与 `scheduled_trigger_test.mbt` 三处 | 晚注册的第二个引擎原来会插两条任务，现在拒绝，标签相同、不同各一例；属性组按 `source_key()` 比较，与列的次序无关 |

照「同类以后直接改」改的、没有逐个问的断言：没有超出上面各组的。

## 8. 要登记账本的内容

- **归 OOS-26 的升级说明**：
  1. 升级时先停掉旧版本。残余：查过之后，仍在运行的旧版本又写入应用自选键或里层 id 不同的旧行，不会被发现。
  2. 要清理或改写的键：全部 `__axiom_` 开头、不是 `__axiom_state__:` 也不是 `__axiom_ep_settled__:` 的行。包括旧版本留下的 `__axiom_st_prog__:`、`__axiom_seq_alloc__:`、`__axiom_seq_pa__:`，与已删去的计算留下的行。
  3. 旧格式的触发器要改写触发键或删掉重排。
  4. 应用代码要改的：上下文的状态方法收 `InternalStateSlot`，自选键用 `Application(name~)`；`schedule_timer` 的参数；`TimerScheduleRequest::new` 的 `computation_id`；handle 自报的 id 不再使用，应用的 `on_async_scheduled` 钩子收到声明的 id；预留只收与声明相等的序列；一个计算只能有一个异步定义。
  5. 全局目标的计算排的定时器没有宿主，「到期时宿主行已删则跳过」不再适用：要自己取消，或在重算时处理已不存在的记录。
- **归 OOS-28**：第 6 节末段的三种「不报错地不做事」。
- **新的既有缺陷，建议登记**：应用可以声明名字以 `__axiom_` 开头的字典，今天编译通过。它不会与状态键相撞，但现在每次按键访问都被拒，它的行也会被当作旧格式，挡住所有计算状态。是失败关闭，编译时就该拒绝。
- **待定**：第 6 节第 1、2、6 条。
