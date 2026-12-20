# 验收记录

第 3 圈验收者（M-01 第 2 步返工）覆盖写入。核验对象：`axiom-honoured-declarations` 最后一个提交 `dc66cee` 的干净克隆；最后一个代码提交是 `84a132a`。

结论：**提请复评**。M-01 恢复为 `开放`（工作者标的是 `待审`）。C2-1 已闭合，但修复引入了一个阻塞的实现缺陷 C3-1。这是 M-01 第 2 步连续第二次验收不接受，按「何时复评」①提请运行期独立评审；按「模型放置」，同一步被连续两次退回时由主 agent 换工作者模型。

## 未闭合缺陷

### C3-1 专用事件实体在自身列上声明 `@pii` 的 `ExternalBlobRef` 时，擦除删掉了主体的事件行，blob 却留在 blob 存储中（阻塞，`84a132a` 引入的回归）

- **现象**：专用事件实体 `AuditEvent` 在 `user_id` 上声明 `@pii(subject_key_path="user_id")`，另有一列 `@pii` 且 `storage_mode=ExternalBlobRef(max_inline_bytes=16)`。验收者探针在 SQLite 上的结果，native 与 js 相同：
  - P6，blob 列是 `payload_json`，行由 `dispatch("Ping")` 写入，每个主体的 payload 内容不同：
    - HEAD `dc66cee`：`Erase` 与 `Pseudonymize` 都是 `blobs_before=2 blobs_after=2`，u1 的事件行已删除。u1 payload 的 blob 已无行引用，但仍留在 blob 存储中；
    - `e5fdf95` 与任务基线 `7a476fd`：两种模式都是 `blobs_after=1`，u1 的 blob 被删除。
  - P5，blob 列是单独的 `scan` 列，行由 `create_fact` 写入：结果与 P6 相同。
- **证据**：
  - 输出：`evidence/cycle-3/acceptance/acceptor-probes-blob.txt`，含 HEAD、`e5fdf95`、`7a476fd` 三棵树；
  - 源码：同目录 `probe-zz_accp5_test.txt`、`probe-zz_accp6_test.txt`，放在临时克隆的 `src/` 下运行，未入库。
- **根因机制**：多副本漂移（项目台账词表沿用 `admission-policy`），模块 runtime。
  - `erase_subject_in_tx` 对同一行仍有两套擦除实现，它们的副作用不同。
    - 事实路径（Phase B）：删除或覆盖行；收集并删除 `ExternalBlobRef` 描述符；为 `PiiErasureHook` 拍擦除前快照；写 `record_reports`；产生可传播的 `fact_events`。
    - 事件行路径（Phase D.1）：只有 `delete_in_tx`，内部事件不传播。
  - `84a132a` 把主体的事件行整体划给 D.1（`claimed_event_rows`，`compliance.mbt` Phase A 的过滤），这些行于是失去了事实路径的全部副作用。blob 清理的丢失已由 P5、P6 执行确认。
  - 另外三项是读码确认，未执行：
    - 擦除前快照：`collect_pre_erasure` 只遍历 `resolved_ent_rows`，被认领的行已不在其中；
    - `record_reports`；
    - 下游传播。
  - 对 `_InteractionEvent_` 来说这三项缺失是既有行为；对在自身列上声明了 `@pii` 的专用事件实体，在 `e5fdf95` 与基线上都存在，`84a132a` 之后没有了。是否要求它们，见「下一步要达成的结果」第 2 条。
- **能否在任务基线上复现**：不能。`7a476fd` 与 `e5fdf95` 上 blob 被删除，回归由 `84a132a` 引入。
- **逃逸证明**：
  - 工作者声称通过的命令都没有 blob 维度：
    - `escape-proof.sh … 'dedicated event entity with @pii erase*'`；
    - `ci.sh`；
    - 重跑的 P1–P3 探针。
  - 最近的既有 blob 擦除测试 `src/runtime/v21_erase_subject_compliance_test.mbt` 只用事实实体，不经事件行路径。
  - 归为「没有相关测试」。
