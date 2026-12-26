# 事情办成以后的那一读断了线，后面的就没人再管

```escaped-defect
issue: #23
tier: full
mechanism: transaction-boundary
module: outside
lanes: wbtest, pg
status: closed
fix-commit: 6eb2b00403049dddb11ed43bd03f9129996f6801
```

## Escaped defect

- 症状：
  1. 一条答复办成以后，要问有没有别的答复在等它。这一读断线，就再没有人问，等着的那条留在遗留清单里，要有人来点「再试一次」。
  2. 答复的派发自己提交时断线，其实提交了：随后读到「已经办成」，也没有人去放行等着的那条。
  3. 对方当场给了答复，找它那一行的一读断线，答复就被扔掉。只许发一次的请求从此等不到它。
  4. 用完次数以后转到「不知道结果」，派发其实提交了而自己不知道：记下一条「没能走到那一步」，行却已经走到了，再没有人销掉这条错的麻烦。
- 证据：假驱动在每一处提交、单独的语句与派发上各断一次，SQLite 上办得成的一套事断在第 5、6、32、44 处，结局与不断线时不同；办不成的一套断在第 38 处不同。
- 层：新引擎的 outside。
- 根因：断线以后「由下一轮再走到」只对还没办成的事成立。上一条缺陷（[提交那一刻断了线，当成没提交又做一遍](2026-12-26-what-may-have-committed-was-done-again.md)）的普查把只读的 11 处一律算作「下一轮再读」，没有问读完要做的事还有没有人来做；单独的读不经过事务，根本不在那张表里。
- 修法：
  - 单独的读都走 `Desk::glance`，断线就重读，最多 15 次。读不写任何东西，重读总是对的。
  - 办成以后的三处只读事务（`look`、派发答「无处可去」以后看它怎样结束的、`told_again`）写明可以重做。
  - 放行后面的那一步只写在 `Desk::makes_way` 一处，刚办成的与读到早已办成的都走它。
  - 记「没能走到那一步」之前，先看行是不是还在原处；已经走了就销掉这条麻烦。
- 剩下的：进程恰好在派发提交以后、放行之前退出，等着的那条仍留在遗留清单里，有人看得见，不会自己再试。
- 最近的现有测试：`commit_lost_wbtest.mbt` 的 `wherever a connection is lost, everything is done once and nothing is left to anybody`，那时只在 outside 自己的提交上断。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：只枚举过提交时断线，没有枚举读的时候，也没有枚举派发断线。
- 要补的覆盖：三条测试，提交、单独的语句、派发处处都断，结局都要与不断线时相同（办了什么、发了几次、剩下什么、每一行与每个请求在哪一步）。每处先断一次，再在其后断第二次：
  - `wherever a connection is lost, everything is done once and nothing is left to anybody`；
  - `wherever a connection is lost, somebody is told of what cannot be done`：被拒的与次次出错的报告和定时器、没有回音的两个请求；
  - `wherever a connection is lost, what waits for an answer that comes too late is let go`：行已经走开，答复来晚了。

## 类别普查

| 处 | 断线以后 | 状态 |
|---|---|---|
| `kept_back`、`host_of`、`turned_since`、`next_request`（单独的读，全部四处） | 重读 | 前两处 covered；后两处是同一个函数 |
| `look`、`ending`、`told_again`（办成以后的只读事务） | 重做 | `ending` covered；另两处要前面已经断过一次才走得到，隔几处断第二次的测试走得到它们 |
| 其余只读的 8 处 | 事情还没有办，下一轮再读 | 走得到的由两条测试逐处断过；清单给人看的一处答错误，由他再问 |
| 答复、定时器、「不知道结果」的派发自己提交时断线 | 先看其实成了没有 | covered |

## Red-first

测试与修复同在一个包里，断线用的是假驱动，所以在修复之前的检出 `3c993419` 上换上新测试跑过（SQLite）：办得成的一条红在断点 5、6、32、44，其中 5、6 是等着的那条没人放行，32、44 是答复被扔掉；修了前一样以后只剩 32、44，再修后一样全绿。办不成的一条在这两样修好以后红在断点 38，修了第四处才绿。

在修好的代码上逐处拿掉：`glance` 不重读、`attempt` 不放行、`told_again` 不放行、放行那一步不重做、`ending` 不重做、不看行就记麻烦，六种各自都红。
