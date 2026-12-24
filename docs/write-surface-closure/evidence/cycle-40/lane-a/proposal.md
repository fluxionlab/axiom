# 工作者提案（第 40 圈 A 路，M-05 第 (5) 步）

- **执行者。** Claude Opus 5.5 high，新起。
- **工作位置。** 本路 worktree，分支 `claude/charming-noyce-71b73c-lane-a`，起点 `aefaae5`。
- **提案的位置。** 按设计契约 1 C 类「工作者提案的位置」写在本文件。本路不写验收记录、`retro.md`、状态头与账本。

**提交。**
- `d9076f6`：步提交。改 6 个文件：`README.mbt.md`、`src/facade.mbt`、`src/runtime/controller.mbt`、`src/runtime/test_writer.mbt`，以及两个 `.mbti`。
- `0de7523`：`population-additions.md` 的 HX-132–HX-139、`test-changes.md` 的两节、本目录的脚本与输出，以及本文件与 `retro-entry.md` 的初稿。
- `6912844`：顾问意见之后的修正（见 `retro-entry.md`「顾问意见与处理」）。
- 最后一个提交只改本文件与 `retro-entry.md`。

## 1. 修改的文件与条目

**步提交 `d9076f6`**（`git diff --stat aefaae5 d9076f6`，在 `gates.txt`「commit」一节）

- `src/runtime/controller.mbt`：删除 `Controller` 的七个直写方法 `create_fact`、`create_facts_batch`、`update_fact`、`delete_fact`、`create_relation`、`update_relation`、`delete_relation`，连同它们的 `///|` 与文档注释。
- `src/facade.mbt`：删除 `ManagedRuntime::create_fact`、`ManagedRuntime::create_facts_batch`。
- `src/runtime/test_writer.mbt`：七个 `TestWriter` 方法的方法体换成被删方法的方法体，原样搬入（D-07）。
  - 与被删方法块（`652d219` 上，`///|` 到 `}`）相比，每个方法只差三行：
    - 方法名的接收者类型；
    - `self` 参数的类型；
    - 在首行加的 `let self = self.controller`。
  - 文档注释与被删方法的逐字相同。
  - 类型注释改写为「搬入后的方法体做什么」，不再写「只转交」。
  - `Controller::test_writer` 未改。
- `README.mbt.md`：C2-01–C2-06 共 15 处直写改为派发本单元新声明的公开 `Create` 交互。逐组处置见 `test-changes.md`「M-05 第 (5) 步：README 六个单元迁到交互派发」。
- `.mbti`（`gates.txt`「.mbti lines changed」一节）：只删去下面 9 行，没有新增行。

```
src/pkg.generated.mbti
-pub async fn ManagedRuntime::create_fact(Self, String, Map[String, @driver.SqlValue]) -> @storage.Record raise @runtime.RuntimeError
-pub async fn ManagedRuntime::create_facts_batch(Self, String, Array[Map[String, @driver.SqlValue]]) -> Array[@storage.Record] raise @runtime.RuntimeError
src/runtime/pkg.generated.mbti
-pub async fn Controller::create_fact(Self, String, Map[String, @driver.SqlValue]) -> @storage.Record raise RuntimeError
-pub async fn Controller::create_facts_batch(Self, String, Array[Map[String, @driver.SqlValue]]) -> Array[@storage.Record] raise RuntimeError
-pub async fn Controller::create_relation(Self, String, String, String, properties? : Map[String, @driver.SqlValue]) -> @storage.Record raise RuntimeError
-pub async fn Controller::delete_fact(Self, String, @storage.MatchExp) -> Array[@storage.Record] raise RuntimeError
-pub async fn Controller::delete_relation(Self, String, String, String) -> Array[@storage.Record] raise RuntimeError
-pub async fn Controller::update_fact(Self, String, @storage.MatchExp, Map[String, @driver.SqlValue]) -> Array[@storage.Record] raise RuntimeError
-pub async fn Controller::update_relation(Self, String, String, Map[String, @driver.SqlValue]) -> @storage.Record raise RuntimeError
```

**文档**
- `population-additions.md`，HX-133–HX-139：
  - 第 4 栏的位置改为 `d9076f6` 上的 `.mbti` 行与 `test_writer.mbt` 行；
  - 第 5 栏写搬入后的方法体到达汇点的调用；
  - 第 7 栏把「方法体只转交」改为「被删方法体原样搬入，只差取得接收者的三行」，证据是 `move-compare.txt`。
  - 分类「测试支撑例外」与处置「例外（P-5 (b)）」未改。
  - HX-132（`Controller::test_writer`）只改第 4 栏的位置：它的 `.mbti` 行由 441 移到 436。
