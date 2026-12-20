# 事件折叠实体上的 `Entity.retention` 静默失效；状态派生视图上的同一声明编译通过

```escaped-defect
issue: #23
tier: full
mechanism: compile-validation
module: core, runtime
lanes: compile, contract, pg, facade-e2e
status: closed
fix-commit: 3167c06
```

## Escaped defect

- 症状：
  - 实体是某个 `Entity` 目标 `ComputationBinding` 的目标，且绑定规格 `is_event_based()`（事件轨 `Transform`、事件型 `Custom`、整实体 `StateMachine`）。在这样的实体上声明 `Entity.retention`（`Ttl` / `Cap`），`Controller::maintain_entity_retention` 返回 `removed: 0`，过期行全部留存。同一 schema 中结构相同的事实实体被正常清理。这类实体的行由事件折叠而来，源事件过期或被擦除后无法重建，所以静默不清理就是数据留存违约。
  - 实体若由状态派生绑定（`KeyedProjection`、数据轨 `Transform` 等）派生，`Schema::compile` 接受其上的 `Entity.retention`，运行时静默跳过。这条声明无法兑现：视图的行由源决定，单独清理会被下一次重算推翻。
- 证据：
  - `src/event_folded_retention_test.mbt` 在修复前断言失败。`Ttl` 下事件折叠实体剩 `["fresh", "old-1", "old-2"]`，期望 `["fresh"]`；`Cap` 下剩 3 行，期望 1 行。事实对照 `FactDoc` 均已清理。
  - `src/core/derived_view_retention_compile_test.mbt` 在修复前得到 `the schema compiled`，期望 `InvalidRetention`。
- 层：core。分类根因在 `Schema` 的派生判定，症状落在 runtime 的 retention 跳过点和 core 的编译期校验。
- 根因（机制，而不是看得见的失败）：`Schema::is_derived_entity` 的缓存（`compute_derived_entities_cache`）把所有 `BindingTarget::Entity` 目标归为一类，不看绑定规格；`maintain_entity_retention` 据此跳过全部派生实体。编译期 `validate_entity_retention` 只拒绝 filtered / merged，不知道绑定派生的视图。两类目标的差别是行能否由现存状态重建，这由规格决定，`ComputationSpec::is_event_based` 已经给出。可是没有任何位置按规格区分它们。
- 最近的现有测试（路径；没有则写「无」和应负责的 lane）：
  - `src/runtime/v2_properties_and_routing_test.mbt` 的 `External ComputationBinding Invariant B: ...`。它把 `KeyedProjection` 派生实体上的跳过固定为不变量，断言 `removed == 0`。
  - 其余 retention 测试只覆盖事实实体：`v2_hierarchy_retention_audit_test.mbt`、`async_hook_test.mbt`、`src/pg_retention_and_atomic_test.mbt`、`src/mesh_reference_archetype_test.mbt`。
  - 应负责的 lane：facade-e2e（需要 `computations` 的事件折叠句柄）与 compile。
- 逃逸证明（escape-proof 命令与结果）：上述最近测试在修复前提交 `7ac7a79` 上原样运行，全部 green（`docs/axiom-honoured-declarations/evidence/cycle-1/escape-nearest-tests-pre-fix.txt`）。对整个 native 套件插桩普查：修复前，没有任何既有测试在事件折叠实体上执行过 retention。唯一在事件折叠实体上声明 retention 的既有 schema 是 `src/core/core_test.mbt` 中只编译、不运行的夹具（同目录 `r03-census-event-folded-retention.txt`）。
- 逃逸类别与子类：B2 缺实例。
- 类别依据：retention 的测试机制正常。缺的是派生实体这一族中按规格区分的成员：事件折叠成员没有被执行过，状态派生成员只有一例，而那一例把跳过当作不变量。
- 要补的覆盖（层、推导方法、目标文件）：
  - compile 层：`src/core/derived_view_retention_compile_test.mbt`，native / js / wasm-gc。覆盖状态派生视图上的 `Ttl`、`Cap`、`Forever` 与内联声明被拒，错误信息点名绑定 id；事件折叠实体保留声明；同一实体不能同时被事件折叠绑定与状态派生拥有者拥有。
  - facade-e2e + pg：`src/event_folded_retention_test.mbt`，SQLite / PostgreSQL × native / js。覆盖事件轨 `Transform`、事件型 `Custom`、整实体 `StateMachine` 三个成员 × `Ttl` / `Cap`，每例带事实对照。
  - 同一 lane：`src/event_folded_async_retention_test.mbt`。覆盖带 `async_config` 的成员：只用内置注册表时同步折叠；`AsyncComputationEngine` 接管时，清理时刻与事实对照一致，并记录在途异步返回在清理之后写入的事实。
  - runtime 单一判定：`src/runtime/event_folded_classification_test.mbt`。
