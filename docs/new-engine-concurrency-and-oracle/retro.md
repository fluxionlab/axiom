# 运行记录：新内核并发止血、参考语义裁判与两级锁并发改造

- 任务文件：`docs/new-engine-concurrency-and-oracle/new-engine-concurrency-and-oracle-task.md`
- 生成印记：`generated-by: orchestrated-task | template-sha256: b5f663485901 | generated-at: 2026-12-30`
- runner：`prompt/skill/cycle.mjs`（SHA-256 `5c49d64793bb`）
- 模型放置：主 agent `Gemini Neon (XHigh)`；独立评审 / 工作者 / 验收者均为 `Gemini Neon (High)`（用户指定）

---

## d0 · 主 agent（首次立项）

- **模型与强度**：主 agent `Gemini Neon (XHigh)`（并入 3 路只读源码调研 `research` 子 agent，均使用 `Gemini Neon (High)`）
- **结论**：完成主干同步（`origin/main` `8940475b`）、项目画像更新、任务文件生成与自检、全套基线 `bash scripts/ci.sh` 实测、3 路只读源码核查、4 项立项期 PG 18 最小验证实验（退休 `R-01`、`R-02`、`R-03`）、7 样本真实切片单位成本测速，并完成初版设计文档 `docs/new-engine-concurrency-and-oracle/new-engine-concurrency-and-oracle.md` 撰写与状态头初始化，准备派发首次立项独立评审。
- **对上一轮预期的核对**：无（首次进入）。
- **只读源码调研与立项实验要点**：
  - Step-0 调研（`research` `6ec2321f`，`Gemini Neon (High)`）：核实 8 处 `max_retries` 重试循环（`dispatch.mbt:4082`, `erasure.mbt:1110`, `outbox_timer.mbt:2372`, `causal_external_process.mbt:509,790,1187,1381,2554`）、擦除锁 `1..9999` 与 SCC 锁 `10001+`、`fire_due_timer`/`settle_external_receipt`/`settle_external_process` 原有全局锁序、`Engine::acquire_fairness_gate` 任意 `bucket_key` 测试契约、9 个 `EXPLAIN` 测试文件及 `m02_s22` 等 `pg_locks` 测试。
  - Step-1 调研（`research` `14d06c40`，`Gemini Neon (High)`）：核实 4 条主写路径（Mode A/B/C/D）与混合分段选择入口、`dispatch.mbt:5890-6019` 内联 `compile_policy_sql` 重复实现及 `query_sql.mbt:2008` `OnlyBy` 差异、`m02_s23_diff_150_seeds_test.mbt` 缺口、`#69`–`#74` 全部已合入关闭及 48 个核心 AST 枚举变体全集。
  - Step-2 调研（`research` `aed81921`，`Gemini Neon (High)`）：核实 `analysis.mbt` 现行 4 条件隔离级推导与 `Lookup` 双向边（`L593-601`）、`IvmExtremumRefresh`/`IvmLookupRefresh`/`IvmLookupReverseRefresh`/`IvmKeyedProjectionMerge`/`CrossTableWarSiblingCte` 单语句锁与 EPQ 风险、88 处隔离级/SCC 门锁测试断言、`phase3_r2_b03_b04_deadlock_test.mbt:641-652` 单行 0 额外锁约束、以及 `Timer`/`EP`/`Receipt`/`erase_subject` 硬编码 `Serializable` 入口与异步钩子读列遗漏。
  - 立项 PG 18 实测（`evidence/d0/pg_experiments.txt`）：E1 零列门锁表 0 用户列且 16 并发零重试 160/160 全胜（vs 旧锁 147/160 冲突）、`pg_locks` 观测 `ShareLock`、`EXPLAIN LOCK TABLE` 报 `42601`；E3 证实 `query_sql.mbt:2008` `OnlyBy` 在 `NOT(...)` + `NULL` 下返回 `true`（fail-open）；E4 证实 `IvmLookupRefresh` 在 `ReadCommitted` 无先行锁下 EPQ 覆写旧值 `v1`，先行锁后得 `v2`；E5 证实双父菱形零列两级门锁表并发 1→16 吞吐 1208→4923 TPS（4.07x），0 死锁 0 计数错误。
  - 基线与切片测速（`evidence/d0/baseline_and_slices.txt`）：完整 `bash scripts/ci.sh` PASS（24m28s）；新内核 4 包 379 tests `native` 71.8s / `js` 68.2s；7 样本单测中位 `3.32s`，`m02_s23` 150 种子 18.43s（`123ms/种子`）。
- **本轮写下的预期与预计投入**：
  - 预期 1：独立评审核验 4 条评审条件与 `evidence/d0/*` 实测证据，无未反驳阻塞问题或仅发现少量可在 1 轮修订内闭环的边界问题。
  - 预计投入：独立评审 1 次调用，约 5–10 分钟墙钟。
- **偏离说明**：无。
- **证据位置**：
  - `docs/new-engine-concurrency-and-oracle/evidence/d0/step0_population.txt`
  - `docs/new-engine-concurrency-and-oracle/evidence/d0/step1_step2_population.txt`
  - `docs/new-engine-concurrency-and-oracle/evidence/d0/pg_experiments.txt`
  - `docs/new-engine-concurrency-and-oracle/evidence/d0/baseline_and_slices.txt`
- **本轮用量**：无（执行环境未报告 token/费用；含 3 路 `research` 子 agent）。
- **活动墙钟**：约 30m（含 24m28s 基线 `bash scripts/ci.sh` 与 3m31s 切片测速）。
- **下一步**：派发独立评审（进入方式：首次立项的评审）。

---

## d0 · 独立评审（首次立项的评审）

- **模型与强度**：独立评审 `Gemini Neon (High)`
- **结论**：`需要修订`（`design-round: 0/3 -> 1/3`；新增 3 项阻塞问题 `B-01`、`B-02`、`B-03` 均在步骤 2 的 `D-07`/`D-08`/`D-06`，另记 3 条注意事项 `N-01`–`N-03`；评审条件 2/3/4 通过，条件 1 未通过）。
- **对上一轮预期的核对**：
  - 预期 1（独立评审核验 4 条评审条件与 `evidence/d0/*` 实测证据，无未反驳阻塞问题或仅发现少量可在 1 轮修订内闭环的边界问题）：**命中**（核验了全部 4 条评审条件与核心源码；步骤 0/1 设计扎实，步骤 2 发现 3 项边界/一致性阻塞问题，均可在 `d1` 一轮修订内闭环）。
- **本轮写下的预期与预计投入**：
  - 预期 1：主 agent 在 `d1` 修订 `D-06`/`D-07`/`D-08` 后，单锚树 `None` 组锁适用条件（全组零 `Exclusive` 交互）、`ReadCommitted` 下 0 行预锁/子行反查阻断语义、`AnchorPrelocks` 与 Step 1c 统一按 `G_tbl` 排序及消除 `FOR SHARE` 升级死锁、以及 `D-08` 整组切换与 SDG 环条件 4 / `erase_subject` 归组的无矛盾口径均清晰闭合，且无新增阻塞项。
  - 预计投入：主 agent `d1` 再设计 1 轮（约 5–10 min）+ 独立评审复审 1 次（约 3–5 min）。
- **偏离说明**：无。
- **证据位置**：
  - 评审账本与结论：`docs/new-engine-concurrency-and-oracle/new-engine-concurrency-and-oracle-review.md`（`B-01`–`B-03`、`N-01`–`N-03`、`## d0 独立评审结论：需要修订`）
  - 核查源码位置：`src/plan/analysis.mbt:522-645,987-1250`、`src/engine/dispatch.mbt:4082-4240,5600-6025`、`src/engine/erasure.mbt:760-1509`、`src/engine/outbox_timer.mbt:2372-2465`、`src/engine/causal_external_process.mbt:790-1035,2080-2170,2550-2620`、`src/sql_compiler/query_sql.mbt:1987-2025`、`src/sql_compiler/ops.mbt`、`src/driver/moon.pkg`、`scripts/every-bound-is-needed.py`
- **本轮用量**：无（执行环境未报告 token/费用）。
- **活动墙钟**：约 6m。
- **下一步**：主 agent 进入「再设计」（先执行 `snapshot design-d1`，逐项处理 `B-01`、`B-02`、`B-03` 并更新账本状态后再次派发独立评审）。

---

## d1 · 主 agent（再设计）

- **模型与强度**：主 agent `Gemini Neon (XHigh)`
- **结论**：按 `d0` 独立评审结论完成 `design-d1` 快照存档、补跑 PG 18 最小验证实验 E6–E8（`evidence/d1/pg_d1_experiments.txt`），修订 `D-06`、`D-07`、`D-08` 与 `M-03-S1/S2`，并将账本 `B-01`、`B-02`、`B-03` 全部标为 `closed`（注意事项 `N-01`–`N-03` 遵循规范不写入设计，将于派发对应步骤时纳入交底核查），准备派发 `d1` 独立评审复审。
- **对上一轮预期的核对**：
  - 预期 1（主 agent 在 `d1` 修订 `D-06`/`D-07`/`D-08` 后，单锚树 `None` 条件、`ReadCommitted` 0 行预锁阻断、统一 `G_tbl` 预锁以及 `D-08` 两层无矛盾口径清晰闭合）：**命中**（三项阻塞问题均以最小 PG 18 实验 E6/E7/E8 实证并修订完毕）。
- **本轮写下的预期与预计投入**：
  - 预期 1：独立评审通过 `diff design-d1` 核验 `B-01`、`B-02`、`B-03` 及 E6–E8 证据，4 条评审条件全部通过，状态头推进至 `实现中`、`next-step` 指向 `M-01-S1` 并落盘 `approved-d1` 快照。
  - 预计投入：独立评审 1 次调用，约 3–5 分钟墙钟。
- **偏离说明**：无。
- **证据位置**：
  - 快照：`docs/new-engine-concurrency-and-oracle/evidence/snapshots/design-d1/`
  - 实验输出：`docs/new-engine-concurrency-and-oracle/evidence/d1/pg_d1_experiments.txt`（E6 `with_gate=true sum_v=1`；E7 `deadlocks=0 oversells=0 escalations=153`；E8 `deadlocks=0 wrong_counters=0`）
  - 修订后的设计与账本：`docs/new-engine-concurrency-and-oracle/new-engine-concurrency-and-oracle.md`、`docs/new-engine-concurrency-and-oracle/new-engine-concurrency-and-oracle-review.md`
- **本轮用量**：无。
- **活动墙钟**：约 4m。
- **下一步**：派发 `d1` 独立评审（进入方式：首次立项的评审）。


---

## d1 · 独立评审（首次立项的评审）

- **模型与强度**：独立评审 `Gemini Neon (High)`
- **结论**：`通过`（核验 `diff design-d1` 与 PG 18 实验 E6/E7/E8，确认 `B-01`、`B-02`、`B-03` 均成立闭合，新增 1 条非阻塞注意事项 `N-04`，评审四条件全部满足；状态头推进至 `status: 实现中`、`next-step: M-01-S1`，存档快照 `approved-d1`，写入 `M-01-S1` 验收记录与预期）。
- **对上一轮预期的核对**：
  - 预期 1（独立评审通过 `diff design-d1` 核验 `B-01`、`B-02`、`B-03` 及 E6–E8 证据，4 条评审条件全部通过，状态头推进至 `实现中`、`next-step` 指向 `M-01-S1` 并落盘 `approved-d1` 快照）：**命中**（三项阻塞问题均获源码与 E6/E7/E8 证据验证闭合，无新阻塞项，四条件全部通过）。
- **本轮写下的预期与预计投入**：
  - 预期 1：`M-01-S1` 静态门禁（`fmt`、`.mbti` 零漂移零分叉、`wasm-gc` 纯包、`must-not-compile.sh`、`every-bound-is-needed.py` 56/56 双射及 21/21 冻结 v2 零 diff）全部 exit 0；
  - 预期 2：新内核 4 包（`ontology`/`plan`/`sql_compiler`/`engine`）在 `--target native` 与 `--target js` 全量测试 0 failed（含 `m05_s51`、`m02_s22`、`m03_s32`/`def_c37` 与 9 个 `EXPLAIN` 适配测试）；
  - 预期 3：进度量 `step0_remaining_gates_and_loops(down)` 从 `10` 降至 `<= 2`。
  - 预计投入：工作者 `M-01-S1` 约 `15–20 min` + 验收者 `c=1` 约 `8–12 min`。
- **偏离说明**：无。
- **证据位置**：
  - 评审账本与 `d1` 结论：`docs/new-engine-concurrency-and-oracle/new-engine-concurrency-and-oracle-review.md`（`B-01`–`B-03` 复核、`N-04`、`## d1 独立评审结论：通过`）
  - 批准快照：`docs/new-engine-concurrency-and-oracle/evidence/snapshots/approved-d1/`
  - 验收记录：`docs/new-engine-concurrency-and-oracle/new-engine-concurrency-and-oracle-acceptance.md`
  - 核查源码与实验：`evidence/d1/pg_d1_experiments.txt`（E6/E7/E8）、`src/plan/analysis.mbt:515-760,980-1260`、`src/engine/dispatch.mbt:5780-5920`、`src/engine/booking_vertical_slice_test.mbt:1-310`
- **本轮用量**：无（执行环境未报告 token/费用）。
- **活动墙钟**：约 4m。
- **下一步**：主 agent 按「派发一步」派发工作者执行 `M-01-S1`。

---

## c1 · 主 agent（派发 M-01-S1）

- **模型与强度**：主 agent `Gemini Neon (XHigh)` → 派发工作者 `Gemini Neon (High)`（`Role: Worker (M-01-S1)`）
- **结论**：`d1` 独立评审已通过并落盘 `approved-d1` 快照，核对状态头与 `acceptance.md` 一致（`next-step: M-01-S1`），向工作者交底已核实源码线索并派发实现 `M-01-S1`。
- **事实交底要点（均已核实自源码与 `evidence/d0/*`）**：
  - 建表 DDL 入口：`src/sql_compiler/ddl.mbt:919-1007`（`compile_all_ddl`），生成零行零列门锁表 `CREATE TABLE IF NOT EXISTS "_Gate_Erasure_<id>" ()` / `"_Gate_Scc_<id>" ()`（兼容 `scan_canary_across_public_schema`）。
  - `SqlPlanOp` 双射位置：`src/sql_compiler/ops.mbt:7-8,140-141,202-203,289-297,534-535`、`src/sql_compiler/dml_sql.mbt:4-27`、`src/sql_compiler/ivm_sql.mbt:2655-2656`、`src/sql_compiler/sql_compiler_test.mbt:1175-1185`（受 `scripts/every-bound-is-needed.py` 56/56 双射校验约束）；保留 `AdvisoryFairnessGate` 供 `Engine::acquire_fairness_gate` 任意 `bucket_key` 测试兼容。
  - 门锁与 8 处重试循环（共 24 处冲突 continue 分支，见 `N-02`）：`dispatch.mbt:4082-4240`、`erasure.mbt:760-792,1110-1312`、`outbox_timer.mbt:2372-2739`、`causal_external_process.mbt:509-658,790-1133,1187-1327,1381-1561,2104-2139,2554-2708`；严守定时器/回执既有锁序 `ErasureGates < "_CausalRoot_" UPSERT < "_ExternalReceipt_" 行锁 < SCC Gates < 业务行锁` 不倒置。
  - `src/engine/moon.pkg` 主 `import` 可引入 `"moonbitlang/core/async"` 以使用 `@async.sleep` / `@async.now`；MoonBit 1.0 可选具名参数语法为 `~`（`retry_base_delay_ms~ : Int32 = 5`, `retry_max_delay_ms~ : Int32 = 100`，参考 `src/engine/types.mbt:538-645`）；包内 `src/engine/pg_arrays.mbt:692-727` 已有 `DetRng`。
  - 需适配测试：`m05_s51_sql_plan_op_o1_explain_test.mbt:163-174,1009-1025,1399`、`m02_s22_kp_lookup_r05_test.mbt:2010-2040,2184-2215,3298-3529`、以及其余 7 个 `EXPLAIN` 测试（`def_c45:770`, `deactivation_vertical_slice:3002,3051`, `def_c48:139`, `booking_vertical_slice:1380`, `payment_vertical_slice:3547`, `m02_s21:2932..3188`, `def_c25:918,1508`）。
  - 仓规红线：严禁触碰 21 个冻结 v2 包；修改公开接口后运行 `moon info && moon fmt`；提交检查点时严禁 `git add -A`/`.` 以免误提交未跟踪文件 `docs/architecture/new-engine-refactor-paradigm-audit.md`。
- **本轮用量**：无。
- **活动墙钟**：< 1m。
- **下一步**：等待 `M-01-S1` 工作者完成检查点提交与「工作者提案」。

---

## c1 · 工作者（M-01-S1）

- **模型与强度**：工作者 `Gemini Neon (High)`
- **结论**：完成 `M-01-S1` 全部改动（零列门锁表 DDL、`SqlPlanOp::TableGateLock` 56/56 双射替换、`dispatch`/`erase_subject` 快照前取锁、定时器/回执 6 路径保序替换、8 处重试循环全部 24 处冲突 continue 分支接入独立种子全抖动指数退避与可选延迟参数、10 个受影响测试适配 + 新增 DDL 与退避白盒单测），全部静态门禁与双目标 4 包测试全绿，已提交检查点 `d86b9dca` 并在 `new-engine-concurrency-and-oracle-acceptance.md` 写入客观「工作者提案」（`M-01` 保持 `开放`）。
- **对上一轮预期的核对**：由验收者独立核对（工作者自检：全部静态门禁 exit 0、`wasm-gc` 164/164、`native` 381/381、`js` 381/381、21/21 冻结 v2 零 diff）。
- **本轮写下的预期与预计投入**：无（工作者不写下一圈预期，交验收者判定）。
- **偏离说明**：无。
- **证据位置**：
  - 检查点提交：`d86b9dca`
  - 静态与 `wasm-gc` 门禁日志：`docs/new-engine-concurrency-and-oracle/evidence/cycle-1/static_gates.log`
  - 双目标 4 包测试日志：`docs/new-engine-concurrency-and-oracle/evidence/cycle-1/four_pkg_tests.log`
  - 人口普查输出：`docs/new-engine-concurrency-and-oracle/evidence/cycle-1/population_audit.txt`
  - 工作者提案：`docs/new-engine-concurrency-and-oracle/new-engine-concurrency-and-oracle-acceptance.md`（「工作者提案」段）
- **本轮用量**：无（执行环境未报告 token/费用）。
- **活动墙钟**：约 `17m`。
- **下一步**：交验收者执行 `c=1` 独立复验（`M-01-S1`）。

---

## c1 · 主 agent（派发验收者）

- **模型与强度**：主 agent `Gemini Neon (XHigh)` → 派发验收者 `Gemini Neon (High)`（`Role: Verifier (Cycle 1)`）
- **结论**：核实 `M-01-S1` 工作者已留下检查点提交 `d86b9dca` 与客观「工作者提案」（`docs/new-engine-concurrency-and-oracle/new-engine-concurrency-and-oracle-acceptance.md`），无缺失项；按流程派发第 1 圈独立验收者。
- **本轮用量**：无。
- **活动墙钟**：< 1m。
- **下一步**：等待第 1 圈独立验收者完成干净克隆独立复验并落盘验收结论。


---

## c1 · 验收者（M-01-S1）

- **模型与强度**：验收者 `Gemini Neon (High)`
- **结论**：`接受`（在基于检查点提交 `d86b9dca` 的干净隔离克隆上独立复验通过，无阻塞实现缺陷或验证缺口；进度量 `step0_remaining_gates_and_loops(down)` 由 `10` 更新为 `2`，`M-01` 保持 `开放`，`cycle` 推进至 `1/11`，`next-step` 推进至 `M-01-S2`）。
- **对上一轮预期的核对**：
  - 预期 1（静态门禁 `fmt`/`.mbti` 零漂移零分叉/`wasm-gc` 纯包/`must-not-compile.sh`/`every-bound-is-needed.py` 56/56 双射及 21/21 冻结 v2 零 diff 全部 exit 0）：**命中**（干净克隆实测全部 exit 0，`wasm-gc` `164/164` 通过，`MBTI_PARITY=OK`，见 `evidence/cycle-1/verifier_clean_clone.txt`）。
  - 预期 2（新内核 4 包 `ontology`/`plan`/`sql_compiler`/`engine` 在 `--target native` 与 `--target js` 全量测试 0 failed，含 `m05_s51`、`m02_s22`、`m03_s32`/`def_c37` 与 9 个 `EXPLAIN` 适配测试）：**命中**（干净克隆实测 `native` `381/381` passed、`js` `381/381` passed，0 failed，0 `#skip`，见 `evidence/cycle-1/verifier_clean_clone.txt`）。
  - 预期 3（进度量 `step0_remaining_gates_and_loops(down)` 从 `10` 实质下降至 `<= 2`）：**命中**（独立重算为 `2`，仅余 `M-01-S2` 压测验收与完整 `bash scripts/ci.sh` 终验）。
- **本轮写下的预期与预计投入**：
  - 预期 1：`M-01-S2` 新增步骤 0 并发止血验收测试在 `--target native` 与 `--target js` 均通过（默认 `max_retries=8`，16 并发 × 600 次：`book_one` 热点 `failed == 0`，`post_ledger_entry` 同账户与异账户均 `failed < 12`，全部不变量 100% 准确，canary 零列零干扰，定时器/回执并发 0 死锁）；
  - 预期 2：完整 `bash scripts/ci.sh` 全部 0..6 阶段 exit 0（含 21/21 冻结 v2 零 diff 与 56/56 `SqlPlanOp` 双射）；
  - 预期 3：进度量 `step0_remaining_gates_and_loops(down)` 从 `2` 归 `0`，`M-01` 达到 `已完成` 条件且 `R-04` 可退休。
  - 预计投入：工作者 `M-01-S2` 约 `30–40 min`（含约 `24.5 min` 完整 `ci.sh`）+ 验收者 `c=2` 约 `30–35 min`。
