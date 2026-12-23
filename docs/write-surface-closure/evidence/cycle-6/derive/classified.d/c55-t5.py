# M-04 step (8), rows adjudicated before whose cited declarations changed since, adjudicated again on M4 = 3292a25a (ledger N-236, N-249, N-252), the
# fifth step: the rows that the last change of product code (lane B, evidence/cycle-55/lane-b-table-map) touches. (HX-141, HX-165, HX-167, HX-174,
# HX-203, HX-230, HX-231 are in population-additions.md, which is written by hand.)
# The class of none of them changes; the disposition of TR-165 does. A row keeps its basis but for the sentences in _EDITS; of the rest only the
# positions move. TR-151 to TR-153 have an earlier part before the marker, of 0a81e35: it stays as it is.
#
# Files are taken in the order of their names, and c55-s1.py adjudicated seven of these rows after c55-r3.py: hence t5, not r5.

# commit of the last adjudication -> file -> line there: line on 3292a25a. A position that is not here has not moved.
_LINES = {
    '21e7066': {
        'src/async_computations/external_process.mbt': {1272: 1274},
        'src/computations/agg_common.mbt': {2266: 2268, 2326: 2328, 2351: 2353},
        'src/computations/keyed_projection.mbt': {1227: 1229},
        'src/computations/record_state_machine.mbt': {809: 811, 1174: 1176, 1193: 1195, 1248: 1250},
        'src/migration/keyset_batch.mbt': {495: 497, 792: 796, 794: 798, 985: 989, 1184: 1189, 1549: 1556, 1582: 1589, 1586: 1593, 1678: 1686, 1682: 1690},
        'src/migration/recompute_executor.mbt': {2908: 2916, 2920: 2928, 3411: 3427, 3515: 3531, 3517: 3533, 3657: 3673, 3760: 3777, 3996: 4015, 4066: 4085, 4067: 4086, 4069: 4088, 4074: 4093, 4077: 4096, 4081: 4100},
        'src/runtime/controller.mbt': {1609: 1628, 1614: 1635, 1615: 1633, 1634: 1654, 1806: 1824, 1952: 1968, 1953: 1969, 1957: 1973, 3184: 3200},
        'src/runtime/pkg.generated.mbti': {241: 238, 243: 240, 303: 300, 305: 302, 438: 435, 444: 441, 450: 447, 738: 734, 739: 735, 877: 872, 879: 874, 931: 926},
        'src/runtime/protocol.mbt': {579: 591, 822: 844, 1480: 1504, 1490: 1514, 1695: 1719, 1696: 1720, 1697: 1721, 1698: 1722, 1699: 1723, 1703: 1727, 1721: 1745, 1726: 1750, 1733: 1757, 1738: 1762, 1743: 1767, 1748: 1772, 1754: 1778, 1759: 1783, 1772: 1796, 1813: 1827, 1814: 1828, 1839: 1853, 1847: 1861, 1850: 1864, 1864: 1878, 1895: 1909, 1901: 1915, 1907: 1921, 1912: 1926, 1914: 1928, 1916: 1930, 1919: 1933, 1928: 1942, 1929: 1943, 1950: 1964, 2093: 2107, 2185: 2199, 2189: 2203, 2198: 2212, 2214: 2228, 2229: 2243, 2233: 2247, 2237: 2251, 2239: 2253},
        'src/runtime/scheduler.mbt': {1169: 1170, 1199: 1200, 1437: 1440, 1619: 1624, 1699: 1700, 1701: 1702, 1702: 1703, 1866: 1869, 1876: 1879, 1878: 1881, 1932: 1935, 1934: 1937, 1935: 1938, 2057: 2060, 2059: 2062, 2060: 2063},
    },
    '3626584': {
        'src/async_computations/handle.mbt': {319: 321, 320: 322, 322: 324, 323: 325, 330: 332, 332: 334, 333: 335, 340: 342, 537: 541, 551: 555},
        'src/computations/agg_common.mbt': {2815: 2817},
        'src/migration/computation_writes.mbt': {79: 81},
        'src/migration/keyset_batch.mbt': {793: 797, 1600: 1607, 1701: 1709},
        'src/migration/recompute_executor.mbt': {2600: 2608, 2611: 2619, 2612: 2620, 2626: 2634, 2636: 2644, 2658: 2666, 2660: 2668, 2670: 2678, 2677: 2685, 2688: 2696, 2700: 2708, 2712: 2720, 3516: 3532, 4100: 4119, 4145: 4165},
        'src/runtime/controller.mbt': {3069: 3085, 3081: 3097, 3093: 3109, 3505: 3520, 3581: 3596, 3595: 3610, 3612: 3627, 3661: 3676, 3674: 3689, 3689: 3703, 3703: 3717, 3753: 3767, 3819: 3835, 3901: 3917, 3930: 3946, 3972: 3988, 4174: 4190},
        'src/runtime/pkg.generated.mbti': {276: 273, 277: 274, 279: 276, 281: 278, 305: 302, 444: 441, 450: 447},
        'src/runtime/protocol.mbt': {981: 1003, 1173: 1195, 1201: 1223, 1275: 1297, 1895: 1909, 1912: 1926, 1913: 1927, 1916: 1930, 1928: 1942, 1929: 1943, 1950: 1964, 2033: 2047, 2050: 2064, 2063: 2077, 2088: 2102, 2171: 2185, 2189: 2203, 2198: 2212, 2214: 2228, 2312: 2364, 2319: 2371, 2421: 2473},
        'src/runtime/scheduler.mbt': {1333: 1334, 1418: 1421, 1437: 1440, 1444: 1447, 1546: 1551, 1556: 1561, 1558: 1563, 1559: 1564, 1580: 1585, 1606: 1611, 1610: 1615, 1619: 1624, 1620: 1625, 1633: 1638, 1643: 1648, 1652: 1657, 1657: 1662, 2295: 2298, 2296: 2299, 2319: 2322, 2320: 2323},
    },
    '62b9c9b': {
        'src/async_computations/external_process.mbt': {976: 978, 995: 997, 1331: 1333, 1360: 1362, 1369: 1371, 1384: 1386, 1430: 1432, 1433: 1435, 1434: 1436, 1449: 1451, 1467: 1469, 1470: 1472, 1472: 1474, 1499: 1501, 1585: 1587, 1597: 1599},
        'src/async_computations/scheduled_trigger.mbt': {231: 235, 386: 390, 534: 538, 578: 582, 1111: 1115, 1132: 1136, 1140: 1144, 1169: 1173, 1206: 1210, 1229: 1233, 1308: 1312, 1330: 1334, 1394: 1398, 1406: 1410, 1430: 1434, 1453: 1457, 1470: 1474},
        'src/computations/agg_common.mbt': {2921: 2923, 3136: 3138},
        'src/runtime/controller.mbt': {1415: 1419, 1537: 1555, 1558: 1576, 1602: 1620, 1615: 1633, 2261: 2279, 2299: 2316},
        'src/runtime/pkg.generated.mbti': {305: 302, 444: 441},
        'src/runtime/protocol.mbt': {1912: 1926, 1928: 1942, 1929: 1943, 1950: 1964, 2171: 2185, 2198: 2212, 2214: 2228},
    },
    '8efac75': {
        'src/migration/setup_acceptance.mbt': {1094: 1096, 1101: 1103, 1108: 1110, 1116: 1118, 1121: 1123, 1138: 1140, 1154: 1156, 1161: 1163, 1170: 1172, 1186: 1188, 1206: 1208, 1216: 1218, 1277: 1279, 1290: 1292},
        'src/runtime/controller.mbt': {1568: 1667, 1874: 1961},
    },
    '9b829e7': {
        'src/runtime/controller.mbt': {1326: 1419, 1469: 1576},
    },
    'b6663a9': {
        'src/async_computations/engine.mbt': {1206: 1207, 1250: 1251, 1271: 1272, 1276: 1277, 1286: 1287, 1295: 1296, 1296: 1297, 1304: 1305, 1310: 1311, 1323: 1324},
        'src/async_computations/external_process.mbt': {1063: 1065, 1085: 1087, 1096: 1098, 1110: 1112, 1115: 1117, 1145: 1147, 1146: 1148, 1272: 1274, 1275: 1277, 1321: 1323, 1323: 1325, 1324: 1326, 1600: 1602, 1609: 1611},
        'src/async_computations/handle.mbt': {250: 252, 268: 270, 283: 285, 293: 295, 342: 344, 343: 345, 350: 352, 353: 355, 356: 358, 359: 361, 365: 367, 366: 368, 373: 375, 374: 376, 393: 395, 397: 399, 399: 401, 405: 407, 489: 491, 495: 497, 504: 506, 509: 511, 521: 525, 526: 530, 537: 541, 551: 555},
        'src/async_computations/scheduled_trigger.mbt': {217: 221, 386: 390, 534: 538, 954: 958, 976: 980, 985: 989, 993: 997, 1074: 1078, 1080: 1084, 1081: 1085, 1084: 1088, 1092: 1096, 1095: 1099, 1104: 1108, 1473: 1477, 1482: 1486, 4854: 4862, 4885: 4893, 4917: 4925},
        'src/migration/column_promotion.mbt': {1392: 1403, 1417: 1428, 1527: 1538},
        'src/migration/computation_writes.mbt': {82: 84, 87: 89, 105: 107, 111: 113, 129: 131, 153: 155},
        'src/migration/ddl_executor.mbt': {1295: 1299, 1570: 1578, 1597: 1605, 1616: 1624, 1624: 1632, 1678: 1686, 1776: 1787, 1845: 1856, 1896: 1912, 2087: 2108},
        'src/migration/diff.mbt': {2014: 2016},
        'src/migration/keyset_batch.mbt': {997: 1001, 1200: 1205, 1582: 1589, 1678: 1686},
        'src/migration/recompute_executor.mbt': {2612: 2620, 2689: 2697, 3676: 3692, 3775: 3792, 4077: 4096, 4653: 4673, 4801: 4821},
        'src/migration/set_backfill.mbt': {1006: 1008, 1969: 1973, 2705: 2711, 2749: 2755, 3034: 3042},
        'src/migration/setup_acceptance.mbt': {1031: 1033, 1032: 1034, 1036: 1038, 1049: 1051},
        'src/runtime/controller.mbt': {1602: 1620, 1890: 1907, 1894: 1911, 1900: 1917, 1909: 1926, 1919: 1935, 1922: 1938, 1933: 1949, 1952: 1968, 3147: 3163, 3155: 3171, 3156: 3172},
        'src/runtime/pkg.generated.mbti': {232: 229, 243: 240, 280: 277, 305: 302, 444: 441, 734: 731, 740: 736},
        'src/runtime/protocol.mbt': {579: 591, 624: 640, 635: 657, 645: 667, 647: 669, 667: 689, 951: 975, 979: 1003, 1171: 1195, 1199: 1223, 1273: 1297, 1344: 1368, 1478: 1504, 1488: 1514, 1517: 1543, 1519: 1545, 1767: 1793, 1927: 1943, 2196: 2212, 2198: 2214, 2199: 2215, 2203: 2219, 2210: 2226, 2212: 2228, 2310: 2364, 2317: 2371, 2419: 2473},
        'src/runtime/scheduler.mbt': {1177: 1178, 1311: 1312, 1531: 1536, 1556: 1561, 1560: 1565, 1561: 1566, 1563: 1568, 2059: 2062, 2217: 2220, 2220: 2223},
    },
    'f921c81': {
        'src/migration/keyset_batch.mbt': {794: 798, 1586: 1593, 1682: 1690},
        'src/migration/recompute_executor.mbt': {2908: 2916, 3517: 3533, 4066: 4085},
        'src/runtime/controller.mbt': {1486: 1504, 1630: 1650, 1634: 1654, 1938: 1954, 1939: 1955, 1952: 1968, 1953: 1969, 1981: 1999, 1993: 2011, 3672: 3687, 4624: 4640},
        'src/runtime/pkg.generated.mbti': {241: 238, 243: 240, 303: 300, 305: 302, 438: 435, 444: 441, 450: 447, 738: 734, 739: 735},
        'src/runtime/protocol.mbt': {1652: 1676, 1659: 1683, 1699: 1723, 1772: 1796, 1813: 1827, 1914: 1928, 1916: 1930, 1919: 1933, 1929: 1943, 2147: 2161, 2150: 2164, 2171: 2185, 2185: 2199, 2189: 2203, 2198: 2212, 2214: 2228, 2229: 2243},
        'src/runtime/scheduler.mbt': {1170: 1171, 1171: 1172, 1208: 1209, 1214: 1215, 1251: 1252, 1255: 1256, 1437: 1440, 1619: 1624, 1702: 1703, 1882: 1885, 1883: 1886, 1935: 1938, 2060: 2063},
    },
    '87702f6': {},
}

