# A mark on a column of a merged table held for some of its inputs only

```escaped-defect
issue: #23
tier: full
mechanism: admission-policy
module: core, storage, runtime, async_computations
lanes: facade-e2e, compile, pg
status: closed
fix-commit: cc9e9d40f77345211d6bd73723e5c40e12cbc991
```

登记表里的编号是 OOS-103 与 OOS-115（`docs/write-surface-closure/write-surface-closure-review.md`）：同一个根因，同一次修复。没有视图作输入时也会发生的（下面的 1、2）是 OOS-115，其余是 OOS-103。不另开 issue。

## Escaped defect

- 症状。合并实体、合并关系的几个输入共用一张表。`Secret`、`Pii`、`ExternalBlobRef` 可以标在合并者的 `common_properties`、合并者自己的属性、或一个输入上：
  1. `Secret` 标在合并者上：发件箱的载荷带出原值。不需要有视图作输入。
  2. `Pii` 标在合并者上：`erase_subject` 一行也不擦，也不报错。不需要有视图作输入。
  3. 有一个输入是视图时，`Get` 读输入交回机密列的原值，也能按它筛选；写失败的错误里引用的值不抹去；大的值留在行里，没有外存。
  4. 有一个输入是视图时，标在一个输入上的 `Secret`，别的输入的同名列读得出来。没有视图时读不出来。
- 证据：`src/merged_column_marks_test.mbt` 在 `c3e3e64b` 上失败，逐例列出哪一种声明、哪一个输入、哪一项不对，例如 `marked on what merges, with a view true: the error of a write of Two tells the secret`。
- 层：core（计划里每个记录有哪些机密、个人信息、外存列），读这份计划的 storage、runtime、async_computations。
- 根因：第 4 遍只看记录自己声明的属性，合并者与输入各有各的一份。读的一侧各自去补：有的按物理表名找计划，有的把合并者与输入的并起来，有的只看自己。有视图作输入时，表的物理名是 `__<合并者>_base`，没有记录用这个名字，找不到计划就当作没有这种列。
- 最近的现有测试：`src/core/v21_secret_pii_and_compile_test.mbt` 的 `core: FieldSensitivity::SecretPii helpers, validation, and Pass 4 propagation across views and payloads`；`src/runtime/v2_compliance_secret_pii_test.mbt` 的 `@sensitivity(Secret) full-channel zero-leak audit…`。应负责的 lane：compile、facade-e2e。
- 逃逸证明：`bash scripts/escape-proof.sh src/core 7c54ace975467484f9965fb524c2738222b195c8 'core: FieldSensitivity*'` → `ESCAPE-PROOF: green`。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：测试机制正常，出口也测得全，缺的是「标在哪里」与「输入是不是视图」这两维。
- 修复：
  - 第 4 遍按表算一次。机密列与外存列取同一张表里全部记录的并集；外存的上限不同时取最小的。个人信息取自己的、组成它的与它所属的，不取兄弟输入的：主体的路径是那个输入自己的。
  - 读的一侧只读计划。`EntityToTableMap::secret_columns`、`external_blob_columns` 按记录名取，合成的表名对到表里的一个记录；原来各处的补法删去。
- 要补的覆盖：`src/merged_column_marks_test.mbt`，根包黑盒，两库。维度是实体与关系 × 标在三处 × 有没有视图作输入；每例核对外存、四个名字的 `Get`（内容与筛选）、读过一行之后抛出的错误、发件箱、擦除。写失败的错误也核对：触发器拒绝这一行，并把机密的值写进错误里。在没有本条修复的 `ec52dfdd` 上失败（SQLite，native 与 js，`ESCAPE-PROOF: red [test-failure]`）：`marked in common, with a view true: the error of a write of Two tells the secret`。读过的值，在没有本条修复的 `06d8015a` 上失败（SQLite，native）：`marked on what merges, with a view true: the error after a read of Two tells the secret`。
- 类别普查（修复后）：

  | 读机密、个人信息、外存列的地方 | 状态 |
  |---|---|
  | `Get` 的内容与筛选、排序；读过的值进了错误；发件箱载荷；外存；擦除 | covered：上面的测试 |
  | 审计行与钩子收到的事件的脱敏、`Tree` 子树、`fetch` | 与 `Get` 用同一个函数，只读过代码 |
  | 载荷里的记录（`EntityRef`、`RelationRef`，沿关系走到的也算）：事件行、动作与提交后回调的错误、幂等摘要 | covered：`src/merged_marks_in_a_payload_test.mbt`，两库，声明的维度与上面相同。`SchemaSecrets` 与编译时「指名机密」的检查用第 4 遍的同一个函数，没有另一份规则。在没有本条修复的 `cee0c5d4` 上，这条测试（SQLite，native）失败：没有标的输入，三处都带原值，只差机密的两笔算成两笔 |
  | 发件箱、计时器、外部过程的字段与幂等键指名机密列 | covered：`src/core/secrets_not_named_test.mbt` 的 `a field that another record of the table declares secret cannot be sent`，只测发件箱；另外几处用同一个函数，只读过代码 |
  | 定时触发的载荷 | 与发件箱用同一个函数，只读过代码 |
  | 编解码报错里的抹去（`collect_codec_secret_columns`） | 按记录名读同一份计划，只读过代码 |

- 既有测试：改了 `src/core/compiler_passes_test.mbt` 的断言。宿主实体的 `@storageMode` 列与同表的另一个记录是同一列，两边现在都有，上限取小的。
- red-first 证明：修复前的参照是合入的 `7c54ace9`，在 `e9f5ab83`（并入 `6a3a44e2` 之前）的树上取；更新的测试树用到后来的接口，换到这个参照上编不过。native 与 js 都是 `ESCAPE-PROOF: red [test-failure]`。

  | 命令（`bash scripts/escape-proof.sh --target <native\|js>` 之后） | 修复前失败 |
  |---|---|
  | `src 7c54ace975467484f9965fb524c2738222b195c8 'a mark on a column of merged entities holds for every input (SQLite)'` | 机密列、个人信息与大对象的标记对一部分输入不生效 |
  | `src 7c54ace975467484f9965fb524c2738222b195c8 'a mark on a column of merged relations holds for every input (SQLite)'` | 合并关系也一样 |
- 最小 schema 复现：在测试文件里。
- 依赖缺陷（仅 C2）：不适用。