- **偏离说明**：无。
- **缺陷检索行**：无新增、复发或关闭缺陷。
- **证据位置**：
  - 验收者干净克隆复验记录：`docs/new-engine-concurrency-and-oracle/evidence/cycle-1/verifier_clean_clone.txt`
  - 验收记录：`docs/new-engine-concurrency-and-oracle/new-engine-concurrency-and-oracle-acceptance.md`
  - 核查提交：`d86b9dca`（`diff approved-d1` 为空）
- **本轮用量**：无（执行环境未报告 token/费用）。
- **活动墙钟**：约 `6m`（含 2m46s 干净克隆静态门禁 + 双目标 4 包全量测试）。
- **下一步**：主 agent 派发工作者执行 `M-01-S2`（步骤 0 16 并发 × 600 次压测验收与完整 `bash scripts/ci.sh` 终验）。

---

## c2 · 主 agent（派发 M-01-S2）

- **模型与强度**：主 agent `Gemini Neon (XHigh)` → 派发工作者 `Gemini Neon (High)`（`Role: Worker (M-01-S2)`）
- **结论**：第 1 圈验收结论为 `接受`（`d86b9dca` 通过全部静态门禁与双目标 381/381 测试，进度量 `10 -> 2`）。核对状态头与 `acceptance.md` 一致（`next-step: M-01-S2`），派发 `M-01-S2` 工作者完成步骤 0 并发止血压测回归、红绿对比验证与 `M-01` 完整 `bash scripts/ci.sh` 终验。
- **事实交底要点（均已核实自源码与 `evidence/d0/*`）**：
  - 既有竖切构造器可直接复用：`build_booking_vertical_module()`（`src/engine/booking_vertical_slice_test.mbt`）、`build_payment_vertical_modules()`（`src/engine/payment_vertical_slice_test.mbt`）、`build_deactivation_vertical_modules()`（`src/engine/deactivation_vertical_slice_test.mbt`）。
  - 16 并发压测调用 `@driver.with_isolated_pg_db(..., max_connections=16, ...)`（或 `18`）以支持真 16 并发连接复用，避免连接池瓶颈；不要修改默认 `max_retries=8`；若 `post_ledger_entry` 16 并发 × 600 次失败率逼近或 `>= 2%`，按风险 `R-04` 预设分支调优默认退避基数/上限并同步 `moon info && moon fmt`。
  - 可复用 `bash scripts/escape-proof.sh src/engine 8940475b '<filter>'` 留存新增压测在修复前基线 `8940475b` 为 `red [test-failure]`、在当前修复后为 `green` 的正反证据于 `evidence/cycle-2/`。
  - `M-01` 标 `待审` 前需运行完整 `bash scripts/ci.sh`（本机默认 `AXIOM_PF_STATES_MAX=10000` 实测约 24–25 分钟，等待期间耐心等待其自然结束）；严禁触碰 21 个冻结 v2 包，提交检查点时显式 `git add` 避免误提交 `docs/architecture/new-engine-refactor-paradigm-audit.md` 或测试产物 `docs/target-owned-sql-engine/`。
- **本轮用量**：无。
- **活动墙钟**：< 1m。
- **下一步**：等待 `M-01-S2` 工作者交付检查点提交、压测与 `ci.sh` 证据及「工作者提案」（将 `M-01` 标为 `待审`）。


---

## c2 · 工作者（M-01-S2）

- **模型与强度**：工作者 `Gemini Neon (High)`
- **结论**：完成 `M-01-S2` 步骤 0 并发止血验收套件（`src/engine/m01_s2_step0_concurrency_bleeding_test.mbt`）、按 `R-04` 预设分支经独立与 18 核并行 CI 重负载实测调优默认退避参数为 `retry_base_delay_ms=120`, `retry_max_delay_ms=4000`（`max_retries=8` 与全抖动公式不变）、完成 `8940475b` vs HEAD 双目标正反红绿证明与完整 `bash scripts/ci.sh`（0..6 全阶段 exit 0），提交检查点 `e4e1d581`，在 `new-engine-concurrency-and-oracle-acceptance.md` 写入客观「工作者提案」并将 `M-01` 标为 `待审`。
- **对上一轮预期的核对**：由验收者独立核对（工作者自检：完整 `bash scripts/ci.sh` exit 0，`wasm-gc` `377/377`、`native` `2679/2679`、`js` `2644/2644`，`book_one` 16×600 双目标 `0/600`、`post_ledger_entry` 同账户 `5/600` native / `6/600` js（独立运行双目标 `0/600`）、异账户 `0/600`，零列门锁表 canary 零干扰、定时器/回执/EP 并发 0 死锁，21/21 冻结 v2 零 diff）。
- **本轮写下的预期与预计投入**：无（工作者不写下一圈预期，交验收者判定）。
- **偏离说明**：`scripts/escape-proof.sh src/engine 8940475b` 会将 `src/engine/` 全量 `*_test.mbt`/`*_wbtest.mbt`（含 `M-01-S1` 新增的 `TableGateLockTag` 与 `retry_backoff_wbtest.mbt`）覆盖至 `8940475b` 触发编译失败；为满足「新增黑盒压测在修复前基线真红、修复后真绿」之同一目的，本步采用将 `m01_s2_step0_concurrency_bleeding_test.mbt` 单文件覆盖至 `8940475b` 隔离 worktree 并在 `native`/`js` 双目标实跑（`8940475b` `0/3 passed, 3/3 failed` `red [test-failure]`，当前 HEAD `3/3 passed` `green`），完整输出已归档于 `evidence/cycle-2/red_green_proof.log`。
- **证据位置**：
  - 检查点提交：`e4e1d581`
  - `R-04` 退避扫描与并行重负载调优记录：`docs/new-engine-concurrency-and-oracle/evidence/cycle-2/r04_backoff_sweep.txt`
  - `8940475b` vs HEAD 双目标正反红绿证明：`docs/new-engine-concurrency-and-oracle/evidence/cycle-2/red_green_proof.log`
  - 完整 `bash scripts/ci.sh` 日志与摘要：`docs/new-engine-concurrency-and-oracle/evidence/cycle-2/ci_full.log`、`docs/new-engine-concurrency-and-oracle/evidence/cycle-2/ci_summary.txt`
  - 工作者提案：`docs/new-engine-concurrency-and-oracle/new-engine-concurrency-and-oracle-acceptance.md`（「工作者提案」段）
- **本轮用量**：无（执行环境未报告 token/费用）。
- **活动墙钟**：约 `69m`（含 `R-04` 退避参数扫描、首次 `ci.sh` 13m 捕获 `(25, 500)` CI 负载超标、与最终完整 `bash scripts/ci.sh` `24m15s`）。
- **下一步**：交验收者执行 `c=2` 干净克隆独立终验（`M-01` `待审`）。

---

## c2 · 主 agent（派发验收者）

- **模型与强度**：主 agent `Gemini Neon (XHigh)` → 派发验收者 `Gemini Neon (High)`（`Role: Verifier (Cycle 2)`）
- **结论**：核实 `M-01-S2` 工作者已留下检查点提交 `e4e1d581` 与客观「工作者提案」（将 `M-01` 标为 `待审`），无缺失项；按流程派发第 2 圈独立验收者执行 `M-01` 干净克隆里程碑终验。
- **本轮用量**：无。
- **活动墙钟**：< 1m。
- **下一步**：等待第 2 圈独立验收者完成干净克隆复验与里程碑裁决。


---

## c2 · 验收者（M-01-S2 / M-01 里程碑终验）

- **模型与强度**：验收者 `Gemini Neon (High)`
- **结论**：`接受`（在基于检查点提交 `e4e1d581` 的干净隔离克隆上独立复验通过，无阻塞实现缺陷或验证缺口；`M-01` 由 `待审` 推进为 **`已完成`**，`milestones: 0/3 -> 1/3`，风险 `R-04` 标为 **`已退休`**，`risks: 3/7 -> 4/7`，进度量 `step0_remaining_gates_and_loops(down)` 记录终点 `0` 并换量为 `M-02` 实测初值 `step1_oracle_and_diff_gaps(down): 12`，`current-milestone` 切换至 `M-02`，`cycle` 推进至 `2/11`，`next-step` 推进至 `M-02-S1`）。
- **对上一轮预期的核对**：
  - 预期 1（`M-01-S2` 新增步骤 0 并发止血验收测试在 `--target native` 与 `--target js` 均通过：`book_one` 16×600 `failed == 0`，`post_ledger_entry` 同账户与异账户均 `failed < 12`，不变量 100% 准确，canary 零列零干扰，定时器/回执并发 0 死锁）：**命中**（干净克隆完整 `ci.sh` 重负载下 `native`/`js` 双目标 `book_one` `0/600`、`post_ledger_entry` 同账户 `3/600` = `0.50% < 2%`、异账户 `0/600`、`m01_s2_03` 全通过；干净克隆独立运行双目标 `book_one` `0/600`、同账户 `0/600`、异账户 `0/600`，见 `evidence/cycle-2/verifier_clean_clone.txt`）。
  - 预期 2（完整 `bash scripts/ci.sh` 全部 0..6 阶段 exit 0，含 21/21 冻结 v2 零 diff 与 56/56 `SqlPlanOp` 双射）：**命中**（干净克隆完整 `bash scripts/ci.sh` exit `0`，耗时 `25m03s`：`wasm-gc` `377/377`、`must-not-compile.sh` 27/27 + 4 内部包、`every-bound-is-needed.py` 21/21 冻结 v2 与 56/56 双射、`native` `2679/2679`、`js` `2644/2644`，见 `evidence/cycle-2/verifier_clean_clone.txt`）。
  - 预期 3（进度量 `step0_remaining_gates_and_loops(down)` 从 `2` 归 `0`，`M-01` 达到 `已完成` 条件且 `R-04` 可退休）：**命中**（独立复验确认 `M-01` 全部验收命令与契约 1 通过、`R-04` 按预设分支调优至 `120ms/4000ms` 稳定达标并保持 `max_retries=8`）。
- **换量理由与 `M-01` 估算复核**：`M-01` 已完成，进度量 `step0_remaining_gates_and_loops(down)` 归 `0`，按规则切换至 `M-02` 进度量 `step1_oracle_and_diff_gaps(down)` 并从 `e4e1d581` 源码独立实测初值 `12`。按设计第 7 节下一次估算核对点复核：`M-01` 实测耗用 **2 圈**（0 次返工，工作者墙钟 `17m` + `69m`，验收者墙钟 `6m` + `28m`），落在原估 `2–3` 圈下沿，总估算 `C = 11` 仍合理无需调整。
- **本轮写下的预期与预计投入**：
  - 预期 1：`M-02-S1` 删除 `dispatch.mbt` 内联 `compile_policy_sql` 并统一复用 `@sql_compiler.compile_policy_expr_sql`，新增 `Not(OnlyBy)` Kleene 3VL fail-closed（含 `caller_id=None` 与参数缺失）读写双侧 PG 18 测试及 `Engine::executed_op_tag_counts()` 计数/清零测试，在 `native` 与 `js` 均通过；
  - 预期 2：静态门禁（`fmt`、`.mbti` 零漂移零分叉、`wasm-gc` 纯包、`must-not-compile.sh`、`every-bound-is-needed.py`）与新内核 4 包（含 `#69`–`#74` 回归）双目标 exit 0；
  - 预期 3：进度量 `step1_oracle_and_diff_gaps(down)` 从 `12` 实质下降至 `<= 9`。
  - 预计投入：工作者 `M-02-S1` 约 `15–25 min` + 验收者 `c=3` 约 `8–12 min`。
- **偏离说明**：无（已核对工作者 `c=2` 单文件黑盒红绿覆盖对 `scripts/escape-proof.sh` 的偏离，确认满足真红真绿目的）。
- **缺陷检索行**：无新增、复发或关闭缺陷。
- **证据位置**：
  - 验收者干净克隆终验记录：`docs/new-engine-concurrency-and-oracle/evidence/cycle-2/verifier_clean_clone.txt`
  - 验收记录：`docs/new-engine-concurrency-and-oracle/new-engine-concurrency-and-oracle-acceptance.md`
  - 核查提交：`e4e1d581`（`diff approved-d1` 仅状态头变化）
- **本轮用量**：无（执行环境未报告 token/费用）。
- **活动墙钟**：约 `28m`（含 `25m03s` 干净克隆完整 `bash scripts/ci.sh` 与独立黑/白盒双目标实跑）。
- **下一步**：主 agent 派发工作者执行 `M-02-S1`（导出 `compile_policy_expr_sql` 修复 `Not(OnlyBy)` 3VL fail-closed、删除 `dispatch.mbt` 重复策略编译并新增 `Engine::executed_op_tag_counts()`）。

---

## c3 · 主 agent（派发 M-02-S1）

- **模型与强度**：主 agent `Gemini Neon (XHigh)` → 派发工作者 `Gemini Neon (High)`（`Role: Worker (M-02-S1)`）
- **结论**：`c=2` 独立验收结论为 `接受`，`M-01` 已推进为 `已完成`、`R-04` 已退休，状态头与 `acceptance.md` 一致指向 `M-02-S1`。向工作者交底已核实源码线索并派发实现 `M-02-S1`。
- **事实交底要点（均已核实自源码与账本 `N-01`）**：
  - `src/sql_compiler/query_sql.mbt:1987-2156`：`compile_policy_expr_sql` 当前为私有函数，其中 `PolicyExpr::OnlyBy`（`L2006-2023`）在 `Some(slot)` 分支生成 `((\{slot}) IS NOT NULL AND \{qual_col} = \{slot})`、在未映射/缺失分支生成 `"FALSE"`，两者在 `NOT(OnlyBy)` 下均会翻转成 `TRUE`（fail-open）；改为纯等值 `(\{qual_col} = \{slot})` 与 `"NULL::boolean"` 可同时满足正向与取反的 Kleene 3VL fail-closed（同时请核查 `query_sql.mbt` 内调用点顶层是否已有 `IS TRUE` 或 `WHERE` 保护，以及 `src/sql_compiler/*test.mbt` 中是否有字符串快照断言）。
  - `src/engine/dispatch.mbt:5878-6025`：核实 `enforce_caller_policy_in_tx` 内联 `compile_policy_sql` 对 `OnlyBy`/`Has`/`IsLive`/`IsLiveEntity`/`Predicate` 与 `ParamBinder` 的绑定方式（参考同文件 `OutcomeSpec::Projected` 在 `dispatch.mbt:5416-5486` 复用 `@sql_compiler.compile_entity_policies_sql` 的模式），删除内联副本并统一复用 `@sql_compiler.compile_policy_expr_sql`。
  - `src/engine/types.mbt:556,704-719`：现有 `executed_op_tags_set : Map[@sql_compiler.PlanOpTag, Bool]`、`executed_op_tags()`、`reset_executed_op_tags()`；在此旁新增计数表与公开接口 `Engine::executed_op_tag_counts(self) -> ReadOnlyArray[(@sql_compiler.PlanOpTag, Int32)]`（顺序确定，如按 `@sql_compiler.all_plan_op_tags()` 规范序输出非零计数项，并与 `reset_executed_op_tags()` 同步清零）。
  - `#69`–`#74` 回归测试文件均已在树（`issue_69_70_*`、`issue_71_*`、`issue_72_*`、`issue_73_*`、`issue_74_*`、`issue_64_65_66_*`），修改完务必核实全绿并记录于 `evidence/cycle-3/`。
  - 仓规红线：严禁触碰 21 个冻结 v2 包；修改公开签名后执行 `moon info && moon fmt` 确认 native/js `.mbti` 零分叉；显式 `git add` 避免误提交 `docs/architecture/new-engine-refactor-paradigm-audit.md` 或 `docs/target-owned-sql-engine/`。
- **本轮用量**：无。
- **活动墙钟**：< 1m。
- **下一步**：等待 `M-02-S1` 工作者交付检查点提交与「工作者提案」。


---

## c3 · 工作者（M-02-S1）

- **模型与强度**：工作者 `Gemini Neon (High)`
- **结论**：完成 `M-02-S1` 全部改动（导出 `src/sql_compiler/query_sql.mbt` `compile_policy_expr_sql` 并修复 `PolicyExpr::OnlyBy` 为 Kleene 3VL 纯等值与 `NULL::boolean`、新增 `ParamBinder::bind_policy_expr_params` 并彻底删除 `src/engine/dispatch.mbt` 内联 `compile_policy_sql`、在 `src/engine/types.mbt` 实现 `Engine::executed_op_tag_counts()` 与 `reset_executed_op_tags()` 同步清零、补齐 `sql_compiler` 单元与 PG 18 读写双侧 `Not(OnlyBy)` 3VL 正反对照及 op 计数/清零测试），完成 `e4e1d581` vs HEAD 双目标红绿证明、全部静态/架构/`wasm-gc` 门禁及 4 包双目标全量回归（含 `#64`–`#74` 与 `M-01` 压测零退化），提交检查点 `29d865a6` 并在 `new-engine-concurrency-and-oracle-acceptance.md` 写入客观「工作者提案」（`M-02` 保持 `开放`）。
- **对上一轮预期的核对**：由验收者独立核对（工作者自检：`red_green_proof.log` `e4e1d581` `0/2` -> HEAD `2/2`；`static_gates.log` 全绿含 `wasm-gc` `165/165`、`MBTI_PARITY=OK`、`frozen_v2=21/21`；`four_pkg_tests.log` `native` `388/388`、`js` `388/388`、`#64`–`#74` `19/19` 双目标通过）。
- **本轮写下的预期与预计投入**：无（工作者不写下一圈预期，交验收者判定）。
- **偏离说明**：无。
- **证据位置**：
  - 检查点提交：`29d865a6`
  - 红绿正反证明日志：`docs/new-engine-concurrency-and-oracle/evidence/cycle-3/red_green_proof.log`
  - 静态与 `wasm-gc` 门禁日志：`docs/new-engine-concurrency-and-oracle/evidence/cycle-3/static_gates.log`
  - 双目标 4 包与 `#64`–`#74` 测试日志：`docs/new-engine-concurrency-and-oracle/evidence/cycle-3/four_pkg_tests.log`
  - 人口核查输出：`docs/new-engine-concurrency-and-oracle/evidence/cycle-3/population_audit.txt`
  - 工作者提案：`docs/new-engine-concurrency-and-oracle/new-engine-concurrency-and-oracle-acceptance.md`（「工作者提案」段）
- **本轮用量**：无（执行环境未报告 token/费用）。
- **活动墙钟**：约 `14m`。
- **下一步**：交验收者执行 `c=3` 干净克隆独立复验（`M-02-S1`，`M-02` 保持 `开放`）。

---

## c3 · 主 agent（派发验收者）

- **模型与强度**：主 agent `Gemini Neon (XHigh)` → 派发验收者 `Gemini Neon (High)`（`Role: Verifier (Cycle 3)`）
- **结论**：核实 `M-02-S1` 工作者已留下检查点提交 `29d865a6` 与客观「工作者提案」，无缺失项；按流程派发第 3 圈独立验收者。
- **本轮用量**：无。
- **活动墙钟**：< 1m。
- **下一步**：等待第 3 圈独立验收者完成干净克隆独立复验并落盘验收结论。


---

## c3 · 验收者（M-02-S1）

- **模型与强度**：验收者 `Gemini Neon (High)`
- **结论**：`接受`（在基于检查点提交 `29d865a6` 的干净隔离克隆上独立复验通过，无阻塞实现缺陷或验证缺口；`M-02` 保持 `开放`，进度量 `step1_oracle_and_diff_gaps(down)` 由 `12` 更新为 `9`，`cycle` 推进至 `3/11`，`next-step` 推进至 `M-02-S2`）。
- **对上一轮预期的核对**：
  - 预期 1（`dispatch.mbt` 内联 `compile_policy_sql` 已删除并统一复用 `@sql_compiler.compile_policy_expr_sql`，新增 `Not(OnlyBy)` 3VL fail-closed 读写双侧 PG 18 测试与 `executed_op_tag_counts()` 计数/清零测试在 `native` 与 `js` 均通过）：**命中**（干净克隆确认 `ZERO_INLINE_COMPILE_POLICY_SQL=OK`，`M-02-S1` 全部 4 项新增测试在 `native`/`js` 均 `4/4 passed`，且独立在 `e4e1d581` 预修基线验证 `m02_s1_policy_3vl_test.mbt` `0/2 passed, 2/2 failed` 真红、HEAD `2/2 passed` 真绿，见 `evidence/cycle-3/verifier_clean_clone.txt`）。
  - 预期 2（静态门禁 `fmt`/`.mbti` 零漂移零分叉/`wasm-gc` 纯包/`must-not-compile.sh`/`every-bound-is-needed.py` 21/21 冻结 v2 零 diff 与 56/56 `SqlPlanOp` 双射及新内核 4 包含 `#69`–`#74` 回归双目标 exit 0）：**命中**（干净克隆实测全部 exit `0`，`MBTI_PARITY=OK`，`wasm-gc` `165/165`，`native` `388/388`，`js` `388/388`，`#64`–`#74` 显式运行双目标 `26/26 passed`，`M-01` 并发压测零退化，见 `evidence/cycle-3/verifier_clean_clone.txt`）。
  - 预期 3（进度量 `step1_oracle_and_diff_gaps(down)` 从 `12` 实质下降至 `<= 9`）：**命中**（独立重算为 `9`：消除 `compile_policy_expr_sql` 3VL 修复、删除 `dispatch.mbt` 重复副本与 `executed_op_tag_counts()` 3 项，剩余参考求值器/四项全等资格化/10 种子校准/全语法生成器/路径计数断言/100 种子 CI/500 种子验收及终验 `ci.sh` 共 9 项）。
