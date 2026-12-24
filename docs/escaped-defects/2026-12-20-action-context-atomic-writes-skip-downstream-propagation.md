# Atomic writes inside an interaction handler change a fact column or a global key without driving the computations that read it

```escaped-defect
issue: #23
tier: full
mechanism: incremental-derivation
module: runtime, storage
lanes: facade-e2e, contract, pg, concurrency
status: closed
fix-commit: 53b703d510de3e4bfe8aec66dc7f43037e7ca046
```

本条是写面关闭任务（`docs/write-surface-closure/`，下称「该任务」）的一条执行结论，对应候选 H-2「原子写不发变更事件」中持有者为 `ActionWriteContext` 的 8 格：{`ActionWriteContext`} × {`atomic_increment`、`atomic_compare_and_set`} × {`AtomicTarget::RecordField` 指向一个没有声明拥有者、被下游计算读取的事实列；`AtomicTarget::GlobalKey` 指向一个没有声明拥有者、被下游计算读取的全局键} × {SQLite、PostgreSQL}。8 格都在基线上复现。

**已修复（2026-12-24）**，见文末「修复」。下面「处置」与「逐格结论」是修复之前写的，保留当时的原文。

持有者为 `Controller` 与 `BusinessTransactionScope` 的格子见 `2026-12-20-atomic-writes-outside-interactions-skip-downstream-propagation.md`：那些写面由该任务删除，本条的写面不删除，所以分开登记。

**处置：本条保持 `open`，该任务不修。**

- `ActionWriteContext` 是交互之内的写面。按该任务价值判断 P-14 第 (i) 条，它的写方法形态不在该任务改动。
- 按价值判断 P-9，该任务对这类格子只复现或证伪，修复归写入模型内核改造第 2 项。
- 登记去向按价值判断 P-13：该任务设计的范围外事项（评审账本 `out-of-scope`，由该任务最后一个里程碑汇总进 PR 描述），不开 issue。本条登记在该任务评审账本的 OOS-10（`docs/write-surface-closure/write-surface-closure-review.md`）；OOS-08 登记的是 `ActionWriteContext` 原子写绕过守卫（H-1）一侧。
- 修复时按缺陷协议交 `red [test-failure]` 转 `green` 的证明。
  - 记录字段的探针不引用该任务删除清单（D-06）中的任何符号，删除之后仍能编译，可以作为那时的红测试。放入 `src/` 之前，要去掉文件头注释里的任务名与候选编号（项目画像第 5 节第 5 条）。
  - 全局键的探针不能原样作红测试：同一文件含 `Controller` 与 `BusinessTransactionScope` 的格子（引用 D-06 符号），正对照又用到该任务之后加闸的 `Controller.storage`、`propagate_mutations_in_tx`。修复时只取 `ActionWriteContext` 的格子；若那时已有对无主键发事件的公开写路径，正对照改走它，否则以声明重算为预期另写。

## 逐格结论

### 记录字段的 4 格

下游计算是全局值 `nc_hits_total`，声明为 `NcItem.hits` 的 `Summation`。`hits` 没有任何声明写者。交互都是 `Public`。

| 格 | 结论 | 目标断言处的实际值 | 证据 |
|---|---|---|---|
| `ActionWriteContext` × `atomic_increment` × SQLite | 复现 | 处理器内被接受，返回 `Int(8)`；派发无错误，派发结果里 `NcItem` 事件 0 条；`hits` `3 → 8`；提交后 `nc_hits_total` 仍为 `Float(3)`，按存储行重算为 8 | `evidence/cycle-3/h2-native-action_context_atomic_write_downstream_probe_test.txt`、`h2-js-…` |
| `ActionWriteContext` × `atomic_increment` × PostgreSQL | 复现 | 同上 | 同上 |
| `ActionWriteContext` × `atomic_compare_and_set` × SQLite | 复现 | 被接受，返回 `true`；派发无错误，`NcItem` 事件 0 条；`hits` `3 → 7`；`nc_hits_total` 仍为 `Float(3)`，重算为 7 | 同上 |
| `ActionWriteContext` × `atomic_compare_and_set` × PostgreSQL | 复现 | 同上 | 同上 |

4 个失败都落在目标断言 `assert_eq(violations, [])` 上：SQLite 的格子在探针第 319 行，PostgreSQL 的格子在第 327 行。native 与 js 结果相同，两种方言结论相同。

