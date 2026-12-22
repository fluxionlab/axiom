# 工作者提案（第 51 圈 A 路，M-04 第 (6a) 步的卡片 4 部分）

本文件只是改动与验证的索引。判据：设计第 6 节 M-04 (6) 下「复评 c48：卡片 4 并入 (6a)」，决定 D-12 A1「钉住」的「键是身份的单射编码」与「普查与验收的停止条件」复评 c48 一条；账本 N-75、N-77、N-82 (2)(3)。

(6a) 的其余部分（单一授权规则与运行期的汇点）没有做，由下一位工作者接着做。`E/` 指本目录。

| 提交 | 内容 |
|---|---|
| `2dee63d` | 红测试，只有五个新测试文件 |
| `36d36f6` | 修复，两个文件（两条台账的 `fix-commit`）；`src/` 在此定稿 |
| 其后 | 证据、台账、登记、本文件与 `retro-entry.md` |

## 1. 修改的文件与条目

**产品代码**（`.mbti` 无差异，没有新增公开符号）

- `src/core/open_schema.mbt`：`BindingTarget::canonical_key` 对记录名、属性名、列名逐个转义，列取 `canonical_target_properties`；新增私有函数 `target_key_part`；文档注释改写。
- `src/runtime/protocol.mbt`：`ComputationTarget::source_key` 换成 `BindingTarget` 后取 `canonical_key`；新增私有方法 `ComputationTarget::binding_target`；文档注释改写。

键的使用者一处没有改；`pin_refusal`、`resolve_task_table_name`、`resolve_freshness_key`、`canonical_target_properties` 没有改；既有测试一个没有改。

**测试**：新增五个文件，15 个测试块（`test-changes.md`「新增测试文件」五行）。

| 设计所列 | 测试 |
|---|---|
| 全称检查 | `src/async_computations/async_target_key_identity_wbtest.mbt` |
| 端到端，两库 | `src/async_task_table_target_key_test.mbt`、`src/migration/async_task_table_target_key_migration_wbtest.mbt` |
| D-11 一侧、按声明注册一侧 | `src/runtime/computation_target_key_test.mbt` 第一、二块；第三块是普查里的 `covered_targets` |
| R7 的探针改作测试块 | `src/async_task_table_target_key_test.mbt` 第五块 |
| 标识符的键逐字节不变 | `src/core/binding_target_key_test.mbt` 第一块 |

**文档**

- 台账新增 `docs/escaped-defects/2026-12-22-computation-target-key-is-not-injective.md`，使用者普查在其中。
- 台账 A1 条目 `2026-12-22-async-task-table-name-collides-with-another-table.md`：改 `fix-commit`、合并时的加注、「合一」一句、「推出的量」表中两个键的两行、「各量与钉住比较的关系」一段；症状加第 11 条。
- `test-changes.md` 五行。`population.md` 与 `population-additions.md` 没有改：没有公开符号的增减。

## 2. 验证命令与结果

PATH 按 AGENTS.md 设置；PostgreSQL 只用 `127.0.0.1:55439` 的隔离库。命令都在仓库根目录运行，`<暂存>` 是仓库外的一个目录。

| 检查 | 命令 | 结果 | 输出 |
|---|---|---|---|
| 先红 | `TMPDIR=<暂存> bash E/red.sh` | 对 `648c0d3` 与 `7b1c270`：全称检查 2 块、端到端 3 块、迁移 1 块、自报目标 3 块全部失败，键的写法 3 块失败 2 块，都是 `red [test-failure]`；三个对照块 green；最近的现有测试（8 块、6 块）对 `648c0d3` green。native 与 js。脚本只取提交里的文件，后来的步改了测试也能重跑 | `E/red/` |
| 后绿 | `TMPDIR=<暂存> bash E/green.sh` | 15 块在 `36d36f6` 上全部通过，native 与 js；`src/core` 的 3 块另跑 wasm-gc | `E/green/` |
| 变体 | `python3 -I E/mutations.py "$PWD" 36d36f6 <暂存>` | 18 个都被抓到，不改的一份通过。步提交之前先在工作区跑过一遍，据此给全称检查补了三个固定写法（第 3 节第 2 条） | `E/mutations.txt` |
| `ci.sh` | `bash scripts/ci.sh` | `36d36f6` 上退出码 0；wasm-gc 85、native 984、js 951，即 82 / 969 / 936 各加 3 / 15 / 15 | `E/ci.txt` |
| 使用者普查 | `TMPDIR=<暂存> bash E/census.sh 36d36f6` | 比较的一侧来自应用的五处各有红测试；其余两侧都来自声明或清单。去掉 `ComputationTarget` 的 `Eq` 之后，整个模块只有两处测试断言编译不过；去掉那两处，全部包都通过检查 | `E/census.txt`，表在台账新条目 |
| 不得退化 | `bash E/run-gates.sh 36d36f6 <暂存>` | 见下 | `E/gates/compare.txt` |

