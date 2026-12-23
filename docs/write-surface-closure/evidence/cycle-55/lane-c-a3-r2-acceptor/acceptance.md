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

## 2. 结论

**第 55 圈 C 路这一步：不接受。** M-04 仍为 `开放`。没有产品缺陷，归类没有一处要改。

| 部分 | 判定 |
|---|---|
| 一、A3 的 98 行 | **退回**：98 行都缺一句，P2 覆盖本行的哪些请求种类（卡片 1）；其中 28 行另有宿主由谁选定的话不成立（卡片 3）。这次返工要做的（生命周期后果引附录 F、58 行多引一行、三行删字）全部做到，不必重判 |
| 二、三个工具与附录 H | **接受** |
| 三、补登的 54 行 | 名单、归类、分组都接受。**40 行接受并锁定**（HX-246 至 HX-285），其中 8 行各只删一个「只」字（第 6 节）；**14 行退回**（HX-232 至 HX-245），缺 D-19 的四样（卡片 2） |
| 四、共同的 | 通过 |

依据的是提交 `00293eaf`，代码是 M4 `3292a25a`。本分支上另有 48 行没有裁过，不在本步。

## 3. A3 的 98 行

**这次返工本身，通过。**

- 恰变 98 行。去掉新加的句子就得到旧文；TR-020、TR-021、HX-093 恰好删去上次写下的字（`diff98.py`、`diff98.txt`）。
- 引的附录 F 各行与上次的 `appendix-f.tsv` 逐行相等，恰有 58 行另多 `ensure_entity_row_by_key_in_tx`。
- 应用拿着计算上下文，经内建 handle 到得了的写方法是两个：`ensure_group_host_by_key` 与 `set_internal_state`。我自己列出的与工作者的 `a3-via.txt` 相同，与 D 路的 vu6、vu7 不矛盾。
- 自己的探针 wx1（SQLite，`probe.mbt.txt`、`probe.txt`）：应用的回调把上下文交给自己造的 `MaxHandle`，内部状态写进 `_RealDictionary_`，键属于原来那个计算 `top`，不属于 `MaxHandle` 自报的 id；交给 `ExternalProcessEngine` 的公开钩子则被拒绝（`DerivedFieldWriteForbidden`）。所以第三个带能力的写方法 `advance_external_process_fence` 到不了，58 行不必写它。
- 整个 `a3.sh` 以 `REDO=1`、`P2_KEEP=d568527e` 重跑，350 秒，全部检查通过。`c55-a3.py`、`a3-rows.txt`、`a3-left.txt`、`a3-via.txt`、`a3-appendix-f.tsv`、`population.md`、`population-additions.md`、`b3.txt`、`p1.txt` 与提交的逐字节相同。

**P2 沿用的条件，证明得对。** `P2_KEEP` 核四件事：两个提交在 `docs` 之外整棵树相同（不只 `src/`）；输出与探针清单都是那个提交里的；跑过的文件恰是清单里的；每个文件都有计数且全过。我改了计数、加了探针、换了源码、提交了带失败的输出、删了一行，都以 1 退出。它不证明工具链与数据库的版本相同，这一点不影响本步。

### 四样写全了没有（主 agent 中途转来的问题）

**不算写全。缺的是第三样，P2。**

| 契约 1 C 类点名的 | 98 行里 |
|---|---|
| 经哪些写声明写入 | 写了：逐个写出方法与位置，与 `b3.txt` 从 P1 的表得出的停止点相符 |
| 属主取自哪条绑定 | 写了 |
| P2 的哪些探针覆盖它的请求种类 | **没有写**。98 行都没有「P2」，也都没有引 `p2-probes.tsv` |
| 生命周期后果引附录 F 的哪些行 | 这次补上了 |

依据开头引了 `b3/b3.txt`，不能代替，理由有三：

1. 契约 1 C 类那一条说的是依据要**写**什么；D-19「对归类的作用」也说依据引用「P2 的探针编号」。第 6 节 B3 说的是另一件事：满足哪三条才可以**成组**裁定。它的第三条要求每一种写请求都有探针，这是进组的条件，由命令核过；它没有免去契约 1 C 类要写的内容。其中「依据只引『写入经 D-19 的授权规则』」限定的是哪类依据可以走这一档。
2. `b3.txt` 不写是哪些探针。它的文件头只说八种都覆盖，探针在 `p2-probes.tsv`。
3. **在 58 行上，`b3.txt` 列的种类与依据写的不同**（`p2_kinds.py`、`p2-kinds.txt`）。这 58 行经内建 handle 能写宿主行，`b3.txt` 都没有列 `GroupHost`，其中 7 行也没有列 `InternalState`；7 行里的 TR-020、TR-021、HX-093 又多列了已判为不会发生的 `GlobalValue` 与 `RecordColumns`。原因是 `b3.py` 不跟着「应用另造一个内建 handle」走，也看不到分支。

