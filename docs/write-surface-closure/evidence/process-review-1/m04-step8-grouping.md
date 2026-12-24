# M-04 第 (8) 步起「M-04 末」各行的分组、孪生抽样与步数重估（只读取数）

取数者：一次只读的取数子 agent。本文不判定任何成果，也不裁定任何行的归类或写的性质。

文中的「是否孪生」只回答一个问题：两行的写入路径、守卫、属主来源，是否只在命令能给出的事实上不同。这是给下一次独立评审重估步数用的计数输入，不是裁定。

- 所有脚本与中间文件在 `/private/tmp/claude-501/s/189661908435/scratchpad/process-review/m04/`，下文记作 `$M`。
- 命令得出的内容与判断性内容分开写，判断性的段落都标「判断」。

## 0. 要点

1. **行数（命令）。**
   - 附录 H 标「M-04 末」的是 **273** 行。
   - 设计契约 1 C 类「转发行（复评 c23）」把 TR-127 从 M-03 末移到 M-04 末，但附录 H 里它仍写 M-03 末。所以实际要裁定 **274** 行。
   - 其中 16 行是决定点名的加闸行，按 B (2)(3) 核对，计 0 个判断。余下 **258** 行要裁定。
2. **判断数（判断加算术）。**

   | 读法 | 判断数 | 逐行读码的非孪生行 | 可孪生的组 | 组的共用条件 |
   |---|---|---|---|---|
   | S，严格读法 | **200** | 152 | 37 组共 106 行 | 11 |
   | L，D-19 读法 | **149** | 92 | 46 组共 166 行 | 11 |

   - 敏感性：
     - 「范围外」一组照 M-02 driver 组的先例整组孪生：L 约 142。
     - 套用 M-02 实测比率：186–299。
3. **步数**（设计第 7 节的算式；校准取 5 或 6，结果相同）。
   - 判断上限 12：S **18** 步，L **13** 步。
   - 判断上限 16：S 14 步，L 10 步。
   - 30 行上限不豁免孪生组时，行数本身给出的下限是 1 + ⌈(258 − 5)/30⌉ = **10** 步。
   - 设计第 7 节估 7 步。触线是「首步之后的剩余步数超过 8」，即合计超过 9 步。上面各情形都触线。
   - 只有「57 行全部转入派生档、上限 16、『范围外』按先例」这一种最乐观的组合是 8 步，不触线。
4. **能完全由命令确立依据的行**（设计写明的做法下）。
   - 上界 57 行（P1 模板的候选）。
   - 若 R-10 不能由命令处置，去掉方法体直接返回 `Mutations` 的 7 行，下界 50 行。
   - 另有 16 行已是机械核对。
   - 8 条前提中，只有第 5 条（附录 F 的引用可由命令求得）现在成立，而且要在 M-04 改动之后重跑；其余 7 条都不成立。
   - 设计没有给出其中两条的做法：
     - 「写声明 → 请求种类 → P2 探针」由命令给出。M-04 末不得引用 (2a) 的事实表。
     - P1 的边覆盖 trait 派发。
5. **抽样（判断）。** 17 对主样本、6 组补充、7 对按规则补读，共 30 对。
   - 严格读法下也是孪生的：7 对。
   - 两种读法下都不是：15 对。
   - 只在 L 下成立：8 对。
   - 关键反例：`MinHandle::compute_full` 与 `StateMachineHandle::compute_full` 的 P1 下降签名相同，但不是孪生。后者返回由应用回调产生的 `Mutations`。

## 1. 取数环境与核对（命令）

**取材。**
- 设计、`population.md` 与证据都取自 `aeb6e9c`（`git show`、`git archive`）。`$M/design.md` 与 `$M/population.md` 是副本。
- 源码解在仓库之外，共两份：
  - `$M/tree0a8/`：`git archive 0a81e35 src`，加上 `aeb6e9c` 的 `evidence/cycle-6/derive` 与 `cycle-22` 两个目录，并放进设计与人口文件的副本。
    - 为了让 `p1.py` 里的 `git grep` 能运行，在这个目录里做了一次 `git init` 并提交，只是临时用。
  - `$M/treeaeb/`：`git archive aeb6e9c src`。

**为什么用两个提交。**
- `population.md` 的 `文件:行`、`all-edges2.tsv` 与 P1 的输出都派生于 `0a81e35` 的 `src`。
- `0a81e35..aeb6e9c` 之间只有 `254b1e4`（M-03 第 1 步加能力参数）改了 `src`，行号因此漂移。
- 所以按行号的连接与 P1 的重跑在 `0a81e35` 上做，抽样读的方法体在 `aeb6e9c` 上**按符号名**定位（`$M/body.py`）。
- 带声明的 218 行全部唯一定位，没有歧义（`$M/body-len.tsv`）。
- 两个提交之间的差异只抽查过：`git diff -U0 0a81e35 aeb6e9c -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' ':!src/storage/*' ':!src/internal/*'` 中与 `Cap` 无关的改动，前 30 行都是加参数后的格式重排。没有全量核对。

