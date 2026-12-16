# 任务

status: 进行中

会话后端：Antigravity
会话启动：`/Users/camus/Work/fluxionlab/axiom-v2-1-main/prompt/skill/new-antigravity-session.md`
会话启动参数：`-w /Users/camus/Work/fluxionlab/axiom-v2-1-main --project 25859a38-38b0-44d6-bc87-b1ab937cd468 --model gemini-4-neon-high`
主仓库根：`/Users/camus/Work/fluxionlab/axiom-v2-1-main`（检出集成分支 `axiom-v2-1`，远端 `origin`）
hub：`/Users/camus/Work/fluxionlab`（隔离 worktree 建在 `<hub>/<任务名>`）
并发上限：1（同时处于`修复中`的行数上限）
模型放置（编排项）：主 agent 使用 Gemini 4 Neon (High)；独立评审 使用 Gemini 4 Neon (High)（经 Antigravity 原生 invoke_subagent TypeName="self" Model="inherit" 派发）；工作者 使用 Gemini 4 Neon (High)（同上）；验收者 使用 Gemini 4 Neon (High)（同上）

你的任务是：作为**队列调度者**检查一次本文「队列」表，严格按下方「分支」完成状态更新与新 session 派发；处理完立即结束，不向用户提问，不等待下游任务完成。

职责红线：你只做按第 0 步拉取与同步本文改动、按「建立 worktree」与「收尾 worktree」执行 git 命令、按模板启动新 session。**严禁**自己调用任务生成 skill、自己当主 agent、自己建立并行监督或执行汇合、自己执行 Task 1、自己修复业务代码、修改来源文档或改写队列项的范围与正文。**严禁**触碰或拉取改动 `/Users/camus/Work/fluxionlab/axiom`（`main` 分支工作树，保持冻结供外部在途项目软链消费）。

## 分支

0. 在主仓库根 `/Users/camus/Work/fluxionlab/axiom-v2-1-main` 确认当前检出分支为 `axiom-v2-1`，执行 `git pull --ff-only`，然后读本文开头 `status` 与「队列」表。本文的每次改动在标记后立即同步。下文的「同步」指：在主仓库根 `/Users/camus/Work/fluxionlab/axiom-v2-1-main` 提交本文的改动并 `git push origin axiom-v2-1`；推送被拒绝时 `git pull --ff-only`，从第 0 步重新执行一次。

1. 如果本文开头 `status` 为 `已解除` 或 `已完成`：直接结束，不启动新 session。

2. 对每一个 `修复中` 的任务，按该行 `类型` 检查进度：`编排` 项与 `循环` 项读 `<执行目录>/docs/${任务名}/${任务名}.md`（按 2.1–2.3）；`并列` 项读主仓库根下的 `prompt/${任务名}.md`（按 2.4–2.6）。`执行目录` 由该行 `隔离` 列决定：`main` 为主仓库根 `/Users/camus/Work/fluxionlab/axiom-v2-1-main`，`worktree` 为 `/Users/camus/Work/fluxionlab/${任务名}`。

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

在主仓库根 `/Users/camus/Work/fluxionlab/axiom-v2-1-main` 执行；`git status --porcelain` 非空时先 `git add -A && git commit -m "queue: 派发前提交" && git push origin axiom-v2-1`。

```bash
git worktree add -b ${任务名} /Users/camus/Work/fluxionlab/${任务名} axiom-v2-1
(cd /Users/camus/Work/fluxionlab/${任务名} && bash scripts/ensure-deps.sh)
```

## 收尾 worktree

在主仓库根 `/Users/camus/Work/fluxionlab/axiom-v2-1-main` 执行。成立条件：`git fetch origin && git merge-base --is-ancestor ${任务名} origin/axiom-v2-1` 退出 0（任务的分支已合入 `axiom-v2-1`）。成立时先 `git pull --ff-only` 快进本地 `axiom-v2-1`，再依次执行（远端分支已不存在时跳过最后一条）：

```bash
git worktree remove /Users/camus/Work/fluxionlab/${任务名}
git branch -d ${任务名}
git push origin --delete ${任务名}
```

不成立时不执行任何删除，该行保持 `修复中`。

## 编排派发模板

