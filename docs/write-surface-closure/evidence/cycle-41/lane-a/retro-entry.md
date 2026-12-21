## 第 41 圈 A 路 · 工作者 · 2026-12-22 · M-04 第 (3) 步

- **模型与强度**：Claude Opus 5.5（新起；中途上下文压缩一次，压缩后接着做）。
- **结论**：交验收。
  - 交付内容：
    - D-11 (i)：`Controller::register_computation`、`ComputationRegistry::register_handle` 加 `@kernel.Cap`；测试里 85 处调用加能力实参；引擎 `attach` 一处临时铸造；
    - D-11 (ii)(iii)：先交红测试（`1691678`），再修：`build_handle_from_binding` 取定声明、对照、钉住（`PinnedHandle`），`ComputationContext::new` 与 `with_owner_scope` 保存属主副本；
    - 台账条目 `docs/escaped-defects/2026-12-22-computation-owner-from-handle-self-report.md`（`tier: full`，`closed`）；
    - 两个 F-10 夹具改为如实声明，`test-changes.md` 写出 C2-65 与两个夹具的第二类处置（判断数 6）；
    - 门禁、上溯、反向比对、模块之外的注册攻击与 CI 的证据。
  - 提交：
    - 红测试 `1691678`；
    - 步提交 `7186421`；
    - 台账、`test-changes.md` 与证据 `2561ba4`；
    - 提案与本条初稿 `e53625d`；
    - 顾问之后夹具二的修正 `ef32873`（只改一个测试文件）；
    - 最后一个提交是文档、证据、提案与本条的修正。
  - 提案在本目录 `proposal.md`。
  - M-04 保持 `开放`。
- **对上一轮预期的核对**（`85b5b54` 上验收记录 A 路「下一圈的预期」）。下面是工作者一侧的事实，由本路验收者判定：
  1. `m04-initial.sh` 在 `7186421` 上报 `ungated 1`，只剩 TR-158；SC-026、SC-031 `gated`（`05-progress-and-body-cmp.txt`）。
  2. 红测试在 `85b5b54` 上 `red [test-failure]`、在 `7186421` 上 `green`，native 与 js 各一次（`01-red-*.txt`、`03-green-*.txt`）；台账有条目。
  3. `ci.sh` 退出码 0，测试数 82 / 849 / 816，相对 82 / 843 / 810 只增加（`ci.txt`）。
- **实际投入**：按提交时刻：
  - 派发提交 `85b5b54` 00:07:54；
  - 红测试提交 `1691678` 00:13:59；
  - 步提交 `7186421` 00:22:52；
  - 台账与证据提交 `2561ba4` 00:35:24；
  - 提案初稿 `e53625d`、夹具二修正 `ef32873` 与最后一个提交的时刻见 `git log`。
- **偏离某项做法**：
  1. 夹具二（`FuzzJob`）不只补声明：三个别的写者（三个创建动作与 `UpdateFuzzJobSla` 的动作）改由同一次派发里的状态机 handle 写入；驱动的创建载荷改带 `secret_tag`（`ef32873`）。断言与判定器未改。理由与逐项等价说明在 `test-changes.md`。
  2. B (7) 报出 `AsyncComputationEngine::attach` 不在人口文件里；本步没有补人口行（第 (4) 步去掉这处铸造），列在提案的观察里。
  3. 逃逸证明需要「修复前的检出加只含红测试的测试文件」：本路的工作区已含修复，所以在暂存目录用 `git worktree add --detach … 1691678` 建临时检出运行，用完即删。
  4. 模块之外的「直接注册」攻击写了新的一次性脚本 `outsider_registration.py`（运行助手照抄 `evidence/cycle-34/outsider.py`），因为既有的 13 例里没有这两个符号。
  5. 反向比对先用了第 39 圈的脚本（多报 README 的 37 块），之后改用第 40 圈的副本重跑。两份输出都留在本目录。
- **顾问（调用一次，在提案初稿提交 `e53625d` 之后）**。意见五条，处理如下：
  1. 夹具二的 `secret_token` 没有被任何检查覆盖，要求在 `85b5b54` 与修改后的夹具上实测行值，并确认 `@secret` 脱敏仍被走到。
     - 实测：`7186421` 上新建行的 `secret_token` 是空串，是本路改写夹具时引入的。
     - 处理：按基线 `RetryFuzzJob` 的做法修正（`ef32873`），再测行值与脱敏，都与基线一致（`08-fuzz-secret-probes.txt`）。断言与判定器未改。
     - 顾问说过行值不一致就走 R-07（提请复评）。本路判断这里的不一致是改写引入的缺陷，不是夹具在不削弱断言的前提下没法如实改写，所以修正后交验收者判，没有向主 agent 发消息。
     - 修正后重跑了 CI 与反向比对。门禁、上溯与攻击没有重跑，因为 `ef32873` 只改一个测试文件。
  2. 反向比对两个非零计数没有交代，并且用了关键词检索充当断言未改的证明。已改为第 40 圈副本的输出，并用差异块位置说明（提案第 2 节第 3 条、`test-changes.md`）。
  3. C2-65 的 D2、D3 理由循环。已按各组断言保护的东西重写。补了派发路径覆盖的检索与结论（无），把张力列为提案里请验收者判定的问题。
  4. 红证明从修复后的树不能复现（得到 `compile-failure`）。已在台账条目与提案里写明复跑步骤。
  5. 本条加顾问一节，即本节。
- **证据位置**：`docs/write-surface-closure/evidence/cycle-41/lane-a/`，索引是 `proposal.md` 第 1 节的表。
- **进度量**：`ungated-plumbing` 3 → 1。
- **向主 agent 的提问**：无。
- **本轮用量**：无（执行环境未向工作者报告）。

