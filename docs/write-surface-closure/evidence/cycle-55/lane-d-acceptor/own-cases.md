# 读提案之前列出的情形
第一组
1. 先 attach 到 B，再直接登记到 A（只运行时钩子 / 只擦除钩子 / 两种）；反次序；A 建过库、没建过、Attach 模式。
2. 直接登记到 A 与 B，两种次序；登记发生在一次提交的中途。
3. 声明相同的两个控制器，一个 SQLite 一个 PostgreSQL，同一个引擎直接登记到两边（storage_cache 只有一份）：两边都照写？
4. 从没有建过库的控制器上，直接登记的引擎照写还是默默不写（第三种结果）。
5. 应用的包装钩子：转发全部；没有转发 on_registered；转发之后包着的引擎属另一份 schema。
6. 应用自己调用 on_registered：用引擎自己的 schema 骗过，再直接登记到 A。
7. 擦除与运行时钩子登记到不同控制器：RuntimeHook 在 A、PiiErasureHook 在 B。
8. 同一引擎在同一控制器登记两次。
9. on_registered 里再登记别的钩子；on_registered 在 push 之前调用。
10. fail_outbox：只直接登记、attach 到相同、attach 到不同、都没有。
第二组
1. 目标：register 收进、handle 交出、handle 收进（公开的 AsyncComputationHandle::new）、经 registered_handles、经钩子。
2. 在 Clock / driver 语句 / async_return 三个时刻加宽。
3. 另外的 ComputationHandle 实现作为内层：target() 每次答不同。
4. data_dep_sources、watched_properties 在 attach 后、setup 前后改：调度、旧行的取法（compute_dynamic_full_old_record_entities）、环检查、迁移。

# 每一条的去向（跑完之后补）
第一组
1. 工作者的矩阵（一步与两步的全部历史，乘建库的情形）；上一次的探针 `again-*.txt`。
2. 两种次序：工作者的矩阵。提交中途：`own-registration.txt` 的 `ZO mid`。
3. `own-registration.txt` 的 `ZO two`：两边都照写。
4. 工作者的矩阵里「没有建过库」一种，结果与没有历史的引擎留下的整个库相同，没有第三种结果。
5. 转发全部：`ZO wrapped`。没有转发 `on_registered`：`own-untold.txt`，工作者的 `told-probe.txt` 第 3 组。包着的引擎属另一份 schema：两处都有，前者拒绝。
6. 工作者的 `told-probe.txt` 第 1、2 组；转交事务的一种：`own-untold.txt`。
7. 工作者的矩阵里 `register_hook` 与 `register_pii_erasure_hook` 分在两个控制器的两步历史。
8. 工作者的矩阵里有，与同样登记两次的正确引擎相同；写两行出箱不在本次范围（第 54 圈发现 5）。
9. `ZO told`：两个都登记上，里面的在前。
10. 工作者的矩阵与变体（`fail_outbox` 的四个）；`told-probe.txt` 第 2 组。
第二组
1. `ZQ widened`；工作者的单元测试；普查。
2. 工作者的测试（时钟的时刻）与 `ZQ widened`（`compute`、`async_return` 与钩子被调用时）。driver 语句的时刻没有单独跑：目标不再交得出去，时刻不再有关。
3. 没有自己跑。工作者的 `own-handle-probe.txt` 试了应用自己的 handle 在四个时刻加列；每次答得不同的 `target()` 只读码：`resolve_schema_handles` 读一次就复制，之后用复制的那一份。
4. `own-async.txt` 的其余部分。迁移没有跑，读码：`recompute_executor.mbt` 用解析之后的 handle。