```
生成主从编排任务并执行：
使用全局 skill orchestrated-task 生成任务文件，然后在本 session 里作为主 agent 执行它。需求：${范围}，一并遵守本文「各项共同约定」，以其中描述的事项为任务需求。

注意：
1. 一定使用 ${任务名} 作为任务 slug（任务文件 docs/${任务名}/${任务名}-task.md）。范围中的「本文」指队列文档 `/Users/camus/Work/fluxionlab/axiom-v2-1-main/docs/axiom-v2-1/axiom-v2-1.md`。
2. 模型放置：主 agent 使用 Gemini 4 Neon (High)；独立评审 使用 Gemini 4 Neon (High)（经 Antigravity 原生 invoke_subagent TypeName="self" Model="inherit" 派发）；工作者 使用 Gemini 4 Neon (High)（同上）；验收者 使用 Gemini 4 Neon (High)（同上）。
3. 本任务属于队列 `/Users/camus/Work/fluxionlab/axiom-v2-1-main/docs/axiom-v2-1/axiom-v2-1.md`。生成任务文件时，在「任务」一节的「任务特定说明」里写入下面这段接力条款（原文），并在 retro.md 的运行标题之后重复一次：「本任务属于队列 `/Users/camus/Work/fluxionlab/axiom-v2-1-main/docs/axiom-v2-1/axiom-v2-1.md`。主 agent 在任何终止出口（状态头 status 为 已完成、停止尝试、不可实现 或 协议失败）向用户报告之后，使用 `/Users/camus/Work/fluxionlab/axiom-v2-1-main/prompt/skill/new-antigravity-session.md` 中的方法启动一个新的 chat，prompt 为 `Please execute /Users/camus/Work/fluxionlab/axiom-v2-1-main/docs/axiom-v2-1/axiom-v2-1.md`，启动参数 `-w /Users/camus/Work/fluxionlab/axiom-v2-1-main --project 25859a38-38b0-44d6-bc87-b1ab937cd468 --model gemini-4-neon-high`，只要启动就可以结束，不要自己执行队列文档。主会话中断后恢复的主 agent 到终态时同样执行本条。」
4. 生成后不要停下等待用户：立即按任务文件「主 agent」段的「首次进入」开始立项，并全程作为主 agent 运行到终态，终态后按第 3 条接力。若 docs/${任务名}/${任务名}-task.md 已经存在（上一个主会话中断），不要重新生成，按「主会话中断后的恢复」继续。
5. 生成阶段无法完成（准入分类或价值判断写不出、前置资源不满足等需要用户决定的情况）时不要向用户提问：把原因写进 docs/${任务名}/retro.md（目录不存在则创建；不要写任务文件和方案文档），到主仓库根的队列文档 `/Users/camus/Work/fluxionlab/axiom-v2-1-main/docs/axiom-v2-1/axiom-v2-1.md`「队列」表中把任务名为 ${任务名} 的一行状态改为`已终止`并按队列文档第 0 步同步改动，然后用第 3 条的方法启动 `Please execute /Users/camus/Work/fluxionlab/axiom-v2-1-main/docs/axiom-v2-1/axiom-v2-1.md`，启动即结束。重新派发时沿用同一 slug 与目录（只留下 retro.md、没有任务文件的目录不算已有任务），不改用 -v2 等新 slug。
6. 本任务在隔离 worktree `${执行目录}`（分支 `${任务名}`，从集成分支 `axiom-v2-1` 切出）上执行，不直接改动 `axiom-v2-1` 或 `/Users/camus/Work/fluxionlab/axiom`（`main`）：检查点提交推送到 `origin ${任务名}`。生成任务文件时把本条写进「任务特定说明」，并把「合入 axiom-v2-1」作为最后一个里程碑的完成条件：工作者把最新 `origin/axiom-v2-1` 合并进分支（`git fetch origin && git merge --no-edit origin/axiom-v2-1`，不用 rebase；冲突按仓库规则解决，共享的台账与清单取并集），`bash scripts/ci.sh` 通过后 `gh pr create --base axiom-v2-1 --fill`，然后 `gh pr merge --merge`（严禁向 `main` 提 PR 或合并！）；验收者在 `origin/axiom-v2-1` 的干净克隆上核验该里程碑。终态之后、接力之前，主 agent 把终态的记录提交合入 `axiom-v2-1`：`git fetch origin && git merge --no-edit origin/axiom-v2-1`，然后 `git push origin HEAD:axiom-v2-1`（此时分支领先 `axiom-v2-1` 的只有 `docs/${任务名}/` 的记录提交，不重跑合入前检查）。每次 shell 命令须前置 AGENTS.md 指定 PATH（`export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"`）；本 worktree 下的 `node_modules` 为 `scripts/ensure-deps.sh` 建立的本地符号链接目录（被 git 忽略），真实 PostgreSQL 测试统一连接机器级隔离容器 `127.0.0.1:55439` 并严格使用 `@driver.with_isolated_pg_db`（`axiom_test_<wt_hash>_<seq>` 独立库前缀），严禁触碰宿主机 `5432`、`5433`、`55440` 或任何 `iris-wt-*` 容器。队列文档本身只在主仓库根 `/Users/camus/Work/fluxionlab/axiom-v2-1-main` 改动，不在本 worktree 改动，也严禁修改 `/Users/camus/Work/fluxionlab/axiom` 主目录。
```

## 循环派发模板

```
生成循环任务：
${范围}，深度求证其中指出的所有问题，如果问题存在就进行修复。

