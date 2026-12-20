# 验收记录

第 9 圈验收者覆盖写入。本圈是 M-02 第 3 步返工（卡 C8-1）的局部续验；工作者标 M-02 `待审`，所以 M-02 的全部验收命令执行了一次。

- 核验对象：`axiom-honoured-declarations` 最后一个提交 `16429ff` 的干净克隆。最后一个代码提交是 `556afca`。
- 结论：**接受**。M-02 判 `已完成`。
  - 第 8 圈「下一步要达成的结果」1–6 在干净克隆上全部成立。
  - 卡 C8-1 关闭。
  - 没有新的实现缺陷。
- 状态头：
  - `milestones` 1/3 → 2/3；`current-milestone` M-03。
  - `progress` open-reqs 6 → 5（REQ-06 成立）。
  - `risks` 仍为 6/9：本里程碑的 R-04、R-07 已在第 6、7 圈退休；R-06 要到 M-03 比对后才退休。
  - `cycle` 8/14 → 9/14。
  - `next-step`：M-03 第 1 步。

## 未闭合缺陷

无。

### 本圈关闭的卡

**C8-1 迁移重建事务内，经入口建行的 `NowMs` 取值不唯一**：已关闭，修复提交 `556afca`。

- 修复：迁移的原子事务（`src/migration/migrate.mbt:837`）与破坏性审计的试运行事务（`destructive_audit.mbt:501`）在事务闭包开头读一次时钟，交给 `run_migration_recomputations_in_tx`。该函数内唯一的上下文构造点（`recompute_executor.mbt:4207`）使用这个值。
  - 该函数只有这两个调用方。
  - `src/migration` 不经其它方式到达入口：没有传播调用，也没有直接的入口调用。
- 红证明（验收者在干净克隆中自跑）：
  - `escape-proof.sh --target {native,js} src 19cbbdf 'NowMs on rows rebuilt in one migration transaction*'`，两个目标都是 `red [test-failure]`，2/2。
  - 失败落在取值断言 `:171` 上：得到 `NmrFirst:a=30000;NmrFirst:b=30000;NmrSecond:a=30200;NmrSecond:b=30200`，期望四行都是 `30000`。
  - 输出：`evidence/cycle-9/acceptance/red-migration-rebuild-{native,js}.txt`。
  - 修复后，这两个测试在 `ci.sh` 的 native 与 js 全套中通过。
- 验收者探针（第 8 圈源码，另加一个 PostgreSQL 变体；临时放入 `src/` 后删除）：在 `16429ff` 上 native 与 js、SQLite 与 PostgreSQL 都输出 `AccP1:a=50000;AccP1:b=50000;AccP2:a=50000;AccP2:b=50000`（`evidence/cycle-9/acceptance/acceptor-probe-on-16429ff.txt`）。
- 结构性条件（「每个事务内，经入口建行的 `NowMs` 值只有一个来源」）已由全人口归类确立，见「根因与范围」。

### 已核验、锁定的成果

- M-01 全部成果（第 5 圈）。
- M-02 全部成果（第 6–9 圈）：入口与 RSM 初值、20 处入口调用点、按键 upsert 的仅插入字段、`NowMs` 的解析与时钟来源、迁移重建的单一读数，以及相关测试与台账。

## 根因与范围

证据在 `evidence/cycle-9/acceptance/`。

- **门禁**（干净克隆，`16429ff`）：
  - `bash scripts/ci.sh` 退出 0：wasm-gc 81/81、native 796/796、js 795/795，墙钟 145 秒（`ci-16429ff.txt`）。比第 8 圈多 2 个测试，就是新增的迁移重建测试。
  - CI 之后 `git status` 干净，即 `moon info && moon fmt` 无未提交差异。
  - 快照比对退出 0，sqlite 与 postgres 都 identical（`snapcmp-16429ff.txt`）。快照场景含迁移重建（`rebuild_count:2`），未漂移。
  - `.mbti`：`git diff 19cbbdf..HEAD -- '*.mbti'` 为空。全步仍只有第 8 圈说明过的一行（`Controller::propagate_mutations_in_tx` 新增 `now_ms? : Int64?`）。native 与 js 无分叉由 `ci.sh` 第 2 步校验。
  - REQ-10：`git diff --diff-filter=M 7a476fd..HEAD` 中被修改的既有测试仍只有 `src/runtime/v2_properties_and_routing_test.mbt`（在清单内）；没有删除或改名。
  - 术语：本次增量（三个迁移文件、新测试、台账）中没有下游业务词汇。
