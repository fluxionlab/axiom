```text
status: 已完成
design-round: 1/3
cycle: 9/8
current-milestone: M-04
milestones: 4/4
risks: 6/6
progress: 剩余未闭合编号要求数(down): 12, 10, 9, 9, 7, 7, 6, 4, 2, 0
reentries: 0
next-step: 已完成
```

# 设计文档：Axiom v2.1 声明式准入、Mealy 状态机代数闭合与托管运行时（Q-02）

## 1. 背景与基线

- **任务来源**：队列文档 `/Users/camus/Work/fluxionlab/axiom-v2-1-main/docs/axiom-v2-1/axiom-v2-1.md` 中 `Q-02` 正文与「各项共同约定」。
- **基线 Git 状态**：
  - 工作树：`/Users/camus/Work/fluxionlab/axiom-v21-mealy-algebra-and-managed-runtime`
  - 分支：`axiom-v21-mealy-algebra-and-managed-runtime`（切自 `axiom-v2-1`）
  - 基线提交：`d7c99f55754c75939ce1340fa59e6b94f6423883`（干净工作树）
- **基线完整门禁结果**（`bash scripts/ci.sh`，实测墙钟 `2m21s`）：
  - `moon fmt --check`：通过
  - `moon info` + native/js `.mbti` 零漂移零分叉：通过
  - `moon check --deny-warn`（`native` / `js` / `core wasm-gc`）：通过
  - `moon test --target wasm-gc ./src/core`：`48/48` 通过（`77ms`）
  - `moon test --target native`：`531/531` 通过（含 `AXIOM_V2_PERCEUS:iters=200,dispatches=800`、`PERF_CREATE_FACTS_BATCH_260`、`PERF_DERIVED_FIELDS_48_ENTITIES`）
  - `NODE_PATH="$PWD/node_modules" moon test --target js`：`530/530` 通过
  - 基线 `AXIOM_Q06_SNAPSHOT` 哈希基准：
    - `v1_model_hash = 3341b4f1603726b0f30e4f005e3418138f75c0f9b0baf4f432bfd50896feea2f`
    - `v2_model_hash = 3979ad27ff7e6dbc9194379f349431b96a15c8905c80bce41cfc1f801410c92d`
    - `diff_hash = b7123ddbea02cabf26d3afff0edf3d965b34d891a2652259fc62725cbd4e62cf`
- **立项期实证证据**（`docs/axiom-v21-mealy-algebra-and-managed-runtime/evidence/d0/`）：
  - `evidence/d0/exp_01_record_reader_signatures.txt`：核查 8 类上下文/运行时方法现状：`Controller`、`ConditionCheckContext`、`ActionWriteContext`、`AfterDispatchContext`、`SideEffectContext`、`PostCommitContext` 已具备 8 个只读方法；`BusinessTransactionScope` 缺 `now_ms`；根包 `ManagedRuntime` 仅具备 `find_one` 与 `count`，缺 `find_records`、`find_page`、`find_relations`、`aggregate`、`get_global_value`、`now_ms`。
  - `evidence/d0/exp_02_b2_ast_population.txt`：B2 全仓人口清查：`AdmissionLockMode` 非测试引用分布在 `core/{interaction,schema,compiler_passes}.mbt`、`runtime/admission_snapshot.mbt`、`migration/manifest.mbt` 与 `src/facade.mbt`；`InteractionVisibility` 分布在 `core/{annotations,interaction,plan,compile}.mbt` 与 `src/facade.mbt`；`RuntimeError::AdmissionDenied` 分布在 `runtime/{errors,controller,compliance,read_query}.mbt`。
  - `evidence/d0/exp_03_moonbit_syntax_probe.txt`：MoonBit 1.0（`moonc v1.0.0-rc1`）实测证实：① `suberror` 枚举变体与 `pub(open) trait` 方法不支持默认参数值 `= ...`（Probe A/B/D 报错 `[3002]`）；② `suberror` 支持带标签的 `Option` 字段（如 `code~ : String?`），`pub(open) trait` 支持带标签参数；③ **固有方法（含可选默认参数）可与同名 `pub(open) trait` 实现无警告共存**，同时支持泛型 `[R : RecordReader]` 与 Trait 对象 `&RecordReader`（Probe E 零警告通过）。
  - `evidence/d0/exp_04_unit_cost.txt`：单包 `src/core` 耗时 `77ms`（`wasm-gc`）/ `50ms`（`native`）；全仓 `raise ...AdmissionDenied` 测试构造点仅 3 处（`v21_secret_pii_runtime_test.mbt:166`、`v2_compliance_secret_pii_test.mbt:678`、`pg_transaction_protocol_test.mbt:560`），其余外部测试模式匹配均已使用 `..`。

## 2. 目标与完成定义

| 要求 | 归属核心目标 | 确立方式 | 覆盖里程碑 |
|---|---|---|---|
| `REQ-01` | 核心目标 1 | A 类 + B1 全覆盖：`pub(open) trait RecordReader` 在 `src/runtime` 定义并导出，8 个类型统一实现并通过泛型 `[R : RecordReader]` 与 `&RecordReader` 双库实证，固有方法零破坏兼容 | M-01 |
| `REQ-02` | 核心目标 1 | A 类 + B2：`Condition.violation_code`、`PolicyDecision` + `Controller::register_policy_condition`（保留 `register_condition`）、`RuntimeError::AdmissionDenied` 结构化字段与 `RuntimeError::ActionRejected`（含 `ActionWriteContext::reject`），双库双目标先红后绿 + 脱敏负控 + `MigrationManifest` 非默认编码 | M-01 |
| `REQ-03` | 核心目标 1 | A 类 + B2：`AdmissionLockMode::RelatedRecordLock` 接入 `Schema::compile`、Pass 5 索引推导、`MigrationManifest` 与无死锁拓扑序 `AdmissionSnapshotView` 锁定（含 FK TOCTOU 重验），SQLite + PG 双连接并发零死锁实证 | M-01 |
| `REQ-04` | 核心目标 2 | A 类 + B2：`BoolExp::FieldRef` 全仓闭合；`RecordStateTransferSpec` 支持 `from_states` 与 `host_match : BoolExp?`（接入编译校验与 Pass 2/3/5 活跃度/依赖分析及 `MigrationManifest`），双库双目标多源合流与宿主字段关系分流先红后绿 | M-02 |
| `REQ-05` | 核心目标 2 | A 类：`RecordStateMachineSpec` 新增 `initial_state_rules : Array[(BoolExp, String)]`，`create_fact`/`create_facts_batch` 原子插入直接物化初始 `state_property` 与 `version_property = 0`（支持 `NOT NULL` 列与同事务立即可见且 `compute_full` 幂等零冗余更新），双库双目标先红后绿 | M-02 |
| `REQ-06` | 核心目标 2 | A 类：`ExternalProcessSpec` 新增 `co_owned_properties`（配合 `Schema::compile` Theorem 1 与 `DerivedFieldGuard` 受保护交互版本/围栏守卫协同写放行，无守卫/Public/裸写严格拒绝）与 `settle_host_match : BoolExp?`（不满足返回 `SettleOutcome::HostConditionUnsatisfied` 幂等跳过），双库双目标正负控 | M-02 |
| `REQ-07` | 核心目标 3 | A 类：`PostCommitContext` 调用栈临时借用提供 `dispatch`/`dispatch_event_source`/`erase_subject`（零闭包捕获，扩充 `src/perceus_stress_test.mbt` 验证 Perceus 零环）；`Interaction.auto_erase_subject` 与 `ActionWriteContext::schedule_erase_subject` 同事务尾阶段原子 `erase_subject`（含回滚安全与提交后 Blob 回收） | M-03 |
| `REQ-08` | 核心目标 3 | A 类 + B2：`InteractionVisibility::Internal` 全仓闭合与 `InternalDispatchCredential`（外部 `dispatch` Fail-Closed `AdmissionDenied`，`_ScheduledTrigger_` 自动持凭证派发）；`_ScheduledTrigger_` 目标交互更新 `due_at` 或显式 defer 重排重置 `attempts = 0` 返回 `Rescheduled` 永不误入 `DeadLetter` | M-03 |
| `REQ-09` | 核心目标 3 | A 类：强类型 `ExternalProcessCommand` 与无损 `Int64` 编解码（含超 `2^53-1`）；`OutboxEngine` 多 Topic 单条 SQL `WHERE topic IN (...)`（SQL 语句数断言）；零环 `ManagedWorker`（多 Topic Outbox、ExternalProcess 自动结算、PG Advisory Lock / SQLite 互斥门控 `_ScheduledTrigger_` 排空、未注册 Topic 闭合自检） | M-03 |
| `REQ-10` | 核心目标 3 | A 类：`EventPersistence::TransactionalAudit` 原生事务级批次审计回调（提交前一次性提供认证上下文与各变更记录首帧 `old_record` + 终帧 `record` 聚合视图，`@secret` 脱敏，覆盖单次 `dispatch` 与 `run_in_business_transaction`，失败回滚不误触发） | M-03 |
| `REQ-11` | 核心目标 1、2、3 | B1 + B2 + B3 + 架构红线检查：`src/facade.mbt` 完整重导出、`moon info && moon fmt` 零 `.mbti` 分叉、`src/core` `wasm-gc` 通过、零 `NestedDispatch`、零 Perceus 环、术语卫生、既有测试零删减、`AXIOM_Q06_SNAPSHOT` 哈希零漂移、`bash scripts/ci.sh` 全绿 | M-04 |
| `REQ-12` | 核心目标 3 | A 类：合并最新 `origin/axiom-v2-1`（不用 rebase）、`bash scripts/ci.sh` 全绿、经 `gh pr create --base axiom-v2-1 --fill` + `gh pr merge --merge` 合入 `origin/axiom-v2-1`（禁触碰 `main`），并在 `origin/axiom-v2-1` 干净克隆上复验通过 | M-04 |

