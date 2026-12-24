# An asynchronous computation that names no sources is left out

```escaped-defect
issue: #23
tier: full
mechanism: incremental-derivation
module: runtime
lanes: facade-e2e, pg
status: closed
fix-commit: 2afe5501
```

登记行 `OOS-76`（`docs/write-surface-closure/write-surface-closure-review.md`）。不另开 issue。

## Escaped defect

- 症状：schema 里的绑定声明了依赖，引擎里的异步定义没写 `data_dep_sources`，这个计算就只在建行时算一次，来源改了不再排任务，不报错。
- 证据：绑定依赖宿主的 `text` 与来源行，改 `text`、建来源行，都没有新任务（两库）。
- 层：runtime。
- 根因：依赖只取自定义那一份；定义与声明只核对目标与异步配置，不核对依赖。
- 最近的现有测试：`src/async_computations/async_freshness_and_orphan_test.mbt`，定义里都写了依赖。应负责的 lane：facade-e2e。
- 逃逸证明：它在修复前是 green。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：没有枚举「依赖写在哪一份里」。
- 依赖缺陷（仅 C2）：不适用。

## 修复

- 定义没写依赖时，用绑定声明的。定义写了的，照定义。
- 绑定声明了依赖而内核取不出（只声明了事件，或没有登记工厂）时，`setup` 报 `RuntimeError::Unsupported`，说明要在定义里写明。测试是 `an asynchronous computation whose sources nobody names is refused at setup`（`ceeee5cc`，两库），这一支是新加的，修复前没有。

**类别普查。** 依赖有两份来源的只有异步计算；同步计算的依赖只取自绑定。

**red-first 证明**（修复前 `4603e093`，修复后 `2afe5501`，native 与 js）

在 `4603e093` 的检出里放上 `2afe5501` 的这个测试文件，运行 `bash scripts/escape-proof.sh --target <t> src 4603e093`。同一个文件里别的测试在两个提交上都是 green。

| `src/several_columns_recomputed_test.mbt` 的测试 | `4603e093` | `2afe5501` |
|---|---|---|
| `an asynchronous computation that names no sources follows those its binding declares` | red | green |
