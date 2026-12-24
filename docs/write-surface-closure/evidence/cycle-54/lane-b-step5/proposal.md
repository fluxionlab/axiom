# 工作者提案（第 54 圈 B 路，M-06 第 (5) 步）

本文件是改动与验证的索引。`E/` 指本目录。起点 `ed1c0ac`。逐组的处置与理由只在 `test-changes.md`「M-06 第 (5) 步」，机密值一组的事实只在台账 `docs/escaped-defects/2026-12-23-secret-values-known-in-a-business-transaction.md`，本文件不重复。

| 组 | 提交 | 内容 |
|---|---|---|
| 甲：裁定与删除 | `8adf0d1` | 4 个单元的改写；删除七个直写方法与失去写者的状态 |
| 乙：机密值 | `dfa9e17` | 红测试（缺口 1） |
| | `31b49d1` | 修复；测试改为逐格的矩阵（两种来历），新文件取代上一提交的 |
| | `c55b5f8`、`ae42a46` | 只加测试：派发自己的准入条件读到的值；只读 `Get` 的 `after_dispatch` 返回值 |
| 甲的补充测试 | `53fc18c`、`31d5af4` | 只加测试：删除时改过的函数里原来没有测试的规则 |
| 登记 | 其后的提交 | 裁定、台账、证据、提案；不改 `src/` |

两组可以分开锁定：乙的修复只在 `business_transaction.mbt` 的机密名单与 `Controller::execute_readonly_get_dispatch`，不涉及甲的测试文件。

## 1. 裁定

- 4 个单元，16 个判断：M6-02（5）、M6-03（4）、M6-04（1）、M6-28（6）。处置：迁到交互派发 8，留在测试支撑入口 6，随写面删除 1，改名 1。
- `class2-units-open` 4 → **0**。
- 删掉的断言只有一条：提交后通知的操作号等于事务名。

## 2. 删除

- `BusinessTransactionScope` 的 `create_fact`、`create_facts_batch`、`update_fact`、`delete_fact`、`create_relation`、`update_relation`、`delete_relation`。`src/runtime/pkg.generated.mbti` 与 `ed1c0ac` 比恰少这七行，没有别的变化。
- 随之删除的状态见 `test-changes.md`。与第 (4) 步的清单相比：
  - `Scheduler::propagate_with_insert_clock` 的方法体并回 `propagate_with_async_hooks`；
  - `direct_secret_values` 留下，乙组把它改名为 `known_secret_values`。
- 检索（`src/`）：`direct_events`、`tx_started_at_ms`、`insert_clock_ms`、`propagate_with_insert_clock` 无命中；`tx_baseline_snapshots` 在 `business_transaction.mbt` 无命中；`BusinessTransactionScope::(create|update|delete)_` 无命中。
- `BusinessTransactionScope` 还会写数据库的公开方法只有 `dispatch`、`dispatch_internal`（同一条路）、嵌套的 `run_in_business_transaction` 与 `with_savepoint`（本身不写基础事实），以及 `rerun_post_commit`、`rerun_create_mutation_side_effects`（重跑提交后处理，不写基础事实）。

## 3. 机密值（乙组）

性质：事务体、保存点与事务自身的报错交给调用方时，凡内核在本事务里登记过的机密值都已脱敏。沿同一性质查出、与原两处一起修的：

1. 后一次派发自己的错误只按它自己的名单清洗；
2. 提交之后各出口用的是各次派发的副本；
3. 只读 `Get` 另收一份名单，条件读到的值没有交给派发。

行为上的变化，都是脱敏变多：`post_commit` 处理器成功返回的 JSON，也按整个事务的名单脱敏。

**没有修、只登记的一处**：`aggregate` 按机密列分组或取它的最大值时，返回值里就是机密值，任何入口（事务、`Controller`、处理器、准入条件）都不登记它。只读了代码，没有写测试。

## 4. 变体

两份清单，都由 `E/variants/make_variants.py` 生成，用 `variants.py` 在 native 上跑，2 棵树。`own.txt`、`again.txt` 在 `53fc18c` 上，`own2.txt`、`again2.txt` 在 `31d5af4` 上；第一次未跑完的 `own-part1.txt` 在 `31b49d1` 上。两份 json 在第一次运行之后重新生成过：S-1 换了写法，H2 加了优先跑的文件，A7、S9 去掉本步删除的字段；其余各条的改法没有变。

