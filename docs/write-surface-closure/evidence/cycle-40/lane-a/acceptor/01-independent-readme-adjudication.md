# 第 40 圈 A 路验收者：README 6 个第二类单元的独立裁定（读工作者的处置之前）

契约 3 C 类，M-05 第 (5) 步「迁到交互派发」写法的校准批。裁定依据是基线 `e225a67` 上各单元的原文，对照的是步提交 `d9076f6` 上的 README（`a23e9fb` 的 `README.mbt.md` 与它相同）。

**所读的提交与文件。**
- 判据：任务文件、设计（契约 1、契约 3、第 6 节 M-05 与「派发的补充」）、`aefaae5` 上的验收记录 A 路一节。
- 单元划分：`aefaae5` 上 `test-changes.md` 第 (1a) 步划分表的 C2-01–C2-06 六行（锁定行，第 38 圈），只读了这六行的行范围与命中条目。
- 原文：`git show e225a67:README.mbt.md`；新文：`git diff aefaae5 a23e9fb -- README.mbt.md`。
- 本文件写完并单独提交之前，没有打开 `test-changes.md` 中本步新增的 README 一节、`proposal.md`、`retro-entry.md`、本步的工作者证据（`readme_probes.sh` 等）。已看到的只有本路四个提交的标题与改动的文件名（进入时 `git log --oneline` 与 `git diff --name-only`，见验收结论「读序」）。

**本角色的探针**（`probes.sh`，输出 `readme-probes-own.txt`、`p4-detail.txt`）：在 `a23e9fb` 的副本上每次只改 README 一处，跑 7 个 README 测试（`-F 'readme*'`）。P0 原样 7/7；P1 删去 `Workspace` 的 `identity` → C2-01 在 `alpha.length() == 1` 处失败（`2 != 1`）；P2 删去 `check_constraints` → C2-01 在 `assert_true(check_failed)` 处失败；P3 把 `max_inline_bytes` 提到 100000 → C2-02 在 `blob_store.len() >= 1` 处失败；P4 在 C2-06 里打印 `_InteractionEvent_` 行的编号：显式建行之后是 `[rec_1]`，自动建行之后是 `[rec_1, rec_2]`。

## 逐组裁定

组按「被删写面的一处或一串调用 + 它服务的断言」划分。处置三选一（契约 3 C 类）；README 是应用视角，按 P-5 不能用测试支撑入口，所以「留在测试支撑入口」不可选。