- **M-02 的全部验收命令**（契约 2）：
  - A 类：
    - 各路径的测试在 `ci.sh` 中通过；它们的红证明已在第 6–8 圈锁定。
    - 立项红测试成员 3 与 4 在 `16429ff` 上 native 与 js 都是 4/4 通过（`d1-members-3-4-16429ff.txt`；文件临时放入 `src/` 后删除）。
    - R-07 的冲突分支测试在 `ci.sh` 中通过。
  - B 类：存储层建行 API 的调用点按 `slice-report.md` B2 的命令重算，仍是 5 处，全部在 `src/runtime/row_insert.mbt` 的入口函数内（`b2-population-16429ff.txt`）。入口调用点 20 处：`controller.mbt` 9、`protocol.mbt` 4、`business_transaction.mbt` 5、`audit.mbt` 2。
  - 快照比对：见上。
- **全人口归类的独立核对**（`clock-population-reconciliation.txt`）：
  - 在干净克隆中重跑工作者证据文件开头的检索命令，67 行输出与工作者的原始输出逐行相同。
  - 其中 10 行是函数定义，57 行是调用，逐行对应到工作者表中的 A、B 两段。
  - 只有一行没有在表中按行号列出：`controller.mbt:2977`，即 `run_phase1_hooks_and_propagate_once` 内的 `propagate_with_insert_clock`。
    - 验收者归为「该事务内唯一」：它把调用方的 `now_ms` 与 `insert_clock_ms` 原样转交，与同一函数 `:2954` 的上下文取值相同，函数内不读时钟。
    - 这是表的一处漏列（验证缺口），不影响结论，已由本记录补齐，不退回。
  - `ComputationContext` 的构造：除三个构造函数外只有 `with_owner_scope`，它从 `self` 复制插入时钟（`protocol.mbt:212`），不会引入新的读数。
  - 入口函数在 `src/runtime` 包内私有，其它包只能经 `ComputationContext`、写上下文与 `Controller` / 作用域的写入 API 到达。
  - 第 8 圈标为「不算锁定」的各行，本圈逐个读码核对，都成立：
    - `erase_subject`：重试循环之外读一次（`compliance.mbt:2299`），第 C 阶段的两次传播用它。
    - `recompute_time_dependent`：开事务前读一次（`controller.mbt:1724`）。
    - `setup` / `setup_with_mode`：各读一次（`:2075`、`:2112`）。
    - 保留期维护：整次维护读一次（`retention.mbt:423`），各批次事务共用。
    - 异步任务清理：每张任务表一个框架事务，每个事务调用一次传播。
    - 定时触发：四个调用点都把 `effective_now` 传给传播。
  - 未知：0。
- **逃逸与复发**：第 8 圈已写明（A 类，判定器人口按包手选）。本次人口按调用关系从 `src/**` 检索，覆盖了 `src/migration`，补救的是判定器本身。重跑同一检索没有发现新的成员。
- **对工作者声明的偏离的裁定**：迁移重建中，计算读到的 `now_ms` 也改为该事务开始时的读数，没有为插入时钟另设参数。
  - 判据与第 8 圈裁定 3 相同：
    - 同一事务内计算与建行取同一个时间，符合 REQ-06 的方向；
    - 没有既有测试受影响；
    - 快照（含迁移重建）不变；
    - 改动的是包内私有函数，`.mbti` 无差异。
  - 接受。