- **本轮写下的预期与预计投入**：
  - 预期 1：独立内存参考求值器（零引用被测 SQL 编译/执行代码）与四项全等故障注入正反资格化测试在 `native` 与 `js` 全绿（四类注入故障均准确拒收、还原后通过）；
  - 预期 2：10 种子 PG 18 端到端全路径校准切片在 `native` 与 `js` 全绿，且 `Engine::executed_op_tag_counts()` 实测 Mode A、Mode B、Mode C、Mode D 及读查询路径命中计数均 > 0，任何发现的 `#63` 分歧已裁定清零；
  - 预期 3：静态与架构门禁及新内核 4 包双目标测试全绿，进度量 `step1_oracle_and_diff_gaps(down)` 从 `9` 实质下降至 `<= 4`。
  - 预计投入：工作者 `M-02-S2` 约 `30–45 min` + 验收者 `c=4` 约 `10–15 min`。
- **偏离说明**：无。
- **缺陷检索行**：无新增、复发或关闭缺陷。
- **证据位置**：
  - 验收者干净克隆复验记录：`docs/new-engine-concurrency-and-oracle/evidence/cycle-3/verifier_clean_clone.txt`
  - 验收记录：`docs/new-engine-concurrency-and-oracle/new-engine-concurrency-and-oracle-acceptance.md`
  - 核查提交：`29d865a6`（`diff approved-d1` 无未授权设计变更）
- **本轮用量**：无（执行环境未报告 token/费用）。
- **活动墙钟**：约 `6m`（含 `2m49s` 干净克隆全门禁与双目标 4 包测试及独立 pre-fix 红灯验证）。
- **下一步**：主 agent 派发工作者执行 `M-02-S2`（实现与被测 SQL 路径隔离的独立内存参考求值器、四项全等故障注入资格化与 10 种子全路径切片校准）。

---

## c4 · 主 agent（派发 M-02-S2）

- **模型与强度**：主 agent `Gemini Neon (XHigh)` → 派发工作者 `Gemini Neon (High)`（`Role: Worker (M-02-S2)`）
- **结论**：`c=3` 独立验收结论为 `接受`（`29d865a6` 通过全部静态门禁、红绿对照与双目标 388/388 测试，进度量 `12 -> 9`）。核对状态头与 `acceptance.md` 一致指向 `M-02-S2`，向工作者交底源码与架构门禁线索并派发实现 `M-02-S2`。
- **事实交底要点（均已核实自源码与门禁脚本）**：
  - 物理隔离做法：将独立内存参考求值器放在 `src/engine/*_test.mbt`（黑盒测试文件，天然无法调用 `src/engine` 私有 `eval.mbt`/`fold.mbt`/`set_pushdown.mbt`/`query.mbt` 函数），且严禁调用任何 `@sql_compiler` 编译函数（仅允许读取 `@sql_compiler.PlanOpTag` 用于断言 `Engine::executed_op_tag_counts()`）；辅助类型与函数遵循项目画像用 `priv`（或同包测试跨文件共享以便 `M-02-S3` 与 `M-03-S3` 复用）。
  - 严格架构门禁红线（`scripts/every-bound-is-needed.py` 扫描 `src/engine/*.mbt` 含测试文件）：禁用 `@json.parse`、`Json::stringify`、`.stringify(`；`@text.*` 仅限白名单符号；禁用 `#skip`；严禁触碰 21 个冻结 v2 包。
  - `_Change_` 物理表结构位于 `src/sql_compiler/ddl.mbt:550-568`（`Engine::read_changes(tx_id)` 读单事务变更，非 `Secret` 非派生列 `OLD IS DISTINCT FROM NEW`）；4 种 `DispatchOutcome` 与 `EntitySpec`/`DerivedDef`/`TransitionStmt`/`MatchSpec`/`PolicyExpr`/`QuerySpec` 变体全集见 `src/ontology/pkg.generated.mbti` 与 `src/engine/pkg.generated.mbti`。
  - 5 条写执行路径触发条件（核实自 `dispatch.mbt:3175,3650` & `set_pushdown.mbt:1960`）：Mode A（`CrossTableWarSiblingCteTag`：Layer 0 `has_cross_table_war_cycle`、`>=2` 实体 `MatchConst` 无 post-layer hooks）、Mode B（`MixedFoldSetSinglePublishTag`：Layer 0 单实体含 `fold_decls`+`set_decls` 无 post-layer hooks）、Mode C（`SetBirthWithChangeTag`/`SetUpdateWithChangeTag`/`SetDeleteWithChangeTag`）、Mode D（`FoldWriteBackWithChangeTag`）、混合分段（单层同时含 Mode C 实体与 Mode D 实体）。
  - 如在 10 种子校准切片中发现参考求值器与被测路径（含既有 Mode D）分歧，按 Issue `#63` 定稿八条与 PG 18 规范独立裁定并修复出错侧，完整记录裁定依据于 `evidence/cycle-4/`。
- **本轮用量**：无。
- **活动墙钟**：< 1m。
- **下一步**：等待 `M-02-S2` 工作者交付检查点提交、故障注入资格化与 10 种子校准证据及「工作者提案」。

---

## c4 · 主 agent（答疑与局部决定 `D-10`）

- **模型与强度**：主 agent `Gemini Neon (XHigh)`
- **工作者问题**：`M-02-S2` 工作者在 10 种子切片校准中核实既有引擎对 IVM 刷新行按物理语句递增 `_version`（`IvmLookupTargetAnchor` +1、`Extremum` 非破纪录刷新 +1 且有 `m02_s21_ivm_scalar_extremum_test.mbt:2489-2514` 显式断言、`GroupAggregate` Mode C 合并 +1 vs Mode D 逐列 +K），询问独立参考裁判是否采用「未触碰精确相等 + 纯直写精确相等 + IVM 触碰单调递增 + `UpdatedVersion` 精确匹配存活触碰行最大版本」分层口径，还是修改引擎统一收口。
- **源码核实**：主 agent 亲自核读 `src/engine/m02_s21_ivm_scalar_extremum_test.mbt:2480-2530` 与 `src/engine/dispatch.mbt:1940-2000`，确证 `Extremum` 与 `LookupTargetAnchor` 的 `_version` 递增属于既有并发锁锚与契约行为，不可擅改。
- **结论与增修决定**：未触及固定约束 6 冻结项；新增局部决定 **`D-10`** 至设计文档「3. 决定登记」，批准该分层 `_version` 裁判口径，并额外收紧两条铁律：① IVM 刷新行递增须带物理上界检验而非无界 `>=`；② `OutcomeSpec::UpdatedVersion(entity)` 的存活受触碰行集合 `touched_live_ids` 必须由独立参考求值器自行推导（空集断言 `0L`，非空断言严格等于 `max(db[id]._version for id in touched_live_ids)`），严禁反推自 DB，且纳入四项全等故障注入资格化验证。已回复工作者继续完成 `M-02-S2`。
- **本轮用量**：无。
- **活动墙钟**：约 2m。
- **下一步**：等待 `M-02-S2` 工作者收口交付检查点提交与「工作者提案」。


---

## c4 · 工作者（M-02-S2）

- **模型与强度**：工作者 `Gemini Neon (High)`
- **结论**：完成 `M-02-S2` 全部交付——在黑盒测试中建成与 `src/sql_compiler` 及 `src/engine` 私有实现完全物理隔离的独立内存参考求值器（`src/engine/m02_s2_oracle_ref_test.mbt`）、四项全等定向故障注入正反资格化测试（含 `D-10` `_version` 上下界与 `#70` 幽灵版本）及 10 种子 PG 18 全路径校准切片（`src/engine/m02_s2_oracle_slice_test.mbt`），经全部静态/`wasm-gc`/架构门禁与 4 包双目标全量回归验证全绿，提交检查点 `f9ab6f9d` 并在 `new-engine-concurrency-and-oracle-acceptance.md` 写入客观「工作者提案」（`M-02` 保持 `开放`）。
- **对上一轮预期的核对**：由验收者独立核对（工作者自检：故障注入正反资格化与 10 种子切片在 `native`/`js` 均 `2/2 passed`，实测 `modeA=40, modeB=10, modeC_birth=129, modeC_upd=61, modeC_del=12, modeD=56, mixed_seg_both=9, read_sel=600, read_grp=300`；全部静态与 `wasm-gc` 门禁 exit 0；4 包全量 `native` `390/390`、`js` `390/390` 均 exit 0，21/21 冻结 v2 零 diff）。
- **向主 agent 提问与决策对齐**：就多阶段 IVM（`IvmLookupTargetAnchor`、`IvmExtremumRefresh`、`IvmLookupReverseRefresh` 及 Mode C/D `GroupAggregate`）`_version` 递增口径提问，主 agent 核实后登记 **`D-10`** 批准分层校验口径并要求增加物理操作次数上界检查、独立 `touched_live_ids` `UpdatedVersion` 校验与对应故障注入用例，均已完整落实。
- **本轮写下的预期与预计投入**：无（工作者不写下一圈预期，交验收者判定）。
- **偏离说明**：无。
- **证据位置**：
  - 检查点提交：`f9ab6f9d`
  - 静态与 `wasm-gc` 门禁日志：`docs/new-engine-concurrency-and-oracle/evidence/cycle-4/static_gates.log`
  - 隔离核查与 10 种子校准输出：`docs/new-engine-concurrency-and-oracle/evidence/cycle-4/isolation_and_calibration.txt`
  - 双目标 4 包测试日志：`docs/new-engine-concurrency-and-oracle/evidence/cycle-4/four_pkg_tests.log`
  - 工作者提案：`docs/new-engine-concurrency-and-oracle/new-engine-concurrency-and-oracle-acceptance.md`（「工作者提案」段）
- **本轮用量**：无（执行环境未报告 token/费用）。
- **活动墙钟**：约 `26m`。
- **下一步**：交验收者执行 `c=4` 干净克隆独立复验（`M-02-S2`，`M-02` 保持 `开放`）。

---

## c4 · 主 agent（派发验收者）

- **模型与强度**：主 agent `Gemini Neon (XHigh)` → 派发验收者 `Gemini Neon (High)`（`Role: Verifier (Cycle 4)`）
- **结论**：核实 `M-02-S2` 工作者已留下检查点提交 `f9ab6f9d` 与客观「工作者提案」，无缺失项；按流程派发第 4 圈独立验收者。
- **本轮用量**：无。
- **活动墙钟**：< 1m。
- **下一步**：等待第 4 圈独立验收者完成干净克隆独立复验并落盘验收结论。


---

## c4 · 验收者（M-02-S2）

- **模型与强度**：验收者 `Gemini Neon (High)`
- **结论**：`接受`（在基于检查点提交 `f9ab6f9d` 的干净隔离克隆上独立复验通过，无阻塞实现缺陷或验证缺口；`M-02` 保持 `开放`，进度量 `step1_oracle_and_diff_gaps(down)` 由 `9` 更新为 `4`，`cycle` 推进至 `4/11`，`next-step` 推进至 `M-02-S3`）。
- **对上一轮预期的核对**：
  - 预期 1（独立内存参考求值器零引用被测 SQL 编译/执行代码，四项全等故障注入正反资格化测试在 `native` 与 `js` 全绿，四类注入故障均准确拒收、还原后通过）：**命中**（`CODE_SQL_COMPILER_REFS_REF=0`，黑盒隔离，`src/ontology/pkg.generated.mbti` 全部 17 个核心语法枚举 0 缺失变体；`m02_s2_01` 在 `native`/`js` 全绿；另在干净克隆独立复现 `query_sql.mbt` 旧 `OnlyBy` 3VL fail-open 变异并运行 10 种子实库切片，`m02_s2_02` 精准击杀变异报 `[seed=1 step=19] [READ_QUERY] q_doc_join_3vl row count mismatch: expected=1 actual=2`，还原后恢复通过，见 `evidence/cycle-4/verifier_clean_clone.txt`）。
  - 预期 2（10 种子 PG 18 端到端全路径校准切片在 `native` 与 `js` 全绿，且 `Engine::executed_op_tag_counts()` 实测 Mode A/B/C/D 及读查询路径命中计数均 > 0，任何发现的 `#63` 分歧已裁定清零）：**命中**（`m02_s2_02` 在 `native` 与 `js` 均通过，双目标实测路径计数一致：`modeA=40`, `modeB=10`, `modeC_birth=129`, `modeC_upd=61`, `modeC_del=12`, `modeD=56`, `mixed_seg_both=9`, `read_sel=600`, `read_grp=300`，全部 > 0，0 引擎 `#63` 分歧，见 `evidence/cycle-4/verifier_clean_clone.txt`）。
  - 预期 3（静态与架构门禁及新内核 4 包双目标测试全绿，进度量 `step1_oracle_and_diff_gaps(down)` 从 `9` 实质下降至 `<= 4`）：**命中**（干净克隆 `f9ab6f9d` 实测 `moon fmt --check`、`moon info` 零漂移 + `MBTI_PARITY=OK (native=31, js=31)`、`moon check --deny-warn` 双目标、`wasm-gc` `165/165`、`must-not-compile.sh` 27/27 + 4 内部包、`every-bound-is-needed.py` 21/21 冻结 v2 与 56/56 双射、4 包双目标 `native` `390/390` 与 `js` `390/390` 全绿，`M-01` 压测 `book_one` `0/600`、`post_ledger_entry` 同账户 `3/600` / 异账户 `0/600`；独立重算进度量为 `4`，剩余 `M-02-S3` 全语法生成器、100 种子 CI、500 种子验收与完整 `ci.sh` 终验 4 项）。
- **设计差异核对与非阻塞备忘**：核对 `diff approved-d1` 确认新增局部决定 `D-10` 符合既有 `m02_s21` 契约与 SSI 锁锚行为，未越过固定约束 6 冻结项。另记录一条非阻塞边界备忘供 `M-02-S3` 参考：`m02_s2_oracle_ref_test.mbt:1693-1701` 的 `PolicyExpr::IsLive` 遍历全部 `subject_entities`，若 `M-02-S3` 生成多主体实体或 `TargetCol` `IsLive`，需按 `query_sql.mbt:2125-2142` 的 `fk_targets` / 单主体 Fail-Closed 语义对齐。
- **本轮写下的预期与预计投入**：
  - 预期 1：常驻 CI 100 种子随机差分测试与 500 种子里程碑验收在 `--target native` 与 `--target js` 均 0 失败，且 `Engine::executed_op_tag_counts()` 实测 Mode A/B/C(Birth/Update/Delete)/D/混合分段与读查询命中计数均 > 0，所有 `#63` 分歧 100% 裁定清零；
  - 预期 2：完整 `bash scripts/ci.sh`（0..6 全阶段，含 21/21 冻结 v2 零 diff、`wasm-gc`、`must-not-compile.sh`、`every-bound-is-needed.py`、`native` 与 `js` 全量测试及 `#69`–`#74` 回归）exit 0；
  - 预期 3：进度量 `step1_oracle_and_diff_gaps(down)` 从 `4` 归 `0`，`M-02` 达到 `已完成` 条件且风险 `R-05` 可退休。
  - 预计投入：工作者 `M-02-S3` 约 `45–65 min` + 验收者 `c=5` 约 `30–40 min`。
- **偏离说明**：无。
- **缺陷检索行**：无新增、复发或关闭缺陷。
- **证据位置**：
  - 验收者干净克隆复验记录：`docs/new-engine-concurrency-and-oracle/evidence/cycle-4/verifier_clean_clone.txt`
  - 验收记录：`docs/new-engine-concurrency-and-oracle/new-engine-concurrency-and-oracle-acceptance.md`
  - 核查提交：`f9ab6f9d`（`diff approved-d1` 含合法局部决定 `D-10`）
- **本轮用量**：无（执行环境未报告 token/费用）。
- **活动墙钟**：约 `7m`（含 `2m55s` 干净克隆全门禁 + 4 包双目标全量测试及 `49s` 定向与实库变异对抗校验）。
- **下一步**：主 agent 派发工作者执行 `M-02-S3`（全语法随机生成器、100 种子 CI + 500 种子双目标验收与完整 `bash scripts/ci.sh` 终验，完成后将 `M-02` 标为 `待审`）。

---

## c5 · 主 agent（派发 M-02-S3）

- **模型与强度**：主 agent `Gemini Neon (XHigh)` → 派发工作者 `Gemini Neon (High)`（`Role: Worker (M-02-S3)`）
- **结论**：`c=4` 独立验收结论为 `接受`（`f9ab6f9d` 隔离参考求值器、AST 17 枚举全覆盖、四项全等故障注入、10 种子全路径计数与独立实库变异击杀全部通过，进度量 `9 -> 4`）。核对状态头与 `acceptance.md` 一致指向 `M-02-S3`，派发 `M-02-S3` 工作者完成全语法随机生成器、100 种子 CI + 500 种子双目标验收与 `M-02` 完整 `bash scripts/ci.sh` 终验。
- **事实交底要点（均已核实自源码、账本 `N-03` 与 `c=4` 验收记录）**：
  - 种子数切换入口：`src/driver/pg_common.mbt:512` 已跨 `native` + `js` 导出 `@driver.get_env`；通过 `AXIOM_DIFF_SEEDS`（默认 `100`，验收设 `500`）切换种子数，严禁使用 `#skip` 或新增 FFI。
  - PG 连接与耗时优化：在单个 `@driver.with_isolated_pg_db("m02_s3_diff", max_connections=4, ...)` 内复用连接，按种子用 `DROP SCHEMA public CASCADE; CREATE SCHEMA public;` 重置表结构（勿每种子新建/销毁 DB），既保 macOS `pfstatepl` 充裕，又能将常驻 100 种子预算控制在数十秒内、500 种子控制在 ~1–2 分钟内。
  - `c=4` 非阻塞备忘：`m02_s2_oracle_ref_test.mbt:1693-1701` 的 `PolicyExpr::IsLive` 遍历全部 `subject_entities`，而 `query_sql.mbt:2125-2142` 对 `TargetCol` 按 `fk_targets` 解析且 `CallerId` 在 `subject_entities.length() != 1` 时返回 `FALSE`；若生成器生成多主体或 `TargetCol` `IsLive`，同步对齐权威语义。
  - 若 100/500 种子暴露真实引擎 `#63` 分歧（`R-05`），必须严格按 `#63` 裁定做根因修复（若改引擎生产代码需附红绿回归并核对 `.mbti`），记录精确种子与步骤编号；若改动 `src/engine/*_test.mbt` 继续严守 `every-bound-is-needed.py`（禁 `@json.parse`/`Json::stringify`/`.stringify(`、非 `priv` 测试辅助类型、21 个冻结 v2 包零改动）。
  - `M-02` 标 `待审` 前须完成 `AXIOM_DIFF_SEEDS=500` 的 `native` + `js` 双目标实跑及完整 `bash scripts/ci.sh`（耗时 ~25 分钟，设置足够超时耐心等待自然结束）；显式 `git add` 避免误提交 `docs/architecture/new-engine-refactor-paradigm-audit.md` 或 `docs/target-owned-sql-engine/`。
- **本轮用量**：无。
- **活动墙钟**：< 1m。
- **下一步**：等待 `M-02-S3` 工作者交付检查点提交、500 种子双目标与 `ci.sh` 证据及「工作者提案」（将 `M-02` 标为 `待审`）。

---

## c5 · 工作者（M-02-S3）

- **模型与强度**：工作者 `Gemini Neon (High)`
- **结论**：完成 `M-02-S3` 全语法确定性随机 Schema/规则/操作/读查询生成器与路径计数断言（`src/engine/m02_s3_random_diff_oracle_test.mbt`，默认 100 种子常驻 CI、`AXIOM_DIFF_SEEDS=500` 里程碑验收，单隔离 PG 库复用连接），在 100/500 种子实跑中真实捕获并按 `#63`/PG 18 规范根因修复 3 项被测生产引擎缺陷（① `compile_entity_policies_sql` `PolicyMode::CountOnly` 行策略绕过及 `compile_read_query`/`dispatch.mbt` 未引用参数槽 `08P01`；② `set_pushdown.mbt:expr_safe_for_set_ivm` 漏递归 `SameRowScalar` 传递 `Lookup` 依赖报 `42703`；③ `set_pushdown.mbt:compute_fold_entity_scopes` 遗漏 `deletes_row` 导致 Mode D 删除增量静默错算）及 3 项参考求值器口径对齐（含 `c=4` 验收备忘 `PolicyExpr::IsLive`），完成 `f9ab6f9d` vs HEAD 红绿证明、500 种子双目标验收（`native` `85.60s`、`js` `79.68s`，`13328` 步全路径计数完全一致、0 失败）及完整 `bash scripts/ci.sh`（0..6 全阶段 exit 0，`24m17s`），提交检查点 `3a6925ff`，在 `new-engine-concurrency-and-oracle-acceptance.md` 写入客观「工作者提案」并将 `M-02` 标为 **`待审`**。
- **对上一轮预期的核对**：由验收者独立核对（工作者自检：500 种子双目标全绿、`modeA=389`/`modeB=500`/`modeC_birth=4852`/`modeC_upd=2766`/`modeC_del=1323`/`modeD=6000`/`mixed_seg_both=660`/`read_sel=11754`/`read_grp=4886` 全部 > 0；完整 `bash scripts/ci.sh` exit 0，`wasm-gc` `379/379`、`native` `2688/2688`、`js` `2653/2653`、21/21 冻结 v2 零 diff；`#64`–`#74` 双目标 `28/28` 全绿；`CODE_SQL_COMPILER_REFS_REF=0`、`CODE_SQL_COMPILER_NON_TAG_S3=0`、`SKIP_CNT=0`）。
- **本轮写下的预期与预计投入**：无（工作者不写下一圈预期，交验收者判定）。
- **偏离说明**：无。
- **证据位置**：
  - 检查点提交：`3a6925ff`
  - 500 种子双目标验收日志：`docs/new-engine-concurrency-and-oracle/evidence/cycle-5/diff_500_seeds_native_js.log`
  - `R-05` 6 项分歧全查裁定记录：`docs/new-engine-concurrency-and-oracle/evidence/cycle-5/r05_adjudication.md`
  - `R-05` 生产引擎修复红绿证明：`docs/new-engine-concurrency-and-oracle/evidence/cycle-5/r05_engine_fixes_red_green.log`
  - 隔离审计、静态门禁与 `#64`–`#74` 回归日志：`docs/new-engine-concurrency-and-oracle/evidence/cycle-5/isolation_and_regressions.txt`
  - 完整 `bash scripts/ci.sh` 日志与摘要：`docs/new-engine-concurrency-and-oracle/evidence/cycle-5/ci_full.log`、`docs/new-engine-concurrency-and-oracle/evidence/cycle-5/ci_summary.txt`
  - 工作者提案：`docs/new-engine-concurrency-and-oracle/new-engine-concurrency-and-oracle-acceptance.md`（「工作者提案」段）
