# 运行期复评 c48 · 取数与试跑

读的是任务分支 `06c2e25`、A 路分支 `8d22dcf`（`src/` 定稿 `7b1c270`）与其中的第 48 圈 A 路验收记录 `evidence/cycle-48/lane-a/acceptance.md`。
运行都在评审自己暂存子目录里 `7b1c270` 的克隆上做，native 与 js 的 PostgreSQL 用隔离容器 `127.0.0.1:55439`。

## 1. 卡片 4 的复现（`04-card4-probes.txt`）

- 第 48 圈 A 路验收者的两个探针，评审在 `7b1c270` 上重跑，native，两库。
  - 根包探针：定义 `Properties(Acct, ["name,note"])`，`register`、`attach`、`setup`、建宿主都被接受；引擎的表是 `_AsyncTask_Acct_name,note`，有一行 `pending/h1`；声明的 `_AsyncTask_Acct_name_note` 不存在。两库相同。
  - 迁移探针：删掉该计算的迁移被接受，引擎那张表里的 `pending`、`success` 两个任务留下；对照 `["name", "note"]` 清空。两库相同。
- 与验收者的输出一致。

## 2. 同一个键的使用者（N-77 (A4)）

非测试代码里 `source_key()` 与 `canonical_key()` 的使用（`git grep`，`7b1c270`），按「比较的两侧有没有一侧来自应用」分组。应用给出的目标只有三种来路：异步定义的目标（`AsyncComputationDef::new`）、工厂 handle 的自报、按声明注册交来的 handle 的自报。

- **一侧来自应用（受键不单射影响）：**
  - `src/async_computations/engine.mbt:266` `pin_refusal`：定义的 `source_key` 查 `controller_tables` 的表（键是绑定的 `canonical_key`，`:169`）。卡片 4。
  - `engine.mbt:236` `collision_refusal`：定义的 `source_key` 与声明的任务表所属目标比较。键相撞时把「另一个目标」判成「同一个目标」，少拒。
  - `src/runtime/protocol.mbt:1600`–`:1617` 与 `:1233` `schema_declares_async_computation_on`：按声明注册的 handle 按键放行并钉住自报的原值。根包探针里 `setup` 被接受即经过这里。
  - `protocol.mbt:1386` `reported_target_is_declared`（D-11，M-03 已锁定）：工厂 handle 的自报按键对声明。探针（`03-*`）在 `7b1c270` 上：自报 `["name,note"]` 对声明 `[name, note]` 被接受，钉住的值是 `["name,note"]`；自报 `["a,b", "c"]` 因键不同被拒。
    - 后果（读码，未端到端运行）：属主检查 `require_property_owner` 等按列名逐个比较，钉住 `["name,note"]` 之后经属主方法写 `name`、`note` 会被拒，是变窄不是变宽。但它违反 D-11 自己的文字「要求这个值落在声明之内——等于绑定的目标」。
  - `protocol.mbt:1595` `covered_targets`：直接注册的 handle（能力参数加闸，模块之内）按键覆盖声明的绑定，键相撞时绑定的工厂 handle 被跳过。只在模块之内可达。
- **两侧都来自已编译的声明或清单（标识符，不受影响）：** `protocol.mbt:1623`、`:1642`、`:1657`–`:1681`；`engine.mbt:169`；`src/core/open_schema.mbt:76`；迁移 11 处（`manifest.mbt:3129`、`recompute_executor.mbt:1319`、`:1491`–`:1537`、`:3070`、`state_machine_migration.mbt:20`、`ddl_executor.mbt:739`、`:770`、`:822`）。`recompute_executor.mbt:3070` 取的是调度器里钉住的 handle 的目标，键单射之后与声明同一身份。
- **另外自己拼键或解析键的代码**（不经这两个函数）：`src/core/compile.mbt` 手拼的 `property:` 依赖键（标识符）；迁移清单的 `data_context`（`recompute_executor.mbt:1305`，自己的逗号编码，输入来自声明，已持久化，改它属清单格式，N-75）；`src/runtime/scheduler.mbt:80`–`:125` 与 `controller.mbt:1318` 按前缀解析依赖键。输入只来自已编译的声明时不受影响；交第 (6a) 步的普查逐处写明。
- **编码本身：**
  - `Global`、`Entity`、`Relation`：前缀加整个名字，单射。
  - `Property`：`property:` + 记录 + `.` + 属性。两段都不含 `.` 时单射；定义的两段不校验，`Property(entity="A.b", property="c")` 与 `Property(entity="A", property="b.c")` 同键。声明一侧是标识符，所以对声明比较时不会误放行（验收者的分析），但键本身不单射。
  - `Properties`：列用 `,` 连接，含 `,` 的列可以拼出另一组列的键（卡片 4）。

## 3. 试改（`01-trial-injective-key.diff`）

