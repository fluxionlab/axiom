# 验收记录

本文件每圈由验收者覆盖写入，保留下面四个常设段落，末尾是提案段。本版由第 27 圈验收者写入（2026-12-21），验收 M-03 第 (2) 步。

**结论：`接受`。** M-03 保持 `开放`（第 (3) 步起未做）。

- **核验环境。** 在 `b536eba` 的干净克隆上核验，该提交的 `src/` 与 `README.mbt.md` 与步提交 `7b20b6c` 相同。证据在 `docs/write-surface-closure/evidence/cycle-27/acceptance/`，下文按文件编号引用。脚本都是验收者自己写的，没有用工作者的脚本。
- **「下一步要达成的结果」第 1–9 条逐条核对，全部成立。**
  1. **`Controller.storage`（HX-053）。** `src/runtime/pkg.generated.mbti` 中检索不到这个字段：`Controller` 的公开字段只剩 `schema`、`derived_guard`、`config`。替代它的访问器是 `pub fn Controller::storage(Self, @kernel.Cap) -> @storage.ERStorage`（`02`）。
  2. **三个符号加闸。** `.mbti` 中的签名：
     - `Controller::driver(Self, @kernel.Cap)`；
     - `Controller::read_replica_driver(Self, @kernel.Cap)`；
     - `with_transaction(@kernel.Cap, &DatabaseDriver, …)`。
     
     基线上三者都不带能力参数（`02`）。
  3. **根门面。** `src/pkg.generated.mbti` 中检索 `with_transaction` 为 0；基线上是第 218 行（`02`）。
  4. **泄漏与新增 `pub`。**
     - 九份非内部 `.mbti` 中，D-02 的五种形态都是 0。开放 trait 共 12 个，方法签名里没有一处提到 `kernel`。含 `@kernel.Cap` 的 48 行都是普通函数，能力是它们的直接参数（`02`）。
     - 回调形态与 trait 形态两项检查各用合成的一行做过正对照，都能检出（`02` 末尾）。
     - 与 `e225a67` 相比，新增 51 行：48 行 `pub`，3 行导入。48 行 `pub` 由验收者的命令逐行取名字，再到 `population.md` 与 `population-additions.md` 的符号栏里找：
       - 44 行对到 SW 行；
       - `with_transaction` 对到 HX-043，这条命令能取出泛型自由函数的名字；
       - `Controller::driver` 对到 HX-054，`Controller::read_replica_driver` 对到 HX-055；
       - `Controller::storage` 对到 HX-127；
       - `MISSING` 为 0。
     - 反对照：只查 `population.md` 时，`Controller::storage` 报缺失；虚构的符号也报缺失（`03`）。
     - HX-127 写明取代 HX-053，处置为加闸；`population.md` 未改。
  5. **`@kernel.Cap` 的位置。** 在非测试、非内部源码中：
     - 参数声明 48 行；
     - `@kernel.Cap::mint()` 300 处，全部处在调用实参的位置，没有赋值或绑定；
     - 两者之外只有 2 行文档注释，其中不含 `@kernel.Cap`。
     
     按包统计：migration 148、runtime 60、async_computations 52、storage 38、computations 1、根包 1。铸造点清单在 `05`。它与工作者的 `evidence/cycle-27/gate/04-cap-positions-and-mint-sites.txt` 各有 300 个 `文件:行`，两个集合的对称差为 0（`05` 末尾）。
  6. **门禁。**
     - `bash scripts/ci.sh` 退出码 0，测试 82 / 840 / 807 全部通过，与第 25 圈相同，墙钟 162 秒（`01`）；
     - 跑完 `ci.sh` 与 `moon info && moon fmt` 后，`git status` 都为空；
     - 没有 `moon.mod.json` / `moon.pkg.json`；
     - `src/write_model_prototype/` 与 `e225a67` 无差异；
     - 九份 `.mbti` 中检索 `Controller::atomic_*`、`BusinessTransactionScope::atomic_*` 为 0；
     - `src/core/moon.pkg` 不导入 `internal/kernel`。三份 `moon.pkg` 的改动与设计所列的三处一致：`driver` 的主导入加了一行；`computations` 与根包从 `for "test"` 移到主导入（`04`）。
     - 第 25 圈门禁一节的两项不得退化，也已核对（`04` 末尾）：
       - `src/internal/kernel` 的公开面仍只有 `type Cap` 与 `Cap::mint()`；
       - `808fc15..b536eba` 没有改动 `src/internal`、`population.md`、`evidence/cycle-6/` 与 `scripts/`；
       - `src/`、`README.mbt.md` 与任务目录之外，没有文件被改动。
  7. **契约 3 B 类。** 验收者另写了一个反向替换 `revcmp27.sh`：按第 1、2、3 条的顺序处理，访问器名是脚本里的常量。
     - **前提。** 基线的测试与可执行文档中 `.storage(` 出现 0 次。
     - **范围与结果。** 自 `e225a67` 以来改动或新增的 96 个文件：
       - 92 个与基线逐字节相同；
       - 1 个是 M-01 新增的文件；
       - 3 个不同：`README.mbt.md` 只差第 314、322 两行；M-01 的两个文件还原后与 `a54b1dd`（M-03 之前）上的版本逐字节相同，所以剩余的差异仍只是第 5 圈裁定过的第二类范围。
       - 只因 M-03 而与基线不同的文件为 0（`06`）。
     - **对照**（`07`）：
       - 规则顺序颠倒时 58 个文件不同，与设计写的数一致；
       - 在一个已还原为相同的测试文件里改一个断言字面量，能被检出。
     - **记录。** `test-changes.md` 第一类「M-03 第 (2) 步」一节列 79 个文件，等于 `git diff --name-only 808fc15 7b20b6c` 的测试文件数。
     - **测试改写方式。** 经 `Controller.storage` 的读写一律改走访问器；若改用了公开读方法，反向还原不回去，而这里还原后全部相同，所以没有这种改法。
  8. **可执行文档。**
     - 与基线的差异只有两行：`ctrl.storage.find(db, "Asset")`、`ctrl.storage.find(db, "CatalogEntry")` 改为 `ctrl.find_records(…)`。两行下面的断言行未变，也没有铸造。
     - 方法体等价：
       - `ctrl` 由 `Controller::new(schema, db, …)` 构造（`README.mbt.md:204`），而 `Controller::new` 把 `driver` 原样存入字段（`controller.mbt:1099`–`:1122`），所以控制器持有的 driver 就是 `db`；
       - `Controller::find_records`（`controller.mbt:5090`）调 `self.storage.find(self.driver, entity_name, …)`，其余参数用默认值，只把错误包成 `RuntimeError::Storage`；
       - 测试块里没有对错误类型的断言。
     - `test-changes.md`「可执行文档」一节成对列出了这两行。
  9. **进度量。** `ungated-storage-symbols` 由验收者自己的命令重算：`808fc15` 上为 7，`b536eba` 上为 3。余下的是 `Controller::blob_store`、`ERStorage::blob_store`、`ERStorage::ensure_blob_store`（`08`）。
