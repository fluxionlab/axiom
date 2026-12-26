# 提交那一刻断了线，当成没提交又做一遍

```escaped-defect
issue: #23
tier: full
mechanism: transaction-boundary
module: outside
lanes: wbtest, pg
status: closed
fix-commit: d4ccc1936a6d722678afae7cb1a8cd55c28b4f69
```

## Escaped defect

- 症状，最重的在前：
  1. 只许发一次的请求，一次也没有发就被当作次数用完，那一行转到「不知道结果」，留给人去看。许发几次的，少发一次。
  2. 有人要求再发一次、关掉一件、让定时器再响一次：事情已经办成，却答「早已做过」或「早已关掉」。
  3. 一件事或一个定时器已经多次让进程中途结束，本该放弃，却又被做了一遍。
  4. 取到手的请求没有人记得，等租约到期（60 秒）才发。
- 证据：假驱动照常提交，然后报 `ConnectionFailed`。`Desk::next` 重做时读到自己刚写下的 `tries = 1`，不小于上限 1，答「次数用完」。
- 层：新引擎的 outside（`Desk::of_any_version`）。
- 根因：`of_any_version` 用 `@driver.with_transaction`，提交失败与前面语句失败从同一个口出来。断线一律译成 `Again`，于是整件事重做，最多 15 次。提交时断线，谁也不知道成没成；引擎自己的派发早就把这种情形分开，不重试，outside 没有。
- 修法：
  - 「提交时来的这个错，说不说得准成没成」只写一处：`@run.may_have_committed`，引擎与 outside 共用。引擎的行为与原来相同。
  - `of_any_version` 记下有没有走到提交。走到了而又说不准，默认不重做：报 `Again`，由下一轮重新读库决定。
  - 写明可以重做的只有两种：做两遍写的、答的都一样，而不重做会丢东西（收下、下结论、放行后面的、`accepted`、放回、选定一条，以及没有谁会再走到的四处）；或认得出自己上一次写的（写下要发、取租约、计次数）。
  - 「没有谁会再走到的四处」是第二个提交 `131498e73ee9b48a6e7fc63a041e10f1b2224817` 补的。第一个提交让它们不重做，等下一轮；可是那几处的下一轮不会再走到同一步，没提交成就一直留着。修复前它们是重做的，所以这是修的时候带出来的，不是原来的毛病。
  - 顺带改了没有断线时的一处行为：计次数时隔得太近、没有计上数的，以前一律答「可以做」，现在把已有的次数读出来，超过上限就答「次数太多」。那时本来已经有人数到头、该放弃了。
  - 给人用的三处答「可能已经做了，先看一眼剩下的再要求」，不说「再试」。
- 最近的现有测试：`deliver_wbtest.mbt` 的 `whoever is stopped before any of his transactions, or right before its end, leaves it to the next`，在提交之前停下，修复前是绿的。引擎的 `outer_test.mbt` 有「提交以后才断线」，outside 没有。
- 逃逸证明：`AXIOM_LAYERS=1 bash scripts/escape-proof.sh src/internal/outside fcafc32d 'whoever is stopped before any*'` → `green`
- 逃逸类别与子类：B1 缺维度。
- 类别依据：outside 的测试枚举过在哪一次提交之前停下，没有枚举过提交已成而答复没有回来。
- 要补的覆盖：`src/internal/outside/commit_lost_wbtest.mbt`。每条都跑两种数据库，每种又分「其实提交了」与「其实没提交」。除逐处的几条以外，有一条把一整套事情（收回的答复、等它的答复、报告、定时器、两个只许发一次的请求）从头做到尾，每次在下一处提交断线，直到断无可断。

## 谁见了 `Again` 会重做

默认不重做时报的是 `Again`，所以逐个查过接住它的地方，没有哪一处会马上把整件事再做一遍：

