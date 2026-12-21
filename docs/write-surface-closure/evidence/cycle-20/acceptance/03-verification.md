# 第 20 圈验收：核对记录

运行的树：本分支 `4f1c6fa` 的干净克隆（验收者会话的临时目录，用完删除）。步提交 `d15ff32` 之后只有两个记录提交（`6ec7dd3` 工作者、`4f1c6fa` 主 agent；`1ae152d` 在 `d15ff32` 之前），`population.md` 与 `evidence/cycle-6/` 在其间没有变化。验收期间主 agent 另提交了 `dac8b70`（任务文件 P-17、账本 N-28），不涉及本步的文件。

## 1. 交接与独立性

- **hunk 核对。** `git diff -U0 63da1c7 HEAD -- write-surface-closure-acceptance.md` 只有 `@@ -165 +165,30 @@`，`B_acc` 上「## 工作者提案」在第 163 行：0 个越界。
- **提交顺序。** 独立裁定 `01` 单独提交于 `b9fd98c`，在读 `population.md` 的新文字、附录 G、`writeset.py` 之前。
- **偏离（第二圈连续，结构性）。** 提交 `01` 之前我读过：
  - 当前工作树的验收记录全文，含工作者提案。提案点名了 K13，第 4 条点名了 SW-025 的「数据库外键拒绝」分支与窗口删一行的两格；
  - `retro.md` 末尾工作者的第 20 圈记录，它写了 SW-025 的两个附加分支（数据库外键拒绝、合并表只删视图里的行）、六处列登记与 `-w` 检索的结果。
  
  `01` 第 0 节只写了前一项，漏写后一项，此处更正（不改 `b9fd98c`）。后果：
  - 决策表里窗口删一行与 SW-025 的一致不算独立；其余各格、SW-027、TR-154、TR-164 的写集是从源码派生的，提案与 retro 没有写它们的内容。
  - 合并表一支（`rich_queries.mbt:1768`、`:1718`–`:1723`）是工作者有、`01` 没有的。本记录第 3 节读码确认。
  - 「验收者提交独立裁定之前只读 `git show B_acc:<本文件>`」这一条连续两圈没有做到。验收者被派发后读当前文件与 retro 是默认路径，任务文件的验收者段第 1 步要先读上一圈的「下一步要达成的结果」。这一点交复评作结构性问题处理。
- **「提案不写归类或依据，也不写它们变没变」。** 提案第 1 条写「依据改写 2 行」「判断数 2」「本步新归类 0 行」，第 3 条写「整行有变化的恰是 TR-154、TR-164」。这些是行号与计数，也是复评 c18 预期第 1 条要比对的事实，没有写任何一行的归类标签、依据内容，没有写标签变没变。判：符合。

## 2. 派生命令复跑（`02-rerun-on-clean-clone.txt`）

- 149 段，133 段退出码 0、16 段退出码 1。与工作者在 `d15ff32` 上的日志相比，只有首行 HEAD 不同，以及工作者隐去的第 0 节处置计数一段（本次输出：保留 4、删除 24、加闸 50、改为私有 1，合计 79）。退出码 1 的 16 段集合两份日志相同。
- 标记全部输出：`population-identical`、`view-rows-identical`、`row-ids-identical`、`writeset-edges-identical`、`first-five-columns-identical-{416,376,13c249f,27c1cc6,3e37d9f}` 等。命令行之外 `MISSING` 为 0。
- 附录 F 可达集复算：`49 rows 0 mismatches`。反向核对：`49 rows 194 pairs 0 unattributed`。扫查行集：`2 rows: TR-154(SW-027) TR-164(SW-025,SW-027)`。
- `01-rerun.sh` 相对 `3e37d9f` 删去的行数为 0，原有各段逐字不变。
- 人口 416 行，未归类 299 行。

## 3. 决策表逐格核对

`01` 第 1 节是独立派生的表，与 `population.md` (xiii)-6 的表逐格比对：

- **建行、改行、原子写、连接操作四行：** 一致。
- **删行：** 一致。K13 对级联进来的行同样成立：工作者写在 R 格（「K1 的行再按各自的角色取本行各格」）与 SW-027（「被删行（根行与 K1 的行）」）。
- **窗口删：** 一致（不独立，见第 1 节）。合并表一支读码确认：`delete_beyond_cap_window_in_tx` 先 `resolve_entity_target` 取视图条件（`rich_queries.mbt:1768`），子查询带上它（`:1718`–`:1723`），`DELETE … WHERE id IN (子查询)` 只删视图里的行。
- **嵌套写：** 工作者的 T 格比 `01` 细（K9–K11 改写引用本行的别的宿主行，K8 的新行指向本行），内容不冲突。

