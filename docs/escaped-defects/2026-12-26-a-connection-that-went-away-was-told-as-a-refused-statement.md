# 语句发到一半断了线，说成「数据库拒绝了一条语句」

```escaped-defect
issue: #23
tier: full
mechanism: error-classification
module: driver, land
lanes: wbtest, pg
status: closed
fix-commit: 260cbcef85daac6db6475dcd350966993ce53e37
```

## Escaped defect

- 症状：PostgreSQL 的连接在语句进行中断开，新引擎答「the database refused a statement」，并且不再重试。这时还没有提交，重来是安全的。另有一种：服务端说明了要结束会话（SQLSTATE 08 一类，57P01 至 57P03），有的地方当作断线重试，有的地方当作语句被拒。
- 证据：在事务里执行 `pg_sleep`，中途把套接字关掉，两个目标的驱动都报没有 SQLSTATE 的 `QueryFailed`。`land` 的 `stop_of` 对 57P01 答 `Broken`，`run` 的答 `Again`。
- 层：驱动（`src/driver`）；第二种在 `src/internal/land`。
- 根因：
  1. 驱动在发送、刷出、读取失败处，以及拿到没有 SQLSTATE 的致命结果处，已经把连接标成坏的，报的却是 `QueryFailed`。没有 SQLSTATE 的 `QueryFailed` 也用来说语句本身的毛病（例如保存点的名字不合规则），所以上层无从分辨。
  2. 「哪些 SQLSTATE 算断线」写了两份：驱动里一份，`run` 里抄了一份；`land` 里没有。
- 修法：
  - 驱动：连接已坏而服务端没有说话的，报 `ConnectionFailed`。Node.js 自己的错误名（`ECONNRESET`、`EPIPE`）不当作 SQLSTATE。服务端说了话的原样留着。连接没有坏的语句错误不变。
  - `DriverError::lost_connection` 说一个错误是不是断线，名单只在驱动里；`run` 与 `land` 都问它，提交是 `ad94ccb2eb276ed4830561d199911f9aac8d925b`。
- 次序：要先有「提交那一刻断了线，当成没提交又做一遍」的修复。否则这一处一改，提交时断线会更多地被当作可以重来。
- 旧内核：它只对 `RetryableConflict` 重试，见到 `ConnectionFailed` 与见到 `QueryFailed` 一样不重试，所以行为只差错误的名字。
- 最近的现有测试：`src/internal/run/run_wbtest.mbt` 的 `what an error of the database means, and that its text goes no further` 只看 `run` 一份；驱动里结束会话的测试（`pg_driver_test.mbt`）用 `pg_terminate_backend`，那时有 SQLSTATE。
- 逃逸证明：不存在让连接不声不响断掉的测试。应负责的是驱动的白盒测试。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：断线只试过服务端说明了的一种。
- 要补的覆盖：`src/driver/lost_connection_wbtest.mbt`，native 与 js 各真的掐断：语句进行中、两条语句之间、`COMMIT` 之前；`src/internal/land/lost_wbtest.mbt`，每个 SQLSTATE 两处答得一样。

## 类别普查

| 断在哪里 | 驱动报什么 | 状态 |
|---|---|---|
| 两条语句之间断开，再发一条，或再发 `COMMIT`（两个目标） | `ConnectionFailed`。native 上落在发送、刷出还是读取，由 libpq 决定，三处写法相同 | covered |
| 等答复时（native） | `ConnectionFailed` | covered |
| 等答复时（js） | `ConnectionFailed` | covered |
| 读得到结果，结果是没有 SQLSTATE 的致命错误（native） | `ConnectionFailed` | covered：掐断套接字走不到这一支；`src/driver/pg_native_wbtest.mbt` 的 `postgres native: a connection the library gives up while it reads is told as lost` 把套接字换成自己的一头，写进一条长度不对的消息 |
| 服务端结束会话，带 SQLSTATE（两个目标） | `QueryFailed` 带原码 | covered |
| 上一条语句已经断了，再发 | `ConnectionFailed`，没有改 | 不适用 |
| SQLite | 没有连接可断 | 不适用 |

## Red-first

后来补的测试用到修复带来的函数，搬到修复之前编不过，所以驱动的一条在 `260cbcef` 的检出里跑：

- `bash scripts/escape-proof.sh src/driver fcafc32d 'postgres: a connection that goes away*'` → `red [test-failure]`；加 `--target js` 也是 `red [test-failure]`。红在「语句失败，没有 SQLSTATE」。
- 同两条命令在 `260cbcef` 上 → 都是 `green`。
- `bash scripts/escape-proof.sh src/internal/land fcafc32d 'a lost connection is one*'` → `red [test-failure]`；在 `131498e7` 上 → `green`。

两条语句之间断开、`COMMIT` 之前断开、哪些码算服务端说的，这三样没有搬到修复之前跑过；在修好的代码上拿掉修法，它们会红。
