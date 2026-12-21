## 第 40 圈 A 路 · 工作者 · 2026-12-21 · M-05 第 (5) 步

- **模型与强度**：Claude Opus 5.5，high（新起；中途上下文压缩一次，压缩后接着做）。
- **结论**：交验收。
  - 交付内容：
    - README 的 6 个单元（15 处）改经交互派发；
    - 删除 `Controller` 的七个直写方法与 `ManagedRuntime` 的两个转发，方法体按 D-07 原样搬入 `TestWriter`；
    - `population-additions.md` 的 HX-132–HX-139 改为搬移后的事实；
    - `test-changes.md` 加第二类「M-05 第 (5) 步」一节；
    - 搬移比较、判别变体、反向比对、门禁与 CI 的证据。
  - 提交：
    - 步提交 `d9076f6`；
    - 文档、证据与提案初稿 `0de7523`；
    - 顾问之后的修正 `6912844`；
    - 最后一个提交只改提案与本条。
  - 提案在本目录 `proposal.md`。
  - M-05 保持 `开放`。
- **对上一轮预期的核对**（`aefaae5` 上验收记录 A 路「下一圈的预期」）。下面是工作者一侧的事实，由本路验收者判定：
  1. `.mbti` 不再含那 9 行，没有新增行；两个目标 `moon check --deny-warn` 退出码 0；`direct-write-units` 为 0（`gates.txt`、`census.txt`）。
  2. `test-changes.md` 写出 README 各组的处置；非 README 的 144 个文件按 B 类还原后，与 `aefaae5` 上的还原结果相同（`rev-compare.txt`，1 / 145 不同，即 README）。
  3. `ci.sh` 退出码 0，测试数 82 / 843 / 810 不变（`ci.txt`）。
- **预计投入**：工作者 45–90 分钟。实际按时刻：
  - 派发提交 `aefaae5` 23:17:16；
  - 步提交 `d9076f6` 23:26:01；
  - 证据与提案初稿提交 `0de7523` 23:40:26；
  - 顾问之后的修正提交 `6912844` 23:45:22；
  - 最后一个提交的时刻见 `git log`。
- **偏离某项做法**：见 `proposal.md` 第 3 节，共七条：
  1. A1 的断言形式；
  2. F2 的期望值 `rec_3`；
  3. README 第 1360 行的文档句子留给 M-07；
  4. 设计第 254 行的「方法体只转交」未改；
  5. `rev_compare.py` 的 README 规则；
  6. `census.py` 改由直接 `moon check` 取数；
  7. 未改的陈旧文字：测试名「forwards」。
  另：`evidence/cycle-34/outsider.py` 运行的是只改工作目录的副本，与第 39 圈相同。
- **证据位置**：`docs/write-surface-closure/evidence/cycle-40/lane-a/`，索引是 `proposal.md` 第 1 节的表。
- **进度量**：`direct-write-units` 6 → 0。
- **向主 agent 的提问**：无。
- **本轮用量**：无（执行环境未向工作者报告）。
- **活动墙钟**：从派发提交 23:17:16 到初稿提交 23:40:26 约 23 分钟，到修正提交 23:45:22 约 28 分钟。其中：
  - `ci.sh` 跑 1 次，后台运行；
  - README 测试在改写中跑了多次；
  - `rev_compare.py` 跑 4 次：
    - 第 1 次用第 39 圈的 README 规则（只认 314、322 两行），报出 37 个范围外的块。正是这一次促成了 README 规则的改动（`proposal.md` 第 3 节第 5 条）。
    - 第 2 次是改后的正向运行。
    - 另两次是负对照。
  - 本路 `gates.sh` 跑 1 次；第 38 圈 `gates.sh` 跑 1 次（顾问之后）；
  - `census.py` 跑 1 次（顾问之后，退出码 1，见 `census.txt`）；
  - 判别变体与 README 探针各跑 1 次有效运行。判别脚本第一版的测试选择参数选不到测试，探针脚本第一版有两处取列写错，都修正后重跑。
- **顾问调用**：按 brief 调用一次，时点在提案与本条写完并提交之后、最后一次提交之前。
- **顾问意见与处理**：意见认为步提交 `d9076f6` 成立，不改 `src/`，不需要重跑 CI。指出的七处都已照做，修正单独提交（`6912844`）：
  1. 本条的时刻与次数和实际不符：「约 23:45 写完」「约 30 分钟」「`rev_compare.py` 3 次」。另外初稿未填提交号；提案写 CheckConstraint 负对照失败于第 300 行，而输出是第 292 行。照做：按提交时刻改写墙钟；`rev_compare.py` 记为 4 次并写明第 1 次的 37 个范围外块；填入提交号；提案注明行号差 8 行的原因。
  2. 门禁比的是第 39 圈工作者的 `gates.txt`，不是验收记录点名的参照。照做：在步提交上运行第 38 圈 `gates.sh`，按点名的参照比较（`gates38-compare.txt`）。(i) 相同；(ii)(iv) 只差 `.mbti` 行号；(iii) 只差暂存路径。
  3. 契约 1 B (2) 引错了证据。照做：B (2) 是「删除的成员在 `.mbti` 中检索不到」，改为引 `gates.txt` (v) 的 `deleted-lines-left=0`。
  4. `census.py` 没有原样运行过。照做：在 `git archive d9076f6` 副本上运行一次，原文退出信息记入 `census.txt`。
  5. README 的差异块只在还原后取过。照做：在 `readme-checks.txt` 补未还原的 `git diff -U0` 取法，得 39 块、范围外 0，与还原后相同。
  6. 「只转交」类陈旧文字。照做：检索两份文档，HX-133–HX-139 之外只有无关的 HX-130 一处。`test-changes.md`「新增测试文件」的 `test_writer_test.mbt` 一行补了搬移后判别对照的出处。测试名「forwards」列为后续事项，不重开步提交。`Controller::test_writer` 的注释仍然成立。
  7. A1 改写后，原断言里「收敛的建行返回已有记录」一半像是被静默丢弃。照做：在 `test-changes.md` 该行写出已有覆盖：C2-23 的 `TestWriter::create_fact` 同键断言、共用的 `insert_entity_row_in_tx`，以及存储层的批内断言。
