# 运行记录：axiom-honoured-declarations

<!-- generated-by: orchestrated-task | template-sha256: 1e225a5e0ab8 | generated-at: 2026-12-20 -->

执行环境说明：子 agent 由主 agent 以后台子任务启动，上下文与主 agent 隔离；子 agent 不能在运行中向主 agent 提问，按「对话边界」的降级方式执行；可向已结束的子 agent 追加输入以续用；子 agent 的模型继承主会话。

## 立项 d0 · 主 agent

- 模型与强度：Claude Fable 5.2，会话默认。
- 结论：设计七部分写出，状态头初始化，待首次立项的评审。
- 对上一轮预期的核对：无上一轮。
- 本轮预期：独立评审对四个评审条件给出结论；预计 1 次评审调用。
- 偏离：契约的「真实切片上的运行」取立项前在基线上执行的探针（11 个测试）与基线 CI，未在本轮另行运行；单位成本未计时，在设计中标为假设。目的（契约在真实路径上有计数）由探针输出与人口计数满足，单位成本的缺口列在契约内并在首次验收时以实测替换。
- 证据：`evidence/d0/probe/run.log`，`evidence/d0/baseline-ci-7a476fd.log`。
- 用量：无（主会话不单独报告）。活动墙钟：约 40 分钟。
- 下一步：起独立评审（首次立项的评审）。

## 立项 d0 · 独立评审（首次立项的评审）

- 模型与强度：Claude Fable 5.2，会话默认（Task「模型放置」记载的例外：本次评审在负责人的模型指定到达前已启动，不中途更换）。
- 结论：需要修订。`design-round` 0/3 → 1/3，`status` 保持 `立项中`。阻塞 3 项（B-01、B-02、B-03，均 `open`），注意事项 7 项（N-01 至 N-07）。
- 对上一轮预期的核对：「独立评审对四个评审条件给出结论」命中（账本「评审结论 · d0」逐条给出）；「预计 1 次评审调用」命中。
- 对上一轮偏离的核对：主 agent 以立项前的探针与基线 CI 充当契约的切片运行、单位成本记为假设。评审条件与设计文档要求属按原文执行的内容，该偏离不满足原文，按未完成处理（B-01）。
- 本轮预期（供下一次评审核对）：(1) 修订后的设计中三份契约各有实测单位成本与「资格化方式」字段；(2) 设计写明按键 upsert 命中已有行时时钟默认值与 RSM 初值不作用于该行，并有存储层冲突分支上的实验输出，或把并发首插竞争列为 M-02 的验收对象与风险；(3) 每个里程碑的验收命令含快照比对。预计投入：主 agent 一轮修订加一次评审调用。
- 偏离：无。
- 证据：账本 `axiom-honoured-declarations-review.md`；评审实验 `evidence/d0/review/zz_review_u_test.mbt`、`evidence/d0/review/review-u.log`；探针重跑摘要 `evidence/d0/review/probe-rerun-summary.txt`。实验在评审会话的临时克隆中执行（`6f3c484`，native + SQLite），未在任务 worktree 的 `src/` 下放置任何文件，未连接 PostgreSQL。
- 用量：无（由执行环境在本会话结束时报告）。活动墙钟：约 20 分钟。
- 下一步：主 agent 进入「再设计」，先 `snapshot design-d1`，对 B-01、B-02、B-03 逐项修或驳。

## 模型放置变更 · 主 agent（2026-12-20）

- 决定：负责人指定各角色按难度用 Opus 5.5 medium 或 high，只有特别复杂的任务用 Fable 5.2 high。改前：四个角色均继承主会话（Fable 5.2）。改后：独立评审、验收者 Opus 5.5 high；工作者 Opus 5.5 high（M-03 第 2 步 medium；M-02 第 1 步 Fable 5.2 high）。任务文件「模型放置」表已更新。
- 首次立项的评审（d0）在该指定到达前已以 Fable 5.2 启动，未中途更换。用量：289028 token，67 次工具调用，墙钟约 17 分钟。

## 再设计 d1 · 主 agent

- 模型与强度：主 agent Claude Fable 5.2，会话默认；立项实验子 agent Claude Opus 5.5 high。
- 结论：B-01、B-02、B-03 均以「修」处置并在账本记 closed；设计第 3–7 节修订，风险 6 条增至 9 条，M-02 由 2 步拆为 3 步，`C` 由 9 改为 10。
- 对上一轮预期的核对：「独立评审对四个评审条件给出结论，1 次调用」命中（结论：需要修订；账本 d0）。
- 实验：委托实验子 agent 在临时克隆执行，只写 `evidence/d1/`，未改产品代码、未提交；结果由主 agent 写入设计。5 个红测试 × 3 组合共 15 次 `escape-proof.sh` 全部 `red [test-failure]`；判定器正反对照 2 次符合预期；完整 CI 149 秒全绿；快照与基线逐字节相同，负对照可检出。
- 注意事项的处置：N-01、N-02、N-03、N-05、N-06 涉及的内容在修订 B-01、B-02 所在段落时一并写准（人口的读取点、人口之外的两类建行、「补初值 Update」的口径、D-07 的适用入口、REQ-08 进入允许变更清单）；N-04 的未执行成员按 B-01 第 (3) 点登记为 R-08；N-07 的步长在重做估算时处理（M-02 拆为 3 步，R-05 的不稳定分支写明处置）。未因注意事项引入新决定。
- 偏离：实验由子 agent 执行而非主 agent 亲自执行。目的（主张由真实路径上的实验确立、可被复核）由原始日志与可重跑的脚本满足（`evidence/d1/logs/`）。
- 本轮预期：(1) 第二轮评审确认 B-01、B-02、B-03 的修订成立；(2) 不出现新的阻塞项使 `d` 达到 2。预计 1 次评审调用，约 20 分钟。
- 证据：`evidence/d1/slice-report.md`，`evidence/d1/red/`，`evidence/d1/logs/`，快照 `evidence/snapshots/design-d1/`。
- 用量：实验子 agent 237775 token，100 次工具调用，墙钟约 15 分钟；主会话不单独报告。
- 下一步：起独立评审（首次立项的评审，d1）。

## 立项 d1 · 独立评审（首次立项的评审）

- 模型与强度：Claude Opus 5.5（按 Task「模型放置」，强度由派发方指定）。
- 结论：需要修订。`design-round` 1/3 → 2/3，`status` 保持 `立项中`。B-01、B-02、B-03 的修订核验成立，维持 closed；新增阻塞 2 项（B-04 R-08 的预定分支缩小核心目标 1 的人口；B-05 快照比对的基线锚点与设计引用的日志因 `*.log` 被忽略而不在干净克隆中），注意事项 2 项（N-08、N-09），范围外 1 项（OOS-01）。
- 对上一轮预期的核对：
  - d0 评审 (1) 三份契约各有实测单位成本与「资格化方式」字段：命中（设计第 5 节；`evidence/d1/slice-report.md`）。
  - d0 评审 (2) 写明按键 upsert 命中已有行时仅插入值不作用，或把并发首插列为 M-02 验收对象与风险：命中（D-04 表、R-07）。
  - d0 评审 (3) 每个里程碑的验收命令含快照比对：命中（文字已写入）；但该命令在干净克隆中对未改动的树退出 1，见 B-05。
  - 主 agent d1 (1) 第二轮评审确认 B-01、B-02、B-03 修订成立：命中。
  - 主 agent d1 (2) 不出现新的阻塞项使 `d` 达到 2：未命中（B-04、B-05）。
