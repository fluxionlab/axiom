---
name: escaped-defect
description: axiom 的 escaped-defect 协议——选定分级（full / lightweight / decision，能力增强类另走 capability），修根因而非症状、不写绕过，给出逃逸证明与 red-first 证明，并在 docs/escaped-defects/ 留台账条目。处理本仓库任何缺陷 issue、下游应用报告的问题、debug / 排查 / 根因分析，以及新增声明能力的 issue 时使用。
---

# Escaped Defect 协议

进入本协议后一直遵守到会话结束。对用户说的第一句话（用用户的语言）：本次按 escaped-defect 协议处理——先定位根因、不写绕过，再交付该分级要求的证明与台账条目。

台账格式、元数据词表与模板见 [`docs/escaped-defects/README.md`](../../../docs/escaped-defects/README.md)；red/green 判定脚本是 `scripts/escape-proof.sh`。

## 1. 选定分级

| 分级 | 适用 | 交付物 |
|---|---|---|
| full | 数据错误（持久化的事实或派生值错、增量与全量重算不一致）、事务原子性或隔离级别错误、并发竞态（CAS / 版本 / 围栏 / 锁）、静默失败（吞错、错误被转成错误结果）、安全语义失效（`@secret` 泄漏、`Protected` 准入 fail-open）、迁移丢数据或无法续跑、SQLite 与 PostgreSQL 或 native 与 js 结果分叉 | 缺陷卡片、逃逸证明、类别整改、red-first 证明、台账条目 |
| lightweight | 其余缺陷（错误分类不准、编译期漏拒或误拒但不影响数据、DDL 命名、诊断信息等） | 根因修复、一个在修复前代码上为红的回归测试、台账条目（只有元数据块） |
| decision | 偏好或约定的调整，且旧行为不违反任何书面依据（`docs/agent-project-profile.md`、`docs/architecture/` 下的规格、公开接口文档注释、`README.mbt.md`、issue 验收条件） | 在 issue 上留一条评论，写明决定和查过的依据；不写台账条目 |

只要有一处书面依据与旧行为矛盾，它就是缺陷。在 full 与 lightweight 之间拿不准时，选 full。新增声明能力不属于这三级，按第 7 节处理。

## 2. 根因而非症状（所有分级）

从证据复现：失败测试的输出、SQL 文本与绑定参数、数据库里的行、`CompiledSchemaPlan` 的推导结果、`DispatchResult`、错误值。不要从症状描述反推。

### 下游应用报告的缺陷

框架本身就是被修的对象。下游应用报告的缺陷，**必须先用不含任何应用代码的最小 schema 复现**：只用本仓库的公开接口声明最少的 `Entity` / `Relation` / `Interaction` / `ComputationBinding`，写成本仓库的测试。复现不出来就按第 8 节处理，不要把应用的 schema、命名或业务流程搬进仓库。

### 定位层次

在下列层次中用证据确定根因所在，修在那一层，不在上层补偿下层：

| 层 | 包 | 典型根因 |
|---|---|---|
| core | `src/core` | 声明构造、`Schema::compile` 校验漏拒 / 误拒、`CompiledSchemaPlan` 推导 Pass（活跃度、路由、隔离级、索引合成） |
| driver | `src/driver` | `SqlValue` 编解码、SQLSTATE 错误分类、连接 / 事务生命周期、native 与 js 驱动差异 |
| storage | `src/storage` | SQL 编译与下推、三值 `NULL`、表列映射、DDL / 索引 / 约束、关联水合、分页、`Retention::Cap`、内存谓词求值与 SQL 语义分叉 |
| runtime | `src/runtime` | `Controller.dispatch`、事务边界与重试、调度器与 `ComputationSourceMap` 路由、准入、post-commit、幂等 |
| computations | `src/computations` | 同步 IVM 增量导数、事件折叠（`RecordStateMachine`、`Transform`、`ScopedSequence`） |
| async_computations | `src/async_computations` | `_Outbox_`、`_ScheduledTrigger_`、`ExternalProcess` 围栏与结算、`AsyncComputationEngine` |
| migration | `src/migration` | manifest / diff、advisory lock、列升格、回填与 keyset 续跑 |
| facade | `src/`（根包） | `@axiom` 重导出与门面组合 |

依赖方向是 core → driver → storage → runtime → computations / async_computations → migration → facade。上层为下层的错误做特判，就是绕过。

### 禁止的绕过写法

生产代码的改动必须作用在根因机制上；不存在「先放行、以后再修」。以下写法一律不算修复：

- 容忍分支：接受已损坏的状态，而不是在写入路径上阻止它产生；
- 用重试、超时、sleep、`yield` 或调整调度顺序掩盖竞态或顺序依赖；
- 修数据而不修产生这份数据的代码路径；
- 静默降级：吞异常的 `catch`、`catch { _ => () }`、把失败转成默认值或空结果；
- 消费方用启发式补偿生产方的契约（例如在 runtime 里修正 storage 生成的错误行，或把 SQL 下推退化为拉全表进内存过滤 / 切片 / 重算）；
- 放宽或删除断言、扩大容差、跳过测试、只在某个方言 / target 上跑、缩小模糊测试种子池或步数；
- 针对出错输入的标志位或特例（按实体名、属性名、测试名分支）。

