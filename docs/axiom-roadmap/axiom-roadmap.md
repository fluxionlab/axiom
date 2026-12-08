# 任务

status: 进行中

会话后端：Antigravity
会话启动：`prompt/skill/new-antigravity-session.md`
会话启动参数：`-w /Users/camus/Work/fluxionlab/axiom --model gemini-4-neon-high`
主仓库根：`/Users/camus/Work/fluxionlab/axiom`（检出主分支 `main`，远端 `origin`）
hub：`/Users/camus/Work/fluxionlab`（隔离 worktree 建在 `<hub>/<任务名>`）
并发上限：3（同时处于`修复中`的行数上限）
模型放置（编排项）：主 agent 使用 Gemini 4 Neon (High)；独立评审 使用 Gemini 4 Neon (High)（经 Antigravity 原生 invoke_subagent TypeName="self" Model="inherit" 派发）；工作者 使用 Gemini 4 Neon (High)（同上）；验收者 使用 Gemini 4 Neon (High)（同上）

你的任务是：作为**队列调度者**检查一次本文「队列」表，严格按下方「分支」完成状态更新与新 session 派发；处理完立即结束，不向用户提问，不等待下游任务完成。

职责红线：你只做按第 0 步拉取与同步本文改动、按「建立 worktree」与「收尾 worktree」执行 git 命令、按模板启动新 session。**严禁**自己调用任务生成 skill、自己当主 agent、自己建立并行监督或执行汇合、自己执行 Task 1、自己修复业务代码、修改来源文档或改写队列项的范围与正文。

## 分支

0. 在主仓库根执行 `git pull --ff-only`，然后读本文开头 `status` 与「队列」表。本文的每次改动在标记后立即同步。下文的「同步」指：在主仓库根提交本文的改动并 `git push origin main`；推送被拒绝时 `git pull --ff-only`，从第 0 步重新执行一次。

1. 如果本文开头 `status` 为 `已解除` 或 `已完成`：直接结束，不启动新 session。

2. 对每一个 `修复中` 的任务，按该行 `类型` 检查进度：`编排` 项与 `循环` 项读 `<执行目录>/docs/${任务名}/${任务名}.md`（按 2.1–2.3）；`并列` 项读主仓库根下的 `prompt/${任务名}.md`（按 2.4–2.6）。`执行目录` 由该行 `隔离` 列决定：`main` 为主仓库根，`worktree` 为 `/Users/camus/Work/fluxionlab/${任务名}`。

   2.1. 如果 status 为 `已完成`：`隔离`=`worktree` 时先按「收尾 worktree」执行；收尾成立后（或 `隔离`=`main`）将该行状态改为 `已修复`，同步。收尾不成立时该行保持 `修复中`，在结束前报告。

   2.2. 如果 status 为 `停止尝试`、`不可实现` 或 `协议失败`：将该行状态改为 `已终止`，同步。worktree 与分支保留给用户，本文不处理。

   2.3. 如果没有该文件，或 status 为 `立项中` 或 `实现中`：该行不动。

   2.4. 如果 status 为 `已完成`：将该行状态改为 `已修复`，同步。

   2.5. 如果 status 为 `部分完成` 或 `已解除`：将该行状态改为 `已终止`，同步。汇合残留的 worktree 与分支保留给用户，本文不处理。

   2.6. 如果没有该文件，或 status 为 `进行中` 或 `汇合中`：该行不动。

3. 当 `修复中` 的行数少于 `并发上限` 时，循环派发可运行的任务，直到 `修复中` 行数达到 `并发上限` 或没有可派发的行：

   3.1. **选行**：按优先级（`P0` → `P1` → `P2`，优先级相同取表中更靠前的一行）选取第一行满足以下全部条件的任务：
        - `状态` 为 `未修复`；
        - `依赖` 为 `无`，或所列每个 `id` 的状态都为 `已修复`（`依赖` 中含 `已终止` 任务的行不可派发，留到第 5 步报告）；
        - 若该行 `隔离`=`main`，当前没有其它 `隔离`=`main` 的 `修复中` 行。

   3.2. **占槽与建环境**：先把该行状态改为 `修复中` 并同步；若该行 `隔离`=`worktree`，按「建立 worktree」执行。

   3.3. **渲染与启动**：按该行 `类型` 选用对应派发模板（`编排` / `循环` / `并列`），把模板中的 `${任务名}` 换成该行任务名、`${范围}` 换成该行范围原文、`${执行目录}` 换成该行执行目录；仅 `隔离`=`worktree` 的 `编排` 项保留「编排派发模板」第 6 条，其它情况删去第 6 条。用「会话启动」中的方法启动新 session，启动参数取「会话启动参数」并把其中的 `-w` 目录改为 `${执行目录}`，prompt 为填好的模板。

4. 如果完成第 2、3 步后，表中已经没有 `未修复` 也没有 `修复中` 的行：将本文开头 `status` 改为 `已完成`，同步。

5. 结束前报告：本轮改动的行、启动的 session、因依赖未满足（含依赖 `已终止`）或收尾不成立而未处理的行。本轮没有任何改动时只报告一句。

## 建立 worktree

在主仓库根执行；`git status --porcelain` 非空时先 `git add -A && git commit -m "queue: 派发前提交" && git push origin main`。

```bash
git worktree add -b ${任务名} /Users/camus/Work/fluxionlab/${任务名} main
(cd /Users/camus/Work/fluxionlab/${任务名} && bash scripts/ensure-deps.sh)
```

## 收尾 worktree

在主仓库根执行。成立条件：`git fetch origin && git merge-base --is-ancestor ${任务名} origin/main` 退出 0（任务的分支已合入 `main`）。成立时（远端分支已不存在时跳过最后一条）：

```bash
git worktree remove /Users/camus/Work/fluxionlab/${任务名}
git branch -d ${任务名}
git push origin --delete ${任务名}
```

不成立时不执行任何删除，该行保持 `修复中`。

## 编排派发模板

