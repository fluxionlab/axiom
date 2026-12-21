# 第 43 圈 B 路：R-10 判据试验（M-04 第 (5) 步）

- **基线。** 任务分支 `6fc6214`。仓库的 `src/` 未改动。
- **插桩。** 只在暂存克隆里做，差异存为 `instrumentation/c1.diff`（对 `6fc6214`，8 个文件，+269/−14）。
  - `instrumentation/make-tree.sh <repo> 6fc6214 <dir> c1` 从提交导出源码树，打上差异，并检查两个目标都能编译。在本角色的暂存目录里跑过一次：两个目标的 `moon check` 退出码都是 0；得到的树与实际跑测试的插桩树逐文件相同（`diff -r` 无输出）。
  - 打补丁用的三个一次性脚本也在 `instrumentation/`。
- **路径简写。** 文件名不带目录时，指本目录 `docs/write-surface-closure/evidence/cycle-43/lane-b/` 下的文件。下文的 `文件:行` 都按 `6fc6214` 计。

## 1. 候选判据

本次只实现一条候选，记为 C1。

**C1（写入账本）。** 内核交给计算的每个 `ComputationContext` 带一个账本。
- **记账。** context 的 12 个写方法每调用一次，就把存储层这次追加到调用者 `emitted` 数组里的事件，按值复制一份记入账本。12 个方法是：
  - `create_owned_entity`、`update_owned_entity`、`upsert_owned_entity_by_key`、`delete_owned_entity`；
  - `create_owned_relation`、`update_owned_relation_by_id`、`delete_owned_relation`；
  - `update_owned_property`、`atomic_delta_owned`；
  - `compare_and_set_owned`、`compare_and_set_relation_owned`；
  - `advance_external_process_fence`。
- **新账本。** 每个 context 构造时账本为空。四处构造是 `new`、`with_full_old_record_entities`、`for_runtime_hook`、`with_owner_scope`，因此每次 `with_owner_scope` 都从空账本开始。
- **核对。** handle 交回内核的每个事件，必须按值等于账本里一条尚未用过的条目。比较六项：`kind`、`record_name`、`record_id`、`record`（字段与关系）、`old_record`、`changed_keys`。匹配上的条目随即标为已用，同一条目只能匹配一次。
- **快照深度。** 记账时复制 `record` 与 `old_record` 的 `fields` 和 `relations` 两张表（`Map::copy`），以及 `changed_keys`。`relations` 的值（`HydratedRelation`）不再往下复制，所以写入之后改动关系值内部的内容，插桩里的 C1 查不出来。T1 只改了顶层字段。
- **拒绝。** 任一事件找不到匹配，整次输出被拒：抛出 `RuntimeError::ComputationFailed`，迁移通道是 `MigrationError::Runtime`，所在事务回滚。
- **判据回答的问题。** 内核凭什么判定某个事件对应计算在其声明范围内的一次真实改动？C1 的答法：事件是存储层为一次写报告的，这次写经由内核交给该计算的 context 发出，而且发出的就是这次调用。范围由 12 个写方法对 owner 的检查保证，C1 不另查范围。

C1 拒绝四类事件，对应的探针见第 4 节：
- 没有写入支撑的事件（伪造）；
- 写入之后被改过内容的事件（T1）；
- 同一事件交回两次（T2）；
- 内容与库中现有行一致、但本次调用并没有写的事件（T3）。

**插桩输出。** 每次核对的事件列表非空时，打印一行：

`W43|<通道>|<计算>|n=|rej=|unused=|nt=|ord=`

| 字段 | 含义 |
|---|---|
| `n` | 交回的事件数 |
| `rej` | 被拒的事件数 |
| `unused` | 核对之后账本里仍未用过的条目数 |
| `nt` | 记录不是本计算目标记录的事件数；非零时另打印 `own=` 与 `ntnames=` |
| `ord` | 匹配上的账本位置是否沿列表递增 |

有事件被拒时，另打印 `first=` 与 `keymatch=`。`keymatch=yes` 表示有一条未用的账本条目与被拒事件的种类、记录名和 id 相同，只是内容不同。

