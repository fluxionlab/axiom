# 第 38 圈 B 路验收者：读工作者材料之前的独立核对（M-04 第 (2a0) 步）

**提交号。** 提案提交 `P` = `0e88642`（`git diff --name-only P^ P` 恰为本路 `proposal.md` 与 `retro-entry.md`）。起点是派发提交 `76abaa2`。步提交 `155d721`、`f6fa640`、`7e20c0a`、`6db1637`、`3102af1`，只改 `evidence/cycle-38/lane-b/` 下的文件；`git diff --name-only 76abaa2 0e88642 -- src README.mbt.md docs/write-surface-closure/evidence/cycle-6` 为空。`out/` 由 `run.sh 7e20c0a` 生成，`7e20c0a` 与 `0e88642` 的 `src/` 相同。

**读序。** 判据取自上一版验收记录「下一步要达成的结果」B 路一条与预期第 1、3 条、设计第 6 节 M-04「(2a0)」、契约 1 B (7)、第 6 节「新定义先试跑」与「派发的补充」(2)、账本 N-49 (3)、复评 c36 的结论与 `evidence/cycle-37/review-c36/`、报告二第 2 节第 9 项。取提交号时用了 `git log --format='%h %ci'` 与逐提交的 `git diff --name-only`，看到了文件名。逐提交的标题此前在 `git log --oneline` 里看过一次，内容只是步编号与「行见 `evidence/cycle-38/lane-b/`」。读了本步的脚本源码与 `out/` 下的输出（这些是本步交付的事实）。写本文件之前，没有打开 `proposal.md` 与 `retro-entry.md`。

**干净克隆。** 本角色暂存子目录下的 `clone`（从本路工作副本克隆，检出 `0e88642`），在其中运行 `bash …/lane-b/run.sh 7e20c0a <暂存>`，墙钟 11 分 32 秒。

## 1. P1 的两张输入表

- 在干净克隆上重跑得到的表，与提交里的 `out/chain-step/tables/` 逐字节相同（28 个文件）。
- 本角色用 `evidence/cycle-37/review-c36/stale_check.py` 自己跑（`01-stale-independent.txt`）：
  - 新表在 `0e88642` 上：`sink-encl --at 0` 140/140，`all-edges2 --at 0` 205/205，`--at 2` 232/232，过期 0。
  - 旧表（`evidence/cycle-6/derive/`）在 `0e88642` 上过期 75、87、76，与复评 c36 的数相同。
  - 反过来，新表在 `0a81e35` 上过期 74、89、76，旧表在 `0a81e35` 上过期 0。门禁能分出两棵树。
- 去掉行号后，新旧两张表的内容逐行相同（`sink-encl` 140 行，`all-edges2` 632 行）。
  - 另外取了两棵树上汇点的原始检索条数：S3 113、S4 70、S5 13、storage 包 83，两棵树相同。
  - 派生的各张表的行数也与存档相同。只有 `rebind-sites` 7 → 6、`rebind-edges` 1 → 0、`handout` 105 → 104、`handout-derived` 153 → 152 不同，对应 D-17 删除的 `set_blob_store` 与 D-03 私有化的 `Controller.storage`。
  - 所以第 36 圈以前对加闸改动的描述（只加能力参数，不增减汇点与调用边）在这两张表上成立；过期只是行号移动。
- **判定：成立。**

## 2. 派生全链

- **正对照（`0a81e35`）。** 本角色在暂存里另跑一次 `chain.sh 0a81e35`，保留 `tables/`，自己逐个 `cmp`：
  - 存档 26 张表全部逐字节相同；
  - 生成的 `population.md` 与文档相同；
  - `p1-output.txt` 与 `evidence/cycle-22/p1-output.txt` 相同；
  - 用本次派生的表跑 `01-rerun.sh` 各段的日志（`rerun.log`），与同一棵树上原样运行存档脚本的日志（`rerun-archive.log`）相同，也与工作者本地的 `rerun.log` 相同（除第一行临时仓库的提交号）。
  - **判定：成立。**
- **本步提交。** 链本身各层（`log.txt` 里 34 条命令）全部退出码 0。
  - 去掉计时后，日志与提交里的相同。`view.md` 与 `p1-output.txt` 逐字节相同。
  - 视图 414 行，比 416 少 HX-053、HX-125、HX-126（已删除或改为私有），新出现 `Controller::storage` 一行。
  - 报告二第 2 节第 9 项的两处失败（`closure.py` 的 `ValueError`、生成器在 `Controller::setup_with_mode` 处的断言）不再出现在链的各层里。
- **`01-rerun.sh` 的 162 段在本步提交上**（本角色修正下文的路径之后在干净克隆上的结果，`03-…txt`；与工作者本地的 `rerun.log` 只差第一行）：
  - 非零退出 24 段：其中 16 段在 `0a81e35` 上同样非零，存档脚本在原树上也是如此（多数是检索为空时 `grep` 的退出码，第 160 段是与 `299e127` 的差异）；第 30 段反过来由 1 变为 0（非测试代码里出现了 `Cap::mint()`）。
  - 由 0 变为非零的 8 段：
    - 第 40、101、156–158 段是比较输出与 `0a81e35` 上的位置或结果，行号或删除的符号使比较不同；P1 的输出去掉行号后与第 22 圈相同（`post-checks.txt` 第 2 节，本角色复跑一致）。
    - 第 39、154、161 段带 Traceback：
      - 第 39 段：完整生成 `population.md` 时取不到已删除的 `ERStorage::set_blob_store` 行（`StopIteration`）。链的生成器副本写明在新树上只有 `--view` 有意义。
      - 第 154 段：`disposition.py check` 用已锁定 `population.md` 的 `0a81e35` 行号读当前树的 `.mbti`，读到别的行，取不到 HX-057 的类型。
      - 第 161 段：`299e127` 上的旧生成器在新树上照旧断言失败。这是历史版本的对照段。
    - 三段都不是派生的层：链的各层和视图另有命令，都跑通了。M-07 第 (2) 步若需要在最后一个提交上完整生成 `population.md`，本步没有提供。
  - **判定：成立**，所指限于从当前树逐层派生的各层与视图。三段 Traceback 见上文，记录在验收结论里。
