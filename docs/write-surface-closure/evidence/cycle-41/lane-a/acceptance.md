# 验收记录 · 第 41 圈 A 路（M-04 第 (3) 步）

本文件是第 41 圈 A 路的验收结论。按设计第 6 节「派发的补充」(2)「各路写哪些文件」，它写在本路证据目录，合并后由主 agent 原样拼进验收记录。

**判据来源：**
- `85b5b54` 上的验收记录（下称「上一版记录」）A 路一节的「下一步要达成的结果」与「门禁」；
- 设计 D-11 (i)–(iii)、F-10；
- 契约 1 A 类第 (5) 段与 B (3)(5)(7)；
- 契约 3 B 类、C 类，含「加闸、未删除的符号」一条；
- 第 6 节 M-04 (3)。

工作者提案在同目录 `proposal.md`。

第 41 圈 A 路验收者，Claude Opus 5.5 high（新起；中途上下文压缩一次，压缩前后同一会话）。

**核验对象。** 本路分支 `claude/charming-noyce-71b73c-lane-a` 的 `31c8276`。只有三个提交改 `src/`：
- 红测试 `1691678`；
- 步提交 `7186421`；
- 夹具二的修正 `ef32873`。

`31c8276` 与 `ef32873` 的 `src/` 相同。核验都在本角色暂存子目录的干净克隆上做。

**读序（如实记录）。**
1. 进入后第一条命令 `git log --oneline` 列出了本路提交的标题；随后看了各提交改动的文件名与证据目录的文件名。
2. 然后读任务文件、设计（D-11、F-10、契约 1、契约 3、第 6 节 M-04 与「派发的补充」）与上一版记录，建判据。
3. 本步的源码与测试差异是核验对象，直接读了。CI、红转绿、变体、探针、反向比对、模块之外的攻击、B (7) 上溯与各门禁都由本角色自跑。
4. C2-65 与两个 F-10 夹具的独立裁定写在 `acceptor/01-independent-adjudication.md`，连同 `acceptor/` 下当时的全部输出单独提交为 `4cc1472`。在此之前没有打开 `proposal.md`、`retro-entry.md`、`test-changes.md` 本步的差异、台账新条目与工作者的证据内容。
5. 之后读了这些文件，比对结果写在下文「根因与范围」第 3、6 条。
6. 顾问调用（本文件初稿提交 `7bbe393` 之后）后补查了三项，结果写进本文件，`01` 文件保持原样：
   - 夹具二在交互载荷通道上的覆盖（`payload-channel.sh`、`ie-probe.sh` 及其输出），见「不阻塞的记录」第 3 条；
   - `&ComputationHandle` 行数（`f15-handle-lines.txt`），见第 4 条；
   - C2-65 条件 (ii) 的读法，单列为第 10 条。

**本圈输出**在 `acceptor/`。`02-checks.txt` 是命令与结果的索引（A–I 节），其余是脚本与原始输出。`mutations-rerun.txt` 是用提交在本目录的 `mutations.sh` 复跑全部变体的输出，与 `mutations-fix.txt`、`mutations-fixtures.txt`、`probe-fuzz-secret.txt` 的结论相同。

**结论：接受。M-04 仍为 `开放`；`next-step` 的 A 路指向 M-04 第 (4) 步（D-12）。**
- **D-11 (i)。** 非内部 `.mbti` 只改两行签名：`register_computation` 与 `register_handle` 加 `@kernel.Cap`，没有新符号。模块之外不带能力调用这两个入口，两个目标都在攻击者文件报错；同一攻击在 `85b5b54` 上编译通过。
- **D-11 (ii)(iii)。** 本角色复跑：
  - 五个红测试在 `85b5b54` 上 `red [test-failure]`，失败都在目标断言上，对照通过；在 `ef32873` 上 6/6 `green`。native 与 js 结果相同。
  - 修复的六个变体都被这些测试抓到。
  - 台账条目合协议。
