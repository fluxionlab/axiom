# 第 55 圈 B 路：一次写整个生效，或一行不留

起点 `a42cb0d7`。账本 N-193 (3)、N-216 (8)。人口行的内容只写在 `derive-changes.txt`。

## 1. 提交

| 提交 | 内容 |
|---|---|
| `c0e58921` | 红测试 |
| `f61c84dd` | 修复；测试补了四块，两个已有的测试文件各改一处 |
| `f70e0254` | 被撤回的计时器写里，钩子建的宿主也登记机密值 |
| `dbed6b68` | 借期已经结束的上下文先报「已关闭」，再判断准不准写（`f61c84dd` 把次序弄反了，由已有的测试查出） |
| `a15a2afc`、`0d039158`、`8ee1e25e` | 只有测试：给存活的变体 R12、R23、R24 补断言；计算一侧每一格换新的存储，`set_internal_state` 才在每条语句上都停过 |
| `b6663a91` 与其后一次 | 只有文档：台账、普查、变体、红绿、开销与本提案；其后一次按顾问的意见改正 |
| `f63be064` | 红测试：碰到冲突而被接住的写（主 agent 验收之前要求补的一处） |
| `909d8a90` | 修复：内核自己会重来的错误，接住了也不能提交 |
| 其后一次 | 只有文档 |

台账：`docs/escaped-defects/2026-12-23-half-of-a-failed-write-is-committed.md`。

## 2. 做法

两个上下文的全部数据库操作只经过一处：`src/runtime/context_tx.mbt` 的 `ContextTx`。一次写依次是：

1. 借期还在；轮到自己（同一个上下文的操作一次只进行一个）；
2. 开保存点；
3. 问准不准写，然后发各条语句，事件放进这次写自己的数组；
4. 释放保存点；
5. 事件、旧值快照接到上下文上。

第 3、4 步报错、被取消或超时：回滚到保存点，什么也不记，把原来的错误抛给应用。回滚不成：上下文记下来，之后的操作都被拒绝，回调结束时派发失败，不论应用接没接住；业务事务里也是。

**内核自己会重来的错误另有一条规则。** 一次操作以这样的错误失败，写照样撤回，但上下文记下这个错误：之后的操作与回调结束时的检查都抛出它，整个派发由内核照常重试，次数用尽时报的与没有接住时相同。认哪些错误，只问内核现有的两个判断：`is_retryable_runtime_error` 与 `is_require_serializable_retry`。理由：冲突说明这次派发读到的已经过时，在同一个事务里做别的都不对，而且做不做取决于当时有没有别人在写。

这条规则放在读与写共用的 `ContextTx::in_turn`，所以读也算。只放在写上会漏一处：钩子在一次写里面读，碰到冲突而接住，PostgreSQL 随后只以 25P02 拒绝外面那次写，撤回之后冲突就看不见了。单独的读在 PostgreSQL 上结果不变（N-200 本来就使它重试），SQLite 上从此相同。

为什么这样选：

- **每次写一个保存点，而不是「写失败就让派发作废」。** 后者更省，但违背要成立的性质：没有写下任何行的失败也会使派发作废。在 PostgreSQL 上，语句失败之后只有回滚到保存点才能继续，所以要让「接住唯一约束、改做别的事」成立，只有这一条路。
- **不按「发几条语句」区别对待。** 只发一条语句的写，被取消时同样不知道它生效没有。
- **操作轮流进行。** 保存点属于整个连接，别的任务在它开着时写的会一起被带走。等待而不是拒绝：同时发起几个写本来就能用，结果不变。
- **后来加的写方法漏不掉。** 上下文里没有裸的连接，`tx` 字段的类型是 `ContextTx`；要写只能经 `write`。直接取 `tx.conn` 的只有 `tx_id()` 与调度器自己的读写。

撤回时一并撤回的：事件、`emitted` 出参、自动建的宿主、原子写留给下一次更新的旧值。机密值不撤回，反过来还登记被撤回的事件里的：错误的文字可能带着它们（M-06 锁定的规则是只增不减）。

## 3. 普查

**写方法。** 每个方法发几条语句、在每一条上停下留下什么，修复前后逐格见 `probes/survey.txt`（探针 `probes/survey.sh`）。共 37 种情形（动作 13，计算 24；接口文件里 9 个与 19 个写方法都在内），两种数据库各一遍，native 与 js 结果相同：

