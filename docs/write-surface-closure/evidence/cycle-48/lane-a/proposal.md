# 工作者提案（第 48 圈 A 路，M-04 第 (5a) 步第四次提交）

本文件只是改动与验证的索引。判据：

- 设计 D-12 A1「钉住」（复评 c46：推出的量只依赖目标的身份）与「被蕴含的检查」；第 6 节 M-04「(5a) 第四次提交要成立的结果」；验收记录末节「运行期复评 c46 · A 路」；第 46 圈 A 路验收记录 `evidence/cycle-46/lane-a/acceptance.md`（卡片 3 与「已核验并锁定保留的条目」）。
- 主 agent 在本步中的三次答复：账本 N-74（规范化函数的形状与放置）、N-75（清单自己的排序不改，新的红形态并入「清单一致」一组）、N-76 与 OOS-27（试跑里的 8 次不相同）。

「已核验并锁定保留的条目」里，本步只动了设计列出的解除锁定的条目。第 46 圈及之前的测试文件没有一个改动：`git diff --numstat d8a064e 7b1c270 -- src` 只有下面第 1 节列出的 7 个文件，其中测试文件是两个新文件。

**提交**（都在本路分支 `claude/charming-noyce-71b73c-lane-a`，基于主 agent 的合并提交 `d8a064e`）：

| 提交 | 内容 |
|---|---|
| `ce42994` | 两组红测试（两个新测试文件）与 `red.sh` |
| `7b1c270` | 修复（台账的 `fix-commit`）。`src/` 在此定稿；另含后加的「列名长度不同」一个测试块与 `red.sh` 的对应一行 |
| `a48b46d` | 台账、`test-changes.md`、`population-additions.md`、红绿、变体、试跑、普查的证据 |
| `3b83541` | `ci.sh` 与门禁的输出、本文件与 `retro-entry.md` |
| 最后一个提交 | 顾问之后：读取列的位置的检索改为跨行并补三种检索，派生 trait 交编译器判定，两个停在半路的继承物各补一次改写后的运行，记录里几处说法的核对。不改 `src/` |

## 1. 修改的文件与条目

**产品代码**（`git diff --numstat d8a064e 7b1c270 -- src ':!*_test.mbt' ':!*_wbtest.mbt'`）：`src/core/open_schema.mbt`（+21）、`src/core/pkg.generated.mbti`（+2）、`src/runtime/protocol.mbt`（+11 −14）、`src/async_computations/ddl.mbt`（+19 −2）、`src/async_computations/engine.mbt`（+7 −18）。

**(A) 规范化，一处。**

- 新增公开的纯函数 `@core.canonical_target_properties(properties : Array[String]) -> Array[String]`（`src/core/open_schema.mbt:20`–`:31`）：去重，再按 `String::lexical_compare` 排序。
- 形状与放置照主 agent 的答复 N-74：自由函数，不给目标类型加方法；放在 `src/core`。放 core 的三个条件的核对：
  - (i) `source_key` 的输出逐字节不变：此前 `source_key` 自己去重后用 `sort_by(fn(a, b) { a.lexical_compare(b) })`，现在函数里是同一个比较（`String::lexical_compare` 是工具链的方法，仓库里没有定义）；先去重后排序的次序也相同。全量测试不变（第 2 节）。
  - (ii) 不新增包依赖：`runtime` 与 `async_computations` 本来就导入 `core`（两个 `moon.pkg` 没有改）。
  - (iii) 不触动锁定条目，core 仍在 wasm-gc 上构建：`BindingTarget::canonical_key` 没有改；`ci.sh` 的 wasm-gc 一段通过（第 2 节）。
- 调用处三处（`properties-list-readers.txt` 第 (3) 节）：`ComputationTarget::source_key`（`src/runtime/protocol.mbt:50`）、默认任务表名（`src/async_computations/ddl.mbt:25`）、`ByComputationGlobal` 的新鲜度键（`ddl.mbt:444`）。
- 新的公开符号登记为 `population-additions.md` 的 HX-148（纯函数；公开的唯一原因是跨包调用；放置与 HX-144、HX-147 同在第 (8) 步裁定）。`.mbti` 的差异只有 `src/core/pkg.generated.mbti` 多这一行声明（加一个空行）。

**(B) 两处推导改为取规范化的列。**

