# 第 28 圈 A 路验收（M-03 第 (3) 步）

第 28 圈 A 路验收者，Claude Opus 5.5 high（新起）。核验对象：分支 `claude/charming-noyce-71b73c-lane-a` 的 `410201a`（步提交 `a23bfa2`），在会话临时目录的干净克隆上。本路的输出在 `evidence/cycle-28/lane-a/acceptor/`，下文 `00`–`07` 指该目录的文件。

**结论：接受。** M-03 保持 `开放`（第 (4) 步起未做）。

**交给主 agent 合并时用的三项**（按设计第 6 节「派发的补充」(2)，状态头与 `retro.md` 由主 agent 写）：
- `progress append 0`（`ungated-storage-symbols`，`04` 末段）。
- `next-step`（A 路）：M-03 第 (4) 步首批校准，内容见下文「下一步要达成的结果」。设计第 6 节「派发的补充」(2) 把校准批列为不与别的步并行，所以这一步单路派发。
- 本路写到的文件比「各路写哪些文件」多两个：`population-additions.md` 与 `docs/escaped-defects/2026-12-21-read-external-blob-by-descriptor.md`。两者都是契约要求的产物（契约 1 B (5)「新符号的行」、D-16「证明形态」）。合并前的交集核对里，请把这两个文件一并算进去；B 路若也改了它们，按冲突处理。

## 判据与对上一圈预期的核对

判据取自第 27 圈验收记录（`752f7cb`）「下一步要达成的结果」第 1–10 条，以及设计 D-16「签名」五条、D-20、契约 1 B (2)–(5)、A 类第 (3) 段与契约 3 B 类。

**读序。** 读提案段与本路 `retro-entry.md` 之前，做完了以下几项：
- 建立判据；
- 读产品代码差异与两个新测试文件；
- 启动干净克隆上的 `ci.sh`；
- 第 1、2 条与 D-02 的 `.mbti` 核对；
- 读 `test-changes.md`、`population-additions.md` 的差异。

其余核对都在读提案之后，包括：B (5) 的比对、模块之外的攻击、`@kernel.Cap` 的位置、反向替换、变体、探针。写模块之外的攻击之前，读过工作者的 `04-outsider.sh`，以确定外部模块的搭法。各条结论都来自验收者自己的命令与输出。本步是门禁主导档，独立性的结构条件不适用。

**上一圈的三条预期：**
1. 第 1、2、10 条成立，进度量为 0。**命中**（`00`、`04`）。
2. `ci.sh` 退出码 0；只读入口的测试在两种后端、两个目标上通过；模块之外的三段攻击编译失败，对照通过。**命中**（`01`、`07`、`02`）。
3. 首验接受。**命中。**

**预计投入：**
- 工作者 30–60 分钟。三个提交时间：`d8989bb`（派发）13:58，`a23bfa2` 14:05，`410201a` 14:14。由此看，工作者在本路分支上的活动不超过约 16 分钟。工作者自估约 75 分钟，可能含开工时在别处的工作（提案第 5 条第 3 项）；分支上的活动以提交时间为上限。
- 验收者 20–35 分钟。实际约 14:15–14:32。

