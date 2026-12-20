# 验收记录

第 6 圈验收者（M-02 第 1 步，首次验收）覆盖写入。核验对象：`axiom-honoured-declarations` 最后一个提交 `97969f5` 的干净克隆；最后一个代码提交是 `db8a423`。

结论：**接受**。M-02 第 1 步的结果 1–5 成立，R-04 退休。M-02 保持 `开放`（还有第 2、3 步）。下一步是 M-02 第 2 步。

## 未闭合缺陷

无。本圈没有新的缺陷卡。M-01 的卡片（C2-1、C3-1、B-06）均已闭合，不重开。

### 已核验、锁定保留的成果

- M-01 全部成果（见第 5 圈记录，未改动：`git diff 7c182b1..HEAD -- src` 只有 `row_insert.mbt`、`protocol.mbt`、`controller.mbt` 与新测试文件）。
- M-02 第 1 步：
  - 入口 `insert_entity_row_in_tx`（`src/runtime/row_insert.mbt`）；
  - `ComputationContext::create_owned_entity` 与 `Controller::dispatch_event_source` 的行插入经由入口；
  - `src/insert_time_rsm_initial_state_test.mbt` 的 14 个测试；
  - R-04 的清单（空）。

## 根因与范围

- **本圈独立复验结果**（证据在 `evidence/cycle-6/acceptance/`）：
  - **门禁**：干净克隆上 `bash scripts/ci.sh` 退出 0，wasm-gc 81/81、native 734/734、js 733/733，墙钟 2 分 24 秒（`ci-97969f5.txt`）。CI 之后 `git status` 干净。
  - **快照比对**：退出 0，sqlite 与 postgres 都 identical（`snapcmp-97969f5.txt`）。
  - **`.mbti`**：`git diff 7c182b1..HEAD -- '*.mbti'` 为空。入口是包内函数，不进入公共接口。
  - **REQ-10**：`git diff 7a476fd..HEAD` 中被修改的既有测试只有 `src/runtime/v2_properties_and_routing_test.mbt`（Invariant B，在清单内）。本步只新增测试文件。
  - **术语**：本步对 `src` 的增量中没有下游业务词汇。
- **红证明**（验收者自跑，参照 `7c182b1`，即本步修复之前的提交）：`escape-proof.sh --target {native,js} src 7c182b1 'insert-time RSM initial state*({sqlite,pg})'`，四次都是 `red [test-failure]`，各 7/7 失败。
  - 失败位置：4 个是派发抛出 `NotNullViolation`（`:266`、`:462`、`:630`、`:760`）；3 个是事件形态，`"Create(status=NULL,version=NULL);Update(status=open,version=0)" != "Create(status=open,version=0)"`（`:269`、`:465`、`:636`）。四种组合相同。
  - 输出：`red-insert-time-rsm-{native,js}-{sqlite,pg}.txt`。
  - 修复后：同一过滤器在 `ci.sh` 的 native 与 js 全套中通过。
- **B2 人口重算**（`b2-population-97969f5.txt`，检索命令同 `evidence/d1/slice-report.md` B2）：19 处。
  - 另以更宽的检索核对：不带「`.` 调用」限定、`src/storage` 之外的非测试代码中，存储层建行 API 名只出现在注释与错误文本里，没有漏掉的调用形式。
  - 验收者独立归类：
    - 入口内部 1 处：`row_insert.mbt:39`。
    - 原 #5（`dispatch_event_source`）与 #15（`create_owned_entity`）已不在检索结果中，改为调用入口：`controller.mbt:4318`、`protocol.mbt:611`。
    - 留待第 2 步、之前已有物化调用的 13 处：`controller.mbt:520`、`555`、`668`、`4563`、`4643`、`4839`，`business_transaction.mbt:700`、`778`、`1001`、`1521`、`1558`，`audit.mbt:185`、`220`。
    - 留待第 2 步、之前没有物化调用的 4 处：`controller.mbt:3353`（交互事件行）、`protocol.mbt:649`（按键 upsert）、`687`（关系建行）、`767`（按键 ensure）。
    - 不插入行 1 处：`controller.mbt:4623`（空数组分支）。
  - 与工作者的归类一致。
