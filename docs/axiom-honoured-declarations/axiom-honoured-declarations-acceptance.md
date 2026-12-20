# 验收记录

第 8 圈验收者覆盖写入。本圈验收 M-02 第 3 步，是首次验收；工作者标 M-02 `待审`，所以执行了 M-02 的全部验收命令。

- 核验对象：`axiom-honoured-declarations` 最后一个提交 `2466151` 的干净克隆。最后一个代码提交是 `2d2abad`。
- 结论：**不接受**。
  - 第 7 圈「下一步要达成的结果」逐条：
    - 结果 2、3、4、6 在干净克隆上成立。
    - 结果 1 只有一处不成立：迁移重建事务内的「同一事务内多次取值相同」（卡 C8-1）。
    - 结果 5（台账）不成立：时钟来源普查漏掉了 `src/migration`，台账中「每个事务内只有一个值」的结论因此不成立。
    - 结果 7 不成立：M-02 不能标 `待审`。
  - C8-1 是阻塞的实现缺陷：同一个迁移事务内，经入口建出的行取到不止一个 `NowMs` 值，违反 REQ-06「同一事务内多次取值相同」。
  - M-02 由 `待审` 恢复为 `开放`。下一步是 M-02 第 3 步返工。

## 未闭合缺陷

### C8-1 迁移重建事务内，经入口建行的 `NowMs` 取值不唯一（阻塞）

- **现象**：`MigrationEngine::migrate` 在一个事务内重建两个数据型 `Transform` 目标，两个目标的行取到不同的时钟值。
  - 计划耦合了 `Transform` / 实体输出，且未给 `batch_size`，因此第 2–4 阶段都在同一个 `SERIALIZABLE` 事务里（`src/migration/migrate.mbt:711-734`、`:829-835`）。
  - 时钟在重建期间推进（`ManualClock`，由回调推进；真实时钟下，两个条目之间经过的时间也会推进它）。
  - 在 `2466151` 上，native 与 js 的输出相同：`AccP1:a=50000;AccP1:b=50000;AccP2:a=50200;AccP2:b=50200`。
  - 修复前提交 `938290b` 上，这四行都是 `NULL`。即多值是本步的改动带来的，任务基线上不存在。
  - 证据：`evidence/cycle-8/acceptance/acceptor-probe-migration-rebuild-clock.txt`，含探针源码。探针未入库。
- **机制（代码证据）**：
  - `run_migration_recomputations_in_tx`（`src/migration/recompute_executor.mbt:3536`）在同一个 `tx` 中逐个处理重建条目（`:3617`）。
  - 每个条目新建一个上下文：`ComputationContext::new(now_ms=controller.now_ms())`（`:4201`）。
  - `ComputationContext::new` 的插入时钟等于传入的 `now_ms`（`src/runtime/protocol.mbt`，`insert_clock_ms: now_ms`）。
  - `create_owned_entity` 的调用点在 `TransformHandle::align_entity_source` 内（`src/computations/transform.mbt:397`、`:449`）。`compute_full` 到它的调用链没有逐层读码；探针中重建出的行带时钟值（修复前为 `NULL`），由此确定重建行经过 D-04 入口。
  - 因此同一个事务中，每个条目读一次 `Controller` 时钟，取值各不相同。
- **违反的要求**：
  - REQ-06：「其它入口取 `Controller` 时钟在该事务开始时的读数；同一事务内多次取值相同」。
  - 第 7 圈验收记录「下一步要达成的结果」第 1 条。
  - `create_owned_entity` 属于 REQ-06 的人口（与 REQ-05 相同），迁移重建经由它建行。
  - 迁移重建不是 REQ-06 保护的「迁移回填」：回填改写的是已有行，重建插入的是新行。
  - Task 范围判定中被排除的「迁移重建与擦除的交互」，指的是重建与 `erase_subject` 的交互，不涉及重建行上的 `NowMs`。
- **机制·模块**：多副本漂移（同一事务的时钟值，由每个上下文构造点各自读取）· 跨模块（`runtime` 的上下文构造，`migration` 的重建执行器）。
  - 台账的普查另有一个证据归属或范围误差：
    - 「时钟读数的来源」表的人口只取了 `src/runtime`、`src/computations`、`src/async_computations` 三个包；
    - 同一段又写「从 `src/runtime` 之外到达入口……`ComputationContext::new`」，但没有列出 `ComputationContext::new` 在 `src/migration` 中的 3 个调用方（`recompute_executor.mbt:4201`、`keyset_batch.mbt:1582`、`:1678`）。
