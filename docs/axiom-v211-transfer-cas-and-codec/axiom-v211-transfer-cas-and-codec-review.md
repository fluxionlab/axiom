# 设计评审账本

跨轮追加，不覆盖。类别：blocking（阻塞）、note（注意事项）、out-of-scope（范围外）。状态：open、closed、rebutted、note。

| id | 轮次 | 类别 | 攻击对象 | 后果或内容 | 状态 | 处置说明 |
|---|---|---|---|---|---|---|
| L-01 | d0 | blocking | C-01（人口与可执行命令）、M-01（验收命令与测试落点） | 违反项目权威单向 DAG 规则（src/computations/moon.pkg 与 src/async_computations/moon.pkg 互不依赖，Task §4 严禁 src/computations 依赖 src/async_computations），导致 REQ-05 要求的真实 ScheduledTriggerSpec 定时器到期排空与 RecordStateMachine 三边异构联调无法在 src/computations 合法构造；若测试写入根包 src/，则 C-01 与 M-01 验收命令完全不执行该测试，导致 R-02 无法在 M-01 退休或引发跨里程碑验收返工。需将 REQ-05 端到端联调测试落点明确在根包 src/，并将其 native+js 运行命令纳入 C-01 与 M-01 验收命令（同时明确根包测试引用 TransferCasGuard 的方式）。同类检查范围：全仓全部跨子包端到端测试（C-01/C-02/M-01/M-02）。 | closed | d1: 已修订目标表 REQ-05、C-01 与 M-01：明确跨子包 ScheduledTrigger+RSM 三边异构联调测试落于根包 src/v211_transfer_cas_guard_e2e_test.mbt（经 src/moon.pkg 既有 @core+@axiom 导入，严守单向 DAG），将其 native+js 测试命令纳入 C-01 与 M-01，并在 evidence/d1/exp_01_root_slices.txt 完成根包同构切片实测（native 1/1 + js 1/1） |
| L-02 | d0 | blocking | C-02（资格化方式与可执行命令）、M-02（可观察结果与验收命令） | 遗漏 REQ-06（承重：核心目标 2）第 4 条明文要求的 @axiom 根包包装路径（ManagedRuntime::decode_interaction_payload_json / @axiom.decode_interaction_payload*）组合解码正反回归测试：C-02 人口虽列了 src/facade.mbt，但资格化方式、C-02 可执行命令与 M-02 验收命令均仅覆盖 src/storage 与 src/runtime，而 M-02 结束即把 REQ-06 计为闭合，M-03 覆盖要求也未列 REQ-06。后果：导致 @axiom 包装路径漏验或跨里程碑返工。需在 C-02 与 M-02 纳入根包 @axiom 包装路径的组合解码正反测试及其 native+js 验收命令。 | closed | d1: 已修订目标表 REQ-06、C-02 与 M-02：将根包 @axiom 包装路径（src/v21_codec_and_rich_read_facade_test.mbt 覆盖 @axiom.decode_interaction_payload* 与 ManagedRuntime::decode_interaction_payload_json）组合解码正反测试及其 native+js 命令纳入 C-02 与 M-02，并在 evidence/d1/exp_01_root_slices.txt 完成根包切片实测（native 2/2 + js 2/2） |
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

## 评审结论（Design Round 1 · 首次立项的评审）

- **结论**：`通过`（`status` 已更新为 `实现中`，`next-step` 已设为 `M-01-S1`；`design-round` 保持 `1/3`）。
- **上一轮阻塞项核验（经 `diff design-d1` 与实机命令复核）**：
  - `L-01`（`closed` 成立）：目标表 `REQ-05`、`C-01`（人口、资格化方式、可执行命令、切片实测）与 `M-01`（可观察结果、验收命令）已全部统一将跨子包 `ScheduledTriggerSpec + RecordStateMachine` 三边异构联调落点明确在根包 `src/v211_transfer_cas_guard_e2e_test.mbt`（遵循 Task §4 单向 DAG，经 `src/moon.pkg` `for "test"` 既有 `@core` + `@axiom` 导入），并将 `native` 与 `js` 混合目录+单文件测试命令纳入 `C-01` 与 `M-01`；`evidence/d1/exp_01_root_slices.txt` 与独立评审实测 `moon test --target native src/computations src/migration src/v21_post_commit_internal_defer_facade_test.mbt`（`241/241` 通过）均证实该命令形态与根包同构联调路径真实可执行。
  - `L-02`（`closed` 成立）：目标表 `REQ-06`、`C-02`（资格化方式第 ⑦ 条、可执行命令、切片实测）与 `M-02`（可观察结果、验收命令）已全部纳入根包 `@axiom` 包装路径测试 `src/v21_codec_and_rich_read_facade_test.mbt`（覆盖 `@axiom.decode_interaction_payload_fields_json` / `@axiom.decode_interaction_payload_json` / `ManagedRuntime::decode_interaction_payload_json`）及其 `native` 与 `js` 验收命令；独立评审实测 `C-02`/`M-02` 精确命令在 `native`（`8/8` 通过）与 `js`（`8/8` 通过）均正常执行并全部通过。
  - `L-03`、`L-04` 为非阻塞 `note`，不阻塞立项通过（`L-04` 仍建议工作者在 `M-02` 实现 `D-05` 时对未知 `data_spec.record_name` 保持与既有 `payload=None, data=Some(d)` 分支一致的 `StorageError::InvalidRecord` 防呆报错）。
- **四项评审条件核验**：
  1. **无未反驳阻塞问题**：**满足** — 账本 `open` 阻塞项为 `0`（`L-01`、`L-02` 均已验证闭合），无新增阻塞问题。
  2. **验收契约与编号要求确立方式**：**满足** — `C-01`/`C-02`/`C-03` 覆盖核心目标 `1..3` 与 `B1`/`B2`/`B3`，字段齐全，残余容忍均为 `0`（与 Task 价值判断一致），`REQ-01..REQ-08` 均有明确且可独立机检的确立方式。
  3. **真实切片运行与估算/硬预算**：**满足** — `C-01`（`76/76` 切片 + 独立复验混合命令 `241/241`）、`C-02`（`10/10` 切片 + 独立复验 `native 8/8` & `js 8/8`）、`C-03`（`wasm-gc 62/62`、`native 611/611`、`js 610/610`、`AXIOM_Q06_SNAPSHOT 4/4`）均在真实切片运行并测得单位成本；估算 `C=4` 依据上一任务实测单位成本并标明核对点，硬预算（`USD 0`、仅限 `127.0.0.1:55439`）与估算分离。
  4. **风险清单与首里程碑竖切**：**满足** — 立项期义务 `R-01` 已退休（`risks: 1/3`），`R-02`/`R-03` 消除方式与分支明确；`M-01` 为覆盖 `core -> computations -> migration -> 根包双库双目标 E2E` 的完整竖切片并退休最高风险 `R-02`，步划分（`M-01-S1` / `M-02-S1` / `M-03-S1`）符合可执行门禁主导步长要求。
- **下一步**：主 agent 按 `status: 实现中` 与 `next-step: M-01-S1` 派发工作者执行 `M-01-S1`；验收记录 `docs/axiom-v211-transfer-cas-and-codec/axiom-v211-transfer-cas-and-codec-acceptance.md` 已初始化「下一步要达成的结果」与门禁。
