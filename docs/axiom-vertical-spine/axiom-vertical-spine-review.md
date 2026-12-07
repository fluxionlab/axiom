# 设计评审账本

跨轮追加，不覆盖。类别：blocking（阻塞）、note（注意事项）、out-of-scope（范围外）。状态：open、closed、rebutted、note。

| id | 轮次 | 类别 | 攻击对象 | 后果或内容 | 状态 | 处置说明 |
|---|---|---|---|---|---|---|
| B-01 | d0 | blocking | D-01 | scripts/ci.sh 仅执行 bare 'moon info --target js' 无法阻断跨后端 .mbti 分歧：独立实测证明当 native 与 js 导出接口分歧时，moon info --target js 仅向 stdout 打印 diff、不修改 pkg.generated.mbti 且退出码为 0（R-02 亦缺少分歧负向对照实验）；此外 git diff --exit-code 不会拦截未跟踪的新建 .mbti 文件。后果：关键技术主张未经负向验证，跨后端接口分歧将被 CI 静默放行，违反核心目标 2 与 .mbti 零漂移约束。同类检查范围：D-01、R-02、契约 2 中关于 CI .mbti 与跨后端一致性校验的声明。 | closed | d1: 已修订 D-01/R-02/契约 2/M-01 Step 1.1：用 git status --porcelain 同时拦截未跟踪与修改 .mbti，并捕获 moon info --target js stdout 匹配分歧标记以退出码 1 阻断；正负对照实测见 evidence/d1/b01_mbti_divergence_gate.log |
| B-02 | d0 | blocking | 契约:契约 2 | 权威结构判定器 reference/check_architecture.mjs 存在三类已实测盲区，会静默放行核心目标 2 与价值判断规定 0 残余容忍的违规形态：（1）第 177-182 行对顶层 Map::new/Array::new/{}/[] 仅匹配外层 if 却在内层忽略，静默放行 MoonBit 典型的全局可变静态注册表（如 let instances : Map[String, Entity] = {}、let instances : Array[Entity] = []）及 priv let/跨行 Ref::new；（2）第 190-193 行未检查 src/core 中结构体可变字段（mut），且对 src/storage 与 src/runtime 缺少 Perceus 引用环/可变递归类型检查，未覆盖核心目标 2 要求的无环 ID/名称索引结构判定；（3）第 151 行 /supported_targets\s*=/ 漏检 MoonBit 1.0 合法的 options(supported_targets: "native+js") 冒号语法，第 166 行漏检小写 extern "c"、extern "wasm-gc" 与 #external。后果：契约定义缺陷且资格化未覆盖上述负向形态，违反核心目标 2。同类检查范围：reference/check_architecture.mjs 全部静态检查规则及正负对照实验。 | closed | d1: 已全面升级 reference/check_architecture.mjs 并更新契约 2：新增单/多行顶层可变 Map/Array/Ref 注册表检查、src/core mut 字段与跨包结构体 Perceus 可变引用环图检测及 Ref[Struct] 检查、options(supported_targets: ...) 冒号语法检查与大小写不敏感 extern/#external 检查；1 正 7 负对照实测见 evidence/d1/b02_arch_checker_controls.log |
| N-01 | d0 | note | D-03 | 独立实测 MoonBit 1.0 工具链确认两项实现要点：（1）含 async test 的包须在 moon.pkg 中添加 import { "moonbitlang/core/async", } for "test"（内置标准库，无外部依赖），否则报 Error [4037]；（2）with_transaction 若使用 try...catch 重抛模式执行回滚会触发 --deny-warn 的 Warning [0092] (fragile_catch_all)，应使用 errdefer。 | note | |
| N-02 | d0 | note | D-02 | src/core 采用 #derive(Eq, Debug) 纯值声明时不可包含闭包字段，建议将 Condition/Action/StateTransfer 执行逻辑保持为纯声明数据或命名处理器键并在 src/runtime 注册表绑定；M-02 退休 R-04 时建议同步核验 Entity/Relation 作用域计算输出形态与 LastValuePolicy(FullOutput) 对 Q-04/Q-06 的兼容性。 | note | |
| N-03 | d0 | note | M-03 | 契约 1 资格化方式列明 4 项坏真值自检（含 StateMachine 非法迁移拒绝），M-03「量反映不了的完成条件」目前仅列前 3 项，建议对齐补齐；另建议校验每个必需 Q-01 子包至少含 1 个非空测试以落实契约 1 未知即失败条款。 | note | |
| N-04 | d1 | note | reference/check_architecture.mjs | stripCommentsAndStrings 未跳过 MoonBit 单引号字符字面量（如 '{' 或 '"'），若后续 src/storage 等包内出现不成对字符字面量可能干扰花括号深度计数，后续维护判定器时可顺手补上单引号字符字面量处理（不影响当前通过）。 | note | |

## [Design Round 0] 独立评审结论：需要修订