- **逃逸类别**：B，用例不足，缺「事实路径副作用」这一维度。另见下方复发判断。
- **同类普查**：本圈只执行了 blob 一项，其余未执行。
  - 被认领的行失去的事实路径副作用共四项：blob、hook 快照、`record_reports`、传播；
  - 「在途行」与「非事件行」都不经 D.1：P2 与 P4 结果正确，见 `acceptor-probes-p1-p4.txt`。
- **阻塞判断**：阻塞，依据概念 8。
  - 由本任务的改动造成，位于本步修改的产品代码中。
  - 与核心目标 1 和 REQ-02、REQ-03 冲突：被擦除主体在已声明的 `@pii` 列上的字节，在擦除后仍留在 blob 存储中。
- **复发判断**：与 C2-1 同因复发。
  - 同一条规则：同一实体的行由两套擦除实现各自处理。
  - 同一失效因果：两套实现之间不一致。C2-1 是没有约定行归谁处理；C3-1 是约定了归属，却划给了副作用较少的那一套。
  - 上次定向排查为何漏掉：第 2 圈普查的维度是 {自身 `@pii`} × {模式} × {独立 / 尾部} × {payload 是否含主体 id}，只看行的最终状态，没有列出事实路径的副作用。第 2 圈验收者与工作者都用了这组维度。
  - 这次的修正：把「行被擦除时产生的全部副作用」列为普查维度，并按「复现与结构性修改」把消除该机制写入完成条件。

### C2-1（已闭合）

专用事件实体自身声明 `@pii` 时，`Pseudonymize` 留下主体的行，尾部擦除删掉在途行。本圈核验：

- 红证明在干净克隆上 8/8 `red [test-failure]`，native 与 js 相同（`red-dee-pii-{native,js}.txt`）。失败位置：
  - `:329`：Pseudonymize 留存行；
  - `:330`：`interaction_events_erased`；
  - `:356`：尾部在途行。
- 修复后在 `ci.sh` 中通过。
- P1–P3 重跑结果符合预期。

### 已核验、锁定保留的成果（返工时不改）

- 第 2 圈锁定的全部成果不变：
  - REQ-01 的 B 类归类，35 处；
  - REQ-02 的事件折叠擦除，10 个测试 + 2 个状态派生视图测试；
  - 自身未声明 `@pii` 的专用事件实体，`dedicated_event_entity_erase_test.mbt` 的前 4 个测试；
  - R-08；
  - `bce9a18`。
  - 本步的 diff 只有两个 hunk，都在 `@pii` 段（`git diff e5fdf95..HEAD -- src/dedicated_event_entity_erase_test.mbt | grep '^@@'`）。本步没有新增对派生分类的读取。
- C2-1 的 8 个测试及其断言：
  - 断言的是行的去留、`interaction_events_erased`、在途行原样保留；
  - 返工时须继续成立，断言只可增加，不可放宽。

## 根因与范围

- **本圈独立复验结果**（证据在 `evidence/cycle-3/acceptance/`）：
  - **门禁**：`bash scripts/ci.sh` 退出 0，wasm-gc 81/81、native 700/700、js 699/699（`ci-dc66cee.txt`）。CI 之后 `git status` 干净。
  - **测试数**：700 = 694 − 2 + 8，js 同理，与工作者提案一致。
  - **快照比对**：退出 0，sqlite 与 postgres 都 identical（`snapcmp-dc66cee.txt`）。
  - **红证明**：`escape-proof.sh --target {native,js} src e5fdf95 'dedicated event entity with @pii erase*'` 两个目标都是 `red [test-failure]`，8/8。
  - **M-01 其它测试文件**：自其红证明被验收以来未改动，`git log -1` 分别为 `3167c06`、`5a0c3be`、`97ebe47`。第 1、2 圈的红证明仍然有效，本圈未重跑。
  - **`.mbti`**：`git diff e5fdf95..HEAD -- '*.mbti'` 为空。
  - **REQ-10**：`git diff 7a476fd..HEAD` 中被修改的既有测试只有 `v2_properties_and_routing_test.mbt`，即 Invariant B。
  - **术语**：本步对 `src` 与 `docs/escaped-defects` 的增量中，没有下游业务词汇。
