# Cycle 10 acceptor: independent adjudication of the 15 step-3 rows (written before reading the worker's 归类/依据 columns)

Source: clean clone of 6d40413 (src/ identical to 0a81e35). Criterion: P-1 (a), P-3/P-4 supplements, design D-03/D-05/D-06/D-15, and the
population.md (viii) clarified rule "classify a hand-out by the writes the handed-out handle still has after all closures land;
nothing left -> 本项关闭 with prerequisites".

Anchoring note: the proposal (in the acceptance file) lists the group membership and per-group judgement split; the
`git diff` of population.md non-row text and the rerun log grep (lines 439-440) exposed the section-6 summary labels before this file was written.
The judgements below are derived from the source reads listed with each row.

| Row | Symbol | Acceptor verdict | Source read |
|---|---|---|---|
| HX-056 | Controller::register_action (:410) | 交互之内的写（第 2、3 项） | controller.mbt:1204-1219 stores handler by interaction name, rejects Get; only invoked at controller.mbt:3381 inside execute_dispatch_attempt_in_tx_inner, i.e. inside interaction dispatch; ActionWriteContext is G5 (P-14 (i)) |
| HX-058 | Controller::register_transactional_audit_callback (:426) | 本项关闭（前提 TR-098、TR-099 删除，M-06） | TransactionalAuditContext public surface (.mbti 826-852): public fields are data only; dispatch raises NestedDispatch (audit.mbt:230); rest are reads; only writes are TR-098/TR-099, deleted by D-06; callback kept as read-only observer (P-3 supplement) |
| HX-060 | Controller::run_in_storage_transaction (:433) | 本项关闭（删除，D-06） | D-06 deletes the method, the type and its re-export |
| HX-061 | StorageTransactionScope::run_in_business_transaction (:771) | 本项关闭（随类型删除，D-06） | method of StorageTransactionScope, deleted with the type; body (business_transaction.mbt:1419) raises BusinessTransactionBoundary, never calls the callback |
| HX-085 | BusinessTransactionScope::run_in_business_transaction (:203) | 交互之内的写（前提 TR-102–TR-108 删除 M-06；TR-100/TR-101 归交互之内） | body (business_transaction.mbt:185) raises Reentrant, never calls the callback; the type's remaining writes after M-06 are dispatch/dispatch_internal (TR-100/TR-101, still unclassified) |
| HX-086 | BusinessTransactionScope::with_savepoint (:206) | 交互之内的写（同上前提） | body (:614) calls f(self) under a SAVEPOINT: hands the same scope back; same residual writes as HX-085 |
| HX-001 | AsyncCleanupHookContext.storage | 本项关闭（前提 SW-001–SW-044 加闸，M-03） | engine.mbt:1118 passes controller.storage to the on_tasks_deleted callback of cleanup_async_tasks (.mbti :87); after D-03 ERStorage only reads/DDL; unlike HX-078 no driver is handed out with it |
| HX-002 | AsyncCleanupHookContext.tx | 范围外并已登记（OOS-03） | same callback receives the kernel's framework tx (engine.mbt:1120): raw SQL inside a kernel transaction handed to an application callback = OOS-03 (callback parameters' transaction connection) |
| HX-050 | FaultInjectingDriver::inner | 范围外并已登记（OOS-05） | returns the driver the caller passed to wrap; no non-test kernel code constructs FaultInjectingDriver (grep: only facade re-export) |
| HX-051 | FaultInjectingDriver::wrap | 范围外并已登记（OOS-05） | wraps the caller's driver, forwards execute/query; adds no capability beyond the caller's own driver |
| HX-053 | Controller.storage | 本项关闭（D-03：私有字段 + 加闸访问器） | P-4 (a) named; controller.mbt:1050 |
| HX-054 | Controller::driver | 本项关闭（D-03 加闸） | controller.mbt:1455 returns the kernel's driver |
| HX-055 | Controller::read_replica_driver | 本项关闭（D-15） | controller.mbt:1145 returns the kernel-held replica driver |
| HX-080 | ERStorage::new | 本项关闭（前提 SW 加闸，M-03） | D-03 keeps constructors ungated; the handle has no driver field (er_storage.mbt fields), writes need caller driver + gated method |
| HX-081 | ERStorage::with_blob_store | 本项关闭（同上） | same as HX-080 |

## Addendum (written after comparing with the worker's columns; not a blind judgement)

The section-6 labels were visible before the table above was written, so 15/15 agreement is not itself evidence. For each row where
another class is arguable, the rejected alternative and the source fact that excludes it:

- HX-001 vs 范围外 (OOS-03). F-7 and the OOS-03 ledger row name this field among the five (c)-class ERStorage sources. Excluded because
  P-4 supplement three closes the *writes* of a (c)-class ERStorage in this item (write methods gated, D-03); OOS-03 only records that
  such handles keep read/DDL. The field carries no driver (engine.mbt:1118-1126 puts the tx in a separate field, HX-002), unlike the
  locked HX-078 whose open-trait parameter also carries the kernel's `&DatabaseDriver`. So nothing of this field remains writable after
  SW-001..SW-044 are gated -> 本项关闭 with that prerequisite.
- HX-002 vs 内核跨包管道 (P-4 (b)). (b) names kernel plumbing functions that hand a tx to *kernel* callers
  (run_in_retryable_framework_transaction etc., HX-059). Here the receiver is `on_tasks_deleted`, an application-supplied optional
  observer of `cleanup_async_tasks` (.mbti async_computations:87); gating it would not be "plumbing" gating but closing an application
  callback's raw-SQL access, which is P-4 (c) / OOS-03. Also vs 本项关闭: no listed decision closes it -> 范围外 (OOS-03).
- HX-085 vs 本项关闭 / "no class". The body (business_transaction.mbt:185-197) never calls the callback, so it hands nothing out at run
  time. There is no "hands out nothing" class; under the (viii) rule the row takes the residual write of the type named in its
  signature, which after M-06 is dispatch only (TR-100/TR-101). 本项关闭 would be wrong: the symbol stays (D-06 keeps the scope's
  run/dispatch/read surface) and the residual write is not removed by any closure. Conditional on TR-100/TR-101 being in-interaction.
- HX-086 vs 本项关闭. Same residual as HX-085; f(self) (:633) hands back the scope the caller already holds. Conditional likewise.
- HX-050/HX-051 vs 本项关闭 / OOS-03. The wrapped driver is always the one the caller passed to `wrap` (no non-test kernel caller of
  `wrap`: git grep shows only the definition at fault_injector.mbt:394); the wrapper forwards every DatabaseDriver method to it
  (:538-:630). No kernel-held object is handed out, so neither a closure nor OOS-03 (kernel's own driver) applies -> OOS-05.
- HX-055 vs OOS-05. The replica driver is supplied by the application, but D-15 (P-15 delegated decision, recorded in the design)
  closes it because code holding a Controller it did not build (HX-082, HX-083) would receive a driver it did not open. Acceptor
  follows the frozen decision.
- HX-058 vs 范围外 (OOS-04). OOS-04 is the missing declarative per-transaction summary, a capability gap, not a residual write path;
  after TR-098/TR-099 are deleted the context has reads only (.mbti 839-851; dispatch raises NestedDispatch, audit.mbt:230-244).
