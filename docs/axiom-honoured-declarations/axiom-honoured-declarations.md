```text
status: 实现中
design-round: 2/3
cycle: 3/10
current-milestone: M-01
milestones: 0/3
risks: 3/9
progress: open-reqs(down): 11, 10, 8, 8
reentries: 0
next-step: 复评：M-01 第 2 步连续第二次验收不接受。C2-1 已闭合，但 84a132a 把主体的事件行整体划给事件行路径，使在自身列上声明 @pii ExternalBlobRef 的专用事件实体在擦除后遗留主体 blob（C3-1，相对 7a476fd/e5fdf95 的回归；与 C2-1 同因复发：同一行有两套擦除实现、副作用集不同），证据 evidence/cycle-3/acceptance/acceptor-probes-blob.txt；需裁定行擦除副作用集（blob、hook 快照、record_reports、传播）的口径；恢复点：M-01 开放，第 2 步返工（验收记录「下一步要达成的结果」）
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
| `README.mbt.md` 与 `src/mesh_reference_archetype_test.mbt` 中函数体为空的 `register_action` 注册 | 同左 | 注册空处理器 | 删除注册（逐个核实后；断言不变） | REQ-08 |

其余候选由 R-03、R-04、R-05 的退休步骤产生。R-03 的统计同时包含在事件折叠实体上声明 retention 且开启派发后自动清理的既有测试（D-03 之后它们清理的行数会变化）。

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
- **R-02**：自定义事件实体中的主体行在擦除后是否留存（REQ-03）。消除：M-01 第 2 步复现或证伪。分支：见 REQ-03。
- **R-03**（已退休，第 1 圈）：既有测试中还有多少个 schema 在状态派生视图上声明了 retention。依赖 D-03。消除：M-01 第 1 步实现拒绝后跑全套测试取得清单。分支：断言了跳过行为的进入允许变更清单；只是顺带声明的，移除该声明并进入清单。
- **R-04**：既有测试中有多少个断言了「`Create`（状态 NULL）+ `Update`」的事件形态，以及 RSM 首次计算在行已带初值时是否还会发出多余的 `Update`。依赖 D-05。消除：M-02 第 1 步在事件轨 `Transform` 路径上实现后跑全套测试。分支：断言旧形态的进入允许变更清单；多余的 `Update` 属本步缺陷。
- **R-05**：既有测试中有多少个对带处理器交互断言了 `ReadCommitted` 或特定 `attempts`，且其 schema 含要求 `Serializable` 的绑定。依赖 D-07。消除：M-03 第 1 步实现后跑全套测试（含 PostgreSQL）。分支：进入允许变更清单。PostgreSQL 上既有并发测试因隔离级提高而出现序列化失败时：该测试允许重试的，重试后通过即成立；该测试以 `max_retries=0` 或固定 `attempts` 断言了不重试的，进入允许变更清单并改为断言重试后的结果（`Serializable` 事务需要重试是正确行为）。仅当提高后的隔离级使某条核心目标不可达时提请复评。
- **R-06**：本任务的改动是否使 `AXIOM_Q06_SNAPSHOT` 漂移。依赖 D-01 至 D-07：D-01 触及迁移清单读取的派生判定（`src/migration/manifest.mbt`），D-04、D-05 改变建行的事件形态与列值，D-07 在计划上新增字段。快照只被打印、不被任何测试断言，所以每个里程碑的验收命令都包含快照两行与基线的比对（命令见第 5 节「共同字段」）。消除：三个里程碑各自比对为空后退休。分支：出现漂移时，它是所在步的阻塞缺陷——定位引入漂移的改动；D-01 的分类不进入清单编码，D-07 的字段不进入清单编码与任何被快照的文本；若漂移来自 D-05 对快照场景中某行事件形态的正当改变，记录证据并提请复评（改变快照基线属于改变 REQ-11 的承重条件，不由工作者或验收者决定）。
- **R-07**：按键 upsert 的「仅插入字段」在冲突分支上是否如 D-04 表所述。依赖 D-04、D-06。消除：M-02 中以存储层冲突分支上的确定性测试确立（对已存在的键再次 upsert，断言时钟列、状态与版本不变，调用方显式提供的键被更新）；该测试是 M-02 的验收对象。分支：若存储层无法在同一条语句内区分两类字段，改为入口在冲突时回查并只提交调用方字段，仍须通过同一测试。
- **R-08**（已退休，第 2 圈）：事件折叠目标中未被探针执行过的成员。探针与立项实验只执行了同步的事件轨 `Transform`。`is_event_based()` 为真且目标为实体或关系的还有事件型 `Custom` 与带 `async_config` 的变体；后者的异步返回在返回值为整组记录时会整体删除并重建目标记录（`src/async_computations/handle.mbt:181-205, 295-346`，读码；是否整体替换取决于回调在运行时返回什么，编译期不可知）。依赖 D-01、D-02、D-03。消除：M-01 第 1 步以测试确认这两类成员可达，并确认 retention 与擦除在执行的那一刻对它们的行与对同步成员一致。分支：它们与同步成员同样在核心目标 1 的覆盖之内，覆盖不因本风险缩小；执行时刻行为不一致即为所在步的缺陷。此后的异步返回重新写入记录，是回调产生的新写入，与应用代码在擦除之后再次向事实实体写入同类数据属同一情形，记录事实，不作为缺陷。若测试表明这使某条声明在这类目标上实质无法兑现，记录证据并提请复评；是否限制这类声明属于改变核心目标的覆盖，由负责人决定，不由循环决定。
- **R-09**：未实测的后端与目标组合。立项实验覆盖 native + SQLite、js + SQLite、native + PostgreSQL；js + PostgreSQL 未跑，`src/core` 的编译期拒绝（契约 1）未在任何目标上以红测试跑过（含 wasm-gc）。消除：M-01 第 1 步的验收命令包含 `moon test --target wasm-gc src/core`，各里程碑的 `bash scripts/ci.sh` 覆盖 js + PostgreSQL。分支：某一组合上行为不同即为所在步的缺陷。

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

- **M-01 事件折叠实体是权威状态**（REQ-01–04；与之相关的 REQ-09、REQ-10 部分）。前置：无。退休 R-01、R-02、R-03、R-08，以及 R-06、R-09 在本里程碑的部分。验收：契约 1 全部命令（含快照比对）。估算 3 圈。
  - 第 1 步（竖切）：D-01 的分类贯通到 retention——事件折叠实体的 `Ttl` 与 `Cap` 生效，状态派生视图的声明在编译期被拒绝，Invariant B 测试按清单修改；R-01、R-03、R-08 退休；台账一条。完成条件：对应测试红转绿，`src/core` 三目标与相关包两目标测试通过，快照比对退出码 0。
  - 第 2 步：擦除——事件折叠实体与关系的两种模式；REQ-03 复现或证伪（R-02 退休）；契约 1 的 B 类归类完成；台账一条。
- **M-02 写入路径一致兑现列声明**（REQ-05–06）。前置：无（与 M-01 无代码依赖，顺序执行）。退休 R-04、R-07，以及 R-06 在本里程碑的部分。验收：契约 2 全部命令（含快照比对）。估算 4 圈。
  - 第 1 步（竖切）：D-04 的入口建立，事件轨 `Transform` 与 `dispatch_event_source` 两条路径经由它，RSM 初值在插入时物化；R-04 退休。
  - 第 2 步：其余 18 处调用点迁入入口，按键 upsert 的仅插入字段（R-07 退休），带属性的关系建行；契约 2 的 B 类计数归零；RSM 初值的台账一条。
  - 第 3 步：`NowMs` 在入口解析，覆盖契约 2 列出的全部路径；台账一条。
- **M-03 隔离级与交付**（REQ-07、08、11）。前置：M-01、M-02。退休 R-05，以及 R-06、R-09 的剩余部分。验收：契约 3 全部命令。估算 3 圈。
  - 第 1 步：D-07；R-05 退休；台账一条。
  - 第 2 步：D-08；全仓门禁；推送分支并开 PR。

## 7. 估算与硬预算

- `C` = 10：7 步各 1 圈，每个里程碑另计 1 圈返工。
- 实测单位成本（`evidence/d1/slice-report.md`）：一次红证明 11 秒（中位，15 次）；完整 CI 149 秒；快照比对不足 1 秒。验收的固定成本（干净克隆 + 完整 CI + 快照比对）据此约 3 分钟机器时间。
- 本执行环境下子 agent 的实测墙钟：首次立项评审约 17 分钟；立项实验（5 个红测试的编写与 15 次运行、39 处调用点试归类、一次完整 CI）约 15 分钟。据此假设每步工作者 30–60 分钟、每圈验收 20–30 分钟；这两项是假设，M-01 第 1 步结束时以实测替换。
- 硬预算：外部付费 `USD 0`（来源：Task 价值判断）。已用 0。
