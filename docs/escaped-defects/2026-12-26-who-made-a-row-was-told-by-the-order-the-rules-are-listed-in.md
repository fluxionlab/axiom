# 几条规则都会生的行，变更记录只记列在前面的那条

```escaped-defect
issue: #63
tier: full
mechanism: event-folding
module: engine
lanes: wbtest, pg
status: closed
fix-commit: 35477a1a
```

- 现象：两条规则都按同一个键「没有就生」，或都把同一行转到同一个状态、各附带生一行。只有一条真的去生，变更记录里也只记这一条，换个列出的次序就记成另一条。后一条找到那一行再改时，没有一条规则在记录里，派发中止。写进库的数据没有错。
- 根因：每条规则只按「它排第一时会做什么」留名。排第二时才做的，以及由别人代它生的行，没有算进去。
- 修复：凡是换一种先后就会由它来做的，都留名；无论排第几都会生的行，仍只归生它的那条（`a9bc263b`、`4bb29943`、`35477a1a`）。
- 修复自己带进来、又改掉的一处：为留名要假设「这一条排第二」再推一遍，推的时候让排在它前面的各条互相看不见，其中两条「没有就生」的就各生一次，派发以「两行同一个主键」中止（`4000510e`）。
- 最近的现有测试：`src/internal/engine/changes_test.mbt` 的 `whichever of the rules is listed first, the record says the same`，两条规则改的是派发之前就有的行。
- 逃逸类别与子类：B1 缺维度，几条规则生同一行时，还附带生别的行，或找到以后再改它。
- 类别整改：`made_sure_wbtest.mbt`：随主行一起生的、找到时另生的、转状态时附带生的，各两条与三条规则；各归各的一种；两条到三条规则乘一到三个起因，写与不写名次。
- 逃逸证明：`bash scripts/escape-proof.sh src/internal/examples/situations 4bb29943 'what is made along with a row is on record*'` 为 red [test-failure]，在修复提交上为 green；`bash scripts/escape-proof.sh src/internal/examples/situations dc89d13d 'several rules that make sure of a row*'` 为 red [test-failure]。
