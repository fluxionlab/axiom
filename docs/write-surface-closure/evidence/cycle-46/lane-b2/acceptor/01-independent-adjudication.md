# 第 46 圈 B 路第二批 · 验收者的独立裁定（提交在读工作者材料之前）

## 读入（契约 1 C 类「验收者的读入步骤」）

- 提案提交 `P` = `d575acf`；起点 `Q` = `f8e47e5`（`git log --format=%h -n1 d575acf -- …acceptance.md`）；步提交 `55b790e`、`98cb384`（`git log --format=%h f8e47e5..d575acf^ -- …test-changes.md`）；第一个步提交的父提交 `f8e47e5`。
- 结构条件第一条：`git diff --name-only d575acf^ d575acf` 恰为本路的 `proposal.md` 与 `retro-entry.md`，成立。
- 本批单元的编号取自主 agent 的 brief（账本 N-70 (4) 的做法：只给编号，作范围）：C2-07、C2-15、C2-16、C2-18、C2-20、C2-21、C2-23、C2-27、C2-29、C2-30、C2-31、C2-32、C2-33、C2-34、C2-35、C2-36、C2-66。
- 判据：任务文件 P-5、P-6、REQ-07；设计契约 3 C 类与「加闸、未删除的符号」「由反向替换命令确立」两条；设计第 6 节「契约 3 C 类的判断数」与 M-05「(6) 起」；验收记录「第 46 圈 B 路验收」的「下一步要达成的结果」与「根因与范围」中两种处置的分界。
- 事实：单元的基线原文读 `e225a67`（行范围取 `f8e47e5` 上 `test-changes.md` 第 (1a) 步第二类表，该表在本步之前）；源码读 `f8e47e5` 的 `src/runtime/test_writer.mbt`、`src/runtime/controller.mbt`、`src/runtime/protocol.mbt`。
- 本文件提交之前没有打开：`test-changes.md` 在 `55b790e`/`98cb384`/工作树上的内容、两个步提交的改动内容、`proposal.md`、`retro-entry.md`、工作者的证据文件。看过的只有改动统计与文件名（复评 c42 许可）。
- **处置一层并非全盲。** 改动统计显示本步没有改任何 `src/` 文件，只改了 `test-changes.md` 与证据。所以在裁定之前我已知道本批没有单元在代码上被迁移或删除。组的划分、每个单元的被测对象与理由是独立的；「是否有单元需要改写」这一层不是盲裁。

## 被删写面与保留入口的事实（`f8e47e5`）

- 被删：`Controller` 的 `create_fact`、`create_facts_batch`、`update_fact`、`delete_fact`、`create_relation`、`update_relation`、`delete_relation`，`ManagedRuntime` 的两个转发；方法体按 D-07 原样搬入 `TestWriter`。
- `TestWriter` 的写在调用存储前过 `DerivedFieldGuard`：`create_fact`、`create_facts_batch`、`update_fact` 调 `check_write`（`test_writer.mbt` 32、101、199 行），`delete_fact` 调 `check_delete`（270），`create_relation`、`update_relation` 调 `check_relation_write`（323、390），`delete_relation` 调 `check_relation_delete`（456）；每次写自开事务（文件头注释，`with_hooked_transaction`）；建行经 `insert_entity_row_in_tx`。
- 交互之内的 `ActionWriteContext`：`create_fact` 调 `check_action_create`、`update_fact` 调 `check_action_update`（非 `Protected` 时两者直接转 `check_write`，`Protected` 时仍先查 `is_derived_entity` 与 `derived_fields`，只多出共管列豁免，`protocol.mbt` 2163–2248），`delete_fact` 调 `check_delete`，关系的三个写调 `check_relation_write`/`check_relation_delete`（`controller.mbt` 500–720 一段）。即守卫的「哪些实体、列、关系是派生的」由两条路共用同一组函数判定。

## 裁定口径

沿用第 46 圈首批锁定的分界（验收记录「根因与范围」）：