- **第二类处置。** C2-65 与两个夹具的处置，在实质上与本角色的独立裁定一致。只有夹具的处置标签不同，见第 3 条。
- **测试数。** `ci.sh` 退出码 0，82 / 849 / 816（各 +6，没有减少）。

**进度量（M-04，按「派发的补充」(2)「圈与状态头」写在本路）：** `ungated-plumbing(down)`：3 → **1**。本角色在 `ef32873` 上运行 `evidence/cycle-34/acceptor/m04-initial.sh`：17 个符号中只剩 TR-158 `ComputationContext::ensure_group_host_by_key` 未加闸，SC-026、SC-031 已加闸（`acceptor/m04-initial-ef32873.txt`）。

**对上一圈预期的核对**（上一版记录 A 路「下一圈的预期」）：
1. **命中。** 预期：「`m04-initial.sh` 报 `ungated 1`，只剩 TR-158；SC-026、SC-031 带 `@kernel.Cap`」。证据：`02-checks.txt` A 节。
2. **命中。** 预期：「红测试在修复前 `red [test-failure]`、在步提交 `green`，台账有条目」。
   - 本角色在 `1691678` 的工作副本上对 `85b5b54` 运行 `escape-proof.sh`，native、js 都是 6 测 5 败、`red [test-failure]`；在 `ef32873` 上都是 `green`（`escape-red.txt`、`escape-green.txt`）。
   - 台账条目是 `docs/escaped-defects/2026-12-22-computation-owner-from-handle-self-report.md`。
3. **命中。** 预期：「`ci.sh` 退出码 0，测试数只增不减」。实测 82 / 849 / 816（`ci-summary.txt`）。

**预计投入。** 工作者计划 60–120 分钟，实际按提交时刻约 44 分钟（派发 `85b5b54` 00:07:54，最后一个提交 `31c8276` 00:52:19）。验收者计划 40–60 分钟，实际见本路 `retro-entry.md` 本角色一条。

**两路试行的对照量（设计第 7 节 B6）**：本路本步首验接受 1/1，阻塞卡片 0。

## 未闭合缺陷

本圈 A 路没有未闭合的实现缺陷，也没有阻塞的卡片。D-11 (ii)(iii) 是本步修复的既有缺陷，台账 `status: closed`，`fix-commit` 能被 git 解析。

### 已核验并锁定保留的条目

- **第 40 圈及以前锁定的条目照旧**，以上一版记录为准。
- **M-05 的锁定部分本步未改。** 包括划分（C1-001–C1-273、C2-01–C2-66）、筛选表与 C2-01–C2-06 的处置。`test-changes.md` 本步的差异只有三处：新增的两节；「M-04 第 (2) 步」一节处置一行后补的一句指向；「新增测试文件」两行。
- **C2-65 `run_computation_context_encapsulation_negative_suite` 的处置。** 两种处置并存，各自成立：
  - **加闸的一组**：回调里 `ctx.set_internal_state` 写非 `__axiom_` 键被拒，且 `get_global_value("user_namespace_key")` 为 `None`。处置为「留在加闸的入口」。
    - 条件 (i)：本角色对整个文件做反向替换并 `moon fmt`，结果与基线逐字节相同；反向比对的筛选表 C2-65 为 yes。
    - 条件 (ii)：模块之内的路径读码核对成立。`src/computations/agg_common.mbt:2927` 以铸造的能力调用 `ComputationContext::set_internal_state`；它在 `src/runtime/protocol.mbt:562` 先执行 `require_internal_state_key`，该函数在 `:446`–`:452` 拒绝不带前缀的键。
  - **直写的各组**（播种、合法写、10 种越权写的拒绝与零泄漏）：处置为「留在测试支撑入口」，理由是断言观察的是写入入口自己的事务整体回滚（P-5 (b)）。`TestWriter::create_fact` 的方法体就是被删方法的方法体：`body_cmp.py aefaae5 ef32873` 仍只差 `delete_relation` 块尾一个空行。
