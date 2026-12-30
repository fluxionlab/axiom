# plan/ontology 编译期校验缺口与 DerivedRole Vector FieldMinters 补齐

```escaped-defect
issue: #74
tier: full
mechanism: compile-validation
module: plan, ontology
lanes: compile, contract
status: closed
fix-commit: 2745918d0f4937f5aaf207d89be973870d94ff98
```

同机制既有条目：`grep -l 'mechanism: compile-validation' docs/escaped-defects/*.md` 命中 19 条既有条目（均属 v2/v3 编译期静态校验遗漏），将在 PR 描述中点出。

## Escaped defect

- 症状：
  1. 裸 `MatchKeyOrBorn`（未包裹 `KeyOrBornBranch` 或仅包裹普通 `Branch`）直接 `Patch` 写入 `StateRole` 非初始态（如 `"closed"`）时，`compile_modules` 未拒绝，允许诞生路径直接生出处于非初始态的行。
  2. 可达 `CascadeRuleDecl` 在 `body`（`Patch`/`AddDelta`/`Branch`/`StartsWith`）、`match_spec.extra_filter`、`MatchBorn`/`MatchKeyOrBorn.id_expr`、`OrderSpec::ArgOrder`、`param_expr` 等表达式位置以标量方式引用 `TextArray`/`IntArray` 参数时，`compile_modules` 未拒绝；同时 Pass 1 以空 `param_types` 校验导致合法的 `InParam`/`NotInParam` 也无法在级联规则中按触发交互参数类型延迟校验。
  3. `FieldMinter` 对 `FactRole`（32/32）与 `RegisteredRole`（32/32）完备提供 4 种可见性的 `*_vector` 构造器，但 `DerivedRole` 仅 28/32，缺失 4 个 `derived_*_vector` 方法。
  4. Pass 0a 未拒绝用户声明与引擎内部 DDL 列冲突的保留系统列名（`"id"`、`"_version"`、`"_erased"`、`"_kp_multiplicity"` 及 `"_timer_*"`、`"_ep_fence_*"`、`"_acc_*"` 前缀），问题被推迟到 `Engine::open` 执行 PostgreSQL `CREATE TABLE` 才报重复列错误；同时 `src/plan/graph1.mbt` 中 `GroupAggregate`/`Extremum`/`Lookup` 的 `child_fk_col` 校验未豁免隐式主键列 `"id"`。
- 证据（测试输出 / SQL 与参数 / 数据库行 / plan / 错误值）：
  - 在 `f1d5642d` 上运行 `bash scripts/escape-proof.sh plan f1d5642d 'issue_74*'`：
    - `issue_74_1` 失败：`FAILED: bare MatchKeyOrBorn patch_state to non-initial 'closed' must be rejected`
    - `issue_74_2` 失败：`FAILED: bare Expr::Param(TextArray) in reachable CascadeRuleDecl body must be rejected`
    - `issue_74_4` 失败：`FAILED: Pass 0a must reject reserved column name 'id'`
    - 输出 `Total tests: 3, passed: 0, failed: 3. ESCAPE-PROOF: red [test-failure]`（`native`、`js`、`wasm-gc` 三目标完全一致）。
- 层：`plan`（`src/plan/compile.mbt`、`src/plan/graph1.mbt`）与 `ontology`（`src/ontology/entity.mbt`）。
- 根因（机制，而不是看得见的失败）：
  1. `normalize_and_validate_decl`（`src/plan/compile.mbt`）调用 `validate_write_stmt` 时 `allow_delete` 已传入 `!is_pure_born && !is_key_or_born`，但 `in_birth_ctx` 仅传入 `is_pure_born` 而漏掉 `is_key_or_born`。
  2. Pass 4（`R3-A-07`）仅检查可达级联规则的 `MatchByColEq(ParamScalar)`，未复用 `validate_write_expr` 遍历级联规则的 `body`、`match_spec`、`order` 与 `param_expr`；Pass 1 对级联规则传入空 `param_types` 亦未区分 `validate_params`。
  3. `src/ontology/entity.mbt` 在补齐 `Vector` 列类型时漏写了 `DerivedRole` 对应的 4 个可见性变体（`Public` / `Secret` / `Personal` / `SecretPersonal`）。
  4. Pass 0a 未对照 `src/sql_compiler/ddl.mbt` 实体表生成的全部保留系统列/前缀做编译期拒收；同时 `src/plan/graph1.mbt` 3 处 `child_fk_col` 检查缺少 `!= "id"`，此前被早期测试中显式声明 `m.fact_string("id")` 所掩盖。