```
生成主从编排任务并执行：
使用全局 skill orchestrated-task 生成任务文件，然后在本 session 里作为主 agent 执行它。需求：${范围}，以其中描述的事项为任务需求。

注意：
1. 一定使用 ${任务名} 作为任务 slug（任务文件 docs/${任务名}/${任务名}-task.md）。范围中的「本文」指队列文档 `/Users/camus/Work/fluxionlab/axiom/docs/axiom-roadmap/axiom-roadmap.md`。
2. 模型放置：主 agent 使用 Gemini 4 Neon (High)；独立评审 使用 Gemini 4 Neon (High)（经 Antigravity 原生 invoke_subagent TypeName="self" Model="inherit" 派发）；工作者 使用 Gemini 4 Neon (High)（同上）；验收者 使用 Gemini 4 Neon (High)（同上）。
3. 本任务属于队列 `/Users/camus/Work/fluxionlab/axiom/docs/axiom-roadmap/axiom-roadmap.md`。生成任务文件时，在「任务」一节的「任务特定说明」里写入下面这段接力条款（原文），并在 retro.md 的运行标题之后重复一次：「本任务属于队列 `/Users/camus/Work/fluxionlab/axiom/docs/axiom-roadmap/axiom-roadmap.md`。主 agent 在任何终止出口（状态头 status 为 已完成、停止尝试、不可实现 或 协议失败）向用户报告之后，使用 `prompt/skill/new-antigravity-session.md` 中的方法启动一个新的 chat，prompt 为 `Please execute /Users/camus/Work/fluxionlab/axiom/docs/axiom-roadmap/axiom-roadmap.md`，启动参数 `-w /Users/camus/Work/fluxionlab/axiom --model gemini-4-neon-high`，只要启动就可以结束，不要自己执行队列文档。主会话中断后恢复的主 agent 到终态时同样执行本条。」
4. 生成后不要停下等待用户：立即按任务文件「主 agent」段的「首次进入」开始立项，并全程作为主 agent 运行到终态，终态后按第 3 条接力。若 docs/${任务名}/${任务名}-task.md 已经存在（上一个主会话中断），不要重新生成，按「主会话中断后的恢复」继续。
5. 生成阶段无法完成（准入分类或价值判断写不出、前置资源不满足等需要用户决定的情况）时不要向用户提问：把原因写进 docs/${任务名}/retro.md（目录不存在则创建；不要写任务文件和方案文档），到主仓库根的队列文档 `/Users/camus/Work/fluxionlab/axiom/docs/axiom-roadmap/axiom-roadmap.md`「队列」表中把任务名为 ${任务名} 的一行状态改为`已终止`并按队列文档第 0 步同步改动，然后用第 3 条的方法启动 `Please execute /Users/camus/Work/fluxionlab/axiom/docs/axiom-roadmap/axiom-roadmap.md`，启动即结束。重新派发时沿用同一 slug 与目录（只留下 retro.md、没有任务文件的目录不算已有任务），不改用 -v2 等新 slug。
6. 本任务在隔离 worktree `${执行目录}`（分支 `${任务名}`，从 `main` 切出）上执行，不直接改动 `main`：检查点提交推送到 `origin ${任务名}`。生成任务文件时把本条写进「任务特定说明」，并把「合入 main」作为最后一个里程碑的完成条件：工作者把最新 `origin/main` 合并进分支（`git merge origin/main`，不用 rebase；冲突按仓库规则解决，共享的台账与清单取并集），`bash scripts/ci.sh` 通过后 `gh pr create --fill`，然后 `gh pr merge --merge`；验收者在 `origin/main` 的干净克隆上核验该里程碑。终态之后、接力之前，主 agent 把终态的记录提交合入 `main`：`git fetch origin && git merge --no-edit origin/main`，然后 `git push origin HEAD:main`（此时分支领先 `main` 的只有 `docs/${任务名}/` 的记录提交，不重跑合入前检查）。本 worktree 下的 `node_modules` 为 `scripts/ensure-deps.sh` 建立的本地符号链接目录（被 git 忽略），真实 PostgreSQL 测试统一连接机器级隔离容器 `127.0.0.1:55439` 并严格使用 `axiom_test_<wt_hash>_<seq>` 独立库前缀，严禁触碰宿主机 `5432` 或非自身创建的测试库。队列文档本身只在主仓库根改动，不在本 worktree 改动。
```

## 循环派发模板

```
生成循环任务：
${范围}，深度求证其中指出的所有问题，如果问题存在就进行修复。

注意：
1. 一定使用 ${任务名} 作为任务名.
2. 启动新 session 的部分使用 Antigravity 的版本.
3. 如果正常生成任务，完成后应该直接启动新 session 执行 Task 1.
4. 本循环任务属于队列 `/Users/camus/Work/fluxionlab/axiom/docs/axiom-roadmap/axiom-roadmap.md`。生成任务文件时必须把该路径写入任务文件头部 `queue:` 字段，并把所有终止出口写成启动 `Please execute /Users/camus/Work/fluxionlab/axiom/docs/axiom-roadmap/axiom-roadmap.md`（不要写成「终止，不启动新的 chat」）。
```

## 并列派发模板

```
建立并行监督（队列内嵌模式）：
使用全局 skill parallel-supervisor 的队列内嵌模式建立并行监督。${范围}，按该正文小节中的子项表建立，不要重新拆分、不要合并子项，也不要重新判定改动面。

注意：
1. 一定使用 ${任务名} 作为监督名，并列文档为 prompt/${任务名}.md。范围中的「本文」指队列文档 `/Users/camus/Work/fluxionlab/axiom/docs/axiom-roadmap/axiom-roadmap.md`。
2. 本批次属于队列 `/Users/camus/Work/fluxionlab/axiom/docs/axiom-roadmap/axiom-roadmap.md`：建立时必须把 `queue: /Users/camus/Work/fluxionlab/axiom/docs/axiom-roadmap/axiom-roadmap.md` 写入并列文档头部，汇合终止句写成启动 `Please execute /Users/camus/Work/fluxionlab/axiom/docs/axiom-roadmap/axiom-roadmap.md`；队列接力使用 Antigravity 的版本，启动参数 `-w /Users/camus/Work/fluxionlab/axiom --model gemini-4-neon-high`。
3. 全部扇出即完成，不要等待，不要自己执行 Task 1，也不要自己执行「分支」或「汇合」一节。
```

## 队列

