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

M-02 第 2 步，首次交验。M-02 保持 `开放`（还有第 3 步 `NowMs`），本步不标 `待审`。

**提交**
- `e00e28b`：入口的其余四种形态、20 处调用点全部迁入、存储层可选参数、三个新测试文件。
- `0d234a4`（只改测试）：
  - 新增 `src/insert_time_rsm_initial_state_write_api_test.mbt`，普查覆盖，见下文结果 4；
  - 改正 `src/insert_time_rsm_initial_state_paths_test.mbt` 中 `KeyedProjection` 改名断言前的注释：该断言走计算对已有键的加锁更新，不经按键 upsert。
- 其余是文档提交：台账条目、`evidence/cycle-7/`、本段、运行记录。最后一个代码提交是 `0d234a4`。

**修改或交付的文件**
- `src/runtime/row_insert.mbt`：入口的五种形态，都是包内函数：
  - `insert_entity_row_in_tx`（第 1 步已有）；
  - `insert_entity_rows_in_tx`（批量）；
  - `insert_relation_link_in_tx`（关系，`initial_state_rules` 可见 `source_id`、`target_id`）；
  - `upsert_entity_row_by_key_in_tx`（按键 upsert，解析出的值经存储层的仅插入字段传入）；
  - `ensure_entity_row_by_key_in_tx`（按键 ensure）。
  - 解析次序集中在 `resolve_insert_row` / `resolve_insert_rows`：时钟默认值的位置（仍只有注释）→ RSM 初值。
- 调用点改为调用入口：`src/runtime/controller.mbt`、`business_transaction.mbt`、`audit.mbt`、`protocol.mbt`。写守卫与 `@secret` 收集留在调用方，作用于调用方给出的字段。`materialize_rsm_initial_fields{,_batch}` 在非测试代码中只剩入口内的调用。
- `src/storage/concurrency_primitives.mbt`：`ERStorage::upsert_by_key_in_tx` 增加可选参数 `insert_only_fields`。
  - 插入时与调用方字段合并；同一键两边都有时，插入仅插入值。
  - 冲突分支只用调用方字段比较、生成补丁。
  - 非事务包装 `upsert_by_key` 未改。
- `src/storage/pkg.generated.mbti`：唯一的接口差异。`upsert_by_key_in_tx` 多出 `insert_only_fields? : Map[String, @driver.SqlValue]`。`moon info` 后 native 与 js 无分叉（`ci.sh` 的 `.mbti` 校验通过）。
- 新测试：
  - `src/insert_time_rsm_initial_state_paths_test.mbt`：16 个，过滤器 `insert-time RSM initial state paths*`。四条路径 × {状态列非空, 可空} × {SQLite, PG}。只用修复前已有的公开接口。
  - `src/storage/upsert_insert_only_fields_test.mbt`：2 个，SQLite 与 PG。R-07 的冲突分支测试。
  - `src/runtime/row_insert_wbtest.mbt`：2 个，SQLite 与 PG。运行时 upsert 入口在已有键上不写状态与版本。
  - `src/insert_time_rsm_initial_state_write_api_test.mbt`：2 个，SQLite 与 PG。六个修复前已物化、此前却没有测试经过的调用点，状态列非空。
  - 注意：`src/runtime` 与 `src/storage` 现在各有一个测试文件引用 `e00e28b` 才有的符号。对 `e00e28b` 之前的提交，对这两个包跑 `escape-proof.sh` 会得到 `compile-failure`。第 3 步的红测试应继续放在根包。
- `docs/escaped-defects/2026-12-20-rsm-initial-state-on-insert-paths.md`：RSM 初值台账。
  - 覆盖第 1、2 步全部复现的路径；`fix-commit: e00e28b`，正文写明第 1 步的 `d457bc2`。
  - 含 20 处调用点的普查表与人口之外两类建行的依据。
- 未修改：任何既有测试；设计文档。
  - `git diff 7a476fd..HEAD` 中被修改的既有测试仍只有 `src/runtime/v2_properties_and_routing_test.mbt`。
  - `git diff 9147d1f..HEAD -- src` 中没有其它既有测试文件。

