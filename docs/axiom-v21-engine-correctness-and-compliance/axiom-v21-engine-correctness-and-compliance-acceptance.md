# 验收记录：axiom-v21-engine-correctness-and-compliance

## 未闭合缺陷

无（`M-02` 已闭合；`DEF-01` 已于提交 `e142017` 闭合并在干净克隆完整 `bash scripts/ci.sh` 与独立 JS 5 轮稳定性压测下 100% 复验通过，新进入里程碑 `M-03` 当前无未闭合缺陷）。

## 根因与范围

- **本圈（`c=4` / `M-02-S2` 与里程碑 `M-02` 全量验收）独立复验结果**：`0` 实现缺陷、`0` 验证缺口；在干净克隆 `/tmp/axiom-accept-axiom-v21-engine-correctness-and-compliance-c4`（检出 `e142017d7676499f57df148853c52d8690942af9`，验后已清理）独立完成全部复验：
  - **完整 `bash scripts/ci.sh` 一次全绿**（墙钟 `2m27s`，退出码 `0`）：
    - `[1/6]` `moon fmt --check` 通过；
    - `[2/6]` `moon info` native/js `.mbti` 零漂移零分叉通过；
    - `[3/6]` `moon check --deny-warn`（`native` / `js`）零警告通过；
    - `[4/6]` `src/core` `--target wasm-gc` `42/42` 通过；
    - `[5/6]` `moon test --target native` `508/508` 通过（含 `AXIOM_V2_PERCEUS:iters=200,dispatches=800`）；
    - `[6/6]` `NODE_PATH="$PWD/node_modules" moon test --target js` `507/507` 通过；
    - `AXIOM_Q06_SNAPSHOT` `v1_model_hash=3341b4f1603726b0f30e4f005e3418138f75c0f9b0baf4f432bfd50896feea2f`、`v2_model_hash=3979ad27ff7e6dbc9194379f349431b96a15c8905c80bce41cfc1f801410c92d` 与基线完全一致（`R-04` `M-02` 范围零漂移实证通过）。
  - **结构与向后兼容核查**：
    - `SubjectErasureReport` 在 `src/runtime/pkg.generated.mbti` 相对基线 `95f3173` 零改动；
    - `PiiErasureHook` 保留原 5 参数 `on_erase_subject` 并增补默认转发 `on_erase_subject_with_context(..., PiiErasureHookContext) -> Int32 raise RuntimeError = _`，新旧钩子在双库测试与根包门面均通过；
    - B1 人口全扫确认 `src/` 非测试源码零裸 `FieldSensitivity::Secret` 漏判；
    - `483b260..e142017` 零测试删减、零违规术语、零 Perceus 环。
  - **4 项独立负向变异控制实证判别力**（`evidence/cycle-4/verifier_c4.txt`）：
    - `MC1`（将 `bkey` 退化为单一 `rec_name`）：`v21_erase_subject_compliance_test.mbt` 失败 4/8（SQLite 与 PG 多主体与 Blob 隔离测试均报错）；
    - `MC2`（将 `is_pure_data_based_derived` 退化为 `derived_guard.is_derived_field`）：`v21_erase_subject_compliance_test.mbt` 失败 2/8 且 `src/v21_erase_subject_rsm_ep_test.mbt` 失败 2/2；
    - `MC3a`（禁用提交后 `ExternalBlobStore::delete`）：`v21_erase_subject_compliance_test.mbt` 失败 3/8；
    - `MC3b`（将 `ExternalBlobStore::delete` 提前至事务内 Phase E 钩子前执行）：`v21_erase_subject_compliance_test.mbt` 失败 2/8（SQLite 与 PG 钩子失败回滚保活断言精确捕获）。
  - **`DEF-01` 闭合独立复验**：`v21_row_lock_and_lock_records_test.mbt` 与 `v21_outbox_concurrency_test.mbt` 已彻底移除裸 `@async.sleep` 竞速假设并改为确定性持锁/释放握手；干净克隆中全量 `ci.sh` 首跑零失败，且独立 `--target js` 连续 5 轮压测 `5/5` 全绿（`3/3` 每轮）。
  - **里程碑结论**：`REQ-05`、`REQ-06` 与契约 `C-02` 100% 闭合，`M-02` 标为 `已完成`（`milestones: 2/4`，`progress: 11, 8, 7, 6, 5`，`current-milestone: M-03`）。

