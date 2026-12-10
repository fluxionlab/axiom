```text
status: 立项中
design-round: 1/3
cycle: 0/6
current-milestone: M-01
milestones: 0/4
risks: 0/5
progress: q06_contract_gaps(down): 105
reentries: 0
next-step: 待评审
```

# Axiom v2 收尾整装、Activity 退役、统一门面与 Mesh 全景参考原型验收 — 设计文档

## 1. 背景与基线

- **任务起始 Git Revision**：`dd76a96`（`main...origin/main`，工作树干净，除本次新建任务目录 `docs/axiom-v2-mesh-archetype-and-facade/` 外无未提交代码改动）。
- **干净基线 CI 实测**（证据：`evidence/d0/baseline_ci.txt`）：
  - `bash scripts/ci.sh` 全量通过（耗时 `181s`，退出码 `0`）：
    - `[0/6]` Node `pg` 链接与隔离 PostgreSQL 容器 `axiom-pg-test`（`127.0.0.1:55439`）健康；
    - `[1/6]` `moon fmt --check` 通过；
    - `[2/6]` `moon info` + native/js `.mbti` 零漂移零分叉；
    - `[3/6]` `moon check --deny-warn --target native` & `--target js` 零警告通过；
    - `[4/6]` `src/core` `--target wasm-gc` `34/34` 测试通过；
    - `[5/6]` `moon test --target native` `466/466` 测试通过；
    - `[6/6]` `moon test --target js` `466/466` 测试通过。
- **立项前源码核验事实**（证据：`evidence/d0/c01_facade_activity_slice.txt`、`evidence/d0/c02_taboo_coverage_slice.txt`、`evidence/d0/c03_mesh_archetype_slice.txt`、`evidence/d0/perceus_baseline_rss.txt`、`evidence/d0/unit_costs_probe.txt`）：
  1. `src/activity/` 仍含 16 个文件，`src/moon.pkg` 导入 `fluxionlab/axiom/activity`，6 个活跃根包源码/测试文件（`src/facade.mbt`、`src/facade_test.mbt`、`src/full_stack_parity_e2e_test.mbt`、`src/declaration_taboo_fuzz_test.mbt`、`src/perceus_stress_test.mbt`、`src/moon.pkg`）及 `README.mbt.md` 存在对 `@activity` 的直接依赖。
  2. 7 个活跃子包（`core`、`driver`、`storage`、`runtime`、`computations`、`async_computations`、`migration`）共有 503 个顶层公开类型/Trait/值；其中 `src/facade.mbt` 尚缺 **47** 项（`computations` 12、`async_computations` 19、`migration` 16；`core`/`driver`/`storage`/`runtime` 缺口为 0）。
  3. `src/core/errors.mbt` 定义了 **21 个 `SchemaError` 变体**（含 10 个 Axiom v2 新增静态防御变体，且全部 21 变体在 `src/core/` 中均有活跃 `raise` 点）；当前 `src/declaration_taboo_fuzz_test.mbt` 仅覆盖其中 6 个变体，尚缺 15 个变体与 14 项 v2 静态防线锚点，且默认常驻 CI 种子仅为 `3`（低于 Q-06 共同约定的 `40`）。
  4. `src/mesh_reference_archetype_test.mbt` 尚未建立；`src/perceus_stress_test.mbt` 仍为 v1 + `Activity` 版本（基线实测 `AXIOM_PERCEUS_ITERS=200` `0.73s` / `17.1 MiB` RSS，`600` `2.14s` / `17.1 MiB` RSS，RSS 增长 `0 bytes`）。

## 2. 目标与完成定义