**逐条结果：**
1. **三个访问器加闸。成立。** `Controller::blob_store`、`ERStorage::blob_store`、`ERStorage::ensure_blob_store` 的签名都是 `(Self, @kernel.Cap)`（`00`）。
2. **两个改绑方法删除。成立。** 九份非内部 `.mbti` 中 `set_blob_store` 各为 0；`src/` 与 README 中也是 0。
3. **只读入口：D-16「签名」五条逐条判定，签名与 D-20 (i) 一致。**
   - 第 1 条成立。参数是描述符，返回 `Bytes` 或 `ExternalBlobReadError`。URI 不存在、未绑定存储时报 `NotFound(uri)`，存储报错时报 `Store`；两个测试文件分别覆盖。
   - 第 2 条成立。新增的 `.mbti` 行（`00` 末段）里没有 `put`、`delete`、`ExternalBlobStore`、`kernel`。错误载荷 `StorageError` 的各变体只带字符串与 `DriverError`，后者也只带字符串（`.mbti` 原文）。九份 `.mbti` 中 `ExternalBlobStore` 的全部出现，除 trait 本身与 `InMemoryBlobStore` 的实现外，只剩三处：三个加闸的访问器；四个构造签名的参数，即 `Controller::new`、`new_managed_controller`、`ERStorage::new`、`ERStorage::with_blob_store`；根门面对该 trait 的重导出。构造参数是应用自己传入的存储，属 OOS-12。
   - 第 3 条成立。两个入口都不带 `@kernel.Cap`。模块之外的 `OK1` 在 native 与 js 上都编译通过（`02`）。
   - 第 4 条成立。运行时测试里，setup 钩子参数拿到的 `ERStorage` 读到与控制器相同的字节；`OK1` 在模块之外的钩子里按 `@storage` 名字匹配两个变体，也编译通过。
   - 第 5 条成立。两个测试在 SQLite 与 PostgreSQL 上各运行一次。比较的是：内核在创建时自己卸载的载荷，经入口读回的字节，等于原值，也等于内核所持存储对同一 URI 的 `get`；文本列与字节列都覆盖。`ci.sh` 在 native 与 js 上都通过（`01`）；单独运行时两个文件在两个目标上各 1/1（`07`）。
   - 判别力：另做了一个不在工作者三种之内的变体，让入口对存在的载荷也报 `NotFound`。两个测试在两个目标上都失败，还原后通过（`07`）。
   - D-20 (ii) 的「不绑定存储」由存储测试中「读取后仍未绑定」一条断言覆盖。工作者的变体 M2 证明这条断言有判别力，本圈未复跑。
4. **能力增强的交付。成立。**
   - 台账条目有 `tier: capability`、`mechanism: capability-gap`，`fix-commit` 指向 `a23bfa2`，正文写了设计链接、新增接口与覆盖位置；`module`、`lanes` 取值在台账 README 的表内。
   - 三个新符号的文档注释与实现一致：不绑定、不交出、不核对 `sha256` 与 `byte_length`，两种错误的条件与实现相符。
   - 协议第 7 节第 6 项「文档」：该项由三个新符号的文档注释与设计 D-20 满足。该项写的是「同步 `README.mbt.md` 或相应的 `docs/` 文档」，D-20 是 `docs/` 下写明签名与语义的文档。README 不改也不留义务：契约 3「可执行文档」只允许改写被关闭符号的调用行；README 的大对象示例用的是应用自己的存储，不涉及被关闭符号。
5. **泄漏与新增 `pub`。成立。**
   - D-02：九份 `.mbti` 中 `@kernel.Cap` 出现 51 次、51 行，全部是 `Self` 之后或自由函数的第一个参数；trait 段 0，`pub using` 0（`00`）。
   - B (5)：与 `e225a67` 相比，九份非内部 `.mbti` 新增 `pub` 行 55 行，全部在两份人口文件里有对应行（`03`）。`src/internal/kernel` 的 `Cap::mint` 一行不在人口里，与第 27 圈一致：契约 1 B (4) 与本文件「门禁」单独核对 kernel 的公开面。
   - 工作者加宽了取数命令，使它也能取出 `pub(all) suberror` 与 `pub using` 两种行。验收者的命令是自己写的，结果相同。第 27 圈的命令确实漏这两种行。但在 `d8989bb` 上，非 `fn` 的新增 `pub` 行是 0 行（`03` 末尾），所以这个缺口没有掩盖当时树中的任何成员。
6. **模块之外的对照。成立。** 攻击段是验收者自己写的，脚本在 `02-outsider.sh`。
   - 在 `410201a` 上，native 与 js 结果相同：
     - X1、X3、X5、X7 不带能力调用三个访问器，覆盖经 `Controller`、钩子参数、自建 `ERStorage`、根门面名字四种途径。都在攻击者的 `main.mbt` 处报 `[4080]`。
     - X2、X4 导入 `internal/kernel` 并铸造能力，被 moon 以 internal visibility rules 拒绝。
     - X6 的两个 `set_blob_store` 都在 `main.mbt` 处报 `[4015]`。
     - OK1 是经只读入口读载荷的对照，编译通过。
   - 在 `d8989bb` 上（native）：X1、X3、X5、X6、X7 编译通过，即攻击在基线上成立；OK1 编译失败；X2、X4 在基线上也被拒，因为 kernel 包已在 M-03 第 (1) 步落地。
   - 「基线上删除载荷成功」沿用复评 c10 的运行输出（`evidence/cycle-11/review-c10/verification.txt` 第 6 节），本圈没有重跑。
