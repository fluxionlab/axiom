# 引擎登记时就知道控制器的声明；任务的目标只在引擎手里

C 路工作者，2026-12-23，第 55 圈，lane-d。起点 `4219524b`。

| 提交 | 内容 |
|---|---|
| `58ad8d39` | 第一组的红测试 |
| `dd623595` | 第一组的修复。在这个提交上有两个旧测试失败，下一个提交改掉 |
| `02903d6b` | 两个旧测试的断言反过来（主 agent 同意，N-158） |
| `0ca38c85` | 第一组：`on_setup` 只核对、不改结论；补一个测试 |
| `70a05b59` | 第二组的红测试 |
| `d558cda7` | 第二组的修复 |

# 一、引擎登记（N-156 卡片 1 与 OOS-47）

台账：`docs/escaped-defects/2026-12-23-engine-writes-by-another-schema.md`，在原条目里续写。证据在 `registration/`。

## 1. 结论

一个引擎不论用 `attach`、`register_hook`、`register_pii_erasure_hook` 登记，按什么次序，登记到一个还是两个控制器，建没建过库，对每个控制器只有两种结果：照那个控制器的声明写，或者拒绝并且什么都不写。卡片 1 与 OOS-47 都关上了。

控制器的两个钩子列表是私有的，只有 `register_hook` 与 `register_pii_erasure_hook` 往里放，没有别的入口会漏掉通知。

**不是登记的一种，仍会按别的声明写**：应用自己写的钩子登记在控制器 A，在它的 `before_commit` 里把事务交给一个引擎；引擎直接登记在声明不同的控制器 B；应用没有把 `on_registered` 转过去；并且 A 走的是没有第一阶段的提交。引擎只收到一个事务，看不出是 A 的。引擎没有登记过，或只是 `attach` 过，都会拒绝；有第一阶段的提交也会拒绝（`registration/told-probe.txt` 第 3 组）。应用自己的擦除钩子转调 `on_erase_subject` 时同理，这是读码，没有试。这时写的是应用自己：它手里有事务连接，本来就能写任何语句。没有改，见第四节第 2 条。

产品代码动了 `src/async_computations` 的四个文件，和 `src/runtime` 的两个 trait、两个登记方法。没有动 `controller.mbt` 的派发、`business_transaction.mbt`、`scheduler.mbt`。

## 2. 公开接口的变化

`src/runtime/pkg.generated.mbti` 多两行，别的接口文件不变，native 与 js 相同：

| trait | 新方法 | 谁调用 |
|---|---|---|
| `RuntimeHook` | `fn on_registered(Self, @core.Schema) -> Unit = _` | `Controller::register_hook`，在放进钩子列表之前 |
| `PiiErasureHook` | `fn on_registered(Self, @core.Schema) -> Unit = _` | `Controller::register_pii_erasure_hook`，同上 |

两个都有缺省实现，什么都不做，既有的实现者不用改。`population-additions.md` 补了 HX-198、HX-199，归类留空。

## 3. 做法

引擎的 `EngineSchema` 原来只有一个结论，既回答「登记处是不是同一份声明」，也回答「有没有交给过控制器」。现在分成两个：

| 结论 | 谁改它 | 谁看它 |
|---|---|---|
| `registered`：这个引擎对象登记到的控制器 | 只有登记（`on_registered`） | 只收到事务的钩子：`before_commit`、`on_erase_subject` |
| `given`：上面这些，加上 `attach` 过的控制器 | 登记与 `attach` | 没有控制器可看的 `fail_outbox` |

- 看得到控制器 schema 的钩子（`on_setup`、第一阶段、`on_schedule_timer`）仍与手里的那一份比较，另外要求引擎交给过控制器，并且没有登记到声明不同的控制器。
- 收控制器的方法（`drain_due_triggers`、`settle_external_process`、`ManagedWorker`）不变：每次与手里的控制器比较，不看上面两个结论。
- `attach` 照旧登记一个副本。副本登记时由控制器告诉它 schema，所以它只属于那个控制器。
- 结论一旦是「不同」就不再改变。
- `on_setup` 原来会改结论，现在只核对。否则应用直接调用它，就能替登记作答。

比较过的另一种做法是让登记方法向钩子要一个副本，这样直接登记到两个控制器也各自正确。没有采用（主 agent 定）：两边都拒绝是失败关闭，不值得让 trait 交出钩子对象。

