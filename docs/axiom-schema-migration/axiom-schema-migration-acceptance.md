# 验收记录：axiom-schema-migration

> 由独立验收者在每圈结束时覆盖维护四个常设段落；末尾保留「工作者提案」供下一圈工作者填写。

## 未闭合缺陷

### `DEF-C1-01`（阻塞 · 实现缺陷）：PostgreSQL `PartialUnique` 目录谓词对账误报不匹配且括号剥离引发布尔优先级碰撞
- **现象**：
  1. 在全新 `Controller::setup()` 建库后的真实 PostgreSQL 上立即调用 `find_catalog_superset_violations`（及 `create_migration_baseline`、`find_constraint_reconciliation_violations`），凡 `PartialUnique` 的 `where_clause` 使用 `MatchOp::In`、`MatchOp::NotIn` 或 `MatchOp::Contains`/`StartsWith`/`EndsWith` 时，均误报 `SchemaSupersetViolation(ConstraintMismatch::Different)`（`PG_VIOLS = 3`）：
     - `In(["a", "b"])`：PG 目录返回 `WHERE (status = ANY (ARRAY['a'::text, 'b'::text]))`，与编译的 `"status" IN ('a', 'b')` 判定不等；
     - `NotIn(["x", "y"])`：PG 目录返回 `WHERE (status <> ALL (ARRAY['x'::text, 'y'::text]))`，与编译的 `"status" NOT IN ('x', 'y')` 判定不等；
     - `Contains("foo")`（及 `StartsWith`/`EndsWith`）：PG 目录返回 `WHERE (status ~~ like_escape('%foo%'::text, '\'::text))`，与编译的 `"status" LIKE '%foo%' ESCAPE '\'` 判定不等。
  2. `normalize_sql_predicate` 无条件把所有 `(` 与 `)` 替换为空格，导致不同布尔优先级表达式碰撞为同一规范串：`normalize_sql_predicate("(a = 1 AND b = 2) OR c = 3") == normalize_sql_predicate("a = 1 AND (b = 2 OR c = 3)")`（均为 `"a = 1 AND b = 2 OR c = 3"`），会静默放过语义漂移的 `PartialUnique` 索引定义。
- **阻塞判断**：**阻塞（当前里程碑 `M-01` / `M-01 Step 1.1`）**。
- **当前失败证据**：`docs/axiom-schema-migration/evidence/cycle-1/verifier_clean_clone.log`（Probe 2 & Probe 3，在提交 `e04734736995e926acac909b673fd8f46b3a2688` 干净克隆上复现，真实 PG `127.0.0.1:55439` `PG_VIOLS=3`、`PRED_COLLIDES=true`）。

### `DEF-C1-02`（阻塞 · 实现缺陷）：`StateMachine` 多条同 `(current, next, trigger_record)` 转移的 `function_signature` 与 `model_hash` 顺序敏感且覆写丢失回调名
- **现象**：当同一 `StateMachineSpec` 声明多条共享 `(current, next, trigger_record)` 的转移（例如 `trigger_mutation=Create` 配 `compute_target_name=Some("resolveOnCreate")` 与 `trigger_mutation=Update` 配 `compute_target_name=Some("resolveOnUpdate")`）时，仅调换 `transfers` 数组顺序 `[t1, t2]` 与 `[t2, t1]`，产出不同的 `model_hash`（`ace172d80d6980474e3f4668a5cb22c316bc8dcff884f0bd97aeeae266760923` vs `fecca04fe584a63fdd284be40eadb87ee52b6dc6d9f385db66f254f12a96c6f3`，`native` 与 `js` 均复现），且 `function_signature` 丢失其中一条转移的 `compute_target_name`。
- **阻塞判断**：**阻塞（当前里程碑 `M-01` / `M-01 Step 1.1`）**。
- **当前失败证据**：`docs/axiom-schema-migration/evidence/cycle-1/verifier_clean_clone.log`（Probe 1，在提交 `e04734736995e926acac909b673fd8f46b3a2688` 干净克隆上复现，`SM_ORDER_EQ=false`）。

## 根因与范围

