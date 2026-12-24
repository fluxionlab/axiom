# 第 13 圈验收者的独立裁定（M-02 第 5 步）

在本分支 HEAD `4bdf13c` 的干净克隆上，从源码与 `.mbti` 写成；`src/` 相对 `6151702` 无改动（`git diff --stat 6151702 HEAD -- src` 为空）。

**写本文件之前读过的材料：**
- 任务文件、设计（含 D-15、D-16、D-17）、评审账本 N-16、OOS-12、OOS-13 三行；
- 验收记录全文，**包括末尾工作者提案第 1–6 条**（见文末「锚定」）；
- 无归类视图（`gen_population.py --view`）中本步 6 行与 4 个条件锁定行的前五栏；
- `evidence/cycle-12/review-c10-reply/verification.txt` 第 1–2 节；
- 第 12 圈验收的 `01-independent-judgement.md`。

**没有读：** `population.md` 的「归类」「依据」两栏、第 1 节 (viii)-5 与 (viii)-6 的文字、第 6 节、`classified.py` 与 `calibration.py` 的差异、工作者的重跑日志。

**本步的行集**（复评 c10 的编号差集命令，`6151702` → HEAD）：HX-116、HX-118、HX-119、HX-124、HX-125、HX-126，共 6 行；另有 4 个条件锁定行 HX-001、HX-078、HX-080、HX-081 须复核。

## 1. 源码事实（非测试代码；命令在克隆根目录运行）

- 字段：`ERStorage` 的私有可变字段 `blob_store : &ExternalBlobStore?`（`src/storage/er_storage.mbt:14`）。`Controller` 的私有可变字段 `read_replica_driver`（`src/runtime/controller.mbt:1054`）。`.mbti` 中 `ERStorage` 的公开字段不含两者（`src/storage/pkg.generated.mbti:224`–`:232`）。
- 调用方：`git grep -n -E 'set_blob_store|\.blob_store\(\)|ensure_blob_store\(' -- 'src/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'`：
  - `Controller::set_blob_store` 无调用方；`ERStorage::set_blob_store` 只被它调用（`controller.mbt:1166`）。
  - `Controller::blob_store` 无调用方。
  - `ERStorage::blob_store` 被 `Controller::reclaim_committed_external_blobs` 调用（`compliance.mbt:1279`，随后 `store.delete`，`:1285`）。跨包：`runtime` 调 `storage`。
  - `ERStorage::ensure_blob_store` 被 `controller.mbt:2863`、`:2875`、`:2887`（跨包）与 `blob_store.mbt:529`、`:552`（同包）调用，其后都是 `store.put`。
- 测试与可执行文档：`git grep -n -E 'set_blob_store|set_read_replica_driver|blob_store\(\)|ensure_blob_store' -- '*_test.mbt' '*_wbtest.mbt' '*.mbt.md'` 4 处。
  - `set_read_replica_driver` 1 处（`src/runtime/v2_replica_telemetry_blob_test.mbt:507`）；
  - `blob_store()` 3 处（同文件 `:852`，`src/storage/v2_idempotency_and_blob_test.mbt:363`、`:384`）；
  - 两个 `set_blob_store` 0 处。
- 副本 driver 的使用：字段的非测试读取点只有 `controller.mbt:3850`。在计划为 `ReadOnlyQuery` 且 `route_to_read_replica` 时取它，构成 `ReadExecutor::Driver(target_driver)`，交给 `execute_readonly_get_dispatch`（`:3865`）。
  - 该函数（`:2997`–`:3089`）只做条件求值、`execute_get_query` 与 after-dispatch 处理器。`ReadExecutor` 是私有枚举，方法只有 `find_records`、`find_one`、`find_relations`、`get_global_value`、`count`、`aggregate`、`find_page`、`hydrate_lookups`（`src/runtime/read_query.mbt`），全是读。
  - 交给应用处理器的 `ConditionCheckContext`、`AfterDispatchContext` 不交出 reader 或 driver（`src/runtime/pkg.generated.mbti:110`–`:126`、`:336`–`:353`）。它们的 `dispatch` 一律抛 `NestedDispatch`（`controller.mbt:392`、`post_commit.mbt:208`）。
  - 所以内核经副本 driver 没有写路径。
- 改绑的后果：`ERStorage::set_blob_store` 把字段换成调用方给的存储；给 `None` 且 schema 声明了 `ExternalBlobRef` 时，换成内核新建的空 `InMemoryBlobStore`（`er_storage.mbt:77`–`:89`）。内核不解引用描述符，载荷只在原存储里。换掉之后，既有描述符经内核解析不到载荷（`evidence/cycle-12/review-c10-reply/verification.txt` 第 2 节的探针）。`ERStorage` 是引用语义，内核持有的实例被改绑就是内核此后的去处。
- 经 (c) 类钩子拿到内核持有的 `ERStorage` 的代码（HX-001、HX-078 等交出位置）能调用 `ERStorage::set_blob_store`、`blob_store`、`ensure_blob_store`。三者都没有能力参数（`src/storage/pkg.generated.mbti:245`、`:268`、`:293`）。

