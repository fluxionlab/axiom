# 验收记录：Axiom v2.1 声明式准入、Mealy 状态机代数闭合与托管运行时（Q-02）

## 未闭合缺陷

无（Cycle 1 独立验收 `M-01-S1` / 提交 `da9b0c40f2b026b9171d51a18a956855d9e8ada1` 已**接受**，`REQ-01` 与 `REQ-02` 闭合，零阻塞缺陷、零验证缺口；`M-01` 仍为 `开放`，待 `M-01-S2` 完成 `REQ-03` 与全量 `bash scripts/ci.sh` 后标 `待审`）。

## 根因与范围

- 基线提交：`d7c99f55754c75939ce1340fa59e6b94f6423883`（`bash scripts/ci.sh` 全绿：`wasm-gc` `48/48`、`native` `531/531`、`js` `530/530`）。
- Cycle 1 已验收检查点：`da9b0c40f2b026b9171d51a18a956855d9e8ada1`（`REQ-01` B1 8 类型 `RecordReader` + `REQ-02` `Condition.violation_code`/`PolicyDecision`/结构化 `AdmissionDenied` 与 `ActionRejected`/脱敏/Manifest 非默认编码全部闭合；独立干净克隆复验与 2 项负向变异实验证据见 `evidence/cycle-1/verifier_c1_report.txt`）。
- 本步归属里程碑 `M-01` 第二步（`M-01-S2`，范围：`REQ-03` 与 `M-01` 完整 `bash scripts/ci.sh` 收口）。

## 下一步要达成的结果

- **目标步**：`M-01-S2`（里程碑 `M-01` 第二步，覆盖 `REQ-03` 及 `M-01` 完整门禁收口，依设计决定 `D-03`、评审注意事项 `N-02` 与契约 `C-01` 执行）。
- **必须成立的不变量与完成条件**：
  1. **`REQ-03`（外键关联拓扑准入锁 `AdmissionLockMode::RelatedRecordLock`）**：
     - `@core.AdmissionLockMode` 新增变体 `RelatedRecordLock(child_record_name~ : String, child_id_path~ : String, foreign_key_field~ : String, parent_record_name~ : String, child_attribute_query~ : Array[String], parent_attribute_query~ : Array[String])` 及便捷构造器 `AdmissionLockMode::related_record_lock(...)`，并在 `src/facade.mbt` 完整重导出；
     - `Schema::compile` 完整校验 `child_record_name`、`parent_record_name` 为已声明实体/视图、`child_id_path` 为合法点路径、`foreign_key_field` 为 `child_record_name` 已知属性或内联关系外键列（含负控：非法实体名、非法路径、未知外键列必须在编译期报错拒绝）；
     - 编译器 Pass 5（`src/core/compiler_passes.mbt`）为 `RelatedRecordLock` 的物理外键列合成二级索引候选，且 `collect_admission_locked_records_from_snapshot` 同时产出 `child_record_name` 与 `parent_record_name`（对应评审注意事项 `N-02`）；
     - `MigrationManifest` 编码 `RelatedRecordLock`（`tag: "RelatedRecordLock"`），不改变既有不含 `RelatedRecordLock` Schema 的哈希（`AXIOM_Q06_SNAPSHOT` 三项哈希零漂移），且新增或变更 `RelatedRecordLock` 参数时 manifest 哈希确定性变化；
     - 运行时 `acquire_admission_snapshot` 执行无死锁拓扑序收敛：
       1. 轻量无锁预读 `child` 记录的 `foreign_key_field` 提取 `parent_id`（子记录缺失或外键为 `Null` 时安全跳过缺失记录，不崩溃）；
       2. 与同交互中所有 `RecordLock` / 多个 `RelatedRecordLock` 目标合并去重后，按 `ERStorage::entity_creation_order()` 拓扑序号 + `record_id` 字典序升序在单次全局有序循环中 `FOR UPDATE` 加锁（确保与 `lock_records` 全局锁序一致，消除 AB-BA 死锁，`N-02`）；
       3. 当 `child_attribute_query` 未显式包含 `foreign_key_field` 时，加锁读取子记录须临时补采 `foreign_key_field` 完成加锁后外键 TOCTOU 重验，再按 `child_attribute_query` 裁剪后写入 `AdmissionSnapshotView`（`N-02`）；
       4. 若并发期间子记录的外键发生漂移（加锁后实际外键值 != 已锁 `parent_id`），抛出 `RuntimeError::RetryableWriteConflict` 触发外层事务重试并在新父记录上重新收敛；
       5. 投影后的父记录与子记录均写入 `AdmissionSnapshotView` 并经 `collect_secret_values_from_snapshot` 接入 `@secret` 脱敏保护；
     - 双库与并发实证：
       - 在 SQLite 与真实 PostgreSQL（`127.0.0.1:55439`）、`native` 与 `js` 上验证：`RelatedRecordLock` 正常锁父子写入快照、外键为空/子行缺失边界、列投影裁剪、与 `RecordLock` 混用统一排序、编译期负控、Manifest 编码与哈希零漂移；
       - 在真实 PostgreSQL（`127.0.0.1:55439`）上通过确定性同步握手（禁止裸 `@async.sleep`）验证双并发事务反序争用同一父子记录（如一方经 `RelatedRecordLock` 锁子+父，另一方经 `RecordLock` 或反向锁父+子）零死锁（`0` 次 `40P01`）并双双收敛，以及并发修改子行外键触发 TOCTOU `RetryableWriteConflict` 自动重试后在最新父记录快照上正确收敛。
  2. **`M-01` 完整门禁收口与待审**：
     - 仅推进 `M-01-S2`（不越界提前改动 `M-02`/`M-03`）；
     - 执行 `moon info && moon fmt`，确认 `native`/`js` `.mbti` 零漂移零分叉；
     - 运行完整 `bash scripts/ci.sh` 100% 全绿，确认既有业务测试零删减、`AXIOM_Q06_SNAPSHOT` 三项哈希零漂移；
     - 全部通过并自查无误后，将设计文档中 `M-01` 里程碑状态由 `开放` 标为 `待审`（不标 `已完成`），提交检查点并推送至 `origin axiom-v21-mealy-algebra-and-managed-runtime`。
