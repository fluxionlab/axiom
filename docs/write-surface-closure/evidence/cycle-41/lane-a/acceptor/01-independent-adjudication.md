# 第 41 圈 A 路验收者：第二类单元的独立裁定（读提案之前）

M-04 第 (3) 步要求验收者对照基线原文独立裁定的三个对象：D-11 点名的两个 F-10 夹具，与 C2-65 `run_computation_context_encapsulation_negative_suite`（契约 3「加闸、未删除的符号」一条；任务文件 P-22 补充结论 1：其中对 `Controller` 直写的断言组一并在本步裁定）。

**所读的提交。** 基线原文读 `e225a67`；改后的代码读 `ef32873`（本路最后一个改 `src/` 的提交；`31c8276` 的 `src/` 与它相同）；判据读 `85b5b54` 上的设计与验收记录（与工作树里的相同，本步没有改它们）。命令都在本角色暂存子目录的干净克隆与其工作副本上运行，原始输出在同目录 `02-checks.txt` 的索引里。

**本文件写下之前没有打开的：** `proposal.md`、`retro-entry.md`、`test-changes.md` 本步的差异、`docs/escaped-defects/` 的新条目、工作者在本目录的各个证据文件（只看到文件名）。看到过的：进入后第一条命令 `git log --oneline` 列出的本路提交标题（含「FuzzJob fixture sends the created job's secret as a tag」与「post-advisor corrections」），以及各提交改动的文件名。

## C2-65 `run_computation_context_encapsulation_negative_suite`（`src/v2_patch_and_rsm_contracts_test.mbt`）

基线原文（`e225a67` 第 1246–1564 行）：两个自定义计算（`EncapHost.derived_tag` 上的属性计算、`EncapOwnedMirror` 上的实体计算）的回调按 `mode` 做 11 种越权写；测试经 `Controller::create_fact` 播种并触发，断言每种都抛 `DerivedFieldWriteForbidden`，事后没有副作用。本步没有改这个文件；它与基线的差异只有 M-04 第 (1)(2) 步加的 1 个能力实参与 M-05 第 (1b) 步的 3 处测试支撑入口。

事实（命令输出）：
- 对 `ef32873` 上的该文件按 `evidence/cycle-38/lane-a/reverse.py`（契约 3 B 类第 1–5 条）还原并 `moon fmt` 之后，整个文件与基线逐字节相同，单元的行范围当然也相同（`02-checks.txt` C 节）。
- 本角色在 `ef32873` 上跑的反向比对（第 40 圈 `rev_compare.py`，参照改为 `85b5b54`、划分表取 `85b5b54` 上的 `test-changes.md`）对 C2-65 报「byte-identical to the baseline: yes」。

裁定，按断言组：