7. **`@kernel.Cap` 的位置。成立。** 非测试、非内部源码中共 358 行：调用实参 307 行，参数声明 51 行，其余 0；以赋值或绑定形式出现的铸造 0。铸造点 runtime 65、storage 40（`04`）。
8. **门禁。成立。**
   - `bash scripts/ci.sh` 退出码 0：wasm-gc 82、native 842、js 809。相对 82 / 840 / 807，native 与 js 各多 2 个，即两个新增测试文件，已写进 `test-changes.md`「新增测试文件」（`01`）。
   - `ci.sh` 之后再跑 `moon info && moon fmt`，工作树无差异。
   - 没有 `moon.mod.json` / `moon.pkg.json`；`src/write_model_prototype/` 与 `e225a67` 无差异。
   - `Controller::atomic_*`、`BusinessTransactionScope::atomic_*` 为 0。
   - 第 (1)(2) 步锁定的状态不变：`Controller` 没有公开字段 `storage`；四个签名含能力参数；根门面不导出 `with_transaction`；kernel 只公开 `type Cap` 与 `Cap::mint()`。
   - 七份探针的 `moon check` 输出与第 27 圈逐行相同（`06`）。
9. **契约 3 B 类。成立。**
   - 用第 27 圈的脚本做反向替换并比对：98 个文件中 92 个与基线相同，3 个是新增文件，3 个不同。
   - 不同的 3 个与第 27 圈相同：README 只差第 314、322 两行；M-01 的两个文件与 `254b1e4` 的还原结果逐字节相同（`05`）。
   - 本步改动的两个既有测试文件还原后与基线逐字节相同。它们在 `test-changes.md` 第一类「M-03 第 (3) 步」一节有记录。
10. **进度量。** `ungated-storage-symbols` 为 0：44 个 SW 方法全部带能力参数，另外 7 个带能力参数的符号正是 D-03、D-15、D-16 点名的那些（`04`）。

**提交形态。** 最后一个工作者提交 `410201a` 只改本文件与本路 `retro-entry.md`（`00` 末尾）。

**工作区边界。** 外层任务工作副本 `…/charming-noyce-71b73c/` 的 `git status` 为空，HEAD 仍是 `d8989bb`。工作者在提案第 5 条第 3 项说开工时先在别处改过文件，这些改动没有留在那里。

## 未闭合缺陷

本圈没有实现缺陷，没有卡片。

### 已核验并锁定保留的条目

- 第 27 圈及以前锁定的内容照旧，以第 27 圈的验收记录（`752f7cb`）为准；其中第 25 圈及以前的部分，那份记录又指向 `aeb6e9c`。
- 本圈新锁定 M-03 第 (3) 步的结果：
  - 三个访问器的签名含 `@kernel.Cap`；
  - 两个 `set_blob_store` 不在任何 `.mbti` 中；
  - `ExternalBlobReadError` 与两个 `read_external_blob` 的签名与 D-20 (i) 一致；
  - `test-changes.md` 第一类「M-03 第 (3) 步」一节与「新增测试文件」两行；
  - 台账条目 `2026-12-21-read-external-blob-by-descriptor.md`。
- **不锁定：** `population-additions.md` 的 HX-128–HX-130 两栏，即归类栏的「未归类」与处置的缺省。它们在 M-07 第 (3)–(5) 步裁定，见下一节第 1 条。三行的「派生自」与「到达的汇点 / 交出的句柄」两栏已核对，与源码相符。

### 不阻塞的记录

1. **新符号行的处置取值，记给下一次独立评审。**
   - 验收者独立核对源码：
     - HX-129 只调 `ExternalBlobStore::get`，不调 `put`、`delete`；
     - HX-130 只转发 HX-129；
     - HX-128 是错误类型，两个变体的载荷都不在句柄基础集里。
   - 所以三者按契约 1 的派生都不成人口行：它们不到达汇点集，也不交出句柄基础集的类型。它们成行只是因为 B (5) 要求「每行新增 `pub` 都有一行说明」。
   - 处置清单的取值表没有对应这种情况的值，工作者如实写了「未归类」，没有新造取值。
   - 判断：这是契约定义上的缺口。它没有掩盖当前树中的任何成员——三行的派生事实都已写明，也可核对——所以不据此退回。建议下一次复评给「只因 B (5) 成行、不进入人口」定一个取值，或明确这类行在 M-07 第 (3)–(5) 步怎样裁定。
