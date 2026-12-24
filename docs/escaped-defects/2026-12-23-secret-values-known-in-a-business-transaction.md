# Errors of a business transaction carried secret values the kernel had already come to know in it

```escaped-defect
issue: #23
tier: full
mechanism: admission-policy
module: runtime
lanes: contract, pg
status: closed
fix-commit: 99ab94f2f448ffe899713a08a9df891326bf3499
```

本条是写面关闭任务（`docs/write-surface-closure/`，下称「该任务」）M-06 第 (5) 步的执行结论：裁定业务事务的测试单元时读代码看出，随后用测试确认。同机制的既有条目 13 条，加本条 14 条（`grep -l 'mechanism: admission-policy' docs/escaped-defects/*.md`）；按缺陷协议第 5 节，合并时在 PR 描述里点出。

修复与跟踪：跟踪去向是该任务的设计与评审账本，不开 issue、不在 issue 上评论（该任务价值判断 P-13）。

证据目录：`docs/write-surface-closure/evidence/cycle-54/lane-b-step5/secrets/`，下文写作 `S/`；第二次修复的在 `docs/write-surface-closure/evidence/cycle-55/lane-b/secrets/`，写作 `S2/`。

修复分两次。第一次 `31b49d1`（第 54 圈）把事务一侧收成一份只增不减的名单。验收发现派发一侧还有漏口：派发失败时，它的变更事件里的机密值是否进名单，由各个出口各写一遍，漏了两处（`docs/write-surface-closure/evidence/cycle-54/lane-b-step5-acceptor/acceptance.md` 卡片 1）。第二次（第 55 圈）是 `a5ecbc5` 与 `99ab94f`，见「第二次修复」。`fix-commit` 指后一次的末个提交。

## Escaped defect

- 症状：业务事务交给调用方的错误里，出现内核在这个事务里已经知道是机密的值，明文。两种来历：
  1. 保存点里读到的机密值，保存点回滚之后又出现在后来的错误里；
  2. 派发得到的机密值：载荷里的，准入条件读到的，处理器读到或写下的。派发之后，应用持有这些值，事务体、保存点、后一次派发报错时带上它们，都没有脱敏。
- 证据（测试输出）：`src/runtime/business_transaction_known_secrets_test.mbt` 在修复前的 `dfa9e17` 上两个测试块都失败，报出 44 格，例如 `"payload | transaction body | leaked paid-in-77"`（`S/red-dfa9e17-native.txt`、`red-dfa9e17-js.txt`，两个目标报出的格相同）。
- 层：runtime（`src/runtime/business_transaction.mbt`，与 `src/runtime/controller.mbt` 的 `Controller::execute_readonly_get_dispatch`）。
- 根因（机制，而不是看得见的失败）：事务只记自己的读方法返回的机密值，并把这份名单当成随保存点回滚的写入记录：回滚时截短。派发另有自己的名单，只用来清洗它自己的错误，结束时丢掉；只读 `Get` 连这一份都没有交给派发。名单要回答的是「应用可能已经看到什么」，这件事不随回滚撤销，也不随派发结束而撤销。
- 与删除直写方法的关系：第二种来历不是删除造成的，在 `e225a67` 上就有。但直写方法原来把自己写下的机密值记进事务的名单，事务体与保存点的错误因此脱敏；该任务删去直写（`8adf0d1`），应用改经派发写同样的值，这层保护就没有了，直到本条修复。
- 在 `e225a67` 上的情况（`S/baseline-e225a67-native.txt`、`-js.txt`；测试只加了两种直写来源、把播种改回 `Controller` 的写方法，差异在 `S/baseline-test-adaptation.diff`）：下表的格在 `e225a67` 上与 `dfa9e17` 上同样失败，都是既有的；直写来源另列。

  | 来源 | 事务体 | 保存点 | 保存点回滚之后的事务体 | 后一次派发 |
  |---|---|---|---|---|
  | 五个读方法 | 有保护 | 有保护 | 泄漏 | `find_relations` 泄漏；其余四格有保护，因为后一次派发的准入条件自己也读到同一个值 |
  | 派发（载荷、处理器读、处理器写；成功、失败） | 泄漏 | 泄漏 | 泄漏 | 失败的派发的载荷与写入泄漏；其余同上 |
  | 准入条件（只读 `Get`、写；准入、条件拒绝，只读 `Get` 另有数据策略拒绝） | 泄漏 | 泄漏 | 泄漏 | 同上，有保护 |
  | 直写 `create_fact`、`update_fact`（方法已删除） | 有保护 | 有保护 | 泄漏 | `create_fact` 泄漏；`update_fact` 同上，有保护 |

  另三格不分来源，在 `e225a67` 上也泄漏：事务的读方法读到的值，由 `after_commit` 钩子、`post_commit` 处理器、随后的保留清理报出。审计回调的错误有保护。
