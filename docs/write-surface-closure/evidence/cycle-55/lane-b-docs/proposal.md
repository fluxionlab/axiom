# 第 55 圈 B 路 · M-07 第 (1) 步：文档同步与升级说明

产品代码的基准是 M4 = `3292a25a`，对照的旧版是 `main` = `e225a675`；第 1 到 7 节写成时（`acbb803d`），本分支的 `src/` 与 M4 相同；第 4.1 节的注释随后在 `cbe999ba` 改了，见第 8 节。

## 1. 怎样列的

| 文件 | 命令 | 内容 |
|---|---|---|
| `interface-diff.tsv` | `python3 interface.py diff e225a675 3292a25a` | 8 个公开包 `.mbti` 的差异，242 行 |
| `doc-symbols.tsv` | `python3 interface.py docs e225a675 3292a25a README.mbt.md AGENTS.md docs/agent-project-profile.md docs/architecture/*.md` | 7 份文档提到的公开符号，与两边对照 |
| `interface-map.tsv` | `python3 interface-map.py` | 差异的每一行落在升级说明的哪一节 |
| 没有存 | `python3 public-doc-comments.py` | 公开声明的文档注释，1178 条，第 4 节读的就是它 |
| `check-docs.txt` | `bash check-docs.sh <克隆>` | README 的文档测试，升级说明的代码与 SQL，两个目标的接口文件 |

- `interface.py` 不比较 `#derive` 与 trait 方法默认实现的标记，这两样从 `git diff` 直接看过，没有另外的变化。`src/internal/*` 与 `src/write_model_prototype` 不在内：前者应用不能导入，后者 REQ-10 不动。
- `doc-symbols.tsv` 按名字匹配，标成 `CHANGED` 的多数是普通的词（`id`、`name`、`new`）；逐条看过上下文，真正提到变了的符号的，都在下一节。
- 自然语言里把关闭的写面写成契约的句子，靠通读 7 份文档找，没有命令能列全。

## 2. 逐处处置

改了的：

| 位置 | 改了什么 | 依据 |
|---|---|---|
| `README.mbt.md` 第 7 节「Record IDs」 | 去掉 `Controller::create_fact` 与 `ERStorage::create*` | 前者已删，后者带 `Cap` |
| `docs/agent-project-profile.md` 2.1 第 3 条 | 写明读方法公开、写方法带 `@kernel.Cap` | `src/storage/pkg.generated.mbti` |
| 同上 2.1 第 5 条 | 加一条「事实的写入入口」 | `src/runtime/write_authorization.mbt`、`src/runtime/pkg.generated.mbti` |
| 同上第 4 节 | 表里加两个内部包；规则里加能力参数一条 | `src/internal/*/pkg.generated.mbti`、各 `moon.pkg` |
| `docs/architecture/axiom-v2-architectural-decisions.md` 方向二第 2 条 | 补「一个存储列只有一个声明的属主」，含关系的外键列；共管的特例原写「唯一」，补上定时触发器 | `src/core/compile.mbt` 的 `check_column_owners`、`expand_derived_field_owners`、`relation_foreign_key` |
| `docs/architecture/compiler-backward-inference-and-annotations.md` Pass 6 | 加一条：有动作处理器时所需的级别，业务事务里不够时拒绝 | `Controller::dispatch_static_isolation`、`BusinessTransactionScope::dispatch` |

提到了而没有改的：

| 位置 | 为什么不改 |
|---|---|
| `README.mbt.md` 其余 | 本任务里已改过一轮；提到的符号都在，说法与 M4 相符 |
| `docs/agent-project-profile.md` 与 `AGENTS.md` 的 `run_in_business_transaction`、`rerun_*`、`settle_external_process` | 还在，说法仍对 |
| `AGENTS.md` | 没有提到已删或带能力参数的符号，也没有把关闭的写面写成契约。「immutable MoonBit values」一条说的是应当怎样，与 OOS-09 的现状不符，见第 5 节 |
| 画像「7 个活跃子包」 | `src/write_model_prototype` 没有算进去，是已登记的 OOS-07 |
| `docs/architecture/axiom-v2-post-refactor-audit.md`、`interaqt-mesh-practice-review.md` | 对旧代码的审计与已结的需求，是历史 |

`notify_pii_erasure_hooks_in_tx`：没有现行文档教人用它。本任务之外提到它的，都是旧任务的记录，不改：

- `docs/axiom-honoured-declarations/evidence/cycle-12/gates-a7e4064.txt`
- `docs/axiom-v2-outbox-timers-and-external-process/` 的设计与评审记录
- `docs/axiom-v2-storage-sql-pushdown/` 的设计与它的快照