- 本轮预期（供下一次评审核对）：(1) R-08 的各结果分支不再把 `is_event_based` 目标移出核心目标 1 与 D-01 的覆盖；(2) 在本分支干净克隆中按设计写明的快照比对命令对未改动的树退出 0、改 1 字节退出 1，且设计引用为证据的日志在干净克隆中可读或写明获取方式。预计投入：主 agent 一轮小修订加一次评审调用。
- 偏离：无。
- 证据：账本 `axiom-honoured-declarations-review.md`（B-04、B-05、N-08、N-09、OOS-01 与「评审结论 · d1」）；`evidence/d1/review/review-d1-summary.txt`、`evidence/d1/review/ci-d80e696.txt`。复跑在评审会话的临时克隆中执行（`d80e696`），结束后已删除；未在任务 worktree 的 `src/` 下放置文件；PostgreSQL 只经 `escape-proof.sh` 与 `scripts/ci.sh` 的既有夹具连接隔离容器。
- 用量：无（由执行环境在本会话结束时报告）。活动墙钟：约 25 分钟（其中完整 CI 146 秒，3 次 escape-proof 约 35 秒）。
- 下一步：主 agent 进入「再设计」，先 `snapshot design-d2`，对 B-04、B-05 逐项修或驳。

## 再设计 d2 · 主 agent

- 模型与强度：主 agent Claude Fable 5.2，会话默认。第二轮评审（d1）由 Claude Opus 5.5 high 执行：218011 token，46 次工具调用，墙钟约 16 分钟。
- 结论：B-04、B-05 均以「修」处置并在账本记 closed。
- 对上一轮预期的核对：(1)「第二轮评审确认 B-01、B-02、B-03 的修订成立」命中（账本 d1 结论）；(2)「不出现新的阻塞项使 d 达到 2」未命中（B-04、B-05）。
- B-04：R-08 的分支改为不缩小覆盖——异步变体与同步成员同在核心目标 1 之内，执行时刻行为不一致即缺陷；此后的异步返回属回调的新写入；若声明实质无法兑现则提请复评并交负责人。同一根因的同类位置：R-01 的分支原先同样预先决定了编译期拒绝，一并改为「证据 + 提请复评」。其余风险的分支（R-02 至 R-07、R-09）逐条核对，没有缩小覆盖或代负责人决定的内容。
- B-05：任务目录下 21 个被 `.gitignore` 忽略的 `.log` 证据以 `git add -f` 入库；设计写明此后文本证据用 `.txt`。在 `3186307` 的干净克隆中按设计所写的相对路径运行快照比对：退出 0；空日志负对照退出 1（`evidence/d2/snapcmp-clean-clone.txt`）。同一根因的同类位置：契约 3 的 `gh pr view` 在取自本地 worktree 的克隆中没有 GitHub 远端，改为显式 `--repo` 与分支名，并写明最后一圈的克隆取自推送后的 `origin` 分支。
- 注意事项的处置：N-08 指出契约 2 的一个成员不可能存在（内联外键关系没有属性列），属于契约中的事实错误，已改为归入「目标不可能挂 RSM」；N-09 的表格断行与风险编号顺序已整理。未引入新决定。OOS-01 留在账本，属 Task 划定的范围外。
- 本轮预期：(1) 第三轮评审确认 B-04、B-05 的修订成立；(2) 结论为通过，`status` 进入 `实现中`。预计 1 次评审调用，约 20 分钟。
- 证据：`evidence/d2/snapcmp-clean-clone.txt`，快照 `evidence/snapshots/design-d2/`。
- 用量：主会话不单独报告。
- 下一步：起独立评审（首次立项的评审，d2）。

## 立项 d2 · 独立评审（首次立项的评审）

- 模型与强度：Claude Opus 5.5（按 Task「模型放置」，强度由派发方指定）。
- 结论：通过。`design-round` 保持 2/3，`status` 立项中 → 实现中，`next-step` 为 M-01 第 1 步。B-04、B-05 修订核验成立，维持 closed；新增注意事项 1 项（N-10：R-08 的擦除部分在第 1 步是空真，应随第 2 步确认），无新阻塞项。
- 对上一轮预期的核对：
  - d1 评审 (1) R-08 的各结果分支不再把 `is_event_based` 目标移出覆盖：命中（`diff design-d2`；设计全文检索「拒绝」「排除」只见状态派生视图）。
  - d1 评审 (2) 干净克隆中快照比对对未改动的树退出 0、改 1 字节退出 1，引用证据可读：命中（`evidence/d2/review/review-d2-summary.txt`；作者只做了空日志负对照，1 字节对照由本轮补做）。
  - 主 agent d2 (1) 第三轮评审确认 B-04、B-05 修订成立：命中。
  - 主 agent d2 (2) 结论为通过，`status` 进入 `实现中`：命中。
- 本轮预期（供第 1 圈验收者核对）：见验收记录「下一步要达成的结果」的 (a)–(c)。预计投入：工作者约 45 分钟，验收约 25 分钟。
- 偏离：无。未重跑 escape-proof 与完整 CI：产品代码自 `7a476fd` 未变（任务目录外 diff 为空），d1 评审在干净克隆中的复跑结论仍适用。
- 证据：账本 `axiom-honoured-declarations-review.md`（N-10 与「评审结论 · d2」）；`evidence/d2/review/review-d2-summary.txt`；验收记录 `axiom-honoured-declarations-acceptance.md`（新建）。干净克隆位于评审会话临时目录，结束后已删除；未连接 PostgreSQL，未在 `src/` 下放置文件，未提交。
- 用量：无（由执行环境在本会话结束时报告）。活动墙钟：约 15 分钟。
- 下一步：主 agent 按「派发一步」起 M-01 第 1 步的工作者。

## 派发 · 主 agent（M-01 第 1 步）

- 第三轮评审（d2）由 Claude Opus 5.5 high 执行：163538 token，24 次工具调用，墙钟约 5 分钟。结论：通过。
- 对上一轮预期的核对：(1)「确认 B-04、B-05 的修订成立」命中；(2)「结论为通过」命中。
- 状态头与验收记录「下一步要达成的结果」核对一致。
- 派发：工作者，M-01 第 1 步，Claude Opus 5.5 high。

## M-01 第 1 步 · 工作者

- 模型与强度：Claude Opus 5.5（按 Task「模型放置」，强度由派发方指定）。
- 结论：交付 D-01 的单一判定（`Schema::is_event_folded_entity` / `is_event_folded_relation`）、事件折叠实体上的 retention 生效、状态派生视图上的 retention 被编译期拒绝；Invariant B 按允许变更清单改写；台账一条。里程碑保持 `开放`（擦除在第 2 步）。
- 对上一轮预期的核对（验收记录「下一步要达成的结果」(a)–(c)，供验收者复核）：
  - (a) 修复前 `7ac7a79` 上 `src` 与 `src/core` 的红测试为 `red [test-failure]`，修复后在 `ci.sh` 中通过：工作者侧命中（`evidence/cycle-1/red-*.txt`、`ci-5a0c3be.txt`）。
  - (b) 因状态派生视图上的 retention 声明而失败的既有测试只有 Invariant B，属「断言了跳过行为」一类：工作者侧命中（`r03-census-event-folded-retention.txt`）。
  - (c) 快照比对退出 0：工作者侧命中（`snapcmp-5a0c3be.txt`）。
- 本轮预期：见验收记录的工作者提案；下一步为 M-01 第 2 步。
- 偏离：R-03 的「在事件折叠实体上声明 retention 的既有测试」没有用文本检索，改为在 `Schema::compile` 与 `maintain_entity_retention` 中临时插桩，跑 native 全套后还原。目的（列全受影响的既有测试）由执行普查满足，比检索更完整；插桩未进入任何提交。
- 证据：`docs/axiom-honoured-declarations/evidence/cycle-1/`。
- 用量：无（由执行环境在本会话结束时报告）。活动墙钟：按提交时间约 35 分钟（含两次完整 CI，各约 140 秒）。
- 下一步：验收者核验第 1 圈。

## 派发 · 主 agent（第 1 圈验收）

- 工作者（M-01 第 1 步，Claude Opus 5.5 high）结束：347279 token，131 次工具调用，墙钟约 30 分钟。检查点提交 `3167c06`、`5a0c3be`、`61c99f0`、`ec7d262`，工作树干净；验收记录末尾有「工作者提案」。本步无提问。
- 派发：验收者，第 1 圈，Claude Opus 5.5 high。

