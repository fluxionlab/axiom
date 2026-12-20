# 验收记录

第 7 圈验收者（M-02 第 2 步，首次验收）覆盖写入。核验对象：`axiom-honoured-declarations` 最后一个提交 `5be49f5` 的干净克隆；最后一个代码提交是 `0d234a4`。

结论：**接受**。M-02 第 2 步的结果 1–6 成立，R-07 退休，REQ-05 整条成立。M-02 保持 `开放`（还有第 3 步 `NowMs`）。下一步是 M-02 第 3 步。

## 未闭合缺陷

无。本圈没有新的缺陷卡。M-01 的卡片（C2-1、C3-1、B-06）均已闭合，不重开。

### 已核验、锁定保留的成果

- M-01 全部成果（第 5 圈记录）。本步对 `src` 的改动不触及 M-01 的文件（`git diff 9147d1f..HEAD -- src` 只有下文列出的 11 个文件）。
- M-02 第 1 步（第 6 圈记录）：
  - 入口 `insert_entity_row_in_tx`；
  - `src/insert_time_rsm_initial_state_test.mbt` 的 14 个测试。
- M-02 第 2 步：
  - `src/runtime/row_insert.mbt` 的五种入口形态，以及 `resolve_insert_row` / `resolve_insert_rows` 的解析次序；
  - 原 20 处存储层建行调用全部改为调用入口；
  - `ERStorage::upsert_by_key_in_tx` 的 `insert_only_fields`；
  - 新测试：`src/insert_time_rsm_initial_state_paths_test.mbt`（16 个）、`src/insert_time_rsm_initial_state_write_api_test.mbt`（2 个）、`src/storage/upsert_insert_only_fields_test.mbt`（2 个）、`src/runtime/row_insert_wbtest.mbt`（2 个）；
  - 台账 `docs/escaped-defects/2026-12-20-rsm-initial-state-on-insert-paths.md`。

## 根因与范围

证据在 `evidence/cycle-7/acceptance/`。

- **门禁**（干净克隆）：
  - `bash scripts/ci.sh` 退出 0。wasm-gc 81/81、native 756/756、js 755/755，墙钟 2 分 22 秒（`ci-5be49f5.txt`）。CI 之后 `git status` 干净，即 `moon info && moon fmt` 无未提交差异。
  - 快照比对退出 0，sqlite 与 postgres 都 identical（`snapcmp-5be49f5.txt`）。
  - `.mbti`：`git diff 9147d1f..HEAD -- '*.mbti'` 只有一行，`src/storage/pkg.generated.mbti` 中 `upsert_by_key_in_tx` 多出 `insert_only_fields? : Map[String, @driver.SqlValue]`。设计 D-04 预期它出现。`ci.sh` 的 native/js 零分叉校验通过。
  - REQ-10：`git diff 7a476fd..HEAD` 中被修改的既有测试仍只有 `src/runtime/v2_properties_and_routing_test.mbt`（在清单内）。本步只新增测试文件。
  - 术语：本步对 `src` 的增量中没有下游业务词汇。
- **红证明**（验收者自跑，参照 `9147d1f`；`git diff db8a423..9147d1f -- src` 为空，即产品代码同第 1 步的最后一个代码提交）：
  - `escape-proof.sh --target {native,js} src 9147d1f 'insert-time RSM initial state paths*'`：两个目标都是 `red [test-failure]`，各 16/16 失败（`red-paths-{native,js}.txt`）。
  - 脚本只打印测试日志的末 80 行。因此另在 `9147d1f` 的临时 worktree 中放入该测试文件，完整运行同一过滤器（`red-paths-full-{native,js}.txt`）。两个目标各 16 个测试逐个归因，全部落在目标断言上：
    - 8 个非空变体（四条路径 × SQLite/PG）：派发抛出 `NotNullViolation`（`:71`，派发辅助函数）；
    - 8 个可空变体：第一条事件形态断言失败（`:190`、`:366`、`:586`、`:728`），实际值都以 `Create(status=NULL,version=NULL)` 开头。
  - 修复后：同一过滤器在 `ci.sh` 的 native 与 js 全套中通过。