- **下一步**：本路验收者。

## 第 40 圈 A 路 · 验收者 · 2026-12-22 · M-05 第 (5) 步

- **模型与强度**：Claude Opus 5.5，high（新起；中途上下文压缩一次，压缩后接着做）。
- **结论**：接受。M-05 保持 `开放`；A 路下一步是 M-04 第 (3) 步（D-11），进度量换回 `ungated-plumbing`（本角色在 `a23e9fb` 上复跑为 3）。结论与判据在本目录 `acceptance.md`。
- **对上一轮预期的逐条核对**（`aefaae5` 上验收记录 A 路「下一圈的预期」）：
  1. 九行 `.mbti` 不存在、两个目标 `moon check --deny-warn` 通过、`direct-write-units` 为 0：命中（`acceptor/02-checks.txt` A、B 节）。
  2. README 各组处置写出；README 之外的文件与起点相同：命中（C、D 节；README 之外的测试文件本步一个未改）。
  3. `ci.sh` 退出码 0，82 / 843 / 810：命中（F 节）。
- **本轮写下的预期与预计投入**：见 `acceptance.md`「下一圈的预期」三条；工作者 60–120 分钟，验收者 40–60 分钟。
- **偏离某项做法**：
  - 进入后第一条命令用了 `git log`，看到了本路四个提交的标题与改动的文件名（标题里有「A1 existing coverage」等字样），没有看内容。README 六个单元的独立裁定在 `573fc85` 单独提交，之后才打开 `proposal.md`、本文件的工作者条目与 `test-changes.md` 本步新增的一节。
  - `evidence/cycle-34/outsider.py` 运行的是只改工作目录的副本，与第 39 圈相同。
  - 第 38 圈的 `census.py` 在步提交上不能运行（它要求被删的定义存在）；`direct-write-units` = 0 由定义不存在加编译器通过取得。
  - 没有运行工作者的 `readme_probes.sh`、`move_compare.py`、`discrimination.sh` 与改过 README 规则的 `rev_compare.py`；对应的检查都用本角色自己的命令。
- **证据位置**：`docs/write-surface-closure/evidence/cycle-40/lane-a/acceptor/`，索引 `02-checks.txt`。
- **进度量**：`direct-write-units(down)` 6 → 0（本角色取得）。状态头由主 agent 处理，本路不写。
- **缺陷检索行**：本圈无新增、复发或关闭的缺陷。
- **本轮用量**：无（执行环境未向验收者报告）。
- **活动墙钟**：带时刻的部分约 14 分钟：`ci.sh` 开始 23:47:16，独立裁定提交 `573fc85` 23:57:40，验收提交 `ae50e8c` 00:01:08；另有顾问之后的修正提交，时刻见 `git log`。其中 `ci.sh` 2 分 57 秒，与探针、门禁、outsider 对照并行。`ci.sh` 之前读判据与建检查脚本的时间没有带时刻的记录。
- **顾问调用**：按 brief 调用一次，时点在本条与 `acceptance.md` 写完并提交（`ae50e8c`）之后、最后一次提交之前。
- **顾问意见与处理**：结论「接受」不变；意见指出记录里有几处陈述没有本角色的运行支撑，都已照做，修正单独提交：
  1. 「第二次同键派发取不到记录」与 C2-05「事件行不留明文」原是工作者探针的结论：补跑 P5、P6（`acceptor/probes2.sh`、`readme-probes2.txt`），结果分别是 `none` 与 1 行 0 处。
  2. `pg_identity_concurrency_test.mbt` 是否走交互路径：检索得 `dispatch` 6 处、`test_writer(` 0 处，原句成立。
  3. 锁定 A1 一行之前没读全：读全并核对三处行号引用（`02-checks.txt` M 节）。
  4. 文档检索的范围写宽了：改为实际检索的两个名字。
  5. 11 组与工作者 14 组的对应关系、本步判断数，写进 `acceptance.md`。
  6. `body_cmp.py` 的调用写法统一，门禁写明基准输出末行的 1 处差异就是 `delete_relation` 的块尾空行；三个脚本的用法写进 `02-checks.txt`。
  7. 下一步：读 M-04 第 (4)–(6) 步，确认 TR-158 在第 (6) 步，`ungated 1` 成立；C2-65 补上直写断言组；配对写明所依的核准组合原文；「当前应红」第二条标为推断。
  8. 读序补上 `573fc85` 之前读过的 `population-additions.md` 差异；墙钟按提交时刻改写。
  `01-independent-readme-adjudication.md` 保持提交时的原样，需要更正的地方写在 `acceptance.md`。
- **下一步**：主 agent 合并本路；A 路派发 M-04 第 (3) 步。