- **供独立评审参考的事实**（不阻塞；前三项沿用第 8 圈，主 agent 留待下一次独立评审一并提交）：
  - 业务事务内的派发取该次派发的 `now_ms`，一个 SQL 事务里因此可以有多个值（第 8 圈裁定 1）。
  - 保留期维护、触发器排空、外部流程结算与定时触发按操作读一次，各事务共用（第 8 圈裁定 2）。
  - 合并输入自身声明 `NowMs`、合并公共属性声明同名 `Literal` 时，入口取时钟值，而存储层会取 `Literal`。没有测试覆盖这一组合。
  - 迁移的原子事务中，回填已有行（`backfill_new_fact_property_defaults_in_tx`，`recompute_executor.mbt:243` 自读一次）与重建新行（`tx_now_ms`）在同一个事务内各取一次读数，时钟在两者之间推进时值不同。
    - Task 与第 8 圈结果 1 都要求「迁移回填已有行的现有行为不变」，结果 1 的范围是经入口建出的行，所以这里不是缺陷。
    - 记录这个组合，供判断是否需要统一。
  - 新测试的时钟在事务开始之前不推进，所以它区分不了「事务开始时的读数」与「开事务之前更早的一次读数」。这一点由读码确立：读数是事务闭包的第一条语句。
  - 本任务五份台账（`docs/escaped-defects/2026-12-20-*.md`）中出现「第 N 圈」「卡 C8-1」之类的内部轮次代号，共 41 处，其中一部分是证据路径。
    - 项目画像第 5 节第 5 条禁止在代码注释、错误信息、测试名称与设计文档中出现内部轮次代号；REQ-11 的术语卫生只针对下游业务词汇。
    - 台账是否属于该条的适用范围，未裁定。M-03 第 2 步做术语卫生时一并核对。
- **对上一圈预期的核对**（第 8 圈验收者写下）：
  - (a) 命中。新测试在 `19cbbdf` 上 native 与 js 都是 `red [test-failure]`，落在取值断言上；修复后在 `ci.sh` 中通过。验收者探针在新 HEAD 上，两个目标的行都取同一个值。
  - (b) 命中，附一处漏列。归类表覆盖验收者的 14 处与另行派生的成员，没有「未知」；台账结论句与表一致。漏列的 `controller.mbt:2977` 由验收者归类。
  - (c) 命中。M-02 判 `已完成`。
  - 投入：
    - 工作者：执行环境报告墙钟约 12 分钟，工作者自报约 45 分钟，预计 30–60 分钟。
    - 验收：约 35 分钟，预计约 30 分钟。

## 下一步要达成的结果

M-03 第 1 步。

依据：
- Task 核心目标 3、REQ-07、REQ-09、REQ-10、REQ-11；
- 设计 D-07、R-05、R-06、R-09，契约 3 的 A 类。

要成立的结果：

1. **隔离级在 BEGIN 前保守定级。** 已注册处理器的非查询交互，经 `Controller::dispatch` 派发时，在开事务之前把隔离级定为两者中较高者：
   - 计划隔离级；
   - schema 中任一绑定要求的最高隔离级。后者由 `src/core` 在编译计划时算出，随计划提供，运行时不扫描绑定。

   约束：
   - 声明了 `Interaction.data` 不豁免。
   - `DispatchOptions.isolation_override` 的现有优先级不变。
   - 不新增任何 `raise RequireSerializableRetry`。
   - 不引入事务中途升级。
   - `src/core` 保持 wasm-gc 可编译、无 FFI。
2. **可观察结果**，SQLite 与 PostgreSQL 各一，native 与 js 都通过：
   - 含要求 `Serializable` 的绑定的 schema 中，带处理器的非查询交互：`DispatchResult.isolation == Serializable`，处理器内 `current_isolation()` 与之一致，`DispatchResult.attempts == 1`。
   - 声明 `data` 指向另一记录的变体同样成立。
   - 不变的部分：没有注册处理器的交互与查询交互的隔离级；`isolation_override` 仍然生效。
3. **红证明**（REQ-09）：
   - 新测试不引用修复才引入的公开符号。
   - 以修复前的提交为参照，`escape-proof.sh` 在 native 与 js 上都是 `red [test-failure]`，失败落在隔离级断言上。
   - 修复后通过。
   - 立项红测试成员 5 在新 HEAD 上通过。
