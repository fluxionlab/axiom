# 验收记录：Axiom v2.1 Schema 驱动编解码、幂等重放保留与丰富只读查询下推（Q-03）

## 未闭合缺陷

无（第 1 圈 `M-01-S1` 在代码提交 `15e31b3` 的干净克隆上独立复验通过，结论：**接受**；`REQ-01`、`REQ-02` 已闭合，`M-01` 保持 `开放` 待 `M-01-S2` 闭合 `REQ-03` 并退休 `R-04`）。

- **非阻塞观察（供后续参考，不阻塞 `REQ-01`/`REQ-02`）**：
  1. `src/storage/schema_codec.mbt:1486-1500`（`collect_json_secret_strings`）对 `@secret` 字段报错脱敏时提取 `String` 与 `Number(_, repr=Some(r))`，未提取手工构造且 `repr=None` 的 `Json::number(...)` 文本（`@json.parse` 路径均有 `repr=Some(...)`）。
  2. `src/storage/schema_codec.mbt:1663`（`require_non_null_fields`）对具体可创建实体及 `MergedEntity` 具体成员均已通过 `schema.is_derived_field` 精确排除派生列（`ERStorage::create` 禁止直接在 `FilteredEntity`/`MergedEntity` 创建）；若未来在只读视图别名上开启 `require_non_null_fields=true`，需沿 `ent_chain` 检查基实体派生列。

## 根因与范围

- **第 1 圈独立复验结论与证据**（`docs/axiom-v21-schema-codec-and-rich-read/evidence/cycle-1/c1_acceptance_clean_clone.txt`）：
  - 在代码提交 `15e31b3` 的干净克隆上独立执行全部受影响门禁：
    - `moon fmt --check`：退出 `0`。
    - `moon info --target native` 与 `moon info --target js` 对比 `.mbti`：退出 `0`（零漂移、零分叉）。
    - `moon check --deny-warn --target native`、`--target js`、`--target wasm-gc ./src/core`：均退出 `0`。
    - `moon test --target native -p fluxionlab/axiom/storage -p fluxionlab/axiom/runtime`：`141/141` 通过（基线 `fa73413` 为 `135`，净增 `6` 个回归测试，既有测试零删减）。
    - `NODE_PATH="$PWD/node_modules" moon test --target js -p fluxionlab/axiom/storage -p fluxionlab/axiom/runtime`：`141/141` 通过（覆盖 SQLite 与真实 PostgreSQL `127.0.0.1:55439`）。
  - 对抗性代码核查覆盖 `REQ-01` 全部 9 种 `ScalarType`、`JsonObject`、`Custom`（含向量数组/文本）、`collection`、`PayloadItemType::{EntityRef, RelationRef}`、`nullable`/`NonNullConstraint`/`require_non_null_fields`、未知字段拒收、`Interaction.payload=None` 回退与 `idempotency.key_path` 放行，以及 `REQ-02` `@secret`/`@secretPii` 在顶层、`FilteredEntity`/`MergedEntity`、嵌套 `RelatedRecord.nested_nodes` 与关系边属性上的全深度剥离和 `Int64`/`Decimal` 无损编码选项；架构红线（`src/core` 零修改、零越界 `extern`、零 Perceus 环、术语卫生、`origin/main` 与 `/Users/camus/Work/fluxionlab/axiom` 零触碰）全部满足。
- **实现缺陷与逃逸记录**：无（`0` 阻塞缺陷）。

## 下一步要达成的结果

