# 第 55 圈 D 路提案：M-04 第 (8) 步，重裁引到的声明变过的行，第二步（账本 N-236、N-239）

## 1. 范围

- 派发的行全部裁完：重裁 16 行（SC-027、SC-028、SC-032 至 SC-036、SC-039 至 SC-042、AD-001 至 AD-005），补行并裁 2 行（HX-230、HX-231）。没有留给下一步的行。
- 3 个判断：重裁 1 个（5 行共用），补的两行各 1 个。重裁的 11 行只有位置变了。归类、处置与前提都没有变。
- 源码：起点 `f921c81e`。没有改 `src/` 与测试。
- 提交：`c113be23` 放开生成器；`410552d9` 两份人口文件与输入；记录在其后一个提交。

每行的表在 `rows.md`；改动前后的文字与位置在 `checks.txt`。

## 2. 判断

| 判断 | 行 | 原来的话 | 现在 |
|---|---|---|---|
| 1 | SC-027、SC-028、SC-036、SC-039、SC-040 | 「造上下文的两个公开入口带能力」 | 能给出上下文的公开入口多了 `ComputationContext::lend`，也带能力，属主相同。换成 SC-018 至 SC-025 已接受的那一句，一字相同 |
| 2 | HX-230 | 新行，`src/computations/scoped_sequence.mbt:2353` | 由声明驱动的框架写。属主取自调用方所给存储的 schema 里声明的序列；给的 spec 与声明不完全相等就在开事务之前抛错 |
| 3 | HX-231 | 新行，`src/computations/scoped_sequence.mbt:2415` | 同上，schema 是控制器自己的 |

探针 `probe.sh`、`probe.txt`（仓库已有的两个测试，在 `f921c81e` 的副本里，native，SQLite 与隔离的 PostgreSQL）：步长、起始值或名字与声明不同的 spec，经两个入口都被拒绝，`_RealDictionary_` 的行不变；比较之后才改的 spec，经两个入口都按声明的给号。「事务还没有开」是读码得出的，探针没有单独验证。

两行里「没有交给应用的函数」「写有两处」「没有其它对象」：从 `allocate_reserved_range_in_tx` 起，收到上下文的函数与每处用法列在 `ctx-uses.txt`（`ctx-uses.py`）。只有播种与加步长两处写；其余是 `find_records`、`find_relations`、`get_internal_state`、`table_map`、`declared_sequence` 五种读，都在包内函数之间，没有一处交给应用登记的函数。

两行的理由相同，只有 schema 的来源不同；没有按孪生行合计，各计 1 个。

## 3. 只有位置变了的：每处改动为什么不影响依据里的话

| 改动 | 行 | 为什么不影响 |
|---|---|---|
| `resolve_schema_handles`、`rebuilt_computation_owner`、`sequence_of_owner`：id 改由 `ComputationBinding::computation_id` 得出 | SC-027、SC-028、SC-036、SC-039 至 SC-042；SC-032 至 SC-035 引到的解析一步同此 | 原来的函数只转调它，得到的 id 相同；固定目标与 id 的三处没有变 |
| `propagate_with_async_hooks`：`on_async_scheduled` 移进 `tell_async_scheduled`，多一个参数 `left_running`，出错时多交回撤销的事件 | 同上除 SC-032 至 SC-035 | 三处定属主仍是 `of_handle`；候选的个数与 id 仍在传播开始时清空、选候选时写入（SC-041、SC-042） |
| `apply_record_patch_in_tx`、`apply_computation_output`：连接取自 `ctx.tx.conn` | 同上 | 问规则的调用与次序没有变 |
| `PinnedHandle` 的方法：上下文借给 handle | SC-027、SC-028、SC-036、SC-039、SC-040 | 借出的与原来的同一个属主，写仍问同一条规则 |
| `ComputationContext` 的写方法与 `schedule_timer`：放进 `ComputationContext::write` | SC-027、SC-028、SC-036、SC-039 至 SC-042 | 每个仍先问规则再发语句（第一步的验收查过 19 个写入口） |
| `ComputationContext::new`、`for_runtime_hook`、`with_owner_scope` | SC-027、SC-028、SC-036、SC-039、SC-040 | 属主照旧，多的字段是借期与事件 |
| `compare_and_set_owned`、`compare_and_set_relation_owned` | SC-032 至 SC-035 | 依据没有引到它们，是命令按裸行号找到的 |
| `collision_refusal`、`DeclaredTables`、`controller_tables`、`admission_refusal`：准入另拒绝与事件里别的东西同名的任务表 | AD-001 至 AD-005 | 只多了一种拒绝。依据里的几条要求仍都在，条目的表名仍等于绑定推出的名字。依据没有写新的这一条：归类靠的是这个名字不是别的表，事件里的名字不是表；已锁定的 TR-014 在这处改动之后裁定，写法相同 |
| `controller_tables`：id 由 `computation_id()` 得出；`attach` 只有注释变了 | AD-002 | 同第一行 |
| `handle_async_return`、`cleanup_async_tasks`（所引的 TR-013、TR-014） | AD-001、AD-002、AD-004 | 依据只说这两处由各自的行裁定，两行都已在改动之后裁定 |