2. **B (5) 取数命令的口径。** 本圈的取数要能识别 `pub(…)` 与 `pub using` 两种行。M-07 第 (2) 步与此后的 B (5) 取数沿用加宽后的口径：工作者的 `evidence/cycle-28/lane-a/06-new-pub-lines.sh`，或验收者的 `acceptor/03-new-pub-lines.py`。
3. **`ManagedRuntime::close`、R-09 与第 27 圈（`752f7cb`）的其余不阻塞记录**照旧。R-09 留到 M-03 完成时退休：本步只因 M-03 而与基线不同的测试文件仍是 0 个。

## 根因与范围

- **逃逸与范围。** 本圈没有缺陷。对抗性核对的范围：
  - 模块之外：七段攻击，经四种途径取得存储，含铸造能力的尝试；外加一个对照（`02`）。
  - 九份 `.mbti` 中 `ExternalBlobStore` 的全部出现（`00`）。
  - 新入口：做了一个工作者没有做的变体（`07`）。
  - 已删除的两个方法：在源码与 README 中的残留为 0。
  - 是否还有其它改绑点：`ensure_blob_store` 只在未绑定时赋值，与契约 1「改绑」一条的除外项相同。删除 `set_blob_store` 之后，非测试源码对字段 `blob_store` 的赋值只剩这一处，在 `src/storage/blob_store.mbt` 的 `ensure_blob_store` 里。
- **复现与结构。** 不涉及同因复发。

## 下一步要达成的结果

下一步是 **M-03 第 (4) 步的首批校准**（逐项语义裁定档）。
- 依据：设计第 6 节 M-03 第 (4) 条；契约 1 C 类「裁定时点与处置清单」与「独立性的可核对条件」；任务文件 P-1、P-3、P-4 及其补充结论。
- 在 M-03 实现完成后的提交上进行，即本路合并之后的任务分支提交。B 路第 (3b) 步不改 `src/`，不影响这一前提。
- 范围：附录 H 标「M-03 末」的行共 36 行，TR-127 按复评 c23 移到 M-04 末，剩 35 行。首批取下面 6 行，覆盖两种已锁定带前提的行与四种暂定类别：
  - HX-080 `ERStorage::new`：已锁定，依据带前提，前提照该行依据所列；
  - HX-078 `trait SetupAcceptanceHook::before_setup`：已锁定，依据带前提，前提照该行依据所列；
  - HX-120 `InMemoryBlobStore::new`：暂定范围外，与 D-16 及 OOS-12 相关；
  - TR-001 `ManagedRuntime::setup`：暂定由声明驱动的框架写；
  - TR-113 `ActionWriteContext::create_fact`：暂定交互之内的写；
  - TR-142 `PostCommitContext::dispatch`：暂定交互之内的写，有自己的写的派发类行。

要成立的是：
1. 6 行各有一个归类，从五类中取一。保留类的行写明所凭的声明与写集来源，写集按存储方法实际写入的对象写。带前提的行写明前提，并说明前提在裁定提交上已成立（附 `.mbti` 行或命令输出）。
2. 依据中的 `文件:行` 在裁定提交上有效。
3. 独立性的结构条件成立：提案段与工作者条目放在单独的最后一个提交里；验收者的独立裁定只读 `<步提交>^`。
4. 内容条件成立：工作者条目与提案段中，含人口编号的行不写归类、处置、依据或写集。
5. 「暂定类别」不约束裁定；裁定结果与暂定不同的，写明理由。

**完成条件：** 第 1–5 条成立，检查点提交存在。

**下一圈的预期：**
1. 6 行全部有归类，未知 0。
2. 验收者的独立裁定与工作者至少 5 行一致。这是预测，不是通过门槛：按 P-6，裁定不一致的行按未知退回，残余为 0。
3. 首验接受。

**预计投入：**
- 工作者 30–60 分钟。依据：按提交时间，第 (2)(3) 步各约 16 分钟。裁定步要读码，比门禁步慢；M-02 各裁定步工作者实测 5–46 分钟。
- 验收者 30–45 分钟。独立裁定 6 行，加结构核对。

## 门禁

