# 第 55 圈 A 路返工：两块读的测试，一格取消，两种嵌套

起点 `edd5485e`。验收的卡片 3、Z16、第 6 节；账本 N-300。只改测试与记录，产品代码一行没有动。

**现在只在 SQLite 上跑过。** 隔离的 PostgreSQL 停着，第 4 节的一条命令留到它恢复之后跑。

## 1. 改了什么

| 文件 | 改动 |
|---|---|
| `src/runtime/business_transaction_running_read_test.mbt`「保存点留下的读」 | 原来把回调里的错误全部吞掉，「读没有到闸门」也在其中。现在记下读到过没有、保存点怎样结束，两项都断言 |
| 同文件「事务体留下的读」 | 原来只在提交之前放行，事务没有提交就没人放行。现在事务结束之后也放行。读若得到别的错误，记下它的文字，由原来的断言判定 |
| `src/runtime/business_transaction_running_dispatch_test.mbt` | 末尾新增一块：保存点的回调被取消，它留下的派发正在等下一次尝试。两种模式，两库。原有四块没有动 |
| `src/kernel_map_changed_by_the_application_test.mbt` 第五块的 schema | `In` 的值里有数组与对象；`Coalesce` 里有 `Coalesce` |
| `../lane-a-tests/proposal.md` | 验收第 6 节的两处文字 |
| `docs/write-surface-closure/test-changes.md` | 三个文件的行 |

原有的断言都在，没有放宽。`.mbti` 没有变化。

## 2. 完成条件，SQLite

逐项输出在 `tests/sqlite.txt`，native 与 js 都跑，没有一项挂住。它写的 `510b750e` 是提交之前的临时提交，`src` 的树是 `97d05e821ef7c7c05505ec1a1175cad32b693732`，与交验的相同。

| 条件 | 结果 |
|---|---|
| 1. 到达的时限改成 3 秒，闸门不记录到达：逐块跑 | 五块都变红。第六块只用 PostgreSQL，没有跑 |
| 同上，读到得太晚（4 秒） | 五块都变红 |
| 2. H1 | 「事务体留下的读」变红 |
| 3. 不改时 | 三个文件全过；前两个文件另跑五轮，也全过（`tests/rounds-sqlite.txt`） |
| 3. b:A9 | 「事务体留下的读」变红，别的不红 |
| 3. R4 | 「保存点留下的读」与「事务体留下的读」变红，别的不红 |
| Z16 | 只有新增的一块变红：事务提交了，留下一行 |
| B1（`In` 的值只复制外层）、B7（`Coalesce` 只复制外层） | 第五块变红。它只在 js 上有，不开数据库 |

## 3. 没有验证的

- 三个文件在 PostgreSQL 上的结果，包括 `running_read` 的第六块。只跑 PostgreSQL 的那种改法编译通过，native 与 js。
- 整包与 `ci.sh`，照派发没有跑。

## 4. PostgreSQL 恢复之后

在仓库根目录跑一条命令，最后一个参数是一个还不存在的目录：

```bash
lockf -k /private/tmp/claude-501/s/189661908435/scratchpad/variants-a.lock python3 -I docs/write-surface-closure/evidence/cycle-55/lane-a-tests-r2/tests/verify.py "$PWD" HEAD /private/tmp/claude-501/s/189661908435/scratchpad/c55-verify
```

- 先照提交的样子两库都跑；然后每个变体在只有 SQLite、只有 PostgreSQL 的克隆里各跑一次。测试停在第一处失败，两库一起跑时变体在 SQLite 上就红了，说明不了 PostgreSQL。
- 每一项的预期写在脚本的 `plan` 里：测试的个数，恰好是哪几块变红。不符的一行以 `NOT AS EXPECTED` 开头，240 秒没有结束的也算不符。
- 全部相符时最后一行是 `everything as expected`，退出 0。
- 出现 `ConnectionFailed` 的一项不算结果，要重跑。每次运行之前脚本等 pf 的状态表降到 5000 以下。
- 连不上 `127.0.0.1:55439` 时它立即退出，什么也不跑。
- 克隆由它自己删掉。运行到时被停掉的话，可能留下 `axiom_test_` 库。

| 项 | 预期 |
|---|---|
| 不改，两库 | `running_read` 6 过，`running_dispatch` 5 过，`kernel_map` native 4 过、js 5 过 |
| 不记录到达、到得太晚 | SQLite 五块、PostgreSQL 六块，逐块都变红 |
| H1、A9 | 「事务体留下的读」变红 |
| R4 | 「保存点留下的读」「事务体留下的读」变红 |
| Z16 | `running_dispatch` 的第五块变红 |
| B1、B7 | `kernel_map` 的第五块变红，js |

除「不改」与 B1、B7，每一项都是两库各一次、native 与 js。
