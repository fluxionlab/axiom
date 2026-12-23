# 第 55 圈 B 路：收回对应表与计算图，内核认出自己的钩子

起点 `ee694b70`。账本 N-235 (3)、N-238、N-248。首次验收之后的返工写在第 9 节，前面各节的数字是首次交验时的。人口行的内容写在 `derive-changes.txt`。

## 1. 提交

| 提交 | 内容 |
|---|---|
| `12de7a84`、`6d8ffb3a`、`d1d86c78` | 红测试：甲、乙、丙。最后一个里有两种情形本来就成立 |
| `11c69bf8` | 甲：映射只经带能力的访问器；`carry.py` 加一条还原规则 |
| `889770a9` | 乙：`build_source_map()` 每次新算，`Scheduler.source_map` 私有 |
| `475a9c84` | 丙：引擎经 `register_engine_hook` 登记 |
| `faeb4a96` | 丁：删 `schema_declares_async_computation_on` |
| `7991870b` | 只有测试与本目录的脚本：丙的规则在计算运行的每一处都试，没有登记过的钩子一块 |
| `6e7fb49e` | 丙，N-238 的红测试：一块改期望，一块新加 |
| `901105fd` | 丙，N-238：钩子让出之后才拒绝。改到行为的最后一次提交 |
| 证据的提交与 `0fc3ead1` | 文档与证据；`0fc3ead1` 改两处公开说明的注释，使它们与 N-238 一致 |
| `d389abb9`、`fc38b513` | 甲的返工，见第 9 节：红测试；`from_schema` 算出的映射自己拥有全部可变部分 |
| 其后 | 只有文档与证据，没有再改产品代码 |

台账两条：`docs/escaped-defects/2026-12-24-the-kernel-hands-out-the-mapping-and-the-graph-it-runs-by.md`（甲与乙同一个根因，写在一条里）、`docs/escaped-defects/2026-12-24-the-engine-that-keeps-timers-is-taken-for-a-hook-of-the-application.md`（丙）。

## 2. 做法与取舍

**甲。** `ERStorage.table_map` 私有，`ERStorage::table_map` 与 `ComputationContext::table_map` 都要 `@kernel.Cap`。产品与测试里的读取由普查的脚本改写，约 330 行，只加能力。红测试的正文没有改，取映射的两个辅助函数改用 `from_schema`。改过之后它只说明应用改自己的一份不影响内核，在旧代码上也通过；守住这一条的是接口，见第 4 节的外部模块。

不带能力还有没有别的路：`tests/roads.py` 从接口文件找一切能到达映射或它各部分的公开字段、返回值与回调参数，输出 `roads.txt`。不带能力的只剩 `EntityToTableMap::from_schema`。它每次新算一份，与内核的那份、与 schema 都不共用任何可以原地改的东西（返工之后，`shared.txt`）。首次交验时这里写「只共用声明里约束的 `where_clause`」，不对：那时共用六处，还有视图的 `join_pairs` 与检查约束的表达式。

**乙。** 新算的一张由调度器自己的句柄与同一个 schema 算出，与内核的那张相等。内置句柄每次交出新的名字数组；应用自己写的句柄若交出它留着的数组，两张图会共用它，但内核建好图之后不再读这些数组。

**丙。**

- 钩子的数组换成包内的 `RuntimeHooks`，每一项记下它是不是内核的引擎。记号由登记的入口给，不由钩子自己说：让 `RuntimeHook` 多一个方法来答，应用包着引擎的钩子转发一下就冒充了。
- 引擎运行时，外面那次写不放开轮次，别的操作照常排队；它照样得到自己的里层上下文。应用的钩子走 `run_inside`。
- 应用的钩子让出之后才拒绝外层（N-238）。没有另起任务：写在进入钩子之前本来就把轮次交给排队的第一个，那一步只把它放进待运行队列。它得到运行时自己判断：钩子还在运行，就是钩子让出过，记下并拒绝；钩子已经结束而从未让出，就把轮次还回去，按原来的次序排到那次写后面。这样少一个任务，也不用管它的取消与错误。
  - 凭什么（`~/.moon/lib/core/async` 源码，native 与 js 用同一份协程调度）：`Mutex::release` 唤醒排队的第一个，唤醒只是进队，协程一个跑到让出才轮到下一个。所以钩子一让出，排队的第一个必定在钩子恢复之前运行，不会一直等。
  - 反方向在 js 上有一处例外：钩子里调用 `Promise::from_async` 会当场跑一轮调度，别的任务在钩子没有让出时就运行了。结果是排队的被拒绝，与让出时相同，不会写进进行中的写里面。试过（`probes/js-round-inside-the-hook.diff.txt`）。
  - 取消、抛错、最后才让出：三种结束方式 × 让出与否，都有测试。
