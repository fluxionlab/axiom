# The application gets the engine's own array of target columns and widens what a delivered result may write

```escaped-defect
issue: #23
tier: full
mechanism: admission-policy
module: async_computations
lanes: contract, pg
status: closed
fix-commit: d558cda7
```

本条在写面关闭任务（`docs/write-surface-closure/`，下称「该任务」）M-04 第 (8) 步的裁定中读码查出，登记为该任务评审账本的 N-159，由红测试证实后修复。与两条既有的同族：`2026-12-22-async-definition-target-not-checked-against-schema.md` 让引擎在 `register` 时复制目标，只断开了与应用的定义的共用，没有看 handle 又把它交出去；`2026-12-23-values-handed-over-stay-the-applications.md` 是同一个道理（检查与使用之间输入可被改动），它断开的是钩子收到的目标。跟踪去向是该任务的设计与账本（价值判断 P-13），不开 issue、不在 issue 上评论。同机制的条目由 `grep -l 'mechanism: admission-policy' docs/escaped-defects/*.md` 列出，按缺陷协议第 5 节，合并时在 PR 描述里点出。

证据目录：`docs/write-surface-closure/evidence/cycle-55/lane-d/async-target/`，下面简写为 `E/`。

## Escaped defect

- 症状：异步计算的目标是 `Properties(Acct, ["name"])`。应用从自己留着的登记表取得引擎的 handle，向它要目标，往得到的数组里加一个不属于任何计算的列 `note`：
  1. 送达结果的中途加（引擎问时钟的时候）：`async_return` 里写 `note` 被放行，事实行的 `note` 被写下，不报错。
  2. 在这之前或之后加：引擎认为自己的定义与 schema 不符，此后每次送达、每次触发都报 `InvalidConfiguration` 或 `Unsupported`，任务不能再应用。
- 证据（测试输出）：`src/async_target_handed_out_test.mbt` 在 `4219524b` 上 2 个测试都失败，写着 `a1 - of parts`（第一行的 `note` 是计算写的）；对照是不加列，应报 `DerivedFieldWriteForbidden`，两库都如此。native 与 js 逐行相同（`E/red-first.txt`）。
- 层：async_computations（`src/async_computations/handle.mbt`、`engine.mbt`）。
- 根因：引擎条目里的目标同时用来与 schema 核对、组成属主、决定写到哪里，而 handle 与条目共用同一个列名数组，并把它原样交给任何来问的人。送达时先核对，再把没有复制的目标放进属主，到建上下文时才复制；中间调用应用的时钟与 driver。
- 最近的现有测试（路径）：
  - `src/async_computations/async_declared_target_test.mbt` 的 `the engine keeps its own copy of a definition's target`：改的是应用自己的定义，没有改 handle 交出的。
  - `src/runtime/computation_owner_pinning_test.mbt` 的 `computation owner pinning: the owner the kernel keeps does not change…`：同一个动作，但只看工厂做出、由 `PinnedHandle` 包着的 handle。
  - `src/hook_target_changed_test.mbt` 的 `what a hook does to the target it was given…`（两个）：改的是钩子收到的目标。
- 逃逸证明（escape-proof 命令与结果）：三处在 `4219524b` 上都是 `ESCAPE-PROOF: green`，native 与 js（`E/nearest-4219524b.txt`）。
- 逃逸类别与子类：B2 缺实例。
- 类别依据：「目标的数组与应用共用」这一维已经有测试，枚举的是收进的一处与钩子的一处，漏了交出的一处：登记表里的 handle。
- 要补的覆盖（层、推导方法、目标文件）：`src/async_target_handed_out_test.mbt`，两库。写的方式（送达、`compute`、`compute` 当场交出结果）× 加列的时刻（不加、之前、中途）；另一个测试看 handle 与造它的人、问它的人都不共用数组。逐处去掉复制的 4 个变体都被抓到（`E/variants.txt`）。
- 类别普查（修复后；B）：`ComputationHandle` 的全部实现与组成 `ComputationOwner` 的全部位置，由 `E/census.sh` 列出（`E/census.txt`）。

  | 位置 | 目标从哪里来 | 状态 |
  |---|---|---|
  | `AsyncComputationHandle`；`engine.mbt` 的 `handle_async_return` | 引擎的条目 | covered（本条的两个测试） |
  | `PinnedHandle` | 解析时复制，交出时再复制 | covered（`computation_owner_pinning_test.mbt`） |
  | 内置计算的 18 个 handle，由应用自己的工厂做出时 | 应用给的数组，原样交出 | covered by construction：调度器与迁移只用包着它的 `PinnedHandle`；探针 `E/own-handle-probe.txt` |
  | 应用自己写的 handle，经工厂或 `register_declared_computation` | 应用自己的数组 | 同上 |
  | `ComputationOwner::of_binding`、`of_sequence`、`declared_async_computation` | schema 的绑定，当时复制 | covered by construction |
  | `ComputationOwner::of_handle` 的六处（调度器三处、迁移三处） | 解析出来的 `PinnedHandle` | covered by construction |

- 修复：`AsyncComputationHandle::new` 复制收到的目标，`target()` 交出副本。没有在 `handle_async_return` 里另加复制：那只盖住一个读者。公开接口没有变化。
- red-first 证明（修复后；命令与结果）：测试先提交（`70a05b59`）。`bash scripts/escape-proof.sh --target <native|js> src 4219524b 'async target:*'` → `Total tests: 2, passed: 0, failed: 2`，`ESCAPE-PROOF: red [test-failure]`；`… src HEAD 'async target:*'` → `Total tests: 2, passed: 2`，`ESCAPE-PROOF: green`。整个包、runtime 包与根包的测试也通过（`docs/write-surface-closure/evidence/cycle-55/lane-d/full.txt`）。
- 跳过的验证：`ci.sh` 没有在这一路跑，由该任务的验收者在试合并上跑。
- 最小 schema 复现（下游报告时必填）：不适用（读码查出）。
- 依赖缺陷（仅 C2）：不适用。
