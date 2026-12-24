# 第 48 圈 A 路验收者 · 独立判断（读工作者提案之前）

写于读 `proposal.md`、`retro-entry.md`、`census.txt`、`properties-list-readers.txt`、台账 A1 条目本步的改动与 `trial/` 之前。此前读过的工作者材料：`red.sh`（为取红测试的名字）、两个新测试文件、`population-additions.md` 与 `test-changes.md` 本步的差异；另在编写变体脚本时看到了工作者 `mutations.txt` 的前 40 行（变体名与是否被抓到）。这一点写明，供下一次复评判断独立性。

暂存目录：`/private/tmp/claude-501/s/189661908435/scratchpad/c48a-acceptor`（下称 `$S`）。干净克隆：`$S/ci-85caee0`（分支顶端，`src/` 与 `7b1c270` 相同，`git diff --stat 7b1c270 85caee0 -- src` 为空）、`$S/green-85caee0`、`$S/ci-da4a842`。

## 1. 判据（取自设计 D-12 A1「钉住」现行文字、第 6 节 M-04「(5a) 第四次提交要成立的结果」、验收记录「运行期复评 c46 · A 路」）

1. 引擎、迁移与清单由 `Properties` 目标推出、并在语句里用到或记进清单的量，只依赖列的集合；规范化一处定义，与 `source_key` 共用；钉住比较的身份就是推导取的身份。
2. 两组先红后绿（卡片 3 的写法；清单一致），在 `da4a842` 上 `red [test-failure]`，在步提交上 `green`，native 与 js，迁移各例两库；对照两种（字典序声明同序定义；显式 `task_record_name`）修复前后都通过；两个声明经规范化真撞名时失败关闭。
3. 变体：推导改回原列序；只把任务表名改回；第 46 圈的集合照旧被抓到。
4. 删去 `handle_async_return` 里被蕴含的 D-12 对照，注释改正。
5. 普查加一维；台账与提案的表按设计改；`fix-commit` 更新。
6. 试跑：步提交上 20 处语句位置的任务表名对绑定推出的名字与清单记的名字，native 与 js。
7. 门禁：`ci.sh` 退出码 0，82 / 903 / 870 只增不减；第 46 圈锁定的 23 块不改、照旧通过；「不得退化」各条。
8. 新增公开符号照契约 1 B (5)；第 (5a) 步之前的测试没有因本步而改。

## 2. 代码（`git diff ce42994 7b1c270`，非测试部分，直接读）

- `src/core/open_schema.mbt` 新增 `pub fn canonical_target_properties`：按首次出现去重，再按 `String::lexical_compare` 排序，返回新数组。
- `src/runtime/protocol.mbt` 的 `ComputationTarget::source_key` 对 `Properties` 改为调用它。被替换的内联代码与新函数逐行相同（同样的 `Map` 去重、同样的 `sort_by(lexical_compare)`），所以 `source_key` 对任何输入的输出不变。
- `src/async_computations/ddl.mbt`：`resolve_task_table_name` 的 `Properties` 分支与 `resolve_freshness_key` 的 `ByComputationGlobal` 分支改为调用它。
- `src/async_computations/engine.mbt`：删去 `handle_async_return` 里 `schema_declares_async_computation_on` 的对照块（原 `:997`–`:1012`），注释改写为「准入一处」。
- 第 (5a) 步之前的测试文件与第 46 圈锁定的测试文件：`git diff --stat d8a064e 7b1c270 -- src` 只有两个新测试文件与上面五个非测试文件，没有改动已有测试。

## 3. 独立普查：由 `Properties` 目标推出的量（`7b1c270`；命令输出 `$S/out/properties-sites-7b1c270.txt` 106 行、`$S/out/derivation-sites-7b1c270.txt` 32 行）