- `resolve_task_table_name`（`ddl.mbt:11`–`:30`）：`Properties` 目标的默认名由 `"_AsyncTask_" + record + "_" + properties.join("_")` 改为取 `canonical_target_properties(properties)`。带显式 `task_record_name` 时照旧直接返回它。
- `resolve_freshness_key`（`ddl.mbt:415`–`:464`）：`ByComputationGlobal` 的键由 `record + ".[" + properties.join(",") + "]"` 改为取同一个函数的结果。其余策略不读列。
- 引擎、迁移与清单取任务表名都经 `resolve_task_table_name` 这一个函数（调用处 `engine.mbt:83`、`:175`，`src/migration/ddl_executor.mbt:828`、`recompute_executor.mbt:1678`、`manifest.mbt:1590`），迁移包没有改。

**(C) `source_key` 改为调用共用函数**（`protocol.mbt:41`–`:54`），输出不变。

**(D) 删去被蕴含的检查。**

- `handle_async_return` 里 `admitted_entry` 之后的 D-12 对照（`@runtime.schema_declares_async_computation_on(controller.schema, target_key)` 与其报错，连同注释，`da4a842` 的 `engine.mbt:997`–`:1012`）删去；函数的文档注释改为说明准入（`engine.mbt:987`–`:993`）。依据写在台账普查「被蕴含的检查」一段。
- `schema_declares_async_computation_on`（`protocol.mbt:1228`–`:1239`）仍是公开函数，非测试调用处只剩同包的 `resolve_schema_handles`（`protocol.mbt:1601`）。它的公开性本步没有改，`population-additions.md` 的 HX-142 一行写明了这个事实，交第 (8) 步。

**(E) 没有改的。** `pin_refusal`（钉住的比较）；`BindingTarget::canonical_key`（交第 (6a) 步，N-74 第 1 点）；清单自己的身份键与排序 `sorted_strings`（N-75）；迁移包的全部非测试文件；29 处语句位置（`census.txt` 第 (0) 节仍是 29 处，与第 46 圈在 `da4a842` 上的输出去掉行号后逐行相同）。

**新测试文件**（各块的内容见 `test-changes.md` 新增的两行）：

| 文件 | 块数 | 组 |
|---|---|---|
| `src/async_task_table_target_identity_test.mbt` | 8（7 个红形态，1 个对照） | 卡片 3 的写法（引擎一侧）；新鲜度键；声明不按字典序；规范化后真撞名 |
| `src/migration/async_task_table_target_identity_migration_wbtest.mbt` | 6（5 个红形态，1 个对照） | 卡片 3 的迁移一侧（迁移随后删光任务）；「清单一致」（含列名长度不同的形态，N-75）；规范化后真撞名 |

每个块都在 SQLite 与 PostgreSQL 上各跑一遍。测试不调用新增的函数，所以能原样放到 `da4a842` 上。

**文档。**

- 台账 `docs/escaped-defects/2026-12-22-async-task-table-name-collides-with-another-table.md`：
  - `fix-commit` 改为 `7b1c2703a1fa7ede3cf8736d273c467fed7ac397`；指向旧 `fix-commit` 的三处说法改成写明提交号；
  - 症状加第 10 条；根因补 (iv)；逃逸类别、类别依据、覆盖、判别、red-first、修复各补本步的一段；
  - 类别普查：前两张表的行号更新到 `fix-commit`；第三张表的「(a) × 同库另一个异步计算的任务表」一格与表前「合一」一句改写（改为 (a)(b)(c)）；「同一目标上的两个定义」补 `Properties` 的形态；新的一节「推出的量」（逐个列出引擎、迁移、清单三处的量，各量与钉住比较的关系，清单身份键「只依赖列的集合」的依据与验证到哪里，读取列而不推出量的 41 处位置的归类，表外没有别的推导的三样依据）；新的一段「被蕴含的检查」（依据，N2、N8 作废）。
- `test-changes.md`：新增两行。
- `population-additions.md`：新增 HX-148；HX-142 补本步的事实。

**本目录。**

