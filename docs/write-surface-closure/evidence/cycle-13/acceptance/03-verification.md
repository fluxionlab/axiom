# 第 13 圈验收：核对记录（M-02 第 5 步）

- **克隆：** 本分支 HEAD `4bdf13c` 的干净克隆。`git diff --stat 6151702 HEAD -- src` 为空。
- **先后顺序：** 独立裁定 `01-independent-judgement.md` 先于本文件单独提交（`d98464a`），提交之后才读 `population.md` 的两栏、第 1 节 (viii)-5 与 (viii)-6、第 6 节以及工作者的重跑日志。
- **记号：** 下列命令都在克隆的仓库根目录运行；`$D` = `docs/write-surface-closure/evidence/cycle-6/derive`，`$P` = `docs/write-surface-closure/population.md`。

## 1. 派生命令的复跑

- **命令与输出。** `bash docs/write-surface-closure/evidence/cycle-6/01-rerun.sh`：脚本退出码 0，墙钟 146 秒。共 111 段，97 段退出码 0，14 段退出码 1。输出存为 `02-rerun-on-clean-clone.txt`。
- **与工作者日志的差异。** 工作者的 `evidence/cycle-13/01-rerun-log.txt` 在 `58e8bcc` 上运行。临时目录按占位比较后，只有两处不同：
  - 首行的 HEAD；
  - 工作者隐去的处置提取段。本次复跑该段的输出为：保留 4、删除 24、加闸 6、改为私有 1，合计 35。上一圈为 30，增加的 5 行是：
    - HX-116、HX-118、HX-119，加闸；
    - HX-125、HX-126，删除。
  - 输出里没有落入「原样输出整栏」一档的行。
- **`identical` 核对。** 第 12 圈的各项照旧都在，另有：
  - `first-five-columns-identical-416`；
  - `row-ids-identical`。
- **工作者日志中的标签。** 对五类标签名与「判断数」检索，只命中处置提取命令自身的命令行（第 683 行）。

## 2. 下一步第 1–6 条的逐条核对

1. **逐行归类。** 6 行的归类与处置，与独立裁定第 2 节逐行相同：
   - HX-116、HX-118、HX-119：本项关闭，加闸；
   - HX-124：范围外并已登记（OOS-13）；
   - HX-125、HX-126：本项关闭，删除。

   依据都写明了所引决定的款项：HX-116、HX-118、HX-119 引 D-16 (i)(ii)(iii)(iv)；HX-124 引 D-17 (ii)；HX-125、HX-126 引 D-17 (i) 与 D-16 (i)(v)。依据中的枚举都附出处命令，复跑的条数与依据一致：
   - `read_replica_driver` 13 行；
   - `set_blob_store(` 非测试 3 行、测试与可执行文档 0 行；
   - `blob_store()` 3 行；
   - `ensure_blob_store(` 6 行；
   - `reader : ReadExecutor` 6 行；
   - 四份边表对只读派发三个名字的检索各 0；四份汇点表对 `read_query.mbt` 的检索各 0；
   - 交出 `ERStorage` 的 11 行，减去 5 行后剩 6 行：HX-001、HX-053、HX-062、HX-073、HX-078、HX-079。

   脚本里的检索用的是真正的选择分支（`'Controller::blob_store|\.blob_store\(\)'`）。表格里的 `\|` 是 Markdown 转义，不是字面竖线，所以得到的 0 不是空检。
2. **改绑行写明后果。** HX-125、HX-126 的依据都写了两点：
   - 换掉之后，既有描述符经内核解析不到载荷，引 `evidence/cycle-12/review-c10-reply/verification.txt` 第 2 节；
   - 被改动的是调用时全部 `ExternalBlobRef` 列的既有载荷。

   HX-126 另写了第三种情形：参数为 `None`，且 schema 没有声明 `ExternalBlobRef`。验收者从源码核对了它的前提：
   - `schema_declares_external_blob_ref` 同时查实体列与交互载荷（`src/storage/blob_store.mbt:425`–`:438`）；
   - 内核写进存储的两处都按声明的阈值表取列（`blob_store.mbt:515` 起，`controller.mbt:2852` 起）。
