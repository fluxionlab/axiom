```text
status: 已完成
design-round: 1/3
cycle: 3/4
current-milestone: M-03
milestones: 3/3
risks: 3/3
progress: 剩余未闭合编号要求数(down): 8, 3, 2, 0
reentries: 0
next-step: 无（全部里程碑与终验已完成）
```

# 设计文档：Axiom v2.1.1 转移边级 CAS 守卫代数 TransferCasGuard 与 Interaction data+payload 合并解码

## 1. 背景与基线

- **工作目录与分支**：`/Users/camus/Work/fluxionlab/axiom-v211-transfer-cas-and-codec`，分支 `axiom-v211-transfer-cas-and-codec`（切自 `main`）。
- **任务开始基线 Git revision**：`2e6b50412017f58e157b9c1f60d9804f675d5906`（工作树除本任务流程目录 `docs/axiom-v211-transfer-cas-and-codec/` 外干净）。
- **基线门禁实测**（`evidence/d0/baseline-ci.log` & `evidence/d0/exp_02_baseline_and_r01.txt`）：
  - `bash scripts/ci.sh`：退出 `0`，总墙钟 `147s`。
  - `src/core` `--target wasm-gc`：`62/62` 通过。
  - `--target native`：`611/611` 通过（SQLite + 真实 PostgreSQL `127.0.0.1:55439`）。
  - `--target js`：`610/610` 通过（Node 26 `node:sqlite` + `pg` 真实 PostgreSQL `127.0.0.1:55439`）。
  - `AXIOM_Q06_SNAPSHOT` 基线 4/4（SQLite/PG × `native`/`js`）三项哈希完全一致：
    - `v1_model_hash`: `3341b4f1603726b0f30e4f005e3418138f75c0f9b0baf4f432bfd50896feea2f`
    - `v2_model_hash`: `3979ad27ff7e6dbc9194379f349431b96a15c8905c80bce41cfc1f801410c92d`
    - `diff_hash`: `b7123ddbea02cabf26d3afff0edf3d965b34d891a2652259fc62725cbd4e62cf`
- **关键代码现状核实**（`evidence/d0/exp_01_structural_census.txt`、`evidence/d0/exp_02_baseline_and_r01.txt`）：
  - `src/core/computation.mbt`：`RecordStateTransferSpec` 现有 12 个字段，全仓 161 处构造全部走 `RecordStateTransferSpec::new` / `RecordStateTransferSpec::from_many`，0 处结构字面量构造；`RecordStateMachineSpec` 现有 `expected_version_path` / `expected_fence_path` / `allow_implicit_cas_paths`，0 处 `strict_cas_guards` 类妥协开关。
  - `src/core/compile.mbt`（行 1086–1364）：校验 `RecordStateMachineSpec` 与 `RecordStateTransferSpec`，含 `options.enforce_explicit_rsm_cas_paths` 检查。
  - `src/computations/record_state_machine.mbt`（行 932–1287）：`RecordStateMachineHandle::apply_event` 当前直接按父级 `self.spec.expected_version_path` / `self.spec.expected_fence_path` 调用 `extract_expected_int_guard`。
  - `src/async_computations/scheduled_trigger.mbt`（行 2045–2073）：`build_trigger_interaction_context` 自动向 `target_interaction` 的 `payload` 注入 `record_id`、`host_entity`、`trigger_name`、`generation_fence`、`due_at_ms`、`fired_at_ms`。
  - `src/migration/manifest.mbt`（行 2099–2143）：`RecordStateMachine` 转移边已采用非默认字段条件编码规范（如 `from_states`、`host_match` 默认省略）。
  - `src/storage/schema_codec.mbt`（行 1876–2019）：`decode_interaction_payload_fields_json` 在 `interaction.payload` 为 `Some(_)` 时未合并同时存在的 `interaction.data`；`src/runtime/schema_codec.mbt` 与 `src/facade.mbt` 全部直接委托该函数。

## 2. 目标与完成定义

