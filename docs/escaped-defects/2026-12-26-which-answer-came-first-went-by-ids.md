```escaped-defect
issue: #63
tier: full
mechanism: concurrency-race
module: land, engine
lanes: wbtest, pg, concurrency
status: closed
fix-commit: 93ed1fa6a76a7f013d5b01922ce27a209b2181ff
```

# 同一毫秒收到的两个答复，谁先谁后看的是随机的 id

- 现象：对方先说「没办成」、随后说「办成了」。两次落在同一毫秒时，约一半的机会后一个被当成前面什么都没有收到，按「来晚了」办，而不是按「收回前面的话」办。收下它的那台机器的钟比上一台慢时，每次都这样。不报错。
- 根因：收到的东西按（收到的时刻，id）排先后，id 是随机的。时刻取自收下它的那台机器的钟，两台机器的钟未必一致。
- 修复：同一个键下（答复的键就是发出请求的那一行）后写下的，时刻取「现在」与「上一个加一」里大的那个。写下时本来就按这个键上了锁，所以两个连接同时收也成立。派发的「现在」不早于它所办的事收到的时刻（`bcf34539`），否则规则会看到收到在后、办在前；办它的那台机器的钟比收下它的慢时本来就会这样，由引擎的例子 `what is received is done no earlier than it was received …` 守着。
- 后来：把时刻挪后，又让计时器抢到了答复前面。先后改为另记一个号，时刻只记真实的，见 [`a-timer-went-off-before-what-came-first`](2026-12-27-a-timer-went-off-before-what-came-first.md)。本页的例子与逃逸证明照旧成立。
- 最近的现有测试：`src/internal/outside/turned_wbtest.mbt` 的 `the other side takes back what it said`。那里两次答复同一时刻，但测试发的 id 总是递增的，正好与先后一致。
- 逃逸类别与子类：B1 缺维度，id 的大小与先后的关系。
- 类别整改：测试的 id 可以往回发，钟可以慢；示例包里钟不动、id 随机，连做 20 次。
- 普查（内核里按时刻加 id 定先后的地方）：
  - 某行的上一个答复、同键里算数的那一个、最后办成的说了什么：同样的错，同一处改好。
  - 收件里先办哪一个、定时器让谁先：同一行的答复随之改好。不同键的来报之间仍有：前一个还没办成，后一个在同一毫秒收到（或被钟慢的机器收下），后一个可能先办。没有改：它们之间没有先后可言，发的一方也没有许诺次序；来报的说明里写明，要紧的次序由内容里的时间判断。（换成同一个键不行：键说的是哪一件事，同一个键、内容不同的第二份会留给人看。）
  - 到点：不同的行或不同的定时器，按时刻、声明的次序、行的 id，彼此没有先后可言。
  - 发件：每行一条，按下次尝试的时刻取，彼此没有先后可言。
  - 事件与重放：按键找，不按时刻比先后。改动记录按事件取，不跨事件排。
  - 待处理清单、按人查出的事件：只影响列出的次序。
  - `latest`、`earliest`：说明里写明同值时取 id 大的（小的），是声明的意思。
- 逃逸证明：`bash scripts/escape-proof.sh src/internal/outside 5a22486c '*of two answers*'` 为 red [test-failure]，3 条都红；`bash scripts/escape-proof.sh src/internal/examples/another_system 5a22486c 'not done and then*'` 为 red [test-failure]。
- 办的时刻那一处：`bash scripts/escape-proof.sh src/internal/engine 5a22486c 'what is received is done*'` 为 red [test-failure]。
