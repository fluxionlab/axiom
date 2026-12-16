# 运行记录：Axiom v2.1 Schema 驱动编解码、幂等重放保留与丰富只读查询下推（Q-03）

<!-- generated-by: orchestrated-task | template-sha256: 455f8a9a10ab | generated-at: 2026-12-17 -->

本任务属于队列 `/Users/camus/Work/fluxionlab/axiom-v2-1-main/docs/axiom-v2-1/axiom-v2-1.md`。主 agent 在任何终止出口（状态头 status 为 已完成、停止尝试、不可实现 或 协议失败）向用户报告之后，使用 `/Users/camus/Work/fluxionlab/axiom-v2-1-main/prompt/skill/new-antigravity-session.md` 中的方法启动一个新的 chat，prompt 为 `Please execute /Users/camus/Work/fluxionlab/axiom-v2-1-main/docs/axiom-v2-1/axiom-v2-1.md`，启动参数 `-w /Users/camus/Work/fluxionlab/axiom-v2-1-main --project 25859a38-38b0-44d6-bc87-b1ab937cd468 --model gemini-4-neon-high`，只要启动就可以结束，不要自己执行队列文档。主会话中断后恢复的主 agent 到终态时同样执行本条。

## 立项 d=0 · 主 agent

- **模型与强度**：Gemini 4 Neon (High)
- **结论**：完成任务文件生成（`docs/axiom-v21-schema-codec-and-rich-read/axiom-v21-schema-codec-and-rich-read-task.md`）、干净基线全量门禁实测（`fa73413`，`bash scripts/ci.sh` `2m28s` 退出 `0`：`wasm-gc 58/58`、`native 582/582`、`js 581/581`）、4 项立项实证实验（`evidence/d0/exp_01..04.txt`，退休立项期风险 `R-01` 与 `R-02`）及七部分设计文档编写，初始化状态头（`status: 立项中`、`design-round: 0/3`、`cycle: 0/6`、`current-milestone: M-01`、`milestones: 0/3`、`risks: 2/5`、`progress: 剩余未闭合编号要求数(down): 10`、`reentries: 0`、`next-step: 待评审`）。
- **上一轮预期核对**：无（首轮立项）。
- **本轮预期与预计投入**：
  - 预期 1：独立评审核验 `D-01..D-07`、`R-01..R-05`、`C-01..C-03` 与 `M-01..M-03` 计划，给出明确的 `通过` 或带具体攻击对象与后果的 `需要修订` 结论。
  - 预计投入：独立评审 `4–6` 分钟。
- **偏离说明**：无。
- **证据位置**：
  - 任务文件：`docs/axiom-v21-schema-codec-and-rich-read/axiom-v21-schema-codec-and-rich-read-task.md`
  - 设计文档：`docs/axiom-v21-schema-codec-and-rich-read/axiom-v21-schema-codec-and-rich-read.md`
  - 立项实证：`docs/axiom-v21-schema-codec-and-rich-read/evidence/d0/`（`exp_01_baseline_ci.txt`、`exp_02_pgvector_hnsw_iterative_scan.txt`、`exp_03_exists_recursive_and_composite_in.txt`、`exp_04_b_population_and_unit_cost.txt`）
- **用量**：无（执行环境未报告）
- **活动墙钟**：约 9 分钟（含基线 `bash scripts/ci.sh` `2m28s` 与 4 项实证实验）
- **下一步**：派发独立评审执行首次立项评审（`design-round: 0/3`）。

## 派发 · 主 agent（独立评审 · 首次立项评审 d=0）

- **派发对象**：独立评审（首次立项的评审，`design-round: 0/3`）
- **模型与强度**：Gemini 4 Neon (High)（`invoke_subagent TypeName="self" Model="inherit"`）
- **派发状态**：`status: 立项中`、`design-round: 0/3`、`cycle: 0/6`、`current-milestone: M-01`、`milestones: 0/3`、`risks: 2/5`、`next-step: 待评审`
- **用量**：无
- **活动墙钟**：< 1 分钟
- **下一步**：等待独立评审完成首次立项评审并读取账本与状态头结论。


## 首次立项评审 d=0 · 独立评审

- **模型与强度**：Gemini 4 Neon (High)
- **结论**：`需要修订`（`design-round: 0/3 -> 1/3`，`status: 立项中`）。登记 1 项阻塞问题 `L-01`（`open`）与 2 项注意事项 `L-02`、`L-03`（`note`）。
- **上一轮预期核对**：
  - 预期 1（独立评审核验 `D-01..D-07`、`R-01..R-05`、`C-01..C-03` 与 `M-01..M-03` 计划，给出明确的 `通过` 或带具体攻击对象与后果的 `需要修订` 结论）：**命中**（证据：`docs/axiom-v21-schema-codec-and-rich-read/axiom-v21-schema-codec-and-rich-read-review.md`）。
- **本轮预期与预计投入**：
  - 预期 1：主 agent 在 `d=1` 再设计中闭合 `L-01`（补齐 `src/migration/dependency_graph.mbt` 与 `src/storage/filtered_views.mbt` 至 B1 人口，在 `D-03` 明确两处处置及对应单测/编译期校验，更新 `C-02`、`R-03` 与 `exp_04`）而不引入新的阻塞问题。
  - 预计投入：主 agent 再设计 `3–5` 分钟 + 独立评审复核 `3` 分钟。
- **偏离说明**：无。
- **证据位置**：
  - 评审账本：`docs/axiom-v21-schema-codec-and-rich-read/axiom-v21-schema-codec-and-rich-read-review.md`
  - 源码核查：`src/migration/dependency_graph.mbt:122-165`、`src/storage/filtered_views.mbt:167-356`、`src/runtime/controller.mbt:2960-3013, 3982-4029`
- **用量**：无（执行环境未报告）
- **活动墙钟**：约 4 分钟
- **下一步**：主 agent 按「再设计」流程存 `design-d1` 快照，处置 `L-01` 后再次派发独立评审。

## 立项修订 d=1 · 主 agent

