# 第 55 圈 A 路提案：M-04 第 (8) 步裁定批 A1，先在 `M4` 上重跑第 (7) 步的派生

本文不写逐行的归类、处置与依据；它们只在 `population.md` 里。`M4` = `4219524`。路径相对 `docs/write-surface-closure/evidence/`，另注明的除外。

## 1. 派生

命令：`P2_LOCK=<全量的锁> bash docs/write-surface-closure/evidence/cycle-54/lane-a/derive-m4.sh 4219524 <暂存目录>`，每一项退出码 0。与 `a71651b` 的比较：`cycle-54/lane-a/derive-diff.sh`，输出与每处差别的原因在 `cycle-54/lane-a/derive-diff.txt`。

| 项 | 在 `4219524` 上 | 与 `a71651b` 的差别 |
|---|---|---|
| P1 | 全部入口 268，到达 405，停在规则上的 32，排除的 23，无闸的写声明 0；`stale_check` 三次 stale=0 | 到达少 1：`propagate_with_insert_clock` 并回 |
| 停止点的正文 | 改了 4 个，逐分支读过，写在 `cycle-54/lane-a/p1/README.txt` | 都是同一处：行入口的时刻改用 `now_ms`（`8adf0d1`） |
| 排除表的沿用 | 23 条的正文都没有变 | 只有行号 |
| B (7) 上溯 | 铸造点 380，与原始检索相等；到达公开函数 104 个，两份人口文件之外 0 个 | 铸造点多 16（`286972c`）少 4（`8adf0d1`）；公开函数少的 10 个都是 M-06 删除的 |
| 关闭类行 | 已落地的 FAIL 0；D-06 的删除 22 行都已不在 | 其中 11 行原来还在，由 M-06 第 (2)、(5) 步删除 |
| 要加闸的符号 | M-04 的 17 个与存储写方法，未加闸 0 | 无 |
| F-15 三份清单 | 定属主的位置 16 处，handle 的来源不变 | 三个引擎的 `attach` 登记 `bound`；处置在 `cycle-54/lane-a/f15/dispositions.md` |
| P2 | 9 个文件，native 与 js 各 97 个测试，全部通过 | 无 |
| 分支 B3 | 成立，名单 108 行 | 名单相同；多列 10 行，是要重裁的已锁定行多了 |
| 已锁定行的沿用 | 要重裁 40 行 | 多 10 行：TR-112、TR-130、TR-164、HX-042、HX-044 至 HX-049；它们引的声明被 `286972c`、`31b49d1`、`1c2326a` 等改过，逐行见 `derive-diff.txt` |

**首步的 6 行**（`cycle-54/lane-a/population/carry-calibration.txt`）：TR-032 沿用；其余 5 行引的声明或文件有变动。

- TR-071 在本批就地重裁，内容见 `population.md`。
- TR-148、TR-054、OV-002、SC-015 **没有重裁**，留在新的一组 A0。前三行引了第 4 节那一句，等 C 路；SC-015 引的 `propagate_with_async_hooks` 正在被 B 路改，等它接受。

**批次**（`cycle-54/lane-a/population/batches.py`、`batches.tsv`）：

- 以下两组是建议，请主 agent 定。
- 新增 A0：首步的行里要重裁的，第 1 轮。
- A8 因为要重裁的已锁定行增加，超过 30 行。分出 A11（10 行，第 6 轮，在 A8 之后）：HX-042、HX-044 至 HX-049、HX-120、HX-124、TR-130。A8 没有一行引用它们。TR-112、TR-164 归 A8，A8 是 30 行。
- TR-115 仍在 A8。

## 2. A1 的范围与判断数

A1 是 26 行：裁了 21 行，留下 5 行。加上就地重裁的 TR-071，本次共 22 行，**18 个判断**。

数法：结论与理由要各自读代码才能得出的算一个；同一写法、只有位置不同的孪生行合算一个。

| 判断 | 行 |
|---|---|
| 12 个，每行一个 | TR-145、TR-146、TR-149、TR-150、TR-151、TR-152、TR-153、TR-154、TR-155、TR-156、TR-157、TR-163 |
| 1 个（迁移的三处） | SC-007、SC-008、SC-009 |
| 1 个 | SC-011 |
| 1 个 | SC-012 |
| 1 个（同一方法的声明与赋值） | SC-013、SC-014 |
| 1 个（调度器同一函数里的两处） | SC-016、SC-017 |
| 1 个 | TR-071 |

SC-016、SC-017 的名字里是 `propagate_with_insert_clock`；M-06 第 (5) 步把它并回 `propagate_with_async_hooks`，依据按现在的函数写，并写明了改名。

## 3. 留下的 5 行与它们等的是什么

SC-006、TR-159、TR-160、TR-161、TR-162。裁它们都用得到一句「异步引擎的属主目标应用改不到」，这一句现在不能写成已成立：

