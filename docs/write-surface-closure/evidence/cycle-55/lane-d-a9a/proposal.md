# 第 55 圈 D 路提案：M-04 第 (8) 步 A9 第一部分，交验 27 行，留下 1 行

各行的归类、处置与依据在 `population-additions.md` 里，本文件不写。`rows.md` 是派发要的逐行表，写着归类，`checks.txt` 末尾也看得出个别行的处置：验收者先自己裁定再打开这两份。

## 1. 范围

- 派发 28 行，交验 27 行，12 个判断（上限 12）；HX-150 没有裁（第 3 节）。HX-154、HX-155 照派发不裁。
- 由契约 1 B (3) 的命令判定而跳过的行：0。`closing_rows.py` 在附加文件里只列出处置已写成关闭类的行，起点上只有 HX-127。
- 源码：`b6663a91`，工作区的 `src/` 与它相同。没有改 `src/` 与测试，没有跑测试。
- 提交：`6bc63a27` 是初稿，**验收取 `8fa92148`**；之后的提交只改本文件与运行记录。
- HX-149、HX-151 的签名带 `@kernel.Cap`，但行里没有写成加闸，命令不判定它们，所以照裁。
- 下一步：先是 HX-150（随 HX-035），其余从 HX-169 起。

## 2. 判断的分组

| 判断 | 行 |
|---|---|
| 1 | HX-131 |
| 2 | HX-140 |
| 3 | HX-141 |
| 4 | HX-142、HX-143、HX-144、HX-147、HX-148、HX-153、HX-157 至 HX-160、HX-166、HX-168（孪生：公开函数，只差命令给出的事实） |
| 5 | HX-145 |
| 6 | HX-146 |
| 7 | HX-149 |
| 8 | HX-151 |
| 9 | HX-152、HX-161 至 HX-165（孪生：类型与变体） |
| 10 | HX-156 |
| 11 | HX-167 |
| 12 | 设计与账本留给本步的放置与去留：HX-144、HX-147（N-71 (3)）、HX-148（N-74）、HX-142（N-89 (4)） |

## 3. 没有裁的行

HX-150 与 HX-035 是同一个符号，行里原写「裁定并入 HX-035」，HX-035 不在本步。它的参数交出 `ComputationContext`，而这个类型在 `b6663a91` 上仍不带能力就交出内核的对应表（`src/runtime/pkg.generated.mbti` 的 `ComputationContext::table_map`），关闭排在 N-195 (2)、N-196 (2) 的一步；N-195 (4) 把写到对应表的行排在那一步之后。建议与 HX-025 至 HX-041 一起裁。

## 4. 查出的问题

- `schema_declares_async_computation_on`（HX-142）在 `src/` 里连同测试没有调用处（`facts.txt` 第 11 节），只比公开的 `declared_async_computation` 少返回一样东西。建议删去，随下一个改 `src/runtime` 的代码步做。它不是写面的问题。
- 没有查出新的产品缺陷。

## 5. 设计与账本已点名的行

- HX-131：N-48，契约 1 C 类「转发行」。HX-140 至 HX-143：D-12，留给本步。HX-146：N-61 (2)。
- HX-144、HX-147：N-71 (3)；HX-148：N-74；HX-142 的去留：N-89 (4)。
- HX-140 要读 H-3 接受之后的提交（N-136 (5)、N-141）：`git merge-base --is-ancestor 580b0cea b6663a91` 退出 0，`580b0cea` 是 H-3 的验收记录。

## 6. 有疑问的行

1. **HX-146**：`closing_rows.py` 只找 `pub fn`、字段与 trait 的方法，对 trait 实现的行没有判别力。要看的是 `facts.txt` 第 2 节：基线上有一行，`b6663a91` 上没有。
2. **HX-156**：符号在基线与 `b6663a91` 上都没有，设计没有写这样的行怎样归。
3. **HX-167**：成员资格来自 F-15 清单 D（签名含 `&ComputationHandle`）。用的口径是 N-190 (2)，那一条没有点名这一行。
4. **HX-141**：迁移一侧与钩子一侧引 SC-002、SC-004，没有重述。那两行的位置取自 `8efac75`，在 `b6663a91` 上要由它们自己的重核定。

## 7. 核对

| 项 | 命令（仓库根） | 结果 |
|---|---|---|
| 只改了本步的行、归类取值合法、位置对得上、依据写出每个位置所在声明的名字 | `python3 -B docs/write-surface-closure/evidence/cycle-55/lane-d-a9a/check.py 5fb6cd96 <27 行>` | 27 行、124 个位置、错误 0 |
| 重新生成 | `bash docs/write-surface-closure/evidence/cycle-30/regen.sh WORKTREE <目录>` | 逐字节相同，违例 0 |
| 两份人口文件的位置 | `python3 -B docs/write-surface-closure/evidence/cycle-54/lane-a/population/positions.py` | 错误 0 |
| 依据用的事实 | `bash docs/write-surface-closure/evidence/cycle-55/lane-d-a9a/facts.sh b6663a91 docs/write-surface-closure/evidence/cycle-55/lane-d-a9a/handle-base.txt` | `facts.txt` |

前三项的输出在 `checks.txt`。`handle-base.txt` 是 `handle_types.py --derived` 在 `0a81e35` 的源码上的输出，50 个类型。

不带 `async` 的公开函数到不了汇点，见 `facts.txt` 第 12 节：各汇点与带能力收连接的存储方法共 52 处，都是 `async`，非测试源码里没有从同步代码运行它们的写法。另用一个三函数的小包试过：不带 `async` 的函数调用 `async` 函数，`moon check --target native` 报错 4149。

## 8. 没有验证的

- 没有跑任何测试，也没有用探针试产品行为。
- `facts.txt` 第 4 节是对列出的方法体做文字检索，不沿调用往下走；方法体调用的同仓函数是读码看的。
- B 路对 `b6663a91` 的验收没有做完。`rows.md` 列出引到的声明，供代码再变时比对。HX-141、HX-165、HX-167 引到 B 路改过的声明（`ComputationContext::new`、`apply_record_patch_in_tx`、`apply_computation_output`、`Scheduler::propagate_with_async_hooks`），裁定读的是改后的代码。
