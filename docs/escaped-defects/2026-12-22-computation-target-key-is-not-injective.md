# Two different computation targets had one key, so a definition the schema does not declare was taken for a declared one

```escaped-defect
issue: #23
tier: full
mechanism: admission-policy
module: core, runtime
lanes: wbtest, contract, compile, facade-e2e, pg
status: closed
fix-commit: 36d36f6fcb8af4fa7bac8d6a1364289f8f36f951
```

本条是写面关闭任务（`docs/write-surface-closure/`，下称「该任务」）的执行结论：第 48 圈 A 路验收记录的卡片 4，评审账本 N-77，不变量见设计 D-12 A1「钉住」的「键是身份的单射编码」，在该任务 M-04 第 (6a) 步修复。同机制的既有条目 7 条，加本条 8 条（`grep -l 'mechanism: admission-policy' docs/escaped-defects/*.md`）；按缺陷协议第 5 节，合并时在 PR 描述里点出。

修复与跟踪：按该任务价值判断 P-13，跟踪去向是该任务的设计与评审账本，不开 issue、不在 issue 上评论。

证据目录：`docs/write-surface-closure/evidence/cycle-51/lane-a/`，下面简写为 `E/`。

## Escaped defect

- 症状：schema 声明 `Properties(Acct, [name, note])` 上的计算，应用给出的目标写成 `Properties(Acct, ["name,note"])`，即一个名为 `name,note` 的列。
  1. 异步定义：`attach`、`setup` 与建宿主都被接受。引擎建出并使用 `_AsyncTask_Acct_name,note`，schema 声明的 `_AsyncTask_Acct_name_note` 没有建。`["a,b", "c"]`、`["a", "b,c"]`、`["a,b,c"]` 对 `[a, b, c]` 同样。
  2. 随后删掉这个计算的迁移被接受，但迁移只知道声明的那张表，引擎那张表连同里面的任务留在库里。
  3. 定义与声明都给显式任务表名 `PpTasks` 时，引擎为没有声明的目标使用声明的那张表。
  4. 工厂构造的 handle 自报 `["name,note"]`，`setup` 接受，内核把这个值当作它的属主钉住（D-11）。
  5. 经 `Controller::register_declared_computation` 交来、报告 `["name,note"]` 的 handle 被当作有声明的计算接受。
  6. 直接注册的 handle（模块之内，带 `@kernel.Cap`）报告 `["name,note"]` 时顶掉 `[name, note]` 上声明的计算，后者不再运行。
- 证据（测试输出）：`E/red/`。1–3 在两库上，4–6 在 SQLite 上；取值见各文件的 `diff:`；同样的写法由第 48 圈验收者先查出（`docs/write-surface-closure/evidence/cycle-48/lane-a/acceptor/comma-7b1c270.txt`、`comma-migration-7b1c270.txt`）。
- 层：core（`src/core/open_schema.mbt` 的 `BindingTarget::canonical_key`）与 runtime（`src/runtime/protocol.mbt` 的 `ComputationTarget::source_key`）。
- 根因（机制，而不是看得见的失败）：
  - 内核用一个字符串键判断「两个目标是不是同一个」，键把记录、属性用 `.`、列用 `,` 连接而不转义。名字含分隔符时，不同的目标得到同一个键。
  - schema 里的名字都按标识符校验，所以两侧都来自 schema 时键没有歧义；定义与 handle 自报的目标来自应用，没有校验。
  - 两个键函数各自拼接，`canonical_key` 还不去重，同一个目标在两处可以有两个键。
- 最近的现有测试（路径；没有则写「无」和应负责的 lane）：
  - `src/async_task_table_target_identity_test.mbt`：定义的列换序、重复，列名都是标识符。
  - `src/runtime/computation_owner_pinning_test.mbt`：自报的目标是另一个记录或加宽了的列表，键本来就不同。
  - 应负责的 lane：wbtest（`src/async_computations`，准入函数是私有的）、facade-e2e（两库）。
