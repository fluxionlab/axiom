# 工作者提案（第 38 圈 B 路，M-04 第 (2a0) 步）

M-04 第 (2a0) 步，派生档，只读 `src/`、只写本路证据目录。工作者 Claude Opus 5.5 high，新起，工作副本 `prompt/output/lanes/lane-b`（分支 `claude/charming-noyce-71b73c-lane-b`，起点 `76abaa2`）。下文不带路径的文件名都指 `docs/write-surface-closure/evidence/cycle-38/lane-b/` 下的文件；`$S` 指本角色的暂存子目录。

- **提交。**
  - 步提交（脚本）：`155d721`、`f6fa640`、`7e20c0a`。后两个只改脚本：`f6fa640` 给派生链加上 `01-rerun.sh` 各段的重跑与对象库共享；`7e20c0a` 改 `carry/run.sh` 的一处 `grep -P`（本机 `grep` 不支持），以及 `run.sh` 少存一份与 `rerun.log` 相同的日志。
  - 输出提交：`6db1637`，即 `run.sh 7e20c0a` 的全部输出（`out/`）。
  - 顾问之后补的核对：`3102af1`。
    - `post_checks.sh` 与它的输出 `out/post-checks.txt`。
    - `carry/attr_check.py` 与它的输出 `out/carry/attr-check.txt`。
    - 这次不改已有脚本与输出。
  - 本文件与 `retro-entry.md` 放在其后单独的最后一个提交里。
- **范围**：`src/` 与 `README.mbt.md` 自 `76abaa2` 起无差异；`evidence/cycle-6/derive/` 无差异（`out/unchanged.txt`，两条命令的退出码都是 0）。只新增 `evidence/cycle-38/lane-b/` 下的文件。

1. **交付的文件。**
   - `run.sh <rev> <scratch>`：入口，依次跑下面四项，输出写到 `out/`。
   - `chain/`：派生全链。
     - `chain.sh <src-rev> <out> [<docs-rev>]`：从 `<src-rev>` 的树逐层派生，每层只读本次派生出的下层表。
     - `derive_sites.py`：各汇点检索与种子表的取数。
     - `poslib.py`：把 `0a81e35` 行号上的判定与常量按「所在声明 + 声明内文本序号」带到目标树；带不过去的报出，不猜。
     - `gen_population.py`、`handle_types.py`、`handout.py` 是 `evidence/cycle-6/derive/` 的改动副本，改动写在各自文件头。`handout.py` 逐字复制，只为让它导入改过的 `handle_types.py`。
   - `b7/`：契约 1 B (7) 的上溯命令。
     - `trace.py`、`trace.sh <rev> <out> [<docs-rev>] [control]`。
     - `control.mbt.txt`：对照代码。
   - `carry/`：
     - `carry.py`：`evidence/cycle-29/carry.py` 的改动副本，改动写在文件头。
     - `run.sh`：12 行对照的入口。

