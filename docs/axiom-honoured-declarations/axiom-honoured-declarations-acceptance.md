# 验收记录

第 5 圈验收者（M-01 第 2 步第二次返工）覆盖写入。核验对象：`axiom-honoured-declarations` 最后一个提交 `f5f3f53` 的干净克隆；最后一个代码提交是 `b0f4ff3`。

结论：**接受**。M-01 由 `待审` 标为 `已完成`。C3-1 与账本 B-06 闭合，R-02 退休。下一步是 M-02 第 1 步。

## 未闭合缺陷

无阻塞的实现缺陷。M-01 的卡片全部闭合。

### C3-1（已闭合）

专用事件实体在自身列上声明 `@pii` 的 `ExternalBlobRef` 时，擦除删掉了主体的事件行，blob 却留在存储中（`84a132a` 引入）。账本 B-06 是同一机制的派生计数一项，也一并闭合。本圈核验：

- 红证明：以 `dc66cee` 为修复前提交，native 与 js 都是 `red [test-failure]`，20/20。
  - 首个失败断言：`:485` 8 个、`:924` 4 个，都是 blob 存储；`:759` 4 个、`:1057` 4 个，都是派生计数。
  - 输出：`evidence/cycle-5/acceptance/red-event-row-effects-{native,js}.txt`。
- 修复后：同一过滤器在 `ci.sh` 中通过。
- 探针：P7、P8 原样重跑，结果与预期 (b) 逐项一致（`acceptor-probes.txt`）。
- 结构性条件，读码核对 `erase_subject_in_tx`（`src/runtime/compliance.mbt`）：
  - 实体行只有一个处理循环，原 Phase D.1 的删除循环已删除。
  - Phase A.0 只给行打两个标签：`is_interaction_event`，以及在途行。
  - 循环内各项效果取决于什么：
    - 对行的操作（删除或改写）与计入的计数字段：取决于 `is_interaction_event` 与模式；
    - 快照与 blob 收集（`collect_pre_erasure`）：取决于 `matched_columns` 是否非空；
    - `records` 条目：取决于实体是否声明了该主体类别的 `@pii`；
    - 删除事件进入 `fact_events` 还是内部事件：只有「默认 `_InteractionEvent_` 且无匹配列」进入内部事件。
  - 没有按认领阶段分支的副作用。

### C2-1（第 3 圈已闭合）

C2-1 的 8 个测试自 `dc66cee` 起未改动（`git diff dc66cee..HEAD -- src` 只有 `compliance.mbt` 与新测试文件），在 `ci.sh` 中通过。

### 已核验、锁定保留的成果

M-01 全部成果锁定：

- REQ-01 的 B 类归类，35 处。本步没有新增对派生分类的读取。
- REQ-02、REQ-04。
- REQ-03：第 2、3 圈的测试与本圈的 `interaction_event_row_erasure_effects_test.mbt`。
- R-01、R-02、R-03、R-08。
- Invariant B 的允许变更。

## 根因与范围

- **本圈独立复验结果**（证据在 `evidence/cycle-5/acceptance/`）：
  - **门禁**：干净克隆上 `bash scripts/ci.sh` 退出 0，wasm-gc 81/81、native 720/720、js 719/719，墙钟 2 分 32 秒（`ci-f5f3f53.txt`）。CI 之后 `git status` 干净。
  - **快照比对**：退出 0，sqlite 与 postgres 都 identical（`snapcmp-f5f3f53.txt`）。
  - **`.mbti`**：`git diff dc66cee..HEAD -- '*.mbti'` 为空。
  - **REQ-10**：`git diff 7a476fd..HEAD` 中被修改的既有测试只有 `src/runtime/v2_properties_and_routing_test.mbt`（Invariant B，在清单内）。`src/dedicated_event_entity_erase_test.mbt` 是本任务新增的文件。
  - **术语**：本步对 `src` 与 `docs/escaped-defects` 的增量中，没有下游业务词汇。
  - **台账**：`docs/escaped-defects/2026-12-20-dedicated-event-entity-erasure.md` 已按 C3-1 与 B-06 更新：症状、根因、效果维度的普查表、red-first、`fix-commit: 3dc7203`。
