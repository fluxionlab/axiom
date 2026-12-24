# 第 12 圈验收：核对记录（M-02 第 4 步）

克隆：本分支 HEAD `513c19f` 的干净克隆（`src/` 与 `0a81e35` 相同，`git diff --stat 0a81e35 HEAD -- src` 为空）。独立裁定 `01-independent-judgement.md` 先于本文件单独提交（`d942b0f`）。下列命令都在克隆的仓库根目录运行；`$D` = `docs/write-surface-closure/evidence/cycle-6/derive`，`$P` = `docs/write-surface-closure/population.md`。

## 1. 派生命令的复跑

- `bash docs/write-surface-closure/evidence/cycle-6/01-rerun.sh`：脚本退出码 0，墙钟 140 秒，97 段，84 段退出码 0、13 段退出码 1。输出存为 `02-rerun-on-clean-clone.txt`。
- 与工作者的 `evidence/cycle-12/01-rerun-log.txt`（在 `cda9f7c` 上运行）相比，只有首行的 HEAD 不同（临时目录路径按占位比较）。
- 本步各 `identical` 核对都在输出里：`population-identical`、`view-rows-identical`、`first-five-columns-identical-376`、`s5-identical`、`s5-seeds-identical`、`s5-edges-identical`、`handout-derived-identical`、`sens-identical`、`rebind-sites-identical`、`rebind-seeds-identical`、`rebind-edges-identical`、`rebind-dispatch-identical`；接收者计数段输出 `34 22 12`。
- 日志里没有归类栏与第 6 节：对五类标签名检索只命中处置提取命令自身的命令行（第 683 行），输出只有计数。

## 2. 下一步第 1–7 条的逐条核对

1. **编号钉住。** `diff <(grep -oE '^\| [A-Z]{2}-[0-9]+ ' $P | tr -d '| ' | sort) <(cut -f1 $D/row-ids.tsv | sort)` 无输出；`row-ids.tsv` 416 行，无重复编号。`ecaf7c4` 上的 376 行，前五栏（编号、来源、符号、位置、汇点/交出）在本提交上逐行都在（`comm -23` 计数 0）。
2. **定义补齐与重新派生。**
   - 写能力 trait 表 12 个，与独立裁定第 1 节逐个一致：能 8（`DatabaseDriver`、`TransactionConn`、`ExternalBlobStore`；扩展点 5 个为「能（经参数）」），否 4。表里前三个写作「能」，没有标「（经 Self）」，但处理与契约「经 Self」一种相同（改动方法的调用点进入汇点集：S3、S4、(vi)、(ix)-4 与 S5）。
   - S5：原始 13 条中汇点 6 条、所在声明 3 个，与独立裁定第 2 节相同；S5 闭包 121 个公开声明都已是行。附录 C 中 `ERStorage` 的 27 个节点都映射到 SW 行（检索非 SW 映射为 0）。
   - 句柄基础集：50 个类型（49 个公开类型加私有的 `FaultInjectingTxConn`），闭合加 `AsyncCleanupHookContext`、`AsyncReturnContext`，与独立裁定第 3 节相同。排除只有 `Controller`。
   - 交出位置：验收者的独立脚本 `scripts/independent_handout.py` 得到 153 处，与 `handout-derived.tsv` 按位置比对双方差集都为空。`handout.tsv` 的 105 处都在其中，新增 48 处全是返回值（45）或公开字段（3）。
   - 新增 40 行（HX-087–HX-126）全部「未归类」。下一步点名的四个符号各成一行：HX-116 `Controller::blob_store`、HX-117 `Controller::initialize_scheduler_only`、HX-118 `ERStorage::blob_store`、HX-119 `ERStorage::ensure_blob_store`。
   - `population-identical` 与 `--view` 的 416 行在复跑里成立。
