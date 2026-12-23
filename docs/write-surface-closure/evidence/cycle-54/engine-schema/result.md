# 引擎用另一份 schema 时写到哪里（探针，第 54 圈）

源码是 `978c3e8`。控制器与建库用 A，被试的引擎用 B，其余引擎用 A（第 4 条的过程与 5y、5x 里，几个引擎一起用 B，见各条）。每条都有对照：引擎也用 A。宿主实体在 A、B 里相同，除非该条写明。

- 探针 `engine_schema.mbt.txt`，14 个测试；输出 `output.txt`，76 段，段头是「条目 | 库 | 引擎用哪份 schema」。
- SQLite 与 PostgreSQL 的输出逐行相同，native 与 js 的输出也逐行相同，所以只存一份。
- 探针只打印，不断言；测试「通过」只说明跑完了。

## 复跑

```bash
cp docs/write-surface-closure/evidence/cycle-54/engine-schema/engine_schema.mbt.txt src/async_computations/zz_engine_schema_test.mbt
```

```bash
AXIOM_PG_URL=postgresql://axiom:axiom@127.0.0.1:55439/axiom_default moon test --target native src/async_computations/zz_engine_schema_test.mbt | python3 docs/write-surface-closure/evidence/cycle-54/engine-schema/group.py /dev/stdin
```

js 把 `native` 换成 `js`。跑完删掉 `src/async_computations/zz_engine_schema_test.mbt`。

## 看到什么

| 条 | B 与 A 的差别 | 引擎用 B 时 | 对照（引擎用 A） |
|---|---|---|---|
| 1 | 多一条 `OutboxSpec` `b_only_out` | 派发成功；`_Outbox_` 有 `a_out`、`b_only_out` 两行；宿主行与对照相同 | 只有 `a_out` 一行 |
| 2 | 多一条带 `on_due_patches` 的触发器 `b_only_due` | 派发成功；`_ScheduledTrigger_` 有 `a_due`、`b_only_due` 两行。用 A 的控制器排空：`a_due` 触发；`b_only_due` 得 `FailedRetry`，`unknown ScheduledTriggerSpec 'b_only_due'`，第 6 次转为 `dead_letter`。宿主的 `result_b` 一直是空。用自由函数排空与用引擎 B 自己的方法排空，结果相同 | `a_due` 触发，`result_a` 写上 |
| 3 | 多一条 `ExternalProcessSpec` `b_only_proc` | 新建即满足条件、改动后进入条件，两种都报 `DerivedFieldWriteForbidden(entity="b_only_proc", field="attempt_fence")`；整个回滚：两张框架表没有行，新建的宿主不在，被改的宿主仍是原值，`_InteractionEvent_` 也没有这次派发的行。不满足条件的派发成功 | 三次派发都成功 |
| 4 过程 | 同名过程，B 的 `on_completed`、`on_expired` 写 `result_b`，A 的写 `result_a`（过程引擎与触发器引擎都用 B） | 两次结算（自由函数、引擎 B 的方法）与一次超时排空，写的都是 `result_a`，`result_b` 是空；输出与对照逐行相同 | 同左 |
| 4 触发器 | 同名触发器，B 的补丁写 `result_b`，A 的写 `result_a` | 两种排空都写 `result_a`；输出与对照逐行相同 | 同左 |
| 5 | `Card.holder` 没有 `@pii` 注解；对 `Card` 的发件箱相同 | 见下表 | 见下表 |

第 5 条，`erase_subject("Person", "p-1", …)` 之后 `_Outbox_` 的载荷（`holder` 的明文是 `PLAIN-HOLDER`）。`Card` 事实行在引擎用 B 与用 A 时都已擦除或换成 `tok`：

| 载荷 | 方式 | 引擎用 B | 对照 |
|---|---|---|---|
| 全部字段（含 `owner_id`） | `Erase` | 行已删除 | 行已删除 |
| 全部字段（含 `owner_id`） | `Pseudonymize` | `owner_id` 换成 `tok`，**`holder` 仍是明文** | 两列都换成 `tok` |
| 只有 `holder`、`status` | `Erase` | **行还在，`holder` 是明文** | 行已删除 |
| 只有 `holder`、`status` | `Pseudonymize` | **行还在，`holder` 是明文** | `holder` 换成 `tok` |

引擎用 B 时，这些行的 `subject_refs_json` 都是 `[]`。

## 另外试的：事实行

| 条 | 同名声明里 B 的差别 | 引擎用 B 时 | 对照 |
|---|---|---|---|
| 6a | 过程的 `attempt_fence_property` 是 `other_count`，A 的是 `attempt_fence` | A 的列 `attempt_fence` 被写成 `other_count + 1`：`other_count=40` 时写成 41；`other_count` 改回 0 再进入条件，写成 1（从 41 退到 1）。`j2` 两次尝试，`attempt_fence` 都是 1；第二次尝试之后交回第 1 次的结果，得 `Applied`，`result_a` 写上。到这里两张框架表都没有行（`j1` 的第二次之后只看了宿主） | 1，再 2；交回第 1 次的结果得 `StaleAttemptIgnored`；每次尝试都有发件箱行与超时行 |
| 6b | 过程的触发条件是 `status = "paused"`，A 的是 `"queued"` | 新建为 `queued`：`attempt_fence` 是 0，没有发件箱行。改为 `paused`：`attempt_fence` 写成 1，两张框架表各一行 | 新建为 `queued` 时写成 1；改为 `paused` 时不变，超时行取消 |
| 6c | 过程的宿主是 `Peer`，A 的是 `Job` | 新建 `Peer` `x1`（`queued`）之后，同 id 的 `Job` `x1`（`idle`）的 `attempt_fence` 从 0 变 1；`Peer` 自己的是 0；两张框架表没有行 | `Job` `x1` 不变 |
| 6d | 触发器的 `due_at_property` 是 `other_due`（2000），A 的是 `due_at`（9000） | 触发器行的到期是 2000。3000 时排空得 `StaleFenceSkipped`（`deadline rescheduled to future`）；10000 时排空没有到期的行；`result_a` 一直是空 | 10000 时触发，`result_a` 写上 |
| 6e | 过程的 `timeout_ms` 是 1000，A 的是 5000 | 2500 时排空即触发，`result_a` 写成 `expired by a` | 2500 时没有到期的行，6500 时触发 |
| 6f | 触发器的 `payload_fields` 是 `["status"]`，A 的是 `["amount"]`；两边的补丁都是 `taken = EventPath("amount")` | 触发，`taken` 是空 | 触发，`taken` 是 7 |

## 另外试的：载荷

- **5y**：B 没有 `@pii` 注解，过程引擎与触发器引擎用 B，发件箱引擎用 A；过程与触发器的载荷取 `holder`、`status`。
  - 引擎用 B：过程写的发件箱行在 `Erase` 与 `Pseudonymize` 之后都还在，`holder` 是明文。对照：`Erase` 后行已删除，`Pseudonymize` 后是 `tok`。
  - **对照里也有的**：`Erase` 之后，`_ScheduledTrigger_` 的行是 `cancelled`，`payload_json` 里 `holder` 仍是明文 `PLAIN-HOLDER`。引擎用 A 与用 B 都这样。`Pseudonymize` 之后，这一行的 `holder` 是 `tok`。
- **5x**：B 没有 `token` 列的机密注解，三个引擎都用 B。`_Outbox_` 的两行（发件箱、过程）与 `_ScheduledTrigger_` 的一行，载荷里都有 `token` 的明文 `PLAIN-TOKEN`。对照：三行都没有 `token`。