| 目标 / 要求 | 承重关系 | 确立方式 |
|---|---|---|
| 核心目标 1 | — | 契约 `C-01` 通过（覆盖 `REQ-01..REQ-05` + `B1` + `B3` 中 `AXIOM_Q06_SNAPSHOT` 零漂移） |
| 核心目标 2 | — | 契约 `C-02` 通过（覆盖 `REQ-06` 在 `storage`/`runtime`/`axiom` 全链路正反对照与脱敏） |
| 核心目标 3 | — | 契约 `C-03` 通过（覆盖 `REQ-07..REQ-08` + `B2` + `B3` + `origin/main` 干净克隆全绿） |
| `REQ-01` | 承重：核心目标 1 | `src/core/computation.mbt` 定义 `TransferCasGuard` 与扩展 `RecordStateTransferSpec`；全仓 `161+` 调用点零破坏编译 + `B1` 扫描零妥协开关 |
| `REQ-02` | 承重：核心目标 1 | `src/core/compile.mbt` 静态校验 + `src/core` `wasm-gc`/`native`/`js` 正反编译单测 |
| `REQ-03` | 承重：核心目标 1 | `src/computations/record_state_machine.mbt` 边级解析、多边守卫歧义拒绝、`State -> Version -> Fence` 优先级回归单测 |
| `REQ-04` | 承重：核心目标 1 | `src/migration/manifest.mbt` 条件非默认编码 + `v21_manifest_non_default_wbtest.mbt` + `AXIOM_Q06_SNAPSHOT` 4/4 三项哈希零漂移 |
| `REQ-05` | 承重：核心目标 1 | 根包 `src/v211_transfer_cas_guard_e2e_test.mbt`（遵循单向 DAG，经 `src/moon.pkg` 既有 `@core` + `@axiom` 联调）在 SQLite + 真实 PostgreSQL（`127.0.0.1:55439`）× `native` + `js` 执行三边异构联调端到端回归测试（含真实 `ScheduledTriggerSpec` 到期排空） |
| `REQ-06` | 承重：核心目标 2 | `src/storage/schema_codec.mbt` 合并解码 + `src/storage`、`src/runtime` 与根包 `src/v21_codec_and_rich_read_facade_test.mbt`（`@axiom.decode_interaction_payload_fields_json` / `@axiom.decode_interaction_payload_json` / `ManagedRuntime::decode_interaction_payload_json`）正反回归测试（含 `Decimal(18,0)`、`expected_version`、`@secret` 脱敏、同名覆盖、未知字段拒绝、`FilteredEntity`/`MergedEntity`/`Relation`） |
| `REQ-07` | 承重：核心目标 3 | `src/facade.mbt` 重导出 `TransferCasGuard` + `src/facade_test.mbt` 覆盖 + `moon info && moon fmt` + `B2`/`B3` 零违规 |
| `REQ-08` | 承重：核心目标 3 | 同步 `origin/main` + `bash scripts/ci.sh` 全绿 + PR 合入 `main` + `origin/main` 干净克隆复验 `bash scripts/ci.sh` 全绿 |

**完成定义**：全部核心目标的契约（`C-01`、`C-02`、`C-03`）通过，全部风险（`R-01..R-03`）状态为 `已退休`，全部里程碑（`M-01..M-03`）状态为 `已完成`，且无未闭合阻塞缺陷。

## 3. 决定登记

### D-01：`TransferCasGuard` 代数定义与源码零破坏扩展
- **结论**：在 `src/core/computation.mbt` 定义并导出 `#derive(Eq, Debug) pub(all) enum TransferCasGuard { Inherit; RequirePath(String); HostSnapshot }`；在 `RecordStateTransferSpec` 末尾追加 `version_guard : TransferCasGuard` 与 `fence_guard : TransferCasGuard`；在 `RecordStateTransferSpec::new` 与 `RecordStateTransferSpec::from_many` 尾部追加带默认值的可选命名参数 `version_guard~ : TransferCasGuard = TransferCasGuard::Inherit, fence_guard~ : TransferCasGuard = TransferCasGuard::Inherit`。严禁在 `RecordStateMachineSpec` 添加纵容 `Null` 静默回退的妥协开关。
- **理由**：以边级代数显式建模异构事件源（用户交互 / 定时触发器 / 外部回调）的 CAS 守卫语义，既保持默认严格 Fail-Closed，又 100% 兼容全仓现有构造点。
- **证据位置**：`evidence/d0/exp_01_structural_census.txt`（161 处构造器调用，0 处结构字面量构造，0 处 `strict_cas_guards`）。
- **被否替代方案**：在 `RecordStateMachineSpec` 添加 `strict_cas_guards : Bool = false` 或 `Null` 静默回退开关——违背 Fail-Closed 安全契约，会掩盖调用方漏传版本/围栏的严重并发缺陷。
- **若错的返工后果**：若破坏 `RecordStateTransferSpec` 构造兼容将导致全仓 161 处测试大面积编译失败。

