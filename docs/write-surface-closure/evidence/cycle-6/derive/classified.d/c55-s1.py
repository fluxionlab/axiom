# M-04 step (8), rows adjudicated before whose cited declarations changed since, adjudicated again on 62b9c9bf (ledger N-240 (5)): TR-007 to TR-012, TR-015,
# TR-017 to TR-019, TR-022, TR-025, TR-031, TR-032, TR-035, TR-037, TR-054, TR-071. The class of none of them changes. A row keeps its basis but for the
# sentences in _EDITS; of the others only the positions move.
_CLS = '由声明驱动的框架写'

# commit of the last adjudication -> file -> line there: line on 62b9c9bf. A position that is not here has not moved.
_LINES = {
    '39cf46a': {
        'src/async_computations/engine.mbt': {1059: 1073},
        'src/async_computations/outbox.mbt': {3562: 3593, 3569: 3600, 3575: 3606, 3589: 3620, 3603: 3634, 3604: 3635, 3614: 3645, 3615: 3646, 3619: 3650},
        'src/runtime/pkg.generated.mbti': {311: 305, 417: 411, 450: 444, 906: 883, 951: 930, 962: 941, 963: 942},
        'src/runtime/protocol.mbt': {170: 169, 184: 192, 256: 270, 1971: 2171, 1998: 2198, 2014: 2214},
        'src/runtime/write_authorization.mbt': {39: 23, 47: 31, 179: 163},
    },
    '9b829e7': {
        'src/async_computations/ddl.mbt': {252: 300, 281: 329, 298: 346, 325: 373, 346: 394, 370: 418, 415: 463, 475: 523},
        'src/async_computations/engine.mbt': {32: 35, 91: 94, 107: 110, 117: 120, 151: 156, 158: 163, 160: 165, 194: 197, 247: 252, 253: 263, 284: 294, 293: 303, 346: 356, 402: 416, 412: 426, 447: 461, 480: 494, 494: 508, 497: 511, 505: 519, 511: 525, 516: 530, 520: 534, 548: 562, 566: 580, 615: 629, 664: 678, 672: 686, 674: 688, 686: 700, 699: 713, 715: 729, 722: 736, 725: 739, 732: 746, 782: 796, 789: 803, 792: 806, 798: 812, 804: 818, 807: 821, 810: 824, 818: 832, 821: 835, 828: 842, 833: 847, 836: 850, 852: 866, 855: 869, 858: 872, 864: 878, 946: 960, 953: 967, 955: 969, 969: 983, 977: 991, 982: 996, 989: 1003, 990: 1004, 994: 1008, 1001: 1015},
        'src/async_computations/outbox.mbt': {3345: 3346, 3355: 3356, 3365: 3366, 3398: 3399, 3417: 3418, 3422: 3423, 3450: 3451, 3467: 3468, 3470: 3471, 3486: 3487, 3501: 3502, 3524: 3525, 3527: 3528, 3547: 3548, 3562: 3563, 3588: 3589},
        'src/runtime/controller.mbt': {1101: 1190, 1326: 1415, 1448: 1537, 1469: 1558, 2163: 2258, 2166: 2261, 2201: 2296, 2204: 2299},
    },
    'a71651b': {
        'src/async_computations/pkg.generated.mbti': {58: 61},
        'src/computations/scoped_sequence.mbt': {2414: 2381},
        'src/runtime/pkg.generated.mbti': {417: 411, 476: 469, 906: 883, 951: 930, 962: 941, 963: 942},
        'src/runtime/write_authorization.mbt': {47: 31, 179: 163},
    },
}

# A sentence that no longer holds, or did not, and what stands in its place, with positions of 62b9c9bf.
_ON_THEN = '本行在 9b829e7 上是包内私有类型 `ControllerBoundHook`'
_ON_NOW = '本行现在是包内私有类型 `ControllerBoundHook`'

