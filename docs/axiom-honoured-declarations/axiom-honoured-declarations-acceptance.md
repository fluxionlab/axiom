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

M-02 第 1 步（竖切），首次交验。M-02 保持 `开放`（还有第 2、3 步），本步不标 `待审`。

**提交**
- `d457bc2`：入口、两处接入、12 个测试。
- `db8a423`：2 个自然键测试（只改测试文件）。
- `2c1ab53` 及其后的文档提交：`evidence/cycle-6/`、本段、运行记录。最后一个代码提交是 `db8a423`。

**修改或交付的文件**
- `src/runtime/row_insert.mbt`（新文件）：包内函数 `insert_entity_row_in_tx(storage, tx, entity_name, fields, events)`。函数体依次是：时钟默认值的位置（只有注释，没有实现）、`materialize_rsm_initial_fields`、`storage.create_in_tx`，存储层错误包成 `RuntimeError::Storage`。
- `src/runtime/protocol.mbt`：`ComputationContext::create_owned_entity` 改为调用入口。
- `src/runtime/controller.mbt`：`dispatch_event_source` 的行插入改为调用入口；它之前的 `derived_guard.check_write` 未动。
- `src/insert_time_rsm_initial_state_test.mbt`（新文件，14 个测试，过滤器 `insert-time RSM initial state*`）：
  - EventTrack `Transform` 建行：{状态列非空, 可空} × {SQLite, PG}；
  - DataTrack `Transform` 建行（`create_owned_entity` 的另一组调用方）：同一网格；
  - `dispatch_event_source` 建行：同一网格；
  - 事件源实体声明 `Entity.identity`、自然键已存在时再次派发：{SQLite, PG}。
- 未修改：任何既有测试（`git diff 7c182b1..HEAD --stat -- src` 只有上面四个文件）；`git diff 7c182b1..HEAD -- '*.mbti'` 为空；设计文档。

**验证命令与退出码**（输出在 `evidence/cycle-6/`）
- 本步开始前的完整 CI：`7c182b1` 的树上 `bash scripts/ci.sh` 退出 0，wasm-gc 81/81、native 720/720、js 719/719（`ci-pre-step-7c182b1.txt`）。
- 红证明，参照提交 `7c182b1`：`bash scripts/escape-proof.sh --target {native,js} src 7c182b1 'insert-time RSM initial state*({sqlite,pg})'`，四次都退出 0、`ESCAPE-PROOF: red [test-failure]`、7/7 失败（`red-insert-time-rsm-{sqlite,pg}-{native,js}.txt`）。首个失败位置（测试文件行）：
  - `:266`、`:462`、`:630`、`:760`：派发抛出 `NotNullViolation`（状态列非空的变体与自然键测试）；
  - `:269`、`:465`、`:636`：事件形态，`"Create(status=NULL,version=NULL);Update(status=open,version=0)" != "Create(status=open,version=0)"`（状态列可空的变体）。
  - 红证明按后端分成两个过滤器运行：`escape-proof.sh` 只打印失败输出的最后 80 行，14 个测试合在一次运行里时前两个失败的正文会被截掉。
  - 两个自然键测试在 `7c182b1` 上停在第一次派发（`:760`，`NotNullViolation`），没有执行到「已有行不变」的断言。
