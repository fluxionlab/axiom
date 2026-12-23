# 验收记录 · 第 55 圈 B 路（M-06，派发失败时的机密值，与 H-3、N-116 (5)）

本文件由主 agent 合并时并入验收记录。运行记录在同目录 `retro-entry.md`。不带目录的文件名都指本目录；`lane-b/` 指工作者的目录 `evidence/cycle-55/lane-b/`。

第 55 圈 B 路验收者，Claude Opus 5.6（`claude-opus-5-6`，新起）。复验在 `a4ecbf72` 的干净克隆里做，起点上的红在 `aa2b533` 上复现。

## 结论

| 组 | 提交 | 结论 |
|---|---|---|
| 第一组：派发失败时的机密值（第 (5) 步乙组卡片 1 的返工，续验） | `1975d4b3`、`784c8fe3`、`a5ecbc55`、`99ab94f2`、`faae9fb2` | **接受**，锁定。上一圈的卡片 1 关闭 |
| 第二组：H-3 与 N-116 (5)（首验） | `642ef329`、`aecb16ba`、`ace75acb` | **接受**，锁定。R-03 在 M-06 的分支完成 |

- 没有新的缺陷卡片。
- M-06 仍为 `开放`：余 M-06 末的裁定。
- 没有跑 `ci.sh`，照派发留给本圈最后一次验收（N-162 (7)）。

## 第一组

### 1. 性质是否成立

自己先列情形、写好探针，再读工作者的提案。探针都在 SQLite 与 PostgreSQL 上、native 与 js 上跑，两个目标的输出相同（`probes/`）。

| 情形 | 修复后 | 对照 |
|---|---|---|
| 上一圈的探针（`probes/cycle-54-probe-a4ecbf72.txt`）：取不到主体、擦除删掉的行、同一情形的 `Continue` 结果与顶层派发、`after_dispatch_context`、`context_json` | 都已脱敏 | 在 `57e0032` 上都是明文 |
| 传播的一步里失败，8 种方式 × 单独、事务里失败后继续、保存点里接住（`probes/scheduler-fixed.txt`） | 写成过的值都已脱敏 | 去掉 `errdefer` 的树上是明文（`scheduler-without-errdefer.txt`） |
| 没有注册审计回调与 `RuntimeHook` 时的更新、删链接、级联删除，失败在处理器、`after_dispatch` 或异步钩子（`probes/secrets-isolation-truthy-*.txt`） | 都已脱敏 | 起点上也已脱敏。工作者的测试总注册审计回调，所以总取完整旧行；我的探针没有取，这一点只读过代码 |
| 更新被行的 CHECK 拒绝，PostgreSQL 的错误说明里可能带整行 | 没有明文 | 起点相同 |
| 值只在这次派发自己的事件里，由 `after_dispatch` 交回：返回值、重放、`context_json`，顶层、业务事务、事件源（`probes/context-fixed.txt`） | 都已脱敏 | 变体 B5、B6 的树上是明文（`context-with-B5-B6.txt`） |

旧探针里仍是明文的 9 种，名字与上一圈记录里归为不在范围的 9 种完全相同（没有再逐个追因）：从来不登记的读（`after_dispatch` 与审计回调的读、撞上自然键返回的行、`Controller::erase_subject` 单独调用）或事务体当场接住读方法的错误，即 OOS-44 与上一圈「不阻塞的记录」2，不在范围。

一种看似例外、不算缺口的：计算**返回**了一个机密值，内核在写它之前通知异步钩子，钩子报错。错误里是明文（探针的 `OutputHook`）。这个值没有写成，不在任何事件里，与台账普查表「计算给出、但写入本身失败的值」同一类。见「不阻塞的记录」2。

### 2. 只有一处登记

`runs/exits.sh` 列出派发与事件源里的失败出口，输出 `runs/exits.txt`。

- `execute_dispatch_attempt_in_tx_inner` 只有一个调用方，就在 `with_attempt_events` 里；事件源的整个尝试也在它里面。所以**新加的出口不论写在哪一行，都绕不过登记**。这由结构保证，不靠清单。命令按 `raise`、`catch` 与写入调用检索，列不出直接把错误往外抛的普通调用；上一条不受它影响。
- **还能漏的只有一种**：新加的一段把事件先放进自己的局部数组，失败前没有交出来。现在的局部数组：第 1 阶段一波、擦除、传播里的五处，都用 `defer` 或 `errdefer` 交出；`audit_events` 是有意不交的，应用看不到。`with_attempt_events` 的注释写明了这条规则。

