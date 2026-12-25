# Declarations that nothing carries out compile

```escaped-defect
issue: #23
tier: full
mechanism: compile-validation
module: core
lanes: compile
status: closed
fix-commit: 28bb3a51
```

登记为 OOS-16、OOS-25 (1)、OOS-34、OOS-67；同类里原来没有登记的记为 OOS-96。同一机制的既有条目有 6 条（`grep -l 'mechanism: compile-validation' docs/escaped-defects/*.md`），这次连同本条新增 5 条，PR 描述里要点出。事件实体与围栏列另立两条：`2026-12-24-an-event-goes-to-an-entity-that-cannot-take-it.md`、`2026-12-24-a-fence-only-the-application-advances.md`。

证据目录：`docs/write-surface-closure/evidence/dead-declarations/`，下文写作 `E/`。升级时怎么改见 `docs/write-surface-closure/upgrade-notes.md` 第 7.1 节。

## Escaped defect

- 症状：`Schema::compile` 接受运行时做不成的声明。一部分到建库或派发时才失败；另一部分始终不报错，也不生效：
  - 状态机的 `version_property` 不在自己的目标里，这一列一直是空；
  - `Count` 等只给一个值的算子以整个实体或关系为目标，什么都不写；
  - 字典的 `default_value` 没有人读；
  - 视图把基表的列重新声明成另一种类型，按基表的存。
- 证据（测试输出）：`E/before.txt`，修复前用探针跑出来的结果；没有探针的各类见修复前为红的测试。
- 层：core（`Schema::compile`）。
- 根因（机制，而不是看得见的失败）：编译核对的是引用在不在、有没有第二个属主，不核对「这条声明在运行时有没有人执行」。哪些目标、哪些列做得成，只写在运行时各处的分支里，编译这边没有对应的规则。
- 修法：规则集中在 `src/core/declarations_without_effect.mbt`，关系两端的核对在 `src/core/schema.mbt` 原来核对端点的地方。错误写明声明的名字与不成立的那一项。
- 最近的现有测试：`src/core/open_schema_compile_test.mbt` 的 `additional edge-case guard matrix…`。
- 逃逸证明：`bash scripts/escape-proof.sh src/core cb308808 'additional edge-case guard matrix*'` → `ESCAPE-PROOF: green`（`E/proofs.txt`）。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：编译期的测试逐个算子核对引用与参数，没有「算子 × 目标的种类」与「声明写的列 × 目标的列」这两维。
- 要补的覆盖：`src/core/declarations_without_effect_refused_test.mbt`，native、js、wasm-gc。每类各有拒绝与接受两边，拒绝的核对错误里有声明的名字与那一项。
- 类别普查（修复后）：人口是 `src/core/pkg.generated.mbti` 里 `ComputationSpec` 的 18 种、`BindingTarget` 的各种目标，与各声明里引用实体、关系、列、字典的字段。

  | 声明 | 修复前 | 状态 |
  |---|---|---|
  | 关系的两端是关系或关系的视图 | 编译通过，存不了链接 | covered（OOS-16） |
  | 状态机写的列（状态、`owned_properties`、`version_property`、补丁）不在目标里 | 转移报错；只缺版本列的静默 | covered（OOS-25 (1)） |
  | 状态机写自己的 `fence_property` | 转移报错 | covered（OOS-96） |
  | 视图有基表没有的列，或与基表声明不同的列 | 筛选报 `UnknownProperty`，计算写不进去；类型不同的静默 | covered（OOS-34） |
  | `ScopedSequence` 在行会进出的记录上 | `setup` 失败 | covered（OOS-67） |
  | 10 种只给一个值的算子以整条记录为目标 | 9 种静默，`RealTime` 在 `setup` 失败 | covered（OOS-96） |
  | `RealDictionary` 的目标不是它点名的字典 | `setup` 失败 | covered（OOS-96） |
  | `Custom` 同时有 `data_deps` 与 `event_deps` | `setup` 失败 | covered（OOS-96） |
  | 没有人读的字典默认值 | 静默 | covered（OOS-96）；没有计算的字典后来改为读得到，见 `2026-12-25-the-default-of-a-dictionary-is-not-read.md` |
  | 交互与事件源的事件实体 | 派发失败，或静默存错 | covered，另立一条 |
  | 触发器与状态机的围栏列 | 静默 | covered，另立一条 |
  | 只有迁移用的默认值 | 静默 | covered，另立一条 |
  | 触发器、外部过程、状态机声明在视图上 | 做得成 | 不适用 |
  | 默认值的字面量与列的类型不合，`NowMs` 给字符串列 | SQLite 上存成别的值，PostgreSQL 上失败 | debt：OOS-98，由写入模型第一步的新列类型关闭；字典的已拒绝（OOS-150） |

  - OOS-98 不在这里修：它不是「没有人执行」，是「值与类型不合」，同样的字面量还出现在补丁、初始状态、条件与检查约束里，要一起定一份判据。
  - OOS-67 的编译规则与运行时 `ensure_non_reenterable_host` 是同一个判据的两处实现：`src/computations/scoped_sequence_host_boundary_test.mbt` 在 20 种视图与合并的组合上核对两边答案相同。
