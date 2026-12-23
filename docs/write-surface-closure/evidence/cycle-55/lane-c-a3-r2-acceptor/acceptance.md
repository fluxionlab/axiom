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
| 一、A3 的 98 行 | **退回**，只缺一句：P2 覆盖本行的哪些请求种类（卡片 1）。这次返工要做的（生命周期后果引附录 F、58 行多引一行、三行删字）全部做到，不必重判 |
| 二、三个工具与附录 H | **接受** |
| 三、补登的 54 行 | **接受**。其中 15 行各只删一个「只」字（第 6 节），54 行按删后的文字锁定 |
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

依开头的引用 `b3/b3.txt` 不能代替，理由有三：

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
- **同类普查。** 三路按行合并之后（`scan_p2.py`、`scan-p2.txt`，取 lane-b `8b34ac0b`、lane-d `edb193c4`）：
  - 说到规则、引了附录 F 而没有写 P2 的，除 98 行外还有 8 行：TR-013、TR-093、OV-001、OV-014、OV-015、OV-016、HX-230、HX-231。
  - **`lane-d-u2-acceptor/scan.py` 看不到这些行**：它遇到「附录 F」就跳过。N-269 (4) 定的合并后核对若照原样用它，会漏掉这一类，连这 98 行也会漏。
  - 说到规则而两样都没有的 31 行、只引附录 F 的 10 行，名单在 `scan-p2.txt`。这是命令的名单，我没有逐行裁定，其中有不经计算写、不必写的。
- **补救。** 由 `a3_rows.py` 成组写入，不必重判：每行在生命周期后果一句之前加

  > P2 覆盖本行经它写的请求（`X`、`Y`），每一种都有拒绝与接受的探针（`evidence/cycle-54/lane-a/b3/p2-probes.tsv`）。

  种类取**依据里所引的规则分支**，不取 `b3.txt` 的那一栏；逐行应得的种类在 `p2-kinds.txt`。`a3.sh` 加一条检查：每行恰有一句，种类与所引的规则分支相等。这与 D 路 `edb193c4` 给 HX-005 等行补的写法一致。
- **阻塞。** 是。「退回还是只删」的第二问包含设计点名要写的内容，答否即退回；D 路四行因同一缺口退回（N-269 (1)），这里不能两样判。

**续验只需核**：恰变这 98 行，每行只多这一句，种类与 `p2-kinds.txt` 相同，重新生成相同、违例 0。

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

**不写 P2 与附录 F 是对的。** 它们自己没有计算的写。借出上下文的 14 行照 N-269 (3) 写了一句引那一行；引到的 A3 各行补上 P2 之后，四样就都在那里。HX-241 至 HX-245 引的 HX-066 至 HX-070 还没有裁，写全四样由裁它们的一路负责。

**计数。** 5 个判断（14、2、34、1、3），照 N-236 (3)。`unadjudicated.py` 报 48，54 行都在 `done` 里；把 HX-254 的归类拿掉，报 49。

## 6. 只删

15 行：**HX-232 至 HX-238、HX-248 至 HX-255**。原文在每行恰出现一次：

```
原文：往下到得了的声明里，能力只交给上面写到的方法，没有一个是写方法
删后：往下到得了的声明里，能力交给上面写到的方法，没有一个是写方法
```

要删的原字是其中的「**只**」。

- **为什么不成立。** 这句话说的是往下到得了的全部声明。这 15 行写到的取映射的方法是 `ComputationContext::table_map`（HX-208），它自己又铸造一次能力，交给 `ERStorage::table_map`（`src/runtime/protocol.mbt:722`，HX-207），而这 15 行没有写到它。
- **代码该如此**：两个都只取映射，不写。
- **删后写全**：写集为空、能力交给谁、映射不交出去，都还在，都为真。
- **别处没有同一误解**：其余 39 行写到的是 `ERStorage::table_map`、`lend`、`register_engine_hook`，或本来就不铸造能力；这三个方法的正文都不再交出能力。54 行之外没有「能力只交给」的写法。

## 7. 共同的

- `regen.sh`：`population.md` 重新生成逐字节相同，`violations 0`。
- 位置：420 行，0 处错误。
- 从起点到交验，人口文件只变 A3 的 98 行、附录 H 的三行与合计，新增 54 行；没有删行。`src/` 与测试没有改动。

## 8. 没有验证的

- P2 没有重跑：隔离的 PostgreSQL 停着，照派发不启动。凡是要 PostgreSQL 的都没有跑，包括 `lock_records` 的行锁、`lock_internal_state` 的占位行。
- 整包测试与 `ci.sh` 没有跑。
- 没有与 B、D 两路试合；`scan_p2.py` 只按行合并文字，不合代码。
- `scan-p2.txt` 里 A3 以外的行没有裁定。

## 9. 锁定的行与下一步

- **锁定**：HX-232 至 HX-285，54 行，其中 15 行按第 6 节删后的文字。
- **不锁定**：A3 的 98 行。
- **下一步**：C 路的第一个提交由命令给 98 行各补 P2 一句，给 15 行各删一个「只」；续验只核第 3 节末尾所列。
