# 任务

status: 进行中

会话后端：Antigravity
会话启动：`prompt/skill/new-antigravity-session.md`
会话启动参数：`-w /Users/camus/Work/fluxionlab/axiom --model gemini-4-carbon-high`
主仓库根：`/Users/camus/Work/fluxionlab/axiom`（检出主分支 `main`，远端 `origin`）
hub：`/Users/camus/Work/fluxionlab`（隔离 worktree 建在 `<hub>/<任务名>`）
并发上限：3（同时处于`修复中`的行数上限）
模型放置（编排项）：主 agent 使用 Gemini 4 Carbon (High)；独立评审 使用 Gemini 4 Carbon (High)（经 Antigravity 原生 invoke_subagent TypeName="self" Model="inherit" 派发）；工作者 使用 Gemini 4 Carbon (High)（同上）；验收者 使用 Gemini 4 Carbon (High)（同上）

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
1. 一定使用 ${任务名} 作为任务 slug（任务文件 docs/${任务名}/${任务名}-task.md）。范围中的「本文」指队列文档 `/Users/camus/Work/fluxionlab/axiom/docs/axiom-v2-architecture/axiom-v2-architecture.md`。
2. 模型放置：主 agent 使用 Gemini 4 Carbon (High)；独立评审 使用 Gemini 4 Carbon (High)（经 Antigravity 原生 invoke_subagent TypeName="self" Model="inherit" 派发）；工作者 使用 Gemini 4 Carbon (High)（同上）；验收者 使用 Gemini 4 Carbon (High)（同上）。
3. 本任务属于队列 `/Users/camus/Work/fluxionlab/axiom/docs/axiom-v2-architecture/axiom-v2-architecture.md`。生成任务文件时，在「任务」一节的「任务特定说明」里写入下面这段接力条款（原文），并在 retro.md 的运行标题之后重复一次：「本任务属于队列 `/Users/camus/Work/fluxionlab/axiom/docs/axiom-v2-architecture/axiom-v2-architecture.md`。主 agent 在任何终止出口（状态头 status 为 已完成、停止尝试、不可实现 或 协议失败）向用户报告之后，使用 `prompt/skill/new-antigravity-session.md` 中的方法启动一个新的 chat，prompt 为 `Please execute /Users/camus/Work/fluxionlab/axiom/docs/axiom-v2-architecture/axiom-v2-architecture.md`，启动参数 `-w /Users/camus/Work/fluxionlab/axiom --model gemini-4-carbon-high`，只要启动就可以结束，不要自己执行队列文档。主会话中断后恢复的主 agent 到终态时同样执行本条。」
4. 生成后不要停下等待用户：立即按任务文件「主 agent」段的「首次进入」开始立项，并全程作为主 agent 运行到终态，终态后按第 3 条接力。若 docs/${任务名}/${任务名}-task.md 已经存在（上一个主会话中断），不要重新生成，按「主会话中断后的恢复」继续。
5. 生成阶段无法完成（准入分类或价值判断写不出、前置资源不满足等需要用户决定的情况）时不要向用户提问：把原因写进 docs/${任务名}/retro.md（目录不存在则创建；不要写任务文件和方案文档），到主仓库根的队列文档 `/Users/camus/Work/fluxionlab/axiom/docs/axiom-v2-architecture/axiom-v2-architecture.md`「队列」表中把任务名为 ${任务名} 的一行状态改为`已终止`并按队列文档第 0 步同步改动，然后用第 3 条的方法启动 `Please execute /Users/camus/Work/fluxionlab/axiom/docs/axiom-v2-architecture/axiom-v2-architecture.md`，启动即结束。重新派发时沿用同一 slug 与目录（只留下 retro.md、没有任务文件的目录不算已有任务），不改用 -v2 等新 slug。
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
4. 本循环任务属于队列 `/Users/camus/Work/fluxionlab/axiom/docs/axiom-v2-architecture/axiom-v2-architecture.md`。生成任务文件时必须把该路径写入任务文件头部 `queue:` 字段，并把所有终止出口写成启动 `Please execute /Users/camus/Work/fluxionlab/axiom/docs/axiom-v2-architecture/axiom-v2-architecture.md`（不要写成「终止，不启动新的 chat」）。
```

## 并列派发模板

```
建立并行监督（队列内嵌模式）：
使用全局 skill parallel-supervisor 的队列内嵌模式建立并行监督。${范围}，按该正文小节中的子项表建立，不要重新拆分、不要合并子项，也不要重新判定改动面。

注意：
1. 一定使用 ${任务名} 作为监督名，并列文档为 prompt/${任务名}.md。范围中的「本文」指队列文档 `/Users/camus/Work/fluxionlab/axiom/docs/axiom-v2-architecture/axiom-v2-architecture.md`。
2. 本批次属于队列 `/Users/camus/Work/fluxionlab/axiom/docs/axiom-v2-architecture/axiom-v2-architecture.md`：建立时必须把 `queue: /Users/camus/Work/fluxionlab/axiom/docs/axiom-v2-architecture/axiom-v2-architecture.md` 写入并列文档头部，汇合终止句写成启动 `Please execute /Users/camus/Work/fluxionlab/axiom/docs/axiom-v2-architecture/axiom-v2-architecture.md`；队列接力使用 Antigravity 的版本，启动参数 `-w /Users/camus/Work/fluxionlab/axiom --model gemini-4-carbon-high`。
3. 全部扇出即完成，不要等待，不要自己执行 Task 1，也不要自己执行「分支」或「汇合」一节。
```

## 队列

| id | 优先级 | 状态 | 类型 | 任务名 | 依赖 | 隔离 | 范围 |
|---|---|---|---|---|---|---|---|
| Q-01 | P0 | 未修复 | 编排 | axiom-v2-open-compiler-spine | 无 | main | 阅读本文 Q-01 正文 |
| Q-02 | P0 | 未修复 | 编排 | axiom-v2-storage-sql-pushdown | Q-01 | main | 阅读本文 Q-02 正文 |
| Q-03 | P1 | 未修复 | 编排 | axiom-v2-relational-ivm-and-reducers | Q-02 | worktree | 阅读本文 Q-03 正文 |
| Q-04 | P1 | 未修复 | 编排 | axiom-v2-outbox-timers-and-external-process | Q-02 | worktree | 阅读本文 Q-04 正文 |
| Q-05 | P1 | 未修复 | 编排 | axiom-v2-modular-migration-engine | Q-03, Q-04 | worktree | 阅读本文 Q-05 正文 |
| Q-06 | P2 | 未修复 | 编排 | axiom-v2-mesh-archetype-and-facade | Q-05 | main | 阅读本文 Q-06 正文 |

### 各项共同约定

以下架构基准、工程红线与无人值守价值判断适用于 `Q-01` 至 `Q-06` 全部队列项（生成任务文件时必须首先阅读仓库内三份权威架构规范并结合 `docs/agent-project-profile.md` 落地为具体的可执行判定器与价值判断）：

1. **三大权威架构基准文档（每个任务立项前必读）**：
   - `docs/architecture/interaqt-mesh-practice-review.md`：`interaqt` 在 40+ 模块生产项目 `Mesh` 中的全量问题审计（概念缺口、范式坍缩、IoC 回流样板爆炸与 7 大运行时/存储/迁移性能悬崖）。
   - `docs/architecture/axiom-v2-architectural-decisions.md`：Axiom v2 四大核心架构拍板（闭合关系衍生代数与多列归约器、Open Schema 外部绑定、同事务 Outbox/定时器与声明式 `ExternalProcess` 端口及 `Activity` 退役、集合级 SQL 下推与大文档伴生封套）。
   - `docs/architecture/compiler-backward-inference-and-annotations.md`：`反向推导 + 标注` 编译器黄金总纲（六大静态分析 Pass 与四族正交语义标注规范）。
2. **工具链与统一门禁**：
   - Shell 环境前置：`export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"`。
   - 权威外部判定门禁：`bash scripts/ci.sh`（涵盖 `ensure-deps.sh`、`moon fmt --check`、`moon info` + native/js `.mbti` 零漂移与零分叉、`moon check --deny-warn` 双后端 `native`/`js` + 纯无 FFI 包 `wasm-gc`、以及 `moon test` 全量原生与 JS 测试）。
