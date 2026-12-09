```text
status: 已完成
design-round: 1/3
cycle: 7/8
current-milestone: M-03
milestones: 3/3
risks: 6/6
progress: q08-contract-cells-passing(up): 1, 2, 3, 4, 7, 9, 12
reentries: 0
next-step: 无（全部里程碑 M-01..M-03 已完成、风险 R-01..R-06 已退休，全任务终验通过）
```

# 设计文档：Axiom 顶层统一门面、声明期防御矩阵、全栈四象限验收与可执行文档（Q-08）

## 1. 背景与基线

- **仓库与分支状态**：`/Users/camus/Work/fluxionlab/axiom`，分支 `main`，基线提交 `7330a7a83c9f9df6f348c5d0ed8e0962e22633c8`（`queue: mark Q-08 axiom-facade-and-parity as 修复中`），立项前工作树完全干净（`git status --porcelain` 为空）。
- **前置基线验证结果**：
  - 完整门禁 `bash scripts/ci.sh` 在基线 `7330a7a8` 上一次性通过（退出码 `0`）：`moon fmt --check`（87 tasks）、`moon info` + `moon info --target js` 零 `.mbti` 差异、`moon check --deny-warn --target native` / `js` 零警告、`src/core` `--target wasm-gc` 10/10 通过、`moon test --target native` **252/252** 通过、`moon test --target js` **252/252** 通过。
  - 八个子包（`core`、`driver`、`storage`、`runtime`、`computations`、`activity`、`async_computations`、`migration`）均已独立完成并合入 `main`，但存在以下可验证缺口：
    1. 根包 `src/`（`fluxionlab/axiom`）仅导出 `pub fn version() -> String`（`src/pkg.generated.mbti` 13 行），未导入也未重导出任何子包公共门面。
    2. 全仓 8 个子包共暴露 141 个顶层 `pub fn`/`pub let`，经 `check_q08_gates.mjs` 实测 **88 个为无外部生产依赖的内部辅助泄露符号**（其中 `src/migration` 74 个、`src/activity` 6 个、`src/runtime` 5 个、`src/driver` 2 个含 Q-01 遗留占位符 `open_postgres_placeholder`、`src/async_computations` 1 个），且命中 20 个显式禁止的遗留/内部泄露项（证据：`evidence/d0/slice_gates_baseline.txt`）。
    3. `src/core/schema.mbt` 尚未拦截若干核心声明期禁忌组合：`Entity.identity` 属性声明 `default_value`、`Entity.identity` 与无条件 `UniqueConstraint` 声明于同一属性集、声明 `Entity.identity` 的实体作为 `MergedEntity` 输入共享物理表、`EventDepSpec.keys` 与 `StateTransferSpec.trigger_keys` 用在非 `Update` 事件或引用未声明属性，以及静态可判定的计算依赖环；仓库尚未建立 `declaration_taboo_fuzz` 模糊测试矩阵。
    4. 尚未建立经顶层 `@axiom` 门面串联全部 8 个子系统的四象限（SQLite/PostgreSQL × `native`/`js`）综合验收套件与 `--target native` Perceus RSS 压力回归；且因 `moon.mod` 配置 `source = "src"`，仓库缺少 `src/README.mbt.md -> ../README.mbt.md` 符号链接导致 `moon test` 目前发现 **0** 个 `README.mbt.md` 测试块（证据：`evidence/d0/slice_gates_baseline.txt`、`evidence/d0/e01_e02_facade_readme_exp.txt`）。

## 2. 目标与完成定义

| Task 目标 / 编号要求 | 承重关系 | 确立方式与判定器 | 残余容忍 |
|---|---|---|---|
| 核心目标 1（顶层 `@axiom` 门面与全仓 `.mbti` 卫生） | 顶层目标 | 契约 1（`Q08-C1-F1..F3`）：`check_q08_contracts.mjs --contract 1` + `check_q08_gates.mjs`（`G1..G5`） | 0 |
| 核心目标 2（声明期禁忌组合防御矩阵 `declaration_taboo_fuzz`） | 顶层目标 | 契约 2（`Q08-C2-T1..T4`）：`check_q08_contracts.mjs --contract 2`（含坏真值自检与扩展 `>= 150` 场景压测） | 0 |
| 核心目标 3（四象限全栈 E2E、Perceus 压测与可执行 `README.mbt.md`） | 顶层目标 | 契约 3（`Q08-C3-E1/E2/P1/R1/CI`）：`check_q08_contracts.mjs --contract 3` + `bash scripts/ci.sh` | 0 |
| `REQ-01` 根包 8 子包门面重导出 | 承重：核心目标 1 | `G3` 静态覆盖 8 子包 57+ 必需符号 + `[Q08-C1-F1]` 双后端黑盒门面编译运行测试 | 0 |
| `REQ-02` 全仓 8 子包 `.mbti` 收紧 | 承重：核心目标 1 | `G4` 枚举全部子包顶层 `pub` 符号零泄露、零禁项、零未知 + `G1` `.mbti` 零漂移零分歧 | 0 |
| `REQ-03` 补齐声明期/构建期校验缺口 | 承重：核心目标 2 | `[Q08-C2-T1]` 在 `native`/`js`/`wasm-gc` 三目标核验全部新增与既有声明期守卫 | 0 |
| `REQ-04` `declaration_taboo_fuzz` + 合法双胞胎 + 坏真值自检 | 承重：核心目标 2 | `[Q08-C2-T2]`（CI `>= 60` 场景，验收 `>= 160` 场景）+ `[Q08-C2-T3]` 坏真值变红 + `[Q08-C2-T4]` 静态不可表达登记 | 0 |
| `REQ-05` 四象限全栈 8 子系统综合 E2E | 承重：核心目标 3 | `[Q08-C3-E1]`（SQLite `native`/`js`）+ `[Q08-C3-E2]`（PG `127.0.0.1:55439` `native`/`js` + 4 象限逐字段快照等价） | 0 |
| `REQ-06` Perceus 原生内存无环压力回归 | 承重：核心目标 3 | `G5` 全仓静态无环扫描 + `[Q08-C3-P1]` 6 点等步长曲线（`200/400/600/800/1000/1200`）执行回显校验与 `/usr/bin/time -l` RSS 斜率 `<= 4096 B/iter`、总增量 `<= 8 MiB` | 0 |
| `REQ-07` 可执行文档 `README.mbt.md` | 承重：核心目标 3 | `G6` 双符号链接校验 + `mbt check` 块计数与 `moon test --outline` 1:1 匹配 + `[Q08-C3-R1]` 双后端执行全绿 | 0 |
| `REQ-08` 全工作区格式/接口/多目标零警告门禁 | 承重：核心目标 1/2/3 | `G1`、`G2`、`[Q08-C3-CI]`（`bash scripts/ci.sh` 退出码 `0`） | 0 |
| `REQ-09` 安全红线（PG 55439 隔离、只读参考与零外部依赖） | 全局约束 | `G5`（零 `@delta`/`@facet`、零越界 FFI）+ `G7`（PG 零孤儿库、roadmap 未修改） | 0 |
| `REQ-10` 既有能力零退化 | 全局约束 | 全量 `bash scripts/ci.sh`（原 252 测试零删减弱化，包内白盒测试完整迁移至 `*_wbtest.mbt`） | 0 |