| id | 优先级 | 状态 | 类型 | 任务名 | 依赖 | 隔离 | 范围 |
|---|---|---|---|---|---|---|---|
| Q-01 | P0 | 已修复 | 编排 | axiom-vertical-spine | 无 | main | 阅读本文 Q-01 正文 |
| Q-02 | P0 | 已修复 | 编排 | axiom-pg-and-transactions | Q-01 | main | 阅读本文 Q-02 正文 |
| Q-03 | P0 | 已修复 | 编排 | axiom-erstorage-views-and-fuzz | Q-02 | main | 阅读本文 Q-03 正文 |
| Q-04 | P1 | 修复中 | 编排 | axiom-computations-full | Q-03 | worktree | 阅读本文 Q-04 正文 |
| Q-05 | P1 | 修复中 | 编排 | axiom-activity-workflows | Q-03 | worktree | 阅读本文 Q-05 正文 |
| Q-06 | P1 | 修复中 | 编排 | axiom-async-computations | Q-03 | worktree | 阅读本文 Q-06 正文 |
| Q-07 | P1 | 未修复 | 编排 | axiom-schema-migration | Q-04, Q-06 | worktree | 阅读本文 Q-07 正文 |
| Q-08 | P2 | 未修复 | 编排 | axiom-facade-and-parity | Q-05, Q-07 | main | 阅读本文 Q-08 正文 |

### 各项共同约定

以下硬约束与无人值守价值判断适用于 `Q-01` 至 `Q-08` 全部队列项（生成任务文件时必须结合 `docs/agent-project-profile.md` 落地为具体的可执行判定器与价值判断）：

1. **工具链与统一门禁**：
   - Shell 环境前置：`export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"`。
   - 权威外部判定门禁：`bash scripts/ci.sh`（涵盖 `ensure-deps.sh`、`moon fmt --check ./src`、`moon info ./src` + `.mbti` 零漂移、`moon check --deny-warn` 双后端 `native`/`js` + 纯无 FFI 包 `wasm-gc`、以及 `moon test` 全量原生与 JS 测试）。
2. **外部目录与本机数据库安全红线**：
   - `/Users/camus/Work/interqat/interaqt`（`interaqt` v4.13.0 权威语义参考）及兄弟仓库 `/Users/camus/Work/fluxionlab/*` 严格只读，严禁修改。
   - 本机 `127.0.0.1:5432` 与任何 `iris-wt-*` 容器严格禁止触碰；PostgreSQL 测试仅允许连接 `scripts/ensure-pg.sh` 管理的专用容器 `axiom-pg-test`（`127.0.0.1:55439`，`user=axiom`，`password=axiom`，默认库 `axiom_default`），且每个测试实例必须动态创建带 `axiom_test_<wt_hash>_<seq>` 前缀的独立数据库（或独立 schema）并在结束时只销毁自己创建的同名资源，保证 3 个并行 `worktree` 零交叉干扰。
3. **架构不变式与内存纪律**：
   - 严禁复刻 TypeScript `Klass.instances` 全局可变静态注册表；所有领域声明均为不可变 MoonBit 值并显式传入 `Schema` / `Controller`。
   - 严禁在 MoonBit 数据结构中构造跨 `struct` / `enum` / `Ref` / 闭包的双向引用环（`--target native` 为 Perceus 引用计数，无循环回收器）；所有图与双向拓扑一律采用名称索引或 Arena 数组下标（`NodeId(Int)`）。
   - `axiom` 在 v1 中完全独立于 `fluxionlab/delta` 与 `fluxionlab/facet`，不引入任何外部本地 MoonBit 模块依赖；完全丢弃 MySQL 方言。
4. **无人值守价值判断基线（供 `orchestrated-task` B 类判定器优先任务直接采用）**：
   - **准入分类**：所有队列项均为需要先行固化可执行判定器（契约测试、双后端/双方言差分对账或确定性生成式模糊预言机）再收敛实现的 **B 类（判定器优先）** 软件工程任务。
   - **残余容忍**：核心语义不变量（事务原子回滚、三值 `NULL` 过滤、`UniqueConstraint` 与 `Entity.identity` 区分、`plan_incremental` 与全量重算收敛等价、`freshnessKey` 陈旧覆盖防护、迁移 `approved_diff` 与断点续跑一致性）残余缺陷容忍度为 **0**；`moon check --deny-warn` 编译警告容忍度为 **0**。
   - **抽样策略**：涉及生成式或差分模糊测试的队列项，常驻 CI 套件采用确定性 `mulberry32` 伪随机发生器，默认运行 `40` 个固定种子（`seed = 1..40`），每个种子执行 `30..60` 步随机合法操作并在每步（或关键检查点）与独立内存参考预言机或另一数据库方言做全表逐字段对账；开发与验收阶段额外以扩展种子池（`>= 150` 个种子）验证零失败。所有预言机必须在立项/测试先行阶段做**坏真值敏感性自检**（故意注入典型错误逻辑时预言机必须立即变红）。
   - **付费与外部资源上限**：**0 付费外部调用**（全部测试均在本机内存/临时文件 SQLite 与本机 Docker `axiom-pg-test` 上离线完成，不调用任何公网付费 API）。
   - **范围判定**：本队列项改动面内触发的缺陷一律在本任务根因修复；若发现前序已合入子包存在阻碍本任务闭环的契约缺陷，在非并行冲突前提下允许最小化补齐并补回归测试，若与同时在途的并行 `worktree` 独占目录冲突则在 `retro.md` 记录明确接口需求。
   - **降级分支**：不接受阉割核心语义或用“静默全量重刷替代声明的增量分支”“跳过真实 PostgreSQL 只跑 SQLite”作为降级交付；若某个极端 SQL 方言边缘语法在 SQLite 与 PostgreSQL 存在固有限制差异，必须通过 `DriverCapability` 显式建模并抛出具名类型化错误（如 `TransactionCapabilityError`），绝不静默降级或丢失数据。

### Q-01 正文