- **模型与强度**：Gemini 4 Neon (High)
- **结论**：已存快照 `design-d1`，实质修订并闭合 `L-01`（补齐 B1 人口由 `19` 文件增至 `21` 文件，覆盖 `src/migration/dependency_graph.mbt:122-165` 与 `src/storage/filtered_views.mbt:167-356` 两处 `_ =>` 通配符文件；修订设计 `§1`、`§2(REQ-04)`、`D-03(#3/#5)`、`R-03`、`C-02`、`M-02-S1` 及 `evidence/d0/exp_04_b_population_and_unit_cost.txt`，明确 `dependency_graph.mbt` 显式提取 `Exists`/`NotExists` `host_property` 并附单元测试、`FilteredRelation` 在 `Schema::compile` 与 `filtered_views.mbt` 双重 Fail-Closed 拒收并附负控单测；注意事项 `L-02`/`L-03` 按协议保留在账本不写入设计）。
- **上一轮预期核对**：上轮预期独立评审给出明确 `通过` 或带具体攻击对象与后果的 `需要修订` 结论（预计 `4–6` 分钟）——**命中**（独立评审实证检出 `L-01` 2 处 `_ =>` 通配符盲区）。
- **本轮预期与预计投入**：
  - 预期 1：独立评审核验 `diff design-d1` 确认 `L-01` 已彻底闭合且无新阻塞问题，四项评审条件全部满足，结论为 `通过`（`status -> 实现中`，`next-step -> M-01-S1`）。
  - 预计投入：独立评审 `3–5` 分钟。
- **偏离说明**：无。
- **证据位置**：
  - 快照与差异：`docs/axiom-v21-schema-codec-and-rich-read/evidence/snapshots/design-d1/`
  - 修订后设计文档：`docs/axiom-v21-schema-codec-and-rich-read/axiom-v21-schema-codec-and-rich-read.md`
  - 评审账本：`docs/axiom-v21-schema-codec-and-rich-read/axiom-v21-schema-codec-and-rich-read-review.md`
  - 更新人口证据：`docs/axiom-v21-schema-codec-and-rich-read/evidence/d0/exp_04_b_population_and_unit_cost.txt`
- **用量**：无
- **活动墙钟**：约 3 分钟
- **下一步**：派发独立评审执行首次立项复审（`design-round: 1/3`）。

## 派发 · 主 agent（独立评审 · 首次立项评审 d=1）

- **派发对象**：独立评审（首次立项的评审，`design-round: 1/3`）
- **模型与强度**：Gemini 4 Neon (High)（`invoke_subagent TypeName="self" Model="inherit"`）
- **派发状态**：`status: 立项中`、`design-round: 1/3`、`cycle: 0/6`、`current-milestone: M-01`、`milestones: 0/3`、`risks: 2/5`、`next-step: 待评审`
- **用量**：无
- **活动墙钟**：< 1 分钟
- **下一步**：等待独立评审完成 `d=1` 复审并读取账本与状态头结论。


## 首次立项评审 d=1 · 独立评审

- **模型与强度**：Gemini 4 Neon (High)
- **结论**：`通过`（`status: 立项中 -> 实现中`，`design-round: 1/3`，`next-step: M-01-S1（REQ-01、REQ-02：Schema 驱动 JSON ↔ SqlValue 编解码器）`）。
- **上一轮预期核对**：
  - 预期 1（独立评审核验 `diff design-d1` 确认 `L-01` 已彻底闭合且无新阻塞问题，四项评审条件全部满足，结论为 `通过`，`status -> 实现中`，`next-step -> M-01-S1`）：**命中**（证据：`docs/axiom-v21-schema-codec-and-rich-read/axiom-v21-schema-codec-and-rich-read-review.md`、`docs/axiom-v21-schema-codec-and-rich-read/axiom-v21-schema-codec-and-rich-read.md`）。
- **本轮预期与预计投入**：
  - 预期 1：`M-01-S1` 完成后，`moon check --deny-warn --target native|js` 与 `.mbti` 零分叉检查退出 `0`。
  - 预期 2：`storage` 与 `runtime` 新增的 `REQ-01`/`REQ-02` 全类型正向、超 `2^53-1` `Int64`/高精度 `Decimal` 往返、非法输入拒收及 `@secret`/`@secretPii` 全深度剥离测试在 SQLite + PostgreSQL（`55439`）、`native` + `js` 下 100% 通过，既有测试零删减。
  - 预期 3：第 1 圈验收后 `剩余未闭合编号要求数(down)` 由 `10` 降至 `8`。
  - 预计投入：工作者 `25–30` 分钟 + 验收者 `10` 分钟。
- **偏离说明**：无。
- **证据位置**：
  - 快照差异：`node prompt/skill/cycle.mjs docs/axiom-v21-schema-codec-and-rich-read diff design-d1`
  - 评审账本：`docs/axiom-v21-schema-codec-and-rich-read/axiom-v21-schema-codec-and-rich-read-review.md`
  - 验收记录：`docs/axiom-v21-schema-codec-and-rich-read/axiom-v21-schema-codec-and-rich-read-acceptance.md`
  - 全仓源码二次核查：全仓 `src/**/*.mbt`（排除测试与 `.mbti`）`BoolExp`/`MatchExp` 模式匹配扫描，确认 21 个 B1 文件完备且其余 4 处特例匹配（`scoped_sequence.mbt:38-46`、`protocol.mbt:1845-1860`、`extremum.mbt:1162`、`keyset_batch.mbt:106`）为保守特例判定。
- **用量**：无（执行环境未报告）
- **活动墙钟**：约 3 分钟
- **下一步**：主 agent 派发工作者执行 `M-01-S1（REQ-01、REQ-02：Schema 驱动 JSON ↔ SqlValue 编解码器）`。

## 派发 · 主 agent（工作者 · M-01-S1）

- **派发对象**：工作者（`M-01-S1`，归属 `M-01`，Cycle 1）
- **模型与强度**：Gemini 4 Neon (High)（`invoke_subagent TypeName="self" Model="inherit"`）
- **派发状态**：`status: 实现中`、`design-round: 1/3`、`cycle: 0/6`、`current-milestone: M-01`、`milestones: 0/3`、`risks: 2/5`、`next-step: M-01-S1（REQ-01、REQ-02：Schema 驱动 JSON ↔ SqlValue 编解码器）`
- **结论摘要（立项 d=1）**：独立评审 `通过`（`L-01` 已闭合，`status -> 实现中`，`next-step -> M-01-S1`）
- **用量**：无
- **活动墙钟**：< 1 分钟
- **下一步**：等待工作者完成 `M-01-S1` 并提交检查点与「工作者提案」。