注意：
1. 一定使用 ${任务名} 作为任务名.
2. 启动新 session 的部分使用 Antigravity 的版本.
3. 如果正常生成任务，完成后应该直接启动新 session 执行 Task 1.
4. 本循环任务属于队列 `/Users/camus/Work/fluxionlab/axiom-v2-1-main/docs/axiom-v2-1/axiom-v2-1.md`。生成任务文件时必须把该路径写入任务文件头部 `queue:` 字段，并把所有终止出口写成启动 `Please execute /Users/camus/Work/fluxionlab/axiom-v2-1-main/docs/axiom-v2-1/axiom-v2-1.md`（不要写成「终止，不启动新的 chat」）。
```

## 并列派发模板

```
建立并行监督（队列内嵌模式）：
使用全局 skill parallel-supervisor 的队列内嵌模式建立并行监督。${范围}，按该正文小节中的子项表建立，不要重新拆分、不要合并子项，也不要重新判定改动面。

注意：
1. 一定使用 ${任务名} 作为监督名，并列文档为 prompt/${任务名}.md。范围中的「本文」指队列文档 `/Users/camus/Work/fluxionlab/axiom-v2-1-main/docs/axiom-v2-1/axiom-v2-1.md`。
2. 本批次属于队列 `/Users/camus/Work/fluxionlab/axiom-v2-1-main/docs/axiom-v2-1/axiom-v2-1.md`：建立时必须把 `queue: /Users/camus/Work/fluxionlab/axiom-v2-1-main/docs/axiom-v2-1/axiom-v2-1.md` 写入并列文档头部，汇合终止句写成启动 `Please execute /Users/camus/Work/fluxionlab/axiom-v2-1-main/docs/axiom-v2-1/axiom-v2-1.md`；队列接力使用 Antigravity 的版本，启动参数 `-w /Users/camus/Work/fluxionlab/axiom-v2-1-main --project 25859a38-38b0-44d6-bc87-b1ab937cd468 --model gemini-4-neon-high`。
3. 全部扇出即完成，不要等待，不要自己执行 Task 1，也不要自己执行「分支」或「汇合」一节。
```

## 队列

| id | 优先级 | 状态 | 类型 | 任务名 | 依赖 | 隔离 | 范围 |
|---|---|---|---|---|---|---|---|
| Q-01 | P0 | 修复中 | 编排 | axiom-v21-engine-correctness-and-compliance | 无 | worktree | 阅读本文 Q-01 正文 |
| Q-02 | P1 | 未修复 | 编排 | axiom-v21-mealy-algebra-and-managed-runtime | Q-01 | worktree | 阅读本文 Q-02 正文 |
| Q-03 | P1 | 未修复 | 编排 | axiom-v21-schema-codec-and-rich-read | Q-01, Q-02 | worktree | 阅读本文 Q-03 正文 |

### 各项共同约定

1. **集成分支隔离红线（保护 `/Users/camus/Work/fluxionlab/axiom` 主分支软链零扰动）**：
   - 本队列全程以独立工作树 `/Users/camus/Work/fluxionlab/axiom-v2-1-main` 与集成分支 **`axiom-v2-1`**（`origin/axiom-v2-1`）作为唯一合入基线。**严禁**任何角色修改 `/Users/camus/Work/fluxionlab/axiom` 目录，**严禁**向 `origin/main` 推送或创建 `--base main` 的 PR（待 `Q-01..Q-03` 全部完成且外部下游在途任务归档后，再由外部统一将 `axiom-v2-1` 快进合入 `main`）。
2. **架构哲学红线（严守单向数据流与闭合编译）**：
   - 所有演进必须严格遵守 `AGENTS.md`、`docs/agent-project-profile.md`、`docs/architecture/axiom-v2-architectural-decisions.md` 与 `docs/architecture/compiler-backward-inference-and-annotations.md`。
   - **严守 `Interaction → Event → Computation → Data` 单向数据流与 `NestedDispatch` 禁令**：绝不在 `ConditionCheckContext`、`ActionWriteContext` 或 `AfterDispatchContext` 中开放命令式嵌套 `sub_dispatch`（避免 `register_action` 退化为传统命令式 Service 互调层并破坏 `Schema::compile` 六大静态反向推导 Pass）。所有新增原语（如状态机宿主守卫 `host_match`、多源状态、外键准入锁、跨实体半连接）必须建模为白盒不可变 AST 并完整接入 `Schema::compile`、`CompiledSchemaPlan`（活跃度、索引推导、隔离级推导）与 `MigrationManifest`。
   - **既有测试兼容与契约演进口径**：所有新增配置字段与方法均须提供与既有 v2 默认语义兼容的默认参数或并行重载（例如扩展 `pub(open) trait PiiErasureHook` 时通过新增带默认空实现 `= _` 的钩子方法保留既有 5 参数 `on_erase_subject` 实现兼容；新增更严格的编译期静态检查通过 `CompileOptions` 可选标志或预设开启，默认保持既有逻辑命名空间/迁移模糊测试夹具兼容）；现有全部业务与正控契约测试用例零删减通过（仅对因本队列在包内扩展 AST 枚举而需补齐内部穷尽 `match` 分支，或明确由新配置选项演进的对应单测，允许按新契约同步扩展验证）。凡新增或扩展的公共类型/函数，必须在根包 `src/facade.mbt`（`@axiom` 门面）同步重导出，并执行 `moon info && moon fmt` 确认 `native` 与 `js` 的 `pkg.generated.mbti` 零漂移、零分叉。
   - **Perceus 原生零环铁律**：任何长生命周期对象、钩子上下文、Worker 或缓存严禁形成跨 `struct` / `enum` / `Ref` / 闭包捕获的引用计数环；钩子句柄一律采用调用栈期临时借用传递。
   - **专业术语规范**：代码注释、错误消息、测试标题与文档一律使用自解释的专业技术术语，严禁写入下游业务项目名或内部轮次缩写。
3. **环境、跨后端一致性与完整门禁**：
   - 每次 shell 命令前置 `export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"`。
   - 串行任务允许按架构依赖自主修改本 worktree 内的 `src/**`（全部 7 个子包与根包）、`scripts/`、`README.mbt.md` 及对应任务文档目录 `docs/${任务名}/`（不设封闭子包白名单，确保跨包枚举穷尽匹配、`MigrationManifest` 与门面重导出一次性闭合），严禁修改外部只读参考仓库（`/Users/camus/Work/interqat/interaqt`、`/Users/camus/Work/medeo/mesh-wt/main` 等）。
   - `src/core` 必须保持零 FFI 并通过 `--target wasm-gc` 编译与测试；全仓 `src/**` 必须同时在 `--target native` 与 `--target js`、在 **SQLite** 与真实 **PostgreSQL**（唯一隔离测试实例 `127.0.0.1:55439` `axiom-pg-test`，严格通过 `@driver.with_isolated_pg_db` 创建和销毁 `axiom_test_<wt_hash>_*` 测试库，严禁触碰 `5432`、`5433`、`55440` 或非本任务测试库）上通过验证。
   - 每个里程碑与合入 `axiom-v2-1` 前必须全绿通过 `bash scripts/ci.sh`；所有缺陷修复均须遵循“先红后绿 + 负向变异控制”交付双后端回归测试。
   - 外部付费上限：`USD 0`（零外网请求、零付费 API 调用）。