- 没有登记过的钩子（直接交给 `ComputationContext::new`、`Scheduler::propagate`、`Scheduler::initialize_all`）一律算应用的。记号丢了，结果是多拒绝，不是挂住。
- `Scheduler::propagate_with_async_hooks` 与 `initialize_all_with_async_hooks` 收为包内：它们要收带记号的钩子，那个类型是包内的，而包外没有人调它们。另一种做法是公开这个类型、改两个签名，公开面反而更大。
- 逐个确认走新入口的三个引擎：只有 `ScheduledTriggerEngine` 实现了 `on_schedule_timer`，它比较两份 schema，核对请求，发 `_ScheduledTrigger_` 上的一条查询与一条写。时刻取自上下文，不问应用给的 `Clock`。`OutboxEngine` 与 `ExternalProcessEngine` 用缺省的空实现。`AsyncComputationEngine` 登记的是另一种钩子，没有这个方法。唯一到得了应用代码的地方是应用自己实现的数据库驱动，与任何一条语句相同。

**丁。** 只删。`population.md` 第 4 节点名它的一行说的是它在 `0a81e35` 上还不存在，仍然成立，所以没有改；HX-142 改写。

**还原规则。** `carry.py` 的 rule 3：`.table_map()` 读作 `.table_map`。另把只因能力参数而断成几行的调用链接回去：规则 2 去掉能力之后，`let cap = @kernel.Cap::mint()` 一句成了半句，`moon fmt` 读不了那个文件，断行就留着（`src/migration/computation_writes.mbt`）。正反对照 `tests/carry-controls.sh`，输出 `carry-controls.txt`。

## 3. 接口的差异

`src/runtime/pkg.generated.mbti`、`src/storage/pkg.generated.mbti`，两个目标相同：

| 行 | 组 |
|---|---|
| storage：`-  table_map : EntityToTableMap`；`+pub fn ERStorage::table_map(Self, @kernel.Cap) -> EntityToTableMap` | 甲 |
| runtime：`ComputationContext::table_map(Self)` → `(Self, @kernel.Cap)` | 甲 |
| runtime：`-  source_map : ComputationSourceMap`（`Scheduler` 的字段） | 乙 |
| runtime：`+pub fn Controller::register_engine_hook(Self, @kernel.Cap, &RuntimeHook) -> Unit` | 丙 |
| runtime：`-pub async fn Scheduler::initialize_all_with_async_hooks(…)`、`-pub async fn Scheduler::propagate_with_async_hooks(…)` | 丙，收为包内 |
| runtime：`-  "moonbitlang/core/ref"`（引入一行） | 丙，只有上面那个签名用到它 |
| runtime：`-pub fn schema_declares_async_computation_on(@core.Schema, String) -> Bool` | 丁 |

## 4. 红与绿

都是测试失败，不是编译失败；native 与 js 相同，每块两种数据库。脚本 `tests/proofs.sh`，输出 `proofs.txt`。修复之后都通过。

| 组 | 测试 | 修复前的代码 | 结果 |
|---|---|---|---|
| 甲 | `the mapping *`，3 块，`d1d86c78` 时的样子 | `ee694b70` | 3 块都红 |
| 乙 | `the graph a controller*` | `ee694b70` | 红 |
| 丙 | `timers set at once*`，2 块 | `ee694b70` | 2 块都红 |
| 丙 | `a timer: the context*`，2 块 | `ee694b70` | 1 块红；没有登记过的钩子一块本来就成立，守修复带来的风险 |
| 丙，N-238 | `a write inside a write: those that wait*` | `7991870b` | 红 |
| 丙，N-238 | `timers set at once: also*` | `7991870b` | 红 |

