# 第 30 圈验收者的独立裁定（M-03 第 (4) 步首批校准，6 行）

验收者：Claude Opus 5.5 high，新起。

## 0. 读了什么、读序

- **人口行。** 无归类视图由 `regen.sh 49bba66 <dir>` 生成（`49bba66` 是提案提交 `efaedaa` 的父提交，即设计契约 1 C 类结构条件里的 `<步提交>^`）。它与 `regen.sh 7a7b9b8` 的视图逐字节相同，不含「归类」「依据」两栏。
- **已锁定行与附录 H。** HX-078、HX-080 的锁定归类与依据、附录 H 中相关行的处置与裁定步，读的是 `git show 7a7b9b8:docs/write-surface-closure/population.md`，即工作者开工之前的版本。
- **源码。** 读的是干净克隆 `2e60d8c` 的 `src/`。它与 `7a7b9b8`、`49bba66` 相同：`git diff --stat 7a7b9b8 49bba66 -- src README.mbt.md` 为空。下文的 `文件:行` 都取自这棵树。
- **写下本文件之前没有读：**
  - `49bba66` 上 `population.md` 这 6 行的归类与依据；
  - `evidence/cycle-30/` 下工作者的 `02`、`03`、`premises.*`、`positions.*`。
- **读序偏离。** 读文件工具返回了整份验收记录，所以在建立判据时，提案段也一并读到了，与第 12–20 圈记下的偏离同因。提案里没有任何一行的归类、处置或依据，但有三处会锚定：
  - 第 4 条：本批 4 行变为「不再裁定」，2 行变为「M-04 末」（1 行由规则 L2，1 行由显式清单）；
  - 第 5 条：「裁定与暂定类别不同的行：无」；
  - 提交 `49bba66` 的标题与正文：「scheduler-run computation writes … no premise」「dispatch-context and blob-store constructor routes」。
  下文每条结论都附自己读到的源码位置；对能争议的行，写出被否的另一种结论和排除它的源码事实。

## 1. 先核对：本提交上已落地的存储一侧关闭

- `src/storage/pkg.generated.mbti` 中带 `@kernel.Cap` 的 `ERStorage` 方法共 46 个：SW 的 44 个写方法，加 `blob_store`、`ensure_blob_store` 两个访问器（HX-118、HX-119）。
- 不带能力参数的 `ERStorage` 方法有：读方法、`compile_find_sql`、`setup`、`new`、`with_blob_store`、`read_external_blob`、`entity_creation_order`、`eval_local_match_exp_bool`。
- `set_blob_store` 在九份 `.mbti` 中检索为 0（HX-126 删除）。

## 2. 句柄的消费者：本提交上接受调用方给的 `ERStorage`、自身不带能力参数、经它写入的公开函数

在九份 `.mbti` 里检索参数中含 `ERStorage`、不含 `kernel.Cap` 的非 `ERStorage::` 方法，得到下面这些：

| 公开函数 | `.mbti` | 经句柄写入 | 人口行与附录 H（`7a7b9b8`） |
|---|---|---|---|
| `ComputationContext::new(storage~, tx~, …, active_owner?)` | `src/runtime/pkg.generated.mbti:236` | 属主由调用方给（`src/runtime/protocol.mbt:138`–`:143`）；之后 `create_owned_entity` 只校验 `active_owner`，然后经 `insert_entity_row_in_tx` 写入（`:621`–`:635`），`set_owned_global_value` 在内核里铸造能力（`:613`） | HX-052，锁定「内核跨包管道」，加闸（D-04），M-04 |
| `Scheduler::initialize_all*`、`Scheduler::propagate*` | `src/runtime/pkg.generated.mbti:705`、`:706`、`:711`、`:712` | 用 `Scheduler::new(handles)` 自带的 handle（`:709`），以 handle 自报的目标定属主，再运行它的写 | TR-165–TR-168，加闸（D-04 已知成员），M-04 末 |
| `ScopedSequenceHandle::reserve_sequence_range(Self, ERStorage, driver, …)` | `src/computations/pkg.generated.mbti:222` | 内部用调用方的 driver 开事务，以调用方的 `ERStorage` 调 `ComputationContext::new`（`src/computations/scoped_sequence.mbt:2286`–`:2330`），写计数用的全局键；handle 由公开的 `ScopedSequenceHandle::new` 自建（`pkg.generated.mbti:221`） | TR-071，暂定「由声明驱动的框架写」，M-04 末 |
| `trait RuntimeHook::on_setup` 等开放 trait 方法 | `src/runtime/pkg.generated.mbti:862`、`:906`、`:917`、`:918` | 方法参数是交出位置，不是消费者 | HX-078 等 |

`AsyncCleanupHookContext` 是 `pub(all)`，带公开字段 `storage`（`src/async_computations/pkg.generated.mbti:53`–`:55`）。它是一个数据容器，本身没有写方法，不是消费者；它的交出由 HX-001 成行。

