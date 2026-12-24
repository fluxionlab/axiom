# Built-in computations go by another schema than their controller

```escaped-defect
issue: #23
tier: full
mechanism: value-codec
module: computations, runtime
lanes: facade-e2e, contract
status: closed
fix-commit: 28bb3a51
```

证据目录：`docs/write-surface-closure/evidence/dead-declarations/`，下文写作 `E/`。升级时怎么改见 `docs/write-surface-closure/upgrade-notes.md` 第 7.1 节。

登记为 OOS-46。

## Escaped defect

- 症状：`builtin_computation_registry(schema)` 收应用给的 schema，与控制器的那一份不同时不报错。两位小数的合计 1.25 存成 1.00；关系的基数不同时漏算；字典的值按另一种类型存。
- 证据（测试输出）：`E/proofs.txt` 的 `old spelling: a registry built from another schema…`，`old_sum(2, 2)` 得 1.25，`old_sum(0, 2)` 得 1.00。
- 层：runtime（登记表怎样拿到 schema）与 computations。
- 根因：同一件事有两份来源。登记表先于控制器造，要自己带一份 schema，于是两份可以不同。
- 修法：登记表不带 schema。内置算子登记成「给我 schema，我给你工厂」（`register_schema_factory`），控制器解析计算时把自己的 schema 给它。应用没有地方传第二份，写错变成写不出来，不需要核对。同一张登记表可以给几个 schema 不同的控制器用。
- 后来又进一步（OOS-100，`2026-12-24-a-handler-under-a-name-nobody-has.md`）：登记表由控制器自己建（`new_controller`），应用不再传，所以漏传也写不出来。
- 最近的现有测试：`src/computations/computations_test.mbt` 的 `Global Count auto-assembled via registry…`。
- 逃逸证明：`bash scripts/escape-proof.sh src/computations cb308808 'Global Count auto-assembled via registry*'` → `ESCAPE-PROOF: green`（`E/proofs.txt`）。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：测试总把同一个 schema 给两处。
- 要补的覆盖：`src/registry_follows_the_controller_test.mbt`：一张登记表先后给小数位数为 0、2、4 的控制器，各按自己的算；同一算子由应用另登记时，以后登记的为准。
- 类别普查：由应用给 schema、又与控制器配合使用的公开函数。

  | 函数 | 状态 |
  |---|---|
  | `builtin_computation_registry`、`register_builtin_computations`、`register_builtin_computations_on_controller` | covered，参数已删 |
  | `ComputationRegistry::build_handle_from_binding(…, schema~)` | 声明绑定的那一份，不与控制器配合 |
  | 异步引擎的 schema | 已核对（`src/async_computations/engine_schema_mismatch_test.mbt`） |
  | 迁移引擎 | 用控制器的，不适用 |

- red-first 证明：旧写法修复后编译不过，所以没有同一份测试两边都跑。旧写法 `E/old-spelling.mbt.txt` 放进 `cb308808` 的检出，编译通过，`red [test-failure]`，native 与 js 都是（`E/proofs.txt`）。
- 改写的现有测试：约 95 个文件去掉传给登记表的 schema，断言不变。
- 最小 schema 复现（下游报告时必填）：不适用（普查发现）。
- 依赖缺陷（仅 C2）：不适用。
