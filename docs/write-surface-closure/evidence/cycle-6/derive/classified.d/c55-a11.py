# M-04 step (8), the rows of the scheduler and the controller that decisions D-04 and D-11 name, and where the asynchronous engine sets an owner.
# Positions are those of b6663a91.
_A = '裁定：第 55 圈，位置取自 b6663a9。'
_D = '`evidence/cycle-55/lane-d-a11/'
_E = '（M-04 第 (8) 步 A11；命令输出 ' + _D + 'facts.txt`）'
_GATE = '本项关闭（处置：加闸）'
_G = 'A11'
_MB = 'src/runtime/pkg.generated.mbti'
_PR = 'src/runtime/protocol.mbt'
_WA = 'src/runtime/write_authorization.mbt'
_EN = 'src/async_computations/engine.mbt'
_HA = 'src/async_computations/handle.mbt'

def _gated(sym, named, n):
    return (_G, sym, _GATE, _A + _E + named + '加闸由契约 1 B (3) 判定（facts.txt 第 1 节）：签名带 `@kernel.Cap`（`' + _MB + f':{n}`）。')

_RUN = '设计 D-04，「立项时已知的成员」一句点名 `Scheduler` 的 `propagate*` 与 `initialize_all*`。'
_NEW = '设计 D-04，「本提交上已知的有」一句点名 `Scheduler::new*`，由该条加闸。'
_REG = '设计 D-11 (i) 点名本符号。'

GROUPS += [('M-04 第 (8) 步 A11：D-04 与 D-11 点名的八行，异步引擎定属主的位置', _G, _D + '`（逐行语义裁定，位置取自 b6663a91）',
            '无：都不改源码', 1)]

ROWS.update({
    'SC-010': _gated('定属主位置', '设计 D-04，「本提交上已知的有」一句写出本行的编号与 `ComputationContext::new`，由该条加闸。', 243),
    'SC-026': _gated('ComputationRegistry::register_handle', _REG, 305),
    'SC-031': _gated('Controller::register_computation', _REG, 444),
    'SC-037': _gated('Scheduler::new', _NEW, 738),
    'SC-038': _gated('Scheduler::new_with_schema', _NEW, 739),
    'TR-165': _gated('Scheduler::initialize_all_with_async_hooks', _RUN, 735),
    'TR-166': _gated('Scheduler::initialize_all', _RUN, 734),
    'TR-168': _gated('Scheduler::propagate', _RUN, 740),
    'SC-006': (_G, '定属主位置', '由声明驱动的框架写',
        _A + '（M-04 第 (8) 步 A11；命令输出 ' + _D + 'facts.txt`，探针 ' + _D + 'probe.txt`）'
        '本行在 `AsyncComputationEngine::handle_async_return` 里（`' + _EN + ':1271`–`:1276`）：应用一个异步任务的结果时，以 `owner` 调 `Controller::rebuild_context`（HX-203），造出以它为属主的上下文。它自己不写；归类按这个上下文放行的写。'
        '属主由 schema 的声明定。条目先对照这个控制器的 schema 准入（`AsyncComputationEngine::admitted_entry`，`:1073`）：schema 在条目的目标上没有异步计算的绑定，或没有一条的 `async_config` 与定义的相等，就抛错（`pin_refusal`，`:294`、`:303`；前一种见探针 za3）。'
        '属主的目标是准入所核对的那个条目的目标（`:1076`），id 取 schema 在这个目标上声明的（`:1075`；`DeclaredTables::computation_id`，`:230`）。'
        '条目的目标是引擎登记定义时复制的一份（`AsyncComputationEngine::register`，`:85`），交给控制器的 handle 收进与交出目标时各复制一份（`AsyncComputationHandle::new`、`target`，`' + _HA + ':393`、`:405`），上下文再存一份副本（`ComputationContext::new`，`' + _PR + ':206`）；'
        '探针 za2：登记之后应用往自己留着的数组与 handle 交出的数组里加一列，写这一列被拒绝，状态与计时器记在声明的 id 下。'
        '这个上下文借给定义的 `async_return`（`lend_to_definition`，`' + _HA + ':293`），内核也经它按交回的结果写目标（`apply_return_result_in_tx`，`:206`）。'
        '写归上下文的各个写方法：TR-145、TR-146、TR-148 至 TR-157、TR-159 至 TR-162；每个方法写哪些表与列见各行。'
        '它们写之前以上下文的属主问规则（`authorize_computation_write`，`' + _WA + ':163`），不符即抛错（facts.txt 第 5 节）。规则许可的是：目标实体的行（`:216`）、目标关系的连接（`:230`）、目标的各列（`:239`）、目标的字典项（`:296`），以及这个计算自己的内部状态（`:298`）与计时器（`:302`）。'
        '绑定声明了 `auto_create_host` 时规则还许可建宿主实体的行，问它的 `ComputationContext::ensure_group_host_by_key` 带 `@kernel.Cap`（`' + _MB + ':232`），这条路上没有调用。'
        '计时器的请求交给控制器的钩子（`ComputationContext::schedule_timer`，`' + _PR + ':579`；HX-077），触发器引擎的写归 TR-036。'
        '借出的上下文与原来的同一个属主，这一点靠 `ComputationContext::lend` 与 `ComputationContext::write`（`:292`、`:321`）。'
        '声明编译之后仍可改，登记为 OOS-09。写哪个对象、哪几列、哪种变更由声明与源码静态确定，按 P-1 口径 (a) 成立。不带前提。'),
})
