# 第 55 圈 C 路提案：M-04 第 (8) 步的末步，整体核对

清单是 `../review-c55b/whole-check.md`。起点 `10dcce41`，`M4` = `3292a25a`。没有改 `src/`、测试、行的归类与处置。A 路的测试没有合入，清单第 1 节关于它的一条没有做。

| 提交 | 内容 |
|---|---|
| `5920ee4b` | 清单第 2 节：11 行的字，三处说明 |
| `90068c5b` | 整体核对的输出；`unadjudicated-m04-rows` 读的三份输出 |
| 最后一个 | 本提案与 `retro-entry.md` |

## 1. 11 行

`diff11.py 10dcce41 5920ee4b`（输出 `diff11.txt`；文件是提交之前对工作区跑的，提交之后再跑，逐字节相同）：两份人口文件恰有这 11 行不同；原字各恰出现一次；换掉之后与新文逐字相同。

| 行 | 改了什么 | 写在哪里 |
|---|---|---|
| SC-002 | 删「，迁移的 `write_computation_columns_in_tx` 与 `write_migration_scalar_value_in_tx`」 | `cycle-6/derive/classified.d/c55-w1.py` |
| SC-007 | 生命周期后果改为「没有；附录 F SW-003、SW-009、SW-032、SW-034 各行除点名的记录外没有别的对象。」 | 同上 |
| SC-008 | 删三个 `…_in_tx` 名字与「SW-027、」 | 同上 |
| SC-016 | 删三个 `…_in_tx` 名字 | 同上 |
| TR-163 | 标记的提交改为 `3292a25a`；10 处位置改到 `M4`；第一处检查前加「在交给 `ComputationContext::write`（`:321`）的闭包里」 | 同上 |
| HX-109 | 删「、`GlobalValue`」 | `lane-c-a3-prep/a3_rows.py` 生成 `c55-a3.py`；`a3_p2.py` 一并改 |
| HX-241 至 HX-245 | 删「被包的是内建 handle 时由它自己调；」 | `strike.py`；`lane-c-a3-r2/new_rows.py` 一并改 |

**判断数 2**：TR-163、SC-007 各一个。其余 9 行只删字。

**TR-163 在 `M4` 上读到的。** 方法体 `src/runtime/protocol.mbt:1504`–`:1554`。检查标志、找声明、问规则、调一次 `update_in_tx` 的次序与 `4219524` 上相同，都移进了 `self.write` 的闭包。`self.write` 在闭包之前先核对借出还没有结束，并取一个保存点，所以原句「它先要求」加了上面那半句。补丁仍只有声明的围栏列。非测试的调用方仍只有一处。

**HX-109 的工具。** `a3_rows.py` 从源码认出只收 `Property` 目标的构造函数，17 个里只有 `ScopedSequenceHandle::new`。`a3_p2.py` 另用自己的一条读法认。
- 在一次性克隆里整个重跑 `a3.sh`（`REDO=1 P2_KEEP=10dcce41`，331 秒），全部检查通过（`a3-rerun.txt`；首行的 `556e82a9` 是那个克隆里的临时提交，仓库里没有，内容是 `10dcce41` 加本步对工具与人口文件的改动）。生成的 `c55-a3.py` 与原来只差这一处。
- `a3_p2.py` 用在改之前的依据上退出 1，只指出 HX-109；原有的六个反对照仍都退出 1（`p2-control.txt`）。
- `new_rows.py` 再写一次，`population-additions.md` 逐字节相同。

## 2. 三处说明

- `population-head.tmpl` 的 L4：补一句，归「由声明驱动的框架写」「交互之内的写」的句柄行不适用，由 L1、L2 给裁定步。
- 附录 F 开头：补在 `M4` 上核对过的一段（改 `gen_population.py`）。
- `carry_segments.py`：基准那一行照 `carry_all.py`；文件头说明基准取法的一句随之改。新旧两版不给名单各跑一次，输出逐字节相同。

## 3. 十一项，与清单的预期比

`whole-check.sh 3292a25a`，在 `5920ee4b` 的干净克隆里跑，输出 `whole-check.txt`；第 10 项的全文在 `carry-all.txt`。与预期没有差异。