- **能否在任务基线上复现**：不能。基线上这些行都是 `NULL`，多值是本步引入的。
- **逃逸证明**：
  - 工作者的 36 + 2 个测试不经过迁移。
  - 工作者为「每个事务一个值」做的判定器是台账的时钟来源普查，它的人口是手选的三个包，没有从结构性权威派生（`ComputationContext` 构造函数与传播 API 在 `src/**` 中的全部调用方）。
  - 所以这一格未被执行，也没有被列出。
- **逃逸类别**：A，验证体系缺陷（判定器的人口定义缺了一部分）。补救是改正人口的派生方式，不只是加一个用例。
- **同类普查**（验收者自做，`evidence/cycle-8/acceptance/b2-and-clock-population-2466151.txt` 末段）：
  - 人口：`src/**` 非测试代码中 `ComputationContext::{new, for_runtime_hook, with_full_old_record_entities}` 的调用点，以及 `propagate_mutations_in_tx` / `propagate_mutations_with_phase1_in_tx` 的调用点，共 14 处。
  - 逐个核对：
    - `runtime` 4 处：第 1 阶段两处、`initialize_all`、`propagate_with_insert_clock`，各取调用方给出的值。
    - `async_computations` 5 处：
      - 异步返回：上下文与传播同值（`2d2abad`）；
      - 异步任务清理：只读一次；清理回调的上下文没有经入口建行的方法；
      - 外部流程结算、定时触发：传入 `effective_now`。
    - `computations` 2 处：有序号预留，不经入口建行（工作者已列）。
    - `migration` 3 处：
      - `keyset_batch.mbt:1582`、`:1678`：在分批短事务里，每个事务建一个上下文；
      - `recompute_executor.mbt:4201`：每个条目建一个，多个条目在同一事务内。这一处是本卡。
- **复发判断**：同因复发，按被违反的规则与失效因果确认，不是按模块名归并。被违反的规则是「同一事务内多次取值相同」，失效因果是「同一事务内有第二个读取 `Controller` 时钟的上下文构造或传播入口」。本步内这是第三次：
  - 业务事务与存储事务（工作者自查发现，`4dc835f` 修复）；
  - 应用异步返回（工作者自查发现，`2d2abad` 修复）；
  - 迁移重建（本卡）。

  前两次的定向排查漏掉迁移重建，是因为普查人口按包手选，`src/migration` 不在其中。改正方法：人口按调用关系从全部 `src/**` 派生，见「下一步要达成的结果」。
- **结构性条件**（写入完成条件）：
  - 每个事务内，经入口建行的 `NowMs` 值只有一个来源。
  - 这一点由按调用关系派生的全人口逐点归类确立，并由一个跨条目的迁移重建测试锁住。
  - 不规定实现方式。
- **阻塞判断**：阻塞（范围内），满足概念 8 的三项：
  - 使 REQ-06（承重：核心目标 2）的一句不成立；
  - 由本任务的改动造成；
  - 位于本步新建或修改的产品内容中，即入口的时钟解析与 `ComputationContext` 的插入时钟。

### 已核验、锁定保留的成果

- M-01 全部成果（第 5 圈记录）。
- M-02 第 1、2 步全部成果（第 6、7 圈记录）。本步对它们只改了一处：`src/runtime/row_insert_wbtest.mbt` 因入口签名改变补了一个实参 `0L`，断言未改。
- M-02 第 3 步中以下部分已核验，返工时不改：
  - `src/runtime/row_insert.mbt` 的 `resolve_clock_defaults` / `clock_default_properties` 与解析次序；
  - 20 处入口调用点的时钟实参（`controller.mbt`、`audit.mbt`、`protocol.mbt`、`business_transaction.mbt`）；
  - `BusinessTransactionScope` / `StorageTransactionScope` 的 `tx_started_at_ms`、`Scheduler::propagate_with_insert_clock`；
  - 异步返回的传播取上下文的读数（`engine.mbt:848`）；
  - `src/core/property.mbt` 的 `DefaultValueSpec` 文档注释；
  - `src/now_ms_default_insert_paths_test.mbt` 的 36 个测试与 `src/runtime/row_insert_clock_default_wbtest.mbt` 的 2 个测试。
- 返工的范围：只改 C8-1 与台账普查。台账中受牵连的是「时钟读数的来源」表、人口说明与相关结论句。

## 根因与范围

证据在 `evidence/cycle-8/acceptance/`。

