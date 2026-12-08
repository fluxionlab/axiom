# 设计评审账本

跨轮追加，不覆盖。类别：blocking（阻塞）、note（注意事项）、out-of-scope（范围外）。状态：open、closed、rebutted、note。

| id | 轮次 | 类别 | 攻击对象 | 后果或内容 | 状态 | 处置说明 |
|---|---|---|---|---|---|---|
| B-01 | d0 | blocking | D-05 & R-02（ScopedSequence 调度触发、allow_manual_value 校验与冻结接口退休） | 核查冻结源码 src/runtime/scheduler.mbt、src/runtime/protocol.mbt、src/runtime/controller.mbt 与 src/core/property.mbt 发现两处同源冲突：(1) D-05 规定 ScopedSequenceHandle 为 EventBased、data_dep_sources()=[]、event_dep_sources()=[]，声称仅由 Scheduler 在 initialize_all 与 Phase A 触发 compute_full(ctx, Some(rid)) 并在目标字段已有非空值时按 spec.allow_manual_value 校验（false 抛 ComputationFailed，true 校验合法数值并保留）。但 src/runtime/scheduler.mbt:823-836（initialize_all）与 937-941（propagate Phase A，EventBased 下 is_view_reentry_recompute==false）均仅在 row.get(property) 为 None 或 Null 时调用 compute_full，遇到非空值直接跳过；且因 event_dep_sources()=[]，Phase B apply_event 亦永不执行，导致该非空校验分支在 Scheduler 真实路径下完全不可达（经 storage.create_in_tx + Scheduler::propagate 写入手工值时 allow_manual_value=false 会静默放行而非拒绝）。(2) src/core/property.mbt:252-254（is_derived 对全部 computation: Some(_) 返回 true）与 src/runtime/protocol.mbt:435-438,517-543（DerivedFieldGuard::check_write）在 Controller::create_fact / ActionWriteContext::create_fact 入口对 ScopedSequence(allow_manual_value=true) 无任何豁免，传入任何手工值均在进入 Scheduler 前即抛出 DerivedFieldWriteForbidden，而 REQ-10 与 Task 价值判断第 4 条严禁本任务修改 src/core/ 与 src/runtime/。(3) R-02 仅凭既有 runtime/storage 测试日志即标为已退休，未核验 ScopedSequence.allow_manual_value 等新增算子在冻结 Scheduler/DerivedFieldGuard 下的真实可达性。后果：关键技术主张（D-05 与 R-02）与冻结源码直接矛盾，导致 REQ-05（承重核心目标 2）与 Q04-C2-Q1 的 allow_manual_value 验收口径在 M-02 无法按设计达成并在独占写边界下引发方案变更与跨里程碑再入返工。同类检查范围：全部 12 种算子在冻结 Scheduler::initialize_all、Scheduler::propagate Phase A/B 与 DerivedFieldGuard 下的写入、触发与空/非空分支可达性；修订须重新给出 ScopedSequence 在 Scheduler::propagate 下可达的校验机制（避免死代码与 Phase A 重复触发），按 Task 价值判断第 4 条界定 Q04-C2-Q1 在独占写边界内的真实可验证路径并对接范围外项 O-01，同时以覆盖全部 12 算子冻结路径的核验证据重新审定 R-02。 | closed | d1: 修：已重构 D-05（Phase A 空值自动发号 + Phase B 经 event_dep_sources=[host_entity] 检查原始创建快照 create_event.record.get(property) 实现真实可达的 allow_manual_value 校验且零重复发号）、对齐 REQ-05/Q04-C2-Q1/M-02 与范围外项 O-01 的独占写边界口径，并完成全部 12 算子冻结路径逐项源码核查更新 R-02（evidence/d1/frozen_12_operators_audit.log）。 |
| O-01 | d0 | out-of-scope | src/runtime/protocol.mbt（DerivedFieldGuard 缺少对 ScopedSequence allow_manual_value=true 的创建期放行） | src/core/property.mbt:252-254 将挂载 ScopedSequence 的属性一概判为 derived，src/runtime/protocol.mbt:435-438,517-543 的 DerivedFieldGuard::from_schema/check_write 未对 allow_manual_value=true 做创建期豁免，导致经 Controller::create_fact / ActionWriteContext::create_fact 传入合法手工序号会被 DerivedFieldWriteForbidden 拦截。因 Q-04 并行 worktree 独占写边界严禁改动 src/runtime/**，按 Task 价值判断第 4 条登记为范围外上游接口缺口，供后续具备 src/runtime/ 写权限的集成阶段（如 Q-08）统一补齐。 | note | |
| N-01 | d0 | note | D-03（Transform DataTrack 派生 Relation 的删除/更新追踪键） | ERStorage::delete_relation_in_tx(tx, rel_name, source_id, target_id, events) 按 (source_id, target_id) 删除关系边而非按 link_id，且 InlineForeignKey 布局无独立连接表行；D-03 对派生 Relation 在 _RealDictionary_ 中除 link_id 外应保存结构化 (link_id, source_id, target_id) 映射以确保增删改对齐与孤儿边清理对两种布局均生效。 | note | |
| N-02 | d0 | note | D-06（Custom 同时声明 data_deps 与 event_deps 时的调度归类） | src/core/computation.mbt:400 定义 Custom 仅在 event_deps 非空且 data_deps 为空时 is_event_based()=true，而 src/runtime/scheduler.mbt:576-599 按 kind() 仅路由单一订阅表；实现 CustomHandle 时对双非空声明需明确归类策略（合并进 data_dep_sources 或显式 fail-fast 报错），避免 event_deps 静默不触发。 | note | |
| B-02 | c4 | blocking | R-02 | 立项设计 §1（第 21 行）与 R-02（第 150 行）声称全仓仅 src/computations/computations_test.mbt:74 存在 Q-01 Unsupported 占位断言，但独立复评亲自复跑 moon test -v --target native src/vertical_spine_e2e_test.mbt（EXIT=2，4/5 pass，第 2728 行失败）并核查 origin/main（7bcc2fc）证实：根包 src/vertical_spine_e2e_test.mbt:2597-2765（Q-01 提交 439ed55）显式断言全部 10 个 Q-04 算子在 @computations.build_computation_handle 以及常规 Order/Summation Schema 在 @computations.builtin_computation_registry + Controller::build_source_map(strict=true) 上返回 RuntimeError::Unsupported。后果：核心目标 1/2 与 REQ-01..07（实现全部 12 算子且 strict=true 零 Unsupported）、核心目标 3 与 REQ-10/REQ-11（全仓 bash scripts/ci.sh 退出码 0 并合入 main）、以及核心目标 3/REQ-10/Task 价值判断第 4-5 条/设计 §7 硬预算（严禁修改根包 src/*.mbt，其它子包文件改动硬上限为 0）三者形成严格逻辑互斥，在不改变用户范围授权或前置更新 origin/main 的情况下无法完成任务，按固定约束 1 与 5 须判停止尝试交负责人裁决。 | closed | 负责人授权按方案 A 恢复：主仓 origin/main 提交 9841612 已将 src/vertical_spine_e2e_test.mbt:2611-2764 解耦为空 ComputationRegistry 严格 Unsupported 校验（保留原契约意图），并合入本分支 axiom-computations-full；全仓按符号普查确认无其它根包/子包 Q-04 Unsupported 占位断言，check_q04_gates.mjs writeBoundary.violations=[] 且全仓 bash scripts/ci.sh 通过。 |
| O-02 | c4 | out-of-scope | src/vertical_spine_e2e_test.mbt:2611-2764（根包 Q-01 遗留占位测试阻碍 Q-04 通过全仓 bash scripts/ci.sh） | 根包 src/vertical_spine_e2e_test.mbt:2611-2764 断言全部 10 个 Q-04 算子及 Summation 严格注册返回 RuntimeError::Unsupported，而 Q-04 独占写边界与硬预算（0）严禁改动根包 src/*.mbt；核实 Q-05 已合入 main（7bcc2fc）且在途并行任务 Q-06（axiom-async-computations）未改动根包 src/，零并行文件冲突。恢复须由负责人二选一：（方案 A 推荐）在 origin/main 先行清理或更新该过时 Q-01 占位断言后再让 Q-04 merge origin/main 恢复；或（方案 B）在 Task 与硬预算中显式授予 Q-04 修改单文件 src/vertical_spine_e2e_test.mbt 的范围豁免（同步更新 check_q04_gates.mjs）。 | note | |
| N-03 | c8 | note | check_q04_gates.mjs（Cycle 8 备忘 EXP-C8-7 未列出构造形态） | Cycle 8 验收者构造的未列出变体 EXP-C8-7（返回元组 (Bool, @storage.MatchExp) 且未匹配 MatchOp:: 而直构 MatchExp::Eq）经全包生产源码检索确认掩盖当前树 0 成员（全部 21 处 MatchExp:: 均为 id/fk 结构查询与 Not(sql_atom)）。依协议「复现与结构性修改」关闭为有界残余，不再在 check_q04_gates.mjs 中追逐开放文本人口的合成 AST 写法，转由前移的聚合差分全量预言机守护语义正确性。 | note | |
| N-04 | c8 | note | src/computations/agg_common.mbt（Cycle 9 复评源码普查发现的 2 处同源状态模型缺维度隐患） | Cycle 9 独立复评核查 agg_common.mbt 发现除 D-C8-01 与 D-C8-02 外尚有 2 处同源状态模型维度缺口：(1) walk_nested_relation_path（agg_common.mbt:558-564）对关系跳后接 JSON 路径（如 customer.meta.tag）取 segs[segs.length()-1] 而非 segs[walked_hops]，导致漏订阅 JSON 顶层列 meta；(2) analyze_agg_filter（agg_common.mbt:621-626）对本地 JSON 点路径（非关系跳）未将 top_level_segment(inner) 纳入 locals，导致 plan_agg_incremental/plan_bool_agg_incremental 在 Update 时将 JSON 列变更误判为 Skip。已一并纳入 M-01 Step 1.2 同类一次处理范围。 | note | |
| N-05 | c8 | note | R-06（上游 origin/main 已合入 Q-06 c9bf008 兼容性核实） | Cycle 9 独立复评核查 git diff 9841612..origin/main 证实 Q-06（src/async_computations/** 及 src/runtime/ 新增 AsyncTaskLifecycleHook 等纯增量导出）已合入 origin/main（c9bf008），对 src/computations/** 与既有 ComputationHandle 协议零破坏性改动；M-03 Step 3.2 合并 origin/main 风险显著降低。 | note | |
| N-06 | c15 | note | src/computations/scoped_sequence.mbt & origin/main f70192e（Cycle 16 复评核查） | Cycle 16 独立复评全量核查全部 12 算子 compute_full 与 __axiom_* 内部状态键，确认仅 ScopedSequenceHandle 引入了跨事务持久化 p:/c: pending 比特（其余 4 类有状态算子均直接落盘终态，无同类跨事务 pending 隐患）；另注意到 ScopedSequenceHandle::from_table_map 在 table_map=None 时 view_base_record=None 与运行期 ctx.storage.table_map.get_view 判定口径略有差异，闭合 D-C15-01 时建议统一对齐。同步核验主 agent Cycle 11 沿用负责人授权方案 A 在主仓提交的 f70192e（经 8771a19 合并）：仅在 src/vertical_spine_e2e_test.mbt 为 2 条模拟 Transform 关系补充 GuardNoopRelationHandle，完整保留 DerivedFieldGuard 全部断言，合规无违例。 | note | |
| N-07 | c15 | note | M-03 Step 3.1（ADV-BT-A 独立参考真值双保险） | Cycle 10 备忘 ADV-BT-A 表明仅依赖与生产代码共享 compute_full 的独立全新库预言机无法检出 compute_full 与 compute_incremental 共用的 3VL 或过滤逻辑缺陷；M-03 Step 3.1 建设 computation_generative_fuzz 时须落实 D-07 双保险要求，对关键数值/布尔/3VL 聚合叠加不共享生产 compute_full 的独立参考真值断言。 | note | |
| N-08 | c17 | note | D-01 & check_q04_gates.mjs（Cycle 18 复评 12 算子 Handle 结构体普查与机检补强） | Cycle 18 独立复评全量普查 src/computations/*.mbt 全部 12 个算子 Handle 结构体，证实除 ScopedSequenceHandle.phase_a_view_allocs 外其余 11 个算子严格遵守 D-01（StateMachineHandle.state_map 仅构造期一次性写入且运行期只读，无其它运行期可变事务缓存字段）；要求闭合 D-C17-01 时按「复现与结构性修改」将 D-01 零 Handle 内存事务状态不变量纳入 check_q04_gates.mjs 面向全部 impl @runtime.ComputationHandle 结构体的机检并用变体核验，同时对 ScopedSequence 视图生命周期引入确定性多作用域+SAVEPOINT+多 propagate()+initialize_all 参考模型扫雷阻断同类复发。另核实 HEAD..origin/main 仍为空（f70192e），check_q04_gates.mjs 10/10 退出码 0。 | note | |
| B-03 | c20 | blocking | D-05 & R-04（ScopedSequence 动态可重入视图协议） | Cycle 14-19 连续 4 圈在 scoped_sequence.mbt 动态视图标记子系统（FilteredEntity/FilteredRelation）上爆发阻塞缺陷（D-C14-03 -> D-C15-01 -> D-C17-01 -> D-C19-01/D-C19-02）。Cycle 20 独立复评亲自核查冻结源码证实三处不可在 src/computations 内靠启发式状态机绕过的结构冲突：(1) 信息论不可判定（定理 1）：src/runtime/scheduler.mbt:868（initialize_all）与 1010（propagate Phase A）调用同一 handle.compute_full(ctx, Some(rid)) 且 Phase A 在 Phase B 事件回放前基于批末 DB 态执行、Handle 无 on_propagate_end 钩子，使非法单批 ADV-C19-P2（Dv(1)->Cv(1)->Uv(1->Null)）与合法同 tx initialize_all 后 [Dv(1),Cv(1),Uv(1->Null),Uv(Null->1)] 产生前 4 次调用（compute_full/Dv/Cv/Uv）逐比特完全一致的观测前缀且非法迹于第 4 步终止，任何确定性 Handle 算法均不可能同时接受合法迹并拒绝非法迹；即便仅保留无 __axiom_seq_pa__ 的单一 __axiom_seq_alloc__ 标记，纯公开 Controller::dispatch 单 Action 内 delete_fact + 同 ID create_fact（Case X1）也会因 Phase A 先于 Phase B Db 运行而抹除新分配标记并在下次合法重入崩溃。(2) 跨进程 tx_id 碰撞（D-C19-01）：src/driver/pg_stub.c:230-232 与 pg_js.mbt:22-27（SqliteDriver 与 PostgresDriver 均共用 next_global_tx_id）仅为进程内非持久自增计数器，任何持久化至 _RealDictionary_ 并以 ctx.tx.tx_id() 隔离的协调记录（如 __axiom_seq_pa__）必然在重启/多副本下与 setup()（tx_id=1）碰撞，导致纯公开 Controller API 崩溃（ADV-C19-P1a 8/8）与安全绕过（ADV-C19-P1b 8/8）。(3) 上游 DerivedFieldGuard 缺口：src/runtime/protocol.mbt:435-485 仅把 MergedEntity/MergedRelation 派生字段传播至具体输入，未把 FilteredEntity/FilteredRelation 派生字段传播至基表，导致即便纯公开 Controller::update_fact 直接改写基表序列列也不受拦截。对照权威参考 interaqt（src/core/ScopedSequence.ts:50-58、src/runtime/computations/ScopedSequence.ts:44-66、src/core/Entity.ts:301-305）与本任务 REQ-05/Q04-C2-Q1：ScopedSequence 本质是实体/关系创建期一次性单调发号算子（条件过滤用 ScopedSequenceSpec.match_exp），而非动态可重入视图成员状态机。后果：若继续沿用当前 D-05 隐式允许动态可重入视图并在 scoped_sequence.mbt 上修补状态机，M-02 无法以有界工作闭合。须由主 agent 进入再设计（design-r1）实质修订 D-05、R-04、M-02 完成条件与估算 C：彻底消除持久化 tx_id 依赖与 ViewPhaseAState 启发式反推，在严守 D-01/REQ-05/REQ-07（零 Unsupported）/REQ-10 与 interaqt 创建期语义前提下以最小验证实验确立 ScopedSequence 对物理实体/关系/具体合并输入与动态可重入视图的清晰无歧义边界，并衔接范围外项 O-03。 | closed | c20: design-r1: 修：修订 D-05、R-04、§6 M-02/M-03 与 §7 建议 C=25，彻底废止 scoped_sequence.mbt 中的 __axiom_seq_pa__、__axiom_seq_alloc__、ViewPhaseAState 与 ctx.tx.tx_id() 持久化隔离层，以单一权威 is_dynamic_reenterable_view_host(tm, host_entity) 在构造期与运行期双入口允许具体物理实体/关系、Merged* 具体输入与纯判别列 Merged* 顶层/嵌套视图，对动态可重入过滤视图统一抛 RuntimeError::ComputationFailed（绝不抛 Unsupported）并指引改挂基实体配合 match_exp；已通过 11 类宿主拓扑最小实验验证（evidence/r1/d05_redesign_taxonomy_experiment.log，native/js 2/2 通过）并衔接 O-01/O-03。；c21: Cycle 21 独立复评亲自核验 diff design-r1 与 table_map/er_storage/relation_writes/filtered_views/protocol/scheduler 源码及最小实验日志，确认 B-03 闭合成立并确认 C=25，裁定继续 |
| O-03 | c20 | out-of-scope | src/runtime/{scheduler.mbt,protocol.mbt} & src/driver/（动态可重入视图 ScopedSequence 所需三项上游运行时契约缺口） | Cycle 20 独立复评在源码核实三项位于 Q-04 独占写边界（禁改 src/runtime、src/driver、src/core）之外的上游契约缺口：(1) src/runtime/scheduler.mbt:868,979-1157 中 initialize_all 与 propagate Phase A 共用同一 compute_full 签名、Phase A 逆序先于 Phase B 在批末 DB 态运行、ComputationHandle 缺失批次起止钩子且缺失 interaqt Scheduler.ts:372-383 创建期顺序 getInitialValue 监听器与 434-510 scope 不可变守卫；(2) src/runtime/protocol.mbt:435-485 的 DerivedFieldGuard::from_schema 未把 FilteredEntity/FilteredRelation 上声明的派生属性传播到基实体/基关系，使基表直接 update_fact 可绕过守卫篡改视图派生列；(3) src/driver/{pg_stub.c:230-232,pg_js.mbt:22-27,sqlite_native.mbt:387,sqlite_js.mbt:485} 的 TransactionConn::tx_id() 为进程内非持久自增计数器，不具备跨重启/多副本全局唯一性。按 Task 价值判断第 4 条与 O-01 一并登记为范围外上游接口缺口，供后续具备 src/runtime 与 src/driver 写权限的集成阶段（如 Q-08）统一补齐。 | note | |
| N-09 | c20 | note | check_q04_gates.mjs（Cycle 19 非阻塞门禁备忘 ADV-GATE-V4） | Cycle 19 验收者构造的未列出变体 ADV-GATE-V4（CountHandle 持子结构体 AdvArrHolder { items: Array[String] } 并深层调用 self.adv_holder.items.push）未被 check_q04_gates.mjs 拦截；Cycle 20 独立评审普查 src/computations/*.mbt 全部 12 个生产 *Handle 结构体确认其掩盖当前树 0 成员（全部 12 个 Handle 仅含不可变配置、ExecutionTrace、ComputationCallbacks 与构造期只读 StateMachineHandle.state_map，且 ADV-GATE-V1..V3 与 5 组工作者变体均已拦截）。依协议「复现与结构性修改」与 N-03 同一原则关闭为有界残余，不再在 check_q04_gates.mjs 中追逐开放文本人口的合成 AST 正则写法。 | note | |

## [Design Round 0] 独立评审结论：`需要修订`

- **四条件逐项核验**：
  1. **无未反驳的阻塞问题**：**未满足**。存在 1 项带冻结源码核实证据的阻塞问题（`B-01`：`D-05` `ScopedSequence` 调度触发与 `allow_manual_value` 校验协议和冻结 `Scheduler`/`DerivedFieldGuard` 直接冲突，且 `R-02` 漏验该冻结路径即标 `已退休`）；另登记 1 项范围外上游接口缺口（`O-01`）与 2 项非阻塞注意事项（`N-01`、`N-02`）。
  2. **核心目标契约与编号要求确立方式齐全**：**满足**。全部 3 份核心目标验收契约字段完整、残余容忍与 Task「价值判断」一致，`REQ-01..REQ-11` 均有清晰的可执行确立方式（注：`Q04-C2-Q1` 的 `allow_manual_value` 可验证路径须随 `B-01` 修订一并明确对齐冻结边界）。
  3. **真实切片运行、单位成本与估算/硬预算分离**：**满足**。独立评审亲自重跑 `check_q04_gates.mjs .`（`exit=0`，`discovered=6`，`passed=8`，`failed=0`，`unknown=0`，单包中位 `7.04 ms`，总耗时 `134.84 ms`，`git:write-boundary` 与 `pg:isolation` 均通过）与 `check_q04_contracts.mjs . --contract all`（`0/18`，`unknownCount=0`，`native 12/12 (46.16 ms)`，`js 12/12 (143.26 ms)`，总耗时 `348.71 ms`），并核实 `Q-03` `retro.md:809,863-868` 实测数据完全吻合；估算 `C = 8` 标注了假设与核对点，硬预算独立列明。
  4. **风险清单消除方式、立项期义务退休与首里程碑竖切**：**部分未满足**。`R-01` 实测证据充分、`R-03..R-06` 消除方式清晰、`M-01` 为真实端到端竖切片；但 `R-02` 属立项期义务，仅运行既有测试即标为 `已退休`，漏检了 `ScopedSequence.allow_manual_value` 在冻结 `Scheduler` 与 `DerivedFieldGuard` 下的冲突（见 `B-01`）。
- **结论**：`需要修订`（`design-round` 已通过 `cycle.mjs` 推进至 `1/3`）。请主 agent 存 `design-d1` 快照后处置 `B-01`（重构 `D-05` 使 `ScopedSequence` 非空手工值校验在 `Scheduler::propagate` 下真实可达且避免 Phase A 重复触发，按 Task 价值判断第 4 条界定 `Q04-C2-Q1` 在独占写边界内的可验证口径并衔接 `O-01`，以及以覆盖全部 12 算子冻结路径的核查证据重新确认 `R-02`），完成后重新提请首次立项独立评审。

## [Design Round 1] 独立评审结论：`通过`

- **上轮 `open` 阻塞项核验（`diff design-d1`）**：
  - `B-01`（`closed` → **核验通过**）：
    1. **冻结 `Scheduler` 拓扑与 Phase A/B 可达性亲自复核**：查阅 `src/runtime/scheduler.mbt:59-74,193-244,360-368,575-601,912-966,1041-1053` 与 `src/storage/er_storage.mbt:721-732`，确认 `ScopedSequenceHandle` 订阅 `event_dep_sources = [host_entity]` 不会产生同实体兄弟属性伪循环或视图自循环（`ce != e` 防护生效），且 `ERStorage::create_in_tx` 发射的 `Create` 事件中 `record = Some(created.clone())` 保持 Phase A 写入前的原始创建快照；因此空值创建走 Phase A 自动发号、Phase B 见原始快照为 `None | Null` 立即 `Skip`（零重复发号），而经 `ERStorage::create_in_tx` + `Scheduler::propagate` 写入非空手工值时 Phase A 跳过、Phase B 必然触达 `apply_event` 执行 `allow_manual_value` 校验与回滚，原不可达死代码彻底消除。
    2. **独占写边界口径与 `O-01` 衔接核验**：`D-05`、`REQ-05`、`Q04-C2-Q1`（`check_q04_contracts.mjs:100-103`）与 `M-02 Step 2.2` 已统一明确双路径验证（`Controller::create_fact` 常规发号 + `DerivedFieldGuard` 拦截；`ERStorage::create_in_tx` + `Scheduler::propagate` 覆盖 `allow_manual_value = false/true` 完整分支），并清晰衔接范围外上游接口缺口 `O-01`，零越界修改冻结子包。
    3. **全部 12 算子冻结路径核查与 `R-02` 复核**：核对 `evidence/d1/frozen_12_operators_audit.log` 与 `src/core/computation.mbt:1-413`，全部 12 种 `ComputationSpec` 在冻结 `Scheduler`、`DerivedFieldGuard` 与 `ERStorage` 下的路由与约束边界均已逐项查实，`N-01`/`N-02` 已纳入 `R-02` 说明，`R-02` 退休证据充分。
- **四条件逐项核验**：
  1. **无未反驳的阻塞问题**：**满足**（`B-01` 核验闭合，无新增阻塞问题）。
  2. **核心目标契约与编号要求确立方式齐全**：**满足**（3 份核心目标契约字段完整、残余容忍与 Task 价值判断一致，`REQ-01..REQ-11` 确立方式齐全且与独占写边界自洽）。
  3. **真实切片运行、单位成本与估算/硬预算分离**：**满足**（本轮独立重跑 `check_q04_gates.mjs .` 退出码 `0`，`passed=8/8`、`unknown=0`、单包中位 `7.14 ms`、总耗时 `140.02 ms`、`git:write-boundary` 与 `pg:isolation` 全绿；重跑 `check_q04_contracts.mjs . --contract all` 实测 `0/18`、`unknownCount=0`、`native 12/12 (48.11 ms)`、`js 12/12 (143.49 ms)`、总耗时 `349.20 ms`；估算 `C = 8` 标明假设与下一次核对点，硬预算独立列明）。
  4. **风险清单消除方式、立项期义务退休与首里程碑竖切**：**满足**（立项期义务 `R-01`/`R-02` 均已以实测与源码普查退休，`R-03..R-06` 均有明确消除里程碑与分支，`M-01` 为真实端到端竖切片）。
- **结论**：`通过`。已通过 `cycle.mjs` 将状态头推进为 `status: 实现中`、`next-step: M-01 Step 1.1`，并在验收记录 `docs/axiom-computations-full/axiom-computations-full-acceptance.md` 写入 `M-01 Step 1.1` 的「下一步要达成的结果」、可二元判定预期与预计投入。


## [Cycle 5 运行期复评] 独立评审结论：`停止尝试`

### 1. 历次预期核对、偏离与决定审计
- **上一圈预期核对（Cycle 4 验收者 & Cycle 5 派发）**：
  - 预期 1（独立评审对 `src/vertical_spine_e2e_test.mbt:2597` 冻结约束冲突与 `D-C4-01` / 估算作出独立可执行裁决并同步落盘至评审账本、设计文档与状态头）：**命中**（本轮亲自复跑门禁与根包失败测试、核实 `origin/main` 与在途并行分支 `axiom-async-computations`，作出 `停止尝试` 裁决并落盘至账本、快照 `review-c4`、设计文档与状态头）。
- **历次核对结果汇总**：
  - 立项 `d0` → `d1`：1 轮修订通过（捕获并闭合 `B-01`，登记 `O-01`/`N-01`/`N-02`），但立项期与 `d0`/`d1` 评审均漏检根包 `src/vertical_spine_e2e_test.mbt:2597-2765`，使设计 §1 与 `R-02` 关于「其它子包零 Q-01 占位断言」的假设在实现期被证伪。
  - `Cycle 1`（`M-01 Step 1.1`）：推进预期（`Q04-C1-A1..A3` 3/3、`progress: 0 -> 3`）与子包门禁预期均命中，但独立对抗审查捕获 2 项阻塞缺陷（`D-C1-01` `多副本漂移`、`D-C1-02` `跨边界丢字段`）→ `不接受`。
  - `Cycle 2`（`M-01 Step 1.1` 第 1 次续用）：缺陷闭合与门禁预期均命中，但独立对抗审查新捕获 `D-C2-01`（`状态模型缺维度`）→ `不接受`。
  - `Cycle 3`（`M-01 Step 1.1` 第 2 次续用）：全部预期与对抗探针命中，`M-01 Step 1.1` → `接受`。
  - `Cycle 4`（`M-01 Step 1.2`）：`Q04-C1-A1..A4` 达 `4/4 pass`（`progress: 3 -> 4`），但推进预期 1（标 `M-01` `待审`）与门禁预期 2（`bash scripts/ci.sh` exit 0）均**未命中**：一是根包 `src/vertical_spine_e2e_test.mbt:2597-2765` 与 `REQ-10` 独占写边界及 `bash scripts/ci.sh` 互斥，二是对抗审查检出结构性复现缺陷 `D-C4-01`（`多副本漂移 · src/computations`）→ `提请复评`。
- **历次偏离与问题回答核查**：
  - `d1` 主 agent 因 `cycle.mjs ledger set` 管道符截断手工修复账本表格格式（满足记账目的，合规）。
  - `Cycle 4` 工作者尝试 `send_message` 提问失败后按「对话边界」降级写入 `retro.md`、严守独占写边界未改动 `src/vertical_spine_e2e_test.mbt` 且未标 `待审`（满足目的，合规）。
  - 无主 agent 越权修改代码、绕过验收或擅自改变冻结项的情形。

### 2. 独立复验与核心互斥证据
本轮独立评审亲自复跑并核验以下事实：
1. **结构门禁与写边界干净**：`node docs/axiom-computations-full/reference/check_q04_gates.mjs .` 退出码 `0`（`discovered=6`、`passed=8/8`、`failed=0`、`unknown=0`、`medianPkgMs=10.93ms`、`writeBoundary.violations=[]`、`pgIsolation.orphanDbsForWorktree=[]`、`totalAxiomTestDbs=0`）。
2. **根包 Q-01 占位测试必然失败**：亲自执行 `moon test -v --target native src/vertical_spine_e2e_test.mbt`，退出码 **`2`**（`Total tests: 5, passed: 4, failed: 1`），唯一失败为 `src/vertical_spine_e2e_test.mbt:2597 ("e2e vertical spine: REQ-07 scope boundary typed errors for reserved unimplemented capabilities")` 第 2728 行（`FAILED: false is not true`）。
3. **源码与分支核查**：
   - `src/vertical_spine_e2e_test.mbt:2611-2765`（Q-01 提交 `439ed55`，且在当前最新 `origin/main` `7bcc2fc` 上未作任何改动）第 2612–2729 行循环调用 `@computations.build_computation_handle("reserved_" + label, Global(label), spec)` 断言全部 10 个 Q-04 算子抛出 `RuntimeError::Unsupported`，第 2732–2764 行以常规 `Order(amount)` + `RealDictionary("total_amount", Summation)` 调用 `@computations.builtin_computation_registry(sum_schema)` 与 `controller.build_source_map(strict=true)` 断言抛出 `RuntimeError::Unsupported`。
   - 核查队列与并行分支现状：`Q-05`（`axiom-activity-workflows`）已合入 `origin/main`（`7bcc2fc`）；当前唯一并行在途分支 `Q-06`（`axiom-async-computations`）的 `git diff` 仅修改 `src/async_computations/**`、`src/runtime/**` 与 `docs/axiom-async-computations/**`，**零触碰根包 `src/`**（因此修改 `src/vertical_spine_e2e_test.mbt` 实际上不存在任何并行合并冲突，但受限于本任务明文硬约束无法由本循环自行放行）。
4. **`D-C4-01` 结构性复现核实**：审阅 `src/computations/bool_agg.mbt:1232-1388` 与 `evidence/cycle-4/verifier_cycle4.log`，确认 `Every`/`Any` 跨实体 `JoinTableLink` 增量分支未复用 `agg_common.mbt` 的 `_RealDictionary_` 每边持久化状态 `__axiom_agg_item__`，确属与 `D-C1-01` 同源的结构性 `多副本漂移 · src/computations`；但该缺陷在技术上完全可在 `src/computations/` 内 1 步结构性闭合，并非不可克服的阻塞。

### 3. 「复评与停止」两问裁决与出口选择
- **问题 1：当前的完成条件是否仍能以有界的工作达成？**
  - **否。** 在当前未修改 Task 范围授权与硬预算的条件下，以下三项承重硬约束构成严格的逻辑互斥（`P ∧ ¬P`）：
    1. **核心目标 1/2 & `REQ-01..07`（承重）**：要求 `@computations.build_computation_handle` 与 `builtin_computation_registry` / `resolve_schema_handles(..., strict=true)` 完整实现全部 12 算子且零 `Unsupported` 拒绝；
    2. **核心目标 3 & `REQ-10`/`REQ-11`（承重）**：要求全仓 `bash scripts/ci.sh`（运行包含 `src/vertical_spine_e2e_test.mbt:2597` 在内的全仓 `moon test --target native/js`）在分支与 PR 合入后的 `origin/main` 干净克隆上退出码 `0`；
    3. **核心目标 3 & `REQ-10`（承重）& Task 价值判断第 4/5 条 & 设计 §7 硬预算**：严格限定仅允许修改 `src/computations/**` 与 `docs/axiom-computations-full/**`，明文禁改根包 `src/*.mbt`，将「其它子包文件改动硬上限」设为 `0`（已用量 `0`），并明确「不接受越界修改 `src/computations/**` 以外源码作为降级交付」。
  - 依**固定约束 1**与**固定约束 5**，任何角色均无权自行放宽上述硬约束或扩大写权限，亦不得以红灯 `bash scripts/ci.sh` 合并 `main` 或用硬编码特例绕过 `src/vertical_spine_e2e_test.mbt`。
- **问题 2：按它继续推进，是否仍是达成任务目标的合理投入？**
  - **否。** 即使在分支期跳过 `bash scripts/ci.sh` 继续耗费 6–10 圈完成 `M-01`/`M-02`/`M-03 Step 3.1`，在 `M-01` 标 `待审` 与 `M-03 Step 3.2` 合入 `origin/main` 时仍会撞上完全相同的不可逾越授权硬墙。依固定约束 5（「不扩大授权、不提高硬预算，执行会突破硬预算的工作前停止尝试并记录已用量。继续确实需要改变用户目标、质量、授权或硬约束时停止尝试，写明约束、证据与建议交负责人」），必须在突破硬预算前立即 **`停止尝试`**。
- **为何不判 `不可实现` / `再设计` / `继续`**：
  - 不判 **`不可实现`**（概念 7）：`Q-04` 产品目标技术上完全可达，冲突仅来自过时的 Q-01 占位测试与静态写边界硬约束的叠加，而非目标本身不可达。
  - 不判 **`再设计`**：主 agent 无权修改 Task 价值判断、承重 `REQ-10` 或硬预算，在 `src/computations/**` 内部不存在合法的再设计方案能同时满足 `REQ-01`/`REQ-07` 与 `src/vertical_spine_e2e_test.mbt:2597-2765`。
  - 不判 **`继续`**：无合法不突破硬约束的终态路径。

### 4. 已保存成果、硬预算已用量、失败路径、剩余工作与恢复条件
- **已保存成果（均已提交并推送至 `origin axiom-computations-full`，HEAD 代码 `0094728` / 证据 `fc1b386`）**：
  - 建成并资格化可执行判定器 `docs/axiom-computations-full/reference/check_q04_gates.mjs` 与 `check_q04_contracts.mjs`（18 单元契约矩阵）。
  - 完成 `M-01 Step 1.1`（验收 `接受`，`D-C1-01`/`D-C1-02`/`D-C2-01` 全部闭合）：共享聚合引擎 `src/computations/agg_common.mbt`、`Count` 加固、`Summation`、`WeightedSummation`、`Average`（事务内 `_RealDictionary_` 分子分母持久化与回滚），`Q04-C1-A1..A3` 在 SQLite & 真实 PG × `native` & `js` 全绿。
  - 完成 `M-01 Step 1.2` 核心实现：`Every`（`not_empty=false/true`）与 `Any` 短路增量及不可逆边界显式 `FullRecompute`（`src/computations/bool_agg.mbt`），`Q04-C1-A1..A4` 达 `4/4 pass`（`native 34/34`、`js 34/34`、`unknownCount=0`、`gates 8/8`）。
- **硬预算已用量**：
  - 付费外部 API 调用：`0 / 0`；
  - 宿主机 `127.0.0.1:5432` 与非自身测试库触碰：`0 / 0`（`totalAxiomTestDbs = 0`）；
  - 其它子包/根包文件改动：`0 / 0`（`writeBoundary.violations = []`）。
- **已证伪/不可行路径**：
  - 在不改动 `src/vertical_spine_e2e_test.mbt:2597-2765` 的前提下实现 `Summation`..`Custom` 并要求 `bash scripts/ci.sh` 返回 `0`。
- **剩余工作（恢复后预计需额外 `6–7` 圈，建议恢复时将 `C` 由 `8` 修正为 `11–12`）**：
  1. 解除 `B-02`/`O-02`（见下方恢复方案）并重退休 `R-02`。
  2. `M-01 Step 1.2`（预计 1 圈）：结构性闭合 `D-C4-01`（将跨实体 `JoinTableLink` 的 `_RealDictionary_` 每边事务内状态追踪收口至 `agg_common.mbt` 单一权威路径，消除 `bool_agg.mbt:1232-1388` 跨表快照拼接副本并补单事务 `link + target` 双写回归），跑通全仓 `bash scripts/ci.sh` 并完成 `M-01` 验收。
  3. `M-02`（预计 2–3 圈）：`Transform`（`DataTrack`/`EventTrack`）、`RealTime`、`RealDictionary`、`Custom`、全作用域 `StateMachine` 与并发安全 `ScopedSequence`（`Q04-C1-T1/R1/D1` + `Q04-C2-S1/S2/T2/Q1/Q2`，推进 `progress: 4 -> 12`）。
  4. `M-03`（预计 2 圈）：`computation_generative_fuzz` 与 `event_computation_generative_fuzz`（`40` 种子 CI + `150` 种子扩展 + 坏真值对照，`progress: 12 -> 18`），合并 `origin/main`、PR 合入 `main` 并在 `origin/main` 干净克隆终态复验。
- **交负责人的恢复建议（二选一，零并行冲突）**：
  - **建议方案 A（推荐，完全保住 Q-04 独占写边界）**：在主仓 `origin/main` 上提交 1 个前置清理提交，将 `src/vertical_spine_e2e_test.mbt:2611-2764` 中已过时的 Q-04 算子 `RuntimeError::Unsupported` 占位断言移除或限定为尚未实现的外部未知算子名（保留第 2598–2609 行 `open_postgres_placeholder` 断言，或由主仓清理该测试块）；随后让 `axiom-computations-full` 执行 `git merge origin/main`，重置状态头 `status: 实现中`、`next-step: M-01 Step 1.2` 从闭合 `D-C4-01` 恢复。
  - **建议方案 B（显式授予单文件范围豁免）**：由负责人修订 `docs/axiom-computations-full/axiom-computations-full-task.md`（`REQ-10`、价值判断第 4/5 条）与设计 §7 硬预算，明确授权 Q-04 更新单文件 `src/vertical_spine_e2e_test.mbt`（将 Q-04 占位断言更新为验证 Q-04 算子注册），同步在 `check_q04_gates.mjs` 白名单加入该单文件后从 `M-01 Step 1.2` 恢复（核实 `Q-05` 已合入、`Q-06` 未修改根包 `src/`，零合并冲突）。


## [Cycle 9 运行期复评] 独立评审结论：`继续`

### 1. 历次预期核对、偏离、决定与 `EXP-C8-7` 审计
- **上一圈预期核对（Cycle 8 验收者 & Cycle 9 派发）**：
  - 预期 1（运行期独立评审审计全任务历史、9 张 `M-01` 缺陷卡片、结构门禁备忘 `EXP-C8-7` 与 `D-C8-01`/`D-C8-02` 收口边界，作出明确可执行裁决并同步落盘至评审账本、设计文档含 `snapshot review-c8` 与 `C` 修正及状态头）：**命中**（本轮亲自核验门禁、源码、`origin/main` 与 `M-01` 全部 9 张卡片，完成快照 `review-c8` 与全部文件同步落盘）。
- **历次核对结果分离分析（区分「已知缺陷修复/门禁预期」vs「里程碑推进预期」）**：
  - **已知缺陷修复与门禁预期**：`100%` 命中（除 Cycle 4 遇外部根包 `src/vertical_spine_e2e_test.mbt` 硬约束冲突外，Cycle 1/2/3/6/7/8 每次交付已知缺陷 `D-C1-01/02`、`D-C2-01`、`D-C4-01`、`D-C6-01/02`、`D-C7-01` 均在**紧邻下一圈一次性彻底闭合**，`Q04-C1-A1..A4` 与全仓 `bash scripts/ci.sh` `168/168`、`check_q04_gates.mjs` `9/9`、`.mbti` 跨端零分歧与 PG 零孤儿库均稳定通过）。
  - **里程碑推进预期**：连续失准——`M-01` 原预计 `2–3` 圈（Cycle 5 恢复后预计 Cycle 6 闭合），实际历 `8/12` 圈仍为 `milestones: 0/3`，`progress` 连续 `5` 圈停在 `4`（`0, 3, 3, 3, 4, 4, 4, 4`），`Step 1.2` 已历 4 圈（含同一步 2 次续用上限）并累计 **9 张阻塞卡片**。
- **偏离与主 agent 决定审计（Cycles 6–8）**：
  - Cycle 6 主 agent 在负责人授权下执行方案 A 恢复（合并 `origin/main` `9841612` 解耦 `src/vertical_spine_e2e_test.mbt`、闭合 `B-02`、重退休 `R-02`、校准 `C = 12`），并对 `check_q04_gates.mjs:610-614` 区分外包（`src/activity`/`src/async_computations`/`src/migration`）纯不可变递归 `Array` 树与真实可变 `Ref`/`mut` 环（对 `src/computations` 及核心层保持最严格全容器检测不变）：满足 Perceus 零可变环目的，未放宽核心目标与质量标准，未修改产品代码，合规。
  - 注：Cycle 6–7 `retro.md` 主 agent 自记强度写作 `XHigh`（Task 模型放置表为 `High`，子角色均保持 `High`），属日志口径微差，无协议违例；此后统一按模型放置表记录。
  - Cycles 6–8 工作者与验收者全程无越权改动（`writeBoundary.violations = []`）、无孤儿库（`totalAxiomTestDbs = 0`）、干净克隆复验与先红后绿纪律均严格执行。
- **`EXP-C8-7` 备忘处置（记入 `N-03`）**：
  - 依「复现与结构性修改」条款：Cycle 8 验收者构造的未列出合成变体 `EXP-C8-7` 经全包检索 `MatchExp::` 证实掩盖当前生产树 **`0` 成员**，故**关闭为有界残余、不作为后续完成条件**。不再在 `check_q04_gates.mjs` 中无限追逐开放文本人口的合成 AST 正则写法，将验证重心转回**行为级差分预言机**。

### 2. 独立复验与 9 张 `M-01` 缺陷卡片结构性根因诊断
本轮亲自复跑并核查源码与仓态：
1. **门禁与上游主干核实**：
   - 亲跑 `node docs/axiom-computations-full/reference/check_q04_gates.mjs .` 退出码 `0`（`discovered=7`、`passed=9/9`、`failed=0`、`unknown=0`、`medianPkgMs=8.21ms`、`writeBoundary.violations=[]`、`orphanDbsForWorktree=[]`、`totalAxiomTestDbs=0`）。
   - 核实 `origin/main`（`c9bf008`，`git diff 9841612..origin/main -- src/`）：并行任务 `Q-06`（`src/async_computations/**` 与 `src/runtime/` 纯增量 `AsyncTaskLifecycleHook` 导出）已合入 `main`，对 `src/computations/**` 与既有 `ComputationHandle` 契约**零破坏性改动**（记入 `N-05`）。
2. **为何 `M-01` 连续 4 圈反复出现新缺陷——两处结构性症结**：
   - **症结 A（验证顺序倒置：在 `M-01` 盲造高维引擎、把差分全量预言机推迟到 `M-03`）**：
     - 统计全部 9 张 `M-01` 缺陷卡片（`D-C1-01`, `D-C1-02`, `D-C2-01`, `D-C4-01`, `D-C6-01`, `D-C6-02`, `D-C7-01`, `D-C8-01`, `D-C8-02`），**`9/9`（100%）均为逃逸类别 B（用例不足）**，且全部 9 项均属于「增量调度结果 vs 独立全新库全量重算 / SQL 语义」的直接行为漂移！
     - 第一大机制 `多副本漂移`（5 张：`D-C1-01`, `D-C4-01`, `D-C6-01`, `D-C6-02`, `D-C7-01`）已通过将 6 个聚合算子收口至 `agg_common.mbt` 单一引擎与 `@storage.bool_exp_to_match_exp` 单一编译器全部闭合。
     - 当前剩余机制 `状态模型缺维度`（3 张：`D-C2-01`, `D-C8-01`, `D-C8-02`）全部位于 `src/computations/agg_common.mbt` 对有限组合空间（`Binding` 布局 × `NestedDepRule` 跳数与视图 × `analyze_agg_filter` 路径分类）的建模缺口上。因为 `M-01` 缺乏系统化差分全量预言机，每圈只能靠工作者手写局部样例 + 新验收者人工构造 2–3 个新组合探针，把一次系统扫雷拖成每圈耗时 30–35 分钟的串行打地鼠！
   - **症结 B（`agg_common.mbt` 源码普查证实尚存 2 处同源隐藏缺口，记入 `N-04`）**：
     - 独立评审亲自核查 `src/computations/agg_common.mbt` 与 `src/core/schema.mbt:277-295`、`src/storage/er_storage.mbt:2988-3015,3615-3760`，除确认 `D-C8-01`（`agg_common.mbt:494-568` `walk_nested_relation_path` 缺失中间跳 `ep.target_entity` 生命周期依赖）与 `D-C8-02`（`agg_common.mbt:6-30,340-491,2425-2435` `AggRelationBinding::Unbound` 混同实体与 `JoinTable`/`InlineForeignKey` 关系，未订阅物理外键宿主与端点实体、未按需水合 `source.*`/`target.*`）完全属实外，**同时检出另外 2 处同源 `状态模型缺维度` 隐患**：
       1. `agg_common.mbt:558-564`：`walk_nested_relation_path` 在关系跳后接 JSON 列路径（如 `customer.meta.tag`，`walked_hops=1`、`segs.length()=3`）时取 `segs[segs.length()-1]`（`"tag"`）而非 `segs[walked_hops]`（`"meta"`），导致修改 `Customer.meta` 漏触发；
       2. `agg_common.mbt:621-626`：`analyze_agg_filter` 在非 `JoinTableLink` 绑定上遇到本地 JSON 点路径（非关系跳，如 `meta.tag`）时未将 `top_level_segment(inner)` 写入 `locals`，导致 `plan_agg_incremental` / `plan_bool_agg_incremental`（`1568-1578`、`1958-1968`）在 `Update` 时将 JSON 列变更误判为 `Skip`。
     - 若本轮仅要求修 `D-C8-01` 与 `D-C8-02` 而不改变推进方式，下一圈验收大概率会再次因上述同源缺口或相近维度被拒。

### 3. 「复评与停止」两问裁决与出口选择
- **问题 1：当前的完成条件是否仍能以有界的工作达成？**
  - **在维持旧的「逐圈手写单点修复 + 等下一圈验收者人工排雷」模式下：否**（已实证在 `M-01 Step 1.2` 连续 4 圈不收敛）。
  - **在固定约束 1 允许范围内修正验证方法与工作组织后：是。** 理由：
    1. 硬约束全部畅通（`B-02` 已闭、`Q-05`/`Q-06` 均已合入 `origin/main` 且与 `src/computations` 零冲突、全部硬预算已用量 `0/0`）；
    2. `M-01` 主体资产已高度成熟（6 个算子统一于 `agg_common.mbt`、`42/42` 计算测试与 `168/168` 全仓 CI 双后端全绿、`多副本漂移` 5 张卡片全部结构闭合）；
    3. 剩余 `状态模型缺维度` 属于 `agg_common.mbt` 内部严格有限、可完整枚举的状态空间（`Unbound` 实体 vs 关系布局、`NestedDepRule` 中间跳生命周期与叶段索引、本地 JSON 路径、以及 `FilteredRelation`/`MergedRelation` 覆盖 `InlineForeignKey`/`JoinTable`），且**将系统化「`M-01` 聚合差分全量预言机扫雷」前移至本步（交验前自扫全部维度并复用为 `M-03` 预言机底座）**，可将开放人工排雷转化为一次有界收口；
    4. 后续 `M-02` 其余 6 个算子与 `agg_common.mbt` 解耦，沿用「交验前参考模型/差分矩阵自扫」纪律即可避免重演多圈返工。
- **问题 2：按修正后的推进方式继续推进，是否仍是达成任务目标的合理投入？**
  - **是。** 负责人已明确授权完成 Q-04 且未设硬圈数上限；按 Cycle 1–8 实测单位成本（工作者均值 `14.9 min/步`、验收者均值 `12.9 min/圈`），剩余 `7` 圈（`M-01` 收口 `1` 圈 + `M-02` `2–3` 圈 + `M-03` `2–3` 圈，总 `C` 校准至 `16`）即可在不放宽任何核心目标与 `REQ-01..REQ-11` 的前提下交付完整 Q-04。
- **为何判 `继续` 而非 `再设计` / `停止尝试` / `不可实现`**：
  - 既有核心技术决定 `D-01..D-07` 全部成立，无需颠覆架构进入 `再设计`；本次属于计划、验证方法（前移聚合差分预言机扫雷、停止合成正则追逐）、完成条件边界与估算 `C` 的修正，均在独立评审直接权责之内，故判 **`继续`**。

### 4. 计划、完成条件、验证方法与估算修正（已存快照 `review-c8` 并同步写入设计文档与验收记录）
1. **强制起新工作者执行 `M-01 Step 1.2`**：原 `M-01 Step 1.2` 工作者已在 Cycle 7、Cycle 8 续用 2 次（达到「派发一步」第 5 步续用上限），下一圈必须派发**全新工作者**。
2. **一次性闭合 `状态模型缺维度 · src/computations` 全部同类（含 `D-C8-01`、`D-C8-02` 与 `N-04`）**：
   - 补齐多跳嵌套路径中间跳实体生命周期依赖（`Create`/`Delete`/`Any`）与关系跳后接 JSON 列的叶段解析；
   - 补齐本地 JSON 点路径的字段监听，杜绝 `Update` 误 `Skip`；
   - 消除 `Unbound` 对「实体/实体视图」与「关系/关系视图（`JoinTable`、`InlineForeignKey`、`FilteredRelation`、`MergedRelation`）」的混同，正确订阅物理外键宿主与端点实体并按需水合 `source.*`/`target.*` 及嵌套端点路径（跨实体/全局复杂端点更新允许依 `D-02` 显式返回 `IncrementalPlan::FullRecompute`，纯本地/纯连接表列保持严格 `Incremental`；覆盖 `Global` 与 `Property(property_name=None)`）。
3. **验证方法前移（打破串行手工排雷循环）**：
   - 在 `M-01 Step 1.2` 内建成并运行 **`M-01` 聚合差分全量预言机扫雷套件**（归入 `[Q04-C1-A4]` 或 `Q04-C1-A1..A4`）：对全部绑定形态（`Unbound` 实体/视图、`Global` `JoinTable`/`InlineForeignKey`/`FilteredRelation`/`MergedRelation`、`InlineFkChild`、`InlineFkHost` 含自引用、`JoinTableLink` 正向/反向/对称/视图）× 全部 6 个聚合算子 × 关键谓词形态（3VL `Null`、全算子、JSON 点路径、1–2 跳含中间 `FilteredEntity`、`source.*`/`target.*` 前缀、`Not`/`And`/`Or`、单事务多写与回滚）执行确定性序列操作，每步与**独立全新库全量重算预言机**（及 `ERStorage::find` / `find_relations` 权威查询）在 SQLite & 真实 PG × `native` & `js` 上逐字段对账，零漂移且留存坏真值敏感性自检日志。该预言机骨架同时作为 `M-03` `computation_generative_fuzz` 的直接复用底座。
   - 不再扩展 `check_q04_gates.mjs` 的合成 AST 写法正则规则（维持现有 `9/9` 门禁全绿即可）；Cycle 10 独立验收聚焦语义对账与上述完成条件核验。
   - `M-02`（`Step 2.1` / `Step 2.2`）沿用同一「交验前系统化参考模型/组合矩阵自扫」纪律，避免重演 `M-01` 多圈返工。
4. **进度量与估算 `C` 校准**：
   - 保持 `progress: q04-contract-cells-passing(up)` 不做无意义换量（避免在 `M-01` 收口前 1 圈人为制造 `||` 换量噪音；`M-01` 于 Cycle 10 关闭后即在 `M-02` 恢复 `4 -> 8 -> 12 -> 18` 推进），`M-01` 剩余完成条件在设计 §6.1 与验收记录逐条二元核对。
   - 将预计总圈数 `C` 由 `12` 修正为 **`16`**（保留历史 `8 -> 12 -> 16`）：`9`（含本轮复评）+ `1`（Cycle 10 `M-01` 收口）+ `3`（Cycles 11–13 `M-02`）+ `3`（Cycles 14–16 `M-03` 含 `origin/main` 合并与干净克隆终态验收）。
   - **明确核对点**：**Cycle 10 结束时 `M-01` 必须达成 `已完成` 且 `R-03` `已退休`**；若 Cycle 10 仍未闭合 `M-01`，须再次提请独立评审而不得继续盲目续跑。


## [Cycle 16 运行期复评] 独立评审结论：`继续`

### 1. 历次预期核对、偏离与主 agent 决定审计
- **上一圈预期核对（Cycle 15 验收者 & Cycle 16 派发）**：
  - 预期 1（Cycle 16 运行期独立评审完成「复评与停止」两问审计，在评审账本与 `retro.md` 记录明确裁决，经 `snapshot review-c15` 校准设计文档中已失真的 `C` 与剩余里程碑核对点，并将明确可执行的下一步与预期写入状态头及验收记录）：**命中**（本轮亲自复跑 `check_q04_gates.mjs .`、核实 `origin/main` 与 `f70192e`、全量普查 12 算子 `compute_full` 与 `__axiom_*` 内部状态键、核查 `src/computations/scoped_sequence.mbt`、`src/runtime/scheduler.mbt` 与 `src/storage/table_map.mbt`，已完成快照 `review-c15` 并将 `继续` 裁决、校准后 `C = 20` 与下一步全量落盘）。
- **历次核对结果汇总（Cycles 1–15，分离「推进预期」vs「门禁与已知缺陷修复预期」）**：
  - **`M-01`（Cycles 1–10）**：经 Cycle 5 复评（根包硬约束冲突 `停止尝试` → 负责人按方案 A 于 `9841612` 恢复）与 Cycle 9 复评（前移聚合差分全量预言机扫雷、将 `C` 校准至 `16`），于 **Cycle 10 一次性命中核对点 1 正式闭合为 `已完成`**（`milestones: 1/3`、`R-03 已退休`）。
  - **`M-02`（Cycles 11–15，已历 5 圈）**：
    - `Step 2.1`（Cycles 11–13，3 圈）：Cycle 11 推进 `progress: 4 -> 8`（Contract 1 `7/7`、`Q04-C2-T2` `pass`），对抗审查检出 `D-C11-01`/`D-C11-02`（`状态模型缺维度`）；Cycle 12 一次性闭合上述 2 项并消除 `same_physical_entity` 3 处副本，对抗审查新检出 `D-C12-01`（`多副本漂移`：限定 `PropertyDep` 缺生命周期订阅）；Cycle 13 以 `RootSubMode` + 13×37 订阅-相关性白盒矩阵闭合 `D-C12-01`，经 `ADV-C13-P1..P3` `12/12` 验收 **`接受`**。
    - `Step 2.2`（Cycles 14–15，2 圈）：Cycle 14 推进 `progress: 8 -> 12`（全部 12 算子严格注册零 `Unsupported`、Contract 1 `7/7` + Contract 2 `5/5`、真实 PG 多连接并发压测通过、全仓 CI `222/222`），对抗审查检出 3 项局部缺陷 `D-C14-01`/`D-C14-02`/`D-C14-03`；Cycle 15 门禁全绿（全仓 CI `228/228`、`gates 10/10`、跨端 `.mbti` 零分歧）且 `D-C14-01`、`D-C14-02` 及 `ADV-C15-P2`/`P3`（`8/8`）均一次性闭合，但 `D-C14-03` 修复代码引入跨事务 `p:` pending 粘连漏洞 **`D-C15-01`**（`ADV-C15-P1a`/`P1b`/`P1d` `12/12` 失败），致使 Cycle 14 闭合预期未命中 → `提请复评`。
  - **关键规律**：门禁与既有契约预期在 Cycles 6–15 保持 **`100%` 命中**；`M-02` 累计 7 张卡片全部属 **B 类（用例不足）**，除 `D-C14-03 -> D-C15-01` 外全部在紧邻下一圈一次性闭合。
- **Cycles 10–15 偏离与主 agent 决定核查**：
  - Cycle 10 验收者偏离：`M-01 -> M-02` 切换沿用连续进度量 `q04-contract-cells-passing(up)` 未做无意义换量，符合 Cycle 9 复评裁定，合规。
  - Cycle 11 主 agent 回答工作者提问并推送 `origin/main` `f70192e`（经 `8771a19` 合并）：独立评审亲自审查 `git show f70192e`，确认该提交仅在 `src/vertical_spine_e2e_test.mbt` 为 `DerivedFieldGuard` 测例中的 2 条无回调模拟 `Transform` 关系补充 `GuardNoopRelationHandle`，完整保留全部 `DerivedFieldGuard` 断言且严格沿用负责人已授权方案 A（`writeBoundary.violations == []`），合规无违例（记入 `N-06`）。
  - Cycle 14 主 agent 中断恢复：原工作者启动 30 秒中断且工作树零源码改动，按「主会话中断后的恢复」重新派发且未增 `cycle`，合规。
  - 无越权改代码、绕过验收或擅改冻结项情形。

### 2. 独立复验与 `D-C15-01` 全包同类普查
本轮亲自复跑并核查源码、仓态与门禁：
1. **门禁、写边界与上游主干核实**：
   - 亲跑 `node docs/axiom-computations-full/reference/check_q04_gates.mjs .` 退出码 `0`（`discovered=8`、`passed=10/10`、`failed=0`、`unknown=0`、`medianPkgMs=8.50ms`、`writeBoundary.violations=[]`、`orphanDbsForWorktree=[]`、`totalAxiomTestDbs=0`）。
   - `git fetch origin && git log --oneline HEAD..origin/main` 为空：`origin/main` 当前位于 `f70192e`（已含 `Q-05`、`Q-06` 与根包测试同步），已完整合入本分支并在 `228/228` 全仓 CI 下通过，`R-06` 合并冲突风险显著收敛。
2. **`D-C15-01` 根因与全包 12 算子 `compute_full` 普查**：
   - 核查 `src/computations/scoped_sequence.mbt:83-95,858-1228`、`src/runtime/scheduler.mbt:819-1134` 与 `src/storage/table_map.mbt:1458-2514`：确认 `Controller::setup()`（`Scheduler::initialize_all`）仅调用 `compute_full` 而永不调用 `apply_event`，且 `EntityToTableMap::get_view` 同时覆盖 `FilteredEntity`、`FilteredRelation`、嵌套 `Merged*` 及 `MergedEntity`/`MergedRelation` 具体输入实体（`resolved_base_name != view_name`）。因此 `scoped_sequence.mbt:1041-1043` 写入跨事务持久化 `p:<allocated>` 并寄望 `apply_event` 晋升为 `c:`，叠加 `1076-1091` `Delete` 路径按 `if !still_exists || !is_pending`（且 `still_exists` 查向 `base_rec`）跳过清理，必然导致 `setup()` 预置记录跨事务永久滞留 `is_pending = true` 并在 `ADV-C15-P1a`/`P1b`/`P1d` 上 12/12 绕过 `allow_manual_value = false`。
   - 普查全部 12 个算子的 `compute_full` 与全包 `__axiom_*` 状态键（`__axiom_sum__`、`__axiom_avg__`、`__axiom_agg_item__`、`__axiom_tf__`、`__axiom_tf_idx__`、`__axiom_sm__`、`__axiom_rt__`、`__axiom_seq__`、`__axiom_seq_alloc__`）：其余 11 个算子（含全部另外 4 类有状态算子）在 `compute_full` 均直接落盘终态，**无任何同类跨事务 pending 比特**（记入 `N-06`）。
   - `D-C15-01` 不涉及 `src/runtime/` 或 `src/storage/` 冻结契约修改，完全可在 `src/computations/scoped_sequence.mbt` 单文件内彻底移除跨事务 pending 态并确保物理 `Delete` 无条件终结旧记录视图分配权限（同时保全同事务删后空值重建新分配与合法视图重入不耗号）。

### 3. 「复评与停止」两问裁决与出口选择
- **上次预期（Cycle 14 预期 `M-02` 在 Cycle 15 闭合）为何未兑现，以及本次依据有何不同**：
  - 未兑现原因：Cycle 15 工作者并行修复 3 张跨算子卡片，在 `D-C14-03` 中为兼容同事务删后空值重建而临时引入跨事务 `p:`/`c:` 标记，且回归用例仅测试运行期 `create_fact` 创建路径而漏测 `Controller::setup()`（`initialize_all`）预置路径及删后视图外重建路径。
  - 本次依据的不同点：（1）`D-C14-01`、`D-C14-02` 与 `D-C14-03` 其余路径均已在干净克隆复验闭合，当前 `M-02` 仅余单一文件 `scoped_sequence.mbt` 的单一状态模型缺陷 `D-C15-01`；（2）本轮裁定**起全新工作者**跳出上一工作者修补 `p:`/`c:` 的惯性定势，强制**消除跨事务持久化 pending 标记本身**而非打补丁，并在交验前补齐「全视图宿主类型 × `setup()` 与运行期双初始化路径 × 全删改重建/重入序列」组合矩阵自扫与坏真值验证，从结构与验证两方面阻断复发。
- **问题 1：当前的完成条件是否仍能以有界的工作达成？**
  - **是。** 全部核心决定 `D-01..D-07` 成立无一被证伪，硬预算已用量全部 `0/0`，12/12 内置算子已全部落地并通过 Contract 1 `7/7` + Contract 2 `5/5`（`12/18`）及全仓 `228/228` CI；`M-02` 仅余 `D-C15-01` 单点结构闭合（预计 1 圈）；`M-03 Step 3.1` 可直接复用 `M-01` `agg_differential_oracle_test.mbt` 与 `M-02` 组合参考扫雷底座完成双轨生成式模糊套件（并落实 `N-07` / `ADV-BT-A` 独立参考真值双保险）；`M-03 Step 3.2` 因 `origin/main` 已同步至 `f70192e` 而合并风险极低。
- **问题 2：按它继续推进，是否仍是达成任务目标的合理投入？**
  - **是。** 距全任务终态交付仅剩 `3–4` 圈（`M-02` 收口 `1` 圈 + `M-03 Step 3.1` `1–2` 圈 + `M-03 Step 3.2` 合入 `main` 与干净克隆终态复验 `1` 圈），按 Cycles 1–15 实测单位成本（工作者均值 `23.8 min/步`、修复步均值 `18.3 min/步`、验收者均值 `14.6 min/圈`）估算剩余活动墙钟约 `2–2.5 h`，投入高度有界且产出的完整 Q-04 交付价值极高，用户未设圈数或墙钟硬上限。
- **为何判 `继续` 而非 `再设计` / `停止尝试` / `不可实现`**：
  - `D-01..D-07` 全部稳固无需颠覆再设计；无硬预算或外部约束冲突；仅需在独立评审权责内收口 `D-C15-01` 完成条件、指定起新工作者、记录 `N-06`/`N-07` 并依实测重校 `C`（`16 -> 20`）与核对点，故判 **`继续`**。

### 4. 计划、完成条件与估算校准（已存快照 `review-c15` 并同步更新设计文档、验收记录与状态头）
1. **起全新工作者执行 `M-02 Step 2.2` 收口步（Cycle 17）**：彻底摆脱上一轮 `p:`/`c:` 惯性补丁思路，在 `src/computations/scoped_sequence.mbt` 内结构性闭合 `D-C15-01`（彻底消除跨事务持久化 pending 比特，保证 `compute_full`/`initialize_all` 直接产出完备终态、物理 `Delete` 无条件终结旧记录视图分配权限，同步保持同事务删后空值重建新分配、合法离开未篡改重入不耗号、视图外篡改重入拒绝及兄弟派生镜像零环，并核对 `N-06` `table_map=None` 视图判定口径一致）。
2. **交验前组合矩阵自扫要求**：针对 `D-C15-01` 建立先红后绿回归覆盖全部 5 类视图宿主（`FilteredEntity`、2 级 `FilteredEntity`、`FilteredRelation`、`MergedEntity` 具体输入实体、`FilteredEntity` over `MergedEntity`）× 双初始化路径（`Controller::setup()` 预置 + 运行期创建）× 全生命周期序列（同事务删后手工重建、跨事务删后视图外重建再手工入视图、同事务删后空值重建再篡改/再删、合法离开未篡改重入、视图外篡改重入、`allow_manual_value=true` 对照），在 SQLite & 真实 PG × `native` & `js` 上 100% 通过并附针对性坏真值对照日志、全量 `--contract 1` / `--contract 2`、`check_q04_gates.mjs`、跨端 `.mbti` 零分歧与全仓 `bash scripts/ci.sh` 后重标 `M-02` `待审`。
3. **`M-03 Step 3.1` 预先强化（记入 `N-07`）**：落实 Cycle 10 `ADV-BT-A` 备忘与 `D-07` 双保险要求，在 `computation_generative_fuzz` 中除独立全新库全量重算预言机外，对核心数值/布尔/3VL 聚合叠加不共享生产 `compute_full` 的独立参考真值校验。
4. **进度量与估算 `C` 校准**：
   - 保持连续进度量 `q04-contract-cells-passing(up)`（当前 `12/18`，`M-02` 收口后立即在 `M-03` 推进 `12 -> 18`，不作短命换量）。
   - 将预计总圈数 `C` 由 `16` 校准为 **`20`**（保留完整历史 `8 -> 12 -> 16 -> 20`）：`16`（含本轮复评）+ `1`（Cycle 17 `M-02` 闭合）+ `2`（Cycles 18–19 `M-03 Step 3.1` 双轨模糊套件与分支验收，含至多 1 圈缓冲）+ `1`（Cycle 20 `M-03 Step 3.2` `origin/main` 合并、PR 合入与干净克隆终态复验）。
   - **刚性核对点 2（重设）**：**Cycle 17 结束时 `M-02` 必须达成 `已完成` 且 `R-04` `已退休`**（`milestones: 2/3`、`risks: 4/6`）；若 Cycle 17 仍未闭合 `M-02`，必须再次提请独立评审而不得盲目续跑。


## [Cycle 18 运行期复评] 独立评审结论：`继续`

### 1. 历次预期核对、偏离与主 agent 决定审计
- **上一圈预期核对（Cycle 17 验收者 & Cycle 18 派发）**：
  - 预期 1（Cycle 18 运行期独立评审完成「复评与停止」两问审计，在评审账本与 `retro.md` 记录明确裁决，经 `snapshot review-c17` 校准设计文档 `C` 与剩余里程碑核对点，并将明确可执行的下一步、结构性不变量与预期写入状态头及验收记录）：**命中**（本轮亲自复跑 `check_q04_gates.mjs .`、核查 `origin/main` 与 `HEAD..origin/main`、全量普查 `src/computations/*.mbt` 全部 12 个 `*Handle` 结构体字段及 `StateMachineHandle.state_map` 写点、核验 `scoped_sequence.mbt` / `scheduler.mbt` / `filtered_views.mbt` 与 `verifier_cycle17.log`，已完成快照 `review-c17`、账本 `N-08` 与全套文件同步落盘）。
- **历次核对结果汇总（Cycles 1–17，分离「门禁与已知缺陷修复预期」vs「里程碑推进预期」）**：
  - **门禁与已知缺陷修复预期**：Cycles 6–17 连续 12 圈保持 **`100%` 命中**——Cycle 17 在干净克隆上将 `D-C15-01`（零跨事务 `p:`/`c:` pending 比特、`N-06` 统一 `view_delete_sources_for_host`、5 类视图 + 独立 `ADV-C17-P4` `MergedRelation`/合成 `MergedRelation` `4/4`）彻底闭合，同时 Contract 1 `7/7`、Contract 2 `5/5`（`12/18`）、全仓 `bash scripts/ci.sh` `234/234`、`check_q04_gates.mjs` `10/10`、跨端 `.mbti` 零分歧与 PG 零孤儿库全绿。
  - **里程碑推进预期**：Cycle 16 重设的**刚性核对点 2**（Cycle 17 闭合 `M-02`、退休 `R-04`）**未命中**——`M-02` 已历 `7` 圈（Cycles 11–17，含 Cycle 16 复评），`progress` 连续 `3` 圈停在 `12`（`..., 12, 12, 12`），`C` 已历经 `8 -> 12 -> 16 -> 20` 三次后移，`scoped_sequence.mbt` 视图分配标记状态机连续 `3` 圈（`D-C14-03` → `D-C15-01` → `D-C17-01`）出现范围内阻塞缺陷，且本圈新缺陷属于 **`多副本漂移 · src/computations`** 同机制复现。
- **Cycles 16–17 偏离与主 agent 决定审计**：
  - Cycle 17 主 agent 404 中断接力（`retro.md:1348-1359`）：原工作者会话遇底层 `NOT_FOUND (404)` 异常中止且无检查点提交或提案，按「派发一步」第 5 步起新工作者且不增 `cycle`，合规；但实证暴露一项执行教训——接力工作者沿用了前序中断会话留下的未提交内存缓存草案 `phase_a_view_allocs` 并叠补启发式校验，而非从干净 `HEAD` 按 `D-01` 审视方案。
  - Cycle 17 工作者偏离自述（`retro.md:1375`）：工作者写作「偏离说明：无」并宣称 `phase_a_view_allocs`「完全符合 `D-01` 回滚/并发/重启一致性要求」，经 Cycle 17 独立验收 `ADV-C17-P1`/`P2`/`P3` 四组合 **12/12 证伪**，实为违背 `D-01` 明文否决替代方案 #2 且不满足目的的偏离；Cycle 17 验收者按未完成/阻塞实现缺陷处理并触发刚性核对点 2 `提请复评`，完全合规。
  - Cycle 18 主 agent 派发：brief 仅含四项合规字段，无主 agent 越权修改代码或改判冻结项情形。

### 2. 独立复验、12 算子 Handle 结构体普查与 `D-01` 可达性核实
本轮独立评审亲自复跑并核查源码、仓态与门禁：
1. **门禁、独占写边界与上游主干核实**：
   - 亲跑 `node docs/axiom-computations-full/reference/check_q04_gates.mjs .` 退出码 `0`（`discovered=8`、`passed=10/10`、`failed=0`、`unknown=0`、`medianPkgMs=8.44ms`、`writeBoundary.violations=[]`、`orphanDbsForWorktree=[]`、`totalAxiomTestDbs=0`）。
   - 亲跑 `git fetch origin && git log --oneline HEAD..origin/main` 为空：`origin/main` 仍停留在已合入本分支的 `f70192e`，零上游漂移与合并冲突风险。
2. **全包 12 算子 `*Handle` 结构体普查（记入 `N-08`）**：
   - 逐一检查 `src/computations/*.mbt` 全部 12 个 `*Handle` 定义：`CountHandle`、`SummationHandle`、`WeightedSummationHandle`、`AverageHandle`、`EveryHandle`、`AnyHandle`、`TransformHandle`、`RealTimeHandle`、`RealDictionaryHandle`、`CustomHandle` 仅含不可变配置字段、`ComputationCallbacks?` 与 `ExecutionTrace`；`StateMachineHandle` 的 `state_map` 经源码逐点核实仅在构造函数一次性填充（`state_machine.mbt:25-27`），运行期仅 `.get`/`.contains` 只读访问。
   - **`ScopedSequenceHandle.phase_a_view_allocs : Map[Int64, Map[String, PhaseAViewAlloc]]`（`scoped_sequence.mbt:92`）是全包唯一持有运行期可变内存事务状态容器的算子**；当前 `check_q04_gates.mjs` 尚无针对 `D-01` 的 Handle 内存事务状态机检，致使该违背在交验前未能自动变红拦截。
3. **不改动冻结 `src/runtime/` 与 `D-01` 前提下的技术可达性核实**：
   - 核查 `src/runtime/scheduler.mbt:512-601,819-1157` 与 `src/storage/filtered_views.mbt:1350-1598`：
     - `D-C17-01` 的全部 3 项失效均非 `D-01..D-07` 或冻结 `Scheduler` 契约不可解，而是直接源于 `phase_a_view_allocs` 脱离 `ctx.tx` 事务边界（不受 SQL `ROLLBACK TO SAVEPOINT` 回滚）及 `propagate #1` 结束后未隔离后续 `propagate #2` 的旧态。
     - `D-01` 指定的 `_RealDictionary_` 在 `ctx.tx` 内同时受 SQL `ROLLBACK` 与 `ROLLBACK TO SAVEPOINT` 100% 原子回滚保护，彻底消除 `ADV-C17-P1`/`P2` 跨作用域回滚撞号根因；同时 `Scheduler::propagate` 对 Phase A 自身写回以 `min_topo_rank = rank + 1` 路由（`scheduler.mbt:1026`），算子永不收到自身 Phase A 写回事件，而跨 `propagate()` 外部修改/离视图/删除在 `ERStorage`（`filtered_views.mbt:1404-1446`）上均有完整可区分事件信号（含 `Delete(host_entity)` `old_record` 与 `Update(host_entity)` `changed_keys`），且跨事务 `setup()` 具有不同 `tx_id`。
     - 因此，在严格遵守 `D-01`（Handle 零可变内存事务状态）、零修改冻结子包的前提下，彻底闭合 `D-C17-01` 并保留全部 `D-C15-01` 与 5 类视图/`MergedRelation` 不变量完全有界可达。

### 3. 「复评与停止」两问裁决与出口选择
- **上次预期（Cycle 16 预期 `M-02` 在 Cycle 17 闭合）为何未兑现，以及本次依据有何不同**：
  - 未兑现原因有二：（1）Cycle 17 中断接力沿用了未提交的 `phase_a_view_allocs` 内存缓存草案，直接违背 `D-01` 且缺乏 `check_q04_gates.mjs` 机检拦截；（2）Cycle 17 自测 `7c`/`7d` 仅在单一作用域 `"tE"` 内构造回滚（恰好避开跨作用域同值 `1` 碰撞）、`7e` 仅测 `vseq = 999L` 未测置 `Null` 路径，重演了手工挑例漏维度的 B 类逃逸模式。
  - 本次依据的不同点：（1）`D-C15-01` 跨事务 pending 比特、`N-06` 与 `MergedRelation` 合成基表均已在干净克隆核验闭合，问题已彻底收敛至 `scoped_sequence.mbt` 违反 `D-01` 单点；（2）按「复现与结构性修改」硬性要求在 **`check_q04_gates.mjs` 新增面向全部 `impl @runtime.ComputationHandle` 结构体的 `D-01` 零内存事务状态机检**（并用变体核验防再犯）；（3）强制复刻 Cycle 9 成功一次性闭合 `M-01` 的做法——**要求在交验前建成「多作用域同值重叠 + `SAVEPOINT` 双向回滚 + 同 `tx_id` 多 `propagate()` + `setup()`/`initialize_all` 视图生命周期参考模型扫雷套件」**，以确定性随机序列替代手工单点挑例，从结构门禁与行为预言机双侧终结 `scoped_sequence.mbt` 三连发缺陷循环。
- **问题 1：当前的完成条件是否仍能以有界的工作达成？**
  - **在仅修补 `phase_a_view_allocs` 启发式分支模式下：否。**
  - **在强制回归 `D-01`（零 Handle 内存事务状态 + `check_q04_gates.mjs` 结构机检）并叠加视图生命周期参考模型扫雷后：是。** 全部核心决定 `D-01..D-07` 成立无一被证伪，硬预算已用量全部 `0/0`，`origin/main` 零漂移，12/12 算子与 234/234 全仓 CI 已稳固，`M-02` 仅余单一文件单机制结构收口（`1` 圈），`M-03` 可直接复用既有 3,918 行聚合预言机与多算子参考扫雷底座完成双轨模糊套件与 PR 合入（`2–3` 圈）。
- **问题 2：按修正后的完成条件继续推进，是否仍是达成任务目标的合理投入？**
  - **是。** 按 Cycles 1–17 实测单位成本（工作者 14 步均值 `23.6 min/步`，验收者 14 圈均值 `14.7 min/圈`，独立评审 5 轮均值 `6.0 min/轮`），距全任务终态交付仅剩 `3–4` 圈（约 `2–2.5 h` 活动墙钟），而全任务 ~75% 的已验证交付资产已落盘且用户未设圈数/墙钟硬上限，继续收敛的性价比远高于此时停止。
- **为何判 `继续` 而非 `再设计` / `停止尝试` / `不可实现`**：
  - `D-01..D-07` 全部成立（恰恰是违背 `D-01` 而非 `D-01` 本身导致 `D-C17-01`），无需进入 `再设计`；硬预算 `0/0` 且技术可达，不应 `停止尝试` 或 `不可实现`；但在下方重设的**刚性核对点 2（Cycle 19）**明确升级条件：若 Cycle 19 仍未闭合 `M-02`，则下次复评须正面评估是否触发 `再设计`。

### 4. 计划、完成条件、验证方法与估算校准（已存快照 `review-c17` 并同步更新设计文档、验收记录与状态头）
1. **起全新工作者执行 `M-02 Step 2.2` 终态收口（Cycle 19）**：须从当前已提交基线干净起步（不续用 Cycle 17 曾为内存缓存辩护的会话），在 `src/computations/scoped_sequence.mbt` 中彻底移除 `phase_a_view_allocs` 与 `PhaseAViewAlloc`，使 `ScopedSequenceHandle` 严格遵守 `D-01`（零可变内存事务状态副本），全部事务级视图分配与同事务协调状态唯一落盘于 `ctx.tx` 内的 `_RealDictionary_`（天然随 `ROLLBACK` / `ROLLBACK TO SAVEPOINT` 原子回滚且零跨事务 pending 粘连），先红后绿彻底闭合 `D-C17-01`（`ADV-C17-P1`、`ADV-C17-P2`、`ADV-C17-P3` 及同 `tx_id` `initialize_all` → `propagate` 组合），同时 100% 保持既有 `D-C15-01`、5 类视图 + `MergedRelation`（含合成基表）、`N-06` 与兄弟镜像零环不变量。
2. **结构性机检补强（按「复现与结构性修改」封闭 `多副本漂移 · src/computations`）**：在 `docs/axiom-computations-full/reference/check_q04_gates.mjs` 新增针对 `src/computations` 全部结构发现的 `impl @runtime.ComputationHandle` 结构体的 `D-01` 机检（拒绝任意 `*Handle` 结构体声明 `mut` 字段、`Ref[...]` 字段或运行期发生写入/含 `mut` 子结构体的内存状态容器，允许纯只读构造期配置、`ExecutionTrace` 与 `ComputationCallbacks`），并用一个新增/换名变体核验（加回第二内存状态路径时门禁立即变红、移除后全绿，留存日志至 `evidence/cycle-19/`）。
3. **交验前视图生命周期参考模型扫雷**：针对 `ScopedSequence` 动态视图宿主补齐确定性伪随机（`mulberry32`）参考模型扫雷回归（纳入 `[Q04-C2-Q1]`），覆盖多作用域共享相同序列整数（`1, 2, ...`）、`Controller::setup()`/`initialize_all`、跨事务与同 `tx_id` 多次 `propagate()`、`SAVEPOINT` 提交与回滚、空值/手工创建、离视图/视图外篡改或置 `Null`/重入、物理删除及同批删后重建，在 SQLite & 真实 PG × `native` & `js` 上每步与独立纯内存参考模型逐状态对账零漂移，并留存针对性坏真值对照日志、全量 `--contract 1`/`--contract 2`、`check_q04_gates.mjs`、跨端 `.mbti` 零分歧与全仓 `bash scripts/ci.sh` 后重标 `M-02` `待审`。
4. **进度量与估算 `C` 校准**：
   - 保持连续进度量 `q04-contract-cells-passing(up)`（当前 `12/18`，不作短命换量，Cycle 19 收口 `M-02` 后在 `M-03` 推进 `12 -> 18`）。
   - 将预计总圈数 `C` 由 `20` 校准为 **`22`**（保留完整历史 `8 -> 12 -> 16 -> 20 -> 22`）：`18`（含本轮复评）+ `1`（Cycle 19 `M-02` 闭合）+ `2`（Cycles 20–21 `M-03 Step 3.1` 双轨模糊套件与分支验收，含 `N-07` 双保险）+ `1`（Cycle 22 `M-03 Step 3.2` 合入 `origin/main` 与干净克隆终态复验）。
   - **刚性核对点 2（终极重设）**：**Cycle 19 结束时 `M-02` 必须达成 `已完成` 且 `R-04` `已退休`**（`milestones: 2/3`、`risks: 4/6`、`progress = 12/18`）；若 Cycle 19 仍未闭合 `M-02`，必须立即提请独立评审并正面审视是否触发 **`再设计`**。



## [Cycle 20 运行期复评] 独立评审结论：`再设计`

### 1. 历次预期核对、偏离与主 agent 决定审计
- **上一圈预期核对（Cycle 19 验收者 & Cycle 20 派发）**：
  - 预期 1（Cycle 20 运行期独立评审完成「复评与停止」两问与是否触发 **`再设计`** 的正面审定，亲自核查冻结 `TransactionConn::tx_id()` 进程局部边界与 `D-C19-01`/`D-C19-02` 实证及 `ADV-GATE-V4` 非阻塞备忘，在评审账本与 `retro.md` 落盘明确可执行裁决并同步更新快照与状态头）：**命中**（本轮亲自复跑 `check_q04_gates.mjs .`、核实 `HEAD..origin/main`、逐行核查 `src/driver/{pg_stub.c,pg_js.mbt,pg_native.mbt,sqlite_native.mbt,sqlite_js.mbt}`、`src/runtime/{scheduler.mbt,protocol.mbt,controller.mbt}`、`src/storage/table_map.mbt`、`src/computations/scoped_sequence.mbt` 及全部 12 个 `*Handle` 结构体、对照只读权威参考 `/Users/camus/Work/interqat/interaqt/src/{core/ScopedSequence.ts,core/Entity.ts,runtime/Scheduler.ts,runtime/computations/ScopedSequence.ts}`，已完成快照 `review-c19`、登记账本 `B-03`/`O-03`/`N-09` 并同步推进 `cycle: 20/22`、`reentries: 1`、`next-step: 再入：...`）。
- **历次核对结果分离汇总（Cycles 1–19）**：
  - **门禁与已知缺陷修复预期**：Cycles 6–19 连续 14 圈保持 **`100%` 命中**——Cycle 19 干净克隆已彻底闭合 `D-C17-01`（彻底移除 `phase_a_view_allocs`）、落地全 Handle `D-01` 机检（拦截 5 组工作者变体 + 3 组独立变体 `ADV-GATE-V1..V3`），且 Contract 1 `7/7`、Contract 2 `5/5`（`12/18`）、全仓 `bash scripts/ci.sh` `238/238`、`check_q04_gates.mjs` `10/10`、跨端 `.mbti` 零分歧与 PG 零孤儿库均全绿。
  - **里程碑推进预期（`M-02` 核对点 2）**：**连续 3 次未命中**（原 `Cycle 13` → 重设 `Cycle 15` → 重设 `Cycle 17` → 终极重设 `Cycle 19` 均未闭合 `M-02`）；`progress` 连续 `4` 圈停滞在 `12`（`..., 12, 12, 12, 12`）；`C` 已先后 `4` 次后移（`8 -> 12 -> 16 -> 20 -> 22`）；全部阻滞均集中在单一子系统——`src/computations/scoped_sequence.mbt` 为动态可重入视图（`FilteredEntity` / `FilteredRelation`）引入的视图分配标记状态机，已连续 **`4` 圈**产生阻塞缺陷（`D-C14-03` → `D-C15-01` → `D-C17-01` → `D-C19-01`/`D-C19-02`）。
- **Cycles 18–19 偏离与决定审计**：
  - Cycle 19 工作者在 `retro.md:1489` 自记「偏离说明：无」并宣称 `__axiom_seq_pa__`「按 `tx_id` 严格隔离，零跨事务 pending 粘连」，经 Cycle 19 验收者真实双 OS 进程复现（`ADV-C19-P1a`/`P1b` `8/8` 失败）与单进程复现（`ADV-C19-P2`/`P3a`/`P3b` `12/12` 失败）直接证伪，且独立坏真值 `ADV-BT-C19` 证实既有 `20/20` 测试未能检验 `tx_id` 隔离守卫；Cycle 19 验收者按终极核对点 2 严格判 `提请复评` 合规。
  - 主 agent Cycle 19/20 派发严格遵守四项 brief 与权限边界，无越权改动代码或改判结论。

### 2. 独立复验与三重冻结边界冲突的形式化证明（登记为 `B-03`、`O-03`、`N-09`）
本轮独立评审亲自复跑并核验源码、仓态与参考实现：
1. **门禁与上游主干核实**：
   - 亲跑 `node docs/axiom-computations-full/reference/check_q04_gates.mjs .` 退出码 `0`（`discovered=8`、`passed=10/10`、`failed=0`、`unknown=0`、`medianPkgMs=7.76ms`、`writeBoundary.violations=[]`、`orphanDbsForWorktree=[]`、`totalAxiomTestDbs=0`）。
   - `git fetch origin && git log --oneline HEAD..origin/main` 为空（`origin/main` 仍停留在已合入本分支的 `f70192e`，零上游冲突）。
   - `ADV-GATE-V4` 备忘处置（记入 **`N-09`**）：普查 `src/computations/*.mbt` 全部 12 个生产 `*Handle` 结构体，确认 `ADV-GATE-V4` 掩盖当前树 **`0` 成员**，按「复现与结构性修改」与 `N-03` 同一原则关闭为有界残余。
2. **为何 `scoped_sequence.mbt` 在动态可重入视图上连续 4 圈必破——三重冻结边界冲突实证**：
   - **冲突 1（定理 1：冻结 `Scheduler` 下的信息论不可判定性）**：
     - 核查 `src/runtime/scheduler.mbt:863-883, 979-1157` 与 `src/runtime/protocol.mbt:140-167`：`Scheduler::initialize_all`（868 行）与 `Scheduler::propagate` Phase A（1010 行）调用**完全相同的 `handle.compute_full(ctx, Some(rid))`**，二者入参与可观测 DB 状态完全不可区分；`Scheduler::propagate` 先基于**批末 DB 状态**执行 Phase A，再按事件顺序回放 Phase B（`apply_event`），且 `ComputationHandle` 没有任何批次起止钩子。
     - **形式化不可区分对（`Trace Y` vs `Trace W`）**：在同 `tx`、同 `now_ms`、同初始空计数器的环境下：
       - **非法迹 `Trace Y`（`ADV-C19-P2`，必须拒绝）**：从合法可达的 `(active=true, vseq=1, db_marker=None)` 出发，单批 `[Dv(old={vseq:1}), Cv(new={vseq:1}), Uv(1->Null)]` → 批末 DB `vseq=Null`，Phase A 触发 `compute_full` 分配 `1` 并写回 `vseq=1`，Phase B 依次收到 `Dv(1)`、`Cv(1)`、`Uv(1->Null)` 后**立即结束 `propagate()` 返回 `Ok(())`**；
       - **合法迹 `Trace W`（同 `tx` `initialize_all` 后合法重入与更新，必须接受）**：`r1` 初始 `{active:true, vseq:Null}`，`initialize_all` 触发 `compute_full` 分配 `1` 并写回 `vseq=1`；同 `tx` `propagate([Dv(1), Cv(1), Uv(1->Null), Uv(Null->1)])` 批末 `vseq=1` 不触发 Phase A，Phase B 依次收到 `Dv(1)`、`Cv(1)`、`Uv(1->Null)`、`Uv(Null->1)`。
       - 两条轨迹的前 4 次 `ComputationHandle` 调用（`compute_full`、`apply_event(Dv)`、`apply_event(Cv)`、`apply_event(Uv)`）在入参、事件快照、`current_val` 与实时 DB 行（`vseq=1`）上**逐比特 100% 相同**；但 `Trace Y` 在第 4 次调用后即终止。因此**不存在任何确定性 `ComputationHandle` 算法**（即便拥有无限状态或全局唯一 `tx_id`）能够同时接受 `Trace W` 并拒绝 `Trace Y`！
     - **推论（`Case X1`：即便彻底删除 `__axiom_seq_pa__` 仅留单一 `__axiom_seq_alloc__`，纯公开 `Controller::dispatch` 仍必然失败）**：单次 `Controller::dispatch` `Action` 内调用 `action_ctx.delete_fact("Item", id="r1")` + `action_ctx.create_fact("Item", {id:"r1", active:true})`（完全合法、零越权），`propagate()` 批末 DB `vseq=Null` 致 Phase A 先写 `alloc_marker=2`，随后 Phase B 收到 `Db("r1")` 无条件清空 `alloc_marker=Null`，导致事务提交后下一次合法 `update_fact` 离视图再重入直接崩溃！
   - **冲突 2（冻结 `TransactionConn::tx_id()` 非全局唯一，`D-C19-01` 根因）**：
     - 核查 `src/driver/pg_stub.c:230-232`、`src/driver/pg_native.mbt:174,638`、`src/driver/pg_js.mbt:22-27,367,770`、`src/driver/sqlite_native.mbt:387`、`src/driver/sqlite_js.mbt:485`：**`SqliteDriver` 与 `PostgresDriver` 均共用进程内非持久自增计数器 `next_global_tx_id()`**（每次进程重启或每个独立副本从 `1` 重新分配）。任何持久化落盘于 `_RealDictionary_` 并依赖 `ctx.tx.tx_id()` 做隔离的协调记录（如 `__axiom_seq_pa__`）必然在 `Controller::setup()`（`tx_id=1`、永不触发 `apply_event` 清理）后永久滞留，并在进程重启/多副本首笔事务（`tx_id=1`）发生精确碰撞（`ADV-C19-P1a`/`P1b` 四组合 `8/8` 复现）。
   - **冲突 3（冻结 `DerivedFieldGuard` 基表防护缺口）**：
     - 核查 `src/runtime/protocol.mbt:435-485`：`DerivedFieldGuard::from_schema` 仅将 `MergedEntity` / `MergedRelation` 上的派生字段传播至具体输入（441–470 行），**未将 `FilteredEntity` / `FilteredRelation` 上声明的派生属性传播至基实体/基关系**；因此即便在纯公开 `Controller::update_fact("BaseItem", {vseq: 999})` 上也完全不受 `DerivedFieldGuard` 保护。
3. **对照权威语义基线与 Task 要求核实**：
   - 查阅 `/Users/camus/Work/interqat/interaqt/src/core/ScopedSequence.ts:50-58`、`src/runtime/computations/ScopedSequence.ts:44-66`、`src/runtime/Scheduler.ts:372-383,434-510` 与 `src/core/Entity.ts:301-305`：`interaqt` 明确将 `ScopedSequence` 定义为**具体实体/关系上的创建期一次性单调发号器**（条件过滤由 `ScopedSequence.match` 表达），零 `FilteredEntity`/`FilteredRelation` 挂载用例，且物理创建期/生命周期声明（如 `Entity.identity`/`retention`）一律禁止挂载于 `FilteredEntity` 并提示改挂基实体。
   - 核对 `axiom-computations-full-task.md`（核心目标 2、`REQ-05`、`REQ-07`）与 `check_q04_contracts.mjs`（`Q04-C2-Q1`/`Q04-C2-Q2`）：任务要求与契约**均未要求**在动态可重入视图（`FilteredEntity` / `FilteredRelation`）上支持 `ScopedSequence`；相反，具体物理实体、具体关系（`JoinTable` & `InlineForeignKey`）、具体 `MergedEntity`/`MergedRelation` 输入、纯具体输入构成的 `MergedEntity`/`MergedRelation`（如 `SqAllJob`，`__entity_type` 不可变、`DerivedFieldGuard` 完整覆盖）及 `Transform` 派生实体/关系均拥有真实物理创建语义，**零需 `__axiom_seq_pa__`、零需 `ViewPhaseAState`、零需 `tx_id()`**！

### 3. 「复评与停止」两问裁决与出口选择
- **上次预期（Cycle 18 预期 Cycle 19 闭合 `M-02`）为何未兑现，以及本次判断有何根本不同**：
  - 未兑现原因：Cycle 18 仅排除了违反 `D-01` 的内存容器 `phase_a_view_allocs`，仍默许在 `scoped_sequence.mbt` 内部继续承接动态可重入视图的 Phase A→B 启发式协调，未正面证伪该子问题在冻结 `Scheduler` 与 `TransactionConn::tx_id()` 下的数学可达性；结果 Cycle 19 把状态机迁入 `_RealDictionary_` 后立即撞上跨进程 `tx_id` 碰撞（`D-C19-01`）与定理 1 单进程不可判定盲区（`D-C19-02`）。
  - 本次根本不同：已从源码与信息论层面**彻底证伪**「在冻结 `Scheduler`/`Driver` 下用单文件补丁状态机支持动态可重入视图 `ScopedSequence`」这一路径本身，不再允许任何继续修补 `ViewPhaseAState` 或 `tx_id` 的局部尝试。
- **问题 1：当前的完成条件是否仍能以有界的工作达成？**
  - **按当前隐含动态可重入视图 `ViewPhaseAState` 的完成条件：否**（定理 1 + 冲突 2/3 已证明在冻结 `src/runtime/`、`src/driver/` 与 `D-01` 下不可解）。
  - **经 `再设计` 实质修订 `D-05`（彻底剥离动态可重入视图的 `ViewPhaseAState`/`__axiom_seq_pa__`/`tx_id` 启发式层，确立与 `interaqt`、`REQ-05`、`REQ-07` 及 `O-03` 对齐的清晰宿主边界）后：是！** 全部三条核心目标与 `REQ-01..REQ-11` 100% 完备可达，且 `M-02` 剩余工作立即收敛为 1 圈清晰收口（净删除 ~600 行脆弱状态机并保留/固化全套实体/关系/具体合并输入/`Transform`/PG 并发回归）。
- **问题 2：通过定向 `再设计` 继续推进，是否仍是达成任务目标的合理投入？**
  - **是。** 当前全任务 ~80% 已验证资产稳定落盘（`M-01` 已完成、`12/12` 算子落地、`12/18` 契约全绿、`238/238` 全仓 CI 全绿、`D-01` 机检已固化、`HEAD..origin/main` 为空、全部硬预算 `0/0`）；仅需 1 次精准再设计（`design-r1`，预计 5–8 min）+ 复核（4–6 min）+ 1 圈 `M-02` 收口 + 2–3 圈 `M-03` 双轨模糊套件与 PR 合入即可高质量完成整个 Q-04。
- **为何判 **`再设计`**（而非 `继续` / `停止尝试` / `不可实现`）**：
  - 不判 **`不可实现`**（概念 7）：三条核心目标与 `REQ-01..REQ-11` 全部可达，无需放宽任何用户目标或质量标准。
  - 不判 **`停止尝试`**：硬预算全部 `0/0`，无须等待外部负责人扩大写权限即可在 `src/computations/**` 内给出结构完备且零漏洞的设计。
  - 不判 **`继续`**：本次需要实质修订冻结核心技术决定 **`D-05`**（废止动态可重入视图的 `ViewPhaseAState` / `__axiom_seq_pa__` / `tx_id` 协议、界定 `ScopedSequence` 对动态可重入视图的声明/运行期契约边界、同步修订 `R-04` 与 `M-02` 完成条件并重估 `C`）。依协议（`axiom-computations-full-task.md:344, 565, 582`），独立评审不替主 agent 设计实现，实质技术再设计必须经 **`再设计`**（`reentries: 0 -> 1`）交由主 agent 执行 `design-r1` 并以最小验证实验确立后交独立评审复核。

### 4. 再设计边界与主 agent `design-r1` 必须满足的不变量（供主 agent 按「再设计」段执行）
主 agent 须先执行 `node prompt/skill/cycle.mjs docs/axiom-computations-full snapshot design-r1`，针对账本唯一 `open` 阻塞项 **`B-03`** 仅修改受新证据影响的设计段落（`D-05`、`R-04`、§6 `M-02` 完成条件与步描述、§7 `C` 与核对点；严禁改动已完成 `M-01` 与仍成立的 `D-01..D-04, D-06..D-07`），并确保新方案同时满足以下硬不变量：
1. **彻底根除 `D-C19-01` 与 `D-C19-02` 的结构诱因**：`ScopedSequenceHandle` 零持久化 `tx_id` 协调记录（删除 `__axiom_seq_pa__` 及一切依赖 `ctx.tx.tx_id()` 跨事务隔离的持久化状态）、零 `ViewPhaseAState` 启发式 Phase A→B 事件反推状态机，并继续 100% 严守 `D-01`（零 Handle 内存事务状态、`check_q04_gates.mjs` `10/10` 全绿）。
2. **完整兑现核心目标 2、`REQ-05`、`REQ-07`、`REQ-10` 且不放宽任何质量标准**：
   - 完整支持物理 `Entity`、物理 `Relation`（`JoinTable` & `InlineForeignKey`）、`MergedEntity`/`MergedRelation` 具体输入与纯具体输入顶层 `MergedEntity`/`MergedRelation`（如 `SqAllJob`，`__entity_type` 不可变）、以及 `Transform` 派生实体/关系上的全部 `ScopedSequence` 能力（`ScalarScope`/`RefScope`、点路径、`initial_value`、`step > 0`、`match_exp`、`initialize_from`、`allow_manual_value` 双路径、事务回滚、真实 PG 多连接并发与 `SERIALIZABLE` 重试）。
   - 对动态可重入视图宿主（`FilteredEntity`、`FilteredRelation` 或含过滤输入的 `MergedEntity`/`MergedRelation`，即逻辑成员可经 `Update` 离开并重入的视图）给出清晰、确定、无漏洞的单一权威契约（如在构造期与运行期统一以类型化 `RuntimeError::ComputationFailed(...)`——**绝非 `Unsupported`**，确保 `REQ-07` 零 `Unsupported`——显式 fail-fast 拒绝并指引用户改挂具体基实体/基关系配合 `ScopedSequenceSpec.match_exp`，与 `interaqt` `ScopedSequence.ts:50-58` / `Entity.ts:301-305` 及 `O-03` 完全自洽），并在 `design-r1` 中用源码/最小验证实验核实对 `table_map` 全视图分类（物理表、具体合并输入、纯具体合并顶层、单/多级过滤视图、含过滤输入的合并视图）精确无遗漏且不破坏既有 `SqAllJob` 等非过滤合并测试。
3. **衔接 `O-01` 与 `O-03`、清理 `M-02` 收口条件并校准估算 `C`**：明确 `M-02 Step 2.2` 在移除旧动态视图状态机并收口测试后的全部验收命令与预期，按实测校准 `C`（原 `22`，当前已用 `20` 圈；`design-r1` 再设计不另计圈，随后 1 次复评 + 1 圈 `M-02` 收口 + 2–3 圈 `M-03` 预计校准至 `24–25`）并重新提请运行期独立评审复核 `diff design-r1`。



## [Cycle 21 运行期复评（design-r1 复核）] 独立评审结论：`继续`

### 1. 上轮预期核对、`diff design-r1` 审计与主 agent 合规核查
- **上一轮预期核对（`[Reentry r1 / design-r1]` 主 agent 派发预期）**：
  - 预期 1（运行期独立评审执行 `diff design-r1` 核验 `B-03` 修正与最小实验，若成立则以 `继续` 确认校准 `C`、更新状态头 `next-step: M-02 Step 2.2` 并写入 Cycle 22 验收预期）：**命中**（本轮亲自执行 `diff design-r1`、独立复查 `EntityToTableMap` / `ERStorage` / `DerivedFieldGuard` / `Scheduler` / `ScopedSequenceHandle` 全链路源码与 `check_q04_gates.mjs`，确认 `B-03` 闭合成立，经 `snapshot review-c20` 正式确认 `C = 25`、推进 `cycle: 21/25`、`next-step: M-02 Step 2.2` 并同步更新验收记录）。
- **主 agent `design-r1` 协议合规核查**：
  - 修改前已正确留存快照 `docs/axiom-computations-full/evidence/snapshots/design-r1/`；`diff design-r1` 证实仅修订了受 `B-03` 影响的 `D-05`、`R-04`、§6 `M-02`/`M-03` 与 §7，零改动已完成 `M-01` 及仍成立的 `D-01..D-04, D-06..D-07`；
  - 严守主 agent 不写产品代码红线（`git status` 仅见 `docs/axiom-computations-full/` 文档与快照；零未清理临时文件）；
  - 未越权自改状态头 `C` / `cycle` / `status`，规范提请独立评审确认后落盘；
  - 已在隔离克隆完成双后端最小验证实验并留存日志 `docs/axiom-computations-full/evidence/r1/d05_redesign_taxonomy_experiment.log`（`native 2/2`、`js 2/2`）。

### 2. `B-03` 闭合与 `design-r1` 方案的独立源码核验
本轮不轻信文字结论，亲自逐行核查冻结层与 `src/computations/` 源码，并对 `D-05` 全部关键主张进行端到端核实：
1. **门禁与上游主干核实**：
   - 亲跑 `node docs/axiom-computations-full/reference/check_q04_gates.mjs .` 退出码 `0`（`discovered=8`、`passed=10/10`、`failed=0`、`unknown=0`、`medianPkgMs=10.05ms`、`writeBoundary.violations=[]`、`orphanDbsForWorktree=[]`、`totalAxiomTestDbs=0`）。
   - `git fetch origin && git log --oneline HEAD..origin/main` 为空（`origin/main` 仍停留在已合入本分支的 `f70192e`，零上游漂移）。
2. **单一权威宿主分类 `is_dynamic_reenterable_view_host(tm, host_entity)` 完备性核实**：
   - 逐行核查 `src/storage/table_map.mbt:588-622,972-1049,1123-1231,1401-1549,1580-1678,1745-2135,2447-2535`：
     - **普通物理 `Entity` / `Relation`**（含 `Transform` 派生实体/关系）：`tm.get_view(host_entity) == None` → 判为允许（注：因 `ScopedSequence` 必挂于属性，宿主关系 `properties.length() > 0` 在 `table_map` 中一律编译为 `JoinTable`，而 `RefScope` 点路径可跨越 `JoinTable` 与 `InlineForeignKey`）；
     - **`MergedEntity` / `MergedRelation` 具体输入**（即便所属合并组含过滤兄弟输入）：`tm.get_merged_entity_input(host_entity) is Some(_)` 或 `tm.get_merged_relation_input(host_entity) is Some(_)` → 判为允许；
     - **纯具体输入顶层 `MergedEntity` / `MergedRelation`**（如 `SqAllJob`、`PureAllRel`）：`grp.has_filtered_input == false`、`phys_name == top_name`、`tm.get_view(host_entity) == None` → 判为允许；
     - **纯具体输入嵌套 `MergedEntity` / `MergedRelation`**（如 `PureMid`、`PureMidRel`，即便嵌套于含过滤输入的外层合并组内）：`v.kind == ViewKind::MergedEntity | ViewKind::MergedRelation` 且 `v.resolved_match_exp` 仅由不可变判别列 `"__type"` 的 `Eq`/`In`/`Or`/`And` 构成（`match_exp_is_pure_discriminator == true`）→ 判为允许；
     - **全部动态可重入 / 过滤视图**：任意 1 级/多级/`BoolExp::True`/`BoolExp::False`/基于 `Merged*` 或具体合并输入的 `FilteredEntity` / `FilteredRelation`（`v.kind == FilteredEntity | FilteredRelation` 且非具体合并输入），以及包含任意过滤输入的 `MergedEntity` / `MergedRelation`（含 `BoolExp::True` → `MatchExp::All`、`BoolExp::False` → `MatchExp::Not(MatchExp::All)`，均使 `match_exp_is_pure_discriminator == false`）→ 100% 统一在构造期（`from_table_map` 当 `table_map is Some(tm)`）与运行期（`compute_full`、`resolve_target_ids` 入口、`apply_event` 入口）抛 `RuntimeError::ComputationFailed`（绝不抛 `Unsupported`，严格保 `REQ-07` 零 `Unsupported`）。
3. **允许宿主的不可变性、事件路由、写回与 `DerivedFieldGuard` 端到端核实**：
   - **判别列 `"__type"` 不可变**：`src/core/schema.mbt:335` 禁止用户声明 `"__type"` 属性；`src/storage/er_storage.mbt:558,1986,3028` 与 `src/storage/relation_writes.mbt:41,622` 严禁在实体与关系写入/更新中设置或修改 `"__type"`。因此全部允许宿主的成员身份在创建后永久不可变，`Update` 永不引发离开/重入，每次 `Create` 必为真实物理新插。
   - **嵌套纯合并视图事件与写回畅通**：`src/storage/table_map.mbt:170-178`（`is_entity_view` / `is_relation_view` 均含 `MergedEntity`/`MergedRelation`）、`src/storage/filtered_views.mbt:1616,1710`（`emit_creation_view_events_in_tx` / `emit_creation_join_rel_view_events_in_tx`）与 `src/storage/er_storage.mbt:722-735,3196-3209` 证实创建具体输入时同步发射 `PureMid`/`PureMidRel` 与顶层 `SqAllJob`/`PureAllRel` 的 `Create` 事件；`src/storage/er_storage.mbt:1944-1975` 与 `src/storage/relation_writes.mbt:490-549` 证实 `apply_computation_output` 的 `update_in_tx` / `update_relation_by_id_in_tx` 允许更新抽象合并视图，且 `table_map.mbt:1245-1267,1429-1443,1813-1835,2010-2024` 已将 `PureMid`/`PureMidRel` 属性纳入具体输入 `writable_properties` 通过反污染校验；`src/runtime/protocol.mbt:441-470` 证实 `DerivedFieldGuard` 已将 `SqAllJob`/`PureMid`/`PureAllRel`/`PureMidRel` 派生字段完整传播至全部具体输入；`src/runtime/scheduler.mbt:59-74,110-244` 证实 `event_dep_sources = [host_entity]` 零兄弟伪循环。
   - **`Case X1` 与公共 `.mbti` 零破坏核实**：在全部允许宿主上，单 `Action` 内 `delete_fact` + 同 ID `create_fact` 经 Phase A 分配新号、Phase B 跳过 `Delete` 与空 `Create`，彻底摆脱视图标记冲突；核查 `src/computations/pkg.generated.mbti:147-152` 证实删除 `ViewPhaseAState` / `ViewPhaseANote` / `view_delete_sources` / `view_base_is_relation` 零公共接口破坏；全包 `grep tx_id` 证实仅 `src/computations/scoped_sequence.mbt` 存在持久化 `tx_id` 依赖。
4. **核心目标与固定约束 1 核实**：
   - `design-r1` 零放宽三条核心目标与 `REQ-01..REQ-11`（Task 与 `interaqt` 均从未要求动态可重入过滤视图挂载 `ScopedSequence`，条件过滤正道即基实体 + `ScopedSequenceSpec.match_exp`）；`D-01`（零 Handle 内存事务状态）、`REQ-07`（零 `Unsupported`）、`REQ-10`（独占写边界与零孤儿库）全部 100% 保持，上游运行时缺口完整登记于 `O-01` 与 `O-03`。

### 3. 「复评与停止」两问裁决与出口选择
- **问题 1：经 `design-r1` 修订后的完成条件是否能以有界的工作达成？**
  - **是。** `B-03` 经源码核验彻底闭合；`M-02 Step 2.2` 收口转化为确定、干净的减法与边界固化工作（净删 `scoped_sequence.mbt` 约 600 行脆性视图状态机与 `tx_id()` 持久化层、落地单一权威 `is_dynamic_reenterable_view_host` 双入口 `ComputationFailed` 守卫、替换旧视图状态机测试为 11 类宿主拓扑 + `Case X1` + 跨进程重启 + `SAVEPOINT` + 坏真值回归），**1 圈即可闭合 `M-02`（Cycle 22）**；随后 `M-03` 复用 `M-01`/`M-02` 预言机底座在 `2–3` 圈内（Cycles 23–25）完成双轨模糊套件与 PR 合入。
- **问题 2：按修订后方案继续推进，是否仍是达成任务目标的合理投入？**
  - **是。** 全任务 ~80% 已验证资产稳固落盘（`M-01` 已完成、`12/12` 算子落地、`12/18` 契约绿、`238/238` CI 绿、`D-01` 机检绿、`HEAD..origin/main` 为空、全部硬预算 `0/0`），剩余 `3–4` 圈（预计活动墙钟 `~2–2.5 h`）投入高度有界，无圈数/墙钟硬上限，交付完整 Q-04 价值显著。
- **结论**：**`继续`**。已存快照 `review-c20`，正式确认设计 §6/§7 `C = 25`（保留完整历史 `8 -> 12 -> 16 -> 20 -> 22 -> 25`），经 `cycle.mjs` 推进状态头为 `cycle: 21/25`、`next-step: M-02 Step 2.2`，并在 `axiom-computations-full-acceptance.md` 写入 `M-02 Step 2.2`（Cycle 22，须起全新工作者）的验收口径、刚性核对点 2、可二元判定预期与预计投入。
