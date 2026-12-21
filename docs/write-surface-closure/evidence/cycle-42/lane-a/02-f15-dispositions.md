# F-15 的三份清单：第 (4) 步提交 `1b09462` 与修复前 `c8edb4e` 的差别及新行的处置

命令：`bash f15_lists.sh <rev>`（本目录），输出 `02-f15-lists-c8edb4e.txt`、`02-f15-lists-1b09462.txt`。各节的检索与 `population.md` 第 1 节 (iii)-1 至 (iii)-5 相同，另加 A2（`resolve_schema_handles` 的 `push`）、A4（按声明注册入口的使用点）、A5（各引擎 `attach` 向控制器登记什么）、B2（引擎文件里的铸造点）、C1（异步引擎里定属主的位置）。铸造点的上溯（契约 1 B (7)）在 `b7/`，比较在 `b7/compare.txt`。

处置口径照设计 D-11 (ii)：调度器的 handle 只能来自带能力参数的直接注册、工厂构造、按声明注册三种；后两种的属主在解析时确定一次并钉住，不再向应用询问。

## 一、调度器 handle 的来源（A 节）

| 行 | `c8edb4e` | `1b09462` | 处置 |
|---|---|---|---|
| A1 调度器构造点 | 3 行（1 处调用 `controller.mbt`，2 处声明） | 同（行号移动） | 不变 |
| A2 `resolve_schema_handles` 的 `push` | 2 处：直接注册的 handle、工厂一路 | 3 处：`protocol.mbt:1597` 直接注册（`needs_declaration` 为假）；`:1613` 新增，按声明注册的 handle 经对照后包成 `PinnedHandle`；`:1632` 工厂一路 | 新增的 `:1613` 即 D-12 的来源：读一次 `target()`、`id()`，要求 `schema_declares_async_computation_on`，否则 `RuntimeError::Unsupported`；钉住。测试：`async_declared_target_test.mbt` 前两个、`computation_handle_id_pinning_test.mbt` |
| A3 加闸注册入口的非测试调用点 | 2 行：`engine.mbt` 的 `attach`（铸造能力，第 (3) 步的临时铸造）、`controller.mbt` 转交自己的能力参数 | 1 行：`controller.mbt:1250` | `attach` 一行消失；内核不再代调用方调用加闸的注册入口 |
| A4 按声明注册入口 | 无 | 4 行：定义 2（HX-140、HX-141），`controller.mbt:1263` 转交，`engine.mbt:88` `attach` | 新行进 `population-additions.md`（HX-140、HX-141），M-04 第 (8) 步裁定 |
| A5 各引擎的 `attach` | `AsyncComputationEngine::attach` 登记异步钩子并调 `register_computation` | 改调 `register_declared_computation`；另三个引擎只登记钩子，不变 | 同上 |

## 二、铸造点（B 节）

- 条数 359 → 358（`b7/compare.txt`：原始检索与表都相等）。少的一处是 `engine.mbt` 的 `attach`；B2 节引擎文件 13 → 12，其余文件逐个相同。没有新增铸造点。
- B (7) 上溯：到达的公开函数 106 → 105；两份人口文件里都找不到的 3 → 2，去掉的是 `AsyncComputationEngine::attach`，剩 `ManagedRuntime::close`、`Controller::build_source_map`（`c8edb4e` 上就有，按设计在 M-04 第 (8) 步首步重跑 B (7) 时处置）。`@kernel.Cap` 的其它出现形式 0，参数声明 67 → 67。

## 三、定属主的位置（C 节）

- 14 行，`c8edb4e` 与 `1b09462` 逐行相同（只差行号）。
- 其中 `src/async_computations/engine.mbt:859` 的 `active_owner=Some(entry.def.target)`（SC-006）：`entry.def.target` 现在是引擎在 `register` 时复制的值（`engine.mbt:40`），`handle_async_return` 在构造上下文之前对照 schema（`:649`）。处置：D-12 的第二处对照，测试是 `async_declared_target_test.mbt` 第三、四个。
- `src/migration` 三行与 `src/runtime/scheduler.mbt` 三行的属主取自 `resolve_schema_handles` 的结果，来源即上表 A2 的三处，都已加闸或钉住。

## 四、非内部 `.mbti` 中签名含 `&ComputationHandle` 的行（D 节）

- 27 → 29。新增两行：`ComputationRegistry::register_declared_handle`、`Controller::register_declared_computation`，属 `evidence/d3/01-handle-sources.txt` 第 8 节「接收 handle、可能使它运行」一组；处置：解析 handle 时对照 schema 并钉住（D-12），与 D-11 (i) 加闸的两行同组、处置不同。
- 其余 27 行逐行相同（只差行号）。

## 五、未经对照的原始列表的读者（E 节，顾问意见后补）

- `ComputationRegistry::registered_handles()` 返回含按声明注册、尚未对照的 handle 的列表。它在 `1b09462` 上的非测试读者共四处，与 `c8edb4e` 相同（只差行号）：
  - `controller.mbt:1385`：`compute_dynamic_full_old_record_entities` 读目标与依赖，只标记哪些记录要取完整的旧值；
  - `:1832`：`computation_count` 在解析失败时计数；
  - `:3493`、`:4458`：判空，决定是否跳过传播。
- 这四处都不运行 handle、不定属主。
- 调度器只在 `controller.mbt:1846`（`Controller::ensure_scheduler`）构造，所用的 handle 来自 `:1845` 的 `resolve_schema_handles`（E1 节）。`Scheduler::new` 没有非测试调用点。
- 处置：不是来源，记入 HX-141 的依据，M-04 第 (8) 步裁定。
