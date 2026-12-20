# 验收记录

本文件由立项评审 d2 在判「通过」时建立，写入 M-01 第 1 步的预期；第 1 圈验收者覆盖本文件。

## 未闭合缺陷

无（尚未开始实现）。

## 根因与范围

无（尚未开始实现）。缺陷的背景、机制与根因见设计第 1 节与 Task「背景」。

## 下一步要达成的结果

**M-01 第 1 步（竖切）**，依据：设计 D-01、D-03，R-01、R-03、R-08、R-09，契约 1，允许变更清单。

要成立的不变量与判定标准：

1. `src/core` 中有 D-01 定义的单一权威判定（实体、关系各一）；`Schema::is_derived_entity` / `is_derived_relation` 的对外行为不变。
2. `Controller::maintain_entity_retention` 对事件折叠实体按事实实体执行 `Ttl` 与 `Cap`：同一 schema 中结构相同的事实实体作对照，删除行数与剩余行逐项一致。
3. 状态派生视图上的 `Entity.retention` 由 `Schema::compile` 报 `SchemaError::InvalidRetention`，错误信息指明派生它的绑定；测试在 `src/core`，native、js、wasm-gc 三目标通过。Invariant B 测试按允许变更清单改为断言编译期拒绝。
4. 2、3 各有一个按 REQ-09 写成的红测试：修复前提交上 `escape-proof.sh` 输出 `red [test-failure]`（不得是 `compile-failure`），修复后绿；SQLite 与 PostgreSQL、native 与 js 上通过。台账一条（`docs/escaped-defects/`）。
5. R-01：以测试确认同一实体不能同时被事件折叠绑定与状态派生绑定拥有（现有的唯一拥有者校验）；测试表明混合可达时按 R-01 的分支提请复评。
6. R-03：实现拒绝后全套测试中因此失败的既有测试全部列出，按 R-03 的分支进入允许变更清单（测试名、原断言、新断言、REQ），由验收者核对后生效；清单之外的既有测试一行不改。在事件折叠实体上声明 retention 且派发后自动清理、行数因 D-03 变化的既有测试一并列出。
7. R-08（本步只覆盖可达性与 retention；擦除部分随第 2 步，见账本 N-10）：以测试确认事件型 `Custom` 与带 `async_config` 的变体作为实体目标可达，且 retention 在执行时刻对它们的行与对同步事件轨 `Transform` 成员一致；并执行、记录「清理之后，在途异步任务返回时目标记录的状态」这一事实（账本 B-04 处置说明中为读码推断）。R-08 在第 2 步确认擦除一致后才完全退休。
8. 快照比对：`bash docs/axiom-honoured-declarations/evidence/d1/logs/snapcmp.sh docs/axiom-honoured-declarations/evidence/d0/baseline-ci-7a476fd.log <本步 CI 日志>` 退出 0。新写的文本证据用 `.txt`。

完成条件：上述 1–8 成立；检查点提交；「工作者提案」段写在本文件末尾。

下一圈的预期（可二元判定，供第 1 圈验收者核对）：

- (a) 2、3 的红测试在修复前提交上各输出 `red [test-failure]`，修复后在 `bash scripts/ci.sh` 中通过。
- (b) 实现拒绝后，因状态派生视图上的 retention 声明而失败的既有测试，每一个都属于 R-03 分支的两类之一（断言了跳过行为，或只是顺带声明）并进入允许变更清单；出现两类都不是的成员，说明 D-03 对既有用法的影响被低估。
- (c) 快照比对退出 0。

预计投入：工作者一次会话约 45 分钟（设计第 7 节的假设区间 30–60 分钟），验收一圈约 25 分钟（含一次完整 CI，约 150 秒机器时间）。

## 门禁

- 当前应红（修复前）：第 2、3 项的红测试。
- 完成应绿：上述红测试；`moon test --target wasm-gc src/core`；`bash scripts/ci.sh` 退出 0；快照比对退出 0。
- 不得退化：基线 `wasm-gc 74/74`、`native 650/650`、`js 649/649` 中允许变更清单之外的全部测试。

## 工作者提案

M-01 第 1 步。里程碑状态保持 `开放`：第 2 步（擦除）未做，本步不标 `待审`。

**提交**

- `3167c06`：修复与测试。
- `5a0c3be`：补整实体 `StateMachine` 成员的覆盖。
- 其后一个文档提交：台账、证据、本段、运行记录。修复前提交（red 基准）为 `7ac7a79`。

**修改与新增的文件**

- 产品代码
  - `src/core/schema.mbt`：新增私有字段 `event_folded_entity_set` / `event_folded_relation_set`、`compute_event_folded_target_sets`、公开的 `Schema::is_event_folded_entity` / `Schema::is_event_folded_relation`，以及 `validate_state_derived_view_retention`。
  - `src/core/compile.mbt`：填充上述字段；在唯一拥有者校验之后调用该校验。
  - `src/runtime/retention.mbt:466`：跳过条件改为 `is_derived_entity && !is_event_folded_entity`。