| 要求 | 对应核心目标 | 确立方式 |
|---|---|---|
| **REQ-01**（退役移除 `src/activity/`） | 核心目标 1（承重） | `C-01` 结构判定器（`dir:src/activity`、`import:src/moon.pkg`、`facade:src/facade.mbt`、`doc:README.mbt.md`、`scan:src/**` 全绿）+ `bash scripts/ci.sh` 全绿（含 `src/full_stack_parity_e2e_test.mbt` 升级为 v2 审批闭环后 SQLite/PG 四象限快照一致）。 |
| **REQ-02**（打磨 `@axiom` v2 统一门面与 `.mbti`） | 核心目标 1（承重） | `C-01` 结构判定器 7 子包 503 顶层公共符号 `fail=0, unknown=0` + `src/facade_test.mbt` 全绿 + `bash scripts/ci.sh` Step 2 native/js `.mbti` 零漂移零分叉。 |
| **REQ-03**（v2 声明期禁忌模糊矩阵） | 核心目标 2（承重） | `C-02` 结构判定器（21 `SchemaError` 变体 + 14 v2 锚点 `fail=0, unknown=0`）+ 常驻 CI 默认 40 种子及扩展 `AXIOM_TABOO_SEEDS=150` 在 `native`/`js` 双后端 0 失败 + 坏真值敏感性自检 100% 变红。 |
| **REQ-04**（`Mesh` 6 模块层级/`Lookup`/`KeyedProjection`/`Keyed GroupBy`/`LatestBy`） | 核心目标 3（承重） | `C-03` 结构判定器 + `src/mesh_reference_archetype_test.mbt` 在 `native`/`js` × SQLite/PostgreSQL 四象限全绿。 |
| **REQ-05**（`Mesh` `Decimal(18,4)` 账本/`CheckConstraint`/`RecordStateMachine` CAS/`ExternalProcess` + `_Outbox_` + `SKIP LOCKED` + 超时退费） | 核心目标 3（承重） | `C-03` 结构判定器 + `src/mesh_reference_archetype_test.mbt` 四象限全绿（含真实 PostgreSQL 多连接 `SKIP LOCKED` 零重复认领与 `RecordStateMachine` 并发 CAS `ConcurrencyConflict`）。 |
| **REQ-06**（`Mesh` 伴生封套、`Auto` 只读副本分流/自动升格、`@secret`/`erase_subject` 级联擦除、V1→V2 在线迁移） | 核心目标 3（承重） | `C-03` 结构判定器 + `src/mesh_reference_archetype_test.mbt` 四象限全绿。 |
| **REQ-07**（Perceus 原生 v2 零环内存压测） | 核心目标 3（承重） | `C-03` Perceus 4 项结构检查全绿 + `--target native` 上 `/usr/bin/time -l` 实测 `AXIOM_PERCEUS_ITERS=200` 与 `600` 满足有界 RSS 判定公式 `RSS(600) <= RSS(200) * 1.15 + 4 MiB` 且输出 `AXIOM_V2_PERCEUS:iters=600`。 |
| **REQ-08**（`README.mbt.md` 与 `docs/agent-project-profile.md` 收口 + 全仓 CI） | 核心目标 1（承重） | `README.mbt.md`（符号链接 `src/README.mbt.md` 有效）全部 `mbt check` 块在 `native`/`js` 通过 + `docs/agent-project-profile.md` 更新反映 `src/activity/` 已正式退役 + `bash scripts/ci.sh` 退出码 `0`。 |

- **完成定义**：全部 3 份核心目标验收契约（`C-01`、`C-02`、`C-03`）通过，进度量 `q06_contract_gaps` 归 `0`，全部 5 条风险（`R-01..R-05`）状态为 `已退休`，全部 4 个里程碑（`M-01..M-04`）经独立验收者签发 `已完成`，且全仓 `bash scripts/ci.sh` 在干净克隆上退出码 `0`。

## 3. 决定登记

- **`D-01`（`src/activity/` 退役与既有根包测试平滑迁移策略）**：
  - **结论**：直接删除 `src/activity/`（16 文件）并从 `src/moon.pkg` 与 `src/facade.mbt` 移除全部 `@activity` 依赖；对受影响的 5 份根包测试/文档按语义等价替换：① `src/facade_test.mbt` 将原 Activity 段替换为 7 子包完整 v2 门面黑盒测试（`Schema::compile`、`Lookup`、`KeyedProjection`、`RecordStateMachine`、`OutboxEngine`、`ScheduledTriggerEngine`、`ExternalProcessEngine`、`MigrationEngine`）；② `src/full_stack_parity_e2e_test.mbt` 将原 `RiskApprovalFlow` Activity 段升级为 `RecordStateMachine` + `ExternalProcess` 审批流并保留其余全部 SQLite/PostgreSQL 四象限快照对账；③ `src/declaration_taboo_fuzz_test.mbt` 移除旧 Category 6 Activity 禁忌与孪生（由 `M-02` 全面扩展为 v2 禁忌矩阵）；④ `src/perceus_stress_test.mbt` 在 `M-01` 先解除 Activity 依赖保持编译通过，在 `M-04` 全面升级为 v2 全组件压测；⑤ `README.mbt.md` 将第 4 节旧 `Activity` 示例替换为 Axiom v2 Open Schema + `ExternalProcess` / `_Outbox_` 示例，并在 `M-04` 做最终润色。保留 `src/core/errors.mbt` 中 `is_valid_namespaced_identifier` 行为不变（供 `merged_and_downstream_freeze_test.mbt` 继续验证），仅更新过时注释。
  - **理由**：移除 `src/activity/` 后上述文件存在编译期硬耦合，必须在 `M-01.1` 一次原子收敛以保证每步检查点均通过 `bash scripts/ci.sh`。
  - **证据位置**：`evidence/d0/c01_facade_activity_slice.txt`（精确列出全部 6 个活跃引用文件）。
  - **被否替代方案**：先保留空壳 `src/activity/` 过渡或删除 `full_stack_parity_e2e_test.mbt`（前者违背 Q-06 正式退役要求，后者破坏既有四象限全栈回归防线）。
  - **返工后果**：若遗漏替换导致四象限快照断言退化，仅需在 `M-01` 内修复，不波及下游。

