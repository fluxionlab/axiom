# 验收记录：axiom-v21-engine-correctness-and-compliance

## 未闭合缺陷

### DEF-01（阻塞 `M-02` 完成，分配至 `M-02-S2`；不重开已完成里程碑 `M-01`）

- **现象**：在干净克隆 `483b260` 上执行 `M-02-S1` 必需门禁命令 `NODE_PATH="$PWD/node_modules" moon test --target js ./src/core ./src/storage ./src/runtime ./src/async_computations ./src/migration ./src` 首次运行时，`src/runtime/v21_row_lock_and_lock_records_test.mbt:281`（`"pg concurrent FOR UPDATE SKIP LOCKED and reverse-order lock_records zero AB-BA deadlock"`）在第 418 行失败：`["p1", "p2"] != ["p2"]`（单独重跑 3/3 通过、第二次全量运行 309/309 通过）。
- **证据**：`docs/axiom-v21-engine-correctness-and-compliance/evidence/cycle-3/verifier_c3.txt`（Clean-Clone Gate Run #1：`Total tests: 309, passed: 308, failed: 1`；JS Re-run：`309/309`）；源码 `src/runtime/v21_row_lock_and_lock_records_test.mbt:391-418` 使用裸 `@async.sleep(40)` / `@async.sleep(120)` 协调 `t1` 加锁与 `t2` `SKIP LOCKED` 查询，未等待 `t1` 确认持锁且未约束 `t1` 在 `t2` 查询完成后释放。
- **根因机制与模块**：`异步竞态` · `src/runtime`（同类跨至 `src/async_computations`）。
- **能否在任务基线上复现**：否（该测试文件由本任务 `M-01-S1` 新增，基线 `95f3173` 中不存在）。
- **逃逸证明**：在 `M-01-S1`（`c=1`）、`M-01-S2`（`c=2`）与 `M-02-S1` 工作者本地运行中该测试均通过，因裸 `sleep` 窗口仅在并发 JS 测试负载偏高时交错失配而未被先前单次运行暴露。
- **逃逸类别**：`A 验证体系缺陷`（并发回归夹具使用非确定性时间假设代替显式同步握手）。
- **同类普查**：全检本任务新增的全部并发测试（`src/storage/v21_concurrency_row_lock_test.mbt`、`src/runtime/v21_row_lock_and_lock_records_test.mbt`、`src/async_computations/v21_outbox_concurrency_test.mbt`）：
  1. `src/storage/v21_concurrency_row_lock_test.mbt:421-570` 在 `spawn(t2)` 之前已同步完成 `tx1` 加锁，无先后竞态；
  2. `src/runtime/v21_row_lock_and_lock_records_test.mbt:391-418` 存在裸 `@async.sleep(40)` / `@async.sleep(120)` 竞态（已复现失败）；
  3. `src/async_computations/v21_outbox_concurrency_test.mbt:136-168,187-215` 存在同类裸 `@async.sleep(30)` 竞态（`w1`/`claimer` 未确认持锁即放行 `w2`/`deleter`，却断言固定胜者 `worker_A`/`worker_C` 与 `deleted_counts == [0]`）。
- **补救**：在 `M-02-S2` 中将上述两处裸 `sleep` 协调统一改造为确定性同步握手（`t1`/`w1`/`claimer` 持锁后置位 `locked = true`，`t2`/`w2`/`deleter` 轮询等待 `locked` 后执行并在完成后置位释放，取代固定毫秒竞速），避免 `bash scripts/ci.sh` 发生负载相关性误红。
- **阻塞判断与依据**：**阻塞当前里程碑 `M-02` 完成**（概念 8：由本任务改动造成，且直接导致 `M-02` 必需 JS 门禁在负载下偶发失败；「只在负载或特定交错下出现的竞态是代码缺陷」）。按概念 8 分配规则不重开已完成里程碑 `M-01`；鉴于 `M-02-S1` 自身全部四项不变量与 B1 闭合均 100% 实证通过，本缺陷分配至 `M-02-S2` 作为 `M-02` 标 `待审` 的必需完成条件一并闭合。

## 根因与范围

