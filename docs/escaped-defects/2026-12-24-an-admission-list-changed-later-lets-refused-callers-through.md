# An admission list changed after compile lets refused callers through

```escaped-defect
issue: #23
tier: full
mechanism: admission-policy
module: core, runtime
lanes: facade-e2e, pg
status: closed
fix-commit: 810ca2cd
```

与 `2026-12-24-a-compiled-schema-can-still-be-changed.md` 是同一个根因、同一个修复。单独立账，因为它的后果是越权：不需要拿到内核交出的任何值，只要留着写声明时的那个数组。

证据目录：`docs/write-surface-closure/evidence/oos-09/`，下文写作 `E/`。

## Escaped defect

- 症状：条件写成 `BoolExp::atom("role", In(allowed))`。schema 编译之后往 `allowed` 里加一个值，原来拒绝的调用者被放行，派发照常提交，不报错。`NotIn` 的名单清空之后同样。读策略里的 `In` 加一个值，读交互就交出原来不给看的行。
- 证据（测试输出）：`E/admission-list.txt`。
- 层：core（条件的类型）；后果在 runtime 的准入与读策略。
- 根因（机制，而不是看得见的失败）：`MatchOp::In` 与 `NotIn` 的载荷是公开的 `Array[Json]`，枚举的构造不经过任何代码，存下的就是应用的那个数组；准入每次派发都从声明里读名单。
- 修法：载荷改为 `ReadOnlyArray[JsonLiteral]`，`MatchOp::in_` 与 `not_in` 收普通数组并取副本。
- 最近的现有测试（路径；没有则写「无」和应负责的 lane）：`src/runtime/v2_runtime_contracts_test.mbt` 等处有以 `In` 写成的条件，名单都是字面量，编译之后没有人能再改它。
- 逃逸证明（escape-proof 命令与结果）：不适用于单个测试：没有一个现有测试留着名单的数组。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：缺的维度是「名单的数组在编译之后由应用改动」。
- 要补的覆盖（层、推导方法、目标文件）：`src/admission_list_changed_later_test.mbt`，两库，经真实的派发。名单的四个位置（交互自己的条件、`PolicyBinding` 的条件、`NotIn`、读策略的 `match_exp`）× 改动的时机（不改、编译之后、`setup()` 之后）× 调用者（名单内、名单外）。
- 类别普查（修复后）：按 `MatchOp` 的载荷逐个列。`In`、`NotIn` 的名单，以及 `Eq`、`Ne`、`Gt`、`Gte`、`Lt`、`Lte` 与 `HierarchyMatch` 的 JSON 值，都取副本（covered，`src/core/declarations_keep_their_own_test.mbt` 各有一行）。条件处理器是应用的函数，它读什么由应用负责（升级说明第 11 节，不适用）。准入之后改 `payload` 是另一条（OOS-38，out-of-scope）。
- red-first 证明（修复后；命令与结果）：`bash docs/write-surface-closure/evidence/oos-09/admission-list.sh <临时目录> native|js`，它在 `aa95d24a` 的检出里对 `79a9b9ce` 跑 `escape-proof.sh … 'an admission list*'` → 两者都是 `failed: 2`，`ESCAPE-PROOF: red [test-failure]`。两种库、两个时机，四个位置全都放行。测试里只有一个函数与现在不同：那时写作 `In(values)`、`NotIn(values)`，脚本换上并打印差异。修复之后 native 与 js 都通过。
- 最小 schema 复现（下游报告时必填）：不适用（普查发现）。最小 schema 在测试文件里。
- 依赖缺陷（仅 C2）：不适用。