- **两个 F-10 夹具的处置。** 补声明，单元留在原处，断言逐字未改；R-07「必须改断言才能通过」的分支不触发。
  - **夹具一**（`build_render_lifecycle_schema`）：只加一行 `owned_properties`。
  - **夹具二**（`FuzzJob`）：四列的写者收归声明的状态机，预言机与对账代码一行未改。
  - 依据：本角色的独立裁定，以及变体 F1、F1b、F2、F3 与探针 P1、P1-neg（见「根因与范围」第 3 条）。

### 不阻塞的记录

1. **`PinnedHandle::id()` 的钉住没有测试覆盖。**
   - D-11 (ii) 要求调度器经包装读到的 `target()` 与 `id()` 都是校验时读到的值。修复也这样实现（`pinned_id`），台账也这样写。
   - 但把 `id()` 改回转发给工厂的 handle（变体 M7）之后，6 个测试仍然通过。上一版记录要求的红测试清单不含 `id()`，所以这不是本步的缺口。
   - D-12 的按声明注册入口「与工厂一路同样钉住」，第 (4) 步的红测试顺带断言 `id()` 是最省的补法。写进了下一步的不变量。
2. **`ComputationContext::new` 保存属主副本这一点没有单独的测试**（变体 M8：6/6 通过）。构造函数自 M-04 第 (2) 步起带 `@kernel.Cap`，模块之外够不到。台账普查表把这一行标为「covered by gate（副本没有单独的测试）」，标法如实。
3. **夹具二在步提交 `7186421` 上曾使 `@secret` 明文泄漏检查落空，`ef32873` 已修正，最终状态无缺陷。**
   - 机制：`7186421` 让状态机从派发载荷读 `secret_token`；交互事件保存的载荷去掉了 `@secret` 列，状态机给新建行写了空串。对账只在 Outbox 与定时器载荷里找已知秘密的明文；库里没有秘密时这项检查必然通过，测试照旧通过。
   - 工作者在顾问提醒后自行发现，在 `ef32873` 改为载荷带标签、状态机写 `tok-sec-<tag>`。
   - 本角色独立确认：探针 P1 在 `ef32873` 上通过；把建行分支改回 `7186421` 的写法，P1 在第一次建行就失败，而不带探针的原测试照样 2/2 通过（`probe-fuzz-secret.txt`）。
   - 这说明原测试本身看不见库里的秘密是否存在。夹具与判定器在这一维上的缺口不在本步范围，留作记录。
   - **另一条通道（顾问之后补查）。**
     - 问题：基线上建行的派发载荷带 `secret_token` 本身，`ef32873` 上只带 `secret_tag`。所以建行时，已知秘密不再经过「交互载荷存进 `_InteractionEvent_` 时去掉秘密列」这一步。要确认的是原断言在基线上是否覆盖这一步。
     - 变体 V1：让 `Controller::serialize_interaction_payload_json` 不再把 schema 的秘密列名加进要去掉的键（`payload-channel.sh`）。夹具的交互没有声明载荷，这是建行载荷里 `secret_token` 经过的唯一一处去除。`git diff 85b5b54 ef32873 -- src/runtime/controller.mbt` 只动 `register_computation`，两边去除代码相同。
     - 结果：V1 在基线夹具的树（`1691678`）上，394 次建行之后 `_InteractionEvent_` 都存着明文秘密（`ie-probe.txt`），而原模糊测试照样通过；在 `ef32873` 的树上同样通过（`payload-channel.txt`）。
     - 结论：基线断言从来不观察这条通道，所以改写没有收窄断言覆盖的范围，不构成卡片。夹具的对账不查 `_InteractionEvent_` 里的秘密，是基线上就有的缺口，与上一段同属夹具在秘密这一维的覆盖问题，留给主 agent 决定是否登记。
