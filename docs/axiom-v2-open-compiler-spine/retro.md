# 运行记录：`axiom-v2-open-compiler-spine`

本任务属于队列 `/Users/camus/Work/fluxionlab/axiom/docs/axiom-v2-architecture/axiom-v2-architecture.md`。主 agent 在任何终止出口（状态头 status 为 已完成、停止尝试、不可实现 或 协议失败）向用户报告之后，使用 `prompt/skill/new-antigravity-session.md` 中的方法启动一个新的 chat，prompt 为 `Please execute /Users/camus/Work/fluxionlab/axiom/docs/axiom-v2-architecture/axiom-v2-architecture.md`，启动参数 `-w /Users/camus/Work/fluxionlab/axiom --model gemini-4-neon-high`，只要启动就可以结束，不要自己执行队列文档。主会话中断后恢复的主 agent 到终态时同样执行本条。

- 生成印记：`generated-by: orchestrated-task | template-sha256: 3fd969da1032 | generated-at: 2026-12-09`
- 任务文件：`docs/axiom-v2-open-compiler-spine/axiom-v2-open-compiler-spine-task.md`
- 设计文档：`docs/axiom-v2-open-compiler-spine/axiom-v2-open-compiler-spine.md`
- 执行环境说明：Antigravity（子 agent 经原生 `invoke_subagent` `TypeName="self"` `Model="inherit"` 派发，续用/答复经 `send_message`；环境不按单次子 agent 上报 token/费用，故「本轮用量」记为「无」）

---

## Round d0 · 主 agent（首次立项）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：完成任务文件生成与首次立项七部分设计文档编写，已以最小实验退休立项期风险 `R-01..R-04` 并完成全量基线 `bash scripts/ci.sh` 与真实切片计时采样；准备派发独立评审（首次立项的评审）。
- **对上一轮预期的核对**：无（首轮）。
- **本轮预期与预计投入**：独立评审核验四个通过条件，如无阻塞问题则进入 `M-01.1`（预计独立评审墙钟 ~3–5 min）。
- **偏离做法说明**：无。
- **证据位置**：
  - `docs/axiom-v2-open-compiler-spine/evidence/d0/population_probe.txt`
  - `docs/axiom-v2-open-compiler-spine/evidence/d0/moonbit_v1_probe.txt`
  - `docs/axiom-v2-open-compiler-spine/evidence/d0/slice_timing.txt`
  - `docs/axiom-v2-open-compiler-spine/evidence/d0/baseline_slice_counts.txt`
- **本轮用量**：无
- **活动墙钟**：~8 min（含完整基线 `bash scripts/ci.sh` 127s）
- **下一步**：派发独立评审（进入方式：首次立项的评审）。

## Round d0 · 独立评审（首次立项的评审）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：`通过`（四项评审条件全部满足；0 条阻塞问题，5 条注意事项 `N-01..N-05` 记入评审账本；已更新状态头为 `status: 实现中`、`next-step: M-01.1`，并初始化验收记录「下一步要达成的结果」）。
- **对上一轮预期的核对**：
  - 预期 1（独立评审核验四个通过条件，无阻塞问题则进入 `M-01.1`）：**命中**（证据：`docs/axiom-v2-open-compiler-spine/axiom-v2-open-compiler-spine-review.md`）。
  - 预期 2（独立评审墙钟 ~3–5 min）：**命中**（活动墙钟 ~4 min）。
- **本轮预期与预计投入**：见 `docs/axiom-v2-open-compiler-spine/axiom-v2-open-compiler-spine-acceptance.md`「下一步要达成的结果」（`M-01.1` 三条可二元判定预期；预计工作者 `10–15 min`、验收者 `4–6 min`）。
- **偏离做法说明**：无（独立核验 `R-01`/`R-04` 时在 scratch 沙箱工程对 `@bigint.BigInt`、`pub(open) trait` 同步/异步默认方法 `= _` 跨包实现与 `&Trait` 派发及 `ComputationContext`/`RuntimeHook` 互引用执行了三目标编译与测试验证，未触碰仓库源码）。
- **证据位置**：
  - `docs/axiom-v2-open-compiler-spine/axiom-v2-open-compiler-spine-review.md`
  - `docs/axiom-v2-open-compiler-spine/axiom-v2-open-compiler-spine-acceptance.md`
  - `docs/axiom-v2-open-compiler-spine/axiom-v2-open-compiler-spine.md`（状态头）
- **本轮用量**：无
- **活动墙钟**：~4 min
- **下一步**：主 agent 按 `status: 实现中` 派发工作者执行 `M-01.1`。

---

## Cycle 1 · 主 agent（派发工作者 `M-01.1`）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：独立评审 `d0` 结论为 `通过`（0 阻塞，5 条注意 `N-01..N-05`），状态头已更新为 `status: 实现中`、`next-step: M-01.1`，与验收记录一致；现派发新工作者执行 `M-01.1`。
- **对上一轮预期的核对**：命中（独立评审 `d0` 一次通过）。
- **本轮预期与预计投入**：按验收记录 `M-01.1` 预期执行（预计工作者墙钟 `10–15 min`）。
- **偏离做法说明**：无。
- **证据位置**：`docs/axiom-v2-open-compiler-spine/axiom-v2-open-compiler-spine-review.md`、`docs/axiom-v2-open-compiler-spine/axiom-v2-open-compiler-spine-acceptance.md`
- **本轮用量**：无
- **活动墙钟**：<1 min
- **下一步**：等待工作者 `M-01.1` 完成检查点提交与「工作者提案」。

## Cycle 1 · 工作者（`M-01.1`）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：完成 `M-01.1` 全部 v2 纯无环 AST、`DecimalValue`、`sha256_hex`、`CompiledSchemaPlan` 骨架及跨包穷尽匹配与 `src/migration/sha256.mbt` 复用委托，已提交检查点 `2ed0d267b0757427d6565baa0df8b763514dfa18` 并填写「工作者提案」，里程碑 `M-01` 保持 `开放` 待验收者复验后进入 `M-01.2`。
- **对上一轮预期的核对**：
  - 预期 1（`src/core` `wasm-gc` check + test 退出码 `0`）：**命中**（零警告，`16/16` 通过，证据：`evidence/cycle-1/m01_1_verification.txt`）。
  - 预期 2（全仓 `native`/`js` `moon check --deny-warn` 退出码 `0` 且 `src/core` 双目标测试通过）：**命中**（零警告，`src/core` 双目标 `16/16` 通过，`.mbti` native/js `diff -u` 零差异；附加 `core+runtime+migration` native `44/44` 通过，证据：`evidence/cycle-1/m01_1_verification.txt`、`evidence/cycle-1/m01_1_downstream_sanity.txt`）。
  - 预期 3（`src/core/pkg.generated.mbti` 导出全部 24 项 v2 核心 AST 符号且 `src/migration/sha256.mbt` 委托 `@core.sha256_hex`）：**命中**（`24/24` 符号齐全、全量 `114` 公开类型零闭包/零 `Ref`/全量 `#derive(Eq, @debug.Debug)`、`CompiledSchemaPlan` 零反向引用，证据：`evidence/cycle-1/m01_1_symbol_and_purity_audit.txt`）。
- **本轮预期与预计投入**：交付验收者执行 Cycle 1 增量复验；若接受，下一步进入 `M-01.2`（预计工作者 `10–15 min`）。
- **偏离做法说明**：无（遵循 `N-01` 提前在 `ComputationBinding` 冻结强类型 `requires_serializable : Bool = false` 字段并在 `InteractionExecutionPlan` 冻结 `emit_telemetry : Bool`；遵循 `N-05` 在证据文件中完整保留命令与目标名称）。
- **证据位置**：
  - 检查点提交：`2ed0d267b0757427d6565baa0df8b763514dfa18`
  - `docs/axiom-v2-open-compiler-spine/evidence/cycle-1/m01_1_verification.txt`
  - `docs/axiom-v2-open-compiler-spine/evidence/cycle-1/m01_1_symbol_and_purity_audit.txt`
  - `docs/axiom-v2-open-compiler-spine/evidence/cycle-1/m01_1_downstream_sanity.txt`
  - `docs/axiom-v2-open-compiler-spine/axiom-v2-open-compiler-spine-acceptance.md`（「工作者提案」段）
- **本轮用量**：无
- **活动墙钟**：~12 min
- **下一步**：交由独立验收者复验 `M-01.1`。

---

## Cycle 1 · 主 agent（派发验收者 `cycle 1`）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：核对工作者 `M-01.1` 已提交检查点 `2ed0d267b0757427d6565baa0df8b763514dfa18` 并填写「工作者提案」，现派发新验收者执行 `cycle 1` 独立复验。
- **对上一轮预期的核对**：待验收者独立判定。
- **本轮预期与预计投入**：验收者在干净克隆上复验 `M-01.1` 并更新进度量与 `next-step`（预计墙钟 `4–6 min`）。
- **偏离做法说明**：无。
- **证据位置**：commit `2ed0d267b0757427d6565baa0df8b763514dfa18`、`docs/axiom-v2-open-compiler-spine/axiom-v2-open-compiler-spine-acceptance.md`
- **本轮用量**：无
- **活动墙钟**：<1 min
- **下一步**：等待验收者 `cycle 1` 返回结论。

## Cycle 1 · 验收者（复验 `M-01.1`）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：**`接受`**（在提交 `2ed0d267b0757427d6565baa0df8b763514dfa18` 的干净克隆上独立复验 `M-01.1` 全部门禁、符号、纯度与无环审计通过，0 个阻塞缺陷；已记录进度并换量、`cycle` 推进至 `1/6`，`next-step` 推进至 `M-01.2`；里程碑 `M-01` 维持 `开放` 待 `M-01.2` 标 `待审`）。
- **对上一轮预期的核对**：
  - 预期 1（`src/core` `wasm-gc` `moon check --deny-warn` + `moon test` 退出码 `0`）：**命中**（零警告，`16/16` 通过，证据：`evidence/cycle-1/verifier_m01_1_clean_clone.txt`）。
  - 预期 2（全仓 `native`/`js` `moon check --deny-warn` 退出码 `0` 且 `src/core` 双目标测试通过）：**命中**（零警告，`src/core` native/js 均 `16/16` 通过，`.mbti` 零漂移零分叉，另抽查 `migration`/`runtime`/`activity` native `54/54` 全绿，证据：`evidence/cycle-1/verifier_m01_1_clean_clone.txt`）。
  - 预期 3（`src/core/pkg.generated.mbti` 导出全部 24 项 v2 AST 符号且 `src/migration/sha256.mbt` 委托 `@core.sha256_hex`）：**命中**（独立审计 `24/24` 符号齐全、9/9 旧 Spec `::new` 齐全、`114/114` 公开类型零闭包/零 `Ref`/零 `mut`/全量 `#derive(Eq, @debug.Debug)`、`CompiledSchemaPlan` 零反向引用、`src/migration/sha256.mbt` 零重复常量且实现字节级等价，证据：`evidence/cycle-1/verifier_m01_1_clean_clone.txt`）。
  - 偏离核对：工作者无不当偏离（按 `N-01` 在 `ComputationBinding` 提前冻结 `requires_serializable` 并在 `InteractionExecutionPlan` 冻结 `emit_telemetry`，按 `N-05` 在证据文件保留完整命令与目标名称）。
- **进度量更新与换量理由**：
  - 先按原口径实测记入 `progress append 6`（`core_v2_symbols_and_contracts_missing(down): 30, 6`：`src/core` 24 项目标符号已全部归零，剩余 6 项均为 `M-03` 规划的 `src/runtime` 符号）。
  - 因原指标在 `M-01` 范围内已到终点（无法反映 `M-01.2` 剩余工作），按「进度量」规范换量为 `m01_compile_theorems_and_c01_gates_missing(down): 7`（涵盖 `Schema::compile` 导出、`Schema::new` 委托 `legacy_compat`、定理 1/2/3、契约 `C-01` 正/负向套件含坏真值自检、全仓 `bash scripts/ci.sh` 绿灯 7 项二元门禁，序列保留为 `30, 6 || 7`）。