- red-first 证明：在 `e7157293` 的检出里跑，`bash scripts/escape-proof.sh --target native|js|wasm-gc src/core cb308808 '*'` → 三个目标都是 `failed: 11`，`ESCAPE-PROOF: red [test-failure]`；修复后通过。要在那个检出里跑，因为之后 `NamedGenerator` 与登记表的签名变了，别的测试文件在 `cb308808` 上编译不过。
- 收窄的现有断言：见本条末尾的表。
- 最小 schema 复现（下游报告时必填）：不适用（普查发现）。
- 依赖缺陷（仅 C2）：不适用。

## 改写的现有断言

内核自己的测试里用到被拒绝的写法的，都改了写法，没有放宽规则。大多只改声明，断言照旧。下面的断言跟着变了，本条与同一次修复的另外几条都列在这里：

| 测试 | 原来 | 现在 |
|---|---|---|
| `src/computations/scoped_sequence_host_boundary_test.mbt` | 声明在视图上的序列，`resolve_schema_handles` 报 `ComputationFailed` | `Schema::compile` 拒绝；手工造的 handle 在 20 种宿主上仍报 `ComputationFailed`；另核对两处规则对 schema 里的每个记录答案相同。列上直接声明的 4 条同样改为编译拒绝。`resolve_schema_handles(strict=true)` 拒绝这种宿主不再有测试：这样的 schema 已经编译不出来 |
| `src/runtime/v2_runtime_contracts_test.mbt` | 事件源指向计算产出的实体，派发报 `DerivedFieldWriteForbidden` | 编译报 `InvalidEventSource` |
| `src/runtime/computation_declared_target_pinning_test.mbt`、`src/migration/recompute_write_authorization_wbtest.mbt` | 状态机的 handle 可以报出目标之外、但归它所有的列 | 报出的列必须与声明相同，次序不计；少报、多报、报别的记录都拒绝 |
| `src/migration/recompute_write_authorization_wbtest.mbt`，状态映射 | 目标里没有状态列的状态机，迁移时拒绝 | 编译拒绝；迁移一侧的规则改为直接给它一个更窄的属主来核对，并以声明的属主作对照 |
| `src/async_computations/atomic_baseline_dispatch_in_business_transaction_test.mbt`、`v21_bt_hooks_and_atomic_baseline_test.mbt` | 动作用原子写推进围栏，计时器随之重新排上 | 动作用原子写推进的是到期时间，断言随之换列；围栏由声明推进时同样重排，前一个文件里另有断言 |
| `src/migration/v2_column_promotion_and_takeover_wbtest.mbt` | 围栏的初值由动作给 | 由 `default_value` 给；另核对迁移的差异照实写出这一列换了属主，且不要求接管 |
| `src/migration/v2_modular_migration_contract_wbtest.mbt` | 状态机把自己的围栏写在 `owned_properties` 里 | 围栏归外部过程，清单里状态机的目标少这一列 |
