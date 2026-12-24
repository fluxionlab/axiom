# A compiled schema can still be changed, and the kernel follows the change

```escaped-defect
issue: #23
tier: full
mechanism: admission-policy
module: core, runtime, async_computations
lanes: compile, facade-e2e, pg
status: closed
fix-commit: 810ca2cd
```

本条是写面关闭任务（`docs/write-surface-closure/`）登记为范围之外的 OOS-09，落地之后单独修复。与 `2026-12-24-the-kernel-hands-out-the-mapping-and-the-graph-it-runs-by.md` 是同一机制的相邻一条：那里是由声明导出的映射与计算图，这里是声明本身。

证据目录：`docs/write-surface-closure/evidence/oos-09/`，下文写作 `E/`。

## Escaped defect

- 症状：`Schema::compile` 校验并编译完之后，应用改一个数组，内核就照改过的执行，派发照常提交，不报错。清空 `policy_bindings`，受保护的交互被放行；往准入条件的名单里加一个值，原来拒绝的调用者被放行（单独立账：`2026-12-24-an-admission-list-changed-later-lets-refused-callers-through.md`）；换掉自己绑定的目标，`reset_scheduler()` 之后行写进没有声明的实体；把执行方式改成 `ReadOnlyQuery`，`dispatch` 正常返回而写没有落库。完整的表在 `docs/write-surface-closure/upgrade-notes.md` 第 11 节。
- 证据（测试输出）：`E/proofs.txt`。
- 层：core（声明与 `Schema` 的类型）；同样的字段在 runtime（`ComputationTarget::Properties`）与 async_computations（`AsyncComputationDef`）各有。
- 根因（机制，而不是看得见的失败）：内核一直用交给它的那个 schema 值，而声明、模块、编译结果与计划的字段是公开的 `Array`、`Map` 与 `Json`，都能原地改。应用有三条路拿到同一个容器：写声明时留着的数组；`ctx.schema()`、`Controller.schema`、钩子等交出的编译结果；与引擎共用的异步定义。文档说这些值不可变，类型并不保证。`Schema::compile` 只给最外层的列表新建数组，里面各层仍与声明共用。
- 修法：把类型改成只读，不在编译时或交出时取副本。取副本要在每一个入口与出口各做一次，漏一处就又开一条路；只读的类型由编译器在每一处检查。列表改为 `ReadOnlyArray`，JSON 改为 `JsonLiteral`（收下与交出都取副本），`watched_properties` 改为不可变的映射。原来为隔离写的副本随之删去：`ComputationTarget::owned_copy`、`EntityToTableMap::from_schema` 对条件与表达式的深拷贝。
- 最近的现有测试（路径；没有则写「无」和应负责的 lane）：`src/kernel_map_changed_by_the_application_test.mbt` 的 `a mapping of the application's own…`，它拿到 `ctx.schema()`，改由它算出的映射，不改 schema 自己。
- 逃逸证明（escape-proof 命令与结果）：`bash scripts/escape-proof.sh --target native|js src 79a9b9ce 'a mapping of the application*'`，在 `aa95d24a` 的检出里跑 → `ESCAPE-PROOF: green`。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：现有测试把声明写成字面量，编译之后不再碰它，也不改拿到的 schema，所以没有一处看得见内核读的是不是同一个数组。
- 要补的覆盖（层、推导方法、目标文件）：根包黑盒，两库，经真实的派发；修复前后都由应用能拿到的值出发。
  - `src/schema_given_arrays_changed_test.mbt`：改写声明时留着的数组、`Map` 与 JSON，修复前后是同一份测试。
  - `src/schema_handed_out_changed_test.mbt`：第 11 节表里的每一行，加不改的对照与异步定义。互换实体名从来没有影响，用来守住这一点。
  - `src/core/declarations_keep_their_own_test.mbt`：放进与取出逐个断开。每个收数组或 JSON 的构造函数一行：留着容器、造完再清空，结果与没有人改时相同；并逐个容器核对它确实影响结果。每个交出数组的函数一行：清空交出的，再问一次，答案不变。native、js 与 wasm-gc。
  - `src/derived_answers_changed_test.mbt`：内核由声明算出、又告诉应用的。20 个计算覆盖 18 种，每个的四种依赖查询，控制器的 `derived_guard` 交出的围栏列，存储的建表次序，登记表的计算：清空交出的数组再问一次，答案不变。修复前就是取副本的，没有红的证明；拿掉围栏列与登记表的副本，测试变红。
  - `src/core/json_literal_test.mbt`：`JsonLiteral` 收下与交出都取副本；原地比较的 `is_scalar`、`equals_json` 只交出 `Bool`，也不留下比较过的值。
