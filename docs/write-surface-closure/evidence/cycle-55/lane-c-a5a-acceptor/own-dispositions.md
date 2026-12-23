# 独立裁定 · 第 55 圈 C 路 A5 第一部分（13 行）

写于读工作者的依据、`classified.d/c55-a5a.py`、`proposal.md` 与证据之前。读过的：代码 `8efac751`；`population.md` 取起点 `8f2cb097`，这 13 行在那里都是「未归类」。写之前另外看到的有三样：派发文字、几个提交的标题（其中一条提到 OV-001 的字典列）与文件统计、附录 H 里 SC-005 一行的暂定类别（取行名之外的一次 `grep` 带出来的）。

位置都在 `8efac751` 上。

## 共用的事实

- **应用输出只有两处**：运行期 `apply_computation_output`（`src/runtime/scheduler.mbt:1521`），迁移 `apply_migration_computation_output_in_tx`（`src/migration/recompute_executor.mbt:2646`）。两处都先取走这次调用经上下文记下的事件，再按变体决定框架自己写什么。
- **写之前问规则**：运行期经 `authorize_output_write`，迁移经 `authorize_rebuild_write`，都到 `authorize_computation_write`。属主来自钉住的 handle 或 schema 的绑定。
- **`Value`、`RecordPatch`、`Mutations` 三种**在运行期还通知异步钩子。引擎的钩子删去本计算任务表里 `pending`、`success` 的行：表由准入过的声明定，行由宿主 id 定，目标是 `Global`、`Entity`、`Relation` 时是全表的这两种状态。应用自己的钩子在这里收到事务连接，是 OOS-03。
- **引擎的异步计算不经迁移的 `compute_full`**：清单标为异步的绑定，在两条迁移路径上都交给迁移处理器（`src/migration/recompute_executor.mbt:3657`、`src/migration/keyset_batch.mbt:985`）。反例要留意：`AsyncComputationHandle::new` 是公开的，应用可以从工厂为**没有标异步**的绑定交回它，那时 `AsyncComputeOutcome` 的各变体在迁移里也会走到，写仍过同一条规则。

## 逐行

| 行 | 归类 | 处置 | 前提 | 主要理由 |
|---|---|---|---|---|
| OV-001 | 由声明驱动的框架写 | 不关闭 | 不带 | 只写目标本身：`Global(key)` 写 `_RealDictionary_` 的一行，`Property` 与只有一列的 `Properties` 写宿主行的那一列；这一列是 `_isDeleted_` 且值为真时删行。`Entity`、`Relation` 不写，多列的 `Properties` 运行期报错。迁移对 `Properties` 一律不写。哪一项由绑定定，值由计算给。先问规则 |
| OV-003 | 本项关闭 | 删除（D-13 (iii) (I2) 点名载荷） | 不带 | 行名里的事件载荷已从 `.mbti` 消失，只剩不带载荷的标记。标记不使内核写事实，运行期只触发任务表作废，迁移什么都不写。若不按「删除」写而按剩下的标记裁，归「由声明驱动的框架写」也说得通；两种取法要有一句理由 |
| OV-004 | 由声明驱动的框架写 | 不关闭 | 不带 | 运行期不写。**迁移不是空的**：属性接管并回填时（`Lookup` 除外）`Skip` 把目标的列写成 `Null`（`src/migration/recompute_executor.mbt:2660`–`:2687`），列取自声明，先问规则 |
| OV-007 | 由声明驱动的框架写 | 不关闭 | 不带 | 原样转成 `Value`（`src/async_computations/handle.mbt:302`），写集同 OV-001 的运行期一支。是转发行 |
| OV-008 | 由声明驱动的框架写 | 不关闭 | 不带 | 目标必须是 `Entity`，否则报错。删去该实体的全部行，再逐行建；实体名取自目标，列由计算给，逐次过规则（外键列与别的声明所有的列被拒）。经上下文的 `delete_owned_entity`、`create_owned_entity`。另有任务表作废。生命周期后果引附录 F SW-027 与 S2 `insert_entity_row_in_tx` |
| OV-009 | 由声明驱动的框架写 | 不关闭 | 不带 | 同上，目标必须是 `Relation`；逐条删、逐条建连接，两端 id 由计算给。引 SW-029 与 S2 `insert_relation_link_in_tx`。与 OV-008 的事实不同（对象、方法、附录 F 的行），是否孪生要看文字 |
| OV-010 | 同 OV-003 | 删除（同一条决定） | 不带 | 载荷删去；标记转成 `Mutations` |
| OV-013 | 由声明驱动的框架写 | 不关闭 | 不带 | 转成 `ComputationOutput::Skip`（`src/async_computations/handle.mbt:301`）。经引擎时框架不写；要写成「什么都不写」须说明迁移不到，或引 OV-004 |
| SC-001 | 由声明驱动的框架写 | 不关闭 | 不带 | 非测试代码里唯一的构造点（`src/runtime/controller.mbt:1882`），传入的只有 `resolve_schema_handles` 的结果。它自己不写，归调度器替这些 handle 写的类 |
| SC-002 | 由声明驱动的框架写 | 不关闭 | 不带 | `self.handles` 里有两种。经 `register_declared_handle` 的：目标上要有异步绑定，目标与 id 取自绑定。经 `register_handle` 的：目标取自报，只复制，不要求有绑定；这一种由能力参数关在模块之内。不写清第二种就不成立 |
| SC-003 | 由声明驱动的框架写 | 不关闭 | 不带 | 逐条绑定经工厂构造；`build_handle_from_binding` 核对自报的目标等于声明，状态机可以是声明与 spec 所列的子集；目标与 id 钉住 |
| SC-004 | 由声明驱动的框架写 | 不关闭 | 不带 | `src/async_computations/engine.mbt:165` 调的是不带能力的 `register_declared_computation`；解析时按 SC-002 的第一种核对，没有对应绑定即报错。同一目标两个定义时 id 相同，解析报重复 |
| SC-005 | 本项关闭 | 保留 | SC-026、SC-031 两行加闸，都已落地 | 见下 |