## 3. 接口差异到升级说明

逐行在 `interface-map.tsv`；`interface-map.py` 遇到没有归处的行、没有用到的规则、说明里没有的节都会失败。

| 升级说明的节 | 行数 |
|---|---|
| 1.1 计算的内部状态 | 1 |
| 2 直接写库的代码 | 94 |
| 3 业务事务与动作 | 2 |
| 5.1 登记 | 17 |
| 5.2 交回结果与写入 | 7 |
| 5.3 计算自己的状态 | 25 |
| 5.4 计时器 | 12 |
| 5.6 表名、列名与计算图 | 3 |
| 6 引擎、钩子与后台进程 | 9 |
| 9 大对象与擦除 | 13 |
| 10 新增、可以不管的 | 48 |
| 对应用没有影响（带能力参数的新方法，与只有内核调用的两个） | 11 |

要应用做事而说明里没有逐个写名字的有 13 行（`interface-map.unnamed.txt`），都由所在一行的概括包住，例如 `StorageTransactionScope` 的读方法。

行为的变化取自账本里提到「升级说明」的各条、三份提案的有关节，与 OOS-26 引到的第 52 至 54 圈各份提案，写之前对过 M4 的代码。与原来说法不同的两处：

- 账本 N-186 (2) 说有计算的库都会多一张计时器表。只有迁移与经 `MigrationSetupHook` 的建库如此；不经它的 `setup` 只在挂了计时器引擎时才建（`check-docs.txt` 用的测试先撞上了这一点）。
- `lane-b-table-map/proposal.md` 第 7 节说改用 `Scheduler::initialize_all`、`propagate`。这两个与 `Scheduler` 的构造都带能力参数，应用同样调不到；说明里写的是经 `setup` 与 `dispatch`。

## 4. 只列出、没有改的

### 4.1 `src/` 里的公开接口文档注释

| 位置 | 现在的话 | 建议改成 |
|---|---|---|
| `src/runtime/controller.mbt:468` `ActionWriteContext` | Enforces `DerivedFieldGuard` on every fact and relation mutation. | Enforces `DerivedFieldGuard` on every fact and relation mutation except `atomic_increment` and `atomic_compare_and_set`. |
| `src/runtime/controller.mbt:1001`、`:1036` 两个原子写 | Atomically increments / compares and sets … | 各加一句：It does not ask `DerivedFieldGuard`, and records no event: computations that read the target do not follow. |
| `src/runtime/controller.mbt:1532` `effective_update_old_record_policy` | any imperatively registered `ComputationHandle` (`register_computation`) | any handle registered with `register_computation` or `register_declared_computation` |
| `src/runtime/protocol.mbt:2160` `registered_handles` | Returns a copy of directly registered handles. | Returns a copy of the list of handles registered directly or offered through `register_declared_handle`. |
| `src/runtime/protocol.mbt:2271` `RuntimeHook` 第一阶段 | Returned events trigger a single non-reentrant propagation wave (never re-invoking Phase 1). | 限定为派发与事件源派发；另加：Where an engine settles a process or fires a trigger, Phase 1 runs again for the events of the wave before, up to `max_chain_depth` times. |
| `src/async_computations/external_process.mbt:1111` `after_propagation_before_finalize` | returns the controlled `Update` events for a single non-reentrant propagation wave | returns the controlled `Update` events, which are propagated next（几轮由调用的一方定，见上一行） |
| `src/core/property.mbt` `DefaultValueSpec::NowMs` | The storage layer has no clock: a row inserted by calling `ERStorage` directly does not receive it. | 去掉后半句：应用已不能经 `ERStorage` 建行。改为 The storage layer has no clock; the runtime resolves it before every insert. |
| `src/runtime/scheduler.mbt:1207` `last_routed_candidate_count` | the most recent `propagate` / `propagate_with_async_hooks` execution | the most recent propagation |
| `src/runtime/async_hook.mbt:2` `AsyncTaskLifecycleHook` | Purely additive … strictly backward-compatible across parallel worktrees. | 去掉 so existing … 一句；加：An application attaches an `AsyncComputationEngine` with its `attach`, not here. |
| `src/runtime/protocol.mbt:710` `ComputationContext::schema` | the immutable compiled `Schema` | the compiled `Schema` the kernel goes by. It is the kernel's own: do not change the arrays in it. |
| `src/core/schema.mbt:2`、`:37`、`:68`，`src/core/plan.mbt:120`，与三个引擎的 `new`：`src/async_computations/outbox.mbt:108`、`scheduled_trigger.mbt:177`、`external_process.mbt:454` | Immutable validated container … / Immutable, strictly acyclic … / bound to an immutable compiled `Schema` | 同上，写明其中的数组仍能改、不要改；OOS-09 做完之后再写 Immutable |

