# F-15 的三份清单：`M4`（`39cf46a`）与第 (4) 步 `1b09462` 的差别及处置

命令：`bash docs/write-surface-closure/evidence/cycle-42/lane-a/f15_lists.sh <rev>`；输出 `f15-lists-39cf46a.txt`，前一份在 `evidence/cycle-42/lane-a/02-f15-lists-1b09462.txt`。`5f3fc84` 上的输出 `f15-lists-5f3fc84.txt` 与 `39cf46a` 的只差行号。

| 节 | 差别 | 处置 |
|---|---|---|
| A2 `resolve_schema_handles` 的 `push` | 仍是三处；直接注册的一处原来推 handle 本身，现在与另两处一样推 `PinnedHandle` | 三个来源的 handle 都钉住目标与 id。直接注册的入口照旧带 `@kernel.Cap`（A3 节，仍只有 `Controller::register_computation` 一个转交点） |
| A5 `attach` | 登记的异步钩子由引擎自己改为 `ControllerBoundHook`，绑定所属的控制器 | 不增加 handle 来源；登记 handle 仍经按声明注册的入口（A4 节不变） |
| B 铸造点 | 358 → 368；按文件的增减见清单 B1 节 | 每一处由 `b7/` 的上溯查到公开函数，见 `b7/summary.txt`；没有一处在两份人口文件之外 |
| C 定属主的位置 | 14 → 16；类型由目标改为 `ComputationOwner`（id 与目标）。新增两处在 `src/computations/scoped_sequence.mbt` | 新增两处在 TR-071、TR-072 的函数体里，属主取自 `ComputationOwner::of_sequence`，schema 没有完全相同的声明就没有属主；随这两行裁定，不另成行（契约 1 B (5) 只补公开符号）。其余 14 处一一对应 SC-006 至 SC-017，属主的来源照旧是 `resolve_schema_handles` 的结果或经核对的异步定义 |
| D 签名含 `&ComputationHandle` 的 `.mbti` 行 | 29 → 30，多 `ComputationOwner::of_handle` | 已补行（HX-167）。它只读 handle 的 id 与目标，得到的值交给带 `@kernel.Cap` 的入口才有作用 |

## `4219524` 与 `a71651b` 的差别

`f15-lists-4219524.txt` 与 `f15-lists-a71651b.txt` 遮去提交号与行号之后逐节比较，差别只有下面两处；A1 至 A4、C、D 与 handle 的读取处都相同。

| 节 | 差别 | 处置 |
|---|---|---|
| A5 `attach` | 三个框架引擎的 `attach` 登记的钩子由 `self` 改为 `bound`，即引擎按所挂控制器得出的那一个（N-148 的修复，`2725e66`） | 不增加 handle 来源；三处都不登记 handle |
| B 铸造点 | 368 → 380；按文件的清单少 `src/runtime/business_transaction.mbt` | 各处直接遍历钩子调用 `before_commit` 的代码改为调用带能力参数的 `Controller::notify_before_commit_in_tx`，多 16 处（`286972c`）；事务作用域的直接写方法删除，少 4 处（M-06 第 (5) 步，`8adf0d1`）。每一处由 `b7/` 的上溯查到公开函数，没有一处在两份人口文件之外 |

## D-19 的写声明清单

由 `p1/p1.txt` 最后一节（全部入口）得出：停在授权规则上的声明 32 个（GUARDED），按事实排除的 23 个（EXCLUDED），无闸的 0 个。排除表沿用第 53 圈的；沿用条件逐条核对在 `p1/exclusion-carry.txt`：23 个声明的正文在写下理由的提交与 `M4` 之间都没有变。