- **本轮用量**：无（执行环境未报告 token/费用）。
- **活动墙钟**：约 `56m`（含 `24m17s` 完整 `bash scripts/ci.sh`、`2m45s` 500 种子双目标实跑与 3 项生产引擎缺陷定位修复）。
- **下一步**：交验收者执行 `c=5` 干净克隆独立终验（`M-02` `待审`）。

---

## c5 · 主 agent（派发验收者）

- **模型与强度**：主 agent `Gemini Neon (XHigh)` → 派发验收者 `Gemini Neon (High)`（`Role: Verifier (Cycle 5)`）
- **结论**：核实 `M-02-S3` 工作者已留下检查点提交 `3a6925ff` 与客观「工作者提案」（将 `M-02` 标为 `待审`），无缺失项；按流程派发第 5 圈独立验收者执行 `M-02` 干净克隆里程碑终验（含 500 种子双目标验收、3 项 `R-05` 引擎修复核查与完整 `bash scripts/ci.sh`）。
- **本轮用量**：无。
- **活动墙钟**：< 1m。
- **下一步**：等待第 5 圈独立验收者完成干净克隆复验与 `M-02` 里程碑裁决。


---

## c5 · 验收者（M-02-S3 / M-02 里程碑终验）

- **模型与强度**：验收者 `Gemini Neon (High)`
- **结论**：`接受`（在基于检查点提交 `3a6925ff` 的干净隔离克隆上独立复验通过，无阻塞实现缺陷或验证缺口；`M-02` 由 `待审` 推进为 **`已完成`**，`milestones: 1/3 -> 2/3`；风险 `R-05` 标为 **`已退休`**，`risks: 4/7 -> 5/7`；进度量 `step1_oracle_and_diff_gaps(down)` 记录终点 `0` 并换量为 `M-03` 实测初值 `step2_concurrency_milestones_remaining(down): 10`；`current-milestone` 切换至 `M-03`，`cycle` 推进至 `5/11`，`next-step` 推进至 `M-03-S1`）。
- **对上一轮预期的核对**：
  - 预期 1（常驻 CI 100 种子随机差分测试与 500 种子里程碑验收在 `--target native` 与 `--target js` 均 0 失败，`Engine::executed_op_tag_counts()` 实测 Mode A/B/C(Birth/Update/Delete)/D/混合分段与读查询命中计数均 > 0，所有 `#63` 分歧 100% 裁定清零）：**命中**（干净克隆独立实跑 `AXIOM_DIFF_SEEDS=500` 在 `native` `1m26.74s` 与 `js` `1m19.18s` 均 `2/2 passed`，13,328 步 16 项路径/场景计数双目标 100% 一致且全部 > 0；常驻 100 种子在 `ci.sh` 中双目标 `seeds=100 steps=2666` 全绿；3 项 `R-05` 生产引擎缺陷修复在干净克隆逐项变异还原均被精准击杀 exit `2`，6 项分歧 C 类全查裁定复核均成立，见 `evidence/cycle-5/verifier_clean_clone.txt`）。
  - 预期 2（完整 `bash scripts/ci.sh` 0..6 全阶段 exit 0，含 21/21 冻结 v2 零 diff、`wasm-gc`、`must-not-compile.sh`、`every-bound-is-needed.py`、`native` 与 `js` 全量测试及 `#69`–`#74` 回归）：**命中**（干净克隆完整 `bash scripts/ci.sh` exit `0`，耗时 `24m52.14s`：`wasm-gc` `379/379`、`every-bound-is-needed.py` `frozen_v2=21/21` 与 `sql_plan_op_bijection=active(OK)`、`native` `2688/2688`、`js` `2653/2653`、`M-01` 压测 `book_one` `0/600` / `post_ledger_entry` 同账户 `4/600` = `0.67% < 2%` / 异账户 `0/600`、`#64`–`#74` 全绿，见 `evidence/cycle-5/verifier_clean_clone.txt`）。
  - 预期 3（进度量 `step1_oracle_and_diff_gaps(down)` 从 `4` 归 `0`，`M-02` 达到 `已完成` 条件且风险 `R-05` 可退休）：**命中**（独立复验确认 `M-02` 全部验收命令与契约 2 通过、`R-05` 捕获并清零 3 项深水生产引擎缺陷，满足退休条件）。
- **换量理由与 `M-02` 估算复核**：`M-02` 已完成，进度量 `step1_oracle_and_diff_gaps(down)` 归 `0`，按规则切换至 `M-03` 进度量 `step2_concurrency_milestones_remaining(down)` 并从 `3a6925ff` 源码独立实测初值 `10`（`src/plan/` 尚无 `conflict_group_id`/`group_gate_mode`/`unified_prelocks`）。估算复核：`M-01` 用 2 圈、`M-02` 用 3 圈（均 0 返工，合计 5 圈），剩余 `M-03` 预计 4–5 圈，总估算 `C = 11` 仍有 1–2 圈余量，无需调整。
- **本轮写下的预期与预计投入**：
  - 预期 1：`M-03-S1` 在 `src/plan` 完整实现 `D-06` / `D-07` / `D-08` 静态冲突组、两级门锁、统一 `G_tbl` 预锁规划与两层 Fail-Closed D.1–D.7 白名单 + 第二层 2-环/3-环 $G_{\text{SDG}}$ 危险环收紧，新增正反白名单与边界测试（含 `N-04`、`_Gate_Erasure_` 覆检、`Lookup` 边精化与 2/3-环 SDG）在 `wasm-gc`、`native` 与 `js` 全绿；
  - 预期 2：输出三条竖切 `listing()` 并发归类报告与 `src/plan` 全部发生变更的既有隔离级/SCC 断言的逐条 C 类裁定清单，静态门禁（含 `.mbti` 零分叉、`must-not-compile.sh`、`every-bound-is-needed.py` 21/21 冻结 v2 零 diff）与新内核 4 包双目标全绿；
  - 预期 3：进度量 `step2_concurrency_milestones_remaining(down)` 从 `10` 实质下降至 `<= 5`。
  - 预计投入：工作者 `M-03-S1` 约 `30–45 min` + 验收者 `c=6` 约 `10–15 min`。
- **偏离说明**：无。
- **缺陷检索行**（`M-02-S3` 随机差分于实测期内捕获并已在本步根因修复闭合的 3 项既有生产引擎缺陷，非本圈阻塞项）：
  - `PolicyMode::CountOnly 绕过行级策略与未引用参数槽 08P01 | Axiom Q8/Q9 & REQ-04 | 多副本漂移·sql_compiler/engine | 实体同时声明 Allow + CountOnly(AllowAll) 或 Allow(AllowAll) 时行查询/Projected 未隔离 CountOnly 且槽分配与 SQL 发出不同步 | R-05-1（已闭合） | 3a6925ff, evidence/cycle-5/r05_adjudication.md`
  - `Mode C expr_safe_for_set_ivm 漏检 SameRowScalar 传递 Lookup 依赖报 42703 | Issue #63 Rule 5 & REQ-04 | 手工注册表遗漏·engine | SameRowScalar 间接依赖 Lookup 被 GroupAggregate/KP 聚合且未写 pointer_fk 时内联 CTE 引用不存在的 u.<lookup_col> | R-05-2（已闭合） | 3a6925ff, evidence/cycle-5/r05_adjudication.md`
  - `Mode D compute_fold_entity_scopes 遗漏 deletes_row 导致删除增量静默错算 | Issue #63 Rule 5 & REQ-04 | 多副本漂移·engine | Mode D 删除含 Lookup->SameRowScalar->GroupAggregate 链路的行时 scope_written_cols 缺被删表列致 Lookup 目标未载入 s0 | R-05-3（已闭合） | 3a6925ff, evidence/cycle-5/r05_adjudication.md`
- **证据位置**：
  - 验收者干净克隆终验记录：`docs/new-engine-concurrency-and-oracle/evidence/cycle-5/verifier_clean_clone.txt`
  - 验收记录：`docs/new-engine-concurrency-and-oracle/new-engine-concurrency-and-oracle-acceptance.md`
  - 核查提交：`3a6925ff`（`diff approved-d1` 无未授权设计变更）
- **本轮用量**：无（执行环境未报告 token/费用）。
- **活动墙钟**：约 `31m`（含 `2m46s` 干净克隆 500 种子双目标验收、`57s` 3 项引擎修复变异击杀检验与 `24m52s` 干净克隆完整 `bash scripts/ci.sh`）。
- **下一步**：主 agent 派发工作者执行 `M-03-S1`（`src/plan` 完整冲突图、两级门锁/统一 `G_tbl` 预锁规划、两层 Fail-Closed D.1–D.7 白名单与第二层 SDG 危险环收紧及 `src/plan` C 类断言裁定）。

---

## c6 · 主 agent（派发 M-03-S1）

- **模型与强度**：主 agent `Gemini Neon (XHigh)` → 派发工作者 `Gemini Neon (High)`（`Role: Worker (M-03-S1)`）
- **结论**：`c=5` 独立终验结论为 `接受`，`M-02` 已推进至 `已完成`、`R-05` 已退休，进度量已切换至 `step2_concurrency_milestones_remaining(down): 10`，状态头与 `acceptance.md` 一致指向 `M-03-S1`。新增局部决定 `D-11`（`M-03-S1` 到 `M-03-S2` 的 3 行防裸奔过渡护栏），交底源码与边界线索并派发 `M-03-S1` 工作者。
- **事实交底要点（均已核实自源码、账本 `N-04` 与 `evidence/d0/*`）**：
  - 核心规划文件：`src/plan/analysis.mbt`（`build_table_write_graph` `L522-656` 含 `Lookup` `L593-601`、`compute_required_scc_gates` `L767-807`、`compute_required_erasure_gates` `L814-836`、`derive_isolation_levels` `L987-1370`）、`src/plan/types.mbt`（`CompiledInteractionPlan` `L175-184`、`TableWriteGraphPlan` `L141`、`listing()` `L632-655`）、`src/plan/compile.mbt`（`L3031-3330` 构造交互与 timer 计划）。
  - 账本注意事项 `N-04`：`build_table_write_graph` 对 `GroupAggregate`/`Extremum` 添加 `source_entity -> host_ent` 边（导致 `ord(child) < ord(anchor)`），构造 `PreLockSet(I)` 时必须静态验证受锚覆盖的非锚子表绝不因 `CallerStaticEntityColTargets` 被排在锚行之前预锁（否则降级 `GroupExclusive` 或 Fail-Closed 留 `Serializable`）。
  - 局部决定 `D-11`（防 `M-03-S1` 到 `M-03-S2` 跨步并发裸奔）：`M-03-S1` 在 `CompiledInteractionPlan` 正式输出新规划字段（含真实 `isolation`、`conflict_group_id`、`group_gate_mode`、`unified_prelocks` 及是否依赖步骤 2 运行期协议的标记），同时在 `src/engine/dispatch.mbt:4082` 保留 3 行临时过渡护栏（待 `M-03-S2` 接通运行期协议后彻底移除），防止 `post_ledger_entry` 等新放宽为 `ReadCommitted` 的交互在 `M-03-S1` 尚未接预锁时裸奔导致 `m01_s2_02` 并发测试错算。
  - C 类逐条裁定要求：基线 `src/plan/*test.mbt` 与 `src/engine/*test.mbt`（如 `booking_vertical_slice_test.mbt:1798-1806`、`plan_test.mbt`、`hardening_a01_a06_test.mbt`、`phase3_r2_a01_a05_b01_b02_test.mbt` 等）共有 88 处 `IsolationLevel::Serializable` / `required_scc_gates` 断言；每一处发生变更的断言必须在 `evidence/cycle-6/c_class_assertion_adjudication.md` 逐条记录原断言、变更后断言、对应的 D.1–D.7 条款及裁定依据，并留存三条既有竖切（预约、付款、注销）的 `CompiledPlan::listing()` 完整并发归类报告至 `evidence/cycle-6/vertical_slices_listing.txt`。
  - 架构门禁提醒：`src/plan` 必须持续通过 `--target wasm-gc`；修改公开类型后运行 `moon info && moon fmt` 确认 native/js `.mbti` 零分叉；严禁引入新公开泛型 bound 而不更新 `scripts/must-not-compile/`；严禁触碰 21 个冻结 v2 包与未跟踪草稿 `docs/architecture/new-engine-refactor-paradigm-audit.md`。
- **本轮用量**：无。
- **活动墙钟**：约 2m。
- **下一步**：等待 `M-03-S1` 工作者交付检查点提交、三条竖切归类报告、C 类裁定清单与「工作者提案」。


---

## c6 · 工作者（M-03-S1）

- **模型与强度**：工作者 `Gemini Neon (High)`
- **结论**：完成 `M-03-S1` 全部改动（`src/plan/concurrency_plan.mbt` 完整实现 `D-06` `WW ∪ RW ∪ WR` 冲突图、`_Gate_Erasure_` 机械覆检、异步钩子与精确 `GateDecl` 读列归属、`D-06.5` `Lookup` 写图边精化、`D-07` 组级 3 条件 `NoGate` vs `Shared`/`Exclusive` 与合并 Step 1c 的 `G_tbl` 全序排他 `UnifiedPrelockSpec`、`N-04` 非锚子表序校验与单行 0 额外预锁保护、`D-08` 两层 Fail-Closed D.1–D.7 白名单与第二层 $G_{\text{SDG}}(C_k)$ 2-环/3-环/自 `rw` 危险环过滤；`src/engine/dispatch.mbt` 接入 `D-11` 3 行临时防裸奔护栏；新增 `m03_s1_concurrency_plan_test.mbt`、`m03_s1_erasure_wbtest.mbt` 与 `m03_s1_vertical_slices_listing_test.mbt`；对 88 处基线断言完成 C 类全查逐条裁定并同步更新 29 处合法放宽断言，59 处维持原断言不变直接通过），全部静态/`wasm-gc`/架构门禁及双目标 4 包全量测试全绿，提交检查点 `c01d4570` 并在 `new-engine-concurrency-and-oracle-acceptance.md` 写入客观「工作者提案」（`M-03` 保持 **`开放`**）。
- **对上一轮预期的核对**：由验收者独立核对（工作者自检：`static_gates.log` 全绿含 `MBTI_PARITY=OK`、`wasm-gc` `174/174`、`must-not-compile.sh` 27/27 + 4 internal、`every-bound-is-needed.py` `frozen_v2=21/21` 与 `sql_plan_op_bijection=active(OK)`；`four_pkg_tests.log` `native` `402/402`、`js` `402/402`、`book_one` `0/600`、`post_ledger_entry` hot `6/600` native / `4/600` js、distinct `0/600`、`M02-S3` 100 种子 `2666` 步全通过；三条竖切 17/30 `ReadCommitted`、13/30 `Serializable`）。
- **本轮写下的预期与预计投入**：无（工作者不写下一圈预期，交验收者判定）。
- **偏离说明**：无。
- **证据位置**：
  - 检查点提交：`c01d4570`
  - 静态与 `wasm-gc` 门禁日志：`docs/new-engine-concurrency-and-oracle/evidence/cycle-6/static_gates.log`
  - 双目标 4 包测试日志：`docs/new-engine-concurrency-and-oracle/evidence/cycle-6/four_pkg_tests.log`
  - 三条竖切 `listing()` 并发归类报告：`docs/new-engine-concurrency-and-oracle/evidence/cycle-6/vertical_slices_listing.txt`
  - 88 处基线断言 C 类逐条裁定清单：`docs/new-engine-concurrency-and-oracle/evidence/cycle-6/c_class_assertion_adjudication.md`
  - 工作者提案：`docs/new-engine-concurrency-and-oracle/new-engine-concurrency-and-oracle-acceptance.md`（「工作者提案」段）
- **本轮用量**：无（执行环境未报告 token/费用）。
- **活动墙钟**：约 `29m`。
- **下一步**：交验收者执行 `c=6` 干净克隆独立复验（`M-03-S1`，`M-03` 保持 `开放`）。

---

## c6 · 主 agent（派发验收者）

- **模型与强度**：主 agent `Gemini Neon (XHigh)` → 派发验收者 `Gemini Neon (High)`（`Role: Verifier (Cycle 6)`）
- **结论**：核实 `M-03-S1` 工作者已留下检查点提交 `c01d4570`、三条竖切归类报告、C 类 88 处断言全查裁定表与客观「工作者提案」，无缺失项；按流程派发第 6 圈独立验收者。
- **本轮用量**：无。
- **活动墙钟**：< 1m。
- **下一步**：等待第 6 圈独立验收者完成干净克隆复验与 C 类裁定逐条核查并落盘结论。


---

## c6 · 验收者（M-03-S1）

- **模型与强度**：验收者 `Gemini Neon (High)`
- **结论**：`不接受`（在基于检查点提交 `c01d4570` 的干净隔离克隆上独立复验：全部静态/`wasm-gc`/架构门禁与 4 包双目标 402/402 测试全绿、三条竖切归类与 32 处 C 类裁定断言核验成立，但独立对抗探针复现 **2 项阻塞实现缺陷** `DEF-M03-S1-01` 与 `DEF-M03-S1-02`，里程碑 `M-03` 保持 `开放`，风险 `R-06`/`R-07` 保持 `开放`，进度量 `step2_concurrency_milestones_remaining(down)` 由 `10` 更新为 `7`，`cycle` 推进至 `6/11`，`next-step` 保持 `M-03-S1` 局部返工；属首次验收正常局部反馈，不提请复评）。
- **对上一轮预期的核对**：
  - 预期 1（`src/plan` 完整实现 `D-06`/`D-07`/`D-08` 静态冲突组、两级门锁、统一 `G_tbl` 预锁规划与两层 Fail-Closed D.1–D.7 白名单 + 第二层 2/3-环 SDG 危险环收紧，新增正反边界测试在 `wasm-gc`/`native`/`js` 全绿）：**未命中**（既有 7 项测试在三目标全绿且 `D-06`/Layer-2 SDG 核验成立，但干净克隆独立对抗探针在 `src/plan/concurrency_plan.mbt` Layer-1 复现 2 项阻塞缺陷：`DEF-M03-S1-01` 实体级 `prelock_sources.contains` 导致可变 `Lookup` `pointer_fk` 更新 / 根锚 `MatchKeyOrBorn+Lookup` / 根锚 `MatchBorn` 向下 `CausePkScalar` 级联与反向 `Lookup` Fail-Open 漏锁目标行；`DEF-M03-S1-02` `NoGate` 交互携带 `escalate_on_missing=true` 矛盾契约，见 `evidence/cycle-6/verifier_clean_clone.txt` 第 3 节）。
  - 预期 2（输出三条竖切 `listing()` 并发归类报告与 `src/plan` 全部变更既有断言的逐条 C 类裁定清单，静态门禁与新内核 4 包双目标全绿）：**命中**（干净克隆 `c01d4570` 实测 `moon fmt --check`、`MBTI_PARITY=OK (native=31, js=31)`、`wasm-gc` `174/174`、`must-not-compile.sh`、`every-bound-is-needed.py` 21/21 冻结 v2 零 diff + 56/56 双射、`native` `402/402`、`js` `402/402` 全部 exit `0`；三条竖切归类与 9 文件 32 处变更断言均经 `git show c01d4570` 逐条核实合法，仅 `c_class_assertion_adjudication.md` 顶行汇总数字需顺手对齐为 `32 处（29 行）`）。
  - 预期 3（进度量 `step2_concurrency_milestones_remaining(down)` 从 `10` 实质下降至 `<= 5`）：**未命中**（独立重算为 `7`：`D-06` 冲突图/擦除覆检、`D-06.5` Lookup 边精化、三条竖切归类与 C 类裁定 3 项已闭合，但 `D-07` 与 `D-08` Layer-1 因 2 项阻塞缺陷各留 1 项待闭合，叠加 `M-03-S2..S4` 5 项共 `7`）。
- **设计差异核对**：`diff approved-d1` 除 `c=1..5` 已批准改动外仅新增 `D-11`（`src/engine/dispatch.mbt:4074-4086` 3 行跨步防裸奔过渡护栏），未越过固定约束 6 冻结项。
- **本轮写下的预期与预计投入**：
  - 预期 1：干净克隆上 4 类 `DEF-M03-S1-01` 对抗探针（可变 `Lookup` 更新、`MatchKeyOrBorn+Lookup`、`MatchBorn` 向下级联、`MatchBorn` 反向 `Lookup`）与 `DEF-M03-S1-02`（`NoGate ==> !escalate_on_missing`）全部通过，零 Fail-Open 或矛盾契约；
  - 预期 2：全部静态/`wasm-gc`/架构门禁与新内核 4 包双目标测试全绿，已锁定的三条竖切归类与 32 处 C 类裁定断言零退化；
  - 预期 3：进度量 `step2_concurrency_milestones_remaining(down)` 从 `7` 降至 `5`，`M-03-S1` 获判 `接受` 并推进至 `M-03-S2`。
  - 预计投入：工作者局部返工约 `10–15 min` + 验收者 `c=7` 局部续验约 `6–10 min`。