- 新测试
  - `src/core/derived_view_retention_compile_test.mbt`：7 个，编译期拒绝与 R-01。
  - `src/event_folded_retention_test.mbt`：12 个，事件轨 `Transform` / 事件型 `Custom` / 整实体 `StateMachine` × `Ttl` / `Cap` × SQLite / PostgreSQL。
  - `src/event_folded_async_retention_test.mbt`：6 个，R-08 的 `async_config` 成员。
  - `src/runtime/event_folded_classification_test.mbt`：1 个，单一判定的实体与关系两面，以及 `is_derived_*` 不变。
- 既有测试的改动：`src/runtime/v2_properties_and_routing_test.mbt`，Invariant B，见下方候选。
- 台账：`docs/escaped-defects/2026-12-20-event-folded-entity-retention.md`，tier full，`fix-commit: 3167c06`。
- `pkg.generated.mbti` 的差异只有 `src/core` 两行新增：`pub fn Schema::is_event_folded_entity(Self, String) -> Bool` 与 `pub fn Schema::is_event_folded_relation(Self, String) -> Bool`。其它包无变化。

**允许变更清单候选（R-03）**

| 测试 | 文件 | 原断言 | 新断言 | REQ |
|---|---|---|---|---|
| 原名 `External ComputationBinding Invariant B: external ComputationBinding(Entity) exempts derived entity from EntityRetention`，改名为 `External ComputationBinding Invariant B: Schema::compile rejects EntityRetention on a state-derived ComputationBinding(Entity) target` | `src/runtime/v2_properties_and_routing_test.mbt:1860` | schema 编译通过；对派生实体的 retention 返回 `removed == 0`，事实实体被清理 | `Schema::compile` 报 `InvalidRetention(entity="DerivedLog")`，detail 含绑定 id `entity:DerivedLog`；测试由 `async test` 改为同步 `test`（schema 不再编译，原运行时部分无法执行） | REQ-04 |

R-03 的实测：

- 实现拒绝后跑全套测试：native 666/666（`evidence/cycle-1/` 中的 CI 日志）。除 Invariant B 外，没有既有测试因状态派生视图上的 retention 声明而失败。
- 「全套通过」看不见被 `catch` 吞掉的拒绝，例如禁忌矩阵与随机 schema 生成器。为此在 `validate_state_derived_view_retention` 抛错前临时插桩，跑 native 全套 676/676 后还原（`evidence/cycle-1/r03-census-state-derived-view-rejections.txt`）。全套恰好触发 5 次拒绝：4 个新 core 测试，加改写后的 Invariant B。没有其它 schema 在状态派生视图上顺带声明 retention。
- 在事件折叠实体上声明 retention 的既有 schema，以 native 全套插桩普查（`evidence/cycle-1/r03-census-event-folded-retention.txt`）只找到一个：`src/core/core_test.mbt` 的 `valid full schema covers all downstream concepts ...`（实体 `AuditLog`）。它只编译、不运行 retention，行为不受影响。
- 普查中，在事件折叠实体上实际执行 retention 的只有本步新增的测试。因此没有派发后自动清理、行数因 D-03 变化的既有测试。三处派发后清理入口（`controller.mbt:3986`、`4504`，`business_transaction.mbt:1974`）都直接调用 `maintain_entity_retention`，没有各自的派生过滤。`controller.mbt:3986` 另受计划字段 `run_retention_hook` 约束，该字段在 `src/core/compiler_passes.mbt:1358-1377` 只按交互种类与持久化方式求值，不按实体或派生分类过滤。
- 插桩代码已还原：`git diff 7ac7a79..HEAD` 中没有 `EFR-CENSUS`。

**R-01**

`derived owner uniqueness: an entity cannot be both event-folded and state-derived` 覆盖三种组合，修复前后均通过，均报 `DuplicateDerivedOwner(target="entity:View")`：

- 两个外部绑定；
- 内联事件折叠声明 + 外部 `KeyedProjection`；
- filtered 实体 + 事件折叠绑定。

**R-08**（本步只覆盖可达性与 retention）

- 成员普查（`evidence/cycle-1/census-event-based-specs-on-record-targets.txt`）：
  - 在 `Entity` / `Relation` 目标上能编译通过的事件规格有事件轨 `Transform`、事件型 `Custom`、整记录 `StateMachine`。
  - `RecordStateMachine` 与 `ScopedSequence` 被编译拒绝。
  - 整记录 `StateMachine` 不在 R-08 原列的成员内，本步一并覆盖了它的 retention。
- 带 `async_config` 的事件轨 `Transform`，执行事实：
  - runtime / computations / async_computations 的非测试代码不读取 `async_config`。只用内置注册表时，绑定由内置 `Transform` 句柄在派发事务内同步折叠，retention 与事实对照一致。
  - 以绑定 id 注册 `AsyncComputationDef` 并 `attach` 后，执行的是引擎句柄：派发后只有 worker 结果被应用时才出现行，内置句柄的行没有出现。清理时刻，事件折叠行与事实对照一致。
