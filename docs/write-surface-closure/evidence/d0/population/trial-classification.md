# 立项期试归类（核心目标 1 契约的 C 类切片）

基线 `1ad923a`。成员从汇点追踪输出（同目录 `sink-trace-output.txt`）与各 `pkg.generated.mbti` 中取。裁定依据是 Task 价值判断 P-1 的口径 (a) 及 P-3、P-4 的补充结论。

| # | 成员 | 位置 | 归类 | 所凭声明与写集来源，或处置 |
|---|---|---|---|---|
| 1 | `Controller::atomic_increment` | `src/runtime/controller.mbt:5184` | 本项关闭（G1） | 无声明；目标由调用方任选。H-1 的这一格已在基线复现（`../probe-h1/`） |
| 2 | `TransactionalAuditContext::create_fact` | `src/runtime/audit.mbt:168` | 本项关闭（G1，P-3 补充结论） | 无声明；实体名由回调任选 |
| 3 | `ERStorage::new` | `src/storage/er_storage.mbt:24` | 句柄外露 (a)，本项关闭 | 构造出的句柄可调用全部存储写方法；处置为要求内核能力值（切片见 `../slice-gated-constructor/`） |
| 4 | `Controller.storage` 公开字段 | `src/runtime/pkg.generated.mbti:360` | 句柄外露 (a)，本项关闭 | 同上 |
| 5 | `Controller::dispatch_event_source` | `src/runtime/controller.mbt:4158` | 由声明驱动的框架写 | 声明：`EventSource(name, event_entity)` 与其执行计划；写集：声明的事件实体的一行及其下游计算；取值来自调用方载荷。不经准入一点登记为范围外发现（P-1） |
| 6 | `Controller::erase_subject` | `src/runtime/compliance.mbt:2279` | 由声明驱动的框架写 | 声明：属性与实体上的 `@pii` 标注；写集：标注所及的列与行。其中调用的 `PiiErasureHook` 属 (c)，另行登记 |
| 7 | `Controller::maintain_entity_retention` | `src/runtime/retention.mbt:415` | 由声明驱动的框架写 | 声明：`Entity.retention` 与 `EventPersistence::TransactionalAudit(retention_ttl_ms)`；写集：策略所及的行的删除 |
| 8 | `ComputationContext::create_owned_entity` | `src/runtime/protocol.mbt:615` | 由声明驱动的框架写 | 声明：计算绑定的目标实体；方法体首句 `require_entity_owner(entity_name)` 校验所写实体即当前计算的属主 |
| 9 | `ComputationContext::set_owned_global_value` | `src/runtime/protocol.mbt:601` | 由声明驱动的框架写 | 声明：计算绑定的全局键；`require_global_owner(key)` |
| 10 | `ComputationContext::ensure_group_host_by_key` | `src/runtime/protocol.mbt:767` | 由声明驱动的框架写 | 声明：`auto_create_host` 的属性计算；校验 `active_owner` 是该宿主实体上的属性 |
| 11 | `ComputationContext::advance_external_process_fence` | `src/runtime/protocol.mbt:929` | 由声明驱动的框架写 | 声明：`ExternalProcessSpec.attempt_fence_property`；未声明的过程名被拒绝 |
| 12 | `ComputationContext::set_internal_state` | `src/runtime/protocol.mbt:553` | 内核跨包管道，本项关闭（要求内核能力值） | 只校验键以 `__axiom_` 开头，没有与任何声明的绑定；写的是框架内部字典键（P-4 补充结论二） |
| 13 | `ComputationContext::schedule_timer` | `src/runtime/protocol.mbt:305` | 由声明驱动的框架写（待 M-02 复核） | 自身不写库，把声明式的定时请求转给已注册的 `RuntimeHook::on_schedule_timer`；钩子属 (c) |
| 14 | `DatabaseDriver::execute`（开放 trait） | `src/driver/pkg.generated.mbti:146` | 范围外并已登记 | 应用自带句柄上的原始 SQL，P-14 第 (ii) 条与 P-4 补充结论一 |
| 15 | `SetupAcceptanceHook::before_setup`（参数含 `ERStorage` 与 driver） | `src/runtime/pkg.generated.mbti:920` | 范围外并已登记 | (c) 类扩展 trait，另立任务 |
| 16 | `MigrationHandlers` 的处理器返回值 | `src/migration/pkg.generated.mbti:597` | 范围外并已登记 | P-1：不透明，另立任务 |

计数：16 个成员，未知 0。五类都出现过；第 13 行标了待复核，不算已锁定。

计时：第 9–13 行这 5 个成员作为一批计时，从读取方法头与方法体的命令发出到本文件写出共 26 秒，即每个成员约 5 秒。这 5 个成员的文档注释都直接写明了校验，属于容易的一类；第 1–8、14–16 行是在调研中陆续裁定的，没有单独计时。