4. **D-11 写「F-15 的三份清单在 M-04 第 3 步重新派生一次」，本步没有交这三份清单。**
   - 第 6 节 M-04 (3) 的步骤文字与上一版记录的完成条件都没有列这一项；第 (4) 步与并入第 (8) 步首步的第 (7) 步都写了重新派生。
   - 台账条目给了一份「定属主的位置」普查（`07-owner-sites.txt`，13 行）。它覆盖本步改动的位置，但不是 F-15 的三份清单。
   - 本步没有新增应入清单的行。本角色数了非内部 `.mbti` 中签名含 `&ComputationHandle` 的行：`85b5b54` 与 `ef32873` 上都是 21 行，去掉行号后只差本步两行签名多出的 `@kernel.Cap`（`f15-handle-lines.txt`）。
   - 归第 (4) 步，写进了下一步的完成条件。
   - D-11 的「第 3 步」与第 6 节 (3)(4) 的分工不一致。请主 agent 登记给下一次评审，与第 40 圈记录第 3 条同样处理。
5. **C2-65 的判断数，工作者计 6，本角色计 4。**
   - 本角色的 4：C2-65 两个，两个夹具各一个。依据是契约 3「留在加闸的入口」整单元计 1，以及「契约 3 C 类的判断数」第二条：筛选表逐字节相同、处置「留在测试支撑入口」的，整单元计 1。
   - 工作者把直写的三组各计 1。
   - 两者都在 20 之内，不影响步的大小。
6. **两个夹具的处置标签。** 工作者写「迁到交互派发（在原单元内）」，本角色写「补声明，留在原处，断言不变」。
   - 契约 3 C 类的三种处置按被删符号写，第四种按加闸符号写，都不逐字适用于 R4 点名的夹具单元。夹具的改法由 D-11 规定。
   - 两个单元原本就经派发驱动，「迁入的测试」就是它们自己，所以工作者的标签在实质上可以成立。
   - 本角色接受工作者的写法，不要求改 `test-changes.md`。
7. **工作者提出的张力：上下文属主校验经派发到达，没有专门的测试。**
   - 处置不受影响：C2-65 直写各组的处置按断言保护的写入入口语义定为「留在测试支撑入口」，这种处置不要求另指派发路径上的覆盖。
   - 但这个行为对应用经派发可达。M-04 第 (6) 步要把授权规则收为一处并交 D-19 P2 的逐请求种类红测试，这一覆盖归该步。主 agent 派发第 (6) 步时可以引这一条。
8. **工作者的门禁运行与本角色的运行对象不同。** 工作者在 `7186421` 上跑门禁，本角色在 `ef32873` 上全部复跑（两者只差一个测试文件）。工作者另跑的第 40 圈 `gates.sh`、`move_compare.py`、三条最近测试的逃逸证明（`06-escape-proof-nearest-tests.txt`），本角色没有运行。
9. **B (7) 上溯另报出两个不在人口文件里的公开函数。**
   - 两个函数是 `ManagedRuntime::close` 与 `Controller::build_source_map`。它们在 `85b5b54` 上就有，本步没有新增（`b7-85b5b54/summary.txt`）。按设计在 M-04 第 (8) 步首步重跑 B (7) 时处置。
   - 本步新增的只有 `AsyncComputationEngine::attach`，即设计允许的那一处临时铸造。
   - 工作者问 `attach` 要不要临时补人口行。本角色的判断是不必：第 (4) 步就去掉这处铸造，届时应为 0。
10. **C2-65 条件 (ii) 是按一种读法判成立的，提请下一次评审确认。**
    - 模块之内的路径（`agg_common.mbt:2927` → `protocol.mbt:562`）每次都执行被断言的键校验。但模块之内的调用方给的键都带 `__axiom_` 前缀，拒绝分支本身经这条路径不会被命中。
    - 本角色把「到达被断言行为」读作「到达这条校验」。理由：
      - 被断言的是校验本身；
      - 同一拒绝分支是三个未加闸公开方法的第一句，应用经它们仍能触发（「根因与范围」第 3 条）。
    - 若按「必须命中拒绝分支」读，(ii) 不成立，处置会落到「随写面删除」。但「随写面删除」的条件是断言保护的只是被删入口自身的接口形态，这里的行为对应用仍可达，与这一条件不合。
    - 所以本角色维持「留在加闸的入口」。这一读法请主 agent 登记给下一次评审。

## 根因与范围