### 3. `scheduler.mbt` 失败之后的行为

把 `errdefer` 全部去掉的树与修复后的树各跑同一个探针，48 格（8 种方式 × 3 处 × 两库）。比较回滚通知的次数与次序、第 1 阶段与提交前后的钩子、异步钩子、遥测、返回结果、待执行的提交后工作、出箱行与库里的行，**只差错误文字的脱敏**：把机密值换成 `[REDACTED]` 之后，两份输出逐字节相同。起点 `aa2b533` 与修复后同样比较，也逐字节相同（`probes/scheduler-aa2b533.txt`）。

探针只试了派发。其余调用方（保留清理、单独擦除、测试写入口、`src/async_computations` 的四处）只读过代码：失败时都直接抛出，不再读 `events`，外部过程一处接住后原样再抛；传入的数组都在被重试的闭包之内新建，所以失败那次多出来的事件不会带进下一次尝试。

### 4. N-163 (5)：失败时交出自动建的宿主的事件

**不是等价的，产品代码是对的，但现在应用走不到。**

- 用测试计算人为造出「宿主建成、同一步随即失败」，宿主的 `code` 标机密、来源的 `code` 没有标：修复后已脱敏；去掉那一行（G8）与在 `aa2b533` 上都是明文（`probes/host-*.txt`）。
- 应用走不到，依据是读代码：建宿主的写入口要内核的 `Cap`，只有内置的分组聚合调用；每次解析最多建一个宿主，而且是解析的最后一步；能建宿主的内置聚合（`Count`、两种求和、`Average`、`Every`、`Any`、三种极值）都是 `DataBased`，走的那条路在解析之后立即把宿主的事件交给 `events`。用内置的 `Count` 试两个宿主、第二个被拒，去掉那一行也不泄漏。

处置见「不阻塞的记录」1。

## 第二组

### 1. P-7 (a)

每格比较五张表的全部内容，不只比较行数（探针 `acc55_isolation_test`，两库、native 与 js）。

| 入口或情形 | 结果 |
|---|---|
| `dispatch`，两层保存点之内，隔离级不够 | `InsufficientIsolation`，四个字段都对；表不变；没有回滚通知；事务照常可用；同一个幂等键之后在外面能用 |
| `dispatch_internal`，系统凭证 | 同一规则，拒绝 |
| 没有凭证派发内部交互、未知的交互、缺载荷 | 仍报原来的错误，先于隔离级 |
| 只读 `Get`；落事件的 `Get`；没有处理器的写 | 照常执行 |
| 被可串行化的绑定订阅的 `Get` | 拒绝 |
| 事后登记处理器使要求提高 | 登记之后拒绝 |
| 嵌套的业务事务 | 仍是 `Reentrant` |
| `Abort` 之下事务体接住拒绝 | 事务仍作废，出来的是同一个错误；表不变；一次回滚通知 |
| 隔离级够的事务；没有可串行化绑定的 schema 用默认选项 | 照常 |
| 顶层的 `isolation_override` | 不变 |

起点上，上面被拒绝的各格都以 `ReadCommitted` 执行成功（`probes/secrets-isolation-truthy-aa2b533-native.txt`）。

### 2. 同一个函数

`resolve_dispatch_isolation` 有两个调用方：`Controller::dispatch` 与 `BusinessTransactionScope::dispatch`。处理器的提升只在它调用的 `dispatch_static_isolation` 里算。没有第二处算法。事件源直接用 `resolve_plan_isolation`，它没有处理器，也不能在业务事务里派发。

### 3. 重放（N-163 (3) 的行为）

已跑。幂等键已经用过，在 `ReadCommitted` 的事务里再派发：拒绝，五张表不变；在 `Serializable` 的事务里：照常重放，五张表不变。两库、native 与 js。

### 4. `is_hard_deletion_truthy`

合并前两份的规则逐分支相同。13 个取值在合并后的结果：`true` 与非零整数（1、2、-1、最小的 64 位整数）为真；`false`、0、`NULL`、浮点 0 与 1、三个文本为假。接口文件恰多两项：它与 `InsufficientIsolation`。归类留给第 (8) 步。

## 未闭合缺陷

没有未闭合的缺陷，本圈没有新卡片。当前里程碑已关闭的卡片：

#### 卡片 1（第 54 圈，关闭）：派发在处理器之后失败，有两个出口不登记它自己的事件里的机密值

全文见 `evidence/cycle-54/lane-b-step5-acceptor/acceptance.md`。

