# d1 切片实验报告

- 基线：产品代码 `7a476fd`；任务分支 HEAD `acc5898`（只多文档）。
- 实验环境：两个临时克隆（均已删除）。`exp-d1`：放红测试、跑 escape-proof。`exp-d1-ci`：干净树，只跑 C 节的全量门禁。
- 本目录文件：
  - `red/d1_red_slice_test.mbt`：A 节的红测试，放在根包 `src` 下运行。
  - `red/d1_control_compile_test.mbt`：对照 (b) 的一次性文件，跑完即从克隆中删除。
  - `logs/ep-*.log`：每次 escape-proof 的完整输出，末尾附 `WALL_SECONDS`。
  - `logs/escape-proof-summary.tsv`：全部 escape-proof 运行的汇总。
  - `logs/run_proofs.sh`：顺序执行全部 escape-proof 的驱动脚本。
  - `logs/ci-acc5898.log`：C 节全量门禁的日志。
- 计时：每次运行前后取 `date +%s`，单位为秒。全部 escape-proof 严格串行执行，期间本会话没有启动其它 `moon` 进程。

## A. 经真实证明路径的红测试

### 放置与写法

- 全部测试放在根包 `src`：`src/moon.pkg` 的 test import 含 `computations`、`runtime`、`storage`、`driver`、`json`、`debug`。`src/runtime/moon.pkg` 不含 `computations`，写不出 EventTrack `Transform` 回调。
- 测试只用基线已有的公开接口，断言期望行为。测试名前缀为 `d1red_m<N>_<sqlite|pg>`，用作 `-f` 过滤器。
- 后端：
  - SQLite 变体用 `@driver.SqliteDriver::open_memory()`；
  - PostgreSQL 变体用仓库现有夹具 `@driver.with_isolated_pg_db("d1r_m<N>", max_connections=6, ...)`，它建立 `axiom_test_<hash>_*` 库并自行回收。
- 五个成员都写了 PG 变体，每组至少一个的要求已满足。
- 命令（在 `exp-d1` 克隆中执行，脚本取克隆内的副本）：

```bash
bash <clone>/scripts/escape-proof.sh --target native src 7a476fd 'd1red_m<N>_sqlite*'
bash <clone>/scripts/escape-proof.sh --target js     src 7a476fd 'd1red_m<N>_sqlite*'
bash <clone>/scripts/escape-proof.sh --target native src 7a476fd 'd1red_m<N>_pg*'
```

### 结果

