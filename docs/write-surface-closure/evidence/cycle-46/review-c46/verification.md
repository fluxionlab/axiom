# 运行期复评 c46 · 取数与读码

评审读的是任务分支 `86964c4` 与 A 路分支 `4d23e75`（`src/` 定稿 `da4a842`）。运行与读码在评审子目录里的干净克隆上做，克隆检出 `da4a842`。

## 1. 钉住改为按值相等的试跑（N-73 (A1)）

- 插桩：`01-pin-eq-trial-instrument.diff`。现行钉住在 `pin_refusal` 里接受一个定义时，另外比较两件事：
  - `exact`：该目标上是否有一条绑定，其目标与定义的目标按值相等（`ComputationTarget` 的 `Eq`，列序与重复都计），且配置相等；
  - `name_eq`：定义所用的任务表名，是否等于 `resolve_task_table_name(绑定的目标, 绑定的配置)`。
- 全量运行：`02-pin-eq-trial-native.txt`。命令是 `moon test --target native`，先跑 `scripts/ensure-deps.sh`。
  - 903 个测试全过。
  - 现行钉住接受 15,179 次，两项都为真 15,179 次，有一项为假 0 次。
  - 异步定义的 `Properties` 目标只出现 1 种：`Acct.[name]`，单列。所以全量运行分不出卡片 3，判别力只能来自探针。
- 正对照：`03-pin-eq-trial-positive-control.txt`。它是第 46 圈 A 路验收者的探针 A，在同一插桩下运行。
  - 按声明列序写：两项都为真。
  - 列序颠倒、一列写两次、两种列序里颠倒的那个：两项都为假。
- js 没有运行。
- 结论：按值相等能分出卡片 3 的写法；在现有测试上不多拒一次。

## 2. 读码（`da4a842`）

1. **任务表名只有一个推导函数。** 函数是 `resolve_task_table_name`（`src/async_computations/ddl.mbt:5`）。
   - 引擎用定义的值调用它：`engine.mbt:84`。
   - 用绑定的值调用它的有：`controller_tables`（`engine.mbt:181`）、迁移的 `manifest.mbt:1590`、`recompute_executor.mbt:1678`、`ddl_executor.mbt:828`。
   - 它对 `Properties` 用 `properties.join("_")`，按原列序，不去重。
2. **引擎由定义推出的其余量里，对列序敏感的还有一个。** `ByComputationGlobal` 的新鲜度键是 `record + ".[" + properties.join(",") + "]"`（`ddl.mbt:424`–`:429`）。按值相等的钉住一并覆盖它。
3. **两套规范键在已编译的绑定上没有差别。**
   - `Schema::compile` 拒绝 `BindingTarget::Properties` 里重复的属性（`src/core/compile.mbt:719`–`:725`）。
   - 所以 `BindingTarget::canonical_key`（只排序）与 `ComputationTarget::source_key`（排序并去重）在每条已编译的绑定上给出同一个串。
   - 两者只在运行期构造的目标上不同，即定义或 handle 自报的目标带重复列。
4. **同步一侧的钉住也按规范键比较，钉住的却是自报的原值。**
   - 位置：`reported_target_is_declared`（`src/runtime/protocol.mbt:1389`）与按声明注册的解析（`:1603`）。
   - 检索 `properties.join`、`properties[0]` 等（`src/runtime`、`src/computations`、`src/migration`、`src/storage` 的非测试代码）：对 `Properties` 目标的列序或重复敏感的用法，只有 `scheduler.mbt:1676`–`:1689`。它在列数为 1 时写 `properties[0]`，否则报错。所以一列写两次的自报目标失败关闭，不会写到声明之外。
   - 迁移里的两处用的是绑定或清单的值：`manifest.mbt:3153` 先排序；`recompute_executor.mbt:3465`、`:3516` 只用来报错或写单列。
   - 这是一次性检索，不是证明。它作为第 (6a) 步单一规则的输入登记（结论 (A4)）。
5. **`handle_async_return` 里 D-12 的检查已被准入蕴含。**
   - `engine.mbt:1011` 先以 `controller_tables(controller)` 准入。钉住要求目标上有带 `async_config` 的绑定，所用的正是这个控制器的 schema。
   - 随后 `:1015`–`:1027` 对同一个 schema、同一个键，查同一件事（是否有异步绑定），没有一个输入能让它单独失败。
   - 注释「engine can be asked to apply a result without ever having been attached」已不成立：准入不依赖挂接。
6. **D-13 (i) 的「只有两个调用点」。**
   - `hard_delete_host_in_tx` 的调用点确实只有两个：`scheduler.mbt:1431`、`:1617`。
   - 但迁移另有一处替计算硬删宿主行：`write_migration_scalar_value_in_tx` 里的 `delete_in_tx`（`recompute_executor.mbt:2714`）。
   - `:4221` 是实体接管时清空目标实体自身的行，目标即声明。
7. **内部状态键。**
   - 键存在 `_RealDictionary_` 里（`agg_common.mbt:2921`）。
   - 状态机的键在两个包里各拼一次：`computations/state_machine.mbt:44` 与 `migration/state_machine_migration.mbt:6`。
   - 迁移按前缀清缓存：`recompute_executor.mbt:1754`–`:1765`。
   - 前缀与冒号的事实见 `evidence/step6-facts/report.md` 第三节，本次没有复跑。

## 3. 排程的输入

- 已用圈数：状态头 47，本次复评计一圈，合并后 48。
- 改 `src/` 一路在第 (8) 步之前的工作，合计 5–8 轮：
  - (5a) 第四次提交 1 轮；
  - (5b) 1–2 轮（复评 c42）；
  - (6a)(6b)(6c) 3–5 轮（N-66 (5) 拆三步，代码步按 1.2 计）。
- 第 (6c) 接受之后两路并行，取较大者 12–16 轮：
  - 只读一路是第 (8) 步：11 步 × 1.25 ≈ 14 轮，B2 在首步重算；
  - 改 `src/` 一路是 M-06：10 轮（复评 c36）；
  - M-05 第三批约 2 步，放在 (5b) 合并后的空档里做。
- M-06 末与 M-07：5 轮。
- 复评 3–6 次。第 42–47 圈有 3 次；余下约 25 轮，按 0.15 计约 4 次。
- 合计：
  - 下限 48 + 5 + 12 + 5 + 3 = 73；
  - 上限 48 + 8 + 16 + 5 + 6 = 83；
  - 第 (8) 步的判断上限若按回退条件退回 12，(8) 约 17 步、21 轮，上限到 88。
  - 点估计 48 + 6.5 + 14 + 5 + 4 ≈ 78。