- **下一圈（Cycle 2）可二元判定的预期**：
  1. `AdmissionLockMode::RelatedRecordLock` 全仓闭合（`src/core` 编译校验 + Pass 5 索引与锁目标推导、`src/runtime` 全局拓扑序加锁 + 列裁剪 + TOCTOU 重验、`src/migration` Manifest 编码、`src/facade.mbt` 重导出），且所有 `AdmissionLockMode` 匹配点经三目标 `--deny-warn` 零警告通过。
  2. 在 SQLite 与真实 PostgreSQL（`127.0.0.1:55439`）、`native` 与 `js` 上，`RelatedRecordLock` 正负控测试、双连接确定性握手反向加锁零死锁测试、外键漂移 TOCTOU 自动重试收敛测试全部通过。
  3. 完整 `bash scripts/ci.sh`（含 `fmt`、`info` 零分叉、`core wasm-gc`、`native` 与 `js` 全量测试及 `AXIOM_Q06_SNAPSHOT` 哈希零漂移）退出 `0`，`M-01` 标为 `待审` 并形成干净检查点提交。
- **预计投入**：工作者约 `20–25` 分钟（含真实 PG 并发测试与完整 `bash scripts/ci.sh` ~2.5m），验收者约 `12–15` 分钟（`M-01` 待审需在干净克隆运行完整 `bash scripts/ci.sh`）。

## 门禁

- **当前应红（完成本步应转绿）**：
  - `src/core` `RelatedRecordLock` 编译校验正负控与 Pass 5 索引/锁目标推导测试（`wasm-gc` + `native` + `js`）；
  - `src/migration` `RelatedRecordLock` Manifest 编码与默认零漂移测试；
  - `RelatedRecordLock` 快照投影裁剪、与 `RecordLock` 混用全局排序、真实 PG 双连接确定性握手零死锁与外键漂移 TOCTOU 重试收敛测试（SQLite + PG，`native` + `js`）。
- **不得退化（完成本步须保持全绿）**：
  - `bash scripts/ci.sh`（完整 6 步门禁：`ensure-deps`、`moon fmt --check`、`moon info` native/js 零漂移零分叉、`moon check --deny-warn` native/js、`src/core` `wasm-gc` check+test、全仓 `native` test、全仓 `js` test）；
  - `AXIOM_Q06_SNAPSHOT` 既有三项哈希与基线（`v1=3341b4f1...`、`v2=3979ad27...`、`diff=b7123ddb...`）逐字符一致；
  - `M-01-S1` 已闭合的 `REQ-01`（B1 8 类型 `RecordReader`）与 `REQ-02`（`PolicyDecision`/`ActionRejected`/脱敏）回归全绿。

## 工作者提案

