# 验收记录

第 2 圈验收者（M-01 第 2 步）覆盖写入。核验对象：`axiom-honoured-declarations` 最后一个提交 `e5fdf95` 的干净克隆；最后一个代码提交是 `2253038`。

结论：**不接受**。M-01 恢复为 `开放`（工作者标的是 `待审`）。有一个阻塞的实现缺陷，见卡片 C2-1。这是本步第一次验收不接受，按「何时复评」不提请复评。

## 未闭合缺陷

### C2-1 专用交互事件实体自身声明 `@pii` 时，主体的事件行没有得到与 `_InteractionEvent_` 行相同的处理（阻塞）

- **现象**：专用事件实体 `AuditEvent` 在 `user_id` 上声明 `@pii(subject_kind="User", subject_key_path="user_id")`，交互通过 `Interaction.event_entity_name` 指向它。验收者探针在 HEAD 上的结果，native 与 js 相同：
  - P3，独立擦除，`Pseudonymize`，payload 里没有主体 id（`{"email":"alice@mail.test"}`）：
    - u1 的 `_InteractionEvent_` 行被删除；
    - u1 的 `AuditEvent` 行**留存**，内容是 `user_id=ANON`，`payload_json` 原样；
    - `interaction_events_erased=1`，按 `_InteractionEvent_` 的处理应为 2。
  - P2，`auto_erase_subject` 的尾部擦除，`Erase`：在途的 `Forget` 事件行被删除。默认实体与不声明 `@pii` 的专用实体都保留这一行，后者见工作者测试 `dedicated event entity erase *: tail erasure keeps the in-flight event row`。
  - P1，与 P3 相同，只是 payload 里含主体 id（`u1@mail.test`）：行被删除，结果正确。可见结果取决于 payload 是否碰巧含有主体 id。
- **证据**：`evidence/cycle-2/acceptance/acceptor-probes.txt`。探针源码是同目录的 `acceptor-probe-source.txt`，放在临时克隆的 `src/` 下运行，未入库。
- **根因机制**：多副本漂移；项目台账词表取 `admission-policy`；模块 `runtime`。机制如下：
  - 同一实体的行由 `erase_subject_in_tx` 的两条路径各自处理：
    - Phase B 是事实路径，按实体上的 `@pii` 声明进入，先执行，不看 `skip_event`；
    - Phase D.1 是事件行路径，按 `user_id` / `payload_json` / `result_ids_json` 匹配，看 `skip_event`。
  - 两条路径之间没有约定谁拥有专用事件实体的行：
    - Phase B 把 `user_id` 假名化后，D.1 拿来匹配的键就没了（P3）；
    - Phase B 的 `Erase` 删掉了 D.1 本应保留的在途行（P2）。
  - `03b0194` 让 D.1 覆盖了专用事件实体，但没有处理它与 Phase B 的关系。
- **能否在任务基线上复现**：能。在 `f771a49`（`97ebe47` 之前）上同一探针得到相同的 P2、P3 结果，见 `acceptor-probes.txt` 末段。`git diff --stat 7a476fd f771a49 -- src/runtime/compliance.mbt src/runtime/controller.mbt` 为空，所以擦除代码与任务基线 `7a476fd` 相同。P1 在 `f771a49` 上也留下了行，本步已修好。
- **逃逸证明**：本步为这一配置新增的两个测试，`dedicated event entity erase {sqlite,pg}: an event entity with its own @pii column is erased once without error`：
  - 在修复前的 `97ebe47` 上已经通过（`red-dee-{native,js}.txt`：6 个中 2 个通过，就是这两个），没有判别力；
  - 断言 `!left.contains("u1")` 会被「假名化后留存」的行满足；
  - payload 为空，覆盖不到 P3；
  - 没有尾部擦除的情形，覆盖不到 P2。