## Cycle 1 · 工作者（M-01-S1）

- **模型与强度**：Gemini 4 Neon (High)
- **结论**：完成 `M-01-S1`（`REQ-01`、`REQ-02`）实现与双库双目标回归测试，提交代码检查点 `15e31b3` 并留存客观「工作者提案」；`M-01` 保持 `开放` 交验收者核验。
- **上一轮预期核对**：
  - 预期 1（`moon check --deny-warn --target native|js` 与 `.mbti` 零分叉检查退出 `0`）：工作者侧实测退出 `0`（待验收者独立核验；证据：`docs/axiom-v21-schema-codec-and-rich-read/evidence/cycle-1/m01_s1_verify.txt`）。
  - 预期 2（`storage` 与 `runtime` 新增 `REQ-01`/`REQ-02` 测试在 SQLite + PG `55439`、`native` + `js` 100% 通过且无既有测试删减）：工作者侧实测 `141/141`（`native`）与 `141/141`（`js`）退出 `0`（待验收者独立核验；证据同上）。
  - 预期 3（`progress` 由 `10` 降至 `8`）：待验收者核验后更新。
- **本轮预期与预计投入**：
  - 预期 1：验收者在干净克隆上复验 `M-01-S1` 门禁与对抗性边界用例通过，推进至 `M-01-S2`。
  - 预计投入：验收者约 `10` 分钟。
- **偏离说明**：无。
- **证据位置**：
  - 代码检查点：`15e31b3`（分支 `axiom-v21-schema-codec-and-rich-read`）
  - 验证日志：`docs/axiom-v21-schema-codec-and-rich-read/evidence/cycle-1/m01_s1_verify.txt`
  - 工作者提案：`docs/axiom-v21-schema-codec-and-rich-read/axiom-v21-schema-codec-and-rich-read-acceptance.md`
- **用量**：无（执行环境未报告）
- **活动墙钟**：约 19 分钟
- **下一步**：交付验收者执行第 1 圈独立核验。

## 派发 · 主 agent（验收者 · 圈 c=1 / M-01-S1）

- **派发对象**：验收者（圈 `c=1`，`M-01-S1`）
- **模型与强度**：Gemini 4 Neon (High)（`invoke_subagent TypeName="self" Model="inherit"`）
- **派发状态**：`status: 实现中`、`cycle: 0/6` -> 待验收者推进至 `1/6`、`current-milestone: M-01`（`开放`）、`next-step: M-01-S1`
- **结论摘要（步 M-01-S1）**：工作者已提交代码检查点 `15e31b3` 与文档证据提交 `390334d`（推送至 `origin axiom-v21-schema-codec-and-rich-read`）并填写客观「工作者提案」
- **用量**：无
- **活动墙钟**：< 1 分钟
- **下一步**：等待独立验收者完成 `c=1` 干净克隆复验与对抗审查并给出结论。

## Cycle 1 · 验收者（M-01-S1）

- **模型与强度**：Gemini 4 Neon (High)
- **结论**：`接受`（`cycle: 0/6 -> 1/6`，`progress: 剩余未闭合编号要求数(down): 10, 8`，`M-01` 保持 `开放`，`next-step -> M-01-S2（REQ-03：写交互幂等重放结果保留，退休 R-04）`）。`REQ-01`、`REQ-02` 已独立复验闭合，0 阻塞实现缺陷。
- **上一轮预期核对**：
  - 预期 1（`moon check --deny-warn --target native && moon check --deny-warn --target js` 与 `moon info` `native`/`js` `.mbti` 零分叉退出 `0`）：**命中**（在 `15e31b3` 干净克隆上实测退出 `0`，证据：`docs/axiom-v21-schema-codec-and-rich-read/evidence/cycle-1/c1_acceptance_clean_clone.txt`）。
  - 预期 2（`fluxionlab/axiom/storage` 与 `fluxionlab/axiom/runtime` 新增 `REQ-01`/`REQ-02` 正向与负控回归测试在 `--target native` 与 `--target js`、SQLite + PostgreSQL `55439` 上 100% 通过且无既有测试删减）：**命中**（在 `15e31b3` 干净克隆上实测 `native 141/141`、`js 141/141` 通过；基线 `fa73413` 为 `135`，净增 `6` 项测试，0 删减，证据同上）。
  - 预期 3（`progress` `剩余未闭合编号要求数(down)` 由 `10` 降至 `8`）：**命中**（已通过 `cycle.mjs progress append 8` 记账，证据：`docs/axiom-v21-schema-codec-and-rich-read/axiom-v21-schema-codec-and-rich-read.md`）。
- **本轮预期与预计投入**：
  - 预期 1：`M-01-S2` 新增的 `REQ-03` 双库双目标测试（覆盖 `dispatch`/`dispatch_event_source`/`BusinessTransactionScope::dispatch`、精确 `SqlValue` 还原、副作用零重复执行、原始 SQL 直查 `_DispatchIdempotency_.result_json` 零 `@secret`/`@secretPii` 明文与旧行兼容）100% 通过。
  - 预期 2：完整门禁 `bash scripts/ci.sh` 在 `M-01-S2` 最终代码提交的干净克隆上退出 `0`（`wasm-gc`/`native`/`js` 全绿、`.mbti` 零分叉、既有测试零删减）。
  - 预期 3：`c=2` 验收通过后，`progress` 由 `8` 降至 `7`，`R-04` 退休（`risks: 3/5`），`M-01` 转为 `已完成`（`milestones: 1/3`）。
  - 预计投入：工作者约 `20–30` 分钟 + 验收者约 `10–15` 分钟。
- **偏离说明**：无。
- **证据位置**：
  - 干净克隆复验日志：`docs/axiom-v21-schema-codec-and-rich-read/evidence/cycle-1/c1_acceptance_clean_clone.txt`
  - 验收记录：`docs/axiom-v21-schema-codec-and-rich-read/axiom-v21-schema-codec-and-rich-read-acceptance.md`
  - 设计文档状态头：`docs/axiom-v21-schema-codec-and-rich-read/axiom-v21-schema-codec-and-rich-read.md`
