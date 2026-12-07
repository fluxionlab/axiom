# 设计评审账本

跨轮追加，不覆盖。类别：blocking（阻塞）、note（注意事项）、out-of-scope（范围外）。状态：open、closed、rebutted、note。

| id | 轮次 | 类别 | 攻击对象 | 后果或内容 | 状态 | 处置说明 |
|---|---|---|---|---|---|---|
| B-01 | d0 | blocking | D-01 | 两处跨里程碑公共驱动接口缺口：(1) src/driver/traits.mbt 中 DatabaseDriver::commit/rollback 接收 &TransactionConn trait object（MoonBit 不支持向下转型），但 TransactionConn 缺少 tx_id 或连接归属/归还标识，PostgresDriver 多连接并发事务池无法识别并归还对应物理连接；(2) src/driver/types.mbt 中 DriverCapability 缺少 supports_transactions 与 supports_for_update，违反 Task 价值判断第 5 条（FOR UPDATE 行锁与事务能力必须经 DriverCapability 显式建模）。后果：若 M-01 未在 src/driver 冻结前补齐，将在 M-02（storage.atomic FOR UPDATE）与 M-03（AdmissionSnapshot FOR UPDATE、TransactionsUnsupported）被迫破坏性修改跨里程碑公共 .mbti 并返工 M-01。同类检查范围：src/driver/traits.mbt、src/driver/types.mbt 及 SQLite/PostgreSQL 双后端实现。 | closed | d1: 已修订 D-01 与 M-01 Step 1.1：(1) TransactionConn 新增 tx_id() 跨 trait object 精准识别/归还连接并拒绝错归属句柄；(2) DriverCapability 在 M-01 一次性补齐 supports_transactions、supports_for_update 与 check_isolation，消除跨里程碑 .mbti 返工。 |
| B-02 | d0 | blocking | D-04 | 全局状态表名与列结构分裂（多副本漂移）：D-04 第 1 条规定 src/storage/ 的 storage.atomic 全局键读写 _ComputationState_ 表并假定单数值列递增，但仓库现有 src/runtime/scheduler.mbt:3（src/runtime/pkg.generated.mbti:15）已定义并导出 pub let real_dictionary_table_name = "_RealDictionary_"，采用 6 列类型编码结构（key, value_type, value_int, value_float, value_text, value_bytes）且由 Controller::setup 建表，Controller/ActionWriteContext/ConditionCheckContext/ComputationContext::get_global_value 全部读写 _RealDictionary_。后果：M-02 storage.atomic 写入的全局状态与 M-03 及下游 Q-04/Q-05 经 runtime 读写的全局状态完全分裂，必然引发 M-02 与 M-03 跨包表结构及接口返工。同类检查范围：src/storage/ 与 src/runtime/ 全部全局状态建表、读写与原子原语路径。 | closed | d1: 已修订 D-04 与 M-02 Step 2.2：废除 _ComputationState_，将仓库既有 6 列 _RealDictionary_ 建表与读写统一收口至 src/storage/ 作为唯一权威全局状态表（src/runtime/ 保持常量兼容并委托调用），经 evidence/d1/b02_real_dictionary_atomic_pg_probe.log 在 PG 18.4 实测通过原子递增与 FOR UPDATE CAS。 |
| N-01 | d0 | note | D-02 | 实现提示：(1) test_pg_wt_hash() 建议从 cwd 向上定位 moon.mod 所在仓库根计算 realpath FNV-1a，确保子目录运行也与 check_q02_gates.mjs 一致；(2) 隔离库序号 <seq> 不可在 src/driver 生产 .mbt 顶层使用 let mut 或 Ref（会被 check_q02_gates.mjs GLOBAL_MUTABLE_STATE/REGISTRY 拦截），应放在 C stub / JS 侧；(3) 拒绝 5432 端口的测试代码避免字面量 127.0.0.1:5432 以免触发 FORBIDDEN_HOST_PG_TARGET。 | note | |
| N-02 | d0 | note | D-03 | 实现提示：(1) PG 显式传入 rec_<k> 推进 _axiom_id_seq 时使用 GREATEST 防回退，避免较小 k 导致序列回退碰撞主键；(2) Entity.identity 写入应禁止身份列为 NULL（避免 SQL UNIQUE 允许多个 NULL 破坏集合观测语义）；(3) 建表外键拓扑排序对互引外键环预留延后 ALTER TABLE ADD CONSTRAINT 兜底。 | note | |
| N-03 | d0 | note | D-05 | 实现提示：(1) _DispatchIdempotency_ 的 claim 在 PG 上必须用 INSERT ... ON CONFLICT (namespace, idempotency_key) DO NOTHING 检查 rows_affected == 0 再重查，不可裸 INSERT 捕获 23505（否则 PG 事务进入 25P02 中止态导致同事务重查失败）；(2) src/runtime/controller.mbt:623-636 的 evaluate_conditions 当前会吞掉非 AdmissionDenied 错误，M-03 需透传 NestedDispatch、RetryableConflict、RetryableWriteConflict、RequireSerializableRetry；(3) BusinessTransactionScope 可显式提供 rerun_* 拦截入口以无 AsyncLocalStorage 可测地触发 PostCommitRerunError。 | note | |

