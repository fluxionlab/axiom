# 设计评审账本

跨轮追加，不覆盖。类别：blocking（阻塞）、note（注意事项）、out-of-scope（范围外）。状态：open、closed、rebutted、note。

| id | 轮次 | 类别 | 攻击对象 | 后果或内容 | 状态 | 处置说明 |
|---|---|---|---|---|---|---|
| L-01 | d0 | blocking | D-05 / R-01 / M-02 | ComputationContext 封装方案存在三处未验证/相互冲突缺口，将在 M-02.2 触发接口返工并破坏既有 Custom/异步测试：（1）D-05.4 与 M-02 引用了不存在的错误变体 RuntimeError::DerivedFieldViolation（src/runtime/pkg.generated.mbti:30 实为 DerivedFieldWriteForbidden）；（2）D-05.4 规定 CustomHandle 向用户 CustomComputationHandlers 一律注入 read_only_user_guard=true 拒绝全部写入，但既有 Derived Entity/Relation 级 Custom 句柄（realtime_dict_custom_contract_test.mbt:962 DcMirror、994 DcCustomLink；scoped_sequence_contract_test.mbt:1462 CeAudit；state_machine_contract_test.mbt:1676 SmAlert）必须向其自身声明归属的 Entity/Relation 写入并返回 Mutations(emitted)，须改为按 ComputationTarget 归属作用域放行自有目标或提供声明式变更载体；（3）R-01 提前标已退休但遗漏两类调用面：keyed_projection.mbt:1753 直接调 ctx.tx.query 执行关系表 FOR UPDATE 点查，以及 async_computations 四个回滚测试（async_concurrency_and_retry_test.mbt:931,1490、async_lifecycle_test.mbt:1363、async_cleanup_test.mbt:1495）在 async_return 回调中通过 comp_ctx.storage 写 RetryAudit。同类检查范围：全部 169 处 src/runtime/ 外 ctx.storage/ctx.tx 调用点（含 Custom Entity/Relation 与 async_return 测试）。 | open | |
| L-02 | d0 | blocking | C-03 / R-04 | 契约定义缺陷（概念 2）：reference/check_c03_ergonomics_chaining_hygiene.mjs:190 的 jargonRe 遗漏了当前代码树中 ~90 处真实的内部周期决策/缺陷单代号（D-C2-01..D-C14-02 共 78 处、BUG-C3-01/BUG-C5-01..03 共 9 处、DEF-C5- 前缀 4 处），且包含生产非测试源码（src/runtime/read_query.mbt:187,509,586,693 与 src/runtime/controller.mbt:2675）。按当前正则，C03-10/C03-11 会在残留 ~90 处内部代号的情况下虚假通过，直接违反 Task 价值判断 1（非测试与测试注释内部代号残余容忍度均为 0），且 R-04 提前标为已退休。须扩展 jargonRe 覆盖 D-C\d+-\d+、BUG-[A-Z]\d+(?:-\d+)?、DEF-(?:[A-Z]\d+-)?\d* 等全部同类内部编号并重跑 d1 切片与资格化（同时保留 SHA-256、IEEE-754、UTF-16、N-1 等合法技术术语）。 | open | |
| L-03 | d0 | blocking | D-03 / C-01 | Every/Any 持久化双计数器 __axiom_bool__: 的迁移缓存失效遗漏了单一权威清理入口 src/migration/recompute_executor.mbt:1597-1613 的 clear_computation_internal_cache_in_tx（当前统一清理 __axiom_agg_item__:、__axiom_sum__:、__axiom_avg__:、__axiom_rt__:、__axiom_ext__:、__axiom_kp_key__:、__axiom_kp_src__:，并被单事务重算与 Keyset 分批重算统一调用）。D-03 与 C01-09（check_c01_perf_routing_locks.mjs:209-218）仅提及/检查 src/migration/set_backfill.mbt，遗漏 clear_computation_internal_cache_in_tx：若未纳入后者，Global 或无法下推 SQL 的 Every/Any 经迁移重算/接管后会残留旧 __axiom_bool__: 计数器导致增量漂移且 C01-09 虚假通过。须在 D-03 明确 clear_computation_internal_cache_in_tx 与 set_backfill.mbt 双点同步策略，并在 C01-09 同时校验两处。 | open | |
| N-01 | d0 | note | D-01 | 实现 REQ-01（EventDepSpec.interaction_names）时，同步核对三处联动：src/migration/manifest.mbt:642 encode_event_dep_spec 序列化、src/core/schema.mbt:1546 validate_event_deps 校验、src/computations/deps_common.mbt:1688 event_matches_any_dep 运行时匹配过滤。 | note | |
| N-02 | d0 | note | D-04 / C-02 | 现有 FieldPatchExpr::AddDecimal 参数名为 field~ : String（src/core/pkg.generated.mbti:525），建议 SubDecimal/AddInt/SubInt 保持 field~ 一致并同步补齐 ScalarExpr::If 在 CheckConstraint SQL DDL 与 migration/manifest.mbt 中的编解码；另 C02-02 仅以文本检测 Decimal b.is_zero()，实现时须同步覆盖 patch_eval.mbt:172,178,301,307 的 Float/Int 除零（由 C02-03 patch_eval_div_mod_zero_parity 兜底验证）。 | note | |
| N-03 | d0 | note | D-06 | src/migration/ 中除 recompute_executor.mbt:3532 与 keyset_batch.mbt:856 外，recompute_executor.mbt:3804 与 keyset_batch.mbt:1252 的 backfill takeover 存量状态合法性检查也仅匹配了 StateMachine，建议一并补齐 RecordStateMachine（并注意 RecordStateMachine 状态存于宿主列而非 __axiom_sm__: 字典键）。 | note | |
| N-04 | d0 | note | C-03 | check_c03_ergonomics_chaining_hygiene.mjs:128-139 的 C03-04 将 external_process.mbt、scheduled_trigger.mbt 与 controller.mbt 拼接检查，而 controller.mbt 原先已含 after_propagation_before_finalize；建议在修订 C-03 时顺手收紧 C03-04 分别校验 external_process.mbt 与 scheduled_trigger.mbt 均调用了有界链深传播入口。 | note | |