3. **需要新范围判定的，先定再交。** 工作者的两个问题由主 agent 登记为 D-17（`4feb67c`），并在账本加 OOS-13，都在本步提交之前。
   - D-17 (ii) 的退路条件是「内核经副本 driver 有写路径」。验收者独立核对为不成立，见独立裁定第 1 节。
   - D-17 没有经过独立评审，见验收记录「不阻塞的记录」。
4. **条件锁定的复核。** HX-001、HX-078、HX-080、HX-081 的依据只改了一处：原末句「须复核」改为复核结果。归类栏不变。
   - 按公共前缀核对，被替换的恰是原末句：前三行与 HX-081 是「，归类 HX-126 的那一步须复核本行，不一致时随之改判。」，HX-078 是「，本行结论在归类 HX-126 的那一步复核。」。
   - 复核结论与独立裁定第 3 节一致：条件满足，结论不变，锁定解除。
   - HX-078 的依据把 driver 一侧写作 OOS-03；独立裁定写作 OOS-05 / OOS-03。归类相同，结论不受影响。
5. **独立性的提交顺序。**
   - 提案的「范围与计量」只列组名、编号、行数与判断数。
   - 重跑日志不打印归类栏与第 6 节。
   - 验收者用编号差集命令取得本步 6 行，独立裁定单独提交于 `d98464a`。
   - 偏离：验收者提交裁定之前读到了提案第 2–6 条，见验收记录「不阻塞的记录」第 1 条。
6. **派生不退化。**
   - `01-rerun.sh` 相对 `6151702` 只在末尾追加 22 行（一个 hunk `@@ -162,3 +162,25 @@`，删除 0 行），原有各段在复跑中输出不变。
   - `population-identical`、`view-rows-identical`、`row-ids-identical` 都输出；编号集合与 `6151702` 相同；416 行的前五栏逐行不变（`first-five-columns-identical-416`；另由一次性脚本逐行比对，变化 0）。
   - `6151702` 上已归类的 48 行：
     - 归类栏变化 0；
     - 依据只在第 4 条所列 4 行变化；
     - 6 行新归类，其余 362 行仍为「未归类」。
   - `write-surface-closure-acceptance.md` 的改动只有一个 hunk（`@@ -168,4 +168,29 @@`），落在「## 工作者提案」（第 167 行）之后。

## 3. 组的共用条件与反例（设计第 6 节）

- **(viii)-5，经内核对象取得它持有的大对象存储。**
  - (a) 的命令在克隆上输出 3 行：HX-118、HX-119、HX-116，没有 `MISSING`。
  - 反例 HX-120 `InMemoryBlobStore::new`（`src/storage/pkg.generated.mbti:455`）：它没有接收者，返回新建的存储，不在 (a) 的输出里。
  - 九份 `.mbti` 中出现 `ExternalBlobStore` 的其余行，都不是以接收者调用、返回存储的方法：`Controller::new`、`new_managed_controller`、`ERStorage::new` 的参数，`with_blob_store` 与两个 `set_blob_store` 的参数，以及 `pub impl`。所以共用条件能把这些行分出去。
- **(viii)-6，由 (xii) 成行。**
  - (a) 输出 3 行。`rebind-sites.tsv` 中 `REBIND:` 4 处，`rebind-edges.tsv` 1 条边，与第 12 圈锁定的附录 E 相同。
  - 反例 TR-015、TR-035 是 3.1 的行（来源 (i)，「经调用；execute×1」），它们的所在声明是改绑点，但不在 (a) 的输出里。
- **判断数。** 两组各计共用条件 1 个、组内各行 1 个，共 8 个；条件锁定的复核 4 个；合计 12 个判断、6 行，在上限之内。
  - 两组都没有孪生行：HX-118 与 HX-119 的方法体与调用方不同，HX-125 与 HX-126 也不同。
  - 不计孪生只会多计，不影响上限。

## 4. 其它

- 九份 `.mbti` 对 `Controller::atomic_*`、`BusinessTransactionScope::atomic_*` 的检索为 0。
- REQ-11：对 `6151702..4bdf13c` 在 `docs/` 下的加行做下游业务词的一次性检索，命中 0；词表不写入文档。
- 本步不改 `src/`，验收没有建测试道（设计第 6 节 M-02）。
