# `clear_waiting_timers_in_tx` 进 P1 的排除表（账本 N-218 (1)）

四项事实在 `M4`（`3292a25a`）上重核；这个声明的正文从 `ccf1a692` 起没有变。

| 项 | 内容 |
|---|---|
| 写的对象 | `_ScheduledTrigger_` 的行，删除（`src/migration/computation_succession.mbt:107`）。表名是常量（`:96`）；表不在时不写（`:98`） |
| 哪些行 | `spec_name` 等于给定的计算 id、状态为 `Pending` 或 `Leased`（`:103`）、键带计算计时器的标记（`src/storage/computation_timer_key.mbt:81`）。声明的触发器可以与某个计算同名，它的键没有这个标记 |
| 由谁选定 | 迁移。id 取自前后两份清单的比较：新的有而旧的没有的（`src/migration/computation_succession.mbt:66`），与旧的有而新的没有的（`:75`）。应用的代码不给表，也不给 id。非测试源码里唯一的调用处是 `:82` |
| 属于哪一行人口 | TR-086 与 TR-087，迁移的两个入口（`../lane-c-a6a/reached.txt`） |

不问规则的理由在 N-218 (1)：被清的计算里有新 schema 已经没有的，没有绑定可作属主。
