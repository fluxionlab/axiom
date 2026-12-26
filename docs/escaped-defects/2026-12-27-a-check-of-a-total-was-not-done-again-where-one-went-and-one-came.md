# 一组行里删一行、加一行，总数没变，检查就没有再问，派发被停下

```escaped-defect
issue: #63
tier: full
mechanism: event-folding
module: engine
lanes: contract
status: closed
fix-commit: 391d2e35e7c36ea51058eba75ac0feff6503874f
```

- 现象：决定看过一组行，随后一条规则删掉其中一行，另一条加进一行。那一组的个数写了检查，派发却以「没有东西重新数过」停下，还劝人写一条检查去数它，而检查已经写了。
- 根因：落库前只对内容与库里不同的行再问检查。个数减一又加一，回到原值，带着个数的那一行没有不同，检查就没有问，「又核对过」也就无从记起。
- 修复：决定看过的每一组，带着它的个数与求和的那一行，只要这次派发动过，落库前就再问一次它的检查，不管数是否回到原值。检查只能看本行与不变的东西，所以没有变过的行再问一次，结果相同，不会多拒绝。
- 最近的现有测试：`src/internal/engine/one_more_test.mbt` 的 `one more: what is asked for has to count that one`：只加不删，数总是变的。
- 逃逸类别与子类：B1 缺维度，没有枚举「一进一出」。
- 类别整改：`src/internal/examples/situations/one_more_wbtest.mbt` 的 `one more and one less: what is asked is asked of how it is then` 写明六格：一进一出、每一个合计都回到原值而写了检查的办成，没有写检查的停下；个数没变而新来的那一行使另一个合计超了的被拒；检查所问的合计数不到新来的那一行的照样停。`one_more_random_test.mbt` 编进了删除与重用编号，但那里带着个数的行总有别的列在变，走不到这一处，由前一条守。
- 逃逸证明：把 `src/internal/engine/close.mbt` 换回 `674f6c24` 的，`one more and one less: what is asked is asked of how it is then` 在 SQLite 上为红，红在第一格（写了检查、合计回到原值，却停下）；换回修复后为绿。
