```text
status: 已完成
design-round: 2/3
cycle: 12/14
current-milestone: M-03
milestones: 3/3
risks: 9/9
progress: open-reqs(down): 11, 10, 8, 8, 7, 7, 6, 6, 5, 4, 0
reentries: 0
next-step: 无：任务已完成（第 12 圈验收）。交付止于 PR #25（指向 main，OPEN，未合入）；合入与是否就 mechanism: admission-policy 开整改 issue 由负责人决定
```

# 设计：兑现已声明的保证

## 1. 背景与基线

- 基线：分支 `axiom-honoured-declarations` 自 `main` = `7a476fd` 切出，工作树干净。`bash scripts/ci.sh` 在基线上全绿：`wasm-gc 74/74`、`native 650/650`、`js 649/649`（`evidence/d0/baseline-ci-7a476fd.log`）。
- 探针：`evidence/d0/probe/zz_probe/` 的 11 个测试在基线上执行（native + SQLite），全部通过，即它们断言的缺陷行为在基线上成立（`evidence/d0/probe/run.log`，末行 `Total tests: 11, passed: 11, failed: 0`）。PostgreSQL 与 js 未跑。
- 已执行确认的事实（探针编号见 `run.log`）：
  - H2：事件轨 `Transform` 建出的实体上 `@pii` 被 `erase_subject` 的两种模式跳过；结构相同的事实实体被正确处理。
  - H3：同类实体上的 `Entity.retention`（`Ttl`）返回 `removed:0`；事实实体被清理。
  - H1：同类实体挂 `RecordStateMachine` 且状态列 `nullable=false` 时 `NotNullViolation`；可空时变更序列为 `Create`（状态 NULL）后跟 `Update`。`dispatch_event_source` 建行在非空状态列上同样 `NotNullViolation`。
  - H5：`DefaultValueSpec::NowMs` 在 `create_fact` 上不生效（可空存 NULL，非空 `NotNullViolation`）。
  - H4：处理器写入未声明的记录并触达要求 `Serializable` 的绑定时，计划与实际隔离级均为 `ReadCommitted`；声明 `data` 且 `ActionKind::Update`、处理器实际 insert 时同样如此。
- 只读码、未执行的推断（实现期先复现或证伪）：派生关系被擦除跳过；自定义事件实体中的主体行在擦除后留存；`upsert_owned_entity_by_key`、`ensure_group_host_by_key`、`create_owned_relation` 与交互事件行插入缺少 RSM 初值物化；README 与参考原型的空处理器所在交互都有非通配订阅者。
- 代码位置：
  - 派生实体缓存不区分规格：`src/core/schema.mbt:399-422`；按规格区分的谓词已存在：`src/core/computation.mbt:1091-1102`（`ComputationSpec::is_event_based`）。
  - 擦除与 retention 的跳过点：`src/runtime/compliance.mbt:1340-1343, 1375-1380`，`src/runtime/retention.mbt:466-468`。
  - `validate_entity_retention`：`src/core/schema.mbt:1698` 起，只拒绝 filtered / merged。
  - RSM 初值物化是各调用点各自调用的：`materialize_rsm_initial_fields{,_batch}`（`src/runtime/rsm_init.mbt:689-721`）在 `src/runtime` 非测试代码中有 13 处调用；同一范围内对存储层建行 API 的调用共 20 处（清单见第 5 节契约 2），其中 7 处之前没有物化调用。
  - `Literal` 默认值在存储层应用：`src/storage/table_map.mbt:239-279`（`default_sql_value_for_property` 对其它规格返回 `None`）。存储层没有时钟。
  - 隔离级选定点：`src/runtime/controller.mbt:3859, 4159`（`resolve_plan_isolation(plan.isolation, options)`）；`binding_requires_serializable`：`src/core/compiler_passes.mbt:1009-1021`。

## 2. 目标与完成定义

| Task 条目 | 怎样确立 |
|---|---|
| 核心目标 1（REQ-01–04） | 契约 1。每个行为一个红转绿测试；`is_derived_entity` / `is_derived_relation` 的全部非测试调用点逐个归类 |
| 核心目标 2（REQ-05–06） | 契约 2。每条建行路径一个红转绿测试（已被证伪的路径以台账 `refuted` 闭合）；存储层建行 API 的全部非测试调用点逐个归类 |
| 核心目标 3（REQ-07–11） | 契约 3。隔离级的三项可观察量；全仓门禁；允许变更清单与 `git diff` 逐项核对；PR 存在 |
| REQ-09 | 每项修复一条 `escape-proof.sh` 的 `red [test-failure]` 输出与一条台账，随所在里程碑验收 |
| REQ-10 | 允许变更清单在本节末维护，由工作者在所在步提出候选、验收者核对后生效 |

完成定义：三份契约通过，全部风险退休，全部里程碑 `已完成`。

**允许变更清单**（既有测试；清单之外一行不改）：