- **当前步骤**：`M-01-S2`（归属里程碑 `M-01`，覆盖 `REQ-03`，退休风险 `R-04`，完成后标 `M-01` `待审`）。
- **必须成立的不变量与输入范围**：
  1. **写交互幂等重放变更摘要无损恢复（`REQ-03`）**：
     - 覆盖全部 3 条写交互派发入口：`Controller::dispatch`、`Controller::dispatch_event_source`、`BusinessTransactionScope::dispatch`。
     - 首次成功提交写入 `_DispatchIdempotency_.result_json` 时，持久化的变更摘要完整保留每条变更的 `kind`、`record_name`、`record_id`、无损类型编码的 `record`（及适用时的 `old_record`）投影与 `changed_keys`。
     - 命中 `AlreadySucceeded` 幂等重放时，返回 `DispatchResult` 满足：`outcome == Some(DispatchOutcome::Replayed)`、`event_id` 与首次提交一致、`mutations` 非空且与首次提交的脱敏变更摘要逐项一致（精确恢复 `Decimal(precision, scale)`、`Int64`（含 `|n| > 2^53 - 1`）、`Bool`、`Bytes`、`Float`、`Text`、`Null` 类型，不退化为错误类型或丢失精度）、`after_dispatch_context` 与首次提交一致；同时严禁重复执行交互动作、触发器、Outbox、`postCommit` 或 `RecordMutationSideEffect`。
  2. **敏感列绝不落盘与历史行向后兼容（退休 `R-04`）**：
     - 无论位于 `record`、`old_record` 还是嵌套字段中，任何 `FieldSensitivity::Secret` 与 `FieldSensitivity::SecretPii` 列的明文均严禁写入 `_DispatchIdempotency_.result_json`，且重放返回的 `DispatchResult.mutations` 与 `after_dispatch_context` 均不含任何 `@secret`/`@secretPii` 字段（`@pii` 非 secret 字段保留）。
     - 对不含 `"mutations"` 键的历史 `_DispatchIdempotency_.result_json`（如仅含 `{"event_id": ..., "interaction_name": ...}` 的旧记录），命中 `AlreadySucceeded` 重放时必须向后兼容并安全还原 `mutations = []` 而不报错。
  3. **架构、接口与全仓里程碑收口**：
     - 零 DDL 破坏（复用 `_DispatchIdempotency_.result_json` 既有列），遵守包 DAG、Perceus 零环、零越界 `extern`、术语卫生与既有测试零删减；`moon info && moon fmt` 保持 `native`/`js` `.mbti` 零漂移零分叉；检查点提交推送至 `origin axiom-v21-schema-codec-and-rich-read`（严禁触碰 `main` 与 `/Users/camus/Work/fluxionlab/axiom`）。
- **判定标准与完成条件**：
  - 在 SQLite 与真实 PostgreSQL（`127.0.0.1:55439` `@driver.with_isolated_pg_db`）、`--target native` 与 `--target js` 上，新增 `REQ-03` 正向与负向变异控制测试 100% 通过（覆盖 3 条派发入口、精确 `Decimal`/`Int64`/`Bool`/`Bytes` 重放、动作/副作用不重复执行计数、原始 SQL 直查 `_DispatchIdempotency_.result_json` 零 `@secret`/`@secretPii` 明文、手工注入历史无 `mutations` 行兼容重放），残余 `0`；
  - 执行完整全仓门禁 `bash scripts/ci.sh` 退出 `0`（`native` + `js` + `src/core wasm-gc` 全绿，零 `.mbti` 分叉，既有测试零删减）；
  - 产出检查点提交、验证日志（`evidence/cycle-2/`）及客观「工作者提案」，并将 `M-01` 标为 `待审`。
- **下一圈（`c=2`）可二元判定预期**：
  1. `M-01-S2` 新增的 `REQ-03` 双库双目标测试（覆盖 `dispatch` / `dispatch_event_source` / `BusinessTransactionScope::dispatch`、精确 `SqlValue` 类型还原、副作用零重复执行、原始 SQL 核查 `_DispatchIdempotency_.result_json` 零 `@secret`/`@secretPii` 明文与历史旧行兼容）100% 通过。
  2. 完整门禁 `bash scripts/ci.sh` 在 `M-01-S2` 最终代码提交的干净克隆上退出 `0`（`wasm-gc` / `native` / `js` 全绿，`.mbti` 零分叉，既有测试零删减）。
  3. `c=2` 验收通过后，`progress`（`剩余未闭合编号要求数(down)`）由 `8` 降至 `7`，`R-04` 退休（`risks: 3/5`），`M-01` 转为 `已完成`（`milestones: 1/3`）。
- **预计投入**：工作者约 `20–30` 分钟 + 验收者约 `10–15` 分钟（含完整 `bash scripts/ci.sh` 约 `2m30s`）。

## 门禁

- **当前应红（本步新建先红后绿回归测试目标）**：写交互（`dispatch` / `dispatch_event_source` / `BusinessTransactionScope::dispatch`）`AlreadySucceeded` 幂等重放恢复非空 `DispatchResult.mutations`（含 `Decimal`/`Int64`/`Bool`/`Bytes` 精确类型）与 `after_dispatch_context`、原始 SQL 直查 `_DispatchIdempotency_.result_json` 零 `@secret`/`@secretPii` 明文、及历史无 `mutations` 行兼容测试。
- **本步完成应绿（`M-01` 标 `待审` 全量门禁）**：
  - `bash scripts/ci.sh`（覆盖 `moon fmt --check`、`moon info` `native`/`js` 零分叉、`moon check --deny-warn` `native`/`js`/`core wasm-gc`、`moon test --target wasm-gc ./src/core`、`moon test --target native`、`NODE_PATH="$PWD/node_modules" moon test --target js`）
