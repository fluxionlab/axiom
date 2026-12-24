# 第 55 圈 B 路 · 验收：文档同步、README、升级说明与公开接口的文档注释（M-07 第 (1) 步）

交验 `a71680e1`，起点 `5fddb752`，产品代码 M4 = `3292a25a`，对照 `main` = `e225a675`。

## 结论

| 部分 | 判定 |
|---|---|
| 升级说明 | **不接受**：第 1.1 节让读者删掉 `KeyedProjection` 的状态再重算，照做会丢数据（卡片 1，阻塞）；第 1 节的次序与第一次迁移写得不对、不全（卡片 2，阻塞）。另有 3 处照改。其余抽核的都成立 |
| 现有文档 | 接受 |
| 接口注释 | 接受 |

两张卡片都在第 1 节。改完只续验第 1 节与三处照改。

## 1. 升级说明

### 1.1 怎样核的

- 在模块之外另建一个应用模块，分别依赖 `main` 与交验的 axiom。`main` 的那个造库（SQLite 文件），交验的那个照说明升级，再增、改、删几行看派生值。源码与输出在 `probes/`。
- 「现在的写法」用同一个模块外的应用编译。
- 接口差异逐个名字对过说明全文。说明里没有写名字的，或由所在一行的概括包住，或只有内核调用；漏了两个（照改 1）。

### 1.2 会丢数据或停不下来的，全部核过

| 说明里的话 | 结果 | 依据 |
|---|---|---|
| 库里有一行旧键就全部拒绝；查旧键的 SQL | 成立（SQLite） | 与 `internal_state_key.mbt` 的 `older_rows_sql` 一致；处理前拒绝，处理后 0 行 |
| 查过一次没有旧数据之后就不再查 | 成立 | `ERStorage::refuse_older_state` |
| 聚合、极值删掉后重算 | 成立 | `state-upgrade.txt`；`state-upgrade-hosts.txt` 场景 g：经多对多关系的求和、平均、全部满足，全局的平均与最大值。没有遇到 `__axiom_sum__` 键 |
| 聚合与状态机的键改写后照常 | 成立 | `state-upgrade-hosts.txt` 场景 f，状态机接着原来的状态走 |
| **投影删掉后重算** | **不成立** | 卡片 1 |
| 序列、`Transform` 的状态改写后照常 | 成立 | 场景 C：序列接着给 3 号，行不重复 |
| `Transform` 的状态删掉后认不出已有的行 | 成立 | 场景 D：旧行留下，另造三行 |
| 旧计时器到期报错，重试用尽进死信 | 成立 | `old-timer-dead-letter.txt`，第 6 次进死信 |
| 改写后的计时器照常触发 | 成立 | `async-timers.txt` |
| 任务表改名后任务保留，不改名时留在原处 | 成立 | `async-timers.txt` |
| 先停旧版本，任务要等做完 | 两句的次序相反 | 卡片 2 |
| 升级后第一次迁移「没有试过」 | 试了，有的库必须先迁移才能启动 | 卡片 2 |
| 有计算时迁移会多建计时器表 | 成立 | `schema_needs_scheduled_trigger_table` |

说明只说「用一次迁移重算」，没有说要换计算的 `version`；不换，迁移什么也不重算。上面这些聚合删了状态又不换 `version`，再增、改、删几行，值仍然对（`state-upgrade-hosts.txt` 场景 h）；投影不是这样（卡片 1）。

### 1.3 抽核其它行为

用探针核过，native 与 js 输出相同（`behaviour.txt`、`schema-and-engines.txt`）：

- 第 3 节：外层作用域报 `Reentrant`；`Abort` 之下接住两种被拒的派发（没有这个交互、选项不合法）之后，事务都不能提交；`Continue` 可以；过期的动作上下文报错；`is_active` 变为 `false`。
- 第 4 节：批量写一半失败被接住，不留行，派发提交，派生值正确。
- 第 5 节：结果里有别的列报 `ComputationFailed`，经上下文写报 `DerivedFieldWriteForbidden`；没有声明 `_isDeleted_` 的不能删行；写了再 `Skip` 照样生效；应用状态没有旧值时，两个原子方法都能写入，所以可以代替 `set_internal_state`；`get_global_value` 拒绝框架的键；没有计时器引擎时悄悄不做事；目标是一列而不给 `host_id` 时拒绝。
- 第 6 节：没有挂接的 `fail_outbox`；引擎 schema 不同；没有异步声明；一个计算两个定义；任务表重名。错误的种类都与说明相符。
- 第 7 节：两个属主（同一列、视图与基表、互斥的两个视图、合并实体与输入）；投影的键列；三种重名；`__axiom_` 字典，`Schema::new` 也查。外键列一条只读了码。
- 第 9 节：两种 `ExternalBlobReadError`。
- 第 11 节：动作的原子写能改写由计算拥有的全局键。

