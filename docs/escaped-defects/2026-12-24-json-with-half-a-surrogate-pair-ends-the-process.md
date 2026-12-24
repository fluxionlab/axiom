# Writing or reading JSON with half a surrogate pair ends the process, on both targets

```escaped-defect
issue: #23
tier: full
mechanism: value-codec
module: core, storage, runtime, computations, async_computations, migration
lanes: contract, pg, facade-e2e
status: closed
fix-commit: 8ffc5696e4a95258433c0fd363e963fe0df6f4cc
```

`2026-12-24-half-a-surrogate-pair-ends-a-native-process.md` 的独立检查查出的。

## Escaped defect

- 症状：文本里有不成对的后半个代理项，它又在开头且后面有 JSON 要转义的字符，或紧跟在要转义的字符后面时，把它写成 JSON 会让进程退出，native 与 js 都一样，捕获不到。最小的输入是 `"\uDE00 said \"hi\""` 与 `"line\n\uDE00"`。
- 证据：检查者在 `42fe12d3` 上从这些入口逐个复现，native 与 js 的进程都退出；下面的红测试也是。
- 影响：派发的载荷、事件源的载荷、带遥测的只读 `Get`、`decode_entity_patch_json`、外部过程的回答，都能由外来的文本让进程退出。后台进程最重：它在处理器回答之后、记下失败之前退出，`attempts` 不增加，条目到期后再领、再退出，进不了死信。
- 层：写 JSON 的每个包。
- 根因：核心库的 `write_escaped` 用 `exact_view` 切出两次转义之间的片段，它在切点落在后半个代理项上时中止，不管前面有没有前半个。`src` 有 74 处直接对外来的值调 `Json::stringify`。
- 最近的现有测试：`src/half_a_surrogate_pair_test.mbt`，`42fe12d3` 上全部通过。它的载荷与列只试了末尾的前半个字符，切点落不到后半个上。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：测试机制正常，缺的是「哪半个、在要转义的字符的哪一侧」这一维。

- **读 JSON 又漏了一次。** 上面只查了写。第二次独立检查在 `e1ad1003` 上发现，`@json.parse` 遇到字符串之外的后半个代理项也中止，两个目标都捕获不到；最小的输入是单独的 `"\uDE00"`，或 `[` 后紧跟它。根因是词法扫描不肯把光标放在后半个代理项上。能从外面走到的：派发与事件源的幂等键（取自 JSON 项里的路径）、翻页的游标、JSON 列与字典的 `atomic_compare_and_set`、`ExternalBlobRef` 列、`MigrationManifest::from_json_string`、`MigrationBatchCheckpoint::from_json_string`、`reserve_sequence_range` 的 `scope_key`。漏掉的原因：两次都从已知的一个函数出发找调用处，没有先列出核心库里会中止的全部函数。下面「核心库的普查」补上。

## 修复

写 JSON 在 `32130ee9`、`bd8f8d61` 与 `1459faa1`；读 JSON 与第二次检查的其余各条在 `8ffc5696`，即元数据所记的。修复自己带来的一处退化（嵌套很深的 JSON）在合入之前由 `cc906a91` 改掉。

- **写 JSON 只有一处**：`src/internal/text` 的 `json_text`。没有半个字符时就是 `Json::stringify`，字节不变；有时原样写出，不中止。74 处全部改用它；剩下的 `stringify` 只有 `json_text` 自己的，与 `storage/atomic.mbt` 里只写数的一处。
- **值：拒绝。** 文本交给驱动的，由驱动拒绝（`22021`），不另设一处。不经过驱动的，在写成 JSON 之前核对，键名也算：
  - 要记进事件的载荷，交互与事件源都是，报 `InvalidPayload`；大文本在交给大对象存储之前就拒绝；
  - `decode_entity_patch_json`、`decode_interaction_payload_json` 与它们在 storage 的两个函数，整个 JSON 一起核对；
  - 外部过程的 `Completed`，整个回答一起核对，报 `22021`。处理器交回的算一次失败，照常重试，最后进死信；
  - `MigrationManifest::from_json`，报 `ManifestCorrupted`。
