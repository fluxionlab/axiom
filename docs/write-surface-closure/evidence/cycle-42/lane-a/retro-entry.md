## 第 42 圈 A 路 · 工作者 · 2026-12-22 · M-04 第 (4) 步

- **模型与强度**：Claude Opus 5.5（新起）。
- **结论**：交验收。
  - 交付内容：
    - D-12：异步引擎的 `attach` 去掉临时铸造，改经新的 `Controller::register_declared_computation`；解析 handle 时按 schema 的异步绑定对照并钉住 `target()` 与 `id()`；引擎在 `register` 时复制定义的目标；`handle_async_return` 在应用结果之前再对照一次；
    - 先交红测试（`c3b0d89`，契约 1 A 类第 (6) 段的三个测试），再修（`1b09462`）；另有引擎副本的正对照与两路 `id()` 钉住的测试；
    - 台账条目 `docs/escaped-defects/2026-12-22-async-definition-target-not-checked-against-schema.md`（`tier: full`，`closed`）；
    - F-15 的三份清单在两个提交上重新派生，新行逐条处置；四个新符号进 `population-additions.md`（HX-140–HX-143）；
    - 门禁、上溯、变体、模块之外的攻击与 CI 的证据。
  - 提交：红测试 `c3b0d89`；步提交 `1b09462`；台账与证据 `e364c6b`；提案初稿 `d2ccdf5`；顾问意见后补的测试 `4f36b1c`（只改一个测试文件）；最后一个提交是变体重跑、清单 E 节、`4f36b1c` 上的 `ci.sh` 与文档修正。
  - 提案在本目录 `proposal.md`。M-04 保持 `开放`。
- **对上一轮预期的核对**（`c8edb4e` 上验收记录 A 路「下一圈的预期」）。下面是工作者一侧的事实，由本路验收者判定：
  1. 三个红测试在 `c8edb4e` 上 `red [test-failure]`，在 `1b09462` 上 `green`，native 与 js 各一次（`01-red-*.txt`、`04-green-*.txt`）；台账有条目。
  2. B (7) 上溯在 `1b09462` 上不再报出 `AsyncComputationEngine::attach`，只剩 `ManagedRuntime::close`、`Controller::build_source_map`（`b7/1b09462/run.txt`）。
  3. `ci.sh` 退出码 0：`1b09462` 上 82 / 856 / 823，`4f36b1c` 上 82 / 857 / 824，只增不减（`ci.txt`）；`06-new-pub-lines.sh` 缺失 0（`03-new-pub-lines.txt`）。
- **实际投入**：派发提交 `c8edb4e` 01:25:07；红测试 `c3b0d89` 01:29:07；步提交 `1b09462` 01:32:08；台账与证据 `e364c6b` 01:41:29；其后的提交时刻见 `git log`。
- **偏离某项做法**：
  1. 红证明直接从工作区运行，没有像第 (3) 步那样另建只含红测试的检出。工作区当时处于 `c3b0d89`；修复提交没有改该包别的测试文件，从步提交的树运行同一命令也得到 `red [test-failure]`（`01-red-native-from-step-tree.txt`）。最近测试的逃逸证明在 `c3b0d89` 的临时检出上运行，因为 runtime 包的新测试用到本步的新符号。
  2. `id()` 的钉住测试用到新入口，不能作红测试；判别力由变体 M3、M4 证明。
  3. 模块之外的第 (6) 段攻击写了一次性脚本 `outsider_async.py`，测试代码取自设计期证据（`evidence/d2/review-d2/async-engine-self-chosen-target.txt`、`evidence/d3/outsider-src/`），多一段经新入口的攻击与对照。
  4. HX-140–HX-143 的归类栏写「未归类」，依据栏写事实与裁定步。按契约 1 B (5)「D-12 新增的四个符号」，它们在 M-04 第 (8) 步裁定，本步不归类。写法同 HX-131。
- **顾问（调用一次，在提案初稿提交 `d2ccdf5` 之后）**。意见四条，处理如下：
  1. 按声明注册一路在钉住时的 `owned_copy` 没有测试，变体集合也漏了它。这个入口公开、不带能力参数，模块之外的 handle 可以自报一个自己持有的属性数组，通过对照后再加长。处理：在 `computation_handle_id_pinning_test.mbt` 补第四个块（`4f36b1c`），加变体 M7，在 `4f36b1c` 上重跑全部变体，M7 被新测试抓到（`05-mutations.txt`）；`test-changes.md` 那一行、台账的变体数、提案的变体表随之更新；`fix-commit` 保持 `1b09462`。
  2. `registered_handles()` 读者的说法引的是设计期切片，不是 `1b09462`。处理：`f15_lists.sh` 加 E 节，两个提交重跑；四个读者都不运行 handle、不定属主，调度器只经 `resolve_schema_handles` 取 handle（`02-f15-dispositions.md` 第五节）；HX-141 的依据与提案改引 E 节。只是引用修正，不是未对照的路。
  3. `schema_declares_async_computation_on` 只看 `resolved_bindings()`，可能误拒内联声明的异步计算。查证：`Schema::compile` 把内联计算展开成绑定，`Schema::new` 委托给它，`Schema` 包外不能构造，不会误拒。写进提案的观察。
  4. `id()` 测试观察的是 `Controller::resolved_handles()`，要引出调度器构造调用同一个解析函数的行：已写进提案（`controller.mbt:1517`、`:1845`–`:1846`）。本条加顾问一节，即本节；提案的提交列表已改写。
- **证据位置**：`docs/write-surface-closure/evidence/cycle-42/lane-a/`，索引是 `proposal.md` 第 1 节的表。
- **进度量**：`ungated-plumbing` 1 → 1。本步关闭的是 D-12 的路，不在这个量的成员里。
- **向主 agent 的提问**：无。
- **本轮用量**：无（执行环境未向工作者报告）。