## d0 首次立项独立评审结论

- **结论**：**`需要修订`**（`design-round: 0/3 -> 1/3`，`status` 保持 `立项中`）
- **四项评审条件核验**：
  1. **无未反驳阻塞问题**：**未满足** — 新增 3 项基于源码与全仓扫描实测的阻塞问题（`L-01`、`L-02`、`L-03`），另有 4 项非阻塞注意事项（`N-01..N-04`）。
  2. **核心目标契约与全称编号要求确立方式**：**部分未满足** — 3 份契约结构完整且残余容忍与 Task 一致，但 `C-03`（`C03-10`/`C03-11` `jargonRe`，见 `L-02`）与 `C-01`（`C01-09`，见 `L-03`）存在导致虚假通过的契约定义缺口。
  3. **真实切片运行、单位成本与估算**：**已满足** — 独立复跑 `count_progress.mjs` 核实 `total_members=42, pass=0, fail=42, unknown=0, polish_contract_gaps=42`（与 `evidence/d0/*` 一致）；基线 `bc7f700`、5 样本单位成本、Perceus 原生直跑与 `C=8`（硬预算单独列明）均完整成立。
  4. **风险清单与首个竖切里程碑**：**部分未满足** — `M-01` 为有效端到端竖切片，但 `R-01`（见 `L-01`）与 `R-04`（见 `L-02`）在存在实质缺口的情况下提前标为 `已退休`；须在 `d1` 闭合 `L-01..L-03` 并重跑受影响契约切片与资格化后复审。
- **独立核验证据摘要**：
  - 复跑 `node docs/axiom-v2-final-polish/reference/count_progress.mjs` -> `C-01: 0/15`, `C-02: 0/16`, `C-03: 0/11`, `polish_contract_gaps=42`。
  - 源码核验 `src/runtime/pkg.generated.mbti:30`（`DerivedFieldWriteForbidden`，无 `DerivedFieldViolation`）、`src/computations/realtime_dict_custom_contract_test.mbt:962,994`、`src/computations/scoped_sequence_contract_test.mbt:1462`、`src/computations/state_machine_contract_test.mbt:1676`、`src/computations/keyed_projection.mbt:1753`、`src/async_computations/async_concurrency_and_retry_test.mbt:931,1490`、`src/async_computations/async_lifecycle_test.mbt:1363`、`src/async_computations/async_cleanup_test.mbt:1495`。
  - 全仓 `src/**/*.mbt` 扩展内部代号扫描证实当前 `jargonRe` 漏掉 `D-C2-01..D-C14-02`（78 处）、`BUG-C3-01/BUG-C5-01..03`（9 处）、`DEF-C5-`（4 处），含生产文件 `src/runtime/read_query.mbt:187,509,586,693` 与 `src/runtime/controller.mbt:2675`。
  - 源码核验 `src/migration/recompute_executor.mbt:1597-1613`（`clear_computation_internal_cache_in_tx` 为全仓内部字典前缀唯一权威清理入口）。
