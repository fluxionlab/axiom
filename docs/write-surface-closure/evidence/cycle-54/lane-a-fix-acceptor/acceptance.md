# 验收记录 · 第 54 圈 A 路（产品代码修复：交接之后再改，N-119、N-121 至 N-123）

本文件由主 agent 合并时原样并入验收记录。运行记录在同目录 `retro-entry.md`。不带目录的文件名指本目录；`lane-a/` 指 `evidence/cycle-54/lane-a/`。

第 54 圈 A 路验收者（修复），`claude-opus-5-6`。同一分支上的 `e2e8209` 由另一位验收者验收，不在本文件。

## 结论

**不接受。** 工作者修的各处都成立，可以锁定；但要成立的性质本身不成立：还有三处交接没有断开，都不在 OOS-37、OOS-38 的范围里。其中卡片 1 越过派生列的规则。

| 对象 | 判定 |
|---|---|
| 第一组：越过规则或审批（`1f9de22`、`d71df8b`，修复在 `8e4231b`） | **接受**，锁定 |
| 第二组：写下的不是交回时的内容（`6ca2239`、`5a7bf2a`、`39cf46a`，修复在 `8e4231b`） | **接受**，锁定 |
| 性质本身（N-119 (2)） | **不成立**：卡片 1、2、3 |
| 台账条目 | 要改：「上下文写方法收到的 Map：各写方法开头（原有）」只对 `ComputationContext` 成立 |

判据来源：账本 N-119 (2)(4)、N-121、N-122、N-123、OOS-37、OOS-38；设计 D-19。核验对象：`d67ace4`，它的 `src/` 与 `39cf46a` 相同。

**读入与独立性。** 先读产品代码与边界清单，再读提案。卡片 1 是读码得出、探针证实的，工作者的记录里没有。卡片 2、3 是工作者读码得出并报告的，本角色用探针试了。

## 未闭合缺陷

### 卡片 1：动作与事务范围的写方法问过派生列的规则之后，仍从应用手里的同一个 Map 读列来写（阻塞）

- **现象。** 应用把一个 Map 交给写方法，规则按当时的列放行；写方法随后执行语句，应用在这时往 Map 里加一个派生列，这一列被写下，没有 `DerivedFieldWriteForbidden`。一开始就带着这一列则被拒绝（对照行 `action forged at once`）。
- **证据。** `probes/zz_acc_test.mbt.txt` 的 `za write methods`，输出 `probes/out.txt`，native 与 js 相同：

  | 写法 | SQLite | PostgreSQL |
  |---|---|---|
  | `ActionWriteContext`、`BusinessTransactionScope` 的 `update_fact`（更新前要先读旧行时） | 越过 | 越过 |
  | 同两者的 `update_relation` | 越过 | 越过 |
  | 同两者与 `StorageTransactionScope` 的 `create_fact`（没有给 id）、`create_facts_batch` | 没有 | 越过 |
  | `ActionWriteContext`、`BusinessTransactionScope` 的 `create_relation` | 没有 | 越过 |

  代表行：`ZA write | action update link | [peer=p own=-] links [code=new tagged=FORGED]`。

  不越过的情形是检查与写入之间没有语句：更新不需要先读旧行，或建行时给了 id。这是执行计划决定的，不是规则保证的。
- **同一处交接的另一部分：条件里的数组。** `MatchExp::In` 的数组在先读旧行之后改掉，`update_fact` 与计算上下文的 `update_owned_entity`、`delete_owned_entity` 什么也不写，也不报错；`delete_fact` 在有级联时报「并发修改」，重试 6 次后失败。试过的情形里没有写到条件之外的行。
- **根因机制与模块。** admission-policy（检查与使用之间，输入可被调用方改动；与台账同一根因、同一取值） · runtime（`src/runtime/controller.mbt:499` 起，`src/runtime/business_transaction.mbt:681` 起）。
- **在任务基线上复现：** 能。`5f3fc84` 与 `e225a67` 上 12 个方法逐行相同（`probes/out-e225a67.txt`）。不是这次修复引入的。
- **逃逸证明。** 工作者的两个测试文件在 `39cf46a` 上全绿，而上面的现象同时成立。最近的现有测试是 `src/runtime/write_authorization_wbtest.mbt:1078`（`columns added to a request after it was authorized are not written`），同样全绿：它的注释写明了同样的两处窗口，但只测 `ComputationContext`。台账没有列它。
- **逃逸类别：** B，缺维度。上下文写方法一格只测了 `ComputationContext`。工作者的探针试过动作的更新与建行，但更新走的是不先读旧行的计划，建行给了 id，两格都碰不到窗口。
- **同类普查。** 收应用的 Map 并先问规则再写的公开方法：`ActionWriteContext` 5 个、`BusinessTransactionScope` 5 个、`StorageTransactionScope` 2 个，12 个都已试出越过。`ComputationContext` 的写方法在开头取副本，去掉任一处副本都由本角色的变体核对（见「门禁」）。`TestWriter` 只供测试，同样没有取，没有试。写方法返回给应用的行，应用改了不影响事件与发件箱（`za returned rows`）。
- **阻塞判断与依据。** 阻塞。N-119 (2) 要成立的是「应用再改它，不影响问规则、写下的内容与审批名单」，普查范围写明包括「上下文写方法收到的 Map 与数组」；派发写明范围外的只有 OOS-37、OOS-38，而 OOS-38 说的是派发的 `payload`、`metadata`、`options`，不是写方法的参数。N-122 (3) 把 OOS-38 排除的理由是「准入与交互之内的写，不是不经声明就能写基础事实」，它盖不住这里：越过的不是准入条件，是「派生列只由拥有它的声明写」这条规则本身；`StorageTransactionScope` 不在任何交互之内。台账「各写方法开头（原有）」一行，无论范围怎样定都不属实。
- **补救。** 见「下一步要达成的结果」。

