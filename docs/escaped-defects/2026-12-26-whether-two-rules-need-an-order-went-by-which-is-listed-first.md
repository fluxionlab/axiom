# 两条规则要不要写次序，随哪一条列在前面而变

```escaped-defect
issue: #63
tier: full
mechanism: plan-inference
module: engine
lanes: wbtest, pg
status: closed
fix-commit: 298794d6
```

- 现象：一条规则在甲厅改一行；另一条在乙厅生一行，生在哪一厅动手前说不准，它还读乙厅的合计。前一条列在前面就放行，列在后面就要求写次序。两种列法的正确结果相同，都不该要求。没有写坏数据。
- 根因：两条规则都给同一种合计做加法，要不要写次序，看有没有人读这个合计。问「有没有人读」的位置，取的是先拿来比的那一条的：它说得准是甲厅，就只问甲厅；说不准是哪一厅，就问成「任何一厅」，乙厅的读也算了进来。
- 修复：在两条真正会碰上的位置上问。一边说不准、另一边说得准的，就是说得准的那一处；两边都说不准的，仍问「任何一厅」。
- 最近的现有测试：`src/internal/examples/situations/foreseen_wbtest.mbt` 的 `of which hall the stools are hangs on what one before changes`，说不准是哪一厅的那条与别的规则都在同一厅里。
- 逃逸类别与子类：B1 缺维度，新行所属的那一行说不准，而且读合计的地方与两条规则都改的地方不是同一处。
- 类别整改：`which_hall_wbtest.mbt`：两条规则、两种列法；一个不分先后的集合里的两行；每一种都配一份两边确实在同一厅、仍须写次序的。
- 普查（引擎里还有哪里为了判断两者相碰，按位置问「有没有人读」）：共三处。两条规则之间、一个集合的各行之间都有这个错，一起改了。决策交出的行与规则之间没有：交出的行各列都已有值，它影响的位置总说得准，问的就是那一处。
- 逃逸证明：`bash scripts/escape-proof.sh src/internal/examples/situations 7cef1b0f 'a total of a hall in which*'` 为 red [test-failure]；在修复提交上为 green。