**本步的（`own.json`，51 个）。** 改动点都在本步改过的声明里。45 个有测试抓到，其中 2 个（T5、H1）在 native 上使测试进程中止，另在 js 上逐个文件跑过，都有断言失败（`E/variants/lines.txt`）。靠补测试才抓到的：K5、K11（`c55b5f8`、`ae42a46`），T3、T4、S-2 遥测、S-3、S-4、D3、K14、K15 的抓到者是 `53fc18c` 的新文件，H2（第 1 阶段一波里计算写下的行不记入派发的结果）是 `31d5af4` 的一条断言。S-1 第一次编译不过，改写变体之后重跑（`own2.txt`）。余下 6 个没有测试抓到：

| 变体 | 为什么 |
|---|---|
| K7 审计回调的报错只按事件里的机密值清洗 | 等价：同一个错误离开事务时按同一份名单再清洗一次（K6 守） |
| K10b 只读 `Get` 的内层不清洗错误 | 等价：两个调用方都再清洗一次 |
| D2 派发失败时，事务一侧不通知钩子 | 除次数外等价：派发内部已经通知过一次，所以现在每次失败的派发通知两次。事务一侧的一次只在放开保存点失败时才是唯一的 |
| H3、H4 第 1 阶段不按「需要完整旧记录」的表取旧记录 | 没有那张表时一律取完整的旧记录，只多不少。唯一的例外是登记了审计回调时，钩子用 `PlanDriven` 明确要求精简的旧记录；这条规则本步没有改；在 `ed1c0ac` 上跑同样两个变体，也没有测试抓到（`E/variants/start.txt`） |
| P1 传播一律从第一级开始 | 只在接受异步返回时起点不是 0。本步只把两个函数并成一个，没有改这条规则；在 `ed1c0ac` 上同样没有测试抓到 |

**以前各步的（`again.json`，57 个）。** 从 `evidence/` 的清单里取出改动点落在本步改过的声明里的。54 个有测试抓到，其中 4 个（O2、A4、S1、W8）在 native 上使测试进程中止：S1、W8 在 js 上有断言失败，O2、A4 停在测试里取那个应有的值的 `unwrap`（`E/variants/lines.txt`）。A7、S9 的原文用了本步删除的字段，第一次编译不过，换成同一规则的等价写法后重跑（`again2.txt`）。没有抓到的 3 个都是以前登记过的：F1（派发要更严的隔离级别时，事务拒绝它；H-3，不在本步）、m50 C（自己写的事件丢掉关系的键）、m50 D（自动建的宿主事件没有取副本）。没有一个是只靠墙钟断言或 `v2_hierarchy_retention_audit_test.mbt:395` 抓到的，两份清单都查过。

## 5. `population.md` 里随之失效的行

行号是 `ed1c0ac` 上的。

| 行 | 内容 | 变化 |
|---|---|---|
| 565–571 | TR-102 至 TR-108 | 方法已删除 |
| 1018、1029、1054、1070、1082、1090、1094 | 上述方法的调用点 | 已删除 |
| 1446–1452 | 同上，接口文件里的行 | 已删除 |
| 1829–1835 | 逐项表 | 对象已删除 |
| 783、784 | SC-016、SC-017 | 名字里的 `Scheduler::propagate_with_insert_clock` 已并回 `propagate_with_async_hooks` |
| 721、722、943、1980、1981 | HX-085、HX-086 | 前提「TR-102 至 TR-108 删除」成立；接口文件行号变 |
| 563、564、574、1444、1445 | TR-100、TR-101、TR-111 | 只有行号变 |
| 179 及引用它的命令 | `Cap::mint()` 的非测试调用点 | `business_transaction.mbt` 少 5 处；`controller.mbt` 多 1 处，在 `run_phase1_hooks_and_propagate_once`，因为它改为直接调用带能力参数的 `propagate_with_async_hooks`。`mint` 的总数因此少 4 |

## 6. 验证