只读码：第 4 节的重试范围与保存点名字，第 5.4、5.5 节的让出与期限，第 8 节里状态的清与不清、分两次迁移、任务作废。都成立，除照改 2。

### 1.4 限度一节与写法

- 后果表与 `lane-c-survey/survey.md` 第 3 节逐行相符，OOS-09 说得不比实际窄。其它限度与登记相符。
- 内部编号只在第 11 节句末括注，每句不看编号也读得懂，末行说明了去处。可以接受。
- 各节自足，除卡片 2 所说的次序外，编排合理。

### 1.5 与自列清单对照

| 自列的 | 说明里 |
|---|---|
| A1 至 A9、A11 至 A15 | 都有 |
| A10 | `ensure_group_host_by_key`、`advance_external_process_fence` 没有写（照改 1），其余都有 |
| B1 至 B14 | 都有；B1、B2 写得不对或不全（卡片 1、2） |
| 丙 | 除 OOS-28 外都有（第 6 节） |
| 丁 | 第 3 条命中（卡片 1），第 4 条命中（卡片 2），第 9 条命中一半（照改 2）；其余没有写错 |

工作者的提案把 A10 的两个方法归为「对应用没有影响」。在 `main` 上它们不带能力参数，前者任何以一列为目标的计算都能调，后者钩子的上下文能调。

## 2. 现有文档

- 改过的句子逐句核过，都成立：README 的一句；画像的读写方法、写入入口、两个内部包、能力参数的规则；唯一写者定理的共管特例与外键列，与 `check_column_owners` 逐支相符；非 `Get` 交互的隔离级别，与 `dispatch_static_isolation` 和业务事务的 `dispatch` 相符。
- 按已删与带能力参数的名字，以及「直接写、低层、绕过、句柄、钩子、direct、low-level、seed」几种说法，检索了 README、`AGENTS.md`、画像与 `docs/architecture/`：没有把关闭的写面写成对外契约的句子。
- README 的 7 个文档测试在 native 与 js 上都通过，用 SQLite 内存库。

## 3. 接口注释

- **只动了注释**：`probes/strip.py` 去掉整行注释后比较 `3292a25a` 与 `a71680e1` 的 `src/`、`moon.mod`、`scripts/`，两边各 480 个文件，16 个有变，去掉后全部相同；变动的行都以 `///` 开头。
- `moon check --deny-warn`、`moon info` 在 native 与 js 上，`moon fmt --check`，都通过；工作树无改动，接口文件与 M4 相同。
- 改过的注释逐处读码，都成立。重点核的：第一阶段的轮数（`propagate_mutations_with_phase1_in_tx`，只有两个引擎调用它，超过上限报错）；原子写之后 `update_fact` 的事件包含它（`merge_tx_baseline_snapshots_into_events`）；`FullSnapshot` 是哪两个方法的默认值；整行旧值的登记途径。
- 没有改的公开注释，用另一组词（immutable、standalone、direct、low-level、compatible、旧的方法名与返回事件的说法）扫过，逐条看：没有同类的漏。`EventSource` 仍写 Immutable，它的字段里没有数组，说法成立。

## 4. 缺陷卡片

### 卡片 1：照说明删掉 `KeyedProjection` 的状态，重算不出来，之后会丢行（阻塞）

- **位置**：`upgrade-notes.md:26`、`:27`。
- **现象**：说明把投影列在「删掉之后用一次迁移重算」里。照做：换了 `version`，迁移失败，报 `UnrebuildableComputation`；不换 `version`，迁移通过，但投影忘了每一行有哪些来源，之后删掉同组的一个来源，还有别的来源的投影行也被删掉。
- **证据**：`main` 造的库里，来源 s1、s2 同属 `g` 组。删掉投影的状态后，新增 s4 再删掉它，`g` 行消失，s1、s2 还在（场景 A、B，native；场景 B，js）。改写键而不删的场景 C，`g` 行还在，值为 5。
- **根因机制与模块**：证据归属或范围误差；`docs/write-surface-closure`。分类按「状态能不能由数据推出」来定，没有对照迁移真正能重建哪些计算。拒绝在 `src/migration/diff_validation.mbt`，已登记为 OOS-31 (1)。
- **能否在基线复现**：不能，`main` 没有这份说明。迁移不能重建投影是已登记的既有行为，不在本步修。
- **逃逸证明**：工作者的 `check-docs.sh` 只造了一个序列的计数器，核 SQL 与拒绝，没有任何一步删掉状态再重算。提案第 7 节写明整个升级过程没有走过，说明里却没有把这一句标成没有试过。
- **逃逸类别**：B。
- **同类普查**：说明里让读者「重算」的共四处，除本处外还有 `:40`（换 `version` 重算）、`:50`（重算有关的计算）、`:175`（重算以前可能算错的派生值）。目标是实体或关系的 `KeyedProjection` 与 `Custom` 换 `version` 都走不通（后者依 OOS-31 (1)，本次没有跑），由事件驱动的计算要给重建处理器。序列与 `Transform` 的两条已跑，成立。
- **补救要达成的**：
  1. `KeyedProjection` 归到「只能改写」，写明删掉的后果。
  2. 写明重算要换计算的 `version`，哪些计算换了也重算不出来；另外三处与它一致。
  3. 给出旧键到新 `slot` 的对照。现在只说用 `internal_state_key(owner, slot)` 算，读者不知道旧键的哪一段对应哪个 `slot`，而序列、状态机、`Transform`、投影都必须改写。对照见下，值不用改。
  4. 改后的说明在 `main` 造的 SQLite 库上走一遍，至少含投影；没有走过的种类在说明里标明。
