# 第 54 圈 A 路返工提案：机密规则读的与用的是同一份，守卫的测试，规则调用处的表

起点 `2b6bf46`。路径相对仓库根；`E/` 指 `docs/write-surface-closure/evidence/cycle-54/lane-a/fix/`，其余文件名都在本目录。

## 1. 结果

三组都做完，可以交验。最后一个动 `src/` 的提交是 `978c3e8`；最后一个动产品代码的是 `286972c`。

| 组 | 提交 | 结果 |
|---|---|---|
| 1. 机密规则的两处 | 红测试 `31d75e2`，修复 `6aadde9` | `hydrate_lookups` 与 `Get` 的排序都用交来那一刻的副本 |
| 1b. 钩子收到的事件（N-138，填表与探针查出，依答复本次修） | 红测试 `b048bed`，修复 `286972c`，补测 `978c3e8` | 每个钩子各得一份事件或载荷。OOS-37 可以关闭 |
| 2. 守卫的测试 | `0e555f9`，`delete_relation` 的一格在 `eeb855a` | 产品代码没有改；五条守卫、`accept_model_hashes` 的副本各有去掉就失败的测试，屏障改好 |
| 3. 记录 | 本提交 | 表、`inputs.tsv`、台账 |

- `ci.sh`：在 `9c3bc0c` 上退出码 0，91 / 1210 / 1177（`ci.txt`）。起点是 91 / 1201 / 1168，多出的 9 个是新测试，native 与 js 都跑。
- `.mbti`：与 `2b6bf46` 相同。`business_transaction.mbt`、`storage` 包、已锁定的产品改动与测试文件都没有动。
- 没有「应用仍能改、又没有副本」的行留下；要等 M-06 删除的写方法与派发请求除外，它们在表里各自标明。

## 2. 变更与验证索引

| 对象 | 改在哪里 | 测试 | 修复前是红的 | 去掉就失败 |
|---|---|---|---|---|
| `lookups` | `ReadExecutor::hydrate_lookups` 第一行，十个公开方法都到这里 | `src/secret_rule_changed_later_test.mbt`「lookups an action changes…」：清空、替换，经动作读到后查幂等记录 | `red-first.txt` | `variants.txt` |
| `Get` 的排序 | `Controller::execute_get_query_with_audit_ids`，合并修饰之后、核对之前 | 同一文件「an order a Get query changes…」：每条语句之前各换一次，策略带与不带修饰 | `red-first.txt` | `variants.txt`，3 个 |
| 钩子收到的事件 | `Controller::notify_before_commit_in_tx` 是唯一调用 `before_commit` 的地方，原来直接调用的 16 处改经它；`Scheduler::propagate_with_insert_clock` | `src/hook_events_changed_test.mbt`「a secret a hook masks…」「what a hook does to the events it was given…」（六条路）「what a hook does to the events of upkeep…」（保留期三种、擦除、时钟） | `red-first-hooks.txt` | `variants-hooks.txt`、`variants-new.txt` |
| 任务参数的载荷 | `notify_async_scheduled` | 同一文件「arguments of a task a hook changes…」 | `red-first-hooks.txt` | `variants-hooks.txt`、`variants-new.txt` |
| `rerun_post_commit` 收到的事件 | 不改产品代码，副本原有 | `src/secret_rule_changed_later_test.mbt`「events handed over to run the handlers after a commit again…」 | 不适用 | `variants-new.txt` |
| 动作的五条守卫 | 不改产品代码 | `src/action_derived_guard_test.mbt`，每格由去掉自己那条守卫的变体弄红，见第 4 节 | 不适用 | `variants-guards.txt` |
| `accept_model_hashes` 的副本 | 不改产品代码 | `src/migration/setup_acceptance_given_wbtest.mbt` | 不适用 | `variants.txt` |
| `pg_transaction_protocol_test.mbt` 的屏障 | 只改测试 | 见第 4 节 | 不适用 | `barrier.txt` |

- 最近的现有测试在修复前都是绿的：`nearest-2b6bf46.txt`，钩子的在 `red-first-hooks.txt` 的「nearest tests there were」一段。
- 复评 c54 的探针在 `6aadde9` 上重跑：40 行 `RV hydrate` 都没有机密列，`RV get` 没有一行带着到机密向量的距离，native 与 js 相同（`rv54.txt`）。
- 变体 31 个，都被抓到。钩子的 18 个（`variants-hooks.json`）在 `variants-hooks.txt` 与 `variants-new.txt`。`variants.json` 13 个：副本的 5 个在 `variants.txt`，`rerun_post_commit` 的在 `variants-new.txt`，守卫的 7 个在 `variants-guards.txt`，五格各只有自己那一格变红。`variants.txt` 末行的 `PASSES` 是补 `delete_relation` 一格之前的结果。

