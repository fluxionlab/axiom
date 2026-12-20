# 验收记录

第 1 圈验收者（M-01 第 1 步）覆盖写入。核验对象：`axiom-honoured-declarations` 最后一个提交 `1d73f2b`（最后一个代码提交 `5a0c3be`）的干净克隆。结论：**接受**。M-01 保持 `开放`（第 2 步未做）。

## 未闭合缺陷

无。本圈没有发现实现缺陷，也没有阻塞的验证缺口。

本步交付的结果逐项独立核验，全部成立（证据在 `evidence/cycle-1/acceptance/`）：

1. **单一判定**：`Schema::is_event_folded_entity` / `is_event_folded_relation` 由 `compute_event_folded_target_sets` 在编译时从 `computation_bindings` 算出（内联声明在 `Schema::compile` 中先脱糖为绑定，`compile.mbt:3693` 起）。`Schema::new` 委托给 `Schema::compile`，没有绕开它的入口。`is_derived_entity` / `is_derived_relation` 的缓存代码未改。
2. **retention 生效**：`retention.mbt:469` 只跳过「派生且不是事件折叠」的实体。三处派发后清理入口（`controller.mbt:3989`、`4507`，`business_transaction.mbt:1976`）都经 `maintain_entity_retention`，没有各自的派生过滤。事件轨 `Transform` 的 `compute_full` 对事件轨直接 `Skip`（`src/computations/transform.mbt:988-998`），被清理的行不会被重算恢复。
3. **编译期拒绝**：`validate_state_derived_view_retention` 在唯一拥有者校验（`compile.mbt:3904`）之后运行（`compile.mbt:3947`）。报 `InvalidRetention`，detail 点名绑定 id。`Forever` 同样被拒，与 filtered / merged 的既有规则一致。
4. **红证明（验收者独立重跑，修复前提交 `7ac7a79`）**：
   - `src`，`'event-folded*'`：native、js 各 18/18 失败，均为 `red [test-failure]`。失败行是被测实体 `Doc` 的断言：`event_folded_retention_test.mbt:270`、`298`，`event_folded_async_retention_test.mbt:195`、`425`。同一测试中事实对照的断言（`:268`、`:296`）在修复前已通过。
   - `src/core`，`'derived view retention*'`：native、js、wasm-gc 各 4 失败 2 通过，均为 `red [test-failure]`。失败行是 `:117` 的 `the schema compiled`。
   - `src/runtime`，Invariant B：native、js 均为 `red [test-failure]`，1/1 失败。**这两次运行须先把 `event_folded_classification_test.mbt` 临时移出包目录**：该文件引用新符号，留在包内时整包在 `7ac7a79` 上编译失败。移出后得到上述结果，再放回原处。
5. **绿与门禁**：干净克隆上 `bash scripts/ci.sh` 退出 0，墙钟 147 秒；wasm-gc 81/81、native 676/676、js 675/675（基线 74/650/649，各增 7/26/26，与新增测试数一致）。CI 之后 `git status` 干净，`moon info` 无漂移。
6. **快照比对**：`snapcmp.sh` 退出 0，sqlite 与 postgres 两行均 identical（`snapcmp-1d73f2b.txt`）。
7. **`.mbti`**：只有 `src/core` 新增两行公开函数，即 `is_event_folded_entity` / `is_event_folded_relation`。其它包无变化，native 与 js 无分叉（`ci.sh` 第 2 道）。
8. **R-01**：三种混合组合都报 `DuplicateDerivedOwner(target="entity:View")`。读码确认：merged 实体与 filtered 实体走同一 `owner_map` 分支（`compile.mbt:2340-2346`）。R-01 退休。
9. **R-03（验收者独立插桩普查）**：
   - native 全套运行中，拒绝恰好触发 5 次：4 个新 core 测试，加改写后的 Invariant B。
   - 事件折叠实体上实际执行 retention 18 次，全部来自本步新增的测试（`census-native-summary.txt`）。
   - 默认种子池之外的结构核对：对全部测试文件检索 `retention=`（不截断）。其中带种子的 schema 生成器只有两处，都只把 retention 挂在事实实体上：
     - `compiler_passes_test.mbt:1546`、`1642`：挂在 `Item_<tag>` 上。该生成器唯一的 `Entity` 绑定目标是 `Mirror_<tag>`（`:1713`、`:1973`），它没有 retention。
     - `declaration_taboo_fuzz_test.mbt:1729-1775`：挂在 `Tb<tag>RetCap` / `Tb<tag>RetTtl` 上，两者都不带计算。
   - 因此任何种子都产生不了状态派生视图上的 retention。其余命中都是确定性 schema，已被上面的全套普查覆盖。
   - 结论与工作者普查一致。R-03 退休。