## 2. 本步 6 行的裁定

| 行 | 符号 | 归类 | 处置 | 依据要点 |
|---|---|---|---|---|
| HX-116 | `Controller::blob_store` | 本项关闭 | 加闸 | D-16 (ii)：经内核对象交出可改动载荷的存储（返回 `self.storage.blob_store()`，`controller.mbt:1171`–`:1175`）。持有者可以 `delete` 基础事实的载荷（复评 c10 探针）。内核无非测试调用方。 |
| HX-118 | `ERStorage::blob_store` | 本项关闭 | 加闸 | D-16 (ii)：同上，交出内核持有实例的存储。内核调用方 `compliance.mbt:1279` 在 `runtime` 包，所以取加闸而不是改为私有。 |
| HX-119 | `ERStorage::ensure_blob_store` | 本项关闭 | 加闸 | D-16 (ii)：交出存储，未绑定时先由内核新建再交出（`blob_store.mbt:474`–`:484`）。内核调用方跨包 3 处、同包 2 处。只在未绑定时赋值，不算改绑（契约 1「改绑」一条列明）。 |
| HX-124 | `Controller::set_read_replica_driver` | 范围外并已登记（OOS-13） | — | D-17 (ii)：内核只经副本 driver 读（第 1 节）。替换它只改变只读查询读到哪里，不写任何东西。D-17 (ii) 的退路条件「内核经副本 driver 有写路径」不成立。交出它的访问器 `read_replica_driver()` 是 HX-055（加闸，D-15）。 |
| HX-125 | `Controller::set_blob_store` | 本项关闭 | 删除 | D-17 (i)、D-16 (i)(v)：转发到 `ERStorage::set_blob_store`，改绑内核持有的存储。后果是既有描述符经内核解析不到载荷，即不经声明改动基础事实的值。无非测试调用方，测试与可执行文档中 0 处。 |
| HX-126 | `ERStorage::set_blob_store` | 本项关闭 | 删除 | D-17 (i)、D-16 (i)(v)：同上，直接改绑字段（`er_storage.mbt:81`）。非测试调用方只有 HX-125。模块之外经钩子拿到内核持有的 `ERStorage` 的代码也能调它。存储只在构造时绑定。 |

## 3. 条件锁定行的复核

- **HX-001、HX-080、HX-081：条件满足，锁定解除，原结论「本项关闭（保留）」不变。**
  - 条件：HX-126 归「本项关闭」，处置为删除、改为私有或加闸。HX-126 归本项关闭、处置删除，条件满足。
  - 交出的 `ERStorage` 到大对象存储的三条途径：
    - `blob_store` 与 `ensure_blob_store` 加闸（HX-118、HX-119）；
    - `set_blob_store` 删除（HX-126）。
  - 加上已有的写方法加闸前提，交出的句柄只剩读与建表。
  - HX-081 围绕调用方自己的存储新建 `ERStorage`，不改绑内核持有的对象；调用方自己持有的存储属 OOS-12。
- **HX-078（`SetupAcceptanceHook::before_setup`）：结论「范围外并已登记」不变。**
  - 参数里的 `ERStorage` 是内核持有的实例。它到大对象存储的途径同上，在 HX-118、HX-119 加闸、HX-126 删除之后不剩写。
  - 参数里的 driver 照旧属 OOS-05 / OOS-03。

## 4. 锚定

- **验收者在写本文件之前读到了工作者提案第 1–6 条。** 提案在验收记录末尾，标有「验收者在提交独立裁定之前只读到本行为止」，验收者按流程读该文件时越过了这一行。
- **读到的内容：**
  - 两组的组名、编号、行数与判断数；
  - 修改的文件清单，含「HX-001、HX-080、HX-081 依据末句的替换」「HX-078 依据末句的替换」；
  - 重跑日志的段数与 identical 核对；
  - 向主 agent 的问题与回答（指向 D-17 与 OOS-13，二者本来就要读）；
  - 投入。
- **提案中没有任何一行的归类、处置或依据文字。** 「依据末句的替换」没有说替换成什么。
- **目的怎样仍然满足：** 本文件第 2、3 节的每个结论都从第 1 节列出的源码与 `.mbti` 行得出。D-15、D-16、D-17 与 OOS-13 是设计与账本，本来就是裁定依据。