# commit of the last adjudication -> the rows
_FROM = {
    '21e7066': ('SC-001', 'SC-002', 'SC-003', 'SC-004', 'SC-007', 'SC-008', 'SC-009', 'SC-011', 'SC-012', 'SC-013', 'SC-014', 'SC-015', 'SC-016',
        'SC-017', 'SC-018', 'SC-019', 'SC-020', 'SC-021', 'SC-022', 'SC-023', 'SC-024', 'SC-025'),
    '3626584': ('TR-101', 'HX-088', 'HX-122', 'OV-001', 'OV-002', 'OV-004', 'OV-006', 'OV-007', 'OV-008', 'OV-009', 'OV-013'),
    '62b9c9b': ('TR-007', 'TR-008', 'TR-009', 'TR-010', 'TR-017', 'TR-037', 'TR-054'),
    '87702f6': ('TR-151', 'TR-152', 'TR-153'),
    '8efac75': ('TR-096',),
    '9b829e7': ('TR-026', 'TR-027'),
    'b6663a9': ('TR-013', 'TR-016', 'TR-036', 'TR-093', 'TR-127', 'TR-165', 'TR-166', 'TR-168', 'HX-089', 'HX-090', 'HX-094', 'HX-096', 'HX-097',
        'SC-006', 'SC-010', 'OV-005', 'OV-011', 'OV-012', 'OV-014', 'OV-015', 'OV-016', 'OV-018', 'AD-010', 'AD-011', 'HX-092', 'HX-115'),
    'f921c81': ('SC-027', 'SC-028', 'SC-036', 'SC-039', 'SC-040', 'SC-041', 'SC-042'),
}

