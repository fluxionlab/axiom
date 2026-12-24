# 第 32 圈验收者：独立裁定（M-03 第 (4) 步 A 批）

验收者 Claude Opus 5.5 high，新起。本文件写于读工作者的 `population.md`（`0443bcd` 上）、`derive-changes.txt` 与其余 `evidence/cycle-32/` 之前，单独提交。

## 0. 读入步骤所用的提交与偏离

- **第 1 步，取提交号。**
  - 提案提交 P = `2e6a340`（`git log --format=%h -n1 -- <验收记录>`）。
  - 按设计的命令，`Q` = `git log --format=%h -n2 -- population.md` 的第二行 = `8fc9285`，区间 `Q..P^` 只给出 `84f2d27`。本步有两个步提交都改了 `population.md`（`8fc9285`、`84f2d27`），`Q` 落在步提交上，命令漏掉了第一个步提交。改用逐提交的 `git diff --name-only <c>^ <c>` 取得：步提交是 `8fc9285`、`27e8281`、`84f2d27`、`0443bcd`；第一个步提交的父提交是 `de04ad1`（只改 `retro.md`）。
- **第 2 步，判据。** 本应从 `git show P^:<验收记录>` 读。实际先用读文件工具读了工作树里的验收记录（含第 32 圈工作者提案）。已核对：`0443bcd` 与 `2e6a340` 上的验收记录在「# 工作者提案」之前逐字相同，所以判据文本相同。
- **第 3 步，事实。** 无归类视图：`regen.sh 0443bcd <目录>`，只打开 `view.md`（生成器报告与文件逐字节相同、违反 0，这两行是脚本的标准输出）。已锁定行与附录 H：`de04ad1` 上的 `population.md`。源码：干净克隆 HEAD `1abedf2` 的 `src/`；`git diff --stat de04ad1 HEAD -- src README.mbt.md` 为空。
- **偏离（结构条件验收者一侧不成立）。** 写本文件之前：
  - 用读文件工具读了工作树里的验收记录，读到了第 32 圈工作者提案全文；
  - 运行过 `git log --oneline -8` 与 `git show --stat HEAD~5..HEAD`，显示了步提交与提案提交的标题（标题只写「M-03 第 (4) 步 A 批，行见 `population.md`」与提案提交的说明）。
  - 提案里会锚定的内容：HX-057 未裁定、作为偏离留出（主 agent 的回答）；第 6 节新组「合计 16」个判断；「已归类由 121 变为 144」。提案里没有任何一行的归类、处置或依据。
  - 按设计第 6 节「判断上限 20」回退条件 (iii)，这是按 20 送验收的步里第 1 次。

## 1. 裁定（位置取自 `de04ad1` 的 `src/`）

五类：本项关闭 / 交互之内的写（属第 2、3 项）/ 由声明驱动的框架写 / 内核跨包管道 / 范围外并已登记。

### 1.1 派发族

- **TR-131 `Controller::dispatch`：交互之内的写。** `src/runtime/controller.mbt:3847`–`:3859` 只以深度 0 调私有 `dispatch_with_post_commit_depth`；后者按名字查声明的交互，查不到报 `UnknownInteraction`（`:3875`–`:3878`），经可见性闸与载荷校验（`:3879`、`:3880`），按该交互的执行计划派发；处理器的写经 `ActionWriteContext`（TR-113–TR-121）。与已锁定的 TR-142 同一条路，入口行，不带前提；调度器替计算做的写归计算族的行（M-04 末），不是本行的前提（契约 1 C 类「前提随结论」入口行）。
- **TR-130 `Controller::dispatch_internal`：交互之内的写，转发行。** 方法体只有 `self.dispatch(interaction_name, ctx, options=options.with_internal_credential(credential))`（`src/runtime/controller.mbt:3814` 起），即转给公开的 TR-131，自身只多带一个内部凭据（放行 `Internal` 可见性的声明交互）。按「转发行」引 TR-131 的归类；两者同在 M-03 末。
- **TR-004 `ManagedRuntime::dispatch`、TR-005 `ManagedRuntime::dispatch_internal`：交互之内的写，转发行。** `src/facade.mbt:976`–`:983` 只有 `self.controller.dispatch(...)`（TR-131）；`:988`–`:1000` 只有 `self.controller.dispatch_internal(...)`（TR-130）。引被转发行的归类，同在 M-03 末。两行是孪生行。

