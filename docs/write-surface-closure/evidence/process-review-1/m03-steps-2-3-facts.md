# M-03 第 (2)(3) 步派发前的取数（只读分析）

- 对象：提交 `aeb6e9c`（含 M-03 第 (1) 步 `254b1e4`），以 `git archive aeb6e9c | tar -x -C <scratch>/base` 解到仓库之外；对照基线 `e225a67` 同样解出。所有改动只在副本里做，已删除副本（见第 8 节）。
- 只跑了 `moon check`、`moon fmt`、`moon test --dry-run`（只打印命令，不执行测试，不连库）。
- 标记：**[命令]** 由第 7 节列出的命令或脚本直接得出；**[判断]** 是我读代码或文字得出的；**[未验证]** 没有用命令核实。
- 脚本、TSV 与中间输出都在 `/private/tmp/claude-501/s/189661908435/scratchpad/process-review/m03/`，下文简称 `m03/`。

---

## 1. 第 (2) 步调用点普查（按接收者类型，编译器驱动）

**做法 [命令]。** 对每个符号单独做一次：在新副本里只把这个符号改名（字段改名、方法改名、门面删除一行），然后反复跑 `moon check --target native`。每一轮在报错位置把旧拼写改成普查拼写，好让依赖它的包在下一轮被检查到，直到 0 错。0 错说明这个符号在全树的每一次使用都被报出过，并且只被报出过一次：同一类型以外的同名成员不会被改名，改错的位置会在下一轮报错。脚本是 `m03/census.py`，入口是 `m03/run.sh <实验>`，汇总脚本是 `m03/analyze.py`。

「同包可见」指定义所在包的非测试文件或白盒测试文件：字段改为私有之后，这些位置不需要改。

### 1.1 总表 [命令]

| 符号 | 全部处数 | 非测试（同包可见） | 非测试（跨包） | 测试 | README（`.mbt.md`） | 证据 |
|---|---|---|---|---|---|---|
| `Controller.storage` 字段 | 648 / 78 文件 | 197 / 8 文件（runtime） | 147 / 13 文件：async_computations 40（3 文件）、migration 106（9 文件）、computations 1（1 文件） | 302 / 56 文件 | 2 处 / 1 个物理文件 | `census_storage_field.tsv`、`summary_storage_field.txt` |
| `Controller::driver()` | 26 / 13 文件 | 0 | 21 / 9 文件：migration 16、async_computations 4、根包 `facade.mbt:1087` 1 | 5 / 4 文件：computations 2、runtime 1、migration 白盒 2 | 0 | `census_driver.tsv` |
| `Controller::read_replica_driver` | 1 | 0 | 0 | 1（`src/runtime/v2_replica_telemetry_blob_test.mbt:508`） | 0（README 第 332、402 行是正文与 `Controller::new` 的具名参数，不是这个访问器） | `census_read_replica_driver.tsv` |
| 根门面的 `with_transaction`（从 `src/facade.mbt:159` 撤掉） | 4 / 3 文件，全是根包测试：`facade_test.mbt:1174, 1864`，`mesh_reference_archetype_test.mbt:3035`，`v2_routing_realtime_hierarchy_e2e_test.mbt:205` | — | 0 | 4 | 0 | `census_facade_with_transaction.tsv` |
| `@driver.with_transaction`（D-03 加能力参数；对照用） | 123 处调用，加根门面的 1 行重导出 | — | 30 / 14 文件：storage 18、migration 7、runtime 3、async_computations 2 | 93 / 41 文件：其中 `@driver.` 89 处 38 个文件，`@axiom.` 4 处 3 个文件，两组文件不相交 | 0 | `census_driver_with_transaction.tsv` |

`Controller.storage` 的 648 处，与把字段设为 `priv` 时的报错数一致：设为 `priv` 时跨包报 147 + 302 + 2 = 451 处（`m03/accform.log`），同包可见的 197 处不报。

**涉及的测试与文档文件 [命令]**（`m03/files_union.sh`）：

- 各符号单独计：字段 57 个（含 `src/README.mbt.md`）、`driver()` 4 个、`read_replica_driver` 1 个、门面 3 个、`@driver.with_transaction` 41 个。
- 前四者合计 59 个文件，其中 27 个不在第 (1) 步的 59 个文件名单里。第 (1) 步名单由 `git diff --name-only a54b1dd 254b1e4 -- '*_test.mbt' '*_wbtest.mbt' '*.mbt.md' ':!docs/**'` 给出。
- 再加上 `@driver.with_transaction` 加闸，合计 80 个文件，其中 35 个不在第 (1) 步名单里。

**只在 native 上普查的理由 [命令]。**

- 按后端区分文件的只有 driver 包：`sqlite_js.mbt`、`pg_js.mbt` 只在 js 上编译，`*_native.mbt` 只在 native 上编译（见 `src/driver/moon.pkg`）。
- 对两个 js 专用文件检索 `with_transaction|\.storage\b|\.driver()|blob_store`，结果为空。所以 native 的普查覆盖了 js 会编译的全部相关位置。
- 两次实验另在 js 上跑了 `moon check --deny-warn`：README 改写与 `with_transaction` 加闸，都通过。

### 1.2 `.storage` 之后接的是什么（读、写、取字段、当值传出） [命令]

规则：`.storage` 之后是 `.方法(`，方法名在 `storage/pkg.generated.mbti` 中带 `@kernel.Cap` 的 44 个之内（`m03/gated44.txt`）记为「写」，`setup` 单列，其余方法记为「读」；之后是 `.字段` 记为「取字段」；整个值传给别处记为「当值」。