### 卡片 2：外部进程的结果交回之后再改，结算写下的是改后的值（阻塞；不越过规则）

- **现象。** 处理函数交回 `Completed(fields)`，或应用直接调用 `settle_external_process`，在结算事务的第一条语句时改 `fields`：宿主行的状态与值、发件箱的载荷都是改后的。嵌套的对象同样。
- **能不能越过规则或审批：不能。** 往里加声明之外的键（事实列、围栏列），宿主行不变；写哪些列由 `on_completed` 等声明定死。但状态列若取自结果，状态也随之改变。
- **证据。** `probes/out.txt` 的 `za settlement`，两库、native 与 js 相同：`worker | status=CHANGED uri=CHANGED fact=f fence=Some(Int(1))`，`keys only | status=done uri=returned fact=f`。`5f3fc84` 上相同。
- **位置。** `src/async_computations/managed_worker.mbt:393`，`src/async_computations/external_process.mbt` 的 `settle_external_process`。
- **根因、逃逸类别：** 同卡片 1。逃逸证明：两个测试文件没有这一格。
- **在任务基线上复现：** 能，`e225a67` 上逐行相同。
- **同类普查。** `Completed` 与 `Failed` 的结果只经 `settle_external_process` 一处写下，处理函数与直接调用两路都试了，`Failed` 没有单独试。
- **补救。** 见「下一步要达成的结果」。
- **阻塞判断与依据。** 阻塞：「写下的内容」不成立，且不在 OOS-37、OOS-38 所列之内。要不要改列为范围外由主 agent 定；没有改之前按派发的条文判。

### 卡片 3：`after_dispatch` 交回的 Map 里嵌套的 Json 仍可改，改后的进幂等记录（阻塞；不越过规则）

- **现象。** 第一个处理函数交回的嵌套对象与数组，在第二个处理函数执行语句时被改：幂等记录的 `context_json`、返回结果与以后每次重放的结果都是改后的。顶层的键已断开。
- **能不能越过规则或审批：不能。** 事实行、发件箱与 `result_json` 都没有变。写下的只有幂等记录的上下文。
- **证据。** `za after` 的 `after_dispatch` 一行，两库、native 与 js 相同；`5f3fc84` 上相同。
- **位置。** `src/runtime/controller.mbt` 收下 `handler(after_ctx)` 返回值的三处（`:3134`、`:3705`、`:4492`）；只读一路不写幂等记录。
- **根因、逃逸类别：** 同卡片 1。逃逸证明：两个测试文件没有这一格。
- **在任务基线上复现：** 能，`e225a67` 上逐行相同。
- **同类普查。** 收下返回值的只有上面三处；试的是动作一路，事件来源与只读两路是同一段写法，只读码。
- **补救。** 见「下一步要达成的结果」。
- **阻塞判断与依据。** 同卡片 2，后果最轻。

### 已核验并锁定保留的范围

1. `8e4231b` 的全部取副本处，与台账表中除「上下文写方法收到的 Map」以外的各行。
2. 两个测试文件，`39cf46a` 的内容。
3. `fix/boundary.py`，与 `boundary.tsv` 中除「登记」两行（外部进程的结果、`after_dispatch`）以外的各行。对「应用的回调返回什么」这一类完整：重跑 `bad 0`；迁移包在清单里，它的处理函数只返回 `SqlValue`，所以没有行。
4. `ComputationContext` 各写方法开头原有的副本。

## 根因与范围

### 1. 边界清单怎样派生、漏掉哪一类

`boundary.py` 从接口文件取公开 trait 的方法、函数类型的字段、类型与参数，只看它们的**返回类型**。所以它回答的是「内核调用应用时收下什么」。结构上看不见的有三类：

| 漏掉的一类 | 结果 |
|---|---|
| 应用调用内核时传入的参数（Map、数组、`MatchExp`、结果） | 卡片 1；直接调用结算的一路，见卡片 2 |
| 反方向：内核交给回调的参数 | 不由命令派生，由人列出。本角色另试审计回调的改动、写方法返回的行、提交后的上下文，都不影响写入 |
| 公开的取值函数与字段交出的内部可变值 | 已登记的 OOS-09、OOS-11，没有重查 |

副本断到哪一层：核对属实。仍可变的是 `Map`、`Array`、`Json` 的对象与数组、`Record` 与它嵌套的关联记录；`SqlValue` 各变体与 `String` 不可变，所以值为 `SqlValue` 的 Map 复制一层就够。台账没有提 `MatchExp`、`ExternalProcessOutcome` 里的数组与 Map，它们也可变。

### 2. 清单里没有取副本的各行，逐项试

| 行 | 结果 |
|---|---|
| 依赖来源、监视字段（决定何时算） | 建好之后清空、追加，或在写入中途改：算出与写下的都不变。`za deps` |
| 状态机的目标回调 | 返回后改数组，迁移的仍是原来那一行。`za state target` |
| 策略的 `params`（不写） | 成立：拒绝之后没有行也没有事件。`za policy` |
| 提交后的处理函数（不写） | 成立：库里与重放的结果不变。它改收到的 `after_dispatch_context`，只改本次返回值。`za after` 的 `post_commit` |
| 变更副作用的处理函数（不写） | 成立：改收到的事件、返回之后改返回值，库里、发件箱与结果都不变。`za after` 的 `side effect` |
| 外部进程的结果 | 不成立，卡片 2 |
| `after_dispatch` 嵌套的 Json | 不成立，卡片 3 |
| 自定义类型的 `match_ops`、驱动、`RecordReader` | 只读码：参数当场同步放进语句；驱动属 OOS-05；没有收下应用实现的地方 |

### 3. 迁移：审批名单

