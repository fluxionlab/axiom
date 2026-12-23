# 绑定的 id 与视图在计划里的文本相同时，视图后面的计算不可达，隔离级被推低

```escaped-defect
issue: #23
tier: full
mechanism: plan-inference
module: core
lanes: compile
status: closed
fix-commit: 85f3f9ee7375cb84c1c1d1514b5f8bee25cafef1
```

本条是写面关闭任务（`docs/write-surface-closure/`，下称「该任务」）第 55 圈的执行结论，由 `2026-12-23-two-bindings-go-by-one-computation-id.md` 的类别普查查出。按该任务价值判断 P-13，不开 issue、不在 issue 上评论。

证据目录：`docs/write-surface-closure/evidence/cycle-55/lane-a-ids/`，下面简写为 `E/`。

## Escaped defect

- 症状：视图 `V` 过滤事件，计算 `count` 数 `V` 的行并要求 `Serializable`。另一条无关的绑定把 id 写成 `entity:V`，派发就以 `ReadCommitted` 运行，不报错。
- 证据：`E/probes/view-node-id.txt`（派发，两库，native 与 js），`E/plan-red-first.txt`。
- 后果：
  - 隔离级由 `Serializable` 变成 `ReadCommitted`，可达的计算由 `["count"]` 变成那条无关的绑定出现两次。交互与事件源都是这样，过滤与合并视图、实体与关系都是这样，与绑定的先后无关。
  - 计算没有漏跑：运行时按自己的订阅表派发，两次派发的计数是 1、2，与正常的一样。并发下会不会算错没有试。
  - 经过视图的一种环被接受。甲决定记录的行删不删（算 `_isDeleted_`），id 写成视图的文本；乙算同一记录的另一列，读该视图；甲又读乙的列。两条绑定写同一记录时没有直接的边（`src/core/compile.mbt:3371` 起），从甲到乙只经过视图，而「甲到视图」的边因文本相同被当成自己到自己，不记。实体与关系都是这样。
  - 乙写在别处（例如全局值）时，写基础记录的计算到读视图的计算另有一条直接的边，这种环修复前也被拒绝。
- 层：core（`src/core/compile.mbt` 的依赖图、`src/core/compiler_passes.mbt` 的可达推导）。
- 根因：图的节点以文本为标识，视图的 `entity:V` 与绑定可以任意写的 id 放在一起；按文本取节点时，后放进去的绑定盖掉视图。
- 修法：节点的标识改为带种类的值 `DepGraphKey`（实体视图、关系视图、绑定），`entity:V` 只用来显示。显式 id 写什么不受限制。计划的公开类型与接口文件不变。
- 最近的现有测试（路径）：`src/core/compiler_passes_test.mbt` 的 `Compiler Pass 6 & diagnostics…`，`src/core/open_schema_compile_test.mbt` 的 `Open Schema Theorem 2…`。
- 逃逸证明：两者在 `3f899534` 上都是 `ESCAPE-PROOF: green`，native 与 js（`E/plan-nearest.txt`）。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：视图与显式 id 分别有测试，没有「显式 id 等于视图的文本」这一格。
- 要补的覆盖：`src/core/plan_node_identity_test.mbt`（native、js、wasm-gc）：四种视图 × id 无关或等于视图的文本 × 绑定的先后，看隔离级、可达的计算与无环检查的结论。环有两种：乙写全局值，与乙写同一记录的另一列；后一种原来漏了，由验收补上。`topological_order` 里视图带种类的前缀、各出现一次，也有一个测试。另有一个测试把过滤与合并视图建在交互自己的事件实体上，那是另外两处查找（顾问工具指出原来没有走到，`81d5a5b3` 补上）。
- 类别普查：计划里以文本区分的其它地方。

  | 地方 | 结论 |
  |---|---|
  | 依赖图的节点、由事件与记录取起点、可达的计算 | covered：本条 |
  | `direct_subscriber_ids` 与非通配的订阅者：视图、绑定、`outbox:`、`external_process:`、`side_effect:` 合在一起去重 | 文本相同时少显示一项；读它们的代码只看有没有，不影响结论 |
  | `topological_order`（公开，文本） | 只有显示用；文本相同时出现两次 |
  | 派生列的属主表 | 键是目标，不是 id |

- red-first 证明：`bash scripts/escape-proof.sh src/core 3f899534 'a computation behind a view is reached*'` 与同一命令的 `'a computation behind a view of the events*'` → `red [test-failure]`，native、js、wasm-gc（`E/plan-red-first.txt`）；`85f3f9ee` 上通过（`E/green.txt`）。环的测试有两个：经过全局值的修复前后都通过，是对照；同一记录两列的 `'a cycle of two columns*'` 在 `5edd212c` 上三个目标都是 `red [test-failure]`（`E/plan-red-first-2.txt`）。
- 合法 schema 的计划不变：`src/core`、`src/storage` 与根包的测试编译出的 7,248 份计划，修复前后逐字相同（`E/plans-unchanged.txt`）。
- 变体（`E/plan-variants.txt`）：让实体视图或关系视图重新用绑定的标识，各自变红；只让事件实体上的两处查找用绑定的标识，新补的测试变红。都是 native 与 js。验收提出的两个（`E/plan-variants-2.txt`，三个目标）：判断「自己到自己」时改比文本，同一记录两列的环变红；显示视图时去掉种类的前缀，次序的测试变红。
- 最小 schema 复现（下游报告时必填）：不适用（普查查出）。
- 依赖缺陷（仅 C2）：不适用。
