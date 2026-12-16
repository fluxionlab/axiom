```text
status: 实现中
design-round: 1/3
cycle: 6/8
current-milestone: M-04
milestones: 3/4
risks: 5/5
progress: 剩余未闭合编号要求数(down): 11, 8, 7, 6, 5, 3, 2
reentries: 0
next-step: M-04-S1：完成 B3 门面重导出全量核对与 src/facade_test.mbt 覆盖（REQ-10）、架构红线核验、合并最新 origin/axiom-v2-1、全量 bash scripts/ci.sh 通过后经 gh pr create --base axiom-v2-1 --fill 与 gh pr merge --merge 合入 axiom-v2-1（REQ-11），标 M-04 待审
```

# 设计文档：Axiom v2.1 内核并发原子性、合规擦除与计算/编译期加固（Q-01）

## 1. 背景与基线

- **任务来源**：队列文档 `/Users/camus/Work/fluxionlab/axiom-v2-1-main/docs/axiom-v2-1/axiom-v2-1.md` 中 `Q-01` 正文与「各项共同约定」。
- **基线 Git 状态**：
  - 工作树：`/Users/camus/Work/fluxionlab/axiom-v21-engine-correctness-and-compliance`
  - 分支：`axiom-v21-engine-correctness-and-compliance`（切自 `axiom-v2-1`）
  - 基线提交：`95f31731861e8ecafcb2cc8873753e72a65f6ad7`（干净工作树）
- **基线门禁结果**（`bash scripts/ci.sh`，墙钟 150s）：
  - `moon fmt --check`：通过
  - `moon info` + native/js `.mbti` 零分叉：通过
  - `moon check --deny-warn`（`native` / `js` / `core wasm-gc`）：通过
  - `moon test --target wasm-gc ./src/core`：38/38 通过（91ms）
  - `moon test --target native`：478/478 通过
  - `NODE_PATH="$PWD/node_modules" moon test --target js`：478/478 通过
- **立项期实证基线证据**（`docs/axiom-v21-engine-correctness-and-compliance/evidence/d0/`）：
  - `evidence/d0/exp_01_02_03.txt`：
    - 运行中的 `axiom-pg-test`（`127.0.0.1:55439`）为 `postgres:18` 且缺少 `vector.control`；本机已缓存镜像 `pgvector/pgvector:pg18`（`2ba9ca5f2e7d`）包含 `/usr/share/postgresql/18/extension/vector.control`（零外网拉取可用）。
    - B1 人口普查确认非测试源码中所有 `FieldSensitivity` 匹配与使用位置分布于 `src/core/{annotations,property,interaction,schema,compiler_passes}.mbt`、`src/runtime/{controller,compliance}.mbt`、`src/async_computations/outbox.mbt` 与 `src/facade.mbt`；`src/async_computations/outbox.mbt` `fail_outbox` 写 `last_error` 前尚未调用 `sanitize_secret_text`。
  - `evidence/d0/exp_04_05_06.txt`：
    - B2 人口普查列全 `src/storage/` 中全部 `Record::new` / `RelatedRecord::new` / `decode_row_to_fields` / `decode_value_for_column` / `normalize_value_for_column` 调用点。
    - `Schema::is_derived_field`（`src/core/schema.mbt:424-430`）每次调用重算 `self.derived_fields()`，被 `src/migration/manifest.mbt:1369,2152,2159` 在实体/关系属性循环中重复调用，确认为 $O(N^2)$ 热点。
    - 确认 MoonBit 1.0 `pub(open) trait` 默认方法 `= _` 语法已在 `src/runtime/protocol.mbt:938,1395,1415-1417` 与 `src/driver/traits.mbt:34` 稳定使用。
  - `evidence/d0/exp_07_unit_cost.txt`：单包切片实测 `src/core` `wasm-gc` 91ms、`native` 74ms。

## 2. 目标与完成定义

| 要求 | 归属核心目标 | 确立方式 | 覆盖里程碑 |
|---|---|---|---|
| `REQ-01` | 核心目标 1 | A 类：`scripts/ensure-pg.sh` 升级并在本机重建 `axiom-pg-test` 为 `pgvector/pgvector:pg18`；验证未装扩展库保留 `42704` 负控，按需 `CREATE EXTENSION IF NOT EXISTS vector` 成功 | M-01 |
| `REQ-02` | 核心目标 1 | A 类：`ERStorage::update_in_tx`（非盲更新）与 `delete_in_tx` 在 PG 下加 `ForUpdate` 并重验 `match_exp`；双连接 `READ COMMITTED` 并发竞态测试（含 `_Outbox_`/`_ScheduledTrigger_`/IVM `old_record`）先红后绿 | M-01 |
| `REQ-03` | 核心目标 1 | A 类：`ActionWriteContext`/`BusinessTransactionScope` `find_one`/`find_records` 暴露 `for_update?`/`lock_mode?`；新增拓扑有序 `lock_records`；PG 并发反向锁序压测零 AB-BA 死锁 | M-01 |
| `REQ-04` | 核心目标 1 | A 类：`BusinessTransactionScope` 直接写事实/关系累积事件、`SAVEPOINT` 精准裁剪、提交前 `notify_before_commit_in_tx`，以及同事务 `atomic_* + update_fact` 事务前基线快照合并；双库双目标验证触发 `Outbox`/`ExternalProcess`/`ScheduledTrigger` 且回滚事件零泄漏 | M-01 |
| `REQ-05` | 核心目标 2 | A 类 + B 类：`erase_subject` 升级 `(record_name, subject_key_path)` 分桶、`Pseudonymize` 允许覆写 RSM/`ExternalProcess` 列（编译期无条件拒绝纯 `DataBased` 派生列 `@pii` + `CompileOptions::enforce_pii_subject_entities`）、Phase B 前提取回收 `ExternalBlobRef` 与 `PiiErasureHook` 增量默认兼容钩子；双库双目标先红后绿 | M-02 |
| `REQ-06` | 核心目标 2 | A 类 + B1 全仓闭合：新增 `FieldSensitivity::SecretPii` 贯通 Pass 4 脱敏、PII 擦除、`Outbox` 脱敏、`MigrationManifest`（非默认编码）与 `@axiom` 门面；全渠道非空子串脱敏（含 `RuntimeError` 与 `_Outbox_.last_error`）先红后绿 + 负控 | M-02 |
| `REQ-07` | 核心目标 3 | A 类：`scheduler.mbt` Phase A 对 `DataBased` 派生列无视非空 `default_value` 强制执行新建宿主初算；`Keyed GroupBy` 增补可选 `auto_create_host : Bool`（默认 `false`），支持并发幂等创建缺失分组宿主并同步 `MigrationManifest` | M-03 |
| `REQ-08` | 核心目标 3 | A 类：封堵 `RecordStateMachine` 已配置 `expected_version_path`/`expected_fence_path` 缺失或 `Null` 时静默自比较回退漏洞（`FailWithConflict` Fail-Closed 拒绝）；`CompileOptions` 新增 `enforce_explicit_rsm_cas_paths`（默认 `false`，`strict()` 开启） | M-03 |
| `REQ-09` | 核心目标 3 | A 类 + B2 全路径闭合：`Schema::compile` 缓存 `derived_fields`（45+ 实体多模块基准消除 `O(N^2)`）；新增单事务 `create_facts_batch`（250+ 行毫秒级基准）；`ERStorage` 跨方言行解码归一化全路径闭合；等价 `CustomPropertyTypeDesc` 幂等去重合并；`IndexSpec`/`ControllerConfig` 不支持索引优雅降级开关且保留默认严格负控 | M-03 |
| `REQ-10` | 核心目标 1、2、3 | B3 + 架构红线检查：`src/facade.mbt` 完整重导出、`moon info && moon fmt` 零 `.mbti` 分叉、`src/core` `wasm-gc` 通过、零 `NestedDispatch`、零 Perceus 环、既有测试零删减、`bash scripts/ci.sh` 全绿 | M-04 |
| `REQ-11` | 核心目标 3 | A 类：合并最新 `origin/axiom-v2-1`、`bash scripts/ci.sh` 全绿、经 `gh pr create --base axiom-v2-1 --fill` + `gh pr merge --merge` 合入 `axiom-v2-1`，并在 `origin/axiom-v2-1` 干净克隆上复验通过 | M-04 |

