# 载荷里实体的机密列，换一种传法就存下或告诉别人

```escaped-defect
issue: #23
tier: full
mechanism: admission-policy
module: core, runtime
lanes: facade-e2e, contract
status: closed
fix-commit: 4b369a86
```

## Escaped defect

- 症状：载荷项声明为 `EntityRef("Card")`，`Card.pin` 是机密列，应用传来整个对象。
  - 动作带着载荷报错，错误里是 `pin` 的明文；提交后处理函数与审计回调收到的 `interaction_ctx.payload` 里也有；提交后处理函数报的错，连同明文写进 `post_commit_phase.failures`。
  - 声明了 `is_ref=true` 却传来整个对象，或者实体里再嵌一层关系的对象（`owner.cards[].pin`），事件行与遥测里是明文。
  - JSON 多一个逗号，读不懂，就原样存进事件行。
- 证据（测试输出，SQLite 与 PostgreSQL，native 与 js 相同）：见下面的红证明。
- 层：core（哪些项是带机密的记录）、runtime（载荷的四个出口与错误）。
- 根因（机制，而不是看得见的失败）：`15169191` 只让存事件行与遥测的那一处去掉实体的机密列，而且只看声明时写着「不是引用」的项的最外一层。其余几处各有一份只认项的名字的代码，读不懂的内容当成「没有机密」。
- 最近的现有测试（路径；没有则写「无」和应负责的 lane）：`src/secrets_in_what_is_stored_test.mbt` 的 `secrets in what is stored: an entity in the payload of an event`，只查库里的表，只有合法的 JSON，只有一层。
- 逃逸证明（escape-proof 命令与结果）：`bash scripts/escape-proof.sh --target native|js src 2c04b0d6 'secrets in what is stored: an entity in the payload of an event'` → native 与 js 都是 `ESCAPE-PROOF: green`，1 条通过。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：没有把「记录可以怎样传来」与「载荷从哪里出去」列成维度。
- 要补的覆盖（层、推导方法、目标文件）：`src/secrets_in_a_record_of_a_payload_test.mbt`，两种库。十一种传法（对象、列表、文本的列表、文本的文本、只声明 id、沿关系、沿关系且在文本里、沿关系再绕回来、写在 `&` 下面、写在 `link` 下面且在文本里、关系本身）乘三种派发（交互、业务事务、事件源）乘每个出口（事件行、遥测、提交后处理函数、审计回调、`rerun_post_commit`、错误）；七种读不懂的内容；看着不像 id 的 id 照收。`src/core/payload_reads_test.mbt`：沿关系走到的机密列，计算不能读。
- 类别普查（修复后）：

  | 载荷出去的地方 | 状态 |
  |---|---|
  | 事件行、转存到外部存储的项、遥测 | covered（转存没有单独的用例，去掉在转存之前） |
  | 提交后处理函数、`rerun_post_commit`、审计回调 | covered |
  | 动作与审计回调的错误，`post_commit_phase.failures` | covered |
  | 条件、策略、动作、`after_dispatch` | 照原样给：在事务之内，要用 |
  | 计算从事件行读 | 编译拒绝，沿关系走到的也拒绝 |
  | 幂等键 | 编译拒绝 |

- 现在的做法：编译时把每个实体、每个关系的机密列与通往机密的关系排成一张平的表（`CompiledSchemaPlan.secret_records`，互相用编号指着，关系可以绕回来）。载荷里的记录只由 `record_text_without` 一个函数沿这张表走，既交出去掉之后的内容，也交出见过的机密值；`collect_secret_values_from_context` 与 `redact_interaction_context_secrets` 都用它。读不懂的在准入时以 `InvalidPayload` 拒绝，不带原文；`rerun_post_commit` 不经准入，读不懂的整项不交出去。
- 同一处的两个后续，由复查查出，修在 `7488fbb5`：
  - 关系的机密列原先直接并进对端实体的机密列。对端实体有同名的普通列时，那一列从事件行与各个回调里悄悄丢了（`4b369a86` 引入，没有发布过）；写在 `&` 或 `link` 下面的关系列则没有去掉。现在对端实体自己声明的列、`id` 与关系属性都照实体的声明，`&` 与 `link` 指向关系这条记录。
  - 提交后处理函数与审计回调收到的载荷，最外层的项原先按「与任何机密同名」去掉，另一个交互的机密项叫 `token`，这个交互的普通项 `token` 就收不到。现在与事件行用同一份 `PayloadSecrets`。
  - 回归测试：`what is no secret in a record of a payload is kept, whatever it is called`，与前面几条里新加的两种传法；`src/core/payload_reads_test.mbt` 两条各加了用例。
  - red-first：`bash scripts/escape-proof.sh --target native|js src 887d8ceb '*a record of*payload*'` → native 与 js 都是 `ESCAPE-PROOF: red [test-failure]`，4 条里 3 条失败，读不懂的那一条本来就对（测试取自 `7488fbb5`；下一条相同）。
  - red-first：`bash scripts/escape-proof.sh --target native|js src/core 887d8ceb 'a computation can*in an event*'` → native 与 js 都是 `ESCAPE-PROOF: red [test-failure]`，2 条全部失败。