- **目标**：打通 `fluxionlab/axiom` 的**最小端到端核心竖切主干（Vertical Spine）**，在 `--target native` 与 `--target js` 双后端上跑通「纯声明式不可变领域建模 → SQLite 异步驱动 → `ERStorage` 基础关系建表与读写事件 → `Interaction` 准入与 `Controller.dispatch` 单事务原子执行 → 数据驱动计算（`Count`）与事件驱动计算（`StateMachine`）端到端自动收敛与异常原子回滚」完整闭环，同时确立下游全部子包的稳定公共接口契约。
- **边界**：
  - 建立并打通以下子包骨架与核心实现（遵循 `docs/agent-project-profile.md` 第 4 节单向依赖 DAG）：
    1. `src/core/`（纯无 FFI，同时通过 `native`、`js`、`wasm-gc` 检查与测试）：定义不可变 `Entity`（预留 `identity`、`retention`、`UniqueConstraint`、`FilteredEntity`、`MergedEntity` 声明字段）、`Property`（标量、JSON、默认值、计算挂载及自定义 `PropertyType` 描述符）、`Relation`（`1:1`、`1:n`、`n:1`、`n:n`、自对称、从属级联、`FilteredRelation`、`MergedRelation` 声明字段）、`RealDictionary`、`EventSource`、`BoolExp`、`Interaction`（`Action`、`Payload`、`PayloadItem`、`Condition`、`Conditions`、`Data`、`AdmissionSnapshot`）、`RecordMutationSideEffect`、完整内置与自定义 `ComputationSpec` 代数数据类型（提前为 `Q-04` 全部同步算子与 `Q-06` 异步计算预留完整不可变声明结构，使后续并行 `worktree` 无需争抢修改 `src/core/`）以及 `Schema` 容器与基础声明校验。
    2. `src/driver/`：定义统一的异步 `DatabaseDriver` 与事务连接 `TransactionConn` Trait（基于 MoonBit 1.0 原生 `async fn`）、参数化 SQL 值类型、方言枚举与结构化 `DriverError`；率先完整实现 **SQLite 双后端驱动**（`native` 通过 `"native-stub"` 链接系统 `-lsqlite3`，`js` 通过 Node 26 内置 `require("node:sqlite").DatabaseSync`），支持事务 `BEGIN` / `COMMIT` / `ROLLBACK` 与 `SAVEPOINT`。
    3. `src/storage/`：实现最小可用的 `ERStorage` 核心链路——基础 `EntityToTableMap`（单实体表、基础 `n:1` 内联外键与 `n:n` 连接表）、SQLite `DBSetup` 建表、核心 `MatchExp`（字段比较、`AND`/`OR`/`NOT`、一级关联过滤）、树状 `AttributeQuery`（含 `["*"]` 与关联对象水合）、`create` / `find` / `find_one` / `update` / `delete` 读写执行器以及准确的 `RecordMutationEvent` 变更事件产出。
    4. `src/runtime/` 与 `src/computations/`：定义可扩展的 `ComputationHandle` 注册协议（包含 `DataBasedComputation` 的 `plan_incremental` 返回 `Incremental` / `FullRecompute` / `Skip` / `Async` 契约、`EventBasedComputation` 契约，以及供后续异步任务与迁移子系统挂载的生命周期扩展钩子接口）、基于无环 ID 图的 `ComputationSourceMap` 与拓扑 `Scheduler`、可注入 `Clock` 接口，以及 `Controller`（`setup` 与 `dispatch` 单事务边界：准入校验 → 动作与事件落库 → 拓扑计算重算 → 任一环节抛错整笔数据库事务原子回滚）；在 `src/computations/` 中率先实现 1 个代表性数据驱动算子 `Count`（含增删增量更新路径）与 1 个代表性事件驱动算子 `StateMachine`（属性级状态转移）。
  - **不包含**（留待后续队列项）：PostgreSQL 驱动与多连接并发重试（`Q-02`）、`post_commit` 补偿与幂等协议（`Q-02`）、完整关系合并矩阵及 `FilteredEntity`/`MergedEntity`（`Q-03`）、其余同步算子（`Q-04`）、`Activity`（`Q-05`）、异步计算任务引擎（`Q-06`）、在线 Schema 迁移（`Q-07`）。
- **验收约束**：
  - 对照 `/Users/camus/Work/interqat/interaqt/AGENTS.md` 核验单向数据流契约：用户事实数据仅能由初始化或 `Interaction` 动作修改，挂载了 `Computation` 的属性/记录由调度器自动维护且拒绝外部事实直写篡改。
  - 编写端到端多步业务闭环测试（如用户发帖/审单交互同时触发状态机流转与关联计数自动增减，以及准入拒绝或动作中途报错时事实表、事件表、派生计数全部回滚至派发前快照），在 `--target native` 与 `--target js` 下全绿通过，`src/core` 同时在 `--target wasm-gc` 下通过，且 `bash scripts/ci.sh` 退出码为 `0`。
- **价值判断**：遵循本文「各项共同约定」第 1–4 条（B 类判定器优先，端到端事务原子性与双后端一致性零残余容忍）。

### Q-02 正文

- **目标**：攻克最高跨层并发与方言风险——实现**真实 PostgreSQL 双后端驱动（`native` `libpq` + `js` `pg`）**，并在双数据库上完整落地 `Controller` 的**可重试事务边界、业务子事务 SAVEPOINT、提交后副作用阶段隔离与重跑补偿、派发幂等、`Entity.identity` 并发自然键幂等观测 vs `UniqueConstraint` 完整性回滚、`Entity.retention` 淘汰与 `storage.atomic` 原子 CAS 原语**。
- **边界**：
  - 参考 `/Users/camus/Work/interqat/interaqt/src/runtime/Controller.ts`、`transaction.ts`、`frameworkTransaction.ts`、`src/storage/erstorage/ManagedConstraints.ts` 及 `tests/runtime/transactionAcceptance.spec.ts`、`transactionRetry.spec.ts`、`postgresqlBusinessTransaction.spec.ts`、`postgresqlApplicationIdentity.spec.ts`、`postgresqlEntityRetention.spec.ts`。
  - 在 `src/driver/` 中实现真实 PostgreSQL 驱动：
    - `--target native`：通过 C stub 绑定 Homebrew `libpq`（`PQconnectdb`、参数化 `PQexecParams`、`PQresultErrorField(..., PG_DIAG_SQLSTATE)`、连接池/多独立连接管理，确保每个事务绑定独立连接直至 `COMMIT`/`ROLLBACK`）。
    - `--target js`：通过 `require("pg")` 与 `@js_async.Promise::wait` 实现同语义的多连接事务池与 SQLSTATE 提取。
    - 精确分类 SQLSTATE：`40001`（`serialization_failure`）、`40P01`（`deadlock_detected`）、`55P03`（`lock_not_available`）、`23505`（`unique_violation`），以及方言事务隔离级别能力检查（不支持所需隔离级别时抛出 `TransactionCapabilityError`）。
  - 在 `src/storage/` 中实现：
    - PostgreSQL `SchemaDialect` 与 `ManagedConstraints`（唯一索引、非空约束）。
    - **`UniqueConstraint` 与 `Entity.identity` 严格二分**：`UniqueConstraint` 冲突抛出结构化唯一约束错误并回滚；`Entity.identity` 编译为显式指定目标唯一列集的 `INSERT ... ON CONFLICT (<identity_cols>) DO NOTHING` + 同事务回查已存在记录（并发双连接同时 observe 同一自然键时零报错收敛到同一记录，且同步计算不产生重复计数）。
    - `Entity.retention` 保留期与自动清理语义，以及 `storage.atomic`（`compare_and_set` 与原子数值加减，供 `ScopedSequence` 与 `Activity` 乐观锁直接使用）。
  - 在 `src/runtime/` 中实现完整事务与副作用协议：
    - `Controller.dispatch` 可配置隔离级别（`ReadCommitted` / `Serializable`）与冲突自动重试（重试时完整回滚前次数据库写入与内存暂存事件，绝不泄露半截副作用）、`AdmissionSnapshot` 行锁/快照读取策略、以及幂等键（idempotency key）重复派发短路与冲突检测（`IdempotencyError`）。
    - `run_in_business_transaction`（基于 `SAVEPOINT` / `RELEASE SAVEPOINT` / `ROLLBACK TO SAVEPOINT` 的多步业务组合事务）、嵌套 `dispatch` 拦截（`NestedDispatchError`）与跨事务句柄越界拦截（`BusinessTransactionBoundaryError`）。
    - 阶段严格分离：事务内 `after_dispatch`（失败随主事务一起回滚） vs 提交后 `post_commit` 与 `RecordMutationSideEffect`（仅在主事务成功 `COMMIT` 后执行；失败时主事务绝不回滚，结构化记录失败结果并支持 `rerun_post_commit` / `rerun_create_mutation_side_effects` 显式幂等补偿，校验 `PostCommitRerunError`）。
