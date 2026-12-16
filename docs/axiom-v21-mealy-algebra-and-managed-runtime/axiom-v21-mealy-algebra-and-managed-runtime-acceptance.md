# 验收记录：Axiom v2.1 声明式准入、Mealy 状态机代数闭合与托管运行时（Q-02）

## 未闭合缺陷

无（Cycle 2 独立验收 `M-01-S2` / 代码检查点 `6085cbf0d9908b1ced97dd34e18c61f04b50dd20` 已**接受**，`REQ-03` 闭合且里程碑 `M-01` 完整 `bash scripts/ci.sh` 在干净克隆上 100% 通过，零阻塞缺陷、零验证缺口；`M-01` 已转 `已完成`，当前里程碑推进至 `M-02`（`开放`）第一步 `M-02-S1`）。

## 根因与范围

- 基线提交：`d7c99f55754c75939ce1340fa59e6b94f6423883`（`bash scripts/ci.sh` 全绿：`wasm-gc` `48/48`、`native` `531/531`、`js` `530/530`）。
- 已验收里程碑 `M-01`（`已完成`，`REQ-01..REQ-03` 闭合）：
  - Cycle 1 检查点 `da9b0c40f2b026b9171d51a18a956855d9e8ada1`（`REQ-01` B1 8 类型 `RecordReader` + `REQ-02` `Condition.violation_code`/`PolicyDecision`/结构化 `AdmissionDenied` 与 `ActionRejected`/脱敏/Manifest 非默认编码；证据见 `evidence/cycle-1/verifier_c1_report.txt`）。
  - Cycle 2 检查点 `6085cbf0d9908b1ced97dd34e18c61f04b50dd20`（`REQ-03` `AdmissionLockMode::RelatedRecordLock` 编译校验、Pass 5/Pass 6、Manifest 编码、全局拓扑序零死锁加锁与外键 TOCTOU 重验；干净克隆全量 `bash scripts/ci.sh` `wasm-gc` `50/50`、`native` `539/539`、`js` `538/538`、`AXIOM_Q06_SNAPSHOT` 三项哈希零漂移、3 项独立负向变异控制全部精准拦截；证据见 `evidence/cycle-2/verifier_c2_report.txt`）。
- 本步归属里程碑 `M-02` 第一步（`M-02-S1`，范围：`REQ-04`、`REQ-05` 及风险 `R-03` 实证；`M-02` 保持 `开放`，待 `M-02-S2` 完成 `REQ-06` 与完整 `bash scripts/ci.sh` 后再标 `待审`）。

## 下一步要达成的结果

