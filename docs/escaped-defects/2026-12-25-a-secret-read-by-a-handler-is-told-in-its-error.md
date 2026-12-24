# 处理函数读到的机密，写进它的错误时原样带出

```escaped-defect
issue: #23
tier: full
mechanism: admission-policy
module: runtime
lanes: pg, facade-e2e
status: closed
fix-commit: 2c09de22
```

登记为 OOS-154。处理函数用 `aggregate` 或分页游标读到的不在此列，仍是 OOS-40、OOS-44。

## Escaped defect

- 症状：`after_dispatch` 用 `ctx.find_records` 读到一行带机密的，再抛 `fail("pin 7319")`，派发、业务事务、`Get`、事件源的错误里都是明文。审计回调、提交后处理函数与副作用相同。
- 层：runtime（各上下文的读方法）。
- 根因：错误按「这次派发见过的机密值」去掉机密，见过什么由各个读方法自己登记。条件与动作的上下文登记了行，`after_dispatch`、审计与提交后的上下文是另外写的，没有登记。每个上下文各写一份，漏了哪一处编译照过。
- 书面依据：升级说明第 6.3 节，所有入口抛出的错误都去掉已知的机密值。
- 最近的现有测试：`src/secrets_in_errors_test.mbt` 的 `what an application raises in any entry point…`。它走的是计算、钩子与维护操作，没有走处理函数的上下文。
- 逃逸类别与子类：B1 缺维度：只按入口分，没有按「谁读的」分。

## 现状表：错误里有没有读到的机密

机密放在另外两行里，派发既不写也不取它们，所以除了这一次读，没有别处知道这个值。「行」指 `find_records`、`find_one`、`find_page` 的行、`find_relations` 的关系自己的列、随行取出的关联行。

| 谁读的 | 报给谁 | 修复前 | 现在 |
|---|---|---|---|
| 条件 | 派发、`Get`、触发器 | 行去掉 | 行去掉 |
| 动作 | 派发、触发器 | 行去掉 | 行去掉 |
| `after_dispatch` | 派发、`Get`、事件源、业务事务（中止的与继续的）、触发器 | **行带出** | 行去掉 |
| 审计回调 | 派发、业务事务、触发器 | **行带出** | 行去掉 |
| 业务事务的函数体 | 业务事务 | 行去掉 | 行去掉 |
| 提交后处理函数 | `post_commit_phase.failures` | **行带出** | 行去掉 |
| 副作用 | `post_commit_phase.failures` | **行带出** | 行去掉 |

触发器一栏看两处：交回的 `FailedRetry`，与库里的 `last_error`。`last_error` 只写错误的种类，修复前后都没有机密；带出的是 `FailedRetry`。

## 大对象：读出的内容

一列同时是机密与 `ExternalBlobRef`，列里只有描述符，内容在别处。处理函数只能用 `Controller::read_external_blob` 读，它不属于哪次派发，读出的内容写进错误就原样带出，而同一行的小机密去掉了。

- 每个上下文加同名的方法 `read_external_blob(descriptor)`：条件、动作、`after_dispatch`、审计、业务事务、提交后处理函数、副作用、计算，与 `on_tasks_deleted` 的上下文。`Controller` 上的留着，给处理函数以外的代码用。
- 是不是机密看描述符：它的地址在已知的机密列里，内容就算机密。这在说出错误时才判断，因为拿到描述符不一定要先读那一行：`after_dispatch` 可以从 `ctx.mutations` 里拿，动作可以从自己写入后交回的行里拿。普通列的内容照样写在错误里。
- `on_tasks_deleted` 的上下文另加 `find_one`、`find_records`、`find_relations`，经它们与 `read_external_blob` 读到的，从它的错误里去掉。`AsyncCleanupHookContext` 因此有了私有字段，应用不能再自己造这个值。
- **上限 65536 字节。** 不超过的与小机密一样，各种写法都认：原文、JSON 里的每一项、字节的十六进制等。超过的只认整段原文（与它在 JSON、`Debug` 里的写法）；只写出其中一项或一段的，认不出来，会带出；超过而又不是 UTF-8 文字的，什么写法都认不出。不超过的只写出一段的，也与小机密一样认不出。
- 上限的由来，在 release 下量的，js 比 native 慢，下面是 js：认全部写法，1 MB 的字节要 0.24 秒，10 MB 要 3 秒。只认整段，10 MB 0.15 秒，整段都在错误里时 1 秒。只在说出错误时才算；没有出错的不花时间，但经上下文读出的内容，不论机密与否，都留在内存里到派发或整个业务事务结束。
- **找的时间与长度成正比，不论内容是什么。** 以前逐个机密、从错误的每一处找起，是两边长度的乘积：内容与错误几乎全是同一个字符，各约 100 KB 与 200 KB，js 要 18 秒，其间整个进程停着。不只这一种：4000 项的 JSON 整个写进错误要 0.5 秒，4000 个小数 0.6 秒，200 个一个套一个的机密对 40 KB 的错误 12.6 秒，项数或长度加倍，时间涨三到六倍。现在所有写法放进一个自动机（Aho–Corasick，`src/internal/secret_values/search.mbt`），错误只扫一遍；小数排好序再找；JSON 里超过 1024 个字符的文字不再当小数读；`params` 里许多字段名去掉机密后相同的，编号接着上一个数。同样的 100 KB 对 200 KB 现在 24 ms，十万项的 JSON 整个写进错误 0.26 秒。
- 这一处的测试：`search_wbtest.mbt` 用四千组随机的短文字，与逐个找的结果逐字比；`secret_values_test.mbt` 的 `to take secrets out takes as long as the texts are…` 与 `many names that are secrets…` 数步数，不看时间：九种内容，长度变十倍，步数不超过十三倍。`a long text is looked through for more than a short one before it` 守住自动机随错误变长而重建，不重建时红。
- 只有一处不是每个字符常数步：须按边界站的写法（数、短的词、一项一项的字节），在同一处可能有许多个套着的都结束，而一个都不成立。加起来仍与长度成正比：一个数最多一个小数点、一个指数，只跨几段数字；字节的每一项都在逗号之后开始，只会因末尾不成立，而那样这一列也就断了；短的词最多十几个字符。后加的两种内容就是这两种最坏的形状。
- 数步数的测试没有修复前可跑，旧代码不数步数；用变体代替，js 与 native 结果相同。把旧的找法放回去、每比一个字符算一步，长度从 1000 到 10000：当时的七种内容里六种红，步数是 88 到 430 倍（同一个字符的，50 万步变成 5000 万步）。小数改回逐个比，「许多小数」红，94 倍；字段名每次从 2 编起，字段名那条红。第七种「一个很长的数」旧的找法也过，只守住以后不变坏；1024 个字符的上限没有测试守住，只量过：JSON 里十万位的数字 4 毫秒，错误里一百万位的 49 毫秒（js）。