- **本轮预期与预计投入**：见 `docs/axiom-v2-open-compiler-spine/axiom-v2-open-compiler-spine-acceptance.md`「下一步要达成的结果」（`M-01.2` 三条可二元判定预期；预计工作者墙钟 `12–18 min`、验收者全量复验墙钟 `6–9 min`）。
- **偏离做法说明**：无。
- **证据位置**：
  - `docs/axiom-v2-open-compiler-spine/evidence/cycle-1/verifier_m01_1_clean_clone.txt`
  - `docs/axiom-v2-open-compiler-spine/axiom-v2-open-compiler-spine-acceptance.md`
  - `docs/axiom-v2-open-compiler-spine/axiom-v2-open-compiler-spine.md`（状态头）
- **本轮用量**：无
- **活动墙钟**：~5 min
- **下一步**：主 agent 派发新工作者执行 `M-01.2`。

---

## Cycle 2 · 主 agent（派发工作者 `M-01.2`）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：验收者 `cycle 1` 判定 `M-01.1` 为 **`接受`**（0 阻塞缺陷，进度量已记录 `6` 并换量为 `m01_compile_theorems_and_c01_gates_missing(down): 7`），状态头与验收记录一致指向 `M-01.2`；现派发新工作者执行 `M-01.2`。
- **对上一轮预期的核对**：命中（验收者 `cycle 1` 独立干净克隆复验通过）。
- **本轮预期与预计投入**：按验收记录 `M-01.2` 预期执行（预计工作者墙钟 `12–18 min`）。
- **偏离做法说明**：无。
- **证据位置**：`docs/axiom-v2-open-compiler-spine/axiom-v2-open-compiler-spine-acceptance.md`、`docs/axiom-v2-open-compiler-spine/evidence/cycle-1/verifier_m01_1_clean_clone.txt`
- **本轮用量**：无
- **活动墙钟**：<1 min
- **下一步**：等待工作者 `M-01.2` 完成检查点提交、标 `M-01` 为 `待审` 并写入「工作者提案」。

---

## Cycle 2 · 主 agent（回答工作者 `M-01.2` 提问）
- **模型与强度**：Gemini 4 Neon · High
- **问题**：全仓有 2 处既有测试（`src/computations/computations_test.mbt` L2355-2390 与 `src/declaration_taboo_fuzz_test.mbt` L1478-1560）特意用 `Schema::new` 构造环路并断言 `ctrl.build_source_map()` 抛出 `RuntimeError::CyclicComputationDependency`；应采用方案 A（修改 2 处测试）还是方案 B（在 `CompileOptions` 增加 `enforce_acyclic_dependencies`，仅 `legacy_compat` 为 `false`）？
- **回答**：采用**方案 B**，已登记为新决定 **`D-11`**（不改动冻结项、不放宽 `Schema::compile` 定理 2）：`CompileOptions::default()` 中 `enforce_acyclic_dependencies = true`（`Schema::compile` 始终编译期强制拦截全部环路并抛 `SchemaError::CyclicDependency`），仅 `CompileOptions::legacy_compat()` 设为 `false`，从而 100% 零改动保留既有 270 项测试及运行期 `Scheduler` 环路检测回归覆盖；同时所有编译图遍历必须带 `visited` 防环保护。
- **是否构成决定**：是，已登记 `D-11`。
- **活动墙钟**：<1 min


## Cycle 2 · 工作者（`M-01.2`）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：完成 `M-01.2` 全部要求（`Schema::compile` 多模块组装与内联脱糖、`Schema::new` 委托 `CompileOptions::legacy_compat()`、`D-11` `enforce_acyclic_dependencies`、定理 1/2/3 与 `ExternalProcess`/`RecordStateMachine` 受控协同特例、全量 v2 声明校验、契约 `C-01` 测试套件及 4 项坏真值敏感性自检），已提交检查点 `72092b1fd9fcb86f8406aea8a1e08b38ef7443bc` 与 `f5e44b312eaa9e714ef73408922242183d5f2f45`，全仓 `bash scripts/ci.sh` 一次性全绿，里程碑 **`M-01` 标为 `待审`** 并已填写「工作者提案」。
- **对上一轮预期的核对**：
  - 预期 1（`src/core` `wasm-gc` `moon check --deny-warn` + `moon test` 退出码 `0`）：**命中**（零警告，`23/23` 通过，证据：`evidence/cycle-2/m01_2_ci_full.txt`）。
  - 预期 2（`m01_compile_theorems_and_c01_gates_missing` 从 `7` 降至 `0`）：**命中**（7/7 二元门禁齐全，114/114 公开类型零纯度违例，4/4 坏真值变异均即时变红，证据：`evidence/cycle-2/c01_purity_and_gates_audit.txt`、`evidence/cycle-2/c01_bad_truth_sensitivity.txt`）。
  - 预期 3（`bash scripts/ci.sh` 全仓退出码 `0` 且 `M-01` 标 `待审`）：**命中**（`moon fmt --check`、`.mbti` native/js 零漂移零分叉、`wasm-gc` `23/23`、`native` `280/280`、`js` `280/280`，证据：`evidence/cycle-2/m01_2_ci_full.txt`）。
- **本轮预期与预计投入**：交付独立验收者在提交 `f5e44b312eaa9e714ef73408922242183d5f2f45` 干净克隆上全量复验 `M-01`（含完整 `bash scripts/ci.sh` 与 `C-01` 坏真值核验）；若通过，进入 `M-02.1`（预计验收者墙钟 `6–9 min`）。
- **偏离做法说明**：无（首轮 `bash scripts/ci.sh` 暴露 `find_declared_property_on_record` 未覆盖 `MergedEntity`/`MergedRelation.common_properties` 导致 16 项历史测试报错，已在根因层统一改为经 `Entity::find_property`/`Relation::find_property` 解析并补齐 `C-01` 回归测试，再次运行完整 `bash scripts/ci.sh` 280/280 全绿）。
- **证据位置**：
  - 检查点提交：`72092b1fd9fcb86f8406aea8a1e08b38ef7443bc`、`f5e44b312eaa9e714ef73408922242183d5f2f45`（HEAD）
  - `docs/axiom-v2-open-compiler-spine/evidence/cycle-2/m01_2_ci_full.txt`
  - `docs/axiom-v2-open-compiler-spine/evidence/cycle-2/c01_purity_and_gates_audit.txt`
  - `docs/axiom-v2-open-compiler-spine/evidence/cycle-2/c01_bad_truth_sensitivity.txt`
  - `docs/axiom-v2-open-compiler-spine/axiom-v2-open-compiler-spine-acceptance.md`（「工作者提案」段）
- **本轮用量**：无
- **活动墙钟**：~16 min
- **下一步**：交由独立验收者复验 `M-01`（Cycle 2）。

---

## Cycle 2 · 主 agent（派发验收者 `cycle 2`）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：核对工作者 `M-01.2` 已提交检查点 `72092b1fd9fcb86f8406aea8a1e08b38ef7443bc` / `f5e44b312eaa9e714ef73408922242183d5f2f45`、将 `M-01` 标为 `待审` 并填写「工作者提案」，现派发新验收者执行 `cycle 2` 干净克隆全量复验。
- **对上一轮预期的核对**：待验收者独立判定。
- **本轮预期与预计投入**：验收者在干净克隆上全量复验 `M-01`（含契约 `C-01` 与完整 `bash scripts/ci.sh`），预计墙钟 `6–9 min`。
- **偏离做法说明**：无。
- **证据位置**：commit `f5e44b312eaa9e714ef73408922242183d5f2f45`、`docs/axiom-v2-open-compiler-spine/axiom-v2-open-compiler-spine-acceptance.md`
- **本轮用量**：无
- **活动墙钟**：<1 min
- **下一步**：等待验收者 `cycle 2` 返回结论。


## Cycle 2 · 验收者（复验 `M-01.2` 及里程碑 `M-01` 待审全量核验）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：**`接受`**（在提交 `f5e44b312eaa9e714ef73408922242183d5f2f45` 干净克隆上完成 `M-01` 全量复验，全仓 `bash scripts/ci.sh`、`C-01` 契约、结构纯度、4/4 独立坏真值变异与 16 项对抗性边缘探针含 150-seed `DecimalValue` 全部通过，0 个阻塞缺陷、0 个验证缺口；里程碑 **`M-01` 标为 `已完成`**，风险 **`R-05` 标为 `已退休`**，`milestones` 推进至 `1/3`、`risks` 推进至 `5/8`、`current-milestone` 切换至 `M-02`、`cycle` 推进至 `2/6`、`next-step` 推进至 `M-02.1`）。
- **对上一轮预期的核对**：
  - 预期 1（`src/core` `wasm-gc` `moon check --deny-warn` + `moon test` 退出码 `0`，契约 `C-01` 正/负向矩阵全通过）：**命中**（零警告，`23/23` 通过；另独立复验 4/4 运行期坏真值变异均即时变红，16 项对抗性边缘探针在三目标 `24/24` 通过，证据：`evidence/cycle-2/verifier_m01_full_clean_clone.txt`）。
  - 预期 2（`m01_compile_theorems_and_c01_gates_missing` 从 `7` 降至 `0`）：**命中**（独立审计 7/7 二元门禁全部达成，114/114 公开类型零闭包/零 `Ref`/零 `mut`/全量 `#derive(Eq, @debug.Debug)`、零 FFI、`CompiledSchemaPlan` 24 个可达类型零反向引用、`Schema::new` 单一委托 `legacy_compat`、`src/migration/sha256.mbt` 单一委托 `@core.sha256_hex`，证据：`evidence/cycle-2/verifier_m01_full_clean_clone.txt`）。
  - 预期 3（`bash scripts/ci.sh` 全仓退出码 `0`，里程碑 `M-01` 标 `待审` 并退休 `R-05`）：**命中**（干净克隆 `bash scripts/ci.sh` 耗时 `149s`，`moon fmt --check`、`.mbti` 零漂移零分叉、`wasm-gc` `23/23`、`native` `280/280`、`js` `280/280` 全绿，证据：`evidence/cycle-2/verifier_m01_full_clean_clone.txt`）。
  - 偏离与新决定核对：工作者无不当偏离；主 agent 登记的 `D-11`（`CompileOptions.enforce_acyclic_dependencies`，`default()=true` 保持 `Schema::compile` 对定理 2 零放宽，仅 `legacy_compat()=false` 保护 2 处历史运行期环路测试且图遍历防环终止）合理且未放宽任何冻结约束。
- **进度量更新与换量理由**：
  - 按 `M-01` 口径记录实测值 `progress append 0`（`m01_compile_theorems_and_c01_gates_missing(down): 30, 6 || 7, 0`）。
  - 因 `M-01` 已完成并进入 `M-02`，按圈计划换量为 `compiler_passes_missing(down)`，实测 `src/core/compile.mbt` 中 Pass 1–Pass 6 均为占位空数组（`0/6`），记入初值 `6`（序列 `30, 6 || 7, 0 || 6`）。
- **里程碑 `M-01` 估算核对点（设计第 7 节）**：
  - `M-01` 实测耗用 `2` 圈（预计 `2` 圈），0 阻塞缺陷、0 再入；工作者墙钟 `12 min` / `16 min`、验收者墙钟 `5 min` / `6 min` 均落在预计区间内。剩余 `M-02`（1 步）+ `M-03`（2 步）共 3 步，当前 `cycle = 2/6` 仍留有 1 圈缓冲，原估算 `C = 6` 可信，无需复评。
- **本轮预期与预计投入**：见 `docs/axiom-v2-open-compiler-spine/axiom-v2-open-compiler-spine-acceptance.md`「下一步要达成的结果」（`M-02.1` 三条可二元判定预期；预计工作者墙钟 `12–18 min`、验收者墙钟 `6–9 min`）。
- **偏离做法说明**：无。
- **证据位置**：
  - `docs/axiom-v2-open-compiler-spine/evidence/cycle-2/verifier_m01_full_clean_clone.txt`
  - `docs/axiom-v2-open-compiler-spine/axiom-v2-open-compiler-spine-acceptance.md`
  - `docs/axiom-v2-open-compiler-spine/axiom-v2-open-compiler-spine.md`（状态头与 `R-05` 状态）
