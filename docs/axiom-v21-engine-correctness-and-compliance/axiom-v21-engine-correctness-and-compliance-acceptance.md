# 验收记录：axiom-v21-engine-correctness-and-compliance

## 未闭合缺陷

无（`M-04-S1` 检查点 `c9af74d`、PR `#8` 合入 `origin/axiom-v2-1` 提交 `993ce79` 与全任务终验全部通过：`REQ-10` 与 `REQ-11` 已闭合，里程碑 `M-01..M-04`（`4/4`）全部 `已完成`，风险 `R-01..R-05`（`5/5`）全部 `已退休`，状态头已置为 `已完成`）。

## 根因与范围

- **本圈（`c=7` / `M-04-S1` & `M-04` 整碑与全任务终验）独立复验结果**：`0` 实现缺陷、`0` 验证缺口；在 `origin/axiom-v2-1`（`993ce79eb949acb5cbb22a3a80d6a76a814d75f6`）干净克隆 `/tmp/axiom-accept-axiom-v21-engine-correctness-and-compliance-c7`（验后已验证清理）独立完成全部复验（完整日志见 `docs/axiom-v21-engine-correctness-and-compliance/evidence/cycle-7/verifier_c7.txt`）：
  - **PR `#8` 与集成分支 `origin/axiom-v2-1` 合入核验（`REQ-11`）**：
    - `gh pr view 8` 证实 `baseRefName = "axiom-v2-1"`、`headRefName = "axiom-v21-engine-correctness-and-compliance"`、`state = "MERGED"`、`mergeCommit = 993ce79eb949acb5cbb22a3a80d6a76a814d75f6`；
    - `git merge-base --is-ancestor c9af74d339e38550782c3e31403f2d18b2b71a4e origin/axiom-v2-1` 退出码 `0`；
    - `git diff --stat origin/axiom-v2-1..HEAD` 仅含 `docs/axiom-v21-engine-correctness-and-compliance/` 下的流程/证据文件，零未合入代码或测试；
    - `origin/main` 维持 `4328fb17a0809d58a42fa670c565a3cbc33bb95d` 未被触碰，`/Users/camus/Work/fluxionlab/axiom` 干净未修改。
  - **B3 全仓公开 API 门面重导出与跨目标 `.mbti` 零分叉核验（`REQ-10`）**：
    - 独立逐包核对 `git diff 95f3173..993ce79 -- 'src/*/pkg.generated.mbti' 'src/pkg.generated.mbti'`：`core`/`storage`/`runtime`/`async_computations`/`migration` 新增的全部公开类型（`LockRecordTarget`、`PiiErasureHookContext`、`PiiErasureSnapshot`）、顶层函数（`is_index_method_supported`、`should_skip_managed_index`）、枚举变体/方法（`FieldSensitivity::SecretPii`/`is_secret`/`is_pii`/`pii_target`）、构造器/配置项及 `ManagedRuntime::{setup(ignore_unsupported_index_methods?), create_facts_batch}` 均已在 `src/facade.mbt` 完整重导出且在 `src/facade_test.mbt` 编译与行为覆盖，缺失公开符号 `0`。
  - **架构红线与术语/测试卫生终检（`REQ-10`）**：
    - `95f3173..993ce79` 零 `NestedDispatch` 新增、零 `src/driver/` 外 `extern`、零非测试 `Ref[` 新增、`moon.mod` 与 `src/**/moon.pkg` 保持零 `@delta`/`@facet` 与严格 7 子包单向 DAG、零 B1 裸 `FieldSensitivity::Secret` 漏判、零内部轮次/需求编号/下游项目名黑话、零既有测试删减或断言弱化（总测试数较基线 `wasm-gc` `38 -> 48`、`native` `478 -> 531`、`js` `478 -> 530`）；Docker 隔离容器 `axiom-pg-test` 为 `pgvector/pgvector:pg18` 且 `/usr/share/postgresql/18/extension/vector.control` 就绪。
  - **`origin/axiom-v2-1`（`993ce79`）干净克隆完整 `bash scripts/ci.sh` 一次全绿**（墙钟 `2m28s`，退出码 `0`，CI 后干净克隆 `git status` 零漂移）：
    - `[0/6]` `ensure-deps.sh` & 隔离容器 `127.0.0.1:55439` 就绪；
    - `[1/6]` `moon fmt --check` 通过；
    - `[2/6]` `moon info` native/js `.mbti` 零漂移零分叉通过；
    - `[3/6]` `moon check --deny-warn`（`native` / `js`）零警告通过；
    - `[4/6]` `src/core` `wasm-gc` `moon check --deny-warn` 与 `moon test` `48/48` 通过；
    - `[5/6]` `moon test --target native` `531/531` 通过（`PERF_DERIVED_FIELDS_48_ENTITIES`: `total_ms=185 avg_ms=18`、`PERF_CREATE_FACTS_BATCH_260`: SQLite `1ms vs 23ms` / PG `16ms vs 3736ms`、`AXIOM_V2_PERCEUS:iters=200,dispatches=800`、`AXIOM_Q06_SNAPSHOT` 与基线零漂移）；
    - `[6/6]` `NODE_PATH="$PWD/node_modules" moon test --target js` `530/530` 通过（`PERF_DERIVED_FIELDS_48_ENTITIES`: `total_ms=124 avg_ms=12`、`PERF_CREATE_FACTS_BATCH_260`: SQLite `3ms vs 42ms` / PG `22ms vs 4242ms`、`AXIOM_V2_PERCEUS:iters=200,dispatches=800`、`AXIOM_Q06_SNAPSHOT` 与基线零漂移）。
  - **全任务终验判定**：核心目标 1、2、3（契约 `C-01`、`C-02`、`C-03` 及 B1/B2/B3 全称性质）与编号要求 `REQ-01..REQ-11` 残余均为 `0`，里程碑 `4/4` `已完成`，风险 `5/5` `已退休`，硬预算已用 `USD 0`。
  - **本圈结论**：`已完成`（`progress: 11, 8, 7, 6, 5, 3, 2 -> 0`，`milestones: 3/4 -> 4/4`，`cycle: 6/8 -> 7/8`，`status: 实现中 -> 已完成`）。

## 下一步要达成的结果

无（任务已达成全部核心目标与终验条件，`status: 已完成`）。主 agent 按「运行记录」补充总结、将终态记录提交合入 `origin/axiom-v2-1`、向用户报告并执行队列接力条款即可。

## 门禁

- **最终终验门禁（均已通过）**：
  - `origin/axiom-v2-1`（`993ce79`）干净克隆上 `bash scripts/ci.sh` 退出 `0`（`wasm-gc` `48/48`、`native` `531/531`、`js` `530/530`）；
  - `gh pr view 8` 确认 `baseRefName == "axiom-v2-1"`、`state == "MERGED"`，`origin/main` 零改动；
  - `git merge-base --is-ancestor c9af74d origin/axiom-v2-1` 退出 `0`。

## 工作者提案

（任务已终验完成，无后续工作者提案。）
