# 验收记录

第 10 圈验收者覆盖写入。本圈是 M-03 第 1 步（D-07）的首次验收。工作者没有标 `待审`（第 2 步未做），所以本圈执行的是受本步改动影响的验收命令：一次完整 CI、红证明（两个目标）、对照、快照比对，加上对 `Controller::dispatch` 选定隔离级处的差异审查。

- 核验对象：`axiom-honoured-declarations` 最后一个提交 `01071de` 的干净克隆。最后一个代码提交是 `b37fd4e`。
- 结论：**接受**。
  - 第 9 圈「下一步要达成的结果」1–6 在干净克隆上全部成立。
  - 没有实现缺陷。
  - REQ-07 判成立。
- 状态头：
  - `progress` open-reqs 5 → 4（REQ-07 成立）。
  - `risks` 6/9 → 7/9（R-05 退休）。
  - `cycle` 9/14 → 10/14。
  - `milestones` 仍为 2/3，M-03 保持 `开放`（第 2 步未做）。
  - `next-step`：M-03 第 2 步。

## 未闭合缺陷

无。

### 已核验、锁定的成果

- M-01 全部成果（第 5 圈）。
- M-02 全部成果（第 6–9 圈）。
- M-03 第 1 步（本圈）：
  - `CompiledSchemaPlan.max_binding_isolation` 及其计算；
  - `Controller::dispatch_static_isolation` 与它在 `dispatch_with_post_commit_depth` 中的接入；
  - `src/handler_dispatch_isolation_test.mbt`、`src/core/max_binding_isolation_test.mbt`；
  - 允许变更清单中 `v2_runtime_contracts_test.mbt` 一行（已由「候选」改为生效）；
  - 台账 `docs/escaped-defects/2026-12-20-handler-dispatch-isolation.md`。

## 根因与范围

证据在 `evidence/cycle-10/acceptance/`。

- **门禁**（干净克隆，`01071de`）：
  - `bash scripts/ci.sh` 退出 0：wasm-gc 82/82、native 803/803、js 802/802，墙钟 141 秒（`ci-01071de.txt`）。比第 9 圈多 7 个 native 测试与 1 个 wasm-gc 测试：新增的 6 个根包测试，加上 `src/core` 的 1 个测试（它在三个目标上都跑）。
  - CI 之后 `git status` 干净，即 `moon info && moon fmt` 无未提交差异。
  - 快照比对退出 0，sqlite 与 postgres 都 identical（`snapcmp-01071de.txt`）。R-06 在本步不漂移：新字段只出现在 `explain()` 中，没有进入迁移清单编码或被快照的文本。
  - `.mbti`：`git diff 4cb59b1..HEAD -- '*.mbti'` 只有 `src/core/pkg.generated.mbti` 一行，`CompiledSchemaPlan` 新增 `max_binding_isolation : ExecutionIsolation`。
    - 说明：`CompiledSchemaPlan` 是 `pub(all)`，新增字段使外部以结构体字面量构造它的代码不能再编译。这符合负责人「不以向后兼容为由」的判据，仓库内没有这种构造（CI 通过）。
    - native 与 js 无分叉，由 `ci.sh` 第 2 步校验。
  - 非测试代码中 `raise RequireSerializableRetry`：0 处。
  - REQ-10：`git diff --diff-filter=MDR 7a476fd..HEAD -- '*_test.mbt' '*_wbtest.mbt' '*.mbt.md'` 只有两个文件被修改，都在清单内：`v2_properties_and_routing_test.mbt` 与 `v2_runtime_contracts_test.mbt`。后者的改动只有该测试内的四处断言和一行注释（`:1431-1436`、`:1471-1472`）。按交互计划的断言（`ReadCommitted`）保留。
  - 术语：本步增量（core、runtime、两个新测试、台账）中没有下游业务词汇。新台账中没有内部轮次代号。