本步修复的缺陷是 D-11 (ii)(iii)：计算的写属主取自应用 handle 的自报值，内核既不对照声明，也不持有这个值。台账条目写了：
- 层：runtime；
- 机制：`admission-policy`，同机制已有 4 条，按协议第 5 节合并时在 PR 描述里点出；
- 逃逸类别：B1 缺维度；
- 普查表与 red-first 证明。

本角色核对过 `fix-commit` 可解析、`issue: #23` 与本任务其余条目一致、按 P-13 不开 issue。下面是判据、范围与逐条结果；命令与原始输出索引在 `acceptor/02-checks.txt`。

**判据。** 上一版记录 A 路「下一步要达成的结果」第 1–5 条与「门禁」中「不得退化」各条，以及本文件开头列出的设计条目。

**逐条结果。**

1. **D-11 (i)。成立。**
   - `git diff 85b5b54 ef32873` 的 `.mbti` 差异只有两行签名。
   - 模块之外的攻击（`outsider41.py`）在两个目标上的结果：
     - A1 `ctrl.register_computation(handle)` 与 A2 `reg.register_handle(handle)` 在攻击者文件报 `[4014]`、`[4080]`，他处 0；
     - 对照 C1（`panic()` 占能力位）与 C2（注册工厂）编译通过；
     - 同一脚本在 `85b5b54` 上 A1、A2 编译通过（`outsider-registration*.txt`）。
   - 工作者另有 R3（导入 `internal/kernel` 被拒），与第 38 圈起的 `outsider_ts.py` 同理，本角色没有另跑。

2. **D-11 (ii)(iii)。成立。**
   - **红转绿。** 见上文「对上一圈预期的核对」第 2 条。五个失败位置：
     - `:165` 与 `:178` 是 `1 != 0`（常量假目标、随调用变化的目标各写入 1 行）；
     - `:247` 是共享数组被加长后属主变宽；
     - `:287` 是工厂加宽声明目标后被接受；
     - wbtest `:38` 是 `with_owner_scope` 的属主随调用方的值变化。
     - 对照（如实报告的 handle 写入 1 行）通过。
   - 从修复后的树直接跑只能得到 `compile-failure`，工作者在台账里写了复跑步骤，本角色按此在 `1691678` 的工作副本上复跑。
   - **修复的判别力。** 六个变体各被至少一个红测试抓到（`mutations-rerun.txt`）：
     - M1 对照恒通过；
     - M2 包装的 `target()` 再问工厂的 handle；
     - M3 `target()` 不复制；
     - M4a 工厂拿到调用方的值；
     - M5 自报值不复制；
     - M6 `with_owner_scope` 不复制。
     - M7、M8 未被抓到，见「不阻塞的记录」第 1、2 条。
   - **读码。**
     - `build_handle_from_binding` 在调用工厂前取 `target.owned_copy()` 与状态机 spec 的 `all_owned_properties()`；工厂收到另一份副本；读一次 `handle.target()` 后复制并对照；失败报 `RuntimeError::Unsupported`。
     - `resolve_schema_handles` 走这个带对照的函数。
     - 状态机的对照规则是同一记录、每列属于绑定属性或 spec 拥有的属性，即 D-11 (ii) 的「子集」。