- **读码核对入口**：
  - 函数体次序：时钟默认值的位置（只有注释）→ `materialize_rsm_initial_fields` → `storage.create_in_tx`。
  - 物化函数只在状态列与版本列缺失或为 Null 时填入，显式值保留；`initial_state` 带 `compute_value` 的节点不物化，属 D-05 明示的例外。
  - `dispatch_event_source` 的 `derived_guard.check_write` 仍在入口之前、作用于调用方字段，因此事件载荷仍不能写 RSM 拥有的列。新测试 `:665-683` 断言了这一点。
  - `create_owned_entity` 共有四个调用方：`transform.mbt:449`、`457`、`1278` 与 `async_computations/handle.mbt:134`。四者都经过同一个函数，因此结构上都被覆盖；前三者有测试。
- **对抗性探针**（验收者新写，工作者未列的变体；源码 `probe-zz_acc6_probe_test.txt`，输出 `acceptor-probe-literal-default.txt`）：`initial_state_rules` 读取一个调用方未提供、带 `Literal` 默认值的列（`priority` 默认 `urgent`，状态与版本列非空）。
  - 事件源路径与 EventTrack `Transform` 路径，native 与 js 上都得到 `Create(status=escalated,version=0)`，即规则在插入时看到了默认值。
  - 探针未入库。
- **R-04**：
  - 判据：断言旧事件形态的既有测试应在修复后失败。
  - 实际结果：修复后既有测试一行未改，全套通过。因此清单为空。
  - 本步路径上「行已带初值时 RSM 首次计算仍发出多余的 `Update`」：新测试对三组调用方都断言建行那次派发中该记录恰为一条 `Create`、没有 `Update`，并已通过。
  - R-04 退休。
- **对上一圈预期的核对**（第 5 圈验收者写下）：
  - (a) 命中。在 `7c182b1` 上，native 与 js、SQLite 与 PG 都是 `red [test-failure]`；失败落在 `Create` 事件形态或 `NotNullViolation` 上；修复后在 `ci.sh` 中通过。
  - (b) 命中。在新 HEAD 上，`create_owned_entity` 与 `dispatch_event_source` 的建行都经由 `insert_entity_row_in_tx`；快照比对退出 0。
  - (c) 命中。本步在第 6 圈首次验收即被接受。
  - 投入：工作者约 28 分钟（预计 60–90）；验收约 30 分钟（预计 40）。
- **供第 2 步与独立评审参考的事实**（不阻塞）：
  - 自然键测试中「已有行不变」一条断言，在任何一次运行中都没有显示过会失败。它锁定的是存储层冲突分支的既有行为，不构成红证明，也不需要构成。
  - 本步只建了单行实体入口。D-04 所列的批量、关系、按键 upsert、按键 ensure 入口属第 2 步。
  - 入口目前没有时钟参数，第 3 步需要改入口签名与全部调用点（D-06）。

## 下一步要达成的结果

M-02 第 2 步。

依据：
- Task 核心目标 2、REQ-05、REQ-09、REQ-10；
- 设计 D-04、D-05、R-06、R-07，以及第 6 节 M-02 第 2 步；
- 契约 2。

要成立的结果：

1. **B 类计数归零。** 在新 HEAD 上，按 `evidence/d1/slice-report.md` B2 的检索命令重算，`src/storage` 之外的非测试代码中，对存储层建行 API 的调用全部位于 D-04 的入口函数内部。
   - 不插入行的分支（原 `controller.mbt:4623`）也算在内：要么改经入口，要么删去，要么在提案中写明它不插入行的依据，由验收者核对。
   - 人口之外的两类建行，在归类清单中列出并写明依据（契约 2 B 类）：
     - `src/async_computations` 与 `src/migration` 中直接拼写的 INSERT；
     - 存储层内部经外键字段隐式建立关系的路径。