### Q-01 正文

**目标**　完成 Axiom v2.1 内核并发原子性、`BusinessTransaction` 钩子一致性、`erase_subject` 合规擦除、IVM 初算/RSM 乐观锁运行时与编译期加固、`-O0` 编译期热点缓存及 `axiom-pg-test` 本地 `pgvector` 容器镜像升级，彻底根除大规模真实并发场景暴露的 6 类底层机制隐患。

**边界**　遵循「各项共同约定」，允许修改本 worktree 下 `src/**`、`scripts/`（含 `scripts/ensure-pg.sh`）及 `docs/axiom-v21-engine-correctness-and-compliance/`。

**验收约束**
1. **PG `READ COMMITTED` 非盲更新/删除原子性、拓扑有序行锁与本地 `pgvector` 测试容器就绪**：
   - 升级 `scripts/ensure-pg.sh`：优先选用本机 Docker 已缓存的 `pgvector/pgvector:pg18` 镜像（零外网拉取；若检测发现运行中的 `127.0.0.1:55439` `axiom-pg-test` 容器缺少 `vector.control` 扩展文件，则自动以本地 `pgvector/pgvector:pg18` 重建 `axiom-pg-test`；注意新建隔离测试库默认不预装 `vector` 扩展，按需测试自行执行 `CREATE EXTENSION IF NOT EXISTS vector`，确保未装扩展时既有迁移 `42704` 负控单测保持原行为）。
   - 修复 `ERStorage::update_in_tx`（`src/storage/er_storage.mbt` 非 `BlindSetUpdate` 预查询分支）与 `delete_in_tx`：在支持行锁的事务（PostgreSQL）中，预查询必须获取 `RowLockMode::ForUpdate` 排他行锁，且后续更新/删除语句必须保留原 `match_exp` 条件重验（确保实体挂载 `_Outbox_`、`_ScheduledTrigger_` 或需 `old_record` 的 IVM 算子后，在 PostgreSQL `READ COMMITTED` 双连接并发竞争下绝不发生 Lost Update 双赢覆盖）。
   - 在 `ActionWriteContext` 与 `BusinessTransactionScope` 的 `find_one` / `find_records` 上暴露可选 `for_update? : Bool` 与 `lock_mode? : @storage.RowLockMode?` 参数；新增按 `(实体编译拓扑序号, 主键字典序升序)` 自动排序加锁的批量锁原语 `lock_records`，从根源消除多实体乱序加锁导致的 PostgreSQL AB-BA 死锁。