- 最近的现有测试（路径；没有则写「无」和应负责的 lane）：`src/runtime/v21_secret_pii_runtime_test.mbt` 第 5 段。它让事务体用 `find_one` 读一个机密列再报错，断言已脱敏。
- 逃逸证明（escape-proof 命令与结果）：`bash scripts/escape-proof.sh src/runtime dfa9e17 'runtime: SecretPii full-channel*'` → `Total tests: 1, passed: 1`，`ESCAPE-PROOF: green`（`S/nearest-dfa9e17-native.txt`）。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：现有测试只有「`find_one` × 事务体报错」一格。值的来历与错误的出口各是一维，都没有枚举。
- 第二次修复：
  - 症状：派发失败，机密值只在它的变更事件里（更新、删除返回的旧行，钩子返回的事件，擦除删除的行，计算写下的值）时，下列情形的错误是明文。第 1、2、5 种在 `e225a67` 上相同（验收记录卡片 1 与「不阻塞的记录」3）；第 3、4 种没有在 `e225a67` 上试。
    1. `auto_erase_subject` 取不到主体；
    2. 尾段的擦除做到一半失败，擦除自己的事件随失败丢掉；
    3. 第 1 阶段后一个钩子失败，前一个钩子返回的事件丢掉；
    4. 计算在失败的那一步里写的值：`Scheduler::propagate_with_async_hooks` 到一步做完才把这一步的事件交给调用方；
    5. 后一次派发的 `after_dispatch_context` 只按这次派发自己的名单脱敏，返回值与 `_DispatchIdempotency_.context_json` 里是事务早先知道的机密值的明文。

    1 至 4 不只在业务事务里：顶层派发自己的错误走同一段代码；事件源的派发（`dispatch_event_source`）有同样的漏口，一并修好。
  - 根因：「失败时登记事件里的机密值」由每个出口各写一遍，新加的出口默认是漏的。
  - 修复：`Controller::with_attempt_events` 建一个事件数组交给一次尝试，尝试在任何一处失败，都在这一处登记数组里的机密值，再脱敏错误；派发与事件源都用它，各出口自己的登记删去。会随失败丢掉的事件改为失败时也放进这个数组：第 1 阶段一波、擦除、传播中失败的那一步。业务事务里的派发直接用事务的名单，不再另建一份、结束时并入。
  - 逃逸类别：仍是 B1 缺维度。缺的两维是「值只在事件里」与「派发失败在哪一段」。证明：把「处理器报错时登记事件」去掉，第一次修复之后的全量测试没有一个失败（验收者的变体 AV5）。
- 要补的覆盖（层、推导方法、目标文件）：runtime 包黑盒 `src/runtime/business_transaction_known_secrets_test.mbt`，SQLite 与 PostgreSQL 各一个测试块。第一次修复时，来历由 `BusinessTransactionScope` 在 `src/runtime/pkg.generated.mbti` 里的方法与派发的各阶段列出，16 种；出口 4 种；逐格核对。这样列只看得到应用经手过的值，看不到只在事件里的，也看不到从来不登记的读；现在按「值从哪里进来」列，见下面的普查表。另有由内核回调报错的出口：派发自己的准入条件、审计回调、`after_commit`、`post_commit`、保留清理。准入条件一格与只读 `Get` 返回值一项在修复之后加（`c55b5f8`、`ae42a46`），它们守的规则在修复之前就成立。第二次修复加三项，都是两库 × native 与 js：
  - `src/runtime/dispatch_event_secrets_test.mbt`：值怎样进到事件里（更新返回的行、删除返回的行、被替换的旧值、第 1 阶段钩子返回的事件、尾段擦除删除的行）× 派发失败在哪一段（处理器至 `before_commit` 12 段，加不失败），去掉不可能的组合；另有事件源的派发。看派发自己的错误与事务后来的错误。
  - `src/runtime/computation_step_secrets_test.mbt`：计算写下的值 × 这一步里之后失败的是什么；第 55 圈验收之后加一格：在失败的那一步里为分组自动建的宿主。
  - `src/runtime/after_dispatch_context_secrets_test.mbt`（第 55 圈验收之后加）：成功的派发与事件源的派发，`after_dispatch` 处理函数交出的内容里带有事件中的机密值；看存下的 `context_json`、返回值与重放。新加的各格去掉它守的规则就失败，而且只有它失败（变体 B5、B6、G8，`docs/write-surface-closure/evidence/cycle-55/lane-b-m06/tests/`）。
  - `src/runtime/business_transaction_known_secrets_test.mbt` 加 `a later dispatch gives back what was given`（原名 `a later dispatch gives back and keeps none`：那时按值抹去，后来改为只按声明，见 `2026-12-25-a-value-that-is-also-a-secret-is-taken-out-of-what-is-worked-with.md`）：派发的返回值、重放、存下的 `context_json` 与 `result_json`、只读 `Get`；出口加副作用处理器、`post_commit` 的返回值、缺省 `Abort` 之下派发抛给事务体的错误，分尝试之中与尝试之前两格。