| 项 | 结果 |
|---|---|
| 1 | 再生成逐字节相同，违例 0 |
| 2 | 接口文件相同；代码不同的文件 0 |
| 3 | 退出 0；两组入口（266、268）未经规则的写声明都是 0 |
| 4 | 公开声明 110，没有行的 3 个都是 `src/facade.mbt` 的重导出；交出位置 152、改绑 3，都有行；51 行里派生仍给出 HX-057、HX-087；经 `using` 的两个都有行 |
| 5 | 49 行差异 0；没有行的方法 5 个，即清单所列 |
| 6 | 退出 0，FAIL 0 |
| 7 | 没有写全的 119 行、对不上的 18 行，用命令与清单第 4 节的两张表比，两边都没有多出的。`KINDS` 6 行，多的一行是 HX-109。没有点名种类的 29 行不变。反对照「not reported: 0」 |
| 8 | 六个转发行，即清单所列 |
| 9 | 557 行，报告 0 |
| 10 | 重裁 14 行，读不出 8 行，名单同清单第 5 节；TR-163 不再列出 |
| 11 | TR-111、SN-001 至 SN-006 |

与复评的 `whole-check.txt` 逐行比，不同的只有：暂存目录的名字、首尾两行说明、`KINDS` 多 HX-109、重裁少 TR-163（沿用随之多一行）。

**第 10 项读过的**（`unread.txt`）：HX-129 与它引的 HX-130，两个方法体在 `2997531` 与 `M4` 上逐字节相同。读不出的 8 行里，六行所说「接口文件里没有」成立；HX-177 是字符串常量；HX-183 带能力参数。另 13 行没有重读 TR-145、TR-162 的差异，只核对了报出的原因都是这两个声明。

## 4. `unadjudicated-m04-rows`

更新 `closing-rows.txt`、`carry-segments.txt`、`carry-calibration.txt` 之后，命令报 **16**（`unadjudicated.txt`），名单与清单第 7 节相同：
- `again` 13：AD-008、HX-140、HX-145、SC-032、SC-033、SC-034、SC-035、TR-014、TR-018、TR-019、TR-038、TR-086、TR-087。
- `unread` 3：HX-156、HX-169、HX-177。

更新之前报 8（`unread` 3、`unknown` 5），因为三份输出是合并之前的。三份都在 `src/` 为 `M4` 的克隆里、按 `5920ee4b` 的行取；`closing-rows.txt` 与第 6 项的输出逐字节相同。

## 5. 查出的问题

1. **清单写 TR-163 的方法体到 `:1553`，实际到 `:1554`**（右花括号那一行）。依据里写 `:1554`，与别的行的写法相同。
2. **`clear_internal_state_in_tx` 的说法。** 清单与设计写「只删一个命名空间的行」。它收一个属主与几类状态，每一类一个命名空间（`src/storage/internal_state_key.mbt:618`）。附录 F 开头写的是「限于一个属主的内部状态的命名空间」；设计的一句没有改，由主 agent 定。对象种类的结论不受影响。
3. **SC-007 还有两句说得宽，没有改。** 「这个上下文放行的写就是 P1 输出里各 GUARDED 声明的写」「P2 对各种请求都有拒绝与接受的探针」：这一支的目标是字典项，许可的只有 `GlobalValue`、`InternalState`、`Timer` 三种。清单只要求改末句；归类与写集来源不受影响。SC-008、SC-016 有同样的两句，那里也不是每个声明都走得到。
4. **两份旧输出没有更新，不在清单的三份之内**：`cycle-54/lane-a/population/unadjudicated.txt` 仍写 48；`lane-c-a3-prep/m4/a3-left.txt` 的 8 行理由重跑后变为「已在第 (8) 步的别的批裁过」。

5. **N-295 (4) 说整体核对的三条预期写在验收记录「下一步要达成的结果」里，那里没有。** 验收记录里检索不到；三条在评审账本「结论 · 运行期复评 · c55b」的「下一步的预期」（`write-surface-closure-review.md:2322`），本步照那里核对，见 `retro-entry.md`。

## 6. 没有验证的

- 契约 1 A 类九段（`outsiders.sh`）没有跑，归验收者。
- P2 的探针没有重跑，隔离的 PostgreSQL 停着；`P2_KEEP` 证明源码与探针和提交的输出相同。
- 没有跑任何测试、整包与 `ci.sh`。
- P2 之外，清单第 6 节列为不必再做的也没有单独重做；其中 B (7) 上溯与 F-15 清单在 `a3.sh` 重跑时随 `derive-m4.sh` 跑过，退出 0，输出没有与提交的比。
- 「重裁」13 行的依据是否成立，由验收者读。

## 7. 复跑

```
python3 -B docs/write-surface-closure/evidence/cycle-55/whole-check/diff11.py 10dcce41 5920ee4b
bash docs/write-surface-closure/evidence/cycle-55/review-c55b/whole-check.sh 3292a25a <克隆之外的暂存目录>     # 一次性克隆
python3 -B docs/write-surface-closure/evidence/cycle-54/lane-a/population/unadjudicated.py WORKTREE
```