| 文件 | 内容 |
|---|---|
| `red.sh`、`red/*.txt` | 两组对 `da4a842` 的 escape-proof，native 与 js；`1a`–`1g`、`2a`–`2e` 是单个测试，`1z`、`2z` 是对照 |
| `green.sh`、`green/*.txt` | 两组、根包与迁移包的 `async task table*`、异步包全部测试，对 `7b1c270` |
| `mutations.py`、`mutations.txt` | 本步的 8 个变体 I-1–I-8，加第 46 圈的全部变体（K-、T-、P-、O-、S-），在 `7b1c270` 上 |
| `census.sh`、`census.txt` | 第 46 圈的同类普查脚本原样复制，在 `7b1c270` 上 |
| `properties-list-readers.sh`、`properties-list-readers.txt` | 全仓读取 `Properties` 目标的列的位置（跨行的模式与构造也算，50 行）、把列表拼成字符串的位置、共用函数与两处推导的调用方、清单自己的排序、按输出字面的检索、列表换名之后的去向、两个目标枚举派生的 trait |
| `derived-traits-probe.py`、`derived-traits-probe.txt` | 交编译器判定：非测试代码有没有对目标用派生的 `Eq` 或 `Debug`（native） |
| `probe/manifest-identity-probe_wbtest.mbt.txt`、`probe/manifest-identity-probe-7b1c270.txt` | 一次性探针：清单的身份键对同一集合的不同写法 |
| `trial/instrument.py`、`trial/instrument-7b1c270.diff`、`trial/instrument-da4a842.diff`、`trial/summarize.sh` | 试跑的插桩（不进 `src/`）与汇总脚本 |
| `trial/trial-7b1c270-native.txt`、`-js.txt`、`-native-the-one-test.txt`、`-js-the-one-test.txt` | 试跑的汇总；后两个是只跑那一个既有测试 |
| `trial/positive-controls.sh`、`trial/positive-controls-da4a842.txt` | 正对照，在 `da4a842` 上 |
| `run-gates.sh`、`gates/` | 「不得退化」各条；第 45、46 圈验收者的探针与复评的探针 04 在步提交上；第 46 圈验收者的变体 `mut46.py`；第 42 圈验收者的变体 N1–N8 |
| `adapted-runs.sh`、`gates/mut46-p9-adapted-on-7b1c270.txt`、`gates/rc46_manifest_order_probe_adapted*.txt` | `mut46.py` 的 P9 与复评的探针 04 改写后各跑一次（原样在步提交上停在半路） |
| `fmt-check-7b1c270.txt` | `moon info`、`moon fmt` 之后的 `git status --short` |
| `ci-7b1c270.txt` | `bash scripts/ci.sh` |

## 2. 验证命令与退出码

PATH 按 AGENTS.md 设置；PostgreSQL 只用 `127.0.0.1:55439` 的隔离库。

**先红**（`bash docs/write-surface-closure/evidence/cycle-48/lane-a/red.sh`，修复前 `da4a842`，每条 native 与 js 结果相同）：

| 组 | 命令的过滤 | 结果 |
|---|---|---|
| 卡片 3 的写法与引擎一侧 | `src`，`'async task table target identity*'` | `Total tests: 8, passed: 1, failed: 7`，`red [test-failure]`；通过的是对照 |
| 同上，单个测试（`1a`–`1g`） | 列序颠倒、一列写两次、两种列序各一个定义、新鲜度键、带显式任务表名的新鲜度键、声明不按字典序、两个声明规范化后同表 | 各 `1/1 failed`，`red [test-failure]` |
| 同上，对照（`1z`） | 定义与声明同序；带显式 `task_record_name` 而列序不同 | `green` |
| 迁移一侧与「清单一致」 | `src/migration`，`'async task table target identity*'` | `6 / 1 / 5`，`red [test-failure]`；通过的是对照 |
| 同上，单个测试（`2a`–`2e`） | 迁移随后删光任务、声明不按字典序时三处名字一致、三个入口拒绝规范化后同表的两个声明、迁到加上第二个声明的 schema、列名长度不同 | 各 `1/1 failed`，`red [test-failure]` |
| 同上，对照（`2z`） | 声明与定义都按 `[name, note]` | `green` |

修复前的取值见台账症状第 10 条。

**后绿**（`bash …/green.sh 7b1c270`，native 与 js 各 `ESCAPE-PROOF: green`）：两组 8/8、6/6；根包 `'async task table*'` 33/33；迁移包 `'async task table*'` 19/19；异步包全部 72/72。

**变体**（`python3 -I …/mutations.py 7b1c270 <暂存目录>`，退出码 0，末行 `all variants caught (those marked expected not caught excepted)`；native）：