| 范围 | 读（方法） | 取字段 | 当值 | `setup` | 写（已加闸） | 合计 |
|---|---|---|---|---|---|---|
| 测试（跨包，含黑盒、白盒） | 159 / 35 文件 | 24（`table_map` 22、`schema_dialect` 2） | 46 / 12 文件 | 2 | 71 / 25 文件 | 302 |
| README | 2（`find`） | 0 | 0 | 0 | 0 | 2 |
| 非测试、跨包 | 18 | 43（`table_map` 38、`schema_dialect` 3、`property_types` 1、`ignore_unsupported_index_methods` 1） | 76 | 0 | 10 | 147 |
| 非测试、runtime 包内（字段私有后不用改） | 30 | 61 | 74 | 2 | 24（另有 blob 访问器 6 处） | 197 |

测试按包分（包、类别、处数）：

- async_computations：读 45，写 7，当值 2，取字段 1。
- computations：读 34，写 22，当值 22，取字段 9，`setup` 2。
- migration：读 33，写 20，当值 19，取字段 6。
- 根包：读 25，另有 README 2；写 7，当值 3，取字段 8。
- runtime：读 22，写 15。

逐行清单（文件、行、包、类别、方法、上下文）在 `m03/test-storage-sites.tsv`。

**复盘里的两个数 [命令 + 判断]。**

- **37 没有复现。** 复盘说测试里约 37 处 `.storage` 读。
  - 单行检索 `git grep -c '\.storage\.find' aeb6e9c -- '*_test.mbt' '*_wbtest.mbt'` 合计 26 处。
  - 另有两个量恰好也是 37：runtime 包测试的 `.storage` 全部用法（读 22、写 15），以及没有 `Controller` 对应方法的读（见 3.2）。这只是数字相同，不是推导关系。
  - 全部测试里的方法读是 159 处。
- **310 可能是断句问题 [判断]。** 测试侧的四项相加：字段 302、README 2、`driver()` 5、`read_replica_driver` 1，合计恰为 310。
  - 复盘那句可能应读作「测试侧 310 处」与「41 个文件的 `with_transaction`」两件事。
  - 41 个文件与本次 `with_transaction` 的测试文件数一致；本次 `with_transaction` 的测试处数是 93。
  - 这种断句是推测，[未验证]。

### 1.3 README 与 `*.mbt.md` [命令]

**文件只有一个。**

- `git ls-tree aeb6e9c README.md README.mbt.md src/README.mbt.md` 给出：只有 `README.mbt.md` 是普通文件（100644），`README.md` 与 `src/README.mbt.md` 都是指向它的符号链接（120000）。
- 所以「两份 README」实际是一个物理文件，`ctrl.storage.find` 在里面 2 处（第 314、322 行），不是 4 处。
- 设计契约 3 B 类写的是「两份可执行文档 `README.mbt.md` 与 `src/README.mbt.md`」。`git diff --name-only … '*.mbt.md'` 只会列出 `README.mbt.md`：符号链接的内容是路径，不会变。

**参与 `moon check`。**

- 在副本的 `README.mbt.md` 第 314 行后插入一行类型错误，`moon check --target native` 在 `src/README.mbt.md:315:19` 报 `[4014]`。
- 所以这个文档经 `src/` 下的符号链接，作为根包的一部分被检查。根目录的那一份不在 `source = "src"` 之内，不单独检查。
- `scripts/ci.sh` 第 [3/6] 步对两个后端各跑一次 `moon check --deny-warn`。

**参与 `moon test`。**

- `moon test --target native --dry-run -p fluxionlab/axiom` 打印的 `moon generate-test-driver … --driver-kind blackbox` 与 `moonc build-package … -include-doctests` 两条命令，第一个输入文件都是 `./src/README.mbt.md`。
- 所以 `ci.sh` 第 [5/6]、[6/6] 步会把 README 的代码块作为根包的黑盒测试运行。黑盒测试能用 `for "test"` 导入块里的 `@kernel`。
- 推论 [判断]：第 (2) 步关闭字段时，README 必须在同一步改，否则门禁失败。R-08 假定 README 在 M-07 第 (1) 步才改，这个时间点不成立。

---

## 2. 问题 (a)：README 示例能否等价改写

### 2.1 现状 [命令]

- README 第 54–328 行的 `mbt check` 块用 `let db = @axiom.SqliteDriver::open_memory()` 建驱动，再 `Controller::new(schema, db, registry=…)`。
- 第 314、322 行是 `ctrl.storage.find(db, "Asset")` 与 `ctrl.storage.find(db, "CatalogEntry")`，传入的 `db` 就是构造 `Controller` 用的主驱动。
- 同一块里已经用 `ctrl.find_one(…)`（第 306 行）。另一块用 `rt.find_records`（第 1139 行，`ManagedRuntime` 的方法）。

### 2.2 `Controller` 的公开读方法 [命令]

`src/runtime/pkg.generated.mbti` 第 363–392 行列出 8 个，都在 `src/runtime/controller.mbt:5072–5215`：

- `aggregate`
- `count`
- `find_one`
- `find_page`
- `find_records`
- `find_relations`
- `get_global_value`
- `hydrate_lookups`

另外 `impl RecordReader for Controller`（`src/runtime/record_reader.mbt:111` 起）只是转调上面这些方法，配合泛型函数 `read_one`、`read_records` 等使用。

`Controller` 上没有以下几种读：`find_relation_by_id`、任何 `*_in_tx` 读、`entity_creation_order`，也没有取 `table_map`、`schema_dialect`（对 `.mbti` 检索 `Controller::(find_relation_by_id|find_one_in_tx|get_global_value_in_tx|entity_creation_order)\(` 得 0）。

### 2.3 `Controller::find_records` 与 `ERStorage::find` 的方法体对比 [命令读码 + 判断]

`Controller::find_records`（`controller.mbt:5072`）的方法体只有一句：`self.storage.find(self.driver, entity_name, match_exp~, query~, modifier~, include_distance_as~, iterative_scan~)`，出错时包成 `RuntimeError::Storage(err)`。它与 `ERStorage::find`（`src/storage/er_storage.mbt:5114`）是同一个实现，逐项对比如下：