**完成定义**：核心目标 1、2、3 全部验收契约通过，风险 `R-01..R-06` 全部 `已退休`，里程碑 `M-01..M-04` 全部 `已完成`，`bash scripts/ci.sh` 在 `origin/axiom-v2-1` 干净克隆上退出 `0`。

## 3. 决定登记

- **D-01（统一只读 `pub(open) trait RecordReader` 与 8 类型无损实现）**
  - **结论**：在 `src/runtime/record_reader.mbt` 定义并导出 `pub(open) trait RecordReader`，包含 8 个固定签名方法（与各类型固有可选参数方法共存，无冲突）：
    - `async fn find_one(Self, String, @storage.MatchExp, query~ : @storage.AttributeQuery) -> @storage.Record? raise RuntimeError`
    - `async fn find_records(Self, String, match_exp~ : @storage.MatchExp, query~ : @storage.AttributeQuery) -> Array[@storage.Record] raise RuntimeError`
    - `async fn find_page(Self, String, match_exp~ : @storage.MatchExp, query~ : @storage.AttributeQuery, order_by~ : Array[@storage.OrderBy], page~ : @storage.PageRequest, include_total~ : Bool) -> @storage.PageResult raise RuntimeError`
    - `async fn find_relations(Self, String, source_id~ : String?, target_id~ : String?) -> Array[@storage.Record] raise RuntimeError`
    - `async fn count(Self, String, match_exp~ : @storage.MatchExp) -> Int64 raise RuntimeError`
    - `async fn aggregate(Self, String, @storage.AggregateRequest) -> Array[@storage.AggregateRow] raise RuntimeError`
    - `async fn get_global_value(Self, String) -> @driver.SqlValue? raise RuntimeError`
    - `fn now_ms(Self) -> Int64`
    并同时提供泛型便利包装函数（`read_one`、`read_records`、`read_page`、`read_relations`、`read_count`，带默认可选参数，均在 `src/facade.mbt` 重导出）。为 `BusinessTransactionScope` 补齐 `now_ms(self) -> Int64`，为根包 `ManagedRuntime` 补齐 `find_records`、`find_page`、`find_relations`、`aggregate`、`get_global_value`、`now_ms`，并令 8 个目标类型全部 `pub impl RecordReader`。
  - **理由**：`moonc v1.0.0-rc1` 不支持 Trait 方法默认参数（`exp_03` Probe A/B），但支持固有方法与同名 Trait 实现无警告共存（Probe E）；如此既满足 8 类型统一抽象又保持所有既有调用零破坏。
  - **证据**：`evidence/d0/exp_01_record_reader_signatures.txt`、`evidence/d0/exp_03_moonbit_syntax_probe.txt`。
  - **被否方案**：用 `RecordReader` Trait 方法替换各类型现有带默认参数的固有方法（会破坏全仓数百处省略默认参数的既有调用）。
  - **返工后果**：Trait 签名一旦确定会影响 8 个实现及下游 Q-03；已在立项期经 `moonc` Probe E 实测锁死。

- **D-02（结构化 `PolicyDecision`、`Condition.violation_code`、`AdmissionDenied` 与 `ActionRejected`）**
  - **结论**：
    1. `@core.Condition` 新增 `violation_code : String?`（`Condition::new(..., violation_code~ : String? = None)`）；`MigrationManifest` 仅在 `Some(c)` 时输出 `"violation_code"`（保持默认 `None` 零哈希漂移）。
    2. `src/runtime` 新增 `#derive(Eq, Debug) pub(all) enum PolicyDecision { Allow; Deny(code~ : String, status_hint~ : Int32?, reason~ : String, params~ : Map[String, Json]?) }`（含便捷构造 `PolicyDecision::deny`）及 `Controller::register_policy_condition(self, name : String, handler : async (ConditionCheckContext) -> PolicyDecision) -> Unit`，保留 `register_condition` 无损兼容（同名后注册覆盖前者，避免二义性）。
    3. `RuntimeError::AdmissionDenied` 升级为 `AdmissionDenied(interaction~ : String, condition~ : String, reason~ : String, code~ : String?, status_hint~ : Int32?, params~ : Map[String, Json]?)`，并提供带默认参数的构造辅助 `RuntimeError::admission_denied(interaction~, condition~, reason~, code~ = None, status_hint~ = None, params~ = None)`；声明式 `predicate` 或 `register_condition` 返回 `false` 时自动带入 `code=cond.violation_code`；`register_policy_condition` 返回 `Deny` 时透传 `(code, status_hint, reason, params)`（`code` 为空串时回退 `cond.violation_code`）。
    4. `RuntimeError` 新增 `ActionRejected(interaction~ : String, code~ : String, message~ : String, status_hint~ : Int32?, retryable~ : Bool, params~ : Map[String, Json]?)`，并提供 `RuntimeError::action_rejected(...)` 与 `ActionWriteContext::reject(self, code~, message~, status_hint~ = None, retryable~ = false, params~ = None) -> Unit raise RuntimeError`；在 `lift_runtime_error`、`evaluate_conditions` 与 `sanitize_runtime_error` 中完整保留全部结构化字段并对 `reason`/`message`/`params` 执行 `@secret`/`SecretPii` 脱敏，绝不降级为 `ActionFailed`。同步更新包内既有 3 处测试 `AdmissionDenied` 构造点，零删减断言。
  - **理由**：彻底消除下游靠字符串前缀切割还原领域错误码的需求，同时全面接入既有 `@secret` 脱敏管道与事务回滚/`SAVEPOINT` 语义。
  - **证据**：`evidence/d0/exp_03_moonbit_syntax_probe.txt`、`evidence/d0/exp_04_unit_cost.txt`、`src/runtime/controller.mbt:1993-2138`。
  - **被否方案**：将结构化信息编码为 JSON 字符串塞进现有 `reason : String`（违背类型安全与 Q-02 明确要求的 `AdmissionDenied` 结构化字段契约）。
  - **返工后果**：涉及 `RuntimeError` 枚举变体变更，集中于 `M-01-S1` 一次性闭合。