- **对抗性探针**：
  - P4（`probe-zz_accp4_test.txt`）：专用事件实体的第二个 `@pii` 列 `owner_id` 指向主体，`user_id` 不指向。这类行仍由事实路径处理：`Erase` 删除，`Pseudonymize` 覆盖 `owner_id`。结果正确。
  - P5、P6：发现 C3-1。
- **台账**：`2026-12-20-dedicated-event-entity-erasure.md` 记为 `closed`、`fix-commit: 84a132a`，但 C3-1 是该修复引入的。返工时须更新：症状、根因、普查、`fix-commit`。
- **对上一圈预期的核对**：
  - (a) 命中。8/8 `red [test-failure]`，失败落在 Pseudonymize 留存行（`:329`）与尾部在途行（`:356`）的断言上；修复后在 `ci.sh` 中通过。
  - (b) 命中。P2 含在途 `Forget|u1`；P3 不含 u1 的行；`interaction_events_erased=2`（`acceptor-probes-p1-p4.txt`）。
  - (c) 部分命中：
    - 锁定测试与 Invariant B 不变且通过，命中；
    - 「M-01 在第 3 圈判 `已完成`」未命中，原因是 C3-1。
  - 投入：
    - 工作者实测约 15 分钟，预计 30；
    - 验收约 40 分钟，预计 25，多出的部分用在 blob 探针的三棵树。
    - 用时低于预计而主要预期未命中，不算投入预计准确。
- **供独立评审参考**（不阻塞，不构成完成条件）：
  - 第 2 圈的两条记录仍然成立：
    - 同时带 `event_deps` 与 `data_deps` 的 `Custom` 被归为状态派生视图，擦除跳过它；
    - `EventSource` 的事件实体不在 REQ-03 的文字范围内，未核查。
  - 第 2 圈记录的「专用事件实体中被 D.1 删除的行不传播」：对在自身列上声明 `@pii` 的专用事件实体，这在 `84a132a` 之后成了相对基线的行为变化，见 C3-1。
  - 范围外，既有行为：`ExternalBlobRef` 按内容寻址时，两个主体内容相同的 blob 共用一个 URI，擦除一个主体会删掉另一个主体仍在引用的 blob。
    - 在 `e5fdf95` 上观察到：P6 初版两个主体 payload 相同，`blobs_before=1 → after=0`，u2 的行仍在；
    - 与本任务改动无关，建议记入账本 `out-of-scope`。

## 下一步要达成的结果

由第 4 圈运行期复评写入，结论为「继续」，覆盖第 3 圈验收者的草案。本节对应 M-01 第 2 步再次返工。

依据：
- Task 核心目标 1、REQ-02、REQ-03、REQ-09、REQ-10；
- 设计第 2 节「REQ-03 的口径」：效果表、取舍、结构性条件与验证方法均以该节为准，本节不重复；
- 账本 B-06；
- 证据 `evidence/cycle-4/review/review-probes.txt`。

要成立的结果：

1. **效果表成立。**
   - 对象：专用事件实体 E 中主体行的 K1、K2、K4 三类。
   - 要求：「行的去留、变更事件、blob、hook 快照、报告」各列逐项成立，覆盖 {独立, 尾部} × {`Erase`, `Pseudonymize`}。
   - K3（事实路径）行为不变。
2. **结构性条件成立。** 一行产生哪些效果，只取决于它的类别（K1–K4）。效果的实现在 `erase_subject_in_tx` 中只有一处。验收者读码核对：认领阶段只决定对行的操作与计数字段，不再各自产生或省略 blob、快照、`records` 与变更事件。
3. **差分对照测试。**
   - 按设计「验证方法」新增：E 与同构事实实体 F，每个主体的 blob 内容不同，E 与 F 上各挂同形的数据型计数。
   - E 与 F 的全部可观察量只允许出现效果表写明的差异。
   - K2 另测：`Delete` 被传播，派生计数归位；没有快照；hook 上下文的 `external_blobs` 中没有它的描述符（取舍 3）。
   - SQLite 与 PostgreSQL、native 与 js 都通过。