- **A 类（契约 3）**：
  - 红证明（验收者在干净克隆中自跑）：`escape-proof.sh --target {native,js} src 4cb59b1 'handler-backed dispatch isolation*'`，两个目标都是 `red [test-failure]`，4/4。四个测试都失败在 `src/handler_dispatch_isolation_test.mbt:208` 的组合断言上，SQLite 与 PostgreSQL 都失败（`red-pre-fix-{native,js}.txt`）。
    - 计数绑定：四个交互修复前都是 `result=ReadCommitted,handler=ReadCommitted,attempts=1`。
    - 数据轨 `Transform`：`WriteBUpdateDataB` 修复前已是 `Serializable`，其余三个是 `ReadCommitted`。与台账的说明一致。
  - 对照：`escape-proof.sh --target native src 4cb59b1 'dispatch isolation unchanged*'` 为 `green` 2/2（`controls-pre-fix-native.txt`）。
  - 既有测试改动的红证明：`escape-proof.sh --target native src/runtime 4cb59b1 'Pass 6 static transaction isolation direct dispatch*'` 为 `red [test-failure]`，失败在 `:1435`（`ReadCommitted != Serializable`）（`red-pre-fix-runtime-native.txt`）。
  - 新测试不引用修复引入的公开符号：根包测试只用 `DispatchResult.isolation`、`current_isolation()`、`attempts` 和既有 API。`max_binding_isolation` 只在 `src/core` 的测试中出现，那个测试不作为红证明。
  - 修复后：新测试在 `ci.sh` 的 native 与 js 全套中通过。
  - 立项红测试成员 5 在 `01071de` 上 native 与 js 都是 2/2 通过（`d1-member-5-01071de.txt`；文件临时放入 `src/` 后删除）。
  - 判别力：验收者做了一次变异，去掉「已注册处理器」这个条件，即所有非 `Get` 交互都提高。结果对照测试在 SQLite 与 PostgreSQL 上都失败，`PlainNoHandler:result=Serializable`（`mutation-no-handler-check.txt`）。还原后通过。
- **对抗性审查（读码）**：
  - 隔离级选定点只有一处：`dispatch_with_post_commit_depth`（`controller.mbt:3901-3908`）。它在 `run_with_transaction_retry` 之前，即在 BEGIN 之前。
    - `Controller::dispatch`、`dispatch_internal`、`PostCommitContext::dispatch` 都经过它。
    - `execute_dispatch_attempt_in_tx` 的另一个调用方是 `BusinessTransactionScope::dispatch`，按 D-07 不在范围内。
  - 处理器注册只有一个写者：`register_action`（`controller.mbt:1218`）。它拒绝 `Get` 交互，所以「非 `Get`」与「已注册处理器」两个条件不会互相遮盖。
  - `max_binding_isolation` 由与 Pass 6 相同的判定 `binding_requires_serializable` 得出，遍历的是同一集合 `schema.computation_bindings`（Pass 6 的 `binding_by_id` 也由它构造，`compiler_passes.mbt:1179-1186`）。因此「schema 中任一绑定要求的最高隔离级」与 Pass 6 能要求的上限一致，没有第二种推导。
  - 非 `Get` 交互的执行模式总是 `TransactionalWrite`（`compiler_passes.mbt:1382-1389`），计划隔离级只能是 `ReadCommitted` 或 `Serializable`。所以在不含可串行化绑定的 schema 中，提高不会改变任何值。
  - `isolation_override` 的优先级不变：提高作用在 `resolve_plan_isolation` 的输入上，而 override 分支先返回。新测试的 override 对照断言 `ReadCommitted`。
  - `plan_opt == None` 分支：工作者给出的不可达依据（`r05-raised-population.txt` 末段）成立。未知交互在更早处已被拒绝。
  - 运行时不扫描绑定：只读计划字段与 `action_handlers.contains`。
  - `transaction_retry.mbt` 只改了注释，没有新的升级路径。
- **R-05 退休的依据**：
  - 修复后，干净克隆上全套（SQLite 与 PostgreSQL，native 与 js）通过。既有测试只改了允许变更清单中那一个，其它一行未改。
  - 对断言了旧行为的既有测试，修复后它们必然失败，而全套通过，所以受影响的集合就是这一个。工作者的提高人口打印（`evidence/cycle-10/r05-raised-population.txt`）是补充证据，不是退休的依据。
  - PostgreSQL 并发测试在 CI 中通过，不需要 R-05 的重试分支。
- **逃逸**：台账定为 B1 缺维度（「交互写集的来源」未被枚举，唯一相关的既有断言把缺陷值当作契约）。验收者同意。
  - 逃逸证明：修复前的完整 CI（第 9 圈 `ci-16429ff.txt`）全绿，旧断言修复前通过；改为正确值后修复前红。
  - 补救覆盖三个维度：写集来源 × 可串行化要求的成员 × 执行处理器的入口。