- **目标步**：`M-02-S1`（里程碑 `M-02` 第一步，覆盖 `REQ-04`、`REQ-05` 及风险 `R-03` 验证，依设计决定 `D-04`、`D-05`、评审注意事项 `N-03` #1/#3 与契约 `C-02` 执行）。
- **必须成立的不变量与完成条件**：
  1. **`REQ-04`（`BoolExp::FieldRef` 全仓闭合 + Mealy `RecordStateTransferSpec` 多源状态与宿主谓词）**：
     - `@core.BoolExp` 新增 `FieldRef(lhs~ : String, op~ : ScalarCompareOp, rhs~ : String)` 及便捷构造器 `BoolExp::field_ref(lhs, op, rhs)`，闭合全仓 7 个活跃子包与根包全部 `@core.BoolExp` 匹配点（含 `referenced_keys`、`bool_exp_to_match_exp` 映射到 `@storage.MatchExp::FieldRef`、编译期校验、Pass 2/3/5、`MigrationManifest` 编码 `tag: "FieldRef"` 与 `src/facade.mbt` 同步导出），在 `native`/`js`/`src/core wasm-gc` `--deny-warn` 下零警告且不改变既有不含 `FieldRef` Schema 的 manifest 哈希；
     - `@core.RecordStateTransferSpec` 新增 `from_states : Array[String]`（默认 `[]`，兼容既有单 `current` 构造器；辅以 `source_states()` 与 `RecordStateTransferSpec::from_many(...)` 便捷构造）与 `host_match : BoolExp?`（默认 `None`）；
     - `Schema::compile` 校验 `source_states()` 非空且全部属于宿主状态机声明的 `states`，校验 `host_match` 中全部引用列属于 `host` 实体且禁止 `HierarchyMatch`（含负控：非法源状态、未知宿主列、含 `HierarchyMatch` 必须在编译期报错拒绝）；Pass 2/3/5 将 `host_match.referenced_keys()` 完整纳入宿主依赖、活跃 `old_record` 列与索引分析；
     - `MigrationManifest` 对默认 `from_states == []` 与 `host_match == None` 省略编码（确保 `AXIOM_Q06_SNAPSHOT` 三项哈希零漂移），非默认变更时确定性改变 manifest 哈希；
     - 运行时 `RecordStateMachineHandle` 在锁定/读取宿主行后以 `source_states().contains(current_state)` 与 `host_match` 合取判定可触发转移，支持同一交互事件按宿主字段或列间 `FieldRef` 关系确定性分流至不同 `next` 状态（多条同时命中不同 `next` 仍按既有歧义规则报错）；数据库级 CAS 预期态须匹配当前实际命中的源状态而非单一 `tr.current`，且自环行锁判定覆盖 `source_states().contains(tr.next)`（`N-03` #1）；
     - 双库（SQLite + PostgreSQL `127.0.0.1:55439`）、双目标（`native` + `js`）先红后绿 + 负控实证覆盖多源合流、宿主字面量与列间 `FieldRef` 比较分流、不满足 `host_match` 不转移、歧义拒绝与并发 CAS 竞争。
  2. **`REQ-05`（`RecordStateMachineSpec` 动态初态 `initial_state_rules` 与插入即原子物化）与风险 `R-03` 实证**：
     - `@core.RecordStateMachineSpec` 新增 `initial_state_rules : Array[(BoolExp, String)]`（默认 `[]`），编译期校验每条规则的 `BoolExp` 引用列属于 `host` 且禁止 `HierarchyMatch`、目标状态属于 `rsm.states`（含编译期负控）；`MigrationManifest` 仅在非空时序列化（默认空数组零哈希漂移，非空变更确定性改变哈希）；
     - 覆盖 `Controller`、`ActionWriteContext`、`BusinessTransactionScope` 全部 `create_fact` / `create_facts_batch` 写入路径：在 `DerivedFieldGuard` 校验之后、SQL `INSERT` 执行之前，按规则声明顺序结合实体字面量 `default_value` 求值 `initial_state_rules`（未命中回退 `initial_state`），对未配置自定义 `compute_value_name` 的目标状态直接原子写入初始 `state_property`，对声明了 `version_property` 且缺失/`Null` 的行直接原子写入 `0L`（绝不写入只读 `fence_property`）；
     - 数据库层将 `state_property` 与 `version_property` 声明为 `nullable=false`（`NOT NULL`）时，单条插入与批量插入均直接原子成功；同事务内紧接 `create_fact`/`create_facts_batch` 的读取立即可见真实初态与版本号 `0`；
     - `RecordStateMachineHandle::compute_full` 同步支持 `initial_state_rules`（兼容自定义 `compute_value_name` 与迁移重建路径），当宿主行 `state_property` 已为合法非空状态且 `version_property`（若声明）已非空时幂等跳过，不重复发射多余 `Update` 事件；
     - 实证风险 `R-03`：在 SQLite 与 PostgreSQL、`native` 与 `js` 上全量运行既有 RSM 合约/模糊测试与 `src/migration` 全量测试，验证零回归与事件语义兼容。
  3. **步边界与接口卫生**：
     - 仅推进 `M-02-S1`（不越界提前改动 `REQ-06` 或 `M-03`），不将 `M-02` 标为 `待审`（保持 `开放`）；
     - 执行 `moon info && moon fmt`，确认 `native`/`js` `.mbti` 零漂移零分叉，`src/facade.mbt` 同步导出全部新增公共类型/构造器，既有业务测试零删减，`AXIOM_Q06_SNAPSHOT` 三项哈希零漂移；
     - 运行受影响验证道（`src/core` `--target wasm-gc`、`src/core`/`src/storage`/`src/runtime`/`src/computations`/`src/migration`/根包 `--target native` 与 `--target js`）全部通过，提交干净检查点并推送至 `origin axiom-v21-mealy-algebra-and-managed-runtime`。