### D-02：`Schema::compile` 边级守卫静态校验与 `CompileOptions::strict()` 协同
- **结论**：在 `src/core/compile.mbt` 的 `RecordStateMachine` 校验段：
  1. 对每条 `tr` 校验 `tr.version_guard` 与 `tr.fence_guard`：当为 `RequirePath(p)` 时必须满足 `is_valid_dotted_path(p)`（空串或非法点分路径报 `SchemaError::InvalidComputation`）；
  2. 当 `rsm.version_property is None` 且 `tr.version_guard != TransferCasGuard::Inherit` 时报 `SchemaError::InvalidComputation`（`rsm.fence_property is None` 且 `tr.fence_guard != TransferCasGuard::Inherit` 同理）；
  3. 当 `options.enforce_explicit_rsm_cas_paths && rsm.transfers.length() > 0 && !rsm.allow_implicit_cas_paths` 时：
     - `version_property is Some(vp)`：仅当 `rsm.expected_version_path is None` 且**存在至少一条** `tr` 的 `tr.version_guard == TransferCasGuard::Inherit` 时报错（若所有 `tr` 均显式声明了 `RequirePath(_)` 或 `HostSnapshot`，视为显式满足严格声明）；
     - `fence_property is Some(fp)`：同理，仅当 `rsm.expected_fence_path is None` 且存在至少一条 `tr` 的 `tr.fence_guard == TransferCasGuard::Inherit` 时报错。
- **理由**：编译期 fail-fast 阻止“无对应列却配置守卫”、“无效路径”与“严格模式下隐式快照回退”，同时允许无宿主默认路径但每条边均显式声明守卫的多源状态机通过 `CompileOptions::strict()`。
- **证据位置**：`src/core/compile.mbt` 行 1140–1364。
- **被否替代方案**：仅依赖运行期检查——会导致配置错误延迟到线上事件触发时才暴露，违反闭合编译原则。
- **若错的返工后果**：若 `CompileOptions::strict()` 仍强制要求 `expected_version_path is Some(_)` 而不识别全边显式守卫，将导致合法的全边显式声明模型无法编译。

### D-03：`RecordStateMachineHandle::apply_event` 边级守卫解析、多边歧义拒绝与冲突优先级
- **结论**：在 `src/computations/record_state_machine.mbt` 的 `apply_event` 中：
  1. 在 `distinct_nexts.length() > 1` 歧义校验后，若 `state_matched_transfers.length() > 1`（多条命中边指向同一 `tr.next`），检查所有命中边是否与 `state_matched_transfers[0]` 拥有相同的 `(version_guard, fence_guard)`；若任意边存在 `version_guard` 或 `fence_guard` 不一致，立即 `raise @runtime.RuntimeError::ComputationFailed` 拒绝歧义；
  2. 通过辅助函数 `resolve_transfer_guard_path(guard, parent_path)` 解析有效路径：`Inherit => parent_path`、`RequirePath(p) => Some(p)`、`HostSnapshot => None`，并将结果传入现有 `extract_expected_int_guard`；
  3. 保持既有 `State -> Version -> Fence` 冲突判定顺序不变（先判状态匹配，再提取/比对 `expected_version`，在 `expected_fence` 缺失/非法时先检查 `expected_version` 是否已与 `host_rec` 不匹配，SQL `compare_and_set` 内部继续按 `State -> Version -> Fence` 报告冲突）；
  4. `HostSnapshot` 边在流转成功时仍正常执行既有 `version_property` 递增 `+ 1L` 逻辑，且 SQL `WHERE` 携带 `host_rec` 预读取的列快照值，保持原子乐观锁语义。
- **理由**：复用单一的 `extract_expected_int_guard` 管道与 SQL `compare_and_set` 路径，消除逻辑分叉与优先级漂移风险，同时彻底杜绝多条同目标命中边因数组顺序导致静默选用不同守卫的歧义。
- **证据位置**：`src/computations/record_state_machine.mbt` 行 833–1287。
- **被否替代方案**：在 `HostSnapshot` 边跳过 SQL `WHERE` 中的版本/围栏列检查或静默取 `state_matched_transfers[0]`——前者丧失行快照原子 CAS 防竞态能力，后者会因边声明顺序不同产生隐蔽歧义。
- **若错的返工后果**：会导致并发更新丢失（Lost Update）、冲突分类优先级破坏或不可预测的边级守卫选择。

### D-04：`MigrationManifest` 条件非默认编码与零哈希漂移
- **结论**：在 `src/migration/manifest.mbt` 的 `RecordStateMachine` 转移边编码处新增 `encode_transfer_cas_guard(guard)`：
  - `TransferCasGuard::Inherit`：不写入键（完全省略）；
  - `TransferCasGuard::HostSnapshot`：编码为 `{"tag":"HostSnapshot"}`；
  - `TransferCasGuard::RequirePath(p)`：编码为 `{"tag":"RequirePath","path":p}`；
  - 仅在 `tr.version_guard != TransferCasGuard::Inherit` 时设置 `tobj.set("version_guard", ...)`，仅在 `tr.fence_guard != TransferCasGuard::Inherit` 时设置 `tobj.set("fence_guard", ...)`。
