# M-04 step (8), the rework of step U2 (cycle 55, ledger N-269 (1)): what P2 covers and which rows of appendix F follow, in the four rows that
# give or lend the context of a computation. The word struck out in HX-001, HX-078, HX-080 and HX-081 is struck out in c55-u2.py.
_FW = '由声明驱动的框架写'
_TSV = '每一种都有拒绝与接受的探针（`evidence/cycle-54/lane-a/b3/p2-probes.tsv`）。'
_SEVEN = ('P2 覆盖规则许可的这七种请求（`EntityRows`、`RelationLinks`、`RecordColumns`、`GroupHost`、`GlobalValue`、`InternalState`、`Timer`），' + _TSV
          + '生命周期后果：附录 F SW-013、SW-015、SW-027、SW-036、SW-039、`insert_entity_row_in_tx`、`insert_relation_link_in_tx`、`upsert_entity_row_by_key_in_tx`、`ensure_entity_row_by_key_in_tx` 各行「由声明决定」的全部对象。')
_THREE = ('P2 覆盖这三样的请求（`GlobalValue`、`InternalState`、`Timer`），' + _TSV
          + '生命周期后果：没有；附录 F SW-003、SW-009、SW-032、SW-034 各行除点名的记录外没有别的对象。')


def _after(sentence, text):
    def new(basis):
        assert basis.count(sentence) == 1, sentence
        return basis.replace(sentence, sentence + text)
    return new


_VU7 = '写不写得成仍由这条规则管（`evidence/cycle-55/lane-d-u2/probe.txt` 的 vu7）。'
AGAIN = {_r: (_FW, _after(_VU7, _SEVEN)) for _r in ('HX-005', 'HX-084', 'HX-121')}
AGAIN['HX-123'] = (_FW, _after('所以剩下的是这一项的值、内部状态与计时器。', _THREE))