- **`D-02`（`@axiom` v2 统一门面 100% 重导出与 `NodeId` 兼容策略）**：
  - **结论**：`src/facade.mbt` 通过 `pub using @<subpkg> { ... }` 补全 7 个活跃子包全部 47 个缺失顶层公开类型/Trait/值；同时既保留既有兼容别名 `pub type ComputationNodeId = @runtime.NodeId`，又直接通过 `pub using @runtime { type NodeId }` 暴露 `NodeId`（移除 `ActivityNodeId` 后零冲突）。
  - **理由**：兼顾既有调用方（`src/facade_test.mbt` 等使用 `ComputationNodeId`）与新用户直接以 `@axiom.NodeId` 使用的人体工学。
  - **证据位置**：`evidence/d0/c01_facade_activity_slice.txt`、`src/facade.mbt`。
  - **被否替代方案**：只挑选部分子集重导出（易导致下游 `Mesh` 原型绕过 `@axiom` 直引子包，破坏单一门面契约）。
  - **返工后果**：若某两子包存在顶层同名标识符碰撞，在 `M-01.1` 经 `moon check` 立即暴露并以显式语义别名化解。

- **`D-03`（`declaration_taboo_fuzz` 全面覆盖 21 `SchemaError` 变体与 v2 声明期防线）**：
  - **结论**：以 `src/core/errors.mbt` 的全部 21 个 `SchemaError` 变体与 Q-06 明确列出的 v2 静态防线为权威人口，在 `src/declaration_taboo_fuzz_test.mbt` 保留原有 36 个非 Activity 禁忌 + 5 个合法孪生，新增至少 3 个 v2 禁忌类别（Open Schema 与 Fail-Closed / 单一写者 / 跨模块环路；四族标注冲突与 `Decimal`/`CheckConstraint`/`IndexSpec` 防线；v2 新算子 `KeyEquiJoin`/`Lookup`/`KeyedProjection`/`RecordStateMachine`/`OutboxSpec`/`ScheduledTriggerSpec`/`ExternalProcessSpec` 声明禁忌）及对应合法孪生（特别包含同宿主 `RecordStateMachine` + `ExternalProcessSpec` 协同管辖 `state_property` 合法特例），将默认 CI 种子数设为 `40`（`AXIOM_TABOO_SEEDS` 可覆盖为 `150`），并扩展坏真值敏感性自检覆盖新增 v2 禁忌单元。
  - **理由**：`evidence/d0/unit_costs_probe.txt` 实测 5 种子仅需 `0.07s` native / `0.30s` js，升级至 40 种子常驻 CI 总耗时 `< 4s`，完全满足快速 CI 与高覆盖双重目标。
  - **证据位置**：`evidence/d0/c02_taboo_coverage_slice.txt`、`evidence/d0/unit_costs_probe.txt`。
  - **被否替代方案**：新建独立文件而丢弃原 36 个 v1 禁忌单元（会丢失旧约束在随机外围 Schema 中的回归保护）。
  - **返工后果**：若随机组合暴露 `src/core/` 某项防线漏报，按范围判定直接修复 `src/core/` 并通过 `wasm-gc` 测试。

