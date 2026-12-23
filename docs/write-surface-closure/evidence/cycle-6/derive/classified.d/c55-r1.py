# M-04 step (8), rows adjudicated before whose cited declarations changed since, adjudicated again on 21e7066f (ledger N-236): SC-001 to SC-005,
# SC-007 to SC-009, SC-011 to SC-025. The class of none of them changes. A row keeps its basis but for the sentences in _EDITS; of the others only
# the positions move.
_CLS = '由声明驱动的框架写'

# commit of the last adjudication -> file -> line there: line on 21e7066f. A position that is not here has not moved.
_LINES = {
    '39cf46a': {
        'src/runtime/controller.mbt': {1846: 1952, 1851: 1957},
        'src/runtime/pkg.generated.mbti': {742: 735, 745: 738, 746: 739},
        'src/runtime/protocol.mbt': {267: 276, 1998: 2198, 2014: 2214},
        'src/runtime/scheduler.mbt': {1679: 1699, 1681: 1701},
        'src/runtime/write_authorization.mbt': {39: 23, 179: 163},
    },
    '4219524': {
        'src/async_computations/external_process.mbt': {1264: 1272},
        'src/migration/recompute_executor.mbt': {2907: 2908, 2919: 2920, 3410: 3411, 3514: 3515, 3516: 3517, 3995: 3996},
        'src/runtime/controller.mbt': {1527: 1634, 1699: 1806, 1853: 1952, 1854: 1953, 3035: 3184},
        'src/runtime/pkg.generated.mbti': {302: 305, 441: 444, 735: 738, 736: 739, 738: 741, 926: 931},
        'src/runtime/protocol.mbt': {184: 197, 193: 206, 215: 232, 216: 233, 236: 257, 237: 258, 246: 270, 256: 276, 257: 277, 261: 279, 1347: 1480, 1355: 1490, 1772: 1912, 1788: 1928, 1789: 1929, 1810: 1950, 2039: 2198, 2055: 2214},
        'src/runtime/scheduler.mbt': {1683: 1701, 1841: 1866, 1901: 1932, 1903: 1934, 2024: 2057, 2026: 2059},
        'src/runtime/write_authorization.mbt': {39: 23, 179: 163, 314: 298, 323: 307, 334: 318, 339: 323, 379: 363},
    },
    '8efac75': {
        'src/async_computations/engine.mbt': {165: 170},
        'src/runtime/controller.mbt': {1260: 1349, 1273: 1362, 1881: 1952, 1882: 1953},
        'src/runtime/pkg.generated.mbti': {439: 438, 445: 444, 451: 450, 739: 738, 740: 739, 878: 877, 880: 879},
        'src/runtime/protocol.mbt': {719: 822, 1555: 1695, 1556: 1696, 1557: 1697, 1558: 1698, 1559: 1699, 1563: 1703, 1581: 1721, 1586: 1726, 1593: 1733, 1598: 1738, 1603: 1743, 1608: 1748, 1614: 1754, 1619: 1759, 1632: 1772, 1633: 1773, 1673: 1813, 1674: 1814, 1699: 1839, 1707: 1847, 1710: 1850, 1724: 1864, 1755: 1895, 1761: 1901, 1767: 1907, 1772: 1912, 1774: 1914, 1776: 1916, 1779: 1919, 1789: 1929, 1810: 1950, 1934: 2093, 2026: 2185, 2030: 2189, 2039: 2198, 2049: 2208, 2055: 2214, 2070: 2229, 2074: 2233, 2078: 2237, 2080: 2239},
        'src/runtime/scheduler.mbt': {1603: 1619, 1686: 1702, 1914: 1935, 2039: 2060},
        'src/runtime/write_authorization.mbt': {30: 23, 84: 77, 112: 105, 170: 163, 188: 181, 223: 216, 235: 228, 246: 239, 264: 257, 270: 263, 283: 276, 292: 285, 296: 289, 303: 296, 305: 298, 309: 302},
    },
}