| 测试 | 文件 | 原断言 | 新断言 | REQ |
|---|---|---|---|---|
| `External ComputationBinding Invariant B: ...exempts derived entity from EntityRetention` | `src/runtime/v2_properties_and_routing_test.mbt:1860` 起 | schema 编译通过，retention 跳过派生实体 | `Schema::compile` 报 `InvalidRetention` | REQ-04 |
| `README.mbt.md` 与 `src/mesh_reference_archetype_test.mbt` 中函数体为空的 `register_action` 注册（M-03 第 2 步核实为 6 处，均有非通配订阅者，全部删除，`0dc14cb`：README 的 `CompleteMediaTask`；参考原型的 `ClaimReservation`、`UpdateReservationNote`、`SettleReservation`、`RefundReservation`、`RetryMediaJob`；证据 `evidence/cycle-12/req08-empty-handlers.txt`） | 同左 | 注册空处理器 | 删除注册（逐个核实后；断言不变） | REQ-08 |
| `Pass 6 static transaction isolation direct dispatch (default vs explicit override) on SQLite and real PostgreSQL`（M-03 第 1 步提出，第 10 圈验收核对生效） | `src/runtime/v2_runtime_contracts_test.mbt:1306` 起 | `WritePlain`（已注册处理器，schema 含 `requires_serializable` 绑定）派发为 `ReadCommitted`：SQLite 的 `r_plain.isolation` 与 `spy.tx_isolations`，PostgreSQL 的 `pg_plain.isolation` 与处理器内 `observed_iso` | 四处改为 `Serializable`；按交互计划的断言（`ReadCommitted`）不变 | REQ-07 |

其余候选由 R-03、R-04、R-05 的退休步骤产生。R-03 的统计同时包含在事件折叠实体上声明 retention 且开启派发后自动清理的既有测试（D-03 之后它们清理的行数会变化）。

**REQ-03 的口径**（第 4 圈运行期复评写入；证据 `evidence/cycle-4/review/review-probes.txt`，P7、P8 各在 HEAD、`e5fdf95`、`7a476fd` 三棵树上执行）。

人口：由 `Interaction.event_entity_name` 指名的专用事件实体 E（schema 声明的实体）中属于被擦除主体 S 的行；另加 schema 自己声明默认事件实体 `_InteractionEvent_` 并在其上声明 `@pii` 时，该实体中按 S 匹配其 `@pii` 列的行：它们按 K1 处理，在途的为 K4。`_InteractionEvent_` 中没有按 S 匹配的 `@pii` 列的行不属 K2，处理与任务基线相同：两种模式都删除，删除不传播（OOS-03；读码 `src/runtime/compliance.mbt` 擦除循环中 `internal_delete_ids` 一支）。第二类人口在第 5 圈由工作者提问、主 agent 澄清、验收者裁定为 K1，第 11 圈复评核定写入本节：基线上这一格表现出与 C2-1 相同的缺陷（`evidence/cycle-5/acceptance/baseline-7a476fd-declared-default.txt`），按 K1 处理同时满足 REQ-02（已声明的 `@pii` 按事实处理）与 REQ-03（与 `_InteractionEvent_` 行相同的去留）；该格由 `src/interaction_event_row_erasure_effects_test.mbt` 的默认事件实体组与传播组固定。行的分类（闭合）：

- K1：按交互事件规则匹配（`user_id` 等于 S，或 `payload_json` / `result_ids_json` 提及 S），且 E 在自身列上声明了 S 所属类别的 `@pii`、其 `subject_key_path` 在该行解析到 S；
- K2：只按交互事件规则匹配（E 未声明该类别的 `@pii`，或其路径在该行不解析到 S）；
- K3：只按 E 自身的 `@pii` 路径匹配：走事实路径，现行为正确，不变（第 3 圈 P4）；
- K4：尾部擦除中的在途行（K1 或 K2 中被 `skip_event` 指名的那一行）。

| 效果 | K1 | K2 | K4 |
|---|---|---|---|
| 行的去留 | `Erase` 与 `Pseudonymize` 都删除 | 同 K1 | 原样保留 |
| 变更事件 | 每行一条 `Delete`，与事实行的变更事件同等对待：同事务内传播到下游计算、Outbox 与外部过程；交给 `before_commit`（尾部擦除时并入本次派发的那一次调用）；提交后以脱敏形式交给 `after_commit` | 同 K1 | 无 |
| blob | 按 S 匹配的 `@pii` `ExternalBlobRef` 列的描述符进入提交后回收，与事实行 `Erase` 相同；未按 S 匹配的列不回收（取舍 3） | 不回收（没有按 S 匹配的 `@pii` 列；取舍 3） | 保留 |
| hook 快照 | 每行一条 `PiiErasureSnapshot`，`affected_columns` 为按 S 匹配的 `@pii` 列，两种模式都是 | 无 | 无 |
| 报告 | 计入 `interaction_events_erased`，不计入 `fact_rows_erased` / `fact_rows_pseudonymized`；E 的 `records` 条目的 `affected_rows` 计入该行，`affected_columns` 含匹配列 | 计入 `interaction_events_erased`，不计入 `records` | 不计 |

取舍与依据。三个锚点：基线行为；REQ-03「与 `_InteractionEvent_` 行相同的处理」；第 3 圈锁定的 C2-1 断言（两种模式都删除、计入 `interaction_events_erased`、在途行不动）。能同时成立的取并集：行的去留与计数取锁定断言；blob、hook 快照与 `records` 取基线（K1 在基线与 `e5fdf95` 上三项俱在，P7）。两处互斥，取舍如下：

