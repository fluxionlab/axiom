# 两条绑定可以得到同一个计算 id，一个计算由此读写另一个的内部状态与计时器

```escaped-defect
issue: #23
tier: full
mechanism: compile-validation
module: core, runtime
lanes: compile, facade-e2e, pg
status: closed
fix-commit: 3f89953474b4caad4c4b2341c1ee65f59ee37c27
```

本条是写面关闭任务（`docs/write-surface-closure/`，下称「该任务」）的执行结论：评审账本 N-161，判据见设计 D-19「内部状态键的命名空间」。按该任务价值判断 P-13，跟踪去向是该任务的设计与评审账本，不开 issue、不在 issue 上评论。

证据目录：`docs/write-surface-closure/evidence/cycle-55/lane-a-ids/`，下面简写为 `E/`。

## Escaped defect

- 症状：绑定甲显式写 id `Acct.name`，绑定乙在列 `Acct.name` 上、不写 id，`Schema::compile` 接受。只有控制器建不全两个计算时才出错：异步返回读到并改写甲的平均值状态，4 与 6 的平均值得 503；两个控制器各建其中一个时，乙接着甲的计数数，两个计时器共用一行。
- 证据（测试输出）：`E/red-first.txt`；验收者的探针在 `docs/write-surface-closure/evidence/cycle-55/lane-a-acceptor/probes/`。
- 层：core（编译漏拒），换算原来在 runtime。
- 根因：查重与使用不是同一个 id。编译查绑定的 `b.id`；内核用换算过的 id，换算写在 `src/runtime`，把单列的缺省 id 由 `property:Acct.name` 换成 `Acct.name`。同一换算另在 `resolve_schema_handles` 与迁移清单各有一段走不到的副本。
- 机制的对应：验收卡片按任务文件的词表写「多副本漂移、跨模块」；本台账的封闭词表里与之对应的是 `compile-validation`。同一机制已有四条（事件折叠实体的保留期、一列两个属主、保留的字典名、序列名）。其中序列名那条的普查表把「绑定 id」记为已拒，那时查的是写出来的 id，漏的就是本条。
- 修法：换算只留 `ComputationBinding::computation_id`（`src/core/open_schema.mbt`）。编译对它查重，内核经同一个函数取 id；对 `b.id` 的查重保留，计划以它认绑定。两段副本删去。已存的键与 id 的写法不变。
- 最近的现有测试（路径）：`src/core/open_schema_compile_test.mbt` 的 `additional edge-case guard matrix…`（两条绑定写同一个 id 被拒）、`src/runtime/computation_taken_id_test.mbt`、`src/computation_state_scope_test.mbt`。
- 逃逸证明：三个文件各取一个测试，在 `5edd212c` 上都是 `ESCAPE-PROOF: green`，native 与 js（`E/nearest.txt`）。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：重复的 id 只试了「两条都显式写」，没有试「显式的一条等于另一条的缺省 id」；运行期的测试里两条绑定的 id 总是不同。
- 要补的覆盖：
  - `src/core/computation_id_owner_test.mbt`（native、js、wasm-gc）：全局值、实体、关系、单列、多列各三种声明方式，15 种都被拒绝，报错写出 id 与两边的目标；缺省 id 在关系的列上、相撞的两条中间隔着别的绑定，也被拒绝；把自己的规范键写成 id 的一条同样换算；11 种合法的相近写法编译通过。
  - `src/computation_id_shared_test.mbt`（SQLite 与 PostgreSQL，native 与 js）：两个情形在 id 不同时互不影响，id 相同时编译不过。
- 类别普查：见下节。
- red-first 证明：`bash scripts/escape-proof.sh src/core 5edd212c '*default*'`、`bash scripts/escape-proof.sh src 5edd212c '*whichever controller takes it'`、`bash scripts/escape-proof.sh src 5edd212c 'computations of two controllers share*'` → 都是 `red [test-failure]`（`E/red-first.txt`）；修复后通过（`E/green.txt`）。
- 变体（`E/variants.txt`；验收提出的两个在 `E/plan-variants-2.txt`：只查相邻的两条、不换算关系的列，各有一个测试变红）：去掉新的查重，两个文件都变红；去掉对 `b.id` 的查重，一个测试变红；把换算那一处的写法改掉、测试只换 id 的字面，全部仍通过，所以查重与使用不会各用各的。
- 最小 schema 复现（下游报告时必填）：不适用（该任务的验收查出）。
- 依赖缺陷（仅 C2）：不适用。

## 类别普查：查重用的标识与使用时的标识

| 标识 | 查重用 | 使用时用 | 结论 |
|---|---|---|---|
| 计算 id：状态、计时器、handle、迁移清单 | 换算之后的 id | 同一个函数 | covered：本条 |
| 迁移按 id 取 handle（`src/migration/recompute_executor.mbt:2919`） | 换算之后的 id | handle 的 id，由声明取定 | covered：本条。查重之后两条绑定的 id 不同，取不到别人的 |
| 迁移按 id 清状态（`src/migration/computation_succession.mbt:77`） | 换算之后的 id | 清单里的 id 对应的绑定的 id | covered：同上 |
| 以写出来的 id 为键的公开查找：计划的 `binding_id` 与 `reachable_computation_ids`、`Schema::find_computation_binding`、托管索引的 `binding_id` | `b.id` | `b.id` | 相同。`src/core` 之外没有代码用它们查找；索引的 `binding_id` 只写进迁移清单，它的目标只有实体与关系，两种 id 相同 |
| 另外拼出 `记录.列` 的三处 | 不适用 | `src/migration/manifest.mbt` 的 `data_context` 与 `src/async_computations/ddl.mbt:440` 的新鲜度键都指目标；`src/core/compile.mbt:13` 只供显示 | 不是计算 id，不与它比较；例外是下面的 `rank_by_ctx` |
| 执行计划的节点 | 绑定之间的 `b.id` | 绑定与视图合用的文本 | 成立，另一条台账 `2026-12-23-binding-id-hides-a-view-in-the-plan.md` |
| 直接登记的 handle，目标上没有绑定 | 声明的 id 与其它 handle 的 id | 同一个 id | covered：`src/runtime/computation_taken_id_test.mbt` |
| 序列名 | `seq.name` | `seq.name` | 相同 |
| 异步任务表 | `table_name_key` | 每次用表之前按同一个键核对 | 相同 |
| 异步引擎的定义 id | 登记时查重 | 只供调用引擎的人取用；计算以声明的 id 运行 | 相同 |
| 触发器、外部过程、出箱的名字 | 各类之内按名字查重 | 同一张表里再加种类：`spec:`、`extproc:`、`computation_timer:`，出箱里外部过程加 `external_process:` | 相同；名字是标识符，不含冒号 |
| 迁移的先后次序 `rank_by_ctx` | 不适用 | 目标的键、清单的上下文与计算 id 放在一张表里，可能取到别的计算的次序 | 依赖写在声明里时另有依赖边，没有看到算错；handle 报告的依赖多于声明时会排错次序，由验收试出，登记为该任务的 OOS-49，不在本条修 |
| 实体、关系、索引的物理名 | 按字面查名字 | 数据库里的物理名（大小写、长度） | 已登记为该任务的 OOS-24，负责人定为另立任务（N-78） |

普查以一份 schema 为界。跨版本的一种情形另有一条：前一版的计算留下的计时器，后一版由得到同一个 id 的另一个计算收到，见 `2026-12-23-migration-hands-on-timers-of-an-earlier-target.md`。