`src/runtime/compliance.mbt:1283`、`retention.mbt:230` 提到 `propagate_with_async_hooks`，它们注释的是包内函数，名字也还在，不改。带 `Cap` 的方法多数没有在注释里说应用调用不到；签名已经说明，没有逐个列。

### 4.2 设计文档

| 位置 | 现在的话 | 建议改成 |
|---|---|---|
| D-03，`write-surface-closure.md:82` | 写方法加闸之后，句柄只剩读与建表，从哪里拿到都无害，构造函数加闸不再增加保护。 | 写方法加闸之后，经句柄的方法只能读与建表，构造函数加闸不再增加保护。句柄交出的可变值要另外关：`table_map` 已收回，应用得不到内核正在用的映射（N-235 (3)）；`schema` 仍是内核在用的那一份，改它能改变内核写什么，归 OOS-09。 |
| D-11 (iv)，`:109` 起 | 一个物理列只有一条声明拥有，点名写它的声明在编译期核对 …「两条绑定拥有同一个物理列。合并实体与它的输入（含多层合并）、视图与它的基表、同一基表上的两个视图，都算同一列。」 | 在「都算同一列」之后加：关系存成外键时，外键列的属主是这条关系；由计算产出的关系不与别的声明共用它。状态机与外部过程、定时触发器的共管是仅有的例外，围栏列没有例外。「同一列」按逻辑名认定，不同的逻辑名得出同一个物理名归 OOS-24（N-118 (1)）。 |
| D-11 (iv)，「要成立的性质」 | 编译接受的声明，它点名的列在运行期都写得进去。 | 编译接受的声明，它点名的列在运行期不会被授权规则拒绝。写语句自己的失败（例如宿主是合并实体的输入时，`ON CONFLICT` 与唯一约束不匹配）不在内，归 OOS-30 (4)（N-108 (4)）。 |
| D-19 的 P1，或「回测」末尾 | （没有写） | 加一条：**验证限度。** P1 与 P2 都拦不住「先写后问」：停止点里规则在写之后才被调用时，P1 仍报 0；P2 的探针也全过（反例 V3），原因应是被拒的写随保存点退回了，这一句是读码推断，没有另做探针。这一点靠读码：M4 上现有的停止点都读过，都是先问后写（N-263 (4)）。改动停止点的步要再读一遍次序。 |
| D-11 (ii)，`:101` 一带 | `Scheduler` 的公开方法 8 个 … 这 4 个都接收存储句柄与事务 | 只改数目：M4 上带 `_with_async_hooks` 的两个已收为包内函数，构造两个与 `initialize_all`、`propagate` 都带能力参数。 |

## 5. 查出的问题

1. `new_managed_controller` 只在 schema 声明了触发器、外部过程或 `RealTime` 时挂计时器引擎。只有自定义计算设计时器时，计时器悄悄丢掉。这是 OOS-51 的一种常见走法，已写进升级说明的限度一节，建议补进 OOS-51。
2. `AGENTS.md` 第 3 条与 `src/core` 的注释说 schema 的值是不可变的，M4 上不成立（OOS-09）。没有改 `AGENTS.md`，因为它写的是要求。
3. `RuntimeHook` 的注释与引擎一路的行为不符（4.1 第 5 行），`main` 上就这样。

## 6. 验证

- README 的 7 个文档测试，native 与 js 都通过，不需要 PostgreSQL。
- 升级说明里现在的写法都编译得过；交互的一段、查旧键与旧计时器的两句 SQL、见到旧键时的拒绝，在 SQLite 上、native 与 js 都跑过（`upgrade_notes_check_test.mbt.txt`、`check-docs.txt`）。
- `moon info` 在 native 与 js 上都不改变已提交的接口文件。

## 7. 没有验证的

- 两句 SQL 没有在 PostgreSQL 上跑：容器停着。用到的只有 `substr`、比较与带引号的标识符。
- 把旧库升上来的整个过程没有走过，包括改写旧键；说明里写明了没有工具。各种状态改写键之后，值的格式是否仍读得懂，没有逐种核对。
- 旧版的状态键必须以 `__axiom_` 开头，自定义计算的工厂按 `name` 查找，都是读码，没有跑。
- 行为变化各条靠读码与账本、台账里已有的证据，没有逐条另跑。第 11 节的后果表照 `lane-c-survey/survey.md` 第 3 节，没有重跑。
- 性能的数字照 `lane-b-half-write/proposal.md` 第 6 节。