- **用量**：无（执行环境未报告）
- **活动墙钟**：约 6 分钟
- **下一步**：主 agent 派发新工作者执行 `M-01-S2（REQ-03：写交互幂等重放结果保留，退休 R-04）`。

## 派发 · 主 agent（工作者 · M-01-S2）

- **派发对象**：工作者（`M-01-S2`，归属 `M-01`，Cycle 2）
- **模型与强度**：Gemini 4 Neon (High)（`invoke_subagent TypeName="self" Model="inherit"`）
- **派发状态**：`status: 实现中`、`cycle: 1/6`、`current-milestone: M-01`（`开放`）、`milestones: 0/3`、`risks: 2/5`、`progress: 剩余未闭合编号要求数(down): 10, 8`、`next-step: M-01-S2（REQ-03：写交互幂等重放结果保留，退休 R-04）`
- **结论摘要（圈 c=1）**：验收者判 `接受`（代码提交 `15e31b3` 干净克隆复验全绿，0 阻塞缺陷，`REQ-01`/`REQ-02` 闭合，`progress: 10 -> 8`）
- **用量**：无
- **活动墙钟**：< 1 分钟
- **下一步**：等待工作者完成 `M-01-S2`、通过完整 `bash scripts/ci.sh`、提交检查点、将 `M-01` 标为 `待审` 并填写「工作者提案」。

## Cycle 2 · 工作者（M-01-S2）

- **模型与强度**：Gemini 4 Neon (High)
- **结论**：完成 `M-01-S2`（`REQ-03` 写交互幂等重放变更摘要无损保留与 `@secret`/`@secretPii` 零落盘、`R-04` 消除验证），完整门禁 `bash scripts/ci.sh` 退出 `0`，将 `M-01` 标为 `待审`，提交代码检查点 `abcc6c8`。
- **上一轮预期核对**：工作者不作终判，交第 2 圈验收者独立核对。
- **本轮预期与预计投入**：交验收者独立核验 `abcc6c8` 干净克隆。
- **偏离说明**：无。
- **证据位置**：
  - 代码检查点提交：`abcc6c8`
  - 全仓 CI 门禁日志：`docs/axiom-v21-schema-codec-and-rich-read/evidence/cycle-2/m01_s2_ci.txt`（`wasm-gc 58/58`、`native 592/592`、`js 591/591`，退出 `0`，耗时 `2m30s`）
  - 工作者提案：`docs/axiom-v21-schema-codec-and-rich-read/axiom-v21-schema-codec-and-rich-read-acceptance.md`
- **用量**：无（执行环境未报告）
- **活动墙钟**：约 15 分钟
- **下一步**：交付验收者执行第 2 圈独立核验与 `M-01` 验收。

## 派发 · 主 agent（验收者 · 圈 c=2 / M-01-S2 & M-01 待审）

- **派发对象**：验收者（圈 `c=2`，`M-01-S2` 与 `M-01` 全里程碑 `待审` 核验）
- **模型与强度**：Gemini 4 Neon (High)（`invoke_subagent TypeName="self" Model="inherit"`）
- **派发状态**：`status: 实现中`、`cycle: 1/6` -> 待验收者推进至 `2/6`、`current-milestone: M-01`（`待审`）、`risks: 2/5`、`next-step: M-01-S2（REQ-03：写交互幂等重放结果保留，退休 R-04）`
- **结论摘要（步 M-01-S2）**：工作者已提交代码检查点 `abcc6c8` 与文档证据提交 `dd0d041`（推送至 `origin axiom-v21-schema-codec-and-rich-read`），将 `M-01` 标为 `待审` 并填写「工作者提案」
- **用量**：无
- **活动墙钟**：< 1 分钟
- **下一步**：等待独立验收者在 `abcc6c8` 干净克隆上完成 `c=2` 全里程碑 `M-01` 核验并给出结论。

## Cycle 2 · 验收者（M-01-S2 & M-01 待审）

- **模型与强度**：Gemini 4 Neon (High)
- **结论**：`接受`（`cycle: 1/6 -> 2/6`，`progress: 剩余未闭合编号要求数(down): 10, 8, 7`，`R-04` 退休 `risks: 2/5 -> 3/5`，`M-01` 标为 `已完成` `milestones: 0/3 -> 1/3`，`current-milestone: M-01 -> M-02`，`next-step -> M-02-S1（REQ-04、REQ-05：跨实体 Exists/NotExists 7 子包闭合、Pass 5 索引、MigrationManifest 与单条 SQL 下推，退休 R-03）`）。`REQ-03` 与契约 `C-01` 全部闭合，0 阻塞实现缺陷。
- **上一轮预期核对**：
  - 预期 1（`M-01-S2` 新增的 `REQ-03` 双库双目标测试覆盖 `dispatch`/`dispatch_event_source`/`BusinessTransactionScope::dispatch`、精确 `SqlValue` 还原、副作用零重复执行、原始 SQL 直查 `_DispatchIdempotency_.result_json` 零 `@secret`/`@secretPii` 明文与旧行兼容 100% 通过）：**命中**（干净克隆 `abcc6c8` 上全绿通过，证据：`docs/axiom-v21-schema-codec-and-rich-read/evidence/cycle-2/c2_acceptance_clean_clone.txt`）。
  - 预期 2（完整门禁 `bash scripts/ci.sh` 在 `M-01-S2` 最终代码提交的干净克隆上退出 `0`，`wasm-gc`/`native`/`js` 全绿、`.mbti` 零分叉、既有测试零删减）：**命中**（干净克隆 `abcc6c8` 上 `bash scripts/ci.sh` 退出 `0`，耗时 `2m30s`：`wasm-gc 58/58`、`native 592/592`、`js 591/591`，`.mbti` 零漂移零分叉，`AXIOM_Q06_SNAPSHOT` 三项哈希零漂移，既有测试 0 删减；证据同上）。
  - 预期 3（`c=2` 验收通过后，`progress` 由 `8` 降至 `7`，`R-04` 退休 `risks: 3/5`，`M-01` 转为 `已完成` `milestones: 1/3`）：**命中**（已通过 `cycle.mjs` 落盘更新，证据：`docs/axiom-v21-schema-codec-and-rich-read/axiom-v21-schema-codec-and-rich-read.md`）。
  - 估算核对（设计 §7 `M-01` 完成节点）：`M-01` 实际 2 圈完成（`M-01-S1` 工作者 19m + 验收 6m；`M-01-S2` 工作者 15m + 验收 5m，返工率 0%），优于预计投入（工作者 20–30m、验收者 10–15m），剩余 3 个核心执行步 + 1 圈缓冲与 `C = 6` 一致，无需调整 `C`。