- **产品代码改动是机械的。** 本步改过的非测试、非内部源文件共 27 个。两侧（`808fc15` 与 `7b20b6c`）都做同样的归一：访问器调用还原成字段读，删能力实参，删能力参数行，再 `moon fmt`。之后 25 个相同。剩下 2 个：
  - `facade.mbt` 少了 `with_transaction` 的重导出；
  - `controller.mbt` 的字段加了 `priv`，并新增访问器（`11`）。
- **不在本步完成条件之内的抽查**（`10`）：在 workspace 里放一个模块之外的模块，结果如下：
  - 经 `ctrl.find_records` 读，编译通过；
  - 读 `c.storage` 字段报 `[4091]`；
  - 不带能力调 `c.storage()`、`c.driver()`、`c.read_replica_driver()`、`@driver.with_transaction(d, …)`，都报 `[4080]`；
  - `@axiom.with_transaction` 已不存在；
  - 导入 `internal/kernel` 报「Cannot import internal package」。
  
  以上错误都报在攻击者的代码处。契约 1 A 类第 (3) 段仍在 M-03 标 `待审` 时交出。
- **探针**（`09`）：七份探针在 HEAD 上的 `moon check` 结果是：
  - `[4015]` 共 12 处，与第 5–25 圈相同；
  - 全局键探针第 188、189 行各有 1 个 `[4091]`，即经 `ctrl.storage` 取句柄处，这是门禁一节预期的变化；
  - 另外四份编译无错。