**完成定义**：核心目标 1、2、3 全部验收契约通过，风险 `R-01..R-05` 全部 `已退休`，里程碑 `M-01..M-04` 全部 `已完成`，`bash scripts/ci.sh` 在 `origin/axiom-v2-1` 干净克隆上退出 `0`。

## 3. 决定登记

- **D-01（本地 `pgvector/pgvector:pg18` 测试容器自动升级与默认隔离策略）**
  - **结论**：修改 `scripts/ensure-pg.sh`，镜像选择优先级改为 `pgvector/pgvector:pg18` > `postgres:18`（仅检查本机已有镜像，绝不外网 `docker pull`）；在容器已就绪时，仅当本机存在 `pgvector/pgvector:pg18` 且容器内缺少 `/usr/share/postgresql/*/extension/vector.control` 时，持原子锁停止删除旧 `axiom-pg-test` 并以本地 `pgvector/pgvector:pg18` 同参数同端口（`127.0.0.1:55439`）重建。新创建的 `axiom_test_*` 隔离库默认不预装 `vector` 扩展，按需测试自行执行 `CREATE EXTENSION IF NOT EXISTS vector`。
  - **理由**：满足零外网拉取（USD 0）、解锁真实 `pgvector` 扩展能力，同时确保既有 `v2_modular_migration_contract_wbtest.mbt` 中未装扩展时验证 `42704` 的负控单测原样通过。
  - **证据**：`evidence/d0/exp_01_02_03.txt`（已验证本机镜像含 `vector.control` 且现运行容器缺失）。
  - **被否方案**：在 `template1` 全局预装 `vector` 扩展（会破坏既有未装扩展 `42704` 负控测试）。
  - **返工后果**：若误预装扩展将导致既有迁移负控失败，需重跑 M-01 调整初始化脚本。

- **D-02（`ERStorage::update_in_tx` 非盲分支与 `delete_in_tx` 的 PG 行锁 + 条件重验）**
  - **结论**：
    1. 在 `ERStorage::update_in_tx_with_ledger` 非 `BlindSetUpdate` 分支，当 `self.dialect == @driver.Dialect::Postgres` 时，预查询 `find_in_tx` 传入 `lock_mode=Some(RowLockMode::ForUpdate)`；后续逐行 `UPDATE` 语句在 `WHERE id = $N` 基础上附带合并视图过滤后的原 `match_exp` 重验条件（`WHERE id = $N AND (<effective_match>)`），若 `rows_affected == 0` / `RETURNING` 为空则跳过该行不发事件、不加入返回列表。
    2. 在 `ERStorage::delete_in_tx_with_ledger` 中：
       - **Phase 0 根预查询加锁**：当 `self.dialect == @driver.Dialect::Postgres` 时，根预查询 `find_in_tx` 传入 `lock_mode=Some(RowLockMode::ForUpdate)`，在 PostgreSQL `READ COMMITTED` 下阻塞并发写者并原子重读已提交最新版本、重验完整 `effective_match`（含视图与关系谓词），持锁至事务结束。
       - **Phase 3 根表 `DELETE` 安全重验与防半删保护**：在执行根实体物理 `DELETE` 时，判定 `effective_match` 是否为纯本地标量谓词（`is_local_only_match_exp(root_mapping, effective_match)`）且其引用列集合与 Phase 2c 已置空的根表外键列集合（`dying_fk_clears` 涉及 `root_mapping.table_name` 的列）无交集。
         - 满足安全条件时，根表 `DELETE` 附加 `AND (<effective_match>)` 并检查实际删除行集合（`RETURNING id` / `rows_affected`）：若此前 Phase 2a/2c 或 `is_target_reliance` 级联删除**未对任何关联表/存活表/子表产生副作用**（无级联子实体且无连接表/外键清理），则仅对实际被删根行发射事件与返回记录；若此前**已执行**任何连接表删除、外键置空或子级联删除且根表实际删除行数小于 `chunk.length()`，则立即抛出可重试冲突 `StorageError::Driver(@driver.DriverError::RetryableConflict(sqlstate=Some("40001"), ...))` 回滚整笔事务并交由外层重试，绝不留存已删子表的半删除损毁状态。
         - 不满足纯本地条件（含关系谓词或引用 Phase 2c 已置空外键列）时，依赖 Phase 0 `ForUpdate` 已持有的行锁与完整重验结果，按 `WHERE id IN (...)` 执行删除并校验 `rows_affected == chunk.length()`（不足且已有前置副作用时同样抛 `RetryableConflict` 回滚重试）。
  - **理由**：在 PostgreSQL `READ COMMITTED` 下兼具 `FOR UPDATE` 行锁保护与纯本地条件二次重验，同时严格避免关系谓词/Phase 2c 置空外键在 Phase 3 误判 `false` 或留下半删除孤儿数据。
  - **证据**：`src/storage/er_storage.mbt:2431-2588,2680-2685,3175-3320`。
  - **被否方案**：① 将全仓默认升级为 `Serializable`（破坏 Pass 6 静态隔离级推导性能收益）；② Phase 3 根表 `DELETE` 无条件附加任意 `match_exp` 并静默跳过未命中行（会破坏含关系谓词/Phase 2c 置空列的正常删除并在有级联子表时留下半删除数据）。
  - **返工后果**：若漏处理 `FilteredEntity` 的 `view_match_opt` 或 Phase 2c 列集合交集判定将引发测试失败，局部集中于 `src/storage/er_storage.mbt`。

- **D-03（`ActionWriteContext` / `BusinessTransactionScope` 行锁读取与拓扑有序 `lock_records`）**
  - **结论**：
    1. 在 `ActionWriteContext` 与 `BusinessTransactionScope` 的 `find_one` 与 `find_records` 签名尾部新增默认参数 `for_update~ : Bool = false, lock_mode~ : @storage.RowLockMode? = None`。解析规则：`lock_mode` 为 `Some(m)` 时直接采用 `Some(m)`；为 `None` 且 `for_update == true` 时采用 `Some(@storage.RowLockMode::ForUpdate)`；否则 `None`（SQLite 上沿用 `ERStorage` 既有兼容忽略行锁子句语义）。
    2. 在 `src/runtime` 定义不可变值类型 `LockRecordTarget { entity_name : String, record_id : String }`（并在 `@axiom` 重导出），在 `ActionWriteContext` 与 `BusinessTransactionScope` 新增 `lock_records(targets : Array[LockRecordTarget], lock_mode~ : @storage.RowLockMode = @storage.RowLockMode::ForUpdate) -> Array[@storage.Record]`：按 `(实体在 ERStorage::entity_creation_order() 中的确定性拓扑序号, record_id 字典序升序)` 自动排序并去重（支持视图名解析到物理基表序号），在 PG 下逐批/按序执行带 `lock_mode` 的主键查询（按实体分批时若同一实体多 ID，使用 `WHERE id IN (...) ORDER BY id ASC FOR UPDATE` 保持确定性锁序）并返回锁定到的记录。
  - **理由**：保证任意调用方无论传入多实体 ID 顺序如何，数据库获取行锁的全序完全一致，从代数上消除 PostgreSQL AB-BA 死锁。
  - **证据**：`src/storage/sql_compiler.mbt:140` 已存在确定性 `entity_creation_order()`；`src/runtime/controller.mbt:357-379` 与 `business_transaction.mbt:731-759`。
  - **被否方案**：仅按实体名字典序排序（不反映外键父子依赖顺序，与级联删除锁序可能相悖；采用编译拓扑序号与 FK 创建/删除序一致）。
  - **返工后果**：接口签名变更会影响下游 Q-02 `RecordReader` 对齐，故 `find_one`/`find_records` 仅新增带默认值的可选参数，保证既有调用与 Q-02 兼容。