- **根因机制与模块：** admission-policy · runtime。失败时的登记由每个出口各写一遍。
- **关闭证据：** 登记收在 `Controller::with_attempt_events` 一处；卡片的两种情形，连同顶层派发，在两库、native 与 js 上都已脱敏（`probes/cycle-54-probe-a4ecbf72.txt`）；新测试在 `aa2b533` 上红、修复后绿；去掉登记的变体 G1、只登记一部分的 B1 都被抓到。
- **同类普查：** 派发与事件源的全部出口，见第一组第 2 条。工作者另查出三处同类漏口（第 1 阶段的后一个钩子、事件源、计算失败的那一步），同一修复一并关闭。
- **复发判断：** 同一机制在 M-06 里出现过两次：`31b49d1` 只收拢了事务一侧，派发一侧仍各写一遍。这次消除的是机制本身，不是再补出口；余下的风险见「根因与范围」。
- **阻塞判断：** 不再阻塞。

### 已核验并锁定保留的条目

- **第一组**：`with_attempt_events` 与它的两个使用处；第 1 阶段一波、擦除、传播里各处失败时交出事件；业务事务里的派发直接用事务的名单；`after_dispatch_context`、`context_json`、`result_json` 按同一名单脱敏；`dispatch_event_secrets_test.mbt`、`computation_step_secrets_test.mbt` 与 `business_transaction_known_secrets_test.mbt` 的各格。第 54 圈锁定的乙组部分一并锁定。
- **第二组**：`RuntimeError::InsufficientIsolation` 与它的四个字段；检查的位置（只读 `Get` 之后，幂等与保存点之前）；`resolve_dispatch_isolation`、`isolation_satisfies`；公开的 `is_hard_deletion_truthy` 与它的规则；`business_transaction_dispatch_isolation_test.mbt` 与 `hard_delete_output_wbtest.mbt` 加的两个取值。

### 不阻塞的记录

1. **四条规则没有测试守，产品代码都对。** 前三条合在一棵树上去掉（`variants/B5-B6-J5.diff`），整套 native 1243 个测试全部通过；G8 的整套结果取自工作者。
   - B5：事件源成功时登记自己事件里的机密值；
   - B6：派发把 `after_dispatch_context` 存下之前先登记自己事件里的机密值。这两条去掉之后，`_DispatchIdempotency_.context_json` 里存下明文，由探针证明。起点上规则就在，也没有测试；
   - J5：`Abort` 之下事务体接住隔离级的拒绝，事务仍作废；
   - G8：上面第一组第 4 条。

   四条的写法都在 `probes/` 里，可以直接改成测试。建议随 B 路下一次改 `src/runtime` 时补，不单派一步。
2. **算出而没有写成的机密值。** 台账普查表写的是「写入本身失败」，还应包括「写之前钩子就失败」。建议并入 OOS-44。
3. **台账的两处「只读过代码」现在有了运行结果**：`2026-12-20-business-transaction-dispatch-isolation.md` 的重放一行，`2026-12-23-secret-values-known-in-a-business-transaction.md` 的自动建的宿主一行。补测试时一并改。
4. **名单变宽的后果。** 事务里的派发现在按整个事务的名单清洗存下的 `result_json` 与 `context_json`。清洗按子串替换，没有最短长度，所以很短的机密值会改掉更多无关的文字。这是既有规则，只是适用的值多了。只读过代码。

## 根因与范围

- 第一组的根因是「失败时登记」由每个出口各写一遍。现在由结构保证，不再逐个出口补，判为已消除。余下的风险只在局部事件数组，见第一组第 2 条。
- 第二组的根因是业务事务这条路没有接入隔离级的推导。现在两条路用同一个函数。同类普查：在已开的事务里执行交互的入口只有 `BusinessTransactionScope::dispatch`（`dispatch_internal` 经它转发），与台账相同。
- 红：`escape-proof.sh` 在 `aa2b533` 上，native 与 js 都是 `ESCAPE-PROOF: red [test-failure]`。第一组 8 个里 6 个失败，第二组 2 个都失败（`runs/red-*.txt`）。

## 变体

都在 `a4ecbf72` 上，native，1 棵树，经锁；只跑清单指定的测试文件。没有因连不上 PostgreSQL 而作废的。

