# 验收记录

本文件每圈由验收者覆盖写入，保留下面四个常设段落，末尾是提案段。本版由第 25 圈验收者写入（2026-12-21），验收 M-02 收口与 M-03 第 (1) 步。

**结论：`接受`。**

- **M-02 标 `已完成`**，R-05 已退休（设计第 4 节、第 7 节表已改；状态头 `milestones 2/7`、`risks 4/11`、`current-milestone M-03`）。
  - 收口提交是 `14e37d2`：它与复评 c23 的 `eb1fd76` 之间只差 `retro.md` 的派发记录，派生输入不变。
  - 验收者在 `14e37d2` 的干净克隆上复跑三项，全部与第 23 圈相同（`evidence/cycle-25/acceptance/01`、`02`）：
    - `01-rerun.sh` 共 162 段，`exit=` 序列与 `evidence/cycle-23/acceptance/01-rerun-on-clean-clone.txt` 逐段相同。全文在临时目录名归一后只差两处：首行的 HEAD，以及分离检出提示里的提交号。墙钟 188 秒。
    - `disposition.py check` 为 `violations 0`。
    - P1 的 `base`、`all` 两种运行在 bash 下与 `evidence/cycle-22/p1-base-output.txt`、`p1-output.txt` 逐行相同。
- **M-03 第 (1) 步接受。** 「下一步要达成的结果」B 的第 1–6 条，验收者在 `aeb6e9c` 的干净克隆上用自己的命令逐条核对，全部成立。`aeb6e9c` 的 `src/` 与步提交 `254b1e4` 相同。
  1. `src/internal/kernel` 里只有抽象类型 `Cap`（`.mbti` 中是 `type Cap`，不带 `pub`）和 `pub fn Cap::mint() -> Self`。
  2. 44 个名字取自 `population.md` 第 3 节 SW-001–SW-044 的符号栏，不用工作者的名单。它们在 `src/storage/pkg.generated.mbti` 中的签名全部是 `(Self, @kernel.Cap, …)`；带能力参数的方法集合恰好等于这 44 个。与 `e225a67` 的旧签名相比，新签名只多插入了 `@kernel.Cap, ` 一处（`04`）。
  3. 九份非内部 `.mbti` 中只有 `src/storage` 提到 `kernel`：45 行，即 44 行方法签名加 1 行导入。D-02 的五种泄漏形态为 0。与 `e225a67` 相比新增 45 行：44 行 `pub` 都是 SW 行，1 行是导入。删去的 48 行是 44 个旧签名，加 M-01 删除的 4 个原子写方法。
  4. 非测试、非内部源码中含 `kernel` 的 147 行分三类：
     - 44 行参数声明 `_cap : @kernel.Cap,`，都在 44 个 SW 方法的定义里；
     - 102 行 `@kernel.Cap::mint()`，都处于调用实参的位置；
     - 1 行文档注释，与能力无关（`compliance.mbt:1296` 里的「erasure kernel」）。
     
     storage 包里的 20 个铸造点都在加闸方法体内。
  5. 门禁：
     - `bash scripts/ci.sh` 退出码 0，测试 82 / 840 / 807 全部通过，墙钟 172 秒；
     - 跑完 `ci.sh` 与 `moon info && moon fmt` 之后，`git status` 都为空；
     - 没有 `moon.mod.json` / `moon.pkg.json`；
     - `src/write_model_prototype/` 与 `e225a67` 相比没有差异；
     - `src/core/moon.pkg` 不导入 `internal/kernel`（`03`）。
  6. 契约 3 B 类：验收者另写了一个反向替换（`revcmp.sh`，perl 去掉能力实参后 `moon fmt`），不用工作者的脚本（`05`）。范围是自 `e225a67` 以来改动或新增的 61 个测试文件与可执行文档：
     - 58 个与基线逐字节相同；
     - 1 个是 M-01 新增的文件；
     - 2 个是 M-01 改过的文件（W2-A/B、W2-C）。它们反向还原后与 `a54b1dd` 上的版本逐字节相同，所以剩余的差异就是第 5 圈已裁定的第二类范围，本步没有在其中增加任何东西。
     - 只因本步而与基线不同的文件为 0 个，R-09 的分支没有触发。
     - `test-changes.md` 新增的一节列出 59 个文件，与 `git diff --name-only a54b1dd 254b1e4` 的测试文件相同。
     - 另外核对了本步改动的 19 个非测试源文件：去掉能力参数行与能力实参后，与 `a54b1dd` 逐字节相同。本步的产品代码改动只是机械地加闸。
