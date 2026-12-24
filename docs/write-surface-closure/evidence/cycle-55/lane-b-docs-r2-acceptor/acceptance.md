# 第 55 圈 B 路 · 续验：升级说明的返工（M-07 第 (1) 步）

交验 `94b9d261`，起点 `94b4a7b7`，产品代码 M4 = `3292a25a`，对照 `main` = `e225a675`。只判第 1 节、三处照改、第 3 行、第 11 节新加的两条，以及 README 与画像里 schema「不可变」的句子。

## 结论

**升级说明不接受**：一张卡片，阻塞，在第 1.5 节表的第二行。另有 8 处照改。其余改动接受，上次的两张卡片关闭。改完只续验这一行与照改清单。

## 1. 照说明走一遍

先走后读提案，经过在 `walkthrough.md`（单独提交 `6ac78f5e`），源码与输出在 `probes/`。全部在 SQLite 上。

| 要判的 | 判定 |
|---|---|
| 次序没有矛盾 | 成立 |
| 每种旧数据恰有一个去处 | 两处不成立：补上声明的计算的状态（卡片）；两个同名序列共用的计数器（照改 6） |
| 改写函数与 SQL 能直接用 | 成立，原样编译。`ByComputationGlobal` 的 `UPDATE` 改写后任务还在，送达没有走，取自工作者的 `async-decisions.txt` |
| 中途失败或重跑不弄坏数据 | 成立：新键被占用时整体回滚；重跑是空操作 |
| 升级后再增、改、删，派生值、任务与计时器都对 | 除卡片所说的，成立：与新造的库逐行相同，三个库，native 与 js |
| 「不要照选 `Changed`」 | 成立：任务被删，处理器调一次、不带行、什么都没写 |
| 「不改名的后果」三条 | 前两条实跑成立；第三条的建表与重新排任务实跑成立 |
| 1.6 节的改正办法 | 成立：聚合、全局聚合、`RealTime`、由数据的 `Transform`、状态机、单列异步。由数据的 `Custom` 没有跑 |
| `KeyedProjection` 重算不了，库不变 | 成立 |
| 第 11 节 OOS-31 | 换 `version` 选 `Unchanged`、`StateOnly` 的一半实跑成立；给了 `event_rebuild` 也不行、实体目标的 `Custom` 换 `version` 两点没有重跑 |
| 第 11 节 OOS-62 | 成立：改可空性重建了表，手工列消失，差异里没有列 |
| 没有把没试过的说成已保证 | 1.7 节漏了一处（卡片） |

## 2. 其余改过的句子

- 上次的三处照改都已照写。第 3 行不再含提交号。
- README 两处与画像两处与第 11 节、接口注释一致。README 有一句指代不清（照改 8）。`AGENTS.md` 按 N-279 不改。

## 3. 上次的两张卡片

| 卡片 | 关闭条件 | 判定 |
|---|---|---|
| 1 | 投影只改写并写明后果；换 `version` 与哪些重算不了；新旧键对照；走过含投影 | 都满足，关闭 |
| 2 | 一处写全次序；哪些库必须先迁移；各裁定的后果；标明只在 SQLite 上试过 | 都满足，关闭。「会被问什么」对几列的异步计算写对了；对补上声明的计算写得不对，另立下面的卡片 |

## 4. 缺陷卡片

### 卡片 3：旧版本上没有声明的计算，照说明选 `StateOnly`，迁移报错，或悄悄丢掉它的状态（阻塞）

- **位置**：`upgrade-notes.md:331`；`:27` 至 `:44` 与 `:370` 至 `:374` 有关。
- **现象**：说明说 `StateOnly`「沿用已有的值与改写过的状态」。实际按目标分四种：
  1. 目标是一列或几列：差异里另有一项 `ComputationTakeover`，说明没有提。照列出的批准，迁移报「requires an approved 'changed' computation decision」。这句话把人引向 `Changed`，状态机照着选了之后，列被清空，状态也没了。
  2. 目标是全局值：没有这一项，迁移成功，但第 1.3 节刚改写好的应用状态被删掉，没有提示。计数为 2，再来一次得 1，应为 3。
  3. 目标是一列，自己把接管策略改成 `takeover-preserve-existing`：迁移成功，应用状态同样被删。状态机不受影响，它的状态由列重建。
  4. 目标是实体：`StateOnly` 报错，`Changed` 报 `UnrebuildableComputation`，没有一条路走得通。