2. **此前没有物化的 4 处，先复现或证伪，再修复。**
   - 4 处是：交互事件行（`Interaction.event_entity_name` 指向挂 RSM 的自定义事件实体）、按键 upsert、带属性的关系建行、按键 ensure。
   - 复现时，测试断言三项：`Create` 带初始状态与初始版本；不跟随只为补初值的 `Update`；状态列非空时不报 `NotNullViolation`。测试以本步修复之前的提交为参照，`escape-proof.sh` native 与 js 都是 `red [test-failure]`。
   - 某处不可达（目标不能挂 RSM），在台账记 `refuted`，附执行输出（编译期拒绝或运行结果），不只附读码。
   - 每处在 SQLite 与 PostgreSQL 上都有测试。
3. **按键 upsert 的仅插入字段（R-07）。** 存储层冲突分支上有确定性测试：对已存在的键再次 upsert 时，
   - 时钟列（本步可用任一仅插入值代替）、状态与版本不变；
   - 调用方显式提供的键被更新。
   - 该测试在 SQLite 与 PostgreSQL 上通过。R-07 据此退休。
4. **已有物化调用的 13 处改经入口后，行为不变。**
   - 改动不得改变这些路径上既有测试的结果：清单之外的既有测试一行不改且全部通过。
   - 若改动使某个既有测试的断言需要改，按 REQ-10 先列入设计第 2 节允许变更清单的候选（测试名、原断言、新断言、REQ），由验收者核对。
5. **台账。** `docs/escaped-defects/` 下有 RSM 初值一条，覆盖第 1、2 步全部复现的路径，写明 `fix-commit`。
6. **门禁。**
   - `bash scripts/ci.sh` 退出 0。
   - 快照比对退出 0；漂移按 R-06 的分支处理。
   - `.mbti` 差异逐条说明（`upsert_by_key_in_tx` 的可选参数预期出现在 `src/storage/pkg.generated.mbti`），native 与 js 无分叉。

完成条件：
- 1–6 成立；
- 有检查点提交；
- 本文件末尾有「工作者提案」，列出 B2 重算结果与每处归类。
- 本步不标 M-02 `待审`：还有第 3 步（`NowMs`）。

下一圈的预期（第 7 圈验收者核对）：
- (a) 在新 HEAD 上，B2 检索的每个命中都位于入口函数内部。
- (b) 交互事件行、按键 upsert、关系建行、按键 ensure 四处，每处要么在本步修复之前的提交上 native 与 js 都是 `red [test-failure]`，要么在台账以 `refuted` 加执行输出闭合；R-07 的冲突分支测试通过。
- (c) M-02 第 2 步在第 7 圈首次验收即被接受。

预计投入：
- 工作者 60–90 分钟，按「模型放置」用 Opus 5.5 high：17 处迁入、存储层可选参数、约 8–10 个用例、一次完整 CI、台账。
- 验收约 40 分钟：一次完整 CI、四组红证明、B2 重算、R-07 测试与 `.mbti` 核对。

## 门禁

- 当前应红（修复前）：第 2 步为此前无物化的 4 处新写的测试中，被复现的那几处。
- 完成应绿：
  - 上述测试，以及 `src/insert_time_rsm_initial_state_test.mbt` 的 14 个测试；
  - R-07 冲突分支测试；
  - `bash scripts/ci.sh` 退出 0；
  - `bash docs/axiom-honoured-declarations/evidence/d1/logs/snapcmp.sh docs/axiom-honoured-declarations/evidence/d0/baseline-ci-7a476fd.log <新 CI 日志>` 退出 0。
- 不得退化：
  - wasm-gc 81/81、native 734/734、js 733/733 中的既有测试全部通过，允许变更清单中的除外；
  - M-01 与 M-02 第 1 步锁定成果对应的全部测试；
  - 允许变更清单之外，既有测试一行不改。
  - 立项红测试成员 3（`evidence/d1/red/d1_red_slice_test.mbt`）保持通过；成员 4（`NowMs`）在第 3 步之前仍为红。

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