- **本步（`M-02-S1`）产品代码验收结果**：`0` 实现缺陷、`0` 验证缺口；在干净克隆 `/tmp/axiom-accept-axiom-v21-engine-correctness-and-compliance-c3`（检出 `483b26062d7b076784f53edfd2b407d9cef687d8`，验后已清理）独立复验：
  - **格式化、`.mbti` 与三目标静态检查**：`moon fmt --check`、`moon info --target native` / `js`（零漂移零分叉）、`moon check --deny-warn`（`native` / `js` / `core wasm-gc`）全部通过。
  - **独立 B1 人口全检**：`rg` 全扫 `src/` 非测试源码确认零裸 `== FieldSensitivity::Secret` 漏判；`FieldSensitivity::SecretPii` 已在 `src/core`（`annotations`/`schema`/`compile`/`compiler_passes`）、`src/runtime`（`controller`/`compliance`）、`src/async_computations`（`outbox`/`scheduled_trigger`）、`src/migration`（`manifest`/`diff`）与 `src/facade.mbt` 全仓闭合。
  - **三目标测试与 `R-04` 部分验证**：`src/core` `wasm-gc` `42/42`（+4）、受影响包与根包 `native` `309/309`（+14）、`js` 复跑 `309/309`（首跑因 `DEF-01` 为 `308/309`，全部 `M-02-S1` 新增测试 14/14 双目标全绿）；`AXIOM_Q06_SNAPSHOT` `v1_model_hash=3341b4f1603726b0f30e4f005e3418138f75c0f9b0baf4f432bfd50896feea2f`、`v2_model_hash=3979ad27ff7e6dbc9194379f349431b96a15c8905c80bce41cfc1f801410c92d` 与基线完全一致（默认 `Public` 省略编码零漂移）。
  - **4 项独立负向变异控制实证判别力**（`evidence/cycle-3/verifier_c3.txt`）：
    - `MC1`（禁用 `validate_pii_annotations`）：`core/v21_secret_pii_and_compile_test.mbt` 失败 2/4；
    - `MC2`（短路 `append_record_secret_values`）：`runtime/v21_secret_pii_runtime_test.mbt` 失败 1/1（`ssn_alice` 泄露）；
    - `MC3`（短路 `collect_target_record_secrets_in_tx`）：`async_computations/v21_secret_pii_channels_test.mbt` 失败 1/1（`api_secret` 泄露入 `_Outbox_.last_error`）；
    - `MC4`（短路 `encode_field_sensitivity`）：`migration/v21_sensitivity_manifest_wbtest.mbt` 失败 1/1（`model_hash` 未区分敏感度变化）。
  - **架构红线复核**：`src/core` 零 FFI、`native`/`js` `.mbti` 零分叉、零 `NestedDispatch`、零 Perceus 引用计数环、零违规下游/内部术语、既有测试零删减。
  - **顺带加固建议（非阻塞，可在 `M-02-S2` 顺手对齐）**：`ActionWriteContext::create_relation` / `update_relation`（`src/runtime/controller.mbt:390-427`）尚未像 `create_fact` / `update_fact` 那样将 `collect_secret_values_from_fields` 推入 `touched_secret_values`（虽 `ERStorage` 已对 `StorageError` 脱敏，补齐后可防止 action 捕获关系写错误再抛 `ActionFailed` 时回显关系密钥）。
- **关于 `DEF-01` 的根因与范围判定**：属 `M-01-S1` 遗留的并发测试同步缺陷（`异步竞态` / `A 验证体系缺陷`），已在上面写入完整缺陷卡片，按概念 8 分配至 `M-02-S2` 消除，不重开 `M-01`。

## 下一步要达成的结果