- 类别普查（修复后；A / B）。人口取自 `ComputationSpec` 中 `is_event_based()` 为真的变体与整记录目标的组合，用临时编译探针执行，输出见 `evidence/cycle-1/census-event-based-specs-on-record-targets.txt`：

  | 规格 | `Entity` 目标 | `Relation` 目标 | retention 覆盖 |
  |---|---|---|---|
  | `Transform(EventTrack)` | 编译通过，事件折叠 | 编译通过，事件折叠 | covered（实体；同步与 `async_config` 两种） |
  | `Custom`（仅 `event_deps`） | 编译通过，事件折叠 | 编译通过，事件折叠 | covered（实体） |
  | `StateMachine` | 编译通过，事件折叠 | 编译通过，事件折叠 | covered（实体） |
  | `RecordStateMachine` | 编译拒绝（须以属性为目标） | 编译拒绝 | 不适用 |
  | `ScopedSequence` | 编译拒绝 | 编译拒绝 | 不适用 |
  | 非事件规格（`KeyedProjection`、数据轨 `Transform`、数据型 `Custom` 等） | 状态派生视图：声明 retention 编译期拒绝 | 状态派生视图 | covered（`KeyedProjection`、数据轨 `Transform`、内联） |

  `Entity.retention` 只能声明在实体上，关系没有 retention，所以关系一列只给出分类。

  没有扩展已有的禁忌矩阵（`src/declaration_taboo_fuzz_test.mbt`）。本任务的允许变更清单只放行断言了错误行为的既有测试（REQ-10），该文件不在清单内，所以新规则的覆盖放在新增测试文件中。对全套插桩确认，禁忌矩阵与其它随机 schema 生成器没有在状态派生视图上声明 retention：拒绝点只被新测试与改写后的 Invariant B 触发（`docs/axiom-honoured-declarations/evidence/cycle-1/r03-census-state-derived-view-rejections.txt`）。

- red-first 证明（修复后；命令与结果）：
  - `bash scripts/escape-proof.sh --target native src 7ac7a79 'event-folded*'`：`ESCAPE-PROOF: red [test-failure]`，18 个全部失败在目标断言上。`--target js` 结果相同。
  - `bash scripts/escape-proof.sh --target {native,js,wasm-gc} src/core 7ac7a79 'derived view retention*'`：`ESCAPE-PROOF: red [test-failure]`，4 个拒绝测试失败，2 个对照测试通过。
  - 在修复提交 `3167c06` 上，`src`、`src/core` 三个 target 均为 `ESCAPE-PROOF: green`。
  - 输出在 `docs/axiom-honoured-declarations/evidence/cycle-1/`：`red-*.txt`、`green-*.txt`。
- 最小 schema 复现（下游报告时必填）：不适用。本缺陷由本仓库的最小 schema 探针发现。
- 依赖缺陷（仅 C2）：不适用。

## 修复

- core：新增 `Schema::is_event_folded_entity` / `Schema::is_event_folded_relation`，编译时由 `computation_bindings` 一次算出（内联声明已脱糖为绑定）。`Schema::is_derived_entity` / `is_derived_relation` 不变。
- core：新增 `validate_state_derived_view_retention`，在唯一拥有者校验之后运行。若某实体由非事件规格的 `Entity` 绑定派生且声明了 `Entity.retention`，报 `SchemaError::InvalidRetention`，detail 点名该绑定 id。`Forever` 同样被拒，与 filtered / merged 的既有规则一致。
- runtime：`maintain_entity_retention` 只跳过「派生且不是事件折叠」的实体。