**出处抽核。** 表中引用的 `文件:行` 逐个打印核对了约 60 处：
- `er_storage.mbt` 的 `INSERT`、`UPDATE`、`DELETE` 与 `id` 拒绝各处；
- `concurrency_primitives.mbt`、`atomic.mbt`、`relation_writes.mbt`、`rich_queries.mbt`、`table_map.mbt` 所引各行。

都能对上。有几处范围的端点落在 `///|` 或 `}` 上（如 `atomic.mbt:106`、`table_map.mbt:2470`），范围本身覆盖所指的代码。删行 × H 格的出处写 (A) 与视图采集 `:3504`–`:3591`，物理删除的行号在 SW-027 的出处栏里（`:3966`、`:4005`、`:4026`）。

**角色轴本身是否穷尽**（第 16、18 圈两张卡片同属「写集不完整」一族，这一维单独核对）：

- **关系作端点。** `Schema::compile` 接受关系名作另一条关系的端点（`src/core/schema.mbt:3809`–`:3824`）。若这样的关系能存连接，连接行就会成为外键目标或连接表端点，SW-029、K2、K10/K11 都要补。
  - 探针（`04-relation-endpoint-probe.mbt`，SQLite、native，输出 `04-relation-endpoint-probe-output-native.txt`）：R2 的端点是 R1。编译与 `setup` 都通过，两条关系都是连接表；建 R2 的连接失败（`no such table: main.R1`）。原因是连接表的外键引用关系名而不是物理表名（`table_map.mbt:2507`–`:2516` 取 `entities.get` 失败时退回逻辑名）。
  - 删除 R1 端点实体后，R1、R2 都是 0 行。
  - 第二个探针（`05-relation-endpoint-probe2.mbt`，输出 `05-relation-endpoint-probe2-output-native.txt`）跑了另两种布局：
    - R3：实体到关系的 n:1，外键放在实体 DE 上、引用 R1。`setup` 通过，但 DE 连一行都建不了（不带外键值也报 `no such table: main.R1`）。
    - R4：实体到关系的 n:n，关系作连接表的目标（2b 只含 R1、R4）。建连接失败，报同样的错。
    - 2b 的「create DE with link field」一行在去掉 R3 后只带 `label`，与外键无关。
  - 宿主是关系的内联外键：`entities.get` 为 `None`，不登记外键列（`:2502`），读码，未执行。
  - 结论：在 SQLite 上，三种布局都存不了以关系为端点的连接，所以不产生新的对象种类，角色轴不缺这一维。PostgreSQL 上没有运行；按 DDL 读码，`setup` 就会失败，结论相同。存储层接受、却存不了连接的 schema，是范围外的发现，交复评登记。
- **对称关系。** 存储层非测试源码里 `is_symmetric` 只用于建连接前的重复检查与两个方向的匹配（`er_storage.mbt:4323`、`:4565`、`:1892`、`:4738`，`relation_writes.mbt:207`、`:1256`），不写镜像连接。判「无」。
- **另外核对的一处。** `update_in_tx_with_ledger` 调用 `collect_inline_fk_transition_checks_in_tx`、`settle_*`（`filtered_views.mbt`）。它们不另写的依据：
  - 附录 F 第 4 栏 SW-036 `update_in_tx` 的可达集只有 `offload_external_blob_fields`、`update_in_tx_with_ledger`，不含别的写种子；
  - 可达集复算 `49 rows 0 mismatches` 已重跑。

## 4. 「无」格背后的全称检索（工作者所引，复跑）

- `deferrable`（全 `src` 非测试）→ 0。
- `on delete|on update (cascade|set)|create trigger` → 1，加 `-w` → 0。
- 存储层非测试源码中的 `is_target_reliance`：`er_storage.mbt:3211`、`:3261`、`:3284`，`table_map.mbt:101`、`:2204`、`:2218`、`:2659`，与 (xiii)-6 建行 × R 格的陈述一致。
- SQLite 两个驱动都打开外键检查（`sqlite_stub.c:217`、`sqlite_js.mbt:23`）。延后建的外键（`sql_compiler.mbt:227`–`:248`）不带动作、不可延迟。

## 5. 附录 F 与附录 G

- **按行比对**（以 `D` = `3e37d9f` 为基准）：
  - 人口行里整行有变化的恰是 TR-154、TR-164；
  - 附录 F 里恰是 SW-021、SW-025、SW-027。
  - SW-021 的逐词差异只有加上的「K5」。
  - (xiii)-3 只插入 K13 一行，K1–K12 不变。
  - 第 6 节改一条、加一条，都是判断数的记账。