**完成定义**：全部 3 份核心目标验收契约（12/12 单元）通过、全部 7 项门禁（`G1..G7`）通过、全部 6 项风险（`R-01..R-06`）标为 `已退休`、全部 3 个里程碑（`M-01..M-03`）经独立验收者在干净克隆上复验为 `已完成`，且无任何阻塞缺陷或范围外未登记失败。

## 3. 决定登记

### D-01：顶层 `@axiom` 门面采用 `pub using` 重导出 + 冲突类型显式消歧别名
- **结论**：在 `src/moon.pkg` 非测试 `import` 中引入全部 8 个子包，在 `src/facade.mbt` 中使用 MoonBit 1.0 `pub using @pkg { ... }` 重导出全部面向应用开发者与 AI Agent 的公共类型、错误、Trait 与入口函数；对跨子包重名类型 `NodeId` 提供显式消歧别名（`pub type ComputationNodeId = @runtime.NodeId`、`pub type ActivityNodeId = @activity.NodeId`），并在根包或 `src/driver/` 提供必要的易用包装（如避免用户直接手写 `@axiom.DatabaseDriver::close(db)` 时可提供 `SqliteDriver::close` / `PostgresDriver::close` 或 `@axiom.close_driver` 便捷方法）。
- **理由**：`pub using` 保持零运行时开销与单一类型身份（调用方传 `@axiom.Entity` 与 `@core.Entity` 完全同型，无缝兼容子包 API），同时在 `src/pkg.generated.mbti` 清晰呈现统一表面；显式消歧彻底避免 `NodeId` 命名碰撞。
- **证据位置**：`docs/axiom-facade-and-parity/evidence/d0/e01_e02_facade_readme_exp.txt`（实测 8 子包 `pub using` 零警告通过 `native`/`js` 且 `moon info --target js` 零分歧、`src/core` `wasm-gc` 零回归）。
- **被否替代方案**：(a) 在根包重新包裹所有结构体（造成大量冗余类型转换与双副本漂移）；(b) 仅导出一小部分“核心类”而让用户仍须导入 6–7 个子包（违背 Q-08 统一门面目标）。
- **错了的返工后果**：若门面存在类型不兼容或跨目标 `.mbti` 分歧，M-03 的全栈 E2E 与 `README.mbt.md` 示例均需整体重写。

### D-02：全仓 8 子包 `.mbti` 收紧采用「对外公共 API 保留 + 内部辅助转私有 + 包内白盒测试迁 `*_wbtest.mbt`」
- **结论**：对照 `check_q08_gates.mjs` `G4` 对全仓 141 个顶层 `pub` 符号的逐项分类，将全部 88 个无外部生产依赖的内部实现辅助函数/常量（包括 `src/migration` 74 个内部 DDL/事务/规范化辅助、`src/runtime` 5 个、`src/activity` 6 个、`src/async_computations` 1 个、`src/driver` `classify_postgres_error`）收窄为包内私有 `fn`/`let`；删除 Q-01 遗留占位符 `driver::open_postgres_placeholder`（将引用它的 3 处遗留占位测试更新为测试真实 `PostgresDriver::open` 错误路径或移除废弃占位断言而保留全部能力断言）；将因收窄可见性而需要直接调用内部函数的单测完整无损迁移至同包 `*_wbtest.mbt`。
- **理由**：严格落实项目画像 §5.2/§5.3（黑盒测试放 `*_test.mbt`，包内白盒测试放 `*_wbtest.mbt`，`.mbti` 仅暴露预期公共契约），将 `src/migration/pkg.generated.mbti` 等臃肿表面收紧为真正稳定的公共接口，同时保持 100% 既有测试覆盖不丢。
- **证据位置**：`docs/axiom-facade-and-parity/evidence/d0/slice_gates_baseline.json`（精确列出 88 个泄露符号与 20 个显式禁项）。
- **被否替代方案**：(a) 保留内部辅助 `pub` 仅在注释标 `@internal`（仍污染 `.mbti` 与自动补全表面，违背 Q-08 剔除内部辅助符号泄露的要求）；(b) 删除调用内部辅助的既有测试（违背 `REQ-10` 零断言删减原则）。
- **错了的返工后果**：若误收窄了被跨包生产代码依赖的符号，编译立即报错；若遗漏收窄，`G4` 机检拦截并要求补收。

### D-03：声明期校验缺口补齐沉淀在纯无 FFI 的 `src/core/schema.mbt`，并与 `ComputationSourceMap::build` 保持单一权威分工
- **结论**：在 `src/core/schema.mbt` 中补齐以下声明期 fail-fast 校验（全部抛出具名 `SchemaError` 变体，零 FFI，三目标共享），并明确各层环检测的单一权威边界（不制造双副本、零破坏既有 `REQ-10` 测试）：
  1. `Entity.identity` 属性若声明了 `default_value` → 抛出 `SchemaError::InvalidIdentity`；
  2. 实体若在无 `where_clause` 的 `UniqueConstraint` 上声明了与 `Entity.identity` 完全相同的属性集合（忽略列顺序）→ 抛出 `SchemaError::InvalidIdentity`；
  3. 若声明了 `Entity.identity` 的实体被任何 `MergedEntity`（直接或经 `FilteredEntity` 链）纳入 `input_entities` 共享物理表 → 抛出 `SchemaError::InvalidIdentity`；
  4. `EventDepSpec.keys`（`Transform` EventTrack、`Custom`）与 `StateTransferSpec.trigger_keys`（`StateMachine`）：若 `keys` 非空但 `mutation_type`/`trigger_mutation` 不是 `MutationEventKind::Update` → 抛出 `SchemaError::InvalidComputation`；对每个 `key` 校验 `is_valid_dotted_path(key)`，且当目标记录不是 `_InteractionEvent_` 时按点分路径根属性（`dotted_root_segment(key)`，与 `validate_record_match_exp` 及 `src/computations/state_machine_contract_test.mbt:322` 的 JSON 路径 `["meta.priority"]` 一致）核对目标记录已知字段集合，缺失根属性则抛出 `SchemaError::UnknownReference`；
  5. **依赖环检测单一权威边界**（不建双副本，完整保留 `src/computations/computations_test.mbt:2355-2390`）：
     - 结构性视图推导环（`FilteredEntity`/`MergedEntity`/`FilteredRelation`/`MergedRelation`）由 `Schema::new`（`check_entity_derivation_cycle` / `check_relation_derivation_cycle`）在声明期以 `SchemaError::ConflictingDeclaration` 权威拒绝；
     - 计算依赖图环（含直接自环与跨属性/跨记录多跳环如 `Post.status <-> Post.approval_count`）由 `ComputationSourceMap::build` / `Controller::build_source_map` / `Controller::setup` 在构建期以 `RuntimeError::CyclicComputationDependency` 权威拒绝；
     - 工作流图环由 `ActivityCall::compile` / `ActivityManager::new` 在构建期以 `ActivityError::CyclicGraph` 权威拒绝。