| 项 | `ctrl.storage.find(db, E)` | `ctrl.find_records(E)` |
|---|---|---|
| 存储实例 / schema 过滤 / 表映射 | `ctrl` 自己的 `ERStorage` | 同一个 |
| 软删除行 | 由 `ERStorage::find` 决定 | 同一函数，相同 |
| 分页、条数 | 有 `limit~`（README 未传） | 没有 `limit~` 参数 |
| 会话设置（PostgreSQL 且给了 `iterative_scan` 时开短事务发 `SET LOCAL`） | 有 | 同一路径，参数原样转交 |
| 读副本路由 | 不路由，用传入的驱动 | 不路由，固定用 `self.driver`（主驱动） |
| 事务参数 | 不在事务里 | 同 |
| 机密字段脱敏 | 由 `ERStorage::find` 决定（没有单独读它的方法体） | 同一函数，相同；`find_records` 自身没有另加脱敏 |
| 驱动 | 调用方给（README 给的是 `db`，即主驱动） | 固定 `self.driver` |
| 错误类型 | `StorageError` | `RuntimeError::Storage(StorageError)` |

**结论 [判断]。** 对 README 这两处，改写为 `ctrl.find_records("Asset")` 与 `ctrl.find_records("CatalogEntry")`，成功路径上读到的记录相同。差别只有两点：错误被多包一层；失去 `limit` 参数，README 本来也没用。

**类型检查 [命令]。** 在副本里（字段已私有、其余位置已改）把这两行换成 `ctrl.find_records(…)`，`moon check --deny-warn` 在 native 与 js 上都通过（`m03/w_readme`，已删）。

### 2.4 可选做法（只列利弊）

1. **`ctrl.find_records(E)`**
   - 应用可用，读语义等价（见 2.3）。
   - 不是契约 3 B 类的反向替换：反向时要把驱动实参 `db` 补回去，而这个变量名不能从记号推出来。
   - 可以写成只对 README 这一个文件的固定改写：`ctrl.find_records(` → `ctrl.storage.find(db, `。本文件里 `ctrl.find_records(` 原先出现 0 次，`rt.find_records` 的接收者不同，不会误中。但这属于新记号，契约要补（见 3.4）。
2. **带能力的访问器 `ctrl.storage(@kernel.Cap::mint()).find(db, E)`**
   - 能编译：根包的 `for "test"` 导入块有 `internal/kernel`，见 3.3 的实验。
   - 能按 3.3 的规则反向还原。
   - [判断] README 是写给应用的示例，应用拿不到能力，这样写示例就示范了一个模块之外不可写的调用。
3. **应用自建 `ERStorage`：`@axiom.ERStorage::new(schema, @axiom.Dialect::Sqlite).find(db, E)`**
   - 构造函数与读方法按 D-03 不加闸，应用可用。
   - [判断] 读的是同一张表；`Controller::new` 也没有传 `property_types`，默认值相同。是否在所有 schema 上都与控制器自己的实例读到同样的结果，[未验证]。
   - 不可反向替换。
4. **由设计点名 README 这一块，按 R4 归第二类**
   - C 类的三种处置（迁到交互派发、留在测试支撑入口、随写面删除）都不对应「改用公开读方法」，套不上。
5. **给 `test-changes.md` 增设「可执行文档」一节，配独立判据**
   - 例如：diff 只落在这两行的调用表达式上，断言行逐字未变；读语义等价的依据引用 2.3。
   - 要改契约 3 B 类「三节之外的文件即失败」一句。

---

## 3. 问题 (b)(c)：测试里的读与 `with_transaction` 的改写形态

### 3.1 契约 3 B 类现行原句（`write-surface-closure.md` 第 293 行）

> 反向替换是固定的记号改写，只把「取得测试支撑入口并调用同名方法」还原成「在 `Controller` 上调用该方法」、把加闸符号多出的能力实参删掉，由设计 D-03、D-04、D-07、D-11 所列符号机械导出；脚本存 `evidence/cycle-<c>/`，验收者核对其中没有这些记号之外的替换。

`test-changes.md` 对第 (1) 步写的是「唯一的记号……多一个 `@kernel.Cap::mint()` 实参」。

### 3.2 测试里 `.storage` 的读：哪些能改成公开读方法 [命令]

**按方法名与签名能对上 `Controller` 方法的读：122 处，在 22 个测试文件里**（README 另有 2 处）。数由 `m03/method_firstarg.py` 给出，输出在 `method_firstarg_out.txt`。「能对上」只看方法名与签名，错误类型由 `StorageError` 变为 `RuntimeError`。

| `ERStorage` 方法 | 处数 | 对应的 `Controller` 方法 |
|---|---|---|
| `find_one` | 68 | `find_one` |
| `get_global_value` | 26 | `get_global_value` |
| `count` | 11 | `count` |
| `find` | 11 | `find_records`。按括号配对取整个调用的实参，11 处里没有 `limit=` |
| `find_relations` | 6 | `find_relations` |

**断言依赖错误类型的读：1 处 [命令]。** `src/facade_test.mbt:895` 的 `ctrl_v2.storage.find(sqlite, "NonExistentEntity")` 后接 `catch { @axiom.StorageError::UnknownEntity("NonExistentEntity") => … }`，并且 `assert_true(saw_storage_err)`。改成 `find_records` 之后，错误被包成 `RuntimeError::Storage(…)`，这个分支就匹配不上了，断言要跟着改。检索范围是调用后 8 行内出现 `StorageError` 的位置，只此 1 处。

**对不上的读：37 处。** `find_relation_by_id` 32、`find_one_in_tx` 3、`get_global_value_in_tx` 1、`entity_creation_order` 1。