- **本轮预期与预计投入**：
  - 预期 1：`src/core` `--target wasm-gc`、全仓 `moon check --deny-warn --target native|js` 与 `.mbti` `native`/`js` 零分叉检查退出 `0`，B1 21 个生产文件（含 `dependency_graph.mbt` 与 `filtered_views.mbt` 专项单测）全部闭合且 `AXIOM_Q06_SNAPSHOT` 三项哈希零漂移。
  - 预期 2：`REQ-04` 与 `REQ-05` 新增测试（编译校验正负控、Pass 5 目标列索引合成、`MigrationManifest` 往返、双库 `Exists`/`NotExists` 含嵌套 `HierarchyMatch`/视图/跨标度 `Decimal`/`DataPolicy`/`MatchLock` 与 `CountingDriver` SQL 计数 = `1`）在 SQLite + PostgreSQL（`55439`）、`native` + `js` 下 100% 通过且既有测试零删减。
  - 预期 3：`c=3` 验收通过后，`progress` 由 `7` 降至 `5`，`R-03` 退休（`risks: 4/5`），`M-02` 保持 `开放` 推进至 `M-02-S2`。
  - 预计投入：工作者约 `25–35` 分钟 + 验收者约 `10–15` 分钟。
- **偏离说明**：无（`M-01` 与 `M-02` 共用同一进度量 `剩余未闭合编号要求数(down)`，直接 `progress append 7` 延续单调序列而不重定义同名量）。
- **证据位置**：
  - 干净克隆全量 CI 复验日志：`docs/axiom-v21-schema-codec-and-rich-read/evidence/cycle-2/c2_acceptance_clean_clone.txt`
  - 验收记录：`docs/axiom-v21-schema-codec-and-rich-read/axiom-v21-schema-codec-and-rich-read-acceptance.md`
  - 设计文档状态头与里程碑/风险表：`docs/axiom-v21-schema-codec-and-rich-read/axiom-v21-schema-codec-and-rich-read.md`
- **用量**：无（执行环境未报告）
- **活动墙钟**：约 5 分钟（含干净克隆全量 `bash scripts/ci.sh` `2m30s`）
- **下一步**：主 agent 派发新工作者执行 `M-02-S1（REQ-04、REQ-05：跨实体 Exists/NotExists 7 子包闭合、Pass 5 索引、MigrationManifest 与单条 SQL 下推，退休 R-03）`。

## 派发 · 主 agent（工作者 · M-02-S1）

- **派发对象**：工作者（`M-02-S1`，归属 `M-02`，Cycle 3）
- **模型与强度**：Gemini 4 Neon (High)（`invoke_subagent TypeName="self" Model="inherit"`）
- **派发状态**：`status: 实现中`、`cycle: 2/6`、`current-milestone: M-02`（`开放`）、`milestones: 1/3`、`risks: 3/5`、`progress: 剩余未闭合编号要求数(down): 10, 8, 7`、`next-step: M-02-S1（REQ-04、REQ-05：跨实体 Exists/NotExists 7 子包闭合、Pass 5 索引、MigrationManifest 与单条 SQL 下推，退休 R-03）`
- **结论摘要（圈 c=2）**：验收者判 `接受`（代码提交 `abcc6c8` 干净克隆完整 `bash scripts/ci.sh` 全绿，0 阻塞缺陷，`M-01` 完成、`R-04` 退休、`progress: 8 -> 7`）
- **用量**：无
- **活动墙钟**：< 1 分钟
- **下一步**：等待工作者完成 `M-02-S1` 并提交检查点与「工作者提案」。

## Cycle 3 · 工作者（M-02-S1）

- **模型与强度**：Gemini 4 Neon (High)
- **结论**：完成 `M-02-S1`（`REQ-04`、`REQ-05` 跨实体 `Exists`/`NotExists` 7 子包 21 个生产文件闭合、Pass 5 目标列索引合成、`MigrationManifest` 编解码与零 `AXIOM_Q06_SNAPSHOT` 漂移、`ERStorage` 单条参数化 SQL 下推与 `DataPolicy`/`AdmissionSnapshot.MatchLock` 贯通，`R-03` 消除验证），提交代码检查点 `79d0c80`，`M-02` 保持 `开放`。
- **上一轮预期核对**：工作者不作终判，交第 3 圈验收者独立核对。
- **本轮预期与预计投入**：交第 3 圈验收者独立核验 `79d0c80` 干净克隆。
- **偏离说明**：无。
- **证据位置**：
  - 代码检查点提交：`79d0c80`
  - 核心/存储/运行期/迁移多目标验证日志：`docs/axiom-v21-schema-codec-and-rich-read/evidence/cycle-3/m02_s1_verify.txt`（`wasm-gc 62/62`、`native 271/271`、`js 271/271`、`.mbti` 零分叉）
  - `AXIOM_Q06_SNAPSHOT` 与 B1/B3 核查日志：`docs/axiom-v21-schema-codec-and-rich-read/evidence/cycle-3/m02_s1_snapshot_and_b1_b3.txt`（三项哈希零漂移、B1 `21/21`、0 越界 `extern`）
  - `computations`/`async_computations` 回归日志：`docs/axiom-v21-schema-codec-and-rich-read/evidence/cycle-3/m02_s1_comp_async_native.txt`（`240/240`）
  - 工作者提案：`docs/axiom-v21-schema-codec-and-rich-read/axiom-v21-schema-codec-and-rich-read-acceptance.md`
- **用量**：无（执行环境未报告）
- **活动墙钟**：约 22 分钟
- **下一步**：交付验收者执行第 3 圈独立核验。

## 派发 · 主 agent（验收者 · 圈 c=3 / M-02-S1）

