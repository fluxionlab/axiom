# 设计评审账本

跨轮追加，不覆盖。类别：blocking（阻塞）、note（注意事项）、out-of-scope（范围外）。状态：open、closed、rebutted、note。

| id | 轮次 | 类别 | 攻击对象 | 后果或内容 | 状态 | 处置说明 |
|---|---|---|---|---|---|---|
| B-01 | d0 | blocking | D-07 | 单锚树 None 组锁与同组 GroupExclusive 互斥失效，且 ReadCommitted 下 0 行锚预锁/子行反查缺乏阻断语义。同类检查范围：D-07 三态组锁判定、D-08.2/D-08.5 锚覆盖与根出生/子行反查交互。后果：单锚树中若同时存在 None 交互与 GroupExclusive 交互（如根 MatchBorn 或全表扫），EXCLUSIVE 表锁不阻塞 None 交互；且 Shared 模式下子行反查预锁返回 0 行后，Layer 0 新快照可命中并发新出生子行并按 子行->锚行 逆序加锁导致 40P01 死锁或 EPQ 超卖，核心目标 3 不可达并引发 M-03-S1/S2 协议返工。 | open | |
| B-02 | d0 | blocking | D-07 | D-07 第 3 点规定锁序 AnchorPrelocks -> Step 1c 与现行源码 src/plan/analysis.mbt:627-633 写入 G_tbl 的 caller_locked_ents (Step 1c) -> full_fp 拓扑序直接倒置。同类检查范围：所有含 reverify_caller_in_tx / caller_policy / caller_guards 的交互及 src/engine/dispatch.mbt:5868 FOR SHARE 加锁路径。后果：如 booking_vertical_slice_test.mbt 中 ord(bk_member) < ord(bk_slot)，若先跑 AnchorPrelocks 锁 bk_slot 再跑 Step 1c 锁 bk_member，与从 bk_member 起锁的并发事务形成确定性 40P01 死锁，违反核心目标 3 并导致 M-03-S1/S2 预锁方案返工。 | open | |
| B-03 | d0 | blocking | D-08 | D-08 第 1/7 条『按完整 WW∪RW∪WR 无向连通分量整组切换/留 Serializable』与第 7 条『按列级有向依赖图 SDG 有向冲突环收紧条件 4』逻辑自相矛盾，且 D-06.1 将已由 _Gate_Erasure_ 互斥的 erase_subject 直接混入无向冲突图并与 D-08.1 联动会锁死所有含 SubjectErasurePlan 的业务域。同类检查范围：D-06 冲突图节点/边构造、D-08.1 隐式入口排除与 D-08.7 整组切换/SDG 环判定优先级。后果：不同无向连通分量间恒为零边、同分量整组留 Serializable 时 SDG 环收紧恒为死代码，直接与 REQ-08 冲突并导致 M-03-S1 隔离级推导 Pass 无法自洽实现（方案返工）。 | open | |
| N-01 | d0 | note | D-04 | 核查 src/sql_compiler/query_sql.mbt:2006-2020 发现 PolicyExpr::OnlyBy 参数缺失/未映射时返回 FALSE，在 NOT(OnlyBy) 下亦会翻转成 TRUE（fail-open）；修补时除 Some(slot) 改为纯等值外，未绑定分支亦须返回 NULL::boolean（Kleene UNKNOWN）。 | note | |
| N-02 | d0 | note | D-03 | MoonBit 1.0 可选具名参数语法为 ~（如 retry_base_delay_ms~ : Int32 = 5，见 src/engine/types.mbt:541）；且 8 处重试循环各含 begin_transaction、事务体、commit 三类冲突 continue 分支（共 24 处，不含 outbox_timer.mbt:2665 的 need_root_retry），实现时需全部接入 sleep_retry_backoff。 | note | |
| N-03 | d0 | note | D-05 | scripts/test-in-parts.sh 禁止 #skip 且新内核禁在 src/driver/ 外加 FFI；src/driver/pg_common.mbt:512 已跨 native+js 导出 @driver.get_env，M-02-S3 可用环境变量（如 AXIOM_DIFF_SEEDS 默认 100、验收设 500）实现 100/500 种子切换。 | note | |

## d0 独立评审结论：需要修订

- **进入方式**：首次立项的评审（`status: 立项中`，`design-round: 0/3`）
- **评审四条件逐条核验**：
  1. **无未反驳阻塞问题**：**未通过**（新增 3 项阻塞问题 `B-01`、`B-02`、`B-03`，均集中于步骤 2 的 `D-07` 与 `D-08`/`D-06`）。
  2. **核心目标契约与编号要求确立方式**：**通过**（3 份核心目标契约字段齐全，残余容忍与 Task 价值判断一致，B/C 类人口与裁定口径清楚；步骤 0 与步骤 1 方案 `D-01`–`D-05` 经源码逐项核验扎实，仅记 3 条注意事项 `N-01`–`N-03`）。
  3. **真实切片运行、单位成本、估算与硬预算**：**通过**（`evidence/d0/pg_experiments.txt` 与 `baseline_and_slices.txt` 给出 7 样本中位单位成本 `3.32s/测试文件`、差分 `123ms/种子` 及 E1/E3/E4/E5 实测，`C = 11` 估算假设清晰，硬预算独立列明）。
  4. **风险消除方式与首里程碑竖切**：**通过**（立项期义务 `R-01`–`R-03` 已以真实 PG 18.7 实验退休，`R-04`–`R-07` 各有清晰消除路径与分支，`M-01` 为端到端竖切片）。
- **源码实核关键证据**：
  - 步骤 0：`src/engine/erasure.mbt:760,1138-1163,1456-1474`、`src/engine/dispatch.mbt:4082,4209-4236`、`src/engine/outbox_timer.mbt:2372,2408-2465`、`src/engine/causal_external_process.mbt:509,790,1187,1381,2113-2139,2554-2611`、`src/driver/moon.pkg` 与 `scripts/every-bound-is-needed.py` 均证实 `D-01`/`D-02`/`D-03` 可行，零列门锁表对 `scan_canary_across_public_schema` 零列扫描，`moonbitlang/core/async` 可直接引入 `src/engine/moon.pkg`。
  - 步骤 1：`src/engine/dispatch.mbt:5890-6019`、`src/sql_compiler/query_sql.mbt:1987-2025` 与 `src/sql_compiler/issue_64_65_66_sql_test.mbt` 证实 `D-04`/`D-05` 方向正确（附 `N-01`/`N-03` 供实现参考）。
  - 步骤 2：核查 `src/plan/analysis.mbt:522-645,987-1250`、`src/engine/dispatch.mbt:5600-5880`、`src/engine/booking_vertical_slice_test.mbt:250-450` 后确认 `B-01`（单锚树 `None` 与 `GroupExclusive` 不互斥 + `ReadCommitted` 0 行预锁/子行反查竞态死锁）、`B-02`（`AnchorPrelocks -> Step 1c` 与 `G_tbl` 的 `caller_locked_ents -> full_fp` 拓扑序倒置）与 `B-03`（无向连通分量整组留 `Serializable` 与 SDG 有向环收紧条件 4 自相矛盾，及 `erase_subject` 混组问题）必须在立项期修订闭环。
- **结论**：**`需要修订`**（`design-round` 推进至 `1/3`，交主 agent 按「再设计」修订 `B-01`、`B-02`、`B-03` 后复审）。