**根本不是方法读的用法：143 处。** 取字段 24、当值 46（传给 `Scheduler::propagate`/`initialize_all`、`ComputationContext::new(storage=…)`、migration 的 `find_constraint_reconciliation_violations` 等）、`setup` 2、已加闸的写 71。这些只能用访问器（或别的取得 `ERStorage` 的办法）。

**有意绕过包装驱动的读：至少 7 处 [命令 + 启发式]。**

- 测试给 `.storage.读方法` 传的驱动不是构造 `Controller` 用的那个，测试是有意绕开计数或监视包装：
  - `src/runtime/v212_record_guard_runtime_test.mbt` 第 628、682、726、802、832 行的 `count(raw_driver, …)` 与第 993 行的 `find_one(raw_driver, …)`。控制器是用 `drv = RgCountingDriver::wrap(raw_driver)` 构造的（第 141、519 行）。
  - `src/migration/v2_set_backfill_and_keyset_resume_wbtest.mbt:4045`：`mig_raw`，控制器用的是 `spy_drv`。
- 这些位置改成 `ctrl.count(…)` 会改走包装驱动，改变它的计数。
- 比对用的脚本是 `m03/driver_match.py`（启发式：找同文件内最近的 `let R = …Controller::new(…, 驱动`），输出在 `m03/driver_match_out.txt`：相同 136、不同 7、未解析 12、在事务里 4、`ctrl.driver()` 2。
- 未解析的 12 处抽读过：多数经辅助构造函数（如 `wire_ctrl(drv_a)`、`build_rsm_sgm_controller(v, driver, clock)`）或 `ManagedRuntime` 用同一个驱动构造，没有逐个进入辅助函数体核对，[未验证]。

### 3.3 带能力的访问器：反向判据的正反对照 [命令]

**实验树（`m03/accform.py`）。**

- `aeb6e9c`，把 `Controller.storage` 改为 `priv`，并增加 `pub fn Controller::storage(self : Controller, _cap : @kernel.Cap) -> @storage.ERStorage`。
- 字段与方法同名可以编译。
- 451 个报错位置改成 `.storage(@kernel.Cap::mint())`，然后 `moon fmt`；`moon check --deny-warn` native 通过。
- `src/computations/scoped_sequence.mbt:2401` 是非测试代码，需要把 `internal/kernel` 从 computations 的 `for "test"` 导入块移到主导入块。

**候选反向记号（`m03/rev_storage_accessor.py`）：`.storage(@kernel.Cap::mint())` → `.storage`。**

- 对照的范围是契约原本的：对比 `e225a67`，把候选规则与第 (1) 步的 `05-reverse.py` 组合使用，再 `moon fmt`。结果汇总在 `m03/accessor-controls.txt`。
- **基线对照。** `aeb6e9c` 本身只用 `05-reverse.py`：相同 58，不同 2，新增 1。不同的 2 个是 M-01 的第二类文件 `v21_bt_hooks_and_atomic_baseline_test.mbt`、`pg_retention_and_atomic_test.mbt`；新增的 1 个是 `atomic_baseline_dispatch_in_business_transaction_test.mbt`。
- **正对照。** 先用候选规则，再用 `05-reverse.py`：86 个文件里相同 83，不同 2，新增 1；剩余差异的块头与基线对照逐行相同。
- **顺序要紧。** 先用 `05-reverse.py` 时，`.storage(@kernel.Cap::mint())` 先变成 `.storage()`，候选规则就匹配不上了，结果是不同 58 个。
- **反对照 1。** `v212_record_guard_runtime_test.mbt:639` 多行 `assert_eq` 续行上的期望值由 `0L` 改为 `1L`：检出，不同 3 个。
- **反对照 2。** 同文件第 694 行把 `count(raw_driver,…)` 改为 `count(drv,…)`，即去掉对计数包装的绕过：检出，不同 3 个。
- **单射。** 基线测试文件里原本没有 `.storage(` 这种写法（检索计数 0），所以这条规则不会误还原别的调用。
- **依赖访问器的名字。** 名字未定。如果不与字段同名（例如 `storage_handle`），规则要改成 `.storage_handle(@kernel.Cap::mint())` → `.storage`，它同样是改名加去括号。

**这条规则在不在现行定义之内 [判断]。** 现行原句只允许「删掉能力实参」。删掉之后得到的是 `.storage()`，不等于基线上的 `.storage`。要还原，还得去掉括号，名字不同时还得改名，这超出了「删能力实参」。另一方面，D-03 本身写了「另设带能力参数的访问器」，「由 D-03 所列符号机械导出」的读法可以争议。是否算在内，需要评审明文定。

### 3.4 契约要补的形态与正反对照（候选，不替评审定）

| 形态 | 反向记号 | 是否单射 | 正对照 | 反对照 |
|---|---|---|---|---|
| 字段→带能力访问器 | `X.<访问器>(@kernel.Cap::mint())` → `X.storage`，必须先于 `05-reverse.py` | 是（基线 0 处 `.storage(`） | 3.3 已运行：83/2/1，剩余差异与基线对照相同 | 3.3 两条已运行。可再加一条：把一处 `ctrl.storage(...)` 的接收者换成另一个控制器 |
| 根门面撤掉 `with_transaction` | 只在 3 个文件（`facade_test.mbt`、`mesh_reference_archetype_test.mbt`、`v2_routing_realtime_hierarchy_e2e_test.mbt`）里，`@driver.with_transaction(` → `@axiom.with_transaction(`，在 `05-reverse.py` 之后 | 只在按文件限定时单射：根包的 `vertical_spine_e2e_test.mbt` 里原本就有 3 处 `@driver.with_transaction(` | 已运行（`m03/cmp_wtx.txt`）：74 个文件，相同 71，不同 2，新增 1，剩余差异与基线对照相同 | 已运行：规则不限文件、作用于全部根包测试时，`vertical_spine_e2e_test.mbt` 被误改，不同 3（`cmp_wtx_global.txt`）；不用这条规则时 3 个门面文件不同，不同 5（`cmp_wtx_noqual.txt`） |
| 改用 `Controller` 公开读方法 | 无法写成固定记号：要补回驱动实参，而驱动的变量名有 `driver`、`drv`、`db`、`raw_drv`、`pg_drv`、`drv_del`、`sq3b` 等十余种；另有 7 处故意传了别的驱动 | 否 | — | — |
| `@driver.with_transaction` 加能力参数 | 就是现行的「删能力实参」，`05-reverse.py` 原样适用（记号同为 `@kernel.Cap::mint(), `） | 是 | 已含在上一行的运行里 | 同第 (1) 步的 `controls.txt` |
| D-15、D-16 的访问器加闸 | 同为删能力实参 | 是 | — | — |

