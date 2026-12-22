# 工作者提案（第 53 圈 A 路，M-04 第 (6c) 步，运行期与声明一侧）

本文件是改动与验证的索引。判据：设计第 6 节 M-04 (6)「复评 c51 放进 (6c) 的结果」，D-11 (iv)、D-13 (iii) (I1)、D-19，账本 N-80 (6)、N-86、N-89 (1)(5)、N-90 (3)、N-93、N-103 (4)、N-104 (4)(5)，第 52 圈 A 路验收「不阻塞的记录」第 1 条。`E/` 指本目录。父提交 `2b96e69`。

## 1. 每条性质：提交、做法、为什么成立

每一行可以单独锁定。红测试与修复分开提交；台账在 `docs/escaped-defects/2026-12-22-<名>.md`。

| 条 | 红 | 修复 | 台账 |
|---|---|---|---|
| 0 转述为 `ComputationFailed` 的一处定义 | 无（重构） | `9f30152` | 无 |
| 1 一个物理列一条声明 | `bccb5bb` | `005b01f` | `one-column-has-two-declared-owners` |
| 2 `__axiom_` 字典名 | `02816a1` | `f060475` | `reserved-dictionary-name-compiles` |
| 3 手工序号只在建行时有效 | `707f145` | `1090ffe` | `computation-changes-a-settled-sequence-number` |
| 4 全局值的事件 | `c093e66` | `3bc5ce7` | `global-value-written-through-context-does-not-propagate` |
| 5 输出越出的归属 | `ac33ea2` | `f037f72` | `refused-output-blames-the-writer-of-the-fact` |
| 6 作废的范围 | `609b339` | `ceac3b6` | `async-invalidation-deletes-tasks-of-other-rows` |
| 7 `declared_target` 并入 | 无（重构） | `ae65774` | 无 |
| 8 验收留下的测试缺口 c、e、f、g、h | 无（代码本来就对） | `c3f9208` | 无 |

其后只有测试与注释：`c74be0f`（作废的测试不用新接口，才能放到旧代码上编译）、`28288b6` 与它之前的一个文档注释提交、`ebbfc6d`。产品代码在 `ceac3b6` 定稿，`src/` 在 `ebbfc6d` 定稿。

1. **一个物理列一条声明**（`src/core/compile.mbt`）。唯一属主的核对与授权规则改用同一个展开 `expand_derived_field_owners`，含视图。授权规则问「这一列属于谁」时用的就是这个展开，所以编译通过之后答案至多一个。由计算拥有、以外键存储的关系，外键列不与任何别的关系共用。点名写的键列由 `validate_named_write_columns` 核对：不属于别的声明，并且这条计算写得到。运行期对宿主键列的再核对已删去。删之前把它改为 `abort` 跑过全量，没有一次到达（`E/01-host-key-recheck-implied.txt`）；又把旧代码放进探针，与现在的规则在枚举出的声明上逐一比较，编译接受而旧的会拒的只有一种形状，见第 4 节第 7 条。
2. **字典名**（`src/core/schema.mbt`）。报 `InvalidIdentifier(kind="RealDictionary")`；`Schema::new` 同样。
3. **序号**（`src/runtime/protocol.mbt`、`row_insert.mbt`）。计算给的序号不进改行的语句：先取出，与已有的行比，相同就继续写其余的列，不同就报 `DerivedFieldWriteForbidden`；写之后对改到的行再比一次，挡住两步之间别的事务建出的行。按键写入时，号只作为新行的值。
4. **全局值**（`src/storage/global_state.mbt` 的 `change_global_value_in_tx`）。比较、写入、造事件在一处，值没有变就没有事件。上下文方法把事件记进这次调用的写入事件，与写行相同；返回 `Value` 与异步结果都经它。
5. **归属**。框架替计算写的 13 处（`Transform` 6、`KeyedProjection` 5、异步引擎 2）都经 `output_write_error`。计算自己调上下文方法时，拒绝原样交回；异步回调里原来被包成 `ComputationFailed`，照 D-19 改为原样。
6. **作废**（`src/async_computations/engine.mbt`）。一行的范围认 `Property` 与 `Properties`，其余目标报 `RuntimeError::Unsupported`，不执行语句。排除表的四处与依据在 `E/p1/exclusion.tsv`、`E/p1/facts.md`。
7. `ComputationTarget::of_binding_target` 改为公开，异步引擎用它。

## 2. 修改的文件

- **产品**：`git diff --stat 2b96e69 ebbfc6d -- src ':!*_test.mbt' ':!*_wbtest.mbt'`。没有改 `src/migration`。
- **公开接口**：多三个符号，HX-192–HX-194；没有删除或改签名。
- **既有测试**：`test-changes.md`「M-04 第 (6c) 步（运行期与声明一侧）」。
- **新增测试**：六个文件，同一文件「新增测试文件」。

## 3. 验证命令与结果

PATH 按 AGENTS.md；PostgreSQL 只用 `127.0.0.1:55439` 的隔离库；在仓库根目录运行。`<暂存>` 是仓库外的一个目录。

