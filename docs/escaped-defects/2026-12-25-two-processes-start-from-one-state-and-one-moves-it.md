# 两个外部过程从同一个状态开始，一个改了状态，另一个永远办不成

```escaped-defect
issue: #23
tier: full
mechanism: compile-validation
module: core
lanes: compile, facade-e2e
status: closed
fix-commit: 2a885ddd
```

登记为 OOS-130。升级时怎么改见 `docs/write-surface-closure/upgrade-notes.md` 第 7.1 节「同一状态触发的几个外部过程」。

## Escaped defect

- 症状：同一宿主上两个 `ExternalProcessSpec`，`state_property` 与 `trigger_state` 都相同，其中一个的结果改这一列。编译通过，两个都排进发件箱；先办的一改状态，另一个的处理函数一次也不调用，结果写不进来，报告只写 `AlreadySettled`。
- 证据（在 `9bb8202f` 上的探针，SQLite，native）：第一个 `Applied`，第二个的处理函数没有调用，`AlreadySettled(settled_as="done")`。宿主写成视图或合并实体、实际是同一批行的，一样。
- 层：core（`Schema::compile`）。
- 根因：一次尝试算不算数，看宿主行是不是还在它开始时的状态（或它自己 `on_started` 改成的状态）。两个过程共用一列状态，一个推进它，就等于宣布另一个了结。运行时这样判断是对的，它分不出是别的过程推进的，还是动作取消的；错在声明，而编译不看两个过程合起来的意思。
- 为什么现在才显出来：`2026-12-25-an-external-process-that-is-over-is-run-again.md` 让已经了结的尝试不再调用处理函数。在那之前处理函数还都会调用。
- 修法：`src/core/processes_over_together.mbt`。同时成立才拒绝，报 `InvalidExternalProcess`，写明是哪两个、哪个结果、改成什么、三条出路：
  1. 两个从同一条具体记录的同一列、同一个状态开始（状态也可以写在 `trigger_match` 里）；
  2. 一个的 `on_started` 或 `on_completed`，从字面上看把这一列改成空，或改成另一个的开始状态与它自己 `on_started` 的状态之外的值，写在 `If` 的分支里的也算；
  3. 从声明上看得出，两个的开始条件（`trigger_match` 与视图的条件）能同时成立：`src/core/conditions_together.mbt` 在宿主自己的列上找一组值，让两个的条件都确实成立；找不到、或有看不透的部分，就放行。
- 管不到：失败、过期、取消时才改状态的，与条件里有看不透的部分的（经关系的、文字比大小、两列相比、列由声明写或由宿主的 `CheckConstraint` 管着），放行；真有一行让两个都开始、先办的又改了状态的，后办的一个不会被调用，两条发件箱都算办完，不报错（OOS-153）。改成什么由处理函数的回答决定的（`OutcomePath` 等），从声明上看不出，照旧通过，运行时仍会作废另一个；动作自己改这一列的，是应用的意思。`trigger_interaction_names` 不同不算分开，因为进入状态就触发，不看是哪个交互。
- 最近的现有测试：`src/core/external_process_coownership_and_settle_match_test.mbt`，它查状态列能与哪些声明共用，没有问两个过程从同一个状态开始会怎样。
- 逃逸证明：没有单独跑。现有的测试、示例与 README 里没有同宿主、同列、同状态的两个过程（逐个查过），所以没有测试会因它失败。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：每个过程单独都测过，没有「另一个过程也从这个状态开始」这一维。
- 要补的覆盖：
  - `src/core/processes_over_together_test.mbt`，native、js、wasm-gc：该拒绝的，开始与办成两种结果、每一种宿主的名字、看得出能同时成立的条件；该放行的，分得开的与看不出的条件、失败／过期／取消时才改状态的、都不改状态的、由回答决定的。
  - `src/two_processes_of_one_state_test.mbt`，两种库：报错里写的三条出路各走一遍，处理函数都会被调用；两个都不改状态、各写一个不同的交互名的，从一个交互进入状态，两个都办了，所以名字分不开它们。
- 类别普查：几个声明共用一列、一个推进它就使另一个失效的。

  | 声明 | 状态 |
  |---|---|
  | 两个外部过程共用 `state_property` 与 `trigger_state` | covered |
  | 两个外部过程共用 `attempt_fence_property` | 不适用：一列有两个属主，编译已经拒绝（`DuplicateDerivedOwner`） |
  | 触发器或状态机的围栏由外部过程推进 | 不适用：围栏本来就是要由别的声明推进来作废它 |

