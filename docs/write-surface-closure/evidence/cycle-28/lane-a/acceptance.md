# 第 28 圈 A 路验收（M-03 第 (3) 步）

（验收者覆盖本段之上的内容；工作者提案段留在末尾。）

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