- 一次写发几条语句（保存点的不算）。动作：`create_fact` 1 条，关系的建与删 1 到 2 条，原子写 2 条，`update_fact`、`update_relation` 3 条，`delete_fact` 4 条，`create_facts_batch` 1000 行在 PostgreSQL 上 2 条、SQLite 上 6 条。计算：多数 1 到 5 条；SQLite 上要自动编号的四种建行（`create_owned_entity`、在自己表里的 `create_owned_relation`、`ensure_group_host_by_key`、`upsert_owned_entity_by_key`）是 9 到 12 条。计算一侧每一格用新的存储，什么都没有读过，所以多出的 7、8 条是找已用过的最大编号的 `SELECT`，同一个存储第二次写就没有了；动作一侧的存储已经用过，不含它们。条数还随行数、列与 schema 变。
- 存储记在内存里的只有下一个编号与「没有旧格式的状态」，都由读得出；编号只增不减。所以写撤回之后它们仍然对，只会空出几个编号（读码）。
- 修复前，37 种情形里每一种都有会留下行的停法。只有 `lock_internal_state`（那一条状态还没有时）在 SQLite 上不留。规律是：第一条改数据的语句一旦执行，之后不论在哪里停下，行就留下，事件没有记；动作一侧除原子写外，依赖它们的派生值因此算错。
- 只发一条语句的写也一样：语句执行了，回应没有回来。
- 修复后，每一格都不留。
- 数据库自己拒绝一条语句（如唯一约束），PostgreSQL 上不留一半，但整个事务不能再用，接住之后做的别的事也提交不了；SQLite 上可以提交。修复后两种数据库都可以提交，由测试块 `what it does instead of a refused write is committed` 守着；冲突除外，见第 2 节。

**不算写的公开异步方法。** 两个上下文里经 `read` 走的 19 个：动作的 `find_records`、`find_one`、`lock_records`、`find_relations`、`get_global_value`、`count`、`aggregate`、`find_page`、`hydrate_lookups`；计算的 `get_global_value`、`find_records`、`find_one`、`find_relations`、`find_relation_by_id`、`find_first_relation_by_fields_for_update`、`get_internal_state`、`count`、`aggregate`、`find_page`。它们不写行只是**读码**得出的，没有用探针试：由它们到得了的存储函数里，`execute` 只有一处，是 PostgreSQL 向量扫描的会话设置（`find_in_tx`、`find_page_in_tx`）。

**框架里接住写的错误再继续的地方。** 只读过码，没有逐个试：

| 位置 | 接住之后 | 要不要修 |
|---|---|---|
| `src/computations/keyed_projection.mbt:68`–`:110` | 抢着建同一行失败，改为读已有的，在同一个事务里 | 经上下文写，已随本次修好 |
| `src/computations/scoped_sequence.mbt:2178` | 换成可重试的冲突再抛 | 不要 |
| `src/computations/scoped_sequence.mbt:2362`、`src/runtime/transaction_retry.mbt:227`、`src/runtime/retention.mbt:50` | 事务已经回滚，换一个事务重来 | 不要 |
| `src/storage/er_storage.mbt:1269` | 归类之后再抛 | 不要 |
| `src/async_computations/external_process.mbt:1970` | 清掉进程内的标记，再抛 | 不要 |
| `src/async_computations/engine.mbt:1752`（清理） | 每个定义一个事务，失败的回滚后记进报告 | 不要 |
| `src/async_computations/managed_worker.mbt:449`、`:485`，`scheduled_trigger.mbt:4811` | 执行的事务回滚之后，在另一个事务里记下失败 | 不要 |
| `src/async_computations/outbox.mbt:3289` | 接住的是读 | 见第 7 节第 2 条 |
| `src/migration/migrate.mbt:561`、`:1028` | 回滚之后记下失败，再抛；只做模拟的一路总是回滚 | 不要 |
| 主体擦除（`src/runtime/compliance.mbt`） | 没有 | 不要 |

调度器在上下文之外发的写（计算的输出、幂等记录、事件行）出错时向外抛，中间没有应用的代码，事务随之回滚。钩子直接收到的事务连接 `tx` 由应用自己发语句，属 OOS-03。

## 4. 改到的声明（`a42cb0d7` 到 `909d8a90`）

由 `tests/changed_declarations.py` 列出，逐个见 `changed-declarations.txt`，后两列是它自己的人口行与点了它的名的已裁定依据。合计 79 个：公开的 53 个，签名都没有变（两个上下文的结构体改的是私有字段）；私有的 26 个，其中新增 14、删去 2、只改注释 1。两个目标的 `.mbti` 与起点相同。

