# `erase_subject` 留下专用交互事件实体中属于该主体的行

```escaped-defect
issue: #23
tier: full
mechanism: admission-policy
module: runtime
lanes: pg, facade-e2e
status: closed
fix-commit: 3dc7203
```

## Escaped defect

- 症状：交互声明了 `Interaction.event_entity_name`（专用事件实体，带 `interaction_name`、`user_id`、`payload_json`、`created_at` 等交互事件列）时，`Controller::erase_subject` 在 `Erase` 与 `Pseudonymize` 下都不处理该实体中属于主体的行；同一主体在默认 `_InteractionEvent_` 中的行被删除。同样地，交互自身声明 `auto_erase_subject` 时，同事务的尾部擦除也不处理专用事件实体中该主体此前的行。
  - 专用事件实体自身在 `user_id` 上声明 `@pii` 时（在 `03b0194` 之后发现），主体的事件行先被事实路径处理：`Pseudonymize` 把 `user_id` 换成假名后，事件行路径匹配不到它（payload 不含主体 id 时），行以假名留存且不计入 `interaction_events_erased`；`Erase` 直接删除行，也删掉了尾部擦除应当保留的在途事件行，且不计入 `interaction_events_erased`；`Pseudonymize` 的尾部擦除把在途行的 `user_id` 改成假名。
  - `84a132a` 把主体的事件行整体划给事件行路径之后（在 `84a132a` 之后发现），这些行失去了事实路径的全部副作用：
    - 专用事件实体在自身列上声明 `@pii` 的 `ExternalBlobRef` 时，主体的事件行被删除，blob 却留在 blob 存储中；
    - `PiiErasureHook` 收不到这些行的擦除前快照，`SubjectErasureReport.records` 中该实体的 `affected_rows` 为 0；
    - 删除不产生可传播的变更事件：`before_commit` / `after_commit` 收不到，专用事件实体上的数据型派生停在旧值。自身未声明 `@pii` 的专用事件实体自 `03b0194` 起同样如此。
    - schema 自己声明默认事件实体 `_InteractionEvent_` 并在其上声明 `@pii` 时，同样的四项在 `84a132a` 之后缺失（本条的效果维度普查发现）。
- 证据：`src/dedicated_event_entity_erase_test.mbt` 在修复前断言失败：
  - 独立擦除：控制组 `_InteractionEvent_` 剩 `["u2"]`，专用事件实体剩 `["u1", "u2"]`，期望 `["u2"]`；
  - 尾部擦除：专用事件实体中 `u1` 的行为 `[("rec_1", "Ping"), ("rec_5", "Forget")]`，期望只剩在途的 `[("rec_5", "Forget")]`。
  - 输出：`docs/axiom-honoured-declarations/evidence/cycle-2/red-dedicated-event-entity-{native,js}.txt`。
  - 自身声明 `@pii`：独立 `Pseudonymize` 剩 `["Ping|ANON-U1", "Ping|u2"]`，期望 `["Ping|u2"]`；独立 `Erase` 的 `interaction_events_erased` 为 1，期望 2；尾部 `Erase` 剩 `["Ping|u2"]`，期望 `["Forget|u1", "Ping|u2"]`；尾部 `Pseudonymize` 剩 `["Forget|ANON-U1", "Ping|ANON-U1", "Ping|u2"]`（`docs/axiom-honoured-declarations/evidence/cycle-3/red-dee-pii-{native,js}.txt`；验收者探针 `evidence/cycle-2/acceptance/acceptor-probes.txt`）。
  - 副作用（`dc66cee` 上）：`src/interaction_event_row_erasure_effects_test.mbt` 的 20 个测试全部断言失败。事件行与同构事实行的对照中，事件行的 blob 仍在存储中而事实行的已回收（`true != false`）；无匹配 `@pii` 列的事件行被删除后，派生计数为 1，期望 0（尾部擦除为 2，期望 1）。输出：`docs/axiom-honoured-declarations/evidence/cycle-5/red-event-row-effects-{native,js}.txt`；三棵树上的探针：`evidence/cycle-3/acceptance/acceptor-probes-blob.txt`、`evidence/cycle-4/review/review-probes.txt`、`evidence/cycle-5/probes-rerun.txt`。