| 变体 | 内容 | 抓到它的测试组（失败数 / 总数） |
|---|---|---|
| I-1 | 任务表名与新鲜度键都改回按写下的列序 | 引擎组 7/8，迁移组 5/6 |
| I-2 | 只把任务表名改回，新鲜度键不改回 | 引擎组 6/8，迁移组 5/6 |
| I-3 | 只把新鲜度键改回 | 引擎组 2/8（只对这一组运行） |
| I-4 | 规范化不去重 | 引擎组 1/8，迁移组 1/6 |
| I-5 | 规范化不排序 | 引擎组 7/8，迁移组 5/6 |
| I-6 | 规范化改按先长度后内容排序（清单的排序） | 迁移组 1/6（只对这一组运行） |
| I-7 | 任务表名不取共用的规范化，自己按先长度后内容排序 | 迁移组 2/6（只对这一组运行） |
| I-8 | `source_key` 改回按写下的列序 | 引擎组 7/8，迁移组 3/6 |
| K-1–K-8、T-1–T-5、P-0–P-14、O-1、O-2、S-1–S-19 | 第 46 圈的集合，原样 | 都被抓到；T-3a 照旧按预期不被抓到。与第 46 圈的输出（`evidence/cycle-46/lane-a/mutations.txt`、`mutations-structure.txt`）逐行比较：各变体在各组失败的测试数相同，只有 T-3（2 → 3）与 T-4（2 → 4）在迁移组多出本步的测试；迁移组总数 13 → 19 |

本步的变体原先标作 N-1–N-8，与第 42 圈验收者的 N1–N8、账本的 N-xx 重名，改标 I-1–I-8 后整轮重跑；`mutations.txt` 是重跑的输出，这 8 个变体两轮的失败数相同。

**全量与 `ci.sh`。**

- `bash scripts/ci.sh`，工作区在 `a48b46d`（`src/` 与 `7b1c270` 相同）：退出码 0，`==> All axiom CI gates passed.`，wasm-gc 82、native 917、js 884 个测试全部通过，墙钟 158.19 秒（`ci-7b1c270.txt`）。在第 46 圈的 82 / 903 / 870 上 native 与 js 各加 14（两个新文件的 8 + 6 个块）。
- `ci.sh` 跑完之后 `git status --short` 只有当时还没提交的本文件与 `retro-entry.md`；`.mbti` 在 native 与 js 之间没有分歧（`ci.sh` 自己的两次检查）。
- `moon info && moon fmt` 单独跑一次（工作区的 `src/` 与 `7b1c270` 相同）：两个命令退出码 0，之后 `git status --short -- src scripts moon.mod` 为空（`fmt-check-7b1c270.txt`）。

**试跑**（设计第 6 节该块「试跑」；插桩 `trial/instrument.py`，在 `7b1c270` 的副本上给引擎 20 处语句位置与 `on_setup` 的建表各加一行输出，输出的是该次所用的任务表名与两个比较的结果；汇总 `trial/summarize.sh`）：

| | native | js |
|---|---|---|
| 测试 | 917 / 917 通过 | 884 / 884 通过 |
| 比较次数 | 19,517 | 19,513 |
| 与该库 schema 的绑定推出的名字：相同 | 19,517 | 19,513 |
| 同上：不同 | 0 | 0 |
| 与上一份清单记的名字：库里没有清单 | 19,285 | 19,281 |
| 同上：相同 | 224 | 224 |
| 同上：不同 | 2 | 2 |
| 同上：清单里没有这个目标 | 6 | 6 |

清单一侧不是 0，见第 3 节「偏离」第 2 条。正对照（`trial/positive-controls-da4a842.txt`，同一插桩放到 `da4a842` 上，native 与 js 结果相同）：

| 探针 | 插桩报出的 |
|---|---|
| 卡片 3 的探针 A（验收者 `acc46_probes_test.mbt.txt`） | 绑定一侧不同：用了 `_AsyncTask_Acct_note_name` 4 次、`_AsyncTask_Acct_name_note_name` 2 次，绑定推出的是 `_AsyncTask_Acct_name_note` |
| 卡片 3 的迁移探针（`acc46_migration_probe_wbtest.mbt.txt`） | 绑定与清单两侧都不同：用了 `_AsyncTask_Acct_note_name` 4 次；按声明次序写的对照 4 次相同 |
| 复评的探针 04（`evidence/cycle-46/review-c46/04-manifest-order-probe_wbtest.mbt.txt`） | 绑定一侧相同、清单一侧不同：用了 `_AsyncTask_Acct_note_name` 4 次，清单记的是 `_AsyncTask_Acct_name_note` |
| 本步「列名长度不同」的测试 | 绑定一侧相同、清单一侧不同：用了 `_AsyncTask_Acct_name_nb` 2 次，清单记的是 `_AsyncTask_Acct_nb_name` |