| 文件 | 怎样 | 声明 |
|---|---|---|
| `src/runtime/context_tx.mbt` | 新增，私有 | `ContextTx`、`ContextTx::new`、`ContextTx::inside`、`ContextTx::require_committable`、`ContextTx::in_turn`、`ContextTx::read`、`ContextTx::write`、`ContextTx::take_back`、`to_the_end` |
| `src/runtime/controller.mbt` | 改了实现，公开 | `ActionWriteContext`、`ActionWriteContext::create_fact`、`ActionWriteContext::create_facts_batch`、`ActionWriteContext::update_fact`、`ActionWriteContext::delete_fact`、`ActionWriteContext::create_relation`、`ActionWriteContext::update_relation`、`ActionWriteContext::delete_relation`、`ActionWriteContext::find_records`、`ActionWriteContext::find_one`、`ActionWriteContext::lock_records`、`ActionWriteContext::find_relations`、`ActionWriteContext::get_global_value`、`ActionWriteContext::count`、`ActionWriteContext::aggregate`、`ActionWriteContext::find_page`、`ActionWriteContext::hydrate_lookups`、`ActionWriteContext::atomic_increment`、`ActionWriteContext::atomic_compare_and_set` |
| `src/runtime/controller.mbt` | 新增，私有 | `ActionWriteContext::read`、`ActionWriteContext::write` |
| `src/runtime/controller.mbt` | 改了实现，私有 | `Controller::execute_dispatch_attempt_in_tx_inner` |
| `src/runtime/loan.mbt` | 新增，私有 | `Loan::require_open` |
| `src/runtime/loan.mbt` | 改了实现，私有 | `Loan::enter`、`Loan::lasts_for` |
| `src/runtime/protocol.mbt` | 改了实现，公开 | `ComputationContext`、`ComputationContext::new`、`ComputationContext::lend`、`ComputationContext::schedule_timer`、`ComputationContext::tx_id`、`ComputationContext::get_global_value`、`ComputationContext::find_records`、`ComputationContext::find_one`、`ComputationContext::find_relations`、`ComputationContext::find_relation_by_id`、`ComputationContext::find_first_relation_by_fields_for_update`、`ComputationContext::get_internal_state`、`ComputationContext::lock_internal_state`、`ComputationContext::set_internal_state`、`ComputationContext::atomic_compare_and_set_internal_state`、`ComputationContext::atomic_increment_internal_state`、`ComputationContext::set_owned_global_value`、`ComputationContext::create_owned_entity`、`ComputationContext::update_owned_entity`、`ComputationContext::upsert_owned_entity_by_key`、`ComputationContext::delete_owned_entity`、`ComputationContext::create_owned_relation`、`ComputationContext::update_owned_relation_by_id`、`ComputationContext::delete_owned_relation`、`ComputationContext::ensure_group_host_by_key`、`ComputationContext::update_owned_property`、`ComputationContext::atomic_delta_owned`、`ComputationContext::compare_and_set_owned`、`ComputationContext::compare_and_set_relation_owned`、`ComputationContext::advance_external_process_fence`、`ComputationContext::count`、`ComputationContext::aggregate`、`ComputationContext::find_page` |
| `src/runtime/protocol.mbt` | 改了实现，私有 | `ComputationContext::with_full_old_record_entities`、`ComputationContext::for_runtime_hook` |
| `src/runtime/protocol.mbt` | 新增，私有 | `ComputationContext::read`、`ComputationContext::write` |
| `src/runtime/protocol.mbt` | 只改注释，私有 | `ComputationContext::report_write` |
| `src/runtime/protocol.mbt` | 删去，私有 | `ComputationContext::enter`、`ComputationContext::leave` |
| `src/runtime/scheduler.mbt` | 改了实现，私有 | `read_target_current_value`、`hard_delete_host_in_tx`、`apply_record_patch_in_tx`、`apply_computation_output` |
| `src/runtime/scheduler.mbt` | 改了实现，公开 | `Scheduler::propagate_with_async_hooks` |

自己的行已经裁定的：TR-114、TR-116、TR-117、TR-118、TR-119、TR-120、TR-121、TR-145、TR-146、TR-148、TR-149、TR-150、TR-151、TR-152、TR-153、TR-154、TR-155、TR-156、TR-157、TR-163。自己的行还没有裁定的：HX-052、HX-154、HX-155、HX-172、HX-185、HX-186、HX-187、HX-188、HX-189、HX-190、HX-205、TR-113、TR-115、TR-147、TR-158、TR-159、TR-160、TR-161、TR-162、TR-167。只是依据里点了名的已裁定行：OV-001、OV-002、OV-003、OV-004、SC-007、SC-008、SC-009、SC-011、SC-012、SC-016、SC-017、TR-054。（依据里只写 `report_write` 而不带类型名的，脚本认不出，TR-150 至 TR-157 都是。）

