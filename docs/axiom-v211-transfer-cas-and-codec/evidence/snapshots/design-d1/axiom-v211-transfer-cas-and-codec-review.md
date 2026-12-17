# 设计评审账本

跨轮追加，不覆盖。类别：blocking（阻塞）、note（注意事项）、out-of-scope（范围外）。状态：open、closed、rebutted、note。

| id | 轮次 | 类别 | 攻击对象 | 后果或内容 | 状态 | 处置说明 |
|---|---|---|---|---|---|---|
| L-01 | d0 | blocking | C-01（人口与可执行命令）、M-01（验收命令与测试落点） | 违反项目权威单向 DAG 规则（src/computations/moon.pkg 与 src/async_computations/moon.pkg 互不依赖，Task §4 严禁 src/computations 依赖 src/async_computations），导致 REQ-05 要求的真实 ScheduledTriggerSpec 定时器到期排空与 RecordStateMachine 三边异构联调无法在 src/computations 合法构造；若测试写入根包 src/，则 C-01 与 M-01 验收命令完全不执行该测试，导致 R-02 无法在 M-01 退休或引发跨里程碑验收返工。需将 REQ-05 端到端联调测试落点明确在根包 src/，并将其 native+js 运行命令纳入 C-01 与 M-01 验收命令（同时明确根包测试引用 TransferCasGuard 的方式）。同类检查范围：全仓全部跨子包端到端测试（C-01/C-02/M-01/M-02）。 | open | |
| L-02 | d0 | blocking | C-02（资格化方式与可执行命令）、M-02（可观察结果与验收命令） | 遗漏 REQ-06（承重：核心目标 2）第 4 条明文要求的 @axiom 根包包装路径（ManagedRuntime::decode_interaction_payload_json / @axiom.decode_interaction_payload*）组合解码正反回归测试：C-02 人口虽列了 src/facade.mbt，但资格化方式、C-02 可执行命令与 M-02 验收命令均仅覆盖 src/storage 与 src/runtime，而 M-02 结束即把 REQ-06 计为闭合，M-03 覆盖要求也未列 REQ-06。后果：导致 @axiom 包装路径漏验或跨里程碑返工。需在 C-02 与 M-02 纳入根包 @axiom 包装路径的组合解码正反测试及其 native+js 验收命令。 | open | |
| L-03 | d0 | note | evidence/d0/exp_01_structural_census.txt 与设计文档第 1/3/4/5 节引用 | exp_01_structural_census.txt 第 3 行因正则匹配了结构体定义、函数返回类型与 .mbti 签名而打印 'Struct literal constructions (should be 0): 5'，与设计文档引用的 '0 处结构字面量构造' 存在表面不一致。独立评审已通过全仓源码 rg（含匿名结构字面量字段 patch_fields:/trigger_mutation:）核实实际结构字面量构造确为 0 处、R-01 结论成立；建议修订时同步修正取数命令或注释以保持证据文本与正文一致，不阻塞。 | note | |
| L-04 | d0 | note | D-05（组合解码分支中未知 data_spec.record_name 处置） | src/storage/schema_codec.mbt 行 1985 在 payload=None, data=Some(d) 分支对未知 data_spec.record_name 抛出 StorageError::InvalidRecord('unknown data target ...')；建议 D-05 在 payload=Some(_), data=Some(d) 分支明确保持同等防呆报错语义，而非静默忽略未知 data 目标，不阻塞。 | note | |


## 评审结论（Design Round 0 · 首次立项的评审）

- **结论**：`需要修订`（`design-round` 已推进至 `1/3`，`status` 保持 `立项中`）。
- **四项评审条件核验**：
  1. **无未反驳阻塞问题**：**未满足** — 新增 2 项 `open` 阻塞问题（`L-01`、`L-02`）；另记 2 项非阻塞注意事项（`L-03`、`L-04`）。
  2. **验收契约与编号要求确立方式**：`C-01`/`C-02`/`C-03` 结构字段齐全、残余容忍与 Task 价值判断一致（均为 `0`），但 `C-01` 与 `C-02` 存在 `L-01`（`REQ-05` 跨子包 DAG 放置冲突与验收命令漏跑根包测试）和 `L-02`（`REQ-06` 第 4 条 `@axiom` 包装路径测试缺失）两项阻塞缺口。
  3. **真实切片运行与估算/硬预算**：`C-01`、`C-02`、`C-03` 均已完成基线切片实测（已独立复核 `moon test --target native src/storage/v21_schema_codec_test.mbt src/runtime/v21_schema_codec_test.mbt` `6/6` 通过与 `baseline-ci.log`），估算 `C=4` 基于上一任务实测单位成本并与硬预算（`USD 0`、仅 `127.0.0.1:55439`）分离。
  4. **风险清单与首里程碑竖切**：`R-01` 经独立源码 `rg` 复核确为 `0` 处结构字面量构造、既有 codec 测试 `0` 处冲突断言（已退休）；`R-02`、`R-03` 消除方式明确；`M-01` 为竖切片（修订 `L-01` 后可在 `M-01` 真正端到端跑通并退休 `R-02`）。
- **源码与测试独立核验证据**：
  - `src/computations/moon.pkg` 与 `src/async_computations/moon.pkg`：均仅依赖 `core`/`driver`/`storage`/`runtime`，证实两者互不依赖；`src/moon.pkg` 同时导入全部 7 个活跃子包且 `for "test"` 已包含 `core`、`computations` 等。
  - `src/core/computation.mbt`、`src/core/compile.mbt`、`src/core/schema.mbt`（`Schema::new` 委托至 `Schema::compile`）、`src/computations/record_state_machine.mbt`、`src/migration/manifest.mbt`、`src/storage/schema_codec.mbt`、`src/runtime/schema_codec.mbt`、`src/facade.mbt`、`src/pkg.generated.mbti`、`src/async_computations/scheduled_trigger.mbt`：`D-01`..`D-06` 核心技术方案与代码现状一致，无架构方案级硬伤。
  - `rg -n "patch_fields\s*:|trigger_mutation\s*:" src/` & `rg -n "RecordStateTransferSpec\s*\{" src/`：证实全仓 `RecordStateTransferSpec` 实际结构字面量构造为 `0` 处。
  - `moon test --target native src/storage/v21_schema_codec_test.mbt src/runtime/v21_schema_codec_test.mbt`：独立运行退出 `0`（`6/6` 通过）。
- **下一步**：主 agent 存 `snapshot design-d1` 后修订 `L-01`、`L-02`（可顺带处理 `L-03`、`L-04`），并用 `ledger set` 记录处置后重新派发首次立项独立评审。
