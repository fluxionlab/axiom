# `DefaultValueSpec::NowMs` 在建行路径上不生效：缺省键存 NULL，非空列报 `NotNullViolation`

```escaped-defect
issue: #24
tier: full
mechanism: ddl-generation
module: runtime, async_computations, migration
lanes: facade-e2e, pg, wbtest
status: closed
fix-commit: 556afca
```

## Escaped defect

- 症状：属性声明 `default_value=Some(DefaultValueSpec::NowMs)`，建行时调用方不提供该键。运行时的任何建行路径都不填时钟值：
  - 列可空时存 NULL；
  - 列非空时插入报 `NotNullViolation`，整次写入回滚；
  - `RecordStateMachine` 的 `initial_state_rules` 读到的是 NULL，引用该列的 `CheckConstraint` 按 NULL 判定（SQL 三值逻辑下放行）。

  该默认值此前唯一成文、实现的语义是迁移回填已有行。
- 证据：
  - 任务开始前在基线上执行的探针（`docs/axiom-honoured-declarations/evidence/d0/probe/run.log`）与红测试（`docs/axiom-honoured-declarations/evidence/d1/red/d1_red_slice_test.mbt`）：处理器内 `create_fact` 得到 `Some(Null) != Some(Int(5000))`。
  - `src/now_ms_default_insert_paths_test.mbt` 在修复前提交 `938290b` 上 36/36 失败，native 与 js 相同（`docs/axiom-honoured-declarations/evidence/cycle-8/red-nowms-full-{native,js}.txt`）：
    - 32 个失败在第一条断言，缺省键的行存 NULL，如 `"h-batch-1=NULL;h-batch-2=NULL;h-batch-explicit=42;h-default=NULL;..."`；
    - 规则与检查约束的两个变体也失败在第一条断言，得到 `"o-default=NULL:open;..."`，即规则没有看到时钟值；
    - 交互事件行的两个变体（时钟列非空）在第一次派发时报 `NOT NULL constraint failed: NmdPingEvent.received_at`（PostgreSQL 为 `null value in column "received_at" of relation "NmdPingEvent" violates not-null constraint`）。
- 层：runtime。存储层只为 `Literal` 生成列默认值（`src/storage/table_map.mbt` 的 `default_sql_value_for_property` 对其它规格返回 `None`），存储层没有时钟，也不应有。时钟是运行时端口，运行时的建行入口是唯一能取得写入时钟值的位置。
- 根因（机制，而不是看得见的失败）：列默认值的解析只有两处实现。表列映射为 `Literal` 生成插入时默认值；迁移回填为 `Literal` 与 `NowMs` 填充已有行。新行上的 `NowMs` 没有任何实现。表列映射把 `NowMs` 当作「没有默认值」：可空列存 NULL，非空列进入「必填」（合并实体的输入还进入 `required_properties`），插入失败。
- `mechanism` 取 `ddl-generation`：缺陷在于列默认值的映射，属词表中「表列映射」一类。修复不在存储层的表列映射里，而在运行时的建行入口：存储层没有时钟。所以 `module` 取 `runtime`；异步返回路径与迁移重建的时钟取值分别在 `async_computations` 与 `migration` 中修复，一并列入。按 `mechanism: ddl-generation` 检索台账，只有本条。
- 最近的现有测试（路径；没有则写「无」和应负责的 lane）：
  - `src/migration/v2_set_backfill_and_keyset_resume_wbtest.mbt` 的 `Set-based SQL backfill for Literal (Decimal) & NowMs fact defaults + downstream parity (SQLite + PG)`：只覆盖迁移回填已有行，不经运行时建行；
  - `src/storage/v21_cross_dialect_decode_and_batch_test.mbt` 的 `ERStorage create_batch enforces constraints, defaults, blobs, views, and identity (SQLite & Postgres)`：只覆盖 `Literal` 默认值；
  - `src/computations/v21_ivm_auto_host_and_rsm_cas_test.mbt` 的 `v2.1 DataBased derived property with non-null default_value computes full on new host (SQLite & Postgres)`：只覆盖 `Literal` 默认值；
  - 应负责的 lane：facade-e2e + pg（建行路径分布在 runtime 与 computations，需要根包）。