| 命令 | 结果 |
|---|---|
| `moon check --deny-warn`，native 与 js | 通过 |
| `moon test`，native 与 js，改动的 5 个测试文件 | 6 / 6（本步裁定的两个文件），30 / 30（`now_ms_default_insert_paths_test.mbt`），4 / 4（两个新文件） |
| `escape-proof.sh --target native\|js src/runtime <ref> 'known secret values*'` | `dfa9e17` 红，44 格；`c55b5f8` 绿（`E/secrets/`） |
| 同一测试改编后在 `e225a67` 上 | 逐格写在台账（`E/secrets/baseline-*`） |
| `rev_compare.py` 与 `class_b.py`，改动的三个原有文件 | 裁定的两个文件 61 段，46 段在本步的表里，15 段由 M-01、M-05 登记；第三个文件 39 段，本步只加一条断言，其中基线 365 一段不在 M-06 的表里，第 (2) 步验收时就是这样（`E/class-b.txt`、`E/rev-compare.txt`） |
| `bash scripts/ci.sh`，在 `a0db344` 上跑了四次 | 第四次退出码 0，92 / 1211 / 1178，之后工作区干净。前三次退出码 2，都只在 js 一段有失败，见下（`E/ci.txt`） |

**前三次 `ci.sh` 的失败**，都在本步没有改过的测试文件里，提交相同：

- 第二、三次：3 块与 17 块，都是连不上隔离 PostgreSQL（`connect ETIMEDOUT 127.0.0.1:55439`，或 `ConnectionFailed`）。第二次的 3 块随后单独重跑都通过；第三次的 17 块没有单独重跑，第四次全量里都通过。第四次运行中每 4 秒看一次连接，也有几次二十多个连接停在 `SYN_SENT`，所以这是连接这一层的停顿，没有查到更深的原因。
- 第一次：1 块，`src/async_computations/async_concurrency_and_retry_test.mbt:1596`，断言两次异步返回相撞、可串行化的处理至少执行三次。单独重跑 5 次都通过；24 个占满处理器的进程陪跑，`ed1c0ac` 与 `a0db344` 各 25 次，也都通过。它的会合点只等 500 毫秒：在 `ed1c0ac` 上让其中一次返回迟到 900 毫秒，同一条断言同样失败。所以它对停顿敏感，与本步的改动无关；那一次运行里具体是什么停顿，没有证据，推测与上一条相同。没有改这个测试。

`rev-compare.txt` 末尾的 `unknown: 1` 与前几步相同，是 C2-45。

## 7. 要登记账本的内容

1. **公开接口**：`src/runtime/pkg.generated.mbti` 少七行，即第 2 节的七个方法；没有新增或改动。
2. `class2-units-open` = 0；判断数 16；测试数 92 / 1207 / 1174 → 92 / 1211 / 1178：两个新文件各 2 块，没有减少。native 的起点是在 `ed1c0ac` 上量到的（`E/variants/start.txt` 的全量 1207；`own-part1.txt` 在 `31b49d1` 上是 1209）；js 的起点由现数减 4 得出，`git diff ed1c0ac HEAD -- src` 里测试名恰好加 4、改名 2、没有删除。
3. **条件了结**：N-120 (1)、N-125 (1)、N-126 (1)、N-130 (3)、N-144 (2) 都以「删除七个直写方法」为期限或条件，现已删除；直写方法失去测试的规则、七条派生列守卫都不再有对象。
4. **规则不再存在**：同一事务里各次写的 `NowMs` 都取各自派发的时刻，没有「取事务开始的时刻」。
5. **机密值**：两处缺口与沿途查出的三处已修，台账一条，`tier: full`，修复提交 `31b49d1`。缺口 2 在 `e225a67` 上就有；删除直写使原来有保护的写法失去保护，直到修复。同机制台账至此 14 条，按缺陷协议第 5 节要在 PR 描述里点出。
6. **待定**：`aggregate` 交出的机密值不登记，见第 3 节末。它不在本步的性质之内（内核没有登记过），请主 agent 定是否另立一步。它涉及的是读，不是写权限；没有试过任何情形，只读了代码。
7. **对停顿敏感的测试**：`async_concurrency_and_retry_test.mbt` 的会合点只等 500 毫秒，见第 6 节。请主 agent 定是否另行处理。
8. **已裁定的单元 M6-16 多了一条断言**（`31d5af4`）：第 1 阶段一波里计算写下的行也在派发的结果里。原有断言没有动。
9. **失败的派发通知钩子两次**：派发内部一次，事务一侧一次（变体 D2）。本步之前就是这样，没有改。
10. `Cap::mint()` 的调用点变化，见第 5 节。
11. 可以简化而没有做的：`execute_readonly_get_dispatch` 内层对错误的清洗与两个调用方的重复，去掉它没有测试会失败（变体 K10b）。它不影响结果，没有删。
