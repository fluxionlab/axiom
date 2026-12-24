# Two sources of a Transform that trade the rows they make lose one

```escaped-defect
issue: #23
tier: full
mechanism: incremental-derivation
module: computations
lanes: wbtest, pg
status: closed
fix-commit: e85ab656
```

登记：`docs/write-surface-closure/write-surface-closure-review.md` 的 OOS-33。跟踪去向是该登记表，不另开 issue。

## Escaped defect

- 症状：由数据产出行的 `Transform`，行的 id 由回调给出。新版本里两个来源对调产出的行，而以前产出的行已被删掉时，迁移报成功，两行只剩一行，那一行的 id 是这个来源的、内容是另一个来源的。
- 证据（数据库行）：修复前，两个来源的行都经 `_isDeleted_` 删掉，再迁移，库里是 `row_s2=s1`，应为 `row_s1=s1` 与 `row_s2=s2`（`src/migration/transform_rows_traded_wbtest.mbt` 第二条测试，两库）。
- 层：computations。
- 根因：全量重算逐个来源对齐：读它上次的行还在不在，建或改，再轮到下一个来源。前一个来源刚建出的行，恰好用了后一个来源旧记录里的 id，后一个就把它当成自己旧的行，改掉内容。同一个根因在关系上不丢行而报错：两个来源对调的边，先建的撞上另一个来源还没有删的（唯一约束），或刚建就被另一个来源当作旧边删掉（待批准的删除对不上）。
- 最近的现有测试（路径）：`src/computations/transform_contract_test.mbt` 的 `Transform DataTrack combinational reference sweep …`：随机增删改来源，与重新推导比对。应负责的 lane：wbtest。
- 逃逸证明：`bash scripts/escape-proof.sh [--target js] src/computations 0e28eaad '*combinational reference sweep (8 seeds*'` → `ESCAPE-PROOF: green`，native 与 js。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：扫描里来源的行只由来源自己改，没有「产出的行先没了」与「两个来源换着产出」。换版本的测试（`computation_replaced_wbtest.mbt`）换的是目标，来源各产各的。
- 要补的覆盖（层、推导方法、目标文件）：`src/migration/transform_rows_traded_wbtest.mbt`，两库，一次事务与分批。
  - 三种产出（回调给 id 的行、框架给 id 的行、边）× 旧行缺哪些（都在、缺一、缺二、都缺）：迁移之后与在空库上产出的相同；再删一个来源，留下的恰是另一个来源的，说明归属也换对了。
  - 旧行经声明的 `_isDeleted_` 删掉的一例，不经内部接口。
- 类别普查（修复后；B）：按来源记账、产出行的计算。

  | 计算 | 全量重算 |
  |---|---|
  | `Transform`（数据），实体 | 所有来源一起对齐，covered |
  | `Transform`（数据），关系：连接表 | 同上，covered |
  | `Transform`（数据），关系：外键列 | 同一段代码；对调没有单独的测试，`transform_contract_test.mbt` 覆盖它的增删改 |
  | `Transform`（事件） | 不重算 |
  | `KeyedProjection`、目标是实体或关系的 `Custom` | 迁移重算不了，报 `UnrebuildableComputation` |

  **没有修的一条路径**：运行时一个事件只重算一个来源，仍只看它自己的记录。两行都已删掉，再先后更新两个来源、各自改出对方的 id，后一个仍会认错，两行剩一行（SQLite 与 PostgreSQL、native，探针，没有留在仓库里）。要补上，得为回调给了 id 的行另记一笔「现在属于哪个来源」，即新增一种内部状态，登记为 OOS-82。同一处还有：运行时一个来源改了自然键，仍报 `cannot mutate immutable identity property`，因为那一行可能也属于别的来源。
- 目标声明了 `identity` 的，另有一处：一起对齐的第一版按「来源原有的行」就地改，自然键不同也改，报 `cannot mutate immutable identity property`，修复前能成的迁移做不成了。现在全量重算时只有自然键相同的行才留下，其余的删一行、建一行（`c6fa5f8a`）。测试是同一文件的 `a row with another natural key is another row, and one with the same stays`：六种换法（一个来源换键、两个来源共有一行而其中一个或两个离开、对调、一个来源多行）× 两库 × 一次事务与分批。
- 仍会报错的一种：目标有唯一约束，对调的值在中途与还没有改的行相同，报唯一冲突，迁移失败，不报成功。已写进升级说明。
- 持久化的旧数据：已经少了一行的，给计算一个新的 `version` 再迁移一次：行归回调给它 id 的来源，另一个来源的重新建（同一文件第三条测试）。
- red-first 证明（在提交 `4d6d85e1` 的工作区里跑，以后的测试用到新的接口，在修复前编译不过）：`bash scripts/escape-proof.sh [--target js] src/migration 0e28eaad '*rows are gone*'` 与 `'*rows deleted as the schema*'` → `ESCAPE-PROOF: red [test-failure]`；对 `e85ab656` → `green`。自然键的一处，在提交 `c6fa5f8a` 的工作区里对 `285d803d` 跑 `'a row with another natural key*'` → `red [test-failure]`，native 与 js。
- 最小 schema 复现（下游报告时必填）：不适用（该任务的验收查出）。
- 依赖缺陷（仅 C2）：不适用。