- 类别普查（修复后）：机密值从哪里进到事务里。「covered」都有测试；只读过代码的写明。

  | 来历 | 状态 |
  |---|---|
  | 作用域的 `find_records`、`find_one`、`lock_records`、`find_relations`、`find_page` | covered：返回时登记 |
  | 派发的载荷 | covered |
  | 派发的准入快照锁住的行，准入条件与处理器的读 | covered |
  | 派发的处理器写入时给出的值 | covered |
  | 派发的变更事件：处理器、传播、第 1 阶段的钩子与传播、尾段的擦除 | covered：失败时在 `with_attempt_events` 一处登记，成功时在 `after_dispatch` 之后登记一次 |
  | 为分组自动建的宿主的事件（`auto_created_events`） | covered：失败时与上一行一起交出，测试在 `src/runtime/computation_step_secrets_test.mbt`。去掉这一处不等价：宿主的列标了机密、来源的列没有标时，错误里是明文（验收者的探针，两库，`docs/write-surface-closure/evidence/cycle-55/lane-b-acceptor/probes/` 的 `host-fixed.txt`、`host-g8.txt`）。应用现在走不到：测试里的计算由测试登记，读码所得 |
  | 计算给出、但写入本身失败的值 | 不登记：没有事件。只读过代码 |
  | 尾段擦除删去的交互事件行，`result_ids_json` 的更新 | 不登记：这些事件应用看不到。只读过代码 |
  | 作用域的 `hydrate_lookups`、`count` | 不适用：返回之前去掉机密列；只返回行数 |
  | `aggregate`、`get_global_value` 的结果；`after_dispatch` 处理器、审计回调、`ComputationContext` 的读；建实体撞上自然键时返回的已有行；`Controller::erase_subject` 单独调用 | 不在本条的性质之内：任何入口都从来不登记。登记在该任务账本 OOS-44 |

  机密值从哪里出去：

  | 出口 | 状态 |
  |---|---|
  | 事务体、保存点、派发（`Abort` 抛出，`Continue` 的结果）的错误 | covered |
  | 审计回调、`before_commit`、`after_commit`、`post_commit`、副作用处理器、保留清理的错误 | covered |
  | `post_commit` 的返回值 | 2026-12-25 起只按键名去，不按值改 |
  | 派发的 `after_dispatch_context`：返回值、重放、`_DispatchIdempotency_.context_json` | 2026-12-25 起只按键名去，不按值改 |
  | `_DispatchIdempotency_.result_json` | 2026-12-25 起只去掉机密列（`2026-12-25-a-value-that-is-also-a-secret-is-taken-out-of-what-is-worked-with.md`） |
  | 作用域的读方法报错，事务体当场接住 | 不脱敏：值本来就在事务体手里；离开事务时脱敏 |

- red-first 证明（修复后；命令与结果）：
  - `bash scripts/escape-proof.sh --target native|js src/runtime dfa9e17 'known secret values*'` → `Total tests: 2, passed: 0, failed: 2`，`ESCAPE-PROOF: red [test-failure]`（`S/red-dfa9e17-*.txt`）。
  - 同一命令在 `c55b5f8` 上（产品代码与 `31b49d1` 相同）→ `Total tests: 2, passed: 2`，`ESCAPE-PROOF: green`（`S/green-c55b5f8-*.txt`）。
  - 修复：名单改名 `known_secret_values`，只增不减。去掉保存点对它的保存与截短；派发结束时，不论成败，把自己的名单并入；只读 `Get` 改用派发传入的名单；派发的错误按事务的名单加自己的清洗；提交之后的各出口用事务的名单，不再用各次派发的副本。
  - 判别：逐处去掉修复的变体 K1–K6、K8–K10、K10c、K11–K13 与五个读方法各一，都被这两个测试块抓到（`docs/write-surface-closure/evidence/cycle-54/lane-b-step5/variants/own.txt`）。K7（审计回调的报错在内层不按事务的名单清洗）没有测试抓到：同一个错误离开事务时按同一份名单再清洗一次，结果相同。
  - 第二次修复：过滤式不变，`bash scripts/escape-proof.sh --target native|js src/runtime 57e0032 'known secret values*'` → `Total tests: 8, passed: 2, failed: 6`，`ESCAPE-PROOF: red [test-failure]`（`S2/red-57e0032-*.txt`）；在 `ace75ac` 上 → `Total tests: 8, passed: 8`，`ESCAPE-PROOF: green`（`S2/green-ace75ac-*.txt`）。
  - 第二次修复的判别：`docs/write-surface-closure/evidence/cycle-55/lane-b/variants/group1.json`、`group1.txt`；上一条的 K1–K5、H1–H3 按现在的代码改写后重跑，也在其中。
- 最小 schema 复现（下游报告时必填）：不适用（读码发现）。最小 schema 在测试文件里：一个有机密列的实体，一个有机密属性的关系，五个交互。
- 依赖缺陷（仅 C2）：不适用。