- **对抗性探针**（验收者新写，工作者未列的变体；`acceptor-probes.txt`，源码 `probe-zz_accp1{1,2}_test.txt`）：
  - **P11**：专用事件实体与同构事实实体并列，主体有两行 K1（批量）与一行 K3（只经 `owner_id` 属于主体），各挂全局 `Count` 与带 old record 的 `OutboxSpec`。两种模式下两实体逐项一致，差异只有效果表允许的几项：
    - `records` 都是 `rows=3 cols=owner_id+payload_json+user_id`；
    - blob 8→4：两边的 K1 blob 都回收，K3 行的未匹配 blob 都保留；
    - 计数字段：`interaction_events_erased=2`，K3 计入 `fact_rows_*`；
    - Outbox 中两实体的条目相同。
  - **P12**：P11 中事件实体不声明任何 `@pii`（K2 行）。
    - 擦除前，两实体在 Outbox 中各有 3 个提及 u1 的条目；擦除后，两种模式下 Outbox 中都没有提及 u1 的条目。
    - 擦除不为任何实体新增 Outbox 条目，事实实体同样如此。因此 P11、P12 只证明事件实体与事实实体一致、K2 不在 Outbox 留下残余；不证明 `Delete` 进入了 Outbox。
- **工作者标出的三处事实，裁定如下**：
  1. **schema 声明的默认事件实体中匹配 `@pii` 列的事件行，按 K1 处理，不阻塞。** 当前实现两种模式都删除、计入 `interaction_events_erased`，在途行原样保留，`Delete` 被传播。
     - 这一格在任务基线上的行为：把新测试文件单独放入 `7a476fd` 的临时 worktree 运行，4/4 失败（`baseline-7a476fd-declared-default.txt`）：
       - 独立擦除：`interaction_events_erased` 为 0；`Pseudonymize` 改写行而不删除，事件为 `Update`，与 P10 的基线输出一致；
       - 尾部擦除：在途行被处理，回收清单为空，派生计数 0≠1。
     - 这正是 C2-1 的症状，第 3 圈锁定的规则已判定它是缺陷。设计「REQ-03 的口径」写的「`_InteractionEvent_` 行的处理不变」与主 agent 的澄清，只能读作针对无匹配 `@pii` 列的默认事件行与传播一项；若读作保留基线的行去留，就与 REQ-03「与 `_InteractionEvent_` 行相同的处理」和 C2-1 的锁定断言矛盾。
     - 因此按 K1 处理。核对过的要求句子：REQ-03「它们得到与 `_InteractionEvent_` 行相同的处理」；设计第 2 节效果表 K1 列。
     - 口径的文字没有覆盖这一格，见「供独立评审参考」。
  2. **`_InteractionEvent_` 中无匹配 `@pii` 列的行，删除时刻移到传播之前，不阻塞。**
     - 这些删除本就不传播，传播阶段读不到它们的差异。
     - P8 的 default 变体结果不变（u1 仍为 1，属 OOS-03）。
     - 既有测试全部通过。
     - 没有找到可达的可观察差异。
  3. **`Pseudonymize` 下 K1 行的快照取全部匹配列，不阻塞。** 这与效果表「`affected_columns` 为按 S 匹配的 `@pii` 列，两种模式都是」一致。
- **对上一圈预期的核对**（第 4 圈复评写下）：
  - (a) 命中。在 `dc66cee` 上 20/20 `red [test-failure]`，native 与 js 相同；blob 存储断言（`:485`、`:924`）与派生计数断言（`:759`、`:1057`）都有失败；修复后在 `ci.sh` 中通过。
  - (b) 命中。
    - P7：两种模式都是 `blobs_after=1`、`records=["AuditEvent:1"]`、`after_commit=AuditEvent:Delete`、`snaps=AuditEvent:payload_json+user_id`、`interaction_events_erased=1`，`fact_rows_*` 为 0。
    - P8：dedicated 与 dedicated_pii 的 u1 为 0；default 的 u1 仍为 1。
  - (c) 命中。M-01 在第 5 圈判 `已完成`。
  - 投入：
    - 工作者：按运行记录，首轮约 30 分钟，续用约 6 分钟，预计 60 分钟；
    - 验收约 50 分钟，预计 40 分钟。多出的时间用在 P11、P12 与基线单文件运行。
  - M-01 实际用了 5 圈（含 1 次复评），与第 4 圈修正后的估算 5 一致。
