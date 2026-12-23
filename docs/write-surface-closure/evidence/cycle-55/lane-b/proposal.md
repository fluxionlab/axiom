# 工作者提案（第 55 圈 B 路：机密值返工，与 H-3）

本文件是改动与验证的索引。`E/` 指本目录。起点 `aa2b533`。事实只在两条台账，本文件不重复：

- 第一组：`docs/escaped-defects/2026-12-23-secret-values-known-in-a-business-transaction.md`
- 第二组：`docs/escaped-defects/2026-12-20-business-transaction-dispatch-isolation.md`

| 组 | 提交 | 内容 |
|---|---|---|
| 一：机密值 | `1975d4b` | 红测试 |
| | `a5ecbc5` | 修复：事件里的机密值在一处登记；业务事务里的派发用事务的名单 |
| | `784c8fe` | 红测试：计算在失败的那一步里写的值 |
| | `99ab94f` | 修复：失败的传播把最后一步的事件交给调用方（`scheduler.mbt`，主 agent 同意后改） |
| | `faae9fb` | 只加测试：还没有开始尝试就被拒绝的派发，见第 5 节 AV1 |
| 二：H-3 | `642ef32` | 红测试 |
| | `aecb16b` | 修复 |
| 二：N-116 (5) | `ace75ac` | `is_hard_deletion_truthy` 合成一处 |
| 登记 | 其后的提交 | 台账、证据、提案；不改 `src/` |

两组可以分开锁定。两组都改 `controller.mbt` 与 `business_transaction.mbt`，改动点不相交。

## 1. 第一组

**收在一处。** `Controller::with_attempt_events` 建一个事件数组交给一次尝试；尝试在任何一处失败，都由它登记数组里的机密值，再脱敏错误。`execute_dispatch_attempt_in_tx`（顶层与业务事务共用）与事件源的派发都用它，各出口自己的登记删去。以后新加的出口，只要事件进了这个数组，就不用再写什么；会随失败丢掉的事件（第 1 阶段一波、擦除、传播中失败的一步）改为失败时也进数组。

**派发列出之外、沿同一性质查出并修好的**：

1. 第 1 阶段后一个钩子失败时，前一个钩子返回的事件；
2. 事件源的派发，同样两处；
3. 计算在失败的那一步里写的值。

**`scheduler.mbt` 的一处**（主 agent 同意时要求查清的）：失败之后 `events` 会比以前多出这一步的事件。读遍 `propagate_with_async_hooks` 的调用方，失败时都直接抛出，不读 `events`；`external_process.mbt` 接住后原样再抛；回滚通知只带事务号。所以除了登记机密值，没有别的变化，没有另设出口。这一条只读代码。

**行为上的变化**，都是脱敏变多：

- 业务事务里派发的 `after_dispatch_context`：返回值、重放、`_DispatchIdempotency_.context_json`，以及交给 `post_commit` 的，都按事务的名单；
- 幂等记录的 `result_json` 同样改按事务的名单，原来按这次派发自己的。

**没有接口变化。**

**没有修、照实写的**：OOS-44 的几类，按派发的界线；其余在台账普查表里标了「只读过代码」。

## 2. 第二组：H-3

`BusinessTransactionScope::dispatch` 用 `Controller::dispatch` 同一个函数（`Controller::resolve_dispatch_isolation`）求出这次派发要的隔离级，高于事务的就拒绝，在打开保存点与占用幂等键之前。次序与各入口的结论（`dispatch_internal`、保存点、嵌套的事务、`Get`、系统交互、重放）在台账的表里。

**对使用者的影响**：在 `ReadCommitted` 的业务事务里派发要 `Serializable` 的交互，原来静默按 `ReadCommitted` 执行，现在报错；写法是把业务事务开成 `Serializable`。仓库里原有的测试没有一个依赖旧行为。

## 3. 第二组：N-116 (5)

`src/runtime` 保留一份并公开，迁移引用它。`src/migration/hard_delete_output_wbtest.mbt` 原来就逐值比较迁移与调度器，取值加了 2 与 -1。规则本来相同，所以没有红的一步。

## 4. 接口文件

`git diff aa2b533 HEAD -- '*.mbti'` 只有 `src/runtime/pkg.generated.mbti` 多两项：

```
pub fn is_hard_deletion_truthy(@driver.SqlValue) -> Bool
InsufficientIsolation(interaction~ : String, required~ : @driver.IsolationLevel, actual~ : @driver.IsolationLevel, business_transaction_name~ : String)
```

后一项是 `RuntimeError` 的新一种：哪个交互、它要的隔离级、事务的隔离级、业务事务的名字。对 `RuntimeError` 逐种匹配而没有兜底分支的使用者要加一个分支。

## 5. 变体

用 `variants.py` 在 native 上跑，都在 `ace75ac` 上（`again4` 在 `faae9fb` 上），经锁；除下面写明的，都是 2 棵树。清单与结果在 `E/variants/`。

