# 复评 c55b 的取数与试跑

`M4` = `3292a25a`。没有改 `src/`、测试与两份人口文件，没有连接数据库。脚本都在暂存目录的一次性克隆里跑。结论在账本 N-290 至 N-294 与「结论 · 运行期复评 · c55b」。

## 1. 读的是哪棵树

- 起初是 `c30487d3` 与 C 路 `427fe9b5` 的试合并。复评进行中 C 路被接受并合入（`77e09261`）；两棵树的 `population.md`、`population-additions.md`、`evidence/cycle-6/`、`evidence/cycle-54/` 相同，所以试合并上的结果对它有效。
- 最后一遍在 `77e09261` 加 B 路 `cbe999ba` 加 A 路 `dcbd63f9` 上跑，输出 `whole-check.txt`。

## 2. 契约点名的内容，各由什么查

| 内容 | 以前逐行查过吗 | 这次 |
|---|---|---|
| D-19 的四样在不在 | 分批查过，查法不全 | `agree.py`：没有写全的都落在 `whole-check.md` 第 4 节的理由里 |
| 四样对不对得上 | 没有 | 同上；与 `M4` 的源码比。反对照 `agree_controls.py` 五个都报出 |
| 附录 F 在 `M4` 上是否有效 | 没有 | `appendix_f.py`：49 行差异 0。存储层发 DML 或 `put` 的位置由 45 处变为 46 处，多的一处是 `clear_internal_state_in_tx` 的删除。规范化后不同的 20 个声明逐个读过 |
| 依据引用写集表（不经计算写的行） | 没有 | `storage_writes.py`：只剩六个转发行 |
| 沿用判定，全部非关闭行 | 没有：不给名单时命令跳过第 (8) 步的行 | `carry_all.py`：462 行里重裁 15、读不出 8 |
| 漏登的成员；非人口成员是否派生得出 | 在 `0a81e35` 上查过 | `members.py`：漏登 0；经 `using` 导入的名字另查，给出 TR-006、HX-131，都有行；51 行里只有 HX-057、HX-087，是契约排除的 |
| 引用存在 | 没有 | `refs.py`：557 行，报告 0 |
| 关闭类的行 | 查过 | `closing_rows.py`：FAIL 0 |
| 契约 1 A 类九段 | 第 53 圈的提交上查过，之后产品代码改过 | `outsiders.sh`，输出 `outsiders.txt`：native 与 js 都照预期。各段对应哪一组见 `whole-check.md` 第 3 节；(4) 靠接口文件里没有这些方法，(5) 经工厂的四条靠内核的两个测试文件，不在模块之外 |

`carry_all.py` 是 `evidence/cycle-54/lane-a/population/carry_segments.py` 改一行：原来给了名单而某行没有「裁定：」标记时会出错退出。

重裁的 13 行怎样读的：把 TR-145、TR-162 在旧标记的提交与 `M4` 上的方法体相比。不同处是文档注释、`schedule_timer` 改用 `run_inside`、写移进 `self.write` 的闭包；写之前先问规则没有变。TR-163 同样，另有行号旧了。

## 3. 各处可以怎样错

- `agree.py` 从源码取每个写声明问的种类。目标的种类固定时，写声明的另几种请求走不到，它看不出来。HX-109 就是这样漏过的，由 C 路的验收者读出。所以清单里写明这样的行要人读。
- 第 7 项的「没有写全」只看字面，说明理由的分组是人读的：D 路的一份在 `lane-d-u3/proposal.md` 第 4 节，其余由本次读。
- `members.py` 第一版没有查经 `using` 导入的名字，HX-131 不在派生里也没有报出；顾问指出后补上。
- 附录 F 的「对象」一栏是读码判的；这次只对改过的 20 个声明重读，没有重推全部 49 行。
- 合入注释后，派生的脚本因 `src/` 与 `M4` 不是逐字节相同而拒绝运行，第一次因此失败；`whole-check.sh` 现在先证明只有注释不同，再在克隆里换上 `M4` 的 `src/`。

## 4. 主 agent 的五处

见 N-292。`testwriter_diff.py` 的输出是 `testwriter_diff.txt`。其余四处读码：`src/async_computations/scheduled_trigger.mbt:3436`–`:3800`，`src/core/compile.mbt:1749`–`:1770`；`src/runtime/protocol.mbt` 的 `resolve_schema_handles`；`src/async_computations/engine.mbt` 的 `admission_refusal`、`pin_refusal`；九份 `.mbti` 对两个改私有的方法一次 `git grep`，0 处。

## 5. 没有做的

- 只跑了 `computation_owner_pinning_test.mbt`、`computation_handle_id_pinning_test.mbt` 两个测试文件（9 个测试，两个目标都过），没有跑整包，没有跑 `ci.sh`，没有连接 PostgreSQL。
- P2、B (7) 上溯与 F-15 清单引 C 路在 `M4` 上的输出，没有重跑。
- 首个提交的 11 行没有代为改写，只核过 SC-007 等原字还在。
- 契约 3 的 B 类没有跑，它要在最后一个提交上跑。