**`b3.txt` 本身在 M4 上成立**：文件头与各行都写 `3292a25`，在 M4 上重新生成逐字节相同，98 行都是 `B3`，引的就是这一份。依据所写的每一种请求，`p2-probes.tsv` 里都有拒绝与接受的探针，`p2-run.txt` 是 M4 上的输出，全过。所以事实都在，只差写出来。

### 卡片 1：A3 的 98 行没有写 P2 覆盖哪些请求种类

- **现象。** 98 行的依据没有写契约 1 C 类「计算族保留行的依据（D-19）」点名的第三样。
- **证据。** `p2-kinds.txt`：98 行 `does not name P2`。
- **机制与模块。** 跨边界丢字段；`evidence/cycle-55/lane-c-a3-prep/a3_rows.py`：模板没有这一句。
- **基线复现。** 不适用，这是本任务写的依据。
- **逃逸证明。** 首验（`6d33032d` 至 `8b72f655`）事先写了「哪些探针」这一条，判这一条时只写了缺附录 F，没有写缺 P2。派发返工的 N-263 (1) 也只写了附录 F。`a3.sh` 的检查只看生命周期后果一句。
- **逃逸类别。** A：没有一条命令检查四样是否写全。
- **同类普查。** `scan_p2.py`（输出 `scan-p2.txt`）把三路按行合并，列出归「由声明驱动的框架写」、说到规则或引了附录 F、而没有写 P2 的行。
  - 在 D 路补齐之前（`edb193c4`），说到规则、引了附录 F 的除 98 行外还有 8 行；D 路的 `76324904` 都补了。
  - 现在这一组只剩这 98 行。另有 TR-016、HX-172、HX-249 两样都没有，理由在 D 路 `lane-d-u3/proposal.md` 第 4 节，HX-249 我读过，同意。
  - TR-001、TR-128、TR-129、TR-164 在这个合并里没有 P2：B、C 两路也改过这四行，按行取用时盖掉了 D 路补的话。真正合并时要把那一句重新插进去。
- **补救。** 由 `a3_rows.py` 成组写入，不必重判：每行在生命周期后果一句之前加

  > P2 覆盖本行这些写的请求（`X`、`Y`），每一种都有拒绝与接受的探针（`evidence/cycle-54/lane-a/b3/p2-probes.tsv`）。

  种类取**依据里所引的规则分支**，不取 `b3.txt` 的那一栏；逐行应得的种类在 `p2-kinds.txt`。`a3.sh` 加一条检查：每行恰有一句，种类与所引的规则分支相等。这与 D 路给 HX-005、AD-011 等行补的写法一致。
- **阻塞。** 是。「退回还是只删」的第二问包含设计点名要写的内容，答否即退回；D 路四行因同一缺口退回（N-269 (1)），这里不能两样判。

### 卡片 3：28 行把内核给的宿主写成由计算的代码定

主 agent 第三次转来的问题。B 路验收者点出 17 行，查同一误解时另得 11 行。都在 98 行之内，归类与处置不变。

- **现象与名单**（`host_rows.py`、`host-rows.txt`）：

| 原文 | 不成立的行 |
|---|---|
| A「宿主与载荷由计算的代码定」 | HX-093、HX-098 至 HX-113，17 行，全部 |
| B「状态的种类、键的其余部分与值由计算的代码定」 | 38 行里的 22 行：TR-044、047、050、053、057、060、063、067、074、077、081；HX-098 至 HX-101、HX-103 至 HX-106、HX-110、HX-111、HX-113 |
| C「给不给宿主由规则按目标核对，哪一行由计算的代码定」 | 3 行里的 2 行：TR-067、HX-106 |

