# 验收记录：axiom-v21-engine-correctness-and-compliance

## 未闭合缺陷

无（`c=2` 独立验收 `M-01-S2` 检查点 `5cb5481` 及里程碑 `M-01` 全量门禁全部通过；`REQ-01..REQ-04` 全部闭合，`R-03` 已退休，里程碑 `M-01` 标为 `已完成`，当前里程碑推进至 `M-02`，`next-step` 指向 `M-02-S1`）。

## 根因与范围

- 本圈未检出实现缺陷或验证缺口。
- 已在干净克隆 `/tmp/axiom-accept-axiom-v21-engine-correctness-and-compliance-c2`（检出 `5cb5481dfc0093918c178eddb17cf42dc9d72793`，验后已清理）独立复验：
  - 完整 `bash scripts/ci.sh` 退出 `0`（墙钟 2m34s）：`ensure-deps.sh` + `ensure-pg.sh`（`axiom-pg-test` 为本机 `pgvector/pgvector:pg18` 含 `vector.control`）、`moon fmt --check`、`moon info` 零 `.mbti` 漂移与零 native/js 分叉、`moon check --deny-warn` 三目标、`src/core` `wasm-gc`（38/38）、`native`（488/488，基线 479 + `M-01-S1` 6 + `M-01-S2` 3）、`js`（487/487，基线 478 + `M-01-S1` 6 + `M-01-S2` 3；1 条差值为既有原生白盒测试 `src/driver/pg_native_wbtest.mbt`）全绿。
  - 独立负向变异控制实证判别力（`evidence/cycle-2/verifier_c2.txt`）：
    - MC1（禁用提交前 `bt.direct_events` Phase 1/2 钩子执行）：`v21_bt_hooks_and_atomic_baseline_test` 3/3 失败；
    - MC2（短路 `merge_tx_baseline_snapshots_into_events`）：2/3 失败（`old_record.balance` `530 != 500`、`150 != 100`）；
    - MC3（禁用 `with_savepoint` 的 `direct_events` 截断与 `tx_baseline_snapshots` 还原）：1/3 失败（已回滚的 `sp_rb_ep` 泄漏进入 Outbox）。
  - 核对架构红线与接口卫生：`src/facade.mbt` 已重导出 `BusinessTransactionScope`（公开方法 `with_savepoint`）与 `LockRecordTarget`；零 `NestedDispatch`、零 Perceus 引用计数环、零违规内部/下游术语、零删减既有测试。

## 下一步要达成的结果

- **目标步**：`M-02-S1`（属于里程碑 `M-02`，覆盖 `REQ-06` 与 `REQ-05` 编译期部分；本步结束后 `M-02` 保持 `开放`，等待 `M-02-S2` 完成 `REQ-05` 运行时部分后标 `待审`）。
- **须成立的不变量与验收判定标准**：
  1. **正交 `FieldSensitivity::SecretPii` 全仓 B1 闭合（`REQ-06` / `D-06` / 性质 `B1`）**：
     - `@core.FieldSensitivity` 支持同时具备脱敏与按主体擦除语义的 `SecretPii(subject_kind~ : String, subject_key_path~ : String)`（含语义查询辅助），并在 `src/facade.mbt` 同步重导出；`src/core` 保持零 FFI 且通过 `--target wasm-gc`。
     - 全仓 `src/**/*.mbt`（全部 7 个活跃子包与根包）中所有对 `FieldSensitivity` 的模式匹配、Pass 4 响应/载荷/事件脱敏收集、PII 擦除目标收集、`Outbox` 脱敏与 `MigrationManifest` 均正确识别 `SecretPii`（`moon check --deny-warn` 三目标零非穷尽匹配警告，全仓零漏判 `SecretPii` 为仅 `Public`/仅 `Secret`/仅 `Pii` 的裸等比较）。
  2. **全渠道非空子串脱敏零泄露（`REQ-06` / `D-06`）**：
     - `sanitize_secret_text` 及全渠道错误/日志/持久化错误字段脱敏（覆盖响应载荷、事件、`RuntimeError`、`_Outbox_.last_error` 与 `_ScheduledTrigger_.last_error`）均按安全非空子串替换，确保外部错误消息拼接回显的 `Secret` 与 `SecretPii` 明文子串（包括多密钥、重叠子串、空串安全边界）绝不泄露到上述任一渠道。
  3. **`MigrationManifest` 非默认敏感度编码与零哈希漂移（`REQ-06` / `D-06` / `R-04` 部分验证）**：
     - `MigrationManifest` 编码非默认 `FieldSensitivity`（`Secret` / `Pii` / `SecretPii`），修改字段敏感度可被迁移 diff 正确识别；
     - 所有默认 `FieldSensitivity::Public` 字段在 manifest JSON 中省略编码，保证既有全部 `Public` Schema 的 `model_hash` 与 `AXIOM_Q06_SNAPSHOT` 100% 零漂移。
  4. **`REQ-05` 编译期约束与 `CompileOptions::strict()`（`REQ-05` / `D-05` #2 / `D-10`）**：
     - `Schema::compile` 无条件拒绝在纯 `DataBased` 派生属性列上标注 `FieldSensitivity::Pii` 或 `FieldSensitivity::SecretPii`（抛出 `SchemaError::ConflictingDeclaration`），同时允许在事实属性列以及由 `RecordStateMachine` / `StateMachine` / `ExternalProcess` 管辖的持久化列上标注 `@pii` / `@secret_pii`。
     - `CompileOptions` 新增可选 `enforce_pii_subject_entities : Bool`（在 `CompileOptions::default()` 与 `CompileOptions::legacy_compat()` 中为 `false` 保持既有测试零破坏，在新增的 `CompileOptions::strict()` 中为 `true`）：开启时校验所有 `Pii` / `SecretPii` 的 `subject_kind` 对应已声明的 `Entity`，缺失时编译期报错拒绝。
