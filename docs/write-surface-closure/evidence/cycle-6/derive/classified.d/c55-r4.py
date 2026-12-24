# M-04 step (8), rows adjudicated before whose cited declarations changed since, adjudicated again on 87702f60 (ledger N-236, N-247), the fourth step:
# TR-145, TR-146, TR-148 to TR-157. (HX-127 and HX-132 to HX-139 are in population-additions.md, which is written by hand.)
# The class of none of them changes. A row keeps its basis but for the sentences in _edits; of the rest only the positions move. TR-150 to TR-157
# have an earlier part before the marker, of 0a81e35: it stays as it is.

# commit of the last adjudication -> file -> line there: line on 87702f60. A position that is not here has not moved.
_LINES = {
    '39cf46a': {
        'src/async_computations/engine.mbt': {1059: 1073},
        'src/runtime/pkg.generated.mbti': {311: 302, 450: 441},
        'src/runtime/protocol.mbt': {170: 169, 184: 192, 256: 270, 680: 844, 685: 849, 691: 855, 738: 908, 745: 916, 746: 917, 756: 928, 1971: 2185, 1998: 2212, 2014: 2228},
        'src/runtime/write_authorization.mbt': {39: 23, 47: 31, 86: 70, 179: 163},
    },
    '4219524': {
        'src/async_computations/engine.mbt': {1059: 1073, 1060: 1074},
        'src/async_computations/scheduled_trigger.mbt': {386: 390, 534: 538, 1066: 1078, 1073: 1085, 1076: 1088, 1084: 1096},
        'src/runtime/protocol.mbt': {165: 169, 179: 192, 215: 232, 236: 257, 246: 270, 380: 453, 506: 591, 515: 609, 518: 612, 519: 613, 523: 617, 524: 618, 534: 650, 541: 657, 719: 844, 724: 849, 730: 855, 749: 876, 754: 882, 757: 886, 800: 933, 806: 940, 814: 949, 833: 968, 838: 975, 839: 976, 850: 988, 856: 994, 862: 1000, 863: 1003, 868: 1006, 876: 1015, 883: 1022, 902: 1041, 930: 1069, 938: 1077, 939: 1078, 940: 1081, 953: 1094, 967: 1109, 975: 1117, 982: 1124, 983: 1125, 984: 1128, 1018: 1162, 1035: 1180, 1041: 1186, 1047: 1192, 1048: 1195, 1051: 1196, 1060: 1206, 1066: 1212, 1074: 1220, 1075: 1223, 1080: 1226, 1090: 1237, 1097: 1244, 1104: 1251, 1105: 1254, 1118: 1271, 1128: 1282, 1134: 1288, 1141: 1297, 1144: 1298, 1154: 1309, 1789: 1943, 2012: 2185, 2039: 2212, 2055: 2228},
        'src/runtime/write_authorization.mbt': {39: 23, 47: 31, 71: 55, 75: 59, 86: 70, 179: 163, 197: 181, 232: 216, 238: 222, 243: 227, 246: 230, 247: 231, 254: 238, 312: 296, 318: 302, 322: 306, 339: 323, 379: 363},
    },
}

# The sentences that no longer hold, or that name a declaration that is no longer there, and what stands in their place, with positions of 87702f60.
_LENT = '从一个上下文派生出借用的一个的 `ComputationContext::lend`（`:292`）也带能力，借用的与原来的同一个属主；'
_OWNERS = [
    ('`f15/f15-lists-4219524.txt` C 节列出全部定属主位置：', '全部定属主位置见 `evidence/cycle-55/lane-d-r4/owner-sites.txt`：'),
    ('，另两个私有构造写 `None`（`:215`、`:236`）；', '，另两个私有构造写 `None`（`:232`、`:257`）；' + _LENT),
]
_BINDING_ID = ('声明的 id 就是绑定自己的 id（`:22`）', '声明的 id 就是绑定自己的 id（`src/core/open_schema.mbt:127`）')   # the function moved; the sentence is the same
_EDITS = {
    'TR-145': [
        ('把它连同事务与上下文交给登记的每个钩子（`:531`–`:532`）', '把它连同事务与从这个上下文借出的一份（`ComputationContext::lend`，`:637`，属主相同）交给登记的每个钩子（`:628`–`:640`）'),
    ],
    'TR-146': [_BINDING_ID],
    'TR-149': [_BINDING_ID],
    # the wording accepted for OV-002
    'TR-148': [
        ('`f15` 清单 C 节列出全部定属主位置：', '全部定属主位置见 `evidence/cycle-55/lane-d-r4/owner-sites.txt`：'),
        ('，只由带 `@kernel.Cap` 的 `ComputationContext::new`（`:184`）与私有的 `with_owner_scope`（`:256`）写入，两处都存自己的副本；',
         '，有值的只由带 `@kernel.Cap` 的 `ComputationContext::new`（`:192`）与私有的 `with_owner_scope`（`:270`）写入，两处都存自己的副本；' + _LENT),
        ('id 与目标钉在绑定上（`PinnedHandle`，`:1998`、`:2014`），',
         'id 与目标在解析时钉住（`PinnedHandle`，`:1943`、`:2212`、`:2228`），handle 自报的目标与绑定声明的不符即拒绝，唯一的例外是状态机可以报它的 spec 自己声明所有的列（`:1926`–`:1942`、`:1964`），所以属主的目标不出声明，'),
    ],
}


def _anew(rid):
    import re
    edits = _EDITS.get(rid, []) + ([] if rid == 'TR-148' else _OWNERS)

    def new(basis):
        marks = list(re.finditer(r'裁定：第 5[45] 圈，位置取自 ([0-9a-f]{7})。', basis))
        assert len(marks) == 1 and marks[0][1] == ('39cf46a' if rid == 'TR-148' else '4219524'), (rid, basis[:40])
        head = marks[0]
        assert (head.start() > 0) == (rid >= 'TR-150'), rid
        lines, rest, path = _LINES[head[1]], basis[head.end():], None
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
        return basis[:head.start()] + '裁定：第 55 圈，位置取自 87702f6。' + re.sub(r'\0(\d)\0', lambda m: edits[int(m[1])][1], rest)
    return new


AGAIN = {f'TR-{_n}': ('由声明驱动的框架写', _anew(f'TR-{_n}')) for _n in (145, 146, *range(148, 158))}
