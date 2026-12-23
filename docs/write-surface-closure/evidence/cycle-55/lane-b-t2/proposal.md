# 第 55 圈 B 路提案：M-04 第 (8) 步，重裁更早的里程碑里锁定、引到的声明变过的行，第二步（账本 N-218 (5)、N-236、N-247 (2)、N-257）

## 1. 范围

- 派发的 21 行全部重裁：HX-002、HX-042、HX-044 至 HX-051、HX-056、HX-057、HX-063 至 HX-065、HX-071、HX-072、HX-075、HX-120、HX-124、SN-007。另改了 N-257 点名的 TR-101 与 TR-164。没有留给下一步的行。
- 9 个判断，在 20 行；其余 3 行（HX-002、HX-120、HX-124）没有话被判为不成立。归类与处置都没有变。
- 源码：M4 = `3292a25a`。没有改 `src/`、测试、附录 H 与 `disposition.py`。
- 提交：`deb236b7` 是第一个提交，只删（TR-001、TR-113、TR-128、TR-129 五处）；`a6369788` 是输入、`population.md`、核对命令与探针；`e9b097bc` 是记录；其后一次提交是顾问答复之后的修改。

输入文件是 `classified.d/c55-t6.py`，不是派发写的 `c55-t2.py`：输入按文件名的次序生效，`c55-t5.py` 在 `c55-t1.py` 之后也裁了 TR-101，名为 t2 就会排在它前面。

21 行原来有的带两段、三段依据，各取自不同的提交。现在每行只有一段，全部取自 3292a25a，都不引第 1 节 (viii) 的编号条件。合并与换位置是机械改动，不计判断；丢了哪些句子、为什么不需要，在 `rows.md` 末段与 `dropped.txt`。TR-101、TR-164 只替换了点名的句子。

## 2. 判断

| 判断 | 行 | 原来的话 | 现在 | 怎样查的 |
|---|---|---|---|---|
| 1 | TR-101 | 尾段擦除所写的记录与列由 schema 的个人数据注解决定 | 同 TR-112 依据中的 (a)(b)(c) | 探针：业务事务里的派发排入擦除，没有个人数据注解的事件行也被删，只删所选主体的 |
| 2 | TR-101 | 经别的人口行做的写，列出的各处 | 漏了尾段擦除里的传播、第一阶段钩子与 `PiiErasureHook`，补上 | 探针：同一次派发里擦除钩子被调一次 |
| 3 | TR-101 | 写哪些对象由被派发交互的声明决定 | 处理器排入的擦除请求所选的主体除外 | 探针：主体 id 由处理器从元数据取，不在声明里 |
| 4 | HX-063 至 HX-065、HX-071、HX-072、HX-075、TR-164 | `before_commit` 收到派发中的事件数组本身；TR-164 没有提 `before_commit` | 内核给每个钩子另做一份，`before_commit` 只在 `notify_before_commit_in_tx` 里被调；留存的三条逐行删除都调它。照派发文字，HX-075 与 TR-164 是同一个判断 | `premises.txt` 第 1 节；探针：第一个钩子清空它收到的数组，第二个钩子仍看到留存删除的 2 行 |
| 5 | 同上六个 HX 行 | 钩子由不带能力参数的三个方法注册 | 另有带 `@kernel.Cap` 的 `register_engine_hook`，由内核自己的三个引擎用 | `premises.txt` 第 2 节 |
| 6 | HX-042、HX-044 至 HX-051 | 内核持有的 driver 只在加闸的 HX-054、HX-055 交出（HX-042、HX-044 至 HX-049）；它不再经不带能力参数的公开符号交出（HX-047）；`inner` 交回的不是内核持有的对象（HX-050）；剩下的只有 OOS-05（HX-051） | 都漏了同一件事：内核在建库时把自己的 driver 经开放 trait 的方法参数交给应用的钩子（HX-062、HX-073、HX-078、HX-079）。HX-047、HX-050、HX-051 写明 driver 的两种来路，归 OOS-05 与 OOS-03；其余六行去掉那一句，归类用不到它 | `premises.txt` 第 3 节；探针：钩子留下 driver，建库之后直接、经包装、经 `inner()` 各开一个事务，各写进一行。HX-050、HX-051 是 N-195 (4) 要求的 |
| 7 | HX-056 | 剩下的写仍是 TR-113 至 TR-121 | 另有两种：排入主体擦除（TR-131、TR-101 自己的写），给到期排空一个改期时刻（TR-038、TR-039 的写） | 逐个读 24 个公开方法；探针（判断 1 的那个）用到排入擦除 |
| 8 | HX-057 | 回调收到的上下文来自派发；`interaction_ctx` 只传给 `run_post_commit_phase` | 另有 `Controller::rerun_post_commit` 一条；它在回调之后不再读这三个对象，所以条件 2 仍成立 | `premises.txt` 第 6、7 节；第一步的探针跑过这条途径 |
| 9 | SN-007 | `ERStorage` 出现的位置，作参数接收它的有 TR-165 至 TR-168 | TR-165 已是私有，TR-167 已不公开；TR-166、TR-168 带 `@kernel.Cap`；`table_map` 已是私有字段 | `premises.txt` 第 10 节 |

