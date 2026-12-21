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