## 3. 钩子的一处

- **怎样查出的。** 填表时，出箱与触发器引擎读的事件归不进「内核自造」：同一个数组也交给了钩子。我先前读码认为不影响清洗，写了探针才看到明文，先前的判断是错的。
- **现象**（`hooks54.txt` 前半，`0e555f9`，SQLite、native）。动作把机密也写进非机密列 `note`；钩子把收到的事件里的机密列换成别的值。出箱载荷与旧行、触发器载荷存下 `memo TOKEN-1` 一类的明文，幂等记录有一种情形也有；不改的对照是 `memo [REDACTED]`。机密列本身在每种情形里都没有出现。
- **修复之后**（同一文件后半，`286972c`）：每种情形与不改的对照相同。
- **仓库内的钩子。** 引擎与测试里的钩子逐个读过，没有一个靠改收到的事件起作用。
- **交出去的地方有没有漏。** 下面的命令给出非测试代码里直接调用这三个方法的位置，共 5 处，每处当场复制一份：`controller.mbt:1765`，`scheduler.mbt:1536`、`:2214`、`:2336`，`async_hook.mbt:72`。

  ```
  grep -rnE '\.(before_commit|on_mutations_propagated|on_async_scheduled)\(' src --include='*.mbt' | grep -v test.mbt
  ```

- **`business_transaction.mbt`。** 它经 `notify_before_commit_in_tx` 通知，不用改；直接调用钩子的只有 `after_commit` 一处，交的是脱敏后的事件。

## 4. 第二组的两点说明

- **屏障。** 原来等的是固定时长，机器忙时第二个派发还没有读到就放行，于是没有竞争，断言失败。现在等到两边都读过才放行，等不到就报「没有竞争可判」，与要抓的错分开。`barrier.sh` 在 `0e555f9` 上的六种情形见 `barrier.txt`：慢启动时旧屏障误报、新屏障通过；`SERIALIZABLE` 没有传到 PostgreSQL、`40001` 不当作可重试的冲突，仍各自失败。
- **动作的七个写方法。** 先前派的是四条；去掉 `delete_relation` 的守卫，native 全套 1205 个测试也都通过，依答复补了一格。现在每条都有去掉就失败的测试：

  | 方法 | 抓到它的测试 |
  |---|---|
  | `create_fact` | 原有：`src/runtime/runtime_test.mbt`「DerivedFieldGuard blocks inline foreign-key writes…」，`src/runtime/external_process_coownership_guard_test.mbt`「DerivedFieldGuard controlled co-owned property guard matrix…」两库各一个 |
  | `update_fact` | 原有：上面三个，与 `src/runtime/runtime_test.mbt`「DerivedFieldGuard blocks all external entity/property/relation tamper paths…」 |
  | `create_facts_batch` | `src/action_derived_guard_test.mbt`「an action that writes to what belongs to a computation is refused」的 `create_facts_batch` 一格 |
  | `delete_fact` | 同一测试的 `delete_fact` 一格 |
  | `create_relation` | 同一测试的 `create_relation` 一格 |
  | `update_relation` | 同一测试的 `update_relation` 一格 |
  | `delete_relation` | 同一测试的 `delete_relation` 一格 |

## 5. 规则调用处的表

`E/rule-sites.tsv`：`rule_sites.py`（`54a08ae`）在 `286972c` 上给出 135 行，前五列与命令的输出逐行相同；后两列是来源与依据。

| 来源 | 行 |
|---|---|
| 不可变或内核自造 | 47 |
| 副本 | 46 |
| M-06 删除 | 16 |
| 测试支撑 | 15 |
| 派发请求（OOS-38） | 2 |
| 两种以上，依据里逐个调用方写明 | 9 |

- **「副本」的行都有锁定的测试名。** 「…」里只放测试名，下面的命令没有输出：

  ```
  awk -F'\t' '!/^#/ && $6 ~ /副本/ && $7 !~ /「[a-z]/' docs/write-surface-closure/evidence/cycle-54/lane-a/fix/rule-sites.tsv
  ```