1. 变更事件与传播。`_InteractionEvent_` 行的删除不传播。若把这一点算入「相同处理」，专用事件实体上的数据型派生在擦除后停在旧值：P8 中 dedicated_pii 的计数在基线上归 0、在 HEAD 上停在 1；dedicated 在 `03b0194` 之后停在 1。专用事件实体是 schema 声明的普通实体，可以作数据型计算的源、可以挂 `@audit` 与 Outbox，删除它的行必须像事实删除一样传播，否则就是本任务引入的派生状态漂移。因此 REQ-03 的「相同处理」只取行的去留、在途行与计数这一层。`_InteractionEvent_` 删除不传播是基线既有行为，范围外（账本 OOS-03）。
2. 计数。锁定断言要求 K1 计入 `interaction_events_erased`，基线则计入 `fact_rows_erased`。为使每行只计一次，K1 不再计入 `fact_rows_*`；`records` 条目照基线计入。`SubjectErasureReport` 相关字段的文档注释写明这一分工。
3. 未按 S 匹配的 `ExternalBlobRef` 列（K2 的全部 blob 列、K1 中未声明为 S 的 `@pii` 的列）。删除行后这些 blob 失去引用（P9）。K2 自 `03b0194` 起、K1 在 `Pseudonymize` 下自 `84a132a` 起如此；在基线上这些行被保留或被改写，blob 仍被引用。
   - 取「不回收」。核对过的要求句子：核心目标 1 与 REQ-02 针对已声明的 `@pii`，REQ-03 针对行的去留，都不要求回收未声明 `@pii` 的列。项目权威文档也没有「删行回收 blob」的规则：仓库中只有擦除路径回收 blob，retention 等其它删行路径都不回收（读码：`reclaim_committed_external_blobs` 的调用点只在 `compliance.mbt`、`business_transaction.mbt` 与 `controller.mbt` 的擦除路径上）。因此这一点不是实现缺陷。
   - 它与 C3-1 的区别在于列上有没有 `@pii` 声明。C3-1 违反的是已声明的保证；这里是任何删行路径都会留下的无引用存储。
   - 若要回收，必须先确认 URI 不再被其它行引用：blob 按内容寻址，内容相同的 blob 跨行共用 URI（OOS-04），未声明 `@pii` 的 payload 尤其容易相同。这需要新的回收机制，超出本任务的编号要求。记入账本 OOS-05，交负责人。

结构性条件（「复现与结构性修改」；C2-1 与 C3-1 同因复发）：上表每项效果对一行是否成立，只取决于该行的类别（K1–K4，由所属实体的声明、行值与是否在途决定），不取决于由哪一阶段认领该行。产生这些效果的实现只有一处；认领阶段只决定对行的操作（删除或改写）与计入哪个计数字段。不以编译期拒绝专用事件实体上的 `@pii` 或 `ExternalBlobRef` 来消除冲突（B-04、固定约束 5）。

验证方法（替换按维度断言最终状态的做法，后者已两次漏检）：差分对照。同一 schema 中放一个与 E 列结构相同的事实实体 F（相同的 `@pii` 与 `ExternalBlobRef` 列；E 与 F 上各挂一个同形的数据型计数），向 E、F 写入同值的行，每个主体的 blob 内容不同。擦除后逐项比较 E 与 F 的全部可观察量：行的去留、提交的变更事件（种类、记录名、条数）、派生计数、blob 存储、hook 快照、`records` 条目与计数字段。允许的差异只有上表写明的几项：`Pseudonymize` 下 K1 被删除而 F 的行被改写（事件为 `Delete` 对 `Update`，以及由此带来的派生计数差异）、计入的计数字段不同、在途行保留。网格为 {独立, 尾部} × {`Erase`, `Pseudonymize`}，覆盖 K1 与 K4；K2 另断言 `Delete` 事件被传播且没有 blob 与快照。SQLite 与 PostgreSQL、native 与 js 都要通过。

**REQ-06 的口径**（第 11 圈运行期复评写入；依据第 8、9 圈验收的裁定与本轮核验，证据 `evidence/cycle-11/review/`）。

REQ-06 的三句「交互派发内取本次派发的 `now_ms`」「其它入口取 `Controller` 时钟在该事务开始时的读数」「同一事务内多次取值相同」适用于 REQ-05 的人口（经 D-04 入口建出的行）。它们没有规定下列组合，按固定约束 5 取舍如下：

1. 业务事务内的派发。`BusinessTransactionScope::dispatch` 在基线上就自读本次派发的 `now_ms`，用作事件行时间与处理器读到的时间。派发建出的行取该值；业务事务自身的直接写入、其传播与提交时第 1 阶段及审计写入取事务开始时的读数。因此一个业务事务内可以有多个值，每个值与产生它的派发或事务一一对应。理由：行的时间与引起它的事件时间一致；改取事务开始时的读数会改变业务事务内派发的事件时间，超出本任务。由 `src/now_ms_default_insert_paths_test.mbt` 的业务事务派发组固定（第 8 圈变异 M13 被其拒收）。
2. 接受调用方 `now_ms` 或跨多个事务的操作：保留期维护、一次触发器排空、外部流程结算、定时触发执行。取调用方给出的值，未给出时在操作开始时读一次，操作内各事务共用。理由：这些操作的计算（如 TTL 截止）已在整个操作内用同一个时间，建行取同一值才使每个事务内只有一个值；派发本身也是在重试循环之外读一次、各次重试共用。
3. 应用异步返回与迁移重建的事务：计算读到的 `now_ms` 随之改为该事务开始时的读数（此前每个上下文或传播各读一次）。项目权威文档与公开接口文档注释都没有规定这些路径上计算读到的时间（本轮检索 `docs/architecture/`、`docs/agent-project-profile.md`、`ComputationContext::new` 的注释），既有测试无一改变，接受。
4. 迁移回填已有行与重建新行在同一个迁移事务内各读一次时钟（`migrate.mbt:837` 与 `recompute_executor.mbt:243`，相隔数条语句）。回填不在 REQ-05 的人口内，且 Task 要求其现有行为不变，不作为缺陷。
5. 合并记录的声明优先次序。入口解析 `NowMs` 时取与存储层取 `Literal` 相同的次序：记录自身的声明在前，合并记录（`common_properties`）的声明在后，第一个带默认值的声明决定。输入自身声明 `NowMs`、合并公共属性同名声明 `Literal` 时，入口取时钟值；反之取 `Literal`。该组合可编译、可达，本轮探针确认现行为如此；但把次序反过来的变异不被任何既有测试拒收（`evidence/cycle-11/review/merged-default-precedence-probe.txt`）。入口的这份次序是存储层同一规则的第二个实现，按 `.agents/skills/escaped-defect/SKILL.md` 第 3 节「第二写者」须由测试绑定：列入 M-03 第 2 步的完成条件。直接调用 `ERStorage` 时，输入自身的 `NowMs` 对存储层不可见，存储层取合并公共属性的 `Literal`；这是 D-06 已写明的「直接调用不解析 `NowMs`」的基线行为，范围外（OOS-06）。
6. `DefaultValueSpec::NowMs` 的文档注释（`src/core/property.mbt`）是这一规则的公开陈述，须与本节第 1、2 条一致：现文「otherwise to the `Controller` clock as read when the transaction started」不覆盖第 2 条的操作。列入 M-03 第 2 步的完成条件。

