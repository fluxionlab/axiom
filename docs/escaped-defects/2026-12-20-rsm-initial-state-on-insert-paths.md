# 多条建行路径不物化 `RecordStateMachine` 初值：`Create` 带 NULL 状态、非空状态列报 `NotNullViolation`

```escaped-defect
issue: #23
tier: full
mechanism: event-folding
module: runtime, storage
lanes: facade-e2e, pg, contract, wbtest
status: closed
fix-commit: e00e28b
```

修复分两个提交：`d457bc2` 建立运行时的建行入口，接入事件轨 / 数据轨 `Transform` 的计算建行与 `dispatch_event_source`；`e00e28b` 把其余全部建行调用点迁入入口，并修复交互事件行、按键 upsert、关系建行、按键 ensure 四条路径。元数据块的 `fix-commit` 取后者，即全部建行调用点都经过入口的那个提交。

## Escaped defect

- 症状：记录上挂有 `RecordStateMachine`（`Properties` 绑定，拥有状态列与可选的版本列）。下列路径建行时不写初始状态与初始版本：
  - 事件轨与数据轨 `Transform` 的计算建行（`ComputationContext::create_owned_entity`）；
  - `Controller::dispatch_event_source` 向事件源实体插行；
  - 交互事件行写入 `Interaction.event_entity_name` 指名的专用事件实体；
  - `KeyedProjection` 按自然键 upsert 目标实体（`ComputationContext::upsert_owned_entity_by_key`）；
  - 计算拥有的关系建链接且关系带属性（`ComputationContext::create_owned_relation`，事件轨 `Transform` 输出关系链接）；
  - `auto_create_host` 按键 ensure 分组宿主（`ComputationContext::ensure_group_host_by_key`）。

  结果：状态列声明非空时，插入报 `NotNullViolation`，整个派发回滚；状态列可空时，先发出状态与版本都为 NULL 的 `Create`，再由状态机发出一条只为补初值的 `Update`（宿主路径上，中间还夹着一条带 NULL 状态的计数 `Update`）。订阅者观察到状态为 NULL 的中间行。处理器内 `create_fact`、`Controller` 直接建行、业务事务内建行、审计上下文建行这些路径各自调用物化函数，行为正确。
- 证据：
  - 第一次修复（`d457bc2`）的两条路径：`src/insert_time_rsm_initial_state_test.mbt` 在修复前断言失败，`NotNullViolation` 或 `"Create(status=NULL,version=NULL);Update(status=open,version=0)" != "Create(status=open,version=0)"`（`docs/axiom-honoured-declarations/evidence/cycle-6/red-insert-time-rsm-*.txt`）。
  - 第二次修复（`e00e28b`）的四条路径：`src/insert_time_rsm_initial_state_paths_test.mbt` 在修复前断言失败。非空状态列的变体在第一次派发时 `NotNullViolation`（SQLite `NOT NULL constraint failed: <表>.status`，PostgreSQL `null value in column "status" ... violates not-null constraint`）。可空的变体得到 `Create(status=NULL,version=NULL);Update[status,version](status=open,version=0)`；宿主路径得到 `Create(status=NULL,version=NULL);Update[cnt](status=NULL,version=NULL);Update[status,version](status=open,version=0)`（`docs/axiom-honoured-declarations/evidence/cycle-7/red-paths-*.txt`）。
- 层：runtime。物化函数 `materialize_rsm_initial_fields{,_batch}` 在 runtime，症状落在各建行调用点。按键 upsert 另需要存储层区分「仅插入值」，见下文修复。
- 根因（机制，而不是看得见的失败）：RSM 初值物化由每个建行调用点各自调用。`src/runtime` 非测试代码中对存储层建行 API 的 20 处调用里，13 处在调用前物化，7 处没有（其中 1 处是不插入行的空数组分支）。新增的建行调用点不会自动得到物化，漏掉的点也没有任何检查发现。这是手工逐点调用的漏项：同一条规则（新行带初始状态与初始版本）在 13 处各自实现，其余位置缺失。
- 最近的现有测试（路径；没有则写「无」和应负责的 lane）：
  - `src/computations/v21_mealy_rsm_and_atomic_init_test.mbt` 等 RSM 插入时物化的契约测试：只经处理器 `create_fact` 与 `Controller::create_fact` 建行；
  - `src/computations/transform_contract_test.mbt` 的事件轨与数据轨 `Transform` 契约测试、`src/runtime` 的事件源契约测试：建行路径正确，但目标上没有 RSM；
  - `src/computations/v2_keyed_projection_contract_test.mbt`、`src/computations/v21_ivm_auto_host_and_rsm_cas_test.mbt` 的 `auto_create_host` 测试、`src/dedicated_event_entity_erase_test.mbt`：路径相同，目标上没有 RSM；
  - 应负责的 lane：facade-e2e（需要 `computations` 的句柄）+ pg。
