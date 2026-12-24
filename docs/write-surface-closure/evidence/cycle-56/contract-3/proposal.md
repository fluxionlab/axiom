# 契约 3 的 B、C 两类与测试计数：在最后的树上核对（第 56 圈，M-07 第 (6) 步里不要数据库的部分）

基线 `e225a67`。没有改 `src/` 与测试。

## 1. 命令

```
bash docs/write-surface-closure/evidence/cycle-56/contract-3/contract3.sh <暂存目录> [<提交>]
```

在仓库根目录跑，缺省核对 `HEAD`，本机 4 秒；不要数据库，除 `moon fmt` 外不调用 `moon`。全部符合时以 0 退出，否则逐条打印 `FAIL` 并以 1 退出。`<提交>` 是 `HEAD` 时 `test-changes.md` 取工作区的，否则取那个提交的。输出：`contract3.txt`，在提交 `f7676b23` 上取；`mutants.txt` 与第 6 节的试合也在它上面跑。它之后的一次提交只改本目录的记录。

| 文件 | 内容 |
|---|---|
| `contract3.py`、`contract3.sh` | 核对 |
| `rules.py` | 新补的七类记号，每类一对互逆的替换 |
| `residual.diff` | 替换之后剩下的全部差异（4194 行），逐行冻结 |
| `places.tsv` | 不在改写过的单元里的差异：文件、行、`test-changes.md` 的哪一节、那一节必须有的字、读到的内容 |
| `assertions.tsv` | 替换之后不再逐字存在的基线断言，每条的去向与所在的节 |
| `cites.tsv` | C 类处置所引的声明与必须还在的断言文字 |
| `blocks.tsv` | 改名与删除的测试块 |
| `mutants.py`、`mutants.txt` | 反对照：十个改动逐个试 |

## 2. 首个提交：8 行删字（`ef8129ca`）

- 恰变 8 行（SC-007、SC-008、SC-009、SC-013 至 SC-017），违例 0，再生成一次逐字节相同。
- `unadjudicated-m04-rows` 的三份输入：在克隆里重跑 `closing_rows.py`、`carry_segments.py`、`unadjudicated.py`，输出没有变，没有更新。

## 3. B 类

基线的测试文件与可执行文档 213 个，现在 319 个：文字相同 66，改过 147，新增 106，既有的没有少。

### 3.1 记号

替换的次序：先撤销下表七类，再用已有的 `restore_payloads.py` 与 `reverse.py`，再 `moon fmt`，再与基线比。

| 类 | 今天的写法 → 基线的写法 | 文件 / 处 | 反对照（改一处，必须显出差异） |
|---|---|---|---|
| M | `.table_map(@kernel.Cap::mint())` → `.table_map` | 22 / 59 | 换成别的访问器 |
| K | `@storage.internal_state_key(属主, 槽)` → 写开的 `"__axiom_…"` 键 | 11 / 72 | 属主多一个字 |
| N | `LIKE` 里的 `internal_state_namespace(…)` → 写开的前缀 | 1 / 2 | 命名空间多一个字 |
| E | 穷尽匹配里 `OlderInternalState` 的分支 → 无 | 2 / 3（脚本打印的 6 是这个词出现的次数） | 分支的返回改字 |
| T | 计时器请求的三种新写法 → `TimerScheduleRequest::new(trigger_key=…, record_name=…, record_id=…)` | 2 / 22 | 宿主由 `None` 换成一条记录 |
| A | `retry_state_key(名)` → `"__axiom_test_retry_audit:"`、`"__axiom_test_ssi_budget:"` 开头的键 | 1 / 13 | 换一个名 |
| S | `sub_rt_next(rid)` → `sub_rt_next_key(rid)` | 1 / 6 | 换一条记录 |

**单射。** 每类有写成代码的逆 `redo`。对 147 个改过的文件逐个验证 `redo(undo(现在的文字))` 与现在的文字在 `moon fmt` 之后相同：147 / 147。在这些文字上有左逆，所以两段不同的现在的文字不会换成同一段。新写法在基线上都是 0 次，所以替换不会碰到没有改过的文字。证明的范围是仓库里现有的文字，不是任意 MoonBit 文本。

M 类有一处例外写在规则里：`driver_differential_fuzz_test.mbt` 的 `self.table_map`、`bijection.table_map` 是测试自己的字段。