- **目标步**：`M-02-S2`（属于里程碑 `M-02`，覆盖 `REQ-05` 运行时部分与 `DEF-01` 闭合；本步完成后运行完整 `bash scripts/ci.sh` 并将 `M-02` 标为 `待审`）。
- **须成立的不变量与验收判定标准**：
  1. **`Controller::erase_subject` 多主体 `(record_name, subject_key_path)` 精确分桶隔离（`REQ-05` #1 / `D-05` #1）**：
     - 实体与关系的 PII 擦除分桶键升级为 `(record_name, subject_key_path)`。
     - 当同一表/关系行同时包含指向不同主体路径的 PII 列（例如 `sender_email` 归属 `sender_id`、`receiver_email` 归属 `receiver_id`）时：对 `sender` 执行 `Pseudonymize` 仅覆写 `sender` 对应路径的 PII 列，绝不触碰或误覆写对手方 `receiver` 的 PII 列；若同一行多个路径均命中同一 `subject_id`，则该行对应匹配列均被正确假名化；`Erase` 模式仍按 FK 拓扑序安全删除任一匹配路径命中的行。
  2. **`Pseudonymize` 允许覆写 `RecordStateMachine` / `ExternalProcess` 管辖列、仅跳过纯 `DataBased` 派生列（`REQ-05` #2 / `D-05` #2）**：
     - `Controller::erase_subject` 的 `Pseudonymize` 分支改用纯 `DataBased` 派生判定（`Schema::is_data_based_derived_field`），允许原子覆写由 `RecordStateMachine`、`StateMachine`、`ExternalProcess` 或 `ScheduledTrigger` 管辖的持久化 PII / `SecretPii` 列（不因通用 `is_derived_field` 被跳过），同时跳过纯 `DataBased` 派生列并保持 `Scheduler` 传播与 `Erase` 语义一致。
  3. **`ExternalBlobRef` 提取与严格提交后回收 + `PiiErasureHook` 增量默认兼容扩展（`REQ-05` #3 / `D-05` #3）**：
     - **事务内 Phase B 前采集**：在物理覆写（`Pseudonymize`）或删除（`Erase`）之前，提取目标行中 `StorageMode::ExternalBlobRef` 的待擦除/待假名化 PII / `SecretPii` 列所引用的全部 `ExternalBlobDescriptor`（去重），同时采集经 `redact_single_record_secrets` 剥离 `@secret`/`SecretPii` 明文后的擦除前记录快照（`PiiErasureSnapshot`）。
     - **严禁事务 `COMMIT` 前调用 `ExternalBlobStore::delete`**：确保当 `PiiErasureHook` 抛错或事务因并发冲突（如 PG `40001`）回滚时，已托管的外部 Blob 对象 `100%` 完好保留（`store.get(uri) is Some(_)`）；仅在数据库事务成功 `COMMIT` 后对 `blobs_to_delete` 逐一调用 `store.delete(desc.uri)`（删除失败包装为 `RuntimeError::Storage` 向上传播，不吞错）。
     - **零破坏向后兼容契约**：`pub(all) struct SubjectErasureReport` 现有字段完全不变；`pub(open) trait PiiErasureHook` 保留原 5 参数 `on_erase_subject`，新增带默认实现 `= _` 的 `on_erase_subject_with_context(Self, &@driver.TransactionConn, PiiErasureHookContext) -> Int32 raise RuntimeError = _`（默认转发至 `on_erase_subject`），`PiiErasureHookContext` 透传 `subject_kind`、`subject_id`、`mode`、`before_snapshots` 与 `external_blobs`；同步在 `src/facade.mbt` 重导出新增公共类型。
  4. **闭合 `DEF-01`（并发测试确定性握手）与顺带对称加固**：
     - 消除 `src/runtime/v21_row_lock_and_lock_records_test.mbt:391-418` 与 `src/async_computations/v21_outbox_concurrency_test.mbt:136-215` 中的裸 `@async.sleep` 竞速假设，改为确定性持锁/完成握手，确保 `native` 与 `js` 在并发全量测试负载下稳定 `0` 失败；顺手为 `ActionWriteContext::create_relation` / `update_relation` 补齐 `collect_secret_values_from_fields` 推入 `touched_secret_values`。
