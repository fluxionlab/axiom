# 设计评审账本

跨轮追加，不覆盖。类别：blocking（阻塞）、note（注意事项）、out-of-scope（范围外）。状态：open、closed、rebutted、note。

| id | 轮次 | 类别 | 攻击对象 | 后果或内容 | 状态 | 处置说明 |
|---|---|---|---|---|---|---|
| B-01 | d0 | blocking | D-02 第5条 & R-02（RelationQuery 结构与立项验证） | D-02 第5条规定 RelationQuery 新增 relations~ : Array[RelationQuery] = []，在 MoonBit 中 Array 为可变容器构成直接自引用可变循环，违反 AGENTS.md #4（Perceus 原生零环约束）与 REQ-03。独立评审在临时副本复现后运行 reference/check_q03_gates.mjs 立即失败（exit=1，PERCEUS_MUTABLE_CYCLE: RelationQueryTestProbe -> RelationQueryTestProbe via field 'relations'）。R-02 在 d0 仅验证了 RelatedRecord Arena 而遗漏 RelationQuery，未完成该关键主张验证即标已退休。后果：与项目权威规则冲突并在 M-01 被门禁阻断，导致多级 AttributeQuery 公共接口与 src/storage/.mbti 跨里程碑返工。同类检查范围：D-02 在 src/storage/types.mbt 引入的全部查询与水合类型（RelationQuery、AttributeQuery、RelatedRecord、HydratedNode、HydratedNodeLinks、MatchExp），修订后须全部经 check_q03_gates.mjs 真实正向验证再退休 R-02。 | open | |
| B-02 | d0 | blocking | D-04 第4条 & D-06 第2条（ComputationSourceMap 视图拓扑与下游 Q-04 冻结接口） | 核查 src/runtime/scheduler.mbt（L41-103、L181-230、L406-408、L693-736）与 src/runtime/controller.mbt（L510-524、L1476-1552）发现三处同源的 runtime 调度/写入口缺口：(1) ComputationSourceMap::build(handles) 不感知 Schema/EntityToTableMap 的 Filtered*/Merged* 视图依赖，仅按 target 与 data_dep_sources 字面匹配；当视图下游计算 C2 在拓扑序中排在基础/跨实体生产者 C1 之前时，Scheduler::propagate 调用 route_event(em, rank+1, ...) 因 topo_rank[C2] < rank+1 会静默丢弃视图级联事件导致不收敛；(2) Scheduler::propagate Phase A（L693-736）初始化新创建记录派生属性时仍固定调 storage.find_one_in_tx，D-06 第2条遗漏了对 Relation 目标的路由；(3) Controller、ActionWriteContext 与 BusinessTransactionScope 均缺少经 DerivedFieldGuard + Scheduler::propagate 传播的 update_relation 事务写入口，M-02（FilteredRelation 属性变更级联 Count）与 Q-04（WeightedSummation 等关系属性更新）无法驱动调度器。后果：核心目标 2（REQ-05 视图级联与 REQ-10 下游冻结接口）在通用拓扑顺序与关系属性更新路径上不可达，且下游并行 worktree Q-04（独占 src/computations/**，明确要求覆盖 Filtered 视图套聚合与 Transform 派生实体再聚合）严禁修改 src/runtime/，将直接阻断 Q-04 并引发跨任务返工。同类检查范围：src/runtime/scheduler.mbt 全部读写 ComputationTarget::Property 路径（initialize_all、read_target_current_value、apply_computation_output、propagate Phase A）、ComputationSourceMap 全部四类视图（FilteredEntity/FilteredRelation/MergedEntity/MergedRelation 含跨实体谓词）到基础生产者的拓扑依赖边，以及 Controller/ActionWriteContext/BusinessTransactionScope 关系写入口。 | open | |
| N-01 | d0 | note | D-05（MergedRelation STI 唯一约束与非公共列可空性） | 现有 sql_compiler.mbt L296-302 对所有 JoinTable 生成 UNIQUE(source_id, target_id)，而 MergedRelation STI 表允许同一 (source_id, target_id) 属于不同具体输入关系（如 UserLikesPost 与 UserBookmarksPost），STI 连接表唯一键应纳入 __type（(source_id, target_id, __type)）；同时 STI 物理表中非公共 input 专属列应物理可空而在具体 input 写路径校验非空。 | note | |
| N-02 | d0 | note | D-03 & D-06（Controller::new 可选透传 property_types） | Controller::new 当前直接调用 ERStorage::new(schema, driver.dialect())；建议顺带增加可选默认参数 property_types~ : @storage.PropertyTypeRegistry = @storage.PropertyTypeRegistry::empty()（向后兼容），便于下游 Q-07/Q-08 经 Controller 注入自定义 PropertyType 编解码器。 | note | |
| N-03 | d0 | note | 第6节圈计划（match_semantics_fuzz 归属 M-03） | Task 准入分类段曾提及首里程碑跑通 match_semantics_fuzz，设计将其整体置于 M-03。因 REQ-07 要求 match_semantics_fuzz 覆盖 M-02 才建成的 FilteredEntity 根，置于 M-03 避免拆分返工是合理的；可在圈计划中简注该组织理由。 | note | |

## [Design Round 0] 独立评审结论：`需要修订`

- **四条件逐项核验**：
  1. **无未反驳的阻塞问题**：**未满足**。存在 2 项带源码/实验复现证据的阻塞问题（`B-01`、`B-02`），另记 3 项非阻塞注意事项（`N-01`..`N-03`）。
  2. **核心目标契约与编号要求确立方式齐全**：**满足**。全部 3 份核心目标契约字段完整、残余容忍与 Task「价值判断」一致；`REQ-01..REQ-11` 均有明确的可执行确立方式。
  3. **真实切片运行、单位成本与估算/硬预算分离**：**满足**。独立评审实测 `check_q03_gates.mjs`（`passed=7, failed=0, unknown=0, medianPkgMs=7.58ms, pgMs=51.24ms`）与 `check_q03_contracts.mjs --contract all`（`0/18`, `native 63/63 (1277.78ms)`, `js 63/63 (883.96ms)`, `unitMsPerCell=120.10ms`）与设计记录吻合；估算参考 `Q-02` 实测值并标注核对点，硬预算与估算分离。
  4. **风险清单消除方式、立项期义务退休与首里程碑竖切**：**部分未满足**。`R-01`、`R-03` 实测证据充分，`M-01` 为真实竖切片；但 `R-02` 仅验证了 `RelatedRecord` Arena 而漏验 `RelationQuery`，而 `D-02` 第 5 条引入的 `relations : Array[RelationQuery]` 经实测直接触发 `PERCEUS_MUTABLE_CYCLE`（见 `B-01`）。
- **结论**：`需要修订`（`design-round` 已推进至 `1/3`）。请主 agent 存 `design-d1` 快照后逐项处置 `B-01` 与 `B-02`（含对 `D-02` 全套查询/水合类型重跑 `check_q03_gates.mjs` 正向验证），完成后重新提请首次立项独立评审。
