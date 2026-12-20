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

## 工作者提案

M-02 第 3 步返工（卡 C8-1），第 9 圈工作者写下。M-02 的验收命令在本步结束时全部通过，工作者标 M-02 `待审`。

**提交**
- `556afca`：修复与测试，是最后一个代码提交。
- `bf0167f`：台账更正与 `evidence/cycle-9/`。
- 其后的文档提交：本段与运行记录。

**修改的条目**
- `src/migration/recompute_executor.mbt`：包内私有的 `run_migration_recomputations_in_tx` 增加参数 `tx_now_ms : Int64`。每个重建条目的 `ComputationContext::new(now_ms=...)` 改用它，此前是每个条目各读一次 `controller.now_ms()`。
- `src/migration/migrate.mbt`：原子的第 2–4 阶段事务在闭包开头读一次时钟，传给执行器。
- `src/migration/destructive_audit.mbt`：试运行事务同样在闭包开头读一次，传给执行器。
- 修复引起的行为变化：在同一个迁移事务中重建的计算，读到的 `now_ms` 也是这一个值，此前是每个条目各自的读数。迁移回填已有行的读数（`recompute_executor.mbt:243`、`keyset_batch.mbt:583`）未改。
- `pkg.generated.mbti`：本次返工无差异。全步仍只有第 8 圈已说明的一行（`Controller::propagate_mutations_in_tx` 的 `now_ms? : Int64?`）。
- 已锁定的成果未改：`src/runtime/**`、`src/async_computations/**`、`src/core/**` 本次无改动，两个既有的 NowMs 测试文件也无改动（`git diff 19cbbdf..556afca --stat` 只有上述三个迁移文件与新测试文件）。
- 台账 `docs/escaped-defects/2026-12-20-now-ms-default-on-insert-paths.md`：
  - `module` 增加 `migration`，`fix-commit: 556afca`；
  - 计算读到的时间的例外增加迁移重建；
  - 「时钟读数的来源」一段改为按调用关系派生的人口，表中增加迁移的两行；
  - 补充修复说明与红证明。

**新测试**
- `src/now_ms_migration_rebuild_test.mbt`，根包，只用返工前已有的公开接口，sqlite 与 pg 各一：
  - `NowMs on rows rebuilt in one migration transaction (sqlite)`
  - `NowMs on rows rebuilt in one migration transaction (pg)`
- 内容：迁移在一个事务内重建两个数据轨 `Transform` 目标，覆盖多条目；每个目标两行，覆盖同一条目内多行。每行回调推进时钟 100，迁移后时钟为 30400。断言四行都是 `30000`，即事务开始时的读数。

**全人口归类表**：`docs/axiom-honoured-declarations/evidence/cycle-9/clock-population.txt`。
- 检索命令与原始输出在文件开头，人口按调用关系从 `src/**` 派生：
  - `ComputationContext` 的三个构造函数；
  - 两个公开的 `propagate_mutations*_in_tx`；
  - `Scheduler` 的传播与初始化函数；
  - `run_phase1_hooks_and_propagate_once`；
  - 入口的 20 处调用点。
- 归类：
  - A 段：上下文构造 10 处；
  - B 段：传播调用，按事务的发起方；
  - C 段：入口调用点；
  - D 段：不经入口的其余读数；
  - E 段：处理器与事务审计两种写上下文的全部构造点。由检索得出，各只有一处构造，审计构造的两个调用方逐一归类；
  - F 段：验收者 14 处逐行对应到 A、B 段（取自 `evidence/cycle-8/acceptance/b2-and-clock-population-2466151.txt` 末段）。
- 每处都归为 U（该事务内唯一，写明来源）或 N（不经入口建行），没有未知。

**红证明**（`evidence/cycle-9/`）
- `bash scripts/escape-proof.sh --target {native,js} src 19cbbdf 'NowMs on rows rebuilt in one migration transaction*'`：两个目标都 `ESCAPE-PROOF: red [test-failure]`，2/2，落在取值断言上：`"NmrFirst:a=30000;NmrFirst:b=30000;NmrSecond:a=30200;NmrSecond:b=30200"`，期望四行都是 `30000`（`red-migration-rebuild-{native,js}.txt`）。
- 以 `556afca` 为参照：`ESCAPE-PROOF: green`，2/2（`green-migration-rebuild-{native,js}.txt`）。
- 验收者探针（源码取自 `evidence/cycle-8/acceptance/acceptor-probe-migration-rebuild-clock.txt`，临时放入 `src/` 后删除）：在 `556afca` 的树上，native 与 js 都输出 `AccP1:a=50000;AccP1:b=50000;AccP2:a=50000;AccP2:b=50000`（`acceptor-probe-on-556afca.txt`）。

**门禁**
- `bash scripts/ci.sh` 在 `556afca` 的树上退出 0，墙钟 137 秒（`ci-556afca.txt`）。
  - 结果：wasm-gc 81/81、native 796/796、js 795/795。
  - 相对第 8 圈多出的 2 个是新测试；既有测试全部通过，无一改动。
  - CI 之后 `git status` 只有未提交的证据，`moon info && moon fmt` 无差异。
- 快照比对：`bash docs/axiom-honoured-declarations/evidence/d1/logs/snapcmp.sh docs/axiom-honoured-declarations/evidence/d0/baseline-ci-7a476fd.log docs/axiom-honoured-declarations/evidence/cycle-9/ci-556afca.txt`，退出 0，sqlite 与 postgres 都 identical（`snapcmp-556afca.txt`）。
- d1 成员 4：`evidence/d1/red/d1_red_slice_test.mbt` 临时放入 `src/`，过滤器 `d1red_m4*`，在 `556afca` 的树上 native 与 js 都是 2/2 通过（`d1-member-4-556afca.txt`）。
- 台账「不变」一句改为列出两处例外：异步返回与迁移重建。
- B2 重算（`b2-population.txt`）：仍是 `src/runtime/row_insert.mbt` 的 5 处（`:48`、`:66`、`:96`、`:129`、`:155`）；入口调用点 20 处。

**实际投入**：约 45 分钟，含 1 次完整 CI、2 组 escape-proof（各两个目标）与 1 次探针运行。

**下一步**：第 9 圈验收（M-02 `待审`，局部续验）。

**向主 agent 提过的问题**：无。