- **本轮用量**：无
- **活动墙钟**：~6 min（含干净克隆完整 `bash scripts/ci.sh` 149s、4/4 独立坏真值复验与 16 项对抗性探针三目标实测）
- **下一步**：主 agent 派发新工作者执行 `M-02.1`。

---

## Cycle 3 · 主 agent（派发工作者 `M-02.1`）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：验收者 `cycle 2` 判定 `M-01.2` 与里程碑 `M-01` 为 **`接受`**（`M-01` 已标 `已完成`、风险 `R-05` 已退休、`milestones: 1/3`、`risks: 5/8`，估算 `C = 6` 核对可信）；进度量已换量为 `compiler_passes_missing(down): 6`，`next-step` 指向 `M-02.1`。现派发新工作者执行 `M-02.1`。
- **对上一轮预期的核对**：命中（验收者 `cycle 2` 全量干净克隆复验零缺陷通过）。
- **本轮预期与预计投入**：按验收记录 `M-02.1` 预期执行（预计工作者墙钟 `12–18 min`）。
- **偏离做法说明**：无。
- **证据位置**：`docs/axiom-v2-open-compiler-spine/axiom-v2-open-compiler-spine-acceptance.md`、`docs/axiom-v2-open-compiler-spine/evidence/cycle-2/verifier_m01_full_clean_clone.txt`
- **本轮用量**：无
- **活动墙钟**：<1 min
- **下一步**：等待工作者 `M-02.1` 完成检查点提交、标 `M-02` 为 `待审` 并写入「工作者提案」。


## Cycle 3 · 工作者（`M-02.1`）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：完成 `M-02.1` 全部要求（`CompiledSchemaPlan` 六大纯函数反向推导 Pass 1–Pass 6、共享交互名收窄提取器 `extract_constrained_interaction_names`、`CompiledSchemaPlan` 定向查询与全 6 Pass 诊断 `explain()` API、契约 `C-02` 全 6 Pass 正/负向矩阵 + 40-seed 确定性 `mulberry32` 多模块 10 重不变量判定器 + 150-seed 扩展压测 + 5/5 坏真值敏感性自检），已提交检查点 `1ebc74189b21839d5ff405866a47c642591cafa3`，全仓 `bash scripts/ci.sh` 一次性全绿（`wasm-gc` `31/31`、`native` `288/288`、`js` `288/288`），里程碑 **`M-02` 标为 `待审`** 并已填写「工作者提案」。
- **对上一轮预期的核对**：
  - 预期 1（`src/core` `wasm-gc` `moon check --deny-warn` + `moon test` 退出码 `0`，契约 `C-02` 正/负向矩阵与 40-seed 判定器全通）：**命中**（零警告，`31/31` 通过；另 150-seed 扩展压测零失败、5/5 坏真值变异即时变红且还原后全绿，证据：`evidence/cycle-3/c02_bad_truth_sensitivity.txt`、`evidence/cycle-3/m02_1_ci_full.txt`）。
  - 预期 2（`compiler_passes_missing` 从 `6` 降至 `0`，纯度与无环审计通过）：**命中**（6/6 Pass 完整产出，114/114 公开类型零闭包/零 `Ref`/零 `mut`/零 FFI/全量 `#derive(Eq, @debug.Debug)`，`CompiledSchemaPlan` 24 个可达类型零反向引用，证据：`evidence/cycle-3/c02_purity_and_gates_audit.txt`）。
  - 预期 3（全仓 `bash scripts/ci.sh` 退出码 `0`，`M-02` 标 `待审`）：**命中**（`moon fmt --check` 通过、`.mbti` native/js 零漂移零分叉、`wasm-gc` `31/31`、`native` `288/288`、`js` `288/288`，耗时 `2m31s`，退出码 `0`，证据：`evidence/cycle-3/m02_1_ci_full.txt`）。
- **本轮预期与预计投入**：交付独立验收者在提交 `1ebc74189b21839d5ff405866a47c642591cafa3` 干净克隆上全量复验 `M-02`（契约 `C-02` + 全仓 `bash scripts/ci.sh`）；若通过，进入 `M-03.1`（预计验收者墙钟 `6–9 min`）。
- **偏离做法说明**：无（首轮运行契约 `C-02` 测试暴露 `EventSource` 端口活跃度检查未过滤带 `interaction_names` / `trigger_interaction_names` 交互限定的 `OutboxSpec` / `ExternalProcessSpec`，已在 `src/core/compiler_passes.mbt` 根因修复并全量复验通过）。
- **证据位置**：
  - 检查点提交：`1ebc74189b21839d5ff405866a47c642591cafa3`
  - `docs/axiom-v2-open-compiler-spine/evidence/cycle-3/m02_1_ci_full.txt`
  - `docs/axiom-v2-open-compiler-spine/evidence/cycle-3/c02_bad_truth_sensitivity.txt`
  - `docs/axiom-v2-open-compiler-spine/evidence/cycle-3/c02_purity_and_gates_audit.txt`
  - `docs/axiom-v2-open-compiler-spine/axiom-v2-open-compiler-spine-acceptance.md`（「工作者提案」段）
- **本轮用量**：无
- **活动墙钟**：~14 min
- **下一步**：交由独立验收者复验 `M-02`（Cycle 3）。

---

## Cycle 3 · 主 agent（派发验收者 `cycle 3`）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：核对工作者 `M-02.1` 已提交检查点 `1ebc74189b21839d5ff405866a47c642591cafa3`、将 `M-02` 标为 `待审` 并填写「工作者提案」，现派发新验收者执行 `cycle 3` 干净克隆全量复验。
- **对上一轮预期的核对**：待验收者独立判定。
- **本轮预期与预计投入**：验收者在干净克隆上全量复验 `M-02`（含契约 `C-02` 与完整 `bash scripts/ci.sh`），预计墙钟 `6–9 min`。
- **偏离做法说明**：无。
- **证据位置**：commit `1ebc74189b21839d5ff405866a47c642591cafa3`、`docs/axiom-v2-open-compiler-spine/axiom-v2-open-compiler-spine-acceptance.md`
- **本轮用量**：无
- **活动墙钟**：<1 min
- **下一步**：等待验收者 `cycle 3` 返回结论。


## Cycle 3 · 验收者（复验 `M-02.1` 及里程碑 `M-02` 待审全量核验）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：**`不接受`**（在提交 `1ebc74189b21839d5ff405866a47c642591cafa3` 干净克隆上完成全仓 `bash scripts/ci.sh`、纯度/无环审计、150-seed 压测与 3/3 坏真值变异独立复验，均通过；但在对抗性审查中发现并实测复现了 **3 个阻塞实现缺陷**：`D-C3-01` Pass 4 `MergedEntity`/`MergedRelation` 及嵌套视图丢失 `@secret`/`@pii`/`@storageMode`、`D-C3-02` Pass 2/3 `attribute_query=[]`/`["*"]` 配合 `match_exp=Some(...)` 误剪枝与漏标 `requires_full_old_record_snapshot`、`D-C3-03` Pass 3 传统 `property_name` 连接表漏标 `"source"`/`"target"`。里程碑 **`M-02` 恢复为 `开放`**，风险 `R-06` 保持 `开放`，`compiler_passes_missing` 记入实测值 `3`（Pass 1/5/6 已闭合，Pass 2/3/4 阻塞），`cycle` 推进至 `3/6`，`next-step` 保持 `M-02.1` 交工作者修复）。
- **对上一轮预期的核对**：
  - 预期 1（`src/core` `wasm-gc` `moon check --deny-warn` + `moon test` 退出码 `0`，契约 `C-02` 全 6 Pass 矩阵与 40-seed 判定器通过）：**命中**（零警告，`31/31` 通过；独立 150-seed 压测零失败，3/3 独立坏真值变异均即时变红，证据：`evidence/cycle-3/verifier_m02_clean_clone.txt`）。
  - 预期 2（`compiler_passes_missing` 从 `6` 降至 `0`、零误剪枝、零漏推导）：**未命中**（干净克隆对抗性复现 `ADV-1`/`ADV-1b`/`ADV-2`/`ADV-2b`/`ADV-2c`/`ADV-3` 6 项探针全红，暴露 Pass 2/3/4 的 3 个阻塞实现缺陷 `D-C3-01..D-C3-03`；实测 `compiler_passes_missing = 3`，证据：`evidence/cycle-3/verifier_m02_clean_clone.txt`）。
  - 预期 3（`bash scripts/ci.sh` 全仓退出码 `0`，`M-02` 标 `待审` 并可退休 `R-06`）：**未命中（部分命中）**（干净克隆 `bash scripts/ci.sh` 耗时 `2m20s` 退出码 `0`，`wasm-gc` `31/31`、`native` `288/288`、`js` `288/288` 且 `.mbti` 零漂移零分叉、114/114 公开类型纯度与无环审计通过；但因存在 3 个阻塞缺陷，`M-02` 不能接受且 `R-06` 暂不退休，证据：`evidence/cycle-3/verifier_m02_clean_clone.txt`）。
  - 偏离核对：工作者无不当偏离。
- **进度量更新**：`progress append 3`（`compiler_passes_missing(down): 30, 6 || 7, 0 || 6, 3`；Pass 1/5/6 独立复验闭合，Pass 2/3/4 存在 3 个阻塞缺陷）。
- **本轮预期与预计投入**：见 `docs/axiom-v2-open-compiler-spine/axiom-v2-open-compiler-spine-acceptance.md`「下一步要达成的结果」（续用同一步 `M-02.1` 修复 `D-C3-01..D-C3-03` 及全部同类项并扩展 `C-02` 回归与坏真值留证；预计工作者墙钟 `6–10 min`，验收者全量复验墙钟 `5–7 min`）。
- **偏离做法说明**：无。
- **证据位置**：
  - `docs/axiom-v2-open-compiler-spine/evidence/cycle-3/verifier_m02_clean_clone.txt`
  - `docs/axiom-v2-open-compiler-spine/axiom-v2-open-compiler-spine-acceptance.md`
  - `docs/axiom-v2-open-compiler-spine/axiom-v2-open-compiler-spine.md`（状态头）
- **本轮用量**：无
- **活动墙钟**：~6 min（含干净克隆完整 `bash scripts/ci.sh` 2m20s、纯度审计、150-seed 压测、3/3 独立坏真值复验与 6 项对抗性复现探针）
- **下一步**：主 agent 续用 `M-02.1` 工作者（转述「下一步要达成的结果」与「未闭合缺陷」`D-C3-01..D-C3-03`）。

---

## Cycle 4 · 主 agent（续用工作者 `M-02.1` · 第 1 次续用）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：验收者 `cycle 3` 判定 `M-02.1` 为 **`不接受`**（发现 3 个阻塞实现缺陷 `D-C3-01`、`D-C3-02`、`D-C3-03`，里程碑 `M-02` 恢复为 `开放`，进度量 `compiler_passes_missing = 3`）；按协议续用同一工作者 `M-02.1`（`398eabb2-0f1b-44d8-938e-177034deb98f`，第 1/2 次续用）闭合全部未闭合缺陷及同类范围。
- **对上一轮预期的核对**：部分未命中（`bash scripts/ci.sh` 与 Pass 1/5/6 通过，但对抗性复验在 Pass 4 视图合并、Pass 2/3 全字段通配投影与 Pass 3 连接表旧值活跃度检出 3 处阻塞缺陷）。
- **本轮预期与预计投入**：按验收记录 `M-02.1` 预期执行（预计工作者墙钟 `6–10 min`）。
- **偏离做法说明**：无。
- **证据位置**：`docs/axiom-v2-open-compiler-spine/axiom-v2-open-compiler-spine-acceptance.md`、`docs/axiom-v2-open-compiler-spine/evidence/cycle-3/verifier_m02_clean_clone.txt`
- **本轮用量**：无
- **活动墙钟**：<1 min
- **下一步**：等待工作者 `M-02.1` 完成缺陷闭合、提交检查点、重新标 `M-02` 为 `待审` 并写入「工作者提案」。