- **理由**：上述 1–4 仅依赖不可变 `Schema` 声明值本身，放在 `src/core/schema.mbt` 可在最早阶段跨 `native`/`js`/`wasm-gc` 统一拦截；按 `dotted_root_segment` 校验兼容 JSON 嵌套键路径；第 5 条坚持单一权威环检测，避免 `Schema::new` 与 `ComputationSourceMap::build` 语义分裂并严格保护既有通过测试。
- **证据位置**：`src/core/schema.mbt` L648-687、L816-879、L1111-1136、L1452-1498；`src/computations/state_machine_contract_test.mbt:322`；`src/computations/computations_test.mbt:2355-2390`；对照 `/Users/camus/Work/interqat/interaqt/tests/runtime/declarationTabooFuzz.spec.ts` L73-491。
- **被否替代方案**：(a) 将校验延后到首次写入期；(b) 禁用点分 JSON `trigger_keys` 路径或于 `Schema::new` 重复实现一般计算图环检测（均已证实直接破坏既有合法测试 `state_machine_contract_test.mbt:322` 与 `computations_test.mbt:2355-2390`）。
- **错了的返工后果**：若新增守卫误伤既有合法测试 Schema，立即在 `M-02 Step 2.1` 全量 `ci.sh` 暴露，需核实是守卫边界偏差还是测试夹具违规。

### D-04：`declaration_taboo_fuzz` 套件结构与坏真值自检协议
- **结论**：在 `src/declaration_taboo_fuzz_test.mbt` 中构建与 `interaqt/tests/runtime/declarationTabooFuzz.spec.ts` 对齐并扩展至 `axiom` 全声明面的确定性模糊测试套件：
  - 使用确定性 `mulberry32(seed)` 生成随机环绕 Schema（随机数量的实体、标量属性、多基数关系、字典）；
  - 登记 **>= 20 个禁忌格（Taboo Cells）**，覆盖：保留实体/关系字段名冲突（`id`/`_rowId`/`source`/`target`/`__type`）、重复实体/关系/属性/字典/事件源/交互名、合并实体同名异型属性、合并实体跨两棵顶层合并树、`FilteredEntity`/`FilteredRelation` 谓词引用未声明属性与循环引用、`Entity.identity` 全部禁忌（未知属性、非标量类型、集合属性、计算属性、含 `default_value`、非法标识符、挂在 Filtered/Merged 上、与同列集 `UniqueConstraint` 冲突、作为 `MergedEntity` 输入共享物理表）、`StateMachine` 未知状态/非法 `trigger_keys`（非 Update 或未知属性）/运行期同源歧义转移 fail-loud、`Transform` `event_deps` 非法 `keys`、悬空或循环计算依赖、以及 `Activity` 全套图禁忌（空组、跨层穿透 transfer、重复 interaction、同源多出边、图环、非法网关）；
  - 登记 **>= 6 个合法双胞胎格（Legal Twins）**（同名同型合并实体端到端读写、合法 `StateMachine` `Update` `trigger_keys` 触发、合法含分组 `Activity` 端到端派发、合法 `Entity.identity` + 独立列 `UniqueConstraint` 幂等观测、合法 `FilteredEntity` 级联、合法多级无环计算），断言在任意随机环绕 Schema 中 100% 端到端通过；
  - 默认 CI 种子 `AXIOM_TABOO_SEEDS = 3`（`>= 26 × 3 = 78` 独立随机场景，远超 40），验收扩展 `AXIOM_TABOO_SEEDS = 8`（`>= 208` 独立随机场景，远超 150）；
  - `[Q08-C2-T3]` 坏真值敏感性自检：通过可控评估开关故意令单格“放过应拒绝的禁忌”或“误杀合法双胞胎”，断言外层预言机立即返回失败；
  - `[Q08-C2-T4]` 编译期不可表达禁忌登记表：显式记录 `interaqt` 中被 MoonBit 强静态类型系统在编译期消灭的禁忌（非函数 `defaultValue` 字面量、向同步回调传 `async` 函数、事件模式字段名 typo 如 `recrod`、非对象 `record` 模式）并做类型构造签名核验。
- **理由**：完整覆盖 `declarationTabooFuzz.spec.ts` 全部语义意图，同时诚实反映 MoonBit 静态类型系统优势，不造无意义的动态类型假测试。
- **证据位置**：`/Users/camus/Work/interqat/interaqt/tests/runtime/declarationTabooFuzz.spec.ts` 全文。
- **被否替代方案**：只写静态单用例测试而不生成随机环绕 Schema（无法证明守卫对环绕上下文不敏感，违背 `REQ-04`）。
- **错了的返工后果**：若随机环绕生成器本身产出非法 Schema，会导致合法双胞胎偶发失败；通过独立验证环绕 Schema 合法性前置消除。

### D-05：全栈 8 子系统四象限综合领域应用验收（经 `@axiom` 顶层门面编写）
- **结论**：在 `src/full_stack_parity_e2e_test.mbt` 中构建单一内聚领域应用——**多商户订单履约与风控审批系统（Multi-Merchant Order Fulfillment & Risk Approval）**，全部领域建模、派发、计算、工作流、异步任务与在线迁移调用均通过顶层 `@axiom` 门面完成，串联全部 8 个子系统：
  - **关系矩阵**：`Merchant -(1:n)-> Order`、`Order -(n:n, link prop priority)-> RiskTag`、`Order -(1:1 reliance)-> Shipment`、`Merchant -(n:n symmetric)-> Partner`；
  - **自然键幂等**：`PaymentReceipt`（`Entity.identity` on `["merchant_code", "external_tx_id"]`）重复观测收敛到同一记录；
  - **复合视图**：`FilteredEntity`（`HighValueOrder`：`amount >= 1000`）+ `MergedEntity`（`ReviewCase` 合并 `Order` 与 `Dispute`）；
  - **全套同步计算**：`Merchant.order_count`（`Count`）、`Merchant.total_amount`（`Summation`）、`Merchant.weighted_risk`（`WeightedSummation`）、`Merchant.avg_amount`（`Average`）、`Merchant.all_settled`（`Every`）、`Merchant.has_high_value`（`Any`）、`Order.status`（`StateMachine`）、`Order.invoice_no`（`ScopedSequence` 按 `merchant_code` 分区）、`Order.sla_state`（`RealTime` + 注入 `ManualClock`）、全局 `RealDictionary`（`platform_gmv`）；
  - **工作流**：`Activity`（`RiskApprovalFlow`：提交初审 → 并行 `ActivityGroup::every` 合规+风控双签 → 条件 `Gateway::exclusive_split` 放行或驳回）；
  - **异步计算**：`AsyncComputationEngine` 挂载于 `Order.external_credit_score`（经历 `Sync` → `Async` → 陈旧任务跳过 `stale-task` + 新任务 `Applied` → `cleanup_async_tasks` 终态清理）；
  - **在线 Schema 迁移（V1→V2）**：`MigrationEngine` 写入 V1 基线清单 → V2 新增 `Order.currency` 事实属性（带默认值回填 `"USD"`）及新增派生汇总计算 → `generate_migration_diff` → `approve_migration_diff` → `migrate` → V2 下继续派发交互并验证全量状态收敛。
  - **四象限跨目标逐字段机检对账协议**：将完整业务流程封装为参数化核心函数 `run_fulfillment_parity_scenario(driver)`，输出按键序规范化的确定性 JSON 快照（覆盖所有表记录、聚合派生值、序列号、活动状态、异步任务表、迁移清单哈希及 V2 派发后状态）。`[Q08-C3-E1]`（SQLite）向 stdout 输出单行 `AXIOM_Q08_SNAPSHOT:sqlite=<canonical_json>`，`[Q08-C3-E2]`（PostgreSQL）向 stdout 输出单行 `AXIOM_Q08_SNAPSHOT:postgres=<canonical_json>`；由 `check_q08_contracts.mjs` 经 `moon test --target native/js ./src -f ... -v` 捕获全部四个象限输出，校验合法 JSON 并逐字节机检 `sqlite_native === sqlite_js === pg_native === pg_js`（缺标记或重复标记判 `UNKNOWN`，任一象限字节分歧判 `FAIL` 并定位首个差异字段）。
