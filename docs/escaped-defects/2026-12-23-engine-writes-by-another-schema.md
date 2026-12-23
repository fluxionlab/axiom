# An engine writes and scrubs by the schema it was built from, not by the controller's

```escaped-defect
issue: #23
tier: full
mechanism: admission-policy
module: async_computations, runtime
lanes: contract, pg
status: closed
fix-commit: 0ca38c85
```

本条在写面关闭任务（`docs/write-surface-closure/`，下称「该任务」）M-04 第 (8) 步查出，登记为该任务评审账本的 N-148，在该步修复。与 `2026-12-22-async-definition-target-not-checked-against-schema.md`（决定 D-12）是同一个道理：应用另外交来的声明，没有与控制器的声明核对就用来定写到哪里。跟踪去向是该任务的设计与账本（价值判断 P-13），不开 issue、不在 issue 上评论。同机制的条目连同本条共 14 条（`grep -l 'mechanism: admission-policy' docs/escaped-defects/*.md`），按缺陷协议第 5 节，合并时在 PR 描述里点出。

第一次修复 `2725e66` 之后，验收查出还有一种登记次序没有关上（账本 N-156 卡片 1），连同原来写在「没有关上的」里的一种（OOS-47），由第二次修复 `dd623595`、`0ca38c85` 关上。

证据目录：`docs/write-surface-closure/evidence/cycle-54/lane-a-engine-schema/`，下面简写为 `E/`；第二次的在 `docs/write-surface-closure/evidence/cycle-55/lane-d/registration/`，简写为 `E2/`；查出它的探针在 `docs/write-surface-closure/evidence/cycle-54/engine-schema/`。

## Escaped defect

- 症状：`OutboxEngine`、`ScheduledTriggerEngine`、`ExternalProcessEngine` 由另一份 schema 建成，再挂到控制器上，不报错，提交照常成功，而写下的是控制器没有声明的内容：
  1. 事实行：同名的外部过程声明了另一个围栏列，控制器声明的围栏列从 3 退回 1，第一次尝试的过期结果被接受并写进宿主。宿主实体不同时，新建一个 `Peer` 使同 id 的 `Job` 的围栏从 3 变成 1。
  2. 框架表：出箱里有没人声明的条目；触发器里有没人声明的一条，另一条按另一列的时间到期。
  3. 机密与个人数据：控制器声明为机密的列以明文进出箱的载荷与错误文本；假名化报告完成，出箱里仍有持有人。
  4. 没有挂接过的引擎同样：`ManagedWorker` 用它写错误文本，应用直接调 `fail_outbox`，都按它自己的那一份找机密列。
  5. 第一次修复之后仍在的：引擎先 `attach` 到自己的控制器，再直接登记到声明不同、没有调用过 `on_setup` 的另一个；或者直接登记到两个。后一个控制器上没有第一阶段的提交（保留期清理）与一部分擦除不被拒绝：
     - 出箱里有它没有声明的条目，它声明的没有。
     - 触发器按引擎的声明重新置位。控制器另有一个同名的触发器，在另一个实体上；它再次触发，把别的行的内容写进一个没有人碰过的事实行。
     - 擦除报告完成，出箱里仍有持有人。
     - 反方向的误拒：只直接登记、声明相同、没有建过库的引擎，每次提交都被拒绝。
- 证据（测试输出）：`src/async_computations/engine_schema_mismatch_test.mbt` 在 `a51f414` 上 20 个测试 18 个失败，另两个是正对照；失败的文字先列数据上的错，再列没有拒绝。SQLite 与 PostgreSQL、native 与 js 相同（`E/red-first.txt`）。第 5 项：`src/engine_registration_test.mbt` 在 `4219524b` 上 5 个测试 4 个失败；出箱在 SQLite 上 126 个登记历史有 152 处不符，其中 57 处该拒绝而没有，85 处误拒（`E2/red-first.txt`）。
- 层：async_computations；第二次的一半在 runtime（登记的入口）。
- 根因（机制，而不是看得见的失败）：三个引擎在构造时各留一份 schema，此后的写、围栏的推进、机密的清除都从这一份取声明。`attach` 只把引擎登记到控制器，`on_setup` 收到控制器的存储而不看它的 schema，提交前与擦除的入口也不看。「引擎的声明就是控制器的声明」只由调用方保证，没有一处核对。第一次修复之后仍在的：登记钩子时没有人把控制器的 schema 告诉它，只收到事务的钩子无从知道自己在为谁运行；而引擎用一个结论同时回答「登记处是不是同一份声明」与「有没有交给过控制器」，`attach` 到别处就替登记处作了答。
- 最近的现有测试（路径；没有则写「无」和应负责的 lane）：`src/async_computations` 中出箱的捕获、出箱的擦除、外部过程的全程、机密清除各一个，过滤式见 `E/nearest-a51f414.txt`。
- 逃逸证明（escape-proof 命令与结果）：`bash scripts/escape-proof.sh --target <native|js> src/async_computations a51f414 '<过滤式>'`，四个测试在两个 target 上都是 `ESCAPE-PROOF: green`：测试跑了，断言了值，但看不见这个缺陷。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：已有测试的机制正常，也覆盖两库与两个 target。每个测试都用同一个 `schema` 建引擎与控制器，没有枚举「引擎的 schema 从哪里来」这一维：另一份、声明相同而另外编译的、从未核对过的、先后挂到两个控制器的。第一次的测试补了这一维，但登记的方式与次序是挑出来的：两个控制器只试了都用 `attach`、都直接登记，没有试先 `attach` 到一个、再直接登记到另一个，也没有把它们与「有没有第一阶段」相乘。所以第二次改为由程序列出全部历史。
- 要补的覆盖（层、推导方法、目标文件）：包级契约测试 `src/async_computations/engine_schema_mismatch_test.mbt`，两库。维度从引擎取声明的位置（`E/schema_reads.txt`）与挂接的方式（`attach`、`register_hook` 加 `setup`、只 `register_hook`、都没有）派生。逐处去掉核对的变体 47 个，都被抓到（`E/variants.txt`）。第二次：`src/engine_registration_test.mbt`，登记方式 × 哪个控制器，一步与两步的全部序列，乘建没建过库，乘每一种会调用钩子的操作；与一个没有历史的引擎留下的整个库逐行比较。变体 57 个，都被抓到（`E2/variants.txt`）。
- 类别普查（修复后；B）：留着 schema、由它做出来的东西、控制器或引擎的类型，由 `E/survey.py` 列出（`E/survey.txt`，28 个）。

  | 类型 | 声明从哪里来 | 状态 |
  |---|---|---|
  | `OutboxEngine`、`ScheduledTriggerEngine`、`ExternalProcessEngine` | 构造时的参数；只在核对过与控制器相同之后才能取得 | covered |
  | `ManagedWorker` | 用应用给的引擎；构造时与它的控制器核对 | covered |
  | `AsyncComputationEngine`、`ControllerBoundHook` | 控制器 | covered by construction |
  | `ManagedRuntime` | 控制器与引擎由同一个值做出 | covered by construction |
  | `Controller`、`ERStorage`、各种上下文与事务范围、`TestWriter`、`MigrationHandlerContext`、`AsyncCleanupHookContext` | 控制器自己的 schema 与存储 | covered by construction |
  | `MigrationEngine`、`MigrationSetupHook` | 不留 schema，取收到的控制器的 | covered by construction |
  | `src/computations` 中由 `builtin_computation_registry(schema)` 做出的 handle：`CustomHandle`、`KeyedProjectionHandle`、`RealDictionaryHandle`、`RealTimeHandle`、`TransformHandle`，以及构造时按 schema 定输出类型的求和一类 | 登记表的参数，没有与控制器核对 | debt：探针证实会存下错的值（`E/registry_probe.txt`），已报该任务的主 agent 登记 |