2. **`BusinessTransactionScope` 提交前钩子对齐与同事务基线快照合并**：
   - 修复 `BusinessTransactionScope::create_fact` / `update_fact` / `delete_fact` / `create_relation` / `update_relation` / `delete_relation`（`src/runtime/business_transaction.mbt`）：完整累积业务事务内的变更事件并在外层业务事务提交前统一执行 `notify_before_commit_in_tx`（同时精确裁剪已回滚 `SAVEPOINT` 内的事件），确保在 `run_in_business_transaction` 中直接写事实同样原子触发 `OutboxSpec`、`ExternalProcessSpec` 与 `ScheduledTriggerSpec`。
   - 修复同事务内对同一行先调用 `atomic_increment` / `atomic_compare_and_set` 再调用 `update_fact` 时的基线快照覆盖问题，确保 commit-time 钩子（如 `_ScheduledTrigger_` 的 `due_at` 与 `fence` 差量检测）对比的是该行在本事务开始前的真实初始快照，无需调用方二次重复自增围栏。
3. **`Controller::erase_subject` 合规擦除三缺陷修复与正交 `Secret` + `Pii` 子串脱敏**：
   - 修复 `src/runtime/compliance.mbt`：① 将实体与关系的 PII 擦除分桶键由单一 `record_name` 升级为 `(record_name, subject_key_path)`，确保同一行包含多主体属性（如双边交易记录的不同主体列）时，擦除单一主体绝不误覆写对手方 PII 列；② `PiiErasureMode::Pseudonymize` 允许原子覆写由 `RecordStateMachine` 或 `ExternalProcess` 管辖的持久化事实列（仅跳过纯 `DataBased` IVM 派生列；在 `Schema::compile` 期无条件拒绝在纯 `DataBased` 派生列上标注 `@pii`，并通过 `CompileOptions` 可选严格标志 `enforce_pii_subject_entities : Bool`［默认 `false` 兼容既有逻辑命名空间单测，`CompileOptions::strict()` 开启］校验 `Pii.subject_kind` 对应已声明实体）；③ 在 Phase B 覆写或删除含 `StorageMode::ExternalBlobRef` 的 PII 列之前提取全部关联 `ExternalBlobDescriptor`，在 `ExternalBlobStore` 增补带默认兼容或显式删除能力以自动回收已挂载存储中的外部对象，并在 `pub(open) trait PiiErasureHook` 上通过新增带默认实现 `= _` 的钩子方法向外部消费者传入擦除前快照与待清理 `ExternalBlobDescriptor` 列表（保持既有 5 参数 `on_erase_subject` 实现零破坏兼容）。
   - 扩展 `FieldSensitivity` 支持“既脱敏又按主体擦除”的正交组合（如新增 `SecretPii(subject_kind~, subject_key_path~)` 变体并完整贯通 Pass 4 脱敏、PII 擦除计划与 `MigrationManifest`），并将 `sanitize_secret_text` 从“仅整串完全相等才替换”升级为“安全非空子串出现即替换为占位符”（防密钥或隐私号被外部错误消息拼接回显后落入 `RuntimeError` 或 `_Outbox_.last_error`）。
4. **IVM 非空默认值初算修复、RSM 乐观锁漏洞封堵、方言归一化与 `-O0` 热点消除**：
   - 修复 `src/runtime/scheduler.mbt` 新建宿主初算判定：即使 `DataBased` 派生属性列声明了非空 `default_value`，新建宿主行时仍必须执行 `compute_full` 回扫初算；并为 `Keyed GroupBy` 聚合规格增补可选 `auto_create_host : Bool`（默认 `false` 兼容，开启时在源记录写入而目标分组宿主不存在时按等值连接键自动幂等创建宿主行）。
   - 封堵 `RecordStateMachine`（`src/computations/record_state_machine.mbt`）乐观锁回退漏洞：① 运行时当 `RecordStateMachineSpec` **已配置** `expected_version_path` 或 `expected_fence_path` 且 `cas_conflict_policy == FailWithConflict` 时，若触发事件在该路径下缺失或为 `Null`，严禁静默回退读取 `host_rec.get(prop)` 自比较放行（必须按版本/围栏冲突或校验失败 Fail-Closed 拒绝）；② 编译期在 `CompileOptions` 增加严格标志 `enforce_explicit_rsm_cas_paths : Bool`（默认 `false` 兼容既有无路径计数/迁移模糊测试，`CompileOptions::strict()` 开启时强制要求声明了 `version_property`/`fence_property` 的有转移状态机显式提供 `expected_*_path` 或豁免标注）。
   - 在 `Schema::compile` 期一次性预算并缓存 `derived_fields` 映射集合（消除 `EntityToTableMap::from_schema` 与 `build_migration_manifest` 重复 `O(N^2)` 扫描导致的多模块 `-O0` 数百毫秒 CPU 热点）；新增同事务批量插入接口 `create_facts_batch`（集合写入后单次统一调度传播）；在 `ERStorage` 行解码层按列逻辑类型严格归一化跨方言 `SqlValue`（如 SQLite 布尔列 `Int(0/1)` 统一解码为 `SqlValue::Bool`、`Decimal` 列统一解码为 `SqlValue::Decimal`）；`Schema::compile` 对跨模块重复声明但结构完全等价的 `CustomPropertyTypeDesc` 幂等去重合并（仅结构冲突时报错）；在 `IndexSpec` / `ControllerConfig`（及 `ManagedRuntime`）提供方言不支持索引方法的优雅降级开关（如 `IndexSpec` `skip_if_unsupported : Bool` 或 `ControllerConfig` `ignore_unsupported_index_methods : Bool`，使业务无需按 SQLite/PG 双写两套 Schema 模块即可在 SQLite 上安全跳过 `IndexMethod::Hnsw` 创建，同时保持默认未开启该开关时既有 `v2_storage_ddl_contracts_test` 与 `MigrationEngine` 的 `Unsupported` / `DialectCapability` 严格负控单测 100% 原样通过）。