2. **验证命令与退出码**（都在 `7e20c0a` 上：`bash docs/write-surface-closure/evidence/cycle-38/lane-b/run.sh 7e20c0a $S/step`，退出码 0，墙钟 523 秒）。
   - **P1 的两张输入表**（`out/chain-step/tables/sink-encl.tsv`、`all-edges2.tsv`）。
     - `stale_check.py` 对新表：`--at 0 sink-encl.tsv` 140/140 可解析，stale 0；`--at 0 all-edges2.tsv` 205/205，stale 0；`--at 2 all-edges2.tsv` 232/232，stale 0。三次退出码都是 0（`out/chain-step/stale-check.txt`）。
     - 上面三次是在派生树里跑的，`HEAD` 是派生树自己的提交。在本仓库根目录对已提交的新表以 `7e20c0a` 重跑，结果相同：140/205/232 全部可解析，stale 0，退出码 0（`out/post-checks.txt` 第 1 节）。
     - 对旧表 `evidence/cycle-6/derive/`，在 `7e20c0a` 上：stale 分别为 75、87、76，三次退出码都是 1（`out/stale-old.txt`）。
     - D-19 P1（`evidence/cycle-22/p1.py`，组 `all` 加五个属主检查）在新表上的输出：`out/chain-step/p1-output.txt`。与 `evidence/cycle-22/p1-output.txt` 逐字节比有 125 行不同；把 `:行号` 去掉后 `diff` 退出码 0（`out/post-checks.txt` 第 2 节）。
   - **派生全链，`0a81e35` 上的正对照**（`out/chain-0a81e35/`）。
     - 26 张表与 `evidence/cycle-6/derive/` 逐字节相同（`control.txt`）：24 张派生表，加照抄的输入 `row-ids.tsv`、`storage-consumers.tsv`。
     - 生成的 `population.md` 与 `7e20c0a` 的 `population.md` 逐字节相同。
     - 视图与存档生成器的视图相同。
     - P1 输出与 `evidence/cycle-22/p1-output.txt` 相同。
     - `01-rerun.sh` 的 162 段改为读本次派生的表（`rerun-script.diff`）。它的日志与同一棵树上用存档表跑原脚本的日志逐字节相同（`log.txt` 末尾的 `cmp`，日志 `rerun.log`）。日志里有 17 段非零退出，是原脚本自己记下的计数与比对结果，两种输入下相同。
   - **派生全链，`7e20c0a` 上跑通**（`out/chain-step/`）。
     - `log.txt`：37 条命令的退出码都是 0；`chain completed`。
     - 26 张表在 `tables/`。sinkprobe 的 ERROR 为 0，native 与 js 相同。
     - 判定带过去的情况：storage 83/83，S4 70/70，S5 13/13，改绑 6/6；无 `UNLABELED` 位置。另有一条带不过去的判定（`er_storage.mbt:81`，所在声明已删）。
     - 生成器带不过去的位置 4 个（`log.txt` 的 `#position-not-carried`）。行号钉不到行的编号 3 个：`#gone-id` HX-053、HX-125、HX-126。没有钉到编号的行 1 个：`#new-row`，符号 `Controller::storage`，`src/runtime/pkg.generated.mbti:439`。
     - 视图在 `view.md`。
     - `rerun.log`：162 段都跑完，非零退出 24 段（`0a81e35` 上 17 段）。两次运行退出码不同的段、以及有 Traceback 的段，逐段列在 `out/post-checks.txt` 第 3 节。
       - 有 Traceback 的 3 段，**未修，列为未关闭**：
         - 第 39 段：生成器全文模式，`StopIteration`，在找已删除的 `ERStorage::set_blob_store` 那一行时。
         - 第 154 段：`disposition.py check`，`AssertionError`，断言文本见 `out/post-checks.txt` 第 3 节。
         - 第 161 段：`299e127` 上未改的生成器读新表，在 `Controller::setup_with_mode` 处断言失败。这是 (2a0) 依据里报告的原失败；本链的改动副本在同一处不失败（第 40 段、`view.md`）。
         - 前两段读的是按 `0a81e35` 人口行写成的全文模板、归类与处置模块；在改过的树上怎样写这些行，属于人口行的裁定，本步没有做。
       - 其余 6 段不同是比对结果或计数变了，没有 Traceback：
         - 第 30 段是铸造点计数；
         - 第 40 段是视图与存档不同；
         - 第 101 段：`set_blob_store(` 检索 0 条；
         - 第 156–158 段：P1 与存档比只差行号。
   - **B (7) 上溯命令**（`out/b7-step/`）。
     - 铸造点表 `mint-sites.tsv` 358 行，等于原始检索 `git grep -c -F 'Cap::mint()'` 的 358（`summary.txt` 的 `equal: yes`）。
     - `kernel.Cap` 出现 423 行：调用实参 358，签名里的参数声明 65，其它 0，铸造不直接作实参的 0（`cap-forms.txt`）。
     - 上溯：所在函数自身带能力参数的 46 处；所在函数是公开的或 trait 实现方法的 77 处；在 65 个私有声明里的 235 处经 `closure.py private` 上溯（`climb-edges.tsv`），没有找不到非测试调用方的私有声明。
     - 到达 105 个公开函数（`functions.tsv`）。在 `population.md` 与 `population-additions.md` 里按「包 + 声明名」都找不到的 2 个：`ManagedRuntime::close`（`src/facade.mbt:1084`）、`Controller::build_source_map`（`src/runtime/controller.mbt:1843`）。
   - **B (7) 对照**（`out/b7-control/`）。在副本的 `src/storage/er_storage.mbt` 末尾加 `control.mbt.txt`，加后 `moon check --target native` 退出码 0（`control-moon-check.txt`）。
     - 铸造点 361 = 原始检索 361。
     - 报出新增的 `ERStorage::b7_control_forward`（直接铸造）与 `ERStorage::b7_control_via_helper`（经私有助手）。
     - 带能力参数的 `ERStorage::b7_control_gated` 止于 `cap-param`，没有报出（`trace.tsv`）。
   - **`carry.py --bases`**（`out/carry/`）。参数照第 34 圈：`--pop 9043118:…/population.md --base 0a81e35 --bases evidence/cycle-34/bases.tsv --target 9043118`。
     - 第 29 圈脚本：沿用 57、重裁 359，含 `unresolved-*` 的行 18。
     - 本副本：沿用 74、重裁 342，含 `unresolved-*` 的行 0（`control.txt`、`run.txt`）。
     - 对照的 12 行逐行原因见 `control.txt` 第一节。11 行没有原因。
       - HX-124 仍是重裁。原因 4 条：`premise-unknown` 2 条（C37、C38），`base-missing` 2 条，见 `control.txt` 第一节。
       - 这 2 条 `base-missing` 是第 29 圈脚本对该行没有报过的原因种类；那次报的是 `unresolved-cite`。
     - 两次运行结论不同的 17 行列在 `control.txt` 第二节。
     - 归属核对（`out/carry/attr-check.txt`），因为「没有 `unresolved`」分不出归对与归错。
       - 每行的 `own=` 身份按名字对照该行的符号。字段归到所属类型，trait 方法归到 trait，变体归到枚举；写成位置描述的 32 行列出、不核对。
       - 本副本核对 384 行，不符 0。第 29 圈脚本核对 381 行，不符 16，逐行列在该文件，其中 9 行在第 29 圈脚本下是沿用。
       - `population-additions.md` 的 5 行按本副本的规则取得的身份都是该行的符号。