**「不得退化」与探针**（`bash …/run-gates.sh 7b1c270 <暂存目录>`，输出 `gates/`）：

各命令退出码 0。与第 46 圈的基线逐文件比较（基线是验收者的 `evidence/cycle-46/lane-a/acceptor/` 在 `da4a842` 上的输出；`gates40` 验收者没有跑，基线取工作者的 `evidence/cycle-46/lane-a/gates/`）：

| 门禁 | 输出 | 与基线的差异 |
|---|---|---|
| `cycle-38/lane-a/gates.sh` | `gates38-on-7b1c270.txt` | 只有本步的 5 个产品文件与 2 个新测试文件的行数、B 路已合入的一个测试文件、新增的一行 `.mbti`（`added lines` 101 → 103）与两个 `NEW` 文件；各段 `[exit 0]` |
| `cycle-40/lane-a/gates.sh` | `gates40-on-7b1c270.txt` | 同上一类差异；各段 `[exit 0]` |
| `outsider_ts.py`、`outsider.py`（第 34 圈）、`outsider41.py`、`outsider42.py`、`outsider43.py`，各 native 与 js | `outsider-ts-*.txt`、`outsider34-*.txt`、`outsider41-*.txt`、`outsider42-*.txt`、`outsider43-*.txt` | 无（去掉提交号后逐行相同） |
| `body_cmp.py` | `body-cmp-7b1c270.txt` | 无 |
| `07-ungated-storage-symbols.sh` | `07-ungated-7b1c270.txt` | 无；`ungated-storage-symbols: 0` |
| `b7/trace.sh` | `b7-7b1c270/`、`b7-run-7b1c270.txt` | 只差行号（`summary.txt`、`cap-forms.txt`、`functions.tsv` 去掉行号后相同；`mint-sites.tsv`、`climb-seeds.tsv`、`climb-edges.tsv` 去掉行号列后相同） |
| `06-new-pub-lines.sh` | `new-pub-lines-7b1c270.txt` | 新增 pub 行 86 → 87，多的一行是 `canonical_target_properties HX-148`（有登记行） |
| `m04-initial.sh` | `m04-initial-7b1c270.txt` | 无；`distinct symbols 17; ungated 1` |
| 第 45 圈验收者的三个探针 | `acc45_compile_probe-7b1c270.txt`、`acc45_longname_probe-7b1c270.txt`、`acc45_probes-7b1c270.txt` | 前两个无；第三个只有 SQLite 与 PostgreSQL 两段输出的先后不同，排序后逐行相同。编译探针照旧编译失败（`Error: [4018]`，`exit=1` 是探针预期的结果） |
| 门禁之后的工作区 | `repo-status-after-gates.txt` | 空（本目录之外没有改动） |

**第 46 圈验收者的两个探针与复评的探针 04，在步提交上**（探针的断言是为 `da4a842` 写的，这里记的是它们打印的事实）：

