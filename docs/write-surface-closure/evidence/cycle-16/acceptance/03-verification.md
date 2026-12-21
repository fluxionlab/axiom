# 第 16 圈验收 · M-02 第 7 步 · 核对记录

克隆：本分支 `641c2e4` 的干净克隆，放在会话临时目录，用完删除。`src/` 与 `13c249f`、`0a81e35` 相同。独立裁定 `01-independent-judgement.md` 单独提交于 `1f2fd5b`，下面各节都在那之后进行。

## 1. 交接与提交顺序

- `D = 13c249f`，`B_acc = 690ebe5`。
- hunk 核对（`evidence/cycle-15/review-c14/verification.txt` 第 2 节的 `chk`）：`B_acc` 上的标题行恰出现 1 次，位于第 156 行。
  - 对 `f0fe560`、`001ecff`、`641c2e4` 三个提交，`hunks_before_heading` 都是 0。
- 编号差集：基准 `D`、终点 `HEAD`，结果 12 行；反向差集为空。
- 提交前读到的内容见 `01` 第 0 节。工作者的文字只读到了提交标题，其中有组名，没有归类。

## 2. 派生不退化（`02-rerun-on-clean-clone.txt`）

- `01-rerun.sh` 在克隆上运行 134 段：118 段退出码 0，16 段退出码 1，墙钟 148 秒。
  - 相对 `D`，脚本只在末尾追加了 20 行（`git diff 13c249f HEAD -- …/01-rerun.sh`），原有各段逐字不变。
- 下列标记都输出了：
  - `population-identical`、`view-rows-identical`、`row-ids-identical`；
  - `first-five-columns-identical-416`、`-376`、`-13c249f`；
  - 其余 22 个 `*-identical` 与 `all-seeds-is-union`。
- 输出里没有 `MISSING`（只在命令文本里出现）。
- 与工作者日志 `evidence/cycle-16/01-rerun-log.txt` 的差异共 24 行，都在预期之内：
  - 首行的 HEAD 不同；
  - 本克隆处在游离 HEAD，多出 git 的提示文字；
  - 处置提取段工作者隐去了，本日志照录：保留 4、删除 24、加闸 50、改为私有 1，合计 79，与第 14 圈相同（HX-052 不是「本项关闭」行）。
- 人口行 416 行。`D` 与 `HEAD` 之间只有本步的 12 行改了，前五栏不变；其余 404 行整行不变。
- `unclassified-rows` 为 299，即 `grep -E '^\| [A-Z]{2}-[0-9]+ ' population.md | awk -F'|' '$7 ~ /未归类/' | wc -l`。

## 3. 与工作者的比对

### 3.1 归类标签

12 行全部一致：
- TR-150、TR-152–TR-157、TR-159–TR-162 是「由声明驱动的框架写（带前提）」；
- HX-052 是「内核跨包管道」，D-04，加闸。

### 3.2 前提

- 11 行的前提段，按字面比对：TR-150–TR-157 这 7 行相同；TR-159–TR-162 多一条 (6)，即 D-11 (iii)，因为守卫用的是 `properties.contains`。
- (1)–(5) 与我在 `01` 第 2.1 节独立列出的五条路径、与已锁定的 TR-151 都一致。HX-006 经 (2) 的 SC-006 覆盖。末句「任一条不成立则改判本项关闭」在。

### 3.3 各行调用点计数

各行写的非测试调用点计数与重跑中 (viii)-9 (c) 段的输出逐个相等：1、2、1、5、7、2、6、2、1、1、1。

### 3.4 组条件与反例

- **(viii)-9**：守卫是五个属主守卫之一，且守卫行号小于首个写调用的行号。重跑输出满足这一条的恰是 TR-150–TR-157、TR-159–TR-162。
- 反例 TR-147、TR-163、TR-145 成立：
  - TR-147 的守卫是 `require_internal_state_key`；
  - TR-163 的守卫是 `allow_external_process_fence`；
  - TR-145 没有守卫。
- TR-158 不在组内，用的是内联的 `match`。这与我 `01` 第 1 节的反例一致。
- **(viii)-10**：输出 HX-052、HX-059 两行；反例 TR-147、HX-006 成立。

### 3.5 孪生行与判断数

- 工作者判本步没有孪生行，与我的判断一致。
- 判断数：组 1 计 1 + 11 = 12，组 2 计 1 + 1 = 2，合计 14，与我估的相同。

### 3.6 不一致之处：TR-154 的写集（见卡片 1）

- 工作者写的是「写集：该实体的行（删除）」。
- 我的裁定（`01` 第 2.3 节 TR-154 行）认为写集超出属主实体，依据应写出级联及其声明来源。

## 4. 卡片 1 的证据：`delete_owned_entity` 经存储删除级联写其它对象

- **调用链。** `ComputationContext::delete_owned_entity` 只调用 `self.storage.delete_in_tx(self.tx, entity_name, match_exp, emitted)`（`src/runtime/protocol.mbt:688`）。`delete_in_tx` 的文档注释（`src/storage/er_storage.mbt:3210`–`:3213`）写明会级联。
- **代码里的 DML 落点：**
  - 沿 `is_target_reliance` 关系做广度优先发现，依赖方按 `rel.target_entity` 入队（`:3300`–`:3420`）；
  - 删除连接表行（`:3712`）；
  - 把引用方的内联外键置空：`:3795` 经 `update_in_tx_with_ledger` 写宿主实体，`:3874` 直接 `UPDATE … SET <fk> = NULL`；
  - 删除根实体的行（`:3943`、`:3956`），以及自引用级联与依赖方的行（`:3997`、`:4018`，按 `ent_mapping.table_name` 逐个实体执行）。
