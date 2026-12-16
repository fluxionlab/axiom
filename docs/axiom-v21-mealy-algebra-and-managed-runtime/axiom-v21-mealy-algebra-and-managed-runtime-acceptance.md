# 验收记录：Axiom v2.1 声明式准入、Mealy 状态机代数闭合与托管运行时（Q-02）

## 未闭合缺陷

- **当前里程碑（`M-04`）与前序里程碑未闭合阻塞缺陷数：`0`**。
- Cycle 8 独立验收 `M-03-S2` 与里程碑 `M-03` 全量待审门禁（代码检查点 `881169afe3bfcf5f2b1ea88b0887aee90dddc5fc`）结论为 **`接受`**：
  - `REQ-09`（强类型无损 `Int64` `ExternalProcessCommand` 含超 `2^53 - 1` 与 `Int64::{min,max}` 编解码及溢出/非法拒绝；`OutboxEngine` 多 Topic 单条参数化 SQL `WHERE ... "topic" IN (...)` 覆盖 PG `FOR UPDATE SKIP LOCKED` CTE 与 SQLite 原子 CAS `UPDATE ... RETURNING`，含与单 `topic~` 互斥及空数组零 SQL 负控；零环 `ManagedWorker` 含多 Topic 轮询、4 类 `SettleOutcome` 结算、未注册 Topic `verify_topic_closure` 含同 Topic 多 EP 闭合自检、真实 PostgreSQL `127.0.0.1:55439` 双连接池 Advisory Lock 确定性互斥与异常 `errdefer` 锁释放、SQLite 互斥及自定义无锁驱动 fallback 互斥）与 `REQ-10`（`EventPersistence::TransactionalAudit` 原生事务级批次审计回调：`AuditRecordDelta` + 实现 `RecordReader` 的 `TransactionalAuditContext`、4 类多帧合并与净消除、`@secret`/`SecretPii` 脱敏、派生 `Summation`/`RecordStateMachine` `FullSnapshot` 首帧保障、`Get` 审计、`auto_erase_subject` 联动、同事务写审计表无递归与 `NestedDispatch` 拒收、多回调原子回滚、`run_in_business_transaction` 含 `SAVEPOINT`/软失败隔离与整事务回滚安全）均已在独立干净克隆上复验闭合。
  - 完整 `bash scripts/ci.sh` 在干净克隆退出 `0`（`moon fmt --check` 通过、`moon info` native/js `.mbti` 零漂移零分叉、三目标 `moon check --deny-warn` 通过、`wasm-gc 58/58`、`native 582/582`、`js 581/581`、`AXIOM_Q06_SNAPSHOT` 三项哈希零漂移、既有测试零删减）；原生 Perceus 200 vs 600 轮实测 max RSS `18,481,152 B -> 18,120,704 B`（`-352 KiB`）、peak footprint `10,076,688 B -> 9,716,240 B`（`-352 KiB`）零线性泄漏；3 项独立对抗探针 P1–P3 在 `native` + `js`（SQLite + PG）3/3 全绿；6 项独立负向变异控制 M1–M6 6/6 精准击杀（详见 `evidence/cycle-8/verifier_c8_report.txt`）。
  - 里程碑 `M-03` 标为 **`已完成`**（`milestones: 2/4 -> 3/4`）；风险 `R-04` 与 `R-06` 均标为 **`已退休`**（`risks: 4/6 -> 6/6`，全部风险已退休）；进度量更新为 `剩余未闭合编号要求数(down): 12, 10, 9, 9, 7, 7, 6, 4, 2`；`cycle` 推进至 `8/8`；`current-milestone` 推进至 `M-04`，`next-step` 推进至 `M-04-S1`。

## 根因与范围

- 基线提交：`d7c99f55754c75939ce1340fa59e6b94f6423883`（`bash scripts/ci.sh` 全绿：`wasm-gc 48/48`、`native 531/531`、`js 530/530`）。
- 已完成里程碑：
  - `M-01`（`已完成`，`REQ-01..REQ-03`、`C-01`，`evidence/cycle-1/verifier_c1_report.txt`、`evidence/cycle-2/verifier_c2_report.txt`）；
  - `M-02`（`已完成`，`REQ-04..REQ-06`、`C-02`、`R-03` 已退休，`evidence/cycle-4/verifier_c4_report.txt`、`evidence/cycle-5/verifier_c5_report.txt`、`evidence/cycle-6/verifier_c6_report.txt`）；
  - `M-03`（`已完成`，`REQ-07..REQ-10`、`C-03` 核心运行时与托管工作器、`R-04`/`R-05`/`R-06` 已退休，`evidence/cycle-7/verifier_c7_report.txt`、`evidence/cycle-8/verifier_c8_report.txt`）。