- **错误与失败原因：换成 `U+FFFD`**，用 `json_without_half_pairs`。外部过程的 `Failed` 说的是为什么失败，也这样处理：拒绝它，这次失败就永远结算不了。
- **遥测。** 载荷写不出来时，以前退回到另一种写法，它不去掉与机密列同名的项，也不把大文本移出去；前一个修复让载荷里的半个字符也走这条路，于是机密值进了 `payload_json`。大对象存储写入失败时本来就走这条路，是更早就有的。现在逐项来写，要去掉的项与存下的载荷用同一份名单（`withheld_payload_items`）；写不出的那一项换成 `{"__axiom_payload_omitted__":true}`，其余照带。
- **读 JSON 也只有一处**：`src/internal/text` 的 `parse_json`，54 处全部改用它；除它以外，框架各包的非测试代码不再引用核心库的 JSON 包，再直接解析就编译不过。
  - 半个字符在字符串**之外**时，那不是 JSON，按解析不了报普通的错误。
  - 在字符串**之内**时照旧读出来，与 `json_text` 原样写出对称，随后由驱动或上面的核对拒绝。若也按解析不了处理，读不懂时走别的分支的几处就会悄悄变样：按键名抹去机密的不抹了，从载荷里取锁与幂等的键的取不到了。
- **嵌套很深的 JSON。** 第三次独立检查在 `aa133936` 上发现：写之前找半个字符的 `json_has_half_pair` 每深一层就多调用自己一次，而写每个 JSON 都先走它，于是没有半个字符的 `[[[…]]]` 也让进程退出，js 从 3400 层起（约 7 KB），native 从 80000 层起；`main` 上能处理，因为核心库的 `stringify` 与 `parse` 不递归。同一文件里写与替换的两个函数也是这样。三个都改成把还没看的放在数组里，不再按层数递归。漏掉的原因：只比较了写出的字节，没有拿核心库能处理的深度来比。
- **比较与设置**：`atomic_compare_and_set` 的期望值、新值与默认值有半个字符的，比较之前就以 `22021` 拒绝，不论结果是否相等。JSON 列与字典的值不由数据库比较，以前中止，或者当作不相等而返回 `false`。
- **迁移的错误**：`MigrationEngine` 的 `migrate`、`generate_migration_diff`、`validate_approved_diff`、`setup`、`create_migration_baseline` 与安装钩子的 `last_error`，交出的错误里每个文本字段都换成 `U+FFFD`，包在里面的下层错误也算。以前处理器抛出 `MigrationError::Storage(…)` 时原样带出。
- **后台进程记下的原因。** 框架的错误以前只记下类型名（`AsyncError.Driver`），看不出为什么。现在遇到 `22021` 记一句框架自己的固定文字，不取错误里的：处理器也能自己抛出这个代码，它的文字可能带着机密。别的错误仍只记类型名。
- **错误文字还剩的 17 处**：`ERStorage` 的 `compile_find_sql`、`find_beyond_cap_ids_in_tx`、`find_first_relation_by_fields_in_tx`，驱动的三个保存点方法，`ManagedWorker` 登记与忽略主题的三个方法，`MigrationFaultInjector::at_phase_name`，`MigrationManifest::from_json_string`，以及动作自己抛出的错误里的 `entity`、`constraint`、`computation` 等字段：框架认得的三种错误，现在每个文本字段都处理。

**测试**