**四处此前不物化的路径**（结果 2）：四处都复现，没有 `refuted`。
- 红证明：`bash scripts/escape-proof.sh --target {native,js} src 9147d1f 'insert-time RSM initial state paths*({sqlite,pg})'`。四组都退出 0、`ESCAPE-PROOF: red [test-failure]`、8/8 失败。`9147d1f` 的产品代码同 `db8a423`（`red-paths-{native,js}-{sqlite,pg}.txt`）。
- 失败位置：
  - 非空变体：第一次派发抛出 `NotNullViolation`（`DocEvent.status`、`Slot.status`、`rel_DocTag.status`、`Bucket.status`）。
  - 可空变体：`"Create(status=NULL,version=NULL);Update[status,version](status=open,version=0)" != "Create(status=open,version=0)"`。
  - 宿主路径的可空变体：`"Create(status=NULL,version=NULL);Update[cnt](status=NULL,version=NULL);Update[status,version](status=open,version=0)" != "Create(status=open,version=0);Update[cnt](status=open,version=0)"`。
- 每个测试断言：
  - 建行那次派发中该记录的变更事件形态（`Update` 带变更键）；
  - 状态机随后从初值推进到 `closed/1`；
  - 存储的行。
- 宿主路径另断言：已关闭的宿主再收到一项时只有 `Update[cnt]`，状态仍为 `closed/1`。
- 修复后：`escape-proof.sh --target {native,js} src e00e28b 'insert-time RSM initial state*'` 为 `ESCAPE-PROOF: green`，30/30（`green-insert-time-rsm-{native,js}.txt`）。

**R-07**（结果 3）
- `src/storage/upsert_insert_only_fields_test.mbt` 在 native 与 js、SQLite 与 PG 都通过（`ci-e00e28b.txt`）。断言：
  - 插入时仅插入值进入行与 `Create`；
  - 已有键再次 upsert 时 `Updated`，只改调用方的 `title`，时钟列 `stamp`、状态、版本不变，事件为 `Update[title]`；
  - 调用方字段无差异时 `Unchanged`、无事件；
  - 同一键两边都有时，插入取仅插入值，冲突分支写调用方的显式 Null。
- 单点变异（`mutation-insert-only.txt`）：
  - M1：冲突分支改为从插入行取补丁。存储层测试 2/2 失败（`Updated(a:second:open:0:2000:NULL)`），运行时入口测试 2/2 失败。
  - M2：入口把解析出的值混进调用方字段。运行时入口测试 2/2 失败（`Updated(a:second:open:0)`）。
  - `mutation-insert-only.txt` 中 M1 段原贴的两行 diff 取自当时未提交的修复，不是变异本身。文件中已加说明，并写明变异的实际改动。
  - 同一文件中，M1 与 M2 下 `KeyedProjection` 的根包测试都通过。原因是计算对已存在的键走 `update_locked_entity_if_changed`（`computations/keyed_projection.mbt:1317-1360`），只有两个事务并发首插同一键时才到达 upsert 的冲突分支（D-04 表下的说明）。所以入口的接线由白盒测试约束，不由根包测试约束。

**已有物化的 13 处迁入后行为不变**（结果 4）
- 迁移前（只修了四处时）先跑 native 全套：750/750，既有测试一行未改（`full-native-after-four-sites.txt`）。
- 迁移后完整 CI：既有测试一行未改且全部通过。
- 允许变更清单无新增候选。
- 这 13 处由哪些测试约束（`census-entry-call-sites-existing-tests.txt`，变异与插桩都未提交）：
  - 入口两个解析函数都不物化时，native 全套 754 个中 47 个失败，其中既有测试 15 个。
  - 插桩让每个调用点在物化改变了行时打印自己的位置。全套通过，并给出了每个失败测试经过的调用点。
  - 逐个调用点单独跳过物化，复跑归到它的既有测试。以下七处各有至少一个既有测试失败：
    - `ActionWriteContext::create_fact` / `create_facts_batch`；
    - `Controller::create_fact` / `create_facts_batch` / `create_relation`；
    - `BusinessTransactionScope::create_fact` / `create_facts_batch`。
  - 其余六处此前没有任何测试在挂 RSM 的记录上经过：
    - `ActionWriteContext::create_relation`；
    - `BusinessTransactionScope::create_relation`；
    - `StorageTransactionScope::create_fact` / `create_facts_batch`；
    - `TransactionalAuditContext::create_fact` / `create_facts_batch`。
  - 新测试 `insert_time_rsm_initial_state_write_api_test.mbt` 覆盖这六处：
    - 逐个单独跳过物化时都失败（`census-write-api-mutation.txt`）；
    - 在修复前提交 `9147d1f` 上 native 与 js 都是 `ESCAPE-PROOF: green`，2/2（`write-api-pre-fix-green.txt`）。
    - 它是普查覆盖，不是红证明。
  - 台账普查表的「covered（既有）」各行已改为列出具体测试。上一版写的是笼统的「既有」，并把审计两行写成「范围外」。

