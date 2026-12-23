# 第 55 圈 D 路提案：M-04 第 (8) 步，重裁引到的声明变过的行，第三步（账本 N-236、N-243）

## 1. 范围

- 派发的 20 行全部重裁：TR-094、TR-097、TR-100、TR-101、TR-111、HX-058、HX-062、HX-073、HX-079、HX-085、HX-088、HX-122、OV-001、OV-002、OV-004、OV-006 至 OV-009、OV-013。没有留给下一步的行。
- 4 个判断，在 TR-101、HX-085、OV-002 三行；其余 17 行只有位置变了。归类、处置与前提都没有变。
- 源码：起点 `36265844`。没有改 `src/` 与测试。
- 提交：`4dd5e777` 沿用命令也读附加文件；`3105f383` 输入、`population.md` 与附加文件末句；记录在其后的提交。

每行的表在 `rows.md`；改动前后的文字与位置在 `checks.txt`。

## 2. 判断

| 判断 | 行 | 原来的话 | 现在 |
|---|---|---|---|
| 1 | TR-101 | 「作用域已关闭或已作废即报错」 | 还有三种情形也报错：一次派发占着、一个保存点开着、事务里有读在运行（`dispatch` 改调 `occupy`） |
| 2 | HX-085 | 「唯一的构造点是 `:917`」 | 构造点有两处，保存点的一处从接收者复制，同一个事务。写法照 TR-111 已接受的那一句。这一行标记之前的一段说 `with_savepoint` 交出接收者自身，也不再成立；那一段不改，在新句里说明 |
| 3 | OV-002 | 「上下文的属主……只由 `ComputationContext::new` 与 `with_owner_scope` 写入」，所引的定属主清单取自 `39cf46a` | 多了派生出借用的一个的 `ComputationContext::lend`，带能力，属主相同；「只由」加了「有值的」（另两个私有构造写空值）；清单换成 `36265844` 上的 `owner-sites.txt`。找过反例：从已有的上下文复制出新的有三处（`with_owner_scope`、`lend`、`schedule_timer`），后两处不写属主，照抄原来的 |
| 4 | OV-002 | 「id 与目标钉在绑定上」 | 补状态机的例外，照 SC-013、SC-016 已接受的那一句。迁移应用输出时不用钉住的目标，用绑定声明的，一并写明（N-112 (1) 已裁定保留这一差别） |

探针 `probe.sh`、`probe.txt`：仓库已有的 6 个测试，在 `36265844` 的副本里，native，都通过。作用域的四个里，三个跑 SQLite 与隔离的 PostgreSQL，一个（`every method is refused`）只跑 SQLite；目标的两个不用数据库。判断 1 的五种情形除「已作废」外都有测试；判断 4 的例外两个方向都有（报 spec 声明的列被接受，报没有声明的列或另一条记录被拒绝）。判断 2、3 是读码。判断 4 里迁移一侧没有在本步运行，依据是读码与 N-112 (1)。

OV-002 里「SW-036 的 K4（补丁里的外键列）……落在目标之外」一句不受本步的改动影响，没有动；它与 OOS-24 的前提有关，见 N-230 (2)。

## 3. 只有位置变了的：每处改动为什么不影响依据里的话

| 改动 | 行 | 为什么不影响 |
|---|---|---|
| `resolve_schema_handles`、`rebuilt_computation_owner`：id 改由 `computation_id()` 得出 | HX-088、HX-122、OV-001、OV-004、OV-006 至 OV-009、OV-013 | 得到的 id 相同；固定目标与 id 的三处没有变 |
| `propagate_with_async_hooks`、`apply_computation_output`：`on_async_scheduled` 移进 `tell_async_scheduled`；`apply_record_patch_in_tx` 的连接取自 `ctx.tx.conn` | HX-122、OV-001、OV-004、OV-006；TR-101 所引的 TR-167 | 各变体的分支、问规则的调用与次序没有变；TR-101 只按编号引用 TR-167 |
| `ComputationContext` 的写方法与 `schedule_timer`：放进 `ComputationContext::write` | HX-122、OV-007 至 OV-009、OV-013 | 每个仍先问规则再发语句，请求里的名字与列相同 |
| `ComputationContext::new`、`for_runtime_hook` 与类型的字段 | OV-008、OV-009 | 属主照旧，多的字段是借期与事件 |
| `execute_compute_outcome_in_tx`，`AsyncComputationHandle` 的 `compute_full`、`compute_incremental`：上下文借给定义 | OV-007 至 OV-009、OV-013 | 借出的是同一个属主；交回的各种结果仍变成同样的输出 |
| `BusinessTransactionScope::dispatch`：占用作用域、换保存点的名字 | TR-100、HX-058 | TR-100 说的是凭证只用于可见性闸；HX-058 说的是审计回调推迟到事务末尾。两处都没有变 |
| `execute_dispatch_attempt_in_tx_inner`：处理器的上下文放在借期里 | TR-101、HX-058 | 写的几处与次序逐处对过，相同（`facts-diff.txt` 最后两节） |
| `erase_subject_in_tx` 多一个 `left_running`；`Controller::run_in_business_transaction` | TR-111；HX-058 | TR-111 的方法体自上次裁定没有变；HX-058 的审计上下文仍只在一处造，两个调用方 |
| `reserve_sequence_range`（TR-071）：校验属主，事务改由 `with_transaction` 开 | HX-062、HX-073、HX-079 | 三行只用「TR-071 收存储而不要能力」这一点；接口文件里它仍是唯一的一个 |
| `create_fact`、`atomic_compare_and_set`、trait `RuntimeHook`、`run_in_business_transaction`（所引的 TR-113、TR-121、HX-074、TR-111） | TR-101 | 只按编号引用，不陈述它们的归类 |
| `BusinessTransactionScope` 的读方法、`rerun_*`、`with_savepoint` | HX-085 | 公开方法仍是 20 个，到达写汇点的仍是两个；判断 2 之外的话都还成立 |

