# A task table could have the name of a relation or a view, and a cleanup then made its counts wrong

```escaped-defect
issue: #23
tier: full
mechanism: ddl-generation
module: async_computations, migration
lanes: facade-e2e, pg
status: closed
fix-commit: e0e917a9ff0f7fbe73206c385f674c3da0bfa3f3
```

本条是写面关闭任务的执行结论（账本 N-191 (2)），由第 55 圈 C 路的验收探针查出。与 `2026-12-22-async-task-table-name-collides-with-another-table.md` 是同一条准入规则：那一条定下按物理表名比，漏了事件里的名字。

修复与跟踪：跟踪去向是写面关闭任务（`docs/write-surface-closure/`）的设计与评审账本，不开 issue、不在 issue 上评论（该任务价值判断 P-13）。

证据目录：`docs/write-surface-closure/evidence/cycle-55/lane-a-loan/`，下文写作 `R/`。

## Escaped defect

- 症状：`task_record_name` 写成一个关系、视图、合并关系或合并实体的一个输入的名字，编译、挂接与 `setup` 都放行。清理每删一个任务，读那个名字的计数就少一，而且不会自己纠正。写成一个字典的名字时，每删一个任务，依赖那个字典的计算就多被叫一次。
- 证据（测试输出）：`R/tests/names-red.txt`；最初的探针在 `docs/write-surface-closure/evidence/cycle-55/lane-c-a4a-acceptor/`。
- 层：async_computations（`src/async_computations/ddl.mbt`）；migration。
- 根因（机制，而不是看得见的失败）：清理以任务表名为记录名发删除事件，事件按记录的逻辑名分发；准入比的是物理表名。以表名存的实体两者相同，关系、视图与合并的输入不同。
- 为什么改准入，不改事件：
  - 依赖任务表名的计算是有的用法：`src/async_computations/async_cleanup_test.mbt` 里的观察者以任务表名为数据来源，靠这条事件运行。事件不按名字分发，它就收不到。
  - `before_commit`、`after_commit` 等钩子也收到这条事件，同样按名字认；只改分发不解决它们。
  - 改准入只影响起了重名的 schema。
- 最近的现有测试（路径；没有则写「无」和应负责的 lane）：`src/async_task_table_late_registration_test.mbt` 与 `src/async_computations/async_task_table_collision_test.mbt`，试的都是物理表名。
- 逃逸证明（escape-proof 命令与结果）：`bash scripts/escape-proof.sh --target native|js src 0c1529e9 'async task table late registration*'` → `ESCAPE-PROOF: green`（`R/tests/names-nearest.txt`）。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：名字这一维只取了物理表的名字。
- 要补的覆盖（层、推导方法、目标文件）：根包黑盒 `src/async_task_table_record_name_test.mbt`，两库。名字取自分发处查的每一种：多对多、外键、合并、过滤的关系；过滤、合并的实体与合并的输入；字典；时钟的名字。对照三种。挂接之后登记的定义在 `setup`、清理、列任务时被拒绝。安装与迁移都拒绝，拒绝之前不建表。
- 类别普查（修复后）：

  | 分发处按什么名字找 | 状态 |
  |---|---|
  | 实体、关系（含视图、合并的与它们的输入） | covered |
  | 字典：依赖它的计算登记在同一张以名字为键的表里 | covered |
  | `_ClockTick_` | covered。旧代码上重名没有算错的值，仍一并拒绝 |
  | `_InteractionEvent_`、`_RealDictionary_` | 原来就按框架表拒绝 |
  | 另一个任务表 | 原来就拒绝 |

  以任务表名为记录名的事件只有清理一处发出。
- red-first 证明（修复后；命令与结果）：
  - `bash scripts/escape-proof.sh --target native|js src 0c1529e9 '*task table*named as a*'` → `ESCAPE-PROOF: red [test-failure]`（`R/tests/names-red.txt`）。
  - 同一命令在 `e0e917a9` 上 → `ESCAPE-PROOF: green`（`R/tests/names-green.txt`）。
  - 修复：`other_event_names` 列出这些名字，`collision_refusal` 一并比，时机与错误类型和物理表名相撞时相同。名字按事件的规则比，全名、分大小写。迁移对新 schema 声明的任务表同样拒绝。
  - 判别：N1–N8 都变红，native 与 js（`R/tests/variants-places.txt`）。
- 已经有这种表的库：升级之后挂接被拒绝。换一个 `task_record_name` 再迁移即可：上一份清单里的旧名字不比这一条，迁移照常清掉旧表里没有应用的任务。以前已经算错的派生值不会自己改正，要换一次版本重算。
- 最小 schema 复现（下游报告时必填）：不适用（该任务的验收探针发现）。最小 schema 在测试文件里。
- 依赖缺陷（仅 C2）：不适用。