_EDITS = {
    **{f'TR-{n:03}': [(_ON_THEN, _ON_NOW)] for n in range(7, 11)},
    'TR-022': [('五行都是「由声明驱动的框架写」（TR-032 已锁定，其余四行在本批）。', '五行都是「由声明驱动的框架写」。')],
    'TR-032': [('声明：表随 schema 的 `OutboxSpec`（`src/core/ports.mbt:46`）与框架的建表语句（`src/async_computations/managed_effects_ddl.mbt:36`）而有，条目由声明的订阅写入。',
                '声明：表与列由框架的建表语句定死（`compile_outbox_ddl`，`src/async_computations/managed_effects_ddl.mbt:32`），不随 schema 变；'
                '条目由 schema 声明的订阅（`OutboxSpec`，`src/core/ports.mbt:46`）与外部过程写入（`src/async_computations/outbox.mbt:2365`、`src/async_computations/external_process.mbt:1430`）。')],
    'TR-054': [
        ('写入，两处都存自己的副本；调度器与迁移传入 `ComputationOwner::of_handle`',
         '写入，两处都存自己的副本；交给 handle 的是带 `@kernel.Cap` 的 `ComputationContext::lend`（`src/runtime/protocol.mbt:292`）照抄的一份，属主不变。'
         '迁移（模拟时直接调 `new`）与异步引擎经带 `@kernel.Cap` 的 `Controller::rebuild_context`（`src/runtime/controller.mbt:1602`、`:1615`）把属主转交给 `new`，这一处是 `f15` 清单之后加的。'
         '调度器与迁移传入 `ComputationOwner::of_handle`'),
        # as SC-013 and SC-016 say it
        ('id 与目标钉在绑定上（`PinnedHandle`，`:1998`、`:2014`），其中不经声明而直接注册的入口带',
         'id 与目标在解析时钉住（`PinnedHandle`，`src/runtime/protocol.mbt:1929`、`:2198`、`:2214`），handle 自报的目标与绑定声明的不符即拒绝，'
         '唯一的例外是状态机可以报它的 spec 自己声明所有的列（`:1912`–`:1928`、`:1950`），所以属主的目标不出声明；其中不经声明而直接注册的入口带')],
}
# TR-071 was adjudicated again on 4219524 by a paragraph that compares the text and the positions of that commit with those of a71651b. What it
# compares has changed since; the paragraph goes, and the basis before it stands with the positions of 62b9c9bf.
_SECOND = '裁定：第 55 圈，位置取自 4219524。'


def _anew(rid):
    import re

    def new(basis):
        if rid == 'TR-071':
            basis, compared = basis.split(_SECOND)
            assert compared.startswith('本行引到的探针文件') and compared.endswith('归类不变，不带前提。'), rid
        assert basis.count('裁定：第') == 1, rid
        head = re.match(r'裁定：第 5[45] 圈，位置取自 ([0-9a-f]{7})。', basis)
        assert head[1] == {'TR-032': '39cf46a', 'TR-054': '39cf46a', 'TR-071': 'a71651b'}.get(rid, '9b829e7'), rid
        lines = _LINES[head[1]]
        news = []
        for old, text in _EDITS.get(rid, []):
            assert basis.count(old) == 1, (rid, old)
            basis = basis.replace(old, f'\0{len(news)}\0')
            news.append(text)
        path = None

        def move(m):
            nonlocal path
            if m[1]:
                for p in re.findall(r'`(src/[^`:]+)', news[int(m[1])]):
                    path = p
                return news[int(m[1])]
            path = m[2] or path
            n = m[3] or m[4]
            return f'`{m[2] or ""}:{lines.get(path, {}).get(int(n), n)}`' if n else m[0]
        rest = re.sub(r'\0(\d+)\0|`(src/[^`:]+)(?::(\d+))?`|`:(\d+)`', move, basis[head.end():])
        return '裁定：第 55 圈，位置取自 62b9c9b。' + rest
    return new


AGAIN = {f'TR-{n:03}': (_CLS, _anew(f'TR-{n:03}')) for n in (*range(7, 13), 15, *range(17, 20), 22, 25, 31, 32, 35, 37, 54, 71)}