核对之后用的是取过副本的决定，删除名单、状态映射与要删的表都出自它。`changes`、`required_decisions`、`safety` 三个数组没有取副本。有计算被换掉时，`validate_approved_diff` 在核对之后还要查一次库（`require_account_of_replaced_rows`），`migrate` 随后重新算 diff 的哈希，所以按读码，这时改 `changes` 会使迁移记录里的哈希不同于批准的那一份。它不改变删什么、怎样映射。没有用探针试，所以不下结论，放进返工的输入范围，由探针定；台账「核对之后只读这些」一句按读码不准确。

### 4. 红测试与两组的分别锁定

在 `5f3fc84` 上重跑逃逸证明，native 与 js 各 6 条，都是 `red [test-failure]`（`red.txt`，每行截到 420 字）。`39cf46a` 补的结算一格另取完整输出看过，native 与 js 都是红的：`AfterPropagation, Settlement: {"peer":"changed"}`、`TaskScheduled, Settlement: … {"value":"changed"}`。失败的内容就是所述的现象：别人的列被写成 `later`、没有批准的行被删而迁移成功、状态变成 `other`、版本加 71 而不是加 1、后面的行没有回填。`src` 的 9 块中 1 块在修复前就是绿的，是台账写明的对照（计算上下文的写方法）。

两组可以分别锁定：测试分在不同的块，第一组只在迁移的测试文件里。修复只有一个提交，`PinnedHandle` 取的那一处副本同时管住两组的补丁。

### 5. 公开签名与既有行为

- `.mbti` 自 `5f3fc84` 起没有变化。
- 改收到的事件或载荷来影响后续，从来不是写明的用法：`RuntimeHook` 的说明只说返回的事件会再传播一轮，`after_dispatch` 的说明写的是只读上下文。现有测试没有一处依赖它。依赖这种写法的应用，行为会变；这是 N-123 要的结果。

## 下一步要达成的结果

由工作者在 A 路局部返工，锁定的部分不动。

- **不变量。** 应用把值交给内核的公开写方法或结算之后再改它，被问的规则、写下的行、发出的事件与载荷、幂等记录，都与交接那一刻的内容一致。
- **输入范围。** 卡片 1 的 12 个方法，参数包括列的 Map、批量的行、条件里的数组；`ComputationContext` 写方法的条件；`Completed` 与 `Failed` 的结果，经处理函数与直接调用两路；`after_dispatch` 三处的嵌套对象与数组；批准的 diff 里核对之后还会读的部分（第 3 节，先用探针试出现象，再定改不改）。卡片 2、3 若由主 agent 改列范围外，则写进账本，不在此列。
- **清单。** 「应用传入的可变参数」一类由命令从接口文件派生，逐条有结论；理由是「之间没有语句」的，要对全部执行计划成立，不能只对试过的那一种。
- **判据。** 每格先红后绿，两库、native 与 js；`update_fact` 一格须走先读旧行的计划，建行一格须不给 id。去掉任一处新副本，测试失败。
- **完成条件。** 上述各格成立，`.mbti` 不变，`ci.sh` 通过，台账的表与普查改正。
- **预期与预计投入。** (1) 本目录 `za write methods` 重跑，不再出现 `FORGED`；(2) `za settlement` 与 `za after` 重跑，不再出现 `CHANGED`（`post_commit` 一行除外）；(3) 锁定的测试不改而全绿。工作者 30–60 分钟，续验 20–30 分钟，1 轮。

## 门禁

| 项 | 结果 | 输出 |
|---|---|---|
| `ci.sh`，`d67ace4` 的干净克隆，经锁 | 退出码 0，91 / 1189 / 1156，与工作者的相同 | `ci-d67ace4.txt` |
| 工作者的 32 个变体 | 32 个都被抓到 | `variants/worker-32.txt` |
| 本角色的 15 个变体 | 14 个被抓到，1 个没有 | `variants/own.json`、`own.txt` |
| 以前各步的变体 | 重跑 19 个：15 个被抓到，4 个没有 | `variants/again.json`、`again.txt` |
| 红测试在 `5f3fc84` 上 | 12 条都是 `red [test-failure]` | `red.txt` |
| `boundary.py` | `bad 0` | — |
| `.mbti` | 自 `5f3fc84` 起无差异 | — |

- **本角色的变体。** 去掉工作者的 32 个没有碰的原有副本：`ComputationContext` 写方法开头的 11 处，`detached_event` 的 3 处；另有一个让迁移在核对之后用应用手里的那份 diff。没有抓到的是 `atomic_delta_owned` 的副本：存储在第一条语句之前已把整个 Map 读完，去掉它现在没有可见的差别，不是缺口。
- **被谁抓到。** `update_owned_entity`、`compare_and_set_owned`、按键更新或插入的键列、分组宿主的两处，共 5 处，只被 `src/runtime/write_authorization_wbtest.mbt` 的 `columns added to a request after it was authorized are not written` 抓到，两个新测试文件抓不到。
- **以前各步。** 这次只加了两个测试文件，以前的测试文件都没有变，所以只按改动点选。`variants/make.py` 从各圈的 JSON 清单里选出改动点落在本次改过的声明里的 19 个。只写在脚本里的旧清单另外逐份比对过（按改动文字是否落在这些声明里），有 9 个没有转入 JSON：第 50 圈的 W 组 8 个，第 51 圈 B 路的 1 个；它们也重跑了（`variants/older.json`、`older.txt`，9 个都被抓到）。W2、W5 的文字在现在的代码里已经不存在，没有跑。
- **没有抓到的 4 个**（`S2 a returned dictionary value…`、`…FullRecomputeFallback(_)`、`C own events lose the relation keys`、`z15`）在 `5f3fc84` 的验收里就没有被抓到并已登记（`evidence/cycle-53/whole-acceptor/acceptance.md`）。其余的沿用：它们改的声明与抓到它们的测试，在 `5f3fc84` 与 `39cf46a` 之间都没有变。
- 只被墙钟断言或 `v2_hierarchy_retention_audit_test.mbt:395` 抓到的：没有。

