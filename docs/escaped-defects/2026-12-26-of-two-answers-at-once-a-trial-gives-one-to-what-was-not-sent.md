# 测试里两个答复同时来，对方答了还没有送给他的请求

```escaped-defect
issue: #23
tier: full
mechanism: concurrency-race
module: runtime
lanes: wbtest, pg, concurrency
status: closed
fix-commit: 5c26709c
```

## Escaped defect

- 症状：测试里同时调用两次 `Trial::answers`，`Trial::sent` 偶尔少一条：那个请求先被答了，之后就不再送出。应用里「不论谁先谁后，结果都一样」的测试因此偶尔变红。两种数据库都有。
- 层：给应用写测试用的 `src/trial`，不在引擎里。引擎收到答复后不再送这个请求，是对的。
- 根因：`answers` 写明对方先收到所有要送的，才来答。它靠「再送一轮，没有要送的了」判断。另一个调用已经领走、还没送出的请求，也算「没有要送的了」。
- 最近的现有测试：`src/internal/examples/writes/opened_wbtest.mbt`，答复一个接一个来。
- 逃逸类别与子类：B1 缺维度（答复的个数 × 同时）。
- 现在的做法：同一个 `Trial` 一次只送一轮，后来的等前一轮送完。
- 补的覆盖：`src/internal/examples/writes/answered_at_once_wbtest.mbt`，8 个答复同时来，10 轮，两种数据库。

## 类别普查

| `Trial` 里靠「没有要送的了」判断的地方 | 状态 |
|---|---|
| `answers`、`goes_silent`、`sent` | fixed（都经 `delivered`） |
| `pass` | fixed（同一把锁） |

真正运行的应用没有这个问题：对方只答收到过的请求。

## Red-first

- `AXIOM_LAYERS=1 bash scripts/escape-proof.sh src/internal/examples/writes 04818a9f 'what is answered at once was sent*'` → `ESCAPE-PROOF: red [test-failure]`
- 在 `5c26709c` 上 → `ESCAPE-PROOF: green`
