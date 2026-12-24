# JSON nested too deep ends the process

```escaped-defect
issue: #23
tier: full
mechanism: value-codec
module: core, storage, runtime, async_computations, migration
lanes: contract, pg, facade-e2e
status: closed
fix-commit: b68cc060
```

检查半个代理项的修复时登记的 OOS-83。

## Escaped defect

- 症状：`[[[…]]]` 这样一层套一层的 JSON，层数够多时让进程退出，捕获不到：js 是 `RangeError`，native 是段错误。每层只要两个字符，几 KB 就够。
- 证据（`cb308808`）：外部过程的回答、`decode_entity_patch_json`、异步任务的 `args`、拒绝的 `params` 都能走到。每条路量出的最后一个还能走完的层数：

| 最后一个走得完的层数 | js 调试 | js 发布 | native 调试（8 MiB 栈） | native 发布 |
|---|---|---|---|---|
| `decode_*_json`、载荷 | 2868 | 3375 | 45562 | 129675 |
| 外部过程的回答 | 2025 | 2362 | 45562 | 72900 |
| 拒绝的 `params` | 1687 | 2700 | 36450 | 83544 |
| 规范写法 | 2868 | 2362 | 101287 | 72900 |
| `JsonLiteral` | 2250 | 3375 | 42525 | 101287 |
| 核心库的 `==` | 1631 | 1631 | 45562 | 72900 |
| 核心库的 `Debug` | 1181 | 1631 | 39487 | 42525 |

（数组与对象各量一遍，取小的。）

- 层：凡是逐层调用自己来走一个 JSON 值的地方，框架的与核心库的都有。
- 根因：没有规定最多多少层，而走这些值的代码靠调用栈。
- 最近的现有测试：上一条修复的「嵌套 10 万层」三条，只走不逐层调用自己的那几处。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：测试机制正常，缺的是层数这一维。

## 修复

在 `07a101c6`；`2d518884` 补上没有声明类型的文本；复查之后，`cffb0485` 按来源分开两个上限，`35a84bc0` 让报错写明是哪一行，`b68cc060` 改正它在按键投影里可能写错来源的地方。

**规定上限。** 交进来的 JSON，数组与对象最多套 256 层；`parse_json` 最多读 520 层。两个数的理由：框架把收下的值放进自己的对象里再存，读的时候要多几层余地，只有一个数就会收下了却读不回来。520 层最多用掉量出的最小栈（1181 层）的不到一半，256 层不到四分之一；SQLite 自己的 JSON 函数上限是 1000。

**按来源分。** 应用送进来的按 256 层；框架自己写下、自己读回的一律按 520 层。520 是 512 加 8：512 是旧库里已有的值最深还走得通的层数，8 是框架最多包几层（最深的是清单里列的默认值）。第一稿两处用错：外部过程的 `input` 是框架用记录的列拼成的，却按 256 层核对，收下的 256 层的值包了一层就被拒绝；触发器的载荷同样。逐处查了框架自己包了又读的地方：派发的结果、发件箱、外部过程的命令、触发器的载荷、清单按 520 层；极值的状态、按键投影的键、事件行的载荷把 JSON 存成一个字符串，不增加层数；迁移的检查点只有标量。应用交来的任务参数、计时器载荷与处理器的结果仍按 256 层。

**拒绝在哪里。** `parse_json` 是读 JSON 的唯一一处，超过就报错。`json_text` 不报错，这与原来的设想不同：它有 46 处调用在不能报错的地方，而且走到它之前，值已经被逐层复制过，在它那里拒绝挡不住退出。所以值在交进来时核对，用同一个函数、同一个上限，报各处自己的类型化错误：