- **理由**：一次运行同时检验门面完整性、八大子系统组合兼容性、跨数据库方言等价性与跨编译目标（`native` vs `js`）字节级等价性，彻底消除仅各自验退出码导致的跨目标静默分歧盲区。
- **证据位置**：`docs/axiom-roadmap/axiom-roadmap.md` Q-08 正文第 3 项；`docs/axiom-facade-and-parity/evidence/d1/b01_four_quadrant_snapshot_qual.txt`（正/负/缺失标记资格化实测）。
- **被否替代方案**：把 8 个子系统拆成 8 个互不相连的孤立小测试（无法发现子系统组合接入同一 `Controller` 时的表名、事件传播、hook 顺序与迁移兼容性冲突）。
- **错了的返工后果**：若跨子系统组合暴露真实集成 bug，须在根因包修复并同步补齐回归测试。

### D-06：Perceus 原生内存压力测试采用「CI 常驻迭代 + 外部 `/usr/bin/time -l` 6 点等步长 RSS 曲线 + 执行回显强校验」
- **结论**：在 `src/perceus_stress_test.mbt` 中编写 `[Q08-C3-P1]` 高频生命周期压力测试，读取环境变量 `AXIOM_PERCEUS_ITERS`（CI 默认 `200`，耗时 < 2s），每轮完整构建并销毁 `Schema`、`SqliteDriver::open_memory()`、`Controller`、`ActivityManager` + `ActivityCall`、`AsyncComputationEngine`、`MigrationEngine`，执行 `>= 2` 次事务 `dispatch` + 工作流推进 + 异步任务投递，并显式关闭驱动，结束前向 stdout 输出单行结构化执行回显 `AXIOM_Q08_PERCEUS:iters=<actual_iters>,dispatches=<actual_dispatches>`；由 `check_q08_contracts.mjs` 在 `--target native` 上构建可执行测试二进制后，使用 `/usr/bin/time -l` 在 **6 点等步长曲线 `200 / 400 / 600 / 800 / 1000 / 1200`**（预热基线 `200` + `5` 个 `+200` 等步长窗口，对齐 Task 价值判断 `>= 5` 个等步长采样窗口）上逐点核验：
  1. 必须存在且仅存在一条 `AXIOM_Q08_PERCEUS:` 回显（缺失或重复判 `UNKNOWN`）；
  2. 实际回显 `actual_iters === requested_iters` 且 `actual_dispatches >= requested_iters * 2`（环境变量未生效或空循环立即判 `FAIL`）；
  3. 预热后稳态斜率 `(rss[1200] - rss[200]) / 1000 <= 4096 B/iter`、首尾总增量 `<= 8 MiB`、且 5 个等步长窗口不存在连续单调超阈值攀升，同时叠加 `G5` 全仓静态无环扫描。
- **理由**：零额外 C-FFI（严守项目画像 §4 禁止在 `src/driver/` 外散落 FFI 的规则），测量值直接来自 macOS 内核 `rusage`，同时覆盖 MoonBit Perceus 堆与 `libsqlite3` 原生内存，且通过结构化执行回显与刻意 Perceus 引用环泄漏负向实验彻底封堵假通过路径。
- **证据位置**：`docs/axiom-facade-and-parity/evidence/d0/e03_native_rss_probe.txt`、`docs/axiom-facade-and-parity/evidence/d1/b02_perceus_qual.txt`（实测正面 clean 循环 PASS、刻意 Perceus 2 节点引用环 ~64 KiB/iter 泄漏 FAIL、忽略环境变量固定 50 次 FAIL、缺失回显标记 UNKNOWN）。
- **被否替代方案**：仅靠静态代码阅读宣称无环（无法检出闭包捕获环或 C-FFI 未释放内存）；或在非 driver 包引入自定义 C-FFI 采样（违反项目架构边界）。
- **错了的返工后果**：若某核心对象存在未察觉的 Perceus 环或 `sqlite3` 句柄泄漏，1200 轮曲线将立即斜率超标变红，需在对应子包定位并解除引用环。

### D-07：可执行 `README.mbt.md` 通过 `src/README.mbt.md -> ../README.mbt.md` 接入全量 `moon test`
- **结论**：保持根 `README.md -> README.mbt.md` 符号链接，新增 `src/README.mbt.md -> ../README.mbt.md` 符号链接（与兄弟仓库 `delta`/`facet` 及 MoonBit 1.0 `source = "src"` 规范一致）；在 `README.mbt.md` 中编写架构导览与 `>= 5` 个仅使用顶层 `@axiom` 门面的 ```` ```mbt check ```` 可编译运行测试块（版本冒烟、声明式 Schema 与原子事务派发、增量聚合与状态机、多角色 `Activity` 工作流、异步计算与 V1→V2 在线迁移），使其成为 `bash scripts/ci.sh` 在 `native` 与 `js` 下自动执行的常驻门禁。
- **理由**：彻底杜绝文档示例与真实 API 漂移；实测 `E-02` 已验证同步与 `async test` 块在双后端上均被 `moon test` 自动发现并执行通过。
- **证据位置**：`docs/axiom-facade-and-parity/evidence/d0/e01_e02_facade_readme_exp.txt`。
- **被否替代方案**：写普通 ```` ```moonbit ```` 静态代码块（不经编译器检验，违背 `REQ-07` 与 Q-08 验收约束）。
- **错了的返工后果**：无；一旦链接就位，任何门面签名变更都会立即在 `ci.sh` 触发文档编译检验。

## 4. 风险清单