- 逃逸证明（escape-proof 命令与结果）：上述三个测试在修复前提交 `938290b` 上原样运行，全部 `ESCAPE-PROOF: green`（`docs/axiom-honoured-declarations/evidence/cycle-8/escape-nearest-tests-pre-fix.txt`）。修复后 native 全套中没有任何既有测试的结果改变。这只说明没有既有断言观察运行时新行上 `NowMs` 列的取值，不说明没有既有测试向带 `NowMs` 列的记录建行。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：默认值的测试机制正常，断言值、双方言。缺的是 `DefaultValueSpec` 这一维度：插入路径的测试只枚举了 `Literal`，`NowMs` 只在迁移回填上有测试。
- 要补的覆盖（层、推导方法、目标文件）：
  - facade-e2e + pg：`src/now_ms_default_insert_paths_test.mbt`。
    - 成员由「`src/storage` 之外对存储层建行 API 的全部调用点」派生，见下表，即运行时建行入口的全部调用点。
    - 每组 × {SQLite, PostgreSQL}，native 与 js。
    - 每组第一条断言含缺省键的行，修复前必红。同一断言还覆盖显式值与显式 Null 保持原样（调用方无法给值的路径除外，见下表）。
    - 时钟取值的断言：
      - 处理器与事务审计中途推进时钟，行仍取派发的 `now_ms`；
      - 业务事务与存储事务中途推进时钟，行仍取事务开始时的读数。这包括作用域自身写入的行、这些写入触发的计算建出的行、业务事务提交时第 1 阶段钩子波次中计算建出的行，以及业务事务提交时事务审计回调写入的行；业务事务内的派发仍取该次派发的 `now_ms`；
      - 应用异步返回时，回调写入的行与其变更传播中计算建出的行取同一个值；
      - `Controller` 直接写入每次调用取各自事务开始时的读数，同一批量的行取同一个值。
    - 另有三组：
      - `initial_state_rules` 与 `CheckConstraint` 看到时钟值，单行与批量各一次；
      - 合并实体的具体输入取 `common_properties` 上的声明，输入自身声明同名属性但不带默认值时仍取；
      - 合并关系的具体输入取 `common_properties` 上的声明。
  - facade-e2e + pg：`src/now_ms_migration_rebuild_test.mbt`。一个迁移事务内重建两个数据轨 `Transform` 目标、各两行，回调中推进时钟；断言四行取同一个值，即该事务开始时的读数。
  - wbtest + pg：`src/runtime/row_insert_clock_default_wbtest.mbt`。
    - 入口的按键 upsert 在已有键上不改写时钟列，调用方显式给出的时钟列（含显式 Null）照写；
    - 按键 ensure 在已有键上原样返回；
    - 入口不修改调用方的字段映射。
