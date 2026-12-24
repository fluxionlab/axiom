# Text with half a surrogate pair ends a native process, and is altered on js

```escaped-defect
issue: #23
tier: full
mechanism: target-divergence
module: driver, storage, runtime, async_computations, migration
lanes: contract, pg, facade-e2e
status: closed
fix-commit: d4534b5796a2994b30a8c35862e1d185db8c9316
```

核对 `2026-12-24-text-with-a-nul-is-cut-short-on-postgres.md` 的同类时发现，单独修复。`write-surface-closure` 的 OOS-29 说的是同一件事。

## Escaped defect

- 症状：文本里有不成对的 UTF-16 代理项（半个字符）时，native 上把它交给任一驱动，进程以 `PanicError` 结束，捕获不到；js 上不报错，存下的是 `U+FFFD`。
- 证据（`4550840f`）：
  - native：参数、语句、SQLite 的路径、PostgreSQL 的地址，四种都以 SIGABRT 结束，出自 `@utf8.encode`（`invalid surrogate pair`）。SQLite 与 PostgreSQL 都实际跑过。
  - js：参数与语句照常执行，存下 `U+FFFD`；SQLite 打开了名字被换过的文件。
- 影响：应用收到的文本（例如按长度截断、切开了表情符号的字符串）不经核对写库，能让 native 进程退出；js 上存下、比较的是另一个值。
- 层：driver。错误文字与库外的大文本在 storage、runtime、async_computations、migration。
- 根因：这样的文本没有 UTF-8 形式。`@utf8.encode` 遇到它就中止，js 的编码器替换它，驱动在编码之前没有核对。
- 最近的现有测试：`src/storage/internal_state_key_test.mbt`，这样的文本只出现在会转义的内部键与字典的键里。
- 逃逸证明：该测试在 `4550840f` 上通过（该提交已合入 main）。结论是「green：测试跑了，但看不见」。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：测试机制正常，缺的是「文本没有 UTF-8 形式」这一维。

## 修复

拒绝，不替换。替换会让两个不同的值变成同一个，`id` 与条件尤其不行。

- **驱动**：`refuse_unheld_text`（原 `refuse_nul`，两种字符在一处核对）在准备或发送语句之前核对语句与每个文本参数，报 `QueryFailed(sqlstate="22021")`，指出是第几个参数，不带出值。四个驱动共用，什么都没有发出，连接与事务仍然可用。路径与地址由 `refuse_unheld_address` 核对，报 `ConnectionFailed`。
- **存在库外的大文本**：超过 `ExternalBlobRef` 阈值的文本不经过驱动，进数据库的只有引用。现在在交给大对象存储之前拒绝：列报 `InvalidRecord`，请求内容报 `InvalidPayload`。
- **错误与失败记录**：它们说明发生了什么，不是值，所以用 `U+FFFD` 代替那半个字符。若也拒绝，发件箱条目、定时触发器与迁移的失败就记不下来，条目会一直重领，迁移会停在 `Running`。
- **秘密值**：错误里的半个字符换掉之后，按原文找不到带半个字符的秘密值，所以抹去时也按换过的样子找。这是本次改动带来的，不是原有的缺陷。
- 判断只有一处，`src/internal/text`；`internal_state_key.mbt` 里原有的一份已删。

**测试**

- `src/driver/half_a_surrogate_pair_test.mbt`：语句与参数，池上与事务里；之后仍能写入并提交；路径与地址；成对的代理项、紧邻它们的文本、中文与 `U+FFFD` 本身原样存取。
- `src/half_a_surrogate_pair_test.mbt`：动作里的 11 种读写、交互与事件源的请求、大文本、三种失败记录、38 种会引用调用方文本的错误，以及读不懂的外部过程的回答。
- `src/migration/half_a_surrogate_pair_wbtest.mbt`：迁移失败的记录。

**red-first 证明**（修复前 `4550840f`；命令是 `bash scripts/escape-proof.sh --target <t> <包> 4550840f "<测试名>"`；native 会结束进程，所以逐个跑。测试文件用 `d24bc563` 里的：之后合入了只读的声明类型，现在的写法在 `4550840f` 上编译不过，断言没有改。修复后是在本分支上用 `moon test -f` 跑的同一批测试）

| 测试 | native，修复前 | js，修复前 | 修复后，两个目标 |
|---|---|---|---|
| driver：`SQLite: half a surrogate pair…` | SIGABRT，没有计数 | red | green |
| driver：`PostgreSQL: half a surrogate pair…` | SIGABRT，没有计数 | red | green |
| driver：`SQLite: a path with half…` | SIGABRT，没有计数 | red | green |
| driver：`PostgreSQL: an address with half…` | SIGABRT，没有计数 | red | green |
| driver：`whole surrogate pairs…`（对照） | green | green | green |
| 门面：`a write with half…` | SIGABRT，没有计数 | red | green |
| 门面：`a request with half…` | SIGABRT，没有计数 | red | green |
| 门面：`a large text with half…` | SIGABRT，没有计数 | red | green |
| 门面：`a failure told with half…` | SIGABRT，没有计数 | green：js 本来就换成同一个 `U+FFFD` | green |
| 门面：`no error that leaves the kernel…` | SIGABRT，没有计数 | red | green |
| 门面：`a secret with half…` | red | red | green |
| 门面：`an outbox handler's error…` | SIGABRT，没有计数 | red | green |
| 门面：`an answer with half…` | red | red | green |
| migration：`a migration's failure told with…` | SIGABRT，没有计数 | red | green |