- 当前里程碑：`M-04`（`开放`，待完成 `M-04-S1` [`REQ-11` 全仓 B1/B2/B3 门面与接口卫生终检 + `REQ-12` 合入 `origin/axiom-v2-1` 并标 `M-04` 为 `待审`]）。
- Cycle 8 未发现新的范围内或范围外缺陷。

## 下一步要达成的结果

- **目标步**：`M-04-S1`（完成 `REQ-11` 全仓 B1/B2/B3 与架构红线终检，以及 `REQ-12` 合并最新 `origin/axiom-v2-1`、完整 `bash scripts/ci.sh` 全绿后经 PR 合入 `origin/axiom-v2-1`，并将 `M-04` 标为 `待审` 交由 Cycle 9 验收者在 `origin/axiom-v2-1` 干净克隆上终验）。
- **必须成立的不变量、输入范围与完成条件**：
  1. **全仓 B1 / B2 / B3 与架构红线终检（`REQ-11`）**：
     - **B1（`RecordReader` 8 类型全覆盖，残余 `0`）**：`Controller`、`ManagedRuntime`、`ConditionCheckContext`、`ActionWriteContext`、`AfterDispatchContext`、`BusinessTransactionScope`、`SideEffectContext`、`PostCommitContext`（及附带实现的 `TransactionalAuditContext`）全部在 `.mbti` 导出 `pub impl RecordReader` 且根包泛型/Trait 对象测试通过；
     - **B2（新增 AST / 错误枚举与 `MigrationManifest` 非默认编码全仓闭合，残余 `0`）**：相对基线 `d7c99f55754c75939ce1340fa59e6b94f6423883`，`AdmissionLockMode`、`InteractionVisibility`、`BoolExp::FieldRef`、`RuntimeError::AdmissionDenied`、`SettleOutcome` 全仓穷尽无漏项，`AXIOM_Q06_SNAPSHOT` 三项哈希（`v1_model_hash`、`v2_model_hash`、`diff_hash`）与基线逐字符一致；
     - **B3（`@axiom` 门面全量重导出与三目标 `.mbti` 零分叉，残余 `0`）**：对照基线 `d7c99f55754c75939ce1340fa59e6b94f6423883` 至当前 HEAD 的全部子包 `src/*/pkg.generated.mbti` 新增公共类型、Trait 与函数，确保无遗漏地同步重导出至 `src/facade.mbt` 与 `src/pkg.generated.mbti`（如有遗漏在本步补齐并跑 `moon info && moon fmt` 验证 `native`/`js` 零漂移零分叉）；
     - **架构红线与卫生**：确认零 `NestedDispatch` 违规（`ConditionCheckContext`/`ActionWriteContext`/`AfterDispatchContext`/`TransactionalAuditContext` 均拒收）、零 Perceus 引用计数环、专业术语干净（`src/` 无下游项目名或内部轮次缩写）、既有测试零删减。
  2. **合并最新 `origin/axiom-v2-1` 与合入前全量门禁（`REQ-12`）**：
     - 在隔离 worktree `/Users/camus/Work/fluxionlab/axiom-v21-mealy-algebra-and-managed-runtime` 上执行 `git fetch origin && git merge --no-edit origin/axiom-v2-1`（严禁 rebase；如存在冲突按仓库规则安全解决且保持共享清单并集）；
     - 在合并后的树上运行完整 `bash scripts/ci.sh` 并退出 `0`（`moon fmt --check`、`moon info` `.mbti` 零漂移零分叉、三目标 `moon check --deny-warn`、`src/core` `wasm-gc`、`native` 与 `js` 全量测试全绿），落盘原始输出至 `docs/axiom-v21-mealy-algebra-and-managed-runtime/evidence/cycle-9/`。
  3. **经 PR 合入 `origin/axiom-v2-1`（`REQ-12`，严禁触碰 `main`）**：
     - 推送本分支至 `origin axiom-v21-mealy-algebra-and-managed-runtime`；
     - 仅向 `--base axiom-v2-1` 发起 PR（`gh pr create --base axiom-v2-1 --fill`）并通过 `gh pr merge --merge` 合入 `origin/axiom-v2-1`（严禁向 `main` 提 PR 或合并，严禁改动 `/Users/camus/Work/fluxionlab/axiom` 主目录、队列文档或外部只读仓库）；
     - 核实 `git fetch origin && git merge-base --is-ancestor <merged_code_head> origin/axiom-v2-1` 退出 `0`、`gh pr view` 显示 `baseRefName = axiom-v2-1` 且 `state = MERGED`，将设计文档第 6 节 `M-04` 标为 `待审`，提交证据与「工作者提案」并推送至本分支（注：本步不执行终态后的队列接力，终态合入与接力由验收者判 `已完成` 后的主 agent 执行）。
