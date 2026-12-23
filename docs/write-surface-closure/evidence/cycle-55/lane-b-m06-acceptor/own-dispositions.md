# M-06 末 6 行的独立裁定（第 55 圈 B 路验收者）

**读了什么。** 起点 `fb0990e9` 的 `population.md`、`population-additions.md`；设计契约 1 C 类与 D-05、D-06、D-11 至 D-14、D-19；`src/` 取自 `55b7021d`（与 `fb0990e9` 只差三个测试文件）。没有打开 `b0078a49`、`55b7021d` 对 `population.md` 与 `classified.d/c55-m06.py` 的改动，也没有打开工作者的提案、前提输出与探针。

**独立性的一处减损。** 派发列出的必读账本 N-174 (1) 写出了 6 行的归类与处置，N-170 写出了 HX-058 依据中的一条。我在裁定之前读到了。下面的归类因此不是盲裁；理由、前提与位置是从代码自己写的。

下文 `bt` 指 `src/runtime/business_transaction.mbt`，`ctl` 指 `src/runtime/controller.mbt`，`audit` 指 `src/runtime/audit.mbt`。

## 逐行

| 行 | 归类 | 处置 | 前提 |
|---|---|---|---|
| TR-101 `BusinessTransactionScope::dispatch` | 交互之内的写 | 不关闭 | 不带 |
| TR-100 `BusinessTransactionScope::dispatch_internal` | 交互之内的写 | 不关闭 | 不带 |
| TR-111 `Controller::run_in_business_transaction` | 交互之内的写 | 不关闭 | TR-102 至 TR-108 删除，已成立 |
| HX-085 `BusinessTransactionScope::run_in_business_transaction` | 交互之内的写 | 不关闭 | 同上，已成立 |
| HX-086 `BusinessTransactionScope::with_savepoint` | 交互之内的写 | 不关闭 | 同上，已成立 |
| HX-058 `Controller::register_transactional_audit_callback` | 本项关闭 | 保留 | TR-098、TR-099 删除，已成立 |

**TR-101**（`bt:289`–`:617`）。入口行。
- 写哪些对象由被派发的交互决定：按名字查 schema，查不到报 `UnknownInteraction`；过可见性闸与载荷校验；`ReadOnlyQuery` 的交互只读，走 `ReadExecutor::Tx`；其余经 `execute_dispatch_attempt_in_tx`，与 TR-131 是同一段尝试。
- 与 TR-131 不同的只有外层：保存点代替事务；隔离级不够时在开保存点之前拒绝（`InsufficientIsolation`，H-3）；审计回调、提交后阶段推迟到外层提交。都不增加写的对象。
- 派发之内由计算、钩子做的写归它们各自的行，不作前提。TR-131、TR-142 同样处理。

**TR-100**（`bt:259`–`:277`）。转发行，只调 TR-101，多传一份内部凭据；归类引 TR-101。凭据决定能否派发内部交互，不改变写的对象由声明决定。

**TR-111**（`bt:883` 起）。两重身份。
- 作为句柄行：经回调交出 `BusinessTransactionScope`。该类型是带私有字段的 `pub struct`，构造点只有 `bt:917` 一处。它现在的公开方法里到达写汇点的只有 TR-100、TR-101；余下是读、加锁读、状态查询和三个只抛错的方法（`run_in_business_transaction`、`rerun_post_commit`、`rerun_create_mutation_side_effects`）。公开字段 `name`、`isolation`、`on_dispatch_error` 不是句柄。剩下的写属一类。
- 作为入口行：自身不发写语句。提交前运行审计回调（HX-058）；提交后回收派发里擦除主体登记的大对象、运行提交后阶段、按配置运行保留期清理（TR-164）。这些对象由各自的声明决定，归各自的行，与 TR-131 的尾段相同。
- 回调结束后 `active` 置假，`assert_usable` 拒绝再用，所以留着句柄不多给能力。

**HX-085**（`bt:184`–`:196`）。回调参数从不调用，只抛 `Reentrant`，运行时什么也不交出。按被交出类型剩下的写归类。

**HX-086**（`bt:631`–`:675`）。交出的就是接收者自己。自身只有保存点语句与截断私有数组，不写基础事实。剩下的写同 TR-111。

**HX-058**（`audit:268`–`:274`）。只把回调存入列表。
- 被交出的 `TransactionalAuditContext` 只有一个构造点（`audit:566`），`reader`、`storage` 私有；公开方法是读、时间、隔离级，和只抛 `NestedDispatch` 的 `dispatch`。TR-098、TR-099 在九份 `.mbti` 中已不存在。收这个类型的公开函数只有它自己的方法与 `read_*` 五个泛型读函数。不剩写。
- 公开字段里可变的：`deltas` 是经脱敏新建的副本，改它不影响随后写入的幂等记录与 `before_commit`；`interaction_names`、`event_ids` 是副本；`interaction_ctx` 在没有机密项时是派发自己的那一份（`redact_interaction_context_secrets` 原样返回）。改它的载荷，在同一次尝试里已经没有写再读它；提交失败而重试时，下一次尝试用改后的载荷。这只提供取值，写哪些实体、列仍由交互的声明决定，属 OOS-38。
- 业务事务一路内核不重试整个事务，所以没有这个后果；那里交出的是推迟到提交后的同一份上下文，只供提交后回调读。
- 依据要写出 `interaction_ctx` 这一条，不能只写「不剩任何写」。

判断数：我计 4 个（TR-100 与 TR-101、TR-111、HX-058 各 1，HX-085 与 HX-086 依据相近但交出的事实不同，合计 1）。

## 裁定步

**HX-082、HX-083 应等到 M-04 末。** D-05 的结论是「`Controller` 的公开方法里没有一个既不带能力参数、又能不经声明写基础事实」，它陈述每个这样的方法的状态，照「前提随结论」那些行是前提。我用自己的脚本在 `fb0990e9` 上取「`Controller` 的行、未归类、签名在 `.mbti` 里、不带能力」，除本步的 TR-111 外是 11 行：TR-122、TR-123、TR-127、HX-117、HX-140、HX-197、SC-032 至 SC-036，都在 M-04 末。在这里裁就会写下还没有核对的话。这是照契约改正，不是放宽：两行没有离开人口，也没有改变要成立的结论。

**HX-087 应等到 M-04 末。** 交出的 `ManagedRuntime` 剩下的写分属两类以上，条件 3 要求取写方法各行中最晚的一步：TR-006 与 HX-131 未归类，都在 M-04 末。它还带 HX-082 的字段。

**余下 6 行没有同样该等的。** HX-058 与两个句柄行的结论只陈述 `TransactionalAuditContext`、`BusinessTransactionScope` 的方法，这些方法的行已删除，或就在本步裁定。TR-101、TR-111 经过的计算、钩子与维护各行是入口行引用的行，不是前提。