- red-first 证明：`bash scripts/escape-proof.sh --target <native|js|wasm-gc> src/core 9bb8202f 'a result that moves the state*'` → 三个目标都是 `ESCAPE-PROOF: red [test-failure]`，1 个测试全部失败；修复后通过
- 修复引出的缺陷（检查时发现，合入之前改正，`800d19d5`）：误拒。两种一直能用的，修复后编译不过：只在 `on_failed`、`on_expired`、`on_cancelled` 里改状态的；两个的条件要经关系才分得开的（`owner.kind` 等于 `a` 与等于 `b`）。原来的规则是证明不了分得开就拒绝，与「由回答决定的放行」不一致。
  1. 改法：反过来，从声明上看得出两个会一同开始才拒绝，而且只看 `on_started` 与 `on_completed`。不改状态的在前、另一个 `on_completed` 改状态的，仍拒绝：它靠先后次序才对。
  2. 覆盖：core 测试文件的 `processes of one state that leave each other be are accepted`；`src/two_processes_of_one_state_test.mbt` 加「条件经关系」与「只有失败才改状态」两种，两个处理函数都被调用，两库。
  3. red-first：`bash scripts/escape-proof.sh --target <native|js> src/core 4b793c03 'processes of one state that leave*'` → `ESCAPE-PROOF: red [test-failure]`，1 个全部失败，两端。
- 同一类误拒，自查时又发现一处：两个条件单看能同时成立，宿主的 `CheckConstraint` 却不许有这样的行（`kind` 不等于 `a`、不等于 `b`，而约束只许这两种）。
  1. 改法：约束说到的列当作看不透，放行；状态那一列除外，过程本来就从那个状态开始。`NonNullConstraint` 管着的列不当作可空。
  2. 覆盖：同一个 core 测试文件的 `processes of one state that a constraint may keep apart are accepted`。
  3. red-first：`bash scripts/escape-proof.sh --target <native|js> src/core 800d19d5 'processes of one state that a constraint*'` → `ESCAPE-PROOF: red [test-failure]`，1 个全部失败，两端。
- 并入 `main` 时又查出：`main` 从 `6c4899cb` 起，一张名单多长都行，走它不靠栈（`2026-12-25-a-long-condition-ends-the-process.md`）。这个分支自己新加的三处走法还是一项一层：上面的 `conditions_together.mbt` 与 `processes_over_together.mbt`，以及找出条件点名的处理器的 `src/runtime/handler_names.mbt`（OOS-117）。几千项的条件使 js 进程退出；native 上看到一半就放弃，漏拒。
  1. 改法（`3cbe1f2e`）：都经过 `terms`；岔口记在一张表里，不靠调用。看多少有一个总数，超过的当作看不出，放行。
  2. 覆盖：core 测试文件的 `processes of one state with long conditions are looked at to the end`，两万项的 `And`、五千项的 `Or`，从左连与从右连，写在过程上与写在视图上；`src/handler_names_test.mbt` 的 `handler names: every condition of a long list is asked for its handler`。
  3. red-first：`bash scripts/escape-proof.sh --target <native|js> src/core 946d949b 'processes of one state with long*'` → `ESCAPE-PROOF: red [test-failure]`，1 个全部失败，两端。处理器名字那一条在 js 上使测试进程退出，脚本读不到条数、不给判词；native 上修复前就是绿的。
- 检查时又查出一处误拒（合入之前改正，`7f9fe5db`）：条件写在声明自己写的列上。三个过程从同一个状态开始，两个各写一个结果列，第三个等两个结果都不为空、办成时才改状态：这个检查加上之前三个都办得成，与先后无关，加上之后却被拒绝。两个的条件写在计算出来的列上、实际不会同时成立的，也一样（个数大于零与「一条也没有」、两个个数、个数不会小于零、状态机只有两个状态）。
  1. 根因：找一组值的时候，把声明写的列当成可以取任意值，不管它与别的列、与过程的先后有什么关系。
  2. 改法：`Schema::is_derived_field` 说由声明写的列（计算、外部过程的五种结果与次数列、触发器的补丁，经视图与合并实体的也算），与 `CheckConstraint` 说到的列一样，当作看不透，放行；状态那一列除外。
  3. 覆盖：core 测试文件的 `processes of one state with conditions on what declarations write are accepted`，里面有仍要拒绝的对照；`src/two_processes_of_one_state_test.mbt` 的 `one waits for the results of the others and ends it`（两种先后）与 `computed columns keep them apart`（四种），两库，该调用的处理函数都被调用。
  4. red-first：在 `7f9fe5db` 的检出里跑 `bash scripts/escape-proof.sh --target <native|js> src/core c669d926 'processes of one state with conditions*'` → `ESCAPE-PROOF: red [test-failure]`，1 个全部失败，两端。要在那个检出里跑：并入 `e2b44e25` 之后，别的测试文件在 `c669d926` 上编译不过
- 最小 schema 复现（下游报告时必填）：不适用（合入时查出）。
- 依赖缺陷（仅 C2）：不适用。
