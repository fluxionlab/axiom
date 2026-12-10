# 设计评审账本

跨轮追加，不覆盖。类别：blocking（阻塞）、note（注意事项）、out-of-scope（范围外）。状态：open、closed、rebutted、note。

| id | 轮次 | 类别 | 攻击对象 | 后果或内容 | 状态 | 处置说明 |
|---|---|---|---|---|---|---|
| B-01 | d0 | blocking | D-05 / C-03 | 关键验证方法不真实（掩盖真实 Perceus 泄漏）：D-05 与 C-03 使用 /usr/bin/time -l moon test --target native src/perceus_stress_test.mbt 采样 RSS，实测该命令测量的是 moon CLI 自身 RSS（iters=2 与 iters=200 均为 ~18.1 MB RSS / ~9.8 MB peak footprint），而非被测原生测试进程（直接运行 ./_build/native/debug/test/axiom.blackbox_test.exe perceus_stress_test.mbt:0-1 为 ~14.8-15.0 MB RSS / ~5.5-5.7 MB peak footprint；evidence/d0/unit_costs_probe.txt 中直接运行因缺测试选择器在 0.01s PanicError 崩溃退出）。若沿用 moon test 包装及 1.15x+4MiB 上限，测试进程堆占用线性泄漏 2-3 倍仍可静默通过，导致 REQ-07 零泄漏判定失效（证据：evidence/d0/review_perceus_direct_probe.txt）。需改为 --build-only 后直接对原生测试二进制传选择器运行并校验退出码与 AXIOM_V2_PERCEUS 标记，重采直接二进制基线并完成负向资格化验证。 | open | |
| B-02 | d0 | blocking | C-02 / C-03 | 契约判定器存在假阳性析取缺口且缺负向资格化证明：1) check_schema_error_coverage.mjs:73 v2_invalid_decimal 匹配 Decimal( 或 InvalidPropertyType，因第 1 段已要求 SchemaError::InvalidPropertyType（如未知自定义类型），零 Decimal(precision,scale) 用例也会误过；2) check_mesh_archetype_contracts.mjs:57/58/61/87 的宽松析取分支分别放过 drain_due_triggers 超时退费、reserve_sequence_range + Retention::Cap、MigrationEngine + batch_size 以及 REQ-07 要求的其余 v2 引擎（Lookup/KeyedProjection/ScheduledTriggerEngine/MigrationEngine）；3) d0 仅资格化了 C-01，尚未对 C-02/C-03 的未知分支与负向漏项运行资格化探针。若不收紧，q06_contract_gaps 归 0 时仍会掩盖缺失的 REQ-03/05/06/07 核心义务。需将上述析取改为必需子能力合取检查，并在 d1 补充 C-02/C-03 负向资格化证据。 | open | |
| N-01 | d0 | note | C-01 | reference/check_facade_and_activity.mjs 的 facadeAliases 将 runtime::type:NodeId 映射为 ['ComputationNodeId','NodeId'] 并用 .some(...) 判定，仅保留 ComputationNodeId 时也会通过（需在 M-01 验收时同时核对 D-02 要求的 NodeId 暴露）；inRootMbti 扫描全文件 \b<name>\b 而非仅解析顶层导出行；docs/agent-project-profile.md 退役同步与 src/core/errors.mbt 过时 activityName 注释清理目前依赖量外完成条件核对，建议在 M-01/M-04 验收时显式核验或顺手收紧。 | note | |


## d0 · 独立评审结论：`需要修订`

- **核验范围与独立复核事实**：
  1. 复核 Git 基线 `dd76a96`、`src/activity/` 16 文件、`src/README.mbt.md -> ../README.mbt.md` 符号链接，独立重跑 `reference/count_progress.mjs` 复现 `C-01: 52`、`C-02: 29`、`C-03: 24`、`q06_contract_gaps = 105`、`unknown = 0`。
  2. 独立核验 7 个活跃子包 `pkg.generated.mbti`：47 个缺失门面符号之间零重名冲突（仅既有 `real_dictionary_table_name` 已由 `storage` 导出）；`src/core/errors.mbt` 全部 21 个 `SchemaError` 变体在 `src/core/` 中均有活跃 `raise` 点；`D-04` 所需的全部 Axiom v2 API（`HierarchyMatch`、`LookupSpec`、`KeyedProjectionSpec`、`LatestBySpec`、`RecordStateMachineSpec`、`ExternalProcessSpec`、`ExternalBlobRef`、`reserve_sequence_range`、`read_replica_driver`、`erase_subject`、`TakeoverWithBackfill`）均已在对应子包 `.mbti` 中就绪。
  3. 现场复测 Perceus 原生采样（证据：`evidence/d0/review_perceus_direct_probe.txt`），证伪 `D-05` / `C-03` 中 `/usr/bin/time -l moon test --target native ...` 采样有效性（实为 `moon` CLI 自身 ~18.1 MB RSS，掩盖实际测试进程 ~14.8–15.0 MB RSS / ~5.5–5.7 MB peak footprint）。
  4. 逐行审查 3 份可执行判定器，发现 `C-02`（`v2_invalid_decimal`）与 `C-03`（第 57/58/61/87 行）存在宽松 `|` 析取假阳性且缺少 `C-02`/`C-03` 负向资格化证明。
- **评审四条件核对**：
  1. **无未反驳阻塞问题**：未满足（存在 `B-01`、`B-02` 两项 `open` 阻塞问题）。
  2. **核心目标契约与全称编号要求确立方式**：部分满足（三份契约结构完整、残余容忍为 `0` 与 Task 一致、`REQ-01..REQ-08` 全映射，但 `C-02`/`C-03` 存在 `B-01`/`B-02` 判定器定义缺口）。
  3. **真实切片运行、单位成本与估算/硬预算分离**：部分满足（`C-01`/`C-02` 切片及 `C = 6` 估算与硬预算分离合格，但 `C-03` Perceus 切片受 `B-01` 影响未采集真实原生测试二进制）。
  4. **风险清单与首里程碑竖切**：已满足（`R-01..R-05` 均有消除方式与分支、无立项期未退休返工义务，`M-01` 为可编译可全仓 CI 验收的竖切片）。
- **结论**：`需要修订`（`design-round` 推进至 `1/3`）。主 agent 在 `d1` 存快照 `design-d1` 后一次闭合 `B-01` 与 `B-02` 并重跑受影响契约切片与资格化探针，即可进入 `d1` 复核。