10. **事件折叠成员的边界**：
    - `RecordStateMachine` 在 `Entity` / `Relation` 目标上被拒，见 `compile.mbt:1086-1093`。
    - `ScopedSequence` 在这两种目标上也被拒：
      - 空 scope 由 `schema.mbt:2493` 拒绝；
      - 非空 scope 由验收者用 `ScalarScope` 与 `RefScope` 各探针一次，均报 `CyclicDependency`（`acceptor-probes.txt` §2）；
      - 验收者读码的解释是：scope 路径按目标记录本身解析（`compile.mbt:3167-3178`），而整记录绑定拥有该目标，于是形成自环。这一解释只对探针过的两种 scope 形状做了验证，不作为全称结论。
    - 工作者的普查文件同时记录了两种情形：空 scope 报「requires a non-empty scope」，非空 scope 报「REJECTED other」。验收者探针确认后者就是 `CyclicDependency`，两者结果一致。台账普查表写这两项「编译拒绝」，结论成立。
11. **R-08 中 retention 的部分**：
    - 事件型 `Custom` 与带 `async_config` 的事件轨 `Transform` 可达；清理执行时，它们与事实对照一致（SQLite 与 PostgreSQL，native 与 js）。
    - 验收者补做了一项探针（`acceptor-probes.txt` §3）：在途异步任务在清理之后返回，`Mutations` 与 `EntityRecords` 两种形态写回的过期行，都会被下一次 `maintain_entity_retention` 像事实行一样清掉。所以该声明在每次清理时都被兑现，不属于 R-08 分支中「实质无法兑现」的情形，**不提请复评**。
    - `Custom` + `async_config` 没有单独的 retention 测试。理由成立：`async_config` 在 runtime、computations、async_computations 的非测试代码中没有读取点（验收者 `rg` 复核）；内置注册表按规格种类建句柄，`computations.mbt:111-115`；引擎句柄按绑定 id 取代内置句柄。第 2 步的擦除覆盖须包含引擎接管的成员（见下文）。
12. **允许变更清单（REQ-10）**：
    - `git diff 7a476fd..HEAD` 中，被修改的既有测试文件只有 `src/runtime/v2_properties_and_routing_test.mbt`，修改只在 Invariant B 一个测试内。
    - 验收者核对后，**工作者提出的候选生效**。生效的内容包括：改名；`async test` 改为同步 `test`；删除原运行时半段（schema 不再编译，该半段无法执行）。新断言是 `InvalidRetention(entity="DerivedLog")`，detail 含 `entity:DerivedLog`。
    - 设计第 2 节清单中，该行的测试名按新名称理解。
13. **台账**：`docs/escaped-defects/2026-12-20-event-folded-entity-retention.md`。元数据都在 README 封闭词表内：tier `full`；mechanism `compile-validation`；module `core, runtime`；lanes `compile, contract, pg, facade-e2e`；`fix-commit` 为 `3167c06`，可解析。卡片字段齐全。逃逸类别 B2 的依据成立。
14. **术语**：增量中唯一命中下游词汇的，是台账引用的既有仓库文件路径 `src/mesh_reference_archetype_test.mbt`。Task REQ-08 本身点名了该文件。裁定：引用仓库内既有文件路径不属于「新增的下游业务词汇」，不阻塞。M-03 做术语卫生的 B 类核对时，沿用这一口径。

供后续独立评审参考的记录（不阻塞，不构成完成条件）：

- 同时带 `event_deps` 与 `data_deps` 的 `Custom` 不满足 `is_event_based()`，被归为状态派生视图。这与 Task 的字面口径（「规格为 `is_event_based()`」）一致，对 retention 是安全的（编译期拒绝）。对擦除，它的行会继续被跳过。本圈未检索当前树中是否有这样的实体目标。
- `validate_state_derived_view_retention`（`src/core/schema.mbt:1836`）没有读取 D-01 的判定集合，而是按绑定再求一次 `!b.spec.is_event_based()`。它需要绑定 id 来写报错，且 R-01 保证每个目标只有一个拥有者，所以两者等价。它属于 REQ-01「单一权威判定」的读取人口，第 2 步的 B 类归类须把它列入，并写明归类依据。

## 根因与范围

- 本步修复的缺陷：事件折叠实体上的 `Entity.retention` 静默失效，状态派生视图上的同一声明编译通过。
- 根因（机制·模块，取项目台账词表）：`compile-validation` · `core`（症状在 `runtime`）。`is_derived_entity` 的缓存不区分绑定规格，retention 跳过点与编译期校验都按这一种分类工作。
- 逃逸证明：最近的既有测试在 `7ac7a79` 上为 green（工作者 `escape-nearest-tests-pre-fix.txt`）。其中 Invariant B 把错误行为固定成了不变量。逃逸类别为 B2（缺实例），验收者同意。
- 同类核查范围：
  - 已完成：
    - `ComputationSpec` 中 `is_event_based()` 为真的全部变体，在 `Entity` / `Relation` 目标上能否编译；
    - 全套测试中状态派生视图上的 retention 声明，含带种子的生成器；
    - retention 的全部运行入口。
  - 未完成，属第 2 步：擦除路径上同一分类的读取点，即 `compliance.mbt:1342`、`1378`，`protocol.mbt:1635`、`1639`、`1785`、`1793`、`1675`；迁移清单 `manifest.mbt:3211`、`3270`。