## 3. 决定登记

- **D-01 单一权威分类。** 在 `src/core` 的 `Schema` 上提供两个判定：某实体 / 某关系是否「事件折叠目标」，定义为它是某个 `BindingTarget::Entity` / `BindingTarget::Relation` 绑定的目标且该绑定的规格 `is_event_based()`。与现有派生缓存同样在编译时算好。「状态派生视图」= `is_derived_*` 为真且不是事件折叠目标。`is_derived_entity` / `is_derived_relation` 的对外行为不变。理由：行能否由其它现存状态重建取决于规格，而规格已有现成谓词。被否：在擦除、retention 各自的调用点按规格匹配（同一事实多处推导）。若错：返工限于 M-01。
- **D-02 擦除。** 事件折叠出的实体与关系从擦除的跳过集合中移出，走与事实实体、事实关系相同的路径；状态派生视图继续跳过。理由：其源事件可能已被擦除或过期，它是该数据的权威副本（H2）。被否：编译期拒绝在其上声明 `@pii`（会使事件折叠出的实体无法承载个人数据，而这正是它的常见用途）。若错：返工限于 M-01 第 2 步。
- **D-03 retention。** 事件折叠出的实体按事实实体执行 retention。状态派生视图上的 `Entity.retention` 在 `Schema::compile` 报 `SchemaError::InvalidRetention`，检查放在绑定已知之后。理由：视图的行由源决定，对它单独清理会被下一次重算推翻，该声明无法兑现。被否：保留静默跳过（基线行为，属本任务要消除的类别）。若错：返工限于 M-01 第 1 步。
- **D-04 建行的单一入口。** `src/runtime` 内设一组内部建行函数（单行、批量、关系、按键 upsert、按键 ensure），依次完成：解析时钟默认值 → RSM 初值物化 → 调用存储层。`src/runtime` 中现有的 20 处存储层建行调用全部改经这组函数；之后在这组函数之外，`src/runtime` 非测试代码对存储层建行 API 的直接调用数为 0。理由：缺陷的机制是手工逐点调用漏项（20 处中 7 处没有物化）；只补漏掉的点会在下一个新增调用点复发。被否：逐点补调用。若错：返工限于 M-02。
  入口解析出的时钟默认值与 RSM 初值是**仅插入值**：它们只作用于本次调用新插入的行，不作用于调用命中的已有行。各形态命中已有行时的行为：

  | 形态 | 命中已有行时 | 由哪一层保证 |
  |---|---|---|
  | 单行建行、批量建行 | 无 `Entity.identity` 时不存在命中；有 `Entity.identity` 时存储层 `ON CONFLICT DO NOTHING` 后回查，已有行原样返回 | 存储层现有行为 |
  | 关系建行 | 每次调用都产生一条新链接，仅插入值作用于它：`ManyToMany` 联结表对同一对端点再插一行；内联外键关系改写宿主行上的外键，即旧链接被新链接取代（读码，`evidence/d1/slice-report.md` B2） | 存储层现有行为 |
  | 按键 ensure | 已有行不被修改 | 存储层现有行为（`ensure_record_by_key_in_tx`，评审读码确认） |
  | 按键 upsert | 已有行只被调用方显式提供的键更新；仅插入值不进入更新补丁 | 存储层：`upsert_by_key_in_tx` 增加一个可选的「仅插入字段」参数，只进入插入列，不进入冲突分支的更新补丁；入口把解析出的时钟默认值与 RSM 初值经该参数传入 |

  按键 upsert 一行的依据：评审实验 `evidence/d0/review/zz_review_u_test.mbt` 与 `review-u.log` 证明，把仅插入值混入调用方字段会使冲突分支改写已有行的时钟列并把状态与版本写回初值（存储层冲突分支把调用方字段的每个键写入更新补丁，`src/storage/concurrency_primitives.mbt:1083-1099`）。该分支在运行时只在两个事务并发首插同一自然键时命中。