- **完成条件**：
  - 上述四项不变量均具备先红后绿双库（SQLite + 真实 PostgreSQL `127.0.0.1:55439`）与双目标（`native` + `js`）及 `src/core` `wasm-gc` 回归测试与证据（存放于 `evidence/cycle-3/`），并附 B1 全仓 `rg` 人口清查记录确认零遗漏。
  - 执行 `moon info && moon fmt`，确认 `native` 与 `js` `.mbti` 零漂移零分叉、三目标 `moon check --deny-warn` 通过、受影响子包（`src/core`、`src/storage`、`src/runtime`、`src/async_computations`、`src/migration` 与 `src` 根包）测试全绿且既有 `MigrationManifest` / `AXIOM_Q06_SNAPSHOT` 测试零漂移零删减。
  - `M-02` 保持 `开放`；提交检查点并写入客观「工作者提案」。
- **下一圈可二元判定的预期（c=3）**：
  1. `FieldSensitivity::SecretPii` 在 `src/**/*.mbt` B1 全部人口闭合（`moon check --deny-warn` 三目标零警告 + `rg` 零裸等漏判），`SecretPii` 字段同时被 Pass 4 全渠道（含 `RuntimeError`、`_Outbox_.last_error`、`_ScheduledTrigger_.last_error` 子串拼接错误）脱敏并纳入 PII 擦除目标（先红后绿）。
  2. `Schema::compile` 无条件拒绝纯 `DataBased` 派生列标注 `@pii` / `@secret_pii`、允许 RSM/`ExternalProcess` 管辖列标注 `@pii` / `@secret_pii`，且 `CompileOptions::strict()` / `enforce_pii_subject_entities=true` 拒绝未声明 `subject_kind` 实体而默认 `CompileOptions::default()` 保持向后兼容（先红后绿）。
  3. `src/core` `wasm-gc` 与受影响子包（`core`/`storage`/`runtime`/`async_computations`/`migration`/`src`）`native` + `js` 双目标全绿，且既有 `MigrationManifest` 哈希与 `AXIOM_Q06_SNAPSHOT` 零漂移。
- **预计投入**：工作者 12–18 分钟，验收者 5–8 分钟。

## 门禁

- **当前应红（先红后绿复现目标）**：
  - `SecretPii` 声明、全渠道子串脱敏（含 `_Outbox_.last_error` / `_ScheduledTrigger_.last_error` 拼接明文）与 PII 擦除覆盖回归测试；
  - 纯 `DataBased` 派生列标注 `@pii` 编译期拒绝与 `CompileOptions::strict()` `enforce_pii_subject_entities` 编译期负控测试。
- **完成应绿**：
  - `moon fmt --check`
  - `moon info --target native` / `moon info --target js`（零 `.mbti` 漂移与零分叉）
  - `moon check --deny-warn --target native && moon check --deny-warn --target js && moon check --deny-warn --target wasm-gc ./src/core`
  - `moon test --target wasm-gc ./src/core`
  - `moon test --target native ./src/core ./src/storage ./src/runtime ./src/async_computations ./src/migration ./src`
  - `NODE_PATH="$PWD/node_modules" moon test --target js ./src/core ./src/storage ./src/runtime ./src/async_computations ./src/migration ./src`
- **不得退化**：
  - 既有全部测试（488 native / 487 js / 38 core wasm-gc）零删减、零新增失败，`MigrationManifest` 默认 `Public` 字段哈希与 `AXIOM_Q06_SNAPSHOT` 零漂移。

## 工作者提案

