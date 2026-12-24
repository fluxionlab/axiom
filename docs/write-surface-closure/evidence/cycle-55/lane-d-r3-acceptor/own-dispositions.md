# 第 55 圈 D 路重裁第三步：验收者的独立裁定

写于读工作者的 diff 与 `lane-d-r3/` 之前。读的只有起点 `36265844` 上的文件：`population.md`、`population-additions.md`、账本、设计、`src/`；命令是起点的 `carry_segments.py`（输出 `carry-start.tsv`），再读各行上次裁定的提交（`8efac75`、`fb0990e`、`b7c9f6c`、`39cf46a`）到起点的差异。位置用自己的行映射带过去（`own-map.py`、`own-map.txt`）。分支顶端的目录没有检索过；派发文字点名的行、工作者的提交标题看过。账本 N-239 (5) 已点名 OV-002 没有写状态机的例外，那一句不算我查出。

归类、处置与「不带前提」：20 行全部不变。没有一处改动换了属主的来源、规则许可的东西、交出的句柄，或去掉能力参数。

## 有话不再成立，或该补的

1. **HX-085。** 「唯一的构造点是 `:917`」不成立：现在有两处，事务体的（`src/runtime/business_transaction.mbt:1139`）与保存点的（`:848`，从接收者复制）。第一段的「`:206` 交出的是接收者自身」「`:206` 只把已持有的作用域再交回」也不成立：`with_savepoint` 交出一个新的作用域（`:862`）。那一段说的是 0a81e35，后一段要写明它变了。归类不靠这两句：新的作用域是同一个事务、同一个控制器、同样的公开方法。其余仍成立：公开方法 20 个（`src/runtime/pkg.generated.mbti:192`–`:211`），存储只有 7 个读方法，全文没有铸造能力与语句，本行只抛错。
2. **TR-101。**「作用域已关闭或已作废即报错」现在写少了：开头是 `occupy`（`src/runtime/business_transaction.mbt:481`），另外还拒绝接收者正有派发或保存点在运行、保存点的回调已结束、有读在运行。都在写之前。要改，至少要换位置：原来引的那一行已不在。
3. **TR-101。**「经 `ActionWriteContext` 的写」引的调用换了形状（`action_fn` 现在在 `Loan::lasts_for` 里，`src/runtime/controller.mbt:3660`、`:3661`），这句话仍成立。
4. **TR-101 的「与 TR-131 不同的三处」。** 派发之后的留存维护（TR-164）在 TR-131 里由它自己做，在这里也推迟给 TR-111，不在列出的三处里。`fb0990e` 上已是这样，不是这次的改动造成的。若「提交后阶段」读作不含它，「三处」就数少了。对照工作者的行时再定。
5. **OV-002。**
   - 「`f15` 清单 C 节列出全部定属主位置」：清单取自 39cf46a，现在多了 `Controller::rebuild_context`（`src/runtime/controller.mbt:1602`、`:1615`），异步引擎与迁移的几处改经它（`src/async_computations/engine.mbt:1271`，`src/migration/keyset_batch.mbt:1582`、`:1678`，`src/migration/recompute_executor.mbt:4077`）。要换一份清单，或逐处写出。
   - 「只由 `ComputationContext::new` 与私有的 `with_owner_scope` 写入」：赋值仍只有这两处（另两个构造写 `None`）。但 `lend` 与 `schedule_timer` 里的一处现在从接收者整份复制出新的上下文，属主随之带过去，应补一句「借出的是同一个属主」。
   - 「在 schema 里找不到完全相同的声明就没有属主」：两个预留入口现在是抛错（`src/computations/scoped_sequence.mbt:2303`），该写准。`39cf46a` 上已如此。
   - 状态机的例外要写（N-239 (5)）。
   - 四个 `settled` 的入口位置变了，仍是四个，仍在回调交回之后马上取副本（`src/runtime/protocol.mbt:2033`、`:2050`、`:2063`、`:2088`）。
   - 这一分支先通知异步钩子（`src/runtime/scheduler.mbt:1581`），那里的写归 TR-008、HX-063；OV-001 写了，这一行没有。可以补，不补也不使哪句话不成立。

## 只有位置变的

| 行 | 我核对的 |
|---|---|
| TR-094 | 清理函数本身没有变；取 driver 的仍是带能力的访问器与四个建库钩子方法（`src/runtime/pkg.generated.mbti:411`、`:883`、`:930`、`:941`、`:942`） |
| TR-097 | 同上；钩子的实现没有变，调用它的一处只移了位（`src/runtime/controller.mbt:2279`） |
| TR-100 | 方法体没有变（`src/runtime/business_transaction.mbt:434`–`:440`）；引的 TR-101 归类不变 |
| TR-111 | 本行所在的文件自 `b7c9f6c` 起一字未变；`erase_subject_in_tx` 只多传一个能力与一个 `left_running`，交回的大对象清单不变 |
| HX-058 | `src/runtime/audit.mbt` 自 `fb0990e` 起未变；仍一处构造、两处调用。准入仍在每次尝试里重新问，必填项仍只在事务之前查。用原来的探针在现在的代码上再跑 |
| HX-062、HX-073、HX-079 | TR-071 换了开事务的写法，签名没有变；接口文件里收 `ERStorage` 而不带能力的公开函数仍只有它，另有几个开放 trait 的方法 |
| HX-088 | 引擎只改了注释；字段、公开方法与两个 trait 的实现不变 |
| HX-122 | `src/computations/lookup.mbt` 与两个助手没有变；两条登记的路与两个带能力的入口不变 |
| OV-001 | 两处应用的分支不变，只换了取连接的写法；钩子收到的仍是内核的事务连接 |
| OV-004 | 迁移那一支自 `8efac75` 起未变 |
| OV-006 | 仍是四处；`src/computations` 之外没有新的分支 |
| OV-007、OV-013 | 两个计算方法改经 `lend_to_definition` 调应用的函数，之后仍用自己的上下文调 `execute_compute_outcome_in_tx`；分支没有变 |
| OV-008、OV-009 | 同上。四个写方法把问规则移进 `write` 里，仍在第一条写语句之前（`src/runtime/protocol.mbt:1173`、`:981`、`:1275`、`:1201`）；之前多开了一个保存点 |

## 附加文件里读不出来的 6 行

都不必重裁。读不出来是因为依据里没有可比的声明或位置，不是因为它们变了。

| 行 | 我核对的 |
|---|---|
| HX-127 | 关闭类。`Controller::storage` 仍带 `@kernel.Cap`（`src/runtime/pkg.generated.mbti:469`） |
| HX-146 | 关闭类，删除。接口文件里仍没有这条公开实现；写仍在 `ControllerBoundHook` 的方法里 |
| HX-156、HX-169 | 不是成员。两个自由函数在基线、`b6663a9` 与起点的接口文件里都没有 |
| HX-177 | 不是成员。仍是一个 `String` 常量；`src/storage` 自 `b6663a9` 起一字未变 |
| HX-183 | 关闭类。仍带 `@kernel.Cap`（`src/storage/pkg.generated.mbti:277`）；同上，未变 |

自 `b6663a9` 起变过的非测试源码只有 `src/runtime/context_tx.mbt`、`loan.mbt`、`protocol.mbt`，所以位置取自它的各行里，只有引到这三个文件里变过的声明的才会报重裁。