- 逃逸证明（escape-proof 命令与结果）：
  - 第一次修复：上述最近测试中与两条路径对应的部分在修复前提交 `7c182b1` 上原样运行，全部 green（`docs/axiom-honoured-declarations/evidence/cycle-6/escape-nearest-tests-pre-fix.txt`）。
  - 第二次修复：与四条路径对应的部分在修复前提交 `9147d1f`（产品代码同 `db8a423`）上原样运行，全部 green（`docs/axiom-honoured-declarations/evidence/cycle-7/escape-nearest-tests-pre-fix.txt`）。
  - 执行普查（第一次修复，`evidence/cycle-6/r04-census-insert-time-materialization.txt`）：在入口插桩后跑 native 全套，既有测试中没有一个经过这些路径向挂 RSM 的记录建行。
- 逃逸类别与子类：B2 缺实例。
- 类别依据：RSM 插入时物化的测试机制正常，断言值、双方言。缺的是建行路径这一族中的成员。既有测试只经处理器、`Controller` 与业务事务的单行、批量、关系建行，向挂 RSM 的记录建行（下表「既有」各行）。其余路径的测试目标上都没有 RSM，其中六处修复前已物化，另外六处不物化。
- 要补的覆盖（层、推导方法、目标文件）：
  - facade-e2e + pg：`src/insert_time_rsm_initial_state_test.mbt`（第一次修复）与 `src/insert_time_rsm_initial_state_paths_test.mbt`（第二次修复）。成员由「`src/storage` 之外对存储层建行 API 的全部调用点」派生（下表），每条此前不物化的路径 × {状态列非空, 可空} × {SQLite, PostgreSQL}，native 与 js。每例断言建行那次派发中该记录的变更事件恰为带初值的 `Create`（宿主路径另有计数 `Update`，它带的也是初值），状态机随后能从初值推进，已有行不被初值改写。
  - facade-e2e + pg（普查覆盖）：`src/insert_time_rsm_initial_state_write_api_test.mbt`。修复前已物化、此前却没有测试的六个调用点，用一个非空状态列的 schema 覆盖：处理器 `create_relation`、业务事务 `create_relation`、存储事务的单行与批量、事务审计的单行与批量。
  - contract + pg：`src/storage/upsert_insert_only_fields_test.mbt`，存储层按键 upsert 的仅插入字段在冲突分支上不进入更新。
  - wbtest + pg：`src/runtime/row_insert_wbtest.mbt`，运行时 upsert 入口在已有键上只写调用方字段。计算只在两个事务并发首插同一自然键时到达这一分支，所以在白盒测试中直接调用入口。
- 类别普查（修复后；B）。人口：`src/storage` 之外非测试代码中对存储层建行 API 的调用点，检索命令同 `docs/axiom-honoured-declarations/evidence/d1/slice-report.md` B2。修复后检索结果只剩入口内部 5 处（`src/runtime/row_insert.mbt`，每种形态一处）；原 20 处调用点全部改为调用入口（`docs/axiom-honoured-declarations/evidence/cycle-7/b2-population-e00e28b.txt`）。

  | 调用点（所在函数） | 修复前物化 | 入口形态 | 覆盖 |
  |---|---|---|---|
  | `ActionWriteContext::create_fact` | 是 | 单行 | covered（既有：RSM `initial_state_rules` 与非空插入物化契约测试、`DerivedFieldGuard` 共有属性守卫矩阵、README v2.1 示例） |
  | `ActionWriteContext::create_facts_batch` | 是 | 批量 | covered（既有：RSM `initial_state_rules` 契约测试、`DerivedFieldGuard` 共有属性守卫矩阵） |
  | `ActionWriteContext::create_relation` | 是 | 关系 | covered（本条补充：`src/insert_time_rsm_initial_state_write_api_test.mbt`；此前无测试） |
  | `Controller::dispatch` 交互事件行 | 否 | 单行 | covered（本条，第二次修复） |
  | `Controller::dispatch_event_source` | 否 | 单行 | covered（本条，第一次修复） |
  | `Controller::create_fact` | 是 | 单行 | covered（既有：RSM 契约测试三个、`facade_test.mbt` 的 `TransferCasGuard` 测试） |
  | `Controller::create_facts_batch`（空数组分支） | 不插入行 | 批量 | 不适用 |
  | `Controller::create_facts_batch` | 是 | 批量 | covered（既有：RSM `initial_state_rules` 契约测试、RSM 非空 DDL 测试） |
  | `Controller::create_relation` | 是 | 关系 | covered（既有：RSM `initial_state_rules` 契约测试、RSM 非空 DDL 测试） |
  | `BusinessTransactionScope::create_fact` / `create_facts_batch` | 是 | 单行 / 批量 | covered（既有：RSM `initial_state_rules` 契约测试） |
  | `BusinessTransactionScope::create_relation` | 是 | 关系 | covered（本条补充：`src/insert_time_rsm_initial_state_write_api_test.mbt`；此前无测试） |
  | `StorageTransactionScope::create_fact` / `create_facts_batch` | 是 | 单行 / 批量 | covered（本条补充：`src/insert_time_rsm_initial_state_write_api_test.mbt`；此前无测试） |
  | `ComputationContext::create_owned_entity` | 否 | 单行 | covered（本条，第一次修复） |
  | `ComputationContext::upsert_owned_entity_by_key` | 否 | 按键 upsert | covered（本条，第二次修复） |
  | `ComputationContext::create_owned_relation` | 否 | 关系 | covered（本条，第二次修复） |
  | `ComputationContext::ensure_group_host_by_key` | 否 | 按键 ensure | covered（本条，第二次修复） |
  | `TransactionalAuditContext::create_fact` / `create_facts_batch` | 是 | 单行 / 批量 | covered（本条补充：`src/insert_time_rsm_initial_state_write_api_test.mbt`；此前无测试） |

  后来的改动（写面收口任务 M-06）：`TransactionalAuditContext` 的两个写方法在 `29a0dd0` 删除，`StorageTransactionScope` 在 `1c2326a` 删除，各自的测试一并删除，这两行不再有对象。`BusinessTransactionScope::create_relation` 一行的测试在 `1c2326a` 改为在业务事务里派发、由处理器经 `ActionWriteContext::create_relation` 插入；直写方法在它被删除之前没有自己的测试。

  「既有」的依据（`docs/axiom-honoured-declarations/evidence/cycle-7/census-entry-call-sites-existing-tests.txt`）：
  - 入口不物化时 native 全套有 15 个既有测试失败；
  - 插桩确认每个调用点在哪些测试中物化了值；
  - 再逐个调用点单独跳过物化，表中列出的测试在该调用点被跳过时失败。

  标「本条补充」的六个调用点此前没有任何测试在挂 RSM 的记录上经过。补充测试的状态列声明非空。它在修复前后都通过（这些调用点修复前已物化），是普查覆盖，不是红证明。逐个调用点跳过物化时它都失败（`census-write-api-mutation.txt`）。

  人口之外的两类建行：
  - `src/async_computations` 与 `src/migration` 中直接拼写的 `INSERT`：目标是框架内部表（`_Outbox_`、`_ScheduledTrigger_`、异步任务表、迁移清单 / 运行状态 / 操作日志 / 锁表）、列类型升格的影子表（从原表整行复制）与字典表（`_RealDictionary_`）。这些表不在 schema 的实体与关系表中，不能挂 RSM；影子表复制的是已有行，不是新行。
  - 存储层内部经外键字段隐式建立关系：内联外键关系没有属性列（关系一旦带属性就存为联结表，`src/storage/table_map.mbt` 的布局选择），在其上声明 RSM 编译期报 `UnknownReference`（`docs/axiom-honoured-declarations/evidence/cycle-7/probe-inline-fk-relation-rsm.txt`）。宿主行本身经入口插入。