- `test-changes.md`：
  - 第二类加「M-05 第 (5) 步：README 六个单元迁到交互派发」一节，写人口、改写方式、逐组处置表与合计；
  - 「可执行文档」加「M-05 第 (5) 步」一小节，说明 README 的这 6 个单元按第二类处置。
  - 锁定的 C1-001–C1-273、C2-01–C2-66 与筛选表（筛 C2-07–筛 C2-66）未改。
- 没有新增测试文件，「新增测试文件」一节未改。

**本目录**

| 文件 | 内容 |
|---|---|
| `01-delete-before-readme-{native,js}.txt` | 只删九个方法、README 尚未改写时的编译器人口：15 处 `[4015]`，全在 README，两个目标位置相同 |
| `move_compare.py`、`move-compare.txt`、`move-compare-neg.txt` | D-07 搬移的比较命令、正向输出、负对照 |
| `discrimination.sh`、`discrimination.txt` | `test_writer_test.mbt` 的三个判别变体，施加在搬入后的方法体上 |
| `readme_probes.sh`、`readme-probes.txt` | README 改写的三个探针与三个负对照 |
| `readme-checks.txt` | README 中不得出现的写法的计数；未还原的 README 差异块与单元范围 |
| `rev_compare.py`、`rev-compare.txt`、`rev-compare-neg.txt` | 契约 3 B 类与筛选表 |
| `census.txt` | `direct-write-units` |
| `gates.sh`、`gates.txt`、`gates-vs-c39.txt` | 门禁，以及与第 39 圈工作者输出的比较 |
| `gates38-on-d9076f6.txt`、`gates38-compare.txt` | 验收记录点名的第 38 圈 `gates.sh` 在步提交上的输出，以及与点名参照的比较 |
| `ci.txt` | CI 摘要 |

## 2. 验证命令与退出码

**第 1 条（README 的 6 个单元，15 处）。**
- 逐组处置写在 `test-changes.md` 的新节。15 处都是「迁到交互派发」，在原单元内迁移。
- README 与基线 `e225a67` 的差异块有 39 个，都落在 C2-01–C2-06 的基线行范围内，其中两块是已登记的 314、322 行，范围外 0 块。两种取法结果相同：
  - 未还原的 `git diff -U0 e225a67 d9076f6 -- README.mbt.md`，见 `readme-checks.txt` 末节；
  - 还原后的比较，见 `rev-compare.txt` 的「README.mbt.md」一段。
- `readme-checks.txt`：`@test_support`、`TestCap`、`@kernel.Cap`、`test_writer`、`TestWriter` 各 0 次；`wctx.` 以外的直写调用 0 处。
- `readme-probes.txt`：
  - 探针 1：第二次同键派发的 `Workspace` 变更为 0，`latest_record` 为 `None`。
  - 探针 2：两行事件取走 `rec_1`、`rec_2`，自动 ID 是 `rec_3`。
  - 探针 3：`CreateStudioOwner` 事件行的 `payload_json` 只有 `display_name`。
  - 负对照：
    - 去掉 `identity`，第 277 行报 `2 != 1`；
    - 去掉 `CheckConstraint`，第 300 行的断言失败（改动后的文件少 8 行，输出里报在第 292 行）；
    - 把内联上限改大，第 484 行失败。
  - 每项之后 `git checkout` 还原。最后 README 的 7 个测试全部通过。

**第 2 条（删除与 `.mbti`）。**
- `moon check --target native|js --deny-warn`：退出码都是 0，诊断 0 条（`census.txt`）。
- `.mbti` 差异如上，只删 9 行，没有新增。
- `gates.txt`：
  - (v)：删除的 9 行在所有 `.mbti` 中剩 0 行；
  - `TestWriter` 的 7 行与 `652d219` 上被删的 7 行，去掉接收者类型后逐字相同（`identical-7`）。
- `direct-write-units`：6 → 0（`census.txt`）。
  - 9 个定义已不存在。`census.py` 在 `git archive d9076f6` 的副本上运行，第一步就退出（退出码 1，「expected 1 occurrence(s) of 'pub async fn Controller::create_fact(' … found 0」，原文在 `census.txt` 末节）。所以编译器人口取普通检查的结果：0 处。
  - 删除前的人口是 `01-delete-before-readme-*.txt` 的 15 处、6 个单元。