- **`D-04`（`Mesh` 6 模块全景参考原型架构与四象限执行组织）**：
  - **结论**：新建 `src/mesh_reference_archetype_test.mbt`，严格仅调用 `@axiom.*`（禁止直引任何内部子包），将业务模型拆分为 6 个纯函数构造的独立 `SchemaModule`（零跨模块变量写入、零 `.resolve` 偷写、零猴子补丁）：
    1. `account_mod`：`User`（含 `@sensitivity(Secret)` `api_key_hash`、`@sensitivity(Pii("User", "id"))` `email` / `display_name`）、`Workspace`、`CreateUser` / `CreateWorkspace` 交互；
    2. `workspace_drive_mod`：`DriveNode`（自关联 `parent_id` 支持无限层级 `HierarchyMatch` 与子树锁、`current_version_id` 指针、多列 `Lookup` 投影 `display_duration_ms`/`display_mime`/`transcript_summary`）、`DriveVersion`、外部绑定跨模块无 `Relation` `Keyed GroupBy` `Workspace.used_bytes` 与 `LatestBy` `Workspace.last_active_at`；
    3. `project_index_mod`：`Project`、`TimelineClip`、`AudioTrackClip`、多源合流自然键 `(project_id, drive_node_id)` `KeyedProjection` `ProjectMaterialIndex`、`Auto` `ReadConsistency::Replica` `GetProject` 交互（先验证零 `_Interaction_` 写库 + `read_replica_driver` 路由，再通过追加 `ComputationBinding` 计数自动升格落库）；
    4. `billing_ledger_mod`：`CreditBalance`（`Decimal(18, 4)` `available` / `reserved`，受 `CheckConstraint(available >= 0 AND reserved >= 0)` 守护）、`CreditReservation`（`RecordStateMachine` 多列原子状态/版本/围栏流转与数据库级 CAS 并发竞争）、跨模块 `PolicyBinding` `AND` 策略收紧；
    5. `media_lro_mod`：`MediaJob`（`RecordStateMachine` 与 `ExternalProcessSpec` 合法协同管辖 `status` + 独占 `attempt_fence` + `timeout_ms` + 同事务 `_Outbox_` + `_ScheduledTrigger_`；结算时关联账本积分实结或超时退费）；
    6. `canvas_companion_mod`：`CanvasSnapshot`（`@storageMode(ExternalBlobRef(max_inline_bytes=256))` 大文档卸载）、`CanvasOpReceipt`（`ScopedSequence` 批量区间取号 `reserve_sequence_range` + SQL 窗口级 `Retention::Cap` + `>8KB` 哈希幂等键）。
    全部场景经共享测试运行函数在 SQLite 与真实 PostgreSQL（`@axiom.with_isolated_pg_db`）上各跑一遍（PG 额外执行双连接 `SKIP LOCKED` 认领与 `RecordStateMachine` 双连接并发 CAS 竞争），并附 V1→V2 在线模块化迁移验证（新增外部绑定、Pass 5 自动索引、事实列转派生列 `ComputationTakeover`、小 `batch_size` Keyset 分批回填）。
  - **理由**：完整复现 `docs/architecture/interaqt-mesh-practice-review.md` 与 Q-06 正文全部 6 模块业务语义，同时保持每个模块自包含清晰可读，便于在 `M-03.1` 与 `M-03.2` 分两步渐进交付。
  - **证据位置**：Q-06 正文、`src/core/open_schema.mbt`、`src/core/ports.mbt`、`src/core/annotations.mbt`。
  - **被否替代方案**：把 6 个场景拆成 6 个互不关联的小 Schema（无法验证跨模块 Open Schema 闭合编译、跨模块 `AND` 策略、跨表 `erase_subject` 级联与多模块 V1→V2 迁移）。
  - **返工后果**：若某跨层组合（如 `ExternalProcess` 结算联动 `Decimal` 账本或 `erase_subject` 级联 `Lookup`/`KeyedProjection`）在真实 PG 暴露底层子包缺陷，按范围判定直接修复对应子包并补回归单测。

- **`D-05`（Perceus 原生零环压测与外部 RSS 曲线判定口径）**：
  - **结论**：将 `src/perceus_stress_test.mbt` 升级为完整 Axiom v2 生命周期高频压测（每轮构造多模块 `Schema::compile` → `CompiledSchemaPlan` → `SqliteDriver::open_memory()` → `Controller` + `Lookup` + `KeyedProjection` + `RecordStateMachine` + `OutboxEngine` + `ScheduledTriggerEngine` + `ExternalProcessEngine` + `MigrationEngine` → 执行多笔派发/结算/触发/擦除 → `close_driver`），打印结构化标记 `AXIOM_V2_PERCEUS:iters=<N>,dispatches=<D>`；在 `--target native` 上通过 `/usr/bin/time -l moon test --target native src/perceus_stress_test.mbt` 实测 `AXIOM_PERCEUS_ITERS=200` 与 `600`（3 倍负载窗口），要求 `RSS(600) <= RSS(200) * 1.15 + 4 MiB`（`4194304` 字节）。
  - **理由**：`evidence/d0/perceus_baseline_rss.txt` 已实证 `moon test --target native src/perceus_stress_test.mbt` 在本机 `/usr/bin/time -l` 下可稳定观测 200 vs 600 迭代 RSS（基线增长 0 字节），`15% + 4 MiB` 容差既吸收 OS 页分配抖动又能在存在线性引用环泄漏时（3 倍迭代带来线性增长）明确失败。
  - **证据位置**：`evidence/d0/perceus_baseline_rss.txt`。
  - **被否替代方案**：仅在测试内部跑完 200 次而不做多窗口外部 RSS 采样（无法观测静默 Perceus 引用环泄漏）。
  - **返工后果**：若 600 迭代出现线性 RSS 上涨，需排查 v2 引擎注册钩子或计划对象中的闭合环并修复后复测。

