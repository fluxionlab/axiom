# 写入口人口（REQ-01）

本文件是核心目标 1 契约 C 类的固定人口，由 M-02 第 1 步派生。`src/` 与提交 `0a81e35` 相同（`git diff --stat 0a81e35 HEAD -- src` 为空），下文的 `文件:行` 都指这棵树。第 3 节的行表与五个附录（M-02 第 4 步加附录 C、D、E）由一次性脚本 `evidence/cycle-6/derive/gen_population.py` 从第 1 节各命令的原始输出拼成；脚本只做连接与编号，不做判断。归类与依据只在第 3 节的「归类」「依据」两栏；第 5 节的校准行与第 6 节所列按组归类的行之外都是「未归类」。

本节以下的 `$D` 指 `docs/write-surface-closure/evidence/cycle-6/derive`。全部命令在仓库根目录以 bash 运行。`sinkprobe.sh`、`closure.py`、`wsc_pop.py`、`handout.py` 都是一次性取数脚本，不是门禁，不维护：
- `sinkprobe.sh`：把仓库在给定提交上克隆到临时目录，给指定声明加 `#deprecated`，运行 `moon check --output-json`（native 与 js），列出编译器报告的每个引用点。
- `wsc_pop.py`：把 `文件:行` 归到它之前最近的、顶格的顶层声明。可识别 `impl … with` 与 `fn[T]`（R-05）。
- `closure.py`：用前者向上求调用闭包。
- `handle_types.py`：在 `.mbti` 上求句柄类型集的不动点。
- `handout.py`：用这个类型集扫描 `.mbti`，列出交出句柄的位置。
- `trait_seeds.py`：派生 trait 派发的种子。
- `g1_bodies.sh`：列出 G1 各方法体里的守卫、汇点或转发调用与行范围（(viii)-1）。

本文件由 `python3 -B $D/gen_population.py $D > docs/write-surface-closure/population.md` 生成。
- `calibration.py` 存放校准行的归类与依据。
- `classified.py` 存放按组推进各步（M-02 第 2 步起）的归类与依据，按编号匹配；生成时断言每行存在、符号相符、原为「未归类」。
- `population-head.tmpl`、`population-tail.tmpl` 存放说明文字。
- `row-ids.tsv` 固定各行的编号：按符号与位置查找，取 M-02 第 1 步提交 `29e27d9` 上的编号。新增的行接在该节已有的最大编号之后。

**无归类视图**（契约 1 C 类，复评 c6）：`python3 -B $D/gen_population.py $D --view > <输出文件>`。
- 输出第 3 节的全部行，编号、来源、符号、位置、「到达的汇点 / 交出的句柄」与本文件相同；
- 不含「归类」「依据」两栏，也不含第 5、6 节的已归类行清单。
- 验收者先在这份视图上写下自己的裁定，再读本文件的两栏。

## 0. 口径

- **写汇点**（契约 1）：
  - S1：`ERStorage` 的写方法，名单见 (vi)；
  - S2：`src/runtime/row_insert.mbt` 的五个助手；
  - S3：`driver` 与 `storage` 两个包之外的 `.execute(`；
  - S4：同样范围内发出 DML 的 `.query(`。
  - storage 包内另按 D-03 派生写方法名单：汇点是该包内的 DML `execute` 与 DML `query`。
- **S1、S2 的调用点由编译器按类型解析**，不按方法名检索。`.create(`、`.update(` 这类名字会命中别的类型。
- **S3、S4 是 trait 对象上的调用，按文本检索。** 每一条原始输出都登记在附录 A，并逐条写判定：
  - S4 的判定读该处实际拼出的 SQL；
  - 转发调用方 SQL 的包装（迁移包的故障注入 driver）按汇点计。
- **「追到能从包外到达它的全部公开符号」取字面。** 从每个汇点调用点的所在声明向上求引用闭包：
  - 闭包穿过私有声明，也穿过公开声明，跨包继续；
  - 每个遇到的公开函数与 `pub impl` 的方法都是一行。
  - 引用包括调用与把函数当值传递，编译器都报告。
- **trait 派发的边由编译器看不出，单独补。** 做法：
  - 先检索调用点：被追到的 impl 方法所属 trait 的方法，在非测试代码中的全部调用点，见 (i)-6；
  - 再把这些调用点的所在声明作为种子并入闭包。
- **根门面的 `pub using` 重导出不另成行**，标在原符号的行上。
- **storage 包内只到达 DDL 或会话设置的 `execute` 不作为 (vi) 的种子。**
  - D-03 写明 `setup` 不加闸；
  - 这类公开方法单列在 3.7，作为待归类的行。
  - PostgreSQL 序列的 `nextval` / `setval` 是 `SELECT`，不是 DML，在附录 A.2 标为序列。它们的所在函数都只被建行路径与 `setup` 调用。
- **(ii) 的「句柄类型」与「交出」：**
  - 基础句柄类型（12 个）：
    - `ERStorage`；
    - `TransactionConn`；
    - driver：`DatabaseDriver` 及其公开实现 `SqliteDriver`、`PostgresDriver`、`FaultInjectingDriver`；
    - 可写上下文：`ComputationContext`、`ActionWriteContext`、`BusinessTransactionScope`、`StorageTransactionScope`、`TransactionalAuditContext`，以及 `PostCommitContext`。`PostCommitContext` 的 `dispatch`、`dispatch_event_source`、`erase_subject` 到达汇点，见 3.1。
  - 句柄类型集是基础类型对公开包装类型的闭合（设计契约 1「人口的权威来源」，第 6 圈卡片 1）：
    - 公开类型（九份 `.mbti` 中的 `pub` 或 `pub(all)` 的 struct 与 enum）有可读成员持有集合内的类型，就并入集合。可读成员指没有标 `priv` 的字段，或枚举变体的载荷。
    - 「持有」指在值的位置，即任何函数类型之外；`Option`、`Array`、`Map`、元组与引用都穿透看。只在回调参数里出现的不算，那由下面「回调参数交出」一条处理。
    - 迭代到不动点。
    - 排除 `Controller`（设计 D-05）：它的公开方法在 3.1 逐个成行，`Controller.storage` 单独成行。所以 `ManagedRuntime`、`MigrationHandlerContext` 不经它并入。
    - 派生命令与结果见 (ii)-1。
  - 「交出」指以下任一：
    - 返回值含句柄；
    - 公开字段的类型含句柄；
    - 回调参数或回调类型别名的参数含句柄；
    - `pub(open)` trait 的方法参数含句柄。
  - 只把句柄当入参接收的符号不算交出。它们若写库，已经在汇点追踪里成行。
  - 另加 P-4 (d) 点名的两个 `Controller` 公开字段。`Controller` 本身不当作句柄：按 D-05，它的每个到达汇点的公开方法都在 3.1 各成一行。
- **汇点集与句柄基础集按派生定义（M-02 第 4 步；设计契约 1「汇点集与句柄基础集按派生定义」）。** 上面手列的 S1–S4 与 12 个基础类型保持原样，仍是 (i)(ii) 的输入；下面按派生定义补齐，派生命令与结果在 (ix)、(x)，新增的行是 3.2 的 HX-087 起。
  - **写能力 trait 表。** `grep -HnE '^pub(\(open\))? trait ' src/pkg.generated.mbti src/*/pkg.generated.mbti` → **12** 个，全部是 `pub(open)`，都在 `driver`、`storage`、`runtime` 三份。判定口径按设计契约 1「写能力的判定口径」（复评 c10 续答）：trait 的方法经实现方自身持有的状态（`Self`），或经参数里句柄基础集的类型，能改动持久化的基础事实数据，即为「能」。两种「能」分开处理：经 `Self` 能写的，改动方法的调用点进入汇点集；只经参数能写的，只进入句柄基础集，不给汇点集增加调用点。

    | trait | 位置 | 能否改动持久化的基础事实数据 | 依据 |
    |---|---|---|---|
    | `DatabaseDriver` | `src/driver/pkg.generated.mbti:142` | 能 | `execute` 与 DML 的 `query`。调用点即 S3、S4 与 storage 包内的 (vi)；driver 包内另有 2 处，见 (ix)-4 |
    | `TransactionConn` | `src/driver/pkg.generated.mbti:154` | 能 | 同上 |
    | `ExternalBlobStore` | `src/storage/pkg.generated.mbti:882` | 能 | `put`、`delete` 改动大对象存储里的载荷。基础事实列在 `ExternalBlobRef` 存储形态下只存描述符，载荷只在大对象存储里（设计契约 1；设计 D-16 定载荷是基础事实值）。`get` 是读。调用点成为汇点 S5，见 (ix) |
    | `AdvisoryLockHandle` | `src/driver/pkg.generated.mbti:136` | 否 | `lock_key`、`is_held` 是读；`release` 释放会话级咨询锁：PostgreSQL 实现发 `SELECT pg_advisory_unlock`（`src/driver/pg_native.mbt:858`、`src/driver/pg_js.mbt:1001`），SQLite 实现只改进程内的表（`src/driver/sqlite_native.mbt:462`、`src/driver/sqlite_js.mbt:558`）；都不改表数据 |
    | `Clock` | `src/runtime/pkg.generated.mbti:868` | 否 | 只有 `now_ms`，读时间 |
    | `RecordReader` | `src/runtime/pkg.generated.mbti:893` | 否 | 8 个方法都是读（`find_*`、`count`、`aggregate`、`get_global_value`、`now_ms`） |
    | `TelemetrySink` | `src/runtime/pkg.generated.mbti:920` | 否 | 只有 `emit`；库内唯一实现 `InMemoryTelemetrySink` 推入进程内数组（`src/runtime/telemetry.mbt:51`） |
    | `AsyncTaskLifecycleHook` | `src/runtime/pkg.generated.mbti:860` | 能（经参数） | 方法只经参数 `ERStorage`、`&DatabaseDriver`、`&TransactionConn` 写 |
    | `ComputationHandle` | `src/runtime/pkg.generated.mbti:872` | 能（经参数） | 方法只经参数 `ComputationContext` 写 |
    | `PiiErasureHook` | `src/runtime/pkg.generated.mbti:888` | 能（经参数） | 方法只经参数 `&TransactionConn` 写；`PiiErasureHookContext` 的字段只有标识、快照与描述符（`src/runtime/protocol.mbt:1593`–`:1599`），不持有存储 |
    | `RuntimeHook` | `src/runtime/pkg.generated.mbti:904` | 能（经参数） | 方法只经参数 `ERStorage`、`&DatabaseDriver`、`&TransactionConn`、`ComputationContext` 写 |
    | `SetupAcceptanceHook` | `src/runtime/pkg.generated.mbti:915` | 能（经参数） | 方法只经参数 `ERStorage`、`&DatabaseDriver` 写 |

    - 后五个是扩展点，判为「能（经参数）」：它们的写落在参数类型自己的汇点上，已由 S1–S5 追踪；内核调用它们的方法的位置已是 (i)-6 的 trait 派发种子；内核把句柄交给实现方的位置是开放 trait 方法参数的交出行（(ii)）。M-02 第 4 步初交时这 5 个判为「否（接口本身）」，复评 c10 续答改判（第 1 节 (x)-5）。
  - **汇点集。** S1–S4 不变，加上 S5：`ExternalBlobStore` 的 `put`、`delete` 的非测试调用点。`DatabaseDriver`、`TransactionConn` 的改动方法的调用点就是 S3、S4 与 (vi)。S5 按文本检索，同 S3、S4：编译器对 trait 方法加 `#deprecated` 只报告 impl 的定义处，不报告 trait 对象上的调用点。
  - **句柄基础集**（`python3 -B $D/handle_types.py --derived --trace`）由两部分组成：
    - (a) 上表中「能」与「能（经参数）」的 8 个 trait 及其公开实现 28 个：前 3 个 trait 的 4 个（`PostgresDriver`、`SqliteDriver`、`FaultInjectingDriver`、`InMemoryBlobStore`），5 个扩展点 trait 的 24 个（`--trace` 中标为 `base impl` 的其余各行）；
    - (b) 3.1 各行与 S5 闭包各节点的接收者类型，即有方法到达汇点的类型，34 个，其中 22 个已在 (a)，另加 12 个（计数命令：`` python3 -B -c "import sys; sys.path.insert(0, '$D'); import handle_types as h; r = set(h.sink_receivers()) - {'Controller'}; a = set(t for _, t, _ in h.trait_impls()); print(len(r), len(r & a), len(r - a))" `` → `34 22 12`；取 `$D/all-edges2.tsv`、`$D/sink-encl.tsv`、`$D/storage-edges.tsv`、`$D/s5-edges.tsv` 与三份种子里公开声明或 impl 方法的 `类型::方法` 前缀）。
  - **改绑**（设计契约 1「改绑」一条，复评 c10 续答）：非测试代码中对字段的赋值，字段的声明类型含句柄基础集的类型，且公开调用方能借它换掉已经绑定的句柄，即为改绑点；改绑点的所在声明沿引用闭包到的公开符号各成一行，已在人口里的标在原行。派生命令与结果见 (xii)。
  - **排除。** 只有 `Controller`，按设计 D-05 与契约 1 的排除一条。其余类型都不排除，所以不需要另写与 D-05 同形的理由。
  - **处置提取。** `` grep -E '^\| [A-Z]{2}-[0-9]+ ' docs/write-surface-closure/population.md | awk -F'|' '$7 ~ /本项关闭/ {print $2 "\t" $7}' | sed -E 's/^ *([A-Z]{2}-[0-9]+) *\t.*处置：(删除|改为私有|加闸|保留)[；）].*$/\2\t\1/' | sort `` 按处置列出全部「本项关闭」行；接 `` | cut -f1 | uniq -c `` 得各处置的行数。没有写处置的行原样输出整栏，会排在最后。

## 1. 派生命令与原始条数

### (vi) 存储写方法（先派生，(i) 的 S1 用它）

1. `git grep -n -E '\.execute\(|::execute\(' HEAD -- 'src/storage/*.mbt' ':!src/storage/*_test.mbt' ':!src/storage/*_wbtest.mbt' | wc -l` → **30**。其中 DDL 7 条、会话设置 2 条，其余 21 条是 DML。逐条判定见附录 A.2。
2. 同上，把 `execute` 换成 `query` → **53**。其中 DML（`UPDATE`/`INSERT`/`DELETE … RETURNING`）16 条，序列 4 条，其余是读。读包括转发闭包：转发闭包的调用方 SQL 已逐个核对为 `SELECT`。
3. 种子：上面 37 条 DML 调用点的所在声明，共 21 个（`$D/storage-seeds.tsv`）。复跑：`` grep -E '^\| `src/storage/' docs/write-surface-closure/population.md | awk -F'|' '$4 ~ /DML/ {gsub(/[` ]/,"",$2); print $2}' | python3 -B $D/wsc_pop.py enclose . | awk -F'\t' '{split($1,a,":"); print a[1]"\t"$5"\t"$2}' | sort -u ``。
4. `python3 -B $D/closure.py HEAD $D/storage-seeds.tsv all src/storage/ > $D/storage-edges.tsv`。在 storage 包内穿过全部声明求闭包；公开方法是种子或调用方中的 `pub`。
   - 结果：**44** 个 `ERStorage` 公开方法（3.6），全是 `ERStorage` 的方法。
   - 与立项按方法名初判的 43 个相比，多出 `ERStorage::lock_global_key_in_tx`：它先 `INSERT … ON CONFLICT DO NOTHING` 写占位行，再加锁读取（`src/storage/global_state.mbt:286`）。
   - 没有少的。
5. 只到达非 DML 调用点的公开方法：以 9 条非 DML `execute` 的所在声明为种子，共 5 个（`$D/storage-nondml-seeds.tsv`；复跑同第 3 条，把 `/DML/` 换成 `/DDL|会话/`）。`python3 -B $D/closure.py HEAD $D/storage-nondml-seeds.tsv all src/storage/ > $D/storage-nondml-edges.tsv`，取公开方法，再减去第 4 条的那些 → **7** 个（3.7）。

### (i) 汇点调用点与追到的公开符号

1. S3：`git grep -n -E '\.execute\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' ':!src/driver/*' ':!src/storage/*' | wc -l` → **113**。
2. S4：同上，把 `execute` 换成 `query` → **70**。逐条读 SQL：DML **8**，转发 **3**，读 **59**。
3. 三项检查，同样范围（`HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' ':!src/driver/*' ':!src/storage/*'`），每项 `| wc -l` 都是 0：
   - 限定名写法：`git grep -n -E '::(execute|query)\(' <同上范围>`；
   - 注释行：`git grep -n -E '^[[:space:]]*//.*\.(execute|query)\(' <同上范围>`。第 6 圈写的是 `\s`，本机 `git grep -E` 把它当作字面字符；改用 POSIX 字符类后仍是 0；
   - 一行两次调用：`git grep -n -E '\.(execute|query)\(.*\.(execute|query)\(' <同上范围>`。
4. S1、S2（编译器）：`bash $D/sinkprobe.sh HEAD $D/targets-s1s2.tsv | awk -F'\t' '$1=="native" && $3 !~ /_(wb)?test\.mbt|\.mbt\.md/ && $3 !~ /^src\/storage\//' | wc -l` → **102**。
   - `targets-s1s2.tsv` 是 (vi) 的 44 个方法加五个助手。
   - native 与 js 的引用集合逐条相同。
   - 储存的行见 `$D/sites-s12.tsv`。
5. 汇点调用点合计 102 + 113 + 70 条，全部登记在附录 A.1。
   - 其中非汇点（读）59 条，其余 226 条是汇点。
   - S3、S4 的原始输出连同逐条判定存为 `$D/sites-s3.tsv`、`$D/sites-s4.tsv`。前一栏与第 1、2 条的命令输出逐行相同；S4 的判定栏是逐条读 SQL 的结果。
   - 226 条的所在声明共 140 个（`$D/sink-encl.tsv`）。复跑：`cat $D/sites-s12.tsv $D/sites-s3.tsv $D/sites-s4.tsv | awk -F'\t' '$2!="S4:query-read"{print $1}' | python3 -B $D/wsc_pop.py enclose . | awk -F'\t' '{split($1,a,":"); print a[1]"\t"$5"\t"$2"\t"$3"\t"$4}' | sort -u | wc -l`。
6. trait 派发补边：`python3 -B $D/trait_seeds.py count` → **66** 行。脚本检索的方法名单与取舍规则写在脚本头部：
   - 调用点：非测试代码中对 15 个 trait 方法名的全部调用点。
   - 去掉 13 行：
     - 同名函数的定义行 3 行；
     - 所在声明本身是 impl 方法的 10 行，理由分两种：
       - 9 行在 `MinHandle`、`MaxHandle`、`LatestByHandle` 的 impl 方法里（`src/computations/extremum.mbt:2377`–`:2694`，即 TR-056–TR-064）。这些方法是闭包节点，行内调用的是私有的 `ExtremumCore` 方法，属静态调用，编译器已追踪。
       - 1 行在 trait 默认实现 `impl PiiErasureHook with fn on_erase_subject_with_context` 里（`src/runtime/protocol.mbt:1632`）。该实现不是闭包节点；但它自身的方法名在名单上，派发到它的调用点 `src/runtime/controller.mbt:1434` 留在种子里，所以不缺边。
   - 余 **53** 行，存为 `$D/trait-seeds-raw.tsv`（`python3 -B $D/trait_seeds.py raw`）。
   - 所在声明共 **28** 个，作为种子，存为 `$D/trait-seeds.tsv`（`python3 -B $D/trait_seeds.py seeds`）。
   - 名单的完备性核对：`python3 -B $D/trait_seeds.py check $D/all-edges2.tsv` 列出闭包里 impl 方法节点的方法名中、不在名单上的那些，结果为 `(none)`。
   - `execute` / `query` 不在名单上：它们的调用点就是 S3、S4 与 storage 包内的调用点，已是种子或属于 (vi)。
7. `python3 -B $D/closure.py HEAD $D/all-seeds.tsv all src/ > $D/all-edges2.tsv`。
   - 种子 153 个，即第 5、6 条所在声明的并集（`$D/all-seeds.tsv`）。
   - 结果：节点 327 个，其中公开声明或 impl 方法 168 个（不含 3 个根门面 `pub using`）。这 168 个是 3.1 的行。

### (ii) 签名交出句柄的公开符号

1. 句柄类型集：`python3 -B $D/handle_types.py` → 14 个类型，即 12 个基础类型加 `AsyncCleanupHookContext`、`AsyncReturnContext`。
   - `--trace` 列出每个类型因哪个成员并入、在第几轮并入，以及被排除的 `Controller.storage`（`src/runtime/pkg.generated.mbti:358`）。
   - 第 2 轮没有新类型，已到不动点。
   - 第 6 圈的名单只有 12 个基础类型，漏了这两个包装类型（第 6 圈卡片 1）。
2. `python3 -B $D/handout.py` → 九份 `.mbti` 中签名提及句柄类型的行共 380 行，其中交出句柄的 105 行。九份是根门面与八个包，没有 internal 包。
   - 与第 6 圈（376 / 101）相比，提及的行多 4 行，交出的行多 2 行：
     - 提及多出的 4 行：两个包装类型在根门面的重导出（`src/pkg.generated.mbti:283`、`:309`），以及 `AsyncComputationDef.async_return`（`:79`）、`AsyncComputationEngine::cleanup_async_tasks`（`:87`）。
     - 交出多出的 2 行是后两行。`AsyncComputationDef::new`（`:81`）原本就在交出行里，现在多记一个回调参数 `async_return~`。
   - 与第 9 圈（380 / 103）相比，提及的行不变，交出的行多 2 行（第 9 圈卡片 3）：
     - `handout.py` 现在先把方法签名里接收者之外的每个 `Self`（回调参数、回调返回值、返回值）换成接收者类型，再判断是否交出。
     - 多出的 2 行是 `src/runtime/pkg.generated.mbti:203` `BusinessTransactionScope::run_in_business_transaction` 与 `:206` `BusinessTransactionScope::with_savepoint`：回调参数写作 `async (Self)`，此前被当作该类型自身的方法，没有标为交出。它们成为 3.2 的 HX-085、HX-086。
     - `--all` 的输出只有这两行的标记从 `takes-or-receiver` 变为 `callback-param`，其余 378 行逐行相同。
   - 每份交出的行数 / 提及的行数：
   - `src/pkg.generated.mbti` 19 / 43
   - `src/async_computations` 8 / 26
   - `src/computations` 35 / 37
   - `src/core` 0 / 0
   - `src/driver` 8 / 17
   - `src/migration` 2 / 17
   - `src/runtime` 31 / 165
   - `src/storage` 2 / 75
   - `src/write_model_prototype`（原型包） 0 / 0
   - 存为 `$D/handout.tsv`；`--all` 列出全部 380 行。
   - 另 `grep -nE '^[[:space:]]+[[:alnum:]_]+ : @?(runtime\.)?Controller\??$' src/pkg.generated.mbti src/*/pkg.generated.mbti` → 2 行。这两行是 P-4 (d) 的 `Controller` 字段。第 6 圈写的是 `\s`、`\w`，本机 BSD `grep -E` 认这两个写法，条数不变。
   - 合计 **107** 行。
   - 另一路覆盖核对：句柄类型的方法签名里接收者之外出现 `Self` 的位置，每一处都对上人口的一行（按位置栏或「交出的句柄」栏里的 `文件:行` 匹配）。命令不经 `handout.py`，只用 `handle_types.py` 的类型集与 `grep`：
     `` T=$(python3 -B $D/handle_types.py | paste -sd'|' -); grep -nE "^pub (async )?fn(\[[^]]*\])? ($T)::[[:alnum:]_]+\(" src/pkg.generated.mbti src/*/pkg.generated.mbti | sed -E 's/::([[:alnum:]_]+)\(Self([,)])/::\1(<receiver>\2/' | grep -E '(^|[^[:alnum:]_])Self([^[:alnum:]_]|$)' | cut -d: -f1,2 | while read l; do r=$(grep -E '^\| [A-Z]{2}-[0-9]+ ' docs/write-surface-closure/population.md | awk -F'|' '{print $2"|"$5"|"$6}' | grep -E "\`$l\`|（$l）" | cut -d' ' -f2 | paste -sd, -); echo "$l ${r:-MISSING}"; done `` → **9** 处，`MISSING` 0 处：7 个返回 `Self` 的构造函数（HX-044、HX-045、HX-046、HX-051、HX-052、HX-080、HX-081）与上面两条回调参数（HX-085、HX-086）。在第 9 圈的 `population.md` 上同一命令报出 `:203`、`:206` 两处 `MISSING`。
     - trait 一侧：句柄类型实现的 trait 只有 `DatabaseDriver` 与 `RecordReader`（`` grep -hoE "^pub impl(\[[^]]*\])? @?[[:alnum:]_.]+ for ($T)\$" src/pkg.generated.mbti src/*/pkg.generated.mbti | awk '{print $3}' | sed 's/.*\.//' | sort -u ``），两个 trait 的 17 个方法里接收者之外出现 `Self` 的为 0（`` for t in DatabaseDriver RecordReader; do awk -v t="$t" '$0 ~ ("^pub(\\([a-z]+\\))? trait " t " ") {f=1; next} f && /^}/ {f=0} f' src/pkg.generated.mbti src/*/pkg.generated.mbti; done | sed -E 's/\(Self([,)])/(<receiver>\1/' | grep -cE '(^|[^[:alnum:]_])Self([^[:alnum:]_]|$)' `` → 0）。`pub(open)` trait 方法里的 `Self` 指实现方，不是句柄类型，不替换。
     - 句柄类型的另一种拼法：`` grep -nE '^pub type [[:alnum:]_]+ = ' src/pkg.generated.mbti src/*/pkg.generated.mbti | grep -E "($T)" | grep -v -- '->' `` → 0 行，没有在值的位置给句柄类型起别名的 `pub type`。
3. 其中 19 行是根门面对他包同名符号的重导出（类型别名、`with_transaction`、`with_isolated_pg_db`），并入原行。其余 88 行进入两路对照（第 2 节）。

### (iii) 调度器 handle 来源、`Cap::mint()` 调用点、定属主位置

1. 调度器构造点：`git grep -n -E 'Scheduler::(new|build|from)[a-z_]*\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'` → **3** 行（2 行是声明，1 行是调用）。
   - 调用点的 handle 列表来自 `ComputationRegistry::resolve_schema_handles`。
   - 该函数在本提交上只有两处 `push`（`src/runtime/protocol.mbt:1337`、`:1352`）。
   - 立项草稿树上的第三个来源（按声明注册）不存在，见第 4 节。
2. 直接注册入口的非测试调用点：`git grep -n -E '\.register_computation\(|\.register_handle\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'` → **2** 行。
3. `Cap::mint()` 的非测试调用点：`git grep -n -E 'Cap::mint\(\)' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'` → **0**。`src/internal/kernel` 尚未落地，见第 4 节。
4. 定属主位置：`` git grep -n -E 'active_owner[[:space:]]*=|active_owner~|with_owner_scope\(|active_owner[[:space:]]*:|^[[:space:]]*active_owner,' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' | grep -v -E '^HEAD:[^:]+:[0-9]+:[[:space:]]*//' | wc -l `` → **14** 行（去掉 `grep -v` 时 23 行，多出的 9 行都是 `///` 文档注释）。
   - 第 6 圈写的是 `\s`，本机 `git grep -E` 把它当作字面字符，得 12 行。改用 POSIX 字符类后多出 2 行代码行：
     - `src/runtime/protocol.mbt:131`：私有字段 `active_owner` 的声明，只声明，不赋值；
     - `src/runtime/protocol.mbt:152`：`ComputationContext::new` 体内的 `active_owner,`，该函数已是 SC-010。
   - 这两行都不另成行，标在 SC-010 上（`src/runtime/protocol.mbt:131`→SC-010, `src/runtime/protocol.mbt:152`→SC-010）。原有 12 行的行与编号不变。
5. 签名含 `&ComputationHandle`：`grep -nE '&(@runtime\.)?ComputationHandle' src/pkg.generated.mbti src/*/pkg.generated.mbti` → **27** 行。根门面重导出的同名行并入原行。
6. `Scheduler` 的公开方法：`grep -HnE '^pub (async )?fn Scheduler::' src/runtime/pkg.generated.mbti` → **8** 行。
7. 以上各行已在 3.1 或 3.2 的，标在那一行上，共 4 处；其余成为 3.3 的行。

### (iv) 输出变体

`` for e in ComputationOutput AsyncComputeOutcome AsyncReturnApplyResult; do awk -v e="$e" '$0 ~ ("^pub\\(all\\) enum " e " \\{") {f=1; next} f && /^}/ {f=0} f {print FILENAME":"FNR": "$0}' src/*/pkg.generated.mbti; done | wc -l `` → **18** 个变体（`ComputationOutput` 6、`AsyncComputeOutcome` 7、`AsyncReturnApplyResult` 5），各一行（3.4）。

### (v) 异步引擎点名函数与异步定义的 id、任务表名使用点

1. `complete_task_as_worker`、`cleanup_async_tasks`、`invalidate_unapplied_tasks` 都已由汇点追踪到达，是 3.1 的行。
2. `git grep -n -E 'def\.id([^a-z_]|$)|resolve_task_table_name\(|\.require_entry\(' HEAD -- 'src/async_computations/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'` → **29** 行，按所在声明分成 17 组。
   - 任务表名不由定义自带，而是在 `register` 里由 `resolve_task_table_name(def.target, def.config)` 从目标与异步配置导出（`src/async_computations/engine.mbt:45`）。
   - 所在声明已是 3.1 行的组，标在那一行上，共 6 组；其余成为 3.5 的行。

### (viii) 按组归类的共用条件（M-02 第 2 步起）

每组的共用条件由下列命令给出，组内每一行都满足；各组的行、判断数与组外反例在第 6 节，各行的归类与依据仍各自写在第 3 节。

**(viii)-1 G1 组。**
1. (a) 方法签名：`grep -nE '^pub async fn [[:alnum:]_]+::(create_fact|create_facts_batch|update_fact|delete_fact|create_relation|update_relation|delete_relation)\(Self, String' src/pkg.generated.mbti src/*/pkg.generated.mbti` → **27** 行：`Controller`、`BusinessTransactionScope`、`ActionWriteContext` 各 7 行，`StorageTransactionScope`、`TransactionalAuditContext`、`ManagedRuntime` 各 2 行。第一个参数是调用方给的实体名或关系名。`ERStorage` 的同名写方法第一个参数是 driver，不在输出里（它们是 3.6 的行）。
2. (b) 接收者的取得途径：`grep -nE 'async \((ActionWriteContext|BusinessTransactionScope|StorageTransactionScope|TransactionalAuditContext|Self)[,)]|-> (@runtime\.)?(ActionWriteContext|BusinessTransactionScope|StorageTransactionScope|TransactionalAuditContext|ManagedRuntime)([ ?]|$)|^pub fn Controller::new\(' src/pkg.generated.mbti src/*/pkg.generated.mbti` → **9** 行。
   - 命令覆盖九份 `.mbti`，看回调参数位置与返回值位置两处。另一路对照：`` python3 -B $D/handout.py --all | awk -F'\t' 'NF==3 && $3!="takes-or-receiver" && $3!="impl" && $3!="re-export" {split($1,a,":"); print a[1], a[2], $3}' | while read f n k; do if sed -n "${n}p" "$f" | grep -qE 'ActionWriteContext|BusinessTransactionScope|StorageTransactionScope|TransactionalAuditContext'; then echo "$f:$n $k"; fi; done | sort `` → 7 行，`:203`、`:206`、`:410`、`:426`、`:431`、`:433`、`:771`，都标为 `callback-param`，都在上面的 9 行里。第 9 圈时这条命令只输出 5 行：`handout.py` 把 `:203`、`:206`（回调参数写作 `async (Self)`）记作 `BusinessTransactionScope` 自身的方法，不标为交出；第 9 圈卡片 3 修正之后两行都在（见 (ii)-2）。
   - 四个作用域与上下文类型是 `pub struct`（不是 `pub(all) struct`）且含私有字段（`src/runtime/pkg.generated.mbti:71`、`:174`、`:757`、`:826`），包之外不能构造，只能经这 9 行取得。
   - `ActionWriteContext` 只有 `Controller::register_action`（`:410`）一条途径，它的 `String` 参数是交互名。处理器按交互名取出并调用的位置：`` git grep -n -E 'action_handlers\.get\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' `` → 1 行，`src/runtime/controller.mbt:3381`，在派发尝试 `Controller::execute_dispatch_attempt_in_tx_inner`（`:3171` 起）里按 `interaction_name` 取，`:3383` 构造上下文（已锁定的 TR-115 同此）。
   - 其余五个类型的途径都不带交互名：`Controller::new`（`:398`）、根门面 `new_managed_controller`（`src/pkg.generated.mbti:148`）、三处 `run_in_business_transaction` 与 `with_savepoint`（`:431`、`:771`、`:203`、`:206`）、`run_in_storage_transaction`（`:433`）、`register_transactional_audit_callback`（`:426`）。`register_transactional_audit_callback` 也有一个 `name? : String`，它是回调自己的名字，不用来筛选交互：注册时存入（`src/runtime/audit.mbt:343`），运行时只有 `let _ = entry.name`（`:656`），列表里的回调逐个运行，不按名字挑选。
3. (c) 方法体：`bash $D/g1_bodies.sh` → **20** 个定义（`END` 行给出行范围），列出每个方法体里的派生字段守卫调用、作用域可用性检查（`assert_usable`、`assert_active`）、汇点或转发调用与自开的事务。守卫 `DerivedFieldGuard::check_write`、`check_delete`、`check_relation_write`、`check_relation_delete`（`src/runtime/protocol.mbt:1970`–`:2054`）只拒绝派生实体、派生关系与派生列。
4. 共用条件：在 (a) 的输出里，且接收者在 (b) 里有一条不带交互名的取得途径。满足的恰是 (a) 中除 `ActionWriteContext` 外的 20 行，即 3.1 的 TR-002、TR-003、TR-098、TR-099、TR-102–TR-110、TR-133–TR-139（含已锁定的 TR-135）；它们的方法体就是 (c) 列出的 20 个。

**(viii)-2 driver 组。**
1. (a) 成员：`awk -F'\t' '$1 ~ /^src\/driver\//' $D/handout.tsv` → **8** 行，即 3.2 的 HX-042–HX-049（根门面对 `with_isolated_pg_db`、`with_transaction` 的重导出已并入原行）。
2. (b) 依赖：`sed -n '/^import {/,/^}/p' src/driver/pkg.generated.mbti` → 只导入 `fluxionlab/axiom/core` 与 `moonbitlang/core/debug`（`src/driver/moon.pkg` 另外只导入 `moonbitlang/core/async` 及其子包与 `moonbitlang/core/encoding/utf8`）。driver 包看不到 `storage`、`runtime` 的任何值，它交出的句柄只能是：按调用方给的位置（URL、路径、内存库、环境里的测试库基址）新开的 driver，在调用方给的 driver 上开的事务，或 trait 实现方自己的事务。
3. 共用条件：句柄由 `src/driver/pkg.generated.mbti` 中的符号交出，即 (a) 的行；(b) 说明这些句柄都不来自内核持有的对象。

**两组共用的归类口径。** 以设计契约 1 C 类「只交出句柄、自身不到达写汇点的行」一条为准（复评 c10 采纳为契约文字；M-02 第 4 步起本文件不再自行陈述）。

**(viii)-3 G1 接收者的交出途径组。**
1. (a) 成员：在 (viii)-1 (b) 的另一路对照命令上加编号查找：`` python3 -B $D/handout.py --all | awk -F'\t' 'NF==3 && $3!="takes-or-receiver" && $3!="impl" && $3!="re-export" {split($1,a,":"); print a[1], a[2], $3}' | while read f n k; do if sed -n "${n}p" "$f" | grep -qE 'ActionWriteContext|BusinessTransactionScope|StorageTransactionScope|TransactionalAuditContext'; then r=$(grep -E '^\| [A-Z]{2}-[0-9]+ ' docs/write-surface-closure/population.md | awk -F'|' '{print $2"|"$5"|"$6}' | grep -E "\`$f:$n\`|（$f:$n）" | cut -d' ' -f2 | paste -sd, -); echo "$f:$n $k ${r:-MISSING}"; fi; done | sort `` → **7** 行：`:203` HX-085、`:206` HX-086、`:410` HX-056、`:426` HX-058、`:431` TR-111、`:433` HX-060、`:771` HX-061，都是 `callback-param`。
2. (b) 被交出的四个类型在人口里的行：`` grep -E '^\| [A-Z]{2}-[0-9]+ ' docs/write-surface-closure/population.md | awk -F'|' '$4 ~ /`(ActionWriteContext|BusinessTransactionScope|StorageTransactionScope|TransactionalAuditContext)::/ {print $2"|"$4"|"$5"|"$7}' `` → **25** 行：`TransactionalAuditContext` TR-098、TR-099；`BusinessTransactionScope` TR-100–TR-108 与 HX-085、HX-086；`StorageTransactionScope` TR-109、TR-110 与 HX-061；`ActionWriteContext` TR-113–TR-121。这四个类型的其余公开方法不在人口里：汇点追踪没有从写汇点追到它们，签名也不交出句柄。
3. 共用条件：在 (a) 的输出里，且是 3.2 的行（签名交出四个 G1 接收者类型之一、自身不经汇点追踪到达写汇点）。满足的恰是 (a) 中除 TR-111 外的 6 行。被交出的句柄还剩什么写，由 (b) 列出的该类型的行减去其中归本项关闭的行给出。

**(viii)-4 存储与 driver 句柄的直接交出组。**
1. (a) 成员：`` awk -F'\t' '$3 ~ /^(returns|public-field)$/ && $1 !~ /^src\/driver\//{print $1}' $D/handout.tsv | while IFS=: read f n; do t=$(sed -n "${n}p" "$f" | sed -E 's/^pub (async )?fn(\[[^]]*\])? ([[:alnum:]_]+)(::.*-> )Self/pub fn \3\4\3/; s/ raise .*$//; s/^.*(-> |: )//'); r=$(grep -E '^\| [A-Z]{2}-[0-9]+ ' docs/write-surface-closure/population.md | awk -F'|' '{print $2"|"$5"|"$6}' | grep -E "\`$f:$n\`|（$f:$n）" | cut -d' ' -f2 | paste -sd, -); echo "$f:$n ${r:-MISSING} hands-out: $t"; done `` → **11** 行，列出 `src/driver` 之外以返回值或公开字段（不经回调）交出句柄的行及交出的类型（返回 `Self` 的换成接收者类型）。
2. (b) `ERStorage` 不持有 driver：`src/storage/er_storage.mbt:7`–`:17` 的字段是 `schema`、`table_map`、`dialect`、`schema_dialect`、`property_types`、`ignore_unsupported_index_methods` 与私有的 `blob_store`、`next_id`、`id_synced`；它的写方法都要调用方传入 driver 或事务，名单是 3.6 的 SW-001–SW-044（(vi)-4），3.7 的 SN-001–SN-007 只到达 DDL 或会话设置（(vi)-5）。
3. 共用条件：在 (a) 的输出里，且交出的类型是 `ERStorage`、`TransactionConn` 或 driver 类型（`DatabaseDriver` 及其实现）。满足的是 9 行：HX-001、HX-002、HX-050、HX-051、HX-053、HX-054、HX-055、HX-080、HX-081。

**(viii)-5 大对象存储访问器组（M-02 第 5 步）。**
1. (a) 成员：`` grep -nE '^pub (async )?fn [[:alnum:]_]+::[[:alnum:]_]+\(Self[,)].*-> &(@storage\.)?ExternalBlobStore' src/pkg.generated.mbti src/*/pkg.generated.mbti | cut -d: -f1,2 | while read l; do r=$(grep -E '^\| [A-Z]{2}-[0-9]+ ' docs/write-surface-closure/population.md | awk -F'|' '{print $2"|"$5"|"$6}' | grep -E "\`$l\`|（$l）" | cut -d' ' -f2 | paste -sd, -); echo "$l ${r:-MISSING}"; done `` → **3** 行：`src/storage/pkg.generated.mbti:245` HX-118、`:268` HX-119、`src/runtime/pkg.generated.mbti:364` HX-116。即九份 `.mbti` 中以接收者调用、返回 `&ExternalBlobStore` 的方法。
2. (b) 交出的对象：三个方法体都返回接收者自己绑定的存储。`ERStorage::blob_store`（`src/storage/er_storage.mbt:94`–`:96`）返回私有字段 `blob_store`（`:14`）；`ERStorage::ensure_blob_store`（`src/storage/blob_store.mbt:474`–`:484`）返回同一字段，未绑定时先补建一个 `InMemoryBlobStore` 并绑定（`:479`，附录 E 判为不是改绑点）；`Controller::blob_store`（`src/runtime/controller.mbt:1171`–`:1175`）只有一句 `self.storage.blob_store()`（`:1174`），即控制器自己的 `ERStorage`（`:1099` 构造）上的前者。该字段的取值来源：构造时调用方给的存储，或 schema 声明了 `ExternalBlobRef` 而调用方没给时内核新建的 `InMemoryBlobStore`（`src/storage/er_storage.mbt:35`–`:43`），或补建的那一个。
3. 共用条件：在 (a) 的输出里，即经一个已有的内核对象（`ERStorage` 或 `Controller`）取得它持有的大对象存储。满足的是 3 行：HX-116、HX-118、HX-119。

**(viii)-6 改绑组（M-02 第 5 步）。**
1. (a) 成员：`` grep -E '^\| [A-Z]{2}-[0-9]+ \| \(xii\) ' docs/write-surface-closure/population.md | cut -d'|' -f2,4,5 `` → **3** 行：HX-124、HX-125、HX-126，即第 1 节 (xii)-4 在改绑点闭包里新增的行。
2. (b) 改绑点与闭包：`` awk -F'\t' '$2 ~ /^REBIND:/ {print $1"\t"$2}' $D/rebind-sites.tsv `` → 4 处（附录 E）；`` cat $D/rebind-edges.tsv `` → 1 条边，`ERStorage::set_blob_store` 被 `Controller::set_blob_store` 调用（`src/runtime/controller.mbt:1166`）。HX-124 的所在声明就是改绑点 `src/runtime/controller.mbt:1140` 的所在声明；HX-126 是 `src/storage/er_storage.mbt:81` 的所在声明；HX-125 是 HX-126 的唯一非测试调用方（`` git grep -n -E 'set_blob_store\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' `` → 3 行：两个定义行与 `:1166`）。
3. 共用条件：本行由 (xii) 成行，即它自己的声明是改绑点的所在声明或其闭包里的公开声明，而且不是 3.1 的行（自身不经汇点追踪到达写汇点）。满足的是 (a) 的 3 行。归类按契约 1「改绑」一条：看被换掉的句柄内核此后用来做什么。

**(viii)-7 存储写方法组（M-02 第 6 步；3.6 整组按设计 D-03 机械登记）。**
1. (a) 成员：`` { awk -F'\t' '$5=="pub"{print $4}' $D/storage-edges.tsv; cut -f3 $D/storage-seeds.tsv; } | sort -u | while read n; do l=$(grep -nE "^pub (async )?fn ${n}\(" src/storage/pkg.generated.mbti | cut -d: -f1); [ -n "$l" ] || continue; r=$(grep -E '^\| [A-Z]{2}-[0-9]+ ' docs/write-surface-closure/population.md | awk -F'|' '{print $2"|"$4}' | grep -F "\`$n\`" | cut -d' ' -f2 | paste -sd, -); echo "src/storage/pkg.generated.mbti:$l $n ${r:-MISSING}"; done `` → **44** 行，`MISSING` 0，编号恰是 SW-001–SW-044 各一次。即 (vi)-4 的闭包（种子与调用方）里在 `src/storage/pkg.generated.mbti` 有公开签名的全部方法。
2. (b) 守卫与声明：`` git grep -n -E 'DerivedFieldGuard|derived_guard' HEAD -- 'src/storage/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' | wc -l `` → 0；`` sed -n '/^import {/,/^}/p' src/storage/pkg.generated.mbti `` → 只导入 `core`、`driver` 与两个标准库包，storage 包看不到 `runtime` 的派生字段守卫、交互、事件源与计算绑定。
3. (c) 写入对象由调用方给出：`` { awk -F'\t' '$5=="pub"{print $4}' $D/storage-edges.tsv; cut -f3 $D/storage-seeds.tsv; } | sort -u | while read n; do grep -nE "^pub (async )?fn ${n}\(" src/storage/pkg.generated.mbti | cut -d: -f1 || true; done | while read l; do sed -n "${l}p" src/storage/pkg.generated.mbti | grep -oE '\(Self, &@driver\.(DatabaseDriver|TransactionConn), (String|AtomicTarget|Array\[\(String, String\)\])' || echo "NO-MATCH line $l"; done | sed -E 's/^\(Self, //' | sort | uniq -c `` → 5 种，合计 44，没有 `NO-MATCH`：driver 在前的 19 行、事务在前的 25 行；紧跟其后的参数是 `String`（39 行：实体名、关系名或全局键，其中 SW-011、SW-031 两行是派发幂等表的作用域命名空间，`src/storage/pkg.generated.mbti:246`、`:285`）、原子目标 `AtomicTarget`（4 行）或幂等条目 `Array[(String, String)]`（1 行，SW-026）。
4. 共用条件：在 (a) 的输出里。满足的恰是 SW-001–SW-044，即设计 D-03 所说「由 M-02 第 1 步机械派生」的写方法名单。各行依据写本方法到达的种子与 DML 调用点（取自 `$D/storage-edges.tsv` 与附录 A.2）与它的写入对象参数。

**(viii)-8 storage 非 DML 组（M-02 第 6 步）。**
1. (a) 成员：`` D=docs/write-surface-closure/evidence/cycle-6/derive; pubm() { while read n; do grep -qE "^pub (async )?fn ${n}\(" src/storage/pkg.generated.mbti && echo "$n"; done | sort -u; }; comm -23 <({ awk -F'\t' '$5=="pub"{print $4}' $D/storage-nondml-edges.tsv; cut -f3 $D/storage-nondml-seeds.tsv; } | sort -u | pubm) <({ awk -F'\t' '$5=="pub"{print $4}' $D/storage-edges.tsv; cut -f3 $D/storage-seeds.tsv; } | sort -u | pubm) | while read n; do r=$(grep -E '^\| [A-Z]{2}-[0-9]+ ' docs/write-surface-closure/population.md | awk -F'|' '{print $2"|"$4}' | grep -F "\`$n\`" | cut -d' ' -f2 | paste -sd, -); echo "$n ${r:-MISSING}"; done `` → **7** 行：SN-001–SN-007，`MISSING` 0。即在 (vi)-5 的闭包里、不在 (vi)-4 的闭包里的公开 `ERStorage` 方法。
2. (b) 它们到达的非读语句：`` grep -E '^\| `src/storage/' docs/write-surface-closure/population.md | awk -F'|' '$4 ~ /DDL|会话|序列/ {print $2"|"$3"|"$4"|"$5}' `` → 13 行：DDL 7 行与序列 setval 1 行在 `ERStorage::setup` 及它调用的两个建框架表函数里，会话设置 2 行在 `find_in_tx`、`find_page_in_tx` 里，序列 nextval 2 行与另一行 setval 在建行路径的私有函数里，这三个函数的调用方都是 (vi)-3 的种子，不在本组（`` git grep -n -E 'allocate_id_in_tx\(|allocate_ids_batch_in_tx\(|observe_explicit_id_in_tx\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' | cut -d: -f2,3 | python3 -B $D/wsc_pop.py enclose . | cut -f2 | sort -u `` → 三个函数自身的定义与 `ERStorage::create_in_tx_with_ledger`、`create_batch_in_tx_with_ledger`、`create_relation_in_tx_with_ledger`、`upsert_by_key_in_tx_inner`、`ensure_record_by_key_in_tx_inner`）。会话设置语句的文本：`` git grep -n 'hnsw_iterative_scan_sql' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' `` → 3 行，私有函数的定义（`src/storage/sql_compiler.mbt:3076`）与两处不带参数的调用。
3. 共用条件：在 (a) 的输出里，即不到达 storage 包内任何 DML 调用点。各行依据写本方法实际发出的非读语句。

**(viii)-9 ComputationContext 属主守卫写方法组（M-02 第 7 步）。**
1. (a) 成员与守卫：`` grep -E '^\| TR-[0-9]+ ' docs/write-surface-closure/population.md | awk -F'|' '$4 ~ /`ComputationContext::/ {gsub(/[ `]/,"",$2); gsub(/[ `]/,"",$5); print $2, $5}' | while read id loc; do f=${loc%:*}; n=${loc#*:}; awk -v s=$n -v id=$id -v f=$f 'NR>=s { if (NR>s && /^\/\/\/\|/) {exit} if (!g && match($0, /require_(entity|relation|global|property)_owner|require_patch_properties_owned|self\.active_owner|require_internal_state_key|allow_external_process_fence/)) {g=substr($0,RSTART,RLENGTH)" @"NR} if (!k && match($0, /(self\.storage\.[a-z_]+_in_tx|[a-z_]+_row(s)?(_by_key)?_in_tx|insert_relation_link_in_tx|hook\.on_schedule_timer)\(/)) {k=substr($0,RSTART,RLENGTH-1)" @"NR} e=NR } END {printf "%s %s:%d-%d guard=%s first-write=%s\n", id, f, s, e, (g?g:"NONE"), (k?k:"NONE")}' "$f"; done `` → **19** 行，即 3.1 中接收者为 `ComputationContext` 的全部行（TR-145–TR-163），每行给出方法体的行范围、第一处守卫与第一处写调用及其行号（写调用取 `self.storage.…_in_tx`、`src/runtime/row_insert.mbt` 的建行助手与钩子派发）。
2. (b) 五个属主守卫：`` sed -n '453,533p' src/runtime/protocol.mbt ``：`require_entity_owner`（`:453`–`:465`）、`require_relation_owner`（`:468`–`:480`）、`require_global_owner`（`:483`–`:495`）、`require_property_owner`（`:498`–`:516`）、`require_patch_properties_owned`（`:519`–`:533`）。前四个各只对 `self.active_owner` 做一次 `match`，只放行与参数相符的一种 `ComputationTarget` 变体（`Entity(名)`、`Relation(名)`、`Global(键)`；`Property(entity, property)` 或 `Properties(record, properties 含该列)`），其余一律抛 `DerivedFieldWriteForbidden`；第五个拒绝空补丁，并对每个键调 `require_property_owner`。`active_owner` 是私有字段（`src/runtime/protocol.mbt:131`），给它赋值的位置是 3.3 的 SC-006–SC-017（(iii)-4）。
3. (c) 调用方：`` for m in set_owned_global_value update_owned_entity upsert_owned_entity_by_key delete_owned_entity create_owned_relation update_owned_relation_by_id delete_owned_relation update_owned_property atomic_delta_owned compare_and_set_owned compare_and_set_relation_owned; do echo "$m: $(git grep -n -E "\.$m\(" HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' | cut -d: -f2,3 | paste -sd' ' -)"; done `` → 11 行，非测试调用点都在 `src/computations` 与 `src/async_computations` 的计算实现里。
4. 共用条件：在 (a) 的输出里，`guard=` 是 (b) 的五个守卫之一，且守卫的行号小于 `first-write=` 的行号。满足的是 12 行：TR-150–TR-157、TR-159–TR-162，其中 TR-151 是已锁定的校准行。TR-158 的守卫是方法体内联的 `match self.active_owner`（`:773`），不是 (b) 的五个守卫之一，不在本组；本步不归类它（评审账本 N-21）。

**(viii)-10 D-04 点名的交出行组（M-02 第 7 步）。**
1. (a) 成员：`` grep -E '^\| HX-[0-9]+ ' docs/write-surface-closure/population.md | awk -F'|' '{print $2"|"$4}' | grep -E '`(Controller::(run_in_retryable_framework_transaction|propagate_mutations_in_tx|propagate_mutations_with_phase1_in_tx|claim_idempotency_in_tx|finish_idempotency_in_tx|notify_before_commit_in_tx)|Scheduler::(propagate|propagate_with_async_hooks|initialize_all|initialize_all_with_async_hooks)|ComputationContext::(new|set_internal_state))`' `` → **2** 行：HX-052 `ComputationContext::new`、HX-059 `Controller::run_in_retryable_framework_transaction`（已锁定的校准行）。名单是设计 D-04 列出的已知成员；去掉 `^\| HX-` 的限定时另得 3.1 的 10 行（TR-124、TR-125、TR-126、TR-140、TR-141、TR-147、TR-165–TR-168）。
2. (b) 跨包调用：`` git grep -n -E 'ComputationContext::new\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' `` → 8 行：定义 1 行，`src/runtime` 之外 6 行（`async_computations` 1、`computations` 2、`migration` 3），同包 1 行。
3. 共用条件：在 (a) 的输出里，即 3.2 中签名交出句柄、且由设计 D-04 点名为内核跨包管道的行。

### (ix) 大对象存储汇点 S5（M-02 第 4 步，第 0 节「汇点集」）

1. `git grep -n -E '\.(put|delete)\(|::(put|delete)\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' | wc -l` → **13**。逐条判定见附录 A.3，存为 `$D/sites-s5.tsv`：
   - 汇点 **6** 条：`put` 5 条，`delete` 1 条；接收者都是经 `ensure_blob_store()` 或 `blob_store()` 取得的 `&ExternalBlobStore`。
   - 非汇点 7 条：同名函数的定义行 3 条，接收者是 `AdmissionSnapshotView`（内存快照）的 3 条，JS 源码字符串里的 `Set.delete` 1 条。
   - 复跑：`` git grep -n -E '\.(put|delete)\(|::(put|delete)\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' | cut -d: -f2,3 | diff - <(cut -f1 $D/sites-s5.tsv) && echo s5-identical ``。
2. 种子：6 条汇点的所在声明，共 3 个（`$D/s5-seeds.tsv`）。复跑：`` awk -F'\t' '$2 ~ /^S5:(put|delete)$/ {print $1}' $D/sites-s5.tsv | python3 -B $D/wsc_pop.py enclose . | awk -F'\t' '{split($1,a,":"); print a[1]"\t"$5"\t"$2}' | sort -u | diff - <(sort -u $D/s5-seeds.tsv) && echo s5-seeds-identical ``。
3. `python3 -B $D/closure.py HEAD $D/s5-seeds.tsv all src/ > $D/s5-edges.tsv`。
   - 结果：节点 203 个，其中公开声明或 impl 方法 121 个，另有根门面 `pub using` 1 个。
   - 121 个的位置都已是第 3 节某一行的位置，新增 **0** 行；对应关系见附录 C。S5 闭包不另成行。
   - 闭包里 impl 方法节点的方法名是 `after_propagation_before_finalize`、`apply_event`、`compute_full`、`compute_incremental`、`resolve_target_ids`，都在 (i)-6 的 trait 方法名单上：`python3 -B $D/trait_seeds.py check $D/s5-edges.tsv` → `(none)`。
4. `DatabaseDriver`、`TransactionConn` 的改动方法的调用点：S3、S4 是 driver 与 storage 两个包之外的 `.execute(`、`.query(`，(vi) 是 storage 包之内的。driver 包之内另有：`` git grep -n -E '\.(execute|query)\(|::(execute|query)\(' HEAD -- 'src/driver/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' `` → 3 行。
   - `src/driver/pg_common.mbt:447` 在私有的 `drop_isolated_pg_db` 里，发 `DROP DATABASE`；`:491` 在 `with_isolated_pg_db` 里，发 `CREATE DATABASE`。`drop_isolated_pg_db` 的非测试调用点只在 `with_isolated_pg_db` 里（`:499`、`:513`）；`` git grep -n 'drop_isolated_pg_db\|with_isolated_pg_db' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' `` → 5 行，另两行是定义与根门面的 `using`（`src/facade.mbt:158`）。到达这两处的公开符号只有 `with_isolated_pg_db`，它已是 HX-042。
   - `src/driver/pg_js.mbt:319` 是 JS 源码字符串里的 `client.query`，即 driver 实现自身。
   - 三行都不另加种子：前两行到达的公开符号已是一行，第三行不是调用点。另外 `` git grep -n -E '::(execute|query)\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' ':!src/driver/*' ':!src/storage/*' | wc -l `` → 0（(i)-3 已列）。

### (x) 派生的句柄基础集与交出位置（M-02 第 4 步，第 0 节「句柄基础集」）

1. 句柄类型集：`python3 -B $D/handle_types.py --derived --trace` → **50** 个类型。
   - 基础集 48 个：第 0 节 (a) 的 8 个 trait 与 28 个公开实现，(b) 的接收者另加 12 个；`Controller` 按 D-05 排除，`--trace` 标为 `base excluded`。
   - 对公开包装类型闭合：第 1 轮并入 `AsyncCleanupHookContext`、`AsyncReturnContext`，第 2 轮没有新类型，到不动点。
   - 原有的 14 个类型都在其中；`python3 -B $D/handle_types.py` 的输出不变，(ii) 照旧用它。
2. `python3 -B $D/handout.py --derived > $D/handout-derived.tsv` → 交出句柄的 **153** 行。
   - `$D/handout.tsv` 的 105 行都在其中（缺 0 行），新增 **48** 行，逐条见附录 D。
   - 新增的行全是返回值或公开字段，没有新增的回调参数与开放 trait 方法参数位置。
3. 新增的 48 行的去向：
   - 位置或符号已是第 3 节某一行的，标在附录 D，不改那一行：9 处（`src/computations/pkg.generated.mbti:13` `build_computation_handle`→SC-018、`src/computations/pkg.generated.mbti:15` `build_computation_handle_from_binding`→SC-019、`src/runtime/pkg.generated.mbti:276` `ComputationRegistry::build_handle`→SC-020、`src/runtime/pkg.generated.mbti:277` `ComputationRegistry::build_handle_from_binding`→SC-021、`src/runtime/pkg.generated.mbti:285` `ComputationRegistry::registered_handles`→SC-027、`src/runtime/pkg.generated.mbti:286` `ComputationRegistry::resolve_schema_handles`→SC-028、`src/runtime/pkg.generated.mbti:430` `Controller::resolved_handles`→SC-036、`src/runtime/pkg.generated.mbti:708` `Scheduler::new`→SC-037、`src/runtime/pkg.generated.mbti:709` `Scheduler::new_with_schema`→SC-038）。
   - 根门面对他包同名符号的重导出，并入原行：2 处。
   - 其余 **37** 行成为 3.2 的 HX-087–HX-120，来源栏写 `(x)`，归类栏为「未归类」。
   - 其中返回 `&ExternalBlobStore` 的是 HX-116 `Controller::blob_store`、HX-118 `ERStorage::blob_store`、HX-119 `ERStorage::ensure_blob_store`，即设计 D-16 (ii) 点名的三个访问器；`InMemoryBlobStore::new`（HX-120）返回存储的公开实现本身。
4. 另一路覆盖核对：(ii)-2 的 `Self` 覆盖命令把 `handle_types.py` 换成 `handle_types.py --derived`：
   `` T=$(python3 -B $D/handle_types.py --derived | paste -sd'|' -); grep -nE "^pub (async )?fn(\[[^]]*\])? ($T)::[[:alnum:]_]+\(" src/pkg.generated.mbti src/*/pkg.generated.mbti | sed -E 's/::([[:alnum:]_]+)\(Self([,)])/::\1(<receiver>\2/' | grep -E '(^|[^[:alnum:]_])Self([^[:alnum:]_]|$)' | cut -d: -f1,2 | while read l; do r=$(grep -E '^\| [A-Z]{2}-[0-9]+ ' docs/write-surface-closure/population.md | awk -F'|' '{print $2"|"$5"|"$6}' | grep -E "\`$l\`|（$l）" | cut -d' ' -f2 | paste -sd, -); echo "$l ${r:-MISSING}"; done `` → **38** 处，`MISSING` 0 处（初交时 35 处；多出的 3 处是 HX-121–HX-123）。
   - trait 一侧：派生集合内类型实现的 trait 有 8 个（`AsyncTaskLifecycleHook`、`ComputationHandle`、`DatabaseDriver`、`ExternalBlobStore`、`PiiErasureHook`、`RecordReader`、`RuntimeHook`、`SetupAcceptanceHook`），50 个方法里接收者之外出现 `Self` 的为 0（同 (ii)-2 的 trait 一侧命令，把 trait 名单换成这 8 个）。
   - 在值的位置给派生集合内类型起别名的 `pub type`：同 (ii)-2 的命令换用派生集合 → 0 行。
5. 写能力 trait 表的口径变更（复评 c10 续答，回答第 12 圈工作者 Q2）。M-02 第 4 步初交（`8945464`）时 5 个扩展点 trait 判为「否（接口本身）」，派生类型集 42 个、交出 141 行、新增 34 行；改判为「能（经参数）」后：
   - 类型集 42 → 50 个：多出这 5 个 trait 与 `CustomHandle`、`LookupHandle`、`RealDictionaryHandle`（只实现 `ComputationHandle`，自身不到达汇点）。
   - 交出的行 141 → 153 行，多 12 行：已是 SC-018–SC-021、SC-027、SC-028、SC-036 的 7 行，根门面对 SC-018、SC-019 的 2 行重导出，以及 3 行新行 HX-121–HX-123（`CustomHandle::new`、`LookupHandle::new`、`RealDictionaryHandle::new`）。
   - 初交时的敏感性核对（把这 5 个 trait 加进初交的基础集）现在与 `--derived` 相同：`python3 -B docs/write-surface-closure/evidence/cycle-12/sens_hook_traits.py $D 2>/dev/null | diff $D/handout-derived.tsv - && echo sens-identical`。
6. `Controller::set_blob_store`、`ERStorage::set_blob_store` 不经 S1–S5、签名不交出句柄，由 (x) 不成行；按契约 1「改绑」一条，由 (xii) 成行（HX-125、HX-126）。

### (xi) 定向扫查（M-02 第 4 步）

1. 扫查范围：依据里枚举句柄剩余写的已归类行。`` grep -E '^\| [A-Z]{2}-[0-9]+ ' docs/write-surface-closure/population.md | awk -F'|' '$7 !~ /未归类/ && $8 ~ /只剩|还剩|剩下|不剩/ {print $2}' | tr -d ' ' | paste -sd' ' - `` → 11 行：HX-001、HX-002、HX-050、HX-051、HX-056、HX-058、HX-078、HX-080、HX-081、HX-085、HX-086。
2. 新的汇点集与句柄基础集之下多出的剩余写有两途：经 (x) 新增行拿到大对象存储（S5 闭包没有新增行，(ix)-3；新增的交出行里经内核对象返回存储的是 HX-116 `Controller::blob_store`、HX-118 `ERStorage::blob_store`、HX-119 `ERStorage::ensure_blob_store`），以及 (xii) 的改绑行 HX-124 `Controller::set_read_replica_driver`、HX-125 `Controller::set_blob_store`、HX-126 `ERStorage::set_blob_store`。逐个交出类型核对：
   - `ERStorage`（HX-001、HX-080、HX-081，以及 HX-078 的参数）：经 HX-118、HX-119 可取得存储，经 HX-126 `ERStorage::set_blob_store` 可改绑存储。这 4 行的依据末尾补一句扫查结果，带条件锁定（做法同第 10 圈的 HX-085、HX-086）：
     - HX-001、HX-080、HX-081：结论不变，前提另含 HX-118、HX-119 加闸（设计 D-16 (ii)），且 HX-126 归本项关闭、处置为删除、改为私有或加闸（契约 1 B (3a)）；归类 HX-126 的那一步复核这 3 行。
     - HX-078：结论不变，前提另含 HX-118、HX-119 加闸；经参数可到达 HX-126，本行结论在归类 HX-126 的那一步复核。
   - `TransactionalAuditContext`（HX-058）：它的方法到达汇点的仍只有 TR-098、TR-099，没有新增的交出行，(xii) 的改绑行不以它为接收者。依据末尾补一句扫查结果；结论不变。
   - `TransactionConn`（HX-002）与 driver（HX-050、HX-051）：派生集合里它们没有新增的交出行，S5 闭包与 (xii) 闭包里没有以它们为接收者的节点。剩余写不变。
   - `ActionWriteContext`（HX-056）、`BusinessTransactionScope`（HX-085、HX-086）：S5 闭包里以它们为接收者的节点都已是 3.1 的行（附录 C），(xii) 闭包里没有以它们为接收者的节点，没有新增的交出行。剩余写不变。
   - 后 6 行只在本节记录，依据栏不动。

### (xii) 改绑（复评 c10 续答，第 0 节「改绑」）

1. 字段：声明类型含派生句柄类型集（(x)-1）中类型的可变字段。`` T=$(python3 -B $D/handle_types.py --derived | paste -sd'|' -); git grep -nE "^[[:space:]]*(priv )?mut [a-z_0-9]+ *:.*(^|[^A-Za-z0-9_])($T)([^A-Za-z0-9_]|$)" HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' `` → **5** 个：`storage_cache`（`src/async_computations/external_process.mbt:419`、`src/async_computations/scheduled_trigger.mbt:174`）、`read_replica_driver`（`src/runtime/controller.mbt:1054`）、`scheduler`（`:1058`）、`blob_store`（`src/storage/er_storage.mbt:14`）。
2. 对这些字段的赋值：`` git grep -nE "\.(blob_store|read_replica_driver|scheduler|storage_cache) = " HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' | cut -d: -f2,3 `` → **7** 处，逐处判定见附录 E，存为 `$D/rebind-sites.tsv`：改绑点 4 处，不是改绑点 3 处（各写明换掉也不丢基础事实值的理由）。
   - 另一路检索，不限 `.字段 =` 的写法：`` git grep -nE "(^|[^A-Za-z0-9_])(blob_store|read_replica_driver|scheduler|storage_cache)[[:space:]]*=[^=]" HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' | grep -v 'let ' | grep -vE '\.(blob_store|read_replica_driver|scheduler|storage_cache) = ' `` → 1 行，`src/storage/er_storage.mbt:70`：`ERStorage::with_blob_store` 调 `ERStorage::new` 时的具名实参 `blob_store=`，构造新对象，不是对已有字段的赋值。
3. 种子：4 处改绑点的所在声明，共 4 个（`$D/rebind-seeds.tsv`）。复跑：`` awk -F'\t' '$2 ~ /^REBIND:/ {print $1}' $D/rebind-sites.tsv | python3 -B $D/wsc_pop.py enclose . | awk -F'\t' '{split($1,a,":"); print a[1]"\t"$5"\t"$2}' | sort -u | diff - <(sort -u $D/rebind-seeds.tsv) && echo rebind-seeds-identical ``。
4. `python3 -B $D/closure.py HEAD $D/rebind-seeds.tsv all src/ > $D/rebind-edges.tsv` → 1 条边。
   - 两个 `on_setup` 是 impl 方法，编译器看不出派发到它们的边，按 (i)-6 的做法补：`` git grep -n -E '\.on_setup\(|::on_setup\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' | cut -d: -f2,3 | python3 -B $D/wsc_pop.py enclose . `` → 4 处派发点（`$D/rebind-dispatch.tsv`），所在声明 2 个：`Controller::setup_with_mode`、`Controller::setup`。两者都在 `$D/trait-seeds.tsv` 里，向上的闭包就是 (i)-7 的 `$D/all-edges2.tsv`，闭包里成行的都已是 3.1 的行；这两个声明本身是 TR-128、TR-129，标在附录 E。
   - `python3 -B $D/trait_seeds.py check $D/rebind-edges.tsv` → `(none)`：`rebind-edges.tsv` 唯一的一条边上没有 impl 方法节点。
   - 种子与闭包里的公开声明或 impl 方法：已是行的 4 个（TR-015 `impl @runtime.RuntimeHook for ExternalProcessEngine :: on_setup`、TR-035 `impl @runtime.RuntimeHook for ScheduledTriggerEngine :: on_setup`、TR-128 `Controller::setup_with_mode`、TR-129 `Controller::setup`），标在附录 E，不改那些行；其余 **3** 个成为 3.2 的新行：HX-124 `Controller::set_read_replica_driver`、HX-125 `Controller::set_blob_store`、HX-126 `ERStorage::set_blob_store`，来源栏写 `(xii)`，归类栏为「未归类」。

### (xiii) 写集表的派生（M-02 第 7 步返工，契约 1 C 类「保留行的写集按存储方法实际写入的对象写」）

1. 非 DML 标记的闭包：种子是四个本身不发 DML、却写别的对象的声明（`$D/writeset-seeds.tsv`）：`ERStorage::offload_external_blob_fields`（`src/storage/blob_store.mbt:490`，向大对象存储 `put`）、`ERStorage::allocate_id_in_tx`（`src/storage/er_storage.mbt:261`）、`ERStorage::allocate_ids_batch_in_tx`（`:306`）、`ERStorage::observe_explicit_id_in_tx`（`:366`，三者推进 id 序列）。`python3 -B $D/closure.py HEAD $D/writeset-seeds.tsv all src/storage/ > $D/writeset-edges.tsv` → **137** 条边。
2. 每个方法的可达集：附录 F「到达的写声明」一栏。复跑：`` python3 -B - <<'PY' `` 段（`evidence/cycle-6/01-rerun.sh` 的 M-02 第 7 步返工段），以 `$D/storage-edges.tsv` 与 `$D/writeset-edges.tsv` 为 storage 包内的调用边，从 3.6 每一行的位置向下求可达的种子；与附录 F 那一栏逐行相同。可达集是调用图上的可达，是上界：例如 `delete*`、`delete_relation*` 经外键置空到达 `offload_external_blob_fields`，但置空的补丁由内核构造、只含 `NULL`，不写大对象存储，所以附录 F 这几行的对象一栏不列 K5。S2 的五个助手各只调用一个存储写方法（`src/runtime/row_insert.mbt:50`、`:68`、`:98`、`:131`、`:157`），取该方法的可达集。
3. 对象的种类（附录 F 各行按编号引用）。分法按设计 D-04「所写对象与写集」：生命周期后果由 schema 声明确定、调用方只选根记录；调用方选定的值落在属主目标之外的，是缺陷。
   - **K1 reliance 级联**：删除时沿 `Relation.is_target_reliance`（`src/core/relation.mbt:73`）多跳找出依赖方实体的行并删除（`src/storage/er_storage.mbt:3261`–`:3420` 发现，`:3943`–`:4026` 删除）。生命周期后果。
   - **K2 连接表的连接**：删除时，以被删行为端点的连接表关系的连接（`:3604`–`:3720`）。连接表布局用于多对多或带属性的关系（`src/storage/table_map.mbt:2419`–`:2427`）。生命周期后果。
   - **K3 引用方的内联外键**：外键放在别的实体上、指向被删行的关系，存活宿主行的外键置空（`:3743`–`:3805`，经 `update_in_tx_with_ledger`，发 `Update` 事件）；被删集合内的宿主行静默置空（`:3856`–`:3884`）。生命周期后果。
   - **K13 被删行自身外键列上存放的连接**（M-02 第 7 步第二次返工补出，第 18 圈卡片 2）：外键放在本实体上、被引用一端存活的关系，连接存放在宿主行的外键列里（`src/storage/table_map.mbt:2484`），宿主行被删时随行消失；不另发语句，内核只为过滤关系视图采集成员并发视图事件（`src/storage/er_storage.mbt:3504`–`:3591`、`:4038` 起），不发关系级事件（OOS-15）。由基数与布局决定（`src/storage/table_map.mbt:2419`–`:2446`），生命周期后果。已执行：复评 c18（`evidence/cycle-19/review-c18/probes-output-native.txt`）。
   - **K4 字段或补丁里的内联外键属性**：外键放在本实体上的关系（`src/storage/table_map.mbt:2428`–`:2446` 定布局，`:2470`–`:2486` 把外键列登记为宿主实体的列），按调用方给的值新建、改连或解除连接。由调用方选定；所写关系不在实体属主的目标里（设计 D-13 (iv)，F-17 的 E3）。`atomic_delta_in_tx` 拒绝它（`src/storage/concurrency_primitives.mbt:1672`）。
   - **K5 大对象存储的载荷**：声明为 `ExternalBlobRef` 的列（`src/storage/blob_store.mbt:490` 起，`put` 于 `:530`、`:553`）。列由声明，载荷是该列取值的一部分（设计 D-16 (i)）。
   - **K6 id 序列**：内核的计数器，不是基础事实。
   - **K7 同一内联外键关系里宿主原有的连接**：建连接时改写宿主行的外键，宿主原有的连接随之被替换（`src/storage/er_storage.mbt:4254`–`:4281`）。由基数与布局决定，仍在该关系之内。
   - **K8–K11**：`create_with_relations*`、`update_with_relations*` 按输入建别的实体里的嵌套行（K8）、建或更新输入点名关系的连接（K9）、解除独占一侧的冲突连接（K10，由基数决定、因新连接触发）、解除根在该关系上不在保留集里的连接（K11）。K8、K9、K11 由调用方的输入结构选定。
   - **K12 行入口补上的列**：S2 助手在新行上按声明补时钟默认列与状态机的初始状态、初始版本列（`src/runtime/row_insert.mbt:167`–`:190`）。由声明决定。
4. 一次性核对线索（不是派生的一部分）：`` git grep -n -E 'fk_property|offload_external_blob_fields\(|is_target_reliance|patch_touches_inline_fk' HEAD -- 'src/storage/*.mbt' ':!src/storage/*_test.mbt' ':!src/storage/*_wbtest.mbt' `` 列出 K1、K4、K5 的全部出处。

5. **穷尽判据**（M-02 第 7 步第二次返工，契约 1 C 类「对象一栏怎样算穷尽」）。附录 F 每行的对象一栏是下面四个来源之并：
   - **(A) 被写的物理行存放的对象。** `table_map` 给物理表登记列的位置有六处（`` grep -n 'columns.push\|column_by_property.set' src/storage/table_map.mbt ``）：实体表的 `id` 与属性（`src/storage/table_map.mbt:352`–`:367`）、连接表的 `id`、两端与属性（`:631`–`:645`）、合并实体的判别列（`:1387`–`:1477`）、合并关系（`:2018`–`:2110`）、宿主实体表上的内联外键列（`:2484`）；以及交互事件表补的 `result_ids_json`（`:1788`–`:1789`），是框架表的列。所以实体行存放本实体的一条记录与外键放在本实体上的各关系的连接：插入或改写它就是 K4，删除它就是 K13；连接表的行只存放一条连接（点名）。
   - **(B) 内核另发语句写的对象。** 即第 3 条的 K1–K3、K7–K11 等，按语句派生；反向核对见第 7 条。
   - **(C) 不发 SQL 的副作用。** 即第 1 条的四个种子（K5、K6）。齐全：storage 包里的 S5 汇点只有 `src/storage/blob_store.mbt:530`、`:553` 两处 `put`，都在 `offload_external_blob_fields` 里（`$D/sites-s5.tsv`）；storage 包不删载荷。
   - **(D) 组合。** 转调或组合别的写方法的行，对象是它可达的各写声明的对象之并；可达集即附录 F 第 4 栏，由第 2 条复算。
   - **数据库自身不另外写。** `` git grep -n -i -E 'on delete|on update (cascade|set)|create trigger' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' `` → 1 处，是文档注释里跨词的子串（`src/async_computations/scheduled_trigger.mbt:2230` 的 `transaction deleted`），加 `-w` → 0；外键 DDL 只拼 ` REFERENCES <表>(id)`（`src/storage/sql_compiler.mbt:243`、`:281`、`:405`；迁移里同样，如 `src/migration/ddl_executor.mbt:125`、`:162`），默认 `NO ACTION`，只会拒绝；SQLite 连接打开外键检查（`src/driver/sqlite_stub.c:217`、`src/driver/sqlite_js.mbt:23`）。
6. **决策表**（列在第 7 条之后）：操作 × 本行在关系里的角色。每格写对象种类或「无」，带出处或使它为「无」的规则。「本行」指方法点名的记录所在的实体行或连接行；同一实体可同时担任几种角色，对象取各格之并。
7. **(B) 的反向核对**：附录 F 每行可达的每个 DML 或序列调用点（附录 A.2 中判定为 DML 或序列的 41 条），逐个归到点名的记录或对象种类，结果逐行列在附录 G：**49** 行、**194** 个（行，调用点）对，未归到 **0** 处。归属写在 `$D/writeset.py` 的 `SITE`（按调用点）与 `CTX`（同一调用点经不同写声明到达时按行区分，例如 `update_in_tx_with_ledger` 的三处 `UPDATE` 经 `delete_in_tx` 到达时是 K3）；41 条里有 40 条被附录 F 的某行到达；`src/storage/er_storage.mbt:621`（序列 setval，在 `ERStorage::setup` 里，即 SN-007 的行）没有附录 F 的行到达，生成脚本断言这一点。对象种类按 (A) 计：写实体行的调用点带 K4（插入、改写）或 K13（删除）。生成脚本核对每个归属的 K 编号都出现在该行（含「同」「以及」所引的行）的点名记录或对象一栏里。生成脚本断言这三个数与附录 G 一致。

| 操作 \ 本行的角色 | 连接表端点 | 内联外键的宿主（外键列在本行） | 内联外键的目标（被别的行的外键引用） | reliance 的源端 |
|---|---|---|---|---|
| 建行（`create_in_tx`、`create_batch_in_tx`、`upsert_by_key_in_tx` 新建、`ensure_record_by_key_in_tx`） | 无：插入只写本实体表（`src/storage/er_storage.mbt:859`、`:921`、`:1274`，`src/storage/concurrency_primitives.mbt:1060`、`:1405`），连接表的行只由连接操作与嵌套写插入（`src/storage/er_storage.mbt:4461`） | K4（(A)；`src/storage/er_storage.mbt:812`–`:841`、`:1071`、`:1210`，`src/storage/concurrency_primitives.mbt:1018`–`:1030`、`:1365`–`:1372`） | 无：目标行不存放外键列（外键列只登记在宿主表，`src/storage/table_map.mbt:2484`） | 无：reliance 只在删除里读（storage 包非测试源码里 `is_target_reliance` 只出现在 `src/storage/er_storage.mbt:3211`、`:3261`、`:3284` 与 `table_map.mbt` 的登记处） |
| 改行（`update_in_tx`、`compare_and_set_record_in_tx`、`upsert_by_key_in_tx` 更新） | 无：`UPDATE` 只写本实体表（`src/storage/er_storage.mbt:2889`、`:3073`、`:3108`，`src/storage/concurrency_primitives.mbt:247`、`:387`） | K4（`src/storage/er_storage.mbt:2992`，`src/storage/concurrency_primitives.mbt:324`–`:330`、`:1153`） | 无：`id` 不可改（`src/storage/er_storage.mbt:2807`，`src/storage/concurrency_primitives.mbt:137`、`:1127`），引用它的连接不受影响 | 无：同上，reliance 只在删除里读 |
| 原子写（`atomic_increment_in_tx`、`atomic_compare_and_set_in_tx`、`atomic_delta_in_tx`） | 无：只写本实体表的一列或 `_RealDictionary_` 的一行（`src/storage/atomic.mbt:228`、`:506`、`:555`，`src/storage/concurrency_primitives.mbt:1725`、`:1840`） | `atomic_compare_and_set_in_tx` 的 `RecordField`：K4（列校验不排除外键列，`src/storage/atomic.mbt:106`–`:139`；读码，未执行，账本 N-25）；`atomic_increment_in_tx`：无（只收 Int、Float 列，`:155`–`:201`，外键列是 Text，`src/storage/table_map.mbt:2470`–`:2480`）；`atomic_delta_in_tx`：无（拒绝外键列，`src/storage/concurrency_primitives.mbt:1672`） | 无：`id` 被拒（`src/storage/atomic.mbt:111`，`src/storage/concurrency_primitives.mbt:1637`） | 无 |
| 删行（`delete_in_tx`） | K2（`src/storage/er_storage.mbt:3604`–`:3720`） | K13（(A)；`src/storage/er_storage.mbt:3504`–`:3591`） | K3（`:3743`–`:3805`、`:3856`–`:3884`） | K1（`:3261`–`:3420`、`:3943`–`:4026`）；K1 的行再按各自的角色取本行各格 |
| 窗口删（`delete_beyond_cap_window_in_tx`） | 无：数据库外键拒绝（第 5 条「数据库自身不另外写」；外键都不可延迟，`` git grep -n -i deferrable HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' `` → 0；读码，未执行） | 带条件的 K13：方法本身不排除；唯一调用方排除这种实体（`src/runtime/retention.mbt:121`–`:142`）。合并表上只删本实体视图里的行（`src/storage/rich_queries.mbt:1768`、`:1718`–`:1723`） | 无：数据库外键拒绝（读码，未执行） | 无：不级联，依赖方的行不删；两者之间的连接按布局落在本行其余各格（被拒或 K13） |
| 连接操作（`create_relation_in_tx`、`delete_relation_in_tx`、`update_relation_in_tx`、`compare_and_set_relation_in_tx`） | 点名的连接行（`src/storage/er_storage.mbt:4461`、`:4695`，`src/storage/relation_writes.mbt:649`，`src/storage/concurrency_primitives.mbt:698`）；附带属性另有 K5，连接 id 有 K6 | 建：点名的连接即宿主行的外键列，K7（`src/storage/er_storage.mbt:4254`–`:4281`）；删：外键置空（`:4527`–`:4556`）；改属性与 CAS：无（只接受连接表布局，`src/storage/relation_writes.mbt:2`–`:4`、`:449`，`src/storage/concurrency_primitives.mbt:552`–`:560`；带属性的关系一律是连接表，`src/storage/table_map.mbt:2419`–`:2427`） | 无：连接存放在宿主行里，目标行不写 | 无：连接操作不调用 `delete_in_tx`（第 2 条的可达集） |
| 嵌套写（`create_with_relations_in_tx`、`update_with_relations_in_tx`） | K9 新建连接表的连接或更新保留连接的附带属性、K10 解除独占一侧的冲突连接、K11 解除不在保留集里的连接（出处见附录 F 这两行：`src/storage/relation_writes.mbt:1510`、`:1796`、`:1819`、`:1092`–`:1170`、`:1680`、`:1178`–`:1310`、`:1785`） | 根行与每个新行的 K4；本行做宿主的关系里 K9、K10、K11 改写本行的外键列，K7（同 `create_in_tx`、`update_in_tx`、`create_relation_in_tx`） | K9、K10、K11 改写引用本行的别的宿主行的外键列（出处同左）；K8 的新行做宿主时指向本行 | 无：可达集不含 `delete_in_tx_with_ledger`（附录 F 第 4 栏，附录 G 这两行不含 `er_storage.mbt:3966`）；另有 K8 新行、K5、K6 |

### (xiv) 定向扫查（M-02 第 7 步返工，契约 1 C 类「对已锁定行的定向扫查」）

1. 行集：`` grep -E '^\| [A-Z]{2}-[0-9]+ ' docs/write-surface-closure/population.md | awk -F'|' '$7 ~ /由声明驱动的框架写|内核跨包管道|处置：保留/ {print $2}' `` → **20** 行：TR-150–TR-157、TR-159–TR-162、TR-164、HX-001、HX-052、HX-058、HX-059、HX-080、HX-081、SN-007。
2. 核对口径：每行依据里的写集或剩余写能力枚举，对照它所到达的存储写方法在附录 F 的行。K5 算作所写列的取值（设计 D-16 (i)），K6 不是基础事实，二者不单独要求写出；其余对象漏写、或变更种类写错，即为不符。
3. 结果：
   - TR-151、TR-152、TR-153、TR-154、TR-164 按返工的规定改写写集一句（验收记录「下一步要达成的结果」第 2 条）。
   - **TR-155 不符，重开写集一句**：依据写「该关系的连接（新建）」，而内联外键布局下 `create_relation_in_tx` 改写宿主行的外键，宿主在该关系里原有的连接被替换（K7）。
   - 其余 14 行一致：
     - TR-150 只到 `set_global_value_in_tx`，附录 F 该行无其它对象；
     - TR-156、TR-162 到 `update_relation_*`、`compare_and_set_relation_in_tx`，只改附带属性，只有 K5；
     - TR-157 到 `delete_relation_in_tx`，无其它对象；
     - TR-159、TR-160、TR-161 的补丁键由守卫限在绑定声明的属性之内，这些属性都须是记录上声明的标量属性（`find_declared_property_on_record`，`src/core/compile.mbt:66`–`:88`，只查实体或关系的 `find_property`）：`Property` 目标 `:684`–`:701`，`Properties` 目标 `:703`–`:735`，状态机的 `owned_properties` `:1105`–`:1114` 与 `version_property` `:1139`–`:1149`，查找投影的 `host_property`（`LookupSpec::owned_properties`，`src/core/computation.mbt:744`）在 `src/core/compile.mbt:997` 起；关系的外键属性名不能与标量属性同名（`src/core/schema.mbt:3826`–`:3842`），所以碰不到 K4；TR-160 的 `atomic_delta_in_tx` 另拒绝内联外键；
     - HX-001、HX-080、HX-081 的剩余写枚举以「SW-001–SW-044 加闸」为前提，附录 F 的全部对象都只经这 44 个方法写出，结论不受影响；
     - HX-058 交出的上下文只经 TR-098、TR-099 写，附录 F 不改变这一点；
     - HX-052、HX-059 的依据写的是「调用方选定的任何对象」或「任意 SQL」，已覆盖附录 F 的全部对象；
     - SN-007 不到达任何 DML 种子与 (xiii)-1 的标记。
4. 第二次返工的定向扫查（M-02 第 7 步第二次返工；验收记录「下一步要达成的结果」第 3 条）：附录 F 本轮改动 SW-021、SW-025、SW-027（SW-024 经「同」继承）。SW-021 只补编号，对象不变，不另扫。行集是第 1 条的 20 行里、调用图上可达 `ERStorage::delete_in_tx`、`ERStorage::delete`、`ERStorage::delete_beyond_cap_window_in_tx` 调用点（`$D/sites-s12.tsv`）的行，可达按 `$D/all-edges2.tsv` 从行的位置向下求（`evidence/cycle-6/01-rerun.sh` 的第 7 步第二次返工段）→ **2** 行：TR-154（SW-027）、TR-164（SW-025、SW-027）。这条命令量的是：从行的位置沿调用图向下，能否到达这三个方法的调用点；其余 18 行都不能。其中 HX-001、HX-052、HX-058、HX-059、HX-080、HX-081 是交出句柄的行，交出的句柄能调到全部 SW 方法，它们的依据已整体覆盖附录 F（见第 3 条），不受本轮改动影响；TR-150–TR-153、TR-155–TR-157、TR-159–TR-162、SN-007 不到达这三个方法，按第 6 条的决策表 K13 只出自删行与窗口删两格，所以也不受影响。两行都按「下一步要达成的结果」第 2 条改写写集一句，扫查没有重开别的行。

### (xv) 处置清单（M-02 第 8 步，设计契约 1 C 类「裁定时点与处置清单」；附录 H）

附录 H 给第 3 节的每一行写一条处置与一个裁定步。它由本文件的生成命令一并生成：`gen_population.py` 末段调用 `$D/disposition.py` 的规则，输入只有第 3 节各行（编号、符号、位置、`.mbti` 行、已锁定行的归类栏与依据栏）与设计的决定原文。无归类视图（`--view`）不含附录 H，与 `299e127` 上的输出逐字节相同。附录 H 的编号写在反引号里，第 3 节行表的检索式 `^\| [A-Z]{2}-[0-9]+ ` 不匹配它，本文件其余各条命令的条数不变。

1. **提取与计数**（不经脚本）：
   - 行数：`` grep -cE '^\| `[A-Z]{2}-[0-9]+` \|' docs/write-surface-closure/population.md `` → **416**。
   - 按处置：`` grep -E '^\| `[A-Z]{2}-[0-9]+` \|' docs/write-surface-closure/population.md | awk -F'|' '{gsub(/ /,"",$4); print $4}' | sort | uniq -c `` → 暂定 283、加闸 68、不关闭 36、删除 24、保留 4、改为私有 1。
   - 按裁定步：同上，把 `$4` 换成 `$7`（并把 `gsub(/ /,"",…)` 改为去首尾空格）→ 不再裁定 98、M-03 末 36、M-04 末 273、M-06 末 9。
   - 空的处置或裁定步：两条命令的输出里没有空值，各合计 416。
2. **核对**：`python3 -B $D/disposition.py check docs/write-surface-closure/write-surface-closure.md docs/write-surface-closure/population.md` → `violations 0`。它从第 3 节与设计原文重算全表并与附录 H 逐行比对，检查：行数 416；处置取值在 {删除、改为私有、加闸、保留、不关闭、暂定} 之内、裁定步取值在 {不再裁定、M-03 末、M-04 末、M-06 末} 之内；未锁定的行没有「不再裁定」；「暂定」的行的暂定类别是 REQ-01 五类之一；**未锁定、处置为删除、改为私有或加闸的行，都在它所引决定条款的点名集合里**（第 3 条）。
3. **决定点名的集合**：`python3 -B $D/disposition.py named docs/write-surface-closure/write-surface-closure.md docs/write-surface-closure/population.md` 打印每个条款截取的原文、其中的每个记号与它匹配的行。
   - 条款与截取：D-03「P-4 (a) 点名的另外三个符号」一句，加 (vi)-4 的派生名单（即 3.6 的 44 行）；D-04「立项时已知的成员」一句；D-04「本提交上已知的有」一句到「；」为止（即「由本条加闸」的部分，后半句「由 D-11、D-12 钉住」不算）；D-11 的 (i) 一段；D-11 (iv)「TR-158 的处置」一条；D-15 的标题句；D-16 的 (ii) 一句；D-17 的 (i) 一句到「删除」为止（其后列举的构造函数是保留的）。D-06 从「`Controller` 的九个方法」起到其后第一个「。」为止（其后各句写的是保留的符号）。
   - D-06 有两处按计数写成员：「`T` 的同名九个」取前面列出的九个方法名放到接收者 `T` 上；「`T` 的两个」取 `T` 上与这九个同名的方法，命令断言匹配到的行数等于所写的数。
   - 匹配规则：带接收者的记号（`T::m`、`T.f`）只匹配同名符号；`` `T` 的 `m` `` 写法把 `m` 绑定到接收者 `T`；不带接收者的记号匹配方法名相同的符号或同名函数；通配只在绑定了接收者时展开（否则命令报错）；人口编号直接匹配该行；位置行（符号栏是「X 内的调用」「定属主位置（…）」一类）不被符号记号匹配，只被直接写出的编号匹配。
   - 读法（续答 · 运行期复评 c20，评审账本；设计契约 1 C 类「『点名』的读法」）：脚本参数 `READINGS` 取 `Q1_d04_sentences=both`（两句都算）与 `Q1_position_rows=id-only`（位置行只按编号点名）。另一种读法分别是 `first`（只算「立项时已知的成员」一句）与 `by-enclosing`（位置行按它所在的符号点名）；评审续答取前者。
   - 结果：未锁定的行中被点名并按决定处置的 16 行，D-04「立项时已知的成员」10 行（其中通配 `Scheduler` 的 `propagate*`、`initialize_all*` 展开为 TR-165–TR-168），D-04「本提交上已知的有」3 行（`Scheduler::new*` 展开为 SC-037、SC-038，另有直接写出的 SC-010），D-11 (i) 2 行，D-11 (iv) 1 行；处置都是加闸。D-03、D-06、D-15、D-16、D-17 点名的行都已锁定，`named` 的输出与它们照抄的处置一致。
4. **处置的规则**：
   - 已锁定的 117 行照抄。归类栏写了「处置：…」的取该值；归类为「内核跨包管道」、依据栏写了「处置：…加能力参数」的取「加闸」（HX-052、HX-059）；其余取「不关闭」：这些行的归类栏是「本项关闭」之外的类别，本清单不给它们关闭类处置。这一取值只表示本行不由本项关闭，不陈述该符号的签名或行为在本任务里是否改动：已定决定仍会改动其中一些行，例如 D-13 (iv) 要求实体属主的写入拒绝别的关系的外键列，D-14 在 M-06 删去保存点对 `tx_baseline_snapshots` 的处理并改正注释，D-19 使替计算写入的方法在写入前经同一条授权规则判定。这些改动照各决定执行，在该行的裁定步核对；归类见归类栏。
   - 未锁定的行：在第 3 条的点名集合里的，取该条款的处置，「处置出处」栏写条款名；其余写「暂定」与暂定类别。暂定类别按下列规则依次取第一条成立的，「处置出处」栏只写规则号，不写依据：C1 符号是开放 trait 的方法→范围外并已登记；C2 符号是 `ActionWriteContext` 的方法、名为 `dispatch` / `dispatch_internal` 或 `run_in_business_transaction`→交互之内的写；C3 交出句柄的行（3.2）经回调参数交出→范围外并已登记；C4 P-4 (d) 的两个字段→本项关闭；C5 应用自带的 driver 包装与大对象存储的构造→范围外并已登记；C6 `Controller` 的 `*_in_tx` 方法与 `ComputationContext` 的方法→内核跨包管道；C7 其余→由声明驱动的框架写。暂定类别是计划，不约束任何角色，裁定步上照常独立裁定。
5. **裁定步的规则**（依次取第一条成立的）：
   - 已锁定的行：L3 显式清单（HX-078：依据栏而非归类栏带「D-03 落地后」的前提）；L1 归类栏不带前提→不再裁定；L2 归类栏带前提→前提写出的里程碑，没写里程碑的按前提所引决定落地的里程碑（D-04、D-11、D-12→M-04）。依据带前提的 19 行由 L2、L3 给出：M-03 末 4 行，M-04 末 12 行，M-06 末 3 行。
   - 未锁定的行：U1 显式清单（命令无法判定的行，附录 H 的规则栏写出各自的理由）；U2 处置所依的决定在 M-04 落地；U3 3.3–3.5 的行；U4 暂定为内核跨包管道；U5 `.mbti` 上的行，该 `.mbti` 行出现 `ComputationContext`、`ComputationHandle`、`Scheduler` 或 `AsyncReturnContext`；U6 位置在 `src/computations`、`src/async_computations`、`src/migration` 包（含其 `.mbti`），或 `src/runtime/protocol.mbt`、`src/runtime/scheduler.mbt`；U2–U6 都取 M-04 末；U7 其余取 M-03 末。
   - U1 的清单是 `disposition.py` 的 `STEP_OVERRIDE`：TR-100、TR-101、TR-111、HX-082、HX-083 取 M-06 末（续答 · 运行期复评 c20 的 Q2）；HX-087 取 M-06 末；TR-006、HX-088–HX-091 取 M-04 末。
   - 未锁定的 299 行：M-03 末 32，M-04 末 261，M-06 末 6。
   - 第 32 圈（M-03 第 (4) 步 A 批）按设计契约 1 C 类「前提随结论」的句柄行一款与「落进附录 H」补两条：L4（已锁定的行）与 U8（未锁定的行）。对象是 3.2 的行，其 `.mbti` 行出现 `ERStorage`、`AsyncCleanupHookContext` 或 `AsyncReturnContext`，处置不是删除、改为私有或加闸，不在显式清单上。裁定步取消费者名单各行加闸或裁定的最晚一步：名单是 `$D/storage-consumers.tsv`，由 `evidence/cycle-32/consumers.py` 在裁定提交上派生；处置为关闭类的消费者取它所引决定落地的里程碑，其余消费者取它自己的裁定步。这一步晚于按上面各条得出的一步时才取代它。HX-078 因此由 L3 改由 L4 给出，移出显式清单。同圈 TR-127 按契约 1 C 类「转发行」（复评 c23）加入 U1 的清单，取 M-04 末。

### (xvi) D-19 P1 在本提交上的输出（M-02 第 8 步；设计 D-19 P1，续答 · 运行期复评 c20 的 Q3）

1. 命令（以 bash 运行；zsh 不切分 `$C`，检查名会变成一个参数）：`` C="require_entity_owner require_relation_owner require_global_owner require_property_owner require_patch_properties_owned"; python3 -I docs/write-surface-closure/evidence/cycle-22/p1.py $D all $C `` → `evidence/cycle-22/p1-output.txt`。下降、停止与报出的规则与 `evidence/cycle-21/review-c20/p1_backtest.py` 相同；检查名仍是现有的 5 个属主检查。
2. **回测**：把 `all` 换成 `base`（只取 F-18 的 43 个入口），输出与 `evidence/cycle-21/review-c20/p1-backtest-output.txt` 逐行相同（`diff` 为空；输出存为 `evidence/cycle-22/p1-base-output.txt`）；复评的原脚本在本提交上同样逐行相同。
3. **入口组**（每个补进的入口由脚本按声明行检索取得并断言唯一）：
   - base：42 个内建 handle 实现与 `apply_computation_output`，43 个；
   - async：`AsyncComputationEngine::handle_async_return`，`src/async_computations/engine.mbt:624`（SC-006 在其内）；
   - migration：`run_batched_short_tx_phase2`，`src/migration/keyset_batch.mbt:491`（SC-007、SC-008 在其内）；`run_migration_recomputations_in_tx`，`src/migration/recompute_executor.mbt:3541`（SC-009 在其内）；
   - fence：`ExternalProcessEngine` 的 `RuntimeHook::after_propagation_before_finalize`，`src/async_computations/external_process.mbt:1057`（第 1220 行调用 `advance_external_process_fence`）；
   - app：应用的 handle，即 `src/runtime/pkg.generated.mbti` 中 `ComputationContext` 的全部公开方法，33 个，按方法名解析到 `src/runtime/protocol.mbt` 的声明行。
4. **结果**（各组分段，最后一段是五组的并）：

   | 组 | 入口 | 可达 | 停止点 | 报出 |
   |---|---|---|---|---|
   | base | 43 | 118 | 12 | 9 |
   | async | 1 | 19 | 6 | 4 |
   | migration | 2 | 30 | 0 | 21 |
   | fence | 1 | 2 | 0 | 1 |
   | app | 33 | 34 | 12 | 7 |
   | 并 | 80 | 171 | 12 | 32 |

   - 并集的报出包含回测的 9 个；另 23 个：`mark_task_status_in_tx`（async），`src/migration` 的 21 个声明（migration），`ComputationContext::advance_external_process_fence`（fence 与 app）。
   - 停止点在各组都是同一批 12 个带属主检查的 `ComputationContext` 写方法。
   - **第 9 步的写声明清单**是并集的停止点加报出，共 44 个声明，即输出最后一段的 `GUARDED` 与 `REPORT` 行。
5. **边界**：边取自 `$D/all-edges2.tsv`，它是从每个含写汇点的声明向上求的闭包，所以经静态调用到达写汇点的声明都是它的节点；app 组 33 个入口里 14 个不是节点（读方法、`new` 等），输出标为 `not-a-node`，它们不经调用边到达任何写汇点。边表里没有从 trait 方法的调用点到各实现的边（实现只作为种子），所以入口只沿静态调用向下：例如 `ComputationContext::schedule_timer` 是节点，但它经 `RuntimeHook::on_schedule_timer` 的派发到达定时触发引擎的写，这一段不在 P1 的边上，属第 10 步 R-10 的读清（续答 c20 Q3「两点边界」）。

## 2. 计数、两路对照与进度量初值

- **行数：**
  - 总 **416** 行：3.1 汇点追踪 168，3.2 交出句柄差集补行 126，3.3 调度器与属主 42，3.4 输出变体 18，3.5 异步定义使用点 11，3.6 存储写方法 44，3.7 storage 非 DML 7。
  - 已归类 144 行（第 5 节校准 6 行，第 6 节按组 138 行），**未归类 272 行**。
  - `unclassified-rows(down)` 的实测初值为 **368**（第 1 步结束时的未归类行数，第 8 圈验收复核后写入状态头）；本文件当前的值即上一项的未归类行数。
- **B (1)：汇点调用点条数相等。**
  - storage 包之外：原始输出 102 + 113 + 70 条，附录 A.1 登记同样条数；
  - storage 包之内：30 + 53 条，附录 A.2 登记同样条数。
  - 大对象存储 S5（M-02 第 4 步）：原始输出 13 条，附录 A.3 登记同样条数，其中汇点 6 条。
- **M-02 第 4 步新增的行。** 共 40 行（HX-087–HX-126）：(x) 新增 3.2 的 37 行（HX-087–HX-120），(xii) 新增 3 行，(ix) 新增 0 行；原有各行的编号与前五栏不变。
- **两路对照（R-05）。** A 是 3.1 的 168 个符号，B 是 (ii) 去掉根门面重复后的 88 行。
  - B∩A：2 行。交出句柄这一事实标在 3.1 该行。
  - B\A：86 行，补成 3.2 的行。多数只交出句柄、自身不写，归类时逐个裁定。
  - A\B：166 行。签名不交出句柄，留在 3.1。
  - 明细见附录 B。
- **(ii) 全集的其余行。** 提及句柄、但只把句柄当入参接收的 `.mbti` 行（`handout.py --all` 中没有交出标记的 275 行）不成行，理由与归属如下：
  - 写库的已在 3.1。例如 `Scheduler::propagate` 接收存储句柄与事务，在 3.1 成行。
  - 不写库的被汇点追踪排除。例如 `ERStorage::find_in_tx` 只接收事务。
  - 两路对照只对「交出」一侧。


## 3. 行表

字段：编号；来源类别；符号或位置；到达的汇点或交出的句柄；归类；依据。归类取 REQ-01 的五类之一或「未归类」。


### 3.1 (i) 汇点追踪到的公开符号

| 编号 | 来源 | 符号 | 位置 | 到达的汇点 / 交出的句柄 | 归类 | 依据 |
|---|---|---|---|---|---|---|
| TR-001 | (i) | `ManagedRuntime::setup` | `src/facade.mbt:699` | 经调用；trait dispatch×4, ERStorage::update_in_tx×2, ERStorage::update_relation_by_id_in_tx×2, ERStorage::delete_in_tx×1 …(+2) | 由声明驱动的框架写 | 本行（M-03 第 (4) 步首批校准，第 30 圈；本段的位置取自裁定提交，其 `src/` 与 `7a7b9b8` 相同，见 `evidence/cycle-30/premises.txt` 开头）：`src/facade.mbt:699`–`:709` 的方法体只有一个分支：`mode` 为 `Default` 且不忽略不支持的索引方法时调 `self.controller.setup()`（`:705`，TR-129），否则调 `self.controller.setup_with_mode(mode, ignore_unsupported_index_methods~)`（`:707`，TR-128），自身没有别的写，调用方给的只有 `mode` 与是否忽略不支持的索引方法。按契约 1 C 类「裁定步」的转发行一条，归类引被转发行的归类，取两者中较晚的裁定步。被转发的两行在附录 H 标 M-03 末，也在第 22 圈验收记录（`evidence/cycle-22/acceptance/04-verification.md` 6.2）列出的、属「`Controller` 的建立与派发」一例而留在 M-03 末的 7 行之中，所以本行取 M-03 末。它们在裁定提交上未归类，下面按它们的方法体写；归类 TR-128、TR-129 的一步须与本行一致，不一致时本行随之改判。它们的写（`src/runtime/controller.mbt:2079`–`:2127`、`:2133`–`:2160`）有四种：(1) `ERStorage::setup`（`:2101`、`:2138`，SN-007）按 schema 声明建表、约束与索引；(2) 已注册的 `RuntimeHook`、`AsyncTaskLifecycleHook` 的 `on_setup`（`:2105`、`:2108`、`:2142`、`:2145`），参数交出内核的 `ERStorage` 与 driver，是 HX-073、HX-062 两行，钩子自己的写由这两行与实现它们的引擎行（如 TR-015、TR-035）裁定；(3) 设置钩子的 `before_setup`、`after_setup`（`:2091`、`:2125`，HX-078、HX-079），同样是交出句柄的行；(4) 在框架事务里调 `Scheduler::initialize_all_with_async_hooks`（`:2113`、`:2150`，TR-165）为调度器的每个 handle 写初值，调度器由 `ensure_scheduler`（`:1812`–`:1826`）经 `resolve_schema_handles` 建出。(1) 由 schema 声明静态确定（SN-007 已锁定为由声明驱动的框架写），不写行。(4) 是调度器替计算写入，与已锁定的 TR-164 在同一事务里调 `Scheduler::propagate_with_async_hooks`、本批 TR-142 派发之内的传播同样处理：由计算族的行在 M-04 末裁定，即调度器的运行方法 TR-165（D-04）、定属主位置 SC-015、直接注册一路 SC-002 与 SC-031（D-11 (i)）、属主写方法 TR-150–TR-162（前提「3.3 的全部定属主来源加闸或钉住」），不作本行的前提。写集按那些行：TR-150–TR-162 各行依据中按附录 F 写的写集一句（附录 F 的 `insert_entity_row_in_tx`、`ERStorage::create_in_tx`、`ERStorage::update_in_tx`、`ERStorage::delete_in_tx`、`ERStorage::update_relation_by_id_in_tx` 等行；第 3 节本行「到达的汇点」一栏列出同一组存储方法）。供那些行核对的事实：在裁定提交上 `resolve_schema_handles` 先收直接注册的 handle（`src/runtime/protocol.mbt:1357`–`:1360`），它们经不带能力参数的 `Controller::register_computation`（`src/runtime/pkg.generated.mbti:414`；方法体 `src/runtime/controller.mbt:1241`–`:1247`）进入，而 `ManagedRuntime.controller` 是公开字段（`src/pkg.generated.mbti:222`），所以 setup 也为应用自己注册的、目标不由声明给出的 handle 写初值（设计 F-10；premises.txt 第 (7) 节）。所凭的声明：schema 的实体、关系、属性、约束与索引（(1)）；计算绑定（(4)，经上述计算族的行）。本行自身不选定任何写的对象。不带前提。与暂定类别（规则 C7）相同。裁定：第 32 圈，位置取自 de04ad1。（M-03 第 (4) 步 A 批；该提交的 `src/` 与 `49bba66` 相同，命令输出见 `evidence/cycle-32/premises.txt`）条件锁定解除：TR-128、TR-129 在本批归由声明驱动的框架写，依据按各自的方法体（`src/runtime/controller.mbt:2079`–`:2127`、`:2133`–`:2160`，与上文所引行号相同）写出与上文 (1)–(4) 相同的四种写，与本行的依据一致；按上文「归类 TR-128、TR-129 的一步须与本行一致」，条件锁定在本步解除，归类与裁定步不变。 |
| TR-002 | (i) | `ManagedRuntime::create_fact` | `src/facade.mbt:714` | 经调用；trait dispatch×5, ERStorage::update_in_tx×2, ERStorage::update_relation_by_id_in_tx×2, ERStorage::create_in_tx×1 …(+4) | 本项关闭（处置：删除） | G1 成员，在设计 D-06 的删除清单上；满足 1 节 (viii)-1 的共用条件。本行：接收者 `ManagedRuntime` 由应用经根门面的 `new_managed_controller`（`src/pkg.generated.mbti:148`）构造。`src/facade.mbt:714`–`:720` 的方法体只有一句 `self.controller.create_fact(entity_name, data)`（`:719`），把调用方给的实体名与数据原样交给 TR-133，自身不加任何检查；它在 TR-133 之上多给的只是一个从根包可调用的入口。写集由调用方选定，按 P-1 口径 (a) 不透明。REQ-02：转发随被转发者一并关闭，与 TR-133 同在 M-05 第 (11) 步删除。 |
| TR-003 | (i) | `ManagedRuntime::create_facts_batch` | `src/facade.mbt:726` | 经调用；trait dispatch×5, ERStorage::update_in_tx×2, ERStorage::update_relation_by_id_in_tx×2, insert_entity_rows_in_tx×2 …(+4) | 本项关闭（处置：删除） | G1 成员，在设计 D-06 的删除清单上；满足 1 节 (viii)-1 的共用条件。本行：接收者 `ManagedRuntime` 由应用经根门面的 `new_managed_controller`（`src/pkg.generated.mbti:148`）构造。`src/facade.mbt:726`–`:732` 的方法体只有一句 `self.controller.create_facts_batch(entity_name, rows)`（`:731`），把调用方给的实体名与各行数据原样交给 TR-134，自身不加任何检查；它在 TR-134 之上多给的只是一个从根包可调用的入口。写集由调用方选定，按 P-1 口径 (a) 不透明。REQ-02：转发随被转发者一并关闭，与 TR-134 同在 M-05 第 (11) 步删除。 |
| TR-004 | (i) | `ManagedRuntime::dispatch` | `src/facade.mbt:976` | 经调用；trait dispatch×10, ERStorage::delete_in_tx×5, ERStorage::update_in_tx×4, ERStorage::update_relation_by_id_in_tx×3 …(+8) | 交互之内的写（属第 2、3 项） | 裁定：第 32 圈，位置取自 de04ad1。（M-03 第 (4) 步 A 批；该提交的 `src/` 与 `49bba66` 相同，命令输出见 `evidence/cycle-32/premises.txt`）本行是转发行（契约 1 C 类「转发行」，复评 c23）：根门面方法 `src/facade.mbt:976`–`:983` 只调 `self.controller.dispatch(interaction_name, ctx, options~)`（`:982`，TR-131），参数原样传入，自身没有别的写（premises.txt 第 (3) 节）。归类引 TR-131 的归类：交互之内的写；裁定步取两者中较晚的，两者都在 M-03 末。与 TR-005 是孪生行：依据只在符号、`文件:行` 与被转发行上不同，被转发行由第 (3) 节同一条命令给出，合计 1 个判断。不带前提。与暂定类别（规则 C2）相同。 |
| TR-005 | (i) | `ManagedRuntime::dispatch_internal` | `src/facade.mbt:988` | 经调用；trait dispatch×10, ERStorage::delete_in_tx×5, ERStorage::update_in_tx×4, ERStorage::update_relation_by_id_in_tx×3 …(+8) | 交互之内的写（属第 2、3 项） | 裁定：第 32 圈，位置取自 de04ad1。（M-03 第 (4) 步 A 批；该提交的 `src/` 与 `49bba66` 相同，命令输出见 `evidence/cycle-32/premises.txt`）本行是转发行（契约 1 C 类「转发行」，复评 c23）：根门面方法 `src/facade.mbt:988`–`:1003` 只调 `self.controller.dispatch_internal(...)`（`:997`，TR-130），凭据与选项原样传入，自身没有别的写（premises.txt 第 (3) 节）。归类引 TR-130 的归类：交互之内的写；裁定步取两者中较晚的，两者都在 M-03 末。与 TR-004 是孪生行：依据只在符号、`文件:行` 与被转发行上不同，被转发行由第 (3) 节同一条命令给出，合计 1 个判断。不带前提。与暂定类别（规则 C2）相同。 |
| TR-006 | (i) | `ManagedRuntime::drain_due_triggers` | `src/facade.mbt:1032` | 经调用；trait dispatch×13, execute×6, ERStorage::delete_in_tx×5, ERStorage::update_in_tx×4 …(+11) | 未归类 |  |
| TR-007 | (i) | `impl @runtime.AsyncTaskLifecycleHook for AsyncComputationEngine :: on_setup` | `src/async_computations/engine.mbt:343` | 经调用；execute×4 | 未归类 |  |
| TR-008 | (i) | `impl @runtime.AsyncTaskLifecycleHook for AsyncComputationEngine :: on_sync_output_produced` | `src/async_computations/engine.mbt:371` | 经调用；execute×2 | 未归类 |  |
| TR-009 | (i) | `impl @runtime.AsyncTaskLifecycleHook for AsyncComputationEngine :: on_async_scheduled` | `src/async_computations/engine.mbt:399` | 经调用；query-DML×2, execute×1 | 未归类 |  |
| TR-010 | (i) | `impl @runtime.AsyncTaskLifecycleHook for AsyncComputationEngine :: on_mutations_propagated` | `src/async_computations/engine.mbt:423` | 经调用；execute×3 | 未归类 |  |
| TR-011 | (i) | `AsyncComputationEngine::complete_task_as_worker` | `src/async_computations/engine.mbt:528` | 直接含汇点；execute×1；(v) 异步定义的 id / 任务表名使用点：src/async_computations/engine.mbt:535 | 未归类 |  |
| TR-012 | (i) | `AsyncComputationEngine::invalidate_unapplied_tasks` | `src/async_computations/engine.mbt:564` | 经调用；execute×2；(v) 异步定义的 id / 任务表名使用点：src/async_computations/engine.mbt:571 | 未归类 |  |
| TR-013 | (i) | `AsyncComputationEngine::handle_async_return` | `src/async_computations/engine.mbt:624` | 经调用；trait dispatch×5, ERStorage::update_in_tx×3, ERStorage::update_relation_by_id_in_tx×3, ERStorage::delete_in_tx×2 …(+7)；(v) 异步定义的 id / 任务表名使用点：src/async_computations/engine.mbt:631, src/async_computations/engine.mbt:833, src/async_computations/engine.mbt:846 | 未归类 |  |
| TR-014 | (i) | `AsyncComputationEngine::cleanup_async_tasks` | `src/async_computations/engine.mbt:1228` | 经调用；trait dispatch×4, ERStorage::update_in_tx×2, ERStorage::update_relation_by_id_in_tx×2, query-DML×2 …(+3)；交出句柄：callback-param（src/async_computations/pkg.generated.mbti:87）；(v) 异步定义的 id / 任务表名使用点：src/async_computations/engine.mbt:1276, src/async_computations/engine.mbt:1286 | 未归类 |  |
| TR-015 | (i) | `impl @runtime.RuntimeHook for ExternalProcessEngine :: on_setup` | `src/async_computations/external_process.mbt:1019` | 经调用；execute×1 | 未归类 |  |
| TR-016 | (i) | `impl @runtime.RuntimeHook for ExternalProcessEngine :: after_propagation_before_finalize` | `src/async_computations/external_process.mbt:1057` | 经调用；ERStorage::update_in_tx×1 | 未归类 |  |
| TR-017 | (i) | `impl @runtime.RuntimeHook for ExternalProcessEngine :: before_commit` | `src/async_computations/external_process.mbt:1278` | 经调用；execute×3 | 未归类 |  |
| TR-018 | (i) | `ExternalProcessEngine::settle_external_process` | `src/async_computations/external_process.mbt:1945` | 经调用；trait dispatch×4, ERStorage::set_global_value_in_tx×2, ERStorage::update_in_tx×2, ERStorage::update_relation_by_id_in_tx×2 …(+4) | 未归类 |  |
| TR-019 | (i) | `settle_external_process` | `src/async_computations/external_process.mbt:1966` | 经调用；trait dispatch×4, ERStorage::set_global_value_in_tx×2, ERStorage::update_in_tx×2, ERStorage::update_relation_by_id_in_tx×2 …(+4)；根门面重导出（src/facade.mbt:428） | 未归类 |  |
| TR-020 | (i) | `impl @runtime.ComputationHandle for AsyncComputationHandle :: compute_full` | `src/async_computations/handle.mbt:521` | 经调用；ERStorage::create_in_tx×1, ERStorage::create_relation_in_tx×1, ERStorage::delete_in_tx×1, ERStorage::delete_relation_in_tx×1 …(+5)；(v) 异步定义的 id / 任务表名使用点：src/async_computations/handle.mbt:527 | 未归类 |  |
| TR-021 | (i) | `impl @runtime.ComputationHandle for AsyncComputationHandle :: compute_incremental` | `src/async_computations/handle.mbt:533` | 经调用；ERStorage::create_in_tx×1, ERStorage::create_relation_in_tx×1, ERStorage::delete_in_tx×1, ERStorage::delete_relation_in_tx×1 …(+5)；(v) 异步定义的 id / 任务表名使用点：src/async_computations/handle.mbt:541 | 未归类 |  |
| TR-022 | (i) | `ManagedWorker::poll_outbox_once` | `src/async_computations/managed_worker.mbt:335` | 经调用；execute×5, trait dispatch×4, ERStorage::set_global_value_in_tx×2, ERStorage::update_in_tx×2 …(+5) | 未归类 |  |
| TR-023 | (i) | `ManagedWorker::poll_triggers_once` | `src/async_computations/managed_worker.mbt:520` | 经调用；trait dispatch×13, execute×6, ERStorage::delete_in_tx×5, ERStorage::update_in_tx×4 …(+11) | 未归类 |  |
| TR-024 | (i) | `ManagedWorker::tick_once` | `src/async_computations/managed_worker.mbt:636` | 经调用；trait dispatch×13, execute×11, ERStorage::delete_in_tx×5, ERStorage::compare_and_set_record_in_tx×4 …(+11) | 未归类 |  |
| TR-025 | (i) | `impl @runtime.RuntimeHook for OutboxEngine :: on_setup` | `src/async_computations/outbox.mbt:1951` | 经调用；execute×1 | 未归类 |  |
| TR-026 | (i) | `impl @runtime.RuntimeHook for OutboxEngine :: before_commit` | `src/async_computations/outbox.mbt:1983` | 经调用；execute×1 | 未归类 |  |
| TR-027 | (i) | `impl @runtime.PiiErasureHook for OutboxEngine :: on_erase_subject` | `src/async_computations/outbox.mbt:2387` | 直接含汇点；execute×2 | 未归类 |  |
| TR-028 | (i) | `OutboxEngine::claim_outbox_batch_in_tx` | `src/async_computations/outbox.mbt:2678` | 直接含汇点；query-DML×2 | 未归类 |  |
| TR-029 | (i) | `OutboxEngine::claim_outbox_batch` | `src/async_computations/outbox.mbt:3043` | 经调用；query-DML×2 | 未归类 |  |
| TR-030 | (i) | `OutboxEngine::ack_outbox` | `src/async_computations/outbox.mbt:3099` | 直接含汇点；execute×1 | 未归类 |  |
| TR-031 | (i) | `OutboxEngine::fail_outbox` | `src/async_computations/outbox.mbt:3311` | 直接含汇点；execute×2 | 未归类 |  |
| TR-032 | (i) | `OutboxEngine::reclaim_expired_leases` | `src/async_computations/outbox.mbt:3560` | 直接含汇点；execute×1 | 未归类 |  |
| TR-033 | (i) | `OutboxEngine::replay_dead_letter` | `src/async_computations/outbox.mbt:3621` | 直接含汇点；execute×1 | 未归类 |  |
| TR-034 | (i) | `OutboxEngine::cleanup_terminal_entries` | `src/async_computations/outbox.mbt:3708` | 直接含汇点；execute×1 | 未归类 |  |
| TR-035 | (i) | `impl @runtime.RuntimeHook for ScheduledTriggerEngine :: on_setup` | `src/async_computations/scheduled_trigger.mbt:964` | 经调用；execute×1 | 未归类 |  |
| TR-036 | (i) | `impl @runtime.RuntimeHook for ScheduledTriggerEngine :: on_schedule_timer` | `src/async_computations/scheduled_trigger.mbt:1006` | 经调用；execute×2 | 未归类 |  |
| TR-037 | (i) | `impl @runtime.RuntimeHook for ScheduledTriggerEngine :: before_commit` | `src/async_computations/scheduled_trigger.mbt:1042` | 经调用；execute×3 | 未归类 |  |
| TR-038 | (i) | `ScheduledTriggerEngine::drain_due_triggers` | `src/async_computations/scheduled_trigger.mbt:4570` | 经调用；trait dispatch×13, execute×6, ERStorage::delete_in_tx×5, ERStorage::update_in_tx×4 …(+11) | 未归类 |  |
| TR-039 | (i) | `drain_due_triggers` | `src/async_computations/scheduled_trigger.mbt:4703` | 经调用；trait dispatch×13, execute×6, ERStorage::delete_in_tx×5, ERStorage::update_in_tx×4 …(+11)；根门面重导出（src/facade.mbt:428） | 未归类 |  |
| TR-040 | (i) | `ScheduledTriggerEngine::reclaim_expired_leases` | `src/async_computations/scheduled_trigger.mbt:4861` | 直接含汇点；execute×1 | 未归类 |  |
| TR-041 | (i) | `ScheduledTriggerEngine::cancel_trigger` | `src/async_computations/scheduled_trigger.mbt:4906` | 直接含汇点；execute×1 | 未归类 |  |
| TR-042 | (i) | `ScheduledTriggerEngine::cleanup_terminal_triggers` | `src/async_computations/scheduled_trigger.mbt:4957` | 直接含汇点；execute×1 | 未归类 |  |
| TR-043 | (i) | `impl @runtime.ComputationHandle for AverageHandle :: resolve_target_ids` | `src/computations/average.mbt:285` | 经调用；ERStorage::ensure_record_by_key_in_tx×1, ensure_entity_row_by_key_in_tx×1 | 未归类 |  |
| TR-044 | (i) | `impl @runtime.ComputationHandle for AverageHandle :: compute_full` | `src/computations/average.mbt:300` | 经调用；ERStorage::lock_global_key_in_tx×1, ERStorage::set_global_value_in_tx×1 | 未归类 |  |
| TR-045 | (i) | `impl @runtime.ComputationHandle for AverageHandle :: compute_incremental` | `src/computations/average.mbt:373` | 经调用；ERStorage::lock_global_key_in_tx×1, ERStorage::set_global_value_in_tx×1 | 未归类 |  |
| TR-046 | (i) | `impl @runtime.ComputationHandle for EveryHandle :: resolve_target_ids` | `src/computations/bool_agg.mbt:421` | 经调用；ERStorage::ensure_record_by_key_in_tx×1, ensure_entity_row_by_key_in_tx×1 | 未归类 |  |
| TR-047 | (i) | `impl @runtime.ComputationHandle for EveryHandle :: compute_full` | `src/computations/bool_agg.mbt:436` | 经调用；ERStorage::lock_global_key_in_tx×1, ERStorage::set_global_value_in_tx×1 | 未归类 |  |
| TR-048 | (i) | `impl @runtime.ComputationHandle for EveryHandle :: compute_incremental` | `src/computations/bool_agg.mbt:471` | 经调用；ERStorage::lock_global_key_in_tx×1, ERStorage::set_global_value_in_tx×1 | 未归类 |  |
| TR-049 | (i) | `impl @runtime.ComputationHandle for AnyHandle :: resolve_target_ids` | `src/computations/bool_agg.mbt:689` | 经调用；ERStorage::ensure_record_by_key_in_tx×1, ensure_entity_row_by_key_in_tx×1 | 未归类 |  |
| TR-050 | (i) | `impl @runtime.ComputationHandle for AnyHandle :: compute_full` | `src/computations/bool_agg.mbt:704` | 经调用；ERStorage::lock_global_key_in_tx×1, ERStorage::set_global_value_in_tx×1 | 未归类 |  |
| TR-051 | (i) | `impl @runtime.ComputationHandle for AnyHandle :: compute_incremental` | `src/computations/bool_agg.mbt:739` | 经调用；ERStorage::lock_global_key_in_tx×1, ERStorage::set_global_value_in_tx×1 | 未归类 |  |
| TR-052 | (i) | `impl @runtime.ComputationHandle for CountHandle :: resolve_target_ids` | `src/computations/count.mbt:193` | 经调用；ERStorage::ensure_record_by_key_in_tx×1, ensure_entity_row_by_key_in_tx×1 | 未归类 |  |
| TR-053 | (i) | `impl @runtime.ComputationHandle for CountHandle :: compute_full` | `src/computations/count.mbt:208` | 经调用；ERStorage::set_global_value_in_tx×1 | 未归类 |  |
| TR-054 | (i) | `impl @runtime.ComputationHandle for CountHandle :: compute_incremental` | `src/computations/count.mbt:240` | 经调用；ERStorage::atomic_delta_in_tx×1, ERStorage::set_global_value_in_tx×1 | 未归类 |  |
| TR-055 | (i) | `impl @runtime.ComputationHandle for CountHandle :: compute_batch_incremental` | `src/computations/count.mbt:354` | 经调用；ERStorage::atomic_delta_in_tx×1 | 未归类 |  |
| TR-056 | (i) | `impl @runtime.ComputationHandle for MinHandle :: resolve_target_ids` | `src/computations/extremum.mbt:2372` | 经调用；ERStorage::ensure_record_by_key_in_tx×1, ensure_entity_row_by_key_in_tx×1 | 未归类 |  |
| TR-057 | (i) | `impl @runtime.ComputationHandle for MinHandle :: compute_full` | `src/computations/extremum.mbt:2381` | 经调用；ERStorage::set_global_value_in_tx×1 | 未归类 |  |
| TR-058 | (i) | `impl @runtime.ComputationHandle for MinHandle :: compute_incremental` | `src/computations/extremum.mbt:2390` | 经调用；ERStorage::set_global_value_in_tx×1 | 未归类 |  |
| TR-059 | (i) | `impl @runtime.ComputationHandle for MaxHandle :: resolve_target_ids` | `src/computations/extremum.mbt:2519` | 经调用；ERStorage::ensure_record_by_key_in_tx×1, ensure_entity_row_by_key_in_tx×1 | 未归类 |  |
| TR-060 | (i) | `impl @runtime.ComputationHandle for MaxHandle :: compute_full` | `src/computations/extremum.mbt:2528` | 经调用；ERStorage::set_global_value_in_tx×1 | 未归类 |  |
| TR-061 | (i) | `impl @runtime.ComputationHandle for MaxHandle :: compute_incremental` | `src/computations/extremum.mbt:2537` | 经调用；ERStorage::set_global_value_in_tx×1 | 未归类 |  |
| TR-062 | (i) | `impl @runtime.ComputationHandle for LatestByHandle :: resolve_target_ids` | `src/computations/extremum.mbt:2669` | 经调用；ERStorage::ensure_record_by_key_in_tx×1, ensure_entity_row_by_key_in_tx×1 | 未归类 |  |
| TR-063 | (i) | `impl @runtime.ComputationHandle for LatestByHandle :: compute_full` | `src/computations/extremum.mbt:2678` | 经调用；ERStorage::set_global_value_in_tx×1 | 未归类 |  |
| TR-064 | (i) | `impl @runtime.ComputationHandle for LatestByHandle :: compute_incremental` | `src/computations/extremum.mbt:2687` | 经调用；ERStorage::set_global_value_in_tx×1 | 未归类 |  |
| TR-065 | (i) | `impl @runtime.ComputationHandle for KeyedProjectionHandle :: compute_full` | `src/computations/keyed_projection.mbt:3102` | 经调用；ERStorage::create_relation_in_tx×1, ERStorage::delete_in_tx×1, ERStorage::delete_relation_in_tx×1, ERStorage::set_global_value_in_tx×1 …(+5) | 未归类 |  |
| TR-066 | (i) | `impl @runtime.ComputationHandle for KeyedProjectionHandle :: compute_incremental` | `src/computations/keyed_projection.mbt:3120` | 经调用；ERStorage::create_relation_in_tx×1, ERStorage::delete_in_tx×1, ERStorage::delete_relation_in_tx×1, ERStorage::set_global_value_in_tx×1 …(+5) | 未归类 |  |
| TR-067 | (i) | `impl @runtime.ComputationHandle for RealTimeHandle :: compute_full` | `src/computations/real_time.mbt:456` | 经调用；ERStorage::set_global_value_in_tx×1, trait dispatch×1 | 未归类 |  |
| TR-068 | (i) | `impl @runtime.ComputationHandle for RealTimeHandle :: compute_incremental` | `src/computations/real_time.mbt:467` | 经调用；ERStorage::set_global_value_in_tx×1, trait dispatch×1 | 未归类 |  |
| TR-069 | (i) | `impl @runtime.ComputationHandle for RecordStateMachineHandle :: apply_event` | `src/computations/record_state_machine.mbt:944` | 经调用；ERStorage::compare_and_set_record_in_tx×1, ERStorage::compare_and_set_relation_in_tx×1 | 未归类 |  |
| TR-070 | (i) | `ScopedSequenceHandle::reserve_sequence_range_in_tx` | `src/computations/scoped_sequence.mbt:2256` | 经调用；ERStorage::atomic_compare_and_set_global_in_tx×1, ERStorage::atomic_increment_global_in_tx×1 | 未归类 |  |
| TR-071 | (i) | `ScopedSequenceHandle::reserve_sequence_range` | `src/computations/scoped_sequence.mbt:2286` | 经调用；ERStorage::atomic_compare_and_set_global_in_tx×1, ERStorage::atomic_increment_global_in_tx×1 | 未归类 |  |
| TR-072 | (i) | `reserve_sequence_range` | `src/computations/scoped_sequence.mbt:2380` | 经调用；ERStorage::atomic_compare_and_set_global_in_tx×1, ERStorage::atomic_increment_global_in_tx×1；根门面重导出（src/facade.mbt:365） | 未归类 |  |
| TR-073 | (i) | `impl @runtime.ComputationHandle for ScopedSequenceHandle :: compute_full` | `src/computations/scoped_sequence.mbt:2493` | 经调用；ERStorage::atomic_compare_and_set_global_in_tx×1, ERStorage::atomic_increment_global_in_tx×1 | 未归类 |  |
| TR-074 | (i) | `impl @runtime.ComputationHandle for StateMachineHandle :: compute_full` | `src/computations/state_machine.mbt:506` | 经调用；ERStorage::set_global_value_in_tx×1 | 未归类 |  |
| TR-075 | (i) | `impl @runtime.ComputationHandle for StateMachineHandle :: apply_event` | `src/computations/state_machine.mbt:574` | 经调用；ERStorage::set_global_value_in_tx×1 | 未归类 |  |
| TR-076 | (i) | `impl @runtime.ComputationHandle for SummationHandle :: resolve_target_ids` | `src/computations/summation.mbt:890` | 经调用；ERStorage::ensure_record_by_key_in_tx×1, ensure_entity_row_by_key_in_tx×1 | 未归类 |  |
| TR-077 | (i) | `impl @runtime.ComputationHandle for SummationHandle :: compute_full` | `src/computations/summation.mbt:905` | 经调用；ERStorage::set_global_value_in_tx×1 | 未归类 |  |
| TR-078 | (i) | `impl @runtime.ComputationHandle for SummationHandle :: compute_incremental` | `src/computations/summation.mbt:931` | 经调用；ERStorage::atomic_delta_in_tx×1, ERStorage::set_global_value_in_tx×1 | 未归类 |  |
| TR-079 | (i) | `impl @runtime.ComputationHandle for SummationHandle :: compute_batch_incremental` | `src/computations/summation.mbt:960` | 经调用；ERStorage::atomic_delta_in_tx×1 | 未归类 |  |
| TR-080 | (i) | `impl @runtime.ComputationHandle for WeightedSummationHandle :: resolve_target_ids` | `src/computations/summation.mbt:1306` | 经调用；ERStorage::ensure_record_by_key_in_tx×1, ensure_entity_row_by_key_in_tx×1 | 未归类 |  |
| TR-081 | (i) | `impl @runtime.ComputationHandle for WeightedSummationHandle :: compute_full` | `src/computations/summation.mbt:1321` | 经调用；ERStorage::set_global_value_in_tx×1 | 未归类 |  |
| TR-082 | (i) | `impl @runtime.ComputationHandle for WeightedSummationHandle :: compute_incremental` | `src/computations/summation.mbt:1347` | 经调用；ERStorage::atomic_delta_in_tx×1, ERStorage::set_global_value_in_tx×1 | 未归类 |  |
| TR-083 | (i) | `impl @runtime.ComputationHandle for TransformHandle :: compute_full` | `src/computations/transform.mbt:988` | 经调用；ERStorage::create_in_tx×1, ERStorage::create_relation_in_tx×1, ERStorage::delete_in_tx×1, ERStorage::delete_relation_in_tx×1 …(+5) | 未归类 |  |
| TR-084 | (i) | `impl @runtime.ComputationHandle for TransformHandle :: compute_incremental` | `src/computations/transform.mbt:1130` | 经调用；ERStorage::create_in_tx×1, ERStorage::create_relation_in_tx×1, ERStorage::delete_in_tx×1, ERStorage::delete_relation_in_tx×1 …(+5) | 未归类 |  |
| TR-085 | (i) | `impl @runtime.ComputationHandle for TransformHandle :: apply_event` | `src/computations/transform.mbt:1247` | 经调用；ERStorage::create_in_tx×1, ERStorage::create_relation_in_tx×1, insert_entity_row_in_tx×1, insert_relation_link_in_tx×1 | 未归类 |  |
| TR-086 | (i) | `MigrationEngine::generate_migration_diff` | `src/migration/diff.mbt:3963` | 经调用；execute×30, ERStorage::update_in_tx×6, ERStorage::update_relation_by_id_in_tx×6, ERStorage::delete_in_tx×2 …(+3) | 未归类 |  |
| TR-087 | (i) | `MigrationEngine::validate_approved_diff` | `src/migration/diff_validation.mbt:1459` | 经调用；execute×30, ERStorage::update_in_tx×6, ERStorage::update_relation_by_id_in_tx×6, ERStorage::delete_in_tx×2 …(+3) | 未归类 |  |
| TR-088 | (i) | `impl @driver.TransactionConn for FaultInjectingTxConn :: query（非 pub 的 impl，经 trait 可达）` | `src/migration/fault_injector.mbt:490` | 直接含汇点；query-passthrough×1 | 未归类 |  |
| TR-089 | (i) | `impl @driver.TransactionConn for FaultInjectingTxConn :: execute（非 pub 的 impl，经 trait 可达）` | `src/migration/fault_injector.mbt:502` | 直接含汇点；execute×1 | 未归类 |  |
| TR-090 | (i) | `impl @driver.DatabaseDriver for FaultInjectingDriver :: query` | `src/migration/fault_injector.mbt:550` | 直接含汇点；query-passthrough×2 | 未归类 |  |
| TR-091 | (i) | `impl @driver.DatabaseDriver for FaultInjectingDriver :: execute` | `src/migration/fault_injector.mbt:565` | 直接含汇点；execute×2 | 未归类 |  |
| TR-092 | (i) | `save_migration_manifest` | `src/migration/manifest.mbt:4516` | 直接含汇点；execute×2；根门面重导出（src/facade.mbt:475） | 未归类 |  |
| TR-093 | (i) | `MigrationEngine::migrate` | `src/migration/migrate.mbt:389` | 经调用；execute×69, ERStorage::update_in_tx×6, ERStorage::update_relation_by_id_in_tx×6, ERStorage::set_global_value_in_tx×3 …(+3) | 未归类 |  |
| TR-094 | (i) | `discard_unfinished_migration_run` | `src/migration/run_state.mbt:1086` | 直接含汇点；execute×2；根门面重导出（src/facade.mbt:475） | 未归类 |  |
| TR-095 | (i) | `MigrationEngine::create_migration_baseline` | `src/migration/setup_acceptance.mbt:1059` | 经调用；execute×2 | 未归类 |  |
| TR-096 | (i) | `MigrationEngine::setup` | `src/migration/setup_acceptance.mbt:1145` | 经调用；execute×4, trait dispatch×3, ERStorage::update_in_tx×2, ERStorage::update_relation_by_id_in_tx×2 …(+3) | 未归类 |  |
| TR-097 | (i) | `impl @runtime.SetupAcceptanceHook for MigrationSetupHook :: after_setup` | `src/migration/setup_acceptance.mbt:1464` | 经调用；execute×4 | 未归类 |  |
| TR-098 | (i) | `TransactionalAuditContext::create_fact` | `src/runtime/audit.mbt:168` | 直接含汇点；ERStorage::create_in_tx×1, insert_entity_row_in_tx×1 | 本项关闭（处置：删除） | G1 成员，在设计 D-06 的删除清单上；满足 1 节 (viii)-1 的共用条件。本行：接收者只经 `Controller::register_transactional_audit_callback` 的回调参数取得（`src/runtime/pkg.generated.mbti:426`），注册时不带交互名。回调由 `Controller::run_transactional_audit_callbacks_in_tx`（`src/runtime/audit.mbt:595`）在 `TransactionalAudit` 交互的派发事务（`src/runtime/controller.mbt:3661`）与业务事务（`src/runtime/business_transaction.mbt:1759`）提交前调用（出处：`git grep -n -E 'run_transactional_audit_callbacks_in_tx\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'`，3 行，含定义）。它在派发事务里执行，但一个回调服务于全部这类交互，写什么不由任何交互的声明决定，所以不是交互之内的写。依据 P-3 及其立项期补充结论：两个写方法删除，回调保留为只读观察者。`src/runtime/audit.mbt:168`–`:192`：`entity_name`、`data` 由回调给，方法体对所写对象的检查只有 `self.derived_guard.check_write`（`:182`），随后在外层事务 `self.tx` 上调 `insert_entity_row_in_tx`（`:184`）。写集由回调选定，按 P-1 口径 (a) 不透明。删除在 M-06 第 (2)–(3) 步。 |
| TR-099 | (i) | `TransactionalAuditContext::create_facts_batch` | `src/runtime/audit.mbt:197` | 直接含汇点；ERStorage::create_batch_in_tx×1, insert_entity_rows_in_tx×1 | 本项关闭（处置：删除） | G1 成员，在设计 D-06 的删除清单上；满足 1 节 (viii)-1 的共用条件。本行：接收者只经 `Controller::register_transactional_audit_callback` 的回调参数取得（`src/runtime/pkg.generated.mbti:426`），注册时不带交互名。回调由 `Controller::run_transactional_audit_callbacks_in_tx`（`src/runtime/audit.mbt:595`）在 `TransactionalAudit` 交互的派发事务（`src/runtime/controller.mbt:3661`）与业务事务（`src/runtime/business_transaction.mbt:1759`）提交前调用（出处：`git grep -n -E 'run_transactional_audit_callbacks_in_tx\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'`，3 行，含定义）。它在派发事务里执行，但一个回调服务于全部这类交互，写什么不由任何交互的声明决定，所以不是交互之内的写。依据 P-3 及其立项期补充结论：两个写方法删除，回调保留为只读观察者。`src/runtime/audit.mbt:197`–`:226`：`entity_name`、`rows` 由回调给，方法体对所写对象的检查只有逐行的 `self.derived_guard.check_write`（`:212`），随后在外层事务 `self.tx` 上调 `insert_entity_rows_in_tx`（`:218`）。写集由回调选定，按 P-1 口径 (a) 不透明。删除在 M-06 第 (2)–(3) 步。 |
| TR-100 | (i) | `BusinessTransactionScope::dispatch_internal` | `src/runtime/business_transaction.mbt:260` | 经调用；trait dispatch×7, ERStorage::update_in_tx×4, ERStorage::update_relation_by_id_in_tx×3, ERStorage::delete_in_tx×2 …(+7) | 未归类 |  |
| TR-101 | (i) | `BusinessTransactionScope::dispatch` | `src/runtime/business_transaction.mbt:285` | 经调用；trait dispatch×7, ERStorage::update_in_tx×4, ERStorage::update_relation_by_id_in_tx×3, ERStorage::delete_in_tx×2 …(+7) | 未归类 |  |
| TR-102 | (i) | `BusinessTransactionScope::create_fact` | `src/runtime/business_transaction.mbt:681` | 直接含汇点；trait dispatch×3, ERStorage::update_in_tx×2, ERStorage::update_relation_by_id_in_tx×2, ERStorage::create_in_tx×1 …(+4) | 本项关闭（处置：删除） | G1 成员，在设计 D-06 的删除清单上；满足 1 节 (viii)-1 的共用条件。本行：接收者只经 `Controller::run_in_business_transaction`、`StorageTransactionScope::run_in_business_transaction`、`BusinessTransactionScope::run_in_business_transaction` 与 `with_savepoint` 的回调参数取得（`src/runtime/pkg.generated.mbti:431`、`:771`、`:203`、`:206`），这些入口都不带交互名。`src/runtime/business_transaction.mbt:681`–`:742`：`entity_name`、`data` 由调用方给，方法体对所写对象的检查只有 `self.controller.derived_guard.check_write`（`:687`），随后在业务事务 `self.tx` 上调 `insert_entity_row_in_tx`（`:701`）。另有开头的 `assert_usable()`（`:686`），只判作用域是否仍可用。写集由调用方选定，按 P-1 口径 (a) 不透明。删除在 M-06 第 (4)–(6) 步。 |
| TR-103 | (i) | `BusinessTransactionScope::create_facts_batch` | `src/runtime/business_transaction.mbt:749` | 直接含汇点；trait dispatch×3, ERStorage::update_in_tx×2, ERStorage::update_relation_by_id_in_tx×2, ERStorage::create_batch_in_tx×1 …(+4) | 本项关闭（处置：删除） | G1 成员，在设计 D-06 的删除清单上；满足 1 节 (viii)-1 的共用条件。本行：接收者只经 `Controller::run_in_business_transaction`、`StorageTransactionScope::run_in_business_transaction`、`BusinessTransactionScope::run_in_business_transaction` 与 `with_savepoint` 的回调参数取得（`src/runtime/pkg.generated.mbti:431`、`:771`、`:203`、`:206`），这些入口都不带交互名。`src/runtime/business_transaction.mbt:749`–`:818`：`entity_name`、`rows` 由调用方给，方法体对所写对象的检查只有逐行的 `self.controller.derived_guard.check_write`（`:757`），随后在业务事务 `self.tx` 上调 `insert_entity_rows_in_tx`（`:775`）。另有开头的 `assert_usable()`（`:754`），只判作用域是否仍可用。写集由调用方选定，按 P-1 口径 (a) 不透明。删除在 M-06 第 (4)–(6) 步。 |
| TR-104 | (i) | `BusinessTransactionScope::update_fact` | `src/runtime/business_transaction.mbt:821` | 直接含汇点；ERStorage::update_in_tx×3, trait dispatch×3, ERStorage::update_relation_by_id_in_tx×2, ERStorage::delete_in_tx×1 …(+2) | 本项关闭（处置：删除） | G1 成员，在设计 D-06 的删除清单上；满足 1 节 (viii)-1 的共用条件。本行：接收者只经 `Controller::run_in_business_transaction`、`StorageTransactionScope::run_in_business_transaction`、`BusinessTransactionScope::run_in_business_transaction` 与 `with_savepoint` 的回调参数取得（`src/runtime/pkg.generated.mbti:431`、`:771`、`:203`、`:206`），这些入口都不带交互名。`src/runtime/business_transaction.mbt:821`–`:905`：`entity_name`、`match_exp`、`patch` 由调用方给，方法体对所写对象的检查只有 `self.controller.derived_guard.check_write`（`:828`），随后在业务事务 `self.tx` 上调 `ERStorage::update_in_tx`（`:856`）。另有开头的 `assert_usable()`（`:827`），只判作用域是否仍可用。写集由调用方选定，按 P-1 口径 (a) 不透明。删除在 M-06 第 (4)–(6) 步。 |
| TR-105 | (i) | `BusinessTransactionScope::delete_fact` | `src/runtime/business_transaction.mbt:908` | 直接含汇点；trait dispatch×3, ERStorage::delete_in_tx×2, ERStorage::update_in_tx×2, ERStorage::update_relation_by_id_in_tx×2 …(+2) | 本项关闭（处置：删除） | G1 成员，在设计 D-06 的删除清单上；满足 1 节 (viii)-1 的共用条件。本行：接收者只经 `Controller::run_in_business_transaction`、`StorageTransactionScope::run_in_business_transaction`、`BusinessTransactionScope::run_in_business_transaction` 与 `with_savepoint` 的回调参数取得（`src/runtime/pkg.generated.mbti:431`、`:771`、`:203`、`:206`），这些入口都不带交互名。`src/runtime/business_transaction.mbt:908`–`:967`：`entity_name`、`match_exp` 由调用方给，方法体对所写对象的检查只有 `self.controller.derived_guard.check_delete`（`:914`），随后在业务事务 `self.tx` 上调 `ERStorage::delete_in_tx`（`:922`）。另有开头的 `assert_usable()`（`:913`），只判作用域是否仍可用。写集由调用方选定，按 P-1 口径 (a) 不透明。删除在 M-06 第 (4)–(6) 步。 |
| TR-106 | (i) | `BusinessTransactionScope::create_relation` | `src/runtime/business_transaction.mbt:970` | 直接含汇点；trait dispatch×3, ERStorage::update_in_tx×2, ERStorage::update_relation_by_id_in_tx×2, ERStorage::create_relation_in_tx×1 …(+4) | 本项关闭（处置：删除） | G1 成员，在设计 D-06 的删除清单上；满足 1 节 (viii)-1 的共用条件。本行：接收者只经 `Controller::run_in_business_transaction`、`StorageTransactionScope::run_in_business_transaction`、`BusinessTransactionScope::run_in_business_transaction` 与 `with_savepoint` 的回调参数取得（`src/runtime/pkg.generated.mbti:431`、`:771`、`:203`、`:206`），这些入口都不带交互名。`src/runtime/business_transaction.mbt:970`–`:1035`：`relation_name`、`source_id`、`target_id`、`properties` 由调用方给，方法体对所写对象的检查只有 `self.controller.derived_guard.check_relation_write`（`:978`），随后在业务事务 `self.tx` 上调 `insert_relation_link_in_tx`（`:992`）。另有开头的 `assert_usable()`（`:977`），只判作用域是否仍可用。写集由调用方选定，按 P-1 口径 (a) 不透明。删除在 M-06 第 (4)–(6) 步。 |
| TR-107 | (i) | `BusinessTransactionScope::update_relation` | `src/runtime/business_transaction.mbt:1038` | 直接含汇点；ERStorage::update_relation_by_id_in_tx×3, trait dispatch×3, ERStorage::update_in_tx×2, ERStorage::delete_in_tx×1 …(+2) | 本项关闭（处置：删除） | G1 成员，在设计 D-06 的删除清单上；满足 1 节 (viii)-1 的共用条件。本行：接收者只经 `Controller::run_in_business_transaction`、`StorageTransactionScope::run_in_business_transaction`、`BusinessTransactionScope::run_in_business_transaction` 与 `with_savepoint` 的回调参数取得（`src/runtime/pkg.generated.mbti:431`、`:771`、`:203`、`:206`），这些入口都不带交互名。`src/runtime/business_transaction.mbt:1038`–`:1101`：`relation_name`、`link_id`、`properties` 由调用方给，方法体对所写对象的检查只有 `self.controller.derived_guard.check_relation_write`（`:1045`），随后在业务事务 `self.tx` 上调 `ERStorage::update_relation_by_id_in_tx`（`:1059`）。另有开头的 `assert_usable()`（`:1044`），只判作用域是否仍可用。写集由调用方选定，按 P-1 口径 (a) 不透明。删除在 M-06 第 (4)–(6) 步。 |
| TR-108 | (i) | `BusinessTransactionScope::delete_relation` | `src/runtime/business_transaction.mbt:1104` | 直接含汇点；trait dispatch×3, ERStorage::delete_relation_in_tx×2, ERStorage::update_in_tx×2, ERStorage::update_relation_by_id_in_tx×2 …(+2) | 本项关闭（处置：删除） | G1 成员，在设计 D-06 的删除清单上；满足 1 节 (viii)-1 的共用条件。本行：接收者只经 `Controller::run_in_business_transaction`、`StorageTransactionScope::run_in_business_transaction`、`BusinessTransactionScope::run_in_business_transaction` 与 `with_savepoint` 的回调参数取得（`src/runtime/pkg.generated.mbti:431`、`:771`、`:203`、`:206`），这些入口都不带交互名。`src/runtime/business_transaction.mbt:1104`–`:1159`：`relation_name`、`source_id`、`target_id` 由调用方给，方法体对所写对象的检查只有 `self.controller.derived_guard.check_relation_delete`（`:1111`），随后在业务事务 `self.tx` 上调 `ERStorage::delete_relation_in_tx`（`:1119`）。另有开头的 `assert_usable()`（`:1110`），只判作用域是否仍可用。写集由调用方选定，按 P-1 口径 (a) 不透明。删除在 M-06 第 (4)–(6) 步。 |
| TR-109 | (i) | `StorageTransactionScope::create_fact` | `src/runtime/business_transaction.mbt:1435` | 直接含汇点；trait dispatch×3, ERStorage::update_in_tx×2, ERStorage::update_relation_by_id_in_tx×2, ERStorage::create_in_tx×1 …(+4) | 本项关闭（处置：删除） | G1 成员，在设计 D-06 的删除清单上；满足 1 节 (viii)-1 的共用条件。本行：接收者只经 `Controller::run_in_storage_transaction` 的回调参数取得（`src/runtime/pkg.generated.mbti:433`），该入口不带交互名。`src/runtime/business_transaction.mbt:1435`–`:1463`：`entity_name`、`data` 由调用方给，方法体对所写对象的检查只有 `self.controller.derived_guard.check_write`（`:1441`），随后在存储事务 `self.tx` 上调 `insert_entity_row_in_tx`（`:1445`）。另有开头的 `assert_active()`（`:1440`），只判存储事务是否仍在进行。写集由调用方选定，按 P-1 口径 (a) 不透明。删除在 M-06 第 (1) 步，`StorageTransactionScope` 与 `run_in_storage_transaction` 随之删除（P-3）。 |
| TR-110 | (i) | `StorageTransactionScope::create_facts_batch` | `src/runtime/business_transaction.mbt:1466` | 直接含汇点；trait dispatch×3, ERStorage::update_in_tx×2, ERStorage::update_relation_by_id_in_tx×2, ERStorage::create_batch_in_tx×1 …(+4) | 本项关闭（处置：删除） | G1 成员，在设计 D-06 的删除清单上；满足 1 节 (viii)-1 的共用条件。本行：接收者只经 `Controller::run_in_storage_transaction` 的回调参数取得（`src/runtime/pkg.generated.mbti:433`），该入口不带交互名。`src/runtime/business_transaction.mbt:1466`–`:1498`：`entity_name`、`rows` 由调用方给，方法体对所写对象的检查只有逐行的 `self.controller.derived_guard.check_write`（`:1473`），随后在存储事务 `self.tx` 上调 `insert_entity_rows_in_tx`（`:1478`）。另有开头的 `assert_active()`（`:1471`），只判存储事务是否仍在进行。写集由调用方选定，按 P-1 口径 (a) 不透明。删除在 M-06 第 (1) 步，`StorageTransactionScope` 与 `run_in_storage_transaction` 随之删除（P-3）。 |
| TR-111 | (i) | `Controller::run_in_business_transaction` | `src/runtime/business_transaction.mbt:1645` | 经调用；trait dispatch×8, ERStorage::delete_in_tx×4, ERStorage::update_in_tx×2, ERStorage::update_relation_by_id_in_tx×2 …(+3)；交出句柄：callback-param（src/runtime/pkg.generated.mbti:431） | 未归类 |  |
| TR-112 | (i) | `Controller::erase_subject` | `src/runtime/compliance.mbt:2279` | 经调用；trait dispatch×6, ERStorage::update_in_tx×3, ERStorage::update_relation_by_id_in_tx×3, ERStorage::delete_in_tx×2 …(+3) | 由声明驱动的框架写 | 裁定：第 32 圈，位置取自 de04ad1。（M-03 第 (4) 步 A 批；该提交的 `src/` 与 `49bba66` 相同，命令输出见 `evidence/cycle-32/premises.txt`）本行是入口行（契约 1 C 类「前提随结论」）：经别的人口行做的写归那些行，下面只按编号引用，不陈述它们的归类，也不作本行的前提。方法体 `src/runtime/compliance.mbt:2285`–`:2343`：主体种类或 id 为空即报错；否则在框架可重试事务里（`:2314`）调私有的 `erase_subject_in_tx`（`:2319`；定义 `:1305` 起），提交后回收被擦除行引用的大对象（`:2336`；`reclaim_committed_external_blobs` 在 `:1285` 调 `ExternalBlobStore::delete`，汇点 S5），再以脱敏后的事件调 `after_commit`（`:2340`）。本行自己的写（premises.txt 第 (5)(10) 节）都在 `erase_subject_in_tx` 里，被写的行按选法分三种：(a) schema 为该主体种类声明的 `@pii` 绑定（`plan.pii_bindings_for_subject`，`:1336`）所在的实体与关系中主体匹配的行，按模式 `Erase` 删除、`Pseudonymize(token)` 改写绑定列（分支在 `:1480`、`:1822`、`:1933`）：关系的连接（`:1837`–`:1838` SW-029，`:1888`–`:1889` SW-039）与实体行（`:2044`–`:2045` SW-027，`:2098`–`:2099` SW-036）；(b) 交互事件行：在内建的 `_InteractionEvent_` 与 schema 中各交互声明的 `event_entity_name` 这些事件实体里（`:1532`–`:1537`），`user_id` 等于主体 id、或 `payload_json`、`result_ids_json` 以带边界的记号含主体 id 的行（`:1547`–`:1600`，`text_mentions_subject_id` 在 `:617`），不论主体种类、也不论该事件实体有无 `@pii` 列，两种模式都删除（`:1725`–`:1738`，经同一处 `:2044` 的 SW-027），正在派发的那一行除外；其中 `_InteractionEvent_` 里没有匹配 `@pii` 列的行，删除不进入传播（`:1975`–`:1978`、`:2024`–`:2030`），其余随事实变更传播；(c) 框架表 `_DispatchIdempotency_` 中幂等键、结果或上下文以同样的记号含主体 id 或 (b) 中被删事件 id 的行（`:2196`–`:2236`，候选由 `find_dispatch_idempotency_candidates_in_tx` 在 `:2201` 读出），删除（`:2237`–`:2238`，SW-026），当前派发自己的键除外。核对（premises.txt 第 (8) 节）：附录 A 中所在声明为 `erase_subject_in_tx` 的 5 个与 `reclaim_committed_external_blobs` 的 1 个调用点，在本树上就是上面所引的 `:1837`、`:1888`、`:2044`、`:2098`、`:2237` 与 `:1285`，没有别的；`after_commit`（`:2340`）是 `RuntimeHook` 的方法，只收到操作名与事件数组（`src/runtime/pkg.generated.mbti:909`），不是人口行。经别的人口行做的写：调度器传播（`src/runtime/compliance.mbt:2177`，TR-167）；第一阶段钩子与其后的传播（`:2186`，HX-074）；`PiiErasureHook`（`:2256`，HX-071、HX-072）；`RuntimeHook::before_commit`（`:2262`，HX-075）。所凭的声明：schema 的 `@pii` 注解（主体种类、主体键路径与列）、实体与关系的定义、各交互声明的事件实体；另有框架表 `_DispatchIdempotency_`。写集：附录 F SW-027、SW-029、SW-036、SW-039、SW-026 各行点名的记录与「由声明决定」的全部对象，加上提交后对被引用载荷的删除（S5）。调用方选定的是主体种类、主体 id 与模式（含假名记号）。在 (a) 里，被写的实体、关系与列由该主体种类的 `@pii` 声明决定；在 (b)(c) 里，被写的是 schema 声明的事件实体与框架表，变更种类是删除；被写的记录由调用方给的主体 id 选出，(b)(c) 的选法是上述记号匹配，不受主体种类与 `@pii` 声明限制。实体、关系、列与变更种类都由声明与框架静态确定，取值来自调用方，按 P-1 口径 (a) 成立；D-11 (iv)、D-13 (iv) 管计算的属主与输出，本行不以它们的修复为前提。不带前提。与暂定类别（规则 C7）相同。 |
| TR-113 | (i) | `ActionWriteContext::create_fact` | `src/runtime/controller.mbt:500` | 直接含汇点；ERStorage::create_in_tx×1, insert_entity_row_in_tx×1 | 交互之内的写（属第 2、3 项） | 本行（M-03 第 (4) 步首批校准，第 30 圈；本段的位置取自裁定提交，其 `src/` 与 `7a7b9b8` 相同，见 `evidence/cycle-30/premises.txt` 开头）：与已锁定的 TR-115（`ActionWriteContext::update_fact`，第 5 节校准行）同一接收者、同一途径。`ActionWriteContext` 只有私有字段（`src/runtime/pkg.generated.mbti:72`–`:73`，`src/runtime/controller.mbt:469`–`:485`），模块之外造不出；全仓唯一的构造点是 `src/runtime/controller.mbt:3422`（premises.txt 第 (5) 节），在私有的 `execute_dispatch_attempt_in_tx_inner`（`:3209` 起）里，只在非 `Get` 交互且 `self.action_handlers` 里有该交互名的处理器时（`:3419`–`:3421`）构造并交给处理器。处理器只经 HX-056 `Controller::register_action`（`src/runtime/pkg.generated.mbti:411`；`Get` 交互被拒，`src/runtime/controller.mbt:1223`–`:1238`）注册。这个私有函数只经私有的 `execute_dispatch_attempt_in_tx`（`:3172`、`:3190`）调用，后者的非测试调用点有两处（premises.txt 第 (5) 节）：`Controller` 的派发路（`:3971`，在 `dispatch_with_post_commit_depth` 内），先在 schema 里查交互、查不到报 `UnknownInteraction`（`:3875`–`:3878`），经内部可见性闸与载荷校验（`:3879`、`:3880`）；业务事务作用域的派发（`src/runtime/business_transaction.mbt:413`，在 TR-101 `BusinessTransactionScope::dispatch` 内），同样先查交互（`:312`–`:316`），经可见性闸与载荷校验（`:317`、`:318`）。两处传入的都是查到的声明交互。方法体 `src/runtime/controller.mbt:500`–`:527`：收集该实体字段里的密值（`:505`–`:513`），调 `derived_guard.check_action_create`（`:514`–`:518`；守卫在 `src/runtime/protocol.mbt:1904`–`:1938`，非 `Protected` 交互按 `check_write` 拒派生字段，`Protected` 交互只多放行登记的共有属性守卫列），然后在派发事务 `self.tx` 上调 `insert_entity_row_in_tx`（`src/runtime/controller.mbt:519`–`:526`），事件追加进派发的事件数组。写集（附录 F `insert_entity_row_in_tx` 一行与它所引的 `ERStorage::create_in_tx` 一行）：处理器给的实体里的一行新行；K12 声明的新行列（时钟默认列、状态机的初始状态与版本列）；K4 字段里的外键属性建出的关系连接；K5 `ExternalBlobRef` 列的载荷；K6 内核的 id 序列。写哪个实体、哪些字段由处理器选定；形态不在本项改动，交互的写集与决策钩子分给第 2、3 项（P-14 (i)，设计说明第 8 节）。不带前提。与暂定类别（规则 C2）相同。 |
| TR-114 | (i) | `ActionWriteContext::create_facts_batch` | `src/runtime/controller.mbt:533` | 直接含汇点；ERStorage::create_batch_in_tx×1, insert_entity_rows_in_tx×1 | 交互之内的写（属第 2、3 项） | 裁定：第 32 圈，位置取自 de04ad1。（M-03 第 (4) 步 A 批；该提交的 `src/` 与 `49bba66` 相同，命令输出见 `evidence/cycle-32/premises.txt`）共用条件（premises.txt 第 (1) 节）：接收者 `ActionWriteContext` 只有私有字段（`src/runtime/pkg.generated.mbti:72`–`:73`；`src/runtime/controller.mbt:469`–`:485`，15 个字段都是 `priv`），全仓唯一的构造点是 `src/runtime/controller.mbt:3422`，在私有的 `execute_dispatch_attempt_in_tx_inner`（`:3209` 起）里，只在非 `Get` 交互且 `self.action_handlers` 里有该交互名的处理器时（`:3419`–`:3421`）构造，交给该处理器（`:3439`）。处理器只经 HX-056 `Controller::register_action`（`src/runtime/pkg.generated.mbti:411`）按交互名注册（`src/runtime/controller.mbt:1237`）。这个私有函数只经私有的 `execute_dispatch_attempt_in_tx`（`:3172`、`:3190`）调用，后者的非测试调用点有两处：TR-131 的派发路（`:3971`）与 TR-101 业务事务作用域的派发（`src/runtime/business_transaction.mbt:413`），两处传入的都是在 schema 里查到的声明交互。所以本组各方法只由某个声明交互的处理器、在该交互的派发事务 `self.tx` 上调用，与已锁定的 TR-113、TR-115 同一接收者、同一途径。本行（premises.txt 第 (2) 节本行一条）：方法体 `src/runtime/controller.mbt:533`–`:562`，先调 `derived_guard.check_action_create`（`:548`），再在派发事务上调 `insert_entity_rows_in_tx`（`:554`），并把派发的事件数组 `self.events` 传给它（`:559`），写出的事件随派发进入传播。写集：附录 F `insert_entity_rows_in_tx`（同 `ERStorage::create_batch_in_tx`，SW-018） 一行「由声明决定」的全部对象。写哪个实体或关系、哪些记录与字段由处理器选定；形态不在本项改动，交互的写集与决策钩子分给第 2、3 项（P-14 (i)，设计说明第 8 节）。TR-114、TR-116–TR-119 五行是孪生行：依据只在符号、`文件:行` 与第 (2) 节同一条命令给出的守卫、写调用及其附录 F 行上不同，合计 1 个判断。不带前提。与暂定类别（规则 C2）相同。 |
| TR-115 | (i) | `ActionWriteContext::update_fact` | `src/runtime/controller.mbt:565` | 直接含汇点；ERStorage::update_in_tx×1 | 交互之内的写（属第 2、3 项） | `src/runtime/controller.mbt:565`：只在处理器里拿得到——`ActionWriteContext` 没有公开构造函数，只经 `Controller::register_action` 注册的处理器在 `Controller::dispatch` 的事务内收到（`src/runtime/pkg.generated.mbti:410`）。形态不在本项改动（P-14 (i)，设计说明第 8 节把交互写集与决策钩子分给第 2、3 项）。 |
| TR-116 | (i) | `ActionWriteContext::delete_fact` | `src/runtime/controller.mbt:621` | 直接含汇点；ERStorage::delete_in_tx×1 | 交互之内的写（属第 2、3 项） | 裁定：第 32 圈，位置取自 de04ad1。（M-03 第 (4) 步 A 批；该提交的 `src/` 与 `49bba66` 相同，命令输出见 `evidence/cycle-32/premises.txt`）共用条件（premises.txt 第 (1) 节）：接收者 `ActionWriteContext` 只有私有字段（`src/runtime/pkg.generated.mbti:72`–`:73`；`src/runtime/controller.mbt:469`–`:485`，15 个字段都是 `priv`），全仓唯一的构造点是 `src/runtime/controller.mbt:3422`，在私有的 `execute_dispatch_attempt_in_tx_inner`（`:3209` 起）里，只在非 `Get` 交互且 `self.action_handlers` 里有该交互名的处理器时（`:3419`–`:3421`）构造，交给该处理器（`:3439`）。处理器只经 HX-056 `Controller::register_action`（`src/runtime/pkg.generated.mbti:411`）按交互名注册（`src/runtime/controller.mbt:1237`）。这个私有函数只经私有的 `execute_dispatch_attempt_in_tx`（`:3172`、`:3190`）调用，后者的非测试调用点有两处：TR-131 的派发路（`:3971`）与 TR-101 业务事务作用域的派发（`src/runtime/business_transaction.mbt:413`），两处传入的都是在 schema 里查到的声明交互。所以本组各方法只由某个声明交互的处理器、在该交互的派发事务 `self.tx` 上调用，与已锁定的 TR-113、TR-115 同一接收者、同一途径。本行（premises.txt 第 (2) 节本行一条）：方法体 `src/runtime/controller.mbt:622`–`:645`，先调 `derived_guard.check_delete`（`:627`），再在派发事务上调 `ERStorage::delete_in_tx`（`:629`），并把派发的事件数组 `self.events` 传给它（`:634`），写出的事件随派发进入传播。写集：附录 F SW-027 `ERStorage::delete_in_tx` 一行「由声明决定」的全部对象。写哪个实体或关系、哪些记录与字段由处理器选定；形态不在本项改动，交互的写集与决策钩子分给第 2、3 项（P-14 (i)，设计说明第 8 节）。TR-114、TR-116–TR-119 五行是孪生行：依据只在符号、`文件:行` 与第 (2) 节同一条命令给出的守卫、写调用及其附录 F 行上不同，合计 1 个判断。不带前提。与暂定类别（规则 C2）相同。 |
| TR-117 | (i) | `ActionWriteContext::create_relation` | `src/runtime/controller.mbt:646` | 直接含汇点；ERStorage::create_relation_in_tx×1, insert_relation_link_in_tx×1 | 交互之内的写（属第 2、3 项） | 裁定：第 32 圈，位置取自 de04ad1。（M-03 第 (4) 步 A 批；该提交的 `src/` 与 `49bba66` 相同，命令输出见 `evidence/cycle-32/premises.txt`）共用条件（premises.txt 第 (1) 节）：接收者 `ActionWriteContext` 只有私有字段（`src/runtime/pkg.generated.mbti:72`–`:73`；`src/runtime/controller.mbt:469`–`:485`，15 个字段都是 `priv`），全仓唯一的构造点是 `src/runtime/controller.mbt:3422`，在私有的 `execute_dispatch_attempt_in_tx_inner`（`:3209` 起）里，只在非 `Get` 交互且 `self.action_handlers` 里有该交互名的处理器时（`:3419`–`:3421`）构造，交给该处理器（`:3439`）。处理器只经 HX-056 `Controller::register_action`（`src/runtime/pkg.generated.mbti:411`）按交互名注册（`src/runtime/controller.mbt:1237`）。这个私有函数只经私有的 `execute_dispatch_attempt_in_tx`（`:3172`、`:3190`）调用，后者的非测试调用点有两处：TR-131 的派发路（`:3971`）与 TR-101 业务事务作用域的派发（`src/runtime/business_transaction.mbt:413`），两处传入的都是在 schema 里查到的声明交互。所以本组各方法只由某个声明交互的处理器、在该交互的派发事务 `self.tx` 上调用，与已锁定的 TR-113、TR-115 同一接收者、同一途径。本行（premises.txt 第 (2) 节本行一条）：方法体 `src/runtime/controller.mbt:648`–`:675`，先调 `derived_guard.check_relation_write`（`:664`），再在派发事务上调 `insert_relation_link_in_tx`（`:665`），并把派发的事件数组 `self.events` 传给它（`:672`），写出的事件随派发进入传播。写集：附录 F `insert_relation_link_in_tx`（同 `ERStorage::create_relation_in_tx`，SW-021） 一行「由声明决定」的全部对象。写哪个实体或关系、哪些记录与字段由处理器选定；形态不在本项改动，交互的写集与决策钩子分给第 2、3 项（P-14 (i)，设计说明第 8 节）。TR-114、TR-116–TR-119 五行是孪生行：依据只在符号、`文件:行` 与第 (2) 节同一条命令给出的守卫、写调用及其附录 F 行上不同，合计 1 个判断。不带前提。与暂定类别（规则 C2）相同。 |
| TR-118 | (i) | `ActionWriteContext::update_relation` | `src/runtime/controller.mbt:676` | 直接含汇点；ERStorage::update_relation_by_id_in_tx×1 | 交互之内的写（属第 2、3 项） | 裁定：第 32 圈，位置取自 de04ad1。（M-03 第 (4) 步 A 批；该提交的 `src/` 与 `49bba66` 相同，命令输出见 `evidence/cycle-32/premises.txt`）共用条件（premises.txt 第 (1) 节）：接收者 `ActionWriteContext` 只有私有字段（`src/runtime/pkg.generated.mbti:72`–`:73`；`src/runtime/controller.mbt:469`–`:485`，15 个字段都是 `priv`），全仓唯一的构造点是 `src/runtime/controller.mbt:3422`，在私有的 `execute_dispatch_attempt_in_tx_inner`（`:3209` 起）里，只在非 `Get` 交互且 `self.action_handlers` 里有该交互名的处理器时（`:3419`–`:3421`）构造，交给该处理器（`:3439`）。处理器只经 HX-056 `Controller::register_action`（`src/runtime/pkg.generated.mbti:411`）按交互名注册（`src/runtime/controller.mbt:1237`）。这个私有函数只经私有的 `execute_dispatch_attempt_in_tx`（`:3172`、`:3190`）调用，后者的非测试调用点有两处：TR-131 的派发路（`:3971`）与 TR-101 业务事务作用域的派发（`src/runtime/business_transaction.mbt:413`），两处传入的都是在 schema 里查到的声明交互。所以本组各方法只由某个声明交互的处理器、在该交互的派发事务 `self.tx` 上调用，与已锁定的 TR-113、TR-115 同一接收者、同一途径。本行（premises.txt 第 (2) 节本行一条）：方法体 `src/runtime/controller.mbt:678`–`:704`，先调 `derived_guard.check_relation_write`（`:693`），再在派发事务上调 `ERStorage::update_relation_by_id_in_tx`（`:694`），并把派发的事件数组 `self.events` 传给它（`:700`），写出的事件随派发进入传播。写集：附录 F SW-039 `ERStorage::update_relation_by_id_in_tx` 一行「由声明决定」的全部对象。写哪个实体或关系、哪些记录与字段由处理器选定；形态不在本项改动，交互的写集与决策钩子分给第 2、3 项（P-14 (i)，设计说明第 8 节）。TR-114、TR-116–TR-119 五行是孪生行：依据只在符号、`文件:行` 与第 (2) 节同一条命令给出的守卫、写调用及其附录 F 行上不同，合计 1 个判断。不带前提。与暂定类别（规则 C2）相同。 |
| TR-119 | (i) | `ActionWriteContext::delete_relation` | `src/runtime/controller.mbt:704` | 直接含汇点；ERStorage::delete_relation_in_tx×1 | 交互之内的写（属第 2、3 项） | 裁定：第 32 圈，位置取自 de04ad1。（M-03 第 (4) 步 A 批；该提交的 `src/` 与 `49bba66` 相同，命令输出见 `evidence/cycle-32/premises.txt`）共用条件（premises.txt 第 (1) 节）：接收者 `ActionWriteContext` 只有私有字段（`src/runtime/pkg.generated.mbti:72`–`:73`；`src/runtime/controller.mbt:469`–`:485`，15 个字段都是 `priv`），全仓唯一的构造点是 `src/runtime/controller.mbt:3422`，在私有的 `execute_dispatch_attempt_in_tx_inner`（`:3209` 起）里，只在非 `Get` 交互且 `self.action_handlers` 里有该交互名的处理器时（`:3419`–`:3421`）构造，交给该处理器（`:3439`）。处理器只经 HX-056 `Controller::register_action`（`src/runtime/pkg.generated.mbti:411`）按交互名注册（`src/runtime/controller.mbt:1237`）。这个私有函数只经私有的 `execute_dispatch_attempt_in_tx`（`:3172`、`:3190`）调用，后者的非测试调用点有两处：TR-131 的派发路（`:3971`）与 TR-101 业务事务作用域的派发（`src/runtime/business_transaction.mbt:413`），两处传入的都是在 schema 里查到的声明交互。所以本组各方法只由某个声明交互的处理器、在该交互的派发事务 `self.tx` 上调用，与已锁定的 TR-113、TR-115 同一接收者、同一途径。本行（premises.txt 第 (2) 节本行一条）：方法体 `src/runtime/controller.mbt:707`–`:724`，先调 `derived_guard.check_relation_delete`（`:713`），再在派发事务上调 `ERStorage::delete_relation_in_tx`（`:714`），并把派发的事件数组 `self.events` 传给它（`:720`），写出的事件随派发进入传播。写集：附录 F SW-029 `ERStorage::delete_relation_in_tx` 一行「由声明决定」的全部对象。写哪个实体或关系、哪些记录与字段由处理器选定；形态不在本项改动，交互的写集与决策钩子分给第 2、3 项（P-14 (i)，设计说明第 8 节）。TR-114、TR-116–TR-119 五行是孪生行：依据只在符号、`文件:行` 与第 (2) 节同一条命令给出的守卫、写调用及其附录 F 行上不同，合计 1 个判断。不带前提。与暂定类别（规则 C2）相同。 |
| TR-120 | (i) | `ActionWriteContext::atomic_increment` | `src/runtime/controller.mbt:911` | 直接含汇点；ERStorage::atomic_increment_in_tx×1 | 交互之内的写（属第 2、3 项） | 裁定：第 32 圈，位置取自 de04ad1。（M-03 第 (4) 步 A 批；该提交的 `src/` 与 `49bba66` 相同，命令输出见 `evidence/cycle-32/premises.txt`）共用条件（premises.txt 第 (1) 节）：接收者 `ActionWriteContext` 只有私有字段（`src/runtime/pkg.generated.mbti:72`–`:73`；`src/runtime/controller.mbt:469`–`:485`，15 个字段都是 `priv`），全仓唯一的构造点是 `src/runtime/controller.mbt:3422`，在私有的 `execute_dispatch_attempt_in_tx_inner`（`:3209` 起）里，只在非 `Get` 交互且 `self.action_handlers` 里有该交互名的处理器时（`:3419`–`:3421`）构造，交给该处理器（`:3439`）。处理器只经 HX-056 `Controller::register_action`（`src/runtime/pkg.generated.mbti:411`）按交互名注册（`src/runtime/controller.mbt:1237`）。这个私有函数只经私有的 `execute_dispatch_attempt_in_tx`（`:3172`、`:3190`）调用，后者的非测试调用点有两处：TR-131 的派发路（`:3971`）与 TR-101 业务事务作用域的派发（`src/runtime/business_transaction.mbt:413`），两处传入的都是在 schema 里查到的声明交互。所以本组各方法只由某个声明交互的处理器、在该交互的派发事务 `self.tx` 上调用，与已锁定的 TR-113、TR-115 同一接收者、同一途径。本行（premises.txt 第 (2) 节本行一条：guard=NONE、events=NONE）：方法体 `src/runtime/controller.mbt:915`–`:942` 不调派生字段守卫，也不把事件追加进派发的事件数组：先调 `pre_read_tx_baseline_if_needed`（`:920`），再在派发事务上调 `ERStorage::atomic_increment_in_tx`（`:927`），之后调 `record_tx_baseline_after_atomic`（`:935`）。写集：附录 F SW-010 一行「由声明决定」的全部对象；目标（`RecordField` 的实体、记录 id 与数值列，或 `GlobalKey` 的键）与增量由处理器选定。两处缺陷已在基线复现，按 P-9 在台账记 open、修复归第 2 项：不经派生字段守卫（评审账本 OOS-08，`docs/write-surface-closure/write-surface-closure-review.md` 第 21 行；台账 `docs/escaped-defects/2026-12-20-action-context-atomic-writes-skip-derived-guard.md`）；提交后不驱动读取目标的下游计算（OOS-10，同一账本第 31 行；台账 `docs/escaped-defects/2026-12-20-action-context-atomic-writes-skip-downstream-propagation.md`）。缺陷不改变类别：写入口仍是声明交互的处理器，修复的位置在第 2 项。写哪个实体或关系、哪些记录与字段由处理器选定；形态不在本项改动，交互的写集与决策钩子分给第 2、3 项（P-14 (i)，设计说明第 8 节）。不带前提。与暂定类别（规则 C2）相同。 |
| TR-121 | (i) | `ActionWriteContext::atomic_compare_and_set` | `src/runtime/controller.mbt:937` | 直接含汇点；ERStorage::atomic_compare_and_set_in_tx×1 | 交互之内的写（属第 2、3 项） | 裁定：第 32 圈，位置取自 de04ad1。（M-03 第 (4) 步 A 批；该提交的 `src/` 与 `49bba66` 相同，命令输出见 `evidence/cycle-32/premises.txt`）共用条件（premises.txt 第 (1) 节）：接收者 `ActionWriteContext` 只有私有字段（`src/runtime/pkg.generated.mbti:72`–`:73`；`src/runtime/controller.mbt:469`–`:485`，15 个字段都是 `priv`），全仓唯一的构造点是 `src/runtime/controller.mbt:3422`，在私有的 `execute_dispatch_attempt_in_tx_inner`（`:3209` 起）里，只在非 `Get` 交互且 `self.action_handlers` 里有该交互名的处理器时（`:3419`–`:3421`）构造，交给该处理器（`:3439`）。处理器只经 HX-056 `Controller::register_action`（`src/runtime/pkg.generated.mbti:411`）按交互名注册（`src/runtime/controller.mbt:1237`）。这个私有函数只经私有的 `execute_dispatch_attempt_in_tx`（`:3172`、`:3190`）调用，后者的非测试调用点有两处：TR-131 的派发路（`:3971`）与 TR-101 业务事务作用域的派发（`src/runtime/business_transaction.mbt:413`），两处传入的都是在 schema 里查到的声明交互。所以本组各方法只由某个声明交互的处理器、在该交互的派发事务 `self.tx` 上调用，与已锁定的 TR-113、TR-115 同一接收者、同一途径。本行（premises.txt 第 (2) 节本行一条：guard=NONE、events=NONE）：方法体 `src/runtime/controller.mbt:946`–`:980` 不调派生字段守卫，也不把事件追加进派发的事件数组：先调 `pre_read_tx_baseline_if_needed`（`:953`），再在派发事务上调 `ERStorage::atomic_compare_and_set_in_tx`（`:960`），成功时（`:971`）调 `record_tx_baseline_after_atomic`（`:972`）。写集：附录 F SW-004 一行「由声明决定」的全部对象；目标（`RecordField` 的实体、记录 id 与列，或 `GlobalKey` 的键）、期望值与新值由处理器选定。其中 `RecordField` 一路的列校验只排除 id、判别列与 identity 列，外键放在该实体上的关系的外键列能过，即可经本行改写关系的连接（K4，评审账本 N-25，`docs/write-surface-closure/write-surface-closure-review.md` 第 48 行；附录 F SW-004「除点名记录之外还写的对象」一栏）。两处缺陷已在基线复现，按 P-9 在台账记 open、修复归第 2 项：不经派生字段守卫（评审账本 OOS-08，`docs/write-surface-closure/write-surface-closure-review.md` 第 21 行；台账 `docs/escaped-defects/2026-12-20-action-context-atomic-writes-skip-derived-guard.md`）；提交后不驱动读取目标的下游计算（OOS-10，同一账本第 31 行；台账 `docs/escaped-defects/2026-12-20-action-context-atomic-writes-skip-downstream-propagation.md`）。缺陷不改变类别：写入口仍是声明交互的处理器，修复的位置在第 2 项。写哪个实体或关系、哪些记录与字段由处理器选定；形态不在本项改动，交互的写集与决策钩子分给第 2、3 项（P-14 (i)，设计说明第 8 节）。不带前提。与暂定类别（规则 C2）相同。 |
| TR-122 | (i) | `Controller::notify_pii_erasure_hooks_with_context_in_tx` | `src/runtime/controller.mbt:1427` | 经 trait 派发；trait dispatch×1 | 未归类 |  |
| TR-123 | (i) | `Controller::notify_pii_erasure_hooks_in_tx` | `src/runtime/controller.mbt:1442` | 经调用；trait dispatch×1 | 未归类 |  |
| TR-124 | (i) | `Controller::propagate_mutations_in_tx` | `src/runtime/controller.mbt:1548` | 经 trait 派发；trait dispatch×4, ERStorage::update_in_tx×2, ERStorage::update_relation_by_id_in_tx×2, ERStorage::delete_in_tx×1 …(+2) | 未归类 |  |
| TR-125 | (i) | `Controller::propagate_mutations_with_phase1_in_tx` | `src/runtime/controller.mbt:1590` | 经 trait 派发；trait dispatch×4, ERStorage::update_in_tx×2, ERStorage::update_relation_by_id_in_tx×2, ERStorage::delete_in_tx×1 …(+2) | 未归类 |  |
| TR-126 | (i) | `Controller::notify_before_commit_in_tx` | `src/runtime/controller.mbt:1688` | 经 trait 派发；trait dispatch×1 | 未归类 |  |
| TR-127 | (i) | `Controller::recompute_time_dependent` | `src/runtime/controller.mbt:1720` | 经 trait 派发；trait dispatch×4, ERStorage::update_in_tx×2, ERStorage::update_relation_by_id_in_tx×2, ERStorage::delete_in_tx×1 …(+2) | 未归类 |  |
| TR-128 | (i) | `Controller::setup_with_mode` | `src/runtime/controller.mbt:2043` | 经 trait 派发；trait dispatch×3, ERStorage::update_in_tx×2, ERStorage::update_relation_by_id_in_tx×2, ERStorage::delete_in_tx×1 …(+2) | 由声明驱动的框架写 | 裁定：第 32 圈，位置取自 de04ad1。（M-03 第 (4) 步 A 批；该提交的 `src/` 与 `49bba66` 相同，命令输出见 `evidence/cycle-32/premises.txt`）本行是入口行（契约 1 C 类「前提随结论」）：经别的人口行做的写归那些行，下面只按编号引用，不陈述它们的归类，也不作本行的前提。方法体 `src/runtime/controller.mbt:2079`–`:2127`（premises.txt 第 (6) 节）：没有设置钩子时 `Attach` 模式跳过初始化（`:2086`）；有设置钩子时依次调 `before_setup`（`:2091`，HX-078），按返回值整体返回或跳过初始化（`:2092`–`:2093`）。不跳过时调 `ERStorage::setup`（`:2101`，SN-007），调已注册钩子的 `on_setup`（`:2105` HX-073，`:2108` HX-062），在框架事务里（`:2112`）调 `Scheduler::initialize_all_with_async_hooks`（`:2113`，TR-165）为调度器的每个 handle 写初值；最后调设置钩子的 `after_setup`（`:2125`，HX-079）。本行的写都经上述人口行做：建表、约束与索引由 SN-007 按 schema 声明静态确定，不写行；初值由 TR-165 与计算族的行在 M-04 末裁定，与已锁定的 TR-001、TR-164 的处理相同；钩子的写由 HX-062、HX-073、HX-078、HX-079 与实现它们的行裁定。调用方给的只有模式与是否忽略不支持的索引方法，本行自身不选定任何写的对象。所凭的声明：schema 的实体、关系、属性、约束与索引；计算绑定（经 TR-165）。写集：本行自身不调附录 F 的任何一行；经 TR-165 的写集按计算族各行（TR-150–TR-162）依据中按附录 F 写的写集一句。与已锁定的 TR-001 的依据一致：TR-001 按本行与 TR-129 的方法体写出的四种写，与上面逐条相同。不带前提。与暂定类别（规则 C7）相同。 |
| TR-129 | (i) | `Controller::setup` | `src/runtime/controller.mbt:2097` | 经 trait 派发；trait dispatch×4, ERStorage::update_in_tx×2, ERStorage::update_relation_by_id_in_tx×2, ERStorage::delete_in_tx×1 …(+2) | 由声明驱动的框架写 | 裁定：第 32 圈，位置取自 de04ad1。（M-03 第 (4) 步 A 批；该提交的 `src/` 与 `49bba66` 相同，命令输出见 `evidence/cycle-32/premises.txt`）本行是入口行（契约 1 C 类「前提随结论」）：经别的人口行做的写归那些行，下面只按编号引用，不陈述它们的归类，也不作本行的前提。方法体 `src/runtime/controller.mbt:2133`–`:2160`（premises.txt 第 (6) 节）：有设置钩子时转给 TR-128（`:2135`–`:2136`）；否则调 `ERStorage::setup`（`:2138`，SN-007），调已注册钩子的 `on_setup`（`:2142` HX-073，`:2145` HX-062），在框架事务里（`:2149`）调 `Scheduler::initialize_all_with_async_hooks`（`:2150`，TR-165），与 TR-128 不跳过初始化的分支相同。本行的写都经上述人口行做：SN-007 按 schema 声明建表，不写行；初值由 TR-165 与计算族的行在 M-04 末裁定，与已锁定的 TR-001、TR-164 的处理相同；钩子的写由 HX-062、HX-073 与实现它们的行裁定。调用方不给任何参数，本行自身不选定任何写的对象。所凭的声明：schema 的实体、关系、属性、约束与索引；计算绑定（经 TR-165）。写集：本行自身不调附录 F 的任何一行；经 TR-165 的写集按计算族各行（TR-150–TR-162）依据中按附录 F 写的写集一句。与已锁定的 TR-001 的依据一致。不带前提。与暂定类别（规则 C7）相同。 |
| TR-130 | (i) | `Controller::dispatch_internal` | `src/runtime/controller.mbt:3773` | 经调用；trait dispatch×10, ERStorage::delete_in_tx×5, ERStorage::update_in_tx×4, ERStorage::update_relation_by_id_in_tx×3 …(+8) | 交互之内的写（属第 2、3 项） | 裁定：第 32 圈，位置取自 de04ad1。（M-03 第 (4) 步 A 批；该提交的 `src/` 与 `49bba66` 相同，命令输出见 `evidence/cycle-32/premises.txt`）本行是转发行（契约 1 C 类「转发行」，复评 c23）：方法体 `src/runtime/controller.mbt:3814`–`:3828` 只调 TR-131 `Controller::dispatch`（`:3823`–`:3827`），把调用方给的 `InternalDispatchCredential` 放进派发选项（`options.with_internal_credential(credential)`，`:3826`），自身没有别的写（premises.txt 第 (3) 节）。凭据只在 TR-131 路上的内部可见性闸（`:3879`）起作用，不改变所写的对象。归类引 TR-131 的归类：交互之内的写；裁定步取两者中较晚的，两者都在 M-03 末。不带前提。与暂定类别（规则 C2）相同。 |
| TR-131 | (i) | `Controller::dispatch` | `src/runtime/controller.mbt:3806` | 经调用；trait dispatch×10, ERStorage::delete_in_tx×5, ERStorage::update_in_tx×4, ERStorage::update_relation_by_id_in_tx×3 …(+8) | 交互之内的写（属第 2、3 项） | 裁定：第 32 圈，位置取自 de04ad1。（M-03 第 (4) 步 A 批；该提交的 `src/` 与 `49bba66` 相同，命令输出见 `evidence/cycle-32/premises.txt`）本行是入口行（契约 1 C 类「前提随结论」）：经别的人口行做的写归那些行，下面只按编号引用，不陈述它们的归类，也不作本行的前提。方法体 `src/runtime/controller.mbt:3847`–`:3859` 只以深度 0 调私有的 `dispatch_with_post_commit_depth`（`:3853`–`:3858`）。后者（`:3862` 起）按名字在 schema 里查交互、查不到报 `UnknownInteraction`（`:3875`–`:3878`），经内部可见性闸与载荷校验（`:3879`、`:3880`）；`ReadOnlyQuery` 计划的交互走只读路（`:3889` 起，不开写事务），其余按 `dispatch_static_isolation`（`:3779` 起）与计划给出的隔离级，在框架可重试事务里执行 `execute_dispatch_attempt_in_tx`（`:3971`）。本行自己的写都在这一个派发事务里（premises.txt 第 (3) 节）：(1) 幂等键的认领与结算（`:3287`–`:3288`、`:3725`–`:3726`；附录 F SW-011、SW-031，框架表 `_DispatchIdempotency_` 中该键的一行）；(2) 准入（快照 `:3334`，条件不成立报 `AdmissionDenied`，`:3359`–`:3363`）之后，在该交互声明的事件实体 `interaction.event_entity_name` 上插入一行事件（`:3394`–`:3397`；附录 F `insert_entity_row_in_tx`）；载荷项按 `ExternalBlobRef` 声明超限时先写入大对象存储（`:3377` 调 `serialize_interaction_payload_json`，其中的 `store.put` 在 `:2902`、`:2914`、`:2926`，汇点 S5；开了遥测时，只读路与提交后的遥测也调它，`:3914`、`:4036`）；(3) 事件行的 `result_ids_json` 列（`:3633`–`:3638`；附录 F SW-036，只在事件实体有这一列时）；(4) 尾段的主体擦除（`:3509` 起，私有的 `erase_subject_in_tx` 在 `:3555`）：主体取自该交互声明的 `auto_erase_subject`，或处理器经 `ActionWriteContext::schedule_erase_subject`（`src/runtime/pkg.generated.mbti:96`）排入的请求，所写的记录与列由 schema 的 `@pii` 声明决定（与 TR-112 同一私有函数）。经别的人口行做的写：处理器经 `ActionWriteContext` 的写（TR-113–TR-121；处理器由 HX-056 注册）；调度器传播（`src/runtime/controller.mbt:3463`，TR-167）；第一阶段钩子与其后的传播（`:3486`，HX-074）；`RuntimeHook::before_commit`（`:3755`，HX-075）；事务内审计回调（`:3701`，HX-058）；提交后阶段（`:4063`，经 HX-057 注册的回调与 TR-142–TR-144）；留存维护（`:4077`，TR-164）。本行在这些之外只多提交后回收被擦除行引用的大对象（`:4018`）。核对（premises.txt 第 (8) 节）：附录 A 中所在声明为 `execute_dispatch_attempt_in_tx_inner` 的 4 个、`serialize_interaction_payload_json` 的 3 个、`reclaim_committed_external_blobs` 的 1 个调用点，在本树上就是上面 (1)–(3) 所引的 `:3287`、`:3394`、`:3633`、`:3725`、`:2902`、`:2914`、`:2926` 与 `src/runtime/compliance.mbt:1285`，没有别的；这三个文件里没有原始 `.execute(`、`.query(` 调用。不带写的回调（第 (9) 节）：after-dispatch 处理器（`src/runtime/controller.mbt:3654`；只读路 `:3084`）收到的 `AfterDispatchContext` 只有读方法，它的 `dispatch` 总是报 `NestedDispatch`（`src/runtime/pkg.generated.mbti:111`–`:128`，`src/runtime/post_commit.mbt:208`–`:222`）；提交后阶段里的记录变更副作用（`src/runtime/post_commit.mbt:862`）收到的 `SideEffectContext` 同样只有读方法（`src/runtime/pkg.generated.mbti:728`–`:741`）；`RuntimeHook::after_commit`（`src/runtime/post_commit.mbt:870`）只收到操作名与事件数组（`src/runtime/pkg.generated.mbti:909`），不是人口行。所以本行自己写什么由被派发交互的声明决定；调用方给的是交互名、载荷与幂等键，交互名须在 schema 里有声明。交互派发是唯一有交互声明、经准入、落事件行的写入口（任务文件背景「为什么这是一个写面问题」），本行就是这个入口。不带前提。与暂定类别（规则 C2）相同。 |
| TR-132 | (i) | `Controller::dispatch_event_source` | `src/runtime/controller.mbt:4158` | 经调用；trait dispatch×8, ERStorage::delete_in_tx×4, ERStorage::update_in_tx×2, ERStorage::update_relation_by_id_in_tx×2 …(+7) | 由声明驱动的框架写 | 裁定：第 32 圈，位置取自 de04ad1。（M-03 第 (4) 步 A 批；该提交的 `src/` 与 `49bba66` 相同，命令输出见 `evidence/cycle-32/premises.txt`）本行是入口行（契约 1 C 类「前提随结论」）：经别的人口行做的写归那些行，下面只按编号引用，不陈述它们的归类，也不作本行的前提。方法体 `src/runtime/controller.mbt:4199`–`:4211` 只以深度 0 调私有的 `dispatch_event_source_with_post_commit_depth`（`:4205`）。后者（`:4214` 起）按名字在 schema 里查事件源、查不到报 `UnknownInteraction`（`:4224`–`:4226`），按该事件源的执行计划取是否落事件与隔离级（`:4246`–`:4248`）。本行自己的写（premises.txt 第 (4) 节）：(1) 计划要求落事件时，在事件源声明的实体 `es.entity_name` 上插入一行（`:4407`；附录 F `insert_entity_row_in_tx`）。行数据由 `build_event_source_row_data`（`:4123` 起）构造：实体是内建的交互事件实体时只写交互名、用户、载荷 JSON 与时间（`:4131`–`:4147`）；其余实体只拷贝载荷里该实体列映射中有的键（`:4157`–`:4163`），再由内核覆盖系统列（`:4164` 起）；写入前过 `derived_guard.check_write`（`:4255`），它只拒派生实体与派生字段（`src/runtime/protocol.mbt:1991` 起）。列映射含外键放在该实体上的各关系的外键属性（`src/storage/table_map.mbt:2483`–`:2485`；premises.txt 第 (11) 节），所以载荷可以按调用方给的值建出这些关系的连接（K4）；声明为 `ExternalBlobRef` 的列的载荷写入大对象存储（K5）。(2) 幂等键的认领与结算（`src/runtime/controller.mbt:4361`–`:4362`、`:4492`–`:4493`；附录 F SW-011、SW-031）。经别的人口行做的写：调度器传播（`:4427`，TR-167）；第一阶段钩子与其后的传播（`:4437`，HX-074）；`RuntimeHook::before_commit`（`:4521`，HX-075）；提交后阶段（`:4583`，经 HX-057 注册的回调与 TR-142–TR-144）；留存维护（`:4597`，TR-164）。核对（premises.txt 第 (8)(9) 节）：附录 A 中所在声明为 `dispatch_event_source_with_post_commit_depth` 的 3 个调用点，在本树上就是上面所引的 `:4361`、`:4407`、`:4492`，没有别的。after-dispatch 处理器（`:4440`）收到的 `AfterDispatchContext`、提交后阶段里记录变更副作用收到的 `SideEffectContext` 都只有读方法，`RuntimeHook::after_commit` 只收到值，不带写（出处同 TR-131 依据中这一句）。所凭的声明：schema 的 `EventSource`（名字、实体、幂等参与方式）与它的执行计划（是否落事件、隔离级），被写实体的列映射，以及外键放在该实体上的关系。写集：附录 F `insert_entity_row_in_tx` 一行（K12 与它所引的 `ERStorage::create_in_tx` 一行：新行、K4 外键放在该实体上的关系的连接、K5 载荷、K6 id 序列）与 SW-011、SW-031 两行的全部对象。调用方选定的是事件源名（须有声明）、载荷值与幂等键。被写的实体是事件源声明的实体；可被写的关系是 schema 中外键放在该实体上的那些关系，可写的列是该实体列映射中的列，变更种类是插入，都由声明静态确定；调用方的值决定新行的字段与新连接连到哪条记录。按 P-1 口径 (a)，写集由声明静态确定，取值可以来自调用方。D-13 (iv)「实体属主不写别的关系的连接」管计算的实体属主与交给内核写入的计算输出（F-17 的 E3），D-11 (iv) 管计算绑定的自报值；事件源不是计算属主，本行不以这两款的修复为前提。按列名拷贝载荷、不经条件、策略与载荷校验，已登记为评审账本 OOS-01（`docs/write-surface-closure/write-surface-closure-review.md` 第 14 行，设计 D-09），不改变类别。不带前提。与暂定类别（规则 C7）相同。 |
| TR-133 | (i) | `Controller::create_fact` | `src/runtime/controller.mbt:4597` | 直接含汇点；trait dispatch×5, ERStorage::update_in_tx×2, ERStorage::update_relation_by_id_in_tx×2, ERStorage::create_in_tx×1 …(+4) | 本项关闭（处置：删除） | G1 成员，在设计 D-06 的删除清单上；满足 1 节 (viii)-1 的共用条件。本行：接收者 `Controller` 由应用经 `Controller::new`（`src/runtime/pkg.generated.mbti:398`）自己构造。`src/runtime/controller.mbt:4597`–`:4656`：`entity_name`、`data` 由调用方给，方法体对所写对象的检查只有 `self.derived_guard.check_write`（`:4602`），随后在自开的事务（`with_hooked_transaction`，`:4606`）里调 `insert_entity_row_in_tx`（`:4610`）。写集由调用方选定，按 P-1 口径 (a) 不透明。删除在 M-05 第 (11) 步。 |
| TR-134 | (i) | `Controller::create_facts_batch` | `src/runtime/controller.mbt:4663` | 直接含汇点；trait dispatch×5, ERStorage::update_in_tx×2, ERStorage::update_relation_by_id_in_tx×2, insert_entity_rows_in_tx×2 …(+4) | 本项关闭（处置：删除） | G1 成员，在设计 D-06 的删除清单上；满足 1 节 (viii)-1 的共用条件。本行：接收者 `Controller` 由应用经 `Controller::new`（`src/runtime/pkg.generated.mbti:398`）自己构造。`src/runtime/controller.mbt:4663`–`:4754`：`entity_name`、`rows` 由调用方给，方法体对所写对象的检查只有逐行的 `self.derived_guard.check_write`（`:4669`），随后在自开的事务（`with_hooked_transaction`，`:4674`、`:4693`）里调 `insert_entity_rows_in_tx`（`:4675`、`:4695`）。写集由调用方选定，按 P-1 口径 (a) 不透明。删除在 M-05 第 (11) 步。 |
| TR-135 | (i) | `Controller::update_fact` | `src/runtime/controller.mbt:4759` | 直接含汇点；trait dispatch×5, ERStorage::update_in_tx×3, ERStorage::update_relation_by_id_in_tx×2, ERStorage::delete_in_tx×1 …(+2) | 本项关闭（处置：删除） | G1 成员，在设计 D-06 的删除清单上。`src/runtime/controller.mbt:4759`：实体名、匹配条件与补丁全由调用方给出，方法体只查 `derived_guard.check_write`，随后在自开的事务里调 `ERStorage::update_in_tx`；没有任何交互、事件源或计算绑定声明约束它写哪个实体、哪些行。写集由调用方选定，按 P-1 口径 (a) 不透明。删除在 M-05（设计第 6 节圈计划）。 |
| TR-136 | (i) | `Controller::delete_fact` | `src/runtime/controller.mbt:4828` | 直接含汇点；trait dispatch×5, ERStorage::delete_in_tx×2, ERStorage::update_in_tx×2, ERStorage::update_relation_by_id_in_tx×2 …(+2) | 本项关闭（处置：删除） | G1 成员，在设计 D-06 的删除清单上；满足 1 节 (viii)-1 的共用条件。本行：接收者 `Controller` 由应用经 `Controller::new`（`src/runtime/pkg.generated.mbti:398`）自己构造。`src/runtime/controller.mbt:4828`–`:4867`：`entity_name`、`match_exp` 由调用方给，方法体对所写对象的检查只有 `self.derived_guard.check_delete`（`:4833`），随后在自开的事务（`with_hooked_transaction`，`:4840`）里调 `ERStorage::delete_in_tx`（`:4842`）。写集由调用方选定，按 P-1 口径 (a) 不透明。删除在 M-05 第 (11) 步。 |
| TR-137 | (i) | `Controller::create_relation` | `src/runtime/controller.mbt:4871` | 直接含汇点；trait dispatch×5, ERStorage::update_in_tx×2, ERStorage::update_relation_by_id_in_tx×2, ERStorage::create_relation_in_tx×1 …(+4) | 本项关闭（处置：删除） | G1 成员，在设计 D-06 的删除清单上；满足 1 节 (viii)-1 的共用条件。本行：接收者 `Controller` 由应用经 `Controller::new`（`src/runtime/pkg.generated.mbti:398`）自己构造。`src/runtime/controller.mbt:4871`–`:4932`：`relation_name`、`source_id`、`target_id`、`properties` 由调用方给，方法体对所写对象的检查只有 `self.derived_guard.check_relation_write`（`:4878`），随后在自开的事务（`with_hooked_transaction`，`:4881`）里调 `insert_relation_link_in_tx`（`:4885`）。写集由调用方选定，按 P-1 口径 (a) 不透明。删除在 M-05 第 (11) 步。 |
| TR-138 | (i) | `Controller::update_relation` | `src/runtime/controller.mbt:4937` | 直接含汇点；trait dispatch×5, ERStorage::update_relation_by_id_in_tx×3, ERStorage::update_in_tx×2, ERStorage::delete_in_tx×1 …(+2) | 本项关闭（处置：删除） | G1 成员，在设计 D-06 的删除清单上；满足 1 节 (viii)-1 的共用条件。本行：接收者 `Controller` 由应用经 `Controller::new`（`src/runtime/pkg.generated.mbti:398`）自己构造。`src/runtime/controller.mbt:4937`–`:4992`：`relation_name`、`link_id`、`properties` 由调用方给，方法体对所写对象的检查只有 `self.derived_guard.check_relation_write`（`:4943`），随后在自开的事务（`with_hooked_transaction`，`:4946`）里调 `ERStorage::update_relation_by_id_in_tx`（`:4950`）。写集由调用方选定，按 P-1 口径 (a) 不透明。删除在 M-05 第 (11) 步。 |
| TR-139 | (i) | `Controller::delete_relation` | `src/runtime/controller.mbt:4996` | 直接含汇点；trait dispatch×5, ERStorage::delete_relation_in_tx×2, ERStorage::update_in_tx×2, ERStorage::update_relation_by_id_in_tx×2 …(+2) | 本项关闭（处置：删除） | G1 成员，在设计 D-06 的删除清单上；满足 1 节 (viii)-1 的共用条件。本行：接收者 `Controller` 由应用经 `Controller::new`（`src/runtime/pkg.generated.mbti:398`）自己构造。`src/runtime/controller.mbt:4996`–`:5036`：`relation_name`、`source_id`、`target_id` 由调用方给，方法体对所写对象的检查只有 `self.derived_guard.check_relation_delete`（`:5002`），随后在自开的事务（`with_hooked_transaction`，`:5008`）里调 `ERStorage::delete_relation_in_tx`（`:5010`）。写集由调用方选定，按 P-1 口径 (a) 不透明。删除在 M-05 第 (11) 步。 |
| TR-140 | (i) | `Controller::claim_idempotency_in_tx` | `src/runtime/idempotency.mbt:983` | 直接含汇点；ERStorage::claim_dispatch_idempotency_in_tx×1 | 未归类 |  |
| TR-141 | (i) | `Controller::finish_idempotency_in_tx` | `src/runtime/idempotency.mbt:1037` | 直接含汇点；ERStorage::finish_dispatch_idempotency_in_tx×1 | 未归类 |  |
| TR-142 | (i) | `PostCommitContext::dispatch` | `src/runtime/post_commit.mbt:370` | 经调用；trait dispatch×10, ERStorage::delete_in_tx×5, ERStorage::update_in_tx×4, ERStorage::update_relation_by_id_in_tx×3 …(+8) | 交互之内的写（属第 2、3 项） | 本行（M-03 第 (4) 步首批校准，第 30 圈；本段的位置取自裁定提交，其 `src/` 与 `7a7b9b8` 相同，见 `evidence/cycle-30/premises.txt` 开头）：接收者 `PostCommitContext` 是带私有字段的公开结构（`src/runtime/pkg.generated.mbti:626` 起；`driver`、`storage`、`controller` 私有，`src/runtime/post_commit.mbt:233`–`:237`），全仓唯一的构造点是 `src/runtime/post_commit.mbt:687`（premises.txt 第 (6) 节），在外层事务提交之后交给经 HX-057 `Controller::register_post_commit`（`src/runtime/pkg.generated.mbti:423`）注册的回调。方法体 `src/runtime/post_commit.mbt:370`–`:394`：深度到 `max_post_commit_dispatch_depth`（16）即报错（`:376`–`:387`），否则以深度加一调私有的 `Controller::dispatch_with_post_commit_depth`（`:388`–`:393`）。TR-131 `Controller::dispatch` 也只以深度 0 调这个函数（`src/runtime/controller.mbt:3847`–`:3859`），所以两者是同一条派发路：按名字在 schema 里查交互、查不到报 `UnknownInteraction`（`:3875`–`:3878`），经内部可见性闸与载荷校验（`:3879`、`:3880`），再按该交互的执行计划派发。本行写什么由被派发交互的声明决定；它在 TR-131 之上只多一个深度上限。已锁定的 TR-164 在同一事务里调 `Scheduler::propagate_with_async_hooks` 驱动下游计算，同样不以计算族的关闭为前提。它不是转发行（被调的是私有函数，不是人口里的另一行），有自己的写，按 C 类「裁定步」一条留在 M-03 末。派发之内由计算产生的写（调度器传播）由计算族的行在 M-04 末裁定，不是本行归类的前提：本类按入口是交互派发来定。不带前提。与暂定类别（规则 C2）相同。 |
| TR-143 | (i) | `PostCommitContext::dispatch_event_source` | `src/runtime/post_commit.mbt:400` | 经调用；trait dispatch×8, ERStorage::delete_in_tx×4, ERStorage::update_in_tx×2, ERStorage::update_relation_by_id_in_tx×2 …(+7) | 由声明驱动的框架写 | 裁定：第 32 圈，位置取自 de04ad1。（M-03 第 (4) 步 A 批；该提交的 `src/` 与 `49bba66` 相同，命令输出见 `evidence/cycle-32/premises.txt`）接收者 `PostCommitContext` 是带私有字段的公开结构（`src/runtime/pkg.generated.mbti:626`；`driver`、`storage`、`controller` 等私有，`src/runtime/post_commit.mbt:233`–`:238`），全仓唯一的构造点是 `src/runtime/post_commit.mbt:687`，在外层事务提交之后交给经 HX-057 注册的回调（premises.txt 第 (4) 节），与已锁定的 TR-142 同一接收者。方法体 `:400`–`:424`：深度到 `max_post_commit_dispatch_depth` 即报错（`:406`），否则以深度加一调私有的 `Controller::dispatch_event_source_with_post_commit_depth`（`:418`–`:422`）。TR-132 也只以深度 0 调这个函数（`src/runtime/controller.mbt:4205`），该函数的非测试调用点只有这两处（第 (4) 节），所以两者是同一条事件源派发路，本行只多一个深度上限。它不是转发行（被调的是私有函数，不是人口里的另一行），有自己的写，与 TR-142 对 TR-131 的处理相同；本行的写即 TR-132 依据里的 (1)(2) 两项，经别的人口行做的写同 TR-132 所引各行，只按编号引用（契约 1 C 类「前提随结论」）。所凭的声明与写集同 TR-132 依据所写：附录 F `insert_entity_row_in_tx` 一行（含 K4 外键放在该实体上的关系的连接、K5 载荷）与 SW-011、SW-031 两行的全部对象；回调选定的是事件源名（须有声明）、载荷值与幂等键，被写的实体、关系、列与变更种类由声明静态确定、取值来自回调，判断与 TR-132 依据中那一句相同，不以 D-11 (iv) 或 D-13 (iv) 的修复为前提。不经准入一点同 TR-132（OOS-01）。不带前提。与暂定类别（规则 C7）相同。 |
| TR-144 | (i) | `PostCommitContext::erase_subject` | `src/runtime/post_commit.mbt:429` | 经调用；trait dispatch×6, ERStorage::update_in_tx×3, ERStorage::update_relation_by_id_in_tx×3, ERStorage::delete_in_tx×2 …(+3) | 由声明驱动的框架写 | 裁定：第 32 圈，位置取自 de04ad1。（M-03 第 (4) 步 A 批；该提交的 `src/` 与 `49bba66` 相同，命令输出见 `evidence/cycle-32/premises.txt`）本行是转发行（契约 1 C 类「转发行」，复评 c23）：接收者同 TR-143（经 HX-057 注册的回调在提交后收到）。方法体 `src/runtime/post_commit.mbt:429`–`:447`：深度到上限即报错（`:436`），否则调 TR-112 `Controller::erase_subject`（`:446`），主体种类、主体 id、模式与选项原样传入，自身没有别的写（premises.txt 第 (5) 节）。归类引 TR-112 的归类：由声明驱动的框架写；裁定步取两者中较晚的，两者都在 M-03 末。不带前提。与暂定类别（规则 C7）相同。 |
| TR-145 | (i) | `ComputationContext::schedule_timer` | `src/runtime/protocol.mbt:305` | 经 trait 派发；trait dispatch×1 | 未归类 |  |
| TR-146 | (i) | `ComputationContext::lock_internal_state` | `src/runtime/protocol.mbt:540` | 直接含汇点；ERStorage::lock_global_key_in_tx×1 | 未归类 |  |
| TR-147 | (i) | `ComputationContext::set_internal_state` | `src/runtime/protocol.mbt:553` | 直接含汇点；ERStorage::set_global_value_in_tx×1 | 未归类 |  |
| TR-148 | (i) | `ComputationContext::atomic_compare_and_set_internal_state` | `src/runtime/protocol.mbt:566` | 直接含汇点；ERStorage::atomic_compare_and_set_global_in_tx×1 | 未归类 |  |
| TR-149 | (i) | `ComputationContext::atomic_increment_internal_state` | `src/runtime/protocol.mbt:587` | 直接含汇点；ERStorage::atomic_increment_global_in_tx×1 | 未归类 |  |
| TR-150 | (i) | `ComputationContext::set_owned_global_value` | `src/runtime/protocol.mbt:601` | 直接含汇点；ERStorage::set_global_value_in_tx×1 | 由声明驱动的框架写（前提：3.3 的全部定属主来源加闸或钉住，D-04、D-11、D-12） | 满足 1 节 (viii)-9 的共用条件：方法体在第一处写调用之前调用 (b) 所列五个属主守卫之一，守卫只读私有字段 `active_owner`，不匹配即抛 `DerivedFieldWriteForbidden`。本行：`src/runtime/protocol.mbt:601`–`:611`：守卫 `require_global_owner(key)`（`:606`；定义 `:483`–`:495`）只放行 `active_owner == Some(Global(key))`；随后 `self.storage.set_global_value_in_tx(self.tx, key, value)`（`:607`）写 `_RealDictionary_` 中这一个键的值。声明：计算绑定的 `BindingTarget::Global(key)`。写集：该全局键的值（设置）；值来自计算。非测试调用点 1 处：`src/async_computations/handle.mbt:210`（`git grep -n -E '\.set_owned_global_value\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'`）。按 P-1 口径 (a)：写哪个对象、哪种变更由属主对应的计算绑定的声明静态确定，所写的值与行由计算给出。保留并保持公开（设计 D-04「方法体校验了所写对象是当前属主的目标的，归由声明驱动的框架写并保持公开」一句）。前提（设计 D-04 同句后半「前提是属主只能来自 schema 声明」，及 D-11、D-12）：3.3 的每个定属主位置 SC-006–SC-017（出处：1 节 (iii)-4 的命令），以及向它们提供 handle 或属主的每条公开路径，都已加闸或钉住。逐条：(1) SC-010 `ComputationContext::new` 公开并接收 `active_owner~`（`src/runtime/pkg.generated.mbti:235`），`ComputationTarget` 是 `pub(all)`（同文件 `:320`），模块之外可以造出属主任意的上下文；SC-006–SC-009 是对它的跨包调用（`src/async_computations/engine.mbt:820`、`src/migration/keyset_batch.mbt:1582`、`:1678`、`src/migration/recompute_executor.mbt:4207`）。D-04 给它加能力参数（HX-052）。(2) SC-006：属主取异步定义自带的 `entry.def.target`（`src/async_computations/engine.mbt:824`），定义经引擎的 `register` / `attach` 进入（SC-004）。D-12 对照 schema。(3) SC-007–SC-009：属主取 handle 的 `target()`，没有 handle 时取 manifest（`src/migration/keyset_batch.mbt:789`–`:792`，`src/migration/recompute_executor.mbt:3638`–`:3640`）；handle 取自 `Controller::resolved_handles()`（SC-036；`src/migration/recompute_executor.mbt:3025`–`:3040`），来源同 (5)。(4) SC-011、SC-012 把属主置为 `None`（`src/runtime/protocol.mbt:175`、`:197`），本方法的守卫对它们一律拒绝；SC-013、SC-014 是私有的 `with_owner_scope`（`:204`），非测试调用点只有 SC-015–SC-017（`git grep -n -E 'with_owner_scope\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'` → 4 行，含定义），属主取 handle 自报的 `target()`（`src/runtime/scheduler.mbt:1715`、`:1955`、`:2076`）。(5) 调度器的 handle：唯一的构造点 SC-001 经 `resolve_schema_handles` 的两个来源取 handle——SC-002 直接注册（SC-026、SC-031，非测试调用点 SC-004、SC-005），D-11 (i) 加闸；SC-003 工厂一路（SC-018–SC-025、SC-032–SC-035、SC-039、SC-040），D-11 (ii) 钉住属主；另有公开的 `Scheduler::new`、`Scheduler::new_with_schema`（SC-037、SC-038）以调用方给的 handle 建调度器，经四个运行方法（TR-165–TR-168）运行，D-04 加闸。本提交上这些都没有落地，前提不成立：模块之外经直接注册自报目标写入未声明实体（`docs/write-surface-closure/evidence/d0/review-d0/owner-self-selection-outside-module.txt`），经工厂自报另一目标（`evidence/d1/owner-binding/01-before-fix.txt`），自报值随调用变化（`evidence/d1/review-d1/owner-target-shift-outside-module.txt`），经异步定义自选目标（`evidence/d2/review-d2/async-engine-self-chosen-target.txt`）。M-04 把 (1)–(5) 全部落地后保留成立；任一条不成立，则改判本项关闭。 |
| TR-151 | (i) | `ComputationContext::create_owned_entity` | `src/runtime/protocol.mbt:615` | 直接含汇点；ERStorage::create_in_tx×1, insert_entity_row_in_tx×1 | 由声明驱动的框架写（前提：3.3 的全部定属主来源加闸或钉住，D-04、D-11、D-12） | 声明：计算绑定的目标实体（`ComputationBinding` 的 `BindingTarget::Entity`）。写集（M-02 第 7 步返工按附录 F 写集表 `insert_entity_row_in_tx`、`ERStorage::create_in_tx` 两行改写；分法按设计 D-04「所写对象与写集」）：所写对象是该实体的一行新行，列与取值来自计算；行入口按声明补上时钟默认列与状态机的初始状态、初始版本列（K12，`src/runtime/row_insert.mbt:167`–`:190`）；声明为 `ExternalBlobRef` 的列的载荷写入大对象存储，是该列取值的一部分（K5，设计 D-16 (i)）。没有生命周期后果。调用方选定、落在属主目标之外的对象：字段里的外键属性（K4）——外键放在该实体上的关系的外键列登记为该实体的列（`src/storage/table_map.mbt:2470`–`:2486`），`create_in_tx` 原样写入（`src/storage/er_storage.mbt:812`–`:841`），建出该关系的连接，写哪条关系、连到哪一行都由计算选定，没有绑定的关系与另一条计算的声明目标都被接受（设计 F-17 的 E3，已执行）。这部分越出属主目标，是缺陷；本行的保留另以设计 D-13 (iv) 的修复为前提（M-04 第 (6) 步，先红后绿）。`src/runtime/protocol.mbt:615` 方法体首句 `require_entity_owner(entity_name)`（`:453`）要求 `active_owner == Some(Entity(entity_name))`。前提（设计 D-04、契约 1「资格化方式」）：3.3 的每个定属主位置 SC-006–SC-017（出处：1 节 (iii)-4 的命令，14 行），以及向它们提供 handle 或属主的每条公开路径，都已加闸或钉住。逐行：(1) SC-010 `ComputationContext::new` 公开并接收 `active_owner~`（`src/runtime/pkg.generated.mbti:235`），`ComputationTarget` 是 `pub(all)`（同文件 `:320`），模块之外可以自造属主任意的上下文；SC-006–SC-009 都是对它的跨包调用。D-04 给它加能力参数。(2) SC-006：属主取异步定义自带的 `entry.def.target`，定义经引擎的 `register` / `attach` 进入（SC-004）。由 D-12 对照 schema。(3) SC-007–SC-009：属主取 `Controller::resolved_handles()`（SC-036）所给 handle 的 `target()`，没有 handle 时取 manifest（`src/migration/keyset_batch.mbt:789`–`:792`，`src/migration/recompute_executor.mbt:3638`–`:3640`）。handle 的来源同 (5)。(4) SC-011、SC-012 把属主置为 `None`，不放行任何属主校验写。SC-013、SC-014 是私有的 `with_owner_scope`（`src/runtime/protocol.mbt:204`）。按 (iii)-4 的输出，它只在 SC-015–SC-017 被调度器调用，属主取 handle 自报的 `target()`（`src/runtime/scheduler.mbt:1715`、`:1955`、`:2076`）。(5) 调度器的 handle 有三条来源。其一，唯一的构造点 SC-001 经 `resolve_schema_handles` 的两个来源取 handle：SC-002 是直接注册（SC-026、SC-031，非测试调用点 SC-004、SC-005），D-11 (i) 加闸；SC-003 是工厂一路（SC-018–SC-025、SC-032–SC-035、SC-039、SC-040），D-11 (ii) 钉住属主。其二，公开的 `Scheduler::new`、`Scheduler::new_with_schema`（SC-037、SC-038）以调用方给的 handle 建调度器，再经四个运行方法（TR-165–TR-168）运行。D-04 加闸。本提交上这些都没有落地，前提不成立（设计 F-10、F-15）。M-04 把 (1)–(5) 全部落地后保留成立；任一条不成立，则改判本项关闭。 |
| TR-152 | (i) | `ComputationContext::update_owned_entity` | `src/runtime/protocol.mbt:635` | 直接含汇点；ERStorage::update_in_tx×1 | 由声明驱动的框架写（前提：3.3 的全部定属主来源加闸或钉住，D-04、D-11、D-12） | 满足 1 节 (viii)-9 的共用条件：方法体在第一处写调用之前调用 (b) 所列五个属主守卫之一，守卫只读私有字段 `active_owner`，不匹配即抛 `DerivedFieldWriteForbidden`。本行：`src/runtime/protocol.mbt:635`–`:655`：守卫 `require_entity_owner`（`src/runtime/protocol.mbt:453`–`:465`）只放行 `active_owner == Some(Entity(entity_name))`；随后 `self.storage.update_in_tx`（`:644`）按调用方给的 `match_exp` 与 `patch` 更新该实体的行；`old_record_policy` 只决定是否取完整旧记录快照（`effective_old_record_policy`，`:286` 起），不改写集。声明：计算绑定的 `BindingTarget::Entity(entity_name)`。写集（M-02 第 7 步返工按附录 F 写集表 `ERStorage::update_in_tx` 一行 改写；分法按设计 D-04「所写对象与写集」）：所写对象是该实体里 `match_exp` 选中的行（更新），列取自补丁，哪些行、什么值来自计算；声明为 `ExternalBlobRef` 的列的载荷写入大对象存储，是该列取值的一部分（K5，设计 D-16 (i)）。没有生命周期后果。调用方选定、落在属主目标之外的对象：补丁里的外键属性（K4）——外键放在该实体上的关系的外键列登记为该实体的列（`src/storage/table_map.mbt:2470`–`:2486`），`update_in_tx` 按补丁新建、改连或解除该关系的连接（`src/storage/er_storage.mbt:2992`，`src/storage/filtered_views.mbt:1962` 起），写哪条关系、连到哪一行都由计算选定（设计 F-17 的 E3；更新一种是读码推断，未执行）。这部分越出属主目标，是缺陷；本行的保留另以设计 D-13 (iv) 的修复为前提（M-04 第 (6) 步，先红后绿）。非测试调用点 2 处：`src/computations/keyed_projection.mbt:1220`、`src/computations/transform.mbt:439`（`git grep -n -E '\.update_owned_entity\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'`）。按 P-1 口径 (a)：写哪个对象、哪种变更由属主对应的计算绑定的声明静态确定，所写的值与行由计算给出。保留并保持公开（设计 D-04「方法体校验了所写对象是当前属主的目标的，归由声明驱动的框架写并保持公开」一句）。前提（设计 D-04 同句后半「前提是属主只能来自 schema 声明」，及 D-11、D-12）：3.3 的每个定属主位置 SC-006–SC-017（出处：1 节 (iii)-4 的命令），以及向它们提供 handle 或属主的每条公开路径，都已加闸或钉住。逐条：(1) SC-010 `ComputationContext::new` 公开并接收 `active_owner~`（`src/runtime/pkg.generated.mbti:235`），`ComputationTarget` 是 `pub(all)`（同文件 `:320`），模块之外可以造出属主任意的上下文；SC-006–SC-009 是对它的跨包调用（`src/async_computations/engine.mbt:820`、`src/migration/keyset_batch.mbt:1582`、`:1678`、`src/migration/recompute_executor.mbt:4207`）。D-04 给它加能力参数（HX-052）。(2) SC-006：属主取异步定义自带的 `entry.def.target`（`src/async_computations/engine.mbt:824`），定义经引擎的 `register` / `attach` 进入（SC-004）。D-12 对照 schema。(3) SC-007–SC-009：属主取 handle 的 `target()`，没有 handle 时取 manifest（`src/migration/keyset_batch.mbt:789`–`:792`，`src/migration/recompute_executor.mbt:3638`–`:3640`）；handle 取自 `Controller::resolved_handles()`（SC-036；`src/migration/recompute_executor.mbt:3025`–`:3040`），来源同 (5)。(4) SC-011、SC-012 把属主置为 `None`（`src/runtime/protocol.mbt:175`、`:197`），本方法的守卫对它们一律拒绝；SC-013、SC-014 是私有的 `with_owner_scope`（`:204`），非测试调用点只有 SC-015–SC-017（`git grep -n -E 'with_owner_scope\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'` → 4 行，含定义），属主取 handle 自报的 `target()`（`src/runtime/scheduler.mbt:1715`、`:1955`、`:2076`）。(5) 调度器的 handle：唯一的构造点 SC-001 经 `resolve_schema_handles` 的两个来源取 handle——SC-002 直接注册（SC-026、SC-031，非测试调用点 SC-004、SC-005），D-11 (i) 加闸；SC-003 工厂一路（SC-018–SC-025、SC-032–SC-035、SC-039、SC-040），D-11 (ii) 钉住属主；另有公开的 `Scheduler::new`、`Scheduler::new_with_schema`（SC-037、SC-038）以调用方给的 handle 建调度器，经四个运行方法（TR-165–TR-168）运行，D-04 加闸。本提交上这些都没有落地，前提不成立：模块之外经直接注册自报目标写入未声明实体（`docs/write-surface-closure/evidence/d0/review-d0/owner-self-selection-outside-module.txt`），经工厂自报另一目标（`evidence/d1/owner-binding/01-before-fix.txt`），自报值随调用变化（`evidence/d1/review-d1/owner-target-shift-outside-module.txt`），经异步定义自选目标（`evidence/d2/review-d2/async-engine-self-chosen-target.txt`）。M-04 把 (1)–(5) 全部落地后保留成立；任一条不成立，则改判本项关闭。 |
| TR-153 | (i) | `ComputationContext::upsert_owned_entity_by_key` | `src/runtime/protocol.mbt:659` | 直接含汇点；ERStorage::upsert_by_key_in_tx×1, upsert_entity_row_by_key_in_tx×1 | 由声明驱动的框架写（前提：3.3 的全部定属主来源加闸或钉住，D-04、D-11、D-12） | 满足 1 节 (viii)-9 的共用条件：方法体在第一处写调用之前调用 (b) 所列五个属主守卫之一，守卫只读私有字段 `active_owner`，不匹配即抛 `DerivedFieldWriteForbidden`。本行：`src/runtime/protocol.mbt:659`–`:677`：守卫 `require_entity_owner`（`src/runtime/protocol.mbt:453`–`:465`）只放行 `active_owner == Some(Entity(entity_name))`；随后 `upsert_entity_row_by_key_in_tx`（`:667`；定义 `src/runtime/row_insert.mbt:114`，汇点 S2）按调用方给的自然键列 `key_properties` 与 `fields` 在该实体里新建或更新一行。声明：计算绑定的 `BindingTarget::Entity(entity_name)`。写集（M-02 第 7 步返工按附录 F 写集表 `upsert_entity_row_by_key_in_tx`、`ERStorage::upsert_by_key_in_tx` 两行 改写；分法按设计 D-04「所写对象与写集」）：所写对象是该实体里按自然键的一行：不存在时新建（`src/storage/concurrency_primitives.mbt:1060`，`ON CONFLICT DO NOTHING`），存在时按字段更新（`:1153`），键列与取值来自计算；新建时行入口按声明补上时钟默认列与状态机的初始状态、初始版本列，只作插入专用列（K12，`src/runtime/row_insert.mbt:123`–`:130`）；`ExternalBlobRef` 列的载荷是该列取值的一部分（K5，设计 D-16 (i)）。没有生命周期后果。调用方选定、落在属主目标之外的对象：字段里的外键属性（K4）——外键放在该实体上的关系的外键列登记为该实体的列（`src/storage/table_map.mbt:2470`–`:2486`），新建时原样写入（`src/storage/concurrency_primitives.mbt:1018`–`:1030`）、更新时经 `update_in_tx_with_ledger` 写入，建出或改连该关系的连接，写哪条关系、连到哪一行都由计算选定（设计 F-17 的 E3；按键 upsert 一种是读码推断，未执行）。这部分越出属主目标，是缺陷；本行的保留另以设计 D-13 (iv) 的修复为前提（M-04 第 (6) 步，先红后绿）。非测试调用点 1 处：`src/computations/keyed_projection.mbt:1246`（`git grep -n -E '\.upsert_owned_entity_by_key\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'`）。按 P-1 口径 (a)：写哪个对象、哪种变更由属主对应的计算绑定的声明静态确定，所写的值与行由计算给出。保留并保持公开（设计 D-04「方法体校验了所写对象是当前属主的目标的，归由声明驱动的框架写并保持公开」一句）。前提（设计 D-04 同句后半「前提是属主只能来自 schema 声明」，及 D-11、D-12）：3.3 的每个定属主位置 SC-006–SC-017（出处：1 节 (iii)-4 的命令），以及向它们提供 handle 或属主的每条公开路径，都已加闸或钉住。逐条：(1) SC-010 `ComputationContext::new` 公开并接收 `active_owner~`（`src/runtime/pkg.generated.mbti:235`），`ComputationTarget` 是 `pub(all)`（同文件 `:320`），模块之外可以造出属主任意的上下文；SC-006–SC-009 是对它的跨包调用（`src/async_computations/engine.mbt:820`、`src/migration/keyset_batch.mbt:1582`、`:1678`、`src/migration/recompute_executor.mbt:4207`）。D-04 给它加能力参数（HX-052）。(2) SC-006：属主取异步定义自带的 `entry.def.target`（`src/async_computations/engine.mbt:824`），定义经引擎的 `register` / `attach` 进入（SC-004）。D-12 对照 schema。(3) SC-007–SC-009：属主取 handle 的 `target()`，没有 handle 时取 manifest（`src/migration/keyset_batch.mbt:789`–`:792`，`src/migration/recompute_executor.mbt:3638`–`:3640`）；handle 取自 `Controller::resolved_handles()`（SC-036；`src/migration/recompute_executor.mbt:3025`–`:3040`），来源同 (5)。(4) SC-011、SC-012 把属主置为 `None`（`src/runtime/protocol.mbt:175`、`:197`），本方法的守卫对它们一律拒绝；SC-013、SC-014 是私有的 `with_owner_scope`（`:204`），非测试调用点只有 SC-015–SC-017（`git grep -n -E 'with_owner_scope\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'` → 4 行，含定义），属主取 handle 自报的 `target()`（`src/runtime/scheduler.mbt:1715`、`:1955`、`:2076`）。(5) 调度器的 handle：唯一的构造点 SC-001 经 `resolve_schema_handles` 的两个来源取 handle——SC-002 直接注册（SC-026、SC-031，非测试调用点 SC-004、SC-005），D-11 (i) 加闸；SC-003 工厂一路（SC-018–SC-025、SC-032–SC-035、SC-039、SC-040），D-11 (ii) 钉住属主；另有公开的 `Scheduler::new`、`Scheduler::new_with_schema`（SC-037、SC-038）以调用方给的 handle 建调度器，经四个运行方法（TR-165–TR-168）运行，D-04 加闸。本提交上这些都没有落地，前提不成立：模块之外经直接注册自报目标写入未声明实体（`docs/write-surface-closure/evidence/d0/review-d0/owner-self-selection-outside-module.txt`），经工厂自报另一目标（`evidence/d1/owner-binding/01-before-fix.txt`），自报值随调用变化（`evidence/d1/review-d1/owner-target-shift-outside-module.txt`），经异步定义自选目标（`evidence/d2/review-d2/async-engine-self-chosen-target.txt`）。M-04 把 (1)–(5) 全部落地后保留成立；任一条不成立，则改判本项关闭。 |
| TR-154 | (i) | `ComputationContext::delete_owned_entity` | `src/runtime/protocol.mbt:681` | 直接含汇点；ERStorage::delete_in_tx×1 | 由声明驱动的框架写（前提：3.3 的全部定属主来源加闸或钉住，D-04、D-11、D-12） | 满足 1 节 (viii)-9 的共用条件：方法体在第一处写调用之前调用 (b) 所列五个属主守卫之一，守卫只读私有字段 `active_owner`，不匹配即抛 `DerivedFieldWriteForbidden`。本行：`src/runtime/protocol.mbt:681`–`:692`：守卫 `require_entity_owner`（`src/runtime/protocol.mbt:453`–`:465`）只放行 `active_owner == Some(Entity(entity_name))`；随后 `self.storage.delete_in_tx`（`:688`）按调用方给的 `match_exp` 删除该实体的行。声明：计算绑定的 `BindingTarget::Entity(entity_name)`。写集（M-02 第 7 步第二次返工按契约 1 C 类「引用的写法」改写；分法按设计 D-04「所写对象与写集」）：所写对象是该实体里 `match_exp` 选中的行（删除），删哪些行由计算给出；生命周期后果是附录 F `ERStorage::delete_in_tx` 一行「由谁决定」中由声明决定的全部对象，计算只选根行，按 P-1 口径 (a) 由声明决定，与经交互删除同一行的效果相同。没有调用方选定、落在属主目标之外的对象：本行只把 `entity_name`（守卫过的属主目标）与 `match_exp` 交给 `delete_in_tx`（`:688`），不对参数另加限制。编译器不对级联建模，登记为 OOS-06。非测试调用点 5 处：`src/async_computations/handle.mbt:132`、`src/computations/keyed_projection.mbt:1556`、`:2561`、`:2579`、`src/computations/transform.mbt:470`（`git grep -n -E '\.delete_owned_entity\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'`）。按 P-1 口径 (a)：写哪个对象、哪种变更由属主对应的计算绑定的声明静态确定，所写的值与行由计算给出。保留并保持公开（设计 D-04「方法体校验了所写对象是当前属主的目标的，归由声明驱动的框架写并保持公开」一句）。前提（设计 D-04 同句后半「前提是属主只能来自 schema 声明」，及 D-11、D-12）：3.3 的每个定属主位置 SC-006–SC-017（出处：1 节 (iii)-4 的命令），以及向它们提供 handle 或属主的每条公开路径，都已加闸或钉住。逐条：(1) SC-010 `ComputationContext::new` 公开并接收 `active_owner~`（`src/runtime/pkg.generated.mbti:235`），`ComputationTarget` 是 `pub(all)`（同文件 `:320`），模块之外可以造出属主任意的上下文；SC-006–SC-009 是对它的跨包调用（`src/async_computations/engine.mbt:820`、`src/migration/keyset_batch.mbt:1582`、`:1678`、`src/migration/recompute_executor.mbt:4207`）。D-04 给它加能力参数（HX-052）。(2) SC-006：属主取异步定义自带的 `entry.def.target`（`src/async_computations/engine.mbt:824`），定义经引擎的 `register` / `attach` 进入（SC-004）。D-12 对照 schema。(3) SC-007–SC-009：属主取 handle 的 `target()`，没有 handle 时取 manifest（`src/migration/keyset_batch.mbt:789`–`:792`，`src/migration/recompute_executor.mbt:3638`–`:3640`）；handle 取自 `Controller::resolved_handles()`（SC-036；`src/migration/recompute_executor.mbt:3025`–`:3040`），来源同 (5)。(4) SC-011、SC-012 把属主置为 `None`（`src/runtime/protocol.mbt:175`、`:197`），本方法的守卫对它们一律拒绝；SC-013、SC-014 是私有的 `with_owner_scope`（`:204`），非测试调用点只有 SC-015–SC-017（`git grep -n -E 'with_owner_scope\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'` → 4 行，含定义），属主取 handle 自报的 `target()`（`src/runtime/scheduler.mbt:1715`、`:1955`、`:2076`）。(5) 调度器的 handle：唯一的构造点 SC-001 经 `resolve_schema_handles` 的两个来源取 handle——SC-002 直接注册（SC-026、SC-031，非测试调用点 SC-004、SC-005），D-11 (i) 加闸；SC-003 工厂一路（SC-018–SC-025、SC-032–SC-035、SC-039、SC-040），D-11 (ii) 钉住属主；另有公开的 `Scheduler::new`、`Scheduler::new_with_schema`（SC-037、SC-038）以调用方给的 handle 建调度器，经四个运行方法（TR-165–TR-168）运行，D-04 加闸。本提交上这些都没有落地，前提不成立：模块之外经直接注册自报目标写入未声明实体（`docs/write-surface-closure/evidence/d0/review-d0/owner-self-selection-outside-module.txt`），经工厂自报另一目标（`evidence/d1/owner-binding/01-before-fix.txt`），自报值随调用变化（`evidence/d1/review-d1/owner-target-shift-outside-module.txt`），经异步定义自选目标（`evidence/d2/review-d2/async-engine-self-chosen-target.txt`）。M-04 把 (1)–(5) 全部落地后保留成立；任一条不成立，则改判本项关闭。 |
| TR-155 | (i) | `ComputationContext::create_owned_relation` | `src/runtime/protocol.mbt:696` | 直接含汇点；ERStorage::create_relation_in_tx×1, insert_relation_link_in_tx×1 | 由声明驱动的框架写（前提：3.3 的全部定属主来源加闸或钉住，D-04、D-11、D-12） | 满足 1 节 (viii)-9 的共用条件：方法体在第一处写调用之前调用 (b) 所列五个属主守卫之一，守卫只读私有字段 `active_owner`，不匹配即抛 `DerivedFieldWriteForbidden`。本行：`src/runtime/protocol.mbt:696`–`:716`：守卫 `require_relation_owner`（`src/runtime/protocol.mbt:468`–`:480`）只放行 `active_owner == Some(Relation(relation_name))`；随后 `insert_relation_link_in_tx`（`:705`；定义 `src/runtime/row_insert.mbt:78`，汇点 S2）在该关系里新建一条连接，端点 `source_id`、`target_id` 与 `properties` 由调用方给。声明：计算绑定的 `BindingTarget::Relation(relation_name)`。写集（M-02 第 7 步返工按附录 F 写集表 `insert_relation_link_in_tx`、`ERStorage::create_relation_in_tx` 两行；定向扫查重开，1 节 (xiv) 改写；分法按设计 D-04「所写对象与写集」）：所写对象是该关系的一条新连接，端点与属性值来自计算：连接表布局插入一行，行入口按声明补上的列（K12）与 `ExternalBlobRef` 属性的载荷（K5，设计 D-16 (i)）都在这一行上；内联外键布局改写宿主行的外键列（`src/storage/er_storage.mbt:4254`–`:4281`）。生命周期后果：内联外键布局下，宿主在该关系里原有的连接随之被替换（K7），由关系的基数与布局决定，仍在该关系之内。没有调用方选定、落在属主目标之外的对象。非测试调用点 7 处：`src/async_computations/handle.mbt:161`、`src/computations/keyed_projection.mbt:1828`、`:1838`、`src/computations/transform.mbt:600`、`:639`、`:656`、`:1307`（`git grep -n -E '\.create_owned_relation\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'`）。按 P-1 口径 (a)：写哪个对象、哪种变更由属主对应的计算绑定的声明静态确定，所写的值与行由计算给出。保留并保持公开（设计 D-04「方法体校验了所写对象是当前属主的目标的，归由声明驱动的框架写并保持公开」一句）。前提（设计 D-04 同句后半「前提是属主只能来自 schema 声明」，及 D-11、D-12）：3.3 的每个定属主位置 SC-006–SC-017（出处：1 节 (iii)-4 的命令），以及向它们提供 handle 或属主的每条公开路径，都已加闸或钉住。逐条：(1) SC-010 `ComputationContext::new` 公开并接收 `active_owner~`（`src/runtime/pkg.generated.mbti:235`），`ComputationTarget` 是 `pub(all)`（同文件 `:320`），模块之外可以造出属主任意的上下文；SC-006–SC-009 是对它的跨包调用（`src/async_computations/engine.mbt:820`、`src/migration/keyset_batch.mbt:1582`、`:1678`、`src/migration/recompute_executor.mbt:4207`）。D-04 给它加能力参数（HX-052）。(2) SC-006：属主取异步定义自带的 `entry.def.target`（`src/async_computations/engine.mbt:824`），定义经引擎的 `register` / `attach` 进入（SC-004）。D-12 对照 schema。(3) SC-007–SC-009：属主取 handle 的 `target()`，没有 handle 时取 manifest（`src/migration/keyset_batch.mbt:789`–`:792`，`src/migration/recompute_executor.mbt:3638`–`:3640`）；handle 取自 `Controller::resolved_handles()`（SC-036；`src/migration/recompute_executor.mbt:3025`–`:3040`），来源同 (5)。(4) SC-011、SC-012 把属主置为 `None`（`src/runtime/protocol.mbt:175`、`:197`），本方法的守卫对它们一律拒绝；SC-013、SC-014 是私有的 `with_owner_scope`（`:204`），非测试调用点只有 SC-015–SC-017（`git grep -n -E 'with_owner_scope\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'` → 4 行，含定义），属主取 handle 自报的 `target()`（`src/runtime/scheduler.mbt:1715`、`:1955`、`:2076`）。(5) 调度器的 handle：唯一的构造点 SC-001 经 `resolve_schema_handles` 的两个来源取 handle——SC-002 直接注册（SC-026、SC-031，非测试调用点 SC-004、SC-005），D-11 (i) 加闸；SC-003 工厂一路（SC-018–SC-025、SC-032–SC-035、SC-039、SC-040），D-11 (ii) 钉住属主；另有公开的 `Scheduler::new`、`Scheduler::new_with_schema`（SC-037、SC-038）以调用方给的 handle 建调度器，经四个运行方法（TR-165–TR-168）运行，D-04 加闸。本提交上这些都没有落地，前提不成立：模块之外经直接注册自报目标写入未声明实体（`docs/write-surface-closure/evidence/d0/review-d0/owner-self-selection-outside-module.txt`），经工厂自报另一目标（`evidence/d1/owner-binding/01-before-fix.txt`），自报值随调用变化（`evidence/d1/review-d1/owner-target-shift-outside-module.txt`），经异步定义自选目标（`evidence/d2/review-d2/async-engine-self-chosen-target.txt`）。M-04 把 (1)–(5) 全部落地后保留成立；任一条不成立，则改判本项关闭。 |
| TR-156 | (i) | `ComputationContext::update_owned_relation_by_id` | `src/runtime/protocol.mbt:720` | 直接含汇点；ERStorage::update_relation_by_id_in_tx×1 | 由声明驱动的框架写（前提：3.3 的全部定属主来源加闸或钉住，D-04、D-11、D-12） | 满足 1 节 (viii)-9 的共用条件：方法体在第一处写调用之前调用 (b) 所列五个属主守卫之一，守卫只读私有字段 `active_owner`，不匹配即抛 `DerivedFieldWriteForbidden`。本行：`src/runtime/protocol.mbt:720`–`:738`：守卫 `require_relation_owner`（`src/runtime/protocol.mbt:468`–`:480`）只放行 `active_owner == Some(Relation(relation_name))`；随后 `self.storage.update_relation_by_id_in_tx`（`:728`）按调用方给的连接 id 与补丁更新该关系的一条连接。声明：计算绑定的 `BindingTarget::Relation(relation_name)`。写集：该关系的连接（按 id 更新），列取自补丁；哪条连接、什么值来自计算。非测试调用点 2 处：`src/computations/keyed_projection.mbt:1818`、`src/computations/transform.mbt:624`（`git grep -n -E '\.update_owned_relation_by_id\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'`）。按 P-1 口径 (a)：写哪个对象、哪种变更由属主对应的计算绑定的声明静态确定，所写的值与行由计算给出。保留并保持公开（设计 D-04「方法体校验了所写对象是当前属主的目标的，归由声明驱动的框架写并保持公开」一句）。前提（设计 D-04 同句后半「前提是属主只能来自 schema 声明」，及 D-11、D-12）：3.3 的每个定属主位置 SC-006–SC-017（出处：1 节 (iii)-4 的命令），以及向它们提供 handle 或属主的每条公开路径，都已加闸或钉住。逐条：(1) SC-010 `ComputationContext::new` 公开并接收 `active_owner~`（`src/runtime/pkg.generated.mbti:235`），`ComputationTarget` 是 `pub(all)`（同文件 `:320`），模块之外可以造出属主任意的上下文；SC-006–SC-009 是对它的跨包调用（`src/async_computations/engine.mbt:820`、`src/migration/keyset_batch.mbt:1582`、`:1678`、`src/migration/recompute_executor.mbt:4207`）。D-04 给它加能力参数（HX-052）。(2) SC-006：属主取异步定义自带的 `entry.def.target`（`src/async_computations/engine.mbt:824`），定义经引擎的 `register` / `attach` 进入（SC-004）。D-12 对照 schema。(3) SC-007–SC-009：属主取 handle 的 `target()`，没有 handle 时取 manifest（`src/migration/keyset_batch.mbt:789`–`:792`，`src/migration/recompute_executor.mbt:3638`–`:3640`）；handle 取自 `Controller::resolved_handles()`（SC-036；`src/migration/recompute_executor.mbt:3025`–`:3040`），来源同 (5)。(4) SC-011、SC-012 把属主置为 `None`（`src/runtime/protocol.mbt:175`、`:197`），本方法的守卫对它们一律拒绝；SC-013、SC-014 是私有的 `with_owner_scope`（`:204`），非测试调用点只有 SC-015–SC-017（`git grep -n -E 'with_owner_scope\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'` → 4 行，含定义），属主取 handle 自报的 `target()`（`src/runtime/scheduler.mbt:1715`、`:1955`、`:2076`）。(5) 调度器的 handle：唯一的构造点 SC-001 经 `resolve_schema_handles` 的两个来源取 handle——SC-002 直接注册（SC-026、SC-031，非测试调用点 SC-004、SC-005），D-11 (i) 加闸；SC-003 工厂一路（SC-018–SC-025、SC-032–SC-035、SC-039、SC-040），D-11 (ii) 钉住属主；另有公开的 `Scheduler::new`、`Scheduler::new_with_schema`（SC-037、SC-038）以调用方给的 handle 建调度器，经四个运行方法（TR-165–TR-168）运行，D-04 加闸。本提交上这些都没有落地，前提不成立：模块之外经直接注册自报目标写入未声明实体（`docs/write-surface-closure/evidence/d0/review-d0/owner-self-selection-outside-module.txt`），经工厂自报另一目标（`evidence/d1/owner-binding/01-before-fix.txt`），自报值随调用变化（`evidence/d1/review-d1/owner-target-shift-outside-module.txt`），经异步定义自选目标（`evidence/d2/review-d2/async-engine-self-chosen-target.txt`）。M-04 把 (1)–(5) 全部落地后保留成立；任一条不成立，则改判本项关闭。 |
| TR-157 | (i) | `ComputationContext::delete_owned_relation` | `src/runtime/protocol.mbt:742` | 直接含汇点；ERStorage::delete_relation_in_tx×1 | 由声明驱动的框架写（前提：3.3 的全部定属主来源加闸或钉住，D-04、D-11、D-12） | 满足 1 节 (viii)-9 的共用条件：方法体在第一处写调用之前调用 (b) 所列五个属主守卫之一，守卫只读私有字段 `active_owner`，不匹配即抛 `DerivedFieldWriteForbidden`。本行：`src/runtime/protocol.mbt:742`–`:760`：守卫 `require_relation_owner`（`src/runtime/protocol.mbt:468`–`:480`）只放行 `active_owner == Some(Relation(relation_name))`；随后 `self.storage.delete_relation_in_tx`（`:750`）删除该关系里调用方给的两个端点之间的连接。声明：计算绑定的 `BindingTarget::Relation(relation_name)`。写集：该关系的连接（删除）；端点来自计算。非测试调用点 6 处：`src/async_computations/handle.mbt:154`、`src/computations/keyed_projection.mbt:1826`、`:2045`、`:2768`、`:2783`、`src/computations/transform.mbt:578`（`git grep -n -E '\.delete_owned_relation\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'`）。按 P-1 口径 (a)：写哪个对象、哪种变更由属主对应的计算绑定的声明静态确定，所写的值与行由计算给出。保留并保持公开（设计 D-04「方法体校验了所写对象是当前属主的目标的，归由声明驱动的框架写并保持公开」一句）。前提（设计 D-04 同句后半「前提是属主只能来自 schema 声明」，及 D-11、D-12）：3.3 的每个定属主位置 SC-006–SC-017（出处：1 节 (iii)-4 的命令），以及向它们提供 handle 或属主的每条公开路径，都已加闸或钉住。逐条：(1) SC-010 `ComputationContext::new` 公开并接收 `active_owner~`（`src/runtime/pkg.generated.mbti:235`），`ComputationTarget` 是 `pub(all)`（同文件 `:320`），模块之外可以造出属主任意的上下文；SC-006–SC-009 是对它的跨包调用（`src/async_computations/engine.mbt:820`、`src/migration/keyset_batch.mbt:1582`、`:1678`、`src/migration/recompute_executor.mbt:4207`）。D-04 给它加能力参数（HX-052）。(2) SC-006：属主取异步定义自带的 `entry.def.target`（`src/async_computations/engine.mbt:824`），定义经引擎的 `register` / `attach` 进入（SC-004）。D-12 对照 schema。(3) SC-007–SC-009：属主取 handle 的 `target()`，没有 handle 时取 manifest（`src/migration/keyset_batch.mbt:789`–`:792`，`src/migration/recompute_executor.mbt:3638`–`:3640`）；handle 取自 `Controller::resolved_handles()`（SC-036；`src/migration/recompute_executor.mbt:3025`–`:3040`），来源同 (5)。(4) SC-011、SC-012 把属主置为 `None`（`src/runtime/protocol.mbt:175`、`:197`），本方法的守卫对它们一律拒绝；SC-013、SC-014 是私有的 `with_owner_scope`（`:204`），非测试调用点只有 SC-015–SC-017（`git grep -n -E 'with_owner_scope\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'` → 4 行，含定义），属主取 handle 自报的 `target()`（`src/runtime/scheduler.mbt:1715`、`:1955`、`:2076`）。(5) 调度器的 handle：唯一的构造点 SC-001 经 `resolve_schema_handles` 的两个来源取 handle——SC-002 直接注册（SC-026、SC-031，非测试调用点 SC-004、SC-005），D-11 (i) 加闸；SC-003 工厂一路（SC-018–SC-025、SC-032–SC-035、SC-039、SC-040），D-11 (ii) 钉住属主；另有公开的 `Scheduler::new`、`Scheduler::new_with_schema`（SC-037、SC-038）以调用方给的 handle 建调度器，经四个运行方法（TR-165–TR-168）运行，D-04 加闸。本提交上这些都没有落地，前提不成立：模块之外经直接注册自报目标写入未声明实体（`docs/write-surface-closure/evidence/d0/review-d0/owner-self-selection-outside-module.txt`），经工厂自报另一目标（`evidence/d1/owner-binding/01-before-fix.txt`），自报值随调用变化（`evidence/d1/review-d1/owner-target-shift-outside-module.txt`），经异步定义自选目标（`evidence/d2/review-d2/async-engine-self-chosen-target.txt`）。M-04 把 (1)–(5) 全部落地后保留成立；任一条不成立，则改判本项关闭。 |
| TR-158 | (i) | `ComputationContext::ensure_group_host_by_key` | `src/runtime/protocol.mbt:767` | 直接含汇点；ERStorage::ensure_record_by_key_in_tx×1, ensure_entity_row_by_key_in_tx×1 | 未归类 |  |
| TR-159 | (i) | `ComputationContext::update_owned_property` | `src/runtime/protocol.mbt:809` | 直接含汇点；ERStorage::update_in_tx×1, ERStorage::update_relation_by_id_in_tx×1 | 由声明驱动的框架写（前提：3.3 的全部定属主来源加闸或钉住，D-04、D-11、D-12） | 满足 1 节 (viii)-9 的共用条件：方法体在第一处写调用之前调用 (b) 所列五个属主守卫之一，守卫只读私有字段 `active_owner`，不匹配即抛 `DerivedFieldWriteForbidden`。本行：`src/runtime/protocol.mbt:809`–`:843`：守卫 `require_property_owner(record_name, property)`（`:817`；定义 `:498`–`:516`）只放行 `Property(entity == record_name, property == property)` 或 `Properties(record == record_name, properties 含 property)`；补丁只含这一列（`:818`–`:819`）；记录是关系时经 `self.storage.update_relation_by_id_in_tx`（`:820`–`:821`）按 id 更新连接，否则经 `self.storage.update_in_tx`（`:831`）以 `MatchExp::Eq("id", record_id)` 更新实体的一行。声明：计算绑定的 `BindingTarget::Property` 或 `Properties`。写集：该记录上声明的这一列（按 id 更新一行）；哪一行、什么值来自计算。非测试调用点 2 处：`src/async_computations/handle.mbt:248`、`:262`（`git grep -n -E '\.update_owned_property\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'`）。按 P-1 口径 (a)：写哪个对象、哪种变更由属主对应的计算绑定的声明静态确定，所写的值与行由计算给出。保留并保持公开（设计 D-04「方法体校验了所写对象是当前属主的目标的，归由声明驱动的框架写并保持公开」一句）。前提（设计 D-04 同句后半「前提是属主只能来自 schema 声明」，及 D-11、D-12）：3.3 的每个定属主位置 SC-006–SC-017（出处：1 节 (iii)-4 的命令），以及向它们提供 handle 或属主的每条公开路径，都已加闸或钉住。逐条：(1) SC-010 `ComputationContext::new` 公开并接收 `active_owner~`（`src/runtime/pkg.generated.mbti:235`），`ComputationTarget` 是 `pub(all)`（同文件 `:320`），模块之外可以造出属主任意的上下文；SC-006–SC-009 是对它的跨包调用（`src/async_computations/engine.mbt:820`、`src/migration/keyset_batch.mbt:1582`、`:1678`、`src/migration/recompute_executor.mbt:4207`）。D-04 给它加能力参数（HX-052）。(2) SC-006：属主取异步定义自带的 `entry.def.target`（`src/async_computations/engine.mbt:824`），定义经引擎的 `register` / `attach` 进入（SC-004）。D-12 对照 schema。(3) SC-007–SC-009：属主取 handle 的 `target()`，没有 handle 时取 manifest（`src/migration/keyset_batch.mbt:789`–`:792`，`src/migration/recompute_executor.mbt:3638`–`:3640`）；handle 取自 `Controller::resolved_handles()`（SC-036；`src/migration/recompute_executor.mbt:3025`–`:3040`），来源同 (5)。(4) SC-011、SC-012 把属主置为 `None`（`src/runtime/protocol.mbt:175`、`:197`），本方法的守卫对它们一律拒绝；SC-013、SC-014 是私有的 `with_owner_scope`（`:204`），非测试调用点只有 SC-015–SC-017（`git grep -n -E 'with_owner_scope\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'` → 4 行，含定义），属主取 handle 自报的 `target()`（`src/runtime/scheduler.mbt:1715`、`:1955`、`:2076`）。(5) 调度器的 handle：唯一的构造点 SC-001 经 `resolve_schema_handles` 的两个来源取 handle——SC-002 直接注册（SC-026、SC-031，非测试调用点 SC-004、SC-005），D-11 (i) 加闸；SC-003 工厂一路（SC-018–SC-025、SC-032–SC-035、SC-039、SC-040），D-11 (ii) 钉住属主；另有公开的 `Scheduler::new`、`Scheduler::new_with_schema`（SC-037、SC-038）以调用方给的 handle 建调度器，经四个运行方法（TR-165–TR-168）运行，D-04 加闸。本提交上这些都没有落地，前提不成立：模块之外经直接注册自报目标写入未声明实体（`docs/write-surface-closure/evidence/d0/review-d0/owner-self-selection-outside-module.txt`），经工厂自报另一目标（`evidence/d1/owner-binding/01-before-fix.txt`），自报值随调用变化（`evidence/d1/review-d1/owner-target-shift-outside-module.txt`），经异步定义自选目标（`evidence/d2/review-d2/async-engine-self-chosen-target.txt`）。M-04 把 (1)–(5) 全部落地后保留成立；任一条不成立，则改判本项关闭。(6) 本行的守卫用 `properties.contains`（`require_property_owner`，`src/runtime/protocol.mbt:498`–`:516`），所以前提另含 D-11 (iii)：属主值不与模块之外共享可变状态。本提交上 `Properties` 目标的属性数组与应用共享，校验之后往数组里加一列，属主跟着变（`evidence/d2/owner-pinning/02-shared-array-before-copy.txt`）；工厂还能加宽交给它的声明目标（`evidence/d2/owner-pinning/03-declared-target-widened-by-factory.txt`）。D-11 (iii) 落地后才成立。 |
| TR-160 | (i) | `ComputationContext::atomic_delta_owned` | `src/runtime/protocol.mbt:846` | 直接含汇点；ERStorage::atomic_delta_in_tx×1 | 由声明驱动的框架写（前提：3.3 的全部定属主来源加闸或钉住，D-04、D-11、D-12） | 满足 1 节 (viii)-9 的共用条件：方法体在第一处写调用之前调用 (b) 所列五个属主守卫之一，守卫只读私有字段 `active_owner`，不匹配即抛 `DerivedFieldWriteForbidden`。本行：`src/runtime/protocol.mbt:846`–`:866`：守卫 `require_patch_properties_owned`（`src/runtime/protocol.mbt:519`–`:533`）拒绝空补丁，并对补丁的每个键调 `require_property_owner`（`:498`–`:516`），后者只放行 `Property(entity == 记录名, property == 该键)` 或 `Properties(record == 记录名, properties 含该键)`；随后 `self.storage.atomic_delta_in_tx`（`:855`）以 `MatchExp::Eq("id", record_id)` 对该实体的一行做 SQL 加法增量。声明：计算绑定的 `BindingTarget::Property` 或 `Properties`。写集：该实体上声明的列（按 id 增量更新一行），列取自 `deltas` 的键、都须在声明之内；哪一行、增量多少来自计算。非测试调用点 1 处：`src/computations/agg_common.mbt:809`（`git grep -n -E '\.atomic_delta_owned\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'`）。按 P-1 口径 (a)：写哪个对象、哪种变更由属主对应的计算绑定的声明静态确定，所写的值与行由计算给出。保留并保持公开（设计 D-04「方法体校验了所写对象是当前属主的目标的，归由声明驱动的框架写并保持公开」一句）。前提（设计 D-04 同句后半「前提是属主只能来自 schema 声明」，及 D-11、D-12）：3.3 的每个定属主位置 SC-006–SC-017（出处：1 节 (iii)-4 的命令），以及向它们提供 handle 或属主的每条公开路径，都已加闸或钉住。逐条：(1) SC-010 `ComputationContext::new` 公开并接收 `active_owner~`（`src/runtime/pkg.generated.mbti:235`），`ComputationTarget` 是 `pub(all)`（同文件 `:320`），模块之外可以造出属主任意的上下文；SC-006–SC-009 是对它的跨包调用（`src/async_computations/engine.mbt:820`、`src/migration/keyset_batch.mbt:1582`、`:1678`、`src/migration/recompute_executor.mbt:4207`）。D-04 给它加能力参数（HX-052）。(2) SC-006：属主取异步定义自带的 `entry.def.target`（`src/async_computations/engine.mbt:824`），定义经引擎的 `register` / `attach` 进入（SC-004）。D-12 对照 schema。(3) SC-007–SC-009：属主取 handle 的 `target()`，没有 handle 时取 manifest（`src/migration/keyset_batch.mbt:789`–`:792`，`src/migration/recompute_executor.mbt:3638`–`:3640`）；handle 取自 `Controller::resolved_handles()`（SC-036；`src/migration/recompute_executor.mbt:3025`–`:3040`），来源同 (5)。(4) SC-011、SC-012 把属主置为 `None`（`src/runtime/protocol.mbt:175`、`:197`），本方法的守卫对它们一律拒绝；SC-013、SC-014 是私有的 `with_owner_scope`（`:204`），非测试调用点只有 SC-015–SC-017（`git grep -n -E 'with_owner_scope\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'` → 4 行，含定义），属主取 handle 自报的 `target()`（`src/runtime/scheduler.mbt:1715`、`:1955`、`:2076`）。(5) 调度器的 handle：唯一的构造点 SC-001 经 `resolve_schema_handles` 的两个来源取 handle——SC-002 直接注册（SC-026、SC-031，非测试调用点 SC-004、SC-005），D-11 (i) 加闸；SC-003 工厂一路（SC-018–SC-025、SC-032–SC-035、SC-039、SC-040），D-11 (ii) 钉住属主；另有公开的 `Scheduler::new`、`Scheduler::new_with_schema`（SC-037、SC-038）以调用方给的 handle 建调度器，经四个运行方法（TR-165–TR-168）运行，D-04 加闸。本提交上这些都没有落地，前提不成立：模块之外经直接注册自报目标写入未声明实体（`docs/write-surface-closure/evidence/d0/review-d0/owner-self-selection-outside-module.txt`），经工厂自报另一目标（`evidence/d1/owner-binding/01-before-fix.txt`），自报值随调用变化（`evidence/d1/review-d1/owner-target-shift-outside-module.txt`），经异步定义自选目标（`evidence/d2/review-d2/async-engine-self-chosen-target.txt`）。M-04 把 (1)–(5) 全部落地后保留成立；任一条不成立，则改判本项关闭。(6) 本行的守卫用 `properties.contains`（`require_property_owner`，`src/runtime/protocol.mbt:498`–`:516`），所以前提另含 D-11 (iii)：属主值不与模块之外共享可变状态。本提交上 `Properties` 目标的属性数组与应用共享，校验之后往数组里加一列，属主跟着变（`evidence/d2/owner-pinning/02-shared-array-before-copy.txt`）；工厂还能加宽交给它的声明目标（`evidence/d2/owner-pinning/03-declared-target-widened-by-factory.txt`）。D-11 (iii) 落地后才成立。 |
| TR-161 | (i) | `ComputationContext::compare_and_set_owned` | `src/runtime/protocol.mbt:870` | 直接含汇点；ERStorage::compare_and_set_record_in_tx×1 | 由声明驱动的框架写（前提：3.3 的全部定属主来源加闸或钉住，D-04、D-11、D-12） | 满足 1 节 (viii)-9 的共用条件：方法体在第一处写调用之前调用 (b) 所列五个属主守卫之一，守卫只读私有字段 `active_owner`，不匹配即抛 `DerivedFieldWriteForbidden`。本行：`src/runtime/protocol.mbt:870`–`:896`：守卫 `require_patch_properties_owned`（`src/runtime/protocol.mbt:519`–`:533`）拒绝空补丁，并对补丁的每个键调 `require_property_owner`（`:498`–`:516`），后者只放行 `Property(entity == 记录名, property == 该键)` 或 `Properties(record == 记录名, properties 含该键)`；随后 `self.storage.compare_and_set_record_in_tx`（`:882`）按 id 有条件地更新该实体的一行；`expected_state`、`expected_version`、`expected_fence` 只进入更新条件（`build_cas_match_exp`，`src/storage/concurrency_primitives.mbt:49` 起，调用于 `:203`），不写列。声明：计算绑定的 `BindingTarget::Property` 或 `Properties`；状态机的声明（D-11 (ii)）：绑定目标的属性，加上 `RecordStateMachineSpec` 声明的 `owned_properties` 与 `version_property`（`src/core/pkg.generated.mbti:1015`、`:1021`），自报的 `Properties` 目标须是它们在同一记录上的子集。写集：该实体上声明的列（按 id 有条件更新一行），列取自补丁的键；哪一行、什么值来自计算。非测试调用点 1 处：`src/computations/record_state_machine.mbt:1272`（`git grep -n -E '\.compare_and_set_owned\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'`）。按 P-1 口径 (a)：写哪个对象、哪种变更由属主对应的计算绑定的声明静态确定，所写的值与行由计算给出。保留并保持公开（设计 D-04「方法体校验了所写对象是当前属主的目标的，归由声明驱动的框架写并保持公开」一句）。前提（设计 D-04 同句后半「前提是属主只能来自 schema 声明」，及 D-11、D-12）：3.3 的每个定属主位置 SC-006–SC-017（出处：1 节 (iii)-4 的命令），以及向它们提供 handle 或属主的每条公开路径，都已加闸或钉住。逐条：(1) SC-010 `ComputationContext::new` 公开并接收 `active_owner~`（`src/runtime/pkg.generated.mbti:235`），`ComputationTarget` 是 `pub(all)`（同文件 `:320`），模块之外可以造出属主任意的上下文；SC-006–SC-009 是对它的跨包调用（`src/async_computations/engine.mbt:820`、`src/migration/keyset_batch.mbt:1582`、`:1678`、`src/migration/recompute_executor.mbt:4207`）。D-04 给它加能力参数（HX-052）。(2) SC-006：属主取异步定义自带的 `entry.def.target`（`src/async_computations/engine.mbt:824`），定义经引擎的 `register` / `attach` 进入（SC-004）。D-12 对照 schema。(3) SC-007–SC-009：属主取 handle 的 `target()`，没有 handle 时取 manifest（`src/migration/keyset_batch.mbt:789`–`:792`，`src/migration/recompute_executor.mbt:3638`–`:3640`）；handle 取自 `Controller::resolved_handles()`（SC-036；`src/migration/recompute_executor.mbt:3025`–`:3040`），来源同 (5)。(4) SC-011、SC-012 把属主置为 `None`（`src/runtime/protocol.mbt:175`、`:197`），本方法的守卫对它们一律拒绝；SC-013、SC-014 是私有的 `with_owner_scope`（`:204`），非测试调用点只有 SC-015–SC-017（`git grep -n -E 'with_owner_scope\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'` → 4 行，含定义），属主取 handle 自报的 `target()`（`src/runtime/scheduler.mbt:1715`、`:1955`、`:2076`）。(5) 调度器的 handle：唯一的构造点 SC-001 经 `resolve_schema_handles` 的两个来源取 handle——SC-002 直接注册（SC-026、SC-031，非测试调用点 SC-004、SC-005），D-11 (i) 加闸；SC-003 工厂一路（SC-018–SC-025、SC-032–SC-035、SC-039、SC-040），D-11 (ii) 钉住属主；另有公开的 `Scheduler::new`、`Scheduler::new_with_schema`（SC-037、SC-038）以调用方给的 handle 建调度器，经四个运行方法（TR-165–TR-168）运行，D-04 加闸。本提交上这些都没有落地，前提不成立：模块之外经直接注册自报目标写入未声明实体（`docs/write-surface-closure/evidence/d0/review-d0/owner-self-selection-outside-module.txt`），经工厂自报另一目标（`evidence/d1/owner-binding/01-before-fix.txt`），自报值随调用变化（`evidence/d1/review-d1/owner-target-shift-outside-module.txt`），经异步定义自选目标（`evidence/d2/review-d2/async-engine-self-chosen-target.txt`）。M-04 把 (1)–(5) 全部落地后保留成立；任一条不成立，则改判本项关闭。(6) 本行的守卫用 `properties.contains`（`require_property_owner`，`src/runtime/protocol.mbt:498`–`:516`），所以前提另含 D-11 (iii)：属主值不与模块之外共享可变状态。本提交上 `Properties` 目标的属性数组与应用共享，校验之后往数组里加一列，属主跟着变（`evidence/d2/owner-pinning/02-shared-array-before-copy.txt`）；工厂还能加宽交给它的声明目标（`evidence/d2/owner-pinning/03-declared-target-widened-by-factory.txt`）。D-11 (iii) 落地后才成立。 |
| TR-162 | (i) | `ComputationContext::compare_and_set_relation_owned` | `src/runtime/protocol.mbt:900` | 直接含汇点；ERStorage::compare_and_set_relation_in_tx×1 | 由声明驱动的框架写（前提：3.3 的全部定属主来源加闸或钉住，D-04、D-11、D-12） | 满足 1 节 (viii)-9 的共用条件：方法体在第一处写调用之前调用 (b) 所列五个属主守卫之一，守卫只读私有字段 `active_owner`，不匹配即抛 `DerivedFieldWriteForbidden`。本行：`src/runtime/protocol.mbt:900`–`:924`：守卫 `require_patch_properties_owned`（`src/runtime/protocol.mbt:519`–`:533`）拒绝空补丁，并对补丁的每个键调 `require_property_owner`（`:498`–`:516`），后者只放行 `Property(entity == 记录名, property == 该键)` 或 `Properties(record == 记录名, properties 含该键)`；记录名是 `relation_name`；随后 `self.storage.compare_and_set_relation_in_tx`（`:911`）按连接 id 有条件地更新该关系的一条连接，`expected_*` 三个参数只作更新条件（同文件 `src/storage/concurrency_primitives.mbt:675` 调 `build_cas_match_exp`）。声明：计算绑定的 `BindingTarget::Property` 或 `Properties`（记录为该关系）；状态机的声明（D-11 (ii)）：绑定目标的属性，加上 `RecordStateMachineSpec` 声明的 `owned_properties` 与 `version_property`（`src/core/pkg.generated.mbti:1015`、`:1021`），自报的 `Properties` 目标须是它们在同一记录上的子集。写集：该关系上声明的列（按 id 有条件更新一条连接），列取自补丁的键；哪条连接、什么值来自计算。非测试调用点 1 处：`src/computations/record_state_machine.mbt:1261`（`git grep -n -E '\.compare_and_set_relation_owned\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'`）。按 P-1 口径 (a)：写哪个对象、哪种变更由属主对应的计算绑定的声明静态确定，所写的值与行由计算给出。保留并保持公开（设计 D-04「方法体校验了所写对象是当前属主的目标的，归由声明驱动的框架写并保持公开」一句）。前提（设计 D-04 同句后半「前提是属主只能来自 schema 声明」，及 D-11、D-12）：3.3 的每个定属主位置 SC-006–SC-017（出处：1 节 (iii)-4 的命令），以及向它们提供 handle 或属主的每条公开路径，都已加闸或钉住。逐条：(1) SC-010 `ComputationContext::new` 公开并接收 `active_owner~`（`src/runtime/pkg.generated.mbti:235`），`ComputationTarget` 是 `pub(all)`（同文件 `:320`），模块之外可以造出属主任意的上下文；SC-006–SC-009 是对它的跨包调用（`src/async_computations/engine.mbt:820`、`src/migration/keyset_batch.mbt:1582`、`:1678`、`src/migration/recompute_executor.mbt:4207`）。D-04 给它加能力参数（HX-052）。(2) SC-006：属主取异步定义自带的 `entry.def.target`（`src/async_computations/engine.mbt:824`），定义经引擎的 `register` / `attach` 进入（SC-004）。D-12 对照 schema。(3) SC-007–SC-009：属主取 handle 的 `target()`，没有 handle 时取 manifest（`src/migration/keyset_batch.mbt:789`–`:792`，`src/migration/recompute_executor.mbt:3638`–`:3640`）；handle 取自 `Controller::resolved_handles()`（SC-036；`src/migration/recompute_executor.mbt:3025`–`:3040`），来源同 (5)。(4) SC-011、SC-012 把属主置为 `None`（`src/runtime/protocol.mbt:175`、`:197`），本方法的守卫对它们一律拒绝；SC-013、SC-014 是私有的 `with_owner_scope`（`:204`），非测试调用点只有 SC-015–SC-017（`git grep -n -E 'with_owner_scope\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'` → 4 行，含定义），属主取 handle 自报的 `target()`（`src/runtime/scheduler.mbt:1715`、`:1955`、`:2076`）。(5) 调度器的 handle：唯一的构造点 SC-001 经 `resolve_schema_handles` 的两个来源取 handle——SC-002 直接注册（SC-026、SC-031，非测试调用点 SC-004、SC-005），D-11 (i) 加闸；SC-003 工厂一路（SC-018–SC-025、SC-032–SC-035、SC-039、SC-040），D-11 (ii) 钉住属主；另有公开的 `Scheduler::new`、`Scheduler::new_with_schema`（SC-037、SC-038）以调用方给的 handle 建调度器，经四个运行方法（TR-165–TR-168）运行，D-04 加闸。本提交上这些都没有落地，前提不成立：模块之外经直接注册自报目标写入未声明实体（`docs/write-surface-closure/evidence/d0/review-d0/owner-self-selection-outside-module.txt`），经工厂自报另一目标（`evidence/d1/owner-binding/01-before-fix.txt`），自报值随调用变化（`evidence/d1/review-d1/owner-target-shift-outside-module.txt`），经异步定义自选目标（`evidence/d2/review-d2/async-engine-self-chosen-target.txt`）。M-04 把 (1)–(5) 全部落地后保留成立；任一条不成立，则改判本项关闭。(6) 本行的守卫用 `properties.contains`（`require_property_owner`，`src/runtime/protocol.mbt:498`–`:516`），所以前提另含 D-11 (iii)：属主值不与模块之外共享可变状态。本提交上 `Properties` 目标的属性数组与应用共享，校验之后往数组里加一列，属主跟着变（`evidence/d2/owner-pinning/02-shared-array-before-copy.txt`）；工厂还能加宽交给它的声明目标（`evidence/d2/owner-pinning/03-declared-target-widened-by-factory.txt`）。D-11 (iii) 落地后才成立。 |
| TR-163 | (i) | `ComputationContext::advance_external_process_fence` | `src/runtime/protocol.mbt:929` | 直接含汇点；ERStorage::update_in_tx×1 | 未归类 |  |
| TR-164 | (i) | `Controller::maintain_entity_retention` | `src/runtime/retention.mbt:415` | 经调用；trait dispatch×6, ERStorage::delete_in_tx×4, ERStorage::update_in_tx×2, ERStorage::update_relation_by_id_in_tx×2 …(+3) | 由声明驱动的框架写 | 声明：实体上的 `Entity.retention`（`Ttl`、`Cap`）与交互的 `EventPersistence::TransactionalAudit(retention_ttl_ms)`。写集（M-02 第 7 步第二次返工按契约 1 C 类「引用的写法」改写；分法按设计 D-04「所写对象与写集」）：所写对象是声明了留存策略的实体的行（`src/runtime/retention.mbt:461` 起遍历 `self.schema.entities`，`None \| Forever` 跳过，`Ttl` 走 `delete_expired_by_ttl`，`Cap` 走 `delete_beyond_cap`），以及声明了 `audit_retention_ttl_ms` 的交互的事件行（同文件 `:526` 起遍历 `interaction_plans`，走 `delete_expired_audit_for_interaction`）；三条删除路径都在同一事务里调 `Scheduler::propagate_with_async_hooks`（同文件 `:198`、`:284`、`:369`）驱动下游派生计算。变更种类是删除。生命周期后果：`Ttl` 一路、`Cap` 的逐行一路与审计一路都调 `delete_in_tx`（同文件 `:190`、`:276`、`:361`），后果是附录 F `ERStorage::delete_in_tx` 一行「由谁决定」中由声明决定的全部对象；`Cap` 的窗口直删一路（同文件 `:244`）调 `delete_beyond_cap_window_in_tx`，后果是附录 F 该行「由谁决定」中由声明决定的对象。留存只选根行；这些对象可以落在没有留存策略的普通事实实体上。本行自己的部分：根行由声明（`Entity.retention`、`audit_retention_ttl_ms`）与调用方给的 `now_ms` 选出；窗口直删一路只在实体没有判别列、不做任何关系端点、没有指向它的外键时才走（同文件 `:121`–`:142`），所以这一路上附录 F 该行的带条件对象为空。没有调用方选定、落在声明之外的对象。编译器不对级联建模，登记为 OOS-06。调用方给的 `now_ms`、`batch_size` 是取值，`entity_names` 只能在 schema 已有的实体里收窄范围（同文件 `:437` 起校验）。按 P-1 口径 (a) 保留。 |
| TR-165 | (i) | `Scheduler::initialize_all_with_async_hooks` | `src/runtime/scheduler.mbt:1704` | 经 trait 派发；ERStorage::update_in_tx×2, ERStorage::update_relation_by_id_in_tx×2, trait dispatch×2, ERStorage::delete_in_tx×1 …(+2)；(iii) Scheduler 的公开方法（D-11） | 未归类 |  |
| TR-166 | (i) | `Scheduler::initialize_all` | `src/runtime/scheduler.mbt:1836` | 经调用；ERStorage::update_in_tx×2, ERStorage::update_relation_by_id_in_tx×2, trait dispatch×2, ERStorage::delete_in_tx×1 …(+2)；(iii) Scheduler 的公开方法（D-11） | 未归类 |  |
| TR-167 | (i) | `Scheduler::propagate_with_async_hooks` | `src/runtime/scheduler.mbt:1851` | 经调用；trait dispatch×3, ERStorage::update_in_tx×2, ERStorage::update_relation_by_id_in_tx×2, ERStorage::delete_in_tx×1 …(+2)；(iii) Scheduler 的公开方法（D-11） | 未归类 |  |
| TR-168 | (i) | `Scheduler::propagate` | `src/runtime/scheduler.mbt:2351` | 经调用；trait dispatch×3, ERStorage::update_in_tx×2, ERStorage::update_relation_by_id_in_tx×2, ERStorage::delete_in_tx×1 …(+2)；(iii) Scheduler 的公开方法（D-11） | 未归类 |  |

### 3.2 (ii) 交出句柄、且不在 3.1 的公开符号（两路差集补行）

| 编号 | 来源 | 符号 | 位置 | 到达的汇点 / 交出的句柄 | 归类 | 依据 |
|---|---|---|---|---|---|---|
| HX-001 | (ii) | `AsyncCleanupHookContext.storage` | `src/async_computations/pkg.generated.mbti:54` | 交出句柄：public-field | 本项关闭（处置：保留；前提：SW-001–SW-044 加闸，M-03） | 满足 1 节 (viii)-4 的共用条件。本行：`AsyncCleanupHookContext` 只由 `AsyncComputationEngine::cleanup_async_tasks`（TR-014）交给调用方传入的回调 `on_tasks_deleted`：`src/async_computations/engine.mbt:1265`–`:1272` 在框架的可重试事务里调用 `cleanup_single_task_table_in_tx`，后者在 `:1118`–`:1126` 构造上下文、`:1127` 调用回调；字段 `storage` 填的是内核持有的 `controller.storage`（`:1119`）。类型是 `pub(all) struct`（`src/async_computations/pkg.generated.mbti:53`），模块之外也能自己构造，但那要先有一个 `ERStorage`，不增加能力。按 1 节 (viii) 两组共用的归类口径（关闭落地之后被交出的句柄还剩的写）归类。3.6 的 SW-001–SW-044 是 `ERStorage` 的全部写方法（(vi)-4 机械派生），设计 D-03 给它们加 `@kernel.Cap` 参数（M-03 第 (1) 步）；之后经这个句柄只剩读与 3.7 的 SN-001–SN-007（只到达 DDL 或会话设置），都在调用方传入的 driver 或事务上。同一上下文的 `tx` 字段是另一行（HX-002），它带来的原始 SQL 不经这个句柄。所以本字段交出的写由 SW-001–SW-044 的加闸消除，不剩写；本字段不在任何删除或加闸清单上（设计 D-03 只给写方法加闸，F-7 把它列为句柄的来源之一）。不归 OOS-03 的理由：P-4 补充结论三把经 (c) 类句柄拿到的 `ERStorage` 的写在本项关闭（逐个写方法加闸），OOS-03 只记下这些句柄在 D-03 之后剩读与建表；已锁定的 HX-078 归 OOS-03，是因为它另交出内核的 `&DatabaseDriver`（可执行原始 SQL），本字段不带 driver，同一上下文里的事务连接是 HX-002。前提：SW-001–SW-044 加闸；本行在 M-07 第 (2) 步判为带前提、重新裁定。定向扫查（M-02 第 4 步）：经这个句柄另可经 HX-118 `ERStorage::blob_store`、HX-119 `ERStorage::ensure_blob_store` 取得大对象存储，其 `put`、`delete` 是汇点 S5（第 1 节 (ix)），`ERStorage` 经调用到达 S5 的方法都已是 SW 行（附录 C），还可经 HX-126 `ERStorage::set_blob_store` 改绑存储（第 1 节 (xii)），设计 D-16 (ii) 已把前两个访问器定为本项关闭、处置加闸（M-03），所以结论不变，前提另含 HX-118、HX-119 加闸，且 HX-126 归本项关闭、处置为删除、改为私有或加闸（契约 1 B (3a)；这三行本步未归类）。复核（M-02 第 5 步）：HX-118、HX-119 归本项关闭、处置加闸（设计 D-16 (ii)），HX-126 归本项关闭、处置删除（设计 D-17 (i)），都在 M-03；条件满足，结论不变，条件锁定解除。 |
| HX-002 | (ii) | `AsyncCleanupHookContext.tx` | `src/async_computations/pkg.generated.mbti:55` | 交出句柄：public-field | 范围外并已登记 | 满足 1 节 (viii)-4 的共用条件。本行：字段 `tx` 填的是 `cleanup_async_tasks`（TR-014）为每张任务表开的框架可重试事务（`src/async_computations/engine.mbt:1265`–`:1272` 交入，`:1120` 放进上下文），上下文经回调参数 `on_tasks_deleted` 交给调用方的代码（`:1127`）。持有 `&TransactionConn` 就能在内核的事务里执行任意 SQL，不经任何声明。按 1 节 (viii) 两组共用的归类口径（关闭落地之后被交出的句柄还剩的写）归类。本任务不关闭回调参数里的事务连接：它属 P-4 (c)，登记为评审账本 OOS-03（`docs/write-surface-closure/write-surface-closure-review.md` 第 16 行：开放扩展 trait 与回调参数里的事务连接，可执行原始 SQL，另立任务）。与已锁定的 HX-078 同一处置。 |
| HX-003 | (ii) | `AsyncComputationDef.resolve_target_ids` | `src/async_computations/pkg.generated.mbti:77` | 交出句柄：field-callback-param | 未归类 |  |
| HX-004 | (ii) | `AsyncComputationDef.compute` | `src/async_computations/pkg.generated.mbti:78` | 交出句柄：field-callback-param | 未归类 |  |
| HX-005 | (ii) | `AsyncComputationDef::new` | `src/async_computations/pkg.generated.mbti:81` | 交出句柄：callback-param,callback-param,callback-param | 未归类 |  |
| HX-006 | (ii) | `AsyncReturnContext.comp_ctx` | `src/async_computations/pkg.generated.mbti:140` | 交出句柄：public-field | 未归类 |  |
| HX-007 | (ii) | `ComputationCallbacks::register_dictionary_compute` | `src/computations/pkg.generated.mbti:52` | 交出句柄：callback-param | 未归类 |  |
| HX-008 | (ii) | `ComputationCallbacks::register_dictionary_incremental` | `src/computations/pkg.generated.mbti:53` | 交出句柄：callback-param | 未归类 |  |
| HX-009 | (ii) | `ComputationCallbacks::register_keyed_projection` | `src/computations/pkg.generated.mbti:55` | 交出句柄：callback-param | 未归类 |  |
| HX-010 | (ii) | `ComputationCallbacks::register_realtime_next` | `src/computations/pkg.generated.mbti:56` | 交出句柄：callback-param | 未归类 |  |
| HX-011 | (ii) | `ComputationCallbacks::register_realtime_value` | `src/computations/pkg.generated.mbti:57` | 交出句柄：callback-param | 未归类 |  |
| HX-012 | (ii) | `ComputationCallbacks::register_record_state_patch` | `src/computations/pkg.generated.mbti:58` | 交出句柄：callback-param | 未归类 |  |
| HX-013 | (ii) | `ComputationCallbacks::register_state_mutation` | `src/computations/pkg.generated.mbti:59` | 交出句柄：callback-param | 未归类 |  |
| HX-014 | (ii) | `ComputationCallbacks::register_state_target` | `src/computations/pkg.generated.mbti:60` | 交出句柄：callback-param | 未归类 |  |
| HX-015 | (ii) | `ComputationCallbacks::register_transform_data` | `src/computations/pkg.generated.mbti:63` | 交出句柄：callback-param | 未归类 |  |
| HX-016 | (ii) | `ComputationCallbacks::register_transform_event` | `src/computations/pkg.generated.mbti:64` | 交出句柄：callback-param | 未归类 |  |
| HX-017 | (ii) | `ComputationCallbacks::register_transform_event_property` | `src/computations/pkg.generated.mbti:65` | 交出句柄：callback-param | 未归类 |  |
| HX-018 | (ii) | `ComputationCallbacks::register_transform_event_target` | `src/computations/pkg.generated.mbti:66` | 交出句柄：callback-param | 未归类 |  |
| HX-019 | (ii) | `ComputationCallbacks::register_transform_property` | `src/computations/pkg.generated.mbti:67` | 交出句柄：callback-param | 未归类 |  |
| HX-020 | (ii) | `CustomComputationHandlers.compute_full` | `src/computations/pkg.generated.mbti:79` | 交出句柄：field-callback-param | 未归类 |  |
| HX-021 | (ii) | `CustomComputationHandlers.compute_incremental` | `src/computations/pkg.generated.mbti:80` | 交出句柄：field-callback-param | 未归类 |  |
| HX-022 | (ii) | `CustomComputationHandlers.apply_event` | `src/computations/pkg.generated.mbti:81` | 交出句柄：field-callback-param | 未归类 |  |
| HX-023 | (ii) | `CustomComputationHandlers.resolve_target_ids` | `src/computations/pkg.generated.mbti:82` | 交出句柄：field-callback-param | 未归类 |  |
| HX-024 | (ii) | `CustomComputationHandlers::new` | `src/computations/pkg.generated.mbti:84` | 交出句柄：callback-param,callback-param,callback-param,callback-param | 未归类 |  |
| HX-025 | (ii) | `type CustomEventFn` | `src/computations/pkg.generated.mbti:268` | 交出句柄：callback-type-param；根门面同名重导出 src/pkg.generated.mbti:455 | 未归类 |  |
| HX-026 | (ii) | `type CustomFullFn` | `src/computations/pkg.generated.mbti:270` | 交出句柄：callback-type-param；根门面同名重导出 src/pkg.generated.mbti:457 | 未归类 |  |
| HX-027 | (ii) | `type CustomIncrementalFn` | `src/computations/pkg.generated.mbti:272` | 交出句柄：callback-type-param；根门面同名重导出 src/pkg.generated.mbti:461 | 未归类 |  |
| HX-028 | (ii) | `type CustomTargetFn` | `src/computations/pkg.generated.mbti:276` | 交出句柄：callback-type-param；根门面同名重导出 src/pkg.generated.mbti:469 | 未归类 |  |
| HX-029 | (ii) | `type DictionaryComputeFn` | `src/computations/pkg.generated.mbti:278` | 交出句柄：callback-type-param；根门面同名重导出 src/pkg.generated.mbti:499 | 未归类 |  |
| HX-030 | (ii) | `type DictionaryIncrementalFn` | `src/computations/pkg.generated.mbti:280` | 交出句柄：callback-type-param；根门面同名重导出 src/pkg.generated.mbti:501 | 未归类 |  |
| HX-031 | (ii) | `type KeyedProjectionFn` | `src/computations/pkg.generated.mbti:284` | 交出句柄：callback-type-param；根门面同名重导出 src/pkg.generated.mbti:667 | 未归类 |  |
| HX-032 | (ii) | `type RealTimeNextFn` | `src/computations/pkg.generated.mbti:286` | 交出句柄：callback-type-param；根门面同名重导出 src/pkg.generated.mbti:879 | 未归类 |  |
| HX-033 | (ii) | `type RealTimeValueFn` | `src/computations/pkg.generated.mbti:288` | 交出句柄：callback-type-param；根门面同名重导出 src/pkg.generated.mbti:883 | 未归类 |  |
| HX-034 | (ii) | `type RecordStatePatchFn` | `src/computations/pkg.generated.mbti:290` | 交出句柄：callback-type-param；根门面同名重导出 src/pkg.generated.mbti:905 | 未归类 |  |
| HX-035 | (ii) | `type StateMutationFn` | `src/computations/pkg.generated.mbti:292` | 交出句柄：callback-type-param；根门面同名重导出 src/pkg.generated.mbti:1025 | 未归类 |  |
| HX-036 | (ii) | `type StateTargetFn` | `src/computations/pkg.generated.mbti:294` | 交出句柄：callback-type-param；根门面同名重导出 src/pkg.generated.mbti:1029 | 未归类 |  |
| HX-037 | (ii) | `type TransformDataFn` | `src/computations/pkg.generated.mbti:298` | 交出句柄：callback-type-param；根门面同名重导出 src/pkg.generated.mbti:1077 | 未归类 |  |
| HX-038 | (ii) | `type TransformEventFn` | `src/computations/pkg.generated.mbti:300` | 交出句柄：callback-type-param；根门面同名重导出 src/pkg.generated.mbti:1079 | 未归类 |  |
| HX-039 | (ii) | `type TransformEventPropertyFn` | `src/computations/pkg.generated.mbti:302` | 交出句柄：callback-type-param；根门面同名重导出 src/pkg.generated.mbti:1081 | 未归类 |  |
| HX-040 | (ii) | `type TransformEventTargetFn` | `src/computations/pkg.generated.mbti:304` | 交出句柄：callback-type-param；根门面同名重导出 src/pkg.generated.mbti:1083 | 未归类 |  |
| HX-041 | (ii) | `type TransformPropertyFn` | `src/computations/pkg.generated.mbti:306` | 交出句柄：callback-type-param；根门面同名重导出 src/pkg.generated.mbti:1087 | 未归类 |  |
| HX-042 | (ii) | `with_isolated_pg_db` | `src/driver/pkg.generated.mbti:20` | 交出句柄：callback-param；根门面同名重导出 src/pkg.generated.mbti:216 | 范围外并已登记 | 满足 1 节 (viii)-2 的共用条件。本行：`src/driver/pg_common.mbt:461`–`:515`：从环境变量 `AXIOM_PG_URL` 等取测试库基址（`test_pg_base_url()`，`:466`，定义在 `:391`），新建一个 `axiom_test_` 前缀的空库（`:493`），用 `PostgresDriver::open` 在它上面开一个 driver（`:503`）交给回调（`:509`），结束后删库（`:513`）。交出的 driver 是本函数替调用方新开的，连着一个刚建的空库，没有任何内核对象持有它；调用方要让内核在其上运行，得自己把它交给 `Controller::new`，那就是应用自带的 driver。根门面的同名重导出（`src/pkg.generated.mbti:216`）并入本行。归评审账本 OOS-05（应用自带 driver 上的原始 SQL，`docs/write-surface-closure/write-surface-closure-review.md` 第 18 行），即 P-4 补充结论一所定的 P-14 (ii) 残余。 |
| HX-043 | (ii) | `with_transaction` | `src/driver/pkg.generated.mbti:22` | 交出句柄：callback-param；根门面同名重导出 src/pkg.generated.mbti:218 | 本项关闭（处置：加闸） | 满足 1 节 (viii)-2 的共用条件，但归类不凭它：P-4 (a) 点名本符号。本行：`src/driver/traits.mbt:45`–`:59`：在调用方给的 driver 上开事务（`:50`），把 `&TransactionConn` 交给回调（`:56`），再提交（`:57`）；它不比调用方直接调同一 driver 的 `begin_transaction`（HX-047）多给能力。P-4 补充结论一定为撤出根门面（`src/pkg.generated.mbti:218` 的重导出）并做到模块之外不可调用。处置：设计 D-03，加 `@kernel.Cap` 参数并撤出根门面，M-03 第 (2) 步。 |
| HX-044 | (ii) | `PostgresDriver::open` | `src/driver/pkg.generated.mbti:93` | 交出句柄：returns | 范围外并已登记 | 满足 1 节 (viii)-2 的共用条件。本行：按调用方给的 `url` 新开连接池并返回（`src/driver/pg_native.mbt:524`、`src/driver/pg_js.mbt:652`）。交出的 driver 由应用自己打开、连到应用指定的库；应用把它交给 `Controller::new`（`src/runtime/pkg.generated.mbti:398`）之后仍持有它。归评审账本 OOS-05（应用自带 driver 上的原始 SQL，`docs/write-surface-closure/write-surface-closure-review.md` 第 18 行），即 P-4 补充结论一所定的 P-14 (ii) 残余。 |
| HX-045 | (ii) | `SqliteDriver::open` | `src/driver/pkg.generated.mbti:129` | 交出句柄：returns | 范围外并已登记 | 满足 1 节 (viii)-2 的共用条件。本行：按调用方给的 `path` 打开 SQLite 库并返回（`src/driver/sqlite_native.mbt:162`、`src/driver/sqlite_js.mbt:307`）。交出的 driver 由应用自己打开、连到应用指定的文件；应用把它交给 `Controller::new` 之后仍持有它。归评审账本 OOS-05（应用自带 driver 上的原始 SQL，`docs/write-surface-closure/write-surface-closure-review.md` 第 18 行），即 P-4 补充结论一所定的 P-14 (ii) 残余。 |
| HX-046 | (ii) | `SqliteDriver::open_memory` | `src/driver/pkg.generated.mbti:130` | 交出句柄：returns | 范围外并已登记 | 满足 1 节 (viii)-2 的共用条件。本行：新开一个内存库，方法体只有 `SqliteDriver::open(":memory:")`（`src/driver/sqlite_native.mbt:156`、`src/driver/sqlite_js.mbt:301`），在 HX-045 之上不多给任何东西。交出的 driver 由应用自己打开；应用把它交给 `Controller::new` 之后仍持有它。归评审账本 OOS-05（应用自带 driver 上的原始 SQL，`docs/write-surface-closure/write-surface-closure-review.md` 第 18 行），即 P-4 补充结论一所定的 P-14 (ii) 残余。 |
| HX-047 | (ii) | `trait DatabaseDriver::begin_transaction` | `src/driver/pkg.generated.mbti:147` | 交出句柄：returns | 范围外并已登记 | 满足 1 节 (viii)-2 的共用条件。本行：`pub(open)` trait 的方法（`DatabaseDriver`，`src/driver/traits.mbt:25`），在 `Self` 上开事务并返回事务连接。能调用它的是已持有该 driver 的一方，它不扩大持有者的能力：持有者本可直接调同一 trait 的 `execute`、`query`（`src/driver/pkg.generated.mbti:145`–`:146`）。内核把自己持有的 driver 交出去的公开符号（例如 HX-054）各有自己的行，按各自的依据归类，不在本行。归评审账本 OOS-05（应用自带 driver 上的原始 SQL，`docs/write-surface-closure/write-surface-closure-review.md` 第 18 行），即 P-4 补充结论一所定的 P-14 (ii) 残余。 |
| HX-048 | (ii) | `trait DatabaseDriver::commit` | `src/driver/pkg.generated.mbti:148` | 交出句柄：open-trait-method-param | 范围外并已登记 | 满足 1 节 (viii)-2 的共用条件。本行：`pub(open)` trait 的方法参数交出 `&TransactionConn`，收到它的是 `DatabaseDriver` 的实现方。实现方就是 driver 本身，已能在 `execute`、`query`（`src/driver/pkg.generated.mbti:145`–`:146`）上执行任意 SQL；参数里的事务连接不给它更多能力。应用可以自己实现这个 trait，这正是 OOS-05 登记的对象。归评审账本 OOS-05（应用自带 driver 上的原始 SQL，`docs/write-surface-closure/write-surface-closure-review.md` 第 18 行），即 P-4 补充结论一所定的 P-14 (ii) 残余。 |
| HX-049 | (ii) | `trait DatabaseDriver::rollback` | `src/driver/pkg.generated.mbti:149` | 交出句柄：open-trait-method-param | 范围外并已登记 | 满足 1 节 (viii)-2 的共用条件。本行：`pub(open)` trait 的方法参数交出 `&TransactionConn`，收到它的是 `DatabaseDriver` 的实现方，用来回滚该事务。实现方就是 driver 本身，已能在 `execute`、`query`（`src/driver/pkg.generated.mbti:145`–`:146`）上执行任意 SQL；参数里的事务连接不给它更多能力。应用可以自己实现这个 trait，这正是 OOS-05 登记的对象。归评审账本 OOS-05（应用自带 driver 上的原始 SQL，`docs/write-surface-closure/write-surface-closure-review.md` 第 18 行），即 P-4 补充结论一所定的 P-14 (ii) 残余。 |
| HX-050 | (ii) | `FaultInjectingDriver::inner` | `src/migration/pkg.generated.mbti:359` | 交出句柄：returns | 范围外并已登记 | 满足 1 节 (viii)-4 的共用条件。本行：`src/migration/fault_injector.mbt:473`–`:477` 返回私有字段 `inner`（`:381`）。该字段只在 `FaultInjectingDriver::wrap` 里由调用方给的 driver 赋值（`:394`–`:421`，`:405`）；类型是含私有字段的 `pub struct`（`:380`–`:383`），只经 `wrap`（HX-051）取得。内核的非测试代码不调用 `wrap`（`git grep -n -E 'FaultInjectingDriver::wrap\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'` → 只有定义行 `:394`）。所以本方法交回的总是调用方自己交给 `wrap` 的 driver，不是内核持有的对象。按 1 节 (viii) 两组共用的归类口径（关闭落地之后被交出的句柄还剩的写）归类。剩下的是应用自带 driver 上的原始 SQL，归评审账本 OOS-05（`docs/write-surface-closure/write-surface-closure-review.md` 第 18 行），即 P-4 补充结论一所定的 P-14 (ii) 残余。 |
| HX-051 | (ii) | `FaultInjectingDriver::wrap` | `src/migration/pkg.generated.mbti:363` | 交出句柄：returns | 范围外并已登记 | 满足 1 节 (viii)-4 的共用条件。本行：`src/migration/fault_injector.mbt:394`–`:421` 用调用方给的 `inner` driver 与故障注入配置构造包装（`:405`），返回类型写作 `Self`（第 9 圈卡片 3 的 `Self` 位置核对里它是 9 处之一）。包装的 `DatabaseDriver` 实现（`:538`–`:629`）把查询、执行、开事务等转给 `inner`，只在配置的位置注入故障。内核的非测试代码不调用本函数（检索同 HX-050）；根门面重导出类型 `FaultInjectingDriver`（`src/facade.mbt:505`）。交出的包装能做的就是调用方自己的 driver 能做的。按 1 节 (viii) 两组共用的归类口径（关闭落地之后被交出的句柄还剩的写）归类。剩下的是应用自带 driver 上的原始 SQL，归评审账本 OOS-05（`docs/write-surface-closure/write-surface-closure-review.md` 第 18 行），即 P-4 补充结论一所定的 P-14 (ii) 残余。 |
| HX-052 | (ii) | `ComputationContext::new` | `src/runtime/pkg.generated.mbti:235` | 交出句柄：returns | 内核跨包管道 | 满足 1 节 (viii)-10 的共用条件。本行：`src/runtime/protocol.mbt:138`–`:156`：用调用方给的 `storage`、`tx`、`now_ms`、`hooks` 与 `active_owner` 构造上下文并返回（`src/runtime/pkg.generated.mbti:235`）；自身不写，不对照任何声明。它交出的上下文的属主由调用方任选（`ComputationTarget` 是 `pub(all)`，同文件 `:320`），属主守卫写方法（1 节 (viii)-9）对这个属主一律放行，所以经它取得的上下文能写调用方选定的任何实体、关系、全局键或列，写集不由声明确定。非测试调用点 6 处，在三个包：`src/async_computations/engine.mbt:820`，`src/computations/scoped_sequence.mbt:2323`、`:2400`，`src/migration/keyset_batch.mbt:1582`、`:1678`、`src/migration/recompute_executor.mbt:4207`；另有同包的 `src/runtime/scheduler.mbt:1712`（`git grep -n -E 'ComputationContext::new\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'` → 8 行，含定义 `src/runtime/protocol.mbt:138`）。它因包边界而公开，是内核跨包管道。处置：任务文件 P-4 (b) 与立项期补充结论二（`docs/write-surface-closure/write-surface-closure-task.md` 第 498 行）定为模块之外不可调用；设计 D-04 的已知成员，加能力参数（M-04 第 (2) 步），内核内的调用方铸造能力。同一函数作为定属主位置另成 SC-010 一行，本行只管它交出上下文这一面。 |
| HX-053 | (ii) | `Controller.storage` | `src/runtime/pkg.generated.mbti:358` | 交出句柄：public-field | 本项关闭（处置：改为私有） | 满足 1 节 (viii)-4 的共用条件。本行：`src/runtime/controller.mbt:1050` 的公开只读字段，值是 `Controller::new` 按 schema 为本控制器构造的 `ERStorage`（`:1099`）。在本提交上，它与 `Controller::driver()`（HX-054）组合即可不经声明写基础事实（F-5 的写法，句柄换成内核持有的那一个）。P-4 (a) 点名本符号；设计 D-03：改为私有字段，另设带 `@kernel.Cap` 参数的访问器，M-03 第 (2) 步。处置是改为私有，由契约 1 B (2) 核对。它不依赖 SW-001–SW-044 的加闸才成立：字段从模块之外的 `.mbti` 中消失。 |
| HX-054 | (ii) | `Controller::driver` | `src/runtime/pkg.generated.mbti:381` | 交出句柄：returns | 本项关闭（处置：加闸） | 满足 1 节 (viii)-4 的共用条件。本行：`src/runtime/controller.mbt:1455`–`:1457` 返回控制器的主 driver（`Controller::new` 的参数 `driver`，`:1091`）。经它可以执行原始 SQL、开事务。拿到一个不是自己构造的 `Controller` 的代码（HX-082 `ManagedRuntime.controller`、HX-083 `MigrationHandlerContext.controller`）经它拿到的不是自己开的 driver（设计 D-05）。P-4 (a) 点名本符号；设计 D-03：加 `@kernel.Cap` 参数，M-03 第 (2) 步；内核内的调用方铸造能力。 |
| HX-055 | (ii) | `Controller::read_replica_driver` | `src/runtime/pkg.generated.mbti:407` | 交出句柄：returns | 本项关闭（处置：加闸） | 满足 1 节 (viii)-4 的共用条件。本行：`src/runtime/controller.mbt:1145`–`:1149` 返回控制器持有的只读副本 driver；它来自 `Controller::new` 的参数 `read_replica_driver`（`:1095`）或 `Controller::set_read_replica_driver`（`:1136`–`:1141`），内核只在只读查询的路由里用它（`:3849` 起）。经它可以执行原始 SQL，副本 driver 也可以就是主库的 driver。与 HX-054 同形：拿到一个不是自己构造的 `Controller` 的代码经它拿到的不是自己开的 driver（设计 D-05），所以不归 OOS-05。设计 D-15（主 agent 依 P-15 代定，回答本步工作者的问题）：与 `driver()` 同样关闭，M-03 加 `@kernel.Cap` 参数，与 D-03 的 `driver()` 在同一步。 |
| HX-056 | (ii) | `Controller::register_action` | `src/runtime/pkg.generated.mbti:410` | 交出句柄：callback-param | 交互之内的写（属第 2、3 项） | 满足 1 节 (viii)-3 的共用条件。本行：`src/runtime/controller.mbt:1204`–`:1219` 只按调用方给的交互名存处理器（`:1218`），名字对应的交互是 `ActionKind::Get` 时拒绝（`:1209`–`:1217`）；方法体不写库，也不调用处理器。处理器只在派发尝试 `Controller::execute_dispatch_attempt_in_tx_inner`（`:3171` 起）里被取出：该函数收到的是已解析的交互声明（参数 `interaction : @core.Interaction`，`:3174`），按它的名字（`:3188`）取处理器（`:3381`），并在派发事务上构造 `ActionWriteContext` 交给它（`:3383` 起）；注册的名字不对应已声明交互的处理器不会被取到。交出的 `ActionWriteContext` 是含私有字段的 `pub struct`（`src/runtime/pkg.generated.mbti:71`），只经本行取得（(viii)-1 (b)）。它到达写汇点的方法是 TR-113–TR-121（(viii)-3 (b)），本项不删除其中任何一个（P-14 (i)）。按 1 节 (viii) 两组共用的归类口径（关闭落地之后被交出的句柄还剩的写）归类。关闭落地之后剩下的写仍是 TR-113–TR-121，都只在所派发交互的处理器里可用，属第 2、3 项要建立的交互写集声明与决策钩子。TR-120、TR-121 的已复现缺陷登记为 OOS-08、OOS-10，修复按 P-9 归第 2 项，不改变这一归属。与已锁定的 TR-115 同类。 |
| HX-057 | (ii) | `Controller::register_post_commit` | `src/runtime/pkg.generated.mbti:422` | 交出句柄：callback-param | 未归类 |  |
| HX-058 | (ii) | `Controller::register_transactional_audit_callback` | `src/runtime/pkg.generated.mbti:426` | 交出句柄：callback-param | 本项关闭（处置：保留；前提：TR-098、TR-099 删除，M-06） | 满足 1 节 (viii)-3 的共用条件。本行：`src/runtime/audit.mbt:338`–`:344` 只把回调存入列表（`:343`），方法体不写库；`name` 是回调自己的名字，不筛选交互。回调由 `Controller::run_transactional_audit_callbacks_in_tx`（`:595`）在 `TransactionalAudit` 交互的派发事务与业务事务提交前调用（出处：`git grep -n -E 'run_transactional_audit_callbacks_in_tx\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'`，3 行，含定义），收到 `TransactionalAuditContext`（含私有字段的 `pub struct`，`src/runtime/pkg.generated.mbti:826`，模块之外造不出）。该类型到达写汇点的方法只有 TR-098、TR-099（(viii)-3 (b)），两行归本项关闭，在 M-06 第 (2)–(3) 步删除（设计 D-06）；其余公开方法（`src/runtime/pkg.generated.mbti:839`–`:851`）是读、时间与隔离级，其中 `dispatch` 的方法体只抛 `NestedDispatch`（`src/runtime/audit.mbt:230`–`:244`）。按 1 节 (viii) 两组共用的归类口径（关闭落地之后被交出的句柄还剩的写）归类。关闭落地之后交出的上下文不剩任何写，回调成为只读观察者，仍可抛错中止事务；本符号按 P-3 立项期补充结论与设计 D-06 保留，它交出的写由 TR-098、TR-099 的删除消除。前提：TR-098、TR-099 删除；本行在 M-07 第 (2) 步判为带前提、重新裁定。定向扫查（M-02 第 4 步）：`TransactionalAuditContext` 经调用到达写汇点（含 S5）的方法仍只有 TR-098、TR-099（附录 C），派生的句柄基础集上没有以它为接收者的新增交出位置（附录 D），所以结论不变。 |
| HX-059 | (ii) | `Controller::run_in_retryable_framework_transaction` | `src/runtime/pkg.generated.mbti:432` | 交出句柄：callback-param | 内核跨包管道 | `src/runtime/controller.mbt:1500`：把框架事务的 `&TransactionConn` 交给调用方闭包 `f`，闭包里可执行任意 SQL；本身不对照任何声明。非测试调用点 14 处，在两个包：`src/async_computations` 13 处（`engine.mbt` 3、`external_process.mbt` 1、`scheduled_trigger.mbt` 9），`src/computations` 1 处（`scoped_sequence.mbt`）。出处：`git grep -n -E '\.run_in_retryable_framework_transaction\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' \| cut -d: -f2 \| sort \| uniq -c`。处置：设计 D-04 的已知成员，P-4 (b) 一律加能力参数（M-04 第 1 步）。 |
| HX-060 | (ii) | `Controller::run_in_storage_transaction` | `src/runtime/pkg.generated.mbti:433` | 交出句柄：callback-param | 本项关闭（处置：删除） | 满足 1 节 (viii)-3 的共用条件。本行：`src/runtime/business_transaction.mbt:1604`–`:1638` 在 Controller 自己的 driver 上开一个调用方选隔离级的事务（`with_hooked_transaction`，`:1614`），构造 `StorageTransactionScope`（`:1615`–`:1621`）交给回调（`:1623`），不带交互名；方法体自身不经汇点追踪到达写汇点。交出的作用域到达写汇点的方法是 TR-109、TR-110（(viii)-3 (b)），归本项关闭；作用域的 `dispatch` 只抛 `DispatchInNonBtTransaction`（`:1399`–`:1414`），`run_in_business_transaction` 从不调用回调（HX-061）。设计 D-06 点名删除本符号，连同 `StorageTransactionScope` 类型与根门面对它的重导出（`src/pkg.generated.mbti:1053`），依据 P-3 结论；M-06 第 (1) 步。删除型处置，由契约 1 B (2) 核对。 |
| HX-061 | (ii) | `StorageTransactionScope::run_in_business_transaction` | `src/runtime/pkg.generated.mbti:771` | 交出句柄：callback-param | 本项关闭（处置：删除） | 满足 1 节 (viii)-3 的共用条件。本行：`src/runtime/business_transaction.mbt:1419`–`:1432` 的方法体从不调用回调 `_f`，只抛 `BusinessTransactionBoundary`（`NestedStorageTransaction`）；签名上交出 `BusinessTransactionScope`，运行时什么也不交出。接收者 `StorageTransactionScope` 是含私有字段的 `pub struct`（`src/runtime/pkg.generated.mbti:757`），只经 `Controller::run_in_storage_transaction`（`:433`，HX-060）取得。设计 D-06 删除 `StorageTransactionScope` 类型（P-3 结论），本方法随类型删除，M-06 第 (1) 步。删除型处置，由契约 1 B (2) 核对。 |
| HX-062 | (ii) | `trait AsyncTaskLifecycleHook::on_setup` | `src/runtime/pkg.generated.mbti:861` | 交出句柄：open-trait-method-param | 未归类 |  |
| HX-063 | (ii) | `trait AsyncTaskLifecycleHook::on_sync_output_produced` | `src/runtime/pkg.generated.mbti:863` | 交出句柄：open-trait-method-param | 范围外并已登记 | 裁定：第 32 圈，位置取自 de04ad1。（M-03 第 (4) 步 A 批；该提交的 `src/` 与 `49bba66` 相同，命令输出见 `evidence/cycle-32/premises.txt`）共用条件（premises.txt 第 (7) 节）：本组各行是 `pub(open)` trait（`src/runtime/pkg.generated.mbti:861` `AsyncTaskLifecycleHook`、`:889` `PiiErasureHook`、`:905` `RuntimeHook`）的方法，参数里可写的只有内核的事务连接 `&@driver.TransactionConn`，其余参数的类型都不在句柄基础集（第 1 节 (x)）里：字符串、`ComputationTarget`（`:321` 起，变体只含字符串）、`@json.Json`、事件数组（`before_commit` 收到的是派发中的事件数组本身，`src/runtime/controller.mbt:3755`）、`PiiErasureMode`、`PiiErasureHookContext`（`src/runtime/pkg.generated.mbti:593` 起，`pub(all)`，只有值字段）。钩子由不带能力参数的 `register_async_hook`、`register_hook`、`register_pii_erasure_hook`（`:413`、`:420`、`:421`）注册，内核在自己的事务里调用它们。持有事务连接就能在内核的事务里执行任意 SQL，不经任何声明；本任务不关闭开放 trait 与回调参数里的事务连接：它属 P-4 (c)，登记为评审账本 OOS-03（`docs/write-surface-closure/write-surface-closure-review.md` 第 16 行），另立任务。按契约 1 C 类「只交出句柄」一条，剩下的写是原始 SQL；按「前提随结论」，只交出事务连接的行不因别的行关闭而改变，不带前提。与已锁定的 HX-002、HX-078 同一处置。本行：`src/runtime/pkg.generated.mbti:864` `on_sync_output_produced(Self, &@driver.TransactionConn, String, ComputationTarget, String?)`；内核调用点之一 `src/runtime/scheduler.mbt:1534`（第 (7) 节）。HX-063–HX-065、HX-071、HX-072、HX-075 六行是孪生行：依据只在符号、`文件:行` 与第 (7) 节同一组命令给出的签名和调用点上不同，合计 1 个判断。不带前提。与暂定类别（规则 C1）相同。 |
| HX-064 | (ii) | `trait AsyncTaskLifecycleHook::on_async_scheduled` | `src/runtime/pkg.generated.mbti:864` | 交出句柄：open-trait-method-param | 范围外并已登记 | 裁定：第 32 圈，位置取自 de04ad1。（M-03 第 (4) 步 A 批；该提交的 `src/` 与 `49bba66` 相同，命令输出见 `evidence/cycle-32/premises.txt`）共用条件（premises.txt 第 (7) 节）：本组各行是 `pub(open)` trait（`src/runtime/pkg.generated.mbti:861` `AsyncTaskLifecycleHook`、`:889` `PiiErasureHook`、`:905` `RuntimeHook`）的方法，参数里可写的只有内核的事务连接 `&@driver.TransactionConn`，其余参数的类型都不在句柄基础集（第 1 节 (x)）里：字符串、`ComputationTarget`（`:321` 起，变体只含字符串）、`@json.Json`、事件数组（`before_commit` 收到的是派发中的事件数组本身，`src/runtime/controller.mbt:3755`）、`PiiErasureMode`、`PiiErasureHookContext`（`src/runtime/pkg.generated.mbti:593` 起，`pub(all)`，只有值字段）。钩子由不带能力参数的 `register_async_hook`、`register_hook`、`register_pii_erasure_hook`（`:413`、`:420`、`:421`）注册，内核在自己的事务里调用它们。持有事务连接就能在内核的事务里执行任意 SQL，不经任何声明；本任务不关闭开放 trait 与回调参数里的事务连接：它属 P-4 (c)，登记为评审账本 OOS-03（`docs/write-surface-closure/write-surface-closure-review.md` 第 16 行），另立任务。按契约 1 C 类「只交出句柄」一条，剩下的写是原始 SQL；按「前提随结论」，只交出事务连接的行不因别的行关闭而改变，不带前提。与已锁定的 HX-002、HX-078 同一处置。本行：`src/runtime/pkg.generated.mbti:865` `on_async_scheduled(Self, &@driver.TransactionConn, String, ComputationTarget, String?, @json.Json)`；内核调用点之一 `src/runtime/scheduler.mbt:1529`（第 (7) 节）。HX-063–HX-065、HX-071、HX-072、HX-075 六行是孪生行：依据只在符号、`文件:行` 与第 (7) 节同一组命令给出的签名和调用点上不同，合计 1 个判断。不带前提。与暂定类别（规则 C1）相同。 |
| HX-065 | (ii) | `trait AsyncTaskLifecycleHook::on_mutations_propagated` | `src/runtime/pkg.generated.mbti:865` | 交出句柄：open-trait-method-param | 范围外并已登记 | 裁定：第 32 圈，位置取自 de04ad1。（M-03 第 (4) 步 A 批；该提交的 `src/` 与 `49bba66` 相同，命令输出见 `evidence/cycle-32/premises.txt`）共用条件（premises.txt 第 (7) 节）：本组各行是 `pub(open)` trait（`src/runtime/pkg.generated.mbti:861` `AsyncTaskLifecycleHook`、`:889` `PiiErasureHook`、`:905` `RuntimeHook`）的方法，参数里可写的只有内核的事务连接 `&@driver.TransactionConn`，其余参数的类型都不在句柄基础集（第 1 节 (x)）里：字符串、`ComputationTarget`（`:321` 起，变体只含字符串）、`@json.Json`、事件数组（`before_commit` 收到的是派发中的事件数组本身，`src/runtime/controller.mbt:3755`）、`PiiErasureMode`、`PiiErasureHookContext`（`src/runtime/pkg.generated.mbti:593` 起，`pub(all)`，只有值字段）。钩子由不带能力参数的 `register_async_hook`、`register_hook`、`register_pii_erasure_hook`（`:413`、`:420`、`:421`）注册，内核在自己的事务里调用它们。持有事务连接就能在内核的事务里执行任意 SQL，不经任何声明；本任务不关闭开放 trait 与回调参数里的事务连接：它属 P-4 (c)，登记为评审账本 OOS-03（`docs/write-surface-closure/write-surface-closure-review.md` 第 16 行），另立任务。按契约 1 C 类「只交出句柄」一条，剩下的写是原始 SQL；按「前提随结论」，只交出事务连接的行不因别的行关闭而改变，不带前提。与已锁定的 HX-002、HX-078 同一处置。本行：`src/runtime/pkg.generated.mbti:866` `on_mutations_propagated(Self, &@driver.TransactionConn, Array[@storage.RecordMutationEvent])`；内核调用点之一 `src/runtime/scheduler.mbt:2355`（第 (7) 节）。HX-063–HX-065、HX-071、HX-072、HX-075 六行是孪生行：依据只在符号、`文件:行` 与第 (7) 节同一组命令给出的签名和调用点上不同，合计 1 个判断。不带前提。与暂定类别（规则 C1）相同。 |
| HX-066 | (ii) | `trait ComputationHandle::resolve_target_ids` | `src/runtime/pkg.generated.mbti:881` | 交出句柄：open-trait-method-param | 未归类 |  |
| HX-067 | (ii) | `trait ComputationHandle::compute_full` | `src/runtime/pkg.generated.mbti:882` | 交出句柄：open-trait-method-param | 未归类 |  |
| HX-068 | (ii) | `trait ComputationHandle::compute_incremental` | `src/runtime/pkg.generated.mbti:883` | 交出句柄：open-trait-method-param | 未归类 |  |
| HX-069 | (ii) | `trait ComputationHandle::compute_batch_incremental` | `src/runtime/pkg.generated.mbti:884` | 交出句柄：open-trait-method-param | 未归类 |  |
| HX-070 | (ii) | `trait ComputationHandle::apply_event` | `src/runtime/pkg.generated.mbti:885` | 交出句柄：open-trait-method-param | 未归类 |  |
| HX-071 | (ii) | `trait PiiErasureHook::on_erase_subject` | `src/runtime/pkg.generated.mbti:889` | 交出句柄：open-trait-method-param | 范围外并已登记 | 裁定：第 32 圈，位置取自 de04ad1。（M-03 第 (4) 步 A 批；该提交的 `src/` 与 `49bba66` 相同，命令输出见 `evidence/cycle-32/premises.txt`）共用条件（premises.txt 第 (7) 节）：本组各行是 `pub(open)` trait（`src/runtime/pkg.generated.mbti:861` `AsyncTaskLifecycleHook`、`:889` `PiiErasureHook`、`:905` `RuntimeHook`）的方法，参数里可写的只有内核的事务连接 `&@driver.TransactionConn`，其余参数的类型都不在句柄基础集（第 1 节 (x)）里：字符串、`ComputationTarget`（`:321` 起，变体只含字符串）、`@json.Json`、事件数组（`before_commit` 收到的是派发中的事件数组本身，`src/runtime/controller.mbt:3755`）、`PiiErasureMode`、`PiiErasureHookContext`（`src/runtime/pkg.generated.mbti:593` 起，`pub(all)`，只有值字段）。钩子由不带能力参数的 `register_async_hook`、`register_hook`、`register_pii_erasure_hook`（`:413`、`:420`、`:421`）注册，内核在自己的事务里调用它们。持有事务连接就能在内核的事务里执行任意 SQL，不经任何声明；本任务不关闭开放 trait 与回调参数里的事务连接：它属 P-4 (c)，登记为评审账本 OOS-03（`docs/write-surface-closure/write-surface-closure-review.md` 第 16 行），另立任务。按契约 1 C 类「只交出句柄」一条，剩下的写是原始 SQL；按「前提随结论」，只交出事务连接的行不因别的行关闭而改变，不带前提。与已锁定的 HX-002、HX-078 同一处置。本行：`src/runtime/pkg.generated.mbti:890` `on_erase_subject(Self, &@driver.TransactionConn, String, String, PiiErasureMode)`；内核调用点之一 `src/runtime/protocol.mbt:1653`（第 (7) 节）。HX-063–HX-065、HX-071、HX-072、HX-075 六行是孪生行：依据只在符号、`文件:行` 与第 (7) 节同一组命令给出的签名和调用点上不同，合计 1 个判断。不带前提。与暂定类别（规则 C1）相同。 |
| HX-072 | (ii) | `trait PiiErasureHook::on_erase_subject_with_context` | `src/runtime/pkg.generated.mbti:890` | 交出句柄：open-trait-method-param | 范围外并已登记 | 裁定：第 32 圈，位置取自 de04ad1。（M-03 第 (4) 步 A 批；该提交的 `src/` 与 `49bba66` 相同，命令输出见 `evidence/cycle-32/premises.txt`）共用条件（premises.txt 第 (7) 节）：本组各行是 `pub(open)` trait（`src/runtime/pkg.generated.mbti:861` `AsyncTaskLifecycleHook`、`:889` `PiiErasureHook`、`:905` `RuntimeHook`）的方法，参数里可写的只有内核的事务连接 `&@driver.TransactionConn`，其余参数的类型都不在句柄基础集（第 1 节 (x)）里：字符串、`ComputationTarget`（`:321` 起，变体只含字符串）、`@json.Json`、事件数组（`before_commit` 收到的是派发中的事件数组本身，`src/runtime/controller.mbt:3755`）、`PiiErasureMode`、`PiiErasureHookContext`（`src/runtime/pkg.generated.mbti:593` 起，`pub(all)`，只有值字段）。钩子由不带能力参数的 `register_async_hook`、`register_hook`、`register_pii_erasure_hook`（`:413`、`:420`、`:421`）注册，内核在自己的事务里调用它们。持有事务连接就能在内核的事务里执行任意 SQL，不经任何声明；本任务不关闭开放 trait 与回调参数里的事务连接：它属 P-4 (c)，登记为评审账本 OOS-03（`docs/write-surface-closure/write-surface-closure-review.md` 第 16 行），另立任务。按契约 1 C 类「只交出句柄」一条，剩下的写是原始 SQL；按「前提随结论」，只交出事务连接的行不因别的行关闭而改变，不带前提。与已锁定的 HX-002、HX-078 同一处置。本行：`src/runtime/pkg.generated.mbti:891` `on_erase_subject_with_context(Self, &@driver.TransactionConn, PiiErasureHookContext)`；内核调用点之一 `src/runtime/controller.mbt:1453`（第 (7) 节）。HX-063–HX-065、HX-071、HX-072、HX-075 六行是孪生行：依据只在符号、`文件:行` 与第 (7) 节同一组命令给出的签名和调用点上不同，合计 1 个判断。不带前提。与暂定类别（规则 C1）相同。 |
| HX-073 | (ii) | `trait RuntimeHook::on_setup` | `src/runtime/pkg.generated.mbti:905` | 交出句柄：open-trait-method-param | 未归类 |  |
| HX-074 | (ii) | `trait RuntimeHook::after_propagation_before_finalize` | `src/runtime/pkg.generated.mbti:906` | 交出句柄：open-trait-method-param | 未归类 |  |
| HX-075 | (ii) | `trait RuntimeHook::before_commit` | `src/runtime/pkg.generated.mbti:907` | 交出句柄：open-trait-method-param | 范围外并已登记 | 裁定：第 32 圈，位置取自 de04ad1。（M-03 第 (4) 步 A 批；该提交的 `src/` 与 `49bba66` 相同，命令输出见 `evidence/cycle-32/premises.txt`）共用条件（premises.txt 第 (7) 节）：本组各行是 `pub(open)` trait（`src/runtime/pkg.generated.mbti:861` `AsyncTaskLifecycleHook`、`:889` `PiiErasureHook`、`:905` `RuntimeHook`）的方法，参数里可写的只有内核的事务连接 `&@driver.TransactionConn`，其余参数的类型都不在句柄基础集（第 1 节 (x)）里：字符串、`ComputationTarget`（`:321` 起，变体只含字符串）、`@json.Json`、事件数组（`before_commit` 收到的是派发中的事件数组本身，`src/runtime/controller.mbt:3755`）、`PiiErasureMode`、`PiiErasureHookContext`（`src/runtime/pkg.generated.mbti:593` 起，`pub(all)`，只有值字段）。钩子由不带能力参数的 `register_async_hook`、`register_hook`、`register_pii_erasure_hook`（`:413`、`:420`、`:421`）注册，内核在自己的事务里调用它们。持有事务连接就能在内核的事务里执行任意 SQL，不经任何声明；本任务不关闭开放 trait 与回调参数里的事务连接：它属 P-4 (c)，登记为评审账本 OOS-03（`docs/write-surface-closure/write-surface-closure-review.md` 第 16 行），另立任务。按契约 1 C 类「只交出句柄」一条，剩下的写是原始 SQL；按「前提随结论」，只交出事务连接的行不因别的行关闭而改变，不带前提。与已锁定的 HX-002、HX-078 同一处置。本行：`src/runtime/pkg.generated.mbti:908` `before_commit(Self, &@driver.TransactionConn, Array[@storage.RecordMutationEvent])`；内核调用点之一 `src/runtime/controller.mbt:3755`（第 (7) 节）。HX-063–HX-065、HX-071、HX-072、HX-075 六行是孪生行：依据只在符号、`文件:行` 与第 (7) 节同一组命令给出的签名和调用点上不同，合计 1 个判断。不带前提。与暂定类别（规则 C1）相同。 |
| HX-076 | (ii) | `trait RuntimeHook::on_async_scheduled` | `src/runtime/pkg.generated.mbti:909` | 交出句柄：open-trait-method-param | 未归类 |  |
| HX-077 | (ii) | `trait RuntimeHook::on_schedule_timer` | `src/runtime/pkg.generated.mbti:910` | 交出句柄：open-trait-method-param | 未归类 |  |
| HX-078 | (ii) | `trait SetupAcceptanceHook::before_setup` | `src/runtime/pkg.generated.mbti:916` | 交出句柄：open-trait-method-param | 范围外并已登记 | `src/runtime/pkg.generated.mbti:916`：`pub(open)` trait 的方法参数交出 `ERStorage` 与 `&DatabaseDriver`，属 P-4 (c)；登记为评审账本 OOS-03（`docs/write-surface-closure/write-surface-closure-review.md` 第 16 行）。D-03 落地后经这个句柄只剩读与建表；参数里的 driver 可执行原始 SQL，按 OOS-03 另立任务。定向扫查（M-02 第 4 步）：参数里的 `ERStorage` 另可经 HX-118 `ERStorage::blob_store`、HX-119 `ERStorage::ensure_blob_store` 取得大对象存储，其 `put`、`delete` 是汇点 S5（第 1 节 (ix)），设计 D-16 (ii) 已把这两个访问器定为本项关闭、处置加闸（M-03），参数里的 driver 一侧不变，所以结论不变，前提另含 HX-118、HX-119 加闸（这两行本步未归类）；经参数 `ERStorage` 另可到达 HX-126 `ERStorage::set_blob_store`（改绑，第 1 节 (xii)，本步未归类）。复核（M-02 第 5 步）：HX-126 归本项关闭、处置删除（设计 D-17 (i)），HX-118、HX-119 归本项关闭、处置加闸（设计 D-16 (ii)），都在 M-03；经参数里的 `ERStorage` 对大对象存储的写与改绑随之消除，参数里的 `&DatabaseDriver` 可执行原始 SQL 一侧不变，仍按 OOS-03 另立任务；结论不变，条件锁定解除。复核（M-03 第 (4) 步首批校准，第 30 圈；本段的位置取自裁定提交，其 `src/` 与 `7a7b9b8` 相同，见 `evidence/cycle-30/premises.txt` 开头）：D-03 已落地：SW-001–SW-044 的签名都带 `@kernel.Cap`，HX-118、HX-119 带 `@kernel.Cap`（`src/storage/pkg.generated.mbti:252`、`:275`），`set_blob_store` 在九份 `.mbti` 中 0 处（premises.txt 第 (1)(2) 节）。trait 在 `src/runtime/pkg.generated.mbti:916`–`:919`，`before_setup` 的参数仍是内核的 `ERStorage` 与 `&DatabaseDriver`（`:917`），由 `Controller::setup_with_mode` 交出（`src/runtime/controller.mbt:2091`）。参数里的 `&DatabaseDriver` 可执行原始 SQL，属 OOS-03，结论不变：范围外并已登记。上文「D-03 落地后经这个句柄只剩读与建表」只看了句柄自己的方法：参数里的 `ERStorage` 还可交给不带能力参数的 HX-052、TR-165–TR-168、TR-071（`src/runtime/pkg.generated.mbti:236`、`:705`、`:706`、`:711`、`:712`，`src/computations/pkg.generated.mbti:222`；premises.txt 第 (2) 节末条），经 HX-052 造出属主任意的上下文就写调用方选定的对象（同 HX-080 一行的裁定）。这些行在 M-04 关闭（D-04；TR-071 在 M-04 末裁定）。它们与上文的 SW-001–SW-044 同形：上文把那一条作为依据中「只剩读与建表」一句的前提（「D-03 落地后」，复评 c20 据此把本行放在 M-03 末），这一条按同一口径补为该句的前提。归类由参数里的 driver（OOS-03）决定，不随这一前提改变。M-04 末复核的是依据中这一句：HX-052、TR-165–TR-168 已带能力参数，TR-071 已裁定，经参数里的 `ERStorage` 不再到达调用方选定的写。该句的前提在裁定提交上不成立，本行的裁定步取 M-04 末（`disposition.py` 的显式清单相应改写）。 |
| HX-079 | (ii) | `trait SetupAcceptanceHook::after_setup` | `src/runtime/pkg.generated.mbti:917` | 交出句柄：open-trait-method-param | 未归类 |  |
| HX-080 | (ii) | `ERStorage::new` | `src/storage/pkg.generated.mbti:292` | 交出句柄：returns | 本项关闭（处置：保留；前提：HX-052、TR-165–TR-168 加闸与 TR-071 的裁定，D-04，M-04） | 满足 1 节 (viii)-4 的共用条件。本行：`src/storage/er_storage.mbt:24`–`:55` 按调用方给的 schema 与方言新建句柄（`:44`–`:54`），句柄不持有 driver（(viii)-4 (b)）。在本提交上，配合调用方自己的 driver 与 `with_transaction` 即可不经 `Controller` 写基础事实（F-5）。设计 D-03 保留本符号、不加闸。按 1 节 (viii) 两组共用的归类口径（关闭落地之后被交出的句柄还剩的写）归类。3.6 的 SW-001–SW-044 是 `ERStorage` 的全部写方法（(vi)-4 机械派生），设计 D-03 给它们加 `@kernel.Cap` 参数（M-03 第 (1) 步）；之后经这个句柄只剩读与 3.7 的 SN-001–SN-007（只到达 DDL 或会话设置），都在调用方传入的 driver 或事务上。调用方 driver 上的原始 SQL 不经这个句柄（OOS-05）。所以本行交出的写由 SW-001–SW-044 的加闸消除，不剩写。前提：SW-001–SW-044 加闸；本行在 M-07 第 (2) 步判为带前提、重新裁定。定向扫查（M-02 第 4 步）：经这个句柄另可经 HX-118 `ERStorage::blob_store`、HX-119 `ERStorage::ensure_blob_store` 取得大对象存储，其 `put`、`delete` 是汇点 S5（第 1 节 (ix)），`ERStorage` 经调用到达 S5 的方法都已是 SW 行（附录 C），还可经 HX-126 `ERStorage::set_blob_store` 改绑存储（第 1 节 (xii)），设计 D-16 (ii) 已把前两个访问器定为本项关闭、处置加闸（M-03），所以结论不变，前提另含 HX-118、HX-119 加闸，且 HX-126 归本项关闭、处置为删除、改为私有或加闸（契约 1 B (3a)；这三行本步未归类）。复核（M-02 第 5 步）：HX-118、HX-119 归本项关闭、处置加闸（设计 D-16 (ii)），HX-126 归本项关闭、处置删除（设计 D-17 (i)），都在 M-03；条件满足，结论不变，条件锁定解除。裁定（M-03 第 (4) 步首批校准，第 30 圈；本段的位置取自裁定提交，其 `src/` 与 `7a7b9b8` 相同，见 `evidence/cycle-30/premises.txt` 开头）：(1) 上文所列的前提在裁定提交上成立：SW-001–SW-044 在 `src/storage/pkg.generated.mbti` 的签名都带 `@kernel.Cap`（premises.txt 第 (1) 节，44 行）；HX-118、HX-119 带 `@kernel.Cap`（同文件 `:252`、`:275`）；HX-126 已删除，九份 `.mbti` 中 `set_blob_store` 0 处（第 (2) 节）。本符号在 `:299`，方法体 `src/storage/er_storage.mbt:24`–`:55`；未传存储且 schema 声明了 `ExternalBlobRef` 列时自建 `InMemoryBlobStore`（`:35`–`:43`），这个存储只经加闸的 HX-118、HX-119 交出。经句柄不带能力参数的公开方法只剩读、按描述符取载荷的只读入口 `read_external_blob`（`src/storage/pkg.generated.mbti:300`，D-20）、建表的 `setup`（`:303`，SN-007）与 SN-001–SN-006 的会话设置（OOS-14）（第 (2) 节第 5 条）。(2) 上文「之后经这个句柄只剩读与 3.7 的 SN-001–SN-007」只看了句柄自己的方法。把 `ERStorage` 作参数交出去，裁定提交上还有 6 个不带能力参数、接收 `@storage.ERStorage` 的跨包公开函数（premises.txt 第 (2) 节末条）：HX-052 `ComputationContext::new`（`src/runtime/pkg.generated.mbti:236`，`active_owner~` 由调用方给），TR-165–TR-168 `Scheduler` 的四个运行方法（同文件 `:705`、`:706`、`:711`、`:712`，handle 由调用方经 `Scheduler::new`（`:709`）给），TR-071 `ScopedSequenceHandle::reserve_sequence_range`（`src/computations/pkg.generated.mbti:222`）。经 HX-052 造出属主任意的上下文，再调它的属主写方法（TR-150–TR-162），就写调用方选定的实体与关系，不经声明。这些行的关闭都在 M-04：HX-052 已锁定为加能力参数（设计 D-04），TR-165–TR-168 在 D-04 的已知成员名单上（附录 H 处置加闸），TR-071 未归类、M-04 末裁定。这与 TR-001、TR-142、TR-164 的处理不同：那里是入口在自己的事务里由调度器替计算写入，写的是计算绑定的目标，由计算族的行裁定；这里是调用方拿着本行的句柄自己调用 D-04 的成员、自选属主，与上文 SW-001–SW-044 一条同形。调用方另需一个事务，它可由调用方自己的 driver 的 `begin_transaction` 开出（`src/driver/pkg.generated.mbti:148`）。这条路与上文的 SW-001–SW-044 同形——都是调用方的句柄加上调用方自己的 driver，经内核的公开函数写——上文把那一条算作要关闭的写，这一条按同一口径算。(3) 按 1 节 (viii) 两组共用的归类口径（关闭落地之后被交出的句柄还剩的写）归类。全部关闭落地之后经本行的句柄不剩写，结论仍是本项关闭、处置保留。写集：全部关闭落地之后，经本行的句柄只到达 SN-007 的建表（schema 声明的表、约束与索引），由声明静态确定。归类栏的前提改写为未成立的一项（HX-052、TR-165–TR-168 加闸与 TR-071 的裁定，D-04）；已成立的 SW-001–SW-044、HX-118、HX-119、HX-126 一项移出归类栏。前提在裁定提交上不成立，按「每行取它的前提全部成立的最早一个裁定步」，本行的裁定步是 M-04 末；归类 TR-071 的那一步须复核本行，不一致时随之改判。 |
| HX-081 | (ii) | `ERStorage::with_blob_store` | `src/storage/pkg.generated.mbti:307` | 交出句柄：returns | 本项关闭（处置：保留；前提：SW-001–SW-044 加闸，M-03） | 满足 1 节 (viii)-4 的共用条件。本行：`src/storage/er_storage.mbt:59`–`:73` 的方法体只有一次 `ERStorage::new(...)` 调用（`:66`），多绑定一个调用方给的大对象存储；句柄不持有 driver（(viii)-4 (b)）。在本提交上它与 HX-080 一样能配合调用方自己的 driver 写基础事实（F-5）。设计 D-03 保留本符号、不加闸。按 1 节 (viii) 两组共用的归类口径（关闭落地之后被交出的句柄还剩的写）归类。3.6 的 SW-001–SW-044 是 `ERStorage` 的全部写方法（(vi)-4 机械派生），设计 D-03 给它们加 `@kernel.Cap` 参数（M-03 第 (1) 步）；之后经这个句柄只剩读与 3.7 的 SN-001–SN-007（只到达 DDL 或会话设置），都在调用方传入的 driver 或事务上。调用方 driver 上的原始 SQL 不经这个句柄（OOS-05）。所以本行交出的写由 SW-001–SW-044 的加闸消除，不剩写。前提：SW-001–SW-044 加闸；本行在 M-07 第 (2) 步判为带前提、重新裁定。定向扫查（M-02 第 4 步）：经这个句柄另可经 HX-118 `ERStorage::blob_store`、HX-119 `ERStorage::ensure_blob_store` 取得大对象存储，其 `put`、`delete` 是汇点 S5（第 1 节 (ix)），`ERStorage` 经调用到达 S5 的方法都已是 SW 行（附录 C），还可经 HX-126 `ERStorage::set_blob_store` 改绑存储（第 1 节 (xii)），设计 D-16 (ii) 已把前两个访问器定为本项关闭、处置加闸（M-03），所以结论不变，前提另含 HX-118、HX-119 加闸，且 HX-126 归本项关闭、处置为删除、改为私有或加闸（契约 1 B (3a)；这三行本步未归类）。复核（M-02 第 5 步）：HX-118、HX-119 归本项关闭、处置加闸（设计 D-16 (ii)），HX-126 归本项关闭、处置删除（设计 D-17 (i)），都在 M-03；条件满足，结论不变，条件锁定解除。 |
| HX-082 | (ii) | `ManagedRuntime.controller` | `src/pkg.generated.mbti:224` | 交出句柄：public-field (Controller, P-4 (d)) | 未归类 |  |
| HX-083 | (ii) | `MigrationHandlerContext.controller` | `src/migration/pkg.generated.mbti:590` | 交出句柄：public-field (Controller, P-4 (d)) | 未归类 |  |
| HX-084 | (ii) | `AsyncComputationDef.async_return` | `src/async_computations/pkg.generated.mbti:79` | 交出句柄：field-callback-param | 未归类 |  |
| HX-085 | (ii) | `BusinessTransactionScope::run_in_business_transaction` | `src/runtime/pkg.generated.mbti:203` | 交出句柄：callback-param | 交互之内的写（属第 2、3 项；前提：TR-102–TR-108 删除，M-06） | 满足 1 节 (viii)-3 的共用条件。本行：`src/runtime/business_transaction.mbt:185`–`:197` 的方法体从不调用回调 `_f`，只抛 `BusinessTransactionBoundary`（`Reentrant`，`:190`）；签名上交出的是 `Self`（第 9 圈卡片 3 补出的行），即接收者自身的类型，运行时什么也不交出，在接收者之上不多给能力。接收者 `BusinessTransactionScope` 是含私有字段的 `pub struct`（`src/runtime/pkg.generated.mbti:174`），模块之外造不出。按 (viii)-3 (a)，签名交出它的有四条：`Controller::run_in_business_transaction`（`:431`，TR-111）、`StorageTransactionScope::run_in_business_transaction`（`:771`，HX-061）、`BusinessTransactionScope::run_in_business_transaction`（`:203`，HX-085）与 `BusinessTransactionScope::with_savepoint`（`:206`，HX-086）。其中 `:771`、`:203` 的方法体从不调用回调（`src/runtime/business_transaction.mbt:1419`–`:1432`、`:185`–`:197`），`:206` 交出的是接收者自身；所以作用域实际只经 `:431` 从别的接收者交出，`:206` 只把已持有的作用域再交回。按 1 节 (viii) 两组共用的归类口径（关闭落地之后被交出的句柄还剩的写）归类。被交出的类型在人口里到达写汇点的是 TR-100–TR-108（(viii)-3 (b)）。TR-102–TR-108 归本项关闭，在 M-06 第 (4)–(6) 步删除（设计 D-06）；剩下 TR-100 `dispatch_internal` 与 TR-101 `dispatch`：前者只转调后者（`src/runtime/business_transaction.mbt:260`–`:277`），后者按名字查已声明的交互、查不到报 `UnknownInteraction`（`:312`–`:316`），经可见性闸与载荷校验（`:317`、`:318`）后派发它，写集由该交互决定；这两行自身另行归类，H-3 的隔离级缺陷在 M-06 第 (7) 步处置。剩下的写是交互派发，归交互之内的写。设计 D-06 保留 `run_in_business_transaction`、作用域的 `dispatch` 与读方法。前提：(1) TR-102–TR-108 删除；本提交上被交出的作用域仍带这 7 个归本项关闭的写方法。(2) TR-100、TR-101 归交互之内的写；这两行尚未归类，归类它们的一步须与本行一致，不一致时本行随之改判。本行在 M-07 第 (2) 步判为带前提、重新裁定。 |
| HX-086 | (ii) | `BusinessTransactionScope::with_savepoint` | `src/runtime/pkg.generated.mbti:206` | 交出句柄：callback-param | 交互之内的写（属第 2、3 项；前提：TR-102–TR-108 删除，M-06） | 满足 1 节 (viii)-3 的共用条件。本行：`src/runtime/business_transaction.mbt:614`–`:678` 在业务事务里开一个保存点（`:629`），把接收者自己交给回调（`let value = f(self)`，`:633`），成功则释放保存点，失败则回滚到保存点并截掉这段里记下的事件与延迟派发，再把错误抛出；方法体自身不经汇点追踪到达写汇点（不在 3.1）。签名上交出的是 `Self`（第 9 圈卡片 3 补出的行），交出的就是调用方已经持有的接收者，不多给能力。接收者 `BusinessTransactionScope` 是含私有字段的 `pub struct`（`src/runtime/pkg.generated.mbti:174`），模块之外造不出。按 (viii)-3 (a)，签名交出它的有四条：`Controller::run_in_business_transaction`（`:431`，TR-111）、`StorageTransactionScope::run_in_business_transaction`（`:771`，HX-061）、`BusinessTransactionScope::run_in_business_transaction`（`:203`，HX-085）与 `BusinessTransactionScope::with_savepoint`（`:206`，HX-086）。其中 `:771`、`:203` 的方法体从不调用回调（`src/runtime/business_transaction.mbt:1419`–`:1432`、`:185`–`:197`），`:206` 交出的是接收者自身；所以作用域实际只经 `:431` 从别的接收者交出，`:206` 只把已持有的作用域再交回。按 1 节 (viii) 两组共用的归类口径（关闭落地之后被交出的句柄还剩的写）归类。被交出的类型在人口里到达写汇点的是 TR-100–TR-108（(viii)-3 (b)）。TR-102–TR-108 归本项关闭，在 M-06 第 (4)–(6) 步删除（设计 D-06）；剩下 TR-100 `dispatch_internal` 与 TR-101 `dispatch`：前者只转调后者（`src/runtime/business_transaction.mbt:260`–`:277`），后者按名字查已声明的交互、查不到报 `UnknownInteraction`（`:312`–`:316`），经可见性闸与载荷校验（`:317`、`:318`）后派发它，写集由该交互决定；这两行自身另行归类，H-3 的隔离级缺陷在 M-06 第 (7) 步处置。剩下的写是交互派发，归交互之内的写。设计 D-06 保留 `run_in_business_transaction`、作用域的 `dispatch` 与读方法。前提：(1) TR-102–TR-108 删除；本提交上被交出的作用域仍带这 7 个归本项关闭的写方法。(2) TR-100、TR-101 归交互之内的写；这两行尚未归类，归类它们的一步须与本行一致，不一致时本行随之改判。本行在 M-07 第 (2) 步判为带前提、重新裁定。 |
| HX-087 | (x) | `new_managed_controller` | `src/pkg.generated.mbti:148` | 交出句柄：returns（按派生的句柄基础集，第 1 节 (x)） | 未归类 |  |
| HX-088 | (x) | `ManagedRuntime.outbox` | `src/pkg.generated.mbti:225` | 交出句柄：public-field（按派生的句柄基础集，第 1 节 (x)） | 未归类 |  |
| HX-089 | (x) | `ManagedRuntime.triggers` | `src/pkg.generated.mbti:226` | 交出句柄：public-field（按派生的句柄基础集，第 1 节 (x)） | 未归类 |  |
| HX-090 | (x) | `ManagedRuntime.external_processes` | `src/pkg.generated.mbti:227` | 交出句柄：public-field（按派生的句柄基础集，第 1 节 (x)） | 未归类 |  |
| HX-091 | (x) | `ManagedRuntime::new_worker` | `src/pkg.generated.mbti:246` | 交出句柄：returns（按派生的句柄基础集，第 1 节 (x)） | 未归类 |  |
| HX-092 | (x) | `AsyncComputationEngine::new` | `src/async_computations/pkg.generated.mbti:93` | 交出句柄：returns（按派生的句柄基础集，第 1 节 (x)） | 未归类 |  |
| HX-093 | (x) | `AsyncComputationHandle::new` | `src/async_computations/pkg.generated.mbti:102` | 交出句柄：returns（按派生的句柄基础集，第 1 节 (x)） | 未归类 |  |
| HX-094 | (x) | `ExternalProcessEngine::new` | `src/async_computations/pkg.generated.mbti:212` | 交出句柄：returns（按派生的句柄基础集，第 1 节 (x)） | 未归类 |  |
| HX-095 | (x) | `ManagedWorker::new` | `src/async_computations/pkg.generated.mbti:232` | 交出句柄：returns（按派生的句柄基础集，第 1 节 (x)） | 未归类 |  |
| HX-096 | (x) | `OutboxEngine::new` | `src/async_computations/pkg.generated.mbti:282` | 交出句柄：returns（按派生的句柄基础集，第 1 节 (x)） | 未归类 |  |
| HX-097 | (x) | `ScheduledTriggerEngine::new` | `src/async_computations/pkg.generated.mbti:349` | 交出句柄：returns（按派生的句柄基础集，第 1 节 (x)） | 未归类 |  |
| HX-098 | (x) | `AnyHandle::new` | `src/computations/pkg.generated.mbti:34` | 交出句柄：returns（按派生的句柄基础集，第 1 节 (x)） | 未归类 |  |
| HX-099 | (x) | `AverageHandle::new` | `src/computations/pkg.generated.mbti:41` | 交出句柄：returns（按派生的句柄基础集，第 1 节 (x)） | 未归类 |  |
| HX-100 | (x) | `CountHandle::new` | `src/computations/pkg.generated.mbti:74` | 交出句柄：returns（按派生的句柄基础集，第 1 节 (x)） | 未归类 |  |
| HX-101 | (x) | `EveryHandle::new` | `src/computations/pkg.generated.mbti:97` | 交出句柄：returns（按派生的句柄基础集，第 1 节 (x)） | 未归类 |  |
| HX-102 | (x) | `KeyedProjectionHandle::new` | `src/computations/pkg.generated.mbti:125` | 交出句柄：returns（按派生的句柄基础集，第 1 节 (x)） | 未归类 |  |
| HX-103 | (x) | `LatestByHandle::new` | `src/computations/pkg.generated.mbti:132` | 交出句柄：returns（按派生的句柄基础集，第 1 节 (x)） | 未归类 |  |
| HX-104 | (x) | `MaxHandle::new` | `src/computations/pkg.generated.mbti:151` | 交出句柄：returns（按派生的句柄基础集，第 1 节 (x)） | 未归类 |  |
| HX-105 | (x) | `MinHandle::new` | `src/computations/pkg.generated.mbti:158` | 交出句柄：returns（按派生的句柄基础集，第 1 节 (x)） | 未归类 |  |
| HX-106 | (x) | `RealTimeHandle::new` | `src/computations/pkg.generated.mbti:172` | 交出句柄：returns（按派生的句柄基础集，第 1 节 (x)） | 未归类 |  |
| HX-107 | (x) | `RecordStateMachineHandle::from_table_map` | `src/computations/pkg.generated.mbti:180` | 交出句柄：returns（按派生的句柄基础集，第 1 节 (x)） | 未归类 |  |
| HX-108 | (x) | `RecordStateMachineHandle::new` | `src/computations/pkg.generated.mbti:182` | 交出句柄：returns（按派生的句柄基础集，第 1 节 (x)） | 未归类 |  |
| HX-109 | (x) | `ScopedSequenceHandle::new` | `src/computations/pkg.generated.mbti:221` | 交出句柄：returns（按派生的句柄基础集，第 1 节 (x)） | 未归类 |  |
| HX-110 | (x) | `StateMachineHandle::new` | `src/computations/pkg.generated.mbti:231` | 交出句柄：returns（按派生的句柄基础集，第 1 节 (x)） | 未归类 |  |
| HX-111 | (x) | `SummationHandle::new` | `src/computations/pkg.generated.mbti:238` | 交出句柄：returns（按派生的句柄基础集，第 1 节 (x)） | 未归类 |  |
| HX-112 | (x) | `TransformHandle::new` | `src/computations/pkg.generated.mbti:245` | 交出句柄：returns（按派生的句柄基础集，第 1 节 (x)） | 未归类 |  |
| HX-113 | (x) | `WeightedSummationHandle::new` | `src/computations/pkg.generated.mbti:260` | 交出句柄：returns（按派生的句柄基础集，第 1 节 (x)） | 未归类 |  |
| HX-114 | (x) | `MigrationEngine::as_setup_hook` | `src/migration/pkg.generated.mbti:539` | 交出句柄：returns（按派生的句柄基础集，第 1 节 (x)） | 未归类 |  |
| HX-115 | (x) | `MigrationEngine::new` | `src/migration/pkg.generated.mbti:544` | 交出句柄：returns（按派生的句柄基础集，第 1 节 (x)） | 未归类 |  |
| HX-116 | (x) | `Controller::blob_store` | `src/runtime/pkg.generated.mbti:364` | 交出句柄：returns（按派生的句柄基础集，第 1 节 (x)） | 本项关闭（处置：加闸） | 满足 1 节 (viii)-5 的共用条件。本行：`src/runtime/controller.mbt:1171`–`:1175` 只有一句 `self.storage.blob_store()`（`:1174`），即 HX-118 作用在控制器自己的 `ERStorage`（`:1099` 构造）上，返回内核持有的存储：构造时调用方给的，或 schema 声明了 `ExternalBlobRef` 而调用方没给时内核新建的 `InMemoryBlobStore`（`src/storage/er_storage.mbt:35`–`:43`）。它在 HX-118 之上多给的：不必先取得 `ERStorage` 句柄，任何持有 `Controller` 的代码都能调用，包括拿到不是自己构造的 `Controller` 的迁移处理器与受管运行时的使用者（HX-082、HX-083，设计 D-05）。经它拿到的存储上，`put` 写入载荷、`delete` 删去载荷，都是汇点 S5（第 1 节 (ix)），不经声明、不发事件、不在事务里；复评 c10 实测经 HX-116 拿到内核自建的存储后 `delete` 删去了一条基础事实的载荷，行里的描述符不变（`evidence/cycle-11/review-c10/verification.txt` 第 6 节）。按设计 D-16 (i)，载荷是 `ExternalBlobRef` 列的值的一部分，改动或删除载荷就是写基础事实；写哪条载荷由调用方选定，按 P-1 口径 (a) 不透明。非测试调用方 0（`git grep -n -E 'Controller::blob_store\|\.blob_store\(\)' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'` → 3 行：本方法的定义行 `:1171`、方法体 `:1174` 对 HX-118 的调用与 `src/runtime/compliance.mbt:1279`，后两处的接收者都是 `ERStorage`）。设计 D-16 (ii) 点名本符号：经内核对象交出可改动载荷的存储，归本项关闭，处置加闸，与存储一侧同在 M-03；模块之外读取载荷的途径由 D-16 (iii) 的只读入口提供（M-03 定签名，先交红测试）。应用自己构造并传入的存储实例应用手里本来就有引用，归 OOS-12（D-16 (iv)，`docs/write-surface-closure/write-surface-closure-review.md` 第 36 行），不影响本行：本行交出的是内核对象持有的那一个，调用者不必是它的构造者。 |
| HX-117 | (x) | `Controller::initialize_scheduler_only` | `src/runtime/pkg.generated.mbti:393` | 交出句柄：returns（按派生的句柄基础集，第 1 节 (x)） | 未归类 |  |
| HX-118 | (x) | `ERStorage::blob_store` | `src/storage/pkg.generated.mbti:245` | 交出句柄：returns（按派生的句柄基础集，第 1 节 (x)） | 本项关闭（处置：加闸） | 满足 1 节 (viii)-5 的共用条件。本行：`src/storage/er_storage.mbt:94`–`:96` 返回私有字段 `blob_store`（`:14`），即本 `ERStorage` 绑定的存储，未绑定时为 `None`。对内核持有的 `ERStorage` 它交出内核持有的存储。内核把自己持有的 `ERStorage` 交到调用方手里的位置是 HX-001、HX-053、HX-062、HX-073、HX-078、HX-079（出处：对 `$D/handout-derived.tsv` 的每一行取 `.mbti` 原行，筛出含 `ERStorage` 的 11 行，去掉 `ERStorage` 只作接收者或入参的 HX-052、HX-118、HX-119 与新建句柄的构造函数 HX-080、HX-081；与设计 F-7 的五处加 `Controller.storage` 相同）。经它拿到的存储上，`put` 写入载荷、`delete` 删去载荷，都是汇点 S5（第 1 节 (ix)），不经声明、不发事件、不在事务里；复评 c10 实测经 HX-116 拿到内核自建的存储后 `delete` 删去了一条基础事实的载荷，行里的描述符不变（`evidence/cycle-11/review-c10/verification.txt` 第 6 节）。按设计 D-16 (i)，载荷是 `ExternalBlobRef` 列的值的一部分，改动或删除载荷就是写基础事实；写哪条载荷由调用方选定，按 P-1 口径 (a) 不透明。不能改为私有：`runtime` 包跨包调用它（`git grep -n -E 'Controller::blob_store\|\.blob_store\(\)' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'` → 3 行：`src/runtime/compliance.mbt:1279` 在 `Controller::reclaim_committed_external_blobs` 里提交之后回收载荷，`src/runtime/controller.mbt:1174` 是 HX-116 的方法体，另一行是 HX-116 的定义行）；加闸后内核内的调用方铸造能力。设计 D-16 (ii) 点名本符号：经内核对象交出可改动载荷的存储，归本项关闭，处置加闸，与存储一侧同在 M-03；模块之外读取载荷的途径由 D-16 (iii) 的只读入口提供（M-03 定签名，先交红测试）。应用自己构造并传入的存储实例应用手里本来就有引用，归 OOS-12（D-16 (iv)，`docs/write-surface-closure/write-surface-closure-review.md` 第 36 行），不影响本行：本行交出的是内核对象持有的那一个，调用者不必是它的构造者。 |
| HX-119 | (x) | `ERStorage::ensure_blob_store` | `src/storage/pkg.generated.mbti:268` | 交出句柄：returns（按派生的句柄基础集，第 1 节 (x)） | 本项关闭（处置：加闸） | 满足 1 节 (viii)-5 的共用条件。本行：`src/storage/blob_store.mbt:474`–`:484` 返回已绑定的存储；未绑定时新建一个 `InMemoryBlobStore`、绑定（`:479`）并返回。`:479` 只在未绑定时赋值，不换掉已绑定的存储，不是改绑点（附录 E，契约 1「改绑」）。返回值不是 `Option`：对内核持有的 `ERStorage` 它总是交出内核持有的存储，与 HX-118 交出同一个对象，未绑定时先替内核补建。经它拿到的存储上，`put` 写入载荷、`delete` 删去载荷，都是汇点 S5（第 1 节 (ix)），不经声明、不发事件、不在事务里；复评 c10 实测经 HX-116 拿到内核自建的存储后 `delete` 删去了一条基础事实的载荷，行里的描述符不变（`evidence/cycle-11/review-c10/verification.txt` 第 6 节）。按设计 D-16 (i)，载荷是 `ExternalBlobRef` 列的值的一部分，改动或删除载荷就是写基础事实；写哪条载荷由调用方选定，按 P-1 口径 (a) 不透明。不能改为私有：`runtime` 包跨包调用它（`git grep -n -E 'ensure_blob_store\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'` → 6 行：定义行 `:474`；`src/storage/blob_store.mbt:529`、`:552` 在 `ERStorage::offload_external_blob_fields` 里；`src/runtime/controller.mbt:2863`、`:2875`、`:2887` 在 `Controller::serialize_interaction_payload_json`（`:2793` 起）里把超限的交互载荷写进存储，这几处的 `put` 是汇点 S5）；加闸后内核内的调用方铸造能力。设计 D-16 (ii) 点名本符号：经内核对象交出可改动载荷的存储，归本项关闭，处置加闸，与存储一侧同在 M-03；模块之外读取载荷的途径由 D-16 (iii) 的只读入口提供（M-03 定签名，先交红测试）。应用自己构造并传入的存储实例应用手里本来就有引用，归 OOS-12（D-16 (iv)，`docs/write-surface-closure/write-surface-closure-review.md` 第 36 行），不影响本行：本行交出的是内核对象持有的那一个，调用者不必是它的构造者。 |
| HX-120 | (x) | `InMemoryBlobStore::new` | `src/storage/pkg.generated.mbti:455` | 交出句柄：returns（按派生的句柄基础集，第 1 节 (x)） | 范围外并已登记 | 本行（M-03 第 (4) 步首批校准，第 30 圈；本段的位置取自裁定提交，其 `src/` 与 `7a7b9b8` 相同，见 `evidence/cycle-30/premises.txt` 开头）：`src/storage/pkg.generated.mbti:462` `InMemoryBlobStore::new() -> Self`，方法体 `src/storage/blob_store.mbt:379`–`:381` 返回一个空的新存储（私有字段 `blobs`、`puts`，`:373`–`:376`），不读、不改任何内核对象。交出的存储由调用者新建、由调用者持有，对它 `put`（`:402`）、`delete`（`:416`）只改这个新存储。新存储进入内核对象只经构造时的绑定：`ERStorage::new(blob_store~)`、`ERStorage::with_blob_store`（`src/storage/pkg.generated.mbti:299`、`:314`）、`Controller::new(blob_store~)`（`src/runtime/pkg.generated.mbti:398`）、`new_managed_controller(blob_store~)`（`src/pkg.generated.mbti:148`）；绑定之后应用手里仍有引用，可以直接 `put`、`delete` 载荷，这是评审账本 OOS-12 登记的残余（`docs/write-surface-closure/write-surface-closure-review.md` 第 36 行，设计 D-16 (iv)）。内核自建的同类存储（`src/storage/er_storage.mbt:39`、`src/storage/blob_store.mbt:481`）不经本行交出，只经加闸的 HX-116、HX-118、HX-119 交出（`src/runtime/pkg.generated.mbti:364`、`src/storage/pkg.generated.mbti:252`、`:275`）。类型由根门面重导出（`src/pkg.generated.mbti:631`）。签名里有 `ExternalBlobStore`、不带能力参数的公开函数只有上面四个构造函数（premises.txt 第 (3) 节，九份 `.mbti` 的检索），所以绑定只在构造时。不带前提。与暂定类别（规则 C5）相同。 |
| HX-121 | (x) | `CustomHandle::new` | `src/computations/pkg.generated.mbti:90` | 交出句柄：returns（按派生的句柄基础集，第 1 节 (x)） | 未归类 |  |
| HX-122 | (x) | `LookupHandle::new` | `src/computations/pkg.generated.mbti:144` | 交出句柄：returns（按派生的句柄基础集，第 1 节 (x)） | 未归类 |  |
| HX-123 | (x) | `RealDictionaryHandle::new` | `src/computations/pkg.generated.mbti:165` | 交出句柄：returns（按派生的句柄基础集，第 1 节 (x)） | 未归类 |  |
| HX-124 | (xii) | `Controller::set_read_replica_driver` | `src/runtime/controller.mbt:1136` | 改绑：字段 `read_replica_driver`（`src/runtime/controller.mbt:1140`）（第 1 节 (xii)） | 范围外并已登记 | 满足 1 节 (viii)-6 的共用条件。本行：`src/runtime/controller.mbt:1136`–`:1141` 把私有字段 `read_replica_driver`（`:1054`）换成调用方给的 driver 或 `None`（改绑点 `:1140`，附录 E）。按契约 1「改绑」看被换掉的句柄内核此后用来做什么。`git grep -n -E 'read_replica_driver' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'` → 13 行：`src/facade.mbt:651`、`:662` 是 `new_managed_controller` 的参数与转交；`src/runtime/controller.mbt:1054` 字段声明，`:1088`、`:3792` 文档注释，`:1095`、`:1112` 是 `Controller::new` 的参数与初始化，`:1136`、`:1140` 本方法的声明与赋值，`:1145`、`:1148` 访问器 HX-055 的声明与方法体（D-15 加闸），`:3850` 读取，`:3854` 报错文本。所以字段在构造与本方法之外只在 `:3850` 被读。`:3848`–`:3865`：计划为 `ExecutionMode::ReadOnlyQuery` 且 `route_to_read_replica` 时，把它包成 `ReadExecutor::Driver(target_driver)` 交给 `Controller::execute_readonly_get_dispatch`（`:2998` 起）。`ReadExecutor` 是 `priv enum`（`src/runtime/read_query.mbt:5`），它的各方法在 `Driver` 分支只调用 `ERStorage` 的读方法（`find`、`find_one`、`find_relations`、`get_global_value`、`count`、`aggregate`、`find_page`、`hydrate_equi_joins`，`read_query.mbt:23`–`:288`）；持有它的字段都不公开（`git grep -n -E 'reader : ReadExecutor' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'` → 6 行，3 个 `priv` 字段与 3 个函数参数）。内核只经它读，由两条命令得出：`grep -c -E 'execute_readonly_get_dispatch\|execute_get_query\|ReadExecutor'` 在 `$D/all-edges2.tsv`、`$D/s5-edges.tsv`、`$D/storage-edges.tsv`、`$D/rebind-edges.tsv` 上各为 0，即这些声明不在任何写汇点的引用闭包里；`grep -c 'src/runtime/read_query.mbt'` 在 `$D/sites-s12.tsv`、`$D/sites-s3.tsv`、`$D/sites-s4.tsv`、`$D/sites-s5.tsv` 上各为 0，即该文件没有汇点调用点。换上的 driver 由调用方给；替换它改变的是只读查询读到哪里，不改任何存储对象，也不改任何写集。设计 D-17 (ii)（主 agent 依 P-15 代定，回答本步工作者的问题）：不属于本项的写面，登记为评审账本 OOS-13（`docs/write-surface-closure/write-surface-closure-review.md` 第 37 行），本项不改动它；与 OOS-09、OOS-11 同族（内核对象构造之后仍可变）。 |
| HX-125 | (xii) | `Controller::set_blob_store` | `src/runtime/controller.mbt:1162` | 改绑：字段 `blob_store`（`src/storage/er_storage.mbt:81`）（第 1 节 (xii)） | 本项关闭（处置：删除） | 满足 1 节 (viii)-6 的共用条件。本行：`src/runtime/controller.mbt:1162`–`:1167` 只有一句 `self.storage.set_blob_store(blob_store)`（`:1166`），即对控制器自己的 `ERStorage`（`:1099` 构造）调用 HX-126，把内核持有的存储换成调用方给的存储，或以 `None` 换成内核新建的空存储。它在 HX-126 之上多给的：不必先取得 `ERStorage` 句柄，任何持有 `Controller` 的代码都能调用，包括拿到不是自己构造的 `Controller` 的迁移处理器与受管运行时的使用者（HX-082、HX-083，设计 D-05）。内核自己不解引用描述符，载荷只在绑定的存储里。换掉之后，行里既有的描述符经内核（HX-116、HX-118、HX-119，以及 D-16 (iii) 将设的只读入口）解析不到载荷，此后新写入的载荷进新存储。复评 c10 续答实测：经 HX-125 以 `None` 改绑之后，内核的存储解析同一描述符由 true 变为 false，行里的列不变（`evidence/cycle-12/review-c10-reply/verification.txt` 第 2 节）。按设计 D-16 (i)、(v)，载荷是列值的一部分，这是对基础事实值的改动，被改动的是调用时全部 `ExternalBlobRef` 列的既有载荷，不由任何交互、事件源或计算绑定声明，按 P-1 口径 (a) 不透明。调用方：非测试 0（`git grep -n -E 'set_blob_store\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'` → 3 行，即两个定义行与本方法体 `:1166`）；测试与可执行文档 0（`git grep -n -E 'set_blob_store\(' HEAD -- '*_test.mbt' '*_wbtest.mbt' '*.mbt.md' ':!docs/**'` → 0 行）。处置：设计 D-17 (i) 删除，大对象存储只在构造时绑定，经 `Controller::new(blob_store~)`（`src/runtime/pkg.generated.mbti:398`）与 `new_managed_controller(blob_store~)`（`src/pkg.generated.mbti:148`）；与 D-16 的三个访问器同在 M-03。REQ-02：转发随被转发者 HX-126 一并删除。删除型处置，由契约 1 B (2) 核对。 |
| HX-126 | (xii) | `ERStorage::set_blob_store` | `src/storage/er_storage.mbt:77` | 改绑：字段 `blob_store`（`src/storage/er_storage.mbt:81`）（第 1 节 (xii)） | 本项关闭（处置：删除） | 满足 1 节 (viii)-6 的共用条件。本行：`src/storage/er_storage.mbt:77`–`:90` 把私有字段 `blob_store`（`:14`）换成调用方给的存储；参数为 `None` 且 schema 声明了 `ExternalBlobRef` 时换成内核新建的空 `InMemoryBlobStore`（`:85`）。这两种情形都换掉已绑定的存储（改绑点 `:81`，附录 E）。第三种：参数为 `None` 而 schema 没有声明 `ExternalBlobRef` 时解绑为 `None`（`:87`）；判定函数 `schema_declares_external_blob_ref`（`src/storage/blob_store.mbt:426`–`:439`）查实体列与交互载荷两处的声明，此时两处都没有，内核写进存储的两处（附录 A.3：`ERStorage::offload_external_blob_fields` 与 `Controller::serialize_interaction_payload_json`）都只对声明了 `ExternalBlobRef` 的列或载荷项写，所以这时存储里没有内核写进的载荷，解绑不使内核写过的载荷失去解析；本行的归类由前两种情形决定。拿到内核持有的 `ERStorage` 的代码都能调用它，内核把自己持有的 `ERStorage` 交到调用方手里的位置是 HX-001、HX-053、HX-062、HX-073、HX-078、HX-079（出处：对 `$D/handout-derived.tsv` 的每一行取 `.mbti` 原行，筛出含 `ERStorage` 的 11 行，去掉 `ERStorage` 只作接收者或入参的 HX-052、HX-118、HX-119 与新建句柄的构造函数 HX-080、HX-081；与设计 F-7 的五处加 `Controller.storage` 相同）。内核自己不解引用描述符，载荷只在绑定的存储里。换掉之后，行里既有的描述符经内核（HX-116、HX-118、HX-119，以及 D-16 (iii) 将设的只读入口）解析不到载荷，此后新写入的载荷进新存储。复评 c10 续答实测：经 HX-125 以 `None` 改绑之后，内核的存储解析同一描述符由 true 变为 false，行里的列不变（`evidence/cycle-12/review-c10-reply/verification.txt` 第 2 节）。按设计 D-16 (i)、(v)，载荷是列值的一部分，这是对基础事实值的改动，被改动的是调用时全部 `ExternalBlobRef` 列的既有载荷，不由任何交互、事件源或计算绑定声明，按 P-1 口径 (a) 不透明。调用方：非测试只有 HX-125（`src/runtime/controller.mbt:1166`；`git grep -n -E 'set_blob_store\(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'` → 3 行，另两行是定义行）；测试与可执行文档 0（`git grep -n -E 'set_blob_store\(' HEAD -- '*_test.mbt' '*_wbtest.mbt' '*.mbt.md' ':!docs/**'` → 0 行）。处置：设计 D-17 (i) 删除，大对象存储只在构造时绑定，经 `ERStorage::new(blob_store~)`（`src/storage/pkg.generated.mbti:292`）与 `ERStorage::with_blob_store`（`:307`）；与 D-16 的三个访问器同在 M-03。不改为私有、不加闸：内核里除 HX-125 外没有调用方，留下它只会在内核里保留一个改绑能力（D-17 (i)）。删除型处置，由契约 1 B (2) 核对。 |

### 3.3 (iii) 调度器 handle 来源、定属主位置、签名含 handle 的符号与 Scheduler 公开方法中不在前两节的

| 编号 | 来源 | 符号 | 位置 | 到达的汇点 / 交出的句柄 | 归类 | 依据 |
|---|---|---|---|---|---|---|
| SC-001 | (iii) | `调度器构造点（Controller::ensure_scheduler 内）` | `src/runtime/controller.mbt:1784` | 调度器 handle 来源：唯一的非测试构造点，handle 列表来自 ComputationRegistry::resolve_schema_handles | 未归类 |  |
| SC-002 | (iii) | `resolve_schema_handles 第 1 个来源（self.handles）` | `src/runtime/protocol.mbt:1337` | 调度器 handle 来源：直接注册的 handle（ComputationRegistry::register_handle），属主取 handle 自报 target() | 未归类 |  |
| SC-003 | (iii) | `resolve_schema_handles 第 2 个来源（build_handle_from_binding）` | `src/runtime/protocol.mbt:1352` | 调度器 handle 来源：工厂按 schema 绑定构造，属主取 handle 自报 target() | 未归类 |  |
| SC-004 | (iii) | `AsyncComputationEngine::attach 内的注册调用` | `src/async_computations/engine.mbt:81` | 直接注册入口的非测试调用点：controller.register_computation(AsyncComputationHandle::new(entry.def)) | 未归类 |  |
| SC-005 | (iii) | `Controller::register_computation 内的注册调用` | `src/runtime/controller.mbt:1226` | 直接注册入口的非测试调用点：self.registry.register_handle(handle) | 未归类 |  |
| SC-006 | (iii) | `定属主位置（AsyncComputationEngine::handle_async_return）` | `src/async_computations/engine.mbt:824` | 给计算上下文定属主：active_owner=Some(entry.def.target), | 未归类 |  |
| SC-007 | (iii) | `定属主位置（run_batched_short_tx_phase2）` | `src/migration/keyset_batch.mbt:1586` | 给计算上下文定属主：active_owner=Some(target), | 未归类 |  |
| SC-008 | (iii) | `定属主位置（run_batched_short_tx_phase2）` | `src/migration/keyset_batch.mbt:1682` | 给计算上下文定属主：active_owner=Some(target), | 未归类 |  |
| SC-009 | (iii) | `定属主位置（run_migration_recomputations_in_tx）` | `src/migration/recompute_executor.mbt:4211` | 给计算上下文定属主：active_owner=Some(target), | 未归类 |  |
| SC-010 | (iii) | `定属主位置（ComputationContext::new）` | `src/runtime/protocol.mbt:143` | 给计算上下文定属主：active_owner~ : ComputationTarget? = None,；另含 `src/runtime/protocol.mbt:131`：私有字段 `active_owner` 的声明，不是定属主的位置；字段私有，包外不可写，包内写它的位置是本节各行；另含 `src/runtime/protocol.mbt:152`：同一声明内的另一处命中 | 未归类 |  |
| SC-011 | (iii) | `定属主位置（ComputationContext::with_full_old_record_entities）` | `src/runtime/protocol.mbt:175` | 给计算上下文定属主：active_owner: None, | 未归类 |  |
| SC-012 | (iii) | `定属主位置（ComputationContext::for_runtime_hook）` | `src/runtime/protocol.mbt:197` | 给计算上下文定属主：active_owner: None, | 未归类 |  |
| SC-013 | (iii) | `定属主位置（ComputationContext::with_owner_scope）` | `src/runtime/protocol.mbt:204` | 给计算上下文定属主：fn ComputationContext::with_owner_scope( | 未归类 |  |
| SC-014 | (iii) | `定属主位置（ComputationContext::with_owner_scope）` | `src/runtime/protocol.mbt:215` | 给计算上下文定属主：active_owner: owner, | 未归类 |  |
| SC-015 | (iii) | `定属主位置（Scheduler::initialize_all_with_async_hooks）` | `src/runtime/scheduler.mbt:1716` | 给计算上下文定属主：let handle_ctx = ctx.with_owner_scope(Some(target)) | 未归类 |  |
| SC-016 | (iii) | `定属主位置（Scheduler::propagate_with_insert_clock）` | `src/runtime/scheduler.mbt:1956` | 给计算上下文定属主：let t_ctx = ctx.with_owner_scope(Some(t_target)) | 未归类 |  |
| SC-017 | (iii) | `定属主位置（Scheduler::propagate_with_insert_clock）` | `src/runtime/scheduler.mbt:2077` | 给计算上下文定属主：let handle_ctx = ctx.with_owner_scope(Some(target)) | 未归类 |  |
| SC-018 | (iii) | `build_computation_handle` | `src/computations/pkg.generated.mbti:13` | 签名含 &ComputationHandle（D-11） | 未归类 |  |
| SC-019 | (iii) | `build_computation_handle_from_binding` | `src/computations/pkg.generated.mbti:15` | 签名含 &ComputationHandle（D-11） | 未归类 |  |
| SC-020 | (iii) | `ComputationRegistry::build_handle` | `src/runtime/pkg.generated.mbti:276` | 签名含 &ComputationHandle（D-11） | 未归类 |  |
| SC-021 | (iii) | `ComputationRegistry::build_handle_from_binding` | `src/runtime/pkg.generated.mbti:277` | 签名含 &ComputationHandle（D-11） | 未归类 |  |
| SC-022 | (iii) | `ComputationRegistry::register_binding_factory` | `src/runtime/pkg.generated.mbti:280` | 签名含 &ComputationHandle（D-11） | 未归类 |  |
| SC-023 | (iii) | `ComputationRegistry::register_custom_binding_factory` | `src/runtime/pkg.generated.mbti:281` | 签名含 &ComputationHandle（D-11） | 未归类 |  |
| SC-024 | (iii) | `ComputationRegistry::register_custom_factory` | `src/runtime/pkg.generated.mbti:282` | 签名含 &ComputationHandle（D-11） | 未归类 |  |
| SC-025 | (iii) | `ComputationRegistry::register_factory` | `src/runtime/pkg.generated.mbti:283` | 签名含 &ComputationHandle（D-11） | 未归类 |  |
| SC-026 | (iii) | `ComputationRegistry::register_handle` | `src/runtime/pkg.generated.mbti:284` | 签名含 &ComputationHandle（D-11） | 未归类 |  |
| SC-027 | (iii) | `ComputationRegistry::registered_handles` | `src/runtime/pkg.generated.mbti:285` | 签名含 &ComputationHandle（D-11） | 未归类 |  |
| SC-028 | (iii) | `ComputationRegistry::resolve_schema_handles` | `src/runtime/pkg.generated.mbti:286` | 签名含 &ComputationHandle（D-11） | 未归类 |  |
| SC-029 | (iii) | `ComputationSourceMap::build` | `src/runtime/pkg.generated.mbti:309` | 签名含 &ComputationHandle（D-11） | 未归类 |  |
| SC-030 | (iii) | `ComputationSourceMap::build_with_schema` | `src/runtime/pkg.generated.mbti:310` | 签名含 &ComputationHandle（D-11） | 未归类 |  |
| SC-031 | (iii) | `Controller::register_computation` | `src/runtime/pkg.generated.mbti:413` | 签名含 &ComputationHandle（D-11） | 未归类 |  |
| SC-032 | (iii) | `Controller::register_computation_binding_factory` | `src/runtime/pkg.generated.mbti:414` | 签名含 &ComputationHandle（D-11） | 未归类 |  |
| SC-033 | (iii) | `Controller::register_computation_factory` | `src/runtime/pkg.generated.mbti:415` | 签名含 &ComputationHandle（D-11） | 未归类 |  |
| SC-034 | (iii) | `Controller::register_custom_computation_binding_factory` | `src/runtime/pkg.generated.mbti:417` | 签名含 &ComputationHandle（D-11） | 未归类 |  |
| SC-035 | (iii) | `Controller::register_custom_computation_factory` | `src/runtime/pkg.generated.mbti:418` | 签名含 &ComputationHandle（D-11） | 未归类 |  |
| SC-036 | (iii) | `Controller::resolved_handles` | `src/runtime/pkg.generated.mbti:430` | 签名含 &ComputationHandle（D-11） | 未归类 |  |
| SC-037 | (iii) | `Scheduler::new` | `src/runtime/pkg.generated.mbti:708` | 签名含 &ComputationHandle（D-11）；Scheduler 的公开方法（D-11） | 未归类 |  |
| SC-038 | (iii) | `Scheduler::new_with_schema` | `src/runtime/pkg.generated.mbti:709` | 签名含 &ComputationHandle（D-11）；Scheduler 的公开方法（D-11） | 未归类 |  |
| SC-039 | (iii) | `type ComputationBindingBuilder` | `src/runtime/pkg.generated.mbti:855` | 签名含 &ComputationHandle（D-11） | 未归类 |  |
| SC-040 | (iii) | `type ComputationBuilder` | `src/runtime/pkg.generated.mbti:857` | 签名含 &ComputationHandle（D-11） | 未归类 |  |
| SC-041 | (iii) | `Scheduler::last_routed_candidate_count` | `src/runtime/pkg.generated.mbti:706` | Scheduler 的公开方法（D-11） | 未归类 |  |
| SC-042 | (iii) | `Scheduler::last_routed_computation_ids` | `src/runtime/pkg.generated.mbti:707` | Scheduler 的公开方法（D-11） | 未归类 |  |

### 3.4 (iv) 计算输出变体

| 编号 | 来源 | 符号 | 位置 | 到达的汇点 / 交出的句柄 | 归类 | 依据 |
|---|---|---|---|---|---|---|
| OV-001 | (iv) | `ComputationOutput::Value(@driver.SqlValue)` | `src/runtime/pkg.generated.mbti:265` | 计算交给内核应用的输出变体（D-13、R-10） | 未归类 |  |
| OV-002 | (iv) | `ComputationOutput::RecordPatch(Map[String, @driver.SqlValue])` | `src/runtime/pkg.generated.mbti:266` | 计算交给内核应用的输出变体（D-13、R-10） | 未归类 |  |
| OV-003 | (iv) | `ComputationOutput::Mutations(Array[@storage.RecordMutationEvent])` | `src/runtime/pkg.generated.mbti:267` | 计算交给内核应用的输出变体（D-13、R-10） | 未归类 |  |
| OV-004 | (iv) | `ComputationOutput::Skip` | `src/runtime/pkg.generated.mbti:268` | 计算交给内核应用的输出变体（D-13、R-10） | 未归类 |  |
| OV-005 | (iv) | `ComputationOutput::AsyncScheduled(@json.Json)` | `src/runtime/pkg.generated.mbti:269` | 计算交给内核应用的输出变体（D-13、R-10） | 未归类 |  |
| OV-006 | (iv) | `ComputationOutput::FullRecomputeFallback(String)` | `src/runtime/pkg.generated.mbti:270` | 计算交给内核应用的输出变体（D-13、R-10） | 未归类 |  |
| OV-007 | (iv) | `AsyncComputeOutcome::SyncValue(@driver.SqlValue)` | `src/async_computations/pkg.generated.mbti:107` | 计算交给内核应用的输出变体（D-13、R-10） | 未归类 |  |
| OV-008 | (iv) | `AsyncComputeOutcome::SyncEntityRecords(Array[Map[String, @driver.SqlValue]])` | `src/async_computations/pkg.generated.mbti:108` | 计算交给内核应用的输出变体（D-13、R-10） | 未归类 |  |
| OV-009 | (iv) | `AsyncComputeOutcome::SyncRelationLinks(Array[AsyncRelationLink])` | `src/async_computations/pkg.generated.mbti:109` | 计算交给内核应用的输出变体（D-13、R-10） | 未归类 |  |
| OV-010 | (iv) | `AsyncComputeOutcome::SyncMutations(Array[@storage.RecordMutationEvent])` | `src/async_computations/pkg.generated.mbti:110` | 计算交给内核应用的输出变体（D-13、R-10） | 未归类 |  |
| OV-011 | (iv) | `AsyncComputeOutcome::Resolved(result~ : @json.Json, args~ : @json.Json)` | `src/async_computations/pkg.generated.mbti:111` | 计算交给内核应用的输出变体（D-13、R-10） | 未归类 |  |
| OV-012 | (iv) | `AsyncComputeOutcome::Async(args~ : @json.Json, freshness_key~ : String?)` | `src/async_computations/pkg.generated.mbti:112` | 计算交给内核应用的输出变体（D-13、R-10） | 未归类 |  |
| OV-013 | (iv) | `AsyncComputeOutcome::Skip` | `src/async_computations/pkg.generated.mbti:113` | 计算交给内核应用的输出变体（D-13、R-10） | 未归类 |  |
| OV-014 | (iv) | `AsyncReturnApplyResult::Value(@driver.SqlValue)` | `src/async_computations/pkg.generated.mbti:132` | 计算交给内核应用的输出变体（D-13、R-10） | 未归类 |  |
| OV-015 | (iv) | `AsyncReturnApplyResult::EntityRecords(Array[Map[String, @driver.SqlValue]])` | `src/async_computations/pkg.generated.mbti:133` | 计算交给内核应用的输出变体（D-13、R-10） | 未归类 |  |
| OV-016 | (iv) | `AsyncReturnApplyResult::RelationLinks(Array[AsyncRelationLink])` | `src/async_computations/pkg.generated.mbti:134` | 计算交给内核应用的输出变体（D-13、R-10） | 未归类 |  |
| OV-017 | (iv) | `AsyncReturnApplyResult::Mutations(Array[@storage.RecordMutationEvent])` | `src/async_computations/pkg.generated.mbti:135` | 计算交给内核应用的输出变体（D-13、R-10） | 未归类 |  |
| OV-018 | (iv) | `AsyncReturnApplyResult::NoOp` | `src/async_computations/pkg.generated.mbti:136` | 计算交给内核应用的输出变体（D-13、R-10） | 未归类 |  |

### 3.5 (v) 异步定义的 id 与任务表名使用点中不在前几节的

| 编号 | 来源 | 符号 | 位置 | 到达的汇点 / 交出的句柄 | 归类 | 依据 |
|---|---|---|---|---|---|---|
| AD-001 | (v) | `resolve_task_table_name` | `src/async_computations/ddl.mbt:5` | 异步定义的 id / 任务表名使用点：src/async_computations/ddl.mbt:5 | 未归类 |  |
| AD-002 | (v) | `AsyncComputationEngine::register` | `src/async_computations/engine.mbt:33` | 异步定义的 id / 任务表名使用点：src/async_computations/engine.mbt:37, src/async_computations/engine.mbt:42, src/async_computations/engine.mbt:43, src/async_computations/engine.mbt:45, src/async_computations/engine.mbt:59, src/async_computations/engine.mbt:60 | 未归类 |  |
| AD-003 | (v) | `AsyncComputationEngine::task_table_name` | `src/async_computations/engine.mbt:98` | 异步定义的 id / 任务表名使用点：src/async_computations/engine.mbt:102 | 未归类 |  |
| AD-004 | (v) | `AsyncComputationEngine::registered_computation_ids` | `src/async_computations/engine.mbt:107` | 异步定义的 id / 任务表名使用点：src/async_computations/engine.mbt:110 | 未归类 |  |
| AD-005 | (v) | `insert_pending_task_in_tx（非 pub）` | `src/async_computations/engine.mbt:159` | 异步定义的 id / 任务表名使用点：src/async_computations/engine.mbt:226, src/async_computations/engine.mbt:234, src/async_computations/engine.mbt:275, src/async_computations/engine.mbt:283 | 未归类 |  |
| AD-006 | (v) | `AsyncComputationEngine::list_tasks` | `src/async_computations/engine.mbt:468` | 异步定义的 id / 任务表名使用点：src/async_computations/engine.mbt:473 | 未归类 |  |
| AD-007 | (v) | `AsyncComputationEngine::find_task` | `src/async_computations/engine.mbt:497` | 异步定义的 id / 任务表名使用点：src/async_computations/engine.mbt:503 | 未归类 |  |
| AD-008 | (v) | `cleanup_single_task_table_in_tx（非 pub）` | `src/async_computations/engine.mbt:925` | 异步定义的 id / 任务表名使用点：src/async_computations/engine.mbt:1123, src/async_computations/engine.mbt:1128 | 未归类 |  |
| AD-009 | (v) | `execute_compute_outcome_in_tx（非 pub）` | `src/async_computations/handle.mbt:284` | 异步定义的 id / 任务表名使用点：src/async_computations/handle.mbt:325 | 未归类 |  |
| AD-010 | (v) | `impl @runtime.ComputationHandle for AsyncComputationHandle :: id` | `src/async_computations/handle.mbt:389` | 异步定义的 id / 任务表名使用点：src/async_computations/handle.mbt:390 | 未归类 |  |
| AD-011 | (v) | `impl @runtime.ComputationHandle for AsyncComputationHandle :: resolve_target_ids` | `src/async_computations/handle.mbt:481` | 异步定义的 id / 任务表名使用点：src/async_computations/handle.mbt:489 | 未归类 |  |

### 3.6 (vi) 存储写方法（机械派生的一组）

| 编号 | 来源 | 符号 | 位置 | 到达的汇点 / 交出的句柄 | 归类 | 依据 |
|---|---|---|---|---|---|---|
| SW-001 | (vi) | `ERStorage::atomic_compare_and_set` | `src/storage/atomic.mbt:679` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） | 本项关闭（处置：加闸） | 3.6 整组：满足 1 节 (viii)-7 的共用条件，按设计 D-03 机械登记——写方法的名单就是 (vi)-4 的派生结果，不逐个做语义裁定；整组计 1 个判断，不受 30 行上限约束（设计第 6 节「上限」末条）。本行：`src/storage/pkg.generated.mbti:235`，写入对象由调用方的参数给出（原子目标 `AtomicTarget`（记录字段或全局键）、期望值与新值），在调用方给的 driver（`&@driver.DatabaseDriver`）上执行。在 (vi)-4 的闭包（`$D/storage-edges.tsv`）里，经调用到达种子 `ERStorage::atomic_compare_and_set_in_tx`（`src/storage/atomic.mbt:441`；DML 调用点 `src/storage/atomic.mbt:506`、`src/storage/atomic.mbt:555`、`src/storage/atomic.mbt:620`、`src/storage/atomic.mbt:667`）。storage 包里没有派生字段守卫，本方法也不经任何交互、事件源或计算绑定的声明（(viii)-7 (b)）。接收者 `ERStorage` 在模块之外可得：HX-080 `ERStorage::new` 是公开构造函数；内核把自己持有的 `ERStorage` 交到调用方手里的位置是 HX-001、HX-053、HX-062、HX-073、HX-078、HX-079（出处：对 `$D/handout-derived.tsv` 的每一行取 `.mbti` 原行，筛出含 `ERStorage` 的 11 行，去掉 `ERStorage` 只作接收者或入参的 HX-052、HX-118、HX-119 与新建句柄的构造函数 HX-080、HX-081；与设计 F-7 的五处加 `Controller.storage` 相同）。写到哪个实体、关系或全局键由调用方的参数选定，不由 schema 声明静态确定，按 P-1 口径 (a) 不透明。处置：设计 D-03 给本方法加 `@kernel.Cap` 参数（M-03 第 (1) 步），内核内的调用方铸造能力。已锁定的 HX-001、HX-080、HX-081 以「SW-001–SW-044 加闸」为前提（契约 1 B (3a)），本行的处置与之一致。 |
| SW-002 | (vi) | `ERStorage::atomic_compare_and_set_global` | `src/storage/atomic.mbt:747` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） | 本项关闭（处置：加闸） | 3.6 整组：满足 1 节 (viii)-7 的共用条件，按设计 D-03 机械登记——写方法的名单就是 (vi)-4 的派生结果，不逐个做语义裁定；整组计 1 个判断，不受 30 行上限约束（设计第 6 节「上限」末条）。本行：`src/storage/pkg.generated.mbti:236`，写入对象由调用方的参数给出（全局键（`String`）、期望值与新值），在调用方给的 driver（`&@driver.DatabaseDriver`）上执行。在 (vi)-4 的闭包（`$D/storage-edges.tsv`）里，经调用到达种子 `ERStorage::atomic_compare_and_set_in_tx`（`src/storage/atomic.mbt:441`；DML 调用点 `src/storage/atomic.mbt:506`、`src/storage/atomic.mbt:555`、`src/storage/atomic.mbt:620`、`src/storage/atomic.mbt:667`）。storage 包里没有派生字段守卫，本方法也不经任何交互、事件源或计算绑定的声明（(viii)-7 (b)）。接收者 `ERStorage` 在模块之外可得：HX-080 `ERStorage::new` 是公开构造函数；内核把自己持有的 `ERStorage` 交到调用方手里的位置是 HX-001、HX-053、HX-062、HX-073、HX-078、HX-079（出处：对 `$D/handout-derived.tsv` 的每一行取 `.mbti` 原行，筛出含 `ERStorage` 的 11 行，去掉 `ERStorage` 只作接收者或入参的 HX-052、HX-118、HX-119 与新建句柄的构造函数 HX-080、HX-081；与设计 F-7 的五处加 `Controller.storage` 相同）。写到哪个实体、关系或全局键由调用方的参数选定，不由 schema 声明静态确定，按 P-1 口径 (a) 不透明。处置：设计 D-03 给本方法加 `@kernel.Cap` 参数（M-03 第 (1) 步），内核内的调用方铸造能力。已锁定的 HX-001、HX-080、HX-081 以「SW-001–SW-044 加闸」为前提（契约 1 B (3a)），本行的处置与之一致。 |
| SW-003 | (vi) | `ERStorage::atomic_compare_and_set_global_in_tx` | `src/storage/atomic.mbt:726` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） | 本项关闭（处置：加闸） | 3.6 整组：满足 1 节 (viii)-7 的共用条件，按设计 D-03 机械登记——写方法的名单就是 (vi)-4 的派生结果，不逐个做语义裁定；整组计 1 个判断，不受 30 行上限约束（设计第 6 节「上限」末条）。本行：`src/storage/pkg.generated.mbti:237`，写入对象由调用方的参数给出（全局键（`String`）、期望值与新值），在调用方给的事务（`&@driver.TransactionConn`）上执行。在 (vi)-4 的闭包（`$D/storage-edges.tsv`）里，经调用到达种子 `ERStorage::atomic_compare_and_set_in_tx`（`src/storage/atomic.mbt:441`；DML 调用点 `src/storage/atomic.mbt:506`、`src/storage/atomic.mbt:555`、`src/storage/atomic.mbt:620`、`src/storage/atomic.mbt:667`）。storage 包里没有派生字段守卫，本方法也不经任何交互、事件源或计算绑定的声明（(viii)-7 (b)）。接收者 `ERStorage` 在模块之外可得：HX-080 `ERStorage::new` 是公开构造函数；内核把自己持有的 `ERStorage` 交到调用方手里的位置是 HX-001、HX-053、HX-062、HX-073、HX-078、HX-079（出处：对 `$D/handout-derived.tsv` 的每一行取 `.mbti` 原行，筛出含 `ERStorage` 的 11 行，去掉 `ERStorage` 只作接收者或入参的 HX-052、HX-118、HX-119 与新建句柄的构造函数 HX-080、HX-081；与设计 F-7 的五处加 `Controller.storage` 相同）。写到哪个实体、关系或全局键由调用方的参数选定，不由 schema 声明静态确定，按 P-1 口径 (a) 不透明。处置：设计 D-03 给本方法加 `@kernel.Cap` 参数（M-03 第 (1) 步），内核内的调用方铸造能力。已锁定的 HX-001、HX-080、HX-081 以「SW-001–SW-044 加闸」为前提（契约 1 B (3a)），本行的处置与之一致。 |
| SW-004 | (vi) | `ERStorage::atomic_compare_and_set_in_tx` | `src/storage/atomic.mbt:441` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） | 本项关闭（处置：加闸） | 3.6 整组：满足 1 节 (viii)-7 的共用条件，按设计 D-03 机械登记——写方法的名单就是 (vi)-4 的派生结果，不逐个做语义裁定；整组计 1 个判断，不受 30 行上限约束（设计第 6 节「上限」末条）。本行：`src/storage/pkg.generated.mbti:238`，写入对象由调用方的参数给出（原子目标 `AtomicTarget`（记录字段或全局键）、期望值与新值），在调用方给的事务（`&@driver.TransactionConn`）上执行。本方法自身就是 (vi)-3 的种子（`$D/storage-seeds.tsv`），`ERStorage::atomic_compare_and_set_in_tx`（`src/storage/atomic.mbt:441`；DML 调用点 `src/storage/atomic.mbt:506`、`src/storage/atomic.mbt:555`、`src/storage/atomic.mbt:620`、`src/storage/atomic.mbt:667`）。storage 包里没有派生字段守卫，本方法也不经任何交互、事件源或计算绑定的声明（(viii)-7 (b)）。接收者 `ERStorage` 在模块之外可得：HX-080 `ERStorage::new` 是公开构造函数；内核把自己持有的 `ERStorage` 交到调用方手里的位置是 HX-001、HX-053、HX-062、HX-073、HX-078、HX-079（出处：对 `$D/handout-derived.tsv` 的每一行取 `.mbti` 原行，筛出含 `ERStorage` 的 11 行，去掉 `ERStorage` 只作接收者或入参的 HX-052、HX-118、HX-119 与新建句柄的构造函数 HX-080、HX-081；与设计 F-7 的五处加 `Controller.storage` 相同）。写到哪个实体、关系或全局键由调用方的参数选定，不由 schema 声明静态确定，按 P-1 口径 (a) 不透明。处置：设计 D-03 给本方法加 `@kernel.Cap` 参数（M-03 第 (1) 步），内核内的调用方铸造能力。已锁定的 HX-001、HX-080、HX-081 以「SW-001–SW-044 加闸」为前提（契约 1 B (3a)），本行的处置与之一致。 |
| SW-005 | (vi) | `ERStorage::atomic_delta` | `src/storage/concurrency_primitives.mbt:1921` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） | 本项关闭（处置：加闸） | 3.6 整组：满足 1 节 (viii)-7 的共用条件，按设计 D-03 机械登记——写方法的名单就是 (vi)-4 的派生结果，不逐个做语义裁定；整组计 1 个判断，不受 30 行上限约束（设计第 6 节「上限」末条）。本行：`src/storage/pkg.generated.mbti:239`，写入对象由调用方的参数给出（实体名、`MatchExp` 与各列的增量），在调用方给的 driver（`&@driver.DatabaseDriver`）上执行。在 (vi)-4 的闭包（`$D/storage-edges.tsv`）里，经调用到达种子 `ERStorage::atomic_delta_in_tx`（`src/storage/concurrency_primitives.mbt:1619`；DML 调用点 `src/storage/concurrency_primitives.mbt:1725`、`src/storage/concurrency_primitives.mbt:1840`）。storage 包里没有派生字段守卫，本方法也不经任何交互、事件源或计算绑定的声明（(viii)-7 (b)）。接收者 `ERStorage` 在模块之外可得：HX-080 `ERStorage::new` 是公开构造函数；内核把自己持有的 `ERStorage` 交到调用方手里的位置是 HX-001、HX-053、HX-062、HX-073、HX-078、HX-079（出处：对 `$D/handout-derived.tsv` 的每一行取 `.mbti` 原行，筛出含 `ERStorage` 的 11 行，去掉 `ERStorage` 只作接收者或入参的 HX-052、HX-118、HX-119 与新建句柄的构造函数 HX-080、HX-081；与设计 F-7 的五处加 `Controller.storage` 相同）。写到哪个实体、关系或全局键由调用方的参数选定，不由 schema 声明静态确定，按 P-1 口径 (a) 不透明。处置：设计 D-03 给本方法加 `@kernel.Cap` 参数（M-03 第 (1) 步），内核内的调用方铸造能力。已锁定的 HX-001、HX-080、HX-081 以「SW-001–SW-044 加闸」为前提（契约 1 B (3a)），本行的处置与之一致。 |
| SW-006 | (vi) | `ERStorage::atomic_delta_in_tx` | `src/storage/concurrency_primitives.mbt:1619` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） | 本项关闭（处置：加闸） | 3.6 整组：满足 1 节 (viii)-7 的共用条件，按设计 D-03 机械登记——写方法的名单就是 (vi)-4 的派生结果，不逐个做语义裁定；整组计 1 个判断，不受 30 行上限约束（设计第 6 节「上限」末条）。本行：`src/storage/pkg.generated.mbti:240`，写入对象由调用方的参数给出（实体名、`MatchExp` 与各列的增量），在调用方给的事务（`&@driver.TransactionConn`）上执行。本方法自身就是 (vi)-3 的种子（`$D/storage-seeds.tsv`），`ERStorage::atomic_delta_in_tx`（`src/storage/concurrency_primitives.mbt:1619`；DML 调用点 `src/storage/concurrency_primitives.mbt:1725`、`src/storage/concurrency_primitives.mbt:1840`）。storage 包里没有派生字段守卫，本方法也不经任何交互、事件源或计算绑定的声明（(viii)-7 (b)）。接收者 `ERStorage` 在模块之外可得：HX-080 `ERStorage::new` 是公开构造函数；内核把自己持有的 `ERStorage` 交到调用方手里的位置是 HX-001、HX-053、HX-062、HX-073、HX-078、HX-079（出处：对 `$D/handout-derived.tsv` 的每一行取 `.mbti` 原行，筛出含 `ERStorage` 的 11 行，去掉 `ERStorage` 只作接收者或入参的 HX-052、HX-118、HX-119 与新建句柄的构造函数 HX-080、HX-081；与设计 F-7 的五处加 `Controller.storage` 相同）。写到哪个实体、关系或全局键由调用方的参数选定，不由 schema 声明静态确定，按 P-1 口径 (a) 不透明。处置：设计 D-03 给本方法加 `@kernel.Cap` 参数（M-03 第 (1) 步），内核内的调用方铸造能力。已锁定的 HX-001、HX-080、HX-081 以「SW-001–SW-044 加闸」为前提（契约 1 B (3a)），本行的处置与之一致。 |
| SW-007 | (vi) | `ERStorage::atomic_increment` | `src/storage/atomic.mbt:420` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） | 本项关闭（处置：加闸） | 3.6 整组：满足 1 节 (viii)-7 的共用条件，按设计 D-03 机械登记——写方法的名单就是 (vi)-4 的派生结果，不逐个做语义裁定；整组计 1 个判断，不受 30 行上限约束（设计第 6 节「上限」末条）。本行：`src/storage/pkg.generated.mbti:241`，写入对象由调用方的参数给出（原子目标 `AtomicTarget`（记录字段或全局键）与增量），在调用方给的 driver（`&@driver.DatabaseDriver`）上执行。在 (vi)-4 的闭包（`$D/storage-edges.tsv`）里，经调用到达种子 `ERStorage::atomic_increment_in_tx`（`src/storage/atomic.mbt:144`；DML 调用点 `src/storage/atomic.mbt:272`、`src/storage/atomic.mbt:343`、`src/storage/atomic.mbt:228`、`src/storage/atomic.mbt:303`、`src/storage/atomic.mbt:383`）。storage 包里没有派生字段守卫，本方法也不经任何交互、事件源或计算绑定的声明（(viii)-7 (b)）。接收者 `ERStorage` 在模块之外可得：HX-080 `ERStorage::new` 是公开构造函数；内核把自己持有的 `ERStorage` 交到调用方手里的位置是 HX-001、HX-053、HX-062、HX-073、HX-078、HX-079（出处：对 `$D/handout-derived.tsv` 的每一行取 `.mbti` 原行，筛出含 `ERStorage` 的 11 行，去掉 `ERStorage` 只作接收者或入参的 HX-052、HX-118、HX-119 与新建句柄的构造函数 HX-080、HX-081；与设计 F-7 的五处加 `Controller.storage` 相同）。写到哪个实体、关系或全局键由调用方的参数选定，不由 schema 声明静态确定，按 P-1 口径 (a) 不透明。处置：设计 D-03 给本方法加 `@kernel.Cap` 参数（M-03 第 (1) 步），内核内的调用方铸造能力。已锁定的 HX-001、HX-080、HX-081 以「SW-001–SW-044 加闸」为前提（契约 1 B (3a)），本行的处置与之一致。 |
| SW-008 | (vi) | `ERStorage::atomic_increment_global` | `src/storage/atomic.mbt:715` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） | 本项关闭（处置：加闸） | 3.6 整组：满足 1 节 (viii)-7 的共用条件，按设计 D-03 机械登记——写方法的名单就是 (vi)-4 的派生结果，不逐个做语义裁定；整组计 1 个判断，不受 30 行上限约束（设计第 6 节「上限」末条）。本行：`src/storage/pkg.generated.mbti:242`，写入对象由调用方的参数给出（全局键（`String`）与增量），在调用方给的 driver（`&@driver.DatabaseDriver`）上执行。在 (vi)-4 的闭包（`$D/storage-edges.tsv`）里，经调用到达种子 `ERStorage::atomic_increment_in_tx`（`src/storage/atomic.mbt:144`；DML 调用点 `src/storage/atomic.mbt:272`、`src/storage/atomic.mbt:343`、`src/storage/atomic.mbt:228`、`src/storage/atomic.mbt:303`、`src/storage/atomic.mbt:383`）。storage 包里没有派生字段守卫，本方法也不经任何交互、事件源或计算绑定的声明（(viii)-7 (b)）。接收者 `ERStorage` 在模块之外可得：HX-080 `ERStorage::new` 是公开构造函数；内核把自己持有的 `ERStorage` 交到调用方手里的位置是 HX-001、HX-053、HX-062、HX-073、HX-078、HX-079（出处：对 `$D/handout-derived.tsv` 的每一行取 `.mbti` 原行，筛出含 `ERStorage` 的 11 行，去掉 `ERStorage` 只作接收者或入参的 HX-052、HX-118、HX-119 与新建句柄的构造函数 HX-080、HX-081；与设计 F-7 的五处加 `Controller.storage` 相同）。写到哪个实体、关系或全局键由调用方的参数选定，不由 schema 声明静态确定，按 P-1 口径 (a) 不透明。处置：设计 D-03 给本方法加 `@kernel.Cap` 参数（M-03 第 (1) 步），内核内的调用方铸造能力。已锁定的 HX-001、HX-080、HX-081 以「SW-001–SW-044 加闸」为前提（契约 1 B (3a)），本行的处置与之一致。 |
| SW-009 | (vi) | `ERStorage::atomic_increment_global_in_tx` | `src/storage/atomic.mbt:704` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） | 本项关闭（处置：加闸） | 3.6 整组：满足 1 节 (viii)-7 的共用条件，按设计 D-03 机械登记——写方法的名单就是 (vi)-4 的派生结果，不逐个做语义裁定；整组计 1 个判断，不受 30 行上限约束（设计第 6 节「上限」末条）。本行：`src/storage/pkg.generated.mbti:243`，写入对象由调用方的参数给出（全局键（`String`）与增量），在调用方给的事务（`&@driver.TransactionConn`）上执行。在 (vi)-4 的闭包（`$D/storage-edges.tsv`）里，经调用到达种子 `ERStorage::atomic_increment_in_tx`（`src/storage/atomic.mbt:144`；DML 调用点 `src/storage/atomic.mbt:272`、`src/storage/atomic.mbt:343`、`src/storage/atomic.mbt:228`、`src/storage/atomic.mbt:303`、`src/storage/atomic.mbt:383`）。storage 包里没有派生字段守卫，本方法也不经任何交互、事件源或计算绑定的声明（(viii)-7 (b)）。接收者 `ERStorage` 在模块之外可得：HX-080 `ERStorage::new` 是公开构造函数；内核把自己持有的 `ERStorage` 交到调用方手里的位置是 HX-001、HX-053、HX-062、HX-073、HX-078、HX-079（出处：对 `$D/handout-derived.tsv` 的每一行取 `.mbti` 原行，筛出含 `ERStorage` 的 11 行，去掉 `ERStorage` 只作接收者或入参的 HX-052、HX-118、HX-119 与新建句柄的构造函数 HX-080、HX-081；与设计 F-7 的五处加 `Controller.storage` 相同）。写到哪个实体、关系或全局键由调用方的参数选定，不由 schema 声明静态确定，按 P-1 口径 (a) 不透明。处置：设计 D-03 给本方法加 `@kernel.Cap` 参数（M-03 第 (1) 步），内核内的调用方铸造能力。已锁定的 HX-001、HX-080、HX-081 以「SW-001–SW-044 加闸」为前提（契约 1 B (3a)），本行的处置与之一致。 |
| SW-010 | (vi) | `ERStorage::atomic_increment_in_tx` | `src/storage/atomic.mbt:144` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） | 本项关闭（处置：加闸） | 3.6 整组：满足 1 节 (viii)-7 的共用条件，按设计 D-03 机械登记——写方法的名单就是 (vi)-4 的派生结果，不逐个做语义裁定；整组计 1 个判断，不受 30 行上限约束（设计第 6 节「上限」末条）。本行：`src/storage/pkg.generated.mbti:244`，写入对象由调用方的参数给出（原子目标 `AtomicTarget`（记录字段或全局键）与增量），在调用方给的事务（`&@driver.TransactionConn`）上执行。本方法自身就是 (vi)-3 的种子（`$D/storage-seeds.tsv`），`ERStorage::atomic_increment_in_tx`（`src/storage/atomic.mbt:144`；DML 调用点 `src/storage/atomic.mbt:272`、`src/storage/atomic.mbt:343`、`src/storage/atomic.mbt:228`、`src/storage/atomic.mbt:303`、`src/storage/atomic.mbt:383`）。storage 包里没有派生字段守卫，本方法也不经任何交互、事件源或计算绑定的声明（(viii)-7 (b)）。接收者 `ERStorage` 在模块之外可得：HX-080 `ERStorage::new` 是公开构造函数；内核把自己持有的 `ERStorage` 交到调用方手里的位置是 HX-001、HX-053、HX-062、HX-073、HX-078、HX-079（出处：对 `$D/handout-derived.tsv` 的每一行取 `.mbti` 原行，筛出含 `ERStorage` 的 11 行，去掉 `ERStorage` 只作接收者或入参的 HX-052、HX-118、HX-119 与新建句柄的构造函数 HX-080、HX-081；与设计 F-7 的五处加 `Controller.storage` 相同）。写到哪个实体、关系或全局键由调用方的参数选定，不由 schema 声明静态确定，按 P-1 口径 (a) 不透明。处置：设计 D-03 给本方法加 `@kernel.Cap` 参数（M-03 第 (1) 步），内核内的调用方铸造能力。已锁定的 HX-001、HX-080、HX-081 以「SW-001–SW-044 加闸」为前提（契约 1 B (3a)），本行的处置与之一致。 |
| SW-011 | (vi) | `ERStorage::claim_dispatch_idempotency_in_tx` | `src/storage/idempotency.mbt:221` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） | 本项关闭（处置：加闸） | 3.6 整组：满足 1 节 (viii)-7 的共用条件，按设计 D-03 机械登记——写方法的名单就是 (vi)-4 的派生结果，不逐个做语义裁定；整组计 1 个判断，不受 30 行上限约束（设计第 6 节「上限」末条）。本行：`src/storage/pkg.generated.mbti:246`，写入对象由调用方的参数给出（作用域命名空间、幂等键与时间戳；写的是框架表 `_DispatchIdempotency_`（`src/storage/idempotency.mbt:4`）），在调用方给的事务（`&@driver.TransactionConn`）上执行。本方法自身就是 (vi)-3 的种子（`$D/storage-seeds.tsv`），`ERStorage::claim_dispatch_idempotency_in_tx`（`src/storage/idempotency.mbt:221`；DML 调用点 `src/storage/idempotency.mbt:263`）。storage 包里没有派生字段守卫，本方法也不经任何交互、事件源或计算绑定的声明（(viii)-7 (b)）。接收者 `ERStorage` 在模块之外可得：HX-080 `ERStorage::new` 是公开构造函数；内核把自己持有的 `ERStorage` 交到调用方手里的位置是 HX-001、HX-053、HX-062、HX-073、HX-078、HX-079（出处：对 `$D/handout-derived.tsv` 的每一行取 `.mbti` 原行，筛出含 `ERStorage` 的 11 行，去掉 `ERStorage` 只作接收者或入参的 HX-052、HX-118、HX-119 与新建句柄的构造函数 HX-080、HX-081；与设计 F-7 的五处加 `Controller.storage` 相同）。本方法写的是固定的框架表 `_DispatchIdempotency_`，调用方选的是其中的行键与内容；归类不靠 P-1 的不透明论断，而靠设计 D-03 与任务文件 P-4 的立项期补充结论三（`docs/write-surface-closure/write-surface-closure-task.md` 第 499 行）：`ERStorage` 的写方法逐个做到模块之外不可调用，名单按 (vi)-4 机械派生、整组加闸，不逐个做语义裁定。处置：设计 D-03 给本方法加 `@kernel.Cap` 参数（M-03 第 (1) 步），内核内的调用方铸造能力。已锁定的 HX-001、HX-080、HX-081 以「SW-001–SW-044 加闸」为前提（契约 1 B (3a)），本行的处置与之一致。 |
| SW-012 | (vi) | `ERStorage::compare_and_set_record` | `src/storage/concurrency_primitives.mbt:458` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） | 本项关闭（处置：加闸） | 3.6 整组：满足 1 节 (viii)-7 的共用条件，按设计 D-03 机械登记——写方法的名单就是 (vi)-4 的派生结果，不逐个做语义裁定；整组计 1 个判断，不受 30 行上限约束（设计第 6 节「上限」末条）。本行：`src/storage/pkg.generated.mbti:247`，写入对象由调用方的参数给出（实体名、记录 id、补丁与期望的状态、版本或围栏），在调用方给的 driver（`&@driver.DatabaseDriver`）上执行。在 (vi)-4 的闭包（`$D/storage-edges.tsv`）里，经调用到达种子 `ERStorage::compare_and_set_record_in_tx_inner`（`src/storage/concurrency_primitives.mbt:113`；DML 调用点 `src/storage/concurrency_primitives.mbt:247`、`src/storage/concurrency_primitives.mbt:387`）。另在 S5 闭包里（附录 C，`$D/s5-edges.tsv`），即经调用还到达大对象存储的 `put` 或 `delete`（汇点 S5，第 1 节 (ix)）。storage 包里没有派生字段守卫，本方法也不经任何交互、事件源或计算绑定的声明（(viii)-7 (b)）。接收者 `ERStorage` 在模块之外可得：HX-080 `ERStorage::new` 是公开构造函数；内核把自己持有的 `ERStorage` 交到调用方手里的位置是 HX-001、HX-053、HX-062、HX-073、HX-078、HX-079（出处：对 `$D/handout-derived.tsv` 的每一行取 `.mbti` 原行，筛出含 `ERStorage` 的 11 行，去掉 `ERStorage` 只作接收者或入参的 HX-052、HX-118、HX-119 与新建句柄的构造函数 HX-080、HX-081；与设计 F-7 的五处加 `Controller.storage` 相同）。写到哪个实体、关系或全局键由调用方的参数选定，不由 schema 声明静态确定，按 P-1 口径 (a) 不透明。处置：设计 D-03 给本方法加 `@kernel.Cap` 参数（M-03 第 (1) 步），内核内的调用方铸造能力。已锁定的 HX-001、HX-080、HX-081 以「SW-001–SW-044 加闸」为前提（契约 1 B (3a)），本行的处置与之一致。 |
| SW-013 | (vi) | `ERStorage::compare_and_set_record_in_tx` | `src/storage/concurrency_primitives.mbt:85` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） | 本项关闭（处置：加闸） | 3.6 整组：满足 1 节 (viii)-7 的共用条件，按设计 D-03 机械登记——写方法的名单就是 (vi)-4 的派生结果，不逐个做语义裁定；整组计 1 个判断，不受 30 行上限约束（设计第 6 节「上限」末条）。本行：`src/storage/pkg.generated.mbti:248`，写入对象由调用方的参数给出（实体名、记录 id、补丁与期望的状态、版本或围栏），在调用方给的事务（`&@driver.TransactionConn`）上执行。在 (vi)-4 的闭包（`$D/storage-edges.tsv`）里，经调用到达种子 `ERStorage::compare_and_set_record_in_tx_inner`（`src/storage/concurrency_primitives.mbt:113`；DML 调用点 `src/storage/concurrency_primitives.mbt:247`、`src/storage/concurrency_primitives.mbt:387`）。另在 S5 闭包里（附录 C，`$D/s5-edges.tsv`），即经调用还到达大对象存储的 `put` 或 `delete`（汇点 S5，第 1 节 (ix)）。storage 包里没有派生字段守卫，本方法也不经任何交互、事件源或计算绑定的声明（(viii)-7 (b)）。接收者 `ERStorage` 在模块之外可得：HX-080 `ERStorage::new` 是公开构造函数；内核把自己持有的 `ERStorage` 交到调用方手里的位置是 HX-001、HX-053、HX-062、HX-073、HX-078、HX-079（出处：对 `$D/handout-derived.tsv` 的每一行取 `.mbti` 原行，筛出含 `ERStorage` 的 11 行，去掉 `ERStorage` 只作接收者或入参的 HX-052、HX-118、HX-119 与新建句柄的构造函数 HX-080、HX-081；与设计 F-7 的五处加 `Controller.storage` 相同）。写到哪个实体、关系或全局键由调用方的参数选定，不由 schema 声明静态确定，按 P-1 口径 (a) 不透明。处置：设计 D-03 给本方法加 `@kernel.Cap` 参数（M-03 第 (1) 步），内核内的调用方铸造能力。已锁定的 HX-001、HX-080、HX-081 以「SW-001–SW-044 加闸」为前提（契约 1 B (3a)），本行的处置与之一致。 |
| SW-014 | (vi) | `ERStorage::compare_and_set_relation` | `src/storage/concurrency_primitives.mbt:752` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） | 本项关闭（处置：加闸） | 3.6 整组：满足 1 节 (viii)-7 的共用条件，按设计 D-03 机械登记——写方法的名单就是 (vi)-4 的派生结果，不逐个做语义裁定；整组计 1 个判断，不受 30 行上限约束（设计第 6 节「上限」末条）。本行：`src/storage/pkg.generated.mbti:249`，写入对象由调用方的参数给出（关系名、连接 id、补丁与期望的状态、版本或围栏），在调用方给的 driver（`&@driver.DatabaseDriver`）上执行。在 (vi)-4 的闭包（`$D/storage-edges.tsv`）里，经调用到达种子 `ERStorage::compare_and_set_relation_in_tx_inner`（`src/storage/concurrency_primitives.mbt:523`；DML 调用点 `src/storage/concurrency_primitives.mbt:698`）。另在 S5 闭包里（附录 C，`$D/s5-edges.tsv`），即经调用还到达大对象存储的 `put` 或 `delete`（汇点 S5，第 1 节 (ix)）。storage 包里没有派生字段守卫，本方法也不经任何交互、事件源或计算绑定的声明（(viii)-7 (b)）。接收者 `ERStorage` 在模块之外可得：HX-080 `ERStorage::new` 是公开构造函数；内核把自己持有的 `ERStorage` 交到调用方手里的位置是 HX-001、HX-053、HX-062、HX-073、HX-078、HX-079（出处：对 `$D/handout-derived.tsv` 的每一行取 `.mbti` 原行，筛出含 `ERStorage` 的 11 行，去掉 `ERStorage` 只作接收者或入参的 HX-052、HX-118、HX-119 与新建句柄的构造函数 HX-080、HX-081；与设计 F-7 的五处加 `Controller.storage` 相同）。写到哪个实体、关系或全局键由调用方的参数选定，不由 schema 声明静态确定，按 P-1 口径 (a) 不透明。处置：设计 D-03 给本方法加 `@kernel.Cap` 参数（M-03 第 (1) 步），内核内的调用方铸造能力。已锁定的 HX-001、HX-080、HX-081 以「SW-001–SW-044 加闸」为前提（契约 1 B (3a)），本行的处置与之一致。 |
| SW-015 | (vi) | `ERStorage::compare_and_set_relation_in_tx` | `src/storage/concurrency_primitives.mbt:497` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） | 本项关闭（处置：加闸） | 3.6 整组：满足 1 节 (viii)-7 的共用条件，按设计 D-03 机械登记——写方法的名单就是 (vi)-4 的派生结果，不逐个做语义裁定；整组计 1 个判断，不受 30 行上限约束（设计第 6 节「上限」末条）。本行：`src/storage/pkg.generated.mbti:250`，写入对象由调用方的参数给出（关系名、连接 id、补丁与期望的状态、版本或围栏），在调用方给的事务（`&@driver.TransactionConn`）上执行。在 (vi)-4 的闭包（`$D/storage-edges.tsv`）里，经调用到达种子 `ERStorage::compare_and_set_relation_in_tx_inner`（`src/storage/concurrency_primitives.mbt:523`；DML 调用点 `src/storage/concurrency_primitives.mbt:698`）。另在 S5 闭包里（附录 C，`$D/s5-edges.tsv`），即经调用还到达大对象存储的 `put` 或 `delete`（汇点 S5，第 1 节 (ix)）。storage 包里没有派生字段守卫，本方法也不经任何交互、事件源或计算绑定的声明（(viii)-7 (b)）。接收者 `ERStorage` 在模块之外可得：HX-080 `ERStorage::new` 是公开构造函数；内核把自己持有的 `ERStorage` 交到调用方手里的位置是 HX-001、HX-053、HX-062、HX-073、HX-078、HX-079（出处：对 `$D/handout-derived.tsv` 的每一行取 `.mbti` 原行，筛出含 `ERStorage` 的 11 行，去掉 `ERStorage` 只作接收者或入参的 HX-052、HX-118、HX-119 与新建句柄的构造函数 HX-080、HX-081；与设计 F-7 的五处加 `Controller.storage` 相同）。写到哪个实体、关系或全局键由调用方的参数选定，不由 schema 声明静态确定，按 P-1 口径 (a) 不透明。处置：设计 D-03 给本方法加 `@kernel.Cap` 参数（M-03 第 (1) 步），内核内的调用方铸造能力。已锁定的 HX-001、HX-080、HX-081 以「SW-001–SW-044 加闸」为前提（契约 1 B (3a)），本行的处置与之一致。 |
| SW-016 | (vi) | `ERStorage::create` | `src/storage/er_storage.mbt:5180` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） | 本项关闭（处置：加闸） | 3.6 整组：满足 1 节 (viii)-7 的共用条件，按设计 D-03 机械登记——写方法的名单就是 (vi)-4 的派生结果，不逐个做语义裁定；整组计 1 个判断，不受 30 行上限约束（设计第 6 节「上限」末条）。本行：`src/storage/pkg.generated.mbti:254`，写入对象由调用方的参数给出（实体名与记录数据），在调用方给的 driver（`&@driver.DatabaseDriver`）上执行。在 (vi)-4 的闭包（`$D/storage-edges.tsv`）里，经调用到达种子 `ERStorage::create_in_tx_with_ledger`（`src/storage/er_storage.mbt:661`；DML 调用点 `src/storage/er_storage.mbt:868`、`src/storage/er_storage.mbt:929`）。另在 S5 闭包里（附录 C，`$D/s5-edges.tsv`），即经调用还到达大对象存储的 `put` 或 `delete`（汇点 S5，第 1 节 (ix)）。storage 包里没有派生字段守卫，本方法也不经任何交互、事件源或计算绑定的声明（(viii)-7 (b)）。接收者 `ERStorage` 在模块之外可得：HX-080 `ERStorage::new` 是公开构造函数；内核把自己持有的 `ERStorage` 交到调用方手里的位置是 HX-001、HX-053、HX-062、HX-073、HX-078、HX-079（出处：对 `$D/handout-derived.tsv` 的每一行取 `.mbti` 原行，筛出含 `ERStorage` 的 11 行，去掉 `ERStorage` 只作接收者或入参的 HX-052、HX-118、HX-119 与新建句柄的构造函数 HX-080、HX-081；与设计 F-7 的五处加 `Controller.storage` 相同）。写到哪个实体、关系或全局键由调用方的参数选定，不由 schema 声明静态确定，按 P-1 口径 (a) 不透明。处置：设计 D-03 给本方法加 `@kernel.Cap` 参数（M-03 第 (1) 步），内核内的调用方铸造能力。已锁定的 HX-001、HX-080、HX-081 以「SW-001–SW-044 加闸」为前提（契约 1 B (3a)），本行的处置与之一致。 |
| SW-017 | (vi) | `ERStorage::create_batch` | `src/storage/er_storage.mbt:5203` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） | 本项关闭（处置：加闸） | 3.6 整组：满足 1 节 (viii)-7 的共用条件，按设计 D-03 机械登记——写方法的名单就是 (vi)-4 的派生结果，不逐个做语义裁定；整组计 1 个判断，不受 30 行上限约束（设计第 6 节「上限」末条）。本行：`src/storage/pkg.generated.mbti:255`，写入对象由调用方的参数给出（实体名与多行记录数据），在调用方给的 driver（`&@driver.DatabaseDriver`）上执行。在 (vi)-4 的闭包（`$D/storage-edges.tsv`）里，经调用到达种子 `ERStorage::create_batch_in_tx_with_ledger`（`src/storage/er_storage.mbt:1005`；DML 调用点 `src/storage/er_storage.mbt:1274`）、`ERStorage::create_in_tx_with_ledger`（`src/storage/er_storage.mbt:661`；DML 调用点 `src/storage/er_storage.mbt:868`、`src/storage/er_storage.mbt:929`）。另在 S5 闭包里（附录 C，`$D/s5-edges.tsv`），即经调用还到达大对象存储的 `put` 或 `delete`（汇点 S5，第 1 节 (ix)）。storage 包里没有派生字段守卫，本方法也不经任何交互、事件源或计算绑定的声明（(viii)-7 (b)）。接收者 `ERStorage` 在模块之外可得：HX-080 `ERStorage::new` 是公开构造函数；内核把自己持有的 `ERStorage` 交到调用方手里的位置是 HX-001、HX-053、HX-062、HX-073、HX-078、HX-079（出处：对 `$D/handout-derived.tsv` 的每一行取 `.mbti` 原行，筛出含 `ERStorage` 的 11 行，去掉 `ERStorage` 只作接收者或入参的 HX-052、HX-118、HX-119 与新建句柄的构造函数 HX-080、HX-081；与设计 F-7 的五处加 `Controller.storage` 相同）。写到哪个实体、关系或全局键由调用方的参数选定，不由 schema 声明静态确定，按 P-1 口径 (a) 不透明。处置：设计 D-03 给本方法加 `@kernel.Cap` 参数（M-03 第 (1) 步），内核内的调用方铸造能力。已锁定的 HX-001、HX-080、HX-081 以「SW-001–SW-044 加闸」为前提（契约 1 B (3a)），本行的处置与之一致。 |
| SW-018 | (vi) | `ERStorage::create_batch_in_tx` | `src/storage/er_storage.mbt:978` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） | 本项关闭（处置：加闸） | 3.6 整组：满足 1 节 (viii)-7 的共用条件，按设计 D-03 机械登记——写方法的名单就是 (vi)-4 的派生结果，不逐个做语义裁定；整组计 1 个判断，不受 30 行上限约束（设计第 6 节「上限」末条）。本行：`src/storage/pkg.generated.mbti:256`，写入对象由调用方的参数给出（实体名与多行记录数据），在调用方给的事务（`&@driver.TransactionConn`）上执行。在 (vi)-4 的闭包（`$D/storage-edges.tsv`）里，经调用到达种子 `ERStorage::create_batch_in_tx_with_ledger`（`src/storage/er_storage.mbt:1005`；DML 调用点 `src/storage/er_storage.mbt:1274`）、`ERStorage::create_in_tx_with_ledger`（`src/storage/er_storage.mbt:661`；DML 调用点 `src/storage/er_storage.mbt:868`、`src/storage/er_storage.mbt:929`）。另在 S5 闭包里（附录 C，`$D/s5-edges.tsv`），即经调用还到达大对象存储的 `put` 或 `delete`（汇点 S5，第 1 节 (ix)）。storage 包里没有派生字段守卫，本方法也不经任何交互、事件源或计算绑定的声明（(viii)-7 (b)）。接收者 `ERStorage` 在模块之外可得：HX-080 `ERStorage::new` 是公开构造函数；内核把自己持有的 `ERStorage` 交到调用方手里的位置是 HX-001、HX-053、HX-062、HX-073、HX-078、HX-079（出处：对 `$D/handout-derived.tsv` 的每一行取 `.mbti` 原行，筛出含 `ERStorage` 的 11 行，去掉 `ERStorage` 只作接收者或入参的 HX-052、HX-118、HX-119 与新建句柄的构造函数 HX-080、HX-081；与设计 F-7 的五处加 `Controller.storage` 相同）。写到哪个实体、关系或全局键由调用方的参数选定，不由 schema 声明静态确定，按 P-1 口径 (a) 不透明。处置：设计 D-03 给本方法加 `@kernel.Cap` 参数（M-03 第 (1) 步），内核内的调用方铸造能力。已锁定的 HX-001、HX-080、HX-081 以「SW-001–SW-044 加闸」为前提（契约 1 B (3a)），本行的处置与之一致。 |
| SW-019 | (vi) | `ERStorage::create_in_tx` | `src/storage/er_storage.mbt:642` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） | 本项关闭（处置：加闸） | 3.6 整组：满足 1 节 (viii)-7 的共用条件，按设计 D-03 机械登记——写方法的名单就是 (vi)-4 的派生结果，不逐个做语义裁定；整组计 1 个判断，不受 30 行上限约束（设计第 6 节「上限」末条）。本行：`src/storage/pkg.generated.mbti:257`，写入对象由调用方的参数给出（实体名与记录数据），在调用方给的事务（`&@driver.TransactionConn`）上执行。在 (vi)-4 的闭包（`$D/storage-edges.tsv`）里，经调用到达种子 `ERStorage::create_in_tx_with_ledger`（`src/storage/er_storage.mbt:661`；DML 调用点 `src/storage/er_storage.mbt:868`、`src/storage/er_storage.mbt:929`）。另在 S5 闭包里（附录 C，`$D/s5-edges.tsv`），即经调用还到达大对象存储的 `put` 或 `delete`（汇点 S5，第 1 节 (ix)）。storage 包里没有派生字段守卫，本方法也不经任何交互、事件源或计算绑定的声明（(viii)-7 (b)）。接收者 `ERStorage` 在模块之外可得：HX-080 `ERStorage::new` 是公开构造函数；内核把自己持有的 `ERStorage` 交到调用方手里的位置是 HX-001、HX-053、HX-062、HX-073、HX-078、HX-079（出处：对 `$D/handout-derived.tsv` 的每一行取 `.mbti` 原行，筛出含 `ERStorage` 的 11 行，去掉 `ERStorage` 只作接收者或入参的 HX-052、HX-118、HX-119 与新建句柄的构造函数 HX-080、HX-081；与设计 F-7 的五处加 `Controller.storage` 相同）。写到哪个实体、关系或全局键由调用方的参数选定，不由 schema 声明静态确定，按 P-1 口径 (a) 不透明。处置：设计 D-03 给本方法加 `@kernel.Cap` 参数（M-03 第 (1) 步），内核内的调用方铸造能力。已锁定的 HX-001、HX-080、HX-081 以「SW-001–SW-044 加闸」为前提（契约 1 B (3a)），本行的处置与之一致。 |
| SW-020 | (vi) | `ERStorage::create_relation` | `src/storage/er_storage.mbt:5280` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） | 本项关闭（处置：加闸） | 3.6 整组：满足 1 节 (viii)-7 的共用条件，按设计 D-03 机械登记——写方法的名单就是 (vi)-4 的派生结果，不逐个做语义裁定；整组计 1 个判断，不受 30 行上限约束（设计第 6 节「上限」末条）。本行：`src/storage/pkg.generated.mbti:258`，写入对象由调用方的参数给出（关系名、源 id、目标 id 与关系属性），在调用方给的 driver（`&@driver.DatabaseDriver`）上执行。在 (vi)-4 的闭包（`$D/storage-edges.tsv`）里，经调用到达种子 `ERStorage::create_relation_in_tx_with_ledger`（`src/storage/er_storage.mbt:4172`；DML 调用点 `src/storage/er_storage.mbt:4461`）、`ERStorage::update_in_tx_with_ledger`（`src/storage/er_storage.mbt:2788`；DML 调用点 `src/storage/er_storage.mbt:3117`、`src/storage/er_storage.mbt:2900`、`src/storage/er_storage.mbt:3084`）。另在 S5 闭包里（附录 C，`$D/s5-edges.tsv`），即经调用还到达大对象存储的 `put` 或 `delete`（汇点 S5，第 1 节 (ix)）。storage 包里没有派生字段守卫，本方法也不经任何交互、事件源或计算绑定的声明（(viii)-7 (b)）。接收者 `ERStorage` 在模块之外可得：HX-080 `ERStorage::new` 是公开构造函数；内核把自己持有的 `ERStorage` 交到调用方手里的位置是 HX-001、HX-053、HX-062、HX-073、HX-078、HX-079（出处：对 `$D/handout-derived.tsv` 的每一行取 `.mbti` 原行，筛出含 `ERStorage` 的 11 行，去掉 `ERStorage` 只作接收者或入参的 HX-052、HX-118、HX-119 与新建句柄的构造函数 HX-080、HX-081；与设计 F-7 的五处加 `Controller.storage` 相同）。写到哪个实体、关系或全局键由调用方的参数选定，不由 schema 声明静态确定，按 P-1 口径 (a) 不透明。处置：设计 D-03 给本方法加 `@kernel.Cap` 参数（M-03 第 (1) 步），内核内的调用方铸造能力。已锁定的 HX-001、HX-080、HX-081 以「SW-001–SW-044 加闸」为前提（契约 1 B (3a)），本行的处置与之一致。 |
| SW-021 | (vi) | `ERStorage::create_relation_in_tx` | `src/storage/er_storage.mbt:4149` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） | 本项关闭（处置：加闸） | 3.6 整组：满足 1 节 (viii)-7 的共用条件，按设计 D-03 机械登记——写方法的名单就是 (vi)-4 的派生结果，不逐个做语义裁定；整组计 1 个判断，不受 30 行上限约束（设计第 6 节「上限」末条）。本行：`src/storage/pkg.generated.mbti:259`，写入对象由调用方的参数给出（关系名、源 id、目标 id 与关系属性），在调用方给的事务（`&@driver.TransactionConn`）上执行。在 (vi)-4 的闭包（`$D/storage-edges.tsv`）里，经调用到达种子 `ERStorage::create_relation_in_tx_with_ledger`（`src/storage/er_storage.mbt:4172`；DML 调用点 `src/storage/er_storage.mbt:4461`）、`ERStorage::update_in_tx_with_ledger`（`src/storage/er_storage.mbt:2788`；DML 调用点 `src/storage/er_storage.mbt:3117`、`src/storage/er_storage.mbt:2900`、`src/storage/er_storage.mbt:3084`）。另在 S5 闭包里（附录 C，`$D/s5-edges.tsv`），即经调用还到达大对象存储的 `put` 或 `delete`（汇点 S5，第 1 节 (ix)）。storage 包里没有派生字段守卫，本方法也不经任何交互、事件源或计算绑定的声明（(viii)-7 (b)）。接收者 `ERStorage` 在模块之外可得：HX-080 `ERStorage::new` 是公开构造函数；内核把自己持有的 `ERStorage` 交到调用方手里的位置是 HX-001、HX-053、HX-062、HX-073、HX-078、HX-079（出处：对 `$D/handout-derived.tsv` 的每一行取 `.mbti` 原行，筛出含 `ERStorage` 的 11 行，去掉 `ERStorage` 只作接收者或入参的 HX-052、HX-118、HX-119 与新建句柄的构造函数 HX-080、HX-081；与设计 F-7 的五处加 `Controller.storage` 相同）。写到哪个实体、关系或全局键由调用方的参数选定，不由 schema 声明静态确定，按 P-1 口径 (a) 不透明。处置：设计 D-03 给本方法加 `@kernel.Cap` 参数（M-03 第 (1) 步），内核内的调用方铸造能力。已锁定的 HX-001、HX-080、HX-081 以「SW-001–SW-044 加闸」为前提（契约 1 B (3a)），本行的处置与之一致。 |
| SW-022 | (vi) | `ERStorage::create_with_relations` | `src/storage/relation_writes.mbt:1561` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） | 本项关闭（处置：加闸） | 3.6 整组：满足 1 节 (viii)-7 的共用条件，按设计 D-03 机械登记——写方法的名单就是 (vi)-4 的派生结果，不逐个做语义裁定；整组计 1 个判断，不受 30 行上限约束（设计第 6 节「上限」末条）。本行：`src/storage/pkg.generated.mbti:260`，写入对象由调用方的参数给出（实体名与 `WriteWithRelations`（记录数据连同关联的建立与解除）），在调用方给的 driver（`&@driver.DatabaseDriver`）上执行。在 (vi)-4 的闭包（`$D/storage-edges.tsv`）里，经调用到达种子 `ERStorage::create_in_tx_with_ledger`（`src/storage/er_storage.mbt:661`；DML 调用点 `src/storage/er_storage.mbt:868`、`src/storage/er_storage.mbt:929`）、`ERStorage::create_relation_in_tx_with_ledger`（`src/storage/er_storage.mbt:4172`；DML 调用点 `src/storage/er_storage.mbt:4461`）、`ERStorage::delete_relation_in_tx_with_ledger`（`src/storage/er_storage.mbt:4516`；DML 调用点 `src/storage/er_storage.mbt:4695`）、`ERStorage::update_in_tx_with_ledger`（`src/storage/er_storage.mbt:2788`；DML 调用点 `src/storage/er_storage.mbt:3117`、`src/storage/er_storage.mbt:2900`、`src/storage/er_storage.mbt:3084`）。另在 S5 闭包里（附录 C，`$D/s5-edges.tsv`），即经调用还到达大对象存储的 `put` 或 `delete`（汇点 S5，第 1 节 (ix)）。storage 包里没有派生字段守卫，本方法也不经任何交互、事件源或计算绑定的声明（(viii)-7 (b)）。接收者 `ERStorage` 在模块之外可得：HX-080 `ERStorage::new` 是公开构造函数；内核把自己持有的 `ERStorage` 交到调用方手里的位置是 HX-001、HX-053、HX-062、HX-073、HX-078、HX-079（出处：对 `$D/handout-derived.tsv` 的每一行取 `.mbti` 原行，筛出含 `ERStorage` 的 11 行，去掉 `ERStorage` 只作接收者或入参的 HX-052、HX-118、HX-119 与新建句柄的构造函数 HX-080、HX-081；与设计 F-7 的五处加 `Controller.storage` 相同）。写到哪个实体、关系或全局键由调用方的参数选定，不由 schema 声明静态确定，按 P-1 口径 (a) 不透明。处置：设计 D-03 给本方法加 `@kernel.Cap` 参数（M-03 第 (1) 步），内核内的调用方铸造能力。已锁定的 HX-001、HX-080、HX-081 以「SW-001–SW-044 加闸」为前提（契约 1 B (3a)），本行的处置与之一致。 |
| SW-023 | (vi) | `ERStorage::create_with_relations_in_tx` | `src/storage/relation_writes.mbt:1527` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） | 本项关闭（处置：加闸） | 3.6 整组：满足 1 节 (viii)-7 的共用条件，按设计 D-03 机械登记——写方法的名单就是 (vi)-4 的派生结果，不逐个做语义裁定；整组计 1 个判断，不受 30 行上限约束（设计第 6 节「上限」末条）。本行：`src/storage/pkg.generated.mbti:261`，写入对象由调用方的参数给出（实体名与 `WriteWithRelations`（记录数据连同关联的建立与解除）），在调用方给的事务（`&@driver.TransactionConn`）上执行。在 (vi)-4 的闭包（`$D/storage-edges.tsv`）里，经调用到达种子 `ERStorage::create_in_tx_with_ledger`（`src/storage/er_storage.mbt:661`；DML 调用点 `src/storage/er_storage.mbt:868`、`src/storage/er_storage.mbt:929`）、`ERStorage::create_relation_in_tx_with_ledger`（`src/storage/er_storage.mbt:4172`；DML 调用点 `src/storage/er_storage.mbt:4461`）、`ERStorage::delete_relation_in_tx_with_ledger`（`src/storage/er_storage.mbt:4516`；DML 调用点 `src/storage/er_storage.mbt:4695`）、`ERStorage::update_in_tx_with_ledger`（`src/storage/er_storage.mbt:2788`；DML 调用点 `src/storage/er_storage.mbt:3117`、`src/storage/er_storage.mbt:2900`、`src/storage/er_storage.mbt:3084`）。另在 S5 闭包里（附录 C，`$D/s5-edges.tsv`），即经调用还到达大对象存储的 `put` 或 `delete`（汇点 S5，第 1 节 (ix)）。storage 包里没有派生字段守卫，本方法也不经任何交互、事件源或计算绑定的声明（(viii)-7 (b)）。接收者 `ERStorage` 在模块之外可得：HX-080 `ERStorage::new` 是公开构造函数；内核把自己持有的 `ERStorage` 交到调用方手里的位置是 HX-001、HX-053、HX-062、HX-073、HX-078、HX-079（出处：对 `$D/handout-derived.tsv` 的每一行取 `.mbti` 原行，筛出含 `ERStorage` 的 11 行，去掉 `ERStorage` 只作接收者或入参的 HX-052、HX-118、HX-119 与新建句柄的构造函数 HX-080、HX-081；与设计 F-7 的五处加 `Controller.storage` 相同）。写到哪个实体、关系或全局键由调用方的参数选定，不由 schema 声明静态确定，按 P-1 口径 (a) 不透明。处置：设计 D-03 给本方法加 `@kernel.Cap` 参数（M-03 第 (1) 步），内核内的调用方铸造能力。已锁定的 HX-001、HX-080、HX-081 以「SW-001–SW-044 加闸」为前提（契约 1 B (3a)），本行的处置与之一致。 |
| SW-024 | (vi) | `ERStorage::delete` | `src/storage/er_storage.mbt:5258` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） | 本项关闭（处置：加闸） | 3.6 整组：满足 1 节 (viii)-7 的共用条件，按设计 D-03 机械登记——写方法的名单就是 (vi)-4 的派生结果，不逐个做语义裁定；整组计 1 个判断，不受 30 行上限约束（设计第 6 节「上限」末条）。本行：`src/storage/pkg.generated.mbti:262`，写入对象由调用方的参数给出（实体名与 `MatchExp`），在调用方给的 driver（`&@driver.DatabaseDriver`）上执行。在 (vi)-4 的闭包（`$D/storage-edges.tsv`）里，经调用到达种子 `ERStorage::delete_in_tx_with_ledger`（`src/storage/er_storage.mbt:3231`；DML 调用点 `src/storage/er_storage.mbt:3720`、`src/storage/er_storage.mbt:3884`、`src/storage/er_storage.mbt:4005`、`src/storage/er_storage.mbt:4026`、`src/storage/er_storage.mbt:3966`）、`ERStorage::update_in_tx_with_ledger`（`src/storage/er_storage.mbt:2788`；DML 调用点 `src/storage/er_storage.mbt:3117`、`src/storage/er_storage.mbt:2900`、`src/storage/er_storage.mbt:3084`）。另在 S5 闭包里（附录 C，`$D/s5-edges.tsv`），即经调用还到达大对象存储的 `put` 或 `delete`（汇点 S5，第 1 节 (ix)）。storage 包里没有派生字段守卫，本方法也不经任何交互、事件源或计算绑定的声明（(viii)-7 (b)）。接收者 `ERStorage` 在模块之外可得：HX-080 `ERStorage::new` 是公开构造函数；内核把自己持有的 `ERStorage` 交到调用方手里的位置是 HX-001、HX-053、HX-062、HX-073、HX-078、HX-079（出处：对 `$D/handout-derived.tsv` 的每一行取 `.mbti` 原行，筛出含 `ERStorage` 的 11 行，去掉 `ERStorage` 只作接收者或入参的 HX-052、HX-118、HX-119 与新建句柄的构造函数 HX-080、HX-081；与设计 F-7 的五处加 `Controller.storage` 相同）。写到哪个实体、关系或全局键由调用方的参数选定，不由 schema 声明静态确定，按 P-1 口径 (a) 不透明。处置：设计 D-03 给本方法加 `@kernel.Cap` 参数（M-03 第 (1) 步），内核内的调用方铸造能力。已锁定的 HX-001、HX-080、HX-081 以「SW-001–SW-044 加闸」为前提（契约 1 B (3a)），本行的处置与之一致。 |
| SW-025 | (vi) | `ERStorage::delete_beyond_cap_window_in_tx` | `src/storage/rich_queries.mbt:1760` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） | 本项关闭（处置：加闸） | 3.6 整组：满足 1 节 (viii)-7 的共用条件，按设计 D-03 机械登记——写方法的名单就是 (vi)-4 的派生结果，不逐个做语义裁定；整组计 1 个判断，不受 30 行上限约束（设计第 6 节「上限」末条）。本行：`src/storage/pkg.generated.mbti:263`，写入对象由调用方的参数给出（实体名、分区列、保留条数与排序列；删除该实体中窗口之外的行（`src/storage/rich_queries.mbt:1775`–`:1784`）），在调用方给的事务（`&@driver.TransactionConn`）上执行。本方法自身就是 (vi)-3 的种子（`$D/storage-seeds.tsv`），`ERStorage::delete_beyond_cap_window_in_tx`（`src/storage/rich_queries.mbt:1760`；DML 调用点 `src/storage/rich_queries.mbt:1784`）。storage 包里没有派生字段守卫，本方法也不经任何交互、事件源或计算绑定的声明（(viii)-7 (b)）。接收者 `ERStorage` 在模块之外可得：HX-080 `ERStorage::new` 是公开构造函数；内核把自己持有的 `ERStorage` 交到调用方手里的位置是 HX-001、HX-053、HX-062、HX-073、HX-078、HX-079（出处：对 `$D/handout-derived.tsv` 的每一行取 `.mbti` 原行，筛出含 `ERStorage` 的 11 行，去掉 `ERStorage` 只作接收者或入参的 HX-052、HX-118、HX-119 与新建句柄的构造函数 HX-080、HX-081；与设计 F-7 的五处加 `Controller.storage` 相同）。写到哪个实体、关系或全局键由调用方的参数选定，不由 schema 声明静态确定，按 P-1 口径 (a) 不透明。处置：设计 D-03 给本方法加 `@kernel.Cap` 参数（M-03 第 (1) 步），内核内的调用方铸造能力。已锁定的 HX-001、HX-080、HX-081 以「SW-001–SW-044 加闸」为前提（契约 1 B (3a)），本行的处置与之一致。 |
| SW-026 | (vi) | `ERStorage::delete_dispatch_idempotency_entries_in_tx` | `src/storage/idempotency.mbt:494` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） | 本项关闭（处置：加闸） | 3.6 整组：满足 1 节 (viii)-7 的共用条件，按设计 D-03 机械登记——写方法的名单就是 (vi)-4 的派生结果，不逐个做语义裁定；整组计 1 个判断，不受 30 行上限约束（设计第 6 节「上限」末条）。本行：`src/storage/pkg.generated.mbti:264`，写入对象由调用方的参数给出（（命名空间, 键）数组；删的是框架表 `_DispatchIdempotency_`（`src/storage/idempotency.mbt:4`）的行），在调用方给的事务（`&@driver.TransactionConn`）上执行。本方法自身就是 (vi)-3 的种子（`$D/storage-seeds.tsv`），`ERStorage::delete_dispatch_idempotency_entries_in_tx`（`src/storage/idempotency.mbt:494`；DML 调用点 `src/storage/idempotency.mbt:532`）。storage 包里没有派生字段守卫，本方法也不经任何交互、事件源或计算绑定的声明（(viii)-7 (b)）。接收者 `ERStorage` 在模块之外可得：HX-080 `ERStorage::new` 是公开构造函数；内核把自己持有的 `ERStorage` 交到调用方手里的位置是 HX-001、HX-053、HX-062、HX-073、HX-078、HX-079（出处：对 `$D/handout-derived.tsv` 的每一行取 `.mbti` 原行，筛出含 `ERStorage` 的 11 行，去掉 `ERStorage` 只作接收者或入参的 HX-052、HX-118、HX-119 与新建句柄的构造函数 HX-080、HX-081；与设计 F-7 的五处加 `Controller.storage` 相同）。本方法写的是固定的框架表 `_DispatchIdempotency_`，调用方选的是其中的行键与内容；归类不靠 P-1 的不透明论断，而靠设计 D-03 与任务文件 P-4 的立项期补充结论三（`docs/write-surface-closure/write-surface-closure-task.md` 第 499 行）：`ERStorage` 的写方法逐个做到模块之外不可调用，名单按 (vi)-4 机械派生、整组加闸，不逐个做语义裁定。处置：设计 D-03 给本方法加 `@kernel.Cap` 参数（M-03 第 (1) 步），内核内的调用方铸造能力。已锁定的 HX-001、HX-080、HX-081 以「SW-001–SW-044 加闸」为前提（契约 1 B (3a)），本行的处置与之一致。 |
| SW-027 | (vi) | `ERStorage::delete_in_tx` | `src/storage/er_storage.mbt:3214` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） | 本项关闭（处置：加闸） | 3.6 整组：满足 1 节 (viii)-7 的共用条件，按设计 D-03 机械登记——写方法的名单就是 (vi)-4 的派生结果，不逐个做语义裁定；整组计 1 个判断，不受 30 行上限约束（设计第 6 节「上限」末条）。本行：`src/storage/pkg.generated.mbti:265`，写入对象由调用方的参数给出（实体名与 `MatchExp`），在调用方给的事务（`&@driver.TransactionConn`）上执行。在 (vi)-4 的闭包（`$D/storage-edges.tsv`）里，经调用到达种子 `ERStorage::delete_in_tx_with_ledger`（`src/storage/er_storage.mbt:3231`；DML 调用点 `src/storage/er_storage.mbt:3720`、`src/storage/er_storage.mbt:3884`、`src/storage/er_storage.mbt:4005`、`src/storage/er_storage.mbt:4026`、`src/storage/er_storage.mbt:3966`）、`ERStorage::update_in_tx_with_ledger`（`src/storage/er_storage.mbt:2788`；DML 调用点 `src/storage/er_storage.mbt:3117`、`src/storage/er_storage.mbt:2900`、`src/storage/er_storage.mbt:3084`）。另在 S5 闭包里（附录 C，`$D/s5-edges.tsv`），即经调用还到达大对象存储的 `put` 或 `delete`（汇点 S5，第 1 节 (ix)）。storage 包里没有派生字段守卫，本方法也不经任何交互、事件源或计算绑定的声明（(viii)-7 (b)）。接收者 `ERStorage` 在模块之外可得：HX-080 `ERStorage::new` 是公开构造函数；内核把自己持有的 `ERStorage` 交到调用方手里的位置是 HX-001、HX-053、HX-062、HX-073、HX-078、HX-079（出处：对 `$D/handout-derived.tsv` 的每一行取 `.mbti` 原行，筛出含 `ERStorage` 的 11 行，去掉 `ERStorage` 只作接收者或入参的 HX-052、HX-118、HX-119 与新建句柄的构造函数 HX-080、HX-081；与设计 F-7 的五处加 `Controller.storage` 相同）。写到哪个实体、关系或全局键由调用方的参数选定，不由 schema 声明静态确定，按 P-1 口径 (a) 不透明。处置：设计 D-03 给本方法加 `@kernel.Cap` 参数（M-03 第 (1) 步），内核内的调用方铸造能力。已锁定的 HX-001、HX-080、HX-081 以「SW-001–SW-044 加闸」为前提（契约 1 B (3a)），本行的处置与之一致。 |
| SW-028 | (vi) | `ERStorage::delete_relation` | `src/storage/er_storage.mbt:5311` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） | 本项关闭（处置：加闸） | 3.6 整组：满足 1 节 (viii)-7 的共用条件，按设计 D-03 机械登记——写方法的名单就是 (vi)-4 的派生结果，不逐个做语义裁定；整组计 1 个判断，不受 30 行上限约束（设计第 6 节「上限」末条）。本行：`src/storage/pkg.generated.mbti:266`，写入对象由调用方的参数给出（关系名、源 id 与目标 id），在调用方给的 driver（`&@driver.DatabaseDriver`）上执行。在 (vi)-4 的闭包（`$D/storage-edges.tsv`）里，经调用到达种子 `ERStorage::delete_relation_in_tx_with_ledger`（`src/storage/er_storage.mbt:4516`；DML 调用点 `src/storage/er_storage.mbt:4695`）、`ERStorage::update_in_tx_with_ledger`（`src/storage/er_storage.mbt:2788`；DML 调用点 `src/storage/er_storage.mbt:3117`、`src/storage/er_storage.mbt:2900`、`src/storage/er_storage.mbt:3084`）。另在 S5 闭包里（附录 C，`$D/s5-edges.tsv`），即经调用还到达大对象存储的 `put` 或 `delete`（汇点 S5，第 1 节 (ix)）。storage 包里没有派生字段守卫，本方法也不经任何交互、事件源或计算绑定的声明（(viii)-7 (b)）。接收者 `ERStorage` 在模块之外可得：HX-080 `ERStorage::new` 是公开构造函数；内核把自己持有的 `ERStorage` 交到调用方手里的位置是 HX-001、HX-053、HX-062、HX-073、HX-078、HX-079（出处：对 `$D/handout-derived.tsv` 的每一行取 `.mbti` 原行，筛出含 `ERStorage` 的 11 行，去掉 `ERStorage` 只作接收者或入参的 HX-052、HX-118、HX-119 与新建句柄的构造函数 HX-080、HX-081；与设计 F-7 的五处加 `Controller.storage` 相同）。写到哪个实体、关系或全局键由调用方的参数选定，不由 schema 声明静态确定，按 P-1 口径 (a) 不透明。处置：设计 D-03 给本方法加 `@kernel.Cap` 参数（M-03 第 (1) 步），内核内的调用方铸造能力。已锁定的 HX-001、HX-080、HX-081 以「SW-001–SW-044 加闸」为前提（契约 1 B (3a)），本行的处置与之一致。 |
| SW-029 | (vi) | `ERStorage::delete_relation_in_tx` | `src/storage/er_storage.mbt:4497` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） | 本项关闭（处置：加闸） | 3.6 整组：满足 1 节 (viii)-7 的共用条件，按设计 D-03 机械登记——写方法的名单就是 (vi)-4 的派生结果，不逐个做语义裁定；整组计 1 个判断，不受 30 行上限约束（设计第 6 节「上限」末条）。本行：`src/storage/pkg.generated.mbti:267`，写入对象由调用方的参数给出（关系名、源 id 与目标 id），在调用方给的事务（`&@driver.TransactionConn`）上执行。在 (vi)-4 的闭包（`$D/storage-edges.tsv`）里，经调用到达种子 `ERStorage::delete_relation_in_tx_with_ledger`（`src/storage/er_storage.mbt:4516`；DML 调用点 `src/storage/er_storage.mbt:4695`）、`ERStorage::update_in_tx_with_ledger`（`src/storage/er_storage.mbt:2788`；DML 调用点 `src/storage/er_storage.mbt:3117`、`src/storage/er_storage.mbt:2900`、`src/storage/er_storage.mbt:3084`）。另在 S5 闭包里（附录 C，`$D/s5-edges.tsv`），即经调用还到达大对象存储的 `put` 或 `delete`（汇点 S5，第 1 节 (ix)）。storage 包里没有派生字段守卫，本方法也不经任何交互、事件源或计算绑定的声明（(viii)-7 (b)）。接收者 `ERStorage` 在模块之外可得：HX-080 `ERStorage::new` 是公开构造函数；内核把自己持有的 `ERStorage` 交到调用方手里的位置是 HX-001、HX-053、HX-062、HX-073、HX-078、HX-079（出处：对 `$D/handout-derived.tsv` 的每一行取 `.mbti` 原行，筛出含 `ERStorage` 的 11 行，去掉 `ERStorage` 只作接收者或入参的 HX-052、HX-118、HX-119 与新建句柄的构造函数 HX-080、HX-081；与设计 F-7 的五处加 `Controller.storage` 相同）。写到哪个实体、关系或全局键由调用方的参数选定，不由 schema 声明静态确定，按 P-1 口径 (a) 不透明。处置：设计 D-03 给本方法加 `@kernel.Cap` 参数（M-03 第 (1) 步），内核内的调用方铸造能力。已锁定的 HX-001、HX-080、HX-081 以「SW-001–SW-044 加闸」为前提（契约 1 B (3a)），本行的处置与之一致。 |
| SW-030 | (vi) | `ERStorage::ensure_record_by_key_in_tx` | `src/storage/concurrency_primitives.mbt:1177` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） | 本项关闭（处置：加闸） | 3.6 整组：满足 1 节 (viii)-7 的共用条件，按设计 D-03 机械登记——写方法的名单就是 (vi)-4 的派生结果，不逐个做语义裁定；整组计 1 个判断，不受 30 行上限约束（设计第 6 节「上限」末条）。本行：`src/storage/pkg.generated.mbti:269`，写入对象由调用方的参数给出（实体名、自然键列与记录数据（按键找不到时插入）），在调用方给的事务（`&@driver.TransactionConn`）上执行。在 (vi)-4 的闭包（`$D/storage-edges.tsv`）里，经调用到达种子 `ERStorage::ensure_record_by_key_in_tx_inner`（`src/storage/concurrency_primitives.mbt:1193`；DML 调用点 `src/storage/concurrency_primitives.mbt:1405`）。另在 S5 闭包里（附录 C，`$D/s5-edges.tsv`），即经调用还到达大对象存储的 `put` 或 `delete`（汇点 S5，第 1 节 (ix)）。storage 包里没有派生字段守卫，本方法也不经任何交互、事件源或计算绑定的声明（(viii)-7 (b)）。接收者 `ERStorage` 在模块之外可得：HX-080 `ERStorage::new` 是公开构造函数；内核把自己持有的 `ERStorage` 交到调用方手里的位置是 HX-001、HX-053、HX-062、HX-073、HX-078、HX-079（出处：对 `$D/handout-derived.tsv` 的每一行取 `.mbti` 原行，筛出含 `ERStorage` 的 11 行，去掉 `ERStorage` 只作接收者或入参的 HX-052、HX-118、HX-119 与新建句柄的构造函数 HX-080、HX-081；与设计 F-7 的五处加 `Controller.storage` 相同）。写到哪个实体、关系或全局键由调用方的参数选定，不由 schema 声明静态确定，按 P-1 口径 (a) 不透明。处置：设计 D-03 给本方法加 `@kernel.Cap` 参数（M-03 第 (1) 步），内核内的调用方铸造能力。已锁定的 HX-001、HX-080、HX-081 以「SW-001–SW-044 加闸」为前提（契约 1 B (3a)），本行的处置与之一致。 |
| SW-031 | (vi) | `ERStorage::finish_dispatch_idempotency_in_tx` | `src/storage/idempotency.mbt:335` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） | 本项关闭（处置：加闸） | 3.6 整组：满足 1 节 (viii)-7 的共用条件，按设计 D-03 机械登记——写方法的名单就是 (vi)-4 的派生结果，不逐个做语义裁定；整组计 1 个判断，不受 30 行上限约束（设计第 6 节「上限」末条）。本行：`src/storage/pkg.generated.mbti:285`，写入对象由调用方的参数给出（作用域命名空间、幂等键、结果与上下文；写的是框架表 `_DispatchIdempotency_`（`src/storage/idempotency.mbt:4`）），在调用方给的事务（`&@driver.TransactionConn`）上执行。本方法自身就是 (vi)-3 的种子（`$D/storage-seeds.tsv`），`ERStorage::finish_dispatch_idempotency_in_tx`（`src/storage/idempotency.mbt:335`；DML 调用点 `src/storage/idempotency.mbt:386`）。storage 包里没有派生字段守卫，本方法也不经任何交互、事件源或计算绑定的声明（(viii)-7 (b)）。接收者 `ERStorage` 在模块之外可得：HX-080 `ERStorage::new` 是公开构造函数；内核把自己持有的 `ERStorage` 交到调用方手里的位置是 HX-001、HX-053、HX-062、HX-073、HX-078、HX-079（出处：对 `$D/handout-derived.tsv` 的每一行取 `.mbti` 原行，筛出含 `ERStorage` 的 11 行，去掉 `ERStorage` 只作接收者或入参的 HX-052、HX-118、HX-119 与新建句柄的构造函数 HX-080、HX-081；与设计 F-7 的五处加 `Controller.storage` 相同）。本方法写的是固定的框架表 `_DispatchIdempotency_`，调用方选的是其中的行键与内容；归类不靠 P-1 的不透明论断，而靠设计 D-03 与任务文件 P-4 的立项期补充结论三（`docs/write-surface-closure/write-surface-closure-task.md` 第 499 行）：`ERStorage` 的写方法逐个做到模块之外不可调用，名单按 (vi)-4 机械派生、整组加闸，不逐个做语义裁定。处置：设计 D-03 给本方法加 `@kernel.Cap` 参数（M-03 第 (1) 步），内核内的调用方铸造能力。已锁定的 HX-001、HX-080、HX-081 以「SW-001–SW-044 加闸」为前提（契约 1 B (3a)），本行的处置与之一致。 |
| SW-032 | (vi) | `ERStorage::lock_global_key_in_tx` | `src/storage/global_state.mbt:277` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） | 本项关闭（处置：加闸） | 3.6 整组：满足 1 节 (viii)-7 的共用条件，按设计 D-03 机械登记——写方法的名单就是 (vi)-4 的派生结果，不逐个做语义裁定；整组计 1 个判断，不受 30 行上限约束（设计第 6 节「上限」末条）。本行：`src/storage/pkg.generated.mbti:291`，写入对象由调用方的参数给出（全局键（`String`）；PostgreSQL 上先发 `INSERT … ON CONFLICT DO NOTHING` 写占位行（`src/storage/global_state.mbt:286`）再加锁读取），在调用方给的事务（`&@driver.TransactionConn`）上执行。本方法自身就是 (vi)-3 的种子（`$D/storage-seeds.tsv`），`ERStorage::lock_global_key_in_tx`（`src/storage/global_state.mbt:277`；DML 调用点 `src/storage/global_state.mbt:286`）。storage 包里没有派生字段守卫，本方法也不经任何交互、事件源或计算绑定的声明（(viii)-7 (b)）。接收者 `ERStorage` 在模块之外可得：HX-080 `ERStorage::new` 是公开构造函数；内核把自己持有的 `ERStorage` 交到调用方手里的位置是 HX-001、HX-053、HX-062、HX-073、HX-078、HX-079（出处：对 `$D/handout-derived.tsv` 的每一行取 `.mbti` 原行，筛出含 `ERStorage` 的 11 行，去掉 `ERStorage` 只作接收者或入参的 HX-052、HX-118、HX-119 与新建句柄的构造函数 HX-080、HX-081；与设计 F-7 的五处加 `Controller.storage` 相同）。写到哪个实体、关系或全局键由调用方的参数选定，不由 schema 声明静态确定，按 P-1 口径 (a) 不透明。处置：设计 D-03 给本方法加 `@kernel.Cap` 参数（M-03 第 (1) 步），内核内的调用方铸造能力。已锁定的 HX-001、HX-080、HX-081 以「SW-001–SW-044 加闸」为前提（契约 1 B (3a)），本行的处置与之一致。 |
| SW-033 | (vi) | `ERStorage::set_global_value` | `src/storage/global_state.mbt:358` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） | 本项关闭（处置：加闸） | 3.6 整组：满足 1 节 (viii)-7 的共用条件，按设计 D-03 机械登记——写方法的名单就是 (vi)-4 的派生结果，不逐个做语义裁定；整组计 1 个判断，不受 30 行上限约束（设计第 6 节「上限」末条）。本行：`src/storage/pkg.generated.mbti:294`，写入对象由调用方的参数给出（全局键与值，upsert `_RealDictionary_`），在调用方给的 driver（`&@driver.DatabaseDriver`）上执行。本方法自身就是 (vi)-3 的种子（`$D/storage-seeds.tsv`），`ERStorage::set_global_value`（`src/storage/global_state.mbt:358`；DML 调用点 `src/storage/global_state.mbt:366`）。storage 包里没有派生字段守卫，本方法也不经任何交互、事件源或计算绑定的声明（(viii)-7 (b)）。接收者 `ERStorage` 在模块之外可得：HX-080 `ERStorage::new` 是公开构造函数；内核把自己持有的 `ERStorage` 交到调用方手里的位置是 HX-001、HX-053、HX-062、HX-073、HX-078、HX-079（出处：对 `$D/handout-derived.tsv` 的每一行取 `.mbti` 原行，筛出含 `ERStorage` 的 11 行，去掉 `ERStorage` 只作接收者或入参的 HX-052、HX-118、HX-119 与新建句柄的构造函数 HX-080、HX-081；与设计 F-7 的五处加 `Controller.storage` 相同）。写到哪个实体、关系或全局键由调用方的参数选定，不由 schema 声明静态确定，按 P-1 口径 (a) 不透明。处置：设计 D-03 给本方法加 `@kernel.Cap` 参数（M-03 第 (1) 步），内核内的调用方铸造能力。已锁定的 HX-001、HX-080、HX-081 以「SW-001–SW-044 加闸」为前提（契约 1 B (3a)），本行的处置与之一致。 |
| SW-034 | (vi) | `ERStorage::set_global_value_in_tx` | `src/storage/global_state.mbt:343` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） | 本项关闭（处置：加闸） | 3.6 整组：满足 1 节 (viii)-7 的共用条件，按设计 D-03 机械登记——写方法的名单就是 (vi)-4 的派生结果，不逐个做语义裁定；整组计 1 个判断，不受 30 行上限约束（设计第 6 节「上限」末条）。本行：`src/storage/pkg.generated.mbti:295`，写入对象由调用方的参数给出（全局键与值，upsert `_RealDictionary_`），在调用方给的事务（`&@driver.TransactionConn`）上执行。本方法自身就是 (vi)-3 的种子（`$D/storage-seeds.tsv`），`ERStorage::set_global_value_in_tx`（`src/storage/global_state.mbt:343`；DML 调用点 `src/storage/global_state.mbt:351`）。storage 包里没有派生字段守卫，本方法也不经任何交互、事件源或计算绑定的声明（(viii)-7 (b)）。接收者 `ERStorage` 在模块之外可得：HX-080 `ERStorage::new` 是公开构造函数；内核把自己持有的 `ERStorage` 交到调用方手里的位置是 HX-001、HX-053、HX-062、HX-073、HX-078、HX-079（出处：对 `$D/handout-derived.tsv` 的每一行取 `.mbti` 原行，筛出含 `ERStorage` 的 11 行，去掉 `ERStorage` 只作接收者或入参的 HX-052、HX-118、HX-119 与新建句柄的构造函数 HX-080、HX-081；与设计 F-7 的五处加 `Controller.storage` 相同）。写到哪个实体、关系或全局键由调用方的参数选定，不由 schema 声明静态确定，按 P-1 口径 (a) 不透明。处置：设计 D-03 给本方法加 `@kernel.Cap` 参数（M-03 第 (1) 步），内核内的调用方铸造能力。已锁定的 HX-001、HX-080、HX-081 以「SW-001–SW-044 加闸」为前提（契约 1 B (3a)），本行的处置与之一致。 |
| SW-035 | (vi) | `ERStorage::update` | `src/storage/er_storage.mbt:5226` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） | 本项关闭（处置：加闸） | 3.6 整组：满足 1 节 (viii)-7 的共用条件，按设计 D-03 机械登记——写方法的名单就是 (vi)-4 的派生结果，不逐个做语义裁定；整组计 1 个判断，不受 30 行上限约束（设计第 6 节「上限」末条）。本行：`src/storage/pkg.generated.mbti:297`，写入对象由调用方的参数给出（实体名、`MatchExp` 与补丁），在调用方给的 driver（`&@driver.DatabaseDriver`）上执行。在 (vi)-4 的闭包（`$D/storage-edges.tsv`）里，经调用到达种子 `ERStorage::update_in_tx_with_ledger`（`src/storage/er_storage.mbt:2788`；DML 调用点 `src/storage/er_storage.mbt:3117`、`src/storage/er_storage.mbt:2900`、`src/storage/er_storage.mbt:3084`）。另在 S5 闭包里（附录 C，`$D/s5-edges.tsv`），即经调用还到达大对象存储的 `put` 或 `delete`（汇点 S5，第 1 节 (ix)）。storage 包里没有派生字段守卫，本方法也不经任何交互、事件源或计算绑定的声明（(viii)-7 (b)）。接收者 `ERStorage` 在模块之外可得：HX-080 `ERStorage::new` 是公开构造函数；内核把自己持有的 `ERStorage` 交到调用方手里的位置是 HX-001、HX-053、HX-062、HX-073、HX-078、HX-079（出处：对 `$D/handout-derived.tsv` 的每一行取 `.mbti` 原行，筛出含 `ERStorage` 的 11 行，去掉 `ERStorage` 只作接收者或入参的 HX-052、HX-118、HX-119 与新建句柄的构造函数 HX-080、HX-081；与设计 F-7 的五处加 `Controller.storage` 相同）。写到哪个实体、关系或全局键由调用方的参数选定，不由 schema 声明静态确定，按 P-1 口径 (a) 不透明。处置：设计 D-03 给本方法加 `@kernel.Cap` 参数（M-03 第 (1) 步），内核内的调用方铸造能力。已锁定的 HX-001、HX-080、HX-081 以「SW-001–SW-044 加闸」为前提（契约 1 B (3a)），本行的处置与之一致。 |
| SW-036 | (vi) | `ERStorage::update_in_tx` | `src/storage/er_storage.mbt:2765` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） | 本项关闭（处置：加闸） | 3.6 整组：满足 1 节 (viii)-7 的共用条件，按设计 D-03 机械登记——写方法的名单就是 (vi)-4 的派生结果，不逐个做语义裁定；整组计 1 个判断，不受 30 行上限约束（设计第 6 节「上限」末条）。本行：`src/storage/pkg.generated.mbti:298`，写入对象由调用方的参数给出（实体名、`MatchExp` 与补丁），在调用方给的事务（`&@driver.TransactionConn`）上执行。在 (vi)-4 的闭包（`$D/storage-edges.tsv`）里，经调用到达种子 `ERStorage::update_in_tx_with_ledger`（`src/storage/er_storage.mbt:2788`；DML 调用点 `src/storage/er_storage.mbt:3117`、`src/storage/er_storage.mbt:2900`、`src/storage/er_storage.mbt:3084`）。另在 S5 闭包里（附录 C，`$D/s5-edges.tsv`），即经调用还到达大对象存储的 `put` 或 `delete`（汇点 S5，第 1 节 (ix)）。storage 包里没有派生字段守卫，本方法也不经任何交互、事件源或计算绑定的声明（(viii)-7 (b)）。接收者 `ERStorage` 在模块之外可得：HX-080 `ERStorage::new` 是公开构造函数；内核把自己持有的 `ERStorage` 交到调用方手里的位置是 HX-001、HX-053、HX-062、HX-073、HX-078、HX-079（出处：对 `$D/handout-derived.tsv` 的每一行取 `.mbti` 原行，筛出含 `ERStorage` 的 11 行，去掉 `ERStorage` 只作接收者或入参的 HX-052、HX-118、HX-119 与新建句柄的构造函数 HX-080、HX-081；与设计 F-7 的五处加 `Controller.storage` 相同）。写到哪个实体、关系或全局键由调用方的参数选定，不由 schema 声明静态确定，按 P-1 口径 (a) 不透明。处置：设计 D-03 给本方法加 `@kernel.Cap` 参数（M-03 第 (1) 步），内核内的调用方铸造能力。已锁定的 HX-001、HX-080、HX-081 以「SW-001–SW-044 加闸」为前提（契约 1 B (3a)），本行的处置与之一致。 |
| SW-037 | (vi) | `ERStorage::update_relation` | `src/storage/relation_writes.mbt:692` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） | 本项关闭（处置：加闸） | 3.6 整组：满足 1 节 (viii)-7 的共用条件，按设计 D-03 机械登记——写方法的名单就是 (vi)-4 的派生结果，不逐个做语义裁定；整组计 1 个判断，不受 30 行上限约束（设计第 6 节「上限」末条）。本行：`src/storage/pkg.generated.mbti:299`，写入对象由调用方的参数给出（关系名、`MatchExp` 与补丁），在调用方给的 driver（`&@driver.DatabaseDriver`）上执行。在 (vi)-4 的闭包（`$D/storage-edges.tsv`）里，经调用到达种子 `ERStorage::update_relation_in_tx_with_ledger`（`src/storage/relation_writes.mbt:428`；DML 调用点 `src/storage/relation_writes.mbt:649`）。另在 S5 闭包里（附录 C，`$D/s5-edges.tsv`），即经调用还到达大对象存储的 `put` 或 `delete`（汇点 S5，第 1 节 (ix)）。storage 包里没有派生字段守卫，本方法也不经任何交互、事件源或计算绑定的声明（(viii)-7 (b)）。接收者 `ERStorage` 在模块之外可得：HX-080 `ERStorage::new` 是公开构造函数；内核把自己持有的 `ERStorage` 交到调用方手里的位置是 HX-001、HX-053、HX-062、HX-073、HX-078、HX-079（出处：对 `$D/handout-derived.tsv` 的每一行取 `.mbti` 原行，筛出含 `ERStorage` 的 11 行，去掉 `ERStorage` 只作接收者或入参的 HX-052、HX-118、HX-119 与新建句柄的构造函数 HX-080、HX-081；与设计 F-7 的五处加 `Controller.storage` 相同）。写到哪个实体、关系或全局键由调用方的参数选定，不由 schema 声明静态确定，按 P-1 口径 (a) 不透明。处置：设计 D-03 给本方法加 `@kernel.Cap` 参数（M-03 第 (1) 步），内核内的调用方铸造能力。已锁定的 HX-001、HX-080、HX-081 以「SW-001–SW-044 加闸」为前提（契约 1 B (3a)），本行的处置与之一致。 |
| SW-038 | (vi) | `ERStorage::update_relation_by_id` | `src/storage/relation_writes.mbt:783` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） | 本项关闭（处置：加闸） | 3.6 整组：满足 1 节 (viii)-7 的共用条件，按设计 D-03 机械登记——写方法的名单就是 (vi)-4 的派生结果，不逐个做语义裁定；整组计 1 个判断，不受 30 行上限约束（设计第 6 节「上限」末条）。本行：`src/storage/pkg.generated.mbti:300`，写入对象由调用方的参数给出（关系名、连接 id 与补丁），在调用方给的 driver（`&@driver.DatabaseDriver`）上执行。在 (vi)-4 的闭包（`$D/storage-edges.tsv`）里，经调用到达种子 `ERStorage::update_relation_in_tx_with_ledger`（`src/storage/relation_writes.mbt:428`；DML 调用点 `src/storage/relation_writes.mbt:649`）。另在 S5 闭包里（附录 C，`$D/s5-edges.tsv`），即经调用还到达大对象存储的 `put` 或 `delete`（汇点 S5，第 1 节 (ix)）。storage 包里没有派生字段守卫，本方法也不经任何交互、事件源或计算绑定的声明（(viii)-7 (b)）。接收者 `ERStorage` 在模块之外可得：HX-080 `ERStorage::new` 是公开构造函数；内核把自己持有的 `ERStorage` 交到调用方手里的位置是 HX-001、HX-053、HX-062、HX-073、HX-078、HX-079（出处：对 `$D/handout-derived.tsv` 的每一行取 `.mbti` 原行，筛出含 `ERStorage` 的 11 行，去掉 `ERStorage` 只作接收者或入参的 HX-052、HX-118、HX-119 与新建句柄的构造函数 HX-080、HX-081；与设计 F-7 的五处加 `Controller.storage` 相同）。写到哪个实体、关系或全局键由调用方的参数选定，不由 schema 声明静态确定，按 P-1 口径 (a) 不透明。处置：设计 D-03 给本方法加 `@kernel.Cap` 参数（M-03 第 (1) 步），内核内的调用方铸造能力。已锁定的 HX-001、HX-080、HX-081 以「SW-001–SW-044 加闸」为前提（契约 1 B (3a)），本行的处置与之一致。 |
| SW-039 | (vi) | `ERStorage::update_relation_by_id_in_tx` | `src/storage/relation_writes.mbt:718` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） | 本项关闭（处置：加闸） | 3.6 整组：满足 1 节 (viii)-7 的共用条件，按设计 D-03 机械登记——写方法的名单就是 (vi)-4 的派生结果，不逐个做语义裁定；整组计 1 个判断，不受 30 行上限约束（设计第 6 节「上限」末条）。本行：`src/storage/pkg.generated.mbti:301`，写入对象由调用方的参数给出（关系名、连接 id 与补丁），在调用方给的事务（`&@driver.TransactionConn`）上执行。在 (vi)-4 的闭包（`$D/storage-edges.tsv`）里，经调用到达种子 `ERStorage::update_relation_in_tx_with_ledger`（`src/storage/relation_writes.mbt:428`；DML 调用点 `src/storage/relation_writes.mbt:649`）。另在 S5 闭包里（附录 C，`$D/s5-edges.tsv`），即经调用还到达大对象存储的 `put` 或 `delete`（汇点 S5，第 1 节 (ix)）。storage 包里没有派生字段守卫，本方法也不经任何交互、事件源或计算绑定的声明（(viii)-7 (b)）。接收者 `ERStorage` 在模块之外可得：HX-080 `ERStorage::new` 是公开构造函数；内核把自己持有的 `ERStorage` 交到调用方手里的位置是 HX-001、HX-053、HX-062、HX-073、HX-078、HX-079（出处：对 `$D/handout-derived.tsv` 的每一行取 `.mbti` 原行，筛出含 `ERStorage` 的 11 行，去掉 `ERStorage` 只作接收者或入参的 HX-052、HX-118、HX-119 与新建句柄的构造函数 HX-080、HX-081；与设计 F-7 的五处加 `Controller.storage` 相同）。写到哪个实体、关系或全局键由调用方的参数选定，不由 schema 声明静态确定，按 P-1 口径 (a) 不透明。处置：设计 D-03 给本方法加 `@kernel.Cap` 参数（M-03 第 (1) 步），内核内的调用方铸造能力。已锁定的 HX-001、HX-080、HX-081 以「SW-001–SW-044 加闸」为前提（契约 1 B (3a)），本行的处置与之一致。 |
| SW-040 | (vi) | `ERStorage::update_relation_in_tx` | `src/storage/relation_writes.mbt:407` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） | 本项关闭（处置：加闸） | 3.6 整组：满足 1 节 (viii)-7 的共用条件，按设计 D-03 机械登记——写方法的名单就是 (vi)-4 的派生结果，不逐个做语义裁定；整组计 1 个判断，不受 30 行上限约束（设计第 6 节「上限」末条）。本行：`src/storage/pkg.generated.mbti:302`，写入对象由调用方的参数给出（关系名、`MatchExp` 与补丁），在调用方给的事务（`&@driver.TransactionConn`）上执行。在 (vi)-4 的闭包（`$D/storage-edges.tsv`）里，经调用到达种子 `ERStorage::update_relation_in_tx_with_ledger`（`src/storage/relation_writes.mbt:428`；DML 调用点 `src/storage/relation_writes.mbt:649`）。另在 S5 闭包里（附录 C，`$D/s5-edges.tsv`），即经调用还到达大对象存储的 `put` 或 `delete`（汇点 S5，第 1 节 (ix)）。storage 包里没有派生字段守卫，本方法也不经任何交互、事件源或计算绑定的声明（(viii)-7 (b)）。接收者 `ERStorage` 在模块之外可得：HX-080 `ERStorage::new` 是公开构造函数；内核把自己持有的 `ERStorage` 交到调用方手里的位置是 HX-001、HX-053、HX-062、HX-073、HX-078、HX-079（出处：对 `$D/handout-derived.tsv` 的每一行取 `.mbti` 原行，筛出含 `ERStorage` 的 11 行，去掉 `ERStorage` 只作接收者或入参的 HX-052、HX-118、HX-119 与新建句柄的构造函数 HX-080、HX-081；与设计 F-7 的五处加 `Controller.storage` 相同）。写到哪个实体、关系或全局键由调用方的参数选定，不由 schema 声明静态确定，按 P-1 口径 (a) 不透明。处置：设计 D-03 给本方法加 `@kernel.Cap` 参数（M-03 第 (1) 步），内核内的调用方铸造能力。已锁定的 HX-001、HX-080、HX-081 以「SW-001–SW-044 加闸」为前提（契约 1 B (3a)），本行的处置与之一致。 |
| SW-041 | (vi) | `ERStorage::update_with_relations` | `src/storage/relation_writes.mbt:1848` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） | 本项关闭（处置：加闸） | 3.6 整组：满足 1 节 (viii)-7 的共用条件，按设计 D-03 机械登记——写方法的名单就是 (vi)-4 的派生结果，不逐个做语义裁定；整组计 1 个判断，不受 30 行上限约束（设计第 6 节「上限」末条）。本行：`src/storage/pkg.generated.mbti:303`，写入对象由调用方的参数给出（实体名、`MatchExp` 与 `WriteWithRelations`），在调用方给的 driver（`&@driver.DatabaseDriver`）上执行。在 (vi)-4 的闭包（`$D/storage-edges.tsv`）里，经调用到达种子 `ERStorage::create_in_tx_with_ledger`（`src/storage/er_storage.mbt:661`；DML 调用点 `src/storage/er_storage.mbt:868`、`src/storage/er_storage.mbt:929`）、`ERStorage::create_relation_in_tx_with_ledger`（`src/storage/er_storage.mbt:4172`；DML 调用点 `src/storage/er_storage.mbt:4461`）、`ERStorage::delete_relation_in_tx_with_ledger`（`src/storage/er_storage.mbt:4516`；DML 调用点 `src/storage/er_storage.mbt:4695`）、`ERStorage::update_in_tx_with_ledger`（`src/storage/er_storage.mbt:2788`；DML 调用点 `src/storage/er_storage.mbt:3117`、`src/storage/er_storage.mbt:2900`、`src/storage/er_storage.mbt:3084`）、`ERStorage::update_relation_in_tx_with_ledger`（`src/storage/relation_writes.mbt:428`；DML 调用点 `src/storage/relation_writes.mbt:649`）。另在 S5 闭包里（附录 C，`$D/s5-edges.tsv`），即经调用还到达大对象存储的 `put` 或 `delete`（汇点 S5，第 1 节 (ix)）。storage 包里没有派生字段守卫，本方法也不经任何交互、事件源或计算绑定的声明（(viii)-7 (b)）。接收者 `ERStorage` 在模块之外可得：HX-080 `ERStorage::new` 是公开构造函数；内核把自己持有的 `ERStorage` 交到调用方手里的位置是 HX-001、HX-053、HX-062、HX-073、HX-078、HX-079（出处：对 `$D/handout-derived.tsv` 的每一行取 `.mbti` 原行，筛出含 `ERStorage` 的 11 行，去掉 `ERStorage` 只作接收者或入参的 HX-052、HX-118、HX-119 与新建句柄的构造函数 HX-080、HX-081；与设计 F-7 的五处加 `Controller.storage` 相同）。写到哪个实体、关系或全局键由调用方的参数选定，不由 schema 声明静态确定，按 P-1 口径 (a) 不透明。处置：设计 D-03 给本方法加 `@kernel.Cap` 参数（M-03 第 (1) 步），内核内的调用方铸造能力。已锁定的 HX-001、HX-080、HX-081 以「SW-001–SW-044 加闸」为前提（契约 1 B (3a)），本行的处置与之一致。 |
| SW-042 | (vi) | `ERStorage::update_with_relations_in_tx` | `src/storage/relation_writes.mbt:1587` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） | 本项关闭（处置：加闸） | 3.6 整组：满足 1 节 (viii)-7 的共用条件，按设计 D-03 机械登记——写方法的名单就是 (vi)-4 的派生结果，不逐个做语义裁定；整组计 1 个判断，不受 30 行上限约束（设计第 6 节「上限」末条）。本行：`src/storage/pkg.generated.mbti:304`，写入对象由调用方的参数给出（实体名、`MatchExp` 与 `WriteWithRelations`），在调用方给的事务（`&@driver.TransactionConn`）上执行。在 (vi)-4 的闭包（`$D/storage-edges.tsv`）里，经调用到达种子 `ERStorage::create_in_tx_with_ledger`（`src/storage/er_storage.mbt:661`；DML 调用点 `src/storage/er_storage.mbt:868`、`src/storage/er_storage.mbt:929`）、`ERStorage::create_relation_in_tx_with_ledger`（`src/storage/er_storage.mbt:4172`；DML 调用点 `src/storage/er_storage.mbt:4461`）、`ERStorage::delete_relation_in_tx_with_ledger`（`src/storage/er_storage.mbt:4516`；DML 调用点 `src/storage/er_storage.mbt:4695`）、`ERStorage::update_in_tx_with_ledger`（`src/storage/er_storage.mbt:2788`；DML 调用点 `src/storage/er_storage.mbt:3117`、`src/storage/er_storage.mbt:2900`、`src/storage/er_storage.mbt:3084`）、`ERStorage::update_relation_in_tx_with_ledger`（`src/storage/relation_writes.mbt:428`；DML 调用点 `src/storage/relation_writes.mbt:649`）。另在 S5 闭包里（附录 C，`$D/s5-edges.tsv`），即经调用还到达大对象存储的 `put` 或 `delete`（汇点 S5，第 1 节 (ix)）。storage 包里没有派生字段守卫，本方法也不经任何交互、事件源或计算绑定的声明（(viii)-7 (b)）。接收者 `ERStorage` 在模块之外可得：HX-080 `ERStorage::new` 是公开构造函数；内核把自己持有的 `ERStorage` 交到调用方手里的位置是 HX-001、HX-053、HX-062、HX-073、HX-078、HX-079（出处：对 `$D/handout-derived.tsv` 的每一行取 `.mbti` 原行，筛出含 `ERStorage` 的 11 行，去掉 `ERStorage` 只作接收者或入参的 HX-052、HX-118、HX-119 与新建句柄的构造函数 HX-080、HX-081；与设计 F-7 的五处加 `Controller.storage` 相同）。写到哪个实体、关系或全局键由调用方的参数选定，不由 schema 声明静态确定，按 P-1 口径 (a) 不透明。处置：设计 D-03 给本方法加 `@kernel.Cap` 参数（M-03 第 (1) 步），内核内的调用方铸造能力。已锁定的 HX-001、HX-080、HX-081 以「SW-001–SW-044 加闸」为前提（契约 1 B (3a)），本行的处置与之一致。 |
| SW-043 | (vi) | `ERStorage::upsert_by_key` | `src/storage/concurrency_primitives.mbt:1470` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） | 本项关闭（处置：加闸） | 3.6 整组：满足 1 节 (viii)-7 的共用条件，按设计 D-03 机械登记——写方法的名单就是 (vi)-4 的派生结果，不逐个做语义裁定；整组计 1 个判断，不受 30 行上限约束（设计第 6 节「上限」末条）。本行：`src/storage/pkg.generated.mbti:305`，写入对象由调用方的参数给出（实体名、自然键列与记录数据），在调用方给的 driver（`&@driver.DatabaseDriver`）上执行。在 (vi)-4 的闭包（`$D/storage-edges.tsv`）里，经调用到达种子 `ERStorage::update_in_tx_with_ledger`（`src/storage/er_storage.mbt:2788`；DML 调用点 `src/storage/er_storage.mbt:3117`、`src/storage/er_storage.mbt:2900`、`src/storage/er_storage.mbt:3084`）、`ERStorage::upsert_by_key_in_tx_inner`（`src/storage/concurrency_primitives.mbt:833`；DML 调用点 `src/storage/concurrency_primitives.mbt:1060`）。另在 S5 闭包里（附录 C，`$D/s5-edges.tsv`），即经调用还到达大对象存储的 `put` 或 `delete`（汇点 S5，第 1 节 (ix)）。storage 包里没有派生字段守卫，本方法也不经任何交互、事件源或计算绑定的声明（(viii)-7 (b)）。接收者 `ERStorage` 在模块之外可得：HX-080 `ERStorage::new` 是公开构造函数；内核把自己持有的 `ERStorage` 交到调用方手里的位置是 HX-001、HX-053、HX-062、HX-073、HX-078、HX-079（出处：对 `$D/handout-derived.tsv` 的每一行取 `.mbti` 原行，筛出含 `ERStorage` 的 11 行，去掉 `ERStorage` 只作接收者或入参的 HX-052、HX-118、HX-119 与新建句柄的构造函数 HX-080、HX-081；与设计 F-7 的五处加 `Controller.storage` 相同）。写到哪个实体、关系或全局键由调用方的参数选定，不由 schema 声明静态确定，按 P-1 口径 (a) 不透明。处置：设计 D-03 给本方法加 `@kernel.Cap` 参数（M-03 第 (1) 步），内核内的调用方铸造能力。已锁定的 HX-001、HX-080、HX-081 以「SW-001–SW-044 加闸」为前提（契约 1 B (3a)），本行的处置与之一致。 |
| SW-044 | (vi) | `ERStorage::upsert_by_key_in_tx` | `src/storage/concurrency_primitives.mbt:797` | 存储写方法（机械派生：经调用图到达 storage 包内的 DML execute / DML query） | 本项关闭（处置：加闸） | 3.6 整组：满足 1 节 (viii)-7 的共用条件，按设计 D-03 机械登记——写方法的名单就是 (vi)-4 的派生结果，不逐个做语义裁定；整组计 1 个判断，不受 30 行上限约束（设计第 6 节「上限」末条）。本行：`src/storage/pkg.generated.mbti:306`，写入对象由调用方的参数给出（实体名、自然键列与记录数据），在调用方给的事务（`&@driver.TransactionConn`）上执行。在 (vi)-4 的闭包（`$D/storage-edges.tsv`）里，经调用到达种子 `ERStorage::update_in_tx_with_ledger`（`src/storage/er_storage.mbt:2788`；DML 调用点 `src/storage/er_storage.mbt:3117`、`src/storage/er_storage.mbt:2900`、`src/storage/er_storage.mbt:3084`）、`ERStorage::upsert_by_key_in_tx_inner`（`src/storage/concurrency_primitives.mbt:833`；DML 调用点 `src/storage/concurrency_primitives.mbt:1060`）。另在 S5 闭包里（附录 C，`$D/s5-edges.tsv`），即经调用还到达大对象存储的 `put` 或 `delete`（汇点 S5，第 1 节 (ix)）。storage 包里没有派生字段守卫，本方法也不经任何交互、事件源或计算绑定的声明（(viii)-7 (b)）。接收者 `ERStorage` 在模块之外可得：HX-080 `ERStorage::new` 是公开构造函数；内核把自己持有的 `ERStorage` 交到调用方手里的位置是 HX-001、HX-053、HX-062、HX-073、HX-078、HX-079（出处：对 `$D/handout-derived.tsv` 的每一行取 `.mbti` 原行，筛出含 `ERStorage` 的 11 行，去掉 `ERStorage` 只作接收者或入参的 HX-052、HX-118、HX-119 与新建句柄的构造函数 HX-080、HX-081；与设计 F-7 的五处加 `Controller.storage` 相同）。写到哪个实体、关系或全局键由调用方的参数选定，不由 schema 声明静态确定，按 P-1 口径 (a) 不透明。处置：设计 D-03 给本方法加 `@kernel.Cap` 参数（M-03 第 (1) 步），内核内的调用方铸造能力。已锁定的 HX-001、HX-080、HX-081 以「SW-001–SW-044 加闸」为前提（契约 1 B (3a)），本行的处置与之一致。 |

### 3.7 (vi) 旁注：storage 包内只到达非 DML execute 的公开方法

| 编号 | 来源 | 符号 | 位置 | 到达的汇点 / 交出的句柄 | 归类 | 依据 |
|---|---|---|---|---|---|---|
| SN-001 | (vi) 旁注 | `ERStorage::find` | `src/storage/er_storage.mbt:5108` | storage 包内只到达非 DML 的 execute（DDL 或会话设置） | 范围外并已登记 | 满足 1 节 (viii)-8 的共用条件：在 (vi)-5 的闭包里、不在 (vi)-4 的闭包里，所以不到达 storage 包内任何 DML 调用点。本行：`src/storage/er_storage.mbt:5108`–`:5146`。PostgreSQL 上且调用方给了 `iterative_scan` 时，在调用方给的 driver 上经 `@driver.with_transaction` 自开一个事务（`:5121`），在其中调用 SN-002；会话设置语句由 SN-002 发出，随这个自开事务结束而失效。其余情形经 `find_with_query_fn` 在 driver 上只读查询（`:5135`–`:5144`，`driver.query` 在 `:5137`）。它在 SN-002 之上多做的只是代调用方开、关这个短事务，事务里没有别的语句。「除这条设置语句外只读」：附录 A.2 把这六个方法闭包里的 `query` 调用点判为读（`src/storage/er_storage.mbt:2522`、`:5137`，`src/storage/rich_queries.mbt:1610`、`:1667`），`grep -cE $'\tERStorage::(find\|find_in_tx\|find_one\|find_one_in_tx\|find_page\|find_page_in_tx\|find_with_query_fn\|find_page_with_query_fn\|setup)\t' $D/storage-edges.tsv` → 0，即这些声明都不在 (vi)-4 的闭包里；它们也不在 S5 闭包里（附录 C 没有 SN 行）。「设置语句的文本不可由调用方控制」：两处 `tx.execute(hnsw_iterative_scan_sql(mode), [])`（`src/storage/er_storage.mbt:2534`、`src/storage/rich_queries.mbt:1621`）不带参数；`hnsw_iterative_scan_sql` 是包内私有函数（`src/storage/sql_compiler.mbt:3076`–`:3084`），只按 `mode` 返回三条固定的 `SET LOCAL hnsw.iterative_scan = …` 文本之一，`git grep -n 'hnsw_iterative_scan_sql' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'` → 3 行（定义与这两处调用）；`mode` 的类型 `HnswIterativeScan` 是三个无载荷变体的 `pub(all) enum`（`src/storage/pkg.generated.mbti:414`）。`SET LOCAL` 只在当前事务内生效。按设计 D-18（主 agent 依 P-15 代定，回答本步工作者的问题）：读方法里的事务级会话设置不属于本项的写面，登记为评审账本 OOS-14（`docs/write-surface-closure/write-surface-closure-review.md` 第 42 行），本项不改动本方法；与 D-03「读方法不加闸」一致。 |
| SN-002 | (vi) 旁注 | `ERStorage::find_in_tx` | `src/storage/er_storage.mbt:2508` | storage 包内只到达非 DML 的 execute（DDL 或会话设置） | 范围外并已登记 | 满足 1 节 (viii)-8 的共用条件：在 (vi)-5 的闭包里、不在 (vi)-4 的闭包里，所以不到达 storage 包内任何 DML 调用点。本行：`src/storage/er_storage.mbt:2508`–`:2541`，在调用方给的事务上调用 `find_with_query_fn`（`:2362` 起），查询经 `tx.query`（`:2522`）。只在方言为 PostgreSQL 且调用方给了 `iterative_scan` 时，把一个 `before_query` 闭包交给它，闭包在查询之前发会话设置语句（`:2531`–`:2539`）。`lock_mode` 与 `for_update` 只给 `SELECT` 加行锁，锁随事务释放，不改行数据。「除这条设置语句外只读」：附录 A.2 把这六个方法闭包里的 `query` 调用点判为读（`src/storage/er_storage.mbt:2522`、`:5137`，`src/storage/rich_queries.mbt:1610`、`:1667`），`grep -cE $'\tERStorage::(find\|find_in_tx\|find_one\|find_one_in_tx\|find_page\|find_page_in_tx\|find_with_query_fn\|find_page_with_query_fn\|setup)\t' $D/storage-edges.tsv` → 0，即这些声明都不在 (vi)-4 的闭包里；它们也不在 S5 闭包里（附录 C 没有 SN 行）。「设置语句的文本不可由调用方控制」：两处 `tx.execute(hnsw_iterative_scan_sql(mode), [])`（`src/storage/er_storage.mbt:2534`、`src/storage/rich_queries.mbt:1621`）不带参数；`hnsw_iterative_scan_sql` 是包内私有函数（`src/storage/sql_compiler.mbt:3076`–`:3084`），只按 `mode` 返回三条固定的 `SET LOCAL hnsw.iterative_scan = …` 文本之一，`git grep -n 'hnsw_iterative_scan_sql' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'` → 3 行（定义与这两处调用）；`mode` 的类型 `HnswIterativeScan` 是三个无载荷变体的 `pub(all) enum`（`src/storage/pkg.generated.mbti:414`）。`SET LOCAL` 只在当前事务内生效。按设计 D-18（主 agent 依 P-15 代定，回答本步工作者的问题）：读方法里的事务级会话设置不属于本项的写面，登记为评审账本 OOS-14（`docs/write-surface-closure/write-surface-closure-review.md` 第 42 行），本项不改动本方法；与 D-03「读方法不加闸」一致。 |
| SN-003 | (vi) 旁注 | `ERStorage::find_one` | `src/storage/er_storage.mbt:5150` | storage 包内只到达非 DML 的 execute（DDL 或会话设置） | 范围外并已登记 | 满足 1 节 (viii)-8 的共用条件：在 (vi)-5 的闭包里、不在 (vi)-4 的闭包里，所以不到达 storage 包内任何 DML 调用点。本行：`src/storage/er_storage.mbt:5150`–`:5175` 只调用一次 SN-001（`limit=Some(1)`），取第一行或 `None`；会话设置语句只经 SN-001 → SN-002 发出，本方法自身没有别的语句。「除这条设置语句外只读」：附录 A.2 把这六个方法闭包里的 `query` 调用点判为读（`src/storage/er_storage.mbt:2522`、`:5137`，`src/storage/rich_queries.mbt:1610`、`:1667`），`grep -cE $'\tERStorage::(find\|find_in_tx\|find_one\|find_one_in_tx\|find_page\|find_page_in_tx\|find_with_query_fn\|find_page_with_query_fn\|setup)\t' $D/storage-edges.tsv` → 0，即这些声明都不在 (vi)-4 的闭包里；它们也不在 S5 闭包里（附录 C 没有 SN 行）。「设置语句的文本不可由调用方控制」：两处 `tx.execute(hnsw_iterative_scan_sql(mode), [])`（`src/storage/er_storage.mbt:2534`、`src/storage/rich_queries.mbt:1621`）不带参数；`hnsw_iterative_scan_sql` 是包内私有函数（`src/storage/sql_compiler.mbt:3076`–`:3084`），只按 `mode` 返回三条固定的 `SET LOCAL hnsw.iterative_scan = …` 文本之一，`git grep -n 'hnsw_iterative_scan_sql' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'` → 3 行（定义与这两处调用）；`mode` 的类型 `HnswIterativeScan` 是三个无载荷变体的 `pub(all) enum`（`src/storage/pkg.generated.mbti:414`）。`SET LOCAL` 只在当前事务内生效。按设计 D-18（主 agent 依 P-15 代定，回答本步工作者的问题）：读方法里的事务级会话设置不属于本项的写面，登记为评审账本 OOS-14（`docs/write-surface-closure/write-surface-closure-review.md` 第 42 行），本项不改动本方法；与 D-03「读方法不加闸」一致。 |
| SN-004 | (vi) 旁注 | `ERStorage::find_one_in_tx` | `src/storage/er_storage.mbt:2547` | storage 包内只到达非 DML 的 execute（DDL 或会话设置） | 范围外并已登记 | 满足 1 节 (viii)-8 的共用条件：在 (vi)-5 的闭包里、不在 (vi)-4 的闭包里，所以不到达 storage 包内任何 DML 调用点。本行：`src/storage/er_storage.mbt:2547`–`:2576` 在调用方给的事务上只调用一次 SN-002（`limit=Some(1)`），取第一行或 `None`；会话设置语句只经 SN-002 发出。「除这条设置语句外只读」：附录 A.2 把这六个方法闭包里的 `query` 调用点判为读（`src/storage/er_storage.mbt:2522`、`:5137`，`src/storage/rich_queries.mbt:1610`、`:1667`），`grep -cE $'\tERStorage::(find\|find_in_tx\|find_one\|find_one_in_tx\|find_page\|find_page_in_tx\|find_with_query_fn\|find_page_with_query_fn\|setup)\t' $D/storage-edges.tsv` → 0，即这些声明都不在 (vi)-4 的闭包里；它们也不在 S5 闭包里（附录 C 没有 SN 行）。「设置语句的文本不可由调用方控制」：两处 `tx.execute(hnsw_iterative_scan_sql(mode), [])`（`src/storage/er_storage.mbt:2534`、`src/storage/rich_queries.mbt:1621`）不带参数；`hnsw_iterative_scan_sql` 是包内私有函数（`src/storage/sql_compiler.mbt:3076`–`:3084`），只按 `mode` 返回三条固定的 `SET LOCAL hnsw.iterative_scan = …` 文本之一，`git grep -n 'hnsw_iterative_scan_sql' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'` → 3 行（定义与这两处调用）；`mode` 的类型 `HnswIterativeScan` 是三个无载荷变体的 `pub(all) enum`（`src/storage/pkg.generated.mbti:414`）。`SET LOCAL` 只在当前事务内生效。按设计 D-18（主 agent 依 P-15 代定，回答本步工作者的问题）：读方法里的事务级会话设置不属于本项的写面，登记为评审账本 OOS-14（`docs/write-surface-closure/write-surface-closure-review.md` 第 42 行），本项不改动本方法；与 D-03「读方法不加闸」一致。 |
| SN-005 | (vi) 旁注 | `ERStorage::find_page` | `src/storage/rich_queries.mbt:1636` | storage 包内只到达非 DML 的 execute（DDL 或会话设置） | 范围外并已登记 | 满足 1 节 (viii)-8 的共用条件：在 (vi)-5 的闭包里、不在 (vi)-4 的闭包里，所以不到达 storage 包内任何 DML 调用点。本行：`src/storage/rich_queries.mbt:1636`–`:1677`。PostgreSQL 上且调用方给了 `iterative_scan` 时，在调用方给的 driver 上经 `@driver.with_transaction` 自开一个事务（`:1650`），在其中调用 SN-006；会话设置语句由 SN-006 发出，随这个自开事务结束而失效。其余情形经 `find_page_with_query_fn`（`:1203` 起）在 driver 上只读查询（`:1665`–`:1675`，`driver.query` 在 `:1667`）。它在 SN-006 之上多做的只是代调用方开、关这个短事务。「除这条设置语句外只读」：附录 A.2 把这六个方法闭包里的 `query` 调用点判为读（`src/storage/er_storage.mbt:2522`、`:5137`，`src/storage/rich_queries.mbt:1610`、`:1667`），`grep -cE $'\tERStorage::(find\|find_in_tx\|find_one\|find_one_in_tx\|find_page\|find_page_in_tx\|find_with_query_fn\|find_page_with_query_fn\|setup)\t' $D/storage-edges.tsv` → 0，即这些声明都不在 (vi)-4 的闭包里；它们也不在 S5 闭包里（附录 C 没有 SN 行）。「设置语句的文本不可由调用方控制」：两处 `tx.execute(hnsw_iterative_scan_sql(mode), [])`（`src/storage/er_storage.mbt:2534`、`src/storage/rich_queries.mbt:1621`）不带参数；`hnsw_iterative_scan_sql` 是包内私有函数（`src/storage/sql_compiler.mbt:3076`–`:3084`），只按 `mode` 返回三条固定的 `SET LOCAL hnsw.iterative_scan = …` 文本之一，`git grep -n 'hnsw_iterative_scan_sql' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'` → 3 行（定义与这两处调用）；`mode` 的类型 `HnswIterativeScan` 是三个无载荷变体的 `pub(all) enum`（`src/storage/pkg.generated.mbti:414`）。`SET LOCAL` 只在当前事务内生效。按设计 D-18（主 agent 依 P-15 代定，回答本步工作者的问题）：读方法里的事务级会话设置不属于本项的写面，登记为评审账本 OOS-14（`docs/write-surface-closure/write-surface-closure-review.md` 第 42 行），本项不改动本方法；与 D-03「读方法不加闸」一致。 |
| SN-006 | (vi) 旁注 | `ERStorage::find_page_in_tx` | `src/storage/rich_queries.mbt:1597` | storage 包内只到达非 DML 的 execute（DDL 或会话设置） | 范围外并已登记 | 满足 1 节 (viii)-8 的共用条件：在 (vi)-5 的闭包里、不在 (vi)-4 的闭包里，所以不到达 storage 包内任何 DML 调用点。本行：`src/storage/rich_queries.mbt:1597`–`:1628`，在调用方给的事务上调用 `find_page_with_query_fn`，查询经 `tx.query`（`:1610`）。只在方言为 PostgreSQL 且调用方给了 `iterative_scan` 时，把 `before_query` 闭包交给它，闭包在查询之前发会话设置语句（`:1618`–`:1626`）。「除这条设置语句外只读」：附录 A.2 把这六个方法闭包里的 `query` 调用点判为读（`src/storage/er_storage.mbt:2522`、`:5137`，`src/storage/rich_queries.mbt:1610`、`:1667`），`grep -cE $'\tERStorage::(find\|find_in_tx\|find_one\|find_one_in_tx\|find_page\|find_page_in_tx\|find_with_query_fn\|find_page_with_query_fn\|setup)\t' $D/storage-edges.tsv` → 0，即这些声明都不在 (vi)-4 的闭包里；它们也不在 S5 闭包里（附录 C 没有 SN 行）。「设置语句的文本不可由调用方控制」：两处 `tx.execute(hnsw_iterative_scan_sql(mode), [])`（`src/storage/er_storage.mbt:2534`、`src/storage/rich_queries.mbt:1621`）不带参数；`hnsw_iterative_scan_sql` 是包内私有函数（`src/storage/sql_compiler.mbt:3076`–`:3084`），只按 `mode` 返回三条固定的 `SET LOCAL hnsw.iterative_scan = …` 文本之一，`git grep -n 'hnsw_iterative_scan_sql' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'` → 3 行（定义与这两处调用）；`mode` 的类型 `HnswIterativeScan` 是三个无载荷变体的 `pub(all) enum`（`src/storage/pkg.generated.mbti:414`）。`SET LOCAL` 只在当前事务内生效。按设计 D-18（主 agent 依 P-15 代定，回答本步工作者的问题）：读方法里的事务级会话设置不属于本项的写面，登记为评审账本 OOS-14（`docs/write-surface-closure/write-surface-closure-review.md` 第 42 行），本项不改动本方法；与 D-03「读方法不加闸」一致。 |
| SN-007 | (vi) 旁注 | `ERStorage::setup` | `src/storage/er_storage.mbt:541` | storage 包内只到达非 DML 的 execute（DDL 或会话设置） | 由声明驱动的框架写 | 满足 1 节 (viii)-8 的共用条件：在 (vi)-5 的闭包里、不在 (vi)-4 的闭包里，所以不到达 storage 包内任何 DML 调用点。本行：`src/storage/er_storage.mbt:541`–`:632` 只发 DDL 与序列同步，不写任何记录行。逐项（附录 A.2）：按 `self.table_map` 的实体顺序建表（`:559`），补建延迟外键（`:569`），建实体索引与约束（`:581`），按 `relation_order` 建连接表（`:596`）；框架表 `_RealDictionary_`（`setup_real_dictionary_table`，`src/storage/global_state.mbt:37`）与 `_DispatchIdempotency_`（`setup_dispatch_idempotency_table`，`src/storage/idempotency.mbt:81`）；PostgreSQL 上 `CREATE SEQUENCE IF NOT EXISTS`（`:612`），再按已有记录的最大 id 推进序列（`:621`，`setval`，附录 A.2 判为序列）；SQLite 上只读出最大 id 同步内存计数。这些语句只有建表、建索引（含唯一索引）、建序列，以及只在约束不存在时添加外键的 `DO $$ … IF NOT EXISTS … ALTER TABLE … ADD CONSTRAINT`（`src/storage/sql_compiler.mbt:235`–`:247`）；storage 包的非测试源码里不含 `DROP`，`ALTER` 只出现在这一处（`git grep -n -E 'DROP\|ALTER' HEAD -- 'src/storage/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' \| grep -vE '^HEAD:[^:]+:[0-9]+:[[:space:]]*//'` → 1 行，`src/storage/sql_compiler.mbt:237`）。声明与写集来源：`table_map` 由 `ERStorage::new` 从调用方给的 schema 编译而来（`EntityToTableMap::from_schema(schema)`，`src/storage/er_storage.mbt:46`），所以建哪些表、列、索引、约束与连接表由 schema 声明静态确定；两张框架表与序列是固定的框架对象；序列推进到的值由已有数据决定。调用方只给 driver 与 `ignore_unsupported_index_methods`（后者只决定是否跳过方言不支持的索引方法），选不了写集。按 P-1 口径 (a) 属由声明驱动。对内核持有的 `ERStorage`，schema 就是内核编译过的 schema；内核把自己持有的 `ERStorage` 交到调用方手里的位置是 HX-001、HX-053、HX-062、HX-073、HX-078、HX-079（出处：对 `$D/handout-derived.tsv` 的每一行取 `.mbti` 原行，筛出含 `ERStorage` 的 11 行，去掉 `ERStorage` 只作接收者或入参的 HX-052、HX-118、HX-119 与新建句柄的构造函数 HX-080、HX-081；与设计 F-7 的五处加 `Controller.storage` 相同）。调用方自己构造的 `ERStorage`（任意 schema）配自己的 driver，是应用自己的数据库（OOS-05）；配开放 trait 方法参数交来的内核 driver（HX-062、HX-073、HX-078、HX-079）时，那个 driver 上本来就能执行任意原始 SQL（评审账本 OOS-03），`setup` 不增加能力。设计 D-03 写明 `setup` 不加闸。 |

## 4. (vii) 设计点名、本提交上不存在的符号

下列符号与位置在本提交上不存在，不编造行。它们的行由下表的重新派生补上：

| 设计中的名称 | 本提交上的检索 | 引入它的里程碑 | 补行的重新派生 |
|---|---|---|---|
| `Cap::mint()` 的非测试调用点（`src/internal/kernel` 与 `Cap` 尚不存在） | `src/internal` 目录不存在；`git grep -c -E 'Cap::mint' HEAD -- 'src/*.mbt'` 无输出 | M-03（第 1 步，D-01） | (iii) 的铸造点清单：M-04 第 3 步、M-07 |
| `Controller::register_declared_computation` | `git grep -c -E 'register_declared_computation' HEAD -- 'src/*.mbt'` 无输出 | M-04（第 4 步，D-12） | M-04 第 3 步、M-07 |
| `ComputationRegistry::register_declared_handle` | 同上检索 `register_declared_handle`，无输出 | M-04（第 4 步，D-12） | M-04 第 3 步、M-07 |
| `schema_declares_async_computation_on` | 同上，无输出 | M-04（第 4 步，D-12） | M-04 第 3 步、M-07 |
| `ComputationTarget::owned_copy` | 同上检索 `owned_copy`，无输出 | M-04（D-11、D-12） | M-04 第 3 步、M-07 |

## 5. 校准行

第 1 步归类 6 行，REQ-01 的五类全部出现：本项关闭 1 行，交互之内的写 1 行，由声明驱动的框架写 2 行，内核跨包管道 1 行，范围外并已登记 1 行。编号：TR-115（`ActionWriteContext::update_fact`，交互之内的写（属第 2、3 项））、TR-135（`Controller::update_fact`，本项关闭（处置：删除））、TR-151（`ComputationContext::create_owned_entity`，由声明驱动的框架写（前提：3.3 的全部定属主来源加闸或钉住，D-04、D-11、D-12））、TR-164（`Controller::maintain_entity_retention`，由声明驱动的框架写）、HX-059（`Controller::run_in_retryable_framework_transaction`，内核跨包管道）、HX-078（`trait SetupAcceptanceHook::before_setup`，范围外并已登记）。
- `ComputationContext::create_owned_entity` 一行的「保留」有前提：3.3 的全部定属主位置（SC-006–SC-017），以及向它们提供 handle 或属主的每条公开路径，都已加闸或钉住（D-04、D-11、D-12）。
- 这一前提在本提交上不成立。依据栏逐条写出了这些路径和它们的行号（契约 1「资格化方式」末句）。
- 校准行以本节列出的编号为准；第 3 节里归类栏不是「未归类」的行还包括第 6 节按组归类的行。

## 6. 按组归类

M-02 第 2 步起按组推进（设计第 6 节 M-02 (2)）。每组的共用条件命令在第 1 节 (viii)；本节列出各组的行、判断数与组外反例，各行的归类与依据在第 3 节。

- **M-02 第 2 步 · G1 组**（19 行，5 个判断）：共用条件见 1 节 (viii)-1 的 (a)(b)(c)；组外反例：`ActionWriteContext` 的 7 行 TR-113–TR-119（其中 TR-115 已锁定）：在 (a) 的输出里，但接收者在 (b) 里只有 `Controller::register_action` 一条途径，不满足 (b)。
  - 本项关闭（处置：删除）：TR-002、TR-003、TR-098、TR-099、TR-102、TR-103、TR-104、TR-105、TR-106、TR-107、TR-108、TR-109、TR-110、TR-133、TR-134、TR-136、TR-137、TR-138、TR-139（19 行）
- **M-02 第 2 步 · driver 组**（8 行，3 个判断）：共用条件见 1 节 (viii)-2 的 (a)(b)；组外反例：HX-054 `Controller::driver`：交出 driver，但不在 `src/driver/pkg.generated.mbti`，不满足 (a)；它交出的是 `Controller` 持有的 driver。
  - 范围外并已登记：HX-042、HX-044、HX-045、HX-046、HX-047、HX-048、HX-049（7 行）
  - 本项关闭（处置：加闸）：HX-043（1 行）
- **M-02 第 3 步 · G1 接收者交出途径 组**（6 行，6 个判断）：共用条件见 1 节 (viii)-3 的 (a)(b) 与两组共用的归类口径；组外反例：TR-111 `Controller::run_in_business_transaction`：在 (a) 的输出里（`src/runtime/pkg.generated.mbti:431`），但它是 3.1 的行，自身经汇点追踪到达写汇点，归类还要裁定它自己的写，不在本组；HX-057 `Controller::register_post_commit`：同样以回调参数交出句柄（`:422`），但交出的是 `PostCommitContext`，不是四个 G1 接收者类型之一，不在 (a) 的输出里。
  - 交互之内的写（属第 2、3 项）：HX-056（1 行）
  - 本项关闭（处置：保留；前提：TR-098、TR-099 删除，M-06）：HX-058（1 行）
  - 本项关闭（处置：删除）：HX-060、HX-061（2 行）
  - 交互之内的写（属第 2、3 项；前提：TR-102–TR-108 删除，M-06）：HX-085、HX-086（2 行）
- **M-02 第 3 步 · 存储与 driver 直接交出 组**（9 行，6 个判断）：共用条件见 1 节 (viii)-4 的 (a)(b) 与两组共用的归类口径；组外反例：HX-006 `AsyncReturnContext.comp_ctx` 与 HX-052 `ComputationContext::new`：在 (a) 的输出里，但交出的是 `ComputationContext`，不满足共用条件的类型要求，留给 `ComputationContext` 一组。
  - 本项关闭（处置：保留；前提：SW-001–SW-044 加闸，M-03）：HX-001、HX-081（2 行）
  - 范围外并已登记：HX-002、HX-050、HX-051（3 行）
  - 本项关闭（处置：改为私有）：HX-053（1 行）
  - 本项关闭（处置：加闸）：HX-054、HX-055（2 行）
  - 本项关闭（处置：保留；前提：HX-052、TR-165–TR-168 加闸与 TR-071 的裁定，D-04，M-04）：HX-080（1 行）
- **M-02 第 5 步 · 大对象存储访问器 组**（3 行，4 个判断）：共用条件见 1 节 (viii)-5 的 (a)(b)；组外反例：HX-120 `InMemoryBlobStore::new`（`src/storage/pkg.generated.mbti:455`）：同样交出存储，但它是没有接收者的构造函数，返回新建的存储，不是某个内核对象持有的那一个，不在 (a) 的输出里；HX-081 `ERStorage::with_blob_store`：签名里有存储，但它接收调用方的存储、交出的是 `ERStorage`。
  - 本项关闭（处置：加闸）：HX-116、HX-118、HX-119（3 行）
- **M-02 第 5 步 · 改绑 组**（3 行，4 个判断）：共用条件见 1 节 (viii)-6 的 (a)(b)；组外反例：TR-015、TR-035（两个引擎的 `on_setup`）：所在声明是改绑点（附录 E），但它们是 3.1 的行，自身经汇点追踪到达写汇点，归类还要裁定它们自己的写，不在 (a) 的输出里；HX-119 `ERStorage::ensure_blob_store`：对同一字段 `blob_store` 赋值（`src/storage/blob_store.mbt:479`），但只在未绑定时赋值，附录 E 判为不是改绑点。
  - 范围外并已登记：HX-124（1 行）
  - 本项关闭（处置：删除）：HX-125、HX-126（2 行）
- **M-02 第 6 步 · 存储写方法 组**（44 行，1 个判断）：共用条件见 1 节 (viii)-7 的 (a)(b)(c)；组外反例：SN-002 `ERStorage::find_in_tx`：`ERStorage` 的公开方法，经 `.execute(` 发一条语句（`src/storage/er_storage.mbt:2534`），但那是会话设置，它在 (vi)-5 的闭包里、不在 (vi)-4 的闭包里，(a) 的输出里没有它；HX-118 `ERStorage::blob_store`：`ERStorage` 的公开方法、在人口里，但不到达 storage 包内任何 DML 调用点，(a) 的输出里没有它。
  - 本项关闭（处置：加闸）：SW-001、SW-002、SW-003、SW-004、SW-005、SW-006、SW-007、SW-008、SW-009、SW-010、SW-011、SW-012、SW-013、SW-014、SW-015、SW-016、SW-017、SW-018、SW-019、SW-020、SW-021、SW-022、SW-023、SW-024、SW-025、SW-026、SW-027、SW-028、SW-029、SW-030、SW-031、SW-032、SW-033、SW-034、SW-035、SW-036、SW-037、SW-038、SW-039、SW-040、SW-041、SW-042、SW-043、SW-044（44 行）
- **M-02 第 6 步 · storage 非 DML 组**（7 行，8 个判断）：共用条件见 1 节 (viii)-8 的 (a)(b)；组外反例：SW-036 `ERStorage::update_in_tx`：同样在 (vi)-5 的闭包里（`$D/storage-nondml-edges.tsv`，它经 `find_in_tx` 读旧记录），但同时在 (vi)-4 的闭包里，不在 (a) 的差集里，归存储写方法一组。
  - 范围外并已登记：SN-001、SN-002、SN-003、SN-004、SN-005、SN-006（6 行）
  - 由声明驱动的框架写：SN-007（1 行）
- **M-02 第 7 步 · ComputationContext 属主守卫写方法 组**（11 行，12 个判断）：共用条件见 1 节 (viii)-9 的 (a)(b)(c)；组外反例：TR-147 `ComputationContext::set_internal_state`：在 (a) 的输出里，但守卫是 `require_internal_state_key`（`src/runtime/protocol.mbt:443`），只看键的前缀、不读 `active_owner`，不满足共用条件；TR-163 `ComputationContext::advance_external_process_fence`：在 (a) 的输出里，守卫是上下文标志 `allow_external_process_fence`（`:936`），不是 (b) 的五个守卫之一；TR-145 `ComputationContext::schedule_timer`：在 (a) 的输出里，写之前没有任何守卫。
  - 由声明驱动的框架写（前提：3.3 的全部定属主来源加闸或钉住，D-04、D-11、D-12）：TR-150、TR-152、TR-153、TR-154、TR-155、TR-156、TR-157、TR-159、TR-160、TR-161、TR-162（11 行）
- **M-02 第 7 步 · D-04 点名的交出行 组**（1 行，2 个判断）：共用条件见 1 节 (viii)-10 的 (a)(b)；组外反例：TR-147 `ComputationContext::set_internal_state`：在 D-04 的已知成员名单上，但它是 3.1 的行，自身经汇点追踪到达写汇点，不在 (a) 的输出里；HX-006 `AsyncReturnContext.comp_ctx`：同样交出 `ComputationContext`，但 D-04 的名单上没有它，不在 (a) 的输出里。
  - 内核跨包管道：HX-052（1 行）
- **M-03 第 (4) 步 · 首批校准 组**（4 行，6 个判断）：共用条件见 `evidence/cycle-30/premises.sh` 的输出 `evidence/cycle-30/premises.txt`（逐行语义裁定，不按共用条件成组）；组外反例：无：校准批逐行裁定（设计第 6 节「派发的补充」）。同批另有已锁定的 HX-080、HX-078 两行就地复核，归类与依据仍在各自原处（第 6 节「存储与 driver 直接交出」组、第 5 节）。
  - 范围外并已登记：HX-120（1 行）
  - 由声明驱动的框架写：TR-001（1 行）
  - 交互之内的写（属第 2、3 项）：TR-113、TR-142（2 行）
- **M-03 第 (4) 步 · A 批·处理器写方法 组**（7 行，4 个判断）：共用条件见 `evidence/cycle-32/premises.sh` 的输出 `evidence/cycle-32/premises.txt` 第 (1)(2) 节；组外反例：TR-134 `Controller::create_facts_batch`：与 TR-114 同名、同样到达 `insert_entity_rows_in_tx`，但接收者由应用经 `Controller::new` 构造，不满足第 (1) 节「接收者只在声明交互的派发事务里构造」；组内同一接收者的 TR-113、TR-115 已锁定，不在本组。
  - 交互之内的写（属第 2、3 项）：TR-114、TR-116、TR-117、TR-118、TR-119、TR-120、TR-121（7 行）
- **M-03 第 (4) 步 · A 批·入口 组**（10 行，10 个判断）：共用条件见 `evidence/cycle-32/premises.sh` 的输出 `evidence/cycle-32/premises.txt` 第 (3)–(6) 节（逐行裁定，不按共用条件成组）；组外反例：无：入口行与转发行逐行裁定；入口行经别的人口行做的写按契约 1 C 类「前提随结论」只按编号引用。判断数：TR-131、TR-130、TR-132、TR-143、TR-144、TR-112、TR-128、TR-129 各 1 个，孪生的 TR-004、TR-005 合 1 个，共 9 个；第 10 个是已锁定的 TR-001 就地复核（条件锁定解除），它的归类与依据仍在第 30 圈的「首批校准」组。
  - 交互之内的写（属第 2、3 项）：TR-004、TR-005、TR-130、TR-131（4 行）
  - 由声明驱动的框架写：TR-112、TR-128、TR-129、TR-132、TR-143、TR-144（6 行）
- **M-03 第 (4) 步 · A 批·只交出事务的钩子方法 组**（6 行，2 个判断）：共用条件见 `evidence/cycle-32/premises.sh` 的输出 `evidence/cycle-32/premises.txt` 第 (7) 节；组外反例：HX-062 `AsyncTaskLifecycleHook::on_setup`、HX-073 `RuntimeHook::on_setup`：同为开放 trait 的方法，但参数交出 `ERStorage`，不只是事务连接，按「前提随结论」以消费者为前提（附录 H 规则 U8）；HX-074、HX-077 的参数交出 `ComputationContext`（附录 H 规则 U5）。
  - 范围外并已登记：HX-063、HX-064、HX-065、HX-071、HX-072、HX-075（6 行）
- **M-02 第 5 步的判断数**（设计第 6 节「判断数的计法」）：两组各计共用条件 1 个、组内 3 行各 1 个；组内没有孪生行（同组各行的方法体、调用方与所引决定的款项各不相同，依据不止在符号名与 `文件:行` 上不同），两组合 8 个。另有以 HX-126 为条件锁定的 HX-001、HX-078、HX-080、HX-081 四行的复核（第 12 圈验收记录「下一步要达成的结果」第 4 条），每行 1 个。本步合计 12 个判断、归类 6 行。
- **M-02 第 6 步的判断数**（设计第 6 节「判断数的计法」与「上限」末条）：存储写方法组按 D-03 整组机械登记，计 1 个判断，不受 30 行上限约束；storage 非 DML 组计共用条件 1 个、组内 7 行各 1 个，组内不计孪生行（`find` 与 `find_page`、`find_in_tx` 与 `find_page_in_tx` 的方法体各调用不同的查询函数、带不同的参数，依据不止在符号名与 `文件:行` 上不同；`find_one`、`find_one_in_tx` 只包一层 `limit=Some(1)`，与它们包的方法依据也不同）。本步合计 9 个判断、归类 51 行，其中受 30 行上限约束的是 storage 非 DML 组的 7 行。
- **M-02 第 7 步的判断数**（设计第 6 节「判断数的计法」与「上限」）：ComputationContext 属主守卫写方法组计共用条件 1 个、组内 11 行各 1 个（已锁定的 TR-151 不计），组内不计孪生行（各行的守卫、写调用、声明的目标变体与变更种类各不相同，依据不止在符号名与 `文件:行` 上不同）；D-04 点名的交出行组计共用条件 1 个、HX-052 1 个（已锁定的 HX-059 不计）。本步合计 14 个判断、归类 12 行。TR-158 本步不归类（评审账本 N-21）。TR-154 的依据在第 7 步返工与第二次返工中各改写一次写集一句，标签不变，仍在本组；返工的判断另计，见下两条。
- **M-02 第 7 步返工的判断数**（设计第 6 节「第 7 步返工」）：附录 F 写集表与第 1 节 (xiv) 的定向扫查是派生与确定性核对，不计入；按返工规定改写写集一句的 TR-151、TR-152、TR-153、TR-154、TR-164 各计 1 个，定向扫查重开的 TR-155 计 1 个。合计 6 个判断，改写 6 行，归类标签都不变。TR-158、HX-006 本步不归类。
- **M-02 第 7 步第二次返工的判断数**（设计第 6 节「第 7 步第二次返工」）：第 1 节 (xiii)-5–7 的穷尽判据、决策表与反向核对（附录 G），附录 F SW-021、SW-025、SW-027 的改动，第 1 节 (xiv)-4 的定向扫查，都是派生与确定性核对，不计入；按「引用的写法」改写写集一句的 TR-154、TR-164 各计 1 个，扫查没有重开别的行。合计 2 个判断，改写 2 行，归类标签都不变。

本节合计 138 行；本文件当前未归类 272 行。


## 附录 A. 汇点调用点逐条登记

每条：位置；类别；判定；所在声明。storage 包之外的行属于 (i)，storage 包之内的行属于 (vi)。所在声明到公开符号的边在证据 `evidence/cycle-6/derive/all-edges2.tsv`。

### A.1 storage 包之外（285 条 = S1/S2 102 + S3 113 + S4 70）

| 位置 | 类别 | 判定 | 所在声明 |
|---|---|---|---|
| `src/runtime/protocol.mbt:574` | S1 存储写方法 | ERStorage::atomic_compare_and_set_global_in_tx | `ComputationContext::atomic_compare_and_set_internal_state` |
| `src/runtime/controller.mbt:951` | S1 存储写方法 | ERStorage::atomic_compare_and_set_in_tx | `ActionWriteContext::atomic_compare_and_set` |
| `src/runtime/protocol.mbt:855` | S1 存储写方法 | ERStorage::atomic_delta_in_tx | `ComputationContext::atomic_delta_owned` |
| `src/runtime/protocol.mbt:593` | S1 存储写方法 | ERStorage::atomic_increment_global_in_tx | `ComputationContext::atomic_increment_internal_state` |
| `src/runtime/controller.mbt:923` | S1 存储写方法 | ERStorage::atomic_increment_in_tx | `ActionWriteContext::atomic_increment` |
| `src/runtime/controller.mbt:3249` | S1 存储写方法 | ERStorage::claim_dispatch_idempotency_in_tx | `Controller::execute_dispatch_attempt_in_tx_inner` |
| `src/runtime/controller.mbt:4320` | S1 存储写方法 | ERStorage::claim_dispatch_idempotency_in_tx | `Controller::dispatch_event_source_with_post_commit_depth` |
| `src/runtime/idempotency.mbt:995` | S1 存储写方法 | ERStorage::claim_dispatch_idempotency_in_tx | `Controller::claim_idempotency_in_tx` |
| `src/async_computations/external_process.mbt:1792` | S1 存储写方法 | ERStorage::compare_and_set_record_in_tx | `settle_external_process_impl` |
| `src/async_computations/scheduled_trigger.mbt:2908` | S1 存储写方法 | ERStorage::compare_and_set_record_in_tx | `ScheduledTriggerEngine::execute_spec_trigger_atomic` |
| `src/async_computations/scheduled_trigger.mbt:3856` | S1 存储写方法 | ERStorage::compare_and_set_record_in_tx | `ScheduledTriggerEngine::execute_spec_trigger_with_dispatch` |
| `src/async_computations/scheduled_trigger.mbt:4425` | S1 存储写方法 | ERStorage::compare_and_set_record_in_tx | `ScheduledTriggerEngine::execute_external_process_timeout_trigger` |
| `src/runtime/protocol.mbt:882` | S1 存储写方法 | ERStorage::compare_and_set_record_in_tx | `ComputationContext::compare_and_set_owned` |
| `src/runtime/protocol.mbt:911` | S1 存储写方法 | ERStorage::compare_and_set_relation_in_tx | `ComputationContext::compare_and_set_relation_owned` |
| `src/runtime/row_insert.mbt:68` | S1 存储写方法 | ERStorage::create_batch_in_tx | `insert_entity_rows_in_tx` |
| `src/runtime/row_insert.mbt:50` | S1 存储写方法 | ERStorage::create_in_tx | `insert_entity_row_in_tx` |
| `src/runtime/row_insert.mbt:98` | S1 存储写方法 | ERStorage::create_relation_in_tx | `insert_relation_link_in_tx` |
| `src/runtime/retention.mbt:244` | S1 存储写方法 | ERStorage::delete_beyond_cap_window_in_tx | `Controller::delete_beyond_cap` |
| `src/runtime/compliance.mbt:2233` | S1 存储写方法 | ERStorage::delete_dispatch_idempotency_entries_in_tx | `Controller::erase_subject_in_tx` |
| `src/migration/recompute_executor.mbt:2699` | S1 存储写方法 | ERStorage::delete_in_tx | `write_migration_scalar_value_in_tx` |
| `src/migration/recompute_executor.mbt:4162` | S1 存储写方法 | ERStorage::delete_in_tx | `run_migration_recomputations_in_tx` |
| `src/runtime/business_transaction.mbt:922` | S1 存储写方法 | ERStorage::delete_in_tx | `BusinessTransactionScope::delete_fact` |
| `src/runtime/compliance.mbt:2042` | S1 存储写方法 | ERStorage::delete_in_tx | `Controller::erase_subject_in_tx` |
| `src/runtime/controller.mbt:4842` | S1 存储写方法 | ERStorage::delete_in_tx | `Controller::delete_fact` |
| `src/runtime/controller.mbt:628` | S1 存储写方法 | ERStorage::delete_in_tx | `ActionWriteContext::delete_fact` |
| `src/runtime/protocol.mbt:688` | S1 存储写方法 | ERStorage::delete_in_tx | `ComputationContext::delete_owned_entity` |
| `src/runtime/retention.mbt:190` | S1 存储写方法 | ERStorage::delete_in_tx | `Controller::delete_expired_by_ttl` |
| `src/runtime/retention.mbt:276` | S1 存储写方法 | ERStorage::delete_in_tx | `Controller::delete_beyond_cap` |
| `src/runtime/retention.mbt:361` | S1 存储写方法 | ERStorage::delete_in_tx | `Controller::delete_expired_audit_for_interaction` |
| `src/runtime/scheduler.mbt:1381` | S1 存储写方法 | ERStorage::delete_in_tx | `hard_delete_host_in_tx` |
| `src/migration/recompute_executor.mbt:2679` | S1 存储写方法 | ERStorage::delete_relation_in_tx | `write_migration_scalar_value_in_tx` |
| `src/migration/recompute_executor.mbt:4193` | S1 存储写方法 | ERStorage::delete_relation_in_tx | `run_migration_recomputations_in_tx` |
| `src/runtime/business_transaction.mbt:1119` | S1 存储写方法 | ERStorage::delete_relation_in_tx | `BusinessTransactionScope::delete_relation` |
| `src/runtime/compliance.mbt:1837` | S1 存储写方法 | ERStorage::delete_relation_in_tx | `Controller::erase_subject_in_tx` |
| `src/runtime/controller.mbt:5010` | S1 存储写方法 | ERStorage::delete_relation_in_tx | `Controller::delete_relation` |
| `src/runtime/controller.mbt:711` | S1 存储写方法 | ERStorage::delete_relation_in_tx | `ActionWriteContext::delete_relation` |
| `src/runtime/protocol.mbt:750` | S1 存储写方法 | ERStorage::delete_relation_in_tx | `ComputationContext::delete_owned_relation` |
| `src/runtime/scheduler.mbt:1357` | S1 存储写方法 | ERStorage::delete_relation_in_tx | `hard_delete_host_in_tx` |
| `src/runtime/row_insert.mbt:157` | S1 存储写方法 | ERStorage::ensure_record_by_key_in_tx | `ensure_entity_row_by_key_in_tx` |
| `src/runtime/controller.mbt:3685` | S1 存储写方法 | ERStorage::finish_dispatch_idempotency_in_tx | `Controller::execute_dispatch_attempt_in_tx_inner` |
| `src/runtime/controller.mbt:4450` | S1 存储写方法 | ERStorage::finish_dispatch_idempotency_in_tx | `Controller::dispatch_event_source_with_post_commit_depth` |
| `src/runtime/idempotency.mbt:1059` | S1 存储写方法 | ERStorage::finish_dispatch_idempotency_in_tx | `Controller::finish_idempotency_in_tx` |
| `src/runtime/protocol.mbt:545` | S1 存储写方法 | ERStorage::lock_global_key_in_tx | `ComputationContext::lock_internal_state` |
| `src/async_computations/external_process.mbt:1870` | S1 存储写方法 | ERStorage::set_global_value_in_tx | `settle_external_process_impl` |
| `src/async_computations/scheduled_trigger.mbt:4504` | S1 存储写方法 | ERStorage::set_global_value_in_tx | `ScheduledTriggerEngine::execute_external_process_timeout_trigger` |
| `src/migration/recompute_executor.mbt:2630` | S1 存储写方法 | ERStorage::set_global_value_in_tx | `write_migration_scalar_value_in_tx` |
| `src/migration/recompute_executor.mbt:4927` | S1 存储写方法 | ERStorage::set_global_value_in_tx | `seed_scoped_sequences_in_tx` |
| `src/migration/state_machine_migration.mbt:52` | S1 存储写方法 | ERStorage::set_global_value_in_tx | `write_persisted_sm_state_in_tx` |
| `src/runtime/protocol.mbt:559` | S1 存储写方法 | ERStorage::set_global_value_in_tx | `ComputationContext::set_internal_state` |
| `src/runtime/protocol.mbt:607` | S1 存储写方法 | ERStorage::set_global_value_in_tx | `ComputationContext::set_owned_global_value` |
| `src/runtime/scheduler.mbt:1575` | S1 存储写方法 | ERStorage::set_global_value_in_tx | `apply_computation_output` |
| `src/migration/recompute_executor.mbt:213` | S1 存储写方法 | ERStorage::update_in_tx | `apply_fact_backfill_row_in_tx` |
| `src/migration/recompute_executor.mbt:2741` | S1 存储写方法 | ERStorage::update_in_tx | `write_migration_scalar_value_in_tx` |
| `src/migration/recompute_executor.mbt:2791` | S1 存储写方法 | ERStorage::update_in_tx | `apply_migration_computation_output_in_tx` |
| `src/migration/recompute_executor.mbt:2844` | S1 存储写方法 | ERStorage::update_in_tx | `apply_migration_computation_output_in_tx` |
| `src/migration/recompute_executor.mbt:3513` | S1 存储写方法 | ERStorage::update_in_tx | `apply_event_rebuild_properties_row_in_tx` |
| `src/migration/state_machine_migration.mbt:491` | S1 存储写方法 | ERStorage::update_in_tx | `apply_rsm_state_graph_mapping_in_tx` |
| `src/runtime/business_transaction.mbt:856` | S1 存储写方法 | ERStorage::update_in_tx | `BusinessTransactionScope::update_fact` |
| `src/runtime/compliance.mbt:2095` | S1 存储写方法 | ERStorage::update_in_tx | `Controller::erase_subject_in_tx` |
| `src/runtime/controller.mbt:3594` | S1 存储写方法 | ERStorage::update_in_tx | `Controller::execute_dispatch_attempt_in_tx_inner` |
| `src/runtime/controller.mbt:4780` | S1 存储写方法 | ERStorage::update_in_tx | `Controller::update_fact` |
| `src/runtime/controller.mbt:601` | S1 存储写方法 | ERStorage::update_in_tx | `ActionWriteContext::update_fact` |
| `src/runtime/protocol.mbt:644` | S1 存储写方法 | ERStorage::update_in_tx | `ComputationContext::update_owned_entity` |
| `src/runtime/protocol.mbt:831` | S1 存储写方法 | ERStorage::update_in_tx | `ComputationContext::update_owned_property` |
| `src/runtime/protocol.mbt:957` | S1 存储写方法 | ERStorage::update_in_tx | `ComputationContext::advance_external_process_fence` |
| `src/runtime/scheduler.mbt:1490` | S1 存储写方法 | ERStorage::update_in_tx | `apply_record_patch_in_tx` |
| `src/runtime/scheduler.mbt:1653` | S1 存储写方法 | ERStorage::update_in_tx | `apply_computation_output` |
| `src/migration/recompute_executor.mbt:203` | S1 存储写方法 | ERStorage::update_relation_by_id_in_tx | `apply_fact_backfill_row_in_tx` |
| `src/migration/recompute_executor.mbt:2720` | S1 存储写方法 | ERStorage::update_relation_by_id_in_tx | `write_migration_scalar_value_in_tx` |
| `src/migration/recompute_executor.mbt:2785` | S1 存储写方法 | ERStorage::update_relation_by_id_in_tx | `apply_migration_computation_output_in_tx` |
| `src/migration/recompute_executor.mbt:2838` | S1 存储写方法 | ERStorage::update_relation_by_id_in_tx | `apply_migration_computation_output_in_tx` |
| `src/migration/recompute_executor.mbt:3507` | S1 存储写方法 | ERStorage::update_relation_by_id_in_tx | `apply_event_rebuild_properties_row_in_tx` |
| `src/migration/state_machine_migration.mbt:485` | S1 存储写方法 | ERStorage::update_relation_by_id_in_tx | `apply_rsm_state_graph_mapping_in_tx` |
| `src/runtime/business_transaction.mbt:1059` | S1 存储写方法 | ERStorage::update_relation_by_id_in_tx | `BusinessTransactionScope::update_relation` |
| `src/runtime/compliance.mbt:1887` | S1 存储写方法 | ERStorage::update_relation_by_id_in_tx | `Controller::erase_subject_in_tx` |
| `src/runtime/controller.mbt:4950` | S1 存储写方法 | ERStorage::update_relation_by_id_in_tx | `Controller::update_relation` |
| `src/runtime/controller.mbt:692` | S1 存储写方法 | ERStorage::update_relation_by_id_in_tx | `ActionWriteContext::update_relation` |
| `src/runtime/protocol.mbt:728` | S1 存储写方法 | ERStorage::update_relation_by_id_in_tx | `ComputationContext::update_owned_relation_by_id` |
| `src/runtime/protocol.mbt:821` | S1 存储写方法 | ERStorage::update_relation_by_id_in_tx | `ComputationContext::update_owned_property` |
| `src/runtime/scheduler.mbt:1455` | S1 存储写方法 | ERStorage::update_relation_by_id_in_tx | `apply_record_patch_in_tx` |
| `src/runtime/scheduler.mbt:1628` | S1 存储写方法 | ERStorage::update_relation_by_id_in_tx | `apply_computation_output` |
| `src/runtime/row_insert.mbt:131` | S1 存储写方法 | ERStorage::upsert_by_key_in_tx | `upsert_entity_row_by_key_in_tx` |
| `src/runtime/protocol.mbt:785` | S2 助手 | ensure_entity_row_by_key_in_tx | `ComputationContext::ensure_group_host_by_key` |
| `src/runtime/audit.mbt:184` | S2 助手 | insert_entity_row_in_tx | `TransactionalAuditContext::create_fact` |
| `src/runtime/business_transaction.mbt:1445` | S2 助手 | insert_entity_row_in_tx | `StorageTransactionScope::create_fact` |
| `src/runtime/business_transaction.mbt:701` | S2 助手 | insert_entity_row_in_tx | `BusinessTransactionScope::create_fact` |
| `src/runtime/controller.mbt:3355` | S2 助手 | insert_entity_row_in_tx | `Controller::execute_dispatch_attempt_in_tx_inner` |
| `src/runtime/controller.mbt:4365` | S2 助手 | insert_entity_row_in_tx | `Controller::dispatch_event_source_with_post_commit_depth` |
| `src/runtime/controller.mbt:4610` | S2 助手 | insert_entity_row_in_tx | `Controller::create_fact` |
| `src/runtime/controller.mbt:519` | S2 助手 | insert_entity_row_in_tx | `ActionWriteContext::create_fact` |
| `src/runtime/protocol.mbt:622` | S2 助手 | insert_entity_row_in_tx | `ComputationContext::create_owned_entity` |
| `src/runtime/audit.mbt:218` | S2 助手 | insert_entity_rows_in_tx | `TransactionalAuditContext::create_facts_batch` |
| `src/runtime/business_transaction.mbt:1478` | S2 助手 | insert_entity_rows_in_tx | `StorageTransactionScope::create_facts_batch` |
| `src/runtime/business_transaction.mbt:775` | S2 助手 | insert_entity_rows_in_tx | `BusinessTransactionScope::create_facts_batch` |
| `src/runtime/controller.mbt:4675` | S2 助手 | insert_entity_rows_in_tx | `Controller::create_facts_batch` |
| `src/runtime/controller.mbt:4695` | S2 助手 | insert_entity_rows_in_tx | `Controller::create_facts_batch` |
| `src/runtime/controller.mbt:554` | S2 助手 | insert_entity_rows_in_tx | `ActionWriteContext::create_facts_batch` |
| `src/runtime/business_transaction.mbt:992` | S2 助手 | insert_relation_link_in_tx | `BusinessTransactionScope::create_relation` |
| `src/runtime/controller.mbt:4885` | S2 助手 | insert_relation_link_in_tx | `Controller::create_relation` |
| `src/runtime/controller.mbt:663` | S2 助手 | insert_relation_link_in_tx | `ActionWriteContext::create_relation` |
| `src/runtime/protocol.mbt:705` | S2 助手 | insert_relation_link_in_tx | `ComputationContext::create_owned_relation` |
| `src/runtime/protocol.mbt:667` | S2 助手 | upsert_entity_row_by_key_in_tx | `ComputationContext::upsert_owned_entity_by_key` |
| `src/async_computations/ddl.mbt:171` | S3 | 汇点 | `setup_async_task_table` |
| `src/async_computations/ddl.mbt:192` | S3 | 汇点 | `setup_async_task_table` |
| `src/async_computations/ddl.mbt:213` | S3 | 汇点 | `setup_async_task_table` |
| `src/async_computations/ddl.mbt:237` | S3 | 汇点 | `setup_async_task_table` |
| `src/async_computations/engine.mbt:139` | S3 | 汇点 | `invalidate_unapplied_in_tx` |
| `src/async_computations/engine.mbt:150` | S3 | 汇点 | `invalidate_unapplied_in_tx` |
| `src/async_computations/engine.mbt:184` | S3 | 汇点 | `insert_pending_task_in_tx` |
| `src/async_computations/engine.mbt:311` | S3 | 汇点 | `detach_host_tasks_on_delete_in_tx` |
| `src/async_computations/engine.mbt:322` | S3 | 汇点 | `detach_host_tasks_on_delete_in_tx` |
| `src/async_computations/engine.mbt:335` | S3 | 汇点 | `detach_host_tasks_on_delete_in_tx` |
| `src/async_computations/engine.mbt:551` | S3 | 汇点 | `AsyncComputationEngine::complete_task_as_worker` |
| `src/async_computations/engine.mbt:602` | S3 | 汇点 | `mark_task_status_in_tx` |
| `src/async_computations/external_process.mbt:953` | S3 | 汇点 | `cancel_pending_external_process_timeouts_in_tx` |
| `src/async_computations/managed_effects_ddl.mbt:300` | S3 | 汇点 | `execute_managed_ddl` |
| `src/async_computations/outbox.mbt:1904` | S3 | 汇点 | `insert_outbox_entry_in_tx` |
| `src/async_computations/outbox.mbt:2548` | S3 | 汇点 | `impl @runtime.PiiErasureHook for OutboxEngine :: on_erase_subject` |
| `src/async_computations/outbox.mbt:2583` | S3 | 汇点 | `impl @runtime.PiiErasureHook for OutboxEngine :: on_erase_subject` |
| `src/async_computations/outbox.mbt:3151` | S3 | 汇点 | `OutboxEngine::ack_outbox` |
| `src/async_computations/outbox.mbt:3469` | S3 | 汇点 | `OutboxEngine::fail_outbox` |
| `src/async_computations/outbox.mbt:3530` | S3 | 汇点 | `OutboxEngine::fail_outbox` |
| `src/async_computations/outbox.mbt:3613` | S3 | 汇点 | `OutboxEngine::reclaim_expired_leases` |
| `src/async_computations/outbox.mbt:3699` | S3 | 汇点 | `OutboxEngine::replay_dead_letter` |
| `src/async_computations/outbox.mbt:3771` | S3 | 汇点 | `OutboxEngine::cleanup_terminal_entries` |
| `src/async_computations/scheduled_trigger.mbt:501` | S3 | 汇点 | `upsert_scheduled_trigger_in_tx` |
| `src/async_computations/scheduled_trigger.mbt:555` | S3 | 汇点 | `cancel_scheduled_trigger_by_key_in_tx` |
| `src/async_computations/scheduled_trigger.mbt:594` | S3 | 汇点 | `refresh_pending_trigger_payload_in_tx` |
| `src/async_computations/scheduled_trigger.mbt:1828` | S3 | 汇点 | `save_trigger_dispatch_progress` |
| `src/async_computations/scheduled_trigger.mbt:1916` | S3 | 汇点 | `mark_trigger_status_in_tx` |
| `src/async_computations/scheduled_trigger.mbt:2585` | S3 | 汇点 | `ScheduledTriggerEngine::record_trigger_failure` |
| `src/async_computations/scheduled_trigger.mbt:2665` | S3 | 汇点 | `ScheduledTriggerEngine::record_trigger_failure` |
| `src/async_computations/scheduled_trigger.mbt:3189` | S3 | 汇点 | `reschedule_trigger_via_defer_signal` |
| `src/async_computations/scheduled_trigger.mbt:3260` | S3 | 汇点 | `reschedule_trigger_via_defer_signal` |
| `src/async_computations/scheduled_trigger.mbt:4893` | S3 | 汇点 | `ScheduledTriggerEngine::reclaim_expired_leases` |
| `src/async_computations/scheduled_trigger.mbt:4942` | S3 | 汇点 | `ScheduledTriggerEngine::cancel_trigger` |
| `src/async_computations/scheduled_trigger.mbt:5015` | S3 | 汇点 | `ScheduledTriggerEngine::cleanup_terminal_triggers` |
| `src/migration/column_promotion.mbt:1386` | S3 | 汇点 | `execute_sqlite_table_evolution_with_op_log` |
| `src/migration/column_promotion.mbt:1391` | S3 | 汇点 | `execute_sqlite_table_evolution_with_op_log` |
| `src/migration/column_promotion.mbt:1404` | S3 | 汇点 | `execute_sqlite_table_evolution_with_op_log` |
| `src/migration/column_promotion.mbt:1407` | S3 | 汇点 | `execute_sqlite_table_evolution_with_op_log` |
| `src/migration/column_promotion.mbt:1410` | S3 | 汇点 | `execute_sqlite_table_evolution_with_op_log` |
| `src/migration/column_promotion.mbt:1413` | S3 | 汇点 | `execute_sqlite_table_evolution_with_op_log` |
| `src/migration/column_promotion.mbt:1416` | S3 | 汇点 | `execute_sqlite_table_evolution_with_op_log` |
| `src/migration/column_promotion.mbt:1420` | S3 | 汇点 | `execute_sqlite_table_evolution_with_op_log` |
| `src/migration/column_promotion.mbt:1444` | S3 | 汇点 | `execute_sqlite_table_evolution_with_op_log` |
| `src/migration/column_promotion.mbt:1520` | S3 | 汇点 | `apply_postgres_table_evolution_in_tx` |
| `src/migration/column_promotion.mbt:1540` | S3 | 汇点 | `apply_postgres_table_evolution_in_tx` |
| `src/migration/column_promotion.mbt:1565` | S3 | 汇点 | `apply_postgres_table_evolution_in_tx` |
| `src/migration/column_promotion.mbt:1577` | S3 | 汇点 | `apply_postgres_table_evolution_in_tx` |
| `src/migration/column_promotion.mbt:1586` | S3 | 汇点 | `apply_postgres_table_evolution_in_tx` |
| `src/migration/column_promotion.mbt:1626` | S3 | 汇点 | `apply_postgres_table_evolution_in_tx` |
| `src/migration/column_promotion.mbt:1773` | S3 | 汇点 | `apply_table_evolutions_in_tx` |
| `src/migration/column_promotion.mbt:1776` | S3 | 汇点 | `apply_table_evolutions_in_tx` |
| `src/migration/column_promotion.mbt:1779` | S3 | 汇点 | `apply_table_evolutions_in_tx` |
| `src/migration/column_promotion.mbt:1782` | S3 | 汇点 | `apply_table_evolutions_in_tx` |
| `src/migration/column_promotion.mbt:1785` | S3 | 汇点 | `apply_table_evolutions_in_tx` |
| `src/migration/column_promotion.mbt:1789` | S3 | 汇点 | `apply_table_evolutions_in_tx` |
| `src/migration/ddl_executor.mbt:1168` | S3 | 汇点 | `apply_pre_recompute_ddl_with_op_log` |
| `src/migration/ddl_executor.mbt:1527` | S3 | 汇点 | `apply_pre_recompute_ddl_in_tx` |
| `src/migration/ddl_executor.mbt:1551` | S3 | 汇点 | `apply_pre_recompute_constraint_cleanup_in_tx` |
| `src/migration/ddl_executor.mbt:1566` | S3 | 汇点 | `apply_pre_recompute_constraint_cleanup_in_tx` |
| `src/migration/ddl_executor.mbt:1617` | S3 | 汇点 | `ensure_entity_identity_index_for_entity_in_tx` |
| `src/migration/ddl_executor.mbt:1649` | S3 | 汇点 | `ensure_entity_identity_indexes_in_tx` |
| `src/migration/ddl_executor.mbt:1718` | S3 | 汇点 | `assert_and_drop_empty_fact_tables_in_tx` |
| `src/migration/ddl_executor.mbt:1769` | S3 | 汇点 | `reconcile_post_recompute_constraints_in_tx` |
| `src/migration/ddl_executor.mbt:1779` | S3 | 汇点 | `reconcile_post_recompute_constraints_in_tx` |
| `src/migration/ddl_executor.mbt:1791` | S3 | 汇点 | `reconcile_post_recompute_constraints_in_tx` |
| `src/migration/ddl_executor.mbt:1811` | S3 | 汇点 | `reconcile_post_recompute_constraints_in_tx` |
| `src/migration/ddl_executor.mbt:1825` | S3 | 汇点 | `reconcile_post_recompute_constraints_in_tx` |
| `src/migration/ddl_executor.mbt:1867` | S3 | 汇点 | `reconcile_post_recompute_constraints_in_tx` |
| `src/migration/ddl_executor.mbt:1960` | S3 | 汇点 | `reconcile_post_recompute_managed_indexes_in_tx` |
| `src/migration/ddl_executor.mbt:1968` | S3 | 汇点 | `reconcile_post_recompute_managed_indexes_in_tx` |
| `src/migration/ddl_executor.mbt:1978` | S3 | 汇点 | `reconcile_post_recompute_managed_indexes_in_tx` |
| `src/migration/ddl_executor.mbt:1994` | S3 | 汇点 | `reconcile_post_recompute_managed_indexes_in_tx` |
| `src/migration/destructive_audit.mbt:480` | S3 | 汇点 | `simulate_cascade_deletion_scope_inner` |
| `src/migration/destructive_audit.mbt:487` | S3 | 汇点 | `simulate_cascade_deletion_scope_inner` |
| `src/migration/destructive_audit.mbt:556` | S3 | 汇点 | `simulate_cascade_deletion_scope_inner` |
| `src/migration/destructive_audit.mbt:573` | S3 | 汇点 | `simulate_cascade_deletion_scope_inner` |
| `src/migration/fault_injector.mbt:508` | S3 | 汇点 | `impl @driver.TransactionConn for FaultInjectingTxConn :: execute` |
| `src/migration/fault_injector.mbt:572` | S3 | 汇点 | `impl @driver.DatabaseDriver for FaultInjectingDriver :: execute` |
| `src/migration/fault_injector.mbt:575` | S3 | 汇点 | `impl @driver.DatabaseDriver for FaultInjectingDriver :: execute` |
| `src/migration/lock.mbt:276` | S3 | 汇点 | `acquire_migration_lock` |
| `src/migration/lock.mbt:332` | S3 | 汇点 | `acquire_migration_lock` |
| `src/migration/lock.mbt:431` | S3 | 汇点 | `MigrationLockGuard::heartbeat` |
| `src/migration/lock.mbt:483` | S3 | 汇点 | `MigrationLockGuard::release` |
| `src/migration/manifest.mbt:4450` | S3 | 汇点 | `ensure_migration_manifest_table` |
| `src/migration/manifest.mbt:4461` | S3 | 汇点 | `ensure_migration_manifest_table_in_tx` |
| `src/migration/manifest.mbt:4524` | S3 | 汇点 | `save_migration_manifest` |
| `src/migration/manifest.mbt:4545` | S3 | 汇点 | `save_migration_manifest_in_tx` |
| `src/migration/recompute_executor.mbt:1651` | S3 | 汇点 | `invalidate_async_task_table_by_name_in_tx` |
| `src/migration/recompute_executor.mbt:1773` | S3 | 汇点 | `clear_computation_internal_cache_in_tx` |
| `src/migration/recompute_executor.mbt:1785` | S3 | 汇点 | `clear_computation_internal_cache_in_tx` |
| `src/migration/run_state.mbt:299` | S3 | 汇点 | `ensure_migration_control_tables` |
| `src/migration/run_state.mbt:310` | S3 | 汇点 | `ensure_migration_control_tables` |
| `src/migration/run_state.mbt:314` | S3 | 汇点 | `ensure_migration_control_tables` |
| `src/migration/run_state.mbt:642` | S3 | 汇点 | `mark_migration_op_complete` |
| `src/migration/run_state.mbt:660` | S3 | 汇点 | `mark_migration_op_complete_in_tx` |
| `src/migration/run_state.mbt:780` | S3 | 汇点 | `begin_or_resume_migration_run` |
| `src/migration/run_state.mbt:833` | S3 | 汇点 | `begin_or_resume_migration_run` |
| `src/migration/run_state.mbt:913` | S3 | 汇点 | `update_migration_run_phase` |
| `src/migration/run_state.mbt:955` | S3 | 汇点 | `update_migration_run_phase_in_tx` |
| `src/migration/run_state.mbt:993` | S3 | 汇点 | `update_migration_run_checkpoint_in_tx` |
| `src/migration/run_state.mbt:1038` | S3 | 汇点 | `finish_migration_run` |
| `src/migration/run_state.mbt:1070` | S3 | 汇点 | `finish_migration_run` |
| `src/migration/run_state.mbt:1131` | S3 | 汇点 | `discard_unfinished_migration_run` |
| `src/migration/run_state.mbt:1141` | S3 | 汇点 | `discard_unfinished_migration_run` |
| `src/migration/set_backfill.mbt:1006` | S3 | 汇点 | `try_backfill_fact_property_set_sql_in_tx` |
| `src/migration/set_backfill.mbt:1960` | S3 | 汇点 | `try_recompute_lookup_set_sql_in_tx` |
| `src/migration/set_backfill.mbt:2689` | S3 | 汇点 | `try_recompute_abelian_agg_set_sql_in_tx` |
| `src/migration/set_backfill.mbt:2694` | S3 | 汇点 | `try_recompute_abelian_agg_set_sql_in_tx` |
| `src/migration/set_backfill.mbt:2697` | S3 | 汇点 | `try_recompute_abelian_agg_set_sql_in_tx` |
| `src/migration/set_backfill.mbt:2979` | S3 | 汇点 | `try_recompute_extremum_set_sql_in_tx` |
| `src/migration/setup_acceptance.mbt:1096` | S3 | 汇点 | `ensure_v2_port_system_tables` |
| `src/migration/setup_acceptance.mbt:1103` | S3 | 汇点 | `ensure_v2_port_system_tables` |
| `src/async_computations/engine.mbt:216` | S4 | 汇点（DML … RETURNING） | `insert_pending_task_in_tx` |
| `src/async_computations/engine.mbt:265` | S4 | 汇点（DML … RETURNING） | `insert_pending_task_in_tx` |
| `src/async_computations/engine.mbt:482` | S4 | 非汇点（读） | `AsyncComputationEngine::list_tasks` |
| `src/async_computations/engine.mbt:513` | S4 | 非汇点（读） | `AsyncComputationEngine::find_task` |
| `src/async_computations/engine.mbt:655` | S4 | 非汇点（读） | `AsyncComputationEngine::handle_async_return` |
| `src/async_computations/engine.mbt:687` | S4 | 非汇点（读） | `AsyncComputationEngine::handle_async_return` |
| `src/async_computations/engine.mbt:701` | S4 | 非汇点（读） | `AsyncComputationEngine::handle_async_return` |
| `src/async_computations/engine.mbt:785` | S4 | 非汇点（读） | `AsyncComputationEngine::handle_async_return` |
| `src/async_computations/engine.mbt:965` | S4 | 非汇点（读） | `cleanup_single_task_table_in_tx` |
| `src/async_computations/engine.mbt:1039` | S4 | 非汇点（读） | `cleanup_single_task_table_in_tx` |
| `src/async_computations/engine.mbt:1069` | S4 | 汇点（DML … RETURNING） | `cleanup_single_task_table_in_tx` |
| `src/async_computations/engine.mbt:1087` | S4 | 汇点（DML … RETURNING） | `cleanup_single_task_table_in_tx` |
| `src/async_computations/outbox.mbt:1211` | S4 | 非汇点（读） | `resolve_subject_id_along_path_in_tx` |
| `src/async_computations/outbox.mbt:2444` | S4 | 非汇点（读） | `impl @runtime.PiiErasureHook for OutboxEngine :: on_erase_subject` |
| `src/async_computations/outbox.mbt:2823` | S4 | 汇点（DML … RETURNING） | `OutboxEngine::claim_outbox_batch_in_tx` |
| `src/async_computations/outbox.mbt:2975` | S4 | 汇点（DML … RETURNING） | `OutboxEngine::claim_outbox_batch_in_tx` |
| `src/async_computations/outbox.mbt:3262` | S4 | 非汇点（读） | `collect_target_record_secrets_in_tx` |
| `src/async_computations/outbox.mbt:3360` | S4 | 非汇点（读） | `OutboxEngine::fail_outbox` |
| `src/async_computations/outbox.mbt:3794` | S4 | 非汇点（读） | `OutboxEngine::find_entry` |
| `src/async_computations/outbox.mbt:3849` | S4 | 非汇点（读） | `OutboxEngine::list_entries` |
| `src/async_computations/scheduled_trigger.mbt:868` | S4 | 非汇点（读） | `lookup_trigger_status_by_key_in_tx` |
| `src/async_computations/scheduled_trigger.mbt:1324` | S4 | 非汇点（读） | `impl @runtime.RuntimeHook for ScheduledTriggerEngine :: before_commit` |
| `src/async_computations/scheduled_trigger.mbt:1498` | S4 | 汇点（DML … RETURNING） | `claim_due_triggers_in_tx` |
| `src/async_computations/scheduled_trigger.mbt:1549` | S4 | 非汇点（读） | `claim_due_triggers_in_tx` |
| `src/async_computations/scheduled_trigger.mbt:1606` | S4 | 汇点（DML … RETURNING） | `claim_due_triggers_in_tx` |
| `src/async_computations/scheduled_trigger.mbt:1661` | S4 | 非汇点（读） | `verify_trigger_lease_and_progress_in_tx` |
| `src/async_computations/scheduled_trigger.mbt:1733` | S4 | 非汇点（读） | `load_leased_trigger_progress` |
| `src/async_computations/scheduled_trigger.mbt:3208` | S4 | 非汇点（读） | `reschedule_trigger_via_defer_signal` |
| `src/async_computations/scheduled_trigger.mbt:3304` | S4 | 非汇点（读） | `confirm_trigger_rescheduled_pending` |
| `src/async_computations/scheduled_trigger.mbt:3621` | S4 | 非汇点（读） | `ScheduledTriggerEngine::execute_spec_trigger_with_dispatch` |
| `src/async_computations/scheduled_trigger.mbt:4742` | S4 | 非汇点（读） | `ScheduledTriggerEngine::find_trigger` |
| `src/async_computations/scheduled_trigger.mbt:4773` | S4 | 非汇点（读） | `ScheduledTriggerEngine::find_trigger_by_key` |
| `src/async_computations/scheduled_trigger.mbt:4845` | S4 | 非汇点（读） | `ScheduledTriggerEngine::list_triggers` |
| `src/migration/catalog.mbt:345` | S4 | 非汇点（读） | `resolve_pg_regtype` |
| `src/migration/catalog.mbt:840` | S4 | 非汇点（读） | `introspect_database_catalog` |
| `src/migration/catalog.mbt:850` | S4 | 非汇点（读） | `introspect_database_catalog_in_tx` |
| `src/migration/column_promotion.mbt:1372` | S4 | 非汇点（读） | `execute_sqlite_table_evolution_with_op_log` |
| `src/migration/column_promotion.mbt:1424` | S4 | 非汇点（读） | `execute_sqlite_table_evolution_with_op_log` |
| `src/migration/column_promotion.mbt:1468` | S4 | 非汇点（读） | `apply_postgres_table_evolution_in_tx` |
| `src/migration/column_promotion.mbt:1763` | S4 | 非汇点（读） | `apply_table_evolutions_in_tx` |
| `src/migration/ddl_executor.mbt:1692` | S4 | 非汇点（读） | `assert_and_drop_empty_fact_tables_in_tx` |
| `src/migration/diff.mbt:3543` | S4 | 非汇点（读） | `query_table_row_count` |
| `src/migration/diff.mbt:3565` | S4 | 非汇点（读） | `query_table_non_null_count` |
| `src/migration/diff.mbt:3591` | S4 | 非汇点（读） | `query_table_row_ids` |
| `src/migration/diff.mbt:3670` | S4 | 非汇点（读） | `query_table_any_non_null_count` |
| `src/migration/fault_injector.mbt:496` | S4 | 汇点（转发调用方的 SQL） | `impl @driver.TransactionConn for FaultInjectingTxConn :: query` |
| `src/migration/fault_injector.mbt:556` | S4 | 汇点（转发调用方的 SQL） | `impl @driver.DatabaseDriver for FaultInjectingDriver :: query` |
| `src/migration/fault_injector.mbt:559` | S4 | 汇点（转发调用方的 SQL） | `impl @driver.DatabaseDriver for FaultInjectingDriver :: query` |
| `src/migration/keyset_batch.mbt:204` | S4 | 非汇点（读） | `fetch_relation_keyset_batch_in_tx` |
| `src/migration/lock.mbt:119` | S4 | 非汇点（读） | `load_migration_lock_lease` |
| `src/migration/lock.mbt:144` | S4 | 非汇点（读） | `query_sqlite_lock_holder` |
| `src/migration/manifest.mbt:4628` | S4 | 非汇点（读） | `load_migration_manifest` |
| `src/migration/recompute_executor.mbt:1127` | S4 | 非汇点（读） | `query_record_count_in_tx` |
| `src/migration/recompute_executor.mbt:1229` | S4 | 非汇点（读） | `query_host_and_non_null_counts_in_tx` |
| `src/migration/recompute_executor.mbt:1962` | S4 | 非汇点（读） | `validate_takeover_preserve_check_constraints_in_tx` |
| `src/migration/recompute_executor.mbt:2101` | S4 | 非汇点（读） | `validate_takeover_preserve_checks_before_phase1` |
| `src/migration/recompute_executor.mbt:2210` | S4 | 非汇点（读） | `validate_and_sync_takeover_preserve_existing_in_tx` |
| `src/migration/run_state.mbt:484` | S4 | 非汇点（读） | `load_latest_migration_run` |
| `src/migration/run_state.mbt:519` | S4 | 非汇点（读） | `load_unfinished_migration_run` |
| `src/migration/run_state.mbt:551` | S4 | 非汇点（读） | `list_migration_runs` |
| `src/migration/run_state.mbt:607` | S4 | 非汇点（读） | `is_migration_op_complete` |
| `src/migration/run_state.mbt:624` | S4 | 非汇点（读） | `is_migration_op_complete_in_tx` |
| `src/migration/run_state.mbt:704` | S4 | 非汇点（读） | `next_monotonic_run_timestamp` |
| `src/migration/run_state.mbt:899` | S4 | 非汇点（读） | `update_migration_run_phase` |
| `src/migration/run_state.mbt:941` | S4 | 非汇点（读） | `update_migration_run_phase_in_tx` |
| `src/migration/run_state.mbt:1108` | S4 | 非汇点（读） | `discard_unfinished_migration_run` |
| `src/migration/set_backfill.mbt:1475` | S4 | 非汇点（读） | `sqlite_col_scale_fits_int64_in_tx` |
| `src/migration/set_backfill.mbt:1529` | S4 | 非汇点（读） | `sqlite_join_table_row_count_in_tx` |
| `src/migration/set_backfill.mbt:1570` | S4 | 非汇点（读） | `sqlite_sum_fits_int64_in_tx` |
| `src/migration/set_backfill.mbt:1643` | S4 | 非汇点（读） | `sqlite_weighted_sum_fits_int64_in_tx` |

### A.2 storage 包之内（83 条 = execute 30 + query 53）

| 位置 | 调用 | 判定 | 所在声明 |
|---|---|---|---|
| `src/storage/atomic.mbt:272` | execute | DML | `ERStorage::atomic_increment_in_tx` |
| `src/storage/atomic.mbt:343` | execute | DML | `ERStorage::atomic_increment_in_tx` |
| `src/storage/atomic.mbt:506` | execute | DML | `ERStorage::atomic_compare_and_set_in_tx` |
| `src/storage/er_storage.mbt:559` | execute | DDL | `ERStorage::setup` |
| `src/storage/er_storage.mbt:569` | execute | DDL | `ERStorage::setup` |
| `src/storage/er_storage.mbt:581` | execute | DDL | `ERStorage::setup` |
| `src/storage/er_storage.mbt:596` | execute | DDL | `ERStorage::setup` |
| `src/storage/er_storage.mbt:612` | execute | DDL（CREATE SEQUENCE） | `ERStorage::setup` |
| `src/storage/er_storage.mbt:868` | execute | DML | `ERStorage::create_in_tx_with_ledger` |
| `src/storage/er_storage.mbt:929` | execute | DML | `ERStorage::create_in_tx_with_ledger` |
| `src/storage/er_storage.mbt:1274` | execute | DML | `ERStorage::create_batch_in_tx_with_ledger` |
| `src/storage/er_storage.mbt:2534` | execute | 会话设置（hnsw 迭代扫描） | `ERStorage::find_in_tx` |
| `src/storage/er_storage.mbt:3117` | execute | DML | `ERStorage::update_in_tx_with_ledger` |
| `src/storage/er_storage.mbt:3720` | execute | DML | `ERStorage::delete_in_tx_with_ledger` |
| `src/storage/er_storage.mbt:3884` | execute | DML | `ERStorage::delete_in_tx_with_ledger` |
| `src/storage/er_storage.mbt:4005` | execute | DML | `ERStorage::delete_in_tx_with_ledger` |
| `src/storage/er_storage.mbt:4026` | execute | DML | `ERStorage::delete_in_tx_with_ledger` |
| `src/storage/er_storage.mbt:4461` | execute | DML | `ERStorage::create_relation_in_tx_with_ledger` |
| `src/storage/er_storage.mbt:4695` | execute | DML | `ERStorage::delete_relation_in_tx_with_ledger` |
| `src/storage/global_state.mbt:37` | execute | DDL | `setup_real_dictionary_table` |
| `src/storage/global_state.mbt:286` | execute | DML | `ERStorage::lock_global_key_in_tx` |
| `src/storage/global_state.mbt:351` | execute | DML | `ERStorage::set_global_value_in_tx` |
| `src/storage/global_state.mbt:366` | execute | DML | `ERStorage::set_global_value` |
| `src/storage/idempotency.mbt:81` | execute | DDL | `setup_dispatch_idempotency_table` |
| `src/storage/idempotency.mbt:263` | execute | DML | `ERStorage::claim_dispatch_idempotency_in_tx` |
| `src/storage/idempotency.mbt:386` | execute | DML | `ERStorage::finish_dispatch_idempotency_in_tx` |
| `src/storage/idempotency.mbt:532` | execute | DML | `ERStorage::delete_dispatch_idempotency_entries_in_tx` |
| `src/storage/relation_writes.mbt:649` | execute | DML | `ERStorage::update_relation_in_tx_with_ledger` |
| `src/storage/rich_queries.mbt:1621` | execute | 会话设置（hnsw 迭代扫描） | `ERStorage::find_page_in_tx` |
| `src/storage/rich_queries.mbt:1784` | execute | DML | `ERStorage::delete_beyond_cap_window_in_tx` |
| `src/storage/atomic.mbt:228` | query | DML（… RETURNING） | `ERStorage::atomic_increment_in_tx` |
| `src/storage/atomic.mbt:303` | query | DML（… RETURNING） | `ERStorage::atomic_increment_in_tx` |
| `src/storage/atomic.mbt:383` | query | DML（… RETURNING） | `ERStorage::atomic_increment_in_tx` |
| `src/storage/atomic.mbt:480` | query | 读 | `ERStorage::atomic_compare_and_set_in_tx` |
| `src/storage/atomic.mbt:555` | query | DML（… RETURNING） | `ERStorage::atomic_compare_and_set_in_tx` |
| `src/storage/atomic.mbt:576` | query | 读 | `ERStorage::atomic_compare_and_set_in_tx` |
| `src/storage/atomic.mbt:620` | query | DML（… RETURNING） | `ERStorage::atomic_compare_and_set_in_tx` |
| `src/storage/atomic.mbt:667` | query | DML（… RETURNING） | `ERStorage::atomic_compare_and_set_in_tx` |
| `src/storage/concurrency_primitives.mbt:247` | query | DML（… RETURNING） | `ERStorage::compare_and_set_record_in_tx_inner` |
| `src/storage/concurrency_primitives.mbt:387` | query | DML（… RETURNING） | `ERStorage::compare_and_set_record_in_tx_inner` |
| `src/storage/concurrency_primitives.mbt:698` | query | DML（… RETURNING） | `ERStorage::compare_and_set_relation_in_tx_inner` |
| `src/storage/concurrency_primitives.mbt:1060` | query | DML（… RETURNING） | `ERStorage::upsert_by_key_in_tx_inner` |
| `src/storage/concurrency_primitives.mbt:1405` | query | DML（… RETURNING） | `ERStorage::ensure_record_by_key_in_tx_inner` |
| `src/storage/concurrency_primitives.mbt:1725` | query | DML（… RETURNING） | `ERStorage::atomic_delta_in_tx` |
| `src/storage/concurrency_primitives.mbt:1840` | query | DML（… RETURNING） | `ERStorage::atomic_delta_in_tx` |
| `src/storage/equi_join_hydration.mbt:383` | query | 读 | `ERStorage::hydrate_equi_joins_in_tx` |
| `src/storage/equi_join_hydration.mbt:399` | query | 读 | `ERStorage::hydrate_equi_joins` |
| `src/storage/er_storage.mbt:269` | query | 序列 nextval | `ERStorage::allocate_id_in_tx` |
| `src/storage/er_storage.mbt:293` | query | 读 | `ERStorage::allocate_id_in_tx` |
| `src/storage/er_storage.mbt:320` | query | 序列 nextval | `ERStorage::allocate_ids_batch_in_tx` |
| `src/storage/er_storage.mbt:351` | query | 读 | `ERStorage::allocate_ids_batch_in_tx` |
| `src/storage/er_storage.mbt:378` | query | 序列 setval（转发闭包） | `ERStorage::observe_explicit_id_in_tx` |
| `src/storage/er_storage.mbt:617` | query | 读 | `ERStorage::setup` |
| `src/storage/er_storage.mbt:621` | query | 序列 setval（转发闭包） | `ERStorage::setup` |
| `src/storage/er_storage.mbt:629` | query | 读 | `ERStorage::setup` |
| `src/storage/er_storage.mbt:2522` | query | 读 | `ERStorage::find_in_tx` |
| `src/storage/er_storage.mbt:2900` | query | DML（… RETURNING） | `ERStorage::update_in_tx_with_ledger` |
| `src/storage/er_storage.mbt:3084` | query | DML（… RETURNING） | `ERStorage::update_in_tx_with_ledger` |
| `src/storage/er_storage.mbt:3325` | query | 读 | `ERStorage::delete_in_tx_with_ledger` |
| `src/storage/er_storage.mbt:3344` | query | 读 | `ERStorage::delete_in_tx_with_ledger` |
| `src/storage/er_storage.mbt:3646` | query | 读 | `ERStorage::delete_in_tx_with_ledger` |
| `src/storage/er_storage.mbt:3775` | query | 读 | `ERStorage::delete_in_tx_with_ledger` |
| `src/storage/er_storage.mbt:3966` | query | DML（… RETURNING） | `ERStorage::delete_in_tx_with_ledger` |
| `src/storage/er_storage.mbt:5080` | query | 读 | `ERStorage::find_relations_in_tx` |
| `src/storage/er_storage.mbt:5097` | query | 读 | `ERStorage::find_relations` |
| `src/storage/er_storage.mbt:5137` | query | 读 | `ERStorage::find` |
| `src/storage/filtered_views.mbt:427` | query | 读 | `ERStorage::check_entity_ids_match_view_in_tx` |
| `src/storage/global_state.mbt:290` | query | 读 | `ERStorage::lock_global_key_in_tx` |
| `src/storage/global_state.mbt:312` | query | 读 | `ERStorage::get_global_value_in_tx` |
| `src/storage/global_state.mbt:331` | query | 读 | `ERStorage::get_global_value` |
| `src/storage/idempotency.mbt:202` | query | 读 | `ERStorage::load_dispatch_idempotency_in_tx` |
| `src/storage/idempotency.mbt:303` | query | 读 | `ERStorage::claim_dispatch_idempotency_in_tx` |
| `src/storage/idempotency.mbt:476` | query | 读 | `ERStorage::find_dispatch_idempotency_candidates_in_tx` |
| `src/storage/relation_writes.mbt:168` | query | 读 | `ERStorage::find_relation_by_id_in_tx` |
| `src/storage/relation_writes.mbt:397` | query | 读 | `ERStorage::find_relation_by_id` |
| `src/storage/relation_writes.mbt:534` | query | 读 | `ERStorage::update_relation_in_tx_with_ledger` |
| `src/storage/rich_queries.mbt:243` | query | 读 | `ERStorage::count_in_tx` |
| `src/storage/rich_queries.mbt:258` | query | 读 | `ERStorage::count` |
| `src/storage/rich_queries.mbt:904` | query | 读 | `ERStorage::aggregate_in_tx` |
| `src/storage/rich_queries.mbt:919` | query | 读 | `ERStorage::aggregate` |
| `src/storage/rich_queries.mbt:1610` | query | 读 | `ERStorage::find_page_in_tx` |
| `src/storage/rich_queries.mbt:1667` | query | 读 | `ERStorage::find_page` |
| `src/storage/sql_compiler.mbt:3391` | query | 读 | `ERStorage::checked_query_tx` |

### A.3 大对象存储汇点 S5（13 条原始输出 = 汇点 6 + 非汇点 7）

第 1 节 (ix)-1 的命令的每一行。判定读该处的接收者：汇点的接收者都是经 `ensure_blob_store()` 或 `blob_store()` 取得的 `&ExternalBlobStore`。

| 位置 | 类别 | 判定 | 所在声明 |
|---|---|---|---|
| `src/driver/pg_js.mbt:88` | S5 | 非汇点（JS 源码字符串里的 `Set.delete`） | `extern "js"` |
| `src/runtime/admission_snapshot.mbt:18` | S5 | 非汇点（同名函数的定义行） | `AdmissionSnapshotView::put` |
| `src/runtime/admission_snapshot.mbt:819` | S5 | 非汇点（接收者是 `AdmissionSnapshotView`，内存快照） | `acquire_admission_snapshot` |
| `src/runtime/admission_snapshot.mbt:853` | S5 | 非汇点（接收者是 `AdmissionSnapshotView`，内存快照） | `acquire_admission_snapshot` |
| `src/runtime/admission_snapshot.mbt:891` | S5 | 非汇点（接收者是 `AdmissionSnapshotView`，内存快照） | `acquire_admission_snapshot` |
| `src/runtime/compliance.mbt:1285` | S5 | 汇点（`ExternalBlobStore::delete`） | `Controller::reclaim_committed_external_blobs` |
| `src/runtime/controller.mbt:2864` | S5 | 汇点（`ExternalBlobStore::put`） | `Controller::serialize_interaction_payload_json` |
| `src/runtime/controller.mbt:2876` | S5 | 汇点（`ExternalBlobStore::put`） | `Controller::serialize_interaction_payload_json` |
| `src/runtime/controller.mbt:2888` | S5 | 汇点（`ExternalBlobStore::put`） | `Controller::serialize_interaction_payload_json` |
| `src/runtime/protocol.mbt:1561` | S5 | 非汇点（同名函数的定义行） | `PiiErasureMode::delete` |
| `src/storage/blob_store.mbt:530` | S5 | 汇点（`ExternalBlobStore::put`） | `ERStorage::offload_external_blob_fields` |
| `src/storage/blob_store.mbt:553` | S5 | 汇点（`ExternalBlobStore::put`） | `ERStorage::offload_external_blob_fields` |
| `src/storage/er_storage.mbt:5258` | S5 | 非汇点（同名函数的定义行） | `ERStorage::delete` |

## 附录 B. 两路对照的明细

(ii) 的 107 行中，19 行是根门面对他包同名符号的重导出，并入原行；其余 88 行：2 行同时在 3.1（B∩A，标在该行「交出句柄」处），86 行不在 3.1（B\A，补成 3.2 的行）。
3.1 的 168 行中 166 行不在 (ii)（A\B）：签名不交出句柄、经汇点追踪到达写汇点，留在 3.1。

B∩A：`AsyncComputationEngine::cleanup_async_tasks`→TR-014；`Controller::run_in_business_transaction`→TR-111


## 附录 C. S5 闭包里成行的声明

第 1 节 (ix)-3 的闭包（`$D/s5-edges.tsv`）里公开声明与 impl 方法共 121 个，每个的位置都已是第 3 节某一行的位置；另有根门面 `pub using` 1 个（`src/facade.mbt:428`），按 (i) 的规则不另成行。本附录只列对应关系，不改这些行的任何一栏。

| 位置 | 声明 | 行 |
|---|---|---|
| `src/facade.mbt:699` | `ManagedRuntime::setup` | TR-001 |
| `src/facade.mbt:714` | `ManagedRuntime::create_fact` | TR-002 |
| `src/facade.mbt:726` | `ManagedRuntime::create_facts_batch` | TR-003 |
| `src/facade.mbt:976` | `ManagedRuntime::dispatch` | TR-004 |
| `src/facade.mbt:988` | `ManagedRuntime::dispatch_internal` | TR-005 |
| `src/facade.mbt:1032` | `ManagedRuntime::drain_due_triggers` | TR-006 |
| `src/async_computations/engine.mbt:624` | `AsyncComputationEngine::handle_async_return` | TR-013 |
| `src/async_computations/engine.mbt:1228` | `AsyncComputationEngine::cleanup_async_tasks` | TR-014 |
| `src/async_computations/external_process.mbt:1057` | `impl @runtime.RuntimeHook for ExternalProcessEngine :: after_propagation_before_finalize` | TR-016 |
| `src/async_computations/external_process.mbt:1945` | `ExternalProcessEngine::settle_external_process` | TR-018 |
| `src/async_computations/external_process.mbt:1966` | `settle_external_process` | TR-019 |
| `src/async_computations/handle.mbt:521` | `impl @runtime.ComputationHandle for AsyncComputationHandle :: compute_full` | TR-020 |
| `src/async_computations/handle.mbt:533` | `impl @runtime.ComputationHandle for AsyncComputationHandle :: compute_incremental` | TR-021 |
| `src/async_computations/managed_worker.mbt:335` | `ManagedWorker::poll_outbox_once` | TR-022 |
| `src/async_computations/managed_worker.mbt:520` | `ManagedWorker::poll_triggers_once` | TR-023 |
| `src/async_computations/managed_worker.mbt:636` | `ManagedWorker::tick_once` | TR-024 |
| `src/async_computations/scheduled_trigger.mbt:4570` | `ScheduledTriggerEngine::drain_due_triggers` | TR-038 |
| `src/async_computations/scheduled_trigger.mbt:4703` | `drain_due_triggers` | TR-039 |
| `src/computations/average.mbt:285` | `impl @runtime.ComputationHandle for AverageHandle :: resolve_target_ids` | TR-043 |
| `src/computations/bool_agg.mbt:421` | `impl @runtime.ComputationHandle for EveryHandle :: resolve_target_ids` | TR-046 |
| `src/computations/bool_agg.mbt:689` | `impl @runtime.ComputationHandle for AnyHandle :: resolve_target_ids` | TR-049 |
| `src/computations/count.mbt:193` | `impl @runtime.ComputationHandle for CountHandle :: resolve_target_ids` | TR-052 |
| `src/computations/extremum.mbt:2372` | `impl @runtime.ComputationHandle for MinHandle :: resolve_target_ids` | TR-056 |
| `src/computations/extremum.mbt:2519` | `impl @runtime.ComputationHandle for MaxHandle :: resolve_target_ids` | TR-059 |
| `src/computations/extremum.mbt:2669` | `impl @runtime.ComputationHandle for LatestByHandle :: resolve_target_ids` | TR-062 |
| `src/computations/keyed_projection.mbt:3102` | `impl @runtime.ComputationHandle for KeyedProjectionHandle :: compute_full` | TR-065 |
| `src/computations/keyed_projection.mbt:3120` | `impl @runtime.ComputationHandle for KeyedProjectionHandle :: compute_incremental` | TR-066 |
| `src/computations/record_state_machine.mbt:944` | `impl @runtime.ComputationHandle for RecordStateMachineHandle :: apply_event` | TR-069 |
| `src/computations/summation.mbt:890` | `impl @runtime.ComputationHandle for SummationHandle :: resolve_target_ids` | TR-076 |
| `src/computations/summation.mbt:1306` | `impl @runtime.ComputationHandle for WeightedSummationHandle :: resolve_target_ids` | TR-080 |
| `src/computations/transform.mbt:988` | `impl @runtime.ComputationHandle for TransformHandle :: compute_full` | TR-083 |
| `src/computations/transform.mbt:1130` | `impl @runtime.ComputationHandle for TransformHandle :: compute_incremental` | TR-084 |
| `src/computations/transform.mbt:1247` | `impl @runtime.ComputationHandle for TransformHandle :: apply_event` | TR-085 |
| `src/migration/diff.mbt:3963` | `MigrationEngine::generate_migration_diff` | TR-086 |
| `src/migration/diff_validation.mbt:1459` | `MigrationEngine::validate_approved_diff` | TR-087 |
| `src/migration/migrate.mbt:389` | `MigrationEngine::migrate` | TR-093 |
| `src/migration/setup_acceptance.mbt:1145` | `MigrationEngine::setup` | TR-096 |
| `src/runtime/audit.mbt:168` | `TransactionalAuditContext::create_fact` | TR-098 |
| `src/runtime/audit.mbt:197` | `TransactionalAuditContext::create_facts_batch` | TR-099 |
| `src/runtime/business_transaction.mbt:260` | `BusinessTransactionScope::dispatch_internal` | TR-100 |
| `src/runtime/business_transaction.mbt:285` | `BusinessTransactionScope::dispatch` | TR-101 |
| `src/runtime/business_transaction.mbt:681` | `BusinessTransactionScope::create_fact` | TR-102 |
| `src/runtime/business_transaction.mbt:749` | `BusinessTransactionScope::create_facts_batch` | TR-103 |
| `src/runtime/business_transaction.mbt:821` | `BusinessTransactionScope::update_fact` | TR-104 |
| `src/runtime/business_transaction.mbt:908` | `BusinessTransactionScope::delete_fact` | TR-105 |
| `src/runtime/business_transaction.mbt:970` | `BusinessTransactionScope::create_relation` | TR-106 |
| `src/runtime/business_transaction.mbt:1038` | `BusinessTransactionScope::update_relation` | TR-107 |
| `src/runtime/business_transaction.mbt:1104` | `BusinessTransactionScope::delete_relation` | TR-108 |
| `src/runtime/business_transaction.mbt:1435` | `StorageTransactionScope::create_fact` | TR-109 |
| `src/runtime/business_transaction.mbt:1466` | `StorageTransactionScope::create_facts_batch` | TR-110 |
| `src/runtime/business_transaction.mbt:1645` | `Controller::run_in_business_transaction` | TR-111 |
| `src/runtime/compliance.mbt:2279` | `Controller::erase_subject` | TR-112 |
| `src/runtime/controller.mbt:500` | `ActionWriteContext::create_fact` | TR-113 |
| `src/runtime/controller.mbt:533` | `ActionWriteContext::create_facts_batch` | TR-114 |
| `src/runtime/controller.mbt:565` | `ActionWriteContext::update_fact` | TR-115 |
| `src/runtime/controller.mbt:621` | `ActionWriteContext::delete_fact` | TR-116 |
| `src/runtime/controller.mbt:646` | `ActionWriteContext::create_relation` | TR-117 |
| `src/runtime/controller.mbt:676` | `ActionWriteContext::update_relation` | TR-118 |
| `src/runtime/controller.mbt:704` | `ActionWriteContext::delete_relation` | TR-119 |
| `src/runtime/controller.mbt:1548` | `Controller::propagate_mutations_in_tx` | TR-124 |
| `src/runtime/controller.mbt:1590` | `Controller::propagate_mutations_with_phase1_in_tx` | TR-125 |
| `src/runtime/controller.mbt:1720` | `Controller::recompute_time_dependent` | TR-127 |
| `src/runtime/controller.mbt:2043` | `Controller::setup_with_mode` | TR-128 |
| `src/runtime/controller.mbt:2097` | `Controller::setup` | TR-129 |
| `src/runtime/controller.mbt:3773` | `Controller::dispatch_internal` | TR-130 |
| `src/runtime/controller.mbt:3806` | `Controller::dispatch` | TR-131 |
| `src/runtime/controller.mbt:4158` | `Controller::dispatch_event_source` | TR-132 |
| `src/runtime/controller.mbt:4597` | `Controller::create_fact` | TR-133 |
| `src/runtime/controller.mbt:4663` | `Controller::create_facts_batch` | TR-134 |
| `src/runtime/controller.mbt:4759` | `Controller::update_fact` | TR-135 |
| `src/runtime/controller.mbt:4828` | `Controller::delete_fact` | TR-136 |
| `src/runtime/controller.mbt:4871` | `Controller::create_relation` | TR-137 |
| `src/runtime/controller.mbt:4937` | `Controller::update_relation` | TR-138 |
| `src/runtime/controller.mbt:4996` | `Controller::delete_relation` | TR-139 |
| `src/runtime/post_commit.mbt:370` | `PostCommitContext::dispatch` | TR-142 |
| `src/runtime/post_commit.mbt:400` | `PostCommitContext::dispatch_event_source` | TR-143 |
| `src/runtime/post_commit.mbt:429` | `PostCommitContext::erase_subject` | TR-144 |
| `src/runtime/protocol.mbt:615` | `ComputationContext::create_owned_entity` | TR-151 |
| `src/runtime/protocol.mbt:635` | `ComputationContext::update_owned_entity` | TR-152 |
| `src/runtime/protocol.mbt:659` | `ComputationContext::upsert_owned_entity_by_key` | TR-153 |
| `src/runtime/protocol.mbt:681` | `ComputationContext::delete_owned_entity` | TR-154 |
| `src/runtime/protocol.mbt:696` | `ComputationContext::create_owned_relation` | TR-155 |
| `src/runtime/protocol.mbt:720` | `ComputationContext::update_owned_relation_by_id` | TR-156 |
| `src/runtime/protocol.mbt:742` | `ComputationContext::delete_owned_relation` | TR-157 |
| `src/runtime/protocol.mbt:767` | `ComputationContext::ensure_group_host_by_key` | TR-158 |
| `src/runtime/protocol.mbt:809` | `ComputationContext::update_owned_property` | TR-159 |
| `src/runtime/protocol.mbt:870` | `ComputationContext::compare_and_set_owned` | TR-161 |
| `src/runtime/protocol.mbt:900` | `ComputationContext::compare_and_set_relation_owned` | TR-162 |
| `src/runtime/protocol.mbt:929` | `ComputationContext::advance_external_process_fence` | TR-163 |
| `src/runtime/retention.mbt:415` | `Controller::maintain_entity_retention` | TR-164 |
| `src/runtime/scheduler.mbt:1704` | `Scheduler::initialize_all_with_async_hooks` | TR-165 |
| `src/runtime/scheduler.mbt:1836` | `Scheduler::initialize_all` | TR-166 |
| `src/runtime/scheduler.mbt:1851` | `Scheduler::propagate_with_async_hooks` | TR-167 |
| `src/runtime/scheduler.mbt:2351` | `Scheduler::propagate` | TR-168 |
| `src/storage/concurrency_primitives.mbt:458` | `ERStorage::compare_and_set_record` | SW-012 |
| `src/storage/concurrency_primitives.mbt:85` | `ERStorage::compare_and_set_record_in_tx` | SW-013 |
| `src/storage/concurrency_primitives.mbt:752` | `ERStorage::compare_and_set_relation` | SW-014 |
| `src/storage/concurrency_primitives.mbt:497` | `ERStorage::compare_and_set_relation_in_tx` | SW-015 |
| `src/storage/er_storage.mbt:5180` | `ERStorage::create` | SW-016 |
| `src/storage/er_storage.mbt:5203` | `ERStorage::create_batch` | SW-017 |
| `src/storage/er_storage.mbt:978` | `ERStorage::create_batch_in_tx` | SW-018 |
| `src/storage/er_storage.mbt:642` | `ERStorage::create_in_tx` | SW-019 |
| `src/storage/er_storage.mbt:5280` | `ERStorage::create_relation` | SW-020 |
| `src/storage/er_storage.mbt:4149` | `ERStorage::create_relation_in_tx` | SW-021 |
| `src/storage/relation_writes.mbt:1561` | `ERStorage::create_with_relations` | SW-022 |
| `src/storage/relation_writes.mbt:1527` | `ERStorage::create_with_relations_in_tx` | SW-023 |
| `src/storage/er_storage.mbt:5258` | `ERStorage::delete` | SW-024 |
| `src/storage/er_storage.mbt:3214` | `ERStorage::delete_in_tx` | SW-027 |
| `src/storage/er_storage.mbt:5311` | `ERStorage::delete_relation` | SW-028 |
| `src/storage/er_storage.mbt:4497` | `ERStorage::delete_relation_in_tx` | SW-029 |
| `src/storage/concurrency_primitives.mbt:1177` | `ERStorage::ensure_record_by_key_in_tx` | SW-030 |
| `src/storage/er_storage.mbt:5226` | `ERStorage::update` | SW-035 |
| `src/storage/er_storage.mbt:2765` | `ERStorage::update_in_tx` | SW-036 |
| `src/storage/relation_writes.mbt:692` | `ERStorage::update_relation` | SW-037 |
| `src/storage/relation_writes.mbt:783` | `ERStorage::update_relation_by_id` | SW-038 |
| `src/storage/relation_writes.mbt:718` | `ERStorage::update_relation_by_id_in_tx` | SW-039 |
| `src/storage/relation_writes.mbt:407` | `ERStorage::update_relation_in_tx` | SW-040 |
| `src/storage/relation_writes.mbt:1848` | `ERStorage::update_with_relations` | SW-041 |
| `src/storage/relation_writes.mbt:1587` | `ERStorage::update_with_relations_in_tx` | SW-042 |
| `src/storage/concurrency_primitives.mbt:1470` | `ERStorage::upsert_by_key` | SW-043 |
| `src/storage/concurrency_primitives.mbt:797` | `ERStorage::upsert_by_key_in_tx` | SW-044 |

## 附录 D. (x) 新增的交出位置

`python3 -B $D/handout.py --derived` 的 153 行里，不在 `$D/handout.tsv` 的 48 行逐条如下；`handout.tsv` 的 105 行都在其中（缺 0 行）。

| 位置 | 符号 | 交出 | 去向 |
|---|---|---|---|
| `src/pkg.generated.mbti:24` | `build_computation_handle` | returns | 根门面重导出，并入原行 |
| `src/pkg.generated.mbti:26` | `build_computation_handle_from_binding` | returns | 根门面重导出，并入原行 |
| `src/pkg.generated.mbti:148` | `new_managed_controller` | returns | 新行 HX-087 |
| `src/pkg.generated.mbti:225` | `ManagedRuntime.outbox` | public-field | 新行 HX-088 |
| `src/pkg.generated.mbti:226` | `ManagedRuntime.triggers` | public-field | 新行 HX-089 |
| `src/pkg.generated.mbti:227` | `ManagedRuntime.external_processes` | public-field | 新行 HX-090 |
| `src/pkg.generated.mbti:246` | `ManagedRuntime::new_worker` | returns | 新行 HX-091 |
| `src/async_computations/pkg.generated.mbti:93` | `AsyncComputationEngine::new` | returns | 新行 HX-092 |
| `src/async_computations/pkg.generated.mbti:102` | `AsyncComputationHandle::new` | returns | 新行 HX-093 |
| `src/async_computations/pkg.generated.mbti:212` | `ExternalProcessEngine::new` | returns | 新行 HX-094 |
| `src/async_computations/pkg.generated.mbti:232` | `ManagedWorker::new` | returns | 新行 HX-095 |
| `src/async_computations/pkg.generated.mbti:282` | `OutboxEngine::new` | returns | 新行 HX-096 |
| `src/async_computations/pkg.generated.mbti:349` | `ScheduledTriggerEngine::new` | returns | 新行 HX-097 |
| `src/computations/pkg.generated.mbti:13` | `build_computation_handle` | returns | 已是 SC-018，不改该行 |
| `src/computations/pkg.generated.mbti:15` | `build_computation_handle_from_binding` | returns | 已是 SC-019，不改该行 |
| `src/computations/pkg.generated.mbti:34` | `AnyHandle::new` | returns | 新行 HX-098 |
| `src/computations/pkg.generated.mbti:41` | `AverageHandle::new` | returns | 新行 HX-099 |
| `src/computations/pkg.generated.mbti:74` | `CountHandle::new` | returns | 新行 HX-100 |
| `src/computations/pkg.generated.mbti:90` | `CustomHandle::new` | returns | 新行 HX-121 |
| `src/computations/pkg.generated.mbti:97` | `EveryHandle::new` | returns | 新行 HX-101 |
| `src/computations/pkg.generated.mbti:125` | `KeyedProjectionHandle::new` | returns | 新行 HX-102 |
| `src/computations/pkg.generated.mbti:132` | `LatestByHandle::new` | returns | 新行 HX-103 |
| `src/computations/pkg.generated.mbti:144` | `LookupHandle::new` | returns | 新行 HX-122 |
| `src/computations/pkg.generated.mbti:151` | `MaxHandle::new` | returns | 新行 HX-104 |
| `src/computations/pkg.generated.mbti:158` | `MinHandle::new` | returns | 新行 HX-105 |
| `src/computations/pkg.generated.mbti:165` | `RealDictionaryHandle::new` | returns | 新行 HX-123 |
| `src/computations/pkg.generated.mbti:172` | `RealTimeHandle::new` | returns | 新行 HX-106 |
| `src/computations/pkg.generated.mbti:180` | `RecordStateMachineHandle::from_table_map` | returns | 新行 HX-107 |
| `src/computations/pkg.generated.mbti:182` | `RecordStateMachineHandle::new` | returns | 新行 HX-108 |
| `src/computations/pkg.generated.mbti:221` | `ScopedSequenceHandle::new` | returns | 新行 HX-109 |
| `src/computations/pkg.generated.mbti:231` | `StateMachineHandle::new` | returns | 新行 HX-110 |
| `src/computations/pkg.generated.mbti:238` | `SummationHandle::new` | returns | 新行 HX-111 |
| `src/computations/pkg.generated.mbti:245` | `TransformHandle::new` | returns | 新行 HX-112 |
| `src/computations/pkg.generated.mbti:260` | `WeightedSummationHandle::new` | returns | 新行 HX-113 |
| `src/migration/pkg.generated.mbti:539` | `MigrationEngine::as_setup_hook` | returns | 新行 HX-114 |
| `src/migration/pkg.generated.mbti:544` | `MigrationEngine::new` | returns | 新行 HX-115 |
| `src/runtime/pkg.generated.mbti:276` | `ComputationRegistry::build_handle` | returns | 已是 SC-020，不改该行 |
| `src/runtime/pkg.generated.mbti:277` | `ComputationRegistry::build_handle_from_binding` | returns | 已是 SC-021，不改该行 |
| `src/runtime/pkg.generated.mbti:285` | `ComputationRegistry::registered_handles` | returns | 已是 SC-027，不改该行 |
| `src/runtime/pkg.generated.mbti:286` | `ComputationRegistry::resolve_schema_handles` | returns | 已是 SC-028，不改该行 |
| `src/runtime/pkg.generated.mbti:364` | `Controller::blob_store` | returns | 新行 HX-116 |
| `src/runtime/pkg.generated.mbti:393` | `Controller::initialize_scheduler_only` | returns | 新行 HX-117 |
| `src/runtime/pkg.generated.mbti:430` | `Controller::resolved_handles` | returns | 已是 SC-036，不改该行 |
| `src/runtime/pkg.generated.mbti:708` | `Scheduler::new` | returns | 已是 SC-037，不改该行 |
| `src/runtime/pkg.generated.mbti:709` | `Scheduler::new_with_schema` | returns | 已是 SC-038，不改该行 |
| `src/storage/pkg.generated.mbti:245` | `ERStorage::blob_store` | returns | 新行 HX-118 |
| `src/storage/pkg.generated.mbti:268` | `ERStorage::ensure_blob_store` | returns | 新行 HX-119 |
| `src/storage/pkg.generated.mbti:455` | `InMemoryBlobStore::new` | returns | 新行 HX-120 |

## 附录 E. (xii) 改绑点与闭包

第 1 节 (xii)-2 的 7 处赋值逐条如下（`$D/rebind-sites.tsv`）。

| 位置 | 判定 | 字段 | 所在声明 | 理由 |
|---|---|---|---|---|
| `src/async_computations/external_process.mbt:1024` | 改绑点 | `storage_cache` | `impl @runtime.RuntimeHook for ExternalProcessEngine :: on_setup` | 换上的 `ERStorage` 是公开方法 `on_setup` 的参数 `storage` |
| `src/async_computations/scheduled_trigger.mbt:969` | 改绑点 | `storage_cache` | `impl @runtime.RuntimeHook for ScheduledTriggerEngine :: on_setup` | 换上的 `ERStorage` 是公开方法 `on_setup` 的参数 `storage` |
| `src/runtime/controller.mbt:1140` | 改绑点 | `read_replica_driver` | `Controller::set_read_replica_driver` | 换上的 driver 是公开方法的参数 `driver` |
| `src/runtime/controller.mbt:1471` | 不是改绑点 | `scheduler` | `Controller::reset_scheduler` | 只置空并标脏；调度器由内核按注册表重建（`:1776`–`:1790`），调度器不持有基础事实值，改路由不改写集（OOS-11） |
| `src/runtime/controller.mbt:1785` | 不是改绑点 | `scheduler` | `Controller::ensure_scheduler` | 私有函数；换上的调度器由内核按注册表新建，理由同上一行 |
| `src/storage/blob_store.mbt:479` | 不是改绑点 | `blob_store` | `ERStorage::ensure_blob_store` | 只在未绑定（`None`）时赋值，不换掉已绑定的存储（`:474`–`:484`） |
| `src/storage/er_storage.mbt:81` | 改绑点 | `blob_store` | `ERStorage::set_blob_store` | 换上的存储是公开方法的参数 `blob_store`；参数为 `None` 时内核新建空存储，同样换掉已绑定的存储 |

闭包里成行的声明（公开声明或 impl 方法）：

| 位置 | 声明 | 行 |
|---|---|---|
| `src/async_computations/external_process.mbt:1019` | `impl @runtime.RuntimeHook for ExternalProcessEngine :: on_setup` | 已是 TR-015，不改该行 |
| `src/async_computations/scheduled_trigger.mbt:964` | `impl @runtime.RuntimeHook for ScheduledTriggerEngine :: on_setup` | 已是 TR-035，不改该行 |
| `src/runtime/controller.mbt:2043` | `Controller::setup_with_mode` | 已是 TR-128，不改该行 |
| `src/runtime/controller.mbt:2097` | `Controller::setup` | 已是 TR-129，不改该行 |
| `src/runtime/controller.mbt:1136` | `Controller::set_read_replica_driver` | 新行 HX-124 |
| `src/runtime/controller.mbt:1162` | `Controller::set_blob_store` | 新行 HX-125 |
| `src/storage/er_storage.mbt:77` | `ERStorage::set_blob_store` | 新行 HX-126 |

## 附录 F. 写集表（契约 1 C 类，M-02 第 7 步返工）

人口 3.6 的 44 个存储写方法与 S2 的 5 个助手各一行，共 49 行。派生方法与对象种类 K1–K13 见第 1 节 (xiii)。「到达的写声明」一栏由生成脚本从 `$D/storage-edges.tsv` 与 `$D/writeset-edges.tsv` 算出：DML 种子（(vi)-3）与 (xiii)-1 的四个非 DML 标记中，本方法经 storage 包内调用可达的那些；S2 助手取它所调用的存储方法的可达集。其余各栏写自源码。本表是派生，不是归类。

| 方法 | 行 | 位置 | 到达的写声明（派生） | 点名的记录 | 除点名记录之外还写的对象 | 由谁决定 | 出处 |
|---|---|---|---|---|---|---|---|
| `ERStorage::atomic_compare_and_set` | SW-001 | `src/storage/atomic.mbt:679` | atomic_compare_and_set_in_tx | 同 `atomic_compare_and_set_in_tx` | 同 `atomic_compare_and_set_in_tx` | 同 `atomic_compare_and_set_in_tx` | `src/storage/atomic.mbt:679`：在自开事务里转调 `atomic_compare_and_set_in_tx` |
| `ERStorage::atomic_compare_and_set_global` | SW-002 | `src/storage/atomic.mbt:747` | atomic_compare_and_set_in_tx | `_RealDictionary_` 中调用方给的键的一行 | 无 | — | `src/storage/atomic.mbt:747`：转调 `atomic_compare_and_set`，目标 `AtomicTarget::GlobalKey` |
| `ERStorage::atomic_compare_and_set_global_in_tx` | SW-003 | `src/storage/atomic.mbt:726` | atomic_compare_and_set_in_tx | `_RealDictionary_` 中调用方给的键的一行 | 无 | — | `src/storage/atomic.mbt:726`：转调 `atomic_compare_and_set_in_tx`，目标 `AtomicTarget::GlobalKey` |
| `ERStorage::atomic_compare_and_set_in_tx` | SW-004 | `src/storage/atomic.mbt:441` | atomic_compare_and_set_in_tx | `RecordField`：调用方给的实体、记录 id 与列；`GlobalKey`：`_RealDictionary_` 中该键的一行（首次写入时插入） | K4 `RecordField` 的列若是外键放在该实体上的关系的外键列，就改写该关系的连接（列校验只排除 `id`、判别列与 identity 列，外键列是 Text 列，能过）；不经视图与外键转移检查 | K4 由调用方参数 `property` 与取值决定（D-04「调用方选定的值落在属主目标之外」；外键列登记为宿主实体的列：`src/storage/table_map.mbt:2470`–`:2486`；关系名与标量属性同名在编译时被拒：`src/core/schema.mbt:3826`–`:3842`）。读码，未执行 | `src/storage/atomic.mbt:106`–`:139`（列校验）、`:441` 起；DML `:506`、`:555`、`:620`、`:667` |
| `ERStorage::atomic_delta` | SW-005 | `src/storage/concurrency_primitives.mbt:1921` | atomic_delta_in_tx | 同 `atomic_delta_in_tx` | 同 `atomic_delta_in_tx` | 同 `atomic_delta_in_tx` | `src/storage/concurrency_primitives.mbt:1921`：在自开事务里转调 |
| `ERStorage::atomic_delta_in_tx` | SW-006 | `src/storage/concurrency_primitives.mbt:1619` | atomic_delta_in_tx | 调用方给的实体里 `match_exp` 选中的行，列取自 `deltas` 的键（数值加法增量） | 无：补丁碰到外键放在该实体上的关系的外键列时报错 | — | `src/storage/concurrency_primitives.mbt:1672`–`:1677`（拒绝内联外键）；DML `:1725`、`:1840` |
| `ERStorage::atomic_increment` | SW-007 | `src/storage/atomic.mbt:420` | atomic_increment_in_tx | 同 `atomic_increment_in_tx` | 同 `atomic_increment_in_tx` | 同 `atomic_increment_in_tx` | `src/storage/atomic.mbt:420`：在自开事务里转调 |
| `ERStorage::atomic_increment_global` | SW-008 | `src/storage/atomic.mbt:715` | atomic_increment_in_tx | `_RealDictionary_` 中调用方给的键的一行 | 无 | — | `src/storage/atomic.mbt:715`：转调 `atomic_increment`，目标 `AtomicTarget::GlobalKey` |
| `ERStorage::atomic_increment_global_in_tx` | SW-009 | `src/storage/atomic.mbt:704` | atomic_increment_in_tx | `_RealDictionary_` 中调用方给的键的一行 | 无 | — | `src/storage/atomic.mbt:704`：转调 `atomic_increment_in_tx`，目标 `AtomicTarget::GlobalKey` |
| `ERStorage::atomic_increment_in_tx` | SW-010 | `src/storage/atomic.mbt:144` | atomic_increment_in_tx | `RecordField`：调用方给的实体、记录 id 与数值列；`GlobalKey`：`_RealDictionary_` 中该键的一行（不存在时先插入种子行） | 无：`RecordField` 只接受 Int、Float 列，外键列是 Text 列 | — | `src/storage/atomic.mbt:144` 起；DML `:228`、`:272`、`:303`、`:343`、`:383` |
| `ERStorage::claim_dispatch_idempotency_in_tx` | SW-011 | `src/storage/idempotency.mbt:221` | claim_dispatch_idempotency_in_tx | 框架表 `_DispatchIdempotency_` 中调用方给的键的一行 | 无 | — | `src/storage/idempotency.mbt:221` 起；DML `:263` |
| `ERStorage::compare_and_set_record` | SW-012 | `src/storage/concurrency_primitives.mbt:458` | compare_and_set_record_in_tx_inner, offload_external_blob_fields | 同 `compare_and_set_record_in_tx` | 同 `compare_and_set_record_in_tx` | 同 `compare_and_set_record_in_tx` | `src/storage/concurrency_primitives.mbt:458`：在自开事务里转调 |
| `ERStorage::compare_and_set_record_in_tx` | SW-013 | `src/storage/concurrency_primitives.mbt:85` | compare_and_set_record_in_tx_inner, offload_external_blob_fields | 调用方给的实体里按 id 的一行，列取自补丁；`expected_*` 只作更新条件 | K4 补丁里的外键属性改写外键放在该实体上的关系的连接；K5 声明为 `ExternalBlobRef` 的列的载荷写入大对象存储（列取值的一部分，设计 D-16 (i)） | K4 由调用方补丁决定（D-04「调用方选定的值落在属主目标之外」；外键列登记为宿主实体的列：`src/storage/table_map.mbt:2470`–`:2486`；关系名与标量属性同名在编译时被拒：`src/core/schema.mbt:3826`–`:3842`）；K5 列由声明，载荷由调用方 | `src/storage/concurrency_primitives.mbt:113` 起；K4 `:324`–`:330`（外键转移）、`:445`；K5 `:193`；DML `:247`、`:387` |
| `ERStorage::compare_and_set_relation` | SW-014 | `src/storage/concurrency_primitives.mbt:752` | compare_and_set_relation_in_tx_inner, offload_external_blob_fields | 同 `compare_and_set_relation_in_tx` | 同 `compare_and_set_relation_in_tx` | 同 `compare_and_set_relation_in_tx` | `src/storage/concurrency_primitives.mbt:752`：在自开事务里转调 |
| `ERStorage::compare_and_set_relation_in_tx` | SW-015 | `src/storage/concurrency_primitives.mbt:497` | compare_and_set_relation_in_tx_inner, offload_external_blob_fields | 调用方给的关系里按连接 id 的一条连接，只改附带属性（`id`、`source_id`、`target_id` 被拒） | K5 声明为 `ExternalBlobRef` 的列的载荷写入大对象存储（列取值的一部分，设计 D-16 (i)） | K5 列由声明，载荷由调用方 | `src/storage/concurrency_primitives.mbt:523` 起；属性校验 `src/storage/relation_writes.mbt:24` 起（保留列 `:34`）；K5 `:579`；DML `:698` |
| `ERStorage::create` | SW-016 | `src/storage/er_storage.mbt:5180` | allocate_id_in_tx, create_in_tx_with_ledger, observe_explicit_id_in_tx, offload_external_blob_fields | 同 `create_in_tx` | 同 `create_in_tx` | 同 `create_in_tx` | `src/storage/er_storage.mbt:5180`：在自开事务里转调 |
| `ERStorage::create_batch` | SW-017 | `src/storage/er_storage.mbt:5203` | allocate_id_in_tx, allocate_ids_batch_in_tx, create_batch_in_tx_with_ledger, create_in_tx_with_ledger, observe_explicit_id_in_tx, offload_external_blob_fields | 同 `create_batch_in_tx` | 同 `create_batch_in_tx` | 同 `create_batch_in_tx` | `src/storage/er_storage.mbt:5203`：在自开事务里转调 |
| `ERStorage::create_batch_in_tx` | SW-018 | `src/storage/er_storage.mbt:978` | allocate_id_in_tx, allocate_ids_batch_in_tx, create_batch_in_tx_with_ledger, create_in_tx_with_ledger, observe_explicit_id_in_tx, offload_external_blob_fields | 调用方给的实体里的若干新行（带 `Entity.identity` 的实体逐行走 `create_in_tx`） | K4 各行字段里的外键属性建出外键放在该实体上的关系的连接；K5 声明为 `ExternalBlobRef` 的列的载荷写入大对象存储（列取值的一部分，设计 D-16 (i)）；K6 内核的 id 序列（不是基础事实） | K4 由调用方字段决定（D-04「调用方选定的值落在属主目标之外」；外键列登记为宿主实体的列：`src/storage/table_map.mbt:2470`–`:2486`；关系名与标量属性同名在编译时被拒：`src/core/schema.mbt:3826`–`:3842`）；K5 列由声明，载荷由调用方；K6 内核 | `src/storage/er_storage.mbt:978` 起；identity 分流 `:1042`–`:1044`；K4 `:1071`–`:1072`、`:1210`–`:1211`；K5 `:1106`；K6 `:1062`、`:1312`；DML `:1274` |
| `ERStorage::create_in_tx` | SW-019 | `src/storage/er_storage.mbt:642` | allocate_id_in_tx, create_in_tx_with_ledger, observe_explicit_id_in_tx, offload_external_blob_fields | 调用方给的实体里的一行新行（合并实体写物理表并由内核设判别列） | K4 字段里的外键属性建出外键放在该实体上的关系的连接；K5 声明为 `ExternalBlobRef` 的列的载荷写入大对象存储（列取值的一部分，设计 D-16 (i)）；K6 内核的 id 序列（不是基础事实） | K4 由调用方字段决定（D-04「调用方选定的值落在属主目标之外」；外键列登记为宿主实体的列：`src/storage/table_map.mbt:2470`–`:2486`；关系名与标量属性同名在编译时被拒：`src/core/schema.mbt:3826`–`:3842`）。已执行：设计 F-17 的 E3；K5 列由声明，载荷由调用方；K6 内核 | `src/storage/er_storage.mbt:642`、`:661` 起；K4 `:812`–`:841`；K5 `:724`；K6 `:745`、`:880`、`:941`；DML `:868`、`:929` |
| `ERStorage::create_relation` | SW-020 | `src/storage/er_storage.mbt:5280` | allocate_id_in_tx, create_relation_in_tx_with_ledger, offload_external_blob_fields, update_in_tx_with_ledger | 同 `create_relation_in_tx` | 同 `create_relation_in_tx` | 同 `create_relation_in_tx` | `src/storage/er_storage.mbt:5280`：在自开事务里转调 |
| `ERStorage::create_relation_in_tx` | SW-021 | `src/storage/er_storage.mbt:4149` | allocate_id_in_tx, create_relation_in_tx_with_ledger, offload_external_blob_fields, update_in_tx_with_ledger | 调用方给的关系里一条新连接：连接表布局插入一行；内联外键布局改写宿主行的外键列（不接受附带属性） | K7 内联外键布局下，宿主在该关系里原有的连接被替换；连接表布局下 K5 声明为 `ExternalBlobRef` 的列的载荷写入大对象存储（列取值的一部分，设计 D-16 (i)）；K6 内核的 id 序列（不是基础事实）（连接 id） | K7 生命周期后果：由关系的基数与布局决定，仍在该关系之内；K5 列由声明，载荷由调用方；K6 内核 | `src/storage/er_storage.mbt:4149`、`:4172` 起；K7 `:4254`–`:4281`（经 `update_in_tx_with_ledger`）；K5 `:4317`；K6 `:4384`；DML `:4461` |
| `ERStorage::create_with_relations` | SW-022 | `src/storage/relation_writes.mbt:1561` | allocate_id_in_tx, create_in_tx_with_ledger, create_relation_in_tx_with_ledger, delete_relation_in_tx_with_ledger, observe_explicit_id_in_tx, offload_external_blob_fields, update_in_tx_with_ledger | 同 `create_with_relations_in_tx` | 同 `create_with_relations_in_tx` | 同 `create_with_relations_in_tx` | `src/storage/relation_writes.mbt:1561`：在自开事务里转调 |
| `ERStorage::create_with_relations_in_tx` | SW-023 | `src/storage/relation_writes.mbt:1527` | allocate_id_in_tx, create_in_tx_with_ledger, create_relation_in_tx_with_ledger, delete_relation_in_tx_with_ledger, observe_explicit_id_in_tx, offload_external_blob_fields, update_in_tx_with_ledger | 调用方给的实体里的一行新行（根） | K8 输入点名的关系另一端实体里的新行（任意深度）；K9 输入点名的关系的连接；K10 独占一侧已有的冲突连接被解除（外键置空或连接删除）；以及每个新行、新连接各自的 K4、K5、K6、K7（同 `create_in_tx`、`create_relation_in_tx`） | K8、K9 由调用方的输入结构决定（关系名、嵌套记录与字段）；K10 由关系的基数决定，因调用方选定的新连接而触发 | `src/storage/relation_writes.mbt:1527` 起；K8 `:1316`–`:1401`、`:1434`–`:1480`；K9 `:1510`；K10 `:1092`–`:1170`、`:1359`、`:1501` |
| `ERStorage::delete` | SW-024 | `src/storage/er_storage.mbt:5258` | delete_in_tx_with_ledger, offload_external_blob_fields, update_in_tx_with_ledger | 同 `delete_in_tx` | 同 `delete_in_tx` | 同 `delete_in_tx` | `src/storage/er_storage.mbt:5258`：在自开事务里转调 |
| `ERStorage::delete_beyond_cap_window_in_tx` | SW-025 | `src/storage/rich_queries.mbt:1760` | delete_beyond_cap_window_in_tx | 调用方给的实体里按分区与排序超出保留数的行（删除） | 带条件：实体做内联外键的宿主时，K13 被删行自身外键列上存放的连接随行删除；实体做连接表端点或被别的行的外键引用时，数据库外键（不带动作、不可延迟，SQLite 打开外键检查）拒绝这条 `DELETE`，不写（读码，未执行）；合并表上只删本实体视图里的行（子查询带视图条件），不碰同表别的实体的行；不级联（K1–K3 都没有）。方法本身不排除前两种实体 | K13 由关系的基数与布局决定（生命周期后果）。唯一的非测试调用方 `Controller::delete_beyond_cap`（`src/runtime/retention.mbt:244`）只在实体没有判别列、不做任何关系端点、没有指向它的外键时才走这一路（`:121`–`:142`），所以对这一调用方 K13 为空、也不会被拒 | `src/storage/rich_queries.mbt:1760` 起；DML `:1784`；视图条件 `:1768`、`:1718`–`:1723`；外键 DDL `src/storage/sql_compiler.mbt:243`、`:281`、`:405`；SQLite 外键检查 `src/driver/sqlite_stub.c:217`、`src/driver/sqlite_js.mbt:23`；外键列登记 `src/storage/table_map.mbt:2484` |
| `ERStorage::delete_dispatch_idempotency_entries_in_tx` | SW-026 | `src/storage/idempotency.mbt:494` | delete_dispatch_idempotency_entries_in_tx | 框架表 `_DispatchIdempotency_` 中调用方给的若干键的行 | 无 | — | `src/storage/idempotency.mbt:494` 起；DML `:532` |
| `ERStorage::delete_in_tx` | SW-027 | `src/storage/er_storage.mbt:3214` | delete_in_tx_with_ledger, offload_external_blob_fields, update_in_tx_with_ledger | 调用方给的实体里 `match_exp` 选中的行（删除；根行） | K1 沿 reliance 关系多跳删除依赖方实体的行；K2 以被删行为端点的连接表关系的连接（删除）；K3 外键放在别的实体上、指向被删行的关系：存活宿主行的外键置空（发 `Update` 事件），被删集合内的宿主行外键静默置空；K13 被删行（根行与 K1 的行）自身外键列上存放的连接：外键放在本实体上、被引用一端存活的关系的连接随行删除（不另发语句，不发关系级事件，OOS-15） | K1–K3、K13 都是生命周期后果：由关系声明决定——`Relation.is_target_reliance`（`src/core/relation.mbt:73`）、`reliance_input_types`、基数与布局（`src/storage/table_map.mbt:2419`–`:2446`）；调用方只选根行（`match_exp`）。外键置空的补丁由内核构造，只含 `NULL`。已执行：设计 F-17 的 E2；编译器不对级联建模，OOS-06 | `src/storage/er_storage.mbt:3214`、`:3231` 起；K1 `src/storage/er_storage.mbt:3261`–`:3420`（发现）、`:3943`–`:4026`（删除）；K2 `:3604`–`:3720`；K3 `:3743`–`:3805`（经 `update_in_tx_with_ledger`）、`:3856`–`:3884`；K13 随 `:3966`、`:4005`、`:4026` 的行删除，外键列登记于 `src/storage/table_map.mbt:2484`，内核为它采集过滤关系视图成员 `src/storage/er_storage.mbt:3504`–`:3591`、发视图 `Delete` 事件 `:4038` 起；已执行：复评 c18（`evidence/cycle-19/review-c18/probes-output-native.txt`） |
| `ERStorage::delete_relation` | SW-028 | `src/storage/er_storage.mbt:5311` | delete_relation_in_tx_with_ledger, offload_external_blob_fields, update_in_tx_with_ledger | 同 `delete_relation_in_tx` | 同 `delete_relation_in_tx` | 同 `delete_relation_in_tx` | `src/storage/er_storage.mbt:5311`：在自开事务里转调 |
| `ERStorage::delete_relation_in_tx` | SW-029 | `src/storage/er_storage.mbt:4497` | delete_relation_in_tx_with_ledger, offload_external_blob_fields, update_in_tx_with_ledger | 调用方给的关系里两个端点之间的连接：连接表布局删除连接行；内联外键布局把宿主行的外键置空 | 无（不级联；置空的补丁由内核构造，只含 `NULL`） | — | `src/storage/er_storage.mbt:4497`、`:4516` 起；内联外键 `:4527`–`:4556`；DML `:4695` |
| `ERStorage::ensure_record_by_key_in_tx` | SW-030 | `src/storage/concurrency_primitives.mbt:1177` | allocate_id_in_tx, ensure_record_by_key_in_tx_inner, observe_explicit_id_in_tx, offload_external_blob_fields | 调用方给的实体里按自然键的一行：不存在时插入，存在时不改 | K4 新行字段里的外键属性建出外键放在该实体上的关系的连接；K5 声明为 `ExternalBlobRef` 的列的载荷写入大对象存储（列取值的一部分，设计 D-16 (i)）；K6 内核的 id 序列（不是基础事实） | K4 由调用方字段决定（D-04「调用方选定的值落在属主目标之外」；外键列登记为宿主实体的列：`src/storage/table_map.mbt:2470`–`:2486`；关系名与标量属性同名在编译时被拒：`src/core/schema.mbt:3826`–`:3842`）；K5 列由声明，载荷由调用方；K6 内核 | `src/storage/concurrency_primitives.mbt:1177`、`:1193` 起；K4 `:1365`–`:1372`；K5 `:1258`；K6 `:1284`、`:1417`；DML `:1405` |
| `ERStorage::finish_dispatch_idempotency_in_tx` | SW-031 | `src/storage/idempotency.mbt:335` | finish_dispatch_idempotency_in_tx | 框架表 `_DispatchIdempotency_` 中调用方给的键的一行 | 无 | — | `src/storage/idempotency.mbt:335` 起；DML `:386` |
| `ERStorage::lock_global_key_in_tx` | SW-032 | `src/storage/global_state.mbt:277` | lock_global_key_in_tx | `_RealDictionary_` 中调用方给的键的一行（PostgreSQL 上不存在时插入占位行再加锁） | 无 | — | `src/storage/global_state.mbt:277` 起；DML `:286` |
| `ERStorage::set_global_value` | SW-033 | `src/storage/global_state.mbt:358` | set_global_value | `_RealDictionary_` 中调用方给的键的一行 | 无 | — | `src/storage/global_state.mbt:358` 起；DML `:366` |
| `ERStorage::set_global_value_in_tx` | SW-034 | `src/storage/global_state.mbt:343` | set_global_value_in_tx | `_RealDictionary_` 中调用方给的键的一行 | 无 | — | `src/storage/global_state.mbt:343` 起；DML `:351` |
| `ERStorage::update` | SW-035 | `src/storage/er_storage.mbt:5226` | offload_external_blob_fields, update_in_tx_with_ledger | 同 `update_in_tx` | 同 `update_in_tx` | 同 `update_in_tx` | `src/storage/er_storage.mbt:5226`：在自开事务里转调 |
| `ERStorage::update_in_tx` | SW-036 | `src/storage/er_storage.mbt:2765` | offload_external_blob_fields, update_in_tx_with_ledger | 调用方给的实体里 `match_exp` 选中的行，列取自补丁 | K4 补丁里的外键属性改写外键放在该实体上的关系的连接（新建、改连或解除）；K5 声明为 `ExternalBlobRef` 的列的载荷写入大对象存储（列取值的一部分，设计 D-16 (i)） | K4 由调用方补丁决定（D-04「调用方选定的值落在属主目标之外」；外键列登记为宿主实体的列：`src/storage/table_map.mbt:2470`–`:2486`；关系名与标量属性同名在编译时被拒：`src/core/schema.mbt:3826`–`:3842`）；K5 列由声明，载荷由调用方 | `src/storage/er_storage.mbt:2765`、`:2788` 起；K4 `:2992`（`collect_inline_fk_transition_checks_in_tx`，`src/storage/filtered_views.mbt:1962` 起）、`:3174`；K5 `:2845`；DML `:2900`、`:3084`、`:3117` |
| `ERStorage::update_relation` | SW-037 | `src/storage/relation_writes.mbt:692` | offload_external_blob_fields, update_relation_in_tx_with_ledger | 同 `update_relation_in_tx` | 同 `update_relation_in_tx` | 同 `update_relation_in_tx` | `src/storage/relation_writes.mbt:692`：在自开事务里转调 |
| `ERStorage::update_relation_by_id` | SW-038 | `src/storage/relation_writes.mbt:783` | offload_external_blob_fields, update_relation_in_tx_with_ledger | 同 `update_relation_by_id_in_tx` | 同 `update_relation_by_id_in_tx` | 同 `update_relation_by_id_in_tx` | `src/storage/relation_writes.mbt:783`：在自开事务里转调 |
| `ERStorage::update_relation_by_id_in_tx` | SW-039 | `src/storage/relation_writes.mbt:718` | offload_external_blob_fields, update_relation_in_tx_with_ledger | 调用方给的关系里按连接 id 的一条连接，只改附带属性 | 同 `update_relation_in_tx` | 同 `update_relation_in_tx` | `src/storage/relation_writes.mbt:718`、`:739` 起，转调 `update_relation_in_tx_with_ledger`（`:767`） |
| `ERStorage::update_relation_in_tx` | SW-040 | `src/storage/relation_writes.mbt:407` | offload_external_blob_fields, update_relation_in_tx_with_ledger | 调用方给的关系里 `match_exp` 选中的连接，只改附带属性（`id`、`source_id`、`target_id` 被拒） | K5 声明为 `ExternalBlobRef` 的列的载荷写入大对象存储（列取值的一部分，设计 D-16 (i)） | K5 列由声明，载荷由调用方 | `src/storage/relation_writes.mbt:407`、`:428` 起；属性校验 `:24` 起（保留列 `:34`）；K5 `:542`；DML `:649` |
| `ERStorage::update_with_relations` | SW-041 | `src/storage/relation_writes.mbt:1848` | allocate_id_in_tx, create_in_tx_with_ledger, create_relation_in_tx_with_ledger, delete_relation_in_tx_with_ledger, observe_explicit_id_in_tx, offload_external_blob_fields, update_in_tx_with_ledger, update_relation_in_tx_with_ledger | 同 `update_with_relations_in_tx` | 同 `update_with_relations_in_tx` | 同 `update_with_relations_in_tx` | `src/storage/relation_writes.mbt:1848`：在自开事务里转调 |
| `ERStorage::update_with_relations_in_tx` | SW-042 | `src/storage/relation_writes.mbt:1587` | allocate_id_in_tx, create_in_tx_with_ledger, create_relation_in_tx_with_ledger, delete_relation_in_tx_with_ledger, observe_explicit_id_in_tx, offload_external_blob_fields, update_in_tx_with_ledger, update_relation_in_tx_with_ledger | 调用方给的实体里 `match_exp` 选中的行（根），列取自输入的标量字段 | K8 输入点名的关系另一端实体里的新行；K9 输入点名的关系的连接（新建，或更新保留连接的附带属性）；K10 独占一侧已有的冲突连接被解除；K11 根在该关系上不在保留集里的已有连接被解除（替换语义）；以及根行与每个新行、新连接各自的 K4、K5、K6、K7（同 `update_in_tx`、`create_in_tx`、`create_relation_in_tx`） | K8、K9、K11 由调用方的输入结构决定；K10 由关系的基数决定，因调用方选定的新连接而触发 | `src/storage/relation_writes.mbt:1587`、`:1603` 起；根行 `:1715`；K8 `:1694`、`:1748`；K9 `:1796`、`:1819`；K10 `:1680`；K11 `:1178`–`:1310`、`:1785` |
| `ERStorage::upsert_by_key` | SW-043 | `src/storage/concurrency_primitives.mbt:1470` | allocate_id_in_tx, observe_explicit_id_in_tx, offload_external_blob_fields, update_in_tx_with_ledger, upsert_by_key_in_tx_inner | 同 `upsert_by_key_in_tx` | 同 `upsert_by_key_in_tx` | 同 `upsert_by_key_in_tx` | `src/storage/concurrency_primitives.mbt:1470`：在自开事务里转调 |
| `ERStorage::upsert_by_key_in_tx` | SW-044 | `src/storage/concurrency_primitives.mbt:797` | allocate_id_in_tx, observe_explicit_id_in_tx, offload_external_blob_fields, update_in_tx_with_ledger, upsert_by_key_in_tx_inner | 调用方给的实体里按自然键的一行：不存在时插入（`ON CONFLICT DO NOTHING`），存在时按字段更新 | K4 字段里的外键属性在新建或更新时写外键放在该实体上的关系的连接；K5 声明为 `ExternalBlobRef` 的列的载荷写入大对象存储（列取值的一部分，设计 D-16 (i)）；K6 内核的 id 序列（不是基础事实） | K4 由调用方字段决定（D-04「调用方选定的值落在属主目标之外」；外键列登记为宿主实体的列：`src/storage/table_map.mbt:2470`–`:2486`；关系名与标量属性同名在编译时被拒：`src/core/schema.mbt:3826`–`:3842`）；K5 列由声明，载荷由调用方；K6 内核 | `src/storage/concurrency_primitives.mbt:797`、`:833` 起；K4 `:1018`–`:1030`（新建）、`:1153`（更新，经 `update_in_tx_with_ledger`）；K5 `:903`、`:914`；K6 `:937`、`:1072`；DML `:1060` |
| `insert_entity_row_in_tx` | S2 | `src/runtime/row_insert.mbt:41` | allocate_id_in_tx, create_in_tx_with_ledger, observe_explicit_id_in_tx, offload_external_blob_fields | 同 `ERStorage::create_in_tx`（`src/runtime/row_insert.mbt:41` 起，转调于 `:50`） | K12 声明的新行列：时钟默认列（`DefaultValueSpec::NowMs`）与状态机的初始状态、初始版本列；以及 `ERStorage::create_in_tx` 一行的全部对象 | K12 由声明决定（列默认值与 `RecordStateMachine` 绑定），只用于新行；其余同 `ERStorage::create_in_tx` | `src/runtime/row_insert.mbt:167`–`:190`（`resolve_insert_row`）、`:216`（`resolve_clock_defaults`）、`src/runtime/rsm_init.mbt:689` |
| `insert_entity_rows_in_tx` | S2 | `src/runtime/row_insert.mbt:59` | allocate_id_in_tx, allocate_ids_batch_in_tx, create_batch_in_tx_with_ledger, create_in_tx_with_ledger, observe_explicit_id_in_tx, offload_external_blob_fields | 同 `ERStorage::create_batch_in_tx`（`src/runtime/row_insert.mbt:59` 起，转调于 `:68`） | K12 同上，逐行；以及 `ERStorage::create_batch_in_tx` 一行的全部对象 | K12 由声明决定；其余同 `ERStorage::create_batch_in_tx` | `src/runtime/row_insert.mbt:195` 起（`resolve_insert_rows`） |
| `insert_relation_link_in_tx` | S2 | `src/runtime/row_insert.mbt:78` | allocate_id_in_tx, create_relation_in_tx_with_ledger, offload_external_blob_fields, update_in_tx_with_ledger | 同 `ERStorage::create_relation_in_tx`（`src/runtime/row_insert.mbt:78` 起，转调于 `:98`） | K12 同上，以端点为求值输入；以及 `ERStorage::create_relation_in_tx` 一行的全部对象 | K12 由声明决定；其余同 `ERStorage::create_relation_in_tx` | `src/runtime/row_insert.mbt:89`–`:97` |
| `upsert_entity_row_by_key_in_tx` | S2 | `src/runtime/row_insert.mbt:114` | allocate_id_in_tx, observe_explicit_id_in_tx, offload_external_blob_fields, update_in_tx_with_ledger, upsert_by_key_in_tx_inner | 同 `ERStorage::upsert_by_key_in_tx`（`src/runtime/row_insert.mbt:114` 起，转调于 `:131`） | K12 同上，只作新建时的插入专用列，不进入已有行的更新；以及 `ERStorage::upsert_by_key_in_tx` 一行的全部对象 | K12 由声明决定；其余同 `ERStorage::upsert_by_key_in_tx` | `src/runtime/row_insert.mbt:123`–`:130` |
| `ensure_entity_row_by_key_in_tx` | S2 | `src/runtime/row_insert.mbt:147` | allocate_id_in_tx, ensure_record_by_key_in_tx_inner, observe_explicit_id_in_tx, offload_external_blob_fields | 同 `ERStorage::ensure_record_by_key_in_tx`（`src/runtime/row_insert.mbt:147` 起，转调于 `:157`） | K12 同上；以及 `ERStorage::ensure_record_by_key_in_tx` 一行的全部对象 | K12 由声明决定；其余同 `ERStorage::ensure_record_by_key_in_tx` | `src/runtime/row_insert.mbt:156` |

## 附录 G. 写集表的反向核对（第 1 节 (xiii)-7）

附录 F 每行可达的每个 DML 或序列调用点（附录 A.2 中判定为 DML 或序列的 41 条；可达按附录 F 同一张边表求，S2 取所转调的行），逐个归到点名的记录或对象种类。归属写在 `$D/writeset.py` 的 `SITE` 与按行的 `CTX`；「未归到」一栏由生成脚本核对：归属里的每个 K 编号都须出现在该行（含「同」「以及」所引的行）的点名记录或对象一栏里。共 49 行、194 个（行，调用点）对，未归到 0 处。

| 方法 | 行 | 可达的调用点与归属 | 未归到 |
|---|---|---|---|
| `ERStorage::atomic_compare_and_set` | SW-001 | `atomic.mbt:506` 点名 K4；`atomic.mbt:555` 点名 K4；`atomic.mbt:620` 点名；`atomic.mbt:667` 点名 | 无 |
| `ERStorage::atomic_compare_and_set_global` | SW-002 | `atomic.mbt:506` 不经（目标固定为 `AtomicTarget::GlobalKey`）；`atomic.mbt:555` 不经（目标固定为 `AtomicTarget::GlobalKey`）；`atomic.mbt:620` 点名；`atomic.mbt:667` 点名 | 无 |
| `ERStorage::atomic_compare_and_set_global_in_tx` | SW-003 | `atomic.mbt:506` 不经（目标固定为 `AtomicTarget::GlobalKey`）；`atomic.mbt:555` 不经（目标固定为 `AtomicTarget::GlobalKey`）；`atomic.mbt:620` 点名；`atomic.mbt:667` 点名 | 无 |
| `ERStorage::atomic_compare_and_set_in_tx` | SW-004 | `atomic.mbt:506` 点名 K4；`atomic.mbt:555` 点名 K4；`atomic.mbt:620` 点名；`atomic.mbt:667` 点名 | 无 |
| `ERStorage::atomic_delta` | SW-005 | `concurrency_primitives.mbt:1725` 点名；`concurrency_primitives.mbt:1840` 点名 | 无 |
| `ERStorage::atomic_delta_in_tx` | SW-006 | `concurrency_primitives.mbt:1725` 点名；`concurrency_primitives.mbt:1840` 点名 | 无 |
| `ERStorage::atomic_increment` | SW-007 | `atomic.mbt:228` 点名；`atomic.mbt:272` 点名；`atomic.mbt:303` 点名；`atomic.mbt:343` 点名；`atomic.mbt:383` 点名 | 无 |
| `ERStorage::atomic_increment_global` | SW-008 | `atomic.mbt:228` 不经（目标固定为 `AtomicTarget::GlobalKey`）；`atomic.mbt:272` 点名；`atomic.mbt:303` 点名；`atomic.mbt:343` 点名；`atomic.mbt:383` 点名 | 无 |
| `ERStorage::atomic_increment_global_in_tx` | SW-009 | `atomic.mbt:228` 不经（目标固定为 `AtomicTarget::GlobalKey`）；`atomic.mbt:272` 点名；`atomic.mbt:303` 点名；`atomic.mbt:343` 点名；`atomic.mbt:383` 点名 | 无 |
| `ERStorage::atomic_increment_in_tx` | SW-010 | `atomic.mbt:228` 点名；`atomic.mbt:272` 点名；`atomic.mbt:303` 点名；`atomic.mbt:343` 点名；`atomic.mbt:383` 点名 | 无 |
| `ERStorage::claim_dispatch_idempotency_in_tx` | SW-011 | `idempotency.mbt:263` 点名 | 无 |
| `ERStorage::compare_and_set_record` | SW-012 | `concurrency_primitives.mbt:247` 点名 K4；`concurrency_primitives.mbt:387` 点名 K4 | 无 |
| `ERStorage::compare_and_set_record_in_tx` | SW-013 | `concurrency_primitives.mbt:247` 点名 K4；`concurrency_primitives.mbt:387` 点名 K4 | 无 |
| `ERStorage::compare_and_set_relation` | SW-014 | `concurrency_primitives.mbt:698` 点名 | 无 |
| `ERStorage::compare_and_set_relation_in_tx` | SW-015 | `concurrency_primitives.mbt:698` 点名 | 无 |
| `ERStorage::create` | SW-016 | `er_storage.mbt:269` K6；`er_storage.mbt:378` K6；`er_storage.mbt:868` 点名 K4；`er_storage.mbt:929` 点名 K4 | 无 |
| `ERStorage::create_batch` | SW-017 | `er_storage.mbt:269` K6；`er_storage.mbt:320` K6；`er_storage.mbt:378` K6；`er_storage.mbt:868` 点名 K4；`er_storage.mbt:929` 点名 K4；`er_storage.mbt:1274` 点名 K4 | 无 |
| `ERStorage::create_batch_in_tx` | SW-018 | `er_storage.mbt:269` K6；`er_storage.mbt:320` K6；`er_storage.mbt:378` K6；`er_storage.mbt:868` 点名 K4；`er_storage.mbt:929` 点名 K4；`er_storage.mbt:1274` 点名 K4 | 无 |
| `ERStorage::create_in_tx` | SW-019 | `er_storage.mbt:269` K6；`er_storage.mbt:378` K6；`er_storage.mbt:868` 点名 K4；`er_storage.mbt:929` 点名 K4 | 无 |
| `ERStorage::create_relation` | SW-020 | `er_storage.mbt:269` K6；`er_storage.mbt:2900` 点名 K7；`er_storage.mbt:3084` 点名 K7；`er_storage.mbt:3117` 点名 K7；`er_storage.mbt:4461` 点名 | 无 |
| `ERStorage::create_relation_in_tx` | SW-021 | `er_storage.mbt:269` K6；`er_storage.mbt:2900` 点名 K7；`er_storage.mbt:3084` 点名 K7；`er_storage.mbt:3117` 点名 K7；`er_storage.mbt:4461` 点名 | 无 |
| `ERStorage::create_with_relations` | SW-022 | `er_storage.mbt:269` K6；`er_storage.mbt:378` K6；`er_storage.mbt:868` 点名 K4 K8；`er_storage.mbt:929` 点名 K4 K8；`er_storage.mbt:2900` K9 K7 K10；`er_storage.mbt:3084` K9 K7 K10；`er_storage.mbt:3117` K9 K7 K10；`er_storage.mbt:4461` K9；`er_storage.mbt:4695` K10 | 无 |
| `ERStorage::create_with_relations_in_tx` | SW-023 | `er_storage.mbt:269` K6；`er_storage.mbt:378` K6；`er_storage.mbt:868` 点名 K4 K8；`er_storage.mbt:929` 点名 K4 K8；`er_storage.mbt:2900` K9 K7 K10；`er_storage.mbt:3084` K9 K7 K10；`er_storage.mbt:3117` K9 K7 K10；`er_storage.mbt:4461` K9；`er_storage.mbt:4695` K10 | 无 |
| `ERStorage::delete` | SW-024 | `er_storage.mbt:2900` K3；`er_storage.mbt:3084` K3；`er_storage.mbt:3117` K3；`er_storage.mbt:3720` K2；`er_storage.mbt:3884` K3；`er_storage.mbt:3966` 点名 K13；`er_storage.mbt:4005` K1 K13；`er_storage.mbt:4026` K1 K13 | 无 |
| `ERStorage::delete_beyond_cap_window_in_tx` | SW-025 | `rich_queries.mbt:1784` 点名 K13 | 无 |
| `ERStorage::delete_dispatch_idempotency_entries_in_tx` | SW-026 | `idempotency.mbt:532` 点名 | 无 |
| `ERStorage::delete_in_tx` | SW-027 | `er_storage.mbt:2900` K3；`er_storage.mbt:3084` K3；`er_storage.mbt:3117` K3；`er_storage.mbt:3720` K2；`er_storage.mbt:3884` K3；`er_storage.mbt:3966` 点名 K13；`er_storage.mbt:4005` K1 K13；`er_storage.mbt:4026` K1 K13 | 无 |
| `ERStorage::delete_relation` | SW-028 | `er_storage.mbt:2900` 点名；`er_storage.mbt:3084` 点名；`er_storage.mbt:3117` 点名；`er_storage.mbt:4695` 点名 | 无 |
| `ERStorage::delete_relation_in_tx` | SW-029 | `er_storage.mbt:2900` 点名；`er_storage.mbt:3084` 点名；`er_storage.mbt:3117` 点名；`er_storage.mbt:4695` 点名 | 无 |
| `ERStorage::ensure_record_by_key_in_tx` | SW-030 | `concurrency_primitives.mbt:1405` 点名 K4；`er_storage.mbt:269` K6；`er_storage.mbt:378` K6 | 无 |
| `ERStorage::finish_dispatch_idempotency_in_tx` | SW-031 | `idempotency.mbt:386` 点名 | 无 |
| `ERStorage::lock_global_key_in_tx` | SW-032 | `global_state.mbt:286` 点名 | 无 |
| `ERStorage::set_global_value` | SW-033 | `global_state.mbt:366` 点名 | 无 |
| `ERStorage::set_global_value_in_tx` | SW-034 | `global_state.mbt:351` 点名 | 无 |
| `ERStorage::update` | SW-035 | `er_storage.mbt:2900` 点名 K4；`er_storage.mbt:3084` 点名 K4；`er_storage.mbt:3117` 点名 K4 | 无 |
| `ERStorage::update_in_tx` | SW-036 | `er_storage.mbt:2900` 点名 K4；`er_storage.mbt:3084` 点名 K4；`er_storage.mbt:3117` 点名 K4 | 无 |
| `ERStorage::update_relation` | SW-037 | `relation_writes.mbt:649` 点名 | 无 |
| `ERStorage::update_relation_by_id` | SW-038 | `relation_writes.mbt:649` 点名 | 无 |
| `ERStorage::update_relation_by_id_in_tx` | SW-039 | `relation_writes.mbt:649` 点名 | 无 |
| `ERStorage::update_relation_in_tx` | SW-040 | `relation_writes.mbt:649` 点名 | 无 |
| `ERStorage::update_with_relations` | SW-041 | `er_storage.mbt:269` K6；`er_storage.mbt:378` K6；`er_storage.mbt:868` K8 K4；`er_storage.mbt:929` K8 K4；`er_storage.mbt:2900` 点名 K4 K9 K7 K10 K11；`er_storage.mbt:3084` 点名 K4 K9 K7 K10 K11；`er_storage.mbt:3117` 点名 K4 K9 K7 K10 K11；`er_storage.mbt:4461` K9；`er_storage.mbt:4695` K10 K11；`relation_writes.mbt:649` K9 | 无 |
| `ERStorage::update_with_relations_in_tx` | SW-042 | `er_storage.mbt:269` K6；`er_storage.mbt:378` K6；`er_storage.mbt:868` K8 K4；`er_storage.mbt:929` K8 K4；`er_storage.mbt:2900` 点名 K4 K9 K7 K10 K11；`er_storage.mbt:3084` 点名 K4 K9 K7 K10 K11；`er_storage.mbt:3117` 点名 K4 K9 K7 K10 K11；`er_storage.mbt:4461` K9；`er_storage.mbt:4695` K10 K11；`relation_writes.mbt:649` K9 | 无 |
| `ERStorage::upsert_by_key` | SW-043 | `concurrency_primitives.mbt:1060` 点名 K4；`er_storage.mbt:269` K6；`er_storage.mbt:378` K6；`er_storage.mbt:2900` 点名 K4；`er_storage.mbt:3084` 点名 K4；`er_storage.mbt:3117` 点名 K4 | 无 |
| `ERStorage::upsert_by_key_in_tx` | SW-044 | `concurrency_primitives.mbt:1060` 点名 K4；`er_storage.mbt:269` K6；`er_storage.mbt:378` K6；`er_storage.mbt:2900` 点名 K4；`er_storage.mbt:3084` 点名 K4；`er_storage.mbt:3117` 点名 K4 | 无 |
| `insert_entity_row_in_tx` | S2 | `er_storage.mbt:269` K6；`er_storage.mbt:378` K6；`er_storage.mbt:868` 点名 K4；`er_storage.mbt:929` 点名 K4 | 无 |
| `insert_entity_rows_in_tx` | S2 | `er_storage.mbt:269` K6；`er_storage.mbt:320` K6；`er_storage.mbt:378` K6；`er_storage.mbt:868` 点名 K4；`er_storage.mbt:929` 点名 K4；`er_storage.mbt:1274` 点名 K4 | 无 |
| `insert_relation_link_in_tx` | S2 | `er_storage.mbt:269` K6；`er_storage.mbt:2900` 点名 K7；`er_storage.mbt:3084` 点名 K7；`er_storage.mbt:3117` 点名 K7；`er_storage.mbt:4461` 点名 | 无 |
| `upsert_entity_row_by_key_in_tx` | S2 | `concurrency_primitives.mbt:1060` 点名 K4；`er_storage.mbt:269` K6；`er_storage.mbt:378` K6；`er_storage.mbt:2900` 点名 K4；`er_storage.mbt:3084` 点名 K4；`er_storage.mbt:3117` 点名 K4 | 无 |
| `ensure_entity_row_by_key_in_tx` | S2 | `concurrency_primitives.mbt:1405` 点名 K4；`er_storage.mbt:269` K6；`er_storage.mbt:378` K6 | 无 |

## 附录 H. 处置清单（M-02 第 8 步）

第 3 节 416 行各一行，由 `$D/disposition.py` 的规则从第 3 节与设计的决定原文派生，规则、读法与核对命令见第 1 节 (xv)。本表是计划，不是归类：「暂定类别」不约束任何角色，裁定步上照常独立裁定（设计契约 1 C 类）。已锁定的行照抄归类栏。编号写在反引号里，第 3 节行表的检索式 `^\| [A-Z]{2}-[0-9]+ ` 不会匹配本表。

处置：删除 24，改为私有 1，加闸 68，保留 4，不关闭 63，暂定 256，合计 416。裁定步：不再裁定 125，M-03 末 1，M-04 末 281，M-06 末 9，合计 416。

| 编号 | 锁定（已锁定的照抄归类栏） | 处置 | 处置出处 | 暂定类别 | 裁定步 | 裁定步的规则 |
|---|---|---|---|---|---|---|
| `TR-001` | 由声明驱动的框架写 | 不关闭 | 照抄归类栏（不关闭） | — | 不再裁定 | 规则 L1 |
| `TR-002` | 本项关闭（处置：删除） | 删除 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `TR-003` | 本项关闭（处置：删除） | 删除 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `TR-004` | 交互之内的写（属第 2、3 项） | 不关闭 | 照抄归类栏（不关闭） | — | 不再裁定 | 规则 L1 |
| `TR-005` | 交互之内的写（属第 2、3 项） | 不关闭 | 照抄归类栏（不关闭） | — | 不再裁定 | 规则 L1 |
| `TR-006` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | U1 显式清单：方法体转发到 ScheduledTriggerEngine（TR-038/TR-039，异步引擎一侧，M-04 末裁定），依据要引用它们 |
| `TR-007` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-008` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-009` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-010` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-011` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-012` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-013` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-014` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-015` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-016` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-017` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-018` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-019` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-020` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-021` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-022` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-023` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-024` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-025` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-026` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-027` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-028` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-029` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-030` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-031` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-032` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-033` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-034` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-035` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-036` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-037` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-038` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-039` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-040` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-041` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-042` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-043` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-044` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-045` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-046` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-047` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-048` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-049` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-050` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-051` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-052` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-053` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-054` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-055` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-056` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-057` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-058` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-059` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-060` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-061` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-062` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-063` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-064` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-065` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-066` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-067` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-068` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-069` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-070` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-071` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-072` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-073` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-074` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-075` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-076` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-077` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-078` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-079` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-080` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-081` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-082` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-083` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-084` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-085` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-086` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-087` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-088` | 未锁定 | 暂定 | 规则 C5 | 范围外并已登记 | M-04 末 | 规则 U6 |
| `TR-089` | 未锁定 | 暂定 | 规则 C5 | 范围外并已登记 | M-04 末 | 规则 U6 |
| `TR-090` | 未锁定 | 暂定 | 规则 C5 | 范围外并已登记 | M-04 末 | 规则 U6 |
| `TR-091` | 未锁定 | 暂定 | 规则 C5 | 范围外并已登记 | M-04 末 | 规则 U6 |
| `TR-092` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-093` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-094` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-095` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-096` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-097` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `TR-098` | 本项关闭（处置：删除） | 删除 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `TR-099` | 本项关闭（处置：删除） | 删除 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `TR-100` | 未锁定 | 暂定 | 规则 C2 | 交互之内的写 | M-06 末 | U1 显式清单：Q2：H-3 的处置（P-7 (a)）在 M-06 第 (7) 步落地；本行是该处置所改的事务内派发 |
| `TR-101` | 未锁定 | 暂定 | 规则 C2 | 交互之内的写 | M-06 末 | U1 显式清单：Q2：同 TR-100 |
| `TR-102` | 本项关闭（处置：删除） | 删除 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `TR-103` | 本项关闭（处置：删除） | 删除 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `TR-104` | 本项关闭（处置：删除） | 删除 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `TR-105` | 本项关闭（处置：删除） | 删除 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `TR-106` | 本项关闭（处置：删除） | 删除 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `TR-107` | 本项关闭（处置：删除） | 删除 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `TR-108` | 本项关闭（处置：删除） | 删除 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `TR-109` | 本项关闭（处置：删除） | 删除 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `TR-110` | 本项关闭（处置：删除） | 删除 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `TR-111` | 未锁定 | 暂定 | 规则 C2 | 交互之内的写 | M-06 末 | U1 显式清单：Q2：交给回调的作用域在 M-06 失去写方法（D-06，TR-102–TR-108） |
| `TR-112` | 由声明驱动的框架写 | 不关闭 | 照抄归类栏（不关闭） | — | 不再裁定 | 规则 L1 |
| `TR-113` | 交互之内的写（属第 2、3 项） | 不关闭 | 照抄归类栏（不关闭） | — | 不再裁定 | 规则 L1 |
| `TR-114` | 交互之内的写（属第 2、3 项） | 不关闭 | 照抄归类栏（不关闭） | — | 不再裁定 | 规则 L1 |
| `TR-115` | 交互之内的写（属第 2、3 项） | 不关闭 | 照抄归类栏（不关闭） | — | 不再裁定 | 规则 L1 |
| `TR-116` | 交互之内的写（属第 2、3 项） | 不关闭 | 照抄归类栏（不关闭） | — | 不再裁定 | 规则 L1 |
| `TR-117` | 交互之内的写（属第 2、3 项） | 不关闭 | 照抄归类栏（不关闭） | — | 不再裁定 | 规则 L1 |
| `TR-118` | 交互之内的写（属第 2、3 项） | 不关闭 | 照抄归类栏（不关闭） | — | 不再裁定 | 规则 L1 |
| `TR-119` | 交互之内的写（属第 2、3 项） | 不关闭 | 照抄归类栏（不关闭） | — | 不再裁定 | 规则 L1 |
| `TR-120` | 交互之内的写（属第 2、3 项） | 不关闭 | 照抄归类栏（不关闭） | — | 不再裁定 | 规则 L1 |
| `TR-121` | 交互之内的写（属第 2、3 项） | 不关闭 | 照抄归类栏（不关闭） | — | 不再裁定 | 规则 L1 |
| `TR-122` | 未锁定 | 暂定 | 规则 C6 | 内核跨包管道 | M-04 末 | 规则 U4 |
| `TR-123` | 未锁定 | 暂定 | 规则 C6 | 内核跨包管道 | M-04 末 | 规则 U4 |
| `TR-124` | 未锁定 | 加闸 | D-04 已知成员 | — | M-04 末 | 规则 U2 |
| `TR-125` | 未锁定 | 加闸 | D-04 已知成员 | — | M-04 末 | 规则 U2 |
| `TR-126` | 未锁定 | 加闸 | D-04 已知成员 | — | M-04 末 | 规则 U2 |
| `TR-127` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | U1 显式清单：转发行（契约 1 C 类，复评 c23）：方法体转给 TR-167 `Scheduler::propagate_with_async_hooks`（M-04 末裁定），取两者中较晚的裁定步 |
| `TR-128` | 由声明驱动的框架写 | 不关闭 | 照抄归类栏（不关闭） | — | 不再裁定 | 规则 L1 |
| `TR-129` | 由声明驱动的框架写 | 不关闭 | 照抄归类栏（不关闭） | — | 不再裁定 | 规则 L1 |
| `TR-130` | 交互之内的写（属第 2、3 项） | 不关闭 | 照抄归类栏（不关闭） | — | 不再裁定 | 规则 L1 |
| `TR-131` | 交互之内的写（属第 2、3 项） | 不关闭 | 照抄归类栏（不关闭） | — | 不再裁定 | 规则 L1 |
| `TR-132` | 由声明驱动的框架写 | 不关闭 | 照抄归类栏（不关闭） | — | 不再裁定 | 规则 L1 |
| `TR-133` | 本项关闭（处置：删除） | 删除 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `TR-134` | 本项关闭（处置：删除） | 删除 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `TR-135` | 本项关闭（处置：删除） | 删除 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `TR-136` | 本项关闭（处置：删除） | 删除 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `TR-137` | 本项关闭（处置：删除） | 删除 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `TR-138` | 本项关闭（处置：删除） | 删除 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `TR-139` | 本项关闭（处置：删除） | 删除 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `TR-140` | 未锁定 | 加闸 | D-04 已知成员 | — | M-04 末 | 规则 U2 |
| `TR-141` | 未锁定 | 加闸 | D-04 已知成员 | — | M-04 末 | 规则 U2 |
| `TR-142` | 交互之内的写（属第 2、3 项） | 不关闭 | 照抄归类栏（不关闭） | — | 不再裁定 | 规则 L1 |
| `TR-143` | 由声明驱动的框架写 | 不关闭 | 照抄归类栏（不关闭） | — | 不再裁定 | 规则 L1 |
| `TR-144` | 由声明驱动的框架写 | 不关闭 | 照抄归类栏（不关闭） | — | 不再裁定 | 规则 L1 |
| `TR-145` | 未锁定 | 暂定 | 规则 C6 | 内核跨包管道 | M-04 末 | 规则 U4 |
| `TR-146` | 未锁定 | 暂定 | 规则 C6 | 内核跨包管道 | M-04 末 | 规则 U4 |
| `TR-147` | 未锁定 | 加闸 | D-04 已知成员 | — | M-04 末 | 规则 U2 |
| `TR-148` | 未锁定 | 暂定 | 规则 C6 | 内核跨包管道 | M-04 末 | 规则 U4 |
| `TR-149` | 未锁定 | 暂定 | 规则 C6 | 内核跨包管道 | M-04 末 | 规则 U4 |
| `TR-150` | 由声明驱动的框架写（前提：3.3 的全部定属主来源加闸或钉住，D-04、D-11、D-12） | 不关闭 | 照抄归类栏（不关闭） | — | M-04 末 | 规则 L2 |
| `TR-151` | 由声明驱动的框架写（前提：3.3 的全部定属主来源加闸或钉住，D-04、D-11、D-12） | 不关闭 | 照抄归类栏（不关闭） | — | M-04 末 | 规则 L2 |
| `TR-152` | 由声明驱动的框架写（前提：3.3 的全部定属主来源加闸或钉住，D-04、D-11、D-12） | 不关闭 | 照抄归类栏（不关闭） | — | M-04 末 | 规则 L2 |
| `TR-153` | 由声明驱动的框架写（前提：3.3 的全部定属主来源加闸或钉住，D-04、D-11、D-12） | 不关闭 | 照抄归类栏（不关闭） | — | M-04 末 | 规则 L2 |
| `TR-154` | 由声明驱动的框架写（前提：3.3 的全部定属主来源加闸或钉住，D-04、D-11、D-12） | 不关闭 | 照抄归类栏（不关闭） | — | M-04 末 | 规则 L2 |
| `TR-155` | 由声明驱动的框架写（前提：3.3 的全部定属主来源加闸或钉住，D-04、D-11、D-12） | 不关闭 | 照抄归类栏（不关闭） | — | M-04 末 | 规则 L2 |
| `TR-156` | 由声明驱动的框架写（前提：3.3 的全部定属主来源加闸或钉住，D-04、D-11、D-12） | 不关闭 | 照抄归类栏（不关闭） | — | M-04 末 | 规则 L2 |
| `TR-157` | 由声明驱动的框架写（前提：3.3 的全部定属主来源加闸或钉住，D-04、D-11、D-12） | 不关闭 | 照抄归类栏（不关闭） | — | M-04 末 | 规则 L2 |
| `TR-158` | 未锁定 | 加闸 | D-11 (iv) | — | M-04 末 | 规则 U2 |
| `TR-159` | 由声明驱动的框架写（前提：3.3 的全部定属主来源加闸或钉住，D-04、D-11、D-12） | 不关闭 | 照抄归类栏（不关闭） | — | M-04 末 | 规则 L2 |
| `TR-160` | 由声明驱动的框架写（前提：3.3 的全部定属主来源加闸或钉住，D-04、D-11、D-12） | 不关闭 | 照抄归类栏（不关闭） | — | M-04 末 | 规则 L2 |
| `TR-161` | 由声明驱动的框架写（前提：3.3 的全部定属主来源加闸或钉住，D-04、D-11、D-12） | 不关闭 | 照抄归类栏（不关闭） | — | M-04 末 | 规则 L2 |
| `TR-162` | 由声明驱动的框架写（前提：3.3 的全部定属主来源加闸或钉住，D-04、D-11、D-12） | 不关闭 | 照抄归类栏（不关闭） | — | M-04 末 | 规则 L2 |
| `TR-163` | 未锁定 | 暂定 | 规则 C6 | 内核跨包管道 | M-04 末 | 规则 U4 |
| `TR-164` | 由声明驱动的框架写 | 不关闭 | 照抄归类栏（不关闭） | — | 不再裁定 | 规则 L1 |
| `TR-165` | 未锁定 | 加闸 | D-04 已知成员 | — | M-04 末 | 规则 U2 |
| `TR-166` | 未锁定 | 加闸 | D-04 已知成员 | — | M-04 末 | 规则 U2 |
| `TR-167` | 未锁定 | 加闸 | D-04 已知成员 | — | M-04 末 | 规则 U2 |
| `TR-168` | 未锁定 | 加闸 | D-04 已知成员 | — | M-04 末 | 规则 U2 |
| `HX-001` | 本项关闭（处置：保留；前提：SW-001–SW-044 加闸，M-03） | 保留 | 照抄归类栏 | — | M-04 末 | 规则 L4 |
| `HX-002` | 范围外并已登记 | 不关闭 | 照抄归类栏（不关闭） | — | 不再裁定 | 规则 L1 |
| `HX-003` | 未锁定 | 暂定 | 规则 C3 | 范围外并已登记 | M-04 末 | 规则 U5 |
| `HX-004` | 未锁定 | 暂定 | 规则 C3 | 范围外并已登记 | M-04 末 | 规则 U5 |
| `HX-005` | 未锁定 | 暂定 | 规则 C3 | 范围外并已登记 | M-04 末 | 规则 U5 |
| `HX-006` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U5 |
| `HX-007` | 未锁定 | 暂定 | 规则 C3 | 范围外并已登记 | M-04 末 | 规则 U5 |
| `HX-008` | 未锁定 | 暂定 | 规则 C3 | 范围外并已登记 | M-04 末 | 规则 U5 |
| `HX-009` | 未锁定 | 暂定 | 规则 C3 | 范围外并已登记 | M-04 末 | 规则 U5 |
| `HX-010` | 未锁定 | 暂定 | 规则 C3 | 范围外并已登记 | M-04 末 | 规则 U5 |
| `HX-011` | 未锁定 | 暂定 | 规则 C3 | 范围外并已登记 | M-04 末 | 规则 U5 |
| `HX-012` | 未锁定 | 暂定 | 规则 C3 | 范围外并已登记 | M-04 末 | 规则 U5 |
| `HX-013` | 未锁定 | 暂定 | 规则 C3 | 范围外并已登记 | M-04 末 | 规则 U5 |
| `HX-014` | 未锁定 | 暂定 | 规则 C3 | 范围外并已登记 | M-04 末 | 规则 U5 |
| `HX-015` | 未锁定 | 暂定 | 规则 C3 | 范围外并已登记 | M-04 末 | 规则 U5 |
| `HX-016` | 未锁定 | 暂定 | 规则 C3 | 范围外并已登记 | M-04 末 | 规则 U5 |
| `HX-017` | 未锁定 | 暂定 | 规则 C3 | 范围外并已登记 | M-04 末 | 规则 U5 |
| `HX-018` | 未锁定 | 暂定 | 规则 C3 | 范围外并已登记 | M-04 末 | 规则 U5 |
| `HX-019` | 未锁定 | 暂定 | 规则 C3 | 范围外并已登记 | M-04 末 | 规则 U5 |
| `HX-020` | 未锁定 | 暂定 | 规则 C3 | 范围外并已登记 | M-04 末 | 规则 U5 |
| `HX-021` | 未锁定 | 暂定 | 规则 C3 | 范围外并已登记 | M-04 末 | 规则 U5 |
| `HX-022` | 未锁定 | 暂定 | 规则 C3 | 范围外并已登记 | M-04 末 | 规则 U5 |
| `HX-023` | 未锁定 | 暂定 | 规则 C3 | 范围外并已登记 | M-04 末 | 规则 U5 |
| `HX-024` | 未锁定 | 暂定 | 规则 C3 | 范围外并已登记 | M-04 末 | 规则 U5 |
| `HX-025` | 未锁定 | 暂定 | 规则 C3 | 范围外并已登记 | M-04 末 | 规则 U5 |
| `HX-026` | 未锁定 | 暂定 | 规则 C3 | 范围外并已登记 | M-04 末 | 规则 U5 |
| `HX-027` | 未锁定 | 暂定 | 规则 C3 | 范围外并已登记 | M-04 末 | 规则 U5 |
| `HX-028` | 未锁定 | 暂定 | 规则 C3 | 范围外并已登记 | M-04 末 | 规则 U5 |
| `HX-029` | 未锁定 | 暂定 | 规则 C3 | 范围外并已登记 | M-04 末 | 规则 U5 |
| `HX-030` | 未锁定 | 暂定 | 规则 C3 | 范围外并已登记 | M-04 末 | 规则 U5 |
| `HX-031` | 未锁定 | 暂定 | 规则 C3 | 范围外并已登记 | M-04 末 | 规则 U5 |
| `HX-032` | 未锁定 | 暂定 | 规则 C3 | 范围外并已登记 | M-04 末 | 规则 U5 |
| `HX-033` | 未锁定 | 暂定 | 规则 C3 | 范围外并已登记 | M-04 末 | 规则 U5 |
| `HX-034` | 未锁定 | 暂定 | 规则 C3 | 范围外并已登记 | M-04 末 | 规则 U5 |
| `HX-035` | 未锁定 | 暂定 | 规则 C3 | 范围外并已登记 | M-04 末 | 规则 U5 |
| `HX-036` | 未锁定 | 暂定 | 规则 C3 | 范围外并已登记 | M-04 末 | 规则 U5 |
| `HX-037` | 未锁定 | 暂定 | 规则 C3 | 范围外并已登记 | M-04 末 | 规则 U5 |
| `HX-038` | 未锁定 | 暂定 | 规则 C3 | 范围外并已登记 | M-04 末 | 规则 U5 |
| `HX-039` | 未锁定 | 暂定 | 规则 C3 | 范围外并已登记 | M-04 末 | 规则 U5 |
| `HX-040` | 未锁定 | 暂定 | 规则 C3 | 范围外并已登记 | M-04 末 | 规则 U5 |
| `HX-041` | 未锁定 | 暂定 | 规则 C3 | 范围外并已登记 | M-04 末 | 规则 U5 |
| `HX-042` | 范围外并已登记 | 不关闭 | 照抄归类栏（不关闭） | — | 不再裁定 | 规则 L1 |
| `HX-043` | 本项关闭（处置：加闸） | 加闸 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `HX-044` | 范围外并已登记 | 不关闭 | 照抄归类栏（不关闭） | — | 不再裁定 | 规则 L1 |
| `HX-045` | 范围外并已登记 | 不关闭 | 照抄归类栏（不关闭） | — | 不再裁定 | 规则 L1 |
| `HX-046` | 范围外并已登记 | 不关闭 | 照抄归类栏（不关闭） | — | 不再裁定 | 规则 L1 |
| `HX-047` | 范围外并已登记 | 不关闭 | 照抄归类栏（不关闭） | — | 不再裁定 | 规则 L1 |
| `HX-048` | 范围外并已登记 | 不关闭 | 照抄归类栏（不关闭） | — | 不再裁定 | 规则 L1 |
| `HX-049` | 范围外并已登记 | 不关闭 | 照抄归类栏（不关闭） | — | 不再裁定 | 规则 L1 |
| `HX-050` | 范围外并已登记 | 不关闭 | 照抄归类栏（不关闭） | — | 不再裁定 | 规则 L1 |
| `HX-051` | 范围外并已登记 | 不关闭 | 照抄归类栏（不关闭） | — | 不再裁定 | 规则 L1 |
| `HX-052` | 内核跨包管道 | 加闸 | 照抄依据栏的处置（加能力参数） | — | 不再裁定 | 规则 L1 |
| `HX-053` | 本项关闭（处置：改为私有） | 改为私有 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `HX-054` | 本项关闭（处置：加闸） | 加闸 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `HX-055` | 本项关闭（处置：加闸） | 加闸 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `HX-056` | 交互之内的写（属第 2、3 项） | 不关闭 | 照抄归类栏（不关闭） | — | 不再裁定 | 规则 L1 |
| `HX-057` | 未锁定 | 暂定 | 规则 C3 | 范围外并已登记 | M-03 末 | 规则 U7 |
| `HX-058` | 本项关闭（处置：保留；前提：TR-098、TR-099 删除，M-06） | 保留 | 照抄归类栏 | — | M-06 末 | 规则 L2 |
| `HX-059` | 内核跨包管道 | 加闸 | 照抄依据栏的处置（加能力参数） | — | 不再裁定 | 规则 L1 |
| `HX-060` | 本项关闭（处置：删除） | 删除 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `HX-061` | 本项关闭（处置：删除） | 删除 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `HX-062` | 未锁定 | 暂定 | 规则 C1 | 范围外并已登记 | M-04 末 | 规则 U8 |
| `HX-063` | 范围外并已登记 | 不关闭 | 照抄归类栏（不关闭） | — | 不再裁定 | 规则 L1 |
| `HX-064` | 范围外并已登记 | 不关闭 | 照抄归类栏（不关闭） | — | 不再裁定 | 规则 L1 |
| `HX-065` | 范围外并已登记 | 不关闭 | 照抄归类栏（不关闭） | — | 不再裁定 | 规则 L1 |
| `HX-066` | 未锁定 | 暂定 | 规则 C1 | 范围外并已登记 | M-04 末 | 规则 U5 |
| `HX-067` | 未锁定 | 暂定 | 规则 C1 | 范围外并已登记 | M-04 末 | 规则 U5 |
| `HX-068` | 未锁定 | 暂定 | 规则 C1 | 范围外并已登记 | M-04 末 | 规则 U5 |
| `HX-069` | 未锁定 | 暂定 | 规则 C1 | 范围外并已登记 | M-04 末 | 规则 U5 |
| `HX-070` | 未锁定 | 暂定 | 规则 C1 | 范围外并已登记 | M-04 末 | 规则 U5 |
| `HX-071` | 范围外并已登记 | 不关闭 | 照抄归类栏（不关闭） | — | 不再裁定 | 规则 L1 |
| `HX-072` | 范围外并已登记 | 不关闭 | 照抄归类栏（不关闭） | — | 不再裁定 | 规则 L1 |
| `HX-073` | 未锁定 | 暂定 | 规则 C1 | 范围外并已登记 | M-04 末 | 规则 U8 |
| `HX-074` | 未锁定 | 暂定 | 规则 C1 | 范围外并已登记 | M-04 末 | 规则 U5 |
| `HX-075` | 范围外并已登记 | 不关闭 | 照抄归类栏（不关闭） | — | 不再裁定 | 规则 L1 |
| `HX-076` | 未锁定 | 暂定 | 规则 C1 | 范围外并已登记 | M-04 末 | 规则 U5 |
| `HX-077` | 未锁定 | 暂定 | 规则 C1 | 范围外并已登记 | M-04 末 | 规则 U5 |
| `HX-078` | 范围外并已登记 | 不关闭 | 照抄归类栏（不关闭） | — | M-04 末 | 规则 L4 |
| `HX-079` | 未锁定 | 暂定 | 规则 C1 | 范围外并已登记 | M-04 末 | 规则 U8 |
| `HX-080` | 本项关闭（处置：保留；前提：HX-052、TR-165–TR-168 加闸与 TR-071 的裁定，D-04，M-04） | 保留 | 照抄归类栏 | — | M-04 末 | 规则 L2 |
| `HX-081` | 本项关闭（处置：保留；前提：SW-001–SW-044 加闸，M-03） | 保留 | 照抄归类栏 | — | M-04 末 | 规则 L4 |
| `HX-082` | 未锁定 | 暂定 | 规则 C4 | 本项关闭 | M-06 末 | U1 显式清单：Q2：D-05 以 G1 删除为前提，G1 的删除在 M-05 第 (11) 步与 M-06 落地 |
| `HX-083` | 未锁定 | 暂定 | 规则 C4 | 本项关闭 | M-06 末 | U1 显式清单：Q2：同 HX-082 |
| `HX-084` | 未锁定 | 暂定 | 规则 C3 | 范围外并已登记 | M-04 末 | 规则 U5 |
| `HX-085` | 交互之内的写（属第 2、3 项；前提：TR-102–TR-108 删除，M-06） | 不关闭 | 照抄归类栏（不关闭） | — | M-06 末 | 规则 L2 |
| `HX-086` | 交互之内的写（属第 2、3 项；前提：TR-102–TR-108 删除，M-06） | 不关闭 | 照抄归类栏（不关闭） | — | M-06 末 | 规则 L2 |
| `HX-087` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-06 末 | U1 显式清单：返回的 ManagedRuntime 带两个直写转发（TR-002、TR-003，M-05 第 (11) 步删除）与 HX-082 的字段 |
| `HX-088` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | U1 显式清单：交出 OutboxEngine，其写方法（TR-025–TR-034）在 M-04 末裁定 |
| `HX-089` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | U1 显式清单：交出 ScheduledTriggerEngine，其写方法（TR-035–TR-042）在 M-04 末裁定 |
| `HX-090` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | U1 显式清单：交出 ExternalProcessEngine，其写方法（TR-015–TR-019）在 M-04 末裁定 |
| `HX-091` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | U1 显式清单：返回 ManagedWorker，其写方法（TR-022–TR-024）在 M-04 末裁定 |
| `HX-092` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `HX-093` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `HX-094` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `HX-095` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `HX-096` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `HX-097` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `HX-098` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `HX-099` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `HX-100` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `HX-101` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `HX-102` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `HX-103` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `HX-104` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `HX-105` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `HX-106` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `HX-107` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `HX-108` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `HX-109` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `HX-110` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `HX-111` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `HX-112` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `HX-113` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `HX-114` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `HX-115` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `HX-116` | 本项关闭（处置：加闸） | 加闸 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `HX-117` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U5 |
| `HX-118` | 本项关闭（处置：加闸） | 加闸 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `HX-119` | 本项关闭（处置：加闸） | 加闸 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `HX-120` | 范围外并已登记 | 不关闭 | 照抄归类栏（不关闭） | — | 不再裁定 | 规则 L1 |
| `HX-121` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `HX-122` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `HX-123` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U6 |
| `HX-124` | 范围外并已登记 | 不关闭 | 照抄归类栏（不关闭） | — | 不再裁定 | 规则 L1 |
| `HX-125` | 本项关闭（处置：删除） | 删除 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `HX-126` | 本项关闭（处置：删除） | 删除 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `SC-001` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U3 |
| `SC-002` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U3 |
| `SC-003` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U3 |
| `SC-004` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U3 |
| `SC-005` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U3 |
| `SC-006` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U3 |
| `SC-007` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U3 |
| `SC-008` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U3 |
| `SC-009` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U3 |
| `SC-010` | 未锁定 | 加闸 | D-04 本提交上已知 | — | M-04 末 | 规则 U2 |
| `SC-011` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U3 |
| `SC-012` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U3 |
| `SC-013` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U3 |
| `SC-014` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U3 |
| `SC-015` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U3 |
| `SC-016` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U3 |
| `SC-017` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U3 |
| `SC-018` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U3 |
| `SC-019` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U3 |
| `SC-020` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U3 |
| `SC-021` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U3 |
| `SC-022` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U3 |
| `SC-023` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U3 |
| `SC-024` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U3 |
| `SC-025` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U3 |
| `SC-026` | 未锁定 | 加闸 | D-11 (i) | — | M-04 末 | 规则 U2 |
| `SC-027` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U3 |
| `SC-028` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U3 |
| `SC-029` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U3 |
| `SC-030` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U3 |
| `SC-031` | 未锁定 | 加闸 | D-11 (i) | — | M-04 末 | 规则 U2 |
| `SC-032` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U3 |
| `SC-033` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U3 |
| `SC-034` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U3 |
| `SC-035` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U3 |
| `SC-036` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U3 |
| `SC-037` | 未锁定 | 加闸 | D-04 本提交上已知 | — | M-04 末 | 规则 U2 |
| `SC-038` | 未锁定 | 加闸 | D-04 本提交上已知 | — | M-04 末 | 规则 U2 |
| `SC-039` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U3 |
| `SC-040` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U3 |
| `SC-041` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U3 |
| `SC-042` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U3 |
| `OV-001` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U3 |
| `OV-002` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U3 |
| `OV-003` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U3 |
| `OV-004` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U3 |
| `OV-005` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U3 |
| `OV-006` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U3 |
| `OV-007` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U3 |
| `OV-008` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U3 |
| `OV-009` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U3 |
| `OV-010` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U3 |
| `OV-011` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U3 |
| `OV-012` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U3 |
| `OV-013` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U3 |
| `OV-014` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U3 |
| `OV-015` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U3 |
| `OV-016` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U3 |
| `OV-017` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U3 |
| `OV-018` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U3 |
| `AD-001` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U3 |
| `AD-002` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U3 |
| `AD-003` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U3 |
| `AD-004` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U3 |
| `AD-005` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U3 |
| `AD-006` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U3 |
| `AD-007` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U3 |
| `AD-008` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U3 |
| `AD-009` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U3 |
| `AD-010` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U3 |
| `AD-011` | 未锁定 | 暂定 | 规则 C7 | 由声明驱动的框架写 | M-04 末 | 规则 U3 |
| `SW-001` | 本项关闭（处置：加闸） | 加闸 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `SW-002` | 本项关闭（处置：加闸） | 加闸 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `SW-003` | 本项关闭（处置：加闸） | 加闸 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `SW-004` | 本项关闭（处置：加闸） | 加闸 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `SW-005` | 本项关闭（处置：加闸） | 加闸 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `SW-006` | 本项关闭（处置：加闸） | 加闸 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `SW-007` | 本项关闭（处置：加闸） | 加闸 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `SW-008` | 本项关闭（处置：加闸） | 加闸 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `SW-009` | 本项关闭（处置：加闸） | 加闸 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `SW-010` | 本项关闭（处置：加闸） | 加闸 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `SW-011` | 本项关闭（处置：加闸） | 加闸 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `SW-012` | 本项关闭（处置：加闸） | 加闸 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `SW-013` | 本项关闭（处置：加闸） | 加闸 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `SW-014` | 本项关闭（处置：加闸） | 加闸 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `SW-015` | 本项关闭（处置：加闸） | 加闸 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `SW-016` | 本项关闭（处置：加闸） | 加闸 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `SW-017` | 本项关闭（处置：加闸） | 加闸 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `SW-018` | 本项关闭（处置：加闸） | 加闸 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `SW-019` | 本项关闭（处置：加闸） | 加闸 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `SW-020` | 本项关闭（处置：加闸） | 加闸 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `SW-021` | 本项关闭（处置：加闸） | 加闸 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `SW-022` | 本项关闭（处置：加闸） | 加闸 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `SW-023` | 本项关闭（处置：加闸） | 加闸 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `SW-024` | 本项关闭（处置：加闸） | 加闸 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `SW-025` | 本项关闭（处置：加闸） | 加闸 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `SW-026` | 本项关闭（处置：加闸） | 加闸 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `SW-027` | 本项关闭（处置：加闸） | 加闸 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `SW-028` | 本项关闭（处置：加闸） | 加闸 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `SW-029` | 本项关闭（处置：加闸） | 加闸 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `SW-030` | 本项关闭（处置：加闸） | 加闸 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `SW-031` | 本项关闭（处置：加闸） | 加闸 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `SW-032` | 本项关闭（处置：加闸） | 加闸 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `SW-033` | 本项关闭（处置：加闸） | 加闸 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `SW-034` | 本项关闭（处置：加闸） | 加闸 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `SW-035` | 本项关闭（处置：加闸） | 加闸 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `SW-036` | 本项关闭（处置：加闸） | 加闸 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `SW-037` | 本项关闭（处置：加闸） | 加闸 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `SW-038` | 本项关闭（处置：加闸） | 加闸 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `SW-039` | 本项关闭（处置：加闸） | 加闸 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `SW-040` | 本项关闭（处置：加闸） | 加闸 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `SW-041` | 本项关闭（处置：加闸） | 加闸 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `SW-042` | 本项关闭（处置：加闸） | 加闸 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `SW-043` | 本项关闭（处置：加闸） | 加闸 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `SW-044` | 本项关闭（处置：加闸） | 加闸 | 照抄归类栏 | — | 不再裁定 | 规则 L1 |
| `SN-001` | 范围外并已登记 | 不关闭 | 照抄归类栏（不关闭） | — | 不再裁定 | 规则 L1 |
| `SN-002` | 范围外并已登记 | 不关闭 | 照抄归类栏（不关闭） | — | 不再裁定 | 规则 L1 |
| `SN-003` | 范围外并已登记 | 不关闭 | 照抄归类栏（不关闭） | — | 不再裁定 | 规则 L1 |
| `SN-004` | 范围外并已登记 | 不关闭 | 照抄归类栏（不关闭） | — | 不再裁定 | 规则 L1 |
| `SN-005` | 范围外并已登记 | 不关闭 | 照抄归类栏（不关闭） | — | 不再裁定 | 规则 L1 |
| `SN-006` | 范围外并已登记 | 不关闭 | 照抄归类栏（不关闭） | — | 不再裁定 | 规则 L1 |
| `SN-007` | 由声明驱动的框架写 | 不关闭 | 照抄归类栏（不关闭） | — | 不再裁定 | 规则 L1 |
