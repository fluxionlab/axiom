# 验收记录 — `new-engine-semantic-polish`

## 未闭合缺陷

（`c=3` 独立终验对最终检查点 `f3abd691241483ac4e3dbff3ccf203ab6b7c0874`、里程碑 `M-02` 及全任务 3 份验收契约 / 全部核心目标 / 编号要求 `REQ-01..REQ-09` 判 **`已完成`**；无未闭合实现缺陷与验证缺口。里程碑 `M-02` 由 `待审` 推进为 **`已完成`**（`milestones: 2/2`），风险 `R-05` 退休（`risks: 5/5`），4 篇 `docs/escaped-defects/2026-12-31-*.md` 台账条目全部核验通过并锁定。）

## 根因与范围

- **本圈（`c=3`，检查点 `f3abd691241483ac4e3dbff3ccf203ab6b7c0874`）独立终验范围**：
  - 范围：`M-02-S1` 全部交付物（`REQ-07` 架构与工作树护栏、`REQ-08` 干净隔离克隆完整 `bash scripts/ci.sh` 与 `500+60` 样本外双目标随机差分、`REQ-09` / `D-08` 4 篇 `full` 级 `escaped-defect` 台账条目），以及全任务核心目标 1–3 与验收契约 1–3 终验。
  - **设计差异核对**（`node prompt/skill/cycle.mjs docs/new-engine-semantic-polish diff approved-d0`）：
    - 累计改动仅含 `c=1`/`c=2` 验收头推进、`R-03`/`R-04` 退休、`M-01` 完成、`M-02` 标待审及 `c=2` 已获独立核验的 `D-03` `(a)+(b)` 局部演进；零越过固定约束 6 冻结项，零抹除或弱化既有必达条件与门禁。
  - **B 类台账元数据闭表与提交护栏核验**（100% 全查，零误差）：
    - `git diff --name-only 59bfd281..HEAD -- docs/escaped-defects/` 权威派生共 4 篇条目：
      1. `docs/escaped-defects/2026-12-31-issue-78-is-live-entity-empty-states-fail-open.md`（`issue: #78`, `tier: full`, `mechanism: admission-policy`, `module: plan, sql_compiler`, `lanes: compile, contract`, `status: closed`, `fix-commit: 1e10bf0ed5db01b3fad2067c0af8c5e65d062601`）
      2. `docs/escaped-defects/2026-12-31-issue-78-visible-or-unconditional-allow-08p01.md`（`issue: #78`, `tier: full`, `mechanism: sql-pushdown`, `module: sql_compiler`, `lanes: contract, pg, fuzz`, `status: closed`, `fix-commit: 1e10bf0ed5db01b3fad2067c0af8c5e65d062601`）
      3. `docs/escaped-defects/2026-12-31-issue-78-multi-segment-mode-c-and-matchborn-refusal-order.md`（`issue: #78`, `tier: full`, `mechanism: event-folding`, `module: engine`, `lanes: wbtest, pg, fuzz`, `status: closed`, `fix-commit: 63053493ef44754976bd012f55796c5ee366933f`）
      4. `docs/escaped-defects/2026-12-31-issue-78-heterogeneous-order-spec-non-transitive-compare.md`（`issue: #78`, `tier: full`, `mechanism: compile-validation`, `module: plan, engine`, `lanes: compile, wbtest, pg, fuzz`, `status: closed`, `fix-commit: 1e10bf0ed5db01b3fad2067c0af8c5e65d062601`）
    - 4/4 元数据字段全部合法落入 `docs/escaped-defects/README.md` 封闭词表与新内核既有 `module` 约定，`fix-commit` 全部通过 `git cat-file -e <sha>^{commit}` 解析，`.agents/skills/escaped-defect/SKILL.md` 第 5 节 13 项 `full` 卡片字段齐全，零 `/tmp` 路径引用。
    - 护栏核验：`git log --stat 59bfd281..HEAD` 确认 `f3abd691` 仅新增 4 篇台账（零修改 `src/`/`scripts/`/`README.mbt.md`）；`git diff --stat 59bfd281..HEAD -- src/{ontology,plan,sql_compiler,engine}/pkg.generated.mbti scripts/ README.mbt.md` 为空；主工作树 `git status -s` 仅保留原有 5 处路径及 `docs/new-engine-semantic-polish/`，零越界污染。
  - **C 类 4 篇台账 100% 逐行/逐计数/逐日志原始核查**（不抽样，4/4 零误差通过并锁定）：
    - **同机制既有条目计数**（直接基于 `git ls-tree 59bfd281 docs/escaped-defects/` 与 `git show` 核对）：`admission-policy = 44`（6 篇新内核条目文件名全中）、`sql-pushdown = 5`（5 篇全中）、`event-folding = 5`（5 篇全中）、`compile-validation = 20`（1 篇新内核条目全中），4/4 精确零误差。
    - **源码行号精确性**（直接以 `git show <59bfd281|1e10bf0e|63053493|HEAD>:<path>` 逐处核查）：
      - `F-01`：`59bfd281` `privacy_flow.mbt:3647-3680`（`:3676` `let _ = live_states`、`:3678` `None =>`）、`query_sql.mbt:2045-2072`（`:2056-2069`）、`oracle_ref:2022-2034`；`1e10bf0e` `privacy_flow.mbt:3649-3654, 3684-3689`、`query_sql.mbt:2067-2069`；`HEAD` `query_plan.mbt:1799, 1840, 1873`；`33` 处既有 `IsLiveEntity` 扫描计数（`e4_ledger_and_schema_audit.log`）——全部精确吻合。
      - `F-02`：`59bfd281` `query_sql.mbt:2368-2413, 2653-2855, 2743-2855`；`1e10bf0e` `query_sql.mbt:2291-2772`（`:2291, 2303, 2427, 2591, 2746`）与 `:3477-3633`（`:3477, 3493, 3503, 3516, 3530, 3547, 3582, 3613, 3621, 3633`）；14 组 `assert_sql_slots_exact_1_to_1` 单测调用与 6 组 PG 18 查询（`q_root_pub`, `q_root_priv`, `q_count_priv`, `q_join_pub`, `q_rel_pub`, `q_forced_false`）——全部精确吻合。
      - `F-03`/`F-04`/`F-06`：`59bfd281` `set_pushdown.mbt:2184-2198, 2631`、`dispatch.mbt:5020-5023`、`fold.mbt:1604-1611, 1638-1640`、`oracle_ref:4216-4218, 4442-4444, 5280-5283, 5448-5452, 5489-5493`、`query_sql.mbt:3014`；`HEAD` `query_plan.mbt:1287, 2050-2080`；`63053493` `set_pushdown.mbt:1991-2002, 2195-2305`、`fold.mbt:1608, 1639-1650`、`oracle_ref:4275, 4281-4294, 4403, 4508-4577, 5340-5546, 5715, 5758`；5 个黑盒回归测试（含 `PROBE_4B2` 7 组、`PROBE_3` 5 组）与 1 个白盒测试——全部精确吻合。
      - `F-05`：`59bfd281` `pg_arrays.mbt:621-642`（`:636-640`）、`oracle_ref:551-555`、`issue63_reg:417-457`；`1e10bf0e` `compile.mbt:190-522`（`:3083, 3161, 3205, 3340`）、`pg_arrays.mbt:620-659`、`oracle_ref:559-620, 2513`（在 `HEAD` 同为 `:2513`）、`fold.mbt:349`、`eval.mbt:1149, 1158`——全部精确吻合。
    - **测试名与日志引述核对**：10/10 最近既有测试全名均逐字存在于对应测试文件，`escape_proof_nearest_59bfd281.log`、`green_head_per_defect.log`、`evidence/cycle-1/red_*.log` 与 `evidence/cycle-2/red_*.log` 中全部失败消息与 `ESCAPE-PROOF: red [test-failure]` / `green` 输出逐字一致。
  - **独立干净隔离克隆全仓双目标终验复跑**（`/tmp/axiom-accept-c3-65931` @ `f3abd691241483ac4e3dbff3ccf203ab6b7c0874`，耗时 `28m 58s`，验毕已彻底清理 `CLEANUP_OK`）：
    - 完整 `bash scripts/ci.sh`：exit `0`（`0/6..6/6` 全绿，`0` 失败、`0 #skip`，`rg -n '#skip' src/` 零命中）：
      - `[1/6]` `moon fmt --check`、`[2/6]` `moon info` + `.mbti` 零漂移零分叉、`[3/6]` `native`/`js` `--deny-warn`：全部 exit `0`。
      - `[4/6]` 纯无 FFI 包 `wasm-gc`：`407/407 passed`（182 + 18 + 2 + 11 + 5 + 134 + 55，`0 failed`）。
      - `[4.5/6]` `must-not-compile.sh`（`27 lines are refused as marked, and no other`，4 内部包外部导入封锁 OK）与 `every-bound-is-needed.py`（`frozen_v2=21/21 zero-diff+zero-untracked`, `shared_infra=3/3 locked`, `driver_core_allowlist=OK`, `text_json_allowlist=OK`, `new_public_pkgs=4`, `bounds_verified=5`, `sql_plan_op_bijection=active(OK)`）：全部 exit `0`。
      - `[5/6]` `moon test --target native`：`2759/2759 passed`（974 + 373 + 1412，`0 failed`），其中 `m02_s3` `100` 种子 `2971` 步全绿（`f02_vo_sibling=394`, `f03_f04_xtable_refuse=50`, `f05_homog_dec_order=25`, `f06_onlyby_alias=782`）。
      - `[6/6]` `moon test --target js`：`2724/2724 passed`（975 + 373 + 1376，`0 failed`），`m02_s3` `100` 种子计数与 `native` 完全一致。
    - 扩展随机差分与样本外双目标终验（`1120` 种子·目标运行全部零失败）：
      - `AXIOM_DIFF_SEEDS=500` `native` & `js`：均 `Total tests: 2, passed: 2, failed: 0.`（`steps=14838`，`f02_vo_sibling=1962`, `f03_f04_xtable_refuse=250`, `f05_homog_dec_order=125`, `f06_onlyby_alias=3899`）；
      - `AXIOM_DIFF_SEED_START=30001 AXIOM_DIFF_SEEDS=60` `native` & `js`：均 `Total tests: 2, passed: 2, failed: 0.`（`steps=1765`，`f02_vo_sibling=244`, `f03_f04_xtable_refuse=30`, `f05_homog_dec_order=15`, `f06_onlyby_alias=473`）。
  - **进度、风险与任务终态推进**：`M02-未闭环终验交付项(down)` 实测由 `6` 降至 `0`（`6, 3, 0 || 6, 0`）；风险 `R-05` 标为 `已退休`（`risks: 5/5`）；里程碑 `M-02` 推进为 **`已完成`**（`milestones: 2/2`）；任务状态头推进为 `status: 已完成`、`cycle: 3/3`。

