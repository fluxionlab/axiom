# 设计评审账本

跨轮追加，不覆盖。类别：blocking（阻塞）、note（注意事项）、out-of-scope（范围外）。状态：open、closed、rebutted、note。

| id | 轮次 | 类别 | 攻击对象 | 后果或内容 | 状态 | 处置说明 |
|---|---|---|---|---|---|---|
| BL-01 | d0 | blocking | D-03#1（ERStorage::update_in_tx_with_ledger盲集合UPDATE触发条件与old_record/changed_keys语义） | 与Task价值判断第4条（保持全仓既有测试套件向后兼容全绿）冲突，并涉及src/storage与src/runtime跨包公开接口返工。经源码核验，src/storage/storage_test.mbt:793-818、src/storage/query_and_property_type_test.mbt:2428-2457、src/storage/write_path_structural_fuzz_test.mbt:630,680与src/storage/driver_differential_fuzz_test.mbt:1491,1551在无计算/无视图的纯实体上直接调用ERStorage::update并断言old_record=Some(...)及精确去重后的changed_keys（不含未改动列）；此外src/runtime/v2_properties_and_routing_test.mbt:700-747通过ctrl.register_hook动态注册的RuntimeHook（以及动态ctrl.register_record_mutation_side_effect）不在静态schema.plan()中，却直接断言Update事件old_record.unwrap()有效。需在立项期明确盲更新边界与动态Hook/低层调用兼容性（如ERStorage接口契约或触发边界），同类检查范围覆盖src/storage与src/runtime全部Update路径及既有测试。 | closed | d1: 已修订D-03与R-06：在ERStorage::update/update_in_tx引入默认FullSnapshot的UpdateOldRecordPolicy（低层调用100%兼容既有old_record与精确changed_keys测试），在RuntimeHook新增默认返回true的requires_full_old_record方法，Controller综合静态plan、动态RuntimeHook/动态SideEffect/动态ComputationHandle自动推导PlanDriven与FullSnapshot边界，并经E-05实证三端UPDATE AS alias RETURNING无别名物理列语法。 |
| N-01 | d0 | note | D-03#1（SQLite UPDATE AS alias RETURNING语法） | 独立实测SQLite 3.54与Node 26 node:sqlite确认：UPDATE "T" AS "t0" SET ... WHERE "t0"."id" = ? RETURNING "id", "v"通过，而RETURNING中带表别名"t0"."id"会报no such column: t0.id；实现时盲更新RETURNING子句须输出无别名的物理列名。 | note | |
| N-02 | d0 | note | D-02#1,#4（KeyedProjection来源与migration命名单一权威） | KeyedProjectionSpec.key_properties自动物理唯一索引（idx_kp_*）应遍历schema.resolved_bindings()而非仅entity.computation以同时覆盖外部ComputationBinding；M-01.2同步适配src/migration/ddl_executor.mbt:84（ddl_bounded_index_name）时建议直接委托src/storage的readable_physical_identifier，消除双副本命名漂移。 | note | |
| N-03 | d0 | note | D-05#3（Retention::Cap无订阅者快路径与隐式_Interaction_过滤） | delete_beyond_cap_window_in_tx跳过ERStorage::delete_in_tx前须同时确认实体无入向FK/reliance级联关系、FilteredEntity视图、OutboxSpec、RecordMutationSideEffect及运行期动态RuntimeHook/AsyncTaskLifecycleHook；maintain_entity_retention(entity_names=Some(["_Interaction_"]))需兼容未显式列在schema.entities中的默认_Interaction_表（当前retention.mbt:505会报UnknownEntity）。 | note | |
| N-04 | d0 | note | D-07#2与D-09#2（显式声明_Interaction_与_DispatchIdempotency_主体关联） | 当schema.entities显式声明_Interaction_但未写result_ids_json属性时（如v2_runtime_contracts_test.mbt:566），EntityToTableMap::from_schema仍需为其自动补齐可空result_ids_json列；建议评估在_DispatchIdempotency_增加可空user_id列以便erase_subject可靠定位归属该主体的幂等缓存行。 | note | |
| N-05 | d0 | note | D-04#2、D-05#2、D-08（多方言边界细节） | compare_and_set_record_in_tx的expected_state/version/fence需携带(property_name, expected_value)二元组；aggregate中AVG(Decimal)需明确SQLite REAL与PG NUMERIC的缩放/舍入对账口径；@storageMode(ExternalBlobRef)标注在ScalarType::Bytes列上时，引用描述符宜以UTF-8 SqlValue::Bytes写入以兼容PG BYTEA。 | note | |

## 首次立项评审 d0 结论