- **供独立评审参考的事实**（不阻塞）：
  - 提高是保守的：在含任一可串行化绑定的 schema 中，所有带处理器的非查询交互都以 `Serializable` 执行，包括只写不被观察的记录的交互（如 `WriteAOnly`）。这是 Task 与 D-07 选定的取舍（「开事务前静态保守定级」）。在 PostgreSQL 上，这会提高这些交互的序列化失败重试率；本任务不证明这一影响（Task「隔离级的验证范围」）。
  - D-08 删除空处理器后，对应交互不再被提高。这与 REQ-07 一致：没有处理器的交互走按交互推导的值。
  - 第 9 圈记下、留待独立评审的事项仍然有效（主 agent 已安排在 M-03 第 2 步之前起一次运行期复评）：
    - 业务事务内的派发取该次派发的 `now_ms`；
    - 按操作读一次时钟的入口；
    - 合并实体的 `NowMs` 与 `Literal` 组合；
    - 迁移事务内回填与重建各读一次；
    - 台账中的内部轮次代号：本圈重新计数，`dedicated-event-entity-erasure.md` 7 处、`now-ms-default-on-insert-paths.md` 1 处（以「圈」字计），新台账 0 处。
- **对上一圈预期的核对**（第 9 圈验收者写下）：
  - (a) 命中。新测试在 `4cb59b1` 上 native 与 js 都是 `red [test-failure]`，落在隔离级断言上；在新 HEAD 上通过。成员 5 在新 HEAD 上两个目标都通过。
  - (b) 命中。干净克隆上 CI 退出 0，快照比对退出 0，`.mbti` 差异只有 `src/core` 计划上的新字段（逐条说明见上）。
  - (c) 命中。本圈首次验收判「接受」，没有阻塞缺陷。
  - 投入：
    - 工作者：执行环境报告墙钟约 22 分钟，工作者自报约 50 分钟，预计 60–90 分钟。
    - 验收：约 25 分钟，预计 30–45 分钟。

## 下一步要达成的结果

M-03 第 2 步。第 10 圈验收者写下本节；第 11 圈运行期复评增补第 6–8 条，修订第 5 条与预期，依据见设计第 2 节「REQ-06 的口径」与账本 N-13、N-14。

依据：
- Task 核心目标 3、REQ-06、REQ-08、REQ-09、REQ-10、REQ-11；
- 设计 D-08，第 2 节「REQ-03 的口径」「REQ-06 的口径」，契约 3 的 B 类，R-06、R-09 的剩余部分。

要成立的结果：

1. **REQ-08 空处理器。**
   - 人口：`README.mbt.md` 与 `src/mesh_reference_archetype_test.mbt` 中全部 `register_action` 注册，由一次性检索列出。
   - 逐个判定函数体是否为空（例如 `README.mbt.md:1042`）。对每个空处理器：
     - 若该交互已有非通配订阅者，删除注册；
     - 否则保留，并在台账写明原因。
   - `handler_closure_violations()` 的既有断言保持成立，所在文件的全部测试通过。
   - 删除的注册与设计允许变更清单第二行一致。
2. **REQ-10 允许变更清单。** `git diff 7a476fd..HEAD` 中被修改、删除或改名的既有测试（`*_test.mbt`、`*_wbtest.mbt`、`*.mbt.md`）的全集与清单逐项一致：测试名、原断言、新断言、REQ。清单外为 0。
3. **REQ-11 门禁。**
   - 全仓 `moon info && moon fmt` 后无未提交差异。
   - `git diff 7a476fd..HEAD -- '*.mbti'` 的每一行都有说明。native 与 js 无分叉。
   - `bash scripts/ci.sh` 退出 0。
   - 快照比对退出 0（R-06 退休）。
   - 新增代码、注释、报错信息、测试名、台账与本任务文档中没有下游业务词汇。
4. **R-09**：各组合（native / js × SQLite / PostgreSQL，`src/core` 另加 wasm-gc）由最终 `ci.sh` 覆盖后退休。
5. **交付**：
   - `git push -u origin axiom-honoured-declarations`；
   - `gh pr create --base main`。PR 描述：
     - 以 `Refs #23`、`Refs #24` 关联 issue；不出现 GitHub 关闭关键字后接 issue 引用的写法（如 `Fixes #23`、`Closes #24`、`Resolves #23`）；
     - 点出 `mechanism: admission-policy` 在本任务的台账中出现两次，说明整改 issue 由负责人决定；
     - 末尾按 Task 加一行；
   - `gh pr view axiom-honoured-declarations --repo fluxionlab/axiom --json baseRefName,state,body` 显示 `main`、`OPEN`，正文满足上述要求；
   - 不合入，不在 issue 上发帖，不开 issue。