## 第 1 圈 · 验收者（M-01 第 1 步）

- 模型与强度：Claude Opus 5.5（按 Task「模型放置」，强度由派发方指定）。
- 结论：**接受**。M-01 保持 `开放`。R-01、R-03 退休，`risks` 0/9 → 2/9；`progress` open-reqs 11 → 10（REQ-04 成立；REQ-01 的擦除读取点、REQ-09、REQ-10 仍开放）；`cycle` 0/10 → 1/10；`next-step` 指向 M-01 第 2 步。
- 对上一轮预期的核对（验收记录「下一步要达成的结果」(a)–(c)）：
  - (a) 命中：验收者在干净克隆上独立重跑，`src`（native、js）与 `src/core`（native、js、wasm-gc）的红测试均为 `red [test-failure]`，失败落在目标断言上；修复后 `ci.sh` 全绿（`evidence/cycle-1/acceptance/red-*.txt`、`ci-1d73f2b.txt`）。
  - (b) 命中：验收者独立插桩普查，状态派生视图上 retention 被拒恰 5 次，其中既有测试只有 Invariant B，属「断言了跳过行为」一类；带种子的生成器经结构核对，不可能产生这类声明（`census-native-summary.txt`、`acceptor-probes.txt` §1）。
  - (c) 命中：快照比对退出 0（`snapcmp-1d73f2b.txt`）。
  - 投入：工作者实测约 30 分钟，预计 45 分钟；验收实测约 45 分钟，预计 25 分钟，超出部分是独立普查与三项补充探针。
- 本轮预期：见验收记录「下一步要达成的结果」(a)–(c)。预计投入：工作者约 60 分钟，验收约 40 分钟。
- 偏离：
  - `src/runtime` 中 Invariant B 的红证明，验收者是把 `event_folded_classification_test.mbt` 临时移出包目录后重跑的；该文件引用新符号，留在包内会使整包在修复前编译失败。目的「红测试在修复前断言失败」仍由实际运行满足。
  - 判定器本身未改，下一步要求红证明能在最终树上原样重跑。
- 证据：`docs/axiom-honoured-declarations/evidence/cycle-1/acceptance/`。干净克隆位于验收会话临时目录，结束后删除。插桩与探针均为临时改动，已还原，未进入任何提交。PostgreSQL 只经 `ci.sh` 与 `escape-proof.sh` 的既有夹具连接隔离容器 `55439`。
- 用量：无（由执行环境在本会话结束时报告）。活动墙钟：约 45 分钟（其中完整 CI 147 秒，7 次 escape-proof，1 次 native 全套插桩普查）。
- 下一步：主 agent 起 M-01 第 2 步的工作者。

缺陷 | 规则出处 | 机制·模块 | 漏掉的条件 | 卡号及结论 | 证据或修复提交
---|---|---|---|---|---
事件折叠实体上的 `Entity.retention` 静默失效；状态派生视图上的同一声明编译通过 | Task 核心目标 1、REQ-04；设计 D-01、D-03 | `compile-validation` · core（症状在 runtime） | 派生分类不看绑定规格，「事件折叠」与「状态派生视图」混为一类 | 台账 `2026-12-20-event-folded-entity-retention.md`，closed，验收者复核成立 | `3167c06`、`5a0c3be`；`evidence/cycle-1/acceptance/`

## 派发 · 主 agent（M-01 第 2 步）

- 第 1 圈验收者（Claude Opus 5.5 high）结束：242661 token，80 次工具调用，墙钟约 16 分钟。结论：接受；M-01 保持开放。
- 实测替换设计第 7 节的假设：第 1 步工作者约 30 分钟（假设 30–60），验收约 16 分钟（假设 20–30）。
- 状态头与验收记录「下一步要达成的结果」核对一致（M-01 第 2 步）。
- 派发：新工作者，M-01 第 2 步，Claude Opus 5.5 high。

## M-01 第 2 步 · 工作者

- 模型与强度：Claude Opus 5.5（按 Task「模型放置」，强度由派发方指定）。
- 结论：工作者侧契约 1 全部命令通过且自查完成，M-01 标 `待审`，由验收者判定。
  - 擦除修复 `97ebe47`；REQ-03 复现并修复 `03b0194`；B 类归类 #6 改读单一判定 `bce9a18`；补测 `2253038`。
  - 两条台账：`2026-12-20-event-folded-pii-erasure.md`、`2026-12-20-dedicated-event-entity-erasure.md`。
- 对上一轮预期的核对（工作者侧，最终由第 2 圈验收者判定）：
  - (a) 擦除红测试在 `f771a49` 上为 `red [test-failure]`，10/10 失败在逐项比较断言上，事实对照先通过；修复后 `ci.sh` 通过（`red-erase-*.txt`、`ci-2253038.txt`）。工作者侧命中。
  - (b) B 类人口 26 处逐点归类，取决于可重建性的 4 处全部读取 `is_event_folded_*`（`b-classification.txt`）。工作者侧命中。
  - (c) REQ-03 已复现并修复，执行输出见 `red-dedicated-event-entity-*.txt`。工作者侧命中。
- 本轮预期：见验收记录的工作者提案；下一步为第 2 圈验收（M-01 `待审`）。
- 偏离：
  - 擦除测试没有每个模式单独断言，而是把一个成员在两种模式下、实体与关系的全部观察拼成一次比较。目的是让修复前的红输出一次显示所有不一致的项。「红测试在修复前断言失败」的目的仍然满足，且覆盖面更完整。
  - REQ-10 的受影响测试没有用文本检索，而是在新分支临时插桩、跑 native 全套，与第 1 步做法相同。插桩未进入任何提交。
- 证据：`docs/axiom-honoured-declarations/evidence/cycle-2/`。
- 用量：无（由执行环境在本会话结束时报告）。活动墙钟：约 40 分钟，含两次完整 CI（约 200 秒与 130 秒）及 13 次 escape-proof。
- 下一步：验收者核验第 2 圈。

## 派发 · 主 agent（第 2 圈验收）

- 工作者（M-01 第 2 步，Claude Opus 5.5 high）结束：320923 token，95 次工具调用，墙钟约 28 分钟。检查点提交 `97ebe47`、`03b0194`、`bce9a18`、`2253038`、`1246e92`，工作树干净；验收记录末尾有「工作者提案」。本步无提问。
- 派发：验收者，第 2 圈，Claude Opus 5.5 high。

## 第 2 圈 · 验收者（M-01 第 2 步）

- 模型与强度：Claude Opus 5.5（按 Task「模型放置」，强度由派发方指定）。
- 结论：**不接受**。M-01 由 `待审` 恢复为 `开放`；阻塞缺陷 C2-1（专用事件实体自身声明 `@pii` 时，主体的事件行处理与 `_InteractionEvent_` 不同）。本步首次不接受，不提请复评。R-08 退休，`risks` 2/9 → 3/9；R-02 不退休（REQ-03 已复现，修复不完整）。`progress` open-reqs 10 → 8（REQ-01、REQ-02 成立）。`cycle` 1/10 → 2/10。`next-step` 指向 M-01 第 2 步返工。
- 对上一轮预期的核对：(a) 命中（`evidence/cycle-2/acceptance/red-erase-*.txt`，10/10 失败在 `:697`；`ci-e5fdf95.txt`）；(b) 命中（`b-classification-acceptor.txt`，35 处，未知 0）；(c) 未命中（`acceptor-probes.txt` P2、P3）。投入：工作者实测约 28 分钟（预计 60）；验收约 35 分钟（预计 40）。用时低于预计而 (c) 未命中，不算投入预计准确。
- 本轮预期：见验收记录「下一步要达成的结果」(a)–(c)。预计投入：工作者约 30 分钟，验收约 25 分钟。
- 偏离：C2-1 的复现用临时探针测试（放在第二个临时克隆的 `src/` 下，未入库），源码与输出存为 `.txt`。目的「以具体输入发现确定性行为漏检并留下可复现证据」由此满足；红测试由返工的工作者按 REQ-09 编写。
- 证据：`docs/axiom-honoured-declarations/evidence/cycle-2/acceptance/`。两个临时克隆已删除。PostgreSQL 只经 `ci.sh` 与 `escape-proof.sh` 的既有夹具连接隔离容器 `55439`。
- 用量：无（由执行环境在本会话结束时报告）。活动墙钟：约 35 分钟（完整 CI 149 秒，6 次 escape-proof，3 次探针运行）。
- 下一步：主 agent 续用 M-01 第 2 步的工作者返工 C2-1。