# 续验 · 返工（N-126 至 N-131）

同一验收者，`claude-opus-5-6`。核验对象：`a71651b`（分支顶端 `d1c4cda` 的 `src/` 与它相同），起点 `39cf46a`。上文是首次验收的结论，不改。`fix/` 指 `lane-a/fix/`。

## 结论

**第一部分（修复）：不接受。** 三张卡片按 N-126 的范围都闭合，返工修的各处都接受并锁定。但清单里判为「只读」的一处不是只读：`hydrate_lookups` 查完之后按调用方的数组决定脱敏哪些列，中途清空它，机密明文交给应用，并能进幂等记录（卡片 4）。

**第二部分（派生、TR-071 与 TR-115）：没有做。** 派发写明第一部分接受之后才做。M4 不生效。

| 对象 | 判定 |
|---|---|
| 卡片 1 | **关闭**，限 `ActionWriteContext` 的写方法与两种上下文的条件。`BusinessTransactionScope`、`StorageTransactionScope` 的写方法仍越过，由 M-06 关闭（N-126 (1)） |
| 卡片 2、3 | **关闭** |
| 批准的 diff、处理函数、序列、清单、`fail_outbox`（N-126 (4)、N-127、N-128） | **接受** |
| 清单的派生规则 `fix/inputs.py` | 漏掉一类：返回 trait 对象、又留着应用所给值的同步函数，2 个。结论不变，不越过规则；下一次一并补上 |
| 清单的结论 `fix/inputs.tsv` | `hydrate_lookups` 的 `lookups`（10 个方法各一个）判错，卡片 4；「只读」一族的依据要重写；其余接受 |
| 台账 | 与事实相符，有一句说反，见「台账」 |

## 未闭合缺陷

### 卡片 4：`hydrate_lookups` 的脱敏可由调用方在中途取消（阻塞）

- **现象。** 方法的说明写着自动脱敏声明为机密的列。应用在它查询时清空自己传入的 `lookups`，或把其中一项换成别的实体，返回的行里机密列是明文。
- **为什么算越过规则，不只是「读到什么」。** 动作用 `find_records` 读到机密时，框架记下这个值，以后写进幂等记录时换成 `[REDACTED]`。经 `hydrate_lookups` 读到的不记，因为它本应已被去掉。所以动作把它交给 `after_dispatch` 返回，明文就存进 `_DispatchIdempotency_`。
- **证据。** `probes/zz_re_test.mbt.txt` 的 `zr lookups`、`zr controller lookups`，输出 `probes/re-out.txt`。两库、native 与 js 相同：

  | 动作怎样读同一个机密 | 动作读到 | 幂等记录里 |
  |---|---|---|
  | `find_records` | 明文 | `[REDACTED]` |
  | `hydrate_lookups`，不改 | 没有这一列 | 没有 |
  | `hydrate_lookups`，中途清空或替换 | 明文 | **明文** |
  | `hydrate_lookups`，一开始就清空或替换（对照） | 没有这一行 | 没有 |

  对照说明它不等于「调用方当时就传了改后的参数」（N-127 (2) 登记为范围外的那一种）：一开始就清空或换掉，拿不到那一行；照原样查，机密列被去掉。明文只有中途改才拿得到。

- **根因机制与模块。** admission-policy（同台账：检查与使用之间输入可被调用方改动） · runtime。`src/runtime/read_query.mbt:282` 的 `ReadExecutor::hydrate_lookups` 在语句返回之后把应用的 `lookups` 交给 `redact_equi_join_lookups`，由它定哪些别名、哪些列要去掉。它只读每项的 `alias_name` 与 `target_entity`，都不可变，所以能改的只有数组本身，不涉及更深的层。
- **在任务基线上复现：** 能。`5f3fc84` 与 `e225a67` 上 `zr lookups` 逐行相同（native，没有跑「一开始就」的两行对照；`e225a67` 没有测试写入器，建行改用 `Controller::create_fact`），不是返工引入的。
- **逃逸证明。** 最近的现有测试是 `src/runtime/v21_vector_and_lookup_hydration_test.mbt:837`、`:844`（各上下文的脱敏），在 `5f3fc84` 上是 `ESCAPE-PROOF: green`，native 与 js；它们不在中途改 `lookups`。
- **逃逸类别：** B，缺维度，与台账同一维度。清单的派生列出了这个参数，错在结论：`find\w*`、`hydrate\w*` 等用一行正则一起判为「只读」，依据是「改了参数只影响自己读到什么」，没有看语句之后还读不读它。
- **同类普查。** 公开的 `hydrate_lookups` 有 10 个（`Controller`、`ManagedRuntime` 与 8 种上下文），都到上面这一个函数；试了动作、`after_dispatch`、`Controller` 三个。`ERStorage` 的 `hydrate_equi_joins` 两个方法本来就不脱敏。其余「只读」的方法按实体名脱敏或登记，名字是字符串，改不了；查询之后不再用应用的值决定规则（读码）。派发的查询选项另见「要主 agent 定或登记的事」。
- **补救。** 见「下一步要达成的结果」。
- **阻塞判断与依据。** 阻塞。N-128 的界线：能使脱敏失效、机密明文落库的，按越过规则对待。它不属于 OOS-37 至 OOS-39。不经改动也有别的路让未登记的机密落库（下文第 1 条），这不使本卡变成范围外：`fail_outbox` 的调用方同样可以不传清单，仍然修了。

## 逐项核对

### 1. 三张卡片与另外几处

按「检查与使用之间，应用能不能改到」判：