## Cycle 4 · 工作者（续用 `M-02.1`：闭合 `D-C3-01` / `D-C3-02` / `D-C3-03`）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：完成 `D-C3-01`（Pass 4 全视图形态保守格合并）、`D-C3-02`（Pass 2/3 全字段投影 `[]`/`["*"]` 语义统一与字面量 `"*"` 拦截）、`D-C3-03`（Pass 2/3 关系连接单一权威辅助消除 `property_name` 与 `RelationPath` 漂移）及全部同类范围根因修复；先红后绿建立 3 项回归测试并将三维度纳入 40-seed 确定性判定器（另完成 150-seed 压测零失败与 5/5 Cycle 4 坏真值敏感性自检），已提交检查点 `2050e26b30b3a1e9a438706f495a6ac2fcaf4623`，全仓 `bash scripts/ci.sh` 一次性全绿（`wasm-gc` `34/34`、`native` `291/291`、`js` `291/291`），里程碑 **`M-02` 重新标为 `待审`** 并已填写「工作者提案」。
- **对上一轮预期的核对**：
  - 预期 1（`src/core` `wasm-gc` `moon check --deny-warn` + `moon test` 退出码 `0`，覆盖 `D-C3-01`/`D-C3-02`/`D-C3-03` 及全 6 Pass 矩阵与 40-seed/150-seed 判定器全通）：**命中**（零警告，`34/34` 通过；150-seed 压测零失败；5/5 Cycle 4 坏真值变异同时击中定向测试与 40-seed 判定器，还原后全绿，证据：`evidence/cycle-4/c02_cycle4_bad_truth_sensitivity.txt`、`evidence/cycle-4/m02_1_ci_full.txt`）。
  - 预期 2（`compiler_passes_missing` 从 `3` 降至 `0`）：**命中**（三项缺陷及同类范围均在根因层闭合，无回退，`.mbti` 零变更零分叉）。
  - 预期 3（全仓 `bash scripts/ci.sh` 退出码 `0` 且 `M-02` 标 `待审`）：**命中**（`moon fmt --check` 通过、`.mbti` native/js 零漂移零分叉、`wasm-gc` `34/34`、`native` `291/291`、`js` `291/291`，耗时 `2m17s`，退出码 `0`，证据：`evidence/cycle-4/m02_1_ci_full.txt`）。
- **本轮预期与预计投入**：交付独立验收者在提交 `2050e26b30b3a1e9a438706f495a6ac2fcaf4623` 干净克隆上全量复验 `M-02`（预计验收者墙钟 `5–7 min`）；若通过，进入 `M-03.1`。
- **偏离做法说明**：无。
- **证据位置**：
  - 检查点提交：`2050e26b30b3a1e9a438706f495a6ac2fcaf4623`
  - `docs/axiom-v2-open-compiler-spine/evidence/cycle-4/m02_1_ci_full.txt`
  - `docs/axiom-v2-open-compiler-spine/evidence/cycle-4/c02_cycle4_bad_truth_sensitivity.txt`
  - `docs/axiom-v2-open-compiler-spine/axiom-v2-open-compiler-spine-acceptance.md`（「工作者提案」段）
- **本轮用量**：无
- **活动墙钟**：~7 min
- **下一步**：交由独立验收者复验 `M-02`（Cycle 4）。

---

## Cycle 4 · 主 agent（派发验收者 `cycle 4`）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：核对工作者续用 `M-02.1` 已提交检查点 `2050e26b30b3a1e9a438706f495a6ac2fcaf4623`、将 `M-02` 重新标为 `待审` 并填写「工作者提案」，现派发新验收者执行 `cycle 4` 干净克隆全量复验。
- **对上一轮预期的核对**：待验收者独立判定。
- **本轮预期与预计投入**：验收者在干净克隆上复验 `D-C3-01`–`D-C3-03` 闭合与 `M-02` 全量门禁（预计墙钟 `5–7 min`）。
- **偏离做法说明**：无。
- **证据位置**：commit `2050e26b30b3a1e9a438706f495a6ac2fcaf4623`、`docs/axiom-v2-open-compiler-spine/axiom-v2-open-compiler-spine-acceptance.md`
- **本轮用量**：无
- **活动墙钟**：<1 min
- **下一步**：等待验收者 `cycle 4` 返回结论。


## Cycle 4 · 验收者（复验 `M-02.1` 缺陷修复及里程碑 `M-02` 待审全量核验）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：**`接受`**（在提交 `2050e26b30b3a1e9a438706f495a6ac2fcaf4623` 干净克隆上完成 `M-02` 全量独立复验，Cycle 3 全部 3 项阻塞缺陷 `D-C3-01`、`D-C3-02`、`D-C3-03` 及同类范围全部闭合，全仓 `bash scripts/ci.sh`、114/114 公开类型纯度与无环审计、150-seed 双目标压测、5/5 独立坏真值变异与 5 项深度对抗性边缘探针三目标实测全部通过，0 个新阻塞缺陷、0 个验证缺口；里程碑 **`M-02` 标为 `已完成`**，风险 **`R-06` 标为 `已退休`**，`milestones` 推进至 `2/3`、`risks` 推进至 `6/8`、`current-milestone` 切换至 `M-03`、`cycle` 推进至 `4/6`、`next-step` 推进至 `M-03.1`）。
- **对上一轮预期的核对**：
  - 预期 1（`src/core` `wasm-gc` `moon check --deny-warn` + `moon test` 退出码 `0`，覆盖 `D-C3-01`/`D-C3-02`/`D-C3-03` 及全 6 Pass 矩阵与 40-seed/150-seed 判定器全通）：**命中**（干净克隆 `wasm-gc` `34/34` 通过零警告；独立 150-seed 压测在 `wasm-gc` 与 `native` 上均 `34/34` 通过；独立 5/5 坏真值变异均即时 `exit_code=2` 变红并还原全绿；5 项深度对抗性边缘探针 `ADV-C4-1..ADV-C4-5` 在 `wasm-gc`/`native`/`js` 三目标均 `39/39` 通过，证据：`evidence/cycle-4/verifier_m02_clean_clone.txt`）。
  - 预期 2（`compiler_passes_missing` 从 `3` 降至 `0`，三项缺陷及同类范围全部闭合，对抗性复验零新阻塞缺陷）：**命中**（`D-C3-01`/`D-C3-02`/`D-C3-03` 及全部同类范围均在根因层闭合，0 新阻塞缺陷、0 验证缺口，证据：`evidence/cycle-4/verifier_m02_clean_clone.txt`）。
  - 预期 3（全仓 `bash scripts/ci.sh` 退出码 `0`，`M-02` 标 `待审` 且可退休 `R-06`）：**命中**（干净克隆 `bash scripts/ci.sh` 耗时 `2m18s` 退出码 `0`，`moon fmt --check` 通过、`.mbti` native/js 零漂移零分叉、`wasm-gc` `34/34`、`native` `291/291`、`js` `291/291` 全绿，114/114 公开类型零闭包/零 `Ref`/零 `mut`/零 FFI/全量 `#derive(Eq, @debug.Debug)`、`CompiledSchemaPlan` 24 个可达类型零反向引用，证据：`evidence/cycle-4/verifier_m02_clean_clone.txt`）。
  - 偏离核对：工作者无偏离。
- **进度量更新与换量理由**：
  - 按 `M-02` 口径记录实测值 `progress append 0`（`compiler_passes_missing(down): 30, 6 || 7, 0 || 6, 3, 0`）。
  - 因 `M-02` 已完成并切换至 `M-03`，按圈计划换量为 `runtime_contracts_missing(down)`，独立审计 `src/runtime/pkg.generated.mbti`、`src/computations/state_machine.mbt` 与 `src/facade.mbt` 实测 7/7 项 `M-03` 运行时与门面契约待实现，记入初值 `7`（序列 `30, 6 || 7, 0 || 6, 3, 0 || 7`）。
- **里程碑 `M-02` 估算核对**：
  - `M-02` 预计 `1–2` 圈，实测 `2` 圈（工作者 14m + 7m，验收者 6m + 6m），当前 `cycle = 4/6`，剩余 `M-03` 2 步（`M-03.1` + `M-03.2`）恰匹配原估算 `C = 6`，无需复评。
- **本轮预期与预计投入**：见 `docs/axiom-v2-open-compiler-spine/axiom-v2-open-compiler-spine-acceptance.md`「下一步要达成的结果」（`M-03.1` 三条可二元判定预期；预计工作者墙钟 `12–18 min`、验收者增量复验墙钟 `5–7 min`）。
- **偏离做法说明**：无。
- **证据位置**：
  - `docs/axiom-v2-open-compiler-spine/evidence/cycle-4/verifier_m02_clean_clone.txt`
  - `docs/axiom-v2-open-compiler-spine/axiom-v2-open-compiler-spine-acceptance.md`
  - `docs/axiom-v2-open-compiler-spine/axiom-v2-open-compiler-spine.md`（状态头与 `R-06` 状态）
- **本轮用量**：无
- **活动墙钟**：~6 min（含干净克隆完整 `bash scripts/ci.sh` 2m18s、纯度/无环审计、150-seed 双目标压测、5/5 独立坏真值变异与 5 项三目标深度对抗性探针）
- **下一步**：主 agent 派发新工作者执行 `M-03.1`。

---

## Cycle 5 · 主 agent（派发工作者 `M-03.1`）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：验收者 `cycle 4` 判定 `M-02.1` 与里程碑 `M-02` 为 **`接受`**（`M-02` 已标 `已完成`、风险 `R-06` 已退休、`milestones: 2/3`、`risks: 6/8`）；状态头已切换至 `current-milestone: M-03`、`progress: runtime_contracts_missing(down): 7`、`next-step: M-03.1`。现派发新工作者执行 `M-03.1`。
- **对上一轮预期的核对**：命中（验收者 `cycle 4` 独立复验 `D-C3-01`–`D-C3-03` 全部闭合、5/5 坏真值变异全中、5/5 深度对抗探针全通且全仓 `ci.sh` 291/291 全绿）。
- **本轮预期与预计投入**：按验收记录 `M-03.1` 预期执行（预计工作者墙钟 `12–18 min`）。
- **偏离做法说明**：无。
- **证据位置**：`docs/axiom-v2-open-compiler-spine/axiom-v2-open-compiler-spine-acceptance.md`、`docs/axiom-v2-open-compiler-spine/evidence/cycle-4/verifier_m02_clean_clone.txt`
- **本轮用量**：无
- **活动墙钟**：<1 min
- **下一步**：等待工作者 `M-03.1` 完成检查点提交与「工作者提案」。


## Cycle 5 · 工作者（`M-03.1`）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：完成 `M-03.1` 全部要求（`ActionKind::Get` 数据查询与 `DataPolicy` 单调收紧/`@secret` 脱敏、`ReadExecutor` 无事务 `ReadOnlyQuery` 与订阅/审计自动升格、`BusinessTransactionScope` 兼容复用外层事务、`register_action` 拒绝 `Get`、`Controller::dispatch_event_source`、Pass 6 静态隔离级别直达、`ConcurrencyConflict` 三类细分错误、无递归两阶段同事务 `RuntimeHook` / `on_schedule_timer` / `PiiErasureHook` 冻结及 `R-08` 双阶段 Spy Hook 实证、4/4 坏真值敏感性自检与跨包兼容同步），已提交检查点 `0340d56f3a5e79db062c4f0f6ef4d8a71caa95e9` 并填写「工作者提案」，里程碑 `M-03` 保持 `开放` 待验收者复验后进入 `M-03.2`。
- **对上一轮预期的核对**：
  - 预期 1（`moon check --deny-warn --target native && moon check --deny-warn --target js` 退出码 `0`，`.mbti` native/js 零分叉）：**命中**（`moon fmt --check` 通过、`.mbti` native/js `diff -ru` 零差异、双目标零警告，证据：`evidence/cycle-5/m03_1_verification.txt`）。
  - 预期 2（受影响包 `native`/`js` 与 `src/core` `wasm-gc` 测试全绿，新增 `M-03.1` 契约套件全通）：**命中**（`src/core` `wasm-gc` `34/34`、`native` `core+runtime+computations+async_computations+activity` `192/192`、`js` `core+runtime` `55/55`；4/4 坏真值变异即时 `exit=2` 变红并还原 `21/21` 全绿，证据：`evidence/cycle-5/m03_1_verification.txt`、`evidence/cycle-5/m03_1_bad_truth_sensitivity.txt`）。
  - 预期 3（`runtime_contracts_missing` 从 `7` 降至 `<= 3`）：**命中**（第 1、2、5、6 项闭合，剩余第 3、4、7 项留待 `M-03.2`，实测 `3`）。