- **进度量**：换为 `ungated-storage-symbols(down)`。验收者自己的计数是 `14e37d2` 上 51（44 + 7）、`aeb6e9c` 上 7。剩下的 7 个是 `Controller.storage`、`Controller::driver`、`Controller::read_replica_driver`、`@driver.with_transaction`，以及 D-16 的三个访问器。
- **不在本步完成条件之内的抽查**（`07`）：在 workspace 里放一个模块之外的模块，结果如下：
  - 只拿句柄做读，编译通过；
  - 不带能力调用 `create`、`set_global_value`，在攻击者代码处编译失败（`[4080]`）；
  - 导入 `internal/kernel`，报「Cannot import internal package」。
  
  这只是抽查。契约 1 A 类第 (1)(2)(3) 段（含对每个写方法各写一个钩子调用）仍在 M-03 标 `待审` 时交出。
- **读序。** 验收者在建立判据之前读了全文，其中有提案段。本步是门禁主导档，独立性的结构条件不适用；上面每一条结论都来自验收者自己的命令。
- **提交形态**（主 agent 派发记录交由验收者判定）：
  - 提案段与工作者条目分在 `c0cce4b` 与 `338f86b` 两个提交里，两者各只改 `retro.md` 与本文件；中间隔着两个证据或清单提交，即 `5528013`、`c049245`。
  - 完成条件「放在最后一个单独的提交里」按字面由 `338f86b` 满足。这条条件的目的是让语义裁定步的验收者能只读父提交。本步不是语义裁定步，不受影响。
  - 本文件提案段之前的内容，自 `eb1fd76` 以来没有被工作者改动：hunk 只有 `@@ -145,25 +145,54 @@`，在提案段之内。
- **证据**在 `docs/write-surface-closure/evidence/cycle-25/acceptance/`，下文按文件编号引用：
  - `01`：收口提交上的派生复跑；
  - `02`：收口核对；
  - `03`：`ci.sh` 摘要；
  - `04`：加闸与泄漏；
  - `05`：反向替换；
  - `06`：探针在 HEAD 上的编译；
  - `07`：模块之外的抽查；
  - 另有脚本 `revcmp.sh`、`revsrc.sh`、`probes.sh`、`outsider.sh`。

## 未闭合缺陷

本圈没有新的实现缺陷，也没有未闭合的卡片。第 22 圈卡片 1 已在第 23 圈闭合。

### 已核验并锁定保留的条目

- M-02 已完成。`population.md`、`evidence/cycle-6/` 的派生输入，以及 `disposition.py`、`population-head.tmpl`，按 `14e37d2` 上的内容锁定，此后只读。
  - 派生在 `src/` 改动之后不再与锁定的人口逐段相同，这是预期。
  - 下一次重跑在 M-04 第 (7) 步（P1 与三份清单）与 M-07 第 (2) 步（全部人口）。
- 第 23 圈及以前锁定的内容照旧，以 `1020679`、`690ebe5`、`8406973`、`ab0c455`、`b4ded18` 与第 23 圈（`aeb6e9c` 之前）的本文件为准。暂不锁定与带条件锁定的条目照旧：TR-127 的裁定步；HX-085、HX-086。
- 本圈新锁定的是 M-03 第 (1) 步的结果：
  - 44 个 SW 方法的签名形态 `(Self, @kernel.Cap, …)`；
  - `src/internal/kernel` 的公开面只有 `type Cap` 与 `Cap::mint()`；
  - `test-changes.md` 第一类「M-03 第 (1) 步」一节。

### 不阻塞的记录

1. **加闸方法体内的铸造点。** storage 包里的 20 个 `Cap::mint()` 都在加闸方法体内：方法收到的 `_cap` 不用，转调别的加闸方法时重新铸造（`04`）。
   - 本步不判 B (7)。
   - 到 M-04 的 B (7) 时，这 20 处与其余 82 处一样，每处都要是人口文档里的一行，上溯规则在「所在函数自身带能力参数的到此为止」处停止。
   - 若届时认为转传 `_cap` 比重新铸造更能减少清单行数，属实现选择，不是缺陷。