- **提交形态。**
  - 提案段与工作者条目在单独的最后一个工作者提交 `9fd6625` 里，这个提交只改 `retro.md` 与本文件；
  - 本文件自 `808fc15` 以来只有一个 hunk（`@@ -181,57 +181,45 @@`），改动从提案段开始。
- **读序。** 验收者在建立判据之前读了全文，其中有提案段。本步是门禁主导档，独立性的结构条件不适用。上面每一条结论都来自验收者自己的命令。

## 未闭合缺陷

本圈没有新的实现缺陷，也没有未闭合的卡片。

### 已核验并锁定保留的条目

- 第 25 圈及以前锁定的内容照旧，以第 25 圈的本文件（`aeb6e9c`）为准。
  - M-02 的人口与派生输入按 `14e37d2` 锁定；
  - M-03 第 (1) 步的签名形态与 `test-changes.md` 第一类「M-03 第 (1) 步」一节已锁定；
  - 暂不锁定、带条件锁定的条目照旧：TR-127 的裁定步，HX-085、HX-086。
- 本圈新锁定 M-03 第 (2) 步的结果：
  - `Controller` 不再有公开字段 `storage`；
  - 四个签名含 `@kernel.Cap`：`Controller::storage`、`Controller::driver`、`Controller::read_replica_driver`、`with_transaction`；
  - 根门面不再重导出 `with_transaction`；
  - `population-additions.md` 的 HX-127；
  - `test-changes.md` 第一类「M-03 第 (2) 步」与「可执行文档」两节。

### 不阻塞的记录

1. **`ManagedRuntime::close` 是根包唯一的铸造点**（`facade.mbt:1086`）：它关闭受管运行时的 driver，返回 `Unit`，不交出句柄，也不写数据。本提交上两份人口文件里都没有 `ManagedRuntime::close` 这一行。
   - 本步不判 B (7)。
   - 到 M-04 的 B (7) 时，它与其余铸造点一样，上溯到的公开函数要在人口文档里各有一行，所以届时要补这一行。
2. **新访问器的文档注释写的是「经控制器拿不到存储句柄」。** 这与 F-7 不冲突：(c) 类钩子仍从参数拿到句柄，D-03 是按写方法加闸来关的。文档注释的整体核对属 M-07（REQ-08）。
3. **R-09 留到 M-03 完成时退休。** 第 (1)(2) 两步都没有触发它的分支：只因本步而与基线不同的测试文件都是 0 个。
4. **沿用的记录**照旧，内容以第 23、25 圈的本文件为准。它们留给 M-03 第 (4) 步起的裁定与 M-07 第 (2) 步。

## 根因与范围

- **上一圈预期的核对**（复评 c25 写的三条）：
  1. 第 1–3 条与第 9 条成立，进度量为 3。**命中**（`02`、`08`）。
  2. `ci.sh` 退出码 0；反向还原后，只因 M-03 与基线不同的测试文件为 0；README 只差第 314、322 两行。**命中**（`01`、`06`）。
  3. 首验接受。**命中。**
  - **预计投入：**
    - 工作者 20–40 分钟。执行环境实测约 16 分钟（主 agent 派发记录，13:29–13:45），低于预计，主要预期都命中。
    - 验收者 15–30 分钟。实际约 14 分钟（约 13:45–13:59，自估）。干净克隆上的 `ci.sh` 与静态核对并行，约 3 分钟。
