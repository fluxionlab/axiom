# M-04 step (8), rows adjudicated before whose cited declarations changed since, adjudicated again on 36265844 (ledger N-236, N-243), the third step:
# TR-094, TR-097, TR-100, TR-101, TR-111, HX-058, HX-062, HX-073, HX-079, HX-085, HX-088, HX-122, OV-001, OV-002, OV-004, OV-006 to OV-009, OV-013.
# The class of none of them changes. A row keeps its basis but for the sentences in _EDITS; of the others only the positions move. HX-058 and HX-085
# have an earlier part before the marker, of another commit: it stays as it is.

# commit of the last adjudication -> file -> line there: line on 36265844. A position that is not here has not moved.
_LINES = {
    '8efac75': {
        'src/async_computations/handle.mbt': {301: 319, 302: 320, 304: 322, 305: 323, 312: 330, 314: 332, 315: 333, 322: 340, 519: 537, 533: 551},
        'src/async_computations/outbox.mbt': {3811: 3812, 3840: 3841},
        'src/async_computations/pkg.generated.mbti': {110: 113, 111: 114, 112: 115, 116: 119},
        'src/runtime/controller.mbt': {2187: 2258, 2190: 2261, 2208: 2279, 2225: 2296, 2228: 2299},
        'src/runtime/pkg.generated.mbti': {445: 444, 451: 450, 884: 883, 931: 930, 942: 941, 943: 942},
        'src/runtime/protocol.mbt': {863: 981, 1048: 1173, 1075: 1201, 1141: 1275, 1755: 1895, 1773: 1913, 1776: 1916, 1789: 1929, 2030: 2189, 2039: 2198, 2153: 2312, 2160: 2319, 2262: 2421},
        'src/runtime/scheduler.mbt': {1532: 1556, 1534: 1558, 1535: 1559, 1590: 1606, 1594: 1610, 1603: 1619, 1604: 1620, 1617: 1633, 1627: 1643, 1636: 1652, 1641: 1657, 2280: 2295, 2281: 2296, 2304: 2319, 2305: 2320},
        'src/runtime/write_authorization.mbt': {170: 163, 188: 181, 223: 216, 229: 222, 237: 230, 242: 235},
    },
    'fb0990e': {
        'src/runtime/business_transaction.mbt': {105: 140, 106: 141, 184: 349, 187: 352, 190: 355, 196: 361, 269: 434, 275: 440, 289: 469, 321: 515, 323: 517, 325: 519, 326: 520, 333: 527, 341: 535, 355: 549, 398: 580, 403: 585, 404: 586, 433: 614, 437: 628, 450: 641, 532: 714, 917: 1139, 970: 1214},
        'src/runtime/controller.mbt': {2970: 3069, 2982: 3081, 2994: 3093, 3382: 3505, 3454: 3577, 3458: 3581, 3472: 3595, 3489: 3612, 3534: 3661, 3546: 3674, 3560: 3689, 3573: 3703, 3623: 3753, 3688: 3819, 3746: 3877, 3770: 3901, 3799: 3930, 3841: 3972, 3955: 4086, 4043: 4174},
        'src/runtime/pkg.generated.mbti': {193: 192, 197: 196, 198: 197, 211: 210, 212: 211},
    },
    'b7c9f6c': {
        'src/runtime/pkg.generated.mbti': {191: 192, 195: 196, 196: 197, 209: 210, 210: 211, 461: 463},
    },
    '39cf46a': {
        'src/async_computations/engine.mbt': {1059: 1073},
        'src/migration/computation_writes.mbt': {61: 52, 70: 61},
        'src/migration/recompute_executor.mbt': {2699: 2700},
        'src/runtime/pkg.generated.mbti': {283: 277, 311: 305, 450: 444},
        'src/runtime/protocol.mbt': {170: 169, 184: 192, 256: 270, 317: 430, 1843: 2033, 1857: 2050, 1868: 2063, 1889: 2088, 1971: 2171, 1998: 2198, 2014: 2214},
        'src/runtime/scheduler.mbt': {1416: 1418, 1435: 1437, 1520: 1546, 1562: 1580},
        'src/runtime/write_authorization.mbt': {39: 23, 47: 31, 179: 163},
    },
}

