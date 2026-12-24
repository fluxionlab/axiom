# A computation of several columns is not run when what it depends on changes

```escaped-defect
issue: #23
tier: full
mechanism: incremental-derivation
module: computations, async_computations, core
lanes: facade-e2e, pg
status: closed
fix-commit: 4603e093
```

登记行 `OOS-28`、`OOS-32`、`OOS-48`（`docs/write-surface-closure/write-surface-closure-review.md`）。不另开 issue。

## Escaped defect

- 症状：目标是 `Properties` 时：
  1. 自定义计算在宿主行建好之后不随依赖重算，列里留着旧值；应用登记的解析宿主的函数不被调用；由事件驱动的不应用事件。
  2. 异步计算没有给 `resolve_target_ids` 时，依赖改了不排任务。
  3. 异步任务在宿主删除后不按 `orphan_policy` 处置，仍连着已不存在的行。
  4. 目标只列一列时，与单列的写法不同：任务交回 `Value` 报 `Unsupported`，`use_last_value` 给的不是那一列的值。
- 证据：同一个计算，目标是一列与两列，各走一遍同样的步骤，记下每一步为哪些宿主运行。一列的每步都有，两列的只在建行时有（两库、native 与 js）。
- 层：computations 与 async_computations。
- 根因：「这个计算写在宿主的列上」在几处各判断一次，都只匹配 `Property`；`Properties` 落进「没有宿主」的分支，返回空。
- 最近的现有测试：`src/computations/realtime_dict_custom_contract_test.mbt`、`src/async_computations/async_freshness_and_orphan_test.mbt`，目标都是单列。应负责的 lane：facade-e2e。
- 逃逸证明：两个文件在修复前是 green。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：没有枚举「目标的写法」这一维。
- 依赖缺陷（仅 C2）：不适用。

## 修复

- `ComputationTarget::host_columns()` 是「写在哪个记录的哪些列上」的唯一定义，单列与多列走同一段代码。
- 自己的列都改了、别的没改的事件，不使计算再跑一次；这个判断也按全部目标列来做。
- `use_last_value` 要一个值，两列以上没有，`Schema::compile` 报 `InvalidComputation`。以前收下，运行时给空值。

**类别普查。** 按目标种类决定宿主的位置：

| 位置 | 状态 |
|---|---|
| `custom.mbt` 的 `resolve_target_ids`（按数据、按事件、应用的解析函数） | covered |
| `keyed_projection.mbt`、`transform.mbt`、`deps_common.mbt` 的依赖路径 | 同一个定义；这几种计算没有多列目标 |
| `handle.mbt` 的 `plan_incremental`、`resolve_target_ids` | covered |
| `engine.mbt` 的宿主索引与孤儿检查 | covered |
| `scheduler.mbt` 的 `read_target_current_value` | covered（只列一列）；两列以上编译时拒绝 |
| `src/migration/` | 不归本项；目标是一组列时另有登记行 `OOS-68` |

**red-first 证明**（修复前 `5a4e483b`，修复后 `4603e093`，native 与 js）

在 `5a4e483b` 的检出里放上 `4603e093` 的这个测试文件，运行 `bash scripts/escape-proof.sh --target <t> src 5a4e483b`。整个包不能一起放过去：别的测试文件用到这次新增的接口，旧代码上编译不过。

| `src/several_columns_recomputed_test.mbt` 的测试 | `5a4e483b` | `4603e093` |
|---|---|---|
| `a custom computation of several columns follows its host and its sources` | red | green |
| `a custom computation of several columns runs for the hosts its resolver names` | red | green |
| `a custom computation of several columns applies its events` | red | green |
| `an asynchronous computation of several columns follows its host and its sources` | red | green |
| `a task of several columns is applied without another, and goes with its host` | red | green |
| `one column is one value, listed or not: given by a task, and as the last value` | red | green |
| `several columns have no one last value, so a computation of them cannot ask for it` | red | green |