# row -> the sentences that no longer hold, and what stands in their place, with positions of 3292a25a.
_HOOK = '；`attach` 用的 `Controller::register_engine_hook`，`:1431`；`register_pii_erasure_hook`，`:1576`）'
_AT = '（`Controller::register_hook`，`src/runtime/controller.mbt:%s`'
_CAP = '本函数自身带 `@kernel.Cap`（`src/runtime/pkg.generated.mbti:%d`）。'
_PRIV = '本函数是包内私有的（`src/runtime/scheduler.mbt:%d`）。'
_EDITS = {
    **{r: [(_AT % a + '；`register_pii_erasure_hook`，`:%s`）' % b, _AT % '1419' + _HOOK)]
       for r, a, b in (('TR-017', 1415, 1558), ('TR-037', 1415, 1558), ('TR-026', 1326, 1469), ('TR-027', 1326, 1469))},
    'TR-127': [
        ('TR-167 按 D-04 是「本项关闭（处置：加闸）」。', 'TR-167 由 D-04 点名，是「本项关闭」；它现在是包内私有的（`src/runtime/scheduler.mbt:1856`，HX-211），模块之外调不到。'),
        ('TR-167 的签名带 `@kernel.Cap`（`src/runtime/pkg.generated.mbti:741`），能力由本行铸造；', '交给 TR-126 的能力由本行铸造（`:1938`）；'),
    ],
    'TR-165': [
        ('加闸由契约 1 B (3) 判定（facts.txt 第 1 节）：签名带 `@kernel.Cap`（`src/runtime/pkg.generated.mbti:735`）。',
         '它现在是包内私有的（`src/runtime/scheduler.mbt:1687`，HX-210），模块之外调不到，由契约 1 B (2) 判定：各份 `.mbti` 里没有它（`evidence/cycle-55/lane-d-r5/facts.txt` 第 1 节）。'),
    ],
    'SC-001': [('；公开字段 `source_map`（`:1168`）应用能改，登记为 OOS-11，它定哪个 handle 因哪个事件运行，属主仍取自运行的那个 handle', '')],
    'SC-015': [(_CAP % 735, _PRIV % 1687)],
    'SC-016': [(_CAP % 741, _PRIV % 1856)],
    'SC-017': [(_CAP % 741, _PRIV % 1856)],
}