3. **外部目录与本机数据库安全红线**：
   - `/Users/camus/Work/interqat/interaqt`、`/Users/camus/Work/medeo/mesh-wt/main` 及兄弟仓库 `/Users/camus/Work/fluxionlab/*` 严格只读，严禁修改。
   - 本机 `127.0.0.1:5432` 与任何 `iris-wt-*` 容器严格禁止触碰；PostgreSQL 测试仅允许连接 `scripts/ensure-pg.sh` 管理的专用容器 `axiom-pg-test`（`127.0.0.1:55439`，`AXIOM_PG_URL=postgresql://axiom:axiom@127.0.0.1:55439/axiom_default`），且每个测试实例必须通过 `@driver.with_isolated_pg_db` 创建带 `axiom_test_<wt_hash>_<seq>` 前缀的独立测试库并在结束后只销毁自己创建的同名资源，保证 3 个并行 `worktree` 零交叉干扰。
4. **架构不变式与内存纪律**：
   - 严禁引入任何 `Klass.instances` 全局可变静态注册表或跨模块加载期副作用篡改；所有领域本体、外部绑定与标注均为不可变 MoonBit 值。
   - 严禁在 MoonBit 数据结构中构造跨 `struct` / `enum` / `Ref` / 闭包的双向引用环（`--target native` 为 Perceus 引用计数，无循环回收器）；所有图结构（`CompiledSchemaPlan`、`EntityToTableMap`、`ComputationSourceMap`）一律采用名称键或 Arena 数组下标（`NodeId(Int32)`）。
   - 严禁用“静默拉全表进内存切片/过滤/全量重算”冒充 SQL 集合下推或确定性增量分支。
5. **无人值守价值判断基线（供 `orchestrated-task` B 类判定器优先任务直接采用）**：
   - **准入分类**：所有队列项均为需要先行固化可执行判定器（编译计划快照断言、SQL 执行计数与下推验证、双后端/双数据库差分对账或确定性生成式模糊预言机）再收敛实现的 **B 类（判定器优先）** 软件工程任务。
   - **残余容忍**：核心语义与性能安全不变量（Open Schema 单一写者与 `Protected` 默认 Fail-Closed、`Auto` 无消费者 `Get` 零写库与订阅后自动升格、多维 $O(1)$ 事件路由、定点 `Decimal` 零精度损失、`CheckConstraint` / `UniqueConstraint` vs `Entity.identity` 严格二分、增量算子与全量真值等价、`RecordStateMachine` 零半更新中间态、`ExternalProcess` `attempt_fence` 防僵尸写回、同事务 `_Outbox_` 原子落库、`@secret` 零泄露与 `@pii` 跨内部表彻底擦除、迁移断点续跑一致性）残余缺陷容忍度为 **0**；`moon check --deny-warn` 编译警告容忍度为 **0**。
   - **抽样策略**：涉及生成式或差分模糊测试的队列项，常驻 CI 套件采用确定性 `mulberry32` 伪随机发生器，默认运行 `40` 个固定种子（`seed = 1..40`），每个种子执行 `30..60` 步随机合法操作并在每步与独立参考预言机或另一数据库方言做逐字段对账；开发与验收阶段额外以扩展种子池（`>= 150` 个种子；其中 `Q-05` 在线 DDL 迁移模糊测试因包含真实多轮表结构演化，扩展种子池为 `>= 120` 个种子）验证零失败。所有新建或升级的预言机必须先通过**坏真值敏感性自检**（注入典型错误逻辑时预言机必须立即变红）。
   - **付费与外部资源上限**：**0 付费外部调用**（全部测试均在本机内存/临时文件 SQLite 与本机 Docker `axiom-pg-test` 上离线完成）。
   - **范围判定**：本队列项改动面内触发的缺陷一律在本任务根因修复；保持已有测试套件向后兼容全绿（除在 `Q-06` 显式退役 `src/activity/` 外）。
   - **降级分支**：不接受阉割核心语义、回退为内存全表扫描/循环查询或跳过真实 PostgreSQL 验证作为降级交付；若特定数据库方言能力存在固有差异（如 PostgreSQL 专有的 `GIN`/`HNSW` 索引方法或会话级 `pg_try_advisory_lock`），必须通过 `DriverCapability` 显式建模并在 SQLite 上提供语义明确的等价回退或类型化能力错误。

### Q-01 正文