每格的对照都在目标断言之前断言并通过：

- 正对照：同一 schema 上，交互 `SetHits` 的处理器以 `update_fact` 把同一行的 `hits` 设为 3，在它自己的派发里提交；派发结果里 `NcItem` 事件 1 条，`nc_hits_total` 从 `Float(0)` 变为 `Float(3)`，等于按存储行重算的和。目标断言与正对照用同一个谓词。
- 派发无错误；原子写被接受（自增返回新值，比较设置返回 `true`）；存储值确实改变。
- 原子写是该派发事务内对这一行的唯一写入，结论在提交之后读取。

判别对照与另一条共用：临时补丁让本条的 4 格全部通过、`nc_hits_total` 变为 8 或 7，同时未打补丁的格子仍失败（`evidence/cycle-3/h2-discrimination-temporary-patch.txt`）。补丁已撤销，未提交。

- 探针源码：`docs/write-surface-closure/evidence/cycle-3/action_context_atomic_write_downstream_probe_test.mbt.txt`。播种、正对照与被测写入都走交互派发，没有用交互之外的直写入口。
- 复跑：在产品代码与 `e225a67` 相同的检出上，从仓库根目录运行（`evidence/cycle-3/00-baseline-equivalence.txt`）。

  ```bash
  export PATH="$HOME/.moon/bin:/Users/camus/.nvm/versions/node/v26.11.1/bin:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:$PATH"
  bash scripts/ensure-deps.sh
  cp docs/write-surface-closure/evidence/cycle-3/action_context_atomic_write_downstream_probe_test.mbt.txt src/action_context_atomic_write_downstream_probe_test.mbt
  NODE_PATH="$PWD/node_modules" moon test --target native ./src/action_context_atomic_write_downstream_probe_test.mbt   # 也可用 --target js
  rm src/action_context_atomic_write_downstream_probe_test.mbt
  ```

  预期结果：`Total tests: 4, passed: 0, failed: 4`，失败落在第 319 行（SQLite）与第 327 行（PostgreSQL）的目标断言上。

### 全局键的 4 格

schema、预期的定义与正对照同 `2026-12-20-atomic-writes-outside-interactions-skip-downstream-propagation.md` 的「全局键的 8 格」：无主全局键 `gk_base`，下游 `gk_mirror` 是以 `DictionaryDep(gk_base)` 为唯一依赖、值为该键的 `RealDictionary` 计算；预期是提交后 `gk_mirror == gk_base`（验收记录「下一步要达成的结果」第 3 条，运行期复评 c2 改写）。被测写入在公开交互 `AtomicWrite` 的处理器里，处理器只做这一次原子写。

| 格 | 结论 | 目标断言处的实际值 | 证据 |
|---|---|---|---|
| `ActionWriteContext` × `atomic_increment` × SQLite | 复现 | 处理器内被接受，返回 `Int(8)`；派发无错误，派发结果里 `_RealDictionary_` 事件 0 条；`gk_base` `3 → 8`；提交后 `gk_mirror` 仍为 `Int(3)`，按存储值重算为 8 | `evidence/cycle-3/h2-native-atomic_write_unowned_global_key_downstream_probe_test.txt`、`h2-js-…` |
| `ActionWriteContext` × `atomic_increment` × PostgreSQL | 复现 | 同上 | 同上 |
| `ActionWriteContext` × `atomic_compare_and_set` × SQLite | 复现 | 被接受，返回 `true`；派发无错误，`_RealDictionary_` 事件 0 条；`gk_base` `3 → 7`；`gk_mirror` 仍为 `Int(3)`，重算为 7 | 同上 |
| `ActionWriteContext` × `atomic_compare_and_set` × PostgreSQL | 复现 | 同上 | 同上 |

4 个失败都落在目标断言 `assert_eq(violations, [])` 上：SQLite 的格子在探针第 360 行，PostgreSQL 的格子在第 368 行。native 与 js 的判定行逐行相同，两种方言结论相同。

每格的对照都在目标断言之前断言并通过：

