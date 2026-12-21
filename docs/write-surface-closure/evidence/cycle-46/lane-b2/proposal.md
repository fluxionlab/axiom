# 工作者提案 · 第 46 圈 B 路第二批 · M-05 第 (6) 步第二批

- **本批单元**（共 17 个，按账本 N-70 (3) 所列顺序全部取完）：C2-07、C2-15、C2-16、C2-18、C2-20、C2-21、C2-23、C2-27、C2-29、C2-30、C2-31、C2-32、C2-33、C2-34、C2-35、C2-36、C2-66。
- **步提交。** `55b790e`（逐组内容、筛选表、证据），`98cb384`（按顾问意见修订同一节，见 `retro-entry.md`）。本提案所在的提交只改本文件与同目录的 `retro-entry.md`。
- **逐组内容的位置。** `test-changes.md`「M-05 第 (6) 步第二批：十七个单元（第 46 圈 B 路）」一节，`98cb384` 第 710–775 行。
- **修改的文件**（`git diff --name-only f8e47e5 98cb384`）：
  - `docs/write-surface-closure/test-changes.md`：新增上述一节；第 (1b) 步筛选表中本批 17 个单元所在行的「裁定在」一栏（第 578、586、587、589、591、592、594、598、600、601、602、603、604、605、606、607、637 行）。
  - `docs/write-surface-closure/evidence/cycle-46/lane-b2/` 下 4 个文件：`guard-self-check.sh` / `.txt`、`rev-compare-f8e47e5.txt`、`ci-f8e47e5.txt`。
  - `src/` 下没有改动的文件。
- **账本 N-65 (2)(4)、N-70 (3) 的限制**（命令输出）：
  - `git diff --name-only f8e47e5 98cb384 -- src | grep -vE '_(wb)?test\.mbt$' | wc -l`：0；`git diff --name-only f8e47e5 98cb384 -- src`：0 行，所以与排除名单 22 个文件的交集为 0。
  - `git diff -U0 f8e47e5 98cb384 -- docs/write-surface-closure/test-changes.md | grep '^@@'`：`-578`、`-586,2`、`-589`、`-591,2`、`-594`、`-598`、`-600,8`、`-637`、`+710,66`。没有改第 419 行附近，没有在文件末尾追加；新增一节在首批一节之后、「可执行文档」之前。
  - 读的 `src/` 是任务分支提交 `f8e47e5`。
- **判断数。** 17（计法见该节「判断数」一条），每单元 1.0。
- **执行的验证与退出码。**
  - `bash scripts/ci.sh`，在本路工作副本上运行，`src/`、`scripts/`、`moon.mod`、`moon.pkg`、`README.mbt.md` 与 `f8e47e5` 相同：退出码 0；wasm-gc 82、native 857、js 824，全部通过（`ci-f8e47e5.txt`）。
  - `python3 -I docs/write-surface-closure/evidence/cycle-40/lane-a/rev_compare.py f8e47e5 <暂存目录>`：退出码 0，输出 `rev-compare-f8e47e5.txt`。`98cb384` 与 `f8e47e5` 的 `src/` 与 `README.mbt.md` 相同。
  - `bash docs/write-surface-closure/evidence/cycle-46/lane-b2/guard-self-check.sh <暂存目录> f8e47e5`：退出码 0，输出 `guard-self-check.txt`（2 个变体 × 6 个测试块）。脚本只在暂存目录的副本里改产品代码；改动的行数不是 7 时不运行该变体。
- **进度量** `m05-class2-units-open(down)`：本步之前（`f8e47e5`）33，本步之后（`98cb384`）16。命令同第 46 圈 B 路验收记录：`git show <提交>:docs/write-surface-closure/test-changes.md | grep '^| 筛 C2-' | awk -F'|' '{s=$(NF-1); gsub(/^ +| +$/,"",s); if (s=="M-05") n++} END {print n}'`。
- **供上一圈预期第 2 条与 B4 核对的数**：本批 17 / 17 = 1.0；两批合计 (6 + 17) / (5 + 17) = 23 / 22 ≈ 1.05。剩余 16 个单元：C2-09、C2-13、C2-14、C2-37–C2-43、C2-48、C2-49、C2-53、C2-55、C2-56、C2-64。它们都在 `evidence/cycle-46/lane-b-excluded-test-files.md` 所列的文件里，在第 (1a) 步表中的调用处合计 117 处。
- **下一步。** M-05 第 (6) 步余下 16 个单元。按账本 N-65 (2)，要等 A 路第 (5b) 步合并之后，才能在文件集不相交的条件下取这些单元。
- **向主 agent 的提问。** 无。
- **实际投入。** 约 25 分钟：本路分支快进到 `f8e47e5` 在 06:22:18，第一个步提交 `55b790e` 在 06:33:32，修订提交 `98cb384` 在 06:42:15，提案提交在其后。其中 `ci.sh` 用了 2 分 25 秒，自查脚本与它部分重叠。

