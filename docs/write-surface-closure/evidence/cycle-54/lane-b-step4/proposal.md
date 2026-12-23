# 工作者提案（第 54 圈 B 路，M-06 第 (4) 步）

本文件是改动与验证的索引。`E/` 指本目录。起点 `a816f3d`。产品代码没有改。逐组的处置与理由只在 `test-changes.md`「M-06 第 (4) 步」，本文件不写。

| 提交 | 内容 |
|---|---|
| `ce96a67` | 5 个测试文件的改写 |
| 其后的提交 | 登记、证据、提案；不改 `src/` |

## 1. 裁定

- 5 个单元，17 个判断：M6-01（3）、M6-05（2）、M6-06（3）、M6-07（5）、M6-11（4）。处置：迁到交互派发 6，留在测试支撑入口 11。没有超过 20，5 个单元都做完。
- `class2-units-open` 9 → **4**（M6-02、M6-03、M6-04、M6-28）。
- 直写方法的调用只剩 20 处，在 `src/async_computations/v21_bt_hooks_and_atomic_baseline_test.mbt`（18）与 `src/v21_batch_create_and_facade_test.mbt`（2），由编译器数出（`E/m06/population.txt`）。
- 改写后的断言仍有判别力：U1–U7 都使改写的断言失败或中止（`E/m06/variants.txt`、`variants-split.txt`）。

## 2. 失去测试的规则

七个直写方法的方法体逐条去掉一条规则，共 60 个变体（`E/m06/methods.json`），在 `ce96a67` 与 `0ce7c06` 上各跑一次，只跑调用这些方法的测试文件：方法体只有它们执行得到。逐条列在 `test-changes.md`，按失去它的那一步放。

| | 变体数 | |
|---|---|---|
| 两个提交上都被抓到 | 8 | 靠第 (5) 步的单元 |
| `0ce7c06` 上被抓到，现在没有 | 11 | 第 (1) 步 DU4、DU7；第 (2) 步 DK8（已登记为 G1）；第 (3) 步 DU1、DU8（已登记）；**本步 6 个**：`create_fact`、`update_fact`、`update_relation` 的写引起计算（DC2、DU2、DR2），`create_fact`、`create_facts_batch` 建的行有初始状态（DC8、DB8），`update_relation` 的派生列守卫（DR1） |
| `0ce7c06` 上就没有测试 | 41 | 与 M-06 的裁定无关 |

- 第 (1) 步漏登记的除了任务里说的 DU4，还有 DU7（登记了审计回调时，`update_fact` 取完整的旧记录），两条都补进那一步的「缺口」。它们由同一个旧单元 M6-25 抓到。
- 七条派生列守卫现在都没有测试。本步失去的 DR1 是最后一条，与第 (3) 步验收的预计相同。

## 3. 第 (5) 步的判断数与删除清单（只列，没有做）

### 判断数：15

四个单元都读过基线全文与现在的全文。

| 单元 | 判断数 | 各组 |
|---|---|---|
| M6-02 `run_bt_direct_hooks_suite` | 5 | 直写触发 outbox、外部过程、定时器与脱敏后的提交后通知；提交后通知的操作号等于事务名（只有直写的变更这样通知，派发用自己的事件号）；直写与失败的派发混用；外层回滚不留任何行；播种 |
| M6-03 `run_bt_with_savepoint_suite` | 4 | 保存点之外与成功的保存点里的写留下；回滚的保存点里的写不留下；回滚之后的更新取到的旧值与变更列；播种 |
| M6-04 同一文件的测试块 | 1 | 改名（D-14） |
| M6-28 `run_batch_create_full_stack` | 5 | 测试支撑入口的批量建行与空批；事务里批量建行；回滚的保存点里批量建行；违反 `CheckConstraint` 整批回滚；播种 |

- 同一文件另一个测试块「BusinessTransactionScope direct writes trigger …」（现 1234 行）是 M6-02 的外壳，名字也在说直写，不在单元表里；它随 M6-02 改名，列在单元之外的改动里，不计判断。
- M6-03 有一条断言会变：`dispatch_results` 现在是 0 条，留下的写改为派发之后就有结果了，要改成「没有回滚掉的那一次」。

### 删除清单

照这份清单在副本里删过一遍（`E/step5/trial.patch`，用 `git apply -p2`）：5 个产品文件，加 9 行、减 641 行。`moon check` 在 js 与 native 上都只报 20 处错误，就是第 1 节那 20 处调用；产品代码与 `src/runtime` 的白盒测试没有别的使用者。没有跑测试。

