# 设计评审账本

跨轮追加，不覆盖。类别：blocking（阻塞）、note（注意事项）、out-of-scope（范围外）。状态：open、closed、rebutted、note。

| id | 轮次 | 类别 | 攻击对象 | 后果或内容 | 状态 | 处置说明 |
|---|---|---|---|---|---|---|
| B-01 | d0 | blocking | D-07 | 单锚树 None 组锁与同组 GroupExclusive 互斥失效，且 ReadCommitted 下 0 行锚预锁/子行反查缺乏阻断语义。同类检查范围：D-07 三态组锁判定、D-08.2/D-08.5 锚覆盖与根出生/子行反查交互。后果：单锚树中若同时存在 None 交互与 GroupExclusive 交互（如根 MatchBorn 或全表扫），EXCLUSIVE 表锁不阻塞 None 交互；且 Shared 模式下子行反查预锁返回 0 行后，Layer 0 新快照可命中并发新出生子行并按 子行->锚行 逆序加锁导致 40P01 死锁或 EPQ 超卖，核心目标 3 不可达并引发 M-03-S1/S2 协议返工。 | closed | d1: 修订 D-07.2/D-07.3 与 D-08.2/D-08.5：单锚树 None 组锁收紧为组级三条件（全组零 Exclusive、零根出生 MatchBorn/MatchKeyOrBorn、零子行反查），否则整组配 _Gate_Group_ 表走 Shared/Exclusive；ReadCommitted 下子行反查 0 行或锚预锁 locked_count < expected_count 立即回滚并升级 EXCLUSIVE 表锁重跑（不进 Layer 0），经 PG 18 实验 E7 验证 20 轮 153 次升级 0 死锁 0 超卖（evidence/d1/pg_d1_experiments.txt）。 |
| B-02 | d0 | blocking | D-07 | D-07 第 3 点规定锁序 AnchorPrelocks -> Step 1c 与现行源码 src/plan/analysis.mbt:627-633 写入 G_tbl 的 caller_locked_ents (Step 1c) -> full_fp 拓扑序直接倒置。同类检查范围：所有含 reverify_caller_in_tx / caller_policy / caller_guards 的交互及 src/engine/dispatch.mbt:5868 FOR SHARE 加锁路径。后果：如 booking_vertical_slice_test.mbt 中 ord(bk_member) < ord(bk_slot)，若先跑 AnchorPrelocks 锁 bk_slot 再跑 Step 1c 锁 bk_member，与从 bk_member 起锁的并发事务形成确定性 40P01 死锁，违反核心目标 3 并导致 M-03-S1/S2 预锁方案返工。 | closed | d1: 修订 D-07.4 与 M-03-S1/S2：废弃分离的 AnchorPrelocks -> Step 1c 两段锁，合并为唯一 Unified Ordered Pre-Lock Phase（PreLockSet = AnchorEntities ∪ CallerStaticEntityColTargets ∪ DeletableFkParents），严格按 G_tbl.entity_lock_order 升序、ReadCommitted 下统一 FOR NO KEY UPDATE/FOR UPDATE（禁 FOR SHARE），Step 1c 跳过已预锁实体重复加锁，经 PG 18 实验 E8 验证 member->slot 16 并发 320 次 0 死锁 0 偏差（evidence/d1/pg_d1_experiments.txt）。 |
| B-03 | d0 | blocking | D-08 | D-08 第 1/7 条『按完整 WW∪RW∪WR 无向连通分量整组切换/留 Serializable』与第 7 条『按列级有向依赖图 SDG 有向冲突环收紧条件 4』逻辑自相矛盾，且 D-06.1 将已由 _Gate_Erasure_ 互斥的 erase_subject 直接混入无向冲突图并与 D-08.1 联动会锁死所有含 SubjectErasurePlan 的业务域。同类检查范围：D-06 冲突图节点/边构造、D-08.1 隐式入口排除与 D-08.7 整组切换/SDG 环判定优先级。后果：不同无向连通分量间恒为零边、同分量整组留 Serializable 时 SDG 环收紧恒为死代码，直接与 REQ-08 冲突并导致 M-03-S1 隔离级推导 Pass 无法自洽实现（方案返工）。 | closed | d1: 修订 D-06.2/D-06.4 与 D-08 两层无矛盾结构：erase_subject 由 _Gate_Erasure_ EXCLUSIVE vs SHARE 表锁在快照前完全互斥隔离（实验 E6 验证 with_gate=true sum_v=1 零写偏序），在机械校验覆盖的前提下不作为混组阻断节点；D-08 明确分两层（第一层：无非表锁隔离 Serializable 入口且全组满足 D.1-D.6 的冲突组整组切 ReadCommitted；第二层：对未整组通过的组内，以不动点迭代剔除与 Serializable 核心构成含 >=2 条 rw 边有向环［覆盖 2-环与 3-环 G-SIb］或 WW 冲突的交互，解救无环单实体原子写交互，消除逻辑矛盾）。 |
| N-01 | d0 | note | D-04 | 核查 src/sql_compiler/query_sql.mbt:2006-2020 发现 PolicyExpr::OnlyBy 参数缺失/未映射时返回 FALSE，在 NOT(OnlyBy) 下亦会翻转成 TRUE（fail-open）；修补时除 Some(slot) 改为纯等值外，未绑定分支亦须返回 NULL::boolean（Kleene UNKNOWN）。 | note | |
| N-02 | d0 | note | D-03 | MoonBit 1.0 可选具名参数语法为 ~（如 retry_base_delay_ms~ : Int32 = 5，见 src/engine/types.mbt:541）；且 8 处重试循环各含 begin_transaction、事务体、commit 三类冲突 continue 分支（共 24 处，不含 outbox_timer.mbt:2665 的 need_root_retry），实现时需全部接入 sleep_retry_backoff。 | note | |
| N-03 | d0 | note | D-05 | scripts/test-in-parts.sh 禁止 #skip 且新内核禁在 src/driver/ 外加 FFI；src/driver/pg_common.mbt:512 已跨 native+js 导出 @driver.get_env，M-02-S3 可用环境变量（如 AXIOM_DIFF_SEEDS 默认 100、验收设 500）实现 100/500 种子切换。 | note | |
| N-04 | d1 | note | D-07/D-08 | 在 M-03-S1 构造 PreLockSet(I) 时注意：build_table_write_graph 对 GroupAggregate/Extremum 添加了 source_entity -> host_ent 边（导致 ord(child) < ord(anchor)）；D-08.3 要求任何归属锚行的子行均须在持有锚行之后才加锁，因此静态检查应保证受锚覆盖的非锚子表不会因 CallerStaticEntityColTargets 被排进 PreLockSet(I) 且先于其锚行加锁（否则须走 GroupExclusive 或 Fail-Closed 留 Serializable）。 | note | |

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