- `acc46_probes_test.mbt.txt`（`gates/acc46_probes_test-7b1c270.txt`，2/2 通过）：声明次序、列序颠倒、一列写两次三种定义，建出并使用的任务表都是 `_AsyncTask_Acct_name_note`；两种列序各一个定义时第二个 `register` 报 `already claimed by computation 'pp_async'`。
- `acc46_migration_probe_wbtest.mbt.txt`（`gates/acc46_migration_probe_wbtest-7b1c270.txt`，1/1 通过）：探针往 `_AsyncTask_Acct_note_name` 里放任务的两条 `INSERT` 报没有这张表（引擎没有建它）；迁移被接受；对照（定义按声明次序）的两条任务在迁移之后仍在。
- 复评的探针 04（`gates/rc46_manifest_order_probe_wbtest-7b1c270.txt`）：1 个测试失败，报 `MigrationError.Runtime`。探针的 E1 情形第一步是 `setup(install)` 一个同时声明 `Properties(Acct, [note, name])` 与 `Acct_name.note` 的 schema，没有接错误（探针源码第 112 行）；本步之后这两个声明规范化后默认任务表相同，按「任务表之间」被拒，所以探针在这一步就失败，E2 情形没有跑到。改写后另跑一次（`adapted-runs.sh`：接住并打印这次 `setup(install)` 的结果，被拒时跳过 E1 余下的部分，E2 不改；改写后的源码 `gates/rc46_manifest_order_probe_adapted_wbtest.mbt.txt`，输出 `gates/rc46_manifest_order_probe_adapted-7b1c270.txt`，两库相同）：E1 的 `setup(install)` 报 `async task table '_AsyncTask_Acct_name_note' of the asynchronous computation on 'property:Acct_name.note' is also the task table of the asynchronous computation the schema declares on 'properties:Acct.[name,note]'`；E2 的 `setup(install)` 被接受，清单记的是 `_AsyncTask_Acct_name_note`，引擎挂接与 `setup` 被接受，探针往 `_AsyncTask_Acct_note_name` 放任务的 `INSERT` 报没有这张表（引擎的表是 `_AsyncTask_Acct_name_note`），加上 `Acct_name.note` 的迁移被拒，报的是同一句（新 schema 的两个声明同表，不再是清单里一个与实际表不符的名字）。对应的断言在本步的迁移测试第 (4)、(5) 块。

**第 46 圈验收者的变体**（`python3 -I evidence/cycle-46/lane-a/acceptor/mut46.py <仓库> 7b1c270 <暂存目录>`，输出 `gates/mut46-on-7b1c270.txt`，退出码 0）：未改动时 47 个测试全部通过；K1–K5、T1–T4、P0–P8、P10、C1、C2 都被抓到，各自失败的测试数与验收者在 `da4a842` 上的 `mutations-da4a842-final.txt` 逐行相同。**P9（`handle_async_return` 去掉钉住）没有运行**：它的替换锚点包含本步删去的那段注释的开头（`// The result is applied`），在步提交上匹配 0 次，脚本报 `PATCH-NOT-APPLIED`。把锚点的结尾改成仍然存在的下一行（`  let use_for_update`）、其余不动再跑一次（`adapted-runs.sh`，输出 `gates/mut46-p9-adapted-on-7b1c270.txt`）：`caught, 4 of 47 tests fail, in ['async_task_table_pin_test.mbt']`，与验收者在 `da4a842` 上的那一行相同。本目录 `mutations.py` 的 P-6 是同一个改法，也被抓到。

**第 42 圈验收者的变体 N1–N8**（`evidence/cycle-42/lane-a/acceptor/mutations.py` 的变体表，由 `run-gates.sh` 逐个施加，输出 `gates/cycle42-n-variants-on-7b1c270.txt`）：N1、N3–N7 被抓到，失败的测试与第 46 圈在 `da4a842` 上相同；N2 的锚点匹配 0 次、N8 的锚点匹配 2 次（`handle_async_return` 里的那一处已删），两个都没有运行。这是设计写明的作废。

## 3. 单列的事实

**同一目标上的两个定义**（第 46 圈提案第 3 节的表，补上 `Properties` 的形态；后四行的测试是 `async_task_table_target_identity_test.mbt`，两库）：

| 形态 | 结果 | 由哪一处 |
|---|---|---|
| 同一引擎，同一任务表 | 第二次 `register` 被拒 | 引擎的占用检查 |
| 同一引擎，第二个用另一个任务表 | `setup` 被拒，两张任务表都没有建 | `on_setup` 的钉住 |
| 两个引擎，相同 id，都在 `setup` 之前挂接 | `setup` 被拒 | 控制器的 `DuplicateComputation` |
| 两个引擎，不同 id，配置都等于绑定 | 都被接受，各在声明的那张任务表上建任务 | — |
| 两个引擎，第二个在 `setup` 之后注册（相同 id），配置等于绑定 | 都被接受 | — |
| 两个引擎，第二个的任务表与绑定不同 | 第二个被拒，那张表不建 | `on_setup` 或钩子的钉住 |
| `Properties` 目标，定义的列序与声明不同，或重复一列 | 被接受，用声明的那张任务表（修复前：被接受，用另一张 schema 没有声明的表） | 推导取规范化的列 |
| `Properties` 目标，同一引擎，两种列序各一个定义 | 第二次 `register` 被拒（修复前：两个都注册成功，各用一张表） | 引擎的占用检查（两个定义现在推出同一个名字） |
| `Properties` 目标，两个引擎各持一种列序，id 不同 | 都被接受，共用声明的那张表（修复前：各用一张表） | — |
| `Properties` 目标，定义带显式 `task_record_name`（绑定同名）而列序不同 | 被接受，用那张表；`ByComputationGlobal` 的新鲜度键与按声明推出的相同（修复前：键按定义的列序） | 新鲜度键取规范化的列 |