4. **R-05 退休**：
   - 实现后跑全套（含 PostgreSQL），列出因隔离级提高而失败或需改动的既有测试；按 R-05 的分支处理，候选进入设计的允许变更清单（测试名、原断言、新断言、REQ）。
   - 清单为空时写明依据：全套通过，既有测试一行未改。
5. **台账**：`docs/escaped-defects/` 下一条，按协议定级。
6. **门禁**：
   - `bash scripts/ci.sh` 退出 0。
   - 快照比对退出 0。D-07 的新字段不进入迁移清单编码，也不进入任何被快照的文本；出现漂移时按 R-06 的分支处理。
   - `.mbti` 差异逐条说明，native 与 js 无分叉。

完成条件：
- 1–6 成立；
- 有检查点提交；
- 验收记录末尾有「工作者提案」。

下一圈的预期（第 10 圈验收者核对）：
- (a) 新测试在修复前的提交上 native 与 js 都是 `red [test-failure]`，落在隔离级断言上；在新 HEAD 上通过；立项红测试成员 5 在新 HEAD 上 native 与 js 都通过。
- (b) 干净克隆上 `bash scripts/ci.sh` 退出 0，快照比对退出 0，`.mbti` 差异只有 `src/core` 计划上的新字段（或同等的只读访问器），并逐条说明。
- (c) 第 10 圈首次验收判「接受」，没有阻塞缺陷。

预计投入：
- 工作者 60–90 分钟，按「模型放置」用 Opus 5.5 high；
- 验收 30–45 分钟：一次完整 CI、红证明两个目标、快照比对，以及对 `Controller::dispatch` 选定隔离级处的差异审查。

## 门禁

- 当前应红：M-03 第 1 步的新测试（在修复前的提交上）；立项红测试成员 5（在 `16429ff` 上）。
- 完成应绿：
  - 上述测试；
  - `bash scripts/ci.sh` 退出 0；
  - 快照比对退出 0；
  - `moon test --target wasm-gc src/core`（`ci.sh` 第 4 步）。
- 不得退化：
  - wasm-gc 81/81、native 796/796、js 795/795 中的既有测试全部通过，允许变更清单中的除外；
  - 允许变更清单之外，既有测试一行不改；
  - M-01 与 M-02 的全部测试；
  - B2 检索的全部命中仍在 `src/runtime/row_insert.mbt` 的入口函数内。

## 工作者提案

M-03 第 1 步（D-07）。证据目录 `evidence/cycle-10/`。

提交：
- `3b5e706` 修复：`src/core/plan.mbt`、`src/core/compiler_passes.mbt`、`src/core/pkg.generated.mbti`、`src/runtime/controller.mbt`；新测试 `src/handler_dispatch_isolation_test.mbt`、`src/core/max_binding_isolation_test.mbt`。
- `c99155c` 既有测试改动（R-05 候选）：`src/runtime/v2_runtime_contracts_test.mbt`。
- `211c348` 文档：台账 `docs/escaped-defects/2026-12-20-handler-dispatch-isolation.md`（`fix-commit: 3b5e706`）、设计允许变更清单新增一行（标为候选）、本段、`retro.md`、证据。
- `b37fd4e` 注释：`Controller::dispatch` 与 `resolve_plan_isolation` 的文档注释写明处理器交互的提高。只改注释。
- 其后一个文档提交：补充证据、台账措辞与本段。

变更：
- core：`CompiledSchemaPlan.max_binding_isolation : ExecutionIsolation`，由 `schema.computation_bindings` 经 `binding_requires_serializable` 一次算出；`empty()` 为 `ReadCommitted`；`explain()` 增加一行。
- runtime：`Controller::dispatch_static_isolation`（私有）在 `resolve_plan_isolation` 之前，对非 `Get` 且 `action_handlers` 含该交互的派发取计划值与 `max_binding_isolation` 的较高者。`isolation_override` 分支不变。没有改 `BusinessTransactionScope::dispatch`、`dispatch_event_source`。

