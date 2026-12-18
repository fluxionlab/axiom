```text
status: 已完成
design-round: 1/3
cycle: 3/4
current-milestone: M-03
milestones: 3/3
risks: 3/3
progress: 剩余未闭合编号要求数(down): 8, 5, 3, 0
reentries: 0
next-step: 已完成（交主 agent 汇总并合入终态文档）
```

# 设计文档：Axiom v2.1.2 精确补强：谓词静态拦截、Outbox 上升沿触发、声明式单行守卫与终态读取

## 1. 背景与基线

- **工作目录与分支**：`/Users/camus/Work/fluxionlab/axiom-v212-outbox-edge-and-guards`，分支 `axiom-v212-outbox-edge-and-guards`（切自 `origin/main`）。严禁修改或操作 `/Users/camus/Work/fluxionlab/axiom` 主工作目录。
- **任务开始基线 Git revision**：`dad229ca70e8b7a47ae20f5ca9450a2d5d09ed2f`（`evidence/d0/baseline-rev.txt`，除本任务流程目录与 gitignored `node_modules` 软链外工作树干净）。
- **基线门禁实测**（`evidence/d0/baseline-ci.log`、`evidence/d0/exp_01_baseline_summary.txt`）：
  - `bash scripts/ci.sh`：退出 `0`，总墙钟 `147s`。
  - `src/core` `--target wasm-gc`：`65/65` 通过。
  - `--target native`：`623/623` 通过（SQLite + 真实 PostgreSQL `127.0.0.1:55439`）。
  - `--target js`：`622/622` 通过（Node 26 `node:sqlite` + `pg` 真实 PostgreSQL `127.0.0.1:55439`）。
  - `AXIOM_Q06_SNAPSHOT` 基线 `4/4`（SQLite/PG × `native`/`js`）三项哈希字节级一致：
    - `v1_model_hash`: `3341b4f1603726b0f30e4f005e3418138f75c0f9b0baf4f432bfd50896feea2f`
    - `v2_model_hash`: `3979ad27ff7e6dbc9194379f349431b96a15c8905c80bce41cfc1f801410c92d`
    - `diff_hash`: `b7123ddbea02cabf26d3afff0edf3d965b34d891a2652259fc62725cbd4e62cf`
- **关键代码现状核实**（`evidence/d0/exp_02_structural_census.txt`、`evidence/d0/exp_04_r01_retirement.txt`）：
  - `src/core/schema.mbt:3110–3164`：`validate_conditions` 由两处调用（`src/core/schema.mbt:3956` 校验 `Interaction.conditions`，`src/core/compile.mbt:1541` 校验 `PolicyBinding.conditions`），当前仅调用 `validate_bool_exp_keys`，漏拦截 `BoolExp::Exists`、`BoolExp::NotExists`、`BoolExp::HierarchyMatch`；运行期 `src/runtime/controller.mbt:2180–2182` 对三者硬编码返回 `false`。
  - `src/core/ports.mbt:46–87`：`OutboxSpec` 现有 11 字段，全仓 `71` 处 `OutboxSpec::new` 调用、`0` 处结构体字面量构造；`src/core/compiler_passes.mbt:2429–2459` Pass 3 已对订阅 `Update`/`Delete` 的 `OutboxSpec` 调用 `add_match_exp_live_old`；`src/async_computations/outbox.mbt:2079–2103` 当前仅对单侧快照求值 `match_exp`。
  - `src/core/interaction.mbt:90–198`：`AdmissionLockMode` 含 4 个变体（`RecordLock`、`MatchLock`、`HierarchyLock`、`RelatedRecordLock`，全仓 `15` 处 `RecordLock` 引用）；`Condition` 现有 5 字段，全仓 `106` 处 `Condition::new` 调用、`0` 处结构体字面量构造、`0` 处既有 `Condition.predicate` 含 `Exists`/`NotExists`/`HierarchyMatch`。
  - `src/core/compiler_passes.mbt:930–939, 1261–1307`：Pass 1 `interaction_has_admission_locks` 已自动检查 `it.admission_snapshot` 与 `schema.effective_conditions(it.name)`（含 `PolicyBinding.conditions`），将携带 `AdmissionSnapshot` 锁的无订阅 `ActionKind::Get` 编为 `ExecutionMode::TransactionalRead`（走 `execute_dispatch_attempt_in_tx -> acquire_admission_snapshot -> evaluate_conditions`，零 `_InteractionEvent_` 写入），将无锁无订阅 `ActionKind::Get` 编为 `ExecutionMode::ReadOnlyQuery`（走 `execute_readonly_get_dispatch -> evaluate_conditions`，零 SQL 事务、零 `_InteractionEvent_` 写入）；`src/runtime/errors.mbt:74–81` 中 `RuntimeError::AdmissionDenied` 字段为 `(interaction~, condition~, reason~, code~, status_hint~, params~)`（无 `retryable` 字段）。
  - `src/migration/manifest.mbt:1149–1264`：`encode_conditions` 与 `encode_outbox_spec` 采用确定性 JSON 编码；既有 `violation_code` 已采用非默认条件输出规范保证哈希零漂移。
  - `src/runtime/controller.mbt:60–74`：`DispatchResult` 暴露 `mutations : Array[@storage.RecordMutationEvent]`，尚无 `latest_record` / `final_records` 纯只读方法；`src/moon.pkg` 导入全部 7 个活跃子包，跨 `computations` + `async_computations` 联调测试应落位根包 `src/` 以严守单向无环 DAG。

## 2. 目标与完成定义

