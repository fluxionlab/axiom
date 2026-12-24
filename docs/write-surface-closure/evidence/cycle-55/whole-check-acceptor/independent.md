# 独立判断：整体核对（读工作者的目录之前写成）

交验 `d5b14f65`，代码 `M4` = `3292a25a`。写这份之前没有读 `evidence/cycle-55/whole-check/` 里任何文件的内容；看过的只有它的文件名与大小，以及账本 N-298 (3) 的一句「有两句说得太宽」（没有说是哪两句）。

## 1. 首个提交的 11 行

用命令把 `10dcce41` 与 `d5b14f65` 的两份人口文件逐行比：恰 11 行不同，编号集合相同。照账本写的原字，在 `10dcce41` 上各断言出现一次再替换，除 TR-163 外的 10 行与交付逐字相同。TR-163 是重写的行，照源码读。

| 行 | 在 `M4` 上 |
|---|---|
| TR-163 | 成立。`src/runtime/protocol.mbt:1504`–`:1554`：没有属主才放行，先问规则，再经 `update_in_tx` 写；所引行号逐个核过 |
| HX-109 | 成立。`ScopedSequenceHandle::from_table_map` 只收 `Property` 目标，走不到 `GlobalValue`，删得对 |
| SC-002、HX-241 至 HX-245 | 删后的话成立 |
| SC-007 | 只在 `Global` 分支里造上下文（`keyset_batch.mbt:1586`）。生命周期后果「没有」成立。有一句太宽，见第 2 节 |
| SC-008 | 只在 `Property`、`Properties` 分支里造（`:1682`）。不列 SW-027 是对的：迁移自己写输出，这个上下文只交出记下的事件。同一句太宽 |
| SC-016 | `init_single_host_for_rank`，只有 `Property`、`Properties` 两支用到上下文。留 SW-027 是对的：`apply_computation_output` 经 `hard_delete_host_in_tx` 用它。同一句太宽 |

## 2. 太宽的一句（只删，不阻塞）

「这个上下文放行的写就是 P1 输出里各 GUARDED 声明的写，写集由属主的绑定决定」。P1 的 GUARDED 里有 `ComputationContext::advance_external_process_fence`（`p1.txt` 第 22、84 行），它只在没有属主时放行；`Global` 的上下文还拒绝行、连接与列。所以「就是……各」这个等式不成立。

代码该如此：规则按属主收窄，拒绝得对。删「就」与「各」两个字之后，是「放行的写是 GUARDED 声明的写，写集由属主的绑定决定」，为真，P1 的出处也还在。同样的话另在 SC-009、SC-013、SC-014、SC-015、SC-017，共 8 行，每行一次。

## 3. 三处说明

- 规则 L4：与 `disposition.py` 的 `consumer_rule` 一致（两类归类跳过 L4，由 L1、L2 给步）。成立。
- 附录 F 开头：`change_global_value_in_tx` 调 `set_global_value_in_tx`；`clear_internal_state_in_tx` 一条删除，限于所给计算族在一个属主下的键。成立。
- `carry_segments.py`：没有标记的行取登记的裁定提交，与复评的 `carry_all.py` 同一行代码。成立。

## 4. 要人读的行

**重裁 14 行。** 读了 TR-145、TR-162 在各旧标记提交与 `M4` 上的方法体，并看了 `M4` 上 18 个写方法，都在第一次写之前问规则。

| 行 | 结论 |
|---|---|
| TR-014、TR-018、TR-019、TR-038、SC-032、SC-033、SC-034、SC-035、AD-008、HX-140、HX-145 | 只因 TR-145 改过。它先问 `Timer(host_id)`，再逐个调钩子；改的是钩子分内核与应用两种、应用的经 `run_inside`、事件归到写的结果里。补的一句成立 |
| TR-086、TR-087 | 另因 TR-162 改过。写移进 `self.write`，仍先问 `RecordColumns`。补的一句成立 |
| HX-129 | 误报。`:515`、`:518` 说的是 `blob_store.mbt`，命令对到了 `controller.mbt` |

**读不出 8 行。** 在 `M4` 的 `.mbti` 上 `git grep`：

| 行 | 结论 |
|---|---|
| HX-142、HX-156、HX-169 | 函数不在接口里，成立 |
| HX-146 | `AsyncTaskLifecycleHook` 的那个实现不在接口里，成立 |
| HX-210、HX-211 | 两个 `*_with_async_hooks` 不在接口里，成立 |
| HX-177 | 字符串常量，成立 |
| HX-183 | 方法在，带 `@kernel.Cap`，成立 |

**第 7 节的 16 行** 是上面重裁的 13 行（去掉 HX-129）加 HX-156、HX-169、HX-177，都读过，都成立。自己更新三份输入之后，三份与入库的逐字节相同；`unadjudicated.py HEAD` 报 `again 13, unread 3`，其余各类 0。所以 `unadjudicated-m04-rows` 记 0。

## 5. 两个脚本

- `whole-check.sh`：十一项都跑完，没有一步失败。与清单的输出比，只差预期的几处：第 7 项 `KINDS` 多 HX-109，第 10 项少 TR-163，另有暂存路径与末行用时。HX-109 多得对：它不再点名 `GlobalValue`，而共用的写声明会问它。
- `outsiders.sh`：两个目标各段退出码都是 0，清单所列的行都在。`51` 有两行在清单里带「elsewhere 0」收尾，输出在其后另接一段诊断原文，内容相同。清单之外的行逐行看过，是诊断原文与编译警告。

输出在 `whole-check.txt` 与 `outsiders.txt`。