- 逃逸证明（escape-proof 命令与结果）：`bash scripts/escape-proof.sh --target native src 648c0d3 'async task table target identity*'` → `Total tests: 8, passed: 8`，`ESCAPE-PROOF: green`；`… src/runtime 648c0d3 'computation owner pinning*'` → `Total tests: 6, passed: 6`，`ESCAPE-PROOF: green`（`E/red/648c0d3-8-nearest-target-identity.*.txt`、`648c0d3-9-nearest-owner-pinning.*.txt`）。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：应用给出的目标，既有测试只取了标识符组成的名字，变化的是列序、重复与记录。缺的维度是名字里的字符：编码自己的分隔符、转义符与空串。
- 要补的覆盖（层、推导方法、目标文件）：
  - 全称检查 `src/async_computations/async_target_key_identity_wbtest.mbt`：`mulberry32` 种子 48，20,000 个生成的目标加 18 个固定写法，列名与记录名取自分隔符、转义符、空串、大小写、超过 63 字节、重复与换序。断言：(1) 准入放行的定义，与它结构上相同的异步绑定恰有一条，被拒的一条也没有；(2) 放行的定义，引擎持有的任务表名与新鲜度键等于那条绑定推出的；(3) 键相等当且仅当目标相同，两个方向都查；(4) 放行的样本不少于 1,000。结构上的相同在测试里按值比较，不经内核的键与规范化。
  - 端到端两库 `src/async_task_table_target_key_test.mbt`、`src/migration/async_task_table_target_key_migration_wbtest.mbt`；自报目标的三处 `src/runtime/computation_target_key_test.mbt`；键的写法 `src/core/binding_target_key_test.mbt`（另跑 wasm-gc）。
  - 判别：`E/mutations.py` 逐处撤回修复，并把任务表名、新鲜度键的推导改回按写下的列序，18 个变体都被抓到（`E/mutations.txt`）。其中「属性名不转义」（K8）只由键的写法测试抓到：记录名已转义时它不产生两个目标同键，只改变写法。