计数：同一个原因引起的合计一个。判断 6 里有四句不同的话（HX-042、HX-044 至 HX-049 七行共有的一句，HX-047、HX-050、HX-051 各一句），若每句各计一个，总数是 12，仍不超过上限。

由后来的代码改动造成的：4、5、9。上次裁定时就不成立或没有说全的：1、2、3、6、7、8。

原话不成立的，先问过代码该不该如此（契约 1 C 类）：判断 1 至 3 与 TR-131 是同一个私有函数，N-257 已答；判断 6 的交出就是 OOS-03 登记的；判断 7 的两个方法是动作处理器的公开契约；判断 8 的方法为补跑回调专设。所以都是文字落后于代码，或原文自己不准。

## 3. 有改动而话仍成立的：改动为什么不影响依据里的话

| 改动 | 行 | 为什么不影响 |
|---|---|---|
| 清理改经带能力的 `run_in_retryable_framework_transaction` | HX-002 | 填进 `tx` 的仍是那个事务，仍交给调用方的回调 |
| `ERStorage` 多了 `no_older_state`，`table_map` 改私有 | HX-120 | 大对象存储的绑定没有变；带 `ExternalBlobStore` 而不带能力的公开函数仍是四个（`premises.txt` 第 8 节） |
| `Controller::set_blob_store`、`ERStorage::set_blob_store` 已删 | HX-120 | 绑定更只在构造时 |
| 只读派发多收了密键、密值，处理器的返回值另做一份 | HX-124 | 副本 driver 仍只被读：字段的非测试读取点仍是一处，`read_query.mbt` 对存储仍只调读方法（第 9 节） |
| trait `DatabaseDriver` 的 `commit` 多了说明与检查 | HX-044 至 HX-049 | 签名没有变 |
| 动作的上下文放在借期里 | HX-056 | 构造点仍只有一处，仍在派发事务里 |

## 4. 查出的问题

- **没有「应当关闭」的行，没有新的产品缺陷。**
- **第 1 节 (viii) 的共用条件在 M4 上不成立的句子**。照主 agent 的答复，第 1 节没有动。本步各行已不引它们；引它们的是：