## d1 独立评审结论：通过

- **进入方式**：首次立项的评审（`status: 立项中`，`design-round: 1/3`，核对 `diff design-d1`）
- **上一轮 `open` 阻塞项逐条复核**：
  - **`B-01`（`D-07`）**：**核验成立（维持 `closed`）**。`D-07.2` 将单锚树免组锁（`None`）收紧为组级三条件（单锚树同锚闭合、全组零 `GroupExclusive`、全组零根出生 `MatchBorn`/`MatchKeyOrBorn` 且零子行反查），否则整组配 `"_Gate_Group_<id>" ()` 走 `Shared`/`Exclusive`，消除同组 `None`/`Exclusive` 互斥失效；`D-07.3` 明确 `ReadCommitted` 下子行反查返回 0 行或统一预锁 `locked_count < expected_count` 时立即 `ROLLBACK` 释放已持锁并单次升级 `EXCLUSIVE` 表锁重跑（无原地锁升级死锁），且由静态检查保证升级目标门锁表恒存在；PG 18 实验 E7（`rounds=20 deadlocks=0 oversells=0 escalations=153`，`evidence/d1/pg_d1_experiments.txt`）证实其有效性。
  - **`B-02`（`D-07`）**：**核验成立（维持 `closed`）**。`D-07.4` 废弃 `AnchorPrelocks -> Step 1c` 两段式加锁，合并为唯一 `Unified Ordered Pre-Lock Phase`（`PreLockSet = AnchorEntities ∪ CallerStaticEntityColTargets ∪ DeletableFkParents`），严格按 `(G_tbl.entity_lock_order ASC, id COLLATE "C" ASC)` 加锁、`ReadCommitted` 组内统一用 `FOR NO KEY UPDATE`/`FOR UPDATE`（禁 `FOR SHARE`），Step 1c 跳过已预锁实体重复加锁，且保留单行无跨行/级联/IVM 路径 0 条额外 `OrderedLateralLockTag`；PG 18 实验 E8（`total=320 conc=16 deadlocks=0 wrong_counters=0`）实测通过。另记非阻塞注意事项 `N-04` 提醒 `M-03-S1` 校验非锚子表不因 `G_tbl` 的 `source -> host` 边被排在锚行之前预锁。
  - **`B-03`（`D-06` / `D-08`）**：**核验成立（维持 `closed`）**。`D-06.2` 明确 `erase_subject` 经快照前 `_Gate_Erasure_` `EXCLUSIVE` vs `SHARE` 表锁与业务事务严格时间互斥（PG 18 实验 E6：`with_gate=false sum_v=2` vs `with_gate=true sum_v=1`），在静态机械校验全覆盖的前提下不阻断业务冲突组切换，漏覆盖则 Fail-Closed 视为混组阻断节点；`D-08` 明确重构为无矛盾两层结构（第一层整组满足 D.1–D.6 切 `ReadCommitted`；第二层仅在未整组通过的组内对满足单实体原子写且与 `S_k` 无 `WW` 冲突的候选交互做 `$G_{\text{SDG}}(C_k)$` 危险环不动点过滤——覆盖 2-环 Write Skew 与 3-环 `G-SIb` 含 `>= 2` 条 `rw` 边的有向环），数学上符合 Fekete/Cahill 混合隔离级可串行化条件且自洽可实现。
- **评审四条件逐条核验**：
  1. **无未反驳阻塞问题**：**通过**（`B-01`、`B-02`、`B-03` 均已验证闭合，无新增阻塞问题；仅记 1 条非阻塞注意事项 `N-04`）。
  2. **核心目标契约与编号要求确立方式**：**通过**（三份契约字段齐全，残余容忍与 Task 价值判断一致，B/C 类人口与裁定口径清楚，`M-03-S1/S2` 同步对齐 `D-06`/`D-07`/`D-08`）。
  3. **真实切片运行、单位成本、估算与硬预算**：**通过**（沿用 `d0` 7 样本中位单位成本与 E1/E3/E4/E5 实测，补充 `d1` E6/E7/E8 PG 18 实测，`C = 11` 估算假设清晰，硬预算独立列明）。
  4. **风险消除方式与首里程碑竖切**：**通过**（`R-01`–`R-03` 已退休，`R-04`–`R-07` 各有明确消除方式与分支，`M-01` 为端到端竖切片）。
- **结论**：**`通过`**（状态头推进至 `status: 实现中`、`next-step: M-01-S1`，存档快照 `approved-d1`，并在 `new-engine-concurrency-and-oracle-acceptance.md` 写入 `M-01-S1` 的验收条件、预期与预计投入）。