2. **R-09 留到 M-03 完成时退休。** 实测已给出它的量：44 个方法、977 处调用点、6 轮 `moon check`，只因本步与基线不同的测试文件 0 个，分支没有触发。
3. **沿用的记录**照旧，内容以第 23 圈的本文件为准：
   - 第 23 圈第 1 条（「不关闭」的取值，复评 c23 已补进契约）；
   - 第 22 圈第 1、2 条；
   - 第 20 圈第 2–4 条；
   - 第 18 圈第 3、4 条；
   - 第 14 圈第 4–6 条；
   - 第 12 圈第 2、3 条；
   - 第 9 圈第 1 条。
   
   它们留给 M-03 第 (4) 步起的裁定与 M-07 第 (2) 步。

## 根因与范围

- **上一圈预期的核对**（复评 c23 写的三条）：
  1. 收口的三项复跑与第 23 圈逐段、逐行相同，M-02 标 `已完成`。**命中**（`01`、`02`）。
  2. 44 个存储写方法全部带 `@kernel.Cap`，`ci.sh` 退出码 0、测试数不变，反向替换后与基线不同的测试文件 0 个。**命中**（`03`、`04`、`05`）。
  3. 首验接受。**命中。**
  - **预计投入：**
    - 工作者 60–120 分钟。执行环境实测约 14 分钟（主 agent 派发记录，12:00–12:15），远低于预计，主要预期都命中。工作者自估约 60 分钟，不采信。
    - 验收者 30–45 分钟。实际约 15 分钟（12:17 至约 12:32）：干净克隆上的 `ci.sh` 与派生复跑并行，约 3 分钟。
- **逃逸与范围。** 本圈没有缺陷。对抗性核对的范围：
  - 加闸集合与 SW 名单逐一对应，两个方向都核对过；
  - 有没有不带能力参数的公开 storage 函数借铸造转调写方法：storage 包的铸造点全部在加闸方法体内，所以没有；
  - 剩下的未加闸公开 storage 方法，只有读、`setup`、构造，以及 D-16、D-17 交给第 (3) 步的三个访问器与 `set_blob_store`；
  - 非测试源码的改动只是机械地加闸（`05` 后半）；
  - 模块之外不能取得能力（`07`）。
- **复现与结构。** 不涉及同因复发。

## 下一步要达成的结果

（复评 c25 重写，原文见 `3099f02` 上的本文件。）

下一步是 **M-03 第 (2) 步**（第 27 圈，门禁主导档）。
- 依据：D-03、D-15；契约 1 B (2)–(5)；契约 3 B 类与「可执行文档」一条（复评 c25 改写）。
- 涉及的人口行：HX-043、HX-053、HX-054、HX-055。
- 复评 c25 在草稿上合跑过本步，过程与对照见 `evidence/cycle-26/review-c25/verification.md` 第 2 节。

要成立的是：

1. **`Controller.storage`（HX-053）。** 在 `src/runtime/pkg.generated.mbti` 中检索不到这个公开字段（契约 1 B (2)）。替代它的访问器签名含 `@kernel.Cap`，访问器名由工作者定。
2. **三个符号加闸（契约 1 B (3)）。** `Controller::driver`（HX-054）、`Controller::read_replica_driver`（HX-055）、`@driver.with_transaction`（HX-043）在各自 `.mbti` 中的签名都含 `@kernel.Cap`。
3. **根门面。** `src/pkg.generated.mbti` 不再重导出 `with_transaction`。
4. **泄漏检查与新增 `pub`。**
   - 九份非内部 `.mbti` 中，D-02 的五种泄漏形态为 0（B (4)）。
   - 与 `e225a67` 的差异里，新增的每一行 `pub` 都对应人口文档的一行（B (5)）。
     - 取数命令要能取出自由函数与泛型函数的名字，`with_transaction` 那一行应对到 HX-043。第 25 圈的命令取不出这个名字。
     - 新访问器登记在新建的 `population-additions.md`（表头同 `population.md` 第 3 节），编号接在 HX-126 之后，写明它取代 HX-053、处置为加闸。`population.md` 不改。
     - B (5) 的命令同时检索两个文件；复评 c25 的试跑命令是 `evidence/cycle-26/review-c25/newpub.sh`。