缺陷 | 规则出处 | 机制·模块 | 漏掉的条件 | 卡号及结论 | 证据或修复提交
---|---|---|---|---|---
专用事件实体自身声明 `@pii` 时，`Pseudonymize` 留下主体行（payload 原样）、尾部擦除删掉在途行 | Task REQ-03；`erase_subject_in_tx` 文档注释（保留在途事件行） | 多副本漂移（`admission-policy`）· runtime | 同一实体的行由 Phase B（事实路径）与 Phase D.1（事件行路径）各自处理，未约定归属；测试缺「自身 `@pii`」×「payload 不含主体 id」×「尾部擦除」维度 | C2-1，开放，阻塞 | `evidence/cycle-2/acceptance/acceptor-probes.txt`；基线 `f771a49` 同样复现

## 派发 · 主 agent（M-01 第 2 步返工）

- 第 2 圈验收者（Claude Opus 5.5 high）结束：235566 token，56 次工具调用，墙钟约 13 分钟。结论：不接受（C2-1，REQ-03）。本步第一次不接受，不提请复评。
- 派发：续用第 2 步的同一工作者（Claude Opus 5.5 high，第 1 次续用），只修 C2-1；已锁定通过的部分不改。

## M-01 第 2 步返工（第 1 次续用）· 工作者

- 模型与强度：Claude Opus 5.5，同一工作者续用。
- 结论：C2-1 已修复（`84a132a`），工作者侧契约 1 全部命令通过，M-01 标 `待审`，由第 3 圈验收者判定。
- 对上一轮预期的核对（验收记录 (a)–(c)，工作者侧）：
  - (a) 命中：C2-1 测试在 `e5fdf95` 上为 `red [test-failure]`，8/8 失败；其中独立 Pseudonymize 落在留存行断言，两种尾部擦除落在在途行断言；修复后 `ci.sh` 通过（`evidence/cycle-3/red-dee-pii-*.txt`、`ci-84a132a.txt`）。
  - (b) 命中：重跑验收者探针，P2 含在途 `Forget` 行，P3 不含 u1 的行，`interaction_events_erased=2`（`acceptor-probe-rerun.txt`）。
  - (c) 工作者侧命中：锁定测试未改且通过。M-01 是否 `已完成` 由验收者判定。
- 本轮预期：见验收记录的工作者提案。
- 偏离：
  - 修复方式是把事件行的解析提前到 Phase A.0，并让事件行路径独占这些行，没有在 Phase B 之后再补救。目的「按擦除开始时的行值判定、与 `_InteractionEvent_` 相同处理」由此直接满足。
  - 在途行规则沿用 `_InteractionEvent_` 的处理，不需交主 agent 裁定。
- 证据：`docs/axiom-honoured-declarations/evidence/cycle-3/`。
- 用量：无（由执行环境报告）。活动墙钟：约 15 分钟。
- 下一步：验收者核验第 3 圈。

## 派发 · 主 agent（第 3 圈验收）

- 工作者（M-01 第 2 步返工，Claude Opus 5.5 high，第 1 次续用）结束：累计 356798 token（含第 2 步首轮），本次 16 次工具调用，墙钟约 6 分钟。检查点提交 `84a132a`、`26fb7d4`，工作树干净；「工作者提案」已更新。无提问。
- 派发：验收者，第 3 圈，Claude Opus 5.5 high。

## 第 3 圈 · 验收者（M-01 第 2 步返工）

- 模型与强度：Claude Opus 5.5（按 Task「模型放置」，强度由派发方指定）。
- 结论：**提请复评**。M-01 由 `待审` 恢复为 `开放`。C2-1 闭合；`84a132a` 引入阻塞回归 C3-1：专用事件实体在自身列上声明 `@pii` `ExternalBlobRef` 时，擦除删掉主体事件行但 blob 留在 blob 存储中（`7a476fd`、`e5fdf95` 上 blob 被删除）。同一步连续第二次验收不接受，按「何时复评」①提请复评；与 C2-1 同因复发（同一行两套擦除实现、副作用集不同）。`risks` 仍 3/9（R-02 不退休）；`progress` open-reqs 8 → 8（REQ-03 未成立）；`cycle` 2/10 → 3/10。
- 对上一轮预期的核对：(a) 命中（`evidence/cycle-3/acceptance/red-dee-pii-{native,js}.txt`，8/8，`:329`、`:356`）；(b) 命中（`acceptor-probes-p1-p4.txt`）；(c) 部分命中：锁定测试不变且通过，「M-01 判 `已完成`」未命中（C3-1）。投入：工作者实测约 15 分钟（预计 30）；验收约 40 分钟（预计 25，超出部分为三棵树上的 blob 探针）。用时低于预计而主要预期未命中，不算投入预计准确。
- 本轮预期：见验收记录「下一步要达成的结果」(a)–(c)，供复评采纳或修正。预计投入：独立评审约 20 分钟，工作者约 40 分钟，验收约 30 分钟。
- 偏离：C3-1 的复现用临时探针测试（放在临时克隆与其 `e5fdf95`、`7a476fd` 临时 worktree 的 `src/` 下，未入库），源码与输出存为 `.txt`。目的「以具体输入发现确定性行为漏检并留下可复现证据」由此满足；红测试由返工的工作者按 REQ-09 编写。进度量沿用全任务单一量 `open-reqs`，以 `append` 记录，未 `redefine`（M-01 未完成，口径不变）。
- 证据：`docs/axiom-honoured-declarations/evidence/cycle-3/acceptance/`。临时克隆与 worktree 已删除。PostgreSQL 只经 `ci.sh` 与 `escape-proof.sh` 的既有夹具连接隔离容器 `55439`。
- 用量：无（由执行环境在本会话结束时报告）。活动墙钟：约 40 分钟（完整 CI 一次，2 次 escape-proof，探针在三棵树上运行）。
- 下一步：主 agent 起运行期独立评审（复评）；恢复点 M-01 开放、第 2 步返工。

缺陷 | 规则出处 | 机制·模块 | 漏掉的条件 | 卡号及结论 | 证据或修复提交
---|---|---|---|---|---
专用事件实体自身声明 `@pii` 时 `Pseudonymize` 留存主体行、尾部擦除删掉在途行 | Task REQ-03 | 多副本漂移（`admission-policy`）· runtime | 同一行两条擦除路径未约定归属 | C2-1，闭合 | `84a132a`；`evidence/cycle-3/acceptance/red-dee-pii-*.txt`
专用事件实体自身声明 `@pii` `ExternalBlobRef` 时擦除后遗留主体 blob（回归） | Task 核心目标 1、REQ-02、REQ-03 | 多副本漂移（`admission-policy`）· runtime，与 C2-1 同因复发 | 行归事件行路径后失去事实路径的副作用（blob 删除；hook 快照、`record_reports`、传播为读码）；普查维度只看行最终状态 | C3-1，开放，阻塞，提请复评 | `evidence/cycle-3/acceptance/acceptor-probes-blob.txt`；`84a132a` 引入

## 派发 · 主 agent（运行期复评）

- 第 3 圈验收者（Claude Opus 5.5 high）结束：216898 token，44 次工具调用，墙钟约 13 分钟。结论：提请复评（C3-1，M-01 第 2 步连续第二次不接受）。
- 派发：独立评审，进入方式「运行期复评」，Claude Opus 5.5 high。

## 第 4 圈 · 独立评审（运行期复评，第 3 圈验收者提请）