## 第 42 圈 A 路 · 验收者 · 2026-12-22 · M-04 第 (4) 步

- **模型与强度**：Claude Opus 5.5 high（新起）。
- **结论**：接受。
  - 结论写在 `acceptance.md`，阻塞卡片 0。M-04 保持 `开放`。
  - `next-step` 的 A 路指向 M-04 第 (5) 步（D-13），开始条件是 B 路第 (2b) 步被接受。
  - B6 对照量：本路本步首验接受 1/1，阻塞卡片 0。
- **对上一轮预期的核对**（`c8edb4e` 上验收记录 A 路「下一圈的预期」），三条都命中：
  1. 本角色复跑 `escape-proof.sh`：在 `c3b0d89` 的工作副本上对 `c8edb4e` 是 `red [test-failure]`（66 测 3 败），在 `4f36b1c` 上是 `green`，native 与 js 各一次；台账有条目。
  2. B (7) 上溯在 `4f36b1c` 上不再报出 `AsyncComputationEngine::attach`，只剩 `ManagedRuntime::close`、`Controller::build_source_map`；铸造点 359 → 358。
  3. `ci.sh` 退出码 0，82 / 857 / 824；`06-new-pub-lines.sh` 缺失 0。
- **偏离某项做法**：
  1. 本步不是裁定步，读入步骤照契约 1 C 类执行，但 `P^` 上已有提案。所以本角色在独立判断提交之前，不打开 `P^` 上工作者文件的内容，只看过文件名与 `--stat` 的行数。读序写在 `acceptance.md`。
  2. 独立判断之前已经读了本步的源码与测试差异。它们是核验对象，不是工作者的理由。
  3. `evidence/cycle-34/outsider.py` 的工作目录写死在另一角色的暂存子目录，本角色运行只改这一路径的副本。
  4. 工作者另跑的三条最近测试的逃逸证明、第 40 圈 `gates.sh` 与 `outsider_async.py` 没有复跑。本角色另写了 `outsider42.py`，覆盖同样四段攻击加两个对照。原因写在 `acceptance.md`。
- **证据位置**：`docs/write-surface-closure/evidence/cycle-42/lane-a/acceptor/`，索引是 `01-independent-judgment.md`。它与当时的全部输出一起单独提交为 `67e734f`，早于读提案。
- **顾问（调用一次，在验收初稿提交 `a459362` 之后）**。意见六条，处理如下：
  1. `handles` 与 `needs_declaration` 两个平行数组可能有只写其一的第三处。补查：只有三处写入，都成对；注册表没有别处构造或复制，`registered_handles()` 返回副本。写进 `acceptance.md`「根因与范围」第 1 条。不阻塞。
  2. 引擎可以只作为异步钩子登记，F-15 的属主检索看不到只用目标选作用域列的写。补查：五个钩子方法都只写任务表；以定义目标为属主的写只有 `handle_async_return`，已对照。任务表名不与绑定对照，D-12 已划给人口逐行归类。写进「不阻塞的记录」第 8 条。不阻塞。
  3. 钉住是每次解析一次，不是注册后一次。读码确认，写进第 9 条，记给 HX-140、HX-141 的裁定。
  4. 读序要补两次 `--stat`，第 1 条记录的出处要改为「结构条件」。已改 `acceptance.md`，`01` 文件不动。
  5. 缺陷协议只核了第 5 节。补读第 4、6 节与「Done 标准」，写进第 10 条，认为合规；「层」写了两个包，留作记录。
  6. 本条加顾问一节，即本节。补查的命令与输出在 `acceptor/03-post-advisor-checks.txt`。
- **实际投入**：墙钟 2026-12-22 约 01:57（干净克隆建于 01:58）到最后一次提交。主要的机器时间有：
  - `ci.sh` 一次，约 3 分钟；
  - `escape-proof.sh` 红、绿与「最终测试对派发提交」各两个目标；
  - 变体一轮 9 次（含不改的一次）；
  - B (7) 上溯两次；
  - `outsider42.py` 两个提交 × 两个目标；
  - 第 38 圈 `gates.sh` 一次；
  - `outsider_ts.py`、`outsider41.py`、`outsider.py` 各两个目标。
- **本轮用量**：无（执行环境未向验收者报告）。
- **下一步**：M-04 第 (5) 步（D-13），完成条件与三条预期写在 `acceptance.md`「下一步要达成的结果」。
- **缺陷分类**（`缺陷 | 规则出处 | 机制·模块 | 漏掉的条件 | 卡号及结论 | 证据或修复提交`）：
  - 异步计算的目标取自应用的定义，不与 schema 对照 | 设计 D-12、F-15；契约 1 A 类第 (6) 段 | admission-policy · async_computations | 目标的来源：定义的目标没有声明；未挂接的引擎应用别的引擎的任务；目标数组与应用共享 | 无卡；台账 `2026-12-22-async-definition-target-not-checked-against-schema.md`，closed，本步修复，验收者复核接受 | `1b09462`；`acceptor/escape-red-*.txt`、`escape-green-*.txt`、`mutations-native.txt`、`outsider42-*.txt`
  - 关闭：`PinnedHandle::id()` 的钉住没有测试抓到（第 41 圈不阻塞的记录第 1 条） | 设计 D-11 (ii)、D-12「与工厂一路同样钉住」 | admission-policy · runtime | 红测试清单不含 `id()` | 无卡；本步的两个 `id()` 测试抓到变体 N4（工作者 M3），关闭 | `1b09462`；`acceptor/mutations-native.txt`
