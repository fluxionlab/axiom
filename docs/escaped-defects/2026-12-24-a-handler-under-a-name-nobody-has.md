# A handler is registered under a name nobody has, or not at all, and nothing says so

```escaped-defect
issue: #23
tier: full
mechanism: error-classification
module: runtime, computations, async_computations
lanes: facade-e2e, contract
status: closed
fix-commit: 455ecc66
```

登记为 OOS-117，与 OOS-46（`2026-12-24-a-registry-computes-by-another-schema.md`）一起收尾。升级时怎么改见 `docs/write-surface-closure/upgrade-notes.md` 第 5.1、6.5 节。

## Escaped defect

- 症状：用拼错的名字登记动作处理器不报错，派发返回成功，什么也没做。同类：
  1. 登记了、schema 里没有的名字：条件、`after_dispatch`、提交后处理器、副作用、另加的副作用看的记录、计算工厂、投递的 topic，全都收下、从不运行。
  2. 声明里点名、没有登记的：副作用在数据提交之后才标为未完成；控制器没有给登记表时，每个计算的列一直是 `NULL`、全局值一直没有；`Ephemeral` 的交互没有动作时什么都不留下。都返回成功。
  3. 登记了但轮不到的：只读执行的 `Get` 上的提交后处理器；与已有副作用同名的副作用；内置算子登记之后再登记的普通工厂。
- 证据（测试输出）：`src/handler_names_test.mbt` 在修复前 10 个全红，native 与 js。
- 层：runtime、computations、async_computations。
- 根因：声明只写名字，函数另外登记，两边对不上时没有一处负责比较。登记只是写进一张表，派发时查不到就当作没有。严格的检查有两处现成的（`resolve_schema_handles(strict=true)`、`verify_handler_closure`），都要应用自己打开。
- 修法：
  1. 登记时与 schema 比较，没有的拒绝（`UnknownHandlerName`），列出相近的已声明名字。
  2. 缺的在 `setup` 写任何东西之前拒绝，一次列全（`HandlersMissing`）；没有执行过 `setup` 的控制器在第一次写派发之前查同一遍；迁移在取锁之前只查计算的那些，它不派发，用不着条件与副作用。计算没有工厂或缺回调一律算缺，`strict` 参数随之删除。
  3. （`beac97d1`）控制器按自己的 schema 建内置计算（`new_controller`），应用不再传登记表，`Controller::new` 带 `Cap`。
  4. 只读执行的交互不收提交后处理器；同名的副作用拒绝；同一算子后登记的工厂生效。
- 最近的现有测试：`src/runtime/handler_closure_test.mbt` 的 `issue 19 baseline: handler-less Custom dispatch is a silent no-op`：它断言拼错的名字被收下，把缺陷写成了预期。
- 逃逸证明：在 `2df2fd0f` 的检出里 `bash scripts/escape-proof.sh src/runtime 2df2fd0f 'issue 19 baseline*'` → `ESCAPE-PROOF: green`，1 个通过。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：当时只就动作这一种定了可选的检查，没有枚举「登记的种类 × 两个方向」。
- 要补的覆盖：
  - `src/handler_names_test.mbt`：每一种登记的未知名字，错误里有名字与相近的名字；缺的一次列全，而且什么表都没建；没有 `setup` 的控制器；没有工厂、缺回调、多余的增量函数；重名、只读、后登记的生效。另有一条反向的：可能正当没有处理器的交互都照旧接受。
  - `src/migration/recompute_write_authorization_wbtest.mbt`：没有工厂的计算，迁移拒绝，行与表都不变，两库。
  - `src/internal/text/text_test.mbt`：相近的判断。
- 类别普查：按名字登记到控制器或工人的东西。

  | 登记 | 未知的名字 | 没有登记 |
  |---|---|---|
  | 动作 | covered | `Ephemeral` 且什么都不会留下的 covered；会留下事件记录的分不清，照旧接受，debt：等交互声明完整写集 |
  | 条件、策略条件 | covered | covered（以前派发时拒绝） |
  | `after_dispatch`、提交后处理器 | covered | 声明里不提，不适用 |
  | 副作用 | covered | covered |
  | 另加的副作用（记录名、重名） | covered | 不适用 |
  | 计算工厂（算子、`Custom` 的名字） | covered | covered |
  | 计算的回调 | 缺了不报错的（字典的增量函数，连同与它一起登记的计划；事件变换的目标行函数）covered；其余不拒绝，一份回调可以给几个 schema 用，拼错时由右边一列报出 | covered |
  | 投递处理器、`ignore_topic` | covered | 原来就拒绝（`require_topic_closure`） |
  | 外部过程处理器 | 原来就拒绝，现在附相近的名字 | 原来就拒绝；几个过程共用一个主题而关掉 `require_topic_closure` 时原来不拒绝，covered |
  | 异步计算的定义 | 原来就拒绝 | `Custom` 原来在 `setup` 拒绝；`Transform`、`KeyedProjection` 不拒绝，covered（见下面第 5 项） |
  | 事务审计回调、`RuntimeHook`、`setup` 与擦除的钩子 | 不按名字，不适用 | 不适用 |

