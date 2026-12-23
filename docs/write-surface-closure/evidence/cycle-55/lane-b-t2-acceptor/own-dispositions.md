# 验收者先写的裁定 · 第 55 圈 B 路，重裁更早锁定的行，第二步（21 行，另 TR-101、TR-164 点名的几句）

写在读工作者的 diff、提交说明与 `evidence/cycle-55/lane-b-t2/` 之前。行取自 `e3aeb939` 的 `population.md`，代码取自 M4 = `3292a25a`，变过的声明与上次裁定的提交取自 `carry-start.tsv`（沿用判定命令，不给行号清单）。

**独立性的边界**：派发指定要读的账本 N-258 (6)、N-260 (1)(2) 已说出工作者的几件结论：归类不变、没有产品缺陷、9 个判断、第 1 节 (viii) 哪几条有话不成立。下面归类不变一项因此不算完全独立；各行哪几句不成立是自己从代码得出的。

## 归类与处置

21 行都不变。HX-042、HX-044 至 HX-051 归范围外（OOS-05）；HX-002、HX-063 至 HX-065、HX-071、HX-072、HX-075 归范围外（OOS-03）；HX-120 归 OOS-12，HX-124 归 OOS-13；HX-056 归交互之内的写；HX-057 归非人口成员；SN-007 归由声明驱动的框架写。没有查出代码不该如此的地方。

## 不再成立、要改的话

| 编号 | 行 | 上次的话 | M4 上 |
|---|---|---|---|
| 甲 | HX-042、HX-044 至 HX-049 | (viii)-2：driver 包「只导入 core 与 debug」，以及「with_transaction 的根门面重导出」一类 | 接口文件另导入 `internal/kernel`；`moon.pkg` 的 native 一侧另有 `cond_var`、`raw_fd`、`types`，js 一侧有 `js_async`。看不到 `storage`、`runtime` 仍成立 |
| 乙 | HX-047 | 「内核持有的 driver 不再经不带能力参数的公开符号交出」 | 不成立：开放 trait 的 `on_setup`（两个）、`before_setup`、`after_setup` 的参数交出内核的 `&DatabaseDriver`（HX-062、HX-073、HX-078、HX-079，OOS-03）。重写时要么删去，要么写出这四处 |
| 丙 | HX-047 至 HX-049 | driver 的 `commit` | 说明多了：提交回答不是 COMMIT 就报错。不改变谁拿到什么 |
| 丁 | HX-002、HX-050、HX-051 | (viii)-4：成员清单、`ERStorage` 的字段清单 | `ERStorage` 多一个私有字段 `no_older_state`，`table_map` 改私有，仍不持有 driver；访问器都带能力 |
| 戊 | HX-002 | 表一次一个事务、回调在事务里 | 结构不变，位置全变；回调只在真的删了行时才调（`src/async_computations/engine.mbt:1558` 起） |
| 己 | HX-056 | (viii)-3；「处理器只在 `Controller::execute_dispatch_attempt_in_tx_inner` 里被取出」；剩下的写是 TR-113 至 TR-121 | 取出处仍一处，但经两条派发路到达（TR-131、TR-101）；四个 G1 类型里 `StorageTransactionScope` 已删 |
| 庚 | HX-057 | 位置；`mutations` 在路 B 只作短路判断；三个引擎的 `after_commit` 不读事件 | 都仍成立。改写 `mutations` 决定的是走不走后面的事件源派发与 `on_due_patches`，都是触发器声明里的写 |
| 辛 | HX-063 至 HX-065、HX-071、HX-072、HX-075 | 「`before_commit` 收到的是派发中的事件数组本身」；六行一处共用的调用点 | 不成立：每个钩子各收一份副本（`src/runtime/controller.mbt:1881`、`src/runtime/scheduler.mbt:2340`、`src/runtime/async_hook.mbt:75`、`:97`）。`before_commit` 只有这一个调用处，由带能力的 `notify_before_commit_in_tx` 调 |
| 壬 | HX-071 | 「内核调用点之一 `protocol.mbt:1653`」 | 这个方法只由带上下文的一个的默认实现转调（`src/runtime/protocol.mbt:2474`），内核不直接调它 |
| 癸 | HX-120、HX-124、SN-007 | 位置；SN-007 的字段清单与 (viii)-8 | 「签名里有 `ExternalBlobStore` 而不带能力的公开函数只有四个构造函数」仍成立；副本 driver 仍只在一处被读（`src/runtime/controller.mbt:4113`）；`setup` 的语句种类不变，取内核 `ERStorage` 的位置仍是 HX-001、HX-062、HX-073、HX-078、HX-079 |
| 子 | TR-101 | 「所写的记录与列由 schema 的个人数据注解决定」；擦除里没有钩子 | 不成立（N-257 (3)）。还删事件行与幂等行，记录由主体 id 选；擦除里有传播、第一阶段钩子与 `PiiErasureHook`（HX-071、HX-072） |
| 丑 | TR-164 | 没有写 `RuntimeHook::before_commit` | 三条逐行删除的路都调（`src/runtime/retention.mbt:208`、`:298`、`:382`）；窗口直删一路没有钩子才走，不调 |

## 重写时必须留下的事实

- **HX-056**：处理器还能经 `ActionWriteContext::schedule_erase_subject` 排入主体擦除（写在 TR-131、TR-101 的尾段），经 `defer_scheduled_trigger` 给出改期时刻（进派发后上下文与幂等行，由 TR-038 排空时据以改期）；这两条不经 TR-113 至 TR-121。上次的依据说剩下的写就是 TR-113 至 TR-121，说窄了。处理器收到的 `InteractionContext` 也可改（OOS-38）。连同：`Get` 被拒、没有声明的名字不会被取到、上下文模块外造不出、借期。
- **HX-057**：三条理由各自的命令；九个读方法不到汇点；三个可变字段里 `interaction_ctx` 内核不据以写，`mutations`、`after_dispatch_context` 只经到期排空影响触发器声明里的写（OOS-20）；TR-142 至 TR-144 已裁定；`rerun_post_commit` 是第二个交出处，它的结果不进派发结果。
- **范围外的行**：交出的是什么、谁拿到、持有它能执行任意 SQL 或任意 `put`、`delete`，登记在哪一条；HX-050、HX-051 要留「内核不调用 `wrap`」与「交回的是调用方自己给的 driver」。
- **SN-007**：写集凭的声明（schema 编译出的表映射）、两张框架表与一个序列、调用方能给什么、别人的 `ERStorage` 配内核 driver 时不增加能力；不发 DML 要在 M4 上自己给出依据，不能只引 (viii)-8。
- **HX-120、HX-124**：绑定只在构造时；副本 driver 只读。

## 判断的计数（照 N-236 (3)）

甲乙一组（driver）一至两个，HX-050 与 HX-051 一个，HX-002 一个，己、庚、辛（含壬）、HX-120、HX-124、SN-007 各一个，子与丑合计一个（N-257 (4) 定）。约 9 至 11 个。