- **验收约束**：
  - 必须在专用隔离容器 `axiom-pg-test`（`127.0.0.1:55439`，使用 `axiom_test_<wt_hash>_<seq>` 独立测试库并在测试后清理）上运行真实多连接并发测试：覆盖 `SERIALIZABLE` 写偏序冲突自动重试收敛、`Entity.identity` 双连接并发插入无错收敛、`SAVEPOINT` 局部回滚与外层提交、`post_commit` 抛错后已提交数据保留及 `rerun_post_commit` 成功补偿。
  - 所有测试在 `--target native` 与 `--target js` 下同时跑通 SQLite 与真实 PostgreSQL，`bash scripts/ci.sh` 全绿。
- **价值判断**：遵循本文「各项共同约定」第 1–4 条（B 类判定器优先，并发事务隔离、SQLSTATE 重试与副作用边界零残余容忍）。

### Q-03 正文

- **目标**：补齐 `ERStorage` 的全部复杂关系拓扑、三值 `NULL` 与嵌套查询编译、自定义 `PropertyType`、`FilteredEntity` / `FilteredRelation` 无状态成员差分级联、`MergedEntity` / `MergedRelation` 合并视图读写路径，并建立三大存储层生成式/差分模糊测试防线（`matchSemanticsFuzz`、`writePathStructuralFuzz`、`driverDifferentialFuzz`）。
- **边界**：
  - 参考 `/Users/camus/Work/interqat/interaqt/src/storage/IMPLEMENTATION_DETAILS.md`、`src/storage/erstorage/` 全套模块、`src/storage/definePropertyType.ts`、`propertyTypeStorage.ts` 及 `tests/storage/`（尤其 `filteredEntity*.spec.ts`、`filteredRelation.spec.ts`、`cascadeFiltered*.spec.ts`、`mergedEntity*.spec.ts`、`mergedRelation.spec.ts`、`mergedWritePathRegressions.spec.ts`、`matchSemanticsFuzz.spec.ts`、`writePathStructuralFuzz.spec.ts`、`driverDifferentialFuzz.spec.ts`）。
  - 在 `src/storage/`（及必要的 `src/runtime/` 视图事件衔接）中完成：
    1. **完整关系表合并矩阵与级联语义**：覆盖 `1:1`（含带从属 reliance 与普通对等）、`1:n`、`n:1`、`n:n`、自引用与自对称关系（symmetric relation 双向等价查询与防重）、关系附加属性读写、多跳从属级联删除（reliance cascade）以及写入口未知字段快速失败校验（fail-fast）。
    2. **完整 `MatchExp`、`AttributeQuery`、`Modifier` 与自定义 `PropertyType`**：完整 SQL 三值 `NULL` 逻辑（`=` / `!=` / `IS NULL` / `IS NOT NULL` / `IN` / `NOT IN` / `LIKE` / `NOT` / `AND` / `OR` 在含 `NULL` 列与空关联上的语义）、多跳嵌套关联 `exist` / 非存在过滤、`Modifier`（`limit` / `offset` / 多列 `orderBy` 下推与分页关联水合正确性）以及自定义 `PropertyType` 编解码落库。
    3. **`FilteredEntity` 与 `FilteredRelation`**：基于写入前后无状态谓词求值的虚拟成员进出判定（`enter` → `create` 事件、`stay` → `update` 事件、`leave` → `delete` 事件），支持跨实体关联谓词过滤与多级嵌套 `FilteredEntity` 级联触发下游 `Computation`。
    4. **`MergedEntity` 与 `MergedRelation`**：多输入源实体的统一合并视图查询、属性冲突校验及写入路由回归覆盖。
    5. **三大存储生成式与差分模糊测试套件**：
       - `match_semantics_fuzz`：随机生成含 `NULL`、嵌套关联与布尔组合的 `MatchExp`，对账 SQL 执行结果与独立实现的内存三值逻辑参考预言机；
       - `write_path_structural_fuzz`：在多种关系基数、表合并策略与级联配置上随机执行嵌套创建/关联改绑/更新/删除序列，对账每次操作后的正反向关联图一致性与发出的 `RecordMutationEvent` 流；
       - `driver_differential_fuzz`：同一随机 Schema 与读写查询序列在 SQLite 与真实 PostgreSQL（`127.0.0.1:55439`）上双路回放，逐记录逐字段对账完全一致。
- **验收约束**：
  - 上述三个模糊测试套件均须通过坏真值注入敏感性验证，默认 `40` 种子常驻 `bash scripts/ci.sh` 且在 `--target native` 与 `--target js` 下全绿，扩展 `>= 150` 种子验收零失败。
  - 在结束 `Q-03` 前，确认 `src/core/` 与 `src/runtime/` 为下游 `Q-04`、`Q-05`、`Q-06` 暴露的公共扩展接口已完备冻结并提交到 `main`。
- **价值判断**：遵循本文「各项共同约定」第 1–4 条（B 类判定器优先，三值逻辑、视图成员差分与 SQLite/PostgreSQL 双路差分零残余容忍）。