### 1.2 事件源派发

- **TR-132 `Controller::dispatch_event_source`：由声明驱动的框架写。** `src/runtime/controller.mbt:4199`–`:4212` 以深度 0 调私有 `dispatch_event_source_with_post_commit_depth`（`:4214` 起）：按名字查声明的 `EventSource`，查不到报错（`:4224` 起）；`persist_event` 时由 `build_event_source_row_data`（`:4123` 起）只把载荷里属于 `es.entity_name` 映射列的键拷入（`:4163`），框架列由内核覆写（`:4166`–`:4192`），经 `derived_guard.check_write`（`:4255`），在派发事务里 `insert_entity_row_in_tx` 写一行到声明的实体（`:4407` 起）；幂等的认领与结束写派发幂等表（`:4361`、`:4492`），作用域由事件源的幂等声明给出。写集：声明的事件源实体的一行新行（附录 F `insert_entity_row_in_tx` 一行由声明决定的对象），列是该实体的映射列，取值来自调用方（P-1 口径 (a) 允许）。其余写经别的人口行：调度器传播（计算族）、`before_commit` 钩子（HX-075）、派发后回调、提交后阶段（HX-057）、留存（TR-164）。不经准入一点是 OOS-01。入口行，不带前提。
- **TR-143 `PostCommitContext::dispatch_event_source`：由声明驱动的框架写。** `src/runtime/post_commit.mbt:400` 起：深度到 16 报错，否则以深度加一调私有的同一函数（`:418`）。与 TR-132 同一条路，不是转发行（被调的是私有函数），与已锁定的 TR-142 对 TR-131 的处理同形。

### 1.3 主体擦除

- **TR-112 `Controller::erase_subject`：由声明驱动的框架写。** `src/runtime/compliance.mbt:2285` 起：校验两个参数非空，在可重试事务里调私有 `erase_subject_in_tx`（`:1305` 起），提交后回收大对象。写什么由 `plan.pii_bindings_for_subject(subject_kind)`（`:1336`）给出，即声明了 `@pii` 的实体、关系与列；派生视图跳过、事件折叠的按事实擦除（`:1351`–`:1440`）；`Erase` 按拓扑序删行，`Pseudonymize` 改列。另写主体的交互事件行与幂等行（报告字段 `interaction_events_erased`、`idempotency_rows_erased`），回收被擦列引用的大对象（`ExternalBlobRef` 声明）。调用方给的是主体种类、主体编号与模式，都只在声明的范围里选行。钩子的写经 HX-071、HX-072；传播归计算族。入口行，不带前提。
- **TR-144 `PostCommitContext::erase_subject`：由声明驱动的框架写，转发行。** `src/runtime/post_commit.mbt:429` 起：深度检查之后只有 `self.controller.erase_subject(subject_kind, subject_id, mode, options~)`（`:446`），即公开的 TR-112。引 TR-112 的归类，同在 M-03 末。

### 1.4 建立

- **TR-129 `Controller::setup`、TR-128 `Controller::setup_with_mode`：由声明驱动的框架写。** `src/runtime/controller.mbt:2079`–`:2127`、`:2133`–`:2160`。自身的写只有 `self.storage.setup(self.driver, …)`（`:2101`、`:2138`，SN-007，按 schema 声明建表、约束与索引，已锁定为由声明驱动的框架写）。其余三种写经别的人口行：`RuntimeHook`/`AsyncTaskLifecycleHook` 的 `on_setup`（HX-073、HX-062）、设置钩子（HX-078、HX-079）、在框架事务里 `Scheduler::initialize_all_with_async_hooks`（TR-165，计算族）。入口行，不带前提。两行除 `setup_with_mode` 多出设置钩子的分支与模式参数外方法体相同；`setup` 在有设置钩子时转给 `setup_with_mode(Default)`（`:2134`–`:2136`）。
- **TR-001 的条件锁定。** TR-001 的依据按这两行的方法体写成「由声明驱动的框架写」；上面的裁定一致，**条件解除**。

### 1.5 `ActionWriteContext` 的写方法