- **逃逸类别**：B，用例不足。擦除的测试机制本身正常，缺的是这些维度：实体自身是否声明 `@pii`、payload 是否含主体 id、独立擦除还是尾部擦除。
- **同类普查**（维度：自身 `@pii` {无, 有} × 模式 {Erase, Pseudonymize} × {独立, 尾部} × payload {含主体 id, 不含}）：
  - 自身无 `@pii`：工作者的 4 个测试覆盖，结果正确。
  - 自身有 `@pii`：
    - Pseudonymize、独立擦除、payload 不含主体 id：错（P3）；
    - Pseudonymize、独立擦除、payload 含主体 id：对（P1）；
    - Erase、尾部擦除：错（P2）；
    - Erase、独立擦除：行被 Phase B 删除，行的去留与 `_InteractionEvent_` 一致（工作者测试只观察了行是否存在）；`interaction_events_erased` 是否计入这些行未核对；
    - Pseudonymize、尾部擦除：未探针。
  - 人口之外：`EventSource` 的事件实体（`dispatch_event_source` 写入的 `es.entity_name`）不在 REQ-03 的文字范围内，本圈未核查，记供评审参考。
- **补救**：见「下一步要达成的结果」第 1–3 条。
- **阻塞判断**：阻塞，依据概念 8。
  - REQ-03 承重核心目标 1，原文要求这些行「得到与 `_InteractionEvent_` 行相同的处理」。P3 中属于主体的行在擦除后留存，P2 中在途行的处理不同。
  - 出错的代码（Phase D.1 对专用事件实体的处理）和测试都是本步新建或修改的。
  - 基线上同样失败不是放行理由，见「探索边界」。
- **复发判断**：与第 1 步的 retention 缺陷、本步的事件折叠擦除缺陷机制不同，不是同因复发。后两者都是「派生分类不分规格」。

### 已核验、锁定保留的成果（返工时不改）

以下结果已由验收者独立核验，返工时只读。

- **REQ-01**：单一判定的读取点全部归类，见下方「契约 1 B 类」。
- **REQ-02**：事件折叠的实体与关系上的擦除。
  - 适用成员：事件轨 `Transform`、仅事件的 `Custom`、整记录 `StateMachine`、`async_config` 内置注册表、引擎接管，每个都 × 两种模式 × SQLite / PG × native / js。
  - 测试：`src/event_folded_erase_test.mbt` 的 10 个擦除测试，以及 2 个状态派生视图测试。
  - 产品代码：`compliance.mbt:1341-1352`、`1383-1394`。
- **REQ-03 中自身未声明 `@pii` 的专用事件实体**：独立擦除与尾部擦除，即 `dedicated_event_entity_erase_test.mbt` 的前 4 个测试，已按 `_InteractionEvent_` 处理。
- **R-08**：擦除部分成立，与第 1 圈的 retention 部分合起来，R-08 退休。
  - 引擎接管成员的行由引擎的 `async_return` 写入，内置句柄不写：`event_folded_erase_test.mbt:817-860` 在 `Applied` 之后断言恰好 2 行；内置 `Transform` 若也写，会有 4 行。
- **`validate_state_derived_view_retention`**：改为读取 `is_event_folded_entity`（`bce9a18`），与原条件等价，因为 R-01 保证每个目标只有一个拥有者。

## 根因与范围

- **本圈独立复验结果**（证据在 `evidence/cycle-2/acceptance/`）：
  - **红证明**，验收者在干净克隆上按工作者写出的命令原样重跑：
    - `escape-proof.sh --target {native,js} src f771a49 'event-folded erase*'`：两个目标都是 `red [test-failure]`，10/10 失败，全部落在 `event_folded_erase_test.mbt:697`，即事件折叠与事实对照的逐项比较。事实对照的断言（`:676`）在修复前已通过。
    - `escape-proof.sh --target {native,js} src 97ebe47 'dedicated event entity erase*'`：两个目标都是 `red [test-failure]`，4 个失败（`:105`、`:191`），2 个通过（即 C2-1 中没有判别力的那两个）。
    - `escape-proof.sh --target {native,js} src f771a49 'state-derived view erase*'`：两个目标都是 green，说明状态派生视图的现有行为在修复前后不变。
  - **门禁**：`bash scripts/ci.sh` 退出 0，墙钟 149 秒；wasm-gc 81/81，native 694/694，js 693/693（`ci-e5fdf95.txt`）。CI 之后 `git status` 干净。
  - **快照比对**：退出 0，sqlite 与 postgres 两行都 identical（`snapcmp-e5fdf95.txt`）。
  - **`.mbti`**：`git diff f771a49..HEAD -- '*.mbti'` 为空。
  - **REQ-10**：`git diff 7a476fd..HEAD` 中被修改的既有测试只有 `src/runtime/v2_properties_and_routing_test.mbt`，即第 1 圈已生效的 Invariant B；本步没有改动它。
  - **术语**：本步对 `src` 与 `docs/escaped-defects` 的增量中，没有下游业务词汇。
