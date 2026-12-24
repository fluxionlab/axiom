# 本步的行：变过的声明、改了的话、判断、归类

「变过的声明」照抄 `carry-before.txt` 末栏（去掉 `src/`），分成依据引到的与只被裸行号碰到的：`carry_segments.py` 对不带路径的 `:行号` 会在依据提到的每个文件里各找一次。判断的编号见 `proposal.md` 第 2 节；「不计」是只有位置变了。

| 行 | 变过的声明，依据引到 | 变过的声明，只被裸行号碰到 | 改了的话 | 判断 | 归类 |
|---|---|---|---|---|---|
| TR-007 | `async_computations{fn AsyncComputationEngine::attach}`；`async_computations{fn admission_refusal}`；`async_computations{fn collision_refusal}`；`async_computations{fn controller_tables}` | `runtime{fn ActionWriteContext::delete_relation}`；`async_computations{fn AsyncComputationEngine::admit_all}` | 「本行在 9b829e7 上是」 | 1 | 由声明驱动的框架写（不变） |
| TR-008 | `async_computations{fn AsyncComputationEngine::attach}`；`async_computations{fn admission_refusal}`；`async_computations{fn collision_refusal}`；`async_computations{fn controller_tables}` | `runtime{fn ActionWriteContext::find_one}`；`runtime{fn ActionWriteContext::lock_records}`；`runtime{type ActionWriteContext}`；`runtime{fn ActionWriteContext::create_fact}` | 「本行在 9b829e7 上是」 | 1 | 由声明驱动的框架写（不变） |
| TR-009 | `async_computations{fn AsyncComputationEngine::attach}`；`async_computations{fn admission_refusal}`；`async_computations{fn collision_refusal}`；`async_computations{fn controller_tables}` | `runtime{fn ActionWriteContext::lock_records}`；`runtime{fn ActionWriteContext::find_relations}`；`runtime{fn ActionWriteContext::create_facts_batch}`；`runtime{fn ActionWriteContext::update_fact}` | 「本行在 9b829e7 上是」 | 1 | 由声明驱动的框架写（不变） |
| TR-010 | `async_computations{fn AsyncComputationEngine::attach}`；`async_computations{fn admission_refusal}`；`async_computations{fn collision_refusal}`；`async_computations{fn controller_tables}` | `runtime{fn ActionWriteContext::find_relations}`；`runtime{fn ActionWriteContext::get_global_value}`；`runtime{fn ActionWriteContext::count}`；`runtime{fn ActionWriteContext::aggregate}`；`runtime{fn ActionWriteContext::create_relation}`；`runtime{fn ActionWriteContext::update_relation}` | 「本行在 9b829e7 上是」 | 1 | 由声明驱动的框架写（不变） |
| TR-011 | `async_computations{fn admission_refusal}`；`async_computations{fn collision_refusal}`；`async_computations{fn controller_tables}` | `runtime{fn ActionWriteContext::lock_records}`；`runtime{fn ComputationContext::update_owned_entity}`；`runtime{fn BusinessTransactionScope::count}` | 无 | 不计 | 由声明驱动的框架写（不变） |
| TR-012 | `async_computations{fn admission_refusal}`；`async_computations{fn collision_refusal}`；`async_computations{fn controller_tables}` | 无 | 无 | 不计 | 由声明驱动的框架写（不变） |
| TR-015 | 无 | `runtime{fn ActionWriteContext::atomic_increment}` | 无 | 不计 | 由声明驱动的框架写（不变） |
| TR-017 | 无 | `runtime{fn Controller::notify_pii_erasure_hooks_in_tx}（已删去）` | 无 | 不计 | 由声明驱动的框架写（不变） |
| TR-018 | `runtime{fn Controller::propagate_mutations_with_phase1_in_tx}` | 无 | 无 | 不计 | 由声明驱动的框架写（不变） |
| TR-019 | `runtime{fn Controller::propagate_mutations_with_phase1_in_tx}` | 无 | 无 | 不计 | 由声明驱动的框架写（不变） |
| TR-022 | `async_computations{fn OutboxEngine::fail_outbox}` | 无 | 「（TR-032 已锁定，其余四行在本批）」 | 7 | 由声明驱动的框架写（不变） |
| TR-025 | 无 | `runtime{fn ActionWriteContext::atomic_increment}` | 无 | 不计 | 由声明驱动的框架写（不变） |
| TR-031 | `async_computations{fn OutboxEngine::fail_outbox}` | 无 | 无 | 不计 | 由声明驱动的框架写（不变） |
| TR-032 | `runtime/pkg.generated.mbti[type RuntimeHook]`；`runtime{type RuntimeHook}` | 无 | 「声明：表随 schema 的 `OutboxSpec`……条目由声明的订阅写入」 | 2 | 由声明驱动的框架写（不变） |
| TR-035 | 无 | `runtime{fn ActionWriteContext::atomic_compare_and_set}`；`runtime{fn ActionWriteContext::atomic_increment}` | 无 | 不计 | 由声明驱动的框架写（不变） |
| TR-037 | 无 | `runtime{fn ActionWriteContext::create_facts_batch}`；`runtime{fn ActionWriteContext::update_fact}`；`runtime{fn Controller::propagate_mutations_with_phase1_in_tx}` | 无 | 不计 | 由声明驱动的框架写（不变） |
| TR-054 | `runtime{type ComputationContext}`；`runtime{fn ComputationContext::new}`；`runtime{fn ComputationContext::with_owner_scope}`；`runtime{fn ComputationRegistry::resolve_schema_handles}`；`async_computations{fn AsyncComputationEngine::handle_async_return}` | `async_computations{fn controller_tables}`；`async_computations{fn collision_refusal}`；`runtime{fn ComputationContext::set_owned_global_value}` | 「两处都存自己的副本」之后加两句；「id 与目标钉在绑定上」 | 3、4、5 | 由声明驱动的框架写（不变） |
| TR-071 | `computations{fn ScopedSequenceHandle::reserve_sequence_range}`；`runtime/pkg.generated.mbti[type RuntimeHook]`；`runtime{type RuntimeHook}` | `runtime{fn ComputationContext::set_internal_state}`；`runtime{fn ComputationContext::find_relation_by_id}`；`runtime{fn ComputationContext::find_relations}`；`runtime{fn ComputationRegistry::resolve_schema_handles}`；`runtime{fn ComputationContext::new}`；`runtime{fn ComputationContext::update_owned_entity}` | 整段删去第二次裁定的比较 | 6 | 由声明驱动的框架写（不变） |