| 组 | 涉及的被关闭写面 | 断言保护的行为 | 处置 | 理由 |
|---|---|---|---|---|
| a | `ComputationContext::set_internal_state`（加闸，D-04；回调体内，`forbid_non_internal_dict` 一种），及其后的 `get_global_value("user_namespace_key") == None` | 非 `__axiom_` 前缀的内部状态键被拒（`DerivedFieldWriteForbidden`），且没有写进 `_RealDictionary_` | **留在加闸的入口** | (i) 成立：还原后逐字节相同（上面第 1 条）。(ii) 成立：模块之内到达被断言行为的路径 `src/computations/agg_common.mbt:2927`（`set_internal_state_in_tx` 以铸造的能力调用 `ctx.set_internal_state`）→ `src/runtime/protocol.mbt:562`（`require_internal_state_key(key)`）→ `:446`–`:452`（无前缀即抛 `DerivedFieldWriteForbidden`）；`set_internal_state_in_tx` 的非测试调用方有 `transform.mbt:209`、`real_time.mbt:115`、`state_machine.mbt:68` 等十余处。闸关的是模块之外的那条路，这条运行期检查仍是模块之内全部调用的守卫，断言照旧有对象。 |
| b | `Controller::create_fact`（M-05 删除；现经 `TestWriter::create_fact`）：两处播种、循环里 11 次触发（`try` 后接 `catch` 且分支里有 `fail`，R2）、事后的计数断言 | 写入在自己的事务里同步传播计算，回调的越权写以 `DerivedFieldWriteForbidden` 从写入调用上浮，整个事务回滚（`EncapHost` 仍 1 行、`EncapTarget` 的 `note` 未变、镜像仍 1 行） | **留在测试支撑入口** | 断言观察的是「写入调用在它自己的事务里传播并在出错时整体回滚」：`EncapHost` 仍是 1 行，说明触发它的那次建行也回滚了。这正是 P-5 要求测试支撑入口与被删入口一致的语义；`TestWriter::create_fact` 的方法体就是被删方法的方法体（D-07，第 40 圈 `body_cmp.py`，本圈在 `ef32873` 上复跑仍只差 `delete_relation` 块尾一个空行）。单元经反向替换逐字节相同，「断言未变」由命令给出。被保护的上下文守卫本身对应用也可达（经交互派发的传播），但本单元断言的回滚范围是写入入口自己的事务，迁到派发不能逐字保留它，也没有必要。 |

判断数：2（两种处置各 1；按「契约 3 C 类的判断数」第二条，两种都由反向替换给出「断言未变」）。

## F-10 夹具一：`build_render_lifecycle_schema`（`src/async_computations/external_process_test.mbt`）

基线原文：状态机 handle `RenderJobRsmHandle` 的 `target()` 自报 `RenderJob` 上的 `[status, retry_count, held_credits, refunded_credits]`（`ef32873` 第 300–306 行，基线同），而 schema 的绑定只在 `RenderJob.status` 上（`BindingTarget::Property`），`RecordStateMachineSpec` 没有 `owned_properties`。handle 的 `apply_event` 写 `retry_count`、`held_credits`、`refunded_credits`（第 446–473 行）。即 F-10 说的「自报并写入未声明的列」。使用它的单元：`run_c03_full_lifecycle_suite`（C2-09）、基线第 2454 行起的回滚测试、第 2302 行起的测试（`include_audit=true`）、`v2_managed_effects_pg_concurrency_test.mbt` 第 19 行。

事实：
- `ef32873` 上该文件还原后与基线只差 1 处：基线第 624 行之后插入 `owned_properties=["retry_count", "held_credits", "refunded_credits"],`（`02-checks.txt` C 节 `revdiff`；反向比对同样只报这 1 块）。使用它的各单元的文本与基线逐字节相同（C2-09 在筛选表里「yes」）。
- 去掉这一行：`ExternalProcess full lifecycle…`、`ExternalProcess mid-flight rollback…`、`v2_managed_effects_pg_concurrency_test` 三个测试在 `setup` 报 `RuntimeError::Unsupported`（`mutations-fixtures.txt` F1、`probe-fuzz-secret.txt` F1b）。即内核的新校验在这个夹具上生效，补的声明是它通过的必要条件。
- 补的三列正是 handle 写的三列，`state_property` 本来就在 spec 里；没有多声明。

裁定：**夹具补上它所写列的声明，单元留在原处，断言不变**。被关闭的是「handle 自报宽于声明的目标」这一写法；夹具改为如实声明之后，各单元仍经工厂按绑定构造的 handle（保留的入口）断言原来的外部过程生命周期、共同拥有列、退款与回滚行为，断言文本逐字节未变。契约 3 C 类的三种处置是按被删除的符号写的、第四种按加闸符号写，都不逐字适用于 R4 点名的夹具单元；D-11 本身规定了它的处置（「改为声明它们所写的列」），这里裁定的是改后断言是否仍断言原行为：是。判断数 1。