| 成员 | 包 | 后端 | target | escape-proof 判定 | 秒 | 失败断言（测试文件行） | 测试文件 | 日志 |
|---|---|---|---|---|---|---|---|---|
| 1 retention Ttl / 事件轨 Transform 实体 | `src` | SQLite | native | `red [test-failure]` | 11 | `:213` `count("Doc")` 为 3，期望 1（对照 `FactDoc` 已为 1） | `red/d1_red_slice_test.mbt:220` | `logs/ep-m1-sqlite-native.log` |
| 1 | `src` | SQLite | js | `red [test-failure]` | 3 | 同上 `3 != 1` | 同上 | `logs/ep-m1-sqlite-js.log` |
| 1 | `src` | PostgreSQL | native | `red [test-failure]` | 11 | 同上 `3 != 1` | `red/d1_red_slice_test.mbt:227` | `logs/ep-m1-pg-native.log` |
| 2 `@pii` Erase / 事件轨 Transform 实体 | `src` | SQLite | native | `red [test-failure]` | 11 | `:262` `count("Doc")` 为 1，期望 0（对照 `FactDoc` 已为 0） | `red/d1_red_slice_test.mbt:266` | `logs/ep-m2-sqlite-native.log` |
| 2 | `src` | SQLite | js | `red [test-failure]` | 4 | 同上 `1 != 0` | 同上 | `logs/ep-m2-sqlite-js.log` |
| 2 | `src` | PostgreSQL | native | `red [test-failure]` | 11 | 同上 `1 != 0` | `red/d1_red_slice_test.mbt:273` | `logs/ep-m2-pg-native.log` |
| 3 RSM 非空状态列 / 事件轨 Transform 建行 | `src` | SQLite | native | `red [test-failure]` | 11 | `:392` `dispatch(CreateDoc)` 抛出 `Storage(Driver(NotNullViolation(column=Some("Doc.status"))))` | `red/d1_red_slice_test.mbt:406` | `logs/ep-m3-sqlite-native.log` |
| 3 | `src` | SQLite | js | `red [test-failure]` | 4 | 同上，`column=Some("Doc.status")` | 同上 | `logs/ep-m3-sqlite-js.log` |
| 3 | `src` | PostgreSQL | native | `red [test-failure]` | 11 | 同上，`column=Some("status")` | `red/d1_red_slice_test.mbt:413` | `logs/ep-m3-pg-native.log` |
| 4 `NowMs` / 处理器内 `create_fact` | `src` | SQLite | native | `red [test-failure]` | 11 | `:451` `created_at` 为 `Some(Null)`，期望 `Some(Int(5000))` | `red/d1_red_slice_test.mbt:455` | `logs/ep-m4-sqlite-native.log` |
| 4 | `src` | SQLite | js | `red [test-failure]` | 3 | 同上 | 同上 | `logs/ep-m4-sqlite-js.log` |
| 4 | `src` | PostgreSQL | native | `red [test-failure]` | 11 | 同上 | `red/d1_red_slice_test.mbt:462` | `logs/ep-m4-pg-native.log` |
| 5 带处理器交互的隔离级 | `src` | SQLite | native | `red [test-failure]` | 11 | `:522` `res.isolation` 为 `ReadCommitted`，期望 `Serializable` | `red/d1_red_slice_test.mbt:527` | `logs/ep-m5-sqlite-native.log` |
| 5 | `src` | SQLite | js | `red [test-failure]` | 4 | 同上 | 同上 | `logs/ep-m5-sqlite-js.log` |
| 5 | `src` | PostgreSQL | native | `red [test-failure]` | 10 | 同上 | `red/d1_red_slice_test.mbt:534` | `logs/ep-m5-pg-native.log` |

成员 5 在 `:522` 先失败，所以处理器内 `current_isolation()` 的断言（`:523`）没有执行到。该值在基线上为 `ReadCommitted`，见 d0 探针 `run.log:183`。

全部 15 次运行的失败都落在测试的期望断言上，没有一次由环境原因导致（如 PG 不可达）。PG 运行结束后，`pg_database` 中 `axiom_test_*` 库的计数为 0。

**单次 escape-proof 的耗时（秒）：**

| 范围 | 中位数 | 原始值 |
|---|---|---|
| 全部 15 次成员运行 | 11 | 3 3 4 4 4 10 11 11 11 11 11 11 11 11 11 |
| native + SQLite | 11 | 5 次 |
| js + SQLite | 4 | 5 次 |
| native + PostgreSQL | 11 | 5 次 |

**对照：**

| 对照 | 命令过滤器 | 判定 | 秒 | 日志 |
|---|---|---|---|---|
| (a) 基线上通过的既有测试 `vertical spine smoke: ...`（`src/vertical_spine_smoke_test.mbt:2`） | `'vertical spine smoke*'` | `green`（`Total tests: 1, passed: 1`） | 12 | `logs/ep-control-a-green-native.log` |
| (b) 引用不存在符号 `@runtime.d1_symbol_that_does_not_exist` 的一次性测试 | `'d1red_m1_sqlite*'` | `red [compile-failure]`（`[4021] Value ... not found in package runtime`） | 2 | `logs/ep-control-b-compile-native.log` |

对照 (b) 最后执行，跑完立即删除该文件。脚本会把包内全部测试文件一起覆盖过去，所以 (b) 期间 overlaid 计数为 32，其余运行为 31。

## B. 人口归类试验

### 计时方法

计时是读码时工具调用的节奏：每次读取前取 `date +%s`，相邻两次之差记为读取并判定该批调用点的用时；同一批覆盖多个调用点时按点数均分。不含事后写表的时间。这个数字只反映本次执行者的节奏，不是独立人工读码的估计。

### B1. `is_derived_entity(` / `is_derived_relation(` 调用点

