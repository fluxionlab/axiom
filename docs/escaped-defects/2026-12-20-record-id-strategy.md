# 记录 ID 只能是全局序列（证伪：应用可在创建数据里自带不可枚举 ID）

```escaped-defect
issue: #18
tier: capability
mechanism: capability-gap
module: storage
lanes: facade-e2e, doc-test
status: refuted
fix-commit: none
```

## 结论

- issue 评论（证伪与证据）：<https://github.com/fluxionlab/axiom/issues/18#issuecomment-7870295512>；先前撤回的设计说明：<https://github.com/fluxionlab/axiom/issues/18#issuecomment-7869893450>

issue 的说法是：「应用无法为对外暴露的实体选择不可枚举的 ID」。这一点不成立。

- 创建数据里带非空 Text `id` 时，存储层直接用它作为记录 ID（`src/storage/er_storage.mbt` 的 `create_in_tx`、`create_batch_in_tx`，`src/storage/concurrency_primitives.mbt` 的 `upsert_by_key_in_tx`、`ensure_record_by_key_in_tx`）。只有没带 `id` 时才分配 `rec_<全局序列>`。
- 这条路径从下列入口都可达：
  - 门面与处理器：`Controller::create_fact`、`ActionWriteContext::create_fact` / `create_facts_batch`；
  - 派生输出：`KeyedProjection` 和 `Transform` 的输出行。

## 证据

`src/explicit_record_id_facade_test.mbt` 用最小 schema 验证，SQLite 与 PostgreSQL × native 与 js 均通过。所有 ID 由应用提供：UUID 文本和带前缀的随机串。覆盖点：

- 处理器里的 `create_fact`、`create_facts_batch`、`create_relation`（n:n）；
- n:1 与 n:n 关系的双向水合；
- 关系路径 `Count`；
- 指针 `Lookup`，包括上游改名后的更新传播；
- `RecordStateMachine` 按 payload 里的应用 ID 定位记录并完成迁移；
- `KeyedProjection` 输出行自带 `id`，派生记录按该 ID 落库；
- `_Outbox_.record_id` 是应用 ID；
- `erase_subject` 按应用 ID 定位主体并假名化；
- 按 `id` 排序是字节序；
- 应用 ID 与自动生成的 `rec_<n>` 共存。

`ExternalProcess` 使用自带 ID 的情况，已有测试 `src/v21_erase_subject_rsm_ep_test.mbt` 覆盖（`u_e2e`、`job_e2e_1`）。

## 对内部 ID 假设的核对

- 只有 `parse_auto_id_num`、`scan_max_auto_id`、`observe_explicit_id_in_tx` 识别 `rec_<数字>`。它们的作用是让显式的 `rec_<n>` 推进序列，对其它文本不做任何处理。
- 其余按 `id` 排序的地方只把它当作确定性的文本全序兜底，PostgreSQL 上使用 `COLLATE "C"`。涉及的位置有：keyset 分页、extremum 的 `Min` / `Max` / `LatestBy`、`Lookup` 打破平局、迁移 keyset 回填。今天就已经是 `rec_10 < rec_9`。
- `_Outbox_` 和 `_ScheduledTrigger_` 有各自的内部自增主键。它们引用记录时用 `TEXT` 列，并且带记录名。

## 文档

`README.mbt.md` 第 7 节写明：

- 自动 ID 的来源与排序特性；
- 需要不可枚举 ID 时，在创建数据里传 `id`；
- 生成 ID 时要用密码学安全的随机源；
- ID 唯一性的范围（`MergedEntity` 各输入共表）；
- 避开 `rec_<数字>` 形状。

## 范围外

`DefaultValueSpec::NowMs` 与 `NamedGenerator` 可以声明，但普通写入路径不消费它们，只有迁移回填使用。这一点已在报告中单独列出，由协调者决定是否另建 issue。
