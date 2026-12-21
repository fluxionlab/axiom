# 工作者提案（第 34 圈，M-03 第 (4) 步 B 批）

M-03 第 (4) 步 B 批，逐项语义裁定档，单路。工作者 Claude Opus 5.5 high，新起，在任务分支 `claude/charming-noyce-71b73c` 上，起点 `2997531`。本提案按任务文件 P-21 与设计契约 1 C 类「工作者提案的位置」写在本文件，不写进验收记录。
- 步提交三个，标题相同（「M-03 第 (4) 步 B 批，行见 `population.md`」）：
  - `9043118`：裁定、生成器输入、`population.md`、`population-additions.md` 与事实命令的输出；
  - `b315bd0`：门禁与 M-03 验收命令的记录；
  - `e431114`：顾问意见后补的记录（契约 1 B (3a) 的核对，M-03 末比对中非关闭类重裁行的逐行归属），只改 `evidence/cycle-34/`。
- 本文件与 `retro.md` 的一条在其后单独的最后一个提交里。
- 第一个步提交的父提交是 `2997531`，它的 `src/` 与 `49bba66` 相同；`git diff --stat 49bba66 e431114 -- src README.mbt.md` 为空。
- 下文不带路径的文件名都指 `evidence/cycle-34/` 下的文件。

范围：
- 不改 `src/`、`README.mbt.md`、`test-changes.md`、验收记录、状态头与账本。
- 步提交改了四处：
  - `evidence/cycle-6/derive/` 下的 4 个文件：`classified.py`、`disposition.py`、`gen_population.py`、`population-head.tmpl`；
  - `population.md`，由生成器重新生成；
  - `population-additions.md`；
  - 新增 `evidence/cycle-34/`。

1. **向主 agent 的提问**：无。
2. **偏离**：无。
3. **规则与取值的改动**，连同各条所依的设计条文：`derive-changes.txt`。
4. **位置。**
   - N-43 的 12 行在 `population.md` 第 3 节第 638、678、680–687、760、909 行；就地重裁，接在原依据之后，本圈写的部分以「裁定：第 34 圈，位置取自 2997531」开头（设计第 343 行「依据中本次所写的部分以一句固定的话开头」）。
   - HX-057 在第 3 节第 693 行，附录 H 第 1950 行。
   - 第 6 节的两个新组在第 975、976 行，各组的判断数写在那里，合计 10。
   - 第 1 节 (xv) 第 405 行补了一段规则说明；第 2 节计数行在第 437 行。
   - `population-additions.md`：HX-128–HX-130 在第 8–10 行，按设计第 6 节 M-03「复评 c32 并入 B 批」第 3 项改写；HX-131 在第 11 行，新增。
   - `positions.py` 列出 13 行依据格中本圈所写部分的每个 `文件:行` 在 `2997531` 上所指的那一行，输出 `positions.txt`，错误 0。