- **D-05 RSM 初值在插入时物化。** 经 D-04 入口建出的行，其 `Create` 变更事件已带初始状态与初始版本；不再出现只为补初始状态或初始版本的 `Update`（RSM 拥有的非状态列、带 `compute_value` 的状态节点在建行后由状态机补写属现有设计，不在此列）。理由：订阅者不应观察到状态为 NULL 的中间行；非空约束应可声明。被否：保留「插入后由 RSM 首次计算补齐」（基线行为，H1）。若错：返工限于 M-02。
- **D-06 `NowMs` 在 D-04 入口解析。** 规则同 `Literal`：仅键缺失时填入。时钟值由调用方上下文传入：交互派发内为本次派发的 `now_ms`；其它入口为 `Controller` 时钟在事务开始时的一次读数。存储层不取得时钟，`ERStorage` 的直接调用不解析 `NowMs`，在 `DefaultValueSpec::NowMs` 的文档注释中写明；存储层唯一的改动是 D-04 表中按键 upsert 的「仅插入字段」参数（可选参数，既有调用点不变）。理由：时钟是运行时端口，存储层没有也不应有时钟。被否：给存储层 11 个公开建行 API 增加时钟参数。若错：返工限于 M-02。
- **D-07 隔离级在 BEGIN 前保守定级。** `src/core` 在编译计划时算出 schema 级的「最高要求隔离级」（存在任一 `binding_requires_serializable` 的绑定时为 `Serializable`），随计划提供。`Controller::dispatch` 在选定隔离级处，对「非查询且已注册处理器」的交互取计划隔离级与该值的较高者。`isolation_override` 的优先级不变。不新增 `RequireSerializableRetry` 的抛出点。理由：处理器的写集对编译器不可见，健全的做法是按可能写任何记录处理；事务中途升级违反 Pass 6「BEGIN 前定级」的契约（`docs/architecture/compiler-backward-inference-and-annotations.md:115-121`）。被否：处理器返回后核对实际变更再重试升级。适用入口是 `Controller::dispatch`；`BusinessTransactionScope::dispatch` 在外层事务的隔离级内执行，按 Task 的范围判定不在本决定之内。若错：返工限于 M-03 第 1 步。
- **D-08 空处理器。** 逐个核实后删除；核实方法是删除后 `handler_closure_violations()` 的既有断言与该文件全部测试仍通过。
- **D-09 台账。** 每个缺陷一条：事件折叠实体的 PII 擦除、事件折叠实体的 retention、建行路径的 RSM 初值、`NowMs` 默认值、带处理器交互的隔离级。定级由工作者按协议判定并写入台账。

## 4. 风险清单

均不属于立项期义务：每条被证伪时的返工都限于所在里程碑。