- 最近的现有测试（路径）：
  - `src/plan/phase4_s11_r3_a03_a10_test.mbt`（`r3_a07`）
  - `src/plan/hardening_c01_c05_test.mbt`（`hardening_def_c8_02`）
  - `src/plan/plan_test.mbt`
- 逃逸证明（escape-proof 命令与结果）：
  - `bash scripts/escape-proof.sh plan f1d5642d 'r3_a07*'` → `Total tests: 1, passed: 1, failed: 0. ESCAPE-PROOF: green`
- 逃逸类别与子类：B2 缺实例（以及 B1 缺维度：既有 `R3-A-07` 只测顶层 `ActionDecl` 的 `MatchByColEq(ParamScalar)`，未覆盖可达 `CascadeRuleDecl` 的全部表达式位置；裸 `MatchKeyOrBorn` 未覆盖 `initial_states` 拒绝路径；Pass 0a 未覆盖系统保留列集合）。
- 类别依据：同族校验机制已存在于 `src/plan/compile.mbt`（顶层 `MatchBorn` 的 `in_birth_ctx`、顶层 `ActionDecl` 的 `validate_write_expr` 数组参数检查、`FieldMinter` 的 `fact_*_vector` / `registered_*_vector`），但在对应分支/成员上出现第二写者或遗漏。
- 要补的覆盖（层、推导方法、目标文件）：
  - `src/plan/issue_74_compile_gaps_test.mbt`（`native` / `js` / `wasm-gc`）：覆盖子项 1（`issue_74_1`）、子项 2（`issue_74_2`）、子项 4（`issue_74_4`，含隐式 `"id"` 的 `GroupAggregate`/`Extremum`/`Lookup` 正对照）。
  - `src/ontology/issue_74_vector_minters_test.mbt`（`native` / `js` / `wasm-gc`）：覆盖子项 3 全部 4 个 `derived_*_vector` 方法及其 `ColumnDecl` 元数据、`project_field` 与 `Lookup` 绑定。
  - `src/plan/plan_test.mbt`：将 42 处早期遗留的 `m.fact_string("id")` 夹具改为非保留列名 `"ext_id"`。
- 类别普查（修复后）：
  - `normalize_and_validate_decl` 全部调用者（交互 `ActionDecl`、级联 `CascadeRuleDecl`、定时器合成目标动作）：均通过同一处 `in_birth_ctx = is_pure_born || is_key_or_born` 校验 — `covered`。
  - 可达 `CascadeRuleDecl` 全部表达式槽位（`MatchByColEq.scalar`、`MatchByColEq.extra_filter`、`MatchBorn`/`MatchKeyOrBorn.id_expr`、`OrderSpec::ArgOrder`、`param_expr`、`body` 全部 `TransitionStmt`/`Expr` 节点），同时覆盖 Pass 4（交互）与 Pass 4b（合成定时器）— `covered`。
  - `FieldMinter` 角色 × 值类型 × 可见性矩阵：`FactRole` 32/32、`RegisteredRole` 32/32、`DerivedRole` 32/32（补齐 `derived_vector` / `derived_secret_vector` / `derived_personal_vector` / `derived_secret_personal_vector`）— `covered`。
  - `src/sql_compiler/ddl.mbt` 业务表全部系统列/前缀：`id`、`_version`、`_erased`、`_kp_multiplicity`、`_timer_*`、`_ep_fence_*`、`_acc_*` — `covered`。
- red-first 证明（修复后；命令与结果）：
  - `bash scripts/escape-proof.sh plan f1d5642d 'issue_74*'` → `Total tests: 3, passed: 0, failed: 3. ESCAPE-PROOF: red [test-failure]`
  - `bash scripts/escape-proof.sh --target js plan f1d5642d 'issue_74*'` → `Total tests: 3, passed: 0, failed: 3. ESCAPE-PROOF: red [test-failure]`
  - `bash scripts/escape-proof.sh --target wasm-gc plan f1d5642d 'issue_74*'` → `Total tests: 3, passed: 0, failed: 3. ESCAPE-PROOF: red [test-failure]`
  - `bash scripts/escape-proof.sh plan HEAD 'issue_74*'` → `Total tests: 3, passed: 3, failed: 0. ESCAPE-PROOF: green`
  - `bash scripts/escape-proof.sh --target js plan HEAD 'issue_74*'` → `Total tests: 3, passed: 3, failed: 0. ESCAPE-PROOF: green`
  - `bash scripts/escape-proof.sh --target wasm-gc plan HEAD 'issue_74*'` → `Total tests: 3, passed: 3, failed: 0. ESCAPE-PROOF: green`
- 最小 schema 复现（下游报告时必填）：不适用（Round-4 内部对抗审计发现）。
- 依赖缺陷（仅 C2）：不适用。