| 对象 | 位置够不够 | 深度够不够 |
|---|---|---|
| 动作的 6 个写方法 | 函数第一行，在收集机密与问规则之前；到存储之间没有再读原件 | Map 与行各复制一层；`SqlValue` 不可变 |
| 条件 | 动作与计算各两个方法，规则之前 | `MatchExp` 的每个变体对过：能装数组的只有 `In`、`NotIn` 与两种 `Exists`，其余是树或不可变值。自己的探针试了 8 种形状，改与不改结果相同 |
| 外部进程的结果 | 四个入口都直接到同一函数，第一行复制，之前没有语句 | 逐层 |
| `after_dispatch` | 三处，处理函数返回到复制之间没有语句 | 逐层 |
| 批准的 diff 与处理函数 | `migrate` 第一条语句之前；直接调用 `validate_approved_diff` 时自己再取。直接调用时处理函数的 Map 没有复制，但它不执行迁移 | diff 的每个可变部分对过类型定义，都已断开 |
| 序列 | 比较与取声明那一份之间没有语句，之后只再读调用方的 `name`、`step`，都不可变 | 不需要复制 |
| 清单、`fail_outbox` | 第一条语句之前 | 序列化的字符串；数组一层 |

首次验收的探针在 `a71651b` 上重跑（`probes/re-out.txt` 后半）：`FORGED` 只剩两个事务范围的行，`CHANGED` 只剩 `post_commit` 一行，改的是返回给调用方的对象，库里与重放不变。首次写下的预期 (1)(2) 因此只对返工的范围命中。

### 2. 清单

- `inputs.py` 重跑，`bad 0`，输出与提交的相同。
- 派生规则漏掉一类，不越过规则。查法：接口里出现的可变容器只有 `Map`、`Array`、`Json`，没有重名的类型；略去的内核对象，除接收者自己以外只有 `Schema`、`Controller`、`ERStorage`，它们公开的可变字段是 OOS-09；略去的 407 个同步参数里，同时收内核对象的 22 个函数逐个看过。其中 `build_computation_handle` 与 `build_computation_handle_from_binding`（各有门面的重导出）返回的是 trait 对象，留着应用的目标与声明，本该列出而没有列：规则不认 trait 对象是会留下值的返回类型。它们与已列出的 `*Handle::new`、`ComputationRegistry::build_handle*` 同类，结论同为「声明」（OOS-09）。
- 「无间隔」的 6 个逐个读过：参数在函数唯一的一条语句之前读完，之后不再读。成立。
- 「只读」的 158 个：选了会越过脱敏的 `hydrate_lookups`，不成立，卡片 4。其余的只读过代码，没有发现第二处；不算锁定，依据要重写。
- 结论写的是一族方法的正则，一行盖住 156 个参数；依据应回答「语句之后还读不读它，用来做什么」。

### 3. 红测试

`a71651b` 的两个测试文件放到 `39cf46a` 上：12 个测试全部失败，native 与 js，失败内容就是所述的现象（`red-39cf46a.txt`）。已锁定的两个测试文件与 `.mbti` 在 `39cf46a..a71651b` 之间没有差异。

### 4. 改到的传播代码与直写方法（N-130 (3)）

- **所改的规则有测试。** `0738710` 没有改七个直写方法。它们经过的传播代码改了一处：直写之后运行的计算会调用 `ComputationContext` 的 `update_owned_entity`、`delete_owned_entity`，这两个方法开头加了条件的副本。所改的规则是「条件照交接时的内容」，由 `a condition a computation changes after handing it over finds what it found as given` 测，在 `39cf46a` 上红，去掉任一处副本都被抓到。这两个方法原有的规则（写权限、记录事件、并发核对），以前的变体在合入 B 路的试合并上重跑，也都被抓到（`variants/re-again.txt` 的 M、A、n02、n03）。`src/runtime` 的其余改动在动作的写方法与 `after_dispatch` 三处，直写方法不经过。
- **挨着的规则没有测试（不阻塞）。** 本角色把动作写方法里问派生列守卫的语句逐个去掉：`create_fact`、`update_fact` 被抓到；`create_facts_batch`、`delete_fact`、`create_relation`、`update_relation` 四条，全套测试都通过。`delete_relation` 的守卫本次没有改到，没有做变体。这四条是真规则：一起去掉之后，动作能写下伪造的派生列与链接属性，能删掉派生实体的行（`probes/zz_gd_test.mbt.txt`、`probes/zg-out.txt`，两库）；现在的代码都拒绝。见「要主 agent 定或登记的事」第 3 条。

### 5. 台账

表、普查与 red-first 的记述对过代码与输出，属实。要改两处：
- 「`payload` 里的机密在取机密清单**之前**改，明文会进幂等记录（OOS-38、N-128）」说反了。清单在派发的第一行收集，之后才改的值不在清单里，才会以明文落库；出处是 N-129。
- 补卡片 4 的症状、普查与修复。

## 已核验并锁定保留的范围

1. `0738710` 的全部产品改动。
2. `src/given_values_changed_later_test.mbt` 与 `src/migration/given_values_changed_later_wbtest.mbt`，`a71651b` 的内容。
3. `inputs.tsv` 中「只读」以外各行的结论。`fix/inputs.py` 不锁定，见「清单」。
4. 首次验收锁定的范围照旧；`boundary.py` 重跑 `bad 0`。

## 下一步要达成的结果

由工作者在 A 路局部返工，锁定的部分不动。

- **不变量。** 交给 `hydrate_lookups` 的 `lookups` 在调用之后怎样改，返回的行里脱敏的列都与调用那一刻的 `lookups` 所定的相同。
- **判据。** 先红后绿，两库、native 与 js；清空与替换各一格，经动作读到后查幂等记录里没有明文；取消修复，测试失败。
- **完成条件。** 上一条成立；`inputs.tsv` 把 `lookups` 单列一行，「只读」一族的依据写明每个参数在语句之后还读不读、用来做什么；派生列出返回 trait 对象的那一类；台账两处改正；`.mbti` 不变，`ci.sh` 通过。
- **预期与预计投入。** `zr lookups` 重跑，`hydrate cleared`、`hydrate replaced` 与 `hydrate` 三行相同。工作者 15–25 分钟，续验约 10 分钟（不含第二部分），1 轮。第二部分在它接受之后做，重跑派生用新的提交。

