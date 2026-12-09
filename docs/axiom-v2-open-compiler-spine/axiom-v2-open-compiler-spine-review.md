# 设计评审账本

跨轮追加，不覆盖。类别：blocking（阻塞）、note（注意事项）、out-of-scope（范围外）。状态：open、closed、rebutted、note。

| id | 轮次 | 类别 | 攻击对象 | 后果或内容 | 状态 | 处置说明 |
|---|---|---|---|---|---|---|
| N-01 | d0 | note | D-02/D-06 | M-01 冻结 ComputationBinding 时建议直接提供强类型隔离提示字段（如 requires_serializable: Bool = false），避免 M-02 Pass 6 依赖 CustomComputationSpec.config 魔法字符串；Pass 1 亦应显式建模 TelemetryStream（emit_telemetry=true、无消费者 Get 保持 ReadOnlyQuery）与写交互 Ephemeral（persist_interaction_event=false）。 | note | |
| N-02 | d0 | note | D-07 | Controller::register_action 改为 -> Unit raise RuntimeError 时，除 src/activity/manager.mbt（ActivityManager::bind_controller）外，若干测试中的非 raise 辅助闭包（如 scoped_sequence_contract_test.mbt、scoped_sequence_host_boundary_test.mbt、pg_business_tx_and_post_commit_test.mbt）也需同步传播或处理错误；另确保 acquire_admission_snapshot 与 Controller::dispatch 统一读取 schema.effective_conditions 而非原始 interaction.conditions，以免漏掉外部 PolicyBinding 携带的 AdmissionSnapshot 锁。 | note | |
| N-03 | d0 | note | D-09 | pg_business_tx_and_post_commit_test.mbt 已断言 ActionWriteContext::dispatch 必须抛出 NestedDispatch，须保持该契约不变并仅在明确新方法或 BusinessTransactionScope 承载安全组合子派发；StateMachineHandle::event_interaction_names 提取交互名时，凡存在未以合取约束限定 interaction_name 的 _InteractionEvent_ 转移分支，必须退回通配订阅以防漏触发。 | note | |
| N-04 | d0 | note | D-10/D-08 | ComputationContext 目前为 pub(all) struct 且在跨包存在 11 处结构体字面量；新增 priv hooks 以支持 schedule_timer 时需改为 pub struct + ComputationContext::new 并同步这 11 处调用点（已验证与 RuntimeHook 互引用在三目标编译通过）；另建议在 apply_computation_output 处理 RecordPatch 时对无实际列变更做空写抑制，并确认 dispatch_event_source / 直接事实写路径对 after_propagation_before_finalize 的一致调用策略。 | note | |
| N-05 | d0 | note | evidence/d0/moonbit_v1_probe.txt | 立项期探针日志仅保留了 3 行摘要计数未附目标名称与命令（独立评审已用独立 MoonBit 1.0 工程在 wasm-gc/native/js 上亲自复现并验证 R-01 与 R-04 均成立）；后续证据文件建议保留完整命令与目标标识以便直接审计。 | note | |

## 评审结论（d0 · 首次立项的评审）

- **结论**：**`通过`**
- **四项评审条件核验**：
  1. **无未反驳阻塞问题**：逐条核验 `D-01..D-10`、`R-01..R-08` 与源码事实（`src/core`、`src/runtime`、`src/storage`、`src/computations`、`src/activity`、`src/migration`、`src/facade.mbt`），并在独立 MoonBit 1.0 沙箱工程中亲自复验 `@bigint.BigInt` `#derive(Eq, Debug)`、`pub(open) trait` 同步/异步默认方法（`= _`）跨包实现与 `&Trait` 派发及 `ComputationContext`/`RuntimeHook` 互引用在 `wasm-gc`/`native`/`js` 三目标编译与测试通过；零阻塞问题，记入 5 条非阻塞注意事项（`N-01..N-05`）。
  2. **验收契约与编号要求确立方式完备**：3 条核心目标分别对应完整契约 `C-01`、`C-02`、`C-03`，全部字段齐全，残余容忍为 `0` 与 Task「价值判断」一致，`REQ-01..REQ-07` 均有明确确立方式。
  3. **真实切片运行与估算分离**：3 份契约均在基线切片上实测计数与单位成本（`evidence/d0/baseline_slice_counts.txt`、`evidence/d0/slice_timing.txt`：`src/core` `wasm-gc` 5 次中位 `60ms`，`core+runtime` `531ms`，完整 `ci.sh` `127s`），未验证部分均列为 `R-05..R-08`，圈数估算 `C = 6` 标明假设且与硬预算分离。
  4. **风险与竖切**：`R-01..R-04` 立项期义务均已退休并复核成立，`R-05..R-08` 均有明确消除方式；`M-01` 为可编译、可独立验收并退休最高跨包兼容风险 `R-05` 的竖切片。
- **批准的下一步**：`M-01.1`（进入实现阶段，`status: 实现中`）。
