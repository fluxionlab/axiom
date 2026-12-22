# A computation could change the sequence number of a row that already had one

```escaped-defect
issue: #23
tier: full
mechanism: admission-policy
module: runtime
lanes: facade-e2e, pg, wbtest
status: closed
fix-commit: 1090ffe48a6e593d9491c491c65763d860cb4382
```

本条是写面关闭任务（`docs/write-surface-closure/`，下称「该任务」）的执行结论，对应设计 D-13 (iii) (I1) 与第 6 节 M-04 (6) 的「复评 c51 放进 (6c) 的结果」，在该任务 M-04 第 (6c) 步修复。同机制的既有条目 10 条，加本条 11 条（`grep -l 'mechanism: admission-policy' docs/escaped-defects/*.md`）；按缺陷协议第 5 节，合并时在 PR 描述里点出。

修复与跟踪：按该任务价值判断 P-13，跟踪去向是该任务的设计与评审账本，不开 issue、不在 issue 上评论。

证据目录：`docs/write-surface-closure/evidence/cycle-53/lane-a/`，下面简写为 `E/`。

## Escaped defect

- 症状：目标实体（或关系）上有一个 `allow_manual_value` 的序列列。拥有这些行的计算更新已有的行时，可以把序号改成任何值、改成空，两行可以得到同一个号；计数器不知道。
- 证据（测试输出）：`E/red/settled-number-native.txt`、`-js.txt`。如 `update a to 900: written | a=900/1`、`update both rows to the number of a: written | a=1/- b=1/2`。
- 层：runtime（`src/runtime/protocol.mbt` 的 `update_owned_entity`、`upsert_owned_entity_by_key`、`update_owned_relation_by_id`）。
- 根因：授权规则只看列，「这一列收手工值」对建行与改行给同一个答案。而序列只在建行的事件里处理手工给的号；改行时既不核对也不推进计数器。
- 最近的现有测试（路径）：`src/computations/scoped_sequence_contract_test.mbt` 的 `ScopedSequence full contract…`，手工值只在建行时给。应负责的 lane：facade-e2e。
- 逃逸证明：`bash scripts/escape-proof.sh --target native src/computations 707f145 'ScopedSequence full contract*SQLite'` → `ESCAPE-PROOF: green`（`E/red/nearest-settled-number-native.txt`）。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：手工值的测试缺「写的是已有的行」这一维。
- 要补的覆盖：
  - `src/settled_sequence_value_test.mbt`，根包黑盒，两库：实体与关系 × 建行、更新、按键写入 × 与已有的号相同、不同、空、`NaN`、整数与浮点写法；`Transform` 从来源带号建行，来源的号改变时不跟随。每一步之后核对行与下一个发出的号。
  - `src/runtime/write_authorization_wbtest.mbt` 新加一块：核对之后、写之前另一个事务建出的行，号不被改。
- 类别普查（修复后）：计算改已有的行的写法。

  | 写法 | 已有的行的号 |
  |---|---|
  | `update_owned_entity` | 与已有的相同则不写这一列；不同则拒绝，写之前与之后各比一次 |
  | `upsert_owned_entity_by_key` | 同上；号只作为新行的值 |
  | `update_owned_relation_by_id` | 与已有的相同则不写这一列；不同则拒绝。只在写之前比一次：比较时连接还不存在、写之前才出现的，给的号被丢掉而不报错，已有的号不变 |
  | `create_owned_entity`、`create_owned_relation` | 只建新行 |
  | 返回的补丁（`RecordPatch`、`Value`） | 只能写目标自己的列，序列列由序列的声明拥有，已拒 |

- red-first 证明：`bash scripts/escape-proof.sh --target <native|js> src 707f145 'settled sequence value*'` → 3 块全部失败，`ESCAPE-PROOF: red [test-failure]`；修复后通过，native 与 js（`E/green/`）。
- 既有测试：`src/computation_write_authorization_test.mbt` 与 `src/runtime/write_authorization_wbtest.mbt` 里把改号当作合法写的断言，改为拒绝（该任务 `test-changes.md`）。
- 最小 schema 复现（下游报告时必填）：不适用（该任务的复评查出）。
- 依赖缺陷（仅 C2）：不适用。