`.mbti` 差异（`git diff 4cb59b1..HEAD -- '*.mbti'`）：只有 `src/core/pkg.generated.mbti` 一行，`CompiledSchemaPlan` 新增字段 `max_binding_isolation : ExecutionIsolation`。其它包无差异。

验证命令与结果：
- `escape-proof.sh --target {native,js} src 4cb59b1 'handler-backed dispatch isolation*'`：两个目标都是 `red [test-failure]`，4/4，失败都在 `src/handler_dispatch_isolation_test.mbt:208`（隔离级组合断言）。`red-pre-fix-{native,js}.txt`。
- `escape-proof.sh --target native src 4cb59b1 'dispatch isolation unchanged*'`：`green`，2/2（对照）。`controls-pre-fix-native.txt`。
- `escape-proof.sh --target {native,js} src HEAD '*dispatch isolation*'`（HEAD = `c99155c`）：`green`，6/6。`green-head-{native,js}.txt`。
- `moon test --target {wasm-gc,native,js} src/core -f '*max_binding_isolation*'`：1/1。
- 立项红测试成员 5（临时放入 `src/` 后删除），`c99155c` 上 native 与 js 各 2/2 通过。`d1-member-5-c99155c.txt`。
- `escape-proof.sh --target native src/runtime 4cb59b1 'Pass 6 static transaction isolation direct dispatch*'`：`red [test-failure]`，改动后的既有断言在修复前失败于 `:1435`（`ReadCommitted != Serializable`）。`red-pre-fix-runtime-writeplain-native.txt`。
- `bash scripts/ci.sh`：
  - 在 `3b5e706` 上退出非 0：native 803 中 1 个失败，即 `v2_runtime_contracts_test.mbt:1434`（`Serializable != ReadCommitted`）。`ci-3b5e706-r05-discovery.txt`。
  - 改动该测试后（工作树内容与 `c99155c` 相同）退出 0：wasm-gc 82/82、native 803/803、js 802/802。`ci-c99155c.txt`。
  - 在最后一个代码提交 `b37fd4e` 上退出 0：wasm-gc 82/82、native 803/803、js 802/802，墙钟 146 秒；之后 `git status` 只有未提交的证据文件。`ci-b37fd4e.txt`。
- 快照比对：`snapcmp.sh ... ci-b37fd4e.txt` 退出 0，sqlite 与 postgres 都 identical。`snapcmp-b37fd4e.txt`（`c99155c` 上同样一致：`snapcmp-c99155c.txt`）。
- 非测试代码中 `raise RequireSerializableRetry`：0 处。
- 执行处理器的入口与 `run_with_transaction_retry` 调用方的检索输出和归类：`population-and-diffs.txt`。
- REQ-10：`git diff --diff-filter=M --name-only 7a476fd..HEAD` 中被修改的既有测试文件为 `v2_properties_and_routing_test.mbt`（已在清单内）与 `v2_runtime_contracts_test.mbt`（本步候选）；没有删除或改名。

R-05：
- 全套（含 PostgreSQL，native 与 js）只有上述一个既有测试受影响，四处断言（SQLite 两处、PostgreSQL 两处），已作为候选写入设计第 2 节的允许变更清单。
- 受影响人口的核对：临时在 `dispatch_static_isolation` 中打印被提高的派发（未提交），跑完整 native 套件，得到被提高的交互名及其所在测试文件，并检索这些文件中对隔离级、`attempts`、重试次数的断言。`r05-raised-population.txt`。
- 同一文件写明 `find_interaction_plan` 为 `None` 的分支不可达的依据（`Schema` 只能经 `Schema::compile` 构造）。
- 请验收者核对后决定 R-05 是否退休。

进度量：open-reqs 当前 5。按工作者自测，本步若被接受，REQ-07 成立，值为 4。来源是设计第 6 节的口径；该值由验收者重算。

实际投入：约 50 分钟。

下一步：M-03 第 2 步（D-08、全仓门禁、推送与开 PR）。

向主 agent 提过的问题：无。
