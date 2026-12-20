# 验收记录

本文件由立项评审 d2 在判「通过」时建立，写入 M-01 第 1 步的预期；第 1 圈验收者覆盖本文件。

## 未闭合缺陷

无（尚未开始实现）。

## 根因与范围

无（尚未开始实现）。缺陷的背景、机制与根因见设计第 1 节与 Task「背景」。

## 下一步要达成的结果

**M-01 第 1 步（竖切）**，依据：设计 D-01、D-03，R-01、R-03、R-08、R-09，契约 1，允许变更清单。

要成立的不变量与判定标准：

1. `src/core` 中有 D-01 定义的单一权威判定（实体、关系各一）；`Schema::is_derived_entity` / `is_derived_relation` 的对外行为不变。
2. `Controller::maintain_entity_retention` 对事件折叠实体按事实实体执行 `Ttl` 与 `Cap`：同一 schema 中结构相同的事实实体作对照，删除行数与剩余行逐项一致。
3. 状态派生视图上的 `Entity.retention` 由 `Schema::compile` 报 `SchemaError::InvalidRetention`，错误信息指明派生它的绑定；测试在 `src/core`，native、js、wasm-gc 三目标通过。Invariant B 测试按允许变更清单改为断言编译期拒绝。
4. 2、3 各有一个按 REQ-09 写成的红测试：修复前提交上 `escape-proof.sh` 输出 `red [test-failure]`（不得是 `compile-failure`），修复后绿；SQLite 与 PostgreSQL、native 与 js 上通过。台账一条（`docs/escaped-defects/`）。
5. R-01：以测试确认同一实体不能同时被事件折叠绑定与状态派生绑定拥有（现有的唯一拥有者校验）；测试表明混合可达时按 R-01 的分支提请复评。
6. R-03：实现拒绝后全套测试中因此失败的既有测试全部列出，按 R-03 的分支进入允许变更清单（测试名、原断言、新断言、REQ），由验收者核对后生效；清单之外的既有测试一行不改。在事件折叠实体上声明 retention 且派发后自动清理、行数因 D-03 变化的既有测试一并列出。
7. R-08（本步只覆盖可达性与 retention；擦除部分随第 2 步，见账本 N-10）：以测试确认事件型 `Custom` 与带 `async_config` 的变体作为实体目标可达，且 retention 在执行时刻对它们的行与对同步事件轨 `Transform` 成员一致；并执行、记录「清理之后，在途异步任务返回时目标记录的状态」这一事实（账本 B-04 处置说明中为读码推断）。R-08 在第 2 步确认擦除一致后才完全退休。
8. 快照比对：`bash docs/axiom-honoured-declarations/evidence/d1/logs/snapcmp.sh docs/axiom-honoured-declarations/evidence/d0/baseline-ci-7a476fd.log <本步 CI 日志>` 退出 0。新写的文本证据用 `.txt`。

完成条件：上述 1–8 成立；检查点提交；「工作者提案」段写在本文件末尾。

下一圈的预期（可二元判定，供第 1 圈验收者核对）：

- (a) 2、3 的红测试在修复前提交上各输出 `red [test-failure]`，修复后在 `bash scripts/ci.sh` 中通过。
- (b) 实现拒绝后，因状态派生视图上的 retention 声明而失败的既有测试，每一个都属于 R-03 分支的两类之一（断言了跳过行为，或只是顺带声明）并进入允许变更清单；出现两类都不是的成员，说明 D-03 对既有用法的影响被低估。
- (c) 快照比对退出 0。

预计投入：工作者一次会话约 45 分钟（设计第 7 节的假设区间 30–60 分钟），验收一圈约 25 分钟（含一次完整 CI，约 150 秒机器时间）。

## 门禁

- 当前应红（修复前）：第 2、3 项的红测试。
- 完成应绿：上述红测试；`moon test --target wasm-gc src/core`；`bash scripts/ci.sh` 退出 0；快照比对退出 0。
- 不得退化：基线 `wasm-gc 74/74`、`native 650/650`、`js 649/649` 中允许变更清单之外的全部测试。

## 工作者提案

（待第 1 步工作者填写。）
