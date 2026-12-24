# 第 16 圈验收 · M-02 第 7 步 · 独立裁定（先于读工作者材料提交）

验收者：第 16 圈（Opus 5.5）。本文件单独提交，提交之前没有读工作者本步的归类与依据。

## 0. 读了什么、没读什么

- 验收记录只读 `git show B_acc:<验收记录>`。`D` 与 `B_acc` 按设计契约 1 C 类「读验收记录的方式」计算：
  - `D = 13c249f`（`git log -1 --format=%h -G'^## 派发 · 主 agent · .* · M-02 第 7 步' -- docs/write-surface-closure/retro.md`）；
  - `B_acc = 690ebe5`（`git log -1 --format=%h 13c249f -- docs/write-surface-closure/write-surface-closure-acceptance.md`）。
  - 当前的验收记录没有打开。
- 本步的行集用编号差集命令取得，基准为 `D`，比到 `HEAD = 641c2e4`，共 12 行：HX-052、TR-150、TR-152–TR-157、TR-159–TR-162。反向差集为空。
- `HEAD` 的 `population.md` 只用 awk 取了这 12 行的前五栏。
- `population.md` 读的是 `D` 上的版本，即工作者开工之前的版本，其中这 12 行都是「未归类」。读了第 0 节、第 1 节 (iii)(iv)(v)(viii)-1…8、3.3、第 5、6 节，以及已锁定行 TR-151、HX-059 的两栏，用作已接受的口径。
- 没有读：
  - `HEAD` 上 `population.md` 的两栏、第 1 节新增的 (viii) 条目、第 6 节；
  - `classified.py` 的差异；
  - `evidence/cycle-16/01-rerun-log.txt`；
  - `retro.md` 中本步的条目；
  - 当前验收记录里的提案。
- 读到的唯一工作者文字是 `git log --oneline` 中的提交标题，原样：
  - `f0fe560`「classify the owner-guarded ComputationContext write methods and the D-04 named hand-out row」；
  - `b8aa297`「correct the line range of ComputationContext::new in the HX-052 basis」；
  - `34bb666`「log the worker's report that a design fact does not match the source」。
  - 它们透露了分组的名字，没有透露归类。
- `src/` 与 `D`、与 `0a81e35` 都没有差异（`git diff --stat 13c249f HEAD -- src` 为空），因此下文的 `文件:行` 对这三个提交同样成立。

## 1. 独立建立的组条件（我自己的命令）

```
awk '/^pub (async )?fn ComputationContext::/{name=$0; sub(/\(.*/,"",name); sub(/^pub (async )?fn /,"",name); start=NR; body=""; inb=1; next} inb && /^}/{ if (match(body, /self\.require_(entity|relation|global|property)_owner\(|self\.require_patch_properties_owned\(|match self\.active_owner/)) print name" "start" OWNER-CHECK "substr(body,RSTART,RLENGTH); else print name" "start" -"; inb=0; next} inb{body=body"\n"$0}' src/runtime/protocol.mbt
```

- 结果：33 个公开方法，其中 13 个有属主校验：`:601`、`:615`、`:635`、`:659`、`:681`、`:696`、`:720`、`:742`、`:767`、`:809`、`:846`、`:870`、`:900`。
- 本步的 11 个 TR 行就是这 13 个中除去以下两个的部分：
  - `:615` 的 `create_owned_entity`，即已锁定的 TR-151；
  - `:767` 的 `ensure_group_host_by_key`，即 TR-158。
- 我对这 11 行的共用条件：
  - 方法体第一句调用 `require_{entity,relation,global,property}_owner`（`src/runtime/protocol.mbt:453`、`:468`、`:483`、`:498`）或 `require_patch_properties_owned`（`:520`，空补丁拒绝，再逐键调 `require_property_owner`）；
  - 随后唯一的存储写所用的名字、键或补丁的键，就是被校验的那些。
- 校验对 `active_owner` 做模式匹配：
  - `Entity` 只放行同名实体；
  - `Relation` 只放行同名关系；
  - `Global` 只放行同名键；
  - `Property` 只放行同一记录的同一属性；
  - `Properties` 只放行同一记录、在属性数组里的属性。
- **组外反例**（同在属主校验的 13 个里，但不满足「写入对象就是被校验的属主目标」）：
  - TR-158 `ensure_group_host_by_key`（`:767`）：校验的是属主为宿主实体上的一个 `Property`，写的却是在宿主实体里按键新建整行（`ensure_entity_row_by_key_in_tx`，`:787`）。所写对象不是所拥有的目标，而且不核对绑定的 `auto_create_host`。
  - TR-163 `advance_external_process_fence`（`:929`）不校验属主，只校验标志；TR-147 `set_internal_state`（`:553`）只校验键的前缀。这两个在 13 个之外。

