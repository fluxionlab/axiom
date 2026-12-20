# `erase_subject` 留下专用交互事件实体中属于该主体的行

```escaped-defect
issue: #23
tier: full
mechanism: admission-policy
module: runtime
lanes: pg, facade-e2e
status: closed
fix-commit: 03b0194
```

## Escaped defect

- 症状：交互声明了 `Interaction.event_entity_name`（专用事件实体，带 `interaction_name`、`user_id`、`payload_json`、`created_at` 等交互事件列）时，`Controller::erase_subject` 在 `Erase` 与 `Pseudonymize` 下都不处理该实体中属于主体的行；同一主体在默认 `_InteractionEvent_` 中的行被删除。同样地，交互自身声明 `auto_erase_subject` 时，同事务的尾部擦除也不处理专用事件实体中该主体此前的行。
- 证据：`src/dedicated_event_entity_erase_test.mbt` 在修复前断言失败：
  - 独立擦除：控制组 `_InteractionEvent_` 剩 `["u2"]`，专用事件实体剩 `["u1", "u2"]`，期望 `["u2"]`；
  - 尾部擦除：专用事件实体中 `u1` 的行为 `[("rec_1", "Ping"), ("rec_5", "Forget")]`，期望只剩在途的 `[("rec_5", "Forget")]`。
  - 输出：`docs/axiom-honoured-declarations/evidence/cycle-2/red-dedicated-event-entity-{native,js}.txt`。
- 层：runtime。
- 根因（机制，而不是看得见的失败）：`erase_subject_in_tx` 的 Phase D.1 只查找并删除 `@core.interaction_event_entity_name` 一个实体。派发写事件行时用的是 `interaction.event_entity_name`（`controller.mbt` 的事件行插入），即交互事件的存放位置是按交互声明的，而擦除只认默认位置：两处对「交互事件存在哪里」各有一份推导。另外，尾部擦除用来保留在途事件行的 `skip_event_id` 只有 id，不带实体，无法表达「专用实体中的这一行」。
- 最近的现有测试（路径；没有则写「无」和应负责的 lane）：
  - `src/runtime/v21_post_commit_auto_erase_internal_test.mbt`（尾部擦除保留在途 `_InteractionEvent_` 行）；
  - `src/runtime/v2_compliance_secret_pii_test.mbt` 的 `internal zero-residue` 部分（擦除后 `_InteractionEvent_` 无残留）。
  - 两者都只用默认事件实体。专用事件实体只在 `src/core/non_wildcard_subscribers_test.mbt` 中出现，那里只测订阅者推导，不跑擦除。应负责的 lane：facade-e2e + pg。
- 逃逸证明（escape-proof 命令与结果）：上述最近测试在修复前提交 `97ebe47` 上为 green（`escape-nearest-tests-pre-fix.txt`）。修复后插桩普查：只有本次新增的测试在擦除中遇到专用事件实体（`req10-census-erase.txt`）。
- 逃逸类别与子类：B2 缺实例。
- 类别依据：擦除对交互事件的测试机制正常，缺的是「交互事件存放位置」这一维度中专用事件实体这个成员。
- 要补的覆盖（层、推导方法、目标文件）：facade-e2e + pg，`src/dedicated_event_entity_erase_test.mbt`。人口从 `Interaction.event_entity_name` 的取值派生：默认实体（对照）与专用实体；× {`Erase`, `Pseudonymize`} × {独立擦除, 尾部擦除} × {SQLite, PostgreSQL}。
- 类别普查（修复后；B）：

  | 事件存放位置 | 独立擦除 | 尾部擦除（保留在途行） |
  |---|---|---|
  | 默认 `_InteractionEvent_` | covered（既有测试 + 本文件的对照） | covered（既有测试 + 本文件的对照） |
  | 专用事件实体 | covered | covered |
  | 专用事件实体且自身声明 `@pii` | covered（Phase B 与 D.1 先后处理，不报错、不留主体 id） | 不适用 |

- red-first 证明（修复后；命令与结果）：
  - `bash scripts/escape-proof.sh --target native src 97ebe47 'dedicated event entity erase*'`：`ESCAPE-PROOF: red [test-failure]`，6 个中 4 个失败，均在专用事件实体的断言上（控制组断言在它之前，已通过）；另 2 个是专用事件实体自身声明 `@pii` 的非退化用例，修复前后都通过（该实体的行在修复前已由 Phase B 按事实实体处理）。`--target js` 相同。
  - 在修复后的树上 native 与 js 均为 `ESCAPE-PROOF: green`（`green-dedicated-event-entity-*.txt`）。
- 最小 schema 复现（下游报告时必填）：不适用。本缺陷是任务 REQ-03 要求「先复现或证伪」的读码推断，在本仓库最小 schema 上复现。
- 依赖缺陷（仅 C2）：不适用。

## 修复

- runtime：Phase D.1 对默认 `_InteractionEvent_` 与 `schema.interactions` 中出现的每个 `event_entity_name` 逐一执行同一套匹配（`user_id`、`payload_json`、`result_ids_json`）与删除；删除的事件 id 继续供给 Phase D.2 的幂等缓存擦除。与 `_InteractionEvent_` 行一样，删除不在擦除中传播。
- runtime：`erase_subject_in_tx` 的 `skip_event_id : String?` 改为 `skip_event : (String, String)?`（事件实体名, id），尾部擦除传入 `(interaction.event_entity_name, ev_id)`。私有函数，公开接口不变。
- 专用事件实体自身声明了 `@pii` 列时，Phase B 先按事实实体处理其行，Phase D.1 随后只处理仍匹配的行；`an event entity with its own @pii column is erased once without error` 在两种模式与两方言上固定这一点。