- **理由**：与仓库既有 `from_states`、`host_match`、`allow_implicit_cas_paths` 的非默认条件编码模式完全一致，严格保证所有未启用新字段的既有 Schema 与 `AXIOM_Q06_SNAPSHOT` 产生 100% 字节级一致的规范 JSON 与 `model_hash`。
- **证据位置**：`src/migration/manifest.mbt` 行 2099–2143、`src/migration/v21_manifest_non_default_wbtest.mbt`、`evidence/d0/exp_02_baseline_and_r01.txt`。
- **被否替代方案**：无条件序列化 `"version_guard":"Inherit"`——会立即导致全仓历史 `model_hash` 与 `AXIOM_Q06_SNAPSHOT` 全部漂移失败。
- **若错的返工后果**：破坏线上迁移快照兼容性与 `AXIOM_Q06_SNAPSHOT` 门禁。

### D-05：`decode_interaction_payload_fields_json` 组合合并解码（`Interaction.data` + `Interaction.payload`）
- **结论**：在 `src/storage/schema_codec.mbt` 的 `decode_interaction_payload_fields_json` 中，当 `interaction.payload` 为 `Some(payload_spec)` 且 `interaction.data` 为 `Some(data_spec)` 时：
  1. 构建 `payload_spec.items` 映射 `item_by_name`；同时依据 `data_spec.record_name` 查表解析 `Entity`（经 `collect_entity_properties_and_non_nulls` 与 `collect_codec_secret_columns`，自动涵盖 `FilteredEntity`/`MergedEntity` 继承属性及内联外键）或 `Relation`（经 `collect_relation_properties` 与 `collect_codec_secret_columns`）；
  2. 遍历输入 JSON 对象每个 `(key, val)`：
     - 命中 `item_by_name`：按 `decode_payload_item_json` 优先解码，出错时若 `item.sensitivity.is_secret() || data_secret_set.contains(key)` 则经 `sanitize_codec_decode_error` 脱敏；
     - 未命中 `item_by_name` 且 `data_spec` 对应 `Entity`：`key == "id"` 经 `decode_non_empty_id_string` 解码；命中 `data_prop_map` 时按 `effective_nullable = prop.nullable && !data_non_null_set.contains(prop.name)` 与 `accept_int64_strings = true` 经 `decode_json_for_property` 解码，出错按 `prop.sensitivity.is_secret() || data_secret_set.contains(key)` 脱敏；
     - 未命中 `item_by_name` 且 `data_spec` 对应 `Relation`：`key == "id"` 经 `decode_non_empty_id_string`、`key == "source" || key == "target"` 经 `decode_ref_id_from_json`、命中 `data_prop_map` 时按 `prop.nullable` 经 `decode_json_for_property` 解码并按 `prop.sensitivity.is_secret() || data_secret_set.contains(key)` 脱敏；
     - 其余键：若匹配 `idem_field` 则经 `decode_non_empty_id_string` 放行；否则在 `!allow_unknown_fields` 时抛 `StorageError::InvalidRecord`，为 `true` 时忽略；
  3. 仅校验 `payload_spec.items` 中 `item.required == true` 的必填项，对 `data` 侧未传字段**不**强制 `require_non_null_fields`（但显式传入 `null` 至非空属性仍严格拒绝）。
  4. `src/runtime/schema_codec.mbt`（`decode_interaction_payload_json`、`Controller::decode_interaction_payload_json`）与 `src/facade.mbt`（`ManagedRuntime::decode_interaction_payload_json`）全部直接委托至该函数，自动继承一致语义。
- **理由**：与 `payload = None, data = Some(d)` 路径共用相同的实体/关系属性收集与脱敏工具函数，既满足局部更新交互同时携带实体字段与额外乐观锁/控制参数的需求，又保持 `PayloadItem` 覆盖优先级与 `@secret` 防泄露边界。
- **证据位置**：`src/storage/schema_codec.mbt` 行 1517–2019、`src/runtime/schema_codec.mbt`、`evidence/d0/exp_02_baseline_and_r01.txt`。
- **被否替代方案**：让业务层手动拆分 JSON 分别调用 `decode_entity_fields_json` 与 `decode_interaction_payload_fields_json`——会导致重复未知字段冲突与脱敏规则不一致。
- **若错的返工后果**：组合交互无法解码、或误对局部更新缺失字段报非空错误、或泄露实体 `@secret` 原始输入。