- 类别普查（修复后；B）。

  `DefaultValueSpec` 的变体（权威登记处：`src/core/pkg.generated.mbti`）：

  | 变体 | 新行上由谁解析 | 覆盖 |
  |---|---|---|
  | `Literal` | 存储层表列映射，每次插入 | covered（既有：上述存储层与计算层测试） |
  | `NowMs` | 运行时建行入口（本修复） | covered（本条） |
  | `NamedGenerator` | 不在新行上解析，只由迁移回填 | 不在本任务范围（Task 范围判定：`NamedGenerator` 不在本任务内） |

  建行路径。人口：`src/storage` 之外非测试代码中对存储层建行 API 的调用点，检索命令同 `docs/axiom-honoured-declarations/evidence/d1/slice-report.md` B2。
  - 修复后检索结果仍是入口内部 5 处（`src/runtime/row_insert.mbt`，每种形态一处）。
  - 入口的 20 处调用点全部传入时钟值（`docs/axiom-honoured-declarations/evidence/cycle-8/b2-population.txt`，在 `4dc835f` 上重算）。
  - 时钟值是每种入口形态的必填参数，新增调用点不传值就编译不过。

  | 调用点（所在函数） | 入口形态 | 时钟值 | 覆盖（`src/now_ms_default_insert_paths_test.mbt` 中的组） |
  |---|---|---|---|
  | `ActionWriteContext::create_fact` / `create_facts_batch` / `create_relation` | 单行 / 批量 / 关系 | 派发的 `now_ms` | action handler create_fact, batch and relation |
  | `Controller::dispatch` 交互事件行 | 单行 | 派发的 `now_ms` | interaction event row of a dedicated event entity（运行时自行构造该行，调用方无法给值，只断言缺省键） |
  | `Controller::dispatch_event_source` | 单行 | 该次派发的 `now_ms` | dispatch_event_source row |
  | `Controller::create_fact` / `create_facts_batch` / `create_relation` | 单行 / 批量 / 关系 | 事务开始时的读数 | Controller create_fact, batch and relation |
  | `Controller::create_facts_batch`（空数组分支） | 批量 | 读数（不插入行） | 不适用 |
  | `BusinessTransactionScope::create_fact` / `create_facts_batch` / `create_relation` | 单行 / 批量 / 关系 | 事务开始时的读数 | business transaction create_fact, batch and relation |
  | `StorageTransactionScope::create_fact` / `create_facts_batch` | 单行 / 批量 | 事务开始时的读数 | storage transaction create_fact and batch |
  | `TransactionalAuditContext::create_fact` / `create_facts_batch` | 单行 / 批量 | 审计上下文的插入时钟：派发内为本次派发的 `now_ms`；业务事务提交时为事务开始时的读数 | transactional audit create_fact and batch；dispatch rows and commit-time audit rows of a business transaction |
  | `ComputationContext::create_owned_entity` | 单行 | 计算上下文的插入时钟：等于其 `now_ms`，业务事务与存储事务作用域写入的传播及业务事务提交时的第 1 阶段波次中为事务开始时的读数 | EventTrack Transform rows；commit-time phase 1 wave of a business transaction；async return and its propagation |
  | `ComputationContext::upsert_owned_entity_by_key` | 按键 upsert | 同上 | KeyedProjection rows；computation rows inside business and storage transactions；冲突分支见白盒测试 |
  | `ComputationContext::create_owned_relation` | 关系 | 同上 | relation link inserted by a Transform |
  | `ComputationContext::ensure_group_host_by_key` | 按键 ensure | 同上 | auto-created group host（宿主行只由连接键构造，调用方无法给值，只断言缺省键与已有宿主不变） |

  后来的改动（写面收口任务 M-06）：`TransactionalAuditContext` 的两个写方法在 `29a0dd0` 删除，`StorageTransactionScope` 在 `1c2326a` 删除，这两行不再有对象。测试组随之变化：
  - 删除：transactional audit create_fact and batch、business transaction create_fact, batch and relation、storage transaction create_fact and batch。
  - 改名：dispatch rows and commit-time audit rows of a business transaction 改为 dispatch rows of a business transaction；computation rows inside business and storage transactions 改为 computation rows of dispatches inside a business transaction；commit-time phase 1 wave of a business transaction 改为 phase 1 wave of a dispatch inside a business transaction。后两组改为断言派发的时刻。
  - `BusinessTransactionScope` 的直写方法还在。它们「取事务开始时的读数」这一规则（含它们的传播与提交时的第 1 阶段波次）从 `1c2326a` 起没有测试，直到同一任务删除这些方法。

  计算与审计回调读到的时间（`ComputationContext.now_ms`、`TransactionalAuditContext::now_ms()`）不变。插入时钟是这两个上下文的私有字段，只用于它们建行时的 `NowMs` 列。例外有两处：
  - 应用异步返回：其变更传播改用异步返回上下文的读数，传播中的计算读到的 `now_ms` 也随之是这个值，此前是传播时另读的一次。
  - 迁移重建（`556afca` 起）：同一个迁移事务中重建的计算读到的 `now_ms` 是该事务开始时的读数，此前每个重建条目各读一次。

  时钟读数的来源。
  - 人口按调用关系从 `src/**` 全部非测试代码派生，不按包选取：
    - `ComputationContext` 的全部构造函数；
    - `Controller::propagate_mutations_in_tx` / `propagate_mutations_with_phase1_in_tx` 与 `Scheduler` 的传播、初始化函数；
    - `Controller` 与作用域的写入 API，即入口的 20 处调用点。
  - 检索命令、输出与逐点归类在 `docs/axiom-honoured-declarations/evidence/cycle-9/clock-population.txt`。每处都归为「该事务内唯一」或「不经入口建行」，没有未知。
  - 最初的普查只取了三个包，漏掉 `src/migration` 中 `ComputationContext::new` 的 3 个调用方。迁移重建事务内每个条目各读一次时钟（修复后的验收中发现）。`556afca` 修复了这一处。

  按事务的发起方汇总：

  | 发起方 | 读数 | 一个事务内只有一个值 |
  |---|---|---|
  | 交互派发（含业务事务内的派发、派发内的擦除与事务审计）、`dispatch_event_source` | 本次派发的 `now_ms`，在重试循环之外读一次 | 是 |
  | `Controller` 直接写入（建行、更新、删除） | 开事务前读一次 | 是 |
  | 业务事务、存储事务 | 建作用域时读一次 | 是（`4dc835f` 起） |
  | `Controller::setup` / `setup_with_mode` 的计算初始化、`recompute_time_dependent` | 开事务前读一次 | 是 |
  | `maintain_entity_retention` | 调用方给出，或整次维护开始时读一次；各批次事务共用 | 是。读数早于后续批次事务的开始 |
  | `erase_subject` | 开事务前读一次，重试沿用 | 是 |
  | 应用异步返回（`AsyncComputationEngine::handle_async_return`） | 事务内建上下文时读一次 | 是（`2d2abad` 起；此前传播时另读一次） |
  | 异步任务清理 | 传播时读一次；清理回调的上下文没有经入口建行的方法 | 是 |
  | 外部流程结算（`external_process.mbt:1598` 自行开事务） | 调用方给出，或结算开始时读一次，传给 `propagate_mutations_with_phase1_in_tx` | 是 |
  | 定时触发执行（`scheduled_trigger.mbt:2700`、`3590`、`4001`、`4212` 各自开事务） | 调用方给出，或一次排空开始时读一次，传给传播；派发型触发的派发是 `Controller::dispatch` 自己的事务 | 是。读数早于后续触发事务的开始 |
  | 迁移的原子事务（`migrate.mbt` 第 2–4 阶段）与破坏性审计的试运行事务 | 开事务时读一次，传给 `run_migration_recomputations_in_tx`，每个重建条目的上下文都用它 | 是（`556afca` 起；此前每个条目各读一次） |
  | 迁移的分批短事务（`keyset_batch.mbt:1582`、`:1678`） | 每个短事务建一个上下文，读一次 | 是 |
  | 有序号预留（`computations/scoped_sequence.mbt`） | 建上下文时读一次 | 不经入口建行 |
  | 其余读数：迁移回填已有行、迁移锁心跳与运行状态、`_Outbox_` 与托管工作者、幂等记录、提交后处理器与副作用上下文、定时触发的租约回收 / 取消 / 终态清理、外部流程超时载荷 | 各自读一次 | 不经入口建行：改写已有行或写框架内部表，或在提交之后经 `Controller` 写入 API 另开事务 |

  人口之外的建行与 RSM 初值的台账（`2026-12-20-rsm-initial-state-on-insert-paths.md`）相同：
  - `src/async_computations` 与 `src/migration` 直写的 `INSERT` 写框架内部表、影子表与字典表，不是 schema 声明的新行；
  - 存储层隐式建关系只经内联外键列，内联外键关系没有属性列，没有可带默认值的列。
  - 直接调用 `ERStorage` 建行不解析 `NowMs`：存储层没有时钟。这一点写在 `DefaultValueSpec` 的文档注释中。

  同一规则（`NowMs` 解析为时钟值）的实现处（「第二写者」核查）：

  | 实现处 | 作用对象 | 时钟 | 属性声明的查找 |
  |---|---|---|---|
  | `src/runtime/row_insert.mbt` 的 `resolve_clock_defaults` / `clock_default_properties` | 新插入的行 | 写入的时钟值（见上表） | 与存储层取 `Literal` 默认值的规则一致：先看记录自身的 `declared_properties()`，合并输入再看同一物理表的合并记录；不带默认值的声明不作决定 |
  | `src/migration/set_backfill.mbt` 集合回填 | 迁移时的已有行 | 迁移时钟 | `find_schema_property_def`（记录自身的 `declared_properties()`） |
  | `src/migration/recompute_executor.mbt` 按键分批回填 | 迁移时的已有行 | 迁移时钟 | 同上 |

  三处作用于不相交的行集，不是同一事实的副本，取值规则不同（写入时钟与迁移时钟），所以不合并为一个写者。迁移回填的现有行为按 Task 不变。两处迁移实现对合并输入只看记录自身的声明，与新行的解析不同，属迁移范围内的既有行为，本任务不改。
