# M-04 step (8), the last step (cycle 55, evidence/cycle-55/review-c55b/whole-check.md section 2): five rows of population.md whose words the acceptances
# corrected (ledger N-272 (1), N-274 (1)(2), N-291 (3)). HX-109 is in c55-a3.py, which a3_rows.py writes; HX-241 to HX-245 are in population-additions.md.
# Positions are those of 3292a25a (M4).
_FW = '由声明驱动的框架写'
_M4 = '裁定：第 55 圈，位置取自 3292a25。'


def _swap(last, *pairs):
    """Each text once in the basis, whose last marker is `last`."""
    def new(basis):
        at = basis.rfind('裁定：第')
        assert basis.startswith(last, at), basis[at:at + 40]
        for old, now in pairs:
            assert basis.count(old) == 1, (basis.count(old), old)
            basis = basis.replace(old, now)
        return basis
    return new


_ROWS = '`insert_entity_row_in_tx`、`insert_relation_link_in_tx`、`upsert_entity_row_by_key_in_tx`、'
AGAIN = {
    'SC-002': (_FW, _swap(_M4, ('，迁移的 `write_computation_columns_in_tx` 与 `write_migration_scalar_value_in_tx`', ''))),
    'SC-007': (_FW, _swap(_M4, ('生命周期后果：附录 F SW-013、SW-015、SW-027、SW-036、SW-039、' + _ROWS + '`ensure_entity_row_by_key_in_tx` 各行「由声明决定」的全部对象。',
                                '生命周期后果：没有；附录 F SW-003、SW-009、SW-032、SW-034 各行除点名的记录外没有别的对象。'))),
    'SC-008': (_FW, _swap(_M4, (_ROWS, ''), ('SW-027、', ''))),
    'SC-016': (_FW, _swap(_M4, (_ROWS, ''))),
    # Its body changed after 4219524 (the write is made in the closure given to `ComputationContext::write`): read again on M4.
    'TR-163': ('内核跨包管道', _swap('裁定：第 55 圈，位置取自 4219524。',
        ('裁定：第 55 圈，位置取自 4219524。', _M4),
        ('`src/runtime/protocol.mbt:1347`–`:1396`', '`src/runtime/protocol.mbt:1504`–`:1554`'),
        ('它先要求上下文许可推进围栏（`:1355`）', '它在交给 `ComputationContext::write`（`:321`）的闭包里先要求上下文许可推进围栏（`:1514`）'),
        ('（`for_runtime_hook`，`:237`）', '（`for_runtime_hook`，`:258`）'),
        ('里找外部过程的声明（`:1362`）', '里找外部过程的声明（`:1521`）'),
        ('以请求种类 `ProcessFence` 问规则（`:1376`）', '以请求种类 `ProcessFence` 问规则（`:1535`）'),
        ('`src/runtime/write_authorization.mbt:323`–`:334`', '`src/runtime/write_authorization.mbt:307`–`:318`'),
        ('`src/runtime/protocol.mbt:1383`', '`src/runtime/protocol.mbt:1540`'),
        ('补丁由本行自己造（`:1388`）', '补丁由本行自己造（`:1545`）'),
        ('`src/async_computations/external_process.mbt:1264`', '`src/async_computations/external_process.mbt:1274`'),
        ('`src/runtime/pkg.generated.mbti:216`', '`src/runtime/pkg.generated.mbti:215`'))),
}
