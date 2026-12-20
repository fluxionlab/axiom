# `DefaultValueSpec::NowMs` 在建行路径上不生效：缺省键存 NULL，非空列报 `NotNullViolation`

```escaped-defect
issue: #24
tier: full
mechanism: ddl-generation
module: runtime
lanes: facade-e2e, pg, wbtest
status: closed
fix-commit: 37243a7
```

## Escaped defect

- 症状：属性声明 `default_value=Some(DefaultValueSpec::NowMs)`，建行时调用方不提供该键。运行时的任何建行路径都不填时钟值：
  - 列可空时存 NULL；
  - 列非空时插入报 `NotNullViolation`，整次写入回滚；
  - `RecordStateMachine` 的 `initial_state_rules` 读到的是 NULL，引用该列的 `CheckConstraint` 按 NULL 判定（SQL 三值逻辑下放行）。

  该默认值此前唯一成文、实现的语义是迁移回填已有行。
- 证据：
  - 立项探针 H5（`docs/axiom-honoured-declarations/evidence/d0/probe/run.log`）与立项红测试成员 4（`docs/axiom-honoured-declarations/evidence/d1/red/d1_red_slice_test.mbt`）：处理器内 `create_fact` 得到 `Some(Null) != Some(Int(5000))`。
  - `src/now_ms_default_insert_paths_test.mbt` 在修复前提交 `938290b` 上 26/26 失败，native 与 js 相同（`docs/axiom-honoured-declarations/evidence/cycle-8/red-nowms-full-{native,js}.txt`）：
    - 22 个失败在第一条断言，缺省键的行存 NULL，如 `"h-batch-1=NULL;h-batch-2=NULL;h-batch-explicit=42;h-default=NULL;..."`；
    - 规则与检查约束的两个变体也失败在第一条断言，得到 `"o-default=NULL:open;..."`，即规则没有看到时钟值；
    - 交互事件行的两个变体（时钟列非空）在第一次派发时报 `NOT NULL constraint failed: NmdPingEvent.received_at`（PostgreSQL 为 `null value in column "received_at" of relation "NmdPingEvent" violates not-null constraint`）。
- 层：runtime。存储层只为 `Literal` 生成列默认值（`src/storage/table_map.mbt` 的 `default_sql_value_for_property` 对其它规格返回 `None`），存储层没有时钟，也不应有（设计 D-06）。时钟是运行时端口，运行时的建行入口是唯一能取得写入时钟值的位置。
- 根因（机制，而不是看得见的失败）：列默认值的解析只有两处实现。表列映射为 `Literal` 生成插入时默认值；迁移回填为 `Literal` 与 `NowMs` 填充已有行。新行上的 `NowMs` 没有任何实现。表列映射把 `NowMs` 当作「没有默认值」：可空列存 NULL，非空列进入「必填」（合并实体的输入还进入 `required_properties`），插入失败。
- 最近的现有测试（路径；没有则写「无」和应负责的 lane）：
  - `src/migration/v2_set_backfill_and_keyset_resume_wbtest.mbt` 的 `Set-based SQL backfill for Literal (Decimal) & NowMs fact defaults + downstream parity (SQLite + PG)`：只覆盖迁移回填已有行，不经运行时建行；
  - `src/storage/v21_cross_dialect_decode_and_batch_test.mbt` 的 `ERStorage create_batch enforces constraints, defaults, blobs, views, and identity (SQLite & Postgres)`：只覆盖 `Literal` 默认值；
  - `src/computations/v21_ivm_auto_host_and_rsm_cas_test.mbt` 的 `v2.1 DataBased derived property with non-null default_value computes full on new host (SQLite & Postgres)`：只覆盖 `Literal` 默认值；
  - 应负责的 lane：facade-e2e + pg（建行路径分布在 runtime 与 computations，需要根包）。