- **D-03（外键关联拓扑准入锁 `AdmissionLockMode::RelatedRecordLock`）**
  - **结论**：
    1. `@core.AdmissionLockMode` 新增变体：
       `RelatedRecordLock(child_record_name~ : String, child_id_path~ : String, foreign_key_field~ : String, parent_record_name~ : String, child_attribute_query~ : Array[String], parent_attribute_query~ : Array[String])` 及便捷构造器 `AdmissionLockMode::related_record_lock(...)`。
    2. `Schema::compile` 校验 `child_record_name`、`parent_record_name` 均为已声明实体/视图、`child_id_path` 为合法点路径、`foreign_key_field` 为 `child_record_name` 已知属性或内联关系外键列；Pass 5 为物理外键列合成二级索引候选；`MigrationManifest` 序列化 `tag: "RelatedRecordLock"`。
    3. 运行时 `acquire_admission_snapshot` 执行无死锁两步收敛：① 先对 `child_record_name` 按 `child_id_path` 做轻量无锁预读获取 `foreign_key_field` 对应的 `parent_id`（若子记录不存在或外键为 `Null`，仅按需锁存在的记录）；② 将所有待锁 `(entity_name, record_id)` 按 `ERStorage::entity_creation_order()` 拓扑序号 + `record_id` 字典序升序统一排序后执行 `FOR UPDATE` 加锁（确保与 `lock_records` 全局锁序一致，杜绝 AB-BA 死锁）；③ 加锁后校验已锁 `child` 记录的 `foreign_key_field` 是否仍等于已锁 `parent_id`，若并发期间外键发生漂移则抛出 `RuntimeError::RetryableWriteConflict` 触发外层事务重试重新收敛；④ 将投影后的父记录与子记录均写入 `AdmissionSnapshotView` 后 `seal()`。
  - **理由**：若先锁子记录再锁父记录，将与先锁父再锁子的并发事务在 PostgreSQL 上形成 AB-BA 死锁；“轻量预读外键 -> 拓扑全序 `FOR UPDATE` -> 加锁后外键 TOCTOU 重验”在保持零死锁的同时保证快照强一致。
  - **证据**：`src/runtime/row_locking.mbt:48-168`、`src/runtime/admission_snapshot.mbt:399-504`。
  - **被否方案**：先 `FOR UPDATE` 锁子行再锁父行（在 PG 上与先锁父行再锁子行的事务并发时必然发生 `40P01` AB-BA 死锁）。
  - **返工后果**：锁序测试需在真实 PostgreSQL 双连接下用确定性握手验证并发零死锁，归属 `M-01-S2`。

- **D-04（`BoolExp::FieldRef` 与 Mealy `RecordStateTransferSpec` 多源状态 + `host_match`）**
  - **结论**：
    1. `@core.BoolExp` 新增 `FieldRef(lhs~ : String, op~ : ScalarCompareOp, rhs~ : String)` 及构造器 `BoolExp::field_ref(lhs, op, rhs)`，闭合全仓 7 子包 `BoolExp` 匹配（`bool_exp_to_match_exp` 直接映射到已有的 `@storage.MatchExp::FieldRef`；`referenced_keys` 返回 `[lhs, rhs]`；`MigrationManifest` 编码 `tag: "FieldRef"`，零影响既有 Schema 哈希），支持在 `host_match`/`initial_state_rules`/`settle_host_match` 中直接表达“宿主计数器与上限列比较”（如 `retry_count < max_retries`）。
    2. `@core.RecordStateTransferSpec` 新增 `from_states : Array[String]`（默认 `[]`，辅以 `source_states()` 方法：非空时取去重 `from_states`，为空时回退 `[current]`；新增 `RecordStateTransferSpec::from_many(...)` 便捷构造）与 `host_match : BoolExp?`（默认 `None`）。
    3. 编译期校验 `source_states()` 非空且全部属于 `rsm.states`，校验 `host_match` 中所有引用列均属于 `host` 实体且不含 `HierarchyMatch`；Pass 2/3/5 将 `host_match.referenced_keys()` 纳入宿主依赖/活跃 `old_record` 列与索引分析；`MigrationManifest` 对 `from_states == []` 与 `host_match == None` 省略序列化（零哈希漂移）。
    4. 运行时 `RecordStateMachineHandle` 在读取/锁定 `host_rec` 后，以 `tr.source_states().contains(current_state)` 与 `eval_host_bool_exp(host_match, host_rec)` 合取筛选可执行转移，支持同一交互事件按宿主当前字段值或列间关系确定性分流到不同 `next` 状态（多条同时命中且 `next` 不同时仍按既有歧义规则报 `ComputationFailed`）。
  - **理由**：完整闭合 Mealy 状态机 $\delta(S_t, E, \text{host})$ 代数，同时复用 `@storage.MatchExp::FieldRef` 既有三值逻辑，避免重新发明第二套表达式求值语义。
  - **证据**：`src/core/bool_exp.mbt`、`src/storage/types.mbt:324,466`、`src/computations/record_state_machine.mbt:910-960`。
  - **被否方案**：`host_match` 仅支持列与字面量比较而不支持列与列比较（无法原生表达宿主 `attempts < max_attempts` 这类计数器与动态上限分流场景）。
  - **返工后果**：新增 `BoolExp::FieldRef` 影响 ~16 处模式匹配，由 `moon check --deny-warn` 三目标一次性编译期闭合。

- **D-05（`RecordStateMachineSpec` 动态初态 `initial_state_rules` 与插入即原子物化）**
  - **结论**：
    1. `@core.RecordStateMachineSpec` 新增 `initial_state_rules : Array[(BoolExp, String)]`（默认 `[]`）；编译期校验每条规则的 `BoolExp` 引用列属于 `host` 且不含 `HierarchyMatch`、目标态属于 `rsm.states`；`MigrationManifest` 仅在非空时序列化（零哈希漂移）。
    2. 在 `src/runtime` 提供统一辅助 `materialize_rsm_initial_fields(storage, entity_name, user_data)`，在 `DerivedFieldGuard::check_write` 之后、`storage.create_in_tx` / `storage.create_batch_in_tx` 之前调用（覆盖 `Controller`、`ActionWriteContext`、`BusinessTransactionScope` 全部 `create_fact` / `create_facts_batch` 入口）：
       - 克隆 `user_data` 并补齐实体声明的字面量 `default_value` 作为求值视图；
       - 对绑定到 `entity_name` 的每个 `RecordStateMachineSpec`，按声明顺序求值 `initial_state_rules`，命中首条规则取其目标态，否则回退 `rsm.initial_state`；
       - 当目标状态节点未配置自定义 `compute_value_name` 时，直接将 `state_property = SqlValue::Text(resolved_state)` 写入待插入行；若配置了 `version_property = Some(vp)` 且缺失/`Null`，直接将 `vp = SqlValue::Int(0L)` 写入待插入行（永不写入只读 `fence_property`）；
       - 由此单条 SQL `INSERT` 即原子落盘初始状态与初始版本号 `0`，允许数据库层将 `state_property` 与 `version_property` 声明为 `nullable=false`（`NOT NULL`），且同事务内后续 `find_one`/`find_records` 立即可见真实初态。
    3. 同步升级 `RecordStateMachineHandle::compute_full`（`src/computations/record_state_machine.mbt`）：同样支持 `initial_state_rules`（用于带自定义 `compute_value_name` 或迁移重建回填路径）；若宿主行 `state_property` 已为合法非空状态且 `version_property`（若声明）已非空，则 `compute_full` 返回 `ComputationOutput::Skip`，避免重复发射多余 `Update` 事件。
  - **理由**：彻底消除旧版“先插 `NULL` 再等调度器回写初态”导致的 `NOT NULL` 冲突与同事务不可见窗口，同时保留自定义 `compute_value_name` 与迁移重建完全兼容。
  - **证据**：`src/runtime/controller.mbt:303-347`、`src/runtime/scheduler.mbt:1980-2035`、`src/computations/record_state_machine.mbt`。
  - **被否方案**：继续依赖 `Scheduler` Phase A 二次 `UPDATE` 初始化（无法通过数据库 `NOT NULL` 约束，且 Action 内 `create_fact` 后紧接读取会看到 `NULL`）。
  - **返工后果**：需确认所有既有 RSM 测试（含 `v2_record_state_machine_contract_test` / 模糊测试）在插入即物化后事件语义与断言完全兼容（列入风险 `R-02` 在 `M-02-S1` 实测验证）。