- **R-07 测试的判别力**（重做工作者的两个单点变异，作为确认，不是独立派生的变体）：
  - 存储层冲突分支改为从插入行取值（`caller_fields.get(k)` → `fields.get(k)`）：存储层测试 2/2 失败，均在 `:167`（`mut-acc-conflict-branch.txt`）。
  - 运行时入口把解析值混入调用方字段（传 `resolved` 代替 `fields`）：白盒测试 2/2 失败，均在 `:138`（`mut-acc-entry-upsert.txt`）。
  - 两处变异都已还原，克隆的 `git status` 干净。
- **B2 人口重算**（`b2-population-5be49f5.txt`，检索命令同 `evidence/d1/slice-report.md` B2）：
  - 5 处，全部在 `src/runtime/row_insert.mbt` 的入口函数内部，每种形态一处（`:41`、`:58`、`:81`、`:113`、`:138`）。
  - 另做两项检索，没有漏掉的调用形式：
    - 带限定名（`ERStorage::…`）的检索只命中函数定义与注释；
    - `create_with_relations*` / `update_with_relations*` 在 `src/storage` 之外没有调用。
  - 原 `controller.mbt:4623` 的空数组分支改为调用批量入口（现 `controller.mbt:4611`），经入口插入 0 行，存储层仍校验实体名。
- **人口之外两类建行**（验收者独立读码）：
  - **存储层隐式建关系**。列出 `src/storage` 非测试代码中全部 12 处 `INSERT INTO`，标明所在函数（同一文件）。
    - 写入 schema 实体表或关系表的只有 5 个函数：`create_in_tx_with_ledger`、`create_batch_in_tx_with_ledger`、`create_relation_in_tx_with_ledger`、`upsert_by_key_in_tx_inner`、`ensure_record_by_key_in_tx_inner`。它们分别对应 B2 名单中的 API。
    - 其余 7 处写字典表、全局值表与幂等表。
    - `create_in_tx` 先对每个提供的键调用 `require_column`，只写实体自身的表；关系只经内联外键列改变（`er_storage.mbt:812-838` 只为内联外键收集端点检查）。
    - 联结表只由 `create_relation_in_tx_with_ledger` 与 `*_with_relations*` 写入，而后者在 `src/storage` 之外没有调用。
    - 因此隐式建关系只可能是内联外键。工作者的执行探针表明，内联外键关系上声明 RSM 编译期报 `UnknownReference`（`evidence/cycle-7/probe-inline-fk-relation-rsm.txt`）。
  - **`src/async_computations` 与 `src/migration` 的直写 INSERT**。共 11 处，逐个核对了所在函数与目标表：
    - 框架内部表：
      - 异步任务表（`engine.mbt:194`、`243`）；
      - `_Outbox_`（`outbox.mbt:1808`）；
      - `_ScheduledTrigger_`（`scheduled_trigger.mbt:391`）；
      - 迁移清单（`manifest.mbt:4472`）；
      - 操作日志（`run_state.mbt:578`）；
      - 运行状态（`run_state.mbt:802`）；
      - 迁移锁（`lock.mbt:286`）。
    - 影子表：列升格时从原表整行复制（`column_promotion.mbt:1007`、`1133`）。
    - `_RealDictionary_`：`set_backfill.mbt:2624`，`qdict = real_dictionary_table_name`。
    - 都不是新的 schema 行，不能挂 RSM。
  - 与工作者的归类一致。
- **读码核对**：
  - **写守卫与 `@secret` 收集**：13 处已有物化的调用点改经入口后，仍在调用方作用于调用方给出的字段，次序不变。
  - **`Controller::create_fact` / `create_facts_batch` / `create_relation` 的物化位置**：从开事务之前移到事务闭包内的入口里。
    - 物化函数是同步函数，不访问事务，输入只有 schema 与调用方字段（`rsm_init.mbt:689`、`709`）。事务重试时重新求值，结果相同。
    - 由此在重试循环里多出的只是重复求值，没有可观察差异。
  - **入口的按键 upsert**：「仅插入值」取「解析结果中与调用方给出的值不同的键」。
    - 调用方显式给出的值保持为调用方字段，在冲突分支上按调用方的值比较与写入。
    - 存储层的白盒测试断言了「同一键两边都有」的情形。
  - **`ComputationContext::create_owned_relation`**：此前没有向 `initial_state_rules` 提供 `source_id` / `target_id`，现在与其它关系建行一样由入口提供。
