# 第 55 圈 C 路 · A3 返工、三个工具与补登 54 行的验收

交验：`00293eaf`；代码：M4 = `3292a25a`。

## 1. 独立写下的判据（单独提交）

**写之前读过的**：任务文件、设计、账本所列各条、上一次验收的 `acceptance.md` 与 `appendix-f.tsv`、起点 `17334820` 上的上溯脚本、M4 的源码。**没有打开的**：`lane-c-a3-r2/`、`00293eaf` 上的 `population.md` 与 `population-additions.md`。账本 N-267 (2)、N-268 已写了三行单独裁、归类相同、经内建 handle 到得了的方法是两个，三次提交的标题写了归类的大意；所以「哪几行单独裁」不算独立得出，下面写的是自己从源码得出的理由。

### 1.1 补登的 54 行

在 M4 上跑 `cycle-38/lane-b/b7/trace.sh`（人口文件取起点）：169 个公开函数，没有行的恰为 54 个。每个的铸造点把能力交给了哪个函数，由 `callee.py` 列出（`callees.txt`）。

| 能力交给谁 | 函数 | 只有它的数目 |
|---|---|---|
| `Controller::register_engine_hook` | 三个引擎的 `attach` | 3 |
| `ComputationContext::lend` | 含应用回调的内建 handle、`PinnedHandle` 的五个转发 | 16（其中 7 个另有 `table_map`） |
| 只有 `table_map` | 读、查询、脱敏、建表前核对、内建 handle 的读 | 35 |

**归类「由声明驱动的框架写」（N-224 (2)）成立要有的条件**

1. 自己没有写：从函数体沿私有函数走，到不了存储的写方法、`driver.execute`、改动用的查询。上溯只跟铸造点，「没有铸造别的能力」不等于没有写，要另查。
2. 能力只交给上表的函数，不存下来，不交给应用；`table_map` 的结果只在函数里用，不随返回值、回调参数或字段交出去。
3. 依据写明写集为空、能力交给了谁；调用了应用代码的，写明交给它什么。
4. 应用经交出的东西所做的写归交出它的那一行（N-256 (3)），依据不能写成「这条路上没有写」。

**同组的话会不成立、不该随组的**

- `CustomHandle` 与 `RealDictionaryHandle` 的 `plan_incremental`：方法没有上下文这个参数，自己不借出。上溯连到 `lend`，是因为查出登记的回调时，查到的每一个都已包成「调用时借出」的闭包；这里调用的是没有上下文的 `plan_incremental`。「它把上下文借给回调」对这两行不成立。归类不变。
- `Controller::rerun_post_commit`：另把 `PostCommitContext` 交给登记的处理函数，而它能派发、能抹除（`dispatch`、`dispatch_event_source`、`erase_subject`）。「只读」一类的话不成立。归类不变，依据要写明交出了它。
- 要看话怎样写的：`Controller::rerun_create_mutation_side_effects`（交出 `SideEffectContext`，只有读的方法；它调用应用代码）；`effective_update_old_record_policy`（问每个钩子一个布尔值，也是应用代码，不交出句柄）；`OutboxEngine::attach`（除引擎钩子外还登记 `register_pii_erasure_hook`，那一处不要能力）；`before_setup`（读清单与目录，另改自己两个内存字段）；`lock_records` 与带 `lock_mode` 的查询（行锁，不改数据）。
- `ScopedSequenceHandle` 的 `resolve_target_ids`、`compute_incremental`、`apply_event`：分配计数的只有 `compute_full`，它早有行；这三个只读。

**一定读码的**：三个 `attach`、两个 `plan_incremental`、两个 `rerun_*`、`before_setup`、`ScopedSequenceHandle::apply_event`、`effective_update_old_record_policy`、两个 `lock_records`、`PinnedHandle` 的五个、`CustomHandle` 的 `apply_event`。写这一节时都已在 M4 上读过，没有发现写。

### 1.2 返工的 98 行

- 恰变这 98 行；每行只多一句生命周期后果，58 行的这一句另含 `ensure_entity_row_by_key_in_tx`；TR-020、TR-021、HX-093 恰好删去上次写下的字。
- 应用拿着计算上下文，经公开的、不要能力的东西到得了的带能力方法，从接口文件与上溯列出（`gated_reach.py`、`gated-reach.txt`）。`ComputationContext` 上带能力的方法有七个：
  - `ensure_group_host_by_key`：九个聚合 handle 的 `resolve_target_ids`。到得了，附录 F 的 `ensure_entity_row_by_key_in_tx`，有由声明决定的对象。
  - `set_internal_state`：13 种 handle 的 `compute_full` 等。到得了，SW-034，没有别的对象，不必引。
  - `advance_external_process_fence`：只经 `ExternalProcessEngine` 公开的 `after_propagation_before_finalize`。它先看 `allow_external_process_fence`，只有交给运行时钩子的上下文为真（`src/runtime/protocol.mbt:258`），带属主的与计算用的都为假（`:207`、`:233`、`:277`）。58 行交出的是计算的上下文，所以到不了；交给钩子的行到得了，不在这 98 行里。
  - `table_map`、`lend` 不写；`take_recorded_events` 只由内核自己的调度、迁移与异步返回调用；`new` 要存储与事务。
  - 要事务连接的公开钩子（`on_schedule_timer`、`before_commit`、`AsyncTaskLifecycleHook` 的各方法），只拿着上下文的代码调不了；字段是私有的。`ScopedSequenceHandle::reserve_sequence_range_in_tx` 收上下文，写的是计数，没有别的对象。

  所以 58 行应当只多这一行附录 F。

### 1.3 工具，要自己做的反对照

- `p2-run.sh`：用假的 `moon` 让一个探针失败，要以非 0 退出，不能打印完就算；`derive-m4.sh`、`a3.sh` 随之停下，不写回。成功的一次仍以 0 退出。
- `closing_rows.py`：TR-165 的方法在源码里改回 `pub`，或在别的文件里另有一个公开的同名声明，都要判不通过。
- `a3.sh` 的「none cites a row」：在生命周期后果一句之外写进别的行号，要失败；在那一句之内写进附录 F 没有的行号，看拦不拦得住。
- `disposition.py`：改动前后附录 H 只差该差的行。