## 下一步要达成的结果

- **目标步**：`M-03-S1`（属于里程碑 `M-03`，覆盖 `REQ-07`、`REQ-08` 与风险 `R-05` 退休；完成后 `M-03` 保持 `开放`，等待 `M-03-S2` 实现 `REQ-09` 后标 `待审`）。
- **须成立的不变量与验收判定标准**：
  1. **`DataBased` 派生属性列非空 `default_value` 新建宿主初算（`REQ-07` #1 / `D-07` #1）**：
     - 当事实实体的某属性绑定了纯 `DataBased` 派生计算（如 `Count`/`Summation`/`Average`/`Min`/`Max`/`Lookup` 等）且该属性声明了非空 `default_value`（如 `0`、`0.0`、`""`、`false`）时：在源记录已存在的前提下新建宿主行，调度器 Phase A 必须对该派生属性执行 `compute_full` 回扫初算并收敛为真实派生值，不得因列值已由默认值填充非空而跳过初算。
     - `EventBased` 计算（如 `StateMachine`/`RecordStateMachine` 初始态）保持原有初值判定语义不退化。
  2. **`Keyed GroupBy` 可选 `auto_create_host : Bool`（`REQ-07` #2 / `D-07` #2-#3，退休风险 `R-05`）**：
     - `@core.ComputationBinding` 支持可选 `auto_create_host : Bool`（默认 `false` 保持全部既有声明与 `JoinKeySpec` 零破坏兼容）；在 `Schema::compile` 期强制校验 `auto_create_host == true` 时仅允许搭配非空 `JoinKeySpec::KeyEquiJoin`、非派生目标宿主实体与 `Keyed GroupBy` 聚合算子（`Count`/`Summation`/`WeightedSummation`/`Average`/`Every`/`Any`/`Min`/`Max`/`LatestBy`），违反约束必须编译报错（同时按 `R-05` 预设分支明确并发幂等唯一性前提）。
     - 运行时覆盖 `agg_common`（阿贝尔群算子）与 `extremum`（`Min`/`Max`/`LatestBy`）共享宿主解析路径：当源记录写入且连接键源字段全非 `Null` 而目标分组宿主不存在时，在当前事务内按等值连接键幂等自动创建缺失宿主行并完成聚合更新；源连接键存在 `Null` 时安全跳过不建空键宿主；宿主表存在其他必填无默认值非连接键列时清晰报错而非静默吞错。
     - **退休 `R-05`（PG 双连接真实并发幂等）**：在真实 PostgreSQL（`127.0.0.1:55439`）下，多连接并发插入指向同一尚未存在分组键的新源记录时，零主键/唯一键冲突逃逸失败、宿主表恰好收敛为唯一 1 行、聚合值（如 `Count`/`Summation`/`Max`）精确无漂移。
     - **`MigrationManifest` 同步（守护 `R-04`）**：仅当 `auto_create_host == true` 时编码至 manifest，默认 `false` 省略序列化，确保既有 `MigrationManifest` 与 `AXIOM_Q06_SNAPSHOT` 哈希 100% 零漂移。
  3. **`RecordStateMachine` 乐观锁漏洞封堵与编译期严格校验（`REQ-08` / `D-08`）**：
     - **运行时 Fail-Closed**：当 `RecordStateMachineSpec` 已配置 `expected_version_path` 或 `expected_fence_path` 时，若触发事件在该路径下缺失、非整数或为 `Null`，严禁静默回退读取 `host_rec.get(prop)` 自比较放行；必须按对应冲突类型（`VersionConflict` / `FenceLost`）经 `cas_conflict_policy` 处置（`FailWithConflict` 时抛 `ConcurrencyConflict` 拒绝，`IgnoreStale` 时安全 `Skip`）。未配置 `expected_*_path`（`None`）时保持原有语义兼容。
     - **编译期严格校验与豁免**：`RecordStateMachineSpec` 新增默认 `false` 的豁免标志 `allow_implicit_cas_paths : Bool`；`CompileOptions` 新增 `enforce_explicit_rsm_cas_paths : Bool`（`default()` 与 `legacy_compat()` 为 `false`，`CompileOptions::strict()` 为 `true`）。当 `enforce_explicit_rsm_cas_paths == true` 时，凡声明了 `version_property` 或 `fence_property` 且存在转移规则且未显式设 `allow_implicit_cas_paths=true` 的状态机，若未提供对应 `expected_*_path`，编译期必抛 `SchemaError` 拒绝；显式提供路径或显式豁免后编译通过。