- 修复后：`bash scripts/escape-proof.sh --target {native,js} src db8a423 'insert-time RSM initial state*'`，`ESCAPE-PROOF: green`，14/14（`green-insert-time-rsm-{native,js}.txt`）。
- 最近的既有测试在 `7c182b1` 上：四组过滤器都是 `ESCAPE-PROOF: green`（`escape-nearest-tests-pre-fix.txt`）。
- 立项红测试成员 3（`evidence/d1/red/d1_red_slice_test.mbt`，`d1red_m3*`）在修复后的树上：native 2/2、js 2/2 通过。文件临时放入 `src/` 运行后删除，未入库（`green-d1-member3-after-fix.txt`）。
- 完整 CI：`bash scripts/ci.sh` 在 `db8a423` 的树上退出 0；wasm-gc 81/81、native 734/734、js 733/733；墙钟 142 秒（`ci-db8a423.txt`）。CI 之后 `git status` 中没有源码或 `.mbti` 差异。`d457bc2` 的树上（12 个新测试时）退出 0，native 732/732、js 731/731（`ci-d457bc2.txt`）。
- 快照比对：`ci-db8a423.txt` 与 `ci-d457bc2.txt` 对基线日志都退出 0，sqlite 与 postgres 均 identical（`snapcmp-db8a423.txt`、`snapcmp-d457bc2.txt`）。
- 单点变异（native，`mutation-qualification.txt`）：只把 `create_owned_entity` 改回直接调用存储层，8 个 `Transform` 测试失败、6 个事件源测试通过；只把 `dispatch_event_source` 改回，6 个事件源测试失败、8 个 `Transform` 测试通过。

**R-04 的清单**
- 断言旧事件形态的既有测试：0 个。依据：修复后、未改任何既有测试时跑全套，native 728/728、js 727/727 通过（`r04-full-{native,js}-after-fix.txt`，当时树上有 8 个新测试）。
- 执行普查（`r04-census-insert-time-materialization.txt`）：在入口临时插桩后跑 native 全套，入口实际补入状态或版本的调用共 16 次，全部来自新测试；既有测试中没有一个经这两条路径向挂 RSM 的记录建行。插桩未进入任何提交。
- 允许变更清单无新增候选。
- 新测试对三条调用路径都断言建行那次派发中该记录的变更事件恰为一条 `Create`，其后没有 `Update`。

**契约 2 B 类人口在本步之后的计数**（`b2-population-db8a423.txt`，检索命令同 `evidence/d1/slice-report.md` B2）：19 处（本步前 20 处）。

| 归类 | 处数 | 位置 |
|---|---|---|
| 入口内部 | 1 | `row_insert.mbt:39` |
| 已经过入口（不再出现在检索结果中） | 2 | `protocol.mbt:611`（B2 #15）、`controller.mbt:4318`（#5） |
| 留待第 2 步，之前已有物化调用 | 13 | `controller.mbt:520`、`555`、`668`、`4563`、`4643`、`4839`；`business_transaction.mbt:700`、`778`、`1001`、`1521`、`1558`；`audit.mbt:185`、`220` |
| 留待第 2 步，之前没有物化调用 | 4 | `controller.mbt:3353`（#4）、`protocol.mbt:649`（#16）、`687`（#17）、`767`（#18） |
| 不插入行 | 1 | `controller.mbt:4623`（#7，空数组分支） |

**供验收者核对的事实**
1. 入口没有时钟参数。未使用的函数参数在 `moon check --deny-warn` 下报 `unused_value`，所以时钟默认值的位置只是函数体内的一段注释；第 3 步需要给入口及其调用点加上时钟读数。
2. `create_owned_entity` 的调用方共四处：`computations/transform.mbt:449`、`457`（DataTrack）、`1278`（EventTrack）与 `async_computations/handle.mbt:134`（异步计算的实体输出）。前三处有测试；第四处经同一函数，本步没有为它写测试。
3. 本步只建了单行实体建行这一种入口函数；批量、关系、按键 upsert、按键 ensure 的入口函数没有建。
4. 自然键已存在时已有行不变，是存储层 `create_in_tx` 冲突分支的既有行为（设计 D-04 表第一行）。两个自然键测试只在修复后的树上断言这一点；红证明与单点变异 M2 中它们都停在第一次派发，没有任何一次运行显示「已有行不变」这条断言会失败。
5. 没有写台账条目：设计第 6 节把 RSM 初值的台账放在 M-02 第 2 步。

**进度量**：由验收者判定。工作者侧，本步没有使任何一条 REQ 整条成立（REQ-05 还差其余路径）。

**实际投入**：一次工作会话，约 30 分钟：3 次完整 CI、4 组红证明、2 次修复后全套测试、1 次插桩普查、2 个单点变异。

**下一步**：第 6 圈验收。通过后进入 M-02 第 2 步。

**向主 agent 提过的问题**：无。