### `DEF-C1-01` 缺陷卡片分析
- **根因机制与模块**：`上游契约不符` · `src/migration`（`src/migration/catalog.mbt:906-1065`）。
- **能否在任务基线上复现**：否（本步新建 `src/migration/catalog.mbt` 引入）。
- **逃逸证明**：在 `e047347` 干净克隆上运行 `check_q07_contracts.mjs . --contract 1 --pkg src/migration` 时 `Q07-C1-A1` 报通过；逃逸原因为 `setup_acceptance_contract_test.mbt` 仅用单个 `MatchOp::Eq` 原子构造 `PartialUnique`，未覆盖 `compile_constraint_bool_exp` 支持的全部 `MatchOp`（尤其 PG 反解析改写的 `In`/`NotIn`/`Contains`/`StartsWith`/`EndsWith`）及不同布尔优先级组合。
- **逃逸类别与补救**：**B 用例不足**。以 `src/storage/schema_dialect.mbt` `compile_constraint_bool_exp` 支持的全部 `MatchOp` 变体与复合布尔优先级组合作为权威人口，修复谓词等价判定并在 `Q07-C1-A1` 补齐真实 SQLite 与 PG 双库正向匹配与优先级漂移负向拒绝用例。
- **同类普查**：已遍历 `src/storage/schema_dialect.mbt:231-405` 全部 13 种 `MatchOp` 变体并在 SQLite 与真实 PG 上实测；SQLite 合法操作全部 0 误报，PG 存在 `In`、`NotIn`、`Contains`/`StartsWith`/`EndsWith`（`LIKE ... ESCAPE` → `~~ like_escape(...)`）3 类误报，以及 `And`/`Or`/`Not` 括号剥离引发的优先级碰撞。
- **复现判断**：首次出现（`M-01` 当前无同「机制·模块」既有卡片），不触发结构性修改强制条款。
- **阻塞判断依据（概念 8）**：直接破坏 `REQ-02` / `Q07-C1-A1`（真实 PG 合法 `PartialUnique` 无法通过 `create_migration_baseline` 与 `DeclaredCompatible`/`Accepted` 超集校验，且会令 `M-02` 约束对账反复误判 `Different`），位于本步新建的 `src/migration/catalog.mbt` 内。

### `DEF-C1-02` 缺陷卡片分析
- **根因机制与模块**：`跨边界丢字段` · `src/migration`（`src/migration/manifest.mbt:992-1015`）。
- **能否在任务基线上复现**：否（本步新建 `src/migration/manifest.mbt` 引入）。
- **逃逸证明**：在 `e047347` 干净克隆上运行 `check_q07_contracts.mjs . --contract 1 --pkg src/migration` 时 `Q07-C1-M1` 报通过；逃逸原因为 `manifest_contract_test.mbt` 仅对单条转移的 `StateMachine` 做实体/属性/字典逆序验证，未测试多条同 `(current, next, trigger_record)` 转移逆序及回调覆写场景。
- **逃逸类别与补救**：**B 用例不足**。修复 `StateMachine` `function_signature` 对所有转移回调的规范无碰撞聚合，并在 `Q07-C1-M1` 补充多条同三元组转移的顺序无关性与任一转移回调名变更必触发 `function_signature`/`model_hash` 变化的双后端断言。
- **同类普查**：已逐一审阅 `src/migration/manifest.mbt` 中全部实体、属性、关系、约束、字典、自定义类型、全部 12 类 `ComputationSpec` 及 `StorageManifest` 的排序与键构造；其余无序集合均按唯一规范键排序，仅 `manifest.mbt:999-1013` 存在未排序遍历 + 非唯一复合键覆写问题。
- **复现判断**：首次出现（`M-01` 当前无同「机制·模块」既有卡片），不触发结构性修改强制条款。
- **阻塞判断依据（概念 8）**：直接违背 `REQ-01` / `Q07-C1-M1` 声明顺序无关的确定性 `modelHash` 与 `StateMachine` 转移签名完整性，位于本步新建的 `src/migration/manifest.mbt` 内。

### 已验证无回归基线部分（保留成果，无需重做）
- `src/runtime/` 纯增量向后兼容钩子/访问器与 `_isDeleted_` 实体/关系/级联/逆序视图硬删除已独立核验通过：`check_q07_gates.mjs` `12/12` 全绿（`runtimeMbtiCompat.removedCount = 0`、`writeBoundary.violations = []`、`pgIsolation.orphanDbsForWorktree = []`），`src/runtime` `15/15` 及全部下游包（`src/computations`、`src/activity`、`src/async_computations`）`136/136` 在 `native` 与 `js` 双后端零回归通过。