- **台账**：`docs/escaped-defects/2026-12-20-rsm-initial-state-on-insert-paths.md`。
  - 覆盖第 1、2 步复现的全部六条路径，`fix-commit: e00e28b`，正文写明第 1 步的 `d457bc2`。
  - 含 20 处调用点的普查表与人口之外两类建行的依据。
  - `mechanism: event-folding` 在 `docs/escaped-defects/README.md` 的词表内，含义是「状态机等事件折叠语义错误」，适用于状态机初值。
- **REQ-05 判定：整条成立。** 逐句核对：
  - 物化收敛到一个所有建行路径都经过的位置：B2 = 5，全部在入口内。
  - 要求列出的路径都经入口并有测试：
    - 处理器、`Controller` 与业务事务的单行和批量；
    - `dispatch_event_source`、`create_owned_entity`；
    - 按键 ensure、按键 upsert；
    - 关系建行。
  - 每条路径先复现或证伪：
    - 此前缺失的 6 条都有 native/js 的红证明（第 6 圈 2 条，本圈 4 条）；
    - 此前已物化的路径没有缺失，有既有测试或普查测试覆盖。
  - 人口逐个归类：见上。
- **对上一圈预期的核对**（第 6 圈验收者写下）：
  - (a) 命中。新 HEAD 上 B2 的 5 个命中都在入口函数内部。
  - (b) 命中。
    - 四处在 `9147d1f` 上 native 与 js 都是 `red [test-failure]`，16 个测试逐个落在目标断言上，没有 `refuted`。
    - R-07 冲突分支测试在 `ci.sh` 的 native 与 js 全套中通过，并能区分冲突分支的接线错误。
  - (c) 命中。首次验收即接受。
  - 投入：
    - 工作者：主 agent 记录的墙钟约 48 分钟，工作者自报约 110 分钟活动时间，预计 60–90 分钟。
    - 验收：约 35 分钟，预计 40 分钟。
- **供第 3 步与独立评审参考的事实**（不阻塞）：
  - 入口目前没有时钟参数。`resolve_insert_row` / `resolve_insert_rows` 中时钟默认值的位置只有注释。
  - `src/runtime` 与 `src/storage` 各有一个测试文件引用 `e00e28b` 才有的符号。
    - 对 `e00e28b` 之前的提交，在这两个包上跑 `escape-proof.sh` 会是 `compile-failure`。
    - 第 3 步的红测试放在根包，以 `0d234a4` 或之后、修复之前的提交为参照即可。
  - `escape-proof.sh` 只打印测试日志的末 80 行。测试数多时，逐个归因需要完整运行同一过滤器，本圈的做法见上。

## 下一步要达成的结果

M-02 第 3 步。

依据：
- Task 核心目标 2、REQ-06、REQ-09、REQ-10；
- 设计 D-04、D-06、R-06；
- 设计第 6 节 M-02 第 3 步；
- 契约 2。

要成立的结果：

1. **`NowMs` 在写入路径生效。** 列声明 `DefaultValueSpec::NowMs`、调用方未提供该键时，经 D-04 入口的任何建行写入时钟值。
   - 显式提供的值保持原样，包括显式 Null。
   - 时钟取值：
     - 交互派发内，取本次派发的 `now_ms`；
     - 其它入口，取 `Controller` 时钟在该事务开始时的读数。
   - 同一事务内多次取值相同：同一次派发或同一批量中的多行得到同一个值。
   - 该值在 RSM `initial_state_rules` 求值与 `CheckConstraint` 校验之前解析：
     - 规则读取该列时看到时钟值；
     - 引用该列的检查约束按时钟值判定。
