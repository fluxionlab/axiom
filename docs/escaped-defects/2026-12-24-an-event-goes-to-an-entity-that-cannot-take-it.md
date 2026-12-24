# An event goes to an entity that cannot take it

```escaped-defect
issue: #31
tier: full
mechanism: compile-validation
module: core
lanes: compile
status: closed
fix-commit: 28bb3a51
```

证据目录：`docs/write-surface-closure/evidence/dead-declarations/`，下文写作 `E/`。升级时怎么改见 `docs/write-surface-closure/upgrade-notes.md` 第 7.1 节。

## Escaped defect

- 症状：`Interaction.event_entity_name` 与 `EventSource.entity_name` 可以指向装不下事件的实体，编译通过。缺列、另有必填列的，派发时失败；类型不合的，PostgreSQL 上失败，SQLite 上存成别的值，不报错；行或列由计算写的，派发与计算两边都写同一行。
- 证据（测试输出）：`E/before.txt` 的 `Y`、`N`、`Z` 各行。
- 层：core（`Schema::compile`）。
- 根因：运行时按固定的四列写事件行（`interaction_name`、`user_id`、`payload_json`、`created_at`），这份约定只在写入的代码里，编译只核对实体存在。
- 修法：编译按同一份约定核对名字、类型、可空、别的必填列，以及实体不是视图、不是合并实体、行与这几列不由别的声明写。事件源不要求有这四列，只核对它有的。交互报 `InvalidInteraction`，事件源报 `InvalidEventSource`，指明缺哪一列或哪一列不合。
- 最近的现有测试：`src/core/core_test.mbt` 的 `namespaced identifiers accepted on EventSource/Interaction…`；行为一侧是 `src/dedicated_event_entity_erase_test.mbt`。
- 逃逸证明：`bash scripts/escape-proof.sh src/core cb308808 'namespaced identifiers accepted on EventSource*'` → `ESCAPE-PROOF: green`（`E/proofs.txt`）。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：用到专用事件实体的测试都照约定写齐四列，没有一处写错过。
- 要补的覆盖：`src/core/declarations_without_effect_refused_test.mbt` 的两个 `the event entity of …`，native、js、wasm-gc。逐列换类型、去掉、改成不可空，与派发能写进去的类型对照。
- 类别普查：由内核自己写行、而实体由应用声明的只有这两处。`_InteractionEvent_`、任务表、`_Outbox_`、`_ScheduledTrigger_` 由内核建表，不由应用声明。
- 修复引出的缺陷（检查时发现，合入之前改正，`748f8a29`）：误拒。自己的事件实体把 `user_id` 声明为非空，每次派发都带用户的，一直能用，修复后编译不过。非空本来就是用来挡没有用户的派发的。
  1. 改法：放行。只有交互或事件源是触发器的目标时拒绝，那里永远没有用户，错误写明是哪个触发器。
  2. 覆盖：同一个 core 测试文件的 `an event entity may want a user, unless a trigger makes the event`；`src/declaration_wrongly_refused_test.mbt` 核对没有用户的派发报类型化的非空错误、什么都不写，两库，交互与事件源，非空写在列上或写成约束。
  3. red-first：`bash scripts/escape-proof.sh --target <native|js> src/core c9c166ec 'an event entity may want a user*'` → `ESCAPE-PROOF: red [test-failure]`，1 个全部失败，两端。
- 修复引出的缺陷之二（检查时发现，合入之前改正，`800d19d5`）：误拒。`Ephemeral`、`TelemetryStream` 与不留事件行的 `Get`，事件根本不写，实体装不装得下都能用，修复后也编译不过。事件源的 `Ephemeral` 与 `TelemetryStream` 一样。
  1. 改法：留不留事件行，看编译算出的计划（`persist_interaction_event`、`persist_event`），与运行时用的是同一个；不留的不查。有别的声明用到这个事件的 `TelemetryStream` 与 `Get` 会留下一行，照旧拒绝。
  2. 覆盖：同一个 core 测试文件的 `an entity that takes no event is refused where the event is kept`，每种留存方式乘以动作、`Get`、事件源，有无别的声明用到；`src/declaration_wrongly_refused_test.mbt` 的 `an event that is not kept names an entity that could not take it`，两库，经触发器派发，再调事件源，都办成而不留行。
  3. red-first：`bash scripts/escape-proof.sh --target <native|js> src/core 4b793c03 'an entity that takes no event*'` → `ESCAPE-PROOF: red [test-failure]`，1 个全部失败，两端。
- red-first 证明：同 `2026-12-24-declarations-nothing-carries-out-compile.md`，其中 2 块。
- 收窄的现有断言：`src/runtime/v2_runtime_contracts_test.mbt` 一处原来在派发时断言失败的，现在断言编译拒绝。
- 最小 schema 复现（下游报告时必填）：不适用（普查发现）。
- 依赖缺陷（仅 C2）：不适用。