- **执行证据。** 既有测试在基线门禁中通过，它们断言删除会级联：
  - `src/runtime/setup_hook_and_hard_delete_test.mbt:337`（「… reliance cascade …」）；
  - `src/storage/relation_matrix_test.mbt:1758`、`:1765`（「multi-hop reliance cascade」，两个方言各一）。
- **可达性：没有执行验证。**
  - 检索 `src/core/schema.mbt`、`src/core/compile.mbt` 中的 `reliance`，以及 `derived` 加 relation、endpoint、source_entity、target_entity，都没有找到禁止计算拥有的实体做关系端点的规则。`schema.mbt:3789` 对 `is_target_reliance` 只要求源端基数为 1。
  - 树里没有找到现成的正例 schema。查过 `vertical_spine_e2e_test.mbt:2080`、`transform_contract_test.mbt:82` 起的套件、`event_folded_erase_test.mbt`。
  - 因此「计算拥有的实体被级联波及」只是代码路径上的事实，不是已执行的事实。
  - 对 TR-164，可达性由代码本身给出。留存针对的是普通事实实体，它的三条删除路径都直接调用 `self.storage.delete_in_tx` 删留存实体（`src/runtime/retention.mbt:190`、`:276`、`:361`）。`:76`–`:80` 的文档注释还写明，存在「relation endpoint, or incoming foreign key」时必须走 `delete_in_tx`。
- **级联的声明来源。** `Relation.is_target_reliance`（`src/core/relation.mbt:73`），以及关系的基数与布局：`src/storage/table_map.mbt:2428`–`:2446` 决定内联外键放在哪个实体上。
- **结论。** 级联由 schema 静态确定，按 P-1 口径 (a) 仍是声明驱动，归类标签不变。依据写的写集漏了其它实体的行与列，以及它们的声明来源。
- **与 D-04 的关系。** D-04 的条件是「方法体校验了所写对象是当前属主的目标」，而本行的级联部分不满足这一字面条件。这一行要么靠 P-1 (a) 直接成立，要么需要 D-04 的措辞覆盖它。这与 N-21（TR-158：守卫的对象窄于实际写入的对象）同形。

## 5. 定向扫查（同一误区：保留行的写集只写「直接调用的目标」）

- **本步 11 行中的其余各行：**
  - TR-157 `delete_relation_in_tx`：连接表布局删链接；内联外键布局把宿主上的外键置空（`er_storage.mbt:4527`–`:4556`）。那一列是该关系自己的存储，没有 reliance 级联，依据成立。
  - TR-155 写的也是关系自己的存储，依据成立。
  - TR-152、TR-153、TR-159–TR-162：更新与 upsert 路径对单表 `UPDATE`（`:2889`、`:3073`、`:3108`）。`settle_inline_fk_transitions_in_tx`（`src/storage/filtered_views.mbt:2088`）只读并产生事件，依据成立。
- **一条线索，没有执行验证，不阻塞，交复评参考。** `collect_inline_fk_transition_checks_in_tx`（`filtered_views.mbt:1962`）处理补丁中含有挂在该实体上的内联外键属性的情形。所以 `Entity(X)` 属主经 `update_owned_entity` / `create_owned_entity` 可能改写挂在 X 上的另一条关系的链接。「属主为实体是否覆盖挂在它上面的关系」没有定论。
- **已锁定行：** 检索已归类、依据含删除的保留类行，得到 TR-154、TR-157、TR-164 与三行交互之内的写。
  - **TR-164** `Controller::maintain_entity_retention`（第 6 圈锁定）的依据写「写集：只删除声明了留存策略的实体的行」。
    - 它的三条删除路径直接对留存实体调用 `delete_in_tx`（`src/runtime/retention.mbt:190`、`:276`、`:361`），文档注释 `:76`–`:80` 也预期了关系端点与引用外键，即同一级联。
    - 「只」字与事实不符。同一误区，随卡片 1 一并修正。
  - 三行交互之内的写的标签不依赖写集，不受影响。
  - TR-151 的 `create_in_tx` 是平铺插入（`er_storage.mbt:642` 起），不受影响。

## 6. N-21 的独立核对

我在 `01` 第 1 节已从源码独立得到同一事实：TR-158 `ensure_group_host_by_key` 只校验属主为宿主实体上的一个 `Property`，然后在宿主实体里按调用方给的键与字段新建行（`src/runtime/protocol.mbt:767`–`:787`）。宿主实体按编译规则必须是「具体的非派生实体」（`src/core/compile.mbt:1451`、`:1457`）。方法里不看 `auto_create_host`，非测试调用方只有 `src/computations/agg_common.mbt:2271`、`:2330`。设计 F-10 把它列为「方法体开头校验所写对象是当前属主的目标」，与源码不符。已锁定的 TR-151 不受影响：它的守卫与写入对象相同。

## 7. 门禁

- 九份 `.mbti` 对 `Controller::atomic_*`、`BusinessTransactionScope::atomic_*` 的检索为 0。
- 本步没有改 `src/`，没有建测试道。
- REQ-11：对 `13c249f..HEAD` 在 `docs/` 下的加行做下游业务词的一次性检索，命中 0；词表不写入文档。
