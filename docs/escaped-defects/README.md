# Escaped defects 台账

缺陷与能力缺口的台账。处理流程见 [`.agents/skills/escaped-defect/SKILL.md`](../../.agents/skills/escaped-defect/SKILL.md)。

- 一条一个文件：`docs/escaped-defects/<yyyy-mm-dd>-<slug>.md`。日期是建条目的日期，`slug` 用小写短横线（如 `2026-12-19-filtered-relation-null-predicate`）。
- 文件开头是一个 `escaped-defect` 代码块，即元数据块；它是这些字段唯一的出处，没有索引文件。
- `status` 与 `fix-commit` 原地更新。

## 元数据块

````
```escaped-defect
issue: #<n>
tier: full | lightweight | capability
mechanism: <下表之一>
module: <下表之一，多个用逗号分隔>
lanes: <下表之一，多个用逗号分隔>
status: open | closed | refuted
fix-commit: <commit sha> | none
```
````

| 字段 | 含义 |
|---|---|
| `issue` | 对应的 GitHub issue。 |
| `tier` | 分级。decision 级不写条目，所以不在词表里。 |
| `mechanism` | 根因机制（不是症状）。 |
| `module` | 根因所在的包（修复落在哪里）。 |
| `lanes` | 新增或修改的回归覆盖所在的测试层。 |
| `status` | 见下表。 |
| `fix-commit` | `closed` 时为修复（或能力实现）提交的 sha，必须能被 git 解析；`open` 与 `refuted` 写 `none`。 |

## 封闭词表

### `tier`

| 值 | 含义 |
|---|---|
| `full` | 完整卡片 + 逃逸证明 + 类别整改 + red-first 证明 |
| `lightweight` | 根因修复 + 一个 red-first 回归测试，条目只有元数据块 |
| `capability` | 能力增强类 issue：新增声明能力，不要求红测试（要求见 SKILL 第 7 节） |

### `status`

| 值 | 含义 |
|---|---|
| `open` | 已确认，尚未修复（或本次改动不修），由 issue 跟踪 |
| `closed` | 已修复，`fix-commit` 指向修复提交 |
| `refuted` | 不成立：复现失败并已证伪，证据在 issue 评论里 |

### `mechanism`

| 值 | 根因机制 |
|---|---|
| `compile-validation` | `Schema::compile`（新引擎是打开应用时的检查）漏拒或误拒非法 / 合法的声明 |
| `plan-inference` | `CompiledSchemaPlan` 推导错误：活跃度、事件路由、隔离级、索引合成 |
| `sql-pushdown` | SQL 编译或下推错误：谓词、三值 `NULL`、连接、分页、窗口、标识符转义 |
| `ddl-generation` | 表列映射、DDL、索引、约束生成错误 |
| `value-codec` | 值编解码或类型映射错误（`Decimal`、JSON、时间戳、自定义 `PropertyType`） |
| `dialect-divergence` | 同一语义在 SQLite 与 PostgreSQL 上结果不同 |
| `target-divergence` | 同一语义在 native 与 js 上结果不同 |
| `incremental-derivation` | 增量导数错误或漏触发，与全量重算结果不一致 |
| `event-folding` | 状态机 / `Transform` / `ScopedSequence` 等事件折叠语义错误 |
| `transaction-boundary` | 事务边界、原子性、隔离级执行错误（含同事务 Outbox / 定时器） |
| `concurrency-race` | 竞态：CAS、版本、围栏、锁、租约 |
| `error-classification` | 错误被归错类、吞掉或转成错误结果 |
| `post-commit-ordering` | 提交后副作用的顺序、重放或丢失 |
| `admission-policy` | 准入策略合取、fail-closed、`@secret` / `@pii` 处理错误 |
| `migration-state` | 迁移 diff / manifest、回填、续跑、锁错误 |
| `resource-lifecycle` | 连接、事务句柄、临时库泄漏，或 native 引用环 |
| `capability-gap` | 缺少声明能力（仅 `tier: capability`） |

### `module`

| 值 | 路径 |
|---|---|
| `core` | `src/core` |
| `driver` | `src/driver` |
| `storage` | `src/storage` |
| `runtime` | `src/runtime` |
| `computations` | `src/computations` |
| `async_computations` | `src/async_computations` |
| `migration` | `src/migration` |
| `facade` | `src/` 根包 |
| `scripts` | `scripts/`（门禁与测试基础设施） |

以上除 `driver`、`scripts` 外都是旧内核的包。新引擎的包：

| 值 | 路径 |
|---|---|
| `model` | `src/model` |
| `app` | `src/app` |
| `plan` | `src/internal/plan` |
| `check` | `src/internal/check` |
| `given` | `src/internal/given` |
| `engine` | `src/internal/engine` |
| `locks` | `src/internal/locks` |
| `order` | `src/internal/order` |
| `read` | `src/internal/read` |
| `land` | `src/internal/land` |
| `outside` | `src/internal/outside` |

### `lanes`

| 值 | 测试层 |
|---|---|
| `compile` | `src/core` 的声明与编译期测试（native、js、wasm-gc） |
| `wbtest` | 包内白盒测试 `*_wbtest.mbt` |
| `contract` | 包级黑盒契约测试 `*_test.mbt`（SQLite） |
| `pg` | 真实 PostgreSQL 测试（`@driver.with_isolated_pg_db`，`127.0.0.1:55439`） |
| `concurrency` | 多连接并发 / 交错测试 |
| `fuzz` | 生成式 / 差分模糊测试（固定种子池） |
| `facade-e2e` | 根包 `src/` 的门面端到端测试 |
| `doc-test` | `README.mbt.md` 可执行文档 |
| `ci-gate` | `scripts/ci.sh` 的静态门禁（fmt、`.mbti`、`--deny-warn`） |

## 模板

lightweight：

````markdown
# <一句话描述缺陷>

```escaped-defect
issue: #<n>
tier: lightweight
mechanism: <mechanism>
module: <module>
lanes: <lane>
status: closed
fix-commit: <sha>
```

- 回归测试：`src/<pkg>/<file>_test.mbt` 中的 `<test name>`
- red-first：`bash scripts/escape-proof.sh <pkg> <pre-fix-ref> '<filter>'` → `ESCAPE-PROOF: red [test-failure]`；在修复提交上 → `ESCAPE-PROOF: green`
````

full：元数据块（`tier: full`）之后接 SKILL 第 5 节的缺陷卡片；A 类未修复时加 `## 测试体系缺陷` 一节，B 类加普查表。

capability：元数据块（`tier: capability`，`mechanism: capability-gap`）之后写设计说明的链接、新增的公开接口、覆盖测试的位置。

refuted：元数据块（`status: refuted`，`fix-commit: none`；`tier`、`mechanism`、`module` 填报告所声称的分级、机制和包，`lanes` 填证伪测试所在的层）之后写证伪用的最小 schema 测试、命令与结果，以及 issue 评论的链接。
