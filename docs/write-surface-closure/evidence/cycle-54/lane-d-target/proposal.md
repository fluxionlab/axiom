# 第 54 圈 lane-d：钩子收到的目标，四处屏障

起点 `b026002`。依据 N-147 (2)、N-151 (3) (4)。

## 1. 甲：每个钩子各得一份目标

| 提交 | 内容 |
|---|---|
| `4d05ffc` | 测试 `src/hook_target_changed_test.mbt`，先红 |
| `69ce3fb` | 修复，只改 `src/runtime/async_hook.mbt` 与 `src/runtime/scheduler.mbt` |

**交出目标的位置**由 `handed_targets.py` 列出：先从接口文件取开放的 trait 里带 `ComputationTarget` 参数的方法，再从源码取它们的每一处调用。共六处（`handed-targets.txt`）：

- 五处现在给 `target.owned_copy()`：`keeps_tasks_of`、`on_sync_output_produced`、`AsyncTaskLifecycleHook::on_async_scheduled` 各一处，`RuntimeHook::on_async_scheduled` 两处（算完排队、计划排队）。用已有的公开方法，没有新加助手。
- 第六处 `should_skip_setup_init` 没有给副本：两个调用方只在目标是 `Global`、`Entity`、`Relation` 时问它，里面没有数组。加了一句注释。
- 同一份清单里还列出注册的工厂函数，脚本不判定它们。读码：`build_handle_from_binding` 交给它们的原来就是副本。

**测试的格子**，两库，native 与 js：

- 经引擎的一组：{钩子在引擎之前、之后} × {不改；四个方法 × 清空、换成另一个计算的列}。看任务在哪个队列、当场的输出与送达各写到哪里。
- 两个应用钩子的一组：{计划排队、算完排队、当场输出} × 该路上每个方法 × 两种改法，两个宿主。看每个钩子每次收到的目标。

**结果**

- 红：两个测试在 `4d05ffc` 上都失败，native 与 js（`red-first.txt`）。不改的格子在那里是对的。
- 绿：`green.txt`。
- 变体 10 个，都被抓到（`variants/results.txt`，native）：五处副本各去掉一次（在 `69ce3fb` 上），各改成几个钩子共用一份（在 `35b9571` 上，`src/runtime` 相同）。
- 最近的现有测试在 `4d05ffc` 上是绿的（`nearest-4d05ffc.txt`）。
- 接口文件不变（`moon info` 之后没有差异）。

修复之前送达会怎样，验收时没有试，这次的红测试答了：任务进了另一个计算的队列，两个队列都送达之后，原来的列没有值，另一个计算的列是它自己的值。

台账并入 `docs/escaped-defects/2026-12-23-values-handed-over-stay-the-applications.md`，删去了把普查表断开的空行。同表两行里的 `propagate_with_insert_clock` 已被第 (5) 步（`8adf0d1`）去掉，改成现在的名字。

## 2. 乙：等到两边都到才判

提交 `35b9571`，只改 `src/async_computations/async_concurrency_and_retry_test.mbt`。对竞争的断言没有改。

- 三个会合点（原 `:165`、`:706`、`:1445`）都改经 `await_other_side`：等到对方来，15,000 次、每次 2 毫秒仍不来，就报 `… did not come, so there is no race to judge`。`:1596` 是断言，误报来自 `:1445`，断言本身不动。
- `:165` 之后原有一句 `sleep(60)`，让 T2 有时间走到锁上。它与会合点是同一件事，一并改了：T1 等到库里有连接在等锁，或 T2 已经执行。
- 每一轮只留第一个错误，并写出 `ComputationFailed` 的内容。原来只有错误的类名，看不出是哪一种失败。

`barriers.py` 在克隆里逐格跑改动前后的文件，native 与 js 结果相同（`barriers.txt`）：

| 情形 | 改动前 | 改动后 |
|---|---|---|
| T1 迟 900 毫秒（`:706`） | 误报 | 通过 |
| T2 迟 900 毫秒（`:165`） | 误报 | 通过 |
| s2 迟 900 毫秒（`:1445`、`:1596`） | 误报 | 通过 |
| 去掉分区的 `FOR UPDATE` | 抓到 | 抓到 |
| 同上，T1 迟或 T2 迟 | 失败，报的是会合点 | 抓到，报的是执行顺序 |
| 同上，T2 走到锁之前慢 400 毫秒 | **通过，漏掉** | 抓到 |
| `SERIALIZABLE` 换成 `READ COMMITTED`，s2 迟或不迟 | 抓到 | 抓到 |
| T1 不说自己到了；T2 不来 | 失败，只有类名 | 报没有竞争可判 |
| s2 不进会合点 | 通过（s1 已先读，冲突仍发生） | 报没有竞争可判 |

「去掉 `FOR UPDATE`」只对这一处竞争的分区去掉：全部去掉时，前面的断言先失败，走不到这里。

## 3. 要主 agent 定或登记的事

1. **自定义计算的目标是多列时，宿主行建好之后不再重算**（不是本次引入，没有修）。`src/computations/custom.mbt` 的 `CustomHandle::resolve_target_ids` 只处理 `Property`，`Properties` 落到 `_ => []`：应用注册的解析函数不被调用，声明的依赖变了也不重算，不报错。探针 `probes/zz_custom_properties_test.mbt.txt`，两库、native 与 js（`probes/zz-out.txt`）：同一个计算，一列的目标重算，两列的不重算。结果是列里留着旧值。不涉及写权限：只试了依赖的记录新建这一种情形，它少写，没有多写；事件一路（`event_deps`）只读了代码，走同一个分支，没有试。建议登记，不在本项修。
2. **超出派发字面的四处**，请定留不留：
   - `:165` 之后的 `sleep(60)` 换成查 `pg_stat_activity` 里有没有连接在等锁。派发没有点名这一行。
   - 会合点自己的两句断言（`assert_true(toctou_t2_delivery_started.val)`、`assert_true(toctou_t1_entered.val)`）删去了，由「没有竞争可判」的报错取代。对竞争结果的断言一句没动。
   - `async_err_to_string` 的参数由 `AsyncError` 放宽到 `Error`，并写出 `ComputationFailed` 的内容，全文件的报错文字都受影响；场景 4 与 SSI 两处每轮只留第一个错误。
   - 台账里另改了两行旧的函数名（见第 1 节末）。那是 A 路验收锁定的内容。
3. 整个包的测试与 `ci.sh` 没有跑，按派发由验收者在试合并上跑。

## 4. 命令

```bash
python3 -I docs/write-surface-closure/evidence/cycle-54/lane-d-target/handed_targets.py .
bash scripts/escape-proof.sh [--target js] src 4d05ffc 'what a hook does to the target*'
python3 -I docs/write-surface-closure/evidence/process-review-3/variants.py "$PWD" 69ce3fb <暂存> "$PWD"/docs/write-surface-closure/evidence/cycle-54/lane-d-target/variants/own.json --trees 2
python3 -I docs/write-surface-closure/evidence/cycle-54/lane-d-target/barriers.py "$PWD" 69ce3fb 35b9571 <暂存>
```