关于最后一行：现行原句只写了「D-03、D-04、D-07、D-11 所列符号」，D-15（`read_replica_driver`）与 D-16（三个大对象存储访问器）不在其中。测试里受影响的位置是：`read_replica_driver` 1 处，`Controller::blob_store` 1 处（`v2_replica_telemetry_blob_test.mbt:852`），`ERStorage::blob_store` 2 处（`src/storage/v2_idempotency_and_blob_test.mbt:385, 407`）。

**R-09 的分支 [判断]。** 能改成公开读方法的最多是 122 处，在 22 个测试文件里。这些文件只要有一处这样改，在现行反向替换下就与基线不同。按 R-09「这类文件超过 10 个→提请复评」，全部改写会触发复评。

**对照的范围。** 访问器形态与 `with_transaction` 形态是在两棵不同的副本树上分别做的对照，三条规则（访问器、`05-reverse.py`、按文件限定的门面规则）同时作用于同一棵树的组合没有运行，[未验证]。访问器形态那棵树的 `moon check --deny-warn` 只在 native 上跑过；`with_transaction` 那棵树在 native 与 js 上都跑过。

### 3.5 `with_transaction` 的处数 [命令]

- **经根门面。** 4 处，都在测试里（3 个文件，见 1.1）。
- **经 driver 包。** 测试 89 处、38 个文件；非测试 30 处、14 个文件，加 `facade.mbt:159` 的重导出一行。
- **非测试的 30 处在哪里**（所在声明的清单见 `m03/enclosing_wtx.txt`）：
  - 16 处在已加闸的 `ERStorage` 写方法体内。
  - 2 处在不加闸的读方法 `ERStorage::find`（`er_storage.mbt:5127`）与 `ERStorage::find_page`（`rich_queries.mbt:1650`）里，就是 PostgreSQL 上 `iterative_scan` 的那条路径。
  - runtime 3 处，migration 7 处，async_computations 2 处（`OutboxEngine::claim_outbox_batch`、`fail_outbox`）。

**加闸实验（`m03/gate_wtx.py`）[命令]。**

- 在副本里给 `@driver.with_transaction` 加一个打头的 `_cap : @kernel.Cap` 参数，在 `src/driver/moon.pkg` 主导入块加 `internal/kernel`，删掉门面重导出，把 4 处 `@axiom.` 改为 `@driver.`。
- 编译器驱动补实参，共 123 处。
- 之后 `moon check --deny-warn` 在 native 与 js 上都通过。driver 包的黑盒测试不需要另加测试导入：主导入块已经有了。
- `internal/kernel` 自身没有导入任何包，driver 导入它不成环。

**根包 [判断]。** 若 `Controller::driver()` 加闸，`facade.mbt:1087`（`self.controller.driver().close()`）就要在根包的非测试代码里铸造。根包现在只在 `for "test"` 块导入 `internal/kernel`（`src/moon.pkg` 第 13–23 行），因此还要改根包的 `moon.pkg`。这一点没有单独实验，[未验证]。

---

## 4. 问题 (d)：D-16 (iii) 只读入口

### 4.1 D-16 现行文字

D-16 (iii)：「模块之外读取载荷的能力保留：加闸的同时提供一个按描述符取载荷的只读入口，不交出存储本身；入口的签名在 M-03 定，按缺陷协议先交红测试（以复评 c10 的探针为准）再修。」

### 4.2 谁在「按描述符取载荷」，拿到的是什么 [命令]

- **`ExternalBlobStore` 的接口**（`src/storage/pkg.generated.mbti:883`，`pub(open) trait`）：`put(Self, Bytes) -> ExternalBlobDescriptor`、`get(Self, String) -> Bytes?`、`delete(Self, String) -> Bool`，都 `raise StorageError`。
  - 实现：`InMemoryBlobStore`（`blob_store.mbt:402–416`）；测试里的 `FailingDeleteBlobStore`（`src/runtime/v21_erase_subject_compliance_test.mbt:65–90`）。
  - 描述符 `ExternalBlobDescriptor` 是 `pub(all)` 类型，字段有 `uri`、`sha256`、`byte_length`，提供 `parse`、`from_json`。
- **三个访问器的调用点**（编译器普查，`census_er_*.tsv`、`census_blob_store_accessors.tsv`）：