**契约 2 B 类人口**（结果 1；`b2-population-e00e28b.txt`，检索命令同 `evidence/d1/slice-report.md` B2）
- 共 5 处，全部在 `src/runtime/row_insert.mbt` 的入口函数内部，每种形态一处：`:41` 单行、`:58` 批量、`:81` 关系、`:113` 按键 upsert、`:138` 按键 ensure。
- 原 20 处调用点全部改为调用入口函数。同文件列出了这 20 个调用位置。
- 原 `controller.mbt:4623` 的空数组分支改为调用批量入口（`controller.mbt:4611`）。空数组经入口时插入 0 行，存储层仍校验实体名。
- 人口之外的两类建行（依据写在台账普查表下）：
  - `src/async_computations` 与 `src/migration` 中的直写 `INSERT` 共 11 处，同文件末尾列出。目标是：
    - 框架内部表：`_Outbox_`、`_ScheduledTrigger_`、异步任务表、迁移清单、运行状态、操作日志、锁表；
    - 列升格的影子表：整行复制已有行；
    - `_RealDictionary_`。
  - 存储层经外键字段隐式建关系：内联外键关系没有属性列，在其上声明 RSM 编译期报 `UnknownReference`。临时探针的执行输出见 `probe-inline-fk-relation-rsm.txt`，探针未入库。

**验证命令与退出码**（输出在 `evidence/cycle-7/`）
- 完整 CI：`bash scripts/ci.sh` 在 `0d234a4` 的树上退出 0，墙钟 142 秒（`ci-0d234a4.txt`）。
  - 计数：wasm-gc 81/81、native 756/756、js 755/755。
  - 相对第 6 圈 734 / 733，多出的 22 个都是本步新测试。
  - CI 之后 `git status` 中没有源码或 `.mbti` 差异。
  - `e00e28b` 上那一次（754 / 753，退出 0）留在 `ci-e00e28b.txt`。
- 快照比对：`bash docs/axiom-honoured-declarations/evidence/d1/logs/snapcmp.sh docs/axiom-honoured-declarations/evidence/d0/baseline-ci-7a476fd.log docs/axiom-honoured-declarations/evidence/cycle-7/ci-0d234a4.txt` 退出 0，sqlite 与 postgres 都 identical（`snapcmp-0d234a4.txt`；`e00e28b` 上的是 `snapcmp-e00e28b.txt`）。
- 逃逸证明：最近的既有测试在 `9147d1f` 上原样运行，全部 `ESCAPE-PROOF: green`（`escape-nearest-tests-pre-fix.txt`）。包括：
  - `KeyedProjection` 契约 12 个；
  - `auto_create_host` 2 个；
  - 事件轨 `Transform` 2 个；
  - 专用事件实体 12 个；
  - RSM 非空插入 2 个。
- 立项红测试（`d1-members-3-4-after-step2.txt`，文件临时放入 `src/` 后删除）：
  - 成员 3 在 native 与 js 上都通过；
  - 成员 4（`NowMs`）仍为红：`Some(Null) != Some(Int(5000))`。
- `moon check --deny-warn` native 与 js 退出 0；`moon info && moon fmt` 后无未提交差异。

**进度量**：由验收者判定。工作者侧，REQ-05 的全部路径都已有测试并经入口；REQ-06（`NowMs`）属第 3 步。

**实际投入**：一次工作会话，约 110 分钟。包括：
- 2 次完整 CI、3 次 native 全套（修复中途 1 次，普查 2 次）；
- 8 组红证明（修改测试前后各 4 组）、2 组绿证明、6 组最近测试的逃逸证明、2 组修复前绿证明；
- 3 个单点变异、13 个调用点的逐点变异、1 个探针。

**下一步**：第 7 圈验收。通过后进入 M-02 第 3 步（`NowMs` 在入口解析，入口与全部调用点需要时钟读数）。

**向主 agent 提过的问题**：无。
