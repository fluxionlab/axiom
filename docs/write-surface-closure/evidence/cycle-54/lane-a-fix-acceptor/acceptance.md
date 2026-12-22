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
