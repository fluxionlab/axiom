# A dictionary could be declared under a name the framework keeps for the state of computations

```escaped-defect
issue: #23
tier: full
mechanism: compile-validation
module: core
lanes: compile
status: closed
fix-commit: f0604755af158c142e72603b26da06d3a5157e59
```

本条是写面关闭任务（`docs/write-surface-closure/`，下称「该任务」）的执行结论，对应评审账本 N-103 (4)，在该任务 M-04 第 (6c) 步修复。同机制的既有条目 2 条，本步加 2 条（另一条是 `2026-12-22-one-column-has-two-declared-owners.md`；`grep -l 'mechanism: compile-validation' docs/escaped-defects/*.md`）；按缺陷协议第 5 节，合并时在 PR 描述里点出。

修复与跟踪：按该任务价值判断 P-13，跟踪去向是该任务的设计与评审账本，不开 issue、不在 issue 上评论。

证据目录：`docs/write-surface-closure/evidence/cycle-53/lane-a/`，下面简写为 `E/`。

## Escaped defect

- 症状：声明名为 `__axiom_…` 的 `RealDictionary`，`Schema::compile` 接受。字典项与计算的内部状态存在同一张表里，以这个前缀区分；按键读写这一项在运行时一律被拒，这条声明因此从来不能用。
- 证据（测试输出）：`E/red/dictionary-name-native.txt`、`-js.txt`、`-wasm-gc.txt`。
- 层：core（`src/core/schema.mbt` 对字典的核对）。
- 根因：运行期按前缀保留了这些键，声明一侧没有同样的规则。
- 最近的现有测试（路径）：`src/core/open_schema_compile_test.mbt` 的 `additional edge-case guard matrix…`，含各种名字不合规范被拒。应负责的 lane：compile。
- 逃逸证明：`bash scripts/escape-proof.sh --target native src/core 02816a1 'additional edge-case guard matrix*'` → `ESCAPE-PROOF: green`（`E/red/nearest-dictionary-name-native.txt`）。
- 逃逸类别与子类：B2 缺实例。
- 类别依据：不合规范的名字已有一组测试，缺「保留前缀」这一例。
- 要补的覆盖：`src/core/reserved_dictionary_name_test.mbt`，native、js、wasm-gc：前缀本身与以它开头的名字都被拒，报 `InvalidIdentifier(kind="RealDictionary")`，经 `Schema::compile`、`Schema::new`、字典上另有计算时都一样；对照是少一个下划线、大小写不同、前缀不在开头的名字，都接受。
- 类别普查：名字与框架自己的名字相遇的地方。

  | 声明 | 框架的名字 | 状态 |
  |---|---|---|
  | 字典 | `__axiom_` 开头的状态键 | 本条修复 |
  | 异步任务表 | 框架表与实体表 | 已拒（该任务 D-12） |
  | 没有声明的 handle 的 id | 声明的计算 id | 已拒（该任务 M-04 第 (6b) 步） |

- red-first 证明：`bash scripts/escape-proof.sh --target <native|js|wasm-gc> src/core 02816a1 'reserved dictionary name*'` → 1 块失败，`ESCAPE-PROOF: red [test-failure]`；修复后通过，三个目标（`E/green/`）。
- 既有测试：没有改动。
- 最小 schema 复现（下游报告时必填）：不适用（该任务的验收查出）。
- 依赖缺陷（仅 C2）：不适用。