- **逃逸与范围。** 本圈没有缺陷。对抗性核对的范围：
  - 九份 `.mbti` 里，返回值或公开字段的位置不带能力就交出 `ERStorage`、driver 或事务连接的，只剩以下几处，都是此前已归类的（`12`）：
    - `FaultInjectingDriver::inner`（HX-050），包装的是应用自带的 driver；
    - `AsyncCleanupHookContext` 的 `storage`、`tx` 两个字段，属 (c) 类，OOS-03；
    - `DatabaseDriver::begin_transaction`，是应用自带 driver 的 trait 方法，OOS-05。
    
    这条命令不覆盖开放 trait 的方法参数，即 F-7 所列的五处。按 D-03，它们只剩读与建表。
  - 访问器本身不泄漏能力；
  - 测试有没有改用公开读方法：用反向还原判定，见上文第 7 条；
  - 非测试源码改动是机械的（`11`）；
  - 模块之外的调用（`10`）。
- **复现与结构。** 不涉及同因复发。

## 下一步要达成的结果

下一步是 **M-03 第 (3) 步**（第 28 圈，门禁主导档）。
- 依据：D-16 (ii)(iii)、D-17 (i)；契约 1 B (2)–(5)、A 类第 (3) 段；契约 3 B 类、「可执行文档」与「新增」两节。
- 涉及的人口行：HX-116、HX-118、HX-119（三个访问器）；两个 `set_blob_store` 的行。
- 按设计第 6 节「派发的补充」，本步可以与第 (3b) 步并行，(3b) 的要求见本段末。两路是否并行由主 agent 定。
- **开始条件。** 只读入口的签名，由主 agent 依 P-15 在派发前选定，并在设计里登记为一条 D-n（设计 D-16「签名」一条）。没有登记就派发，本步按未完成处理。

要成立的是：

1. **三个访问器加闸（契约 1 B (3)）。** `Controller::blob_store`、`ERStorage::blob_store`、`ERStorage::ensure_blob_store` 在各自 `.mbti` 中的签名都含 `@kernel.Cap`。
2. **两个改绑方法删除（契约 1 B (2)，D-17 (i)）。** `Controller::set_blob_store`、`ERStorage::set_blob_store` 在九份非内部 `.mbti` 中检索为 0。本提交上，测试与可执行文档对这两个方法的调用都是 0 处；对访问器 `blob_store` 的调用有 3 处，`ensure_blob_store` 0 处（`04` 末尾）。
3. **只读入口。** 满足 D-16「签名」一条的五个条件，签名与新登记的 D-n 一致。五条由验收者逐条判定，条文以设计为准，不在此改写。
4. **能力增强的交付**（D-16「证明形态」）。
   - `docs/escaped-defects/` 里有一条 `tier: capability`、`mechanism: capability-gap` 的条目，写出设计链接、新增的公开接口、覆盖测试的位置；
   - 新入口有文档注释，并与实际行为一致。
5. **泄漏与新增 `pub`。**
   - 九份非内部 `.mbti` 中，D-02 的五种形态为 0（契约 1 B (4)）；
   - 与 `e225a67` 相比，新增的每行 `pub` 都对应两份人口文件中的一行（B (5)）。只读入口登记在 `population-additions.md`，写明它派生自哪一行、处置是什么。
6. **模块之外的对照**（契约 1 A 类第 (3) 段的补充，D-08）。
   - 三个访问器各补一段攻击，都在攻击者的代码处编译失败。
   - 另写一段应当通过的对照：经只读入口读载荷。
   - 基线上的对照沿用复评 c10 的探针输出，即删除载荷成功。
   - 草稿模块与输出存进 `evidence/cycle-28/`。
7. **`@kernel.Cap` 的位置。** 在非测试、非内部包里仍只作调用实参与函数参数声明出现；本步之后的铸造点清单存证据。
8. **门禁：**
   - `bash scripts/ci.sh` 退出码 0；测试数相对 82 / 840 / 807 的每一处变化，都对应 `test-changes.md` 的一条，新增的测试记在「新增测试文件」一节；
   - `moon info && moon fmt` 后工作树无差异；
   - 不创建 `moon.mod.json` / `moon.pkg.json`；
   - `src/write_model_prototype/` 不改；
   - 九份 `.mbti` 对 `Controller::atomic_*`、`BusinessTransactionScope::atomic_*` 的检索保持 0；
   - 第 (1)(2) 步锁定的签名与字段状态不变。