**价值判断**
- 准入与判定：上述 4 组内核修复必须在 SQLite 与真实 PostgreSQL（`127.0.0.1:55439`，已升级至本地 `pgvector/pgvector:pg18`）双数据库、`native` 与 `js`（`src/core` 含 `wasm-gc`）全目标下有先红后绿的并发/边界回归测试与负控验证，既有 v2 单测与模糊测试零删减通过，`bash scripts/ci.sh` `100%` 全绿，残余容忍度 `0`。
- 性能判据：构建 45+ 实体多模块 Schema 的 `build_migration_manifest` + `EntityToTableMap::from_schema` 重复调用基准测试消除 `O(N^2)` 扫描热点，250+ 行 `create_facts_batch` 在单事务内毫秒级完成。
- 外部付费上限：`USD 0`。

### Q-02 正文

**目标**　在严守单向数据流与 `NestedDispatch` 禁令的前提下，闭合声明式准入与 Mealy 状态机代数（`PolicyDecision`、`host_match`、多源状态、插入即物化动态初态、`ExternalProcess` 受控协同写、外键拓扑准入锁），并提供统一只读 `RecordReader` Trait、Perceus 零环 `PostCommitContext`、多 Topic 批量 `ManagedWorker` 与事务级批次审计钩子。

**边界**　遵循「各项共同约定」，基于 `Q-01` 已合入 `axiom-v2-1` 的基线演进。允许修改本 worktree 下 `src/**`、`scripts/`、`README.mbt.md` 及 `docs/axiom-v21-mealy-algebra-and-managed-runtime/`。

**验收约束**
1. **统一只读 `RecordReader` Trait、结构化 `PolicyDecision` 与外键拓扑 `AdmissionLockMode`**：
   - 在 `src/runtime` 定义并导出 `pub(open) trait RecordReader`（覆盖 `find_one`、`find_records`、`find_page`、`find_relations`、`count`、`aggregate`、`get_global_value`、`now_ms`），令 `Controller`、根包 `ManagedRuntime`、`ConditionCheckContext`、`ActionWriteContext`、`AfterDispatchContext`、`BusinessTransactionScope`、`SideEffectContext` 与 `PostCommitContext` 统一实现该 Trait，使业务只读查询辅助函数可跨全部阶段单份复用。
   - 在 `@core.Condition` 增加可选 `violation_code : String?`；在 `src/runtime` 引入 `PolicyDecision`（`Allow | Deny(code~ : String, status_hint~ : Int32?, reason~ : String, params~ : Map[String, Json]?)`）与 `Controller::register_policy_condition`（保留 `register_condition` 返回 `Bool` 的既有接口无损兼容），并在 `RuntimeError::AdmissionDenied` 中携带可选结构化诊断字段（`code`、`status_hint`、`params`）及支持动作处理器抛出结构化领域拒绝错误（携带 `code`、`status_hint`、`retryable`、`params`），彻底消除下游靠字符串前缀切割还原业务错误码的必要。
   - 在 `@core.AdmissionLockMode` 新增外键关联锁模式（如 `RelatedRecordLock`：从请求路径定位子记录并沿外键字段提取父记录 ID，按编译期实体顺序自动以无死锁顺序锁定父记录与子记录并写入 `AdmissionSnapshotView`），完整同步 `MigrationManifest`。
