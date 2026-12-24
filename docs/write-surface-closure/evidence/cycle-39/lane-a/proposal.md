# 工作者提案（第 39 圈 A 路，M-05 第 (1b) 步）

- **执行者。** Claude Opus 5.5 high，新起。
- **工作位置。** 本路 worktree，分支 `claude/charming-noyce-71b73c-lane-a`，起点 `d2fef42`。
- **提案的位置。** 按设计契约 1 C 类「工作者提案的位置」写在本文件。本路不写验收记录、`retro.md`、状态头与账本。

**提交。**
- `652d219`：步提交，只改测试文件与 4 个 `moon.pkg`。
- `6b0345e`：`test-changes.md` 的两节与本目录的脚本和输出。
- `effa479`：`division/`（改写后的单元表），以及本文件与 `retro-entry.md` 的初稿。
- `14706d6`、`707aff6`：顾问意见之后的修正（见 `retro-entry.md`「顾问意见与处理」）：
  - 筛选表各行首列改为「筛 C2-NN」，与划分表的行区分开；
  - `rev_compare.py` 加「本步改动的文件与基线比较」一节；
  - `gates.sh` 中 outsider 副本的工作目录改到 `<暂存目录>` 参数之下；
  - `r04-runtime-first.sh` 文件头写出重建第一阶段工作树的命令；
  - 新增 `gates-vs-c38.sh` 与其输出。
- 最后一个提交只改本文件与 `retro-entry.md`。

## 1. 修改的文件与条目

**步提交 `652d219`**（`git diff --stat d2fef42 652d219`，在 `gates.txt`「commit」一节）
- 106 个测试文件：
  - 2461 个调用处改为同名同参的测试支撑入口，其中 `Controller` 接收者 2437 处、`ManagedRuntime` 接收者 24 处；
  - 然后 `moon fmt`。
  - 调用处取自第 (1a) 步的 `evidence/cycle-38/lane-a/census/296daad-m05-native-sites.tsv`，去掉 `README.mbt.md` 的 15 处。`d2fef42` 与 `296daad` 的 `src/`、`README.mbt.md` 相同，所以这张表在起点上照样有效。
  - 改写脚本是第 (1a) 步的 `evidence/cycle-38/lane-a/trial_rewrite.py`，原样使用。
  - 写法照第 (1a) 步锁定的两种：
    - `<ctl>.test_writer(@test_support.TestCap::mint()).<M>(`
    - `<rt>.controller.test_writer(@test_support.TestCap::mint()).<M>(`
- 4 个 `moon.pkg` 加一行 `"fluxionlab/axiom/internal/test_support"`：
  - `src/moon.pkg`、`src/computations/moon.pkg` 加在 `for "test"` 块；
  - `src/async_computations/moon.pkg`、`src/migration/moon.pkg` 的 `for "test"` 与 `for "wbtest"` 块各加一行。
- 没有改动的：
  - 产品代码与 `.mbti`（`gates.txt` 中 `.mbti` 差异一节 grep 无输出，退出码 1 即「无匹配」）；
  - `README.mbt.md`，留给第 (5) 步；
  - `population.md`、`population-additions.md`。
- 没有新增测试文件。

**文档（`6b0345e`）**
- `test-changes.md` 第一类加「M-05 第 (1b) 步：直写改经测试支撑入口」一节：文件名单的命令、唯一的记号、导入块、证据。
- `test-changes.md` 第二类加「M-05 第 (1b) 步：第二类单元的筛选表」一节，60 行。
- 第 (1a) 步锁定的 C1-001–C1-273、C2-01–C2-66 两张表未改。

**本目录**
- 改写后的普查：`census/652d219-m05-{native,js}-*`、`census/652d219-m06-native-*`。脚本是第 (1a) 步的 `census.py`，原样使用。
- 改写后的单元表：`division/summary.txt`、`division/units.tsv`。脚本是第 (1a) 步的 `classify.py`，原样使用。
- 契约 3 B 类与筛选表：
  - 脚本 `rev_compare.py`；
  - 正向输出 `rev-compare.txt`；
  - 两条反对照 `rev-compare-neg-class2.txt`、`rev-compare-neg-class1.txt`。
- R-04：`r04-runtime-first.sh`、`r04-runtime-first.txt`。
- 门禁：`gates.sh`（由第 (1a) 步的同名脚本改出）、`gates.txt`。CI 摘要：`ci.txt`。