- 逃逸证明（escape-proof 命令与结果）：上述三个测试在修复前提交 `938290b` 上原样运行，全部 `ESCAPE-PROOF: green`（`docs/axiom-honoured-declarations/evidence/cycle-8/escape-nearest-tests-pre-fix.txt`）。修复后 native 全套中没有任何既有测试的结果改变，即既有测试中没有一个在运行时建行时依赖 `NowMs`。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：默认值的测试机制正常，断言值、双方言。缺的是 `DefaultValueSpec` 这一维度：插入路径的测试只枚举了 `Literal`，`NowMs` 只在迁移回填上有测试。
- 要补的覆盖（层、推导方法、目标文件）：
  - facade-e2e + pg：`src/now_ms_default_insert_paths_test.mbt`。
    - 成员由「`src/storage` 之外对存储层建行 API 的全部调用点」派生，见下表，即运行时建行入口的全部调用点。
    - 每组 × {SQLite, PostgreSQL}，native 与 js。
    - 每组第一条断言含缺省键的行，修复前必红。同一断言还覆盖显式值与显式 Null 保持原样（调用方无法给值的路径除外，见下表）。
    - 时钟取值的断言：
      - 处理器与事务审计中途推进时钟，行仍取派发的 `now_ms`；
      - 业务事务与存储事务中途推进时钟，行仍取事务开始时的读数；
      - `Controller` 直接写入每次调用取各自事务开始时的读数，同一批量的行取同一个值。
    - 另有两组：
      - `initial_state_rules` 与 `CheckConstraint` 看到时钟值；
      - 合并实体的具体输入取 `common_properties` 上的声明。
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
  - 入口的 20 处调用点全部传入时钟值（`docs/axiom-honoured-declarations/evidence/cycle-8/b2-population.txt`）。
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
  | `TransactionalAuditContext::create_fact` / `create_facts_batch` | 单行 / 批量 | 审计上下文的 `now_ms()` | transactional audit create_fact and batch |
  | `ComputationContext::create_owned_entity` | 单行 | 计算上下文的 `now_ms` | EventTrack Transform rows |
  | `ComputationContext::upsert_owned_entity_by_key` | 按键 upsert | 计算上下文的 `now_ms` | KeyedProjection rows；冲突分支见白盒测试 |
  | `ComputationContext::create_owned_relation` | 关系 | 计算上下文的 `now_ms` | relation link inserted by a Transform |
  | `ComputationContext::ensure_group_host_by_key` | 按键 ensure | 计算上下文的 `now_ms` | auto-created group host（宿主行只由连接键构造，调用方无法给值，只断言缺省键与已有宿主不变） |

  人口之外的建行与第 2 步的台账（`2026-12-20-rsm-initial-state-on-insert-paths.md`）相同：
  - `src/async_computations` 与 `src/migration` 直写的 `INSERT` 写框架内部表、影子表与字典表，不是 schema 声明的新行；
  - 存储层隐式建关系只经内联外键列，内联外键关系没有属性列，没有可带默认值的列。
  - 直接调用 `ERStorage` 建行不解析 `NowMs`：存储层没有时钟。这一点写在 `DefaultValueSpec` 的文档注释中（设计 D-06）。

  同一规则（`NowMs` 解析为时钟值）的实现处（「第二写者」核查）：

  | 实现处 | 作用对象 | 时钟 | 属性声明的查找 |
  |---|---|---|---|
  | `src/runtime/row_insert.mbt` 的 `resolve_clock_defaults` / `clock_default_properties` | 新插入的行 | 写入的时钟值（见上表） | 与存储层取 `Literal` 默认值的声明一致：记录自身的 `declared_properties()`，合并输入再看同一物理表的合并记录 |
  | `src/migration/set_backfill.mbt` 集合回填 | 迁移时的已有行 | 迁移时钟 | `find_schema_property_def`（记录自身的 `declared_properties()`） |
  | `src/migration/recompute_executor.mbt` 按键分批回填 | 迁移时的已有行 | 迁移时钟 | 同上 |

  三处作用于不相交的行集，不是同一事实的副本，取值规则不同（写入时钟与迁移时钟），所以不合并为一个写者。迁移回填的现有行为按 Task 不变。两处迁移实现对合并输入只看记录自身的声明，与新行的解析不同，属迁移范围内的既有行为，本任务不改。
- red-first 证明（修复后；命令与结果）：
  - `bash scripts/escape-proof.sh --target {native,js} src 938290b 'NowMs default on insert paths*'`：两个目标都是 `ESCAPE-PROOF: red [test-failure]`，26/26 失败（`docs/axiom-honoured-declarations/evidence/cycle-8/red-nowms-{native,js}.txt`）。失败逐个归因在 `red-nowms-full-{native,js}.txt`。
  - 在修复提交 `37243a7` 上同一命令为 `ESCAPE-PROOF: green`，26/26（`green-nowms-{native,js}.txt`）。
  - 白盒测试用到修复才引入的入口参数，不做 red-first。它与根包测试的判别力由单点变异给出（`docs/axiom-honoured-declarations/evidence/cycle-8/mutation-nowms.txt`）：
    - 事务作用域改为逐次读时钟：业务事务、存储事务两组失败；
    - 按键 upsert 入口把解析值混进调用方字段：两个白盒测试失败；
    - 先求状态机初值再解析时钟默认值：规则组失败；
    - 显式 Null 被时钟值替换：显式 Null 断言所在的 20 个测试失败；
    - 合并输入不看同一物理表的合并声明：合并组失败。
- 最小 schema 复现（下游报告时必填）：不适用。本缺陷由本仓库的最小 schema 探针发现。
- 依赖缺陷（仅 C2）：不适用。

## 修复

- runtime：`src/runtime/row_insert.mbt` 的五种入口形态都增加必填参数 `now_ms`。
  - 解析次序：时钟默认值 → RSM 初始状态与初始版本 → 存储层插入（存储层在插入前校验 `CheckConstraint`）。
  - `resolve_clock_defaults` 只填调用方缺的键，不修改调用方的映射。
  - 解析出的时钟值与 RSM 初值一样是仅插入值：按键 upsert 经存储层的仅插入字段传入，不进入已有行的更新。
- 时钟值的来源：
  - 处理器上下文、交互事件行、事件源行、事务审计上下文：本次派发的时钟值；
  - 计算上下文：它的 `now_ms`；
  - `Controller` 直接写入：开事务前的那次读数，同一调用内的计算也用它；
  - `BusinessTransactionScope` 与 `StorageTransactionScope`：在事务内建作用域时读一次时钟，存为私有字段 `tx_started_at_ms`，作用域自身的写入调用都用它。
- core：`DefaultValueSpec` 的文档注释写明三种变体各由谁、对哪些行解析。直接调用 `ERStorage` 不解析 `NowMs`。
- 接口：`pkg.generated.mbti` 无变化。入口函数与新字段都是包内私有。