- **偏离说明**：无。
- **缺陷检索行**：
  - `Layer-1 实体级 prelock_sources.contains 漏锁 Lookup/向下级联目标行 Fail-Open | D-08.3/D-08.6 & REQ-07/REQ-08 | 状态模型缺维度·plan | 动作修改可变 Lookup pointer_fk、根锚 MatchKeyOrBorn+Lookup 或根锚 MatchBorn 向下级联/反向 Lookup 且 caller_policy 预锁同实体无关行时假通过 Shared | DEF-M03-S1-01（阻塞） | evidence/cycle-6/verifier_clean_clone.txt`
  - `GroupGateMode::NoGate 交互携带 escalate_on_missing=true 矛盾计划契约 | D-07.3 & REQ-07 | 状态模型缺维度·plan | 单锚树免组锁组 gate_id=None 时 add_prelock 仍遗留 escalate_on_missing=true | DEF-M03-S1-02（阻塞） | evidence/cycle-6/verifier_clean_clone.txt`
- **证据位置**：
  - 验收者干净克隆复验与对抗探针记录：`docs/new-engine-concurrency-and-oracle/evidence/cycle-6/verifier_clean_clone.txt`
  - 验收记录（含阻塞缺陷卡片与已锁定保留范围）：`docs/new-engine-concurrency-and-oracle/new-engine-concurrency-and-oracle-acceptance.md`
  - 核查提交：`c01d4570`（`CLEAN_WORKTREE_REMOVED=OK`）
- **本轮用量**：无（执行环境未报告 token/费用）。
- **活动墙钟**：约 `11m`（含干净克隆静态/`wasm-gc`/架构门禁 `12s`、4 包双目标全量测试 `2m42s` 及 4 项独立对抗探针复现）。
- **下一步**：主 agent 续用同一步工作者按 `new-engine-concurrency-and-oracle-acceptance.md` 未闭合缺陷（`DEF-M03-S1-01`、`DEF-M03-S1-02`）做局部返工（保持已锁定通过条目不动）。

---

## c7 · 主 agent（续用 M-03-S1 工作者局部返工）

- **模型与强度**：主 agent `Gemini Neon (XHigh)` → 续用既有工作者 `Gemini Neon (High)`（`9c560b1a-c8dc-4c6b-a267-8a497f201e7d`，`Role: Worker (M-03-S1)`，第 1 次续用）
- **结论**：`c=6` 独立验收结论为 `不接受`（首次验收正常局部质量反馈，不触发运行期复评）。自动化门禁、三条竖切归类与 32 处 C 类裁定断言均已锁定通过；2 项阻塞实现缺陷（`DEF-M03-S1-01` 与 `DEF-M03-S1-02`，均在 `src/plan/concurrency_plan.mbt` Layer-1）已转述给原 `M-03-S1` 工作者做局部返工与同类普查，保留已锁定通过项不变。
- **本轮用量**：无。
- **活动墙钟**：< 1m。
- **下一步**：等待 `M-03-S1` 工作者完成局部返工检查点提交与「工作者提案」，随后派发 `c=7` 局部续验。


---

## c7 · 工作者（M-03-S1 局部返工）

- **模型与强度**：工作者 `Gemini Neon (High)`（续用 `M-03-S1` 工作者）
- **结论**：完成 `M-03-S1` 局部返工并闭合 `c=6` 验收发现的 2 项阻塞缺陷（`DEF-M03-S1-01` 与 `DEF-M03-S1-02`），提交新检查点 `12cdd1b7`（仅改动 `src/plan/concurrency_plan.mbt` 与 `src/plan/m03_s1_concurrency_plan_test.mbt`），保留全部已锁定条目不变（三条竖切并发归类、32 处 C 类裁定断言、`D-06`/Layer-2 SDG、`D-11` 过渡护栏与 21/21 冻结 v2 包零 diff），同步对齐 `evidence/cycle-6/c_class_assertion_adjudication.md` 顶行汇总文字为 `32 处（29 行）`，并在 `new-engine-concurrency-and-oracle-acceptance.md` 写入客观「工作者提案」（`M-03` 保持 **`开放`**）。
- **改动与同类普查要点**：
  - `DEF-M03-S1-01`：彻底移除 `src/plan/concurrency_plan.mbt` Layer-1 全部 8 处实体级 `prelock_sources.contains(...)` 调用点，引入动作级 `action_locked_roots`、`root_pure_born_ents`、`resolved_action_lookup_fwd` 及 `extract_static_patch_col_exprs` / `resolve_mutable_lookup_updates`，覆盖非出生可变 `Lookup` `pointer_fk` 更新（含动态表达式 Fail-Closed）、根锚 `MatchKeyOrBorn` 的 `on_born` + `on_existing` `Lookup` 解析、根锚 `MatchBorn` 与多动作交互的向下 `CausePkScalar` 级联 / 反向 `Lookup` / `MatchUpFk` / `GroupAggregate`/`Extremum` / `D.4` 可删除外键行级校验。
  - `DEF-M03-S1-02`：`GroupGateMode::NoGate` 路径清零所有 `UnifiedPrelockSpec.escalate_on_missing`，并在 `derive_concurrency_and_isolation_plan` 返回前增加全量静态不变量守卫（双向校核 `NoGate` / `gate_id` / `escalate_on_missing`）。
  - 新增 `m03_s1_08`（4 类探针 + 多动作 + 正反对照）与 `m03_s1_09`（`NoGate ==> !escalate_on_missing`），完成 `c01d4570` 先红后绿证明。
- **对上一轮预期的核对**：由 `c=7` 验收者独立核对（工作者自检：`red_green_proof.log` `c01d4570` 2/2 真红 -> `12cdd1b7` 2/2 真绿；`static_gates.log` 全绿含 `MBTI_PARITY=OK (native=31, js=31)`、`wasm-gc` `176/176`、`must-not-compile.sh`、`every-bound-is-needed.py` 21/21 冻结 v2 零 diff；`four_pkg_tests.log` `native` `404/404`、`js` `404/404` 全部 exit `0`）。
- **本轮写下的预期与预计投入**：无（工作者不写下一圈预期，交验收者判定）。
- **偏离说明**：无。
- **证据位置**：
  - 检查点提交：`12cdd1b7`
  - 先红后绿回归证明：`docs/new-engine-concurrency-and-oracle/evidence/cycle-7/red_green_proof.log`
  - 静态与 `wasm-gc` 门禁日志：`docs/new-engine-concurrency-and-oracle/evidence/cycle-7/static_gates.log`
  - 双目标 4 包测试日志：`docs/new-engine-concurrency-and-oracle/evidence/cycle-7/four_pkg_tests.log`
  - 工作者提案：`docs/new-engine-concurrency-and-oracle/new-engine-concurrency-and-oracle-acceptance.md`（「工作者提案」段）
- **本轮用量**：无（执行环境未报告 token/费用）。
- **活动墙钟**：约 `14m`。
- **下一步**：交验收者执行 `c=7` 干净克隆局部续验（`M-03-S1`，`M-03` 保持 `开放`）。

---

## c7 · 主 agent（派发验收者）

- **模型与强度**：主 agent `Gemini Neon (XHigh)` → 派发验收者 `Gemini Neon (High)`（`Role: Verifier (Cycle 7)`）
- **结论**：核实 `M-03-S1` 局部返工工作者已留下检查点提交 `12cdd1b7`（仅 2 个文件）与客观「工作者提案」（含先红后绿证据与同类普查清单），无缺失项；按流程新起第 7 圈独立验收者执行局部续验。
- **本轮用量**：无。
- **活动墙钟**：< 1m。
- **下一步**：等待第 7 圈独立验收者完成干净克隆局部续验并落盘裁决。


---

## c7 · 验收者（M-03-S1 局部续验）

- **模型与强度**：验收者 `Gemini Neon (High)`
- **结论**：`接受`（在基于检查点提交 `12cdd1b7` 的干净隔离克隆上独立续验通过：`c=6` 阻塞实现缺陷 `DEF-M03-S1-01` 与 `DEF-M03-S1-02` 均已 100% 闭合且独立验证 `c01d4570` 先红后绿成立，全部静态/`wasm-gc`/架构门禁与新内核 4 包双目标 `404/404` 测试全绿，已锁定的三条竖切归类与 32 处 C 类裁定断言零退化；另经独立实库探针查实 1 项跨层 Mode C 局部可变 `Lookup` 过锁隐患 `H-M03-S2-01` 并明确移交为 `M-03-S2` 必达完成条件与 PG 18 回归；里程碑 `M-03` 保持 `开放`，风险 `R-06`/`R-07` 保持 `开放`，进度量 `step2_concurrency_milestones_remaining(down)` 由 `7` 更新为 `5`，`cycle` 推进至 `7/11`，`next-step` 推进至 `M-03-S2`）。
- **对上一轮预期的核对**：
  - 预期 1（干净克隆上 4 类 `DEF-M03-S1-01` 对抗探针与 `DEF-M03-S1-02` `NoGate ==> !escalate_on_missing` 全部通过，零 Fail-Open 或矛盾契约）：**命中**（干净克隆 `12cdd1b7` 核实 `PRELOCK_CONTAINS_CODE=0`，`m03_s1_08` 与 `m03_s1_09` 在 `wasm-gc`/`native`/`js` 全部通过；且在临时 `c01d4570` 隔离工作树独立复跑 `m03_s1_08` 与 `m03_s1_09` 均以 `exit=2` 真红失败，证实先红后绿成立，见 `evidence/cycle-7/verifier_clean_clone.txt`）。
  - 预期 2（全部静态/`wasm-gc`/架构门禁与新内核 4 包双目标测试全绿，已锁定的三条竖切归类与 32 处 C 类裁定断言零退化）：**命中**（干净克隆 `12cdd1b7` 实测 `moon fmt --check`、`MBTI_PARITY=OK (native=31, js=31)`、`moon check --deny-warn` 双目标、`wasm-gc` `176/176`、`must-not-compile.sh` 27/27 + 4 内部包、`every-bound-is-needed.py` 21/21 冻结 v2 零 diff + 56/56 双射、`SKIP_CNT=0`、`native` `404/404`、`js` `404/404` 全部 exit `0`，三条竖切归类与 `c=6` 逐行一致，`c_class_assertion_adjudication.md` 顶行统计已对齐为 `32 处（29 行）`，见 `evidence/cycle-7/verifier_clean_clone.txt`）。
  - 预期 3（进度量 `step2_concurrency_milestones_remaining(down)` 从 `7` 降至 `5`，`M-03-S1` 获判 `接受` 并推进至 `M-03-S2`）：**命中**（独立重算进度量为 `5`：`M-03-S1` 规划层 5 项全闭合，剩余 `M-03-S2` 2 项、`M-03-S3` 2 项、`M-03-S4` 1 项）。
- **设计差异核对与跨步移交隐患**：`diff approved-d1` 较 `c=6` 无新增变更，未越过固定约束 6 冻结项。独立实库对抗探针 `verify_c7_branch_partial_lookup_probe` 实测查实 `H-M03-S2-01`：可变 `Lookup` 宿主实体含 `Branch(flag, Patch(h.tid = new_tid), Patch(h.note = "updated_note"))` 时，Mode C `set_pushdown.mbt:1346-1357,4198` 按静态 `written_cols` 对全部 `touched_ids` 执行 `IvmLookupTargetAnchor`，导致 `flag=false` 分支在未改 `h.tid` 时仍递增未预锁 `t_old._version`（`2 -> 3`）；因 `M-03-S1` 受 `D-11` 护栏保护且 Mode C 改造属 `M-03-S2` 范围，已将其写入 `M-03-S2` 必达完成条件与 PG 18 回归。
- **本轮写下的预期与预计投入**：
  - 预期 1：`D-11` 过渡护栏已彻底移除，Booking / Payment Escrow / Deactivation Group 0 等 `ReadCommitted` 交互在 PG 18 上真实以 `READ COMMITTED` + 两级 `TableGateLock` + 统一 `G_tbl` 排他预锁运行，且全部 PG 18 对抗性并发测试（双父菱形、删父 FK、`D-07.3` 缺失锚升级、Step 1c 统一序、`Has`/未命中点查、`Extremum`/`Lookup` EPQ、`H-M03-S2-01` 分支局部 `Lookup`、2/3-环混合 `Ser+RC`、`_Gate_Erasure_` 隔离与单行 0 额外锁）在 `native` 与 `js` 全绿；
  - 预期 2：静态/`wasm-gc`/架构门禁（`.mbti` 零分叉、21/21 冻结 v2 零 diff、`SqlPlanOp` 双射）与新内核 4 包双目标全量测试（含步骤 1 100 种子差分与 `M-01` 压测零退化）全绿；
  - 预期 3：进度量 `step2_concurrency_milestones_remaining(down)` 从 `5` 实质下降至 `<= 3`。
  - 预计投入：工作者 `M-03-S2` 约 `35–55 min` + 验收者 `c=8` 约 `12–18 min`。
- **偏离说明**：无。
- **缺陷检索行**：
  - `Layer-1 实体级 prelock_sources.contains 漏锁 Lookup/向下级联目标行 Fail-Open | D-08.3/D-08.6 & REQ-07/REQ-08 | 状态模型缺维度·plan | 动作修改可变 Lookup pointer_fk、根锚 MatchKeyOrBorn+Lookup 或根锚 MatchBorn 向下级联/反向 Lookup 且 caller_policy 预锁同实体无关行时假通过 Shared | DEF-M03-S1-01（已闭合） | 12cdd1b7, evidence/cycle-7/verifier_clean_clone.txt`
  - `GroupGateMode::NoGate 交互携带 escalate_on_missing=true 矛盾计划契约 | D-07.3 & REQ-07 | 状态模型缺维度·plan | 单锚树免组锁组 gate_id=None 时 add_prelock 仍遗留 escalate_on_missing=true | DEF-M03-S1-02（已闭合） | 12cdd1b7, evidence/cycle-7/verifier_clean_clone.txt`
- **证据位置**：
  - 验收者干净克隆续验与实库探针记录：`docs/new-engine-concurrency-and-oracle/evidence/cycle-7/verifier_clean_clone.txt`
  - 验收记录：`docs/new-engine-concurrency-and-oracle/new-engine-concurrency-and-oracle-acceptance.md`
  - 核查提交：`12cdd1b7`（`CLEAN_WORKTREE_REMOVED=OK`）
- **本轮用量**：无（执行环境未报告 token/费用）。
- **活动墙钟**：约 `8m`（含 `2m53s` 干净克隆全门禁与双目标 404/404 测试、独立 `c01d4570` 先红后绿校验及 PG 18 跨层实库探针）。
- **下一步**：主 agent 派发新工作者执行 `M-03-S2`（落地冲突组零列门锁表、两级锁、合并 Step 1c 的统一 `G_tbl` 排他预锁含 `D-07.3` 缺失锚升级、`ReadCommitted` 禁 Mode A 与 EPQ 消除、闭合 `H-M03-S2-01`、移除 `D-11` 过渡护栏并完成全套 PG 18 对抗性并发回归）。

---

## c8 · 主 agent（派发 M-03-S2）

- **模型与强度**：主 agent `Gemini Neon (XHigh)` → 派发工作者 `Gemini Neon (High)`（`Role: Worker (M-03-S2)`）
- **结论**：`c=7` 局部续验结论为 **`接受`**（`12cdd1b7` 闭合 `DEF-M03-S1-01` 与 `DEF-M03-S1-02`，`wasm-gc` 176/176、双目标 404/404 全绿，进度量 `7 -> 5`），状态头与 `acceptance.md` 一致推进至 `M-03-S2`（附跨步移交隐患 `H-M03-S2-01`）。派发全新 `M-03-S2` 工作者落地步骤 2 运行期两级锁、统一 `G_tbl` 预锁、缺失锚升级 `EXCLUSIVE`、移除 `D-11` 过渡护栏、禁 Mode A、闭合 `H-M03-S2-01` 及全套 PG 18 对抗性并发回归测试。
- **事实交底要点（均已核实自源码与 `c=7` 验收记录）**：
  - `src/plan/pkg.generated.mbti` 已导出 `CompiledPlan::conflict_groups()`、`ConflictGroupPlan`、`GroupGateMode`（`NoGate | Shared(gate_id~) | Exclusive(gate_id~)`）、`UnifiedPrelockSpec`（`entity`, `lock_order`, `strength: ForNoKeyUpdate | ForUpdate`, `row_id_sources: ExprSource | ChildFkReverseLookup`, `escalate_on_missing`）及 `CompiledInteractionPlan.{conflict_group_id, group_gate_mode, unified_prelocks, requires_step2_runtime_protocol}`。
  - **关键点 1（避免 `ReadCommitted` 组误拿排他 SCC 锁）**：在 `src/sql_compiler/ddl.mbt` 为 `conflict_groups()` 中每个 `gate_id = Some(gid)` 生成零列门锁表 `"_Gate_Group_<gid>" ()`；在 `Engine::dispatch` 中，对走步骤 2 冲突组协议的 `ReadCommitted` 交互（`requires_step2_runtime_protocol` / `whole_group_rc`），按 `group_gate_mode`（`Shared(gid)` → `LOCK TABLE "_Gate_Group_<gid>" IN SHARE MODE`、`Exclusive(gid)` → `IN EXCLUSIVE MODE`、`NoGate` → 不拿组锁）取代旧的排他 `required_scc_gates`，绝不再对其申请 `"_Gate_Scc_*" IN EXCLUSIVE MODE`（否则异键无法并发扩展）；留在 `Serializable` 的交互继续使用原有 `required_scc_gates`。
  - **关键点 2（`D-07.3` 缺失锚回滚升级 `EXCLUSIVE`）**：在 `Engine::dispatch` 重试循环外维护单次 `escalated_exclusive_group_gate` 标志；当 `Shared(gid)` 下 `ChildFkReverseLookup` 返回 0 行（或 `escalate_on_missing == true` 的 `OrderedLateralLock` 返回锁定行数 `< expected_unique_ids.length()`）时立即 `ROLLBACK` 释放已持锁并单次升级 `LOCK TABLE "_Gate_Group_<gid>" IN EXCLUSIVE MODE` 重跑，**不消耗普通重试配额**；`ChildFkReverseLookup` 须使用单条 `UNNEST`/点查 SQL 保持 $O(1)$ SQL 条数。
  - **关键点 3（移除 `D-11` 护栏 & Step 1c 去重 & `ReadCommitted` 禁 Mode A）**：彻底移除 `src/engine/dispatch.mbt:4074-4086` 的 `D-11` 3 行临时护栏；`Unified Ordered Pre-Lock Phase` 在 Step 1c 与 Layer 0 之前按 `unified_prelocks` 顺序执行，将已预锁实体集合传入 `enforce_caller_policy_in_tx` 跳过重复加锁（消除二段锁倒置与 `FOR SHARE` 升级死锁）；`ReadCommitted` 下强制跳过 Mode A（`CrossTableWarSiblingCte`）落入 Mode C/D。
  - **关键点 4（闭合 `H-M03-S2-01`）**：`src/engine/set_pushdown.mbt:1346-1357,4198` 中 Mode C 对可变 `Lookup` 按静态 `written_cols` 对全部 `touched_ids` 触发 `IvmLookupTargetAnchor`，导致 `Branch` 未改 `pointer_fk` 分支仍给未预锁的 `old_tid` 加锁递增 `_version`；需在根因层消除（确保未改 `pointer_fk` 的行不在 `UnifiedPrelockPhase` 后加锁未预锁 `old_tid`，或在 `ReadCommitted + Shared` 下精准过滤/收口）并补 PG 18 并发回归测试。
  - 仓规红线：严禁触碰 21 个冻结 v2 包；修改公开签名后执行 `moon info && moon fmt` 确认 native/js `.mbti` 零分叉；保持 `SqlPlanOp`/`PlanOpTag` 1-to-1 双射；严禁 `#skip` 与禁用 JSON API；显式 `git add` 避免误提交 `docs/architecture/new-engine-refactor-paradigm-audit.md` 或 `docs/target-owned-sql-engine/`。
- **本轮用量**：无。
- **活动墙钟**：约 1m。
- **下一步**：等待 `M-03-S2` 工作者交付检查点提交、全套 PG 18 对抗性并发测试、C 类引擎断言裁定清单与「工作者提案」。

---

## c8 · 主 agent（答疑与局部决定 `D-12`）

- **模型与强度**：主 agent `Gemini Neon (XHigh)`
- **工作者问题**：`M-03-S2` 工作者普查源码发现 7 个既有测试（含 `#73`、`m02_s2`/`m02_s3` 100/500 种子差分与 `m05_s51` 56/56 `PlanOpTag` 覆盖）中的纯 2 表 `has_cross_table_war_cycle` 在 `M-03-S1` 被归入 `ReadCommitted`；移除 `D-11` 并按 `D-08.6` 在 `ReadCommitted` 禁 Mode A 后将导致 7 个既有测试的 `CrossTableWarSiblingCteTag` 断言失效；询问选方案 A（规划层将 `has_cross_table_war_cycle` 冲突组 Fail-Closed 留 `Serializable` + 执行层仍强禁 Mode A）还是方案 B（修改 7 个测试强塞 `Serializable` 阻断）。
- **源码核实**：主 agent 经 `rg -n "has_cross_table_war_cycle" src/plan/ src/engine/` 核实，三条业务竖切（Booking/Payment/Deactivation）及双父菱形均零涉及 `has_cross_table_war_cycle`，且方案 A 属纯收紧 Fail-Closed 白名单、完全忠实于 Task 降级分支与 `D-08.6`。
- **结论与增修决定**：未触及固定约束 6 冻结项；新增局部决定 **`D-12`** 至设计文档「3. 决定登记」，批准**方案 A**：规划层（`src/plan/concurrency_plan.mbt`）将含 `has_cross_table_war_cycle == true` 的冲突组 Fail-Closed 留在 `Serializable`，执行层（`src/engine/dispatch.mbt`）仍保留 `ReadCommitted` 强制跳过 Mode A 的纵深防线并补专门白盒/单测验证；同时请工作者检查 `plan_test.mbt` 与 `c_class_assertion_adjudication.md` 无冲突。已回复工作者继续推进 `M-03-S2`。
- **本轮用量**：无。
- **活动墙钟**：约 1m。
- **下一步**：等待 `M-03-S2` 工作者完成实现、PG 18 对抗测试与检查点提交。