| 数 | 值 | 命令 |
|---|---|---|
| 附录 H 行数 | 416 | `` grep -cE '^\| `[A-Z]{2}-[0-9]+` \|' $M/population.md `` |
| 按裁定步 | M-04 末 273、M-03 末 36、M-06 末 9、不再裁定 98 | `` grep -E '^\| `[A-Z]{2}-[0-9]+` \|' $M/population.md \| awk -F'\|' '{s=$7; gsub(/^ +\| +$/,"",s); print s}' \| sort \| uniq -c `` |
| 处置清单核对 | `violations 0` | `cd $M/tree0a8 && python3 -B docs/write-surface-closure/evidence/cycle-6/derive/disposition.py check docs/write-surface-closure/write-surface-closure.md docs/write-surface-closure/population.md` |
| 决定点名 | 未锁定的行中点名 16 行，都是加闸 | 同上，把 `check` 换成 `named`，输出存为 `$M/named.txt` |
| P1 重跑 | 与 `evidence/cycle-22/p1-output.txt` 逐字节相同 | 在 `$M/tree0a8` 中以 bash 运行 `p1.py <derive> all <5 个检查名>` 后 `diff`，输出 `$M/p1-rerun.txt` |
| P1 各声明的角色 | 并集：ENTRY 60、GUARDED 12、REPORT 32、REACHED 67，合计 171，与 P1 输出的 `reached 171` 一致 | `$M/p1reach.py` → `$M/p1reach.tsv`。下降、停止、报出的规则与 `p1.py` 相同，只是多输出已到达的集合 |

## 2. 属性表（命令）

`$M/m04-rows.tsv` 有 274 行，由 `python3 -I $M/extract.py $M` 生成。各列：

| 列 | 含义 |
|---|---|
| `prefix`、`sub` | 编号前缀、小节 |
| `srccat` | 第 3 节的来源类别 |
| `shape` | 符号形态 |
| `receiver`、`trait` | 接收者、trait |
| `file` | 所在文件 |
| `disp`、`dsrc`、`tcat`、`srule`、`lock` | 附录 H 的处置、出处、暂定类别、裁定步规则、锁定状态 |
| `decl` | 声明位置 |
| `is_node` | `node`：在 `all-edges2.tsv` 中有边；`sink-only`：只是含汇点的声明；`-`：都不是 |
| `p1`、`p1_union_role` | 在 P1 各组及并集中的角色 |
| `named` | 在 `disposition.py named` 的点名集合里 |
| `mentioned` | 设计全文提到该编号的位置 |
| `descent_sig` | **以本行为入口、按 P1 规则下降得到的停止点与报出声明**。它不是 P1 的输出行 |
| `n_sink_decls` | 不在守卫处停止时可达的含汇点声明数 |

`decl` 怎样得到：`.mbti` 行按「接收者::方法」解析到包内声明；位置行取所在声明。类型、字段、trait 声明、输出变体共 56 行没有方法体，`decl` 为空。

计数（由该文件统计）：

- **编号前缀：** TR 123、HX 80、SC 42、OV 18、AD 11。
- **形态：**

  | 形态 | 行数 |
  |---|---|
  | 方法 | 96 |
  | `ComputationHandle` 实现 | 44 |
  | 构造函数 | 32 |
  | 回调类型 | 19 |
  | 其它 trait 实现 | 18 |
  | 输出变体 | 18 |
  | 位置行 | 17 |
  | 函数 | 11 |
  | 字段 | 11 |
  | trait 声明 | 8 |

- **处置与暂定类别：**

  | 处置与暂定类别 | 行数 |
  |---|---|
  | 暂定「由声明驱动的框架写」 | 188（含 TR-127） |
  | 暂定「范围外并已登记」 | 51 |
  | 加闸 | 16 |
  | 不关闭（L2） | 12 |
  | 暂定「内核跨包管道」 | 7 |

- **`is_node`：** node 120，sink-only 13，其余 141。
- **在 P1 并集中有角色的：** 74 行。ENTRY 49、GUARDED 12、REPORT 7、REACHED 6。
- **静态下降能到达含汇点的声明、却不被 P1 的 80 个入口到达的：** 58 行。主要是异步引擎、发件箱、定时触发、外部过程、迁移的公开方法；其中 17 行的下降签名里含 `apply_computation_output`：TR-006、014、018、019、022、023、024、038、039、096、125、127、165、166、168，SC-015，AD-008。由 `awk -F'\t' 'NR>1 && $17=="" && $22 ~ /apply_computation_output/' $M/m04-rows.tsv` 得出，其中 G11 有 12 行。
- **被决定点名：** 16 行。设计正文提到编号的有 83 行。
- **P1 的边看不到的写：**
  - TR-122、TR-123、TR-126、TR-145 的下降签名为空，它们经 trait 派发写入。
  - TR-067、TR-068 静态到达 `ComputationContext::schedule_timer`，经 `RuntimeHook::on_schedule_timer` 派发写入。命令：`cd $M/tree0a8 && python3 -I $M/reach_target.py $M`，输出 `$M/reach-schedule-timer.txt`。