| 访问器 | 非测试 | 测试 |
|---|---|---|
| `Controller::blob_store` | 0 | 1：`v2_replica_telemetry_blob_test.mbt:852`，`assert_true(default_ctrl.blob_store() is Some(_))`，只断言存在，不读载荷 |
| `ERStorage::blob_store` | 2：`runtime/compliance.mbt:1279`，事务提交后 `store.delete(desc.uri)` 回收载荷，是写；`runtime/controller.mbt:1184`，即 `Controller::blob_store` 的方法体 | 2：`storage/v2_idempotency_and_blob_test.mbt:385`（只断言存在）与 `:407–408`（`default_storage.blob_store().unwrap().get(def_desc.uri)`，**唯一一处经内核持有的存储按描述符读载荷**，接收者是测试自建的 `ERStorage`） |
| `ERStorage::ensure_blob_store` | 5：`storage/blob_store.mbt:529, 552`（包内 `put`）；`runtime/controller.mbt:2873, 2885, 2897`（`put`），都是写 | 0 |
| `ERStorage::set_blob_store` | 1：`Controller::set_blob_store` 的方法体，`controller.mbt:1176` | 0 |
| `Controller::set_blob_store` | 0 | 0 |

`set_blob_store` 两行的数与 D-17 (i) 所述事实一致。

- **其余按描述符读载荷的代码都用调用方自己的存储实例**（OOS-12 一类）：
  - README 第 454 行 `@axiom.ExternalBlobStore::get(blob_store, desc.uri)`；
  - `mesh_reference_archetype_test.mbt:4065`；
  - `v21_erase_subject_compliance_test.mbt`；
  - `v21_post_commit_auto_erase_internal_test.mbt`；
  - `v2_replica_telemetry_blob_test.mbt:954`；
  - `v2_idempotency_and_blob_test.mbt` 第 495 行起。
- **非测试代码不解引用描述符。** 非测试代码里没有任何「按描述符取载荷」的调用，与 c10 的 `store\.get\(` 检索为 0 一致。

### 4.3 候选签名（只列事实与利弊）

**A. 函数式入口（Controller 与 ERStorage 各一个）**

```
pub async fn Controller::load_external_blob(Self, @storage.ExternalBlobDescriptor) -> Bytes? raise RuntimeError
pub async fn ERStorage::load_external_blob(Self, ExternalBlobDescriptor) -> Bytes? raise StorageError
```

- 变体：参数取 `uri : String`；或在返回前校验 `sha256` 与 `byte_length`。
- 改写量：只读载荷的调用方 1 处（存储测试第 407–408 行）。这一处也可以不改，用加闸访问器加 `mint()`，那样可以反向还原。
- 对写面：不交出任何对象。新增 1–2 行公开签名，按 B (5) 各需一行人口。
- 与 D-16 其它各款：不碰 (i) 的汇点集（`get` 不是汇点）。(ii) 的三个访问器照常加闸。(iv) 应用自带的存储不受影响。与 D-17 无关。
- 只给 `Controller` 一个入口的话，经钩子拿到 `ERStorage` 的代码（`RuntimeHook::on_setup`、`AsyncCleanupHookContext.storage` 等）就失去读载荷的途径。D-16 原文写的是「一个」入口。

**B. 只读视图类型**

```
pub struct ExternalBlobReader { priv store : &ExternalBlobStore }
pub async fn ExternalBlobReader::get(Self, String) -> Bytes? raise StorageError
pub fn Controller::blob_reader(Self) -> ExternalBlobReader?
pub fn ERStorage::blob_reader(Self) -> ExternalBlobReader?
```

- 改写量同 A，调用形态更接近现有的 `store.get(uri)`。
- 对写面：交出一个对象，但存储放在私有字段里，没有 `put`、`delete`。契约 1 的包装类型闭合只看公开可读字段与枚举载荷，私有字段不会把它并入句柄集。[判断]
- 新增一个类型与 3–4 个方法，B (5) 各需一行。
- 要另加一条约束：以后不得给这个类型加返回内部存储的方法。

**C. 拆出只读 trait**

- 在 `ExternalBlobStore` 之上拆出 `pub(open) trait ExternalBlobSource { get }`，让 `ExternalBlobStore : ExternalBlobSource`，访问器改为返回 `&ExternalBlobSource?`。
- 改写量：所有实现方（`InMemoryBlobStore`，测试里的 `FailingDeleteBlobStore`）与应用自带的存储都要适配 trait 层级，`.mbti` 中的 trait 签名也会变。
- MoonBit 能否把 `&ExternalBlobStore` 当作父 trait 对象交出，以及拿到的一方能否向下转型回可写的 trait 对象，都[未验证]。
- 对写面的影响取决于上一条：若能向下转型，就等于重新交出可写句柄。
- 与 D-16 (iv)：应用自带的存储要实现新的父 trait，改动面最大。

另有一种做法，在读方法里加选项让内核解引用描述符。它改变了 D-16 所述的「内核不解引用描述符」这一前提，范围大，这里只记一笔。

### 4.4 红测试的口径冲突 [命令读文 + 判断]

- **协议的要求。** `scripts/escape-proof.sh` 与 `.agents/skills/escaped-defect/SKILL.md` 第 4 节要求：回归测试只用旧接口，在修复前能编译、断言失败（`red [test-failure]`）。`red [compile-failure]` 不算 red-first。
- **c10 探针的形态。** 探针（`evidence/cycle-11/review-c10/blob-store-probe_test.mbt.txt`）在模块内经 `ctrl.blob_store()` 删除载荷，只打印、不断言。
- **为什么模块内做不成红转绿。**
  - 加闸之后，模块内的测试仍能 `mint()`，同样的删除照样成功。
  - 「持有 Controller 的代码不能删载荷」是一条编译期性质，只在模块之外可观察。
  - 因此以这个探针为准的「先红后绿」在模块内的测试里做不出来。