# A sentence that no longer holds, and what stands in its place, with positions of 21e7066f.
_CTOR = '`ComputationContext::new` 的 `active_owner` 取 `ComputationOwner::of_handle(handle)`（%s），给迁移重算这个计算用的上下文定属主。'
_MADE = '`Controller::rebuild_context` 的 `owner` 取 `ComputationOwner::of_handle(handle)`（%s），给迁移重算这个计算用的上下文定属主；它把这个值交给 `ComputationContext::new` 的 `active_owner`（`src/runtime/controller.mbt:1609`、`:1615`）。'
_NO_TIMER = '迁移不给这个上下文钩子（`src/runtime/protocol.mbt:184`，缺省为空），所以经它设计时器不产生写。'
_TIMER = ('这个上下文带着控制器的钩子（`src/runtime/controller.mbt:1614`）：经它设计时器时，`ComputationContext::schedule_timer`（`src/runtime/protocol.mbt:579`）'
          '先以属主问规则，再把请求交给这些钩子；触发器引擎的写归 TR-036，应用自己的钩子归 HX-077。')
_TWO = '造上下文的两个公开入口带能力（`:243`、`:439`）。'
_THREE = '造上下文的两个公开入口（`:243`、`:438`）与从一个上下文派生出借用的一个的 `ComputationContext::lend`（`:241`）都带能力，借用的与原来的同一个属主。'

_EDITS = {
    'SC-007': [(_CTOR % '`src/migration/keyset_batch.mbt:1582`、`:1587`', _MADE % '`src/migration/keyset_batch.mbt:1582`、`:1586`'), (_NO_TIMER, _TIMER)],
    'SC-008': [(_CTOR % '`src/migration/keyset_batch.mbt:1679`、`:1685`', _MADE % '`src/migration/keyset_batch.mbt:1678`、`:1682`'), (_NO_TIMER, _TIMER)],
    'SC-009': [(_CTOR % '`src/migration/recompute_executor.mbt:4065`、`:4070`',
                _MADE % '`src/migration/recompute_executor.mbt:4066`、`:4077`、`:4081`' +
                '为找出会删哪些行而模拟时（`src/migration/recompute_executor.mbt:4067`）改为直接调 `ComputationContext::new`，属主相同（`:4069`、`:4074`）。'),
               (_NO_TIMER, _TIMER + '模拟时不给钩子（`src/runtime/protocol.mbt:197`，缺省为空），设计时器不产生写。')],
    'SC-011': [('在那里它只用来派生定了属主的上下文，两处都经 `with_owner_scope`（`:1903`、`:2026`），本身不交给计算，也不交给钩子。',
                '在那里它用来派生定了属主的上下文，两处都经 `with_owner_scope`（`:1934`、`:2059`），传播抛错时另从它读出记下的事件（`:1876`、`:1878`）；它本身不交给计算，也不交给钩子。')],
    'SC-015': [('每个 handle 的 id 与目标钉在绑定上（`src/runtime/protocol.mbt:1998`、`:2014`），`of_handle` 读钉住的两个值并复制目标（`src/runtime/write_authorization.mbt:39`），'
                '`with_owner_scope` 再存一份副本（`src/runtime/protocol.mbt:267`）。所以应用自报的目标与 id 都进不到属主里，写不出 schema 没有声明的属主。',
                # as SC-013, SC-014, SC-016 and SC-017 say it
                '每个 handle 的 id 与目标在解析时钉住（`src/runtime/protocol.mbt:1929`、`:2198`、`:2214`），`of_handle` 读钉住的两个值并复制目标（`src/runtime/write_authorization.mbt:23`），'
                '上下文再存一份副本（`src/runtime/protocol.mbt:276`），handle 自报的目标与绑定声明的不符即拒绝，唯一的例外是状态机可以报它的 spec 自己声明所有的列（`src/runtime/protocol.mbt:1912`–`:1928`、`:1950`），'
                '所以属主的目标不出声明；不经声明而直接登记 handle 的两个入口带 `@kernel.Cap`（`src/runtime/pkg.generated.mbti:305`、`:444`）。')],
    **{f'SC-{n:03}': [(_TWO, _THREE)] for n in range(18, 26)},
}


def _anew(rid):
    import re

    def new(basis):
        head = re.match(r'裁定：第 5[45] 圈，位置取自 ([0-9a-f]{7})。', basis)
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
        return '裁定：第 55 圈，位置取自 21e7066。' + rest
    return new


AGAIN = {f'SC-{n:03}': ('本项关闭（处置：保留；前提：SC-026、SC-031 加闸，D-11，M-04）' if n == 5 else _CLS, _anew(f'SC-{n:03}'))
         for n in (*range(1, 6), *range(7, 10), *range(11, 26))}
