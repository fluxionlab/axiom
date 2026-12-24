# R-07 第一个分支对 M-04 第 (2) 步两个符号的判定（第 36 圈工作者）

分支条文（设计第 179 行 R-07）：「归类为加闸的方法在内核之外的包的测试回调里被用作被测对象→转入第二类裁定」。本文件对 `ComputationContext::new` 与 `ComputationContext::set_internal_state` 在测试与可执行文档里的每一处调用写出判定。行号是步提交 `f1e0dd4` 上的行号。

## 人口

- 取自编译器：在 `902f660` 上只改两个定义之后，`gatefix.py` 按 `moon check --target native` 的报错位置补实参，5 轮共 29 处，最后一轮 0 错误（`gatefix-log.txt`）。其中非测试 8 处（`runtime` 1、`computations` 3、`async_computations` 1、`migration` 3），测试 21 处（11 个文件）。
- 可执行文档 `README.mbt.md`：两个名字出现 0 次。`src/write_model_prototype/`：0 处。`migration` 的测试：0 处。
- 一次性的按名字检索（`ComputationContext::new(`、`.set_internal_state(`，不含 `atomic_compare_and_set_internal_state`）在 `f1e0dd4` 上给出同样的 29 处，无多无少。

## 「内核之外的包」所指

- 取项目画像第 4 节（任务文件第 75–86 行）的分包：七个子包 `core`、`driver`、`storage`、`runtime`、`computations`、`async_computations`、`migration`（另有 `internal/*`）是内核；根包 `fluxionlab/axiom` 是「面向外部用户的统一 `@axiom` 门面重导出」与验收测试所在的包；`src/write_model_prototype/` 是一次性原型。
- 设计的用法与此一致：D-03 的理由称 `ERStorage` 写方法是「内核各包组合事务写入所用的存储原语」「被别的内核包调用」，指的是子包之间的调用；D-04 称这两个符号为「内核跨包管道」，它们的非测试调用方恰在 `runtime`、`computations`、`async_computations`、`migration` 四个子包里（上一节），根包没有非测试调用方。
- 所以本判定中「内核之外的包」= 根包（以及没有调用的原型包）。
- 另一种读法及其后果：REQ-03 把根包的 `ManagedRuntime` 列为「内核自身的调用方」；若把整个模块都算作内核，本仓库的测试都不在「内核之外的包」里，分支对本步的 21 处全部不触发。本判定不取这种读法，因为在它之下分支对任何测试都不可能触发。
- 第 35 圈验收记录（「不阻塞的记录」第 4 条）的写法把根包与 `migration` 都当作可能在内核之外；按那种读法结论相同，因为 `migration` 的测试对这两个符号的调用为 0。

## 逐处判定

「回调或测试 handle 内」指调用位于测试里实现的 handle、钩子、`ComputationCallbacks` 回调或异步返回回调之内；只在传给 `with_transaction` 的闭包里构造上下文的，记为「否（事务闭包）」。「角色」写调用在单元里的用途：被测对象，或夹具 / 观测手段（其后写被测的是什么）。