## 第 41 圈 A 路 · 验收者 · 2026-12-22 · M-04 第 (3) 步

- **模型与强度**：Claude Opus 5.5 high（新起；中途上下文压缩一次，压缩后接着做）。
- **结论**：接受。
  - 结论写在 `acceptance.md`，阻塞卡片 0。M-04 保持 `开放`；`next-step` 的 A 路指向 M-04 第 (4) 步（D-12）。
  - B6 对照量：本路本步首验接受 1/1，阻塞卡片 0。
- **对上一轮预期的核对**（`85b5b54` 上验收记录 A 路「下一圈的预期」），三条都命中：
  1. `m04-initial.sh` 在 `ef32873` 上报 `ungated 1`，只剩 TR-158。
  2. 本角色复跑 `escape-proof.sh`：在 `1691678` 的工作副本上对 `85b5b54` 是 `red [test-failure]`，在 `ef32873` 上是 `green`，native 与 js 各一次；台账有条目。
  3. `ci.sh` 退出码 0，82 / 849 / 816。
- **偏离某项做法**：
  1. 独立裁定之前已经读了本步的源码与测试差异。它们是核验对象，不是工作者的处置理由。另外看过提交标题与文件名。都写在 `acceptance.md` 的读序里。
  2. 反向比对用第 40 圈 `rev_compare.py` 的副本，只改参照提交与划分表来源（取 `85b5b54` 上的 `test-changes.md`），目的是不读本步对它的改动。
  3. `evidence/cycle-34/outsider.py` 的工作目录写死在另一角色的暂存子目录，本角色运行只改这一路径的副本。
  4. 工作者另跑的第 40 圈 `gates.sh`、三条最近测试的逃逸证明与探针 B 没有复跑，原因写在 `acceptance.md`。
- **证据位置**：`docs/write-surface-closure/evidence/cycle-41/lane-a/acceptor/`，索引是 `02-checks.txt`。独立裁定 `01-independent-adjudication.md` 与当时的输出一起单独提交为 `4cc1472`，早于读提案。
- **顾问（调用一次，在验收初稿提交 `7bbe393` 之后）**。意见四条，处理如下：
  1. 要求核实夹具二的改写有没有收窄交互载荷通道上的断言覆盖。基线的建行载荷带秘密本身，改写后只带标签。
     - 补跑变体 V1（存交互载荷时不去掉秘密列名的键）：基线夹具上 394 次建行后 `_InteractionEvent_` 都含明文秘密，原测试照样通过；`ef32873` 上同样通过（`acceptor/payload-channel.txt`、`ie-probe.txt`）。
     - 结论：基线断言本就看不见这条通道，没有收窄，不出卡。写进 `acceptance.md`「不阻塞的记录」第 3 条。
  2. F-15 清单延到第 (4) 步，要有命令支撑。补了 `&ComputationHandle` 行数对比（`f15-handle-lines.txt`），并请主 agent 把 D-11 与第 6 节的不一致登记给下一次评审。
  3. C2-65 条件 (ii) 的读法单列为「不阻塞的记录」第 10 条，提请评审确认。
  4. 证据细节：卫生检查改引 `moon-exit=0` 一行；G1 符号的结论改为依据 `.mbti` 差异；`02-checks.txt` 加 J、K 两节；本节即顾问一节。
- **实际投入**：墙钟 2026-12-22 00:53（任务分支派发提交 `58191c3` 00:53:33）到 01:25 前后最后一次提交。主要的机器时间有：`ci.sh` 一次 154 秒；`escape-proof.sh` 红绿各两次；变体两轮（第二轮由提交的 `mutations.sh` 复跑全部）；第 38 圈 `gates.sh` 一次；`outsider_ts.py`、`outsider.py`、`outsider41.py` 各两个目标；B (7) 上溯两次。
- **本轮用量**：无（执行环境未向验收者报告）。
- **下一步**：M-04 第 (4) 步（D-12），完成条件与三条预期写在 `acceptance.md`「下一步要达成的结果」。
- **缺陷分类**（`缺陷 | 规则出处 | 机制·模块 | 漏掉的条件 | 卡号及结论 | 证据或修复提交`）：
  - 计算的写属主取自应用 handle 的自报值 | 设计 D-11 (ii)(iii)、F-10；契约 1 A 类第 (5) 段 | admission-policy · runtime | 属主的来源：自报值与声明不符、随调用变化、与应用共享可变数组、工厂改动收到的声明 | 无卡；台账 `2026-12-22-computation-owner-from-handle-self-report.md`，closed，本步修复，验收者复核接受 | `7186421`；`acceptor/escape-red.txt`、`escape-green.txt`、`mutations-rerun.txt`
  - 夹具二改写使 `@secret` 明文泄漏检查落空（步内引入、步内修正） | 契约 3 C 类（原断言在保留入口下仍被断言）、设计 R-07 | 夹具改写 · async_computations 测试 | 交互事件保存的载荷去掉 `@secret` 列，状态机读不到秘密；对账只在 Outbox 与定时器载荷里找明文，库里没有秘密时检查必然通过 | 无卡；工作者在顾问之后自行修正，验收者以探针 P1 与 P1-neg 确认，接受 | `ef32873`；`acceptor/probe-fuzz-secret.txt`
  - 测试覆盖缺口：`PinnedHandle::id()` 的钉住与 `ComputationContext::new` 的属主复制都没有测试抓到 | 设计 D-11 (ii)(iii) | admission-policy · runtime | 红测试清单只列 `target()` 的四种来源与 `with_owner_scope` | 无卡；不阻塞，`id()` 写进第 (4) 步的不变量，`new` 由能力闸覆盖 | `acceptor/mutations-rerun.txt`（M7、M8）