## 4. 风险清单

| 编号 | 不确定的量 | 依赖它的决定 | 消除方式与预设分支 | 状态 |
|---|---|---|---|---|
| **R-01** | `src/activity/` 退役后，既有根包测试（尤以 `full_stack_parity_e2e_test.mbt` SQLite/PG 快照对账为甚）解除 `@activity` 耦合是否引入既有非 Activity 语义回归 | `D-01` | 在 `M-01.1` 移除 `src/activity/` 并迁移全部 6 个活跃文件后跑通完整 `bash scripts/ci.sh`；若快照对账出现偏差，直接修复迁移逻辑，绝不删减既有非 Activity 断言。 | 开放（`M-01` 退休） |
| **R-02** | 7 个活跃子包全部 503 个顶层公开符号通过 `pub using` 重导出至 `src/facade.mbt` 时是否存在跨子包标识符命名冲突或 native/js `.mbti` 分叉 | `D-02` | 在 `M-01.1` 补全全部 47 项后立即运行 `moon info && moon fmt`、`check_facade_and_activity.mjs` 与 `bash scripts/ci.sh`；若存在重名，采用显式语义前缀别名并在 `check_facade_and_activity.mjs` 的 `facadeAliases` 登记。 | 开放（`M-01` 退休） |
| **R-03** | `Schema::compile` 全部 21 个 `SchemaError` 变体与 v2 声明期防线在 150 种子随机合法外围 Schema 嵌套下是否存在校验漏报或变体误分类 | `D-03` | 在 `M-02.1` 运行 `AXIOM_TABOO_SEEDS=150` 双后端 + 坏真值自检；若暴露 `src/core/` 真实防线缺口，直接根因修复 `src/core/` 并通过 `wasm-gc` 测试。 | 开放（`M-02` 退休） |
| **R-04** | `Mesh` 6 模块全景同图组合（`HierarchyMatch` 子树锁 + `Lookup` + 多源 `KeyedProjection` + `Decimal` `CheckConstraint` + `RecordStateMachine` + `ExternalProcess` + `read_replica_driver` + `erase_subject` 级联 + V1→V2 迁移）在 SQLite 与真实 PostgreSQL 四象限中是否暴露跨子包集成边界缺陷 | `D-04` | 分两步在 `M-03.1`（闭环 1–2）与 `M-03.2`（闭环 3–4 与迁移）实跑 SQLite + 真实 PostgreSQL 四象限；暴露任何跨子包根因缺陷均在本任务范围内直接修复对应子包并补回归单测。 | 开放（`M-03` 退休） |
| **R-05** | Axiom v2 新增引擎（`OutboxEngine`、`ScheduledTriggerEngine`、`ExternalProcessEngine`、`CompiledSchemaPlan`、新 IVM 句柄）挂入 `Controller` 在 `--target native` 高频创建-派发-销毁循环下是否存在隐藏 Perceus 引用环泄漏 | `D-05` | 在 `M-04.1` 执行 `AXIOM_PERCEUS_ITERS=200` 与 `600` 多窗口 `/usr/bin/time -l` RSS 曲线采样；若超阈值则定位并打破引用环（改用索引/句柄解耦或显式注销）后复测。 | 开放（`M-04` 退休） |

## 5. 验收契约

### 契约 `C-01`（对应核心目标 1：`Activity` 退役、`@axiom` v2 门面完备性与文档/CI 门禁）

- **人口的权威来源**：
  1. 7 个活跃子包的自动生成接口清单 `src/{core,driver,storage,runtime,computations,async_computations,migration}/pkg.generated.mbti` 中全部顶层 `pub` 类型、Trait 与函数/常量声明；
  2. 仓库 `src/` 全部活跃 `.mbt` / `moon.pkg` 文件与 `README.mbt.md`（由可执行结构判定器 `reference/check_facade_and_activity.mjs` 全量遍历派生）。