- **下一圈（Cycle 9）可二元判定的预期**：
  1. 相对基线 `d7c99f55754c75939ce1340fa59e6b94f6423883` 的 B1（8 类型 `RecordReader`）、B2（新增 AST/错误枚举与 `AXIOM_Q06_SNAPSHOT` 三项哈希零漂移）、B3（全部新增公开符号在 `src/facade.mbt` 重导出且 `.mbti` 零漂移零分叉）及架构红线（零 `NestedDispatch`、零 Perceus 环、术语干净、既有测试零删减）全部达到残余 `0`。
  2. PR 已以 `--base axiom-v2-1` 合并（`state = MERGED`），`origin/axiom-v2-1` 包含全部 Q-02 产品提交，且 `origin/main` 与主仓库目录未被触碰。
  3. 独立验收者在 `origin/axiom-v2-1` 最新提交的干净克隆上运行完整 `bash scripts/ci.sh` 退出 `0`（`wasm-gc`、`native`、`js` 全绿、`AXIOM_Q06_SNAPSHOT` 三项哈希零漂移），满足全部核心目标 1、2、3 与 `REQ-01..REQ-12` 终验条件。
- **预计投入**：工作者约 `12–18` 分钟，验收者约 `8–12` 分钟。

## 门禁

- **当前应红 / 待达成（完成 `M-04-S1` 应转绿）**：
  - 相对基线 `d7c99f55754c75939ce1340fa59e6b94f6423883` 的 B1/B2/B3 全仓清查与缺漏清零；
  - `git fetch origin && git merge --no-edit origin/axiom-v2-1` 后完整 `bash scripts/ci.sh` 退出 `0`；
  - `gh pr create --base axiom-v2-1 --fill` + `gh pr merge --merge` 合入 `origin/axiom-v2-1`，`git merge-base --is-ancestor <code_commit> origin/axiom-v2-1` 退出 `0` 且 `origin/main` 未变动。
- **不得退化（在 `origin/axiom-v2-1` 干净克隆须保持全绿）**：
  - 完整 `bash scripts/ci.sh`（`moon fmt --check`、`moon info` native/js `.mbti` 零漂移零分叉、三目标 `moon check --deny-warn`、`src/core` `wasm-gc` 测试、`native` 与 `js` 全量测试）；
  - `AXIOM_Q06_SNAPSHOT` 三项哈希与基线（`v1=3341b4f1603726b0f30e4f005e3418138f75c0f9b0baf4f432bfd50896feea2f`、`v2=3979ad27ff7e6dbc9194379f349431b96a15c8905c80bce41cfc1f801410c92d`、`diff=b7123ddbea02cabf26d3afff0edf3d965b34d891a2652259fc62725cbd4e62cf`）逐字符一致。

## 工作者提案

- **步编号与里程碑状态**：`M-04-S1`（`M-04` 在设计文档第 6 节标为 `待审`，留待 Cycle 9 独立验收者在 `origin/axiom-v2-1` 干净克隆上终验判定）。
- **本步修改与交付清单**：
  - 代码术语卫生清理提交（已合入 `origin/axiom-v2-1`）：`102a2044856e4cea078f5f9434727d5009f51a06`（`chore(tests): normalize self-explanatory technical terminology in v2.1 test suites`），清理 5 个新增测试文件中残留的内部需求/缺陷编号（`REQ-01`/`REQ-02`/`REQ-04`/`REQ-05`/`DEF-01`/`DEF-02`/`def01`/`def02`），未改动任何业务断言或公开 `.mbti` 接口：
    - `src/computations/v21_mealy_rsm_and_atomic_init_test.mbt`
    - `src/core/v21_mealy_rsm_and_field_ref_test.mbt`
    - `src/migration/v21_manifest_non_default_wbtest.mbt`
    - `src/v21_mealy_rsm_facade_test.mbt`
    - `src/v21_record_reader_and_policy_test.mbt`
  - PR 合入记录：`https://github.com/fluxionlab/axiom/pull/9`（`baseRefName = axiom-v2-1`、`headRefName = axiom-v21-mealy-algebra-and-managed-runtime`、`state = MERGED`、`mergeCommit = f7b3cb666b2630f935c222eafdb0a8c5c31ecb58`、`mergedAt = 2026-12-16T19:01:11Z`）。
  - 证据与记录文件：
    - `docs/axiom-v21-mealy-algebra-and-managed-runtime/evidence/cycle-9/ci_full_run.txt`
    - `docs/axiom-v21-mealy-algebra-and-managed-runtime/evidence/cycle-9/b1_b2_b3_and_redlines_audit.txt`
    - `docs/axiom-v21-mealy-algebra-and-managed-runtime/evidence/cycle-9/pr_merge_verification.txt`
    - `docs/axiom-v21-mealy-algebra-and-managed-runtime/axiom-v21-mealy-algebra-and-managed-runtime.md`（`M-04` 标为 `待审`）
    - `docs/axiom-v21-mealy-algebra-and-managed-runtime/retro.md`（追加 Cycle 9 工作者记录）