## 4. `fail_outbox` 的放行条件，请核对

派发写「靠 `attach` 过放行」。我做成了：交给过控制器（`attach` 或登记），并且交给过的每个控制器声明都相同。钩子看的与 `fail_outbox` 看的已经是两个结论，`attach` 只改后一个；登记两个都改。没有只认 `attach`，是因为直接登记且声明相同的引擎同样核对过，而它在上一圈（登记之后由 `setup` 核对）就能调用 `fail_outbox`，只认 `attach` 会收回这个用法。要改成只认 `attach`，再加一个只由 `attach` 改的标记即可。

与只认 `attach` 相比，差别在三处：

| 引擎的经历 | 现在 | 只认 `attach` |
|---|---|---|
| 只直接登记过，声明相同 | 放行 | 拒绝 |
| `attach` 到声明相同的，又直接登记到声明不同的 | 拒绝，看不出条目是哪一边的 | 放行 |
| 哪里都没有登记，应用自己拿一份声明相同的 schema 调用 `on_registered` | 放行（`registration/told-probe.txt` 第 2 组） | 拒绝 |

先 `attach` 到声明不同的 B，再直接登记到声明相同的 A：A 的提交与擦除照常，`fail_outbox` 被拒绝，两种做法相同。

最后一种是应用自己作的保证。它不能替登记作答：引擎随后登记到声明不同的控制器，每次提交都被拒绝；拿着声明不同的 schema 调用，只会使引擎处处被拒绝（同一文件第 1 组）。

## 5. 行为变化（供升级说明用）

代替第 54 圈提案第 5 节的第 2、3 条，其余两条不变：

1. **直接登记、声明相同、没有调用 `on_setup`**：现在照常写。以前每次提交都被拒绝。
2. **同一个引擎对象直接登记到两个声明不同的控制器**：两边都拒绝，包括声明与引擎相同的那一边。报错说明要给每个控制器一个由它自己的 schema 建成的引擎，用 `attach` 登记。
3. **应用自己的钩子把调用转给一个引擎**：要把 `on_registered` 也转过去，否则引擎不知道自己登记在哪里，提交时拒绝，报错说没有核对过。
4. **`fail_outbox`**：见第 4 节。

代价：声明相同、另外编译的 schema，每交给一个控制器仍要展开比较一次。这样的引擎直接登记到两个控制器时，它留着的是后一个控制器的值，前一个控制器的第一阶段会再展开。`attach` 没有这个问题。

## 6. 证明

**测试怎样派生。** `src/engine_registration_test.mbt`，6 个测试。放在根包，因为要用内置计算的登记表。

- 一步是「登记方式 × 哪个控制器」：`attach`、`register_hook`，出箱另有 `register_pii_erasure_hook`；声明与引擎相同的，或不同的。
- 历史是一步或两步的全部序列：出箱 42 个，触发器与外部过程各 20 个。
- 每个历史再乘建库的三种情形：没有建过、每登记一次就建、最后建。
- 每个历史之后，对登记到的每个控制器各做一遍：有第一阶段的提交、没有第一阶段的提交（保留期清理）、擦除、行已经不在的擦除、`fail_outbox`。每一个操作都紧接在一个新的历史之后。
- 判定：整个库的行，与一个没有历史的引擎留下的相同；或者按名字拒绝，并且库没有变化。

**合并与不做的格，及理由。**

| 合并 | 理由 |
|---|---|
| PostgreSQL 上每个历史只跑「没有建过库」 | 按谁的声明与数据库无关。写下什么与数据库有关，所以每个历史仍跑一次 |
| 不做三步以上的历史 | 结论只取决于在这个控制器上怎样登记，和同一个对象还在哪里。另跑过一次三步的（native），全部通过，见 `three-steps.txt` |
| 触发器与外部过程没有擦除 | 它们没有擦除钩子 |
| 同一个控制器登记两次，与同样登记两次的正确引擎比较 | 写两行不在本次范围 |

另三个测试：没有历史的引擎留下的是什么，逐项写死；同名的触发器不碰另一个实体的行（卡片 1 看到的无关的事实行）；应用拿着引擎替另一个控制器直接调用 `on_setup` 与第一阶段。

