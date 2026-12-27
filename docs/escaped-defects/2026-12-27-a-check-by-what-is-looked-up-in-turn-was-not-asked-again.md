# 检查凭的列查的是上面一行也要去查的列，源头变了不再检查

```escaped-defect
issue: #63
tier: full
mechanism: incremental-derivation
module: engine
lanes: wbtest, pg
status: closed
fix-commit: 4967ed579b52c6efde1dcfd315fdbdca6d5f0a3d
```

- 现象：泊位声明船长不超过它查来的上限。上限若直接查到海岸那一行，海岸改小时派发被拒绝；若查的是码头的上限，而码头的上限自己又是查来的，海岸改小就照常提交，存着的泊位违反它自己的检查。
- 根因：收尾时要找出「上面变了、自己没有被碰到」的行再检查一遍（`looked_up_anew`），它拿声明里那条路最后一列的前后值相比。查来的列哪里也不存，前后都没有，于是永远「没有变」。
- 修复：先沿引用把路接到真存着值的那一列（`@locks.stored`，上锁本来就用这一处），再逐级比较、逐级往下找。
- 最近的现有测试：`src/internal/examples/counted/above_wbtest.mbt` 的 `a check goes by what is read of the row above, and many of those change`：查的是上面一行自己存着的列，只有一级。
- 逃逸类别与子类：B1 缺维度。缺的是「查到的那一列自己是存着的还是又去查的」。
- 类别整改：同一个上限用四种写法说（直接查到底、在每一级接着查），每种都要拒绝。用到 `Lookup` 而比较存着的值的只有这一处；上锁与读那边早已接到存着的列。随机没有加这一维。
- 新增测试：`src/internal/examples/looked_again/looked_up_wbtest.mbt`，`src/internal/examples/counted/looked_up_wbtest.mbt`（一个上级带许多行、许多上级同时变，1、20、150 份语句数相同），都在两种数据库上。
- 逃逸证明：这个测试包修复以前没有，`escape-proof.sh` 只换测试文件，用不上；改为在新的检出里把引擎换回 b5ca999f 再跑同一个包，native 与 js 都红（`in_the_harbour`：应是 `no`，得到 `done`）。只退掉这一个提交也红。ec290368 的引擎上同样红，所以早就有。