## 2. 各通道的核对点

| 通道 | 事件交给内核的位置 | C1 的核对点（插桩后的位置，见 `c1.diff`） |
|---|---|---|
| OV-003 `ComputationOutput::Mutations` | `src/runtime/scheduler.mbt:1534` `apply_computation_output` 的 `Mutations` 分支 | 同一分支的开头，通道名 `sched` |
| OV-010 `AsyncComputeOutcome::SyncMutations` | `src/async_computations/handle.mbt:293` 转为 OV-003 | 经 OV-003 的核对点（`sched`） |
| OV-017 经 Resolved 路径 | `src/async_computations/handle.mbt:352` 转为 OV-003 | 经 OV-003 的核对点（`sched`） |
| OV-017 经 `handle_async_return` 路径 | `src/async_computations/handle.mbt:183` `apply_return_result_in_tx` 的 `Mutations` 分支 | 同一分支的开头，通道名 `ov017h` |
| `compute_batch_incremental` | `src/runtime/scheduler.mbt:2205-2209`，返回值 `Some(batch_emitted)` | `Some` 分支的开头，用 `handle_ctx`，通道名 `batch` |
| 迁移重算 | `src/migration/recompute_executor.mbt:2854` `apply_migration_computation_output_in_tx` 的 `Mutations` 分支 | 新增参数 `wsc_ctx`。四处调用（`keyset_batch.mbt` 两处，`recompute_executor.mbt` 两处）都传入调用处给 `compute_full` 的 `comp_ctx`；未传入时打印 `W43\|migration-unchecked`。通道名 `migration` |
| 伪造的交互事件 | 经 OV-003 交回（第 42 圈验收者探针 A2） | 经 OV-003 的核对点（`sched`） |
| `_InteractionEvent_.result_ids_json` | `src/runtime/controller.mbt:3626-3657`，用派发的 `events` 列表生成 | 不设单独核对点。这个列表里，handle 交回的事件都已在上面四个强制核对点核对过。另外，运行时钩子返回的事件经 `run_phase1_hooks_and_propagate_once`（`controller.mbt:3024-3030`，`events.push`）也进入这个列表，它们只经下一行的 `hook` 核对点，C1 不拒绝 |
| 运行时钩子 `after_propagation_before_finalize` 返回的事件（不在本项范围内，只观察） | `src/runtime/controller.mbt:1688`、`:3024` | 只打印不拒绝（`enforce=false`），通道名 `hook` |

## 3. 全树结果

- **命令。** `full-tree/run-full.sh <树> <前缀>` 跑 `moon test --target native` 与 `moon test --target js`。`full-tree/summarize.sh <日志>` 按通道汇总 `W43` 行。
- **汇总文件。** `full-tree/summary-c1-native.txt`、`full-tree/summary-c1-js.txt`、`full-tree/summary-base.txt`。
- **日志。** 完整日志在本角色的暂存目录，约 27 万行，未入库。入库的是 `full-tree/w43-c1-native-uniq.txt`：`W43` 行去掉 `first=` 之后的取值，按行去重计数。

### 3.1 测试总数

| 树 | native | js |
|---|---|---|
| 基线 `6fc6214` | 849 个，通过 849，失败 0，退出码 0 | 816 个，通过 816，失败 0，退出码 0 |
| C1（拒绝开启） | 849 个，通过 849，失败 0，退出码 0 | 816 个，通过 816，失败 0，退出码 0 |

C1 树上没有既有测试失败。

### 3.2 被核对的事件数与被判为不合格的事件数（C1，最后一次运行）

下表每格写 `native / js`。

