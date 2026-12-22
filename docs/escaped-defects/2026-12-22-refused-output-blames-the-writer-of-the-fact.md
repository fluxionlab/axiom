# A row a computation returned with a column it may not write was reported as the caller's mistake

```escaped-defect
issue: #23
tier: full
mechanism: error-classification
module: computations, async_computations, runtime
lanes: facade-e2e, pg
status: closed
fix-commit: f037f721fbff2f66ba14451df01afdd8be8e265e
```

本条是写面关闭任务（`docs/write-surface-closure/`，下称「该任务」）的执行结论，对应设计 D-19「拒绝归属到谁」，在该任务 M-04 第 (6c) 步修复。同机制没有既有条目（`grep -l 'mechanism: error-classification' docs/escaped-defects/*.md`）。

修复与跟踪：按该任务价值判断 P-13，跟踪去向是该任务的设计与评审账本，不开 issue、不在 issue 上评论。

证据目录：`docs/write-surface-closure/evidence/cycle-53/lane-a/`，下面简写为 `E/`。

## Escaped defect

- 症状：
  1. 计算把行或连接交回框架去写，其中带了属于别的声明的列。写被拒绝，但引起计算的那次派发得到 `DerivedFieldWriteForbidden`，与它自己写了派生列时的错误相同；错误里没有计算的 id。列不存在时得到 `Storage(UnknownProperty)`，同样没有 id。返回补丁时早已报 `ComputationFailed`。
  2. 反过来，异步计算的回调自己经上下文写了不该写的列，拒绝被包成 `ComputationFailed`，实体与列名只剩错误类型的名字。
- 证据（测试输出）：`E/red/attribution-native.txt`、`-js.txt`。
- 层：computations（`src/computations/transform.mbt`、`src/computations/keyed_projection.mbt`）；async_computations（`src/async_computations/handle.mbt`）。
- 根因：「框架替计算写」与「计算自己写」经过同一组上下文方法，拒绝在方法里产生，只有替计算写的一方知道该归属给谁；转述只在调度器应用补丁的一处做过。
- 最近的现有测试（路径）：`src/computation_write_authorization_test.mbt` 的 `computation write authorization: a record patch with a column outside…`，断言返回的补丁报 `ComputationFailed`。应负责的 lane：facade-e2e。
- 逃逸证明：`bash scripts/escape-proof.sh --target native src ac33ea2 'computation write authorization: a record patch with a column outside*'` → `ESCAPE-PROOF: green`（`E/red/nearest-attribution-native.txt`）。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：归属只对「返回补丁」断言过，缺「由谁把输出写进去」这一维。异步一侧的三块当时照旧行为断言了 `DerivedFieldWriteForbidden`。
- 要补的覆盖：`src/output_attribution_test.mbt`，根包黑盒，两库，七个测试块。六条途径（数据轨与事件轨的 `Transform`、`KeyedProjection`、异步当场应用、异步经 `async_return` 当场得出、异步送达后应用）× 实体与关系 × 建行、改行、连接换端、`setup` 全量计算；列属于别的声明、列不存在；计算自己写时的拒绝；合法输出的对照。
- 类别普查（修复后）：框架替计算写的位置，都经 `@runtime.output_write_error` 一处转述。

  | 位置 | 写 |
  |---|---|
  | `src/runtime/scheduler.mbt` | 返回的补丁（本来已转述，改用同一个函数） |
  | `src/computations/transform.mbt` | 数据轨对齐的行与连接（建、改），事件轨的行与连接 |
  | `src/computations/keyed_projection.mbt` | 锁定后更新、按键写入、连接的建与改 |
  | `src/async_computations/handle.mbt` | 结果里的行与连接，当场应用与送达后应用共用 |
  | `src/migration/recompute_executor.mbt` | 本条的修复没有改。派给该任务同一步的另一路改用同一个函数，本条没有核对 |

  `Value` 写的总是目标自己的列，不会越出。
- red-first 证明：`bash scripts/escape-proof.sh --target <native|js> src ac33ea2 'output attribution*'` → 7 块里 6 块失败，`ESCAPE-PROOF: red [test-failure]`，通过的一块是合法输出的对照；修复后 7 块通过，native 与 js（`E/green/`）。7 块里有两块（连接换端、`setup` 全量计算）是修复之后补的。
- 既有测试：`src/computation_write_authorization_test.mbt` 三块断言异步返回的行，由 `refused(…)` 改为 `failed(doc_feed: …)`，设计点名解除锁定（该任务 `test-changes.md`）。
- 最小 schema 复现（下游报告时必填）：不适用（该任务的设计查出）。
- 依赖缺陷（仅 C2）：不适用。