| 目标 / 要求 | 承重关系 | 确立方式 |
|---|---|---|
| 核心目标 1 | — | 契约 `C-01` 通过（覆盖 `REQ-01`–`REQ-03` + `B1` + `B3` 中 `AXIOM_Q06_SNAPSHOT` 4/4 与 `outbox_test.mbt` 零退化） |
| 核心目标 2 | — | 契约 `C-02` 通过（覆盖 `REQ-04`–`REQ-05` + `B1` + `B2` + `B3` 中 `AXIOM_Q06_SNAPSHOT` 4/4） |
| 核心目标 3 | — | 契约 `C-03` 通过（覆盖 `REQ-06`–`REQ-08` + 全仓 `bash scripts/ci.sh` + `B1`/`B2`/`B3` + `origin/main` 干净克隆终验） |
| `REQ-01` | 承重：核心目标 1 | `src/core/v212_condition_and_outbox_compile_test.mbt`（`wasm-gc`/`native`/`js`）覆盖 `Interaction` 与 `PolicyBinding` 顶层及嵌套 `And`/`Or`/`Not` 下的 `Exists`/`NotExists`/`HierarchyMatch` 编译拦截与清晰指路报错 |
| `REQ-02` | 承重：核心目标 1 | `src/core/v212_condition_and_outbox_compile_test.mbt` 校验 `OutboxSpec.trigger_on_enter_match` 编译规则与 Pass 3 `live_old_columns`；`src/migration/v212_outbox_edge_manifest_wbtest.mbt` 校验条件序列化；`AXIOM_Q06_SNAPSHOT` 4/4 零漂移 |
| `REQ-03` | 承重：核心目标 1 | `src/async_computations/v212_outbox_enter_match_test.mbt` 与 `src/v212_outbox_edge_rsm_e2e_test.mbt`（SQLite + PG `55439`，`native` + `js`）实证 `ExternalProcessSpec::settle_external_process`、`RecordStateMachine`、直接更新、`erase_subject(Pseudonymize)` 上升沿与双 Outbox 共存；`outbox_test.mbt` 全绿 |
| `REQ-04` | 承重：核心目标 2 | `src/core/v212_record_guard_compile_test.mbt`（`wasm-gc`/`native`/`js`）与 `src/migration/v212_record_guard_manifest_wbtest.mbt` 校验 `RecordGuardSpec`、`Condition::record_guard`、`Condition.status_hint` 全部编译校验与条件序列化；`B2` 确认 `AdmissionLockMode` 4 变体零改动 |
| `REQ-05` | 承重：核心目标 2 | `src/runtime/v212_record_guard_runtime_test.mbt`（SQLite + PG `55439`，`native` + `js`）实证写事务（`TransactionalWrite`）、带 `RecordGuardSpec` 的 `ActionKind::Get`（经 Pass 1 编为 `TransactionalRead`，零 `_InteractionEvent_` 写入）与无锁 `ActionKind::Get`（`ReadOnlyQuery`，零 SQL 事务验证 `predicate`/`handler_name` + `status_hint`）以及 `Public`/`Protected`/`Internal`、`PolicyBinding`、`And`/`Or`/`Not`、短路顺序与 Fail-Closed `404`/`403`/`status_hint` |
| `REQ-06` | 承重：核心目标 3 | `src/runtime/v212_dispatch_result_latest_record_test.mbt`（`native` + `js`）覆盖 `latest_record` / `final_records` 因果覆盖、删除清除、首次出现顺序与 `mutations` 只读不变性 |
| `REQ-07` | 承重：核心目标 3 | `src/facade.mbt` 重导出 `RecordGuardSpec`；`src/facade_test.mbt` 与 `src/v212_facade_latest_record_e2e_test.mbt`（SQLite + PG `55439`，`native` + `js`）实证 `ScopedSequence` + `RecordStateMachine` 零额外 SQL 终态读取 |
| `REQ-08` | 承重：核心目标 1、2、3 | `moon info && moon fmt`、合入 `origin/main`、`bash scripts/ci.sh` 全绿、PR 合入 `origin/main`、`origin/main` `/tmp` 干净克隆复验 `bash scripts/ci.sh` 全绿、`B1`/`B2`/`B3` 零违规 |

- **REQ-05 概念 4 口径确认（`d1` 独立评审）**：Task 中 `REQ-05` 括号内原述「在 `execute_readonly_get_dispatch` 中通过只读 `ReadExecutor` 填充并封存 `AdmissionSnapshotView`」与 Pass 1 既有不变量（`src/core/compiler_passes.mbt:1261–1307`，已由 `src/core/compiler_passes_test.mbt` 与 `src/runtime/v2_runtime_contracts_test.mbt:945–974` 锁定）直接冲突。经独立评审依据 `evidence/d1/exp_01_b01_pass1_routing.txt` 确认按 `D-05` 口径执行：带 `RecordGuardSpec`/`RecordLock` 的无订阅 `ActionKind::Get` 经 Pass 1 路由至 `ExecutionMode::TransactionalRead`（零 `_InteractionEvent_` 写入，封存锁定快照并收集 `@secret`），无锁 `ActionKind::Get` 保持 `ExecutionMode::ReadOnlyQuery`（零 SQL 事务验证 `predicate`/`handler_name` + `status_hint`）；核心目标 2 与 `REQ-05` 的结果与零残余质量标准不变。
- **完成定义**：全部核心目标契约 `C-01..C-03` 通过，全部风险 `R-01..R-03` 退休，全部里程碑 `M-01..M-03` 标为 `已完成`。

## 3. 决定登记

- **D-01（`Condition.predicate` 递归静态拦截不支持谓词）**：
  - **结论**：在 `src/core/schema.mbt` 新增私有递归辅助函数 `validate_condition_predicate_supported(interaction_name, cond_name, expr)`，在 `validate_conditions` 对 `c.predicate = Some(expr)` 调用（自动覆盖 `Interaction.conditions` 与 `PolicyBinding.conditions`）。递归遍历 `And`/`Or`/`Not`，遇到 `BoolExp::Exists`、`BoolExp::NotExists` 或 `BoolExp::HierarchyMatch` 立即抛出 `SchemaError::InvalidInteraction`，错误信息明确指出不支持的谓词种类并指路改用 `DataPolicy.match_exp`、`AdmissionLockMode::MatchLock`/`HierarchyLock` 或 `Condition::record_guard`/`handler_name`。
  - **理由**：`eval_payload_bool_exp` 仅对请求 `payload` 与 `user_id` 做纯内存求值，无法访问数据库表，编译期拒绝可彻底根除静默返回 `false` 的配置陷阱。
  - **证据位置**：`src/core/schema.mbt:3110–3164`、`src/runtime/controller.mbt:2180–2182`、`evidence/d0/exp_04_r01_retirement.txt`（既有全仓 `0` 处命中）。
  - **被否替代方案**：在运行期 `eval_payload_bool_exp` 中抛 `RuntimeError::Unsupported`（违规配置逃逸到线上请求期，违反闭合编译原则）。
  - **返工后果**：若误拦 `Atom`/`FieldRef` 会破坏既有测试，在 `M-01` 编译测试立即暴露。