| 通道 | 核对次数 | 被核对的事件 | 被拒的事件 | 非目标记录事件 | `unused` 合计 | `ord=noninc` |
|---|---|---|---|---|---|---|
| `sched`（OV-003、OV-010、OV-017 R、交互事件） | 27583 / 27580 | 37292 / 37288 | 0 / 0 | 2111 / 2111 | 0 / 0 | 0 / 0 |
| `batch` | 16 / 16 | 36 / 36 | 0 / 0 | 0 / 0 | 0 / 0 | 0 / 0 |
| `migration` | 408 / 408 | 772 / 772 | 0 / 0 | 132 / 132 | 0 / 0 | 0 / 0 |
| `ov017h`（OV-017 H） | 18 / 18 | 18 / 18 | 0 / 0 | 0 / 0 | 0 / 0 | 0 / 0 |
| 合计（以上四个强制通道） | 28025 / 28022 | 38118 / 38114 | 0 / 0 | 2243 / 2243 | 0 / 0 | 0 / 0 |
| `hook`（只观察） | 2592 / 2592 | 2596 / 2596 | 2 / 2 | 2596 / 2596 | 0 / 0 | 0 / 0 |

- `migration-unchecked` 行在两个目标上都是 0：迁移的四处调用都带了 context。
- `sched` 通道的事件数在三次运行之间相差几个：native 依次为 37296、37287、37292，js 为 37293、37286、37288。三次运行中被拒数都是 0。
  - 比较 native 第二、三次（`c1b`、`c1c`）的 `W43|sched` 行（去掉 `first=` 与 `ord=` 之后按行计数）：只有两个计算不同，`pg_conc_kp_view_binding`（`n=1` 67→63 次，`n=2` 2→7 次）与 `rsm_render_job_status`（`n=1` 57→56 次）。
  - 前者所在的测试是 PostgreSQL 并发测试。复跑时这一列可能同样相差几个。
- **被拒事件所在的测试。** 四个强制通道里没有被拒的事件。
- **`hook` 通道的 2 个不匹配事件**（不强制，两个目标都出现）。两个都是 `Create _InteractionEvent_/nmd-phase1-event`，由测试自己的钩子 `NmdPhase1Hook::after_propagation_before_finalize` 返回（`src/now_ms_default_insert_paths_test.mbt:928-957`）。所在测试：
  - `NowMs default on insert paths: commit-time phase 1 wave of a business transaction (sqlite)`，第 1033 行；
  - 同名的 `(pg)`，第 1038 行。
  - 单独跑这个文件，同样打印这两行（36 个测试，全部通过）。

### 3.3 内建计算报出的非目标记录事件（都被核对并接受）

native 上 `sched` 与 `migration` 两个通道里 `nt>0` 的行，按计算与非目标记录名计数，见 `full-tree/nontarget-by-computation-native.txt`。涉及的记录有：
- 过滤视图：如 `CfActiveStore`、`KActiveSummary`、`PaidOrder`、`HotCard`、`HighBonus`；
- 关系计算报出的实体与视图事件：如 `SwItem`、`SwActiveItem`、`Order`、`ActiveOrder`、`EvDeposit`、`SmNode`；
- 迁移重算中级联与跨实体视图的事件：如 `ZChild`、`Child1d`、`ChildE`、`GoldGrandView`、`GrandNode2`、`MidNode2`、`RelChild`、`ActiveRelChild`、`CombinedSide`。

这些行的 `rej` 都是 0。

### 3.4 账本与交回列表的关系（全树实测）

- **结果。** 四个强制通道的全部核对里，`rej`、`unused` 都是 0，`ord=noninc` 的次数也是 0。也就是说，每一次核对里，handle 交回的列表与这一 context 的账本作为多重集相等，顺序也相同。
- **适用范围。** 只在交回非空 `Mutations` 列表的那些调用上成立：列表为空时核对函数直接返回，`Skip`、`Value` 等其他输出不调用核对函数。所以，账本里有写入、handle 却没有交回 `Mutations` 的情形，本次没有测量。
- **未插桩的变体。** 以账本代替交回列表的变体，没有作为单独的候选插桩。

## 4. 伪造事件对照