- **D-06（`ExternalProcessSpec` 受控协同写 `co_owned_properties` 与 `settle_host_match`）**
  - **结论**：
    1. `@core.ExternalProcessSpec` 新增 `co_owned_properties : Array[String]`（默认 `[]`）与 `settle_host_match : BoolExp?`（默认 `None`）；`MigrationManifest` 仅在非默认时序列化（零哈希漂移）。
    2. 编译期校验（`src/core/compile.mbt`）：`co_owned_properties` 每项必须存在于 `host_entity`、不得为 `attempt_fence_property`（围栏属性保持绝对独占）、不得为纯 `DataBased` 派生列；`settle_host_match` 通过 `validate_record_match_exp` 校验且引用列纳入 Pass 3 活跃分析。
    3. 运行时 `DerivedFieldGuard`（`src/runtime/protocol.mbt`）记录每个 `(entity, co_owned_prop)` 所需的乐观守卫列集合（`ep.attempt_fence_property` + 同宿主 RSM 的 `version_property` 若存在）：
       - 外部裸写（`Controller::create_fact`/`update_fact`）、`Public` 交互、以及 `Protected`/`Internal` 交互中未在 `match_exp` 约束任一必需守卫列的 `update_fact`，一律继续抛出 `RuntimeError::DerivedFieldWriteForbidden`；
       - 仅当 `ActionWriteContext` 隶属 `Protected` 或 `Internal` 交互，且为 `create_fact`（新建初始值）或 `update_fact` 的 `match_exp` 显式约束至少一个必需守卫列（`attempt_fence_property` 或宿主 `version_property`）时，放行写入 `co_owned_properties`。
    4. 运行时 `settle_external_process_impl`（`src/async_computations/external_process.mbt`）：在锁定 `host_rec` 并通过 `attempt_fence` 与 `AlreadySettled` 校验后，若 `proc.settle_host_match` 为 `Some(expr)` 且在锁定 `host_rec` 上求值为 `false`，执行零写库并幂等返回新枚举变体 `SettleOutcome::HostConditionUnsatisfied(process_name~, host_entity~, record_id~, attempt_fence~)`（不覆盖管理员/用户已推进的新状态）。
  - **理由**：在严守单向数据流与乐观锁围栏的前提下解锁受保护人工干预与外部异步过程的协同字段更新。
  - **证据**：`src/core/schema.mbt:336-354`、`src/runtime/protocol.mbt:1599-1720`、`src/async_computations/external_process.mbt:1267-1415`。
  - **被否方案**：将 `co_owned_properties` 直接从 `DerivedFieldGuard` 彻底移除（会导致无守卫 `Public` 交互或裸写随意覆盖外部过程字段，违背受控协同写契约）。
  - **返工后果**：需确保 `SettleOutcome` 新增变体在全仓（含 `ManagedWorker`）穷尽匹配。

- **D-07（Perceus 零环 `PostCommitContext` 临时借用与同事务尾阶段自动 `erase_subject`）**
  - **结论**：
    1. **零环 `PostCommitContext`**：在 `PostCommitContext` 新增私有字段 `priv controller : Controller`，仅在 `Controller::run_post_commit_handlers` 调用栈帧内构造并传入回调、返回即销毁，回调闭包本身零捕获 `Controller`/`ManagedRuntime`（引用计数调用前 `+1`、返回 `-1`，静态与动态均可证零环）。暴露 `PostCommitContext::dispatch`、`dispatch_event_source`、`erase_subject`（含递归深度保护，上限 16 层防止意外自循环）。同步在 `src/perceus_stress_test.mbt` 增补高频 `PostCommitContext` 派发与擦除压测验证无泄漏。
    2. **同事务尾阶段自动 `erase_subject`（含幂等/事件边界、`before_commit` 单次合并与 `BusinessTransactionScope` Blob 生命周期）**：
       - 声明式：`@core.Interaction` 新增可选 `auto_erase_subject : AutoEraseSubjectSpec?`（含 `subject_kind : String`、`subject_id_path : String`、`mode : AutoEraseMode`，默认 `None`，`MigrationManifest` 省略默认 `None` 零哈希漂移）；
       - 命令式：`ActionWriteContext` 新增 `schedule_erase_subject(self, subject_kind : String, subject_id : String, mode : PiiErasureMode) -> Unit`（纯值数组暂存，零环）；
       - 抽取共享内核 `Controller::erase_subject_in_tx(self, tx, sched, now_ms, subject_kind, subject_id, mode, skip_event_id~ : String? = None, skip_idempotency_key~ : (String, String)? = None, run_before_commit~ : Bool = true)` -> 返回 `(SubjectErasureReport, Array[@storage.RecordMutationEvent], Array[@storage.ExternalBlobDescriptor])`：
         - 独立调用 `Controller::erase_subject` 传入 `skip_event_id=None`、`skip_idempotency_key=None`、`run_before_commit=true`（100% 保持原行为）；
         - 嵌入 `execute_dispatch_attempt_in_tx` 尾阶段（在动作写入、调度传播与 Phase 1 钩子之后，`capture_result_ids`、`after_dispatch`、批次审计、`finish_dispatch_idempotency_in_tx` 与统一 `before_commit` 之前）执行挂起擦除时，传入 `skip_event_id=Some(ev_id)`（排除本在途交互刚写入的 `_InteractionEvent_` 行，保全 `capture_result_ids`、批次审计与返回 `event_id` 完整性）、`skip_idempotency_key=current_idem_pair`（排除本在途交互的 `(scope_namespace, key_hash)` `_DispatchIdempotency_` 行，确保 `controller.mbt:2882` `finish_dispatch_idempotency_in_tx` 必然成功落盘且后续重放返回 `Replayed`）以及 `run_before_commit=false`（将擦除与级联 `fact_events` 合并入本交互的 `events`，由 `controller.mbt:2910` 单次 `before_commit(tx, events)` 统一触发，杜绝重复触发或事件漏合并）；擦除内 `PiiErasureHook::on_erase_subject_with_context` 仍在同事务执行，报错则原子回滚整笔动作与擦除。
       - **严格提交后 `ExternalBlobStore::delete` 生命周期（覆盖独立 `dispatch` 与 `BusinessTransactionScope`）**：
         - `execute_dispatch_attempt_in_tx` 返回本步采集的 `attempt_blobs_to_delete : Array[@storage.ExternalBlobDescriptor]`；
         - 独立 `Controller::dispatch` 仅在 `run_in_retryable_framework_transaction` 成功 `COMMIT` 后回收 `committed_blobs_to_delete`（重试或回滚一律丢弃）；
         - `BusinessTransactionScope` 维护 `pending_blobs_to_delete : Array[@storage.ExternalBlobDescriptor]`：`BusinessTransactionScope::dispatch` 仅在 `release_savepoint(sp_name)` 成功后才追加 `attempt_blobs_to_delete`（`SAVEPOINT` 回滚或 `Continue` 软失败直接丢弃）；`BusinessTransactionScope::with_savepoint` 进入前记录水位并在 `ROLLBACK TO SAVEPOINT` 时精确截断；`Controller::run_in_business_transaction` 仅在外层事务成功 `COMMIT` 且 `!bt.aborted` 后统一调用 `blob_store.delete` 回收（外层回滚零误删 Blob）。
  - **理由**：兼顾提交后无环联动与账号注销/PII 擦除单事务原子性，同时彻底解决嵌入 `dispatch` 时的幂等行自删冲突、`_InteractionEvent_` 自删冲突、`before_commit` 重复触发以及 `BusinessTransactionScope` `SAVEPOINT`/外层回滚期间的外部 Blob 安全回收边界。
  - **证据**：`src/runtime/post_commit.mbt:211,537-590`、`src/runtime/compliance.mbt:1895-2005`、`src/runtime/controller.mbt:2790-2919`、`src/runtime/business_transaction.mbt:355-430`。
  - **被否方案**：在注册 `post_commit` 回调闭包时捕获 `Controller`（会在 Perceus 原生引用计数下构造 `Controller -> post_commit_handlers -> closure -> Controller` 永久内存泄漏环）。
  - **返工后果**：需在 `perceus_stress_test.mbt` 中实跑原生多窗口压测验证 RSS 稳定（列入风险 `R-04`）。

