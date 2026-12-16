# 验收记录：Axiom v2.1 声明式准入、Mealy 状态机代数闭合与托管运行时（Q-02）

## 未闭合缺陷

无（首次立项评审 `d=1` 刚通过，进入 `M-01-S1`）。

## 根因与范围

- 基线提交：`d7c99f55754c75939ce1340fa59e6b94f6423883`（`bash scripts/ci.sh` 全绿：`wasm-gc` `48/48`、`native` `531/531`、`js` `530/530`）。
- 本步归属里程碑 `M-01`（核心目标 1 竖切片，范围：`REQ-01`、`REQ-02`；`REQ-03` 留待 `M-01-S2`）。

## 下一步要达成的结果

- **目标步**：`M-01-S1`（里程碑 `M-01` 第一步，覆盖 `REQ-01` 与 `REQ-02`，依设计决定 `D-01`、`D-02` 及契约 `C-01` 执行）。
- **必须成立的不变量与完成条件**：
  1. **`REQ-01`（B1 全覆盖 `RecordReader`）**：
     - `src/runtime` 定义并导出 `pub(open) trait RecordReader`（覆盖 `find_one`、`find_records`、`find_page`、`find_relations`、`count`、`aggregate`、`get_global_value`、`now_ms`）及泛型便利包装函数，并在 `src/facade.mbt` 重导出 `trait RecordReader` 与便利包装函数；
     - `BusinessTransactionScope` 补齐 `now_ms`，根包 `ManagedRuntime` 补齐 `find_records`、`find_page`、`find_relations`、`aggregate`、`get_global_value`、`now_ms`；
     - 8 个指定类型（`Controller`、`ManagedRuntime`、`ConditionCheckContext`、`ActionWriteContext`、`AfterDispatchContext`、`BusinessTransactionScope`、`SideEffectContext`、`PostCommitContext`）全部声明 `pub impl RecordReader`（可从 `src/runtime/pkg.generated.mbti` 与 `src/pkg.generated.mbti` 核对），且原有带默认参数的固有方法 100% 向后兼容；
     - 根包黑盒回归测试同时通过泛型 `async fn[R : @axiom.RecordReader]` 与 Trait 对象 `&@axiom.RecordReader` 在 SQLite 与真实 PostgreSQL（`127.0.0.1:55439`）双库驱动全部 8 个类型并验证结果一致；
     - 严守架构红线：绝不在 `ConditionCheckContext` / `ActionWriteContext` / `AfterDispatchContext` 开放 `NestedDispatch`。
  2. **`REQ-02`（结构化准入决策与动作领域拒绝）**：
     - `@core.Condition` 支持可选 `violation_code : String?`（默认 `None`）；`MigrationManifest` 仅在非 `None` 时输出 `"violation_code"`，确保 `AXIOM_Q06_SNAPSHOT` 既有哈希零漂移且设置非空 `violation_code` 时 manifest 哈希确定性变化；
     - `src/runtime` 导出 `PolicyDecision`（`Allow | Deny(code~, status_hint~, reason~, params~)`）与 `Controller::register_policy_condition`（保留 `register_condition` 无损兼容），并在 `src/facade.mbt` 重导出；
     - `RuntimeError::AdmissionDenied` 携带可选结构化诊断字段 `code`、`status_hint`、`params`（声明式 `predicate` 或 `register_condition` 返回 `false` 自动带入 `cond.violation_code`；`register_policy_condition` 返回 `Deny` 透传结构化字段且空 `code` 回退 `cond.violation_code`），同时保持 `Conditions::And` / `Conditions::Or` 短路回退与 `Conditions::Not` 取反布尔组合语义正确（参考评审账本 `N-01`）；
     - `RuntimeError::ActionRejected`（含 `code`、`message`、`status_hint`、`retryable`、`params`）与 `ActionWriteContext::reject(...)` 生效，在 `Controller::dispatch` 与 `BusinessTransactionScope::dispatch` 中均不被降级为 `ActionFailed`，且触发事务/`SAVEPOINT` 回滚；
     - `AdmissionDenied` 与 `ActionRejected` 的 `reason` / `message` / `params` 均经过 `@secret` / `SecretPii` 脱敏管道，负向控制验证敏感值绝不泄露；
     - 既有业务与正控契约测试零删减通过（包内 3 处既有 `AdmissionDenied` 测试构造点按新签名同步适配）。
  3. **接口卫生与检查点**：
     - 运行 `moon info && moon fmt`，确认 `native`/`js` `.mbti` 零漂移零分叉，`src/core` 通过 `--target wasm-gc`，受影响包双目标（`native` + `js`）全绿，检查点提交推送至 `origin axiom-v21-mealy-algebra-and-managed-runtime`（不改动 `M-01` 状态为 `待审`，因 `M-01-S2` 尚待完成）。
- **下一圈（Cycle 1）可二元判定的预期**：
  1. 8 个目标类型全部在 `.mbti` 中导出 `pub impl RecordReader` 且根包双库测试通过 `[R : @axiom.RecordReader]` 与 `&@axiom.RecordReader` 驱动全部 8 个类型并零破坏既有调用。
  2. `Condition.violation_code`、`PolicyDecision`（含 `And`/`Or`/`Not` 组合与 `register_condition` 兼容）、结构化 `AdmissionDenied` 与 `ActionRejected`（含 `@secret` 脱敏负控与 `MigrationManifest` 非默认编码 / `AXIOM_Q06_SNAPSHOT` 零哈希漂移）在 SQLite 与真实 PostgreSQL、`native` 与 `js`（`src/core` 含 `wasm-gc`）全绿。
  3. 仅推进 `M-01-S1`（未越界提前改动 `M-02`/`M-03`），形成干净检查点提交且未删减任何既有断言。
