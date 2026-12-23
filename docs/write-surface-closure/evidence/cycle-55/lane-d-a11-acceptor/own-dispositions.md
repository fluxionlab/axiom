# 验收者独立裁定 · 第 55 圈 D 路 · M-04 第 (8) 步裁定批 A11

验收者 `claude-opus-5-6`，新起。行取自 `b53ba0dc` 的两份人口文件，代码取自 `b6663a91` 的 `src/`（与 `10a1668f` 相同）。写下并提交本文件之前，没有打开工作者改过的行、各提交的差异、`lane-d-a11/`。看过的是提交标题，以及派发文字里交验的行号。

## 设计点名加闸的八行

规则：设计契约 1 C 类「关闭类的行」——决定以符号名、带接收者的通配或人口编号写出、并给出加闸的，只核对两件事：点名成立，契约 1 B (3) 成立（签名含 `@kernel.Cap`）。

| 行 | 点名的原文 | `b6663a91` 接口文件 | 归类 |
|---|---|---|---|
| SC-010 | D-04「`ComputationContext::new(..., active_owner~)`（人口行 SC-010）……由本条加闸」 | `src/runtime/pkg.generated.mbti:243`，带 `@kernel.Cap` | 本项关闭（处置：加闸） |
| SC-026 | D-11 (i)「`ComputationRegistry::register_handle` 增加能力参数」 | `:305`，带 | 同上 |
| SC-031 | D-11 (i)「`Controller::register_computation`」 | `:444`，带 | 同上 |
| SC-037 | D-04「`Scheduler::new*` 与四个运行方法」 | `:738`，带 | 同上 |
| SC-038 | 同上，通配在同一接收者上展开 | `:739`，带 | 同上 |
| TR-165 | D-04「`Scheduler` 的 `propagate*` 与 `initialize_all*`」；D-11 (iii) 写出全名 | `:735`，带 | 同上 |
| TR-166 | 同上 | `:734`，带 | 同上 |
| TR-168 | 同上 | `:740`，带 | 同上 |

SC-010 的「到达」一栏另含私有字段 `active_owner` 的声明一处，不是定属主的位置，不影响处置。

同一句 D-04 也点名 TR-167（`propagate_with_async_hooks`，`:741`，带 `@kernel.Cap`）。它在 `b53ba0dc` 上仍是「未归类」，不在 N-233 (6) 与这次交验的名单里，要问是不是漏排。

## SC-006：由声明驱动的框架写，不带前提

- **现在的位置**：`src/async_computations/engine.mbt:1074`–`:1077` 造属主，`:1271`–`:1276` 交给 `Controller::rebuild_context`。原来的写法 `active_owner=Some(entry.def.target)` 已经不在。
- **自己不写**，归类按这个上下文放行的写（与 SC-007 至 SC-017 同一写法）。
- **属主由谁定**：id 取 schema 在这个目标上声明的（`DeclaredTables::computation_id`，`:226`；准入之后必有）；目标是条目自己的副本（`register`，`:85`），第一条语句之前按 `source_key` 对照这个控制器的 schema 的异步绑定（`:1073`、`:448`、`:288`）。键相等即同一目标，`Properties` 的列序与重复可以与声明不同。上下文再存一份副本（`src/runtime/protocol.mbt:206`）。应用给的只有控制器、定义的 id、任务的 id。
- **谁用这个上下文**：
  1. 借给定义的 `async_return`（`:1277`），`lent` 与它同一个属主，回调结束即失效；
  2. 内核自己：`apply_return_result_in_tx`（`:1286`）。
  - 取事件的 `take_recorded_events`（`:1295`）不写。传播用的是调度器另造的上下文。
- **放行的写**：
  1. 目标自己：字典项一个值（TR-150）；一列或几列（TR-159 至 TR-161，关系行另有 TR-162）；实体的行（TR-151 至 TR-154）；关系的连接（TR-155 至 TR-157）。
  2. 自己的内部状态：`_RealDictionary_` 里前缀含属主 id 的键（TR-146、TR-148、TR-149；TR-147 带能力，`async_return` 调不到）。序列计数器一种拒绝：异步绑定不是序列。
  3. 自己的计时器：`schedule_timer`（TR-145）交给**控制器登记的每个钩子**。内建的写 `_ScheduledTrigger_`（TR-036）；应用自己的钩子收到事务连接与再借出的同属主的上下文（HX-077，OOS-03）。`rebuild_context` 之前这条路不通，所以依据若写「没有钩子」「计时器不产生写」就错。
- **拒绝的**：别的实体、关系、列、键；分组宿主建行（`GroupHost`，方法还带能力）；围栏（有属主即拒绝，标志也是假）。
- **不归这一行**：任务表的 `status`（TR-013）、传播（TR-124）、提交前的钩子（TR-126）。
- **声明的范围**：编译之后改声明是 OOS-09。`ComputationContext::table_map` 交出可变映射是 N-195 (2) 的已知项，由后面一步关闭，已锁定的 SC-002、TR-013 同样靠它，不单列为前提（N-222 (2)）。

## HX-203：内核跨包管道，处置加闸

- **现在的位置**：接口 `src/runtime/pkg.generated.mbti:438`，定义 `src/runtime/controller.mbt:1602`–`:1617`。原行写的行号与「迁移重算用」已经过时：异步引擎也用它。
- **是成员**：返回 `ComputationContext`，在句柄基础集里；也是给上下文定属主的一处。不能归「非人口成员」。
- **自己不写**：把控制器的存储、钩子与调用方给的事务、时刻、属主交给 `ComputationContext::new`。
- **为什么关闭**：属主由调用方任选，本方法不对照声明，`ComputationOwner` 是 `pub(all)`；经它拿到的上下文能写调用方选的目标。这正是 HX-052（`ComputationContext::new`）的情形。它公开只因为另两个包要调用。
- **没有决定点名它**，所以按 D-04 的判据裁，要写依据。写「内核跨包管道」加处置，或写「本项关闭（处置：加闸）」加依据，我都认：两种写法在已锁定的行里都有（HX-052、TR-163；HX-183、HX-193），处置相同。
- **B (3)**：签名带 `@kernel.Cap`，已成立。
- **非测试调用处四处**：`src/async_computations/engine.mbt:1271`；`src/migration/keyset_batch.mbt:1582`、`:1678`；`src/migration/recompute_executor.mbt:4077`。迁移的模拟不用它，用不带钩子的 `ComputationContext::new`（`:4069`）。
- **不必等对应表一步**（N-221 (2)）：结论是「模块之外调不到」，不靠「表是属主的目标」。

## HX-204（续验）

要求已由上一次的卡片 1 与 N-233 (2) 定下：归「非人口成员」，处置「不适用」，三个条件写明，写明清单由派发执行、写由 TR-131 裁定，去掉「写由本行引起」与「归类按清单引起的写」两句。代码位置我重看过：`src/runtime/controller.mbt:1103`–`:1112` 只推入清单。

## 没有交验而 N-233 (6) 列了的

HX-082、HX-083、HX-087 交出 `Controller` 或 `ManagedRuntime`。D-05 的关闭要求 `Controller` 到达汇点的每个公开方法都已归类。`b53ba0dc` 上 HX-197（`Controller::build_source_map`）还是「未归类」，所以留下是对的；要写明等哪几行。