2. **路径覆盖。** 人口与 REQ-05 相同：D-04 入口的五种形态与经过它们的全部调用点。
   - 契约 2 A 类列出的每条路径至少有一个测试，断言三项：缺省键被填为时钟值；显式值保持；显式 Null 保持。路径为：
     - 处理器内建行；
     - `Controller` 直接建行与批量；
     - 业务事务内建行与批量；
     - `dispatch_event_source`；
     - 事件轨 `Transform` 建行；
     - 按键 upsert；
     - 按键 ensure；
     - 带属性的关系建行。
   - 交互事件行也在人口内，同样要覆盖。
   - 按键 upsert 命中已有键时，时钟列不被改写（仅插入值）。
   - 测试在 SQLite 与 PostgreSQL 上都有。
3. **红证明。** 第 3 步的红测试只用修复前已有的公开接口，放在不引用新符号的包中（根包）。
   - 以本步修复之前的提交为参照，`escape-proof.sh` native 与 js 都是 `red [test-failure]`。
   - 失败落在列值断言（Null 与时钟值不等）或 `NotNullViolation` 上。
   - 立项红测试成员 4（`evidence/d1/red/d1_red_slice_test.mbt`）在修复后通过。
4. **不变的部分。**
   - 迁移回填的现有行为不变：清单之外的既有测试一行不改且全部通过。
   - `ERStorage` 的直接调用不解析 `NowMs`，在 `DefaultValueSpec::NowMs` 的文档注释中写明（D-06）。
   - `NamedGenerator` 不在本步。
5. **台账。** `docs/escaped-defects/` 下有 `NowMs` 默认值一条（D-09），写明 `fix-commit`。
6. **门禁。**
   - `bash scripts/ci.sh` 退出 0。
   - 快照比对退出 0；漂移按 R-06 的分支处理。
   - `.mbti` 差异逐条说明，native 与 js 无分叉。
7. **里程碑。** M-02 的全部验收命令（契约 2 A 类、B 类、快照比对）在本步结束时通过时，工作者标 M-02 `待审`。
   - B 类在新 HEAD 上重算，仍全部在入口内。
   - 未全部通过时保持 `开放`，写明阻塞。

完成条件：
- 1–7 成立；
- 有检查点提交；
- 本文件末尾有「工作者提案」，列出每条路径的测试名、红证明输出与 B2 重算结果。

下一圈的预期（第 8 圈验收者核对）：
- (a) 在本步修复之前的提交上，第 3 步新写的 `NowMs` 测试 native 与 js 都是 `red [test-failure]`，每个失败落在列值断言或 `NotNullViolation` 上。修复后在 `ci.sh` 中通过。
- (b) 契约 2 A 类列出的每条路径加交互事件行，都有在 SQLite 与 PostgreSQL 上断言时钟值、显式值与显式 Null 的测试；按键 upsert 命中已有键时时钟列不变。
- (c) M-02 在第 8 圈首次验收判 `已完成`。

预计投入：
- 工作者 60–90 分钟，按「模型放置」用 Opus 5.5 high。工作量：
  - 入口与全部调用点加时钟参数；
  - 约 10 条路径 × 双库的测试；
  - 红证明；
  - 一次完整 CI；
  - 台账。
- 验收约 45 分钟（M-02 `待审`，执行里程碑的全部验收命令）。

## 门禁

- 当前应红（修复前）：
  - 第 3 步为 `NowMs` 新写的测试；
  - 立项红测试成员 4。
- 完成应绿：
  - 上述测试；
  - `src/insert_time_rsm_initial_state_test.mbt`、`src/insert_time_rsm_initial_state_paths_test.mbt`、`src/insert_time_rsm_initial_state_write_api_test.mbt`；
  - R-07 的两组测试（`src/storage/upsert_insert_only_fields_test.mbt`、`src/runtime/row_insert_wbtest.mbt`）；
  - `bash scripts/ci.sh` 退出 0；
  - `bash docs/axiom-honoured-declarations/evidence/d1/logs/snapcmp.sh docs/axiom-honoured-declarations/evidence/d0/baseline-ci-7a476fd.log <新 CI 日志>` 退出 0。
