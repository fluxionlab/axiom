# A mark of whose a column is, on a view alone, erased no row and said nothing

```escaped-defect
issue: #23
tier: full
mechanism: compile-validation
module: core
lanes: compile
status: closed
fix-commit: bf2c80caccf92ae796e4531e184c135585ea1a09
```

登记表里的编号是 OOS-141（`docs/write-surface-closure/write-surface-closure-review.md`）。不另开 issue。与 OOS-115（`2026-12-25-a-mark-on-a-merged-column-holds-for-some-inputs.md`）同类：标在合并者上的那时已修，标在视图上的没有。由独立检查查出。

## Escaped defect

- 症状：`Pii`、`SecretPii` 只标在过滤实体或过滤关系的属性上时，`erase_subject` 一行也不擦，报告 0 行，也不报错。
- 证据：`src/core/pii_on_a_view_test.mbt` 在 `f7e60650` 上失败：这些声明都编译通过。
- 层：core（声明的检查）。
- 根因：擦除按有自己的表的记录找个人信息的列。标记写在视图上，基的计划里没有它。没有一处核对标记写在擦除看得到的地方。
- 最近的现有测试：`src/merged_column_marks_test.mbt`，标记写在合并者、`common_properties` 与输入上，没有写在视图上。应负责的 lane：compile。
- 逃逸证明：`bash scripts/escape-proof.sh src f7e60650e1e57529aef0e42847c7b420a070713d 'a mark on a column of merged entities holds for every input (SQLite)'` → `ESCAPE-PROOF: green`。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：测试机制正常，缺「标在视图上」这一维。
- 修复：`Schema::compile` 拒绝，报 `ConflictingDeclaration`，写明两边各标了什么，合并实体的各个输入也写。基与视图标得不同、但主体相同的，以前擦得到（关掉检查实跑过），也一并拒绝：两处写法不一样，读的人分不出照哪一处擦。不替应用搬到基上：视图上的标记是给一部分行的，搬过去就管了全部的行，要不要这样由应用定。视图重复基上完全相同的标记，照旧可以。后来合入的检查要求视图的列与基声明得完全相同（`validate_view_columns`），它的报错不说怎样才擦得到，所以这一条先查；只剩「合并实体的各个输入都标了、它自己没有标」这一种是只有这一条拒绝的。
- 要补的覆盖：`src/core/pii_on_a_view_test.mbt`：实体的视图、视图的视图、合并实体的视图、关系的视图，`Pii` 与 `SecretPii`；与基相同、不同的标记。
- 类别普查（修复后）：

  | 标记 | 标在视图上时 |
  |---|---|
  | `Pii`、`SecretPii` | 编译不过，由上面的测试覆盖 |
  | `Secret`、`ExternalBlobRef` | 按列算，对基也生效；写在升级说明第 9 节 |

- 既有测试：没有改。
- red-first 证明：参照是并入 `main` 之后、修复之前的 `f7e60650`。native 与 js 都是 `ESCAPE-PROOF: red [test-failure]`。

  | 命令（`bash scripts/escape-proof.sh --target <native\|js>` 之后） | 修复前失败 |
  |---|---|
  | `src/core f7e60650e1e57529aef0e42847c7b420a070713d 'a mark of whose a column is, on a view alone*'` | 编译放过 |
- 最小 schema 复现：在测试文件里。
- 依赖缺陷（仅 C2）：不适用。