- **派发对象**：验收者（圈 `c=3`，`M-02-S1`）
- **模型与强度**：Gemini 4 Neon (High)（`invoke_subagent TypeName="self" Model="inherit"`）
- **派发状态**：`status: 实现中`、`cycle: 2/6` -> 待验收者推进至 `3/6`、`current-milestone: M-02`（`开放`）、`risks: 3/5`、`next-step: M-02-S1`
- **结论摘要（步 M-02-S1）**：工作者已提交代码检查点 `79d0c80` 与文档证据提交 `3eeb961`（推送至 `origin axiom-v21-schema-codec-and-rich-read`）并填写「工作者提案」
- **用量**：无
- **活动墙钟**：< 1 分钟
- **下一步**：等待独立验收者在 `79d0c80` 干净克隆上完成 `c=3` 独立复验与对抗审查并给出结论。


## Cycle 3 · 验收者（M-02-S1）

- **模型与强度**：Gemini 4 Neon (High)
- **结论**：**接受**（在提交 `79d0c80` 的干净克隆上独立复验完整 `bash scripts/ci.sh` 与 B1/B3 结构核查全部通过，无阻塞实现缺陷；`REQ-04`、`REQ-05` 闭合，`R-03` 已退休（`risks: 4/5`），`progress` 由 `7` 降至 `5`，`cycle` 推进至 `3/6`，`M-02` 保持 `开放` 并推进至 `M-02-S2`）。
- **上一轮预期核对**：
  1. `src/core` `--target wasm-gc`、全仓 `moon check --deny-warn --target native|js`、`.mbti` 零分叉、B1 21 生产文件闭合（含 2 处通配符专项单测）与 `AXIOM_Q06_SNAPSHOT` 三项哈希零漂移：**命中**（`evidence/cycle-3/c3_acceptance_clean_clone.txt`：`wasm-gc 62/62`、`.mbti` 零漂移零分叉、B1 `21/21`、`AXIOM_Q06_SNAPSHOT` 三项哈希在 SQLite/PG 与 `native`/`js` 上均零漂移）。
  2. `REQ-04`/`REQ-05` 双库双目标正负控回归与 `CountingDriver` SQL 计数 = `1` 100% 通过且既有测试零删减：**命中**（`native 601/601`、`js 600/600`，较 `c=2` 净增 `9` 测、0 删减）。
  3. 验收通过后 `progress` 降至 `5`、`R-03` 退休、`M-02` 保持 `开放` 推进至 `M-02-S2`：**命中**；投入预计工作者 `25–35m` + 验收者 `10–15m`，实测工作者 `22m` + 验收者 `5.5m`。
- **本轮预期与预计投入**：
  1. 完整 `bash scripts/ci.sh` 在 `M-02-S2` 代码检查点干净克隆上退出 `0`（含 `moon fmt --check`、`.mbti` `native`/`js` 零分叉、`wasm-gc`/`native`/`js` 全量测试与 `AXIOM_Q06_SNAPSHOT` 零漂移，既有测试零删减）。
  2. `REQ-06`（真实 PG `pgvector 0.8.6` `include_distance_as` + `find_page(Offset, include_total=true)` + `DataPolicy.attribute_query` + `HnswIterativeScan` 召回对照 + SQLite 负控）与 `REQ-07`（SQLite + PG $N \ge 20, K = 3$ 实证 `3` 条 SQL、复合键、`NULL`、视图、`@secret` 剥离）全部先红后绿测试 100% 通过。
  3. `c=4` 验收通过后 `progress` 降至 `3`、`R-05` 退休（`risks: 5/5`）、`M-02` 转为 `已完成`（`milestones: 2/3`），契约 `C-02` 通过并推进至 `M-03-S1`。
  - **预计投入**：工作者约 `30–40` 分钟 + 验收者约 `12–18` 分钟。
- **偏离说明**：本步虽为 `M-02` 首步（非 `待审`），干净克隆直接运行了完整 `bash scripts/ci.sh`（耗时 `2m31s`），严格强于局部验证门禁，同时完整覆盖 `computations`/`async_computations` 回归与 `AXIOM_Q06_SNAPSHOT` 双库双目标零漂移核验，满足「验收的范围与局部保留续验」目的。
- **证据位置**：
  - 干净克隆独立复验日志：`docs/axiom-v21-schema-codec-and-rich-read/evidence/cycle-3/c3_acceptance_clean_clone.txt`
  - 验收记录与下一步：`docs/axiom-v21-schema-codec-and-rich-read/axiom-v21-schema-codec-and-rich-read-acceptance.md`
  - 状态头与 `R-03` 退休更新：`docs/axiom-v21-schema-codec-and-rich-read/axiom-v21-schema-codec-and-rich-read.md`
- **用量**：无（执行环境未报告）
- **活动墙钟**：约 5.5 分钟（`2026-12-16T20:53:31Z` – `2026-12-16T20:58:53Z`）
- **下一步**：`M-02-S2（REQ-06、REQ-07：向量距离投影与 hnsw.iterative_scan、KeyEquiJoin 批量关联水合，退休 R-05，完成全量 CI 后标 M-02 待审）`。

## 派发 · 主 agent（工作者 · M-02-S2）

- **派发对象**：工作者（`M-02-S2`，归属 `M-02`，Cycle 4）
- **模型与强度**：Gemini 4 Neon (High)（`invoke_subagent TypeName="self" Model="inherit"`）
- **派发状态**：`status: 实现中`、`cycle: 3/6`、`current-milestone: M-02`（`开放`）、`milestones: 1/3`、`risks: 4/5`、`progress: 剩余未闭合编号要求数(down): 10, 8, 7, 5`、`next-step: M-02-S2（REQ-06、REQ-07：向量距离投影与 hnsw.iterative_scan、KeyEquiJoin 批量关联水合，退休 R-05，完成全量 CI 后标 M-02 待审）`
- **结论摘要（圈 c=3）**：验收者判 `接受`（代码提交 `79d0c80` 干净克隆完整 `bash scripts/ci.sh` 全绿，0 阻塞缺陷，B1 `21/21` 闭合，`REQ-04`/`REQ-05` 闭合、`R-03` 退休、`progress: 7 -> 5`）
- **用量**：无
- **活动墙钟**：< 1 分钟
- **下一步**：等待工作者完成 `M-02-S2`、通过完整 `bash scripts/ci.sh`、提交检查点、将 `M-02` 标为 `待审` 并填写「工作者提案」。