**结论。** 在本提交上，模块之外的代码只要拿到一个 `ERStorage`，就仍可经上表前三项写入：
- 用 `ComputationContext::new` 自选属主，再调 `create_owned_entity`，写的是任意事实实体；
- 拿到句柄的途径有：HX-080 的 `ERStorage::new` 加应用自带的 driver，或 HX-078 一类钩子参数里内核自己的存储。
这三项的关闭都在 M-04（D-04；TR-071 的归类也在 M-04 末）。

## 3. 六行的独立裁定

### HX-080 `ERStorage::new`

- **归类：** 本项关闭（处置：保留）。与锁定的相同。
- **前提在本提交上尚未全部成立，裁定步应为 M-04 末。**
- **锁定依据所列的前提，在本提交上都已成立：**
  - SW-001–SW-044 加闸（第 1 节，44 个写方法带能力参数）；
  - HX-118、HX-119 加闸（同上）；
  - HX-126 删除（同上）。
- **锁定依据没有列、本提交上不成立的前提。** 依据说「交出的写由 SW-001–SW-044 的加闸消除，不剩写」，在本提交上不成立：经第 2 节前三项，这个句柄仍能写基础事实。例如 `ComputationContext::new(storage~, tx~, active_owner=Some(Entity("X")))` 之后调 `create_owned_entity("X", …)`，写的是事实实体 X。
- **还要加的前提：**
  - HX-052 加闸；
  - TR-165–TR-168 加闸；
  - TR-071 的归类考虑到调用方自带的 `ERStorage`。
  三者都在 M-04。按契约 1 C 类「每行取它的前提全部成立的最早一个裁定步」，本行的裁定步是 M-04 末。
- **被否的另一种结论：** 在 M-03 末按锁定依据锁定。被否的理由是上一条的写路径。它是读码得出的，没有运行；`ComputationContext::new` 自选属主的同类路径，已有修复前攻击成功的运行记录（设计契约 1 A 类第 (5) 段，F-10）。
- **写集：** 保留类中「本项关闭（保留）」一种不写写集；它交出的写由前提行消除。

### HX-078 `trait SetupAcceptanceHook::before_setup`

- **归类：** 范围外并已登记。与锁定的相同。
- **前提在本提交上尚未全部成立，裁定步应为 M-04 末。**
- **依据：**
  - 方法参数交出 `ERStorage` 与 `&DatabaseDriver`（`src/runtime/pkg.generated.mbti:917`）。
  - 内核传进来的是它自己的存储和 driver（`src/runtime/controller.mbt:2091`：`shook.before_setup(self.schema, self.storage, self.driver, mode)`）。
  - 开放 trait 的方法参数属 P-4 (c)，按 P-4 结论另立任务。driver 一侧的原始 SQL 登记为 OOS-03。
- **补充结论三的条件。** 补充结论三要求的是「模块之外的钩子不能再用它写」。这一条要以句柄只剩读与建表为前提，与 HX-080 相同。本提交上已成立的部分：SW 加闸、HX-118 与 HX-119 加闸、HX-126 删除。不成立的部分：第 2 节前三项。这里的路径用的是内核自己的存储，后果是写入应用的实际库。
- **被否的另一种结论：** 只凭 P-4 (c)「范围外」就在 M-03 末锁定，不看句柄。被否的理由：锁定依据本身写了「D-03 落地后经这个句柄只剩读与建表」，这是一句带前提的事实陈述，在本提交上不成立。

### HX-120 `InMemoryBlobStore::new`

- **归类：** 范围外并已登记，即 OOS-12。不带前提，本步锁定。
- **依据：**
  - `src/storage/blob_store.mbt:373`–`:381`：每次调用新建一个实例，`blobs` 是实例自己的私有 `Map`，`puts` 是计数；没有任何跨实例共享的状态。
  - 它的 `put`、`delete`（`:402`–`:424`）只改动这个实例。
  - 内核自己创建的存储在 `src/storage/er_storage.mbt:39` 与 `blob_store.mbt:481` 新建，留在 `ERStorage.blob_store` 里，模块之外只能经加闸的访问器拿到（HX-116、HX-118、HX-119）。所以 `InMemoryBlobStore::new` 返回的对象，从来不是内核持有的那个实例。
  - 应用把自己新建的实例经 `Controller::new(blob_store~)`、`ERStorage::new(blob_store~)` 或 `with_blob_store` 传入之后，仍持有引用，可以直接 `put` 或 `delete`。这正是 OOS-12 登记的情形：应用自己构造并传入的存储，与 OOS-05 同理。
- **被否的两种结论：**
  - 「本项关闭」：D-16 关闭的是经内核对象转手交出的存储，本符号不交出内核对象；
  - 「由声明驱动的框架写」：它的写不由任何声明决定。