- 层：runtime。
- 根因（机制，而不是看得见的失败）：`erase_subject_in_tx` 的 Phase D.1 只查找并删除 `@core.interaction_event_entity_name` 一个实体。派发写事件行时用的是 `interaction.event_entity_name`（`controller.mbt` 的事件行插入），即交互事件的存放位置是按交互声明的，而擦除只认默认位置：两处对「交互事件存在哪里」各有一份推导。另外，尾部擦除用来保留在途事件行的 `skip_event_id` 只有 id，不带实体，无法表达「专用实体中的这一行」。专用事件实体自身声明 `@pii` 时，同一行又被两条路径各自处理（多副本漂移）：Phase B 的事实路径按 `@pii` 声明先执行、不看 `skip_event`；Phase D.1 的事件行路径按 `user_id` / `payload_json` / `result_ids_json` 匹配、看 `skip_event`。两者没有约定谁拥有这些行，Phase B 的写入改变或删除了 Phase D.1 依赖的行。`84a132a` 约定了归属，却没有消除「两套实现」本身：一行被擦除时产生哪些效果（擦除前快照、blob 回收、`records` 计数、可传播的变更事件），仍由认领它的那套实现决定，而事件行路径只有删除这一项。同一机制第三次出现时，根因才落到结构上：效果应当只由行的类别决定，并且只实现一次。
- 最近的现有测试（路径；没有则写「无」和应负责的 lane）：
  - `src/runtime/v21_post_commit_auto_erase_internal_test.mbt`（尾部擦除保留在途 `_InteractionEvent_` 行）；
  - `src/runtime/v2_compliance_secret_pii_test.mbt` 的 `internal zero-residue` 部分（擦除后 `_InteractionEvent_` 无残留）。
  - 两者都只用默认事件实体。专用事件实体只在 `src/core/non_wildcard_subscribers_test.mbt` 中出现，那里只测订阅者推导，不跑擦除。应负责的 lane：facade-e2e + pg。
  - `src/runtime/v21_erase_subject_compliance_test.mbt`（`ExternalBlobRef` 的回收、hook 快照与上下文）只用事实实体与事实关系，不经事件行。
- 逃逸证明（escape-proof 命令与结果）：上述最近测试在修复前提交 `97ebe47` 上为 green（`escape-nearest-tests-pre-fix.txt`）。修复后插桩普查：只有本次新增的测试在擦除中遇到专用事件实体（`req10-census-erase.txt`）。
  - 副作用一项：`84a132a` 的红证明、`ci.sh` 与 `03b0194`、`84a132a` 两次修复所带的用例都只断言行的最终状态与 `interaction_events_erased`，没有任何一个观察 blob 存储、hook、`records`、提交的变更事件或派生值；`ci.sh` 在 `dc66cee` 上全绿（`docs/axiom-honoured-declarations/evidence/cycle-3/acceptance/ci-dc66cee.txt`）。
