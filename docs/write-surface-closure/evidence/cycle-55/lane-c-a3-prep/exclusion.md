# P1 在 `ccf1a692` 上多报一个声明：`clear_waiting_timers_in_tx`

- **事实。** 在 `ccf1a692` 的 `src/` 上，`p1/run.sh` 从全部入口出发报出 1 个既不问规则、又不在排除表里的写声明：`REPORT src/migration/computation_succession.mbt:91 clear_waiting_timers_in_tx`。在 `4219524` 上是 0 个。它由提交 `00f55279` 加入。
- **后果。** 设计第 6 节分支 B3 的条件 (1) 因此不成立，`b3.py` 给出的名单是 0 行，A3 一行也不能随组裁定。
- **要由主 agent 与验收者定**：补进排除表，或者改产品代码让它问规则。本步没有改排除表，也没有改 `src/`。

设计 D-19 P1 要求进表的声明写明四件事，下面是读码所得（位置取自 `ccf1a692`）：

| 项 | 内容 |
|---|---|
| 写的对象 | `_ScheduledTrigger_` 的行，删除（`src/migration/computation_succession.mbt:107`） |
| 哪些行 | `spec_name` 等于给定的计算 id、状态为 `Pending` 或 `Leased`、键带计算计时器的标记的行。声明的触发器可以与某个计算同名，它的键没有这个标记（`src/storage/computation_timer_key.mbt:81`） |
| 由谁选定 | 迁移。id 取自前后两份清单的比较：新的一份里有而旧的没有的（换了目标的在内），与旧的有而新的没有的（`src/migration/computation_succession.mbt:66`、`:75`）。应用的代码不给表、不给 id。唯一的调用处是 `clear_leavings_of_earlier_targets_in_tx`（`:82`） |
| 属于哪一行人口 | TR-086 与 TR-087，迁移的两个入口（`../lane-c-a6a/reached.txt` 列出它在两行之下都到达），与同一函数里清内部状态的一处相同 |

- **支持进表的一点**：被清的计算里有新的 schema 已经没有的。`authorize_computation_write` 以 schema 的绑定作属主，对它们没有属主可问。
- **支持问规则的一点**：同一步里清内部状态的 `clear_computation_state_in_tx` 问规则（`:124`）；它处理的是仍在新 schema 里的那些。
- **进表的做法**：把 `exclusion-proposed.tsv` 的那一行加进 `evidence/cycle-53/lane-a/p1/exclusion.tsv`。`exclusion_carry.py` 已知道 `evidence/cycle-55` 的理由是在 `ccf1a692` 上读的，之后声明的正文变了它会报出。