## 要主 agent 定或登记的事

1. **不经任何改动，机密也能以明文进幂等记录**（探针，两库、native 与 js；与本修复无关，台账里没有）。`after_dispatch` 处理函数用 `find_records` 读到机密再返回，或动作用 `aggregate` 对机密列取最大值再经 `after_dispatch` 返回，存下的与返回的都是明文。这两条路读到的值不登记进待脱敏的清单；动作的 `find_records` 会登记。建议登记为范围外并另立缺陷。
2. **OOS-38 可补一条后果**（探针，PostgreSQL，native 与 js）。`Get` 对机密向量列按距离排序会被拒绝；带 `iterative_scan` 时，拒绝之后、事务开始之前把查询选项里的排序列换成机密列，返回的就是到机密向量的距离。只影响返回，不落库，照 N-127 (2) 不阻塞。
3. **动作的四条派生列守卫没有测试**（第 4 节）。直写方法删除之后，动作是应用写基础事实的主要入口，这四条不应到 M-06 完成时还没有测试。建议交给卡片 4 的返工一并补，或列为 M-06 的完成条件；四格都是「一开始就带着，被拒绝」，两库。
4. **接受名单的副本没有测试。** 去掉 `src/migration/setup_acceptance.mbt` 里 `accept_model_hashes` 的复制，全套测试都通过。清单这一行判「副本」是对的，并写明没有用探针试。首次验收说过「原有」的格也要有去掉就失败的测试，建议同上一并补。
5. **`src/runtime/pg_transaction_protocol_test.mbt:659` 又误报一次**（全套、2 棵树并行、机器忙）。N-130 (6) 定的是再出现一次就修屏障，条件已满足。`src/driver/pg_driver_test.mbt:727` 同时超时过一次。`ci.sh` 那一次没有失败。

## 门禁

| 项 | 结果 | 输出 |
|---|---|---|
| `ci.sh`，`a71651b` 与 `21e5367` 的试合并，经锁 | 退出码 0，92 / 1200 / 1167；合并没有冲突 | `ci-merge.txt` |
| 工作者的变体，在 `d1c4cda` 上：新加的 59 个，与改动点落在本次改过的声明里的旧的 7 个 | 66 个都被抓到 | `variants/re-worker-66.txt` |
| 本角色的 13 个变体，在试合并上 | 3 个被抓到，9 个没有，1 个没有跑成（PostgreSQL 拒绝连接） | `variants/re-own.json`、`re-own.txt` |
| 以前各步与 B 路的变体，改动点落在本次改过的声明里的 22 个，在试合并上 | 22 个都被抓到 | `variants/re-again.json`、`re-again.txt` |
| 红测试在 `39cf46a` 上 | 12 个都失败，native 与 js | `red-39cf46a.txt` |
| `inputs.py`、`boundary.py` | 都是 `bad 0` | — |
| `.mbti` | `39cf46a..a71651b` 无差异 | — |

- **没有抓到的 9 个。** 四条派生列守卫与接受名单的副本，见「要主 agent 定或登记的事」第 3、4 条。其余四个是去掉写方法开头对所写机密的登记（`create_fact`、`update_fact`、`create_relation`、`update_relation`）：写成之后，派发结束前还会从事件里再收一次，所以只在写入失败、错误信息要脱敏时可能有差别。读码得出，没有试。没有跑成的一个是批量建行的同一种改动。
- **在 `a71651b` 上的对照。** 没有抓到的 9 个与没有跑成的 1 个，在 `a71651b` 上各跑一次全套（`variants/re-left.txt`）：没有一个被本该抓它的测试抓到。所以这些是 A 路分支上本来就没有的测试，不是 B 路改测试造成的。工具报「抓到」的有两个，都是误报：`r guard create_facts_batch` 失败在 `src/runtime/pg_transaction_protocol_test.mbt:659`，`r secrets update_relation` 失败在 `src/driver/pg_driver_test.mbt:727`（超时）；带着同样的改动单独跑这两个文件，各 4 次，都通过。
- 只被墙钟断言或 `v2_hierarchy_retention_audit_test.mbt:395` 抓到的：没有。

# 第二次续验 · 返工（卡片 4、N-138、N-132 (1)）

同一验收者，`claude-opus-5-6`。核验对象：`978c3e8`（分支顶端 `8d38540` 的 `src/` 与它相同），起点 `2b6bf46`。判据照「运行期复评 c54」的修订与设计 D-19；上文的结论不改。`E3/` 指 `lane-a-rework2/`。

## 结论

**接受，五组都没有阻塞的缺陷。** 第二部分（派生、TR-071、TR-115）照派发不在这次做。

| 组 | 判定 |
|---|---|
| 1. 机密规则的两处（`31d75e2`、`6aadde9`） | **接受**，卡片 4 关闭 |
| 2. 钩子收到的事件与载荷（`b048bed`、`286972c`、`978c3e8`） | **接受**，N-138 的缺陷关闭，OOS-37 可以关闭。同一处还交出一个共用的数组，是计算的目标，不越过规则，见「不阻塞的发现」第 1 条 |
| 3. 守卫、`accept_model_hashes`、屏障（`0e555f9`、`eeb855a`） | **接受** |
| 4. 规则调用处的表 | **接受**，人口的反查成立 |
| 5. 台账、`inputs.tsv` | **接受**，与事实相符；台账有一处排版要改，见「不阻塞的发现」第 3 条 |

## 逐组核对

### 1. 机密规则的两处