- **信任基**：MoonBit 1.0 编译器（`moon info`、`moon check --deny-warn`、`moon test`、`moon fmt --check`）及仓库现有 `scripts/ci.sh` 门禁。
- **未知即失败**：`reference/check_facade_and_activity.mjs` 对无法归类的 `pub` 声明行显式判为 `unknown` 并以非零码退出（已在 `d0` 负向资格化探针验证）。
- **残余容忍**：**0**（`fail = 0`、`unknown = 0`、编译警告 = `0`、native/js `.mbti` 分叉 = `0`）。
- **资格化方式**：已在 `d0` 实跑真实基线（自然报 `fail=52`、退出码 `1`）并向临时 `.mbti` 注入非法声明行 `pub mystery_keyword FooBar` 实证 `unknown` 分支捕获 `unknown: 1, EXIT=1`（证据：`evidence/d0/oracle_qualification.txt`）。
- **一次真实切片运行**（`d0` 全量扫描 508 成员，证据：`evidence/d0/c01_facade_activity_slice.txt`）：
  - 实际处理成员数：`508`（5 项 Activity 退役检查 + 503 个顶层公开符号）
  - 计数：`pass = 456`，`fail = 52`（5 项 Activity 残留 + 47 项缺失门面符号），`unknown = 0`
  - 实测单位成本：中位 `0.0145 ms/成员`（508 样本）；配合 `bash scripts/ci.sh` 全仓校验单次 `181s`。

### 契约 `C-02`（对应核心目标 2：v2 声明期禁忌组合模糊防御矩阵）

- **人口的权威来源**：
  1. `src/core/errors.mbt` 中 `pub(all) suberror SchemaError` 声明的全部 **21 个变体**（由 `reference/check_schema_error_coverage.mjs` 直接解析源码 AST/枚举体派生）；
  2. Q-06 正文明确列出的 **14 项 v2 声明期静态防线与种子门禁锚点**（含 0 残留 Activity 禁忌与默认种子 `>= 40`）。
- **信任基**：MoonBit 1.0 运行时（`native` + `js`）、确定性 `mulberry32` PRNG，以及 `src/declaration_taboo_fuzz_test.mbt` 内置坏真值故障注入自检。
- **未知即失败**：`check_schema_error_coverage.mjs` 解析 `SchemaError` 枚举体遇未识别行立即以 `[UNKNOWN]` 退出码 `2` 失败；运行时任何未按预期报错或报错变体不匹配的禁忌单元均立即记失败并打印精确 `seed` 与 `cell_name`。
- **残余容忍**：**0**（21/21 `SchemaError` 变体覆盖、14/14 v2 锚点全绿、常驻 CI `40` 种子与扩展 `150` 种子在 `native`/`js` 双后端 `0` 失败、坏真值故障注入 `100%` 变红）。
- **资格化方式**：静态判定器在 `d0` 基线自然报 `fail=29, EXIT=1`；运行时模糊测试自带坏真值注入自检（`WrongErrorFamily`、`SilentlyAccepted`、`BrokenLegalTwin` 等），`M-02` 须扩展覆盖新增 v2 禁忌单元并实证 100% 变红。
- **一次真实切片运行**（`d0` 静态扫描 35 成员 + `AXIOM_TABOO_SEEDS=5` 双后端运行，证据：`evidence/d0/c02_taboo_coverage_slice.txt`、`evidence/d0/unit_costs_probe.txt`）：
  - 实际处理成员数：静态 `35`（21 变体 + 14 锚点），动态切片 `5` 种子 × 48 单元 = `240` 场景
  - 静态计数：`pass = 6`，`fail = 29`，`unknown = 0`
  - 实测单位成本：静态中位 `0.0356 ms/成员`（35 样本）；动态 `native` `0.014 s/种子`、`js` `0.060 s/种子`（预计 40 种子全量 `< 4s`，150 种子 `< 15s`）。

### 契约 `C-03`（对应核心目标 3：`Mesh` 6 模块全景参考原型四象限闭环与 Perceus 原生零环稳定性）

- **人口的权威来源**：
  1. Q-06 正文规定的 6 个独立 `SchemaModule`（`account_mod`、`workspace_drive_mod`、`project_index_mod`、`billing_ledger_mod`、`media_lro_mod`、`canvas_companion_mod`）、14 项全景业务闭环/纯门面纪律锚点与 4 项 Perceus v2 压测锚点（共 24 项，由 `reference/check_mesh_archetype_contracts.mjs` 派生检查）；
  2. 动态四象限矩阵：`{native, js} × {SQLite, 真实 PostgreSQL 127.0.0.1:55439}`，以及 `--target native` 多窗口 RSS 曲线（`200` vs `600` 迭代）。
