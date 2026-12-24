# 第 55 圈 D 路重裁第五步：验收者的独立裁定

写下本文件之前读过：起点 `4658a5f4` 上的人口文件、账本 N-236、N-243、N-244、N-245、N-247、N-249 至 N-252 与 OOS-09、OOS-11，任务分支上的 N-253（派发要求读；它写了改话的行数是 10、归类不变，没有写是哪几行），设计契约 1 C 类，M4 `3292a25a` 的 `src/`，与 `git diff` 各行上次裁定的提交到 M4 的源码差异。提交列表里看到了工作者几个提交的标题。没有打开工作者的 diff 与证据目录。

`carry_segments.py` 对 86 行的输出：重裁 84，沿用 2（HX-092、HX-115）。86 行的起点文字全部读过，不是抽样。

## 变过的声明，与它使哪一类话不再成立

| 声明 | 差异 | 不再成立的话 | 引到它而写了这类话的行 |
|---|---|---|---|
| `Scheduler::initialize_all_with_async_hooks`、`Scheduler::propagate_with_async_hooks` | `pub` 去掉，能力参数去掉；`hooks` 的类型改为包内的 `RuntimeHooks`；初始化一支改为先造不带钩子的上下文再换上钩子 | 「签名带 `@kernel.Cap`」「处置：加闸」「能力由本行铸造」，与 `.mbti` 里这两个函数的位置 | TR-165、SC-015、SC-016、SC-017、TR-127 |
| `Controller::register_hook`；`OutboxEngine::attach`、`ScheduledTriggerEngine::attach`、`ExternalProcessEngine::attach` | 三个 `attach` 改经新的 `Controller::register_engine_hook`（带能力）登记，它同样先调 `on_registered` | 「引擎登记到控制器时由 `on_registered` 比较」之后只列 `register_hook` 与 `register_pii_erasure_hook` 两个登记处：漏了 `attach` 现在走的一个 | TR-017、TR-026、TR-027、TR-037 |
| `type Scheduler` | `source_map` 改为私有；`Controller::build_source_map` 每次另算一份 | 「公开字段 `source_map` 应用能改，登记为 OOS-11」 | SC-001 |
| `Controller::rebuild_context`、`ComputationContext::new` | 钩子不再经 `new` 的参数给，改为造好之后换上 | 「钩子经 `new` 给」 | 没有。SC-007 至 SC-009 写的是「把这个值（属主）交给 `new`」与「这个上下文带着控制器的钩子」，都成立；HX-203「调一次 `new`，把造出的上下文交出」不错，写成「换上本控制器的钩子之后交出」更准，不必改 |
| `ComputationContext::schedule_timer` | 引擎的钩子不再经 `run_inside`，应用的仍经它；借出的上下文、属主、问规则与先后都不变 | 「每个钩子运行时外面的上下文都被拒绝」一类 | 没有 |
| `ComputationContext::table_map` | 加收能力参数 | 「回调经 `table_map()` 拿到映射」 | 没有（OV-014 是按位置引到的） |
| `ComputationContext::with_full_old_record_entities`、`for_runtime_hook`、`resolve_runtime_update_policy`、`apply_computation_output`、`tell_async_scheduled`，`type ComputationContext`、`type Controller`、`type ActionWriteContext`、`Controller::new` | 只有钩子数组的类型变，与取映射的写法 | 没有 | 没有 |
| `EntityToTableMap::from_schema` | 末尾给约束与索引各自的条件另取一份 | 「映射与 schema 共用条件」 | 没有；TR-151 至 TR-153 引的是外键列登记为实体的列 |
| `schema_declares_async_computation_on` | 删去 | 写到它的话 | 没有；TR-093 是按位置误引到的，正文没有它 |

`on_registered` 在非测试源码里有三个调用处（`src/runtime/controller.mbt:1419`、`:1431`、`:1576`）；`.source_map` 在 `src/runtime` 之外没有读处；八份 `.mbti` 里检索不到 `with_async_hooks`。

## 我认为要改话的行，10 行

TR-017、TR-026、TR-027、TR-037（登记处补上 `register_engine_hook`）；TR-127（TR-167 的处置与能力一句）；TR-165（处置改为「改为私有」，由 `.mbti` 里检索不到核对）；SC-001（`source_map` 一句）；SC-015、SC-016、SC-017（「本函数自身带 `@kernel.Cap`」）。

其余 76 行只有位置变。归类 86 行都不变；没有应当关闭而标了保留的行。

## 间接靠钩子、计时器、借出的上下文成立的行

TR-013、TR-016、TR-036、TR-093、AD-011、HX-092、HX-115、HX-174、HX-203、OV-005、OV-011、OV-014 至 OV-016、OV-018：逐行读过。它们依的是四件事：借出的上下文与原来的同一个属主（`ComputationContext::lend` 不改 `active_owner`；计时器一支是 `..self`）；写先问规则（`ComputationContext::write` 与 `authorize_write`）；计时器的请求先问规则再交给钩子；应用自己的钩子也收到给钩子用的上下文与事务连接。四件在 M4 上都成立，引擎的钩子改走 `register_engine_hook` 不影响。都不改话。

## 判断的计数

照 N-236 (3)：登记处一句 1，`source_map` 一句 1，SC-015 至 SC-017 一句 1，TR-127 一处 1，TR-165 的处置 1，共 5。