## 下一步要达成的结果

- **当前步**：`M-01 Step 1.1`（因存在 2 项阻塞实现缺陷，保持本步并续用同一工作者一次闭合；里程碑 `M-01` 状态：`开放`）
- **要成立的不变量与输入范围**：
  1. **闭合 `DEF-C1-01`（双库 `PartialUnique` 目录谓词等价与布尔优先级不变量）**：
     - 输入范围：覆盖 `src/storage/schema_dialect.mbt` `compile_constraint_bool_exp` 支持的全部 `MatchOp`（`Eq`、`Ne`、`Gt`、`Gte`、`Lt`、`Lte`、`In`、`NotIn`、`IsNull`、`IsNotNull`、以及 PG 上的 `Contains`/`StartsWith`/`EndsWith`）与复合 `And`/`Or`/`Not` 谓词；
     - 正向不变量：在全新 `Controller::setup()` 后的 SQLite（SQLite 合法操作全集）与真实 PostgreSQL（全部操作含 `In`/`NotIn`/`Contains`/`StartsWith`/`EndsWith`、`And`/`Or`/`Not`、`Bool`）上，`find_catalog_superset_violations` 与 `create_migration_baseline` 必须返回 `0` 违规；
     - 负向不变量：语义不等的布尔优先级组合（如 `(a = 1 AND b = 2) OR c = 3` 与 `a = 1 AND (b = 2 OR c = 3)`、`NOT (a = 1 AND b = 2)` 与 `(NOT a = 1) AND b = 2`）以及不同值集/模式串的 `In`/`NotIn`/`Like` 谓词不得被误判为等价，在目录对账中必须报告 `ConstraintMismatch::Different`。
  2. **闭合 `DEF-C1-02`（`StateMachine` 转移签名无碰撞与声明顺序无关不变量）**：
     - 输入范围：同一 `StateMachineSpec` 中包含多条共享 `(current, next, trigger_record)` 但 `trigger_mutation`/`trigger_match`/`trigger_keys`/`target_id_path` 不同且各自带有 `compute_target_name` 的转移；
     - 顺序无关不变量：任意调换 `transfers` 声明顺序，产出的 `function_signature`、`signature` 与 `model_hash` 在 `native` 与 `js` 双后端上均须完全一致；
     - 敏感性不变量：修改其中任意一条转移（不论位于数组前部或后部）的 `compute_target_name`，均须导致 `function_signature` 与 `model_hash` 发生变化（不得因键碰撞静默覆写）。
  3. **既有 Step 1.1 成果不得退化**：`src/runtime/` 衔接层与 `_isDeleted_` 硬删除、`_MigrationManifest_` 12 类计算全覆盖与 `setup` 兼容验收双库双后端全部保持通过，且无新增警告、`.mbti` 漂移、越界改动或 PG 孤儿库。
- **判定标准与完成条件**：
  - `Q07-C1-M1` 与 `Q07-C1-A1` 纳入上述全部正负向回归断言，并在 `--target native` 与 `--target js` 双后端及 SQLite + 真实 PG 上全绿通过；
  - `node docs/axiom-schema-migration/reference/check_q07_gates.mjs .` 退出码 `0`（`failedCount = 0`, `unknownCount = 0`, `runtimeMbtiCompat.removedCount = 0`, `writeBoundary.violations = []`, `orphanDbsForWorktree = []`）；
  - `moon fmt --check ./src`、`moon info ./src` + `moon info --target js ./src` 无 `.mbti` 漂移、`moon check --deny-warn --target native/js ./src` 全绿；
  - 产出新的检查点提交与 `evidence/cycle-2/` 证据输出（含对上述两缺陷修复的坏真值/负向对照确认），并更新末尾「工作者提案」（本步仍保持 `M-01` 为 `开放`，不标 `待审`）。