## 下一步要达成的结果

- 无（全部 2 个里程碑 `M-01..M-02` 已达成 **`已完成`**，全部 5 条风险 `R-01..R-05` 已 **`已退休`**，全部 3 份验收契约与 `REQ-01..REQ-09` 终验 100% 通过，外部付费 API 费用 `0`；交回主 agent 补充终止总结并向用户报告）。

## 门禁

- **当前应红**：无。
- **终验全绿记录（`c=3` 独立干净隔离克隆 @ `f3abd691241483ac4e3dbff3ccf203ab6b7c0874` 全部通过）**：
  - `git diff --name-only 59bfd281..HEAD -- docs/escaped-defects/` + B/C 类台账 100% 全查 → `4/4 PASS`
  - `bash scripts/ci.sh` → exit `0`（`wasm-gc` `407/407`、`native` `2759/2759`、`js` `2724/2724`、`0 #skip`、`frozen_v2=21/21`、`sql_plan_op_bijection=active(OK)`）
  - `AXIOM_DIFF_SEEDS=500`（`native` + `js`）→ 均 `2/2 passed, 0 failed`（`14838` 步）
  - `AXIOM_DIFF_SEED_START=30001 AXIOM_DIFF_SEEDS=60`（`native` + `js`）→ 均 `2/2 passed, 0 failed`（`1765` 步）

## 工作者提案

（任务已终验完成，无待处理提案。）