## Cycle 4 · 工作者（M-02-S2）

- **模型与强度**：Gemini 4 Neon (High)
- **结论**：完成 `M-02-S2`（`REQ-06` 向量距离虚拟列投影与 PostgreSQL `HnswIterativeScan`、`REQ-07` `KeyEquiJoin` 常数级批量关联水合与 runtime `@secret`/`@secretPii` 自动剥离、`R-05` 验证），完整门禁 `bash scripts/ci.sh` 在代码检查点 `5683486` 上退出 `0`，将 `M-02` 标为 `待审`。
- **上一轮预期核对**：工作者不作终判，交第 4 圈验收者独立核对。
- **本轮预期与预计投入**：交第 4 圈验收者在 `5683486` 干净克隆上独立复验 `M-02-S2` 与 `M-02`（预计验收者约 `12–18` 分钟）。
- **偏离说明**：无。
- **证据位置**：
  - 代码检查点提交：`5683486`（分支 `axiom-v21-schema-codec-and-rich-read`）
  - 完整 CI 门禁日志：`docs/axiom-v21-schema-codec-and-rich-read/evidence/cycle-4/m02_s2_ci.txt`（`wasm-gc 62/62`、`native 608/608`、`js 607/607`，退出 `0`，耗时 `2m28s`，`AXIOM_Q06_SNAPSHOT` 三项哈希零漂移）
  - 工作者提案：`docs/axiom-v21-schema-codec-and-rich-read/axiom-v21-schema-codec-and-rich-read-acceptance.md`
- **用量**：无（执行环境未报告）
- **活动墙钟**：约 26 分钟
- **下一步**：交付验收者执行第 4 圈独立核验与 `M-02` 验收。

## 派发 · 主 agent（验收者 · 圈 c=4 / M-02-S2 & M-02 待审）

- **派发对象**：验收者（圈 `c=4`，`M-02-S2` 与 `M-02` 全里程碑 `待审` 核验）
- **模型与强度**：Gemini 4 Neon (High)（`invoke_subagent TypeName="self" Model="inherit"`）
- **派发状态**：`status: 实现中`、`cycle: 3/6` -> 待验收者推进至 `4/6`、`current-milestone: M-02`（`待审`）、`risks: 4/5`、`next-step: M-02-S2`
- **结论摘要（步 M-02-S2）**：工作者已提交代码检查点 `5683486` 与文档证据提交 `f5ed96d`（推送至 `origin axiom-v21-schema-codec-and-rich-read`），将 `M-02` 标为 `待审` 并填写「工作者提案」
- **用量**：无
- **活动墙钟**：< 1 分钟
- **下一步**：等待独立验收者在 `5683486` 干净克隆上完成 `c=4` 全里程碑 `M-02` 核验并给出结论。

## Cycle 4 · 验收者（M-02-S2 & M-02 待审）

- **模型与强度**：Gemini 4 Neon (High)
- **结论**：**接受**（在提交 `5683486` 的干净克隆上独立复验完整 `bash scripts/ci.sh` 与对抗性源码/测试审计通过，无阻塞 `M-02` 的实现缺陷；`REQ-06`、`REQ-07` 闭合，`R-05` 已退休（`risks: 5/5`），契约 `C-02` 全部达标，`M-02` 标为 `已完成`（`milestones: 2/3`），`progress` 由 `5` 降至 `3`，`cycle` 推进至 `4/6`，`current-milestone` 切换至 `M-03`，推进至 `M-03-S1`；检出 1 项测试注释/标题术语卫生缺陷 `D-C4-01`，依据概念 8 分配为 `M-03-S1`（`REQ-09` B3）必达完成条件）。
- **上一轮预期核对**：
  1. 完整 `bash scripts/ci.sh` 在 `M-02-S2` 代码检查点干净克隆上退出 `0`（含 `moon fmt --check`、`.mbti` `native`/`js` 零分叉、`wasm-gc`/`native`/`js` 全量测试与 `AXIOM_Q06_SNAPSHOT` 三项哈希零漂移，既有测试零删减）：**命中**（在 `5683486` 干净克隆上实测退出 `0`，耗时 `2m33s`：`wasm-gc 62/62`、`native 608/608`、`js 607/607`，净增 `7` 测、既有测试 `0` 删减，`AXIOM_Q06_SNAPSHOT` 三项哈希在 SQLite/PG、`native`/`js` 零漂移；证据：`docs/axiom-v21-schema-codec-and-rich-read/evidence/cycle-4/c4_acceptance_clean_clone.txt`）。
  2. `REQ-06`（真实 PG `pgvector 0.8.6` `include_distance_as` + `find_page(Offset, include_total=true)` + `DataPolicy.attribute_query` + `HnswIterativeScan` 召回对照 + SQLite 负控）与 `REQ-07`（SQLite + PG $N \ge 20, K = 3$ 实证 `3` 条 SQL、复合键、`NULL`、视图、`@secret` 剥离）全部先红后绿测试 100% 通过：**命中**（双库双目标 7 项回归测试全绿且逐行审计无绕过；证据同上）。
  3. `c=4` 验收通过后 `progress` 降至 `3`、`R-05` 退休（`risks: 5/5`）、`M-02` 转为 `已完成`（`milestones: 2/3`），契约 `C-02` 通过并推进至 `M-03-S1`：**命中**；投入预计工作者 `30–40m` + 验收者 `12–18m`，实测工作者 `26m` + 验收者 `7.5m`。
- **缺陷检索行**：
  - `缺陷 | Task §5.5 & §任务特定说明 4 & REQ-09 (B3) 术语卫生 | 其它·跨模块（src/storage & src/runtime 测试文件） | 新增测试注释与测试标题含内部需求/风险编号 REQ-06/REQ-07/R-05（7 行），未执行 src/ 内部编号正则扫描 | D-C4-01（分配至 M-03-S1 阻塞 M-03 完成，不阻塞 M-02） | 5683486（src/storage/v21_vector_distance_and_iterative_scan_test.mbt:499; src/runtime/v21_vector_and_lookup_hydration_test.mbt:3,7,183,256,837,844）`
