# 验收记录：axiom-vertical-spine

## 未闭合缺陷

无未闭合缺陷（`M-03` 全部实现、根包端到端契约测试、四项核心不变量双后端坏真值自检、6 包 `.mbti` 冻结与全任务最终核验均在 commit `439ed55` 干净克隆上全绿通过，本圈零新增缺陷）。`M-03` 标为 **`已完成`**，`R-05` 标为 **`已退休`**（全部 `3/3` 里程碑已完成、全部 `5/5` 风险已退休），本圈最终结论为 **`已完成`**。

### 当前里程碑（`M-03`）已闭合缺陷卡片存档

- **`D-C6-01`（已闭合 · commit `77aa383`）**：
  - **原现象与根因**：`StateMachineHandle::event_dep_sources()` 遗漏 `trigger_keys` / `trigger_match` 中的属性级依赖键（`手工注册表遗漏` · `src/computations`，逃逸类别 B），导致声明在同实体兄弟派生 `Count` 之前的 `StateMachine` 缺失拓扑边而无法触发迁移。
  - **闭合证据**：Cycle 7 干净克隆复验与 Cycle 8 最终全量核验（commit `439ed55`）双后端 `src/computations` `12/12` 全绿。
- **`D-C6-02`（已闭合 · commit `77aa383`）**：
  - **原现象与根因**：`CountHandle` 遗漏嵌套关系过滤所经 `JoinTable`/`InlineForeignKey` 结构依赖、`plan_incremental` 误 `Skip` 嵌套外键及自引用变更、`InlineFkHost` 漏导 `target_entity.field` 依赖且 `resolve_target_ids` 用互斥 `if/else if` 漏查下属宿主（`手工注册表遗漏` · `src/computations`，逃逸类别 B）。
  - **闭合证据**：Cycle 7 干净克隆复验与 Cycle 8 最终全量核验（commit `439ed55`）双后端 `src/computations` `12/12` 全绿。

## 根因与范围

- **Cycle 8 干净克隆最终独立复验摘要（commit `439ed55`，干净克隆 `/tmp/axiom-accept-axiom-vertical-spine-c8`，验毕已清理）**：
  - **架构判定器与全量 CI 门禁（契约 2 + 契约 1）**：
    - `node docs/axiom-vertical-spine/reference/check_architecture.mjs /tmp/axiom-accept-axiom-vertical-spine-c8`：`discoveredCount: 6, passedCount: 6, failedCount: 0, unknownCount: 0, elapsedMs: 19.35, ARCH_EXIT=0`。
    - `bash scripts/ci.sh`：`CI_EXIT=0`（`moon fmt --check` 通过、6 包 `.mbti` 零漂移、`moon info --target js` 零跨后端分歧退出码 `0`、`native`/`js` 零警告静态检查通过、`src/core` `wasm-gc` `7/7`、`native` `43/43`、`js` `43/43` 全绿）。
    - 逐包 `-v` 独立复跑证实全部 6 个包在 `native` 与 `js` 均运行非零用例且结果完全一致：
      - 根包 `src`：`7/7`（`native` & `js`，含 5 组新增 E2E 闭环/回滚/防直写/状态机/范围契约测试；`src/pkg.generated.mbti` 仅导出 `pub fn version() -> String`，严格遵守 `D-08`）；
      - `src/core`：`7/7`（`native`、`js`、`wasm-gc` 三目标）；
      - `src/driver`：`5/5`（`native` & `js`）；
      - `src/storage`：`6/6`（`native` & `js`）；
      - `src/runtime`：`6/6`（`native` & `js`）；
      - `src/computations`：`12/12`（`native` & `js`）。
  - **独立坏真值敏感性复核（5 项全红）**：
    - `BT1`（禁用 `with_transaction` 回滚改 `commit`）：`native` 与 `js` 均返回退出码 `2`；
    - `BT2`（绕过 `Count` `plan_incremental` 增量分支退化为 `FullRecompute`）：`native` 与 `js` 均返回退出码 `2`；
    - `BT3`（禁用 `DerivedFieldGuard::check_write` 字段拦截）：`native` 与 `js` 均返回退出码 `2`；
    - `BT4`（禁用 `StateMachineHandle` `tr.current != current_state` 守卫）：`native` 与 `js` 均返回退出码 `2`；
    - `BT5`（在 `src/storage/moon.pkg` 注入反向 DAG 依赖 `fluxionlab/axiom/runtime`）：`check_architecture.mjs` 立即返回退出码 `1`。
  - **独立对抗性端到端探针（3 组，在干净克隆 `native`/`js` 双后端均 `10/10` 全绿）**：
    - **Probe A（单事务多操作批量增删 + 失败回滚交错）**：单次交互内创建 2 篇 `Post` 并删除 1 篇既有 `Post`（净 `+1`），穿插多写入后抛错回滚，再继续批量增删；全部 `Count` 保持纯 `Incremental`（`full_recompute_count` 零增长）且与 `compute_full` 100% 等价。
    - **Probe B（文件型 SQLite 关闭重开 + 全新 `Controller` 实例，零进程内存基准缓存强证 `R-05`）**：Session 1 写入并发布记录后关闭驱动；Session 2 用全新 `SqliteDriver::open` 与全新 `Controller::new` 重新 `setup()` 后派发 `CreatePost`/`DeletePost`，确认 `ERStorage` 自动同步持久化主键序列且 `Count` 从持久化基线纯 `Incremental` 演进、与 `compute_full` 100% 等价。
    - **Probe C（派生 `OneToOne` 关系内联外键护栏）**：验证 `DerivedFieldGuard` 同样阻断派生 `OneToOne` 关系源端内联外键直写并保持零写入。
  - **全任务终态核心目标与编号要求逐项复核**：
    - **核心目标 1 & 2**：两份契约（契约 1 `6/6`、契约 2 `6/6`）全部通过，0 失败、0 未知、0 警告、0 `.mbti` 漂移/跨后端分歧。
    - **`REQ-01..REQ-07`**：全部达成且范围边界清晰（`open_postgres_placeholder` 与 10 类预留 `Q-04`/`Q-06` 算子均返回具名 `Unsupported` 错误；未触碰只读外部仓库与宿主机 `5432`/非 axiom 容器；付费外部调用 `0/0`）。
    - **复现与范围判断**：本圈零新增缺陷；`spine-contracts-passing` 实测到达终点 `6/6`；全部 5 条风险（`R-01..R-05`）均已退休，全部 3 个里程碑（`M-01..M-03`）均为 `已完成`。