- 模型与强度：Claude Opus 5.5（按 Task「模型放置」，强度由派发方指定）。
- 结论：**继续**。`cycle` 3/10 → 4/14（`C` 由 10 修正为 14，旧值保留在设计第 7 节）。`status`、`reentries`、里程碑与风险计数不变。`next-step` 为 M-01 第 2 步返工，按设计第 2 节新写入的「REQ-03 的口径」执行。
- 对上一轮预期的核对（第 3 圈验收者）：
  - (a)、(b) 命中；
  - (c) 部分命中，M-01 未判 `已完成`。
  - 本轮复跑验收者 P6，C3-1 在 HEAD 上复现。
  - 验收者只读码的三项（hook 快照、`records`、提交的变更事件），本轮用 P7 在三棵树上执行确认。
- 本轮新事实（P8）：对专用事件实体的数据型计数在擦除后停在旧值。
  - 自身无 `@pii` 的，自 `03b0194` 起如此，第 2 圈锁定的成果受影响；
  - 自身有 `@pii` 的，自 `84a132a` 起如此；
  - `_InteractionEvent_` 在基线上即如此，属范围外 OOS-03。
- 处置：
  - 设计第 2 节写入 REQ-03 的口径：K1–K4 行类别与五列效果表、取舍依据、单一实现的结构性条件，以及差分对照的验证方法；
  - R-02 写明退休条件；
  - M-01、M-02 与 `C` 的估算按实测修正；
  - 账本新增 B-06（closed，已转为完成条件）、N-11、N-12、OOS-02 至 OOS-05；
  - 验收记录「下一步要达成的结果」覆盖写入。
- 供负责人知悉的两项取舍（设计第 2 节「REQ-03 的口径」）：
  - K2 行的 `Delete` 传播，比 REQ-03「与 `_InteractionEvent_` 相同」的字面多出一项义务。依据是 P8 的派生漂移。
  - 未声明 `@pii` 的 `ExternalBlobRef` 列，在本任务新增的删行之后失去引用（P9）。按取舍 3 不作为缺陷，记入 OOS-05。
- 对偏离的核对：第 3 圈返工的工作者自行决定由 D.1 独占事件行，没有提问。这项偏离未满足目的，已按未完成处理（N-11）。
- 本轮预期与投入：见验收记录「下一步要达成的结果」(a)–(c)。预计工作者约 60 分钟（按「模型放置」换为 Fable 5.2 high），验收约 40 分钟。
- 偏离：P8 探针源码中保留了打印编译错误的 `catch`，是定位 `BindingTarget` 用法时加的，不影响输出。
- 证据：
  - `evidence/cycle-4/review/`：`review-probes.txt`、`probe-zz_rvp7_test.txt`、`probe-zz_rvp8_test.txt`、`probe-zz_rvp9_test.txt`；
  - 设计快照 `evidence/snapshots/review-c3/`。
  - 探针在评审会话的临时克隆中运行（HEAD `3647381`，以及临时检出的 `e5fdf95`、`7a476fd`），只用 native 与 SQLite，未连接 PostgreSQL。克隆已删除，未在任务 worktree 的 `src/` 下放置文件。
  - 本轮未提交，由主 agent 提交。
- 用量：无（由执行环境在本会话结束时报告）。活动墙钟：约 45 分钟。
- 下一步：主 agent 按「派发一步」起 M-01 第 2 步返工的工作者，模型 Fable 5.2 high，并在运行记录中记下这次模型变更。

缺陷 | 规则出处 | 机制·模块 | 漏掉的条件 | 卡号及结论 | 证据或修复提交
---|---|---|---|---|---
专用事件实体中主体的事件行在擦除后不传播 `Delete`，其上的数据型派生停在旧值（自身无 `@pii` 时自 `03b0194` 起，有 `@pii` 时自 `84a132a` 起） | Task 核心目标 1、REQ-03；设计第 2 节「REQ-03 的口径」 | 多副本漂移（`admission-policy`）· runtime，与 C2-1、C3-1 同因 | 副作用集合由认领阶段决定；验证只断言行的最终状态 | 账本 B-06，已转为 M-01 第 2 步返工的完成条件 | `evidence/cycle-4/review/review-probes.txt`

## 派发 · 主 agent（M-01 第 2 步第二次返工）

- 运行期复评（Claude Opus 5.5 high）结束：281928 token，64 次工具调用，墙钟约 20 分钟。结论：继续；`C` 修正为 14；REQ-03 的口径写入设计第 2 节。
- 状态头与验收记录「下一步要达成的结果」核对一致（M-01 第 2 步返工）。
- 模型升级：同一步连续两次被验收退回，按「模型放置」的升级规则，本步返工改由新工作者执行，Claude Fable 5.2 high（原工作者为 Opus 5.5 high，不续用）。
- 复评标注交负责人决定的一项（未声明 `@pii` 的 `ExternalBlobRef` 列在删行后不回收 blob）已向负责人报告；在其另有决定之前按复评写入设计的口径执行。


## 第 5 圈 · 工作者（M-01 第 2 步第二次返工）

- 模型与强度：Claude Fable 5.2 high（新工作者）。
- 结论：C3-1 与 B-06 已修复（`3dc7203`）。工作者侧契约 1 全部命令通过、自查完成，M-01 标 `待审`，由第 5 圈验收者判定。
- 对上一轮预期的核对（工作者侧自查，结论由验收者判定）：
  - (a) 新的差分对照测试在 `dc66cee` 上 `red [test-failure]`，16/16，native 与 js 相同；首个失败断言 12 处在 blob 存储（`:485`、`:924`），4 处在派生计数（`:759`）；修复后在 `ci.sh` 中通过（`evidence/cycle-5/red-event-row-effects-{native,js}.txt`、`ci-3dc7203.txt`）。
  - (b) P7、P8 原样重跑的输出与预期逐项一致（`evidence/cycle-5/probes-rerun.txt`）。
  - (c) 由验收者判定。
  - 投入：约 45 分钟，预计 60。
- 本轮预期：不新写；沿用验收记录「下一步要达成的结果」(a)–(c)。
- 偏离：
  - 探针与变异检验在工作者会话的临时克隆中运行，没有把文件放进任务 worktree 的 `src/`；源码与输出存为 `.txt`。
  - 在要求的红证明之外加了 7 个单点变异检验。目的是确认每组断言（blob、传播、计数字段、`records`、在途行、行的去留）各自能拒收对应的错误，因为红证明里每个测试只停在首个失败断言上。
  - 新测试放在新文件、用新的测试名前缀，第 3 圈的过滤器 `dedicated event entity with @pii erase*` 仍只选中原来的 8 个测试。
- 向主 agent 的问题（执行环境不能提问并等待，按「对话边界」的降级方式记录；未等待回答，不影响设计已定义的 K1–K4 人口）：
  - 问题：schema 自己声明默认事件实体 `_InteractionEvent_` 并在其上声明 `@pii` 时，匹配 `@pii` 列的事件行被删除后，`Delete` 是否传播？设计「REQ-03 的口径」的人口只写了专用事件实体，并写明「`_InteractionEvent_` 行的处理不变」、其删除不传播属范围外（OOS-03）；但这类行在基线 `7a476fd` 上经事实路径处理，变更事件是传播的，`84a132a` 之后才不传播（探针 P10）。
  - 当前实现：取基线行为，传播；blob 回收、快照、`records` 与专用事件实体一致。新增测试没有断言传播这一项。
- 证据：`docs/axiom-honoured-declarations/evidence/cycle-5/`。PostgreSQL 只经 `ci.sh` 与 `escape-proof.sh` 的既有夹具连接隔离容器 `55439`。临时克隆已删除。
- 用量：无（由执行环境在本会话结束时报告）。活动墙钟：约 45 分钟。
- 下一步：第 5 圈验收（M-01 `待审`）。

## 回答工作者提问 · 主 agent（M-01 第 2 步第二次返工）