- **预计投入**：工作者约 `20–25` 分钟（参照 `Q-01` 实测中位 `20` 分钟/步），验收者约 `10–12` 分钟。

## 门禁

- **当前应红（完成本步应转绿）**：
  - 新增 `RecordReader` 8 类型泛型 + Trait 对象双库回归测试（`native` + `js`）；
  - 新增 `PolicyDecision` / `Condition.violation_code` / 结构化 `AdmissionDenied` / `ActionRejected` / `@secret` 脱敏 / `MigrationManifest` 非默认编码双库正负控测试（`native` + `js`）。
- **不得退化（完成本步须保持全绿）**：
  - `moon fmt --check`
  - `moon info`（`native` 与 `js` `.mbti` 零漂移零分叉）
  - `moon check --deny-warn --target wasm-gc ./src/core && moon test --target wasm-gc ./src/core`
  - `moon check --deny-warn --target native && moon check --deny-warn --target js`
  - `moon test --target native ./src/core ./src/runtime ./src/migration .`
  - `NODE_PATH="$PWD/node_modules" moon test --target js ./src/core ./src/runtime ./src/migration .`
  - `AXIOM_Q06_SNAPSHOT` 既有三项哈希与基线（`v1=3341b4f1...`、`v2=3979ad27...`、`diff=b7123ddb...`）逐字符一致。

## 工作者提案

- **步编号与代码检查点提交**：`M-01-S1`（代码提交 `da9b0c40f2b026b9171d51a18a956855d9e8ada1`；里程碑 `M-01` 保持 `开放`，因 `M-01-S2` 尚待完成）。
- **交付与修改文件清单**：
  - `src/core/interaction.mbt`、`src/core/pkg.generated.mbti`、`src/core/v21_condition_violation_code_test.mbt`
  - `src/runtime/record_reader.mbt`、`src/runtime/errors.mbt`、`src/runtime/controller.mbt`、`src/runtime/compliance.mbt`、`src/runtime/business_transaction.mbt`、`src/runtime/read_query.mbt`、`src/runtime/pkg.generated.mbti`
  - `src/runtime/v21_secret_pii_runtime_test.mbt`、`src/runtime/v2_compliance_secret_pii_test.mbt`、`src/runtime/pg_transaction_protocol_test.mbt`（仅适配 `AdmissionDenied` 构造辅助）
  - `src/computations/v2_record_state_machine_contract_test.mbt`（仅适配 1 处 `AdmissionDenied` 构造辅助）
  - `src/migration/manifest.mbt`、`src/migration/v21_condition_manifest_wbtest.mbt`
  - `src/facade.mbt`、`src/pkg.generated.mbti`、`src/v21_record_reader_and_policy_test.mbt`
- **覆盖条目 ID**：`REQ-01`、`REQ-02`（对应 `D-01`、`D-02`、评审注意事项 `N-01`）。
- **实际投入**：约 `26` 分钟（含实现、三目标检查、双库正负控回归与证据归档）。
- **执行的验证命令与退出码**（完整输出见 `docs/axiom-v21-mealy-algebra-and-managed-runtime/evidence/cycle-1/`）：
  - `moon info --target native` vs `moon info --target js` 逐包 `diff -u`（`src/core`、`src/runtime`、`src`）：退出码 `0`（零差异；diff 见 `evidence/cycle-1/mbti_diff.txt`）
  - `rg -n "impl .*RecordReader for " src/runtime/pkg.generated.mbti src/pkg.generated.mbti`：退出码 `0`（8 处声明，见 `evidence/cycle-1/b1_record_reader_mbti.txt`）
  - `moon fmt --check`：退出码 `0`
  - `moon check --deny-warn --target wasm-gc ./src/core && moon test --target wasm-gc ./src/core`：退出码 `0`（`49/49` 通过）
  - `moon check --deny-warn --target native && moon check --deny-warn --target js`：退出码 `0`
  - `moon test --target native ./src/core ./src/runtime ./src/migration ./src src/computations/v2_record_state_machine_contract_test.mbt`：退出码 `0`（`232/232` 通过；`AXIOM_Q06_SNAPSHOT` 三项哈希 `v1=3341b4f1603726b0f30e4f005e3418138f75c0f9b0baf4f432bfd50896feea2f`、`v2=3979ad27ff7e6dbc9194379f349431b96a15c8905c80bce41cfc1f801410c92d`、`diff=b7123ddbea02cabf26d3afff0edf3d965b34d891a2652259fc62725cbd4e62cf` 与基线一致，见 `evidence/cycle-1/gate_results.txt`）
  - `NODE_PATH="$PWD/node_modules" moon test --target js ./src/core ./src/runtime ./src/migration ./src src/computations/v2_record_state_machine_contract_test.mbt`：退出码 `0`（`232/232` 通过，见 `evidence/cycle-1/gate_results.txt`）
- **进度量本步实测值及来源**：`剩余未闭合编号要求数(down)`: `10`（候选闭合 `REQ-01`、`REQ-02`，待验收者独立判定；来源：`evidence/cycle-1/b1_record_reader_mbti.txt`、`evidence/cycle-1/gate_results.txt`）。
- **下一步请求**：请验收者核验 `M-01-S1`（代码提交 `da9b0c40f2b026b9171d51a18a956855d9e8ada1`）；若接受，推进至 `M-01-S2`（`REQ-03` `AdmissionLockMode::RelatedRecordLock` + `M-01` 完整 `bash scripts/ci.sh` 门禁）。无复评或换量请求。
- **向主 agent 提过的问题及回答**：无。