- `src/half_a_surrogate_pair_in_json_test.mbt`：12 种文本（哪半个、开头或末尾、要转义的字符的哪一侧、两个前半、两个后半、反序），放在载荷、事件源、列、文档与回答的值和键名里；`Failed` 的结算；处理器一直这样回答时直到死信；遥测。
- `src/internal/text/text_test.mbt`：七种字符长到四位的全部 2801 种文本，写出来再读回来不变；没有半个字符的，与 `Json::stringify` 的字节相同。
- `src/half_a_surrogate_pair_test.mbt`：错误文字的 17 处加进原有的名单；动作里的 11 种读写、两种请求，改用同样的 12 种文本，原来只有末尾的前半个字符。
- `src/half_a_surrogate_pair_in_json_test.mbt` 里读 JSON 的 4 条：18 种文本（两种半个字符，放在值、数组、键名前后、整个文档之后与字符串之内）进入上面列的每个入口；比较与设置的三个位置；处理器自己抛出 `22021`。
- `src/internal/text/text_test.mbt`：11 种记号长到四个的全部文本，读得出或报错，没有半个字符的与 `@json.parse` 相同；native、js 与 wasm-gc 都跑。
- `src/migration/half_a_surrogate_pair_wbtest.mbt`：默认值生成器抛出的六种错误；重建的状态嵌套 10 万层。
- `src/internal/text/text_test.mbt` 里嵌套 20 万层的一条：找、写、替换与 `fields_without_half_pairs` 都走到，最里面有没有半个字符各一遍；native、js 与 wasm-gc 都跑。`src/half_a_surrogate_pair_in_json_test.mbt` 里异步任务的结果嵌套 10 万层，两种库。
- `src/driver/half_a_surrogate_pair_test.mbt`：`get_env` 的名字。

native 上，失败信息里带半个字符的那一行打不出来，`moon` 就当作没有这条测试，只少报一条，看不出它失败了。所以第二次检查时新写的断言不打印这样的文本；其余的靠条数核对：全部 320 个测试文件里，声明的条数与 native 实跑的相同，只有一条例外，它只在 js 上编译。

**red-first 证明，写 JSON**（修复前 `42fe12d3`；命令是 `bash scripts/escape-proof.sh --target <t> src 42fe12d3 "<测试名>"`，进程会结束，所以逐个跑。修复后是在本分支上用 `moon test -f` 跑的同一批测试）

| 门面的测试 | native，修复前 | js，修复前 | 修复后，两个目标 |
|---|---|---|---|
| `json: a payload with half…` | SIGABRT，没有计数 | 进程退出，没有计数 | green |
| `json: an event with half…` | SIGABRT，没有计数 | 进程退出，没有计数 | green |
| `json: a failure told with half…` | SIGABRT，没有计数 | 进程退出，没有计数 | green |
| `json: a handler that answers…` | SIGABRT，没有计数 | 进程退出，没有计数 | green |
| `json: a document with half…` | red：解码时没有拒绝 | red，同左 | green |
| `json: an answer with half…` | red：补丁用不到的回答没有拒绝 | red，同左 | green |
| `json: telemetry leaves out…` | red：载荷里有机密值与大文本 | red，同左 | green |
| `json: a column with half…`（对照：列不写成 JSON） | green | green | green |
| `a request with half…`（改用 12 种文本） | SIGABRT，没有计数 | 进程退出，没有计数 | green |
| `a write with half…`（改用 12 种文本；对照：列不写成 JSON） | green | green | green |
| `no error that leaves the kernel…`（加了 17 处） | red | red | green |
| `an answer with half… that cannot be read…` | red：当时先读、后报错 | red，同左 | green |

**red-first 证明，读 JSON 与第二次检查的其余各条**（修复前 `e1ad1003`，命令同上，包分别是 `src` 与 `src/migration`）

| 测试 | native，修复前 | js，修复前 | 修复后，两个目标 |
|---|---|---|---|
| `json: a payload whose key is read…` | SIGABRT，没有计数 | 进程退出，没有计数 | green |
| `json: other text with half…` | SIGABRT，没有计数 | 进程退出，没有计数 | green |
| `json: a value to compare…` | red | red | green |
| `json: an entry does not keep…` | red | red | green |
| migration：`an error a migration ends with…` | red | red | green |