- **私有函数。** 依据里写每一个调用方的来源。最宽的一行是 `ERStorage::sanitize_write_error`，它的九个调用方逐个上溯到公开入口。
- **数组声明。** 属主与序列声明里的数组仍可由应用在编译之后改，属 OOS-09，相关的行写明。
- **人口本身的核对。** 从机密的两个源头反查，审批一组另看名字带 approved 的函数：

  ```
  python3 -I docs/write-surface-closure/evidence/cycle-54/lane-a-rework2/secret_readers.py . docs/write-surface-closure/evidence/cycle-54/lane-a/fix/rule-sites.tsv
  ```

  输出 `secret-readers.txt`。
  - 读到源头而 `rule_sites.py` 没有列的，有两个与规则有关：`Controller::serialize_interaction_payload_json`、`codec_data_target_is_secret`。都不是反例，补在表的末尾两行，标「反查」。
  - 其余 10 个标 `NEITHER`：编译期的校验与推导、`explain`、迁移清单的编码。它们读的是声明，不决定去掉什么。
  - 审批一组的 11 处调用，读的都是 `handed_over` 取过的副本，或内核自己造的 `sim_diff`。

## 6. 查到而没有修的

都不属于「规则读的与用的不是同一份」。第 1 条是机密规则没有去问，请主 agent 定。

1. **`after_commit` 收到没有脱敏的事件。** `Controller::redact_mutation_events` 的说明写 `after_commit` 之前去掉机密列，有五处没有做：
   - `src/runtime/retention.mbt:213`、`:304`、`:389`。第一处的一路用探针试过：保留期清理之后，钩子收到 `token=Text("TOKEN-1")`；直写一路收不到（`after54.mbt.txt`、`after54.txt`，SQLite、native）。另两处只读码。
   - `src/async_computations/engine.mbt:1305`、`:1734`，经 `notify_after_commit`。只读码。
   - 其余十几处都先脱敏。补法是把脱敏收进交出的地方，与 `before_commit` 的做法相同；但有一处调用在 `business_transaction.mbt`。
2. **按值清洗只管落库的内容。** 机密写进非机密列时，`after_commit`、提交后的处理函数与 `DispatchResult` 收到的 `note` 里有明文，不改事件的对照也一样（`hooks54.txt` 的 `unchanged` 行）。看上去是现在的设计，没有查到写明的条文。
3. **脱敏后的一个数组由几处共用。** `after_commit` 的各钩子、提交后的处理函数与 `DispatchResult.mutations` 拿到同一个数组。一个钩子改了它，后面的看得到；内核不再从里面读，也不写库。读码。
4. **`ComputationTarget::Properties` 的数组**交给 `AsyncTaskLifecycleHook` 的是调度器手里的那一个，钩子之间共用；规则另取 `handle.target()` 的新副本。读码。
5. **同一种屏障**在 `src/async_computations/async_concurrency_and_retry_test.mbt:165`、`:706`、`:1445` 还有，机器忙时也可能误报；没有见它误报过。

## 7. 偏离

1. 范围比派发的多一组：1b，依主 agent 的答复。
2. `Get` 排序的测试只跑 PostgreSQL：SQLite 没有向量距离，说不出「返回了到机密向量的距离」。
3. `978c3e8` 的两个测试在修复之后补：维护的五条路在 `0e555f9` 上是红的（`red-first-hooks.txt` 末尾）；`rerun_post_commit` 的副本原有，表里那一行原来只有读码，照 N-140 (2) 补一个测试。
4. `b048bed` 在推送之前改过一次提交：期望的文字写错了一处。
5. 答复主 agent 时有两处位置说错：幂等记录收机密的一处是 `controller.mbt:3740`，不是 `:3719`；改经同一处的直接调用是 16 处，不是 17 处。

## 8. 要登记账本的内容

1. OOS-37 关闭：钩子收到的事件与载荷都是它自己的一份（`286972c`）。
2. 卡片 4、OOS-38 里 `iterative_scan` 与排序的一条、N-138 随本次修复待验。
3. 第 6 节第 1 条：`after_commit` 五处没有脱敏。建议另立缺陷，先定归哪一步。
4. 第 6 节第 2 条要不要成为条文。
5. `lane-a/fix/inputs.tsv` 里 `notify_after_commit` 与 `notify_pii_erasure_hooks_with_context_in_tx` 一行不再引 OOS-37，`rerun_post_commit` 一行不再写「没有用探针试」；两行的结论都没有变，但它们在续验锁定的范围里。
6. N-132 (1) 的守卫测试多一条 `delete_relation`（`eeb855a`），七个写方法都有测试。