- **完成条件**：
  - 上述 3 项 `REQ-05` 运行时不变量均具备先红后绿双库（SQLite + 真实 PostgreSQL `127.0.0.1:55439`）与双目标（`native` + `js`）回归测试（覆盖多主体隔离、RSM/`ExternalProcess` 列假名化、`ExternalBlobRef` 提交后回收 + 钩子失败回滚保活 + 新旧 `PiiErasureHook` 双实现兼容），输出证据存至 `evidence/cycle-4/`。
  - `DEF-01` 已修复并附双目标连续稳定性验证证据。
  - 执行 `moon info && moon fmt`，核对 `src/facade.mbt` 与 `src/facade_test.mbt` 覆盖全部新增公开类型，运行完整 `bash scripts/ci.sh` 全绿退出 `0`（零警告、零 `.mbti` 分叉、既有测试零删减），将设计文档 `M-02` 标为 `待审`，提交检查点并写入客观「工作者提案」。
- **下一圈可二元判定的预期（c=4）**：
  1. `Controller::erase_subject` 在 SQLite 与真实 PostgreSQL、双目标下通过先红后绿回归：多主体行 `Pseudonymize` 仅覆写目标主体路径列不误伤对手方列；RSM 与 `ExternalProcess` 管辖列可被 `Pseudonymize` 正确覆写；`ExternalBlobRef` 在事务提交后被 `ExternalBlobStore::delete` 回收且在 `PiiErasureHook` 失败回滚时完好保留；既有 5 参数 `PiiErasureHook` 与新增 `on_erase_subject_with_context` 均工作且 `SubjectErasureReport` 字段零破坏。
  2. `DEF-01` 闭合：`v21_row_lock_and_lock_records_test.mbt` 与 `v21_outbox_concurrency_test.mbt` 移除裸 `sleep` 竞速，全量 `bash scripts/ci.sh` 在干净克隆上退出 `0`（零失败、零警告、零 `.mbti` 分叉）。
  3. 里程碑 `M-02` 全部验收命令与契约 `C-02` 通过，`M-02` 可标为 `已完成`（`REQ-05` 与 `REQ-06` 均闭合）。
- **预计投入**：工作者 15–22 分钟，验收者 7–10 分钟（含干净克隆完整 `bash scripts/ci.sh`）。

## 门禁

- **当前应红（先红后绿复现目标）**：
  - 多主体同行不同 `subject_key_path` `Pseudonymize` 隔离测试（修复前会误覆写对手方列）；
  - `Pseudonymize` 覆写 `RecordStateMachine` / `ExternalProcess` 管辖列测试（修复前因 `is_derived_field` 被跳过）；
  - `ExternalBlobRef` 提交后回收、钩子失败回滚保活及 `PiiErasureHook::on_erase_subject_with_context` 透传快照与 Blob 列表测试。
- **完成应绿（`M-02` 标 `待审` 全量门禁）**：
  - `bash scripts/ci.sh`（覆盖 `ensure-deps.sh`、`moon fmt --check`、`moon info` 零漂移零分叉、三目标 `moon check --deny-warn`、`src/core` `wasm-gc`、全仓 `native` 与 `js` 测试）退出 `0`。
- **不得退化**：
  - 既有全部 v2 测试、`M-01` 与 `M-02-S1` 新增测试（含既有 5 参数 `PiiErasureHook` 测试与 `MigrationManifest` / `AXIOM_Q06_SNAPSHOT` 哈希）零删减、零漂移、零失败。

## 工作者提案