**推出的量。** 全表在台账普查「推出的量」一节。从 `Properties` 目标的列推出的量共六个：`source_key`、默认任务表名（引擎、迁移、清单三处同一个函数）、`ByComputationGlobal` 的新鲜度键、`BindingTarget::canonical_key`、清单的身份键 `data_context`（与所记的列）、报错里的目标写法。前三个经共用函数；后三个不经，各自的理由与要成立的性质写在该节。

**偏离，以及与设计字面不符的事实**（由验收者判，交下一次复评核对）：

1. **设计的对照「按字典序列声明、定义同序：在 `da4a842` 上已经通过」在清单一侧不成立。** 声明 `Properties(Acct, [name, nb])`（按字典序，两列长度不同）、定义逐字相同：在 `da4a842` 上引擎与迁移建的表是 `_AsyncTask_Acct_name_nb`，清单记的是 `_AsyncTask_Acct_nb_name`，随后删掉该计算的迁移被接受而两条任务留着，两库相同。原因是清单排序用 `Array::sort()`，`String::compare` 先比长度。证据：`red/2e-one-name-columns-of-different-length.*.txt`、`trial/positive-controls-da4a842.txt` 末段。我当时停下来报告，主 agent 答复 N-75：这个形态并入「清单一致」一组照红绿交；清单自己的排序本步不改。列名等长的对照（`[name, note]`）在 `da4a842` 上通过（`1z`、`2z`）。
2. **试跑的清单一侧不是 0。** 预期写的是「native 与 js 各 0 处不一致」。实测：绑定一侧 native 19,517 次、js 19,513 次全部相同；清单一侧每个目标上各有「不同」2 次、「清单里没有这个目标」6 次。
   - 这 8 次全部出自一个本步之前就有的测试：`src/migration/execution_contract_wbtest.mbt:3868`（`online default backfill, … & async task invalidation on SQLite and real PostgreSQL`），它的辅助函数 `run_e2_async_lifecycle_transitions_on_driver`（`:3546`）在 `:3746`、`:3794`–`:3797`、`:3864` 用挂在迁移之前的控制器上的引擎，在迁移改了任务表名或去掉计算之后调用 `list_tasks`、`complete_task_as_worker`；SQLite 与 PostgreSQL 各一遍。目标是 `Property` 目标 `Note.ai_tag`，任务表名是显式的 `_AsyncTask_Note_ai_tag_v2`、`_v3`。
   - 逐类：`list_tasks` 用 `_v2` 而清单记 `_v3`，2 次；`list_tasks` 用 `_v3` 而清单里已没有这个目标，4 次；`complete_task_as_worker` 用 `_v3` 而清单里已没有这个目标，2 次。
   - 不属本步的推导：这 8 次的绑定一侧都相同（引擎用的就是它挂接的那个控制器的 schema 声明的名字），名字是显式给的，不经推导。只跑这一个测试的输出：`trial/trial-7b1c270-native-the-one-test.txt`、`-js-the-one-test.txt`（各 50 次比较：清单一侧相同 40、没有清单 2、不同 2、没有这个目标 6）。
   - 把这一个测试排除之后：native 19,467 次（没有清单 19,283、相同 184、不同 0、没有这个目标 0），js 19,463 次（19,279、184、0、0）。
   - 主 agent 答复 N-76：不改这个测试、不改 `src/`；「控制器绑定的 schema 比库里的清单旧、迁移之后仍在使用」登记为范围外 OOS-27。这一项是否满足由验收者判。
   - 我向主 agent 报告时写过一句推断：这种用法再隔一次迁移之后，旧引擎可能对别的计算的任务表执行语句。这句只是读码推得，没有探针，**未验证**，不作结论。