- red-first 证明（修复后；命令与结果）：
  - `bash scripts/escape-proof.sh --target {native,js} src 938290b 'NowMs default on insert paths*'`：两个目标都是 `ESCAPE-PROOF: red [test-failure]`，36/36 失败（`docs/axiom-honoured-declarations/evidence/cycle-8/red-nowms-{native,js}.txt`）。失败逐个归因在 `red-nowms-full-{native,js}.txt`。
  - 事务内一个值的三组在第一个修复提交 `37243a7` 上：`bash scripts/escape-proof.sh --target {native,js} src 37243a7 'NowMs default on insert paths: {computation rows inside business and storage transactions,dispatch rows and commit-time audit rows of a business transaction,commit-time phase 1 wave of a business transaction}*'`，两个目标都是 `ESCAPE-PROOF: red [test-failure]`，6/6 失败，值为事务中途的读数（`red-nowms-tx-clock-{native,js}.txt`）。
  - 异步返回组在第二个修复提交 `4dc835f` 上：`bash scripts/escape-proof.sh --target {native,js} src 4dc835f 'NowMs default on insert paths: async return and its propagation*'`，两个目标都是 `ESCAPE-PROOF: red [test-failure]`，2/2 失败，传播中建出的行取传播时另读的值（`red-nowms-async-return-{native,js}.txt`）。
  - 在修复提交 `2d2abad` 上同一过滤器为 `ESCAPE-PROOF: green`，36/36（`green-nowms-{native,js}.txt`）。
  - 迁移重建组以返工前的提交 `19cbbdf` 为参照：`bash scripts/escape-proof.sh --target {native,js} src 19cbbdf 'NowMs on rows rebuilt in one migration transaction*'`。两个目标都是 `ESCAPE-PROOF: red [test-failure]`，2/2 失败，落在取值断言上：`"NmrFirst:a=30000;NmrFirst:b=30000;NmrSecond:a=30200;NmrSecond:b=30200"`，期望四行都是 `30000`（`docs/axiom-honoured-declarations/evidence/cycle-9/red-migration-rebuild-{native,js}.txt`）。在 `556afca` 上为 `ESCAPE-PROOF: green`，2/2（`green-migration-rebuild-{native,js}.txt`）。
  - 白盒测试用到修复才引入的入口参数，不做 red-first。它与根包测试的判别力由单点变异给出。第一组变异做在 `37243a7` 的树上（`docs/axiom-honoured-declarations/evidence/cycle-8/mutation-nowms.txt`）：
    - 事务作用域改为逐次读时钟：业务事务、存储事务两组失败；
    - 按键 upsert 入口把解析值混进调用方字段：两个白盒测试失败；
    - 先求状态机初值再解析时钟默认值：规则组失败；
    - 显式 Null 被时钟值替换：显式 Null 断言所在的 20 个测试失败；
    - 合并输入不看同一物理表的合并声明：合并组失败。
  - 第二组变异做在 `4dc835f` 修订前的树上，与 `4dc835f` 只差测试文件中一处 `Ref::new` 写法（`mutation-nowms-tx-clock.txt`）。每处变异恰使对应的一组失败（sqlite 与 pg 各一）：
    - 作用域写入的传播不传插入时钟：事务内计算建行组；
    - 业务事务提交时的审计不传插入时钟：业务事务审计组；
    - 业务事务提交时的第 1 阶段波次不传插入时钟：第 1 阶段组；
    - 不带默认值的声明也作决定：合并实体组；
    - 合并关系分支停用：合并关系组；
    - 批量先求状态机初值再解析时钟默认值：规则组的批量断言。
  - 第三组变异做在 `2d2abad` 的工作树上（`mutation-nowms-async-return.txt`）：
    - 异步返回的传播不传上下文的读数：异步返回组失败；
    - 业务事务内的派发改取事务开始时的读数：派发与提交时审计组失败。