- 在途异步任务在清理之后返回，测试记录的事实：
  - `Mutations` 形态追加该行，剩余 `["fresh","late"]`；
  - `EntityRecords` 形态以回调返回的行整体替换目标，剩余 `["fresh","late","old"]`。被清理的 `old` 之所以重现，是因为测试中的回调在返回值里带上了它；替换后的内容完全由回调返回值决定，框架本身不会恢复被清理的行。
  - 按 R-08 的分支，这属于回调的新写入，只记录事实。本步未提请复评。这一事实是否使声明「实质无法兑现」，交验收者判断。
- 带 `async_config` 的成员只测了事件轨 `Transform`，没有另测事件型 `Custom` + `async_config`。依据如下：
  - 内置注册表按规格种类建句柄，不读 `async_config`（`src/computations/computations.mbt:97-117`；`async_config` 在 runtime、computations、async_computations 的非测试代码中没有读取点），所以 `Custom` + `async_config` 由同步的 `CustomHandle` 执行。同步 `Custom` 已由 `event_folded_retention_test.mbt` 覆盖。
  - 引擎句柄按绑定 id 注册，取代内置句柄，与规格种类无关。
- 擦除部分随第 2 步。

**其它说明**

- `Forever`：状态派生视图上的 `Forever` 同样被拒。依据是 `validate_entity_retention` 对 filtered / merged 拒绝任何 `Some(_)`，本步与之一致；测试 `derived view retention: Forever on a state-derived entity is rejected ...` 固定了这一点。
- `src/runtime` 的红证明只在新增 `event_folded_classification_test.mbt` 之前有效。该文件引用新符号，在最终树上对 `src/runtime` 重跑 `escape-proof.sh 7ac7a79` 得到 `red [compile-failure]`（`evidence/cycle-1/rerun-runtime-pre-fix-after-classification-test.txt`）。指定的红证明（第 2、3 项）在 `src` 与 `src/core`，这两个包在最终树上可以重跑（`red-src-all-final-tree-*.txt`、`red-core-final-tree-native.txt`）。

**验证命令与退出码**（输出在 `docs/axiom-honoured-declarations/evidence/cycle-1/`）

- 修复前 `7ac7a79` 上的红证明，均为 `ESCAPE-PROOF: red [test-failure]`：
  - `bash scripts/escape-proof.sh --target {native,js} src 7ac7a79 'event-folded*'`，最终树，18/18 失败，`red-src-all-final-tree-{native,js}.txt`。
  - `bash scripts/escape-proof.sh --target {native,js,wasm-gc} src/core 7ac7a79 'derived view retention*'`：4 个失败，2 个对照通过，`red-core-reject-*.txt`。
  - `bash scripts/escape-proof.sh --target {native,js} src/runtime 7ac7a79 'External ComputationBinding Invariant B*'`：`red-runtime-invariant-b-*.txt`。**这两份输出取于 `event_folded_classification_test.mbt` 加入之前，在最终树上不可复跑**：最终树上重跑得到 `red [compile-failure]`（`rerun-runtime-pre-fix-after-classification-test.txt`）。
- 修复提交 `3167c06` 上的绿证明，均为 `ESCAPE-PROOF: green`：
  - `src` 的 native / js；
  - `src/core` 的 native / js / wasm-gc；
  - `src/runtime` 的 Invariant B（native）。
  - 输出在 `green-*.txt`。
- `bash scripts/ci.sh` 在 `5a0c3be` 上退出 0，墙钟 136 秒：wasm-gc 81/81、native 676/676、js 675/675（`ci-5a0c3be.txt`）。在 `3167c06` 上同样退出 0（`ci-3167c06.txt`）。
- 快照比对 `bash docs/axiom-honoured-declarations/evidence/d1/logs/snapcmp.sh docs/axiom-honoured-declarations/evidence/d0/baseline-ci-7a476fd.log docs/axiom-honoured-declarations/evidence/cycle-1/ci-5a0c3be.txt` 退出 0，sqlite 与 postgres 均 identical（`snapcmp-5a0c3be.txt`）。
- `moon info && moon fmt` 之后 `git status` 干净；`moon check --deny-warn` 在 native 与 js 上均通过。

- 文档：检索 `docs/architecture/`、`docs/agent-project-profile.md`、`README.mbt.md` 中与 retention 相关的段落，没有把「派生实体豁免 retention」写成不变量的表述，无需留给文档清理步。

**进度量**：`open-reqs` 的本步实测值由验收者判定。工作者侧，本步交付的是 REQ-04 的全部与 REQ-01 的 retention 部分；REQ-01（擦除调用点）、REQ-02、REQ-03 随第 2 步。

**实际投入**：工作者一次会话。按提交时间，从派发提交 11:31 到最后一个代码提交 11:51，加上文档约 10 分钟。

**下一步**：M-01 第 2 步（擦除，REQ-02 / REQ-03，契约 1 的 B 类归类，R-02 退休，R-08 的擦除部分）。

**向主 agent 提过的问题**：无。