- **本轮预期与预计投入**：交付独立验收者在提交 `0340d56f3a5e79db062c4f0f6ef4d8a71caa95e9` 干净克隆上增量复验 `M-03.1`（并核准退休 `R-08`）；若通过，进入 `M-03.2`（预计验收者墙钟 `5–7 min`）。
- **偏离做法说明**：无（额外在运行时同步接入 `schema.effective_conditions(interaction_name)` 与 `schema.resolved_bindings()`，确保外部 `PolicyBinding`/`ComputationBinding` 在 `M-03.1` 即端到端生效，同时保持既有 `Schema::new` 与全部历史测试 100% 兼容）。
- **证据位置**：
  - 检查点提交：`0340d56f3a5e79db062c4f0f6ef4d8a71caa95e9`
  - `docs/axiom-v2-open-compiler-spine/evidence/cycle-5/m03_1_verification.txt`
  - `docs/axiom-v2-open-compiler-spine/evidence/cycle-5/m03_1_bad_truth_sensitivity.txt`
  - `docs/axiom-v2-open-compiler-spine/axiom-v2-open-compiler-spine-acceptance.md`（「工作者提案」段）
- **本轮用量**：无
- **活动墙钟**：~18 min
- **下一步**：交由独立验收者复验 `M-03.1`（Cycle 5）。

---

## Cycle 5 · 主 agent（派发验收者 `cycle 5`）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：核对工作者 `M-03.1` 已提交检查点 `0340d56f3a5e79db062c4f0f6ef4d8a71caa95e9` 并填写「工作者提案」（`M-03` 保持 `开放`），现派发新验收者执行 `cycle 5` 干净克隆独立复验。
- **对上一轮预期的核对**：待验收者独立判定。
- **本轮预期与预计投入**：验收者在干净克隆上复验 `M-03.1`（含 `Get` 零写库/升格、`dispatch_event_source`、Pass 6 隔离级、`ConcurrencyConflict` 与 `R-08` 双阶段钩子无递归重入），预计墙钟 `5–7 min`。
- **偏离做法说明**：无。
- **证据位置**：commit `0340d56f3a5e79db062c4f0f6ef4d8a71caa95e9`、`docs/axiom-v2-open-compiler-spine/axiom-v2-open-compiler-spine-acceptance.md`
- **本轮用量**：无
- **活动墙钟**：<1 min
- **下一步**：等待验收者 `cycle 5` 返回结论。


## Cycle 5 · 验收者（复验 `M-03.1` 及风险 `R-08` 退休验证）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：**`不接受`**（在提交 `0340d56f3a5e79db062c4f0f6ef4d8a71caa95e9` 干净克隆上独立复验 `M-03.1` 全部受影响门禁、5/5 独立坏真值变异、真实 PostgreSQL `SHOW transaction_isolation` 与多 Phase 1 钩子无重入/回滚均通过，`R-08` 专项证据通过但随 `M-03.1` 保持待核准；在对抗性审查中发现并复现了 **2 个阻塞实现缺陷**：`D-C5-01` `ActionKind::Get` `AttributeQuery::Tree` 水合关联实体及 `nested_nodes` 泄露 `@secret` 列、`D-C5-02` `Controller::dispatch_event_source` 允许载荷伪造 `_InteractionEvent_` 系统列且绕过 `DerivedFieldGuard`。里程碑 `M-03` 保持 `开放`，风险 `R-08` 暂留待 `M-03.1` 接受时退休，进度量 `runtime_contracts_missing` 记入实测值 `5`，`cycle` 推进至 `5/6`，`next-step` 保持 `M-03.1` 交工作者闭合两项阻塞缺陷）。
- **对上一轮预期的核对**：
  - 预期 1（`moon check --deny-warn --target native && moon check --deny-warn --target js` 退出码 `0`，`.mbti` native/js 零分叉）：**命中**（干净克隆 `moon fmt --check` 通过、`.mbti` native/js `diff -ru` 零分叉、双目标零警告、`src/core` `wasm-gc` `34/34` 通过，证据：`evidence/cycle-5/verifier_m03_1_clean_clone.txt`）。
  - 预期 2（受影响包 `native`/`js` 测试全绿及 `M-03.1` 契约含 `R-08` 双阶段钩子通过）：**命中**（`native` 5 包 `192/192`、`js` `core+runtime` `55/55` 全绿；5/5 独立坏真值变异均即时 `exit_code=2` 变红并还原 `21/21` 全绿；`ADV-C5-1` 真实 PG `SHOW transaction_isolation` 实测 `["serializable", "read committed", "read committed"]`、`ADV-C5-2` 双 Phase 1 钩子无重入与失败回滚、`ADV-C5-3` BT Abort/StorageTx/NestedDispatch、`ADV-C5-6` 升格 `Get` `@secret` 载荷脱敏全部通过，证据：`evidence/cycle-5/verifier_m03_1_clean_clone.txt`）。
  - 预期 3（`runtime_contracts_missing` 从 `7` 降至 `<= 3`）：**未命中（部分命中）**（第 5、6 项独立复验闭合，但对抗性探针 `ADV-C5-4` 与 `ADV-C5-5` 检出阻塞实现缺陷 `D-C5-01` 与 `D-C5-02`，阻塞第 1、2 项闭合；实测 `runtime_contracts_missing = 5`，证据：`evidence/cycle-5/verifier_m03_1_clean_clone.txt`）。
  - 偏离核对：工作者无不当偏离（提前在运行时接入 `schema.effective_conditions` 与 `schema.resolved_bindings` 满足 `M-03.1` 外部策略/订阅端到端闭环目的）。
- **进度量更新**：`progress append 5`（`runtime_contracts_missing(down): 30, 6 || 7, 0 || 6, 3, 0 || 7, 5`；第 5、6 项闭合，第 1、2 项受 `D-C5-01`/`D-C5-02` 阻塞，第 3、4、7 项留待 `M-03.2`）。
- **本轮预期与预计投入**：见 `docs/axiom-v2-open-compiler-spine/axiom-v2-open-compiler-spine-acceptance.md`「下一步要达成的结果」（续用同一步 `M-03.1` 闭合 `D-C5-01` 与 `D-C5-02` 及同类范围与回归测试；预计工作者墙钟 `5–8 min`，验收者干净克隆增量复验墙钟 `4–6 min`）。
- **偏离做法说明**：无。
- **证据位置**：
  - `docs/axiom-v2-open-compiler-spine/evidence/cycle-5/verifier_m03_1_clean_clone.txt`
  - `docs/axiom-v2-open-compiler-spine/axiom-v2-open-compiler-spine-acceptance.md`
  - `docs/axiom-v2-open-compiler-spine/axiom-v2-open-compiler-spine.md`（状态头）
- **本轮用量**：无
- **活动墙钟**：~10 min（含干净克隆增量验证、5/5 独立坏真值变异、真实 PostgreSQL `SHOW transaction_isolation` 与 6 项深度对抗性探针）
- **下一步**：主 agent 续用 `M-03.1` 工作者（转述「下一步要达成的结果」与「未闭合缺陷」`D-C5-01`、`D-C5-02`）。

---

## Cycle 6 · 主 agent（续用工作者 `M-03.1` · 第 1 次续用）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：验收者 `cycle 5` 判定 `M-03.1` 为 **`不接受`**（发现 2 个阻塞实现缺陷 `D-C5-01`、`D-C5-02`，`progress: runtime_contracts_missing = 5`，`R-08` 专项证据已过待接受时退休）；按协议续用同一工作者 `M-03.1`（`a3bb2015-5bcc-439d-85b5-c97a29b73ba9`，第 1/2 次续用）闭合 `D-C5-01` 与 `D-C5-02` 及同类范围。
- **对上一轮预期的核对**：部分未命中（门禁、Pass 6 隔离级、`ConcurrencyConflict` 与 `R-08` 双阶段钩子均通过，但对抗性探针检出 `AttributeQuery::Tree` 水合关联 `@secret` 泄露与 `dispatch_event_source` 系统列伪造/漏守卫 2 处阻塞缺陷）。
- **本轮预期与预计投入**：按验收记录 `M-03.1` 预期执行（预计工作者墙钟 `5–8 min`）。
- **偏离做法说明**：无。
- **证据位置**：`docs/axiom-v2-open-compiler-spine/axiom-v2-open-compiler-spine-acceptance.md`、`docs/axiom-v2-open-compiler-spine/evidence/cycle-5/verifier_m03_1_clean_clone.txt`
- **本轮用量**：无
- **活动墙钟**：<1 min
- **下一步**：等待工作者 `M-03.1` 完成缺陷闭合、提交检查点并写入「工作者提案」。


## Cycle 6 · 工作者（续用 `M-03.1`：闭合 `D-C5-01` / `D-C5-02`）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：完成 Cycle 5 全部 2 项阻塞缺陷的根因修复与同类收口：① `D-C5-01`（`src/runtime/read_query.mbt` 全层级 `Record.fields` / 1 跳 `Record.relations` `One`/`Many` / 任意深度 `RelatedRecord.nested_nodes` 递归 `@secret` 脱敏 + `"*"`/`"<record>.*"` 通配符统一并同步 `admission_snapshot.mbt`）；② `D-C5-02`（`src/runtime/controller.mbt` `build_event_source_row_data` 彻底隔离 `_InteractionEvent_` 载荷并无条件覆盖自定义事件实体框架系统列 + `dispatch_event_source` 强制执行 `DerivedFieldGuard::check_write`）。先红后绿补齐 2 项多跳/防伪造/派生拦截回归测试并完成 6/6 坏真值敏感性自检，已提交检查点 `2e5f7b4d3917bb8dbbff88bb0b81c6f95ff06803` 并填写「工作者提案」，里程碑 `M-03` 保持 `开放`。
- **对上一轮预期的核对**：
  - 预期 1（`moon check --deny-warn --target native && moon check --deny-warn --target js`、`moon fmt --check` 与 `.mbti` native/js 零分叉全部退出码 `0`）：**命中**（零警告、`.mbti` 零分叉零漂移，证据：`evidence/cycle-6/m03_1_cycle6_verification.txt`）。
  - 预期 2（`src/core` `wasm-gc` `34/34`、`native` 受影响 5 包 `194/194`、`js` `core+runtime` `57/57` 全绿，`D-C5-01` / `D-C5-02` 回归全通）：**命中**（先红后绿复现确认，6/6 坏真值变异即时 `exit=2` 变红并还原 `23/23` 全绿，证据：`evidence/cycle-6/m03_1_cycle6_verification.txt`、`evidence/cycle-6/m03_1_cycle6_bad_truth_sensitivity.txt`）。
  - 预期 3（`runtime_contracts_missing` 从 `5` 降至 `3`）：**命中**（第 1、2、5、6 项全部闭合，剩余第 3、4、7 项留待 `M-03.2`）。
- **本轮预期与预计投入**：交付独立验收者在提交 `2e5f7b4d3917bb8dbbff88bb0b81c6f95ff06803` 干净克隆上复验 `D-C5-01` / `D-C5-02` 闭合并核准退休 `R-08`（预计验收者墙钟 `4–6 min`）；若通过，进入 `M-03.2`。
- **偏离做法说明**：无。
- **证据位置**：
  - 检查点提交：`2e5f7b4d3917bb8dbbff88bb0b81c6f95ff06803`
  - `docs/axiom-v2-open-compiler-spine/evidence/cycle-6/m03_1_cycle6_verification.txt`
  - `docs/axiom-v2-open-compiler-spine/evidence/cycle-6/m03_1_cycle6_bad_truth_sensitivity.txt`
  - `docs/axiom-v2-open-compiler-spine/axiom-v2-open-compiler-spine-acceptance.md`（「工作者提案」段）