- **不得退化**：基线 `fa73413` 全部既有测试（`wasm-gc 58`、`native 582`、`js 581`）及 `M-01-S1` 新增 `6` 项测试零删减、零新增失败；`AXIOM_Q06_SNAPSHOT` 三项哈希零漂移；`src/core` 零 FFI；`origin/main` 与 `/Users/camus/Work/fluxionlab/axiom` 零触碰。

## 工作者提案

- **步编号与里程碑状态**：`M-01-S2`（覆盖 `REQ-03`，退休 `R-04`）；`M-01` 已标为 `待审`。
- **检查点提交**：`abcc6c8`（`feat(runtime): persist redacted lossless mutations for idempotent dispatch replay (M-01-S2)`）。
- **变更文件清单**：
  - `src/runtime/idempotency.mbt`：新增无损带类型标签 `RecordMutationEvent` / `Record` / `RelatedRecord` / `HydratedNode` / `SqlValue` JSON 编解码与嵌套 JSON 秘密脱敏辅助，`encode_idempotency_result_json` 持久化脱敏 `mutations`，`decode_idempotency_result` 向后兼容历史无 `"mutations"` 行。
  - `src/runtime/controller.mbt`：`execute_dispatch_attempt_in_tx_inner`（`Controller::dispatch` 与 `BusinessTransactionScope::dispatch` 共用路径）与 `Controller::dispatch_event_source_with_post_commit_depth` 在写入 `_DispatchIdempotency_.result_json` 前经 `redact_mutation_events` 脱敏并持久化 `mutations`，在 `Succeeded` / `AlreadySucceeded` 重放路径解码并二次脱敏后返回非空 `DispatchResult.mutations`。
  - `src/runtime/v21_idempotency_replay_test.mbt`（新增）：`Controller::dispatch`（Create/Update/Delete）、`Controller::dispatch_event_source`、`BusinessTransactionScope::dispatch`（同事务与跨事务）双库（SQLite + PG `55439`）重放测试，含精确 `Decimal`/`Int64`/`Bool`/`Float`/`Bytes`/`Null`/`Text` 还原、副作用零重复执行、原始 SQL 直查 `_DispatchIdempotency_.result_json`/`context_json` 零 `@secret`/`@secretPii` 明文负控、历史无 `mutations` 行兼容及敏感列名与线协议键碰撞测试。
  - `src/runtime/v21_idempotency_replay_wbtest.mbt`（新增）：白盒编解码测试（全 `SqlValue` 边界、`Int64::min/max`、大精度 `Decimal` 标度保持、多层 `relations`/`nested_nodes`、双层嵌套 JSON 秘密清理与畸形/旧行回退）。
  - `src/runtime/v2_runtime_contracts_test.mbt`、`src/runtime/pg_transaction_protocol_test.mbt`：将原断言旧版重放 `mutations.length() == 0` 的两处检查更新为断言 `mutations` 非空且与首次提交一致，并在 PG 并发幂等竞态测试补充 `ra.mutations == rb.mutations` 断言。
- **先红后绿与验证命令及退出码**：
  - 先红：`moon test --target native -p fluxionlab/axiom/runtime -F "*idempotent replay*"` -> 退出 `2`（`0/2`，失败断言为 `[] != [...]`）。
  - 局部复验：`moon test --target native -p fluxionlab/axiom/runtime`（`74/74`，退出 `0`）与 `NODE_PATH="$PWD/node_modules" moon test --target js -p fluxionlab/axiom/runtime`（`74/74`，退出 `0`）。
  - 完整门禁（`M-01` `待审` 门禁）：`bash scripts/ci.sh` -> 退出 `0`（耗时 `2m30s`；`moon fmt --check` 通过、`.mbti` `native`/`js` 零漂移零分叉、`moon check --deny-warn` `native`/`js`/`src/core wasm-gc` 通过、`wasm-gc 58/58`、`native 592/592`、`js 591/591`、`AXIOM_Q06_SNAPSHOT` 三项哈希零漂移）。
  - 证据位置：`docs/axiom-v21-schema-codec-and-rich-read/evidence/cycle-2/m01_s2_ci.txt`。
- **进度量本步实测值与来源**：`剩余未闭合编号要求数(down)` 本步预计由 `8` 降至 `7`（`REQ-01`、`REQ-02`、`REQ-03` 覆盖项均具双库双目标全绿证据，交验收者独立复验确认）。
- **实际投入**：约 `15` 分钟（含 `bash scripts/ci.sh` `2m30s`）。
- **向主 agent 提过的问题及回答**：无。
- **下一步请求**：请验收者在代码提交 `abcc6c8` 的干净克隆上独立复验 `M-01-S2` 与 `M-01` 全里程碑（`C-01`、`R-04`）。
