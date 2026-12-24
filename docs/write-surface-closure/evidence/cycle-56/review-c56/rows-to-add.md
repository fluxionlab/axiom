### 第 56 圈：断言由决定改写的既有单元（复评 c56，契约 3 规则 R3、R4）

这 12 个单元属第二类。10 个的断言文字与基线不同（R4-12 还调用过被删除的 `notify_pii_erasure_hooks_in_tx`）；另两个是辅助单元，查什么（R4-04）或请求什么（R4-11）随决定变了。旧断言与新断言的全文在所引的小节；这里补行范围与处置，每组断言一行。行号是基线 `e225a67` 的。

| 编号 | 文件 | 单元 | 基线行 | 断言组 | 处置 | 理由 | 决定 | 全文所在 |
|---|---|---|---|---|---|---|---|---|
| R4-01 | `src/async_computations/async_hygiene_compat_test.mbt` | `run_c3_z3_coexistence_contract` | 588–813 | 钩子收到定义自报的标签 | 随写面删除 | 自报的标签不再作 id；同一单元改为断言声明的 id | N-66 (4)(b)、N-102 (1) | M-04 第 (6b) 步第二部分：断言 |
| R4-02 | `src/async_computations/scheduled_trigger_test.mbt` | `run_c02_bug_m02_04_related_entity_dispatch_suite` | 3341–3631 | 没有写进度 | 迁到保留的入口 | 直接查表，断言没有这一行；比「没有值或空值」严 | N-102 (4) | 同上 |
| R4-03 | `src/async_computations/scheduled_trigger_test.mbt` | `run_c02_bug_m02_05_external_cancel_no_resurrection_suite` | 3704–3981 | 没有写进度 | 迁到保留的入口 | 同 R4-02 | N-102 (4) | 同上 |
| R4-04 | `src/computations/scoped_sequence_host_boundary_test.mbt` | `r1_assert_clean_seq_dict_keys` | 152–181 | 框架的键都是计数器键 | 迁到保留的入口 | 键由编码函数解出，取全部框架键，另要求至少一条计数器键；比原来严 | D-19 (c)、N-98 (5) | M-04 第 (6b) 步第一部分 |
| R4-05 | `src/computations/v2_sequence_range_and_realtime_timer_test.mbt` | `verify_m032_scoped_sequence_range_suite` | 291–1030 | 溢出、各标量类型、上界 | 迁到保留的入口 | 改在 `SrMisc` 上声明的序列预留，断言的内容不变 | D-19 (d)、N-99 (2) | M-04 第 (6b) 步第二部分：断言 |
| R4-05 | `src/computations/v2_sequence_range_and_realtime_timer_test.mbt` | `verify_m032_scoped_sequence_range_suite` | 291–1030 | 没有声明的序列也能预留，含空作用域一组 | 随写面删除 | 预留只收声明的序列，schema 不收空作用域的声明；改为断言未声明的被拒、不留计数器行 | D-19 (d) | 同上 |
| R4-06 | `src/facade_test.mbt` | `@axiom root facade re-exports …` | 926–1185 | 通知擦除钩子一次，合计 1 | 迁到保留的入口 | `Controller::erase_subject`；合计与次数的断言照旧 | N-180 | M-06 返工 |
| R4-07 | `src/runtime/runtime_test.mbt` | `ComputationSourceMap Kahn sort …` | 1169–1479 | 次序里是自报的 id | 随写面删除 | 次序的断言留在同一单元，名字是声明的 id | N-66 (4)(b)、N-102 (1) | M-04 第 (6b) 步第二部分：断言 |
| R4-08 | `src/runtime/runtime_test.mbt` | `plan_incremental 4 branches …` | 1480–1770 | 钩子写的状态的值与条数 | 迁到保留的入口 | 同一条状态经编码出的键读，值与条数不变 | D-19 | M-04 第 (6b) 步第二部分：上下文 |
| R4-09 | `src/runtime/setup_hook_and_hard_delete_test.mbt` | `SetupAcceptanceHook, SetupMode, …` | 250–335 | 计算图的节点数是 1 | 迁到保留的入口 | `Controller::build_source_map`；数不变 | N-235 (3) | 第 55 圈：内核的表映射与计算图收回 |
| R4-10 | `src/runtime/v2_properties_and_routing_test.mbt` | `ComputationRegistry 6 new factory keys …` | 1127–1361 | id 是工厂自取的 | 随写面删除 | 改为断言声明的 id；工厂各被调用一次的断言不变 | N-66 (4)(b)、N-102 (1) | M-04 第 (6b) 步第二部分：断言 |
| R4-11 | `src/runtime/v2_runtime_contracts_test.mbt` | `V2JobFenceTrackerHandle::compute_incremental` | 461–497 | 全局目标的计算给别的记录的行排定时器（辅助单元，由 R4-12 断言） | 随写面删除 | 宿主只能是目标的行；改用 `host_id=None` 加名字 | D-19 (b)、N-101 | 同上 |
| R4-12 | `src/runtime/v2_runtime_contracts_test.mbt` | `two-phase non-reentrant RuntimeHook, …` | 1628–1883 | 钩子收到的定时器请求 | 随写面删除 | 同 R4-11；请求仍逐字段比较 | D-19 (b)、N-101 | 同上 |
| R4-12 | `src/runtime/v2_runtime_contracts_test.mbt` | `two-phase non-reentrant RuntimeHook, …` | 1628–1883 | 擦除钩子的合计、次数、主体与方式 | 迁到保留的入口 | `Controller::erase_subject`；断言的值照旧，两次各在自己的事务里 | N-180 | M-06 返工 |