- **结论**：`需要修订`（`design-round` 已推进至 `1/3`）。
- **四项评审条件逐条核验**：
  1. **无未反驳的阻塞问题**：**未满足** — 发现 2 项经独立实测证实的阻塞问题（`B-01` 攻击 `D-01`/`R-02` 的 CI `.mbti` 跨后端分歧门禁；`B-02` 攻击 `契约:契约 2` 的权威判定器 `reference/check_architecture.mjs` 三类盲区）。
  2. **验收契约字段齐全、残余容忍一致、全称编号要求有确立方式**：**部分满足** — 契约 1 与契约 2 字段齐全且残余容忍与 Task「价值判断」一致，`REQ-01..REQ-07` 均有确立方式；但契约 2 的可执行判定器存在 `B-02` 所列结构盲区。
  3. **真实切片运行、单位成本与估算/硬预算分离**：**已满足** — 两份契约均在基线 commit `6f82476` 真实运行并给出计数与实测单位成本（契约 1 耗时 0.23s/2.5s，契约 2 6 包合成切片 0.82–1.22ms），`C = 6` 明确标明初始假设，硬预算（0 付费 API 调用）与估算分离。
  4. **风险消除方式、立项期义务退休、首个里程碑竖切**：**部分满足** — `M-01` 为真实跨层竖切，`R-03..R-05` 消除方式与分支清晰，独立实验亦验证 `R-01` 核心路径可行（含 `moonbitlang/core/async` 测试导入与 `errdefer`）；但 `R-02` 依赖的跨后端 `.mbti` 分歧门禁未经负向验证且实际退出码为 `0`（见 `B-01`）。
- **修订要求**：请主 agent 在 `design-round: 1/3` 存快照 `design-d1` 后逐项关闭或有据反驳 `B-01`、`B-02`（含对应负向对照实验留证），注意事项 `N-01..N-03` 供参考、不阻塞通过。


## [Design Round 1] 独立评审结论：通过

- **结论**：`通过`（`status` 已更新为 `实现中`，`next-step` 已设为 `M-01 Step 1.1`）。
- **对 d0 `open` 阻塞项的独立核验**：
  - `B-01`（`closed` 成立）：已核验 `diff design-d1` 中对 `D-01`/`R-02`/`契约 2`/`M-01 Step 1.1` 的全部同步修订，并在 `/tmp/review-d1-check` 独立复现验证：`git status --porcelain -- 'src/*.mbti' 'src/**/*.mbti'` 正确拦截未跟踪新建与已修改 `.mbti`（clean 状态为空），捕获 `moon info --target js 2>&1` 并匹配 `has (diverging|requested) interfaces|^\+\+\+ |^--- ` 在跨后端接口分歧时精准阻断且一致时通过（与 `evidence/d1/b01_mbti_divergence_gate.log` 吻合）。
  - `B-02`（`closed` 成立）：已逐行审阅升级后的 `reference/check_architecture.mjs` 并于 `/tmp/review-d1-b02` 独立复跑 1 组正向对照与全部 7 组负向对照（顶层 `Map`/`Array`/多行 `Ref` 注册表、`src/core` `mut` 字段、`src/runtime` 可变结构体环、`src/storage` `Ref[Struct]`、`options(supported_targets: "native+js")`、`extern "c"`/`"wasm-gc"`/`#external`、DAG 违例与未知包 `src/rogue`），退出码与错误码全部精准命中（与 `evidence/d1/b02_arch_checker_controls.log` 吻合）；同步复跑当前仓库基线（`commit 6f82476`），耗时 `0.62 ms`，结果一致。
- **四项评审条件逐条核验**：
  1. **无未反驳的阻塞问题**：**已满足** — 账本中 `B-01`、`B-02` 均经独立复现验证闭合，无新增阻塞问题（另记 1 条非阻塞注意事项 `N-04`）。
  2. **验收契约字段齐全、残余容忍一致、全称编号要求有确立方式**：**已满足** — 契约 1、契约 2 字段齐全且残余容忍与 Task「价值判断」一致，`REQ-01..REQ-07` 确立方式清晰完整。
  3. **真实切片运行、单位成本与估算/硬预算分离**：**已满足** — 两份契约在基线 `commit 6f82476` 真实运行并给出计数与实测单位成本（契约 1：`0.23s`/`2.5s`；契约 2：升级后 6 包合成切片 `1.41 ms`，基线 `0.62 ms`），`C = 6` 标明初始假设且硬预算（0 付费外部 API 调用）独立单列。
  4. **风险消除方式、立项期义务退休、首个里程碑竖切**：**已满足** — `R-01`、`R-02` 已凭完整正负对照证据退休，`R-03..R-05` 消除方式与分支清晰，`M-01` 为真实跨层竖切片。
- **进入实现**：状态头已置 `status: 实现中`，`next-step` 指向 `M-01 Step 1.1`，并在 `docs/axiom-vertical-spine/axiom-vertical-spine-acceptance.md` 写明该步要达成的结果、门禁、预期与预计投入。