### D-06：根包门面重导出、多目标接口一致性与 `main` 合入闭环
- **结论**：在 `src/facade.mbt` 的 `pub using @core` 中重导出 `type TransferCasGuard` 并于 `src/facade_test.mbt` 补充端到端门面覆盖；执行 `moon info && moon fmt` 验证 `native`/`js` `.mbti` 零漂移零分叉及 `src/core` `wasm-gc` 通过；在最后里程碑同步 `origin/main` 后跑通完整 `bash scripts/ci.sh`，推送分支并经 `gh pr create --base main --fill` + `gh pr merge --merge` 合入 `main`，最终在 `origin/main` 干净克隆复验全绿。
- **理由**：确保 `@axiom` 根包 API 完整闭合且主干可复现通过全部门禁。
- **证据位置**：`src/facade.mbt` 行 7–135、`scripts/ci.sh`。
- **被否替代方案**：仅在子包导出而不重导出至根包——外部调用方仅依赖 `@axiom` 时无法构造 `TransferCasGuard`。
- **若错的返工后果**：下游门面用户无法引用 `TransferCasGuard` 或 PR 合并后 `origin/main` CI 失败。

## 4. 风险清单

| 编号 | 状态 | 不确定的量 | 依赖它的决定 | 消除方式与分支 |
|---|---|---|---|---|
| `R-01` | **已退休**（`d=0`） | 全仓既有 `RecordStateTransferSpec` 是否存在结构字面量构造破坏兼容，或既有 codec 测试是否断言 `data + payload` 组合必须拒绝 `data` 侧字段 | `D-01`、`D-05` | 已在 `d=0` 通过 `evidence/d0/exp_01_structural_census.txt` 与 `exp_02_baseline_and_r01.txt` 实证：0 处结构字面量构造、既有测试 0 处冲突断言。 |
| `R-02` | **已退休**（`c=1`） | 同一 `RecordStateMachineSpec` 同时开启 `version_property` + `fence_property` 并挂载 `ScheduledTriggerSpec` 到期 `_InteractionEvent_` 边（`version_guard = HostSnapshot`）与用户并发版本边（`fence_guard = HostSnapshot`）时，在 SQLite 与真实 PostgreSQL（`native` + `js`）上是否存在事件路由、锁序或过期围栏 `FenceLost` 分类偏差 | `D-03` | 已在 `c=1` 通过干净克隆复验 `src/v211_transfer_cas_guard_e2e_test.mbt`（SQLite + PG `127.0.0.1:55439` × `native` + `js`）消除：真实 `ScheduledTriggerSpec` 到期排空携带 `generation_fence` 原子流转并递增 `version`，过期/缺失/`Null`/非整数围栏严格触发 `FenceLost` 且不静默修改宿主（`evidence/cycle-1/acceptor_c1_verification.txt`）。 |
| `R-03` | **已退休**（`c=2`） | `decode_interaction_payload_fields_json` 组合解码在 `FilteredEntity`/`MergedEntity` 继承属性、同名字段 `PayloadItem` 覆盖且实体侧标 `@secret`、以及 `Relation` `source`/`target` 扩展属性场景下是否存在脱敏或类型校验遗漏 | `D-05` | 已在 `c=2` 通过干净克隆复验 `src/storage/v21_schema_codec_test.mbt`、`src/runtime/v21_schema_codec_test.mbt` 与 `src/v21_codec_and_rich_read_facade_test.mbt`（`native 12/12` + `js 12/12`，含 SQLite + 真实 PostgreSQL `127.0.0.1:55439`）消除：覆盖 `FilteredEntity`/`MergedEntity`/成员实体/`Relation`、同名 `PayloadItem` 优先覆盖与双侧 `@secret` 并集脱敏（含程序化无 `repr` 数值与规范化小数）、局部更新省略 vs 显式 `null`（`evidence/cycle-2/acceptor_c2_verification.txt`）。 |

## 5. 验收契约

### 契约 C-01：核心目标 1（转移边级 CAS 守卫代数 `TransferCasGuard`）
- **性质**：A 类（编译/运行期/manifest/双库双目标端到端行为）+ B 类（`B1` 全仓闭合与零妥协开关、`B3` 中 `AXIOM_Q06_SNAPSHOT` 零漂移）。
- **人口的权威来源**：
  - A 类：`src/core`、`src/computations`、`src/migration` 与根包跨子包端到端联调测试 `src/v211_transfer_cas_guard_e2e_test.mbt`（遵循 Task §4 单向 DAG：`src/computations` 与 `src/async_computations` 互不依赖；根包 `src/moon.pkg` `for "test"` 已导入 `fluxionlab/axiom/core` 且根包可直接使用 `@axiom.new_managed_controller` / `@axiom.ScheduledTriggerSpec`，因此在 `M-01` 直接于根包测试通过 `@core.TransferCasGuard` + `@axiom` 联调，`M-03` 再补充 `src/facade.mbt` 重导出与 `src/facade_test.mbt` 覆盖）；
  - B1：`src/` 全量 `.mbt` 文件中 `RecordStateTransferSpec`、`RecordStateMachineSpec`、`manifest.mbt` 编码位置；
  - B3（快照）：`src/full_stack_parity_e2e_test.mbt` 输出的 4 条 `AXIOM_Q06_SNAPSHOT`（SQLite/PG × `native`/`js`）。
