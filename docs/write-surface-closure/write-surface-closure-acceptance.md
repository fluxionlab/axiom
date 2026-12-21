# 验收记录

本文件每圈由验收者覆盖写入，保留下面四个常设段落，末尾是提案段。本版由第 23 圈验收者写入（2026-12-21），验收 M-02 第 8 步返工；「下一步要达成的结果」与「完成应绿」由运行期复评 c23 改写。

**结论：`提请复评`。** 第 8 步本身被接受，提请复评的原因是 M-02 的估算失真。

- **第 8 步接受，卡片 1 闭合。**
  - 36 行的取值由「不改」改为「不关闭」。释义只表示本行不由本项关闭，不陈述签名或行为是否改动。
  - 对 36 行逐行成立，核对见 `evidence/cycle-23/acceptance/02-verification.md` 第 2 节：
    - 36 行的归类都不是「本项关闭」；
    - 没有一行被任何决定点名；
    - 举出的三个决定与原文相符；
    - 受 D-13 (iv)、D-14、D-19 改动的行，裁定步都在这些决定落地的里程碑；
    - 21 行「不再裁定」的行，没有一条决定改动它们的签名或行为。
  - 锁定部分逐字不变。检查与复跑结果与上一圈相同，交接合规。
  - M-02 仍是 `开放`：第 9、10 步未做。
- **提请复评的原因：** 任务文件「何时复评」第③种情形，即估算失真。
  - 设计第 7 节的核对点要求 M-02 在第 26 圈末完成，此后只剩第 24–26 圈。
  - 按设计第 6 节的步长，第 9 步约 45 行，至少 5 步；第 10 步 11 行，需 1–2 步。零退回时也要 6–7 圈（`02` 第 6 节）。
  - 账本 N-30 已登记这一事实。复评要定的问题照 N-30。
- **恢复点：** M-02 开放，第 8 步已接受；按现行计划，下一步是第 9 步之一，见「下一步要达成的结果」。复评可以改写它。
- **证据**在 `evidence/cycle-23/acceptance/`：
  - `01-rerun-on-clean-clone.txt`：`12766f6` 上的派生复跑，共 162 段；
  - `02-verification.md`：核对记录，下文按节号引用。
- **读序。** 验收者在建立判据之前读了全文，其中有提案段。本步属派生档，独立性的结构条件不适用，结论全部由命令与原文给出（`02` 第 0 节）。

## 未闭合缺陷

本里程碑没有未闭合的实现缺陷。第 22 圈卡片 1 已闭合，卡片全文见 `1020679` 上的本文件：

- **补救：** 取值改为「不关闭」，释义改写，见 `population.md` 第 1 节 (xv)-4。
- **核对：** `02` 第 1、2 节。
- **逃逸类别：** B（机制正常，缺「取值的释义是否与已定决定一致」这一维），沿用第 22 圈卡片。

### 已核验并锁定保留的条目

- 第 22 圈及以前锁定的内容照旧，以 `1020679`、`690ebe5`、`8406973`、`ab0c455` 与 `b4ded18` 上的本文件为准。
- **本圈新锁定**（此后只读不改）：
  - 附录 H 的 416 行，全部栏位；
  - 第 1 节 (xv) 全文，含 (xv)-1 的计数、(xv)-2 的取值集合与 (xv)-4 的释义；
  - 附录 H 引言的计数行；
  - `disposition.py` 与 `population-head.tmpl` 在 `12766f6` 上的内容。
- **暂不锁定：** TR-127 的裁定步。它只是暂定；M-03 末裁定时可以移动，见第 22 圈「不阻塞的记录」第 1 条，以 `1020679` 上的本文件为准。
- **仍然带条件锁定：** HX-085、HX-086，条件是 TR-100、TR-101 的归类（第 10 圈起）。

### 不阻塞的记录

1. **「不关闭」这一取值不在契约列出的取值之内**（`02` 第 5 节）。
   - 契约 1 C 类对已锁定的行只写「照抄其归类与处置」。这 36 行没有处置可抄，需要一个非空的取值。
   - 第 22 圈的补救点名了这种做法，目的得到满足。
   - 复评若改写契约 1 C 类的处置清单一条，可以顺带把它写进取值表。