4. **红证明。**
   - 命令：以 `dc66cee` 为修复前提交，`escape-proof.sh --target {native,js}`。
   - 期望输出 `red [test-failure]`。失败须落在 blob 存储断言与派生计数断言上，不能只是计数字段不同。
   - 测试不依赖修复才引入的公开符号。
5. **不得退化。**
   - C2-1 的 8 个测试与第 2 圈锁定的测试，断言保持不变且通过；锁定断言只可增加，不可放宽。
   - Invariant B 不变。
   - 允许变更清单之外的既有测试一行不改。若既有测试因传播而改变结果，停下记录，不自行改测试。
6. **台账与门禁。**
   - `2026-12-20-dedicated-event-entity-erasure.md` 按 C3-1 与 B-06 更新：症状、根因、普查维度（含副作用维度）、`fix-commit`。
   - `bash scripts/ci.sh` 退出 0。
   - 快照比对退出 0。
   - `.mbti` 差异为空，否则逐条说明。
   - R-02 在 1–5 成立后退休。

完成条件：
- 上述 1–6 成立；
- 有检查点提交；
- 本文件末尾有「工作者提案」；
- 契约 1 全部命令通过且自查通过时，M-01 标 `待审`。

下一圈的预期（第 5 圈验收者核对）：

- (a) 新的差分对照测试在 `dc66cee` 上是 `red [test-failure]`，native 与 js 相同，失败中至少有一处在 blob 存储断言上、一处在派生计数断言上；修复后在 `ci.sh` 中通过。
- (b) 验收者把 `evidence/cycle-4/review/probe-zz_rvp7_test.txt` 与 `probe-zz_rvp8_test.txt` 原样放入临时克隆的 `src/` 下，在新 HEAD 上重跑：
  - P7 两种模式都是 `blobs_after=1`，`records=["AuditEvent:1"]`，`after_commit` 含 `AuditEvent:Delete`，`snaps` 含 `AuditEvent:payload_json+user_id`，`interaction_events_erased=1`，`fact_rows_*` 为 0；
  - P8 的 dedicated 与 dedicated_pii 擦除后 u1 计数为 0，default 不变（u1 仍为 1，范围外）。
- (c) M-01 在第 5 圈判 `已完成`。

预计投入：
- 工作者约 60 分钟，按「模型放置」换为 Fable 5.2 high：一处结构性合并、约 8–12 个用例、一次完整 CI；
- 验收约 40 分钟：一次完整 CI、两组红证明、P7 与 P8 重跑、读码核对结构性条件。

## 门禁

- 当前应红（修复前）：
  - C3-1 的新测试；
  - 本圈的验收者探针 P5、P6 在 HEAD `dc66cee` 上 `blobs_after=2`；
  - 第 4 圈复评探针 P7、P8 在 `3647381` 上的结果与下一圈预期 (b) 不符（`evidence/cycle-4/review/review-probes.txt`）。P9 用于说明取舍 3，修复前后都不要求改变它的输出。
- 完成应绿：
  - C3-1 的新测试；
  - `moon test --target wasm-gc src/core`；
  - `bash scripts/ci.sh` 退出 0；
  - `bash docs/axiom-honoured-declarations/evidence/d1/logs/snapcmp.sh docs/axiom-honoured-declarations/evidence/d0/baseline-ci-7a476fd.log <新 CI 日志>` 退出 0。
- 不得退化：
  - wasm-gc 81/81、native 700/700、js 699/699 中的既有测试全部通过；
  - 已生效的允许变更清单之外，既有测试一行不改；
  - C2-1 的 8 个测试与上方锁定成果对应的测试。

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