- **D-04（`BusinessTransactionScope` 钩子事件累积、`SAVEPOINT` 精准裁剪与同事务 `atomic_*` 基线快照合并）**
  - **结论**：
    1. **直接写事件累积、两阶段提交前钩子与 `SAVEPOINT` 隔离时序**：
       - `BusinessTransactionScope` 维护事务级直接写事件缓冲区 `direct_events : Array[@storage.RecordMutationEvent]`（及 `direct_secret_values : Array[String]`）。
       - `create_fact` / `update_fact` / `delete_fact` / `create_relation` / `update_relation` / `delete_relation`（及 `create_facts_batch`）在调用 `sched.propagate_with_async_hooks` 时一律计算并透传 `full_old_record_entities=Some(self.controller.compute_dynamic_full_old_record_entities())`；仅在当前写入与调度传播全部成功后，才将本次 `events` 追加进 `self.direct_events`（单次直接写失败不污染缓冲区）。
       - **`bt.dispatch` `SAVEPOINT` 与 `direct_events` 隔离契约**：每次 `bt.dispatch` 在独立 `SAVEPOINT`（`axiom_bt_sp_<seq>`）内独立执行自身 `events` 的 Phase 1（`run_phase1_hooks_and_propagate_once`）与 Phase 2（`before_commit`），若失败回滚 `SAVEPOINT` 则调用 `notify_rollback(tx_id)` 清理本 `SAVEPOINT` 的 `ExternalProcessEngine::pending_by_tx` 并丢弃本步事件；因为 `bt.direct_events` 直到整个外层业务事务回调成功返回、确认未 `aborted` 且即将 `COMMIT` 之前才统一执行 Phase 1 与 Phase 2，故已回滚的 `bt.dispatch` `SAVEPOINT` 既不会泄漏事件也不会误清 `bt.direct_events` 的待触发状态。此外，在 `BusinessTransactionScope` 提供可组合的事务内子检查点或内部 `SAVEPOINT` 包装（如 `with_savepoint`）时，进入前记录 `(direct_events.length(), tx_baseline_snapshots 深拷贝)` 水位，发生 `ROLLBACK TO SAVEPOINT` 时精确截断 `direct_events` 至进入前长度并还原 `tx_baseline_snapshots`，确保已回滚 `SAVEPOINT` 内的直接写事件与基线记录零残留。
       - **外层提交前两阶段钩子闭环**：在 `run_in_business_transaction` 的事务闭包正常返回、`!bt.aborted` 且数据库 `COMMIT` 之前，若 `bt.direct_events.length() > 0`：
         - 先执行 Phase 1：`self.run_phase1_hooks_and_propagate_once(sched, tx, now_ms, bt.direct_events)`（触发 `ExternalProcessEngine::after_propagation_before_finalize` 自增 `attempt_fence` 并填充 `pending_by_tx`，同步触发 `ScheduledTriggerEngine` 与 `OutboxEngine` 的 Phase 1 钩子及非重入下游传播）；
         - 再执行 Phase 2：`for hook in self.hooks { hook.before_commit(tx, bt.direct_events) }`（将 `_Outbox_`、`_ScheduledTrigger_` 与 `ExternalProcess` `pending_by_tx` 原子写入同一数据库事务）；
         - 事务成功 `COMMIT` 后，对 `bt.direct_events` 执行 `self.redact_mutation_events` 并分发给 `hook.after_commit(options.name, redacted_direct_events)`。
    2. **同事务 `atomic_*` 基线快照合并（含 `changed_keys` 与 `BlindSetUpdate` 覆盖）**：
       - 在 `ActionWriteContext` 与 `BusinessTransactionScope` 维护 `tx_baseline_snapshots : Map[String, (@storage.Record, Array[String])]`（键 `base_entity + "\u0000" + record_id`，纯值 Map 零环，值为 `(首次 atomic_* 之前的完整行快照, 该行经 atomic_* 改写的去重字段列表)`）。
       - 当 `atomic_increment` 或 `atomic_compare_and_set` 操作 `AtomicTarget::EntityField(entity~, id~, field~)` 时：先解析 `base_entity`，若该键尚未登记在 `tx_baseline_snapshots` 中，先在当前事务内用 `storage.find_one_in_tx(tx, base_entity, Eq("id", Text(id)))` 读取修改前的完整行快照；执行 `atomic_*` 成功后（对 CAS 为返回 `true`），保留首次预读快照并将 `field` 去重加入该条目的 `atomic_mutated_fields`。
       - 当同事务后续执行 `update_fact` 且 `tx_baseline_snapshots` 包含该 `base_entity` 的任意条目时：
         - 强制本次 `update_in_tx` 使用 `UpdateOldRecordPolicy::FullSnapshot`（覆盖 `BlindSetUpdate` / `MinimalColumnProjection`），确保生成的每个 `Update` 事件均携带完整 `old_record`；
         - 对每个发射的 `Update` 事件，若 `(base_entity, ev.record_id)` 命中 `tx_baseline_snapshots` 的 `(baseline_rec, atomic_fields)`：将 `ev.old_record` 替换为 `Some(baseline_rec.clone())`，并将 `atomic_fields` 以及 `baseline_rec` 与 `ev.record` 之间全部发生值变化的字段去重并入 `ev.changed_keys`（同时消耗/移除该基线条目，避免同事务后续第二次 `update_fact` 重复回滚基线）。如此保证 `ScheduledTriggerEngine`（依赖 `ev.changed_keys` 与 `old_record` 检测 `due_at`/`fence` 变化）与 `OutboxEngine` 看到事务前后完整、准确的差量。
  - **理由**：完整闭合两阶段 `RuntimeHook`（`OutboxSpec` + `ExternalProcessSpec` + `ScheduledTriggerSpec`）在 `BusinessTransactionScope` 直接写中的触发链路，严格隔离已回滚 `SAVEPOINT`，并覆盖 `BlindSetUpdate` 与 `changed_keys` 合并，消除 `atomic_* + update_fact` 差量丢失。
  - **证据**：`src/runtime/business_transaction.mbt:393,532-728,839-870,1124-1167`、`src/runtime/controller.mbt:260-284,454-482,2073-2118,2490`、`src/async_computations/external_process.mbt:751-1035`、`src/async_computations/scheduled_trigger.mbt:1038-1135`。
  - **被否方案**：① 在每次直接写后立即调 `before_commit`（同一行多次改写会重复投递且无法回滚裁剪）；② 漏调 Phase 1 `run_phase1_hooks_and_propagate_once`（会直接导致 `ExternalProcessSpec` 零触发）；③ 仅替换 `old_record` 不并入 `changed_keys` 且不禁用 `BlindSetUpdate`（会导致 `ScheduledTriggerEngine` 漏重排）。
  - **返工后果**：混合 `bt.dispatch` + 直接写 + `SAVEPOINT` 回滚的顺序交互须通过双库回归测试精确断言事件数与 Outbox/ExternalProcess/ScheduledTrigger 落库条目 1:1 匹配。