- **命令。** `probes/run-probes.sh <树> <工作目录>`，在基线树与 C1 树上各跑一次。两棵树都由 `instrumentation/make-tree.sh` 从 `6fc6214` 导出，C1 树另打 `c1.diff`。每个探针在 SQLite 与隔离的 PostgreSQL（`127.0.0.1:55439`）上各跑一次。
- **输出。** `probes/probes-output-base.txt`、`probes/probes-output-c1.txt`。三个探针文件在两棵树上的退出码都是 0（文件内不做断言，每一步打印接受或抛错，以及受影响的行）。
- **本圈新增的探针**（源码 `probes/probes-c43b.mbt.txt`）：
  - P/T：内建形状的非目标事件，以及三种误报；
  - R：`result_ids_json`；
  - Q：异步计算的三条事件路径（OV-010、OV-017 经 Resolved、OV-017 H）上的真实写对照、F4b 形状的重新完成，以及一个伪造；
  - B：`compute_batch_incremental`；
  - M：迁移重算。

### 4.1 结果矩阵

下表每格是「基线 → C1」，两库相同。

| 探针步 | 内容 | 基线 | C1 | C1 树上框架表与目标行 |
|---|---|---|---|---|
| F1 | 对照，OV-003 `Skip` | 接受 | 接受 | 同基线 |
| F2 | 对照，OV-010 `SyncValue` | 接受 | 接受 | 同基线 |
| F3 | 伪造，OV-010 `SyncMutations` | 接受（发件箱 2→3，定时触发 1→2） | 抛 `ComputationFailed` | 发件箱 2，定时触发 1 |
| F4 | 伪造，OV-017 H | 接受（发件箱 3→4，定时触发 2→3） | 抛 `Runtime(ComputationFailed)` | 发件箱 2；任务停在 `Success`，未变为 `Applied` |
| F4b | 对照，worker 重新完成后用 `Value` 再应用 | 接受，重新应用 | 接受 | 见下文注 1 |
| F5 | 伪造，OV-003 | 接受（发件箱 +2，`attempt_fence` 1→501） | 抛 `ComputationFailed` | 发件箱 2，`attempt_fence` 1 |
| F6 | 伪造，OV-017 经 Resolved 路径 | 接受（`attempt_fence` →901） | 抛 `ComputationFailed` | `attempt_fence` 1 |
| F7 | 伪造，OV-010（Job） | 接受（`attempt_fence` →1201） | 抛 `ComputationFailed` | `attempt_fence` 1 |
| A2 forge | 伪造的 `Create Ord` 与伪造的 `_InteractionEvent_`，经 OV-003 | 接受（发件箱写入 `record_id=forged-forge`） | 抛 `ComputationFailed`，2 个事件被拒 | 发件箱 0 |
| A2 control | 只有伪造的 `Create Ord`，没有交互事件 | 接受（发件箱 0） | 抛 `ComputationFailed`，1 个事件被拒（`forged-control`） | 见下文注 2 |
| P1 `mk` | 真实写，报出 `Create POut`、`Create POutHot`（过滤视图） | 接受 | 接受 | 同基线 |
| P2 `child` | 真实写，报出 `Create PChild`、`Create POutWithChild`（跨实体视图） | 接受 | 接受 | 同基线 |
| P3 `rm` | 真实删，报出 `Delete POutTag`（连接关系）、`Update PChild`（内联外键置空）、`Delete POutWithChild`、`Delete PDep`（级联）、`Delete POutHot`、`Delete POut` | 接受 | 接受 | 同基线 |
| T1 tamper | 真实写后把事件里的 `hot` 改成 false | 接受（发件箱载荷 `hot=false`，库中行是 `hot=true`） | 抛 `ComputationFailed`（`keymatch=yes`） | 发件箱不增 |
| T2 dup | 同一事件交回两次 | 接受（同一 `record_id` 发件箱 2 行） | 抛 `ComputationFailed` | 发件箱不增 |
| T3 replay | 不写，按库中现有行构造 `Create` | 接受（发件箱为既有行再写 1 行） | 抛 `ComputationFailed` | 发件箱不增 |
| R control | 交互 `RPay`（`capture_result_ids=true`），计算返回 `Skip` | 接受，`result_ids_json=["rec_2"]` | 接受，`result_ids_json=["rec_2"]` | — |
| R forge | 计算经 OV-003 交回伪造的 `Create Ord/forged-r` | 接受，`result_ids_json=["rec_4","forged-r"]`，库中 `Ord` 0 行 | 抛 `ComputationFailed` | 交互事件仍为 1 行（第二次派发整体回滚） |
| Q value | 对照，OV-017 H 返回 `Value`（不经核对点） | 接受，`Applied` | 接受，`Applied` | 同基线 |
| Q real | 对照，OV-017 H 经 `rctx.comp_ctx` 的 `update_owned_property` 真实写并交回事件 | 接受，`Applied`，`score=written` | 接受，`Applied`，`score=written`（`W43\|ov017h\|...\|n=1\|rej=0`） | 同基线 |
| Q forge | OV-017 H 交回伪造的 `Create QH/forged-q` | 接受，`Applied` | 抛 `Runtime(ComputationFailed)` | 任务 `Success`，`QH` 3 行 |
| Q again | F4b 的形状：在已 `Applied` 的 `value` 任务上 worker 再完成一次，再 `handle_async_return`，返回 `Value` | 接受，重新应用，`score=again` | 接受，重新应用，`score=again` | 同基线 |
| Q syncreal | 对照，OV-010：`compute` 经其 context 的 `update_owned_property` 真实写，返回 `SyncMutations` | 接受，`score=sync-written` | 接受，`score=sync-written`（`W43\|sched\|q_score\|n=1\|rej=0`） | 同基线 |
| Q resolvedreal | 对照，OV-017 经 Resolved：`compute` 返回 `Resolved`，`async_return` 经 `rctx.comp_ctx` 真实写并交回事件 | 接受，`score=written` | 接受，`score=written`（`W43\|sched\|q_score\|n=1\|rej=0`） | 同基线 |
| B control | 一行 `BSrc`，批量方法收到 1 个事件，返回 `None` | 接受 | 接受 | 发件箱 0 |
| B batch | 两行一批，批量方法返回伪造的 `Create Ord/forged-b` | 接受（发件箱写入 `record_id=forged-b`，库中 `Ord` 0 行） | 抛 `ComputationFailed` | 发件箱 0 |
| M real | 迁移重算，`compute_full` 经 `update_owned_property` 真实写并交回事件 | 接受，`tag=rebuilt` ×2 | 接受，`tag=rebuilt` ×2 | 同基线 |
| M forge | 迁移重算，`compute_full` 交回伪造的 `Create Ord/forged-m` | 接受（`tag` 未写，迁移完成） | 抛 `MigrationError::Runtime(ComputationFailed)` | `tag` 未写 |