**命令给出的候选组键：** `python3 -I $M/groups.py $M/m04-rows.tsv > $M/groups.txt`。
- 键是「处置 × 暂定类别 × 形态 × 包 × trait 方法 × 下降签名」，得到 128 个键：94 个单行，34 个多行共 180 行。
- 下降签名为空的行在这个键下分得过粗，例如 18 个构造函数、17 个回调类型各落在同一个键里。所以第 5 节的计数另外用了两份细分：
  - `.mbti` 签名与「交出的句柄」一栏：`python3 -I $M/mbti_sig.py $M > $M/mbti-sig.tsv`；
  - handle 实现的第一跳 helper 与方法体里出现的输出变体：`cd $M/tree0a8 && python3 -I $M/handle_firsthop.py $M > $M/handle-firsthop.tsv`。

## 3. 孪生的现行定义与两种读法

**设计原文。**
- 第 6 节「判断数的计法」：孪生行是归类相同，且依据除了符号名、`文件:行` 与共用命令给出的逐行事实之外逐字相同的行。例如同一操作的 `_in_tx` 与非事务两种形态，或只差一个构造参数的两个构造函数。
- 契约 1 C 类「计算族保留行的依据（D-19）」：依据写 P1 的输出行、属主所取的绑定（D-11）、P2 的探针、附录 F 的行。各行只在命令给出的事实上不同的，按孪生行计。

**两种读法（判断）。**

| 读法 | 什么算命令给出的事实 | 什么时候计为孪生 | 依据 |
|---|---|---|---|
| **S（严格）** | 只有现有命令的输出 | 读过的一对证实依据会逐字相同，或是纯转发包装 | M-02 已接受的先例：storage 非 DML 组「各调用不同的查询函数……不计孪生」，第 7 步属主守卫组「各行的守卫、写调用……各不相同」 |
| **L（D-19 读法）** | 另把这些当作命令事实：P1 下降签名、`.mbti` 返回类型类别、SQL 表名字面量、附录 E/F 的成员、被转发行的编号 | 同上，但读过的一对显示出非命令差异的仍拆开：返回的输出变体、应用回调、属主来源 | 设计 D-19「对归类的作用」 |

另一条先例：M-02 的 driver 组把 7 个签名各不相同的开放 trait 方法整组计为孪生（8 行 3 个判断）。本文只把它当作「范围外」组的敏感性下限。

## 4. 抽样（判断；源码读的是 `aeb6e9c`）

### 4.1 选法

1. **(a)** 第 2 节命令键下 3 行及以上、有方法体的候选组，取方法体最短与最长的一对，同长取编号小者。
   - 长度由 `$M/body.py --len` 给出，存为 `$M/body-len.tsv`。
   - G0 的加闸组不抽，它们不按孪生裁定。
   - 没有方法体的组（回调类型、字段、输出变体）改用签名比较，归入 (c)。
2. **(b)** 只有 2 行的候选组，取这一对。
3. **(c)** 强制加入的对：
   - 跨下降签名的同一 trait 方法；
   - OV-003 对 OV-001；
   - 回调类型；
   - 迁移、异步跨引擎、已锁定带前提、内核管道、引擎构造各一对。
4. **(d)** 补充核对：纯转发与同一函数内的几处。

读码命令：`python3 -I $M/body.py $M/treeaeb $M/m04-rows.tsv <编号>`，从行的文件里按符号定位声明并打印方法体。必要时沿 `all-edges2.tsv` 看第一、二跳。

第一稿漏了 (a) 规则下的 7 对，已补读，即 4.2 表中的 A1–A7。

### 4.2 逐对结论

