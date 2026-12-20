# `erase_subject` 跳过事件折叠出的实体与关系上的 `@pii`

```escaped-defect
issue: #23
tier: full
mechanism: admission-policy
module: runtime
lanes: contract, pg, facade-e2e
status: closed
fix-commit: 97ebe47
```

## Escaped defect

- 症状：实体或关系是某个 `Entity` / `Relation` 目标 `ComputationBinding` 的目标，且绑定规格 `is_event_based()`（事件轨 `Transform`、仅事件依赖的 `Custom`、整记录 `StateMachine`，含带 `async_config` 的变体与 `AsyncComputationEngine` 接管的绑定）。其上声明的 `@pii` 列在 `Controller::erase_subject` 的 `Erase` 与 `Pseudonymize` 下都被静默跳过：行不删除、列不替换、不产生变更事件、下游计算不更新，`SubjectErasureReport.records` 中没有它。源 `_InteractionEvent_` 行在同一次擦除中被删除，于是这些行成为该主体数据唯一留存的副本。同一 schema 中结构相同的事实实体 / 事实关系被正确处理。
- 证据：`src/event_folded_erase_test.mbt` 在修复前断言失败，失败落在事件折叠一侧与事实对照的逐项比较上（事实对照的断言在它之前，已通过）。以事件轨 `Transform`、`Erase` 为例：事实对照为 `rows: ["u2|…"]`、`report: rows=1`、`events: ["Delete …"]`、`count: 1`；事件折叠实体为 `rows: ["u1|…|u1@example.test", "u2|…"]`、`report: absent`、`events: []`、`count: 2`。关系与 `Pseudonymize` 同样不一致（`docs/axiom-honoured-declarations/evidence/cycle-2/red-erase-native.txt`）。
- 层：runtime。分类的单一权威（`Schema::is_event_folded_entity` / `is_event_folded_relation`）已在 core 提供（见 `2026-12-20-event-folded-entity-retention.md`），本缺陷是擦除的跳过点没有读取它。
- 根因（机制，而不是看得见的失败）：`erase_subject_in_tx` 构建 PII 桶时，对 `DerivedFieldGuard::is_derived_entity` / `is_derived_relation` 为真的记录一律 `continue`。守卫集合来自 `Schema::derived_entities()` / `derived_relations()`，它把所有整记录绑定的目标归为一类，不区分「由事件折叠、不能由现存状态重建」与「由其它实体的现存状态派生的视图」。前者是权威状态，必须像事实一样擦除；只有后者应跳过，它跟随被擦除的源重算。
- 最近的现有测试（路径；没有则写「无」和应负责的 lane）：
  - `src/runtime/v2_compliance_secret_pii_test.mbt` 的 `Controller::erase_subject Erase/Pseudonymize, FK order, downstream cascade, …`；
  - `src/runtime/v21_erase_subject_compliance_test.mbt`（多主体分桶、RSM / ExternalProcess / ScheduledTrigger 拥有的列、ExternalBlobRef）；
  - `src/v21_erase_subject_rsm_ep_test.mbt`；
  - `src/async_computations/outbox_test.mbt` 中的擦除部分。
  - 它们只在事实实体 / 事实关系与属性级拥有的列上擦除，没有一个 schema 在整记录事件折叠目标上声明 `@pii`。应负责的 lane：facade-e2e（需要 `computations` 的事件折叠句柄）+ pg。