`escape-proof.sh` 在进程中止时只说「could not read the test summary」，所以没有它的 red 结论；中止时正在运行的就是所列的测试。

**类别普查。** 文本离开内核、要成为 UTF-8 的地方：

| 位置 | 状态 |
|---|---|
| `pg_native.mbt` 与 `sqlite_native.mbt` 的 `@utf8.encode`：语句、`Text` 参数 | covered：之前先过 `refuse_unheld_text` |
| 同上：路径、地址 | covered：之前先过 `refuse_unheld_address` |
| 同上：整数、浮点数、十进制数、布尔、字节（十六进制） | 不适用：编码后只有 ASCII |
| 同上：`pg_getenv` 的名字 | 这次漏掉：当时以为都由代码写死，但它就是公开的 `get_env`。`cc906a91` 起有半个字符的名字返回 `None`，native 与 js 相同 |
| `pg_common.mbt` 的 `fnv1a32_hex` | 不适用：只用于测试库的名字，输入是工作目录 |
| js 的两个驱动：语句、参数、路径、地址 | covered：同样的两个函数 |
| 大对象存储：列、请求内容 | covered |
| 库里记失败原因的列：发件箱与定时触发器的 `last_error`、迁移的 `error_message`（全部三处） | covered |
| 后台进程的 `outbox_errors` | covered |
| 各公开入口的错误 | 这次覆盖 38 种，复查又找出 17 处，见 `2026-12-24-json-with-half-a-surrogate-pair-ends-the-process.md` |
| 后台引擎的事务里抛出的错误 | covered：统一在 `run_in_retryable_framework_transaction` 的出口处理 |
| `core/sha256.mbt` | 不适用：自己编码，不中止，不同的文本仍得不同的摘要 |
| `println` 与 `Debug` | 不适用：native 实测不中止 |
| `Json::stringify` | 这次漏掉：只试了末尾的前半个字符，得出「不中止」。见 `2026-12-24-json-with-half-a-surrogate-pair-ends-the-process.md` |
| schema 里的名字 | 建表时由驱动拒绝。编译 schema 的错误可能原样引用这样的名字，它由开发者写在代码里，没有处理 |

`src` 里除驱动外没有别处调用 `@utf8.encode`。

**开销。** 最初的核对在 native 上一次看一个单元。那时只量了驱动里的一次核对，把得到的比例写成「上限」，这不对：派发一次，同一段文本要在写成 JSON 之前、记事件时与交给驱动时各核对一遍，10 万字符的载荷因此慢了一倍多。现在 native 一次看 64 个单元：10 万单元由 25.6 微秒降到 2.4 微秒，几个字符的短文本由 7.5 纳秒变成 8.1 纳秒。js 用引擎自带的 `isWellFormed`，没有改。核对几遍没有减少，每一遍已经很便宜。

整条路上量的（`--release`，SQLite 内存库，三个版本交错跑 7 轮取中位数，单位微秒；当时机器上还有别的会话在用，负载约 12，百分之几的差别分不清）：

| 操作 | native：修复之前 `0e28eaad` | 逐个看 `e1ad1003` | 现在 | js：修复之前 | 现在 |
|---|---|---|---|---|---|
| 派发，载荷有 10 万个 ASCII 字符，存一行 | 103 | 233 | 117 | 290 | 293 |
| 派发，短载荷 | 19.5 | 19.5 | 19.5 | 39.5 | 40.5 |
| 规范 JSON，4 个 11 万单元的文本 | 105 | 230 | 120 | 725 | 760 |
| 规范 JSON，1000 个短文本 | 250 | 257 | 262 | 312 | 345 |
| 按 `id` 查一次 | 4.0 | 4.2 | 3.8 | 7.0 | 7.2 |

这张表量在 `8ffc5696` 上。`cc906a91` 把写 JSON 之前的核对由递归改成显式栈，之后没有重量整条路，只单独量了这一步（`--release`）：三个字段的小对象 native 由 59 变成 79 纳秒、js 由 56 变成 70 纳秒，多出的是一个数组；1000 个短文本 native 由 4.9 降到 4.3 微秒、js 由 12.8 降到 7.3 微秒；200 行对象 native 由 24.6 降到 20.7 微秒、js 由 23.4 降到 19.1 微秒。

PostgreSQL 上还要找 NUL，那是上一个修复就有的：js 上 100 万单元合计 1.1 毫秒，几乎都是找 NUL，比 SQLite 上写入同样长的 ASCII 还慢五倍，可以另行改进。库外大文本的列每次写入多核对一遍，只在声明了 `ExternalBlobRef` 的列上。

**OOS-29。** 用它原来的两个探针（`evidence/cycle-52/lane-a/probes/`）在修复后重跑，native 与 js 结果相同：

| 情形 | 当时 | 现在 |
|---|---|---|
| NUL，SQLite | 原样存下 | 不变，SQLite 能存 |
| NUL，PostgreSQL | native 存成另一个 `id`；js 拒绝 | 拒绝（由上一个修复关闭） |
| 半个代理项，SQLite | native 进程退出；js 存成另一个 `id` | 拒绝 |
| 半个代理项，PostgreSQL | 同上 | 拒绝 |

写入一侧，这次修复时还剩一处：要先写成 JSON 的值，由 `2026-12-24-json-with-half-a-surrogate-pair-ends-the-process.md` 关闭。以前在 js 上已经换成 `U+FFFD` 的数据，与本来就是 `U+FFFD` 的分不开，不能自动找回。