- **目标**：攻克 Axiom v2 最高架构不确定性的**跨层核心竖切主干（Open Schema & Backward-Inference Compiler Spine）**——在 `src/core/`（兼容 `native`、`js`、`wasm-gc`）完整建立模块化外部绑定（`SchemaModule`、`ComputationBinding`、`PolicyBinding`）、全部 v2 核心概念与四族语义标注纯无环 ADT，以及 `Schema::compile` 与 `CompiledSchemaPlan` **六大 `反向推导` 静态编译 Pass**；并在 `src/runtime/`（含全仓既有跨包子包的穷尽匹配兼容同步）端到端打通「`Auto` 只读 `Get` 数据查询与零 `_Interaction_` 写库分流 vs 外部绑定订阅后自动升格落库、独立 `EventSource` 派发、`ComputationTarget::Properties` 多列派生目标、四维 $O(1)$ `ComputationSourceMap` 精准事件路由、静态事务隔离级别直达开启」，同时一次性冻结供下游 `Q-03`、`Q-04` 并行 `worktree` 使用的核心公共扩展契约。
- **边界**：
  - **主干串行跨包改动许可**：本任务在 `main` 上执行，除核心改动 `src/core/` 与 `src/runtime/` 外，**允许并必须同步补齐** `src/storage/`、`src/computations/`、`src/async_computations/`、`src/migration/`、尚未退役的 `src/activity/`、根包 `src/` 及 `README.mbt.md` 中因 `ComputationSpec`、`BoolExp`、`ComputationTarget`、`ComputationOutput`、`DispatchResult` 新增变体/字段而受影响的模式匹配分支与默认 Trait 实现，确保 `bash scripts/ci.sh` 全仓零警告全绿。
  - 严格依据 `docs/architecture/axiom-v2-architectural-decisions.md`（方向二、方向四）与 `docs/architecture/compiler-backward-inference-and-annotations.md`（第 1–4 节）：
    1. **Open Schema 模块化组装与编译期三大定理证明（`src/core/`）**：
       - 新增 `SchemaModule`、`ComputationBinding(target~, spec~, version? : String?, module_name?)`、`PolicyBinding(interaction_name~, conditions~, module_name?)`，以及 `Interaction` 的 `visibility : InteractionVisibility`（`Public | Protected`，`Interaction::new` 默认 `Protected`，同时提供 `Interaction::public` 便捷构造器）。
       - 实现权威编译入口 `Schema::compile(modules, options?) -> Schema raise SchemaError`（将内联 `Property.computation` / `Entity.computation` / `Relation.computation` / `Interaction.conditions` 自动脱糖为统一绑定图，且 `Schema` 单向持有 `CompiledSchemaPlan`，绝不反向引用 `Schema`；同时保留现有 `Schema::new` 兼容既有单模块低层单测）：
         - **定理 1（派生目标唯一写者与受控状态协同特例）**：覆盖单属性计算、`LookupSpec` 多列投影属性、`RecordStateMachineSpec.owned_properties`、`ExternalProcessSpec.attempt_fence_property` 及派生实体/关系，重复管辖立即抛出具名 `SchemaError::DuplicateDerivedOwner`；唯一合法的受控协同特例是同一宿主实体的 `ExternalProcessSpec` 可与该宿主的 `RecordStateMachineSpec` 协同管辖同一个 `state_property`（编译期强制验证 `ExternalProcessSpec` 的触发态与各终态均属于该状态机声明的合法状态节点）。
         - **定理 2（分层无环依赖图）**：跨模块汇聚数据依赖与同步事件触发边验证无环拓扑，存在环路抛出精确路径。
         - **定理 3（准入单调合取与默认 Fail-Closed）**：同一交互的多条 `PolicyBinding` 与内联 `conditions` 自动按逻辑 **`AND`（合取）** 合并；在 `Schema::compile` 默认配置（`enforce_fail_closed_policies = true`）下，任何 `visibility == Protected` 且合并后有效准入条件为空的交互，编译期直接抛出 `SchemaError::UnprotectedInteraction` 拒绝构建！
    2. **一次性完备定义并冻结全套 v2 声明与标注纯 AST（`src/core/`，确保后续 `Q-03`、`Q-04` 无需再改动 `src/core/`）**：
       - **`wasm-gc` 与 Perceus 纯度硬红线**：`src/core` 新增的全部 `struct`/`enum` **严禁包含函数闭包类型 `(A) -> B` 或可变 `Ref`**（列间代数检查与字段归约补丁一律建模为纯代数表达式 AST `ScalarExpr` / `FieldPatchExpr`，宿主回调仅存 `callback_name : String?` 标识符），全部支持 `#derive(Eq, @debug.Debug)`；并将纯 MoonBit 无 FFI 的 `sha256_hex` 提炼至 `src/core` 供全仓复用。
       - **完整性与类型扩展**：定点数类型描述 `Decimal(precision~ : Int32, scale~ : Int32)` 与基于标准库 `@bigint.BigInt` 的精确十进制值 `DecimalValue`（通过十进制字符串解析/格式化与 `BigInt` 中间态乘除对齐，杜绝 `Int64` 乘法溢出与 JSON `Double` 精度污染）、白盒代数/布尔检查约束 `CheckConstraint`、二级索引声明 `IndexSpec`（支持 `BTree`、`Gin`、`Hnsw` 方法、唯一性与 `where_clause` 部分索引谓词）、`BoolExp` 层级自关联传递闭包谓词 `HierarchyMatch`。
       - **闭合数据衍生与事件归约算子规格**：为保持全仓既有 ~490 处旧算子结构体字面量零破坏演进，保留既有 9 个旧 Spec 结构体字段向后兼容并提供带可选参数的 `::new` 构造器（将显式语义 `version : String?` 置于 `ComputationBinding` 及新 Spec 构造器中）；引入无强制物理 `Relation` 的逻辑等值连接规格 `JoinKeySpec`（支持 `RelationPath` 与跨模块 `KeyEquiJoin` 属性对元组，兼容扩展六大聚合算子），新增半格极值规格 `MinSpec`、`MaxSpec`、`LatestBySpec`，新增跨实体指针解引用多列投影规格 `LookupSpec`，新增支持**单源或多驱动源（`sources`）**的自然键身份视图规格 `KeyedProjectionSpec`，新增记录级多列原子状态机规格 `RecordStateMachineSpec`（含 `state_property`、`owned_properties`、可选乐观版本 `version_property` / `expected_version_path`、可选租约围栏 `fence_property` / `expected_fence_path` 与 CAS 冲突策略）。
       - **时间与外部过程端口规格**：新增声明式同事务信箱订阅规格 `OutboxSpec`、持久化定时触发规格 `ScheduledTriggerSpec` 与外部异步过程端口规格 `ExternalProcessSpec`（含宿主实体、触发条件、独占 `attempt_fence_property`、输入投影、`timeout_ms` 及纯表达式补丁 AST `on_started / on_completed / on_failed / on_cancelled / on_expired`）。
       - **四族正交语义标注**：`EventPersistence`（`Auto | TransactionalAudit(capture_result_ids~, retention_ttl_ms~) | TelemetryStream | Ephemeral`）、`FieldSensitivity`（`Public | Secret | Pii(subject_kind~, subject_key_path~)`）、`StorageMode`（`Inline | ExternalBlobRef(max_inline_bytes~)`）、`ReadConsistency`（`Primary | Replica(max_staleness_ms~)`）。
    3. **`CompiledSchemaPlan` 六大 `反向推导` 静态编译 Pass 与可解释快照（`src/core/`）**：
       - 完整实现黄金总纲第 2 节规定的 Pass 1（事件活跃度与读零写库/自动升格；拦截 `Ephemeral` 与活跃消费者冲突 `ConflictingPersistenceAnnotation`；若 `ActionKind::Get` 携带 `AdmissionSnapshot` 行锁或 `IdempotencySpec` 且标注了 `ReadConsistency::Replica`，直接报 `ConflictingReadConsistencyAnnotation`，否则由 Pass 6 走主库 `ReadCommitted` 事务但无消费者时仍保持 `persist_interaction_event = false`）、Pass 2（死监听剪枝与四维订阅键提取）、Pass 3（每实体/关系更新前 `live_old_columns` 字段级活跃度集合）、Pass 4（载荷裁剪、`redacted_secret_columns` 与 `pii_bindings` 清单）、Pass 5（从准入/视图 `BoolExp`、外键、`Lookup`、`Keyed GroupBy`、`Min/Max/LatestBy` `(group_key, order_col)`、状态转移匹配键、`HierarchyMatch` 父键及 `EntityRetention` 自动反向合成并按左前缀消重的 `inferred_indexes: Array[IndexSpec]`）、Pass 6（每交互/事件源静态可达计算闭包隔离级别 `ExecutionIsolation::ReadOnly | ReadCommitted | Serializable`），并暴露纯函数编译诊断/解释查询接口。
    4. **运行时竖切闭环落地与下游并行钩子契约冻结（`src/runtime/` 及跨包兼容适配）**：
       - **补齐 `ActionKind::Get` 数据查询执行、`DispatchResult.data` 与独立 `EventSource` 派发**：在 `DispatchResult` 新增 `data : Array[@storage.Record]`（及只读执行标记），对 `ActionKind::Get` 执行 `interaction.data`（合并调用方查询过滤/投影/分页参数与 `DataPolicy`），并在 `register_action` 严禁为 `ActionKind::Get` 注册写动作处理器；将 `ConditionCheckContext` 与 `AfterDispatchContext` 的底层读取目标抽象为兼容无事务 `&DatabaseDriver` 与事务 `&TransactionConn` 的统一只读查询句柄；新增 `Controller::dispatch_event_source` 支持非用户交互事件源（Webhook、系统引导事件等）的幂等与拓扑计算传播。
       - **读请求零写库与自动升格闭环**：当 `ActionKind::Get` 在 `Auto` 下被推导为 `ReadOnlyQuery` 时，`Controller.dispatch` 直接走无事务只读查询（零 `_Interaction_` 插入、零写事务锁、零 `entity_retention`、零 `Scheduler` 唤醒）；当同一 `Get` 交互被外部 `ComputationBinding` 订阅或标注 `TransactionalAudit` 时，自动切换为事务内事件持久化并准确唤醒下游计算！
       - **一等公民多列派生目标 `ComputationTarget::Properties(record~, properties~)`**：彻底区分“单记录多列派生（`Lookup` / `RecordStateMachine`）”与“整表派生实体/关系（`Entity` / `Relation`）”——在 `DerivedFieldGuard`（仅保护管辖列，不封锁同表普通事实列）、`ComputationRegistry::resolve_schema_handles`（改为遍历归一化 `ComputationBinding` 全集并按精确管辖列集去重，补齐 `"Min"`, `"Max"`, `"LatestBy"`, `"Lookup"`, `"KeyedProjection"`, `"RecordStateMachine"` 工厂键）、`ComputationOutput`（新增 `RecordPatch(Map[String, SqlValue])`）以及 `Scheduler`（`dep_matches_producer` 精确列集判边避免同表假环、`initialize_all`、新建行 `Phase A` 初始化、`resolve_target_hosts`、`apply_computation_output`）全链路打通 `Properties` 目标！
       - **四维 $O(1)$ 事件路由、静态隔离级别与细分并发错误**：升级 `ComputationSourceMap` 与 `ComputationHandle`（新增方法一律提供 MoonBit 默认 Trait 实现 `= _` 以免破坏既有实现），对交互事件按 `(_Interaction_, Create, interaction_name)` $O(1)$ 索引、对实体更新按 `(record_name, mutation_kind, changed_fields)` 过滤；按 Pass 6 静态隔离级别开启事务；在 `RuntimeError` 新增 `ConcurrencyConflict(kind~ : ConcurrencyConflictKind, ...)`（细分 `StateCasMismatch | VersionConflict | FenceLost`），并支持 `BusinessTransactionScope` / 动作内安全组合子派发。
       - **无递归两阶段同事务钩子与跨包扩展 Trait 冻结**：在 `RuntimeHook`（带默认空实现 `= _`）上明确区分两个同事务阶段——① **计算收敛后、`after_dispatch` 与幂等封存前**的受控状态推进钩子（供 `Q-04` `ExternalProcess` 自增 `attempt_fence` 并做非重入下游数据传播，确保 `after_dispatch` 与幂等缓存读到最新围栏且绝不发生 `before_commit` 递归死循环）；② **幂等封存后、`COMMIT` 前**的最终信箱落库钩子（供 `Q-04` 写入 `_Outbox_` 与 `_ScheduledTrigger_`）；同时预置 `on_schedule_timer` 桥接钩子（供 `Q-03` `RealTime` 零耦合通知 `Q-04` `_ScheduledTrigger_`）与 `PiiErasureHook` Trait。
