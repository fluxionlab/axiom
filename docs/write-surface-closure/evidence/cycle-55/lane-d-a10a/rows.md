# A10 第一部分：每行的归类、判断的计数、引到的声明

验收者先自己裁定，再打开本文件：它写着归类。声明都在 `b6663a91` 的 `src/`，`T::m` 是方法。

| 行 | 归类 | 判断 | 引到的声明（除本行自己的定义） |
|---|---|---|---|
| HX-169 | 非人口成员 | 1 | 无（符号已不存在） |
| HX-170、HX-173、HX-175、HX-176、HX-178、HX-182、HX-192、HX-194 | 非人口成员 | 2 | 无 |
| HX-171 | 非人口成员 | 2 | `sequence_of_owner` |
| HX-180 | 非人口成员 | 2 | `escape_key_part` |
| HX-181 | 非人口成员 | 2 | `read_key_part`、`read_key_number`、`unescape_key_part` |
| HX-195 | 非人口成员 | 2 | `merged_inputs_of` |
| HX-174 | 由声明驱动的框架写 | 3 | `ComputationContext::authorize_write`、`authorize_computation_write`、`ComputationContext::own_timer`、`ScheduledTriggerEngine` 的 `on_schedule_timer`、`cancel_scheduled_trigger_by_key_in_tx`、`upsert_scheduled_trigger_in_tx` |
| HX-177、HX-179 | 非人口成员 | 4 | 无 |
| HX-183 | 本项关闭（处置：加闸） | 5 | `internal_state_namespace` |
| HX-184 | 非人口成员 | 6 | 无（与 HX-151 同一个符号） |
| HX-191 | 非人口成员 | 7 | `ControllerBoundHook` 的 `keeps_tasks_of` |
| HX-193 | 本项关闭（处置：加闸） | 8 | `ERStorage::set_global_value_in_tx` |
| HX-196 | 由声明驱动的框架写 | 9 | `Controller::driver` |

判断 2 是孪生：不发语句、不铸造能力的公开函数，各行只差命令给出的事实。判断 4 是孪生：类型与常量。合计 9。

B 路改过的声明（`lane-b-half-write/changed-declarations.txt`）没有一个在本表里。