依据没有引到、命令按裸行号找到的其余声明（TR-094 的 `get_internal_state`，TR-097 的全部，TR-111 的 `get_global_value`，HX-088 的 `find_relations`，OV-008 与 OV-009 的 `BusinessTransactionScope` 等）也读了差异，与依据里的话无关。

依据所引的命令输出取自各自的旧提交。在 `36265844` 上重跑了能重跑的五份，遮去行号后的差别在 `facts-diff.txt`，逐条看过：

- `ComputationContext::schedule_timer` 里多一处用能力的调用（`src/runtime/protocol.mbt:622`）：把上下文借给计时器钩子。问规则仍是一次（`:597`）。本步没有一行的依据说到它里面用了几处能力；OV-007、OV-013 引到它只是裸行号的误报。
- `src/computations` 多两处铸造能力：预留序列号的事务改由 `with_transaction` 开；`trace_and_callbacks.mbt:760` 把上下文借给回调。HX-088 引的是那份输出的第 7 节（发件箱引擎），这一节没有差别；它的依据没有说到铸造。
- 迁移包多一个函数 `require_distinct_async_task_tables`，按名字到达它的行里有 TR-097，没有 TR-094。它带能力调 `task_table_event_name_collision`（`src/migration/ddl_executor.mbt:755`；`src/async_computations/ddl.mbt:197`），那个函数只由 schema 算出名字表再查一次，不发语句；所以 TR-097「写有两处」仍成立。
- `BusinessTransactionScope` 保存点的回滚收进一个函数，作用域多一处构造（判断 2）。
- 应用异步结果的两处调用只是换了写法，外面包了借出。

## 4. 沿用命令与附加文件里的行

`carry_segments.py` 现在也读 `population-additions.md`。原有的行输出不变，附加的行另成一节。对照在 `carry-controls.txt`，70 行的结果在 `additions-carry.txt`：沿用 53，重裁 11，读不出 6。

- **下一步要重裁的 10 行**：HX-132 至 HX-139（`TestWriter` 的七个写方法改经 `notify_before_commit_in_tx` 通知；HX-132 引用它们）、HX-203、HX-174（`schedule_timer` 改动，经所引的 TR-145）。
- HX-129 也被报重裁，是误报：一个裸行号同时在另一个文件里找到了声明。
- 读不出的 6 行（HX-127、HX-146、HX-156、HX-169、HX-177、HX-183）手工看过，都不用重裁：HX-146、HX-156、HX-169 的符号已删且仍不在；HX-183 引用的是已删的 HX-156；HX-127 没有写提交号，HX-177 是字符串常量。
- 命令的限度：`population.md` 的行引用附加的行时，不跟过去看（原有输出不许变）；所引的那些附加行自己的声明都没有变。按行号清单运行时，清单里有没标记的行会出错退出，改动之前就是这样。

`population-additions.md` 末尾关于 HX-230 编号的一句已改，写明说的是第 53 圈那一步。

## 5. 查出的问题

没有「应当关闭」的行，没有新的产品缺陷。

## 6. 核对

| 项 | 命令（仓库根） | 结果 |
|---|---|---|
| 恰好变本步的行，位置都对得上 | `bash docs/write-surface-closure/evidence/cycle-55/lane-d-r3/check.sh 4dd5e777` | 20 行，位置 331 个，错误 0。没改的话里，位置所指的那一行文字与所在的声明同上次裁定时相同；改过的话里的位置逐个列出 |
| 重新生成 | `bash docs/write-surface-closure/evidence/cycle-30/regen.sh WORKTREE <目录>` | 再生成一次相同，违例 0 |
| 沿用判定 | `carry_segments.py`，本步的行；改前 `carry-before.txt`，改后 `carry-after.txt` | 改前 20 行重裁，改后 20 行沿用。这是按行号清单运行的；不给清单时命令以 `bases.tsv` 里的旧提交为准，这些行在那里仍报重裁，改动前后相同 |
| 已裁各行的位置 | `python3 -B docs/write-surface-closure/evidence/cycle-54/lane-a/population/positions.py` | 220 行，错误 0 |

HX-058 与 HX-085 有两段，标记之前的一段是 `0a81e35` 的位置，没有动；`check.sh` 要求它逐字相同，只核对标记之后。

## 7. 没有验证的

- P1、P2 与 `b3` 的探针没有在 `36265844` 上重跑；依据里引用它们的话照旧。
- HX-062、HX-073、HX-079 引用的 `consumers.txt` 没有重跑；「唯一」是在接口文件里检索得出的。
- 探针只跑了 native。

## 8. 下一步

从附加文件的 HX-132 起：HX-132 至 HX-139、HX-203、HX-174。