- 不得退化：
  - wasm-gc 81/81、native 756/756、js 755/755 中的既有测试全部通过，允许变更清单中的除外；
  - M-01 与 M-02 第 1、2 步锁定成果对应的全部测试；
  - 允许变更清单之外，既有测试一行不改；
  - B2 检索的全部命中仍在 `src/runtime/row_insert.mbt` 的入口函数内部。

## 工作者提案

M-02 第 3 步，首次交验。M-02 的验收命令（契约 2 A 类、B 类、快照比对）在本步结束时全部通过，工作者标 M-02 `待审`。

**提交**
- `37243a7`：入口解析 `NowMs`，20 处调用点接上时钟值，新测试。
- `4dc835f`：业务事务与存储事务内所有建行取同一个值，即事务开始时的读数；合并记录的声明查找与存储层同规则；补测试。
- `2d2abad`：应用异步返回的事务只取一个值；补测试。最后一个代码提交。
- `d63adf4`、`5289cbf`、`f3c0690`：台账条目与 `evidence/cycle-8/`。
- 其后的文档提交：本段与运行记录。

**修改或交付的文件**
- `src/runtime/row_insert.mbt`：
  - 五种入口形态都增加必填参数 `now_ms : Int64`；
  - `resolve_insert_row` / `resolve_insert_rows` 先解析时钟默认值，再物化 RSM 初值；
  - 新增 `resolve_clock_defaults`：只填调用方缺的键，不修改调用方的映射；
  - 新增 `clock_default_properties`：先看记录自身的 `declared_properties()`；合并输入再看同一物理表的合并记录中、属于该输入可写属性的声明。第一个带默认值的声明决定，与存储层取 `Literal` 默认值的规则相同。
- 调用点传入时钟值（20 处，`evidence/cycle-8/b2-population.txt`）：
  - `controller.mbt`：
    - 处理器上下文传 `current_ms`；
    - 交互事件行、事件源行传本次派发的 `now_ms`；
    - `Controller::create_fact` / `create_facts_batch` / `create_relation` 传开事务前读的 `now_ms`，同一调用内的计算也用它；
    - 空数组分支不插入行，传一次时钟读数。
  - `audit.mbt`：`TransactionalAuditContext` 的私有字段 `insert_clock_ms`。`run_transactional_audit_callbacks_in_tx` 的可选参数默认取 `occurred_at_ms`。
  - `protocol.mbt`：`ComputationContext` 的私有字段 `insert_clock_ms`，默认等于 `now_ms`；包内构造函数 `with_full_old_record_entities`、`for_runtime_hook` 增加可选参数；`with_owner_scope` 复制该字段。
  - `business_transaction.mbt`：`BusinessTransactionScope` 与 `StorageTransactionScope` 有私有字段 `tx_started_at_ms`，在事务闭包内建作用域时读一次时钟。它传给：
    - 作用域自身的写入；
    - 这些写入的 9 处传播（经 `Scheduler::propagate_with_insert_clock`）；
    - 业务事务提交时的第 1 阶段波次与事务审计回调。
- `src/runtime/scheduler.mbt`：新增包内私有的 `Scheduler::propagate_with_insert_clock`，原 `propagate_with_async_hooks` 委托它，签名不变。
- `src/runtime/controller.mbt`：
  - `run_phase1_hooks_and_propagate_once`（包内私有）增加可选参数 `insert_clock_ms`；
  - 公开的 `Controller::propagate_mutations_in_tx` 末尾增加可选参数 `now_ms? : Int64?`，省略时照旧读时钟。
