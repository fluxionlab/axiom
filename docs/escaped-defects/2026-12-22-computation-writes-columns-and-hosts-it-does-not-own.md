# A computation could write foreign keys, columns of other computations and host rows that its declaration does not give it

```escaped-defect
issue: #23
tier: full
mechanism: admission-policy
module: runtime, core
lanes: contract, facade-e2e, pg, wbtest
status: closed
fix-commit: cc6e9c7
```

本条是写面关闭任务（`docs/write-surface-closure/`，下称「该任务」）的执行结论，对应设计发现 F-17、决定 D-11 (iii)(iv)、D-13 (iv)、D-19，与任务文件 P-22 补充结论 4，在该任务 M-04 第 (6a) 步修复。同机制的既有条目 8 条，加本条 9 条（`grep -l 'mechanism: admission-policy' docs/escaped-defects/*.md`）；按缺陷协议第 5 节，合并时在 PR 描述里点出。

修复与跟踪：按该任务价值判断 P-13，跟踪去向是该任务的设计与评审账本，不开 issue、不在 issue 上评论。

证据目录：`docs/write-surface-closure/evidence/cycle-51/lane-a2/`，下面简写为 `E/`。

## Escaped defect

- 症状：计算经它的上下文写入时，内核核对了「写的是不是它的实体或关系」，没有核对写了哪些列；分组聚合的宿主建行只核对了实体。在 `9174d67` 上，两库：
  1. 目标是实体 `Own` 的计算在建行、改行、按键写入时给出内联外键，就建出了一条关系的连接：这条关系没有计算声明它，或由另一条计算声明。空的外键同样被接受。
  2. 同一个计算写入同一实体上由另一条绑定拥有的列、外部过程的尝试围栏列、定时触发器写的列。
  3. 目标是关系的计算写入该关系上由另一条绑定拥有的属性。
  4. 异步计算同步返回的行、送达后回写的行，经同一组方法写入，1、2 两种同样被接受。
  5. 绑定没有声明 `auto_create_host`，应用的工厂却用自己编的绑定构造出内建的分组聚合：宿主实体里多出一行（F-17 的 E4）。编的键列与声明的不同时，按编的键建行。
  6. 声明了 `auto_create_host` 而键列归别的声明所有（另一条绑定的列、外部过程的围栏列、别的计算声明的关系的外键）：宿主行由这个计算建出，那一列由它写入。
  7. 自定义计算直接调用 `ComputationContext::ensure_group_host_by_key`，给出任意键列与非键列，宿主实体里多出一行（E1）；应用注册的钩子直接调用 `ComputationContext::advance_external_process_fence`，把任一声明过的外部过程的围栏改成任意值（N7）。
- 证据（测试输出）：`E/red/`：`src/computation_write_authorization_test.mbt` 在 `9174d67` 上 49 块失败 26 块，都是断言失败，native 与 js 相同。第 7 种修复后在模块之外编译不过，回归测试无法保留原来的写法；按 P-13，证明是 `9174d67` 上的复现输出（`E/outsider/9174d67.*.txt`：宿主多出 `rogue` 一行、围栏为 999）加签名差异（`E/signature.diff`）。最早的复现：`docs/write-surface-closure/evidence/cycle-17/review-c16/probes-output-native.txt`。
- 层：runtime（`src/runtime/protocol.mbt` 的上下文写方法与 `src/runtime/scheduler.mbt` 的输出应用）；手工序列列的判断在 core（`src/core/schema.mbt`）。
- 根因（机制，而不是看得见的失败）：
  - 写授权散在五个检查函数与调度器自己的一处检查里，各自只看请求的一部分。整体目标的检查只比较实体名，不看列；列的检查只用于单列与多列目标；宿主建行只要求属主是该实体上的一列。
  - 「这一列归谁」在 schema 里已经算好（`Schema::is_derived_field`、关系的绑定），授权没有用它。
  - 宿主建行的条件（`auto_create_host` 与键）取自 handle 收到的绑定，而绑定可以由应用给出，没有对照已编译的 schema。
- 最近的现有测试（路径；没有则写「无」和应负责的 lane）：
  - `src/v2_patch_and_rsm_contracts_test.mbt` 的 `computation_context_encapsulation: unauthorized writes …`：断言越出实体、关系、单列目标的写被拒，两库。没有一例是「实体是自己的、列不是」。
  - `src/computations/v21_ivm_auto_host_and_rsm_cas_test.mbt` 的 `v2.1 Keyed GroupBy auto_create_host full operator matrix`：断言声明了的宿主建行，没有一例是没有声明的。
  - 应负责的 lane：contract 与 facade-e2e（两库）。