开放 trait 没有动。

## 5. 变体

`tests/variants.sh`，在 `8ee1e25e` 上（产品代码与 `dbed6b68` 相同），native 与 js；输出 `tests/variants.txt`。共 53 个，合计由 `tests/variants-sum.py` 得出：

- 去掉一条规则，25 个（R01–R25，每一个去掉什么写在 `tests/variant.py` 里）。24 个在两个目标上都有测试变红。
- 一个写方法不经这一处，28 个（M-*，由源码列出）。每一个在两个目标上都变红。
- **R22 只在 native 上变红。** 它去掉的是「任务已被取消就不发第一条语句」。这条规则为的是 PostgreSQL 的 native 驱动：语句发到一半被取消，连接就不能再用。js 上语句会跑完，再被撤回，看不出差别。
- R25（不问借期）使已有的 `src/computation_context_kept_test.mbt` 在 native 上不结束，在 js 上一块也没跑成；算作变红的是 `src/action_context_kept_test.mbt` 与白盒文件。
- 第一次跑时 R12、R23、R24 没有测试变红，补了断言；上面是补过之后整套重跑的结果。

**在 `909d8a90` 上**另跑了 R26（冲突不记下），以及规则的文字被这次改到的 R03、R05、R06、R08，native 与 js，在 `tests/variants.txt` 末尾：五个都在两个目标上变红，R26 变红的正是冲突那四块。其余的没有重跑，只核对过 54 个变体在 `909d8a90` 上都还套得上。

## 6. 开销

`probes/overhead.sh`，`--release`，`a42cb0d7` 与 `dbed6b68` 各两遍、交替；输出 `probes/overhead.txt`。

- 每次写多两条语句：开、放各一。失败时是三条：开、回滚、放。
- 批量写只算一次写，多出的可以忽略。SQLite 上最多多一成。
- PostgreSQL 上每条多一次往返：一行一行地写，一次派发多 16% 到 33%。要快就用批量方法。

| 数据库 | 一次派发 | 语句，前 → 后 | native，毫秒 | js，毫秒 |
|---|---|---|---|---|
| SQLite | 不写 | 3 → 3 | 0.02 → 0.02（+0%） | 0.0375 → 0.04（+7%） |
| SQLite | 建 1 行，2 个聚合 | 10 → 12 | 0.05 → 0.055（+10%） | 0.095 → 0.1（+5%） |
| SQLite | 建 1 行，1 个自定义计算再建 1 行，1 个聚合 | 8 → 12 | 0.045 → 0.045（+0%） | 0.0775 → 0.08（+3%） |
| SQLite | 逐行建 20 行，2 个聚合 | 143 → 183 | 0.57 → 0.61（+7%） | 0.96 → 1.02（+6%） |
| SQLite | 逐行建 200 行，2 个聚合 | 1403 → 1803 | 5.4 → 5.85（+8%） | 9 → 9.65（+7%） |
| SQLite | 一次批量建 2000 行，2 个聚合 | 12015 → 12017 | 50.1 → 50.1（+0%） | 85.2 → 85.4（+0%） |
| PostgreSQL | 不写 | 4 → 4 | 0.527 → 0.53（+0%） | 0.71 → 0.588（-17%） |
| PostgreSQL | 建 1 行，2 个聚合 | 11 → 13 | 1.18 → 1.36（+16%） | 1.57 → 1.46（-7%） |
| PostgreSQL | 建 1 行，1 个自定义计算再建 1 行，1 个聚合 | 10 → 14 | 1.05 → 1.4（+33%） | 1.18 → 1.48（+25%） |
| PostgreSQL | 逐行建 20 行，2 个聚合 | 144 → 184 | 13.3 → 16.6（+25%） | 14.4 → 17.6（+22%） |
| PostgreSQL | 逐行建 200 行，2 个聚合 | 1404 → 1804 | 128 → 161（+26%） | 138 → 168（+22%） |
| PostgreSQL | 一次批量建 2000 行，2 个聚合 | 12007 → 12009 | 1190 → 1230（+3%） | 1280 → 1290（+1%） |

每格是两遍中位数的平均。js 在 PostgreSQL 上「不写」与「建 1 行」两行，改后反而快约 0.12 毫秒，两遍都这样；连一次写都没有的派发也快，所以不是保存点带来的，原因没有查。这两行不能用来说 js 的开销，看下面几行。同样大小的差别若也在别的行里，js 只写一两次的几行会把开销说小了。PostgreSQL 在本机容器里，往返约 0.08 毫秒；隔着网络，多出的是每次写两个往返。