- **下一圈（Cycle 3）可二元判定的预期**：
  1. `@core.BoolExp::FieldRef` 全仓闭合（`src/core` `wasm-gc` 与全仓 `native`/`js` `--deny-warn` 零警告），`RecordStateTransferSpec` 多源 `from_states` 与 `host_match`（含列间 `FieldRef`、Pass 2/3/5、CAS 实态与自环锁及 Manifest 非默认编码）在 SQLite + PostgreSQL、`native` + `js` 正负控全绿。
  2. `RecordStateMachineSpec` `initial_state_rules` 与 `create_fact`/`create_facts_batch` 插入即原子物化初始 `state_property` 与 `version_property = 0` 通过 `NOT NULL` 约束、同事务立即可见、`compute_full` 幂等跳过验证，且既有 RSM 合约/模糊测试与 `src/migration` 测试全绿（具备退休 `R-03` 的实证）。
  3. 受影响包双目标 + `src/core` `wasm-gc`、`moon fmt --check`、`moon info` 零分叉与 `AXIOM_Q06_SNAPSHOT` 三项哈希零漂移全部通过，形成干净检查点提交且未越界改动 `REQ-06`/`M-03`。
- **预计投入**：工作者约 `25–30` 分钟，验收者约 `10–12` 分钟。

## 门禁

- **当前应红（完成本步应转绿）**：
  - `src/core` `BoolExp::FieldRef`、`RecordStateTransferSpec`（`from_states` + `host_match`）与 `RecordStateMachineSpec`（`initial_state_rules`）编译校验正负控及 Pass 2/3/5 测试（`wasm-gc` + `native` + `js`）；
  - `src/migration` `BoolExp::FieldRef`、`from_states`/`host_match`/`initial_state_rules` Manifest 非默认编码与默认零漂移测试；
  - Mealy 多源合流 + `host_match`（含 `FieldRef` 列间比较）分流、动态初态 + `NOT NULL` 插入即物化（`Controller`/`ActionWriteContext`/`BusinessTransactionScope` 单插与批插）、同事务立即可见与 `compute_full` 幂等跳过测试（SQLite + PG，`native` + `js`）。
- **不得退化（完成本步须保持全绿）**：
  - `moon fmt --check`、`moon info` native/js 零分叉、`moon check --deny-warn`（`native` + `js` + `src/core wasm-gc`）；
  - `src/core`（`wasm-gc`/`native`/`js`）、`src/storage`、`src/runtime`、`src/computations`、`src/migration`、根包（`native` + `js`）全量测试，含全部既有 RSM 合约/模糊测试与 `M-01`（`REQ-01..REQ-03`）回归；
  - `AXIOM_Q06_SNAPSHOT` 三项哈希与基线（`v1=3341b4f1...`、`v2=3979ad27...`、`diff=b7123ddb...`）逐字符一致。

## 工作者提案