- **结论**：**`需要修订`**（`design-round` 递增为 `1/3`，`status` 保持 `立项中`）。
- **四项评审条件核验**：
  1. **无未反驳阻塞问题（未通过）**：检出 `1` 项阻塞问题 `BL-01`（攻击对象：`D-03` #1；经实读源码核实，无条件对无计算/无视图实体走盲集合 `UPDATE` 并返回 `old_record=None` / 未去重 `changed_keys` 与 `src/storage/storage_test.mbt:793-818`、`src/storage/query_and_property_type_test.mbt:2428-2457`、`src/storage/write_path_structural_fuzz_test.mbt`、`src/storage/driver_differential_fuzz_test.mbt` 冲突，且漏掉运行期动态注册的 `RuntimeHook` / `register_record_mutation_side_effect` 导致 `src/runtime/v2_properties_and_routing_test.mbt:700-747` 崩溃，直接触及 Task「价值判断」第 4 条向后兼容约束与 `src/storage`/`src/runtime` 跨包接口契约）。另有 `5` 项非阻塞注意事项（`N-01..N-05`），不构成阻塞，不要求写入设计。
  2. **验收契约与编号要求确立方式（通过）**：全部 3 条核心目标对应 `C-01`、`C-02`、`C-03`，必备字段齐全，残余容忍与 Task「价值判断」一致；`REQ-01..REQ-07` 均有明确确立方式与决策映射。
  3. **真实切片运行、单位成本、估算与硬预算分离（通过）**：`C-01`/`C-02`/`C-03` 均在真实切片上运行并记录计数与测得单位成本（`evidence/d0/e03_contract_slices.txt` + `baseline_ci.txt`），未验证部分列为 `R-04..R-08`；`C = 10` 引用 `Q-01` 实测数据（经核对 `docs/axiom-v2-open-compiler-spine/retro.md` 吻合）并标明假设；硬预算（0 付费外部调用）与估算严格分开。
  4. **风险消除方式、立项期义务退休与首里程碑竖切（通过）**：`R-01..R-03` 经真实 PG 18.4 / SQLite / 源码普查实验退休（`evidence/d0/e02..e04`），`R-04..R-08` 均有明确消除方式与里程碑归属；`M-01` 为覆盖 `src/driver` + `src/storage` + `src/migration` 过渡兼容与 `C-01` 双库判定器的完整竖切片。
- **下一步要求**：主 agent 进入「再设计」（先 `snapshot design-d1`），针对 `BL-01` 修订 `D-03`（及必要的 `R-06` / 契约边界）并附证据关闭 `BL-01` 后重新提交立项评审。

## 首次立项评审 d1 结论

- **结论**：**`通过`**（`status: 立项中 -> 实现中`，`design-round: 1/3`，`next-step` 置为 `M-01.1`）。
- **上轮阻塞项复核（`diff design-d1`）**：
  - **`BL-01`（`closed` 复核通过）**：经核对 `diff design-d1` 与源码（`src/core/compiler_passes_test.mbt`、`src/runtime/protocol.mbt`、`src/runtime/controller.mbt`、`src/runtime/scheduler.mbt`、`src/storage/storage_test.mbt`、`src/runtime/v2_properties_and_routing_test.mbt`），确认：
    1. `ERStorage::update` / `update_in_tx` 新增带默认值 `UpdateOldRecordPolicy::FullSnapshot` 的可选标签参数，不破坏任何既有低层调用签名与 `old_record` / 精确 `changed_keys` 断言；
    2. `RuntimeHook` 新增默认方法 `requires_full_old_record(Self, String) -> Bool = _`（默认 `true`），沿用 `after_propagation_before_finalize` / `on_schedule_timer` 的既有 trait 默认实现模式，零破坏既有动态 Hook 测试，同时允许 `Q-04` `_Outbox_` 等静态纳入 Pass 3 的 Hook 覆写为 `false`；
    3. `Controller::effective_update_old_record_policy` 覆盖 `Controller::update_fact`、`ActionWriteContext::update_fact`、`BusinessTransactionScope::update_fact` 及 `Scheduler` 更新路径，并对动态 `RuntimeHook`、动态 `RecordMutationSideEffect`、动态 `ComputationHandle` 显式回落 `FullSnapshot`；
    4. Pass 3 已在 `src/core/compiler_passes.mbt` 静态汇总编译期计算、`OutboxSpec` 与 `schema.side_effects` 的 `live_old_columns` / `requires_full_old_record_snapshot`；
    5. 实验 `E-05`（`evidence/d1/e05_update_alias_returning.txt`）证实 macOS `sqlite3`、Node 26 `node:sqlite` 与 PG 18.4 三端均原生支持 `UPDATE "T" AS "t0" SET ... WHERE "t0"."id" = ... RETURNING "id", ...`（无表别名物理列）。
- **四项评审条件核验**：
  1. **无未反驳阻塞问题（通过）**：`BL-01` 闭合有效；无新检出阻塞问题（`N-01..N-05` 仍为非阻塞注意事项）。
  2. **验收契约与编号要求确立方式（通过）**：`C-01`、`C-02`、`C-03` 字段齐全、残余容忍与 Task 一致，`REQ-01..REQ-07` 确立方式完整。
  3. **真实切片运行、单位成本、估算与硬预算分离（通过）**：`C-01`（0/10/0）、`C-02`（1/9/0）、`C-03`（0/7/0）均已实跑切片并测得单位成本，`C = 10` 依据 `Q-01` 实测值与假设，硬预算（0 付费外部调用）单独列明。
  4. **风险消除方式、立项期义务退休与首里程碑竖切（通过）**：`R-01..R-03` 已退休（3/8），`R-04..R-08` 各有明确消除方式与退休里程碑；`M-01` 为完整竖切片。
- **下一步**：状态头已置为 `status: 实现中`、`next-step: M-01.1`，验收记录已初始化 `M-01.1` 的「下一步要达成的结果」、预期与预计投入，可由主 agent 派发工作者进入第 1 圈实现。