- `src/async_computations/engine.mbt`：应用异步返回时，传播传入异步返回上下文的 `now_ms`。
- 计算与审计回调读到的时间，除下一条外不变（`ComputationContext.now_ms`、`TransactionalAuditContext::now_ms()`）。
- 应用异步返回时，传播中的计算读到的 `now_ms` 改为异步返回上下文的读数。此前是传播时另读的一次，与上下文的读数同在一个事务内。
- `src/core/property.mbt`：`DefaultValueSpec` 的文档注释，写明三种变体各由谁、对哪些行解析，以及直接调用 `ERStorage` 不解析 `NowMs`（D-06）。
- `src/runtime/row_insert_wbtest.mbt`（第 2 步新增、已锁定）：只因入口签名改变补一个实参 `0L`，断言未改。
- `pkg.generated.mbti`：本步一行差异（`git diff 0d234a4..HEAD -- '*.mbti'`）。`src/runtime/pkg.generated.mbti` 中 `Controller::propagate_mutations_in_tx` 增加 `now_ms? : Int64?`，与同文件 `propagate_mutations_with_phase1_in_tx` 的同名参数一致；native 与 js 由 `ci.sh` 第 2 步校验无分叉。
- 允许变更清单：无新增候选。
  - `git diff 7a476fd..HEAD --diff-filter=M` 中被修改的既有测试仍只有 `src/runtime/v2_properties_and_routing_test.mbt`。
  - 三次修复后 native 全套都一次通过，没有既有测试改变结果。
- 台账：`docs/escaped-defects/2026-12-20-now-ms-default-on-insert-paths.md`。
  - `tier: full`、`issue: #24`、`module: runtime, async_computations`、`fix-commit: 2d2abad`；
  - 含建行路径普查表、时钟读数来源普查表、`DefaultValueSpec` 变体普查与「第二写者」核查。

**新测试**
- `src/now_ms_default_insert_paths_test.mbt`：36 个，过滤器 `NowMs default on insert paths*`，只用修复前已有的公开接口。18 组 × {sqlite, pg}，每组第一条断言含缺省键的行。

  | 组（测试名中的路径） | 覆盖的调用点 | 断言 |
  |---|---|---|
  | action handler create_fact, batch and relation | 处理器单行、批量、关系 | 缺省 / 显式 42 / 显式 Null；处理器中途推进时钟，仍取派发 `now_ms` |
  | Controller create_fact, batch and relation | `Controller` 单行、批量、关系 | 同上三项；每次调用取各自事务开始时的读数，同一批量同值 |
  | business transaction create_fact, batch and relation | 业务事务单行、批量、关系 | 同上三项；事务中途推进时钟，仍取事务开始时的读数 |
  | storage transaction create_fact and batch | 存储事务单行、批量 | 同上三项与同一读数 |
  | transactional audit create_fact and batch | 派发内审计上下文单行、批量 | 同上三项；回调中途推进时钟，仍取派发 `now_ms` |
  | dispatch rows and commit-time audit rows of a business transaction | 业务事务提交时的审计上下文；业务事务内的派发 | 审计行三项，取事务开始时的读数；事务内派发的处理器行取该次派发的 `now_ms` |
  | dispatch_event_source row | 事件源行 | 三项；每次派发各自的 `now_ms` |
  | EventTrack Transform rows | `create_owned_entity` | 三项；同一派发的两行同值 |
  | KeyedProjection rows | `upsert_owned_entity_by_key` | 三项；已有键重投影只改投影列，时钟列不变 |
  | computation rows inside business and storage transactions | 业务事务、存储事务作用域写入（单行、批量、更新）触发的计算建行 | 三项；事务中途推进时钟，仍取事务开始时的读数 |
  | commit-time phase 1 wave of a business transaction | 业务事务提交时第 1 阶段波次中的计算建行 | 缺省键；取事务开始时的读数 |
  | async return and its propagation | 异步返回回调的 `create_owned_entity` 与其传播中的计算建行 | 缺省键；回调中途推进时钟，两行取同一个值 |
  | auto-created group host | `ensure_group_host_by_key` | 缺省键；已有宿主不变 |
  | relation link inserted by a Transform | `create_owned_relation` | 三项 |
  | interaction event row of a dedicated event entity | 交互事件行 | 非空时钟列取派发 `now_ms`，等于 `created_at` |
  | initial_state_rules and CheckConstraint see the clock value | 解析次序 | 单行与批量的规则都读到时钟值；`stamped_at < 1000` 的检查约束拒绝缺省键的单行与批量，接受显式 500 |
  | concrete input of a merged entity | 合并实体的具体输入 | `common_properties` 上的 `NowMs` 与 `Literal` 都到达输入；输入自身声明同名属性但不带默认值时仍取时钟值 |
  | concrete input of a merged relation | 合并关系的具体输入 | `common_properties` 上的 `NowMs` 到达两个输入；显式值保持 |

  交互事件行、分组宿主、第 1 阶段组与异步返回组的行由运行时或测试回调构造，调用方无法提供该列，所以只断言缺省键。