| 编号 | 状态 | 不确定的量 | 依赖它的决定 | 消除方式与分支 |
|---|---|---|---|---|
| `R-01` | **已退休**（d0 E-01） | 根包 `src/moon.pkg` 导入 8 子包并通过 `pub using` 重导出是否产生跨目标 `.mbti` 分歧、编译警告或重名符号冲突 | `D-01` | 已在 `/tmp/axiom-q08-d0-exp` 实测 8 子包 `pub using` 通过 `native`/`js` `--deny-warn`、`moon info --target js` 零分歧、`src/core` `wasm-gc` 通过，并定位 `NodeId` 重名消歧方案（证据：`evidence/d0/e01_e02_facade_readme_exp.txt`）。 |
| `R-02` | **已退休**（d0 E-02） | `moon.mod` 设置 `source = "src"` 时 `README.mbt.md` 内含 `async test` 的 `mbt check` 块能否被 `moon test` 在 `native` 和 `js` 自动发现并运行 | `D-07` | 已在 `/tmp/axiom-q08-d0-exp` 建立 `src/README.mbt.md -> ../README.mbt.md` 并实测同步+异步 `mbt check` 在 `native`（2/2）与 `js`（2/2）均自动发现并执行通过（证据：`evidence/d0/e01_e02_facade_readme_exp.txt`）。 |
| `R-03` | **已退休**（d0/d1 E-03 & qual） | 不在非 `driver` 包引入 C-FFI 的前提下能否稳定采集原生进程 RSS，且 `G3/G4/G5/G6` 与 `Q08-C3-E1/E2/P1` 判定器是否具备正/负向与未知分支判别力 | `D-02`, `D-05`, `D-06` | 已实测 `/usr/bin/time -l` 采样与 `G3/G4/G5/G6` 负向/未知分支资格化（`evidence/d0/e03_native_rss_probe.txt`、`qualification_gates_d0.txt`），并在 d1 隔离克隆完成 `Q08-C3-E1/E2` 四象限跨目标/跨方言分歧与缺失标记资格化（`evidence/d1/b01_four_quadrant_snapshot_qual.txt`）以及 `Q08-C3-P1` 6 点等步长曲线正面 PASS + 刻意 2 节点 Perceus 引用环 ~64 KiB/iter 泄漏 FAIL（实测斜率 `82,362 B/iter`、总增量 `82.4 MiB`）+ 环境变量失效 FAIL + 缺失回显 UNKNOWN 资格化（`evidence/d1/b02_perceus_qual.txt`）。 |
| `R-04` | **已退休**（Cycle 2 M-01） | 收紧 88 个内部 `.mbti` 符号（尤其 `src/migration` 74 个与删除 `open_postgres_placeholder`）时，是否影响隐藏的跨包测试引用或触发白盒/黑盒测试迁移量超预期 | `D-02` | 已在 `M-01` Step 1.1/1.2 完成全部 8 子包 88 个内部符号收窄与 `open_postgres_placeholder` 删除、10 份迁移白盒测试无损迁移（12/12 测试、906/906 断言零删减）及新增黑盒公共 API 测试，经 Cycle 2 独立验收者在干净克隆复验 `G4=PASS`（0 泄露、0 禁项、0 未知）、Contract 1 `3/3 PASS`、全量 `bash scripts/ci.sh`（`wasm-gc 10/10`、`native 256/256`、`js 256/256`）通过并退休（证据：`evidence/cycle-2/verifier_c2_report.txt`）。 |
| `R-05` | **已退休**（Cycle 4 M-02） | 在 `src/core/schema.mbt` 新增声明期守卫（`identity`+`default_value`/同集 `UniqueConstraint`/入 `MergedEntity`、`keys` 校验，及 `D-03` 单一权威环检测边界）是否与前序 Q-01..Q-07 的任何既有合法测试 Schema 冲突 | `D-03`, `D-04` | 已在 `M-02` Step 2.1/2.2 落实现有全仓验证：仅检出 `src/migration/kill_resume_contract_wbtest.mbt` 中 `KTag` 夹具同列同设 `identity` 与无条件 `UniqueConstraint` 违规并按语义无损分离；`src/declaration_taboo_fuzz_test.mbt` 42 禁忌格 + 6 端到端合法双胞胎在 `AXIOM_TABOO_SEEDS=3/8/20`（144/384/960 场景）双后端全绿，经 Cycle 4 独立验收者在干净克隆全量复验 Contract 2 `4/4 PASS`、`bash scripts/ci.sh`（`wasm-gc 13/13`、`native 262/262`、`js 262/262`）与 3 项跨包守卫变异均通过后退休（证据：`evidence/cycle-4/verifier_c4_report.txt`）。 |
| `R-06` | **已退休**（Cycle 7 M-03） | 将全部 8 个子系统（含 `ActivityManager` + `AsyncComputationEngine` + `MigrationEngine` + 复合视图 + 全同步算子）接入同一 `Controller` 并在 SQLite/PG × `native`/`js` 四象限与 1200 轮原生压测下运行，是否暴露跨子系统钩子顺序、方言差异或 Perceus/C-FFI 内存增长 | `D-05`, `D-06` | 已在 `M-03` Step 3.1/3.2 全部闭环：四象限全栈 8 子系统应用逐字节规范化快照 `5603 B` 100% 等价（`sha256=fd0dc6d53a312893`），`[Q08-C3-P1]` 在 6 点等步长 `200/400/600/800/1000/1200` 曲线上实测斜率 `410 B/iter`（上限 `4096 B/iter`）、总增量 `+0.39 MiB`（上限 `8 MiB`）、窗口斜率 `[573,655,0,-82,901]` 零泄漏，经 Cycle 7 独立验收者在干净克隆全量复验 `12/12` 契约、`7/7` 门禁、`--taboo-seeds 8` 与 `bash scripts/ci.sh`（`wasm-gc 13/13`、`native 270/270`、`js 270/270`）及 4 项对抗验证通过后退休（证据：`evidence/cycle-7/verifier_c7_report.txt`）。 |

## 5. 验收契约

### 契约 1：顶层 `@axiom` 门面覆盖与全仓 `.mbti` 卫生（对应核心目标 1）
- **人口的权威来源**：
  1. 子包人口：由文件系统 `src/*/moon.pkg` 自动枚举的全部子包全集（当前 8 个：`core`、`driver`、`storage`、`runtime`、`computations`、`activity`、`async_computations`、`migration`）；
  2. 符号人口：由 `moon info` 生成的 `src/{pkg}/pkg.generated.mbti` 解析出的全部顶层 `pub fn`/`pub let` 全集（基线实测 141 个），以及 `src/pkg.generated.mbti` 导出的门面符号全集；
  3. 源码人口：`src/**/*.mbt` 全部 81 个非测试生产文件（用于 FFI 边界与静态无环检查）。