| # | 对 | 选法 | 写入路径、守卫、属主来源是否只在命令事实上不同 | S | L |
|---|---|---|---|---|---|
| 1 | TR-056 `MinHandle::resolve_target_ids` 对 TR-043 `AverageHandle::resolve_target_ids` | (a) | 是。前者经 `ExtremumCore::resolve_target_ids`（`extremum.mbt:1119`）转到 `resolve_agg_target_ids`，后者直接调用它（`agg_common.mbt:2089`）。唯一的写是 `ctx.ensure_group_host_by_key`（`:2271`、`:2330`），宿主与键列都取自 handle 自持的 `binding` 与 `target_scope`，现在都没有守卫。Min 多出的早返分支不写。同组其余 7 行都只是这两种转调之一，已逐个查看 | 是 | 是 |
| 2 | TR-057 `MinHandle::compute_full` 对 TR-074 `StateMachineHandle::compute_full` | (a)，下降签名相同 | **否。** Min 只写赢家状态，返回 `Value` 或 `Skip`（`extremum.mbt:1765`）。StateMachine 写持久化状态，调用应用注册的 state-mutation 回调（交出 `ctx`），返回 `Mutations(emitted)` 或 `Value`。P1 的下降里看不到返回的输出变体，也看不到应用回调 | 否 | 否 |
| 3 | TR-053 `CountHandle::compute_full` 对 TR-083 `TransformHandle::compute_full` | (c) | **否。** Count 只写内部状态，返回 `Value`。Transform 经 `align_entity_source` / `align_relation_source` 写属主实体与关系行（目标取自 `target_scope`），调用应用的 `data_fn(ctx, …)`，返回 `Mutations` | 否 | 否 |
| 4 | TR-078 `SummationHandle::compute_incremental` 对 TR-054 `CountHandle::compute_incremental` | (a) | 基本是。两者都经 `apply_sql_atomic_delta_in_tx` 写目标属性（实体与属性取自 `target_scope`），都写内部状态，都返回 `Value`、`Skip`、`FullRecomputeFallback`（`summation.mbt:141` 起），差别只在算术。Summation 的 `state_key` 来源**未验证** | 否（第一跳不同） | 是 |
| 5 | HX-108 `RecordStateMachineHandle::new` 对 HX-099 `AverageHandle::new` | (a) | 写入面相同：用调用方给的 id、target、spec 造 handle，经 `from_table_map` 构造。RSM 不收 schema、传 `None`。交出的 handle 类型由签名给出 | 否（签名形态不同） | 是 |
| 6 | HX-007 `register_dictionary_compute` 对 HX-008 `register_dictionary_incremental` | (a) | 方法体都只是把回调存进映射，回调都收到 `ComputationContext`。但返回类型不同，`SqlValue` 对 `ComputationOutput`（任一变体，含 `Mutations`），内核据此做的写不同 | 否 | 否（L 只合并返回类别相同的） |
| 7 | HX-035 `StateMutationFn` 对 HX-029 `DictionaryComputeFn` | (c) | 同上：一个返回事件，一个返回值 | 否 | 否 |
| 8 | OV-003 `ComputationOutput::Mutations` 对 OV-001 `::Value` | (c) | **否。** `apply_computation_output`（`scheduler.mbt:1511`）对 `Mutations` 只把调用方给的事件推入 `emitted_out`（R-10）；对 `Value` 则写目标属性，并可能硬删宿主 | 否 | 否 |
| 8b | OV-007 `SyncValue` 对 OV-010 `SyncMutations` | (d) | 都在 `execute_compute_outcome_in_tx`（`async_computations/handle.mbt:291–293`）的同一个 `match` 里翻译成 `ComputationOutput` 的变体，分别对应 OV-001 与 OV-003。OV-008、OV-009 不同：它们在本地经 `apply_return_result_in_tx` 应用（`:295–312`），与 OV-015、OV-016 走同一个函数，因此在 L 中分别与后两者配对 | 否 | 是 |
| 9 | SC-022 `ComputationRegistry::register_binding_factory` 对 SC-032 `Controller::register_computation_binding_factory` | (c) | **否。** SC-032 转调 SC-022，另外置 `scheduler_dirty`，是转发行 | 否 | 否 |
| 10 | SC-013 `with_owner_scope` 对 SC-011 `with_full_old_record_entities` | (c) | **否。** 前者的属主来自调用方参数，后者是常量 `None` | 否 | 否 |
| 10b | SC-015、SC-016、SC-017 | (d) | 是。三处都是 `ctx.with_owner_scope(Some(handle.target()))`，其中 `handle` 取自 `self.handles[…]`（`scheduler.mbt:1716` 起、`:1967`、`:2088`） | 是 | 是 |
| 10c | SC-013 对 SC-014 | (d) | 是。同一函数的签名行与 `active_owner: owner` 一行 | 是 | 是 |
| 11 | HX-093 `AsyncComputationHandle::new` 对 HX-094 `ExternalProcessEngine::new` | (a) | **否。** 前者交出计算 handle（D-12），后者交出引擎（写发件箱与定时触发表） | 否 | 否 |
| 12 | TR-025 `OutboxEngine::on_setup` 对 TR-015 `ExternalProcessEngine::on_setup` | (a) | 两者都写 DDL。TR-015 另建一张表，并给 `storage_cache` 改绑（附录 E 的改绑点） | 否 | 是（改绑与否、表名是命令事实） |
| 13 | TR-028 `claim_outbox_batch_in_tx` 对 TR-029 `claim_outbox_batch` | (b) | 是。TR-029 开 `ReadCommitted` 事务后原样转调 TR-028，正是设计里的例子 | 是 | 是 |
| 14 | TR-086 `generate_migration_diff` 对 TR-087 `validate_approved_diff` | (b) | 是。两者到达写汇点只经 `get_cascade_aware_deletion_scope` → `simulate_cascade_deletion_scope_inner`（调用图的第一、二跳）。「模拟在回滚事务里」是两者共用的读码条件，**未验证** | 是 | 是 |
| 15 | TR-032 `OutboxEngine::reclaim_expired_leases` 对 TR-040 `ScheduledTriggerEngine::reclaim_expired_leases` | (c) | 语句形状相同，但写的是不同的框架表，前者另有 topic 过滤 | 否 | 是 |
| 16 | TR-150 `set_owned_global_value` 对 TR-159 `update_owned_property` | (c) | **否。** 守卫不同；存储方法不同，TR-159 还按关系与实体分支；TR-159 的补丁列可以是内联外键列（E3 一类，P1 看不进停止点内部）。与 M-02 第 7 步已接受的结论一致 | 否 | 否 |
| 17 | TR-146 `lock_internal_state` 对 TR-148 `atomic_compare_and_set_internal_state` | (c) | 守卫相同（`require_internal_state_key`，只查前缀），对象都是调用方选定的 `_RealDictionary_` 键，存储方法不同。按 M-02 storage 非 DML 组的先例，S 不计孪生 | 否 | 是 |
| A1 | SC-041 `Scheduler::last_routed_candidate_count` 对 SC-028 `ComputationRegistry::resolve_schema_handles` | (a) | **否。** 前者是 3 行的只读 getter；后者经工厂按绑定建 handle，`self.handles` 不经 schema 核对直接并入（D-11 的路径） | 否 | 否 |
| A2 | AD-004 `registered_computation_ids` 对 AD-002 `AsyncComputationEngine::register` | (a) | **否。** 前者只读；后者按定义里的目标认领任务表名（D-12） | 否 | 否 |
| A3 | TR-145 `ComputationContext::schedule_timer` 对 TR-122 `notify_pii_erasure_hooks_with_context_in_tx` | (a) | **否。** 都只派发给钩子，但派发的是不同的 trait，参数也不同，所写的对象由各自的实现决定（TR-036、TR-027 一类）。P1 没有派发边 | 否 | 否 |
| A4 | TR-047 `EveryHandle::compute_full` 对 TR-044 `AverageHandle::compute_full` | (a) | 基本是。都锁宿主或锁内部状态，状态键由 `handle_id` 与 `host_id` 求得，都写内部状态，都返回 `Value` 或 `Skip`，第一跳的 helper 不同 | 否（第一跳不同） | 是 |
| A5 | TR-048 `EveryHandle::compute_incremental` 对 TR-045 `AverageHandle::compute_incremental` | (a) | 基本是。都写由 `handle_id` 求得的内部状态，返回 `Value`、`Skip`、`FullRecomputeFallback`。Every 的状态键在 helper 内，**未验证** | 否 | 是 |
| A6 | TR-058 `MinHandle::compute_incremental` 对 TR-068 `RealTimeHandle::compute_incremental` | (a) | **否。** RealTime 经 `evaluate_and_persist` 到达 `schedule_timer`，再经派发写定时触发（P1 看不到）；Min 只写赢家状态 | 否 | 否 |
| A7 | SC-005 `register_computation` 内的注册调用 对 SC-002 `resolve_schema_handles` 的第 1 个来源 | (a) | **否。** 前者把调用方给的 handle 注册进注册表（SC-031 已按 D-11 加闸）；后者把已注册的 handle 不经 schema 核对并入解析结果 | 否 | 否 |