- **D-02（`OutboxSpec.trigger_on_enter_match` 编译校验、Pass 3 活跃度与清单条件编码）**：
  - **结论**：在 `src/core/ports.mbt` 向 `OutboxSpec` 末尾新增 `trigger_on_enter_match : Bool`，`OutboxSpec::new` 末尾新增 `trigger_on_enter_match~ : Bool = false`。在 `src/core/compile.mbt` 的 `validate_outboxes` 中，当 `ob.trigger_on_enter_match == true` 时强制校验：① `ob.match_exp` 必为 `Some(_)`（否则抛 `SchemaError::InvalidOutbox`）；② `ob.mutation_types` 必须至少包含 `Create` 或 `Update`（即不得仅含 `Delete`，否则抛 `SchemaError::InvalidOutbox`）。在 `src/core/compiler_passes.mbt` Pass 3 中，凡 `ob.trigger_on_enter_match == true` 或订阅 `Update`/`Delete`，均通过 `add_match_exp_live_old(ob.source_record, ob.match_exp, ...)` 将 `match_exp` 引用列纳入 `live_old_columns`（并经既有第 6 步 BFS 传播至物理基表，覆盖直接更新、`RecordStateMachine`、`ExternalProcessSpec::settle_external_process` 与 `erase_subject(Pseudonymize)` 路径）。在 `src/migration/manifest.mbt` 的 `encode_outbox_spec` 中仅当 `ob.trigger_on_enter_match == true` 时输出 `"trigger_on_enter_match": true`，为 `false` 时省略。
  - **理由**：零破坏全部 71 处既有 `OutboxSpec::new` 调用与 `AXIOM_Q06_SNAPSHOT` 4/4 哈希；确保任何修改 `match_exp` 相关列的更新不会退化为 `BlindSetUpdate`，`MinimalColumnProjection` 与 `FullSnapshot` 均完整保留旧列。
  - **证据位置**：`src/core/ports.mbt:46–87`、`src/core/compiler_passes.mbt:2429–2459`、`src/storage/er_storage.mbt:2705–2755`、`src/storage/concurrency_primitives.mbt:200–299`、`src/runtime/compliance.mbt:1851–1860`。
  - **被否替代方案**：对 `trigger_on_enter_match == true` 强制 `mark_full_old_snapshot`（会导致更新无关非匹配列也退化出多余 pre-SELECT，违背 Pass 3 精确列级活跃度设计）。
  - **返工后果**：若 `Update` 路径在未修改匹配列时走 `BlindSetUpdate` 导致 `ev.old_record == None`，由 `D-03` 严格拒绝入队保证零误触发；若修改了匹配列却漏列，会在 `M-01` 多列复合 `match_exp` 测试中暴露。

- **D-03（`OutboxSpec.trigger_on_enter_match` 运行期上升沿判定）**：
  - **结论**：在 `src/async_computations/outbox.mbt` 的 `before_commit` 事件匹配段：当 `spec.trigger_on_enter_match == false` 时保持现有分支一字不改；当 `spec.trigger_on_enter_match == true` 且 `spec.match_exp = Some(expr)` 时：
    - `MutationEventKind::Create`：仅当 `ev.record = Some(r)` 且 `eval_bool_exp_on_fields(expr, r.fields)` 为 `true` 时入队；
    - `MutationEventKind::Update`：仅当 `ev.record = Some(r)` 满足 `expr` **且** `ev.old_record = Some(old)` 且 `!eval_bool_exp_on_fields(expr, old.fields)` 时入队（`ev.old_record = None` 时严格跳过不入队，Fail-Closed 且与 `BlindSetUpdate` 无关列修改语义一致）；
    - `MutationEventKind::Delete`：直接跳过不入队。
  - **理由**：严格表达上升沿 `!eval(old) && eval(new)`；无论后续修改无关列（`BlindSetUpdate` 得 `old_record=None` 或 `FullSnapshot` 得 `eval(old)==true`）、自写同一终态或 `erase_subject(Pseudonymize)` 覆写 `@pii` 列（`FullSnapshot` 得 `eval(old)==true`），均严格 0 次重复入队；而离开匹配集后再重新进入匹配集可正确再次触发上升沿。
  - **证据位置**：`src/async_computations/outbox.mbt:2079–2103`、`src/async_computations/outbox_test.mbt:1545–1661`。
  - **被否替代方案**：在 `ev.old_record == None` 时放行入队（会导致 `PlanDriven` 无关列盲更新误重复入队）。
  - **返工后果**：若某条写路径修改了 `match_exp` 列却未填充 `old_record` 会导致首次跃迁漏入队，由 `M-01` 四路径端到端测试拦截。