- **本轮用量**：无
- **活动墙钟**：~7 min
- **下一步**：交由独立验收者复验 `M-03.1`（Cycle 6）。

---

## Cycle 6 · 主 agent（派发验收者 `cycle 6`）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：核对工作者续用 `M-03.1` 已提交检查点 `2e5f7b4d3917bb8dbbff88bb0b81c6f95ff06803` 并填写「工作者提案」（`M-03` 保持 `开放`），现派发新验收者执行 `cycle 6` 干净克隆独立复验。
- **对上一轮预期的核对**：待验收者独立判定。
- **本轮预期与预计投入**：验收者在干净克隆上复验 `D-C5-01`、`D-C5-02` 闭合与 `M-03.1` 全套门禁并核准退休 `R-08`（预计墙钟 `4–6 min`）。
- **偏离做法说明**：无。
- **证据位置**：commit `2e5f7b4d3917bb8dbbff88bb0b81c6f95ff06803`、`docs/axiom-v2-open-compiler-spine/axiom-v2-open-compiler-spine-acceptance.md`
- **本轮用量**：无
- **活动墙钟**：<1 min
- **下一步**：等待验收者 `cycle 6` 返回结论。


## Cycle 6 · 验收者（复验 `M-03.1` 缺陷修复 `D-C5-01`/`D-C5-02` 及风险 `R-08` 退休核准）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：**`接受`**（在提交 `2e5f7b4d3917bb8dbbff88bb0b81c6f95ff06803` 的干净克隆上完成 `M-03.1` 增量独立复验，Cycle 5 全部 2 项阻塞缺陷 `D-C5-01`、`D-C5-02` 及同类范围均已根因闭合，受影响门禁、5/5 独立坏真值变异与 3 项双目标深度对抗性探针全通过，0 个新阻塞缺陷、0 个验证缺口；正式核准退休风险 **`R-08`**，`risks` 推进至 `7/8`，进度量 `runtime_contracts_missing` 记入实测值 `3`，`cycle` 推进至 `6/6`，`next-step` 推进至 `M-03.2`，里程碑 `M-03` 保持 `开放` 待 `M-03.2` 收口后标 `待审`）。
- **对上一轮预期的核对**：
  - 预期 1（`moon check --deny-warn --target native && moon check --deny-warn --target js`、`moon fmt --check` 与 `.mbti` native/js 零分叉全部退出码 `0`）：**命中**（干净克隆全通，`.mbti` native/js `diff -ru` 零分叉零漂移，证据：`evidence/cycle-6/verifier_m03_1_cycle6_clean_clone.txt`）。
  - 预期 2（`src/core` `wasm-gc`、`native` 受影响 5 包、`js` `core+runtime` 全绿且 `D-C5-01`/`D-C5-02` 回归通过）：**命中**（`wasm-gc` `34/34`、`native` 5 包 `194/194`、`js` `core+runtime` `57/57`；独立 5/5 坏真值变异 `MUT-1..MUT-5` 均即时 `exit=2` 变红并还原 `23/23` 全绿；3 项独立对抗性探针 `ADV-C6-1..ADV-C6-3` 在 `native` 与 `js` 上均 `26/26` 全通，覆盖 `FilteredEntity` 视图 2 跳 `Tree` 在 `ReadOnlyQuery`/`TransactionalAudit` 双路径、`MergedEntity`、含 `@secret` 边属性的 `Relation`、`DataPolicy` 树形剥离与 `@secret` 强制优先、`EventSource` `FilteredEntity` 拦截/幂等非污染/`Null` `user_id` 与 `_InteractionEvent_` `id` 防伪造，证据：`evidence/cycle-6/verifier_m03_1_cycle6_clean_clone.txt`）。
  - 预期 3（`runtime_contracts_missing` 从 `5` 降至 `3`，核准退休 `R-08` 并推进至 `M-03.2`）：**命中**（第 1、2、5、6 项全部闭合，`R-08` 正式标为 `已退休`，实测 `runtime_contracts_missing = 3`，证据：`evidence/cycle-6/verifier_m03_1_cycle6_clean_clone.txt`）。
  - 偏离核对：工作者无偏离。
- **进度量与状态更新**：`risks: 7/8`（`R-08` 退休）；`progress append 3`（`runtime_contracts_missing(down): 30, 6 || 7, 0 || 6, 3, 0 || 7, 5, 3`）；`cycle: 6/6`（到达原估算 `C = 6`，剩余仅最后一步 `M-03.2` 共 3 项有界契约，按协议不触发停止且无需复评）。
- **本轮预期与预计投入**：见 `docs/axiom-v2-open-compiler-spine/axiom-v2-open-compiler-spine-acceptance.md`「下一步要达成的结果」（`M-03.2` 三条可二元判定预期；预计工作者墙钟 `12–18 min`、验收者全量复验含 `bash scripts/ci.sh` 墙钟 `7–10 min`）。
- **偏离做法说明**：无。
- **证据位置**：
  - `docs/axiom-v2-open-compiler-spine/evidence/cycle-6/verifier_m03_1_cycle6_clean_clone.txt`
  - `docs/axiom-v2-open-compiler-spine/axiom-v2-open-compiler-spine-acceptance.md`
  - `docs/axiom-v2-open-compiler-spine/axiom-v2-open-compiler-spine.md`（状态头与 `R-08` 状态）
- **本轮用量**：无
- **活动墙钟**：~5 min（含干净克隆全套受影响门禁、5/5 独立坏真值变异与 3 项双目标对抗性探针）
- **下一步**：主 agent 派发新工作者执行 `M-03.2`。

---

## Cycle 7 · 主 agent（派发工作者 `M-03.2`）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：验收者 `cycle 6` 判定 `M-03.1` 为 **`接受`**（`D-C5-01`、`D-C5-02` 根因闭合，风险 `R-08` 正式退休，`risks: 7/8`，`progress: runtime_contracts_missing = 3`）；状态头与验收记录一致指向收口步 `M-03.2`（无需复评）。现派发新工作者执行 `M-03.2`。
- **对上一轮预期的核对**：命中（验收者 `cycle 6` 干净克隆全套复验、5/5 坏真值变异与 3/3 深度对抗探针全部零缺陷通过）。
- **本轮预期与预计投入**：按验收记录 `M-03.2` 预期执行（预计工作者墙钟 `12–18 min`）。
- **偏离做法说明**：无。
- **证据位置**：`docs/axiom-v2-open-compiler-spine/axiom-v2-open-compiler-spine-acceptance.md`、`docs/axiom-v2-open-compiler-spine/evidence/cycle-6/verifier_m03_1_cycle6_clean_clone.txt`
- **本轮用量**：无
- **活动墙钟**：<1 min
- **下一步**：等待工作者 `M-03.2` 完成检查点提交、全仓 `bash scripts/ci.sh` 全绿、将 `M-03` 标为 `待审` 并写入「工作者提案」。


## Cycle 7 · 工作者（`M-03.2`）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：完成 `M-03.2` 全部收口要求（`ComputationTarget::Properties` 与 `ComputationOutput::RecordPatch` 全链路、`DerivedFieldGuard` 精准列保护、`ComputationRegistry` 6 个新工厂键与 `register_binding_factory` 优先级及规范 `Properties` 去重、`Scheduler` 精确列集判边避免同表假环与单次原子多列写回合并 1 条事件、四维 $O(1)$ `ComputationSourceMap` 与 `StateMachineHandle` 精准订阅覆写含 200+ 真实状态机交互/字段路由计数实测、跨包穷尽匹配同步与 `src/facade.mbt` 全量重导出 `core` 124/124 + `runtime` 61/61），已提交检查点 `3277c9c6db3543d4ef142419df5d5ba3cd1a39e6`，5/5 坏真值敏感性自检即时 `exit=2` 变红，全仓 `bash scripts/ci.sh` 一次性退出码 `0`（`wasm-gc` `34/34`、`native` `307/307`、`js` `307/307`），里程碑 **`M-03` 标为 `待审`** 并已填写「工作者提案」。
- **对上一轮预期的核对**：
  - 预期 1（`runtime_contracts_missing` 从 `3` 降至 `0`，3 项契约落地且坏真值敏感性自检即时变红）：**命中**（3/3 项全部落地，`core` 124/124、`runtime` 61/61 门面零缺失，5/5 坏真值变异即时 `exit=2` 变红并还原全绿，证据：`evidence/cycle-7/bad_truth_sensitivity.txt`、`evidence/cycle-7/facade_coverage.txt`）。
  - 预期 2（`bash scripts/ci.sh` 全仓退出码 `0`，`.mbti` native/js 零漂移零分叉，既有 270 项测试零退化）：**命中**（`moon fmt --check` 通过、`.mbti` 零漂移零分叉、`moon check --deny-warn` 双目标零警告、`wasm-gc` `34/34`、`native` `307/307`、`js` `307/307`，耗时 `2m22s`，退出码 `0`，证据：`evidence/cycle-7/full_ci_sh.txt`）。
  - 预期 3（`M-03` 标 `待审` 且风险 `R-07` 具备端到端实证）：**命中**（`M-03` 已在「工作者提案」标 `待审`，`R-07` 同表多算子共存无假环、精准守卫与 `BusinessTransactionScope` + `Get` 端到端实证全通）。
- **本轮预期与预计投入**：交付独立验收者在提交 `3277c9c6db3543d4ef142419df5d5ba3cd1a39e6` 的干净克隆上执行 `M-03` 全量终态复验（含契约 `C-03`、完整 `bash scripts/ci.sh` 与核准退休 `R-07`；预计验收者墙钟 `7–10 min`）。
- **偏离做法说明**：无。
- **证据位置**：
  - 检查点提交：`3277c9c6db3543d4ef142419df5d5ba3cd1a39e6`
  - `docs/axiom-v2-open-compiler-spine/evidence/cycle-7/full_ci_sh.txt`
  - `docs/axiom-v2-open-compiler-spine/evidence/cycle-7/bad_truth_sensitivity.txt`
  - `docs/axiom-v2-open-compiler-spine/evidence/cycle-7/facade_coverage.txt`
  - `docs/axiom-v2-open-compiler-spine/axiom-v2-open-compiler-spine-acceptance.md`（「工作者提案」段）
- **本轮用量**：无
- **活动墙钟**：~24 min
- **下一步**：交由独立验收者复验 `M-03`（Cycle 7）。

---

## Cycle 7 · 主 agent（派发验收者 `cycle 7`）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：核对工作者 `M-03.2` 已提交检查点 `3277c9c6db3543d4ef142419df5d5ba3cd1a39e6`、将里程碑 `M-03` 标为 `待审` 并填写「工作者提案」，现派发新验收者执行 `cycle 7` 干净克隆全量复验（含 `M-03` 待审、风险 `R-07` 退休与任务终态核验）。
- **对上一轮预期的核对**：待验收者独立判定。
- **本轮预期与预计投入**：验收者在干净克隆上全量复验 `M-03`、契约 `C-01`/`C-02`/`C-03` 与全仓 `bash scripts/ci.sh`（预计墙钟 `7–10 min`）。
- **偏离做法说明**：无。
- **证据位置**：commit `3277c9c6db3543d4ef142419df5d5ba3cd1a39e6`、`docs/axiom-v2-open-compiler-spine/axiom-v2-open-compiler-spine-acceptance.md`
- **本轮用量**：无
- **活动墙钟**：<1 min
- **下一步**：等待验收者 `cycle 7` 返回结论。