3. **进度量**：本步不改变 `ungated-plumbing`（派生档）。

4. **偏离与说明。**
   - 派生链的分工：
     - 每层的取数（检索、sinkprobe、`closure.py`、`wsc_pop.py`）照存档的命令与脚本。
     - 不从树派生的输入只有三类：存档里人工下的判定列（S4、S5、storage 附录 A.2、改绑理由），按身份带到目标树，带不过去的列出。「带过去」指同一所在声明、规范化后同一调用行文本，不保证判定所依据的 SQL 文本没有变；带错的 S4 读标签会让 `sink-encl.tsv` 少一个汇点。本步没有逐处核对；S2 的五个助手名与写集的四个种子名；`row-ids.tsv`、`storage-consumers.tsv` 与生成器的归类模块。
     - 新树上生成器用 `NEWTREE=1` 跳过归类模块（它们按人口行写成），只出视图；`population.md` 全文只在 `0a81e35` 上重生成与比对。
   - 派生树用 `.git/objects/info/alternates` 读本仓库的对象，原因是 `01-rerun.sh` 有段落读较早的提交。本仓库只读不写。
   - `01-rerun.sh` 读 `299e127` 上派生目录的一段保留了存档路径，替换差异在 `rerun-script.diff`。
   - B (7) 的成员核对只按「包 + 声明名」匹配，不看行号。

5. **向主 agent 的提问**：无。

6. **下一步**：交本路验收者。第 39、154 段的未关闭项供 M-07 第 (2) 步或主 agent 安排。

7. **实际投入**：按提交时刻，派发提交 `76abaa2` 21:56，输出提交 `6db1637` 22:48，补充核对 `3102af1`。`run.sh` 单次 523 秒。