- **D-04（`RecordGuardSpec`、`Condition::record_guard`、`Condition.status_hint` 与编译校验/清单编码）**：
  - **结论**：保持 `AdmissionLockMode` 现有四个变体字段签名一字不改。在 `src/core/interaction.mbt` 新增并导出 `#derive(Eq, Debug) pub(all) struct RecordGuardSpec { record_name : String; id_path : String; not_found_code : String?; owner_field : String?; forbidden_code : String? }` 与 `RecordGuardSpec::new(...)`；向 `Condition` 与 `Condition::new` 末尾新增可选默认字段 `record_guard~ : RecordGuardSpec? = None` 与 `status_hint~ : Int32? = None`；提供 `Condition::record_guard(name~, record_name~, id_path~, not_found_code~=None, owner_field~=None, forbidden_code~=None, status_hint~=None, extra_locks~=[]) -> Condition`，自动构造包含 `AdmissionLockMode::RecordLock(record_name~, id_path~, attribute_query=...)`（含 `"id"` 与去重后的 `owner_field`）及 `extra_locks` 的 `admission_snapshot = Some(AdmissionSnapshot::new(locks))`。
    - 在 `validate_conditions` 新增参数 `interaction_admission_snapshot : AdmissionSnapshot?`（`schema.mbt:3956` 传 `it.admission_snapshot`，`compile.mbt:1541` 传 `idx.interaction_map.get(pb.interaction_name)` 对应 `it.admission_snapshot`）：① `Condition` 至少声明 `predicate`/`handler_name`/`record_guard` 之一；② `rg.record_name` 须在 `entity_map` 中存在；③ `rg.id_path` 须满足 `has_prefix("payload.") && length() > 8 && is_valid_dotted_path`；④ `rg.not_found_code` 与 `rg.owner_field` 至少配置一项，且非 `None` 的 `not_found_code` 须非空；⑤ 若 `rg.owner_field = Some(f)`，则 `f` 须属于 `rg.record_name` 已知标量/内联外键/主键列集合（`"id"` 或 `collect_entity_scalar_and_inline_fk_fields`）且 `rg.forbidden_code` 必为 `Some(fc)` 且 `fc.length() > 0`；⑥ `c.admission_snapshot` 或 `interaction_admission_snapshot` 中必须存在满足 `lr == rg.record_name && lp == rg.id_path` 且（当 `owner_field = Some(f)` 时）`aq.length() == 0 || aq.contains("*") || aq.contains(f)` 的 `RecordLock`。
    - 在 `src/migration/manifest.mbt` 的 `encode_conditions` 中仅当 `c.record_guard is Some(_)` 时输出 `"record_guard"` 对象、仅当 `c.status_hint is Some(_)` 时输出 `"status_hint"` 数值，`None` 时完全省略。
  - **理由**：完全零破坏现有 `AdmissionLockMode`、`Condition::new` 及 `AXIOM_Q06_SNAPSHOT`；跨模块 `PolicyBinding` 通过自带 `Condition.admission_snapshot` 或复用目标交互 `Interaction.admission_snapshot` 均可编译通过并在运行期自动合并生效，缺失则编译期 Fail-Fast。
  - **证据位置**：`src/core/interaction.mbt:90–198`、`src/core/schema.mbt:3089–3164`、`src/core/compile.mbt:1528–1551`、`src/migration/v21_condition_manifest_wbtest.mbt`。
  - **被否替代方案**：修改 `AdmissionLockMode::RecordLock` 追加字段（直接违反任务明文红线，破坏既有模式匹配与构造）。
  - **返工后果**：若 `owner_field` 存在性检查未兼容内联外键列或视图基表属性会误报合法归属列，已在 `collect_entity_scalar_and_inline_fk_fields` 规避并在 `M-02` 覆盖测试。

- **D-05（`RecordGuardSpec` 与 `status_hint` 运行期求值及 Pass 1 三执行模式一致性）**：
  - **结论**：
    1. **严守 Pass 1 既有执行模式分流（零修改 `compiler_passes.mbt` Pass 1、零死代码）**：
       - **写交互 / 订阅或审计 `Get`（`ExecutionMode::TransactionalWrite`）** 与 **携带 `RecordGuardSpec`（必含覆盖 `RecordLock`）的无订阅 `ActionKind::Get`（`ExecutionMode::TransactionalRead`，无论内联于 `Interaction.conditions` 或跨模块挂载于 `PolicyBinding.conditions`）**：均经 Pass 1 `interaction_has_admission_locks == true` 统一路由至 `execute_dispatch_attempt_in_tx -> acquire_admission_snapshot -> collect_secret_values_from_snapshot -> evaluate_conditions`，在事务内获取拓扑有序行锁并封存 `AdmissionSnapshotView`（其中 `TransactionalRead` 保持 `persist_interaction_event = false`、零 `_InteractionEvent_` 写入与零 `Scheduler` 唤醒）；
       - **无锁无订阅 `ActionKind::Get`（`ExecutionMode::ReadOnlyQuery`）**：锁集合在编译期必为空，继续走 `execute_readonly_get_dispatch -> evaluate_conditions`（零 SQL 事务、零 `_InteractionEvent_` 写入），完整生效 `Condition.predicate` / `handler_name` 与 `Condition.status_hint`（含 `PolicyBinding`、`Public`/`Protected`/`Internal`、`And`/`Or`/`Not`）；不在 `execute_readonly_get_dispatch` 引入黑盒不可达的非空锁只读查询死代码。
    2. **短路求值与 Fail-Closed 错误语义**：在 `Controller::evaluate_conditions` 对 `Single(cond)` 严格按 `record_guard -> predicate -> handler_name` 顺序短路求值（天然兼容 `And`/`Or`/`Not`，且被 `TransactionalWrite`、`TransactionalRead`、`ReadOnlyQuery` 三路径共享同一实现）：
       - `cond.record_guard = Some(rg)`：以严格文本提取器 `extract_payload_strict_text_path(ctx, rg.id_path)` 从 `ctx.payload` 提取非空文本主键（支持 `"payload.<k>"` 及嵌套 JSON 字符串；缺失、空字符串、Int/Bool/Null/非文本均返回 `None`）：
         - 若主键提取为 `None`（Fail-Closed）：配了 `rg.not_found_code = Some(code)` 时以 `code=Some(code)`、`status_hint=Some(cond.status_hint.unwrap_or(404))` 拒绝；否则以 `code=cond.violation_code.or(rg.forbidden_code)`、`status_hint=Some(cond.status_hint.unwrap_or(400))` 拒绝；
         - 从已封存 `check_ctx.snapshot.get(rg.record_name, target_id)` 查记录：
           - 记录不存在：若 `rg.not_found_code = Some(code)`，返回失败 `code=Some(code)`、`status_hint=Some(cond.status_hint.unwrap_or(404))`；若 `not_found_code == None` 且 `rg.owner_field = Some(_)`，Fail-Closed 返回 `code=rg.forbidden_code`、`status_hint=Some(cond.status_hint.unwrap_or(403))`；
           - 记录存在且 `rg.owner_field = Some(f)`：检查 `check_ctx.interaction_ctx.user_id` 为 `Some(uid)` 且 `rec.get(f) == Some(@driver.SqlValue::Text(uid))`，否则返回失败 `code=rg.forbidden_code`、`status_hint=Some(cond.status_hint.unwrap_or(403))`；
       - `cond.predicate = Some(pred)`：求值为 `false` 时返回 `default_failure`，其中 `status_hint: cond.status_hint`（默认 `None` 零破坏既有行为）；
       - `cond.handler_name = Some(hname)`：布尔 handler 返回 `false` 或抛出未分类异常时携带 `status_hint: cond.status_hint`；`PolicyDecision::Deny` 在自身 `status_hint == None` 时回退 `cond.status_hint`。
       - 最终统一抛出仓库既有 `RuntimeError::AdmissionDenied(interaction~, condition~, reason~, code~, status_hint~, params~)`，零改动错误枚举签名。
  - **理由**：与 Pass 1 既有锁不变量（`compiler_passes.mbt:1261–1307`、`compiler_passes_test.mbt:231–234`、`v2_runtime_contracts_test.mbt:945–974`）100% 一致，同时实现 `TransactionalWrite`、`TransactionalRead`（带锁 `Get`）、`ReadOnlyQuery`（无锁 `Get`）三路径的统一求值与零死代码。
  - **证据位置**：`src/core/compiler_passes.mbt:930–939, 1261–1307`、`src/runtime/controller.mbt:2388–2515, 2791–2820, 3583–3610`、`src/runtime/v2_runtime_contracts_test.mbt:945–974`、`src/runtime/errors.mbt:74–81`、`evidence/d1/exp_01_b01_pass1_routing.txt`。
  - **被否替代方案**：① 修改 Pass 1 让带 `RecordLock` 的 `Get` 降级为 `ReadOnlyQuery`（破坏 `compiler_passes_test.mbt` 与 `v2_runtime_contracts_test.mbt` 锁定契约）；② 在 `execute_readonly_get_dispatch` 新增黑盒 `dispatch` 下不可达的非空锁只读加载分支（死代码无法被黑盒路径覆盖）；③ 在 `evaluate_conditions` 中绕过 `AdmissionSnapshotView` 直接查库（违反快照封存与防死锁契约）。
  - **返工后果**：由 `M-02` 实证 `Get + RecordGuardSpec`（内联与 `PolicyBinding`）走 `TransactionalRead` 零 `_InteractionEvent_` 写入，以及无锁 `Get + predicate + status_hint` 走 `ReadOnlyQuery` 零 SQL 事务，彻底消除契约错位。