- **契约 1 B 类**：独立重做的结果为**通过**（`b-classification-acceptor.txt`）。
  - 工作者列出的 26 处，验收者逐处复读，归类全部同意。
  - 更宽的检索又找到 9 处工作者人口之外的点，逐一归类：
    - `schema.mbt:413`、`439`：定义；
    - `compile.mbt:1454`：单一写者约束；
    - `manifest.mbt:1626`：计算级的清单字段，属迁移重建，范围外；
    - `protocol.mbt:1371`、`1379`、`1413`、`1437`：计算源映射；
    - `table_map.mbt:2986`、`3041`：投影键唯一索引。
    - 它们的语义都不取决于可重建性。
  - 合计 35 处，未知 0。取决于可重建性的 4 处全部读取 `is_event_folded_*`。
- **台账**：
  - `2026-12-20-event-folded-pii-erasure.md` 成立。
  - `2026-12-20-dedicated-event-entity-erasure.md` 标为 `closed`，但 C2-1 未修。返工时须更新它：症状、普查与 `fix-commit`。
  - `2026-12-20-event-folded-pii-erasure.md` 的 `lanes` 写了 `contract`。它的新测试都在根包，按 README 应只归 `facade-e2e` 与 `pg`。这一点不阻塞。这条台账属于已锁定的 REQ-02 成果，返工时允许只更正这一个元数据字段，正文不改。另一条台账的 `lanes` 已是 `pg, facade-e2e`，无需更正。
- **对上一圈预期的核对**：
  - (a) 命中。擦除红测试在 `f771a49` 上是 `red [test-failure]`，失败落在逐项比较上，事实对照先通过；修复后在 `ci.sh` 中通过。
  - (b) 命中。B 类 35 处逐点归类，取决于可重建性的点全部读取 `is_event_folded_*`。
  - (c) 未命中。REQ-03 已复现，修复不完整，见 C2-1。
- **供后续独立评审参考**（不阻塞，不构成完成条件）：
  - 第 1 圈的记录仍然成立：同时带 `event_deps` 与 `data_deps` 的 `Custom` 被归为状态派生视图，所以擦除继续跳过它。
  - 专用事件实体中被 D.1 删除的行不在擦除中传播，与 `_InteractionEvent_` 行相同，工作者已注明。

## 下一步要达成的结果

**M-01 第 2 步（返工）**，只处理 C2-1。依据：Task REQ-03，原文要求「与 `_InteractionEvent_` 行相同的处理」；REQ-09；设计 R-02。上方「已核验、锁定保留的成果」只读。

要成立的不变量：

1. **主体的行不留存**。对每个由 `Interaction.event_entity_name` 指名的专用事件实体，无论它是否在自身列上声明 `@pii`：
   - 独立擦除后，属于主体的行与同一主体的 `_InteractionEvent_` 行结果相同，在 `Erase` 与 `Pseudonymize` 下都不留存；
   - 「属于主体」按擦除开始时的行值判定，即 D.1 现有的 `user_id` / `payload_json` / `result_ids_json` 匹配规则作用于擦除前的值；
   - `report.interaction_events_erased` 计入这些行。