- **本轮预期与预计投入**：
  1. 在 `origin/axiom-v2-1` 的干净克隆上执行完整门禁 `bash scripts/ci.sh` 退出 `0`（含 `moon fmt --check`、`.mbti` `native`/`js` 零漂移零分叉、`src/core wasm-gc`、`native` 与 `js` 全量测试含 `README.mbt.md` 新增 v2.1 `mbt check` 块、以及 `AXIOM_Q06_SNAPSHOT` 三项哈希零漂移）。
  2. B1/B2/B3 全量清查残余全部为 `0`（全部 Q-03 新增顶层公开符号及 `ManagedRuntime` 转发方法在 `src/pkg.generated.mbti` 导出、`D-C4-01` 清零且 `src/` 术语卫生 0 命中、PR 仅合并至 `axiom-v2-1`、`origin/main` 与 `/Users/camus/Work/fluxionlab/axiom` 零变动）。
  3. `c=5` 终验通过后，`progress` 由 `3` 降至 `0`，`M-03` 转为 `已完成`（`milestones: 3/3`），`risks: 5/5`，`status` 转为 `已完成`。
  - **预计投入**：工作者约 `20–30` 分钟 + 验收者约 `10–15` 分钟。
- **偏离说明**：`M-02` 与 `M-03` 共用同一进度量 `剩余未闭合编号要求数(down)`，按 `M-01 -> M-02` 既定惯例直接 `progress append 3` 延续单调序列而不重定义同名量。
- **证据位置**：
  - 干净克隆独立复验日志：`docs/axiom-v21-schema-codec-and-rich-read/evidence/cycle-4/c4_acceptance_clean_clone.txt`
  - 验收记录与缺陷卡 `D-C4-01`：`docs/axiom-v21-schema-codec-and-rich-read/axiom-v21-schema-codec-and-rich-read-acceptance.md`
  - 设计文档状态头与 `M-02`/`R-05` 更新：`docs/axiom-v21-schema-codec-and-rich-read/axiom-v21-schema-codec-and-rich-read.md`
- **用量**：无（执行环境未报告）
- **活动墙钟**：约 7.5 分钟（`2026-12-16T21:26:49Z` – `2026-12-16T21:34:11Z`，含干净克隆全量 `bash scripts/ci.sh` `2m33s`）
- **下一步**：`M-03-S1（REQ-08、REQ-09、REQ-10：@axiom 门面闭合与 ManagedRuntime 转发、README.mbt.md v2.1 示例、B1/B2/B3 与术语卫生清查含 D-C4-01、合入 origin/axiom-v2-1 并标 M-03 待审）`。

## 派发 · 主 agent（工作者 · M-03-S1）

- **派发对象**：工作者（`M-03-S1`，归属 `M-03`，Cycle 5）
- **模型与强度**：Gemini 4 Neon (High)（`invoke_subagent TypeName="self" Model="inherit"`）
- **派发状态**：`status: 实现中`、`cycle: 4/6`、`current-milestone: M-03`（`开放`）、`milestones: 2/3`、`risks: 5/5`、`progress: 剩余未闭合编号要求数(down): 10, 8, 7, 5, 3`、`next-step: M-03-S1（REQ-08、REQ-09、REQ-10：@axiom 门面闭合与 ManagedRuntime 转发、README.mbt.md v2.1 示例、B1/B2/B3 与术语卫生清查含 D-C4-01、合入 origin/axiom-v2-1 并标 M-03 待审）`
- **结论摘要（圈 c=4）**：验收者判 `接受`（代码提交 `5683486` 干净克隆完整 `bash scripts/ci.sh` 全绿，`M-02` 完成、`R-05` 退休、`progress: 5 -> 3`；测试注释术语卫生缺陷 `D-C4-01` 已按概念 8 分配至 `M-03-S1`）
- **用量**：无
- **活动墙钟**：< 1 分钟
- **下一步**：等待工作者完成 `M-03-S1`（`@axiom` 门面、`ManagedRuntime`、`README.mbt.md` v2.1 示例、`D-C4-01` 与 B1/B2/B3 清查、完整 `bash scripts/ci.sh`、PR 合入 `origin/axiom-v2-1` 并标 `M-03` `待审`）。

## Cycle 5 · 工作者（M-03-S1）

- **模型与强度**：Gemini 4 Neon (High)
- **结论**：完成 `M-03-S1`（`REQ-08`、`REQ-09`、`REQ-10` 与 `D-C4-01` 清零），提交代码检查点 `4c244bd`，完整门禁 `bash scripts/ci.sh` 退出 `0`，PR `#10` 经 `--base axiom-v2-1 --merge` 合入 `origin/axiom-v2-1`（合并提交 `9a0a9ab`），将 `M-03` 标为 `待审`。
- **上一轮预期核对**：工作者不作终判，交第 5 圈验收者在 `origin/axiom-v2-1` 干净克隆上独立核对。
- **本轮预期与预计投入**：交第 5 圈验收者在 `origin/axiom-v2-1`（`9a0a9ab`）干净克隆上执行终验（预计验收者约 `10–15` 分钟）。
- **偏离说明**：无。
- **证据位置**：
  - 代码检查点提交：`4c244bd`（PR `#10` 合入 `origin/axiom-v2-1`：`9a0a9abf86504153871e56da3218ec452cd647ef`）
  - 全仓 CI 门禁日志：`docs/axiom-v21-schema-codec-and-rich-read/evidence/cycle-5/m03_s1_ci.txt`（`wasm-gc 62/62`、`native 611/611`、`js 610/610`，退出 `0`，耗时 `2m10s`）
  - B1/B2/B3 与快照核查日志：`docs/axiom-v21-schema-codec-and-rich-read/evidence/cycle-5/m03_s1_b1_b2_b3_audit.txt`（B2 `11/11` + `7/7`、B3 `0` 命中、`AXIOM_Q06_SNAPSHOT` 零漂移、`README.mbt.md` `6/6`）
  - PR 合入元数据：`docs/axiom-v21-schema-codec-and-rich-read/evidence/cycle-5/m03_s1_pr_merge.txt`
  - 工作者提案：`docs/axiom-v21-schema-codec-and-rich-read/axiom-v21-schema-codec-and-rich-read-acceptance.md`
- **用量**：无（执行环境未报告）
- **活动墙钟**：约 11 分钟
- **下一步**：交付验收者在 `origin/axiom-v2-1` 干净克隆上执行第 5 圈终验。