## 2. 逐行裁定

### 2.1 共用前提

TR-150、TR-152–TR-157、TR-159–TR-162 共用的前提，与已锁定的 TR-151 相同：
- 校验所对照的 `active_owner`，只能来自 schema 声明。
- 在本提交上它不成立，因此下面每一行的「保留」都是带前提的。
- 前提的五条路径来自我的命令，结果与 TR-151 枚举的一致：
  - `git grep -n -E 'active_owner[[:space:]]*=|active_owner~|with_owner_scope\(|active_owner[[:space:]]*:|^[[:space:]]*active_owner,' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt' | grep -v -E '^HEAD:[^:]+:[0-9]+:[[:space:]]*//'`，得 14 行，即 SC-006–SC-017 的位置；
  - `git grep -n 'ComputationContext::new(' HEAD -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'`，得 8 处：本体 1 处、`scheduler.mbt:1712` 1 处，跨包调用 6 处，在 `async_computations/engine.mbt:820`、`computations/scoped_sequence.mbt:2323`、`:2400`、`migration/keyset_batch.mbt:1582`、`:1678`、`migration/recompute_executor.mbt:4207`。
- 五条路径如下：
  1. **SC-010 / HX-052。** `ComputationContext::new(..., active_owner?)` 是公开的（`src/runtime/pkg.generated.mbti:235`），`ComputationTarget` 也是公开的，因此模块之外可以自选属主。由 D-04 加闸。
  2. **SC-006。** `handle_async_return` 用 `entry.def.target` 作属主（`engine.mbt:820`–`:825`）。这个上下文又经公开字段 `AsyncReturnContext.comp_ctx`（HX-006，`src/async_computations/pkg.generated.mbti:140`）交给回调。由 D-12 对照 schema。
  3. **SC-007–SC-009。** 迁移取已解析 handle 的 `target()`，来源同第 5 条。
  4. **SC-011–SC-014。** SC-011、SC-012 把属主置为 `None`，对这 11 个方法全部拒绝。这一条也说明 `RuntimeHook` 的上下文（`for_runtime_hook`）用不了这 11 个方法。SC-013、SC-014 是私有的 `with_owner_scope`，只被 SC-015–SC-017 调用，属主取 handle 自报的 `target()`（`scheduler.mbt:1715`、`:1955`、`:2076`）。
  5. **调度器的 handle 有三个来源。**
     - 直接注册：SC-002、SC-026、SC-031，非测试调用点 SC-004、SC-005。由 D-11 (i) 加闸。
     - 工厂：SC-003、SC-018–SC-025、SC-032–SC-035、SC-039、SC-040。由 D-11 (ii)(iii) 钉住。
     - 自建调度器：SC-037、SC-038 加上运行方法 TR-165–TR-168。由 D-04 加闸。
     - 异步引擎的挂接（SC-004）改走 D-12。
- 上面任一条落地不成立，这一行就改判「本项关闭」。

### 2.2 写集

- 写集由声明静态确定：所写的对象就是属主目标。按 P-1 口径 (a)，取值来自计算。
- 各方法都不额外写补丁之外的列。`compare_and_set_record_in_tx`（`src/storage/concurrency_primitives.mbt:85` 起）的 `expected_*` 只并入 `WHERE`（`build_cas_match_exp`，`:61`–`:72`），`SET` 只含补丁的键。
- 补丁中 `ExternalBlobRef` 列的取值经 `offload_external_blob_fields` 写入大对象存储（S5 的 `put`），写的仍是所拥有的列。

### 2.3 裁定表