- 逃逸类别与子类：B2 缺实例。
- 类别依据：擦除对交互事件的测试机制正常，缺的是「交互事件存放位置」这一维度中专用事件实体这个成员，以及「事件实体自身是否声明 `@pii`」「payload 是否含主体 id」「独立 / 尾部擦除」这些维度。`03b0194` 之后最初补的 `@pii` 用例 payload 为空、只断言主体 id 不在 `user_id` 中（会被假名化后留存的行满足）、不含尾部擦除，没有判别力，已由下表的有判别力用例取代。前两次修复（`03b0194`、`84a132a`）的普查维度都只描述「哪些行、最终去留如何」，缺「行被擦除时产生的全部效果」这一维度；按维度逐项断言最终状态的做法因此两次漏检，本次改为对同构事实实体的差分对照。
- 要补的覆盖（层、推导方法、目标文件）：facade-e2e + pg，`src/dedicated_event_entity_erase_test.mbt`。人口从 `Interaction.event_entity_name` 的取值派生：默认实体（对照）与专用实体；× {`Erase`, `Pseudonymize`} × {独立擦除, 尾部擦除} × {SQLite, PostgreSQL}。
- 类别普查（修复后；B）：

  | 事件存放位置 | 独立擦除 | 尾部擦除（保留在途行） |
  |---|---|---|
  | 默认 `_InteractionEvent_` | covered（既有测试 + 本文件的对照） | covered（既有测试 + 本文件的对照） |
  | 专用事件实体 | covered | covered |
  | 专用事件实体且自身声明 `@pii`（payload 不含主体 id） | covered：`Erase` 与 `Pseudonymize` 都删除主体行、计入 `interaction_events_erased`，断言全部剩余行（区分删除与假名化后留存） | covered：`Erase` 与 `Pseudonymize` 都保留在途行原样（`user_id` 未被替换），删除主体此前的行 |

  `@pii` 一行的 payload 含主体 id 的情形由事件行路径的 `payload_json` 匹配覆盖，修复前后结果相同（以一次性探针在修复前后各执行一次确认）。人口之外：`EventSource` 写入的事件实体（`es.entity_name`）不是由 `Interaction.event_entity_name` 指名的事件实体，不在本条的范围内，未核查。

  效果维度（`src/interaction_event_row_erasure_effects_test.mbt`）。人口：事件实体的三种声明方式 × 事件行是否匹配该实体声明的 `@pii` 列 × {独立, 尾部} × {`Erase`, `Pseudonymize`} × {SQLite, PostgreSQL}；每格观察行的去留、提交的变更事件、`before_commit` 批次、派生计数、blob 存储、hook 快照与 blob 清单、`records` 条目、计数字段。

  | 事件实体 | 事件行的类别 | 独立擦除 | 尾部擦除 |
  |---|---|---|---|
  | 专用事件实体，自身声明 `@pii`（含 `ExternalBlobRef` 列） | 匹配 `@pii` 列 | covered：与同构事实实体逐项对照，两种模式 | covered：同左，另断言在途行及其 blob 原样保留 |
  | 专用事件实体，自身未声明 `@pii` | 无匹配列 | covered：`Delete` 被传播、派生计数归位、无快照、blob 不进入回收清单、无 `records` 条目 | covered（无报告可观察，其余同左） |
  | 专用事件实体，`@pii` 声明在事件行未填的列上 | 无匹配列；另有一行只经该 `@pii` 列属于主体（事实行处理） | covered：同上一行；`records` 条目只计事实行 | covered |
  | schema 声明的默认 `_InteractionEvent_`，自身声明 `@pii`（含 `ExternalBlobRef` 列） | 匹配 `@pii` 列 | covered：blob 回收、快照、`records` 条目、计数字段；`Delete` 被传播（派生计数归位、交给 `before_commit`、提交），两种模式 | covered：blob 回收、快照，在途行及其 blob 原样保留；`Delete` 被传播，两种模式 |
  | 框架默认的 `_InteractionEvent_` | 无匹配列 | covered（既有测试）：删除、不传播，行为不变 | covered（既有测试） |

  schema 声明的默认事件实体中匹配 `@pii` 列的事件行，其 `Delete` 被传播。任务设计（`docs/axiom-honoured-declarations/axiom-honoured-declarations.md`）第 2 节「REQ-03 的口径」的人口最初只写了专用事件实体，这一格在实现中澄清（`docs/axiom-honoured-declarations/retro.md`），后写入该节：「`_InteractionEvent_` 行的处理不变」以任务基线 `7a476fd` 为参照，基线上这类行经事实路径处理、变更事件传播；`84a132a` 曾把它改成不传播。在三棵树上执行的探针输出见 `evidence/cycle-5/probes-rerun.txt`。

