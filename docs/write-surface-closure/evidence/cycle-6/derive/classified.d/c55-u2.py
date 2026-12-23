# M-04 step (8), step U2: what the acceptance of step U1 asked for (ledger N-261), then the seventh step (N-259 (6), N-260).
# Positions are those of 3292a25a (M4).
_NEW = '裁定：第 55 圈，位置取自 3292a25。'
_MB = 'src/runtime/pkg.generated.mbti'
_PR = 'src/runtime/protocol.mbt'
_WA = 'src/runtime/write_authorization.mbt'
_SC = 'src/runtime/scheduler.mbt'
_CO = 'src/runtime/controller.mbt'

# Part 1: HX-121 (card 1) and the words the acceptor struck out (evidence/cycle-55/lane-d-u1-acceptor/acceptance.md).
_EDITS = {
    'HX-121': [
        ('写有两处：回调经借来的上下文做的，', '经它的写：(1) 回调经借来的上下文做的，'),
        ('；内核应用交回的输出时做的（', '。(2) 内核应用交回的输出时做的（'),
        ('，归 OV 各行，另通知的异步钩子的写归 TR-008、TR-009、HX-063 与 HX-064。两处都先以',
         '，归 OV 各行；应用输出时另通知异步钩子，那里的写归 TR-008、TR-009、HX-063 与 HX-064。'
         '(3) 输出是 `AsyncScheduled`，或应用的 `plan_incremental` 回调交回 `IncrementalPlan::Async` 时，内核把以本计算为属主的上下文借给每个 `RuntimeHook` 的 `on_async_scheduled`（HX-076；`tell_async_scheduled`，`' + _SC + ':1536`），再通知异步钩子；'
         '后一种不经任何输出（`Scheduler::propagate_with_async_hooks`，`:2220`、`:2223`；探针 `evidence/cycle-55/lane-d-u1-acceptor/probe.txt` 的 za1）。钩子经借来的上下文做的写同 (1)，异步钩子的写归 TR-009 与 HX-064。经上下文做的与按输出做的都先以'),
        ('由登记的工厂交回的，目标要与绑定声明的相同，不同即抛错（`ComputationRegistry::build_handle_from_binding`，`' + _PR + ':1933`、`:1943`；探针 zu3）；',
         '由登记的工厂交回的（`ComputationRegistry::build_handle_from_binding`），目标与绑定声明的相同时固定成声明的（`' + _PR + ':1928`、`:1943`）；绑定是 `RecordStateMachine` 时，'
         '交回的 handle 还可以报同一记录上的另一组列，每一列要是绑定的列，或它的 spec 声明的属主列（状态列、`owned_properties` 与 `version_property`），内核按报出的这一组固定，'
         '所以这时写声明的哪几列由应用的 handle 选定（`:1930`；`state_machine_target`，`:1980`；同一份 probe.txt 的 za2）；其余抛错（`:1933`；探针 zu3）。'),
    ],
    'HX-123': [('写有两处：', '写：')],
    'HX-082': [('加闸，即归类栏的前提各行', '加闸，归类栏的前提各行')],
    'HX-083': [('加闸，即归类栏的前提各行', '加闸，归类栏的前提各行')],
}


def _edit(rid):
    def new(basis):
        assert basis.startswith(_NEW) and basis.count('裁定：第') == 1, rid
        for old, now in _EDITS[rid]:
            assert basis.count(old) == 1, (rid, old)
            basis = basis.replace(old, now)
        return basis
    return new


_U1 = ('本项关闭（处置：保留；前提：TR-122–TR-126、TR-133–TR-141、HX-053–HX-055、HX-059、HX-060、HX-116、HX-125、HX-127、HX-203、SC-031 的关闭，D-05，M-04）')
AGAIN = {_r: (_c, _edit(_r)) for _r, _c in (('HX-121', '由声明驱动的框架写'), ('HX-123', '由声明驱动的框架写'), ('HX-082', _U1), ('HX-083', _U1))}
