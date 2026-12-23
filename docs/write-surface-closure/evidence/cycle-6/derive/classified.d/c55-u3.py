# M-04 step (8), step U2, by the word of the main agent (cycle 55): the owner of the handle of an asynchronous definition in HX-005 (HX-084 in
# c55-u2.py says the same), and what HX-005, HX-121 and HX-123 say of the write methods that take a capability (ledger N-265 (2)).
# Positions are those of 3292a25a (M4).
_PR = 'src/runtime/protocol.mbt'
_OLD = ('属主由 schema 定，与定义自报的 id 无关：调度器运行时取 `ComputationRegistry::resolve_schema_handles` 固定的 id 与目标，schema 在定义的目标上没有异步计算的绑定即抛错（`' + _PR + ':2203`、`:2212`）；'
        '`AsyncComputationEngine::handle_async_return` 里的见 SC-006。')
_NOW = ('属主的 id 与目标出自 schema 的绑定，与定义自报的 id 无关。运行 handle 时取它固定后的 id 与目标（`ComputationOwner::of_handle`，`src/runtime/write_authorization.mbt:23`）：'
        '经 `ComputationRegistry::register_declared_handle` 登记的（引擎挂接时走这一条），schema 在定义的目标上没有异步计算的绑定即抛错（`ComputationRegistry::resolve_schema_handles`，`' + _PR + ':2203`、`:2212`）；'
        '应用登记的工厂交回 `AsyncComputationHandle` 的，目标要与绑定声明的相同，绑定是 `RecordStateMachine` 时还可以报声明的属主列里的一组，其余抛错'
        '（`ComputationRegistry::build_handle_from_binding`，`:1928`、`:1930`、`:1933`、`:1943`），这一条不要求绑定是异步的（`evidence/cycle-55/lane-d-u2/probe.txt` 的 vu3）。'
        '`AsyncComputationEngine::handle_async_return` 里的见 SC-006。')


_EDITS = {
    'HX-005': [(_OLD, _NOW)],
    'HX-121': [],
    'HX-123': [],
}
_CAP = [('；问它的 `ComputationContext::ensure_group_host_by_key` 带 `@kernel.Cap`，应用的回调调不到）', '）'),
        ('计时器（`:302`）。', '计时器（`:302`）。带 `@kernel.Cap` 的写方法 TR-147、TR-158，应用的代码不能直接调；把收到的上下文转给内建的 handle，由它调就到得了，写不写得成仍由这条规则管（`evidence/cycle-55/lane-d-u2/probe.txt` 的 vu7）。')]


def _new(rid):
    def new(basis):
        for old, now in _EDITS[rid] + _CAP:
            assert basis.count(old) == 1, (rid, old)
            basis = basis.replace(old, now)
        return basis
    return new


AGAIN = {_r: ('由声明驱动的框架写', _new(_r)) for _r in _EDITS}