## 3. 逃逸证明与分类（full）

找到离缺陷最近的现有测试（契约测试、差分 / 生成式模糊测试、PG 并发测试、门面端到端测试），在修复前的代码上跑：

```bash
bash scripts/escape-proof.sh <pkg> <pre-fix-ref> [test-filter]
```

结果只有几种：green（测试跑了但看不见这个缺陷）、未执行（测试不在该 target / 方言上运行，或根本没被调用）、红了但被忽略、不存在相关测试（写出本应覆盖它的 lane）。然后**恰好选一个**类别：

- **A 测试体系缺陷**
  - A1 未执行：测试没在相应 target、方言或 CI 步骤中运行；
  - A2 fail-open 跳过：前置条件不满足时测试静默返回或 `catch` 后通过；
  - A3 形状断言：只断言没报错、行数或类型，不断言值；
  - A4 失真替身：假的 driver / `Clock` / `TelemetrySink` / `ExternalBlobStore` 与真实实现行为不同；
  - A5 判定器缺口：差分 / 模糊测试的参照模型与被测实现有同一个错误，或参照模型不覆盖该行为；
  - A6 夹具漂移：固定种子、快照、预期 SQL 与当前语义脱节；
  - A7 治理缺口：已有规则（如所有 PG 测试走 `@driver.with_isolated_pg_db`、双方言对账）没有被执行；
  - A8 元契约缺口：没有测试守护测试体系自身的性质。

  在同一个改动里修复测试体系的机制（接上执行、去掉跳过、改为断言值、给判定器加正对照、重新生成夹具）。修不了的，开 issue 跟踪，台账条目里写 `## 测试体系缺陷` 一节并链接该 issue。不新增 CI gate、不放宽任何测试或预算。

- **B 缺少用例**
  - B1 缺维度：没有枚举某个维度（方言 × target、`Cardinality`、隔离级、`NULL`、空集合、删除 / 置空、并发交错）；
  - B2 缺实例：同一族里某个成员没覆盖；
  - B3 层次不对：覆盖放在了看不见该行为的层。

  从权威登记处列出同类的全部实例，写成普查表，每行标 `covered` 或 `debt #<issue>`。权威登记处指 `src/*/pkg.generated.mbti` 里的枚举与公开函数（如 `ComputationSpec`、`BoolExp` / `MatchOp`、`Cardinality`、`ExecutionIsolation`）、`Dialect` × `{native, js}` 矩阵、模糊测试的操作生成器。能扩展模型、判定器或生成器就扩展；只有没有模型可扩展时才加单个示例，并写明原因。同一条规则在多处实现（例如同一谓词既编译成 SQL 又在内存中求值）是「第二写者」：普查表列出所有实现处，修复后只留一个写者，或让差分测试把它们绑在一起。

- **C 其它**
  - C1 设计上无合并前门禁（如扩展种子池只在验收时跑）；
  - C2 依赖缺陷：MoonBit 工具链、SQLite、PostgreSQL、Node 运行时的缺陷；
  - C3 需求未定义。

  需要一个后续动作：上游报告、补写的规格，或定义需求的决定。

覆盖放在能证明该行为的最低一层；只替身窄边界。涉及 SQL 下推、DDL、事务、`SKIP LOCKED`、advisory lock、回填的覆盖必须同时跑 SQLite 与 PostgreSQL。

## 4. Red-first 证明（full 与 lightweight）

新增覆盖在修复前的代码上为红、在修复后为绿：

```bash
bash scripts/escape-proof.sh <pkg> <pre-fix-ref> [test-filter]   # 期望 ESCAPE-PROOF: red [test-failure]
bash scripts/escape-proof.sh <pkg> HEAD [test-filter]            # 期望 ESCAPE-PROOF: green
```

- 脚本把**当前工作区**该包下的 `*_test.mbt` / `*_wbtest.mbt` 覆盖到修复前的检出上运行；target 默认 native，用 `--target js` 或环境变量 `ESCAPE_PROOF_TARGET` 切换。缺陷只在某个 target 或方言上出现时，就在那个 target 上证明。
- `red [compile-failure]` 不是 red-first 证明：它只说明测试引用了修复前不存在的符号或依赖。新能力的测试如此是正常的（见第 7 节）；缺陷的回归测试应当只通过已有的公开接口观察行为，从而在修复前能编译、断言失败。
- 脚本把该包覆盖过去的所有测试文件一起编译，只要其中一个在修复前编译不过，整个包就是 `red [compile-failure]`，`test-filter` 也绕不开。所以按字面意义 red-first：先写只用旧接口的回归测试，在修复和新接口测试进入工作区之前跑脚本拿到 `red [test-failure]`，再动生产代码。
- 测试需要新的 test-only import 时同理：脚本不覆盖 `moon.pkg`。
- `red [test-failure]` 之后，确认失败信息就是该缺陷（而不是 PostgreSQL 不可达之类的环境原因）。
- 证据是测试文件本身，加上写进台账条目或 PR 描述里的命令与结果；不引用 `/tmp` 或仓库外的路径。

