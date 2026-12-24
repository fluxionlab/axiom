# A default that only a migration asks for

```escaped-defect
issue: #24
tier: full
mechanism: compile-validation
module: core, migration
lanes: compile, wbtest, facade-e2e, pg
status: closed
fix-commit: 28bb3a51
```

证据目录：`docs/write-surface-closure/evidence/dead-declarations/`，下文写作 `E/`。升级时怎么改见 `docs/write-surface-closure/upgrade-notes.md` 第 7.1 节。

## Escaped defect

- 症状：属性的默认值声明为 `DefaultValueSpec::NamedGenerator(名字)`，编译通过，之后新建的行这一列悄悄存空。
- 证据（测试输出）：`E/proofs.txt` 的 `old spelling: a property whose default is a generator`。
- 层：core（`DefaultValueSpec`）。
- 根因：同一个字段说两件事：新建的行缺省是什么，加这一列时已有的行补什么。生成器登记在 `MigrationHandlers`，建行的一侧没有登记它的地方，也就没有人调用。`NowMs` 原来同样如此，已在 `Controller` 时钟可用之后修复。
- 修法：从 `DefaultValueSpec` 里删去这个变体，另设 `Property::backfilled_by(名字)`，只说迁移加这一列时已有的行怎么补。写错变成写不出来。
  - 不让建行也调用它：回调要在每个控制器上再登记一次，没登记的就在每次建行时失败；建行时算一个值，动作或计算已经能做，两处都能给值反而多出一个属主。
  - 不只放在 `MigrationHandlers` 里：那样迁移的差异与审批单上看不出这一列要补、由谁补。
  - 列由别的声明写（计算、状态机、触发器、外部过程），或是 `identity` 的列，编译拒绝：前者迁移不问生成器，后者补出来的值可能重复。
- 最近的现有测试：`src/migration/v2_set_backfill_and_keyset_resume_wbtest.mbt` 的 `Explicit fallback for NamedGenerator…`。
- 逃逸证明：`bash scripts/escape-proof.sh src/migration cb308808 'Explicit fallback for NamedGenerator*'` → `ESCAPE-PROOF: green`（`E/proofs.txt`）。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：测试只核对迁移补的旧行，补完之后不再建一行看看。
- 要补的覆盖：`src/backfill_generator_test.mbt`，两库：迁移前有一行、之后再建一行，各看这一列；带与不带 `default_value` 都试；差异里写明补法。
- 类别普查：`DefaultValueSpec` 剩下的 `Literal`、`NowMs` 在建行与迁移都生效；字典的默认值见 `2026-12-24-declarations-nothing-carries-out-compile.md`。
- red-first 证明：旧写法修复后编译不过，新写法修复前编译不过，所以没有同一份测试两边都跑。旧写法 `E/old-spelling.mbt.txt` 放进 `cb308808` 的检出，编译通过，`red [test-failure]`，native 与 js 都是（`E/proofs.txt`）。
- 持久化格式：清单里只有写了 `backfilled_by` 的列多一项 `backfill_generator`，别的 schema 的清单不变。
- 最小 schema 复现（下游报告时必填）：不适用（普查发现）。
- 依赖缺陷（仅 C2）：不适用。