- **步编号与代码检查点提交**：`M-02-S2`；代码检查点提交 `e142017`（随后追加文档/证据提交）。
- **修改与新增文件清单**：
  - `src/runtime/protocol.mbt`：新增 `PiiErasureSnapshot`、`PiiErasureHookContext` 结构体及构造函数；在 `pub(open) trait PiiErasureHook` 保留原 5 参数 `on_erase_subject`，新增默认实现 `= _` 的 `on_erase_subject_with_context` 转发至 `on_erase_subject`。
  - `src/runtime/controller.mbt`：新增 `Controller::notify_pii_erasure_hooks_with_context_in_tx` 并由 `notify_pii_erasure_hooks_in_tx` 委托；为 `ActionWriteContext::create_relation` / `update_relation` 补齐 `collect_secret_values_from_fields` 写入 `touched_secret_values`。
  - `src/runtime/compliance.mbt`：`Controller::erase_subject` 升级为 `(record_name, subject_key_path)` 分桶隔离（含自引用多路径合并）、`Pseudonymize` 改按 `Schema::data_based_derived_fields` 仅跳过纯 `DataBased` 派生列（允许覆写 RSM/`ExternalProcess`/`ScheduledTrigger` 列）、Phase B 前采集经 `redact_single_record_secrets` 脱敏的 `PiiErasureSnapshot` 与去重 `ExternalBlobDescriptor`、Phase E 调用 `notify_pii_erasure_hooks_with_context_in_tx`、数据库事务 `COMMIT` 成功后调用 `ExternalBlobStore::delete`（失败包装为 `RuntimeError::Storage` 向上传播）；`SubjectErasureReport` 字段零改动。
  - `src/facade.mbt`、`src/facade_test.mbt`、`src/runtime/pkg.generated.mbti`、`src/pkg.generated.mbti`：重导出并测试 `PiiErasureSnapshot`、`PiiErasureHookContext` 及 `notify_pii_erasure_hooks_with_context_in_tx`，重新生成并格式化 `.mbti`。
  - `src/runtime/v21_erase_subject_compliance_test.mbt`（新增）：SQLite + PostgreSQL 双库双目标回归测试（多主体实体与关系分桶隔离、RSM/`ExternalProcess`/`ScheduledTrigger` 列假名化、`ExternalBlobRef` 提交后回收 + 钩子失败回滚保活 + 新旧 `PiiErasureHook` 双实现 + `delete` 错误传播、`ActionWriteContext` 关系写密钥脱敏）。
  - `src/v21_erase_subject_rsm_ep_test.mbt`（新增）：根包 `@axiom` `ManagedRuntime` 端到端测试（真实 `RecordStateMachineHandle` + `ExternalProcessEngine` + `OutboxEngine` + `Count` + `ExternalBlobRef` + `PiiErasureHookContext`，SQLite + PostgreSQL）。
  - `src/runtime/v21_row_lock_and_lock_records_test.mbt`、`src/async_computations/v21_outbox_concurrency_test.mbt`：闭合 `DEF-01`，移除裸 `@async.sleep` 竞速假设，替换为确定性持锁/进入/释放握手。
- **实际投入**：约 20 分钟（含先红后绿、5 轮双目标 `DEF-01` 稳定性压测与完整 `bash scripts/ci.sh` 2m22s）。
- **验证命令、退出码与证据索引**：
  - 修复前先红复现：`moon test --target native ./src/runtime/v21_erase_subject_compliance_test.mbt` -> `Total tests: 3, passed: 0, failed: 3`（`docs/axiom-v21-engine-correctness-and-compliance/evidence/cycle-4/red_before_fix.txt`）。
  - `DEF-01` 稳定性 5 轮连续压测（native + js 各 5 轮）：`moon test --target native/js ./src/runtime/v21_row_lock_and_lock_records_test.mbt ./src/async_computations/v21_outbox_concurrency_test.mbt` -> 退出码 `0`（10/10 轮全绿，`docs/axiom-v21-engine-correctness-and-compliance/evidence/cycle-4/def01_stability.txt`）。
  - 全仓门禁：`bash scripts/ci.sh`（于检查点提交 `e142017` 上执行）-> 退出码 `0`（`moon fmt --check` 通过、`moon info` native/js `.mbti` 零漂移零分叉、三目标 `moon check --deny-warn` 零警告、`src/core` `wasm-gc` `42/42`、`native` `508/508`、`js` `507/507`、`AXIOM_Q06_SNAPSHOT` 哈希零漂移；`docs/axiom-v21-engine-correctness-and-compliance/evidence/cycle-4/ci_full.txt`）。
- **进度量本步实测值与来源**：剩余未闭合编号要求数实测 `5`（`REQ-05` 运行时部分与 `DEF-01` 已在 `e142017` 闭合，剩余 `REQ-07..REQ-11`；待验收者独立复验确认）。
- **里程碑状态与下一步请求**：已在设计文档中将 `M-02` 标为 `待审`，请求独立验收者执行圈 `c=4` 复验（核验 `M-02-S2`、`DEF-01` 闭合与 `M-02` 完整门禁）。
- **向主 agent 提过的问题及回答**：无。