5. **`@kernel.Cap` 的位置。** 在非测试、非内部包里只作调用实参与函数参数声明出现。本步之后的铸造点由第 25 圈的 `04` 命令列出，存进 `evidence/cycle-27/`。复评 c25 的草稿上是 300 处，供对照，不作判据。
6. **门禁：**
   - `bash scripts/ci.sh` 退出码 0，测试数 82 / 840 / 807 不变，或者每一处变化都对应 `test-changes.md` 的一条；
   - `moon info && moon fmt` 后工作树无差异；
   - 不创建 `moon.mod.json` / `moon.pkg.json`；
   - `src/write_model_prototype/` 不改；
   - 九份 `.mbti` 对 `Controller::atomic_*`、`BusinessTransactionScope::atomic_*` 的检索保持 0。
7. **契约 3 B 类。**
   - 测试里经 `Controller.storage` 的读写，一律改经新访问器，不改成 `Controller` 的公开读方法。
   - 反向替换按设计契约 3 B 类第 1–3 条的顺序执行：先还原访问器，再删能力实参，最后只在那 3 个文件里还原门面形态。访问器名在脚本里是一个常量。
   - 基线上 `.<访问器名>(` 的出现次数要为 0，由命令给出并存证据。
   - 脚本存 `evidence/cycle-27/`。
   - 对自 `e225a67` 以来改动或新增的全部测试文件与可执行文档还原后，只因 M-03 与基线不同的文件为 0；README 只剩第 8 条所列的两行；M-01 的两个文件仍只剩第二类范围。
   - 本步改动的测试文件作为第一类写进 `test-changes.md`。
8. **可执行文档（契约 3「可执行文档」一条）。**
   - `README.mbt.md` 第 314、322 两行由 `ctrl.storage.find(db, E)` 改为 `ctrl.find_records(E)`，不写铸造；与基线的差异只有这两行。
   - `test-changes.md` 新设「可执行文档」一节，成对列出旧表达式与新表达式。
   - 若编译器报出 README 里另有本步符号的调用，同样处理，逐处列出。
9. **进度量。** `ungated-storage-symbols` 由 7 降为 3，余下的是 D-16 的三个访问器，属第 (3) 步。

**完成条件：** 第 1–9 条成立，检查点提交存在。提案段与本圈 `retro.md` 工作者条目放在最后一个单独的提交里。

**下一圈的预期：**
1. 第 1–3 条与第 9 条成立，进度量为 3。
2. `ci.sh` 退出码 0。反向还原后，只因 M-03 与基线不同的测试文件为 0；README 与基线的差异只有第 314、322 两行。
3. 首验接受。

**预计投入：**
- 工作者 20–40 分钟。依据：第 (1) 步实测 14 分钟改了 977 处；本步约 600 处，另有访问器、根门面、三处导入块、附加文件一行与 README 两行。
- 验收者 15–30 分钟。

## 门禁

- **不得退化**（在 M-03 的步提交上）：
  - `bash scripts/ci.sh` 退出码 0，测试数 82 / 840 / 807 的每一处变化都对应 `test-changes.md` 的一条；
  - `moon info && moon fmt` 后工作树无差异；
  - 九份 `.mbti` 对 `Controller::atomic_*`、`BusinessTransactionScope::atomic_*` 的检索保持 0；
  - 44 个 SW 方法的签名保持 `(Self, @kernel.Cap, …)`；
  - `src/internal/kernel` 的公开面只有 `type Cap` 与 `Cap::mint()`；
  - 契约 1 B (2)–(5) 对已落地的行成立；
  - `population.md` 与 `evidence/cycle-6/` 不改；M-02 之后的新符号登记在 `population-additions.md`（复评 c25）。
  - **本文件：** 提案段之前的内容只由验收者或评审改，由 hunk 核对命令判定。
- **当前应红：**
  - 在 `e225a67` 的检出上拷入探针复跑：H-3 2/2（第 289 行）；H-4 4/4（第 216 行）；`ActionWriteContext` 的 H-1 4/4（第 422 行）与 H-2 4/4（第 319、327 行）。本圈没有重跑，沿用第 5 圈起的结果；本任务的改动不进入基线检出，结论不受影响。
  - 在 HEAD（`aeb6e9c`）上，本圈重跑了七份探针的 `moon check`（`06`）：
    - 两份持有者探针各 4 处 `[4015]`；
    - 全局键探针 4 处 `[4015]`，加第 189 行正对照的 4 个错误（`[4080]`、`[4014]` ×2、`[4018]`），这是第 (1) 步预期的变化；
    - `[4015]` 共 12 处，与第 5–23 圈相同；
    - 另外四份探针在 HEAD 上编译无错。
    - 第 (2) 步之后，凡经 `ctrl.storage` 取句柄的探针都会在取句柄处再多出编译错误，这是预期；`[4015]` 的 12 处应当不变。
