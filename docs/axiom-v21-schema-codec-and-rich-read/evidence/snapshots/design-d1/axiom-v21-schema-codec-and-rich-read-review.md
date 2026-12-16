# 设计评审账本

跨轮追加，不覆盖。类别：blocking（阻塞）、note（注意事项）、out-of-scope（范围外）。状态：open、closed、rebutted、note。

| id | 轮次 | 类别 | 攻击对象 | 后果或内容 | 状态 | 处置说明 |
|---|---|---|---|---|---|---|
| L-01 | d0 | blocking | C-02(B1人口与资格化)/D-03(第3与第5点)/R-03 | 实查全仓 src/**（不含测试与 .mbti）发现 exp_04 与 C-02 声明的 B1 人口（19 个文件）遗漏了 2 处含 _ => 通配符分支的关键生产文件（实际 HierarchyMatch + FieldRef 联合结构人口为 21 个代码文件），且 moon check --deny-warn 无法捕获这两处遗漏：(1) src/migration/dependency_graph.mbt:122-165（extract_bool_exp_atom_keys 按 JSON tag 匹配 HierarchyMatch/FieldRef，末尾 _ => ()），遗漏 Exists/NotExists 会导致迁移依赖图静默丢弃 host_property；(2) src/storage/filtered_views.mbt:167-356（compile_relation_match_exp_with_aliases 末尾 _ => match extract_single_atom_key(exp) { None => ("1 = 1", next_alias) }），D-03 第 3 点未对 FilteredRelation 拒收 Exists/NotExists，若未显式处理会被静默编译为恒真 1 = 1。同类检查范围：全仓全部处理 BoolExp/MatchExp 或其规范 JSON tag 且含 _ => 通配符分支的 2 处生产文件（其余 19 处已核实为穷尽匹配）。后果：违反概念 2 与评审条件 2（B1 人口漏项且自动检查存在静默放过盲区），实现期将导致迁移依赖图失真或 FilteredRelation 谓词静默恒真返工。要求：在 D-03、R-03、C-02 及 exp_04 中补齐上述 2 个文件至 B1 人口与明确处置（dependency_graph.mbt 增补 Exists/NotExists host_property 提取与单元测试；对 FilteredRelation 在 Schema::compile 显式拒收或在 filtered_views.mbt 显式编译/报错以消除静默 1 = 1）。 | open | |
| L-02 | d0 | note | D-02(第3点)/§1(代码现状事实1) | src/runtime/controller.mbt 的幂等成功重放返回点共有 4 处而非 2 处：除 claim_dispatch_idempotency_in_tx -> AlreadySucceeded（:3000-3013、:4019-4029）外，还包括顺序重放主路径 load_dispatch_idempotency_in_tx -> DispatchIdempotencyState::Succeeded（:2960-2973、:3982-3992）。建议 M-01-S2 抽取单一重放结果构造 helper 统一覆盖全部 4 处，避免主路径与竞态路径漂移。 | note | |
| L-03 | d0 | note | D-05(第3点)/D-06(第2点) | 两处实现期边界提示：(1) D-05 中 find_page(PageRequest::Offset(limit=0), include_total=true)（src/storage/rich_queries.mbt:1281）短路路径同样应校验 include_distance_as，并明确多条 OrderByExpr::Distance 行为与 Get 交互侧对 @secret/@secretPii 向量列的显式处置（注：Controller::find_records/find_one/find_page 基线不做响应脱敏）；(2) D-06 hydrate_equi_joins 对 IN 参数绑定与内存哈希分桶须经 encode_match_value_for_column 对齐 SQLite Decimal 标度并规范化逻辑值（如 Decimal.normalize() 与 SQLite 0/1 Bool）。 | note | |


## 立项评审 d=0 结论：需要修订

- **评审条件逐项核验**：
  1. **无未反驳阻塞问题**：未通过 — 存在 1 项阻塞问题 `L-01`（`open`）。另有 2 项非阻塞注意事项 `L-02`、`L-03`（`note`，不阻塞通过、不写入设计）。
  2. **验收契约与确立方式齐全且自动检查只承诺可独立判定性质**：未通过 — `C-02` 的 B1 人口漏列 `src/migration/dependency_graph.mbt` 与 `src/storage/filtered_views.mbt`，且这两处含 `_ =>` 通配符分支，无法被 `moon check --deny-warn` 独立判定（详见 `L-01`）。`C-01` 与 `C-03` 字段齐全，残余容忍度均为 `0`，与 Task 价值判断一致。
  3. **真实切片运行、单位成本、估算与硬预算**：通过 — `C-01`/`C-02`/`C-03` 均在真实切片运行（`evidence/d0/exp_01..04.txt`），单位成本取自本机基线 `bash scripts/ci.sh`（`2m28s`）与 Q-02 实测中位值，估算 `C = 6` 写明假设与核对点，硬预算（`USD 0`）与估算分开。
  4. **风险消除方式、立项期义务退休与首里程碑竖切**：通过 — `R-01`（PG 18 `pgvector 0.8.6` `hnsw.iterative_scan` 召回对照与双参数距离投影）与 `R-02`（SQLite + PG 18 `EXISTS + WITH RECURSIVE` 与复合元组 `IN` 语法）已在立项期用真实实验退休；`R-03..R-05` 均有明确消除方式与归属里程碑；`M-01` 为端到端竖切。
- **独立核查范围与已验证事实**：
  - 核实工作树基线 `fa73413ef57b2d117ffe70ebae57dd9bcbf9f69c`，全仓 `GetQueryOptions` 调用方均使用 `GetQueryOptions::new(...)`（零字面量构造破坏），`CheckConstraint` 使用 `ScalarExpr` 而非 `BoolExp`，Pass 4 `redacted_secret_columns` 已覆盖 `Secret` 与 `SecretPii`，`ERStorage::update` 已使用 `"UPDATE \"table\" AS \"t0\" ... WHERE "` 兼容 `Exists`/`NotExists`。
  - 实查全仓 `src/**`（不含测试与 `.mbti`）所有 `HierarchyMatch`、`FieldRef` 及规范 JSON `"tag"` 匹配点，确认真实 B1 人口为 `21` 个代码文件（含 `src/migration/dependency_graph.mbt` 与 `src/storage/filtered_views.mbt`），其中仅上述 2 处存在 `_ =>` 通配符盲区。
- **修订要求与状态更新**：状态头保持 `status: 立项中`，`design-round` 由 `0/3` 推进至 `1/3`。请主 agent 针对 `L-01` 修订 `D-03`、`R-03`、`C-02` 与 `evidence/d0/exp_04_b_population_and_unit_cost.txt` 后重新提交评审。