- 正对照：同一个键、同一个下游、同一谓词。被测派发之前，在它自己的已提交框架事务里把 `gk_base` 设为 3，并以内核自己的 `_RealDictionary_` 变更事件形态经 `Controller::propagate_mutations_in_tx` 进入传播；`gk_mirror` 从 `Int(0)` 变为 `Int(3)`。SQLite 与 PostgreSQL 上各通过一次。
- 派发无错误；原子写被接受（自增返回 `Int(8)`，比较设置从 3 到 7 返回 `true`）；存储值确实改变。
- 原子写是该派发事务内对这个键的唯一写入，结论在提交之后读取。

判别对照：探针在原子写提交之后自己补发同一形态的事件，本条的 4 格全部通过、`gk_mirror` 变为 8 或 7（`evidence/cycle-3/h2-global-key-discrimination.txt`，native 与 js 都是 12/12 通过）。

- 探针源码：`docs/write-surface-closure/evidence/cycle-3/atomic_write_unowned_global_key_downstream_probe_test.mbt.txt`（与另一条共用一个文件，本条是其中持有者为 `ActionWriteContext` 的 4 个测试）。正对照用到该任务之后加闸的符号，所以只放 `evidence/`。
- 复跑命令与预期结果同另一条「全局键的 8 格」：`Total tests: 12, passed: 0, failed: 12`，本条的 4 个测试名以 `ActionWriteContext` 开头，失败落在第 360 行（SQLite）与第 368 行（PostgreSQL）。

## Escaped defect

- 症状：交互处理器里，`ActionWriteContext` 对一个事实列或一个无主全局键做原子写，派发正常提交、存储值改变，但读取它的计算没有更新，派发结果里也没有对应的变更事件。
- 证据：见上表与 `evidence/cycle-3/`。
- 同族检索：与 `2026-12-20-atomic-writes-outside-interactions-skip-downstream-propagation.md` 同因，是同一缺陷在另一个持有者上的格子，因处置不同而分开登记。按 `mechanism: incremental-derivation` 另命中 `2026-12-20-audit-callback-writes-skip-propagation.md`（H-4）：规则相同（已提交的基础事实写入没有进入事件传播），代码路径不同（H-4 丢弃已收集的事件，本条从不构造事件）。
- 层：runtime。
- 根因（机制，而不是看得见的失败）：`ActionWriteContext::atomic_increment` / `atomic_compare_and_set`（`src/runtime/controller.mbt`）调用 `ERStorage::*_in_tx`，并记下写前快照（`src/runtime/atomic_baseline.mbt`）。快照只被 `merge_tx_baseline_snapshots_into_events` 用来改写此后同一行上已有的 `Update` 事件，自己不生成事件；同一上下文的 `update_fact` 把事件推入 `self.events`，原子写不推入任何事件。处理器里原子写之后没有对该行的 `Update` 时，这次变更不进入传播，依赖该列的计算不会被唤醒，派发结果也不报告它。目标为 `AtomicTarget::GlobalKey` 时快照函数直接跳过（`GlobalKey(_) => None` / `()`），而 `_RealDictionary_` 变更事件只在全局计算写出自己的输出时构造；`DictionaryDep` 按键名匹配事件、不看拥有者，所以缺的只是这条事件。`mechanism` 取 `incremental-derivation`：增量计算漏触发，与全量重算结果不一致。
- 最近的现有测试（路径；没有则写「无」和应负责的 lane）：
  - `src/async_computations/v21_bt_hooks_and_atomic_baseline_test.mbt` 的 `run_atomic_baseline_suite`：处理器里的每次原子写之后，同一事务里都有对同一行的 `update_fact`，断言的是那条 `Update` 事件。
  - `src/pg_full_stack_transactions_e2e_test.mbt`：处理器里原子递增 `Account.balance`，之后不更新该行；schema 里的计算只有两个 `LedgerOrder` 的 `Count`，没有计算读 `balance`（读它的是准入条件处理器 `has_sufficient_balance`）。
  - 全局键一侧：没有既有测试在处理器里原子写一个有 `DictionaryDep` 读者的全局键；唯一以无主键为 `DictionaryDep` 源的 `taxRate`（`src/migration/v2_modular_migration_contract_wbtest.mbt`）从不被写（`evidence/cycle-3/h2-global-key-event-paths.txt` 第 6 节）。
  - 应负责的 lane：facade-e2e、pg。