- `src/runtime/row_insert_clock_default_wbtest.mbt`：2 个，sqlite 与 pg。
  - 按键 upsert：新键插入取时钟值；已有键再 upsert 只写调用方字段，时钟列保持插入时的值；调用方显式给出的时钟列（含显式 Null）照写。
  - 按键 ensure：新键取时钟值，已有键原样返回。
  - 入口不修改调用方的映射。

**红证明与归因**（`evidence/cycle-8/`）
- `bash scripts/escape-proof.sh --target {native,js} src 938290b 'NowMs default on insert paths*'`：两个目标都 `ESCAPE-PROOF: red [test-failure]`，36/36 失败（`red-nowms-{native,js}.txt`）。`938290b` 的产品代码同 `0d234a4`。
- 完整归因（`red-nowms-full-{native,js}.txt`）：在 `938290b` 的临时 worktree 中放入 `2d2abad` 的测试文件，完整运行同一过滤器。两个目标都是：
  - 34 个失败在各自的第一条断言，值为 `NULL`；
  - 交互事件行 2 个失败在第一次派发，报 `NotNullViolation`。
- 事务内一个值的三组以第一个修复提交为参照：`bash scripts/escape-proof.sh --target {native,js} src 37243a7 'NowMs default on insert paths: {computation rows inside business and storage transactions,dispatch rows and commit-time audit rows of a business transaction,commit-time phase 1 wave of a business transaction}*'`。两个目标都 `red [test-failure]`，6/6 失败，得到的是事务中途的读数，如 `pb-default=18100`、`a-default=20200`、`ph-default=22200`（`red-nowms-tx-clock-{native,js}.txt`）。
- 异步返回组以第二个修复提交为参照：`bash scripts/escape-proof.sh --target {native,js} src 4dc835f 'NowMs default on insert paths: async return and its propagation*'`。两个目标都 `red [test-failure]`，2/2 失败，得到 `copy-as-default=23200`，期望 `23100`（`red-nowms-async-return-{native,js}.txt`）。
- 修复后：以 `2d2abad` 为参照，同一过滤器为 `ESCAPE-PROOF: green`，36/36（`green-nowms-{native,js}.txt`）。
- 立项红测试成员 4：在 `2d2abad` 的树上 native 与 js 都通过，2/2（`d1-member-4-after-fix.txt`，文件临时放入 `src/` 后删除）。
- 逃逸证明：最近的三个既有测试在 `938290b` 上原样运行，全部 `ESCAPE-PROOF: green`（`escape-nearest-tests-pre-fix.txt`）。三个测试是：迁移的 `NowMs` 回填、存储层的 `Literal` 默认值、计算层的 `Literal` 默认值。
- 单点变异（每处都已还原）：
  - `mutation-nowms.txt`，在 `37243a7` 的树上：
    - M1 事务作用域改为逐次读时钟：业务事务、存储事务 4 个失败；
    - M2 按键 upsert 入口把解析值混进调用方字段：两个白盒文件 4 个失败，根包测试不失败（与第 2 步同因：计算对已有键走更新路径）；
    - M3 先物化 RSM 初值再解析时钟：规则组 2 个失败；
    - M4 显式 Null 被时钟值替换：20 个失败；
    - M5 合并输入不看同一物理表的合并声明：合并组 2 个失败。
  - `mutation-nowms-tx-clock.txt`，在 `4dc835f` 修订前的树上（与 `4dc835f` 只差测试文件中一处 `Ref::new` 写法）。每处恰使对应一组的 2 个测试失败：
    - M6 作用域写入的传播不传插入时钟；
    - M7 业务事务提交时的审计不传插入时钟；
    - M8 业务事务提交时的第 1 阶段波次不传插入时钟；
    - M9 不带默认值的声明也作决定；
    - M10 合并关系分支停用；
    - M11 批量先物化 RSM 初值再解析时钟。
  - `mutation-nowms-async-return.txt`，在 `2d2abad` 的工作树上。每处恰使对应一组的 2 个测试失败：
    - M12 异步返回的传播不传上下文的读数；
    - M13 业务事务内的派发改取事务开始时的读数。