| 清单 | 结果 |
|---|---|
| 工作者两组的 `group1`、`group1b`、`again4`，34 个（`variants/worker.txt`） | 31 抓到；没有抓到 G2、G8、H3，与工作者的相同。AV1 现在有测试抓到 |
| 工作者的 `group2`，13 个 | 12 抓到；没有抓到 I8（N-163 (4)，已接受） |
| 以前各步的 `again`、`again2`、`again3`，46 个 | 45 抓到；1 个编译不过（S9 的旧写法），它的改写版抓到 |
| 自己的 13 个（`variants/own.json`、`own.txt`） | 指定的 8 个文件抓到 7 个（B1、B3、B4、J1–J4）；另外 6 个见下 |

自己的另外 6 个，再分别跑整套或整包，结果是 1 个抓到，5 个没有：

- B7（交互事件行的事件不进派发的数组）：**抓到**。native 上使测试进程中止；js 上 `v212_facade_latest_record_e2e_test.mbt:525` 失败（`variants/B7-root-js.txt`）。
- B5、B6、J5 合在一起，整套 native 1243 / 1243 通过。三个都不等价，见「不阻塞的记录」1。
- B2（先脱敏错误、后登记）与 B8（尝试失败时不通知回滚）合在一起，整套 native 1243 / 1243 通过。
  - B2 与 G2 同理等价：外层按同一份名单再清洗一次。工作者的 G2+AV1、G2+T、G2+E 把外层也去掉，都被抓到。
  - B8 与以前记过的 D2 是同一条规则，不追。

没有重跑的：工作者记为中止的 O2、A4，与以前记过没有抓到的 m50 C、D2、H4、P1。O2、A4 在 js 上由断言失败抓到，取自工作者的 `lane-b/variants/crashed-on-js.txt`。

## 下一步要达成的结果

M-06 末的裁定：处置清单里裁定步写「M-06 末」的各行，在合并后的提交上逐行裁定，前提都已在该提交上成立。公开的 `is_hard_deletion_truthy` 归第 (8) 步。

**下一圈的预期**（二元可判）：

1. 裁定步为「M-06 末」的行全部有结论，没有未裁的。
2. 本圈三路合并后的 `ci.sh` 退出码 0（连接一类的失败按单独重跑计），测试数不少于 92 / 1219 / 1186。

**预计投入：** 裁定按行数估，由主 agent 照已有的单位成本定；「不阻塞的记录」1 的四格测试约 20 分钟，不计等锁。

## 门禁

原始的合计与退出码在 `runs/totals.txt`。

| 核对（`a4ecbf72`） | 结果 |
|---|---|
| `moon fmt --check` | 退出码 0 |
| `moon info`，native 与 js | 接口文件没有改动，两个目标没有分歧 |
| `moon check --deny-warn`，native 与 js | 通过 |
| `src/runtime` 整个包，native 与 js | 142 / 142，142 / 142 |
| `src/migration` 整个包，native 与 js | 144 / 144，144 / 144 |
| 两组新加与改过的 5 个测试文件，native 与 js | 全部通过 |

- **当前应红：** 无。
- **完成应绿：** 上表，与下一圈的预期 2。
- **不得退化：** `known secret values*` 与 `business transaction dispatch below the required isolation*` 两组测试。
- 探针的跑法：把 `probes/acc55_*.mbt.txt` 去掉 `.txt` 放进克隆的 `src/`，在 `src/moon.pkg` 的测试导入里加 `internal/kernel` 与 `async_computations`。它们只打印，不断言。`acc55_host_test` 要与 `acc55_secrets_test` 一起放。

## 对预期的核对

第 54 圈验收者留下的三条：

1. 三种情形都已脱敏；新测试在 `57e0032` 上红、修复后绿；AV1、AV5、AV6、AV7 都有测试抓到：**命中**。红在本次的起点 `aa2b533` 上复验，`57e0032` 上的红取自工作者的输出。AV5（处理器报错时登记事件）的那行代码已不存在，对应的是 G1，被抓到。
2. H-3 报类型化错误，库里没有它写的行，由红转绿，两库都有：**命中**。
3. `ci.sh` 退出码 0，测试数没有减少：**无法判断**，照派发没有跑。工作者在 `faae9fb` 上是 0，92 / 1219 / 1186。

## 交给主 agent 的事项

1. **登记账本**：两组接受；卡片 1、H-3、N-116 (5) 关闭；N-163 (5) 的结论是不等价、产品代码对、应用走不到。
2. **定**：「不阻塞的记录」1 的四格测试何时补。我建议随下一次改 `src/runtime` 时补。
3. **登记**：「不阻塞的记录」2 并入 OOS-44。
4. **第 (8) 步**：`is_hard_deletion_truthy` 是新的公开函数，要归类。它只读取一个值，不写。