| # | 位置 | 包 | 单元（顶层） | 回调或测试 handle 内 | 角色 | 触发 |
|---|---|---|---|---|---|---|
| 1 | `src/async_computations/async_concurrency_and_retry_test.mbt:931` `.set_internal_state` | `async_computations` | `run_c2_p2_retry_contract_on_driver`（871） | 是：异步定义的 `async_return` 回调 | 观测手段：写 `__axiom_test_retry_audit:*`，第 1056–1291 行按键读回，用来观察被重试的尝试是否回滚；被测的是 `handle_async_return` 的重试与回滚 | 否：内核包，且不是被测对象 |
| 2 | 同文件 `:1441` `.set_internal_state` | `async_computations` | `async test "handle_async_return retryable framework transaction (RequireSerializ…"`（1325） | 是：`async_return` 回调 | 夹具：写 `__axiom_test_ssi_budget:*` 的槽位，构成串行化冲突场景，第 1481–1592 行读回；被测的是可串行化升级与冲突重试 | 否：内核包，且不是被测对象 |
| 3–5 | `src/async_computations/scheduled_trigger_test.mbt:200`、`:236`、`:255` `.set_internal_state` | `async_computations` | `SubscriptionRealTimeHandle::evaluate_host`（165，测试里实现的 handle 的函数） | 是：测试 handle | 夹具：记下一次到期时间，同一 handle 在第 327、366 行读回；被测的是定时触发引擎 | 否：内核包，且不是被测对象 |
| 6 | `src/computations/computations_test.mbt:30` `ComputationContext::new` | `computations` | `async test "CountHandle direct incremental delta contract and unimplemented computation operator Unsupported error"`（2） | 否（事务闭包） | 夹具：为 `compute_incremental` 构造上下文 | 否 |
| 7 | `src/computations/scoped_sequence_contract_test.mbt:995` | `computations` | `verify_q04_c2_q1_scoped_sequence_suite`（29） | 否（事务闭包） | 夹具：对合成事件运行 handle | 否 |
| 8 | 同文件 `:3265` | `computations` | `verify_d_c14_02_custom_use_last_value_clamp`（2646） | 否（事务闭包） | 夹具：为 `apply_event` 构造上下文 | 否 |
| 9 | `src/computations/scoped_sequence_host_boundary_test.mbt:2369` | `computations` | `verify_r1_rejected_dynamic_view_hosts`（1835） | 否（事务闭包） | 夹具：为 `compute_full` 构造上下文 | 否 |
| 10 | `src/computations/state_machine_contract_test.mbt:1322` | `computations` | `verify_q04_c2_s1_state_machine_suite`（24） | 否（事务闭包） | 夹具：对合成事件运行 handle | 否 |
| 11 | 同文件 `:3107` | `computations` | `verify_d_c14_01_relation_endpoint_trigger_match`（2411） | 否（事务闭包） | 夹具：为 `resolve_target_ids` 构造上下文 | 否 |
| 12 | `src/computations/v2_keyed_projection_contract_test.mbt:504` | `computations` | `async test "v2 KeyedProjection: factory registration, error guards & real upsert concurrent-delete race retry/escalation"`（328） | 否（事务闭包） | 夹具：为 `compute_full` 构造上下文，观察全局目标报 `Unsupported` | 否 |
| 13 | 同文件 `:569` | `computations` | 同上 | 否（事务闭包） | 夹具：带 `active_owner` 构造上下文，驱动并发删除竞态下的升级 | 否 |
| 14 | `src/computations/v2_sequence_range_and_realtime_timer_test.mbt:106` `.set_internal_state` | `computations` | `impl @runtime.RuntimeHook for V2RtTimerHookSpy with fn on_schedule_timer`（86） | 是：测试钩子 | 观测手段：把每个定时请求按 `__axiom_test_timer__:` 前缀写入字典；被测的是定时请求 | 否：内核包，且不是被测对象 |
| 15–16 | 同文件 `:632`、`:773` | `computations` | `verify_m032_scoped_sequence_range_suite`（296） | 否（事务闭包） | 夹具：为 `reserve_sequence_range_in_tx` 构造上下文 | 否 |
| 17 | `src/runtime/runtime_test.mbt:757` `.set_internal_state` | `runtime` | `impl @runtime.RuntimeHook for MockLifecycleHook with fn on_async_scheduled`（746） | 是：测试钩子 | 观测手段：写 `__axiom_mock_async:*`，第 1653–1728 行读回，观察钩子在派发事务之内运行 | 否：内核包，且不是被测对象 |
| 18 | `src/v2_patch_and_rsm_contracts_test.mbt:1448` `.set_internal_state` | 根包 | `run_computation_context_encapsulation_negative_suite`（1264） | 是：经 `ComputationCallbacks::register_custom_handlers` 注册的 Custom 回调 `encap_prop_custom_cb`（1349 起），模式 `forbid_non_internal_dict` | 被测对象：单元断言这一调用报 `DerivedFieldWriteForbidden`（第 1545–1570 行的循环），且不留下 `user_namespace_key`（第 1578 行） | **触发** |
| 19–21 | `src/vertical_spine_e2e_test.mbt:1080`、`:1128`、`:1160` `ComputationContext::new` | 根包 | `assert_all_editorial_counts_match_full_recompute`（997） | 否（事务闭包） | 夹具：为内建 handle 的 `compute_full` 构造上下文；断言的是增量维护的计数等于全量重算 | 否：不是被测对象 |

## 结论

- 触发 1 个单元：根包 `src/v2_patch_and_rsm_contracts_test.mbt` 的 `run_computation_context_encapsulation_negative_suite`。按分支转入契约 3 C 类第二类裁定，登记在 `test-changes.md`「第二类」一节。
- 不触发 20 处：17 处在内核包，其中 7 处（第 1–5、14、17 行）在回调、钩子或测试 handle 之内，但都是夹具或观测手段；3 处在根包，是夹具。
- 本步对 21 处的改动都只是加 `@kernel.Cap::mint()` 实参；11 个文件反向还原后与基线 `e225a67` 逐字节相同（`gates.txt`「contract 3 class B」一节）。