### TR-001 `ManagedRuntime::setup`

- **归类：** 由声明驱动的框架写。不带前提。
- **转发行。** 本行没有自己的写：`src/facade.mbt:699`–`:709` 只按参数转给 `Controller::setup`（TR-129）或 `Controller::setup_with_mode`（TR-128）。按设计契约 1 C 类「转发行」，它的归类引被转发行，取两者中较晚的裁定步。TR-128、TR-129 在附录 H 都是 M-03 末，本批没有它们。
- **我对被转发行所做写的裁定**（`src/runtime/controller.mbt:2079`–`:2127` 与 `:2133`–`:2160`）：
  - (a) `ERStorage::setup` 按 schema 建表，是 DDL（SN-007，D-18 末句）；
  - (b) 已登记的 `RuntimeHook::on_setup`、`AsyncTaskLifecycleHook::on_setup`：内核自带引擎的是建表。应用自带钩子拿到句柄，属 P-4 (c)，经句柄的写按 HX-078 一行处理；
  - (c) 在同一事务里调 `Scheduler::initialize_all_with_async_hooks`（`:2112`–`:2122`、`:2149`–`:2159`），算已注册计算的初值。这些写落在计算族各行（TR-145–TR-162 等，M-04 末）。这与已锁定的 TR-164 对它驱动的 `propagate_with_async_hooks` 的处理相同，不作为本行的前提；
  - (d) 设置钩子的 `before_setup`、`after_setup`，即 HX-078 一类。
- **调用方能给的**只有 `mode` 与 `ignore_unsupported_index_methods`，都不选择写入对象。
- **声明：** schema 的实体、关系、属性与索引（DDL），计算绑定（初值），内核引擎自己的框架表。
- **写集：** 按存储方法实际写入的对象写。
  - (a) 是 schema 实体与关系的表结构；
  - (c) 是各计算声明目标上的初值写，经 `ComputationContext` 各行。
- **需要验收核对的点：** 被转发行 TR-128、TR-129 没有在本批裁定。转发行的裁定若写成「不再裁定」，它所引的归类要等那两行裁定之后才有依据。

### TR-113 `ActionWriteContext::create_fact`

- **归类：** 交互之内的写（第 2、3 项；P-14 (i)）。不带前提。
- **依据：**
  - `ActionWriteContext` 是 `pub struct`，没有公开构造函数（`src/runtime/pkg.generated.mbti:72`–`:99`）。
  - 非测试代码中唯一的构造点是 `src/runtime/controller.mbt:3422`，位于 `Controller::execute_dispatch_attempt_in_tx_inner`（`:3209` 起）。这是派发事务内部，在准入之后，交给该交互经 `register_action` 注册的处理器（`:3420`–`:3424`）。
  - 写入时先过 `DerivedFieldGuard::check_action_create`（`:514`），再在派发事务里 `insert_entity_row_in_tx`（`:519`），事件进入该事务的传播。
  - 写入对象由处理器选，这正是第 2 项要用写集声明去约束的；本任务按 P-14 (i) 不改它的形态。

### TR-142 `PostCommitContext::dispatch`

- **归类：** 交互之内的写。不带前提。
- **依据：**
  - `src/runtime/post_commit.mbt:370`–`:393` 只有深度检查，然后调 `Controller::dispatch_with_post_commit_depth`（`src/runtime/controller.mbt:3862`）。这正是 `Controller::dispatch`（`:3847`–`:3859`）所走的私有路径：
    - 查找已声明的交互（`:3875`），找不到就报 `UnknownInteraction`；
    - 内部可见性的闸（`:3879`）；
    - 载荷校验（`:3880`）；
    - 按计划执行。
  - 本行没有自己的写，所写的就是被派发交互的写。它转给的是私有函数，不是人口里的另一行，所以不按转发行移动，与设计「有自己的写的派发类行」一条一致。
  - `PostCommitContext` 是 `pub struct`，唯一的构造点是 `src/runtime/post_commit.mbt:687`，在提交后回调执行时由内核构造。

## 4. 汇总

| 行 | 归类 | 前提 | 裁定步 |
|---|---|---|---|
| HX-080 | 本项关闭（处置：保留） | 有；HX-052、TR-165–TR-168、TR-071 在本提交上未落地 | M-04 末 |
| HX-078 | 范围外并已登记（P-4 (c)，OOS-03） | 有；同上 | M-04 末 |
| HX-120 | 范围外并已登记（OOS-12） | 无 | 本步锁定 |
| TR-001 | 由声明驱动的框架写（转发 TR-128、TR-129） | 无 | 本步；但被转发行未裁定，见上文 |
| TR-113 | 交互之内的写 | 无 | 本步锁定 |
| TR-142 | 交互之内的写 | 无 | 本步锁定 |

未知 0。
