# 本步的行：变过的声明、改了什么、判断、归类

「变过的声明」是读过差异、与依据的话有关的；命令报出的全部在 `carry-before.txt`（其中多数是不带路径的 `:行号` 在别的文件里的误报）。判断的编号见 `proposal.md` 第 2 节；「无」是没有话被判为不成立，理由见第 3 节；这三行的文字同样是重写的，丢了哪些句子见本文件末段。处置都没有变：HX-057 是「不适用」，其余是「不关闭」。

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
| HX-002 | `cleanup_async_tasks`、`cleanup_single_task_table_in_tx` | 去掉 (viii)-4 的复核与「与 HX-078 同一处置」，其余换位置 | 无 | 范围外并已登记 |
| HX-042 | `with_isolated_pg_db` 的位置、`PostgresDriver::open` | 去掉「内核持有的 driver 交出的位置」一句 | 6 | 范围外并已登记 |
| HX-044、HX-045、HX-046 | `PostgresDriver::open`、trait `DatabaseDriver`、`Controller::new` | 同上 | 6 | 范围外并已登记 |
| HX-047 | trait `DatabaseDriver` | 同上；「内核持有的 driver 不再经不带能力参数的公开符号交出」改为写明两种来路，补 OOS-03 | 6 | 范围外并已登记 |
| HX-048、HX-049 | trait `DatabaseDriver` | 去掉「内核持有的 driver 交出的位置」一句 | 6 | 范围外并已登记 |
| HX-050 | 自己的声明没有变 | 「不是内核持有的对象」去掉，补 OOS-03 | 6 | 范围外并已登记 |
| HX-051 | 自己的声明没有变 | 补 OOS-03 | 6 | 范围外并已登记 |
| HX-056 | `execute_dispatch_attempt_in_tx_inner`、`ActionWriteContext` | 剩下的写不只 TR-113 至 TR-121 | 7 | 交互之内的写 |
| HX-057 | `Controller`、`dispatch_with_post_commit_depth`、`drain` 一路的位置 | 回调收到上下文的途径有两条 | 8 | 非人口成员 |
| HX-120 | `ERStorage::new`、`Controller::new` | 换位置，两句合并 | 无 | 范围外并已登记 |
| HX-124 | `Controller`、`dispatch_with_post_commit_depth`、`execute_readonly_get_dispatch` | 去掉 (viii)-6 与 `$D` 边表的两条命令，两段合并，其余换位置 | 无 | 范围外并已登记 |
| SN-007 | `ERStorage`（`table_map` 改私有）、`Scheduler::initialize_all`、`Scheduler::propagate`（带能力） | `ERStorage` 出现的位置 | 9 | 由声明驱动的框架写 |

## 重写的 21 行丢了哪些句子

`python3 -B docs/write-surface-closure/evidence/cycle-55/lane-b-t2/dropped.py e3aeb939` 把旧依据按句切开，列出新文字里没有相近一句的，输出在 `dropped.txt`（只是缩短或并句的也会列出）。按种类说明为什么不需要：

| 丢了的句子 | 行 | 为什么不需要 |
|---|---|---|
| 「满足 1 节 (viii)-N 的共用条件」与随后的复核（`.mbti` 行的清单、driver 包的导入、`Controller` 的公开字段、`ERStorage` 不持有 driver） | HX-002、HX-042、HX-044 至 HX-051、HX-056、HX-124、SN-007 | 主 agent 定了不引。只交出事务连接或 driver 的行，归类凭「交出的是什么、剩下的写是原始 SQL、登记在哪里」；同组还有哪些行、别的行交出什么，都用不到 |
| 旧提交的开头、premises.txt 的节号、「仍」「与上文同构」、第 29 圈比对的原因 | 全部 | 只说明两段旧文字的关系；现在只有一段 |
| 「N 行是孪生行，合计 1 个判断」 | HX-044 至 HX-046、HX-048、HX-049、六个钩子行 | 说的是上次怎样计数，不是归类的理由 |
| 「与已锁定的 HX-078 同一处置」；「与暂定类别（规则 C1）相同」 | HX-002、六个钩子行 | 旁证。HX-078 在 D 路手里，不替它写；暂定类别不是理由 |
| 「内核持有的 driver 只在 HX-054、HX-055 交出」「不再经公开符号交出」「不是内核持有的对象」 | HX-042、HX-044 至 HX-050 | 不成立，判断 6 |
| 参数类型的逐项列举，含「派发中的事件数组本身」 | 六个钩子行 | 事件一句不成立，判断 4；其余由「其余参数的类型都不在句柄基础集里」一句概括，签名写在依据里 |
| `$D` 的边表上只有三个方法、各为 0 | HX-057、HX-124 | 边表没有在 M4 上重算。改凭方法体：HX-057 的 9 个方法与 `RecordReader` 的实现、HX-124 的 `read_query.mbt`，对存储都只调读方法（`premises.txt` 第 6、9 节） |
| 检索命令的全文与逐行说明 | HX-050、HX-057、HX-124、SN-007 | 命令在 `premises.sh`，输出在 `premises.txt` |
| 「在 (vi)-5 的闭包里、不在 (vi)-4 的闭包里」 | SN-007 | 闭包没有在 M4 上重算。改凭方法体：它的每条语句都逐个列出，只有 DDL 与 `setval` |
| 「交出的位置有 HX-053」「比上文少了 HX-053」 | SN-007 | HX-053 的公开字段已不在；现在的位置在同一句里列全 |
| 「裁定步取三行中最晚的一个，附录 H 规则 L5」 | HX-057 | 三行都已裁定，写成「三行都已裁定」 |