- **D-05（`erase_subject` 三缺陷根因修复与向后兼容 `PiiErasureHook` 扩展）**
  - **结论**：
    1. **多主体分桶隔离**：`src/runtime/compliance.mbt` 中实体与关系的 PII 分桶键升级为 `(record_name, subject_key_path)`（如复合字符串键 `record_name + "\u0000" + subject_key_path`）。`Erase` 模式仍按实体 FK 拓扑序删除所有任一路径命中 `subject_id` 的行；`Pseudonymize` 模式针对每个 `(record_name, subject_key_path)` 桶，仅覆写该桶对应的 PII 列（对同一行多个 `subject_key_path` 均命中同一 `subject_id` 的情形，合并该行对应的各匹配列一次或按桶顺序覆写，绝不触碰未命中的对手方列）。
    2. **可假名化列判定与编译期校验**：在 `@core.Schema` / `DerivedFieldGuard` 中区分**纯 `DataBased` 派生列**（如 `Count`/`Summation`/`Average`/`Every`/`Any`/`Min`/`Max`/`LatestBy`/`Lookup`/`KeyedProjection`/行内表达式）与**事件折叠/外部过程管辖的持久化事实列**（`RecordStateMachine`、`StateMachine`、`ExternalProcess`）。
       - 编译期：`Schema::compile` 无条件拒绝在纯 `DataBased` 派生列上标注 `FieldSensitivity::Pii` 或 `FieldSensitivity::SecretPii`（抛出 `SchemaError::ConflictingDeclaration`）；并在 `CompileOptions` 新增 `enforce_pii_subject_entities : Bool = false`（`CompileOptions::strict()` 为 `true`），开启时校验每个 `Pii`/`SecretPii` 的 `subject_kind` 对应已声明的 `Entity`。
       - 运行期：`erase_subject` 的 `Pseudonymize` 分支仅跳过纯 `DataBased` 派生列，允许原子覆写 `RecordStateMachine` / `ExternalProcess` 管辖列（并保持 `Erase` 与 `Scheduler` 传播一致）。
    3. **ExternalBlobRef 回收（严格提交后执行）与 `PiiErasureHook` / `SubjectErasureReport` 向后兼容拍板**：
       - **严格时序（唯一方案）**：
         - **事务内 Phase B 前采集**：在执行物理覆写（`Pseudonymize`）或删除（`Erase`）之前，读取目标行中声明了 `StorageMode::ExternalBlobRef` 的待擦除/待假名化 PII 列，解析并去重收集全部关联 `ExternalBlobDescriptor`（`blobs_to_delete : Array[@storage.ExternalBlobDescriptor]`），同时收集经 `redact_single_record_secrets` 剥离 `@secret`/`SecretPii` 明文后的擦除前记录快照（`before_snapshots : Array[PiiErasureSnapshot]`）。**严禁在数据库事务 `COMMIT` 之前调用 `ExternalBlobStore::delete`**，确保 `PiiErasureHook` 失败或 PostgreSQL `40001` 重试回滚时外部对象零误删损毁。
         - **事务内 Phase E 钩子透传**：在 `pub(open) trait PiiErasureHook` 保留原 5 参数 `on_erase_subject`，新增带默认实现的钩子方法：
           ```moonbit
           async fn on_erase_subject_with_context(
             Self,
             &@driver.TransactionConn,
             PiiErasureHookContext,
           ) -> Int32 raise RuntimeError = _
           ```
           默认实现直接转发调用 `self.on_erase_subject(tx, ctx.subject_kind, ctx.subject_id, ctx.mode)`；`PiiErasureHookContext` 携带 `subject_kind`、`subject_id`、`mode`、`before_snapshots` 与 `external_blobs`（即 `blobs_to_delete`）。`Controller::erase_subject` 统一调用 `hook.on_erase_subject_with_context(tx, hook_ctx)`，实现新钩子拿全量快照与待清理 Blob 列表、既有 5 参数钩子 100% 零破坏兼容。
         - **事务 `COMMIT` 后自动回收**：数据库事务成功 `COMMIT` 后，若 `self.storage.blob_store()` 为 `Some(store)`，立即对 `blobs_to_delete` 逐一调用 `store.delete(desc.uri)` 自动回收外部对象（若外部存储 `delete` 失败则包装为 `RuntimeError::Storage` 向上传播，不静默吞错）。
       - **`SubjectErasureReport` 公共结构体拍板（唯一方案）**：保持 `pub(all) struct SubjectErasureReport`（`src/runtime/pkg.generated.mbti:649`）现有字段**完全不变**（零破坏既有结构体字段/字面量契约）；擦除前快照与待清理 `ExternalBlobDescriptor` 列表统一经 `PiiErasureHookContext` 透传，外部对象回收结果通过 `ExternalBlobStore::get(uri) == None` 可直接观测。
  - **理由**：完整闭合 GDPR/合规擦除的对手方隔离、状态机管辖列假名化、事务回滚安全的外部大对象回收与下游钩子/报告零破坏兼容演进。
  - **证据**：`src/runtime/compliance.mbt:1118-1434`、`src/storage/blob_store.mbt:364-368`、`src/runtime/protocol.mbt:1462-1470`、`src/runtime/v2_compliance_secret_pii_test.mbt:1980`、`evidence/d0/exp_04_05_06.txt`。
  - **被否方案**：① 直接修改 5 参数 `on_erase_subject` 签名或向 `pub(all) struct SubjectErasureReport` 追加必填字段（破坏外部既有实现与 `.mbti` 兼容）；② 在事务 `COMMIT` 前调用 `ExternalBlobStore::delete`（在 `PiiErasureHook` 失败或 PG `40001` 重试回滚时会造成外部对象永久丢失）。
  - **返工后果**：事务回滚测试（`PiiErasureHook` 失败时验证 `ExternalBlobStore::contains(uri) == true`）与提交后回收测试（验证 `contains(uri) == false`）双覆盖，风险在 M-02-S2 当步闭合。

- **D-06（正交 `FieldSensitivity::SecretPii` 与全渠道非空子串脱敏）**
  - **结论**：
    1. 在 `src/core/annotations.mbt` 的 `FieldSensitivity` 枚举新增 `SecretPii(subject_kind~ : String, subject_key_path~ : String)`，并提供方法 `is_secret(self) -> Bool`（`Secret | SecretPii(..)` 为 `true`）与 `pii_target(self) -> (String, String)?`（`Pii | SecretPii` 返回 `Some((subject_kind, subject_key_path))`）。
    2. 全仓 B1 人口（`core` 校验与 Pass 4、`runtime` `controller.mbt` & `compliance.mbt`、`async_computations` `outbox.mbt`、`migration` `manifest.mbt`、`src/facade.mbt`）全部统一按 `is_secret()` / `pii_target()` 处理，消除任何 `== FieldSensitivity::Secret` 漏判。
    3. `MigrationManifest` 在 `PropertyManifest` 增加可选 `sensitivity_json : Json?`（仅非 `Public` 时序列化到 JSON，保持既有全部默认 `Public` Schema 的 `model_hash` 100% 零漂移）。
    4. 核验 `src/storage/secret_sanitize.mbt` `sanitize_secret_text`（已实现非空最长优先子串替换，确保对单字符/重叠子串/空串安全），并修复全渠道调用缺口：在 `OutboxEngine::fail_outbox`（及 `ScheduledTriggerEngine` 记录 `last_error` 时）增加可选 `secret_values~ : Array[String] = []` 并在内部自动结合目标记录在库中的 `Secret`/`SecretPii` 字段值执行 `sanitize_secret_text`，确保外部错误消息拼接回显的密钥或隐私号绝不落入 `RuntimeError`、`_Outbox_.last_error` 或 `_ScheduledTrigger_.last_error`。
  - **理由**：`Secret`（读/日志脱敏）与 `Pii`（按主体擦除）是正交合规维度，单独枚举无法同时表达“既不能明文回显又必须在主体注销时擦除”的字段（如身份证号、OAuth Token）。
  - **证据**：`evidence/d0/exp_01_02_03.txt`、`src/async_computations/outbox.mbt:3055-3130`。
  - **被否方案**：要求业务在两个属性上拆存（破坏数据模型单一事实源）。
  - **返工后果**：若有任一子包漏改 `== FieldSensitivity::Secret` 会导致 `SecretPii` 在该渠道泄露，由 B1 人口全检与全渠道零泄露单测兜底。