- 工作者（Claude Fable 5.2 high，新起）结束：340186 token，65 次工具调用，墙钟约 30 分钟。检查点提交 `3dc7203`、`14ae646`、`136a714`，工作树干净；「工作者提案」已更新。
- 提问：schema 自己声明默认事件实体 `_InteractionEvent_` 并在其上声明 `@pii` 时，匹配 `@pii` 列的事件行被删除后，`Delete` 是否传播。
- 回答（澄清，不是新决定，不改冻结项）：设计第 2 节「REQ-03 的口径」写的是「`_InteractionEvent_` 行的处理不变」。「不变」的参照是任务基线 `7a476fd`，任务内的中间提交（`84a132a`）不是参照。工作者的探针 P10 显示基线上这类行经事实路径处理、变更事件传播，因此传播是「不变」所要求的行为；该节第 1 条取舍中「`_InteractionEvent_` 行的删除不传播」描述的是无匹配 `@pii` 列的默认事件行，与此不冲突。这一行为在基线上成立、在任务内曾被改变过一次，应有测试固定。
- 处置：把回答交回同一工作者（续用），由它决定并补齐固定该行为的测试，再进入第 5 圈验收。

## 第 5 圈 · 工作者续用（M-01 第 2 步第二次返工，按主 agent 的回答补测试）

- 模型与强度：Claude Fable 5.2 high（同一工作者续用）。
- 结论：按回答补齐。schema 声明的默认事件实体中匹配 `@pii` 列的事件行，其 `Delete` 的传播由 4 个新测试固定（`b0f4ff3`，只在测试文件末尾追加，产品代码未改）。M-01 仍标 `待审`。
- 验证：
  - 红证明：以 `84a132a`（把该行为改为不传播的提交）为参照，native 与 js 都是 `red [test-failure]`，4/4，失败在派生计数断言 `:1057`（`evidence/cycle-5/red-declared-default-propagation-{native,js}.txt`）；
  - 整个过滤器对 `dc66cee` 重跑，20/20 `red [test-failure]`，原 16 个测试的失败行不变（`red-event-row-effects-{native,js}.txt`）；
  - 变异 M8（默认事件实体的事件行一律不传播）：只有新增的传播测试失败（`mutation-qualification.txt`）；
  - `bash scripts/ci.sh` 退出 0，wasm-gc 81/81、native 720/720、js 719/719（`ci-b0f4ff3.txt`）；快照比对退出 0（`snapcmp-b0f4ff3.txt`）。
- 对上一轮预期的核对：(a) 的结论不变，失败数由 16 变为 20；(b) 未受影响（产品代码未改）；(c) 由验收者判定。
- 偏离：无。台账的普查表、red-first 与「工作者提案」已按回答更新。M8 的临时克隆已删除。
- 用量：无（由执行环境在本会话结束时报告）。活动墙钟：约 15 分钟。
- 下一步：第 5 圈验收（M-01 `待审`）。

## 派发 · 主 agent（第 5 圈验收）

- 工作者（M-01 第 2 步第二次返工，Claude Fable 5.2 high，续用 1 次以补齐答复所涉测试）结束：累计 361673 token，本次约 10 次工具调用，墙钟约 6 分钟。检查点提交 `b0f4ff3`、`7897acb`，工作树干净；「工作者提案」已更新。
- 派发：验收者，第 5 圈，Claude Opus 5.5 high。

## 第 5 圈 · 验收者（M-01 第 2 步第二次返工）

- 模型与强度：Claude Opus 5.5（按 Task「模型放置」，强度由派发方指定）。
- 结论：**接受**。M-01 由 `待审` 标为 `已完成`。C3-1 与 B-06 闭合，R-02 退休。
  - 状态头：`milestones` 0/3 → 1/3；`risks` 3/9 → 4/9（R-06、R-09 只完成 M-01 部分，不退休）；`progress` open-reqs 8 → 7；`cycle` 4/14 → 5/14；`current-milestone` M-02。
  - `next-step`：M-02 第 1 步。
- 对上一轮预期的核对（第 4 圈复评写下）：
  - (a) 命中：在 `dc66cee` 上 20/20 `red [test-failure]`，native 与 js 相同，失败在 blob 存储 `:485`、`:924` 与派生计数 `:759`、`:1057`；修复后在 `ci.sh` 中通过。
  - (b) 命中：P7、P8 原样重跑，逐项一致。
  - (c) 命中：M-01 在第 5 圈判 `已完成`。实际 5 圈，与第 4 圈修正后的估算 5 一致。
  - 投入：工作者约 36 分钟（预计 60）；验收约 50 分钟（预计 40），超出部分用在 P11、P12 与基线单文件运行。
- 本轮预期与投入：见验收记录「下一步要达成的结果」(a)–(c)。预计工作者 60–90 分钟（Fable 5.2 high），验收约 40 分钟。
- 裁定（详见验收记录「根因与范围」）：
  - schema 声明的默认事件实体中匹配 `@pii` 列的事件行按 K1 处理。基线在这一格上表现出 C2-1 的症状（`baseline-7a476fd-declared-default.txt`）。
  - 设计口径没有写这一格，已列入「供独立评审参考」。
- 偏离：
  - 基线上的这一格没有用 `escape-proof.sh` 运行。该脚本会同时覆盖其它引用 `is_event_folded_*` 的测试文件，在 `7a476fd` 上是 `red [compile-failure]`。改为在临时 worktree 中只放入新测试文件运行。目的是取得基线行为的执行证据，仍然满足。
  - 进度量沿用设计规定的全任务单一量 `open-reqs`，用 `append`，未 `redefine`。M-02 的量与口径不变，`redefine` 只会插入一个分隔符，没有跨口径比较需要隔开。
- 证据：`docs/axiom-honoured-declarations/evidence/cycle-5/acceptance/`。
  - 内容：CI 日志、快照比对、两组红证明、探针 P7、P8、P11、P12 的输出与 P11、P12 的源码、基线单文件运行、M-02 B2 人口在 `f5f3f53` 上的计数（20 处）。
  - 临时克隆与 worktree 已删除。
  - PostgreSQL 只经 `ci.sh` 与 `escape-proof.sh` 的既有夹具连接隔离容器 `55439`；探针只用 SQLite。
  - 本轮未提交，由主 agent 提交。
- 用量：无（由执行环境在本会话结束时报告）。活动墙钟：约 50 分钟。
- 下一步：主 agent 起 M-02 第 1 步的工作者，按「模型放置」用 Fable 5.2 high。

缺陷 | 规则出处 | 机制·模块 | 漏掉的条件 | 卡号及结论 | 证据或修复提交
---|---|---|---|---|---
专用事件实体与 schema 声明的默认事件实体中，主体事件行被擦除后失去 blob 回收、hook 快照、`records` 与变更事件传播 | Task 核心目标 1、REQ-02、REQ-03；设计第 2 节「REQ-03 的口径」 | 多副本漂移（`admission-policy`）· runtime，C2-1 的第三次同因，本次在结构上消除 | 副作用由认领阶段决定；验证只断言最终状态 | C3-1、B-06，闭合 | `3dc7203`、`b0f4ff3`；`evidence/cycle-5/acceptance/red-event-row-effects-*.txt`

## 派发 · 主 agent（M-02 第 1 步）

- 第 5 圈验收者（Claude Opus 5.5 high）结束：261186 token，52 次工具调用，墙钟约 15 分钟。结论：接受；M-01 完成。
- 状态头与验收记录「下一步要达成的结果」核对一致（M-02 第 1 步）。
- 派发：新工作者，M-02 第 1 步，Claude Fable 5.2 high（「模型放置」对本步的例外）。

## 第 6 圈 · 工作者（M-02 第 1 步）