- **TR-114 `create_facts_batch`、TR-116 `delete_fact`、TR-117 `create_relation`、TR-118 `update_relation`、TR-119 `delete_relation`、TR-120 `atomic_increment`、TR-121 `atomic_compare_and_set`：交互之内的写（属第 2、3 项）。** 接收者与已锁定的 TR-113、TR-115 相同：只有私有字段，唯一构造点在派发尝试内，只交给经 HX-056 注册、按声明交互名取出的处理器。方法体都在派发事务 `self.tx` 上写（`src/runtime/controller.mbt:533` 起：`insert_entity_rows_in_tx`；`:621` 起 `delete_in_tx`；`:646` 起 `insert_relation_link_in_tx`；`:676` 起 `update_relation_by_id_in_tx`；`:704` 起 `delete_relation_in_tx`；`:911`、`:937` 起两个原子写）。前五个过派生字段守卫；两个原子写不过守卫、不驱动下游（OOS-08、OOS-10，按 P-9 归第 2 项），不改变归属。形态不在本项改动（P-14 (i)）。

### 1.6 开放 trait 方法（P-4 (c)）

- **HX-063 `AsyncTaskLifecycleHook::on_sync_output_produced`、HX-064 `on_async_scheduled`、HX-065 `on_mutations_propagated`、HX-071 `PiiErasureHook::on_erase_subject`、HX-072 `on_erase_subject_with_context`、HX-075 `RuntimeHook::before_commit`：范围外并已登记（OOS-03）。** `src/runtime/pkg.generated.mbti:861`–`:911`：六个方法交出的句柄只有 `&@driver.TransactionConn`；其余参数是字符串、`ComputationTarget`、`Json`、事件数组，以及 HX-072 的 `PiiErasureHookContext`（`pub(all) struct`，字段是主体、模式、快照与大对象描述符，`:593`–`:599`，不是句柄）。剩下的写是事务上的原始 SQL，属 OOS-03（P-4 (c) 另立任务），按「前提随结论」句柄行一条，只交出事务连接的行不带前提，裁定步不移动。

### 1.7 HX-057 `Controller::register_post_commit`

- 不裁定。事实：回调收到 `PostCommitContext`（`src/runtime/pkg.generated.mbti:423`、`:626`–`:646`），它到达写汇点的方法是 TR-142（已锁定，交互之内的写）、TR-143、TR-144（上文：由声明驱动的框架写），其余是读。按「只交出句柄、自身不到达写汇点的行」，剩下的写分属两类，而 C 类要求一行一类，现有条文没有给出取哪一类。这与工作者向主 agent 提问的前提相同，验收者独立确认这是判据缺口。同形的未裁定行：HX-087 `new_managed_controller`（交出的 `ManagedRuntime` 同时有 TR-004/TR-005 与 TR-001 两类写，附录 H M-06 末）。

## 2. 裁定步

- 本批 23 行都不带前提，入口行不随被引行移动；转发行 TR-004、TR-005、TR-130、TR-144 被转发行都在本批，取 M-03 末。
- 消费者名单（独立复跑）：九份 `.mbti` 中参数含 `ERStorage`、`AsyncCleanupHookContext`、`AsyncReturnContext`、不含 `@kernel.Cap` 的非 `ERStorage::` 函数共 8 个，去掉只在回调类型里出现这些类型的 `AsyncComputationDef::new`、`AsyncComputationEngine::cleanup_async_tasks`，剩 6 个：HX-052、TR-165–TR-168、TR-071，与设计一致。所以 HX-001、HX-062、HX-073、HX-079、HX-081 移到 M-04 末成立；TR-127 转给 TR-167（`src/runtime/controller.mbt:1775`），按「转发行」移到 M-04 末。

## 3. 判断数（按第 6 节 M-02 的计法，验收者的划分）

- 派发族：TR-131 1，TR-130 1，TR-004/TR-005 孪生 1 → 3。
- 事件源：TR-132 1，TR-143 1 → 2。
- 擦除：TR-112 1，TR-144 1 → 2。
- 建立：TR-128 1，TR-129 1 → 2（方法体有设置钩子分支之差，不按孪生计）。
- `ActionWriteContext`：共用条件 1，七行各按操作 1，其中 TR-120/TR-121 孪生 → 1 + 6 = 7（若 TR-114 与已锁定的 TR-113 视为孪生，仍各计）。
- 开放 trait：共用条件 1，六行逐行 1（参数逐行不同）；只看参数类型一项、逐行事实由命令给出时按孪生合计 → 2–7。
- 合计约 18–23，以工作者第 6 节写出的划分核对是否 ≤ 20。