- red-first 证明（修复后；命令与结果）：
  - 第一次修复：`bash scripts/escape-proof.sh --target {native,js} src 7c182b1 'insert-time RSM initial state*({sqlite,pg})'`，四组都是 `ESCAPE-PROOF: red [test-failure]`，各 7/7 失败。
  - 第二次修复：`bash scripts/escape-proof.sh --target {native,js} src 9147d1f 'insert-time RSM initial state paths*({sqlite,pg})'`，四组都是 `ESCAPE-PROOF: red [test-failure]`，各 8/8 失败，失败落在 `Create` 事件形态或 `NotNullViolation` 上。
  - 在修复提交 `e00e28b` 上：`bash scripts/escape-proof.sh --target {native,js} src e00e28b 'insert-time RSM initial state*'`，`ESCAPE-PROOF: green`，30/30。
  - 存储层仅插入字段与运行时 upsert 入口的测试用到修复才引入的参数与包内函数，不做 red-first；它们的判别力由单点变异给出：把存储层冲突分支的更新改为取插入行，或把入口的仅插入值混进调用方字段，两组测试都失败（`docs/axiom-honoured-declarations/evidence/cycle-7/mutation-insert-only.txt`）。
- 最小 schema 复现（下游报告时必填）：不适用。本缺陷由本仓库的最小 schema 探针发现。
- 依赖缺陷（仅 C2）：不适用。

## 修复

- runtime：`src/runtime/row_insert.mbt` 是运行时唯一的建行入口，五种形态（单行、批量、关系链接、按键 upsert、按键 ensure）。每种形态在调用存储层之前依次解析：时钟默认值的位置（尚未实现）、RSM 初始状态与初始版本。`src/runtime` 中原有的 20 处存储层建行调用全部改为调用入口；写守卫与 `@secret` 收集仍在调用方，作用于调用方给出的字段。
- 入口解析出的值只作用于新插入的行：单行与批量在 `Entity.identity` 命中已有行时由存储层原样返回已有行；关系每次插入新链接；按键 ensure 命中已有行时原样返回；按键 upsert 把解析出的值作为存储层的仅插入字段传入。
- storage：`ERStorage::upsert_by_key_in_tx` 增加可选参数 `insert_only_fields`。它们进入插入的行与其 `Create` 事件（同一键在两个映射中都出现时插入仅插入值），不进入冲突分支的更新补丁；冲突分支只比较与写入调用方的 `fields`。既有调用点不变。
