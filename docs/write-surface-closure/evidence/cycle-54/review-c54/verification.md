# 复评 c54 的取数与试跑

基点 `68b619d`（产品代码与 A 路 `3a17f19` 相同）。在仓库之外的克隆里跑，没有跑全量。

## 1. (A) 问规则读的，与随后用的，是不是同一份

探针 `probes/zz_rv54_test.mbt.txt`、`probes/zz_rv54b_test.mbt.txt`，放进 `src/` 后用 `moon test --target native|js src/zz_rv54_test.mbt` 运行。改动由测试的驱动在第 k 条语句（含开事务）之前触发，不靠时序。输出 `01-handed-over.txt`、`01-tree.txt`；试改 `01-trial-fix.diff`。native 与 js 的输出逐行相同。

| 来源 | 基点 | 试改 |
|---|---|---|
| `hydrate_lookups` 的十个公开入口，查询时清空或替换 `lookups`，两库 | 十个都交出机密明文 | 十个都没有这一列 |
| 同上，改的是一项里面的数组（列名、连接的列） | 都没有这一列 | 相同；所以副本断一层就够 |
| `Get`，不写事件，带 `iterative_scan`，核对之后改排序，PostgreSQL；有无数据策略各一 | 返回到机密向量的距离 | 返回原来那一列的距离 |
| `Get`，写事件的一路，与不带 `iterative_scan` 的各路 | 核对之前改的被拒，之后改的不生效 | 相同 |
| 动作的 `find_records`、`find_one`、`find_page`（两种分页，偏移分页另取第二页）、`lock_records`，请求的 12 种改法，在每条语句之前各改一次 | 幂等记录里没有明文，两库 | 相同 |

- **探针能不能看见泄漏。** 去掉 `ActionWriteContext::find_records` 登记机密的一段再跑，`find_records` 一行报出泄漏，别的行不变。输出 `01-detector-control.txt`。
- **试改与既有测试。** 用到 `hydrate_lookups`、`GetQueryOptions` 或 `iterative_scan` 的 10 个既有测试文件在试改上逐个跑过，共 43 个测试，native 与 js 都通过。
- **规则的调用处。** 人口由 `rule_sites.py` 给出，输出 `01-rule-sites.tsv`，135 行（派生列守卫 24、写权限 37、审批 3、序列 1、机密 70）。这份命令是在 (A) 提交之后、主 agent 问到完成条件的证据时补的，先后为 126、128、135 行，以最后一版为准：写权限一组与 P1 认的闸（`lane-a/p1/p1.txt` 首行）对过，补了 `own_state_key`；又补了不经规则函数、直接写出拒绝的三个函数（第四个 `advance_external_process_fence` 原已在表里）。收调用方给的机密集合、随后存下文字的公开函数只有 `OutboxEngine::fail_outbox`（查 `.mbti`），在表里。逐行写来源由返工交付，我没有逐行填。我读过的是：对 `collect_secret_columns`、`append_record_secret_values`、`collect_secret_values_from_*`、`redact_*`、`is_property_path_secret`、`merge_get_*` 的全部非测试调用处逐个看过输入的来源。读方法里收下应用可变值的只有上表前两类；`rerun_post_commit` 收下应用的事件，在第一条语句之前复制（已锁定）。派生列守卫、写权限、审批与序列四组在 A 路两次验收里已锁定，这里只核对了每个调用处所在的声明开头确有副本，或输入是内核自己造的；`BusinessTransactionScope` 与 `StorageTransactionScope` 的写方法除外（M-06 删除）。
  - `storage` 包里的机密规则（写失败时按写入的列替换错误文字）在失败之后才读调用方的 Map。能到这里的公开函数都要能力参数，应用只能经动作或计算上下文到达，那里已取副本；`TestWriter` 不取，它是测试支撑。读码。
- **读请求中途被改的后果**（OOS-45）。查询树核对之后把子节点下标改成越界：一开始就越界，报 `InvalidQuery`；核对之后改，native 与 js 都是数组越界，进程中止（`01-tree.txt`）。

## 2. (B) 各批与两处待改代码的交集

`batch_files.py`，输出 `02-batch-files.txt`。对 10 批 347 行，查每行是不是、或条目里有没有点名两处改动碰到的声明：卡片 4 的返工，与 M-06 第 (5) 步（B 路 `lane-b-step4/step5/trial.patch` 的删除清单，七个直写方法本身除外）。

- 卡片 4 的返工：10 批都不相交。
- 第 (5) 步：A1 有 3 行就是被改的声明（TR-151、TR-153、TR-155），9 行点名；第四个被改的写方法 `ensure_group_host_by_key` 是 TR-158，已加闸，归关闭类（`lane-a/closing-rows.txt`），不必裁定，所以不在这 10 批里。A6、A8、A9、A10 共 7 行；A2、A3、A4、A5、A7 没有。
- **限制。** 这些行还没有裁定，条目里只有派生出的文字；裁定时写下的依据可能点名更多。所以 A2 先做的条件是 `M4` 定下之后对依据再核对一次。
- H-3（将改 `BusinessTransactionScope::dispatch`，可能加一种 `RuntimeError`）：条目里点名这个作用域或 `RuntimeError` 的只有 A9 的 HX-140 与 A8 的 TR-113。用文字搜索查，不在 `batch_files.py` 里。
- 另用文字搜索看过：条目里提到 `src/runtime/read_query.mbt` 的只有 A8 的 HX-057、HX-124，在第 5 轮。

## 3. (C) 与 (D)

没有新的试跑。(C) 读了 A 路续验记录与它的 `probes/zg-out.txt`，以及 `resolve_setup_acceptance` 和 `pg_transaction_protocol_test.mbt` 的屏障。(D) 的数取自 `retro.md` 的派发记录与账本 N-118 至 N-134。
