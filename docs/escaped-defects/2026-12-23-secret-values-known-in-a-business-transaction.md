# Errors of a business transaction carried secret values the kernel had already come to know in it

```escaped-defect
issue: #23
tier: full
mechanism: admission-policy
module: runtime
lanes: contract, pg
status: closed
fix-commit: 31b49d1950a9879deabc4bb804c738334c17335c
```

本条是写面关闭任务（`docs/write-surface-closure/`，下称「该任务」）M-06 第 (5) 步的执行结论：裁定业务事务的测试单元时读代码看出，随后用测试确认。同机制的既有条目 13 条，加本条 14 条（`grep -l 'mechanism: admission-policy' docs/escaped-defects/*.md`）；按缺陷协议第 5 节，合并时在 PR 描述里点出。

修复与跟踪：跟踪去向是该任务的设计与评审账本，不开 issue、不在 issue 上评论（该任务价值判断 P-13）。

证据目录：`docs/write-surface-closure/evidence/cycle-54/lane-b-step5/secrets/`，下文写作 `S/`。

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
- 要补的覆盖（层、推导方法、目标文件）：runtime 包黑盒 `src/runtime/business_transaction_known_secrets_test.mbt`，SQLite 与 PostgreSQL 各一个测试块。来历由 `BusinessTransactionScope` 在 `src/runtime/pkg.generated.mbti` 里的方法与派发的各阶段推出，16 种；出口 4 种；逐格核对。另有由内核回调报错的出口：派发自己的准入条件、审计回调、`after_commit`、`post_commit`、保留清理。准入条件一格与只读 `Get` 返回值一项在修复之后加（`c55b5f8`、`ae42a46`），它们守的规则在修复之前就成立。
- 类别普查（修复后）：`business_transaction.mbt` 里读写机密名单的地方，与作用域上能取得行的方法。

  | 位置 | 状态 |
  |---|---|
  | `find_records`、`find_one`、`lock_records`、`find_relations`、`find_page` | covered：返回时记下 |
  | `dispatch`（`dispatch_internal` 经它），成功与失败，读写事务与只读 `Get` | covered：结束时一处并入，不分结果 |
  | `hydrate_lookups` | 不适用：返回之前去掉机密列 |
  | `count` | 不适用：只返回行数 |
  | `aggregate`、`get_global_value` | 不在本条的性质之内：内核不把它们的结果登记为机密。按机密列分组或取其最大值的 `aggregate` 会交出机密值，其它入口（`Controller`、处理器、准入条件的 `aggregate`）也一样；没有写测试，列在该任务第 54 圈 B 路第 (5) 步的提案里 |
  | 错误出口：事务体、保存点、派发、审计回调、`after_commit`、`post_commit`、保留清理 | covered：都用同一份名单 |

- red-first 证明（修复后；命令与结果）：
  - `bash scripts/escape-proof.sh --target native|js src/runtime dfa9e17 'known secret values*'` → `Total tests: 2, passed: 0, failed: 2`，`ESCAPE-PROOF: red [test-failure]`（`S/red-dfa9e17-*.txt`）。
  - 同一命令在 `c55b5f8` 上（产品代码与 `31b49d1` 相同）→ `Total tests: 2, passed: 2`，`ESCAPE-PROOF: green`（`S/green-c55b5f8-*.txt`）。
  - 修复：名单改名 `known_secret_values`，只增不减。去掉保存点对它的保存与截短；派发结束时，不论成败，把自己的名单并入；只读 `Get` 改用派发传入的名单；派发的错误按事务的名单加自己的清洗；提交之后的各出口用事务的名单，不再用各次派发的副本。
  - 判别：逐处去掉修复的变体 K1–K6、K8–K10、K10c、K11–K13 与五个读方法各一，都被这两个测试块抓到（`docs/write-surface-closure/evidence/cycle-54/lane-b-step5/variants/own.txt`）。K7（审计回调的报错在内层不按事务的名单清洗）没有测试抓到：同一个错误离开事务时按同一份名单再清洗一次，结果相同。
- 最小 schema 复现（下游报告时必填）：不适用（读码发现）。最小 schema 在测试文件里：一个有机密列的实体，一个有机密属性的关系，五个交互。
- 依赖缺陷（仅 C2）：不适用。