| 入口 | 错误 |
|---|---|
| JSON 列，写入的每条路（一处：`encode_value_for_column`）；JSON 字典的键 | `InvalidRecord` |
| 声明为 `Json` 的载荷项 | `InvalidPayload` |
| `decode_*_json` 四个函数（整个 JSON 按 520 层，其中的值写入时再按 256 层） | `InvalidRecord`，或包成 `InvalidPayload` |
| 外部过程的 `Completed`；`ExternalProcessCommand::from_json` 的 `input`（按 520 层） | `Storage(InvalidRecord)`；`InvalidConfiguration` |
| 异步任务的参数；`complete_task_as_worker` 的结果；计时器的载荷 | `ComputationFailed`；`Storage(InvalidRecord)`；`ComputationFailed` |
| 没有声明成 `Json` 的载荷项与事件源的载荷，按路径从里面取幂等键、要锁的 `id`、要擦除的主体时，按 520 层 | `InvalidPayload` |
| `after_dispatch` 与提交之后的处理器交回的；`rerun_post_commit` 的上下文 | `ActionFailed`，提交之后的记成这个处理器失败；`PostCommitRerun(InvalidInput)` |
| `MigrationManifest::from_json`；要存的清单（条件可以任意套） | `InstallFailed(phase="manifest")`，按 520 层；第一稿报 `ManifestCorrupted`，而清单没有坏 |

**旧库里已有的。** 没有上限的时候写下的 JSON，超过 256 层的，有计算把它抄到别的行时，抄的那次写被拒绝：`setup()` 起不来，重建 `Transform` 这些行的迁移停下，改那一行的别的列也不成。这是有意的：再抄一份就又多一份读不动的。但第一稿的报错只有列名，找不到是哪一行。现在写明实体与行 id；由别的行产出的，新行还没有写成、查不到，再写明是哪个实体的哪一行产出的；几个来源共用一个键时，写的是胜出的那一个，不一定是这次写的那一个。升级说明给出两种库的查找语句，测试直接跑这两句。

**说明不拒绝。** 拒绝的 `params`、外部过程的 `Failed`：拒绝它们，应用就不知道发生了什么。超过的部分换成一句文字，其余照带。

**不能报错的不再逐层调用自己**：`JsonLiteral` 的复制、`canonical_json_stringify`、`sha256_canonical_json`，以及三个包里各写了一份的 `detached_json`，合成 `@text.copied_json` 一处。

**读不出时走别的分支的地方**逐处看过（54 处），有三处会把太深的当成别的：

- 外部过程的补丁写 JSON 列，读不懂就当作普通字符串存；现在照样交给列，由列拒绝；
- 从载荷的文本里取幂等键、要锁的 `id`，读不懂就当作没有。没有键就不去重，没有 `id` 就不上锁，都不报错。事件源与没有声明的载荷不经过上面 `Json` 项的核对，所以第一稿（`07a101c6`）里读不出的会悄悄失去幂等；现在取的时候报错；
- 按机密键名抹去的那一处，另记一条：`2026-12-24-a-secret-deep-in-json-is-kept-in-a-dispatch-result.md`。

其余的，或者只读框架自己写的固定形状，或者读的是 JSON 列，写入时已经挡住。声明成 `String` 的列里放着太深的 JSON、又按路径往里取的，当作取不到，与别的读不懂的文本相同。

**入口与半个代理项的核对逐个对照。** 那次修复在写之前核对的位置，是现成的入口名单：

| 核对半个代理项的位置 | 这里 |
|---|---|
| `storage/schema_codec.mbt`（解码的四个函数）、`migration/manifest.mbt`、`external_process.mbt`（回答） | 同一处 |
| `storage/atomic.mbt` 的比较与设置，列与字典 | 列的期望值与新值都在 `encode_value_for_column` 拒绝；字典的新值在 `refuse_deep_global` 拒绝，太深的期望值不可能等于收下的值，返回 `false`（257、600、100000 层，两个目标都试过） |
| `runtime/controller.mbt` 的载荷项 | 声明为 `Json` 的在 `validate_payload`；其余的是文本，存成 JSON 里的一个字符串，不增加层数，只在按路径取值时读，见上 |
| 遥测的载荷 | 同一份载荷，文本不增加层数 |
| 驱动的参数、环境变量的名字、内部状态的键、存到库外的大文本 | 不适用：不当作 JSON 走 |