- **复发判断**：本圈没有新的缺陷卡。C2-1、C3-1、B-06 三次同因（多副本漂移 · runtime）。第三次在结构上消除：一个循环，效果由类别决定。验证方法也已换成差分对照加变异检验，工作者的 `mutation-qualification.txt` 中 7 个单点变异各被拒收。
- **供独立评审参考**（不阻塞，不构成完成条件）：
  - 设计「REQ-03 的口径」的人口只写了专用事件实体。schema 自己声明默认事件实体并在其上声明 `@pii` 的一格，由主 agent 的澄清与本圈裁定（上文第 1 条）共同确定，设计正文没有写。下次复评时可考虑把这一格写入口径。
  - 擦除产生的变更不为任何实体新增 Outbox 条目，事实实体也一样，见 P11、P12。设计效果表中「传播到 Outbox」一项，在本仓库现行 Outbox 语义下的含义是「与事实行同等」。验收者按与同构事实实体逐项一致的标准判定通过。
  - 第 3、4 圈的参考项仍然成立：混合依赖的 `Custom`（N-12）、EventSource 事件实体（OOS-02）、共享 URI 的 blob（OOS-04）、未匹配列的 blob（OOS-05）、`_InteractionEvent_` 删除不传播（OOS-03）。

## 下一步要达成的结果

M-02 第 1 步（竖切）。

依据：
- Task 核心目标 2、REQ-05、REQ-09、REQ-10；
- 设计 D-04、D-05、R-04、R-06，以及第 6 节 M-02 第 1 步；
- 契约 2。

要成立的结果：

1. **单一建行入口存在。** `src/runtime` 内有 D-04 所述的建行入口：先解析时钟默认值（本步可只留位置），再物化 RSM 初值，再调用存储层。
   - 本步至少要接入两条路径：事件轨 `Transform` 建行（`ComputationContext::create_owned_entity`）与 `Controller::dispatch_event_source` 的行插入。
   - 这两处不再直接调用存储层建行 API。
2. **插入时物化（D-05）。** 在上述两条路径上，目标挂 `RecordStateMachine` 时：
   - `Create` 变更事件已带初始状态与初始版本；
   - 不再跟随只为补初始状态或初始版本的 `Update`；
   - 状态列声明 `nullable=false` 时不再 `NotNullViolation`。
   - 两条路径各在 SQLite 与 PostgreSQL、native 与 js 上有测试断言这三项。
   - RSM 首次计算在行已带初值时若仍发出多余的 `Update`，属于本步的缺陷。
3. **红证明（REQ-09）。** 上述测试以本步修复之前的提交为参照，运行 `escape-proof.sh --target {native,js}`，结果为 `red [test-failure]`。
   - 失败须落在事件形态断言或 `NotNullViolation` 上，不能是编译失败。
   - 测试不依赖修复才引入的公开符号。
4. **R-04 退休。** 实现后跑全套测试，取得断言旧事件形态（`Create` 状态 NULL + `Update`）的既有测试清单。
   - 清单中每一项按 REQ-10 列入设计第 2 节允许变更清单的候选：测试名、原断言、新断言、REQ。
   - 清单之外的既有测试一行不改。
   - 清单为空时，写明全套测试的运行证据。
5. **门禁。**
   - `bash scripts/ci.sh` 退出 0。
   - 快照比对退出 0。若出现漂移，按 R-06 的分支处理：定位引入漂移的改动；漂移若来自 D-05 对快照场景事件形态的正当改变，记录证据并提请复评，不自行改基线。
   - `.mbti` 差异逐条说明，native 与 js 无分叉。

完成条件：
- 1–5 成立；
- 有检查点提交；
- 本文件末尾有「工作者提案」，其中列出契约 2 B 类人口（`evidence/d1/slice-report.md` B2 的检索命令）在本步之后的计数，以及每处的归类：已经过入口、留待第 2 步，或不插入行。
- 本步不标 M-02 `待审`：M-02 还有第 2、3 步。

下一圈的预期（第 6 圈验收者核对）：
- (a) 两条路径的新测试在本步修复前的提交上是 `red [test-failure]`，native 与 js 相同，失败落在 `Create` 事件形态或 `NotNullViolation` 上；修复后在 `ci.sh` 中通过。
- (b) 在新 HEAD 上重算 B2 检索：`protocol.mbt` 中 `create_owned_entity` 与 `controller.mbt` 中 `dispatch_event_source` 的建行，都经由入口函数，不直接调用存储层建行 API；快照比对退出 0。
- (c) M-02 第 1 步在第 6 圈首次验收即被接受。

预计投入：
- 工作者约 60–90 分钟，按「模型放置」用 Fable 5.2 high：建入口、两条路径、约 8 个用例、一次完整 CI、R-04 清单；
- 验收约 40 分钟：一次完整 CI、两组红证明、B2 重算、读码核对入口。

