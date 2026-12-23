# 本步的行：变过的声明、改了什么、判断、归类

「变过的声明」是读过差异、与依据的话有关的；命令报出的全部在 `carry-before.txt`（其中多数是不带路径的 `:行号` 在别的文件里的误报）。判断的编号见 `proposal.md` 第 2 节；「无」是没有话因代码而改，理由见第 3 节。处置都没有变：HX-057 是「不适用」，其余是「不关闭」。

| 行 | 变过的声明 | 改了的话 | 判断 | 归类 |
|---|---|---|---|---|
| TR-101 | 无（N-257 点名） | 尾段擦除所写的记录与列由谁决定；漏列的擦除钩子；「写哪些对象由声明决定」 | 1、2、3 | 交互之内的写 |
| TR-164 | `Controller::notify_before_commit_in_tx`（新） | 补上逐行删除之后都调 `before_commit` | 4 | 由声明驱动的框架写 |
| HX-063 | trait `AsyncTaskLifecycleHook`；`notify_sync_output_produced`（新） | 事件数组一句；注册入口 | 4、5 | 范围外并已登记 |
| HX-064 | 同一 trait；`notify_async_scheduled`（新） | 同上 | 4、5 | 范围外并已登记 |
| HX-065 | 同一 trait；`detached_events`（新） | 同上 | 4、5 | 范围外并已登记 |
| HX-071 | trait `PiiErasureHook`（多了 `on_registered`） | 同上 | 4、5 | 范围外并已登记 |
| HX-072 | 同一 trait；`notify_pii_erasure_hooks_with_context_in_tx`（带能力） | 同上 | 4、5 | 范围外并已登记 |
| HX-075 | trait `RuntimeHook`；`notify_before_commit_in_tx` | 同上 | 4、5 | 范围外并已登记 |
| HX-002 | `cleanup_async_tasks`、`cleanup_single_task_table_in_tx` | 只有位置 | 无 | 范围外并已登记 |
| HX-042 | `with_isolated_pg_db` 的位置、`PostgresDriver::open` | 去掉「内核持有的 driver 交出的位置」一句 | 6 | 范围外并已登记 |
| HX-044、HX-045、HX-046 | `PostgresDriver::open`、trait `DatabaseDriver`、`Controller::new` | 同上 | 6 | 范围外并已登记 |
| HX-047 | trait `DatabaseDriver` | 同上；「内核持有的 driver 不再经不带能力参数的公开符号交出」改为写明两种来路，补 OOS-03 | 6 | 范围外并已登记 |
| HX-048、HX-049 | trait `DatabaseDriver` | 去掉「内核持有的 driver 交出的位置」一句 | 6 | 范围外并已登记 |
| HX-050 | 自己的声明没有变 | 「不是内核持有的对象」去掉，补 OOS-03 | 6 | 范围外并已登记 |
| HX-051 | 自己的声明没有变 | 补 OOS-03 | 6 | 范围外并已登记 |
| HX-056 | `execute_dispatch_attempt_in_tx_inner`、`ActionWriteContext` | 剩下的写不只 TR-113 至 TR-121 | 7 | 交互之内的写 |
| HX-057 | `Controller`、`dispatch_with_post_commit_depth`、`drain` 一路的位置 | 回调收到上下文的途径有两条 | 8 | 非人口成员 |
| HX-120 | `ERStorage::new`、`Controller::new` | 只有位置 | 无 | 范围外并已登记 |
| HX-124 | `Controller`、`dispatch_with_post_commit_depth`、`execute_readonly_get_dispatch` | 只有位置 | 无 | 范围外并已登记 |
| SN-007 | `ERStorage`（`table_map` 改私有）、`Scheduler::initialize_all`、`Scheduler::propagate`（带能力） | `ERStorage` 出现的位置 | 9 | 由声明驱动的框架写 |