- **缺陷（证据工具，非产品）：`chain.sh` 在不是 worktree 的克隆里看不到历史提交。**
  - 第 48 行用 `git -C "$LANE" rev-parse --git-common-dir` 写 alternates，但写之前已经 `cd` 进临时树。在 worktree 里这条命令返回绝对路径，在普通克隆里返回 `.git`，于是 alternates 指向临时树自己。
  - 结果是读早先提交的 9 段在两棵树上都失败：4 段 exit 128，5 段输出变化（`02-…txt` 与 `03-…txt` 的差异）。
  - `0a81e35` 上的对照比较的是同一环境里的两份日志，两边一样失败，所以照常报「相同」，没有报出问题。
  - 换成绝对路径（`--path-format=absolute`）后，两棵树的日志与工作者的相同。
  - 链的各层、视图、P1 输入表、`stale_check` 不读历史提交，不受影响。
- **存档缺口。** `rerun.log` 被仓库的 `.gitignore`（`*.log`）忽略，提交里没有。各段结果只有 `post-checks.txt` 的摘要。本角色把两次运行的逐段退出码存为 `02-…txt`、`03-…txt`。

## 3. B (7) 的上溯命令

- 在干净克隆上重跑，`out/b7-step/`、`out/b7-control/` 与提交里的逐字节相同。
- **本步提交（`7e20c0a`，与 `0e88642` 的 `src/` 相同）。**
  - 检索的原始条数是 358，铸造点表 358 行，两者相等。
  - `kernel.Cap` 共 423 行：铸造实参 358，参数声明 65，其他 0，与第 36 圈验收记录的数相同。
  - 上溯到 105 个公开函数，其中 2 个不是人口行：`ManagedRuntime::close`（`src/facade.mbt:1084`）、`Controller::build_source_map`（`src/runtime/controller.mbt:1843`）。后者就是第 35、36 圈验收记录交来的那一个。
  - 按设计，补行在第 (8) 步首步的重跑里做，本步只交命令与对照。
  - 抽查 `functions.tsv` 7 行，编号与 `population.md` 的符号一致。
- **工作者的对照**（`b7/control.mbt.txt`，storage 包）：报出直接铸造的公开函数，也报出经私有助手的；带能力参数的那个不报。**成立。**
- **本角色另派生的变体**（`b7-variants/`，runtime 包，命令原样不改）：
  - 两层私有链，报出 `acc_b7_two_level`；
  - 只以函数值引用的私有助手，报出 `acc_b7_value_ref`；
  - 闭包里的铸造，报出 `acc_b7_closure`；
  - 局部绑定与结构体字段持有能力：报出 `acc_b7_local_binding`，「其他」1 条（字段），「铸造不是直接实参」1 条。
  - 四种都被报出，没有被静默放过的。
- **判定：成立。**

## 4. `carry.py --bases`

- 在干净克隆上重跑，`out/carry/` 与提交里的逐字节相同。
- 原脚本 `unresolved-*` 18 行，副本 0 行。12 行对照里 11 行由「重裁」变为「沿用」；HX-124 仍是「重裁」，理由是两条前提 unknown 与一个在基线上已删除的声明，两个版本都有，不是 `unresolved`。
- 全体只有 17 行改变结论，都是「重裁」→「沿用」。这些行的基线提交（`de04ad1`、`2997531`）与目标 `9043118` 的 `src/` 相同（`git diff --name-only` 为 0），所以「沿用」是应得的。
- **本角色的反例**（`carry-negative/`；N-49 (3) 只要求不再报 `unresolved`，「新定义先试跑」要求另有已知反例）：
  - 目标 1 在 `9043118` 上改三处：
    - `with_isolated_pg_db` 的方法体：HX-042 行标记之后引用的声明；
    - `src/driver/moon.pkg`：整文件比较，是新加的路径；
    - `ActionWriteContext::create_facts_batch` 的方法体：TR-114 组标记之后引用的声明。
    - 结果：HX-042、HX-044–HX-049 与 TR-114、TR-116–TR-119、TR-131 全部变为「重裁」，理由指名改动的声明。没有改动其引用的 HX-002、HX-050、HX-051、SN-007 仍是「沿用」。
  - 目标 2 只改 `pkg.generated.mbti` 中 `Controller::storage` 一行，即 HX-127，是附加文件的行，归到写它的提交：HX-002、HX-050、HX-051、SN-007 变为「重裁」，HX-042 仍是「沿用」。
  - 新加的三种归属方式各有一个反例，都能分出来。
- 自有归属的逐行核对：反例运行的 `rows.tsv` 里，原脚本归错的 TR-112、TR-120、TR-128–TR-130、TR-132、HX-057、HX-120、HX-044、HX-046、HX-080、HX-124 在副本里都归到本行的符号。
- **判定：成立。**

## 5. 其余

- `evidence/cycle-6/derive/` 未改，`src/`、`README.mbt.md` 未改（见开头）。本路改动的文件都在 `evidence/cycle-38/lane-b/` 之内，合并前核对的交集只可能是空集。
- 本步不改 `src/`，按「验收的范围」不建测试道、不运行 `ci.sh`。