- **R-01**（已退休，第 1 圈）：同一实体是否可能同时是事件折叠绑定与状态派生绑定的目标。依赖 D-01。消除：M-01 第 1 步以测试确认现有的唯一拥有者校验（`SchemaError::DuplicateDerivedOwner`，`src/core/compile.mbt:2355-2368`，评审读码）拒绝同一目标的第二个拥有者。分支：若测试表明混合可达，记录证据并提请复评；不由本任务自行决定拒绝哪些声明。
- **R-02**（已退休，第 5 圈）：自定义事件实体中的主体行在擦除后是否留存（REQ-03）。消除：M-01 第 2 步复现或证伪。分支：见 REQ-03。已复现（第 2 圈）；按第 2 节「REQ-03 的口径」修复并通过验收后退休。
- **R-03**（已退休，第 1 圈）：既有测试中还有多少个 schema 在状态派生视图上声明了 retention。依赖 D-03。消除：M-01 第 1 步实现拒绝后跑全套测试取得清单。分支：断言了跳过行为的进入允许变更清单；只是顺带声明的，移除该声明并进入清单。
- **R-04**（已退休，第 6 圈；清单为空：修复后未改任何既有测试，全套 native 734/734、js 733/733 通过，`evidence/cycle-6/acceptance/ci-97969f5.txt`）：既有测试中有多少个断言了「`Create`（状态 NULL）+ `Update`」的事件形态，以及 RSM 首次计算在行已带初值时是否还会发出多余的 `Update`。依赖 D-05。消除：M-02 第 1 步在事件轨 `Transform` 路径上实现后跑全套测试。分支：断言旧形态的进入允许变更清单；多余的 `Update` 属本步缺陷。
- **R-05**（已退休，第 10 圈；清单一项：`v2_runtime_contracts_test.mbt` 的 Pass 6 直接派发测试，四处断言，已进入允许变更清单；其余既有测试一行未改，干净克隆上全套 native 803/803、js 802/802 通过，`evidence/cycle-10/acceptance/ci-01071de.txt`）：既有测试中有多少个对带处理器交互断言了 `ReadCommitted` 或特定 `attempts`，且其 schema 含要求 `Serializable` 的绑定。依赖 D-07。消除：M-03 第 1 步实现后跑全套测试（含 PostgreSQL）。分支：进入允许变更清单。PostgreSQL 上既有并发测试因隔离级提高而出现序列化失败时：该测试允许重试的，重试后通过即成立；该测试以 `max_retries=0` 或固定 `attempts` 断言了不重试的，进入允许变更清单并改为断言重试后的结果（`Serializable` 事务需要重试是正确行为）。仅当提高后的隔离级使某条核心目标不可达时提请复评。
- **R-06**（已退休，第 12 圈；三个里程碑的比对均为空，最终在推送后的干净克隆 `b9af9ac` 上 sqlite 与 postgres 两行与基线逐字节相同，`evidence/cycle-12/acceptance/snapcmp-b9af9ac.txt`）：本任务的改动是否使 `AXIOM_Q06_SNAPSHOT` 漂移。依赖 D-01 至 D-07：D-01 触及迁移清单读取的派生判定（`src/migration/manifest.mbt`），D-04、D-05 改变建行的事件形态与列值，D-07 在计划上新增字段。快照只被打印、不被任何测试断言，所以每个里程碑的验收命令都包含快照两行与基线的比对（命令见第 5 节「共同字段」）。消除：三个里程碑各自比对为空后退休。分支：出现漂移时，它是所在步的阻塞缺陷——定位引入漂移的改动；D-01 的分类不进入清单编码，D-07 的字段不进入清单编码与任何被快照的文本；若漂移来自 D-05 对快照场景中某行事件形态的正当改变，记录证据并提请复评（改变快照基线属于改变 REQ-11 的承重条件，不由工作者或验收者决定）。
- **R-07**（已退休，第 7 圈；`src/storage/upsert_insert_only_fields_test.mbt` 与 `src/runtime/row_insert_wbtest.mbt` 在 SQLite 与 PostgreSQL、native 与 js 上通过，冲突分支的单点变异使其失败，`evidence/cycle-7/acceptance/`）：按键 upsert 的「仅插入字段」在冲突分支上是否如 D-04 表所述。依赖 D-04、D-06。消除：M-02 中以存储层冲突分支上的确定性测试确立（对已存在的键再次 upsert，断言时钟列、状态与版本不变，调用方显式提供的键被更新）；该测试是 M-02 的验收对象。分支：若存储层无法在同一条语句内区分两类字段，改为入口在冲突时回查并只提交调用方字段，仍须通过同一测试。
- **R-08**（已退休，第 2 圈）：事件折叠目标中未被探针执行过的成员。探针与立项实验只执行了同步的事件轨 `Transform`。`is_event_based()` 为真且目标为实体或关系的还有事件型 `Custom` 与带 `async_config` 的变体；后者的异步返回在返回值为整组记录时会整体删除并重建目标记录（`src/async_computations/handle.mbt:181-205, 295-346`，读码；是否整体替换取决于回调在运行时返回什么，编译期不可知）。依赖 D-01、D-02、D-03。消除：M-01 第 1 步以测试确认这两类成员可达，并确认 retention 与擦除在执行的那一刻对它们的行与对同步成员一致。分支：它们与同步成员同样在核心目标 1 的覆盖之内，覆盖不因本风险缩小；执行时刻行为不一致即为所在步的缺陷。此后的异步返回重新写入记录，是回调产生的新写入，与应用代码在擦除之后再次向事实实体写入同类数据属同一情形，记录事实，不作为缺陷。若测试表明这使某条声明在这类目标上实质无法兑现，记录证据并提请复评；是否限制这类声明属于改变核心目标的覆盖，由负责人决定，不由循环决定。
- **R-09**（已退休，第 12 圈；推送后的干净克隆 `b9af9ac` 上 `bash scripts/ci.sh` 退出 0：wasm-gc 82/82、native 807/807、js 806/806，覆盖 native / js × SQLite / PostgreSQL 与 `src/core` 的 wasm-gc，`evidence/cycle-12/acceptance/ci-b9af9ac.txt`）：未实测的后端与目标组合。立项实验覆盖 native + SQLite、js + SQLite、native + PostgreSQL；js + PostgreSQL 未跑，`src/core` 的编译期拒绝（契约 1）未在任何目标上以红测试跑过（含 wasm-gc）。消除：M-01 第 1 步的验收命令包含 `moon test --target wasm-gc src/core`，各里程碑的 `bash scripts/ci.sh` 覆盖 js + PostgreSQL。分支：某一组合上行为不同即为所在步的缺陷。

## 5. 验收契约

**共同字段。** 信任基：MoonBit 工具链、`scripts/ci.sh`、`scripts/escape-proof.sh`、隔离的 PostgreSQL 测试容器。未知即失败。残余容忍 0（抄自 Task）。

**资格化方式。**
- A 类判定器是「红测试 + `escape-proof.sh`」。正反对照已在立项实验中完成（`evidence/d1/slice-report.md` A）：基线上通过的既有测试判 `green`；引用不存在符号的测试判 `red [compile-failure]`；5 个按 REQ-09 写成的红测试判 `red [test-failure]`，且失败都落在目标断言上。修复后同一测试转绿由各步验收确认。
- B 类判定器是「一次性检索得到人口 + 逐点归类」。人口的完整性对照：契约 2 的 20 处已由评审对照 `src/storage/pkg.generated.mbti` 的公开方法核对无遗漏；契约 1 的检索按函数名，另加经 `derived_entities()` / `derived_relations()` 读取同一分类的 3 处。归类由验收者对照代码独立重做，不采信工作者的归类。
- 快照比对：`bash docs/axiom-honoured-declarations/evidence/d1/logs/snapcmp.sh docs/axiom-honoured-declarations/evidence/d0/baseline-ci-7a476fd.log <新 CI 日志>`，退出码 0 为一致。正反对照：未改动的树退出 0；改动 1 字节或空日志退出 1。**每个里程碑的验收命令都包含它。** 该命令在干净克隆中按上述相对路径可用：基线日志与脚本都已入库，并在 `d80e696` 之后的干净克隆中对 `evidence/d1/review/ci-d80e696.txt` 运行确认退出 0（`evidence/d2/snapcmp-clean-clone.txt`）。
- 证据文件的入库：仓库 `.gitignore` 忽略 `*.log`。本任务目录下已有的 `.log` 证据已用 `git add -f` 入库；此后各角色新写的文本证据一律用 `.txt` 扩展名，使干净克隆中能读到设计与验收记录引用的每个证据文件。