| 行 | 符号 | 我的裁定 | 依据要点（只写本行多出的部分） |
|---|---|---|---|
| TR-150 | `set_owned_global_value` `:601` | 由声明驱动的框架写（带前提，2.1） | `require_global_owner(key)`（`:483`），写 `_RealDictionary_` 中的这一个键（`set_global_value_in_tx`）。声明：目标为 `Global(key)` 的计算绑定 |
| TR-152 | `update_owned_entity` `:635` | 由声明驱动的框架写（带前提） | `require_entity_owner`（`:453`），用调用方给的 `match_exp` 更新该实体的行（`update_in_tx`），补丁的列不受限，因为整个实体都归属主。声明：目标为 `Entity` 的绑定 |
| TR-153 | `upsert_owned_entity_by_key` `:659` | 由声明驱动的框架写（带前提） | 同属主校验，在该实体里按调用方给的自然键插入或更新（`upsert_entity_row_by_key_in_tx` → `upsert_by_key_in_tx`）。声明同上 |
| TR-154 | `delete_owned_entity` `:681` | 由声明驱动的框架写（带前提） | 同属主校验，删除该实体中匹配的行。**写集超出属主实体本身**：`delete_in_tx`（`src/storage/er_storage.mbt:3209`–`:3214` 的文档注释与 BFS 段）会级联删除经 `is_target_reliance` 关系依赖它的其它实体的行（可能是基础事实），清理连接表链接，并把引用它的内联外键置空。这些都由 schema 的关系声明（`src/core/relation.mbt:73`）静态确定，所以仍按口径 (a) 判为声明驱动；编译器不对这些级联建模，已登记为 OOS-06。依据应写出级联及其声明来源，**只写「该实体的行」不完整** |
| TR-155 | `create_owned_relation` `:696` | 由声明驱动的框架写（带前提） | `require_relation_owner`（`:468`），在该关系上新建链接（`insert_relation_link_in_tx` → `create_relation_in_tx`）。内联外键布局下写的是宿主行上的外键列，那是该关系的物理存储。声明：目标为 `Relation` 的绑定 |
| TR-156 | `update_owned_relation_by_id` `:720` | 由声明驱动的框架写（带前提） | 同属主校验，按链接 id 更新该关系的行（`update_relation_by_id_in_tx`） |
| TR-157 | `delete_owned_relation` `:742` | 由声明驱动的框架写（带前提） | 同属主校验，删除该关系的链接（`delete_relation_in_tx`，`er_storage.mbt:4497`）。连接表布局删除链接行；内联外键布局把宿主行的外键列置空（`:4527`–`:4556`）。没有依赖级联 |
| TR-159 | `update_owned_property` `:809` | 由声明驱动的框架写（带前提） | `require_property_owner(record_name, property)`（`:498`），补丁只有这一个属性。关系名走 `update_relation_by_id_in_tx`，实体走按 id 的 `update_in_tx`。声明：目标为 `Property` 或 `Properties` 的绑定 |
| TR-160 | `atomic_delta_owned` `:846` | 由声明驱动的框架写（带前提） | `require_patch_properties_owned(entity_name, deltas)`（`:520`）：拒绝空补丁，每个键都必须是所拥有的属性；按 id 做加法增量（`atomic_delta_in_tx`）。`Entity` 属主不放行 |
| TR-161 | `compare_and_set_owned` `:870` | 由声明驱动的框架写（带前提） | 同 `require_patch_properties_owned`。`expected_state`、`expected_version`、`expected_fence` 只作条件，不写（见 2.2） |
| TR-162 | `compare_and_set_relation_owned` `:900` | 由声明驱动的框架写（带前提） | 同上，作用在关系行上（`compare_and_set_relation_in_tx`） |
| HX-052 | `ComputationContext::new` `pkg.generated.mbti:235`（`protocol.mbt:138`） | **内核跨包管道**；处置为加闸（D-04 点名的已知成员，P-4 (b)，M-04 第 (2) 步） | 交出一个 `ComputationContext`，存储、事务与 `active_owner` 都由调用方给（`protocol.mbt:138`–`:155`），因此是 2.1 第 1 条的那条路，模块之外能自选属主，借上面 11 个方法写任意实体。非测试调用点 7 处，跨 `async_computations`、`computations`、`migration` 三个包加 `runtime` 自身，是真实的跨包管道；另有测试调用。按契约 1 B 类「取哪一种」，有调用方，所以取加闸，不取删除。与已锁定的 HX-059 同类同口径 |

### 2.4 其它判断

- **孪生行。** 我认为本步没有严格意义上的孪生行：
  - 各行的写操作（更新、按键插入或更新、删除、建链接、按 id 更新、删链接、单属性、增量、条件写）与所用的校验函数各不相同；
  - TR-161 与 TR-162 的差别只是作用于记录还是关系行；
  - TR-154 多出级联。
  - 如果工作者把 TR-161、TR-162 划为孪生行，我会核对依据是否只在符号名与 `文件:行` 上不同。
- **判断数。** 按设计第 6 节的计法，若不计孪生行：组的共用条件 1 个 + 11 行 + HX-052 1 行 = 13。HX-052 若单独成组，再加该组的共用条件 1 个，得 14。都不超过 16。
- **本步不涉及 TR-100、TR-101**，因此 HX-085、HX-086 不需要复核。