- 类别普查（修复后）：从生成的接口文件出发，由应用与内核共用的值（`Schema`、`SchemaModule`、`AsyncComputationDef`、`ComputationTarget`、`LookupHandle`）沿公开的字段与枚举的载荷走到底。脚本 `E/reachable.py`，输出 `E/reachable.txt`。
  - 判据是允许的清单，不是禁止的清单：叶子只许 `Bool`、`Int32`、`Int64`、`Double`、`String`、`BigInt`；容器只许 `ReadOnlyArray`、不可变的 `SortedMap`（按导入路径与可变的同名类型分开）、`Option` 与元组。此外的一律报出：`Array`、`Map`、`Set`、`Ref`、`FixedArray`、`Bytes`、各种视图、`Json`、`mut` 字段，以及没有想到的类型。
  - 反例：`--plant` 往接口的副本里逐个放进 22 处能改的成员或结果，22 处都报出。

  | 包 | `79a9b9ce` 上能原地改的成员 | 修复后 | 状态 |
  |---|---|---|---|
  | core | 140 | 0 | covered |
  | async_computations | 2 | 0 | covered |
  | runtime | 1 | 0 | covered |

  - 143 处是 `Array`、`Map` 与 `Json`；`Set`、`Ref`、`mut` 字段与可变视图，修复前后都没有。
  - 编译计划 `Schema::plan`、`find_*` 交出的值都在走到的类型里。交出数组的函数另列：`--covered` 核对 101 个函数（收容器的构造函数与交出容器的函数）在测试里各有一行，或在脚本的 `REVIEWED` 里写明理由；没有两者都缺的。
  - `--wide` 再从应用拿得到的其它对象出发（`Controller`、`ERStorage`、各种上下文、引擎、登记表与计算）：134 处，7 处在测试里有行，127 处写了理由（为一次派发或一次调用新做的，或读过是取副本的）；没有两者都缺的。并入原子写（`0c3593a7`）之后重跑，它新增的全局键归属表是 `DerivedFieldGuard` 的私有字段，没有函数交出。
  - 字段不公开的类型，接口看不出，逐个读过，理由也在 `REVIEWED`：`Schema` 的私有字段是缓存，交出时取副本。
  - 管不到：应用自己声明 `%identity` 一类的内建，把只读数组强转成可变的（升级说明第 11 节）。
  - 不适用：`AsyncComputationDef` 的三个函数字段，函数读什么由应用负责（升级说明第 11 节）。
- 用时：`E/dispatch-time.txt`，与修复前（`0c3593a7`，含原子写）轮流各跑三次，SQLite 内存库、发布版，取中位数。没有在 PostgreSQL 上量。
  - 一次派发判断 500 行：名单 1 至 200 项的，差不超过 1 毫秒（时钟只到毫秒）；2000 项的，native 由 12 毫秒到 13，js 持平；200 个 JSON 对象的，native 由 4 毫秒到 5，js 持平。
  - 单次派发，名单 1 或 200 项，或比较一个装 20 个数组的 JSON 对象：native 多 0.5 至 1.5 微秒（原来 26 至 48），js 多 0 至 1 微秒（原来 42 至 44）；读策略里放 200 项名单的查询，js 多 3 微秒（原来 56.5）。
  - 修复的第一版（到 `ed335305`）每比较一项就复制一次声明里的 JSON，名单长、行数多时明显变慢：2000 个字符串 native 12 到 16 毫秒、js 19 到 35；200 个对象 native 4 到 21、js 7 到 25。独立检查量出，合入之前改掉（`98376fc1`）：比较直接读 `JsonLiteral`，数组与对象不复制，也不另存一份比较形式。
  - 答案没有变：`E/same-answers.sh`，输出 `E/same-answers.txt`。逐行判断的五处（计算、准入条件、初始状态、发件箱、检查约束），每种运算符、每种列值与 JSON 的组合共 8970 个，与 `0c3593a7` 逐个相同，native 与 js 都是。
- red-first 证明（修复后；命令与结果）：`E/proofs.txt`，native 与 js 相同：
  - `bash scripts/escape-proof.sh --target native|js src 79a9b9ce 'arrays kept*'` → `failed: 2`，`ESCAPE-PROOF: red [test-failure]`；修复后 green。
  - 同样，`'a schema handed out*'` → `failed: 2`，`'an asynchronous definition kept*'` → `failed: 1`，都是 `red [test-failure]`。
  - 都要在 `aa95d24a` 的检出里跑。那时后两组直接改交出的值；修复之后这样的代码编译不过，测试改成两件事：交出的必须是 `ReadOnlyArray`（否则编译不过），改自己的副本不影响内核。
  - 直接改写的各种写法由模块之外的应用证明：`E/outsider.sh`，输出 `E/outsider.txt`。14 种改法在 `79a9b9ce` 上都编译得过，在 `98376fc1` 上（native 与 js）都编译不过，取副本再改的写法照样编译得过。
- 收窄的现有断言：下面的测试原来直接改交出的值，修复之后这样的代码编译不过。各处的保证改由类型承担（`E/reachable.txt`；直接改写的编译失败见 `E/outsider.txt`），测试留下还写得出来的那一半。

  | 测试 | 原来 | 现在 |
  |---|---|---|
  | `src/kernel_map_changed_by_the_application_test.mbt`，条件 | 改自己映射里视图的连接列、检查的表达式、唯一约束的取值 | 只剩连接列，另两种是只读的 |
  | 同一文件，js 的对象图对照 | 内核的映射与应用的映射、与 schema 都不共用任何数组 | 可以共用 schema 里的只读值，此外不共用；不再单独与 schema 对照 |
  | `src/runtime/computation_owner_pinning_test.mbt` | 往 `target()` 交回的数组里加列；工厂把收到的目标改宽 | 前一段删去；工厂另报一个更宽的目标 |
  | `src/runtime/computation_owner_scope_wbtest.mbt` | 改目标里的数组 | 改造目标时用的数组 |
  | `src/async_target_handed_out_test.mbt`、`src/hook_target_changed_test.mbt` | 改拿到的目标 | 交出的必须是 `ReadOnlyArray`，改自己的副本；各格的结果断言照旧 |
  | `src/given_values_changed_later_test.mbt`，序列 | 清空 `given.scope` | 清空造它时用的数组 |
  | `src/async_computations/engine_schema_mismatch_test.mbt` | 清空引擎 schema 的列表 | 清空造它时用的数组 |

- 持久化格式：没有变。同样的 schema（含每一种条件与 JSON 默认值）在 `aa95d24a` 与 `810ca2cd` 上算出的迁移清单逐字节相同，`E/manifest.sh`，输出 `E/manifest.txt`。
- 最小 schema 复现（下游报告时必填）：不适用（普查发现）。最小 schema 在测试文件里。
- 依赖缺陷（仅 C2）：不适用。