- red-first 证明（修复后；命令与结果）：
  - `bash scripts/escape-proof.sh --target native src 97ebe47 'dedicated event entity erase*'`：`ESCAPE-PROOF: red [test-failure]`，失败均在专用事件实体的断言上（控制组断言在它之前，已通过）；`--target js` 相同（`evidence/cycle-2/red-dedicated-event-entity-*.txt`；该次运行时该过滤器下另有 2 个无判别力的 `@pii` 用例，后已删除）。
  - `bash scripts/escape-proof.sh --target {native,js} src e5fdf95 'dedicated event entity with @pii erase*'`：`ESCAPE-PROOF: red [test-failure]`，8/8 失败：独立 `Pseudonymize` 落在剩余行断言（假名化后留存），独立 `Erase` 落在 `interaction_events_erased` 断言，两种尾部擦除落在在途行断言（`evidence/cycle-3/red-dee-pii-{native,js}.txt`）。
  - 在修复后的树上 `'dedicated event entity*'` 的 native 与 js 均为 `ESCAPE-PROOF: green`，12/12（`evidence/cycle-3/green-dee-*.txt`）。
  - `bash scripts/escape-proof.sh --target {native,js} src dc66cee 'interaction event row erasure effects*'`：`ESCAPE-PROOF: red [test-failure]`，20/20 失败。8 个对照测试与 4 个默认事件实体测试落在 blob 存储断言上，4 个无匹配列的测试与 4 个默认事件实体的传播测试落在派生计数断言上（`evidence/cycle-5/red-event-row-effects-{native,js}.txt`）。修复后同一过滤器 20/20 通过（`evidence/cycle-5/ci-b0f4ff3.txt`）。
  - `bash scripts/escape-proof.sh --target {native,js} src 84a132a 'interaction event row erasure effects*matched @pii event rows on a schema-declared default event entity'`：`ESCAPE-PROOF: red [test-failure]`，4/4 失败，都落在派生计数断言上（独立 `1 != 0`，尾部 `2 != 1`）。参照提交 `84a132a` 是把这一行为从传播改为不传播的那个提交（`evidence/cycle-5/red-declared-default-propagation-{native,js}.txt`）。
  - 新增测试的判别力另以 8 个单点变异检验：每个变异至少使一个测试在对应的断言上失败（`evidence/cycle-5/mutation-qualification.txt`）。
- 最小 schema 复现（下游报告时必填）：不适用。本缺陷起初是读码推断（擦除后专用事件实体中属于该主体的行是否留存），按任务要求先复现，在本仓库最小 schema 上复现。
- 依赖缺陷（仅 C2）：不适用。

## 修复

- runtime：Phase D.1 对默认 `_InteractionEvent_` 与 `schema.interactions` 中出现的每个 `event_entity_name` 逐一执行同一套匹配（`user_id`、`payload_json`、`result_ids_json`）与删除；删除的事件 id 继续供给幂等缓存擦除。当时专用事件实体中的删除与 `_InteractionEvent_` 行一样不传播；这一点已由 `3dc7203` 改为传播（见本节最后一条）。
- runtime：`erase_subject_in_tx` 的 `skip_event_id : String?` 改为 `skip_event : (String, String)?`（事件实体名, id），尾部擦除传入 `(interaction.event_entity_name, ev_id)`。私有函数，公开接口不变。
- runtime（`84a132a`）：主体的交互事件行由事件行路径单独拥有。新增 Phase A.0，在任何写入之前按擦除开始时的行值解析全部事件实体中属于主体的行（匹配规则不变），并把这些行（含 `skip_event` 指名的在途行）从 Phase A / B 的事实路径中排除；Phase D.1 删除 Phase A.0 解析出的行并计入 `interaction_events_erased`。于是不论专用事件实体是否自身声明 `@pii`，主体的事件行在两种模式下都被删除，在途行原样保留，与 `_InteractionEvent_` 行的处理相同。专用事件实体中未被事件行规则匹配、但经其它 `@pii` 路径属于主体的行，仍由事实路径处理。
- runtime（`3dc7203`，取代上一条的「事件行路径单独拥有」）：实体行的擦除只有一处实现。`erase_subject_in_tx` 先给主体的每一行定类别，两个输入都在任何写入之前取得：该行匹配到的、实体自身声明的 `@pii` 列（`matched_columns`），以及它是否按交互事件规则属于主体（`is_interaction_event`）；在途事件行不进入任何处理。随后所有行经过同一个循环，每项效果只由类别决定：
  - 操作：交互事件行在两种模式下都删除；其它行 `Erase` 删除、`Pseudonymize` 改写；
  - 计数字段：交互事件行计入 `interaction_events_erased`，其它行计入 `fact_rows_erased` / `fact_rows_pseudonymized`，每行只计一次；
  - 擦除前快照、blob 回收、`records` 条目：恰好是有匹配 `@pii` 列的行；
  - 变更事件：与事实行的变更事件同等对待（同事务传播、交给 `before_commit`、提交后交给 `after_commit`）；唯一的例外是 `_InteractionEvent_` 中没有匹配 `@pii` 列的行，其删除照旧不传播。
  原先独立的事件行删除循环（Phase D.1）已删除。`SubjectErasureReport` 的 `records`、`fact_rows_erased`、`fact_rows_pseudonymized`、`interaction_events_erased` 加了字段注释，写明上述分工。公开接口不变。
