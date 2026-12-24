# 工作者提案（第 54 圈 B 路，M-06 第 (2) 步）

本文件是改动与验证的索引。`E/` 指本目录。起点 `d1545aa`。逐组的处置与理由只在 `test-changes.md`「M-06 第 (2) 步」，本文件不写。

| 提交 | 内容 |
|---|---|
| `1c2326a` | 删除存储事务，改写 9 个单元，补 O1 的断言 |
| `7940308` | 三份台账；`src/` 里只有两处测试注释与一个测试名（「all 6 boundary errors」改为 4） |
| 其后的提交 | 登记与证据，不改 `src/` |

## 1. 裁定

- 9 个单元，19 个判断：M6-08（4）、M6-10（3）、M6-13（1）、M6-14（1）、M6-15（2）、M6-16（1）、M6-19（3）、M6-21（2）、M6-26（2）。涉及存储事务的 6 个全部裁定完，M6-10 至此整单元完。没有取 M6-22，它再加一个判断就到 20，与同一文件的 M6-23 一起裁定更省。
- 处置：随写面删除 7，迁到交互派发 8，留在测试支撑入口 4。
- `class2-units-open` = 18。命令同第 (1) 步：`grep '^| M6-[0-9]* | `src' docs/write-surface-closure/test-changes.md | awk -F'|' 'NF==12 {s=$(NF-1); gsub(/^ +| +$/,"",s); if (s !~ /^第/) o++} END {print o+0}'`。
- **剩余步数。** 按机械代理：剩余 18 个单元的 `groups+` 合计 88，本步 9 个单元是 16、得 19 个判断，88 × 19 ÷ 16 ≈ 105，⌈105 ÷ 20⌉ = 6 步。这是偏高的数，因为同一单元里理由相同的播种只算一个判断，而剩余单元的 `groups+` 大半是播种（只数被删调用的 `groups` 合计 24）。N-116 的排法是本步之后还有 4 步，在这个数之内，不建议改。

## 2. 产品代码

- 删除 `StorageTransactionScope`（类型与全部方法）、`Controller::run_in_storage_transaction`、根门面的重导出。
- 因此失去写者的（D-14）：公开枚举 `BusinessTransactionBoundaryCode` 的 `NestedStorageTransaction` 与 `DispatchInNonBtTransaction`，只由被删类型抛出。注释三处。
- 都不在 A 路可能要改的文件里（`src/core/compile.mbt`、`src/storage/`、`src/migration/`）。改动的产品文件：`src/facade.mbt`、`src/runtime/business_transaction.mbt`、`errors.mbt`、`protocol.mbt`、`scheduler.mbt`，后两个只改注释。
- `.mbti` 的差异只有删除，没有新增行（`E/m06/deletion.txt`）。

## 3. 验证

| 命令 | 结果 |
|---|---|
| `moon test --target native` 与 `--target js`，改动的 7 个测试文件 | 57 / 57，两个目标 |
| `variants.py <工作副本> 1c2326a <暂存> E/m06/variants.json --trees 2`，分五批 | O1–O5、A7、W1–W15 共 21 个：19 个被抓到，W12、W13 全量通过，见第 4 节第 1 条。W6 与 W11 不是由本步的单元抓到，是全量里别的测试抓到。输出 `E/m06/variants.txt`；变体由 `E/m06/make_variants.py` 生成 |
| `rev_compare.py`（`evidence/cycle-51/lane-b/`）在 `d1545aa` 与 `7940308` 上，再用 `E/m06/class_b.py` 比对行范围 | 121 段差异，不在 M-06 两步所列范围里的 5 段在 `d1545aa` 上就有，属前面的里程碑（`E/m06/class-b.txt`、`rev-compare.txt`） |
| `bash scripts/ci.sh`，定稿之后一次 | 在 `7940308` 上：退出码 0，91 / 1171 / 1138（`E/ci.txt`）。起点 91 / 1175 / 1142，native 与 js 各减 4，即 M6-13、M6-14 的四个测试块 |

- `class_b.py` 代替第 (1) 步的 `hunks.py`：后者按基线名字找声明，第 (1) 步改过名的 `nmd_tx_dispatch_run` 找不到。它直接与基线比，所以对被前面的步改过的文件也成立。
- `rev_compare.py` 的筛查表里 C2-45 是 `UNKNOWN`：测试名去掉了「storage-tx」，按名字找不到。这个单元就是 M6-19，本步已裁定。

## 4. 要登记账本的内容

1. **请主 agent 定：直写方法还在期间的测试缺口。** 「业务事务自己写的行、它们的传播、提交时的第 1 阶段一波取事务开始的时刻」从 `1c2326a` 起没有测试，变体 W12、W13 全量跑没有失败。规则随七个直写方法一起消失。
   - 来历：M6-15 涉及存储事务，要整单元裁定，它的业务事务一段的传播规则因此在本步失去测试。M6-13（W12）与 M6-16（W13）是我补位时选的，换成别的单元就没有这两处。
   - 选项甲：接受，缺口到删除直写方法的那一步为止。台账里相应的行已标 `debt`。
   - 选项乙：把 M6-13、M6-16 恢复成原样，留到删除的那一步裁定。`class2-units-open` 回到 20，本步 17 个判断。
   - 我建议甲：这几步之内没有别的改动计划碰这段代码，恢复之后同样的裁定还要再做一次。
2. **请主 agent 确认：两个公开错误码随类型删除。** `NestedStorageTransaction` 与 `DispatchInNonBtTransaction`，D-06 没有点名；依据是 D-14，留着就是没有写者的公开状态。
3. **存储事务一组完成。** 人口表里处置为删除的 TR-109、TR-110、HX-060、HX-061 在 `1c2326a` 落地；`population.md` 1079、1087、1451、1452 行的调用点随之失效。没有改 `population.md`。
4. **O1 已被抓到**，只由 PostgreSQL 一块抓到。SQLite 上事务与驱动是同一个连接，这个变体在那里没有可观察的差别。
5. **`rev_compare.py` 按名字找单元**：D-14 要求改名的单元在它那里报 `UNKNOWN`（本步是 C2-45）。后面的步还会遇到；按行范围核对用 `E/m06/class_b.py`。
6. **「不涉及写权限」**：本步没有这样的登记项。