### Q-04 正文

- **目标**：在 `src/computations/` 中完整实现 `axiom` 的全部内置同步数据驱动与事件驱动计算算子、严格落地 `DataBasedComputation` 的 `plan_incremental` 增量/全量/跳过协议，并建成同步数据计算与事件计算两大生成式模糊测试套件（`computation_generative_fuzz` 与 `event_computation_generative_fuzz`）。
- **边界**：
  - **并行 `worktree` 独占写目录约束**：本任务与 `Q-05`、`Q-06` 并行执行，**仅允许新增和修改 `src/computations/**`（及 `docs/axiom-computations-full/**`）**，严禁修改 `src/core/`、`src/driver/`、`src/storage/`、`src/runtime/`、根包 `src/` 或其它子包文件，确保合入 `main` 时零文件与 `.mbti` 冲突。
  - 参考 `/Users/camus/Work/interqat/interaqt/src/runtime/computations/`（`README.md` 及全部算子实现）、`src/runtime/scopedSequence*.ts` 及 `tests/runtime/computationGenerativeFuzz.spec.ts`、`eventComputationGenerativeFuzz.spec.ts`。
  - 完整实现并覆盖全部挂载作用域（`global`、`entity`、`relation`、`property`）的内置同步算子：
    1. **聚合与布尔数据计算（严格实现 `plan_incremental`）**：`Count`（完善 FilteredEntity / FilteredRelation / 级联依赖增量路径）、`Summation`、`WeightedSummation`（权重或被乘项更新时的精确差值/重算判定）、`Average`（维护分子分母状态与空集 `NULL`/默认值边界）、`Every`（含 `not_empty` 语义以及从 `false` 变回可能全 `true` 时显式返回 `FullRecompute` 退化重算）、`Any`（对称的短路增量与 `FullRecompute` 退化）。
    2. **转换与派生实体/关系计算**：`Transform` 数据轨道与事件轨道（派生 `Entity` / `Relation` / `Property` 的创建、增量对齐与清理）。
    3. **完整状态机与序列算子**：`StateMachine` 全作用域（`property` / `entity` / `relation` / `global`）、多 `StateNode`（含 `compute_value` 动态值计算）与 `StateTransfer`（事件匹配过滤与 `compute_target` 动态目标定位）；`ScopedSequence`（基于 `storage.atomic` 的分作用域单调不跳变/防并发撞号序号分配）。
    4. **时间、字典与自定义算子**：`RealTime`（结合 `Controller` 可注入虚拟/系统 `Clock` 实现 `next_recompute_time` 推进与阈值跨越触发）、`RealDictionary` 全局字典派生计算、`Custom` 用户自定义依赖声明（`dataDeps`）与增量/全量回调适配。
    5. **两大生成式模糊测试套件**：
       - `computation_generative_fuzz`：随机组合多级依赖拓扑（聚合套聚合、Filtered 视图套聚合、Transform 派生实体再聚合）与随机增删改事件流，每步将增量调度结果与「全新库从零全量重算（Full Recompute Oracle）」逐字段对账；
       - `event_computation_generative_fuzz`：随机生成多节点状态转移图、`ScopedSequence` 作用域与事件序列，对账 `StateMachine` / `ScopedSequence` / 事件 `Transform` 与独立事件折叠预言机在 SQLite 与真实 PostgreSQL 上的一致性。
- **验收约束**：
  - 严禁在算子的增量分支内部偷偷调用全量查询冒充 `Incremental`：测试必须显式断言各算子在可增量场景走 `Incremental` 分支、在不可逆边界（如 `Every` 最后一个 `false` 成员被删或修改）显式返回 `FullRecompute` 并与全量真值一致。
  - 在 `--target native` 与 `--target js` 下通过 SQLite 与真实 PostgreSQL（`127.0.0.1:55439`）全部单测与模糊测试；最后里程碑合并最新 `origin/main`，通过 `bash scripts/ci.sh` 后经 PR 合入 `main`，并在 `origin/main` 干净克隆复验通过。
- **价值判断**：遵循本文「各项共同约定」第 1–4 条（B 类判定器优先，增量重算与从零全量重算等价性零残余容忍）。

### Q-05 正文

- **目标**：在 `src/activity/` 中完整实现 `Activity` 多步交互工作流与 `Gateway` 编排子系统（采用 Perceus 友好的 Arena 无环图表示），并建成工作流生成式模糊测试套件（`activity_generative_fuzz`）。
- **边界**：
  - **并行 `worktree` 独占写目录约束**：本任务与 `Q-04`、`Q-06`、`Q-07` 并行期重叠，**仅允许新增和修改 `src/activity/**`（及 `docs/axiom-activity-workflows/**`）**，严禁修改 `src/core/`、`src/driver/`、`src/storage/`、`src/runtime/`、`src/computations/` 或根包 `src/` 文件。
  - 参考 `/Users/camus/Work/interqat/interaqt/src/builtins/interaction/Activity.ts`、`Gateway.ts`、`Event.ts`、`activity/ActivityCall.ts`、`activity/ActivityManager.ts` 及 `tests/runtime/activity.spec.ts`、`review-repro-activity.spec.ts`、`activityGenerativeFuzz.spec.ts`。
  - 在 `src/activity/` 中完整实现：
    1. **无环声明与流程图编译**：提供 `Activity`、`ActivityGroup`（顺序/并行/分支组合组）、`Gateway`（条件分支与汇合网关）、`Transfer`、`ActivityEvent` 的不可变声明构造器；编译为基于 Arena 数组下标 `NodeId(Int)` 的 `ActivityCall` 状态转移图（彻底消除旧版 TS `InteractionNode` / `ActivityGroupNode` / `parentSeq` 的双向指针环）。
    2. **`ActivityManager` 与状态持久化**：自动生成 `_Activity_` 状态实体（含序列化状态树与 `stateVersion` 乐观锁版本号）、活动-交互关联关系，以及命名空间包装 `EventSource`（`<activityName>:<interactionName>`）；非首节点交互缺失 `activityId`、已完成/未激活节点越权调用、角色/用户引用（`userRef`）不匹配均须在事务准入阶段精确拒绝并回滚。
    3. **并发乐观锁防护**：状态推进通过 `storage.atomic.compare_and_set` 校验并递增 `stateVersion`，在真实 PostgreSQL 多连接并发抢占同一活动步骤时，仅一个事务推进成功，竞争失败方返回明确的 `ActivityStateError` 并回滚业务副作用。
    4. **`activity_generative_fuzz` 生成式模糊测试**：随机生成含顺序链、并行组、互斥/条件 `Gateway` 与用户角色约束的合法工作流拓扑，随机驱动合法与非法（乱序、重放、跨实例串号、错误角色）`Controller.dispatch` 调用序列，每步与独立指称状态机预言机对账可用交互集合、活动完成态与业务实体落库结果。