- `BindingTarget::canonical_key`：`Property` 与 `Properties` 的记录与列，分隔符 `\` `.` `,` `[` `]` 前加 `\`，空串写作 `\e`；列经 `@core.canonical_target_properties`（去重并排序）。
- `ComputationTarget::source_key`：换成 `BindingTarget` 后取 `canonical_key`，编码只剩一处。
- 标识符不含这些字符，所以已编译的绑定的键与默认 id 逐字节不变。
- 只作参考，不是定稿；函数名带 `rc48_` 前缀。

## 4. 全称检查（`02-property-check_wbtest.mbt.txt`，定稿是顾问之后的版本）

白盒测试，放在 `src/async_computations`。schema 在 `Acct` 上声明四个异步计算：`Properties [name, note]`、`[nc, nbx]`（列名长度不同）、`[a, b, c]` 与 `Property x`，配置都是 `ByComputationGlobal`。生成 20,000 个目标（`mulberry32`，种子 48），另加 10 个固定写法（卡片 3、卡片 4 的各种形态）。
- 生成：
  - 四成是声明列表的变形：换序、重复一列、把一列换成记号、把相邻两列用 `,` `.` `_` `]` `\` 之一拼成一列；四分之一换记录名。这一部分保证放行的样本足够多。
  - 两成 `Property`，一成 `Global`、`Entity`、`Relation`，三成任意 `Properties`（0–4 列，取自记号）。
  - 记号：声明的列名、含 `,` 的拼接、`name_note`、大小写不同、空串、`,` `]` `[` `.` `\` `.[` `],[` `\,`、`e`、`\e`、`name,\e`、超过 63 字节的名字；记录名含 `.`、`.[`、`\`、空串、大小写不同。
- 每个定义经 `AsyncComputationEngine::register` 注册到一个新引擎，再交给语句位置调用的同一个准入函数 `admission_refusal`（撞名检查加钉住）。
- 断言：
  - (1) 放行的定义恰有一条异步绑定与它结构上是同一个目标。结构身份在测试里独立算出（种类、记录、列的集合排序后的数组），按值比较，不经任何字符串编码。
  - (2) 引擎为这个定义实际持有的任务表名（`engine.task_table_name(id)`）与新鲜度键（取引擎持有的定义），等于那条绑定推出的（绑定一侧也是迁移取名所用的推导）。
  - (3) 全部目标上键相等 ⇔ 结构身份相等，两个方向都查。
  - (4) 放行的样本不少于 1,000 个。
- 结果：

  | 树 | 目标 | 放行 | 失败 | 键冲突 | 不同的键 / 不同的身份 |
  |---|---|---|---|---|---|
  | `7b1c270` | native、js | 3,642 | 170 | 4,291 | 4,895 / 5,070 |
  | `7b1c270` + 试改 | native、js | 3,477 | 0 | 0 | 5,070 / 5,070 |
  | 试改 + 任务表名改回原列序（V-name） | native | 3,477 | 1,223 | 0 | 5,070 / 5,070 |
  | 试改 + 新鲜度键改回原列序（V-fresh） | native | 3,477 | 1,223 | 0 | 5,070 / 5,070 |

  - 在 `7b1c270` 上的失败是 (1)，例如 `["name,note"]`、`["a,b", "c"]`、`["a", "b,c"]`、`["a,b,c"]`、`["nbx,nc"]`（`02-property-check-7b1c270.txt`）。
  - 两个变体上的失败是 (2)，例如 `[note, name]` 推出 `_AsyncTask_Acct_note_name` 对绑定的 `_AsyncTask_Acct_name_note`（`02-property-check-variants.txt`）。所以 (1)(2) 两条断言都各自红过。
- 顾问之前的一版只调用 `pin_refusal`、在两侧重算名字、没有变形的样本，放行只有 17 个；它在 `7b1c270` 上 50 处失败（只有 (1)），试改上 0 处，也在第 6 节的全量里。顾问指出 (2) 从没红过、名字是重算的、放行样本太少，定稿改了这三处。
- 写检查时评审自己的结构身份起初也不单射（拼成字符串时 `[""]` 与 `[]` 相同），由 (3) 报出。定稿按值比较，作索引的字符串用长度前缀。

## 5. 卡片 4 的探针在试改上（`04-card4-probes.txt`）

- 根包探针，两库：`register`、`attach` 被接受，`setup` 被拒，报错是 schema 在 `properties:Acct.[name\,note]` 上没有异步计算绑定（按声明注册一处）。两库都没有建出 `_AsyncTask_Acct_name,note`。探针随后因 `setup` 抛错而停下，这是探针自己假定 `setup` 成功。
- 迁移探针（评审的改写，`04-card4-migration-probe-review-form_wbtest.mbt.txt`：把探针自己往引擎表里插任务的语句包进 `try`），两库：
  - `["name,note"]`、`["a,b", "c"]`：钉住在任务表的任何语句之前拒绝，引擎的表不存在，迁移照常；
  - 对照 `["name", "note"]`：被接受，删掉该计算的迁移清空它的任务。
- D-11 探针（`03-*`）：`["name,note"]`、`["a,b", "c"]` 被拒；`["note", "name"]`、`["name", "note", "name"]` 被接受，钉住的是自报的原值（复评 c46 (A4)，归第 (6a) 步）。

## 6. 全量（`05-trial-full-runs.txt`）

`7b1c270` 加试改，再加三个探针文件：`moon check --deny-warn` native 与 js 通过；`src/core` wasm-gc check 与 test 82 个通过；native 全量 920 个通过（917 加 3），js 全量 887 个通过（884 加 3）。

只有试改、不带探针文件时：`moon info` 之后没有任何 `.mbti` 变化，`moon fmt --check` 通过（`06-trial-info-fmt.txt`）。

## 7. 没有做的

- 没有运行完整的 `ci.sh`：探针文件不过格式检查。它的各段由第 6 节分别跑过（格式、接口文件、两个目标的检查与全量、wasm-gc）。
- D-11 探针与卡片 4 的探针只跑了 native；全称检查跑了 native 与 js。
- D-11 钉住 `["name,note"]` 之后的后果没有端到端运行。
- 已部署库上 shortlex 记名与新推导不一致时，新代码第一次迁移的表现（OOS-26）没有运行。
- OOS-27 里「旧引擎写进别人的表」没有运行。