---

## c8 · 工作者（M-03-S2）

- **模型与强度**：工作者 `Gemini Neon (High)`
- **结论**：完成 `M-03-S2` 运行期两级门锁（`_Gate_Group_<gid>` 零列 DDL 与 `SHARE`/`EXCLUSIVE` 替换 `ReadCommitted` 下的 `_Gate_Scc_`）、合并 Step 1c 的统一 `G_tbl` 有序排他预锁阶段（`Unified Ordered Pre-Lock Phase` 含 `ChildFkReverseLookup` 与 `D-07.3` 确定性回滚单次升级 `EXCLUSIVE` 不消耗重试配额）、彻底移除 `D-11` 3 行临时护栏、按主 agent 批准的 `D-12` 在规划层对 `has_cross_table_war_cycle` 冲突组 Fail-Closed 留 `Serializable` 并在执行层保留 `ReadCommitted` 禁 Mode A 纵深防御、作用域收窄 Mode D `compute_fold_entity_scopes` 消除 `EPQ` 与全表过锁、闭合跨步移交隐患 **`H-M03-S2-01`**（Mode C `Branch` 局部可变 `Lookup` 零额外 SQL 变更行过滤）、完成 3 处既有引擎测试 C 类裁定（`c_class_engine_adjudication.md`）与 12 个新增测试（含 9 组 PG 18 对抗性并发回归），提交检查点 `d885645e` 并在 `new-engine-concurrency-and-oracle-acceptance.md` 写入客观「工作者提案」（`M-03` 保持 `开放`）。
- **对上一轮预期的核对**：由验收者独立核对（工作者自检：全部静态/`wasm-gc` `178/178`/架构门禁 `.mbti` 零分叉与 21/21 冻结 v2 零 diff + 56/56 `SqlPlanOp` 双射 exit `0`；新内核 4 包 `native` `416/416`、`js` `416/416` 全绿；`M-01` `post_ledger_entry` 同账户 16×600 双目标 `0/600` 且零重试 `hist=[600,0,0,0,0,0,0,0]`、`native` 耗时 `1210ms`；`M-02` 100 种子差分 `modeA=80` 全绿；隔离 worktree 基线 `12cdd1b7` 上 `D-12`/`D-11`/`D-07.3`/`H-M03-S2-01` 全部 `EXIT=2` 真红，当前 `d885645e` 双目标全绿）。
- **本轮写下的预期与预计投入**：无（工作者不写下一圈预期，交验收者判定）。
- **偏离说明**：无（就 `has_cross_table_war_cycle` 与 `D-08.6` 冲突提前请示主 agent 并严格按获批局部决定 `D-12` 执行；`m03_s2_01` 中 `FOR SHARE` 禁止断言排除了合法的后置墓碑检查 `SubjectErasedGuardCheck` `"_erased"`）。
- **缺陷检索行**：
  - `Mode C Branch/多动作局部可变 Lookup pointer_fk 更新按静态 written_cols 过锁未修改行 old_tid | D-08.3/D-08.6 & REQ-08 | 动作行级过滤缺失·engine | Branch 仅一分支写 pointer_fk 时 else 分支仍触发 IvmLookupTargetAnchor 递增未预锁 old_tid._version | H-M03-S2-01（待验收者复验闭合） | d885645e, evidence/cycle-8/red_green_proof.log`
- **证据位置**：
  - 检查点提交：`d885645e`
  - 先红后绿证明：`docs/new-engine-concurrency-and-oracle/evidence/cycle-8/red_green_proof.log`
  - 既有引擎测试 C 类裁定台账：`docs/new-engine-concurrency-and-oracle/evidence/cycle-8/c_class_engine_adjudication.md`
  - 静态/`wasm-gc`/架构门禁日志：`docs/new-engine-concurrency-and-oracle/evidence/cycle-8/static_gates.log`
  - 双目标 4 包测试与 `M-01`/`M-02` 回归日志：`docs/new-engine-concurrency-and-oracle/evidence/cycle-8/four_pkg_tests.log`
  - 工作者提案：`docs/new-engine-concurrency-and-oracle/new-engine-concurrency-and-oracle-acceptance.md`（「工作者提案」段）
- **本轮用量**：无（执行环境未报告 token/费用）。
- **活动墙钟**：约 `40m`。
- **下一步**：交验收者执行 `c=8` 干净克隆独立复验（`M-03-S2`，`M-03` 保持 `开放`）。

---

## c8 · 主 agent（派发验收者）

- **模型与强度**：主 agent `Gemini Neon (XHigh)` → 派发验收者 `Gemini Neon (High)`（`Role: Verifier (Cycle 8)`）
- **结论**：核实 `M-03-S2` 工作者已留下检查点提交 `d885645e`、先红后绿证明、C 类引擎断言裁定清单与客观「工作者提案」，无缺失项；按流程新起第 8 圈独立验收者执行干净克隆独立复验。
- **本轮用量**：无。
- **活动墙钟**：< 1m。
- **下一步**：等待第 8 圈独立验收者完成干净克隆独立复验并落盘结论。


---

## c8 · 验收者（M-03-S2）

- **模型与强度**：验收者 `Gemini Neon (High)`
- **结论**：`不接受`（在基于检查点提交 `d885645e` 的干净隔离克隆上独立复验：全部静态/`wasm-gc`/架构门禁、`native`/`js` 416/416 测试、3 处 C 类引擎断言裁定及 `D-11` 移除/`D-07.3`/`D-12`/`H-M03-S2-01` Mode C 与 9 组对抗性并发测试均通过，但独立对抗探针 `c8_probe3_mode_d_lookup_parent_agg_corruption` 复现 **1 项阻塞实现缺陷 `DEF-M03-S2-01`**——`src/engine/set_pushdown.mbt:6937-6969` `compute_fold_entity_scopes` 盲信 `prelocked_pks_by_ent[target_entity]` 导致 `ReadCommitted + Shared` Mode D `Lookup` + `GroupAggregate` 静默数据损坏 `600 != 500`，而前步基线 `12cdd1b7` 实测 `500 == 500` 通过；属 `M-03-S2` 首次验收正常局部反馈，不提请复评；里程碑 `M-03` 保持 `开放`，风险 `R-06`/`R-07` 保持 `开放`，进度量 `step2_concurrency_milestones_remaining(down)` 由 `5` 更新为 `4`，`cycle` 推进至 `8/11`，`next-step` 保持 `M-03-S2` 局部返工）。
- **对上一轮预期的核对**：
  - 预期 1（`D-11` 移除、Booking/Payment Escrow/Deactivation Group 0 真实以 `READ COMMITTED` + 两级 `TableGateLock` + 统一 `G_tbl` 排他预锁运行，且全部 PG 18 对抗性并发测试在 `native`/`js` 全绿，0 死锁 0 超卖 0 写偏序）：**未命中**（既有 9 组 `m03_s2_01..09` 双目标全绿且 `D-11`/`D-07.3`/`D-12`/`H-M03-S2-01` Mode C 成立，但独立对抗探针 `c8_probe3_mode_d_lookup_parent_agg_corruption` 在 `ReadCommitted + Shared` Mode D `Lookup` + `GroupAggregate` 路径复现静默数据损坏 `600 != 500`，记为阻塞缺陷 `DEF-M03-S2-01`）。
  - 预期 2（静态/`wasm-gc`/架构门禁 `.mbti` 零分叉、21/21 冻结 v2 零 diff、`SqlPlanOp` 双射与新内核 4 包双目标全量测试含 100 种子差分与 `M-01` 压测零退化全绿）：**命中**（干净克隆 `d885645e` 实测 `moon fmt --check`、`MBTI_PARITY=OK (native=31, js=31)`、`moon check --deny-warn` 双目标、`wasm-gc` `178/178`、`must-not-compile.sh` 27/27 + 4 internal、`every-bound-is-needed.py` 21/21 冻结 v2 零 diff + 56/56 双射、`SKIP_CNT=0`、`native` `416/416`、`js` `416/416`、`book_one` `0/600`、`post_ledger_entry` `0/600`、`M-02` 100 种子 `modeA=80` 全部 exit `0`，见 `evidence/cycle-8/verifier_clean_clone.txt`）。
  - 预期 3（进度量 `step2_concurrency_milestones_remaining(down)` 从 `5` 实质下降至 `<= 3`）：**未命中**（因阻塞缺陷 `DEF-M03-S2-01` 使 `M-03-S2` 保留 1 项未闭合，独立重算为 `4`）。
- **设计差异核对**：`diff approved-d1` 较 `c=7` 仅新增主 agent 批准的局部决定 `D-12`（`has_cross_table_war_cycle` 冲突组 Fail-Closed 留 `Serializable` + 执行层保留 `ReadCommitted` 禁 Mode A 纵深防御），未越过固定约束 6 冻结项。
- **本轮写下的预期与预计投入**：
  - 预期 1：`DEF-M03-S2-01` 全部 3 类同类探针（`Lookup` + `GroupAggregate(Sum/Avg)`/`Extremum`、`Branch(flag=false)` Mode D 读 `Lookup`、`Lookup` 反向刷新 + 并发无未预锁根锚写锁/0 `40P01`）在 `d885645e` 独立复现真红、在修复提交干净克隆上 `native` 与 `js` 全绿；
  - 预期 2：静态/`wasm-gc`/架构门禁与新内核 4 包双目标全量测试全绿，已锁定的三条竖切归类、32+3 处 C 类断言及 9 组 `m03_s2_01..09` 零退化；
  - 预期 3：进度量 `step2_concurrency_milestones_remaining(down)` 从 `4` 降至 `3`，`M-03-S2` 获判 `接受` 并推进至 `M-03-S3`。
  - 预计投入：工作者局部返工约 `15–25 min` + 验收者 `c=9` 局部续验约 `8–12 min`。
- **偏离说明**：无。
- **缺陷检索行**：
  - `Mode D compute_fold_entity_scopes 对 Lookup 盲信 prelocked_pks_by_ent 漏载旧/兄弟目标行致静默数据损坏 | 核心目标 2/3 & D-08.3/D-08.6 & REQ-07/REQ-08 | 状态模型缺维度·engine | ReadCommitted+Shared 下 Mode D 涉及 Lookup+GroupAggregate/Extremum 切换指针或反向 Lookup 宿主在 pmap 时漏载旧目标/兄弟目标/其余宿主行（Probe 3 得 600!=500） | DEF-M03-S2-01（阻塞） | evidence/cycle-8/verifier_clean_clone.txt`
- **证据位置**：
  - 验收者干净克隆复验与对抗探针记录：`docs/new-engine-concurrency-and-oracle/evidence/cycle-8/verifier_clean_clone.txt`
  - 验收记录（含阻塞缺陷卡片与已锁定保留范围）：`docs/new-engine-concurrency-and-oracle/new-engine-concurrency-and-oracle-acceptance.md`
  - 核查提交：`d885645e` 与对比基线 `12cdd1b7`（`CLEAN_WORKTREES_REMOVED=OK`）
- **本轮用量**：无（执行环境未报告 token/费用）。
- **活动墙钟**：约 `11m`（含干净克隆静态/`wasm-gc`/架构门禁 `13s`、4 包双目标全量测试 `2m48s`、`d885645e` 对抗探针复现及 `12cdd1b7` 基线回归与 `D-12` 红灯对照）。
- **下一步**：主 agent 续用同一步工作者按 `new-engine-concurrency-and-oracle-acceptance.md` 未闭合缺陷 `DEF-M03-S2-01` 做局部返工（保持已锁定通过条目不动）。

---

## c9 · 主 agent（续用 M-03-S2 工作者局部返工）

- **模型与强度**：主 agent `Gemini Neon (XHigh)` → 续用既有工作者 `Gemini Neon (High)`（`d8bac3c5-6b07-422d-8f2e-a3c74725f6fa`，`Role: Worker (M-03-S2)`，第 1 次续用）
- **结论**：`c=8` 独立验收结论为 **`不接受`**（首次验收局部质量反馈，不触发运行期复评）。全部静态/`wasm-gc`/架构门禁、416/416 双目标测试、`D-11` 移除、`D-12`、`H-M03-S2-01` Mode C 及 9 组对抗回归均通过并锁定保留；仅 1 项阻塞缺陷 **`DEF-M03-S2-01`**（`src/engine/set_pushdown.mbt:6937-6969` Mode D `compute_fold_entity_scopes` 在 `ReadCommitted + Shared` 下盲信 `pmap.get(target_entity)` 非空而丢弃旧指针/兄弟指针目标行致静默数据损坏，及 `L6952` 反向 `Lookup` 同类隐患）。已转述 `acceptance.md` 未闭合缺陷与完成条件，续用原 `M-03-S2` 工作者局部返工。
- **本轮用量**：无。
- **活动墙钟**：< 1m。
- **下一步**：等待 `M-03-S2` 工作者完成局部返工检查点提交与「工作者提案」，随后派发 `c=9` 局部续验。


---

## c9 · 工作者（M-03-S2 局部返工 · 闭合 DEF-M03-S2-01）

- **模型与强度**：工作者 `Gemini Neon (High)`
- **结论**：完成 `M-03-S2` 局部返工并提交检查点 `b93a4565`（仅 4 文件：`src/engine/eval.mbt`、`src/engine/set_pushdown.mbt`、`src/engine/dispatch.mbt`、`src/engine/m03_s2_def_m03_s2_01_lookup_mode_d_test.mbt`），同时满足语义精确性与 `D-08.3`/`D-08.6` 并发锁序两条硬不变量，100% 闭合 `DEF-M03-S2-01` 及 `compute_fold_entity_scopes` 全部同类分支（含前向旧指针/兄弟指针、`pointer_fk := NULL`、只读 `Lookup`、`L6952` 反向 `Lookup` 无条件宿主加载、`GroupAggregate`/`Extremum` 1 跳锚父作用域与精确边集 `max_pre_ent` 校验）；`c=8` 全部已锁定通过条目、32+3 处 C 类断言、三条竖切与 21 个冻结 v2 包零改动；已更新「工作者提案」（`M-03` 保持 `开放`）。
- **对上一轮预期的核对**：由验收者独立核对（工作者自检：隔离 worktree `d885645e` 上新增 `m03_s2_10` 报 `Some(Int(600)) != Some(Int(500))`、`m03_s2_11` 报 `NotNullViolation(snapshot_val)` 真红 `EXIT=2`，`b93a4565` 上 `native`/`js` 均 `3/3` 全绿；静态/`wasm-gc` `178/178`/`.mbti` `MBTI_PARITY=OK`/`must-not-compile.sh`/`every-bound-is-needed.py` 21/21 冻结 v2 + 56/56 双射/`SKIP_CNT=0` 全 exit `0`；4 包全量 `native` `419/419`、`js` `419/419` 全通过，`M-01` 压测 `0/600`、`M-02` 100 种子 `modeA=80` 零退化）。
- **本轮写下的预期与预计投入**：无（工作者不写下一圈预期，交验收者判定）。
- **偏离说明**：无（零新增 C 类断言变更，故无需追加裁定表）。
- **缺陷检索行**：
  - `ReadCommitted + Shared 下 Mode D Lookup 作用域裁剪丢失旧目标/兄弟目标并含 L6952 反向宿主漏载 | D-08.3/D-08.6 & REQ-07/REQ-08 | 状态模型缺维度·engine | compute_fold_entity_scopes 盲信 pmap[target] 置 tgt_scoped 且 eval_cell_on_state 未复用 PG 物化 s0 Lookup 导致 Probe 3 静默算错 600!=500 及 Branch(false) 得 NULL | DEF-M03-S2-01（待验收者复验闭合） | b93a4565, evidence/cycle-9/red_green_proof.log`
- **证据位置**：
  - 检查点提交：`b93a4565`
  - `d885645e` vs `b93a4565` 先红后绿证明：`docs/new-engine-concurrency-and-oracle/evidence/cycle-9/red_green_proof.log`
  - 静态/`wasm-gc`/架构门禁日志：`docs/new-engine-concurrency-and-oracle/evidence/cycle-9/static_gates.log`
  - 双目标 4 包测试与 `M-01`/`M-02` 回归日志：`docs/new-engine-concurrency-and-oracle/evidence/cycle-9/four_pkg_tests.log`
  - 工作者提案：`docs/new-engine-concurrency-and-oracle/new-engine-concurrency-and-oracle-acceptance.md`（「工作者提案」段）
- **本轮用量**：无（执行环境未报告 token/费用）。
- **活动墙钟**：约 `16m`。
- **下一步**：交验收者执行 `c=9` 干净克隆局部续验（`M-03-S2`，`M-03` 保持 `开放`）。

---

## c9 · 主 agent（派发验收者）

- **模型与强度**：主 agent `Gemini Neon (XHigh)` → 派发验收者 `Gemini Neon (High)`（`Role: Verifier (Cycle 9)`）
- **结论**：核实 `M-03-S2` 局部返工工作者已留下检查点提交 `b93a4565`（仅 4 个文件，`.mbti` 零变动）与客观「工作者提案」（含基于 `d885645e` 的先红后绿证据与全分支普查说明），无缺失项；按流程新起第 9 圈独立验收者执行局部续验。
- **本轮用量**：无。
- **活动墙钟**：< 1m。
- **下一步**：等待第 9 圈独立验收者完成干净克隆局部续验并落盘裁决。


---

## c9 · 验收者（M-03-S2 局部续验）

- **模型与强度**：验收者 `Gemini Neon (High)`
- **结论**：`接受`（在基于检查点提交 `b93a4565` 的干净隔离克隆上独立局部续验通过：`c=8` 阻塞实现缺陷 `DEF-M03-S2-01` 已 100% 闭合且在 `d885645e` 双目标独立验证先红后绿成立，全部静态/`wasm-gc`/架构门禁与新内核 4 包双目标 `419/419` 测试全绿，4 项独立对抗探针全通过，`c=8` 全部已锁定条目、三条竖切归类及 32+3 处 C 类断言零改动零退化；里程碑 `M-03` 保持 **`开放`**，风险 `R-06`/`R-07` 保持 **`开放`**，进度量 `step2_concurrency_milestones_remaining(down)` 由 `4` 降至 `3`，`cycle` 推进至 `9/11`，`next-step` 推进至 `M-03-S3`）。
- **对上一轮预期的核对**：
  - 预期 1（`DEF-M03-S2-01` 全部 3 类同类探针在 `d885645e` 独立复现真红、在修复提交干净克隆上 `native` 与 `js` 全绿）：**命中**（独立在 `/tmp/axiom-verify-c9-d885645e` 实跑 `m03_s2_def_m03_s2_01_lookup_mode_d_test.mbt` 双目标 `PRE_FIX_NATIVE_EXIT=2` / `PRE_FIX_JS_EXIT=2`：`m03_s2_10` 报 `Some(Int(600)) != Some(Int(500))`、`m03_s2_11` 报 `NotNullViolation(snapshot_val)`；`b93a4565` 上 `m03_s2_10..12` 双目标 `3/3` 全绿；另在 `b93a4565` 运行独立对抗探针 Probe A `del_c`、Probe B2 `mk_c_null` Mode D、Probe C 多动作反向 `Lookup` 与 Probe D `branch_c(do_repoint=false)` + 父表 `Sum`/`Avg`/`Extremum` + 兄弟 `c2 -> t_300`，语义 100% 精确且 0 全表锁 0 未预锁目标行写锁，见 `evidence/cycle-9/verifier_clean_clone.txt`）。
  - 预期 2（静态/`wasm-gc`/架构门禁与新内核 4 包双目标全量测试全绿，已锁定的三条竖切归类、32+3 处 C 类断言及 9 组 `m03_s2_01..09` 零退化）：**命中**（干净克隆 `b93a4565` 实测 `moon fmt --check`、`MBTI_PARITY=OK (native=31, js=31)`、`MBTI_ZERO_DRIFT=OK`、`moon check --deny-warn` 双目标、`wasm-gc` `178/178`、`must-not-compile.sh` 27/27 + 4 内部包、`every-bound-is-needed.py` 21/21 冻结 v2 零 diff + 56/56 双射、`SKIP_CNT=0`、`native` `419/419`、`js` `419/419`、`M-01` 压测 `0/600`、`M-02` 100 种子差分 `modeA=80` 全绿，`b93a4565` 仅改 4 文件零触碰已锁定测试与断言）。
  - 预期 3（进度量 `step2_concurrency_milestones_remaining(down)` 从 `4` 降至 `3`，`M-03-S2` 获判 `接受` 并推进至 `M-03-S3`）：**命中**（独立重算进度量为 `3`：剩余 `M-03-S3` 2 项与 `M-03-S4` 1 项）。
- **设计差异核对**：`diff approved-d1` 较 `c=8` 无新增设计变更，未越过固定约束 6 冻结项。
- **本轮写下的预期与预计投入**：
  - 预期 1：新增步骤 2 并发验收套件（热点 16×600 三拓扑 0 `RetryExhausted`/0 `40P01`/0 偏差；互异键三拓扑 `conc=1 -> conc=16` 均 `tps_16 > tps_1 * 1.5`；随机并发线性化多批次 0 死锁 0 违例且线性化搜索器正反故障注入击杀通过）在 `native` 与 `js` 双目标全绿；
  - 预期 2：静态/`wasm-gc`/架构门禁（`.mbti` 零漂移零分叉、21/21 冻结 v2 零 diff、`SqlPlanOp` 56/56 双射、`SKIP_CNT=0`）与新内核 4 包双目标全量测试（含 `M-01` 压测、`M-02` 100 种子差分与 `m03_s2_01..12`）零退化全绿；
  - 预期 3：进度量 `step2_concurrency_milestones_remaining(down)` 从 `3` 降至 `1`，`M-03-S3` 获判 `接受` 并推进至最终收口步 `M-03-S4`。
  - 预计投入：工作者 `M-03-S3` 约 `25–40 min`；验收者 `c=10` 约 `10–15 min`。