3. **两个夹具与 C2-65（第二类）。成立。**
   - **C2-65。** 见上文「已核验并锁定保留的条目」。
     - 工作者分 4 组：加闸的 G 一组，直写的 D1、D2、D3 三组。本角色分 2 组：加闸一组，直写合为一组。处置逐组对应一致。
     - 工作者对条件 (ii) 补了一句读码限定：模块之内的调用方给的键都带 `__axiom_` 前缀，经这条路径时拒绝分支不会被命中。本角色读码核对属实（如 `agg_common.mbt:2980`、`transform.mbt:51`、`state_machine.mbt:44`）。
     - 本角色仍判 (ii) 成立，理由有二：
       - 被断言的行为是这条键校验本身，它是模块之内每次调用的第一句；设计复评 c36 认可的候选路径正是这一条。
       - 同一拒绝分支也是三个未加闸的公开方法的第一句：`lock_internal_state`、`atomic_compare_and_set_internal_state`、`atomic_increment_internal_state`（定义在 `protocol.mbt:543`、`:570`、`:592`，校验调用在 `:547`、`:577`、`:597`，本角色读过）。应用的回调经它们仍能触发这个拒绝。
   - **夹具一。**
     - 还原后与基线只差基线第 624 行之后的一行 `owned_properties`。补的三列正是 handle 写的三列。
     - 去掉这一行，`ExternalProcess` 的两个测试与 `v2_managed_effects_pg_concurrency_test` 在 `setup` 报 `RuntimeError::Unsupported`（F1、F1b）。
     - 工作者表中的行号与本角色一致。
   - **夹具二。**
     - 还原后有 13 个差异块，都落在 `apply_event`、新函数、`build_managed_effects_fuzz_schema`、`run_managed_effects_fuzz_seed` 的动作注册与驱动载荷处。预言机（基线 1161–2270）与 `reconcile_all`（2551–2936）里没有一块，工作者的取数与本角色的 `revdiff` 一致。
     - 变体结果：F2 去掉声明使两个测试失败；F3 让状态机的 `UpdateFuzzJobSla` 分支直接 `Skip`，两个测试也失败，说明搬进状态机的 SLA 写仍被对账覆盖；P1 确认库里的秘密与预言机一致。
     - 工作者的「探针 B」（让 Outbox 不脱敏）与本角色的 P1 互补，本角色没有复跑探针 B。
   - **反向比对。** 本角色用第 40 圈的 `rev_compare.py`，只改参照提交与划分表来源（取 `85b5b54` 上的 `test-changes.md`，避免读本步的改动）。结果：自 `e225a67` 起相同 137、不同 5、新增 6。`85b5b54..ef32873` 改动的 24 个测试文件中：
     - 20 个只加能力实参，还原后与基线相同；
     - 2 个是夹具；
     - 2 个是新增文件。
     - 与工作者的 `rev-compare-ef32873.txt` 计数相同。脚本把夹具的 14 块报为「范围外」，原因是夹具单元不在 C2 行里，工作者已逐块对应到单元。
   - R-07 第一个分支：13 处根包调用都只缩进 2 格，不在回调体里（工作者的检索；设计第 481 行同一结论）。

4. **B (7)。成立。**
   - 用第 (2a0) 步的 `trace.sh` 上溯，`ef32873` 与 `85b5b54` 两次的结果：
     - 铸造点 359 对 358，原始检索与表相等；
     - 唯一新增的铸造点与新增的公开函数都是 `AsyncComputationEngine::attach`（`engine.mbt:85`，函数在 `:75`）；
     - `@kernel.Cap` 参数声明 65 → 67，其他形态 0。
   - 设计说「B (7) 在第 (3) 步只报出 `attach` 这 1 处」。本角色按「本步新增」理解，因为另两处不在人口文件里的函数在 `85b5b54` 上就有（「不阻塞的记录」第 9 条）。

5. **新写的测试。成立。** 两个新文件只用公开入口与私有的 `with_owner_scope`，不播种数据，没有 `test_writer`、`create_fact` 或 `TestCap`。测试总数没有减少，无需登记。

6. **工作者的提案与记录。** 在 `4cc1472` 之后读。
   - 取数与本角色一致的有：`.mbti`、`m04-initial.sh`、红转绿、反向比对计数、B (7) 的比较、CI 计数。
   - 提案第 4 节的四条观察都已在上文回应：
     - `attach` 的人口行，见「不阻塞的记录」第 9 条；
     - 86 与 85 的差数：第 86 处是产品代码里的 `attach`，本角色认可；
     - 夹具二多改的驱动载荷，见第 3 条；
     - 同机制已有 4 条，见本节开头。
   - 提请判定的 C2-65 张力，见「不阻塞的记录」第 7 条与本节第 3 条。
   - 工作者条目中的提交时刻与 `git log` 一致。

