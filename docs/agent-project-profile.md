# Axiom 项目画像

## 1. 项目定位

`fluxionlab/axiom` 是用 MoonBit 1.0 写的**声明式业务框架**。使用者（业务后端开发者与 AI 编码智能体）声明有哪些数据、谁能发起什么、一件事发生后哪些行怎样变；框架在应用启动时检查整份声明，再把每一次派发编译成参数化 SQL，在一个数据库事务里执行。

- **解决的问题**：手写后端把业务不变量散在服务层、手写 SQL、缓存与补偿代码里，并发一高、模块一多就悄悄写错。Axiom 的目标是**写错了就不成立**：能在启动时看出来的错，应用根本打不开；看不出来的，在事务里中止并回滚，不留下错的数据。
- **只强制拒绝三类错**：悄悄写错数据、泄露数据、并发出错。其余问题只进声明清单（`listing`），不拦人。拒绝一份正确的声明是框架的缺陷，与放过一份错误的声明同样要修。
- **架构方向**：
  1. **规则属于实体**。一行怎样出生、怎样转移、哪些列由别的行派生，都由它自己的实体声明。声明实体的模块持有这个实体的写手；别的模块只能引用模块导出的、有名字的转移，给它绑定起因、填参数。「谁可以发起」写在交互上。
  2. **分层执行**。一次派发分成若干层：同一层的规则都读这一层开始时的数据，算完一起落；落下的变化引出下一层。同一层里几条规则碰到同一行时，按目标实体声明的次序逐条折叠；没有声明次序又会得出不同结果的，启动时拒绝。约束在提交前由数据库核对。
  3. **锁由声明推出**。每种派发要锁哪些行、什么次序、多强，启动时从声明算好；运行时不临时加锁。隔离级别固定为读已提交，靠锁保证结果等于某个先后次序。
  4. **一份声明，两种数据库、两个目标**。SQLite 与 PostgreSQL、`native` 与 `js` 的结果必须相同。
- **权威规则与文档**：
  - `AGENTS.md`：命令速查与安全红线。
  - 本文：架构边界、包职责、工程约束。
  - `.agents/skills/escaped-defect/SKILL.md` 与 `docs/escaped-defects/`：缺陷处理协议与缺陷台账。
  - `docs/architecture/` 下现有的几份 v2 文档写的是**旧内核**，只作历史参考，与本文冲突时以本文和源码为准。

## 2. 功能目标

### 2.1 业务概念

- **实体与列**：标量、精确小数、引用、状态机、JSON 结构、对象存储引用、单号。列默认写入后不再变，要变的须声明为可变。唯一键、检查约束、进入某状态的条件（门）与列写在一起。
- **派生列与派生行**：计数、合计、最新、最早等由数据源推出的值，只有框架能写。
- **起因**：交互（人或系统发起）、别的行出生或改变或进入某状态、定时器到期、外部过程的答复。
- **规则步**：在某个实体的行上，分情形地改列、转移状态、生出或删除行、拒绝、跳过。
- **交互**：载荷、谁可以发起、决策（发起者当场要的判断与回答）。事务里拿到锁以后会再验一次发起者的资格。
- **外部过程与定时器**：请求与业务写入同一事务落库；答复带代次，过时的答复不会写回。
- **读取**：查询声明里写明谁能看哪些行、哪些列；机密列与个人数据没有权限就看不到。
- **应用外壳**（`src/app`）：打开、派发、提问、等待变化、对象存取、运行后台循环、关闭。
- **测试门面**（`src/trial`）：可控时钟、直接放种子行、模拟外部答复，只能在测试里导入。

### 2.2 非目标

- 只支持 SQLite 与 PostgreSQL。
- 不提供 HTTP 网关、界面、外部任务的执行器；外部世界经外部过程端口对接。
- 不依赖 `fluxionlab/delta`、`fluxionlab/facet`。
- 在线迁移目前只有旧内核有；新引擎没有，数据库结构变了就重建。

## 3. 技术目标

