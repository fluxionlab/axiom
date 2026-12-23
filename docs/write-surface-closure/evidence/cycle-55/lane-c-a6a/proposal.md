# 第 55 圈 C 路提案：M-04 第 (8) 步 A6 第一部分，交验 16 行，跳过 2 行

各行的归类、处置与依据只在 `population.md` 里，本文件不写。路径相对本目录，另注明的除外。

## 1. 范围与提交

- 派发 18 行，交验 16 行，用满 12 个判断；跳过 HX-121、HX-123（第 3 节）。没有停下的行。
- 源码：`8efac751`。没有改 `src/` 与测试，没有跑测试，没有用探针。起点 `1b0c51a4`，步提交 `7fa70ef5`。
- 批的输入文件：`docs/write-surface-closure/evidence/cycle-6/derive/classified.d/c55-a6a.py`。`classified.py` 按目录装载，放进目录即登记，没有另外的清单要改。
- `population-additions.md` 没有本批的行，没有变。

## 2. 判断的分组

| 判断 | 行 | 说明 |
|---|---|---|
| 1 | TR-088、TR-089 | 孪生：包装的事务连接的两个转发方法，只差位置 |
| 2 | TR-090、TR-091 | 孪生：包装的 driver 的两个转发方法，只差位置 |
| 3 | TR-086 | 生成差异 |
| 4 | TR-087 | 核对批准。与 TR-086 共用模拟一段的文字，进入模拟的条件与本行另开的事务不同，不按孪生计 |
| 5 | TR-092 | 存清单 |
| 6 | TR-094 | 丢弃没有完成的一次运行 |
| 7 | TR-095 | 建基线 |
| 8 | TR-096 | 建库入口 |
| 9 | TR-097 | 建库钩子的实现 |
| 10 | HX-122 | Lookup 的 handle |
| 11 | HX-078 | 就地重裁：复核上文留到 M-04 末的一句。写在输入文件的 `AGAIN` 里，原文字保留，新的一段接在后面 |
| 12 | HX-062、HX-073、HX-079 | 孪生：开放 trait 的建库钩子方法，只差声明与内核调用处的位置 |

## 3. 跳过的行

**HX-121 `CustomHandle::new`、HX-123 `RealDictionaryHandle::new`，等 N-177 (5)。** 这两种 handle 把 `ComputationContext` 交给应用的回调（`facts.txt` 第 6 节），经它们做的写要看这个上下文能用到什么时候。期限落地之后裁，那时两行很可能要引到改过的声明。

同一批里 HX-122 没有跳过：Lookup 不收应用的回调（`src/computations/lookup.mbt:476`），上下文不经它到应用手里。

## 4. 有疑问的行

1. **TR-086、TR-087 没有等 TR-093。** 三行共用重算的函数。前两行只在模拟里用它们，模拟的事务不提交，所以依据不必逐个写出那些函数的写集，只写回滚撤销不掉的几样。
   - 需要验收者独立核对的是「撤销不掉的有哪几样」。我的来源是 `reached.txt` 里 `simulate_cascade_deletion_scope_inner` 一段，加上 `population.md` 第 1 节 (xiii) 列出的非 DML 对象。
   - `reached.py` 按名字求闭包，只看 `src/migration`，出了这个包的带能力调用只列名字。
   - 模拟里也造 `ComputationContext`（`src/migration/recompute_executor.mbt:4069`），交给计算的回调。依据没有引这一处：经它发的语句在同一个事务里，事务结束之后自带的驱动拒绝（例如 `src/driver/sqlite_native.mbt:309`）。N-177 (5) 落地后，这两行照例用命令比对。
2. **TR-088 至 TR-091 的 driver 有两种来源。** 已锁定的 HX-050、HX-051 只写了应用自己的一种。应用也可以把建库钩子里收到的内核 driver 包起来，所以这四行两种都写了。HX-050、HX-051 的归类不受影响，文字没有动。
3. **HX-062、HX-073、HX-078、HX-079 附录 H 的裁定步仍是「M-04 末」，规则 L4。** 规则读 `storage-consumers.tsv`，它取自 `de04ad1`，还列着已加能力参数的五个函数。`8efac751` 上重跑只剩 TR-071 一个（`consumers.txt`）。我没有改这份派生输入，它不在本次范围里。

## 5. 核对

命令在仓库根目录运行，输出摘要在 `checks.txt`。

| 项 | 命令 | 结果 |
|---|---|---|
| 重新生成 | `bash docs/write-surface-closure/evidence/cycle-30/regen.sh WORKTREE <暂存目录>` | 逐字节相同，违例 0 |
| 位置 | `python3 -B docs/write-surface-closure/evidence/cycle-54/lane-a/population/positions.py` | 73 行，错误 0；本批的位置逐处看过 |
| 只改了本批的行 | `../lane-a-acceptor/scripts/changed_rows.py 1b0c51a4 7fa70ef5 <16 行，逗号分隔>` | 退出 0 |
| 迁移各行到达的语句、事务、带能力的调用与处理器 | `python3 -B docs/write-surface-closure/evidence/cycle-55/lane-c-a6a/reached.py 8efac751` | `reached.txt` |
| 钩子调用处、包装的构造、能力参数、Lookup 的输出、回滚撤销不掉的 | `bash docs/write-surface-closure/evidence/cycle-55/lane-c-a6a/facts.sh 8efac751` | `facts.txt` |
| 收 `ERStorage` 而不带能力的公开函数 | `../../cycle-32/consumers.py 8efac751` 的副本，去掉写 `storage-consumers.tsv` 的两行 | `consumers.txt` |
| 未裁行数 | `unadjudicated.py` 的副本，位置标记改认 `9b829e7` 与 `8efac75` | 299，起点上 315 |

依据没有引别的提交上的命令输出，所以没有跑 `cited_decls.py`。

## 6. 要登记的

都只读了码，没有用探针试，也没有改代码。都不改变本批的写集。

1. **生成差异与核对批准会在大对象存储里留下没有人引用的载荷。** 两个函数的文档都说不改数据库，对表成立；但模拟重算时，超过长度的列值先 `put` 进存储（`src/storage/blob_store.mbt:574`、`:597`），回滚不删它。写事务中途失败也有同样的结果，所以不是迁移独有的。自带的存储按内容定地址，重复执行不会越积越多；应用自己的存储不一定。建议并入 OOS-12 一类登记，或在升级说明里写一句；是否算缺陷请主 agent 定。
2. **`storage-consumers.tsv` 过时。** 见第 4 节第 3 点。裁 HX-001、HX-080、HX-081 之前重跑一次，附录 H 的裁定步才会跟着变。
3. **`../../cycle-54/lane-a/population/m4.txt` 仍是 `4219524`**（N-187 (1) 已记）。本批与 A4a 的位置取自两个不同的提交，原脚本只认一个；最后一次比对之前要么统一重核，要么让标记认多个提交。

## 7. 偏离

没有。没有用 SendMessage 提问。顾问工具按规定的时点调用了一次，超时没有返回，没有再调：本批没有经过顾问审阅，验收时请多看第 4 节第 1 点。