- **下一圈可二元判定的预期（`cycle 2`）**：
  1. 在最新代码提交的干净克隆上，`DEF-C1-01`（PG `PartialUnique` 全 `MatchOp` 含 `In`/`NotIn`/`Contains` 零误报 + 布尔优先级漂移检出 `Different`）与 `DEF-C1-02`（多条同 `(current, next, trigger_record)` 转移逆序 `model_hash` 相等且任一 `compute_target_name` 变更必变 `function_signature`）在 `native` 与 `js` 双后端全部通过；
  2. `check_q07_gates.mjs .` 退出码 `0` 且 `check_q07_contracts.mjs . --contract 1 --pkg src/migration` 中 `Q07-C1-M1` 与 `Q07-C1-A1` 在 `native` 与 `js` 双后端通过、`unknownCount = 0`；
  3. `src/runtime` `15/15` 双后端零回归，且 `moon fmt --check`、`moon info`（`native`/`js`）与 `moon check --deny-warn` 全绿。
- **预计投入**：续用工作者活动墙钟 `6–10 分钟`；独立验收者活动墙钟 `5–8 分钟`。

## 门禁

- **当前应红（修复 `DEF-C1-01`/`DEF-C1-02` 后 `Q07-C1-M1`/`Q07-C1-A1` 含新回归转绿；`D1`/`D2` 仍留待 Step 1.2）**：
  - `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract 1 --pkg src/migration`
- **完成本步应绿**：
  - `node docs/axiom-schema-migration/reference/check_q07_gates.mjs .`
  - `moon fmt --check ./src`
  - `moon info ./src && moon info --target js ./src`（无跨后端 `.mbti` 漂移）
  - `moon check --deny-warn --target native ./src && moon check --deny-warn --target js ./src`
  - `moon test --target native ./src/runtime && NODE_PATH="$PWD/node_modules" moon test --target js ./src/runtime`
  - `moon test --target native ./src/migration && NODE_PATH="$PWD/node_modules" moon test --target js ./src/migration`
- **不得退化（既有基线）**：
  - `src/computations`、`src/activity`、`src/async_computations` 双后端测试与 `bash scripts/ci.sh`

## 工作者提案

- **本步做了什么（`M-01 Step 1.1` / `Cycle 2` 缺陷修复，代码检查点提交 `a75a73886a226d02eb316c11e29aa620d3b68f74`）**：
  1. **闭合 `DEF-C1-01`（`src/migration/catalog.mbt`）**：
     - 彻底移除无条件剥离所有 `(` / `)` 的扁平字符串规整逻辑，改写为完整的零递归数据型 SQL 谓词词法分析器 + 递归下降优先级解析器（`tokenize_sql_predicate` + `PredParser`：`NOT > AND > OR` 严格保序、仅消除冗余外层括号、保留所有语义分组括号与未识别尾部 token）。
     - 在真实 PostgreSQL 16（`127.0.0.1:55439`）实测全部 `compile_constraint_bool_exp` 改写形态后，在解析器层精确归一 PG 目录反解析形式：`= ANY (ARRAY[...])` ↔ `IN (...)`、`<> ALL (ARRAY[...])` ↔ `NOT IN (...)`、单元素 `IN`/`NOT IN` ↔ `=`/`<>`、`~~ like_escape(pat, esc)` / `!~~ like_escape(pat, esc)` ↔ `LIKE pat ESCAPE esc` / `NOT LIKE pat ESCAPE esc`、负数/类型化字面量 `'-5'::integer` / `(1.5)::double precision` / `('-3'::integer)::bigint`、以及 `::type` 转换和 `E'...'` 转义字面量。
     - 在 `src/migration/setup_acceptance_contract_test.mbt`（`[Q07-C1-A1]`）补充 `normalize_sql_predicate` 优先级/PG 反解析单元测试，以及在全新 `Controller::setup()` 后的 SQLite（合法操作全集含 `Eq`/`Ne`/`Gt`/`Gte`/`Lt`/`Lte`/`In` 单/多/整数/含Null/`NotIn` 单/多/含Null/`IsNull`/`IsNotNull`/`Bool`/`And`/`Or`/`Not`）与真实 PG（再叠加 `Contains`/`StartsWith`/`EndsWith`）上验证 `find_catalog_superset_violations` 返回 `0` 违规 + `create_migration_baseline` 通过，并对 5 类语义漂移（`And`/`Or` 优先级翻转、`Not`/`And` 优先级翻转、`In` 值集变更、`NotIn` 值集变更、PG `LIKE` 模式串变更）断言必报 `ConstraintMismatch::Different`。
  2. **闭合 `DEF-C1-02`（`src/migration/manifest.mbt`）**：
     - 将 `StateMachine` `fn_obj` 中按非唯一键 `"transfer:<current>-><next>:<trigger_record>"` 覆写的旧逻辑替换为无碰撞全字段规范化排序数组 `state_callbacks` 与 `transfer_callbacks`（每条带 `compute_target_name` 的转移按全部 8 字段规范 JSON 排序聚合，绝不覆写且完全顺序无关）。
     - 在 `src/migration/manifest_contract_test.mbt`（`[Q07-C1-M1]`）补充多条共享 `(current, next, trigger_record)` 的 3 转移全排列（`[tr1, tr2, tr3]` / `[tr3, tr2, tr1]` / `[tr2, tr3, tr1]`）顺序无关断言（`model_hash` / `signature` / `function_signature` 均相等），以及分别修改前/中/后任一转移的 `compute_target_name` 均必触发 `function_signature` 与 `model_hash` 变化的敏感性断言。
  3. **既有成果零退化**：未触碰已验收通过的 `src/runtime/` 与其他任何包，`src/runtime/pkg.generated.mbti` 仍保持 `+25/-0` 零删除。