- **正确优先于兼容**。没有需要保留的历史数据与外部接口承诺；设计上更正确时直接改，不留兼容层、不留两套写法。
- **行为一致**：同一份声明在两种数据库、两个目标上的结果、拒绝的代码、清单文字一致。
- **SQL 条数只随层数与规则数变**，不随行数变。成批的行用集合语句读写，不逐行来回。
- **没有全局可变状态**：声明是不可变的值，经 `App::open` 显式组装，不建登记表。
- **`native` 上没有循环回收**：结构与闭包之间不成引用环，图用数组下标或名字表示。
- **无 FFI 的包**（`src/model`、`src/internal/{plan,check,words,listing,locks,order,eval,derive,digest,code,text,kernel}` 等，以 `scripts/ci.sh` 的清单为准）还要通过 `wasm-gc`。

## 4. 代码职责

模块名 `fluxionlab/axiom`，源码在 `src/`。仓库里目前有两套：

**新引擎（今后唯一的一套）**

| 包 | 职责 |
|---|---|
| `src/model` | 应用写声明用的全部类型与函数；把声明变成 `plan` 里的数据 |
| `src/app` | 应用外壳：打开、派发、提问、循环 |
| `src/trial` | 测试门面，只能在 `test`／`wbtest` 导入 |
| `src/internal/plan` | 声明的数据形式：实体、规则、起因、查询、锁计划 |
| `src/internal/check` | 启动检查：能拒绝的全部在这里，每条检查有固定代号 |
| `src/internal/words`、`listing` | 把声明说成人能读的话；声明清单 |
| `src/internal/locks` | 从声明推出每种派发的锁计划 |
| `src/internal/order` | 同一层里一条规则可能做什么、哪两条相碰而要写明先后；行从哪里来由调用方回答 |
| `src/internal/eval`、`derive` | 表达式求值；派生列的增量与重算 |
| `src/internal/engine` | 一次派发的执行：分层、折叠、派生、检查、重放 |
| `src/internal/land` | 写库：建表、约束、集合写入、事件与变更记录、擦除 |
| `src/internal/read` | 读库：查询、可见性、分页、等待、重放时的读 |
| `src/internal/outside` | 外部过程、收件与发件、定时器、后台循环 |
| `src/internal/{run,hold,given,code,digest,trial,random}` | 运行环境与中止方式；取锁；载荷；业务代码的装入；摘要；测试探针；随机数 |
| `src/internal/examples/**` | 新引擎的例子与验收测试（只有测试代码） |

**两套共用**：`src/driver`（数据库驱动，全部 C-FFI 与 JS `extern` 只在这里）、`src/internal/kernel`（能力类型 `Cap`：带它的公开函数只有本模块调用得到）、`src/internal/text`（JSON 文本读写）。

**旧内核（待删，只作对照，不再加功能）**：根包 `src/*.mbt`、`src/core`、`src/storage`、`src/runtime`、`src/computations`、`src/async_computations`、`src/migration`、`src/write_model_prototype`，以及只给它们用的 `src/internal` 子包。

**不允许**：

- 新引擎依赖旧内核，或旧内核依赖新引擎。
- `src/internal/engine`、`land`、`read`、`outside` 被 `model`、`plan`、`check` 反向依赖（依赖方向以各 `moon.pkg` 为准，单向无环）。
- 能写库、能拿到驱动的公开函数不带 `@kernel.Cap`；`Cap` 出现在公开的返回值、字段或回调里。
- 在 `src/driver` 之外写 FFI；在 `@text` 之外读写 JSON 文本。

## 5. 编码与修改原则

