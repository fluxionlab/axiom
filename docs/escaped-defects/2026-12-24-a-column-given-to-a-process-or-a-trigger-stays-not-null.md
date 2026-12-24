# A column given to a process or a trigger stays NOT NULL, and no row can be made

```escaped-defect
issue: #15
tier: full
mechanism: migration-state
module: migration
lanes: facade-e2e, pg, fuzz
status: closed
fix-commit: 37a01aec
```

登记为 OOS-99。修 `2026-12-24-a-fence-only-the-application-advances.md` 时查出：那里要求把围栏列交给声明，正好走到这里。

## Escaped defect

- 症状：某一列原来由动作写，声明为非空、没有默认值；新版本把它交给外部过程或触发器。迁移报成功，之后每次建行都报 `NotNullViolation`：动作不能再写它，表又不许它为空。直接新建的库没有这个问题。
- 证据（测试输出）：`docs/write-surface-closure/evidence/dead-declarations/proofs.txt` 第 4 节。
- 层：migration（`collect_column_promotions`）。
- 根因：新建的库里，由声明写的列可空，除非它的属主建行时就给值；这由存储的映射决定。迁移另写了一份判断，只认计算绑定的列，写明不算外部过程的，触发器补丁的也漏了。同一件事两处判断，答案不同。
- 修法：迁移改按清单里记的两项判断：这一列由声明写（`computed`），映射允许它为空。原来那份判断删去。反过来也对了：由声明交还给动作的非空列，迁移后恢复 `NOT NULL`。
- 行为变化：这样的迁移以前报「与上一版兼容」，现在报不兼容，理由是列的可空变了。上一版的代码认为它不会为空，所以如实；原来就可空的列加外部过程仍兼容。
- 最近的现有测试：`src/migration/v2_modular_migration_contract_wbtest.mbt` 的 `N-1 rolling update compatibility…`，它在非空列上加外部过程，迁移后只由上一版的代码建行。
- 逃逸证明：`bash scripts/escape-proof.sh src/migration cb308808 'N-1 rolling update compatibility*'` → `ESCAPE-PROOF: green`（`proofs.txt`）。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：迁移后的表与新建的表逐项对照的模糊测试（`migration_v2_modular_generative_fuzz`）早就有，但它的围栏列一直由动作写，没有「列换属主」这一维。这次它的围栏交给外部过程，修复前两个目标都红，修复后绿。
- 要补的覆盖：`src/column_given_to_a_declaration_test.mbt`，两库：动作 → 外部过程、动作 → 触发器、外部过程 → 触发器、两者 → 动作，与新建的库对照能不能建出没有这一列的行，并核对差异里是否写明可空变了。同一文件另核对迁移前已有的行：交给声明时值不动；交还给动作而行里有空值时，迁移拒绝，写明列与行数，行不变（这两条是修复之后加的，没有另取修复前的证明）。
- 类别普查：列的属主。

  | 属主 | 修复前 | 状态 |
  |---|---|---|
  | 计算绑定 | 放宽 | 已有（`v2_column_promotion_and_takeover_wbtest.mbt`） |
  | 外部过程的围栏与补丁列 | 不放宽 | covered |
  | 触发器的补丁列 | 不放宽 | covered |
  | 状态机建行时就给值的状态列、版本列 | 保持非空，与新建的库相同 | 已有 |

- red-first 证明：`bash scripts/escape-proof.sh --target native|js src cb308808 'a column given to a declaration*'` → `ESCAPE-PROOF: red [test-failure]`（`proofs.txt`）；修复后通过。
- 收窄的现有断言：`N-1 rolling update compatibility…` 里交给外部过程的两列（围栏与状态）改为可空，仍断言兼容；非空的一半改由新测试断言不兼容。
- 管不到：已经用旧版本迁移过、留着 `NOT NULL` 的库，两份清单相同，不会再放宽，要重建，或手工去掉这个约束。
- 最小 schema 复现（下游报告时必填）：不适用（普查发现）。
- 依赖缺陷（仅 C2）：不适用。