- **预期 (1)(2) 命中。** 复评的探针 `zz_rv54_test.mbt.txt` 重跑，两库、native 与 js 输出相同：`RV hydrate` 40 行都是 `c1/absent`；`RV get` 8 行都没有 `HIDDEN`。上次续验的 `zr lookups`、`zr controller lookups`、`zr query options` 重跑：清空、替换、追加都与不改时相同；中途把排序换成机密列，返回的是到原来那个公开列的距离（0），修复前是到机密列的距离（1）。输出 `probes/r3-secret-out.txt`。
- **副本的位置。** `hydrate_lookups` 在第一条语句之前复制；移到读回行之后、去掉机密列之前，测试失败（本角色的变体，在试合并上）。`Get` 的排序在合并策略之后、核对之前复制，核对与执行读的是同一份副本。
- **预期 (3) 命中。** 上两次锁定的测试文件没有改动，全绿。

### 2. 钩子

- **交出事件与载荷的地方没有漏。** 产品代码里调用这三个方法的地方只有 5 处：`before_commit` 1 处、`on_mutations_propagated` 1 处、`on_async_scheduled` 3 处（两个 trait），每处都在循环里给每个钩子各复制一份。`2b6bf46` 上直接调用 `before_commit` 的有 17 处，其中 1 处就是现在的唯一入口，与台账写的「16 处都改经它」相符。
- **自己的情形**（`probes/zz_r3_test.mbt.txt` 的 `zr3 when and how`，输出 `probes/r3-out.txt`）。一个动作更新、新建、删除各一行，机密也写进非机密列。钩子把收到的事件整个改坏：换机密、改别的列、清空旧行、改 `changed_keys`、倒序、重复一个事件、清空数组。
  - 9 种改法与时机：两个方法各有当场、当场并清空、下一条语句之前、提交之后四种；另一种是把 `on_mutations_propagated` 收到的留到 `before_commit` 再改。
  - 动作与业务事务两路，钩子登记在引擎之前与之后，两库、native 与 js。
  - 比较事实行、出箱的载荷与旧行、触发器、幂等记录、`after_commit` 与提交后处理函数收到的；动作一路另比派发结果。36 格都与钩子什么都不改时相同。
  - 明文的个数：出箱、触发器、幂等记录都是 0；派发结果、`after_commit` 与提交后处理函数收到的非机密列里有，钩子什么都不改也一样，是 OOS-41 已登记的一条。
  - 同一探针在 `2b6bf46` 上（native）：36 格里 26 格不同。相同的 10 格是「提交之后再改」8 格，与钩子登记在引擎之后、`before_commit` 收到的留到下一条语句才改的 2 格。
- **`on_async_scheduled` 的载荷**（`zr3 payload`，两库、native 与 js）。登记两个钩子，前一个改自己收到的：由计划调度的一路改到嵌套的对象与数组，引擎当场调度的一路只改了顶层；两个 trait 各改一次。后一个钩子收到的、引擎存下的都是原样。`2b6bf46` 上，异步钩子改了之后，后一个收到的是改后的。
- **副本断到底。** 分别让副本共用新行、旧行、`changed_keys`，三个变体都被钩子的测试抓到。

### 3. 守卫、哈希与屏障

- **七个写方法各去掉守卫，测试都失败，而且失败的是它的。** `create_facts_batch`、`delete_fact`、`create_relation`、`update_relation`、`delete_relation` 五个：看了失败输出，每次只有自己那一格由 `refused` 变成 `written`，其余四格不变。`create_fact`、`update_fact` 失败的是守卫原有的测试。
- **`accept_model_hashes`。** 去掉复制，`setup_acceptance_given_wbtest.mbt` 失败。
- **屏障。** 等到两个派发都读过才放行；到上限报「the other dispatch did not come to read」。原断言没有放宽。本角色另试的情形（`probes/r3-barrier.sh`、`r3-barrier.txt`，机器的 1 分钟负载 8.5 至 10.5）：

  | 情形 | 结果 |
  |---|---|
  | 第一个派发迟 2.5 秒开始 | 通过 |
  | 放行之后其中一个再迟 1.5 秒写 | 通过 |
  | 其中一个从不来读 | 失败，报没有等到对方 |
  | 以 `REPEATABLE READ` 代替 `SERIALIZABLE` | 失败在原断言（`2 != 1`） |
  | 不改，重复 6 次 | 都通过 |

### 4. 规则调用处的表

- **行集。** `rule_sites.py` 在 `8d38540` 上给出 135 行，与表的前五列逐行相同；另有 2 行「反查」。来源没有第六种。预期 (4) 命中。
- **「不可变或内核自造」各行逐行读过**，理由都成立。对着代码核对了其中的 `build_event_source_row_data`、`TimerScheduleRequest`、`record_trigger_failure`、`finish_idempotency_in_tx`、`lock_records_in_tx`。其余来源抽查，没有不符。
- **人口的反查成立。** `secret_readers.py` 重跑，输出与提交的相同。它只反查机密与审批，本角色另从其余几组的数据反查（`probes/r3-readers.py`、`r3-readers.txt`）：
  - 派生列守卫的映射没有被别的运行期写路径直接读；`check_*` 的调用者都在表里。序列的一处也在表里。属主一组没有另做反查。
  - 审批一组：`r3-readers.txt` 里标 `-` 的各行，是读 `approved_diff` 或接受名单的内部函数与类型声明，不是没有结论的行。它们的输入来自 `MigrationEngine::migrate` 或 `validate_approved_diff` 开头取的副本，或来自 `resolve_setup_acceptance` 取的副本；这几处已锁定。
  - 个人数据的绑定 `pii_bindings` 不在 `secret_readers.py` 的源头里。运行期读它的是主体引用的提取与擦除，按主体的字符串 id 处理库里的行，不属五组规则。不是反例；只读码。