### 3.2 剩下的差异

147 个里 104 个与基线相同；剩 43 个文件、393 处。一处差异跨几个声明时按声明拆开，得 400 份：107 份在 `places.tsv` 有行；293 份在处置为改写的第二类单元里，或在 M-06 各表所列的声明里。

| 去处（`test-changes.md` 的节） | 文件 |
|---|---|
| M-06 第 (1) 至 (5) 步、M-01 第 4 步（第二类单元） | `async_freshness_and_orphan`、`v21_bt_hooks_and_atomic_baseline`、`agg_differential_oracle`、`v21_ivm_auto_host_and_rsm_cas`、`v21_mealy_rsm_and_atomic_init`、`filtered_views_cascade`、`insert_time_rsm_initial_state_write_api`、`merged_and_downstream_freeze`、`now_ms_default_insert_paths`、`perceus_stress`、`pg_full_stack_transactions_e2e`、`pg_retention_and_atomic`、`async_hook`、`external_process_coownership_guard`、`pg_business_tx_and_post_commit`、`v21_row_lock_and_lock_records`、`v21_transactional_audit`、`v2_update_policy_pushdown`、`v21_batch_create_and_facade`、`v21_managed_worker_and_audit_facade`、`v21_record_reader_and_policy`、`v21_related_record_lock`，与 `facade`、`v2_properties_and_routing` 的一部分 |
| M-04 第 (6b)、(6c) 步 | `async_hygiene_compat`、`scheduled_trigger`、`scoped_sequence_host_boundary`、`state_machine_contract`、`v2_keyed_projection_contract`、`v2_sequence_range_and_realtime_timer`、`v2_bool_agg_backfill`、`v2_modular_migration_contract`、`runtime`、`v2_runtime_contracts`、`v2_patch_and_rsm_contracts`，与 `async_concurrency_and_retry`、`facade`、`v2_properties_and_routing` 的一部分 |
| F-10 夹具一、二 | `external_process`、`managed_effects_generative_fuzz` |
| 第 55 圈：内核的表映射 | `async_lifecycle`、`setup_hook_and_hard_delete` |
| M-06 返工 | `facade`、`v2_runtime_contracts` 的一部分 |
| 新增测试文件（在既有文件里加的块） | `external_process_coownership_and_settle_match` |
| M-05 第 (5) 步、第 55 圈：说明文字 | `README.mbt.md` |
| 第 56 圈（本步补写） | `async_concurrency_and_retry`、`pg_transaction_protocol` 与 `v2_sequence_range_and_realtime_timer` 的一部分 |

逐处的行号与读法在 `places.tsv`；第二类单元的在 `test-changes.md` 各单元的处置行。

### 3.3 断言

基线的断言调用 13971 条（含 `inspect`、`fail`），替换之后逐字还在的 13884 条，其余 87 条：

| 去向 | 数 | 说明 |
|---|---|---|
| 逐字搬到别的文件 | 16 | W2-A，在 `atomic_baseline_dispatch_in_business_transaction_test.mbt`；脚本核对它们在那里 |
| 改写 | 40 | 换了写法或期望值，理由在所列的节。38 条在原来的块里；2 条是 W2-A 的比较并设置（A1 成功、A4 不成功），在上一行那个文件里写成 `cas_results` 为 `[true]`、`[true, false]` |
| 删去 | 31 | 21 条随被删的写入口；10 条是空作用域的序列，schema 不收这样的序列（`src/core/schema.mbt:2541`） |

「改写」与「删去」由我读后标定，脚本只核对每条都有标定、节存在、名单与数目不多不少。没有查到变弱而无理由的断言。

### 3.4 原来没有写明、本步补上的

都在 `test-changes.md` 的「第 56 圈」「第 55 圈：说明文字」两节。

1. `pg_transaction_protocol_test.mbt`：两个事务互等的办法（`0e555f93`）。
2. `async_concurrency_and_retry_test.mbt`：C2-07 与可串行化一段的互等、错误的记法、`retry_state_key`（`35b95716` 等）。
3. `v2_sequence_range_and_realtime_timer_test.mbt`：两处预留给出属主；空作用域一组删去的原因。
4. `runtime_test.mbt`：三处计数由「全部模拟键」收窄到 `global:post_metric`。单看这三处，断言的范围变窄；同一个测试里 `events_log` 的整条比较仍包含全部计算的调用。原来只写了两处。
5. `async_hook_test.mbt` 的测试名。
6. `README.mbt.md` 基线第 16、27、1207 行的说明文字；第 1207 行「本步不改」一处加了后来已改的一句（任务第 4 条）。