- 命令：`grep -rnE "is_derived_entity\(|is_derived_relation\(" src --include='*.mbt' | grep -v "_test.mbt\|_wbtest.mbt"`
- 结果：16 处（`core/schema.mbt` 2、`runtime/retention.mbt` 1、`runtime/compliance.mbt` 2、`runtime/protocol.mbt` 9、`migration/manifest.mbt` 2）。
- 另按任务加入 3 处读取者：`protocol.mbt:1635/1639` 与 `core/compile.mbt:1454`。共 19 行。

判定问题：此处语义是否取决于「目标的行能否由其它现存状态重建」，即事件折叠目标是否必须与状态派生视图区别对待。

| # | 位置 | 种类 | 依赖可重建性？ | 一句理由 | 秒（均摊） |
|---|---|---|---|---|---|
| 1 | `src/core/schema.mbt:653` | 定义 `Schema::is_derived_entity` | 否 | 定义本身：查编译期集合，该集合 = 内联 computed/filtered/merged 或任一 `BindingTarget::Entity` 目标（`schema.mbt:399-422`），不看规格 | 1.5 |
| 2 | `src/core/schema.mbt:660` | 定义 `Schema::is_derived_relation` | 否 | 同上，关系版 | 1.5 |
| 3 | `src/runtime/retention.mbt:466` | 调用 | 是 | 派生实体整体跳过 `Ttl`/`Cap`。跳过只对源决定行的视图成立，事件折叠出的行不会被重算回来（探针 H3、成员 1） | 2 |
| 4 | `src/runtime/compliance.mbt:1342` | 调用 | 是 | 派生关系从 PII 擦除桶中跳过。事件折叠关系的源事件同时被擦除后，它是该数据仅存的副本 | 1 |
| 5 | `src/runtime/compliance.mbt:1378` | 调用 | 是 | 同上，实体版（探针 H2、成员 2） | 1 |
| 6 | `src/runtime/protocol.mbt:1675` | 调用 | 否 | 把派生关系的内联外键列登记为写保护字段，是单一写者约束，对两类派生同样适用 | 3 |
| 7 | `src/runtime/protocol.mbt:1635` | 读取者 `derived_entities()` | 本处否；下游消费点是 | 构造 `DerivedFieldGuard.derived_entities`。该集合有两类消费者：写保护（#11–#14，单一写者，否），以及擦除跳过（`compliance.mbt:1378` 经 `self.derived_guard.is_derived_entity`，即 #5，是） | 0.5 |
| 8 | `src/runtime/protocol.mbt:1639` | 读取者 `derived_relations()` | 本处否；下游消费点是 | 同上，关系版：写保护（#15、#16）与擦除跳过（`compliance.mbt:1342`，即 #4） | 0.5 |
| 9 | `src/runtime/protocol.mbt:1785` | 定义 `DerivedFieldGuard::is_derived_entity` | 本处否；下游消费点是 | 定义：查 #7 的集合。调用方含 `compliance.mbt:1378`（#5，是） | 0.5 |
| 10 | `src/runtime/protocol.mbt:1793` | 定义 `DerivedFieldGuard::is_derived_relation` | 本处否；下游消费点是 | 定义：查 #8 的集合。调用方含 `compliance.mbt:1342`（#4，是） | 0.5 |
| 11 | `src/runtime/protocol.mbt:1876` | 调用 `check_action_create` | 否 | 处理器建行写入计算拥有的实体时报 `DerivedFieldWriteForbidden`（单一写者） | 0.33 |
| 12 | `src/runtime/protocol.mbt:1918` | 调用 `check_action_update` | 否 | 同上，更新 | 0.33 |
| 13 | `src/runtime/protocol.mbt:1959` | 调用 `check_write` | 否 | 同上，事务外直写 | 0.33 |
| 14 | `src/runtime/protocol.mbt:1988` | 调用 `check_delete` | 否 | 禁止直接删除计算拥有的实体（单一写者）。事实：事件折叠实体因此也不能被应用直接删除，探针 H1 (d') 有执行记录 | 0.33 |
| 15 | `src/runtime/protocol.mbt:2003` | 调用 `check_relation_write` | 否 | 同 #11，关系版 | 0.33 |
| 16 | `src/runtime/protocol.mbt:2032` | 调用 `check_relation_delete` | 否 | 同 #14，关系版 | 0.33 |
| 17 | `src/migration/manifest.mbt:3211` | 调用 | 本处否；下游消费点是 | 本处把 `is_derived`（「derived authority」）写进 `EntityManifest`，该字段进入清单编码（`manifest.mbt:2739`）并在 `diff.mbt:2676-2682` 比对。下游 `diff.mbt:2438` 与 `4132-4148` 把「原为非派生、现有计算拥有者」判为接管，理由文本是 `existing output must be discarded before rebuild`（`diff.mbt:4148`）。「丢弃后重建」以目标可由现存状态重建为前提：状态派生视图满足；事件折叠目标取决于源事件是否仍在存 | 8.5 |
| 18 | `src/migration/manifest.mbt:3270` | 调用 | 本处否；下游消费点是 | 同上，关系版（`manifest.mbt:2761`、`diff.mbt:2459`、`diff.mbt:2764`） | 8.5 |
| 19 | `src/core/compile.mbt:1454` | 读取者 `derived_entity_targets` | 否 | `auto_create_host` 的宿主不得是计算拥有的实体，否则出现第二个建行者（单一写者），与重建无关 | 10 |

- 合计：
  - 「是」3 处（#3–#5）。
  - 「本处否、下游是」6 处：#7–#10 的下游是 `compliance.mbt:1342/1378`；#17、#18 的下游是 `diff.mbt:4132-4148`。
  - 「否」10 处，其中 2 处是定义（#1、#2）。
- 用时中位数：均摊到每个调用点为 **0.5 秒/处**（19 个值）；按读取批次为 **2.5 秒/批**（8 批：3、2、2、3、2、2、17、10）。

### B2. `src/storage` 之外的存储层建行调用点

- 命令：

  ```bash
  grep -rnE "\b(create_in_tx|create_batch_in_tx|create_relation_in_tx|upsert_by_key_in_tx|ensure_record_by_key_in_tx|create_with_relations_in_tx|create|create_batch|create_relation|upsert_by_key|ensure_record_by_key|create_with_relations)\(" src --include='*.mbt' | grep -v "_test.mbt\|_wbtest.mbt" | grep -v "^src/storage/" | grep -E "\.(<同上名单>)\("
  ```

- 结果：20 处，全部在 `src/runtime`。没有非事务形式与 `create_with_relations_in_tx` 的命中。
- `materialize_rsm_initial_fields{,_batch}` 在 `src/runtime` 非测试代码中有 13 处调用，与下表「前置物化」列的 13 个「是」一一对应。

存储层各建行 API 在「行已存在」时的语义，由函数体读出：

- `create_in_tx`（`er_storage.mbt:635-641`）：
  - 实体未声明 `Entity.identity`：总是新行；`UniqueConstraint` 冲突报类型化错误。
  - 实体声明了 `Entity.identity`：`ON CONFLICT DO NOTHING` 后按自然键重选，返回已有行，不改它，也不发 `Create`。
- `create_batch_in_tx`（`er_storage.mbt:1038-1050`）：
  - 实体声明了 identity：逐行走 `create_in_tx`，语义同上。
  - 未声明 identity：多行 `INSERT`。
  - 空数组：校验实体后返回 `[]`。
- `create_relation_in_tx`（实现在 `er_storage.mbt:4172` 起；联结表索引在 `sql_compiler.mbt:449-467`）：
  - 联结表：直接 `INSERT`，没有 `ON CONFLICT`（`er_storage.mbt:4453-4470`）。
    - `ManyToMany`：`source`、`target` 两列都只有普通索引，同一对端点再建一次会得到第二行链接。
    - `OneToOne`、`ManyToOne`、`OneToMany`：对应端点列上有唯一索引，重复报类型化的唯一冲突（经 `classify_managed_write_error`）。
    - 对称自关系：插入前查重，重复报 `UniqueViolation(uq_sym_*)`（`er_storage.mbt:4323-4375`）。
  - 内联外键：
    - 不接受关系属性，带属性报 `UnknownProperty`（`er_storage.mbt:4256-4262`）。
    - 无条件把宿主行的外键列改写为新端点，发 `Update`；宿主不存在报 `RecordNotFound`（`er_storage.mbt:4263-4279`）。
- `upsert_by_key_in_tx`（`concurrency_primitives.mbt:786-791`、`1083-1100`）：
  - 键冲突时，只对调用方传入、且与现值不同的键做 `UPDATE`，得到 `Updated`；没有差异时返回 `Unchanged`，0 写入。
  - 调用方未传入的列（包括 RSM 状态与版本列）保持不变。
- `ensure_record_by_key_in_tx`（`concurrency_primitives.mbt:1120-1126`）：键冲突时返回已有行，不改它，也不发事件。

| # | 位置 | 所在公开函数 | 可能的目标记录 | 目标能否带 RSM 绑定 | 前置物化 | 行已存在时 | 秒（均摊） |
|---|---|---|---|---|---|---|---|
| 1 | `controller.mbt:520` | `ActionWriteContext::create_fact` | 非派生的用户实体（`check_action_create`） | 能：RSM 以 `Properties` 绑定挂在普通实体上（`compile.mbt:703-711` 只要求记录存在） | 是（`:519`） | `create_in_tx`：新行；有 identity 则返回已有行不变 | 2 |
| 2 | `controller.mbt:555` | `ActionWriteContext::create_facts_batch` | 同 #1 | 能 | 是（`:550` batch） | `create_batch_in_tx`：新行；有 identity 则逐行同 #1 | 2 |
| 3 | `controller.mbt:668` | `ActionWriteContext::create_relation` | 非派生关系（`check_relation_write`） | 能：关系可作 RSM 宿主（`compile.mbt:704`），物化时额外带 `source_id`/`target_id` | 是（`:659`） | `create_relation_in_tx`：`ManyToMany` 联结表再插一行；带唯一端点的联结表、对称自关系报唯一冲突；内联外键改写已有外键并发 `Update`（见上） | 4 |
| 4 | `controller.mbt:3353` | `Controller::dispatch` 内的交互事件行 | `interaction.event_entity_name`：系统表 `_InteractionEvent_`，或交互声明的自定义事件实体（须为用户实体，`schema.mbt:4104-4111`） | `_InteractionEvent_` 不能（不在 entity/relation 表中，绑定报 `UnknownReference`，`compile.mbt:703-711`）；自定义事件实体能（未见拒绝） | 否 | `create_in_tx`：新行；自定义事件实体若声明 identity 则返回已有行不变 | 9 |
| 5 | `controller.mbt:4318` | `Controller::dispatch_event_source` | `EventSource` 的事件实体 `es.entity_name`（用户实体） | 能。设计 §1 记录：探针在非空状态列上执行得到 `NotNullViolation` | 否 | `create_in_tx`：同 #4 | 4 |
| 6 | `controller.mbt:4564` | `Controller::create_fact` | 非派生实体（`check_write`） | 能 | 是（`:4556`） | 同 #1 | 0.67 |
| 7 | `controller.mbt:4624` | `Controller::create_facts_batch`（`rows` 为空的分支） | 任意实体名，仅作校验，插入 0 行 | 不适用（无行） | 否（无行可物化） | 不插入，返回 `[]` | 0.67 |
| 8 | `controller.mbt:4644` | `Controller::create_facts_batch` | 同 #6 | 能 | 是（`:4631` batch） | 同 #2 | 0.67 |
| 9 | `controller.mbt:4840` | `Controller::create_relation` | 非派生关系 | 能 | 是（`:4825`） | 同 #3 | 2 |
| 10 | `business_transaction.mbt:700` | `BusinessTransactionScope::create_fact` | 非派生实体 | 能 | 是（`:682`） | 同 #1 | 0.67 |
| 11 | `business_transaction.mbt:778` | `BusinessTransactionScope::create_facts_batch` | 非派生实体 | 能 | 是（`:766` batch） | 同 #2 | 0.67 |
| 12 | `business_transaction.mbt:1001` | `BusinessTransactionScope::create_relation` | 非派生关系 | 能 | 是（`:979`） | 同 #3 | 0.67 |
| 13 | `business_transaction.mbt:1521` | `StorageTransactionScope::create_fact` | 非派生实体 | 能 | 是（`:1513`） | 同 #1 | 1 |
| 14 | `business_transaction.mbt:1558` | `StorageTransactionScope::create_facts_batch` | 非派生实体 | 能 | 是（`:1550` batch） | 同 #2 | 1 |
| 15 | `protocol.mbt:611` | `ComputationContext::create_owned_entity` | 当前计算拥有的实体（`require_entity_owner`）。调用方：`Transform` 的 EventTrack/DataTrack 输出（`computations/transform.mbt:449, 457, 1278`），异步计算的实体输出（`async_computations/handle.mbt:134`） | 能：探针 H1 执行确认（EventTrack `Transform` + RSM 编译通过） | 否 | `create_in_tx`：同 #1。异步计算的 `replace_entity_records_in_tx` 先删全部再建（`async_computations/handle.mbt:126-135`） | 3 |
| 16 | `protocol.mbt:651` | `ComputationContext::upsert_owned_entity_by_key` | 当前计算拥有的实体。调用方：`KeyedProjection`（`computations/keyed_projection.mbt:1246`） | 按绑定校验能（`compile.mbt:703-711`）；本次未执行 | 否 | `upsert_by_key_in_tx`：冲突时只更新调用方给出且值有变化的键，未给出的列不变 | 3 |
| 17 | `protocol.mbt:689` | `ComputationContext::create_owned_relation` | 当前计算拥有的关系。调用方：`transform.mbt:600, 639, 656, 1307`，`keyed_projection.mbt:1828, 1838`，`async_computations/handle.mbt:161` | 能（关系可作 RSM 宿主） | 否 | `create_relation_in_tx`：同 #3 | 3 |
| 18 | `protocol.mbt:769` | `ComputationContext::ensure_group_host_by_key` | `auto_create_host` 的分组宿主实体（`computations/agg_common.mbt:2271, 2330`）；宿主必须是非派生的具体实体（`compile.mbt:1454`） | 能：宿主是普通实体，可另有 RSM `Properties` 绑定 | 否 | `ensure_record_by_key_in_tx`：冲突时返回已有行，不改它，也不发事件 | 4.67 |
| 19 | `audit.mbt:185` | `TransactionalAuditContext::create_fact` | 非派生实体（`check_write`） | 能 | 是（`:179`） | 同 #1 | 4.67 |
| 20 | `audit.mbt:220` | `TransactionalAuditContext::create_facts_batch` | 非派生实体 | 能 | 是（`:216`，逐行调用单行版） | 同 #2（空数组在 `:210` 提前返回） | 4.67 |

- 前置物化：13 处「是」，7 处「否」（#4 `3353`、#5 `4318`、#7 `4624`、#15 `611`、#16 `651`、#17 `689`、#18 `769`），与设计 §5 契约 2 的计数一致。7 处中 #7 不插入任何行。
- 用时中位数：均摊到每个调用点为 **2 秒/处**（20 个值）；按读取批次为 **4 秒/批**（10 批：4、4、9、4、2、2、2、2、9、14）。
- 另有两段共享读取没有计入上述数值：存储层冲突语义 11 秒，物化调用清单 2 秒。
- 与设计文档对照的事实：修改后的设计文档 D-04 表中，「关系建行」一行写的是「不存在命中（重复由约束报错）」。按上面读出的存储层语义，`ManyToMany` 联结表的重复端点对会插入第二行，内联外键会改写已有外键，两者都不报错。

## C. 全量门禁计时与快照比对

### 运行

- 环境：第二个临时克隆 `exp-d1-ci`，干净树，HEAD `acc5898`，`git status --short` 为 0 行，克隆内没有 `_build`。
- 命令：`time bash scripts/ci.sh > logs/ci-acc5898.log 2>&1`，前后各取 `date +%s`。
- 运行期间本会话只做了只读的 `grep`/`sed`，没有启动其它 `moon` 进程。本机上其它会话的活动不在控制之内。

### 结果

| 项 | 值 |
|---|---|
| 退出码 | 0（`==> All axiom CI gates passed.`） |
| wasm-gc（`src/core`） | `Total tests: 74, passed: 74, failed: 0` |
| native | `Total tests: 650, passed: 650, failed: 0` |
| js | `Total tests: 649, passed: 649, failed: 0` |
| 墙钟 | 149 秒（`date +%s` 差值）；`time`：`288.20s user 50.61s system 226% cpu 2:29.45 total` |

三个 target 的计数与 d0 基线日志相同。

### 快照比对

- 比对对象：本次日志与 `evidence/d0/baseline-ci-7a476fd.log`。两份日志里，`AXIOM_Q06_SNAPSHOT:sqlite=` 与 `AXIOM_Q06_SNAPSHOT:postgres=` 各出现 2 次，按出现顺序依次来自 native 段和 js 段。
- 比对方法：按出现顺序逐行比对，即同 target 对同 target。
- 结果：

| 行 | 基线 sha256 前 16 位（native, js） | 本次（native, js） | `diff` |
|---|---|---|---|
| `sqlite=` | `f355826239d18bf8`, `f355826239d18bf8` | `f355826239d18bf8`, `f355826239d18bf8` | 空，逐字节相同 |
| `postgres=` | `d4d437f0c0af520a`, `d4d437f0c0af520a` | `d4d437f0c0af520a`, `d4d437f0c0af520a` | 空，逐字节相同 |

可复用的比对命令，即 `logs/snapcmp.sh`。两类行都存在、且两份日志逐字节相同时退出码为 0；任一类不同或缺失时为 1：

```bash
# usage: bash snapcmp.sh <BASE> <NEW>
BASE="$1"; NEW="$2"; rc=0
for k in sqlite postgres; do
  b=$(grep -o "AXIOM_Q06_SNAPSHOT:$k=.*" "$BASE"); n=$(grep -o "AXIOM_Q06_SNAPSHOT:$k=.*" "$NEW")
  if [[ -n "$b" && "$b" == "$n" ]]; then echo "SNAPSHOT $k: identical ($(printf '%s\n' "$n" | wc -l | tr -d ' ') lines)"
  else echo "SNAPSHOT $k: DIFFERENT"; rc=1; fi
done
exit $rc
```

调用：`bash docs/axiom-honoured-declarations/evidence/d1/logs/snapcmp.sh docs/axiom-honoured-declarations/evidence/d0/baseline-ci-7a476fd.log <new-ci-log>`。用本次日志调用：两类都输出 `identical (2 lines)`，退出码 0。

### 负对照

- 做法：复制本次日志，把第一条 `sqlite=` 行中的 `"v1_cleanup_removed":3` 改为 `:4`，`cmp -l` 确认只改了 1 字节。
- 改动副本：`snapcmp.sh` 输出 `SNAPSHOT sqlite: DIFFERENT`，`postgres` 行未改动、输出 `identical`；退出码 1。
- 空日志：两类都输出 `DIFFERENT`，退出码 1。
- 比对用时：不足 1 秒。

## 未能完成或有出入的事项

- 未单独验证成员 5 中「处理器内 `current_isolation()` 与 `DispatchResult.isolation` 一致」这条断言：前一条断言在基线上先失败。该值在基线上为 `ReadCommitted`，来自 d0 探针 `run.log:183`。
- B2「目标能否带 RSM 绑定」一列除 #15（探针 H1 执行过）与 #5（设计 §1 记录探针执行过）外，都只依据读码：#4 的「`_InteractionEvent_` 不能」与「自定义事件实体能」，#16 的 `KeyedProjection` 目标，#18 的分组宿主，以及各行的「能」。读码只覆盖 `compile.mbt:703-711` 的 `BindingTarget::Properties` 分支，未读 `BindingTarget::Property` 分支，也没有执行编译确认。内联外键关系不接受关系属性（`er_storage.mbt:4256-4262`），这类关系上能否声明 RSM 未读。
- B1、B2 的每处用时是本执行者工具调用的节奏，不是独立人工读码的估计。读取按批进行，单点数值为均摊值。
- escape-proof 单次运行很快（native 约 11 秒，js 约 4 秒）。观察到的一条相关事实：运行期间的进程列表中，`moonc link-core` 链接的是 `~/.moon/lib/core/_build` 下已有的核心库产物。未进一步确认耗时短的原因。其它环境的耗时可能不同。
- 本会话期间，任务工作树中的设计文档 `axiom-honoured-declarations.md` 被其它执行者修改：未提交，文件时间 10:51:55，本会话只读过它。改动在 D-04 至 D-07、R-06 和新增的 R-07；本报告引用的 §1 与 §5 契约 2（20/13/7 计数与 7 处清单）未变。