**补充核对 (d)：**

| 对 | 结论 |
|---|---|
| TR-018 对 TR-019 | 都原样转调 `settle_external_process_impl`，是孪生 |
| TR-006 与 TR-039 | 都转发到 TR-038：前者经 `ManagedRuntime.triggers`，后者新建引擎，是孪生 |
| TR-070、TR-071、TR-072 | **不是**孪生。TR-071 用调用方给的 `storage` 与 `driver` 自己做重试；TR-072 经 `run_in_retryable_framework_transaction` 与 `ComputationContext::new`。属主与事务的来源都不同 |

**合计 30 对。**
- S、L 都为「是」：7 对（1、10b、10c、13、14、TR-018/019、TR-006/039）。
- 两种读法下都不是：15 对（2、3、6、7、8、9、10、11、16、A1、A2、A3、A6、A7、TR-070/071/072）。
- 只在 L 下成立：8 对（4、5、8b、12、15、17、A4、A5）。

## 5. 计数与步数

### 5.1 分组与判断数

判断性的输入都写在 `$M/count.py` 里：
- 分组；
- 手工指定的孪生集合，证据见第 4 节与下表的「依据」栏；
- 每组的共用条件计 1 个判断。

其余的算术由脚本完成：`python3 -I $M/count.py $M > $M/count-output.txt`。这个文件末尾列出了每个孪生集合的成员，以及派生档候选的清单。

