# 验收记录 · 第 56 圈 A 路，卡片 4 的返工

本文件由主 agent 合并时并入验收记录。运行记录在同目录 `retro-entry.md`。`W/` 指工作者的目录 `evidence/cycle-56/lane-a-tests-r3/`。

验收者，Claude Opus 5.6（`claude-opus-5-6`），与上次续验同一个会话。交验 `ed1e3f60`，起点 `c1e5b0b3`。

## 判定

**接受。卡片 4 关闭，没有新的缺陷。**

| 要判的 | 结论 |
|---|---|
| 不变量：停在闸门上的等待都有尽头，到时测试失败，不挂住，也不通过 | 成立，两库，native 与 js |
| 完成条件 1，G6 | 满足：SQLite 五块、PostgreSQL 六块，逐块变红，没有挂住的 |
| 完成条件 2，H2 与 W1 | 满足，SQLite。在 PostgreSQL 上也跑了：H2 相同，W1 另使只用 PostgreSQL 的第六块变红 |
| 完成条件 3，`verify.py` | 满足。工作者跑了全部 98 项；我抽跑 34 项，全部相符，没有重跑的。变红的原因看过 |
| 六块的断言 | 没有放宽，没有被包装改弱，见第 1 节 |
| `verify.py` 的改动 | 对，见第 3 节 |
| 误报 | 没有，见第 4 节 |
| `test-changes.md` 的一行 | 属实 |

## 锁定的内容

- `src/runtime/business_transaction_running_read_test.mbt` 全文，连同闸门的辅助函数。
- `verify.py` 与 `test-changes.md` 的 `running_read` 一行。
- 上次锁定的其余内容不变。

## 1. 改动

- `src` 只改了这一个文件。
- 去掉空白后逐块比较：前五块只换了开头，`on_both_dbs` 换成 `read_on_both_dbs`，闸门改由参数传入。第六块另把 `while told.val == 0` 换成有时限的 `kept_until`。断言一字未动。
- 上次写的预期是只改一个函数。实际加了 `wait_for`、`watched` 与两个开头用的函数。多出来的有必要：去掉「到时记下来」这一步之后（X6），闸门不放行时「once it has failed or was cancelled」照样通过，native 与 js 都是，因为那一块吞掉了读的错误。
- 普通的失败仍原样抛出：R1 至 R6、H1、H3 的原因与加包装之前同类。

## 2. 自己的变体

在读提案之前跑完并提交（`e8ac635a`）。改法在 `tests/own.py.txt`，输出在 `tests/own-sqlite.txt`、`tests/own-pg.txt`、`tests/own-pg-x6.txt`。没有一格挂住，`ConnectionFailed` 0 次。时限按比例缩短：20 秒改 3 秒，60 秒改 9 秒。

| 变体 | 结果 |
|---|---|
| 不改，以及只缩短时限 | 全过，两库 |
| G6 六块的读都在时限之后才开始 | 逐块变红，两库 |
| G7 时限照文件，读晚 25 秒，第四、五块，PostgreSQL | 变红，80 秒与 25 秒。上次第四块在这里挂住 |
| H2、W1 产品等着这次读 | 见「判定」 |
| X1 闸门永远不放行 | 每一块都变红，写明 `the gate was never opened`，两库 |
| X3 过了闸门，前一条语句一直不结束 | PostgreSQL 六块都变红。SQLite 上第一、五块变红；另外三块通过，那里没有语句要等前一条 |
| X4 放行之后，那条语句在数据库里多花 15 秒 | 第一、五块变红，其余通过，两库。都有尽头 |
| X5 第六块等的 `told` 一直不来 | 变红，PostgreSQL |
| G1 至 G5、T1、T2、H1、H3、R1 至 R6 | 与上次相同：该红的都红，别的不红，两库 |

X5 同时用了 R4 的改法，所以别的块的变红来自 R4。

## 3. `verify.py`

- **新增的几项**：`begins-late` 与我的 G6 相同，`H2`、`W1` 与我的相同；预期变红的块对。
- **抓得住**：拿新增的这几项去判起点 `c1e5b0b3`，10 项都报 `DOES NOT END`，退出 1（`tests/probe-before.txt`；为省时间把每项的上限从 240 秒改为 40 秒）。
- **连不上时不再误报相符**：工作者试的是准备好之后才连不上；我另试只有准备时的那次派发连不上，五块都先重跑两次，再报不符（`tests/probe-judge.txt`）。
- **会不会把真的结果当成连不上**：会重跑，但不会报相符。提交被驱动拒绝时印的也是 `RuntimeError.Driver`，五块都重跑两次之后报不符。闸门到时的失败不会被认作连不上，因为它是断言失败，后面的 `RuntimeError.Storage` 不参与判断。

## 4. 误报

只跑这个文件，不改产品。0、32、64 个空循环各 5 轮，SQLite 与 PostgreSQL，native 与 js，共 60 次，全过；负载最高 34，最慢 1.4 秒（`tests/rounds.txt`）。

## 5. 不阻塞的观察

不要求改。

1. 时有时无的产品错误，若印成 `RuntimeError.Driver` 而重跑时又好了，`verify.py` 最后仍说全部相符，只留下一行 `does not count, run again`。用它时要看有没有这样的行。这是读代码得出的，没有造例子。
2. 「left behind by the body」里，读放行之后一分钟还不结束时，测试变红，但有时只印 `RuntimeError.Driver`，不写等的是什么（X4，以及 X3 在 SQLite native 上）。来源是提交之前原有的那次等待，这次没有改它。

## 没有验证的

- 整包与 `ci.sh`，照派发没有跑。
- `verify.py` 没有整遍重跑，只抽跑 34 项。
- 提案第 3 节「别的测试里的等待」：只在所列的文件里搜了 `while`，没有时限的循环确实只有 `src/computation_context_kept_test.mbt:30` 一处；没有另写变体。