- **完成应绿：**
  - M-03 第 (2) 步：上文第 1–9 条；
  - M-03 至 M-07：照设计第 6 节。

## 工作者提案

M-03 第 (2) 步（第 27 圈工作者一侧），工作者 Claude Opus 5.5 high（新起）。提交依次是：
- `7b20b6c`：步提交，改 `src/` 与 `README.mbt.md`；
- `e06e54e`：证据 `evidence/cycle-27/gate/`、`test-changes.md` 两节、新建 `population-additions.md`；
- `372a7b0`：探针编译证据 `10-probes.*`；
- 其后单独的最后一个提交：本段与 `retro.md` 工作者条目，只改这两个文件。

M-03 保持 `开放`（第 (3) 步起未做），不标 `待审`。

1. **改动的文件**（`git diff --stat 808fc15 7b20b6c`：113 个文件）：
   - `src/runtime/controller.mbt`：字段 `storage` 改为 `priv`；新增 `pub fn Controller::storage(self, _cap : @kernel.Cap) -> @storage.ERStorage`（带文档注释）；`Controller::driver`、`Controller::read_replica_driver` 加 `_cap : @kernel.Cap` 参数。
   - `src/driver/traits.mbt`：`with_transaction` 加首个参数 `_cap : @kernel.Cap`。`src/facade.mbt`：删去 `with_transaction` 的重导出。
   - 内核非测试代码的调用点铸造能力：runtime 3 个文件、async_computations 5 个、computations 1 个、migration 11 个、storage 5 个、根包 1 个（`facade.mbt`）。
   - `moon.pkg` 3 份：`driver` 主导入块加 `internal/kernel`；`computations` 与根包把它从 `for "test"` 块移到主导入块（根门面 `facade.mbt` 调 `controller.driver(...)`，`scoped_sequence.mbt` 调访问器）。
   - `.mbti` 3 份：`src/runtime`（删字段行，新增访问器行，两个 driver 访问器签名加 `@kernel.Cap`，导入块加一行）、`src/driver`（`with_transaction` 签名加 `@kernel.Cap`，导入块加一行）、`src/pkg.generated.mbti`（删 `with_transaction` 重导出）。
   - 测试文件 79 个；`README.mbt.md` 两行。