## 返工 · 卡片 1（`acceptance.md`，验收提交 `56b22c8`）

- **返工单元。** C2-21（1 个）。锁定的 16 个单元、共用依据 (a)–(e) 与「自查」一条没有改。
- **步提交。** `90d81bb`（`test-changes.md` 与判别脚本），`df50015`（反向替换的输出），`d4654bd`（顾问意见之后：C2-21 第三行、「处置合计」一句、判别脚本加 2 个变体）。本节所在的提交只改本文件与同目录的 `retro-entry.md`。
- **位置。** `test-changes.md`「M-05 第 (6) 步第二批」一节，`d4654bd` 第 740–742 行（C2-21 的三行），第 772 行（「处置合计」一句）。
- **修改的文件**（`git diff --name-only 56b22c8 d4654bd`）：
  - `docs/write-surface-closure/test-changes.md`；
  - `docs/write-surface-closure/evidence/cycle-46/lane-b2/` 下 3 个新文件：`c2-21-reach-check.sh`、`c2-21-reach-check.txt`、`rev-compare-90d81bb.txt`。
- **改动范围**（命令输出）：
  - `git diff -U0 56b22c8 d4654bd -- docs/write-surface-closure/test-changes.md | grep '^@@'`：`@@ -740,2 +740,3 @@`、`@@ -771 +772 @@`。前者是 C2-21 原有的两行，后者是「处置合计」一句。
  - `git diff --name-only 56b22c8 d4654bd -- src | wc -l`：0。
- **判断数。** C2-21 仍计 1；本批合计仍为 17。
- **执行的验证与退出码。**
  - `bash docs/write-surface-closure/evidence/cycle-46/lane-b2/c2-21-reach-check.sh <暂存目录> HEAD`：最后一次在 `df50015` 上运行（`src/` 与 `d4654bd` 相同），退出码 0，输出 `c2-21-reach-check.txt`。
    - 共 6 个变体：对照通过；`reach-374`、`race-setup` 通过；`reach-424`、`reach-466`、`race-write` 各失败于插入点。
    - 脚本只改暂存副本；锚点匹配不是恰好 1 处时，不运行该变体。
    - 前两次运行（在 `56b22c8` 上）锚点都写错，三个变体都因匹配 0 处没有运行：第一次照基线写法 `ctrl_x.create_fact(` 写锚点，第二次在 `.test_writer(` 之后紧跟换行。
    - 第三次运行了 4 个变体。顾问之后加了 `race-setup`、`race-write`，第四次运行 6 个变体。文件里是第四次的输出。
  - `python3 -I docs/write-surface-closure/evidence/cycle-40/lane-a/rev_compare.py 90d81bb <暂存目录>`：退出码 0，输出 `rev-compare-90d81bb.txt`。
  - `diff <(sed s/90d81bb/REF/g rev-compare-90d81bb.txt) <(sed s/d575acf/REF/g acceptor/02-rev-compare-d575acf.txt)`：为空。C2-21 一行两栏都是 `yes`。`d4654bd` 与 `90d81bb` 的 `src/` 相同，没有重跑。
  - 没有重跑 `ci.sh`：`df50015` 与 `d575acf` 的 `src/`、`scripts/`、`moon.mod`、`moon.pkg`、`README.mbt.md` 相同。
- **进度量** `m05-class2-units-open`：在 `d4654bd` 上为 16，用上文同一命令。
- **向主 agent 的提问。** 无。
- **实际投入。** 约 9 分钟：读 `acceptance.md` 在 07:04:18，步提交 `90d81bb` 在 07:06:54，`df50015` 在 07:07:08，`d4654bd` 在 07:11:00，提案提交在其后。
