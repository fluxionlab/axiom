# Activity 多步交互工作流、Gateway 编排与工作流生成式模糊测试（Q-05）— 评审账本

> 跨轮追加，不覆盖；由 `prompt/skill/cycle.mjs` 维护条目状态。

## 条目

| id | 轮次 | 类别 | 攻击对象 | 后果或内容 | 状态 | 处置说明 |
|---|---|---|---|---|---|---|
| L-01 | d0 | blocking | M-01 Step 1.1 & 契约:3(G2) | 与项目权威包依赖规则（docs/agent-project-profile.md 第 4 节限定 src/activity 仅依赖 core/driver/storage/runtime，且并行 Q-04 正在修改 src/computations）冲突，且设计与自家门禁直接矛盾：Step 1.1 要求在 src/activity/moon.pkg 添加 computations 测试依赖，而 check_q05_gates.mjs:148 正则无差别拒绝 moon.pkg 中任何 fluxionlab/axiom/computations 声明并报 invalid-pkg-dep-or-ffi，必导致 M-01 验收失败及跨 M-01/M-02(REQ-07) 返工。同类检查范围：统一 src/activity/moon.pkg 依赖策略、REQ-07 派生计数/状态机测试接线与 G2 规则及负向自测。 | open | |
| L-02 | d0 | blocking | 契约:3(Q05-C3-Z4/G7) & check_q05_contracts.mjs | 判定器契约定义缺陷且关键验证不真实，导致 Task 零残余红线漏检：(a) src/driver/pg_common.mbt:100-112,372-374 使用 32-bit FNV-1a hex (fnv1a32_hex) 构造 axiom_test_<wt_hash>_* 隔离库名，而 check_q05_gates.mjs:217-221 误用 sha256 前 8 位（在当前 worktree 为 57ab5e6b）且未对 G7 做负向资格化，任何 suite tag 不含 activity 字样的真实 PG 孤儿库（尤其在验收者临时干净克隆上）均会被 G7 静默放过（同时 G7 未拒绝指向宿主机 5432 端口的 AXIOM_PG_URL）；(b) check_q05_contracts.mjs:331-364 退出码仅检查 15 个带 [Q05-*] 标签单元而未检查 nativeRun.ok / jsRun.ok 与 totalFailed == 0，未打标签测试失败或进程非零退出会被静默放过。同类检查范围：全量核查 reference/ 两个判定器的失败闭环与负向探针。 | open | |
| L-03 | d0 | blocking | M-01 & R-01(D-04, D-05) | 违反评审条件 4 与概念 1/3（第一个里程碑不是竖切片，且属于立项期返工检验义务的关键技术主张未经真实最小验证实验退休）：(a) M-01 横向建完纯内存 Arena 编译、全部非法校验矩阵与全部 Group/Gateway 状态机层，却未打通 ActivityManager -> _Activity_/_InteractionEvent_/activityInteraction -> Controller::dispatch -> atomic_compare_and_set -> 真实持久化落库的端到端竖切路径，将最高架构风险（D-04 零侵占集成、R-03、R-04）整体推迟至 M-02；(b) R-01 关联的 D-04（显式声明 _InteractionEvent_ 与 OneToMany activityInteraction、事务内 MatchExp::And(Eq(interaction_name), IsNull(activity)) 定位事件、CAS + update_fact、after_dispatch 输出与幂等重放）仅凭静态读源码与未覆盖 _Activity_/activityInteraction 的基线 CI 即标记已退休，未在真实 core+storage+runtime 代码路径上运行最小验证实验（而 D-04 自身写明证伪须跨包重新协商接口，属立项期返工检验义务）。 | open | |
| L-04 | d0 | note | D-04 | 实现期细节提示（不阻塞立项）：(1) src/core/schema.mbt:1724 对 Condition.name 校验 assert_valid_identifier（不允许含冒号），ActivityManager 生成的准入 Condition.name 须用合法标识符而非 <activityName>:<interactionName>；(2) Controller::dispatch 在 action_fn 前插入 _InteractionEvent_ 并发出 Create 事件（此时 activity 外键仍为 NULL），action_fn 绑定 activityInteraction 后再发出 Update 事件；且 READ COMMITTED 下若 register_condition 与 register_action 间发生并发提交，建议在调用用户业务动作前重读 _Activity_ 并先完成状态可用性校验。 | note | |

## 评审结论

### [Design d0] 首次立项独立评审 — 结论：`需要修订`

- **评审条件核验**：
  1. **无未反驳阻塞问题**：**未满足** — 新增 3 项阻塞问题（`L-01`、`L-02`、`L-03`）与 1 项非阻塞注意事项（`L-04`）。
  2. **验收契约字段齐全且残余容忍与 Task 一致**：**部分未满足** — 3 份契约结构与残余容忍口径与 Task 一致，但 `check_q05_gates.mjs` (`G2`、`G7`) 与 `check_q05_contracts.mjs` 存在实质性判定器漏洞（`L-01`、`L-02`），需补齐 `fnv1a32_hex` 一致性、`5432` 端口拒绝、`G7` 负向资格化与测试进程非零退出/未标签测试失败拦截。
  3. **真实切片运行、单位成本与估算/硬预算分离**：**满足（前提为修正 `L-02` 后重跑切片）** — 已独立复核 `evidence/d0/*` 与真实 `moon test -v` 输出，8 样本单位成本与 Q-03 实测估算依据合理，硬预算独立列明。
  4. **立项期义务风险已退休且 M-01 为竖切片**：**未满足** — `M-01` 仍为纯内存横向分层而非端到端竖切片，且 `R-01`（`D-04` 零侵占集成）仅凭静态读源码退休、缺乏真实代码路径最小验证实验（`L-03`）。
- **结论**：**`需要修订`**（`design-round` 推进为 `1/3`，`status` 保持 `立项中`）。
- **修订要求**：主 agent 须先 `snapshot design-d0`，逐项回应 `L-01`、`L-02`、`L-03`（修/驳/转换），修正判定器后重跑负向自测与切片基线，并重新派发独立评审。