- **D-06（`DispatchResult::latest_record` / `final_records` 因果收敛语义与 `@axiom` 门面重导出）**：
  - **结论**：保持 `DispatchResult.mutations` 原始因果事件序列一字不改。在 `src/runtime/controller.mbt` 为 `DispatchResult` 新增纯只读方法：
    - `pub fn DispatchResult::latest_record(self : DispatchResult, record_name : String, record_id? : String) -> @storage.Record?`：按 `self.mutations` 顺序扫描 `m.record_name == record_name`：指定 `record_id = Some(rid)` 时跟踪该 `rid` 的最新存活 `Create`/`Update` `Record` 快照（遇到 `Delete` 置 `None`）；未指定 `record_id` 时维护 `live : Map[String, @storage.Record]` 与写入序列 `touched_ids : Array[String]`（`Create`/`Update` 且 `m.record = Some(rec)` 写入并追加 `m.record_id`，`Delete` 从 `live` 移除），末尾逆序扫描 `touched_ids` 返回首个仍在 `live` 中的克隆 `Record`。
    - `pub fn DispatchResult::final_records(self : DispatchResult, record_name : String) -> Array[@storage.Record]`：维护首次出现顺序 `first_order : Array[String]` 与 `live : Map[String, @storage.Record]`，按首次出现顺序返回所有最终存活记录的克隆列表。
    - 在 `src/facade.mbt` 的 `pub using @core { ... }` 中重导出 `type RecordGuardSpec`（`DispatchResult` 已由 `pub using @runtime` 导出，其方法自动随类型可见）。
  - **理由**：精确满足未指定 `record_id` 时处理「最后写入行被删后回退到前序仍存活行」及多行同事务收敛语义，返回克隆防止调用方污染 `self.mutations`。
  - **证据位置**：`src/runtime/controller.mbt:60–74`、`src/storage/types.mbt:237–319`、`src/facade.mbt:7–135`。
  - **被否替代方案**：仅保留单变量 `last : Record?` 在遇任何 `Delete` 时全部清空（会在「建 o1 -> 建 o2 -> 删 o2」时错误返回 `None` 而漏掉仍存活的 `o1`）。
  - **返工后果**：纯函数无副作用，由 `M-03` 单元与双库联调测试覆盖。

## 4. 风险清单

| 编号 | 不确定的量 | 依赖它的决定 | 消除方式与预设分支 | 状态 |
|---|---|---|---|---|
| **R-01** | 向 `OutboxSpec`/`Condition` 追加字段及在 `validate_conditions` 拦截 `Exists`/`NotExists`/`HierarchyMatch` 是否破坏既有调用点或既有测试 | `D-01`、`D-02`、`D-04` | **立项期义务**：全仓源码普查证实 `OutboxSpec`/`Condition` 结构体字面量构造均为 `0` 处（全走 `::new`），既有 `Condition.predicate` 含三类谓词为 `0` 处（`evidence/d0/exp_04_r01_retirement.txt`）。已安全退休。 | `已退休`（`d0`） |
| **R-02** | `OutboxSpec.trigger_on_enter_match = true` 在 `PlanDriven` 盲更新/最小列投影、`RecordStateMachine`、`ExternalProcessSpec::settle_external_process` 及 `erase_subject(Pseudonymize)` 四类路径上是否完整捕获 `match_exp` 旧列且零重复入队 | `D-02`、`D-03` | 排入 **`M-01`**：验证 Pass 3 `live_old_columns`（含多列复合 `match_exp`）并在 SQLite + PG（`native` + `js`）实证全部四类路径；若发现任一写路径未按 `live_old_columns` 填充 `old_record`，即在该路径对齐 `PlanDriven` 投影策略而非退化为全表快照。 | `已退休`（`c=1`） |
| **R-03** | 跨模块 `PolicyBinding` 向无锁 `ActionKind::Get` 挂载 `Condition::record_guard` 时，Pass 1 自动升格 `TransactionalRead` 与 `acquire_admission_snapshot` 合并锁是否全路径零 `_InteractionEvent_` 写入，以及无锁 `ReadOnlyQuery` 路径下 `Condition.status_hint` / `Public`/`Protected`/`Internal` 是否 100% 一致无退化 | `D-04`、`D-05` | 排入 **`M-02`**：在 SQLite + PG（`native` + `js`）同时实证 ① `TransactionalWrite` 写交互、② 带 `RecordGuardSpec` 的 `ActionKind::Get`（内联及跨模块 `PolicyBinding` -> 核验 `ExecutionMode::TransactionalRead`、零 `_InteractionEvent_` 写入、锁封存与 `404`/`403`）、③ 无锁 `ActionKind::Get`（`ReadOnlyQuery` 零 SQL 事务下验证 `predicate`/`handler_name` + `status_hint`）及全量既有 `src/runtime` 与 `compiler_passes_test.mbt` 无退化。 | `已退休`（`c=2`） |