| 条件 | 不成立的句子 | 仍引它的行 |
|---|---|---|
| (viii)-1 | (a) 27 行，六个类型：现在 14 行，`ActionWriteContext` 与 `TestWriter` 各 7 行，其余五个类型的这些方法都已删。(b) 9 行与各位置，`StorageTransactionScope` 已删。(c) 20 个定义。第 4 条「满足的恰是 20 行」：那 20 个方法现在都不在公开面上 | TR-002、TR-003、TR-098、TR-099、TR-102 至 TR-110、TR-133、TR-134、TR-136 至 TR-139；HX-052 提到它 |
| (viii)-2 | (b)「只导入 core 与 debug」：另导入 `internal/kernel`。第 3 条「这些句柄都不来自内核持有的对象」：对 `begin_transaction` 不成立，它的 `Self` 可以是建库钩子收到的内核 driver | HX-043 |
| (viii)-3 | (a) 7 行：现在 5 行（HX-085、HX-086、HX-056、HX-058、TR-111），HX-060、HX-061 已删。(b) 四个类型、25 行：现在三个类型 | HX-058、HX-060、HX-061、HX-085、HX-086 |
| (viii)-4 | (a) 11 行里的位置与 HX-053（公开字段已不在，取代它的是带能力的 HX-127）。(b) `ERStorage` 的字段：`table_map` 已是私有，多了 `no_older_state`；写方法不只 SW-001 至 SW-044，后来补了 HX-183、HX-193（都带能力） | HX-001、HX-053、HX-054、HX-055、HX-080、HX-081 |
| (viii)-6 | (b) `set_blob_store` 的改绑点、闭包与检索的 3 行：两个方法都已删。`read_replica_driver` 一处仍在 | HX-125、HX-126 |
| (viii)-8 | 各位置。(a) 的差集没有在 M4 上重做；SN-007 是逐句读的方法体 | SN-001 至 SN-006 |

  其中 HX-001、HX-080、HX-081 在 D 路手里。(viii)-5、(viii)-7、(viii)-9、(viii)-10 不是本步的行引的，没有核。
- 所引的 TR-167、HX-074 与 HX-207 还没有归类，依据只写编号。

## 5. 核对

| 项 | 命令（仓库根） | 结果 |
|---|---|---|
| 恰好变本步的行与只删的四行；位置都对得上 M4 | `bash docs/write-surface-closure/evidence/cycle-55/lane-b-t2/check.sh e3aeb939` | 23 行与 4 行，位置 314，错误 0；每个位置所指的那一行列在 `checks.txt`，逐个对过 |
| 只删的一步 | `git diff e3aeb939 deb236b7 -- docs/write-surface-closure/population.md` | 四行、五处，与验收者给的原字相同 |
| 重新生成 | `bash docs/write-surface-closure/evidence/cycle-30/regen.sh WORKTREE <目录>` | 再生成一次相同，违例 0 |
| 沿用判定 | `carry_segments.py`，给 23 行的清单；改前 `carry-before.txt`，改后 `carry-after.txt` | 改前 21 行重裁（TR-101、TR-164 已有第 55 圈的标记，不在其中），改后 23 行沿用 |
| 已裁各行的位置 | `python3 -B docs/write-surface-closure/evidence/cycle-54/lane-a/population/positions.py` | 268 行，错误 0 |
| 数全的查询 | `bash docs/write-surface-closure/evidence/cycle-55/lane-b-t2/premises.sh` | `premises.txt` |
| 探针 | `bash docs/write-surface-closure/evidence/cycle-55/lane-b-t2/probe.sh <目录>` | 3 个，都通过（`probe.txt`） |

## 6. 没有验证的

- 探针只跑了 native 与 SQLite。隔离的 PostgreSQL 当时连不上（docker 没有在运行，已告诉主 agent），所以仓库里现成的 `hook_events_changed_test`、`hook_target_changed_test` 与留存的测试没有跑成：它们都要连 PostgreSQL。没有跑 JS，没有跑整包。
- 判断 4 的探针只试了 `before_commit` 一处；另外几处的副本是读码。
- 判断 7 的改期时刻、判断 5 是读码。HX-057 里到期排空的两条路是读码，引的是复评 c32 的探针。
- `$D` 的边表与闭包没有在 M4 上重算；HX-057、HX-124、SN-007 改凭方法体。
- HX-002 的回调能执行语句，引账本 N-189 (4) 的探针，没有重做。
- (viii)-8 (a) 与 (viii)-1 (c) 的命令没有在 M4 上重做。
- 第 32、34 圈的 premises.txt 没有整份重跑。

## 7. 下一步

N-247 (2) 的 41 行两步裁完，没有剩下的。
