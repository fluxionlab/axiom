# 运行记录：关闭交互之外的不透明写面（写入模型内核改造第 1 项）

任务文件 `docs/write-surface-closure/write-surface-closure-task.md`；生成印记 `generated-by: orchestrated-task | template-sha256: 1e225a5e0ab8 | generated-at: 2026-12-20`；runner `prompt/skill/cycle.mjs`。

## 立项 d0 · 主 agent · 2026-12-20

- **模型与强度**：Claude Fable 5.2，会话默认。
- **结论**：设计七部分写出，状态头初始化为 `立项中`、`design-round: 0/3`、`cycle: 0/38`，交独立评审。
- **对上一轮预期的核对**：无上一轮。
- **执行环境**（任务特定说明第 12 条）：子 agent 以隔离上下文启动并可指定模型与强度；结束后可以向同一子 agent 追加输入续用；子 agent 运行中不能向主 agent 提问并等待回答，按「对话边界」的降级方式执行——工作者把问题写进本文件并结束本步，主 agent 把回答写进 `next-step` 后重新起工作者。执行环境是否报告子 agent 的 token 用量与墙钟，以首次派发的返回为准，届时记入。
- **向负责人交回的五项**（按固定约束 5；负责人的结论已写回任务文件「价值判断」的四条立项期补充结论与 P-3 的补充结论）：
  1. 审计回调的同事务写：现有声明不能完整替代（设计 F-12）。负责人定：仍关闭，回调保留为只读观察者，「每事务一行汇总」的缺口另立任务。
  2. 应用自带 driver 上的原始 SQL：`DatabaseDriver` 是开放 trait，关不了（设计 F-8）。负责人定：归 P-14 第 (ii) 条的残余；`with_transaction` 撤出根门面并加闸。
  3. `ComputationContext` 的写方法：有属主校验的按 P-1 属于由声明驱动，与 P-4 (b) 原结论相抵（设计 F-10）。负责人定：按 P-1 逐个归类，`ComputationContext::new` 加闸。
  4. 存储句柄：设计第一稿（提交 `c3672e0`）按「模块之外拿不到 `ERStorage`」关闭，只关构造函数与 `Controller.storage`。送评审前补做的攻击表明模块之外实现一个 setup 钩子就能从参数拿到句柄并写入（设计 F-7），而那句话是负责人结论的原文，主 agent 不能自己改。负责人定：给 `ERStorage` 的写方法逐个加闸，钩子仍可读与建表。
  5. 经公开字段带出的 `Controller`：`Controller::new` 本身公开，字段私有化不增加保护。负责人定：字段保持公开，关闭的含义是 `Controller` 的公开方法里不再有不透明写。
- **偏离与其目的怎样仍被满足**：
  - 立项期的实验在会话临时目录的草稿克隆与草稿模块上进行，不入库；测试源码、差异与输出复制进 `evidence/d0/`。目的（主张由真实路径上的运行支持、下一个角色能复核）由落盘的源码与日志满足；玩具模块的完整源码在 `evidence/d0/visibility/toy/`，可原样重跑。
  - 契约 3 的 C 类（以被关闭写面为被测对象的测试的逐个裁定）立项期没有试裁，列为 R-06，由 M-05 第 1 步的 4–6 个校准退休。
  - 工作者每步与验收每圈的单位成本取上一个任务（`docs/axiom-honoured-declarations/retro.md` 终止总结）的实测，不是本任务的实测；本任务实测的是完整门禁、探针、B 类判据与模块之外对照的机器时间。核对点写在设计第 7 节。
  - 任务文件把 G2 句柄外露的关闭放在 Claude Fable 5.2 high；因其理由（可见性机制未经验证）已在立项期消除，改为 Claude Opus 5.5 high（设计 D-10）。
  - 设计在送评审前改过一稿，仍计为 `design-round: 0`（没有经过评审）。改动：D-03 由关句柄来源改为写方法加闸；契约 2 的人口由 24 格改为 42 格（第一稿漏了 Task 候选表里的「目标」维度）；契约 3 的 B 类判据由「差异行不含断言关键字」改为「反向还原后与基线逐字节相同」（前者对两种改断言的写法漏检）；里程碑由 6 个改为 7 个，探针步按 4–6、8–12 的步长拆开。
  - `evidence/d0/visibility/` 下的日志最初以 `.log` 结尾，被仓库的 `.gitignore` 忽略而没有入库；已改名为 `.txt` 并重跑。玩具模块目录改成自带 `run.sh` 的形态，从入库目录的副本重跑得到 `toy-run.txt`（15 条全部符合预期）。
- **本轮写下的预期**（供独立评审核对）：
  1. 独立评审按「评审条件」第 3 条核对时，三份契约各能在 `evidence/d0/` 找到一次真实切片的运行输出与计数。
  2. 独立评审把 `evidence/d0/visibility/toy/` 复制到仓库之外执行 `bash run.sh`，得到与 `toy-run.txt` 相同的 15 条结论。
  3. 首轮评审的阻塞问题不超过 3 条。
  预计投入：独立评审一次调用，20–40 分钟。
- **证据位置**：`evidence/d0/baseline/`（基线门禁）、`evidence/d0/visibility/`（玩具模块与真实树上的六次攻击对照）、`evidence/d0/slice-gated-constructor/` 与 `evidence/d0/slice-gated-write-methods/`（两条全树切片的门禁与差异）、`evidence/d0/test-rewrite-rule/`（测试改写判据的正反对照）、`evidence/d0/probe-h1/`（H-1 的六格）、`evidence/d0/c-class-trial/`（第二类测试的试裁）、`evidence/d0/population/`（汇点追踪、句柄来源、试归类、原型包检索）。
- **本轮用量**：无（主 agent 自身的用量执行环境未报告）。
- **活动墙钟**：约 51 分钟（自负责人确认开始立项起，含等待负责人回答五项提问的时间）。
- **下一步**：起独立评审，进入方式「首次立项的评审」，模型 Claude Opus 5.5，强度 high。