- 最小 schema 复现（下游报告时必填）：不适用。本缺陷由本仓库的最小 schema 探针发现。
- 依赖缺陷（仅 C2）：不适用。

## 修复

- runtime：`src/runtime/row_insert.mbt` 的五种入口形态都增加必填参数 `now_ms`。
  - 解析次序：时钟默认值 → RSM 初始状态与初始版本 → 存储层插入（存储层在插入前校验 `CheckConstraint`）。
  - `resolve_clock_defaults` 只填调用方缺的键，不修改调用方的映射。
  - 解析出的时钟值与 RSM 初值一样是仅插入值：按键 upsert 经存储层的仅插入字段传入，不进入已有行的更新。
- 时钟值的来源：
  - 处理器上下文、交互事件行、事件源行、派发内的事务审计上下文：本次派发的时钟值；
  - 计算上下文：私有字段 `insert_clock_ms`，默认等于它的 `now_ms`；
  - `Controller` 直接写入：开事务前的那次读数，同一调用内的计算也用它；
  - `BusinessTransactionScope` 与 `StorageTransactionScope`：在事务内建作用域时读一次时钟，存为私有字段 `tx_started_at_ms`。用到它的有：
    - 作用域自身的写入调用；
    - 这些写入的传播（经包内私有的 `Scheduler::propagate_with_insert_clock`）；
    - 业务事务提交时的第 1 阶段波次；
    - 业务事务提交时的事务审计上下文（私有字段 `insert_clock_ms`）。
  - 事务内的派发仍取本次派发的 `now_ms`。