- **不得退化**（在 M-03 的步提交上）：
  - `bash scripts/ci.sh` 退出码 0；测试数 82 / 842 / 809，每一处变化都对应 `test-changes.md` 的一条；
  - `moon info && moon fmt` 后工作树无差异；
  - 九份 `.mbti` 对 `Controller::atomic_*`、`BusinessTransactionScope::atomic_*`、`set_blob_store` 的检索保持 0；
  - 44 个 SW 方法、`Controller::storage`、`Controller::driver`、`Controller::read_replica_driver`、`with_transaction`，以及三个大对象存储访问器的签名，都含 `@kernel.Cap`；
  - `Controller` 没有公开字段 `storage`；根门面不重导出 `with_transaction`；
  - `src/internal/kernel` 的公开面只有 `type Cap` 与 `Cap::mint()`；
  - 两个 `read_external_blob` 与 `ExternalBlobReadError` 的签名按 D-20 (i)，不带能力参数；
  - 契约 1 B (2)–(5) 对已落地的行成立；
  - `population.md` 与 `evidence/cycle-6/` 不改，新符号登记在 `population-additions.md`。
- **当前应红：**
  - 七份探针在 HEAD 上的 `moon check`：`[4015]` 12 处，全局键探针第 188、189 行各 1 个 `[4091]`，另外四份编译无错（`06`）。
  - 在 `e225a67` 的检出上拷入探针复跑：H-3 2/2（第 289 行）；H-4 4/4（第 216 行）；`ActionWriteContext` 的 H-1 4/4（第 422 行）与 H-2 4/4（第 319、327 行）。本圈没有重跑，沿用第 5 圈起的结果。
- **完成应绿：**
  - M-03 第 (4) 步起：上文第 1–5 条；
  - M-03 至 M-07：照设计第 6 节。

## 工作者提案

M-03 第 (3) 步（第 28 圈 A 路工作者），Claude Opus 5.5 high（新起）。分支 `claude/charming-noyce-71b73c-lane-a`，起点 `d8989bb`。提交依次是：
- `a23bfa2`：步提交，只改 `src/`；
- `5f4bc44`：证据 `evidence/cycle-28/lane-a/`、`population-additions.md` 三行、`test-changes.md` 两处、台账条目；
- `ea3cadd`：在步提交上重跑 `03`（第一次运行早于最后一次 `moon fmt`，存储测试的行号已过时），新增 `11`；
- 其后单独的最后一个提交：本文件与本路 `retro-entry.md`，只改这两个文件。

本路写到的文件除设计第 6 节「各路写哪些文件」所列（产品文件、`evidence/cycle-28/lane-a/`、`test-changes.md`）之外，还有两处：`population-additions.md`（契约 1 B (5)「新符号的行」要求新符号登记在这里）与 `docs/escaped-defects/2026-12-21-read-external-blob-by-descriptor.md`（D-16「证明形态」要求的 `tier: capability` 条目）。B 路按设计不写这两处。

M-03 保持 `开放`（第 (4) 步起未做），不标 `待审`。

1. **改动的文件**（`git diff --stat d8989bb a23bfa2`：12 个文件）：
   - `src/storage/er_storage.mbt`：删 `ERStorage::set_blob_store`；`ERStorage::blob_store` 加 `_cap : @kernel.Cap`。
   - `src/storage/blob_store.mbt`：`ERStorage::ensure_blob_store` 加 `_cap : @kernel.Cap`，包内两处调用铸造能力；新增 `ExternalBlobReadError` 与 `ERStorage::read_external_blob`（签名、语义按设计 D-20 (i)(ii)，带文档注释）。
   - `src/runtime/controller.mbt`：删 `Controller::set_blob_store`；`Controller::blob_store` 加 `_cap : @kernel.Cap`，转调时铸造；三处 `ensure_blob_store` 调用铸造；新增 `Controller::read_external_blob`（只转发，带文档注释）。
   - `src/runtime/compliance.mbt`：一处 `blob_store` 调用铸造。
   - `src/facade.mbt`：重导出 `ExternalBlobReadError`。
   - `.mbti` 3 份（diff 见步提交）：`src/storage`（新增错误类型 6 行、`read_external_blob` 1 行；`blob_store`、`ensure_blob_store` 签名加 `@kernel.Cap`；删 `set_blob_store`）、`src/runtime`（`blob_store` 签名加 `@kernel.Cap`；新增 `read_external_blob`；删 `set_blob_store`）、`src/pkg.generated.mbti`（新增 `pub using @storage {type ExternalBlobReadError}`）。
   - 既有测试 2 个文件 3 处：`.blob_store()` 加 `@kernel.Cap::mint()` 实参。新增测试文件 2 个：`src/storage/external_blob_read_test.mbt`、`src/runtime/external_blob_read_test.mbt`。
   - `README.mbt.md` 未改。
