# On SQLite the id of a deleted record is given to another after a restart

```escaped-defect
issue: #23
tier: full
mechanism: dialect-divergence
module: storage
lanes: facade-e2e, pg
status: closed
fix-commit: 85fc5a4e
```

内核改造时登记的 OOS-94。

## Escaped defect

- 症状：SQLite 上，删掉编号最大的记录、重新启动，下一条记录得到同一个 `rec_<n>`。按编号留下的东西（计算的状态、发件箱、定时触发器、应用自己存的引用）会落到新记录上。两个运行时开着同一个库时，不用删，直接给出同样的编号，后一个建行失败。
- 证据（`cb308808`）：`src/id_given_once_test.mbt` 的 `rec_… is given again`；两个运行时的一条报主键冲突。
- 什么时候露出来：交互默认要记事件，事件也是一条记录，拿走这次派发的最后一个编号，所以通常盖住了被删的。事件不记（`Ephemeral`）或被清理掉，或者应用自己写了更大的 `rec_<n>` 又删掉时，就露出来。
- 层：storage。
- 根因：PostgreSQL 的编号来自库里的序列。SQLite 的计数只在内存里，启动时取现存记录的最大编号加 1；已经给出、记录又不在了的，看不见。
- 最近的现有测试：`src/storage/storage_test.mbt`，只在一个 `ERStorage` 之内建行。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：测试机制正常，缺的是「重新启动」与「两个运行时」这一维。

## 修复

- 计数存进库里：一张只有一行的表，名字与 PostgreSQL 的序列相同（`_axiom_id_seq`，本来就是保留的名字）。一条语句完成「取较大者、加 n、返回」，在建行的同一个事务里，与 PostgreSQL 一样以库为准。
- 内存里的数留作下限：回滚之后，这个进程不会再给出事务里已经给过的编号。
- 应用自己写的 `rec_<n>` 也推动它，与 PostgreSQL 相同。
- 编号到头时：内存里的下限可能是回滚过的，所以丢掉它，只以库里的计数为准再试一次；库里也到头了就报 `no automatic id is left`。以前最后一行删掉之后会把它的编号再给一次，`src/patched_int_kept_or_refused_test.mbt` 有一句照那样断言，改了。
- 没有这张表的旧库：启动时建，按现存的记录起算，与以前相同；没有经过 `setup` 的，第一次发编号时建。升级之前已经删掉的编号无从得知。

**测试**：`src/id_given_once_test.mbt`：建行的每条路（单条、批量、关系），重启之后有没有再 `setup`、记不记事件各一遍；应用自己写的编号；两个运行时；没有这张表的库，先回滚一次再建。

**red-first 证明**

命令是 `bash scripts/escape-proof.sh --target <t> src <ref> "ids:*"`，修复前 `cb308808`，修复后是本分支改完的代码；native 与 js 结果相同。

| 测试 | 修复前 | 修复后 |
|---|---|---|
| `ids: the id of a deleted record…` | red：`Sqlite: rec_1 is given again` | green |
| `ids: one the application chose…` | red | green |
| `ids: two runtimes on one database…` | red：第二个运行时建行失败 | green |
| `ids: what is rolled back…` | green（不让它变坏） | green |

**类别普查。** 内核里只存在内存、重启后可能与库不一致的状态：逐个看过各包结构里的 `mut` 字段与 `Ref`。

| 状态 | 结论 |
|---|---|
| `ERStorage.next_id` | covered |
| `ERStorage.id_synced`、`id_table_there`、`no_older_state` | 只省去重复的核对，重启后重新核对 |
| 序列、状态机、计时器、发件箱、异步任务的编号与状态 | 在库里 |
| 没有给大对象存储而 schema 声明了 `ExternalBlobRef` 时，自动用的 `InMemoryBlobStore` | **没有改**：列里的描述还在，内容随进程消失，之后读报 `NotFound`。是默认值该不该有的问题，已报告 |
| 登记的处理器、连接、租约、一次派发之内的计数 | 本来就只属于这个进程 |

**开销**：内存库上逐条建行每行多约 10 微秒，批量建行量不出差别。
