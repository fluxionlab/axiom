# M-04 step (8), step U2: HX-005 again, by the word of the main agent (cycle 55); HX-084 in c55-u2.py says the same of the owner.
# Positions are those of 3292a25a (M4).
_PR = 'src/runtime/protocol.mbt'
_OLD = ('属主由 schema 定，与定义自报的 id 无关：调度器运行时取 `ComputationRegistry::resolve_schema_handles` 固定的 id 与目标，schema 在定义的目标上没有异步计算的绑定即抛错（`' + _PR + ':2203`、`:2212`）；'
        '`AsyncComputationEngine::handle_async_return` 里的见 SC-006。')
_NOW = ('属主的 id 与目标出自 schema 的绑定，与定义自报的 id 无关。运行 handle 时取它固定后的 id 与目标（`ComputationOwner::of_handle`，`src/runtime/write_authorization.mbt:23`）：'
        '经 `ComputationRegistry::register_declared_handle` 登记的（引擎挂接时走这一条），schema 在定义的目标上没有异步计算的绑定即抛错（`ComputationRegistry::resolve_schema_handles`，`' + _PR + ':2203`、`:2212`）；'
        '应用登记的工厂交回 `AsyncComputationHandle` 的，目标要与绑定声明的相同，绑定是 `RecordStateMachine` 时还可以报声明的属主列里的一组，其余抛错'
        '（`ComputationRegistry::build_handle_from_binding`，`:1928`、`:1930`、`:1933`、`:1943`），这一条不要求绑定是异步的（`evidence/cycle-55/lane-d-u2/probe.txt` 的 vu3）。'
        '`AsyncComputationEngine::handle_async_return` 里的见 SC-006。')


def _new(basis):
    assert basis.count(_OLD) == 1
    return basis.replace(_OLD, _NOW)


AGAIN = {'HX-005': ('由声明驱动的框架写', _new)}