### 3.5 新增的文件

106 个，都在「新增测试文件」一节有登记，并写明台账条目或契约。两行原来只写了卡片号，补成设计的条目（D-12 A1）。四节之外的文件 0，残余 0。

## 4. C 类

- 人口：C2 66 个、M6 32 个（其中 20 个也是 C2）、W2-A 至 W2-C、两个 F-10 夹具，每个都有处置。
- 处置的行数：迁到交互派发 56，留在测试支撑入口 129，留在加闸的入口 2（C2-65 的 G 与 G2；脚本只数到 G，因为 G2 一行的行首与所在节的标题都不以单元编号开头），随写面删除 17，改名 1；M-06 各步的「处置合计」与行数一致。
- `cites.tsv` 26 条：所引的声明在，断言的文字在。
- 裁定之后又改过的单元在六个文件里，都已写明；M6-25 的几个行号后来移动过，已在「第 56 圈」一节更正为 768、787、812、820–827。历史各节的行号没有改，它们是当时提交上的。

## 5. 计数

| | wasm-gc | native | js |
|---|---|---|---|
| 基线 | 82 | 839 | 806 |
| 现在 | 103 | 1372 | 1340 |

- 按测试块的文字数，没有运行。校准：基线三个数与任务所给的相同；在试合的两个提交上，`22584916` 数得 1372 / 1340，`a6c1d09c` 相对两者的合并基多 7 个块，合计 1379 / 1347，与那次 `ci.sh` 报的相同。
- 基线的块名有 18 个不在了：12 个改名，6 个删除。块数减少的既有文件只有 `now_ms_default_insert_paths_test.mbt`，少的正是这 6 个：M-06 第 (1) 步 2 个、第 (2) 步 4 个，各对一条「随写面删除」：审计一对（SQLite、PostgreSQL）是 M6-12 的「单次派发」，业务事务一对是 M6-13，存储事务一对是 M6-14。
- 基线上测试块只在 `_test.mbt`、`_wbtest.mbt` 与 README 里（`git grep` 查过，别的 `.mbt` 文件 0 个）；现在另有的只在 `docs/` 的证据目录里，不属于任何包。

## 6. 反对照与合入之后

`mutants.txt`：在克隆里逐个提交十个改动再跑脚本。V1 至 V9（断言反过来、从改写过的单元与搬去的文件里拿掉断言、删块、删文件、加没有登记的文件、删一行处置、改状态键的宿主、删掉说明里的字）都以 1 退出；V10 只改 A 路的一个新增文件，以 0 退出。

在克隆里把 A 路分支的 `a4d2a16e` 合入再跑：无冲突，全部符合，计数 103 / 1380 / 1348。

## 7. 查出的问题

- 没有查到变弱而无正当理由的断言，没有需要改测试的提议。
- 请验收者裁定一处：`runtime_test.mbt` 的三处计数范围变窄（3.4 第 4 条），我读到的理由是 `events_log` 的整条比较补上了它。
- 说明上的缺漏即 3.4 与 3.5 所列，已补。

## 8. 没有验证的

- 没有编译，没有运行任何测试，没有跑 `ci.sh`；PostgreSQL 停着。计数是数出来的，不是跑出来的。
- `restore_payloads.py` 与 `reverse.py` 的单射沿用它们各自的证明，没有重证。
- 脚本不判断一处差异与它的说明是否相符：落在改写过的单元里的，只核对在单元内；`places.tsv` 有的行跨几百行，也只核对范围。相符靠读，读过之后由 `residual.diff` 的逐行比较守住。
- 整体核对的十一项没有在 8 行删字之后重跑，只重跑了人口的生成与第 2 节的三份输入。
- C 类没有重做原来各步的变体实验，只核对所引的断言还在。
- 新增文件只核对登记，没有逐个重读断言。
- A 路在 `a4d2a16e` 之后的改动没有试合。它若再新增测试文件，要先在 `test-changes.md` 登记，否则脚本报 `FAIL`。