- 修复：
  - 三个引擎的 schema 换成私有类型 `EngineSchema`（`src/async_computations/engine_schema.mbt`），状态是没有核对过、相同、不同之一，声明只有在「相同」时才取得到。字段换了类型，没有改到的读取不能编译。
  - `attach`、`on_setup` 核对；第一阶段、存计时器、提交前、擦除的入口要求已核对；收控制器的 `drain_due_triggers`、`settle_external_process` 与 `ManagedWorker` 在认领与读取之前核对；`fail_outbox` 只收 driver，要求引擎挂接过。
  - 「相同」是两份 schema 展开的全文逐字相同。不用 `==`，因为 `Json` 的 `==` 不比较数字的写法，而小数列的条件按写法比较。
  - 比较过的另一种做法：没有核对过的引擎调 `fail_outbox` 时照旧按自己的那一份清除。没有采用，因为例外正好落在机密明文上。
- 第二次修复：
  - `RuntimeHook` 与 `PiiErasureHook` 各加一个有缺省实现的方法 `on_registered`，`Controller::register_hook` 与 `register_pii_erasure_hook` 在登记时调用，交给它控制器的 schema。三个引擎在里面核对。
  - 引擎的结论分成两个：只由登记改变的，管只收到事务的钩子；登记与 `attach` 都改变的，管没有控制器可看的 `fail_outbox`。
  - 同一个引擎对象直接登记到两个声明不同的控制器，两边都拒绝：钩子收到事务时仍分不出是哪一边。报错说明各自 `attach`。
  - 不在登记之内、没有改的一种：应用自己的钩子登记在 A，把 `before_commit` 收到的事务交给一个直接登记在 B 的引擎，又不转 `on_registered`，在没有第一阶段的提交上引擎按自己的声明写（`E2/told-probe.txt`）。应用手里有事务连接，本来就能写任何语句；已报该任务的主 agent。
  - 两个旧测试原来断言「只登记过、声明相同的引擎被拒绝」，断言反过来（`02903d6b`）。
- red-first 证明（修复后；命令与结果）：测试先提交（`91158f6`）；`539c813`、`38350ea` 在修复之后加三格，是变体与顾问工具查出的缺口，在 `a51f414` 上同样是红的。`bash scripts/escape-proof.sh --target <native|js> src/async_computations a51f414 'engine schema*'` → `Total tests: 20, passed: 2, failed: 18`，`ESCAPE-PROOF: red [test-failure]`。修复后 `bash scripts/escape-proof.sh --target <native|js> src/async_computations HEAD 'engine schema*'`（HEAD = `38350ea`）→ `Total tests: 20, passed: 20`，`ESCAPE-PROOF: green`。第二次：测试先提交（`58ad8d39`）；`bash scripts/escape-proof.sh --target <native|js> src 4219524b 'engine registration*'` → `Total tests: 5, passed: 1, failed: 4`，`ESCAPE-PROOF: red [test-failure]`；`… src HEAD 'engine registration*'` → `Total tests: 6, passed: 6`，`ESCAPE-PROOF: green`。第 6 个测试守的是原来就成立的一点，在旧代码上是绿的。整个包、别处用到引擎的 30 个测试文件与 `README.mbt.md` 的测试也通过（`E/green.txt`、`E/outer.txt`）。
- 跳过的验证：`ci.sh` 没有在这一路跑。几路工作者共用一台机器与一个 PostgreSQL 容器，完整门禁由该任务的验收者在试合并上跑。
- 最小 schema 复现（下游报告时必填）：不适用（读码与探针查出）。
- 依赖缺陷（仅 C2）：不适用。