**第 3 条（D-07 搬移）。**
- 命令：`python3 -I move_compare.py 652d219 d9076f6`，退出码 0。
  - 7 个方法的差异都只有三行：方法名、`self` 类型、`let self = self.controller`。
  - 允许的删除 14 行、增加 21 行，其他 0。
  - `d9076f6` 上 `Controller::<M>` 的定义剩 0 个。
- 负对照 `--mutate`（在内存里删去 `update_fact` 的 `derived_guard.check_write` 一行）：其他 1 行，退出码 1。
- `population-additions.md` 第 7 栏的修改见上。
- 契约 1 B (2)：处置为删除的成员在八份 `.mbti` 中检索不到。`gates.txt` (v) 对 9 行检索，`deleted-lines-left=0`。另外 `07-ungated-storage-symbols.sh` 为 0，这是 B (3) 一侧的门禁。
- `06-new-pub-lines.sh d9076f6`：MISSING 0；`Controller::test_writer` 与 7 个 `TestWriter::` 对到 HX-132–HX-139。

**第 4 条（契约 3 B 类）。**
- 命令：`python3 -I rev_compare.py d9076f6 <暂存目录>`，退出码 0。脚本是第 39 圈脚本的副本，做了两处改动：
  - 参考提交改为 `aefaae5`（它的 `src/`、`README.mbt.md` 与 `652d219` 相同）；
  - README 的差异块也可落在它的第二类单元 C2-01–C2-06 的范围内。原脚本只认 314、322 两行，本步 README 本身就是第二类改写的对象。
- 结果：
  - 145 个文件里，与 `aefaae5` 上同样还原的结果不同的只有 `README.mbt.md`（1 / 145）。所以非 README 的 144 个文件逐字节相同。
  - 与基线比较：相同 138、不同 3、新增 4；范围外的块 0；不含第二类单元而不同的文件 0。
  - 筛选表 60 个单元：与基线相同 59、不同 1（C2-11，即 M-01 的 W2-B，与以前相同）；与 `aefaae5` 上还原的同一单元比较，60 个都相同。
- 负对照（`rev-compare-neg.txt`）：
  - `--mutate-class2`：C2-07 两栏变为「NO」，与 `aefaae5` 不同的文件 2 个。
  - `--mutate-class1`：报出 1 个落在范围外的块（基线第 1022 行）。
- `test_writer_test.mbt`：
  - `ci.sh` 在 native 与 js 上都通过；
  - `discrimination.txt` 中三个变体在两个目标上各自失败，失败位置分别是第 57、87、74 行；还原后两个目标都通过。

**第 5 条（测试数）。**
- `bash scripts/ci.sh` 在 `d9076f6` 上退出码 0，测试数 82 / 843 / 810，与上一圈相同，没有减少（`ci.txt`）。
- README 仍是 7 个测试块。

**不得回退的门禁**（`gates.sh d9076f6 <暂存目录>`，每条命令的退出码都是 0，输出在 `gates.txt`）
- `moon info && moon fmt`：工作树无改动。
- 测试支撑边界：按验收记录点名的工具与参照比较。在 `d9076f6` 上运行 `evidence/cycle-38/lane-a/gates.sh`，输出 `gates38-on-d9076f6.txt`，比较见 `gates38-compare.txt`：
  - (i) 与第 38 圈 `acceptor/gates-own.txt` 逐字相同；
  - (ii)(iv) 与同一文件只有 `.mbti` 行号不同：`test_writer` 由 441 移到 436，`type TestWriter` 与七个方法由 817–824 移到 810–817，因为其上的七行 `Controller` 被删；
  - (iii) 与第 39 圈 `acceptor/gates38-on-652d219.txt` 只差回显命令里的暂存路径；
  - (v)(vi) 必然改变：(v) 的 `Controller` 一侧已空，(vi) 打印的是搬入后的方法体。验收记录把它们换成第 2、3 条的判据。
- 本路自己的 `gates.sh`（第 39 圈脚本改出）与第 39 圈工作者的 `gates.txt` 也比较过：去掉行号前缀后，唯一的差别是 (v) 的标题行（`gates-vs-c39.txt`）。
- (v)(vi) 按验收记录换成第 2、3 条的检查，见上。
- `@kernel.Cap` 五种泄漏形式都是 0（`mbti_checks.sh`、`02-mbti-leak-checks.sh`）。
- `07-ungated-storage-symbols.sh`：0。
- `evidence/cycle-34/outsider.py` 的副本（只把工作目录改到暂存目录，两者 `diff` 只差 2 行）：native、js 各 13 例，失败 0。
- `outsider_ts.py`：native、js 都是 4/4。
- `06-new-pub-lines.sh`：MISSING 0。
- `population.md`：自 `aefaae5` 起无差异。