- **D-08（`InteractionVisibility::Internal` Fail-Closed 与 `_ScheduledTrigger_` 显式延期重排）**
  - **结论**：
    1. `@core.InteractionVisibility` 新增 `Internal` 及构造器 `Interaction::internal(...)`；编译期 Theorem 3 对 `Internal` 交互不强制要求外部业务 `conditions`（但允许可选附加）；`MigrationManifest` 编码 `"Internal"`。
    2. `src/runtime` 新增不透明内部凭证类型 `InternalDispatchCredential`（构造器 `InternalDispatchCredential::system(caller : String)`）并在 `DispatchOptions` 新增 `internal_credential : InternalDispatchCredential?`（默认 `None`）及便捷方法 `Controller::dispatch_internal(...)` / `DispatchOptions::with_internal_credential(...)`。普通外部 `dispatch`（凭证为 `None`）调用 `Internal` 交互一律 Fail-Closed 抛出 `RuntimeError::AdmissionDenied(..., code=Some("INTERNAL_INTERACTION_FORBIDDEN"), status_hint=Some(403), ...)`；`ScheduledTriggerEngine` 派发 `target_interaction` 时自动携带 `InternalDispatchCredential::system("scheduled_trigger:" + spec.name)`。
    3. **`_ScheduledTrigger_` 显式延期重排（双路径协议、跨包载体与短路契约）**：
       - **跨包延期信号载体（`src/runtime` -> `src/async_computations`，零破坏 `DispatchResult`）**：在 `src/runtime` 导出常量 `scheduled_trigger_defer_due_at_key = "__axiom_scheduled_trigger_defer_due_at_ms"`、辅助函数 `extract_deferred_trigger_due_at_ms(res : DispatchResult) -> Int64?` 与方法 `ActionWriteContext::defer_scheduled_trigger(self, next_due_at_ms : Int64) -> Unit`（要求 `next_due_at_ms > 0L`，将精确十进制 `Int64` 字符串写入 `DispatchResult.after_dispatch_context[scheduled_trigger_defer_due_at_key]`）。
       - **立即短路契约（`ScheduledTriggerEngine::execute_spec_trigger_with_dispatch`）**：在 Step 2 `target_interaction` 成功返回后、**在调用 `save_trigger_dispatch_progress`（line 3115）、派发 `target_event_source`（line 3125）与执行 Step 3 `on_due_patches`（line 3157）之前**，按以下两条明确路径检测显式延期重排；一旦命中，**立即短路跳过 `target_event_source` 与 `on_due_patches`**，返回 `Some(DrainTriggerOutcome::Rescheduled(trigger_id~, trigger_key~, trigger_kind~, spec_name~, host_entity~, record_id~, next_due_at_ms~))`：
         - **路径 A（显式信号 `extract_deferred_trigger_due_at_ms(res) == Some(next_due_ms)`）**：在单笔可重试事务内检查 `_ScheduledTrigger_` 行——若 `target_interaction` 未改写 `host.due_at_property`，当前 Worker 仍持有有效租约（`verify_trigger_lease_in_tx == true`），原子更新为 `status='pending'`, `due_at_ms=next_due_ms`, `attempts=0`, `lease_owner=NULL`, `lease_expires_at_ms=NULL`, `last_error=NULL`, `dispatch_progress_json=NULL`；若 `target_interaction` 同时改写了 `host.due_at_property` 致 `before_commit` 已先 upsert 为 `pending`，则更新 `due_at_ms=next_due_ms`（保留 `status='pending', attempts=0, lease_owner=NULL, dispatch_progress_json=NULL`）。**宿主 `due_at_property` 未改写时的下次唤醒契约**：下次到期时刻 `t_next >= next_due_ms` 时，宿主原 `due_at_property <= original_due <= effective_now < next_due_ms <= t_next`，故 `scheduled_trigger.mbt:3016-3036` 判定 `cur_due <= t_next` 自然成立并正常放行（仅当宿主行被删除、`due_at_property` 被清空、`fence` 变更、`match_exp` 失效或 `due_at_property` 被外部移至 `> t_next` 时才按过时跳过）。
         - **路径 B（`target_interaction` 直接更新宿主 `due_at_property` 至未来 `new_due > effective_now`）**：由于 `scheduled_trigger.mbt:1148-1166` 中 `before_commit` 已在 `target_interaction` 事务内通过 `upsert_scheduled_trigger_in_tx` 将 `_ScheduledTrigger_` 行原子更新为 `status='pending'`, `due_at_ms=new_due`, `generation_fence=cur_fence`, `attempts=0`, `lease_owner=NULL`, `dispatch_progress_json=NULL`，因此立即检查 `res.mutations` 是否包含对 `(spec.host_entity, entry.record_id)` 的 `due_at_property` 改写为 `new_due > effective_now` 并确认 DB 中触发器行已为 `status == Pending && attempts == 0 && due_at_ms == new_due`；成立即短路跳过 `save_trigger_dispatch_progress` / `target_event_source` / `on_due_patches`，直接返回 `DrainTriggerOutcome::Rescheduled(..., next_due_at_ms=new_due)`（纯 `on_due_patches` 周期任务走 `execute_spec_trigger_atomic`，继续保持既有 `Fired` 语义零回归）。
  - **理由**：框架原生区分系统内部交互与外部交互，与 `scheduled_trigger.mbt:1148-1166` 既有 `before_commit` upsert 机制完全对齐，同时把“正常业务延期（短路到期动作且重置 `attempts = 0`）”与“异常重试失败（累加 `attempts` 直至 `DeadLetter`）”彻底解耦。
  - **证据**：`src/core/annotations.mbt:4-7`、`src/core/compile.mbt:3175`、`src/async_computations/scheduled_trigger.mbt:367-507,1130-1166,3016-3036,3106-3225`、`src/async_computations/scheduled_trigger_test.mbt:2379-2399`。
  - **被否方案**：靠目标交互抛特殊错误消息触发重试退避（会不断累加 `attempts` 并在达到 `max_retries` 后错误打入 `DeadLetter`）。
  - **返工后果**：需确保 `ScheduledTriggerEngine::before_commit` 在 `target_interaction` 更新 `due_at_property` 时与 `execute_spec_trigger_with_dispatch` 最终化事务协调无冲突（列入风险 `R-05`）。