- **D-07（IVM 非空默认值初算修复与 `Keyed GroupBy` `auto_create_host`）**
  - **结论**：
    1. 修复 `src/runtime/scheduler.mbt` Phase A（Lines 1944-1947 与 1999-2010）：对 `handle.kind() == ComputationKind::DataBased` 的属性/多属性计算，新建宿主行一律 `needs_init = true`，无论该列是否已由 `default_value` 填入非空值；事件折叠类（`EventBased`）保留原有 `None | Some(Null)` 判定。
    2. 在 `@core.ComputationBinding` 增补字段 `auto_create_host : Bool`（`ComputationBinding::new(..., auto_create_host~ : Bool = false)` 默认 `false` 完全向后兼容；同时保留内联声明默认 `false`）。编译期 `Schema::compile` 校验：当 `auto_create_host == true` 时，必须配合 `JoinKeySpec::KeyEquiJoin(pairs~)`（非空 `pairs`）、目标必须是非派生 `Entity` 的属性且为 `Keyed GroupBy` 聚合算子（`Count`/`Summation`/`WeightedSummation`/`Average`/`Every`/`Any`/`Min`/`Max`/`LatestBy`），否则编译期报错。`MigrationManifest` 仅在 `auto_create_host == true` 时编码该字段（保持默认 `false` 哈希零漂移）。
    3. 运行时在 `src/computations/agg_common.mbt`（及 `extremum.mbt` 等共享 `KeyEquiJoin` 宿主解析处）：当 `auto_create_host == true` 且源记录写入导致目标分组键在宿主表查不到对应行时，若连接键源字段全非 `Null`，使用连接键 `(host_property -> source_val)` 构造初始字段（若连接键含 `id` 则显式指定 `id`）并在当前事务内幂等创建宿主行（兼容 `Entity.identity` `ON CONFLICT DO NOTHING` + 回查，或普通主键/唯一键冲突回查，确保 PG 并发双连接写同分组键绝不重复创建），随后继续正常计算并更新该宿主派生属性。
  - **理由**：消除 `default_value` 与 `DataBased` 派生初算之间的静默不一致，并支持无须预先手动建桶的流式分组汇总。
  - **证据**：`src/runtime/scheduler.mbt:1918-2039`、`src/core/open_schema.mbt:30-64`、`src/computations/agg_common.mbt:45-52`。
  - **被否方案**：修改 `JoinKeySpec::KeyEquiJoin` 枚举负载新增字段（会破坏全仓数十处 `KeyEquiJoin(pairs~)` 模式匹配和外部调用兼容性）；放在 `ComputationBinding` 既语义清晰又保持 `JoinKeySpec` 零破坏。
  - **返工后果**：需确保 `auto_create_host` 创建宿主行时若宿主还有其他必填非空且无默认值的列能清晰报错而非静默跳过，且在 `extremum.mbt`（`Min`/`Max`/`LatestBy`）与 `agg_common.mbt` 统一生效。

- **D-08（`RecordStateMachine` 乐观锁漏洞封堵与编译期严格校验）**
  - **结论**：
    1. 运行时（`src/computations/record_state_machine.mbt`）：改造 `extract_expected_int_guard` 区分“未配置 `path_opt == None`”与“已配置 `path_opt == Some(path)` 但事件在该路径下缺失或为 `Null`”。一旦 `path_opt == Some(path)` 且提取结果为 `None | Some(Null)`，**严禁**回退读取 `host_rec.get(prop)` 自比较放行！改为根据当前检查的是 `version_property` 还是 `fence_property` 直接调用 `self.handle_cas_conflict(VersionConflict | FenceLost, rid, ...)`（`FailWithConflict` 时 Fail-Closed 抛出对应 `ConcurrencyConflict`，`IgnoreStale` 时安全 `Skip`）。
    2. 编译期（`src/core/open_schema.mbt`、`src/core/computation.mbt`、`src/core/compile.mbt`）：
       - 在 `RecordStateMachineSpec` 增加可选豁免字段 `allow_implicit_cas_paths : Bool`（默认 `false`）；
       - 在 `CompileOptions` 增加 `enforce_explicit_rsm_cas_paths : Bool`（默认 `false` 兼容既有测试，`CompileOptions::strict()` 为 `true`）；
       - 当 `enforce_explicit_rsm_cas_paths == true` 时，凡声明了 `version_property`（或 `fence_property`）且 `transfers.length() > 0` 且 `!allow_implicit_cas_paths` 的状态机，若未配置 `expected_version_path`（或 `expected_fence_path`），编译期抛出 `SchemaError::InvalidComputation` / `ConflictingDeclaration`。
  - **理由**：彻底封堵调用方漏传版本号/围栏号时被静默自比较放行的乐观锁绕过漏洞，同时通过默认关闭的可选严格标志保持既有模糊测试与兼容测试 100% 通过。
  - **证据**：`src/computations/record_state_machine.mbt:791-833`。
  - **被否方案**：默认无条件在 `CompileOptions::default()` 拒绝所有缺 `expected_*_path` 的状态机（会破坏既有大量未传路径的 v2 迁移/单测夹具，违反「各项共同约定」第 2 条）。
  - **返工后果**：范围局限于 `src/core` 与 `src/computations/record_state_machine.mbt`，可控。

- **D-09（`derived_fields` 缓存、`create_facts_batch`、跨方言行解码归一化、`CustomPropertyTypeDesc` 去重与索引降级）**
  - **结论**：
    1. **`derived_fields` 编译期缓存**：在 `@core.Schema` 增加预计算字段 `derived_fields_cache : Array[(String, String)]` 与 `derived_field_set : Map[String, Bool]`（在 `Schema::compile` 末尾一次性计算填入，零环、无 FFI、兼容 `wasm-gc`）。`Schema::derived_fields()` 直接返回缓存副本（或切片），`Schema::is_derived_field(rec, prop)` 改为 $O(1)$ `self.derived_field_set.contains(rec + "\u0000" + prop)`；`DerivedFieldGuard` 与 `build_migration_manifest` 共享 $O(1)$ 查询。
    2. **同事务批量插入 `create_facts_batch`**：在 `ERStorage` 新增 `create_batch_in_tx(tx, entity_name, rows : Array[Map[String, @driver.SqlValue]], events)`（验证与字段编码后分块参数化批量插入并在同事务收集全部 `Create` 事件），在 `Controller`、`ActionWriteContext`、`BusinessTransactionScope` 新增 `create_facts_batch`，批量插入完成后单次统一执行 `Scheduler::propagate_with_async_hooks` 与提交前钩子。
    3. **跨方言行解码严格归一化（B2 全路径闭合）**：审计 `src/storage/` 全部行解码路径；强化 `decode_row_to_fields`（除按逻辑属性名匹配外，也兼容按物理列名反查 `ColumnMapping` 以防个别查询未别名化）；强化 `normalize_value_for_column`（`Bool` 列将 SQLite 任意非零 `Int` 归一为 `Bool(true)`、`0L -> Bool(false)`，兼容 `Decimal` 列经 `decode_decimal_for_column` 统一输出 `SqlValue::Decimal`）；确保 `create_in_tx`、`create_batch_in_tx`、`find_in_tx`、`find_page`、`update_in_tx`、`delete_in_tx`、`find_relations`、`hydrate_relation`、`aggregate` 等全路径产出严格一致的跨方言逻辑 `SqlValue`。
    4. **等价 `CustomPropertyTypeDesc` 幂等去重合并**：在 `src/core/compile.mbt` 合并多个 `SchemaModule` 及 `src/core/schema.mbt` 校验 `custom_property_types` 时，若同名 `CustomPropertyTypeDesc` 已存在且结构完全等价（`existing == ct`），幂等去重保留一份；仅当同名但 `sqlite_type`/`postgres_type`/`args` 不同时抛出 `SchemaError::ConflictingDeclaration`。
    5. **方言不支持索引方法优雅降级开关**：
       - 在 `@core.IndexSpec` 增补 `skip_if_unsupported : Bool = false`（传递至 `@storage.ManagedIndexSpec` 与 `MigrationManifest` 非默认编码）；
       - 在 `@storage.ERStorage`（构造参数 `ignore_unsupported_index_methods~ : Bool = false`）、`@runtime.ControllerConfig`（字段 `ignore_unsupported_index_methods : Bool = false`）及 `ManagedRuntime` / `MigrationEngine` 同步透传该开关；
       - 当 `spec.skip_if_unsupported || ignore_unsupported_index_methods` 为 `true` 且目标方言不支持 `spec.index_method`（如 SQLite 上遇到 `Hnsw` 或 `Gin`）时，安全跳过该索引 DDL 创建（且 `MigrationEngine` 对比时亦跳过未在当前方言创建的降级索引）；两者均为默认 `false` 时，严格保留既有 `StorageError::Unsupported` / `MigrationError::DialectCapability` 报错行为。
  - **理由**：一次性消除多模块 `-O0` 启动瓶颈、批量导入调度放大、SQLite/PG 类型解码偏差及跨方言单 Schema 部署障碍，同时 100% 保持既有负控单测通过。
  - **证据**：`evidence/d0/exp_04_05_06.txt`、`src/storage/managed_indexes.mbt:72-187`、`src/core/schema.mbt:2577-2585`。
  - **被否方案**：在 SQLite 上默认静默跳过所有 `Hnsw`/`Gin` 索引（会直接破坏 `v2_storage_ddl_contracts_test.mbt` 与 `v2_modular_migration_contract_wbtest.mbt` 的负控单测）。
  - **返工后果**：局部在 `core`/`storage`/`runtime`/`migration` 对齐，不牵动 M-01/M-02。