## SC-005 单独说明

位置是 `src/runtime/controller.mbt:1260`，在 `Controller::register_computation` 里，把调用方的能力参数转给 `register_handle`。

- 经这一处进来的 handle，目标取自报，可以没有绑定，所以「写集由声明定」不成立，不能归「由声明驱动的框架写」。
- D-11 (i) 点名的是两个符号，SC-031（所在的符号）与 SC-026（被调的符号），处置是加闸。SC-005 是位置，按「点名」的读法不写加闸。
- 所以取「本项关闭（处置：保留）」：它交出的写由那两行的关闭消除，两行在 `src/runtime/pkg.generated.mbti:445`、`:305` 都带 `@kernel.Cap`，契约 1 B (3a) 的条件成立。

## OV-006 能不能不等 OV-005

能。`FullRecomputeFallback` 自己不使内核写任何东西：在增量与事件两支里，调度器改调 `compute_full`，应用的是第二次的输出，那次输出是哪一种归它自己那一行。依据可以只说「第二次的输出照它的变体归各行」，这是引用，不是前提。不过要写明 `compute_full` 自己再交回它时，两处都什么也不写。

## 判断数

我的估计是 11 到 12：OV-003 与 OV-010 一组；OV-008 与 OV-009 是否一组看文字。

# 续：返工另裁的两行（OV-006、OV-017）

写于读返工的依据、提案与证据之前。写之前知道的：派发文字（卡片 3、4 照我的建议，OV-017 与 OV-003 同一条，OV-006 不等 OV-005），返工提交的标题与文件统计。代码仍是 `8efac751`。

| 行 | 归类 | 处置 | 前提 | 主要理由 |
|---|---|---|---|---|
| OV-006 | 由声明驱动的框架写 | 不关闭 | 不带 | 变体只带一段说明文字，给不出表、列、行与值。运行期在增量与事件两支收到它，改调同一个 handle、同一个上下文、同一个宿主的 `compute_full`（`src/runtime/scheduler.mbt:2280`、`:2304`），应用的是那次的输出，写归那一种的行。`compute_full` 自己交回它时，运行期与迁移都什么也不写（`src/runtime/scheduler.mbt:1535`、`src/migration/recompute_executor.mbt:2688`）。不写原因文字：它不进库 |
| OV-017 | 本项关闭 | 删除（D-13 (iii) (I2) 点名载荷） | 不带 | 载荷已从 `.mbti` 消失，只剩标记（`src/async_computations/pkg.generated.mbti:138`）。标记的去处有两个：`handle_async_return` 经 `apply_return_result_in_tx` 什么也不做（`src/async_computations/handle.mbt:214`）；立即得出结果的一支换成 `ComputationOutput::Mutations`（`:341`），归 OV-003。传播的事件取自上下文记下的写，不取自变体。任务标为已应用是 TR-013 的写，与变体无关 |

反例要留意：依据若说 OV-017「只有一处」，漏了 `Resolved` 一支；OV-006 若说「另算的那一种不会再是它自己」，不成立。