2. **Mealy `RecordStateMachine` $\delta(S_t, E)$ 代数闭合与 `ExternalProcess` 受控协同管辖**：
   - 升级 `@core.RecordStateTransferSpec`：① 支持多源状态 `from_states : Array[String]`（兼容单 `current` 构造器，消除多状态汇入同一终态时的重复转移块复制）；② 新增宿主记录谓词 `host_match : BoolExp?`（在转移匹配时对当前锁定/读取的 `host_record` 求值，与针对事件的 `trigger_match` 合取，支持同一交互事件依据宿主当前字段如计数器与上限关系自动分流至不同 `next` 状态，且宿主被引用字段完整纳入 `Schema::compile` 活跃度与依赖分析）；③ 在 `@core.RecordStateMachineSpec` 支持基于创建行字段的动态初始态规则 `initial_state_rules : Array[(BoolExp, String)]`（未命中回退 `initial_state`），并在事实创建（`create_fact` / `create_facts_batch`）同一原子步骤直接物化初始 `state_property` 与初始 `version_property = 0`（使数据库层允许声明 `NOT NULL` 且同事务后续读取立即可见真实初态）。
   - 升级 `@core.ExternalProcessSpec` 与 `DerivedFieldGuard`：支持显式声明带版本或围栏守卫的协同管辖属性（`co_owned_properties : Array[String]`）及结算前置宿主条件 `settle_host_match : BoolExp?`（不满足时 `settle_external_process` 安全返回幂等跳过结果而不覆盖管理员或用户新状态），允许受保护交互与异步外部过程在乐观锁/围栏约束下安全协同更新同一实体字段。
3. **Perceus 零环 `PostCommitContext`、内部交互可见性、多 Topic `ManagedWorker` 与事务级批次审计**：
   - 在 `PostCommitContext` 上通过调用栈临时借用提供 `pctx.dispatch(...)`、`pctx.dispatch_event_source(...)` 与 `pctx.erase_subject(...)`（`PostCommitContext` 仅在回调执行栈帧内持有借用，回调闭包本身零捕获 `Controller`/`ManagedRuntime`，从根源杜绝 Perceus 引用计数环）；同时支持在 `Interaction` 或 `ActionWriteContext` 标记同事务尾阶段自动执行 `erase_subject`（消除账号注销与 PII 擦除拆成两笔事务的崩溃窗口）。
   - 在 `@core.InteractionVisibility` 新增 `Internal`（仅允许框架内部 `_ScheduledTrigger_`、`ExternalProcess` 或显式系统内部调用凭证派发，普通外部 `dispatch` 直接以 `AdmissionDenied` Fail-Closed 拒绝，免除业务手写百行系统触发器防伪条件）；为 `_ScheduledTrigger_` 目标交互支持显式延期重排机制（如在触发器交互内更新 `due_at` 或返回延期信号时重置 `attempts = 0` 重新入队，绝不误计失败打入 `DeadLetter`）。
   - 导出强类型 `ExternalProcessCommand` 解析器与结构体（`attempt_fence` 支持精确 `Int64` 字符串/整数无损编解码）；升级 `OutboxEngine::claim_outbox_batch` 与 `reclaim_expired_leases` 支持 `topics : Array[String]?` 单条 SQL `WHERE topic IN (...)` 批量认领；在 `src/async_computations` 与顶层 `@axiom` 门面提供零引用环的 `ManagedWorker`（统一封装多 Topic Outbox 消费、ExternalProcess 执行与自动 `settle_external_process`、带 PG Advisory Lock 与 SQLite 互斥门控的 `_ScheduledTrigger_` 到期排空，以及未注册 Topic 闭合自检）。
   - 为 `EventPersistence::TransactionalAudit` 提供原生事务级批次审计回调注册接口（在事务提交前一次性向回调提供已认证调用上下文及本事务内各变更记录的首帧 `old_record` 与终帧 `record` 聚合视图，无需业务手写订阅全库实体的 `EventTrack` `Transform` 与按 `tx_id` 索引的闭包可变 `Map`）。

**价值判断**
- 准入与判定：全部新增代数原语、静态编译校验、迁移清单编码、无环 `PostCommitContext`（含 Perceus 压测验证）、`ManagedWorker` 多 Topic 单次 SQL 认领及批次审计钩子在 SQLite + PostgreSQL（`127.0.0.1:55439`）、`native` + `js`（`core` 含 `wasm-gc`）下 `100%` 通过先红后绿与负控测试，`bash scripts/ci.sh` 全绿。
- 外部付费上限：`USD 0`。

### Q-03 正文

**目标**　补齐基于已编译 `@core.Schema` 的零魔法名 JSON ↔ `SqlValue` 类型安全编解码与幂等结果重放，并在 `ERStorage` / `Controller` 落地跨实体无物理 `Relation` 半连接（`Exists`/`NotExists`）、单次批量 `KeyEquiJoin` 关联水合及向量距离分数投影（含 PostgreSQL `hnsw.iterative_scan` 支持），彻底消灭下游应用层的字段猜类型 Bug、千维向量回传重算与 `3N+1` 循环点查风暴。

**边界**　遵循「各项共同约定」，基于 `Q-01`、`Q-02` 已合入 `axiom-v2-1` 的基线演进。允许修改本 worktree 下 `src/**`（含 `src/core/`、`src/driver/`、`src/storage/`、`src/runtime/`、`src/computations/`、`src/async_computations/`、`src/migration/` 与根包 `src/`）、`scripts/`、`README.mbt.md` 及 `docs/axiom-v21-schema-codec-and-rich-read/`。

