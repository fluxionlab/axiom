```text
status: 立项中
design-round: 1/3
cycle: 0/9
current-milestone: M-01
milestones: 0/3
risks: 0/6
progress: open-reqs(down): 11
reentries: 0
next-step: 待评审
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

其余候选由 R-03、R-04、R-05 的退休步骤产生。

## 3. 决定登记

- **D-01 单一权威分类。** 在 `src/core` 的 `Schema` 上提供两个判定：某实体 / 某关系是否「事件折叠目标」，定义为它是某个 `BindingTarget::Entity` / `BindingTarget::Relation` 绑定的目标且该绑定的规格 `is_event_based()`。与现有派生缓存同样在编译时算好。「状态派生视图」= `is_derived_*` 为真且不是事件折叠目标。`is_derived_entity` / `is_derived_relation` 的对外行为不变。理由：行能否由其它现存状态重建取决于规格，而规格已有现成谓词。被否：在擦除、retention 各自的调用点按规格匹配（同一事实多处推导）。若错：返工限于 M-01。
- **D-02 擦除。** 事件折叠出的实体与关系从擦除的跳过集合中移出，走与事实实体、事实关系相同的路径；状态派生视图继续跳过。理由：其源事件可能已被擦除或过期，它是该数据的权威副本（H2）。被否：编译期拒绝在其上声明 `@pii`（会使事件折叠出的实体无法承载个人数据，而这正是它的常见用途）。若错：返工限于 M-01 第 2 步。
- **D-03 retention。** 事件折叠出的实体按事实实体执行 retention。状态派生视图上的 `Entity.retention` 在 `Schema::compile` 报 `SchemaError::InvalidRetention`，检查放在绑定已知之后。理由：视图的行由源决定，对它单独清理会被下一次重算推翻，该声明无法兑现。被否：保留静默跳过（基线行为，属本任务要消除的类别）。若错：返工限于 M-01 第 1 步。
- **D-04 建行的单一入口。** `src/runtime` 内设一组内部建行函数（单行、批量、关系、按键 upsert、按键 ensure），依次完成：解析时钟默认值 → RSM 初值物化 → 调用存储层。`src/runtime` 中现有的 20 处存储层建行调用全部改经这组函数；之后在这组函数之外，`src/runtime` 非测试代码对存储层建行 API 的直接调用数为 0。理由：缺陷的机制是手工逐点调用漏项（20 处中 7 处没有物化）；只补漏掉的点会在下一个新增调用点复发。被否：逐点补调用。若错：返工限于 M-02。
- **D-05 RSM 初值在插入时物化。** 经 D-04 入口建出的行，其 `Create` 变更事件已带初始状态与初始版本；不再有随后的补初值 `Update`。理由：订阅者不应观察到状态为 NULL 的中间行；非空约束应可声明。被否：保留「插入后由 RSM 首次计算补齐」（基线行为，H1）。若错：返工限于 M-02。
- **D-06 `NowMs` 在 D-04 入口解析。** 规则同 `Literal`：仅键缺失时填入。时钟值由调用方上下文传入：交互派发内为本次派发的 `now_ms`；其它入口为 `Controller` 时钟在事务开始时的一次读数。存储层不变，`ERStorage` 的直接调用不解析 `NowMs`，在 `DefaultValueSpec::NowMs` 的文档注释中写明。理由：时钟是运行时端口，存储层没有也不应有时钟。被否：给存储层 11 个公开建行 API 增加时钟参数。若错：返工限于 M-02 第 2 步。
- **D-07 隔离级在 BEGIN 前保守定级。** `src/core` 在编译计划时算出 schema 级的「最高要求隔离级」（存在任一 `binding_requires_serializable` 的绑定时为 `Serializable`），随计划提供。`Controller::dispatch` 在选定隔离级处，对「非查询且已注册处理器」的交互取计划隔离级与该值的较高者。`isolation_override` 的优先级不变。不新增 `RequireSerializableRetry` 的抛出点。理由：处理器的写集对编译器不可见，健全的做法是按可能写任何记录处理；事务中途升级违反 Pass 6「BEGIN 前定级」的契约（`docs/architecture/compiler-backward-inference-and-annotations.md:115-121`）。被否：处理器返回后核对实际变更再重试升级。若错：返工限于 M-03 第 1 步。
- **D-08 空处理器。** 逐个核实后删除；核实方法是删除后 `handler_closure_violations()` 的既有断言与该文件全部测试仍通过。
- **D-09 台账。** 每个缺陷一条：事件折叠实体的 PII 擦除、事件折叠实体的 retention、建行路径的 RSM 初值、`NowMs` 默认值、带处理器交互的隔离级。定级由工作者按协议判定并写入台账。

## 4. 风险清单

均不属于立项期义务：每条被证伪时的返工都限于所在里程碑。

- **R-01**：同一实体是否可能同时是事件折叠绑定与状态派生绑定的目标。依赖 D-01。消除：M-01 第 1 步核对编译期的唯一拥有者校验并以测试确认。分支：若允许混合，则该实体上声明 `@pii` 或 `retention` 时编译期拒绝。
- **R-02**：自定义事件实体中的主体行在擦除后是否留存（REQ-03）。消除：M-01 第 2 步复现或证伪。分支：见 REQ-03。
- **R-03**：既有测试中还有多少个 schema 在状态派生视图上声明了 retention。依赖 D-03。消除：M-01 第 1 步实现拒绝后跑全套测试取得清单。分支：断言了跳过行为的进入允许变更清单；只是顺带声明的，移除该声明并进入清单。
- **R-04**：既有测试中有多少个断言了「`Create`（状态 NULL）+ `Update`」的事件形态，以及 RSM 首次计算在行已带初值时是否还会发出多余的 `Update`。依赖 D-05。消除：M-02 第 1 步在事件轨 `Transform` 路径上实现后跑全套测试。分支：断言旧形态的进入允许变更清单；多余的 `Update` 属本步缺陷。
- **R-05**：既有测试中有多少个对带处理器交互断言了 `ReadCommitted` 或特定 `attempts`，且其 schema 含要求 `Serializable` 的绑定。依赖 D-07。消除：M-03 第 1 步实现后跑全套测试（含 PostgreSQL）。分支：进入允许变更清单；若 PostgreSQL 上出现由隔离级提高引起的序列化失败使既有并发测试不稳定，记录证据并提请复评。
- **R-06**：计划上新增的字段是否进入计划文本转储或迁移清单，从而使 `AXIOM_Q06_SNAPSHOT` 漂移。依赖 D-07。消除：M-03 第 1 步比对快照行。分支：该字段不进入清单编码与任何被快照的文本。

## 5. 验收契约

三份契约的共同字段：信任基为 MoonBit 工具链、`scripts/ci.sh`、`scripts/escape-proof.sh` 与隔离的 PostgreSQL 测试容器；未知即失败；残余容忍 0（抄自 Task）。

### 契约 1（核心目标 1）

- A 类：新增测试覆盖 `erase_subject` 的 `Erase` 与 `Pseudonymize` × {事件折叠实体、事件折叠关系、状态派生视图、事实实体对照}；`maintain_entity_retention` 的 `Ttl` 与 `Cap` × {事件折叠实体、事实实体对照}；`Schema::compile` 对状态派生视图 retention 的拒绝（`src/core`，含 wasm-gc）；REQ-03 的复现或证伪。命令：`moon test --target native` 与 `--target js`（相关包，SQLite 与 PostgreSQL），`moon test --target wasm-gc src/core`。每项修复附 `bash scripts/escape-proof.sh <pkg> <修复前提交> <过滤器>` 的 `red [test-failure]`。
- B 类：人口 = `src/**` 非测试代码中 `is_derived_entity(` / `is_derived_relation(` 的调用点。权威来源：`grep -rnE "is_derived_entity\(|is_derived_relation\(" src --include='*.mbt'` 去掉测试文件。归类依据：该调用点的语义是否取决于「行能否由现存状态重建」。
- 真实切片上的运行：探针 H2、H3 在基线上执行，2 个测试通过（即缺陷成立）。人口计数：16 处（`core/schema.mbt` 2、`migration/manifest.mbt` 2、`runtime/compliance.mbt` 2、`runtime/protocol.mbt` 9、`runtime/retention.mbt` 1）。已归类 3 处（`compliance.mbt` 2、`retention.mbt` 1：需要区分）；其余 13 处未归类，在 M-01 完成。单位成本：未计时，假设每处读码归类数分钟。

### 契约 2（核心目标 2）

- A 类：对下列每条路径，新增测试断言「`Create` 事件带初始状态与版本、无补初值 `Update`、非空状态列不报错」与「`NowMs` 缺省键被填为事务时钟值、显式值与显式 Null 保持」：处理器内建行、`Controller` 直接建行与批量、业务事务内建行与批量、`dispatch_event_source`、事件轨 `Transform` 建行、按键 upsert、按键 ensure、关系建行。
- B 类：人口 = `src/**` 非测试代码中、`src/storage` 之外对存储层建行 API 的调用点。权威来源：对 `create_in_tx`、`create_batch_in_tx`、`create_relation_in_tx`、`upsert_by_key_in_tx`、`ensure_record_by_key_in_tx`、`create_with_relations_in_tx` 及其非事务形式的一次性 `grep`。通过标准：全部位于 D-04 的入口函数内。
- 真实切片上的运行：探针 H1、H5 在基线上执行，2 个测试通过（缺陷成立）。人口计数：20 处，全部在 `src/runtime`——`controller.mbt` 9（520、555、668、3353、4318、4564、4624、4644、4840）、`business_transaction.mbt` 5（700、778、1001、1521、1558）、`protocol.mbt` 4（611、651、689、769）、`audit.mbt` 2（185、220）。其中 13 处之前有物化调用，7 处没有（`controller.mbt` 3353、4318、4624；`protocol.mbt` 4 处）；7 处中 2 处已由探针执行确认缺陷（`protocol.mbt:611`、`controller.mbt:4318`），5 处未验证。单位成本：未计时。

### 契约 3（核心目标 3）

- A 类：新增测试断言带处理器的非查询交互在含要求 `Serializable` 的绑定的 schema 中 `DispatchResult.isolation == Serializable`、处理器内 `current_isolation()` 一致、`attempts == 1`；无处理器的交互与查询交互隔离级不变；`isolation_override` 仍然生效。SQLite 与 PostgreSQL 各一。
- B 类：`bash scripts/ci.sh` 退出码 0；`moon info && moon fmt` 后 `git status` 干净；`git diff 7a476fd..HEAD` 中被修改的既有测试与允许变更清单逐项一致；`AXIOM_Q06_SNAPSHOT:sqlite=` 与 `AXIOM_Q06_SNAPSHOT:postgres=` 两行与基线日志对应行 `diff` 为空；增量中无下游业务词汇；`gh pr view` 显示 PR 指向 `main`、未合入。
- 真实切片上的运行：探针 H4 在基线上执行，1 个测试通过（缺陷成立）。基线 CI：3 个目标共 1373 个测试全部通过，快照行 4 行存在。单位成本：完整 CI 未计时，假设十分钟量级，首次验收时以实测替换。

## 6. 圈计划

进度量：`open-reqs(down)`，尚未被验收者判定成立的 REQ 条数，初值 11。

- **M-01 事件折叠实体是权威状态**（REQ-01–04；与之相关的 REQ-09、REQ-10 部分）。前置：无。退休 R-01、R-02、R-03。验收：契约 1 全部命令。估算 3 圈。
  - 第 1 步（竖切）：D-01 的分类贯通到 retention——事件折叠实体的 `Ttl` 与 `Cap` 生效，状态派生视图的声明在编译期被拒绝，Invariant B 测试按清单修改；R-01、R-03 退休；台账一条。完成条件：对应测试红转绿，`src/core` 三目标与 `src/runtime` 两目标测试通过。
  - 第 2 步：擦除——事件折叠实体与关系的两种模式；REQ-03 复现或证伪；契约 1 的 B 类归类完成；台账一条。
- **M-02 写入路径一致兑现列声明**（REQ-05–06）。前置：无（与 M-01 无代码依赖，顺序执行）。退休 R-04。验收：契约 2 全部命令。估算 3 圈。
  - 第 1 步（竖切）：D-04 的入口建立，事件轨 `Transform` 与 `dispatch_event_source` 两条路径经由它，RSM 初值在插入时物化；R-04 退休。
  - 第 2 步：其余 18 处调用点迁入入口；`NowMs`；契约 2 的 B 类计数归零；台账两条。
- **M-03 隔离级与交付**（REQ-07、08、11）。前置：M-01、M-02。退休 R-05、R-06。验收：契约 3 全部命令。估算 3 圈。
  - 第 1 步：D-07；R-05、R-06 退休；台账一条。
  - 第 2 步：D-08；全仓门禁；推送分支并开 PR。

## 7. 估算与硬预算

- `C` = 9。假设：6 步各 1 圈，每个里程碑另计 1 圈返工。本项目没有本执行环境下的实测单位成本，以上为假设；首个里程碑结束时以实测修正。
- 硬预算：外部付费 `USD 0`（来源：Task 价值判断）。已用 0。