2. **文档与登记**（`5f4bc44`）：`population-additions.md` 新增 HX-128、HX-129、HX-130；`test-changes.md` 第一类加「M-03 第 (3) 步」一小节，「新增测试文件」加两行；台账 `docs/escaped-defects/2026-12-21-read-external-blob-by-descriptor.md`（`tier: capability`、`mechanism: capability-gap`、`fix-commit: a23bfa2…`）。
3. **验证命令与结果**（`evidence/cycle-28/lane-a/`，索引 `00-summary.txt`）：
   - `bash scripts/ci.sh`（`src/` 与 README 等于 `a23bfa2` 的工作树）：退出码 0，测试数 82 / 842 / 809（相对 82 / 840 / 807，native 与 js 各多 2 个，即两个新增测试块），墙钟 2 分 42 秒；之后与 `moon info && moon fmt` 之后，`git status --short -- src README.mbt.md` 都为空（`01`）。
   - `01`：九份 `.mbti` 中 `set_blob_store` 0、`Controller::atomic_*` 与 `BusinessTransactionScope::atomic_*` 0（bash 重跑一段在文件末尾；前面 zsh 下的两个计数作废）；`src/` 与 README 中 `set_blob_store` 0；`Controller` 公开字段 `storage` 0；根门面 `with_transaction` 0；`moon.mod.json` / `moon.pkg.json` 0；`src/write_model_prototype/` 与 `e225a67` 无差异；`internal/kernel` 接口只有 `type Cap` 与 `Cap::mint()`；`src/core/moon.pkg` 不导入 kernel。
   - `03`（在 `a23bfa2` 上重跑）：两个新测试的判别对照，三个变体各失败于对应断言（存储测试第 116、155、165 行，运行时测试第 124 行），还原后通过。
   - `11`：步提交新增的 `.mbti` 行里，只读入口与其错误类型的 6 行不含 `ExternalBlobStore`、`put`、`delete`、`kernel`（D-16「签名」第 2 条）。
   - `04-outsider-step.txt`（native、js）：A1–A5 在外部模块 `main.mbt` 处 `moon check` 失败（A1–A3 `[4080]`，A4、A5 `[4015]`）；P1 通过。`04-outsider-base.txt`（`d8989bb`，native）：A1–A5 通过，P1 失败。
   - `05`：反向替换后 98 个文件，相同 92、不同 3、新增 3；不同的 3 个与第 27 圈相同（README 只剩第 314、322 两行；M-01 两个文件与 `254b1e4` 的第 (1) 步还原结果逐字节相同）。
   - `06-new-pub-lines.txt`：与 `e225a67` 比新增 64 行，`pub` 行 55，`MISSING` 0（见下文偏离第 2 条）。`06-new-pub-lines-cycle27-command.txt`：第 27 圈原命令在同一提交上报 54 行、1 行 `MISSING`（根门面 `pub using` 行）。
   - `07`：D-02 五种形态各 0；含 `@kernel.Cap` 的 51 行。
   - `08`：非测试、非内部源码含 `kernel.Cap` 358 行，参数声明 51、调用实参 307、两者之外 0；铸造点 runtime 65（第 27 圈 60）、storage 40（38）。
   - `10`：七份探针 `moon check` 输出与第 27 圈相同（除短提交号）。
   - 新测试单独运行：两个文件在 native 与 js 上各 1/1 通过（SQLite 与 PostgreSQL 都在测试块内）。
