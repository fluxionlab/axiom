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

M-01 第 2 步第二次返工（新工作者）。本次修改的阻塞条目：C3-1 与账本 B-06。工作者侧契约 1 的全部命令通过、自查完成，M-01 标 `待审`，由验收者判定。

**提交**
- `3dc7203`：修复与测试。
- `b0f4ff3`：主 agent 回答之后补的 4 个传播测试（只追加在测试文件末尾，产品代码未改）。
- `14ae646`、`136a714` 与 `b0f4ff3` 之后的一个文档提交：台账、`evidence/cycle-5/`、本段、运行记录。

**修改或交付的文件**
- `src/runtime/compliance.mbt`（只改 `erase_subject_in_tx` 与两处注释 / 字段注释）：
  - `MatchedPiiEntityRow` 增加 `is_interaction_event`；
  - Phase A.0 只给行定类别（交互事件行、在途行），不再把行从 Phase A 中排除；Phase A 只排除在途行；
  - 无匹配 `@pii` 列的交互事件行以空的 `matched_columns` 并入同一份按实体的行清单；未声明该主体类别 `@pii` 的事件实体排在声明了的实体之后；
  - Phase B 的实体部分改为单个循环，原 Phase D.1 的删除循环已删除；
  - `SubjectErasureReport` 的四个字段加了文档注释。
- `src/interaction_event_row_erasure_effects_test.mbt`（新文件，20 个测试，过滤器 `interaction event row erasure effects*`）：
  - 8 个对照测试：`AuditEvent` 与同构事实实体 `AuditFact`，{独立, 尾部} × {`Erase`, `Pseudonymize`} × {SQLite, PG}；
  - 4 个无匹配 `@pii` 列的事件行测试：{独立, 尾部} × {SQLite, PG}，每个测试内跑 {实体未声明 `@pii`, `@pii` 声明在事件行未填的列上并另有一行事实行} × 两种模式；
  - 4 个 schema 声明的默认事件实体测试：{独立, 尾部} × {SQLite, PG}，每个测试内跑两种模式。
  - 4 个 schema 声明的默认事件实体的传播测试（`b0f4ff3`）：同一网格，schema 另挂一个对该实体的数据型计数；断言派生计数、提交的变更事件与 `before_commit` 批次。
- `docs/escaped-defects/2026-12-20-dedicated-event-entity-erasure.md`：症状、证据、根因、逃逸证明、类别依据、效果维度的普查表、red-first、修复；`fix-commit: 3dc7203`。
- `docs/axiom-honoured-declarations/evidence/cycle-5/`。
- 未修改：`src/dedicated_event_entity_erase_test.mbt` 及其它既有测试（`git diff 2d1fc78..HEAD --stat -- src` 只有上面两个源文件）；`git diff 2d1fc78..HEAD -- '*.mbti'` 为空。

**验证命令与退出码**（输出在 `evidence/cycle-5/`）
- 红证明：`bash scripts/escape-proof.sh --target {native,js} src dc66cee 'interaction event row erasure effects*'`，退出 0，`ESCAPE-PROOF: red [test-failure]`，20/20 失败，native 与 js 相同（`red-event-row-effects-{native,js}.txt`）。首个失败断言：
  - `:485`（blob 存储，事件行对事实行）：8 个对照测试，`true != false`；
  - `:759`（派生计数）：4 个无匹配列测试，独立 `1 != 0`，尾部 `2 != 1`；
  - `:924`（blob 存储）：4 个默认事件实体测试，`true != false`；
  - `:1057`（派生计数）：4 个默认事件实体的传播测试，独立 `1 != 0`，尾部 `2 != 1`。