甲修复之后，应用的代码拿不到映射，由外部模块证明（在 `7991870b` 上跑的，此后 `.mbti` 没有变，`roads.txt` 同此）：`tests/outsider.sh`，输出 `outsider.txt`。九种写法（映射六种、计算图一种、登记入口两种）在本步的代码上两个目标都编译不过，改用 `from_schema` 的写法编译得过；在 `ee694b70` 上映射的四种与计算图的一种编译得过。

丁没有行为：编译通过，`src` 里检索不到这个名字。

## 5. 变体

每个变体去掉一条规则，两个目标各跑守它的测试，全部变红；例外只有 R22，只在 native 上变红，与上一步相同。「does not end」是测试等到限时为止，算红。命令（仓库根目录，克隆在一个空目录里）：

`lockf -k <锁> bash docs/write-surface-closure/evidence/cycle-55/lane-b-table-map/tests/variants.sh $PWD 901105fd <空目录> <变体>…`；名字用 `python3 -B …/tests/variant.py list` 列出。

结果在 `variants.txt`，分两次跑：前一半在 `7991870b` 上，是上一步的 R01 至 R36、本步的 T1 至 T7、P2、I1 至 I5，与 `M-ComputationContext.schedule_timer`；N-238 改了规则之后，碰到这条规则的在 `901105fd` 上重跑，以重跑的为准。

R06、R07、R13、R31、R32、R33 去掉的规则与上一步相同，文字按现在的代码在本目录的 `tests/variant.py` 里重写；拿上一步的脚本在这里跑会报「0 places」，那不是退步。

`variants.sh` 里的限时只停得了 `moon`，停不了它起的测试进程。交回之前查出 4 个这样留下的，已停；脚本随后补上，挂住的变体跑完就停掉在本克隆里构建出来的测试进程。

| 组 | 变体 | 去掉的规则 |
|---|---|---|
| 甲 | I1、I2、I3 | 上下文的访问器要能力；字段私有；存储的访问器要能力。去掉之后包外的攻击又编译得过 |
| 乙 | T1、I4 | 交出新算的一张；字段私有 |
| 丙 | T2、T7 | 引擎算内核的；引擎走自己的入口 |
| 丙 | T3、T4 | 应用的钩子、没有登记过的钩子不算内核的 |
| 丙 | T5、T6 | 另造上下文与 setup 时记号不丢 |
| 丙 | I5 | 登记入口要能力 |
| 丙，N-238 | G1、G2、G3 | 从未让出的不拒绝；轮次早到的再等一次；让出过的记住，后来轮到的也拒绝 |
| 卡片 5 | P2、P5 | 收回轮次不受取消影响；轮次回来之前不放行 |

## 6. 检查

在 `901105fd` 上，此后只改文档与注释：

| 检查 | 结果 | 输出 |
|---|---|---|
| `moon info && moon fmt`、`moon check --deny-warn` 两个目标 | 没有改动，没有警告；接口的差异就是第 3 节那些；`moon info` 按 native 与 js 各跑一遍，`.mbti` 都不变 | |
| 整包，native 与 js 各一遍 | native 1370/1371，js 1338/1338。失败的是 `computation_context_kept_test.mbt` 靠 100 毫秒的那一块。它在 native 上两遍（`7991870b`、`901105fd`）都失败，文字不同：第一遍是派发报 `BusinessTransactionBoundary`，第二遍是 PostgreSQL 上回调「没有到」。这一块用 `with_timeout_opt(100, …)` 限时，第二种就是时限先到；第一种的由来没有查。单独重跑，两次、两个目标都全过；这个文件本步没有改 | `full.txt` |
| 不带能力的路 | 只剩 `from_schema`、`ComputationSourceMap::build*` 与 `build_source_map`，都是新算的 | `roads.txt` |
| 还原规则的正反对照，115 行已裁的 | 只做对应表一步：旧规则多报 52 行，新规则多报 0 行；把读取改名、改成别的调用：各多报 39 行 | `carry-controls.txt` |
| 改到的声明 | 213 个；去掉只变了取映射的写法的，41 个 | `changed-declarations.txt`、`changed-declarations-normalised.txt` |
| 人口文件重新生成；`positions.py` | 相同，违例 0；115 行，错误 0 | |
| 新测试文件登记 | 106 个，各恰好一行 | |

还原规则能分辨的只有 `8efac751` 时还能沿用的 84 行，另外 31 行本来就要重裁。

