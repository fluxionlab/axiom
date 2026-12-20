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

**复评之后、M-01 第 2 步再次返工时**要成立的结果，供独立评审采纳或修正。依据：Task 核心目标 1、REQ-02、REQ-03、REQ-09；概念 8；「复现与结构性修改」。

1. **blob 不留存**：
   - 对象：每个由 `Interaction.event_entity_name` 指名、在自身列上声明 `@pii` 且 `storage_mode=ExternalBlobRef` 的专用事件实体。
   - 要求：独立擦除与尾部擦除后，属于主体、已被删除的事件行所引用的 blob 不再留在 blob 存储中，`Erase` 与 `Pseudonymize` 都如此。
   - 结果与同一 schema 中结构相同的事实实体一致。
   - 尾部擦除中在途行的 blob 保留。
2. **单一的行擦除副作用集**：
   - 这是结构性条件，由「复现与结构性修改」引出。同一行无论由哪一阶段负责擦除，擦除时产生的副作用集只有一个权威实现，不能在两处各写一份。
   - 副作用集取哪些项要逐项定下：blob 删除、hook 擦除前快照、`record_reports`、对下游计算与 Outbox 的传播。按每一项在基线与 `e5fdf95` 上对这类行的实际行为，以及 REQ-03「与 `_InteractionEvent_` 行相同」的文字来定。
   - 这一取舍属于 Task 没有回答的问题，由独立评审写入设计，工作者不自行决定。
3. **验证**：
   - 新增测试覆盖第 1 条与第 2 条中定下要求的每一项副作用，取 {独立, 尾部} × {Erase, Pseudonymize}，在 SQLite 与 PostgreSQL、native 与 js 上通过。
   - 以 `dc66cee`（或任一修复前提交）为修复前提交，`escape-proof.sh` 输出 `red [test-failure]`，失败落在 blob 存储的断言上。
   - C2-1 的 8 个测试与第 2 圈锁定的测试不变且通过。
4. **台账**：`2026-12-20-dedicated-event-entity-erasure.md` 按 C3-1 更新。R-02 在第 1–3 条成立后退休。
5. **门禁**：`bash scripts/ci.sh` 退出 0；快照比对退出 0；`.mbti` 无差异，否则逐条说明。

完成条件：上述 1–5 成立；有检查点提交；本文件末尾有「工作者提案」段。契约 1 全部命令通过且自查通过时，M-01 标 `待审`。

下一圈的预期（可二元判定，若独立评审选择继续）：

- (a) C3-1 的新测试在修复前提交上是 `red [test-failure]`，至少一个失败落在 blob 存储断言上；修复后在 `ci.sh` 中通过。
- (b) 验收者重跑 `probe-zz_accp6_test.txt` 与 `probe-zz_accp5_test.txt`：两种模式都是 `blobs_after=1`，u1 的事件行不留存，`interaction_events_erased` 计入它。
- (c) C2-1 的 8 个测试、锁定测试与 Invariant B 不变且通过。M-01 判 `已完成`。

预计投入：
- 独立评审约 20 分钟；
- 工作者约 40 分钟：一处结构性收敛，4–8 个用例，一次完整 CI；
- 验收约 30 分钟：一次完整 CI、2 组红证明、重跑探针。

## 门禁

- 当前应红（修复前）：
  - C3-1 的新测试；
  - 本圈的验收者探针 P5、P6 在 HEAD `dc66cee` 上 `blobs_after=2`。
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

（第 3 圈的工作者提案已由本圈验收处理，内容见提交 `26fb7d4` 中本文件的版本。下一位工作者在此覆盖写入。）