- **信任基**：MoonBit 1.0 编译器（`moon fmt`/`moon info`/`moon check`/`moon test`）、Node 26 运行时、仓库门禁 `scripts/ci.sh`。
- **未知即失败**：发现未在人口表登记的新子包、缺少 `pkg.generated.mbti`、测试过滤器 `[Q08-C1-F1]` 匹配 0 测试、或存在无法归类的公开符号时，判定器输出 `UNKNOWN` 并以非零退出码失败。
- **残余容忍**（抄录自 Task 价值判断）：公共 API 自洽性、门面覆盖与全仓 `.mbti` 零内部辅助泄露、零漂移残余容忍度 **0**；`moon check --deny-warn` 警告容忍度 **0**。
- **资格化方式**：已在 d0 通过基线负向运行（`G3=FAIL` 缺 8 子包 57 符号、`G4=FAIL` 88 泄露 + 20 禁项）、未知子包注入（`G3=UNKNOWN`、`G4=UNKNOWN`）及 `G5` 互引用环/越界 FFI 注入变红（`evidence/d0/qualification_gates_d0.txt`），并在隔离克隆完成 `E-01` 正向编译验证。
- **一次真实切片上的运行**（基线 `7330a7a8`，清单位置 `docs/axiom-facade-and-parity/evidence/d0/slice_contracts_baseline.json` 与 `slice_gates_baseline.json`）：
  - 单元计数（3 单元）：`PASS = 1`（`Q08-C1-F3`），`FAIL = 1`（`Q08-C1-F2`：G3 缺 57 符号、G4 88 泄露/20 禁项），`UNKNOWN = 1`（`Q08-C1-F1` 尚未实现）；
  - 实测单位成本：全仓 141 个 `.mbti` 符号审计 `71 ms`（均值 `0.50 ms/符号`），81 个生产文件 `G5` 扫描 `23 ms`（均值 `0.28 ms/文件`），`G1+G2` 全工作区格式/接口/三目标静态检查 `1.39 s`。

### 契约 2：声明期禁忌组合防御矩阵（对应核心目标 2）
- **人口的权威来源**：
  1. 禁忌形态人口：`/Users/camus/Work/interqat/interaqt/tests/runtime/declarationTabooFuzz.spec.ts` 全部禁忌类别与 `src/core/errors.mbt`（`SchemaError` 12 变体）/`src/activity/errors.mbt`（`ActivityError` 14 变体）声明期错误族的并集，登记为 `>= 20` 个运行期/构建期禁忌格 + `>= 6` 个合法双胞胎格 + 编译期静态不可表达禁忌表；
  2. 环绕上下文人口：确定性 `mulberry32` 随机环绕 Schema 生成器，常驻 CI `AXIOM_TABOO_SEEDS = 3`（`>= 78` 独立随机场景），验收扩展 `AXIOM_TABOO_SEEDS = 8`（`>= 208` 独立随机场景）。
- **信任基**：MoonBit 1.0 编译器（`native`/`js`/`wasm-gc`）、Node 26 运行时、确定性 `mulberry32` 伪随机序列。
- **未知即失败**：契约单元 `[Q08-C2-T1..T4]` 中任一标签在对应目标（`T1` 三目标、`T2..T4` 双目标）匹配 0 测试，或某禁忌格抛出非预期错误族/未分类错误时，判定为 `UNKNOWN` / `FAIL`。
- **残余容忍**（抄录自 Task 价值判断）：声明期禁忌组合拦截与合法双胞胎通过率残余缺陷容忍度 **0**。
- **资格化方式**：在 `M-02` 内置 `[Q08-C2-T3]` 坏真值敏感性自检（故意放过任一禁忌守卫或误杀合法双胞胎时预言机必须立即变红）；d0 切片已验证缺失单元全部报 `UNKNOWN` 而非伪通过。
- **一次真实切片上的运行**（基线 `7330a7a8`，清单位置 `docs/axiom-facade-and-parity/evidence/d0/slice_contracts_baseline.json`）：
  - 单元计数（4 单元）：`PASS = 0`，`FAIL = 0`，`UNKNOWN = 4`（`Q08-C2-T1..T4` 尚未实现）；
  - 实测单位成本：单目标过滤探测 `33–37 ms/单元`；参考 `src/core` 既有 `core_test.mbt` 10 个测试在 `wasm-gc`/`native`/`js` 全量运行耗时 `< 1 s`，预计 78 场景默认 CI 耗时 `2–4 s`、208 场景验收耗时 `5–10 s`。