| 处 | 见了 `Again` 怎样 |
|---|---|
| `Desk::of_any_version` 自己 | 只在没走到提交、或写明可以重做时再来；`within` 里没有再套 `within` |
| `Loops::go_on` | 歇一会，下一轮重新读库；不记成麻烦 |
| `Loops::run` 收尾时交还租约 | 当作交还了 0 件，停机照常 |
| `did_before`、`Counts::pay`、`Sender::owed` | 先报做完的，下一轮把它报出来，再歇 |
| `Desk::see_to` | 只把 `Broken` 算作一次失败，`Again` 原样往上 |
| `Desk::attempt`、`Desk::fire`、`Desk::told_again` | 接住的只是派发报的 `Again`。派发提交时断线报的是 `Broken` |
| `Sender::deliver` 收下答复 | 记下原因，放回，到时再问；收下那一步自己写明可以重做 |
| `Desk::unknown` | 接住的是派发报的 |
| `App` 的各个入口 | 译成错误交给应用，不重做 |
| 引擎的外层 | 不调用 outside |

## 类别普查

outside 里开事务的 35 处（`within`、`of_any_version`），由程序列出，逐处读过；写成「重做相同」的，凡列了测试名的已由测试证明，其余是读代码的判断。

| 处 | 上一次其实提交了、再做一遍 | 现在 |
|---|---|---|
| `Desk::next` | 次数多算，可能一次不发就用完 | 认得自己写的次数，照样发；covered |
| `Desk::send_again`、`Desk::close`、`Desk::fire_again` | 办成了却答「早已做过」「早已关掉」 | 不重做，请人先看；covered |
| `Sender::take` | 第一次取到的没有人记得 | 每次取的 `until` 各不相同，按它找回；covered |
| `Desk::begin`、`Desk::begin_due` | 「次数太多」变成「可以做」 | 没计上数时把次数读出来；covered |
| `Desk::keep`、`Desk::conclude`、`Desk::accepted`、`Desk::put_back`、放行后面的、`Desk::try_again` 选定一条 | 相同 | 重做；covered |
| 去过「不知道结果」以后销掉那条麻烦、`Desk::came_back`、`Desk::due_came_back`、记下「答复与声明不符」 | 相同 | 重做：没有谁会再走到这一步；covered |
| `Desk::left`、`Sender::give_back` | 相同 | 不重做：租约到期以后有人再取，再走到这里；交还租约 covered，另一处是读代码的判断 |
| 重新打开、记下「又变了一次」 | 相同 | 不重做：报了错，对方会再发一遍；读代码的判断 |
| `Desk::undone`、去不成「不知道结果」时记的麻烦、循环自己记的与销的麻烦 | 相同 | 不重做：定时器还到期、请求还在原处、循环记得没有写成，下一轮再走到；读代码的判断 |
| 只读的 11 处 | 没有写 | 8 处不重做，下一轮再读；3 处在事情办成以后，没有下一轮，改为重做（[另一条](2026-12-27-what-is-read-after-something-is-done-was-read-once.md)） |

outside 以外直接用 `with_transaction` 的地方都不重做：`land/open.mbt`、`land/blobs.mbt`、`read/look.mbt`、`engine/outer.mbt` 的两处、`internal/trial`、`internal/unfinished_run`。其中 `land/blobs.mbt` 把提交时断线报成 `Again`：清理的几步都由下一轮按 `ask_at` 再走到；放一个大对象时断线，要的人得到错误，写下的那一行到期由清理收走。

## Red-first

- `AXIOM_LAYERS=1 bash scripts/escape-proof.sh src/internal/outside fcafc32d` → `red [test-failure]`（150 条，红 9 条）。红的 9 条都在 `commit_lost_wbtest.mbt` 里，两种数据库都红；其余 11 条修复前就是绿的，守的是修复不许弄坏的东西：收下、下结论、`accepted`、放回、选定一条只做一次，没有谁会再走到的四处照样写成，提交之前断线与被数据库回滚的照常重做，停机时交还不成也照样停。
- 同一条命令在 `HEAD` 上 → `green`（150 条）；js 上整包也是 150 条全绿。
