# 第 46 圈 B 路第二批局部续验：C2-21 的独立裁定（读工作者返工内容之前）

## 读入步骤所用的提交号（契约 1 C 类「验收者的读入步骤」）

- 提案提交 `P` = `71d72ce`（`git log --format=%h -n1 -- docs/write-surface-closure/evidence/cycle-46/lane-b2/proposal.md`）。
- 起点 `Q` = `56b22c8`（本路 `acceptance.md` 最后一次改动，上一次验收）。
- 步提交（限定 `test-changes.md` 与本路证据目录）：`90d81bb`、`df50015`、`d4654bd`；第一个步提交的父提交是 `Q` = `56b22c8`。
- 判据：本路 `acceptance.md`（工作树与 `P^` 相同，`git diff --name-only 56b22c8 71d72ce` 不含它）。
- 事实：基线 `e225a67` 上的单元原文（`src/computations/v2_keyed_projection_contract_test.mbt` 327–607）；`P^` = `d4654bd` 的 `src/`（`src/computations/keyed_projection.mbt`、`src/runtime/pkg.generated.mbti`）；`P^` 的干净克隆上的运行（`02-reach-markers.*`）。
- 本文件提交之前，我没有打开：步提交与提案提交的改动内容、`P^` 上 `test-changes.md` C2-21 的返工行、`proposal.md`、`retro-entry.md`、`c2-21-reach-check.*`、`rev-compare-90d81bb.txt`。看过的只有文件名与改动统计，以及 `git diff -U0 56b22c8 d4654bd -- test-changes.md` 的 `@@` 行号（旧文件 740–741、771 两处）；为确认这两处属哪一行，我读了 `56b22c8` 上这三行的前 60 个字符（上一次验收已读过的旧文字）。

## C2-21 每一处被删调用（基线行号；`P^` 行号在括号里）

单元：`v2 KeyedProjection: factory registration, error guards & real upsert concurrent-delete race retry/escalation`。被删调用 4 处，都是 `Controller::create_fact`，`P^` 上换成 `ctrl.test_writer(@test_support.TestCap::mint()).create_fact(`。569 行的 `ctrl_race.storage.create_in_tx` 是 `ERStorage` 写方法，不是 M-05 删除的符号，不在本单元的第二类断言组里。

| 处 | 是否执行到 | 被断言的结果从哪里来 | 与被删写面的关系 |
|---|---|---|---|
| 374（`P^` 374–386） | **执行不到。** 同一 `try` 里 373 行 `ctrl_missing_cb.setup()` 先抛出，`try` 体其余语句不执行 | 389–393 断言 `ComputationFailed` 且消息含 `unregistered KeyedProjection callback`。该消息只出自 `KeyedProjectionHandle::require_callback`（`keyed_projection.mbt` 489–510），`ctrl_missing_cb` 注册时没有给回调；由下面的可达性运行，它在 `setup()` 里报出（`setup()` 内具体经哪个调用者到 `require_callback` 我没有读，`compute_full_entity` 2481 行是候选） | 不涉及被删写面：断言观察的是 `setup()` 的快速失败。这一处的写入调用只是随同名同参改写保留在 `try` 里的不可达语句 |
| 424（`P^` 426） | 执行到。`setup()` 在 422 行，在 `try` 之外；`try` 体只有这一次写入（`test_writer` 不 `raise`，`pkg.generated.mbti` 441 行） | 439–445 断言 `ComputationFailed`、消息含 `missing non-null natural key property 'sku'`，出自 `keyed_projection.mbt` 656 / 835 行；只能由这次写入的传播里 `KeyedProjection` 处理坏回调输出时报出，经写入口交给调用方 | 理由 (c)：计算在写入的传播里报的错，经写入口原样交给调用方 |
| 466（`P^` 470） | 执行到。`setup()` 在 464 行，在 `try` 之外；`try` 体只有这一次写入 | 481–485 断言 `ComputationFailed`、消息含 `received RelationLink output`（`keyed_projection.mbt` 928 行）；同上，只能来自这次写入的传播 | 理由 (c)，同上 |
| 541（`P^` 552） | 执行到，不在 `try` 里 | 553 `injected_count == 2`、554 投影行 1 行。`setup()` 之后注入计数为 0、投影行 0；写入之后为 2（`02-reach-markers.txt`）。所以两次注入的冲突与恢复都发生在这次写入的传播里（`KeyedProjection` 在写入的事务内 upsert，驱动按表名注入） | 理由 (e)：被删写面只用来驱动计算；被测的是 `KeyedProjection` 的有界重试，故障注入在驱动里 |

## 独立判别（`02-reach-markers.patch` / `.txt`）

- 方法：在 `P^` 的干净克隆上，只改测试副本，在四处写入之前各插一行 `println` 标记；在 541 处另打印 `setup()` 之后与写入之后的注入计数与投影行数。
- 结果：测试通过（1 / 1）。g2、g3、g4 的标记打印，g1 的标记（「`setup()` 返回、到达 374」）**没有打印**。g4：`setup()` 之后注入 0、剩余 2、投影行 0；写入之后注入 2。
- 由此：374 处执行不到，第 1 组断言的错误来自 `setup()`；424、466 两处执行到且是各自 `try` 里唯一可能 `raise` 的语句；541 处的两次注入发生在写入里。
- 与上一次验收的变体 1（`acceptor/03-own-variant.txt`：把 `TestWriter::create_fact` 的错误全部替换，第 1 组仍通过，失败落在第 2 组）方向一致，方法不同（可达性，而非错误替换）。

## 裁定

- **处置：留在测试支撑入口。判断数 1（整单元，「断言未变」由反向替换命令确立，与上一次验收相同）。**
- 每处理由应为：
  - 374：执行不到；断言观察 `setup()` 的快速失败（回调未注册），不是一组涉及被删写面的断言。
  - 424、466：理由 (c)，计算在写入的传播里报的错经写入口原样交给调用方。
  - 541：理由 (e)，驱动计算；故障注入与重试在 `KeyedProjection` 与驱动里。
- 以此对照工作者的返工行。若返工行把 374 仍归入理由 (c)，或把 424、466 的理由改掉，或改了处置与判断数，即不符。
