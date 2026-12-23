# 第 55 圈 D 路重裁第四步：验收者的独立裁定

写于读工作者的 diff 与 `lane-d-r4/` 之前。读的是起点 `bbe5ad05` 上的 `population.md`、`population-additions.md`、账本、设计与脚本，以及 `87702f60` 上的 `src/`。沿用判定用起点的 `carry_segments.py`（输出 `carry-start.tsv`），再读各行上次裁定的提交（`4219524`、`39cf46a`、`d9076f6`）到 `87702f60` 的差异。位置用自己的行映射带过去（`own-map.py`、`own-map.txt`）。分支顶端的目录没有检索过；工作者的提交标题看过（第一次 `git log` 与 `ls` 印出）。

归类、处置与「不带前提」：21 行全部不变。写入仍先经同一条规则，规则的内容没有变，属主仍出自声明，没有一处去掉能力参数。

## 计算的上下文（TR-145、TR-146、TR-148 至 TR-157）

有话要改，或该补的：

1. **属主一句（12 行共用）。**
   - 「`f15` 清单 C 节列出全部定属主位置」不再成立。`Controller::rebuild_context`（`src/runtime/controller.mbt:1620`、`:1633`）是新的一处，异步引擎与迁移的三处改经它（`src/async_computations/engine.mbt:1272`，`src/migration/keyset_batch.mbt:1589`、`:1686`，`src/migration/recompute_executor.mbt:4096`；模拟时仍直接调 `new`，`:4088`）。在 `87702f60` 上重跑那条命令，也不会印出经它的四处。
   - 「由 `new` 与 `with_owner_scope` 写入」：赋有值的仍只有这两处，两处都取副本。但 `lend`（`src/runtime/protocol.mbt:306`）与 `schedule_timer`（`:631`）从接收者整份复制出新的上下文，属主照带。TR-148 写的是「只由」，要补。
2. **序列的命名空间（TR-146、TR-149）。** 「声明的 id 就是绑定自己的 id（`:22`）」所引的函数没有了，现在是 `ComputationBinding::computation_id`（`src/core/open_schema.mbt:123`）。话仍真：只有一列的目标会得出另一个名字。`Schema::compile` 除拒绝同一个 `id`（`src/core/compile.mbt:2611`），现在也拒绝同一个 `computation_id`（`:2618`–`:2628`），所以结论更强，不靠目标的种类。
3. **TR-145。** 交给钩子的上下文现在是借出的一份（`:634`–`:640`），事务仍是原来的连接，所以「应用登记的钩子也会收到这个事务」仍真。实现 `on_schedule_timer` 的仍只有定时触发引擎一处。

改动不影响，只换位置的：

- 写方法的语句搬进 `ComputationContext::write`。先开保存点，再在里面问规则，规则仍在第一条写语句之前；失败时退回保存点，事件不记。「自身不发写语句」「没有别的写」说的是对数据的写，保存点不算。
- 「先复制，以副本的全部列问规则，再写」：复制仍在进入 `write` 之前，问的与写的仍是同一份。
- 「事件由 `report_write` 记下，不另写库」仍真；失败的写改记进内存里的另一个数组，也不写库。
- 序列列的比较改为直接调存储的读，不再经上下文的读方法；依据没有写它怎样读。
- 规则、`src/storage/global_state.mbt`、`internal_state_key.mbt`、`computation_timer_key.mbt` 没有变；`src/runtime/row_insert.mbt` 只换了取映射的写法。
- TR-150 至 TR-157 标记之前的旧段说的是 `0a81e35`，后一段已写明，不要求改。

## 测试写入器（HX-127、HX-132 至 HX-139）

1. **HX-133「差异只有取得接收者所需的三行」不成立。** 拿 `652d219` 的方法体与 `87702f60` 的比（`move_compare.py`），另有三处：
   - 传播的调用不再传能力参数（七个方法都有）；
   - 提交前的通知从自己的循环改为 `notify_before_commit_in_tx`（七个都有；`src/runtime/controller.mbt:1874`），每个钩子收到事件的一份副本；
   - 出错时取映射改经带能力的 `ERStorage::table_map`（五个有，两个删除的方法没有）。
2. 「所以语义与被删除的入口一致」要跟着写准：第二处有可见的差别，一个钩子改动收到的事件，不再影响后面的钩子与提交后的通知。
3. HX-134 至 HX-139 的「方法体原样搬入」说的是 M-05 那次搬动，照字面仍真；写着「同 HX-133」，随它改。
4. HX-127 补提交号（N-247 (5)），取 `87702f60`：`src/runtime/pkg.generated.mbti:467`，`src/runtime/controller.mbt:1605`。
5. HX-132 的边界在 `87702f60` 上重读过：只有 `runtime` 在主导入块导入 `internal/test_support`，其余都在 `for "test"` 或 `for "wbtest"`；九份非内部接口文件里返回 `TestWriter` 的只有这一行；`TestWriter` 的公开方法仍是七个。
6. 七个方法的签名与 `652d219` 上的去掉接收者类型后逐字相同。
7. 每行只留一个「位置取自」。取自 `652d219` 的行号说的是那个提交，不随之改。

## 计数的预期

照 N-236 (3)：属主一句一个（TR-148 补「只由」算在内，因同一处改动）；序列的 id 一句一个；HX-133 的差异与语义一个。共 3 个上下；TR-145 若改「借出」另算一个。

## TR-101

删「与 TR-131 不同的三处都」，别的字不动。