1. **改根因**。不拿整表读进内存冒充 SQL 下推，不吞异常，不按测试写特例。
2. **缺陷走协议**：先弄清根因，用 `bash scripts/escape-proof.sh <包> <修复前提交> [测试过滤]` 证明修复前在目标断言失败、修复后通过，在 `docs/escaped-defects/` 记一条。只涉及设计取舍的走协议里的决定档。
3. **接口文件**：`pkg.generated.mbti` 由 `moon info` 生成，不手改。提交前跑 `moon info && moon fmt` 并看差异；`native` 与 `js` 的接口必须相同。
4. **MoonBit 写法**：只用 `moon.mod`、`moon.pkg`；代码块以 `///|` 分隔；黑盒测试 `*_test.mbt`，白盒测试 `*_wbtest.mbt`，测试里的辅助类型加 `priv`；可失败的函数用具名 `suberror`。
5. **数据**：SQL 参数一律绑定，标识符经方言转义；精确数量用精确小数，不用浮点；时间是毫秒整数，经可注入的时钟读取；随机测试用固定种子，失败时打印种子。
6. **用语**：错误信息、注释与文档用完整、自解释的话，写清哪一处声明、为什么不成立、可以怎样改。仓库是公开的：不写下游业务的名字、本机路径与任务内部代号；例子用中性的场景。
7. **删除优先**：一项能力没有真实用处、或规则难写难懂时，先考虑删掉或简化，再考虑补条文。

## 6. 调研入口

- 声明能写什么：`src/model/pkg.generated.mbti`；怎样写：`src/internal/examples/**`、`src/internal/engine/*_test.mbt`。
- 有哪些启动检查：`src/internal/check/check.mbt` 里的规则表；已声明但还没有检查的：`src/internal/plan/unbuilt.mbt`。
- 一次派发怎样走：`src/internal/engine/{work,step,rules,landing,close,basis}.mbt`。
- 库里有哪些表：`src/internal/land/{kernel_tables,table}.mbt`。
- 哪些写法必须编译不过：`scripts/must-not-compile/`，由 `scripts/must-not-compile.sh` 与 `scripts/every-bound-is-needed.py` 核对。
- 历史缺陷与补救：`docs/escaped-defects/README.md`。

## 7. 测试与运行环境

- **环境**：每个 shell 先按 `AGENTS.md` 设 `PATH`（MoonBit、Node 26、`libpq`、Homebrew）。`moon 0.1.20261126`、`moonc v1.0.0-rc1`、Node 26。
- **完整门禁**：`bash scripts/ci.sh`。依次是依赖与测试库就绪、格式、接口文件与两目标一致、两目标零警告、无 FFI 的包在 `wasm-gc` 上检查与测试、JSON 与测试包的使用限制、必须编译不过的写法、`native` 全部测试、`js` 全部测试。它可以作为具体行为类验收的判定命令。
- **单包测试**：`moon test --target native src/internal/<包>`；`js` 需要 `NODE_PATH="$PWD/node_modules"`，依赖由 `bash scripts/ensure-deps.sh` 链接。新引擎的单包测试分包并行，每个目标约半分钟到一分钟。
- **两种数据库**：涉及 SQL、锁、约束、事务的测试在 SQLite 与真实 PostgreSQL 上都要跑。
- **PostgreSQL**：只用隔离测试实例 `127.0.0.1:55439`（环境变量 `AXIOM_PG_URL`），测试各自建 `axiom_test_` 开头的库，结束后只删自己建的。本机其他 PostgreSQL 实例与容器一律不碰。
- **连接数限制**：macOS 对短时间内的 TCP 连接状态有上限，整套测试会超；`ci.sh` 按包分批并等待。上限调高过、测试实例的 `max_connections` 也够时，`AXIOM_PF_STATES_MAX=100000 bash scripts/ci.sh` 让两个目标同时分份执行。另起并行的 PostgreSQL 测试时要留出余量。
- **已有失败**：任务开始时实际跑一次，记录基线；不靠删断言、跳过测试或改门禁过关。

### 缺陷复盘协议

- 分级、根因词表、逃逸类别、红绿证明与台账格式：`.agents/skills/escaped-defect/SKILL.md`。
- 主干既有缺陷与范围外缺陷：在 `docs/escaped-defects/` 记一条，写明不在本次修的理由；需要另做的，在任务报告里列出。