| 组 | 行 | S：非孪生 / 孪生组（行） / 判断 | L：非孪生 / 孪生组（行） / 判断 | 依据 |
|---|---|---|---|---|
| G0 决定点名的加闸行（TR-124/125/126/140/141/147/158/165–168，SC-010/026/031/037/038） | 16 | 0 | 0 | 契约 1 C 类：关闭类由验收者核对点名与 B (2)(3) |
| G1 已锁定、依据带前提的不关闭行（TR-150–157、TR-159–162） | 12 | 12 / 0 / **13** | 4 / 3（8） / **8** | 第 16 对；M-02 第 7 步的先例。L 按请求种类合并 |
| G2 暂定内核管道（TR-122/123/145/146/148/149/163） | 7 | 5 / 1（2） / **7** | 2 / 2（5） / **5** | TR-123 转发给 TR-122；第 17 对、A3 |
| G3 范围外：回调、开放 trait、字段 | 47 | 12 / 11（35） / **24** | 6 / 6（41） / **13** | 按 `.mbti` 返回类别分（`count.py` 中的 `rclass`，正则取得，**没有逐行核对**），S 另按形态拆。HX-077 交出原始 `TransactionConn`，HX-084 交出 `AsyncReturnContext`，各自成行。第 6、7 对 |
| G4 注入故障的 driver 包装（TR-088–091） | 4 | 4 / 0 / **5** | 0 / 1（4） / **2** | **没有读** |
| G5 `ComputationHandle` 实现 | 44 | 19 / 9（25） / **29** | 16 / 7（28） / **24** | S 按「trait 方法 × 第一跳 helper」（命令）。L 按「trait 方法 × 下降签名 × 方法体里的输出变体」（命令），再按第 4 对、A5 合并，按 `reach_target.py` 拆出 TR-067。第 1–4 对、A4–A6 |
| G6 handle 产出（内建构造 18 行、HX-107、SC-018–021、HX-093） | 24 | 9 / 2（15） / **12** | 4 / 2（20） / **7** | 第 5 对；SC-018 与 SC-019 按 D-11 (iv) 逐个列出 |
| G7 引擎的产出与外露（HX-088–092、094–097、114、115、117、HX-006） | 13 | 13 / 0 / **14** | 8 / 2（5） / **11** | 第 11 对 |
| G8 注册表、工厂、调度器读方法（SC-022–025、027–030、032–036、039–042） | 17 | 3 / 7（14） / **11** | 3 / 5（14） / **9** | 第 9 对、A1 |
| G9 定属主位置（SC-001–009、SC-011–017） | 16 | 11 / 2（5） / **14** | 9 / 3（7） / **13** | 第 10、10b、10c 对，A7；SC-007 与 SC-008 只在 L 合并，**没有读** |
| G10 输出变体（OV-001–018） | 18 | 16 / 1（2） / **18** | 7 / 5（11） / **13** | 第 8、8b 对 |
| G11 异步引擎、迁移、TR-127、AD 行 | 56 | 48 / 4（8） / **53** | 33 / 10（23） / **44** | 第 12–15 对、A2、补充核对 |
| **合计** | **274** | **152 行非孪生（不含 G0）/ 37 组（106 行）/ 200** | **92 / 46 组（166 行）/ 149** | |

**敏感性（判断）。**
- **G3 下限。** 照 M-02 driver 组的先例，把交出 `ComputationContext` 的回调与开放 trait 方法整组计为一个孪生集合，G3 约为 6，L 合计约 142。
- **M-02 实测比率**（population.md 第 6 节）。
  - 非关闭、非「范围外」的语义组，每个判断约 0.75–1.25 行：第 3 步 15 行 12 个判断，第 5 步 6 行 8 个判断（另有 4 个复核），第 6 步非机械部分 7 行 8 个判断，第 7 步 12 行 14 个判断。
  - 第 2 步没有计入比率。它的 27 行里有 19 行是 D-06 点名删除的关闭行，相当于这里的 G0；余下的 driver 组是 8 行 3 个判断，只用作 G3 的先例，比率约 2.7。
  - 套用到这里：G3 以外的 211 行按 0.75–1.25 计，是 169–282 个判断；G3 的 47 行按 2.7 计，约 17 个。合计 **186–299**。
  - 本模型的 S 是每个判断 1.29 行，L 是 1.73 行，**都比 M-02 的实测乐观**。

### 5.2 换算成步数

算式取设计第 7 节的写法：1 个校准步，加 ⌈(J − 校准判断数) / 判断上限⌉。校准判断数取 5 与 6，两者结果相同。

30 行上限只豁免一种孪生组：逐行事实全由命令给出、验收者对每一行复跑该命令的。本文的孪生集合中：
- 可能满足豁免的：靠 P1 下降、`.mbti` 行、调用图第一跳、转发边成立的集合，即 G3、G5、G6、G8、G11 的大部分；
- 不满足的：L 读法中按请求种类、表名或改绑合并的集合。

