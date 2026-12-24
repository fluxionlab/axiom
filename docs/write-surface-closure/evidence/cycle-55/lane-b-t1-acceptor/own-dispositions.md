# 验收者先写的裁定 · 第 55 圈 B 路，重裁更早锁定的行，第一步（20 行）

写在读工作者的 diff 与 `evidence/cycle-55/lane-b-t1/` 之前。行取自 `858f6568` 的 `population.md`，代码取自 M4 = `3292a25a`，变过的声明与上次裁定的提交取自 `carry-start.tsv`（沿用判定命令，不给行号清单）。读过的差异：`de04ad10`、`7a7b9b8a`、`0a81e350` 到 M4 的 `controller.mbt`、`compliance.mbt`、`post_commit.mbt`、`retention.mbt`、`atomic_baseline.mbt`、`row_insert.mbt`、`facade.mbt`、`atomic.mbt`、`er_storage.mbt`、`table_map.mbt`、`relation_writes.mbt`，两份接口文件里的有关符号，以及 M4 上 `context_tx.mbt`、`loan.mbt`、`async_hook.mbt`、`protocol.mbt`、`scheduler.mbt`、`business_transaction.mbt` 的有关各段。

## 归类与处置

20 行的归类、处置都不变，都不带前提。TR-113 至 TR-121、TR-130、TR-131、TR-142 归交互之内的写；TR-001、TR-112、TR-128、TR-129、TR-132、TR-143、TR-144、TR-164 归由声明驱动的框架写。没有查出代码不该如此的地方。

## 不再成立、要改的话

| 编号 | 行 | 上次的话 | M4 上 |
|---|---|---|---|
| 甲 | TR-114、TR-116 至 TR-119 | 「把派发的事件数组 `self.events` 传给它」 | 各方法经 `ActionWriteContext::write` 写：语句收到的是这次写自己的数组 `written`，在自己的保存点里执行；成功之后才由 `record` 追加进 `self.events`，失败或被取消就退回保存点，事件不记 |
| 乙 | TR-113 至 TR-121 | 「在派发事务 `self.tx` 上调」；TR-114 等「15 个字段都是 `priv`」 | `self.tx` 是 `ContextTx`，连接是它里面的 `conn`，写在同一个派发事务里；字段是 16 个，多了 `loan`。「只由处理器在派发事务里用」现在另有借期保证：处理器结束后各方法报错 |
| 丙 | TR-115 | 「只经 `Controller::register_action` 注册的处理器在 `Controller::dispatch` 的事务内收到」 | 业务事务作用域的派发（TR-101）也交给处理器，「只……在 `Controller::dispatch` 的事务内」说窄了 |
| 丁 | TR-113 | 「在派发事务 `self.tx` 上调……事件追加进派发的事件数组」 | 事件仍进入派发的数组，只在写成功之后 |
| 戊 | TR-120、TR-121 | 「之后调 `record_tx_baseline_after_atomic`」 | 移到写成功之后的 `settle` 里；TR-121 仍只在比较成功时。不经守卫、不追加事件两句仍成立，两份台账仍为 `open` |
| 己 | TR-001 | 「`resolve_schema_handles` 先收直接注册的 handle，它们经不带能力参数的 `Controller::register_computation` 进入……所以 setup 也为应用自己注册的、目标不由声明给出的 handle 写初值」 | 不成立：`register_computation` 带 `@kernel.Cap`；不带能力的 `register_declared_computation` 的 handle 须在 schema 里有同一目标的异步绑定，否则 `Unsupported`；id 与目标都钉住 |
| 庚 | TR-001、TR-128、TR-129 | 「由计算族的行在 M-04 末裁定」；写集「按 TR-150–TR-162」 | TR-165、SC-002、SC-015、SC-031 等已裁定，要按现在的状态写。初值的写还包括内部状态（TR-146 至 TR-149）、计时器（TR-145，经钩子）、异步钩子排的任务；只点 TR-150 至 TR-162 说窄了 |
| 辛 | TR-131 | (4)「所写的记录与列由 schema 的 `@pii` 声明决定（与 TR-112 同一私有函数）」 | 不全：同一函数还删交互事件行与 `_DispatchIdempotency_` 的行，选法是主体 id 的记号匹配，不受 `@pii` 限制（TR-112 的 (b)(c)）。这在上次裁定时已是如此 |
| 壬 | TR-131 | 「经别的人口行做的写」一栏与「本行在这些之外只多……」 | 尾段擦除还调 `PiiErasureHook`（HX-071、HX-072），栏里没有，「只多」因此不全。擦除之内也有传播与第一阶段钩子（TR-167、HX-074），两个编号已在栏里 |
| 癸 | TR-131、TR-132、TR-112 | `RuntimeHook::before_commit` 的位置 | 都改经 `Controller::notify_before_commit_in_tx`；该函数带能力，钩子收到的是事件的副本 |

## 仍成立、特意核过的话

- 「全仓唯一的构造点」「非测试调用点有两处」：`ActionWriteContext`、`PostCommitContext` 各一处构造；`execute_dispatch_attempt_in_tx`、`dispatch_with_post_commit_depth`、`dispatch_event_source_with_post_commit_depth` 各两处调用。
- TR-142、TR-143「只多一个深度上限」：成立。两个方法体是一个深度判断加同一个私有函数的调用，选项原样传入。
- TR-130：`internal_credential` 在 TR-131 路上只有可见性闸一处用。
- TR-113「`Protected` 只多放行登记的共有属性守卫列」：`Internal` 也走这一支；放行的是登记了守卫列的共有**属性**，不是守卫列本身。话说得不准，上次裁定时代码已如此。
- TR-132 的 `build_event_source_row_data`、`check_write` 文字没有变；`from_schema` 变的是不与 schema 共享可变部分，列映射不变。
- TR-164：三个删除函数只改了提交前钩子的调用方式。窗口直删的条件没有变。提交前的钩子（HX-075）在这三条路上也被调用，行里没有写；它是别的行的写。
- TR-112 的 (a)(b)(c)、回收与 `after_commit`：没有变，变的是事件数组由调用方给。

## 判断的计数（照 N-236 (3)）

甲乙丁戊同因（写方法改经 `ContextTx` 与借期）计一至两个；丙、己、庚、辛、壬各一个；癸只换调用方式，合一个。约 8 个，在 12 以内。