- 逃逸证明（escape-proof 命令与结果）：上述最近测试在修复前提交 `f771a49` 上原样运行均为 green（`docs/axiom-honoured-declarations/evidence/cycle-2/escape-nearest-tests-pre-fix.txt`）。修复后在新增的非跳过分支临时插桩、跑 native 全套：只有本次新增的测试进入该分支（`req10-census-erase.txt`）。即修复前没有任何既有测试在事件折叠目标上执行过擦除。
- 逃逸类别与子类：B2 缺实例。
- 类别依据：擦除的测试机制正常（事实对照逐项断言值、双方言）。缺的是「派生记录」族中按规格区分的成员：事件折叠的实体与关系没有被擦除过。
- 要补的覆盖（层、推导方法、目标文件）：facade-e2e + pg，`src/event_folded_erase_test.mbt`。成员从 `ComputationSpec` 中在整记录目标上能编译、且 `is_event_based()` 为真的变体派生（普查见第 1 步 `evidence/cycle-1/census-event-based-specs-on-record-targets.txt`），另加 `async_config` 与引擎接管两种执行方式；每个成员 × {实体, 关系} × {`Erase`, `Pseudonymize`} × {SQLite, PostgreSQL}，与同 schema 中结构相同的事实对照逐项比较：剩余行与列值、`report.records` 条目、擦除提交的变更事件（`RuntimeHook::after_commit` 捕获）、下游全局 `Count`、带旧记录的 `OutboxSpec` 条目。状态派生视图（数据轨 `Transform` 的实体与关系）另有测试固定其现有行为：不被直接擦除，跟随源重算。
- 类别普查（修复后；B）：

  | 成员 | 实体 | 关系 | 覆盖 |
  |---|---|---|---|
  | 事件轨 `Transform` | 事件折叠 | 事件折叠 | covered（两种模式 × 两方言） |
  | 仅事件依赖的 `Custom` | 事件折叠 | 事件折叠 | covered |
  | 整记录 `StateMachine` | 事件折叠 | 事件折叠 | covered |
  | 事件轨 `Transform` + `async_config`（内置注册表，同步折叠） | 事件折叠 | 事件折叠 | covered |
  | 同上，由 `AsyncComputationEngine` 接管（行由 worker 结果写入） | 事件折叠 | — | covered（实体）。引擎定义按绑定 id 取代内置句柄，与规格种类、目标种类无关；关系目标的写入同样经 `ComputationContext`，擦除路径只看记录名与分类，不看写入者 |
  | `RecordStateMachine`、`ScopedSequence` | 编译拒绝 | 编译拒绝 | 不适用 |
  | 非事件规格（数据轨 `Transform`、`KeyedProjection` 等）| 状态派生视图 | 状态派生视图 | covered（数据轨 `Transform` 实体与关系：不直接擦除、跟随源） |

  读取同一分类的全部调用点归类见 `docs/axiom-honoured-declarations/evidence/cycle-2/b-classification.txt`：取决于可重建性的 4 处（retention、擦除的实体与关系、编译期 retention 拒绝）全部读取 `Schema::is_event_folded_*`；写守卫的单一写者检查不取决于可重建性，保持不变。

- red-first 证明（修复后；命令与结果）：
  - `bash scripts/escape-proof.sh --target native src f771a49 'event-folded erase*'`：`ESCAPE-PROOF: red [test-failure]`，10/10 失败，均在 `event_folded_erase_test.mbt` 的逐项比较断言上；`--target js` 相同（`red-erase-{native,js}.txt`）。
  - 同一命令对 `'state-derived view erase*'` 在 `f771a49` 上为 green：状态派生视图的行为没有被改变。
  - 在修复后的树上 `src` 的 native 与 js 均为 `ESCAPE-PROOF: green`（`green-erase-*.txt`）。
- 最小 schema 复现（下游报告时必填）：不适用。本缺陷由本仓库的最小 schema 探针发现（`docs/axiom-honoured-declarations/evidence/d0/probe/` 的 H2）。
- 依赖缺陷（仅 C2）：不适用。

## 修复

- runtime：`erase_subject_in_tx` 的实体桶与关系桶只跳过 filtered / merged 与「派生且不是事件折叠」的记录，判定读取 `Schema::is_derived_*` 与 `Schema::is_event_folded_*`（不再读 `DerivedFieldGuard`）。事件折叠的实体与关系走事实擦除路径：`Erase` 删除行 / 链接，`Pseudonymize` 替换 `@pii` 列，变更事件在同一事务内传播到下游计算与 Outbox。
- `DerivedFieldGuard` 未改：它执行单一写者约束，事件折叠目标的行仍只能由其绑定写入。