7. **「不得退化」。成立。**
   - `ci.sh` 退出码 0。
   - `moon info && moon fmt` 之后工作树无差异（`gates38-on-ef32873.txt` 第 141 行 `moon-exit=0`，其后 `git status` 无输出；`ci.sh` 第 1、2 段也通过）。
   - 第 38 圈 `gates.sh` 在 `ef32873` 上：测试支撑边界一节与第 40 圈 `gates38-on-d9076f6.txt` 比，只差暂存路径；其后各节只多本步的两行签名与随之变化的计数（`@kernel.Cap` 行 65 → 67、`Self, @kernel.Cap,` 54 → 56、新增 pub 行 89 → 91），以及被改测试文件的清单。
   - `outsider_ts.py` 两个目标 4/4。
   - G1 的九个符号：`85b5b54` 上已不存在（第 40 圈），`85b5b54..ef32873` 的 `.mbti` 差异恰为两行签名，所以仍不存在。
   - `body_cmp.py aefaae5 ef32873` 末行「methods differing or unknown: 1」，唯一差异仍是 `delete_relation` 块尾一个空行。
   - 五种泄漏形态 0；`07-ungated-storage-symbols.sh` 为 0。
   - `evidence/cycle-34/outsider.py`（只改工作目录的副本）两个目标 13 例失败 0。
   - `06-new-pub-lines.sh ef32873` 缺失 0。
   - `population.md`、`population-additions.md`、`README.mbt.md` 本步未改。

**没有重跑的：**
- `regen.sh` 与派生链：本步不改 `population.md`；
- 工作者的 `fuzz_secret_probes.py` 探针 B、三条最近测试的逃逸证明、第 40 圈 `gates.sh`。

`ci.sh` 已运行全部测试。

## 下一步要达成的结果

**A 路（改 `src/`）：M-04 第 (4) 步（D-12）。**
- 依据：设计第 6 节 M-04 (4) 与 D-12、F-15；契约 1 A 类第 (6) 段；契约 1 B (5)「D-12 新增的四个符号」。
- 这是第 7 节两路排程中改 `src/` 一路的下一步。可与 B 路的 M-04 第 (2a)(2b) 步配对（「派发的补充」(2) 的组合「M-04 第 (2a)(2b) 步各批 ∥ M-05 第 (1b)(5) 步、M-04 第 (3)(4) 步」），配对与先后由主 agent 定。
- 模型：Opus 5.5 high。

要成立的不变量与完成条件：
1. **先交红测试，再修。** 红测试是契约 1 A 类第 (6) 段的两条：
   - 自选目标的异步定义经引擎挂接后 `setup` 报错、目标实体 0 行，上下文写与 `SyncEntityRecords` 两种写法各一条；
   - 未挂接的引擎以同名定义应用任务结果时报错、目标实体 0 行。

   `escape-proof.sh` 给出 `red [test-failure]` 转 `green`，台账在 `docs/escaped-defects/` 有条目或更新。本步若与第 (3) 步一样有测试文件同时改签名，红证明在只含红测试的提交上运行。

   按声明注册的 handle「与工厂一路同样钉住」，所以红测试或其正对照里要断言调度器读到的 `id()` 是注册时读到的值（补「不阻塞的记录」第 1 条）。
2. **去掉 `attach` 的临时铸造。** 异步引擎改经 `Controller::register_declared_computation`，`handle_async_return` 在应用结果前再对照一次 schema。B (7) 的上溯在步提交上不再报出 `AsyncComputationEngine::attach`，铸造点回到 358 或更少，每处减少可指认。
3. **重新派生 F-15 的三份清单。** 输出存本步证据目录，新出现的行按 D-11 的口径处置。这一项也补上 D-11 写在第 3 步、本步没有交的那次重新派生（「不阻塞的记录」第 4 条）。
4. **四个新符号进 `population-additions.md`。** 即 `register_declared_computation`、`register_declared_handle`、`schema_declares_async_computation_on`、`ComputationTarget::owned_copy`，契约 1 B (5) 的口径；`06-new-pub-lines.sh` 缺失 0。
5. **受波及的既有异步测试。** 若有，按契约 3 处置（设计 R-07 预计 D-12 不波及）；新写的测试经 `TestWriter` 播种。