- **完成条件**：
  - 上述 3 项不变量与 `R-05` 并发幂等均具备先红后绿双库（SQLite + 真实 PostgreSQL `127.0.0.1:55439`）与双目标（`native` + `js`；`src/core` 含 `wasm-gc`）回归与编译负控测试，证据存至 `evidence/cycle-5/`。
  - 执行 `moon info && moon fmt`，核对 `src/facade.mbt` / `src/facade_test.mbt` 对齐新增公开类型/参数且 native/js `.mbti` 零分叉；受影响子包（`core`/`runtime`/`computations`/`migration`/`src`）三目标零警告全绿，`AXIOM_Q06_SNAPSHOT` 哈希零漂移，既有测试零删减。
  - `M-03` 保持 `开放`，提交代码检查点并写入客观「工作者提案」。
- **下一圈可二元判定的预期（c=5）**：
  1. `DataBased` 派生属性列带非空 `default_value` 新建宿主时在双库双目标下先红后绿正确初算，且 `Keyed GroupBy` `auto_create_host=true`（覆盖阿贝尔群与 `Min`/`Max`/`LatestBy`）在 SQLite 与真实 PostgreSQL（含 PG 双连接并发建同一分组宿主）下幂等收敛无冲突、无计数漂移，实证退休 `R-05`。
  2. `RecordStateMachine` 在已配置 `expected_version_path`/`expected_fence_path` 但事件缺失或为 `Null` 时 Fail-Closed 拒绝（`FailWithConflict` 抛 `VersionConflict`/`FenceLost`，`IgnoreStale` 跳过），且 `CompileOptions::strict()` / `enforce_explicit_rsm_cas_paths=true` 拒绝缺路径状态机而 `allow_implicit_cas_paths=true` 与 `default()` 均通过。
  3. `src/core` `wasm-gc` 与受影响子包（`core`/`runtime`/`computations`/`migration`/`src`）在 `native` 与 `js` 双目标零警告全绿，`native`/`js` `.mbti` 零分叉，既有 `MigrationManifest` 与 `AXIOM_Q06_SNAPSHOT` 哈希零漂移。
- **预计投入**：工作者 16–24 分钟，验收者 6–10 分钟。

## 门禁

- **当前应红（`M-03-S1` 先红后绿复现目标）**：
  - 带非空 `default_value` 的 `DataBased` 派生列新建宿主初算回归测试（修复前跳过 `compute_full` 保持默认值）；
  - `Keyed GroupBy` `auto_create_host=true` 自动建组与 PG 双连接并发建组测试；
  - `RecordStateMachine` 已配置 `expected_version_path`/`expected_fence_path` 但事件缺失/`Null` 时的 Fail-Closed 拒绝测试（修复前静默自比较放行）与 `CompileOptions::strict()` 缺路径编译拒绝测试。
- **完成应绿（`M-03-S1` 验收命令）**：
  - `moon fmt --check`
  - `moon info`（`native` 与 `js` `.mbti` 零漂移零分叉）
  - `moon check --deny-warn --target native && moon check --deny-warn --target js && moon check --deny-warn --target wasm-gc ./src/core && moon test --target wasm-gc ./src/core`
  - `moon test --target native ./src/core ./src/runtime ./src/computations ./src/migration ./src`
  - `NODE_PATH="$PWD/node_modules" moon test --target js ./src/core ./src/runtime ./src/computations ./src/migration ./src`
- **不得退化**：
  - 既有全部 v2 测试、模糊测试、`M-01` / `M-02` 新增测试及 `MigrationManifest` / `AXIOM_Q06_SNAPSHOT` 哈希零删减、零漂移、零失败。

## 工作者提案

（待 `M-03-S1` 工作者填写）