在真实的提交上（`ee694b70` 与 `0fc3ead1`，新规则）：要重裁的从 94 行到 97 行，多出 TR-026、TR-027（引到 `Controller::register_hook`）与 TR-096（引到 `Controller` 与 `Controller::new`），都是丙改的，甲与乙没有带来一行。94 行里也有引到本步改过的声明的，见 `derive-changes.txt` 第 3 条。

改到的声明的命令：`python3 -I docs/write-surface-closure/evidence/cycle-55/lane-b-half-write/tests/changed_declarations.py ee694b70 901105fd`；还原之后的：`bash docs/write-surface-closure/evidence/cycle-55/lane-b-table-map/tests/changed-normalised.sh ee694b70 901105fd <空目录>`。

## 7. 升级说明

- 应用不再能从计算的上下文、也不能从存储拿到内核的表映射。要看表名、列名、一个名字是不是关系、有哪些受管索引，用 `EntityToTableMap::from_schema(schema)` 自己算一份；在计算里 schema 是 `ctx.schema()`，在钩子里是 `storage.schema`。算一份要走遍整个 schema，反复用的留着。
- `Controller::build_source_map()` 交出的是一份新算的图，改它不影响内核；每次调用都重新算。
- `Scheduler::initialize_all_with_async_hooks`、`Scheduler::propagate_with_async_hooks` 不再公开，改用 `Scheduler::initialize_all`、`Scheduler::propagate`。
- `Scheduler.source_map` 不再公开。要看图用 `Controller::build_source_map()`。
- 计时器，取代 `../lane-b-half-write/proposal.md` 第 7 节里 `on_schedule_timer` 的一条：
  - 控制器上只有经 `attach` 挂上的内置引擎时，同一个计算里平行的任务照常排队：同时设几个计时器、同时读写都行，两种数据库一样。
  - 应用自己用 `register_hook` 登记了钩子的，那个钩子的 `on_schedule_timer` 运行时，设计时器的那个计算的上下文在那个钩子让出之后一律立即被拒绝，读也是，先在排队的也是；钩子要用它收到的那个上下文。改法是在同一个计算里一个接一个地做。
  - 应用的钩子一次都没有让出就结束的，对平行的任务没有影响。没有实现这个方法的钩子都是这样，所以只为别的事登记的钩子不必改。会不会让出要看钩子等不等什么：同一条语句，在 PostgreSQL 上让出，在 SQLite 上不让出，所以自己写库的钩子在两种数据库上可以不同。js 上在钩子里调用 `Promise::from_async` 算让出。
  - 把引擎直接交给 `register_hook`，或包一层再转给它，算应用的钩子。要排队就用 `attach`。

## 8. 请主 agent 登记或定

1. 第 7 节的升级说明。
2. 因本步新增要重裁的三行：TR-026、TR-027、TR-096。`derive-changes.txt` 第 3 条点到的其余已裁行，由裁定的人看：HX-078 退回未决的一句，它的障碍没有了；TR-145 的依据；引到 `register_hook`、`initialize_all_with_async_hooks`、`propagate_with_async_hooks` 的各行。
3. js 上 `Promise::from_async` 的例外（第 2 节），我认为不必另处理。
4. 不在本次范围，照实列出：survey.md 第 4 节的 C、D、F 三条没有做。schema 自己仍可以原地改（OOS-09），后果见第 9 节。

没有验证的：

- `ci.sh` 没有跑，由验收者在与 A 路的试合上跑。
- 与 A 路没有试合过。
- 引擎的 `on_schedule_timer` 不运行应用的代码，是读码确认的；应用自己实现的数据库驱动不在内。

## 9. 返工：映射自己拥有它的全部可变部分（N-248 的卡片 1）

**改了什么。** 只改 `src/storage/table_map.mbt`。`from_schema` 在返回之前，把每个实体与关系的约束和索引里的 `where_clause`、`check_expr` 换成自己的深拷贝；视图条件在 `bool_exp_to_match_exp` 里转成映射自己的形状时，连接键一并复制。拷贝函数把每个构造子都写出来，不用通配，以后加一种，编译器会要求在这里想到它。四个新函数都是私有的，`.mbti` 与 `87702f60` 相同。

`src/runtime/protocol.mbt` 里已有一个同样作用的 `detached_json`，是私有的；两个包共用一个就要公开，所以没有共用。