- 逃逸证明（escape-proof 命令与结果）：最近的现有测试在基线上通过（`1ad923a` 的完整 `bash scripts/ci.sh` 退出码 0，产品代码与 `e225a67` 相同，`docs/write-surface-closure/evidence/d0/baseline/ci-summary.txt`）。结论是「green：测试跑了，但看不见」。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：测试机制正常。缺的维度是「原子写之后同一事务内没有对该行的 `Update`」与「被原子写的列或全局键有下游读者」同时成立。
- 要补的覆盖（层、推导方法、目标文件）：修复时，把本条探针作为回归测试放入根包（facade-e2e、pg），覆盖两种操作 × 两种目标 × 两种方言（全局键探针的处理见上文「处置」）。修复归写入模型内核改造第 2 项。
- 类别普查与 red-first 证明（修复后）：见「修复」。

## 全局键格子的裁定经过

本步第一次交付时这 4 格停在「期望未定义」，工作者提问；运行期复评 c2（评审账本，2026-12-21）裁定「继续」，改写了正对照的口径。经过与依据同另一条的同名一节。

## 修复

**规则。** 每次改了值的原子写，各有自己的变更事件，与 `update_fact` 对同一变更产生的事件相同，由同一套代码产生：

| 写法 | 由谁写入并产生事件 | 改动前的值 |
|---|---|---|
| 增量 × 记录字段 | `ERStorage::atomic_delta_in_tx`（计算的增量写入本来就用它；加法由数据库做） | 先 `FOR UPDATE` 锁住行再读 |
| 比较设置 × 记录字段 | 锁住行、由数据库比较，成立才走 `ERStorage::update_in_tx` | 同上 |
| 增量、比较设置 × 全局键 | `global_change_event`，与计算写全局值（`change_global_value_in_tx`）共用 | 锁住键的行再读；键不存在时先建行，由建成的那一方产生 `Create` |

- 比较设置返回 `false` 时没有写，也没有事件；值没有变的全局键写入没有事件，与计算写全局值相同；值没有变的记录字段写入与 `update_fact` 同样处理。
- 事件的 `old_record` 带多少列，按编译计划决定：没有声明需要旧值时不读，`old_record` 为空。这一点与 `update_fact` 相同。唯一的差别：计划只要部分旧列时，`update_fact` 与比较设置只带那几列，增量带整行；带的值都准确。
- 走同一条路之后，视图的进出、外键列对应的关系事件、检查约束也都与 `update_fact` 相同（评审账本 N-25 记的「比较设置写外键列绕过关系检查」随之消失）。
- 失败的写随它的保存点撤回，不留事件；整个动作失败时照旧全部回滚。
- 计算自己的内部状态（`ComputationContext::atomic_*_internal_state`）照旧不产生事件：没有声明能读它。

**删去的合并机制。** `src/runtime/atomic_baseline.mbt`（`5cb5481d`，2026-12-16）把原子写并进同一行下一条 `update_fact` 的事件。它要保住的是「先原子抢占版本或计数、再 `update_fact` 改别的列时，发件箱能收到、定时触发器能重排、旧值准确」。这几件事现在由原子写自己的事件做到，后面没有 `update_fact` 时也成立。固定了合并行为的三个测试改了预期：

| 测试 | 原来的预期 | 现在的预期 | 理由 |
|---|---|---|---|
| `src/async_computations/v21_bt_hooks_and_atomic_baseline_test.mbt`，增量两次再 `update_fact` 两次 | 2 条 `Update`；第一条的旧值是动作之前的，`changed_keys` 含 `balance`、`fence`、`note` 三列；发件箱 2 条 | 4 条，`changed_keys` 依次为 `[balance]`、`[fence]`、`[note]`、`[note]`，每条的前后值逐列核对；发件箱 4 条，同样逐条核对 | 每次写一条 |
| 同一文件，比较设置成功再 `update_fact` | 1 条，`fence` 由 2 变 5 与 `note` 并在一起 | 2 条：`[fence]` 由 2 变 5；`[note]`，旧值里 `fence` 已是 5 | 同上 |
| 同一文件，比较设置不成立再 `update_fact`；两个实体上触发器的重排 | 1 条，不含 `fence`；触发器的围栏变为 2、2、5 | 不变 | |
| `src/async_computations/atomic_baseline_dispatch_in_business_transaction_test.mbt` | 发件箱 2 条，第一条的旧值是动作之前的 | 4 条，逐条核对前后值。触发器的断言不变，另加一格：只有原子写、后面没有 `update_fact`，已触发的触发器也重排 | 同上；新加的一格在旧代码上做不到 |
| `src/write_takes_effect_whole_test.mbt` 的 `a write of an action: an atomic write has an event if it took effect, and only then`（改名） | `[[uses]]`；`[[hits, uses]]` | `[[uses], [uses]]`；`[[hits], [uses]]`。比较设置多了一条读行的语句，注入失败的位置由第 2 条改为第 3 条，仍是那条 `UPDATE`（往后移一条就不再失败，已试） | 同上 |