2. **沿用的记录**照旧，内容以 `1020679` 上的本文件为准：
   - 第 22 圈第 1–3 条：TR-127 的裁定步、P1 迁移组的簿记写、核对点预计错过（第 3 条即本圈提请复评的事实）；
   - 第 20 圈第 2–4 条；
   - 第 18 圈第 3、4 条；
   - 第 14 圈第 4–6 条；
   - 第 12 圈第 2、3 条；
   - 第 9 圈第 1 条。
   
   它们留给 M-03 开工前与 M-07 第 (2) 步。

## 根因与范围

- **上一圈预期的核对**（第 22 圈写的三条）：
  1. 36 行的新取值与释义逐行与已定决定相符，卡片 1 闭合。**命中**，见 `02` 第 2 节。
  2. 逐字比对 0 处差异，`check` 为 `violations 0`。**命中**，见 `02` 第 1、3 节。验收者自己的逐行解析得到：380 行整行相同，36 行只有处置栏不同，列出的各节逐字节相同。
  3. 返工首验接受。**命中。**
  - **预计投入：**
    - 工作者 10–20 分钟。执行环境报告约 5 分钟、12 次工具调用（主 agent 的派发记录），低于预计；工作者自估约 15 分钟。三条预期都命中。
    - 验收者 10–15 分钟。实际约 10 分钟，11:27 至约 11:37，其中派生复跑 3 分钟，在后台与逐行对照并行。**命中。**
- **逃逸与范围。** 卡片 1 的同类普查沿用第 22 圈：本步新设的全部取值与规则释义，没有别的同类。本圈只改了这一个取值的名称与释义，没有引入新的取值。
- **复现与结构。** 本圈没有新缺陷，不涉及同因复发。

## 下一步要达成的结果

**本节由运行期复评 c23 改写**（账本「结论 · 运行期复评 · c23」）。复评取消了上一版的「M-02 第 9 步之一」：第 9、10 步移入 M-04 第 (2a)(2b) 步，上一版列的 6 个写声明是第 (2a) 步的首批。

下一步是 **M-02 收口与 M-03 第 (1) 步**：同一个工作者，第 25 圈一次验收。

**A. M-02 收口。**
- 工作者在改动 `src/` 之前，在本步改动 `src/` 之前的最后一个提交（下称「收口提交」；它与复评 c23 的提交只差派发记录）上运行 M-02 的验收命令，输出放 `evidence/cycle-25/m02-closure/`：
  - `bash docs/write-surface-closure/evidence/cycle-6/01-rerun.sh`，162 段；
  - `disposition.py check`；
  - P1 的 `base` 与 `all` 两种运行（`population.md` 第 1 节 (xvi)-1、-2）。
- 然后在提案段与本圈 `retro.md` 工作者条目里标 M-02 `待审`（同 M-01 第 4 步的做法；工作者不改设计正文）。
- 验收者在收口提交的干净克隆上复跑这三项（不是在本步最后一个代码提交上：M-03 改动 `src/` 之后，派生输出按构造会变），核对三件事：
  - 162 段的退出码与 `evidence/cycle-23/acceptance/01-rerun-on-clean-clone.txt` 逐段相同；
  - `violations 0`；
  - P1 两种运行与 `evidence/cycle-22/p1-base-output.txt`、`p1-output.txt` 逐行相同。
- 成立则：M-02 标 `已完成`，R-05 标已退休，`current-milestone` 改为 M-03；以 M-03 进度量的实测初值 `progress redefine`，即 `ungated-storage-symbols(down)`，在复评 c23 的提交上应为 51（设计第 6 节）；再记第 (1) 步之后的实测值。

**B. M-03 第 (1) 步：内部能力包与存储写方法加闸（门禁主导档）。** 依据 D-01、D-02、D-03。要成立的是：
1. `src/internal/kernel` 存在，内含抽象类型 `Cap` 与唯一的铸造函数 `Cap::mint()`。
2. 3.6 的 44 个存储写方法在 `src/storage/pkg.generated.mbti` 中的签名都含 `@kernel.Cap`（契约 1 B (3)）。名单由 `population.md` 第 1 节 (vi)-4 的命令取得。
3. 八份非内部 `.mbti`：
   - D-02 的五种泄漏形态为 0（B (4)）；
   - 与 `e225a67` 的差异中新增的每一行 `pub` 都对应人口文档里的一行（B (5)）。
