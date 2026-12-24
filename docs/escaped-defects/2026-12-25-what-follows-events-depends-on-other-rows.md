# What events keep up to date depended on what other rows decide, and went stale

```escaped-defect
issue: #23
tier: full
mechanism: compile-validation
module: core, runtime
lanes: compile, facade-e2e, pg
status: closed
fix-commit: 414ee04fcea7fb82faee8dc1716e4880deea6498
```

登记表里的编号是 OOS-110（`docs/write-surface-closure/write-surface-closure-review.md`）。不另开 issue。

## Escaped defect

- 症状：视图的条件里有 `HierarchyMatch`、`Exists`、`NotExists` 时，一行在不在视图里由别的行决定。别的行改了，这一行进出视图，却没有它的事件。以视图为来源的计数、投影、发件箱、副作用留着旧值，不报错；从头重算得出另一个数。条件直接写在计算里也一样。
- 证据：`src/core/untold_changes_test.mbt` 在 `7c54ace9` 上失败，逐个位置列出放过了哪些。原来的现象在 SQLite 上写过：文件夹移到别处之后，以层级视图为来源的 `Count` 不变；被 `Exists` 指着的行改走之后，`Count` 与 `Transform` 都不变。
- 层：core（声明的检查）；runtime（登记的副作用）。
- 根因：事件是写哪一行就发哪一行的。只有条件的答案由这一行自己、或由计划里追踪得到的引用路径决定时，进出视图才有事件。编译期没有核对这个前提。
- 最近的现有测试：`src/migration/v2_rsm_hierarchy_and_lock_regression_wbtest.mbt` 的 `hierarchy_match_manifest_roundtrip…`。它有以层级视图为来源的 `Count`，但每次都是迁移从头算的，没有移动祖先再看。应负责的 lane：compile。
- 逃逸证明：`src/migration` 的 `hierarchy_match_manifest_roundtrip*` 在 `7c54ace9` 上 `green`（native）：它把层级条件写在声明里，只核对清单读写，没有改过别的行。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：测试机制正常，缺「改的是别的行」这一维。
- 修复：靠事件更新的东西，凡是依赖要看别的行才能判的条件的，`Schema::compile` 拒绝。只有一处判断（`src/core/untold_changes.mbt`）：顺着视图的基、合并的输入、关系的两端与路径上的每一段往里找，不逐种计算列举。报错写明是哪个视图、哪一段条件，以及改法。经 `Controller::register_record_mutation_side_effect` 登记的副作用不在 schema 里，登记时报 `RuntimeError::Unsupported`。
- 改法证明写得通：`src/answer_of_other_rows_test.mbt`，把答案算成本行的一列（按键相等的 `Max`，或经关系的 `Count`），再按这一列筛选；目标行建立、改走、改回、删除之后，这一列、视图、计数、`Transform` 都跟着变。层级没有等价的计算：一行的答案要用上一行的同一列，计算会依赖自己（`CyclicDependency`）。只能由移动行的交互写这一列。
- 要补的覆盖：`src/core/untold_changes_test.mbt`（依赖的东西 × 视图怎样用到别的行 × 直接写在条件里）；`src/answer_of_other_rows_test.mbt`，两库。
- 类别普查（修复后）：

  | 依赖的东西 | 状态 |
  |---|---|
  | 各种计算的来源、依赖与条件；发件箱；副作用；外部过程 | covered：拒绝 |
  | `ScheduledTriggerSpec` 自己的条件里直接写 `Exists`、层级 | 放行：条件提到的记录一改，它的宿主全部重问，试过是对的；经视图间接依赖的拒绝，在 `7c54ace9` 上实跑过：条件写 `Exists`，指向一个自己又带 `Exists` 的视图，或经关系的路径走到这种视图，授权给了没有计时器，授权撤了计时器还留着，碰一下宿主才变 |
  | `ScopedSequenceInitializer` | 放行：只在起始时读一次 |
  | 只读视图的：`Get`、策略、锁、`Controller::find_records` | 放行：每次都现查 |
  | 经引用的路径（`owner.active`），一步、两步、多对多 | 不在内：`Count`、`Max`、`Custom`、视图与依赖视图的 `Transform`、发件箱都跟着变；`RealDictionary`、`KeyedProjection`、计时器试了一步。由上面的测试看住 |
  | 经引用的路径写在 `ExternalProcessSpec` 的 `trigger_match`、`OutboxSpec` 的 `match_exp` 里 | 不跟着变，没有改：前者只在写宿主时判断；后者对事件求值，事件里没有别的记录的列，一次都不发。另记为 OOS-123，编译仍放过 |

- 既有测试：改了两处，要测的事都留着。`src/kernel_map_changed_by_the_application_test.mbt` 不再用计算看 `Exists` 视图的成员变化，改看事件与读取；`hierarchy_match_manifest_roundtrip…` 改为核对层级视图的成员，重算由以普通视图为来源的计数覆盖。`src/core/condition_places_test.mbt` 的期望随报错改了。
- red-first 证明：修复前的参照是合入的 `7c54ace9`，在 `e9f5ab83`（并入 `6a3a44e2` 之前）的树上取；更新的测试树用到后来的接口，换到这个参照上编不过。native 与 js 都是 `ESCAPE-PROOF: red [test-failure]`。

  | 命令（`bash scripts/escape-proof.sh --target <native\|js>` 之后） | 修复前失败 |
  |---|---|
  | `src/core 7c54ace975467484f9965fb524c2738222b195c8 'nothing that follows events*'` | 两个测试都失败，列出放过了哪些声明 |
  | `src 7c54ace975467484f9965fb524c2738222b195c8 'a side effect that is registered is refused*'` | 登记不报错 |
- 最小 schema 复现：在测试文件里。
- 依赖缺陷（仅 C2）：不适用。