## Cycle 7 · 验收者（复验 `M-03.2`、里程碑 `M-03` 待审及终态核验）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：**`不接受`**（在提交 `3277c9c6db3543d4ef142419df5d5ba3cd1a39e6` 的干净克隆上完成全量独立复验：全仓 `bash scripts/ci.sh` 耗时 `2m29s` 一次性退出码 `0`、`src/facade.mbt` 全量重导出 `core` `124/124` + `runtime` `61/61` 零缺失、`src/core` 114/114 公开类型纯度与 `CompiledSchemaPlan` 24 类型零反向引用、5/5 独立坏真值变异即时 `exit=2` 变红，以及 `ADV-C7-3..ADV-C7-6` 全部通过；但在对抗性审查中发现并实测复现了 **1 个跨模块同根因阻塞实现缺陷 `D-C7-01`**（`多副本漂移`：`src/runtime/protocol.mbt:851`、`src/runtime/retention.mbt:525`、`src/storage/table_map.mbt:274,1313,1433,1882,2016` 残留内联 `.is_derived()` 判断，导致 `ADV-C7-1` 外部派生关系内联 FK 守卫绕过、`ADV-C7-2` 外部派生实体被保留策略误删、`ADV-C7-7` 外部绑定 `nullable=false` 属性建表与 `DerivedFieldGuard` 死锁；与 `D-C5-02` 同属 `多副本漂移` 结构性复现，要求执行单一权威结构性修改）。里程碑 **`M-03` 恢复为 `开放`**，风险 `R-07` 保持 `开放`，进度量 `runtime_contracts_missing` 记入实测值 **`1`**（4D $O(1)$ 路由与根包门面已闭合），`cycle` 推进至 `7/6`，`next-step` 保持 `M-03.2` 交工作者闭合 `D-C7-01`）。
- **对上一轮预期的核对**：
  - 预期 1（`runtime_contracts_missing` 从 `3` 降至 `0`，3 项契约落地且坏真值敏感性自检即时变红）：**未命中（部分命中）**（4D $O(1)$ 路由与 `src/facade.mbt` 2 项契约已闭合，独立 5/5 坏真值变异 `MUT-C7-1..MUT-C7-5` 均即时 `exit=2` 变红；但 `ADV-C7-1`/`ADV-C7-2`/`ADV-C7-7` 暴露 `D-C7-01` 阻塞 `Properties`/Open Schema 运行时闭环，实测 `runtime_contracts_missing = 1`，证据：`evidence/cycle-7/verifier_m03_cycle7_clean_clone.txt`）。
  - 预期 2（`bash scripts/ci.sh` 全仓退出码 `0`，`.mbti` native/js 零漂移零分叉，既有 270 项测试零退化）：**命中**（干净克隆 `bash scripts/ci.sh` 耗时 `2m29s` 退出码 `0`，`moon fmt --check` 通过、`.mbti` 零漂移零分叉、`wasm-gc` `34/34`、`native` `307/307`、`js` `307/307` 全绿，证据：`evidence/cycle-7/verifier_m03_cycle7_clean_clone.txt`）。
  - 预期 3（`M-03` 标为 `待审` 且风险 `R-07` 具备端到端实证可供核准退休）：**未命中（部分命中）**（工作者已标 `待审` 且同表 `Properties` 共存无假环及 `BusinessTransactionScope` + `Get` 通过；但因存在 `D-C7-01` 阻塞外部绑定 `nullable=false` 属性与派生关系/实体一致性，`M-03` 恢复为 `开放` 且 `R-07` 暂缓至下一圈一并核准退休）。
  - 偏离核对：工作者无偏离。
- **进度量更新与复评判断**：`progress append 1`（`runtime_contracts_missing(down): 30, 6 || 7, 0 || 6, 3, 0 || 7, 5, 3, 1`）；进度清晰收敛（`3 -> 1`），仅剩单一定位清晰的结构性缺陷 `D-C7-01` 且 `M-03.2` 工作者尚未续用，按协议直接续用同一工作者闭合，无需复评。
- **本轮预期与预计投入**：见 `docs/axiom-v2-open-compiler-spine/axiom-v2-open-compiler-spine-acceptance.md`「下一步要达成的结果」（续用 `M-03.2` 闭合 `D-C7-01` 并完成单一权威结构性修改，全仓 `bash scripts/ci.sh` 全绿并重新标 `M-03` 为 `待审`；预计工作者墙钟 `6–10 min`，验收者终态复验墙钟 `5–7 min`）。
- **偏离做法说明**：无。
- **证据位置**：
  - `docs/axiom-v2-open-compiler-spine/evidence/cycle-7/verifier_m03_cycle7_clean_clone.txt`
  - `docs/axiom-v2-open-compiler-spine/axiom-v2-open-compiler-spine-acceptance.md`
  - `docs/axiom-v2-open-compiler-spine/axiom-v2-open-compiler-spine.md`（状态头）
- **本轮用量**：无
- **活动墙钟**：~12 min（含干净克隆完整 `bash scripts/ci.sh` 2m29s、全量门面与纯度审计、5/5 独立坏真值变异与 7 项深度对抗性探针含真实 PostgreSQL）
- **下一步**：主 agent 续用 `M-03.2` 工作者（转述「下一步要达成的结果」与「未闭合缺陷」`D-C7-01`）。

---

## Cycle 8 · 主 agent（续用工作者 `M-03.2` · 第 1 次续用）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：验收者 `cycle 7` 判定 `M-03.2` / `M-03` 为 **`不接受`**（`bash scripts/ci.sh` 307/307、4D $O(1)$ 路由与 `src/facade.mbt` 均已闭合，`runtime_contracts_missing` 降至 `1`，但对抗性审查在 `src/runtime` 与 `src/storage` 检出跨模块同根因阻塞缺陷 `D-C7-01`：`多副本漂移`——残留内联 `.is_derived()` 导致外部 `ComputationBinding` 关系 FK 绕过守卫、外部派生实体被保留策略误删、外部绑定 `nullable=false` 属性建表死锁，触发结构性单一权威修改）。按协议续用同一工作者 `M-03.2`（`4af4d2a8-ce4d-46a6-8931-e864537e0cfc`，第 1/2 次续用）闭合 `D-C7-01`。
- **对上一轮预期的核对**：部分未命中（`ci.sh`、4D 路由与门面重导出均通过，但 Open Schema 外部绑定与内联 `.is_derived()` 多副本漂移被对抗探针检出）。
- **本轮预期与预计投入**：按验收记录 `M-03.2` 预期执行（预计工作者墙钟 `6–10 min`）。
- **偏离做法说明**：无。
- **证据位置**：`docs/axiom-v2-open-compiler-spine/axiom-v2-open-compiler-spine-acceptance.md`、`docs/axiom-v2-open-compiler-spine/evidence/cycle-7/verifier_m03_cycle7_clean_clone.txt`
- **本轮用量**：无
- **活动墙钟**：<1 min
- **下一步**：等待工作者 `M-03.2` 完成 `D-C7-01` 结构性修改、回归与机检验证、全仓 `bash scripts/ci.sh` 全绿后重新标 `M-03` 为 `待审` 并写入「工作者提案」。


## Cycle 8 · 工作者（续用 `M-03.2`：闭合 `D-C7-01` 结构性单一权威修改）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：完成 `D-C7-01` 跨模块 `多副本漂移` 根因的结构性单一权威修改：在 `src/core/schema.mbt` 将 `Schema::derived_fields()` 扩展为传递覆盖 `MergedEntity`/`MergedRelation`/`Filtered*` 成员并新增 `Schema::is_derived_entity` / `is_derived_relation` / `is_derived_field` 三个编译期权威查询方法；将 `src/runtime/protocol.mbt`、`src/runtime/retention.mbt` 与 `src/storage/table_map.mbt` 全部 9 处残留 `.is_derived()` 收敛至编译期 `@core.Schema` 单一权威（`src/runtime/` 与 `src/storage/` 全部 26 个非测试源码文件 `.is_derived()` 计数严格为 `0`）。先红后绿补齐 4 项回归测试（不变量 A `ManyToOne`/`OneToMany`/`OneToOne`/`MergedEntity` 成员内联 FK 守卫、不变量 B 外部派生实体 `Ttl` 豁免、不变量 C `nullable=false` `Property`/`Properties`/`Relation`/`MergedEntity` 在 SQLite 与 PostgreSQL 上无 `NOT NULL` 死锁），4/4 结构性 + 行为坏真值变异均即时 `exit=2` 变红并还原干净；已提交检查点 `c4d7beb5dda63a9239bc47690553eeed2c193a07`，全仓 `bash scripts/ci.sh` 一次性退出码 `0`（`wasm-gc` `34/34`、`native` `311/311`、`js` `311/311`），里程碑 **`M-03` 重新标为 `待审`** 并已填写「工作者提案」。
- **对上一轮预期的核对**：
  - 预期 1（`D-C7-01` 全部 3 项场景及同类变体转绿，`src/runtime/` 与 `src/storage/` 非测试源码 `.is_derived()` 计数严格为 `0`，坏真值自检即时变红）：**命中**（先红 0/4 -> 修复后 4/4 双目标全绿，26 个非测试源码文件 `.is_derived()` 违例为 `0`，4/4 变异 `MUT-C8-1..MUT-C8-4` 同时触发结构性机检与行为回归 `exit=2` 变红，证据：`evidence/cycle-8/red_before_fix.txt`、`evidence/cycle-8/structural_and_bad_truth_check.txt`）。
  - 预期 2（`runtime_contracts_missing` 从 `1` 降至 `0`，全仓 `bash scripts/ci.sh` 一次性退出码 `0`）：**命中**（`moon fmt --check` 通过、`.mbti` native/js 零漂移零分叉、`moon check --deny-warn` 双目标零警告、`wasm-gc` `34/34`、`native` `311/311`、`js` `311/311`，耗时 `2m17s`，退出码 `0`，证据：`evidence/cycle-8/full_ci_sh.txt`）。
  - 预期 3（`M-03` 重新标为 `待审`，具备完整证据支持终态核验与退休 `R-07`）：**命中**。
- **本轮预期与预计投入**：交付独立验收者在提交 `c4d7beb5dda63a9239bc47690553eeed2c193a07` 干净克隆上复验 `D-C7-01` 闭合、结构性单一权威机检与全仓终态门禁（预计验收者墙钟 `5–7 min`）。
- **偏离做法说明**：无。
- **证据位置**：
  - 检查点提交：`c4d7beb5dda63a9239bc47690553eeed2c193a07`
  - `docs/axiom-v2-open-compiler-spine/evidence/cycle-8/red_before_fix.txt`
  - `docs/axiom-v2-open-compiler-spine/evidence/cycle-8/structural_and_bad_truth_check.txt`
  - `docs/axiom-v2-open-compiler-spine/evidence/cycle-8/full_ci_sh.txt`
  - `docs/axiom-v2-open-compiler-spine/axiom-v2-open-compiler-spine-acceptance.md`（「工作者提案」段）
- **本轮用量**：无
- **活动墙钟**：~9 min
- **下一步**：交由独立验收者复验 `M-03`（Cycle 8）。

---

## Cycle 8 · 主 agent（派发验收者 `cycle 8`）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：核对工作者续用 `M-03.2` 已提交检查点 `c4d7beb5dda63a9239bc47690553eeed2c193a07`、将里程碑 `M-03` 重新标为 `待审` 并填写「工作者提案」，现派发新验收者执行 `cycle 8` 干净克隆全量终态复验（含 `D-C7-01` 结构性修改核验、风险 `R-07` 退休与全部里程碑终态核验）。
- **对上一轮预期的核对**：待验收者独立判定。
- **本轮预期与预计投入**：验收者在干净克隆上复验 `D-C7-01` 闭合、结构性机检、`M-03` 与全部 3 个里程碑终态核验及完整 `bash scripts/ci.sh`（预计墙钟 `5–7 min`）。
- **偏离做法说明**：无。
- **证据位置**：commit `c4d7beb5dda63a9239bc47690553eeed2c193a07`、`docs/axiom-v2-open-compiler-spine/axiom-v2-open-compiler-spine-acceptance.md`
- **本轮用量**：无
- **活动墙钟**：<1 min
- **下一步**：等待验收者 `cycle 8` 返回结论。