---

## [Design Round 0 评审结论] 需要修订

- **四项评审条件核验**：
  1. **无未反驳阻塞问题**：**未满足**（新增 2 条 `open` 阻塞项：`B-01` 攻击 `D-01` 的 `TransactionConn` 多连接归属标识与 `DriverCapability` 缺失字段；`B-02` 攻击 `D-04` 的 `_ComputationState_` 与既有 `_RealDictionary_` 全局状态表分裂）。
  2. **核心目标契约齐全、残余容忍一致、全称编号要求确立方式清晰**：**已满足**（契约 1–3 字段齐全，残余容忍与 Task「价值判断」一致，`REQ-09` 由 `check_q02_gates.mjs` + `scripts/ci.sh` 在全量结构派生人口上机检确立）。
  3. **真实切片运行、单位成本、估算与硬预算分离**：**已满足**（已独立复跑 `check_q02_gates.mjs` 得 `passed=7, failed=0, unknown=0, median=4.38 ms/pkg, pg:isolation=39.56 ms` 与 `check_q02_contracts.mjs` 得 `0/18`、`native 43/43 1.26 ms/test`、`js 43/43 3.27 ms/test`；估算 `C=7` 与硬预算清晰分离）。
  4. **风险消除方式、立项期义务已退休、M-01 为竖切片**：**已满足**（`R-01..R-03` 已在 `d0` 经真实实验退休，`R-04..R-06` 均有明确里程碑消除方式与回退分支，`M-01` 为真实 PostgreSQL 双后端驱动端到端竖切片）。
- **结论**：**`需要修订`**（`design-round` 推进为 `1/3`）。请主 agent 在 `再设计（d1）` 中存快照 `design-d1` 后闭合 `B-01`、`B-02`（`N-01..N-03` 仅为实现注意事项，不阻塞通过）。

---

## [Design Round 1 评审结论] 通过

- **上一轮 `open` 阻塞项逐项核验（对照 `diff design-d1` 与源码/实验证据）**：
  - **`B-01`（闭合确认）**：已核验 `D-01` 与 `M-01 Step 1.1` 修订内容并对照 `src/driver/traits.mbt`、`src/driver/types.mbt`：(1) `TransactionConn` 新增 `fn tx_id(Self) -> Int64`（`PostgresDriver` 以 `Map[Int64, PgPooledConn]` 按 `tx_id` 精确归属并归还/销毁物理连接，错归属/已结束句柄显式抛错，零 Perceus 引用环）；(2) `DriverCapability` 在 `M-01` 一次性补齐并冻结 `supports_transactions`、`supports_for_update` 与 `check_isolation`，彻底消除 `M-01`→`M-02`/`M-03` 跨里程碑 `.mbti` 返工。闭合成立。
  - **`B-02`（闭合确认）**：已核验 `D-04`、`M-02 Step 2.2` 修订内容及 `src/runtime/scheduler.mbt:1-120`、`src/runtime/pkg.generated.mbti:15` 与实测证据 `evidence/d1/b02_real_dictionary_atomic_pg_probe.log`：已废除 `_ComputationState_`，将仓库既有 6 列 `_RealDictionary_` 表名常量、建表逻辑与读写/原子原语统一收口至 `src/storage/` 作为唯一权威实现，`src/runtime/` 保持 `real_dictionary_table_name` 导出兼容并委托调用；PG 18.4 最小验证实验已实证 6 列原子递增与 `FOR UPDATE` CAS 通过且无残留测试库。闭合成立。
  - 核验未见新引入阻塞项，亦未将注意事项 `N-01..N-03` 误写入设计文档。
- **四项评审条件核验**：
  1. **无未反驳阻塞问题**：**已满足**（账本 `open` 阻塞项为 `0`，`B-01`、`B-02` 均已实证闭合）。
  2. **核心目标契约齐全、残余容忍一致、全称编号要求确立方式清晰**：**已满足**（契约 1–3 字段齐全，残余容忍与 Task「价值判断」完全一致，`REQ-09` 由 `check_q02_gates.mjs` + `scripts/ci.sh` 在全量结构派生人口上机检确立）。
  3. **真实切片运行、单位成本、估算与硬预算分离**：**已满足**（本轮独立复跑 `check_q02_gates.mjs` 得 `passed=7, failed=0, unknown=0, medianPkgMs=4.96ms, pg:isolation=48.61ms, orphanDbsForWorktree=[]`；估算 `C=7` 与硬预算分离）。
  4. **风险消除方式、立项期义务已退休、M-01 为竖切片**：**已满足**（`R-01..R-03` 已在 `d0` 经真实实验退休，`R-04..R-06` 各有明确消除里程碑与预设分支，`M-01` 为真实 PostgreSQL 双后端驱动竖切片）。
- **结论**：**`通过`**。状态头更新为 `status: 实现中`、`next-step: M-01 Step 1.1`，并在 `docs/axiom-pg-and-transactions/axiom-pg-and-transactions-acceptance.md` 写明 `M-01 Step 1.1` 的「下一步要达成的结果」、可二元判定预期与预计投入。