5. **结果计数**（生成器输出，`regen.txt`）：已归类由 144 变为 145，未归类由 272 变为 271；附录 H 标「M-03 末」的行由 1 变为 0。
6. **验证命令与退出码**（门禁按验收记录「门禁」一节与设计第 7 节 M-03 一行）。
   - `bash docs/write-surface-closure/evidence/cycle-30/regen.sh 9043118 <目录>`：退出码 0，与 `9043118` 的 `population.md` 逐字节相同，违反 0；`--view` 输出与 `2997531` 上的逐字节相同（`regen.txt`）。
   - `bash docs/write-surface-closure/evidence/cycle-34/premises.sh > …/premises.txt`、`bash docs/write-surface-closure/evidence/cycle-34/additions-facts.sh > …/additions-facts.txt`：退出码 0，各条命令的退出码写在文件里，都是 0。
   - `python3 -B docs/write-surface-closure/evidence/cycle-34/positions.py > …/positions.txt`：退出码 0，错误 0。
   - 沿用门禁：在草稿目录里以 `carry.py --pop d8989bb:… --base 0a81e35 --target 9043118` 运行，退出码 0，沿用名单与 `evidence/cycle-29/11-trial-da991a5.txt` 的 35 行相同（`carry.txt` 第 1 节）。
   - M-03 末的比对（设计契约 1 C 类「里程碑末的重裁」）：`carry.py --pop 9043118:… --bases evidence/cycle-34/bases.tsv --target 9043118`，退出码 0；同一命令不带 `--bases` 也跑了一次，退出码 0。两次判重裁的关闭类行是同一组 67 行（`carry.txt` 第 2 节）。
   - 同一节的 `carry_remainder.py`（两次各一遍，退出码 0）把判重裁的非关闭类已锁定行逐行归入三种之一：本步裁定、最后一次裁定所在提交的 `src/` 与目标相同、裁定步晚于 M-03 末；三种之外的余数两次都是 0。
   - 契约 1 B (2)(3)：`python3 -B docs/write-surface-closure/evidence/cycle-34/b23.py <rows.tsv>`，退出码 0；处置在 M-03 落地的 54 行（设计第 7 节 M-03 一行所列的 51 个符号，加 D-17 (i) 的两个符号与 `population-additions.md` 第 7 行一行）全部核对，失败 0；其余 16 行的处置在 M-04 落地，本步不核对（`b23.txt`）。
   - 契约 1 B (3a)：同一脚本的末节，处置栏为「保留」的 4 行全部列出：前提行落在 M-03 的 2 行逐条核对前提与成员本身，另 2 行的前提在 M-04、M-06 落地，只核对成员本身；失败 0（`b23.txt` 末节）。
   - 契约 1 A 类第 (1)(2)(3) 段：`python3 -B docs/write-surface-closure/evidence/cycle-34/outsider.py 9043118 native|js`，两个目标各 13 例，失败 0（`outsider.txt`）；`bash docs/write-surface-closure/evidence/cycle-28/lane-a/04-outsider.sh 9043118 native|js`，两个目标各 6 例与预期相同（`outsider-blob.txt`）。
   - `bash docs/write-surface-closure/evidence/cycle-34/gates.sh 9043118 <目录>`（`gates.txt`），每条命令的退出码写在文件里：
     - `moon info && moon fmt` 之后 `src/` 与 `README.mbt.md` 无差异；
     - `.mbti` 中 `Controller::atomic_*`、`BusinessTransactionScope::atomic_*`、`set_blob_store` 为 0；
     - `src/internal/kernel` 的公开面只有 `Cap` 与 `Cap::mint()`；
     - 契约 1 B (4) 的五种泄漏形态为 0（`mbti_checks.sh` 与 `02-mbti-leak-checks.sh` 两份脚本）；
     - `07-ungated-storage-symbols.sh` 为 0；
     - D-20 (i) 的签名行；
     - 契约 1 B (5)：`06-new-pub-lines.sh 9043118` 缺失 0，HX-128–HX-130 与 HX-127 对得到；HX-131 不是新增的 `pub` 行，由 `additions-facts.txt` 第 (4) 节的同一取数命令对到；
     - 契约 3 B 类：`evidence/cycle-27/gate/05-reverse-compare.sh 9043118` 的输出除提交号外与 `evidence/cycle-28/lane-a/05-reverse-compare.txt` 逐字节相同。
   - `bash scripts/ci.sh`：退出码 0，测试数 82 / 842 / 809（`ci.txt`；在 `2997531` 的工作树上运行，`src/` 与 `README.mbt.md` 与两个步提交相同）。
   - 门禁中 `evidence/cycle-29/run.sh d8989bb` 一条没有重跑：它读固定修订 `d8989bb`，并会改写 `evidence/cycle-29/` 下已锁定的文件。
   - 「当前应红」的七份探针没有重跑。
7. **进度量 `m03-rows-open`**：由 13 变为 0。来源：N-43 的 12 行与 HX-057 都写有本圈的裁定（`positions.txt` 列出 13 行），附录 H 标「M-03 末」的行 0 行（`regen.txt`）。
8. **M-03 标 `待审`。** 依据是第 6 条的命令全部通过。M-03 是否完成由本圈验收者判定。
9. **实际投入。** 按提交时刻：派发提交 `2997531`（18:49）到第一个步提交 `9043118`（19:07），门禁记录 `b315bd0`（19:14），顾问意见后的补充 `e431114`（19:22）。`ci.sh` 约 2 分 15 秒，沿用比对三次与模块之外的对照在后台运行。本文件与 `retro.md` 条目另计。
10. **下一步与请求。**
    - 下一步由验收者定；按设计第 6 节是 M-04。
    - M-03 的 `待审` 只标在本文件与 `retro.md`，不改设计正文（第 25 圈 M-02 的做法）。
    - 供主 agent 与 M-04 末参考的一个事实，不请求复评：`carry.py --bases` 把一行依据里本圈标记之前的位置与 `位置` 栏放到该行的基准提交上读。就地重裁的行，这两处仍是 `0a81e35` 的行号，所以带 `--bases` 时这些行报为 `unresolved-*`，而不是 `differs`（`carry.txt` 第 2 节末的说明）。M-04 末与 M-07 第 (2) 步的比对会遇到同样的读法。
11. **顾问。** 在 `b315bd0` 之后、最后一次提交之前调用一次；意见与处理见 `retro.md` 本圈工作者条目，处理在 `e431114`。