- **D-09（强类型 `ExternalProcessCommand`、多 Topic 单 SQL `OutboxEngine` 与零环 `ManagedWorker`）**
  - **结论**：
    1. **强类型 `ExternalProcessCommand`**：在 `src/async_computations/external_process.mbt` 定义并导出 `#derive(Eq, Debug) pub(all) struct ExternalProcessCommand { process_name : String, host_entity : String, record_id : String, attempt_fence : Int64, input : Json }`，提供 `ExternalProcessCommand::from_json(Json)`、`ExternalProcessCommand::from_outbox_entry(OutboxEntry)`、`ExternalProcessCommand::to_json(self, stringify_fence~ : Bool = false)` 与 `parse_external_process_command`。发送侧在 `build_external_process_command_payload_json` 中对安全整数范围内（`|n| <= 9007199254740991L`）继续写 `Json::number` 保持既有测试兼容，超出时写精确十进制 `Json::string` 并同时写入 `"attempt_fence_str"`；解析侧优先从 `"attempt_fence_str"` 或 `Json::String` / `Json::Number(repr~)` 无损解析精确 `Int64`，非法或缺失字段抛出 `AsyncError::InvalidConfiguration`。
    2. **多 Topic 单 SQL `OutboxEngine`**：为 `OutboxEngine::claim_outbox_batch`、`claim_outbox_batch_in_tx`、`reclaim_expired_leases` 新增可选 `topics~ : Array[String]? = None`（与既有 `topic~ : String? = None` 互斥，同时传入报错；空数组直接返回空/`0L`）；非空时编译为**单条参数化 SQL** `AND "topic" IN ($p1, ..., $pk)`（同时覆盖 PG `FOR UPDATE SKIP LOCKED` CTE 与 SQLite）。
    3. **零环 `ManagedWorker`**：在 `src/async_computations/managed_worker.mbt` 实现并在 `src/facade.mbt` 重导出 `ManagedWorker`（及 `ManagedWorkerConfig`、`ManagedWorkerTickReport`、`ManagedRuntime::new_worker`）：
       - 严格单向引用 `Controller`、`OutboxEngine`、`ScheduledTriggerEngine`、`ExternalProcessEngine`，零反向引用；
       - 支持注册普通 Outbox Topic 处理器（`register_outbox_handler`）、ExternalProcess 处理器（`register_external_process_handler`，自动解析 `ExternalProcessCommand` 并结算 `settle_external_process` 后 `ack_outbox`，失败自动 `fail_outbox`）及显式忽略列表（`ignore_topic`）；
       - 提供未注册 Topic 闭合自检 `verify_topic_closure()`（核对 Schema 全部 `OutboxSpec.topic` 与 `ExternalProcessSpec.outbox_topic`）；
       - `poll_outbox_once` 以单条 `WHERE topic IN (...)` 批量回收与认领全部已注册 Topic；
       - `poll_triggers_once` 在 PostgreSQL 上通过 `driver.try_acquire_advisory_lock(lock_key)` 互斥排空（持锁失败直接跳过并报告 `triggers_skipped_due_to_lock=true`，执行完毕无条件释放锁），在 SQLite 上通过进程内按命名空间键控的互斥门控防并发重入。
  - **理由**：消除下游手工拼装 Topic 轮询循环、脆弱 JSON 拆包与多副本定时器惊群，同时保持零 Perceus 环。
  - **证据**：`src/driver/traits.mbt:17-35`、`src/async_computations/external_process.mbt:666-692`、`src/async_computations/outbox.mbt:2494-2580`。
  - **被否方案**：对每个 Topic 串行循环调用单 Topic `claim_outbox_batch`（产生 $O(K)$ 条 SQL，违背 Q-02 单条 SQL `WHERE topic IN (...)` 验收约束）。
  - **返工后果**：PostgreSQL Advisory Lock 互斥需在真实 PG 双连接池并发下验证唯一排空与异常释放（列入风险 `R-06`）。

- **D-10（`EventPersistence::TransactionalAudit` 原生事务级批次审计回调）**
  - **结论**：
    1. 在 `src/runtime/audit.mbt` 定义并导出 `AuditRecordDelta`（`record_name`、`record_id`、`is_relation`、`kind`、`old_record`、`record`、`changed_keys`）与 `TransactionalAuditContext`（实现 `RecordReader`，提供 `interaction_name`、`event_id`、`user_id`、`interaction_ctx`、`occurred_at_ms`、`isolation`、`deltas`，并允许 `create_fact` / `create_facts_batch` 在同事务写入独立审计表而不递归触发审计或嵌套 `dispatch`）。
    2. 在 `Controller` 新增 `register_transactional_audit_callback(self, handler : async (TransactionalAuditContext) -> Unit, name~ : String = "__transactionalAudit") -> Unit`。
    3. 聚合规则：过滤 `_InteractionEvent_`/`_DispatchIdempotency_` 内部行后，按 `(record_name, record_id)` 首次出现顺序合并本事务内多帧变更（`Create+Update -> Create(None, final)`、`Create+Delete -> 净消除`、`Update+Update -> Update(first_old, final, union_keys)`、`Update+Delete -> Delete(first_old, None)`），并全部经 `@secret`/`SecretPii` 脱敏。
    4. 触发与快照保证：注册审计回调后，凡带 `EventPersistence::TransactionalAudit(..)` 的交互（单次 `dispatch` 或包含至少一个 `TransactionalAudit` 交互的 `run_in_business_transaction`）在 `Update` 时自动启用 `FullSnapshot` 以确保首帧 `old_record` 完整，并在事务 `COMMIT` 前一次性调用已注册的批次审计回调（回调报错则整体回滚事务）；非 `TransactionalAudit` 交互（`Auto`/`TelemetryStream`/`Ephemeral`）不触发。
  - **理由**：彻底取代下游订阅全库实体的 `EventTrack` `Transform` 与按 `tx_id` 索引的可变闭包 `Map`，且零引用计数环。
  - **证据**：`src/runtime/controller.mbt:2788-2860`、`src/runtime/business_transaction.mbt`。
  - **被否方案**：仅提供提交后审计回调（无法与业务写入同事务原子落库审计表，违反“在事务提交前一次性向回调提供”契约）。
  - **返工后果**：需确保 `run_in_business_transaction` 中已回滚的 `SAVEPOINT` 变更不混入最终批次聚合视图。

## 4. 风险清单

| 编号 | 不确定的量 | 依赖它的决定 | 消除方式与预设分支 | 状态 |
|---|---|---|---|---|
| `R-01` | MoonBit 1.0 是否允许 `pub(open) trait RecordReader` 与带可选默认参数的同名固有方法共存 | `D-01` | 立项期 `moonc` Probe E 实测零警告通过（`evidence/d0/exp_03_moonbit_syntax_probe.txt`） | 已退休 |
| `R-02` | `suberror RuntimeError::AdmissionDenied` 扩展可选诊断字段是否触发大量既有测试编译破损 | `D-02` | 立项期全仓审计证实仅 3 处测试构造点需适配、全部外部模式匹配已用 `..`（`evidence/d0/exp_04_unit_cost.txt`） | 已退休 |
| `R-03` | `RecordStateMachine` 插入即原子物化初始 `state_property` 与 `version_property = 0` 后，是否与既有 RSM 单测/模糊测试及迁移重建产生重复 `Update` 事件或预期差异 | `D-05` | 已在 `M-02-S1`（检查点 `1d8b71c`）实现真实 DB `NOT NULL` DDL、插入即原子物化、`compute_full` 幂等跳过与 `column_promotion.mbt` 同类对齐，干净克隆全量 `bash scripts/ci.sh`（`wasm-gc 53/53`、`native 550/550`、`js 549/549`，含全部 RSM 合约/模糊测试及 `migration_v2_modular_generative_fuzz` PG/SQLite fresh-twin 对齐）零回归通过（`evidence/cycle-4/verifier_c4_report.txt`） | 已退休 |
| `R-04` | `PostCommitContext` 临时借用 `Controller` 与 `ManagedWorker` 组装在原生 Perceus 高频创建-派发-擦除-销毁循环下是否出现任何隐性引用计数环或 RSS 漂移 | `D-07`, `D-09` | 阶段 1（`PostCommitContext` 借用 + `auto_erase_subject`）已在 Cycle 7（`1b78140`）原生 Perceus 200 vs 600 轮实测通过（max RSS `11.83 MB -> 11.93 MB`，`+96 KiB`）；阶段 2（`ManagedWorker` + `TransactionalAudit` 全周期压测）已在 Cycle 8（`881169a`）干净克隆原生 Perceus 200 vs 600 轮实测通过（max RSS `18,481,152 B -> 18,120,704 B` [`-352 KiB`]，peak footprint `10,076,688 B -> 9,716,240 B` [`-352 KiB`]，静态引用链严格单向零环，`evidence/cycle-8/verifier_c8_report.txt`） | 已退休 |
| `R-05` | `_ScheduledTrigger_` 显式延期双路径（路径 A 显式 `defer_scheduled_trigger` 信号 vs 路径 B `target_interaction` 改写 `due_at_property` 触发 `before_commit` upsert）在同时配置 `target_event_source` 或 `on_due_patches` 时是否正确短路到期动作、保持 `attempts = 0` 且在下次到期正常唤醒 | `D-08` | 已在 `M-03-S1`（检查点 `1b78140`）实现 `execute_spec_trigger_with_dispatch` Step 2 路径 A/B 短路检测，经 SQLite + PG 双库双目标（含连续 `max_retries + 5` 次延期、先失败再延期重置 `attempts=0`/`last_error=None`、独立对抗探针 P3a–P3c 及负向变异 M5/M6 精准击杀）与既有周期任务零回归实证（`evidence/cycle-7/verifier_c7_report.txt`） | 已退休 |
| `R-06` | `MigrationManifest` 新增全部可选非默认字段（`violation_code`、`from_states`、`host_match`、`initial_state_rules`、`co_owned_properties`、`settle_host_match`、`auto_erase_subject`）是否导致 `AXIOM_Q06_SNAPSHOT` 哈希漂移，以及 `ManagedWorker` PG Advisory Lock 双连接互斥是否稳定无锁泄漏 | `D-02`, `D-04`, `D-05`, `D-06`, `D-07`, `D-09` | 已在 Cycle 8（`881169a`）干净克隆全量 `bash scripts/ci.sh` 验证 `AXIOM_Q06_SNAPSHOT` 三项哈希（`v1=3341b4f1...`、`v2=3979ad27...`、`diff=b7123ddb...`）与基线逐字符一致，并在真实 PG（`127.0.0.1:55439`）双独立连接池确定性握手下验证并发 `poll_triggers_once` 严格互斥（`triggers_skipped_due_to_lock=true`、`active_advisory_lock_count` `1` vs `0`）与异常路径 `errdefer` 无条件释放锁（`evidence/cycle-8/verifier_c8_report.txt`） | 已退休 |