3. **规范化函数放在 `src/core`，是新的公开符号**（N-74；三个条件的核对见第 1 节 (A)）。
4. **清单自己的身份键与排序没有改**（N-75）。它不经共用函数；「只依赖列的集合」对三个集合、七种写法运行过（`probe/`），对任意集合成立是读码推得；`normalize_binding_target_identity` 不去重，带重复列的绑定通不过 `Schema::compile`，有没有不经 `Schema::compile` 到达它的路**未验证**。
5. **本步之前的代码建的库。** 那时 `Properties` 目标的默认任务表按写下的列序建、清单按排过序的列记。声明的列不按字典序、或列名长度不同时，库里那张表的名字或清单记的名字与本步之后推出的不同。这三处写法在 `main` 的基线 `e225a67` 上就是这样（`ddl.mbt:16`、`:295`，`manifest.mbt:3152`、`:1590`；读码，没有在 `e225a67` 上运行），所以这一条说的是 `main` 的代码建的库，不只是任务分支上的。这样的库在本步之后怎样表现没有运行过，**未验证**；设计没有要求处置，本步没有写。
6. **设计 D-12 A1「被蕴含的检查」写的行号与 `da4a842` 不符。** 设计写准入在 `engine.mbt:1011`、被删的对照在 `:1015`–`:1027`；`da4a842` 上准入在 `:996`，对照在 `:997`–`:1012`。删的是设计所指的那一段（`schema_declares_async_computation_on` 的调用与报错）。
7. **类别依据里关于迁移一侧既有测试的一句未验证**：本步之前有没有测试让多列的 `Properties` 异步目标走到迁移引擎自己的建表与失效位置，没有核对（试跑只插桩了引擎的 20 处）。

**读取列而不推出量的 41 处位置的归类是逐处读码得出的**，没有逐处写测试（台账该节）。这份清单在顾问之后重做过：原先的检索要求 `Properties(` 与列的绑定在同一行，漏了 7 行跨行的模式与构造（43 → 50 行）；补上的 7 行都是复制、用清单所记的列造目标或判断是否在内，没有新的推导。

**表外没有别的推导的依据**（台账该节末段）：按输出字面检索（`"_AsyncTask_`、`"properties:`、`.[`）；跟着列表换名之后的去向；两个目标枚举派生的 `Eq`、`Debug` 交编译器判定——在去掉测试文件的副本里把它们从两个枚举与 7 个含有它们的类型上去掉，`moon check --target native` 0 个错误（`derived-traits-probe.txt`），即 native 上没有非测试代码对目标用派生的相等或调试文本；js 没有另跑。`binding_owner_display` 的结果传给的校验函数里有四个没有逐个读，标了未验证。

## 4. 实际投入

- 派发（合并提交 `d8a064e`）07:54:04；红测试 `ce42994` 08:04:04；修复 `7b1c270` 08:10:06；文档与证据 `a48b46d` 08:43:47；其后是 `ci.sh`、门禁、本文件与运行记录。时刻以 `git log --format=%ci` 为准。
- 复评 c46 预计工作者 40–75 分钟（续用时取下端）。
- 向主 agent 报告三次并各等到答复（N-74 在写函数之前问；N-75、N-76 是做到一半停下来报告）；等待期间继续做不依赖答复的部分。
- 机器时间：native 全量 1 次；escape-proof 红 32 次（两组、12 个单测、2 个对照，各 native 与 js；此前另有一轮在测试定稿前中止）、绿 10 次；变体两轮（第二轮只为改标号）；试跑 native、js 全量各 1 次，另加只跑一个测试的两次与正对照 8 次；`ci.sh` 1 次；门禁 1 轮；顾问之后：派生 trait 的编译器判定两次、改写后的 P9 与探针 04 各一次、`moon info && moon fmt` 一次。

## 5. 下一步与请求

- **交验收**：M-04 第 (5a) 步第四次提交。M-04 保持 `开放`；进度量 `ungated-plumbing` 仍为 1（TR-158）。
- **请验收者判定**：
  1. 第 3 节「偏离」第 1、2 条是否满足设计的对应条目；
  2. 第 5 条（本步之前的代码建的库）是否需要处置；
  3. 新的公开符号 HX-148 的登记；
  4. 第 46 圈验收记录「不阻塞的记录」第 1 条里 N8 的区分力（按声明目标写入时用哪个键限定）随被蕴含的检查一起没有了，是否补用例由主 agent 定（该条原话），本步没有补。
- **没有未答复的问题。**