- 模型与强度：Claude Fable 5.2 high（新工作者）。
- 结论：`src/runtime` 的建行入口已建立（`src/runtime/row_insert.mbt`），`ComputationContext::create_owned_entity` 与 `Controller::dispatch_event_source` 的行插入经由它，RSM 初始状态与初始版本在插入时物化（`d457bc2`、`db8a423`）。M-02 保持 `开放`，由第 6 圈验收者判定本步。
- 对上一轮预期的核对（工作者侧自查，结论由验收者判定）：
  - (a) 新测试在 `7c182b1` 上 `red [test-failure]`，14/14，native 与 js 相同；失败落在 `NotNullViolation`（`:266`、`:462`、`:630`、`:760`）与 `Create` 事件形态（`:269`、`:465`、`:636`）；修复后在 `ci.sh` 中通过（`evidence/cycle-6/red-insert-time-rsm-{sqlite,pg}-{native,js}.txt`、`ci-db8a423.txt`）。
  - (b) B2 检索在新 HEAD 上为 19 处；`protocol.mbt` 的 `create_owned_entity` 与 `controller.mbt` 的 `dispatch_event_source` 建行不再出现，改为调用 `insert_entity_row_in_tx`；快照比对退出 0（`b2-population-db8a423.txt`、`snapcmp-db8a423.txt`）。
  - (c) 由验收者判定。
  - 投入：约 30 分钟，预计 60–90。
- 本轮预期：不新写；沿用验收记录「下一步要达成的结果」(a)–(c)。
- R-04：断言旧事件形态的既有测试为 0 个；修复后未改任何既有测试，全套 native 与 js 通过；插桩普查显示既有测试没有经这两条路径向挂 RSM 的记录建行（`r04-census-insert-time-materialization.txt`）。退休与否由验收者判定。
- 偏离：
  - 入口没有留时钟参数，只在函数体内以注释标出时钟默认值的位置：未使用的参数在 `--deny-warn` 下报错。目的（入口内三步的次序固定）由函数体的次序与文档注释满足；第 3 步需要改入口签名与调用点。
  - 在要求的两条路径之外，为 `create_owned_entity` 的另一组调用方（DataTrack `Transform`）与事件源实体声明自然键的情形各加了测试，并做了两个单点变异。目的是确认每个接入点各自被测试约束。自然键测试只在修复后的树上断言已有行不变；该性质来自存储层冲突分支的既有行为，没有任何一次运行显示这条断言会失败。
  - R-04 的普查除跑全套测试外，另在入口临时插桩后跑了一次 native 全套；插桩未进入任何提交。
  - 立项红测试成员 3 没有入库，临时放入 `src/` 运行后删除（成员 4、5 在本步之后仍为红）。
- 向主 agent 的问题：无。
- 证据：`docs/axiom-honoured-declarations/evidence/cycle-6/`。PostgreSQL 只经 `ci.sh`、`escape-proof.sh` 与 `moon test` 的既有夹具连接隔离容器 `55439`。
- 用量：无（由执行环境在本会话结束时报告）。活动墙钟：约 30 分钟。
- 下一步：第 6 圈验收。

## 派发 · 主 agent（第 6 圈验收）

- 工作者（M-02 第 1 步，Claude Fable 5.2 high）结束：317748 token，74 次工具调用，墙钟约 28 分钟。检查点提交 `d457bc2`、`db8a423`、`2c1ab53`、`498a1ca`、`3d9954c`，工作树干净；验收记录末尾有「工作者提案」。本步无提问。
- 派发：验收者，第 6 圈，Claude Opus 5.5 high。

## 第 6 圈 · 验收者（M-02 第 1 步）

- 模型与强度：Claude Opus 5.5（按 Task「模型放置」，强度由派发方指定）。
- 结论：**接受**。M-02 第 1 步的结果 1–5 成立；R-04 退休（清单为空）。M-02 保持 `开放`。
  - 状态头：`risks` 4/9 → 5/9；`progress` open-reqs 7 → 7（本步没有使任何一条 REQ 整条成立）；`cycle` 5/14 → 6/14。
  - `next-step`：M-02 第 2 步。
- 对上一轮预期的核对（第 5 圈验收者写下）：
  - (a) 命中：在 `7c182b1` 上 native/js × SQLite/PG 四组都是 `red [test-failure]`，各 7/7；失败落在 `NotNullViolation`（`:266`、`:462`、`:630`、`:760`）与 `Create` 事件形态（`:269`、`:465`、`:636`）；修复后在 `ci.sh` 中通过（`evidence/cycle-6/acceptance/red-insert-time-rsm-*.txt`、`ci-97969f5.txt`）。
  - (b) 命中：B2 重算 19 处，两条路径都经入口；快照比对退出 0（`b2-population-97969f5.txt`、`snapcmp-97969f5.txt`）。
  - (c) 命中：首次验收即接受。
  - 投入：工作者约 28 分钟（预计 60–90）；验收约 30 分钟（预计 40）。
- 本轮预期与投入：见验收记录「下一步要达成的结果」(a)–(c)。预计工作者 60–90 分钟（Opus 5.5 high），验收约 40 分钟。
- 对抗性探针：`initial_state_rules` 读取带 `Literal` 默认值且调用方未提供的列，事件源与 EventTrack `Transform` 两条路径在 native 与 js 上都得到 `Create(status=escalated,version=0)`（`acceptor-probe-literal-default.txt`）。
- 偏离：无。
- 证据：`docs/axiom-honoured-declarations/evidence/cycle-6/acceptance/`。临时克隆已删除。PostgreSQL 只经 `ci.sh` 与 `escape-proof.sh` 的既有夹具连接隔离容器 `55439`；探针只用 SQLite。本轮未提交，由主 agent 提交。
- 用量：无（由执行环境在本会话结束时报告）。活动墙钟：约 30 分钟。
- 下一步：主 agent 起 M-02 第 2 步的工作者，按「模型放置」用 Opus 5.5 high。

本圈没有新增、复发或关闭的缺陷，不留缺陷检索行。

## 派发 · 主 agent（M-02 第 2 步）

- 第 6 圈验收者（Claude Opus 5.5 high）结束：179651 token，39 次工具调用，墙钟约 7 分钟。结论：接受；R-04 退休；M-02 保持开放。
- 状态头与验收记录「下一步要达成的结果」核对一致（M-02 第 2 步）。
- 派发：新工作者，M-02 第 2 步，Claude Opus 5.5 high。

## 第 7 圈 · 工作者（M-02 第 2 步）

- 模型与强度：Claude Opus 5.5 high（按「模型放置」）。
- 结论：交验，M-02 保持 `开放`，不标 `待审`。代码提交 `e00e28b`、`0d234a4`（只改测试），其后是文档提交。
- 对上一轮预期的核对（第 6 圈验收者写下，第 7 圈验收者独立判定）：
  - (a) B2 的每个命中都在入口函数内：工作者侧重算 5 处，都在 `row_insert.mbt`（`b2-population-e00e28b.txt`）。
  - (b) 四处都在 `9147d1f` 上 native 与 js 为 `red [test-failure]`，没有 `refuted`；R-07 的冲突分支测试通过（`red-paths-*.txt`、`ci-e00e28b.txt`）。
  - (c) 由验收者判定。
- 偏离：
  - 在 R-07 的存储层测试之外，另加了运行时白盒测试 `src/runtime/row_insert_wbtest.mbt`。
    - 根包的 `KeyedProjection` 测试走不到 upsert 冲突分支，计算对已存在的键走更新路径。所以「入口经仅插入字段传值」只能在白盒层约束。
    - 两个单点变异显示，白盒测试能区分入口的接线错误，根包测试不能（`mutation-insert-only.txt`）。
  - 先只修四处，跑一次 native 全套，再迁移已有物化的 13 处。目的是把行为改变与纯重构的回归分开归因。
  - 关系建行与内联外键的「不能挂 RSM」用一次临时编译探针取得执行输出，探针未入库。
  - 交验前向顾问复核时，发现台账普查表把十多个调用点笼统写成「covered（既有）」，没有逐点证据。补救如下：
    - 用全量变异、插桩和逐点变异把既有测试归到调用点：七处有既有测试，六处没有。
    - 为没有测试的六处补了一个普查覆盖测试（`0d234a4`）。
    - 重跑 CI 与快照比对，同时改正一处测试注释和一处证据说明。