- **上一圈（Cycle 7）预期核对**：
  - 预期 1（根包 `src/` 端到端多步业务闭环、增量与跨回滚零漂移等价、三类异常回滚、派生防直写、非法迁移拦截与 `REQ-07` 类型化错误在双后端全绿）：**命中** — 干净克隆 `439ed55` 双后端 `7/7` 通过，独立 3 组对抗性探针双后端 `10/10` 通过，`R-05` 满足退休条件。
  - 预期 2（`evidence/cycle-8/` 留存 4 项核心不变量双后端坏真值自检变红与还原全绿日志，以及 `check_architecture.log` 与 `ci_full.log`）：**命中** — 6 份日志齐备且与独立 5 项坏真值复跑结果完全吻合。
  - 预期 3（`check_architecture.mjs` 6/6 退出码 `0`、`bash scripts/ci.sh` 全绿零警告、6 包 `.mbti` 零漂移/零跨后端分歧、`M-03` 标 `待审`）：**命中** — 干净克隆实测 `ARCH_EXIT=0`、`CI_EXIT=0`，`M-03` 已按预期标为 `待审` 并经本圈复验正式标为 `已完成`。
  - 预计投入（新工作者 10–15 分钟 + 最终独立验收 5–6 分钟）：**命中** — 工作者约 10 分钟，本圈最终独立验收约 5 分钟。

## 下一步要达成的结果

无（本任务已达成全部核心目标与完成定义，`status` 已置为 **`已完成`**，`milestones: 3/3`，`risks: 5/5`，`progress: 6/6`）。

请主 agent 按「验收者」与「主 agent」流程执行终态收尾：
1. 在 `docs/axiom-vertical-spine/retro.md` 补充任务终止总结；
2. 向用户报告交付成果；
3. 按任务特定说明第 4 条（队列接力条款）启动新的 Antigravity chat 接力执行队列文档 `/Users/camus/Work/fluxionlab/axiom/docs/axiom-roadmap/axiom-roadmap.md`。

## 门禁

- **最终核验全绿（commit `439ed55`，干净克隆实测）**：
  - `node docs/axiom-vertical-spine/reference/check_architecture.mjs .`（`discoveredCount: 6, passedCount: 6, failedCount: 0, unknownCount: 0`，退出码 `0`）
  - `bash scripts/ci.sh`（`moon fmt --check`、6 包 `.mbti` 零漂移、`moon info --target js` 零分歧、`native`/`js` 零警告、`src/core` `wasm-gc` `7/7`、`native` `43/43`、`js` `43/43`，退出码 `0`）
- **当前应红 / 未闭合**：无。
- **不得退化**：后续队列项（`Q-02`～`Q-08`）不得破坏上述 6 包契约测试与结构判定器门禁。

## 工作者提案

（任务已完成，无后续工作者提案。）
