# The kernel hands out the very mapping and graph it runs by, and what the application makes of them it does

```escaped-defect
issue: #23
tier: full
mechanism: admission-policy
module: storage, runtime
lanes: facade-e2e, pg
status: closed
fix-commit: fc38b513
```

本条由写面关闭任务（`docs/write-surface-closure/`）第 55 圈的裁定与普查查出（账本 N-195、N-196、N-235 (3)、N-248，计算图一半原登记为 OOS-11）。表映射与计算图是同一个根因，写在一条里：映射在 `11c69bf8` 修复，计算图在 `889770a9`；映射还有一半在 `fc38b513`：应用自己算的一份与内核的共用一部分。与 `2026-12-23-values-handed-over-stay-the-applications.md` 是相邻的一条：那里交出去又被接着用的是一次调用里的行、事件与参数，这里是控制器一直握着的两个对象。跟踪去向是该任务的设计与评审账本，不开 issue、不在 issue 上评论（该任务 P-13）。

证据目录：`docs/write-surface-closure/evidence/cycle-55/lane-b-table-map/`，下文写作 `R/`。

## Escaped defect

- 症状：应用的代码不发一条 SQL，只改一个它拿到的 Map 或数组，内核此后就不照声明做事，派发照常提交，不报错。
  1. 计算经 `ctx.table_map()`、钩子经存储的公开字段 `table_map` 拿到表映射。对调两列的列名，两个值写反；把表名换成另一张表，行写进那张表；清空视图，依赖视图的计算不再跑；换掉关系的外键列，本该被拒绝的写通过。
  2. 应用经 `Controller::build_source_map()` 或 `Scheduler.source_map` 拿到计算图。清空订阅或次序，该跑的计算不跑，派生行缺失；改订到另一个计算，跑的是另一个。
  3. 前两条修复之后仍在的，由验收者查出（`docs/write-surface-closure/evidence/cycle-55/lane-b-table-map-acceptor/acceptance.md` 卡片 1）：应用用 `EntityToTableMap::from_schema` 自己算一份，改它的条件，内核的映射跟着变。换掉视图的连接键，别的行进了视图并照常传播；换掉检查约束读的东西，该接受的行被拒绝；在建表之前换掉唯一约束与唯一索引的条件里的值，该拒绝的重复行写了进去。
- 证据（测试输出）：`R/proofs.txt`；普查时的探针在 `docs/write-surface-closure/evidence/cycle-55/lane-c-survey/probes/`。
- 层：storage（`ERStorage` 的字段）与 runtime（`ComputationContext::table_map`、`Scheduler` 的字段、`Controller::build_source_map`）。
- 根因（机制，而不是看得见的失败）：两样都由声明导出一次，控制器一直握着，写与传播每次都读它；它们的类型是公开、可以原地改的容器，而读取它们的入口交出的就是那一个对象。文档注释说映射是「immutable」，类型并不保证。第 3 条是同一件事的另一面：`from_schema` 把声明里的条件与表达式原样放进映射，同一个 schema 算出的每一份都指向 schema 里的同一个数组。
- 最近的现有测试（路径；没有则写「无」和应负责的 lane）：映射：`src/async_computations/async_lifecycle_test.mbt` 的 `property-scope async lifecycle…`，它的计算读 `ctx.table_map()`。计算图：`src/runtime/runtime_test.mbt` 的 `ComputationSourceMap Kahn sort…`，它取 `build_source_map()` 之后再派发。
- 逃逸证明（escape-proof 命令与结果）：两块在 `ee694b70` 上都通过，native 与 js（`R/proofs.txt` 的 nearest 一段）。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：现有测试都只读拿到的对象，没有一处改了它再看内核做什么。第 3 条逃过修复时的检查，是因为比较两份映射的探针逐个列举容器，没有列到视图的连接键与检查表达式里的数组；改为从两边走遍对象图取交集。
- 要补的覆盖（层、推导方法、目标文件）：根包黑盒，两库，经真实的派发。`src/kernel_map_changed_by_the_application_test.mbt`：两条取得映射的路 × 普查的四种改法，加不改的对照。`src/kernel_graph_changed_by_the_application_test.mbt`：三种改法，加不改的对照。应用写不出原来的代码，由外部模块证明：`R/tests/outsider.sh`。应用自己的一份：三类条件（实体与关系都有）× 建表之前与计算里，看写成的、被拒绝的与派生的行；另在 js 上走遍对象图，内核的映射与应用的一份、与 schema 共用的数组和 Map 为 0。
- 类别普查（修复后）：从接口文件找能到达这两种类型（含它们的各部分）的公开字段、函数返回值与回调参数，`R/tests/roads.py`，输出 `R/roads.txt`。

  | 位置 | 交出的 | 状态 |
  |---|---|---|
  | `ERStorage::table_map`、`ComputationContext::table_map` | 内核自己的那一份 | covered：都要 `@kernel.Cap`，应用铸不出 |
  | `EntityToTableMap::from_schema` | 每次新算一份 | covered：每一份的可变部分都是它自己的，与别的一份、与 schema 都不共用（`R/shared.txt`） |
  | `EntityToTableMap` 的读方法 | 接收者的一部分 | 不适用：接收者是应用自己的 |
  | `Scheduler.source_map` | 内核自己的那一张 | covered：私有 |
  | `Controller::build_source_map` | 每次新算一张 | covered |
  | `ComputationSourceMap::build`、`build_with_schema` | 由参数新算 | 不适用 |
  | 内核别的对象 | | 该任务的普查 N-196（`lane-c-survey/survey.md`）：提交后的事件、交互上下文、schema 三样另作处置，不在本条 |
- red-first 证明（修复后；命令与结果）：`R/proofs.txt`（脚本 `R/tests/proofs.sh`），native 与 js 相同：
  - `bash scripts/escape-proof.sh --target native|js src ee694b70 'the mapping *'` → `failed: 3`，`ESCAPE-PROOF: red [test-failure]`。要在 `d1d86c78` 的检出里跑：那时测试改的是交出的映射。修复之后这样的代码编译不过，测试改成改应用自己算的一份，这个样子的在 `ee694b70` 上也通过。所以修复之后守住这一条的是接口：`R/outsider.txt` 的攻击编译不过。
  - `bash scripts/escape-proof.sh --target native|js src ee694b70 'the graph a controller*'` → `failed: 1`，`red [test-failure]`。
  - `bash scripts/escape-proof.sh --target native|js src 87702f60 'a mapping of the application*'` → `failed: 1`，`red [test-failure]`；js 上 `'the mapping of the kernel*'` 同样。
  - 修复之后都通过。
  - 判别：把计算图照旧交出（T1），测试变红；放开任何一处接口（I1 至 I5），外部模块的攻击又编译得过；让映射的某一类条件仍与 schema 共用（D1 至 D8），测试变红。`R/variants.txt`。
- 后来的变化：`2026-12-24-a-compiled-schema-can-still-be-changed.md` 把声明改成只读的类型之后，映射的条件可以与 schema 共用，`from_schema` 不再逐个拷贝；上面的 D1 至 D8 与 `R/shared.txt` 里「与 schema 不共用」说的是那之前的代码。
- 最小 schema 复现（下游报告时必填）：不适用（普查发现）。最小 schema 在测试文件里。
- 依赖缺陷（仅 C2）：不适用。