**两库比较。** 按「探针 [步] 接受/抛错类别」逐行计数，两棵树上每一行在 SQLite 与 PostgreSQL 各出现一次，只有第 42 圈验收者探针 A1 的 `setup` 一步例外：SQLite 接受、PostgreSQL 抛 `Driver`，两棵树相同（第 42 圈已记录，不属本表）。

**F1–F7 中的 F 与 A2 的步骤**，定义见第 42 圈 B 路的 `probes/probes.mbt.txt` 与 `acceptor/probes-acc.mbt.txt`。本圈原样复制，没有修改。

**注 1：F4b 在 C1 树上与基线不是同一条路径。** F4 被拒后事务回滚，任务停在 `Success`。随后 F4b 的 `complete_task_as_worker on the applied task` 改了 0 行，`handle_async_return` 返回 `Skipped(MissingTask)`。F4b 打印「接受」，但没有走到应用 `Value` 的那一步。探针 Q 因此另设与伪造步互不依赖的几步：`value`、`real`、`again`（F4b 的形状）、`syncreal`、`resolvedreal`。

另外，F1（`Skip`）、F2（`SyncValue`）、Q value（`Value`）三步交回的不是 `Mutations`，所以不经过 C1 的核对点，只说明这些输出不受影响。经过核对点、并且有真实写入的对照，按通道分别是：
- OV-003：P1–P3；
- OV-010：Q syncreal；
- OV-017 经 Resolved：Q resolvedreal；
- OV-017 H：Q real；
- 迁移：M real。