- **验收约束**：
  - 编写多模块 Open Schema 组装与反向推导专项契约测试套件：① 验证跨 3 个独立 `SchemaModule` 外部绑定计算与 `AND` 策略零循环依赖闭合编译（含同一宿主共存 `Properties` 多列派生与普通事实列写入），且 `Protected` 交互漏绑策略、同一列双写者、`Get` 带行锁却标 `Replica`、`Ephemeral` 带事件订阅均在编译期精确报错；② 验证无消费者 `Get` 派发正确返回 `DispatchResult.data` 且 `_Interaction_` 行数严格为 `0`，通过 `ComputationBinding` 挂载阅读计数算子后同一 `Get` 自动落库并增量更新计数；③ 构造含 200+ 无关 `StateMachine` 的多模块 Schema，断言单次交互唤醒的候选计算句柄数严格为 $O(\text{实际订阅数})$ 而非 $O(200)$；④ 验证独立 `EventSource` 派发与 `CompiledSchemaPlan` 合成索引/`live_old_columns` 快照准确。
  - `src/core` 同时通过 `native`、`js`、`wasm-gc` 编译与测试，全仓既有测试与新增测试在 `bash scripts/ci.sh` 下一次性全绿。
- **价值判断**：遵循本文「各项共同约定」第 1–5 条（B 类判定器优先，编译期安全定理、活跃度反向推导准确性与双后端/wasm-gc 一致性零残余容忍）。

### Q-02 正文

- **目标**：在 `src/driver/`、`src/storage/` 与 `src/runtime/` 全面落地**物理层集合级 SQL 下推、高精度定点数 `Decimal(p,s)`、`CheckConstraint`、可读物理命名与二级索引 DDL、层级传递闭包 `WITH RECURSIVE`、丰富聚合分页/距离检索平面，以及 `@secret` 强制脱敏、`ExternalBlobStore` 载荷/列卸载、`@readConsistency` 读写分流与联动 `Scheduler` 的 `@pii` 全表主体级擦除**，彻底铲除旧版全部 N+1 写前全读与拉全表进内存的性能悬崖，并冻结底层驱动与存储公开接口供 `Q-03`、`Q-04`、`Q-05` 并行使用。
- **边界**：
  - **主干串行跨包改动许可**：本任务在 `main` 上执行，除核心改动 `src/driver/`、`src/storage/`、`src/runtime/` 外，**允许并必须同步更新** `src/computations/`、`src/async_computations/`、`src/migration/`（含 `FaultInjectingDriver` 默认委托与 `catalog.mbt` / `setup_acceptance.mbt` 对新增 `axiom_chk_*` 检查约束及 `idx_*` 二级索引的过渡兼容）、`src/activity/` 与根包中对 `SqlValue::Decimal`、`DriverError::CheckViolation`、`ColumnLogicalKind` 的穷尽模式匹配分支，确保 `bash scripts/ci.sh` 全绿。
  - 严格依据 `docs/architecture/interaqt-mesh-practice-review.md`（问题三）、`docs/architecture/axiom-v2-architectural-decisions.md`（方向一 §1.1.5–6、方向四）与 `docs/architecture/compiler-backward-inference-and-annotations.md`（Pass 3–6、第 3 节）：
    1. **驱动层精确缩放定点数、行锁/约束分类与会话级 Advisory Lock 底座（`src/driver/`）**：
       - 允许 `src/driver/moon.pkg` 引入纯无 FFI 的 `fluxionlab/axiom/core`，在 `SqlValue` 中新增 `Decimal(@core.DecimalValue)`：PostgreSQL 物理映射为 `NUMERIC(p, s)` 精确文本/参数绑定编解码；**SQLite 对 `1 <= p <= 18` 统一物理映射为按 $10^s$ 缩放的 64 位定点 `INTEGER`**（严禁在 SQLite 存为 `TEXT` 字符串导致 SQL `< / > / ORDER BY / MIN / MAX` 退化为 ASCII 字典序或 `+ / SUM / CHECK` 静默强转为 IEEE-754 `REAL`！对 `p > 18` 通过 `DriverCapability` 显式界定能力错误）。
       - 在 `DriverError` 中精确分类检查约束违例 `CheckViolation`（PostgreSQL SQLSTATE `23514` 与 SQLite `SQLITE_CONSTRAINT_CHECK`）。
       - 扩展 `DriverCapability`（`supports_for_update_skip_locked`、`supports_for_share`、`supports_advisory_locks`），并在 `DatabaseDriver`（带默认 Trait 实现与 `FaultInjectingDriver` 转发）及 `PostgresDriver` 上提供**绑定独立物理连接生命周期的会话级 Advisory Lock 句柄接口**（`pg_try_advisory_lock` / `pg_advisory_unlock`，连接关闭自动释放；SQLite 提供进程/表租约等价适配），供 `Q-05` 直接调用而无需触碰 `src/driver/`。
    2. **可读物理命名、显式+自动推导索引 DDL、`CheckConstraint` 与迁移公开辅助（`src/storage/`）**：
       - 改造 `EntityToTableMap` 与物理列命名规则：废除无差别 `gen_gen_<hash>` 哈希混淆，保持语义可读的表名与合表外键/关系属性列名（仅当拼接标识符超过 PostgreSQL 63 字节上限时执行可读前缀截断 + 确定性短哈希后缀）；自动为 `KeyedProjectionSpec.key_properties` 注册物理唯一索引。
       - 在 `DBSetup` 与 `ManagedConstraints` 中编译落库 `CheckConstraint`（独立 `axiom_chk_*` 命名、`CHECK (...)` SQL DDL + 写入路径前置校验）以及**显式声明 + `CompiledSchemaPlan` Pass 5 自动合成的 `IndexSpec` 二级索引**（独立存储在 `EntityMapping.indexes` / `managed_indexes()`，支持 B-Tree、Unique、Partial `WHERE`，PostgreSQL 额外支持 `GIN` 与向量 `HNSW` 索引 DDL）；**公开导出 `IndexSpec` 与 `CheckConstraint` 的物理命名及 DDL 编译函数**供 `Q-05` `src/migration/` 直接复用。
    3. **铲除全部 N+1、写前全读与拉全表内存切片悬崖（`src/storage/` + `src/runtime/retention.mbt`）**：
       - **`oldRecord` 活跃度感知的集合级 `UPDATE` 与并发安全行锁/CAS/增量原语**：`UpdateExecutor` 消费 Pass 3 的 `live_old_columns`——若本次更新列与活跃旧值列无交集且无 `Update` 外部快照订阅，直接下推单条集合级 `UPDATE ... SET ... WHERE ...`（省去写前 `SELECT *`！）；若需旧值也仅投影最小活跃列集。同时在 `ERStorage` 上公开暴露：① 支持 `FOR UPDATE` / `FOR SHARE` 的单行/集合锁定读取辅助；② 原子多列条件 CAS 更新（`WHERE <state_col> = $expected` 及可选版本/围栏列比对，精准区分未命中原因）；③ 自然键原子 Upsert 辅助；④ 参数化整数/浮点/定点 `Decimal` SQL 原子差值更新（`SET col = col + $delta`），供 `Q-03` 在 `ReadCommitted` 下并发安全调用。
       - **批量关联水合与单遍行内视图判定**：将 `n:n` 与自对称关系水合升级为批量 `IN (...)` 参数化查询；对谓词仅依赖本表列的 `FilteredEntity` 在写入行数据上直接单遍内存求值进出状态，省去写前写后双倍 SQL 快照往返。
       - **原生 `WITH RECURSIVE` 层级传递闭包与子树锁**：在 `MatchExp` 与 `SQLBuilder` 中把 `HierarchyMatch` 编译为 SQLite/PostgreSQL 参数化 `WITH RECURSIVE` CTE（带最大深度与防环保护），并支持在 `AdmissionSnapshot` 中对层级子树记录执行 `FOR UPDATE` 行锁。
       - **彻底废除内存分页悬崖与内存 `Cap` 淘汰**：重构 `QueryExecutor`，对含 `x:n` 路径过滤的分页查询统一编译为 SQL `EXISTS` 半连接（配合数据库端 `LIMIT / OFFSET`、Keyset 游标或 `COUNT(*) OVER()`），**彻底删除 `limit > 500` 剥离分页拉全表进内存切片的代码路径**；升级 `EntityRetention::Cap`（协同 `src/storage/` 与 `src/runtime/retention.mbt`）：当实体无下游 `Delete` 计算/钩子订阅时直接下推单条 SQL 窗口 `DELETE`；当存在下游订阅时下推 SQL `ROW_NUMBER() OVER (PARTITION BY ... ORDER BY ...)` 窗口查询**仅取出 `rn > $cap` 的待删主键 ID 集**（零全表拉内存排序！）并经 `delete_in_tx` + `Scheduler::propagate` 准确更新下游聚合；同时为 `_Interaction_` 扩展 `result_ids_json` 审计列并在 `maintain_entity_retention` 中支持 `TransactionalAudit.retention_ttl_ms` 独立过期清理。
    4. **丰富查询平面、读写副本/遥测分流、`ExternalBlobStore` 卸载与联动 `Scheduler` 的 `@secret`/`@pii` 合规执行器（`src/storage/` + `src/runtime/`）**：
       - 在 `ERStorage` 与 `Controller`（及只读上下文）补齐一等查询接口：`count`、`aggregate`（支持 `GROUP BY` 与 `COUNT / SUM / MIN / MAX / AVG` 含 `Decimal`）、`find_page`（支持 Offset 或 Keyset 游标分页及可选总条数）以及参数化自定义排序/向量距离表达式（如 `OrderByExpr::Distance` 支持 PostgreSQL `<=>` / `<->`）。
       - 在 `ControllerConfig` / `Controller` 支持可选 `read_replica_driver : &@driver.DatabaseDriver?`（对 `ReadOnlyQuery` + `ReadConsistency::Replica` 自动分流）与可插拔 `TelemetrySink`（处理 `EventPersistence::TelemetryStream` 访问流）。
       - 将 `_DispatchIdempotency_` 索引键升级为定长 SHA-256 哈希摘要键；定义可插拔 `ExternalBlobStore` Trait（默认内置零外部依赖的内存/本地内容寻址存储宿），对标注 `@storageMode(ExternalBlobRef)` 的 `Property` 列与 `_Interaction_` 载荷在超阈值时自动卸载并写入 URI + SHA-256 + 字节数引用描述符；在 `DispatchResult`（含 `data` 与 `mutations`）、幂等缓存与错误上下文中对 `@sensitivity(Secret)` 字段强制底层剥离；实现 `Controller::erase_subject(subject_kind, subject_id, mode: Delete | Pseudonymize)`，在同一事务内对基础事实表通过 `ERStorage` 受控删除/假名化并经 `Scheduler::propagate` 自动级联刷新下游 `Lookup`/`KeyedProjection`/`GroupBy` 派生数据，同时彻底擦除 `_Interaction_`、`_DispatchIdempotency_` 并回调已注册的 `PiiErasureHook`！