逐个是否满足，要等验收者复跑命令，**没有验证**。所以下表把「全不豁免」与「孪生行全部豁免」两种行数下限都列出。

| 情形 | J | 判断上限 12 | 判断上限 16 | 30 行下限：全不豁免 / 孪生全豁免 | 合计（上限 12 / 16） |
|---|---|---|---|---|---|
| S，258 行 | 200 | 1 + ⌈195/12⌉ = 18 | 1 + ⌈195/16⌉ = 14 | 1 + ⌈253/30⌉ = 10 / 1 + ⌈147/30⌉ = 6 | **18 / 14** |
| L，258 行 | 149 | 1 + ⌈144/12⌉ = 13 | 1 + ⌈144/16⌉ = 10 | 10 / 1 + ⌈87/30⌉ = 4 | **13 / 10** |
| L，G3 按先例 | 约 142 | 1 + ⌈137/12⌉ = 13 | 1 + ⌈137/16⌉ = 10 | 10 / 4 | 13 / 10 |
| S，57 行转入派生档 | 158 | 1 + ⌈153/12⌉ = 14 | 1 + ⌈153/16⌉ = 11 | 1 + ⌈196/30⌉ = 8 / 5 | 14 / 11 |
| L，57 行转入派生档 | 119 | 1 + ⌈114/12⌉ = 11 | 1 + ⌈114/16⌉ = 9 | 8 / 4 | 11 / 9 |
| L，派生档只转入下界 50 行 | 126 | 1 + ⌈121/12⌉ = 12 | 1 + ⌈121/16⌉ = 9 | 8 / 4 | 12 / 9 |
| L，57 行转入派生档，G3 按先例 | 约 112 | 1 + ⌈107/12⌉ = 10 | 1 + ⌈107/16⌉ = 8 | 8 / 4 | 10 / **8** |
| M-02 实测比率 | 186–299 | 1 + ⌈181/12⌉ 至 1 + ⌈294/12⌉ = 17–26 | — | — | 17–26 / — |

几点说明：
- 「57 行转入派生档」一行的 J 由 `count.py` 从具体行集求出：把这些行从各组与孪生集合中去掉，只剩一行的集合按单行计，没有剩余行的组不计共用条件。它不是「约 30 个判断」的口算。
- 两种派生档情形各自减少的判断数：S 减 42，L 减 30。

**与设计第 7 节对照。**
- 设计估 7 步，即 1 + ⌈64/12⌉，约 70 个判断。
- 核对点（复评 c20，不变）是：首步验收时，推算的剩余步数超过 8 就提请复评，相当于合计超过 9 步。
- 表中只有最后一种最乐观的组合（L、57 行转入派生档、G3 按先例、判断上限 16）合计 8 步，不触线。其余组合都触线。
- 判断上限升到 16 有条件：连续两步首验接受、独立裁定且全部一致。
- 不论孪生怎样分，只要孪生组不豁免 30 行上限，258 行本身就给出 10 步的下限。

**偏差的主要来源（判断）。**
- G11 共 56 行、44–53 个判断，单这一组就要约 4–5 步。其中只有 TR-013 与 AD-009 被 P1 的 80 个入口到达。其余 54 行不被到达，没有读过，是否替计算写入还不知道，套不上 P1 模板。
- G5 共 44 行、24–29 个判断。返回 `Mutations`、调用应用回调或经派发写入的实现各自成行。
- G9、G10 各约 13–18 个判断。各个定属主位置的属主来源不同，各个输出变体的应用路径不同。
- 与过程复盘第 4.3 节对照：复盘对「范围外」估 1–5、「handle 实现」估 3–15、「输出变体与异步定义」估 4–8，本文分别是 G3 13–24、G5 24–29、G10 13–18。复盘对「框架写其余」估 50–79，与本文 G8+G9+G11 的 66–78 接近。

## 6. 问 4：哪些行的依据可以完全由命令输出确立

### 6.1 设计写明的做法

计算族保留行的依据由四件事构成：
- P1 的输出行；
- 属主所取的绑定（D-11）；
- P2 的探针编号；
- 附录 F 的行。

出处：D-19「对归类的作用」与契约 1 C 类「计算族保留行的依据」。

### 6.2 候选行（命令加判断，`count.py` 中的 `DERIV_UP` 与 `DERIV_LO`）

- **上界 57 行：**
  - P1 base 组中、在 M-04 末行里的 handle 实现入口 42 行，去掉经派发写入的 TR-067、TR-068，余 40 行；
  - `ComputationContext` 的写方法 15 行，即 G1 的 12 行加 TR-146、TR-148、TR-149；
  - AD-009；
  - TR-013。它报出的 `mark_task_status_in_tx` 要进排除表。