3. **处置标记。** 本提交与 `ecaf7c4` 相比，标签变化的恰是 30 行，即 `ecaf7c4` 上的全部「本项关闭」行，变化只是加「处置：X」，原有前提并入同一括号。处置与设计逐行对照：删除 22（TR-002、TR-003、TR-098、TR-099、TR-102–TR-110、TR-133–TR-139、HX-060、HX-061，依据 D-06），改为私有 1（HX-053，D-03），加闸 3（HX-043 `with_transaction`、HX-054 `driver()`，D-03；HX-055 `read_replica_driver`，D-15），保留 4（HX-001、HX-058、HX-080、HX-081）。第 0 节的处置提取命令输出相同计数。第 1 节 (viii) 两组共用的归类口径一段已改为引用契约 1 C 类。
4. **定向扫查。** (xi)-1 的命令给出 11 行。依据有变化的恰是 5 行：HX-001、HX-058、HX-078、HX-080、HX-081；每行原依据逐字保留，只在末尾追加一句（按公共前缀长度核对）。追加内容与独立裁定第 5 节一致：交出 `ERStorage` 的 4 行另含 HX-118、HX-119 加闸的前提，并以 HX-126 为条件带条件锁定；HX-058 结论不变。其余 6 行只记在 (xi)-2，依据不动。HX-081 的依据没有加 D-16 (v) 原先那句。
5. **锁定不动。** 已归类的 48 行：编号集合不变；标签只在第 3 条所列 30 行变化，依据只在第 4 条所列 5 行变化。`01-rerun.sh` 相对 `ecaf7c4` 删 1 行（原先打印 `$7` 的一段，改为打印编号与行数）、加 68 行，原有其余各段逐字未改。
6. **独立性的提交顺序。** 提案「范围与计量」（第 2 条）只列编号、行数与计数；重跑日志不打印归类栏与第 6 节。验收者的独立裁定在 `d942b0f` 单独提交。偏离见验收记录「根因与范围」。
7. **Q1、Q2。** 类型集 50；HX-121–HX-123（`CustomHandle::new`、`LookupHandle::new`、`RealDictionaryHandle::new`）成行；根门面 `src/pkg.generated.mbti:24`、`:26`（`facade.mbt:416`–`:417` 的 `pub using`）并入 SC-018、SC-019，记在附录 D。改绑：可变字段 5 个、赋值 7 处、改绑点 4 处，与独立裁定第 4 节逐处一致；新行 HX-124–HX-126；两个 `on_setup` 已是 TR-015、TR-035，派发点的所在声明是 TR-128、TR-129。

## 2a. 定向扫查的人口核对

- 已锁定的 3.2 行共 25 行：`grep -E '^\| (HX|SC)-[0-9]+ ' $P | awk -F'|' '$7 !~ /未归类/'`。
  - 其中 11 行在 (xi)-1 的范围里；
  - HX-053 在独立裁定第 5 节另列；
  - 其余 13 行是 HX-042–HX-049、HX-054、HX-055、HX-059、HX-060、HX-061。
- 这 13 行不受扩大的汇点集与句柄基础集影响，理由各是：
  - **HX-043、HX-054、HX-055、HX-060、HX-061**：符号本身加闸或删除（处置见第 2 节第 3 条），交出的是事务、driver 或已删除的作用域，都没有到大对象存储的途径。
  - **HX-042、HX-044–HX-049**：driver 包的交出。driver 包不导入 `storage`、`runtime`（(viii)-2 (b)），交出的 driver、事务都没有到大对象存储或 `ERStorage` 的途径。
  - **HX-059** `run_in_retryable_framework_transaction`：回调参数只有 `&TransactionConn`、隔离级与尝试次数（`src/runtime/pkg.generated.mbti:432`），没有到大对象存储的途径。
- 附录 D 中已是行的 9 处（SC-018–SC-021、SC-027、SC-028、SC-036–SC-038）都是「未归类」，不在锁定行里；锁定的 25 行中没有 SC 行。

## 3. 其它

- 九份 `.mbti` 对 `Controller::atomic_*`、`BusinessTransactionScope::atomic_*` 的检索为 0。
- REQ-11：对 `ecaf7c4..513c19f` 在 `docs/` 下的加行做下游业务词的一次性检索，命中 0；词表不写入文档。