- **只读入口自身的测试。** 它是新能力，修复前必然 `compile-failure`，按 SKILL 第 7 节属正常，但不是 red-first。
- **探针还依赖一个要删的方法。** 探针用了 `ctrl.create_fact`，它在 M-05 删除。
- **候选证据形态（不定）：**
  1. 按 P-13 / 契约 2「复现且写面被删除的」形态：存基线上的探针源码与输出，加三个访问器的 `.mbti` 签名改为含 `@kernel.Cap` 的差异。
  2. 按 D-08，在模块之外的对照里，给 A 类第 (3) 段补一条「经 `Controller::blob_store` / `ERStorage::blob_store` 取存储后 `delete`」，应当在 `moon check` 失败；同一外部模块再加一条应当通过的对照：经新入口读到载荷。
  3. 只读入口的语义测试另交，不称为红转绿。

---

## 5. `@kernel.Cap::mint()` 的铸造点

**现状 [命令]。** 在 `aeb6e9c` 上，非测试、非内部包里提到 `kernel.Cap` 的行共 146 行：参数声明 44 行，铸造 102 处，其它形式 0。

- 按包：runtime 57、storage 20、migration 19、async_computations 6（`m03/mint-count.sh`，输出在 `m03/mint-count-base.txt`）。
- 与验收记录第 179 行一致。
- 测试里的铸造有 875 处（`find src -name '*_test.mbt' -o -name '*_wbtest.mbt' | xargs grep -o '@kernel.Cap::mint()' | wc -l`）。

**第 (2)(3) 步之后的推算 [命令计数 + 判断]。** 按「每个调用处铸造一次、不转传参数」的现行写法（验收记录第 174 行）：

| 来源 | 新增非测试铸造点（文本处数） | 所在声明 |
|---|---|---|
| `Controller.storage` 访问器，跨包使用 | 147（async 40、migration 106、computations 1） | 38 个（公开 6、非公开 32）；`m03/enclosing_storage.txt` |
| `Controller::driver()` | 21（migration 16、async 4、根包 1） | 15 个（公开 8）；`enclosing_driver.txt` |
| `@driver.with_transaction` | 30（storage 18、migration 7、runtime 3、async 2） | 30 个（公开 21）；`enclosing_wtx.txt` |
| D-16：`ERStorage::blob_store` 2 处、`ensure_blob_store` 5 处 | 7（若 storage 包内的 2 处改走私有字段，则为 5） | 4 个；`enclosing_blob.txt` |
| `read_replica_driver` | 0 | — |

- **合计。** 约增加 205 处，由 102 变为约 307 处文本铸造点。若同一函数里只铸造一次、把访问器的结果绑到局部变量上，访问器那一项可以降到约 38 处，按所在声明计。
- **以前没有的情形。** `ERStorage::find` 与 `ERStorage::find_page` 是不加闸的公开读方法（D-18、OOS-14、人口 SN-001–SN-006），里面的 `@driver.with_transaction` 会变成铸造点，从它们上溯就停在它们自己身上。这就是评审账本第 891 行登记的「第 14 圈第 5 条」。

**哪条契约要逐个核对它们。** 契约 1 B 类第 (7) 条原句：

> 非测试、非内部包里 `Cap::mint()` 的每个调用点都是人口文档里的一行，条数与检索的原始输出相等；从每个调用点沿调用关系上溯到最近的公开且不带能力参数的函数（所在函数自身带能力参数的到此为止），这些函数各是人口文档里的一行

以及：

> 上溯到的每个公开函数是否把调用方选定的写入对象转交给了加闸符号，是语义裁定，走 C 类

- 设计第 6 节 M-03 一行的验收列是「契约 1 的 B (2)(3)(3a)(4)(5)」，不含 (7)；B (7) 列在 M-04 一行。
- 第 (1) 步验收记录第 98 行写「`Cap::mint()` 的非测试调用点由命令列出……供 M-04 的 B (7)，本步不判」。
- 但 B (7) 的第三条（「`@kernel.Cap` 在非测试、非内部包里除调用实参与函数参数声明之外的出现为 0」）在第 (1) 步已作为验收条件第 4 条核过。

---

## 6. 其它必然遇到的范围或口径问题

1. **D-15、D-16 不在契约 3 B 类反向替换的符号来源之内。** 见 3.4 末段，受影响的测试位置共 4 处。
2. **B (5) 的新增 `pub` 行。** 新访问器、只读入口与 `driver()`、`read_replica_driver`、`with_transaction` 的新签名都会以 `+pub` 行出现在 `.mbti` 差异里。
   - 第 (1) 步的 `03-new-pub-lines.sh` 用 `sed` 只认 `Type::method` 形式。我推断它不会把 `+pub async fn[T] with_transaction(...)` 这种自由函数行规整成符号名，结果会报 MISSING，[未验证，未运行]。
   - 新访问器与只读入口在人口里没有行。设计第 6 节 M-02 一行写「人口 416 行固定」；新增的行按契约 1 C 类，由 M-07 第 (3)–(5) 步裁定。新增行在 M-03 时怎样登记，需要说明。
3. **处置清单与 51+2 的核对 [命令]。**
   - `population.md` 附录 H 中处置为加闸、改为私有或删除、并且落在存储一侧的行：3.6 的 SW-001–SW-044；HX-043（`with_transaction`）；HX-053（`Controller.storage`，改为私有）；HX-054（`driver`）；HX-055（`read_replica_driver`）；HX-116、HX-118、HX-119（三个 blob 访问器）。合计 51，与设计的 `ungated-storage-symbols` 初值相等。
   - 删除两行：HX-125、HX-126（两个 `set_blob_store`）。
   - 「M-02 归为加闸的其余存储一侧符号」在本提交上是 0 个。附录 H 里另外两行加闸 HX-052（`ComputationContext::new`）与 HX-059（`run_in_retryable_framework_transaction`）归内核跨包管道，按 D-04 在 M-04。
   - 已锁定、裁定步为 M-03 末的行有 4 行：HX-001（`AsyncCleanupHookContext.storage`，保留）、HX-080（`ERStorage::new`，保留）、HX-081（`ERStorage::with_blob_store`，保留）、HX-078（`SetupAcceptanceHook::before_setup`，不关闭，按 L3 显式清单：依据带「D-03 落地后」的前提）。
   - 清单与原行见 `m03/m03-closing-rows.txt`。
