# Text with half a surrogate pair ends a native process, and is altered on js

```escaped-defect
issue: #23
tier: full
mechanism: target-divergence
module: driver
lanes: contract, pg
status: open
fix-commit: none
```

核对 `2026-12-24-text-with-a-nul-is-cut-short-on-postgres.md` 的同类时发现，没有在那个 PR 里修。

## Escaped defect

- 症状：文本里有不成对的代理项时，native 上把它作为参数交给任一驱动，进程以 `PanicError` 结束，捕获不到；js 上不报错，存下的是 `U+FFFD`。
- 证据（`0c3593a7`，`SELECT CAST(? AS TEXT)`，参数是 `U+D800` 接 `x`）：
  - native，SQLite：`invalid surrogate pair`、`PanicError`，出自 `SqliteDriver::bind_params` 里的 `@utf8.encode`。PostgreSQL 的 `encode_pg_params_native` 用的是同一个函数，只读过代码，没有单独跑。
  - js，SQLite 与 PostgreSQL：读回 `[65533, 120]`。
- 影响：应用收到的文本（例如按长度截断、切开了表情符号的字符串）不经核对写库，能让 native 进程退出。
- 层：driver。
- 根因：`@utf8.encode` 遇到不成对的代理项就中止，驱动没有先核对；js 的编码器则替换掉。
- 最近的现有测试：`src/storage/internal_state_key_test.mbt`，这样的文本只出现在会转义的内部键里。
- 逃逸类别与子类：B1 缺维度。
- 已经挡住的一处：字典的键，由 `ERStorage::admit_key` 拒绝，错误里不带键。
- 同一性质的另一面，没有查全：别的错误会引用应用给的文本（`id`、名字），其中有半个代理项时，native 上把错误编码成 UTF-8 同样会崩溃。
- 建议的修法：四个驱动在绑定文本参数与语句之前拒绝这样的文本，与 `refuse_nul` 同一处。js 上会由「替换后存下」变为报错，是可见的变化，要先定下来。
