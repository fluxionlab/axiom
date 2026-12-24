# A fence that only the application advances

```escaped-defect
issue: #15
tier: full
mechanism: compile-validation
module: core
lanes: compile, facade-e2e
status: closed
fix-commit: 28bb3a51
```

证据目录：`docs/write-surface-closure/evidence/dead-declarations/`，下文写作 `E/`。升级时怎么改见 `docs/write-surface-closure/upgrade-notes.md` 第 7.1 节。

## Escaped defect

- 症状：`ScheduledTriggerSpec` 与 `RecordStateMachineSpec` 的 `fence_property` 可以是动作手写的普通列。动作漏写一处加一，过期的计时照样触发，过期的写照样通过，不报错。
- 证据：`docs/architecture/axiom-v2-architectural-decisions.md` 第 61 行规定围栏列纳入派生列的守卫与唯一写者校验，而编译不核对。
- 层：core（`Schema::compile`）。
- 根因：围栏的保证是「每次使旧的失效，都加一」。编译接受一个没有任何声明推进的列，这条保证就只靠应用每一处都记得写。
- 修法：围栏列必须由声明拥有，且不接受手写的值，否则触发器报 `InvalidScheduledTrigger`，状态机报 `InvalidComputation`。推进它的声明早已有：状态机的 `version_property`，状态机或触发器补丁里的 `FieldPatchExpr::IncrementInt`，外部过程的 `attempt_fence_property`。所以 issue 里要的「声明式的推进」不需要新的声明，缺的是拒绝。
- 管不到：只核对「由声明拥有」，不核对拥有它的声明真的推进它。只在一条转移里加一，或列在 `owned_properties` 里却没有补丁写它，都编译通过。前者取决于哪些转移该使旧计时失效，是应用的意思；后者可能由回调（`compute_patch_name`）或应用自己登记的 handle 写，声明上看不出。
- 最近的现有测试：`src/computations/v2_record_state_machine_contract_test.mbt` 的 `v2 RecordStateMachine: single target resolution…`，围栏列是手写的。
- 逃逸证明：`bash scripts/escape-proof.sh src/computations cb308808 'v2 RecordStateMachine: single target resolution*'` → `ESCAPE-PROOF: green`（`E/proofs.txt`）。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：围栏的测试只核对「值对不上就不写」，没有「谁在写这一列」这一维。
- 要补的覆盖：`src/core/declarations_without_effect_refused_test.mbt` 的 `a fence is a column a declaration advances`，native、js、wasm-gc。
- 类别普查：`src/core/pkg.generated.mbti` 里的围栏字段。

  | 字段 | 状态 |
  |---|---|
  | `ScheduledTriggerSpec.fence_property` | covered |
  | `RecordStateMachineSpec.fence_property`（含转移的 `fence_guard`） | covered |
  | `ExternalProcessSpec.attempt_fence_property` | 由外部过程自己拥有并推进，不适用 |
  | `RecordStateMachineSpec.version_property` | 由状态机自己拥有并推进，不适用 |

- red-first 证明：同 `2026-12-24-declarations-nothing-carries-out-compile.md`，其中 1 块。
- 改写的现有测试：围栏由动作手写的，都给了一个推进它的声明；断言的结果照旧。
- 最小 schema 复现（下游报告时必填）：不适用（普查发现）。
- 依赖缺陷（仅 C2）：不适用。
