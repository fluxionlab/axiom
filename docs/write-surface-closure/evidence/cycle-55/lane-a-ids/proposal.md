# 两条绑定不再得到同一个计算 id；视图与绑定在计划里不再是同一个节点

A 路工作者，2026-12-23，第 55 圈。起点 `5edd212c`。两组分开判。

| 提交 | 组 | 内容 |
|---|---|---|
| `47f42413` | 一 | 红测试 |
| `3f899534` | 一 | 修复 |
| `1a9fafa3` | 二 | 红测试 |
| `85f3f9ee` | 二 | 修复 |
| `81d5a5b3` | 二 | 补一个测试：视图建在事件实体上（修复前红） |

## 一、计算 id（N-161，卡片 1）

台账：`docs/escaped-defects/2026-12-23-two-bindings-go-by-one-computation-id.md`。

- **改动**：换算移到 `ComputationBinding::computation_id`（`src/core/open_schema.mbt`），编译对它查重（`src/core/compile.mbt:2618` 起）。报 `DuplicateName(kind="ComputationBinding")`，名字一栏写出 id 与两边的目标，例如 `Acct.name (the computation id of both entity:Made and property:Acct.name)`。对 `b.id` 的查重与它的报错不变。
- **删去的代码**：`resolve_schema_handles` 与 `build_migration_manifest` 里各有一段按内联声明再走一遍的循环，自己拼缺省 id。`Schema` 只能由编译得到，内联声明都已展开成绑定，所以这两段走不到；留着就是换算的第二、第三处。
- **接口的变化**：
  - 新增 `@core.ComputationBinding::computation_id`（HX-200）。
  - `@runtime.declared_computation_id` 保留，只转调上面的函数。删去它要改 `src/async_computations/engine.mbt:187`，那个包这一圈归另一路；它里面没有规则，不算第二处。合并之后要不要删，由主 agent 定。
- **验证**：`red-first.txt`、`nearest.txt`、`variants.sh` 与 `variants.txt`、`green.txt`。两个探针的情形在 `src/computation_id_shared_test.mbt`，两库、native 与 js。

## 二、计划的节点（普查查出，主 agent 并入本步）

台账：`docs/escaped-defects/2026-12-23-binding-id-hides-a-view-in-the-plan.md`。

- **改动**：只在 `src/core/compile.mbt` 与 `src/core/compiler_passes.mbt`。节点的标识由文本改为带种类的私有类型。公开类型与接口文件没有变化。
- **三样结论**：隔离级、可达的计算与无环检查原来都有错，现在都对。原来被接受的环：甲算记录的 `_isDeleted_`、id 写成视图的文本，乙算同一记录另一列并读该视图，甲读乙的列。本提案起初写「无环检查的结论原来就对」，不准：只试了乙写全局值的环，那种环另有一条直接的边。验收退回后改正，补了测试（`plan-red-first-2.txt`、`plan-variants-2.txt`）。
- **运行时**：计算没有漏跑，只是派发的隔离级低了（`probes/view-node-id.txt`）。
- **验证**：`plan-red-first.txt`、`plan-nearest.txt`、`plan-variants.txt`、`plans-unchanged.txt`，验收之后补的见上。

## 同类普查

表在第一条台账的「类别普查」。成立的只有第二组这一处。另两处只列不修：

- 迁移排先后的 `rank_by_ctx` 把三种文本放进一张表（`src/migration/recompute_executor.mbt:2922`–`:2924`）。起初写「只影响没有依赖的计算之间的先后」，不准：自定义计算的 handle 报告的依赖多于声明时，次序会错，由验收试出，登记为 OOS-49。
- 只差大小写的两个实体在 SQLite 上共用一张表。试过，成立；就是已登记的 OOS-24（N-78 定为另立任务）。

## 要主 agent 定或登记的

1. `@runtime.declared_computation_id` 合并之后删不删。
2. 跨版本的计时器，读码得出的候选，没有试：前一版的计算甲留下未到期的计时器，后一版甲改了 id 或被删去，计算乙得到甲原来的 id，乙会收到它。迁移清理这种情形下的内部状态（`src/migration/computation_succession.mbt:7`–`:14`），没有清理计时器的代码（迁移里只有建 `_ScheduledTrigger_` 表的两处）；`own_timer` 只比计算 id（`src/runtime/protocol.mbt:568`）。它不是一份 schema 之内两个 id 相同，没有并入。
3. HX-200 是自取的编号，请确认。它插在 HX-169 之后，为的是不与 lane-d 在表尾新增的两行冲突。
4. 计划里公开的文本没有改：文本相同时，`topological_order` 出现两次，`direct_subscriber_ids` 去重后少一项。只有显示用；要改就得动公开类型。

以上第 2 条、`rank_by_ctx` 与 OOS-24 的复现都只登记，没有修。

## 合并与基础检查

- `git merge-tree` 对 lane-b 与 lane-d：结果见 `merge.txt`。
- `moon check --deny-warn` 在 native、js 与 wasm-gc（`src/core`）没有告警。没有跑 `ci.sh`。
