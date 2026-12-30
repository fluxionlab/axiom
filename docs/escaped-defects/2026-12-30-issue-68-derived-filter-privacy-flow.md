# Graph-1 `propagate_derived_privacy_flow` 遗漏派生定义中的机密过滤/键/排序列导致公开宿主 `_version` 与 KP 行存在性泄漏

```escaped-defect
issue: #68
tier: full
mechanism: admission-policy
module: plan
lanes: compile
status: closed
fix-commit: a4ad560d2000e843562ac6f036749dbddf13f68d
```

## Escaped defect
- 症状：当派生列（`GroupAggregate` / `KeyedProjection` / `Extremum` / `Lookup` 或多跳派生链）自身包含机密 `filter`、机密 `group_by_fks` / `key_cols`、机密 `order_col`、机密 `pointer_fk` 或跨列条件表达式时，若派生列本身声明为 `Secret`（或 `shows_cols` 隐藏）从而通过 Graph-1 O1 校验，交互以公开 `pc = Public` 与 `rhs = Public` 更新公开源列时，`propagate_derived_privacy_flow` 仅沿扁平 `closure_map` 传播 `eff_lbl = Public`，漏检公开宿主的 `_version`、`OutcomeSpec::UpdatedVersion` / `Projected`、`Outbox` 以及 `KeyedProjection` 行存在性，导致运行时 1-bit 机密侧信道泄漏。
- 证据（测试输出 / SQL 与参数 / 数据库行 / plan / 错误值）：
  - `src/plan/issue_67_68_privacy_test.mbt` 在 `59d3dc40` 上失败：`issue #68 (1): GroupAggregate with Secret filter must reject on public Parent._version`（`@plan.compile_modules` 未报错直接返回 `Ok`）。
- 层：`plan`（`src/plan/privacy_flow.mbt` 的 `propagate_derived_privacy_flow`）。
- 根因（机制，而不是看得见的失败）：`propagate_derived_privacy_flow` 在沿 Graph-1 传播写标签时，一方面未将每步 `DerivedDef` 自身决定「是否更新宿主 / 更新哪一行 / 是否创建 KP 行」的控制流机密标签（`filter`、`group_by_fks`、`key_cols`、`order_col`、`pointer_fk` 及同表达式内其他机密列）并入传播标签，另一方面沿扁平 `closure_map` 一次广播原始 `eff_lbl`，未按直接依赖边做单调固定点传递，导致多层派生链 A → B → C 丢失中间层派生引入的机密控制流标签。
- 最近的现有测试：`src/plan/phase4_s21_r3_c01_c02_c03_c05_test.mbt`（`R3-C-02` 仅测试了写动作本身处于机密分支 `eff_lbl > bottom` 时的 Graph-1 传播，未测试 `eff_lbl == bottom` 但派生定义本身含机密过滤/键/排序列的情形）。
- 逃逸证明（escape-proof 命令与结果）：
  - `bash scripts/escape-proof.sh plan 59d3dc40 'phase4_r3_c02*'` → `ESCAPE-PROOF: green`（现有测试仅覆盖非 bottom 的上游写标签，看不见 `eff_lbl = Public` + 机密 `DerivedDef` 的泄漏）。
- 逃逸类别与子类：B1 + B2（缺少维度：`eff_lbl == bottom` 结合机密 `DerivedDef` 属性；缺少实例：全部 5 种 `DerivedDef` 变体及多跳传递闭包）。
- 类别依据：`DerivedDef` 共有 5 个封闭变体（`SameRowScalar`、`GroupAggregate`、`Extremum`、`Lookup`、`KeyedProjection`），均已在 `src/plan/privacy_flow.mbt` 的 `build_derived_reverse_adj` 与 `derived_step_control_label` 中无通配符穷举，并在 `src/plan/issue_67_68_privacy_test.mbt` 逐变体覆盖负例与正例。
- 要补的覆盖（层、推导方法、目标文件）：
  - `plan` 层（native / js / wasm-gc）：`src/plan/issue_67_68_privacy_test.mbt` 穷举全部 5 种 `DerivedDef` 变体、`Secret` / `PolicyHidden` / `Personal` 敏感度、多跳 A → B → C 链、`SameRowScalar -> GroupAggregate` 链、`OutcomeSpec::UpdatedVersion` & `Projected` 泄漏，以及合法隐藏 `_version` 与合法公开过滤的正对照。
- 类别普查（修复后；B 类，权威登记处 `src/ontology/pkg.generated.mbti` `DerivedDef` 全部 5 变体）：

| `DerivedDef` 变体 | 参与控制的机密源 | `derived_step_control_label` 处理 | 覆盖状态 |
|---|---|---|---|
| `GroupAggregate` | `filter`、`group_by_fks`（含非 `"id"` `parent_ref_col`）、`agg` 中除 `trigger_cr` 外的其他机密列（删除时含全部列） | 并入步进标签并检查宿主 `_version` / `entity_update_pc`（同时保留 `R3-C-02` `Sum(s_amt)` 无过滤正对照） | covered |
| `KeyedProjection` | 主源与全部 `extra_sources` 的 `filter`、`key_cols`、`value_expr`/`reducer` 跨列机密读 | 并入步进标签并检查 KP 宿主存在性、`entity_born_pc`、`_version` 与 `entity_update_pc` | covered |
| `Extremum` | `filter`、`order_col`、`group_by_fks` | 并入步进标签并检查宿主 `_version` / `entity_update_pc` | covered |
| `Lookup` | `pointer_fk`（`child_fk_col` 与非 `"id"` `parent_ref_col`） | 并入步进标签并检查宿主 `_version` / `entity_update_pc` | covered |
| `SameRowScalar` | `expr` 中除 `trigger_cr` 外的其他机密列 | 并入步进标签并经直接邻接工作队列传递到下游跨实体派生列 | covered |

- red-first 证明（修复后；命令与结果）：
  - 修复前（`59d3dc40`）：`bash scripts/escape-proof.sh plan 59d3dc40 'issue_68*'` → `ESCAPE-PROOF: red [test-failure]`
  - 修复后（`a4ad560d`）：`bash scripts/escape-proof.sh plan HEAD 'issue_68*'`（native / js / wasm-gc）→ `ESCAPE-PROOF: green`