## 5. 验收契约

### 契约 C-01（对应核心目标 1：`Condition.predicate` 静态拦截与 `OutboxSpec.trigger_on_enter_match`）

- **人口的权威来源**：
  - A 类：`src/core/schema.mbt`（`validate_conditions`）、`src/core/ports.mbt`（`OutboxSpec`）、`src/core/compile.mbt`（`validate_outboxes`）、`src/core/compiler_passes.mbt`（Pass 3）、`src/async_computations/outbox.mbt`、`src/migration/manifest.mbt`（`encode_outbox_spec`）。
  - B 类（`B1`）：仓库 `src/**/*.mbt` 中全部既有 `OutboxSpec::new`（71 处）与 `Condition::new`（106 处）调用点及 `AXIOM_Q06_SNAPSHOT` 4/4 输出。
- **信任基**：MoonBit 1.0 编译器（`moonc v1.0.0-rc1`，`wasm-gc`/`native`/`js`）、SQLite、隔离 PostgreSQL `127.0.0.1:55439` 与仓库固有门禁 `scripts/ci.sh`。
- **未知即失败**：任何编译警告、测试跳过、未识别的 `BoolExp` 变体或未对齐的 `AXIOM_Q06_SNAPSHOT` 哈希均判失败。
- **残余容忍**：`0`（抄录自 Task「价值判断」）。
- **资格化方式**：正反对照——对 `Condition.predicate` 三类禁阻谓词（顶层及 `And`/`Or`/`Not` 嵌套，覆盖 `Interaction` 与 `PolicyBinding`）分别断言编译失败且报错含明确指路提示，同时合法 `Atom`/`FieldRef` 仍编译通过；对 `OutboxSpec.trigger_on_enter_match` 验证非法组合（缺 `match_exp`、仅 `Delete`）编译失败，运行期正向首次跃迁入队 `1` 条、负向无关列更新/自写终态/`Pseudonymize` 严格 `0` 条重复入队、默认 `false` CDC Outbox 照常收到脱敏更新。
- **A 类验收命令与预期**：
  1. `moon check --deny-warn --target wasm-gc src/core && moon test --target wasm-gc src/core`（退出 `0`，含 `v212_condition_and_outbox_compile_test.mbt` 全绿）
  2. `moon test --target native src/core/v212_condition_and_outbox_compile_test.mbt src/async_computations/outbox_test.mbt src/async_computations/v212_outbox_enter_match_test.mbt src/migration/v212_outbox_edge_manifest_wbtest.mbt src/v212_outbox_edge_rsm_e2e_test.mbt src/full_stack_parity_e2e_test.mbt`（退出 `0`）
  3. `NODE_PATH="$PWD/node_modules" moon test --target js src/core/v212_condition_and_outbox_compile_test.mbt src/async_computations/outbox_test.mbt src/async_computations/v212_outbox_enter_match_test.mbt src/migration/v212_outbox_edge_manifest_wbtest.mbt src/v212_outbox_edge_rsm_e2e_test.mbt src/full_stack_parity_e2e_test.mbt`（退出 `0`，`AXIOM_Q06_SNAPSHOT` 4/4 三项哈希与基线字节级一致）
- **一次真实切片上的运行（`d0` 基线）**：`evidence/d0/exp_03_contract_slices.txt` — `wasm-gc src/core` `65/65` 通过（`0s`）、`outbox_test.mbt` `7/7` 通过（`0s`）、`v21_condition_manifest_wbtest.mbt` `1/1` 通过（`1s`）；失败 `0`，未知 `0`；处理成员数 `73` 个测试，单次切片中位单位成本 `<1s`。

### 契约 C-02（对应核心目标 2：`RecordGuardSpec`、`Condition::record_guard` 与 `Condition.status_hint`）

- **人口的权威来源**：
  - A 类：`src/core/interaction.mbt`、`src/core/schema.mbt`（`validate_conditions`）、`src/core/compile.mbt`（`validate_policy_bindings`）、`src/runtime/controller.mbt`（`evaluate_conditions`、`execute_readonly_get_dispatch`、`execute_dispatch_attempt_in_tx`）、`src/migration/manifest.mbt`（`encode_conditions`）。
  - B 类（`B2`）：`src/core/pkg.generated.mbti` 中 `AdmissionLockMode` 四个变体签名与既有 `Condition::new` 106 处调用点；`AXIOM_Q06_SNAPSHOT` 4/4。