2. **尾部擦除保留在途行**。`auto_erase_subject` 的尾部擦除中，在途交互自己的事件行在专用事件实体中保留，与它在 `_InteractionEvent_` 中、以及在不声明 `@pii` 的专用实体中的处理相同；主体此前的行按第 1 条处理。
   - 理由：REQ-03 要求与 `_InteractionEvent_` 行相同，保留在途行是 `_InteractionEvent_` 处理的一部分（`erase_subject_in_tx` 的文档注释）。
   - 工作者若认为实体自身的 `@pii` 声明应当覆盖这条规则，属于 Task 没有回答的问题：写进运行记录，交主 agent，不自行取舍。
3. **验证**：
   - 新增或修改的测试覆盖上方「同类普查」中「自身有 `@pii`」的四种组合：{Erase, Pseudonymize} × {独立, 尾部}，独立擦除取 payload 不含主体 id 的情形；在 SQLite 与 PostgreSQL、native 与 js 上通过。
   - 断言须能区分「删除」与「假名化后留存」。
   - 以 `e5fdf95`（或修复前的任一提交）为修复前提交，`escape-proof.sh` 输出 `red [test-failure]`，失败落在上述断言上。
   - 现有那两个没有判别力的 `@pii` 用例改为有判别力，或由新用例取代。它们是本步新增的测试，不属于既有测试，不进入允许变更清单。
4. **台账**：`2026-12-20-dedicated-event-entity-erasure.md` 按 C2-1 更新：症状、普查、`fix-commit`。R-02 在本条成立后退休。
5. **门禁**：`bash scripts/ci.sh` 退出 0；快照比对退出 0；`.mbti` 无差异，否则逐条说明。

完成条件：上述 1–5 成立；有检查点提交；本文件末尾有「工作者提案」段。契约 1 全部命令通过且自查通过时，M-01 标 `待审`。

下一圈的预期（可二元判定，供第 3 圈验收者核对）：

- (a) C2-1 的测试在修复前提交上是 `red [test-failure]`，至少有一个失败落在 Pseudonymize 留存行的断言上，至少有一个落在尾部在途行的断言上；修复后在 `ci.sh` 中通过。
- (b) 验收者在新树上重跑本圈的 `acceptor-probe-source.txt`：P2 的 `AuditEvent` 含在途 `Forget` 行；P3 的 `AuditEvent` 不含 u1 的行（无论假名与否）；`interaction_events_erased=2`。
- (c) 锁定成果对应的测试（`event-folded erase*`、`state-derived view erase*`、`dedicated event entity erase*` 前 4 个）与 Invariant B 不变且通过，M-01 在第 3 圈判 `已完成`。

预计投入：工作者约 30 分钟（一处机制、四个用例、一次完整 CI）；验收约 25 分钟（一次完整 CI，2 组红证明，重跑探针）。

## 门禁

- 当前应红（修复前）：C2-1 的新测试；本圈的验收者探针 P2、P3 给出的是错误结果。
- 完成应绿：
  - C2-1 的新测试；
  - `moon test --target wasm-gc src/core`；
  - `bash scripts/ci.sh` 退出 0；
  - `bash docs/axiom-honoured-declarations/evidence/d1/logs/snapcmp.sh docs/axiom-honoured-declarations/evidence/d0/baseline-ci-7a476fd.log <新 CI 日志>` 退出 0。
- 不得退化：
  - wasm-gc 81/81、native 694/694、js 693/693 中的既有测试全部通过；
  - 已生效的允许变更清单之外，既有测试一行不改；
  - 上方锁定成果对应的测试。

## 工作者提案

M-01 第 2 步。工作者侧契约 1 的全部命令通过且自查完成，M-01 标 `待审`（由验收者判定）。

**提交**