- migration：迁移重建的执行器接收调用方开事务时的时钟读数（包内私有函数 `run_migration_recomputations_in_tx` 新增参数），不再每个条目各读一次。
- async_computations：应用异步返回时，变更传播传入异步返回上下文的读数（`Controller::propagate_mutations_in_tx` 新增可选参数 `now_ms`，与 `propagate_mutations_with_phase1_in_tx` 一致）。
- 修复分四个提交：
  - `37243a7` 让入口解析 `NowMs`，并给全部 20 处调用点接上时钟值；
  - `4dc835f` 把业务事务与存储事务中由计算、提交时第 1 阶段波次和提交时审计写入的行也统一为事务开始时的读数，并把合并记录的声明查找改为与存储层相同的规则；
  - `2d2abad` 让应用异步返回的事务只取一个值；
  - `556afca` 让迁移重建的事务只取一个值：调用方开事务时读一次时钟，传给 `run_migration_recomputations_in_tx`，每个条目的上下文都用它。该事务中重建的计算读到的 `now_ms` 随之是同一个值。迁移回填已有行不变。

  元数据块的 `fix-commit` 取最后一个。
- core：`DefaultValueSpec` 的文档注释写明三种变体各由谁、对哪些行解析。直接调用 `ERStorage` 不解析 `NowMs`。
- 接口：`src/runtime/pkg.generated.mbti` 一行变化，`Controller::propagate_mutations_in_tx` 末尾增加可选参数 `now_ms? : Int64?`，既有调用点不变。入口函数、`Scheduler::propagate_with_insert_clock` 与新字段都是包内私有。