**红与绿。** `src/kernel_map_changed_by_the_application_test.mbt` 新增两块，红测试在 `d389abb9`，修复在 `fc38b513`：

| 测试 | 目标 | `87702f60` 上 | 修复之后 |
|---|---|---|---|
| 应用改自己的一份的条件：连接键、检查表达式、唯一约束与唯一索引的条件的值，各在建表之前与计算里改，加不改的对照；SQLite 与 PostgreSQL | native、js | 失败在断言上 | 通过 |
| 走遍对象图：内核的映射与应用的一份、与 schema 共用的数组和 Map；映射与自己比作对照 | 只有 js | 失败在断言上 | 通过 |

约束与索引的条件的值，在计算里改不出差别：表已经建好，运行时只在几条约束同时冲突、要选报哪一条时读它。它的红在建表之前那一格。

**共用的可变容器。** 验收者的探针在 `fc38b513` 上：149 个容器，与另一份、与 schema 共用的都是 0，改之前是 6（`shared.txt`）。两边仍共用一些不能原地改的对象。本步的测试用另一个更大的 schema，条件里带对象与数组值，容器 200 个以上，也是 0。对象图只在 js 上走得到；native 编译的是同一份源码，由行为测试守住三类里的每一类。

**经 `ctx.schema()` 或 `ctrl.schema` 改这几处。** 用探针改 schema 自己的条件（`probes/schema-changed_test.mbt.txt`，命令 `bash …/tests/schema-changed.sh <提交> <空目录>`，在仓库根目录跑，输出 `schema-changed.txt`），两种数据库、两个目标相同：

| | 改之前 `d389abb9` | 修复之后 `fc38b513` |
|---|---|---|
| 内核正在用的映射 | 跟着变 | 不变 |
| 写下、拒绝与派生的行 | 不照声明；例外是约束与索引的条件的值在建表之后改，看不出差别 | 照声明 |
| 之后再用 `from_schema` 算的一份 | 跟着变 | 跟着变 |

经 schema 改检查约束的表达式、约束与索引的 `where_clause`，影响不到已经造好的控制器的写、拒绝与传播。改视图的 `join_pairs`，影响不到它的写、拒绝与视图查询；但调度器此后若重新算图（`setup`、`reset_scheduler()`），派生的行可能缺失，而派发照常提交（续验的卡片 2，`../lane-b-table-map-acceptor/rework/`）。schema 自己仍可以改：在造控制器之前改，内核从一开始就照改过的来；造好之后改，后来才从它算的都照改过的来，读码看到的有应用自己再算的映射、`build_migration_manifest`、`build_source_map()` 新算的图。这些归 OOS-09，由主 agent 登记。schema 的别的部分（属性的默认值、计算的声明等）没有试。

**变体。** D1 至 D8，各让一类条件仍与 schema 共用，在 `fc38b513` 上：js 上全部变红；native 上 D1、D3 至 D7 变红，D2（`NotExists` 的连接键）与 D8（值里的数组与对象）没有变红，这两条只有 js 的对象图测试守着。`variants.txt` 末尾。

**检查。**

| 检查 | 结果 | 输出 |
|---|---|---|
| `moon check --deny-warn`、`moon info`（native 与 js）、`moon fmt` | 没有警告，没有改动；`.mbti` 与 `87702f60` 相同 | |
| 整包，native 与 js 各一遍 | native 1372/1372，js 1340/1340。上两遍在 native 上失败的那一块（`computation_context_kept_test.mbt`）这次通过，它的由来仍没有查 | `full.txt` |
| 要重裁的已裁行（`ee694b70` 与 `fc38b513`） | 94 行到 97 行，多出的仍是 TR-026、TR-027、TR-096，返工没有带来一行 | |
| 人口文件重新生成；`positions.py`；新测试文件登记 | 相同，违例 0；115 行，错误 0；106 个，各恰好一行 | |
| 改到的声明 | 这次 6 个，都在 `src/storage/table_map.mbt`：改了 `bool_exp_to_match_exp`、`EntityToTableMap::from_schema`；新的私有函数 `own_json`、`own_bool_exp`、`own_scalar_expr`、`own_conditions`。从 `ee694b70` 起共 219 个，还原之后 47 个 | `changed-declarations.txt`、`changed-declarations-normalised.txt` |

没有验证的：`ci.sh` 没有跑，由验收者跑；与 A、D 两路没有试合过。