- 查出而不在这里修：`custom_property_types` 在控制器上没有编解码的登记入口；声明 `TelemetryStream` 而控制器没有遥测出口时，事件不发也不报。
- 后续提交：`beac97d1` 控制器自建登记表；`0df1ec9d` 迁移只查计算的那些（`455ecc66` 上还要求条件与副作用，`src/facade_test.mbt` 的第一个测试在那里失败）；12c40915 没有用到的回调也在建表之前拒绝，原来到建表之后才报（测试先断言没有表，得到 8 张）。
- 修复引出的缺陷（检查时发现，合入之前改正）：`455ecc66` 只在派发里查，后台工作者走到那里时已经认领了行。不调 `setup`、只登记自己用到的处理器的工作者，原来正常，变成：计时器每次记一次失败，5 次之后进死信；外部过程每次先运行处理器，再在结算时失败，外面的事重复做了 6 次。原因是把「程序缺登记」当成了「这一行失败」。改法（af2e3959）：
  1. 会写的入口都先调同一个 `Controller::require_ready`，在开事务、认领、运行处理器之前；缺了整个调用报错，写明入口，列全。每个入口只查自己会执行的（`HandledWork`：派发，或只有计算）。
  2. 认领之后才碰到这一类错误（`HandlersMissing`、`UnknownHandlerName`、`KeeperMissing`）的，把本批没办完的行原样放回，不计次数、不进死信，整个调用报错。
  3. 先红后绿：在 `93483296` 的检出里 `bash scripts/escape-proof.sh --target <native|js> src dbbee4b8 'worker handlers: *'` → `ESCAPE-PROOF: red [test-failure]`，9 个全部失败，两端。每个入口缺一样、全缺、只缺无关的，两库；第二层在 `src/async_computations/program_ready_wbtest.mbt`。
  4. 同类再查出一处（e6ba300c 的测试钉住）：没有挂异步计算定义的程序更新它的宿主，派发返回成功，任务没有排进去。触发它的列可以只写在定义里，schema 看不出，所以会写的入口一律先要求有定义（`KeeperMissing`），不等写到那一行。
  5. 上一项只管了没有回调的 `Custom`。`Transform`、`KeyedProjection`，以及登记了当场给值的回调的 `Custom`，没有挂定义时照样漏排任务。`c28fcdd6` 改成三种一样：会写的入口在认领与开事务之前查全部定义，与别的处理器同一个函数（`require_registered`），缺的并进同一份 `HandlersMissing`，写明怎样挂。只读的入口不查；迁移不排任务，也不查，回调也不要（`src/migration/async_values_given_wbtest.mbt`）。`src/async_definitions_needed_test.mbt`：六个入口 × 缺一个或全缺 × 有没有回调，行与计时器都不变；red-first：`bash scripts/escape-proof.sh --target <native|js> src c9c166ec 'async definitions: a program without*'` → `ESCAPE-PROOF: red [test-failure]`，1 个全部失败，两端；只挂定义、没有工作者的程序排进任务而不执行。改写的现有测试：18 个文件里的 42 个原来不挂定义就建库或派发；讲的是别的事的，用测试里的钩子 `tasks_kept` 说明任务由应用自己存，断言不变。`src/async_output_kept_or_refused_test.mbt` 与 `src/worker_handlers_test.mbt` 各一处断言旧错误的，改为新错误；表名撞了的定义在 `setup(Attach)` 上现在当场被拒，原来到第一次写才拒。
  6. 漏掉的原因：改动只看了「派发」这一个入口的结果，没有列出谁会替别人调它、那时手里已经有什么。
- red-first 证明：`bash scripts/escape-proof.sh src 2df2fd0f 'handler names: *'` → `ESCAPE-PROOF: red [test-failure]`，10 个全部失败，native 与 js（`--target js`）；在修复提交 `455ecc66` 上跑。以后的测试用 `new_controller`，在修复前编译不过。
- 改写的现有测试：约 40 个文件原来依赖不报错：处理器登记在 `setup` 之后、声明了计算却没有给登记表。改成登记完整，断言不变；断言旧错误的改为新错误。构造控制器的约 900 处由脚本改写。
- 修复引出的缺陷（检查时发现，合入之前改正，`30377f73`）：存下的错误按种类归类（`src/async_computations/stored_failure.mbt`），新加的 `HandlersMissing` 与 `UnknownHandlerName` 没有列进去，应用自己把它交给 `fail_outbox` 时存成 `ApplicationError`。同查，原来就有的 `SequenceExhausted` 也漏了。
  1. 根因：`StoredFailure::of` 收的是 `Error`，末尾必须有兜底；语言不能把 `Error` 收窄成某一种错误类型，漏一种编译器不说。
  2. 改法：补上三种。`src/async_computations/stored_failure_wbtest.mbt` 对四种错误类型各有一个不带兜底的匹配，新增一种而没有写进去，测试编译不过。
  3. red-first：在 `f469efb2` 上这条测试报出三种都存成 `ApplicationError`；修复后 native 与 js 都通过。从匹配里删去一种，报 `partial_match`。
- 最小 schema 复现（下游报告时必填）：`src/handler_names_test.mbt` 的 `hn_schema`。
- 依赖缺陷（仅 C2）：不适用。
