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
    - 之后的提交只改 `proposal.md` 与本条。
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
  - 最后一个提交的时刻见 `git log`。
- **偏离某项做法**：
  1. 夹具二（`FuzzJob`）不只补声明：三个别的写者（三个创建动作与 `UpdateFuzzJobSla` 的动作）改由同一次派发里的状态机 handle 写入，断言与判定器未改。理由与逐项等价说明在 `test-changes.md`。
  2. B (7) 报出 `AsyncComputationEngine::attach` 不在人口文件里；本步没有补人口行（第 (4) 步去掉这处铸造），列在提案的观察里。
  3. 逃逸证明需要「修复前的检出加只含红测试的测试文件」：本路的工作区已含修复，所以在暂存目录用 `git worktree add --detach … 1691678` 建临时检出运行，用完即删。
  4. 模块之外的「直接注册」攻击写了新的一次性脚本 `outsider_registration.py`（运行助手照抄 `evidence/cycle-34/outsider.py`），因为既有的 13 例里没有这两个符号。
- **证据位置**：`docs/write-surface-closure/evidence/cycle-41/lane-a/`，索引是 `proposal.md` 第 1 节的表。
- **进度量**：`ungated-plumbing` 3 → 1。
- **向主 agent 的提问**：无。
- **本轮用量**：无（执行环境未向工作者报告）。
