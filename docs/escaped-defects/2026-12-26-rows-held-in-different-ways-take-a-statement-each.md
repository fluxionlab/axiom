# 一批行有强有弱地锁，语句数随行数涨

```escaped-defect
issue: #23
tier: lightweight
mechanism: sql-pushdown
module: runtime
lanes: wbtest, contract, pg, concurrency
status: closed
fix-commit: d0111dfa
```

- 症状：一次派发里有的行要改、有的行只看，两种按编号交错时，取行锁的语句随行数涨。1、20、150 行时整个派发是 23、29、73 条（SQLite）与 19、25、69 条（PostgreSQL），应当一样多。结果没有错，只是慢。
- 根因：`src/internal/hold/take.mbt` 只把相邻、同实体、同强度的行合成一条；门锁也只合相邻而同为独占或同为共用的。
- 现在的做法：同一实体的行（至多一千）用一条语句，按总次序逐行取，每行取它自己要的那一种锁。没有一行锁得比原来强。门锁也是一条。
- 为什么没有测出来：这个包的测试都带着探针，而带探针时逐行取锁，平时成批取的那条路从没有在这里跑过。现在两条路都跑，并且拿随机情形逐项比对。
- 补的覆盖：`src/internal/hold/many_wbtest.mbt`；`src/internal/hold/hold_wbtest.mbt` 各条加跑成批的路；`src/internal/engine/changes_test.mbt` 的 `as many statements for one row as for a hundred and fifty…`。
- Red-first：`AXIOM_LAYERS=1 bash scripts/escape-proof.sh src/internal/hold 47d0dc41` 与 `AXIOM_LAYERS=1 bash scripts/escape-proof.sh src/internal/engine 47d0dc41 '*as many statements for one row*'` → 都是 `ESCAPE-PROOF: red [test-failure]`。在修复提交上都是 `ESCAPE-PROOF: green`。