依据没有引到、命令按裸行号找到的其余声明（`ActionWriteContext::find_records`、`execute_dispatch_attempt_in_tx_inner`、`propagate_mutations_with_phase1_in_tx`、`get_internal_state`、`find_one` 等）也读了差异，与依据里的话无关。

「TR-007 至 TR-012 写任务表之前对所用的条目准入」另找过反例：`on_setup` 先准入全部，再遍历引擎的活数组。`docs/escaped-defects/2026-12-23-cleanup-acts-on-a-definition-it-did-not-admit.md` 的普查已测过这一处，成立。

## 4. 生成器

`classified.py` 的 `AGAIN` 改成每行一个列表：后一份输入里的同一行，以前一份的结果为原文。次序是文件名的字面次序，写法与注意在该文件的注释里（`c55-r10` 排在 `c55-r2` 之前；函数应当核对它所接的那次裁定的标记，次序错了就停）。

同一份输入里写两次：原来 `AGAIN = {…}` 里重复的键由 Python 悄悄取最后一个，不报错；只有同一行又在 `ROWS` 又在 `AGAIN` 时才报。现在两种都报。这一处比派发说的「仍报错」多做了一点。没有管 `AGAIN.update(…)` 与 `|=`，现有输入都不这样写。改动比派发说的「要小」大，大的部分就是为了这一条；已告诉主 agent。

`AGAIN` 的值由一项变成列表。`evidence` 与 `scripts` 里的 `.py`、`.sh` 除 `classified.py` 自己外没有读它的；导入该模块的脚本只用 `apply`、`ids`、`summary`、`GROUPS`、`ROWS`。

对照在 `generator-controls.txt`，新旧两份 `classified.py` 都跑：

| 对照 | 旧 | 新 |
|---|---|---|
| 现有输入 | 与 `population.md` 相同 | 相同 |
| P1 至 P4：后一份输入再裁 SC-007（函数、文字）、TR-071、`calibration.py` 里的 TR-115 | 断言失败 | 只变那一行，次序是文件名的次序 |
| N1 至 N4：一份输入里同一行两次（同一个字典、`**` 之后、推导式、之后再赋值） | 不报，取最后一个 | 断言失败 |
| N5：一份输入里同一行在 `ROWS` 又在 `AGAIN` | 断言失败 | 断言失败 |
| N6：文件名排在所接的那一份之前 | 断言失败 | 断言失败 |

## 5. 查出的问题

没有「应当关闭」的行，没有新的产品缺陷。

`population-additions.md` 末尾有一句「留给它的编号 HX-230 起没有用」，说的是第 53 圈 B 路，仍成立；现在 HX-230、HX-231 由本步用了，读起来容易误会。没有改它，因为派发只许动本步的行。

## 6. 核对

| 项 | 命令（仓库根） | 结果 |
|---|---|---|
| 恰好变本步的行，位置都对得上 | `bash docs/write-surface-closure/evidence/cycle-55/lane-d-r2/check.sh f921c81e` | 16 行，位置 349 个，错误 0；附加文件只多两行，各位置所指的那一行文字列在 `checks.txt` |
| 重新生成 | `bash docs/write-surface-closure/evidence/cycle-30/regen.sh WORKTREE <目录>` | 再生成一次相同，违例 0 |
| 沿用判定 | 派发给的命令；改前 `carry-before.txt`，改后 `carry-after.txt` | 改前 16 行重裁，改后 16 行沿用 |
| 已裁各行的位置 | `python3 -B docs/write-surface-closure/evidence/cycle-54/lane-a/population/positions.py` | 220 行，错误 0 |
| 依据里反引号中的标识符 | 逐个在 `f921c81e` 的 `src/` 里 `git grep -w` | 都在 |

## 7. 没有验证的

- 沿用判定的命令只读 `population.md`，不收 HX-230、HX-231（加进行清单试过，见 `carry-after.txt` 末尾）；它们的位置由 `check.sh` 与 `positions.py` 核对。
- P1、P2 与 `f15` 清单、依据所引的 A5、A7、A4 的命令输出没有在 `f921c81e` 上重跑；第一步的验收者在 `21e7066f` 上重跑过 A5、A7 两份。
- 「事务还没有开」只是读码。
- 探针只跑了 native。

## 8. 下一步

D 路派发到的 SC、AD 各行都已重裁。SC-007 至 SC-009 等 N-235 (3) 合入之后再核；间接靠借出的上下文成立的 AD-011 等按 N-236 (6) 一次核完。