- **验收约束**：
  - 在 SQLite 与真实 PostgreSQL（`127.0.0.1:55439`）上双向验证：① `Decimal(18, 6)` 连续千次加减乘除及 SQL `SUM / MIN / MAX / ORDER BY / CHECK (a + b <= c)` 在双数据库上逐位精确一致（涵盖负数与跨位数如 `"9.500000"` vs `"10.000000"` 排序对账），`CheckConstraint` 违例精确返回 `CheckViolation` 并回滚；② 系统目录自省确认物理列名语义可读且 Pass 5 自动推导索引与显式 Partial/GIN 索引真实建出；③ >2,000 行测试集上带关联过滤的 `limit = 1000, offset = 500` 分页及带/不带下游 `Count` 订阅的 `Retention::Cap` 均不拉全表且下游计数精确一致，盲更新不发写前 `SELECT`；④ 深层树 `HierarchyMatch` 查询与并发子树锁、>8KB 幂等键、`ExternalBlobStore` 列与载荷卸载、`TransactionalAudit` 命中 ID 记录与 TTL 清理、`@secret` 零泄露及 `erase_subject` 联动下游派生列刷新与内部表擦除全部通过；⑤ 扩展后的三大存储模糊测试全绿。
  - 在结束 `Q-02` 前，确认 `src/core/`、`src/driver/`、`src/storage/`、`src/runtime/` 全部公共 `.mbti` 稳定冻结并提交 `main`。
- **价值判断**：遵循本文「各项共同约定」第 1–5 条（B 类判定器优先，集合 SQL 下推真实性、定点数跨库算术/排序精度、隐私零泄露与双数据库差分一致性零残余容忍）。

### Q-03 正文

- **目标**：在 `src/computations/` 完整实现 Axiom v2 闭合关系型数据衍生代数与记录级多列原子状态机——落地**无强制物理 `Relation` 的 `Keyed GroupBy` 增量聚合（含 SQL 差值下推）**、**半格极值算子（`Min` / `Max` / `LatestBy`）**、**跨实体指针解引用多列投影（`Lookup`）**、**带重数保护与多源合流的自然键视图（`KeyedProjection`）**、**内置数据库状态/版本/围栏 CAS 的 `RecordStateMachine`**、**`ScopedSequence` 连续区间预留**以及 **`RealTime` 精准定时器钩子对接**，从根源上终结生产中“99% 计算退化为单状态自环 `StateMachine` 与命令式 `.resolve` 直写”的范式坍缩。
- **边界**：
  - **并行 `worktree` 独占写目录硬约束**：本任务与 `Q-04` 并行执行，**仅允许新增和修改 `src/computations/**`（及 `docs/axiom-v2-relational-ivm-and-reducers/**`）**，严禁修改 `src/core/`、`src/driver/`、`src/storage/`、`src/runtime/`、`src/async_computations/`、`src/migration/`、`src/activity/` 或根包 `src/` 下的任何文件，确保 PR 合入 `main` 时零文件与 `.mbti` 冲突。
  - 严格依据 `docs/architecture/interaqt-mesh-practice-review.md`（§1.2 四大缺口）与 `docs/architecture/axiom-v2-architectural-decisions.md`（方向一 §1.1–1.2）：
    1. **解耦物理 `Relation` 的 `Keyed GroupBy` 阿贝尔群增量聚合（支持 `Int` / `Float` / `Decimal` 与 SQL 差值下推）**：
       - 升级 `Count`、`Summation`、`WeightedSummation`、`Average`、`Every`、`Any` 句柄，完整支持 `JoinKeySpec::KeyEquiJoin`（单键与多键等值连接，如跨模块 `FileBlob.workspace_id == Workspace.id`）及原有 `RelationPath`。
       - 在源记录创建、删除、数值修改及**分组键从 $g_1 \to g_2$ 跨组迁移**（对旧组 $g_1$ 施加负增量 $-\Delta$、对新组 $g_2$ 施加正增量 $+\Delta$）全路径实现严格 $O(1)$ 增量维护（单列计数/求和直接调用 `ERStorage` 参数化 SQL 原子差值更新；`Average` / `Every` / `Any` 等需读取宿主状态的算子在支持行锁的驱动上先对宿主记录加 `FOR UPDATE` 行锁再更新，确保 PostgreSQL `ReadCommitted` 并发零丢失更新）。
    2. **半格极值增量算子（`MinHandle`、`MaxHandle`、`LatestByHandle`）**：
       - 更新宿主极值前在支持行锁的驱动上先对宿主记录加 `FOR UPDATE` 行锁；插入或更新刷新当前更优极值时走严格 $O(1)$ 点比较更新；
       - 当且仅当当前命中极值的那条源记录被删除、移出当前分组或向劣向修改时，自动退化为基于 Pass 5 合成复合索引 `(group_key..., order_col)` 的 **1 次 `ORDER BY ... LIMIT 1` SQL 点查（$O(\log N)$）** 精确选举新极值（分组变空时精确回置 `Null` 或声明默认值）。
    3. **双边连接增量导数与 `ReadCommitted` 并发安全 `LookupHandle`（跨实体指针/外键解引用多列投影，挂载于 `ComputationTarget::Properties`）**：
       - 严格实现 $\Delta(A \bowtie B) = (\Delta A \bowtie B) \oplus (A_{\text{after}} \bowtie \Delta B)$：
         - **正向腿（宿主指针变更）**：宿主创建、指针字段从 $v_1 \to v_2$ 切换或置 `Null` 时，在支持行锁的驱动上对目标记录加 `FOR SHARE` 点查（与反向腿目标排他更新严格串行化，杜绝 `ReadCommitted` 交叉读写过期值！）、对宿主加 `FOR UPDATE` 并产出多列 `RecordPatch` 原子刷新全部被投影列（若 $v_2$ 不存在或目标某列为 `Null`，必须精确覆写为 `Null`/默认值，彻底根除旧版本字段残留 Bug）；
         - **反向腿（被指目标变更）**：目标记录创建、被投影列更新或目标记录删除时，按 `host(ptr_key)` 反向索引仅锁定并原子更新**当前正指向该目标 ID** 的宿主行（更新未被任何宿主当前指向的历史版本记录时，严格零宿主写入！）。
    4. **多源合流与重数安全自然键视图 `KeyedProjectionHandle`（升级数据轨道投影）**：
       - 完整支持单驱动源与多驱动源（`sources`）映射至显式声明的 `key_properties` 自然键元组（依托 `Q-02` 自动建立的物理唯一索引与原子 Upsert / 目标键行锁协议，支持伴随 `Lookup` 读取组装派生行）：
         - 新增自然键 → `INSERT`（并发同键映射经唯一索引原子收敛）；
         - 既有自然键属性变化 → 原地 `UPDATE`（严格保持派生记录主键 `id` 不变，保护外部引用不断链！）；
         - **重数安全撤回（Multiplicity Check）**：当某条源记录被删除或修改后不再产出自然键 `k` 时，精确检查是否仍有其它存活源记录（同表兄弟行或其它驱动源表行）贡献同一自然键 `k`——若重数 $> 0$ 则保留/以存活源刷新该行，**仅当重数归零时才执行 `DELETE`**，彻底杜绝多对一合流误删！
    5. **记录级多列原子状态机 `RecordStateMachineHandle`、`ScopedSequence` 区间预留与 `RealTime` 定时器钩子对接**：
       - `RecordStateMachineHandle`（挂载于 `ComputationTarget::Properties`）：每次匹配事件仅执行 **1 次**目标记录解析，调用 `ERStorage` 条件 CAS 更新（`WHERE <state_col> = $expected_state` 及可选 `version_property == expected_version`、`fence_property == expected_fence`），原子写入 `owned_properties` 多列补丁并仅产出 **1 条**完整 `RecordMutationEvent`（彻底消灭半更新中间态 Torn Row 与属性声明顺序依赖；CAS/版本/围栏不匹配时精确抛出 `RuntimeError::ConcurrencyConflict` 对应 `StateCasMismatch / VersionConflict / FenceLost`）；保持单属性 `StateMachine` 无缝兼容。
       - 为 `ScopedSequence` 补齐基于原子递增的批量连续区间预留接口 `reserve_sequence_range(scope_key, count)`（供高频操作流批量取号）。
       - 在 `RealTimeHandle` 计算出有限的 `next_recompute_time` 时，调用 `Q-01` 预置的运行时 `on_schedule_timer` 钩子自动登记下次精准唤醒时间点。
    6. **生成式差分与并发模糊测试防线**：
       - 新增并扩展 `v2_relational_ivm_generative_fuzz`（覆盖 `Keyed GroupBy` 含 `Decimal`、`Min/Max/LatestBy` 极值删除回退、`Lookup` 正反向切换置空、`KeyedProjection` 多对一重数增删改及多级拓扑级联，每步与「全新库从零全量关系求值预言机」逐表逐列对账）、`v2_record_state_machine_fuzz`，以及**真实 PostgreSQL `READ COMMITTED` 双连接并发压力测试**（覆盖 `Lookup` 指针切换与目标更新并发交叉、`Max` 极值删除与新极值插入并发交叉、`KeyedProjection` 双连接同自然键并发合流、`RecordStateMachine` 双连接 CAS/版本/围栏抢占及 `reserve_sequence_range` 并发无重叠区间校验）。