验收者指出没有测试守着的一格（`OutboxEngine::attach` 登记擦除钩子时交的是副本），由历史「`attach` 相同的、`attach` 不同的」乘「擦除」盖住，对应的变体被抓到。

**文件。**

| 文件 | 内容 |
|---|---|
| `red-first.txt` | 修复前：5 个测试 4 个失败，两个 target 都是 `red [test-failure]`。出箱在 SQLite 上 126 个历史 152 处不符：57 处该拒绝而没有，85 处误拒，10 处其他 |
| `variants.py`、`variants.txt` | 57 个变体，逐处去掉登记时的告诉、各引擎的核对、两个结论各自的一半；native 与 js |
| `acceptor-probes.txt` | 上一圈验收者的三个探针在修复之后的输出 |
| `three-steps.txt` | 三步的历史 |
| `told-probe.mbt.txt`、`told-probe.txt` | 应用自己调用 `on_registered`；应用的钩子转调引擎而不转 `on_registered` |

**改了断言的旧测试**（`src/async_computations/engine_schema_mismatch_test.mbt`，提交 `02903d6b`，准备部分没有动，其余 18 个没有改）：

| 原来 | 现在 |
|---|---|
| `an engine nobody compared with a controller writes nothing` | `an engine only registered, of the controller's schema, writes what it declares`：查围栏、出箱的主题、触发器的键 |
| `an erasure hook nobody compared with a controller erases nothing` | `an erasure hook only registered, of the controller's schema, erases what it declares`：查行已删、出箱里没有持有人、报告的计数 |

**动到的已锁定声明**：`EngineSchema` 及其方法，三个引擎的 `on_setup`，`OutboxEngine::attach` 的注释，两句拒绝的报错。

# 二、任务的目标（N-159）

台账：`docs/escaped-defects/2026-12-23-async-target-array-reaches-the-application.md`，新条目。证据在 `async-target/`。

## 1. 结论

缺陷成立，已修。应用从自己留着的登记表取得 handle，向它要目标，拿到的就是引擎条目里的那个列名数组：

- **送达任务的中途加一个列**：`handle_async_return` 写下了 `Acct.note`，它不是任何计算的列。两库，native 与 js。
- **送达之前加**：没有写下。引擎认为自己的定义与 schema 不符，报错，之后这个定义不能再用。
- **`compute` 一侧，和 `compute` 当场交出结果的一侧**：中途加了也写不下 `note`，属主取自解析时钉住的副本。定义之后同样不能再用。

## 2. 做法

`AsyncComputationHandle::new` 复制收到的目标，`target()` 交出副本（`src/async_computations/handle.mbt`）。`attach` 经由前者，不再与条目共用数组。引擎自己的那一份从 `register` 起就是副本。它没有别的出口：`census.txt` 列出条目的目标的全部 34 处使用，都是取键、取列名、分情况，或交给包内的私有函数；这个包的接口里，除了收进来的参数，只有定义的字段和 handle 带着目标，没有方法交出定义；`compute`、`async_return`、`resolve_target_ids` 与清理回调收到的值里都没有目标，上下文里的属主是私有的副本。没有在 `handle_async_return` 里另加复制。公开接口没有变化。

核对（`admitted_entry`）、属主、随后的写入都读条目里的同一个值。

## 3. 同类

`census.sh` 列出 `src/` 里的全部实现与全部位置（`census.txt`）。让编译器再列一遍属主是在哪里直接写成的，做法是临时把结构体改成包外不可构造：`src/runtime` 之外的产品代码只有 `engine.mbt:1060`。

**`ComputationHandle` 的实现，20 个：**

| 实现 | 应用能不能拿到同一个数组 | 能不能影响核对或写入 |
|---|---|---|
| `PinnedHandle` | 不能。解析时复制，交出时再复制 | 不能。调度器与迁移手里的都是它 |
| `AsyncComputationHandle` | 修复前能，现在不能 | 修复前能 |
| 内置计算的 18 个（`census.txt` 列出） | 能，如果由应用自己的工厂做出来：构造函数不复制，`target()` 原样交出。由内置登记表做出的不能，它收到的是副本，做出的 handle 包在 `PinnedHandle` 里 | 不能。`resolve_schema_handles` 读一次目标、复制、与 schema 比较，属主与调度器的写入都用这一份；内置计算自己的写只经过上下文，`src/computations` 里没有直接调用存储的写方法 |