- **留在测试支撑入口**：被删写面只是把事件或数据送进去的手段，或断言观察的是写入口必须与被删入口一致的语义（守卫的拒绝、计算或存储错误原样交给调用方、每次写自成事务），被测对象在保留入口一侧（计算、守卫、约束、迁移、异步引擎）。依据 P-5 (b) 与 D-07 的原样搬入；断言在 `TestWriter` 下仍被断言。
- **迁到交互派发**：被测对象就是写入口本身对应用的保证（规模、性能、单事务收敛这类只属于入口的性质）。
- **随写面删除**：断言只保护被删入口自身的接口形态。

判断数照设计第 6 节：处置为留在测试支撑入口、且筛选表两栏为「是」的单元，整单元计 1（筛选表在 `f8e47e5` 上 17 个单元两栏都是「是」；在 `d575acf` 上复跑由我在本提交之后做）。

## 逐单元裁定

行号是基线 `e225a67` 的行号。

| 单元 | 被删写面在单元里做什么（按刺激簇归类） | 被测对象 | 处置 | 判断 |
|---|---|---|---|---|
| C2-07 `Real PostgreSQL multi-connection concurrent handle_async_return …`（116–842） | 各场景用 `create_fact` 建 `ConcTrigger`/`ConcDoc` 行，生成异步任务（273、350、432、446、534、550、657、750）；场景 4 在 T1 持锁时于另一连接 `create_fact`（697，`try` 内，错误记入 `toctou_err` 后 `fail`），其后 `t2 > t1`（705） | `AsyncComputationEngine::handle_async_return` 的并发投递、分区锁顺序与陈旧覆盖防护（727–739 等断言） | 留在测试支撑入口 | 1 |
| C2-15 `verify_r1_allowed_host_topologies`（257–1777） | (a)–(e) 与重启后各段用直写建行、建关系，观察 `ScopedSequence` 的取号（987–1176、1698–1771）；(f) 四次直写派生的序列列，断言 `DerivedFieldWriteForbidden`（1204–1249）；(g) 派发之后一次 `update_fact`，断言序号不变（1276–1290） | `ScopedSequence` 在九种宿主上的行为；(f) 是守卫对嵌套纯合并实体、合并关系派生列的识别（`check_write`/`check_relation_write`，两条路共用） | 留在测试支撑入口 | 1 |
| C2-16 `verify_q04_c1_t1_data_track_suite`（68–1081） | 更新、删除源记录驱动 `Transform`（613–828）；回调返回错误变体时 `create_fact` 报 `ComputationFailed`（902–911）；第 11 段建行、建关系、更新驱动 FilteredRelation 上的 `Transform`（1019–1072） | DataTrack `Transform` 的派生、清理与错误检测；计算错误经写入口原样交给调用方 | 留在测试支撑入口 | 1 |
| C2-18 `run_mealy_rsm_case`（19–463） | 建 `MealyJob`、`MealyJobEvt` 触发转移；三处 `try`（337、406、444）断言 `StateCasMismatch` 与 `ComputationFailed`（含 `ambiguous`） | Mealy 记录状态机的多源转移、`host_match` 分支与拒绝；错误由计算产生，经写入口交给调用方 | 留在测试支撑入口 | 1 |
| C2-20 `run_shared_event_host_match_truth_table_case`（1326–1589） | 同上，两处 `try`（1515、1550） | 共享事件上的 `host_match` 真值表 | 留在测试支撑入口 | 1 |
| C2-21 `v2 KeyedProjection: factory registration, error guards & …`（327–607） | 三处 `try` 中 `create_fact` 触发 `KeyedProjection`，断言回调缺失、空自然键、错误输出变体各报 `ComputationFailed`（372–485）；第 7 段 `create_fact` 驱动注入故障的 upsert 重试（541） | `KeyedProjection` 的注册、错误守卫与 upsert 并发删除重试 | 留在测试支撑入口 | 1 |
| C2-23 `registered_legal_twin_cells`（3959–5030） | 八个合法孪生格各在 `try` 内用直写驱动声明的端到端行为；格 4 断言 `Entity.identity` 重复建行返回首行（4326–4347）与独立 `UniqueConstraint` 报类型化违反（4351–4371）；格 7 断言 `CheckConstraint` 拒负数（4822–4837） | 各声明组合（合并、状态机、RSM 加外部过程、身份与唯一约束、过滤级联、多级计算、开放 schema、Lookup 加 KeyedProjection）可被接受且生效；身份收敛在共用的 `insert_entity_row_in_tx` 与存储层 | 留在测试支撑入口 | 1 |
| C2-27 `verify_m1_controller_and_counts_suite`（316–477） | 直写抽象合并实体 `Contact`，断言 `DerivedFieldWriteForbidden`（394–405）；建、改、删具体输入，断言三个 `Count` 字典（408–476） | 合并实体与过滤实体上的计数收敛；守卫对抽象合并实体的识别（`is_derived_entity`，两条路共用） | 留在测试支撑入口 | 1 |
| C2-29 `verify_m2_merged_relation_and_common_derived_suite`（901–1164） | 直写具体输入的公共派生列、直写抽象合并关系，各断言守卫拒绝（1036–1079；后一处 `try` 内先建的两行因每次写自成事务而留存，1081–1092 读回）；建、改、删 `Follow`/`Mute`，断言派生列与计数（1095–1163） | 合并关系 `common_properties` 的派生与计数；守卫的派生集 | 留在测试支撑入口 | 1 |
| C2-30 `verify_c5_runtime_and_count_regressions_suite`（1296–1813） | Part A 直写派生关系列（建、改）断言守卫拒绝（1392–1446），其余建、改关系断言派生值（1409–1456）；Part B、C 建、改、删驱动计数（1571–1812；Part C 的派发断言不涉及被删写面） | 合并关系公共派生列的守卫与计算、`InlineFkHost` 计数、过滤加合并实体计数 | 留在测试支撑入口 | 1 |
| C2-31 `run_mesh_loops_1_and_2`（1747–2942） | 删、改 `DriveNode`/`TimelineClip` 驱动 `KeyedProjection` 与聚合（2215、2374、2447、2465、2487）；直写派生列 `reserved` 断言守卫拒绝（2719–2737）；建 `CreditReservation` 驱动 RSM（2770） | Mesh 参考原型中的投影、聚合、约束与 RSM；守卫的派生集 | 留在测试支撑入口 | 1 |
| C2-32 `run_e1_suite_on_driver`（394–1032） | 迁移前播种、迁移后用直写探测新表与约束：`NonNull` CHECK、唯一约束的改写与删除、新 `tag_uq`、复合身份收敛、PG 上的 `plan_nn`（495–835）；第 6 段的播种（907–921） | 迁移引擎安装与改写约束、身份的 DDL 是否生效 | 留在测试支撑入口 | 1 |
| C2-33 `run_destructive_fuzz_seed`（580–1728） | 迁移前随机播种，错误吞掉（659–795，`try` 内的建、删关系）；坏真值注入用 `delete_fact`（1251）；迁移后的冒烟写（1568–1707） | 破坏性迁移的数据保真与各神谕；写是种子、故障注入与冒烟刺激 | 留在测试支撑入口 | 1 |
| C2-34 `run_generative_fuzz_seed`（530–1436） | 同上：随机播种（586–697，错误吞掉）、坏真值注入（897、911）、迁移后冒烟与增量（1121–1271）、迁移后约束探针（1344–1350，`try` 只取接受与否） | 生成式迁移的各神谕与迁移后约束的行为 | 留在测试支撑入口 | 1 |
| C2-35 `run_c02_02_sqlite_promotion_suite`（847–1219） | 播种（858–906）；影子重建后用直写探测外键与新 CHECK（1139–1188）；去掉 CHECK 之后同一写成功（1208） | SQLite 影子重建迁移后外键与检查约束仍生效 | 留在测试支撑入口 | 1 |
| C2-36 `SQLite Phase 1/Phase 2 unique constraint & managed index lifecycle …`（1761–2306） | 各情形的播种，迁移后用直写探测部分唯一索引（2275–2304） | 两阶段迁移中唯一约束与托管索引的生命周期、杀进程续跑 | 留在测试支撑入口 | 1 |
| C2-66 `e2e vertical spine: unidirectional data flow DerivedFieldGuard across direct writes, actions, …`（2079–2451） | 播种 `User`/`Post`/`Tag`（2262–2279）；九次直写分别写派生属性、派生实体、派生关系与派生内联外键，各断言 `DerivedFieldWriteForbidden` 的实体与字段（2288–2441）；两次派发断言交互一侧同样被拒（2334–2349、2406–2420）；最后断言库与事件表不变（2443–2449） | `DerivedFieldGuard` 对派生属性、实体、关系、内联外键的识别与拒绝时点（先于写入） | 留在测试支撑入口 | 1 |
| 合计 | | | 留在测试支撑入口 17 个单元，迁到交互派发 0，随写面删除 0 | 17 |