def _anew(rid):
    import re

    def new(basis):
        head = list(re.finditer(r'裁定：第 5[45] 圈，位置取自 ([0-9a-f]{7})。', basis))[-1]
        assert (head.start() > 0) == (rid in ('TR-151', 'TR-152', 'TR-153')), rid
        assert rid in _FROM[head[1]], (rid, head[1])
        lines, rest, path, news = _LINES[head[1]], basis[head.end():], None, []
        for old, text in _EDITS.get(rid, []):
            assert rest.count(old) == 1, (rid, old)
            rest = rest.replace(old, f'\0{len(news)}\0')
            news.append(text)

        def move(m):
            nonlocal path
            if m[1]:
                for p in re.findall(r'`(src/[^`:]+)', news[int(m[1])]):
                    path = p
                return news[int(m[1])]
            path = m[2] or path
            n = m[3] or m[4]
            return f'`{m[2] or ""}:{lines.get(path, {}).get(int(n), n)}`' if n else m[0]
        rest = re.sub(r'\0(\d+)\0|`(src/[^`:]+)(?::(\d+))?`|`:(\d+)`', move, rest)
        return basis[:head.start()] + '裁定：第 55 圈，位置取自 3292a25。' + rest
    return new


_CLASS = {
    '由声明驱动的框架写': ('TR-007', 'TR-008', 'TR-009', 'TR-010', 'TR-013', 'TR-016', 'TR-017', 'TR-026', 'TR-027', 'TR-036', 'TR-037', 'TR-054', 'TR-093',
        'TR-096', 'TR-127', 'TR-151', 'TR-152', 'TR-153', 'HX-088', 'HX-089', 'HX-090', 'HX-094', 'HX-096', 'HX-097', 'HX-122', 'SC-001', 'SC-002',
        'SC-003', 'SC-004', 'SC-006', 'SC-007', 'SC-008', 'SC-009', 'SC-011', 'SC-012', 'SC-013', 'SC-014', 'SC-015', 'SC-016', 'SC-017', 'SC-018',
        'SC-019', 'SC-020', 'SC-021', 'SC-022', 'SC-023', 'SC-024', 'SC-025', 'SC-027', 'SC-028', 'SC-036', 'SC-039', 'SC-040', 'SC-041', 'SC-042',
        'OV-001', 'OV-002', 'OV-004', 'OV-005', 'OV-006', 'OV-007', 'OV-008', 'OV-009', 'OV-011', 'OV-012', 'OV-013', 'OV-014', 'OV-015', 'OV-016',
        'OV-018', 'AD-010', 'AD-011', 'HX-092', 'HX-115'),
    '交互之内的写（属第 2、3 项）': ('TR-101',),
    '本项关闭（处置：改为私有）': ('TR-165',),
    '本项关闭（处置：加闸）': ('TR-166', 'TR-168', 'SC-010'),
}
AGAIN = {_r: (_c, _anew(_r)) for _c, _rows in _CLASS.items() for _r in _rows}