- **偏离说明**：无。
- **缺陷检索行**：
  - `Mode D compute_fold_entity_scopes 对 Lookup 盲信 prelocked_pks_by_ent 漏载旧/兄弟目标行致静默数据损坏 | 核心目标 2/3 & D-08.3/D-08.6 & REQ-07/REQ-08 | 状态模型缺维度·engine | ReadCommitted+Shared 下 Mode D 涉及 Lookup+GroupAggregate/Extremum 切换指针或反向 Lookup 宿主在 pmap 时漏载旧目标/兄弟目标/其余宿主行（Probe 3 得 600!=500） | DEF-M03-S2-01（已闭合） | b93a4565, evidence/cycle-9/verifier_clean_clone.txt`
  - `Mode C Branch/多动作局部可变 Lookup pointer_fk 更新按静态 written_cols 过锁未修改行 old_tid | D-08.3/D-08.6 & REQ-08 | 动作行级过滤缺失·engine | Branch 仅一分支写 pointer_fk 时 else 分支仍触发 IvmLookupTargetAnchor 递增未预锁 old_tid._version | H-M03-S2-01（已闭合） | d885645e, b93a4565, evidence/cycle-9/verifier_clean_clone.txt`
- **证据位置**：
  - 验收者干净克隆局部续验与对抗探针记录：`docs/new-engine-concurrency-and-oracle/evidence/cycle-9/verifier_clean_clone.txt`
  - 验收记录：`docs/new-engine-concurrency-and-oracle/new-engine-concurrency-and-oracle-acceptance.md`
  - 核查提交：`b93a4565` 与对比基线 `d885645e`（`CLEAN_WORKTREES_REMOVED=OK`）
- **本轮用量**：无（执行环境未报告 token/费用）。
- **活动墙钟**：约 `9m`（含干净克隆静态/`wasm-gc`/架构门禁 `13s`、4 包双目标 `419/419` 测试 `2m47s`、独立 `d885645e` 双目标先红后绿验证及 4 项 PG 18 对抗探针）。
- **下一步**：主 agent 派发新工作者执行 `M-03-S3`（步骤 2 并发验收套件：PG 18 热点 16×600 零失败、互异键并发 1→16 吞吐扩展基准与复用独立参考求值器的随机并发线性化裁判）。

---

## c10 · 主 agent（派发 M-03-S3）

- **模型与强度**：主 agent `Gemini Neon (XHigh)` → 派发工作者 `Gemini Neon (High)`（`Role: Worker (M-03-S3)`）
- **结论**：`c=9` 独立局部续验结论为 **`接受`**（`b93a4565` 闭合 `DEF-M03-S2-01`，独立先红后绿与 4 项新对抗探针均通过，`wasm-gc` 178/178、双目标 419/419 全绿，进度量 `4 -> 3`），状态头与 `acceptance.md` 一致推进至 `M-03-S3`。派发 `M-03-S3` 工作者构建步骤 2 并发验收套件（热点 16×600 零失败、互异键并发 1→16 吞吐扩展与随机并发线性化裁判）。
- **事实交底要点（均已核实自源码与 Issue `#78` 复现模型）**：
  - 可直接同包复用 `src/engine/m02_s2_oracle_ref_test.mbt` 的独立内存参考求值器，以及 `build_booking_vertical_module()`、`build_payment_vertical_modules()` 与 `m03_s2_adversarial_concurrency_test.mbt` 的双父菱形模型。
  - **互异键吞吐扩展数据构造关键点**：在 `Booking` 竖切中 `book_one` 的统一预锁包含 `(bk_member[caller_id], bk_slot[slot_id])`，因此互异槽位吞吐扩展测试必须像 Issue `#78` 原复现脚本一样同时使用互异 `caller_id`（`m_k`）与互异 `slot_id`（`s_k`）；双父菱形使用互异 `(d_k, w_k)`（同时测纯报名与含 ~5% 整组 `Exclusive` 取消混合负载）；托管账户使用互异 `account_id`（`a_k`）。使用 `max_connections=16`（或 `18`）、预置数据后跑 `ANALYZE` 并合理设定批大小（如 400–600 笔/组）保证 `conc=1` 有充分计时基数且常驻 CI 耗时可控，断言 `tps_16 > tps_1 * 1.5`（0 死锁 0 失败 0 偏差）。
  - **随机并发线性化裁判**：每批 `k = 4..6` 个并发连接（`<= 720` 排列 + 逐层返回值剪枝回溯），覆盖单锚树、`Shared`/`Exclusive`/`NoGate`、`ReadCommitted` 与 Fail-Closed `Serializable` 多种拓扑（含 `Branch`/级联/`Gate`/`Extremum`/`GroupAggregate`/`Lookup`），逐批校验 `(Ok/Refused(code), DispatchOutcome)` 与全表业务行终态存在合法串行序，并加正反故障注入资格化测试（扰动返回值或终态必报错拒收并打印 `seed`）。
  - 仓规红线：严禁 `#skip`、禁用 `@json.parse`/`Json::stringify`/`.stringify(`、测试辅助类型加 `priv`、21 个冻结 v2 包零改动、显式 `git add` 避免误提交 `docs/architecture/new-engine-refactor-paradigm-audit.md` 或 `docs/target-owned-sql-engine/`。
- **本轮用量**：无。
- **活动墙钟**：< 1m。
- **下一步**：等待 `M-03-S3` 工作者交付检查点提交、实测 TPS/热点/线性化证据与「工作者提案」。


---

## c10 · 工作者（M-03-S3）

- **模型与强度**：工作者 `Gemini Neon (High)`
- **结论**：完成 `M-03-S3` 步骤 2 并发验收套件全部交付——新增 `src/engine/m03_s3_concurrency_bench_test.mbt`（三拓扑热点 16×600 零失败基准、三拓扑四组互异键 `conc=1 -> conc=16` 吞吐扩展基准）与 `src/engine/m03_s3_linearizability_oracle_test.mbt`（复用 `m02_s2_oracle_ref_test.mbt` 独立参考求值器的剪枝记忆化随机并发线性化裁判：5 类正反故障注入资格化 + 5 拓扑 126 批次 / 628 并发 PG 18 事务 0 死锁 0 线性化违例），完成全部静态/`wasm-gc`/架构门禁、独立指标采集与新内核 4 包双目标全量回归（`423/423` 全绿），提交检查点 `1bf59ff1` 并在 `new-engine-concurrency-and-oracle-acceptance.md` 写入客观「工作者提案」（`M-03` 保持 **`开放`**）。
- **对上一轮预期的核对**：由验收者独立核对（工作者自检：`static_gates.log` 全 exit `0`、`MBTI_PARITY=OK (native=31, js=31)`、`wasm-gc` `178/178`、`frozen_v2=21/21`、`sql_plan_op_bijection=active(OK)`、`SKIP_CNT=0`、`SQL_COMPILER_REFS_IN_LINEARIZABILITY=0`；`m03_s3_suite_metrics.log` 三拓扑热点 16×600 双目标均 `0/600` 失败 0 死锁、四组互异键 `conc=1 -> conc=16` 放大倍数 `native` `2.62x–3.05x` / `js` `4.27x–5.09x`、线性化搜索器 5 类故障注入全部击杀且 126 批次 0 违例 0 死锁；`four_pkg_tests.log` `native` `423/423`、`js` `423/423` 全绿）。
- **本轮写下的预期与预计投入**：无（工作者不写下一圈预期，交验收者判定）。
- **偏离说明**：无。
- **证据位置**：
  - 检查点提交：`1bf59ff1`
  - 静态/`wasm-gc`/架构门禁日志：`docs/new-engine-concurrency-and-oracle/evidence/cycle-10/static_gates.log`
  - 独立非交错并发基准与线性化实测日志：`docs/new-engine-concurrency-and-oracle/evidence/cycle-10/m03_s3_suite_metrics.log`
  - 双目标 4 包全量测试日志：`docs/new-engine-concurrency-and-oracle/evidence/cycle-10/four_pkg_tests.log`
  - 工作者提案：`docs/new-engine-concurrency-and-oracle/new-engine-concurrency-and-oracle-acceptance.md`（「工作者提案」段）
- **本轮用量**：无（执行环境未报告 token/费用）。
- **活动墙钟**：约 `25m`。
- **下一步**：交验收者执行 `c=10` 干净克隆独立复验（`M-03-S3`，`M-03` 保持 `开放`）。

---

## c10 · 主 agent（派发验收者）

- **模型与强度**：主 agent `Gemini Neon (XHigh)` → 派发验收者 `Gemini Neon (High)`（`Role: Verifier (Cycle 10)`）
- **结论**：核实 `M-03-S3` 工作者已留下检查点提交 `1bf59ff1`（仅新增 `m03_s3_concurrency_bench_test.mbt` 与 `m03_s3_linearizability_oracle_test.mbt` 2 个黑盒测试文件，零源码/零 `.mbti`/零 21 个冻结 v2 包变动）与客观「工作者提案」，无缺失项；按流程新起第 10 圈独立验收者执行干净克隆独立复验。
- **本轮用量**：无。
- **活动墙钟**：< 1m。
- **下一步**：等待第 10 圈独立验收者完成干净克隆独立复验并落盘裁决。


---

## c10 · 验收者（M-03-S3）

- **模型与强度**：验收者 `Gemini Neon (High)`
- **结论**：`接受`（在基于检查点提交 `1bf59ff1` 的干净隔离克隆上独立复验通过，无未闭合阻塞缺陷或验证缺口：全部静态/`wasm-gc`/架构门禁与新内核 4 包双目标 `423/423` 测试全绿，三拓扑热点 16×600 双目标 `0/600` 失败 0 死锁，三拓扑四组互异键 `conc=1 -> conc=16` 非交错放大倍数 `native 2.56x–3.12x` / `js 4.42x–5.29x`（且满载并发测试下亦 100% 通过），随机并发线性化 5 类故障注入全部击杀且 5 拓扑 126 批次 / 628 并发 PG 18 事务 0 死锁 0 违例，外加 3 项独立对抗探针全通过；里程碑 `M-03` 保持 **`开放`**，风险 `R-06`/`R-07` 保持 **`开放`**（待 `M-03-S4` 里程碑终验退休），进度量 `step2_concurrency_milestones_remaining(down)` 由 `3` 降至 `1`，`cycle` 推进至 `10/11`，`next-step` 推进至最终收口步 `M-03-S4`）。
- **对上一轮预期的核对**：
  - 预期 1（新增步骤 2 并发验收套件——热点 16×600 三拓扑 0 `RetryExhausted`/0 `40P01`/0 偏差；互异键三拓扑 `conc=1 -> conc=16` 均 `tps_16 > tps_1 * 1.5`；随机并发线性化多批次 0 死锁 0 违例且线性化搜索器正反故障注入击杀通过——在 `native` 与 `js` 双目标全绿）：**命中**（干净克隆 `1bf59ff1` 独立 `--no-parallelize -v` 双目标均 `4/4 passed`：热点 16×600 三拓扑 `native`/`js` 均 `0/600` 失败 0 死锁；互异键四组 `conc=1 -> conc=16` `native` `2.56x–3.12x` / `js` `4.42x–5.29x`；`m03_s3_03` 5 类故障注入 `seed=8801..8805` 全击杀；`m03_s3_04` 126 批次 628 并发事务 0 死锁 0 违例；另独立对抗探针验证真实 `Booking` 竖切 20 组 5 并发批次 20/20 线性化、`topo4 delete_card` 确为 `Exclusive(20001)`、`topo5` 确由 `D-12` 保持 `Serializable`、及 `UpdatedVersion` 鬼零/越界故障均被击杀，见 `evidence/cycle-10/verifier_clean_clone.txt`）。
  - 预期 2（静态/`wasm-gc`/架构门禁 `.mbti` 零漂移零分叉、21/21 冻结 v2 零 diff、`SqlPlanOp` 56/56 双射、`SKIP_CNT=0` 与新内核 4 包双目标全量测试含 `M-01` 压测、`M-02` 100 种子差分与 `m03_s2_01..12` 零退化全绿）：**命中**（干净克隆 `1bf59ff1` 实测 `moon fmt --check`、`MBTI_PARITY: native=31 js=31 diff=0`、`MBTI_ZERO_DRIFT=OK`、`moon check --deny-warn` 双目标、`wasm-gc` `178/178`、`must-not-compile.sh` 27/27 + 4 内部包、`every-bound-is-needed.py` 21/21 冻结 v2 零 diff + 56/56 双射、`SKIP_CNT=0`、`JSON_CNT=0`、线性化测试零 `@sql_compiler` 代码引用、`native` `423/423`、`js` `423/423` 全绿，`M-01` `0/600`、`M-02` 100 种子 `modeA=80` 与 `m03_s2_01..12` 零退化）。
  - 预期 3（进度量 `step2_concurrency_milestones_remaining(down)` 从 `3` 降至 `1`，`M-03-S3` 获判 `接受` 并推进至最终收口步 `M-03-S4`）：**命中**（独立重算进度量为 `1`：仅剩 `M-03-S4` 500 种子双目标差分回归与完整 `bash scripts/ci.sh` 终验）。
- **设计差异核对**：`diff approved-d1` 较 `c=9` 无新增设计变更，未越过固定约束 6 冻结项。
- **本轮写下的预期与预计投入**：
  - 预期 1：`AXIOM_DIFF_SEEDS=500` 在 `--target native` 与 `--target js` 均 exit `0`、0 失败、所有写/读路径计数 > 0，证明步骤 2 并发改造对步骤 1 语义零退化；
  - 预期 2：完整 `bash scripts/ci.sh` 全部 0..6 阶段 exit `0`（含 21/21 冻结 v2 零 diff、`.mbti` 零漂移零分叉、全纯包 `wasm-gc`、`must-not-compile.sh`、`every-bound-is-needed.py` 56/56 双射、`native` 与 `js` 全量测试及全部 `M-01`/`M-02`/`M-03` 压测/扩展/线性化套件）；
  - 预期 3：进度量 `step2_concurrency_milestones_remaining(down)` 从 `1` 归 `0`，风险 `R-06` 与 `R-07` 均退休，`M-03` 推进至 `已完成` 且全任务达到 `已完成` 条件。
  - 预计投入：工作者 `M-03-S4` 约 `28–35 min`；验收者 `c=11` 终验约 `30–35 min`。
- **偏离说明**：无。
- **缺陷检索行**：无新增、复发或关闭缺陷（`M-03-S3` 首次验收零阻塞缺陷）。
- **证据位置**：
  - 验收者干净克隆复验与对抗探针记录：`docs/new-engine-concurrency-and-oracle/evidence/cycle-10/verifier_clean_clone.txt`
  - 验收记录：`docs/new-engine-concurrency-and-oracle/new-engine-concurrency-and-oracle-acceptance.md`
  - 核查提交：`1bf59ff1`（`CLEAN_WORKTREE_REMOVED=OK`）
- **本轮用量**：无（执行环境未报告 token/费用）。
- **活动墙钟**：约 `8m`（含干净克隆静态/`wasm-gc`/架构门禁 `13s`、双目标 `--no-parallelize -v` `52s`、4 包双目标全量 `423/423` 测试 `2m40s` 及 3 项独立对抗探针）。
- **下一步**：主 agent 派发新工作者执行最终收口步 `M-03-S4`（复跑步骤 1 500 种子双目标差分回归、核查工作树与 21 个冻结 v2 包零改动、运行完整 `bash scripts/ci.sh` 全套 0..6 门禁通过后将 `M-03` 标为 `待审`）。

---

## c11 · 主 agent（派发 M-03-S4）

- **模型与强度**：主 agent `Gemini Neon (XHigh)` → 派发工作者 `Gemini Neon (High)`（`Role: Worker (M-03-S4)`）
- **结论**：`c=10` 独立验收结论为 **`接受`**（`1bf59ff1` 三拓扑热点 16×600 双目标 `0/600` 失败 0 死锁、互异键四组 `conc=1 -> conc=16` 非交错放大 `native 2.56x–3.12x` / `js 4.42x–5.29x`、随机并发线性化 5 类故障注入全击杀 + 126 批次 / 628 并发事务 0 违例 0 死锁、4 包双目标 `423/423` 全绿、3 项独立对抗探针全通过；进度量 `3 -> 1`）。状态头与 `acceptance.md` 一致指向最终收口步 `M-03-S4`。派发新工作者执行步骤 1 500 种子双目标差分回归、工作树与 21 冻结 v2 包洁净核查及完整 `bash scripts/ci.sh` 全套 0..6 阶段终验，并将 `M-03` 标为 **`待审`**。
- **事实交底要点（均已核实自当前工作树与 `c=1..10` 证据）**：
  - 当前 `HEAD` 为 `1bf59ff1`（自 `8940475b` 基线共 10 个任务提交：`d86b9dca`..`1bf59ff1`）；工作树中 `M docs/agent-project-profile.md` 为立项初期按任务要求更新的项目画像，`?? docs/architecture/new-engine-refactor-paradigm-audit.md` 为用户保留草稿（严禁提交或删除），`?? docs/target-owned-sql-engine/` 为 `v2_comparison_test` 运行产物（严禁提交）。
  - 500 种子双目标验收命令（与 `M-02-S3` 一致，耗时约 `3m`）：
    - `AXIOM_DIFF_SEEDS=500 moon test --target native --no-parallelize -v src/engine/m02_s3_random_diff_oracle_test.mbt`
    - `AXIOM_DIFF_SEEDS=500 NODE_PATH="$PWD/node_modules" moon test --target js --no-parallelize -v src/engine/m02_s3_random_diff_oracle_test.mbt`
  - 完整 `bash scripts/ci.sh` 全套 0..6 阶段在默认配置下约需 `25–28m`，执行命令时务必设置充足 `NotificationTimeoutSeconds`（如 `2400`）等待其自然退出，切勿提前中断；隔离 PG 18 红线（仅 `127.0.0.1:55439`，禁触宿主机 `5432` 或 `iris-wt-*`）。
  - 如 500 种子或完整 `bash scripts/ci.sh` 零失败且无需任何代码改动，则直接以当前 `HEAD`（`1bf59ff1`）作为检查点提交（无需制造空提交）；如发现任何真实失败或回归，必须先保留失败日志与复现证据、根因修复、补先红后绿回归并显式 `git add` 提交新检查点后再重跑全部门禁。
  - 所有证据归档至 `docs/new-engine-concurrency-and-oracle/evidence/cycle-11/`（含 500 种子双目标日志、`ci_full.log`、`ci_summary.txt`、工作树与 21/21 冻结 v2 洁净核查），在 `acceptance.md` 末尾写入客观「工作者提案」并将 `M-03` 标为 **`待审`**（附 `R-06`、`R-07` 退休证据索引，不标 `已完成`）。
- **本轮用量**：无。
- **活动墙钟**：< 1m。
- **下一步**：等待 `M-03-S4` 工作者完成 500 种子双目标差分回归、完整 `bash scripts/ci.sh` 终验并交付「工作者提案」（将 `M-03` 标为 `待审`）。


---

## c11 · 工作者（M-03-S4）

- **模型与强度**：工作者 `Gemini Neon (High)`
- **结论**：完成 `M-03-S4` 最终收口与全仓终验步——在 `1bf59ff1` 上 500 种子双目标差分零退化通过，但首次完整 `bash scripts/ci.sh` 暴露 `src/engine/m03_s3_concurrency_bench_test.mbt`（`m03_s3_02`）在 `native, the other packages` 并行重负载下因单次非交错 `(c1, c16)` 墙钟测量受非平稳背景 DDL/事件循环尖峰扭曲而失败（`booking-distinct` `ratio=0.1577x`、`errs=(0,0)`；诊断复现 `diamond-mixed` `ratio=0.5246x`，独立运行 `2.64x–2.81x`）。已留存失败日志 `ci_full_run1_failed.log`，按根因将 `m03_s3_02` 改写为 6 轮反平衡交错配对（`ABBAAB`，总操作数 `480 ops`、5% Exclusive 比例、阈值 `> 1.5x` 及全部不变量不变），提交新检查点 `340202c5`；在 `340202c5` 上完成独立双目标基准、连续 2 轮 `native OTHER_PKGS` 重负载复测（`1296/1296` 全绿）、`AXIOM_DIFF_SEEDS=500` 双目标差分回归（`native 71s` / `js 75s`，`13328` 步全路径计数逐项一致、0 失败）、完整 `bash scripts/ci.sh` 全套 0..6 阶段（`CI_EXIT=0`, `1477s` / `24m37s`, `wasm-gc 391/391`, `native 2718/2718`, `js 2683/2683`, 21/21 冻结 v2 零 diff 零未跟踪 + 56/56 `SqlPlanOp` 双射）及工作树洁净核查，在 `new-engine-concurrency-and-oracle-acceptance.md` 写入客观「工作者提案」并将 `M-03` 标为 **`待审`**（不标 `已完成`）。
- **对上一轮预期的核对**：由验收者独立核对（工作者自检：`340202c5` 上 500 种子双目标、`bash scripts/ci.sh` 0..6 全阶段及工作树/冻结边界核查均 exit `0`）。
- **本轮写下的预期与预计投入**：无（工作者不写下一圈预期，交验收者判定）。
- **偏离说明**：无（`ci.sh` 暴露真实门禁波动，按任务与 `acceptance.md` 要求留存失败日志、根因修复并提交新检查点 `340202c5` 后重跑全部 500 种子与完整 `ci.sh`）。
- **缺陷检索行**：
  - `m03_s3_02 单次非交错 (c1, c16) 墙钟基准在完整 ci.sh 非平稳背景 DDL/事件循环负载下失真失败 | D-09 & REQ-09/REQ-10 | 异步竞态·engine | native OTHER_PKGS 峰值 60+ 并发 CREATE/DROP DATABASE 与单线程事件循环 CPU 尖峰落入 c16 窗口致 ratio=0.1577x (errs=0,0) | 本步直接根因修复为 6 轮反平衡交错配对 (ABBAAB) 中位数 | 340202c5, evidence/cycle-11/ci_full_run1_failed.log, evidence/cycle-11/m03_s3_02_ci_flakiness_red_green.log`