- **D-10（`CompileOptions::strict()` 与 `@axiom` 根门面闭合）**
  - **结论**：`CompileOptions` 新增字段 `enforce_pii_subject_entities : Bool` 与 `enforce_explicit_rsm_cas_paths : Bool`，`CompileOptions::default()` 与 `CompileOptions::legacy_compat()` 将二者设为 `false` 保持向后兼容，新增 `CompileOptions::strict()` 将全部四项编译安全检查设为 `true`（并提供 `CompileOptions::new(...)` 带默认参数构造）。全部新增公共类型/函数同步在 `src/facade.mbt` 重导出。
  - **理由**：兼顾既有测试与模糊测试夹具的 100% 零破坏兼容与新工程的一键全严格编译诉求。
  - **证据**：`src/core/open_schema.mbt:140-155`、`src/facade.mbt`。
  - **被否方案**：修改 `CompileOptions::default()` 直接开启新严格标志（会破坏既有逻辑命名空间 PII 与无路径 RSM 单测）。
  - **返工后果**：低风险，由 `moon info` 与全量 `ci.sh` 直接守护。

## 4. 风险清单

| 编号 | 不确定的量 | 依赖它的决定 | 消除方式与预设分支 | 状态 |
|---|---|---|---|---|
| `R-01` | MoonBit 1.0 `pub(open) trait` 默认方法 `= _` 语法是否受当前 `moonc v1.0.0-rc1` 支持 | `D-05` | 立项期源码检索验证（`evidence/d0/exp_04_05_06.txt` 证实已在 `runtime/protocol.mbt`、`driver/traits.mbt` 使用） | 已退休 |
| `R-02` | 本机 Docker `pgvector/pgvector:pg18` 缓存是否含 `vector.control` 且可零外网启动 | `D-01` | 立项期 Docker 实测验证（`evidence/d0/exp_01_02_03.txt` 证实存在 `/usr/share/postgresql/18/extension/vector.control`） | 已退休 |
| `R-03` | `axiom-pg-test` 切换至 `pgvector/pgvector:pg18` 后，既有未装扩展库 `42704` 负控单测是否仍原样通过 | `D-01` | M-01-S1 重建容器后立刻实跑 `v2_modular_migration_contract_wbtest` 与新建扩展正向测试；c=1 验收在干净克隆实证 `pgvector/pgvector:pg18` 含 `vector.control`、默认新隔离库 `42704` 负控与 `v2_modular_migration_contract_wbtest` 6/6 双目标通过、按需 `CREATE EXTENSION IF NOT EXISTS vector` + HNSW 查询可用 | 已退休 |
| `R-04` | `MigrationManifest` 增补 `sensitivity`/`auto_create_host`/`skip_if_unsupported` 非默认字段是否引起既有 `AXIOM_Q06_SNAPSHOT` 或 manifest 哈希漂移 | `D-06`, `D-07`, `D-09` | M-02（c=3/c=4）、M-03-S1（c=5）与 M-03-S2（c=6）在干净克隆完整 `bash scripts/ci.sh` 依次实证 `sensitivity`/`auto_create_host`/`allow_implicit_cas_paths`/`skip_if_unsupported` 均默认省略序列化且 `AXIOM_Q06_SNAPSHOT` `v1_model_hash=3341b4f1603726b0f30e4f005e3418138f75c0f9b0baf4f432bfd50896feea2f` / `v2_model_hash=3979ad27ff7e6dbc9194379f349431b96a15c8905c80bce41cfc1f801410c92d` 与基线零漂移（`MC4` 负控证实总是输出字段时立即触发哈希与 JSON 断言失败） | 已退休 |
| `R-05` | `Keyed GroupBy` `auto_create_host` 在 PostgreSQL 双连接并发插入同分组新源行时是否发生主键/唯一键冲突失败或计数漂移 | `D-07` | M-03-S1 在编译期强制要求宿主连接键为 `id` 或无条件 `Entity.identity`/`UniqueConstraint`/唯一 BTree 索引覆盖，运行时通过 `ensure_record_by_key_in_tx`（`ON CONFLICT (...) DO NOTHING RETURNING *` + `FOR UPDATE` 回查）收敛；c=5 验收在干净克隆实证真实 PG（`127.0.0.1:55439`）双连接池 3 轮 × 6 并发写入 `Count`/`Summation`/`Average`/`Max`/`LatestBy` 零漂移且 native 3/3 + js 3/3 连续复跑全绿 | 已退休 |

## 5. 验收契约

### 契约 C-01（核心目标 1：并发原子性、拓扑行锁与业务事务钩子一致）

- **性质类别**：A 类（具体行为、双连接并发竞争与门禁）。
- **人口权威来源**：`scripts/ensure-pg.sh`、`src/storage/er_storage.mbt`（`update_in_tx` / `delete_in_tx`）、`src/runtime/controller.mbt`（`ActionWriteContext`）、`src/runtime/business_transaction.mbt`（`BusinessTransactionScope`）及全部对应双库测试。
- **信任基**：MoonBit 1.0 编译器、SQLite、PostgreSQL 18（`pgvector/pgvector:pg18` @ `127.0.0.1:55439`）、`bash scripts/ci.sh`。
- **未知即失败**：任何并发竞态重试耗尽、死锁未消除、事件漏触发或 `SAVEPOINT` 泄漏均判失败。
- **残余容忍**：`0`（抄自 Task 价值判断）。
- **资格化方式**：对 Lost Update、AB-BA 死锁、直接写缺失 Outbox/ScheduledTrigger、`atomic_* + update_fact` 丢失事务前基线快照四类缺陷各做先红后绿 + 负向变异控制（去掉 `ForUpdate`/`match_exp` 重验、去掉锁排序、去掉提交前 `notify_before_commit_in_tx`、去掉基线快照合并时对应回归测试必红）。
- **验收命令与预期**：
  - `bash scripts/ensure-pg.sh` -> `axiom-pg-test` 镜像为 `pgvector/pgvector:pg18`，`vector.control` 存在；
  - `moon test --target native ./src/storage ./src/runtime ./src/async_computations` 与 `NODE_PATH="$PWD/node_modules" moon test --target js ./src/storage ./src/runtime ./src/async_computations` -> 退出 0，全部新增并发/事务回归测试与既有测试 100% 通过。
- **立项真实切片运行**：
  - 基线运行 `bash scripts/ci.sh` 通过 478/478（150s）；`evidence/d0/exp_01_02_03.txt` 实证现容器缺失 `vector.control`（1/1 缺口确认）；单包 `src/core` 耗时 74–91ms。