2. **做法。** 复评 c25 合跑用的三个脚本原样拷入 `evidence/cycle-27/gate/` 并在工作树上运行，输出 `01-forward-log.txt`：访问器 449 处、`with_transaction` 123 处、两个 driver 访问器 27 处，每个脚本最后一轮 0 个报错。README 的两处读在运行脚本之前先手改为 `ctrl.find_records(...)`，所以访问器比合跑少 2 处。之后 `moon fmt`、`moon info`，native 与 js 的 `moon check --deny-warn` 都是 0。
3. **验证命令与结果**（`evidence/cycle-27/gate/`，索引见 `00-summary.txt`）：
   - `bash scripts/ci.sh`（在 `7b20b6c` 上）：退出码 0，测试数 82 / 840 / 807 全部通过，墙钟 159 秒；之后与 `moon info && moon fmt` 之后，`git status --short -- src README.mbt.md` 都为空（`09-gate-checks.txt`）。
   - `09-gate-checks.txt` 另含：九份 `.mbti` 对 `Controller::atomic_*`、`BusinessTransactionScope::atomic_*` 的检索 0；`src/runtime/pkg.generated.mbti` 中字段行 `storage : @storage.ERStorage` 0 行；根门面 `.mbti` 中 `with_transaction` 0 行；没有 `moon.mod.json` / `moon.pkg.json`；`src/write_model_prototype/` 与 `e225a67` 无差异；`src/core/moon.pkg` 不导入 `internal/kernel`。
   - `02-mbti-leak-checks.txt`（第 25 圈脚本）：D-02 五种形态各 0；含 `@kernel.Cap` 的 48 行，44 行是 `Self, @kernel.Cap, …`，另 4 行是 `with_transaction`、`Controller::driver`、`Controller::read_replica_driver`、`Controller::storage` 的签名。
   - `03-new-pub-lines.sh`：与 `e225a67` 比，九份非内部 `.mbti` 新增 51 行，其中 `pub` 48 行，另 3 行是导入；48 行逐行对到 `population.md` 或 `population-additions.md` 的一行，`MISSING` 0。
   - `04-cap-positions-and-mint-sites.txt`（第 25 圈脚本）：非测试、非内部源码中含 `kernel.Cap` 的 348 行，参数声明 48 行，调用实参 300 行，两者之外 0 行；按包为 migration 148、runtime 60、async_computations 52、storage 38、computations 1、根包 1。
   - `05-reverse-compare.sh`：基线测试与可执行文档中 `.storage(` 出现 0 次；用 `@axiom.with_transaction(` 的基线文件恰为那 3 个，其中含 `@driver.with_transaction(` 的 0 个。对自 `e225a67` 以来改动或新增的 96 个文件按 `05-reverse.py` 还原并 `moon fmt` 后：相同 92，新增 1（M-01 的新文件），不同 3：
     - `README.mbt.md`：只剩第 314、322 两行；
     - M-01 的两个文件：与第 (1) 步提交 `254b1e4` 按第 (1) 步规则还原的结果逐字节相同。
   - `06-source-normalise.sh`：`808fc15` 到 `7b20b6c` 改过的 27 个非测试、非内部源文件，按规则 1、2 还原并删去 `_cap : @kernel.Cap,` 行之后，25 个相同；剩下的是 `facade.mbt` 的一行重导出与 `controller.mbt` 的 `priv` 加访问器。
   - 转出的一次性核对（未存文件）：`grep -nE -- '-> .*(DatabaseDriver|ERStorage)' src/pkg.generated.mbti src/*/pkg.generated.mbti | grep -v kernel.Cap` 只有 `FaultInjectingDriver::inner` 一行（人口已有，HX-050）。根包唯一的铸造点在 `ManagedRuntime::close`（`src/facade.mbt:1086`），关闭受管运行时的 driver，返回 `Unit`。
   - `08-negative-controls.sh`：在一个改过的测试文件里多改一个字面量，不同文件由 3 变 4，多出的正是该文件；规则顺序颠倒时不同 58 个。
4. **新访问器的登记。** `population-additions.md` 新建，表头同 `population.md` 第 3 节，一行 HX-127。`population.md` 未改。
5. **允许变更清单。** `test-changes.md` 第一类新增「M-03 第 (2) 步」一小节（79 个文件、记号、证据）；新设「可执行文档」一节，成对列出 README 两行的旧、新表达式；文件开头的节数由三改为四。
6. **进度量。** `ungated-storage-symbols`：`808fc15` 上 7，`7b20b6c` 上 3（`07-ungated-storage-symbols-before.txt`、`07-ungated-storage-symbols.txt`），余下 `Controller::blob_store`、`ERStorage::blob_store`、`ERStorage::ensure_blob_store`。
7. **探针**（`10-probes.sh`，第 25 圈验收者的 `probes.sh` 改为导出 `7b20b6c` 后运行）：`[4015]` 共 12 处，与第 5–25 圈相同（两份持有者探针、全局键探针各 4 处）。全局键探针第 189 行原来的 4 个错误（`[4080]`、`[4014]` ×2、`[4018]`）变为第 188、189 行各 1 个 `[4091]`，即经 `ctrl.storage` 取句柄处的编译错误，门禁一节已预期。另外四份探针编译无错。
8. **偏离某项做法：** 无。
9. **向主 agent 的提问：** 无。
10. **实际投入：** 约 30 分钟（自估）。`ci.sh` 运行三次：
    - 第一次在步提交之前，`.mbti` 尚未提交，在第 2 道失败，不到 1 秒；
    - 第二次在 amend 之前的步提交上，完整通过（2 分 36 秒）；
    - 之后改了一次访问器的文档注释（去掉注释里的 `@kernel.Cap` 字样，免得落进 B (7) 第三句的「两者之外」），以 amend 并入步提交，得到 `7b20b6c`；
    - 第三次在 `7b20b6c` 上，完整通过（2 分 39 秒），即 `09-gate-checks.txt` 所记。

    证据 `02`–`10` 都在 `7b20b6c` 上取得；`01-forward-log.txt` 是正向改写时的输出。
11. **下一步：** 按设计第 6 节，M-03 第 (3) 步（D-16 三个访问器加闸、只读入口、D-17 (i) 删除两个 `set_blob_store`）。
