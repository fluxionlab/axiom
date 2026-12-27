# 同一个键的行再来一次，凭「现在」与「何时收到」算的列比错了：规则生的丢了新内容，凭「何时收到」的把同一件事拒绝了

```escaped-defect
issue: #63
tier: full
mechanism: event-folding
module: engine, land
lanes: contract, wbtest, pg
status: closed
fix-commit: 2e08d32f3fc682d99bf50b9dbbdc47ce3a915121
```

- 现象：一行的键写了 `replays`，保留到「某一刻加上载荷里的分钟数」。
  - 规则生这一行时，先来 10 分钟，再用同一个键来 30 分钟，答的是办成，存着的仍是 10 分钟那一行，新内容不出声地丢了。
  - 决定交出这一行、而那一刻是「何时收到」时，一字不差地重发一次也被拒绝。
- 根因：两次的「现在」与「何时收到」必然不同，比较「是不是同一件事」时要用旧行那一次的时刻重算。原来只有决定这样做，而且只换了「现在」，「何时收到」仍用这一次的；规则生的行则把提到这两个时刻的列整列略去，列里载荷的那一部分也一起略去了。
- 修复：两边同一个做法，用旧行那一次的「现在」与「何时收到」重算，再与别的列一样比（`Work::decided_then`、`Work::worked_out_then`）。只有写着起因那一行的 id、而那一行是这次新生的，仍不比：它每次都另是一个（`Work::with_a_new_id`）。
- 旧行那一次何时收到，取自生它的那件事（`received_of_births`）：做完的时刻等于旧行出生的时刻、所生的行里有它的那一件。几件事同一时刻做完，也以所生的行为准；有事件却没有一件说生了它，按引擎出错报出来；不经事件直接写进库的行，用它出生的时刻。只在要比的时候读，多少行都是一次读完。
- 索引：规则有凭「何时收到」生带重放键的行，`_Event_` 才按做完的时刻建索引（`Program::replays_by_received`）。决定凭什么算是代码，声明里看不出，不为它建；没有索引时结果一样，只是慢。
- 最近的现有测试：`src/internal/engine/replay_test.mbt` 的 `the same name with something else is refused`：行由决定交出，凭的是「现在」。规则生的行与重放键同时出现的例子里，没有一列凭时刻算。
- 逃逸类别与子类：B1 缺维度。重放键的测试没有列出「这一行由谁生」与「列凭哪个时刻算」这两维的搭配。
- 类别整改：新测试按由谁生这一行（决定、问话的规则、另一行出生引起的规则、计时器、外部回信）乘以凭哪个时刻，逐个走同样的三次：第一次、一字不差的重发、换了分钟数的，要求答得一样。
- 新增测试：`src/internal/examples/writes/kept_for_minutes_wbtest.mbt`、`src/internal/examples/counted/kept_again_wbtest.mbt`（1、4、12 行读的条数一样）、`src/internal/engine/replay_test.mbt`（每次收到的时刻都不同，几件事同一时刻做完，直接写进库的行，认不出是哪一件的）。都在两种数据库上。
- 逃逸证明：`bash scripts/escape-proof.sh src/internal/examples/writes 02ce8307 'the same key and other minutes*'` → `ESCAPE-PROOF: red [test-failure]`（规则生的行三次都答办成）；在修复提交上 → `ESCAPE-PROOF: green`
