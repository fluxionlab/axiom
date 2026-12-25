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

- 修复引出的缺陷（检查时发现，合入之前改正，`748f8a29`）：误拒。触发器在视图或合并实体上、围栏由基表或输入上的外部过程推进的，编译报「动作写的列」，而它一直能用，动作经视图写这一列也确实被拒。原因：`is_derived_field` 只从声明所在的名字往下展开，不认同一列的其他名字。
  1. 改法：一列有没有属主，按它落到的具体记录判断（`add_owned_by_other_names`），`is_derived_field` 与 `accepts_manual_value` 对每个名字答案相同。合并实体要每个输入都有属主；只有一个输入有的仍拒绝，因为动作还能写另一个输入的这一列，错误写明是哪个。
  2. 覆盖：`src/core/declarations_without_effect_refused_test.mbt` 的 `a fence is the same column by every name of the record`；`src/declaration_wrongly_refused_test.mbt` 在两库上真的触发，并核对动作经三个名字都写不了。
  3. 迁移清单仍只按声明写明的名字记一列有没有属主（`derived_fields`），哈希与以前相同，已有的库不用迁移；`src/migration/view_columns_recorded_wbtest.mbt` 钉住。
  4. red-first：`bash scripts/escape-proof.sh --target <native|js> src/core c9c166ec 'a fence is the same column*'` → `ESCAPE-PROOF: red [test-failure]`，1 个全部失败，两端。`src` 的 `wrongly refused: *` 同样，2 个。
- red-first 证明：同 `2026-12-24-declarations-nothing-carries-out-compile.md`，其中 1 块。
- 改写的现有测试：围栏由动作手写的，都改为由声明拥有；断言的结果照旧。
  - 测试要它变的，由第二台状态机的 `version_property` 推进，每次派发加一：`src/computations/v2_record_state_machine_contract_test.mbt`、`v2_record_state_machine_fuzz_test.mbt`、`v2_pg_concurrency_stress_test.mbt` [4/5]。合入 main 时，`src/timer_target_runs_once_test.mbt` 与 `src/timer_lock_order_test.mbt` 同样改写：动作写一条 `Move`，状态机在同一个事务里推进围栏；「先重新排上、再取消」那一例由改到期时刻来重新排上。
  - 测试要它不变、只拿它比较的，给一个不会触发的属主：到期列一直为空的计时器，或从不派发的第二台状态机（`rsm_fence_timer`、`rsm_fence_lease`，用在上面第一个文件与 `v211_transfer_cas_guard_test.mbt`、`v21_ivm_auto_host_and_rsm_cas_test.mbt`、`v21_mealy_rsm_and_atomic_init_test.mbt`、`v2_pg_concurrency_stress_test.mbt` [6/7]）。它们能编译，正是上面「管不到」写的限度：声明在，但运行时不一定推进。
- 最小 schema 复现（下游报告时必填）：不适用（普查发现）。
- 依赖缺陷（仅 C2）：不适用。