## 修复

- 只读的五个上下文（条件、`after_dispatch`、审计、提交后处理函数、副作用）不再各自拿着连接与存储，只拿一个 `HandlerReads`，读与登记都在它里面。以后再加这样的上下文，只能经它读。
- 动作、业务事务与计算在自己的写之间读，读法不同，行用同一个函数 `note_rows_read` 登记。计算的上下文本来就登记 `aggregate` 的结果，没有动。
- 登记的值只用来清洗错误的文字。读到的行、`after_dispatch` 交回的内容与存下的派发结果都没有变。

**测试**：`src/secrets_read_by_a_handler_test.mbt`，四条，每条都写成在 SQLite 与 PostgreSQL 上跑：上表十七格各用七种读法，后两种是大对象的文字与字节；再各用四种错误（内核的、驱动的、`AsyncError` 包着的、`ExternalBlobReadError::Store`）。每一格都核对过那次读确实读到了机密。第三条是计算与 `on_tasks_deleted`，也核对普通列的内容仍在错误里。第四条的描述符不是读来的，是派发自己写的那一行的，动作与 `after_dispatch` 各一次。`src/internal/secret_values/content_elsewhere_test.mbt` 三条：描述符先后登记都认，上限两侧，超过上限的二进制内容。

修复后两种库都通过：SQLite 上 js 与 native，PostgreSQL 上 native。

**red-first 证明**

把 `2c09de22` 之前的 `src/runtime`（其中已有 OOS-148 的修复）放在 `2c09de22` 的测试下面跑，js 与 native 结果相同，只跑 SQLite。

| 测试 | 修复前 | 修复后 |
|---|---|---|
| `what a handler has read of a secret is not told, by whichever read` | red：`after_dispatch`、审计、提交后处理函数与副作用的十一格，读行的五种全部带出；条件、动作与业务事务的函数体的六格，读行的本来就去掉（跑的时候还没有大对象的两种） | green |
| `what a handler has read of a secret is not told, in whichever error` | red：`after_dispatch` 与审计的九格，四种错误都带出 | green |

大对象的方法在 `2127f4f7` 加上，以前没有，没有修复前可跑，用变体代替（js，只跑 SQLite）：去掉登记，十七格都带出大对象的文字与字节，第三条也红；去掉 `on_tasks_deleted` 的清洗，第三条红。

**类别普查**：`RecordReader` 的实现有八个。上表七个；第八个是 `Controller` 自己，它的读方法不属于哪次派发，见下。计算的上下文以前就登记了行与聚合。

**新的公开成员**：`read_external_blob` 在八个上下文上（条件、动作、`after_dispatch`、审计、业务事务、提交后处理函数、副作用、计算）；`AsyncCleanupHookContext` 上的 `find_one`、`find_records`、`find_relations`、`read_external_blob`；包之间用的 `@runtime.HandlerReads`，它的 `within` 与 `redact` 要 `Cap`，应用造不出来，也不在 `src/facade.mbt` 里。

**没有做的**

- **处理函数用 `aggregate` 读到的，与分页游标里的**，照旧会带出，是 OOS-40、OOS-44，按负责人 2026-12-24 的裁定不在旧入口上修。上表跑的时候也试了这两种，十七格都带出。
- **处理函数不经上下文、直接用 `Controller` 读到的**，内核不知道是哪次派发读的，仍会带出。
- **`before_commit` 钩子，与 `on_tasks_deleted` 里仍直接用 `ctx.tx`、`ctx.storage` 读的**，内核看不见读了什么。后一处跑过：先这样读到那一行，再抛 `DriverError::QueryFailed` 或 `fail(…)`，`MaintenanceFailed` 里是明文；抛 `RuntimeError::ActionFailed` 的只写错误的名字。改用上下文的方法读就去掉。
- **`after_dispatch` 换个名字把机密交回的**，照原样交回、照原样存，是第 6.4 节写明的（OOS-129）。