- **信任基**：同 `C-01`。
- **未知即失败**：`AdmissionLockMode` 任一现有变体签名变动、缺失/非法 `id_path` 未 Fail-Closed、Pass 1 既有 `TransactionalRead` / `ReadOnlyQuery` 契约被破坏或静默放行越权均判失败。
- **残余容忍**：`0`（抄录自 Task「价值判断」）。
- **资格化方式**：正反对照——覆盖全部 6 条编译期校验正负例（含跨模块 `PolicyBinding` 自带锁 vs 缺锁），运行期覆盖写事务（`TransactionalWrite`）、带 `RecordGuardSpec` 的 `ActionKind::Get`（经 Pass 1 编为 `TransactionalRead`，核验零 `_InteractionEvent_` 写入与跨模块 `PolicyBinding` 合并锁）、无锁 `ActionKind::Get`（`ReadOnlyQuery` 零事务下核验 `predicate`/`handler_name` + `status_hint`）、`Public`/`Protected`/`Internal`、`And`/`Or`/`Not`、`record_guard -> predicate -> handler_name` 短路、`status_hint` 默认与覆写、缺参/空串/非文本/缺行/越权全部 Fail-Closed。
- **A 类验收命令与预期**：
  1. `moon check --deny-warn --target wasm-gc src/core && moon test --target wasm-gc src/core`（退出 `0`，含 `v212_record_guard_compile_test.mbt` 全绿）
  2. `moon test --target native src/core/v212_record_guard_compile_test.mbt src/runtime/v212_record_guard_runtime_test.mbt src/runtime/v2_runtime_contracts_test.mbt src/runtime/v21_exists_policy_and_lock_test.mbt src/runtime/v21_post_commit_auto_erase_internal_test.mbt src/migration/v212_record_guard_manifest_wbtest.mbt src/full_stack_parity_e2e_test.mbt`（退出 `0`）
  3. `NODE_PATH="$PWD/node_modules" moon test --target js src/core/v212_record_guard_compile_test.mbt src/runtime/v212_record_guard_runtime_test.mbt src/runtime/v2_runtime_contracts_test.mbt src/runtime/v21_exists_policy_and_lock_test.mbt src/runtime/v21_post_commit_auto_erase_internal_test.mbt src/migration/v212_record_guard_manifest_wbtest.mbt src/full_stack_parity_e2e_test.mbt`（退出 `0`，`AXIOM_Q06_SNAPSHOT` 4/4 零漂移）
  4. `B2` 接口兼容检查：`git diff origin/main -- src/core/pkg.generated.mbti` 确认 `AdmissionLockMode` 四个变体签名零变更。
- **一次真实切片上的运行（`d0` 基线）**：`evidence/d0/exp_03_contract_slices.txt` — `v21_exists_policy_and_lock_test.mbt` `1/1` 通过（`0s`），`wasm-gc src/core` `65/65` 通过；失败 `0`，未知 `0`；处理成员数 `66` 个测试，单位成本 `<1s`。

### 契约 C-03（对应核心目标 3：`DispatchResult` 终态读取、`@axiom` 门面闭合与全仓合入终验）

- **人口的权威来源**：
  - A 类：`src/runtime/controller.mbt`（`DispatchResult::latest_record` / `final_records`）、`src/facade.mbt`、`src/facade_test.mbt`、`src/v212_facade_latest_record_e2e_test.mbt`。
  - B 类（`B3`）：全仓 `src/**`（`moon info` native vs js `.mbti` 一致性、`bash scripts/ci.sh` 全量测试、累计 `src/` diff 术语卫生零下游业务词汇、`AXIOM_Q06_SNAPSHOT` 4/4 零漂移、PR 合入 `origin/main` 后的干净克隆复验）。
- **信任基**：`scripts/ci.sh`（全量 6 阶段门禁）、GitHub PR 合并记录与 `/tmp` 独立干净克隆。
- **未知即失败**：`src/pkg.generated.mbti` 缺导出、native/js `.mbti` 分叉、CI 任一测试失败、术语卫生任一命中或 `origin/main` 干净克隆复验失败均判失败。
- **残余容忍**：`0`（抄录自 Task「价值判断」）。
- **资格化方式**：单元测试覆盖 `latest_record`（带/不带 `record_id`、覆盖、删除回退、全删返回 `None`、`mutations` 只读不变）与 `final_records`（首次出现顺序与删除过滤）；双库双目标联调实证 `wctx.create_fact` 触发 `ScopedSequence` + `RecordStateMachine` 后经 `res.latest_record` 零额外 SQL 获取最新序号与 RSM 状态；全仓 `bash scripts/ci.sh` + `origin/main` `/tmp` 干净克隆终验。
- **A 类验收命令与预期**：
  1. `moon test --target native src/runtime/v212_dispatch_result_latest_record_test.mbt src/facade_test.mbt src/v212_facade_latest_record_e2e_test.mbt`（退出 `0`）
  2. `NODE_PATH="$PWD/node_modules" moon test --target js src/runtime/v212_dispatch_result_latest_record_test.mbt src/facade_test.mbt src/v212_facade_latest_record_e2e_test.mbt`（退出 `0`）
  3. `bash scripts/ci.sh`（退出 `0`，`wasm-gc`/`native`/`js` 全绿、`outbox_test.mbt` 全绿、`AXIOM_Q06_SNAPSHOT` 4/4 零漂移、`.mbti` 零漂移零分叉）
  4. PR 合入 `origin/main` 后于 `/tmp` 独立干净克隆 `origin/main` 运行 `bash scripts/ci.sh`（退出 `0`）。
- **一次真实切片上的运行（`d0` 基线）**：`evidence/d0/exp_03_contract_slices.txt` 与 `evidence/d0/baseline-ci.log` — `src/facade_test.mbt` `8/8` 通过（`0s`），完整 `bash scripts/ci.sh` `147s` 全绿（`wasm-gc 65/65`、`native 623/623`、`js 622/622`）；失败 `0`，未知 `0`。

## 6. 圈计划

| 里程碑 | 状态 | 覆盖要求 | 前置 | 退休风险 | 预计圈数 | 初始步划分 |
|---|---|---|---|---|---|---|
| **M-01**（竖切片）：编译期谓词拦截与 `OutboxSpec.trigger_on_enter_match` 上升沿触发 | `已完成` | `REQ-01`、`REQ-02`、`REQ-03` | 无 | `R-02` | `1` 圈（`c=1`） | `M-01-S1`（1 步闭环） |
| **M-02**：声明式单行守卫 `RecordGuardSpec`、`Condition::record_guard` 与 `Condition.status_hint` | `已完成` | `REQ-04`、`REQ-05` | `M-01` | `R-03` | `1` 圈（`c=2`） | `M-02-S1`（1 步闭环） |
| **M-03**：`DispatchResult` 终态读取、`@axiom` 门面闭合、全仓 CI 与 PR 合入终验 | `已完成` | `REQ-06`、`REQ-07`、`REQ-08` | `M-02` | 无（全部已退休） | `1` 圈（`c=3`） | `M-03-S1`（1 步闭环） |