### 契约 C-02（核心目标 2：`erase_subject` 合规擦除闭合与正交 `SecretPii` 全渠道零泄露）

- **性质类别**：A 类（具体合规擦除与全渠道脱敏行为）+ B1 类（`FieldSensitivity::SecretPii` 全仓穷尽闭合）。
- **人口权威来源**：
  - B1 人口：`src/**/*.mbt` 全部 7 个活跃子包与根包中所有 `FieldSensitivity` 匹配与使用点（立项普查见 `evidence/d0/exp_01_02_03.txt`）。
  - A 类人口：`src/core/{annotations,schema,compile,compiler_passes,open_schema}.mbt`、`src/runtime/{compliance,protocol,controller}.mbt`、`src/storage/secret_sanitize.mbt`、`src/async_computations/outbox.mbt`、`src/migration/manifest.mbt`。
- **信任基**：MoonBit 1.0 编译器（`--deny-warn` 非穷尽匹配检查）、`rg` 原始人口清单、SQLite + PostgreSQL 双库测试、`bash scripts/ci.sh`。
- **未知即失败**：任何子包漏判 `SecretPii`、任何明文子串残留于 `RuntimeError` / `_Outbox_.last_error` / 响应 / 日志、多主体擦除误伤对手方列或未回收 `ExternalBlobStore` 对象均判失败。
- **残余容忍**：`0`（抄自 Task 价值判断）。
- **资格化方式**：B1 用 `moon check --deny-warn` + `rg "FieldSensitivity::Secret"` 确认零遗漏裸等比较；A 类按先红后绿验证多主体隔离、RSM/`ExternalProcess` 列假名化、纯 `DataBased` `@pii` 编译拒绝、`ExternalBlobRef` 自动回收、新旧 `PiiErasureHook` 兼容及 `SecretPii` 拼接错误子串脱敏（移除任一修复点对应测试必红）。
- **验收命令与预期**：
  - `moon check --deny-warn --target wasm-gc ./src/core && moon test --target wasm-gc ./src/core` -> 退出 0；
  - `moon test --target native ./src/core ./src/storage ./src/runtime ./src/async_computations ./src/migration` 与对应 `--target js` -> 退出 0。
- **立项真实切片运行**：
  - `evidence/d0/exp_01_02_03.txt` 普查检出 5 处裸 `== FieldSensitivity::Secret` 与 1 处 `fail_outbox` 未脱敏 `last_error`（全仓人口计数完成，未知 0）；`src/core` 实测单位成本 91ms（wasm-gc）/ 74ms（native）。

### 契约 C-03（核心目标 3：IVM 初算、RSM CAS 封堵、方言归一化、热点消除与合入 `axiom-v2-1`）

- **性质类别**：A 类（功能、安全、性能基准与合入门禁）+ B2 类（`ERStorage` 跨方言行解码归一化全路径闭合）+ B3 类（门面重导出与 `.mbti` 零分叉）。
- **人口权威来源**：
  - B2 人口：`src/storage/*.mbt` 全部将 `SqlRow` 解码为 `Record` / `RelatedRecord` / `AggregateRow` 的路径（立项普查见 `evidence/d0/exp_04_05_06.txt`）。
  - B3 人口：`src/*/pkg.generated.mbti` 与 `src/facade.mbt`。
  - A 类人口：`src/runtime/scheduler.mbt`、`src/computations/{agg_common,extremum,record_state_machine}.mbt`、`src/core/{schema,compile,open_schema,annotations}.mbt`、`src/storage/{er_storage,sql_compiler,managed_indexes}.mbt`、`src/migration/{manifest,ddl_executor}.mbt` 与 `origin/axiom-v2-1` 合入树。
- **信任基**：MoonBit 1.0 工具链、SQLite + PostgreSQL（`127.0.0.1:55439`）、`bash scripts/ci.sh`、`gh pr` 合并后的 `origin/axiom-v2-1` 干净克隆。
- **未知即失败**：任何解码路径返回跨方言不一致 `SqlValue`、任何 RSM 缺路径值静默放行、45+ 实体基准未消除 `O(N^2)` 或 250+ 行 `create_facts_batch` 未达毫秒级、或 `bash scripts/ci.sh` 任一步骤失败均判失败。
- **残余容忍**：`0`（抄自 Task 价值判断）。
- **资格化方式**：
  - 非空默认值初算、`auto_create_host`、RSM 缺失/Null 路径拒绝、等价 `CustomPropertyTypeDesc` 去重、索引降级开关（及默认关闭严格负控）均做先红后绿 + 负控验证；
  - 性能基准对比实测耗时（45+ 实体重复调用 `build_migration_manifest` + `EntityToTableMap::from_schema` 单次毫秒级；250+ 行 `create_facts_batch` 单事务毫秒级）；
  - 最终在 `origin/axiom-v2-1` 干净克隆上运行完整 `bash scripts/ci.sh` 退出 0。
- **验收命令与预期**：
  - `bash scripts/ci.sh` -> 退出 0（`wasm-gc`、`native`、`js` 全量零失败零警告零 `.mbti` 分叉）；
  - `git fetch origin && git merge-base --is-ancestor HEAD origin/axiom-v2-1` -> 退出 0。
- **立项真实切片运行**：
  - `evidence/d0/exp_04_05_06.txt` 检出 B2 全部 33 处行解码/记录构造点与 4 处 `is_derived_field`/`derived_fields` 热点调用；基线全仓 `bash scripts/ci.sh` 实测 150s（478/478 通过）。

## 6. 圈计划

| 里程碑 | 状态 | 覆盖要求 | 前置 | 退休风险 | 进度量 | 估算圈数 |
|---|---|---|---|---|---|---|
| `M-01` | 已完成 | `REQ-01`, `REQ-02`, `REQ-03`, `REQ-04` | 无 | `R-03` | 剩余未闭合编号要求数（down: 11 -> 7） | 2 |
| `M-02` | 已完成 | `REQ-05`, `REQ-06` | `M-01` | `R-04`（部分） | 剩余未闭合编号要求数（down: 7 -> 5） | 2 |
| `M-03` | 已完成 | `REQ-07`, `REQ-08`, `REQ-09` | `M-02` | `R-04`, `R-05` | 剩余未闭合编号要求数（down: 5 -> 2） | 2 |
| `M-04` | 待审 | `REQ-10`, `REQ-11` | `M-03` | 全部已退休 | 剩余未闭合编号要求数（down: 2 -> 0） | 1 |

### M-01（竖切）：PG 并发原子性、拓扑行锁、`pgvector` 容器升级与 `BusinessTransactionScope` 钩子一致性
- **可观察结果**：本地 `axiom-pg-test` 自动切换至 `pgvector/pgvector:pg18`（保留未装扩展 `42704` 负控，按需 `CREATE EXTENSION vector` 可用）；PG `READ COMMITTED` 下非盲 `update_in_tx`/`delete_in_tx` 零 Lost Update；`ActionWriteContext`/`BusinessTransactionScope` 支持行锁读取与无死锁拓扑有序 `lock_records`；`BusinessTransactionScope` 直接写事实/关系原子触发提交前钩子且精确裁剪回滚 `SAVEPOINT` 事件，同事务 `atomic_* + update_fact` 保留事务前真实基线快照。
- **验收命令**：`bash scripts/ensure-pg.sh && moon check --deny-warn --target native && moon check --deny-warn --target js && moon test --target native ./src/storage ./src/runtime ./src/async_computations ./src/migration && NODE_PATH="$PWD/node_modules" moon test --target js ./src/storage ./src/runtime ./src/async_computations`（标 `待审` 时跑完整 `bash scripts/ci.sh`）。
- **量反映不了的完成条件**：`R-03` 实证退休（新库不预装 `vector` 且 `42704` 负控通过）；先红后绿与负控证据齐全。
- **初始步划分**：
  - **M-01-S1**：实现 `REQ-01`（`ensure-pg.sh`）、`REQ-02`（`update_in_tx`/`delete_in_tx` `ForUpdate` + `match_exp` 重验）与 `REQ-03`（`find_one`/`find_records` `for_update?`/`lock_mode?` + `lock_records`），补齐双库双目标并发 Lost Update 与 AB-BA 死锁先红后绿回归，实证退休 `R-03`。
  - **M-01-S2**：实现 `REQ-04`（`BusinessTransactionScope` 直接写事件累积、`SAVEPOINT` 裁剪、提交前 `notify_before_commit_in_tx` 与同事务 `atomic_* + update_fact` 基线快照合并），补齐双库双目标回归测试（含 `OutboxSpec` / `ExternalProcessSpec` / `ScheduledTriggerSpec`），运行 `bash scripts/ci.sh` 并标 `M-01` `待审`。