- **验收约束**：
  - 严禁在算子 `Incremental` 路径偷偷拉全组/全表重算冒充增量：白盒追踪测试必须显式断言 `Keyed GroupBy` 跨组迁移走 $O(1)$ 双组差值、`Min/Max/LatestBy` 非极值行删除不查库而极值行删除仅发 `LIMIT 1` 查询、`Lookup` 历史非当前目标更新零宿主写入、`KeyedProjection` 多对一单源删除在重数 $> 0$ 时不误删派生行、`RecordStateMachine` 多列更新仅产出 1 条 `Update` 事件且下游观察不到任何半更新行。
  - 在 `--target native` 与 `--target js` 下同时跑通 SQLite 与真实 PostgreSQL（`127.0.0.1:55439`），模糊测试通过坏真值注入自检（默认 `40` 种子常驻 CI，扩展 `>= 150` 种子零失败）；最后里程碑合并最新 `origin/main`，通过 `bash scripts/ci.sh` 后经 PR 合入 `main`，并在 `origin/main` 干净克隆复验通过。
- **价值判断**：遵循本文「各项共同约定」第 1–5 条（B 类判定器优先，增量导数与全量真值等价性、多对一重数准确性、多列原子无撕裂与 `ReadCommitted` 并发安全性零残余容忍）。

### Q-04 正文

- **目标**：在 `src/async_computations/` 完整构建 Axiom v2 的**时间与外部世界托管端口引擎（Managed Effects & IoC Seam）**——实现**同事务持久化信箱（`_Outbox_`）**、**持久化定时触发队列（`_ScheduledTrigger_` / 真 `RealTime` 精准到期重算与截止期演进）**以及**内置 `attempt_fence` 代际围栏的声明式外部异步过程运行时（`ExternalProcessEngine`）**，彻底终结内存 `postCommit` 崩溃丢失副作用、`RealTime` 无定时调度、以及接入 1 个外部 LRO 任务需要手写 320 行样板代码与 8 表同步胶水的痛点。
- **边界**：
  - **并行 `worktree` 独占写目录硬约束**：本任务与 `Q-03` 并行执行，**仅允许新增和修改 `src/async_computations/**`（及 `docs/axiom-v2-outbox-timers-and-external-process/**`）**，通过 `Q-01`/`Q-02` 已冻结在 `src/core/`、`src/driver/`、`src/storage/`、`src/runtime/` 上的两阶段同事务 `RuntimeHook`、`on_schedule_timer`、`PiiErasureHook` 与事务接口完成全部挂载与协调；严禁修改 `src/computations/`、`src/core/`、`src/driver/`、`src/storage/`、`src/runtime/`、`src/migration/`、`src/activity/` 或根包 `src/` 文件。
  - 严格依据 `docs/architecture/interaqt-mesh-practice-review.md`（§2.2、§3.4）与 `docs/architecture/axiom-v2-architectural-decisions.md`（方向三 §3.1–3.3）：
    1. **同事务持久化信箱（`_Outbox_` & `OutboxEngine`）**：
       - 通过 `RuntimeHook` 的同事务最终提交前钩子，在与主业务事实写入、同步计算及外部过程围栏推进**完全相同的数据库事务（`tx`）**内，将匹配的交互事件与实体/关系 `Create / Update / Delete` 变更持久化写入 `_Outbox_` 表（完整保全自动剥离 `@secret` 后的 `(record, old_record)` 快照；若主事务回滚则 `_Outbox_` 行一并原子回滚，严格零双写窗口）。
       - **公开导出 `outbox_table_name`、`scheduled_trigger_table_name` 常量及幂等建表/索引 DDL 生成函数**，供下游 `Q-05` `src/migration/` 直接引用自省，绝不跨包复制硬编码 SQL。
       - 实现多 Worker 并发安全的消费协议：`claim_outbox_batch(worker_id, limit, now_ms?)`（PostgreSQL 使用 `FOR UPDATE SKIP LOCKED` 零阻塞并发分片认领，SQLite 使用基于租约到期时间的原子条件 `UPDATE` CAS 认领）、`ack_outbox`、`fail_outbox`（递增 `attempts`，按退避策略计算下次 `available_at_ms`，超出 `max_attempts` 自动转入 `DeadLetter` 并记录结构化失败原因）、租约超时僵死任务自动回收、`replay_dead_letter` 与终态保留清理，并实现 `PiiErasureHook` 支持按主体键抹除 `_Outbox_` 载荷中的个人身份信息。
    2. **持久化定时触发队列（`_ScheduledTrigger_` & `ScheduledTriggerEngine` — 真 `RealTime` 与截止期转移）**：
       - 统一承接两类同事务定时注册：① 宿主记录进入带截止期/超时的状态或注册 `ScheduledTriggerSpec`；② 实现 `on_schedule_timer` 钩子承接 `RealTime` 算子报送的 `(target, host_id, next_recompute_time)`，在同一业务事务内写入或幂等刷新带 `due_at_ms` 与单调 `generation_fence` 的 `_ScheduledTrigger_` 行（宿主提前离开该状态或被删除时同事务标记为 `Cancelled`）。
       - 实现多副本并发安全的到期推进接口 `drain_due_triggers(controller, now_ms?, limit?)`：认领 `due_at_ms <= now_ms` 的待触发项（PostgreSQL `SKIP LOCKED`），在独立可重试框架事务内校验目标当前 `generation_fence` 仍匹配（过期触发项安全跳过为 `StaleFenceSkipped`），原子应用到期状态归约补丁（或触发目标 `RealTime` 精准重算）并传播变更驱动下游同步计算（例如预授权超时自动将订单置为 `expired` 并联动增量聚合释放冻结配额）。
    3. **声明式外部异步过程运行时（`ExternalProcessEngine`）**：
       - 完整解释执行 `Schema` 中的 `ExternalProcessSpec`（含与宿主 `RecordStateMachine` 协同管辖 `state_property` 及独占 `attempt_fence_property`）：
         - **触发阶段（计算收敛后、`after_dispatch` 与幂等封存前同事务执行）**：当宿主实体创建或转移进入触发态时，通过第一阶段同事务钩子自动递增宿主 `attempt_fence`（1, 2, ...，使 `after_dispatch` 与幂等缓存立即可见最新围栏且无重入死循环），并在最终提交前同事务向 `_Outbox_` 投递携带 `(process_name, record_id, attempt_fence, projected_input)` 的外部执行命令、在配置 `timeout_ms` 时同步向 `_ScheduledTrigger_` 注册绑定同一 `attempt_fence` 的超时触发器（重试新发起的 attempt 自动推进 `attempt_fence` 并作废旧超时）。
         - **回流结算阶段（内置代际围栏与幂等 `SettleOutcome`）**：暴露统一类型化结算入口 `settle_external_process(controller, process_name, record_id, attempt_fence, outcome) -> SettleOutcome`（覆盖 `Started`、`Completed(result_fields)`、`Failed(error_fields)`、`Cancelled`、`Expired`）：在单一可重试数据库事务内强制锁定/CAS 校验宿主当前围栏 `current_fence == attempt_fence`——**凡 `attempt_fence < current_fence` 的僵尸 Worker 迟到写回或已结单后的迟到回调/超时，一律零副作用拦截并正常返回幂等枚举 `SettleOutcome::StaleAttemptIgnored` / `SettleOutcome::AlreadySettled`（不抛异常，防止外部 Worker 误判重试打入死信）**；围栏匹配时原子写入多列归约补丁、作废未到期的超时触发器，并在同一事务内传播变更驱动下游计算（如账本预留积分实结或失败退回）与级联 `_Outbox_` 通知，返回 `SettleOutcome::Applied(...)`！
    4. **保持既有 `AsyncComputationEngine` 完整兼容，并建立并发与生成式模糊测试套件**：
       - 保留并确保既有跨事务 `AsyncComputationEngine` 与 `async_computation_generative_fuzz` 全绿；
       - 新增真实 PostgreSQL 多连接并发抢占套件（多 Worker `SKIP LOCKED` 零重复认领、僵尸 Worker 旧 `attempt_fence` 与新 attempt 并发写回零串代污染、主事务中途抛错回滚时 `_Outbox_` 与 `_ScheduledTrigger_` 零脏行残留）及 `managed_effects_generative_fuzz`（随机交错外部过程发起、取消重试推进围栏、乱序/重复 Worker 回调、虚拟时钟推进超时触发、Worker 租约崩溃过期重领与终态清理，每步与独立指称参考状态机逐位对账）。
