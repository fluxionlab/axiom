# A row as it was was asked about as it is

```escaped-defect
issue: #63
tier: full
mechanism: incremental-derivation
module: engine
lanes: wbtest, pg
status: closed
fix-commit: c8dec925d7e458852f1faa22a22aa522e58e4ee8
```

## Escaped defect

- 症状：合计的筛选写 `谁.is_live(这一行自己的 id)`，也就是只算上仍然算数的那些行。一行变得不再算数，合计不变；又变回来，也不变。
- 证据：两行算数，合计是 2；其中一行的那一列改到不算数，合计仍是 2，应当是 1。旁边另有一个合计直接写同一个条件，是对的。SQLite 与 PostgreSQL 相同。
- 影响：每一个凭来源行自己「还算不算数」的合计，悄悄留下错的数。
- 这一处修完还不够：例子里旁边那个直接写列的合计，替它触发了重算与锁。单独用时，修完以后同样的派发以 `writes what is not held` 中止。那一半见 `2026-12-26-that-a-row-still-counts-was-not-seen-to-go-by-its-columns.md`。
- 层：引擎里求值时看见什么（`src/internal/engine/view.mbt`）。
- 根因：重算合计要把同一个条件问两遍，一遍是那一行原来的样子，一遍是现在的样子。读列时看的是「正在看的那一行」；`is_live` 却按 id 重新找那一行，两遍找到的都是现在的样子，于是看不出变化。
- 修复：`is_live` 问的若就是正在看的那一行，就用正在看的那个样子，不另外去找。
- 最近的现有测试：`src/internal/examples/writes` 里凭来源行自己的列计数的例子，条件都直接写列，没有经过 `is_live`。
- 逃逸证明：在 `4b9af9f4` 上用它自己的测试跑 `moon test --target native src/internal/examples/writes` → 通过。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：合计的例子列了各种合计与各种变化，没有列「条件经过 `is_live` 问回这一行」。
- 类别普查（求值时能问到「这一行」的各种写法，取自 `View` 的各个方法）：

  | 写法 | 状态 |
  |---|---|
  | 直接读列、经过有名字的条件读列 | covered：看的就是正在看的那一行 |
  | `is_live` 问这一行自己，凭它的列 | added：`count` 与 `latest` 各一个，来回两个方向 |
  | `is_live` 问这一行自己，凭上面的列、时间、设置、别人 | 打不开，见 `2026-12-26-what-is-kept-went-by-more-than-its-own-row.md` |
  | 沿引用读上面一行 | 合计里打不开；行的检查里只能读不再变的列，原来与现在相同 |
  | 数别的行、查别的行 | 合计与行的检查里写不出 |

- red-first 证明：`bash scripts/escape-proof.sh src/internal/examples/writes 8aef3801 'a total and a check of*'` → `red [test-failure]`；修复后 `green`。
- 最小 schema 复现：`src/internal/examples/writes/kept_right_wbtest.mbt`。
- 依赖缺陷（仅 C2）：不适用。