**不得退化**，与第 50 圈在 `374a350`（`b7` 为 `8e161af`）、没有时与第 48 圈在 `7b1c270` 上的同名输出对照：

- 相同：`07-ungated`、`new-pub-lines`、`body-cmp`、`m04-initial`（`ungated 1`）、`compile-probe`、`longname`、各 `outsider*`。`probes45` 只有两库的行序不同。
- `mut48.py`：与第 50 圈单独重跑后的结果逐条相同，除 R7 外都被抓到。它的测试清单不含本步的新文件；R7 由本步的 `E/mutations.txt` 抓到。
- `mut50.py`（第 50 圈验收者的变体）：**没有跑完**。只跑了开头几个就中止了，输出没有保留，因为整套约需一小时，而它改的是记账与取账，本步没有碰。它守的 52 个测试块在 `ci.sh` 里照旧通过，文件没有改。第 (6a) 步其余部分要改写方法，到那时须整套跑，不并行别的。
- 事件通道的闭合核对（第 50 圈的 `closure/run.sh`，脚本不改，输出写到 `E/gates/closure/`）：残差 0；回滚丢弃 7 条、提交时仍在账里 6 条，两项的所在与第 50 圈相同；取走与账不匹配 0 次。native 与 js。记下的总条数是 38,538 与 38,525（第 50 圈都是 38,535），相差的几条没有逐条查。
- `b7`：只有 `protocol.mbt` 的行号变化。`gates38`：只有改动文件的清单变化。
- 卡片 4 的两个探针：`setup` 被拒，两库；探针照原样断言放行之后的事，所以报失败，这是要的结果。

全称检查在 `36d36f6` 上放行 2,928 个（下限 1,000；复评的试改是 3,477，生成器的名字与记录不同）。它的 (2) 自己抓到 R1、R2（推导改回按写下的列序）与 R3（`E/mutations.txt` 的 `every target` 一栏）。

## 3. 偏离与设计没有写明的取舍

1. **转义的字符比复评的试改少两个。** 试改还转义 `[` 与 `]`，这里只转义 `\`、`.`、`,`，空名写作 `\e`。键的形状是「记录 `.[` 列 `,` 列 `]`」：记录里没有未转义的 `.`，所以第一个未转义的 `.` 就是记录的结尾；其后固定一个 `[`、末尾固定一个 `]`，中间按未转义的 `,` 分列；没有一列为空串，所以零列与一个空列不同。方括号出现在名字里不引起歧义，全称检查的名字与记录里含方括号。
2. **全称检查的固定写法比设计多三个。** 第一遍变体里，记录名不转义（K7、K9）只被键的写法测试抓到。这两个变体确实使两个目标同键，要求记录名以 `\` 结尾，生成器没有取到；补上之后全称检查自己抓到。
3. **变体 K8（属性名不转义）只被键的写法测试抓到。** 记录名已转义时，属性名转不转义都没有两个目标同键，这个变体只改变写法。
4. **按声明注册一侧用异步绑定、不经引擎。** 测试直接调用 `Controller::register_declared_computation`；引擎的 `attach` 走的是同一个入口，由端到端的 `setup` 一块覆盖。
5. **`collision_refusal` 与 `covered_targets` 也各有一个红测试。** 设计要求这两处「有测试或写明为什么不需要」。
6. **清单的编码照 N-75 没有改。**
7. **台账 A1 条目改得比设计解除锁定的两处多，请验收者判定。** 设计解锁的是「各量与钉住比较的关系」一段与「合一」一句。另外改了：
   - 「推出的量」表里两个键的两行：原文写着「不经共用函数」「本步不改」，修复之后不对；
   - `fix-commit` 与合并时的加注：那条加注要求本步更新它们。正文里原来说 `fix-commit` 的地方指 `7b1c270`，在开头写明了；
   - 症状加第 11 条。加注还要求更新根因；根因在键的编码，写在新条目里，A1 的根因一段没有改，由症状第 11 条指过去。
