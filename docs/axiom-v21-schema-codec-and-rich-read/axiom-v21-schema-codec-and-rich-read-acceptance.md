# 验收记录：Axiom v2.1 Schema 驱动编解码、幂等重放保留与丰富只读查询下推（Q-03）

## 未闭合缺陷

无（立项评审 `d=1` 刚通过，尚未进入第 1 圈实现验收）。

## 根因与范围

无（尚无实现缺陷；基准基线 `fa73413`，全量 `bash scripts/ci.sh` 全绿：`wasm-gc 58/58`、`native 582/582`、`js 581/581`）。

## 下一步要达成的结果

- **当前步骤**：`M-01-S1`（归属里程碑 `M-01`，覆盖 `REQ-01`、`REQ-02`）。
- **必须成立的不变量与输入范围**：
  1. **Schema 驱动 JSON → `SqlValue` 严格解码（`REQ-01`）**：
     - 覆盖 `src/storage` 底层解码入口（`decode_entity_fields_json`、`decode_interaction_payload_fields_json`、`JsonDecodeOptions`，错误返回类型化 `StorageError::InvalidRecord`）与 `src/runtime` 应用层入口（`decode_interaction_payload_json`、`decode_entity_patch_json` 及 `Controller` 转发方法，错误映射为 `RuntimeError::InvalidPayload`）。
     - 覆盖 `@core.ScalarType` 全部 9 种标量（`Decimal(precision, scale)` 精度与标度严格校验、`Boolean` 拒绝 `"true"`/`1`/`0`、`Int`/`Timestamp` 支持 IEEE-754 安全整数外完整 64 位整数 `repr` 与字符串精确解析、`Float` 拒绝 NaN/Inf、`String`/`Id`、`Json`/`JsonObject`、`Bytes` 合法偶数位 hex、`Custom` 含向量数组/文本）、`collection` 数组逐元素校验、`PayloadItemType::{EntityRef, RelationRef}`（`is_ref=true/false` 与 `is_collection`）、`nullable`/`required`、未知字段拒收，以及 `Interaction.payload=None` 回落 `data.record_name` 与 `idempotency.key_path` `"payload.<field>"` 合法字段放行。
     - 任何非法类型、精度溢出、超标度、非整数小数、缺失必填项或未知字段均必须显式报错拒收，不得静默强转或截断。
  2. **Schema 驱动 `Record` → JSON 确定性脱敏编码（`REQ-02`）**：
     - 提供 `encode_record_json`、`RecordJsonEncodeOptions`、`Int64JsonMode`、`DecimalJsonMode` 及 `Controller` 转发方法。
     - 依据 `CompiledSchemaPlan` Pass 4 与实体/视图定义，在顶层 `Record.fields`、`Record.relations` 及任意深度 `RelatedRecord.nested_nodes` 与 `FilteredEntity`/`MergedEntity` 别名上 100% 自动剥离 `FieldSensitivity::Secret` 与 `FieldSensitivity::SecretPii` 字段。
     - 在默认与显式选项下无损编码超出 IEEE-754 安全整数范围（`|n| > 9007199254740991L`）的 `Int64` 与高精度 `Decimal`，且 `encode_record_json` → `decode_entity_patch_json` 往返无精度与类型漂移。
  3. **架构与接口卫生**：
     - 遵守仓库包 DAG（`src/core` 零修改或零 FFI，保持 `wasm-gc` 通过；无 Perceus 引用环；无 `extern` 散落到 `src/driver/` 之外）。
     - 执行 `moon info && moon fmt` 保持 `src/**/pkg.generated.mbti` 在 `native` 与 `js` 下零分叉；不删除任何既有测试；检查点提交推送至 `origin axiom-v21-schema-codec-and-rich-read`（严禁触碰 `main` 与 `/Users/camus/Work/fluxionlab/axiom`）。
- **判定标准与完成条件**：
  - 在 SQLite 与真实 PostgreSQL（`127.0.0.1:55439` `@driver.with_isolated_pg_db`）、`--target native` 与 `--target js` 上，新增 `REQ-01`/`REQ-02` 全类型正向、往返与负向变异控制测试 100% 通过（残余 `0`）；
  - 受影响的包检查与测试全绿，不引入回归失败；
  - 产出清晰检查点提交、验证日志（`evidence/cycle-1/`）及客观「工作者提案」（`M-01` 保持 `开放`，待 `M-01-S2` 闭合 `REQ-03` 后再标 `待审`）。
