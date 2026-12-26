# 一个人在消息办成的同时被擦除，他的数据留在事件里

```escaped-defect
issue: #23
tier: full
mechanism: concurrency-race
module: runtime
lanes: pg, concurrency
status: closed
fix-commit: 9a8b9826
```

## Escaped defect

- 症状（PostgreSQL）：载荷里有一项是某人的个人数据，动作的规则没有碰到这个人的行。他恰好同时被擦除：擦除先提交，动作后提交，那一项连同他的 id 留在事件的个人数据里，此后没有什么会清它。
- 层：新引擎的落库（`src/internal/land/record.mbt`）。
- 根因：写下个人数据之前问过他有没有被擦除，但没有锁住他，问与提交之间可以插进一次擦除。写进实体行的个人数据早有「没有锁住就中止」的核对，写进事件的没有。
- 最近的现有测试：`src/internal/outside/receive_wbtest.mbt` 的 `postgres: whoever is erased while an answer with something of his is written down`，只管收下的那一刻，不管办成的那一刻。
- 逃逸类别与子类：B1 缺维度（个人数据写下的时刻 × 同时擦除）。
- 现在的做法：写下之前锁住他的行（`FOR KEY SHARE`）。拿不到就整个重来，不等待，因为擦除的那一方可能正等着这一个。没有这一行的，当作不是谁的，不存。
- 补的覆盖：`src/internal/examples/writes/reported_of_guests_wbtest.mbt` 的 `postgres: whoever is erased while a report of him is done has nothing left in it`，60 轮，每轮三条消息与一次擦除各走各的连接。

## 类别普查

| 个人数据写下的地方 | 状态 |
|---|---|
| 实体的列 | covered（没有锁住就中止） |
| 收下的消息与答复 | covered（收下时锁住，见上面的现有测试） |
| 事件的个人数据 | covered（本条） |

SQLite 一次只有一个写事务，不会出现。

## Red-first

- `AXIOM_LAYERS=1 bash scripts/escape-proof.sh src/internal/examples/writes 2e40ac95 '*report of*'` → `ESCAPE-PROOF: red [test-failure]`，3 条里失败的正是这一条；同一条连跑三次，三次都红。（测试取自 `d0f40e51`）
- 在 `9a8b9826` 上 → `ESCAPE-PROOF: green`，连跑三次都过。