- **信任基**：SQLite（`-lsqlite3` / `node:sqlite`）、隔离 PostgreSQL 容器 `axiom-pg-test`（`127.0.0.1:55439` via `@axiom.with_isolated_pg_db`）、macOS `/usr/bin/time -l` 内核 `getrusage` RSS 统计及 `scripts/ci.sh`。
- **未知即失败**：`check_mesh_archetype_contracts.mjs` 与 `count_progress.mjs` 对缺失文件、未识别输出或未通过断言均判失败；四象限任一象限或任一闭环不变量失败即整体失败。
- **残余容忍**：**0**（24/24 结构项全绿、四象限 `native`/`js` × SQLite/PostgreSQL 全绿、`RSS(600) <= RSS(200) * 1.15 + 4 MiB`）。
- **资格化方式**：静态判定器在 `d0` 基线自然报 `fail=24, EXIT=1`；动态四象限验证在真实数据库事务与真实 PG 多连接并发下运行（无替身 mock）；Perceus 压测在真实 `--target native` 进程下由内核 `/usr/bin/time -l` 采样。
- **一次真实切片运行**（`d0` 静态扫描 24 成员 + 原生 Perceus 200 vs 600 迭代基线，证据：`evidence/d0/c03_mesh_archetype_slice.txt`、`evidence/d0/perceus_baseline_rss.txt`）：
  - 实际处理成员数：静态 `24` 项；Perceus 基线切片 `200` + `600` 迭代
  - 静态计数：`pass = 0`，`fail = 24`，`unknown = 0`
  - 实测单位成本：静态中位 `0.0005 ms/成员`（24 样本）；Perceus 原生基线 `3.6 ms/迭代`（200 迭代 `0.73s` / `17.1 MiB` RSS；600 迭代 `2.14s` / `17.1 MiB` RSS）。

## 6. 圈计划

| 里程碑 | 状态 | 覆盖要求 | 前置 | 退休风险 | 进度量变化预期 | 估算圈数及依据 | 步划分与可观察结果 / 量反映不了的完成条件 |
|---|---|---|---|---|---|---|---|
| **M-01**（竖切主干：`Activity` 退役与 `@axiom` v2 统一门面完备） | `开放` | `REQ-01`、`REQ-02`（及 `README.mbt.md` 去 Activity） | 无 | `R-01`、`R-02` | `q06_contract_gaps`: `105 -> 53`（`C-01`: `52 -> 0`） | `1–2` 圈（参照 Q-05 实测均值 `17.8 min/步` + `6.7 min/圈` 验收；本步跨 7 文件原子重构，预留 0–1 次续修） | **步 `M-01.1`**：删除 `src/activity/`，清理 `src/moon.pkg` 与 `src/core/errors.mbt` 注释；补全 `src/facade.mbt` 47 项 v2 符号并保留 `ComputationNodeId` 同时暴露 `NodeId`；迁移 `src/facade_test.mbt`、`src/full_stack_parity_e2e_test.mbt`（升级为 `RecordStateMachine` + `ExternalProcess` 保持四象限对账）、`src/declaration_taboo_fuzz_test.mbt`、`src/perceus_stress_test.mbt`、`README.mbt.md`；运行 `moon info && moon fmt`。**量外完成条件**：`bash scripts/ci.sh` 全绿且 native/js `.mbti` 零分叉。 |
| **M-02**（v2 声明期禁忌组合模糊防御矩阵） | `开放` | `REQ-03` | `M-01` | `R-03` | `q06_contract_gaps`: `53 -> 24`（`C-02`: `29 -> 0`） | `1` 圈（单文件扩展 + 双后端 150 种子运行 `< 15s`） | **步 `M-02.1`**：扩展 `src/declaration_taboo_fuzz_test.mbt` 覆盖全部 21 `SchemaError` 变体与 Q-06 全部 v2 静态防线及对应合法孪生（含 `RecordStateMachine` + `ExternalProcessSpec` 同宿主合法协同），默认 CI 种子升级至 `40`，扩展坏真值敏感性自检。**量外完成条件**：`AXIOM_TABOO_SEEDS=150` 在 `native` 与 `js` 双后端 0 失败，坏真值注入 100% 变红，`bash scripts/ci.sh` 全绿。 |
| **M-03**（`Mesh` 6 模块全景参考原型四象限闭环） | `开放` | `REQ-04`、`REQ-05`、`REQ-06` | `M-01`、`M-02` | `R-04` | `q06_contract_gaps`: `24 -> 4`（`C-03` Mesh 20 项清零） | `2–3` 圈（拆 2 步，预留 0–1 圈跨子包集成缺陷修复） | **步 `M-03.1`**：建立 `src/mesh_reference_archetype_test.mbt` 6 模块（`account_mod`、`workspace_drive_mod`、`project_index_mod`、`billing_ledger_mod`、`media_lro_mod`、`canvas_companion_mod`）闭合编译 + 闭环 1（`HierarchyMatch` 子树锁、`Lookup`、`KeyedProjection` 多源重数、`Keyed GroupBy` / `LatestBy`）与闭环 2（`Decimal(18,4)` + `CheckConstraint` + `RecordStateMachine` 多列原子与 PG 并发 CAS），四象限全绿。<br>**步 `M-03.2`**：补齐闭环 3（`ExternalProcess` + 同事务 `_Outbox_` + PG 多连接 `SKIP LOCKED` + `StaleAttemptIgnored` + `drain_due_triggers` 超时退费）与闭环 4（`ExternalBlobRef` + `ScopedSequence` 区间取号 + SQL 窗口 `Retention::Cap` + `>8KB` 幂等键 + `Auto` 只读副本分流与自动升格 + `@secret` 脱敏 + `erase_subject` 跨表级联擦除 + V1→V2 在线模块化迁移与小 `batch_size` Keyset 回填），四象限全绿。**量外完成条件**：零 `.resolve` 偷写、零循环依赖、四象限 SQLite/PG 全部断言通过。 |
| **M-04**（Perceus v2 原生压测、文档终态收口与全矩阵总验） | `开放` | `REQ-07`、`REQ-08` | `M-03` | `R-05` | `q06_contract_gaps`: `4 -> 0`（`C-01/02/03` 全部 `0` 缺口） | `1` 圈（含全量终态复验） | **步 `M-04.1`**：升级 `src/perceus_stress_test.mbt` 为 Axiom v2 全组件高频压测并实测 `AXIOM_PERCEUS_ITERS=200` vs `600` 原生 RSS 曲线；润色 `README.mbt.md`（保持 `src/README.mbt.md` 符号链接有效）展现完整 v2 核心范式；同步更新 `docs/agent-project-profile.md` 反映 `src/activity/` 已正式退役；全仓通过 `bash scripts/ci.sh`、`AXIOM_TABOO_SEEDS=150` 双后端与全部 3 份结构判定器。**量外完成条件**：`RSS(600) <= RSS(200) * 1.15 + 4 MiB`、`docs/agent-project-profile.md` 与 7 子包终态一致、干净克隆全量 `bash scripts/ci.sh` 退出码 `0`。 |

