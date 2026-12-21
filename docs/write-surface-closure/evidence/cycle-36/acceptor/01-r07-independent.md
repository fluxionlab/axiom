# 第 36 圈验收者：R-07 第一个分支的独立判定（读工作者材料之前写下）

读的是步提交 `f1e0dd4` 的 `src/` 与 `README.mbt.md`（`git archive f1e0dd4` 展开到本角色暂存子目录），判据取上一版验收记录「下一步要达成的结果」第 6 条与设计第 179 行 R-07。写本文件时没有打开 `evidence/cycle-36/r07-branch-1.md`、`proposal.md`、`test-changes.md` 的差异与本圈 `retro.md` 条目。

## 分支条件

R-07 第一个分支：「归类为加闸的方法在内核之外的包的测试回调里被用作被测对象→转入第二类裁定」。三个合取条件：(a) 调用处在「内核之外的包」；(b) 在测试回调或测试里实现的 handle 之内；(c) 该方法是被测对象，不是夹具里的写入或取上下文的手段。

## 「内核之外的包」所指

设计里「内核」有两种用法：
- 宽：本模块。D-15（第 117 行）「内核内的调用方铸造能力，其余按 M-02 的归类处理」；F-10、D-11（第 32、97 行）「内核自己的测试」指本仓库的测试；REQ-03 把根包的 `ManagedRuntime` 列为「内核自身的调用方」。
- 窄：七个子包，不含根门面。设计 d1 写下 R-07 时，M-04 只有「(3) 留作 R-07 分支的余量」，分支的对象是测试里的回调。按宽义，仓库内的测试都在模块之内，分支在仓库内不可能触发，就成了空分支。上一圈验收者也按「根包、`migration` 或其它包」理解（上一版记录「不阻塞的记录」第 4 条）。项目画像第 4 节把根包写成面向外部用户的门面，它的测试按 `@axiom` 门面写，模拟应用的视角。

本角色取窄义：七个子包是内核，根包的测试是内核之外的包。理由：一条预先登记、在仓库内按定义不可能触发的分支没有作用；而且任务文件 REQ-07 本身要求「以被关闭写面本身为被测对象的」测试归第二类，加闸是「本项关闭」的处置之一。

## 调用处（`f1e0dd4`，测试与可执行文档，21 处；`README.mbt.md` 0 处）

| 文件:行 | 包 | 单元 | 在回调或测试 handle 之内 | 被测对象 | 触发 |
|---|---|---|---|---|---|
| `src/v2_patch_and_rsm_contracts_test.mbt:1448` `set_internal_state` | 根包 | `run_computation_context_encapsulation_negative_suite`（由第 1582 行的测试块调用） | 是：`Custom` 属性计算的 `apply_event` 回调 | **是**：`forbid_non_internal_dict` 一支断言非 `__axiom_` 键被拒（`DerivedFieldWriteForbidden`），测试名「unauthorized writes from … Custom callbacks raise DerivedFieldWriteForbidden」 | **是** |
| `src/vertical_spine_e2e_test.mbt:1080`、`:1128`、`:1160` `ComputationContext::new` | 根包 | `assert_all_editorial_counts_match_full_recompute` | `with_transaction` 的闭包，不是计算回调 | 否：取上下文给内建 `CountHandle::compute_full` 作全量重算的对照，被测的是增量值与全量值相等 | 否（c 不成立） |
| `src/async_computations/async_concurrency_and_retry_test.mbt:931` `set_internal_state` | async_computations | `run_c2_p2_retry_contract_on_driver` | 是：异步返回回调 | 否：用一次写观察失败尝试的回滚，被测的是重试与回滚 | 否（a、c 不成立） |
| 同文件 `:1441` | async_computations | 第 1325 行的测试块 | 是：异步返回回调 | 否：记预算槽位，被测的是 SERIALIZABLE 重试 | 否（a、c） |
| `src/async_computations/scheduled_trigger_test.mbt:200`、`:236`、`:255` | async_computations | `SubscriptionRealTimeHandle::evaluate_host` | 是：测试 handle | 否：handle 自己的状态存取 | 否（a、c） |
| `src/computations/v2_sequence_range_and_realtime_timer_test.mbt:106` | computations | `V2RtTimerHookSpy` 的 `on_schedule_timer` | 是：测试钩子 | 否：记录定时请求 | 否（a、c） |
| `src/runtime/runtime_test.mbt:757` | runtime | `MockLifecycleHook` 的 `on_async_scheduled` | 是：测试钩子 | 否：记录回调 | 否（a、c） |
| `src/computations/computations_test.mbt:30` | computations | 第 2 行的测试块 | 否 | 否：取上下文直接驱动 handle | 否 |
| `src/computations/state_machine_contract_test.mbt:1322`、`:3107` | computations | `verify_q04_c2_s1_state_machine_suite`、`verify_d_c14_01_relation_endpoint_trigger_match` | 否 | 否：同上 | 否 |
| `src/computations/scoped_sequence_host_boundary_test.mbt:2369` | computations | `verify_r1_rejected_dynamic_view_hosts` | 否 | 否：同上 | 否 |
| `src/computations/v2_sequence_range_and_realtime_timer_test.mbt:632`、`:773` | computations | `verify_m032_scoped_sequence_range_suite` | 否 | 否：同上 | 否 |
| `src/computations/scoped_sequence_contract_test.mbt:995`、`:3265` | computations | `verify_q04_c2_q1_scoped_sequence_suite`、`verify_d_c14_02_custom_use_last_value_clamp` | 否 | 否：同上 | 否 |
| `src/computations/v2_keyed_projection_contract_test.mbt:504`、`:569` | computations | 第 328 行的测试块 | 否 | 否：取上下文驱动 handle 观察 `Unsupported` 与重试升级 | 否 |

触发 1 个单元：`src/v2_patch_and_rsm_contracts_test.mbt` 的 `run_computation_context_encapsulation_negative_suite`。按分支，它转入契约 3 C 类第二类裁定。本角色对它的看法（供对照，不替工作者写处置）：原断言「应用的 `Custom` 回调以非内部键调用 `set_internal_state` 在运行期被拒」在加闸之后对应用不再成立——应用的回调根本调不到它（模块之外 `moon check` 失败）；该守卫仍是内核方法的行为（`agg_common.mbt` 的 `set_internal_state_in_tx` 经它写），测试铸造能力后仍断言它。