| 检查 | 命令 | 结果 | 输出 |
|---|---|---|---|
| 先红，与最近的既有测试 | `TMPDIR=<暂存> bash E/red.sh E/red`（第二个参数只跑名字以它开头的） | 六组红测试在各自的红提交上都是 `red [test-failure]`，native 与 js（字典名另有 wasm-gc）；六个最近的既有测试都是 `green`，native | `E/red/` |
| 后绿 | `bash E/green.sh 2b96e69 ebbfc6d E/green` | 13 个文件合成一次调用，109 块全部通过，native 与 js；字典名在 wasm-gc 上 1 块通过 | `E/green/` |
| 变体 | `python3 -I docs/write-surface-closure/evidence/process-review-3/variants.py "$PWD" 28288b6 <暂存> E/variants.json` | 72 个：53 个对着本步自己的改动；19 个对着 c、e、f、g、h 组，其中 18 个取自第 52 圈验收者的变体，h 组的一个由本路写。71 个被抓到；c06（触发器的列只按自己的记录名核对）没有。补两种情形之后，在 `ebbfc6d` 上重跑 c03、c06，都由指定的文件抓到 | `E/variants.txt` |
| P1，运行时各组入口 | `TMPDIR=<暂存> bash E/p1/run.sh 28288b6` | 无闸的写声明 0；排除 13 条，其中本步新加的 4 条都恰好报出一次。报 `EXCLUSION-NOT-APPLIED` 的 10 条只从迁移入口到达，本次没有跑那些入口，所以 `p1t.py` 退出码 3 | `E/p1/` |
| `ci.sh` | `bash scripts/ci.sh`，经锁 | 退出码 0；`dca7d9b`（`src/` 同 `ebbfc6d`）上 wasm-gc 91、native 1137、js 1104（基线 90、1111、1078）；其后只有记录的提交 | `E/ci.txt` |

## 4. 偏离与请主 agent 定的事

1. **没有点名而改的既有断言**，都因性质直接相反：一列两个属主（1 块）、写不了的键列（4 块）、给已有的行改号（2 块）。逐条在 `test-changes.md`。
2. **第 1 条比复评的试改多拒三种声明**，都符合设计写的性质。(a) 由计算拥有的关系，外键列与别的关系共用（合并与输入、视图与基，两个方向）：原来能编译，两方写同一列。(b) 关系的 `id` 作 `KeyedProjection` 的键，(c) 连接表、对端、存进合并关系的关系的端点作宿主键：原来能编译，每次派发必然失败。
3. **范围与目标不相配时报 `Unsupported`**，不用复评试改里的 `ComputationFailed`：这是调用方给错了参数，不是计算失败。
4. **给有号的行写空值也被拒**。`Transform` 的输出若对有号的行显式给空，原来会把号清掉，现在失败。不给这一列的不受影响。
5. **不存在的列也归属到计算**（`Storage(UnknownProperty)` → `ComputationFailed`），D-19 只写了越出。
6. **`NaN`**：值为 `NaN` 时与自身不等，再写一次仍有事件。三处旧的比较都如此，没有改。
7. **删去的再核对有一种形状与编译的答案不同**：合并实体的两个输入各有一条端点名相同的关系，别的输入的那条由计算拥有。旧代码按物理表找外键，拒绝了本输入自己的键列，而且只在那条关系后声明时才拒。按「各输入的列各是各的」（`src/runtime/write_authorization_wbtest.mbt` 的「records that share a table …」），现在的放行是对的。这种声明的写在运行时仍不成功，原因是第 5 节第一项的第 4 条，没有越权的写。
8. **`docs/architecture/axiom-v2-architectural-decisions.md` 第 77 行的「派生目标唯一写者定理」没有改**。它写的仍然成立，但没有说合并、视图的别名也算同一列。建议随 M-07 的文档一起补，请定。

## 5. 要登记账本的内容

- **设计 D-19 P1 的排除表加四行**：`insert_pending_task_in_tx`、`invalidate_unapplied_in_tx`、`upsert_scheduled_trigger_in_tx`、`cancel_scheduled_trigger_by_key_in_tx`，依据在 `E/p1/facts.md`。
- **不在本步范围、没有改的四处**（第 2 条后来查明涉及计算的写权限，见该条的更正；其余三条照原样）：
  1. 两条都没有计算的关系，经视图与基共用一个外键列，仍被接受。
  2. 视图上的关系，外键列名与基的属性同名时，外键列不会被建出来，编译接受。**更正**：原来写「不涉及计算的写权限」不对，当时没有试由计算拥有的情形。两方有一方由计算、外部过程等声明拥有时，两方互相覆盖，由返工改为编译拒绝（`evidence/cycle-53/lane-a-rework/`）。
  3. `src/core/compiler_passes.mbt` 的 `inline_fk_map` 没有排除存进合并关系的关系。
  4. `auto_create_host` 的宿主是合并实体的输入时，建宿主总是失败：`ON CONFLICT` 与唯一约束不匹配，两库相同，与关系无关。失败关闭，既有行为（`E/02-host-key-recheck-compared.txt`、`E/probes/`）。
- **OOS-26 的升级说明要加的**：第 1、2 条使原来能编译的声明不再编译；改号被拒；经上下文写全局值现在会引起下游计算；异步返回的越出由 `DerivedFieldWriteForbidden` 变为 `ComputationFailed`，回调自己越权则相反；`invalidate_unapplied_tasks` 对没有行的目标给一行的范围时报错。
- **以前各步的变体**：`mut50` 里「异步回写全局值的次序」改的那几行已不存在，该变体作废。
- **PR 描述里要点出的机制条目数**：`compile-validation` 加 2，`incremental-derivation` 加 2，`admission-policy` 加 1，`error-classification` 首次出现。
- **合并时**：迁移一侧的两份副本（全局值的比较与事件、归属的转述）由 B 路替换；P1 的迁移入口在合并之后跑。
