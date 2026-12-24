# M-04 step (8), rows adjudicated before whose cited declarations changed since, adjudicated again on f921c81e (ledger N-236, N-239), the second step:
# SC-027, SC-028, SC-032 to SC-036, SC-039 to SC-042, AD-001 to AD-005. The class of none of them changes. A row keeps its basis but for the sentence
# in _LEND; of the others only the positions move.

# commit of the last adjudication -> file -> line there: line on f921c81e. A position that is not here has not moved.
_LINES = {
    '8efac75': {
        'src/runtime/controller.mbt': {1278: 1367, 1283: 1372, 1290: 1379, 1295: 1384, 1300: 1389, 1305: 1394, 1311: 1400, 1316: 1405, 1397: 1486, 1551: 1630, 1555: 1634, 1867: 1938, 1868: 1939, 1881: 1952, 1882: 1953, 1910: 1981, 1922: 1993, 3572: 3672, 4521: 4624},
        'src/runtime/pkg.generated.mbti': {445: 444, 451: 450, 739: 738, 740: 739},
        'src/runtime/protocol.mbt': {1512: 1652, 1519: 1659, 1559: 1699, 1632: 1772, 1673: 1813, 1774: 1914, 1776: 1916, 1779: 1919, 1789: 1929, 1988: 2147, 1991: 2150, 2012: 2171, 2026: 2185, 2030: 2189, 2039: 2198, 2055: 2214, 2070: 2229},
        'src/runtime/scheduler.mbt': {1603: 1619, 1686: 1702, 1861: 1882, 1862: 1883, 1914: 1935, 2039: 2060},
        'src/runtime/write_authorization.mbt': {30: 23, 170: 163, 223: 216, 235: 228, 246: 239, 264: 257, 270: 263, 303: 296, 305: 298, 309: 302},
    },
    '9b829e7': {
        'src/async_computations/ddl.mbt': {252: 300},
        'src/async_computations/engine.mbt': {75: 78, 82: 85, 83: 86, 88: 91, 91: 94, 107: 110, 123: 126, 164: 169, 166: 171, 194: 197, 228: 232, 247: 252, 253: 263, 284: 294, 285: 295, 293: 303, 346: 356, 425: 439, 461: 475, 466: 480, 470: 484, 474: 488, 530: 544, 548: 562, 566: 580, 614: 628, 615: 629, 661: 675, 821: 835, 828: 842},
        'src/migration/ddl_executor.mbt': {828: 855},
    },
}

# The one sentence that no longer says all there is, and what stands in its place (as in SC-018 to SC-025), with positions of f921c81e.
_TWO = '；造上下文的两个公开入口带能力（`:243`、`:439`）。'
_THREE = '；造上下文的两个公开入口（`:243`、`:438`）与从一个上下文派生出借用的一个的 `ComputationContext::lend`（`:241`）都带能力，借用的与原来的同一个属主。'
_LEND = ('SC-027', 'SC-028', 'SC-036', 'SC-039', 'SC-040')


def _anew(rid):
    import re

    def new(basis):
        head = re.match(r'裁定：第 55 圈，位置取自 (8efac75|9b829e7)。', basis)
        assert head, (rid, basis[:40])
        lines = _LINES[head[1]]
        rest, path = basis[head.end():], None
        assert rest.count(_TWO) == (rid in _LEND), rid

        def move(m):
            nonlocal path
            if m[1]:
                return '\0'
            path = m[2] or path
            n = m[3] or m[4]
            return f'`{m[2] or ""}:{lines.get(path, {}).get(int(n), n)}`' if n else m[0]
        rest = re.sub(r'(\0)|`(src/[^`:]+)(?::(\d+))?`|`:(\d+)`', move, rest.replace(_TWO, '\0'))
        return '裁定：第 55 圈，位置取自 f921c81。' + rest.replace('\0', _THREE)
    return new


AGAIN = {_r: ('由声明驱动的框架写', _anew(_r))
         for _r in [f'SC-{n:03}' for n in (27, 28, *range(32, 37), *range(39, 43))] + [f'AD-{n:03}' for n in range(1, 6)]}
