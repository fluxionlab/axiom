# 验收记录：axiom-schema-migration

> 由独立评审（立项通过时）初始化，后续每圈由独立验收者覆盖维护四个常设段落；末尾保留「工作者提案」供工作者填写。

## 未闭合缺陷

无（首次立项刚通过，尚未进入实现圈）。

## 根因与范围

无（基线提交 `78ffe42b1e7beeb16d3a26153004f1d3ba41bfe0` 上 `bash scripts/ci.sh` 全绿：`wasm-gc 10/10`、`native 238/238`、`js 238/238`；`check_q07_gates.mjs .` 基线 `11/11` 通过，仅保留 2 条范围外 `src/activity` 容器递归树既有注记）。

## 下一步要达成的结果

- **当前步**：`M-01 Step 1.1`（`M-01` 第 1/2 步；里程碑状态：`开放`）
- **要成立的不变量与输入范围**：
  1. **`src/runtime/` 纯增量向后兼容衔接层与 `_isDeleted_` 硬删除运行时契约（`D-01`、`REQ-08`）**：
     - `src/runtime/pkg.generated.mbti` 相对基线 `78ffe42b` 既有公开行零删除、零破坏性变更，且 `moon info` 与 `moon info --target js` 零分歧；
     - 新增 `SetupAcceptanceHook`（`async fn before_setup` / `after_setup`）、`SetupMode`（`Default`/`Install`/`Attach`）、`Controller::register_setup_hook`、`Controller::setup_with_mode` 及迁移编排窄访问器（`driver`/`resolved_handles`/`reset_scheduler`/`initialize_scheduler_only`）；未注册钩子时 `Controller::setup()` 保持 100% 既有行为；
     - `src/runtime` 对 `@core.hard_deletion_property_name`（`_isDeleted_`）计算返回真值时，能对实体宿主与关系宿主执行真实存储硬删除，并将真实存储删除、从属级联删除与 `Filtered*`/`Merged*` 视图退出事件传播到全部下游计算（不依赖实体/计算在 `Schema` 中的声明先后顺序），在 `--target native` 与 `--target js` 双后端上均通过单测验证。
  2. **`src/migration/` 规范清单与纯 MoonBit SHA-256 `modelHash`（`D-02`、`REQ-01`、`Q07-C1-M1`）**：
     - `src/migration/` 包遵循 DAG 依赖边界、Perceus 无可变引用环、零 FFI 与双后端零警告（`moon check --deny-warn --target native/js`）；
     - `_MigrationManifest_` 独立表持久化、规范键序 JSON 编码、纯 MoonBit SHA-256 确定性 `modelHash` 与 `generatorVersion == "1"` 校验覆盖实体、属性（含 `default_value` 与自定义 `PropertyType`）、关系与物理布局、`RealDictionary`、`Entity.identity`、`Entity.retention`、托管约束、`Filtered*`/`Merged*` 视图、全部 12 类 `ComputationSpec`（含 `StateMachine` 状态图拓扑与自定义配置/回调名）与 `ScopedSequence`；`native` 与 `js` 产出逐比特一致的哈希，任意语义字段变化必触发 `modelHash` 变化。
  3. **`setup` 兼容验收、声明式只读兼容与双库实时目录超集校验（`D-03`、`REQ-02`、`Q07-C1-A1`）**：
     - 在 SQLite 与真实 PostgreSQL（`127.0.0.1:55439`，严格使用 `axiom_test_<wt_hash>_<seq>` 独立库并在测试后清理）上均通过：`Install` 基线写入与半途失败指引（不误报 `MigrationBaselineError`）、非空无清单拦截 `MigrationBaselineError`、同哈希幂等 `Exact` 挂载、单跳不传递 `compatibleFrom` 的 `DeclaredCompatible` 只读挂载、`accept_model_hashes`（上限 2 个、禁与 `Install`/`Migrate` 组合）的 `Accepted` 挂载，以及逻辑模型 + 实时系统目录双重超集校验对缺失表/列、不兼容列类型、路径迁移与托管约束漂移一律抛出携带结构化明细的 `SchemaSupersetError`。
- **判定标准与完成条件**：
  - `node docs/axiom-schema-migration/reference/check_q07_gates.mjs .` 退出码 `0`（`failedCount = 0`, `unknownCount = 0`, `writeBoundary.violations = []`, `runtimeMbtiCompat.removedCount = 0`, `orphanDbsForWorktree = []`）；
  - `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract 1 --pkg src/migration` 中 `Q07-C1-M1` 与 `Q07-C1-A1` 在 `--target native` 和 `--target js` 均通过（`passedCount >= 2`、`unknownCount = 0`；未实现的 `Q07-C1-D1`/`Q07-C1-D2` 仍属 Step 1.2）；
  - `src/runtime/` 既有测试与新增 `_isDeleted_` 双后端测试（含实体、关系及声明逆序下的过滤视图下游聚合传播）全部通过，零回归；
  - 交付前完成至少 1 组坏真值自查（如篡改 `StateMachine` 转移或跳过超集列类型校验）确认必红后还原全绿，并在本步产生检查点提交及 `evidence/cycle-1/` 证据输出与末尾「工作者提案」（本步不标 `M-01` 为 `待审`，保持 `开放`）。
- **下一圈可二元判定的预期（`cycle 1`）**：
  1. `check_q07_gates.mjs .` 退出码 `0`（写边界、`.mbti` 零删除、DAG、Perceus 无环、PG 零孤儿库全过）；
  2. `check_q07_contracts.mjs . --contract 1 --pkg src/migration` 测得 `Q07-C1-M1` 与 `Q07-C1-A1` 在 `native` 与 `js` 双后端全部通过且 `unknownCount = 0`（`progress: 0 -> 2`）；
  3. `moon test --target native ./src/runtime` 与 `NODE_PATH="$PWD/node_modules" moon test --target js ./src/runtime` 零回归通过，且包含 `_isDeleted_` 实体/关系宿主硬删除与视图下游传播双后端测试。
- **预计投入**：工作者活动墙钟 `20–28 分钟`；独立验收者活动墙钟 `8–12 分钟`。

## 门禁

- **当前应红（本步结束后 `Q07-C1-M1` / `Q07-C1-A1` 转绿，`D1`/`D2` 留待 Step 1.2）**：
  - `node docs/axiom-schema-migration/reference/check_q07_contracts.mjs . --contract 1 --pkg src/migration`（Step 1.1 目标：`Q07-C1-M1`, `Q07-C1-A1` 通过、`unknownCount = 0`）
- **完成本步应绿**：
  - `node docs/axiom-schema-migration/reference/check_q07_gates.mjs .`
  - `moon fmt --check ./src`
  - `moon info ./src && moon info --target js ./src`（无跨后端 `.mbti` 漂移）
  - `moon check --deny-warn --target native ./src && moon check --deny-warn --target js ./src`
  - `moon test --target native ./src/runtime && NODE_PATH="$PWD/node_modules" moon test --target js ./src/runtime`
  - `moon test --target native ./src/migration && NODE_PATH="$PWD/node_modules" moon test --target js ./src/migration`
- **不得退化（既有基线）**：
  - `bash scripts/ci.sh`（本步可按「验收的范围」运行受影响包测试与静态/接口检查，准备标 `M-01` `待审` 时全量运行）

## 工作者提案

（待 `M-01 Step 1.1` 工作者填写）