没有量的：别的连接同时很忙时，一个事务里超过 64 个子事务对它们取快照的影响。逐行写超过 64 次的派发会到这个数；表里 200 行一格只有一个连接。

## 7. 请主 agent 登记或定

1. **升级说明**（行为变化）：
   - 动作或计算接住一次失败的写之后继续：这次写一行不留，也不传播。以前会留下一部分，派生值算错；已经这样提交过的库不会自动改正，要重算派生值。
   - PostgreSQL 上接住一次失败的写之后，派发可以提交。以前提交时报错。
   - 上一条不包括内核自己会重来的错误：并发冲突（40001、40P01、55P03、`SQLITE_BUSY`、`RetryableWriteConflict`）与 `RequireSerializableRetry`。接住了派发也不能提交，由内核照常重试；接住之后再用同一个上下文，每次都得到原来的错误。PostgreSQL 上本来就会重试；SQLite 上以前接住了可以提交，现在也重试。
   - 业务事务里的派发按它现有的规则：40001、40P01、`RetryableWriteConflict` 回到这次派发的保存点重试，其余的直接失败。
   - 失败的写不往 `emitted` 里放东西。
   - 撤不回去时，派发以 `RuntimeError::Driver(TransactionCapability("a write that failed could not be taken back; the transaction cannot commit"))` 失败，接住了也一样。
   - 同一个上下文上同时发起的操作排队进行。`on_schedule_timer` 钩子要用它收到的那个上下文写；在里面等另一个留下来的外层上下文，会一直等下去。
   - 不准写的请求也会开一次保存点再回滚，多三条语句。
   - 自己实现 `DatabaseDriver` 的应用：`savepoint`、`release_savepoint`、`rollback_to_savepoint` 现在每次写都用到，保存点的名字以 `axiom_write` 开头，前一个释放之后会再用。
2. **不在本次范围，照实列出：**
   - 失败的**读**在 PostgreSQL 上仍使事务不能再用，接住了提交照样报错（N-200 的行为）。没有留下写，所以不违背本条性质；`outbox.mbt:3289` 接住读的错误即属这种。
   - 钩子自己拿 `tx` 发的语句（OOS-03）。
   - `atomic_increment`、`atomic_compare_and_set` 没有自己的事件，要等同一行下一次 `update_fact` 才带上；依赖被改那一列的聚合，在原子写**成功**时就不动。这是原来的设计，本次没有改。请看要不要另记一条。
   - 大对象在写之前已经传到外部存储；写撤回之后它留在那里，与派发回滚时一样，由回收去清。
3. 本条台账与同机制的 8 条，合并时在 PR 描述里点出（缺陷协议第 5 节）。

## 8. 检查

在 `909d8a90` 上，此后只改文档；红与绿两行各写明在哪一次提交上：

| 检查 | 结果 | 输出 |
|---|---|---|
| `moon info && moon fmt` | 没有改动；两个目标的 `.mbti` 与起点相同 | |
| `bash scripts/ci.sh` | 退出码 0：wasm-gc 103，native 1356，js 1323 | `tests/ci.txt` |
| 红与绿，一次写整个生效 | 修复前红、修复后绿，native 与 js，测试是 `8ee1e25e` 的 | `tests/proofs.txt` |
| 红与绿，冲突 | 四块在 `f63be064` 的产品代码上全红，在 `909d8a90` 上全绿；SQLite 与 PostgreSQL 分开看，native 与 js | `tests/conflict-red.txt` |
| 新测试文件登记 | 103 个，各恰好一行 | `tests/registered.txt` |
| 人口文件重新生成 | 相同，违例 0；没有动这两个文件 | |
| `positions.py` | 115 行，错误 0 | |

`909d8a90` 上 `ci.sh` 也跑了两遍，**第一遍没有过**：native 上 `src/computation_context_kept_test.mbt` 的「closed when the callback failed or was cancelled」一块报 `BusinessTransactionBoundary`，js 没有跑到。那一块在派发开始 100 毫秒之后取消它，属于靠固定毫秒数的一类；取消若碰上 PostgreSQL 还没有回应的语句，native 上连接作废，业务事务拒绝提交。这是读码得出的，没有量。单独重跑那个文件，native 与 js 各两遍，都是 7 块全过。

此前在 `8ee1e25e` 上 `ci.sh` 跑了两遍，**第一遍退出码 2**：js 上迁移的随机测试一块报 `ConnectionFailed`。第二遍全过，同时采样到本机的状态表到了 10001 条。第一遍没有采样，所以状态表占满只是最可能的原因，没有证实。