应用自己写的 `ComputationHandle` 与上面第三行相同。`own-handle-probe.txt` 用三种 handle（应用自己的经工厂、经 `register_declared_computation`，内置的经应用的工厂）在四个时刻往数组里加列：都写不下 `note`；加了之后再解析，应用自己的两种报「目标与声明不符」。

**组成 `ComputationOwner` 的位置：**

| 位置 | 目标从哪里来 | 应用能不能改到 |
|---|---|---|
| `write_authorization.mbt` `of_binding`；经它的有 `of_sequence`、`declared_async_computation`、`scoped_sequence.mbt:2303`、`recompute_executor.mbt:4641`、`computation_writes.mbt:11` | 控制器的 schema 的绑定，当时复制 | 复制之后不能。绑定自己的数组属 OOS-09 |
| `write_authorization.mbt` `of_handle`；调度器三处、迁移三处 | 解析出来的 `PinnedHandle` | 不能 |
| `write_authorization.mbt` `owned_copy`；上下文的两处 | 已有的属主，再复制一次 | 不能 |
| `engine.mbt:1060` | 引擎的条目 | 修复前能，现在不能 |

**直接读 handle 的目标而不经 `PinnedHandle` 的**只有 `controller.mbt:1398`，用来标记哪些实体的更新要带全旧行，不是核对也不是写入。`ComputationSourceMap` 里的目标是副本，只在建图时读，建好之后可改属 OOS-11。

`src/runtime` 没有要改的。

## 4. 证明

`src/async_target_handed_out_test.mbt`，2 个测试：

- 写的方式（送达、`compute`、当场交出结果）× 加列的时刻（不加、之前、中途）× 两库，共 18 格。不加的 6 格是对照。
- handle 不与造它的人、也不与问它的人共用数组。

| 文件 | 内容 |
|---|---|
| `red-first.txt` | 修复前 2 个都失败，两个 target 都是 `red [test-failure]`，逐行相同 |
| `nearest-4219524b.txt` | 最近的三处既有测试在修复前是绿的 |
| `variants.py`、`variants.txt` | 4 个变体：构造时不复制、交出时不复制、两处都不复制、`register` 不复制 |
| `census.sh`、`census.txt` | 同类 |
| `own-handle-probe.mbt.txt`、`own-handle-probe.txt` | 应用自己的 handle |

# 三、两组合在一起的检查

| 文件 | 内容 |
|---|---|
| `full.txt` | `d558cda7` 上 async_computations、runtime、根包（含 `README.mbt.md`）的全部测试，native 与 js：94、136、446，全部通过 |
| `outer.txt` | 三个包之外登记钩子或引擎的五个测试文件（computations 三个、migration 两个），native 与 js，全部通过 |
| `green.txt` | 新测试与 `engine_schema_mismatch_test.mbt` 用 `escape-proof.sh … HEAD` 都是绿的 |
| `interface.txt` | `moon check --deny-warn`、`moon info`、`moon fmt`，native 与 js；接口文件的变化 |
| `merge-lane-b.txt` | 与 B 路 `81d54314` 试合并：没有冲突，两个 target 的检查与三个测试文件通过 |

没有跑 `ci.sh`，由验收者在试合并上跑。

# 四、要主 agent 定或登记的

1. **`fail_outbox` 的放行条件**，第一节第 4 条。我放行的比派发写的「靠 `attach` 过」宽：直接登记且声明相同的也放行。
2. **应用的钩子把事务转交给登记在别处的引擎**，第一节第 1 条。建议接受为界线：钩子手里的事务连接本来就能写任何语句，与此前把「钩子收到事务连接」放在范围外相同。要关上，得让 `before_commit` 与 `on_erase_subject` 收到控制器的 schema，是改既有方法的签名。
3. **OOS-47 可以关**。台账「没有关上的」一条已改。
4. **`test-changes.md` 没有登记这几处，我没有动它**：新测试文件 `src/engine_registration_test.mbt`、`src/async_target_handed_out_test.mbt`；改了两个断言的 `src/async_computations/engine_schema_mismatch_test.mbt`，它在第 54 圈新加时也没有登记。
5. 应用留着的定义，它的 `data_dep_sources` 与 `watched_properties` 仍与引擎条目共用。之后改它们，只影响这个计算什么时候算，不影响写到哪里，没有改。与 OOS-09 同族。