**立项实验的实测**（`evidence/d1/slice-report.md`，基线 `acc5898`，产品代码同 `7a476fd`）：
- 5 个红测试 × {native + SQLite，js + SQLite，native + PostgreSQL} 共 15 次 `escape-proof.sh` 运行：`red [test-failure]` 15，`red [compile-failure]` 0，`green` 0，未知 0。单次运行中位 11 秒（native 11、js 4、PostgreSQL 11）。红测试源码 `evidence/d1/red/d1_red_slice_test.mbt`，位于根包 `src`（`src/runtime` 不能导入 `computations`）。
- 完整 `bash scripts/ci.sh`：退出码 0，`wasm-gc 74/74`、`native 650/650`、`js 649/649`，墙钟 149 秒；快照两行与基线逐字节相同。

### 契约 1（核心目标 1）

- A 类：新增测试覆盖 `erase_subject` 的 `Erase` 与 `Pseudonymize` × {事件折叠实体、事件折叠关系、状态派生视图、事实实体对照}；`maintain_entity_retention` 的 `Ttl` 与 `Cap` × {事件折叠实体、事实实体对照}；`Schema::compile` 对状态派生视图 retention 的拒绝（`src/core`，含 wasm-gc）；REQ-03 的复现或证伪；R-08 的两类成员。命令：`moon test --target native` 与 `--target js`（相关包，SQLite 与 PostgreSQL），`moon test --target wasm-gc src/core`，快照比对。每项修复附 `escape-proof.sh` 的 `red [test-failure]`。
- B 类：人口 = `src/**` 非测试代码中 `is_derived_entity(` / `is_derived_relation(` 的调用点，加上经 `derived_entities()` / `derived_relations()` 读取同一分类的读取点。归类依据：该处的语义是否取决于「行能否由现存状态重建」。通过标准：每处有归类与依据；判为「取决于」的全部读取 D-01 的判定。
- 真实切片上的运行：成员 1（retention `Ttl`）与成员 2（`Erase`）各 3 次运行，6 次全部 `red [test-failure]`（行数 3≠1、1≠0）。人口 19 处（检索 16 + 读取点 3）全部试归类：3 处自身取决于可重建性（`retention.mbt:466`、`compliance.mbt:1342`、`1378`）；6 处自身不取决于、但其下游消费者取决于（`protocol.mbt:1635`、`1639`、`1785`、`1793` 供给擦除的跳过判定；`manifest.mbt:3211`、`3270` 供给 `diff.mbt:4132-4148` 的接管检查，该检查假定目标可重建）；10 处不取决于（单一写者约束或定义）。清单在 `slice-report.md` B1。迁移接管检查属 Task 划定的范围外（迁移重建与擦除的交互），本任务不改它的行为，归类时记录。单位成本：实验执行者按批读码，均摊每处不足 1 分钟；这是工具节奏，不代表验收者独立归类的成本，后者假设每处 2 分钟。

### 契约 2（核心目标 2）

- A 类：对下列每条路径，新增测试断言「`Create` 事件带初始状态与版本、不出现只为补初始状态或版本的 `Update`、非空状态列不报错」与「`NowMs` 缺省键被填为事务时钟值、显式值与显式 Null 保持」：处理器内建行、`Controller` 直接建行与批量、业务事务内建行与批量、`dispatch_event_source`、事件轨 `Transform` 建行、按键 upsert、按键 ensure、带属性的关系建行（带属性的关系总是存为联结表）。内联外键关系没有属性列，不能挂 RSM，也没有可带默认值的列，在 B 类清单中归为「目标不可能挂 RSM」，不要求测试。另加 R-07 的冲突分支测试。命令同契约 1（不含 wasm-gc），含快照比对。
- B 类：人口 = `src/**` 非测试代码中、`src/storage` 之外对存储层建行 API 的调用点。通过标准：全部位于 D-04 的入口函数内。人口之外另有两类建行须在归类清单中列出并写明依据：`src/async_computations` 与 `src/migration` 中直接拼写的 INSERT（评审读到的目标均为框架内部表、影子表与字典表）；存储层内部经外键字段隐式建立关系的路径。
- 真实切片上的运行：成员 3（事件轨 `Transform` + 非空状态列）与成员 4（`NowMs`）各 3 次运行，6 次全部 `red [test-failure]`（`NotNullViolation`、Null≠5000）。人口 20 处全部试归类：13 处之前有物化调用，7 处没有；7 处中 `controller.mbt:4624` 不插入任何行。各处的目标、能否挂 RSM、命中已有行时的行为见 `slice-report.md` B2；其中「能否挂 RSM」一列除两处由探针执行确认外均为读码。单位成本：同契约 1 的说明。

### 契约 3（核心目标 3）

- A 类：新增测试断言带处理器的非查询交互在含要求 `Serializable` 的绑定的 schema 中 `DispatchResult.isolation == Serializable`、处理器内 `current_isolation()` 一致、`attempts == 1`；无处理器的交互与查询交互隔离级不变；`isolation_override` 仍然生效。SQLite 与 PostgreSQL 各一。
- B 类：`bash scripts/ci.sh` 退出码 0；`moon info && moon fmt` 后 `git status` 干净；`git diff 7a476fd..HEAD` 中被修改的既有测试与允许变更清单逐项一致；快照比对退出码 0；增量中无下游业务词汇；`gh pr view axiom-honoured-declarations --repo fluxionlab/axiom --json baseRefName,state` 显示 PR 指向 `main`、未合入。最后一圈的干净克隆取自推送后的 `origin/axiom-honoured-declarations`，其余各圈取自任务 worktree 的最后一个提交。
- 真实切片上的运行：成员 5（隔离级）3 次运行全部 `red [test-failure]`（`ReadCommitted`≠`Serializable`）；测试在第一条断言处失败，处理器内 `current_isolation()` 的断言在基线上未执行到（该值在基线上为 `ReadCommitted`，见 `evidence/d0/probe/run.log`）。完整 CI 与快照比对见上方实测。

