# Whoever comes later and only looks found what was there before

```escaped-defect
issue: #63
tier: full
mechanism: incremental-derivation
module: engine
lanes: wbtest, pg
status: closed
fix-commit: 1c7b4c969699fbcde8d0d72a8a3f0ad8342f4902
```

## Escaped defect

- 症状：同一条规则由几个起因引起，写明了先后。排在后面的那一次如果只看一个合计、自己不去推动它，看到的是这一层开始时的旧数，不是前面几次做完以后的数。
- 证据：六个起因按名次排，第二、四、五个使合计各加一，其余三个只把看到的合计记下来。应记下 0、1、3，实际记下 0、0、0。
- 影响：写明了先后、而后一次只读不写的规则。结果悄悄写错，倒过来再做一遍也查不出来：两遍都是旧数。
- 层：引擎排同一层里的先后（`src/internal/engine/turns.mbt`）。
- 根因：只有双方都写同一处时才让后一次接着前一次做；写明了先后本身没有被当成理由。
- 修复：写明在前面的，做完的样子一律给后面的看，不问后面的写不写。排先后的代码后来在 `6caef414` 重写过，这一条照旧。
- 最近的现有测试：例子里写了先后的规则都是双方改同一行，后一次自己也写，所以都看得见前一次。
- 逃逸类别与子类：B2 缺实例。
- 类别依据：只看不改的一方是单独的一种情形，没有例子写到。
- 类别普查：后一次读的可以是一格、一个合计、一个集合里有哪些行、集合里排在最前的一行；每一种都在 `src/internal/engine/order_test.mbt` 里按「没写先后、写这一方在前、写那一方在前」各断言一次结果，规则列出的先后也倒过来各做一次。
- red-first 证明：修复与别的改动在同一个提交里，修复前的样子是在修复后的代码上只退回这一处得到的（只有后一次可能写到前一次写的某一格时才接着做）→ `one that only looks finds what those before him in line have done*`：`red [test-failure]`，`[0, -1, 0, -1, -1, 0] != [0, -1, 1, -1, -1, 3]`；修复后 → `green`，SQLite 与 PostgreSQL 都做。
- 最小 schema 复现：`src/internal/examples/writes/turns_wbtest.mbt`。
- 依赖缺陷（仅 C2）：不适用。