- 同一处的第三个后续，也由复查查出，修在 `8eda38d5`：
  - 症状：关系声明在视图上（`OpenCard.vault`），载荷项声明为它的实体（`EntityRef("Card")`），`vault.pin` 的明文照样存进事件行、交给回调、写进错误。基表、同基的另一个视图、合并实体、它的输入与输入的视图，任何两个名字之间都一样；关系自己的机密列、从别的关系走进来的，也一样。计算声明读这样的路径，也没有拒绝。
  - 根因：存储层把关系登记在表上，同一张表的每个名字都认得；`SchemaSecrets` 另有一份规则，只从视图走向实体、从合并实体走向输入，不反过来。
  - 现在的做法：哪些实体名是同一张表、一条关系在哪一端叫什么，只由 `Schema::entity_tables` 与 `Relation::ends` 回答，存储层的表映射与 `SchemaSecrets` 都用它们。两个名字各有一条同名的关系，原来两条的机密都去；这样的声明现在编译不过（OOS-147，随 OOS-35、104 关闭），那个分支已删。
  - 回归测试：`src/secrets_under_every_name_of_a_table_test.mbt`，两种库。十二个名字（实体、视图、视图的视图、合并实体、以视图为输入的、嵌套的）乘声明在每个名字上的关系，再加从对端走进来的，乘三种派发与每个出口；计算的读取乘同样的格子。该去哪些不写在测试里，由存储层回答：它在这个名字下读得到的就要去，读不到的照原样留着。
  - red-first：在 `a1fe6f0e` 上只换上这个测试文件与它用到的 `src/secrets_in_a_record_of_a_payload_test.mbt`，SQLite，native 与 js 都是 3 条全部失败，都红在断言上：第一条列出每个出口多出来的机密，第二条列出没有拒绝的路径。
  - 幂等键的摘要用的是同一份，因此只差这种机密的两份载荷以前得到 `PayloadMismatch`，短的机密能从摘要试出来。回归测试 `a secret behind a relation makes no payload another one, under no name of the table`，在 `2f0e4b8b` 加上；在 `a1fe6f0e` 上，SQLite，native 与 js 都失败，红在断言上。
  - `bash scripts/escape-proof.sh --target native|js src a1fe6f0e 'a secret behind*'` → native 与 js 都是 `ESCAPE-PROOF: red [test-failure]`，两种库，4 条全部失败（测试取自 `2f0e4b8b`）。
- 同一处的第四个后续，修在 `2f0e4b8b`：
  - 症状：事件源与交互同名，交互把 `token` 声明为普通的项，另一个交互有机密项也叫 `token`。经事件源来的载荷里 `token` 照样不存、不交给回调，也不进摘要：两次通知只差 `token` 时，第二次得到 `Replayed`，没有办，也没有人知道。
  - 根因：事件源的顶层项总是按名字去，不看同名交互的声明；实体里的机密列却照它的声明去，同一份载荷用了两种规则。
  - 现在的做法：有同名交互的，与那个交互完全相同；没有的，仍按名字去。事件行、遥测、回调、摘要与编译时对计算读取的检查都用这一份。
  - 回归测试：`what is no secret in a record of a payload is kept, whatever it is called` 加了没有同名交互的事件源；新加 `what is no secret in a payload makes it another one, whatever it is called`；`src/core/payload_reads_test.mbt` 两条各加一格。
  - red-first：在 `cee0c5d4` 上只换上这三个测试文件，SQLite，native 与 js 相同：`src` 的 9 条里失败的正是上面两条，`src/core` 的 2 条里失败的是 `a computation can read in an event what is no secret`，都红在断言上。
  - `bash scripts/escape-proof.sh --target native|js src/core cee0c5d4 'a computation can*in an event*'` → native 与 js 都是 `ESCAPE-PROOF: red [test-failure]`，2 条里失败 1 条（测试取自 `2f0e4b8b`）。
  - `bash scripts/escape-proof.sh --target native|js src cee0c5d4 'what is no secret in a*'` → native 与 js 都是 `ESCAPE-PROOF: red [test-failure]`，两种库，2 条全部失败（测试取自 `2f0e4b8b`）。
- 不在本条：机密标记只写在合并实体或视图上的，归 OOS-103；关系以另一个关系作端点的，归 OOS-146，也就是 OOS-16。
- red-first 证明（修复后；命令与结果）：
  - `bash scripts/escape-proof.sh --target native|js src 2c04b0d6 '*a record of*payload*'` → native 与 js 都是 `ESCAPE-PROOF: red [test-failure]`，3 条全部失败（测试取自 `887d8ceb`）。
  - `bash scripts/escape-proof.sh --target native|js src/core 2c04b0d6 'a computation cannot read a secret in an event'` → native 与 js 都是 `ESCAPE-PROOF: red [test-failure]`，1 条，失败（测试取自 `4b369a86`）。
- 最小 schema 复现（下游报告时必填）：不适用。
- 依赖缺陷（仅 C2）：不适用。