- **验收约束**：
  - 覆盖经典多角色审批/好友申请/订单履约工作流、真实 PostgreSQL 双连接并发抢占同一步骤的 CAS 防丢更新测试，以及 `activity_generative_fuzz`（默认 `40` 种子常驻 CI，扩展 `>= 150` 种子零失败）。
  - 在 `--target native` 与 `--target js` 下全绿；最后里程碑合并最新 `origin/main`，通过 `bash scripts/ci.sh` 后经 PR 合入 `main`，并在 `origin/main` 干净克隆复验通过。
- **价值判断**：遵循本文「各项共同约定」第 1–4 条（B 类判定器优先，工作流状态推进一致性、非法步骤拦截与并发 CAS 安全性零残余容忍）。

### Q-06 正文

- **目标**：实现跨事务异步计算任务队列引擎（Async Computations），完整支持 `Sync` / `Resolved` / `Async` / `Skip` 任意动态交错、全局 `freshnessKey` 最新性判定与按数据上下文物理作废、孤儿任务安全停放、真实 PostgreSQL 并发投递与显式 `cleanup_async_tasks` 防陈旧复活清理，并建成 `async_computation_generative_fuzz`。
- **边界**：
  - **并行 `worktree` 写目录约束**：本任务与 `Q-04`（独占 `src/computations/**`）、`Q-05`（独占 `src/activity/**`）并行执行，**仅允许新增和修改 `src/async_computations/**`（及必要的 `src/runtime/` 异步任务钩子衔接与 `docs/axiom-async-computations/**`）**，严禁触碰 `src/computations/**`、`src/activity/**`、`src/core/**`、`src/storage/**` 或根包 `src/`。
  - 参考 `/Users/camus/Work/interqat/interaqt/src/runtime/Scheduler.ts`、`Controller.ts` 及 `tests/runtime/asyncComputed.spec.ts`、`globalAsyncComputed.spec.ts`、`entityAsyncComputed.spec.ts`、`relationAsyncComputed.spec.ts`、`asyncTaskRetention.spec.ts`、`asyncComputationGenerativeFuzz.spec.ts`。
  - 完整实现：
    1. **全作用域异步计算生命周期**：支持 `global`、`property`、`entity`、`relation` 四类数据上下文的异步计算声明与任务表自动建表；依赖属性未发生真实值变化时不误触发重复异步任务；`global` 自定义异步计算遵循 `setup` 期不盲目跑初始计算契约。
    2. **混合返回类型交错与新鲜度/作废解耦不变式**：
       - 当 `compute` 返回 `Async(args)` 时在当前主事务内持久化 `pending` 任务行（支持默认或用户自定义 `freshnessKey`）；
       - 当后续更新在同一数据上下文产出即时结果（`Sync` 或 `Resolved`）时，必须**按数据上下文身份**（属性级为该宿主记录、全局级为整表，与 `freshnessKey` 分区解耦）物理删除未投递的 `pending` / `success` 任务行，防止旧任务晚到覆写新同步值；
       - `handle_async_return` 在独立可重试框架事务内执行：按**同一 `freshnessKey` 分区全部存活行的最大任务 ID**（含 `applied`、`skipped` 与孤儿行，跨记录全局判定）校验最新性——非最新任务一律标记 `skipped`（`stale-task`）；最新但状态未达 `success` 保持 `pending` 空操作；宿主记录已被删除的任务安全标记 `skipped`（`orphaned-record`），重复投递幂等短路（`already-handled`）。
    3. **任务表保留清理（`cleanup_async_tasks`）**：仅允许显式清理终态行（`applied` / `skipped`），传入活跃协议态（`pending` / `success`）立即报错拒绝；**防陈旧复活保护**——凡 `freshnessKey` 分区内仍存在未投递行时，整个分区的终态行一律跳过不删，防止删掉高 ID 终态行后让更早的 `pending` 任务还魂成为最大 ID。
    4. **`async_computation_generative_fuzz`**：随机驱动 `createHost` / `updateHost`（切换 `sync`、`resolved`、`async`、`skip` 模式及自定义 `freshnessKey`）/ `deleteHost` / 外部 worker 盲写 / 乱序与重复 `handle_async_return` / `cleanup_async_tasks`，每步与独立状态模型预言机逐位对账宿主可见值、存活任务队列与孤儿任务桶。
- **验收约束**：
  - 覆盖 SQLite 与真实 PostgreSQL（含 PostgreSQL 多 daemon 并发投递同一任务或同一分区任务的锁竞争无覆写测试），并通过 `async_computation_generative_fuzz`（坏真值注入敏感性已验证，默认 `40` 种子常驻 CI，扩展 `>= 150` 种子零失败）。
  - 在 `--target native` 与 `--target js` 下全绿；最后里程碑合并最新 `origin/main`，通过 `bash scripts/ci.sh` 后经 PR 合入 `main`，并在 `origin/main` 干净克隆复验通过。
- **价值判断**：遵循本文「各项共同约定」第 1–4 条（B 类判定器优先，异步/同步交错收敛与防陈旧覆写零残余容忍）。

### Q-07 正文