## 8. 公开接口的文档注释（`cbe999ba`，N-275 (2)）

只动注释，16 个文件，单独一个提交。

### 8.1 与 4.1 的建议不同的地方

| 位置 | 不同 | 依据 |
|---|---|---|
| `controller.mbt` 两个原子写 | 多写一句：同一动作里随后对同一行 `update_fact`，那次更新的事件把这次改动也带上。「不触发读它的计算」因此只对原子写自己说 | `atomic_baseline.mbt:112` `merge_tx_baseline_snapshots_into_events` |
| `protocol.mbt` `RuntimeHook` 第一阶段 | 不逐个列只走一轮的入口（派发、事件源派发，还有单独的主体擦除 `compliance.mbt:2229`），改为只说例外。上限的意思写准：走满 `max_chain_depth` 轮之后仍交回事件，事务失败；不是到数就停 | `controller.mbt` `propagate_mutations_with_phase1_in_tx` |
| `property.mbt` `NowMs` | 写成 The storage layer has no clock, so the runtime resolves it before the insert. 前文已有「运行期的每次插入都解析它」 | `row_insert.mbt` |
| `external_process.mbt` 第一阶段 | 写明由调用的一方接着传播 | 同第二行 |
| `core/schema.mbt` `Schema` | 说明写在类型上：内核用的就是给它的这一份，不是副本；没有东西拦着改；它与编译它的各声明共用数组，两处都不要改 | `core/compile.mbt` 只另建最外一层数组，声明原样放入；`ERStorage::new`、`EngineSchema::new` 都不复制 |

4.1 其余各行照建议改，个别字句按上下文调整。

### 8.2 4.1 没有列、这次一并改的

| 位置 | 原来的问题 |
|---|---|
| `scheduler.mbt` `last_routed_computation_ids` | 点名带能力参数的 `propagate`，与它前面一条同类 |
| `controller.mbt` `compute_dynamic_full_old_record_entities`（私有） | 与 `effective_update_old_record_policy` 同一处不准：只提 `register_computation` |
| `storage/types.mbt` `UpdateOldRecordPolicy` | 说默认值是为「低层存储的调用者」留的，应用已不能调用这些写方法；改为说明它是哪两个方法的默认值 |
| `core` 的 `Entity`、`Relation`、`Property`、`Interaction`、`RealDictionary` | 写着 Immutable，而编译出的 `Schema` 与它们共用其中的数组；改为说明不要改 |
| `migration/manifest.mbt` `build_migration_manifest` | an immutable `@core.Schema`，去掉 immutable |

### 8.3 同类的核对

`comments-naming-closed.py` 从 `interface-diff.tsv` 取已删除与带能力参数的符号，在非测试源码的注释里找名字；改之前的输出在 `comments-naming-closed.txt`，152 行，其中公开声明的文档注释 107 行。已改为包内的公开符号在差异里也是「已删除」。逐行看过，写得像应用能调用的都已在 8.1、8.2 或 4.1 里。其余是这几类，不改：

- 名字相同而指别的符号，它仍能调用，例如 `Controller::dispatch`、动作上下文的 `create_fact`、`RecordReader::count`、参数 `driver`；
- 带能力参数的函数互相提到，签名已经说明；
- 说明内核自己怎样做，例如 `KeyedProjectionHandle`、`maintain_entity_retention`、`CasUpdateOutcome`；
- `compliance.mbt`、`retention.mbt` 两处，理由见 4.1 末。

命令只按名字找，不点名的说法找不到。还写着 immutable 而没有改的：`compiler_passes.mbt` 的两处（注释的不是公开声明），以及不是内核正在用的 schema 的几种类型，例如 `EntityToTableMap`、`AsyncComputationDef`、`ComputationNode`。

### 8.4 检查（`check-comments.sh`、`check-comments.txt`）

- `only-comments.py acbb803d`：`src/` 的 475 个文件去掉注释之后逐字相同，测试与非 `.mbt` 文件也在内；16 个文件只有注释不同。
- 反对照：在克隆里把 `registered_handles` 的 `copy` 改成 `clear`，命令报出这一行并以 1 退出；还原后回到 0。
- `moon fmt --check`、两个目标的 `moon check --deny-warn` 与 `moon info` 都通过，16 份接口文件不变。

### 8.5 没有验证的

- 没有跑测试：代码逐字未变。
- 改成的话靠读码，没有为它们另写测试；其中「随后的 `update_fact` 把原子写也带上」与第一阶段的轮数，也只是读码。
- 声明的文本若连注释一起比较，这 16 个文件里的声明会显示为变了；判「声明逐字未变」时要先去掉注释。