## 5. 台账

- 一条缺陷一个文件：`docs/escaped-defects/<yyyy-mm-dd>-<slug>.md`，元数据块是这些字段唯一的出处；没有索引文件。full 写完整卡片，lightweight 只写元数据块。
- `mechanism`、`module`、`lanes`、`tier`、`status` 只能取 README 中封闭词表里的值；`status` 和 `fix-commit` 原地更新。
- `closed` 条目引用的 `fix-commit` 必须能被 git 解析：先提交修复，再提交引用它的条目。rebase 会改写 sha，rebase 之后更新 `fix-commit` 并用 `git cat-file -e <sha>^{commit}` 确认。本次改动没修的缺陷保持 `open`，并由一个 issue 跟踪。
- 写完条目，按 `mechanism` 搜一下已有条目（`grep -l 'mechanism: <值>' docs/escaped-defects/*.md`）。同一机制再次出现时，在 PR 描述里点出来，并开（或评论已有的）一个针对该机制的整改 issue。
- `issue: #<n>` 关联对应 issue；PR 描述写 `Refs #<n>`。

缺陷卡片（full；修复后的字段在修复落地后补全）：

```
## Escaped defect
- 症状：
- 证据（测试输出 / SQL 与参数 / 数据库行 / plan / 错误值）：
- 层：
- 根因（机制，而不是看得见的失败）：
- 最近的现有测试（路径；没有则写「无」和应负责的 lane）：
- 逃逸证明（escape-proof 命令与结果）：
- 逃逸类别与子类：
- 类别依据：
- 要补的覆盖（层、推导方法、目标文件）：
- 类别普查（修复后；A / B）：
- red-first 证明（修复后；命令与结果）：
- 最小 schema 复现（下游报告时必填）：
- 依赖缺陷（仅 C2）：组件、复现、上游报告：
```

## 6. 双后端一致性

除非方言能力差异已由 `DriverCapability` 显式声明，修复后同一测试在 SQLite 与 PostgreSQL、native 与 js 上的结果必须一致。只在一侧修好的缺陷没修完。

## 7. 能力增强类 issue

issue 要的是新的声明能力（新原语、新选项、新的公开接口），而不是旧行为违反书面依据时，不要求红测试，但要求：

1. **先设计**：动手前在 issue 上写一条简短设计说明——API 形状、语义、与现有原语的关系（为什么不能用现有原语组合出来）、兼容性。
2. **纯增量且向后兼容**：现有 schema 不改一行仍然编译通过、行为不变；迁移 manifest 对未使用新能力的 schema 不产生差异。
3. **一致性**：SQLite 与 PostgreSQL、native 与 js 行为一致。
4. **测试**：用最小 schema 覆盖新能力的语义、边界和与现有原语的组合；`Schema::compile` 应拒绝的误用要有拒绝测试。
5. **接口**：公开接口变化体现在 `pkg.generated.mbti`（`moon info && moon fmt` 后审阅 diff）。
6. **文档**：同步 `README.mbt.md` 或相应的 `docs/` 文档。
7. **台账**：留一个条目，`tier: capability`、`mechanism: capability-gap`，不需要缺陷卡片，正文写设计说明的链接。

如果调查发现所谓「缺能力」其实是现有能力行为错误，就按缺陷分级处理。

## 8. 无法复现

证据只来自阅读源码（没有运行复现）的 issue，先复现或证伪：

- 能复现：按第 1 节分级处理。
- 证伪：写出最小 schema 的测试，证明报告描述的行为不会发生。把证据（测试代码或命令、输出、所依据的代码位置）写进 issue 评论，并在台账留一个条目，`status: refuted`，`fix-commit: none`。证伪用的测试如果有长期价值，就作为回归测试提交。
- 既复现不了也证伪不了：在 issue 上写明试过什么、缺什么信息，不改生产代码。

## Done 标准

- 所有分级：改动作用在根因机制上，没有任何禁止的绕过写法；`bash scripts/ci.sh` 通过。
- lightweight：回归测试在修复前的 ref 上 `red [test-failure]`、在当前为 `green`；条目已写。
- full：确定一个层、一个类别，有逃逸证明；A 类已修复或有跟踪 issue；B 类普查完整、模型已扩展；red-first 证明已记录；条目已写。
- decision：issue 评论写明了查过的依据。
- capability：第 7 节七项都满足。
- 证伪：issue 评论有可复跑的证据，条目 `status: refuted`。
- 跳过的验证要写出具体的环境阻碍。

手动再跑一遍变绿不是 Done。带测试的症状补丁也不是 Done。