| 量 | 位置 | 取列的方式 | 是否只依赖列的集合 |
|---|---|---|---|
| `source_key` | `runtime/protocol.mbt:46` | `canonical_target_properties` | 是 |
| 默认任务表名 | `async_computations/ddl.mbt:21`；调用者 `engine.mbt:83`（定义）、`:175`（绑定，`DeclaredTables`）、`migration/ddl_executor.mbt:828`（迁移建删表）、`manifest.mbt:1590`（清单记名）、`recompute_executor.mbt:1678` | `canonical_target_properties` | 是；五个调用者都经同一函数 |
| 任务表上的索引名 | `ddl.mbt` 建表处，由任务表名推出 | 任务表名的函数 | 是 |
| `ByComputationGlobal` 新鲜度键 | `ddl.mbt:441`；调用者 `ddl.mbt:486`、`:491`，`handle.mbt:360` | `canonical_target_properties` | 是 |
| `BindingTarget::canonical_key` | `core/open_schema.mbt:41` | 只排序，不去重 | 编译拒绝绑定里重复的列（`core/compile.mbt:719`–`:724`），所以对编译过的 schema 与 `source_key` 相同。本步不改（账本 N-74 交第 (6a) 步） |
| 绑定的默认 id | `core/open_schema.mbt:76` | `canonical_key` | 是（同上）；id 的对照归人口裁定 |
| 清单的 `data_context` 与 `target_properties` | `migration/manifest.mbt:3151`–`:3153`（写）；`recompute_executor.mbt:1305`–`:1318`（读，`manifest_data_context_for_target`） | `sorted_strings`（`String` 的 `Compare`，先比长度）；读的一侧另去重 | 是：两侧同一排序，各是集合的函数；它不参与任务表名与新鲜度键（清单记名经 `resolve_task_table_name`，入口处再规范化） |
| `binding_owner_display` | `core/compile.mbt:14` | 原列序 | 只进报错文本，不进语句 |

其余 `Properties(` 位置（调度器的依赖匹配、迁移按列回填、异步结果按列写、状态机、`transform`）是按声明的列逐列操作，不推出名字。

**钉住与推导取的是同一个身份。** `pin_refusal` 用定义的 `source_key` 查 `DeclaredTables.async_configs`，后者以绑定的 `canonical_key` 为键（`engine.mbt:169`）；两者对编译过的 schema 是同一个集合的同一种写法。推导经 `canonical_target_properties`，即 `source_key` 所用的列表。所以「钉住放行 ⇒ 定义与绑定推出的任务表名、新鲜度键相同」：同一集合，同一 `AsyncConfig`（钉住要求 `configs.contains(def.config)`）。

**被蕴含的检查。** `handle_async_return` 第一句 `admitted_entry(computation_id, controller_tables(controller))` → `admit` → 撞名检查后 `pin_refusal`。`pin_refusal` 通过要求 `async_configs` 在定义的 `source_key` 下有条目，而条目只在绑定 `async_config()` 为 `Some` 时加入；`schema_declares_async_computation_on` 判的是同一件事（`canonical_key == target_key && async_config is Some`）。同一控制器、同一 schema，所以被删的对照不能单独失败。删去成立。

## 4. 我自己运行的（`$S/out/`）

- **红**：两个新测试文件（取自 `85caee0`）放进 `da4a842` 的克隆直接运行，native 与 js：根包 8 测 7 败，迁移包 6 测 5 败，两目标逐名相同；失败的 12 个就是全部非对照块，两个对照块通过（`full-*.txt`）。`escape-proof.sh` 按组运行，四次都是 `red [test-failure]`（`red/summary.txt`）；对照单独运行在 `da4a842` 上 `green`（`red/control.*.txt`）。
- **绿**：`85caee0` 上 native 与 js 都是 8/8、6/6（`green/`）。
- **`ci.sh`**：`85caee0` 的干净克隆，退出码 0，82 / 917 / 884，之后 `git status --short` 为空（`ci-85caee0.log`）。917 − 903 = 884 − 870 = 14，即两个新文件的 14 块。
- **红测试的失败原因**（读失败输出）：引擎各例在 `da4a842` 上用 `_AsyncTask_Acct_note_name` 或 `_AsyncTask_Acct_name_note_name`；`[name, nb]` 一例在 `da4a842` 上清单记 `_AsyncTask_Acct_nb_name`、引擎与建表用 `_AsyncTask_Acct_name_nb`，删掉计算的迁移后任务留下。后者证实账本 N-75：设计「按字典序列声明、定义同序：在 `da4a842` 上已经通过」对列名长度不同的形态在清单一侧不成立。

## 5. 余下要核对的（读提案之后）

- 变体（`$S/mut48.py`，第 46 圈的集合加 R1–R9，运行中）。
- 试跑的插桩与结果，N-76 的 8 处不一致与「排除该测试后」的计数是否满足第 6 节的目的。
- 台账 A1 条目、提案第 3 节的表、`fix-commit`。
- 「不得退化」各门禁。