| 单元 | 组 | 基线调用（行） | 原断言保护的行为 | 处置 | 理由 |
|---|---|---|---|---|---|
| C2-01 | a | `ctrl.create_fact` ×2（232、239）→ `assert_eq(ws1.id(), ws2.id())`（246） | `Entity.identity`：同一自然键的重复插入收敛到同一行 | 迁到交互派发 | 应用经交互处理器的 `create_fact` 仍走同一条建行路径。新文两次派发 `CreateWorkspace`，断言该 slug 只有 1 行、其 id 等于第一次派发写出的记录。P1 证明它能分出 identity 失效。基线另断言了「第二次插入的返回值就是已有记录」，新文不再观察第二次派发的结果；交互路径上并发重复插入收敛到同一行由既有的 `src/pg_identity_concurrency_test.mbt` 覆盖。这一点记为不阻塞。 |
| C2-01 | b | `ctrl.create_fact`（251，在 `try` 内）→ `assert_true(check_failed)`（264） | `CheckConstraint` 拒绝负的 Decimal | 迁到交互派发 | 新文在 `try` 内派发同一载荷。与上一组成功派发的载荷只差 `credit_balance` 的符号，`catch` 与基线一样是通配。P2 证明它能分出约束失效。 |
| C2-01 | c | `ctrl.create_fact`（287，播种 `AssetVersion`） | 无直接断言；为后面的 `AddAsset` 派发提供 `version_id` | 迁到交互派发 | 夹具。其后 Summation、Lookup、KeyedProjection 的断言不变（行 304–324 与基线逐字相同，314、322 两行是已登记的 M-03 改写）。 |
| C2-02 | a | `replica_ctrl.create_fact`（423，在副本库播种 `CanvasDoc`）→ `assert_true(blob_store.len() >= 1)`（430），其 id 用于后面的 `GetCanvasDoc` | 大载荷列建行时卸载到大对象存储；副本上播种的行可被路由到副本的读取读到 | 迁到交互派发 | 新文在副本控制器上注册并派发 `CreateCanvasDoc`。P3 证明卸载断言仍有判别力。行 456 的 `ctrl.count(_InteractionEvent_) == 0` 不受影响：播种派发写的是副本库，`ctrl` 是主库上的控制器，测试照旧通过；该断言测的「未订阅的 `Get` 不写事件」语义未变。 |
| C2-03 | a | `ctrl.create_fact` ×2（606、611，播种两个 `RenderJob`） | 无直接断言；为后面的状态机、发件箱、围栏与定时触发提供两行 | 迁到交互派发 | 夹具。新增的 `createJob` 事件不满足状态转移的 `trigger_match`（`interaction_name == submitJob`）；`verify_handler_closure` 仍为空（`createJob` 有处理器）；`leased.length() == 2` 等断言不变且通过。 |
| C2-04 | a | `ctrl_v1.create_fact` ×3（733、738、745，V1 播种） | 无直接断言；迁移回填 `clip_count = 2` 的输入 | 迁到交互派发 | 夹具。两个交互在 V1、V2 的同一模块里同样声明，迁移差异不因此多出决定；`clip_count == 2` 与 manifest 哈希的断言不变且通过。 |
| C2-04 | b | `ctrl_v2.create_fact`（845）→ `clip_count == 3`（858） | 迁移之后的增量写仍驱动 `Count` 收敛 | 迁到交互派发 | 应用在迁移之后写入的路径就是交互派发；断言不变且通过。 |
| C2-05 | a | `rt.create_fact`（1044，播种带 `@secret` 列的 `StudioOwner`）→ 编码结果不含 `sk-owner-private`（1185） | 关联补水后的 JSON 编码剥去所关联记录的 `@secret` 字段 | 迁到交互派发 | 新文的 `CreateStudioOwner` 把 `signing_key` 声明为 `Secret` 载荷，事件行不留明文；被断言的是记录编码，断言不变且通过。 |
| C2-05 | b | `rt.create_fact`（1125，播种 `TaskBadge`）→ `Exists` / `NotExists` 两个计数（1140、1154） | 无物理关系声明时的半连接下推 | 迁到交互派发 | 夹具；断言不变且通过。 |
| C2-06 | a | `ctrl.create_fact` 带显式 `id`（1223）→ `inspect(…, "inv_9f2c1b7e4d6a")` | 显式给出的 `id` 原样作为记录 id | 迁到交互派发 | 处理器把载荷原样作为建行数据，显式 `id` 经交互照样生效；断言不变且通过。 |
| C2-06 | b | `ctrl.create_fact` 不带 `id`（1231）→ `inspect(…, "rec_1")` | 不给 `id` 时从全局序列取 `rec_<n>` | 迁到交互派发，期望值由 `rec_1` 改为 `rec_3` | 改期望值有依据：两次派发各写一条 `_InteractionEvent_`，与业务行共用同一序列（P4：`rec_1`、`rec_2`），README 第 7 节正文本来就写「一个由全部实体与内部行共用的全局序列」。`rec_3` 仍分得出「显式 `id` 不消耗序列值」：若消耗，自动建行会排在更后。新增的注释与 P4 一致。 |

**合计**：11 组，全部「迁到交互派发」，0 组「随写面删除」，未知 0。按设计第 6 节「契约 3 C 类的判断数」的孪生规则，同一单元里处置相同、理由除位置外逐字相同的组合计 1 个；上表各组理由不同，按 11 个判断计（C2-01 的 c、C2-03、C2-04 的 a、C2-05 的 b 四组都是「夹具，断言不变」，若按跨单元的同形合并也不少于 8 个）。在校准批 4–6 组的口径之外，但 README 6 个单元由设计第 6 节 M-05 (5) 整体指定为一批，不是工作者自选的批量。

**不阻塞的记录（裁定时发现）。**
1. README 第 7 节正文（`README.mbt.md:1360`）仍把 `Controller::create_fact` 列为可带显式 `id` 的入口，该方法本步已删除。这一行在六个单元的行范围之外，本步按契约 3「可执行文档」的判据不能改；属 REQ-08 的文档同步，归 M-07 第 (1) 步。`src/**` 非测试代码的文档注释里检索不到被删的九个名字。
2. C2-01 a 组的新文不再观察第二次插入的返回值（见上表）。