### M-02：`erase_subject` 合规擦除三缺陷修复与正交 `SecretPii` 全渠道零泄露
- **可观察结果**：`FieldSensitivity::SecretPii` 在全仓 B1 人口穷尽闭合（含 Pass 4、Outbox、`MigrationManifest` 非默认编码与全渠道非空子串脱敏含 `RuntimeError` 与 `_Outbox_.last_error`）；`erase_subject` 按 `(record_name, subject_key_path)` 精确隔离多主体行、`Pseudonymize` 可覆写 RSM/`ExternalProcess` 列（编译期无条件拒绝纯 `DataBased` 派生列 `@pii` + `CompileOptions::enforce_pii_subject_entities`）、自动提取回收 `ExternalBlobRef` 并经 `PiiErasureHook` 增量默认兼容钩子透传上下文。
- **验收命令**：`moon check --deny-warn --target wasm-gc ./src/core && moon test --target wasm-gc ./src/core && moon test --target native ./src/core ./src/storage ./src/runtime ./src/async_computations ./src/migration && NODE_PATH="$PWD/node_modules" moon test --target js ./src/core ./src/storage ./src/runtime ./src/async_computations ./src/migration`（标 `待审` 时跑完整 `bash scripts/ci.sh`）。
- **量反映不了的完成条件**：B1 全仓零遗漏普查核对通过；既有 5 参数 `PiiErasureHook` 测试零修改通过；既有 `MigrationManifest` 哈希测试零漂移。
- **初始步划分**：
  - **M-02-S1**：实现 `REQ-06` + `REQ-05` 编译期部分（`FieldSensitivity::SecretPii` 全仓闭合、非空子串脱敏贯通 `RuntimeError` 与 `_Outbox_.last_error`、`MigrationManifest` 非默认编码、纯 `DataBased` 派生列 `@pii` 编译拒绝、`CompileOptions::enforce_pii_subject_entities` 与 `CompileOptions::strict()`），补齐全渠道零泄露与编译负控回归。
  - **M-02-S2**：实现 `REQ-05` 运行时部分（`(record_name, subject_key_path)` 分桶隔离、`Pseudonymize` 覆写 RSM/`ExternalProcess` 列、`ExternalBlobRef` 提取与提交后自动回收、`PiiErasureHook::on_erase_subject_with_context` 增量默认兼容钩子），补齐双库双目标回归，运行 `bash scripts/ci.sh` 并标 `M-02` `待审`。

### M-03：IVM 初算、RSM 乐观锁封堵、热点消除、批量写入、跨方言归一化与索引优雅降级
- **可观察结果**：非空默认值 `DataBased` 派生列新建宿主正确初算；`Keyed GroupBy` 支持可选 `auto_create_host` 并发幂等建宿主；`RecordStateMachine` 封堵缺失/Null 路径自比较漏洞并支持 `CompileOptions::enforce_explicit_rsm_cas_paths`；`derived_fields` 编译期缓存消除 45+ 实体 `O(N^2)` 热点；`create_facts_batch` 单事务 250+ 行毫秒级完成；`ERStorage` B2 跨方言行解码全路径归一化；等价 `CustomPropertyTypeDesc` 幂等合并；索引降级开关在 SQLite 安全跳过 `Hnsw`/`Gin` 且默认关闭时保留既有 `Unsupported` 严格负控。
- **验收命令**：完整 `bash scripts/ci.sh`（含性能基准输出与 B2 解码差分测试）。
- **量反映不了的完成条件**：`R-04`、`R-05` 实证退休；性能基准满足价值判断（45+ 实体消除 `O(N^2)`、250+ 行批量插毫秒级）；B2 全路径普查无遗漏。
- **初始步划分**：
  - **M-03-S1**：实现 `REQ-07`（非空默认值初算 + `Keyed GroupBy` `auto_create_host` 与并发幂等测试 + `MigrationManifest` 同步）与 `REQ-08`（RSM 乐观锁缺失/Null 路径封堵 + `CompileOptions::enforce_explicit_rsm_cas_paths` + 豁免标注），补齐双库双目标先红后绿与负控测试，实证退休 `R-05`。
  - **M-03-S2**：实现 `REQ-09`（`derived_fields` 编译期缓存 + 45+ 实体基准、`create_facts_batch` + 250+ 行基准、`ERStorage` B2 跨方言行解码归一化、等价 `CustomPropertyTypeDesc` 去重合并、`IndexSpec`/`ControllerConfig` 不支持索引优雅降级开关及默认严格负控），运行 `bash scripts/ci.sh` 并标 `M-03` `待审`。

### M-04：门面闭合、全仓最终门禁与合入 `axiom-v2-1`
- **可观察结果**：所有新增公开类型/函数在 `src/facade.mbt` 重导出并经 `src/facade_test.mbt` 验证；`moon info && moon fmt` 零 `.mbti` 漂移与分叉；分支合并最新 `origin/axiom-v2-1` 并全绿通过 `bash scripts/ci.sh` 后，经 `gh pr create --base axiom-v2-1 --fill` 与 `gh pr merge --merge` 合入 `origin/axiom-v2-1`；验收者在 `origin/axiom-v2-1` 干净克隆上复验 `bash scripts/ci.sh` 全绿。
- **验收命令**：在 `origin/axiom-v2-1` 干净克隆上运行 `bash scripts/ci.sh` 并验证 `git merge-base --is-ancestor` 与 `gh pr view` 目标基分支为 `axiom-v2-1`（绝非 `main`）。
- **量反映不了的完成条件**：B3 门面与 `.mbti` 零分叉；零架构红线违规（无 `NestedDispatch`、无 Perceus 环、无外部目录改动、未触碰 `main`）。
- **初始步划分**：
  - **M-04-S1**：核对并补齐 `src/facade.mbt` 与 `src/facade_test.mbt`，执行 `moon info && moon fmt`、`git fetch origin && git merge --no-edit origin/axiom-v2-1`、`bash scripts/ci.sh`，确认全绿后 `git push origin axiom-v21-engine-correctness-and-compliance`，创建并合并指向 `--base axiom-v2-1` 的 PR，标 `M-04` `待审`。

## 7. 估算与硬预算

- **圈数估算（`C = 8`）**：
  - 依据：共 7 个清晰垂直切片实现步（`M-01` 2 步、`M-02` 2 步、`M-03` 2 步、`M-04` 1 步），每步 1 圈验收，预留 1 圈局部返工缓冲，故初始 `C = 8`。
  - 单位成本假设（暂无本项目历史编排总结实测值，基于立项期实测命令时间推导）：单包增量测试 < 15s，完整 `bash scripts/ci.sh` 实测 150s（2.5 分钟）；预计每步工作者 8–15 分钟、每圈验收者 4–8 分钟。下一次核对点：`M-01-S1` 首次验收后按实测墙钟校准。
- **硬预算**：
  - 外部付费预算：`USD 0`（来源：队列文档「各项共同约定」与 Q-01 价值判断；当前已用量：`USD 0`）。
  - 严禁外网 Docker 拉取与付费 API 调用。