## 5. 验收契约

### 契约 C-01（核心目标 1：统一 `RecordReader`、结构化 `PolicyDecision` 与无死锁 `RelatedRecordLock`）

- **性质类别**：A 类（具体行为、脱敏与双连接并发无死锁）+ B1 类（8 类型 `RecordReader` 全覆盖）+ B2 类（`AdmissionLockMode::RelatedRecordLock` 与 `AdmissionDenied` 全仓闭合）。
- **人口权威来源**：
  - B1 人口：`Controller`、`ManagedRuntime`、`ConditionCheckContext`、`ActionWriteContext`、`AfterDispatchContext`、`BusinessTransactionScope`、`SideEffectContext`、`PostCommitContext` 共 8 个类型（`evidence/d0/exp_01_record_reader_signatures.txt`）。
  - B2 人口：`src/**/*.mbt` 中全部 `AdmissionLockMode` 与 `RuntimeError::AdmissionDenied` 匹配与使用点（`evidence/d0/exp_02_b2_ast_population.txt`、`evidence/d0/exp_04_unit_cost.txt`）。
- **信任基**：MoonBit 1.0 编译器（`--deny-warn` 三目标）、SQLite、PostgreSQL 18（`127.0.0.1:55439`）、`bash scripts/ci.sh`。
- **未知即失败**：8 类型中任一缺失 `RecordReader` 实现或方法语义偏差、任一结构化拒绝字段丢失或未脱敏、PG 并发反向锁序死锁或外键 TOCTOU 未收敛，均判失败。
- **残余容忍**：`0`（抄自 Task 价值判断）。
- **资格化方式**：
  - B1 用 `src/runtime/pkg.generated.mbti` + `src/pkg.generated.mbti` 核对 8 处 `pub impl RecordReader` 并在根包测试通过同一泛型辅助函数与 `&RecordReader` 依次驱动 8 个类型；
  - A 类对 `PolicyDecision`、`Condition.violation_code`、`ActionRejected`、`@secret` 脱敏、`RelatedRecordLock` 并发反向加锁与外键漂移 TOCTOU 重试各做先红后绿 + 独立负向变异控制。
- **验收命令与预期**：
  - `moon check --deny-warn --target wasm-gc ./src/core && moon test --target wasm-gc ./src/core` -> 退出 `0`；
  - `moon test --target native ./src/core ./src/runtime ./src/migration .` 与对应 `--target js` -> 退出 `0`；
  - `M-01` 待审时完整 `bash scripts/ci.sh` -> 退出 `0`。
- **立项真实切片运行**：
  - `evidence/d0/exp_01_record_reader_signatures.txt` 与 `exp_03_moonbit_syntax_probe.txt` 确认 8 类型现状与 MoonBit 1.0 Trait 共存机制（未知 `0`）；基线 `src/core` `77ms`（`wasm-gc`）/ `50ms`（`native`），完整 `bash scripts/ci.sh` `141s`（`531/531` native、`530/530` js、`48/48` wasm-gc）。

### 契约 C-02（核心目标 2：Mealy `RecordStateMachine` 代数闭合与 `ExternalProcess` 受控协同写）

- **性质类别**：A 类（Mealy 状态转移、动态初态原子物化、协同写守卫与结算宿主条件）+ B2 类（`BoolExp::FieldRef` 全仓闭合与 `MigrationManifest` 非默认编码零哈希漂移）。
- **人口权威来源**：
  - B2 人口：`src/**/*.mbt` 中全部 `@core.BoolExp`、`RecordStateTransferSpec`、`RecordStateMachineSpec`、`ExternalProcessSpec`、`SettleOutcome` 匹配与编码点。
  - A 类人口：`src/core/{bool_exp,computation,ports,compile,compiler_passes,schema}.mbt`、`src/runtime/{protocol,controller,business_transaction,scheduler}.mbt`、`src/computations/record_state_machine.mbt`、`src/async_computations/external_process.mbt`、`src/migration/manifest.mbt`。
- **信任基**：MoonBit 1.0 三目标编译器、SQLite + PostgreSQL 18（`127.0.0.1:55439`）、`AXIOM_Q06_SNAPSHOT` 哈希基线、`bash scripts/ci.sh`。
- **未知即失败**：任一子包漏处理 `BoolExp::FieldRef`、多源状态/宿主谓词误分流、插入未原子物化导致 `NOT NULL` 失败或同事务不可见、无守卫写入 `co_owned_properties` 被误放行、`settle_host_match` 不满足仍覆写宿主、或 `AXIOM_Q06_SNAPSHOT` 哈希漂移，均判失败。
- **残余容忍**：`0`（抄自 Task 价值判断）。
- **资格化方式**：对多源合流、`host_match` 计数器与上限分流、`initial_state_rules` + `NOT NULL` 插入即物化（单插与批量）、`co_owned_properties` 受保护带守卫放行 vs 无守卫/`Public`/裸写拒绝负控、`settle_host_match` 幂等跳过各做先红后绿 + 独立负向变异控制，并验证非默认 manifest 字段变更触发哈希改变而默认值保持零漂移。
- **验收命令与预期**：
  - `moon check --deny-warn --target wasm-gc ./src/core && moon test --target wasm-gc ./src/core` -> 退出 `0`；
  - `moon test --target native ./src/core ./src/storage ./src/runtime ./src/computations ./src/async_computations ./src/migration` 与对应 `--target js` -> 退出 `0`；
  - `M-02` 待审时完整 `bash scripts/ci.sh` -> 退出 `0`。
- **立项真实切片运行**：
  - 源码普查定位 16 处 `BoolExp` 匹配点与 `compute_derived_fields_cache` 中 `ExternalProcess` 派生列注册点（未知 `0`）；基线 `AXIOM_Q06_SNAPSHOT` 哈希已锁定（`v1=3341b4f1...`、`v2=3979ad27...`）。

### 契约 C-03（核心目标 3：Perceus 零环托管运行时、内部可见性、多 Topic `ManagedWorker`、批次审计与合入 `axiom-v2-1`）