**隔离级：不用改。** 原子写只能由动作处理器发出。登记了处理器的非 `Get` 交互，隔离级取它自己的计划与全部计算绑定里最严的一级（`Controller::dispatch_static_isolation`）；业务事务里的派发用同一个推断来核对。处理器能写任何事实，所以推断本来就不看它写哪一列，原子写引起的计算已经算在内。测试：某个计算要求 `Serializable` 时，只做原子写的动作在 `Serializable` 上开始，一次就成功。

**测试**：`src/action_atomic_write_events_test.mbt`，8 个，除并发一项只用 PostgreSQL 外都跑两种库。

- 与 `update_fact` 逐条比较全部事件，连同视图、关系、计算产生的：整数、进入视图、值不变、小数、由空变有、外键列、机密列；
- 全局键：由无到有、改变、不变、缺省值、下游计算；
- 比较设置不成立：四种目标都没有事件；
- 同一动作里原子写与 `update_fact`、删除、新建先后作用于同一行的多种次序：事件首尾相接，汇总不漏不重；
- 失败与回滚；机密值；隔离级；
- 并发：同时进行的派发各做一种写，`ReadCommitted` 与 `Serializable` 各一遍。每条事件的改动前必须等于另一条的改动后，连成一条链。判别：分别去掉增量读行的锁、全局键读行的锁、比较与更新读行的锁，这个测试都失败；只去掉比较的锁，`src/storage/atomic_test.mbt` 失败。

**red-first 证明**

- `bash scripts/escape-proof.sh --target native|js src 79a9b9ce "*atomic write*"` → 两个目标都是 `Total tests: 14, passed: 1, failed: 13`，`ESCAPE-PROOF: red [test-failure]`；在 `53b703d5` 上 → `Total tests: 14, passed: 14, failed: 0`，`ESCAPE-PROOF: green`。只修了归属时（`babd6449`）→ `Total tests: 14, passed: 5, failed: 9`，`red [test-failure]`。
- `bash scripts/escape-proof.sh --target native|js src/async_computations 79a9b9ce "*tomic*"` → `Total tests: 5, passed: 3, failed: 2`，`red [test-failure]`；在 `53b703d5` 上 → `Total tests: 5, passed: 5, failed: 0`，`green`。

**类别普查。** 登记处同 `2026-12-20-action-context-atomic-writes-skip-derived-guard.md`：`ActionWriteContext` 的全部写方法。

| 写方法 | 事件 | 状态 |
|---|---|---|
| `create_fact`、`create_facts_batch`、`update_fact`、`delete_fact`、`create_relation`、`update_relation`、`delete_relation` | 存储层写入时放进这次写的事件数组，写成了才记下 | covered（既有测试） |
| `atomic_increment`、`atomic_compare_and_set` × 记录字段、全局键 | 同上 | covered（本条） |
| `schedule_erase_subject` | 擦除自己产生事件 | covered（既有测试） |

存储层的 `atomic_increment_in_tx` 与 `atomic_compare_and_set_in_tx` 现在必须交给它们一个事件数组，漏掉就编译不过。其余的存储层原子写不把事件交给调用方：

| 存储层方法 | 谁在用 | 归类 |
|---|---|---|
| `atomic_increment_global_in_tx`、`atomic_compare_and_set_global_in_tx` | 计算的内部状态 | 不适用：没有声明能读这些键 |
| `atomic_increment`、`atomic_compare_and_set` 与两个 `_global`（自己开事务、收 driver 的四个） | 只有 axiom 自己的测试 | 不适用：带 `Cap`，应用不能调用；产品代码里没有调用者。注释写明不交出事件 |

没有 `debt`。
