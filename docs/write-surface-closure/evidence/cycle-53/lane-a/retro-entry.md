## 第 53 圈 A 路 · 工作者 · 2026-12-22 · M-04 第 (6c) 步，运行期与声明一侧

- **模型与强度**：`claude-opus-5-6`（Opus 5.6）；运行环境没有显示强度。运行中上下文压缩过。
- **结论**：派发的七条性质与 c、e、f、g、h 组测试缺口做完，提案在本目录 `proposal.md`，可以交验收。M-04 保持 `开放`。
- **对上一轮预期的核对**（只写工作者一侧的事实，由验收者判定）：「第 (6c) 步可以直接用 `ComputationOwner`，不需要再改上下文的签名」：是，上下文的方法没有改签名。
- **本轮写下的预期**：
  1. 验收者自己派生的变体，凡放宽「一列一个属主」或「键列写得到」的，被 `src/declared_column_owner_test.mbt` 抓到。
  2. B 路把迁移一侧换成 `change_global_value_in_tx` 与 `output_write_error` 时，不需要改这两个函数的签名。
  3. 合并之后跑全部入口的 P1，`E/p1/exclusion.tsv` 里本次报「没有用上」的 10 条都恰好报出一次；若 B 路改了那些声明的名字，对应的行要跟着改。
- **实际投入**：以 `git log --format=%ci 2b96e69..HEAD` 为准。
- **偏离某项做法**：
  1. 第 5 条的红测试先提交了 5 块，修复之后又补了连接换端与 `setup` 全量计算两块。补的两块放到 `ac33ea2` 上同样失败，red 证明按 7 块重跑。
  2. 变体跑了两次：第一次在 `28288b6` 上 72 个里 c06 没有被抓到，原因是没有「触发器在视图上」的情形；补上之后只重跑 c03 与 c06。
  3. 作废的测试原来用到本步新公开的函数，放到旧代码上编译不过；改为测试自己写出对应关系（`c74be0f`）。
  4. `ci.sh` 只跑一次，在 `dca7d9b` 上：退出码 0，91 / 1137 / 1104，不少于 90 / 1111 / 1078（`ci.txt`）。其后只有记录的提交。
  5. 产品代码与测试多数用 Bash 写；台账、提案与本文件用文件写入工具新建，钩子没有拒绝。
- **缺陷**（`缺陷 | 规则出处 | 机制·模块 | 漏掉的条件 | 卡号及结论 | 证据或修复提交`）：
  - 一个物理列可以有两条声明；写不了的键列编译通过 | 设计 D-11 (iv)、D-13 (iii) (I1) | compile-validation · core、runtime | 不同的记录名指同一列 | 已修复，待验收 | `005b01f`；台账 `docs/escaped-defects/2026-12-22-one-column-has-two-declared-owners.md`
  - `__axiom_` 开头的字典名编译通过 | N-103 (4) | compile-validation · core | 保留前缀 | 已修复，待验收 | `f060475`；台账 `…-reserved-dictionary-name-compiles.md`
  - 计算能改已有的行的序号 | 设计 D-13 (iii) (I1) | admission-policy · runtime | 写的是已有的行 | 已修复，待验收 | `1090ffe`；台账 `…-computation-changes-a-settled-sequence-number.md`
  - 经上下文写的全局值不传播 | N-80 (6) | incremental-derivation · storage、runtime、async_computations | 写的对象是全局值 | 已修复，待验收 | `3bc5ce7`；台账 `…-global-value-written-through-context-does-not-propagate.md`
  - 交回的输出越出时算在引起计算的一方头上 | 设计 D-19 | error-classification · computations、async_computations | 由谁把输出写进去 | 已修复，待验收 | `f037f72`；台账 `…-refused-output-blames-the-writer-of-the-fact.md`
  - 为一行作废时删掉别的行的任务 | N-93 | incremental-derivation · async_computations | 目标的种类 | 已修复，待验收 | `ceac3b6`；台账 `…-async-invalidation-deletes-tasks-of-other-rows.md`
- **证据位置**：本目录；各文件与命令见提案第 3 节。
- **用量**：无，执行环境未报告。
- **顾问**：调用一次，在 `9582022`（产出与记录提交）之后，有意见：没有指出错误的修复，列了要核对与补全的各项。照做的：把删去的再核对与编译的答案逐一比较（由此看到提案第 4 节第 7 条与第 5 节的一处既有缺陷）；重跑列属主的红证明；台账里迁移一侧的话改为没有核对；提案补四处。
- **向主 agent 提问**：没有。发过两次通知：`9f30152` 与 `3bc5ce7` 的签名。
- **下一步**：本路验收；与 B 路合并之后跑迁移入口的 P1。