- 复现判断：本圈无复发。
- 阻塞判断：无阻塞缺陷。

## 下一步要达成的结果

**M-01 第 2 步**，依据：设计 D-01、D-02，R-02、R-08（擦除部分）、R-06、R-09，契约 1 的 A 类与 B 类，REQ-01、REQ-02、REQ-03。本步结束时，若契约 1 全部命令通过，M-01 标 `待审`。

要成立的不变量与判定标准：

1. **擦除的人口**：`Entity` / `Relation` 目标上能编译通过、且 `is_event_based()` 为真的全部规格，即事件轨 `Transform`、仅事件依赖的 `Custom`、整记录 `StateMachine`，实体与关系两面都算；另加 `AsyncComputationEngine` 接管的绑定。人口不限于 R-08 原列的两类。
2. **擦除的结果**：对上述每个成员，`Controller::erase_subject` 的 `Erase` 与 `Pseudonymize` 的可观察结果，与同一 schema 中结构相同的事实实体 / 事实关系逐项一致。逐项指：行是否删除、列是否被替换、产生哪些变更事件、是否传播到下游计算与 Outbox。状态派生视图的现有擦除行为不变，须有测试固定。
3. **REQ-03**：复现或证伪 `Interaction.event_entity_name` 指向的自定义事件实体中，主体行在擦除后是否留存。复现则按 `_InteractionEvent_` 行处理；证伪则在台账记 `refuted` 并附执行输出。R-02 退休。
4. **R-08 的擦除部分**：擦除在执行时刻，对异步成员（内置注册表、引擎接管）的行与对同步成员一致。满足后，R-08 完全退休。
5. **契约 1 的 B 类**：
   - 人口：`src/**` 非测试代码中 `is_derived_entity(` / `is_derived_relation(` 的全部调用点，加 `derived_entities()` / `derived_relations()` 的读取点，加 `src/core` 中按绑定规格自行判定事件折叠的位置（至少 `validate_state_derived_view_retention`）。
   - 判定：人口由一次性 `rg` 输出给出；逐点归类为「语义取决于可重建性」或「不取决于」，并写明依据。判为「取决于」的，全部读取 D-01 的判定。未归类的判未知并失败。验收者独立重做归类。
6. **红证明（REQ-09）**：擦除修复各有一个红测试，修复前提交上 `escape-proof.sh` 输出 `red [test-failure]`。红证明须能在本步最终树上按工作者提案写出的命令原样重跑；修复前提交可取本步修复之前的任一提交，例如 `1d73f2b` 之后的提交，那里已有 `is_event_folded_*`。修复后绿，SQLite 与 PostgreSQL、native 与 js 上通过。台账一条。
7. **REQ-10**：被修改的既有测试，全部以候选形式列入提案（测试名、原断言、新断言、REQ）。
8. **快照比对**退出 0。新写的文本证据用 `.txt`。

完成条件：上述 1–8 成立；检查点提交；本文件末尾的「工作者提案」段。契约 1 全部命令通过且自查通过时，M-01 标 `待审`。

下一圈的预期（可二元判定，供第 2 圈验收者核对）：

- (a) 擦除的红测试在修复前提交上输出 `red [test-failure]`，失败落在事件折叠成员的断言上，事实对照在修复前已通过；修复后在 `bash scripts/ci.sh` 中通过。
- (b) 契约 1 的 B 类人口（不少于设计实测的 19 处，加上本步新增的读取点）逐点有归类。判为「取决于可重建性」的点，全部读取 `is_event_folded_*`。
- (c) REQ-03 以复现并修复或 `refuted` 二者之一闭合，台账或测试中有执行输出。

预计投入：工作者一次会话约 60 分钟（擦除比 retention 多一个关系面和变更事件、Outbox 的逐项对照；第 1 步实测约 30–35 分钟）。验收一圈约 40 分钟：含完整 CI 约 150 秒，19 处以上调用点的独立归类阅读，以及 M-01 `待审` 时的全部命令。

## 门禁

- 当前应红（修复前）：第 2 步的擦除红测试。
- 完成应绿：上述红测试；`moon test --target wasm-gc src/core`；`bash scripts/ci.sh` 退出 0；快照比对退出 0。
- 不得退化：
  - 本圈实测的 wasm-gc 81/81、native 676/676、js 675/675 全部通过；
  - 已生效的允许变更清单之外，既有测试一行不改；
  - 本步新增的 retention 测试与 core 拒绝测试。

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