- `97ebe47`：擦除修复（事件折叠的实体与关系）与测试 `src/event_folded_erase_test.mbt`。红证明的修复前提交为 `f771a49`。
- `03b0194`：REQ-03 复现后的修复（专用交互事件实体）与测试 `src/dedicated_event_entity_erase_test.mbt`。红证明的修复前提交为 `97ebe47`。
- `bce9a18`：`validate_state_derived_view_retention` 改读 `Schema::is_event_folded_entity`（B 类归类 #6）。
- `2253038`：补专用事件实体自身声明 `@pii` 的非退化用例。
- 其后一个文档提交：两条台账、`evidence/cycle-2/`、本段、运行记录。

**修改与新增的文件**

- 产品代码
  - `src/runtime/compliance.mbt`：
    - 实体桶与关系桶的跳过条件改为 filtered / merged，或 `schema.is_derived_* && !schema.is_event_folded_*`；原读 `derived_guard.is_derived_*`。
    - Phase D.1 遍历默认 `_InteractionEvent_` 与 `schema.interactions` 中出现的每个 `event_entity_name`。
    - 私有参数 `skip_event_id : String?` 改为 `skip_event : (String, String)?`，即事件实体名与 id。
  - `src/runtime/controller.mbt`：尾部擦除改传 `(interaction.event_entity_name, ev_id)`。
  - `src/core/schema.mbt`：`validate_state_derived_view_retention` 的条件改为 `!schema.is_event_folded_entity(name)`。
- 新测试（均在根包 `src`，只用 `f771a49` 已有的公开符号）
  - `src/event_folded_erase_test.mbt`：
    - 10 个擦除测试，覆盖 {事件轨 `Transform`、仅事件 `Custom`、整记录 `StateMachine`、`async_config` `Transform` 走内置注册表} × {SQLite, PG}，每个测试含实体与关系、`Erase` 与 `Pseudonymize`；另有 `AsyncComputationEngine` 接管 × {SQLite, PG}，只测实体。
    - 每例与同 schema 的事实对照逐项比较：剩余行与列值、`report.records`、`after_commit("erase_subject")` 捕获的变更事件、下游全局 `Count`、`include_old_record` 的 `OutboxSpec` 条目。事实对照先单独断言。
    - 2 个状态派生视图测试（数据轨 `Transform` 的实体与关系 × 两种模式 × {SQLite, PG}）：视图不出现在 `report.records`，行跟随源。
  - `src/dedicated_event_entity_erase_test.mbt`，6 个：
    - 独立擦除 × 两种模式 × 两方言；
    - 尾部擦除（`auto_erase_subject`）保留在途事件行 × 两方言；
    - 专用事件实体自身声明 `@pii` × 两种模式 × 两方言。
- 台账
  - `docs/escaped-defects/2026-12-20-event-folded-pii-erasure.md`：tier full，mechanism `admission-policy`，`fix-commit: 97ebe47`。
  - `docs/escaped-defects/2026-12-20-dedicated-event-entity-erasure.md`：tier full，mechanism `admission-policy`，`fix-commit: 03b0194`。REQ-03 以复现并修复闭合。
- `pkg.generated.mbti`：本步无差异，`git diff f771a49..HEAD -- '*.mbti'` 为空。

**REQ-03 / R-02**

已复现：修复前，独立擦除后专用事件实体剩 `["u1","u2"]`；尾部擦除后剩此前的 `Ping` 行与在途的 `Forget` 行。两者都已修复，输出见 `red-dedicated-event-entity-*.txt`。

修复后 Phase D.1 删除的专用事件实体行与 `_InteractionEvent_` 行一样不在擦除中传播。这一点照 REQ-03「与 `_InteractionEvent_` 行相同的处理」的字面执行；挂在事件实体上的计算（如 `Count`）在擦除后不随之更新，默认事件实体本来如此。

**R-08（擦除部分）**

- 内置注册表执行的 `async_config` 成员（实体与关系），以及引擎接管的成员（实体），在擦除执行的那一刻与事实对照逐项一致。
- 引擎接管的关系没有单独测试。理由：引擎句柄按绑定 id 取代内置句柄，与目标种类无关；擦除路径只按记录名与 D-01 分类选择处理方式，不看写入者。

**契约 1 B 类**