- **阻塞判断与依据**：阻塞。升级说明正是本步要求写的对象，这一条照做会丢数据（概念 8；REQ-08）。

旧键与新 `slot`（`<h>` 是宿主 id，全局的旧键写 `__global__`，新 `slot` 用 `host_id=None`）。要改写的只有这些种类，从 `main` 的非测试源码得出。除 `__axiom_sum__` 外，每一种都用探针改写过，之后的值都对；探针里的求和没有写出 `__axiom_sum__` 键（它们的状态在 `agg_item` 里，或直接用 SQL 增量），这一行只读了码。应用自己取名的状态见 5.3。`<id>` 要换成 M4 上声明的计算 id：没有写 id 的绑定是 `global:<名>`、`entity:<名>`、`relation:<名>` 或 `<实体>.<列>`，两版相同；`main` 上由 handle 自报 id 的，旧键里是自报的那一个，要换（这一种没有试）：

| 旧键 | `slot`（`owner` 除序列外都是 `<id>`） |
|---|---|
| `__axiom_agg_item__:<id>:<h>:<连接 id>` | `JoinItem(host_id, link_id)` |
| `__axiom_sum__:<id>:<h>` | `Sum(host_id)` |
| `__axiom_avg__:<id>:<h>` | `Average(host_id)` |
| `__axiom_bool__:<id>:<h>` | `BooleanCounters(host_id)` |
| `__axiom_ext__:<id>:<h>` | `Extremum(host_id)` |
| `__axiom_sm__:<id>:<h>` | `StateMachine(host_id)` |
| `__axiom_rt__:<id>:<h>:last`、`:next`、`:gen` | `RealTime(part=LastTime、NextTime、Generation, host_id)` |
| `__axiom_kp_key__:<id>:<键>` | `ProjectionKey(canonical_key)` |
| `__axiom_kp_src__:<id>:<别名>:<来源 id>` | `ProjectionSource(source_alias, source_id)` |
| `__axiom_tf__:<id>:<来源 id>` | `TransformSource(source_id)` |
| `__axiom_tf_idx__:<id>` | `TransformIndex` |
| `__axiom_seq__:<序列名>:<scope_json>` | `owner` 是序列的名字，`SequenceCounter(scope_json)` |
| 计时器 `realtime:<id>:<h>` | `ComputationTimer::{ computation_id, name: None, host_id }.key()` |

没有写 id 的全局、实体与关系计算，id 里就有冒号，所以不能按冒号切开，要按应用已知的 id 去认。

### 卡片 2：升级的次序自相矛盾，第一次迁移漏了一种必须处理的情形（阻塞）

- **位置**：`upgrade-notes.md:11`、`:44`、`:46`。
- **现象**：
  1. 第 11 行先停旧版本再处理数据，第 44 行要「升级前等任务做完」。停了之后没有进程去做；照第 11 行的次序，不改名的旧表里的任务就此留下。次序里也没有写迁移在哪一步。
  2. 第 44 行只对列不按字典序写的说会受影响；其中一句提到上一版清单记下的「也可能是第三个名字」，没有说后果。第 46 行说第一次迁移没有试过。实测：几列的异步计算，按字典序写、表名没变的，也可能受影响。schema 一字不改，`MigrationEngine::setup` 报 `ManifestMismatch`；迁移要求裁定这个计算，推荐 `Changed`，并要 `async-completion-handler`。读者会以为自己不受影响，升级时才发现启动不了。