- **目标步与代码检查点提交**：`M-01-S2`（覆盖 `REQ-03` 与 `M-01` 完整 `bash scripts/ci.sh` 收口），代码提交 `6085cbf0d9908b1ced97dd34e18c61f04b50dd20`（分支 `axiom-v21-mealy-algebra-and-managed-runtime`）。
- **交付与修改文件清单**：
  - `src/core/interaction.mbt`：新增 `AdmissionLockMode::RelatedRecordLock(...)` 变体与 `AdmissionLockMode::related_record_lock(...)` 便捷构造器（经既有 `src/facade.mbt` `pub using @core { type AdmissionLockMode }` 同步暴露）。
  - `src/core/schema.mbt`：在 `validate_admission_snapshot` 新增 `RelatedRecordLock` 校验（声明实体/视图、`child_id_path`、`foreign_key_field` 标识符及标量属性/内联关系外键列白名单）。
  - `src/core/compiler_passes.mbt`：`collect_admission_locked_records_from_snapshot` 同时产出 `child_record_name` 与 `parent_record_name`；Pass 5 `extract_indexes_from_admission_snapshot` 为 `RelatedRecordLock` 的物理外键列合成二级索引候选。
  - `src/core/pkg.generated.mbti`：经 `moon info && moon fmt` 同步接口（native/js 零分叉）。
  - `src/migration/manifest.mbt`：`encode_admission_snapshot` 新增 `tag: "RelatedRecordLock"` 编码。
  - `src/runtime/admission_snapshot.mbt`：`acquire_admission_snapshot` 改为五阶段收敛（轻量无锁预读子记录外键 -> 与同交互全部 `RecordLock` / `RelatedRecordLock` 合并去重并按 `ERStorage::entity_creation_order()` + `record_id` 全局拓扑序单次加锁 -> 加锁后外键 TOCTOU 重验，漂移/并发消失抛 `RuntimeError::RetryableWriteConflict` -> 裁剪未显式请求的临时外键验证列后写入 `AdmissionSnapshotView` -> 接入既有 `collect_secret_values_from_snapshot`）。
  - 新增测试：`src/core/compiler_passes_test.mbt`（`RelatedRecordLock` 编译校验正负控 + Pass 5/Pass 6）、`src/migration/manifest_contract_wbtest.mbt`（`RelatedRecordLock` Manifest 编码与哈希敏感性）、`src/v21_related_record_lock_test.mbt`（SQLite + PG 功能/投影裁剪/去重排序/`PolicyBinding` 双锁/`@secret` 脱敏、PG 双连接 `@async.Mutex` 确定性握手零 AB-BA 死锁与 `max_retries=0` 并发压测、PG 确定性外键漂移与并发删除 TOCTOU 负控及自动重试收敛）。
- **执行的验证命令与退出码**：
  - `moon info && moon fmt` -> 退出 `0`（`.mbti` 差异见 `evidence/cycle-2/mbti_diff.txt`）。
  - `set -o pipefail && bash scripts/ci.sh` -> 退出 `0`（墙钟 `2m27s`，完整输出见 `evidence/cycle-2/worker_m01_s2_ci.txt`）：
    - `[1/6]` `moon fmt --check`：通过；
    - `[2/6]` `moon info` native/js `.mbti` 零漂移零分叉：通过；
    - `[3/6]` `moon check --deny-warn`（`native` + `js`）：通过；
    - `[4/6]` `src/core` `--target wasm-gc` check + test：`50/50` 通过；
    - `[5/6]` `moon test --target native`：`539/539` 通过；
    - `[6/6]` `NODE_PATH="$PWD/node_modules" moon test --target js`：`538/538` 通过；
    - `AXIOM_Q06_SNAPSHOT`：`v1_model_hash=3341b4f1603726b0f30e4f005e3418138f75c0f9b0baf4f432bfd50896feea2f`、`v2_model_hash=3979ad27ff7e6dbc9194379f349431b96a15c8905c80bce41cfc1f801410c92d`、`diff_hash=b7123ddbea02cabf26d3afff0edf3d965b34d891a2652259fc62725cbd4e62cf`。
  - B2 人口清查：`evidence/cycle-2/b2_admission_lock_mode_population.txt`。
- **进度量本步实测值及来源**：待验收者独立复验确认；若 `REQ-03` 通过，`剩余未闭合编号要求数(down)` 预计由 `10` 降至 `9`（来源：`M-01` 覆盖 `REQ-01..REQ-03`）。
- **里程碑状态与下一步请求**：已将设计文档中 `M-01` 标为 `待审`，请求 Cycle 2 独立验收者在 `6085cbf0d9908b1ced97dd34e18c61f04b50dd20` 干净克隆上复验 `M-01-S2` 与 `M-01` 完整门禁；无复评或换量请求。
- **向主 agent 提过的问题及回答**：无。
- **实际投入**：约 24 分钟（含设计核查、实现、三目标与真实 PG 并发测试及完整 `bash scripts/ci.sh` `2m27s`）。