| 文件 | 删除 |
|---|---|
| `src/runtime/business_transaction.mbt` | 七个直写方法连同文档注释 |
| 同上 | `BusinessTransactionScope` 的私有字段 `direct_events`、`tx_baseline_snapshots`、`tx_started_at_ms` 与它们的初始化 |
| 同上 | `with_savepoint` 里三者中前两者的保存、截断、恢复，与从直写变更收集密值的一段；文档注释里「direct-write events」「baseline snapshots」两处 |
| 同上 | `run_in_business_transaction` 里提交时的第 1 阶段一波与随后的 `before_commit`；报错分支里收集与清空；提交之后以事务名调用 `after_commit` 的一段；取出时的 `drained_direct`、`drained_secrets` |
| `src/runtime/atomic_baseline.mbt` | `clone_tx_baseline_snapshots`、`restore_tx_baseline_snapshots`。其余函数 `ActionWriteContext` 还在用 |
| `src/runtime/controller.mbt` | `run_phase1_hooks_and_propagate_once` 的参数 `insert_clock_ms` |
| `src/runtime/scheduler.mbt` | `Scheduler::propagate_with_insert_clock`，方法体并回 `propagate_with_async_hooks` |
| `src/runtime/protocol.mbt` | `ComputationContext.insert_clock_ms` 与两个构造函数的同名参数，四处使用改为 `now_ms`：删掉直写之后它总等于 `now_ms` |
| `src/runtime/pkg.generated.mbti` | 七行，由 `moon info` 得出 |

- **`direct_secret_values` 不能删。** 第 (3) 步的预期把它列为失去写者的状态，这是错的：`find_records`、`find_one`、`find_page`、`find_relations`、`lock_records` 都把读到的密值放进去，保存点报错、事务报错与审计三处读它。它只是名字不再合适，建议改名（例如 `read_secret_values`）。
- **失去一处调用、但不能删的助手**，逐个查过产品代码里还有没有调用：`Controller::notify_before_commit_in_tx`（公开）在 `src/async_computations` 还有两处；`truncate_array`、`merge_tx_baseline_snapshots_into_events`、`clear_tx_baselines_for_deleted_events`、`has_tx_baseline_for_entity` 都还有。编译器不报没有使用者的公开函数，所以这一条靠搜索。
- 描述直写的测试名与注释：上面两个测试块的名字，`src/v21_batch_create_and_facade_test.mbt` 的文件头（1–7 行）与 226 行的小节注释，`v21_bt_hooks_and_atomic_baseline_test.mbt` 235、251、340、368、381、1057、1066 行的注释。
- `population.md` 里随之失效的行：TR-102 至 TR-108（565–571 行），调用点 1016、1027、1052、1068、1080、1088、1092 行与 1444–1450 行。TR-100、TR-101、TR-111 只是行号变。HX-085、HX-086 的前提「TR-102–TR-108 删除」届时成立。
- 删除之后，同一事务里各次写的 `NowMs` 都取各自派发的时刻，不再有「取事务开始的时刻」这条规则。

**本步没有使 `population.md` 的任何调用点失效**：产品代码没有改。

## 4. 验证

| 命令 | 结果 |
|---|---|
| `moon test`，native 与 js，改动的 5 个测试文件 | 各 30 / 30 |
| `variants.py . ce96a67 <暂存> E/m06/variants.json --trees 2`，与 `variants-split.json` | 见第 1 节 |
| `run_methods.py . <提交> <暂存> E/m06/methods.json` | 见第 2 节。`methods-end.txt`（`ce96a67`）、`methods-0ce7c06.txt`、`methods-a816f3d.txt`（只跑本步失去的 6 个，起点上都被抓到）、`methods-29a0dd0.txt`（第 (1) 步的提交，DU4、DU7 都已没有测试抓到）。DU7 在 `0ce7c06` 上使测试进程中止，另用 js 单独跑一次，停在审计测试取旧记录的一行 |
| 改名七个定义后 `moon check --target js`，直到没有报错 | 20 处调用（`E/m06/population.txt`） |
| `rev_compare.py` 与 `class_b.py`，本步 5 个文件，在 `ce96a67` 上 | 29 段差异，都在本步各表的行范围里（`E/m06/class-b.txt`、`rev-compare.txt`）；逐段读过，没有与被删写面无关的改动 |
| `bash scripts/ci.sh`，定稿之后一次 在 `564fd8d` 上：退出码 0，92 / 1174 / 1141，之后工作区干净（`E/ci.txt`）；其后只改 `docs/` |

- `rev-compare.txt` 末尾的 `unknown: 1` 是 C2-45（`src/runtime/async_hook_test.mbt`），它的测试块在第 (2) 步改了名；第 (3) 步的输出里是同一个。
- 以前各步的变体清单没有重跑。`evidence/` 里提到这 5 个文件的变体结果只有三处：直写方法的（第 (3) 步的 `methods.json` 与它验收的 `guards.json`），由本步的 60 个取代；M-05 第二批的自查（第 46 圈，测试支撑入口去掉守卫等），涉及的是 C2-18、C2-27、C2-29、C2-30，本步没有改这四个单元；设计期 d3 对一条已否决规则的试验，不是要保持的清单。

## 5. 要登记账本的内容

1. `class2-units-open` = 4；测试数不变，92 / 1174 / 1141。
2. 第 (5) 步的判断数 15 与删除清单，见第 3 节；`direct_secret_values` 留下。
3. 直写方法失去测试的规则，本步 6 条，另补第 (1) 步 2 条（DU4、DU7），都在 `test-changes.md`。**N-130 (3) 的条件不变**：其中 DR1 是写权限上的守卫，至此七条守卫都没有测试，所以第 (5) 步之前谁改这七个方法或它们经过的传播代码，都要先补测试；七个方法若不在 M-06 删除，七条守卫的测试是完成条件。
4. **「不涉及写权限」**：本步没有这样的登记项。