## 2. 验证命令与退出码

**普查（判定量具，验收记录「下一步要达成的结果」第 2 条）。** 命令：`python3 -I evidence/cycle-38/lane-a/census.py <git archive 652d219 的副本> m05 native|js <out>`。
- 两个目标的退出码都是 0。
- 都只报出 `README.mbt.md` 的 15 处，接收者 `Controller` 13 处、`ManagedRuntime` 2 处。两个目标的调用处表第 1–5 栏相同。
- 第 2 轮 0 个错误，其他错误 0（`*-other.tsv` 只有表头）。
- 用 `classify.py 652d219 <m05 native 表> <m06 native 表> <out>` 归到单元：6 个，都在 `README.mbt.md`，与第 (1a) 步 C2-01–C2-06 同名，行范围也相同（`division/units.tsv`）。

**契约 3 B 类（第 3 条）。** 命令：`python3 -I rev_compare.py 652d219 <暂存目录>`，退出码 0，输出 `rev-compare.txt`。
- 对象：自 `e225a67` 起改动或新增的 145 个文件，按 `reverse.py` 第 1–5 条还原后 `moon fmt`，与基线比较。
  - 逐字节相同 138 个。
  - 本步改的 106 个测试文件，按同一比较分：逐字节相同 103、不同 2、新增 1（`rev-compare.txt`「files changed by d2fef42..652d219」一行，由命令给出）。
    - 不同的 2 个是 M-01 改过的 `v21_bt_hooks_and_atomic_baseline_test.mbt` 与 `pg_retention_and_atomic_test.mbt`。
    - 新增的 1 个是 M-01 新增的 `atomic_baseline_dispatch_in_business_transaction_test.mbt`（C1-013）。它没有基线，它的检查只有下面与 `d2fef42` 的比较。
    - 这与第 (1a) 步试改写的 103 / 2 / 1 相同。
  - 不同 3 个：`README.mbt.md` 与 M-01 的两个文件。
    - 剩余差异块各自落在 `test-changes.md` 所列的范围内：README 的第 314、322 两行；W2-A、W2-B 与 C2-11、W2-C 的行范围。
    - 落在所列范围之外的块为 0。
  - 新增 4 个。
  - 不含第二类单元而与基线不同的文件为 0。
- 另把同一批文件在派发提交 `d2fef42` 上同样还原，与 `652d219` 的还原结果比较：145 个都逐字节相同。

**筛选表（第 4 条）。** 同一命令的末节，60 个单元：
- 与基线逐字节相同 59，不同 1，未知 0；
- 不同的是 C2-11，即 M-01 的 W2-B；
- 与 `d2fef42` 上还原后的同一单元比较，60 个都相同。

**反对照**（筛选表是新定义，按设计第 6 节「新定义先试跑」）：
- `--mutate-class2`：在改写后的副本里，把 C2-07 第一个 `assert_eq(` 改成 `assert_not_eq(`。结果：C2-07 两栏都变为「NO」；该文件的差异块落在 C2-07 的范围内；与 `d2fef42` 不同的文件 1 个。
- `--mutate-class1`：把同一文件第一类单元 C1-004 的一个 `assert_eq(` 同样改动。结果：筛选表不变；文件级比对报出 1 个落在所列第二类范围之外的块（基线第 1022 行）。

**R-04（第 5 条）。** 先只改 `src/runtime` 的 16 个文件、165 处，在工作树上运行 `bash r04-runtime-first.sh`：
- 两个目标的 `moon check --deny-warn` 退出码都是 0；
- `moon test -p fluxionlab/axiom/runtime` 在 native、js 上都是 96/96，退出码 0。

然后改其余 90 个文件、2296 处，`moon fmt`、`moon info`，两个目标的 `moon check --deny-warn` 退出码都是 0。除调用之外不得不改的测试：0 个。

**CI。** `bash scripts/ci.sh` 在 `652d219` 上运行，退出码 0，墙钟 156 秒，测试数 82 / 843 / 810，与第 (1a) 步相同（`ci.txt`）。