- 向主 agent 的问题：无。
- 证据：`docs/axiom-honoured-declarations/evidence/cycle-7/`。PostgreSQL 只经 `ci.sh`、`escape-proof.sh` 与 `moon test` 的既有夹具连接隔离容器 `55439`。
- 用量：无（由执行环境在本会话结束时报告）。活动墙钟：约 110 分钟。
- 下一步：第 7 圈验收。

## 派发 · 主 agent（第 7 圈验收）

- 工作者（M-02 第 2 步，Claude Opus 5.5 high）结束：136589 token（执行环境报告值），140 次工具调用，墙钟约 48 分钟。检查点提交 `e00e28b`、`0d234a4`、`cac4ebb`、`3a8e0ba`，工作树干净；验收记录末尾有「工作者提案」。本步无提问。
- 派发：验收者，第 7 圈，Claude Opus 5.5 high。

## 第 7 圈 · 验收者（M-02 第 2 步）

- 模型与强度：Claude Opus 5.5（按 Task「模型放置」，强度由派发方指定）。
- 结论：**接受**。M-02 第 2 步的结果 1–6 成立。R-07 退休。REQ-05 整条成立。M-02 保持 `开放`。
  - 状态头：
    - `risks` 5/9 → 6/9；
    - `progress` open-reqs 7 → 6（REQ-05 成立）；
    - `cycle` 6/14 → 7/14。
  - 设计第 4 节 R-07 标为已退休。
  - `next-step`：M-02 第 3 步（`NowMs`）。
- 对上一轮预期的核对（第 6 圈验收者写下）：
  - (a) 命中。B2 重算为 5 处，全部在 `row_insert.mbt` 的入口函数内（`b2-population-5be49f5.txt`）。
  - (b) 命中。
    - 四条路径在 `9147d1f` 上 native 与 js 都是 `red [test-failure]`，各 16/16。
    - 完整运行逐个归因：8 个落在 `NotNullViolation`，8 个落在 `Create(status=NULL,…)` 形态（`red-paths-full-{native,js}.txt`）。
    - R-07 测试通过，冲突分支变异使其失败（`mut-acc-*.txt`）。
  - (c) 命中。首次验收即接受。
  - 投入：
    - 工作者：墙钟约 48 分钟（主 agent 记录），预计 60–90 分钟。
    - 验收：约 35 分钟，预计 40 分钟。
- 本轮预期与投入：见验收记录「下一步要达成的结果」(a)–(c)。预计工作者 60–90 分钟（Opus 5.5 high），验收约 45 分钟。
- 独立核对（工作者未列）：
  - 读 `src/storage` 全部 12 处 `INSERT INTO` 及其所在函数，确认联结表只由 `create_relation_in_tx` 与 `*_with_relations*` 写入，后者在存储层之外无调用。隐式建关系因此只可能是内联外键。
  - 逐个核对 `src/async_computations` 与 `src/migration` 的 11 处直写 INSERT 的目标表。
- 偏离：`escape-proof.sh` 只打印日志末 80 行，16 个失败看不全。为逐个归因，在 `9147d1f` 的临时 worktree 中放入同一测试文件，完整运行同一过滤器。红/绿判定仍取 `escape-proof.sh` 的结论；完整运行只补足归因，目的不变。
- 证据：`docs/axiom-honoured-declarations/evidence/cycle-7/acceptance/`。
  - 临时克隆与临时 worktree 已删除。
  - PostgreSQL 只经 `ci.sh`、`escape-proof.sh` 与 `moon test` 的既有夹具连接隔离容器 `55439`。
  - 本轮未提交，由主 agent 提交。
- 用量：无（由执行环境在本会话结束时报告）。活动墙钟：约 35 分钟。
- 下一步：主 agent 起 M-02 第 3 步的工作者，按「模型放置」用 Opus 5.5 high。

本圈没有新增、复发或关闭的缺陷，不留缺陷检索行。

## 派发 · 主 agent（M-02 第 3 步）

- 第 7 圈验收者（Claude Opus 5.5 high）结束：225630 token，63 次工具调用，墙钟约 9 分钟。结论：接受；R-07 退休；REQ-05 成立；M-02 保持开放。
- 状态头与验收记录「下一步要达成的结果」核对一致（M-02 第 3 步）。
- 派发：新工作者，M-02 第 3 步，Claude Opus 5.5 high。

## 第 8 圈 · 工作者（M-02 第 3 步）

- 模型与强度：Claude Opus 5.5（按 Task「模型放置」，强度由派发方指定）。
- 结论：`NowMs` 在运行时建行入口解析，三个修复提交：
  - `37243a7` 接通全部建行路径；
  - `4dc835f` 让业务事务与存储事务内的所有建行取同一个值；
  - `2d2abad` 让应用异步返回的事务只取一个值。

  M-02 的验收命令全部通过，工作者标 M-02 `待审`，由第 8 圈验收者判定。
- 对上一轮预期的核对（第 7 圈验收者写下，供验收者复核）：
  - (a) 工作者侧命中。新测试 36 个在 `938290b` 上 native 与 js 都是 `red [test-failure]`，逐个落在列值断言或 `NotNullViolation` 上；修复后在 `ci.sh` 中通过。
  - (b) 工作者侧命中。契约 2 A 类的每条路径加交互事件行都有 sqlite 与 pg 测试；按键 upsert 命中已有键时时钟列不变，由白盒测试断言。
  - (c) 由验收者判定。
- 本轮预期与投入：见验收记录工作者提案；下一步为第 8 圈验收（M-02 `待审`）。
- 偏离：
  - 第一版提交后自查发现，业务事务内由计算、提交时第 1 阶段波次和提交时审计写入的行仍取事务中途的读数，与 REQ-06「同一事务内多次取值相同」不符。先写判别测试，它在 `37243a7` 上红；再以 `4dc835f` 修复。修复只加私有的插入时钟，计算与审计读到的时间不变。
  - 随后按发起方普查全部时钟读取，又发现应用异步返回的事务读两次时钟。同样先写测试，它在 `4dc835f` 上红；再以 `2d2abad` 修复。修复给 `Controller::propagate_mutations_in_tx` 加了一个可选参数，`.mbti` 一行差异；该路径传播中的计算读到的 `now_ms` 随之改为上下文的读数。
  - 交验前做了 13 处单点变异，代替逐条手工对照（`mutation-nowms.txt`、`mutation-nowms-tx-clock.txt`、`mutation-nowms-async-return.txt`）。
  - 测试的行渲染用按码元的字典序排序：`String` 自身的排序先比长度，期望串不直观。
  - `4dc835f` 是本地 amend 后的提交（首版未过 `--deny-warn`：`Ref::new` 已弃用），未推送，无他处引用旧 sha。
- 向主 agent 的问题：无。
- 证据：`docs/axiom-honoured-declarations/evidence/cycle-8/`。PostgreSQL 只经 `ci.sh`、`escape-proof.sh` 与 `moon test` 的既有夹具连接隔离容器 `55439`。临时 worktree 已删除。
- 用量：无（由执行环境在本会话结束时报告）。活动墙钟：约 160 分钟。
- 下一步：第 8 圈验收。

## 派发 · 主 agent（第 8 圈验收）

- 第 8 圈工作者（Claude Opus 5.5 high）结束：303196 token，215 次工具调用，执行环境报告墙钟约 62 分钟。
- 核对：工作树干净；检查点提交 `37243a7`、`4dc835f`、`2d2abad` 及证据提交在分支上；验收记录末尾有「工作者提案」；工作者标 M-02 `待审`，无向主 agent 的问题。
- 工作者留给验收者判定的三项（主 agent 不判定）：`propagate_mutations_in_tx` 新增可选参数 `now_ms`（`.mbti` 一行）；异步返回后传播中的计算读到的时钟改为上下文读数；保留期维护与一次触发器排空在首个事务前读一次时钟、各事务共用。
- 派发：新验收者，第 8 圈，Claude Opus 5.5 high。