- **实际投入**：活动墙钟约 `6 分钟`（在预计 `6–10 分钟` 内）。
- **对照预期的完成情况**：
  1. `DEF-C1-01` 全 `MatchOp`（SQLite 合法全集 + 真实 PG 含 `In`/`NotIn`/`Contains`/`StartsWith`/`EndsWith`、`And`/`Or`/`Not`、`Bool`）零误报 + 布尔优先级/值集/模式串漂移检出 `Different`、`DEF-C1-02` 多条同 `(current, next, trigger_record)` 转移顺序无关与任一 `compute_target_name` 变更必变 `function_signature`/`model_hash` → **达成**（`native` 与 `js` 双后端全绿，`evidence/cycle-2/check_q07_contracts_c1.log`）。
  2. `check_q07_gates.mjs .` 退出码 `0`（`12/12` 通过、`failedCount=0`、`unknownCount=0`、`runtimeMbtiCompat.removedCount=0`、`writeBoundary.violations=[]`、`orphanDbsForWorktree=[]`）且 `check_q07_contracts.mjs . --contract 1 --pkg src/migration` 中 `Q07-C1-M1` 与 `Q07-C1-A1` 双后端通过、`unknownCount=0` → **达成**（`evidence/cycle-2/check_q07_gates.log`、`evidence/cycle-2/check_q07_contracts_c1.log`）。
  3. `src/runtime` `15/15` 双后端零回归，且 `moon fmt --check`、`moon info`（`native`/`js` 零漂移）与 `moon check --deny-warn` 全绿 → **达成**（`evidence/cycle-2/runtime_tests.log`）。
  4. **坏真值/负向对照自查**（`evidence/cycle-2/bad_truth_def_c1_self_check.log`）：(a) 临时去除 `parse_and`/`parse_or`/`parse_not` 分组括号 → `[Q07-C1-A1]` 在 `native` 与 `js` 均以 `exit=2` 立即变红；(b) 临时禁用 `transfer_callbacks` 排序 → `[Q07-C1-M1]` 在 `native` 与 `js` 均以 `exit=2` 立即变红；还原后均 `exit=0` 全绿。
- **进度量的本步值及来源**：`q07-contract-cells-passing(up) = 2`（来源：`docs/axiom-schema-migration/evidence/cycle-2/check_q07_contracts_c1.log`，`Q07-C1-M1` 与 `Q07-C1-A1` 含全部新回归断言在 `native` 与 `js` 双后端及 SQLite + 真实 PG 通过；本步仍保持 `M-01` 为 `开放`，不标 `待审`）。
- **下一步提案及理由**：Cycle 2 独立验收者复验 `DEF-C1-01` 与 `DEF-C1-02` 闭合后，推进至 `M-01 Step 1.2`（实现两阶段 `generate_migration_diff`、`validate_approved_diff`、兼容性分类、全部专项决策及阻塞错误，达成 `Q07-C1-D1`、`Q07-C1-D2`，使 `progress: 2 -> 4` 并标 `M-01` 为 `待审`）。
- **复评或换量提案**：无。
- **向主 agent 提过的问题及得到的回答**：无。