6. **合并记录默认值次序的测试**（REQ-06；N-13）。
   - 不变量：经运行时建行入口建出的行，其默认值取自第一个带默认值的声明。记录自身的声明在前，合并记录（`common_properties`）的声明在后，与存储层取 `Literal` 的次序相同。
   - 输入范围：`MergedEntity` 与 `MergedRelation` 的具体输入 × {自身 `NowMs` / 公共同名 `Literal`，自身 `Literal` / 公共同名 `NowMs`} × {SQLite, PostgreSQL}。调用方未提供该键。
   - 判定标准：
     - 前一组合取时钟值，后一组合取 `Literal`；
     - 未自带声明的另一输入取公共声明；
     - 把入口的声明次序反过来的单点变异，至少使实体与关系各一个测试失败，还原后通过（参照 `evidence/cycle-11/review/merged-default-precedence-probe.txt`）。
   - 行为在当前树上已正确，这是验证，不是缺陷修复：不要求 `escape-proof.sh` 红证明，判别力由变异给出；不另写台账条目。
   - 不改 `7a476fd` 上已有的测试文件（REQ-10）。
7. **`DefaultValueSpec::NowMs` 文档注释**（`src/core/property.mbt`）与设计「REQ-06 的口径」第 1、2 条一致：
   - 交互派发内（含业务事务内的派发）取本次派发的 `now_ms`；
   - 接受调用方 `now_ms` 或跨多个事务的操作，取该操作的时间；
   - 其它写入取事务开始时的读数。
8. **台账的术语卫生**（N-14）。
   - 人口：本任务新建的台账 `docs/escaped-defects/2026-12-20-*.md`（`record-id-strategy.md` 除外），以及 `src/**` 与 `README.mbt.md` 自 `7a476fd` 以来的新增行。
   - 判定标准：
     - 去掉证据文件路径后，正文不含任务内部的轮次、步与编号代号：「第 N 圈」「第 N 步」、缺陷卡号（如 `C8-1`）、评审账本项号（`B-`、`N-`、`OOS-`）、探针编号；
     - 设计决定与编号要求（`D-n`、`REQ-n`）只在同一条目写明设计文件路径时保留；
     - 证据文件路径保留；
     - 改写不改变台账的事实与结论，悬空引用改为提交 sha 或自解释的描述。

完成条件：
- 1–8 成立；
- M-03 标 `待审`；
- 有检查点提交；
- 验收记录末尾有「工作者提案」。

下一圈的预期（第 12 圈验收者核对）：
- (a) 在推送后的 `origin/axiom-honoured-declarations` 的干净克隆上：
  - `bash scripts/ci.sh` 退出 0，快照比对退出 0；
  - 第 6 条的新测试通过，且在验收者自做的次序反转变异下失败。
- (b) REQ-08 的人口逐个有处置。`git diff 7a476fd..HEAD` 中被修改的既有测试与允许变更清单逐项一致，清单外为 0。第 8 条人口逐个满足第 8 条的判定标准。
- (c) PR 存在、指向 `main`、状态 `OPEN`，正文含 `Refs #23` 与 `Refs #24`，没有关闭关键字后接 issue 引用的写法。第 12 圈判「已完成」。

预计投入：
- 工作者 45–75 分钟，模型按「模型放置」；
- 验收 35–50 分钟：一次完整 CI、M-03 全部契约、第 6 条的变异，以及全任务最终核验（三份契约的 B 类与 REQ-10、REQ-11）。

## 门禁

- 当前应红：无。
- 完成应绿：
  - `bash scripts/ci.sh` 退出 0；
  - 快照比对退出 0；
  - `moon test --target wasm-gc src/core`（`ci.sh` 第 4 步）。
- 不得退化：
  - wasm-gc 82/82、native 803/803、js 802/802 中的既有测试全部通过，允许变更清单中的除外；
  - 允许变更清单之外，既有测试一行不改；
  - M-01、M-02、M-03 第 1 步的全部测试；
  - B2 检索的全部命中仍在 `src/runtime/row_insert.mbt` 的入口函数内；
  - 非测试代码中 `raise RequireSerializableRetry` 为 0。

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