- **门禁**（干净克隆，`2466151`）：
  - `bash scripts/ci.sh` 退出 0：wasm-gc 81/81、native 794/794、js 793/793，墙钟 146 秒（`ci-2466151.txt`）。
  - CI 之后 `git status` 干净，即 `moon info && moon fmt` 无未提交差异。
  - 快照比对退出 0，sqlite 与 postgres 都 identical（`snapcmp-2466151.txt`）。
  - `.mbti`：`git diff 0d234a4..HEAD -- '*.mbti'` 只有一行，`Controller::propagate_mutations_in_tx` 增加 `now_ms? : Int64?`。可选参数，既有调用点不变，与同文件 `propagate_mutations_with_phase1_in_tx` 的同名参数一致。`ci.sh` 第 2 步校验了 native 与 js 无分叉。
  - REQ-10：`git diff --diff-filter=M 7a476fd..HEAD` 中被修改的既有测试仍只有 `src/runtime/v2_properties_and_routing_test.mbt`（在清单内，本步未改它），没有删除或改名。`row_insert_wbtest.mbt` 是本任务第 2 步新增的文件，不属于 REQ-10 的既有测试。
  - 术语：本步对 `src` 与台账的增量中没有下游业务词汇。
- **红证明**（验收者自跑）：
  - `escape-proof.sh --target {native,js} src 938290b 'NowMs default on insert paths*'`：两个目标都是 `red [test-failure]`，36/36 失败（`red-nowms-{native,js}.txt`）。`git diff 0d234a4..938290b -- src` 为空。
  - 逐个归因：在 `938290b` 的临时 worktree 中放入测试文件，完整运行同一过滤器（`red-nowms-full-{native,js}.txt`）。两个目标相同：
    - 34 个落在 17 处首条列值断言上，值为 `NULL`；
    - 交互事件行 2 个落在派发辅助函数 `:149`，报 `NOT NULL`。
  - 「事务内一个值」的三组，以 `37243a7` 为参照：两个目标都是 `red [test-failure]`，6/6。得到的是事务中途的读数，如 `pb-default=18100`、`a-default=20500`、`ph-default=22200`（`red-txclock-{native,js}.txt`）。
  - 异步返回组，以 `4dc835f` 为参照：两个目标都是 `red [test-failure]`，2/2，`copy-as-default=23200`，期望 `23100`（`red-async-{native,js}.txt`）。
  - 修复后：这些测试在 `ci.sh` 的 native 与 js 全套中通过。
  - 立项红测试成员 4：验收者在 `2466151` 上运行，native 与 js 都是 2/2 通过（文件临时放入 `src/` 后删除）。这次运行的输出没有存档；工作者的同一结果见其文件 `evidence/cycle-8/d1-member-4-after-fix.txt`。
- **独立派生的变体**（工作者未列；`acceptor-variant-dispatch-clock.txt`）：
  - 输入：处理器先推进时钟、再建行，同一派发中的事件轨 `Transform` 也建行，两个实体的时钟列都声明为非空。
  - `2466151` 上 native 与 js 都 2/2 通过：两行都取派发的 `now_ms`。由此确认派发内的传播不另读时钟。
  - `Controller::create_fact` 缺省该键时取时钟值；显式 `Null` 保持原样，因而被非空约束拒绝。
  - `938290b` 上 2/2 失败（`RuntimeError::Storage`）。
- **单点变异**（验收者自做，已还原）：让 `clock_default_properties` 忽略关系自身的声明。结果 36 个中 8 个失败，都是带关系的组，sqlite 与 pg 各 4 个（`mutation-relation-declarations.txt`）。
- **B2 人口重算**（`b2-and-clock-population-2466151.txt`）：
  - 仍是 5 处，全部在 `src/runtime/row_insert.mbt` 的入口函数内（`:48`、`:66`、`:96`、`:129`、`:155`）。
  - 入口调用点 20 处，时钟值是必填实参。