- 传播测试的红证明，参照提交取把该行为从传播改为不传播的 `84a132a`：`bash scripts/escape-proof.sh --target {native,js} src 84a132a 'interaction event row erasure effects*matched @pii event rows on a schema-declared default event entity'`，退出 0，`ESCAPE-PROOF: red [test-failure]`，4/4 失败，都在 `:1057`（`red-declared-default-propagation-{native,js}.txt`）。
- 完整 CI：`bash scripts/ci.sh` 在 `b0f4ff3` 的树上退出 0；wasm-gc 81/81、native 720/720、js 719/719（`ci-b0f4ff3.txt`）。CI 之后 `git status` 中没有源码或 `.mbti` 差异。`3dc7203` 的树上（16 个新测试时）同样退出 0，716/716、715/715（`ci-3dc7203.txt`）。
- 只改内核、尚未加入新测试时的完整 CI：退出 0，wasm-gc 81/81、native 700/700、js 699/699（`ci-kernel-change-existing-tests-only.txt`）。
- 快照比对：三份 CI 日志都退出 0，sqlite 与 postgres 均 identical（`snapcmp-b0f4ff3.txt`、`snapcmp-3dc7203.txt`、`snapcmp-kernel-change-existing-tests-only.txt`）。
- 探针重跑（临时克隆，native + SQLite；`probes-rerun.txt`）：P7、P8 为验收记录预期 (b) 的原样源码；另有 P4、P5、P6、P9 与本圈新增的 P10（源码 `probe-zz_p10_test.txt`，在新树、`7a476fd`、`dc66cee` 上各跑一次）。
- 变异检验（临时克隆，8 个单点变异，`mutation-qualification.txt`）：每个变异下失败的测试与首个失败断言行。M8（默认事件实体的事件行一律不传播）只被 `b0f4ff3` 的传播测试拒收。

**同类定向扫查**：做过。按「被事件行规则认领的行」这一人口，在专用事件实体之外另有一个成员：schema 自己声明默认事件实体 `_InteractionEvent_` 并在其上声明 `@pii`。P10 在 `dc66cee` 上显示同样的四项缺失（blob、快照、`records`、变更事件），在 `7a476fd` 上四项俱在。修复前后证据：`probes-rerun.txt` 的 P10 三节，`red-event-row-effects-*.txt` 的 `:924`。

**供验收者核对的事实**（设计「REQ-03 的口径」没有逐字规定的三处）
1. schema 声明的默认事件实体中，匹配 `@pii` 列的事件行：两种模式都删除、计入 `interaction_events_erased`、blob 回收、有快照、计入 `records`，`Delete` 被传播。传播一项的依据是主 agent 的澄清（见下方问题）；六项都有测试断言。
2. `_InteractionEvent_` 中无匹配 `@pii` 列的行，删除照旧不传播，但删除的时刻从传播之后移到了传播之前（与其它行在同一个循环里）。既有测试无一因此改变结果。
3. 匹配 `@pii` 列的事件行在 `Pseudonymize` 下被删除，其快照的 `affected_columns` 取匹配到的全部 `@pii` 列（与 `Erase` 相同），不经改写路径对数据型派生列的过滤。

**进度量**：由验收者判定。工作者侧，C3-1 与 B-06 的完成条件 1–6 均有对应证据；R-02 的退休条件随之满足。

**实际投入**：一次工作会话加一次续用，合计约 60 分钟：4 次完整 CI、3 组红证明、2 轮变异检验加 M8、探针在三棵树上运行。

**下一步**：第 5 圈验收（M-01 `待审`）。通过后进入 M-02 第 1 步。

**向主 agent 提过的问题**：1 个。
- 问题：schema 声明的默认事件实体中匹配 `@pii` 列的事件行，其删除是否传播。
- 回答（`retro.md`「回答工作者提问 · 主 agent」，提交 `ed54059`）：传播。属澄清，不是新决定：「`_InteractionEvent_` 行的处理不变」以任务基线 `7a476fd` 为参照；取舍第 1 条的「不传播」说的是无匹配 `@pii` 列的默认事件行。
- 处置：实现原本即取基线行为，产品代码未改；补了 4 个传播测试与对 `84a132a` 的红证明（`b0f4ff3`）。