- **证据**：`probes/undeclared.txt`、`probes/walk-compare.txt`（`visits` 100 对 101，native 与 js，两种宿主 id）。五种计算，`StateOnly` 与 `Changed` 各试过。不用 `MigrationEngine` 的库没有这个问题。
- **根因机制与模块**：证据归属或范围误差；`docs/write-surface-closure`。一个例子的结果写成了整类的规则。产品一侧是 `src/migration/computation_succession.mbt` 的 `clear_leavings_of_earlier_targets_in_tx`：上一版清单里没有的计算，不论怎样裁定，都先清掉它名下的状态。
- **能否在基线复现**：不能。`main` 没有这份说明，也没有这一步清理。
- **逃逸证明**：工作者的 `declared-with-the-upgrade.txt` 只试了一个全局的平均值。它不涉及接管，状态丢了也会由数据重算，所以看不出来。提案第 5 节写了「试过的只是一个平均值」，说明的 1.7 节没有写。
- **逃逸类别**：B。
- **同类普查**：1.5 节表的另外两行都实跑过，成立，除照改 1、2。同一个原因只影响「上一版清单里没有的计算」；换 `version` 的、列序变了的不受影响。
- **补救要达成的**：
  1. 说明给出一条对上面四种目标都走得通、并保住值、状态、任务与计时器的路，写明不能照列出的批准。
  2. 试过一条可行的路：不迁移，用新 schema 调一次 `MigrationEngine::create_migration_baseline`。五种计算都对；`plain` 库连同几列的异步计算一起这样做，之后与新造的库 125 行全部相同。它核对库里的表与列，不改表，所以另外改了 schema 的，要先只补声明做这一步，再迁移其余改动；这个先后没有试。
  3. 1.7 节写明这类计算试过哪些目标。用自己存状态的计算试，不能只用聚合。
- **阻塞判断与依据**：阻塞。升级说明是本步要写的对象（REQ-08）；照做会悄悄丢数据，或升不上去。`main` 上 `register_computation` 不要求声明，而 5.1 节要求每个这样的计算补上声明，所以用过它、又用 `MigrationEngine` 的应用都会遇到。

## 5. 照改清单

都在 `upgrade-notes.md`，除第 8 条。

1. `:330`。给了会报 `InvalidApprovedDiff`。
   - 原文：「同时列出的 `AsyncCompletionHandler` 不必给」
   - 改成：「同时列出的 `AsyncCompletionHandler` 不要给，给了会报错」
2. `:358`，「**`version` 不变就不会重算**」之后加一句。
   - 加上：「。由数据产出行的 `Transform`，差异会把它现有的行列成待删（`DestructiveScope`）；重算之后这些行都还在的，不要交这一项，交了报 `DestructiveComputedOutput`」
3. `:361`。写回原值不会排任务。
   - 原文：「经交互改一次来源行，让它重新排任务」
   - 改成：「经交互把来源行里它依赖的列改成另一个值，让它重新排任务；写回原来的值不算」
4. `:362`，句末加一句。
   - 加上：「。`KeyedProjection` 错了的行，经交互把来源行的值改成另一个，对应的投影行就会重新算出」
5. `:278`。交回的是编码过的键，说明没有说怎样读；计算的 id 也会造成两个候选。
   - 原文：「多于一个的，是 id 里的冒号造成的，看哪一个宿主行真的存在。」
   - 改成：「多于一个的，是宿主行或计算的 id 里有冒号：用 `@storage.decode_internal_state_key`（计时器用 `@storage.ComputationTimer::from_key`）读出每个候选里的宿主，留下真的存在的那一个。」
6. `:508`，「同名的两个 `ScopedSequence`」之后加括注。
   - 加上：「（旧版本上它们共用一个计数器。改了名的那个，要在第 1.3 节之后把 `internal_state_key(旧名, SequenceCounter(scope_json~))` 的每一行按新名字的键复制一份，否则从起始值重新起号，会与发过的号重复）」
7. `:372`、`:374`。两样在这次验收里走过了。
   - 原文：「单列的异步计算由读码得出。」改成：「单列的异步计算在验收里试过。」
   - 原文：「宿主是关系的计算、id 里有冒号的宿主行，也没有走过全程。」改成：「宿主是关系的计算也没有走过全程。」
8. `README.mbt.md`，「Declared Open Schemas」一条。原句的 which 读起来指副本。
   - 原文：「the kernel goes by the very `Schema` it is given, not a copy, which shares its arrays with the declarations it was compiled from, and nothing stops a change to an array in it.」
   - 改成：「the kernel goes by the very `Schema` it is given, not by a copy. That `Schema` shares its arrays with the declarations it was compiled from, and nothing stops a change to them.」

长短合适：没有要删的重复，也没有应用用不到而必须拿掉的内部细节。

## 6. 要主 agent 定或登记的

1. **迁移对新出现的计算一律清状态，`StateOnly` 之下也不提示；目标是实体、又不能由数据重算的计算，补不上声明。** 说明可以用 `create_migration_baseline` 绕开，所以不要求在本步改产品。建议登记，与 OOS-57、OOS-68 一起处理。
2. **差异列出的 `DestructiveScope` 不能照批**：重算之后行都还在时，批准它反而报错。校验这一段在 `main` 上相同，不是本任务带来的。建议登记。

## 7. 没有验证的

- PostgreSQL 上的一切。容器引擎停着，没有启动。
- 宿主是关系的计算；由数据的 `Custom` 换 `version`；三列的异步计算与写明 `task_record_name` 的，取自工作者的输出，没有重跑。
- `__axiom_sum__` 键的改写：本次的库里没有这种键，取自工作者的 `main-state.txt` 与 `walk-native.txt`。
- 补上声明之外同时改了 schema 的库，先补基线再迁移。
- js 上只跑了三个库的全程，其余探针只在 native 上跑。