**第一组（`group1.json` 25 个，`group1b.json` 3 个）。** 包括第 54 圈的 K1、K4、K5、H1–H3 与验收者的 AV1、AV2、AV6、AV7，原文变了的按现在的代码改写。24 个有测试抓到，4 个没有：

| 变体 | 为什么 |
|---|---|
| G2 `with_attempt_events` 登记之后不脱敏错误 | 等价：调用方（业务事务的派发、顶层派发、事件源的派发）用同一份名单再脱敏一次 |
| AV1 缺省的 `Abort` 之下，派发抛出的错误不脱敏 | 在 `ace75ac` 上没有抓到，补测试后抓到，见下 |
| G8 失败时不交出自动建的宿主的事件 | 没有写出能单独看见它的测试。建宿主的写入口要内核凭证，只有内置的分组聚合用；宿主的分组键取自来源行，那一行的事件一般已带着同一个值。只读过代码，不敢说等价 |
| H3 第 1 阶段一波不按「需要完整旧记录」的表取旧记录 | 与第 54 圈相同：没有那张表时一律取完整的旧记录，只多不少 |

**AV1。** 从尝试里出来的错误，在 `with_attempt_events` 里已经按事务的名单脱敏过，所以外层这一处单独去掉，对它们没有影响；两处同时去掉就被抓到（`group1b.json`：业务事务 G2+AV1，顶层 G2+T，事件源 G2+E）。外层仍是唯一一处的，是尝试开始之前的错误。读过这一段的报错：找不到交互、可见性、载荷校验、保存点的驱动错误、隔离级、幂等键的解析。能带上应用给的任意文字的是找不到交互（事务体把已知的机密值当成交互名），`faae9fb` 为它加一格；此后单独去掉 AV1，两库都失败（`again4.txt`）。

验收者的 AV5（处理器报错时不登记事件）现在就是 G1：登记只剩一处，去掉它，两份新测试的 4 块都失败。

**第二组（`group2.json`，13 个：I1–I10 是 H-3，D1、D2m、D3 是 N-116 (5)）。** 12 个有测试抓到。没有抓到的一个是 I8：准入条件的回调抛出 `InsufficientIsolation` 时改报 `AdmissionDenied`。内核不会从准入条件里抛这种错误，只有应用自己构造才有；这个分支照同一函数里其余各种错误的写法加上，没有测试。

**以前各步的（`again.json`，53 个）。** 从 `evidence/` 的清单里取出原文还在、改动点落在本次改过的声明里的。分两次跑：`again-part1.txt` 20 个，`again2.json` 33 个。前一次停掉重来，是因为许多个要跑完整套测试才有结论，占着锁太久；后一次给每个变体指定了以前抓到它的测试文件。

第一次的 20 个：16 个有测试抓到，O2、A4 使 native 的测试进程中止，A7 编译不过（用了第 54 圈已删除的字段，同一规则的等价写法在第二次里），m50 C（自己写的事件丢掉关系的键）没有测试抓到，以前各圈都是如此。O2 停在 `scheduled_trigger_test.mbt:1832`、A4 停在 `v21_transactional_audit_test.mbt:784`，都是取那个应有的值的 `unwrap`，js 上单跑一个文件看到，与第 54 圈相同。

第二次的 33 个，依主 agent 的安排改用第二把锁、1 棵树，指定的测试没有抓到的不跑整套（用 `variants.py` 的副本，只去掉「没有抓到就跑整套」一步）：28 个有测试抓到；S9 编译不过（同样用了已删除的字段，等价写法在清单里，已抓到）；AV4 第一次漏写了以前抓到它的测试文件，补上后抓到（`again3.txt`）；另外 3 个在指定的测试文件里没有抓到。

合计 53 个，除去两个编译不过、另有等价写法的，是 51 个：45 个抓到，2 个中止，4 个没有抓到。**没有抓到的 4 个以前都记过，没有新出现的**：

| 变体 | 以前的记录 |
|---|---|
| m50 C 自己写的事件丢掉关系的键 | 第 53、54 圈；这次跑了整套 |
| D2 派发失败时，事务一侧不通知钩子 | 第 54 圈提案第 4 节：派发内部已通知一次。这次没有跑整套 |
| H4 第 1 阶段的钩子不按表取旧记录 | 第 54 圈，与 H3 同一理由。这次没有跑整套 |
| P1 传播一律从第一级开始 | 第 54 圈。这次没有跑整套 |

以前没有测试抓到的 AV10（第 1 阶段一波不交给异步钩子），现在由 `dispatch_event_secrets_test.mbt` 抓到。O2、A4 在 js 上的行在 `crashed-on-js.txt`。

**补漏（`again4.json`，6 个，在 `faae9fb` 上，全部抓到）。** 挑 `again.json` 时，原文因本次改动不再恰好出现一次的，脚本直接跳过；后来用 `lost.py` 拿 `aa2b533` 与现在比，并从差异的行号重新推出改过的声明，查出 14 个这样的，另有 2 个改过的声明没有列到：