### 5. 台账与 `inputs.tsv`

- `inputs.py` 重跑 `bad 0`，输出与 `inputs.txt` 相同；`lookups` 与 `Get` 的排序都单列为「副本」。
- 上次锁定范围里的两行改得对：`notify_after_commit` 一行不再引 OOS-37；`rerun_post_commit` 一行现在有测试，去掉副本就失败。
- 台账补的症状、普查、修复与红先行的说明与事实相符。

## 不阻塞的发现

1. **计算的目标仍与钩子共用同一个数组**（探针 `zr3 target`、`zr3 value`，两库、native 与 js；`zr3 target` 在 `2b6bf46` 上相同，不是本次引入）。目标是 `ComputationTarget::Properties` 时，`properties` 数组交给 `on_async_scheduled`（两个 trait）、`keeps_tasks_of`、`on_sync_output_produced` 的都是调度器手里的那一个。工作者的提案第 6 节第 4 条写了共用，没有写后果。后果是：
   - 应用的钩子登记在异步引擎之前，在 `on_async_scheduled` 或 `keeps_tasks_of` 里清空它，任务不入队，也不报错；换成另一个计算的列，任务进了另一个计算的队列。之后送达会怎样，没有试。
   - 在 `on_sync_output_produced` 里改它，当场的输出报错，事务回滚，没有写下别人的列。

   **为什么不阻塞。** N-138 (3) 定的副本是事件与载荷，目标不在内。归属检查另取目标的新副本，没有越过五组规则；这一点用探针试过的只有当场输出一路，进了别的队列的一路只读码。照 N-140 (5) 登记为范围外。派发里「不影响交给别的钩子的」一句若也包括目标，它就是第 2 组的一处缺口，要成立的结果是：一个钩子怎样改收到的目标，都不影响任务进哪个队列、输出写不写得下。
2. **`after_commit` 改事件，派发结果随之改变**（同一探针，动作一路）。变的只有返回给调用方的 `DispatchResult.mutations`；事实行、出箱、触发器、幂等记录，以及提交后处理函数在这次探针里收到的，都不变。业务事务一路没有比派发结果，所以显示相同。提案第 6 节第 3 条只读码，现在试过。并入 OOS-41 即可。
3. **台账的普查表断成两截。** `docs/escaped-defects/2026-12-23-values-handed-over-stay-the-applications.md` 第 74 行是空行，这次补的 6 行因此不在表里显示。

## 已核验并锁定保留的范围

各组分开锁定。

1. `src/runtime/read_query.mbt` 的两处副本，`src/secret_rule_changed_later_test.mbt`。
2. `controller.mbt`、`compliance.mbt`、`retention.mbt`、`test_writer.mbt`、`scheduler.mbt`、`async_hook.mbt` 的本次改动，`src/hook_events_changed_test.mbt`。
3. `src/action_derived_guard_test.mbt`、`src/migration/setup_acceptance_given_wbtest.mbt`，`pg_transaction_protocol_test.mbt` 的屏障。
4. `rule-sites.tsv`、`secret_readers.py`。
5. `inputs.tsv`、`inputs.py`，台账的内容（排版除外）。

首次验收与上次续验锁定的范围照旧。

## 要主 agent 定或登记的事

1. 「不阻塞的发现」第 1 条：登记为范围外，或要求在 A 路补一处。建议登记并尽早补，因为后果是任务无声地丢失。补它会改到锁定范围第 2 条的交出处，需要一并放行。
2. 关闭 OOS-37；OOS-38 里 `iterative_scan` 与排序的一条已由 `6aadde9` 修复。
3. OOS-41 补上「不阻塞的发现」第 2 条。
4. 删去台账第 74 行的空行；「没有修的」里可补上第 1 条的目标。

## 门禁

| 项 | 结果 | 输出 |
|---|---|---|
| `ci.sh`，`978c3e8` 与 `e661aa4` 的试合并，经锁 | 退出码 0，92 / 1209 / 1176；合并没有冲突 | `ci-merge2.txt` |
| 工作者的 31 个变体，在 `8d38540` 上 | 31 个都被抓到，失败的都是所锁性质的测试 | `variants/r3.txt` |
| 本角色的 4 个变体，在 `8d38540` 上 | 4 个都被抓到。其中 `r3 lookups are copied after the rows are read` 名不副实：去掉机密列时读的仍是应用的数组，等于没有副本，与工作者的一个相同；真正移到读回行之后的在下一行 | `variants/r3-own.json`、`r3.txt` |
| 补跑的 11 个，在试合并上：真正移到读回行之后的 1 个；M-06 第 (3)、(4) 步等 B 路清单里改动点落在本次改过的声明里、上面没有选到的 10 个（其中 3 个的原文因 `before_commit` 收成一处而改写） | 11 个都被抓到 | `variants/r3-laneb.json`、`r3-laneb.txt` |
| 以前各步的变体，改动点落在本次改过的声明里的 | 选出 24 个。23 个在试合并上都被抓到（其中 P1、P2、P5 要靠 B 路的测试，在 A 路分支上抓不到）；`C own events lose the relation keys` 没有被抓到，从第 50 圈起就是这样，早已登记 | `variants/r3-again.json`、`r3-again.txt` |
| 红测试 | 工作者的输出：机密两处与钩子的测试，native 与 js 都是 `red [test-failure]`。本角色没有重跑它们，另用自己的探针在 `2b6bf46` 上看到钩子一组的差别，机密两处在修复前的差别见 `probes/re-out.txt` | `E3/red-first.txt`、`E3/red-first-hooks.txt`、`probes/r3-out.txt` |
| `inputs.py`、`rule_sites.py`、`secret_readers.py` | `bad 0`；行集相同；输出相同 | — |
| `.mbti` | `2b6bf46..978c3e8` 无差异 | — |