- **目标**：在 `src/migration/` 中完整实现在线 Schema 迁移、声明式兼容验收与破坏性回填/重算引擎（Online Schema Migration & Backfill Engine），支持故障注入断点续跑（kill-resume），并建成 `migration_generative_fuzz` 与 `migration_destructive_fuzz`。
- **边界**：
  - **并行 `worktree` 写目录约束**：本任务依赖 `Q-04` 与 `Q-06` 已合入 `main`，可能与 `Q-05`（独占 `src/activity/**`）并行重叠；**仅允许新增和修改 `src/migration/**`（及必要的 `src/runtime/` `setup` 验收钩子衔接与 `docs/axiom-schema-migration/**`）**，严禁触碰 `src/activity/**` 或根包 `src/`。
  - 参考 `/Users/camus/Work/interqat/interaqt/src/runtime/migration.ts`、`setupAcceptance.ts` 及 `tests/runtime/migration.spec.ts`、`postgresqlMigration.spec.ts`、`migrationConstraintReconciliation.spec.ts`、`migrationDeclaredCompatibility.spec.ts`、`migrationDestructiveScopeApplicability.spec.ts`、`migrationStateMachineStateGraph.spec.ts`、`applicationIdentityMigration.spec.ts`、`propertyTypeExtensionMigration.spec.ts`、`migrationGenerativeFuzz.spec.ts`、`migrationDestructiveFuzz.spec.ts`。
  - 完整实现：
    1. **迁移清单（`_MigrationManifest_`）与确定性 `modelHash`**：对 `Schema` 中的实体、属性（含默认值与自定义 `PropertyType`）、关系（含物理映射布局）、字典、约束、`Entity.identity`、全部同步/异步 `Computation`（含依赖签名、参数结构签名、`StateMachine` 状态图拓扑签名及自定义函数版本标识）与 `ScopedSequence` 生成规范化 JSON 清单与稳定哈希。
    2. **`setup` 兼容验收与声明式只读兼容（`setup_acceptance`）**：支持新库基线写入、同哈希幂等启动、声明式向后只读兼容（超集/兼容演进下的旧实例安全只读访问与 `SchemaSupersetError` 拦截）。
    3. **两阶段 `generate_migration_diff` 与 `approved_diff` 校验**：精确识别新增/删除/变更的实体、属性、关系、约束、计算接管（fact → computation takeover）、空事实表移除、`ScopedSequence` 种子/无种子决策与阻塞项（如不兼容物理布局变更 `PhysicalLayoutChangeError`、不可重建事件计算缺失重建处理器 `UnrebuildableComputationError`、异步迁移阻塞 `AsyncMigrationComputationError`）；拒绝未审批、缺决策或 `toModelHash` 过期的 `migrate` 调用。
    4. **SQLite 与 PostgreSQL 双方言迁移执行与断点续跑（kill-resume）**：分阶段持久化 `_MigrationRunState_`，按序执行结构 DDL 演进与约束对账、新增事实属性默认值回填、`FilteredEntity` / `FilteredRelation` 成员重算、`ScopedSequence` 初始化种子、受影响派生 `Computation` 拓扑重算、级联感知的破坏性删除范围门禁（`assert_destructive_scope_allowed`）及最终清单切换；在任意阶段注入故障中断后，重新调用 `migrate` 能够安全幂等续跑收敛至目标状态。
    5. **两大迁移生成式模糊测试套件**：`migration_generative_fuzz`（随机多步 Schema 演进序列与在线数据重算对账全新建库回放真值）与 `migration_destructive_fuzz`（随机级联删除、计算接管、破坏性范围审批与中途故障注入续跑对账）。
- **验收约束**：
  - 在 SQLite 与真实 PostgreSQL（`127.0.0.1:55439`）上同时通过两阶段审批、约束对账、状态机图变更重算、破坏性范围门禁、故障注入 kill-resume 以及两大迁移模糊测试（默认 `40` 种子常驻 CI，扩展 `>= 100` 种子零失败）。
  - 在 `--target native` 与 `--target js` 下全绿；最后里程碑合并最新 `origin/main`，通过 `bash scripts/ci.sh` 后经 PR 合入 `main`，并在 `origin/main` 干净克隆复验通过。
- **价值判断**：遵循本文「各项共同约定」第 1–4 条（B 类判定器优先，迁移前后数据不变量等价性、未授权破坏性变拦截与断点续跑幂等性零残余容忍）。

### Q-08 正文

- **目标**：收尾构建顶层 `fluxionlab/axiom`（`@axiom`）统一人体工学公共门面（Facade）、补齐声明期非法组合防御矩阵（`declaration_taboo_fuzz`）、完成跨全部子系统的全栈综合业务集成套件与 Perceus 原生内存无环压力验证，并完善可执行文档 `README.mbt.md`。
- **边界**：
  - 在 `main` 上整合 `src/core`、`src/driver`、`src/storage`、`src/runtime`、`src/computations`、`src/activity`、`src/async_computations`、`src/migration`：
    1. **顶层 `@axiom` 门面导出（`src/`）**：梳理并重导出面向外部应用开发者与 AI Agent 最清晰一致的公共类型别名、Schema 构建器、驱动入口、全部同步/异步计算构造器、`Interaction`/`Activity` 构造器、`Controller` 与 `Migration` 入口，审阅并精简全部 `pkg.generated.mbti` 接口表面，剔除内部辅助符号泄露。
    2. **声明期禁忌组合模糊测试（`declaration_taboo_fuzz`）**：对照 `/Users/camus/Work/interqat/interaqt/tests/runtime/declarationTabooFuzz.spec.ts`，系统覆盖保留字段名冲突、循环或悬空计算依赖、非法 `FilteredEntity`/`MergedEntity` 组合、冲突的 `UniqueConstraint`/`identity`/计算权威归属等声明期非法输入，确保 100% 在声明/构建期抛出具名结构化校验错误而非拖延至运行期崩溃。
    3. **全子系统综合端到端验收与 Perceus 内存压力测试**：构建同时融合「复杂多基数关系 + `Entity.identity` + `FilteredEntity` + `MergedEntity` + 多级增量聚合与 `StateMachine`/`ScopedSequence`/`RealTime` + `Activity` 多角色并发工作流 + 跨事务异步计算任务投递与清理 + V1→V2 在线 Schema 迁移与回填」的完整领域应用测试（如多商户订单履约与风控审批系统），在 SQLite 与真实 PostgreSQL、`--target native` 与 `--target js` 四象限矩阵下全量对账一致；并在 `--target native` 下执行高频建销毁 `Controller` / `ActivityCall` / 事务派发循环的常驻内存稳定性回归，验证零 Perceus 引用环泄漏。
    4. **可执行文档（`README.mbt.md`）**：编写包含声明式 Schema、交互派发、增量计算、工作流与在线迁移的完整 `mbt check` 可编译文档示例与架构导览（保持 `README.md -> README.mbt.md` 符号链接有效）。
- **验收约束**：
  - `README.mbt.md` 中所有 `mbt check` 代码块及全仓测试在 `bash scripts/ci.sh` 下一次性全绿通过，全部 `src/**/pkg.generated.mbti` 零漂移、零编译警告。
- **价值判断**：遵循本文「各项共同约定」第 1–4 条（B 类判定器优先，公共 API 自洽性、声明期非法输入拦截与四象限端到端一致性零残余容忍）。