### 几处需要写明的理由

1. **守卫一类（C2-15 (f)、C2-27、C2-29、C2-30 Part A、C2-31、C2-66）。** 这些断言观察的是守卫对某一类派生对象的识别。`TestWriter` 的写调用的 `check_write`、`check_delete`、`check_relation_write`、`check_relation_delete`，就是交互一侧在非 `Protected` 可见性下调用的同一组函数（`Protected` 时 `check_action_*` 也先查同一个 `is_derived_entity` 与 `derived_fields`）。所以断言经 `TestWriter` 仍在断言同一个识别逻辑，且 `TestWriter` 必须与被删入口一致（P-5 (b)：测试不能经它往派生列播种）。这与首批 C2-47 的裁定同一口径。C2-66 名字里的「direct writes」指的是被删入口，但被测的是守卫；单元里两次派发已覆盖交互一侧的属性与外键两族，其余族（派生实体、派生关系、更新计数列）在交互一侧走同一函数。不迁移，也不随写面删除：断言保护的是守卫的语义，不是被删入口的接口形态。
2. **错误原样到达调用方（C2-16、C2-18、C2-20、C2-21、C2-32、C2-35、C2-36、C2-23 格 4 与格 7）。** 错误由计算或存储产生，写入口只把它交给调用方。`TestWriter` 是原样搬入的方法体，这一传递是它必须保持的语义；被测对象（状态机、`KeyedProjection`、`Transform`、约束与迁移 DDL）在保留一侧。同首批 C2-22 的依据 (b)。
3. **`Entity.identity` 的收敛返回首行（C2-23 格 4、C2-32 的 `proj1_dup` 与复合身份）。** 这是声明的语义，落在 `insert_entity_row_in_tx` 与存储层，交互之内的 `ActionWriteContext::create_fact` 走同一插入函数。被测的是身份声明（C2-23）与迁移安装的身份索引（C2-32），不是入口本身的性质，所以与 C2-59 的「批量入口的规模与性能」不同类。
4. **C2-07 第 697 行的并发写。** 它在另一连接上、在 T1 持有分区锁时建一行，用来制造同分区的新任务；被断言的是 T2 等 T1 提交（730 行）与最终值收敛（732–739 行）。写入口在这里是制造并发的手段。
5. **C2-29 第 1054–1092 行依赖「每次写自成事务」。** `try` 里先建的两行在关系写被拒后仍在库里，随后被读回使用。`TestWriter` 的每次写自开事务（文件头注释），与被删入口一致，所以这一依赖在保留入口下照旧成立。

## 本批的判断数与取批

- 17 个单元，处置全部为留在测试支撑入口，各计 1，合计 17 个判断，每单元 1.0。
- 不超过每步 20 个判断，所以按账本 N-70 (3)「做到再取一个单元就会超过 20 个判断为止」，17 个单元可以全部取进本批，没有余下的单元。

## 提交之后要复跑与核对的

- `rev_compare.py d575acf`：17 个单元两栏为「是」；所列第二类范围之外的差异块仍为 14；首批锁定的 C2-22、C2-47、C2-52、C2-60 仍为「是」、C2-59 的差异仍只在其范围内。
- `test-changes.md` 只改了本批 17 行筛选表的「裁定在」一栏与「M-05 第 (6) 步」之后新增的一节，不碰第 419 行附近，不在文件末尾追加；`src/` 无改动。
- 然后读工作者的小节、提案与证据，逐单元对照本表。
