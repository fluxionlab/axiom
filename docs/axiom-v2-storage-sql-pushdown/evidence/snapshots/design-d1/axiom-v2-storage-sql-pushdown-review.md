# 设计评审账本

跨轮追加，不覆盖。类别：blocking（阻塞）、note（注意事项）、out-of-scope（范围外）。状态：open、closed、rebutted、note。

| id | 轮次 | 类别 | 攻击对象 | 后果或内容 | 状态 | 处置说明 |
|---|---|---|---|---|---|---|
| BL-01 | d0 | blocking | D-03#1（ERStorage::update_in_tx_with_ledger盲集合UPDATE触发条件与old_record/changed_keys语义） | 与Task价值判断第4条（保持全仓既有测试套件向后兼容全绿）冲突，并涉及src/storage与src/runtime跨包公开接口返工。经源码核验，src/storage/storage_test.mbt:793-818、src/storage/query_and_property_type_test.mbt:2428-2457、src/storage/write_path_structural_fuzz_test.mbt:630,680与src/storage/driver_differential_fuzz_test.mbt:1491,1551在无计算/无视图的纯实体上直接调用ERStorage::update并断言old_record=Some(...)及精确去重后的changed_keys（不含未改动列）；此外src/runtime/v2_properties_and_routing_test.mbt:700-747通过ctrl.register_hook动态注册的RuntimeHook（以及动态ctrl.register_record_mutation_side_effect）不在静态schema.plan()中，却直接断言Update事件old_record.unwrap()有效。需在立项期明确盲更新边界与动态Hook/低层调用兼容性（如ERStorage接口契约或触发边界），同类检查范围覆盖src/storage与src/runtime全部Update路径及既有测试。 | open | |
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