4. `@kernel.Cap` 在非测试、非内部包里只作调用实参与函数参数声明出现（B (7) 第三条）。`Cap::mint()` 的非测试调用点由命令列出、存进 `evidence/cycle-25/`，供 M-04 的 B (7)，本步不判。
5. 门禁：
   - `bash scripts/ci.sh` 退出码 0，测试数 82 / 840 / 807 不变；
   - `moon info && moon fmt` 后工作树无差异；
   - 不创建 `moon.mod.json` / `moon.pkg.json`；`src/write_model_prototype/` 不改。
6. 契约 3 B 类：
   - 本步改动的测试文件与可执行文档，删去能力实参并 `moon fmt` 之后，与 `e225a67` 逐字节相同；
   - M-01 改过的文件，剩余差异只落在 `test-changes.md` 的第二类行范围内；
   - 反向替换脚本存 `evidence/cycle-25/`。
   - R-09 的分支：反向还原后与基线不同的测试文件超过 10 个，提请复评。

**完成条件：** A、B 成立，检查点提交存在。提案段与本圈 `retro.md` 工作者条目照旧放在最后一个单独的提交里。本步不是语义裁定步，独立性的可核对条件不适用。

**下一圈的预期：**
1. M-02 收口的三项复跑与第 23 圈逐段、逐行相同，M-02 标 `已完成`。
2. 44 个存储写方法全部带 `@kernel.Cap`；`ci.sh` 退出码 0、测试数不变；反向替换后与基线不同的测试文件 0 个。
3. 首验接受。

**预计投入：**
- 工作者 60–120 分钟。F-6 切片二给 2 个方法加闸，447 处调用点由编译器驱动的脚本 3 轮改完；本步 44 个方法。
- 验收者 30–45 分钟，含干净克隆上的 `ci.sh`（约 3 分钟）与反向替换核对。

## 门禁

- **不得退化**（复评 c23 按提交分开写）：
  - **在收口提交上**（M-02 的派生类门禁只在这里核对）：
    - `population.md` 的每条派生命令（`evidence/cycle-6/01-rerun.sh`，162 段）可复跑，退出码与 `evidence/cycle-23/acceptance/01-rerun-on-clean-clone.txt` 逐段相同；
    - 生成脚本的输出与 `population.md` 逐行相同，`Self` 覆盖命令的 `MISSING` 为 0，`row-ids.tsv` 与人口的编号差集为空；
    - 附录 F 可达集复算 0 处不符，附录 G 反向核对 0 处未归到，`writeset-edges-identical`；
    - `disposition.py check` 为 `violations 0`；P1：`p1-backtest-identical`、`p1-output-identical`；
    - 第 3 节与 `299e127` 逐字节相同。
  - **在 M-03 的步提交上：**
    - `bash scripts/ci.sh` 退出码 0，测试数 82 / 840 / 807 的每一处变化都对应 `test-changes.md` 的一条；
    - 九份 `.mbti` 对 `Controller::atomic_*`、`BusinessTransactionScope::atomic_*` 的检索保持 0；
    - 契约 1 B (2)–(5) 对本步落地的行成立；
    - `population.md` 与 `evidence/cycle-6/` 不改。派生在 `src/` 改动之后不再与锁定的人口逐段相同，这是预期；下一次重跑在 M-04 第 (7) 步（P1 与三份清单）与 M-07 第 (2) 步（全部人口）。
  - **本文件。** 提案段之前的内容只由验收者或评审改，由 hunk 核对命令判定。