- 异步引擎登记的 handle 与引擎内部的定义共用同一个 `Properties` 列数组。应用若自带计算登记表，可以由公开的 `registered_handles()` 取到 handle，再由 `target()` 取到这个数组。
- `handle_async_return` 在核对定义的目标（`src/async_computations/engine.mbt:1059`）之后、上下文取副本之前，会调用应用给的驱动与时钟。这期间应用可以往数组里加列。
- 这是读码所见，本路没有运行。探针与修复归 C 路；它的分支上已有红测试 `70a05b5` 与修复 `d558cda`，未经验收，本路没有核对。

裁这 5 行要等 C 路的探针结果与修复被接受。本批裁了的行不靠这一句，各行的理由写在各自的依据里，可逐行核对。引到同一处引擎代码的，C 路接受之后按第 5 节的命令核对。

## 4. 首步的行里引了 `_OWNER` 中关于 `handle_async_return` 那一句的

共 3 行，行号是 `population.md` 在本次交回的提交上的：

| 行 | 行号 |
|---|---|
| TR-054 | 517 |
| TR-148 | 611 |
| OV-002 | 816 |

原句：「异步引擎传入经 `admitted_entry` 与 schema 核对过的定义的目标（`src/async_computations/engine.mbt:1059`）」。命令：`grep -n '异步引擎传入经' docs/write-surface-closure/population.md`。其余三行 TR-032、TR-071、SC-015 没有用这一句。只列出，没有改。

## 5. 依据引到的声明

命令：`python3 -B docs/write-surface-closure/evidence/cycle-55/lane-a/cited_decls.py docs/write-surface-closure/evidence/cycle-6/derive/classified.d/c55-a1.py <另一个提交>`。它列出 77 个声明，并对每个说明文字在另一个提交上是否相同。

另两路接受之后要核对的，是它们正在改的这几个：

| 声明 | 引它的行 | 哪一路 |
|---|---|---|
| `Scheduler::propagate_with_async_hooks`（`src/runtime/scheduler.mbt`） | SC-011、SC-013、SC-014、SC-016、SC-017 | B 路 `81d5431` 已改 |
| `Controller::run_phase1_hooks_and_propagate_once`（`src/runtime/controller.mbt`） | SC-012 | B 路 `81d5431` 已改 |

- C 路 `d558cda` 上 77 个声明的文字都没有变。C 路改的是引擎的登记与交出的目标，依据里引的 `handle_async_return` 没有动。
- 与 B 路比较时命令另报三处不同：外部过程引擎与定时触发引擎的钩子方法、`src/given_values_changed_later_test.mbt` 的一个测试。那是 B 路的起点还没有首步的引擎修复，不是它改的。
- 另两路提交还在增加，接受之后以合并的提交再跑一次。

## 6. 核对

| 项 | 结果 |
|---|---|
| `regen.sh WORKTREE` | 逐字节相同，`check` 违例 0 |
| `population/positions.py` | 本步裁过的 27 行，错误 0（27 行含首步的 5 行） |
| `population/unadjudicated.py` | 341，即 363 减去本次的 22 行 |
| `population/batches.py` | 341 行各在一批，缺 0，问题 0 |
| 验收者的 `cite_check.py`，A1 与 A2 | 在本路的 `population.md` 上与在 A2 那一路的（`b571d32`）上各跑一次，都是 0 |

## 7. 有疑问的行

- TR-145：依据引了定时触发引擎的代码（`src/async_computations/scheduled_trigger.mbt`），C 路正在改这个文件，接受之后要核对。
- TR-146、TR-149：各有一句关于列清单的话，请验收者着重核对它引的三处代码。
- TR-151、TR-150、TR-152 至 TR-157：旧依据保留在前，本批的话加在后面；旧文是保留的历史，里面的位置、守卫名与点名的行（SC-006 等）都是写下时的；`cite_check.py` 也不再看这几行。
- 其余没有疑问。

## 8. 要登记账本的内容

1. 第 3 节的读码所见：异步引擎登记的 handle 交出引擎内部的列数组。归 C 路，分支上已有红测试与修复，登记的形式等它的验收。
2. `M4` = `4219524` 上第 (7) 步各项的结果；要重裁的已锁定行由 30 变为 40；批次多了 A0 与 A11。
3. `unadjudicated-m04-rows(down)`：派生之后 363，本批之后 341。
4. 第 4 节的三行与 SC-015 要重裁，前者等 C 路，后者等 B 路。
5. 批次 A0 与 A11 的划法，请主 agent 定。

## 9. 偏离

1. 生成器的装载段 `cycle-6/derive/classified.py` 加了一种输入 `AGAIN`：已锁定的行就地重裁时，批的输入文件给出新的归类与加在依据末尾的话，行仍在原组。原来的装载段不许批文件点名已有的行，A1 有 8 行是这种。别的批的输入文件与 `disposition.py` 没有改。差别与核对在 `cycle-55/lane-a/loader-change.txt`。
2. TR-071 用同一办法加一段，没有改首步的输入文件 `c54-calibration.py`。它不在 A1 的 26 行里，判断数算进了 18。
3. 派生的几个脚本改了，使命令对任何提交都能用：`M4` 由 `derive-m4.sh` 写进 `population/m4.txt`，人工判过的读取处由 `p1/read_sites_at.py` 挪到所给的提交，P2 可以经锁运行，比较由 `derive-diff.sh` 做。