- **执行的验证命令、退出码与客观结果索引**：
  - `moon fmt && moon info` -> 退出 `0`（零 `.mbti` 改动）。
  - `git fetch origin && git merge --no-edit origin/axiom-v2-1` -> 退出 `0`（`Already up to date.`）。
  - `bash scripts/ci.sh`（于 `102a2044856e4cea078f5f9434727d5009f51a06`）-> 首次因并发 PG 基准测试瞬时抖动退出 `2`（`PERF_CREATE_FACTS_BATCH_260[postgres]: batch_ms=2147`），复跑完整 `bash scripts/ci.sh` 退出 `0`（`2m11s`：`moon fmt --check` 通过、`moon info` native/js `.mbti` 零漂移零分叉、三目标 `moon check --deny-warn` 通过、`wasm-gc 58/58`、`native 582/582`、`js 581/581`，见 `evidence/cycle-9/ci_full_run.txt`）。
  - B1 / B2 / B3 与架构红线清查（相对基线 `d7c99f55754c75939ce1340fa59e6b94f6423883`，见 `evidence/cycle-9/b1_b2_b3_and_redlines_audit.txt`）-> 退出 `0`：
    - B1：8 个必需类型 + `TransactionalAuditContext` 共 9 处 `pub impl RecordReader` 全部存在于 `src/runtime/pkg.generated.mbti` 与 `src/pkg.generated.mbti`；
    - B2：`AXIOM_Q06_SNAPSHOT` 4 组输出（`native`/`js` × `sqlite`/`postgres`）三项哈希（`v1=3341b4f1603726b0f30e4f005e3418138f75c0f9b0baf4f432bfd50896feea2f`、`v2=3979ad27ff7e6dbc9194379f349431b96a15c8905c80bce41cfc1f801410c92d`、`diff=b7123ddbea02cabf26d3afff0edf3d965b34d891a2652259fc62725cbd4e62cf`）与基线一致；新增 AST/错误枚举全仓闭合；
    - B3：全部 21 个相对基线新增的子包顶层公开类型/Trait/函数/常量 21/21 均存在于 `src/pkg.generated.mbti`（缺漏 `0`）；
    - 架构红线：`NestedDispatch` 4 处拒收守卫完好、0 个既有测试被删除、相对基线 `src/` diff 中术语检查 0 违规。
  - PR 创建、合并与分支安全核验（见 `evidence/cycle-9/pr_merge_verification.txt`）：
    - `gh pr create --base axiom-v2-1 --fill` + `gh pr merge https://github.com/fluxionlab/axiom/pull/9 --merge` -> 退出 `0`；
    - `git fetch origin && git merge-base --is-ancestor 102a2044856e4cea078f5f9434727d5009f51a06 origin/axiom-v2-1` -> 退出 `0`；
    - `origin/axiom-v2-1` = `f7b3cb666b2630f935c222eafdb0a8c5c31ecb58`；`origin/main` = `4328fb17a0809d58a42fa670c565a3cbc33bb95d`（未变动）。
- **进度量本步实测值及来源**：`剩余未闭合编号要求数(down)` 预计由 `2` 降至 `0`（`REQ-11`、`REQ-12` 均已提交产物与证据，最终计数由 Cycle 9 独立验收者在 `origin/axiom-v2-1` 干净克隆核验后确认）。
- **实际投入**：约 `11` 分钟墙钟。
- **向主 agent 提过的问题及回答**：无。
- **下一步 / 复评或换量请求**：请求 Cycle 9 独立验收者在 `origin/axiom-v2-1`（`f7b3cb666b2630f935c222eafdb0a8c5c31ecb58`）干净克隆上执行 `M-04` 与全任务终验（无复评或换量请求）。