- **信任基**：MoonBit 1.0 编译器（`moonc v1.0.0-rc1`）、SQLite + 隔离 PostgreSQL `127.0.0.1:55439`、`scripts/ci.sh`、`rg`。
- **未知即失败**：任何新增/既有测试失败、编译警告、未识别守卫分支或快照哈希不一致均判失败。
- **残余容忍**：`0`（与 Task 价值判断一致）。
- **资格化方式**：
  - 编译期正反对照：合法 `Inherit` / `RequirePath` / `HostSnapshot` 与 `CompileOptions::strict()` 全边显式声明通过；空/非法 `RequirePath`、无对应列配非 `Inherit`、`strict()` 混有 `Inherit` 且父路径 `None` 必报错；
  - 运行期正反对照：单包 `src/computations` 覆盖边级解析、多边同目标不同守卫歧义拒绝（`ComputationFailed`）与 `State -> Version -> Fence` 优先级；根包 `src/v211_transfer_cas_guard_e2e_test.mbt` 覆盖三边异构联调（用户版本 CAS、真实 `ScheduledTriggerSpec` 到期排空围栏 CAS、外部回调双 `HostSnapshot`）在 SQLite + 真实 PostgreSQL（`127.0.0.1:55439`）× `native` + `js` 正例成功且 `version` 递增 `+1L`，漏传/`Null`/非整数/旧版本报 `VersionConflict`，过期围栏报 `FenceLost`；
  - Manifest 对照：默认 `Inherit` 省略且与既有 `model_hash` 字节级一致（含 `AXIOM_Q06_SNAPSHOT` 4/4 零漂移），非默认 `HostSnapshot`/`RequirePath` 确定性变更 `model_hash`。
- **可执行命令与预期**：
  - `moon test --target wasm-gc src/core`（退出 `0`，0 失败）
  - `moon test --target native src/computations src/migration src/v211_transfer_cas_guard_e2e_test.mbt`（退出 `0`，含边级守卫单测、manifest 非默认编码与根包三边异构双库端到端联调）
  - `NODE_PATH="$PWD/node_modules" moon test --target js src/computations src/migration src/v211_transfer_cas_guard_e2e_test.mbt`（退出 `0`，双目标行为一致）
  - `rg -n "strict_cas_guards" src/`（0 命中）
- **立项真实切片实测**（`evidence/d0/exp_03_contract_slices.txt`、`evidence/d0/exp_01_structural_census.txt`、`evidence/d1/exp_01_root_slices.txt`）：
  - 计数：通过 `76`（`core wasm-gc 62` + `computations RSM contract 8` + `migration manifest non-default 4` + 根包同构 `ScheduledTrigger` 联调 `v21_post_commit_internal_defer_facade_test.mbt` `native 1` & `js 1`）、失败 `0`、未知 `0`；B1 人口 `161` 处构造点全部为构造器调用、`0` 处实际结构字面量构造、`0` 处 `strict_cas_guards`。
  - 实测单位成本：热缓存定向测试 `<= 1s`；全量 CI `147s`。
- **探索边界**：覆盖 `Inherit` × `{父 Some, 父 None}`、`RequirePath` × `{合法, 非法/空}`、`HostSnapshot`、`version_property`/`fence_property` 存在与缺失组合、多边同目标守卫一致/不一致、`State -> Version -> Fence` 冲突交叉、SQLite + PostgreSQL × `native` + `js`；覆盖完毕且零阻塞即收口。

### 契约 C-02：核心目标 2（`Interaction.data` + `Interaction.payload` 组合合并解码）
- **性质**：A 类（`storage` / `runtime` / `axiom` 合并解码正反行为与脱敏边界）。
- **人口的权威来源**：`src/storage/schema_codec.mbt`、`src/runtime/schema_codec.mbt`、`src/facade.mbt` 中 `decode_interaction_payload*` 全链路及对应测试套。
- **信任基**：MoonBit 1.0 编译器、`moon test`（`native` + `js`）、隔离 PostgreSQL `127.0.0.1:55439`。
- **未知即失败**：任何类型误解、未知字段静默放行、非空约束误拒局部更新或 `@secret` 原始文本泄露均判失败。
- **残余容忍**：`0`（与 Task 价值判断一致）。
- **资格化方式**：正反对照覆盖 ① `Entity` `Decimal(18, 0)` 接受整数拒绝小数 + `Payload` `expected_version : Int` 合并解码；② 局部更新省略 `data` 侧非空字段成功，显式传 `null` 给非空字段拒绝；③ 同名字段以 `PayloadItem` 类型/必填规则为准；④ `@secret`（Entity 侧、PayloadItem 侧及同名字段）解码报错绝对不包含原始敏感明文；⑤ `FilteredEntity` / `MergedEntity` 继承属性、`id` 字段、`Relation`（`id`/`source`/`target`/扩展属性）；⑥ `IdempotencySpec` `payload.<field>` 放行与未知字段受 `allow_unknown_fields` 开关严格控制；⑦ `@runtime.decode_interaction_payload_json` / `Controller::decode_interaction_payload_json` 与根包 `@axiom.decode_interaction_payload_fields_json` / `@axiom.decode_interaction_payload_json` / `ManagedRuntime::decode_interaction_payload_json` 包装路径返回一致结果与结构化 `RuntimeError::InvalidPayload` 且脱敏一致。
- **可执行命令与预期**：
  - `moon test --target native src/storage/v21_schema_codec_test.mbt src/runtime/v21_schema_codec_test.mbt src/v21_codec_and_rich_read_facade_test.mbt`（退出 `0`）
  - `NODE_PATH="$PWD/node_modules" moon test --target js src/storage/v21_schema_codec_test.mbt src/runtime/v21_schema_codec_test.mbt src/v21_codec_and_rich_read_facade_test.mbt`（退出 `0`）