`json: a value to compare…` 停在第一个断言，字典返回了 `false`；JSON 列上的中止，是检查者的探针复现的。`json: a payload whose key is read…` 与 `json: other text with half…` 在第一个入口就中止；其余入口（事件源、大文本列、`MigrationManifest`、`MigrationBatchCheckpoint`、`scope_key`）的中止，也是检查者复现的。`recompute_executor.mbt` 与 `scheduled_trigger.mbt` 里读 JSON 的地方也改用了 `parse_json`，没有逐处另写测试。

`json: a document…` 与 `json: an answer…` 在第一个断言就停下，没有走到会中止的那几种文本；从这两个入口中止，是检查者的探针复现的。

**red-first 证明，嵌套很深的 JSON 与 `get_env`**（修复前 `aa133936`，命令同上）

| 测试 | native，修复前 | js，修复前 | 修复后，两个目标 |
|---|---|---|---|
| `internal/text`：`JSON is looked at…` | SIGSEGV，没有计数 | red：`RangeError` | green |
| 门面：`json: the result of a task…` | SIGSEGV，没有计数 | 进程退出（`RangeError`），没有计数 | green |
| migration：`a state that a migration builds again…` | SIGSEGV，没有计数 | 进程退出（`RangeError`），没有计数 | green |
| driver：`no environment variable…` | SIGABRT，没有计数 | green（js 本来就返回 `None`） | green |

检查者的两个探针（任务的结果、迁移重建的状态）在修复后重跑，5000、30000 与 100000 层，两个目标都正常。

嵌套很深的 JSON 在另外几条路上也会让进程退出，`main` 上相同，不是这里带来的，没有改，登记为 OOS-83；后来规定了上限，见 `2026-12-24-json-nested-too-deep-ends-the-process.md`，上面「嵌套 10 万层」的几条测试随之改了。

检查者第二次检查的探针在修复后两个目标上都重跑过：载荷等价比较的 2016 次派发与修复之前逐行相同；读 JSON 的各个入口与对照都只报错，两个目标结果相同；处理器自己抛出 `22021` 时，发件箱里只有那句固定文字，六次之后进死信；迁移交出的错误里没有半个字符。

检查者第一次检查的探针在当时的修复后两个目标上重跑：16 个入口都不再中止；98 种会引用调用方文本的写法（不涉及数据库的在内，SQLite 与 PostgreSQL 各跑一遍）没有一个错误里还留着半个字符；遥测的探针里机密值与大文本都不再出现。

**核心库的普查。** 从核心库一侧列起：先在它的源码里找出判断代理项的地方与会中止的地方，再把框架用到的、以及容易想到的 60 种文本操作各写一个探针，用前半个字符、后半个字符、引号、反斜杠、换行与字母这六种单元，长到三位的全部文本（前后不接与接上 40 个字符各一遍）在两个目标上跑。