- K1、K4、K5、H1–H3、AV2 已改写在 `group1.json`，AV5 即 G1；
- E1（1 也不删）与 P2（只有 1 才删）由 `group2.json` 的 D3、D1 包含；
- E2、P1（`NULL` 也删）、H01、P1（计算的行按传播时的时钟）、W10 改写后在这里跑；
- F1 是上一圈试着加上的 H-3 拒绝，现在就是产品的规则，不再是变体。

各份结果都查过：没有一个是只靠墙钟断言或 `v2_hierarchy_retention_audit_test.mbt:395` 抓到的。

## 6. 验证

| 命令 | 结果 |
|---|---|
| `escape-proof.sh --target native\|js src/runtime <ref> 'known secret values*'` | `57e0032`：8 个测试 2 过 6 败，红；`ace75ac`：8 / 8，绿（`E/secrets/`）。`57e0032` 上通过的 2 个是原有的矩阵（`no error of a business transaction carries one`） |
| `escape-proof.sh --target native\|js src <ref> 'business transaction dispatch below the required isolation*'` | `99ab94f`：0 / 2，红；`ace75ac`：2 / 2，绿（`E/isolation/`） |
| 验收者的探针 `acceptor_probe_test.mbt.txt`，在 `a5ecbc5` 与 `faae9fb` 上，native 与 js，两次输出相同 | 卡片 1 的三种情形都已脱敏；余下的明文只有 OOS-44 的几类与作用域的读方法当场接住的错误（`E/secrets/acceptor-probe-a5ecbc5-*.txt`） |
| `bash scripts/ci.sh`，在 `faae9fb`（末次改 `src/`，与 `ace75ac` 只差一个测试文件）上 | **退出码 0**，92 / 1219 / 1186，没有失败（`E/ci.txt`） |
| 同上，先在 `ace75ac` 上的一次 | 退出码不是 0：wasm-gc 92 / 92，native 1219 / 1219，js 1186 中 10 败，见下 |
| `git merge-tree`，对 lane-a、lane-a-fix、lane-c、lane-d（`849bcf5`）与任务分支 | 都没有冲突 |

**第一次运行 js 一段的 10 个失败**，逐个（都连 PostgreSQL；重跑是在同一提交上单独跑那个文件）：

| 测试 | 错误 | 重跑 |
|---|---|---|
| `computations/bool_agg_contract_test.mbt:6745` | `DriverError.ConnectionFailed` | 12 / 12 |
| `migration/kill_resume_contract_wbtest.mbt:2145` | `ConnectionFailed("connect ETIMEDOUT 127.0.0.1:55439")` | 2 / 2 |
| `migration/hard_delete_output_wbtest.mbt:168` | 断言失败，报出的唯一一格是 `Driver(ConnectionFailed("connect ETIMEDOUT …"))` | 4 / 4 |
| 同一文件 `:225`（本次加了取值的测试） | 同上，那一格是 `_isDeleted_, Int(2)` | 同上 |
| 同一文件 `:266` | `DriverError.ConnectionFailed` | 同上 |
| `migration/migration_destructive_fuzz_wbtest.mbt:3114` | `DriverError.ConnectionFailed` | 1 / 1 |
| `migration/execution_contract_wbtest.mbt:3874` | `DriverError.ConnectionFailed` | 2 / 2 |
| 同一文件 `:1409` | `MigrationError.Driver`，输出里没有里层的错误，所以不能断定是连接 | 同上 |
| `migration/migration_generative_fuzz_wbtest.mbt:1473` | `DriverError.ConnectionFailed` | 2 / 2 |
| 同一文件 `:3645` | `DriverError.ConnectionFailed` | 同上 |

那一段时间里我自己的 `escape-proof.sh` 也在跑，可能加重了连接的负担，没有另行验证。第二次整套运行里这 10 个都通过。

测试数：起点 92 / 1211 / 1178，现在 92 / 1219 / 1186，native 与 js 各加 8，没有减少。

## 7. 要主 agent 定或登记的

1. **公开接口**：第 4 节的两项。
2. **台账**：H-3 一条由 `open` 转 `closed`；机密值一条的 `fix-commit` 改为第二次修复的 `99ab94f`。没有新条目。`2026-12-20-handler-dispatch-isolation.md` 的入口表加了一句指引。
3. **行号**：`controller.mbt` 有两百多行因为进了 `with_attempt_events` 的闭包而缩进改变，文档里引用这一段的行号随之失效；`Cap::mint()` 的非测试调用点在 `scheduler.mbt` 多 1 处。
4. **幂等键已经用过的重放，在隔离级不够的事务里也被拒绝**，不返回存下的结果。这是我定的：规则只看交互与事务，不先去读幂等记录。只读过代码，没有测试。
5. **没有测试的两处**：I8（准入条件抛出 `InsufficientIsolation` 时保留种类）与 G8（失败时交出自动建的宿主的事件）。D2、H4、P1 这次只跑了指定的测试文件。
6. **业务事务里没有单次派发的隔离级选项**：顶层可以用 `isolation_override` 写明取更低的，事务里没有对应的写法，只能把事务开成 `Serializable`。按 P-7 (a) 就是这样，列出供知悉。