- **立项真实切片实测**（`evidence/d0/exp_03_contract_slices.txt`、`evidence/d1/exp_01_root_slices.txt`）：
  - 计数：通过 `10`（`storage codec native 4` + `runtime codec native 2` + 根包 `v21_codec_and_rich_read_facade_test.mbt` `native 2` & `js 2`）、失败 `0`、未知 `0`。
  - 实测单位成本：热缓存定向测试 `<= 1s`。
- **探索边界**：覆盖 `payload` × `data` 四种组合（`Some+Some`、`Some+None`、`None+Some`、`None+None`）、`Entity`/`FilteredEntity`/`MergedEntity`/`Relation`、同名覆盖、必填/局部省略/显式 `null`、`@secret` 脱敏、幂等键与 `allow_unknown_fields` 开关；覆盖完毕且零阻塞即收口。

### 契约 C-03：核心目标 3（门面闭合、全量门禁与合入 `main`）
- **性质**：A 类（`bash scripts/ci.sh`、`src/facade_test.mbt`、PR 合入与 `origin/main` 干净克隆复验）+ B 类（`B2` `.mbti` 零漂移零分叉与门面闭合、`B3` 术语卫生与 `AXIOM_Q06_SNAPSHOT` 4/4 零漂移）。
- **人口的权威来源**：全仓 `src/**/*.mbt`、`src/**/pkg.generated.mbti`、GitHub PR 元数据与 `origin/main` 干净克隆。
- **信任基**：`scripts/ci.sh`、`moon info`、`moon fmt --check`、`rg`、`git`、`gh`。
- **未知即失败**：任一子包测试失败、`.mbti` 漂移或 `native`/`js` 分叉、`wasm-gc` 失败、术语扫描非零、快照哈希变化或 `origin/main` 干净克隆 CI 失败均判失败。
- **残余容忍**：`0`（与 Task 价值判断一致）。
- **资格化方式**：
  - `B2`：`src/pkg.generated.mbti` 包含 `pub using @core {type TransferCasGuard}` 与 codec 导出，且 `scripts/ci.sh` 第 `[2/6]` 步 `.mbti` 校验零差异；
  - `B3`：对本任务相对基线 `2e6b504` 的 `src/` diff 新增行执行 `rg` 扫描确认 `REQ-[0-9]|R-0[1-9]|M-0[1-9]|C-0[1-9]` 与下游业务项目名命中 `0`；提取 `AXIOM_Q06_SNAPSHOT` 4/4 校验三项哈希与基线完全一致；
  - PR 合并与 `origin/main` 干净克隆全量 `bash scripts/ci.sh` 退出 `0`。
- **可执行命令与预期**：
  - `bash scripts/ci.sh`（退出 `0`，`wasm-gc`、`native`、`js` 全通过）
  - `gh pr view axiom-v211-transfer-cas-and-codec --json state,baseRefName,mergeCommit`（`state == "MERGED"`, `baseRefName == "main"`）
  - 在 `/tmp/axiom-v211-main-verify` 干净克隆 `origin/main` 运行 `bash scripts/ci.sh`（退出 `0`）
- **立项真实切片实测**（`evidence/d0/baseline-ci.log` & `exp_02_baseline_and_r01.txt`）：
  - 计数：`wasm-gc 62/62`、`native 611/611`、`js 610/610`、`AXIOM_Q06_SNAPSHOT 4/4` 通过，失败 `0`，未知 `0`。
  - 实测单位成本：`147s`（2.45m）/ 次完整 CI。

## 6. 圈计划