4. **`moon.pkg` 的改动不在测试文件人口之内，但必然发生。**
   - `src/driver/moon.pkg` 主导入块要加 `internal/kernel`（已实验）。
   - `src/computations/moon.pkg` 要把 `internal/kernel` 从 `for "test"` 移到主导入块，因为 `scoped_sequence.mbt:2401` 要用访问器（已实验）。
   - 若 `driver()` 加闸，根包 `src/moon.pkg` 也要改，[未验证]。
5. **README 的改写时点。** 字段关闭之后，README 必须在第 (2) 步一起改（1.3）。R-08 与 D-07 把 README 的改写放在 M-05、M-07。
6. **两种形态的取舍改变的是第 (2) 步的规模，不只是测试的写法。** 非测试一侧没有公开读方法可选：147 处跨包使用里，读 18、取字段 43、当值 76、写 10，只能用访问器。它们的铸造点与 B (7) 的逐个上溯是 M-04 的工作量（第 5 节）。
7. **同名访问器可行。** 字段 `priv storage` 与 `pub fn Controller::storage(self, _cap)` 可以并存（已编译）。但同一个名字对包内是字段、对包外是方法，反向规则因此依赖这个命名。
8. **`Controller.storage` 关闭后，模块之外取得 `ERStorage` 的途径还有：**
   - 公开字段 `AsyncCleanupHookContext.storage`（HX-001，保留）；
   - `RuntimeHook::on_setup` 等开放 trait 的回调参数；
   - 应用自己调用 `ERStorage::new`。
   - D-03 的理由（句柄只剩读与建表）覆盖这些途径。我把它们列出来，只是为了说明问题 (b) 还有「应用自建 `ERStorage`」这一选项。

---

## 7. 命令与脚本清单

| 数 | 生成方式 |
|---|---|
| 1.1、1.2 全部处数 | `m03/run.sh <实验>` 调用 `m03/census.py`。实验有 `storage_field`、`driver`、`read_replica_driver`、`facade_with_transaction`、`driver_with_transaction`、`er_blob_store`、`er_ensure_blob_store`、`er_set_blob_store`、`ctrl_set_blob_store`。汇总用 `python3 -I m03/analyze.py census_<实验>.tsv <定义包> [gated44.txt]` |
| 44 个加闸方法名 | `grep 'ERStorage::' src/storage/pkg.generated.mbti \| grep 'kernel.Cap'` → `m03/gated44.txt` |
| 测试读位置逐行，按包与类别计数 | `python3 -I m03/gen_test_sites.py` → `test-storage-sites.tsv`、`gen_test_sites_out.txt` |
| 方法与 `Controller` 的对应、`limit=`、`StorageError` 捕获 | `python3 -I m03/method_firstarg.py`（经 `git show aeb6e9c:` 读源码）→ `method_firstarg_out.txt` |
| 驱动是否相同 | `python3 -I m03/driver_match.py`（启发式）→ `driver_match_out.txt` |
| `with_transaction` 按限定词分 | `m03/wtx_split.sh` |
| 文件数与并集 | `m03/files_union.sh` → `files_*.txt` |
| `.storage(` 在基线测试里的出现（单射） | `grep -rn '\.storage(' src README.mbt.md`（在 `aeb6e9c` 副本上）→ 0 |
| 37 的复现尝试 | `git grep -c '\.storage\.find' aeb6e9c -- '*_test.mbt' '*_wbtest.mbt'`，求和为 26 |
| js 专用文件 | `grep -n 'with_transaction\|\.storage\b\|\.driver()\|blob_store' src/driver/sqlite_js.mbt src/driver/pg_js.mbt` → 空 |
| 所在声明 | `python3 -I m03/enclosing.py census_<实验>.tsv [排除包]`（启发式：按第 0 列声明行向上找）→ `enclosing_*.txt` |
| README 参与 check / test | 在副本的 `README.mbt.md` 第 314 行后插入 `let _zz : Int = "not an int"`，再 `moon check --target native`，报错位置为 `src/README.mbt.md:315:19`；`moon test --target native --dry-run -p fluxionlab/axiom` |
| 访问器形态的正反对照 | `m03/accform.py`（构造）；`m03/composed_cmp.sh <树> <标签> <反向脚本…>`（对比 `e225a67`）；输出 `accessor-controls.txt`、`cmp_*.txt` |
| `with_transaction` 加闸实验 | `m03/gate_wtx.py` → `gate_wtx.log`；对照 `cmp_wtx*.txt`，规则 `rev_facade_wtx.py`、`rev_facade_wtx_global.py` |
| 铸造点 | `m03/mint-count.sh <树>` → `mint-count-base.txt` |
| 处置清单行 | `python3 -I m03/closing_rows.py`（经 `git show aeb6e9c:` 读 `population.md`，把附录 H 与第 3 节按编号连接）→ `m03-closing-rows.txt` |
| 重建副本 | `git archive aeb6e9c \| tar -x -C <dir>/base`；`git archive e225a67 \| tar -x -C <dir>/e225` |

判断性内容集中在 2.3–2.4 的结论与利弊、3.3 末段、3.4 的「是否在定义之内」、4.3 的利弊、4.4，以及第 5、6 节标了 [判断] 的条目。其余是命令输出。

## 8. 副本

各 `w_*`、`base`、`e225`、`cmp_*` 目录都是仓库之外的副本，已全部删除。设计、验收记录、评审账本与 `population.md` 的 `git show` 拷贝也已删除。`m03/` 下只保留脚本、TSV 与文本输出。脚本里的 `base/`、`e225/` 要按第 7 节末行重建。仓库工作树 `git status` 为空。
