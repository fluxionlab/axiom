### 第 56 圈：断言由决定改写的既有单元（复评 c56，契约 3 规则 R3、R4）

这 12 个单元属第二类：10 个的断言文字与基线不同（其中两个还调用过被删除的符号），另两个是辅助单元，查什么（R4-04）或请求什么（R4-11）随决定变了。旧断言与新断言的全文在所引的小节；这里补行范围与处置。行号是基线 `e225a67` 的。「保留的入口」指 REQ-07 的「迁到保留入口」。

| 编号 | 文件 | 单元 | 基线行 | 处置与理由 | 决定 | 全文所在 |
|---|---|---|---|---|---|---|
| R4-01 | `src/async_computations/async_hygiene_compat_test.mbt` | `run_c3_z3_coexistence_contract` | 588–813 | 随写面删除：定义自报的标签不再作 id。取代它的断言在同一单元，断言声明的 id | N-66 (4)(b) | M-04 第 (6b) 步第二部分：断言 |
| R4-02 | `src/async_computations/scheduled_trigger_test.mbt` | `run_c02_bug_m02_04_related_entity_dispatch_suite` | 3341–3631 | 迁到保留的入口：「没有写进度」改为直接查表，断言没有这一行，比「没有值或空值」严 | N-102 (4) | 同上 |
| R4-03 | `src/async_computations/scheduled_trigger_test.mbt` | `run_c02_bug_m02_05_external_cancel_no_resurrection_suite` | 3704–3981 | 同 R4-02 | N-102 (4) | 同上 |
| R4-04 | `src/computations/scoped_sequence_host_boundary_test.mbt` | `r1_assert_clean_seq_dict_keys` | 152–181 | 迁到保留的入口：键由编码函数解出，另要求至少一条，比原来严 | D-19 (c)、N-98 (5) | M-04 第 (6b) 步第一部分 |
| R4-05 | `src/computations/v2_sequence_range_and_realtime_timer_test.mbt` | `verify_m032_scoped_sequence_range_suite` | 291–1030 | 溢出、标量类型、上界各组迁到保留的入口（声明在 `SrMisc` 上的序列，断言不变）；「没有声明的序列也能预留」与只在它上面断言的空作用域一组随写面删除，取代的断言是未声明的被拒、不留计数器行 | D-19 (d)、N-99 (2) | M-04 第 (6b) 步第二部分：断言 |
| R4-06 | `src/facade_test.mbt` | `@axiom root facade re-exports …` | 926–1185 | 迁到保留的入口 `Controller::erase_subject`：通知一次、合计 1 的断言照旧 | N-180 | M-06 返工 |
| R4-07 | `src/runtime/runtime_test.mbt` | `ComputationSourceMap Kahn sort …` | 1169–1479 | 随写面删除：自报的 id；次序的断言留在同一单元，名字是声明的 id | N-66 (4)(b) | M-04 第 (6b) 步第二部分：断言 |
| R4-08 | `src/runtime/runtime_test.mbt` | `plan_incremental 4 branches …` | 1480–1770 | 迁到保留的入口：同一条状态经编码出的键读，条数与值不变 | D-19 | M-04 第 (6b) 步第二部分：上下文 |
| R4-09 | `src/runtime/setup_hook_and_hard_delete_test.mbt` | `SetupAcceptanceHook, SetupMode, …` | 250–335 | 迁到保留的入口 `Controller::build_source_map`：节点数仍是 1 | N-235 (3) | 第 55 圈：内核的表映射与计算图收回 |
| R4-10 | `src/runtime/v2_properties_and_routing_test.mbt` | `ComputationRegistry 6 new factory keys …` | 1127–1361 | 随写面删除：工厂自取的 id；工厂各被调用一次的断言不变 | N-66 (4)(b) | M-04 第 (6b) 步第二部分：断言 |
| R4-11 | `src/runtime/v2_runtime_contracts_test.mbt` | `V2JobFenceTrackerHandle::compute_incremental` | 461–497 | 随写面删除：全局目标的计算给别的记录的行排定时器；改用 `host_id=None` 加名字，由 R4-12 断言 | D-19 (b)、N-101 | 同上 |
| R4-12 | `src/runtime/v2_runtime_contracts_test.mbt` | `two-phase non-reentrant RuntimeHook, …` | 1628–1883 | 定时器一条同 R4-11，请求仍逐字段比较；擦除钩子一组迁到保留的入口 `Controller::erase_subject`，合计 5、次数、主体与方式的断言照旧 | D-19 (b)、N-180 | 同上；M-06 返工 |