- **SW-027、SW-025** 与 `01` 第 2 节一致；SW-025 的合并表一支见第 3 节。
- **附录 G 的归属是手写映射**（`writeset.py` 的 `SITE`、`CTX`），复算只核对覆盖与编号存在。归属对不对，我按下面的深度核了：
  - **`SITE` 的 41 个调用点。** 打印了各调用点所在的源码行，其中多数只显示 `tx.query(sql, params)` 或 `tx.execute(...)`。归属按所在函数与第 3 节读过的方法体判断：
    - 全局值表与幂等表的写在 `global_state.mbt`、`idempotency.mbt`、`atomic.mbt` 的 `GlobalKey` 分支；
    - id 序列在 `allocate_*`、`observe_explicit_id_in_tx`；
    - 实体行的插入与更新，删除的五处，连接操作三处。
    
    另对其中 27 个调用点向上 45 行取最近的 SQL 构造与所引表名做了一次性扫描：
    - 实体或连接的写取 `mapping.table_name` 或 `rel_mapping.table_name`；
    - 全局值取 `real_dictionary_table_name`；
    - 幂等表取 `dispatch_idempotency_table_name`；
    - id 序列是 `nextval`；
    - `atomic.mbt:303`、`:343`、`:383`、`:667` 与 `global_state.mbt:351`、`:366` 落在 `GlobalKey` 或全局值的共用语句上。
    
    都与归属相符。`er_storage.mbt:868`、`:929`、`:2900`、`:3084`、`:3117`、删除的五处、`:4461`、`:4695` 在第 3 节读过方法体。
  - **`CTX` 的 14 条**（复审时补追，结论不变）。沿调用路径追过：
    - 经 `delete_in_tx` 到达的三处 `UPDATE` 是阶段 2a 的置空（`er_storage.mbt:3798`），归 K3。
    - 经 `create_relation_in_tx` 到达的三处 `UPDATE` 是内联外键布局下改写宿主行（`:4268`–`:4280`），归点名加 K7。
    - 嵌套写一组按 `relation_writes.mbt` 的调用关系追过：
      - `create_nested_node_in_tx` 在 `:1401` 建行，是根行或 K8；
      - 在 `:1359`、`:1501` 解除冲突，即 `unbind_exclusive_conflicts_for_link_in_tx`：`:1122` 置空外键，`:1146`、`:1163` 删连接，是 K10；
      - 在 `:1510` 建连接，是 K9：内联外键经 `UPDATE` 加 K7，连接表经 `:4461`；
      - `update_with_relations_in_tx_inner` 在 `:1715` 改根行，是点名加 K4；
      - 在 `:1785` 修剪，即 `prune_existing_links_for_owner_in_tx`：`:1208`、`:1244` 置空外键，`:1305` 删连接，是 K11；
      - 在 `:1796` 改保留连接的属性，经 `relation_writes.mbt:649`，是 K9；
      - 在 `:1680`、`:1810` 解除冲突，是 K10；
      - 在 `:1819` 建连接，是 K9。
      - `create_with_relations_in_tx` 不修剪，所以它的 `:4695` 只有 K10。
      
      这些与 `CTX` 的 14 条逐条相符。
  - **`er_storage.mbt:621`** 在 `ERStorage::setup` 里，确实没有附录 F 的行到达。

## 6. TR-154、TR-164

- 与 `01` 第 3 节的独立裁定一致：标签不变，写集一句按「引用的写法」引用附录 F 的 SW-027、SW-025 行。
- 本行自己的部分：TR-154 是守卫与 `match_exp`；TR-164 是声明选根行与 `now_ms`，窗口直删一路的前提引 `retention.mbt:121`–`:142`。
- 所引行号核过：`protocol.mbt:681`、`:688`、`:453`；`retention.mbt:437`、`:461`、`:526`、`:198`、`:284`、`:369`。

## 7. 门禁

- `git diff --stat 0a81e35 HEAD -- src | wc -l` → 0。
- 九份 `.mbti` 对 `Controller::atomic_*`、`BusinessTransactionScope::atomic_*` 的检索 → 0。
- REQ-11：`3e37d9f..6ec7dd3` 在 `docs/` 下的加行做下游业务词检索 → 0。

## 8. 不阻塞

- 附录 F 的表头仍写「对象种类 K1–K12 见第 1 节 (xiii)」，应为 K1–K13。下次改附录 F 时顺手改。