## F-10 夹具二：`FuzzJobRsmHandle` 与 `build_managed_effects_fuzz_schema`、`run_managed_effects_fuzz_seed`（`src/async_computations/managed_effects_generative_fuzz_test.mbt`）

基线原文：`FuzzJobRsmHandle::target()` 自报 `FuzzJob` 上的 `[status, held_credits, sla_fence, sla_due_at, secret_token]`，绑定只在 `FuzzJob.status` 上，spec 没有 `owned_properties`。`secret_token`、`sla_due_at`、`sla_fence` 在建行时由交互处理器（`CreateFuzzJobQueued/Draft`、`CreateFuzzJobRollback` 的 `actx.create_fact`）写入，`UpdateFuzzJobSla` 的处理器用 `actx.update_fact` 改两列 SLA；状态机在 `RetryFuzzJob` 上写 `sla_*` 与 `secret_token`。断言部分是独立的指称式预言机（`ManagedEffectsOracle`）与逐步对账（作业、账户、`_Outbox_`、`_ScheduledTrigger_`、`@secret` 零泄漏的键与明文两种检查），加上 7 种注入故障的敏感性资格测试。

事实：
- 还原后与基线差 13 块，按所在顶层项：`FuzzJobRsmHandle::apply_event` 4 块（新增 `UpdateFuzzJobSla` 分支与建行、回滚分支里对 `secret_token`、`sla_*` 的写）、新函数 `mf_patch_sla_from_payload` 1 块、`build_managed_effects_fuzz_schema` 1 块（`owned_properties` 一行）、`run_managed_effects_fuzz_seed` 7 块（三个处理器不再写这三列、`UpdateFuzzJobSla` 处理器改为空操作、生成器的建行载荷由 `secret_token` 改为 `secret_tag`）。预言机、对账与故障注入的代码一行未变（13 块都不在这些代码里，`02-checks.txt` C 节逐块所在项）。
- 为什么要改处理器：声明 `owned_properties` 之后这四列归状态机所有，派生字段守卫拒绝别的写者；所以原来由处理器做的写搬进了状态机。`secret_token` 改由载荷里的 `secret_tag` 推出，理由是交互事件存的载荷剥掉了 `@secret` 列，状态机从事件读不到它（`RetryFuzzJob` 在基线上就是这样做的）。
- 判别：去掉 `owned_properties` → 两个测试都失败（F2）；让状态机的 `UpdateFuzzJobSla` 分支直接返回 `Skip` → 两个测试都失败（F3），说明搬进状态机的 SLA 写仍被对账覆盖。
- `@secret` 检查没有因改写而落空：探针 P1 在每次建行派发之后读 `FuzzJob` 行，断言存的 `secret_token` 等于预言机记为已知秘密的值，两个测试通过；把建行分支改回从事件载荷读 `secret_token`（读不到，存空串），P1 在第一次建行就失败，而不带探针的原测试照样通过（`probe-fuzz-secret.txt`）。即：明文泄漏检查要找的秘密确实在库里，和基线上处理器直写时一样；这一点原测试自己看不见，由本探针确认。
- 没有改断言。R-07「第二个夹具改写后必须改断言才能通过→提请复评」不触发。

裁定：**夹具补声明并把它所写列的写者收归声明的属主，单元留在原处，断言不变**。原断言表达的行为（受管副作用在两种方言上与预言机一致、`@secret` 零泄漏、`@pii`、注入故障可被发现）在改后仍被同一组断言断言；改动只在数据进入的路径上（由交互处理器直写改为由声明的状态机写），且由 F2、F3、P1 证明这些路径仍被对账看见。处置标签同夹具一，不逐字落在契约 3 C 类的三种或第四种里，按 D-11 的规定。判断数 1（四个顶层项同一处置、同一理由）。

## 小计

三个对象 4 个判断：C2-65 两个（留在加闸的入口、留在测试支撑入口），两个夹具各一个（补声明、留在原处、断言不变）。未知 0。
