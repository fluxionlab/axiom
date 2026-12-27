# 合计写成是另一个人的，照常打开，每次写都中止

```escaped-defect
issue: #63
tier: lightweight
mechanism: compile-validation
module: check
lanes: wbtest
status: closed
fix-commit: b2165b36c6f2aee7e5cdc33d625d6b06f067ce42
```

- 现象：上级一行记着「最近写的一条」，写明是这一行的主人的；而被算的那些行，内容写明是写它的人的，两种人是两个实体。应用照常打开，以后每写一条都中止：`writes what is not held`。没有写错，也没有泄露。
- 根因：写某人的内容要先握着这个人的行。规则写一行时握着的是这一行的主人，合计写明的那个人没有谁握着。打开时没有问过两处写的是不是同一种人。
- 修复：新检查 `C18.of_another`，话里写明两个主人各是谁。只在证得出时拒绝：两处的主人不是同一个实体的行，而且凡是会写那种行的派发，没有一个握着或生出合计主人那个实体的行。两处同一个实体的（可能就是同一个人）、规则另外握着他的，照常打开。
- 回归测试：`src/internal/examples/checks/of_another_wbtest.mbt`，一种拒绝、三种照常打开。
- red-first：`bash scripts/escape-proof.sh src/internal/examples/checks b9b60800 'each is opened*'` → `ESCAPE-PROOF: red [test-failure]`；在修复提交上 → `ESCAPE-PROOF: green`