- **证据。** `compute_full` 的宿主有三处由内核读到的行给，不问计算：建库时（`src/runtime/scheduler.mbt:1744`、`:1790`），新行初始化（`:1969`、`:2026`），迁移重算（`src/migration/keyset_batch.mbt:1698`、`src/migration/recompute_executor.mbt:4154`）。前两处的输出交给 `apply_computation_output`，同一个宿主 id 再交给异步钩子，写进任务表。内部状态的键里有这个宿主（`InternalStateSlot` 的 `Sum`、`Average`、`BooleanCounters`、`Extremum`、`StateMachine`、`RealTime`、`JoinItem`），计时器也按它设（`src/computations/real_time.mbt:189`）。B 路的探针 tx1 走到了新行初始化：应用的 `resolve_target_ids` 只交回「absent」，钩子收到的是「h」。我读了码，没有另做探针。
- **不改的行。** B 的其余 16 行：`compute_incremental` 与 `apply_event` 的宿主只来自 handle 自己的 `resolve_target_ids`（`src/runtime/scheduler.mbt:1312`、`:2128`），是计算的代码；`KeyedProjectionHandle`、`TransformHandle` 的键里没有宿主。C 的 TR-068 同理。写「由这段代码定」的 39 行成立：应用拿着上下文，可以给任何宿主。
- **退回还是只删。** 代码该如此。只删「宿主与」之后，宿主由谁选定就没有写，而这是归类要写全的，所以是退回，不是只删。
- **改成什么。** 照 OV-005 现在的写法：
  - A：「表由定义定，载荷由计算的代码定；宿主只在目标是一列或几列时有，取自 handle 的 `resolve_target_ids` 交回的，或是内核读到的行的 id」。
  - B：「状态的种类与值由计算的代码定；键的其余部分也由它定，但其中的宿主取自 handle 的 `resolve_target_ids` 交回的，或是内核读到的行的 id」。
  - C：「给不给宿主由规则按目标核对；哪一行由名字与宿主定，宿主的来处同上」。
- **能由命令成组写入。** A 是 `a3_rows.py` 的 `OUTPUT` 里的一处；B、C 按 `host-rows.txt` 的名单换用另一种说法。
- **机制与模块。** 证据范围误差：把一条路上的来处写成了全部；`a3_rows.py`。**基线复现**：不适用。**逃逸证明**：首验接受了这几句；本次续验只核差异，没有重读旧文，由 B 路查同类时发现。**逃逸类别** B。
- **阻塞。** 是，并入同一次返工，不另加一圈。别的两路里关于宿主来处的话，B 路已普查过。

## 4. 工具

我的反对照是 `controls.sh`（输出 `controls.txt`）与 `cites_control.py`（输出 `cites_control.txt`），在自己的克隆里跑，`moon` 用替身，没有跑真的探针。

| 改动 | 我的反对照 | 判定 |
|---|---|---|
| `p2-run.sh` | 第一个文件失败、最后一个文件在 js 上失败、编译不过：都退出 1。全过：退出 0，输出与提交的相同 | 接受 |
| `derive-m4.sh`、`a3.sh` | 一个探针失败：分别退出 3 与 1；`APPLY=1` 下改动的文件 0 个 | 接受 |
| `closing_rows.py` | 别的文件里另加一个公开的同名声明、把方法改成 `pub(all)`：都 FAIL，且只有这一行 FAIL | 接受 |
| `a3.sh` 的引行检查 | 把检查的原文取出来，用在改过的 97 行上：句外写别的行号（附录 F 的也算）、句内写不是附录 F 的行号、句子重复、缺句，七种都是 97 行全拦住 | 接受 |
| `disposition.py`、附录 H | 附录 H 只变 HX-082、HX-087、TR-167 与合计一行。L4 的例外只用于已锁定、归「由声明驱动的框架写」或「交互之内的写」的行。D 路的 HX-001、HX-005、HX-080、HX-081 都写明经句柄剩下哪些写，没有一行说「不剩写」；HX-078 归「范围外并已登记」，仍用 L4 | 接受 |

不阻塞的三点：

1. `a3.sh` 的引行检查看不出引了附录 F 里另一条不对的行（反对照 0 / 97）。工作者写明了；这次由 `diff98.py` 逐行比对补上。
2. `p2-run.sh` 不看 `moon` 的退出码：计数全过而进程以 1 退出时仍算通过（反对照 `exit`）。计数那一行在，说明测试都跑完了，本步不受影响。
3. `population-head.tmpl` 写的 L4 还没有这个例外（N-268 (5) 已登记）。

## 5. 补登的 54 行