- **当前应红**（用台账里的复跑命令）：
  - 在 `e225a67` 的检出上拷入探针复跑（台账写的复跑方式），结论不受本任务改动影响：H-3 2/2（第 289 行）；H-4 4/4（第 216 行）；`ActionWriteContext` 的 H-1 4/4（第 422 行）与 H-2 4/4（第 319、327 行）。
  - 在 HEAD 上：含 `Controller` 或作用域格子的三份探针编译失败，共 12 处 `[4015]`（与第 5–23 圈相同）。M-03 第 (1) 步之后另有一处预期的变化：`evidence/cycle-3/atomic_write_unowned_global_key_downstream_probe_test.mbt.txt` 的正对照调用 `ctrl.storage.set_global_value_in_tx`（第 189 行），该方法加闸后这份探针在 HEAD 上也编译失败。台账写明它的正对照用到加闸符号、只放 `evidence/`，基线上的复跑不变。
- **完成应绿：**
  - M-02 收口：上文 A 的三项复跑与第 23 圈相同。
  - M-03 第 (1) 步：上文 B 的第 1–6 条。
  - M-03 至 M-07 的完成应绿照设计第 6 节（复评 c23 把第 9、10 步的事实表移入 M-04）。

## 工作者提案

M-02 收口与 M-03 第 (1) 步（第 25 圈工作者一侧），工作者 Claude Opus 5.5 high（新起）。提交依次是：
- `a54b1dd`：收口复跑的证据；
- `254b1e4`：步提交，改 `src/`；
- `9754745`、`5528013`：本步证据；
- `c049245`：允许变更清单；
- `c0cce4b` 与其后单独的最后一个提交：本段与 `retro.md` 工作者条目。这两个提交只改这两个文件，最后一个提交是对前一个的更新。

**M-02：标 `待审`。**

1. **收口提交是 `14e37d2`**，即派发时的 HEAD，三项复跑都在它上面运行，当时工作树干净。`14e37d2` 与复评 c23 的第二个提交 `eb1fd76` 之间只差主 agent 的派发记录 `14e37d2`：`git diff --stat eb1fd76 14e37d2` 只有 `retro.md`，派生输入不在其中。`a54b1dd` 只新增 `evidence/cycle-25/m02-closure/`。
2. **复跑结果**，在 `evidence/cycle-25/m02-closure/` 下，说明见 `00-summary.txt`：
   - `01-rerun.txt`：`bash docs/write-surface-closure/evidence/cycle-6/01-rerun.sh`，退出码 0，墙钟 3 分 09 秒，共 162 段。`exit=` 序列与 `evidence/cycle-23/acceptance/01-rerun-on-clean-clone.txt` 逐段相同。临时目录名归一后，全文只差首行 HEAD，以及对方文件里那段 17 行的 git 分离检出提示。
   - `02-disposition-check.txt`：`violations 0`。
   - `03-p1-base-output.txt` 与 `evidence/cycle-22/p1-base-output.txt` 逐行相同；`04-p1-all-output.txt` 与 `evidence/cycle-22/p1-output.txt` 逐行相同。两者都在 bash 下运行（`population.md` 第 1 节 (xvi)-1）。
   - 先在 zsh 下误跑过一次：检查名列表没有被切分，输出不同。那次的输出没有保留。

**M-03 第 (1) 步。**

3. **改动的文件**，在 `254b1e4`：
   - 新增 `src/internal/kernel/`，含 `kernel.mbt`（抽象类型 `Cap` 与 `Cap::mint()`）、`moon.pkg`（`native+js`）与 `pkg.generated.mbti`。
   - `src/storage` 有 7 个源文件，44 个方法定义各在 `self : ERStorage,` 之后加一行 `_cap : @kernel.Cap,`。`pkg.generated.mbti` 的变化是 44 行签名与一行导入。
   - 内核非测试代码中的调用点：storage 包 4 个文件，runtime 8 个，async_computations 2 个，migration 2 个。
   - 测试文件 59 个。它们作为第一类写进 `test-changes.md`，在「M-03 第 (1) 步」一小节，提交是 `c049245`。该节写明取数命令、唯一的记号与证据位置。
   - 6 份 `moon.pkg`：storage、runtime、async_computations、migration 在主导入块导入 `internal/kernel`；computations 与根包在 `for "test"` 块导入。
   - 两份 `README.mbt.md` 与 `src/write_model_prototype/` 不调用这 44 个方法，没有改动。