**门禁。** `bash gates.sh 652d219 <暂存目录>`，整体退出码 0。29 条命令中 28 条退出码 0；另 1 条退出码 1，是 `.mbti` 差异的 grep 没有匹配，即本步 `.mbti` 无改动。各节结果：
- `moon info && moon fmt` 之后 `src/` 与 `README.mbt.md` 无差异。
- 测试支撑边界：(i)–(vi) 各节与第 38 圈 A 路验收者的 `acceptor/gates-own.txt` 用命令比对（`gates-vs-c38.sh`，输出 `gates-vs-c38.txt`）。
  - 唯一的差别在 (iii)：多出 6 行，即 4 个包在 `for "test"` / `for "wbtest"` 块的导入。这是改写条件第 1 条要求的。
  - 主导入块仍只有 `src/runtime/moon.pkg`。
- `@kernel.Cap`：65 行，五种泄漏形态各为 0。
- `06-new-pub-lines.sh`：缺失 0。
- `07-ungated-storage-symbols.sh`：0。
- `evidence/cycle-34/outsider.py`：两个目标各 13 例，失败 0。
- `acceptor/outsider_ts.py`：两个目标都 4/4 符合预期。
- `population.md`：未改。
- 锁定的划分：`test-changes.md` 自 `d2fef42` 起删除的行为 0；以 `| C2-` 开头的行仍是 66 个，`| C1-` 仍是 273 个，筛选表 60 行以 `| 筛 C2-` 开头（`gates-vs-c38.txt` 末节）。

## 3. 进度量

`direct-write-units(down)`：339 → 6。来源是上面的普查，在 `652d219` 上用 `census.py … m05` 得出，两个目标相同（`census/652d219-m05-native-rounds.txt`、`division/summary.txt` 第 2 行）。

## 4. 向主 agent 的提问

无。

## 5. 偏离与说明

- **outsider.py 的工作目录。** `evidence/cycle-34/outsider.py` 把工作目录写死在暂存目录下另一个角色的子目录里。本步不读写别的子目录，所以 `gates.sh` 先复制一份，只把这个路径改到本角色的暂存子目录之下，再运行这份副本。`gates.txt` 里有两者的 `diff`：只差 2 行，即这一个路径的新旧两行。第 38 圈验收者的做法相同（`acceptor/02-checks.txt`「scratch path changed only」）。
- **第一类表的 `296daad` 行一栏。** 本步之后，第 (1a) 步表中按 `296daad` 记的行号对 `652d219` 不再成立，因为 `moon fmt` 重排了换行。B 类判据与筛选表都只用基线行，那两张表锁定，本步未改。筛选表另给了还原后的行范围。
- **`rev_compare.py` 读 `test-changes.md`。** 它只读以 `| C1-`、`| C2-` 开头的行。筛选表各行以 `| 筛 C2-` 开头，不会被读入。第 38 圈验收者的 `acceptor/compare.py` 要求第 6 栏是数字，也不会读入这些行。
- **R-04 的第一阶段工作树没有提交。** 重建它的三条命令写在 `r04-runtime-first.sh` 文件头，从 `d2fef42` 起做。
- **README 的普查单元数** 由 `classify.py` 得出，它同时读 M-06 的普查表。这张 M-06 表只在 native 上取，只用来归单元。

## 6. 实际投入

- 派发提交 `d2fef42` 在 22:47:56，本角色第一条带时刻的命令在 22:49。
- 步提交 `652d219` 在 22:50，证据提交 `6b0345e` 在 22:55，提案初稿 `effa479` 约 22:58。
- 顾问之后的修正 `14706d6`、`707aff6` 在 23:01；最后一个提交的时刻见 `git log`。
- `ci.sh` 跑 1 次，156 秒。普查跑 3 次：m05 两个目标、m06 native。`rev_compare.py` 的三种运行各跑 3 遍。`gates.sh` 跑 2 次：修正前、修正后。
- 预计是 30–60 分钟。实际按时刻，从派发提交到最后一个提交约 15 分钟，读入在内。

## 7. 下一步与请求

- 下一步由验收者定。按设计第 6 节 M-05 的建议排法，是 M-05 第 (5) 步：README 的 6 个单元改经交互派发，作「迁到交互派发」这一写法的校准批；同一步删除 7 个直写方法与 2 个转发，并按 D-07 把方法体搬入 `TestWriter`，HX-133–HX-139 第 7 栏随之改写。
- M-05 未完成，不标 `待审`。
- 没有复评或换量的请求。

## 8. 顾问

在本文件与 `retro-entry.md` 写完之后、最后一次提交之前调用一次。意见与处理见 `retro-entry.md`。
