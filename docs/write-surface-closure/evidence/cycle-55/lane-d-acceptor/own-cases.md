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