- **验收约束**：
  - 在 `--target native` 与 `--target js` 下同时跑通 SQLite 与真实 PostgreSQL（`127.0.0.1:55439`），全部并发竞争测试与 `managed_effects_generative_fuzz` / `async_computation_generative_fuzz` 通过坏真值注入自检（默认 `40` 种子常驻 CI，扩展 `>= 150` 种子零失败）；最后里程碑合并最新 `origin/main`，通过 `bash scripts/ci.sh` 后经 PR 合入 `main`，并在 `origin/main` 干净克隆复验通过。
- **价值判断**：遵循本文「各项共同约定」第 1–5 条（B 类判定器优先，同事务 Outbox 零双写丢失、`attempt_fence` 代际围栏绝对安全性与 `SKIP LOCKED` 并发幂等性零残余容忍）。

### Q-05 正文

- **目标**：在 `src/migration/` 全面升级为**云原生模块化在线 Schema 迁移与集合回填引擎**——完整纳管 Axiom v2 全部开放绑定、二级索引、`CheckConstraint`、`Decimal`、新衍生算子与外部过程/Outbox 表，以**显式语义版本号 + 结构化 AST 签名**彻底淘汰脆弱的源码文本耦合，以 **PostgreSQL 会话级 `pg_try_advisory_lock`** 根除崩溃锁死部署事故，支持**安全 `ALTER COLUMN` 类型升格**与**受审计 `Computation Takeover`**，并用**集合级 SQL 回填 + Keyset 分批游标重算**彻底取代双遍巨型 `SERIALIZABLE` 全表拉内存迁移。
- **边界**：
  - **隔离 `worktree` 独占写目录约束**：本任务依赖 `Q-03` 与 `Q-04` 均已合入 `main`，**仅允许新增和修改 `src/migration/**`（及 `docs/axiom-v2-modular-migration-engine/**`）**，严禁修改其它子包或根包 `src/` 文件。
  - 严格依据 `docs/architecture/interaqt-mesh-practice-review.md`（§2.1 第 5 项、§3.7）与 `docs/architecture/axiom-v2-architectural-decisions.md`（总结第 5 层）：
    1. **v2 全要素模块化迁移清单（`_MigrationManifest_`）与稳定结构签名**：
       - 升级清单建模与数据库目录自省（`introspect_database_catalog`，直接复用 `Q-02` `src/storage` 导出的索引/检查约束命名与 DDL 编译器及 `Q-04` `src/async_computations` 导出的 `_Outbox_`/`_ScheduledTrigger_` 表名与 DDL 生成器），完整覆盖脱糖后的 `ComputationBinding`、`PolicyBinding`、`CheckConstraint`、显式与 Pass 5 自动推导 `IndexSpec`（B-Tree、Unique、Partial `WHERE`、PostgreSQL `GIN`/`HNSW`）、`Decimal(p,s)` 列精度、`Keyed GroupBy` / `Min` / `Max` / `LatestBy` / `Lookup` / `KeyedProjection` / `RecordStateMachine`、`ExternalProcessSpec` 以及 `_Outbox_` / `_ScheduledTrigger_` 系统表。
       - 计算变更检测彻底基于**算子结构化 AST 拓扑签名 + 显式声明的语义 `version`**（完全不受业务模块文件拆分、绑定迁移至外部 `SchemaModule` 或无关代码重构影响）。
    2. **会话级并发迁移互斥锁（Session-Pinned Advisory Lock）**：
       - 调用 `Q-02` 在 `DatabaseDriver` 暴露的会话级 Advisory Lock 接口：在 PostgreSQL 上以独立长连接持有 `pg_try_advisory_lock`（迁移进程即使被 OOM Kill 或断网，PostgreSQL 内核在连接断开瞬间自动释放锁，彻底杜绝残留锁行卡死后续发版；锁被其它活跃迁移实例持有时立即返回结构化 `MigrationLockBusy` 错误）；在 SQLite 上使用带过期 TTL 与心跳刷新的安全租约锁。
    3. **安全列类型升格（Safe `ALTER COLUMN` Promotion）与受审计计算接管（Audited `Computation Takeover`）**：
       - 在 `generate_migration_diff` 与 DDL 执行器中支持无损类型扩宽升格（如 `Int -> Float`、`Int -> Decimal(p, s)`、`Decimal(p1, s1) -> Decimal(p2, s2)` 扩宽及可空性/Check 约束演进）：PostgreSQL 执行原生 `ALTER TABLE ... ALTER COLUMN ... TYPE ...`（SQLite 按缩放定点 `INTEGER` 执行精确系数转换与事务内影子表原子重建及索引重挂）。
       - 打通存量事实列升级为派生列（如业务演进中把历史手工维护列交由 `Lookup`、`Keyed GroupBy` 或 `RecordStateMachine` 接管）的安全路径：作为需显式审批的 `MigrationDecision` 支持 `TakeoverWithBackfill`（用新计算规则重算覆盖存量值）与 `TakeoverPreserveExisting`（保留历史已折叠状态并校验非空/Check 约束后切换管辖权），彻底消除旧版迫使团队退回 `.resolve` 直写的迁移死胡同。
    4. **集合级 SQL 回填、Keyset 分批游标重算与 N-1 滚动升级兼容门禁**：
       - 彻底废除“双遍巨型 `SERIALIZABLE` 事务 + `storage.find('*')` 把整张生产表拉进堆内存逐行 `update`”的实现：
         - 对新增默认值列及白盒 AST 派生算子（`Lookup`、`Keyed GroupBy`、`Min/Max/LatestBy`），优先生成集合级参数化 SQL（`UPDATE ...` / 子查询聚合回填）直接在数据库引擎内完成回填；
         - 对含宿主回调的自定义计算或大表多步重算，采用 **`WHERE id > $last_cursor ORDER BY id ASC LIMIT $batch_size` Keyset 游标分批短事务**执行，每批提交后将精确游标进度持久化写入 `_MigrationRunState_`，使任意百万行大表迁移的内存占用恒定为 $O(\text{batch\_size})$，且在任意批次间注入崩溃故障（kill-resume）后能从断点游标精确续跑收敛！
       - 完善多副本滚动发布（Rolling Update）N-1 兼容验收门禁：精确判定增补可选列、新增二级索引、新增外部 `OutboxSpec` 或只读兼容演进在滚动窗口期的 N-1 读写安全性，拦截真正破坏老副本读写的非兼容删除/缩窄操作。
    5. **升级两大迁移生成式模糊测试套件**：扩展 `migration_generative_fuzz` 与 `migration_destructive_fuzz`，全面覆盖 Open Schema 跨模块绑定增删、自动推导索引对账、列类型升格、计算接管、大表小 `batch_size` 多批次 Keyset 游标回填及批次中途故障注入 kill-resume 对账。