**名单。** 起点上我自己上溯得 54 个，与 HX-232 至 HX-285 恰好相同。补完之后上溯报 0；拿掉 HX-270 一行再跑，报 1（`count.txt`）。

**归类与分组。** 第 1.1 节事先写的三处单独裁，与工作者的相同：两个 `plan_incremental`、`rerun_post_commit`。逐条对照：

| 第 1.1 节的条件 | 结果 |
|---|---|
| 自己没有写 | 成立。工作者的 `no_write.txt` 从每个函数往下走，语句只在 `before_setup` 之下有，都是查询；我读码没有找到写 |
| 能力与映射不交出去 | 成立。54 个返回类型里没有映射、存储或上下文 |
| 写明写集为空、能力交给谁、交给应用什么 | 成立，另见第 6 节的一个字 |
| 应用的写归交出的那一行 | 成立。14 行借出的都写了归哪一行；HX-282 写明 `PostCommitContext` 能做的三种写归 TR-142 至 TR-144 |

**读码的范围。** 三个 `attach`、两个 `plan_incremental`、`rerun_post_commit`、`rerun_create_mutation_side_effects`、`before_setup`、`effective_update_old_record_policy`、两个 `lock_records`、`PinnedHandle` 的五个，`CustomHandle` 与 `RealDictionaryHandle` 的计算方法，`ScopedSequenceHandle` 的三个，`LookupHandle` 的三个，`RecordStateMachineHandle` 的两个，`StateMachineHandle`、`TransformHandle`、`RealTimeHandle` 的 `resolve_target_ids`，各上下文的 `find_*` 与 `hydrate_lookups`，`redact_mutation_events`。54 行的依据都读过。

**D-19 的四样（主 agent 第二次转来的问题）。** N-269 (3) 要「计算的写经它发生」的行写全四样，把上下文借出的行在内；四样已在另一条已锁定的行里写全、情形相同的，写一句引那一行即可。它在这 54 行交回之后才登记，不算工作者漏做。`four_items.py` 按源码（借出上下文、而且参数里有上下文）逐行分，输出 `four-items.txt`：

| 行 | 数目 | 要不要写四样 |
|---|---|---|
| HX-232 至 HX-245 | 14 | **要**：把参数里的上下文借给应用的回调或被包的 handle |
| HX-246、HX-247 | 2 | 不必：不收上下文，借出的那一层不运行 |
| HX-248 至 HX-281 | 34 | 不必：只读，不交出能写的东西 |
| HX-282 | 1 | 不必：交出的是 `PostCommitContext`，不是计算上下文，也不是事务；三种写已写明归 TR-142、TR-143、TR-144 |
| HX-283 至 HX-285 | 3 | 不必：登记的是引擎的钩子，不是计算的 handle；计时器的写在 TR-036 |

### 卡片 2：HX-232 至 HX-245 没有写 D-19 的四样

- **现象。** 14 行只写「借出的一份与原来的同一个属主」与「回调经它做的写归某行」。经哪些写声明、属主取自哪条绑定、P2 的覆盖、附录 F 的行，四样都没有。
- **为什么现有的转引不够。** N-269 (3) 要引的是**已锁定**而四样写全的行。HX-232 至 HX-240 引的八行（HX-007、HX-008、HX-014、HX-018、HX-020 至 HX-023）是 A3 的，本次因缺 P2 退回。HX-241 至 HX-245 引的 HX-066 至 HX-070 在本分支上还没有裁，「内建的归各 handle 的行」也没有点出是哪些行。
- **先例。** AD-011 与它们情形相同（把上下文借给应用的 `resolve_target_ids`），D 路直接写了四样。
- **机制与模块。** 跨边界丢字段；`evidence/cycle-55/lane-c-a3-r2/new_rows.py`。
- **基线复现。** 不适用。**逃逸证明**：交回时没有这条要求，也没有命令检查。**逃逸类别** C：写到什么程度，交回之后才定。
- **同类普查。** 上表，54 行逐行分过；别的行由 D 路的补齐覆盖。
- **补救。** 由 `new_rows.py` 成组写入，不必重判，14 行同一句，直接写，不等别的行锁定：
  - 写声明：上下文的写方法 TR-145 至 TR-162，P1 都列为 GUARDED；
  - 属主：参数里的上下文的属主，取自 schema 的绑定，用 A3「交出上下文」一组里写属主来处的那一句；
  - P2：七种，`EntityRows`、`RelationLinks`、`RecordColumns`、`GroupHost`、`GlobalValue`、`InternalState`、`Timer`，每一种都有拒绝与接受的探针（`evidence/cycle-54/lane-a/b3/p2-probes.tsv`）；
  - 附录 F：SW-013、SW-015、SW-027、SW-036、SW-039、`insert_entity_row_in_tx`、`insert_relation_link_in_tx`、`upsert_entity_row_by_key_in_tx`、`ensure_entity_row_by_key_in_tx` 各行「由声明决定」的全部对象。

  14 行都是这七种、这九行：借给谁由应用的代码定，应用又能另造内建 handle（探针 wx1），与 A3 里它们所引的行相同。写清这是**经借出的上下文**的写，「本行没有写」仍指本行自己。