- 类别普查（修复后；B）：非测试代码里取这两个键的位置，与自己拼键、解析键的位置（`E/census.txt`，在 `fix-commit` 上）。

  比较的一侧来自应用：

  | 位置 | 来自应用的一侧 | 状态 |
  |---|---|---|
  | `async_computations/engine.mbt:266` `pin_refusal` | 定义的目标 | covered：全称检查；端到端第一、二块；迁移 |
  | `async_computations/engine.mbt:236` `collision_refusal` | 定义的目标 | covered：全称检查；端到端第三块（显式任务表名，`attach` 拒绝） |
  | `runtime/protocol.mbt:1703`、`:1336`，按声明注册 | handle 报告的目标 | covered：`computation_target_key_test.mbt` 第二块 |
  | `runtime/protocol.mbt:1489` `reported_target_is_declared`（D-11；`:1458`、`:1460` 只进报错） | 工厂 handle 自报的目标 | covered：同一文件第一块 |
  | `runtime/protocol.mbt:1698` `covered_targets` | 直接注册的 handle（模块之内，带 `@kernel.Cap`） | covered：同一文件第三块 |

  两侧都来自已编译的声明、由它写出的清单，或已经过上表的 handle：

  | 位置 | 输入 | 状态 |
  |---|---|---|
  | `core/open_schema.mbt:100` 绑定的默认 id；`runtime/protocol.mbt:1760`、`:1768`、`:1776`、`:1784` 与 `migration/manifest.mbt:3129` 判断 id 是不是默认的 | 绑定的目标 | 不受影响；键逐字节不变由 `binding_target_key_test.mbt` 第一块固定 |
  | `runtime/protocol.mbt:1726`、`:1745` | 绑定的目标，查 `covered_targets` | 不受影响；另一侧见上表 |
  | `async_computations/engine.mbt:169` | 绑定的目标，`pin_refusal` 与 `collision_refusal` 的另一侧 | 不受影响 |
  | `migration/ddl_executor.mbt:739`、`:770`、`:822` | 绑定的目标；上一份清单里的目标 | 不受影响 |
  | `migration/recompute_executor.mbt:1319`、`:3073` | 已解析的 handle 的目标，等于声明的目标，或（状态机）是声明的列的子集；直接注册的 handle 只来自模块之内 | 不受影响 |
  | `migration/recompute_executor.mbt:1491`、`:1508`、`:1520`、`:1537`，`migration/state_machine_migration.mbt:20` | 上一行的目标或清单里的目标，对绑定的目标 | 不受影响 |
  | `runtime/protocol.mbt:42` | 键的定义：`source_key` 取 `canonical_key` | 唯一的编码在 `core/open_schema.mbt:42` |

  自己拼键或解析键的代码，都不判断一个应用给出的目标是不是声明的那个：

  | 位置 | 输入 | 状态 |
  |---|---|---|
  | `core/compile.mbt:1996`–`:2054`、`:2342`–`:2609`、`:3366`–`:3407`，`core/compiler_passes.mbt:1132`–`:1248` 手拼的 `property:`、`entity:`、`relation:` 键 | schema 里的记录名与属性名；绑定的列、状态机的 `owned_properties`、外部过程的 `co_owned_properties` 都先查过是已声明的属性（`compile.mbt:703`、`:1105`、`:1920`） | 只来自被编译的声明，都是标识符 |
  | 清单的 `data_context`：`migration/manifest.mbt:3126`–`:3154`、`:3347`、`:3401`、`:3455`，`migration/diff.mbt:2572`–`:2841`，`migration/recompute_executor.mbt:1272`、`:1305`、`:1345`、`:1427`、`:1446`、`:2031`、`:3155` | 声明，或由声明写出的清单 | 不受影响；清单的编码本步不改（该任务账本 N-75） |
  | 依赖键：`runtime/scheduler.mbt:68`–`:140`、`:983`、`:2148`，`runtime/controller.mbt:1319`，`computations/agg_common.mbt:1071`，`computations/deps_common.mbt:719` | 依赖键由 handle 给出，异步定义与应用的 handle 可以写任何字符串。它说的是读什么，不是计算写哪个目标；与它比较的生产者的目标取自已解析的 handle，解析时核对过，由声明的标识符组成 | 不经这两个键函数；依赖键决定的是这个计算何时被唤醒、排在谁之后 |

  不经键直接比较 `ComputationTarget` 的非测试代码没有：去掉它的 `Eq` 之后，编译报错只有两处测试断言；去掉那两处，整个模块通过检查（`E/census.txt` 第 5 节）。
- red-first 证明（修复后；命令与结果）：
  - 修复前：`TMPDIR=<暂存目录> bash docs/write-surface-closure/evidence/cycle-51/lane-a/red.sh`。它在红测试提交 `2dee63d` 的检出里对修复前的提交 `648c0d3` 运行 `scripts/escape-proof.sh`，再在 `7b1c270`（缺陷被查出的提交）的检出里、只放进五个新测试文件，对 `7b1c270` 运行。后者不能在 `2dee63d` 的检出里跑，因为其间第 (5b) 步改了签名，同包的别的测试文件在 `7b1c270` 上编译不过。两处结果相同，native 与 js 都是 `ESCAPE-PROOF: red [test-failure]`：全称检查 2 块、端到端 3 块、迁移 1 块、自报的目标 3 块全部失败；键的写法 3 块失败 2 块，通过的一块断言标识符的键不变。三个对照块在修复前就是 green（`E/red/summary.txt`）。
  - 修复后：五个文件 15 块在 `fix-commit` 上全部通过，native 与 js；`src/core` 的 3 块另在 wasm-gc 上通过（`green.sh`，`E/green/summary.txt`）。
  - 修复：`canonical_key` 在名字里的 `\`、`.`、`,` 前加 `\`，空名写作 `\e`，列取 `canonical_target_properties`；`source_key` 换成 `BindingTarget` 后取 `canonical_key`。没有改任何一处比较，没有公开接口的变化。
- 最小 schema 复现（下游报告时必填）：不适用（该任务的验收者查出）。最小 schema 是 `src/async_task_table_target_key_test.mbt` 的 `ttk_schema`。
- 依赖缺陷（仅 C2）：不适用。
