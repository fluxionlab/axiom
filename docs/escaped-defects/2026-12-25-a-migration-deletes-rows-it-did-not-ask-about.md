# 迁移删掉没有列给人批准的行，又拒绝照它列出的批准

```escaped-defect
issue: #23
tier: full
mechanism: migration-state
module: migration
lanes: wbtest, pg
status: closed
fix-commit: 3eb46175
```

登记：`docs/write-surface-closure/write-surface-closure-review.md` 的 OOS-36 与 OOS-71。跟踪去向是该登记表，不另开 issue。

## Escaped defect

- 症状：
  1. 迁移要删派生的行时，差异里的 `DestructiveScope` 只列那个计算自己的行。跟着删的——依赖它的子记录、子记录的子记录、连接表上的行——不列，照批就删了（OOS-36）。
  2. 差异列出的行，照批却报 `DestructiveComputedOutput`，说批准了不会删的行（OOS-71）。
- 证据（测试输出，修复之前，SQLite）：一行 `Out` 带着 `Part`、`Bit` 与一条连接。问的是 `Out: a`，删掉的是 `Out: a`、`Bit: bit_a`、`Part: part_a`、`Tagged: rec_1`，迁移报成功；三种来路（接管已有的表、重算、由 `_isDeleted_` 删）都是这样。重算处理器没有登记时，问的是 `out_s1,out_s2`，实际一行也不删，照批被拒。
- 层：migration（`src/migration/destructive_audit.mbt`、`diff.mbt`）。
- 根因：两个。
  1. 试算在事务里真的删了行，却只取那个计算目标上的行来列；级联删掉的在同一份事件里，没有用。
  2. 试算做不成时（处理器没有登记或名字不同），改为把目标现有的行全部当成要删的列出，没有说明那是猜的。核对时又要求与实际删的一样。
- 最近的现有测试（路径）：`src/migration/state_machine_and_audit_contract_wbtest.mbt`，目标的记录没有依赖它的记录。
- 逃逸证明：该文件在 PR 44 的头 `0fb7602b` 上通过（那次提交单独跑 `scripts/ci.sh` 退出 0，它在其中）。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：没有「要删的行上还挂着什么」这一维；也没有「差异列出的，照批能不能做」这条断言。
- 要补的覆盖（层、推导方法、目标文件）：`src/migration/deletions_approved_whole_wbtest.mbt`，两库，3 条。
  - 三种来路 × 挂着两层子记录、一条列上的连接、一条连接表上的连接、一个视图、一张合用的表；断言列出的就是删掉的，照批做得完。
  - 试算做不成的两种（处理器没登记、名字不同）：列出的是空名单加原因，照批做得完，一行不删。
  - 重算本身会失败的，在迁移开始之前拒绝，旧版照旧接得上。
- 类别普查（修复后）：迁移删行的地方。

  | 位置 | 状态 |
  |---|---|
  | 目标是实体或关系的重算、接管；`_isDeleted_` | covered：列出试算里所有删掉的行，含级联与连接 |
  | 试算做不成 | 名单是空的，原因写明；真做时仍逐行核对，多删就拒绝 |
  | 状态图去掉了状态，去向还没有定 | 按「去向为空」试算；另定去向会多删的，`migrate` 再列一次 |
  | 列上的连接 | 跟着行一起没有，不单列 |

- 持久化的旧数据：以前的迁移已经删掉的，无从得知，要从备份取。
- red-first 证明：取 PR 44 的头 `b9d1e26e` 那时的整份代码，只换上这一个测试文件；SQLite，native 与 js 结果相同：3 条里 2 条断言失败，通过的一条是对照（会失败的重算原来也在动手之前拒绝）。修复之后，两种库、native 与 js 全部通过。PostgreSQL 那一半没有在旧代码上跑。
- 最小 schema 复现（下游报告时必填）：不适用。
- 依赖缺陷（仅 C2）：不适用。