| 核心库的函数 | 遇到半个字符 | `src` 里的用处 | 处置 |
|---|---|---|---|
| `@json.parse`、`@json.valid` | 在字符串之外时中止，两个目标 | 54 处 `parse`，不用 `valid` | 全部改用 `parse_json` |
| `Json::stringify` | 后半个紧挨着要转义的字符时中止，两个目标 | 74 处 | 全部改用 `json_text` |
| `@utf8.encode` | native 中止，js 换成 `U+FFFD` | 只在驱动里 | 之前先核对，见前一条台账；`get_env` 的名字第三次检查才发现漏了，现在返回 `None` |
| `exact_view` | 切点在后半个上时中止 | 不用 | 无 |
| `char_length`、`char_length_eq`、`char_length_ge` | 前半个后面不是后半个时中止 | 不用 | 无 |
| 用数组模式匹配字符串（`[c, .. rest]`、`[.. "a", c, ..]`） | 同上，编译器生成的代码用到它们 | 不用；数组模式匹配的都是数组 | 无 |
| `lexscan`、`lexmatch` 与正则 | 光标停在后半个上时中止 | 不用 | 无 |
| 切片 `s[a:b]` | 不中止，也不造出半个：切点落在一对中间时，把这一对整个留在外面 | 切点都在 ASCII 的前缀或分隔符旁 | 无 |
| `split_at`、`unsafe_substring` | 不中止；后者按单元切，切在一对中间会造出半个 | 不用 `split_at`；`unsafe_substring` 只在 `text.mbt` 与内部键的编解码里，切在要转义的字符旁，或逐个单元照抄再拼回 | 无 |
| `trim`、`split`、`replace_all`、`contains`、`find`、`has_prefix` 等、大小写、`rev`、`repeat`、`join`、拼接与插值 | 不中止 | 多处 | 无 |
| 按字符遍历、`to_array`、`get_char`、`code_unit_at`、`StringBuilder` | 不中止，读出半个 | 多处 | 无 |
| 比较、散列、排序、`Map` 与 `SortedMap` 的键 | 不中止，不同的文本仍然不同 | 多处 | 无 |
| `Debug`、`Show`、`println`、`@utf8.decode_lossy` | 不中止；native 的 `println` 会漏掉那一行，见「测试」末尾 | 多处 | 无 |
| 数字解析 `@string.parse_int`、`parse_int64`、`parse_uint`、`parse_uint64`、`parse_double`、`parse_bool`、`parse_bigint` | 不中止，报错 | 不用：整数与十进制数是自己逐字符读的，浮点数经 `parse_json` | 无 |

没有半个字符的文本，放在哪里都不会让 `@json.parse` 中止：12 种单元长到五位的 115462 种都试过，所以事先核对就够了。

我们自己截断文本的只有三处，都不会造出半个字符：物理标识符按字符截到 63 字节（`truncate_utf8_prefix`），迁移的摘要取前 12 位，数字去掉末尾的零。第一处去掉末尾下划线时，把字符数当成了 UTF-16 单元数，名字里有表情符号时会多截；名字后面还有摘要，不会相撞，而且已建的库依赖现在的名字，没有改。

**74 处按去向分**

| 去向 | 处 | 半个字符 |
|---|---|---|
| 语句的参数：列、系统表、内部状态、任务与发件箱的行 | core 的规范写法、storage 的编解码与默认值、computations 的结果与状态键、async_computations、migration、runtime 的幂等记录与载荷 | 原样到驱动，被拒绝 |
| 只在内存里比较或分组的键，与摘要 | `equi_join_hydration`、`scoped_sequence` 的作用域、`sha256_canonical_json` | 原样，不同的文本仍然不同 |
| 交还给调用方的文本 | 翻页的游标、`canonical_json_stringify`、`ExternalBlobDescriptor::to_json_string`、`MigrationBatchCheckpoint::to_json_string` | 原样；再交回来写库时由驱动拒绝 |
| 不经过驱动的值 | 载荷、解码、外部过程的回答、大对象存储 | 写之前核对 |
| 错误文字 | `patch_eval` 四处，`compliance` 抹去机密时一处 | 换成 `U+FFFD`；后者由错误的出口处理 |
| 遥测 | 载荷 | 那一项只说明没带 |

编译 schema 的错误可能原样引用声明里的名字，仍然没有处理：它由开发者写在代码里。

别的原因让进程在处理器运行时退出的，`attempts` 仍然不增加：收回过期的租约时不计数。那是原有的做法，这里没有改。

native 上 `println` 一段带半个字符的文本，不中止，但那一行里它之后的内容不会打出来，有一次整行都没有；只看到这个现象，原因没有查。框架自己不打印外来的文本，错误与遥测里也已经没有半个字符；应用直接打印自己收到的文本时会遇到。

外部过程的 `Failed` 里，两个只差在半个字符上的键名，换成 `U+FFFD` 之后是同一个键，只留下后一个的值。它说的是为什么失败，没有另外处理。
