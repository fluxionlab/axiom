# The turns of a rule went by rows that were not held

```escaped-defect
issue: #63
tier: full
mechanism: concurrency-race
module: locks, engine
lanes: wbtest, pg, concurrency, fuzz
status: closed
fix-commit: 44c2c3645c920692e48fc8c46a40ce3313384652
```

## Escaped defect

- 症状：同一条规则由几个起因引起时，可以写明按哪一列排先后（`in_turn(by=...)`），这一列可以沿引用读到别的行。锁计划没有算进这些行，别人正在改这一列时派发不等他，按旧的名次排先后，最后一个写的人就不对。
- 证据：修复前，PostgreSQL：另一个连接把第一位乘客的名次改成 9 还没有提交，这时两人一起上车；派发没有等，按旧名次排，留下的是第二位的号，应为第一位的。
- 影响：排先后的列在别的行上、而且会变的声明。
- 层：锁计划（`src/internal/locks/lines.mbt`）。
- 根因：锁计划自己列了一遍「一条规则里有哪些表达式」，漏了排先后用的那一处。
- 修复：排先后用的列与规则里别的读一样算进锁。
- 最近的现有测试：与上一条相同，`whichever lock the plan forgets*`；没有一个例子沿引用排先后。
- 逃逸类别与子类：B2 缺实例。
- 类别依据：按计划逐条拿掉锁的办法看不见计划里从来没有的锁；而所有写了 `in_turn` 的例子都按起因自己的列排。
- 类别普查：规则里读数据的每一处（宿主、分支条件、取值、挑行条件、键、找不到时与没有行时的分支、排先后）逐一对过锁计划，只缺这一处。随机检验加进了沿引用按会变的列排先后的写法。
- red-first 证明：测试要用一个新的测试导入，脚本不带 `moon.pkg`，所以先在修复前的提交 `274e98ad` 上只加这个导入（`git checkout 44c2c364 -- src/internal/examples/situations/moon.pkg`）提交一次，再对那个提交运行 `bash scripts/escape-proof.sh src/internal/examples/situations <那个提交> 'postgres: what the turns go by*'` → `ESCAPE-PROOF: red [test-failure]`。在修复提交上 → `green`。
- 最小 schema 复现：`src/internal/examples/situations/in_turn_wbtest.mbt`。
- 依赖缺陷（仅 C2）：不适用。