4. **做法。**
   - 名单由 `population.md` 第 1 节 (vi)-4 的命令取得：44 行，`MISSING` 0，见 `gate/sw44-names.txt`。
   - 定义由 `gate/add_cap_param.py` 改写：44 处，缺 0。
   - 调用点由 F-6 切片二的 `gatefix.py` 原样改写：6 轮，共 977 处，最后一轮 0 个报错，见 `gate/gatefix-log.txt`。
   - 调用处一律写 `@kernel.Cap::mint()`。加闸方法体内转调另一个加闸方法时，同样铸造，不转传参数，所以 44 个参数都名为 `_cap`。
5. **验证命令与结果**，在 `evidence/cycle-25/gate/`，索引见 `00-summary.txt`：
   - `bash scripts/ci.sh`（在 `254b1e4` 上）：退出码 0，测试数 82 / 840 / 807 全部通过，墙钟 153 秒（`06-ci-summary.txt`）。之后 `git status --short -- src` 为空。
   - `02-mbti-leak-checks.sh`：覆盖全部 9 份非内部 `.mbti`。D-02 的五种形态各为 0；含 `@kernel.Cap` 的 44 行都是 `Self, @kernel.Cap, …` 形式的方法签名。
   - `03-new-pub-lines.sh`：与 `e225a67` 比，非内部 `.mbti` 新增 45 行。其中 44 行 `pub`，各对应一个 SW 编号，`MISSING` 0；另 1 行是导入。
   - `04-cap-positions-and-mint-sites.sh`：非测试、非内部源码中含 `kernel.Cap` 的行共 146 行：参数声明 44 行，调用实参 `@kernel.Cap::mint()` 102 行，其它形式 0 行。102 个铸造点逐个列出，按包为 storage 20、runtime 57、migration 19、async_computations 6，供 M-04 的 B (7) 使用，本步不判。
   - `05-reverse-compare.sh`：在工作树的副本上对 61 个文件执行 `05-reverse.py`，再运行 `moon fmt`，然后与 `e225a67` 逐字节比对。这 61 个文件是自 `e225a67` 以来改动或新增的全部测试文件与可执行文档。结果：
     - 58 个相同；
     - 1 个新增，是 M-01 的新文件；
     - 2 个不同，是 M-01 改过的两个文件，剩余的块头旧侧都落在 `test-changes.md` 第二类的 W2-A、W2-B、W2-C 范围内；
     - 本步动过的那一个 M-01 文件，反向还原后与 `a54b1dd` 上的版本逐字节相同。

     只因本步而与基线不同的测试文件为 0 个（R-09 的阈值是 10）。
   - 九份 `.mbti` 中检索 `Controller::atomic_*`、`BusinessTransactionScope::atomic_*`，结果为 0。
6. **进度量。** `ungated-storage-symbols`：`a54b1dd` 上为 51（44 + 7），`254b1e4` 上为 7。命令是 `bash docs/write-surface-closure/evidence/cycle-25/gate/07-ungated-storage-symbols.sh [rev]`，输出在 `07-ungated-storage-symbols.txt`。剩下的 7 个是 `Controller.storage`、`driver()`、`read_replica_driver`、`with_transaction`，以及 D-16 的三个访问器，属第 (2)(3) 步。
7. **第 3 圈的全局键探针在 HEAD 上的预期变化。** 把 `evidence/cycle-3/atomic_write_unowned_global_key_downstream_probe_test.mbt.txt` 拷入 HEAD 的草稿副本，执行 `moon check`，结果是 8 个错误：
   - 4 个 `[4015]`，在第 260、265、273、278 行，与第 5–23 圈相同；
   - 4 个在第 189 行，即正对照 `ctrl.storage.set_global_value_in_tx`，现在要求 5 个实参。

   输出在 `gate/08-cycle3-probe-at-head.txt`。基线上的复跑没有执行。
   - 未创建 `moon.mod.json` / `moon.pkg.json`：`git ls-files | grep -E 'moon\.(mod|pkg)\.json'` 为空。
8. **偏离某项做法：** 无。
9. **向主 agent 的提问：** 无。
10. **实际投入：** 约 60 分钟（自估），其中派生复跑约 3 分钟、门禁约 3 分钟，都在后台运行。
11. **下一步：** 按验收记录与设计第 6 节，下一步是 M-03 第 (2) 步。
