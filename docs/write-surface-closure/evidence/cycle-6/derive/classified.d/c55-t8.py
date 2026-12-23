# M-04 step (8), one sentence in each of three locked rows (ledger N-266 (3), N-267 (3)): SC-006 and SC-012 said that a method which takes a
# capability has no call or cannot be reached, OV-005 that the scheduler gives the id of the host. Which sentences of these two kinds the two
# population files hold, and which of them stand: evidence/cycle-55/lane-b-t4/proposal.md.
# And the four things design contract 1 C asks of a row the writes of a computation go through (D-19; ledger N-269 (3)(4)): written out in SC-002
# and SC-006, taken from HX-076 in OV-005; SC-012 gets none, the context it is about refuses every write of a computation (proposal.md, section 5).
# The class of none of them changes, nor anything of the basis but _EDITS.
_CTX = ('上下文不带能力的十六个写方法（TR-145、TR-146、TR-148 至 TR-157、TR-159 至 TR-162），与要经内建的 handle 才调得到的 '
        '`ComputationContext::set_internal_state`（TR-147）')
_P1 = 'P1 都列为 GUARDED（`evidence/cycle-54/lane-a/p1/p1.txt`）'
_REST = ('P2 对这里许可的六种请求（目标实体的行、目标关系的连接、目标的各列、目标的字典项、内部状态、计时器）各有拒绝与接受的探针，对建宿主行有拒绝的探针'
         '（`evidence/cycle-54/lane-a/b3/p2-probes.tsv`）。生命周期后果：附录 F SW-013、SW-015、SW-027、SW-036、SW-039、`insert_entity_row_in_tx`、'
         '`insert_relation_link_in_tx`、`upsert_entity_row_by_key_in_tx` 各行「由声明决定」的全部对象。')
_EDITS = {
    'SC-006': [
        ('绑定声明了 `auto_create_host` 时规则还许可建宿主实体的行，问它的 `ComputationContext::ensure_group_host_by_key` 带 `@kernel.Cap`'
         '（`src/runtime/pkg.generated.mbti:229`），这条路上没有调用。',
         '建宿主实体的行要绑定声明了 `auto_create_host` 才许可（`src/runtime/write_authorization.mbt:263`），在这条路上不许可：能这样声明的只有内建的分组聚合'
         '（`src/core/compile.mbt:1460`、`:1471`），都不是异步的（`src/core/computation.mbt:1106`），同一个目标又只能有一条绑定（`src/core/compile.mbt:2591`）。'
         '问它的 `ComputationContext::ensure_group_host_by_key` 带 `@kernel.Cap`（`src/runtime/pkg.generated.mbti:229`），内核自己在这条路上没有调用；'
         '`async_return` 不能直接调它，把借到的上下文转给内建的 handle 时由后者调用（`src/computations/agg_common.mbt:2268`、`:2328`），被规则拒绝'
         '（探针 `evidence/cycle-55/lane-b-t4/probe.txt` 的 tx2）。'),
        ('声明编译之后仍可改，登记为 OOS-09。',
         f'计算族保留行的依据（D-19）：写声明是{_CTX}，{_P1}；交回的结果也经前者写。属主取自上文准入所核对的那条绑定。{_REST}'
         '声明编译之后仍可改，登记为 OOS-09。'),
    ],
    'SC-002': [
        ('声明以内核读到的 schema 为准（D-11）；',
         f'计算族保留行的依据（D-19）：handle 经上下文写时，写声明是{_CTX}；按输出写时，是调度器的 `apply_computation_output`，迁移的 '
         f'`write_computation_columns_in_tx` 与 `write_migration_scalar_value_in_tx`；{_P1}。属主取自哪条绑定见上文。第 (1) 种的绑定是异步的，不能声明 '
         '`auto_create_host`（`src/core/compile.mbt:1471`），同一个目标又只能有一条绑定（`:2591`），所以规则不许可它建宿主实体的行；'
         f'第 (2) 种在非测试源码里没有登记它的调用处。{_REST}'
         '声明以内核读到的 schema 为准（D-11）；'),
    ],
    'SC-012': [
        ('应用的钩子调不到，非测试的调用方是外部过程引擎（`src/async_computations/external_process.mbt:1274`）。',
         '应用的钩子不能直接调，非测试的调用方是外部过程引擎的公开钩子方法（`src/async_computations/external_process.mbt:1274`，TR-016）；'
         '应用的钩子把上下文连同自己造的事件转给它，由它调就到得了，写的仍是声明的围栏列（探针 `evidence/cycle-55/lane-b-t4/probe.txt` 的 vu6）。'),
    ],
    'OV-005': [
        ('交给钩子的 id 与目标取自 handle，宿主 id 由调度器给，载荷由计算给。',
         '交给钩子的 id 与目标取自 handle，载荷由计算给；宿主 id 只在目标是一列或几列时有，取自 HX-066 交回的，或是内核读到的行的 id'
         '（探针 `evidence/cycle-55/lane-b-t4/probe.txt` 的 tx1）。'),
        ('声明编译之后仍可改，登记为 OOS-09。',
         '计算族保留行的依据（D-19）的四样，即写声明、属主取自哪条绑定、P2 的探针与附录 F 的行，HX-076 已写全，情形相同：'
         '本变体借给钩子的就是那一行所说的上下文。声明编译之后仍可改，登记为 OOS-09。'),
    ],
}


def _edit(rid):
    def new(basis):
        assert basis.count('裁定：第') == 1, rid
        for old, now in _EDITS[rid]:
            assert basis.count(old) == 1, (rid, old)
            basis = basis.replace(old, now)
        return basis
    return new


AGAIN = {_r: ('由声明驱动的框架写', _edit(_r)) for _r in _EDITS}