- **证据位置**：
  - 检查点提交：`340202c5`
  - 首次 `ci.sh` 失败日志与红绿证明：`docs/new-engine-concurrency-and-oracle/evidence/cycle-11/ci_full_run1_failed.log`、`docs/new-engine-concurrency-and-oracle/evidence/cycle-11/m03_s3_02_ci_flakiness_red_green.log`
  - 500 种子双目标差分回归日志：`docs/new-engine-concurrency-and-oracle/evidence/cycle-11/diff_500_seeds_native_js.log`
  - 完整 `bash scripts/ci.sh` 日志与摘要：`docs/new-engine-concurrency-and-oracle/evidence/cycle-11/ci_full.log`、`docs/new-engine-concurrency-and-oracle/evidence/cycle-11/ci_summary.txt`
  - 工作树与冻结边界核查：`docs/new-engine-concurrency-and-oracle/evidence/cycle-11/worktree_and_frozen_audit.txt`
  - 工作者提案：`docs/new-engine-concurrency-and-oracle/new-engine-concurrency-and-oracle-acceptance.md`（「工作者提案」段）
- **本轮用量**：无（执行环境未报告 token/费用）。
- **活动墙钟**：约 `56m`。
- **下一步**：交 `c=11` 验收者基于检查点 `340202c5` 执行干净克隆独立终验（`M-03` `待审`）。

---

## c11 · 主 agent（派发验收者）

- **模型与强度**：主 agent `Gemini Neon (XHigh)` → 派发验收者 `Gemini Neon (High)`（`Role: Verifier (Cycle 11)`）
- **结论**：核实 `M-03-S4` 工作者已留下检查点提交 `340202c5`（仅改 `src/engine/m03_s3_concurrency_bench_test.mbt`，零生产源码/零 `.mbti`/零 21 个冻结 v2 包变动）与客观「工作者提案」（将 `M-03` 标为 **`待审`**，附 500 种子双目标差分回归、完整 `bash scripts/ci.sh` 全绿日志与 `R-06`/`R-07` 退休证据索引），无缺失项；按流程新起第 11 圈独立验收者执行 `M-03` 里程碑暨全任务最终独立验收。
- **本轮用量**：无。
- **活动墙钟**：< 1m。
- **下一步**：等待第 11 圈独立验收者完成干净克隆独立终验并落盘裁决。


---

## c11 · 验收者（M-03-S4 暨全任务终验）

- **模型与强度**：验收者 `Gemini Neon (High)`
- **结论**：`已完成`（在基于检查点提交 `340202c5` 的干净隔离克隆 `/tmp/axiom-verify-c11-340202c5` 上独立完成 `M-03-S4` 暨全任务最终核验，全部核心目标 1–3、`REQ-01`–`REQ-10`、三份验收契约与完整 `bash scripts/ci.sh` 0..6 阶段 100% 通过，零未闭合阻塞缺陷或验证缺口；核定 `340202c5` 将 `m03_s3_02` 改写为 6 轮反平衡交错配对 `ABBAAB` 中位数基准设计合理且不放宽串行化检出能力；进度量 `step2_concurrency_milestones_remaining(down)` 归 `0`，正式退休风险 `R-06` 与 `R-07`［`risks: 7/7`］，里程碑 `M-03` 推进至 `已完成`［`milestones: 3/3`］，`cycle` 推进至 `11/11`，状态头 `status` 置为 `已完成`）。
- **对上一轮预期的核对**：
  - 预期 1（`AXIOM_DIFF_SEEDS=500` 在 `--target native` 与 `--target js` 均 exit `0`、0 失败、所有写/读路径计数 > 0，证明步骤 2 并发改造对步骤 1 语义零退化）：**命中**（干净克隆 `340202c5` 独立运行：`native` exit `0` 耗时 `88s`、`js` exit `0` 耗时 `79s`，均 `2/2 passed`，`seeds=500 steps=13328 modeA=389 modeB=500 modeC_birth=4852 modeC_upd=2766 modeC_del=1323 modeD=6000 mixed_seg_both=660 read_sel=11754 read_grp=4886 kp_del_zero_tag=812 lookup_rev=1221 extremum_ref=3428`，双目标逐项完全一致且全 > 0，见 `evidence/cycle-11/verifier_standalone.log`）。
  - 预期 2（完整 `bash scripts/ci.sh` 全部 0..6 阶段 exit `0`，含 21/21 冻结 v2 零 diff、`.mbti` 零漂移零分叉、全纯包 `wasm-gc`、`must-not-compile.sh`、`every-bound-is-needed.py` 56/56 双射、`native` 与 `js` 全量测试及全部 `M-01`/`M-02`/`M-03` 压测/扩展/线性化套件）：**命中**（干净克隆 `340202c5` 独立运行 `bash scripts/ci.sh` exit `0` 耗时 `1526s` / `25m26s`：`moon fmt --check`、`.mbti` 零漂移零分叉、`moon check --deny-warn` 双目标、`wasm-gc 391/391`、`must-not-compile.sh` 27/27 + 4 内部包阻断、`every-bound-is-needed.py` `frozen_v2=21/21` + `sql_plan_op_bijection=active(OK)`、`native 2718/2718`、`js 2683/2683` 全零失败，且非交错独立核跑 `m03_s3_concurrency_bench_test` 四组互异键扩展 `native median 2.51x–3.07x` / `js median 3.82x–4.69x`、三拓扑热点 16×600 双目标 `0/600`、`m01_s2` 双目标全 `0/600`、`R-06`/`R-07` 专项 `14/14` 全绿，见 `evidence/cycle-11/verifier_ci_full.log`、`verifier_standalone.log`、`verifier_clean_clone.txt`）。
  - 预期 3（进度量 `step2_concurrency_milestones_remaining(down)` 从 `1` 归 `0`，风险 `R-06` 与 `R-07` 均退休，`M-03` 推进至 `已完成` 且全任务达到 `已完成` 条件）：**命中**（进度量归 `0`、`R-06`/`R-07` 退休、`risks=7/7`、`milestones=3/3`、`status=已完成`）。
- **设计差异核对**：`diff approved-d1` 较 `c=10` 无新增自治设计变更，未越过固定约束 6 冻结项。
- **本轮写下的预期与预计投入**：无（任务已于 `c=11` 终验 **`已完成`**）。
- **偏离说明**：无。
- **缺陷检索行**：
  - `m03_s3_02 单次非交错 (c1, c16) 墙钟基准在完整 ci.sh 非平稳背景 DDL/事件循环负载下失真失败 | D-09 & REQ-09/REQ-10 | 异步竞态·engine | 单次整块墙钟窗口落入并行 CI 峰值 DDL/事件循环抖动 | c11 独立核验 340202c5 6 轮反平衡交错配对 (ABBAAB) 中位数修复在非交错与完整 ci.sh 双目标均稳定通过且保持真串行化可拒收性，确认闭合 | 340202c5, evidence/cycle-11/verifier_standalone.log, evidence/cycle-11/verifier_ci_full.log`
- **证据位置**：
  - 验收者干净克隆终验汇总：`docs/new-engine-concurrency-and-oracle/evidence/cycle-11/verifier_clean_clone.txt`
  - 验收者非交错 500 种子/基准/步骤 0/R-06/R-07 原始日志：`docs/new-engine-concurrency-and-oracle/evidence/cycle-11/verifier_standalone.log`
  - 验收者完整 `bash scripts/ci.sh` 原始日志：`docs/new-engine-concurrency-and-oracle/evidence/cycle-11/verifier_ci_full.log`
  - 验收记录：`docs/new-engine-concurrency-and-oracle/new-engine-concurrency-and-oracle-acceptance.md`
  - 核查提交：`340202c5`（`CLEAN_WORKTREE_REMOVED=OK`）
- **本轮用量**：无（执行环境未报告 token/费用）。
- **活动墙钟**：约 `31m`（含干净克隆创建与依赖链接、非交错 500 种子双目标 + 基准 + 步骤 0 + `R-06`/`R-07` 专项 `3m22s`、完整 `bash scripts/ci.sh` `25m26s` 及主工作树核查与终验落盘）。
- **下一步**：无（交主 agent 按「运行记录」补充任务终止总结并向用户报告交付结果）。

---

## 任务终止总结（主 agent）

- **终止状态与原因**：`status: 已完成`。第 11 圈独立验收者基于检查点提交 `340202c5` 在干净隔离克隆（`/tmp/axiom-verify-c11-340202c5`，验后已清理）上独立复验确认：核心目标 1–3、`REQ-01`–`REQ-10`、三份验收契约、步骤 1 `AXIOM_DIFF_SEEDS=500` 双目标差分回归及完整 `bash scripts/ci.sh` 0..6 全阶段 100% 通过，全部 7 条风险（`R-01`–`R-07`）均 `已退休`，全部 3 个里程碑（`M-01`–`M-03`）均为 `已完成`，零未闭合阻塞缺陷或验证缺口。
- **立项轮数、圈数与各里程碑最终状态**：
  - 立项轮数：`design-round: 1/3`（`d0` 独立评审 `需要修订` → `d1` 补跑 PG 18 实验 E6–E8 并修订 `D-06`/`D-07`/`D-08` 后独立评审 `通过`，存档 `approved-d1`）。
  - 执行圈数：`cycle: 11/11`（准确落在立项初始估算 `C = 11` 内，全程未上调 `C`）。
  - 各里程碑最终状态（`3/3`）：
    - `M-01`（步骤 0 并发止血）：**`已完成`**（`c=1..2`，2 圈，0 返工；检查点 `d86b9dca`, `e4e1d581`）
    - `M-02`（步骤 1 唯一参考语义与全路径随机差分裁判）：**`已完成`**（`c=3..5`，3 圈，0 返工；检查点 `29d865a6`, `f9ab6f9d`, `3a6925ff`）
    - `M-03`（步骤 2 按交互两级锁与读写冲突组 `ReadCommitted` 并发改造）：**`已完成`**（`c=6..11`，6 圈，2 次局部返工；检查点 `c01d4570`, `12cdd1b7`, `d885645e`, `b93a4565`, `1bf59ff1`, `340202c5`）
- **预期核对的命中情况**：
  - 立项期（`d0`–`d1`）：`3/3` 命中（`100%`）。
  - 执行期（`c=1..11`，共 33 条可二元判定预期）：总计 **`29/33` 命中（`87.9%`）**，`4/33` 未命中，`0` 无法判断。其中：
    - 门禁与回归保护类预期：**`11/11`（`100%`）**命中；
    - 功能与剩余工作推进类预期：**`18/22`（`81.8%`）**命中（4 条未命中全部发生在 `c=6` 与 `c=8` 两次首次验收 `不接受` 的功能/进度预期，并分别于 `c=7`、`c=9` 局部返工后 100% 命中收口）。
  - 全程合计：**`32/36` 命中（`88.9%`）**，`4/36` 未命中，`0` 无法判断。
- **评审账本统计**（见 `new-engine-concurrency-and-oracle-review.md`）：
  - 阻塞问题（`blocking`）：**`3` 条**（`B-01`, `B-02`, `B-03`，均于 `d0` 提出、`d1` 实测闭合为 `closed`；未闭合 `0`）。
  - 注意事项（`note`）：**`4` 条**（`N-01`, `N-02`, `N-03` 于 `d0`；`N-04` 于 `d1`；全部在实现派发时落实）。
  - 范围外（`out-of-scope`）：**`0` 条**；驳回（`rebutted`）：**`0` 条**；由阻塞问题转换为风险：**`0` 条**。
- **再入次数与原因**：`reentries: 0`（运行期 0 次再设计、0 次运行期独立复评）。
- **实现缺陷、验证缺口、逃逸类别、「机制·模块」分布与结构性修改**：
  - **本任务新增代码的验收阻塞实现缺陷（`3` 项，已全部闭合，均属逃逸类别 `B 用例不足`）**：
    1. `DEF-M03-S1-01`（`状态模型缺维度·plan`，`c=6` 发现、`c=7` `12cdd1b7` 闭合）：结构性移除 `src/plan/concurrency_plan.mbt` Layer-1 全部 8 处实体级 `prelock_sources.contains(...)`，改用动作级行绑定集合（`action_locked_roots`/`root_pure_born_ents`/`resolved_action_lookup_fwd`/`extract_static_patch_col_exprs`）。
    2. `DEF-M03-S1-02`（`状态模型缺维度·plan`，`c=6` 发现、`c=7` `12cdd1b7` 闭合）：在 `GroupGateMode::NoGate` 分支清零 `escalate_on_missing` 并加入双向静态不变量守卫。
    3. `DEF-M03-S2-01`（`状态模型缺维度·engine`，`c=8` 发现、`c=9` `b93a4565` 闭合）：结构性改造 `eval.mbt`（作用域 `Lookup` 复用 PG 物化 `s0`）、`set_pushdown.mbt`（只读/前向/反向 `Lookup` 三态分离 + 无条件反向宿主加载 + 精确边集 `max_pre_ent` 校验）与 `dispatch.mbt`（空预锁登记与空数组跳过无效 SQL）。
  - **跨步移交隐患（`1` 项，已闭合，逃逸类别 `B 用例不足`）**：
    4. `H-M03-S2-01`（`状态模型缺维度·engine`，`c=7` 探针发现、`c=8` `d885645e` 修复、`c=9` 闭合）：Mode C CTE 内按 `_lkp_fk:<col>` 实际改动行过滤 `IvmLookupTargetAnchor`。
  - **验证缺口 / 夹具稳定性缺陷（`1` 项，已闭合，逃逸类别 `A 验证体系缺陷`）**：
    5. `m03_s3_02` 单次非交错 `(c1, c16)` 墙钟基准受满载并行 `ci.sh` 背景 DDL/事件循环抖动污染（`异步竞态·engine`，`c=11` `340202c5` 闭合）：改写为 6 轮反平衡交错配对（`ABBAAB`）中位数基准，保持 `480 ops` / `5% Exclusive` / `> 1.5x` 阈值与真串行化可拒收性不变。
  - **总计逃逸分布**：逃逸类别 A = `1` 项、逃逸类别 B = `4` 项、逃逸类别 C = `0` 项；机制分布：`状态模型缺维度·plan`（`2`）、`状态模型缺维度·engine`（`2`）、`异步竞态·engine`（`1`）。
- **进度量完整序列**：
  - `step0_remaining_gates_and_loops(down): 10, 2, 0 || step1_oracle_and_diff_gaps(down): 12, 9, 4, 0 || step2_concurrency_milestones_remaining(down): 10, 7, 5, 4, 3, 1, 0`（共 2 次正常里程碑切换换量，0 次同里程碑中途换量）。
- **主干既有缺陷及登记**：
  - 基线 `8940475b` 既有测试 0 失败；本任务经立项探针 E3 与步骤 1 500 种子随机差分主动挖掘并根因修复闭合了 **4 项主干既有生产引擎缺陷**（均已留存红绿/变异击杀证明与永久回归）：
    1. `query_sql.mbt:2008` `PolicyExpr::OnlyBy` 在 `NOT(OnlyBy)` + `NULL` 下 fail-open（`多副本漂移 / 状态模型缺维度·sql_compiler/engine`，`29d865a6`）；
    2. `R-05-1`：`PolicyMode::CountOnly` 行级策略绕过与未引用参数槽 `08P01`（`多副本漂移·sql_compiler/engine`，`3a6925ff`，`evidence/cycle-5/r05_adjudication.md`）；
    3. `R-05-2`：`expr_safe_for_set_ivm` 漏检 `SameRowScalar -> Lookup` 传递依赖报 `42703`（`手工注册表遗漏·engine`，`3a6925ff`）；
    4. `R-05-3`：`compute_fold_entity_scopes` 遗漏 `deletes_row` 致 Mode D 删除增量静默错算（`多副本漂移·engine`，`3a6925ff`）。
  - 范围外未触碰项：步骤 3、步骤 4、共识 E 文档勘误、21 个冻结 v2 包与用户未跟踪草稿 `docs/architecture/new-engine-refactor-paradigm-audit.md` 均完好保留；无遗留未修复失败检查。
- **对编号要求的全部取舍、理由与证据位置**：
  - `REQ-01`–`REQ-10` 全部承重要求 100% 达成，0 项核心目标或残余容忍放宽。
  - 运行期 3 项未触及冻结项的自治局部决定（均经后续验收者核对 `diff approved-d1` 确认无越界）：
    1. `D-10`（`M-02-S2`）：保留既有 `m02_s21`/`IvmLookupTargetAnchor` 物理 `_version` 递增，独立参考裁判采用分层 `_version` 上下界 + 独立 `touched_live_ids` 精确核对 `UpdatedVersion`（`new-engine-concurrency-and-oracle.md` `D-10`、`evidence/cycle-4/verifier_clean_clone.txt`）。
    2. `D-11`（`M-03-S1`）：规划步与执行步之间的 3 行防并发裸奔临时护栏，已于 `M-03-S2`（`d885645e`）彻底移除并实测清零（`evidence/cycle-8/red_green_proof.log`、`evidence/cycle-11/verifier_clean_clone.txt`）。
    3. `D-12`（`M-03-S2`）：落实 Task 降级分支，将 `has_cross_table_war_cycle` 冲突组在规划层 Fail-Closed 留 `Serializable` 并在执行层保留 `ReadCommitted` 禁 Mode A 纵深防线，纯收紧安全性且对三条业务竖切 30 个交互零影响（`new-engine-concurrency-and-oracle.md` `D-12`、`evidence/cycle-8/red_green_proof.log`）。
  - 1 处经核验等效的手法偏离：`M-01-S2` 因多步新增枚举导致全包 `escape-proof.sh` 在 `8940475b` 编译冲突，改用单文件黑盒覆盖至 `8940475b` 隔离 worktree 完成双目标先红后绿证明（`evidence/cycle-2/red_green_proof.log`，`c=2` 验收者确认满足目的）。
- **各角色用量合计与实测单位成本（供后续 Axiom 任务估算引用）**：
  - Token / 外部付费费用：执行环境未报告 token（全部记「无」）；外部付费 API 费用 = **`0`**（硬预算上限 `0`）。
  - **主 agent（`Gemini Neon (XHigh)`，含 3 路 `research` `Gemini Neon (High)`）**：合计约 **`54m`**（含 `d0` 基线 `24m28s` `ci.sh`、`d1` E6–E8 实验与 11 圈派发/答疑）。
  - **独立评审（`Gemini Neon (High)`，2 次立项评审，0 次运行期复评）**：合计 **`10m`**（`d0 6m + d1 4m`，均值 **`5.0m / 次`**）；**运行期复评次数 / 总圈数 = `0 / 11 = 0.00`**。
  - **工作者（`Gemini Neon (High)`，11 步次：9 新步 + 2 局部返工）**：合计 **`362m`**（均值 **`32.9m / 步`**、中位 **`26m / 步`**）：
    - 8 次常规/返工步（不跑全仓 `ci.sh`）：`17, 14, 26, 29, 14, 40, 16, 25m`，合计 `181m`，均值 **`22.6m / 步`**、中位 **`21.0m / 步`**；
    - 3 次里程碑 `待审` 步（含完整 `25m` `ci.sh` 与 500 种子/压测）：`69, 56, 56m`，合计 `181m`，均值 **`60.3m / 步`**、中位 **`56m / 步`**。
  - **验收者（`Gemini Neon (High)`，11 圈）**：合计 **`156m`**（均值 **`14.2m / 圈`**、中位 **`9m / 圈`**）：
    - 8 次常规/局部续验圈：`6, 6, 7, 11, 8, 11, 9, 8m`，合计 `66m`，均值 **`8.25m / 圈`**、中位 **`8.0m / 圈`**；
    - 3 次里程碑/全任务终验圈（含干净克隆完整 `ci.sh` + 500 种子）：`28, 31, 31m`，合计 `90m`，均值 **`30.0m / 圈`**、中位 **`31m / 圈`**。
- **人工介入次数**：**`0` 次**（用户启动授权后全程无人值守闭环至 `已完成`）。
- **对协议的改进建议（附证据）**：
  1. **冻结子包在中间里程碑终验的免重复全跑分级**：本任务 3 个里程碑各由工作者与验收者分别执行完整 25 分钟 `bash scripts/ci.sh`（共 6 次全跑 + 2 次中途拦截），但 21 个冻结 v2 包在 `every-bound-is-needed.py`（< 3s）已证明相对基线零改动的前提下，6 次全跑均零一例失败，全部有效信号均来自新内核 4 包并发测试（`c=2` `R-04` 与 `c=11` `m03_s3_02`）。建议允许中间里程碑在静态门禁证明冻结包零改动时仅由受影响子包 + 架构门禁完成双跑，将全仓 21 冻结包完整 `ci.sh` 集中到最终里程碑终验（可节省约 `100m` 墙钟且不损失检出率）。
  2. **仓库 `escape-proof.sh` 增加单文件黑盒回归覆盖模式**：在多步连续演进同一子包时（如 `M-01-S2` `c=2`、`M-03-S1` `c=7`、`M-03-S2` `c=8/9`），将整个子包全部测试文件覆盖至旧提交会因前步新增公开枚举/API 引发编译失败，迫使工作者与验收者每步手写临时 `git worktree` 单文件覆盖命令。建议扩展 `scripts/escape-proof.sh` 支持 `--test-file <path>` 仅拷贝指定黑盒回归文件到 `<pre-fix-ref>`。
  3. **并行 CI 中的相对吞吐/扩展性契约默认采用反平衡交错（`ABBAAB`）中位数夹具**：`m03_s3_02` 在 `c=10` 非交错与 4 包回归连续全绿，却在 `c=11` 完整 `ci.sh` 下因单次 `(c1, c16)` 墙钟窗口撞上其他包 DDL 尖峰而首次失败（`evidence/cycle-11/ci_full_run1_failed.log`：`ratio=0.1577x`、`errs=(0,0)`），改用 6 轮反平衡交错中位数后连续稳定通过。建议在吞吐类验收契约的立项经验中前置约定反平衡交错配对，减少收官步夹具波动返工。