- **全局进度量**：`剩余未闭合编号要求数(down)`（初值 `8`，预期轨迹 `8 -> 5 -> 3 -> 0`；各里程碑共享同一单调口径，直接以 `progress append` 连续记录）。
- **M-01 详细定义**：
  - **可观察结果**：`Condition.predicate` 含 `Exists`/`NotExists`/`HierarchyMatch` 在 `Schema::compile` 立即报 `SchemaError::InvalidInteraction`（含明确指路提示）；`OutboxSpec.trigger_on_enter_match` 编译校验、Pass 3 `live_old_columns`、`outbox.mbt` 上升沿运行期、`manifest.mbt` 条件编码全部生效且四类更新路径端到端通过；`outbox_test.mbt` 与 `AXIOM_Q06_SNAPSHOT` 4/4 零退化。
  - **验收命令**：`moon fmt --check`、`moon info`（native & js `.mbti` 零分叉）、`moon check --deny-warn --target native/js`、契约 `C-01` 全部命令与术语卫生检查。
  - **量反映不了的完成条件**：① `outbox_test.mbt` 既有合规 CDC 测试零修改全绿；② `AXIOM_Q06_SNAPSHOT` 4/4 三项哈希与基线字节级一致；③ 含 `@pii` 宿主表经 `ExternalProcessSpec::settle_external_process`（无 `interaction_name`）+ 无关列更新 + `erase_subject(Pseudonymize)` 在 SQLite & PG（`native` & `js`）实证上升沿与默认 CDC Outbox 共存。
- **M-02 详细定义**：
  - **可观察结果**：零改动 `AdmissionLockMode` 四变体签名与 Pass 1 既有锁路由契约；`RecordGuardSpec`、`Condition::record_guard`、`Condition.status_hint` 完成编译校验与清单条件编码；写事务（`TransactionalWrite`）、带 `RecordGuardSpec` 的 `ActionKind::Get`（`TransactionalRead`，零 `_InteractionEvent_` 写入，含内联与跨模块 `PolicyBinding`）、无锁 `ActionKind::Get`（`ReadOnlyQuery`，零 SQL 事务验证 `predicate`/`handler_name` + `status_hint`）以及 `Public`/`Protected`/`Internal`、`And`/`Or`/`Not` 运行期 100% 一致生效并 Fail-Closed 返回精确 `404`/`403`/`status_hint`。
  - **验收命令**：`moon fmt --check`、`moon info`（native & js `.mbti` 零分叉）、`moon check --deny-warn --target native/js`、契约 `C-02` 全部命令（含 `src/core/compiler_passes_test.mbt` 与 `src/runtime/v2_runtime_contracts_test.mbt` 零退化）、`B2` `AdmissionLockMode` 签名零变动核验与术语卫生检查。
  - **量反映不了的完成条件**：① `AdmissionLockMode` 四个变体签名零变更；② Pass 1 既有 `TransactionalRead` / `ReadOnlyQuery` 契约零退化（带 `RecordGuardSpec` 的无订阅 `Get` 零 `_InteractionEvent_` 写入，无锁 `ReadOnlyQuery` 零 SQL 事务）；③ `AXIOM_Q06_SNAPSHOT` 4/4 零漂移。
- **M-03 详细定义**：
  - **可观察结果**：`DispatchResult::latest_record` / `final_records` 正确实现且 `DispatchResult.mutations` 原始因果序列一字不改；`src/facade.mbt` 重导出 `RecordGuardSpec`；`ScopedSequence` + `RecordStateMachine` 零额外 SQL 终态读取双库双目标通过；同步 `origin/main` 后 `bash scripts/ci.sh` 全绿并经 PR 合入 `origin/main`，由验收者在 `/tmp` 对 `origin/main` 建独立干净克隆复验 `bash scripts/ci.sh` 全绿。
  - **验收命令**：契约 `C-03` 全部命令、`B1`/`B2`/`B3` 全称结构与术语卫生检查、PR `MERGED` 状态核验及 `/tmp` `origin/main` 干净克隆完整 `bash scripts/ci.sh`。
  - **量反映不了的完成条件**：① `DispatchResult.mutations` 未被改动；② PR 合入 `origin/main` 且不包含无关文件；③ `/Users/camus/Work/fluxionlab/axiom` 主工作目录全程零修改零操作。

## 7. 估算与硬预算

- **预计总圈数 `C = 4`**（3 个里程碑各 1 步 = 3 圈，预留 1 圈局部返工缓冲）。
- **单位成本依据**（引用本项目上一任务 `docs/axiom-v211-transfer-cas-and-codec/retro.md` 终止总结实测值）：
  - 独立评审：`3.5` 分钟/次（2 次实测 `4m`、`3m`）
  - 工作者：均值 `9.7` 分钟/步、中位 `8` 分钟/步（3 步实测 `14m`、`8m`、`7m`）
  - 验收者（含干净克隆与测试道/完整 CI）：均值 `5.3` 分钟/圈、中位 `5` 分钟/圈（3 圈实测 `6m`、`5m`、`5m`）
  - 复评率：`0 / 3 = 0.00`
  - 预计本任务总活动墙钟：`~45–60` 分钟（含 2 次完整 `bash scripts/ci.sh` 各 `~2.5m`）；下一次核对点：`c=1` 验收结束。
- **用户硬预算（不随估算上调）**：
  - 外部付费验证上限：**`USD 0`**（来源：Task 需求与价值判断；当前已用量：**`USD 0`**）。
  - 数据库资源隔离：仅使用本地 SQLite 与隔离 Docker 容器 `axiom-pg-test`（`127.0.0.1:55439`），严禁触碰 `5432`/`5433`/`55440`。