- **验收约束**：
  - 在 SQLite 与真实 PostgreSQL（`127.0.0.1:55439`）上同时验证：① PostgreSQL 双驱动连接并发发起迁移时 Advisory Lock 精准互斥，模拟持锁连接关闭后新连接可立即获锁执行（零死锁残留）；② 强制设置 `batch_size = 17` 在数百行测试表上跑通多批次 Keyset 游标回填与中途故障注入断点续跑，结果与全新库全量构建逐字节一致；③ `Int -> Decimal(18, 4)` 无损升格与 `Fact -> Lookup/RecordStateMachine` 计算接管端到端通过；④ 两大迁移模糊测试通过坏真值自检（默认 `40` 种子常驻 CI，扩展 `>= 120` 种子零失败）。
  - 在 `--target native` 与 `--target js` 下全绿；最后里程碑合并最新 `origin/main`，通过 `bash scripts/ci.sh` 后经 PR 合入 `main`，并在 `origin/main` 干净克隆复验通过。
- **价值判断**：遵循本文「各项共同约定」第 1–5 条（B 类判定器优先，迁移前后数据不变量等价性、Advisory Lock 防死锁、定常内存分批游标续跑幂等性零残余容忍）。

### Q-06 正文

- **目标**：在 `main` 上完成 Axiom v2 的**收尾整装、旧版 BPMN `Activity` 正式退役、统一 `@axiom` v2 公共门面打磨、v2 声明期禁忌模糊防御矩阵，以及全景复刻 `Mesh` 最严苛多模块业务场景的端到端验收与 Perceus 原生内存压力验证**，确保接下来用全新 `axiom` 重写 `Mesh` 时开箱即用、零旧疾复发。
- **边界**：
  - 严格依据三份 `docs/architecture/*.md` 架构文档对全仓（`src/**`、`README.mbt.md`、`docs/agent-project-profile.md`）做最终收口验证：
    1. **正式退役移除 `src/activity/` 并打磨顶层 `@axiom` v2 统一门面（`src/`）**：
       - 按《Axiom v2 四大核心架构决策》方向三拍板，正式移除已被 `RecordStateMachine` + `ExternalProcess` 完全取代的 `src/activity/` 子包及其在 `src/moon.pkg` 与根包中的重导出和旧测试。
       - 在根包 `src/` 统一重导出人体工学最优的 `@axiom` v2 公共 API（涵盖 `SchemaModule`、`Schema::compile`、`CompiledSchemaPlan`、`ComputationBinding`、`PolicyBinding`、`Decimal` / `DecimalValue`、`CheckConstraint`、`IndexSpec`、`HierarchyMatch`、`Keyed GroupBy` / `Min` / `Max` / `LatestBy`、`Lookup`、`KeyedProjection`、`RecordStateMachine`、`reserve_sequence_range`、四族语义标注、`ExternalBlobStore`、丰富查询与 `erase_subject`、`OutboxEngine`、`ScheduledTriggerEngine`、`ExternalProcessEngine`、`drain_due_triggers`、`settle_external_process` 及 v2 模块化迁移入口），逐一审阅并净化全部子包与根包的 `pkg.generated.mbti` 公共接口表面。
    2. **v2 声明期禁忌组合模糊测试矩阵（`declaration_taboo_fuzz`）**：
       - 系统覆盖 Axiom v2 新增的全部静态编译防线：`Schema::compile` 下 `Protected` 交互缺失策略（Fail-Closed）、跨模块外部 `ComputationBinding` 与内联计算/`Lookup`/`RecordStateMachine.owned_properties`/`ExternalProcessSpec` 非法写者冲突、跨模块循环依赖、`Ephemeral` 持久化标注与活跃同步消费者冲突、`Get` 带行锁/幂等却标 `Replica` 冲突、非法 `Decimal(precision, scale)` 参数、引用不存在列的 `CheckConstraint`/`IndexSpec`/`KeyEquiJoin`/`KeyedProjection` 等，确保 100% 在编译期抛出结构化 `SchemaError`。
    3. **`Mesh` 全景多模块参考原型端到端验收套件（`mesh_reference_archetype_test`）与 Perceus 内存无环压力测试**：
       - 在不引入任何循环依赖、不写任何命令式 `.resolve` 偷写或加载期猴子补丁的前提下，用 6 个独立 `SchemaModule`（`account_mod`、`workspace_drive_mod`、`project_index_mod`、`billing_ledger_mod`、`media_lro_mod`、`canvas_companion_mod`）完整建模并端到端跑通 `Mesh` 最核心且过去最痛的复合业务闭环：
         - **层级树 + 指针投影 + 多源重数自然键视图 + 跨模块分组聚合**：无限层级 `DriveNode` 目录树（`WITH RECURSIVE` `HierarchyMatch` 权限继承与子树锁）+ `DriveNode.current_version_id -> DriveVersion` 多列 `Lookup`（验证切换版本、置空与更新历史 V1 版本零覆盖当前 V2 节点）+ 多片段引用合流 `(project_id, drive_node_id)` `KeyedProjection` 素材索引（验证多对一单片段删除在重数 $> 0$ 时不误删索引行）+ 跨模块无物理 `Relation` 的 `Keyed GroupBy` 工作区已用容量与 `LatestBy` 最近活跃时间；
         - **定点复式预留账本 + 检查约束 + 多列状态机**：`Decimal(18, 4)` `CreditBalance`（`available` / `reserved`，受 `CheckConstraint(available >= 0 AND reserved >= 0)` 守护）与 `RecordStateMachine` 多列原子流转（验证零半更新中间态与数据库级状态/版本/围栏并发 CAS）；
         - **托管外部异步过程 + 同事务 Outbox + 超时自动退费**：AI 媒体生成任务声明为 1 个 `ExternalProcess`（验证同事务写入 `_Outbox_` 并由 PostgreSQL 多连接 `SKIP LOCKED` 认领；模拟旧 `attempt_fence = 1` 僵尸 Worker 迟到回调返回 `SettleOutcome::StaleAttemptIgnored` 不污染 `attempt_fence = 2`；模拟虚拟时钟推进超时后 `drain_due_triggers` 自动触发 `Expired` 并原子退回预留 `Decimal` 积分）；
         - **大文档伴生封套 + 反向推导只读分流 + 隐私级联擦除 + 在线迁移**：`ExternalBlobRef` 大载荷卸载 + `ScopedSequence` 区间取号 + SQL 窗口级 `Retention::Cap` 操作回执 + >8KB 哈希幂等键；断言 `Auto` 模式下 `GetProject` 零 `_Interaction_` 落库且分流至只读副本驱动、挂载访问统计绑定后自动升格落库；断言 `@secret` API 密钥在 `DispatchResult` 与 `_Outbox_` 中 100% 抹除，调用 `erase_subject("User", user_id)` 跨业务表（级联刷新下游派生列）与 `_Interaction_` / `_DispatchIdempotency_` / `_Outbox_` 彻底擦除个人数据；以及在线 V1→V2 模块化迁移（新增外部绑定、自动合成索引、计算接管与 Keyset 分批回填）。
       - 在 `--target native` 下运行高频循环构建/销毁 `Schema::compile`、`CompiledSchemaPlan`、`Controller` 与事务派发的 Perceus 内存稳定性压力测试，验证零引用环泄漏。
    4. **更新可执行文档 `README.mbt.md`**：以简洁清晰的 `mbt check` 可编译示例展示 Axiom v2 的 Open Schema 模块绑定、关系增量衍生、`反向推导 + 标注` 与 `ExternalProcess` 核心范式（保持 `README.md -> README.mbt.md` 符号链接有效）。
- **验收约束**：
  - `mesh_reference_archetype_test`、`declaration_taboo_fuzz`、`README.mbt.md` 可执行文档及全仓全部子包单测与模糊测试，在 SQLite 与真实 PostgreSQL（`127.0.0.1:55439`）、`--target native` 与 `--target js`（及 `src/core` `--target wasm-gc`）全矩阵下通过 `bash scripts/ci.sh`（退出码 `0`，零警告，`.mbti` 零漂移）。
- **价值判断**：遵循本文「各项共同约定」第 1–5 条（B 类判定器优先，`Mesh` 核心业务闭环覆盖完整性、公共门面自洽性与四象限全矩阵一致性零残余容忍）。