- **证据**：`async-decisions.txt`（`main` 造库，SQLite native）。`[name, nb]` 与 `[nb, name]` 都这样；`[name, code]` 直接通过。裁定 `Changed` 并给处理器：迁移成功，没有应用的任务被作废。裁定 `Unchanged` 或 `StateOnly`：迁移成功，任务行还在；它们之后能不能正常送达没有试。
- **根因机制与模块**：多副本漂移；`docs/write-surface-closure`。次序在第 11 行与第 44 行各写一遍，不一致。第 2 点的来源：上一版清单里的列按「先比长短、再比字母」排，新版的表名按字典序排，两种次序不同时清单就对不上，与声明里怎样写无关。
- **能否在基线复现**：不能，`main` 没有这份说明；清单的变化是 M4 上已接受的行为。
- **逃逸证明**：工作者的检查没有用旧版造过库，也没有跑过迁移；提案第 7 节已写明整个过程没有走过。
- **逃逸类别**：B。
- **同类普查**：第 1 节其余的先后说法（计时器、多建的表、派生值）没有别的冲突。
- **补救要达成的**：一处写全次序，包含等任务做完与迁移两步，其它各处与它一致；按两种次序是否不同，写明哪些库必须先迁移、会被问什么、各种裁定对任务与派生值的后果，并标明只在 SQLite 上试过。
- **阻塞判断与依据**：阻塞。同卡片 1，内容正是本步要写的对象，照做会漏任务或启动不了。

## 5. 照改清单

1. `upgrade-notes.md`，第 5.2 节末（`:130` 之后）加一条。`main` 上应用的计算与钩子能调这两个方法，现在不能。
   - 原文：（没有写）
   - 加上：「- `ComputationContext::ensure_group_host_by_key` 与 `advance_external_process_fence` 带 `Cap`，应用调不到。按键自动建宿主行，用绑定上的 `auto_create_host`；外部过程的围栏由引擎推进。」
2. `upgrade-notes.md:101`。用完次数后报的不是冲突本身（`transaction_retry.mbt`、`business_transaction.mbt`）。
   - 原文：「次数用完时报冲突。」
   - 改成：「次数用完时报 `RuntimeError::TransactionRetryExhausted`。」
3. `upgrade-notes.md:181`。`ERStorage::setup` 不带能力参数，会建表。
   - 原文：「自己建一个，它只能读。」
   - 改成：「自己建一个，它只能读与建表。」

## 6. 要主 agent 定或登记的

- 说明第 3 行写的 `3292a25a` 是任务分支上的提交，应用升级时拿到的是合入 `main` 之后的提交。合入时由谁改，要定。
- 限度一节没有写 OOS-31 (1)（投影与 `Custom` 的实体、关系目标不能换版本重算）与 OOS-62（SQLite 上迁移重建表时，声明之外的列连同数据消失）。升级要跑迁移，建议两条都加；是否写由主 agent 定。
- 限度一节也没有写 OOS-28（目标是几列的异步计算不给解析宿主的回调时，依赖列改了也不重算）。不是升级带来的变化，写不写由主 agent 定。
- README（包表与「Immutable Open Schemas」一条）、画像与 `AGENTS.md` 仍说 schema 的值不可变，而本步刚把 `src/` 里同样的话改掉，说明第 11 节也写了数组能改。`AGENTS.md` 已定为要求、不改（N-275 (5)）；README 是给应用看的，建议要么改，要么登记为等 OOS-09。没有当作缺陷：它不涉及写面，现状已登记。
- 提案 4.2 的五处设计文字不在本次判定内。

## 7. 没有验证的

- PostgreSQL 上的一切：两句 SQL、旧库升级、取消、冲突重试、接住语句错误之后的提交、计时器让出。容器停着，没有启动。
- 旧键处理里没有跑的：`__axiom_sum__` 键的改写，目标是全局值的状态机，宿主上的极值，handle 自报 id 的旧键，应用自己取名的状态，`Custom` 换版本重算。
- 第 4 节的性能数字只对过 `lane-b-half-write/proposal.md`，没有重测。
- 第 5.4、5.5、8 节多数只读码；`ManagedWorker`、`drain_due_triggers`、`settle_external_process` 遇到不同 schema 时的错误没有跑。
- 第 7 节外键列的拒绝只读码：探针里的关系与同名属性先被另一条检查拒绝。
- js 上跑过的是状态升级的场景 B、行为与 schema 的探针、README；其余只在 native 上跑。

## 8. 过程

- 自列清单在读成果之前提交（`f821bd83`）。读说明之后、读提案之前，看过工作者的探针源码一份。
- **违反一次限制**：在依赖 `main` 的工作区里漏写包名，误跑了 `main` 那份克隆的整包，约 30 秒，840 项里 425 项失败；看到的失败都是连不上 PostgreSQL，没有逐条核对。没有连到任何库。此后都写明包名。
- 顾问的结果与清理见 `retro-entry.md`。