- **下一圈（`c=1`）可二元判定预期**：
  1. `moon check --deny-warn --target native && moon check --deny-warn --target js` 与 `moon info`（`native`/`js` `.mbti` 零分叉）退出 `0`。
  2. `fluxionlab/axiom/storage` 与 `fluxionlab/axiom/runtime` 新增的 `REQ-01`/`REQ-02` 正向 + 负控回归测试在 `--target native` 与 `--target js`（均覆盖 SQLite 与 PostgreSQL `55439`）100% 通过，且无既有测试删减。
  3. `progress`（`剩余未闭合编号要求数(down)`）经验收者独立核验由 `10` 降至 `8`（`REQ-01`、`REQ-02` 闭合）。
- **预计投入**：工作者约 `25–30` 分钟 + 验收者约 `10` 分钟（依据 Q-02 主步中位 `26m` 与验收中位 `10m`）。

## 门禁

- **当前应红（本步新建先红后绿回归测试目标）**：`REQ-01`/`REQ-02` 全类型编解码、非法精度/类型拒收、超 `2^53-1` `Int64` 往返、`@secret`/`@secretPii` 全深度剥离（含嵌套关联与视图别名）测试。
- **本步完成应绿**：
  - `moon fmt --check`
  - `moon check --deny-warn --target native && moon check --deny-warn --target js`
  - `moon test --target native -p fluxionlab/axiom/storage -p fluxionlab/axiom/runtime`
  - `NODE_PATH="$PWD/node_modules" moon test --target js -p fluxionlab/axiom/storage -p fluxionlab/axiom/runtime`
- **不得退化**：基线 `fa73413` 全部既有测试（`wasm-gc 58`、`native 582`、`js 581`）零删减、零新增失败；`src/core` 零 FFI；`origin/main` 与 `/Users/camus/Work/fluxionlab/axiom` 零触碰。

## 工作者提案

- **步骤与里程碑状态**：`M-01-S1`（`REQ-01`、`REQ-02`）；`M-01` 保持 `开放`（待 `M-01-S2` 闭合 `REQ-03` 后再标 `待审`）。
- **代码检查点提交**：`15e31b3`（分支 `axiom-v21-schema-codec-and-rich-read`）。
- **新增与修改文件清单**：
  - `src/storage/schema_codec.mbt`（新增：`Int64JsonMode`、`DecimalJsonMode`、`RecordJsonEncodeOptions`、`JsonDecodeOptions`、`encode_record_json`、`decode_entity_fields_json`、`decode_interaction_payload_fields_json`）
  - `src/storage/v21_schema_codec_test.mbt`（新增：4 个单测，覆盖全标量/集合/自定义类型/视图/嵌套关联/负控及 SQLite + PostgreSQL `55439` 实库往返）
  - `src/storage/pkg.generated.mbti`（`moon info` 自动更新）
  - `src/runtime/schema_codec.mbt`（新增：`decode_interaction_payload_json`、`decode_entity_patch_json`、`Controller::decode_interaction_payload_json`、`Controller::decode_entity_patch_json`、`Controller::encode_record_json`）
  - `src/runtime/v21_schema_codec_test.mbt`（新增：2 个单测，覆盖 `RuntimeError::InvalidPayload` 映射与脱敏及 `Controller` SQLite + PostgreSQL `55439` 端到端往返）
  - `src/runtime/pkg.generated.mbti`（`moon info` 自动更新）
- **验证命令、退出码与证据位置**（日志：`docs/axiom-v21-schema-codec-and-rich-read/evidence/cycle-1/m01_s1_verify.txt`）：
  - `moon fmt --check`：退出 `0`
  - `moon info --target native` vs `moon info --target js` 差异比对：退出 `0`（零分叉）
  - `moon check --deny-warn --target native`：退出 `0`
  - `moon check --deny-warn --target js`：退出 `0`
  - `moon test --target native -p fluxionlab/axiom/storage -p fluxionlab/axiom/runtime`：退出 `0`（`141/141` 通过，`0` 失败）
  - `NODE_PATH="$PWD/node_modules" moon test --target js -p fluxionlab/axiom/storage -p fluxionlab/axiom/runtime`：退出 `0`（`141/141` 通过，`0` 失败）
- **进度量本步观察值**：`剩余未闭合编号要求数(down)` 建议由 `10` 降至 `8`（`REQ-01`、`REQ-02` 交验收者独立核验；以验收者复验结论为准）。
- **实际投入**：活动墙钟约 `19` 分钟。
- **向主 agent 提过的问题**：无。
- **下一步请求**：请验收者执行 `c=1` 独立核验；通过后进入 `M-01-S2（REQ-03：写交互幂等重放结果保留，退休 R-04）`。