- **目标步与代码检查点提交**：`M-02-S1`（`REQ-04`、`REQ-05` 及风险 `R-03` 实证），代码检查点提交 `423a9ee7c76b81db3428fed50aa29c4842d35812`；里程碑 `M-02` 保持 `开放`（待 `M-02-S2` 完成 `REQ-06` 后再标 `待审`）。
- **交付与修改文件清单（共 28 个文件，零改动 `REQ-06`/`M-03`）**：
  - `src/core/`：`bool_exp.mbt`（`BoolExp::FieldRef`、`BoolExp::field_ref`、`referenced_keys`）、`computation.mbt`（`RecordStateTransferSpec.from_states`/`host_match`/`from_many`/`source_states`、`RecordStateMachineSpec.initial_state_rules`）、`schema.mbt`、`compile.mbt`（编译期校验与 Theorem 2 宿主非 owned 依赖提取）、`compiler_passes.mbt`（Pass 2/3/5）、`pkg.generated.mbti`（`moon info` 自动生成）、`v21_mealy_rsm_and_field_ref_test.mbt`（新增 3 项编译/Pass 3/Pass 5/Theorem 2 正负控单测）。
  - `src/storage/`：`table_map.mbt`（`bool_exp_to_match_exp` 映射 `FieldRef`）、`schema_dialect.mbt`（DDL 约束编译与本地求值闭合 `FieldRef`）。
  - `src/runtime/`：`rsm_init.mbt`（新增：`materialize_rsm_initial_fields` / `materialize_rsm_initial_fields_batch`，含 3VL `BoolExp`/`FieldRef` 求值、字面量 `default_value` 叠加、显式非空 `default_value` 保护与 `fence_property` 只读保护）、`admission_snapshot.mbt`（`compile_admission_bool_exp` 闭合 `FieldRef`）、`controller.mbt`（`eval_payload_bool_exp` 闭合 `FieldRef`；`ActionWriteContext` / `Controller` 的 `create_fact`/`create_facts_batch`/`create_relation` 接入原子物化）、`business_transaction.mbt`（`BusinessTransactionScope` / `StorageTransactionScope` 的 `create_fact`/`create_facts_batch`/`create_relation` 接入原子物化）。
  - `src/computations/`：`expr_eval.mbt`（3VL `FieldRef` 求值）、`agg_common.mbt`、`extremum.mbt`、`scoped_sequence.mbt`、`deps_common.mbt`、`keyed_projection.mbt`（全量传递 `lookup_field` 闭合 `FieldRef`）、`record_state_machine.mbt`（`resolve_initial_state`、`initial_state_rules` 支持、`data_dep_sources`、`needs_pg_self_loop_row_lock` 覆盖 `source_states().contains(tr.next)` 与 `host_match`、`host_match` 合取过滤与不满足 `Skip`、多源 `source_states()` 匹配与 CAS 实际 `matched_cur_state`）、`v21_mealy_rsm_and_atomic_init_test.mbt`（新增 4 项 SQLite + PG 双库合同与并发测试）。
  - `src/async_computations/`：`outbox.mbt`（`eval_bool_exp_on_fields` 闭合 `FieldRef`）、`scheduled_trigger.mbt`（`collect_bool_exp_root_keys`/`collect_bool_exp_related_entities` 闭合 `FieldRef`）。
  - `src/migration/`：`manifest.mbt`（`BoolExp::FieldRef` 编码及 `from_states`/`host_match`/`initial_state_rules` 非默认编码，默认值零输出）、`recompute_executor.mbt`（`decode_bool_exp_json` 解码 `FieldRef`）、`dependency_graph.mbt`（`extract_bool_exp_atom_keys` 提取 `FieldRef` `lhs`/`rhs`）、`v21_manifest_non_default_wbtest.mbt`（新增 1 项编解码与非默认哈希测试）。
  - 根包 `src/`：`v21_mealy_rsm_facade_test.mbt`（新增 1 项 `@axiom` 门面 + `OutboxSpec` `FieldRef` 双库测试）。
- **验证命令与退出码（输出均落盘于 `docs/axiom-v21-mealy-algebra-and-managed-runtime/evidence/cycle-3/`）**：
  - `moon info --target native && moon info --target js` + `diff -u`：`exit 0`（`MBTI_NATIVE_JS_PARITY=OK`，`evidence/cycle-3/mbti_diff.txt`）；
  - `moon fmt --check`：`exit 0`；
  - `moon check --deny-warn --target wasm-gc ./src/core` / `--target native` / `--target js`：`exit 0`（零警告）；
  - `moon test --target wasm-gc ./src/core`：`exit 0`（`53/53`，+3）；
  - `moon test --target native`：`exit 0`（`548/548`，+9，含全量既有 RSM 合约/模糊测试、PG 并发压测与 `src/migration` 全量测试）；
  - `NODE_PATH="$PWD/node_modules" moon test --target js`：`exit 0`（`547/547`，+9）；
  - `AXIOM_Q06_SNAPSHOT`（SQLite + PG，`native` + `js`）：`v1_model_hash=3341b4f1603726b0f30e4f005e3418138f75c0f9b0baf4f432bfd50896feea2f`、`v2_model_hash=3979ad27ff7e6dbc9194379f349431b96a15c8905c80bce41cfc1f801410c92d`、`diff_hash=b7123ddbea02cabf26d3afff0edf3d965b34d891a2652259fc62725cbd4e62cf`（与基线逐字符一致）；
  - 证据索引：`evidence/cycle-3/worker_m02_s1_gates.txt`、`evidence/cycle-3/mbti_diff.txt`、`evidence/cycle-3/b2_field_ref_and_mealy_population.txt`。
- **进度量本步观测与下一步建议**：
  - 本步自测进度量参考：`剩余未闭合编号要求数(down)` 预计 `9 -> 7`（`REQ-04`、`REQ-05`；待 Cycle 3 验收者独立复验判定，并评估退休风险 `R-03`）；
  - 建议下一步：`M-02-S2`（`REQ-06` `ExternalProcessSpec.co_owned_properties` + `DerivedFieldGuard` 受保护交互守卫放行与 `settle_host_match` 幂等跳过 + `M-02` 完整 `bash scripts/ci.sh` 待审门禁）。
- **实际投入与提问记录**：活动墙钟约 `29` 分钟；未向主 agent 提问，未请求复评或换量。