反过来，只有这里核对的：处理器交回的、任务的参数与结果、计时器的载荷、命令的 `input`、重跑的上下文、要存的清单。半个代理项在这些地方由驱动拒绝或替换，太深的到不了驱动就会退出。

**测试**：`src/json_too_deep_test.mbt`：上表的每个入口，257、600 与 100000 层被拒绝、什么都没有写，256 层收下并原样读回；没有声明的载荷与事件源，521 与 100000 层被拒绝，520 层收下，再来一次认得出；后台进程的处理器一直这样回答，直到死信（2026-12-25 起，说出原因的文字在每一轮的报告 `outbox_errors` 里，条目的 `last_error` 只存是哪一种错误，见 `2026-12-24-a-stored-failure-keeps-the-text-of-the-error.md`）；`src/internal/text/text_test.mbt` 的四条；`src/migration/half_a_surrogate_pair_wbtest.mbt` 重建的状态。上一条修复里「嵌套多深都行」的三条，按新的上限改了。

**red-first 证明**

命令是 `bash scripts/escape-proof.sh --target <t> src <ref> "too deep: …"`，native 上逐条跑，修复前 `cb308808`。

| 测试 | 修复前 | 修复后，两个目标 |
|---|---|---|
| `too deep: what is written…` | red：`create_fact of 257 levels: taken` | green |
| `too deep: what is decoded…` | red：`a patch of 600 levels: taken` | green |
| `too deep: the answer of an external process` | red：`answer of 257 levels: taken` | green |
| `too deep: why a process failed…` | red：`257 != 256` | green |
| `too deep: what a handler gives` | red：`a result of 257 levels is taken` | green |
| `too deep: what a task is given…` | red：`arguments of 257 levels: taken` | green |
| `too deep: a text a key…` | red：`interaction of 513 levels: taken` | green |
| `too deep: a handler that answers…` | red：收下了，没有算失败 | green |
| `too deep: JSON in a schema…` | js red：`RangeError`；native 进程退出（SIGSEGV），没有计数 | green |

复查之后加的三条，修复前各是它补的那个提交之前。前一条的 `8efb21c1` 上另加了 `RuntimeError::SequenceExhausted` 的声明，不然同一个包里别的测试编译不过，得到的是编译失败，不算数。

| 测试 | 修复前 | 修复后，两个目标 |
|---|---|---|
| `too deep: a value that was taken goes…` | `8efb21c1`，red：缺 `process 256`，外部过程的命令没有送到 | green |
| `too deep: JSON that is there from before…` | `2b9c2567`，red：错误只有列名 | green |
| `too deep: a migration that makes rows of it again…`（`src/migration`） | `2b9c2567`，red：错误只有列名 | green |

第一张表除最后一条，修复前都停在第一个断言，也就是刚过上限的被收下了；会让进程退出的层数走不到。那些层数由上面的测量给出。

**没有管到的**

- schema 里声明的 JSON（默认值、参数）不在 `Schema::compile` 里核对：它是应用自己的代码，复制与规范写法多深都不退出；写进列时由列拒绝。应用自己拿两个很深的 `Json` 比较或打印，走的是核心库，框架管不到。
- `BoolExp`、`MatchExp` 这样的条件同样能一层套一层，走它们的代码也逐层调用自己。它们不是外来的文本，没有改。

**开销**（0.65 MB 的 JSON，毫秒）：读，native 发布 2.3 → 3.2，native 调试 9.0 → 10.2，js 2.5 → 3.9，其中一部分是原有的半个代理项的核对；写一个 JSON 列多 0.4 至 1.0。