4. **进度量。** `ungated-storage-symbols`：`d8989bb` 上 3，`a23bfa2` 上 0（`09`）。
5. **偏离某项做法：**
   1. **HX-128–HX-130 的处置栏。** 主 agent 答复：裁定步按契约 1 B (5)「新符号的行」与 C 类「裁定时点」在 M-07 第 (3)–(5) 步；处置与归类只用现有取值，没有适用的不新造，记为偏离。所用：归类栏取「未归类」（`population.md` 第 3 节未裁定行所用的值）；处置栏没有取值。差在：取值表的「删除」「改为私有」「加闸」是关闭类；「保留」按契约 1 B (3a) 指符号保留、它交出的写由别的行的关闭消除；「暂定」要写暂定的五类之一；「不关闭」按 C 类定义只用于已锁定的行。这三行的派生事实是不到达汇点集、不交出句柄基础集的类型，取值表没有对应「不进入人口、只因 B (5) 成行」的值。留给验收者与下一次复评。
   2. **B (5) 的取数命令。**
      - 原命令（`evidence/cycle-27/gate/03-new-pub-lines.sh`）在 `a23bfa2` 上：新增 64 行，计为 `pub` 的 54 行，`MISSING` 1 行，即 `pub using @storage {type ExternalBlobReadError}`。原因：它把不是 `fn` 形态的整行当作名字，任何登记都对不上；它的过滤 `^pub ` 也不计 `pub(all) suberror ExternalBlobReadError {` 一行（`06-new-pub-lines-cycle27-command.txt`）。
      - 加宽的两种提取：`pub using @pkg {type N}` → `N`；`pub(…) suberror|struct|enum|type|trait N` → `N`；过滤改为 `^pub[ (]`。加宽后 55 行，`MISSING` 0（`06-new-pub-lines.sh`、`06-new-pub-lines.txt`）。
      - 依据的两处原文：`population.md` 第 1 节「根门面的 `pub using` 重导出不另成行，标在原符号的行上」，所以没有为重导出另开一行，重导出位置写在 HX-128 的位置栏；设计契约 1 B (5)「名字提取」一条（取数命令要能取出名字，复评 c25 把第 25 圈取不出 `with_transaction` 名字判为命令的问题）。
      - 主 agent 的答复：先答「命令报出几行就登记几行」，我报告冲突后更正为维持本做法、作为偏离交验收者判定（见第 6 条）。加宽后的命令是否够宽、`pub(all) suberror` 一行算不算 B (5) 的「新增 `pub` 行」，由验收者判定。
   3. **写文件的方式。** 开工时我先在任务分支副本的会话里用 Bash 中的 python 脚本逐处替换，改了 `src/` 下 4 个产品文件与 2 个测试文件；第一次用 Write 新建测试文件时被 PreToolUse 钩子拒绝（会话目录不是本路工作副本）。此后没有改用 Bash 代写该文件，而是用 EnterWorktree 把会话切进本路工作副本，Write 随即放行；两个新测试文件与本文件都用 Write 写成，之后的少量文本（`population-additions.md` 三行、证据脚本）用 Bash heredoc，当时会话已在本路工作副本内。已用 SendMessage 报告主 agent。
   4. **能力增强协议第 7 节第 6 项（文档）。** 三个新符号有文档注释；`README.mbt.md` 本步不改。理由：契约 3「可执行文档」只允许改写被关闭符号的调用行，README 的大对象示例读的是应用自己传入的存储，不涉及被关闭符号；对外文档同步属 M-07（REQ-08）。台账条目「文档」一条写明了这一点。
6. **向主 agent 的提问：** 两次。
   - 第一次：HX-128–HX-130 的归类、处置与裁定步。回答（澄清）：裁定步按契约 1 B (5)「新符号的行」与 C 类「裁定时点」在 M-07 第 (3)–(5) 步，M-03 第 (4) 步的 35 行不变；依据栏只写派生事实；处置与归类只用现有取值，没有适用的不新造，记偏离；B (5) 只数 `pub` 行，重导出是否成行按取数命令的实际输出。
   - 第二次：原命令报出重导出行 `MISSING`，与 `population.md` 第 1 节冲突。回答（澄清，并更正第一次答复的最后一句）：按 `population.md` 第 1 节不另开行；取数命令要满足契约 1 B (5)「名字提取」，加宽并同时保存两份输出与这一条一致；作为偏离交验收者判定。
   - 另报告了写文件钩子的情况（第 5 条第 3 项）。
7. **实际投入：** 约 75 分钟（自估）。`ci.sh` 运行一次（2 分 42 秒）。
8. **下一步：** 按设计第 6 节，M-03 第 (4) 步（处置清单标「M-03 末」的行逐行裁定，首批校准）。
