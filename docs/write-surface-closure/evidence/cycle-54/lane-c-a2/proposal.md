# 第 54 圈 C 路提案：M-04 第 (8) 步 A2

本文不写逐行的归类、处置与依据；它们只在 `population.md` 里。路径相对本目录，另注明的除外。

## 1. 范围与提交

- 范围：`../lane-a/population/batches.tsv` 中 A2 的 26 行。源码 `978c3e8`，本路没有改 `src/` 与测试，没有跑测试。
- 步提交：`2d87783`、`34aa84e`、`0ccc437`。以最后一个的内容为准：前两个里有几行的裁定后来撤回，验收者不要读它们的改动内容。
- 结果：裁定 11 行；停下 15 行，等 N-148。

## 2. 裁定的行与判断数

8 个判断。孪生行（只差符号名、位置与由命令给出的事实）合计一个，其余每行一个：

| 判断 | 行 |
|---|---|
| 1 | TR-018、TR-019 |
| 2 | TR-028、TR-029 |
| 3 | TR-030 |
| 4 | TR-033 |
| 5 | TR-034、TR-042 |
| 6 | TR-036 |
| 7 | TR-040 |
| 8 | TR-041 |

## 3. 等 N-148 的行

不计入判断数，修复接受之后另派。`population.md` 里仍是未归类。逐行的原因在最后的回复里。

TR-015、TR-017、TR-022、TR-023、TR-024、TR-025、TR-026、TR-027、TR-031、TR-035、TR-037、TR-038、TR-039、TR-122、TR-123。

## 4. 有疑问的行

TR-018、TR-019、TR-036。见最后的回复。

## 5. 核对

| 项 | 命令（仓库根目录） | 结果 |
|---|---|---|
| 重新生成 | `bash docs/write-surface-closure/evidence/cycle-30/regen.sh WORKTREE <暂存目录>` | 逐字节相同，违例 0 |
| 位置 | `python3 -B docs/write-surface-closure/evidence/cycle-54/lane-a/population/positions.py` | 17 行（本批 11，校准 6），错误 0 |
| A1、A2 互引 | `../lane-a-acceptor/scripts/cite_check.py`，两个方向 | 都是 0。本路的检出里 A1 还没有依据，这个 0 只说明 A2 没有引 A1；合并前要再跑 |
| 引到的声明 | `python3 -B docs/write-surface-closure/evidence/cycle-54/lane-c-a2/cited_decls.py A2 a71651b` | 43 处，在 `a71651b` 上文字都相同；输出 `cited-a71651b.txt` |
| 谁读引擎所持的 schema | `python3 -B docs/write-surface-closure/evidence/cycle-54/lane-c-a2/schema_reads.py 978c3e8` | 裁定的 11 行 0 处，对照 `fail_outbox` 2 处；输出 `schema-reads.txt` |

`cited_decls.py` 的第二个参数换成以后的提交，就是 `M4` 定下之后的那次核对。它按整段声明比较，声明里任何一处改动都会报出。首步的派生输出取自 `a71651b`，上表「引到的声明」一项就是对它们的核对。它只跟随写成 `文件:行` 的位置，依据里只按名字提到的声明不在内。

## 6. 要登记的

1. **N-148 的修复范围要包括 `OutboxEngine::fail_outbox`。** 它按引擎所持的 schema 找出目标记录的机密列，再从错误文本里抹去（`src/async_computations/outbox.mbt:3417`、`:3425`，在 `978c3e8` 上）。它只收 driver，不收控制器；`ManagedWorker` 也会用应用交给它、不一定接到过控制器上的引擎（`src/async_computations/managed_worker.mbt:353`）。所以只在 `attach` 或建库时核对，盖不住这一处。两份 schema 的机密注解不同时，预期看到机密明文进 `last_error`。读码得出，没有用探针试。
2. 两个清理方法在核对完状态清单之后又读一次清单（`src/async_computations/outbox.mbt:3745`、`src/async_computations/scheduled_trigger.mbt:5093`），中间调了应用可以实现的 driver 的 `dialect`，前一个还调时钟。它们在这时改清单，就能删掉没有到终态的条目。与 OOS-39 同类。读码得出，没有用探针试。
3. `../lane-a/population/unadjudicated.py` 里 `M4` 写死为 `a71651b`，`M4` 移动之后要改。本路没有动它。

## 7. 偏离

1. 26 行只裁了 11 行，原因见第 3 节。
2. 等探针结果期间起过两次 `sleep`，超过前台时限后转到后台；已按进程号停掉，没有留下。
3. 顾问工具在产出与记录写完之后、最后一次提交之前调用了一次；它的意见落在第三个步提交与本文里。