## 3. 偏离与需要验收者判定的事项

1. **A1 的断言形式改了（C2-01，基线第 246 行）。**
   - 原断言是 `ws1.id() == ws2.id()`，比较两次直写的返回值。
   - 经派发后，第二次派发由 `Entity.identity` 收敛，不产生变更，`DispatchResult` 里取不到记录（探针 1）。
   - 现改为两条断言：`slug = studio-alpha` 的行恰有 1 行，且它的 `id` 等于第一次所建（第 277–278 行）。负对照去掉 `identity` 后失败。
   - 另一写法是 W2-A 的做法：处理器把 `wctx.create_fact` 的返回值存进外部数组，派发后比较，可保留原断言。对外文档里这样写不自然，所以没有采用。若验收者认为必须保留「第二次写返回同一记录」这一可观察量，可换成这种写法。
   - 「收敛的建行返回已有记录」的已有覆盖写在 `test-changes.md` 该行：
     - C2-23 经 `TestWriter::create_fact` 断言第二次同键建行返回第一次的 `id`。该方法体与被删方法体相同，与 `ActionWriteContext::create_fact` 同经 `insert_entity_row_in_tx`。
     - 存储层另有批内重复键的断言。
2. **F2 的期望值由 `rec_1` 改为 `rec_3`（C2-06，基线第 1235 行）。**
   - 两次派发的 `_InteractionEvent_` 行先取走 `rec_1`、`rec_2`（探针 2）。
   - README 第 1358 行的说明「shared by all entities and internal rows」正是这一行为，第 1414 行加了一句注释。
   - 没有改用 `EventPersistence::Ephemeral` 之类的设置来保留 `rec_1`：那是为了保留数字而改变示例的语义。
3. **README 第 1360 行（基线 1207）仍提到 `Controller::create_fact`。** 这一行在单元范围之外，本步要求 README 的差异只落在单元范围与 314、322 行，所以没改。按 R-08，文档句子在 M-07 第 1 步检索取数。
4. **设计文字。** 设计第 5 节契约 1 B (5)「测试支撑入口的行」一条（`write-surface-closure.md` 第 254 行）仍写「方法体只转交」，在本步之后不再是事实。本路只按验收记录第 3 条改了 `population-additions.md`，没有改设计。
5. **`rev_compare.py` 的 README 规则改了**（见第 2 节第 4 条）。改动写在脚本的 docstring 与该分支的注释里。
6. **`census.py` 不能在步提交上取数。** 原样运行一次，第一步就退出（`census.txt` 末节）：它要求被删符号的定义存在。改为在 `d9076f6` 上直接 `moon check --output-json`，取缺失方法的诊断，结果为 0。删除前的同一人口见 `01-delete-before-readme-*.txt`。
7. **未改的陈旧文字（步提交不重开，以免证据所钉的 `d9076f6` 失效）。**
   - `src/runtime/test_writer_test.mbt` 第 30 行的测试名「forwards all seven writes」：方法体已搬入，不再是转发。
   - `test-changes.md`「新增测试文件」中该文件的一行，已补上搬移后判别对照的出处（`discrimination.txt`），并注明测试名的问题。
   - `Controller::test_writer` 的文档注释（`test_writer.mbt` 第 13–15 行）只说取得写入器与能力参数，仍然成立。
   - `population-additions.md` 与 `test-changes.md` 中检索「只转交」「只有一句」：HX-133–HX-139 之外只有 HX-130（`Controller::read_external_blob`）一处，与本步无关。

## 4. 进度量

`direct-write-units`：6 → 0。来源是 `census.txt`，删除前的人口是 `01-delete-before-readme-*.txt`。

## 5. 下一步与请求

- 本路验收者复验本步。
- 提请主 agent 处理三项：
  - 第 3 节第 4 条的设计文字；
  - 第 3 节第 3 条的 README 文档句子，归入 M-07 第 1 步的取数；
  - 第 3 节第 7 条的测试名，在后续触及该测试文件的步里改。

## 6. 向主 agent 的提问

无。