| 里程碑 | 状态 | 前置 | 覆盖要求 | 退休风险 | 可观察结果 | 验收命令 | 进度量与量外完成条件 | 估算圈数与初始步划分 |
|---|---|---|---|---|---|---|---|---|
| `M-01` | 已完成 | 无 | `REQ-01`、`REQ-02`、`REQ-03`、`REQ-04`、`REQ-05` | `R-02` | 竖切片全链路闭环：`TransferCasGuard` 定义、编译校验、`apply_event` 边级解析与歧义拒绝、`manifest.mbt` 非默认编码零漂移、根包 `src/v211_transfer_cas_guard_e2e_test.mbt`（遵循单向 DAG，经 `@core` + `@axiom` 联调）在 SQLite + PostgreSQL（`native` + `js`）三边异构联调端到端回归测试全绿 | `moon check --deny-warn --target native && moon check --deny-warn --target js && moon test --target wasm-gc src/core && moon test --target native src/computations src/migration src/v211_transfer_cas_guard_e2e_test.mbt && NODE_PATH="$PWD/node_modules" moon test --target js src/computations src/migration src/v211_transfer_cas_guard_e2e_test.mbt` + `B1` 零 `strict_cas_guards` 检查 | 进度量：`剩余未闭合编号要求数(down)` 从 `8` 降至 `3`；量外条件：新增/修改代码无内部编号或下游业务名术语 | `1` 圈；`M-01-S1`（1 步闭环实现 + 单包/根包端到端测试 + 更新 `.mbti`） |
| `M-02` | 已完成 | `M-01` | `REQ-06` | `R-03` | `decode_interaction_payload_fields_json`（及 `@runtime` / 根包 `@axiom` 包装路径）支持 `data + payload` 合并解码，并通过 `src/storage`、`src/runtime` 与根包 `src/v21_codec_and_rich_read_facade_test.mbt` 正反回归测试（`native` + `js`，含 SQLite + PG） | `moon test --target native src/storage/v21_schema_codec_test.mbt src/runtime/v21_schema_codec_test.mbt src/v21_codec_and_rich_read_facade_test.mbt && NODE_PATH="$PWD/node_modules" moon test --target js src/storage/v21_schema_codec_test.mbt src/runtime/v21_schema_codec_test.mbt src/v21_codec_and_rich_read_facade_test.mbt` | 进度量：从 `3` 降至 `2`；量外条件：所有 `@secret` 错误脱敏断言通过且术语卫生 0 违规 | `1` 圈；`M-02-S1`（1 步闭环实现 + 三层正反测试） |
| `M-03` | 已完成 | `M-02` | `REQ-07`、`REQ-08` | 无 | 根包 `src/facade.mbt` 重导出 `TransferCasGuard` 与 `src/facade_test.mbt` 覆盖闭合；同步 `origin/main`、`bash scripts/ci.sh` 全绿、B1/B2/B3 残余为 `0`、PR 合入 `main` 并在 `origin/main` 干净克隆复验 `bash scripts/ci.sh` 全绿 | 工作者：`git fetch origin && git merge --no-edit origin/main && bash scripts/ci.sh && git push -u origin axiom-v211-transfer-cas-and-codec && gh pr create --base main --fill && gh pr merge --merge`；验收者：`origin/main` 干净克隆运行 `bash scripts/ci.sh` + B1/B2/B3 全量校验 | 进度量：从 `2` 降至 `0`；量外条件：`AXIOM_Q06_SNAPSHOT` 4/4 三项哈希与基线完全一致、PR 状态 `MERGED` 且目标 `main` | `1` 圈；`M-03-S1`（1 步门面 + CI + PR 合入 + 干净克隆终验） |

## 7. 估算与硬预算

- **单位成本依据**（取自本仓库上一已完成任务 `docs/axiom-v21-schema-codec-and-rich-read/retro.md` 实测数据与本次 `d=0` 实测）：
  - 立项独立评审：平均 `3.5m` / 次；
  - 工作者：中位 `19m` / 步（本次 `M-01-S1` 预计 `15–25m`，`M-02-S1` 预计 `10–15m`，`M-03-S1` 预计 `10–15m`）；
  - 验收者：中位 `6m` / 圈（含干净克隆 + 定向/全量门禁，完整 `bash scripts/ci.sh` 实测 `147s`）；
  - 复评率历史实测：`0.00`。
- **预计总圈数 `C`**：`4`（3 个计划实现/验收圈 + 1 圈返工缓冲；下一次核对点：`c=1` 验收 `M-01-S1` 后核对实测投入与返工情况）。
- **硬预算**：
  - 外部付费上限：`USD 0`（来源：Task 价值判断与用户明文约束；已用量：`USD 0`）。
  - 本机隔离数据库红线：仅限 `127.0.0.1:55439` `axiom-pg-test`（严禁触碰 `5432`/`5433`/`55440`）。