### 契约 3：四象限全栈 E2E、Perceus 原生压测与可执行 `README.mbt.md`（对应核心目标 3）
- **人口的权威来源**：
  1. 子系统与象限人口：全部 8 个子包功能组合 × 4 执行象限 `{SQLite, PostgreSQL(127.0.0.1:55439)} × {native, js}`，由 `[Q08-C3-E1]` / `[Q08-C3-E2]` 输出 `AXIOM_Q08_SNAPSHOT:{sqlite,postgres}=<canonical_json>` 并由判定器逐字节机检四象限等价；
  2. 内存压力人口：`[Q08-C3-P1]` 原生测试可执行文件在 **6 点等步长迭代曲线** `AXIOM_PERCEUS_ITERS ∈ {200, 400, 600, 800, 1000, 1200}`（预热 `200` + `5` 个 `+200` 等步长窗口）下的 `/usr/bin/time -l` 实测 `maximum resident set size` 与 `AXIOM_Q08_PERCEUS:iters=<N>,dispatches=<D>` 执行回显（加 `G5` 81 生产文件静态扫描）；
  3. 文档人口：`README.mbt.md` 中由正则解析出的全部 ```` ```mbt check ```` 测试块全集（要求 `>= 5` 块且零未执行 `moonbit`/`mbt` 围栏），与 `moon test --target {native,js} --outline ./src` 发现的 `README.mbt.md:*` 测试全集 1:1 核对，并逐索引验证每个 `mbt check` 块在 `native` 与 `js` 下的结构化测试结果均无失败消息；
  4. 仓库门禁人口：`bash scripts/ci.sh` 全部 7 步门禁 + `G7` PG 零孤儿库与 5432 防护检查。
- **信任基**：MoonBit 1.0 编译器、macOS `libsqlite3` & Homebrew `libpq`、Node 26 `node:sqlite` & `pg`、Docker `axiom-pg-test`（`127.0.0.1:55439`）、macOS `/usr/bin/time -l`、仓库脚本 `scripts/ci.sh`。
- **未知即失败**：任一单元 `[Q08-C3-E1/E2/P1/R1]` 匹配 0 测试、缺失或重复 `AXIOM_Q08_SNAPSHOT:` / `AXIOM_Q08_PERCEUS:` 标记、`README.mbt.md` 声明的 `mbt check` 数量与 `moon test --outline` 发现数不一致、`/usr/bin/time -l` 未能解析 RSS、或 `G7` 无法连接 `127.0.0.1:55439` 时，均判 `UNKNOWN` 并失败；任一象限快照字节分歧、实际迭代数 `!= requested_iters`、实际派发数 `< 2 * iters` 或 RSS 增长超阈值均判 `FAIL`。
- **残余容忍**（抄录自 Task 价值判断）：四象限逐字段对账一致、Perceus 原生压力回归无线性泄漏（斜率 `<= 4096 B/iter`、首尾总增量 `<= 8 MiB` 且无连续窗口单调超标）、`README.mbt.md` 全部 `mbt check` 执行通过及 `bash scripts/ci.sh` 通过的残余容忍度均为 **0**。
- **资格化方式**：
  - `E1/E2` 跨目标/跨方言四象限对账：d1 隔离克隆已实测正面四象限一致 `PASS`、SQLite vs PG 分歧 `FAIL`、同方言 `native` vs `js` 分歧 `FAIL`、缺失快照标记 `UNKNOWN`（`evidence/d1/b01_four_quadrant_snapshot_qual.txt`）；
  - `P1` Perceus 原生内存曲线：d1 隔离克隆已实测 6 点等步长 clean 循环 `PASS`（斜率 `-33 B/iter`）、刻意 2 节点 Perceus 引用环 ~64 KiB/iter 泄漏 `FAIL`（斜率 `82,362 B/iter`、总增量 `82.4 MiB`）、忽略环境变量固定 50 次 `FAIL`、缺失执行回显 `UNKNOWN`（`evidence/d1/b02_perceus_qual.txt`）；
  - `R1` README 执行：隔离克隆 `E-02` 已正向验证 `README.mbt.md` 双后端 `async test` 发现与运行，基线未链接且不足 5 块判 `FAIL`。**Cycle 6 运行期复评修订（留档 `evidence/snapshots/review-c6/`）**：旧实现 `check_q08_contracts.mjs:runReadmeCell` L434 调用 `moon test --target <target> ./src/README.mbt.md` 因 MoonBit 1.0 将符号链接 `src/README.mbt.md -> ../README.mbt.md` 规范化至无 `moon.pkg` 的仓根而必然报错（d0/d1 因 `G6=FAIL` 早退未触发）；独立评审已在不放宽残余容忍（仍为 `0`）与覆盖范围的前提下将其替换为 `moon test --target <t> --outline ./src` + `--build-only ./src` + 仅运行全部发现索引并逐索引解析 `MOON TEST RESULT` JSON 块强校验 `file==="README.mbt.md"` 且 `message===""`（双目标 `native`/`js`），在隔离副本完成 6 项正/负向资格化（正向 5/5 `PASS`；同步 `inspect` 失败、异步 `assert_eq` 失败、编译错误、缺符号链接全部立即 `FAIL`，证据：`evidence/cycle-6/review_c6_readme_cell_qual.txt`）。
- **一次真实切片上的运行**（基线 `7330a7a8`，清单位置 `docs/axiom-facade-and-parity/evidence/d1/slice_contracts_d1.txt` + `evidence/d0/slice_contracts_baseline.json` + 基线 `bash scripts/ci.sh`）：
  - 单元计数（5 单元）：`PASS = 0`（基线 `bash scripts/ci.sh` 单独实测通过 252/252 native + 252/252 js + 10/10 wasm-gc，耗时 ~120 s），`FAIL = 1`（`Q08-C3-R1`），`UNKNOWN = 3`（`Q08-C3-E1/E2/P1`），`SKIPPED = 1`（`Q08-C3-CI` `--skip-ci`）；
  - 实测单位成本（从 d0/d1 7 个门禁 + 11 个契约单元采样）：`G1..G7` 全套门禁 `1.54 s`（单门禁中位 `29 ms`，含 toolchain 检查 `690 ms`）；`E-02` README 双后端执行 `~2.5 s`；`P1` 6 点等步长曲线探测 `~2 s`（实际业务压力循环预计 `10–25 s`）；全量 `bash scripts/ci.sh` `~120 s`。

## 6. 圈计划

| 里程碑 | 状态 | 依赖 | 覆盖要求 | 退休风险 | 进度量 | 估算圈数与依据 |
|---|---|---|---|---|---|---|
| `M-01`（竖切片：顶层 `@axiom` 门面 + 全仓 `.mbti` 卫生收紧） | 已完成 | 无 | `REQ-01`, `REQ-02`, `REQ-08`, `REQ-09`, `REQ-10` | `R-04`（已退休） | `q08-contract-cells-passing(up)`（实测 `1 -> 3`） | 预计 3 圈，实测 2 圈完成（Cycle 1/2 一次通过，零返工） |
| `M-02`（声明期防御缺口补齐 + `declaration_taboo_fuzz` 矩阵） | 已完成 | `M-01` | `REQ-03`, `REQ-04`, `REQ-08`, `REQ-09`, `REQ-10` | `R-05`（已退休） | `q08-contract-cells-passing(up)`（实测 `3 -> 7`） | 预计 3 圈，实测 2 圈完成（Cycle 3/4 一次通过，零返工；含坏真值自检与 384/960 场景压测） |
| `M-03`（四象限全栈 8 子系统 E2E + Perceus 原生压测 + 可执行 `README.mbt.md`） | 已完成 | `M-02` | `REQ-05`, `REQ-06`, `REQ-07`, `REQ-08`, `REQ-09`, `REQ-10` | `R-06`（已退休） | `q08-contract-cells-passing(up)`（实测 `7 -> 12`） | 预计 4 圈，实测 3 圈完成（Cycle 5 Step 3.1 通过 + Cycle 6 `runReadmeCell` CLI 缺陷复评修复 + Cycle 7 Step 3.2 与全任务终验通过，零产品代码返工） |

### M-01：竖切片 — 顶层 `@axiom` 门面、全仓 `.mbti` 卫生收紧与 Contract 1 闭环
- **可观察结果**：外部调用方仅导入 `fluxionlab/axiom`（`@axiom`）即可完成 8 大子包的声明、建库、查询、派发、计算、工作流、异步任务与在线迁移调用；全仓 8 个子包 `.mbti` 零内部辅助符号泄露（`G4` `leaked=0, forbidden=0`）、零遗留 `open_postgres_placeholder`、双目标 `.mbti` 零漂移零分歧，全部既有测试零退化。
- **验收命令**：
  - `node docs/axiom-facade-and-parity/reference/check_q08_contracts.mjs . --contract 1`
  - `bash scripts/ci.sh`
- **进度量反映不了的完成条件**：`src/facade.mbt` 中对 `NodeId` 等潜在冲突符号有清晰消歧文档注释；因收窄接口迁移至 `*_wbtest.mbt` 的白盒测试断言数与原黑盒测试完全一致（无删减）。
- **初始步划分**：
  - **Step 1.1**：完成 `src/moon.pkg` 与 `src/facade.mbt` 顶层 8 子包门面重导出（`D-01`），编写黑盒门面全能力覆盖测试 `[Q08-C1-F1]`（`src/facade_test.mbt`），同时完成非 `migration` 的 7 个子包 `.mbti` 收紧（清理 `driver` 2 项含删除 `open_postgres_placeholder`、`runtime` 5 项、`activity` 6 项、`async_computations` 1 项，配套内部测试迁入 `*_wbtest.mbt`）。检查点验证 `G1`/`G2`/`G3`/`G5` 及受影响包双后端测试通过。
  - **Step 1.2**：收紧 `src/migration` 74 个内部辅助 `.mbti` 符号（按 `D-02` 转私有，配套内部测试无损迁入 `src/migration/*_wbtest.mbt`），运行 `moon info && moon fmt`，全量通过 `check_q08_contracts.mjs . --contract 1` 与 `bash scripts/ci.sh`，提交检查点并将 `M-01` 标为 `待审`。

### M-02：声明期防御缺口补齐与 `declaration_taboo_fuzz` 矩阵闭环
- **可观察结果**：`src/core/schema.mbt` 补齐 `D-03` 全部 5 类声明期守卫并在 `native`/`js`/`wasm-gc` 三目标通过；`src/declaration_taboo_fuzz_test.mbt` 在任意 `mulberry32` 随机环绕 Schema 中稳定拦截 `>= 20` 个禁忌格、放行 `>= 6` 个合法双胞胎、通过坏真值敏感性自检与静态不可表达禁忌登记，扩展 `AXIOM_TABOO_SEEDS=8`（`>= 160` 场景）零失败。
- **验收命令**：
  - `node docs/axiom-facade-and-parity/reference/check_q08_contracts.mjs . --contract 2`
  - `node docs/axiom-facade-and-parity/reference/check_q08_contracts.mjs . --contract 2 --taboo-seeds 8`
  - `bash scripts/ci.sh`
- **进度量反映不了的完成条件**：每一禁忌格的错误断言均核对具名结构化错误变体（而非泛化 `catch { _ => true }`）；所有随机失败消息均打印精确 `seed` 与禁忌格名称以支持一键复现。
- **初始步划分**：
  - **Step 2.1**：在 `src/core/schema.mbt` 实现 `D-03` 全部声明期校验补齐，并在 `src/core/core_test.mbt` 新增 `[Q08-C2-T1]` 单元矩阵，验证 `native`/`js`/`wasm-gc` 及全仓既有测试零冲突。
  - **Step 2.2**：实现 `src/declaration_taboo_fuzz_test.mbt`（`[Q08-C2-T2]` 随机环绕禁忌与合法双胞胎、`[Q08-C2-T3]` 坏真值自检、`[Q08-C2-T4]` 编译期不可表达登记），通过默认与 `--taboo-seeds 8` 压测及 `bash scripts/ci.sh`，提交检查点并将 `M-02` 标为 `待审`。

### M-03：全子系统四象限端到端验收、Perceus 原生压力回归与可执行 `README.mbt.md` 闭环
- **可观察结果**：经 `@axiom` 门面编写的多商户订单履约与风控审批 8 子系统综合应用在 SQLite / 真实 PostgreSQL × `native` / `js` 四象限矩阵下逐字段规范化快照 100% 字节级一致（由判定器机检）；`--target native` 高频生命周期压力回归在 `200/400/600/800/1000/1200` 6 点等步长迭代曲线上执行回显匹配、RSS 稳态斜率有界、零 Perceus 引用环泄漏；`README.mbt.md`（含 `src/README.mbt.md -> ../README.mbt.md` 与 `README.md -> README.mbt.md`）全部 `mbt check` 示例块（`>= 5` 块，零非可执行围栏）在 `native` 与 `js` 下真实编译执行通过，全仓 12/12 契约单元与 `bash scripts/ci.sh` 全绿、PG `127.0.0.1:55439` 零孤儿库。
- **验收命令**：
  - `node docs/axiom-facade-and-parity/reference/check_q08_contracts.mjs . --contract all`
  - `node docs/axiom-facade-and-parity/reference/check_q08_contracts.mjs . --contract 2 --taboo-seeds 8`
  - `node docs/axiom-facade-and-parity/reference/check_q08_gates.mjs .`
  - `bash scripts/ci.sh`
- **进度量反映不了的完成条件**：`src/full_stack_parity_e2e_test.mbt` 的领域建模与调用走顶层 `@axiom` 门面；`README.mbt.md` 不含未执行的伪代码围栏，架构导览准确反映当前 8 子包职责与安全红线；提交推送至 `origin main` 后在全新干净克隆上全量复验通过。
- **初始步划分**：
  - **Step 3.1**：编写 `src/full_stack_parity_e2e_test.mbt`（`[Q08-C3-E1]` SQLite 与 `[Q08-C3-E2]` PostgreSQL + 四象限规范化快照等价性对账），跑通 `native` 与 `js` 双后端并修复暴露的任何跨子系统集成根因缺陷。
  - **Step 3.2**：编写 `src/perceus_stress_test.mbt`（`[Q08-C3-P1]`，按 `D-06` 输出 `AXIOM_Q08_PERCEUS:` 回显并通过 `200/400/600/800/1000/1200` 6 点等步长 RSS 曲线判定），建立 `src/README.mbt.md -> ../README.mbt.md` 并完善 `README.mbt.md`（`[Q08-C3-R1]` 含 `>= 5` 个 `@axiom` 门面 `mbt check` 块），跑通全套 12/12 契约、扩展 `--taboo-seeds 8` 与完整 `bash scripts/ci.sh`，提交检查点并将 `M-03` 标为 `待审`。

## 7. 估算与硬预算

- **预计总圈数 `C = 8`（Cycle 6 运行期复评修正；立项初值 `C = 10` 保留）**：
  - **立项初值依据（`C = 10`）**：依据 `Q-05`（`docs/axiom-activity-workflows/retro.md`：功能步均值 `14.5 min/步`，验收均值 `4.6 min/圈`，复评率 `0.00`）与 `Q-07`（`docs/axiom-schema-migration/retro.md`：功能步均值 `22.0 min/步`，修复步均值 `8.9 min/步`，验收均值 `9.4 min/圈`，复评率 `0.067`，复盘建议「功能步数 × 1.5–1.8 + 复评缓冲」），初估 `6` 功能圈 + `3` 对抗修复缓冲圈 + `1` 复评缓冲圈 = `10` 圈；
  - **Cycle 6 实测修正依据（`C = 8`）**：前 5 圈零返工全部一次通过（`M-01` 2 圈、`M-02` 2 圈、`M-03 Step 3.1` 1 圈；工作者均值 `12.3 min/步`、独立验收者均值 `4.8 min/圈`），第 6 圈为本次 `runReadmeCell` CLI 缺陷运行期复评，剩余预计 `1` 圈终验闭环（`Cycle 7`）+ `1` 圈可选修复缓冲 = **`8` 圈**；
  - 预计单步墙钟：工作者功能步 `12–22 min/步`、修复步 `8–12 min/步`；独立验收者常规圈 `5–8 min/圈`、里程碑闭环全量 `ci.sh` 圈 `8–14 min/圈`；独立评审 `4–6 min/轮`；
  - 下一次估算核对点：`M-03` Cycle 7 终验闭环。
- **硬预算（来自 Task 价值判断与安全红线，绝不随估算上调）**：
  - 付费外部 API / 云端调用上限：**`0`**（当前已用量：`0`）；
  - 本机宿主 `127.0.0.1:5432` 与非 `axiom` Docker 容器访问上限：**`0`**（当前已用量：`0`）；
  - 只读外部目录（`/Users/camus/Work/interqat/interaqt`、`/Users/camus/Work/fluxionlab/*`）与 `docs/axiom-roadmap/axiom-roadmap.md` 修改上限：**`0`**（当前已用量：`0`）。
