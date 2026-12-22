# Two declarations could claim the same sequence name, and the second issued numbers it had already used

```escaped-defect
issue: #23
tier: full
mechanism: compile-validation
module: core
lanes: compile
status: closed
fix-commit: 38cca344561a0d89b49865b94b2050f678f83fa0
```

本条是写面关闭任务（`docs/write-surface-closure/`，下称「该任务」）的执行结论：评审账本 N-88 (4)、N-91 (A)，判据见设计 D-19「内部状态键的命名空间」(d) 第一点，在该任务 M-04 第 (6b) 步的第一部分修复。

修复与跟踪：按该任务价值判断 P-13，跟踪去向是该任务的设计与评审账本，不开 issue、不在 issue 上评论。

证据目录：`docs/write-surface-closure/evidence/cycle-52/lane-a/`，下面简写为 `E/`。

## Escaped defect

- 症状：两个实体各声明一个 `ScopedSequence`，名字都是 `shared`，`Schema::compile` 接受。两条声明共用计数器，播种只看先到的那条自己的行，后一条发出已经用过的号；步长不同、作用域取自不同的列也都混用。
- 证据（测试输出）：编译一侧 `E/red/c81230d-native.txt`；发出重复号由该任务的运行期复评实测（`docs/write-surface-closure/evidence/cycle-51/review-c51/verification.md`）。
- 层：core（`src/core/compile.mbt` 的 `enforce_theorem_1_unique_owners`）。
- 根因：序列名是计数器的身份，但编译只核对绑定 id 与派生列的唯一属主，没有把序列名当作有属主的东西。
- 最近的现有测试（路径）：`src/core/open_schema_compile_test.mbt` 的 `additional edge-case guard matrix…`，含绑定 id 声明两次被拒。应负责的 lane：compile。
- 逃逸证明：`bash scripts/escape-proof.sh src/core c81230d 'additional edge-case guard matrix*'` → `ESCAPE-PROOF: green`，native 与 js（`E/red/nearest-c81230d.txt`）。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：重名的拒绝按名字的种类各有一例，缺「序列名」这一种。
- 要补的覆盖：`src/core/scoped_sequence_name_owner_test.mbt`，native、js、wasm-gc：两条绑定（声明相同、步长不同、作用域不同）、属性上的声明与绑定、`Schema::new` 上两个属性，都报 `DuplicateName(kind="ScopedSequence")`；对照是名字不同（含只差大小写）与声明在合并实体上的一条。
- 类别普查：声明里以名字作持久身份的种类。

  | 名字 | 重名 |
  |---|---|
  | 实体、关系、属性、字典、事件源、交互、模块、Outbox、外部过程、绑定 id | 已拒（`DuplicateName`） |
  | 异步任务表 | 已拒（该任务 D-12） |
  | 序列名 | 本条修复 |

- red-first 证明：`bash scripts/escape-proof.sh src/core c81230d '*does not compile*'` → 2 块全部失败，`ESCAPE-PROOF: red [test-failure]`；`21c9d46` 上三块通过（`E/green/`；`src/core` 与 `fix-commit` 相同）。
- 既有测试：`src/core/accepts_manual_value_test.mbt` 给三条声明用了同一个名字，改为各有一个名字，断言不变（该任务 `test-changes.md`）。
- 最小 schema 复现（下游报告时必填）：不适用（该任务的评审查出）。
- 依赖缺陷（仅 C2）：不适用。
