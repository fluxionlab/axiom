# A migration clears, without a word, the state under the id of a computation it has not seen before

```escaped-defect
issue: #23
tier: full
mechanism: error-classification
module: migration
lanes: wbtest, facade-e2e, pg
status: closed
fix-commit: 30bd94de
```

登记：`docs/write-surface-closure/write-surface-closure-review.md` 的 OOS-70。跟踪去向是该登记表，不另开 issue。

## Escaped defect

- 症状：库里在某个 id 名下有状态，而上一版清单里没有这个 id 的计算。新版本声明了它，迁移就把这些状态与等着的计时器全清掉，不提示，报成功；裁定选 `StateOnly` 或 `takeover-preserve-existing` 也清。应用数到 2 的计数，下一次得 1。目标是实体或关系、行又不能由数据重算的，两种裁定都报错，补不上声明。
- 证据（测试输出、数据库行）：`docs/write-surface-closure/evidence/cycle-55/lane-b-docs-r2-acceptor/`；修复前跑 `src/migration/unclaimed_state_wbtest.mbt`。
- 层：migration。
- 根因：清状态的规则是「上一版没有这个（id，目标）就清」，它混了两种情形。上一版在别的目标上有这个 id，状态是那个计算的，该清；上一版完全没有这个 id，状态是谁的，迁移不知道，却照样清。同时，删去一个计算的迁移只清它的计时器，不清状态，库里因此会留下分不清来历的状态，到同名的计算再出现时才碰上。
- 最近的现有测试（路径）：`src/migration/computation_replaced_wbtest.mbt` 的 `a computation on the same target keeps what is no function of the facts, however its columns are listed`：同一目标上重算，状态留着；上一版都声明过这个计算。应负责的 lane：wbtest。
- 逃逸证明：`bash scripts/escape-proof.sh src/migration 515f4dc2 'a computation on the same target keeps*'` → `ESCAPE-PROOF: green`。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：既有测试枚举了目标的种类与「移走、中间隔一版」，状态都由上一版声明过的计算留下，没有「上一版从没有过这个 id」。
- 修法：
  1. 上一版在任何目标上都没有这个 id，而库里它名下有状态或等着的计时器：列为待裁定的一项 `UnclaimedComputationState`，写明 id、目标与条数。`Keep` 不清，新的计算接着用（选 `Changed` 时重算照旧先清缓存一类的几种），`Discard` 两样都清。没有裁定，迁移在动手之前拒绝；没有默认值。
  2. 删去一个计算的那次迁移，就把它名下的状态与计时器一起清掉，不再留给以后。
  3. 换目标的，照旧清。
  4. 目标是实体或关系、现有的行要留下的，可以选 `takeover-preserve-existing`，配 `StateOnly`，不再要求批准删除。由数据产出行的 `Transform` 除外：它会按数据重做行，认不出现有的行是自己的，选了会报错。`KeyedProjection` 要同时选 `Keep`：每一行出自哪些来源，只记在它的状态里，没有状态就留下行，以后来源删掉时行不会跟着删。
  5. 由数据产出行的 `Transform` 不能选 `Keep`：它把那些状态当成自己产出过的行的账，迁移又要重做这些行，对着一份来历不明的账对齐会少行。选 `Discard`，或用 `create_migration_baseline`（`0e88bcd1`）。
- 中断后续跑：第一批已经清过或写过自己的状态，这时再看库里有没有，答案已经不同，所以续跑按批准过的那份差异里的项目来。
- 要补的覆盖（层、推导方法、目标文件）：
  - `src/migration/unclaimed_state_wbtest.mbt`：七种目标与计算 × `StateOnly`、`Changed` × 一次事务与分批 × 两库，没有裁定时都拒绝，每一种状态都还在，也没有开始过迁移；删去计算之后状态没有了，同名的再加回来不要求裁定。
  - `src/unclaimed_state_migration_test.mbt`：保留时计数从 2 接着数，丢弃时从头数，计时器同样；目标是一列、全局值与实体；分批时在清掉之后、写第一个之前，以及写过一个之后中断，再续跑，数目不多不少。
  - `src/migration/unclaimed_state_wbtest.mbt` 另有两条：投影的行与状态一起留下之后，来源增删都对，只留行不留状态的拒绝；`Transform` 选 `Keep` 拒绝，选 `Discard` 之后行数对，目标是原来的记录与另一个记录。
  - `src/migration/computation_replaced_wbtest.mbt`：中间隔一版的各行，改为在删去计算的那一版就查状态已经清掉。
- 类别普查（修复后；B）：迁移前后，一个 id 名下的状态归谁。

  | 上一版有这个 id 吗 | 新版本有吗 | 状态 |
  |---|---|---|
  | 有，目标相同 | 有 | 留着；重算另清缓存一类，covered |
  | 有，目标不同 | 有 | 清，covered |
  | 有 | 没有 | 清（原来留着），covered |
  | 没有 | 有 | 由操作者裁定（原来不提示就清），covered |
  | 没有 | 没有 | 不动，covered |

- 持久化的旧数据：以前的迁移已经清掉的，找不回来。以前删去计算时留下的状态还在库里，同名的计算再声明时会要求裁定；确实是旧计算留下的，选 `Discard`。
- 没有改的：给 `ScopedSequence` 改名后直接迁移，仍报 `UnrebuildableComputation`。计数器按序列的名字存，改名之后迁移不知道从几接着发；它在动手之前拒绝，不丢东西，升级说明第 7 节写了办法。
- red-first 证明（在提交 `30bd94de` 的工作区里跑，以后的测试在修复前编译不过）：`bash scripts/escape-proof.sh [--target js] src/migration 515f4dc2 'state under the id of*'` 与 `'a computation that is removed*'` → 都是 `ESCAPE-PROOF: red [test-failure]`，native 与 js。保留与丢弃的那几条要用新的裁定类型，在修复前的提交上编译不过，不能这样证明。
- 最小 schema 复现（下游报告时必填）：不适用（该任务的验收查出）。
- 依赖缺陷（仅 C2）：不适用。