## 6. 圈计划

进度量：`open-reqs(down)`，尚未被验收者判定成立的 REQ 条数，初值 11。

- **M-01 事件折叠实体是权威状态**（REQ-01–04；与之相关的 REQ-09、REQ-10 部分）。状态：已完成（第 5 圈验收，实际 5 圈）。前置：无。退休 R-01、R-02、R-03、R-08，以及 R-06、R-09 在本里程碑的部分。验收：契约 1 全部命令（含快照比对）。估算 3 圈；第 4 圈复评修正为 5 圈（已用 3 圈验收与 1 次复评，再计 1 圈返工验收）。
  - 第 1 步（竖切）：D-01 的分类贯通到 retention——事件折叠实体的 `Ttl` 与 `Cap` 生效，状态派生视图的声明在编译期被拒绝，Invariant B 测试按清单修改；R-01、R-03、R-08 退休；台账一条。完成条件：对应测试红转绿，`src/core` 三目标与相关包两目标测试通过，快照比对退出码 0。
  - 第 2 步：擦除——事件折叠实体与关系的两种模式；REQ-03 复现或证伪（R-02 退休）；契约 1 的 B 类归类完成；台账一条。
- **M-02 写入路径一致兑现列声明**（REQ-05–06）。状态：已完成（第 9 圈验收，实际 4 圈：第 6、7、8、9 圈）。前置：无（与 M-01 无代码依赖，顺序执行）。退休 R-04、R-07，以及 R-06 在本里程碑的部分。验收：契约 2 全部命令（含快照比对）。估算 4 圈；第 4 圈复评修正为 5 圈（依据 M-01 实测：2 步用了 3 圈验收）。
  - 第 1 步（竖切）：D-04 的入口建立，事件轨 `Transform` 与 `dispatch_event_source` 两条路径经由它，RSM 初值在插入时物化；R-04 退休。
  - 第 2 步：其余 18 处调用点迁入入口，按键 upsert 的仅插入字段（R-07 退休），带属性的关系建行；契约 2 的 B 类计数归零；RSM 初值的台账一条。
  - 第 3 步：`NowMs` 在入口解析，覆盖契约 2 列出的全部路径；台账一条。
- **M-03 隔离级与交付**（REQ-07、08、11）。状态：已完成（第 12 圈验收，实际 2 圈验收：第 10、12 圈，另含第 11 圈复评）。前置：M-01、M-02。退休 R-05，以及 R-06、R-09 的剩余部分。验收：契约 3 全部命令。估算 3 圈。
  - 第 1 步：D-07；R-05 退休；台账一条。
  - 第 2 步：D-08；全仓门禁；推送分支并开 PR。第 11 圈复评另加三项完成条件（依据见第 2 节「REQ-06 的口径」第 5、6 条与账本 N-13、N-14）：合并记录默认值优先次序的测试，且把次序反过来的变异被它拒收；`DefaultValueSpec::NowMs` 文档注释与该口径一致；本任务台账按验收记录「下一步要达成的结果」第 8 条清除任务内部代号。PR 描述以 `Refs #23`、`Refs #24` 关联 issue，不写关闭关键字后接 issue 引用，并按台账协议点出 `mechanism: admission-policy` 在本任务内出现两次（整改 issue 由负责人决定，本任务不开）。

## 7. 估算与硬预算

- `C` = 14（第 11 圈复评核对后不变：已用 11 圈，含本次复评；M-03 第 2 步验收 1 圈、返工余量 1 圈、再留 1 圈余量。实测 M-01 5 圈、M-02 4 圈、M-03 第 1 步 1 圈）。
- 历次：14（第 4 圈复评修正；旧值 10，依据「7 步各 1 圈，每个里程碑另计 1 圈返工」）。
  - 实测：M-01 的 2 步用了 3 圈验收（第 2 步连续两次不接受），另加 1 次复评计 1 圈。
  - 修正后的计数：
    - 已用 4 圈；
    - M-01 余 1 圈；
    - M-02 共 5 圈（3 步，每步约 1.5 圈）；
    - M-03 共 3 圈；
    - 再留 1 圈余量。
  - 下一次核对点：M-01 判 `已完成` 时，比较实际圈数与 5。
- 实测单位成本（`evidence/d1/slice-report.md`）：一次红证明 11 秒（中位，15 次）；完整 CI 149 秒；快照比对不足 1 秒。验收的固定成本（干净克隆 + 完整 CI + 快照比对）据此约 3 分钟机器时间。
- 本执行环境下子 agent 的实测墙钟：首次立项评审约 17 分钟；立项实验（5 个红测试的编写与 15 次运行、39 处调用点试归类、一次完整 CI）约 15 分钟。据此假设每步工作者 30–60 分钟、每圈验收 20–30 分钟；这两项是假设，M-01 第 1 步结束时以实测替换。
- 硬预算：外部付费 `USD 0`（来源：Task 价值判断）。已用 0。