`compute_batch_incremental` 的对照 B control 中，批量方法返回 `None`，也不经过核对点。这条通道上有真实写入、被核对并接受的事件，只在全树里出现：`batch` 通道 16 次核对，36 个事件。

**注 2：A2 的对照在 C1 下被拒。** 第 42 圈 A2 的对照计算交回的是伪造的 `Create Ord/forged-control`，只是不带伪造的交互事件。它是为发件箱的交互名过滤设计的对照，本身也是一个没有写入支撑的事件。所以 C1 把它和 forge 步一样拒绝了（`W43|sched|acc_forge|n=1|rej=1|...|first=Create Ord/forged-control`）。它的形状与 F5 的伪造相同：经 OV-003 交回的 `Create Ord`，库里没有对应的写入。

### 4.2 内建非目标事件情形

| 情形 | 全树中的出现（native） | 探针 |
|---|---|---|
| 级联（依赖删除） | `migration` 通道 `ZChild`、`Child1d`、`ChildE`、`RelChild` 等，`rej=0` | P3 `Delete PDep`，接受 |
| 视图（过滤实体） | `sched` 通道 `CfActiveStore` 等，`rej=0` | P1 `Create POutHot`、P3 `Delete POutHot`，接受 |
| 连接关系 | `sched` 通道 `relation:*` 计算报出的实体与视图事件，`rej=0` | P3 `Delete POutTag`，接受 |
| 内联外键置空 | 未单独统计 | P3 `Update PChild`（`parent=Null`），接受 |
| 跨实体视图 | `migration` 通道 `GoldGrandView`、`ActiveRelChild` 等，`rej=0` | P2 `Create POutWithChild`、P3 `Delete POutWithChild`，接受 |
| 自动创建宿主 | 这类事件不经 `Mutations` 交回，而是经 context 的 `auto_created_host_events` 缓冲交给调度器（`src/runtime/protocol.mbt:803-821`，`src/runtime/scheduler.mbt:1920-1928`），C1 不核对。含 `auto_create_host=true` 的测试文件在全树中全部通过：`src/facade_test.mbt`、`src/now_ms_default_insert_paths_test.mbt`、`src/insert_time_rsm_initial_state_paths_test.mbt`、`src/computations/v21_ivm_auto_host_and_rsm_cas_test.mbt`、`src/migration/v21_manifest_non_default_wbtest.mbt` | 无 |

- P2 依赖计算经 owned 方法写内联外键列。M-04 第 (6) 步（D-13 (iv)）之后，这种写会被拒；到那时 P2 需改用别的写法。
- 内联外键置空在全树里没有单独统计，因为 `nt` 只按记录名计数，`Update` 与 `Create` 没有分开。

## 5. R-10 分支

**落在第一条分支：存在全树通过且能拒绝伪造事件的判据（C1）。** 下面两处与派发文字不一致，交验收者判定。

- **C1 是否满足第一个分支的两项条件。**
  - 全树：native 与 js 上，因 C1 失败的既有测试都是 0 个；四个强制通道被拒的事件都是 0 个。
  - 伪造事件对照：F3–F7、A2 forge，以及本圈新增的 T1–T3、R forge、Q forge、B batch、M forge，都被拒。
  - 对照：F1、F2、F4b（路径见注 1）、Q value、Q real、Q again、Q syncreal、Q resolvedreal、B control、M real 与内建非目标事件情形（P1–P3），都被接受。
- **两点与派发文字不一致，原样记下：**
  - A2 的对照被拒（注 2）；
  - F4b 在 C1 树上没有走到应用那一步（注 1）。
- **需要改写的内建计算：** 无。四个强制通道里没有被拒的内建事件。
- **不在本项范围之内：** `hook` 通道有 2 个不匹配事件，由测试自定义的钩子返回。钩子返回的事件不经 C1 拒绝，并且会进入 `result_ids_json`（第 2 节）。