- **阻塞。** 是，理由同卡片 1。

**计数。** 5 个判断（14、2、34、1、3），照 N-236 (3)。`unadjudicated.py` 报 48，54 行都在 `done` 里；把 HX-254 的归类拿掉，报 49。

## 6. 只删

**HX-248 至 HX-255，8 行。** HX-232 至 HX-238 也有同一处，随卡片 2 一起改。原文在每行恰出现一次：

```
原文：往下到得了的声明里，能力只交给上面写到的方法，没有一个是写方法
删后：往下到得了的声明里，能力交给上面写到的方法，没有一个是写方法
```

要删的原字是其中的「**只**」。

- **为什么不成立。** 这句话说的是往下到得了的全部声明。这 15 行写到的取映射的方法是 `ComputationContext::table_map`（HX-208），它自己又铸造一次能力，交给 `ERStorage::table_map`（`src/runtime/protocol.mbt:722`，HX-207），而这 15 行没有写到它。
- **代码该如此**：两个都只取映射，不写。
- **删后写全**：「本行没有写」由剩下的话与所引的行承担。能力交给 HX-208，它不是写方法；再往下的一步在 HX-208 自己的行里（「同 HX-207，经上下文持有的存储」）；存储的写都要能力；没有不经存储发出的语句。逐个交接处在所引的 `no_write.txt` 第 1 节。
- **别处没有同一误解**：其余 39 行写到的是 `ERStorage::table_map`、`lend`、`register_engine_hook`，或本来就不铸造能力；这三个方法的正文都不再交出能力。54 行之外没有「能力只交给」的写法。
- HX-240 另核过：`no_write.txt` 给它列了 `table_map`，那是按名字往下走多出来的；`StateMachineHandle` 只有 `src/computations/state_machine.mbt:576` 一处取映射，不在 `resolve_target_ids` 这条路上。行里不写是对的。

## 7. 共同的

- `regen.sh`：`population.md` 重新生成逐字节相同，`violations 0`。
- 位置：420 行，0 处错误。这条命令只查空行、注释行与越界；54 行另用 `positions54.py` 核过：接口文件的那一行写着这个符号或它的 `impl`，定义的首行是这个函数，末行是它的右括号，错误 0。
- 从起点到交验，人口文件只变 A3 的 98 行、附录 H 的三行与合计，新增 54 行；没有删行。`src/` 与测试没有改动。

## 8. 没有验证的

- P2 没有重跑：隔离的 PostgreSQL 停着，照派发不启动。凡是要 PostgreSQL 的都没有跑，包括 `lock_records` 的行锁、`lock_internal_state` 的占位行。
- 整包测试与 `ci.sh` 没有跑。
- 没有与 B、D 两路试合；`scan_p2.py` 只按行合并文字，不合代码。
- `scan-p2.txt` 里 A3 以外的行没有裁定。D 路 `76324904` 补的 82 行不归我验收，只用来对照写法。

## 9. 锁定的行与下一步

- **锁定**：HX-246 至 HX-285，40 行，其中 HX-248 至 HX-255 按第 6 节删后的文字。
- **不锁定**：A3 的 98 行；HX-232 至 HX-245 的 14 行。
- **下一步**：C 路的第一个提交由命令做四件事：98 行各补 P2 一句；其中 28 行改宿主的来处；14 行各补四样；15 行各删一个「只」。
- **续验只需核**：恰变这 120 行（98、14、8）；98 行每行多 P2 一句，种类与 `p2-kinds.txt` 相同，其中 28 行另有卡片 3 的 A、B、C 三处换字，别处不变；14 行是卡片 2 所列的四样；15 行恰少一个字；重新生成相同、违例 0。
