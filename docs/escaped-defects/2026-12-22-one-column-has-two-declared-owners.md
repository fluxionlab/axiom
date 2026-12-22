# One physical column could have two owners, and a key column no computation could write compiled

```escaped-defect
issue: #23
tier: full
mechanism: compile-validation
module: core, runtime
lanes: compile, facade-e2e, pg
status: closed
fix-commit: 005b01fcd501d26f5c718534f808a3190a24d50a
```

本条是写面关闭任务（`docs/write-surface-closure/`，下称「该任务」）的执行结论，对应设计 D-11 (iv)、D-13 (iii) (I1) 与第 6 节 M-04 (6) 的「复评 c51 放进 (6c) 的结果」，在该任务 M-04 第 (6c) 步修复。同机制的既有条目 2 条，本步加 2 条（另一条是 `2026-12-22-reserved-dictionary-name-compiles.md`；`grep -l 'mechanism: compile-validation' docs/escaped-defects/*.md`）；按缺陷协议第 5 节，合并时在 PR 描述里点出。

修复与跟踪：按该任务价值判断 P-13，跟踪去向是该任务的设计与评审账本，不开 issue、不在 issue 上评论。

证据目录：`docs/write-surface-closure/evidence/cycle-53/lane-a/`，下面简写为 `E/`。

## Escaped defect

- 症状：
  1. 合并实体与它的输入、视图与它的基、同一个基的两个视图，用不同的名字指同一个物理列。两条计算各从一个名字声明它，`Schema::compile` 接受。两条计算轮流覆盖同一列，每条都被授权。
  2. 由计算拥有的关系以外键存储时，同一个外键列可以再属于另一条关系，编译接受。
  3. `KeyedProjection` 的键列、`auto_create_host` 建宿主用的宿主列，可以是这条计算永远写不了的列。声明通过编译，每一次派发到运行时才失败。
- 证据（测试输出）：`E/red/column-owner-native.txt`、`E/red/column-owner-js.txt`。症状 1 的行如 `merged_then_input: 5 3 9`，两条声明都被接受，应得 5 的列是 3。
- 层：core（`src/core/compile.mbt` 的 `enforce_theorem_1_unique_owners`）；运行期一侧是 `src/runtime/write_authorization.mbt` 对宿主键列的再核对。
- 根因：唯一属主按「记录名加列名」核对，只向合并实体的方向展开；授权规则用的 `Schema::is_derived_field` 按 `expand_derived_field_owners` 展开，含视图。两处对「同一个物理列」的定义不同。点名写的键列没有在编译期核对过，只留给运行期。
- 最近的现有测试（路径）：`src/core/open_schema_compile_test.mbt` 的 `Open Schema Theorem 1…`。应负责的 lane：compile。
- 逃逸证明：`bash scripts/escape-proof.sh --target native src/core bccb5bb 'Open Schema Theorem 1*'` → `ESCAPE-PROOF: green`（`E/red/nearest-column-owner-native.txt`）。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：既有测试只让两条声明用同一个记录名，缺「不同的记录名指同一个物理列」这一维。
- 要补的覆盖：`src/declared_column_owner_test.mbt`，四个测试块。维度是两个名字的关系（合并与输入、嵌套合并、视图与基、嵌套视图、重叠或不相交的两个视图）× 声明的种类（计算、状态机、关系、外部过程、定时触发）× 声明的次序，加外键列与键列各种情形；接受的情形经派发核对值。
- 类别普查（修复后）：

  | 拥有一列的声明 | 核对时怎样展开 |
  |---|---|
  | 属性上的计算、`Property` 与 `Properties` 绑定 | `expand_derived_field_owners` |
  | `RecordStateMachine` 的列 | 同上 |
  | 外部过程的围栏列与结果列 | 同上 |
  | 定时触发 `on_due_patches` 的列 | 同上 |
  | 由计算拥有、以外键存储的关系 | 外键列按宿主实体展开，不与任何别的关系共用 |
  | 点名写的键列（`KeyedProjection`、`auto_create_host`） | `validate_named_write_columns`：不属于别的声明，并且是这条计算写得到的列 |

  不在本条，交该任务登记：
  - 两条都没有计算的关系共用一个外键列仍被接受。它不涉及计算的写权限。
  - `auto_create_host` 的宿主是合并实体的输入时，建宿主的语句总是报 `ON CONFLICT` 与唯一约束不匹配，两库相同，与有没有关系无关（`E/02-host-key-recheck-compared.txt` 后一半）。没有写入任何行。
- red-first 证明：`bash scripts/escape-proof.sh --target <native|js> src bccb5bb 'declared column owner*'` → 4 块全部失败，`ESCAPE-PROOF: red [test-failure]`；修复后 4 块通过，native 与 js（`E/green/`）。
- 运行期再核对的删除：两项证据。
  1. 把那一段改为 `abort` 后跑 native 全量，1115 个测试通过，没有一次到达（`E/01-host-key-recheck-implied.txt`）。
  2. 把旧的那一段原样放进探针，对枚举出的声明与现在的规则逐一比较（`E/02-host-key-recheck-compared.txt`，探针在 `E/probes/`）：宿主是普通实体、有视图的基、合并实体的输入，一至两条关系在三种基数、是否自关联、是否由计算拥有、两种次序上的组合。编译接受的 900 例里 864 例旧的也放行。其余 36 例都是一种形状：合并实体的两个输入各有一条端点名相同的关系，别的输入的那条由计算拥有。旧的核对按物理表找外键，把那一列当成本输入的，拒绝有误，且只在那条关系后声明时才拒。这种形状的写在运行时另有原因不能成功（见普查末尾）。
- 既有测试：`src/core/accepts_manual_value_test.mbt`、`src/computation_write_authorization_test.mbt`、`src/runtime/write_authorization_wbtest.mbt` 里把两个属主或写不了的键列当作合法声明的块，改为在编译期被拒（该任务 `test-changes.md`）。
- 最小 schema 复现（下游报告时必填）：不适用（该任务的复评查出）。
- 依赖缺陷（仅 C2）：不适用。