## 门禁

- 当前应红（修复前）：
  - M-02 第 1 步的新测试；
  - 立项红测试 `evidence/d1/red/d1_red_slice_test.mbt` 中成员 3（事件轨 `Transform` 加非空状态列）。
- 完成应绿：
  - 上述测试；
  - `bash scripts/ci.sh` 退出 0；
  - `bash docs/axiom-honoured-declarations/evidence/d1/logs/snapcmp.sh docs/axiom-honoured-declarations/evidence/d0/baseline-ci-7a476fd.log <新 CI 日志>` 退出 0。
- 不得退化：
  - wasm-gc 81/81、native 720/720、js 719/719 中的既有测试全部通过，允许变更清单中的除外；
  - M-01 锁定成果对应的全部测试；
  - 允许变更清单之外，既有测试一行不改。

## 工作者提案

M-02 第 1 步（竖切），首次交验。M-02 保持 `开放`（还有第 2、3 步），本步不标 `待审`。

**提交**
- `d457bc2`：入口、两处接入、12 个测试。
- `db8a423`：2 个自然键测试（只改测试文件）。
- `2c1ab53` 及其后的文档提交：`evidence/cycle-6/`、本段、运行记录。最后一个代码提交是 `db8a423`。

**修改或交付的文件**
- `src/runtime/row_insert.mbt`（新文件）：包内函数 `insert_entity_row_in_tx(storage, tx, entity_name, fields, events)`。函数体依次是：时钟默认值的位置（只有注释，没有实现）、`materialize_rsm_initial_fields`、`storage.create_in_tx`，存储层错误包成 `RuntimeError::Storage`。
- `src/runtime/protocol.mbt`：`ComputationContext::create_owned_entity` 改为调用入口。
- `src/runtime/controller.mbt`：`dispatch_event_source` 的行插入改为调用入口；它之前的 `derived_guard.check_write` 未动。
- `src/insert_time_rsm_initial_state_test.mbt`（新文件，14 个测试，过滤器 `insert-time RSM initial state*`）：
  - EventTrack `Transform` 建行：{状态列非空, 可空} × {SQLite, PG}；
  - DataTrack `Transform` 建行（`create_owned_entity` 的另一组调用方）：同一网格；
  - `dispatch_event_source` 建行：同一网格；
  - 事件源实体声明 `Entity.identity`、自然键已存在时再次派发：{SQLite, PG}。
- 未修改：任何既有测试（`git diff 7c182b1..HEAD --stat -- src` 只有上面四个文件）；`git diff 7c182b1..HEAD -- '*.mbti'` 为空；设计文档。

**验证命令与退出码**（输出在 `evidence/cycle-6/`）
- 本步开始前的完整 CI：`7c182b1` 的树上 `bash scripts/ci.sh` 退出 0，wasm-gc 81/81、native 720/720、js 719/719（`ci-pre-step-7c182b1.txt`）。
- 红证明，参照提交 `7c182b1`：`bash scripts/escape-proof.sh --target {native,js} src 7c182b1 'insert-time RSM initial state*({sqlite,pg})'`，四次都退出 0、`ESCAPE-PROOF: red [test-failure]`、7/7 失败（`red-insert-time-rsm-{sqlite,pg}-{native,js}.txt`）。首个失败位置（测试文件行）：
  - `:266`、`:462`、`:630`、`:760`：派发抛出 `NotNullViolation`（状态列非空的变体与自然键测试）；
  - `:269`、`:465`、`:636`：事件形态，`"Create(status=NULL,version=NULL);Update(status=open,version=0)" != "Create(status=open,version=0)"`（状态列可空的变体）。
  - 红证明按后端分成两个过滤器运行：`escape-proof.sh` 只打印失败输出的最后 80 行，14 个测试合在一次运行里时前两个失败的正文会被截掉。
  - 两个自然键测试在 `7c182b1` 上停在第一次派发（`:760`，`NotNullViolation`），没有执行到「已有行不变」的断言。