- **对工作者留待判定的三项的裁定**：

  1. **业务事务内的派发**取本次派发的 `now_ms`，同一 SQL 事务里因此可以有多个值。
     - REQ-06 的两句在这里不能同时成立：「交互派发内取本次派发的 `now_ms`」与「同一事务内多次取值相同」。
     - 这个组合 REQ-06 没有规定，按固定约束 5 决定，取派发一句。理由：
       - 派发的 `now_ms` 也是该派发的事件行 `created_at`，也是处理器读到的时间；
       - 改取事务开始时的读数，会使同一派发内的行时间与事件时间不一致，并改变 `BusinessTransactionScope::dispatch` 的既有时间语义，这超出本任务。
     - 第 7 圈「下一步要达成的结果」第 1 条把「同一事务内」展开为「同一次派发或同一批量」，与此一致。
     - 变异 M13 锁住了这一取舍。
     - 迁移重建（C8-1）不属于这种情形：它没有派发一句可依，两个值来自同一个入口的两次读取。
  2. **多事务操作与调用方给出的时间**：保留期维护、一次触发排空、外部流程结算与定时触发执行。它们取调用方给出的 `now_ms`，或在操作开始时读一次，各事务共用。
     - 每个事务内只有一个值。验收者只亲自核对了外部流程结算（`external_process.mbt:1590-1592`、`:1896-1899`）与定时触发的传播（`scheduled_trigger.mbt:2157-2160`）。保留期维护一行沿用工作者的普查表，不算锁定，由返工的全人口归类重新核对。
     - 「该事务开始时的读数」对这一组合没有规定，按以下理由接受：
       - Task 对派发规定的值本身就是操作开始时的一次读数：`Controller::dispatch` 在重试循环之外读 `now_ms`（`controller.mbt:3800`、`:3876` 起的 `run_with_transaction_retry`），重试事务沿用它。
       - 这些操作的 `now_ms` 也是其中计算读到的时间（如 TTL 截止）。行的时间与计算的时间在同一事务内一致。
     - 不阻塞，列入「供独立评审参考」。
  3. **异步返回的传播**：计算读到的 `now_ms` 改为上下文的读数（两次读数原本就在同一事务内）；新增公开可选参数。
     - 接受。同一事务内计算与建行取同一个时间，与 REQ-06 的方向一致。
     - 没有既有测试受影响，快照不变。
     - `.mbti` 的这一行已逐条说明（见上）。
- **预期 (b) 的例外核对**：交互事件行、分组宿主、第 1 阶段组与异步返回组只断言缺省键。验收者读码确认：
  - 交互事件行的字段由运行时固定构造：`interaction_name`、`user_id`、`payload_json`、`created_at`（`controller.mbt:3343-3353`）；
  - 分组宿主的字段只有连接键（`agg_common.mbt:2269-2275`）。

  这两组的调用方给不了其它键的值，显式值的组合不可达。即使某个固定键或连接键声明了 `NowMs`，它也已由调用方显式提供，保持原样走的是同一个 `resolve_clock_defaults`，与其它路径上已断言的分支相同。

  第 1 阶段组与异步返回组的行由测试回调构造，经过的是同一个入口函数 `insert_entity_row_in_tx`。显式值与显式 Null 的分支已在其它经过该函数的路径上断言，所以判为等价组合，不是不可达。

  以上都不增加完成条件。
- **供独立评审参考的事实**（不阻塞）：
  - 上面裁定 1、2 的两个组合。
  - 验收者 14 处检索的范围：`ComputationContext` 的三个构造函数与两个公开传播 API 的调用点。不含直接调用 `Scheduler::propagate_with_async_hooks` 的地方，也不含 `src/runtime` 中其它的 `clock.now_ms()` 读数（如 `controller.mbt` 中的 10 处）。工作者普查表中关于 `erase_subject`、计算初始化、`recompute_time_dependent` 与保留期维护的各行未经验收者核对，不算锁定。返工的全人口归类须覆盖这些。
  - 台账的 `mechanism: ddl-generation` 是在词表内的近似归类，台账已写明理由。
  - `clock_default_properties` 对合并输入的查找比存储层取 `Literal` 默认值多一种情形：输入自身声明 `NowMs`、合并公共属性声明同名 `Literal` 时，取时钟值，而存储层会取 `Literal`。这与台账写的「第一个带默认值的声明决定」一致，没有测试覆盖这一组合。
- **对上一圈预期的核对**（第 7 圈验收者写下）：
  - (a) 命中。
    - 在 `938290b` 上 native 与 js 都是 `red [test-failure]`，36/36，逐个落在列值断言或 `NOT NULL` 上。
    - 修复后在 `ci.sh` 中通过。
    - 两组后续参照（`37243a7`、`4dc835f`）同样是 `red [test-failure]`。
  - (b) 命中，附例外：契约 2 A 类的每条路径加交互事件行都有 SQLite 与 PostgreSQL 测试；四组只断言缺省键，依据见上；按键 upsert 命中已有键时时钟列不变（白盒测试）。
  - (c) 未命中。C8-1 阻塞，M-02 未判 `已完成`。
  - 投入：
    - 工作者：主 agent 记录的墙钟约 62 分钟，工作者自报活动时间约 160 分钟，预计 60–90 分钟。
    - 验收：约 75 分钟，预计 45 分钟。超出的时间用在迁移探针与三项裁定上。