- **性质类别**：A 类（功能、并发互斥、SQL 语句数断言、Perceus 压测与 PR 合入门禁）+ B2 类（`InteractionVisibility::Internal` 全仓闭合）+ B3 类（`@axiom` 门面全量重导出与 `.mbti` 三目标零分叉）。
- **人口权威来源**：
  - B2 人口：`src/**/*.mbt` 中全部 `InteractionVisibility` 匹配点（`evidence/d0/exp_02_b2_ast_population.txt`）。
  - B3 人口：相对基线 `d7c99f55754c75939ce1340fa59e6b94f6423883` 在 `src/*/pkg.generated.mbti` 新增的全部公共类型/Trait/函数与 `src/facade.mbt`。
  - A 类人口：`src/runtime/{post_commit,compliance,controller,business_transaction,audit}.mbt`、`src/async_computations/{external_process,outbox,scheduled_trigger,managed_worker}.mbt`、`src/perceus_stress_test.mbt`、`src/facade.mbt` 及 `origin/axiom-v2-1` 干净克隆。
- **信任基**：MoonBit 1.0 工具链、SQLite + PostgreSQL 18（`127.0.0.1:55439`）、`/usr/bin/time -l`（Perceus RSS 观测）、`bash scripts/ci.sh`、`gh pr` 合并后的 `origin/axiom-v2-1` 干净克隆。
- **未知即失败**：`PostCommitContext` 或 `ManagedWorker` 引入引用计数环、同事务擦除破坏当前交互 `IdempotencySpec` / `_InteractionEvent_`、触发重复 `before_commit` 或在 `Controller::dispatch`/`BusinessTransactionScope` 回滚/`SAVEPOINT` 回滚时误删外部 Blob、外部调用误触发 `Internal` 交互、定时器延期累加 `attempts` 进 `DeadLetter` 或未短路 `target_event_source`/`on_due_patches`、多 Topic 认领发多条 SQL、未注册 Topic 闭合自检漏报、批次审计漏合首帧 `old_record`/终帧 `record` 或泄露 `@secret`、门面漏重导出、或 `origin/axiom-v2-1` 干净克隆 `bash scripts/ci.sh` 失败，均判失败。
- **残余容忍**：`0`（抄自 Task 价值判断）。
- **资格化方式**：各项功能均先红后绿 + 负向变异控制；多 Topic 认领通过 SQL 拦截器实证单条 `WHERE topic IN (...)` 语句；`ManagedWorker` 在真实 PG 下双连接池验证 Advisory Lock 互斥与异常释放；`src/perceus_stress_test.mbt` 验证 200 vs 600 轮原生运行 RSS 稳定；终验在 `origin/axiom-v2-1` 干净克隆运行完整 `bash scripts/ci.sh` 退出 `0` 且验证 `origin/main` 未被触碰。
- **验收命令与预期**：
  - `bash scripts/ci.sh` -> 退出 `0`；
  - `git fetch origin && git merge-base --is-ancestor HEAD origin/axiom-v2-1` -> 退出 `0`。
- **立项真实切片运行**：
  - 基线 `AXIOM_V2_PERCEUS:iters=200,dispatches=800` 与全仓 `bash scripts/ci.sh`（`141s`）已实证通过；`evidence/d0/exp_02_b2_ast_population.txt` 完成 `InteractionVisibility` 全仓定位（未知 `0`）。

## 6. 圈计划

| 里程碑 | 状态 | 可观察结果 | 覆盖要求 | 前置 | 验收命令 | 退休风险 | 进度量与估算 | 初始步划分 |
|---|---|---|---|---|---|---|---|---|
| `M-01` | `已完成` | 8 类型统一实现 `RecordReader`；`PolicyDecision` + `Condition.violation_code` + 结构化 `AdmissionDenied`/`ActionRejected` 生效且脱敏；`RelatedRecordLock` 无死锁锁父子入快照并同步 manifest | `REQ-01`, `REQ-02`, `REQ-03` | 无 | `src/core` `wasm-gc` + 受影响包双目标；待审时 `bash scripts/ci.sh` | — | `剩余未闭合编号要求数(down)`: `12 -> 9`，估算 `2` 圈（竖切片） | `M-01-S1`（`REQ-01` + `REQ-02`）；`M-01-S2`（`REQ-03` + `M-01` 完整门禁） |
| `M-02` | `已完成` | `BoolExp::FieldRef`、Mealy `from_states` + `host_match`、`initial_state_rules` + 插入即原子物化 `NOT NULL` 初态/版本号 0、`ExternalProcess` `co_owned_properties` 受控协同写与 `settle_host_match` 幂等跳过闭合 | `REQ-04`, `REQ-05`, `REQ-06` | `M-01` | `src/core` `wasm-gc` + 受影响包双目标；待审时 `bash scripts/ci.sh` | `R-03` | `剩余未闭合编号要求数(down)`: `9 -> 6`，估算 `2` 圈 | `M-02-S1`（`REQ-04` + `REQ-05`）；`M-02-S2`（`REQ-06` + `M-02` 完整门禁） |
| `M-03` | `已完成` | 零环 `PostCommitContext` 与同事务自动擦除、`InteractionVisibility::Internal`、`_ScheduledTrigger_` 显式延期重排、无损 `Int64` `ExternalProcessCommand`、多 Topic 单 SQL `OutboxEngine`、零环 `ManagedWorker` 与 `TransactionalAudit` 批次审计回调闭合 | `REQ-07`, `REQ-08`, `REQ-09`, `REQ-10` | `M-02` | `src/core` `wasm-gc` + 受影响包双目标 + 原生 Perceus 压测；待审时 `bash scripts/ci.sh` | `R-04`, `R-05`, `R-06` | `剩余未闭合编号要求数(down)`: `6 -> 2`，估算 `2` 圈 | `M-03-S1`（`REQ-07` + `REQ-08`）；`M-03-S2`（`REQ-09` + `REQ-10` + `M-03` 完整门禁） |
| `M-04` | `已完成` | B1/B2/B3 全仓门面与接口卫生闭合、架构红线终检、合并最新 `origin/axiom-v2-1`、完整 `bash scripts/ci.sh` 通过并经 `--base axiom-v2-1` PR 合入，在 `origin/axiom-v2-1` 干净克隆终验全绿 | `REQ-11`, `REQ-12` | `M-03` | `origin/axiom-v2-1` 干净克隆上完整 `bash scripts/ci.sh` + `gh pr view` + `git merge-base` | — | `剩余未闭合编号要求数(down)`: `2 -> 0`，估算 `1` 圈 | `M-04-S1`（`REQ-11` + `REQ-12` 合入与终验） |

**进度量说明**：全任务统一使用单调递减量 `剩余未闭合编号要求数(down)`（初值 `12`，对应 `REQ-01..REQ-12`），各里程碑下同时逐条核对契约中不可由单数字替代的负向变异控制、Perceus 压测、SQL 语句数与哈希零漂移条件。

## 7. 估算与硬预算

- **单位成本依据**（直接引用本项目上一任务 `Q-01` `docs/axiom-v21-engine-correctness-and-compliance/retro.md` 终态总结实测值）：
  - 立项独立评审：约 `4–6` 分钟/次；
  - 工作者实测单位成本：平均约 `22` 分钟/步、中位约 `20` 分钟/步（含受影响道或完整 `ci.sh` `~2.3m`）；
  - 验收者实测单位成本：平均约 `11` 分钟/圈、中位约 `10` 分钟/圈（含干净克隆、独立负向变异控制与全量 `ci.sh`）；
  - 复评比例：`0 / 7 = 0.00`。
- **预计总圈数 `C = 8`**：7 个实现与合入步（`M-01-S1..M-04-S1`）按 7 圈基准 + 预留 1 圈缓冲（应对 `M-02`/`M-03` 跨多子包复杂交互的潜在局部返工）；下一次估算核对点为 `M-01` 验收完成（`c=2`）后。
- **硬预算（来自 Task 价值判断，不可上调）**：
  - 外部付费上限：`USD 0`（已用量：`USD 0`）。
  - 圈数与墙钟无硬性上限（超过 `C` 不触发停止）。
