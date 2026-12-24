# The native PostgreSQL driver cuts text short at a NUL

```escaped-defect
issue: #23
tier: full
mechanism: target-divergence
module: driver, storage
lanes: pg, facade-e2e, contract
status: closed
fix-commit: 6c7b327e37f86c98092d6ec23308e459e624876f
```

复核 `2026-12-20-action-context-atomic-writes-skip-derived-guard.md` 的修复时发现，是更早就有的缺陷，在同一个 PR 里修复。不另开 issue。

## Escaped defect

- 症状：native 上，PostgreSQL 的文本参数在第一个 NUL 处被截断，没有报错。列值存成前半截；条件、`id` 与字典的键变成另一个值，读写到另一行。js 上同样的参数报 `22021`。
- 证据（`0c3593a7`，native，PostgreSQL）：
  - 归属守卫被绕过：`atomic_increment(GlobalKey("inline_key\u{0}x"), Int(5))` 把计算拥有的 `inline_key` 由 1 改成 6，`Protected` 交互也一样。守卫比的是完整的键，数据库收到的是 `inline_key`。
  - `INSERT INTO t VALUES ($1, $2)`，第二个参数是 `"a\u{0}beyond"`：成功，存下 `a`。
  - SQL 语句本身走同一条路：`DELETE FROM t \u{0} WHERE id = 'beyond'` 会当作 `DELETE FROM t` 执行。框架拼的 SQL 里，外来的文本都在引号之内，截断之后是语法错误，不会悄悄执行；只有直接写 SQL 的一方会碰到。js 上这样的语句报 `08P01`，并把连接标为已坏。
  - 连接地址也一样：`…/axiom_default\u{0}beyond` 连上了 `axiom_default`。
- 层：driver（截断）；storage（没有拒绝数据库存不下的键）。
- 根因：`libpq` 的文本参数是 C 字符串，`encode_pg_params_native` 把 MoonBit 的字符串原样交过去，没有核对其中有没有 NUL。`src/storage/internal_state_key.mbt` 已经知道这件事（`stored_unchanged`），但只用在计算内部状态的键上。
- 最近的现有测试：`src/driver/pg_driver_test.mbt` 的 `full SqlValue roundtrip`，文本里有中文、表情与引号，没有 NUL；`src/storage/internal_state_key_test.mbt`，NUL 只出现在会转义的内部键里。应负责的 lane：pg。
- 逃逸证明：两者在 `0c3593a7` 上通过（该提交的 `bash scripts/ci.sh` 退出码 0）。结论是「green：测试跑了，但看不见」。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：测试机制正常，缺的是「文本里有数据库存不下的字符」这一维。

## 修复

- **驱动**：`refuse_nul` 在发送之前核对语句与每个文本参数，有 NUL 就报 `QueryFailed(sqlstate="22021")`，指出是第几个参数，不带出值。native 与 js 共用，所以两边的结果相同：什么都没有发出，事务仍然可用。地址里有 NUL 报 `ConnectionFailed`。
- **字典的键**：`ERStorage::admit_key` 是按键访问字典的唯一入口，现在拒绝数据库不能原样存下的键，报 `InvalidRecord`：PostgreSQL 上是 NUL；两种库上都包括不成对的代理项（js 会把它换成 `U+FFFD`，也就成了另一个键）。SQLite 能存 NUL，带 NUL 的键在那里是一个独立的键，照常使用。错误里不带那个键：半个代理项写进日志时，native 又会崩溃（`0a204a4b`）。

**测试**

- `src/driver/text_with_a_nul_test.mbt`：8 种语句，池上与事务里、`query` 与 `execute`；事务之后仍能提交；连接地址。
- `src/text_with_a_nul_test.mbt`：门面上的列值、条件、`id`、键，读、建、改、删与两种原子写，SQLite 与 PostgreSQL。
- `src/action_atomic_write_owned_target_test.mbt` 的 `… with a NUL in its key leaves the owned one alone`，`Public` 与 `Protected`。
- 同一文件的 `… with half a surrogate pair in its key fails the dispatch`：动作不接错误，派发正常返回，错误里没有半个代理项。
- `src/storage/internal_state_key_test.mbt` 的 `a key with a NUL is refused by every access on PostgreSQL…` 与 `a key with half a surrogate pair is refused by every access`，全部访问方式。

**red-first 证明**（修复前 `0c3593a7`，修复后 `0a204a4b`；前两组在 `ac74abbd` 上跑，之后没有改到它们测的代码；native 与 js）

| 命令（`bash scripts/escape-proof.sh --target <t>` 之后） | 目标 | `0c3593a7` | 修复后 |
|---|---|---|---|
| `src/driver <ref> "*NUL*"` | native | red（0 过 / 2 败） | green（2 过 / 0 败） |
| `src/driver <ref> "*NUL*"` | js | red（0 过 / 2 败） | green（2 过 / 0 败） |
| `src <ref> "*a NUL*"` | native | red（0 过 / 2 败） | green（2 过 / 0 败） |
| `src <ref> "*a NUL*"` | js | red（0 过 / 2 败） | green（2 过 / 0 败） |
| `src/storage <ref> "*a key with a NUL*"` | native | red（0 过 / 1 败） | green（1 过 / 0 败） |
| `src/storage <ref> "*a key with a NUL*"` | js | red（0 过 / 1 败） | green（1 过 / 0 败） |
| `src/storage <ref> "*a key with half*"` | native | 进程以 `PanicError` 结束，没有计数 | green（1 过 / 0 败） |
| `src/storage <ref> "*a key with half*"` | js | red（0 过 / 1 败） | green（1 过 / 0 败） |
| `src <ref> "*half a surrogate pair in its key*"` | native | 进程以 `PanicError` 结束，没有计数 | green（1 过 / 0 败） |
| `src <ref> "*half a surrogate pair in its key*"` | js | red（0 过 / 1 败） | green（1 过 / 0 败） |

两组代理项的测试在 native 修复前崩溃，是因为它到了 `@utf8.encode`，所以没有计数。

**类别普查。** `src/driver/pg_stub.c` 里把 MoonBit 的字节当 C 字符串用的全部位置（`axiom_pg_dup_bytes_cstr` 的调用者）：

| 位置 | 内容 | 状态 |
|---|---|---|
| `axiom_pg_params_push_text` | 参数：文本 | covered |
| 同上 | 参数：整数、浮点数、十进制数、布尔、字节（十六进制） | 不适用：编码后没有 NUL |
| `axiom_pg_send_query` | 语句 | covered |
| `axiom_pg_connect_start` | 地址 | covered |
| `axiom_pg_getenv` | 环境变量的名字 | 不适用：不进数据库，名字由调用方写死 |

其它驱动（实测，native 与 js）：SQLite 的文本参数原样存下 NUL。SQLite 的语句在 NUL 处结束，这是 SQLite 自己的规则；框架拼的 SQL 里外来文本都在引号之内，结果是语法错误。

不成对的代理项作为普通的值，另有问题，见（`refuse_nul` 在那里改名为 `refuse_unheld_text`）`2026-12-24-half-a-surrogate-pair-ends-a-native-process.md`。