# row -> the sentences that no longer hold, and what stands in their place, with positions of 36265844.
_EDITS = {
    'TR-101': [
        ('作用域已关闭或已作废即报错（`:297`）', '作用域已关闭、已作废或正被一次派发、一个保存点占用，或者事务里有读在运行，即报错（`:484`；判在 `:210`、`:219`、`:228` 与 `:258`）'),
        # not three only (lane-d-r3-acceptor/acceptance.md)
        ('与 TR-131 不同的三处都推迟到', '推迟到'),
    ],
    'HX-085': [
        ('唯一的构造点是 `:917`（第 (4) 节）',
         '构造点有两处（`evidence/cycle-55/lane-b-savepoint/premises.txt` 第 (4) 节）：事务体的在 `:1139`；保存点的在 `:848`，从接收者复制，同一个事务，由 HX-086 交出，所以上文说 `with_savepoint` 交出接收者自身，已不成立'),
    ],
    'OV-002': [
        ('`f15` 清单 C 节列出全部定属主位置：', '全部定属主位置见 `evidence/cycle-55/lane-d-r3/owner-sites.txt`：'),
        ('，只由带 `@kernel.Cap` 的 `ComputationContext::new`（`:184`）与私有的 `with_owner_scope`（`:256`）写入，两处都存自己的副本；',
         '，有值的只由带 `@kernel.Cap` 的 `ComputationContext::new`（`:192`）与私有的 `with_owner_scope`（`:270`）写入，两处都存自己的副本；从一个上下文派生出借用的一个的 `ComputationContext::lend`（`:292`）也带能力，借用的与原来的同一个属主；'),
        ('id 与目标钉在绑定上（`PinnedHandle`，`:1998`、`:2014`），',
         'id 与目标在解析时钉住（`PinnedHandle`，`:1929`、`:2198`、`:2214`），handle 自报的目标与绑定声明的不符即拒绝，唯一的例外是状态机可以报它的 spec 自己声明所有的列（`:1912`–`:1928`、`:1950`），所以属主的目标不出声明，'),
        ('`:450`）；异步引擎传入', '`:444`）；迁移应用计算交回的输出时，问规则用的属主不取自 handle，取自那条绑定（`rebuilt_computation_owner`，`src/migration/computation_writes.mbt:5`）；异步引擎传入'),
    ],
}


def _anew(rid):
    import re

    def new(basis):
        marks = list(re.finditer(r'裁定：第 5[45] 圈，位置取自 (8efac75|fb0990e|b7c9f6c|39cf46a)。', basis))
        assert len(marks) == 1 and (marks[0].start() > 0) == (rid in ('HX-058', 'HX-085')), (rid, basis[:40])
        head = marks[0]
        lines, rest, path = _LINES[head[1]], basis[head.end():], None
        edits = _EDITS.get(rid, [])
        for i, (old, _) in enumerate(edits):
            assert rest.count(old) == 1, (rid, old)
            rest = rest.replace(old, f'\0{i}\0')

        def move(m):
            nonlocal path
            if m[1]:
                return m[0]
            path = m[2] or path
            n = m[3] or m[4]
            return f'`{m[2] or ""}:{lines.get(path, {}).get(int(n), n)}`' if n else m[0]
        rest = re.sub(r'(\0\d\0)|`(src/[^`:]+)(?::(\d+))?`|`:(\d+)`', move, rest)
        return basis[:head.start()] + '裁定：第 55 圈，位置取自 3626584。' + re.sub(r'\0(\d)\0', lambda m: edits[int(m[1])][1], rest)
    return new


_CLASS = {
    '由声明驱动的框架写': ('TR-094', 'TR-097', 'HX-088', 'HX-122', 'OV-001', 'OV-002', 'OV-004', 'OV-006', 'OV-007', 'OV-008', 'OV-009', 'OV-013'),
    '交互之内的写（属第 2、3 项）': ('TR-100', 'TR-101', 'TR-111', 'HX-085'),
    '本项关闭（处置：保留）': ('HX-058',),
    '范围外并已登记': ('HX-062', 'HX-073', 'HX-079'),
}
AGAIN = {_r: (_c, _anew(_r)) for _c, _rows in _CLASS.items() for _r in _rows}
