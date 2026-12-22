# A migration wrote for a computation columns and state that computation does not own

```escaped-defect
issue: #23
tier: full
mechanism: admission-policy
module: migration
lanes: wbtest, pg
status: closed
fix-commit: 5791194
```

本条是写面关闭任务（`docs/write-surface-closure/`，下称「该任务」）的执行结论，对应设计 D-19 与评审账本 N-62 (7)、N-63 (2)(3)、N-104 (4)(5)，在该任务 M-04 第 (6c) 步的迁移一侧修复。

修复与跟踪：按该任务价值判断 P-13，跟踪去向是该任务的设计与评审账本，不开 issue、不在 issue 上评论。

证据目录：`docs/write-surface-closure/evidence/cycle-53/lane-b/`，下面简写为 `E/`。

## Escaped defect

- 症状：
  1. 重算一个计算时，它交回的 `RecordPatch` 里每一列都照写：属于别的计算的列、应用自己的列。迁移成功，不报错。同样的输出在运行时会被拒。
  2. 状态机改名时，迁移按映射写 `_isDeleted_` 与状态列，不看这两列在不在它的目标里。目标里没有的也写，宿主行因此被标成已删。
  3. 重算的目标取自按目标找到的 handle，找不到时取清单里的文本；两者都不是绑定声明的属主。
- 证据（测试输出）：`E/red-1-write-authorization.txt`，两库。
- 层：migration。
- 根因：计算能写什么，运行时由 `authorize_computation_write` 判定。迁移自己有 11 个写声明，直接调用存储的写方法或自己拼语句，没有一处问过这条规则。
- 最近的现有测试（路径）：`src/migration/computation_output_window_migration_wbtest.mbt` 的 `computation output window migration: a write through the context is reported before the returned RecordPatch`：重算一个交回补丁的计算，补丁里只有它自己的列。应负责的 lane：wbtest（两库）。
- 逃逸证明：在 `2b96e69` 的检出里，`bash scripts/escape-proof.sh src/migration 2b96e69 '*computation output window migration*'` → `ESCAPE-PROOF: green`，native 与 js（`E/nearest-2b96e69.txt`）。
- 逃逸类别与子类：B3 层次不对。
- 类别依据：「写不属于自己的列被拒」在 `src/runtime` 与根包核对过，走的都是派发。迁移是同一条规则的另一个执行处，那些测试看不见它。
- 要补的覆盖（层、推导方法、目标文件）：`src/migration/recompute_write_authorization_wbtest.mbt`，两库，整体与分批两条路。
  - 越出：别的计算的列、应用的列、不存在的列、宿主的存在；单属性与属性组。
  - 状态机映射：有 handle 与没有 handle 各一遍。
  - 列、全局项与三条一次写整列的语句，写什么由调用方给出：五个声明各配七条绑定，只有拥有它的一条写得进，其余被拒，报归属到计算的 `ComputationFailed`，带计算 id、记录与列名，库不变。
  - 清空行与连接、序列计数器、状态键的几个声明，写什么由属主推出，请求与写取自同一个值，规则在那里不会拒绝。由 P1 与「按声明的 id 与目标写」的测试（`a rebuild without a handle writes the declared targets, …`）覆盖。
  - 对照：合法的补丁、映射、没有 handle 的重建都成功。
- 类别普查（修复后；B）：迁移里替计算写入的声明。都经 `authorize_rebuild_write` 问 `authorize_computation_write`。

  | 声明 | 写 |
  |---|---|
  | `write_computation_columns_in_tx` | 交回的补丁、标量、状态映射、操作者的处理函数给出的值 |
  | `write_migration_scalar_value_in_tx` | 全局目标的值；列转给上一行 |
  | `delete_computation_rows_in_tx` | 接管与换身份时清空的行与连接 |
  | `delete_rows_of_replaced_computation_in_tx` | 被替换的计算产出的行与连接（后来加的，见 `2026-12-22-migration-makes-rows-of-a-replaced-computation-again.md`） |
  | `try_recompute_lookup_set_sql_in_tx`、`try_recompute_abelian_agg_set_sql_in_tx`、`try_recompute_extremum_set_sql_in_tx` | 一条语句写整列；计数器状态 |
  | `seed_scoped_sequences_in_tx` | 序列计数器 |
  | `read_persisted_sm_state_in_tx`、`write_persisted_sm_state_in_tx` | 状态机的状态 |
  | `clear_computation_state_in_tx` | 清除计算的状态 |

  计算自己经上下文写的，运行时已经由同一条规则判定。回填事实的列、迁移自己的运行记录不是替计算写，不在表里。
  全称检查是 D-19 的 P1：从全部入口出发，不经规则到达写语句的声明，减去排除表，为 0（`E/p1/p1.txt`）。
- 持久化的旧数据：以前的迁移已写进别人列里的值留在库里，框架分不出来。计算拥有的列，下一次重算会改正；应用自己的列不会。
- red-first 证明（修复后；命令与结果）：在 `afe1f0c` 的检出里 `bash E/proof.sh afe1f0c '*returns a patch with a column*' '*writes no column its target*' …`，两块都是 `ESCAPE-PROOF: red [test-failure]`，四块对照是 `green`，native 与 js。「every write a rebuild makes itself is refused …」一块随修复写成，在旧代码上编译不过，由 W 组变体证明它有判别力（`E/variants.txt`）。修复后：`E/green.txt`。
- 最小 schema 复现（下游报告时必填）：不适用（该任务的设计查出）。
- 依赖缺陷（仅 C2）：不适用。