- 人口：`evidence/cycle-2/b-population-rg.txt`，一次性 `rg` 原始输出。
- 归类：`evidence/cycle-2/b-classification.txt`，共 26 处：
  - 定义或权威本身 5；
  - 取决于可重建性 4，全部读取 `is_event_folded_*`：`schema.mbt:1843`、`retention.mbt:469`、`compliance.mbt:1347`、`1389`；
  - 不取决于 15：属性级 DataBased 列分类，以及写守卫的单一写者检查；
  - 迁移清单 2 处（`manifest.mbt:3211`、`3270`）：自身编码写权，不取决于可重建性。下游接管检查假定可重建，属 Task 范围外，按 R-06 不改。
  - 未归类 0。

**允许变更清单候选（REQ-10）**

无。本步没有修改任何既有测试，`git diff 7a476fd..HEAD` 中被修改的既有测试仍只有第 1 步的 Invariant B。

插桩普查（`req10-census-erase.txt`）：在新的非跳过分支与专用事件实体分支临时打点，跑 native 全套 692/692。进入这两个分支的只有本步新增的测试，打点次数与新增测试的擦除次数一致。插桩已还原。

**验证命令与退出码**（输出在 `docs/axiom-honoured-declarations/evidence/cycle-2/`）

- 红证明，均为 `ESCAPE-PROOF: red [test-failure]`，在最终树上运行：
  - `bash scripts/escape-proof.sh --target {native,js} src f771a49 'event-folded erase*'`：10/10 失败。失败都在逐项比较的断言上，事实对照断言已先通过。见 `red-erase-{native,js}.txt`。
  - `bash scripts/escape-proof.sh --target {native,js} src 97ebe47 'dedicated event entity erase*'`：4 个失败，2 个 `@pii` 非退化用例通过。见 `red-dedicated-event-entity-{native,js}.txt`。
- 状态派生视图在修复前为 green：`escape-proof.sh --target native src f771a49 'state-derived view erase*'`，见 `view-pre-fix-native.txt`。
- 绿证明 `escape-proof.sh --target {native,js} src HEAD '<同上过滤器>'`：三组均为 `ESCAPE-PROOF: green`，见 `green-{erase,view,dedicated-event-entity}-{native,js}.txt`。
- 最近既有测试在修复前为 green：`escape-nearest-tests-pre-fix.txt`，覆盖 `src/runtime` 的 `*erase_subject*` 与 `Controller::erase_subject*`、`src` 的 `v21 E2E ManagedRuntime*`，以及 `97ebe47` 上的 `*auto*erase*`。
- `bash scripts/ci.sh` 在 `2253038` 上退出 0，墙钟 129 秒：wasm-gc 81/81、native 694/694、js 693/693，见 `ci-2253038.txt`。在 `bce9a18` 上同样退出 0，见 `ci-bce9a18.txt`。
- 快照比对 `bash docs/axiom-honoured-declarations/evidence/d1/logs/snapcmp.sh docs/axiom-honoured-declarations/evidence/d0/baseline-ci-7a476fd.log docs/axiom-honoured-declarations/evidence/cycle-2/ci-2253038.txt`：退出 0，sqlite 与 postgres 均 identical，见 `snapcmp-2253038.txt`。
- `moon info && moon fmt` 后 `git status` 干净；`moon check --deny-warn` native 通过；`moon test --target wasm-gc` `src/core` 81/81 由 `ci.sh` 覆盖。

**进度量**：`open-reqs` 的本步实测值由验收者判定。工作者侧，本步交付 REQ-01 的擦除读取点与 B 类归类、REQ-02、REQ-03，以及 M-01 范围内 REQ-09 的两条台账。

**实际投入**：工作者一次会话。按提交时间，从派发提交 12:17 到最后一个代码提交 12:37，另加证据、台账与文档约 15 分钟；含 2 次完整 CI，分别约 200 秒与 130 秒。

**下一步**：M-01 验收（`待审`）。通过后进入 M-02 第 1 步。

**向主 agent 提过的问题**：无。