**验收约束**
1. **Schema 驱动确定性 JSON ↔ `SqlValue` 编解码与写交互幂等返回保留**：
   - 在 `src/core` / `src/storage` / `src/runtime`（并由 `@axiom` 重导出）提供基于 `@core.Schema` 的类型感知编解码器：`decode_interaction_payload_json`、`decode_entity_patch_json` 与 `encode_record_json`：严格依据 `PayloadItem` 与目标 `Entity` 的 `PropertyKind` 将 JSON 数值/字符串精确解码为 `SqlValue::Decimal(precision, scale)`、`SqlValue::Bool`、`SqlValue::Int`（拒绝非法精度或类型不匹配并返回结构化 `InvalidPayload`），编码输出时自动剥离 `FieldSensitivity::Secret` / `SecretPii` 字段并对超出 IEEE-754 安全整数范围（`|n| > 2^53 - 1`）的 `Int64` 或高精度 `Decimal` 提供无损编码选项。
   - 升级写交互 `DispatchResult` 与 `IdempotencySpec` 重放语义：当带 `IdempotencySpec` 的写交互命中 `AlreadySucceeded` 幂等重放时，`DispatchResult` 必须完整恢复首次成功提交时记录的变更记录摘要（`record_name`、`record_id` 及投影数据）与 `after_dispatch_context`，确保调用方无需额外外挂钩子即可从幂等重放结果中一致读取新建/更新记录 ID。
2. **跨实体 `Exists` / `NotExists` 半连接下推、向量距离投影与批量 `KeyEquiJoin` 关联水合**：
   - 在 `@core.BoolExp` 与 `@storage.MatchExp` 中新增无需预声明物理 `Relation` 的跨实体半连接/反连接谓词 `Exists(target_entity~, join_pairs~, filter~)` 与 `NotExists(target_entity~, join_pairs~, filter~)`（并完整闭合 `computations`、`async_computations`、`migration` 等全子包模式匹配与编译分析）：在 SQLite 与 PostgreSQL 上统一编译为单条参数化 `EXISTS (SELECT 1 FROM ... WHERE ...)` / `NOT EXISTS (...)` SQL 子查询（支持嵌套 `HierarchyMatch` 递归 CTE 与复合过滤条件，并在 `Schema::compile` Pass 5 自动为 `join_pairs` 目标列合成缺失二级索引）。
   - 升级向量距离查询（`OrderBy::distance`）：支持在 `GetQueryOptions` / `ERStorage::find` / `find_page` 中将 SQL 计算出的向量距离值投影到返回 `Record` 的指定虚拟字段（如 `include_distance_as : String?`），无需读取庞大的原始向量列即可直接获得精确距离得分；并在 PostgreSQL 查询选项中支持开启 `pgvector` 迭代式过滤图扫描（`SET LOCAL hnsw.iterative_scan = 'relaxed_order'`；SQLite 保持既有 `OrderBy::distance -> StorageError::Unsupported` 契约并安全忽略 `iterative_scan` 选项），消除 PostgreSQL 带过滤条件时的 Post-filtering 召回悬崖。
   - 新增基于 `KeyEquiJoin` 的跨实体批量关联水合查询 API（如 `Controller::hydrate_lookups` / `ERStorage::hydrate_equi_joins`：给定一批主记录与若干 `(target_entity, join_pairs, fields, filter?)` 规格，每个目标实体仅执行 **1 条** 去重 `IN (...)` 参数化查询并将关联摘要装配返回），将应用层对 $N$ 个候选逐条查 $K$ 张跨模块表的 $K \cdot N$ 次串行 SQL 压缩为常数 $K$ 次批量 SQL。
   - 更新顶层 `@axiom` 门面导出与 `README.mbt.md` `mbt check` 可执行示例，完整展示 Axiom v2.1 新增原语，全仓通过 `bash scripts/ci.sh`（`native` + `js` + `core wasm-gc`，SQLite + PostgreSQL `55439`）。

**价值判断**
- 准入与判定：Schema 编解码（含 `Decimal` / `Bool` / 超 `2^53` `Int64` / `@secret` 剥离 / 幂等重放非空 `mutations`）、`Exists`/`NotExists` SQL 集合下推（验证 SQL 语句数与索引推导，严禁退化为内存全表过滤）与 `hydrate_lookups` 常数级查询次数均须在 SQLite + PostgreSQL（`127.0.0.1:55439`）、`native` + `js` 下 `100%` 实证全绿；向量距离虚拟列投影（`include_distance_as`）与 `hnsw.iterative_scan` 须在真实 PostgreSQL（`127.0.0.1:55439` 启用 `vector` 扩展，`native` + `js`）上 `100%` 实证全绿（SQLite 验证既有 `Unsupported` 契约与选项安全忽略不退化）；`bash scripts/ci.sh` 退出 `0`。
- 外部付费上限：`USD 0`。
