# 续验 C 路第二次返工：对差异的独立判定（读提案之前）

读的提交：`427fe9b5` 的两份人口文件与 `17fc0742` 的差异，代码 M4 = `3292a25a`。没有打开 `lane-c-a3-r3/`。写之前看过 `a3_rows.py` 的开头、上一次的验收记录，与账本 N-276 对三处不同的概述，所以「有三处与卡片不同」不算独立得出；下面各组是自己的命令分出来的，成立与否由读码得出。

命令 `check120.py`，输出 `check120.txt`：恰 120 行，都只差第七栏；把下列各组还原，逐字节得到旧文。

| 组 | 行 | 在 M4 上 |
|---|---|---|
| P2 一句 | 98 | 成立。种类等于依据所引的规则分支，逐行由命令得出；每一种都有拒绝与接受的探针 |
| 「借给回调的上下文另能写的（…）」 | 19 | 成立。恰是依据写了借出上下文的行，种类恰是七种里余下的 |
| 「调度器写输出时另问的（…）」 | 10 | 9 行成立；**HX-109 不成立一处**，见下 |
| 宿主 A | 17 | 成立。通知只由内核做，应用自造的 handle 的输出交回应用，不通知，所以不必写那一种情形 |
| 宿主 B | 22 | 两种情形都成立 |
| 宿主 C | 2 | 成立。同一行里内部状态的宿主在前面写过，「同上」指得到；行由计算的 id、名字、宿主三样定，id 在前面写了取自属主 |
| 四样，9 行的一种 | HX-232 至 HX-240 | 成立 |
| 四样，5 行的一种 | HX-241 至 HX-245 | 多出的短句**不成立**，见下；其余成立 |
| 删「只」 | 15 | 恰少一个字 |

## 依据

- **调度器问哪些。** `apply_computation_output`（`src/runtime/scheduler.mbt:1551`）只问两种：`GlobalValue`（`:1624`），`RecordColumns`（`:1440`，硬删除也经它）。目标是实体或关系时，交回的值不写。`AsyncScheduled` 与 `Async` 只由 `AsyncComputationHandle` 与 `CustomHandle` 交出，所以这 10 行的 handle 不会走到把上下文借给钩子的那一处，没有漏写的种类。
- **HX-109。** `ScopedSequenceHandle` 只能装在 `Property` 上：`from_table_map`（`src/computations/scoped_sequence.mbt:158`）对别的目标抛错；工厂报出的目标与声明的不同，解析也抛错（`src/runtime/protocol.mbt:1909`）。它的输出永远问不到 `GlobalValue`。其余 9 行的构造函数不限目标，`Global` 上走得到。
- **宿主。** 内核调 `compute_full` 的地方逐个读过：`scheduler.mbt:1744`、`:1790`、`:1969`、`:2026` 与迁移的 `keyset_batch.mbt:1698`、`recompute_executor.mbt:4154` 给读到的行的 id；`:2246`、`:2267`、`:2299`、`:2323` 给 `resolve_target_ids` 交回的。没有第三种来处。成批的一条路（`:2185`）另通知一次，宿主是刚更新的行的 id，由 `UPDATE … RETURNING` 或先读的行得出，也是「内核读到的行的 id」。应用拿着上下文可以调自造 handle 的 `compute_full` 并给任何宿主。
- **没有改的 16 行。** `compute_incremental` 与 `apply_event` 共 10 行，内核给它们的宿主只来自 `resolve_target_ids`；`KeyedProjectionHandle`、`TransformHandle` 共 6 行，键里没有宿主（`src/storage/internal_state_key.mbt:38`）。TR-068 的计时器同前一类。理由成立。
- **四样。** TR-145 至 TR-162 是上下文的 18 个写方法，P1 都列 GUARDED，带能力的恰是 TR-147、TR-158。七种请求不算写多：`CustomHandle`、`RealDictionaryHandle` 等由公开的构造函数造，`PinnedHandle` 由公开的 `resolve_schema_handles` 交出，应用可以把任何属主的上下文转给它们的任何一个方法。`ProcessFence` 不必写：它只许可给没有属主的请求，不是计算的写。
- **HX-241 至 HX-245 的「被包的是内建 handle 时由它自己调；」。** 本行说的是同名方法。内建 handle 只在 `resolve_target_ids` 里调 TR-158（`src/computations/agg_common.mbt:2268`、`:2328`），只在 `compute_full`、`compute_incremental`、`apply_event` 里调 TR-147，`compute_batch_incremental` 里两个都不调（`count.mbt:352`、`summation.mbt:944` 只到 `atomic_delta_owned`）。所以 HX-244 上全不成立，其余四行各有一个不成立。

## 退回还是只删

两处代码都该如此。删去之后剩下的话为真，归类要用的都在：HX-109 仍写了 `RecordColumns`；五行仍写了到达的写声明与应用怎样到得了两个带能力的方法，内建 handle 的写已写明「归各 handle 的行」。所以都是只删。