- 逃逸证明（escape-proof 命令与结果）：在红测试提交 `aeec576`（`9174d67` 加一个测试文件）的检出上运行，两个最近的测试都是 green（`E/red/9174d67.nearest-*.txt`）：`bash scripts/escape-proof.sh --target native src 9174d67 'computation_context_encapsulation*'`、`bash scripts/escape-proof.sh --target native src/computations 9174d67 'v2.1 Keyed GroupBy auto_create_host*'`。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：既有测试按「写方法 × 目标的记录」取例，断言值与两库都在。缺的维度是请求的内容：列属于哪一类（自己的、外键、别的声明的、框架写的）、宿主的键与多余的列、条件取自声明还是取自应用给的绑定。
- 要补的覆盖（层、推导方法、目标文件）：
  - 场景，两库，只经公开入口：`src/computation_write_authorization_test.mbt`，49 块。每种请求一条越出、一条合法写入；另有传播、异步两条路、应用输出时的错误归属。
  - 穷举：`src/runtime/write_authorization_wbtest.mbt` 第一块。schema 里每条绑定的目标（与没有目标，共 17 个）× 12 个写方法的 13 种写法 × 每个记录 × 列的取法，19,652 个请求，放行 193 个；第 13 个写方法 `set_owned_global_value` 在第二块；放行与否对照一张手写的「目标拥有什么」的表，放行之后再比较库里实际变化的对象是否都在表内。它不经 `is_derived_field` 或规则自己的推导。同一文件另有字典与围栏、属主的副本、拒绝时报出的记录与列、授权之后再改请求、与别的记录共用一张表的记录。
  - 钉住的目标：`src/runtime/computation_declared_target_pinning_test.mbt`；手工序列列：`src/core/accepts_manual_value_test.mbt`（另跑 wasm-gc）。
  - 判别：`E/mutations.py`，结果 `E/mutations.txt`。
- 类别普查（修复后；B）：替计算写入的位置，在 `fix-commit` 上。命令与原始输出在 `E/census.txt`，结构检查在 `E/p1/p1.txt`。

  | 位置 | 规则在哪里查 | 状态 |
  |---|---|---|
  | `ComputationContext` 的 13 个写方法（`src/runtime/protocol.mbt`） | 每个方法开头，写入与记账之前；请求先复制 | covered：场景与穷举；逐个去掉都被抓到 |
  | 调度器应用 `RecordPatch`、`Value`（`apply_record_patch_in_tx`、`apply_computation_output`） | 应用之前一次；拒绝转成 `ComputationFailed`，带计算 id、列与记录 | covered：场景末段 |
  | `hard_delete_host_in_tx` | 只有一个调用方 `apply_record_patch_in_tx`，删行就是写 `_isDeleted_`，由那里查 | covered：场景「deletes the row」 |
  | `ensure_entity_row_by_key_in_tx` | 只有一个调用方 `ensure_group_host_by_key` | covered |
  | 内建分组聚合建宿主（`src/computations/agg_common.mbt` 两处） | 经 `ensure_group_host_by_key` | covered：按 `id`、按列各有合法的一例；越出的各例走按列的一处，两处调用同一个方法 |
  | 外部过程推进围栏（`src/async_computations/external_process.mbt`） | 经 `advance_external_process_fence`，请求只能是声明的过程、它的宿主与围栏列 | covered：规则的直接用例；既有的外部过程测试是合法写入 |
  | 异步计算同步返回与送达回写的行（`src/runtime/scheduler.mbt`、`src/async_computations/engine.mbt`） | 经上下文的写方法 | covered：场景四块 |
  | 迁移重算替计算写入的 11 个声明（`src/migration/`） | 经同一条规则 | covered：第 (6c) 步修复，`2026-12-22-migration-writes-what-a-computation-does-not-own.md` |
  | 内部状态键与 `ComputationContext::schedule_timer` | 不在这条规则的请求里 | debt：该任务 M-04 第 (6b) 步 |

- red-first 证明（修复后；命令与结果）：
  - 修复前：`TMPDIR=<暂存目录> RED=aeec576 bash docs/write-surface-closure/evidence/cycle-51/lane-a2/red.sh` → native 与 js 都是 `Total tests: 49, passed: 23, failed: 26`，`ESCAPE-PROOF: red [test-failure]`；通过的 23 块是对照，名单在 `E/red/summary.txt`。
  - 修复后：同一文件逐字节不变，49 块全部通过，native 与 js；其余新文件见 `E/green/summary.txt`。
  - 修复：`authorize_computation_write`（`src/runtime/write_authorization.mbt`）由已编译的 schema 与钉住的目标判定一个写请求，是唯一的推导；五个旧检查与调度器的那处检查删去。`ensure_group_host_by_key` 与 `advance_external_process_fence` 加能力参数。工厂构造与按声明注册的 handle 钉住声明的值；报告别的列集的状态机钉住去重后的列表。
- 最小 schema 复现（下游报告时必填）：不适用（该任务的评审查出）。最小 schema 在 `src/computation_write_authorization_test.mbt` 与 `E/outsider51.py`。
- 依赖缺陷（仅 C2）：不适用。