**下一圈的预期**（二元可判）：
1. 第 (6) 段两条（三个测试）在修复前的提交上是 `red [test-failure]`，在步提交上是 `green`，台账有条目或更新。
2. B (7) 上溯命令在步提交上的「不在人口文件里的公开函数」中没有 `AsyncComputationEngine::attach`。只剩 `ManagedRuntime::close` 与 `Controller::build_source_map` 两个，或更少。
3. `ci.sh` 退出码 0，测试数在 82 / 849 / 816 上只增不减，或每处减少都有登记；`06-new-pub-lines.sh` 缺失 0。

**预计投入。**
- 工作者 50–100 分钟：入口与对照、三条红测试、引擎改接、F-15 清单重新派生、人口文件四行。先例是第 (3) 步，按提交时刻约 44 分钟，另含一次顾问之后的夹具修正。
- 验收者 40–60 分钟：完整门禁、`escape-proof.sh` 复跑、变体、B (7) 上溯、F-15 清单的抽核。

## 门禁

- **不得退化**（M-04、M-05 各步的提交上）：
  - `bash scripts/ci.sh` 退出码 0，测试数 82 / 849 / 816 只增不减，减少的须逐个登记；
  - `moon info && moon fmt` 之后工作树无差异；
  - 测试支撑边界：`evidence/cycle-38/lane-a/gates.sh <步提交> <暂存目录>` 的 (i)(iii) 与本圈 `acceptor/gates38-on-ef32873.txt` 除暂存路径外相同，(ii)(iv) 除 `.mbti` 行号外相同；`python3 -B evidence/cycle-38/lane-a/acceptor/outsider_ts.py <仓库> <步提交> native|js <工作目录>` 两个目标 4/4；
  - 非内部 `.mbti` 中不再出现 `Controller` 的七个直写方法与 `ManagedRuntime` 的两个转发；
  - `python3 -I evidence/cycle-40/lane-a/acceptor/body_cmp.py <仓库> aefaae5 <步提交>`：基准输出的末行是「methods differing or unknown: 1」，唯一差异是 `delete_relation` 块尾一个空行（本圈 `acceptor/body-cmp.txt`）；此外报出的差异须逐条说明；
  - `@kernel.Cap` 的五种泄漏形态为 0，`evidence/cycle-25/gate/07-ungated-storage-symbols.sh` 为 0，`evidence/cycle-34/outsider.py` 两个目标 13 例失败 0；
  - `Controller::register_computation` 与 `ComputationRegistry::register_handle` 带 `@kernel.Cap`；本圈 `acceptor/outsider41.py` 的 A1、A2 在模块之外照旧编译失败；
  - D-11 (ii)(iii) 的六个测试（`src/runtime/computation_owner_pinning_test.mbt`、`computation_owner_scope_wbtest.mbt`）照旧通过；
  - `06-new-pub-lines.sh` 缺失 0；`population.md` 只经生成器改写；
  - 锁定的划分（C1-001–C1-273、C2-01–C2-66）、筛选表、C2-01–C2-06 与 C2-65 的处置不改；
  - README 只经交互派发写入，不出现 `@test_support`、`TestCap`、`@kernel.Cap`。
- **当前应红：**
  - 契约 1 A 类第 (6) 段的两条在 `ef32873` 上应当攻击成功。本圈没有运行，依据是设计 F-15 的实测与 `engine.mbt` 的 `attach` 仍以铸造的能力注册定义自带的目标。
  - B (7) 上溯报出 `AsyncComputationEngine::attach`（本圈 `acceptor/b7-ef32873/summary.txt`）。
  - `m04-initial.sh` 报 `ungated 1`（TR-158，按 D-11 (iv) 在 M-04 第 (6) 步处置）。
- **完成应绿：**
  - M-04 第 (4) 步：上面「下一圈的预期」三条；
  - M-04 第 (5)(6) 步与第 (8) 步起各步：照设计第 6 节 M-04。
