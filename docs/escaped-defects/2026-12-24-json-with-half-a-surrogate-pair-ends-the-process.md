# Writing JSON with half a surrogate pair ends the process, on both targets

```escaped-defect
issue: #23
tier: full
mechanism: value-codec
module: core, storage, runtime, computations, async_computations, migration
lanes: contract, pg, facade-e2e
status: closed
fix-commit: 1459faa16aa6b86b9c0e0602f004c02451b55ca2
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

## 修复

分三个提交：`32130ee9`、`bd8f8d61` 与 `1459faa1`，元数据里记的是最后一个。

- **写 JSON 只有一处**：`src/internal/text` 的 `json_text`。没有半个字符时就是 `Json::stringify`，字节不变；有时原样写出，不中止。74 处全部改用它；剩下的 `stringify` 只有 `json_text` 自己的，与 `storage/atomic.mbt` 里只写数的一处。
- **值：拒绝。** 文本交给驱动的，由驱动拒绝（`22021`），不另设一处。不经过驱动的，在写成 JSON 之前核对，键名也算：
  - 要记进事件的载荷，交互与事件源都是，报 `InvalidPayload`；大文本在交给大对象存储之前就拒绝；
  - `decode_entity_patch_json`、`decode_interaction_payload_json` 与它们在 storage 的两个函数，整个 JSON 一起核对；
  - 外部过程的 `Completed`，整个回答一起核对，报 `22021`。处理器交回的算一次失败，照常重试，最后进死信；
  - `MigrationManifest::from_json`，报 `ManifestCorrupted`。
- **错误与失败原因：换成 `U+FFFD`**，用 `json_without_half_pairs`。外部过程的 `Failed` 说的是为什么失败，也这样处理：拒绝它，这次失败就永远结算不了。
- **遥测。** 载荷写不出来时，以前退回到另一种写法，它不去掉与机密列同名的项，也不把大文本移出去；前一个修复让载荷里的半个字符也走这条路，于是机密值进了 `payload_json`。大对象存储写入失败时本来就走这条路，是更早就有的。现在逐项来写，要去掉的项与存下的载荷用同一份名单（`withheld_payload_items`）；写不出的那一项换成 `{"__axiom_payload_omitted__":true}`，其余照带。
- **后台进程记下的原因。** 框架的错误以前只记下类型名（`AsyncError.Driver`），看不出为什么。现在因文本存不下而拒绝的（`22021`）连文字一起记，它只说是哪一处，不带值。别的错误仍只记类型名：它们的文字可能引用值，补丁由宿主行算出的值、处理器自己抛出的错误都是。
- **错误文字还剩的 17 处**：`ERStorage` 的 `compile_find_sql`、`find_beyond_cap_ids_in_tx`、`find_first_relation_by_fields_in_tx`，驱动的三个保存点方法，`ManagedWorker` 登记与忽略主题的三个方法，`MigrationFaultInjector::at_phase_name`，`MigrationManifest::from_json_string`，以及动作自己抛出的错误里的 `entity`、`constraint`、`computation` 等字段：框架认得的三种错误，现在每个文本字段都处理。

**测试**

- `src/half_a_surrogate_pair_in_json_test.mbt`：12 种文本（哪半个、开头或末尾、要转义的字符的哪一侧、两个前半、两个后半、反序），放在载荷、事件源、列、文档与回答的值和键名里；`Failed` 的结算；处理器一直这样回答时直到死信；遥测。
- `src/internal/text/text_test.mbt`：七种字符长到四位的全部 2801 种文本，写出来再读回来不变；没有半个字符的，与 `Json::stringify` 的字节相同。
- `src/half_a_surrogate_pair_test.mbt`：错误文字的 17 处加进原有的名单；动作里的 11 种读写、两种请求，改用同样的 12 种文本，原来只有末尾的前半个字符。

**red-first 证明**（修复前 `42fe12d3`；命令是 `bash scripts/escape-proof.sh --target <t> src 42fe12d3 "<测试名>"`，进程会结束，所以逐个跑。修复后是在本分支上用 `moon test -f` 跑的同一批测试）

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

`json: a document…` 与 `json: an answer…` 在第一个断言就停下，没有走到会中止的那几种文本；从这两个入口中止，是检查者的探针复现的。

检查者的探针在修复后两个目标上重跑：16 个入口都不再中止；98 种会引用调用方文本的写法（不涉及数据库的在内，SQLite 与 PostgreSQL 各跑一遍）没有一个错误里还留着半个字符；遥测的探针里机密值与大文本都不再出现。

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
