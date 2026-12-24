# An asynchronous computation that names no sources is left out

```escaped-defect
issue: #23
tier: full
mechanism: incremental-derivation
module: async_computations
lanes: facade-e2e, pg
status: closed
fix-commit: 39e78c20
```

登记行 `OOS-76`（`docs/write-surface-closure/write-surface-closure-review.md`）。不另开 issue。

## Escaped defect

- 症状：schema 里的绑定声明了依赖，引擎里的异步定义没写 `data_dep_sources`，这个计算就只在建行时算一次，来源改了不再排任务，不报错。
- 证据：绑定依赖宿主的 `text` 与来源行，改 `text`、建来源行，都没有新任务（两库）。
- 层：async_computations。
- 根因：依赖只取自定义那一份，而「没有写」在类型里就是空数组，和「有意不要依赖」分不开；定义与声明只核对目标与异步配置，不核对依赖。
- 最近的现有测试：`src/async_computations/async_freshness_and_orphan_test.mbt`，定义里都写了依赖。应负责的 lane：facade-e2e。
- 逃逸证明：它在修复前是 green。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：没有枚举「依赖写在哪一份里」。
- 依赖缺陷（仅 C2）：不适用。

## 修复

- `AsyncComputationDef::data_dep_sources` 改为可选。没有写的，照绑定声明的取全；写了的，照写的，写了较少的或写了空的都是有意收窄。
- 补全在 `AsyncComputationEngine::attach` 里做，声明的 id 本来也是在这里填进定义的。调度器拿到的依赖总是完整的一份，不用猜。
- 从声明求依赖的函数由 `src/computations` 下移到 `src/runtime/declared_sources.mbt`，入口是 `declared_data_dep_sources`。内置的 `Custom`、`Transform`、`KeyedProjection`（能声明成异步的就是这三种）与异步引擎用同一份，所以不要求应用登记计算的工厂。
- 绑定只声明了事件的，异步计算跟不了；定义又没写依赖时，`attach` 报 `AsyncError::InvalidConfiguration`，说明要在定义里写明。

第一次的修法（`2afe5501`）把空数组当成没有写，有意写空的也被补全；而且要从工厂造出的计算里反推依赖，没有登记工厂就拒绝。`39e78c20` 取代了它。

**类别普查。** 依赖有两份来源的只有异步计算；同步计算的依赖只取自绑定。

| 能声明成异步的计算 | 状态 |
|---|---|
| `Custom` | covered |
| `Transform` | covered |
| `KeyedProjection` | covered |

**red-first 证明**（两个修复前的提交，native 与 js）

在检出里放上 `39e78c20` 的 `src/async_sources_declared_or_named_test.mbt`，运行 `bash scripts/escape-proof.sh --target <t> src <ref>`。

| 测试 | `4603e093` | `3a90d3dc`（第一次的修法） | `39e78c20` |
|---|---|---|---|
| `a definition that leaves its sources out is run by all its binding declares` | red | green | green |
| `what a binding declares is known without a factory for its computation` | red | red | green |
| `a definition that writes fewer sources than are declared, or none, is run by those` | green | red | green |
| `a definition without sources is refused where its binding declares events only` | red | red | green |

最后一行在 `3a90d3dc` 上也拒绝，红在说法：那时把「只声明了事件」与「没有登记工厂」说成一件事，报错也晚到 `setup`。