**契约 2 B 类**（`b2-population.txt`，在 `2d2abad` 上重算）
- 检索命令同 `evidence/d1/slice-report.md` B2。结果仍是 5 处，全部在 `src/runtime/row_insert.mbt` 的入口函数内部：`:48` 单行、`:66` 批量、`:96` 关系、`:129` 按键 upsert、`:155` 按键 ensure。
- 入口的 20 处调用点同文件列出。时钟值是必填参数，没有缺省。

**验证命令与退出码**
- `bash scripts/ci.sh` 在 `2d2abad` 的树上退出 0，墙钟 146 秒（`ci-2d2abad.txt`）。
  - wasm-gc 81/81、native 794/794、js 793/793。
  - 相对第 7 圈的 756 / 755，多出的 38 个都是本步新测试（根包 36、白盒 2）。
  - CI 后 `git status` 只有未提交的证据与台账，没有源码或 `.mbti` 差异。
- 快照比对：`bash docs/axiom-honoured-declarations/evidence/d1/logs/snapcmp.sh docs/axiom-honoured-declarations/evidence/d0/baseline-ci-7a476fd.log docs/axiom-honoured-declarations/evidence/cycle-8/ci-2d2abad.txt`，退出 0，sqlite 与 postgres 都 identical（`snapcmp-2d2abad.txt`）。
- `ci-37243a7.txt`、`ci-4dc835f.txt` 与对应的 `snapcmp-*.txt` 是前两个修复提交上的同一组命令，也都退出 0。

**时钟取值**（实现所依的口径，与 REQ-06、D-06 对照）
- 人口：`src/runtime`、`src/computations`、`src/async_computations` 非测试代码中的时钟读取。从 `src/runtime` 之外到达入口只有三种方式：`ComputationContext::new`、两个公开的 `Controller::propagate_mutations*_in_tx`、`Controller` 与作用域的写入 API。
- 逐个发起方的读数见台账「时钟读数的来源」表（检索输出在 `evidence/cycle-8/clock-source-census.txt`；外部流程结算与四种定时触发执行都自行开事务，派发型触发的派发在 `Controller::dispatch` 自己的事务中）。每个事务内只有一个值：
  - 交互派发内，含派发内的计算与事务审计、业务事务内的派发：本次派发的 `now_ms`；
  - `Controller` 直接写入、计算初始化、`recompute_time_dependent`、`erase_subject`：开事务前读一次；
  - 业务事务与存储事务：建作用域时读一次。作用域写入、这些写入触发的计算建行、提交时第 1 阶段波次的计算建行、提交时事务审计写入的行，都取这一个值；
  - 应用异步返回：事务内建上下文时读一次，传播沿用；
  - 异步任务清理：传播时读一次；
  - 外部流程结算、定时触发：调用方给出或开始时读一次，传给传播；
  - 有序号预留：不经入口建行；
  - 其余读数（`_Outbox_`、托管工作者、幂等记录、提交后处理器、触发租约回收 / 取消 / 清理）：不经入口建行。
- 实体保留维护与定时触发的一次排空横跨多个事务，读数在第一个事务之前读一次，各事务共用。后续事务的值因此早于它自己开始的时刻，但每个事务内仍只有一个值。

**进度量**：由验收者判定。工作者侧，REQ-06 覆盖的路径都已有测试并经入口。

**实际投入**：一次工作会话，约 160 分钟。包括：
- 3 次完整 CI；
- 3 轮按过滤器运行的单点变异，共 13 处；
- 4 组 escape-proof 红 / 绿，每组两个目标；
- 完整归因；
- 3 组最近测试的逃逸证明。

**下一步**：第 8 圈验收（M-02 `待审`）。通过后进入 M-03 第 1 步（D-07 隔离级）。

**向主 agent 提过的问题**：无。