## 下一步要达成的结果

M-02 第 3 步返工。

依据：
- Task 核心目标 2、REQ-06、REQ-09、REQ-10；
- 设计 D-04、D-06、R-06；
- 本记录卡 C8-1。

要成立的结果：

1. **迁移重建事务内一个值。** 在一个迁移事务内经 D-04 入口建出的全部行，`NowMs` 列只取一个值。
   - 该值是 `Controller` 时钟在该事务开始时的读数。
   - 覆盖同一事务内多个重建条目、同一条目内多行两种情形。
   - 迁移回填已有行的现有行为不变：清单之外的既有测试一行不改且全部通过。
2. **全人口归类。** 时钟来源的人口按调用关系从 `src/**` 全部非测试代码派生，不按包手选，范围是：
   - `ComputationContext` 的全部构造函数；
   - `propagate_mutations_in_tx` / `propagate_mutations_with_phase1_in_tx` 与 `Scheduler` 传播函数；
   - `Controller` 与作用域的写入 API。

   验收者的检索结果可作对照（`evidence/cycle-8/acceptance/b2-and-clock-population-2466151.txt` 末段，14 处）。要求：
   - 每处写明它所在事务的取值来源，并归类为「该事务内唯一」或「不经入口建行」；
   - 未能归类的判未知并失败；
   - 台账「时钟读数的来源」表、人口说明与结论句据此更正。
3. **红证明。**
   - 新测试放在不引用新符号的包中，断言一个迁移事务内两个以上重建条目的行取同一个值，时钟在重建期间推进。
   - 以本次返工修复之前的提交为参照，`escape-proof.sh` 在 native 与 js 上都是 `red [test-failure]`，失败落在取值断言上。
   - 修复后在 `ci.sh` 中通过。
4. **不变的部分。** 已锁定的成果不改；修复引起的改动逐条说明。
5. **门禁。**
   - `bash scripts/ci.sh` 退出 0。
   - 快照比对退出 0。快照场景含迁移重建；出现漂移时按 R-06 的分支处理，不由工作者或验收者改基线。
   - `.mbti` 差异逐条说明，native 与 js 无分叉。
6. **里程碑。** M-02 的全部验收命令通过且 1–5 成立时，工作者标 M-02 `待审`。

完成条件：
- 1–6 成立；
- 有检查点提交；
- 本文件末尾有新的「工作者提案」，列出修改的条目、全人口归类表的位置与红证明输出。

下一圈的预期（第 9 圈验收者核对）：
- (a) 新的迁移重建测试在返工修复前的提交上 native 与 js 都是 `red [test-failure]`，落在取值断言上；修复后在 `ci.sh` 中通过。验收者的探针（`acceptor-probe-migration-rebuild-clock.txt` 中的源码）在新 HEAD 上，两个目标的行取同一个值。
- (b) 全人口归类表覆盖验收者检索的 14 处与工作者另行派生的成员，没有「未知」；台账结论句与表一致。
- (c) M-02 在第 9 圈的局部续验中判 `已完成`。

预计投入：
- 工作者 30–60 分钟，按「模型放置」用 Opus 5.5 high；
- 验收约 30 分钟，局部续验：卡 C8-1、本次 `git diff`、一次完整 CI 与快照比对。

## 门禁

- 当前应红：本次返工新写的迁移重建测试（在返工修复前的提交上）。
- 完成应绿：
  - 上述测试；
  - `src/now_ms_default_insert_paths_test.mbt`（36 个）与 `src/runtime/row_insert_clock_default_wbtest.mbt`（2 个）；
  - 立项红测试成员 4；
  - M-02 第 1、2 步的全部测试（`src/insert_time_rsm_initial_state*_test.mbt`、`src/storage/upsert_insert_only_fields_test.mbt`、`src/runtime/row_insert_wbtest.mbt`）；
  - `bash scripts/ci.sh` 退出 0；
  - 快照比对退出 0。
- 不得退化：
  - wasm-gc 81/81、native 794/794、js 793/793 中的既有测试全部通过，允许变更清单中的除外；
  - 允许变更清单之外，既有测试一行不改；
  - B2 检索的全部命中仍在 `src/runtime/row_insert.mbt` 的入口函数内。

## 工作者提案（第 8 圈工作者写下，保留供下一圈覆盖）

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
