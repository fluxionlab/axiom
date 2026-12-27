# What follows from rows that are handed over was held one by one, until nothing was done

```escaped-defect
issue: #63
tier: full
mechanism: concurrency-race
module: engine
lanes: wbtest, pg
status: closed
fix-commit: 1c7b4c969699fbcde8d0d72a8a3f0ad8342f4902
```

## Escaped defect

- 症状：决策问过现在几点、又交出新行时，由新行往下牵出的行一多，在 PostgreSQL 上派发就一遍遍从头再来，到了次数上限以后放弃，什么也没有做。不需要有别人同时在做。SQLite 上不逐行加锁，没有这回事。
- 证据：一块地下面九十行，每行再带一行，决策交出一行使它们全部改状态 → 应当全部改完，实际中止：`it could not be done now: it had to begin again 15 times, the last time because something was locked after it had been asked what time it is`。二十行时还做得成。
- 影响：决策里取了时刻、交出的行又引起许多行改变的动作；行少时只是慢，多了就永远办不成。
- 层：引擎里锁的预估（`src/internal/engine/port.mbt`、`collect.mbt`）。
- 根因：决策交出哪些行，加锁的时候还不知道，所以由它们牵出的行只能轮到时一处一处补锁；补一次锁就要重取时刻，决策凭的时刻变了，于是从头再来。
- 修复：交出的行一知道，就把它们往下牵出的全部预估出来，一次锁好；从头再来时也记得上一次交出了什么。
- 最近的现有测试：有决策交出行的例子牵出的都只有一两行，补锁的次数到不了上限。
- 逃逸类别与子类：B2 缺实例。
- 类别依据：例子的行数没有到会放弃的程度，补锁也不出声。
- 类别普查：载荷、定时器、外部答复引起的行都从起因推得出来，加锁以后才知道的起因只有决策交出的行。按键找到的若是同一次派发里刚换了键的行，也要轮到时才补锁，但那是逐条声明写出来的，条数不随数据增长。逐条拿掉锁的检验（`src/internal/engine/service_test.mbt`）要求所有没锁住的一次找全，只再来一次。
- red-first 证明：修复与别的改动在同一个提交里，修复前的样子是在修复后的代码上只退回这一处得到的（交出行以后不再预估）→ `a great many rows below one that was decided are held at once`：PostgreSQL 上 `red [test-failure]`，就是上面那一句；SQLite 上仍是绿的。修复后 → 两种都 `green`。
- 最小 schema 复现：`src/internal/examples/writes/below_decided_wbtest.mbt`。
- 依赖缺陷（仅 C2）：不适用。