## Cycle 8 · 验收者（复验 `D-C7-01` 结构性修改、`M-03` 待审、风险 `R-07` 退休与全部里程碑终态核验）
- **模型与强度**：Gemini 4 Neon · High
- **结论**：**`已完成`**（在提交 `c4d7beb5dda63a9239bc47690553eeed2c193a07` 的干净克隆上完成 `D-C7-01` 结构性修改、里程碑 `M-03` 待审及全任务终态独立复验：全仓 `bash scripts/ci.sh` 耗时 `143s` 一次性退出码 `0`（`moon fmt --check` 通过、`.mbti` native/js 零漂移零分叉、`moon check --deny-warn` 双目标零警告、`wasm-gc` `34/34`、`native` `311/311`、`js` `311/311`）；`src/runtime/` + `src/storage/`（26 文件）与 `src/computations/` + `src/async_computations/` + `src/activity/`（24 文件）非测试源码 `.is_derived(` 违例数严格为 **`0`**，跨未改动文件（`src/runtime/controller.mbt`、`src/storage/er_storage.mbt`）负向注入即时检出 `violations=1`；4/4 独立坏真值变异 `MUT-C8-V1..MUT-C8-V4` 均同时触发结构性机检与行为回归 `exit=2` 变红并还原全绿；5 项独立深度对抗性边缘探针 `ADV-C8-1..ADV-C8-5`（含 `EntityRetention::Cap` 豁免、`ExternalProcess` `attempt_fence`/`state_property` `nullable=false` SQLite & PG、两层嵌套 `MergedEntity` 传递 FK 守卫与 `Properties` `nullable=false` SQLite & PG、`MergedEntity` 兄弟部分派生隔离、`MergedRelation` `common_properties` `nullable=false` 传播）在 `native` 与 `js` 上均 `39/39` 全通；`src/core` `114/114` 公开类型纯度与 `CompiledSchemaPlan` `24` 可达类型零反向引用、根包 `src/pkg.generated.mbti` 重导出 `core` `124/124` + `runtime` `61/61` 零缺失与 `src/migration/sha256.mbt` 唯一委托全部通过。`D-C7-01` 正式闭合，里程碑 **`M-03` 标为 `已完成`**（`3/3`），风险 **`R-07` 标为 `已退休`**（`8/8`），进度量 `runtime_contracts_missing` 记入实测值 **`0`**，`cycle` 推进至 `8/6`，状态头更新为 `status: 已完成`）。
- **对上一轮预期的核对**：
  - 预期 1（`D-C7-01` 全部 3 项复现场景及同类变体转绿，`src/runtime/` 与 `src/storage/` 非测试源码 `.is_derived()` 计数严格为 `0`，坏真值自检即时变红）：**命中**（26 个非测试文件违例为 `0`、跨未改动文件负向注入即时 `violations=1`、4/4 独立坏真值变异即时 `exit=2` 变红、5 项双目标对抗性探针 `39/39` 全通，证据：`evidence/cycle-8/verifier_m03_cycle8_clean_clone.txt`）。
  - 预期 2（`runtime_contracts_missing` 从 `1` 降至 `0`，全仓 `bash scripts/ci.sh` 一次性退出码 `0`）：**命中**（干净克隆 `bash scripts/ci.sh` 耗时 `143s` 退出码 `0`，`wasm-gc` `34/34`、`native` `311/311`、`js` `311/311`，`.mbti` 零漂移零分叉，证据：`evidence/cycle-8/verifier_m03_cycle8_clean_clone.txt`）。
  - 预期 3（里程碑 `M-03` 重新标为 `待审`，具备完整证据支持终态核验通过并退休 `R-07`）：**命中**（全部 `3/3` 里程碑完成、`8/8` 风险退休、0 未闭合阻塞缺陷，终态核验通过）。
  - 偏离核对：工作者无偏离。
- **进度量与状态更新**：`progress append 0`（完整序列 `30, 6 || 7, 0 || 6, 3, 0 || 7, 5, 3, 1, 0`）；`milestones: 3/3`；`risks: 8/8`；`cycle: 8/6`；`status: 已完成`。
- **本轮预期与预计投入**：无（任务终态 `已完成`，交由主 agent 补充终止总结、向用户报告并执行队列接力）。
- **偏离做法说明**：无。
- **证据位置**：
  - `docs/axiom-v2-open-compiler-spine/evidence/cycle-8/verifier_m03_cycle8_clean_clone.txt`
  - `docs/axiom-v2-open-compiler-spine/axiom-v2-open-compiler-spine-acceptance.md`
  - `docs/axiom-v2-open-compiler-spine/axiom-v2-open-compiler-spine.md`（状态头与 `R-07` 状态）
- **本轮用量**：无
- **活动墙钟**：~8 min（含干净克隆完整 `bash scripts/ci.sh` 143s、结构性机检与跨未改动文件负向核验、4/4 独立坏真值变异、5 项双目标对抗探针含真实 PostgreSQL 及终态纯度/门面审计）
- **下一步**：交由主 agent 按「运行记录」补充终止总结、向用户报告并按 Task 队列接力条款启动下一队列会话。

---

## 终止总结（主 agent）

- **终止状态与原因**：**`已完成`**——全部 3 个里程碑（`M-01`、`M-02`、`M-03`）经独立验收者干净克隆复验标为 `已完成`，全部 8 条风险（`R-01..R-08`）已退休，全部 3 份核心契约（`C-01`、`C-02`、`C-03`）与 7 项编号要求（`REQ-01..REQ-07`）零残余通过，全仓统一门禁 `bash scripts/ci.sh` 在最终提交 `c4d7beb5dda63a9239bc47690553eeed2c193a07` 的干净克隆上一次性全绿（`wasm-gc` `34/34`、`native` `311/311`、`js` `311/311`，0 警告、`.mbti` 零漂移零分叉）。
- **立项轮数、圈数与里程碑最终状态**：
  - 立项轮数：`design-round: 0/3`（首次立项一次通过，无设计修订）
  - 执行圈数：`cycle: 8/6`（5 个初始实现步 + 3 圈针对性缺陷续用修复）
  - 里程碑最终状态：`M-01` `已完成`（Cycle 2）、`M-02` `已完成`（Cycle 4）、`M-03` `已完成`（Cycle 8）
  - 风险最终状态：`R-01..R-04` 立项期已退休，`R-05`（Cycle 2）、`R-06`（Cycle 4）、`R-08`（Cycle 6）、`R-07`（Cycle 8）全部已退休（`8/8`）
- **预期核对命中情况**：
  - 独立评审 `d0`：1/1 命中；
  - 验收者 Cycle 1–8 共 8 轮预期核对：5 轮全部命中（Cycle 1、2、4、6、8），3 轮门禁类预期命中但因对抗性审查检出边缘缺陷而部分未命中（Cycle 3、5、7），所有未命中均在紧接着的续用 1 圈内闭合转命中。
- **评审账本统计**：阻塞问题 `0`、注意事项 `5`（`N-01..N-05`，均在对应实现步中妥善采纳）、驳回 `0`、转换为风险 `0`、范围外 `0`（账本）。
- **再入次数与原因**：`reentries: 0`（无运行期复评或再设计）。
- **实现缺陷、验证缺口、逃逸分布与结构性修改**：
  - 实现缺陷总数：`6`（均已闭合，残余 `0`）；验证缺口总数：`0`。
  - 逃逸类别分布：全部 `6` 项属 **B 类（用例不足）**，其中 `D-C7-01` 同时构成跨模块结构性复现。
  - 「机制 · 模块」分布：
    - `手工注册表遗漏 · src/core`：`1`（`D-C3-01`，Pass 4 视图保守合并补全 `MergedEntity`/`MergedRelation`）；
    - `状态模型缺维度 · src/core`：`1`（`D-C3-02`，Pass 2/3 全字段通配投影 `[]`/`["*"]` 语义统一）；
    - `多副本漂移 · src/core`：`1`（`D-C3-03`，Pass 2/3 传统 `property_name` 与 `JoinKeySpec::RelationPath` 统一单一辅助）；
    - `跨边界丢字段 · src/runtime`：`1`（`D-C5-01`，`ActionKind::Get` `AttributeQuery::Tree` 全层级递归 `@secret` 脱敏）；
    - `多副本漂移 · src/runtime`：`1`（`D-C5-02`，`dispatch_event_source` 系统列防伪造与 `DerivedFieldGuard` 强制执行）；
    - `多副本漂移 · 跨模块（src/runtime & src/storage）`：`1`（`D-C7-01`，触发并完成结构性修改：在 `src/core/schema.mbt` 建立 `Schema::derived_fields()` 传递展开与 `Schema::is_derived_entity`/`is_derived_relation`/`is_derived_field` 单一权威接口，彻底清除 `src/runtime/` 与 `src/storage/` 全部 9 处内联 `.is_derived()` 副本，全仓非 `core`/非 `migration` 50 个非测试源码 `.is_derived(` 违例严格为 `0` 且经跨未改动文件负向注入机检验实）。
- **进度量完整序列**：`30, 6 || 7, 0 || 6, 3, 0 || 7, 5, 3, 1, 0`（依次对应：`core_v2_symbols_and_contracts_missing` → `m01_compile_theorems_and_c01_gates_missing` → `compiler_passes_missing` → `runtime_contracts_missing`）。
- **主干既有缺陷与范围外登记**：
  - 主干基线（`5630143ea57445ff46fb3d6d96c0cdd17da5939d`）0 既有失败。
  - 范围外登记（不阻塞 `Q-01`）：`src/migration/manifest.mbt:772, 1312, 1319, 1946, 2002` 仍基于 v1 内联 `.is_derived()` 构建 `_MigrationManifest_`，已按 Task 范围判定归属后续队列项 `Q-05`（`axiom-v2-modular-migration-engine`）统一升级，详见 `axiom-v2-open-compiler-spine-acceptance.md`。
- **对编号要求的取舍**：无任何放宽或裁减（`REQ-01..REQ-07` 100% 达成；仅按 `D-11` 为历史 `Schema::new` 的 `CompileOptions::legacy_compat()` 保留 `enforce_acyclic_dependencies = false` 以零改动维持既有 2 处 `build_source_map` 环路回归测试，`Schema::compile` 默认严格强制无环）。
- **各角色用量合计与实测单位成本（供 `Q-02..Q-06` 估算参考）**：
  - Token/费用用量：全部角色记为「无」（执行环境不按单次会话上报）；付费外部调用：`0`。
  - 实测墙钟与单位成本：
    - 主 agent（立项 + 基线 + 派发 + 1 次答疑 + 终止总结）：合计 `~15 min`；
    - 独立评审（`1` 次，`d0`）：合计 `~4 min`（复评次数与圈数之比：`0/8 = 0`）；
    - 工作者（`8` 步 = `5` 初始步 + `3` 续用修复步）：合计 `~107 min`，平均 **`13.4 min / 步`**（初始步均 `16.8 min`，续用修复步均 `7.7 min`）；
    - 验收者（`8` 圈）：合计 `~58 min`，平均 **`7.25 min / 圈`**（含全量 `bash scripts/ci.sh` 的全量验收圈均 `~8.4 min`，增量复验圈均 `~6.7 min`）；
    - 全仓 `bash scripts/ci.sh` 单次实测耗时：`127s–149s`（中位 `~140s`）。
- **人工介入次数**：`0`（全程无人值守闭环）。
- **对协议的改进建议（供后续参考，附证据）**：
  1. **将「新引入 Open Schema / 编译器外部机制与既有内联路径的单一权威检查」前置为工作者的标准自查项**：本次 `D-C7-01`（`evidence/cycle-7/verifier_m03_cycle7_clean_clone.txt`）与 `D-C3-01`（`evidence/cycle-3/verifier_m02_clean_clone.txt`）均源于新增 Open Schema 外部绑定或合并视图后，旧代码路径仍读取内联字段；若工作者在提交前用 `rg` 检查同类只读入口，可减少 1–2 圈返工。
  2. **对多里程碑全量 `ci.sh` 项目的圈数估算 `C` 可默认预留 30–50% 对抗性修复缓冲**：本项目初始按 5 步 + 1 圈缓冲估算 `C = 6`，实际因独立验收者强对抗审查发现 3 批真实边缘缺陷（全部 1 圈内修复）共运行 `8` 圈（`5 + 3`），对后续 `Q-02..Q-06` 估算按 `初始步数 × 1.5` 更为贴合实测。
- **最终代码与记录提交**：代码最终提交 `c4d7beb5dda63a9239bc47690553eeed2c193a07`；随后提交 `docs/axiom-v2-open-compiler-spine/` 流程与证据记录并推送 `origin main`，然后执行队列接力启动下一次调度会话。