- **下界 50 行：** R-10 不能由命令处置时，再去掉方法体里直接返回 `Mutations` 的 7 行（TR-066、069、074、075、083、084、085，见 `$M/handle-firsthop.tsv` 第 5 列）。经 helper 间接返回的没有统计，**未验证**。
- **G0 的 16 行**已经是机械核对，前提是各加闸落地。
- **其余 201 行不在模板内：**
  - G3、G6–G10 的依据讲的是交出物、属主来源、`match` 分支，P1 的声明粒度给不出这些。
  - G11 中除 TR-013、AD-009 之外的 54 行，不被 P1 的 80 个入口到达，没有读过。

### 6.3 前提与现状

| # | 前提 | 现状 |
|---|---|---|
| 1 | 授权规则落地，P1 用规则名重跑 | 不成立（M-04 第 (6) 步） |
| 2 | 未经规则的写声明为 0，含排除表 | 不成立：本提交上报出 32 个；排除表要在 (2a) 读码后才有 |
| 3 | P2 探针按请求种类存在，并有命令给出「写声明 → 请求种类 → 探针编号」 | 探针不存在。映射目前只能来自 (2a) 的事实表，那是读码产物，而设计写明 M-04 末不得引用该表。**设计没有给出这条命令** |
| 4 | D-11 (iv)「同类」要求的内建 handle 绑定参数清单由命令派生 | 不存在。检索过 `evidence/cycle-17/review-c16/verification.md`、`probes.mbt`、`cycle-19`、`cycle-21`、`cycle-24`，以及 `population.md`、评审与验收记录，只有 E1、E4 两个实例，没有逐 handle 的清单。M-04 第 (6) 步写的是「重新派生」，现在没有这个脚本 |
| 5 | 附录 F 的引用可由命令求得 | **成立**：`gen_population.py` 由 `storage-edges.tsv`、`writeset-edges.tsv` 求出「到达的写声明」一栏。但它派生于 `0a81e35`，M-04 改动之后要重跑 |
| 6 | P1 的边覆盖 trait 派发 | 不成立（population 第 1 节 (xvi)-5）。TR-145、TR-067、TR-068 的写看不到 |
| 7 | 停止点内部的正确性（E3 一类）由 P2 覆盖 | 要等第 3 条 |
| 8 | R-10、R-11 有可由命令核对的结论 | 都开放 |

把这些行整组归入「派生与确定性核对」档会改变步的大小，属于冻结项，由评审决定。现行的分档里，这一档只列了处置清单、写集表、P1 的输出，不包括归类本身。

## 7. 未验证事项

- 第 4、14 对与 A5 里标出的事实。
- 只在 L 中合并、而没有读过的集合：
  - SC-007 与 SC-008；
  - TR-088–091；
  - SC-022–025、SC-032–035 组内的逐对比较；
  - OV-004 与 OV-018（只看了 `match` 分支，都是 `()`）；
  - L 的 G11 中的 TR-034 与 TR-042、TR-030 与 TR-031、AD-003/004/006/007、TR-092 与 TR-095、TR-015/025/035 中的 TR-035；
  - G1 按请求种类合并的三组。
- G3 的返回类别由正则取得，没有逐行核对。
- G5 中经 helper 间接返回 `Mutations` 的实现个数。
- 分组、孪生集合与「每组共用条件计 1」都是取数者的判断，不是裁定。
- M-04 末的裁定在 M-04 改动之后的代码上进行，本文读的是 `aeb6e9c`，所以全部数字都是代理估计。

## 8. 文件（都在 `$M` 下）

| 路径 | 内容 |
|---|---|
| `extract.py` → `m04-rows.tsv` | 274 行属性表 |
| `p1reach.py` → `p1reach.tsv` | P1 各组的声明角色 |
| `p1-rerun.txt` | P1 重跑结果 |
| `named.txt` | 决定点名集合 |
| `groups.py` → `groups.txt` | 命令键下的候选组 |
| `mbti_sig.py` → `mbti-sig.tsv` | `.mbti` 签名与「交出的句柄」一栏 |
| `handle_firsthop.py` → `handle-firsthop.tsv` | handle 实现的第一跳 helper 与方法体里的输出变体 |
| `reach_target.py` → `reach-schedule-timer.txt` | 静态到达 `schedule_timer` 的行 |
| `body.py`、`body-len.tsv` | 在 `aeb6e9c` 上按符号定位方法体，以及方法体长度 |
| `count.py` → `count-output.txt` | 分组、孪生集合、判断数、步数、派生档的两种情形 |
| `tree0a8/`、`treeaeb/` | 解到仓库之外的源码；`tree0a8` 含临时的 `git init` |
| `design.md`、`population.md` | `aeb6e9c` 上的副本 |

`$M` = `/private/tmp/claude-501/s/189661908435/scratchpad/process-review/m04`