9. **契约 3 B 类。**
   - 按设计契约 3 B 类第 1–3 条的顺序，对自 `e225a67` 以来改动或新增的全部测试文件与可执行文档做反向替换。之后：只因 M-03 与基线不同的文件为 0；README 仍只剩第 314、322 两行，除非本步另有按「可执行文档」一条逐处列出的改写；M-01 的两个文件仍只剩第二类范围。
   - 本步改动的既有测试作为第一类写进 `test-changes.md`；新增的测试文件写进「新增测试文件」一节，写明服务的台账条目或契约。
10. **进度量。** `ungated-storage-symbols` 由 3 降为 0。

**完成条件：** 第 1–10 条成立，检查点提交存在。提案段与本圈 `retro.md` 工作者条目放在最后一个单独的提交里。

**并行的第 (3b) 步**（若主 agent 派发）：按设计第 6 节 M-03 第 (3b) 条执行。要成立的是：
- 比对命令对 M-02 锁定的 416 行逐行输出「沿用」或「重裁」；
- 正对照：只因第 (1)(2) 步记号而变的行判为沿用；
- 反对照：人为改动一个被依据引用的声明体，相关行判为重裁；
- 不改 `src/`；
- 只写设计第 6 节「各路写哪些文件」所列的文件。

**下一圈的预期：**
1. 第 1、2、10 条成立，进度量为 0。
2. `ci.sh` 退出码 0，只读入口的测试在两种后端、两个目标上通过；模块之外的三段攻击编译失败，对照通过。
3. 首验接受。

**预计投入：**
- 工作者 30–60 分钟。依据：第 (2) 步实测 16 分钟改了约 600 处。本步调用点少，但多一个新公开入口、两个后端的语义测试、一条台账条目和模块之外的对照。
- 验收者 20–35 分钟。

## 门禁

- **不得退化**（在 M-03 的步提交上）：
  - `bash scripts/ci.sh` 退出码 0，测试数相对 82 / 840 / 807 的每一处变化都对应 `test-changes.md` 的一条；
  - `moon info && moon fmt` 后工作树无差异；
  - 九份 `.mbti` 对 `Controller::atomic_*`、`BusinessTransactionScope::atomic_*` 的检索保持 0；
  - 44 个 SW 方法的签名保持 `(Self, @kernel.Cap, …)`；
  - `Controller` 没有公开字段 `storage`；`Controller::storage`、`Controller::driver`、`Controller::read_replica_driver`、`with_transaction` 的签名含 `@kernel.Cap`；
  - 根门面不重导出 `with_transaction`；
  - `src/internal/kernel` 的公开面只有 `type Cap` 与 `Cap::mint()`；
  - 契约 1 B (2)–(5) 对已落地的行成立；
  - `population.md` 与 `evidence/cycle-6/` 不改；新符号登记在 `population-additions.md`。
  - **本文件：** 提案段之前的内容只由验收者或评审改，由 hunk 核对命令判定。
- **当前应红：**
  - 在 `e225a67` 的检出上拷入探针复跑：H-3 2/2（第 289 行）；H-4 4/4（第 216 行）；`ActionWriteContext` 的 H-1 4/4（第 422 行）与 H-2 4/4（第 319、327 行）。本圈没有重跑，沿用第 5 圈起的结果。
  - 在 HEAD（`b536eba`）上，本圈重跑了七份探针的 `moon check`（`09`）：
    - `[4015]` 共 12 处，两份持有者探针、全局键探针各 4 处；
    - 全局键探针第 188、189 行各 1 个 `[4091]`；
    - 另外四份编译无错。
    - 第 (3) 步不应改变这些数。
- **完成应绿：**
  - M-03 第 (3) 步：上文第 1–10 条；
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