- **步编号与代码检查点**：`M-02-S1`（代码提交 `483b26062d7b076784f53edfd2b407d9cef687d8`，里程碑 `M-02` 保持 `开放`）。
- **交付与修改文件清单**：
  - `src/core/annotations.mbt`：新增 `FieldSensitivity::SecretPii(subject_kind~ : String, subject_key_path~ : String)` 及 `is_secret()` / `pii_target()` / `is_pii()`。
  - `src/core/open_schema.mbt`：在 `CompileOptions` 新增 `enforce_pii_subject_entities : Bool`，增补 `CompileOptions::new(...)` 与 `CompileOptions::strict()`（`default()` 与 `legacy_compat()` 保持 `false`）。
  - `src/core/schema.mbt`：`validate_field_annotations` 支持 `SecretPii`；新增 `Schema::data_based_derived_fields()` 与 `Schema::is_data_based_derived_field(...)`。
  - `src/core/compile.mbt`：新增 `validate_pii_annotations`，无条件拒绝纯 `DataBased` 派生属性列标注 `Pii`/`SecretPii`（`SchemaError::ConflictingDeclaration`），并在 `enforce_pii_subject_entities == true` 时校验实体/关系属性与交互载荷 `subject_kind` 对应已声明 `Entity`（`SchemaError::UnknownReference`）。
  - `src/core/compiler_passes.mbt`：Pass 4 交互载荷与记录标注收集按 `is_secret()` 与显式 `SecretPii` 分支同时写入 `redacted_secret_columns` 与 `pii_bindings`。
  - `src/storage/secret_sanitize.mbt`：`sanitize_secret_text` 升级为单遍重叠区间合并替换（空串安全、重叠无尾漏、不重扫 `[REDACTED]`）。
  - `src/runtime/compliance.mbt`、`src/runtime/controller.mbt`、`src/runtime/row_locking.mbt`、`src/runtime/business_transaction.mbt`：闭合 `SecretPii` 收集与 `ConditionCheckContext`/`ActionWriteContext`/`BusinessTransactionScope` 读/写触达秘密值追踪，确保 `RuntimeError` 全渠道脱敏。
  - `src/async_computations/outbox.mbt`、`src/async_computations/scheduled_trigger.mbt`：闭合 `SecretPii` 收集；新增共享事务内查表采集函数 `collect_target_record_secrets_in_tx`；`OutboxEngine::fail_outbox`（新增可选 `secret_values~ : Array[String] = []`）与 `ScheduledTriggerEngine::record_trigger_failure` 写入 `last_error` 与返回错误前统一执行 `sanitize_secret_text`。
  - `src/migration/manifest.mbt`、`src/migration/diff.mbt`：`PropertyManifest` 新增 `sensitivity_json : Json?`，仅非 `Public` 写入 JSON（`Public` 省略键），`diff_property_lists` 识别敏感度变更。
  - 生成接口文件（`moon info`）：`src/core/pkg.generated.mbti`、`src/async_computations/pkg.generated.mbti`、`src/migration/pkg.generated.mbti`（`src/facade.mbt` 已重导出 `FieldSensitivity` 与 `CompileOptions`）。
  - 新增与扩展测试：`src/core/v21_secret_pii_and_compile_test.mbt`、`src/storage/v21_secret_sanitize_test.mbt`、`src/runtime/v21_secret_pii_runtime_test.mbt`、`src/async_computations/v21_secret_pii_channels_test.mbt`、`src/migration/v21_sensitivity_manifest_wbtest.mbt`、`src/facade_test.mbt`。
- **执行的验证命令、退出码与证据索引**：
  - 修复前先红复现（3 项目标断言失败）：`docs/axiom-v21-engine-correctness-and-compliance/evidence/cycle-3/m02_s1_before_red.txt`
  - B1 全仓 `rg` 人口清查与 `native`/`js` `.mbti` 零分叉检查（退出 `0`，裸等比较 `0`）：`docs/axiom-v21-engine-correctness-and-compliance/evidence/cycle-3/m02_s1_b1_audit.txt`
  - 新增测试三目标运行（`core wasm-gc` 4/4、`native` 14/14、`js` 14/14，退出 `0`）：`docs/axiom-v21-engine-correctness-and-compliance/evidence/cycle-3/m02_s1_after_green_new_tests.txt`
  - 完整 `M-02-S1` 门禁套件（`moon fmt --check`、`moon check --deny-warn` 三目标、`core wasm-gc` 42/42、`native` 受影响子包 + 根包 309/309、`js` 受影响子包 + 根包 309/309，`AXIOM_Q06_SNAPSHOT` `v1_model_hash=3341b4f1...`/`v2_model_hash=3979ad27...` 与 `cycle-2` 一致，退出 `0`）：`docs/axiom-v21-engine-correctness-and-compliance/evidence/cycle-3/m02_s1_gates.txt`
- **进度量本步实测值与来源**：待验收者独立复验确认后更新（若验收通过 `REQ-06` 闭合，剩余未闭合编号要求数由 `7` 降至 `6`；`REQ-05` 运行时部分留待 `M-02-S2`）。
- **实际投入**：约 20 分钟（含三目标门禁实跑 1m25s）。
- **下一步请求**：由验收者执行圈 `c=3` 独立验收；若接受，下一步推进至 `M-02-S2`（实现 `REQ-05` 运行时部分、运行完整 `bash scripts/ci.sh` 并标 `M-02` `待审`）。
- **向主 agent 提过的问题及回答**：无。