- **各里程碑验收命令**：
  - `M-01`：`node docs/axiom-v2-mesh-archetype-and-facade/reference/check_facade_and_activity.mjs` + `bash scripts/ci.sh`
  - `M-02`：`node docs/axiom-v2-mesh-archetype-and-facade/reference/check_schema_error_coverage.mjs` + `AXIOM_TABOO_SEEDS=150 moon test --target native src/declaration_taboo_fuzz_test.mbt` + `AXIOM_TABOO_SEEDS=150 NODE_PATH="$PWD/node_modules" moon test --target js src/declaration_taboo_fuzz_test.mbt` + `bash scripts/ci.sh`
  - `M-03`：`node docs/axiom-v2-mesh-archetype-and-facade/reference/check_mesh_archetype_contracts.mjs`（Mesh 20 项）+ `moon test --target native src/mesh_reference_archetype_test.mbt` + `NODE_PATH="$PWD/node_modules" moon test --target js src/mesh_reference_archetype_test.mbt` + `bash scripts/ci.sh`
  - `M-04`：`node docs/axiom-v2-mesh-archetype-and-facade/reference/count_progress.mjs` + `AXIOM_PERCEUS_ITERS=200` & `600` `/usr/bin/time -l moon test --target native src/perceus_stress_test.mbt` + `AXIOM_TABOO_SEEDS=150` 双后端 + `bash scripts/ci.sh`

## 7. 估算与硬预算

- **预计总圈数 `C = 6`**：
  - 依据：全任务共 5 个计划步（`M-01.1`、`M-02.1`、`M-03.1`、`M-03.2`、`M-04.1`），按本项目前序任务 `Q-05`（`docs/axiom-v2-modular-migration-engine/retro.md`）实测单位成本参考——工作者首发 `17.8 min/步`、续修 `6.0 min/次`、独立验收 `6.7 min/圈`（常规圈 `5.5 min`、终态全仓圈 `10.0 min`）、立项评审 `4.0 min/次`、复评率 `0%`。
  - 5 个计划步 + 预留 1 圈用于跨子包集成或对抗探针续修，预计总圈数 `C = 6`，预计总活动墙钟约 `140–170 min`。
  - 假设与下一次核对点：假设 `M-03` 6 模块同图组合暴露的跨子包缺陷 `<= 2` 项且可局部根因修复；在 `M-03.1` 验收结束时（约第 3–4 圈）复核实际步耗时与缺陷数以决定是否修正 `C`。
- **硬预算（独立于估算，不可上调）**：
  - **付费外部调用上限**：`0`（来源：Task「价值判断」与队列共同约定第 5 条；当前已用量：`0`）。
  - **外部环境红线**：严禁触碰宿主机 PostgreSQL `127.0.0.1:5432` 或外部只读仓库（来源：Task「项目画像」与 `AGENTS.md`）。
  - **无额外时间/圈数硬限额**（来源：Task 与队列文档未设定墙钟或圈数硬上限）。