- 修复后：`bash scripts/escape-proof.sh --target {native,js} src db8a423 'insert-time RSM initial state*'`，`ESCAPE-PROOF: green`，14/14（`green-insert-time-rsm-{native,js}.txt`）。
- 最近的既有测试在 `7c182b1` 上：四组过滤器都是 `ESCAPE-PROOF: green`（`escape-nearest-tests-pre-fix.txt`）。
- 立项红测试成员 3（`evidence/d1/red/d1_red_slice_test.mbt`，`d1red_m3*`）在修复后的树上：native 2/2、js 2/2 通过。文件临时放入 `src/` 运行后删除，未入库（`green-d1-member3-after-fix.txt`）。
- 完整 CI：`bash scripts/ci.sh` 在 `db8a423` 的树上退出 0；wasm-gc 81/81、native 734/734、js 733/733；墙钟 142 秒（`ci-db8a423.txt`）。CI 之后 `git status` 中没有源码或 `.mbti` 差异。`d457bc2` 的树上（12 个新测试时）退出 0，native 732/732、js 731/731（`ci-d457bc2.txt`）。
- 快照比对：`ci-db8a423.txt` 与 `ci-d457bc2.txt` 对基线日志都退出 0，sqlite 与 postgres 均 identical（`snapcmp-db8a423.txt`、`snapcmp-d457bc2.txt`）。
- 单点变异（native，`mutation-qualification.txt`）：只把 `create_owned_entity` 改回直接调用存储层，8 个 `Transform` 测试失败、6 个事件源测试通过；只把 `dispatch_event_source` 改回，6 个事件源测试失败、8 个 `Transform` 测试通过。

**R-04 的清单**
- 断言旧事件形态的既有测试：0 个。依据：修复后、未改任何既有测试时跑全套，native 728/728、js 727/727 通过（`r04-full-{native,js}-after-fix.txt`，当时树上有 8 个新测试）。
- 执行普查（`r04-census-insert-time-materialization.txt`）：在入口临时插桩后跑 native 全套，入口实际补入状态或版本的调用共 16 次，全部来自新测试；既有测试中没有一个经这两条路径向挂 RSM 的记录建行。插桩未进入任何提交。
- 允许变更清单无新增候选。
- 新测试对三条调用路径都断言建行那次派发中该记录的变更事件恰为一条 `Create`，其后没有 `Update`。

**契约 2 B 类人口在本步之后的计数**（`b2-population-db8a423.txt`，检索命令同 `evidence/d1/slice-report.md` B2）：19 处（本步前 20 处）。

| 归类 | 处数 | 位置 |
|---|---|---|
| 入口内部 | 1 | `row_insert.mbt:39` |
| 已经过入口（不再出现在检索结果中） | 2 | `protocol.mbt:611`（B2 #15）、`controller.mbt:4318`（#5） |
| 留待第 2 步，之前已有物化调用 | 13 | `controller.mbt:520`、`555`、`668`、`4563`、`4643`、`4839`；`business_transaction.mbt:700`、`778`、`1001`、`1521`、`1558`；`audit.mbt:185`、`220` |
| 留待第 2 步，之前没有物化调用 | 4 | `controller.mbt:3353`（#4）、`protocol.mbt:649`（#16）、`687`（#17）、`767`（#18） |
| 不插入行 | 1 | `controller.mbt:4623`（#7，空数组分支） |

**供验收者核对的事实**
1. 入口没有时钟参数。未使用的函数参数在 `moon check --deny-warn` 下报 `unused_value`，所以时钟默认值的位置只是函数体内的一段注释；第 3 步需要给入口及其调用点加上时钟读数。
2. `create_owned_entity` 的调用方共四处：`computations/transform.mbt:449`、`457`（DataTrack）、`1278`（EventTrack）与 `async_computations/handle.mbt:134`（异步计算的实体输出）。前三处有测试；第四处经同一函数，本步没有为它写测试。
3. 本步只建了单行实体建行这一种入口函数；批量、关系、按键 upsert、按键 ensure 的入口函数没有建。
4. 自然键已存在时已有行不变，是存储层 `create_in_tx` 冲突分支的既有行为（设计 D-04 表第一行）。两个自然键测试只在修复后的树上断言这一点；红证明与单点变异 M2 中它们都停在第一次派发，没有任何一次运行显示「已有行不变」这条断言会失败。
5. 没有写台账条目：设计第 6 节把 RSM 初值的台账放在 M-02 第 2 步。

**进度量**：由验收者判定。工作者侧，本步没有使任何一条 REQ 整条成立（REQ-05 还差其余路径）。

**实际投入**：一次工作会话，约 30 分钟：3 次完整 CI、4 组红证明、2 次修复后全套测试、1 次插桩普查、2 个单点变异。

**下一步**：第 6 圈验收。通过后进入 M-02 第 2 步。

**向主 agent 提过的问题**：无。
