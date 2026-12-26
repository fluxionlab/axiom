# A total that asks whether its own row still counts was not foreseen to change

```escaped-defect
issue: #63
tier: full
mechanism: plan-inference
module: engine
lanes: wbtest, pg
status: closed
fix-commit: 139d721ef497b32665b3d57cbf16b1e296134c83
```

## Escaped defect

- 症状：合计的条件写成「这一行说的那个人还算不算数」（`where_=p => 某类人.is_live(p.id())`）时，凡是改动他算不算数所凭的列的派发，一律以框架错误中止，什么也没做。
- 证据：`broken: NOT-FORESEEN Marks#1 writes Troupe ….fit`，应当做成、合计跟着变。
- 影响：带这种合计的应用；不会写错，但正确的派发办不成。
- 层：引擎预估一条规则会写什么（`src/internal/engine/meet.mbt`、`may.mbt`）。
- 根因：一个合计看不看某一列，是从条件里写出的列得出的。「还算不算数」一列也没写出来，它凭的列在那一类人的声明里。预估因此说这条规则不动这个合计，做的时候却动了。
- 修复：问的就是这一行自己时，那一类人算数的条件与他经谁来办事所凭的列，都算这个条件看的列。
- 最近的现有测试：`kept_right_wbtest.mbt` 这一条当时就在，但是它与「动手前先预估」分在两支里，合到一起才第一次同时跑。
- 逃逸类别与子类：B2 缺实例。
- 类别依据：预估那一支的例子里没有一个合计问谁还算数。
- 类别普查：引擎里问「条件看不看某一列」的共三处（预估合计、决策凭的集合多了一行、一组行里谁排最前），都经同一个函数，一处改全。这个函数把每种表达式列全，没有通配；「还算不算数」原来与普通运算归在一起，只看了它的参数。
- red-first 证明：`bash scripts/escape-proof.sh src/internal/examples/writes a4d028a3 'a total and a check of a row that*'` → `ESCAPE-PROOF: red [test-failure]`；修复提交上 → `green`，SQLite 与 PostgreSQL 都做。
- 最小 schema 复现：`src/internal/examples/writes/kept_right_wbtest.mbt`。
- 依赖缺陷（仅 C2）：不适用。
